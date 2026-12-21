// Materia Loadouts Native: reads the game's loaded DataObject tables, so socket counts, new gear and new Materia from
// other mods are what the game itself has (FFVII-Modding issue 903), not a copy taken from the vanilla files.
//
// A table in memory is the frozen image the package holds (FFVII-Modding Tools/ff7r-databuilder, DataTable.cs), with
// its names filled in: at +0 the row keys {pointer, count, max} (20 bytes each: FName, entry index, next, bucket),
// at +0x38 the column records {pointer, count, max} (12 bytes: FName, type code), at +0x48 the rows {pointer, count,
// max}, one fixed-size struct per row with the columns in record order. A pointer is (offset from itself << 1) | 1.
// A column named "*_Array" is {pointer, count, max} of its type. Strings are {pointer, count with NUL, max} UTF-16.
//
// The joining is done here, not in Lua, and only rows that differ from the vanilla tables are handed over (Rows below):
// passing every row to Lua and joining there took 70-170 ms offline, far over the hook budget.
//
// Read only. Memory goes through the caller's reader (SEH-guarded in the game, bounds-checked in the test), every
// count is bounded, and anything unexpected fails the whole table: the Lua side then keeps its built-in vanilla data.
// No UE4SS or Windows dependency, so native/test/tables_test.cpp runs it on the vanilla files offline.
#pragma once
#include <algorithm>
#include <cctype>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <functional>
#include <initializer_list>
#include <map>
#include <string>
#include <unordered_set>
#include <vector>

namespace MateriaLoadoutsNative::Tables
{
    using ReadFn = std::function<bool(uintptr_t at, void* out, size_t n)>;
    using NameFn = std::function<bool(uint64_t raw, std::string& out)>;   // raw = FName {comparison index, number}

    constexpr int32_t MaxRows = 100000, MaxColumns = 512, MaxElements = 4096, MaxChars = 4096;
    constexpr int TypeString = 10, TypeName = 11;

    struct Column { std::string name; int type = 0; bool array = false; size_t offset = 0; };

    struct Table
    {
        ReadFn read;
        NameFn name;
        uintptr_t base = 0, keys = 0, entries = 0;
        int32_t rows = 0;
        size_t stride = 0;
        std::vector<Column> columns;
        std::vector<uint8_t> key_bytes, entry_bytes;   // the keys and rows, copied once: a guarded read per field adds up

        static bool Cached(const std::vector<uint8_t>& bytes, uintptr_t from, uintptr_t at, void* out, size_t n)
        {
            if (at < from || n > bytes.size() || at - from > bytes.size() - n) return false;
            std::memcpy(out, bytes.data() + (at - from), n);
            return true;
        }
        template <class T> bool Get(uintptr_t at, T& out) const
        {
            return Cached(entry_bytes, entries, at, &out, sizeof(T)) || Cached(key_bytes, keys, at, &out, sizeof(T)) ||
                   read(at, &out, sizeof(T));
        }
        bool Pointer(uintptr_t at, uintptr_t& out) const
        {
            int64_t p = 0;
            if (!Get(at, p) || !p) return false;
            out = (p & 1) ? uintptr_t(int64_t(at) + (p >> 1)) : uintptr_t(p);
            return true;
        }
        const Column* Find(const char* column) const
        {
            for (const Column& c : columns) if (c.name == column) return &c;
            return nullptr;
        }
        bool RowName(int32_t row, std::string& out, int32_t& entry) const
        {
            uint64_t raw = 0;
            const uintptr_t key = keys + 20 * size_t(row);
            return Get(key, raw) && Get(key + 8, entry) && entry >= 0 && entry < rows && name(raw, out);
        }
    };

    inline size_t SizeOf(int type)
    {
        switch (type) {
        case 1: case 2: case 3: return 1;
        case 4: return 2;
        case 6: case 7: case 9: return 4;
        case 8: case TypeName: return 8;
        case TypeString: return 16;
        default: return 0;
        }
    }

    inline bool Open(uintptr_t base, const ReadFn& read, const NameFn& name, Table& t, std::string& why)
    {
        t = Table{};
        t.read = read;
        t.name = name;
        t.base = base;
        int32_t keys = 0, columns = 0, rows = 0;
        uintptr_t column_at = 0;
        if (!t.Get(base + 8, keys) || !t.Get(base + 0x40, columns) || !t.Get(base + 0x50, rows) ||
            keys <= 0 || keys > MaxRows || rows != keys || columns <= 0 || columns > MaxColumns ||
            !t.Pointer(base, t.keys) || !t.Pointer(base + 0x38, column_at) || !t.Pointer(base + 0x48, t.entries)) {
            why = "not a table";
            return false;
        }
        t.rows = rows;
        size_t offset = 0, widest = 1;
        for (int32_t i = 0; i < columns; ++i) {
            Column c;
            uint64_t raw = 0;
            const uintptr_t record = column_at + 12 * size_t(i);
            int32_t type = 0;
            if (!t.Get(record, raw) || !t.Get(record + 8, type) || !name(raw, c.name) || !SizeOf(type)) {
                why = "column " + std::to_string(i) + " unreadable";
                return false;
            }
            c.type = type;
            c.array = c.name.size() > 6 && c.name.compare(c.name.size() - 6, 6, "_Array") == 0;
            const size_t size = c.array ? 16 : SizeOf(type);
            const size_t align = c.array || type == TypeString ? 8 : type == TypeName ? 4 : SizeOf(type);
            offset = (offset + align - 1) / align * align;
            c.offset = offset;
            offset += size;
            if (align > widest) widest = align;
            t.columns.push_back(std::move(c));
        }
        t.stride = (offset + widest - 1) / widest * widest;
        std::vector<uint8_t> key_bytes(20 * size_t(rows)), entry_bytes(t.stride * size_t(rows));
        if (!read(t.keys, key_bytes.data(), key_bytes.size()) || !read(t.entries, entry_bytes.data(), entry_bytes.size())) {
            why = "rows unreadable";
            return false;
        }
        t.key_bytes = std::move(key_bytes);
        t.entry_bytes = std::move(entry_bytes);
        return true;
    }

    // Appends one value at `at` of the column's element type as text (tabs, newlines and commas become spaces).
    inline bool Value(const Table& t, uintptr_t at, int type, std::string& out)
    {
        auto clean = [&](char c) { out.push_back(c == '\t' || c == '\n' || c == '\r' || c == ',' ? ' ' : c); };
        switch (type) {
        case 1: case 2: { uint8_t v = 0; if (!t.Get(at, v)) return false; out += std::to_string(unsigned(v)); return true; }
        case 3: { int8_t v = 0; if (!t.Get(at, v)) return false; out += std::to_string(int(v)); return true; }
        case 4: { int16_t v = 0; if (!t.Get(at, v)) return false; out += std::to_string(int(v)); return true; }
        case 6: case 7: { int32_t v = 0; if (!t.Get(at, v)) return false; out += std::to_string(v); return true; }
        case 8: { int64_t v = 0; if (!t.Get(at, v)) return false; out += std::to_string(v); return true; }
        case 9: {
            float v = 0;
            if (!t.Get(at, v)) return false;
            char b[48];
            std::snprintf(b, sizeof b, "%.9g", double(v));
            out += b;
            return true;
        }
        case TypeName: {
            uint64_t raw = 0;
            std::string s;
            if (!t.Get(at, raw)) return false;
            if (raw == 0) return true;   // None
            if (!t.name(raw, s)) return false;
            if (s != "None") for (char c : s) clean(c);
            return true;
        }
        case TypeString: {
            int32_t n = 0;
            if (!t.Get(at + 8, n) || n < 0 || n > MaxChars) return false;
            if (n <= 1) return true;
            uintptr_t data = 0;
            if (!t.Pointer(at, data)) return false;
            for (int32_t i = 0; i < n - 1; ++i) {
                uint16_t c = 0;
                if (!t.Get(data + 2 * size_t(i), c)) return false;
                if (c < 0x80) clean(char(c));
                else if (c < 0x800) { out.push_back(char(0xC0 | (c >> 6))); out.push_back(char(0x80 | (c & 0x3F))); }
                else {
                    out.push_back(char(0xE0 | (c >> 12)));
                    out.push_back(char(0x80 | ((c >> 6) & 0x3F)));
                    out.push_back(char(0x80 | (c & 0x3F)));
                }
            }
            return true;
        }
        default: return false;
        }
    }

    // Appends a row's field: a scalar, or an array's elements joined by commas.
    inline bool Field(const Table& t, int32_t entry, const Column& c, std::string& out)
    {
        const uintptr_t at = t.entries + t.stride * size_t(entry) + c.offset;
        if (!c.array) return Value(t, at, c.type, out);
        int32_t n = 0;
        if (!t.Get(at + 8, n) || n < 0 || n > MaxElements) return false;
        if (n == 0) return true;
        uintptr_t data = 0;
        if (!t.Pointer(at, data)) return false;
        for (int32_t i = 0; i < n; ++i) {
            if (i) out.push_back(',');
            if (!Value(t, data + SizeOf(c.type) * size_t(i), c.type, out)) return false;
        }
        return true;
    }

    // ---- What the mod needs, joined ----
    // Lines, tab-separated, lists comma-separated:
    //   q <row> <single> <double> <modify> <open> <users>    Equipment (weapons, armour, accessories)
    //       open: per modify step, the weapon level it opens at (-1: never); "-" when the row has no steps to open;
    //       "?" when WeaponUpgrade couldn't be read. users: PlayerType numbers; "?" when PlayerTable couldn't be read.
    //   i <row> <unique id> <name label>                     Item (those and Materia)
    //   l <row> <type> <src flag> <dest flag>                Materia
    enum Which { Equipment, WeaponUpgrade, Item, Materia, PlayerTable, TableCount };
    inline const char* TableName(int which)
    {
        static const char* const names[TableCount] = {"Equipment", "WeaponUpgrade", "Item", "Materia", "PlayerTable"};
        return names[which];
    }
    constexpr int32_t SlotSkill = 115;   // SkillEffectType "Materia slot" on an upgrade-tree node

    // FNV-1a, for the list of vanilla lines (tables_vanilla_lines.hpp).
    inline uint64_t LineHash(const char* p, size_t n)
    {
        uint64_t h = 0xCBF29CE484222325ull;
        for (size_t i = 0; i < n; ++i) h = (h ^ uint8_t(p[i])) * 0x100000001B3ull;
        return h;
    }

    struct Rows
    {
        std::string text;                         // the lines that aren't vanilla's
        int read[TableCount]{}, sent[TableCount]{};
        const std::unordered_set<uint64_t>* vanilla = nullptr;   // null: every line is sent (the offline check)

        void Emit(int which, const std::string& line)
        {
            ++read[which];
            if (vanilla && vanilla->count(LineHash(line.data(), line.size()))) return;
            ++sent[which];
            text += line;
            text.push_back('\n');
        }
    };

    inline bool StartsWith(const std::string& s, const char* p) { return s.rfind(p, 0) == 0; }
    inline bool IsGearRow(const std::string& s) { return StartsWith(s, "W_") || StartsWith(s, "E_ARM_") || StartsWith(s, "E_ACC_"); }

    // Finds the columns, in order. False and why when one is missing.
    inline bool Columns(const Table& t, std::initializer_list<const char*> wanted, std::vector<const Column*>& out, std::string& why)
    {
        out.clear();
        for (const char* w : wanted) {
            const Column* c = t.Find(w);
            if (!c) { why = std::string("no column ") + w; return false; }
            out.push_back(c);
        }
        return true;
    }

    inline std::vector<std::string> Split(const std::string& csv)
    {
        std::vector<std::string> out;
        for (size_t at = 0; !csv.empty() && at <= csv.size();) {
            const size_t end = std::min(csv.find(',', at), csv.size());
            out.push_back(csv.substr(at, end - at));
            at = end + 1;
        }
        return out;
    }
    inline int Int(const std::string& s) { return int(std::strtol(s.c_str(), nullptr, 10)); }

    // Per weapon, the level each modify step opens at: the upgrade tree's "Materia slot" nodes in tree order (row
    // <weapon>_<core>_<node>), each at its core's level (the core's node 0 holds OpenTreeLevel). Names are looked up only
    // for rows that matter: most of the 3,338 are neither.
    inline bool SocketSteps(const Table& t, std::map<std::string, std::vector<int>>& steps, int& rows, std::string& why)
    {
        std::vector<const Column*> c;
        if (!Columns(t, {"WeaponID", "OpenTreeLevel", "SkillEffectType_Array", "SkillEffectValue_Array"}, c, why)) return false;
        struct Node { std::string row, weapon; int core, sockets; };
        std::vector<Node> nodes;
        std::map<std::pair<std::string, int>, int> core_level;
        std::string level, types, values, row, weapon;
        for (int32_t i = 0; i < t.rows; ++i) {
            int32_t entry = 0;
            level.clear(); types.clear(); values.clear(); weapon.clear();
            const bool ok = t.Get(t.keys + 20 * size_t(i) + 8, entry) && entry >= 0 && entry < t.rows &&
                            Field(t, entry, *c[1], level) && Field(t, entry, *c[2], types);
            if (!ok) { why = "row " + std::to_string(i) + " unreadable"; return false; }
            int sockets = 0;
            const std::vector<std::string> kinds = Split(types);
            if (std::find(kinds.begin(), kinds.end(), std::to_string(SlotSkill)) != kinds.end()) {
                if (!Field(t, entry, *c[3], values)) { why = "row " + std::to_string(i) + " unreadable"; return false; }
                const std::vector<std::string> amounts = Split(values);
                for (size_t k = 0; k < kinds.size() && k < amounts.size(); ++k)
                    if (Int(kinds[k]) == SlotSkill) sockets += std::max(0, std::min(16, Int(amounts[k])));
            }
            const int opens = Int(level);
            if (!opens && !sockets) continue;
            if (!t.RowName(i, row, entry) || !Field(t, entry, *c[0], weapon)) { why = "row " + std::to_string(i) + " unreadable"; return false; }
            const size_t b = row.rfind('_'), a = b == std::string::npos || !b ? std::string::npos : row.rfind('_', b - 1);
            auto digits = [&](size_t from, size_t to) {
                return from < to && std::all_of(row.begin() + from, row.begin() + to, [](unsigned char ch) { return std::isdigit(ch); });
            };
            if (a == std::string::npos || !digits(a + 1, b) || !digits(b + 1, row.size())) continue;
            const int core = Int(row.substr(a + 1, b - a - 1)), node = Int(row.substr(b + 1));
            if (node == 0) core_level[{weapon, core}] = opens;
            if (sockets) nodes.push_back({row, weapon, core, sockets});
        }
        std::sort(nodes.begin(), nodes.end(), [](const Node& x, const Node& y) { return x.row < y.row; });
        for (const Node& n : nodes) {
            const auto at = core_level.find({n.weapon, n.core});
            steps[n.weapon].insert(steps[n.weapon].end(), size_t(n.sockets), at == core_level.end() ? 0 : at->second);
        }
        rows = t.rows;
        return true;
    }

    inline bool PlayerKinds(const Table& t, std::map<std::string, int>& kinds, int& rows, std::string& why)
    {
        std::vector<const Column*> c;
        if (!Columns(t, {"PlayerType"}, c, why)) return false;
        std::string row, value;
        for (int32_t i = 0; i < t.rows; ++i) {
            int32_t entry = 0;
            value.clear();
            if (!t.RowName(i, row, entry) || !Field(t, entry, *c[0], value)) { why = "row " + std::to_string(i) + " unreadable"; return false; }
            kinds[row] = Int(value);
        }
        rows = t.rows;
        return !kinds.empty();
    }

    // Runs one table's rows through `line`, which appends the fields after "<tag>\t<row>" and says whether it could.
    template <class Wanted, class Line>
    bool Each(const Table& t, int which, char tag, Rows& out, std::string& why, Wanted&& wanted, Line&& line)
    {
        Rows mine;
        mine.vanilla = out.vanilla;
        std::string row, text;
        for (int32_t i = 0; i < t.rows; ++i) {
            int32_t entry = 0;
            if (!t.RowName(i, row, entry)) { why = "row " + std::to_string(i) + " unreadable"; return false; }
            if (!wanted(row)) continue;
            text.assign({tag, '\t'});
            text += row;
            if (!line(entry, row, text)) { why = row + " unreadable"; return false; }
            mine.Emit(which, text);
        }
        out.text += mine.text;
        out.read[which] = mine.read[which];
        out.sent[which] = mine.sent[which];
        return true;
    }

    // Every table that opened (null: it didn't), as lines. problems[which] says why a table gave nothing. An unreadable
    // table costs only its own part: the Lua side keeps its built-in vanilla data for that.
    inline void Join(const Table* const (&tables)[TableCount], Rows& out, std::string (&problems)[TableCount])
    {
        std::map<std::string, std::vector<int>> steps;
        std::map<std::string, int> kinds;
        const bool have_steps = tables[WeaponUpgrade] && SocketSteps(*tables[WeaponUpgrade], steps, out.read[WeaponUpgrade], problems[WeaponUpgrade]);
        const bool have_kinds = tables[PlayerTable] && PlayerKinds(*tables[PlayerTable], kinds, out.read[PlayerTable], problems[PlayerTable]);
        std::vector<const Column*> c;
        if (const Table* t = tables[Equipment]; t && Columns(*t, {"MateriaSlotSingle", "MateriaSlotDouble", "MateriaSlotModify_Array", "CanEquip_Array"}, c, problems[Equipment]))
            Each(*t, Equipment, 'q', out, problems[Equipment], IsGearRow, [&](int32_t entry, const std::string& row, std::string& text) {
                std::string modify, users;
                text.push_back('\t');
                if (!Field(*t, entry, *c[0], text)) return false;
                text.push_back('\t');
                if (!Field(*t, entry, *c[1], text) || !Field(*t, entry, *c[2], modify) || !Field(*t, entry, *c[3], users)) return false;
                text += "\t" + modify + "\t";
                const size_t count = Split(modify).size();
                if (!StartsWith(row, "W_") || !count) text += "-";
                else if (!have_steps) text += "?";
                else {
                    const std::vector<int>& open = steps[row];
                    for (size_t k = 0; k < count; ++k)
                        text += (k ? "," : "") + std::to_string(k < open.size() ? open[k] : -1);
                }
                text.push_back('\t');
                if (!have_kinds) text += "?";
                else {
                    std::vector<int> who;
                    for (const std::string& u : Split(users)) if (const auto at = kinds.find(u); at != kinds.end()) who.push_back(at->second);
                    std::sort(who.begin(), who.end());
                    who.erase(std::unique(who.begin(), who.end()), who.end());
                    for (size_t k = 0; k < who.size(); ++k) text += (k ? "," : "") + std::to_string(who[k]);
                }
                return true;
            });
        auto plain = [&](const Table& t) {
            return [&t, &c](int32_t entry, const std::string&, std::string& text) {
                for (const Column* column : c) {
                    text.push_back('\t');
                    if (!Field(t, entry, *column, text)) return false;
                }
                return true;
            };
        };
        if (const Table* t = tables[Item]; t && Columns(*t, {"UniqueId", "ItemNameLabel"}, c, problems[Item]))
            Each(*t, Item, 'i', out, problems[Item], [](const std::string& r) { return IsGearRow(r) || StartsWith(r, "M_"); }, plain(*t));
        if (const Table* t = tables[Materia]; t && Columns(*t, {"MateriaType", "LinkSrcFlag", "LinkDestFlag"}, c, problems[Materia]))
            Each(*t, Materia, 'l', out, problems[Materia], [](const std::string& r) { return StartsWith(r, "M_"); }, plain(*t));
    }
}
