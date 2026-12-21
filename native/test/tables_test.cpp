// Runs src/tables.hpp on tables taken from the game's files. tests/tables_vanilla.py makes the inputs: each table's
// frozen image with each name written in as the game does, and the name list.
//
//   tables_test <folder> all        every line (blobs <folder>/<table>.blob; a missing one counts as unreadable)
//   tables_test <folder> changed    only the lines that aren't vanilla's, as the game gets them
//   tables_test --summon <mods folder>    summon_mod.hpp's answer
// Lines on stdout; per table, rows read and sent, and the time taken, on stderr.
//
// Blob: "MLTB", int32 name count, per name int32 length + bytes, int32 image size, image.
#include <chrono>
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
#include "../src/tables_vanilla_lines.hpp"

using namespace MateriaLoadoutsNative;

int main(int argc, char** argv)
{
    if (argc == 3 && std::strcmp(argv[1], "--summon") == 0) {
        std::cout << (SummonMod::AllowsAnySlot(argv[2]) ? "yes" : "no") << "\n";
        return 0;
    }
    if (argc != 3) { std::cerr << "usage: tables_test <folder> all|changed\n"; return 2; }
    struct Blob { std::vector<char> image; std::vector<std::string> names; };
    static Blob blobs[Tables::TableCount];
    bool have[Tables::TableCount]{};
    for (int i = 0; i < Tables::TableCount; ++i) {
        std::ifstream file(std::string(argv[1]) + "/" + Tables::TableName(i) + ".blob", std::ios::binary);
        const std::vector<char> blob((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
        if (blob.empty()) continue;
        size_t at = 4;
        auto i32 = [&] { int32_t v = 0; if (at + 4 <= blob.size()) std::memcpy(&v, blob.data() + at, 4); at += 4; return v; };
        if (blob.size() < 8 || std::memcmp(blob.data(), "MLTB", 4) != 0) { std::cerr << "not a blob\n"; return 2; }
        blobs[i].names.resize(size_t(i32()));
        for (std::string& n : blobs[i].names) { const int32_t len = i32(); n.assign(blob.data() + at, size_t(len)); at += size_t(len); }
        const size_t size = size_t(i32());
        if (at + size > blob.size()) { std::cerr << "short blob\n"; return 2; }
        blobs[i].image.assign(blob.begin() + at, blob.begin() + at + size);
        have[i] = true;
    }
    const std::unordered_set<uint64_t> vanilla(std::begin(Tables::VanillaLines), std::end(Tables::VanillaLines));
    const auto start = std::chrono::steady_clock::now();
    Tables::Table opened[Tables::TableCount];
    const Tables::Table* tables[Tables::TableCount]{};
    std::string problems[Tables::TableCount];
    for (int i = 0; i < Tables::TableCount; ++i) {
        problems[i] = "missing";
        if (!have[i]) continue;
        const Blob& b = blobs[i];
        const uintptr_t base = reinterpret_cast<uintptr_t>(b.image.data());
        auto read = [&b, base](uintptr_t from, void* out, size_t n) {
            if (from < base || n > b.image.size() || from - base > b.image.size() - n) return false;
            std::memcpy(out, reinterpret_cast<const void*>(from), n);
            return true;
        };
        auto name = [&b](uint64_t raw, std::string& out) {
            const uint32_t index = uint32_t(raw), number = uint32_t(raw >> 32);
            if (index >= b.names.size()) return false;
            out = b.names[index];
            if (number) out += "_" + std::to_string(number - 1);
            return true;
        };
        if (Tables::Open(base, read, name, opened[i], problems[i])) { tables[i] = &opened[i]; problems[i].clear(); }
    }
    Tables::Rows rows;
    if (std::strcmp(argv[2], "all") != 0) rows.vanilla = &vanilla;
    Tables::Join(tables, rows, problems);
    const auto us = std::chrono::duration_cast<std::chrono::microseconds>(std::chrono::steady_clock::now() - start).count();
    for (int i = 0; i < Tables::TableCount; ++i)
        std::cerr << Tables::TableName(i) << ": " << (problems[i].empty() ? std::to_string(rows.read[i]) + " rows, " +
                     std::to_string(rows.sent[i]) + " sent" : "not read: " + problems[i]) << "\n";
    std::cerr << "native " << us << " us\n";
#ifdef _WIN32
    _setmode(_fileno(stdout), _O_BINARY);
#endif
    std::fwrite(rows.text.data(), 1, rows.text.size(), stdout);
    return 0;
}
