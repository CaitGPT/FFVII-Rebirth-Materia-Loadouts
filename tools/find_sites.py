"""Find Materia Loadouts Native's game functions in an ff7rebirth_.exe, offline.

    python tools/find_sites.py <path to ff7rebirth_.exe>

Each function is found by an instruction pattern with its call targets and RIP displacements left as wildcards, and
must match exactly once. Prints the C++ site rows for native/src/sites.hpp: the function's address and its first
bytes in this build (the helper compares those bytes before it calls anything, and stays off on any difference).
Reads the file only; nothing runs.
"""
from __future__ import annotations

import hashlib
import re
import struct
import sys

IMAGE_BASE = 0x140000000

# name: (pattern with ?? wildcards, bytes to pin at the start (rel32s included: they pin callees and globals too))
PATTERNS = {
    # The resident save block, or null while no save is loaded: xor ecx,ecx; cmp [ready],rcx; je; cmp [kind],0xE;
    # lea rax,[save]; cmovne rax,rcx; ret.
    "SaveData": ("33 C9 48 39 0D ?? ?? ?? ?? 74 13 83 3D ?? ?? ?? ?? 0E 48 8D 05 ?? ?? ?? ?? 48 0F 45 C1 C3", 33),
    # The member record set in use (0..3; 4 with no save): save+0x3D99, 1 read as 0 under a story flag.
    "RecordSet": ("B8 28 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 45 33 DB 4C 39 1D ?? ?? ?? ?? 74 20 83 3D ?? ?? ?? ?? 0E "
                  "4C 8D 15 ?? ?? ?? ?? 4D 0F 45 D3 4D 85 D2 74 09 45 8A 92 99 3D 00 00 EB 03 41 B2 04 E8", 64),
    # The party data manager (JC's Mgr): mov rcx,[global]; xor eax,eax; test rcx,rcx; je; mov rax,[rcx+0x490]; ret.
    "PartyManager": ("48 8B 0D ?? ?? ?? ?? 33 C0 48 85 C9 74 07 48 8B 81 90 04 00 00 C3", 22),
    # A member's party data block for the record set in use (JC's Block).
    "PartyBlock": ("48 89 5C 24 08 57 B8 20 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 0F B6 DA 48 8B F9 80 FB 0F 73 2B E8", 32),
    # UpdatePlayerParameter (JC's Update): re-apply skills (materia lists) and recompute status.
    "UpdateParameter": ("48 89 5C 24 18 55 56 57 41 54 41 55 41 56 41 57 48 8D AC 24 A0 FE FF FF B8 60 02 00 00 E8 "
                        "?? ?? ?? ?? 48 2B E0 C5 F8 29 B4 24 50 02 00 00 48 8B 05 ?? ?? ?? ?? 48 33 C4 48 89 85 40 01 00 00 "
                        "?? 8B F1 48 89 4C 24 70 33 C9 48 8B FA 88 4C 24 68", 32),
    # Its request's destructor (JC's RequestDtor).
    "RequestDtor": ("48 89 5C 24 08 48 89 6C 24 10 48 89 74 24 18 57 B8 20 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 33 ED 48 "
                    "8B D9 39 69 08 74 0C 48 8B 09 48 85 C9 0F 85 19 01 00 00 48 8D 7B 10 39 6F 08 74 0C", 32),
}


def sections(data: bytes):
    pe = struct.unpack_from("<I", data, 0x3C)[0]
    count = struct.unpack_from("<H", data, pe + 6)[0]
    size = struct.unpack_from("<H", data, pe + 20)[0]
    at = pe + 24 + size
    for _ in range(count):
        name = data[at:at + 8].rstrip(b"\0").decode()
        vsize, va, rsize, raw = struct.unpack_from("<IIII", data, at + 8)
        yield name, va, vsize, raw, rsize
        at += 40


def to_regex(pattern: str) -> re.Pattern:
    parts = [b"." if token == "??" else re.escape(bytes([int(token, 16)])) for token in pattern.split()]
    return re.compile(b"".join(parts), re.S)


def main(path: str) -> int:
    data = open(path, "rb").read()
    text = next(s for s in sections(data) if s[0] == ".text")
    _, va, _, raw, rsize = text
    code = data[raw:raw + rsize]
    print(f"// {path}")
    print(f"// sha256 {hashlib.sha256(data).hexdigest()}")
    failed = 0
    for name, (pattern, pin) in PATTERNS.items():
        hits = [m.start() for m in to_regex(pattern).finditer(code)]
        if len(hits) != 1:
            print(f"// {name}: {len(hits)} matches, need exactly one")
            failed += 1
            continue
        offset = hits[0]
        address = IMAGE_BASE + va + offset
        pinned = " ".join(f"{b:02X}" for b in code[offset:offset + pin])
        print(f'{{"{name}", 0x{address:x}, "{pinned}"}},')
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
