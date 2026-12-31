# Missing Buff Tracker

A World of Warcraft: Forever addon that alerts you, out of combat, when a buff you care about is missing.

**Download:** [CurseForge](https://www.curseforge.com/wow/addons/hynchs-missing-buff-tracker)

## Features

- Build your own list of buffs, by spell name or spell ID, from spells your character knows
- Link alternate buffs (such as group versions) so any one of them counts
- Flashing icon and name for each missing buff
- Alerts are hidden in combat
- Options panel, minimap button and addon compartment entry
- Settings saved separately for each character

## Usage

Type `/mbt` to open the options panel, or click the minimap button. Right-click the button to unlock the alerts and drag them.

| Command | Action |
|---|---|
| `/mbt` | Open the options panel |
| `/mbt add <name or ID>` | Track a buff |
| `/mbt remove <name or ID>` | Stop tracking a buff |
| `/mbt link <tracked buff> = <alternate buff>` | Count an alternate buff |
| `/mbt unlink <tracked buff> = <alternate buff>` | Remove an alternate |
| `/mbt list` | Show tracked buffs |
| `/mbt unlock`, `/mbt lock` | Move or lock the alerts |
| `/mbt reset` | Reset the alert position |
| `/mbt help` | List commands |

`/missingbuff` works the same as `/mbt`.

## Manual installation

1. Download the release zip from CurseForge or this repository's Releases page.
2. Extract it into `World of Warcraft\_forever_\Interface\AddOns\`.
3. Restart the game.

The folder must be named `MissingBuffTracker`. GitHub's "Source code" downloads use a different folder name, so rename it if you use one.

## Good to know

- Buffs are matched by name, so any rank counts.
- A tracked buff only alerts while your character knows the spell.
- Alerts are also hidden while you're dead, and when the game blocks addons from reading buffs.
- Alternate buffs don't need to be in your spellbook, so check their spelling.

## License

[MIT](LICENSE)
