// Where the helper's game code is, found at start-up on any build of the game, by name: no address is written here.
// Plain C++ over the address map library (third_party/rebirth_addr, built as ml_addr), so test/sites_test.cpp runs the
// same code on exe files offline. It reads the exe image only (code and .rdata) and writes nothing.
//
// Each function is the map's answer for its name; then its code is checked to be the shape the helper relies on, with
// patterns of at most 16 bytes (call and rip displacements left open), and where the helper depends on an offset inside
// the game's data the pattern covers the instruction that uses it: the record set byte at +0x3d99 of the save block,
// the party manager at +0x490, the 15-member check, the refresh request's +0xbd flag, the transaction's member array
// (+0x20, 0xc0 bytes, 15) and header (+0xbd8), and the header's kind, member, copy and socket fields. Two more things
// come from the code:
//   - the skill map: SkillKeyLookup's two rip-relative lea's (the allocation bits at +0x1d, the array at +0x2c); the
//     bits must sit 0x10 after the array;
//   - the async loader's thread slot (the game-thread check): FlushAsyncLoading must read the map's
//     ue.AsyncLoaderThreadTls with mov ecx, [rip+slot].
// Anything else, and the helper stays off with the reason.
#pragma once
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include "rebirth_addr.h"

namespace MateriaLoadoutsNative
{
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
                     SummonRemove, SiteCount };

    namespace Sites
    {
        // One check of a function's code: span 0, the pattern at fn + at; otherwise it matches exactly once in
        // [fn + at, fn + at + span).
        struct Check { uint16_t at, span; const char* pattern; };
        struct Spec { const char* site; const char* entry; Check checks[4]; };
        inline constexpr Spec Specs[SiteCount] = {
            // xor ecx/eax; cmp [rip+loaded], rcx/rax; je; cmp dword [rip+state], 0xe; lea rax/rcx, [rip+block]; cmov
            {"SaveData", "game.save.SaveData", {{0, 0, "33 C0&F6 48 39 05&C7 ?? ?? ?? ?? 74 ?? 83 3D ?? ?? ??"},
                                                {0x11, 0, "0E 48 8D 05&C7 ?? ?? ?? ?? 48 0F 44&FE C1 C3"}}},
            // ...; mov r10b, [r10+0x3d99]: the record set byte in the save block
            {"RecordSet", "game.save.RecordSet", {{0, 0, "B8 28 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 45 33 DB"},
                                                  {0x10, 0, "4C 39 1D ?? ?? ?? ?? 74 ?? 83 3D ?? ?? ?? ?? 0E"},
                                                  {0x20, 0x20, "8A 92 99 3D 00 00"}}},
            // mov rcx, [rip+G]; ...; mov rax, [rcx+0x490]; ret
            {"PartyManager", "game.party.PartyManager", {{0, 0, "48 8B 0D ?? ?? ?? ?? 33 C0 48 85 C9 74 ?? 48 8B"},
                                                         {0x10, 0, "81 90 04 00 00 C3"}}},
            // (manager, player type): movzx ebx, dl; cmp bl, 15; jae
            {"PartyBlock", "game.party.PartyBlock", {{0, 0, "48 89 5C 24 08 57 B8 20 00 00 00 E8 ?? ?? ?? ??"},
                                                     {0x10, 0, "48 2B E0 0F B6 DA 48 8B F9 80 FB 0F 73"}}},
            // (block, request): reads the request's recompute flag, mov r15b, [rdx+0xbd]
            {"UpdateParameter", "game.party.UpdatePlayerParameter", {{0, 0, "48 89 5C 24 18 55 56 57 41 54 41 55 41 56 41 57"},
                                                                     {0x40, 0x80, "44 8A BA BD 00 00 00"}}},
            {"RequestDtor", "game.request.Dtor", {{0, 0, "48 89 5C 24 08 48 89 6C 24 10 48 89 74 24 18 57"},
                                                  {0x10, 0, "B8 20 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 33 ED 48"}}},
            // lea reg, [tx+0xbd8] (the header)
            {"TxCtor", "game.materia.TxCtor", {{0, 0, "48 89 5C 24 08 48 89"}, {0x20, 0x40, "8D ?? D8 0B 00 00"}}},
            {"TxFill", "game.materia.TxFill", {{0, 0, "40 53 B8 20 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 48"},
                                               {0x10, 0, "83 79 10 00 48 8B D9 74 ?? E8"}}},
            // the header: kind < 4 at +0, member != 16 at +1, copy != -1 at +4
            {"TxCheck", "game.materia.TxCheck", {{0, 0x10, "80 39 04"}, {0, 0x20, "80 79 01 10"}, {0, 0x30, "83 79 04 FF"}}},
            {"TxEdit", "game.materia.TxEdit", {{0, 0, "48 89 5C 24 10 48 89"}, {0, 0x100, "8D ?? D8 0B 00 00"}}},
            // each of the 15 members: cmp bl, 15; jb
            {"TxRefresh", "game.materia.TxRefresh", {{0, 0, "48 89 5C 24 08 57 B8 20 00 00 00 E8 ?? ?? ?? ??"},
                                                     {0x10, 0, "48 2B E0 48 8B F9 32 DB 8A D3 48 8B CF E8"},
                                                     {0x20, 0x20, "80 FB 0F 72"}}},
            {"TxCommit", "game.materia.TxCommit", {{0, 0, "48 89 5C 24 08 48 89 74 24 10 48 89 7C 24 18 55"},
                                                   {0x10, 0, "41 56 41 57 48 8B EC B8 70 00 00 00 E8"},
                                                   {0x21, 0, "48 2B E0 48 83 79 10 00"}}},
            // add rcx, 0xbd8; ...; the member array: 0xc0 bytes, 15 of them
            {"TxDtor", "game.materia.TxDtor", {{0, 0, "40 53 B8 20 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 48"},
                                               {0x10, 0, "8B D9 48 81 C1 D8 0B 00 00 E8"},
                                               {0x20, 0x20, "BA C0 00 00 00"},
                                               {0x20, 0x20, "41 B8 0F 00 00 00"}}},
            {"EquipWeapon", "game.gear.EquipWeapon", {{0, 0, "48 89 5C 24 20 55 56 57 41 54 41 55 41 56 41 57"},
                                                      {0x10, 0, "48 8D 6C 24 B0 B8 50 01 00 00 E8 ?? ?? ?? ?? 48"}}},
            {"EquipArmor", "game.gear.EquipArmor", {{0, 0, "48 89 5C 24 20 55 56 57 41 54 41 55 41 56 41 57"},
                                                    {0x10, 0, "48 8D 6C 24 B0 B8 50 01 00 00 E8 ?? ?? ?? ?? 48"}}},
            {"EquipAccessory", "game.gear.EquipAccessory", {{0, 0, "40 55 53 56 57 41 54 41 56 41 57 48 8D 6C 24 D9"},
                                                            {0x10, 0, "B8 00 01 00 00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05"}}},
            {"RemoveArmor", "game.gear.RemoveArmor", {{0, 0, "48 89 5C 24 18 55 56 57 41 54 41 55 41 56 41 57"},
                                                      {0x10, 0, "48 8D 6C 24 D0 B8 30 01 00 00 E8 ?? ?? ?? ?? 48"}}},
            {"RemoveAccessory", "game.gear.RemoveAccessory", {{0, 0, "48 89 5C 24 18 48 89 74 24 20 55 57 41 56 48 8D"},
                                                              {0x10, 0, "6C 24 B9 B8 00 01 00 00 E8 ?? ?? ?? ?? 48 2B E0"}}},
            {"SummonEquip", "game.summon.Equip", {{0, 0, "48 89 5C 24 20 55 56 57 41 54 41 55 41 56 41 57"},
                                                  {0x10, 0, "48 8D AC 24 30 FF FF FF B8 D0 01 00 00 E8 ?? ??"}}},
            {"SkillBlockSet", "game.skill.BlockSet", {{0, 0, "40 55 53 56 57 41 56 48 8D 6C 24 D1 B8 00 01 00"},
                                                      {0x10, 0, "00 E8 ?? ?? ?? ?? 48 2B E0 48 8B 05 ?? ?? ?? ??"}}},
            // ...; lea rcx, [rbp-0x50]; lea rdx, [rip+bits]; xor r8d, r8d; call; lea rcx, [rip+array]
            {"SkillKeyLookup", "game.skill.KeyLookup", {{0, 0, "48 89 5C 24 08 55 48 8B EC B8 70 00 00 00 E8 ??"},
                                                        {0x13, 0, "48 2B E0 48 8B DA 48 8D 4D B0 48 8D 15 ?? ?? ??"},
                                                        {0x24, 0, "45 33 C0 E8 ?? ?? ?? ?? 48 8D 0D ?? ?? ?? ??"}}},
            {"SummonRemove", "game.summon.Remove", {{0, 0, "48 89 5C 24 18 48 89 74 24 20 55 57 41 56 48 8D"},
                                                    {0x10, 0, "6C 24 B9 B8 00 01 00 00 E8 ?? ?? ?? ?? 48 2B E0"}}},
        };

        struct Found
        {
            uintptr_t at[SiteCount]{};              // each function, in the running (or mapped) image
            uintptr_t skill_array = 0, skill_bits = 0;
            uintptr_t flush = 0, loader_slot = 0;   // FlushAsyncLoading and the TLS slot index it reads
        };

        namespace detail
        {
            inline bool Read(uintptr_t at, void* out, size_t n)
            {
                if(!ml_addr::rva_of(at) || !ml_addr::rva_of(at + n - 1)) return false;
                std::memcpy(out, reinterpret_cast<const void*>(at), n);
                return true;
            }
            inline uintptr_t Rel32(uintptr_t insn, int dispAt, int length)
            {
                int32_t d = 0;
                return Read(insn + dispAt, &d, 4) ? insn + length + d : 0;
            }
            inline std::string Hex(uintptr_t v)
            {
                char b[32];
                std::snprintf(b, sizeof b, "0x%llx", static_cast<unsigned long long>(ml_addr::rva_of(v)));
                return b;
            }
            inline int Count(uintptr_t from, size_t span, const char* pattern)
            {
                int n = 0;
                for(size_t i = 0; i < span; ++i) n += ml_addr::pattern_at(from + i, pattern);
                return n;
            }
            inline bool Name(const char* name, uintptr_t& out, std::string& why)
            {
                const auto r = ml_addr::resolve(name);
                if(!r) { why = std::string(name) + ": " + ml_addr::status_name(r.status) + " (" + r.detail + ")"; return false; }
                out = r.address;
                return true;
            }
        }

        // Fills f, or says why not. Code reads only; safe to call before the engine has started.
        inline bool Find(Found& f, std::string& why)
        {
            using namespace detail;
            f = Found{};
            for(int i = 0; i < SiteCount; ++i) {
                const Spec& s = Specs[i];
                uintptr_t fn = 0;
                if(!Name(s.entry, fn, why)) return false;
                for(const Check& c : s.checks) {
                    if(!c.pattern) break;
                    const bool ok = c.span ? Count(fn + c.at, c.span, c.pattern) == 1 : ml_addr::pattern_at(fn + c.at, c.pattern);
                    if(!ok) {
                        char at[16];
                        std::snprintf(at, sizeof at, "+0x%x", unsigned(c.at));
                        why = std::string(s.site) + " at " + Hex(fn) + ": not the code expected (" + at + ": " + c.pattern + ")";
                        return false;
                    }
                }
                f.at[i] = fn;
            }
            // The skill map, from SkillKeyLookup's two lea's.
            const uintptr_t lookup = f.at[SkillKeyLookup];
            f.skill_bits = Rel32(lookup + 0x1D, 3, 7);
            f.skill_array = Rel32(lookup + 0x2C, 3, 7);
            if(!f.skill_array || f.skill_bits != f.skill_array + 0x10 || !ml_addr::rva_of(f.skill_bits + 0x1C)) {
                why = "SkillKeyLookup: the skill map is not laid out as expected"; return false;
            }
            // The game-thread check: FlushAsyncLoading reads the loader's TLS slot with mov ecx, [rip+slot].
            if(!Name("ue.FlushAsyncLoading", f.flush, why) || !Name("ue.AsyncLoaderThreadTls", f.loader_slot, why)) return false;
            if(!ml_addr::pattern_at(f.flush, "48 89 5C 24 08 48 89 6C 24 10 56 57 41 56 B8 40")) { why = "FlushAsyncLoading at " + Hex(f.flush) + ": not the code expected"; return false; }
            bool reads = false;
            for(size_t i = 0; i < 0x200 && !reads; ++i)
                reads = ml_addr::pattern_at(f.flush + i, "8B 0D ?? ?? ?? ??") && Rel32(f.flush + i, 2, 6) == f.loader_slot;
            if(!reads) { why = "FlushAsyncLoading does not read the loader's thread slot " + Hex(f.loader_slot); return false; }
            return true;
        }
    }
}
