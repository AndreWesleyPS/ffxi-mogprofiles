# Mog Profiles

Keeps the settings of the add-ons that are open in a profile, and puts them back for any character, on any resolution.

<img src="docs/screenshots/mog-profiles.jpg" alt="The Mog Profiles window with a saved profile" width="800">

**L2 + R2 + Create (Back)** or `/profiles` opens the window.

To rename a profile, a keyboard shows on the screen: D-pad and Cross type, Square erases, Triangle changes big and
small letters, Circle cancels.

| Command | What it does |
|---|---|
| `/profiles save [name]` | keeps the settings of now |
| `/profiles apply <name>` | uses a profile |
| `/profiles list` | the profiles |
| `/profiles fit` | puts in place what was last used on another resolution |
| `/profiles undo` | the settings as they were before the last change |
| `/profiles auto on` or `off` | fits the screen by itself, or not |

- **Another character:** enter with it, open the window and apply the profile. Its missions, quests, pins and notes of the
  Journal are not touched. In Options, "New profiles are from" takes the settings of a character you are not playing.
- **Resolution:** when the game opens on another one, the places and the sizes change with it. Each resolution keeps its
  own places. It waits until you are standing still, out of a fight.
- **Hotbar:** a profile never changes what is on the hotbar of XIUI or on the Skill Book bar that is there. It is
  only brought when there is no hotbar yet (another computer).
- **Before every change** the settings of now are kept (the last 8 of each character, in `backups`). An undo that
  fails stays, to be tried again.
- **Profiles saved over or deleted** go to `old` (the last 10). Copy one back to `profiles` to have it again.
- **Add-ons:** the ones that change close and open again. In a profile, Right goes to the list, to leave some out.
- XIUI keeps its own profiles for every character: applying a profile here also changes the XIUI profile of the same name.

The files are in `config\addons\mogprofiles`. To take a profile to another computer, copy its file from `profiles`. A
profile has settings that the add-ons run as code: only use files from who you trust.

By AndreWesleyPS. License: GPL-3.0-or-later (see `LICENSE`).

## Install

Download the repository (**Code > Download ZIP**), and put the files in a folder named `mogprofiles` inside `Ashita\addons\`. Then type `/addon load mogprofiles`.
