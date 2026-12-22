# Materia Loadouts: how it works

Reference for the design as built, what was checked in the game, and the dead ends.

## Parts

| Part | What it does |
| --- | --- |
| `MateriaLoadoutsNative` (C++, UE4SS 3.0.1) | Reads the equipment from the game's save block as a text snapshot; applies a plan through the game's own functions; reads it back; writes the loadouts file and uses the clipboard on its own threads; guards the screen's list functions; handles Back on the page |
| `ml_model.lua` | Parses a snapshot; captures loadouts; plans an apply (or refuses, saying why); matches a shared code to the player's copies |
| `ml_store.lua` | The loadouts file: 4 slots per character, 6 team slots |
| `ml_share.lua` | Share codes |
| `ml_page.lua` | The page as a small state machine: slots, actions, preview, messages |
| `ml_ui.lua` | The Loadouts row, and the page drawn into the game's item list |

## The save data

Everything comes from the game's resident save block, through the game's own accessor. A snapshot lists, per
character, the weapon, armour, accessory and Summon slot, and the 8 weapon and 8 armour sockets; per Materia copy, its
item, AP, level and owner; per weapon copy, its weapon skills; per armour/accessory stack, the count owned. Its hash
(CRC-32 of the text) ties a plan to the state it was made on. Socket layouts (how many sockets, which are linked) come
from the game's Equipment and WeaponUpgrade tables and the character's weapon level: each extra socket or link opens
at a weapon level set by the weapon's upgrade tree. The rule matches every weapon the game drew in our tests and the
3,412 saves in our library.

Other mods change these tables, so the helper reads the ones the game has loaded: Equipment, WeaponUpgrade, Item,
Materia and PlayerTable (`native/src/tables.hpp`). A table in memory is the same image as in the game's files with its
names filled in, so the reader is checked offline against the vanilla files, where it must give exactly the built-in
data (`tests/tables_vanilla.py`). A mod's own table can start at any 4-byte address, so the reader assumes no more than that. It finds the five
tables in one walk of the object list (4-5 ms, once) and reads them on the helper's thread. It reads once per session, joins the tables itself and hands Lua only the rows that differ
from vanilla (by hash, `tables_vanilla_lines.hpp`): joining every row in Lua took 70-170 ms in our offline test, on the
game thread. Anything it can't read keeps the built-in vanilla copy (`ml_data.lua`), and the UE4SS log says which was used.

## Applying

1. The planner works out every socket, gear and owner change, and refuses (changing nothing) if a copy is gone, a
   socket doesn't exist on the planned gear, a gear item is short, or the save's records disagree with the sockets.
2. The native helper checks the hash, then makes the changes through the game's own code: Materia through the
   game's per-socket transaction (the path the menu uses, so Materia effects such as HP Up update), gear through the
   game's EquipWeapon/EquipArmor/EquipAccessory and Remove functions (which refresh stats themselves), the Summon slot
   through the game's Summon equip and remove functions, and weapon skills as the Weapon Skills row does it: the skill
   ID in the weapon's record, then the game's own update of the character's stat block (the skill's key comes from
   the game's own skill map).
3. It reads the state back and compares it with the plan.

The helper carries no addresses. At start-up it asks the address map library for each of these functions by name
(`native/src/sites.hpp`) and checks its code with short patterns, including the offsets the helper relies on (the
transaction's header and member array, the party manager, the refresh request's flag, the record set byte). The
skill map comes from the game's key lookup, and the loader's thread slot (below) from the map, checked against the
code that reads it. If anything is not as expected, the helper stays off and says why.

Raw writes to the save block were tried first and abandoned: they land, but the game's refresh is incremental, so
effects of removed Materia stayed counted (turn 1). The same happened later with the Summon slot (an Odin removed by
a raw write kept its stat bonuses until a reload, turn 14); turning on the refresh flag the game's Summon removal uses
fixed removal but dropped an equipped Summon's bonuses on every other refresh (turn 16). Now nothing is changed by a
raw write except values the game's own menu code also stores directly (the weapon-skill ID before its block update).

## Where the code runs

This game calls UFunctions from worker threads, and UE4SS 3.0.1 runs ExecuteInGameThread work on whichever thread
calls next: in turn 4, 7 of 10 dev applies queued that way ran off the game thread. So everything that changes the
game runs inside the Materia & Equipment screen's own UFunction hooks, which the game calls on its game thread. The
helper also checks the thread with the async loader's thread-local slot (only the game and loading threads have it)
and refuses otherwise. There's no ExecuteInGameThread and no ProcessEvent callback in the release path (both kill the
game under Proton). Nothing runs while the screen is closed: no loop and no polling.

## The row and the page

- The overview list has three rows of 58 px cells overlapped by the scroll box's bottom padding (49 px rows). Four
  rows fit the same height at 37 px (padding -21, the box's `DesiredCount` set to 4), so nothing else on the screen
  moves and the list never scrolls. Three attempts at a full-height row all made the Attributes panel overlap the
  play-time line. At 37 px the cells' round frames (44 px) touched, so each cell's frame and icon are drawn at 0.82
  about their centre (render transform only; the text keeps the game's size).
- Row 4 names the loadout the character has on, as the other rows name their gear; the header bar reads "Loadouts"
  while it is selected. A loadout is on when every part it holds matches what the character wears now (gear by item,
  Materia by kind); with several, the one last applied; with none, "None". The name is worked out in its own step
  (one read of the game) after each build of the overview, after the page closes, and when the overview comes back
  from Set Materia or a gear list. Its icon is the one the Materia panel shows for its weapon-skills row, copied from
  that widget (`Materia_List_All.Icon_Item_03`: the shown image set and its index).
- The helper swaps the native pointer of the screen's list UFunctions for a guard that costs one compare per call.
  For row 4 it runs the game's setup as if for the accessory row (so the cell has the game's look; the mod then sets
  its name and icon), and skips the game's select handler (which would show a "Manual" header and
  a Remove prompt).
- Pressing row 4 runs the game's own press handler as for the accessory row, so the game opens its item-list page
  with its own transition, focus and Back. While the page shows, the game's setup, select and press handlers for that
  list are skipped; the mod writes its rows into the cells and its texts into the game's info panel (whose root the
  game keeps hidden until its own select handler runs, turn 9).
- Back on the slot list is the game's (back to the overview). Deeper in, the helper answers Back in the window's own
  key handler (vtable slot 118) and signals Lua by calling a list function with a marker index, a call rather than a
  callback.
- Back to the overview leaves the game's highlight on the accessory row (the row it opened its list for); right after
  it, the mod selects row 4 instead, as the game returns to the row whose list was open.
- Another mod's rows: the first time the game builds the list, its row count says where the Loadouts row goes. The
  game builds three; more means another mod added rows in the build, and the Loadouts row is the next one. Then only
  the item count grows: the other mod's row size and how many rows show are left as it set them, and the list scrolls
  when it has more rows than it shows. The guards move to that index before the other rows are set up.
- Beside reLink: reLink carries its own copy of RebirthUI, and only that one shows retroFITS's FITS row. The copy that
  starts first runs the screen, so when a loaded module exports `RF_GetUI` the helper waits on a thread of its own until
  RebirthUI's shared registry exists (reLink makes it at the title menu), then joins (`native/src/ui_bridge.hpp`).
- RebirthUI keeps the Materia orbs on a page in full colour with a filter in `UserWidget:SetColorAndOpacity`'s native
  pointer, for the rest of the session. reLink 2.1.0's Mods page wants the game's own pointer there and otherwise says
  "No mod settings available", so the helper takes the filter out when the Loadouts page closes and puts it back when
  it opens. It does that only for a filter that sits in reLink's module.
- The list reuses its cells when it scrolls. What the mod changes on its row's cell (the icon images shown, the
  counter and lock hidden) is recorded per cell, and put back before the game sets that cell up for another row.
- If another mod already holds the window's key handler slot, the helper goes in front of it and passes it every key
  it doesn't answer itself, as that mod passes them to the game's handler.
- Each press does one bounded piece of work: the save is read only by the actions that need it, and the list's cell
  widgets are found once per opening.
- The gear curve beside the character gets a fourth entry through RebirthUI's `set_chain_entry`: the game's own
  chain entry, with the item list's Materia icon (`Icon_ItemList` 2) and the row's name ("No loadout" for None). It
  follows weapon, armour and accessory, and any entry another mod adds itself (an outfit). The mod sends it with the
  row's text, only when it changes for that member, since each send repaints the chain.

## Share codes

`MLD1-` followed by Crockford base32 in groups of five. The bytes: a version, the name, the battle party, then per
character the parts, weapon/armour/accessory item keys, weapon skills, socket links, and 16 sockets plus the Summon
slot as Materia item key and level; a CRC-32 at the end. About 176 characters for one character with everything,
460 for three. Pasting finds the code inside other text and accepts lower case, spaces and line breaks; damage fails
the checksum.

A code is matched to the receiver's copies before the normal planner runs: free copies first (on that character,
unequipped, or on a character the loadout rewrites), the same level, then the nearest higher, then the highest
lower; ties go to the copy already in that very socket; Materia is taken from a character outside the loadout only
when there's no free copy. Linked pairs that work together stay together or move to a free linked pair; a pair that does nothing
together is two separate Materia. Leftovers fill empty sockets on the character's other gear, except Elemental and the
Materia it works with. What can't be matched is reported, and the player chooses to apply the rest or cancel.

## Checked in the game (Epic 1.005)

| Turn | What |
| --- | --- |
| 1-3 | Raw writes vs the menu (abandoned); Materia and gear through the game's functions equal the menu's result byte for byte |
| 4 | Save and reload of a mod-applied loadout (in-game load and fresh launch): no crash, same state |
| 5 | Applies from the screen's hooks: 3 of 3, apply 2-5 ms; a simulator battle after an apply (HUD = menu, removed spell gone); a save made with the mod loads after uninstalling it, same stats and spells |
| 6 | A share code through the real clipboard after stripping two characters: same Materia kinds and levels back; save and reload; item names from the game's text lookup |
| 7 | The Loadouts row with pad and keyboard; LT/RT; Back |
| 8 | The page: save, share, paste and apply, Back at every level |
| 9 | The info panel; leaving the page returns the item list to the game |

Not yet checked: the Steam version, Steam Deck/Proton (including the clipboard there), a release-shaped install's
timings, weapon skills from shared codes.

## Performance

Nothing runs outside the screen. In it, each press: read + parse 4-6 ms when an action needs the state, plan 0-1
ms, apply 2-5 ms, encode/decode under 1 ms, paste 0.04 ms (copy, 8.5 ms, is on the helper's thread). File writes
are on the helper's thread. Budget: no callback over 8 ms; release-shaped measurements are still to come.

## Dead ends

- ExecuteInGameThread for applies (wrong thread 7 of 10 times).
- Raw save-block writes plus a recompute (stale Materia effects).
- A full-height fourth row (overlaps the Attributes panel at 1080p).
- Calling a method on a widget property that doesn't exist: UE4SS returns a null object and the call crashes the game
  (UE4SS.dll+4878aa); `pcall` doesn't catch it. Only call methods on objects that pass `IsValid`.
