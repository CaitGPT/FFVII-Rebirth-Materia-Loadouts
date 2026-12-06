"""Compile every runtime script with Lua 5.4 and run the pure-Lua tests.

    python -m pip install lupa
    python tests/run_tests.py
"""
import pathlib
import re
import sys

from lupa import lua54

ROOT = pathlib.Path(__file__).resolve().parent.parent
SCRIPTS = ROOT / "ue4ss" / "MateriaLoadouts" / "Scripts"
TESTS = ROOT / "tests"


def code_lines(text: str) -> list:
    """Each line without its comment and string contents (rough, enough for the check below)."""
    out = []
    for line in text.splitlines():
        line = re.sub(r'"(?:\\.|[^"\\])*"' + r"|'(?:\\.|[^'\\])*'", '""', line)
        out.append(line.split("--", 1)[0])
    return out


def forward_references(script: pathlib.Path) -> list:
    """A top-level local used on an earlier line (inside a function defined before it) is a nil global there: the
    page's state reader used `ui` before `local ok_ui, ui = ...` and every page hook failed in the game (2026-12-03)."""
    lines = code_lines(script.read_text(encoding="utf-8"))
    found = []
    for n, line in enumerate(lines):
        m = re.match(r"local\s+(?:function\s+)?([A-Za-z_][\w\s,]*?)\s*(?:=|\(|$)", line)
        if not m:
            continue
        for name in (x.strip() for x in m.group(1).split(",")):
            use = re.compile(r"(?<![.:\w])" + re.escape(name) + r"\b(?!\s*=[^=])")
            declared = re.compile(r"(local\b[^=]*\b|function\b[^)]*\b|for\b[^=]*\b)" + re.escape(name) + r"\b")
            for k in range(n):
                if declared.search(lines[k]):
                    break
                if use.search(lines[k]):
                    found.append(f"{script.name}:{k + 1}: `{name}` is used before `local {name}` on line {n + 1}")
                    break
    return found


def main() -> int:
    failures = 0
    check_runtime = lua54.LuaRuntime(unpack_returned_tuples=True)
    check = check_runtime.eval("function(src, name) local f, e = load(src, name); return f ~= nil, e end")
    for script in sorted(SCRIPTS.glob("*.lua")):
        compiled, error = check(script.read_text(encoding="utf-8"), "@" + script.name)
        if not compiled:
            print(f"syntax error: {error}")
            failures += 1
        for problem in forward_references(script):
            print(f"forward reference: {problem}")
            failures += 1
    for test in sorted(TESTS.glob("*_test.lua")):
        lua = lua54.LuaRuntime(unpack_returned_tuples=True)  # a fresh state per test file
        lua.execute(f'package.path = "{SCRIPTS.as_posix()}/?.lua;{TESTS.as_posix()}/?.lua;" .. package.path')
        lua.execute(f'FIXTURES = "{(TESTS / "fixtures").as_posix()}/"')
        try:
            lua.execute(test.read_text(encoding="utf-8"))
            print(f"{test.name}: ok")
        except Exception as exc:  # LuaError carries the assertion message
            print(f"{test.name}: FAILED {exc}")
            failures += 1
    print("all passed" if failures == 0 else f"{failures} failure(s)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
