// Materia Loadouts: the Windows clipboard for share codes, on a thread of its own.
//
// Never on the game thread: another program can hold the clipboard open, and OpenClipboard then fails until it lets
// go (retried here for up to half a second). Lua asks for a copy or a paste and picks up the result at a later hook call.
// Plain Win32, no UE4SS, so native/test/clipboard_test.cpp runs it on its own.
#pragma once
#include <Windows.h>

#include <condition_variable>
#include <deque>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <tuple>
#include <utility>

namespace Clipboard
{
    constexpr size_t MaxChars = 4096;   // a code is under 1,000; anything longer isn't one

    inline std::wstring Widen(const std::string& s)
    {
        const int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), int(s.size()), nullptr, 0);
        std::wstring out(size_t(n > 0 ? n : 0), L'\0');
        if (n > 0) MultiByteToWideChar(CP_UTF8, 0, s.data(), int(s.size()), out.data(), n);
        return out;
    }
    inline std::string Narrow(const wchar_t* s, size_t len)
    {
        const int n = WideCharToMultiByte(CP_UTF8, 0, s, int(len), nullptr, 0, nullptr, nullptr);
        std::string out(size_t(n > 0 ? n : 0), '\0');
        if (n > 0) WideCharToMultiByte(CP_UTF8, 0, s, int(len), out.data(), n, nullptr, nullptr);
        return out;
    }

    // attempts: 25 (half a second) on the worker; 1 on the game thread, where waiting isn't allowed.
    inline bool Open(HWND owner, int attempts = 25)
    {
        for (int i = 0; i < attempts; ++i) {
            if (OpenClipboard(owner)) return true;
            if (i + 1 < attempts) Sleep(20);
        }
        return false;
    }

    // Puts text on the clipboard. Returns "copied", "busy" or "failed".
    inline std::string Copy(const std::string& text, int attempts = 25)
    {
        const std::wstring wide = Widen(text);
        // SetClipboardData needs an owner window when the clipboard is emptied; a message-only window made for this
        // copy and destroyed straight after (the text stays on the clipboard), so no window outlives the call and no
        // other program waits on this thread's messages.
        HWND owner = CreateWindowExW(0, L"STATIC", L"", 0, 0, 0, 0, 0, HWND_MESSAGE, nullptr, nullptr, nullptr);
        if (!owner) return "failed";
        std::string result = "failed";
        if (!Open(owner, attempts)) {
            result = "busy";
        } else {
            if (EmptyClipboard()) {
                HGLOBAL mem = GlobalAlloc(GMEM_MOVEABLE, (wide.size() + 1) * sizeof(wchar_t));
                if (mem) {
                    if (auto* p = static_cast<wchar_t*>(GlobalLock(mem))) {
                        memcpy(p, wide.c_str(), (wide.size() + 1) * sizeof(wchar_t));
                        GlobalUnlock(mem);
                        if (SetClipboardData(CF_UNICODETEXT, mem)) result = "copied";
                    }
                    if (result != "copied") GlobalFree(mem);   // the clipboard owns it only on success
                }
            }
            CloseClipboard();
        }
        DestroyWindow(owner);
        return result;
    }

    // Reads text from the clipboard. Returns the status ("pasted", "empty", "too long", "busy") and the text.
    inline std::pair<std::string, std::string> Paste(int attempts = 25)
    {
        if (!Open(nullptr, attempts)) return { "busy", {} };
        std::pair<std::string, std::string> result{ "empty", {} };
        if (HANDLE h = GetClipboardData(CF_UNICODETEXT)) {
            if (const auto* p = static_cast<const wchar_t*>(GlobalLock(h))) {
                const size_t cap = GlobalSize(h) / sizeof(wchar_t);
                size_t len = 0;
                while (len < cap && len <= MaxChars && p[len] != L'\0') ++len;
                if (len > MaxChars) result = { "too long", {} };
                else if (len > 0) result = { "pasted", Narrow(p, len) };
                GlobalUnlock(h);
            }
        }
        CloseClipboard();
        return result;
    }

    // The worker: one job at a time; the newest result is kept for Lua to take.
    class Worker
    {
    public:
        void Start() { std::thread([this] { Run(); }).detach(); }

        void RequestCopy(std::string text) { Push(std::move(text)); }
        void RequestPaste() { Push(std::nullopt); }

        // status: "none", "pending", "copied", "pasted", "empty", "too long", "busy", "failed"; text for "pasted".
        // Taking a finished result clears it, so each request is answered once.
        std::pair<std::string, std::string> Take()
        {
            std::lock_guard lock(mutex_);
            auto out = std::make_pair(status_, text_);
            if (status_ != "pending") { status_ = "none"; text_.clear(); }
            return out;
        }

    private:
        void Push(std::optional<std::string> job)
        {
            {
                std::lock_guard lock(mutex_);
                jobs_.push_back(std::move(job));
                status_ = "pending";
                text_.clear();
            }
            wake_.notify_one();
        }

        void Run()
        {
            for (;;) {
                std::optional<std::string> job;
                {
                    std::unique_lock lock(mutex_);
                    wake_.wait(lock, [this] { return !jobs_.empty(); });
                    job = std::move(jobs_.front());
                    jobs_.pop_front();
                }
                std::string status, text;
                if (job) status = Copy(*job);
                else std::tie(status, text) = Paste();
                std::lock_guard lock(mutex_);
                if (jobs_.empty()) { status_ = status; text_ = std::move(text); }   // a newer request wins
            }
        }

        std::mutex mutex_;
        std::condition_variable wake_;
        std::deque<std::optional<std::string>> jobs_;
        std::string status_{"none"};
        std::string text_;
    };
}
