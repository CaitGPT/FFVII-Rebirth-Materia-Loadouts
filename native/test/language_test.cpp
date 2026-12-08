// Offline check of the option-save language read (src/game_language.hpp) on made-up save folders in %TEMP%.
//
//   language_test   -> the cases below, then prints what this machine's own save folder gives (read only)
#include "../src/game_language.hpp"

#include <chrono>
#include <cstdio>
#include <vector>

namespace fs = std::filesystem;

static void Write(const fs::path& path, std::vector<char> bytes, int age_minutes = 0)
{
    fs::create_directories(path.parent_path());
    std::ofstream(path, std::ios::binary).write(bytes.data(), std::streamsize(bytes.size()));
    fs::last_write_time(path, fs::file_time_type::clock::now() - std::chrono::minutes(age_minutes));
}

static std::vector<char> Common(int language)
{
    std::vector<char> b(2080, 0);
    b[0x42] = char(language);
    return b;
}

int main()
{
    int failures = 0;
    auto check = [&](const GameLanguage::Result& r, const char* lang, const char* why, const char* what) {
        const bool ok = r.lang == lang && r.why == why;
        std::printf("%s: %s (%s, %s)\n", what, ok ? "ok" : "FAILED", r.lang.c_str(), r.why.c_str());
        failures += !ok;
    };
    const fs::path root = fs::temp_directory_path() / L"ml_language_test";
    std::error_code ec;
    fs::remove_all(root, ec);

    check(GameLanguage::FromRoot(root), "", "no save folder", "no folder");

    // Steam account: English, saved 30 minutes ago; Epic account: Japanese, saved now. The newest save wins.
    Write(root / L"Steam/111/ff7rebirth001.sav", { 1 }, 30);
    Write(root / L"Steam/111/ff7rebirthcommon.sav", Common(1), 0);
    check(GameLanguage::FromRoot(root), "en", "Steam option save", "one account, English");
    Write(root / L"EOS/222/ff7rebirth010.sav", { 1 }, 5);
    Write(root / L"EOS/222/ff7rebirthcommon.sav", Common(0), 60);
    check(GameLanguage::FromRoot(root), "ja", "EOS option save", "newest playthrough save picks the account");

    // Files that aren't playthrough saves don't count (the common save is new, but it isn't one).
    Write(root / L"Steam/333/ff7rebirthcommon.sav", Common(1), 0);
    Write(root / L"Steam/333/ff7rebirth01.sav", { 1 }, 0);
    Write(root / L"Steam/333/ff7rebirth0001.sav", { 1 }, 0);
    check(GameLanguage::FromRoot(root), "ja", "EOS option save", "other names ignored");

    // The newest account has no option save, a short one, or another language: nothing, so Lua falls back.
    Write(root / L"Steam/444/ff7rebirth000.sav", { 1 }, 0);
    check(GameLanguage::FromRoot(root), "", "no ff7rebirthcommon.sav", "no option save");
    Write(root / L"Steam/444/ff7rebirthcommon.sav", std::vector<char>(0x42, 0));
    check(GameLanguage::FromRoot(root), "", "ff7rebirthcommon.sav too short", "short option save");
    Write(root / L"Steam/444/ff7rebirthcommon.sav", Common(3));
    check(GameLanguage::FromRoot(root), "", "option save language 3", "another language");

    fs::remove_all(root, ec);
    const GameLanguage::Result here = GameLanguage::Read();
    std::printf("this machine: %s (%s)\n", here.lang.empty() ? "unknown" : here.lang.c_str(), here.why.c_str());
    std::printf("%s\n", failures ? "FAILED" : "all passed");
    return failures;
}
