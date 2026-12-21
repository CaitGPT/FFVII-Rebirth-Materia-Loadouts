"""native/src/summon_mod.hpp on made-up installs: python tests/summon_mod_test.py <tables_test.exe>"""
import pathlib
import subprocess
import sys
import tempfile


def answer(exe, mods):
    return subprocess.run([exe, "--summon", str(mods)], capture_output=True, text=True).stdout.strip()


def main() -> int:
    exe, failures = sys.argv[1], 0
    with tempfile.TemporaryDirectory() as tmp:
        end = pathlib.Path(tmp) / "End"
        mods = end / "Binaries" / "Win64" / "ue4ss" / "Mods"
        mod = mods / "OGSummoningMechanics"
        ini = end / "Mods" / "OGSummoningMechanics" / "OGSummoningMechanics.ini"

        def check(want, what):
            nonlocal failures
            got = answer(exe, mods)
            if got != want:
                failures += 1
                print(f"FAILED {what}: {got!r}, wanted {want!r}")

        mods.mkdir(parents=True)
        check("no", "not installed")
        (mod / "dlls").mkdir(parents=True)
        (mod / "dlls" / "main.dll").write_bytes(b"x")
        check("no", "installed but not enabled")
        (mods / "mods.txt").write_text("\ufeffOGSummoningMechanics : 0\n", encoding="utf-8")
        check("no", "turned off in mods.txt")
        (mods / "mods.txt").write_text("\ufeffOGSummoningMechanics : 1\n", encoding="utf-8")
        check("yes", "mods.txt, no settings file")
        (mods / "mods.txt").unlink()
        (mod / "enabled.txt").write_text("")
        check("yes", "enabled.txt")
        ini.parent.mkdir(parents=True)
        ini.write_text("[OGSummoningMechanics]\n; SummonsInAnySlot=1\nSummonsInAnySlot = 0\n")
        check("no", "setting off")
        ini.write_text("SummonsInAnySlot=1\n")
        check("yes", "setting on")
        ini.unlink()
        (mod / "OGSummoningMechanics.ini").write_text("summonsinanyslot=0\n")
        check("no", "setting off beside the mod")
    print("all passed" if not failures else f"{failures} failure(s)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
