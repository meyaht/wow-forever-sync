# WoW Addon Sync

| | |
|---|---|
| **Project name** | WoW Addon Sync (Claude skill: `wow-addon-sync`) |
| **Current goal** | Keep World of Warcraft addons and addon settings identical between the Windows PC and the Steam Deck |
| **Last completed** | Added the Steam Deck / Linux section to SKILL.md; Deck download and upload steps tested against a mock setup (not yet on a real Deck) |
| **What's next** | Get the shared cloud folder visible on the Deck; install this skill for the Deck's Claude; run the first real PC → Deck download and Deck → PC upload |
| **Standing rules** | Don't rewrite the scripts from memory, edit the files in `scripts/`. The Deck writes the exact same `sync.zip` + `last_push.txt` format as the PC tool. `WTF\Config.wtf` is never synced. |

## What's here

- `SKILL.md`: the Claude skill. Setup, how the sync works, troubleshooting, and the Steam Deck steps.
- `scripts/WoWSync.ps1`: the Windows tool (PowerShell + Windows Forms).
- `scripts/Start WoW Sync.bat`: double-click this to open the tool. Keep it next to `WoWSync.ps1`.

## Windows PC

Copy `scripts/` to a permanent folder (e.g. `Documents\WoWSync`) and double-click `Start WoW Sync.bat`. Setup steps are in `SKILL.md`, under **First-time setup**.

## Steam Deck

The Windows tool doesn't run on the Deck. Install this repo as a skill for the Deck's Claude and ask it to **download** before playing and **upload** after exiting WoW.

For Claude Code on the Deck, clone it straight into the skills folder (Desktop Mode, Konsole):

```bash
git clone https://github.com/meyaht/wow-forever-sync.git ~/.claude/skills/wow-addon-sync
```

To update later:

```bash
git -C ~/.claude/skills/wow-addon-sync pull
```
