// Materia Loadouts Native: reads the game's loaded DataObject tables, so socket counts, new gear and new Materia from
// other mods are what the game itself has (FFVII-Modding issue 903), not a copy taken from the vanilla files.
//
// A table in memory is the frozen image the package holds (FFVII-Modding Tools/ff7r-databuilder, DataTable.cs), with
// its names filled in: at +0 the row keys {pointer, count, max} (20 bytes each: FName, entry index, next, bucket),
// at +0x38 the column records {pointer, count, max} (12 bytes: FName, type code), at +0x48 the rows {pointer, count,
// max}, one fixed-size struct per row with the columns in record order. A pointer is (offset from itself << 1) | 1.
// A column named "*_Array" is {pointer, count, max} of its type. Strings are {pointer, count with NUL, max} UTF-16.
//
// Read only. Memory goes through the caller's reader (SEH-guarded in the game, bounds-checked in the test), every
// count is bounded, and anything unexpected fails the whole table: the Lua side then keeps its built-in vanilla data.
// No UE4SS or Windows dependency, so native/test/tables_test.cpp runs it on the vanilla files offline.
#pragma once
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <functional>
#include <string>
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

        template <class T> bool Get(uintptr_t at, T& out) const { return read(at, &out, sizeof(T)); }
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

    // What the mod reads of each table: the line tag, the columns, and which rows (by name prefix; none: all).
    struct Spec { const char* table; char tag; std::vector<const char*> columns; std::vector<const char*> prefixes; };
    inline const std::vector<Spec>& Specs()
    {
        static const std::vector<Spec> specs = {
            {"Equipment", 'q', {"MateriaSlotSingle", "MateriaSlotDouble", "MateriaSlotModify_Array", "CanEquip_Array"},
             {"W_", "E_ARM_", "E_ACC_"}},
            {"WeaponUpgrade", 'u', {"WeaponID", "OpenTreeLevel", "SkillEffectType_Array", "SkillEffectValue_Array"}, {}},
            {"Item", 'i', {"UniqueId", "ItemNameLabel"}, {"W_", "E_ARM_", "E_ACC_", "M_"}},
            {"Materia", 'l', {"MateriaType", "LinkSrcFlag", "LinkDestFlag"}, {"M_"}},
            {"PlayerTable", 'p', {"PlayerType"}, {}},
        };
        return specs;
    }

    // Appends "<tag>\t<row name>\t<column>...\n" per row. False (nothing appended) when a column is missing or a row
    // can't be read.
    inline bool Dump(const Table& t, const Spec& spec, std::string& out, std::string& why)
    {
        std::vector<const Column*> columns;
        for (const char* wanted : spec.columns) {
            const Column* c = t.Find(wanted);
            if (!c) { why = std::string("no column ") + wanted; return false; }
            columns.push_back(c);
        }
        std::string text, row;
        for (int32_t i = 0; i < t.rows; ++i) {
            int32_t entry = 0;
            if (!t.RowName(i, row, entry)) { why = "row " + std::to_string(i) + " unreadable"; return false; }
            bool wanted = spec.prefixes.empty();
            for (const char* p : spec.prefixes) wanted = wanted || row.rfind(p, 0) == 0;
            if (!wanted) continue;
            text.push_back(spec.tag);
            text.push_back('\t');
            text += row;
            for (const Column* c : columns) {
                text.push_back('\t');
                if (!Field(t, entry, *c, text)) { why = row + "." + c->name + " unreadable"; return false; }
            }
            text.push_back('\n');
        }
        out += text;
        return true;
    }
}
