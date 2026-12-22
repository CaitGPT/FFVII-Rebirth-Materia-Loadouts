# Changelog

## 1.1.0 (not released yet)

- **Works with mods that change equipment.** Socket counts and links, who can use a weapon, and new gear and Materia
  are read from the tables the game has loaded, not from a copy of the vanilla ones. Loadouts no longer lose Materia
  in sockets another mod added (for example Zack and Sephiroth Combat Fix's eight sockets).
- **Summon materia in weapon and armour slots** (with OG Summoning Mechanics, or a save that already has one there) are
  saved and applied. Without such a mod they're left out and the preview says so, instead of the whole loadout being
  refused.
- **Works beside reLink and retroFITS.** With reLink installed its copy of RebirthUI runs the screen and ours joins it,
  so retroFITS's FITS row and the Loadouts row both show. 1.0.3 started first and the FITS row went missing.
  reLink's Options > Mods also stays usable after the Loadouts page has been open.
- **Settings**, in `End/Mods/MateriaLoadouts/MateriaLoadouts.ini` or in reLink's Options > Mods: turn the row off, hide
  the name on the gear curve, and choose if loadouts may put summon materia in weapon and armour slots.
- Saving says which Materia was left out when one sits in a socket the game doesn't show.
- **Zack's and Sephiroth's gear is never handed out.** The armour and accessories they wear come out of the same stock
  as yours; a loadout or code could count them as free. This also applies without other mods.
- Armour and accessories only some characters can wear (a mod can add them) stay off everyone else, and a weapon another
  character holds isn't taken; the preview says so.
- If an apply fails part way, sockets the game emptied while changing gear or Summons are filled again too.

## 1.0.3

- **Japanese.** The mod's text follows the game's text language (Options > Language Text & Audio). English is
  unchanged. Menu words, Materia, gear and boss names come from the game's own text; the rest is our translation. The
  Final Fantasy job names offered as loadout names use their usual Japanese names. Other languages get English, with
  the game's names as before.
- The Loadouts row's header is set before the game says which language it is in, so the native helper reads the
  text language from the game's option save (`ff7rebirthcommon.sav`, read only). If it can't, the header follows the
  language the game had last time (kept in `%LOCALAPPDATA%\MateriaLoadouts\language.txt`), else English.
- Japanese names are kept whole: up to 32 characters, cut between characters, never inside one. 1.0.2 could cut a
  name in the middle of a character, and its filter for control characters follows the C library's locale, which
  (in our offline tests on Windows) also takes bytes inside Japanese characters; it now takes ASCII control
  characters only. Share codes still paste into 1.0.2 (it shortens a long Japanese name).
- Long names and texts are measured by width, so Japanese lines wrap and cut at whole characters.

## 1.0.2

- **Native helper: game code found by name.** The helper now finds the 22 game functions it calls, the game's skill
  map and the loader's thread slot by name, through the address map library, and checks their code, instead of a
  table of addresses for the two 1.005 builds. Checked offline on the five older Steam builds from January 2025 to
  November 2025, Steam 1.005 and Epic 1.005: found on each, and on both 1.005 builds the same addresses as 1.0.1. Tested in the game on Epic and Steam 1.005
  (the row, a page, Save and Apply).
- **RebirthUI 1.3.1**, which draws the row and page, replaces 1.2.9: it too finds the game's code by name on any
  build, so the Loadouts row is no longer limited to the 1.005 builds. The zip's `LICENSE-RebirthUI.txt` is unchanged.

## 1.0.1 (packaging only)

- The zip carries RebirthUI's MIT notice (`LICENSE-RebirthUI.txt`): the native helper includes RebirthUI 1.2.9's code.
- The guide names RebirthUI 1.2.9 and its repository. Nothing extra to install.
- `main.dll` and the Lua scripts are byte-identical to 1.0.0.

## 1.0.0 (2026-12-06)

First version.

- A **Loadouts** row in Materia & Equipment names the loadout the character has on (or None) and opens a page in
  the game's item list: four slots per character and six team slots.
- Save, apply (with a preview), apply to another character, rename, overwrite, delete.
- Materia (sockets and the Summon slot), weapon with its weapon skills, armour and accessory, for one character or
  several.
- Names from a list: the character's name, then Final Fantasy job names ("Cloud: Paladin").
- Share codes: copy a loadout as text, paste it into an empty slot; it is matched to your own Materia and gear.
- Materia that don't fit their own weapon or armour fill empty sockets on the character's other gear, except
  Elemental and the Materia linked with it (its effect changes between weapon and armour).
- Linked pairs that do something together (Magnify + Fire) are kept together and shown joined with "+"; a pair
  that does nothing together (HP Up and Fire) is listed apart and can be split.
- Uses the game's own functions to move equipment (gear, Materia sockets, the Summon slot and weapon skills), so stats update as
  they do in the game's own menu; saves made with the mod load without it.
- After an Apply the page's Attributes panel shows the new stats straight away.
- If another mod also adds a row to Materia & Equipment, the Loadouts row comes after it (the list scrolls when it
  has more rows than fit).
- Tested on the Epic Games and Steam versions 1.005 (Windows).
