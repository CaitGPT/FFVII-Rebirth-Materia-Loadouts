"""Run tests/fuzz.lua over a folder of save snapshots (tools/sav_snapshot.py output; kept outside the repo).

    python tools/fuzz.py <snapshot folder> [--seed N] [--rounds N] [--tables FILE] [--summons]

--tables: play it with another mod's equipment tables (the lines tables_test.exe <blobs> changed prints).
--summons: put summon materia in some weapon and armour sockets first, as OG Summoning Mechanics allows.
"""
import argparse
import pathlib
import sys

from lupa import lua54

ROOT = pathlib.Path(__file__).resolve().parent.parent
SCRIPTS = ROOT / "ue4ss" / "MateriaLoadouts" / "Scripts"
TESTS = ROOT / "tests"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("folder")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--rounds", type=int, default=3)
    ap.add_argument("--tables")
    ap.add_argument("--summons", action="store_true")
    a = ap.parse_args()
    lua = lua54.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(f'package.path = "{SCRIPTS.as_posix()}/?.lua;{TESTS.as_posix()}/?.lua;" .. package.path')
    snaps = lua.table()
    for p in sorted(pathlib.Path(a.folder).glob("*.txt")):
        snaps[p.stem] = p.read_text(encoding="utf-8")
    lua.globals().SNAPS = snaps
    lua.globals().SEED = a.seed
    lua.globals().ROUNDS = a.rounds
    lua.globals().SUMMONS = a.summons
    if a.tables:
        lua.globals().TABLES = pathlib.Path(a.tables).read_text(encoding="utf-8")
        lua.execute('require("ml_tables").apply(require("ml_data"), require("ml_links"), TABLES)')
    lua.execute((TESTS / "fuzz.lua").read_text(encoding="utf-8"))
    n = lua.globals().FAILURES
    print("failures:", n)
    return 1 if n else 0


if __name__ == "__main__":
    sys.exit(main())
