// Materia Loadouts: the game's text language as its option save holds it, for the Loadouts row's header.
//
// The header goes to RebirthUI once, at start, before the game can answer a text lookup (UE4SS starts Lua mods early,
// off the game thread). The game keeps the text language in byte 0x42 of ff7rebirthcommon.sav (0 Japanese, 1 English,
// other values the other languages), written when Options closes, so at start it is the setting the game started with.
// The file is in Documents\My Games\FINAL FANTASY VII REBIRTH\<EOS|Steam>\<account>\; the account folder is the one
// whose playthrough save (ff7rebirth000-999.sav) is newest, across both stores. Read once, a few bytes, never written.
// Plain Win32 and std, no UE4SS, so native/test/language_test.cpp runs it on its own.
#pragma once
#include <Windows.h>
#include <ShlObj.h>

#include <cstdint>
#include <filesystem>
#include <fstream>
#include <string>
#include <system_error>

namespace GameLanguage
{
    constexpr std::streamoff Offset = 0x42;

    struct Result
    {
        std::string lang;    // "ja", "en", or empty when unknown
        std::string why;     // where it came from, or why there is none
    };

    inline bool PlaythroughSave(std::wstring name)
    {
        // ff7rebirth[0-9][0-9][0-9].sav, as the harness's SaveStore.find (any case, as Windows names files)
        for (wchar_t& c : name) if (c >= L'A' && c <= L'Z') c = wchar_t(c - L'A' + L'a');
        if (name.size() != 17 || name.compare(0, 10, L"ff7rebirth") != 0 || name.compare(13, 4, L".sav") != 0) return false;
        for (size_t i = 10; i < 13; ++i) if (name[i] < L'0' || name[i] > L'9') return false;
        return true;
    }

    // root: the "FINAL FANTASY VII REBIRTH" folder under My Games.
    inline Result FromRoot(const std::filesystem::path& root)
    {
        namespace fs = std::filesystem;
        std::error_code ec;
        fs::path best;
        fs::file_time_type newest{};
        bool found = false;
        for (const wchar_t* store : { L"EOS", L"Steam" }) {
            const fs::path base = root / store;
            if (!fs::is_directory(base, ec)) continue;
            for (fs::directory_iterator account(base, ec), end; !ec && account != end; account.increment(ec)) {
                if (!account->is_directory(ec)) continue;
                for (fs::directory_iterator file(account->path(), ec), fend; !ec && file != fend; file.increment(ec)) {
                    if (!PlaythroughSave(file->path().filename().wstring())) continue;
                    const auto when = file->last_write_time(ec);
                    if (ec) { ec.clear(); continue; }
                    if (!found || when > newest) { newest = when; best = account->path(); found = true; }
                }
                ec.clear();
            }
            ec.clear();
        }
        if (!found) return { "", "no save folder" };
        std::ifstream in(best / L"ff7rebirthcommon.sav", std::ios::binary);
        if (!in) return { "", "no ff7rebirthcommon.sav" };
        in.seekg(Offset);
        const int byte = in.get();
        if (byte == std::char_traits<char>::eof()) return { "", "ff7rebirthcommon.sav too short" };
        const std::string where = best.parent_path().filename().string();
        if (byte == 0) return { "ja", where + " option save" };
        if (byte == 1) return { "en", where + " option save" };
        return { "", "option save language " + std::to_string(byte) };
    }

    inline Result Read()
    {
        PWSTR documents = nullptr;
        if (FAILED(SHGetKnownFolderPath(FOLDERID_Documents, 0, nullptr, &documents)) || !documents) {
            if (documents) CoTaskMemFree(documents);
            return { "", "no Documents folder" };
        }
        std::filesystem::path root(documents);
        CoTaskMemFree(documents);
        try {
            return FromRoot(root / L"My Games" / L"FINAL FANTASY VII REBIRTH");
        } catch (...) {
            return { "", "save folder unreadable" };
        }
    }
}
