// Runs src/tables.hpp on a table taken from the game's files. tests/tables_vanilla.py makes the input: the frozen image
// with each name written in as the game does, and the name list.
//
//   tables_test <blob> <table name>    prints the dump lines; exit 1 with the reason on stderr
//
// Blob: "MLTB", int32 name count, per name int32 length + bytes, int32 image size, image.
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <iostream>
#include <iterator>
#include <string>
#include <vector>

#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#endif

#include "../src/summon_mod.hpp"
#include "../src/tables.hpp"

using namespace MateriaLoadoutsNative;

int main(int argc, char** argv)
{
    if (argc == 3 && std::strcmp(argv[1], "--summon") == 0) {
        std::cout << (SummonMod::AllowsAnySlot(argv[2]) ? "yes" : "no") << "\n";
        return 0;
    }
    if (argc != 3) { std::cerr << "usage: tables_test <blob> <table>\n"; return 2; }
    std::ifstream file(argv[1], std::ios::binary);
    const std::vector<char> blob((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
    size_t at = 4;
    auto i32 = [&] { int32_t v = 0; if (at + 4 <= blob.size()) std::memcpy(&v, blob.data() + at, 4); at += 4; return v; };
    if (blob.size() < 8 || std::memcmp(blob.data(), "MLTB", 4) != 0) { std::cerr << "not a blob\n"; return 2; }
    const int32_t name_count = i32();
    std::vector<std::string> names;
    names.resize(size_t(name_count));
    for (std::string& n : names) { const int32_t len = i32(); n.assign(blob.data() + at, size_t(len)); at += size_t(len); }
    const size_t size = size_t(i32());
    if (at + size > blob.size()) { std::cerr << "short blob\n"; return 2; }
    const std::vector<char> image(blob.begin() + at, blob.begin() + at + size);

    const uintptr_t base = reinterpret_cast<uintptr_t>(image.data());
    auto read = [&](uintptr_t from, void* out, size_t n) {
        if (from < base || n > image.size() || from - base > image.size() - n) return false;
        std::memcpy(out, reinterpret_cast<const void*>(from), n);
        return true;
    };
    auto name = [&](uint64_t raw, std::string& out) {
        const uint32_t index = uint32_t(raw), number = uint32_t(raw >> 32);
        if (index >= names.size()) return false;
        out = names[index];
        if (number) out += "_" + std::to_string(number - 1);
        return true;
    };

    const Tables::Spec* spec = nullptr;
    for (const Tables::Spec& s : Tables::Specs()) if (std::strcmp(s.table, argv[2]) == 0) spec = &s;
    if (!spec) { std::cerr << "unknown table\n"; return 2; }
    Tables::Table table;
    std::string out, why;
    if (!Tables::Open(base, read, name, table, why) || !Tables::Dump(table, *spec, out, why)) {
        std::cerr << why << "\n";
        return 1;
    }
#ifdef _WIN32
    _setmode(_fileno(stdout), _O_BINARY);
#endif
    std::fwrite(out.data(), 1, out.size(), stdout);
    return 0;
}
