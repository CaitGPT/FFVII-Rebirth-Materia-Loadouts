"""Turn a game save file into the snapshot text MateriaLoadoutsNative reads from memory, for offline tests.

    python tools/sav_snapshot.py <ff7rebirthNNN.sav or .sav.gz> [--mode N] > snapshot.txt

The save file holds the resident save block at file offset 0x10, so the same offsets apply (our
save-file-format notes). The record set ("mode") normally comes from the game's own accessor; offline it is the raw
byte at +0x3D99 unless --mode is given. Read-only.

Snapshot format (tab-separated lines; the native helper writes the same; the hash is CRC-32 of the body):
    ml2  <hash>  <mode>
    m  <member> <level> <weapon level (int32 at +0xBC)> <weapon copy> <armour stack> <accessory stack> <summon copy>
       <materia menu open 0/1> <weapon sockets, 8 comma-separated> <armour sockets, 8 comma-separated>
    n  <guest 7-14> <weapon copy> <armour stack> <accessory stack>   (only guests who have any)
    w  <weapon copy> <item key> <user bit mask> <weapon skills, 8 comma-separated>
    g  <armour/accessory stack> <item key> <count owned>
    c  <Materia copy> <item key> <ap> <level> <owner (16 = none)>
"""
from __future__ import annotations

import gzip
import re
import struct
import sys
import zlib

RESIDENT = 0x10
MODE_OFFSET = 0x3D99
MEMBERS_AT = 0x20
MEMBER_SIZE = 256
MATERIA_AT = 0xBFA58
WEAPON_AT = 0xB3A40
GEAR_AT = 0x4FA5C
FLAGS_AT = 0x448AC
MAX_COPIES = 4096
MENU_FLAGS = {0: 160, 1: 161, 2: 162, 3: 163, 4: 164, 5: 165, 6: 166}  # ml_data.lua members[].materia_flag


def i32(block: bytes, at: int) -> int:
    return struct.unpack_from("<i", block, at)[0]


def flag(block: bytes, index: int) -> bool:
    return bool(block[FLAGS_AT + (index >> 3)] & (1 << (index & 7)))


def snapshot(block: bytes, mode: int) -> str:
    lines = []
    for member in range(7):
        base = MEMBERS_AT + (mode * 15 + member) * MEMBER_SIZE
        weapon, armour, summon = i32(block, base + 0x9C), i32(block, base + 0xA0), i32(block, base + 0xA4)
        wsock = [i32(block, base + 0xC4 + 4 * i) for i in range(8)]
        asock = [i32(block, base + 0x7C + 4 * i) for i in range(8)]
        accessory = i32(block, base + 0xA8)
        lines.append("\t".join(str(v) for v in (
            "m", member, block[base], i32(block, base + 0xBC), weapon, armour, accessory,
            summon, int(flag(block, MENU_FLAGS[member])), ",".join(map(str, wsock)), ",".join(map(str, asock)))))
    for guest in range(7, 15):
        base = MEMBERS_AT + (mode * 15 + guest) * MEMBER_SIZE
        worn = [i32(block, base + o) for o in (0x9C, 0xA0, 0xA8)]
        if any(v > 0 for v in worn):
            lines.append("\t".join(str(v) for v in ("n", guest, *worn)))
    for index in range(256):
        at = WEAPON_AT + index * 0x60
        if i32(block, at + 0x18) != 300000 + index:
            continue
        skills = [i32(block, at + 0x28 + 4 * k) for k in range(8)]
        lines.append("\t".join(str(v) for v in (
            "w", 300000 + index, i32(block, at + 0x1C), struct.unpack_from("<H", block, at + 0x22)[0],
            ",".join(map(str, skills)))))
    for index in range(4096):
        at = GEAR_AT + index * 32
        if i32(block, at) != 100000 + index or i32(block, at + 4) <= 0:   # empty stacks (item -1) aren't listed
            continue
        lines.append("\t".join(str(v) for v in ("g", 100000 + index, i32(block, at + 4), i32(block, at + 8))))
    for index in range(MAX_COPIES):
        at = MATERIA_AT + index * 32
        copy = i32(block, at)
        if copy != 600000 + index:
            continue
        lines.append("\t".join(str(v) for v in (
            "c", copy, i32(block, at + 4), i32(block, at + 8), block[at + 0x10], block[at + 0x11])))
    body = "\n".join(lines)
    return f"ml2\t{zlib.crc32(body.encode()):08x}\t{mode}\n{body}\n"


def main() -> int:
    path = sys.argv[1]
    data = gzip.open(path).read() if path.endswith(".gz") else open(path, "rb").read()
    block = data[RESIDENT:]
    mode = block[MODE_OFFSET]
    if "--mode" in sys.argv:
        mode = int(sys.argv[sys.argv.index("--mode") + 1])
    sys.stdout.write(snapshot(block, mode))
    return 0


if __name__ == "__main__":
    sys.exit(main())
