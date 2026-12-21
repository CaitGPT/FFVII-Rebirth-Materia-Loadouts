// Materia Loadouts Native: whether a mod lets summon materia go in weapon and armour slots. Only our OG Summoning
// Mechanics is known by name (with its SummonsInAnySlot setting, on by default); for any other, a summon materia
// already in such a slot is the sign (ml_model.summon_sockets). Files only, so test/tables_test.cpp checks it offline.
#pragma once
#include <filesystem>
#include <fstream>
#include <string>
#include <system_error>

namespace MateriaLoadoutsNative::SummonMod
{
    inline std::string Squash(const std::string& line)   // no spaces, lower case, no byte order mark
    {
        std::string out;
        for (size_t i = line.rfind("\xEF\xBB\xBF", 0) == 0 ? 3 : 0; i < line.size(); ++i) {
            const char c = line[i];
            if (c != ' ' && c != '\t' && c != '\r') out.push_back(c >= 'A' && c <= 'Z' ? char(c + 32) : c);
        }
        return out;
    }

    // mods: UE4SS's Mods folder (the one holding MateriaLoadoutsNative).
    inline bool AllowsAnySlot(const std::filesystem::path& mods)
    {
        namespace fs = std::filesystem;
        std::error_code ec;
        const fs::path mod = mods / "OGSummoningMechanics";
        if (!fs::exists(mod / "dlls" / "main.dll", ec)) return false;
        bool enabled = fs::exists(mod / "enabled.txt", ec);
        std::ifstream list(mods / "mods.txt");
        for (std::string line; !enabled && std::getline(list, line);)
            enabled = Squash(line) == "ogsummoningmechanics:1";
        if (!enabled) return false;
        // The setting: End\Mods\OGSummoningMechanics\ (where End is the folder above Binaries), else beside the mod.
        fs::path end = mods;
        while (end.has_relative_path() && end.filename() != "Binaries") end = end.parent_path();
        fs::path ini = end.parent_path() / "Mods" / "OGSummoningMechanics" / "OGSummoningMechanics.ini";
        if (end.filename() != "Binaries" || !fs::exists(ini, ec)) ini = mod / "OGSummoningMechanics.ini";
        std::ifstream settings(ini);
        for (std::string line; std::getline(settings, line);) {
            const std::string s = Squash(line);
            if (s.rfind("summonsinanyslot=", 0) == 0) return s.compare(17, 1, "0") != 0;
        }
        return true;
    }
}
