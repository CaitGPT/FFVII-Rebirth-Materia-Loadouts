// Materia Loadouts Native: the save block layout and the snapshot text, with no UE4SS or Windows dependency, so
// native/test/snapshot_test.cpp can check the text against tools/sav_snapshot.py on real save files offline.
//
// Speed (game turn 3, 2026-12-02): the old std::ostringstream writer took most of the 4.8 ms a read cost on the game
// thread, and an apply built the text twice. This one appends into one reserved string with std::to_chars and hashes
// with a table CRC-32.
#pragma once

#include <array>
#include <charconv>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

namespace MateriaLoadoutsNative
{
    // ---- Save block layout (checked on 3,046 library saves) ----
    constexpr size_t MemberRecords = 0x20, MemberSize = 256, MembersPerSet = 15;
    constexpr size_t ArmorSockets = 0x7C, WeaponSockets = 0xC4, WeaponCopy = 0x9C, ArmorCopy = 0xA0, SummonCopy = 0xA4;
    constexpr size_t MateriaRecords = 0xBFA58, MateriaSize = 32, MateriaOwner = 0x11, MateriaLevel = 0x10;
    constexpr size_t WeaponRecords = 0xB3A40, WeaponSize = 0x60, WeaponId = 0x18, WeaponItem = 0x1C, WeaponSkills = 0x28;
    constexpr size_t AccessoryCopy = 0xA8;
    // The weapon level the Upgrade Weapons screen shows (1-10), an int32. Byte +1 is not it (socket research 2026-12-05).
    constexpr size_t WeaponLevel = 0xBC;
    constexpr int32_t WeaponBase = 300000, MaxWeapons = 256, GearBase = 100000, MaxGear = 4096;
    constexpr size_t GearRecords = 0x4FA5C, GearSize = 32;
    constexpr size_t StoryFlags = 0x448AC;
    constexpr int32_t MateriaBase = 600000, MaxCopies = 4096, Members = 7, Sockets = 8;
    constexpr uint8_t NoOwner = 0x10;
    constexpr size_t BlockSpan = 0x100000;
    static_assert(MateriaRecords + size_t(MaxCopies) * MateriaSize <= BlockSpan);

    inline int32_t I32(const std::vector<uint8_t>& b, size_t at) { int32_t v; std::memcpy(&v, b.data() + at, 4); return v; }

    inline bool IsWeapon(const std::vector<uint8_t>& b, int32_t copy)
    {
        return copy >= WeaponBase && copy < WeaponBase + MaxWeapons &&
               I32(b, WeaponRecords + size_t(copy - WeaponBase) * WeaponSize + WeaponId) == copy;
    }
    inline bool IsGear(const std::vector<uint8_t>& b, int32_t stack)
    {
        return stack >= GearBase && stack < GearBase + MaxGear && I32(b, GearRecords + size_t(stack - GearBase) * GearSize) == stack;
    }

    inline uint32_t Crc32(const char* data, size_t n)
    {
        static const std::array<uint32_t, 256> table = [] {
            std::array<uint32_t, 256> t{};
            for (uint32_t i = 0; i < 256; ++i) {
                uint32_t c = i;
                for (int k = 0; k < 8; ++k) c = (c >> 1) ^ (0xEDB88320u & (0u - (c & 1u)));
                t[i] = c;
            }
            return t;
        }();
        uint32_t c = 0xFFFFFFFFu;
        for (size_t i = 0; i < n; ++i) c = table[(c ^ uint8_t(data[i])) & 0xFFu] ^ (c >> 8);
        return ~c;
    }

    // Appends decimal integers and separators without a stream.
    struct TextOut
    {
        std::string s;
        void num(int64_t v)
        {
            char buf[24];
            const auto r = std::to_chars(buf, buf + sizeof(buf), v);
            s.append(buf, r.ptr);
        }
        void ch(char c) { s.push_back(c); }
        void list(const std::vector<uint8_t>& b, size_t at, int count)
        {
            for (int k = 0; k < count; ++k) {
                if (k) ch(',');
                num(I32(b, at + 4 * size_t(k)));
            }
        }
    };

    // The snapshot text (tools/sav_snapshot.py documents it); flags = the story flag that opens each member's Materia
    // menu (-1: always open). Returns the whole text; hash_out gets the CRC-32 of the body (the lines after the header,
    // without the last newline), which is what a plan names.
    inline std::string Snapshot(const std::vector<uint8_t>& b, uint8_t set, const std::vector<int>& flags, uint32_t* hash_out = nullptr)
    {
        TextOut o;
        o.s.reserve(64 * 1024);
        o.s.append("ml2\t00000000\t");   // the hash is filled in at the end
        o.num(set);
        o.ch('\n');
        const size_t body_at = o.s.size();
        for (int m = 0; m < Members; ++m) {
            const size_t base = MemberRecords + (size_t(set) * MembersPerSet + m) * MemberSize;
            int open = 1;
            if (m < int(flags.size()) && flags[m] >= 0) open = (b[StoryFlags + (size_t(flags[m]) >> 3)] >> (flags[m] & 7)) & 1;
            o.s.append("m\t"); o.num(m);
            o.ch('\t'); o.num(b[base]);
            o.ch('\t'); o.num(I32(b, base + WeaponLevel));
            o.ch('\t'); o.num(I32(b, base + WeaponCopy));
            o.ch('\t'); o.num(I32(b, base + ArmorCopy));
            o.ch('\t'); o.num(I32(b, base + AccessoryCopy));
            o.ch('\t'); o.num(I32(b, base + SummonCopy));
            o.ch('\t'); o.num(open);
            o.ch('\t'); o.list(b, base + WeaponSockets, Sockets);
            o.ch('\t'); o.list(b, base + ArmorSockets, Sockets);
            o.ch('\n');
        }
        // Guests' gear (Zack, Sephiroth): it comes out of the same weapons and stacks, so it isn't free to give away.
        for (int m = Members; m < int(MembersPerSet); ++m) {
            const size_t base = MemberRecords + (size_t(set) * MembersPerSet + m) * MemberSize;
            const int32_t worn[3] = {I32(b, base + WeaponCopy), I32(b, base + ArmorCopy), I32(b, base + AccessoryCopy)};
            if (worn[0] <= 0 && worn[1] <= 0 && worn[2] <= 0) continue;
            o.s.append("n\t"); o.num(m);
            for (int32_t id : worn) { o.ch('\t'); o.num(id); }
            o.ch('\n');
        }
        for (int i = 0; i < MaxWeapons; ++i) {
            if (!IsWeapon(b, WeaponBase + i)) continue;
            const size_t at = WeaponRecords + size_t(i) * WeaponSize;
            uint16_t users{};
            std::memcpy(&users, b.data() + at + 0x22, 2);
            o.s.append("w\t"); o.num(WeaponBase + i);
            o.ch('\t'); o.num(I32(b, at + WeaponItem));
            o.ch('\t'); o.num(users);
            o.ch('\t'); o.list(b, at + WeaponSkills, 8);
            o.ch('\n');
        }
        for (int i = 0; i < MaxGear; ++i) {
            if (!IsGear(b, GearBase + i)) continue;
            const size_t at = GearRecords + size_t(i) * GearSize;
            if (I32(b, at + 4) <= 0) continue;      // empty stacks (item -1) aren't listed: 1,311 of 2,048 lines in a Ch12 save
            o.s.append("g\t"); o.num(GearBase + i);
            o.ch('\t'); o.num(I32(b, at + 4));
            o.ch('\t'); o.num(I32(b, at + 8));
            o.ch('\n');
        }
        for (int i = 0; i < MaxCopies; ++i) {
            const size_t at = MateriaRecords + size_t(i) * MateriaSize;
            if (I32(b, at) != MateriaBase + i) continue;
            o.s.append("c\t"); o.num(MateriaBase + i);
            o.ch('\t'); o.num(I32(b, at + 4));
            o.ch('\t'); o.num(I32(b, at + 8));
            o.ch('\t'); o.num(b[at + MateriaLevel]);
            o.ch('\t'); o.num(b[at + MateriaOwner]);
            o.ch('\n');
        }
        // the hash covers the body without its last newline
        size_t body_end = o.s.size();
        if (body_end > body_at && o.s[body_end - 1] == '\n') --body_end;
        const uint32_t hash = Crc32(o.s.data() + body_at, body_end - body_at);
        static const char hex[] = "0123456789abcdef";
        for (int k = 0; k < 8; ++k) o.s[4 + k] = hex[(hash >> (28 - 4 * k)) & 0xF];
        if (hash_out) *hash_out = hash;
        if (body_end == body_at) o.s.push_back('\n');   // an empty body still ends the text with a newline
        return std::move(o.s);
    }

    // The hash a plan names, for a state the caller doesn't need as text.
    inline uint32_t SnapshotHash(const std::vector<uint8_t>& b, uint8_t set, const std::vector<int>& flags)
    {
        uint32_t hash{};
        Snapshot(b, set, flags, &hash);
        return hash;
    }

    // The header line alone ("ml2\t<hash>\t<set>"), for an answer that doesn't need the whole text.
    inline std::string SnapshotHead(uint32_t hash, uint8_t set)
    {
        char head[32];
        std::snprintf(head, sizeof(head), "ml2\t%08x\t%d\n", hash, int(set));
        return head;
    }
}
