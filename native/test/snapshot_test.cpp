// Offline check of the native snapshot writer (src/snapshot.hpp) against tools/sav_snapshot.py.
//
//   snapshot_test <resident block file> <set> <flags csv>   -> the snapshot text on stdout; timing on stderr
//
// tests/native_snapshot.py runs it on real saves (the block is the save file from offset 0x10) and compares the output
// byte for byte with sav_snapshot.py's.
#include "../src/snapshot.hpp"

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <fcntl.h>
#include <io.h>
#include <string>
#include <vector>

int main(int argc, char** argv)
{
    using namespace MateriaLoadoutsNative;
    if (argc < 4) { std::fprintf(stderr, "usage: snapshot_test <block file> <set> <flags csv>\n"); return 2; }
    std::FILE* f = std::fopen(argv[1], "rb");
    if (!f) { std::fprintf(stderr, "can't open %s\n", argv[1]); return 2; }
    std::vector<uint8_t> block(BlockSpan, 0);
    const size_t got = std::fread(block.data(), 1, BlockSpan, f);
    std::fclose(f);
    if (got < MateriaRecords + size_t(MaxCopies) * MateriaSize) { std::fprintf(stderr, "block too short: %zu\n", got); return 2; }
    const uint8_t set = uint8_t(std::atoi(argv[2]));
    std::vector<int> flags;
    for (const char* p = argv[3]; *p;) {
        flags.push_back(*p == ',' ? -1 : std::atoi(p));
        while (*p && *p != ',') ++p;
        if (*p == ',') ++p;
    }
    std::string text;
    std::vector<double> ms;
    for (int i = 0; i < 51; ++i) {
        const auto t0 = std::chrono::steady_clock::now();
        text = Snapshot(block, set, flags);
        ms.push_back(std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count());
    }
    std::sort(ms.begin(), ms.end());
    std::fprintf(stderr, "snapshot %zu bytes, median %.3f ms, max %.3f ms\n", text.size(), ms[ms.size() / 2], ms.back());
    _setmode(_fileno(stdout), _O_BINARY);
    std::fwrite(text.data(), 1, text.size(), stdout);
    return 0;
}
