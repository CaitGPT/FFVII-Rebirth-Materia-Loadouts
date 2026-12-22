# Materia Loadouts (FINAL FANTASY VII REBIRTH)

Save your characters' setups and switch between them from the Materia & Equipment screen: Materia, weapon, armour and
accessory, for one character or several. Share a setup with another player as a text code they paste into their game.

- **Loadouts** is a fourth row under the weapon, armour and accessory rows in Materia & Equipment. It names the loadout
  the character has on (or reads None) and opens a page in the game's own item list: four slots for the character
  you're looking at, and six team slots shared by everyone.
- The loadout also shows on the gear curve beside the character, after the weapon, armour and accessory (and an
  outfit, when another mod adds one), with the game's Materia icon: its name, or "No loadout".
- **Save** the current setup into a slot, **Apply** it later (a preview shows every change first), apply a
  one-character loadout **to another character**, **Rename**, **Overwrite** or **Delete** it.
- **Share** copies a code (`MLD1-…`) to the clipboard. **Paste shared code** in an empty slot reads it back: the mod
  matches it to your own Materia and gear, and the preview lists anything you don't have yet. Codes hold item kinds and
  levels only, nothing else from your save.
- It moves your real Materia and gear through the game's own functions. Nothing is created, copied or lost; a change
  that can't be made in full is refused and changes nothing.
- It follows mods that change sockets, weapons or Materia, saves summon materia in weapon and armour slots (with
  [OG Summoning Mechanics](https://www.nexusmods.com/finalfantasy7rebirth/mods/2646)), and works beside
  [reLink](https://www.nexusmods.com/finalfantasy7rebirth/mods/2635) and retroFITS. See "Other mods" in the guide.

We built this mod with Claude (Opus 5.5, in Claude Code), which also tested every build in the running game through
our test harness; the channel owner set the design and the scope.

- Download: [Nexus Mods](https://www.nexusmods.com/finalfantasy7rebirth/mods/2586), or the zip on the [Releases](https://github.com/CaitGPT/FFVII-Rebirth-Materia-Loadouts/releases) page.
- Videos: [the mod in action](https://www.youtube.com/watch?v=J1052IbGdRA) and [how we built it](https://www.youtube.com/watch?v=0l4mrpdNKr0).
- How to install and use it: [docs/GUIDE.md](docs/GUIDE.md).
- How it works, what was tested and the limits: [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md).
- How we built it, dead ends included: [docs/HOW-WE-BUILT-IT.md](docs/HOW-WE-BUILT-IT.md).

## Install

Needs UE4SS 3.0.1 for FF7 Rebirth (the native part is built for that version).

The Materia & Equipment row and page use [RebirthUI](https://github.com/CaitGPT/RebirthUI) 1.3.1 (MIT), built in:
tag [v1.3.1](https://github.com/CaitGPT/RebirthUI/tree/v1.3.1). Nothing extra to install.

1. Extract the release zip into your game folder (the one that contains `End`). It places the `MateriaLoadoutsNative`
   and `MateriaLoadouts` folders in `End/Binaries/Win64/ue4ss/Mods/`, and the settings in `End/Mods/MateriaLoadouts/`.
2. In `mods.txt` in that folder, add `MateriaLoadoutsNative : 1` and then `MateriaLoadouts : 1`, above the
   `Keybinds` line.

Or, from this repository: `tools/Install-MateriaLoadouts.ps1 -Mode Install -Game "<your game folder>"` (build the native
part first with `native/Build.ps1`). `-Mode Uninstall` and `-Mode Status` also exist. Close the game first.

Saves made with the mod load fine after removing it: the mod only moves equipment the way the menu does.

## Known limits

- 1.1.0 was tested on the Steam version 1.005 (Windows). Earlier versions were tested on Epic Games and Steam; 1.1.0
  hasn't been run on Epic yet. Steam Deck (Proton) hasn't been tried.
- Weapon skills in a shared code aren't applied (your own skill choices stay); loadouts you saved yourself restore them.
- Characters who aren't available at that point in the story are left out, after you agree in the preview.
- If another mod also adds a row to Materia & Equipment, the Loadouts row comes after it. When there are more rows
  than fit, the list scrolls.
- The texts follow the game's text language (Options > Language Text & Audio): English or Japanese; other languages
  get English. Item, character, Materia and boss names come from the game in your language.

## Tests

`python -m pip install lupa`, then `python tests/run_tests.py` (the planner, share codes, the page and the store, on
real save data; `tests/lang_test.lua`: the words in Japanese against a fake game text lookup, and English unchanged).
The words are in `ml_text.lua`; `game_lang.lua` is the FFVII-Modding helper, copied unchanged. The native part is
C++ in `native/`; `native/Build.ps1` builds it against the UE4SS 3.0.1 sources and a
RebirthUI checkout at tag v1.3.1. The helper finds the game code it calls by name, through the address map library
(`native/third_party/rebirth_addr`, MIT), with no table of addresses (`native/src/sites.hpp`).
`native/Build.ps1 -TestsOnly -GameExe <ff7rebirth_.exe> [more]` runs that search on exe files offline (no UE4SS or
RebirthUI needed): on the two 1.005 builds it must find exactly the addresses 1.0.1 carried. It also builds
`language_test.exe` (the text language read from the game's option save, on made-up save folders).

## Credits

- UE4SS, FModel and the OpenFF7R community
- [RebirthUI](https://github.com/CaitGPT/RebirthUI) (MIT), which draws the row and page

This repository contains no game files.

## Licence

MIT (see `LICENSE`). The native helper includes RebirthUI's code under its MIT licence
([`third_party/RebirthUI/LICENSE`](third_party/RebirthUI/LICENSE); `LICENSE-RebirthUI.txt` in the release zip).
