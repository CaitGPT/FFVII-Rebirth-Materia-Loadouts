"""Check the socket rule (ml_model.layout) against the save library: for every equipped weapon, the count from the
weapon level (int32 at member +0xBC) and the steps open at that level (ml_data `open`), against the highest filled
socket. Lists every record with a Materia past the count, grouped by character, weapon, item and socket. Read-only.

    python tools/check_layout_rule.py [max saves]

Expected (2026-12-05, 3,412 saves): the only records past the count are Cloud's HP Up (M_IND_001) in Buster Sword
socket 6 at 4 or 5 sockets, a Materia the game keeps out of sight (rui3: drawn with 4 sockets and no HP Up).
The old rule (byte +1 as the level, one step per level) also "fit", by giving Buster Sword 6 sockets; rui3's shots
showed it wrong for 6 of 7 characters on a Ch 2 save. Research note: materia-socket-rule-research-20261205.md.
"""
import collections
import glob
import gzip
import random
import re
import struct
import sys

data = open("ue4ss/MateriaLoadouts/Scripts/ml_data.lua", encoding="utf-8").read()
equip = {}
for m in re.finditer(r'\["(W_[^"]+)"\] = \{ single = (\d+), double = (\d+), modify = \{([^}]*)\}'
                     r'(?:, open = \{([^}]*)\})?', data):
    ints = lambda t: [int(x) for x in (t or "").split(",") if x.strip()]
    equip[m.group(1)] = (int(m.group(2)), int(m.group(3)), ints(m.group(4)), ints(m.group(5)))
items = {int(m.group(1)): m.group(2) for m in re.finditer(r'\[(\d+)\] = "([^"]+)"', data)}


def count(name, level):
    single, double, modify, opens = equip[name]
    n = single + 2 * double
    for change, at in zip(modify, opens):
        if change == 1 and at <= level:
            n += 1
    return min(n, 8)


files = sorted(glob.glob("D:/FF7RebirthModding/SaveLibrary/blobs/*.sav.gz"))
if len(sys.argv) > 1:
    random.seed(2)
    files = random.sample(files, min(len(files), int(sys.argv[1])))
seen = exact = 0
over = collections.Counter()
for f in files:
    b = gzip.open(f).read()[0x10:]
    i32 = lambda a: struct.unpack_from("<i", b, a)[0]
    mode = b[0x3D99]
    for member in range(7):
        base = 0x20 + (mode * 15 + member) * 256
        level, wcopy = i32(base + 0xBC), i32(base + 0x9C)
        if not 300000 <= wcopy < 300256:
            continue
        name = items.get(i32(0xB3A40 + (wcopy - 300000) * 0x60 + 0x1C))
        if name not in equip:
            continue
        sockets = [i32(base + 0xC4 + 4 * k) for k in range(8)]
        n = count(name, level)
        seen += 1
        used = max([k + 1 for k in range(8) if sockets[k] > 0] or [0])
        exact += used == n
        for k in range(n, 8):
            if sockets[k] > 0:
                copy = sockets[k] - 600000
                item = items.get(i32(0xBFA58 + copy * 32 + 4)) if 0 <= copy < 4096 else None
                over[(member, name, item, k + 1, n)] += 1
print(f"saves {len(files)}, equipped weapons {seen}, filled exactly to the count {exact}")
print("past the count (character, weapon, Materia, socket, count): records")
for key, n in over.most_common():
    print(" ", key, n)
