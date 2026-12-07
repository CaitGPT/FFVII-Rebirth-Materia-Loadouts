// The helper's site search (src/sites.hpp) on exe files, offline: sites_test.exe <ff7rebirth_.exe> [more exes].
// Each exe is mapped as the loader would map it (test/image.h); nothing runs in a game. On the two 1.005 copies the
// answer must equal the addresses the 1.0.1 helper carried (its tables, checked byte for byte then, and in the game),
// and on the Steam build of 2025-01-23 the game-thread check must find the loader slot that helper listed for it; on
// any other build every site must be found, and is printed. Exit code: number of failures.
#include <windows.h>

#include <cstdio>
#include <string>

#include "../src/sites.hpp"
#include "image.h"

namespace
{
    using namespace MateriaLoadoutsNative;
    // The 1.0.1 helper's tables (RVAs; it wrote them at the preferred base 0x140000000), keyed by the PE link stamp.
    struct Oracle
    {
        uint32_t stamp;
        const char* name;
        uint32_t at[SiteCount];   // 0: the table had none for this build
        uint32_t flush, slot;     // the game-thread check's table
    };
    constexpr Oracle Oracles[] = {
        {0x6A176A26, "epic-1.005",
         {0x92b5a4, 0x92b47c, 0x92deec, 0xf72e34, 0xc2a79c, 0xdab118, 0x1790b90, 0x178fd50, 0x1790f64, 0x17900a4, 0x3d82c54,
          0x3d81f60, 0x1790e8c, 0x3d99b84, 0x3d995b4, 0x3d99488, 0x3d9e234, 0x3d9e120, 0x178e534, 0x3d9d308, 0x3d70c1c,
          0x178e774},
         0x795590, 0x8640bbc},
        {0x6A16CED2, "steam-1.005",
         {0x92b5a4, 0x92b47c, 0x92deec, 0xf72e34, 0xc2a79c, 0xdab118, 0x1790b80, 0x178fd40, 0x1790f54, 0x1790094, 0x3d82c08,
          0x3d81f14, 0x1790e7c, 0x3d99b08, 0x3d99538, 0x3d9940c, 0x3d9e1b8, 0x3d9e0a4, 0x178e524, 0x3d9d28c, 0x3d70bd0,
          0x178e764},
         0x795590, 0x8640b7c},
        {0x678914BD, "steam-2025-01 (game-thread check only)", {}, 0x872a58, 0x870e42c},
    };
    uint32_t Stamp(const uint8_t* base)
    {
        const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
        return reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew)->FileHeader.TimeDateStamp;
    }
    uint32_t R(uintptr_t a) { return ml_addr::rva_of(a); }
}

int main(int argc, char** argv)
{
    background_priority();
    int failures = 0;
    for(int i = 1; i < argc; ++i) {
        const std::wstring path(argv[i], argv[i] + std::strlen(argv[i]));
        Image img;
        if(!map_exe(path.c_str(), img)) { std::printf("FAIL %s: cannot map\n", argv[i]); ++failures; continue; }
        ml_addr::bind_module(reinterpret_cast<uintptr_t>(img.base));
        const uint32_t stamp = Stamp(img.base);
        const Oracle* o = nullptr;
        for(const auto& c : Oracles) if(c.stamp == stamp) o = &c;
        std::printf("%s (stamp %08X%s%s)\n", argv[i], stamp, o ? ", " : "", o ? o->name : "");
        Sites::Found f;
        std::string why;
        if(!Sites::Find(f, why)) { std::printf("  FAIL: %s\n", why.c_str()); ++failures; continue; }
        std::string line = " ";
        char b[64];
        for(int s = 0; s < SiteCount; ++s) {
            std::snprintf(b, sizeof b, " %s %#x", Sites::Specs[s].site, R(f.at[s]));
            line += b;
            if(line.size() > 100) { std::printf("%s\n", line.c_str()); line = " "; }
        }
        std::printf("%s\n  SkillArray %#x SkillBits %#x | FlushAsyncLoading %#x LoaderSlot %#x\n", line.c_str(), R(f.skill_array),
                    R(f.skill_bits), R(f.flush), R(f.loader_slot));
        if(o) {
            bool same = R(f.flush) == o->flush && R(f.loader_slot) == o->slot;
            for(int s = 0; s < SiteCount; ++s) same = same && (!o->at[s] || R(f.at[s]) == o->at[s]);
            std::printf("  %s: the 1.0.1 helper's table for %s\n", same ? "same as" : "FAIL: differs from", o->name);
            if(!same) ++failures;
        }
    }
    std::printf("%d failure(s)\n", failures);
    return failures;
}
