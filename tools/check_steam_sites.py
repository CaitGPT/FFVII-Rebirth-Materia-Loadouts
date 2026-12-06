"""Check Materia Loadouts Native's site tables against a game executable, offline (reads the file only).

    python tools/check_steam_sites.py <ff7rebirth_.exe> [steam|epic]

For the chosen table in native/src/dllmain.cpp: every site's bytes at its address (?? = any byte), the game-thread
check (the FlushLoading pattern must match exactly once; prints its RVA and the TLS slot RVA it reads at +0xac), and
the window key handler's vtable slot 118.
"""
from __future__ import annotations

import pathlib
import re
import struct
import sys

IMAGE_BASE = 0x140000000
ROOT = pathlib.Path(__file__).resolve().parent.parent


def sections(data: bytes):
    pe = struct.unpack_from("<I", data, 0x3C)[0]
    n = struct.unpack_from("<H", data, pe + 6)[0]
    opt = struct.unpack_from("<H", data, pe + 20)[0]
    o = pe + 24 + opt
    out = []
    for _ in range(n):
        name = data[o:o + 8].rstrip(b"\0").decode("ascii", "replace")
        vsize, va, rsize, raw = struct.unpack_from("<IIII", data, o + 8)
        out.append((name, va, max(vsize, rsize), raw, rsize))
        o += 40
    return out


def rva_to_off(secs, rva):
    for _, va, size, raw, rsize in secs:
        if va <= rva < va + size and rva - va < rsize:
            return raw + (rva - va)
    return None


def pattern_bytes(text: str):
    return [None if t == "??" else int(t, 16) for t in text.split()]


def main() -> int:
    exe = pathlib.Path(sys.argv[1])
    which = (sys.argv[2] if len(sys.argv) > 2 else "steam").lower()
    data = exe.read_bytes()
    secs = sections(data)
    src = (ROOT / "native" / "src" / "dllmain.cpp").read_text(encoding="utf-8")
    table = "SteamSites" if which == "steam" else "EpicSites"
    block = src[src.index(f"constexpr Site {table}[]"):]
    block = block[:block.index("};")]
    bad = 0
    for name, va, pat in re.findall(r'\{"(\w+)", (0x[0-9a-fA-F]+), "([0-9A-F? ]+)"\}', block):
        off = rva_to_off(secs, int(va, 16) - IMAGE_BASE)
        want = pattern_bytes(pat)
        got = data[off:off + len(want)] if off is not None else b""
        ok = off is not None and all(w is None or w == g for w, g in zip(want, got)) and len(got) == len(want)
        bad += not ok
        print(f"{'ok ' if ok else 'BAD'} {name:16s} {va}")
    # the game-thread check
    m = re.search(r'FlushPattern =\s*"([0-9A-F? ]+)"', src)
    pat = pattern_bytes(m.group(1))
    text = next(s for s in secs if s[0] == ".text")
    t0, t1 = text[3], text[3] + text[4]
    first = bytes(pat[0] for _ in range(1)) if pat[0] is not None else None
    hits = []
    i = data.find(bytes([pat[0]]), t0)
    rx = re.compile(b"".join(re.escape(bytes([b])) if b is not None else b"." for b in pat), re.S)
    for mm in rx.finditer(data, t0, t1):
        hits.append(mm.start())
    print(f"flush pattern matches: {len(hits)}")
    for h in hits:
        rva = text[1] + (h - text[3])
        insn = h + 0xAC
        slot = None
        if data[insn:insn + 2] == b"\x8B\x0D":
            disp = struct.unpack_from("<i", data, insn + 2)[0]
            slot = rva + 0xAC + 6 + disp
        print(f"  flush rva {rva:#x}, slot rva {slot:#x}" if slot else f"  flush rva {rva:#x}, no mov ecx at +0xac")
    # the key handler
    key = re.search(r"EpicKey\{(0x[0-9a-f]+), (0x[0-9a-f]+)\}, SteamKey\{(0x[0-9a-f]+), (0x[0-9a-f]+)\}", src)
    vt, handler = (key.group(3), key.group(4)) if which == "steam" else (key.group(1), key.group(2))
    off = rva_to_off(secs, int(vt, 16) - IMAGE_BASE + 118 * 8)
    got = struct.unpack_from("<Q", data, off)[0] if off is not None else None
    ok = got == int(handler, 16)
    bad += not ok
    print(f"{'ok ' if ok else 'BAD'} vtable {vt} slot 118 = {got:#x} (want {handler})" if got else "BAD vtable not mapped")
    print("all match" if bad == 0 and len(hits) == 1 else f"{bad} mismatch(es), {len(hits)} flush match(es)")
    return 0 if bad == 0 and len(hits) == 1 else 1


if __name__ == "__main__":
    sys.exit(main())
