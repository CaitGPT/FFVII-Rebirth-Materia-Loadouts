"""Build the Materia Loadouts release zip, laid out so a player extracts it into the game folder. Local only: nothing
is published. Prints the zip's hash and contents.

    python tools/make_release.py <version> [--installed]

--installed: refuse unless the files going into the zip are byte-identical to the ones installed in the game (the ones
the last game turn tested), so a zip never holds untested code.

Contents: the native helper (End/Binaries/Win64/ue4ss/Mods/MateriaLoadoutsNative/dlls/main.dll), the Lua scripts
(.../Mods/MateriaLoadouts/Scripts/*.lua, no dev files), the settings and reLink's page
(End/Mods/MateriaLoadouts), README, LICENSE, RebirthUI's LICENSE and CHANGELOG. The player adds the two mods.txt
lines (README).
"""
from __future__ import annotations

import hashlib
import json
import pathlib
import sys
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
GAME_MODS = pathlib.Path(r"D:\Epic Games\FinalFantasyVIIRebirth\End\Binaries\Win64\ue4ss\Mods")
MODS = "End/Binaries/Win64/ue4ss/Mods"


def digest(path: pathlib.Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> int:
    version = sys.argv[1]
    installed = "--installed" in sys.argv
    files = [(ROOT / "build/native/Release/main.dll", f"{MODS}/MateriaLoadoutsNative/dlls/main.dll")]
    for lua in sorted((ROOT / "ue4ss/MateriaLoadouts/Scripts").glob("*.lua")):
        files.append((lua, f"{MODS}/MateriaLoadouts/Scripts/{lua.name}"))
    if installed:
        for src, arc in files:
            rel = arc[len(MODS) + 1:]
            game = GAME_MODS / rel
            if not game.exists() or digest(game) != digest(src):
                raise SystemExit(f"{rel} differs from the installed, tested file: install and test it first")
        if (GAME_MODS / "MateriaLoadouts/dev.txt").exists():
            raise SystemExit("the installed copy is a dev install: test a release install")
        print("every file matches the installed, tested copy")
    # reLink's page and the settings, read by the mod with or without reLink (End/Mods/MateriaLoadouts)
    for name in ("reFramework.json", "MateriaLoadouts.ini"):
        files.append((ROOT / "relink/MateriaLoadouts" / name, f"End/Mods/MateriaLoadouts/{name}"))
    page = json.loads((ROOT / "relink/MateriaLoadouts/reFramework.json").read_text(encoding="utf-8"))
    if page["version"] != version:
        raise SystemExit(f"reFramework.json says {page['version']}, not {version}")
    out = ROOT / "build" / "release" / f"MateriaLoadouts-v{version}.zip"
    out.parent.mkdir(parents=True, exist_ok=True)
    readme = (ROOT / "docs" / "GUIDE.md").read_text(encoding="utf-8").replace("\r\n", "\n").replace("\n", "\r\n")
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for src, arc in files:
            z.write(src, arc)
        z.writestr("README-MateriaLoadouts.txt", readme)
        z.write(ROOT / "LICENSE", "LICENSE-MateriaLoadouts.txt")
        z.write(ROOT / "third_party" / "RebirthUI" / "LICENSE", "LICENSE-RebirthUI.txt")
        z.write(ROOT / "CHANGELOG.md", "CHANGELOG-MateriaLoadouts.md")
    print(out, out.stat().st_size, digest(out))
    with zipfile.ZipFile(out) as z:
        for info in z.infolist():
            print(f"{info.file_size:>10}  {info.filename}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
