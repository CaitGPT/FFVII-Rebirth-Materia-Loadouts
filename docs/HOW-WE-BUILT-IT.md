# How we built Materia Loadouts

The mod was built by an AI (Claude Opus 5.5 in Claude Code) in short game turns between other work on the same PC, with
the human owner setting the direction. Every change to the game was tested in the game through a harness that drives
FF7 Rebirth with real button presses and reads the screen and the save data. This is the order things happened in,
including what didn't work.

## 1. Where the equipment lives

The game keeps a resident copy of the save in memory. A small C++ helper finds it through the game's own accessor and
writes a text snapshot: each character's weapon, armour, accessory, Summon slot and 16 sockets; each Materia copy's
item, AP, level and owner; each weapon's skills; each gear stack's count. The same snapshot can be made from a save
file on disk, so the planner was written and tested offline against real saves before touching the game.

Socket layouts aren't in the save: they come from the game's Equipment table plus the character's weapon level. Our
first rule was wrong, though it fit all 3,500 weapon records in 500 saves. It read the wrong byte as the weapon level
and opened one socket step per level. It fit only because one Materia sits past the sockets in almost every early save
(Cloud's HP Up in socket 6, which the game doesn't draw), and the wrong rule happened to cover it. Comparing the counts
with the game's own Materia screens on two saves showed six of seven characters wrong. The right rule reads the level
the Upgrade Weapons screen shows, and takes from each weapon's upgrade tree the level at which each socket or link
opens. A check that only asks "does every filled socket fit" couldn't tell the two rules apart; the screens could.

## 2. Moving things: raw writes, then the game's own functions

The first apply wrote the new socket values straight into the save data and asked the game to recompute. It landed,
and the menu showed it, but the game's refresh is incremental: a removed HP Up still counted. We compared every
change byte for byte with the same change made by hand in the vanilla menu, then found the functions the menu itself
uses: a per-socket Materia transaction, and EquipWeapon / EquipArmor / EquipAccessory / Remove for gear. With those,
the mod's result matched the menu's exactly, stats included.

The Summon slot and weapon skills were still raw writes plus a refresh, and the same trap caught us again: removing
Odin left his stat bonuses counted (turn 14). Write watchpoints on the Summon field and a weapon-skill slot, set while
we changed them by hand, led to the functions the menu calls (turn 15). A first shortcut, turning on the refresh flag
the Summon removal uses for every refresh, fixed the removal but wiped an equipped Summon's bonuses whenever anything
else was refreshed (turn 16). So both go through the game's functions now: Summon equip and remove, and for weapon
skills the menu's own block update, with the skill's key taken from the game's skill map.

## 3. The thread problem

This game calls many functions from worker threads, and UE4SS's "run this on the game thread" queue ran our applies
on whatever thread called next: 7 of 10 test applies landed on the wrong thread and were refused. The fix was to run
everything that changes the game inside the Materia & Equipment screen's own functions, which the game calls on its
game thread, and to check the thread with something only the game and loading threads have (the async loader's
thread-local slot). A side effect we wanted anyway: nothing runs while the screen is closed.

## 4. Proving it's safe

- Save and reload after an apply, from the menu and from a fresh launch: same state.
- A simulator battle after an apply: the HUD matched the menu, and a removed spell was gone from the battle menu.
- A save made with the mod, loaded after uninstalling it: same stats, same spells, identical data.

## 5. Sharing

The owner asked for loadouts that can be shared between players. A saved loadout names exact Materia copies, which
only exist in one save, so a code holds kinds and levels instead, and the receiving game matches them to its own
copies: spare copies first, the same level if it has one, linked pairs kept together, and a list of anything that
doesn't fit. The text is base32 with a checksum, so Reddit or Discord formatting can't damage it unnoticed. In the
game, we stripped two characters, pasted their code back from the real clipboard, and got the same Materia at the same
levels.

## 6. A row that fits

The owner wanted a row in Materia & Equipment. The game's list is three 49 px rows; a fourth at that size pushes the
Attributes panel into the play-time line (tried twice). Four rows at 37 px fit the same height with nothing moved.
The row also needed the list's "desired count" raised, or it was clipped, and the Materia icon needed an image picked
as well as being shown.

The owner looked at the screenshots and kept the row, but the round frames of the four icons touched at that spacing.
Shrinking the icon alone changed nothing, because the frame is a separate part of the cell; shrinking the frame and
the icon together, to 0.82 of their size, left a gap and kept the text at the game's size. The owner then asked for
two more things: the row should name the loadout the character has on, the way the other rows name the weapon,
armour and accessory, and use the Materia panel's weapon-skills icon. The name is worked out after the screen is
built and whenever the player comes back to it; a first version missed a change made in Set Materia straight after
opening the screen, so now a small fingerprint of what the character wears is compared on every cursor move.

## 7. A page from the game's own parts

Instead of drawing new windows, the page reuses the game's item list: pressing Loadouts runs the game's own handler
for the accessory row, so the game opens its list with its transition, focus and Back; the mod then skips the
game's handlers for that list and writes its own rows and texts. Things we learned the hard way:

- The page didn't close when leaving it: the screen-state byte after Back was 36, not the 4 we expected. Now it closes
  on any overview event outside the list states.
- The info panel stayed invisible: its root is hidden until the game's own select handler shows it.
- It opened on Cloud's slots for everyone: the title text holds a text key (`$menu_partyname_0005_0002`), not the
  name. Reading the number from the key works in every language.
- Calling a method on a widget property that doesn't exist crashed the game (UE4SS returns a null object). Everything
  now checks `IsValid` first.
- Each press has an 8 ms budget. Reading and parsing the save takes 6-8 ms, so it happens once per page opening, on
  the first cursor move; widgets are found once per opening; the preview is a compact summary.

- After an Apply the stats panel kept the old numbers: it draws from the screen's own copy of the stats. Calling
  the screen's own character-select handler for the character already shown refreshes it, at the same cost as moving
  through the character list by hand (15-16 ms against 16-22 ms).
- The footer still shows the item list's "Deprioritize Equipped Gear" prompt. The game writes that text itself on
  every move, and finding the widget to change it costs 40-50 ms, so it stays; the button does nothing on the page.

## 8. Measuring

With `perf_window` on the same save: Materia & Equipment with the mod idles at the same 30 fps with no stalls as the
vanilla screen; in the field, where the mod runs nothing, stalls varied between runs from 10 to 40 ms per second with
or without it.

## 9. On Steam

Steam 1.005 was tried on a bare player-style install: UE4SS, its 1.005 fix and this mod only. Every page action,
sharing and pasting, applying, and the loadout name all worked. A save and reload couldn't be done there, because
the Steam test account had no free test slot; on the Epic copy every apply was checked with a save and a reload.

## 10. Beside other mods

A player reported that saved loadouts came back incomplete, and then found the cause: another mod gives gear up to
eight sockets, and ours worked from a copy of the game's original equipment tables. Version 1.1.0 reads the tables the
game has loaded, so it sees what other mods changed. The reader is checked offline against the original files, where it
has to give exactly the data we used to carry.

Our own summoning mod puts summon materia in weapon and armour slots, which the first versions refused. They're now
saved and applied like any other Materia. Without a mod that allows it, they're left out and the preview says so.

Running beside reLink and retroFITS turned up two faults of ours. Our copy of RebirthUI started before reLink's, and
only reLink's copy shows the outfit row, so that row went missing. The mod now waits for reLink's copy and joins it.
Then, once the Loadouts page had been opened, reLink's own Mods page said there were no settings: RebirthUI keeps
Materia orbs in full colour by standing in front of one game function for the rest of the session, and that page
expects the game's own. The mod now steps out of the way when the page closes.

On Steam, with those mods installed, moving through the characters and the rows stayed at 30 frames per second, with no
frame over 50 ms.
