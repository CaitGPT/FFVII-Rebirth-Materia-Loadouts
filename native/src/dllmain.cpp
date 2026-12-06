// Materia Loadouts Native: reads and changes the Materia in the game's own save block for the Materia Loadouts Lua mod.
//
// A UE4SS C++ mod, built for UE4SS 3.0.1. No ProcessEvent callback and no loop. It carries its copy of RebirthUI, the
// shared Materia & Equipment framework, which draws the Loadouts row and page (ui_bridge.hpp); apart from that and a
// one-compare guard on the bell's UFunction, it does nothing until the Lua side calls it, which happens only on a
// player's action in that screen.
//
// What it touches (docs/DESIGN.md has the evidence):
//   - the resident save block, found through the game's own accessor (SaveData), and the member record set the game is
//     using (RecordSet); Materia sockets are 8 int32 copy IDs per row in each member record, and each Materia copy's
//     record names its owner in one byte;
//   - after a change, the game's own UpdatePlayerParameter on each changed character's party data block (re-apply
//     skills, recompute status), the call Junon Colosseum's helper proved in game.
// Every game function's first bytes are compared with a known 1.005 build (Steam or Epic) before anything is called;
// on any difference the helper stays off and says why. Every game call and memory access is SEH-guarded.
#include <Windows.h>
#include <TlHelp32.h>
#include <Mod/CppUserModBase.hpp>
#include <LuaMadeSimple/LuaMadeSimple.hpp>
#include <Unreal/UObjectGlobals.hpp>
#include <Unreal/UObject.hpp>
#include <Unreal/UFunction.hpp>
#include <Unreal/UFunctionStructs.hpp>

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <cstdio>
#include <deque>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <sstream>
#include <string>
#include <thread>
#include <memory>
#include <vector>

#include "snapshot.hpp"
#include "clipboard.hpp"
#include "rebirth_ui.h"

namespace MateriaLoadoutsNative
{
    constexpr uintptr_t ImageBase = 0x140000000;

    // The save block layout, the snapshot text and its hash are in snapshot.hpp (tested offline against sav_snapshot.py).

    // ---- Game functions, per build ----
    struct Site { const char* name; uintptr_t va; const char* bytes; };
    // tools/find_sites.py output. Same code addresses in both builds; the data references differ.
    // The gear sites (2026-12-02, game turn 2: hardware watchpoints on a member's weapon/armour/accessory during
    // vanilla changes, then the dispatcher 0x143d9f6e0 that the list's press runs): Equip*(PartyManager(), member, id)
    // write the member record and refresh the stats themselves (a raw write leaves the stats stale, turn 2); a trade
    // first gives the other wearer this member's old piece (or Remove* when there was none). Steam's are 0x7c lower.
    // The Tx* sites (2026-12-02, offline after game turn 1): the Materia & Equipment screen's socket changes go through
    // a transaction on the stack (size 0xc40): TxCtor; TxFill copies every member's weapon and armour sockets from the
    // save into an old and a new array; the header (kind 0 equip weapon socket, 1 equip armour socket, 2/3 remove;
    // member; copy ID; socket) is checked by TxCheck and applied to the new arrays by TxEdit (owners, takes); TxRefresh
    // runs UpdatePlayerParameter per member on the old-vs-new difference (the game's refresh is incremental); TxCommit
    // copies changed arrays and copy records into the save; TxDtor. Steam's addresses are 0x10-0x4c lower; the call and
    // rip displacements are left open in the patterns, which cover the transaction's offsets.
    constexpr Site EpicSites[] = {
        {"SaveData", 0x14092b5a4, "33 C9 48 39 0D B3 CF 8A 08 74 13 83 3D 2A 91 6C 06 0E 48 8D 05 13 91 6C 06 48 0F 45 C1 C3 33 C0 C3"},
        {"RecordSet", 0x14092b47c, "B8 28 00 00 00 E8 FA 06 84 01 48 2B E0 45 33 DB 4C 39 1D CD D0 8A 08 74 20 83 3D 44 92 6C 06 0E 4C 8D 15 2D 92 6C 06 4D 0F 45 D3 4D 85 D2 74 09 45 8A 92 99 3D 00 00 EB 03 41 B2 04 E8 D7 0A 00"},
        {"PartyManager", 0x14092deec, "48 8B 0D 6D A6 8A 08 33 C0 48 85 C9 74 07 48 8B 81 90 04 00 00 C3"},
        {"PartyBlock", 0x140f72e34, "48 89 5C 24 08 57 B8 20 00 00 00 E8 3C 8D 1F 01 48 2B E0 0F B6 DA 48 8B F9 80 FB 0F 73 2B E8 BD"},
        {"UpdateParameter", 0x140c2a79c, "48 89 5C 24 18 55 56 57 41 54 41 55 41 56 41 57 48 8D AC 24 A0 FE FF FF B8 60 02 00 00 E8 C2 13"},
        {"RequestDtor", 0x140dab118, "48 89 5C 24 08 48 89 6C 24 10 48 89 74 24 18 57 B8 20 00 00 00 E8 4E 0A 3C 01 48 2B E0 33 ED 48"},
        {"TxCtor", 0x141790b90, "48 89 5C 24 08 48 89 74 24 10 48 89 7C 24 18 55 41 54 41 55 41 56 41 57 48 8B EC B8 70 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 4C 8D 71 20 48 8B F1 49 8B CE 4C 8D 0D ?? ?? ?? ?? 8D 50 50 44 8D 40 9F"},
        {"TxFill", 0x14178fd50, "40 53 B8 20 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 83 79 10 00 48 8B D9 74 77 E8 ?? ?? ?? ?? 44 8A D0 4C 8D 8B A8 00 00 00 32 D2 45 8A C2 C5 F8 77 E8 ?? ?? ?? ?? 4C 8B C0 48 85 C0 74 45"},
        {"TxCheck", 0x141790f64, "45 33 C0 80 39 04 41 8A D0 44 88 41 0C 73 33 80 79 01 10 74 25 44 38 01 75 30 83 79 04 FF 8A C2 75 05 0C 08 88 41 0C 44 39 41 08 7C 07 83 79 08 08 7D 01 C3 0C 04 88 41 0C C3 80 CA 02 88 51 0C"},
        {"TxEdit", 0x1417900a4, "48 89 5C 24 10 48 89 74 24 18 55 57 41 54 41 56 41 57 48 8B EC B8 70 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 4C 8D B1 D8 0B 00 00 83 CE FF 41 8B 46 48 48 8B F9 45 8B 46 08 99 45 2B 46 34 44 8D 7E 05"},
        {"TxRefresh", 0x143d82c54, "48 89 5C 24 08 57 B8 20 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B F9 32 DB 8A D3 48 8B CF E8 ?? ?? ?? ?? 48 8B D0 48 8B CF E8 ?? ?? ?? ?? FE C3 80 FB 0F 72 E4 48 8B 5C 24 30 48 83 C4 20 5F C3 CC"},
        {"TxCommit", 0x143d81f60, "48 89 5C 24 08 48 89 74 24 10 48 89 7C 24 18 55 41 56 41 57 48 8B EC B8 70 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 83 79 10 00 48 8B F9 0F 84 5D 01 00 00 E8 ?? ?? ?? ?? 40 8A F0 3C 04"},
        {"TxDtor", 0x141790e8c, "40 53 B8 20 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B D9 48 81 C1 D8 0B 00 00 E8 ?? ?? ?? ?? 48 8D 4B 20 BA C0 00 00 00 4C 8D 0D ?? ?? ?? ?? 41 B8 0F 00 00 00 48 83 C4 20 5B E9 ?? ?? ?? ?? CC CC"},
        {"EquipWeapon", 0x143d99b84, "48 89 5C 24 20 55 56 57 41 54 41 55 41 56 41 57 48 8D 6C 24 B0 B8 50 01 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 45 48 45 8B F0 44 89 44 24 3C 8A DA 88 54 24 20"},
        {"EquipArmor", 0x143d995b4, "48 89 5C 24 20 55 56 57 41 54 41 55 41 56 41 57 48 8D 6C 24 B0 B8 50 01 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 45 48 45 8B F0 44 89 44 24 24 40 8A FA 88 54 24 20"},
        {"EquipAccessory", 0x143d99488, "40 55 53 56 57 41 54 41 56 41 57 48 8D 6C 24 D9 B8 00 01 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 45 1F 41 8B F8 8A DA 48 8B F1 E8 ?? ?? ?? ?? 8B D7 48 8B CE 4C 8B F0"},
        {"RemoveArmor", 0x143d9e234, "48 89 5C 24 18 55 56 57 41 54 41 55 41 56 41 57 48 8D 6C 24 D0 B8 30 01 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 45 28 44 8A EA 48 89 4C 24 38 4C 8B F9 E8 ?? ?? ?? ??"},
        {"RemoveAccessory", 0x143d9e120, "48 89 5C 24 18 48 89 74 24 20 55 57 41 56 48 8D 6C 24 B9 B8 00 01 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 45 3F 8A DA 48 8B F9 E8 ?? ?? ?? ?? 45 33 F6 48 85 C0"},
        {"SummonEquip", 0x14178e534, "48 89 5C 24 20 55 56 57 41 54 41 55 41 56 41 57 48 8D AC 24 30 FF FF FF B8 D0 01 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 85 C8 00 00 00"},
        {"SkillBlockSet", 0x143d9d308, "40 55 53 56 57 41 56 48 8D 6C 24 D1 B8 00 01 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 45 1F 41 8B F1 49 8B D8 E8 ?? ?? ?? ??"},
        {"SkillKeyLookup", 0x143d70c1c, "48 89 5C 24 08 55 48 8B EC B8 70 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B DA 48 8D 4D B0 48 8D 15 ?? ?? ?? ?? 45 33 C0 E8 ?? ?? ?? ?? 48 8D 0D ?? ?? ?? ??"},
        {"SummonRemove", 0x14178e774, "48 89 5C 24 18 48 89 74 24 20 55 57 41 56 48 8D 6C 24 B9 B8 00 01 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 45 3F 40 8A F2"},
    };
    constexpr Site SteamSites[] = {
        {"SaveData", 0x14092b5a4, "33 C9 48 39 0D D3 CF 8A 08 74 13 83 3D EA 90 6C 06 0E 48 8D 05 D3 90 6C 06 48 0F 45 C1 C3 33 C0 C3"},
        {"RecordSet", 0x14092b47c, "B8 28 00 00 00 E8 FA 06 84 01 48 2B E0 45 33 DB 4C 39 1D ED D0 8A 08 74 20 83 3D 04 92 6C 06 0E 4C 8D 15 ED 91 6C 06 4D 0F 45 D3 4D 85 D2 74 09 45 8A 92 99 3D 00 00 EB 03 41 B2 04 E8 D7 0A 00"},
        {"PartyManager", 0x14092deec, "48 8B 0D 8D A6 8A 08 33 C0 48 85 C9 74 07 48 8B 81 90 04 00 00 C3"},
        {"PartyBlock", 0x140f72e34, "48 89 5C 24 08 57 B8 20 00 00 00 E8 3C 8D 1F 01 48 2B E0 0F B6 DA 48 8B F9 80 FB 0F 73 2B E8 BD"},
        {"UpdateParameter", 0x140c2a79c, "48 89 5C 24 18 55 56 57 41 54 41 55 41 56 41 57 48 8D AC 24 A0 FE FF FF B8 60 02 00 00 E8 C2 13"},
        {"RequestDtor", 0x140dab118, "48 89 5C 24 08 48 89 6C 24 10 48 89 74 24 18 57 B8 20 00 00 00 E8 4E 0A 3C 01 48 2B E0 33 ED 48"},
        {"TxCtor", 0x141790b80, "48 89 5C 24 08 48 89 74 24 10 48 89 7C 24 18 55 41 54 41 55 41 56 41 57 48 8B EC B8 70 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 4C 8D 71 20 48 8B F1 49 8B CE 4C 8D 0D ?? ?? ?? ?? 8D 50 50 44 8D 40 9F"},
        {"TxFill", 0x14178fd40, "40 53 B8 20 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 83 79 10 00 48 8B D9 74 77 E8 ?? ?? ?? ?? 44 8A D0 4C 8D 8B A8 00 00 00 32 D2 45 8A C2 C5 F8 77 E8 ?? ?? ?? ?? 4C 8B C0 48 85 C0 74 45"},
        {"TxCheck", 0x141790f54, "45 33 C0 80 39 04 41 8A D0 44 88 41 0C 73 33 80 79 01 10 74 25 44 38 01 75 30 83 79 04 FF 8A C2 75 05 0C 08 88 41 0C 44 39 41 08 7C 07 83 79 08 08 7D 01 C3 0C 04 88 41 0C C3 80 CA 02 88 51 0C"},
        {"TxEdit", 0x141790094, "48 89 5C 24 10 48 89 74 24 18 55 57 41 54 41 56 41 57 48 8B EC B8 70 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 4C 8D B1 D8 0B 00 00 83 CE FF 41 8B 46 48 48 8B F9 45 8B 46 08 99 45 2B 46 34 44 8D 7E 05"},
        {"TxRefresh", 0x143d82c08, "48 89 5C 24 08 57 B8 20 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B F9 32 DB 8A D3 48 8B CF E8 ?? ?? ?? ?? 48 8B D0 48 8B CF E8 ?? ?? ?? ?? FE C3 80 FB 0F 72 E4 48 8B 5C 24 30 48 83 C4 20 5F C3 CC"},
        {"TxCommit", 0x143d81f14, "48 89 5C 24 08 48 89 74 24 10 48 89 7C 24 18 55 41 56 41 57 48 8B EC B8 70 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 83 79 10 00 48 8B F9 0F 84 5D 01 00 00 E8 ?? ?? ?? ?? 40 8A F0 3C 04"},
        {"TxDtor", 0x141790e7c, "40 53 B8 20 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B D9 48 81 C1 D8 0B 00 00 E8 ?? ?? ?? ?? 48 8D 4B 20 BA C0 00 00 00 4C 8D 0D ?? ?? ?? ?? 41 B8 0F 00 00 00 48 83 C4 20 5B E9 ?? ?? ?? ?? CC CC"},
        {"EquipWeapon", 0x143d99b08, "48 89 5C 24 20 55 56 57 41 54 41 55 41 56 41 57 48 8D 6C 24 B0 B8 50 01 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 45 48 45 8B F0 44 89 44 24 3C 8A DA 88 54 24 20"},
        {"EquipArmor", 0x143d99538, "48 89 5C 24 20 55 56 57 41 54 41 55 41 56 41 57 48 8D 6C 24 B0 B8 50 01 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 45 48 45 8B F0 44 89 44 24 24 40 8A FA 88 54 24 20"},
        {"EquipAccessory", 0x143d9940c, "40 55 53 56 57 41 54 41 56 41 57 48 8D 6C 24 D9 B8 00 01 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 45 1F 41 8B F8 8A DA 48 8B F1 E8 ?? ?? ?? ?? 8B D7 48 8B CE 4C 8B F0"},
        {"RemoveArmor", 0x143d9e1b8, "48 89 5C 24 18 55 56 57 41 54 41 55 41 56 41 57 48 8D 6C 24 D0 B8 30 01 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 45 28 44 8A EA 48 89 4C 24 38 4C 8B F9 E8 ?? ?? ?? ??"},
        {"RemoveAccessory", 0x143d9e0a4, "48 89 5C 24 18 48 89 74 24 20 55 57 41 56 48 8D 6C 24 B9 B8 00 01 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 45 3F 8A DA 48 8B F9 E8 ?? ?? ?? ?? 45 33 F6 48 85 C0"},
        {"SummonEquip", 0x14178e524, "48 89 5C 24 20 55 56 57 41 54 41 55 41 56 41 57 48 8D AC 24 30 FF FF FF B8 D0 01 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 85 C8 00 00 00"},
        {"SkillBlockSet", 0x143d9d28c, "40 55 53 56 57 41 56 48 8D 6C 24 D1 B8 00 01 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 45 1F 41 8B F1 49 8B D8 E8 ?? ?? ?? ??"},
        {"SkillKeyLookup", 0x143d70bd0, "48 89 5C 24 08 55 48 8B EC B8 70 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B DA 48 8D 4D B0 48 8D 15 ?? ?? ?? ?? 45 33 C0 E8 ?? ?? ?? ?? 48 8D 0D ?? ?? ?? ??"},
        {"SummonRemove", 0x14178e764, "48 89 5C 24 18 48 89 74 24 20 55 57 41 56 48 8D 6C 24 B9 B8 00 01 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 45 3F 40 8A F2"},
    };
    constexpr size_t SiteCount = std::size(EpicSites);
    static_assert(std::size(SteamSites) == SiteCount);
    enum SiteIndex { SaveData, RecordSet, PartyManager, PartyBlock, UpdateParameter, RequestDtor,
                     // The game's own Materia transaction (what Materia & Equipment runs for each socket change):
                     TxCtor, TxFill, TxCheck, TxEdit, TxRefresh, TxCommit, TxDtor,
                     // The game's own gear changes (what Materia & Equipment's weapon/armour/accessory lists call, each
                     // with its own stat refresh): (party manager, member, weapon copy / gear stack); removes take no ID.
                     EquipWeapon, EquipArmor, EquipAccessory, RemoveArmor, RemoveAccessory,
                     // The Summon slot, as Set Materia changes it (turn 16 watchpoints): (party manager, member, Materia
                     // copy) and (party manager, member). Each sets the copy's owner byte and refreshes the stats with
                     // the Summon's bonuses itself.
                     SummonEquip,
                     // Weapon skills, as Set Materia's Weapon Skills row changes them (turn 15/16): the game stores the
                     // skill's ID in the weapon record, then (party manager, member, the block's weapon key, slot, skill
                     // key or 0) puts the key in the party block and refreshes. Skill keys come from the game's ID->key
                     // map, found through the game's own key->ID lookup (its two rip-relative addresses).
                     SkillBlockSet, SkillKeyLookup,
                     SummonRemove };

    using SaveDataFn = uint8_t*(__fastcall*)();
    using RecordSetFn = uint8_t(__fastcall*)();
    using ManagerFn = void*(__fastcall*)();
    using BlockFn = uint8_t*(__fastcall*)(void* manager, uint8_t player_type);
    struct Request { alignas(16) uint8_t bytes[0x100]; };
    using UpdateFn = void(__fastcall*)(uint8_t* block, Request* request);
    using RequestDtorFn = void(__fastcall*)(Request* request);

    struct State
    {
        std::mutex mutex;                 // Lua calls come from UE4SS threads and hook callbacks
        uintptr_t base{};
        const Site* sites{};
        std::string build{"unchecked"};
        std::string status{"not started"};
        DWORD hook_thread{};              // the thread the Equip window's hooks ran on (MateriaLoadoutsNativeMarkGameThread)
        uint64_t applies{}, refreshes{}, owner_fixes{}, transactions{}, gear_changes{}, summon_changes{}, skill_changes{};
        std::string last_apply{"none"};
        // File writes, done on their own thread.
        std::mutex file_mutex;
        std::condition_variable file_wake;
        std::deque<std::pair<std::wstring, std::string>> file_queue;
        std::string file_status{"none"};
    };
    State* g{};

    template <class F> F At(SiteIndex i) { return reinterpret_cast<F>(g->sites[i].va - ImageBase + g->base); }

    // ---- SEH-guarded primitives (plain data only inside __try) ----
    bool ByteAt(uintptr_t at, uint8_t& out) { __try { out = *reinterpret_cast<const uint8_t*>(at); return true; } __except (1) { return false; } }
    bool CallSaveData(uint8_t*& out) { __try { out = At<SaveDataFn>(SaveData)(); return true; } __except (1) { return false; } }
    bool CallRecordSet(uint8_t& out) { __try { out = At<RecordSetFn>(RecordSet)(); return true; } __except (1) { return false; } }
    bool Copy(void* dst, const void* src, size_t n) { __try { memcpy(dst, src, n); return true; } __except (1) { return false; } }
    bool Store32(uint8_t* at, int32_t v) { __try { *reinterpret_cast<int32_t*>(at) = v; return true; } __except (1) { return false; } }
    bool Store8(uint8_t* at, uint8_t v) { __try { *at = v; return true; } __except (1) { return false; } }
    bool CallRefresh(uint8_t player_type)
    {
        __try {
            void* manager = At<ManagerFn>(PartyManager)();
            if (!manager) return false;
            uint8_t* block = At<BlockFn>(PartyBlock)(manager, player_type);
            if (!block) return false;
            Request r{};
            // The game's own requests (turn 15, write watchpoints on changes made by hand): weapon skills and Summon
            // changes each go through the game's own functions, which set their own flags (+0xbe, +0xb8). Summon changes go through the game's own functions (SummonEquip/SummonRemove): +0xb8,
            // which the Summon removal sets, drops the Summon's bonuses, so on any other refresh it wiped an equipped
            // Summon's stats (turn 16).
            r.bytes[0xbd] = 1;   // recompute status
            r.bytes[0xbf] = 1;   // re-apply skills: equipment entries, materia lists, resistances
            *reinterpret_cast<uint8_t**>(r.bytes + 0xc8) = block;
            At<UpdateFn>(UpdateParameter)(block, &r);
            At<RequestDtorFn>(RequestDtor)(&r);
            return true;
        } __except (1) { return false; }
    }

    int Hex(char c) { return c >= '0' && c <= '9' ? c - '0' : c >= 'A' && c <= 'F' ? c - 'A' + 10 : c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1; }
    bool Matches(const Site& s)
    {
        uintptr_t at = s.va - ImageBase + g->base;
        for (const char* p = s.bytes;;) {
            while (*p == ' ') ++p;
            if (!*p) return true;
            if (p[0] == '?' && p[1] == '?') { ++at; p += 2; continue; }   // a call or rip displacement, left open
            const int hi = Hex(p[0]), lo = hi < 0 ? -1 : Hex(p[1]);
            uint8_t got = 0;
            if (lo < 0 || !ByteAt(at++, got) || got != uint8_t(hi * 16 + lo)) return false;
            p += 2;
        }
    }

    // ---- Which thread this is ----
    // This game calls ProcessEvent from task-graph worker threads, and UE4SS 3.0.1 runs ExecuteInGameThread work on
    // whichever thread calls next (cookbook, "Which thread you're on"; game turn 4: 7 of 10 dev applies queued that way
    // landed off the thread the Equip window's hooks run on). The async loader keeps per-thread state in a TLS slot
    // only on the game thread and the loading thread; Junon Colosseum's helper found the slot (FlushLoading reads it
    // with mov ecx,[rip+disp32] at +0xac) and checks it before any engine work. Ported from JC
    // (experiments/junon-foyer/native/src/main.cpp, OnGameThread). Epic 1.005's entry was re-checked on the installed
    // exe on 2026-12-02 (the pattern also matches once there, at the function).
    namespace GameThread
    {
        struct LoaderBuild { const char* name; uintptr_t flush_rva; uintptr_t slot_rva; };
        constexpr LoaderBuild Builds[] = {
            {"epic-1.005", 0x795590, 0x8640bbc},
            {"steam-1.005", 0x795590, 0x8640b7c},    // checked on the installed Steam exe, 2026-12-03 (tools/check_steam_sites.py)
            {"steam-2025-01", 0x872a58, 0x870e42c},
        };
        constexpr const char* FlushPattern =
            "48 89 5C 24 08 48 89 6C 24 10 56 57 41 56 B8 40 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 C5 F8 29 74 24 30 8B FA";
        const DWORD* slot = nullptr;
        std::string how = "not checked";

        bool ReadsSlot(const uint8_t* fn, const uint8_t* want)
        {
            __try {
                if (fn[0xac] != 0x8B || fn[0xad] != 0x0D) return false;
                int32_t disp;
                memcpy(&disp, fn + 0xae, 4);
                return fn + 0xac + 6 + disp == want;
            } __except (1) { return false; }
        }
        // The one place in .text where the pattern matches (an RVA), or 0 for none or more than one.
        uintptr_t UniqueInText(uintptr_t base, const char* pattern)
        {
            std::vector<int> want;
            for (const char* p = pattern; *p;) {
                if (*p == ' ') { ++p; continue; }
                if (*p == '?') { want.push_back(-1); while (*p == '?') ++p; continue; }
                want.push_back(int(strtoul(p, nullptr, 16)));
                while (*p && *p != ' ') ++p;
            }
            const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
            const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
            const auto* section = IMAGE_FIRST_SECTION(nt);
            for (unsigned i = 0; i < nt->FileHeader.NumberOfSections; ++i, ++section) {
                if (memcmp(section->Name, ".text", 5) != 0) continue;
                const uint8_t* start = reinterpret_cast<const uint8_t*>(base) + section->VirtualAddress;
                const size_t size = section->Misc.VirtualSize;
                if (want.empty() || want[0] < 0 || want.size() > size) return 0;
                const uint8_t* last = start + size - want.size();
                uintptr_t found = 0;
                for (const uint8_t* p = start; p <= last; ++p) {
                    p = static_cast<const uint8_t*>(memchr(p, want[0], size_t(last - p) + 1));
                    if (!p) break;
                    size_t k = 1;
                    while (k < want.size() && (want[k] < 0 || p[k] == uint8_t(want[k]))) ++k;
                    if (k == want.size()) {
                        if (found) return 0;
                        found = section->VirtualAddress + uintptr_t(p - start);
                    }
                }
                return found;
            }
            return 0;
        }
        // Once, while the mod starts: the known builds first, the pattern otherwise.
        void Find(uintptr_t base)
        {
            const auto* b = reinterpret_cast<const uint8_t*>(base);
            for (const auto& build : Builds)
                if (ReadsSlot(b + build.flush_rva, b + build.slot_rva)) {
                    slot = reinterpret_cast<const DWORD*>(b + build.slot_rva);
                    how = build.name;
                    return;
                }
            const uintptr_t flush = UniqueInText(base, FlushPattern);
            if (flush) {
                int32_t disp{};
                memcpy(&disp, b + flush + 0xae, 4);
                const uintptr_t derived = flush + 0xac + 6 + disp;
                if (ReadsSlot(b + flush, b + derived)) {
                    slot = reinterpret_cast<const DWORD*>(b + derived);
                    how = "found by pattern";
                    return;
                }
            }
            how = "the loader's thread slot wasn't found; applies stay off";
        }
        // True on the game thread (and the loading thread, which never runs the Equip window's hooks).
        bool On()
        {
            if (!slot) return false;
            DWORD index{};
            __try { index = *slot; } __except (1) { return false; }
            if (index >= 1088) return false;   // TLS_MINIMUM_AVAILABLE + expansion slots
            return TlsGetValue(index) != nullptr;
        }
    }

    void Check()
    {
        g->base = reinterpret_cast<uintptr_t>(GetModuleHandleW(nullptr));
        const Site* builds[] = {EpicSites, SteamSites};
        const char* names[] = {"Epic 1.005", "Steam 1.005"};
        for (int b = 0; b < 2; ++b) {
            g->sites = builds[b];
            bool all = true;
            for (size_t i = 0; i < SiteCount && all; ++i) all = Matches(builds[b][i]);
            if (all) { g->build = names[b]; g->status = "ok"; GameThread::Find(g->base); return; }
        }
        g->sites = nullptr;
        g->build = "unknown";
        g->status = "this game build isn't one Materia Loadouts knows (Steam or Epic 1.005); it stays off";
    }

    // ---- Snapshot (the text itself: snapshot.hpp) ----
    // Copies the parts of the save block the snapshot needs. False when no save is loaded or memory can't be read.
    bool ReadBlock(std::vector<uint8_t>& block, uint8_t*& save, uint8_t& set, std::string& why)
    {
        if (!CallSaveData(save) || !save) { why = "no save loaded"; return false; }
        if (!CallRecordSet(set)) { why = "record set unreadable"; return false; }
        block.assign(BlockSpan, 0);
        if (!Copy(block.data(), save, BlockSpan)) { why = "save block unreadable"; return false; }
        return true;
    }

    std::vector<int> ParseFlags(const std::string& s)
    {
        std::vector<int> out;
        std::stringstream in(s);
        for (std::string part; std::getline(in, part, ',');) out.push_back(part.empty() ? -1 : std::atoi(part.c_str()));
        return out;
    }

    std::string Take(const RC::LuaMadeSimple::Lua& lua)
    {
        if (lua.get_stack_size() < 1 || !lua.is_string()) return {};
        return std::string(lua.get_string());   // copied before anything else can run
    }

    // ---- The game's Materia transaction ----
    constexpr size_t TxSize = 0x1000;                          // the game reserves 0xc40 on its stack
    constexpr size_t TxKind = 0, TxMember = 1, TxCopy = 4, TxSocket = 8, TxError = 0xc;
    constexpr size_t TxEntries = 0x20, TxEntrySize = 0xc0;    // 15 members
    constexpr size_t TxArmorNew = 0x18, TxArmorOld = 0x38, TxWeaponNew = 0x68, TxWeaponOld = 0x88;
    enum TxKinds : uint8_t { TxEquipWeapon = 0, TxEquipArmor = 1, TxRemoveWeapon = 2, TxRemoveArmor = 3 };
    using TxFn = void(__fastcall*)(uint8_t* tx);
    bool TxCall(SiteIndex i, uint8_t* tx) { __try { At<TxFn>(i)(tx); return true; } __except (1) { return false; } }
    int32_t TxSlot(const uint8_t* tx, int m, int row, int k)
    {
        int32_t v;
        memcpy(&v, tx + TxEntries + size_t(m) * TxEntrySize + (row == 0 ? TxWeaponNew : TxArmorNew) + 4 * size_t(k), 4);
        return v;
    }
    bool TxSame(const uint8_t* tx, const int32_t (&target)[Members][2][Sockets], int& off)
    {
        off = 0;
        for (int m = 0; m < Members; ++m)
            for (int r = 0; r < 2; ++r)
                for (int k = 0; k < Sockets; ++k) off += TxSlot(tx, m, r, k) != target[m][r][k];
        for (int m = Members; m < int(MembersPerSet); ++m) {   // guests and unused records never change
            const uint8_t* e = tx + TxEntries + size_t(m) * TxEntrySize;
            off += memcmp(e + TxWeaponNew, e + TxWeaponOld, 32) != 0 || memcmp(e + TxArmorNew, e + TxArmorOld, 32) != 0;
        }
        return off == 0;
    }
    // Puts every character's sockets as target through the game's own edit, refresh and commit. Equips first (a copy
    // another character holds is taken, as in the menu), then removals; a few passes, because the game may swap.
    bool SocketTransaction(const int32_t (&target)[Members][2][Sockets], const std::vector<uint8_t>& block, uint8_t set,
                           std::string& why)
    {
        bool any = false;
        for (int m = 0; m < Members && !any; ++m)
            for (int r = 0; r < 2 && !any; ++r)
                for (int k = 0; k < Sockets && !any; ++k)
                    any = I32(block, MemberRecords + (size_t(set) * MembersPerSet + m) * MemberSize +
                                     (r == 0 ? WeaponSockets : ArmorSockets) + 4 * size_t(k)) != target[m][r][k];
        if (!any) return true;
        std::unique_ptr<uint8_t[]> buffer(new uint8_t[TxSize + 64]());
        uint8_t* tx = reinterpret_cast<uint8_t*>((reinterpret_cast<uintptr_t>(buffer.get()) + 63) & ~uintptr_t(63));
        if (!TxCall(TxCtor, tx)) { why = "the game's Materia change couldn't start"; return false; }
        bool ok = TxCall(TxFill, tx);
        int off = 0;
        for (int pass = 0; ok && pass < 3 && !TxSame(tx, target, off); ++pass) {
            for (int removing = 0; ok && removing < 2; ++removing)
                for (int m = 0; ok && m < Members; ++m)
                    for (int r = 0; ok && r < 2; ++r)
                        for (int k = 0; ok && k < Sockets; ++k) {
                            const int32_t want = target[m][r][k], now = TxSlot(tx, m, r, k);
                            if (want == now || (want == -1) != (removing == 1)) continue;
                            tx[TxKind] = removing ? (r == 0 ? TxRemoveWeapon : TxRemoveArmor) : (r == 0 ? TxEquipWeapon : TxEquipArmor);
                            tx[TxMember] = uint8_t(m);
                            memcpy(tx + TxCopy, &want, 4);
                            const int32_t socket = k;
                            memcpy(tx + TxSocket, &socket, 4);
                            tx[TxError] = 0;
                            ok = TxCall(TxCheck, tx);
                            if (ok && tx[TxError]) {
                                why = "the game refused a socket change (character " + std::to_string(m) + ", socket " +
                                      std::to_string(k + 1) + ", flags " + std::to_string(int(tx[TxError])) + ")";
                                ok = false;
                            }
                            ok = ok && TxCall(TxEdit, tx);
                        }
        }
        if (ok && !TxSame(tx, target, off)) {
            why = "the game's Materia change came out different (" + std::to_string(off) + " sockets); nothing was changed";
            ok = false;
        }
        if (ok) ok = TxCall(TxRefresh, tx) && TxCall(TxCommit, tx);
        else if (why.empty()) why = "the game's Materia change failed; nothing was changed";
        TxCall(TxDtor, tx);
        if (ok) ++g->transactions;
        g->last_apply = ok ? "transaction ok" : why;
        return ok;
    }

    // ---- The game's gear changes ----
    using GearFn = void(__fastcall*)(void* manager, uint8_t member, int32_t id);
    using GearRemoveFn = void(__fastcall*)(void* manager, uint8_t member);
    bool CallManager(void*& out) { __try { out = At<ManagerFn>(PartyManager)(); return true; } __except (1) { return false; } }
    bool GearCall(SiteIndex i, void* manager, uint8_t member, int32_t id)
    {
        __try {
            if (i == RemoveArmor || i == RemoveAccessory) At<GearRemoveFn>(i)(manager, member);
            else At<GearFn>(i)(manager, member, id);
            return true;
        } __except (1) { return false; }
    }
    using SummonEquipFn = void(__fastcall*)(void* manager, uint8_t member, int32_t copy);
    using SummonRemoveFn = void(__fastcall*)(void* manager, uint8_t member);
    // The Summon slot through the game: a Materia copy, or -1 to empty it.
    bool SummonSet(void* manager, uint8_t member, int32_t copy)
    {
        __try {
            if (copy == -1) At<SummonRemoveFn>(SummonRemove)(manager, member);
            else At<SummonEquipFn>(SummonEquip)(manager, member, copy);
            return true;
        } __except (1) { return false; }
    }
    // Weapon skills. The block a member's stats come from keeps each weapon-skill slot as an 8-byte key at +0x20c4
    // (0 = empty) and the worn weapon's key at +0x3b0.
    constexpr size_t BlockWeaponKey = 0x3b0, BlockSkillKeys = 0x20c4, SkillEntrySize = 20;
    using SkillBlockFn = void(__fastcall*)(void* manager, uint8_t member, uint64_t weapon_key, int32_t slot, uint64_t skill_key);
    bool BlockKeys(uint8_t* block, uint64_t& weapon, uint64_t skills[8])
    {
        __try {
            weapon = *reinterpret_cast<const uint64_t*>(block + BlockWeaponKey);
            for (int k = 0; k < 8; ++k) skills[k] = *reinterpret_cast<const uint64_t*>(block + BlockSkillKeys + 8 * size_t(k));
            return true;
        } __except (1) { return false; }
    }
    bool CallBlock(void* manager, uint8_t member, uint8_t*& out)
    {
        __try { out = At<BlockFn>(PartyBlock)(manager, member); return true; } __except (1) { return false; }
    }
    bool SkillBlockCall(void* manager, uint8_t member, uint64_t weapon_key, int32_t slot, uint64_t skill_key)
    {
        __try { At<SkillBlockFn>(SkillBlockSet)(manager, member, weapon_key, slot, skill_key); return true; } __except (1) { return false; }
    }
    // The game's skill map: a sparse array of {int32 ID, 8-byte key, hash links} (20 bytes) whose data pointer and
    // allocation bits the key->ID lookup addresses rip-relative (lea rdx at +0x1d: the bits; lea rcx at +0x2c: the
    // array). ID -> key by walking the allocated entries; 0 when the ID isn't there.
    bool SkillKey(int32_t id, uint64_t& key)
    {
        key = 0;
        __try {
            const uint8_t* fn = reinterpret_cast<const uint8_t*>(At<void*>(SkillKeyLookup));
            const uint8_t* bits_at = fn + 0x24 + *reinterpret_cast<const int32_t*>(fn + 0x20);
            const uint8_t* array_at = fn + 0x33 + *reinterpret_cast<const int32_t*>(fn + 0x2f);
            if (bits_at != array_at + 0x10) return false;                  // the layout this reads isn't the one checked
            const uint8_t* data = *reinterpret_cast<const uint8_t* const*>(array_at);
            const uint32_t* secondary = *reinterpret_cast<const uint32_t* const*>(bits_at + 0x10);
            const uint32_t* words = secondary ? secondary : reinterpret_cast<const uint32_t*>(bits_at);
            const int32_t count = *reinterpret_cast<const int32_t*>(bits_at + 0x18);
            if (!data || count < 0 || count > 100000) return false;
            for (int32_t i = 0; i < count; ++i) {
                if (!(words[i >> 5] & (1u << (i & 31)))) continue;
                const uint8_t* e = data + size_t(i) * SkillEntrySize;
                if (*reinterpret_cast<const int32_t*>(e) == id) { key = *reinterpret_cast<const uint64_t*>(e + 4); return key != 0; }
            }
            return true;
        } __except (1) { return false; }
    }
    // Puts one piece on a member through the game: field 'w' weapon copy, 'a' armour stack, 'x' accessory stack;
    // -1 removes armour/accessory (a weapon can't be removed).
    bool GearSet(void* manager, uint8_t member, char field, int32_t id)
    {
        if (field == 'w') return id != -1 && GearCall(EquipWeapon, manager, member, id);
        if (field == 'a') return GearCall(id == -1 ? RemoveArmor : EquipArmor, manager, member, id);
        if (field == 'x') return GearCall(id == -1 ? RemoveAccessory : EquipAccessory, manager, member, id);
        return false;
    }

    // MateriaLoadoutsNativeStatus() -> status ("ok" when usable), build, applies, refreshes, file status
    int LuaStatus(const RC::LuaMadeSimple::Lua& lua)
    {
        std::lock_guard guard(g->mutex);
        lua.set_string(g->status);
        lua.set_string(g->build);
        lua.set_integer(int64_t(g->applies));
        lua.set_integer(int64_t(g->refreshes));
        std::lock_guard fguard(g->file_mutex);
        lua.set_string(g->file_status);
        lua.set_integer(int64_t(g->transactions));
        lua.set_integer(int64_t(g->owner_fixes));
        lua.set_string(g->last_apply);
        lua.set_string(GameThread::how);
        return 9;
    }

    // MateriaLoadoutsNativeBlockSkills(member) -> "<weapon key> <slot keys x8>" in hex from the member's party block, and
    // the IDs those keys map to ("-" when none): for the dev probe that compares the mod's skill changes with the game's.
    int LuaBlockSkills(const RC::LuaMadeSimple::Lua& lua)
    {
        const int member = lua.get_stack_size() >= 1 && lua.is_integer() ? int(lua.get_integer()) : 0;
        void* manager{}; uint8_t* blk{}; uint64_t wkey{}; uint64_t keys[8]{};
        if (member < 0 || member >= Members || !CallManager(manager) || !manager || !CallBlock(manager, uint8_t(member), blk) ||
            !blk || !BlockKeys(blk, wkey, keys)) { lua.set_nil(); return 1; }
        char buf[32];
        std::snprintf(buf, sizeof buf, "%llx", (unsigned long long)wkey);
        std::string out = buf;
        for (uint64_t k : keys) { std::snprintf(buf, sizeof buf, " %llx", (unsigned long long)k); out += buf; }
        lua.set_string(out);
        return 1;
    }

    // MateriaLoadoutsNativeMemberPrint(member) -> a CRC of what that character wears, or nil: their 256-byte record
    // (gear, Summon, 16 sockets), each socketed or Summon Materia's id, item and level, and the worn weapon's 8 skill
    // slots. A few dozen reads, no copy of the block: the overview compares it on each selection to notice changes made
    // by hand (turn 24 Steam: back from Set Materia the window state was already 4 on that hook).
    int LuaMemberPrint(const RC::LuaMadeSimple::Lua& lua)
    {
        const int m = lua.get_stack_size() >= 1 && lua.is_integer() ? int(lua.get_integer()) : -1;
        uint8_t* save{};
        uint8_t set{};
        if (m < 0 || m >= Members || !CallSaveData(save) || !save || !CallRecordSet(set)) { lua.set_nil(); return 1; }
        std::vector<char> buf;
        buf.reserve(512);
        auto take = [&](size_t at, size_t n) {
            const size_t old = buf.size();
            buf.resize(old + n);
            return Copy(buf.data() + old, save + at, n);
        };
        const size_t rec = MemberRecords + (size_t(set) * MembersPerSet + size_t(m)) * MemberSize;
        bool ok = take(rec, MemberSize);
        auto at32 = [&](size_t off) { int32_t v{}; std::memcpy(&v, buf.data() + off, 4); return v; };
        for (int k = 0; ok && k < 2 * Sockets + 1; ++k) {
            const int32_t copy = k < Sockets ? at32(WeaponSockets + 4 * size_t(k))
                               : k < 2 * Sockets ? at32(ArmorSockets + 4 * size_t(k - Sockets)) : at32(SummonCopy);
            if (copy >= MateriaBase && copy < MateriaBase + MaxCopies) {
                const size_t mat = MateriaRecords + size_t(copy - MateriaBase) * MateriaSize;
                ok = take(mat, 8) && take(mat + MateriaLevel, 1);
            }
        }
        const int32_t weapon = ok ? at32(WeaponCopy) : 0;
        if (ok && weapon >= WeaponBase && weapon < WeaponBase + MaxWeapons)
            ok = take(WeaponRecords + size_t(weapon - WeaponBase) * WeaponSize + WeaponSkills, 32);
        if (!ok) { lua.set_nil(); return 1; }
        lua.set_integer(int64_t(Crc32(buf.data(), buf.size())));
        return 1;
    }

    // MateriaLoadoutsNativeRead(flags) -> snapshot text, or nil and why. flags: "160,161,..." per member.
    int LuaRead(const RC::LuaMadeSimple::Lua& lua)
    {
        const std::string flags = Take(lua);
        std::lock_guard guard(g->mutex);
        if (g->status != "ok") { lua.set_nil(); lua.set_string(g->status); return 2; }
        std::vector<uint8_t> block;
        uint8_t* save{};
        uint8_t set{};
        std::string why;
        if (!ReadBlock(block, save, set, why)) { lua.set_nil(); lua.set_string(why); return 2; }
        lua.set_string(Snapshot(block, set, ParseFlags(flags)));
        return 1;
    }

    // MateriaLoadoutsNativeApply(flags, plan[, whole]) -> "ok" or "partly" and the new snapshot's header line ("ml2
    // <hash> <set>"; the whole snapshot when whole is true), or "refused" and why.
    // The plan (ml_model.encode) names the snapshot hash it was made on; anything changed since, and nothing is written.
    // Only from inside one of the Equip window's own UFunction hooks: the thread must have the async loader's game-thread
    // state and be the one those hooks ran on (MateriaLoadoutsNativeMarkGameThread). ExecuteInGameThread work doesn't
    // qualify: it runs on whichever thread calls ProcessEvent next.
    int LuaApply(const RC::LuaMadeSimple::Lua& lua)
    {
        const std::string flags = Take(lua);
        const std::string plan = Take(lua);
        const bool whole = lua.get_stack_size() >= 1 && lua.is_bool() && lua.get_bool();
        std::lock_guard guard(g->mutex);
        auto refuse = [&](const std::string& why) { lua.set_string("refused"); lua.set_string(why); return 2; };
        if (g->status != "ok") return refuse(g->status);
        if (!GameThread::slot) return refuse(GameThread::how);
        if (!g->hook_thread) return refuse("open Materia & Equipment first (the game thread isn't known yet)");
        if (GetCurrentThreadId() != g->hook_thread || !GameThread::On()) return refuse("not on the game thread");
        std::vector<uint8_t> block;
        uint8_t* save{};
        uint8_t set{};
        std::string why;
        if (!ReadBlock(block, save, set, why)) return refuse(why);
        if (set != 0) return refuse("only the main story's characters are supported here");
        const std::vector<int> flag_list = ParseFlags(flags);
        const std::string before = SnapshotHead(SnapshotHash(block, set, flag_list), set);

        struct Write { size_t at; int32_t value; bool byte; };
        std::vector<Write> writes;
        bool touched[Members]{};
        // Sockets go through the game's own transaction (below); start from what each character has now.
        int32_t target[Members][2][Sockets];
        for (int m = 0; m < Members; ++m)
            for (int r = 0; r < 2; ++r)
                for (int k = 0; k < Sockets; ++k)
                    target[m][r][k] = I32(block, MemberRecords + (size_t(set) * MembersPerSet + m) * MemberSize +
                                                 (r == 0 ? WeaponSockets : ArmorSockets) + 4 * size_t(k));
        std::vector<std::pair<int32_t, int>> owners;   // what each moved copy's owner byte must say afterwards
        struct Gear { int member; char field; int32_t id; };
        std::vector<Gear> gear;                        // through the game's own equip functions, in plan order
        std::vector<std::pair<int, int32_t>> summons;  // member, Materia copy or -1: through the game's Summon functions
        struct Skill { int32_t weapon; int slot; uint64_t key, old_key; };
        std::vector<Skill> skills;                     // weapon-skill slots: the record write, then the game's block update
        std::stringstream in(plan);
        std::string line;
        if (!std::getline(in, line) || line.rfind("apply\t", 0) != 0) return refuse("no plan");
        if (line.size() < 14 || before.compare(4, 8, line, 6, 8) != 0) return refuse("the Materia changed since the preview");
        auto valid_copy = [&](int32_t copy) {
            return copy == -1 || (copy >= MateriaBase && copy < MateriaBase + MaxCopies &&
                                  I32(block, MateriaRecords + size_t(copy - MateriaBase) * MateriaSize) == copy);
        };
        while (std::getline(in, line)) {
            if (line.empty()) continue;
            std::stringstream f(line);
            std::string kind;
            std::getline(f, kind, '\t');
            if (kind == "s") {
                int member{}, slot{}; std::string row; int32_t copy{};
                f >> member >> row >> slot >> copy;
                if (member < 0 || member >= Members || slot < 0 || slot >= Sockets || (row != "w" && row != "a") || !valid_copy(copy))
                    return refuse("bad plan line: " + line);
                target[member][row == "w" ? 0 : 1][slot] = copy;
            } else if (kind == "e") {
                // e <member> <w|a|x> <copy>: the weapon copy, armour stack or accessory stack a character wears.
                int member{}; std::string field; int32_t copy{};
                f >> member >> field >> copy;
                const bool ok_copy = field == "w" ? IsWeapon(block, copy)
                                   : (field == "a" || field == "x") && (copy == -1 || IsGear(block, copy));
                if (member < 0 || member >= Members || !ok_copy) return refuse("bad plan line: " + line);
                if (field == "w" && copy == -1) return refuse("bad plan line: " + line);
                gear.push_back({member, field[0], copy});
            } else if (kind == "k") {
                // k <weapon copy> <slot 0-7> <skill ID or -1>: one weapon-skill slot of that weapon copy.
                int32_t copy{}, skill{}; int slot{};
                f >> copy >> slot >> skill;
                if (!IsWeapon(block, copy) || slot < 0 || slot >= 8) return refuse("bad plan line: " + line);
                uint64_t key = 0;
                if (skill != -1 && (!SkillKey(skill, key) || key == 0)) return refuse("the game doesn't know weapon skill " + std::to_string(skill));
                const size_t at = WeaponRecords + size_t(copy - WeaponBase) * WeaponSize + WeaponSkills + 4 * size_t(slot);
                uint64_t old_key = 0;
                const int32_t old_skill = I32(block, at);
                if (old_skill != -1 && !SkillKey(old_skill, old_key)) return refuse("couldn't read the game's weapon skills");
                writes.push_back({at, skill, false});
                skills.push_back({copy, slot, key, old_key});
            } else if (kind == "S") {
                int member{}; int32_t copy{};
                f >> member >> copy;
                if (member < 0 || member >= Members || !valid_copy(copy)) return refuse("bad plan line: " + line);
                summons.push_back({member, copy});
            } else if (kind == "o") {
                int32_t copy{}; int owner{};
                f >> copy >> owner;
                if (copy == -1 || !valid_copy(copy) || !(owner == NoOwner || (owner >= 0 && owner < Members)))
                    return refuse("bad plan line: " + line);
                owners.push_back({copy, owner});
            } else {
                return refuse("bad plan line: " + line);
            }
        }
        // Gear first (a new weapon or armour changes the socket count the Materia step is checked against), through
        // the game's functions; afterwards every member's three pieces must be as planned, or the old ones go back.
        auto field_at = [&](int m, char field) {
            return MemberRecords + (size_t(set) * MembersPerSet + m) * MemberSize +
                   (field == 'w' ? WeaponCopy : field == 'a' ? ArmorCopy : AccessoryCopy);
        };
        int32_t old_gear[Members][3];
        const char fields[3] = {'w', 'a', 'x'};
        for (int m = 0; m < Members; ++m)
            for (int f = 0; f < 3; ++f) old_gear[m][f] = I32(block, field_at(m, fields[f]));
        void* manager{};
        auto gear_undo = [&]() {
            std::vector<uint8_t> now(BlockSpan);
            if (!manager || !Copy(now.data(), save, BlockSpan)) return;
            for (int m = 0; m < Members; ++m)
                for (int f = 0; f < 3; ++f)
                    if (I32(now, field_at(m, fields[f])) != old_gear[m][f]) GearSet(manager, uint8_t(m), fields[f], old_gear[m][f]);
        };
        if (!gear.empty()) {
            if (!CallManager(manager) || !manager) return refuse("the game's equipment manager isn't there");
            bool gear_ok = true;
            for (const auto& gc : gear) {
                gear_ok = GearSet(manager, uint8_t(gc.member), gc.field, gc.id);
                if (!gear_ok) break;
            }
            std::vector<uint8_t> now(BlockSpan);
            gear_ok = gear_ok && Copy(now.data(), save, BlockSpan);
            for (const auto& gc : gear)
                if (gear_ok && I32(now, field_at(gc.member, gc.field)) != gc.id) gear_ok = false;
            if (!gear_ok) {
                gear_undo();
                return refuse("the game didn't take the equipment change; the old equipment was put back");
            }
            ++g->gear_changes;
            // the Materia step starts from what the game left (an equip can empty sockets past the new socket count)
            if (!Copy(block.data(), save, BlockSpan)) { gear_undo(); return refuse("couldn't read the game's memory"); }
        }
        // Summon slots through the game's own functions (a direct write left the stats stale, turn 14). Empty first
        // every slot that changes and every other holder of a copy that moves, then equip; afterwards each slot must be
        // as planned, or the old Summons go back.
        auto summon_at = [&](int m) { return MemberRecords + (size_t(set) * MembersPerSet + m) * MemberSize + SummonCopy; };
        int32_t old_summon[Members];
        for (int m = 0; m < Members; ++m) old_summon[m] = I32(block, summon_at(m));
        auto summon_undo = [&]() {
            std::vector<uint8_t> now(BlockSpan);
            if (summons.empty() || !manager || !Copy(now.data(), save, BlockSpan)) return;
            for (int m = 0; m < Members; ++m)
                if (I32(now, summon_at(m)) != old_summon[m] && I32(now, summon_at(m)) != -1) SummonSet(manager, uint8_t(m), -1);
            for (int m = 0; m < Members; ++m)
                if (I32(now, summon_at(m)) != old_summon[m] && old_summon[m] != -1) SummonSet(manager, uint8_t(m), old_summon[m]);
        };
        if (!summons.empty()) {
            if (!manager && (!CallManager(manager) || !manager)) { gear_undo(); return refuse("the game's equipment manager isn't there"); }
            bool summon_ok = true;
            for (const auto& [member, copy] : summons) {
                if (!summon_ok) break;
                if (old_summon[member] != copy && old_summon[member] != -1) summon_ok = SummonSet(manager, uint8_t(member), -1);
                for (int m = 0; summon_ok && copy != -1 && m < Members; ++m)
                    if (m != member && old_summon[m] == copy) summon_ok = SummonSet(manager, uint8_t(m), -1);
            }
            for (const auto& [member, copy] : summons)
                if (summon_ok && copy != -1 && old_summon[member] != copy) summon_ok = SummonSet(manager, uint8_t(member), copy);
            std::vector<uint8_t> now(BlockSpan);
            summon_ok = summon_ok && Copy(now.data(), save, BlockSpan);
            for (const auto& [member, copy] : summons)
                if (summon_ok && I32(now, summon_at(member)) != copy) summon_ok = false;
            if (!summon_ok) {
                summon_undo();
                gear_undo();
                return refuse("the game didn't take the Summon change; the old equipment was put back");
            }
            ++g->summon_changes;
            if (!Copy(block.data(), save, BlockSpan)) { summon_undo(); gear_undo(); return refuse("couldn't read the game's memory"); }
        }
        // Write everything, then read the block back and confirm each value; on any mismatch put the old values back.
        std::vector<Write> undo;
        for (const auto& w : writes) undo.push_back({w.at, w.byte ? int32_t(block[w.at]) : I32(block, w.at), w.byte});
        bool written = true;
        for (const auto& w : writes) {
            written = w.byte ? Store8(save + w.at, uint8_t(w.value)) : Store32(save + w.at, w.value);
            if (!written) break;
        }
        std::vector<uint8_t> after(BlockSpan);
        bool same = written && Copy(after.data(), save, BlockSpan);
        for (const auto& w : writes) {
            if (!same) break;
            same = w.byte ? after[w.at] == uint8_t(w.value) : I32(after, w.at) == w.value;
        }
        if (!same) {
            for (auto it = undo.rbegin(); it != undo.rend(); ++it)
                it->byte ? Store8(save + it->at, uint8_t(it->value)) : Store32(save + it->at, it->value);
            summon_undo();
            gear_undo();
            return refuse("the game's memory didn't take the change; nothing was kept");
        }
        // Sockets: the game's own transaction, all characters at once; nothing is committed unless every
        // character's new sockets equal the plan.
        std::string tx_why;
        if (!SocketTransaction(target, block, set, tx_why)) {
            for (auto it = undo.rbegin(); it != undo.rend(); ++it)
                it->byte ? Store8(save + it->at, uint8_t(it->value)) : Store32(save + it->at, it->value);
            summon_undo();
            gear_undo();
            return refuse(tx_why);
        }
        // Weapon skills: the records are written (above, as the game's setter stores them); now the game's own block
        // update for each member wearing that weapon, then every touched slot's key must be the planned one; if not, the
        // old skills go back (records and keys) and nothing else is kept.
        bool skills_failed = false;
        if (!skills.empty()) {
            bool skill_ok = (manager || (CallManager(manager) && manager)) && Copy(after.data(), save, BlockSpan);
            auto wearers = [&](int32_t weapon, auto&& each) {
                for (int m = 0; m < Members; ++m)
                    if (I32(after, MemberRecords + (size_t(set) * MembersPerSet + m) * MemberSize + WeaponCopy) == weapon) each(m);
            };
            auto set_keys = [&](bool use_old) {
                bool ok = true;
                for (const auto& sk : skills)
                    wearers(sk.weapon, [&](int m) {
                        uint8_t* blk{}; uint64_t wkey{}; uint64_t keys[8]{};
                        ok = ok && CallBlock(manager, uint8_t(m), blk) && blk && BlockKeys(blk, wkey, keys) &&
                             SkillBlockCall(manager, uint8_t(m), wkey, sk.slot, use_old ? sk.old_key : sk.key);
                    });
                return ok;
            };
            skill_ok = skill_ok && set_keys(false);
            for (const auto& sk : skills)
                wearers(sk.weapon, [&](int m) {
                    uint8_t* blk{}; uint64_t wkey{}; uint64_t keys[8]{};
                    skill_ok = skill_ok && CallBlock(manager, uint8_t(m), blk) && blk && BlockKeys(blk, wkey, keys) &&
                               keys[sk.slot] == sk.key;
                });
            if (!skill_ok) {
                for (auto it = undo.rbegin(); it != undo.rend(); ++it)
                    it->byte ? Store8(save + it->at, uint8_t(it->value)) : Store32(save + it->at, it->value);
                if (manager) set_keys(true);
                skills_failed = true;
                // the sockets are already committed; the caller gets the whole state to show what happened
            } else {
                ++g->skill_changes;
            }
        }
        bool read = Copy(after.data(), save, BlockSpan);
        int mismatched = 0;
        for (int m = 0; m < Members && read; ++m)
            for (int r = 0; r < 2; ++r)
                for (int k = 0; k < Sockets; ++k)
                    if (I32(after, MemberRecords + (size_t(set) * MembersPerSet + m) * MemberSize +
                                   (r == 0 ? WeaponSockets : ArmorSockets) + 4 * size_t(k)) != target[m][r][k]) ++mismatched;
        // The game's edit sets owner bytes itself; a different one is put right (the model's rule: the holder).
        for (const auto& [copy, owner] : owners) {
            const size_t at = MateriaRecords + size_t(copy - MateriaBase) * MateriaSize + MateriaOwner;
            if (read && after[at] != uint8_t(owner)) { Store8(save + at, uint8_t(owner)); ++g->owner_fixes; }
        }
        g->last_apply = skills_failed ? "weapon skills: the game's block didn't take the change; the old skills were put back"
                      : (!read || mismatched) ? "sockets read back differ: " + std::to_string(mismatched) : "ok";
        read = Copy(after.data(), save, BlockSpan);
        ++g->applies;
        for (int m = 0; m < Members; ++m) {
            if (touched[m] && CallRefresh(uint8_t(m))) ++g->refreshes;
        }
        lua.set_string(read && !mismatched && !skills_failed ? "ok" : "partly");
        // "partly": the caller needs the whole state to show what happened.
        if (whole || !read || mismatched || skills_failed) lua.set_string(Snapshot(after, set, flag_list));
        else lua.set_string(SnapshotHead(SnapshotHash(after, set, flag_list), set));
        return 2;
    }

    // ---- File writes, off the game thread ----
    void FileWorker()
    {
        for (;;) {
            std::pair<std::wstring, std::string> job;
            {
                std::unique_lock lock(g->file_mutex);
                g->file_wake.wait(lock, [] { return !g->file_queue.empty(); });
                job = std::move(g->file_queue.front());
                g->file_queue.pop_front();
                // Only the newest write of the same file matters.
                bool newer = false;
                for (const auto& other : g->file_queue) newer = newer || other.first == job.first;
                if (newer) continue;
            }
            std::error_code ec;
            const std::filesystem::path path(job.first);
            std::filesystem::create_directories(path.parent_path(), ec);
            const auto temp = path.wstring() + L".tmp";
            bool ok = false;
            {
                std::ofstream out(temp, std::ios::binary | std::ios::trunc);
                out.write(job.second.data(), std::streamsize(job.second.size()));
                ok = bool(out);
            }
            if (ok && std::filesystem::exists(path, ec)) std::filesystem::copy_file(path, path.wstring() + L".bak", std::filesystem::copy_options::overwrite_existing, ec);
            ok = ok && MoveFileExW(temp.c_str(), path.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
            std::lock_guard lock(g->file_mutex);
            g->file_status = ok ? "saved" : "save failed";
        }
    }

    // MateriaLoadoutsNativeSaveFile(path, text) -> true (queued). The write happens on the helper's own thread.
    int LuaSaveFile(const RC::LuaMadeSimple::Lua& lua)
    {
        const std::string path = Take(lua);
        const std::string text = Take(lua);
        if (path.empty()) { lua.set_bool(false); return 1; }
        const int n = MultiByteToWideChar(CP_UTF8, 0, path.data(), int(path.size()), nullptr, 0);
        std::wstring wide(size_t(n), L'\0');
        MultiByteToWideChar(CP_UTF8, 0, path.data(), int(path.size()), wide.data(), n);
        {
            std::lock_guard lock(g->file_mutex);
            g->file_queue.emplace_back(std::move(wide), text);
            g->file_status = "pending";
        }
        g->file_wake.notify_one();
        lua.set_bool(true);
        return 1;
    }

    // ---- Share codes: the clipboard, on its own thread (clipboard.hpp) ----
    Clipboard::Worker* g_clip{};

    // MateriaLoadoutsNativeClipboardCopy(text) -> true (queued).
    int LuaClipboardCopy(const RC::LuaMadeSimple::Lua& lua)
    {
        std::string text = Take(lua);
        if (text.empty() || text.size() > Clipboard::MaxChars) { lua.set_bool(false); return 1; }
        g_clip->RequestCopy(std::move(text));
        lua.set_bool(true);
        return 1;
    }

    // MateriaLoadoutsNativeClipboardPaste() -> true (queued).
    int LuaClipboardPaste(const RC::LuaMadeSimple::Lua& lua)
    {
        g_clip->RequestPaste();
        lua.set_bool(true);
        return 1;
    }

    // MateriaLoadoutsNativeClipboardResult() -> status, text. status: none, pending, copied, pasted, empty, too long,
    // busy, failed; text only with pasted. A finished result is answered once.
    int LuaClipboardResult(const RC::LuaMadeSimple::Lua& lua)
    {
        auto [status, text] = g_clip->Take();
        lua.set_string(status);
        lua.set_string(text);
        return 2;
    }

    // The same, answered at once, for a button press (the page has no later call to pick a result up from): one try
    // at the clipboard, no waiting; "busy" if another program holds it. Measured in game before relying on it.
    // MateriaLoadoutsNativeClipboardCopyNow(text) -> status; MateriaLoadoutsNativeClipboardPasteNow() -> status, text
    int LuaClipboardCopyNow(const RC::LuaMadeSimple::Lua& lua)
    {
        const std::string text = Take(lua);
        if (text.empty() || text.size() > Clipboard::MaxChars) { lua.set_string("failed"); return 1; }
        lua.set_string(Clipboard::Copy(text, 1));
        return 1;
    }
    int LuaClipboardPasteNow(const RC::LuaMadeSimple::Lua& lua)
    {
        auto [status, text] = Clipboard::Paste(1);
        lua.set_string(status);
        lua.set_string(text);
        return 2;
    }

    // ---- Dev: who writes a save-block field (a hardware write watchpoint, Junon Colosseum's Watch) ----
    // MateriaLoadoutsNativeWatch(kind, a, b, c) arms a write watchpoint on every thread but the arming one; the first
    // eight writes record the writer's address and the game-code return addresses on its stack.
    //   kind "owner" a = Materia copy;  "socket" a = member, b = 0 weapon / 1 armour, c = slot 0-7;
    //   "gear" a = member, b = 0 weapon / 1 armour / 2 accessory;  "off" disarms.
    // MateriaLoadoutsNativeWatchReport() -> text. Inert until called; never called outside dev mode.
    namespace Watch
    {
        struct Hit { uintptr_t rip; uintptr_t stack[24]; };
        Hit hits[8]{};
        volatile LONG count = 0;
        uintptr_t lo = 0, hi = 0, target = 0;
        bool installed = false;
        LONG CALLBACK Handler(PEXCEPTION_POINTERS e)
        {
            if (e->ExceptionRecord->ExceptionCode != EXCEPTION_SINGLE_STEP) return EXCEPTION_CONTINUE_SEARCH;
            CONTEXT* c = e->ContextRecord;
            if (!(c->Dr6 & 1)) return EXCEPTION_CONTINUE_SEARCH;
            const LONG i = InterlockedIncrement(&count) - 1;
            if (i < 8) {
                hits[i].rip = c->Rip;
                const uintptr_t* sp = reinterpret_cast<const uintptr_t*>(c->Rsp);
                int n = 0;
                for (int k = 0; k < 200 && n < 24; k++) {
                    uintptr_t v = 0;
                    __try { v = sp[k]; } __except (1) { break; }
                    if (v >= lo && v < hi) hits[i].stack[n++] = v;
                }
            }
            c->Dr6 = 0;
            if (i >= 7) c->Dr7 &= ~0x000F0003ull;
            return EXCEPTION_CONTINUE_EXECUTION;
        }
        void SetAll(uintptr_t addr, int length_bits, bool on)
        {
            HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
            if (snap == INVALID_HANDLE_VALUE) return;
            THREADENTRY32 te{}; te.dwSize = sizeof(te);
            const DWORD pid = GetCurrentProcessId(), self = GetCurrentThreadId();
            for (BOOL ok = Thread32First(snap, &te); ok; ok = Thread32Next(snap, &te)) {
                if (te.th32OwnerProcessID != pid || te.th32ThreadID == self) continue;
                HANDLE t = OpenThread(THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT | THREAD_SET_CONTEXT, FALSE, te.th32ThreadID);
                if (!t) continue;
                if (SuspendThread(t) != DWORD(-1)) {
                    CONTEXT ctx{}; ctx.ContextFlags = CONTEXT_DEBUG_REGISTERS;
                    if (GetThreadContext(t, &ctx)) {
                        ctx.Dr7 &= ~0x000F0003ull;
                        if (on) { ctx.Dr0 = addr; ctx.Dr7 |= 1ull | (1ull << 16) | (uint64_t(length_bits) << 18); }
                        SetThreadContext(t, &ctx);
                    }
                    ResumeThread(t);
                }
                CloseHandle(t);
            }
            CloseHandle(snap);
        }
    }

    int LuaWatch(const RC::LuaMadeSimple::Lua& lua)
    {
        const std::string kind = Take(lua);
        const int a = lua.get_stack_size() >= 1 && lua.is_integer() ? int(lua.get_integer()) : 0;
        const int b = lua.get_stack_size() >= 1 && lua.is_integer() ? int(lua.get_integer()) : 0;
        const int c = lua.get_stack_size() >= 1 && lua.is_integer() ? int(lua.get_integer()) : 0;
        std::lock_guard guard(g->mutex);
        uint8_t* save{};
        uint8_t set{};
        if (g->status != "ok" || !CallSaveData(save) || !save || !CallRecordSet(set)) { lua.set_bool(false); return 1; }
        uintptr_t addr = 0; int len = 3;
        const size_t rec = MemberRecords + (size_t(set) * MembersPerSet + size_t(a)) * MemberSize;
        if (kind == "owner" && a >= MateriaBase && a < MateriaBase + MaxCopies) {
            addr = uintptr_t(save) + MateriaRecords + size_t(a - MateriaBase) * MateriaSize + 0x10; len = 3;   // level + owner word
        } else if (kind == "socket" && a >= 0 && a < Members && c >= 0 && c < Sockets) {
            addr = uintptr_t(save) + rec + (b == 0 ? WeaponSockets : ArmorSockets) + 4 * size_t(c);
        } else if (kind == "gear" && a >= 0 && a < Members) {
            addr = uintptr_t(save) + rec + (b == 0 ? WeaponCopy : b == 1 ? ArmorCopy : AccessoryCopy);
        } else if (kind == "summon" && a >= 0 && a < Members) {
            addr = uintptr_t(save) + rec + SummonCopy;           // the Summon slot (turn 14: its direct write leaves stats stale)
        } else if (kind == "skill" && a >= WeaponBase && b >= 0 && b < 8) {
            addr = uintptr_t(save) + WeaponRecords + size_t(a - WeaponBase) * WeaponSize + WeaponSkills + 4 * size_t(b);
        } else if (kind != "off") {
            lua.set_bool(false); return 1;
        }
        Watch::lo = g->base; Watch::hi = g->base + 0x9700000;
        if (!Watch::installed && addr) { AddVectoredExceptionHandler(1, Watch::Handler); Watch::installed = true; }
        Watch::count = 0;
        Watch::target = addr;
        memset(Watch::hits, 0, sizeof(Watch::hits));
        // Armed from a thread of its own, so the calling thread (often the game thread) is watched too.
        std::thread([addr, len] { Watch::SetAll(addr, len, addr != 0); }).detach();
        lua.set_bool(true);
        return 1;
    }

    int LuaWatchReport(const RC::LuaMadeSimple::Lua& lua)
    {
        std::ostringstream out;
        out << "target " << std::hex << Watch::target << " hits " << std::dec << Watch::count << "\n";
        for (LONG i = 0; i < Watch::count && i < 8; i++) {
            out << "hit " << i << " rip " << std::hex << (Watch::hits[i].rip - g->base + ImageBase);
            for (auto v : Watch::hits[i].stack) if (v) out << " " << (v - g->base + ImageBase);
            out << std::dec << "\n";
        }
        lua.set_string(out.str());
        return 1;
    }

    // ---- The Loadouts row and page: RebirthUI (ui_bridge.hpp) ----
#include "ui_bridge.hpp"

    // MateriaLoadoutsNativeWindowState(address) -> the Materia & Equipment window's screen state byte (+0x590, read by
    // its key handler), or nil. For the probes: which state each of the screen's pages uses.
    constexpr size_t WindowState = 0x590;
    int LuaWindowState(const RC::LuaMadeSimple::Lua& lua)
    {
        const int64_t address = lua.get_stack_size() >= 1 && lua.is_integer() ? lua.get_integer() : 0;
        uint8_t state = 0;
        if (address && g->status == "ok" && ByteAt(uintptr_t(address) + WindowState, state)) lua.set_integer(state);
        else lua.set_nil();
        return 1;
    }

    // MateriaLoadoutsNativeMarkGameThread() -> true when marked: called by the mod from inside the Equip window's own
    // UFunction hooks, which the game calls on its game thread. Applies run only on the marked thread, and only while
    // it has the loader's game-thread state. A call from any other thread (no loader state) marks nothing.
    int LuaMarkGameThread(const RC::LuaMadeSimple::Lua& lua)
    {
        std::lock_guard guard(g->mutex);
        const bool on = GameThread::On();
        if (on) g->hook_thread = GetCurrentThreadId();
        lua.set_bool(on);
        return 1;
    }

    class Mod : public RC::CppUserModBase
    {
    public:
        Mod()
        {
            ModName = STR("MateriaLoadoutsNative");
            ModVersion = STR("0.1.0");
            ModAuthors = STR("CaitGPT");
            ModDescription = STR("Reads and moves Materia in the save block for Materia Loadouts");
            g = new State();
            std::thread(FileWorker).detach();
            g_clip = new Clipboard::Worker();
            g_clip->Start();
        }

        void on_unreal_init() override
        {
            std::lock_guard guard(g->mutex);
            Check();
            Ui::Start(g->status);   // the bell's guard, before any Lua hook (UE4SS's wrap goes over it)
        }

        // The Lua side starts after the C++ mods, so these exist before its main.lua runs.
        void on_lua_start(StringViewType mod_name, RC::LuaMadeSimple::Lua& lua, RC::LuaMadeSimple::Lua&,
                          RC::LuaMadeSimple::Lua&, std::vector<RC::LuaMadeSimple::Lua*>&) override
        {
            if (mod_name != STR("MateriaLoadouts")) return;
            lua.register_function("MateriaLoadoutsNativeStatus", LuaStatus);
            lua.register_function("MateriaLoadoutsNativeRead", LuaRead);
            lua.register_function("MateriaLoadoutsNativeApply", LuaApply);
            lua.register_function("MateriaLoadoutsNativeSaveFile", LuaSaveFile);
            lua.register_function("MateriaLoadoutsNativeMemberPrint", LuaMemberPrint);
            lua.register_function("MateriaLoadoutsNativeBlockSkills", LuaBlockSkills);
            lua.register_function("MateriaLoadoutsNativeWindowState", LuaWindowState);
            lua.register_function("MateriaLoadoutsNativeMarkGameThread", LuaMarkGameThread);
            lua.register_function("MateriaLoadoutsNativeWatch", LuaWatch);
            lua.register_function("MateriaLoadoutsNativeWatchReport", LuaWatchReport);
            lua.register_function("MateriaLoadoutsNativeClipboardCopy", LuaClipboardCopy);
            lua.register_function("MateriaLoadoutsNativeClipboardPaste", LuaClipboardPaste);
            lua.register_function("MateriaLoadoutsNativeClipboardResult", LuaClipboardResult);
            lua.register_function("MateriaLoadoutsNativeClipboardCopyNow", LuaClipboardCopyNow);
            lua.register_function("MateriaLoadoutsNativeClipboardPasteNow", LuaClipboardPasteNow);
            lua.register_function("MateriaLoadoutsNativeUiStatus", Ui::LuaStatus);
            lua.register_function("MateriaLoadoutsNativeUiStart", Ui::LuaStart);
            lua.register_function("MateriaLoadoutsNativeUiEvents", Ui::LuaEvents);
            lua.register_function("MateriaLoadoutsNativeUiAnswer", Ui::LuaAnswer);
            lua.register_function("MateriaLoadoutsNativeUiRows", Ui::LuaRows);
            lua.register_function("MateriaLoadoutsNativeUiInfo", Ui::LuaInfo);
            lua.register_function("MateriaLoadoutsNativeUiHeader", Ui::LuaHeader);
            lua.register_function("MateriaLoadoutsNativeUiRowValue", Ui::LuaRowValue);
            lua.register_function("MateriaLoadoutsNativeUiChain", Ui::LuaChain);
            lua.register_function("MateriaLoadoutsNativeUiClose", Ui::LuaClose);
            lua.register_function("MateriaLoadoutsNativeUiRefreshStats", Ui::LuaRefreshStats);
            lua.register_function("MateriaLoadoutsNativeUiRefreshOverview", Ui::LuaRefreshOverview);
            lua.register_function("MateriaLoadoutsNativeUiSwallow", Ui::LuaSwallow);
        }
    };
}

#define MOD_EXPORT __declspec(dllexport)
extern "C"
{
    MOD_EXPORT RC::CppUserModBase* start_mod() { return new MateriaLoadoutsNative::Mod(); }
    MOD_EXPORT void uninstall_mod(RC::CppUserModBase* mod) { delete mod; }
}
