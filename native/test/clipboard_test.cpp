// Offline check of the share-code clipboard (src/clipboard.hpp) through the worker thread, as the mod uses it.
//
//   clipboard_test   -> copies a code, pastes it back, checks a too-long paste; puts the clipboard's text back after
//
// It uses the real Windows clipboard, so it first reads what's there and restores it at the end. If the clipboard
// holds anything other than text (an image, files), it touches nothing and says so.
#include "../src/clipboard.hpp"

#include <chrono>
#include <cstdio>

static std::pair<std::string, std::string> Wait(Clipboard::Worker& w)
{
    for (int i = 0; i < 300; ++i) {
        auto r = w.Take();
        if (r.first != "pending") return r;
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }
    return { "timeout", {} };
}

static bool OnlyText()
{
    if (!Clipboard::Open(nullptr)) return false;
    bool ok = true;
    for (UINT f = EnumClipboardFormats(0); f; f = EnumClipboardFormats(f)) {
        if (f != CF_UNICODETEXT && f != CF_TEXT && f != CF_OEMTEXT && f != CF_LOCALE) ok = false;
    }
    CloseClipboard();
    return ok;
}

int main()
{
    if (!OnlyText()) { std::puts("skipped: the clipboard holds something other than text (or is busy)"); return 0; }
    Clipboard::Worker w;
    w.Start();
    int failures = 0;
    auto check = [&](bool ok, const char* what) { std::printf("%s: %s\n", what, ok ? "ok" : "FAILED"); failures += !ok; };

    w.RequestPaste();
    const auto original = Wait(w);
    const std::string code = "MLD1-ABCDE-FGHJK-\xc3\xa9t\xc3\xa9";   // non-ASCII survives the round trip
    w.RequestCopy(code);
    check(Wait(w).first == "copied", "copy");
    w.RequestPaste();
    const auto back = Wait(w);
    check(back.first == "pasted" && back.second == code, "paste returns the same text");
    check(w.Take().first == "none", "a result is answered once");

    w.RequestCopy(std::string(Clipboard::MaxChars + 10, 'A'));
    Wait(w);
    w.RequestPaste();
    check(Wait(w).first == "too long", "a long paste is refused");

    // The immediate versions (one try, for a button press on the game thread): result and time.
    {
        const auto t0 = std::chrono::steady_clock::now();
        const std::string copied = Clipboard::Copy(code, 1);
        const auto t1 = std::chrono::steady_clock::now();
        const auto pasted = Clipboard::Paste(1);
        const auto t2 = std::chrono::steady_clock::now();
        check(copied == "copied" && pasted.first == "pasted" && pasted.second == code, "copy and paste at once");
        std::printf("copy at once %.2f ms, paste at once %.2f ms\n",
                    std::chrono::duration<double, std::milli>(t1 - t0).count(),
                    std::chrono::duration<double, std::milli>(t2 - t1).count());
    }

    if (original.first == "pasted") w.RequestCopy(original.second);
    else if (Clipboard::Open(nullptr)) { EmptyClipboard(); CloseClipboard(); }
    Wait(w);
    std::puts(original.first == "pasted" ? "clipboard text put back" : "clipboard emptied (it held no text before)");
    std::puts(failures ? "FAILED" : "all passed");
    return failures ? 1 : 0;
}
