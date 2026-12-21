// Materia Loadouts Native: tables.hpp over the running game. The five Resident tables are found by name (UE4SS), their
// frozen image through the asset object's content pointer, and names through the engine. Read only.
#pragma once
#include <Windows.h>
#include <Unreal/UObjectGlobals.hpp>
#include <Unreal/UObject.hpp>
#include <Unreal/NameTypes.hpp>

#include <string>
#include <unordered_map>

#include "tables.hpp"

namespace MateriaLoadoutsNative::Tables
{
    // EndDataObjectBase's pointer to the frozen image (Biome Randomizer, seen live); the others are tried in case a
    // build moves it. Whatever is read must still parse as the table with the columns the mod wants.
    constexpr size_t ContentAt = 0x38, ContentFrom = 0x28, ContentTo = 0x80;

    inline bool SafeCopy(uintptr_t at, void* out, size_t n)
    {
        if (at < 0x10000) return false;
        __try { std::memcpy(out, reinterpret_cast<const void*>(at), n); return true; }
        __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
    }

    // The engine's name lookup, guarded: a bad index in a table that moved must not take the game down.
    inline void NameInto(uint32_t index, uint32_t number, std::wstring* out) { *out = RC::Unreal::FName(index, number).ToString(); }
    inline bool TryName(uint32_t index, uint32_t number, std::wstring* out)
    {
        __try { NameInto(index, number, out); return true; }
        __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
    }

    struct Names
    {
        std::unordered_map<uint64_t, std::string> seen;
        bool Get(uint64_t raw, std::string& out)
        {
            const auto found = seen.find(raw);
            if (found != seen.end()) { out = found->second; return true; }
            const uint32_t index = uint32_t(raw), number = uint32_t(raw >> 32);
            // An engine name index is block << 16 | offset; anything far past that isn't a name (never hand it to the
            // engine's lookup).
            if ((index >> 16) >= 8192 || number > 0x100000) return false;
            std::wstring wide;
            if (!TryName(index, number, &wide)) return false;
            out.clear();
            for (wchar_t c : wide) {
                if (c < 0x20 || c > 0x7E) return false;   // table, row and column names are plain ASCII
                out.push_back(char(c));
            }
            if (out.empty()) return false;
            seen.emplace(raw, out);
            return true;
        }
    };

    inline bool DumpGameTable(const Spec& spec, Names& names, std::string& out, std::string& why)
    {
        std::wstring path = L"/Game/DataObject/Resident/";
        for (const char* p = spec.table; *p; ++p) path.push_back(wchar_t(*p));
        path.push_back(L'.');
        for (const char* p = spec.table; *p; ++p) path.push_back(wchar_t(*p));
        auto* object = RC::Unreal::UObjectGlobals::StaticFindObject<RC::Unreal::UObject*>(nullptr, nullptr, path.c_str());
        if (!object) { why = "not loaded"; return false; }
        const uintptr_t at = reinterpret_cast<uintptr_t>(object);
        const ReadFn read = [](uintptr_t from, void* to, size_t n) { return SafeCopy(from, to, n); };
        const NameFn name = [&names](uint64_t raw, std::string& s) { return names.Get(raw, s); };
        why = "no table image in the asset";
        auto attempt = [&](size_t offset) {
            uintptr_t content = 0;
            if (!SafeCopy(at + offset, &content, 8) || content < 0x10000 || (content & 7)) return false;
            Table table;
            std::string problem;
            if (!Open(content, read, name, table, problem) || !Dump(table, spec, out, problem)) {
                if (problem != "not a table") why = problem;
                return false;
            }
            return true;
        };
        if (attempt(ContentAt)) return true;
        for (size_t offset = ContentFrom; offset < ContentTo; offset += 8)
            if (offset != ContentAt && attempt(offset)) return true;
        return false;
    }

    // Every table the mod reads, as one text. notes says, per table that failed, why. False when none came through.
    inline bool DumpGame(std::string& out, std::string& notes)
    {
        Names names;
        for (const Spec& spec : Specs()) {
            std::string why;
            if (!DumpGameTable(spec, names, out, why)) notes += std::string(notes.empty() ? "" : "; ") + spec.table + ": " + why;
        }
        return !out.empty();
    }
}
