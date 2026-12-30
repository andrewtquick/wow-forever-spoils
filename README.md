<p align="center">
  <img src="icon.png" alt="Spoils icon" width="128" height="128">
</p>

<h1 align="center">Spoils</h1>

<p align="center">
  A clean, fully customizable reskin of the group loot roll frames for <b>WoW Forever</b>.
</p>

Spoils replaces Blizzard's Need / Greed / Pass roll frames with a compact, flat design: a square item icon, a quality-colored name, roll buttons with live counts, and a timer bar that counts down to the end of the roll. Every part of it can be restyled from an in-game options window, and a searchable **roll history** keeps track of what dropped, where, and who won it.

---

## Features

**The roll frames**

- Square item icon with the **item level** in the corner (bottom right by default, configurable)
- Item name colored by quality, with a **Need / Greed / Pass** button row
- Each button shows **how many players chose it**
- **Countdown bar** that drains over the roll's duration, with seconds remaining (turns a warning color in the last few seconds)
- Your choice is marked on the bar with a check mark, your **roll number**, and the roll type
- Winner (`Won: Name`) or `Everyone passed` shown when the roll ends
- **Hover a row** to see every player's roll, sorted highest first (class-colored by default)
- **Hover Need, Greed or Pass** to see just the players who chose it, even after you have rolled
- Hover the icon for the normal item tooltip; shift-click it to link the item in chat
- Finished rolls linger for a few seconds (configurable) and then fade out

**Customization** (options window, `/spoils`)

- Scale, row width, icon size, spacing, stack direction (up or down), linger time
- Fonts, outlines and sizes for item names and small text, with a separate font / outline / size for the text on the bar
- Bar texture, height, quality or custom bar color, background color, border
- Row backgrounds and borders with colors, transparency, border size and padding
- **Five button styles**, shown as real previews in the dropdown: Classic, Flat Icons, Letters, Pills, Minimal, plus button size, spacing, and a color for each roll type
- **Roll tooltips**: show full names, first names, first name with last initial, or last names; color names by class, roll type or a custom color; plus font, outline, text size, background and border. Only the Spoils roll tooltips change, not the rest of the game's
- Fonts, bar textures, backgrounds and borders from **LibSharedMedia** are picked up automatically (ElvUI and many other addons register media there)
- A live preview of the rows is shown while the options window is open

**Moving the frame**

- A **drag bar** appears above the rolls whenever the options window is open or after `/spoils move`. It is never shown during real rolls.
- Lock the position to disable dragging.

**Roll history**

- `/spoils history` opens a log of every item that was rolled for, newest first
- Also opens with a **middle-click on the minimap button**, or a key of your choice: game menu > Options > Keybindings > **Spoils** > _Toggle roll history_
- **Click an item to expand it**, click again to collapse it; several can be open at once
- Each item shows when it dropped and, expanded, where (**World, Dungeon or Raid**, plus the zone and, when the game reports it, the boss)
- The **winner is listed first** with their Need / Greed choice and roll, then everyone else from the highest roll to the lowest, with passes last. Your own roll is marked **(me)**
- Hover an item for its tooltip; shift-click it to link it in chat
- **Right-click an item to announce the results** in Say, Party, Raid or Guild chat (only the channels you can use right now are offered). The winner comes first, then every Need roll and then every Greed roll, each from the highest to the lowest. Passes are left out:

  ```text
  Spoils - [Lightforge Breastplate]
  Roll Results
  ------------------------------
  Thrallfan .......... [Need] 97
  Mageface ........... [Need] 34
  Bobthebuilder ..... [Greed] 12
  ```

  Periods fill each result line to 30 characters. If a name is too long for that, every line is made longer by the same amount.

- **Filter the list** with the row of controls at the top of the window:
  - **Item**: type any part of the name; upper and lower case don't matter
  - **Quality**: show a single quality, such as Rare
  - **Location**: all of _World_, _Dungeon_ or _Raid_, or a single zone such as _Dungeon: Deadmines_
- Filters can be combined, and the lists only offer what is in your history. They stay set until you click **Reset filters**, `/reload` or log out
- Choose what is recorded on the **History** tab: all rolls, or only dungeon and / or raid rolls, from a minimum item quality up (green by default)
- Kept for 90 days by default (1 day to forever), separately for each character: you only see the rolls that character saw. Older entries are deleted at login and whenever a new item is recorded, or right away with `/spoils purge`
- _Reset to defaults_ keeps the log and how long it is stored; use **Clear all history** in the window to empty it, including items hidden by a filter

**Profiles**

- Save different setups under a name and switch between them on the **Profiles** tab, or with `/spoils profile <name>`
- Each character remembers which profile it uses; new characters start on _Default_. Characters on the same profile share every change
- A new profile starts as a copy of the current one

**Window size**

- The options and roll history windows each have a `[-] 100% [+]` control in the title bar. Both sizes are remembered; click the percentage to go back to 100%

**Minimap button**

- Left-click: options · Right-click: unlock / lock position · Middle-click: roll history · Shift-click: preview rolls · Drag: move the button

---

## Requirements

- **WoW Forever** (interface `16001`)
- Optional: [ElvUI](https://github.com/tukui-org/ElvUI) and/or any LibSharedMedia-based addon, for extra fonts and textures

Spoils only targets WoW Forever. It is not written or tested for other clients.

---

## Installation

1. Download the latest release (or clone this repository).
2. Copy the **`Spoils`** folder into your WoW Forever `Interface/AddOns` directory, so you end up with `Interface/AddOns/Spoils/Spoils.toc`.
3. Start the game, or run `/reload` if it is already running.
4. If the addon shows as out of date, tick **Load out of date AddOns** on the character select screen.

On login you should see `Spoils: loaded (client build ...)` in chat. Type `/spoils` to open the options.

### Using it with ElvUI

ElvUI has its own loot roll module, and it takes over the same frames. **Turn ElvUI's loot roll frames off** (in the ElvUI config under General, look for the _Loot Roll_ option in the Blizzard / Misc improvements section, then reload). Menu names vary between ElvUI versions. If you see two sets of frames, or Spoils' frames never appear, this is the first thing to check.

---

## Slash commands

| Command           | What it does                                                    |
| ----------------- | --------------------------------------------------------------- |
| `/spoils`         | Open or close the options window                                |
| `/spoils move`    | Show the drag bar and placement overlay; run again to hide them |
| `/spoils lock`    | Lock or unlock the frame position                               |
| `/spoils test`    | Show sample rolls so you can preview your styling               |
| `/spoils history` | Open or close the log of past rolls                             |
| `/spoils profile` | List profiles; add a name to switch (`/spoils profile Healer`)  |
| `/spoils purge`   | Delete history older than the limit set on the History tab      |
| `/spoils native`  | Hide or show Blizzard's own roll frames                         |
| `/spoils minimap` | Show or hide the minimap button                                 |
| `/spoils reset`   | Reset the frame position                                        |
| `/spoils debug`   | Toggle debug messages for troubleshooting                       |
| `/spoils events`  | Toggle a printout of loot / roll related game events            |

---

## Options

| Tab            | Contains                                                                                                                                                             |
| -------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **General**    | Scale, row width, icon size, spacing, linger time, stack direction, item level / counts / pass button toggles, hide Blizzard's frames, lock position, minimap button |
| **Text**       | Font, outline, item name size, small text size, item level position                                                                                                  |
| **Bars**       | Bar texture and height, bar color mode and color, bar background, border                                                                                             |
| **Bar Text**   | Bar text font, outline and size · countdown on/off and colors · low-time threshold · your roll number and its color · winner / everyone-passed text                  |
| **Background** | Row background and border textures, colors, border size, padding, quality-tinted icon border                                                                         |
| **Buttons**    | Button style (with previews), size, spacing, and the color for Need, Greed and Pass                                                                                  |
| **Tooltip**    | Name format and color, list passes when hovering a row, font, outline, text size, background and border of the roll tooltips, with a live preview                    |
| **History**    | Record all / dungeon / raid rolls, minimum item quality, how long to keep history, delete old entries                                                                |
| **Profiles**   | Switch, create and delete profiles                                                                                                                                   |

Settings are stored account-wide in the `SpoilsDB` saved variable, and each character's profile choice and roll history in `SpoilsCharDB`. **Reset to defaults** in the options window resets the current profile, except the frame and minimap button positions. The window sizes and how long history is kept are shared by all profiles and not reset.

---

## Troubleshooting

**No frame appears for a roll**

1. Run `/spoils test`. If the sample rows show, the frames themselves work.
2. Run `/spoils debug`, then do a real roll and read the grey lines in chat.
3. Run `/spoils events` for a full trace of loot and roll events the client sends.
4. If a roll can't be shown, Spoils prints the reason and **restores Blizzard's frame for that session** so you are never left unable to roll.

**Two sets of frames, or one set missing**
Disable ElvUI's loot roll frames, or any other addon that replaces them. Only one addon should own them.

**Blizzard's frames are still showing**
Make sure _Hide Blizzard's loot roll frames_ is ticked on the General tab (or run `/spoils native`).

When reporting a problem, please include your client build (shown in the login message), the grey `/spoils debug` lines for the roll, and any Lua error text.

---

## Known limitations

- **Need, Greed and Pass only.** WoW Forever has no Disenchant or Transmog rolls, so those buttons do not exist.
- Other players' rolls come from the loot history. If the game doesn't report a roll, its row may show fewer details than the game's own frame.
- The hover tooltip matches rolls to rows by item ID, so two identical items rolled at the same moment share one tooltip.
- Announced results write Need and Greed as words, because chat messages can't contain icons. The chat font gives letters different widths, so the rolls don't line up exactly even though every line has the same number of characters.
- Announcing sends one chat line per roll, all at once. In a large raid the game may hold back some lines.
- Icons are shipped as `.tga` (the format the client reads for custom textures).

---

## Project layout

```
Spoils/
├── Spoils.toc      Addon manifest
├── Media.lua       Built-in fonts / textures plus LibSharedMedia lookups
├── Native.lua      Hides Blizzard's roll frames (alpha + mouse only, no taint-prone changes)
├── Core.lua        Roll frames, roll tooltips, countdown, roll tracking, drag bar, slash commands
├── Config.lua      Options window, dropdowns, color pickers, button previews
├── History.lua     Roll history log, its filters, its window and announcing results
├── Bindings.xml    Key binding for the roll history
├── Minimap.lua     Minimap button
├── CHANGELOG.md    What changed in each version
└── Art/            Addon list icon and minimap icon (.tga)
```
