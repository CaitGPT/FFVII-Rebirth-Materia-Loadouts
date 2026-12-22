# Materia Loadouts: guide

## Install

Needs UE4SS 3.0.1 for FF7 Rebirth.

The Materia & Equipment row and page use RebirthUI 1.3.1 (MIT), built in: github.com/CaitGPT/RebirthUI, tag v1.3.1. Nothing extra to install.

1. Extract the zip into your game folder (the one that contains `End`). It places the `MateriaLoadoutsNative` and
   `MateriaLoadouts` folders in `End/Binaries/Win64/ue4ss/Mods/`, and the settings in `End/Mods/MateriaLoadouts/`.
2. In `mods.txt` in that folder, add these two lines above the `Keybinds` line, in this order:

   ```
   MateriaLoadoutsNative : 1
   MateriaLoadouts : 1
   ```

To remove it, delete the three folders and both lines. Your saves don't need the mod: equipment it changed loads as it is.
Your loadouts are kept in `%LOCALAPPDATA%\MateriaLoadouts\loadouts.txt` (with a `.bak` of the previous version).

## Settings

In `End/Mods/MateriaLoadouts/MateriaLoadouts.ini`, or with [reLink](https://www.nexusmods.com/finalfantasy7rebirth/mods/2635)
in the game under Options > Mods > Materia Loadouts. A change takes effect the next time you start the game.

- `Enabled`: show Loadouts in Materia & Equipment. Your saved loadouts are kept when it's off.
- `ShowOnGearList`: also show the loadout's name beside the character.
- `SummonsInNormalSlots`: `Automatic` (when another mod allows it), `Always` or `Never`.

Installing an update puts the defaults back. Keep the file there if you use reLink: reLink 2.1.0 closes the game at
start-up when it's missing.

## Use

Open **Materia & Equipment** and pick a character. The fourth row names the loadout they have on, or reads **None**
when what they wear matches none of their loadouts. Go down to it and press Confirm.

The page lists ten slots: the first four belong to the character you're looking at (LT/RT switches character), the
other six are **team slots** shared by everyone, for loadouts with two or more characters.

On an empty slot:

- **Save current setup here**: the character's Materia, weapon (with its weapon skills), armour and accessory. In a team
  slot you choose **Everyone available** or **Choose characters**.
- **Paste shared code**: reads a code from the clipboard (see Share) and shows the preview.

On a filled slot:

- **Apply**: shows every change first, then **Apply** or **Cancel**. For each character: each gear piece that changes,
  then the Materia each changed piece will hold, in socket order, with levels in stars as the game shows them and
  a linked pair joined by "+" when the two do something together (Magnify + Fire gives Fire the Magnify effect;
  HP Up and Fire in linked sockets do nothing together, so they're listed apart):

  ```
  Weapon Materia: Fire 3★ + Elemental 2★, Healing 4★ + Magnify 2★, Prayer 3★
  Armour Materia: HP Up 2★
  ```

  Then what goes back to your inventory and anything taken from a character outside the loadout.
- **Links**: when the gear to come doesn't link the sockets a working pair sits in (another character's weapon, or a
  weapon with fewer links), the preview lists it under **Links lost** and asks whether to rearrange. **Rearrange** moves
  those pairs into linked sockets of the same gear, or to the other gear when the pair does the same there (Magnify +
  Healing does; Elemental doesn't: on a weapon it adds the element to attacks, on armour it resists it). **Apply as is**
  keeps every Materia in its socket. Only pairs that do something together count as links: a pair that does nothing
  can be split. A Materia is never put into a socket the game doesn't show.
- **Apply to another character**: puts a one-character loadout on someone else. Materia, armour and accessory carry
  over; a weapon only goes to someone who can use it.
- **Share (copy code)**: puts a code on the clipboard, such as `MLD1-046M6-V3FEN-…`. Paste it anywhere: a message, a
  post, a video description.
- **Overwrite with current setup**, **Rename** (pick a name from the list: the character's name, then Final Fantasy
  job names such as "Cloud: Paladin"), **Delete**.

Back goes up one step; on the slot list it returns to Materia & Equipment.

## Shared codes

A code holds what someone else can match: for each character, the Materia kinds and levels in each socket, the
weapon, armour and accessory, and the socket links. Nothing else from your save.

Pasting matches the code to your own copies: Materia you aren't using first, at the same level if you have it, then the
nearest higher, then the highest you have. It keeps linked pairs together where your gear allows. The preview lists:

- **You don't have**: items you haven't found yet;
- **At a lower level**: a Materia you have, but below the level in the code;
- **Moved to the other gear**: a Materia with no free socket left on its own weapon or armour goes into an empty
  socket on the character's other gear ("Healing 4★ (on Aerith's weapon: no free socket on the armour)"). Elemental
  and the Materia linked with it never move between weapon and armour, because its effect changes there;
- **No free socket**: what still doesn't fit on either piece of gear;
- **Links lost**: pairs your gear doesn't link where they sit (see Links above);
- notes, such as a weapon the character can't use.

You choose **Apply the rest** or Cancel. A pasted code stays in its slot, and is matched again each time you apply it,
so it fills in as you collect the missing pieces. Spaces, line breaks and lower case don't matter when pasting; a
damaged or incomplete code is refused.

Weapon skills travel in the code but aren't applied from it: your own skill choices stay.

A saved loadout uses the exact Materia and gear you saved. If a piece is now on another character, it's taken back,
and the preview lists it as taken before you apply.

A loadout you saved on another save (loadouts are kept on your PC, not in the save), or one naming Materia or gear
that's no longer in your save (sold, for example), is applied the same way as a code: matched by kind and level, with
the preview saying so and listing anything missing.

## Other mods

- **Mods that change sockets, weapons or Materia** (more sockets, other characters using a weapon, new gear or Materia):
  the mod reads the game's tables as they are loaded, so it follows them. Saving says if a Materia sits in a socket the
  game doesn't show and so wasn't saved.
- **Summon materia in weapon and armour slots** (our OG Summoning Mechanics): saved and applied like any other Materia.
  Without a mod that allows it, a loadout or code with one there leaves it out and says so.
- **reLink and retroFITS**: the Loadouts row comes after the FITS row. A loadout doesn't save or change the FIT.
- A mod that adds sockets by changing the game's code instead of its tables isn't seen.
- **Mods that put Zack or Sephiroth in the party** (Zack and Sephiroth Combat Fix): the other seven work as usual, with
  that mod's sockets. Zack and Sephiroth have no loadouts of their own yet, and what they wear isn't taken. We
  haven't tested with either of them in the party.
- A loadout naming gear or Materia from a mod you've removed lists or refuses what's gone. One naming a weapon skill the
  game no longer has is refused.

## Known limits

- 1.1.0 was tested on the Steam version 1.005 (Windows). Earlier versions were tested on Epic Games and Steam; 1.1.0
  hasn't been run on Epic yet. Steam Deck (Proton) hasn't been tried.
- Characters who aren't available at that point in the story are left out, after you agree in the preview.
- Guests' Materia and gear (flashback characters) are never taken.
- If another mod also adds a row to Materia & Equipment, the Loadouts row comes after it. When there are more rows
  than fit, the list scrolls.
- The mod's texts follow the game's text language (Options > Language Text & Audio): English or Japanese; other
  languages get English. Item, character, Materia and boss names come from the game.
- On the Loadouts page the footer still shows the item list's "Deprioritize Equipped Gear" prompt; that button does
  nothing on the page.
