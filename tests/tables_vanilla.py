"""Check the run-time table reader against the built-in data, on the game's own vanilla tables.

    python tests/tables_vanilla.py <tables_test.exe> <folder with the vanilla Resident *.uasset files>

For each table: takes the frozen image out of the package, writes the names into it as the game does in memory, runs
the native reader (native/test/tables_test.cpp), then feeds the lines to ml_tables.apply over a copy of ml_data /
ml_links. Vanilla tables must change nothing. The game's files are not in this repo.
"""
import pathlib
import struct
import subprocess
import sys
import tempfile

from lupa import lua54

ROOT = pathlib.Path(__file__).resolve().parent.parent
SCRIPTS = ROOT / "ue4ss" / "MateriaLoadouts" / "Scripts"
TABLES = ["Equipment", "WeaponUpgrade", "Item", "Materia", "PlayerTable"]


def blob(path: pathlib.Path) -> bytes:
    b = path.read_bytes()
    i32 = lambda data, o: struct.unpack_from("<i", data, o)[0]
    names_off, names_size, graph_off, graph_size = i32(b, 0x18), i32(b, 0x1C), i32(b, 0x34), i32(b, 0x38)
    names, o = [], names_off
    while o < names_off + names_size:
        wide, length = b[o] & 0x80, ((b[o] & 0x7F) << 8) | b[o + 1]
        o += 2
        if wide and (o - names_off) & 1:
            o += 1
        size = 2 * length if wide else length
        names.append(b[o:o + size].decode("utf-16-le" if wide else "latin-1"))
        o += size
    export = b[graph_off + graph_size:]
    unversioned = struct.unpack_from("<I", b, 0x10)[0] & 0x2000
    size = i32(export, 0x06 if unversioned else 0x0C)
    image = bytearray(export[0x20:0x20 + size])
    o = 0x20 + size + 8
    count = i32(export, o)
    o += 4
    for _ in range(count):
        index, number, n = i32(export, o), i32(export, o + 4), i32(export, o + 8)
        o += 12
        for _ in range(n):
            struct.pack_into("<ii", image, i32(export, o), index, number)
            o += 4
    out = [b"MLTB", struct.pack("<i", len(names))]
    for name in names:
        raw = name.encode("utf-8")
        out += [struct.pack("<i", len(raw)), raw]
    out += [struct.pack("<i", len(image)), bytes(image)]
    return b"".join(out)


def dump(exe: str, folder: pathlib.Path) -> str:
    text = []
    with tempfile.TemporaryDirectory() as tmp:
        for table in TABLES:
            path = pathlib.Path(tmp) / f"{table}.blob"
            path.write_bytes(blob(folder / f"{table}.uasset"))
            run = subprocess.run([exe, str(path), table], capture_output=True)
            if run.returncode:
                raise SystemExit(f"{table}: {run.stderr.decode(errors='replace').strip()}")
            print(f"{table}: {run.stdout.count(10)} rows")
            text.append(run.stdout.decode("utf-8"))
    return "".join(text)


CHECK = """
local text = ...
local data, links, tables = require("ml_data"), require("ml_links"), require("ml_tables")
local function show(v)
    if type(v) ~= "table" then return tostring(v) end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. show(v[k]) end
    return "{" .. table.concat(out, ",") .. "}"
end
local function copy(t) local o = {}; for k, v in pairs(t) do o[k] = v end; return o end
local before = { equipment = copy(data.equipment), items = copy(data.items), labels = copy(data.labels),
                 links = copy(links) }
local summary = tables.apply(data, links, text)
local diffs = {}
for name, now in pairs({ equipment = data.equipment, items = data.items, labels = data.labels, links = links }) do
    local old, keys = before[name], {}
    for k in pairs(old) do keys[k] = true end
    for k in pairs(now) do keys[k] = true end
    for k in pairs(keys) do
        if show(old[k]) ~= show(now[k]) then
            diffs[#diffs + 1] = name .. "[" .. tostring(k) .. "]: built-in " .. show(old[k]) .. " / read " .. show(now[k])
        end
    end
end
table.sort(diffs)
return show(summary), #diffs, table.concat(diffs, "\\n", 1, math.min(#diffs, 40))
"""


def main() -> int:
    exe, folder = sys.argv[1], pathlib.Path(sys.argv[2])
    text = dump(exe, folder)
    lua = lua54.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(f'package.path = "{SCRIPTS.as_posix()}/?.lua;" .. package.path')
    summary, count, diffs = lua.execute(CHECK, text)
    print(summary)
    if count:
        print(diffs)
    print(f"{count} difference(s) from the built-in data")
    return 1 if count else 0


if __name__ == "__main__":
    sys.exit(main())
