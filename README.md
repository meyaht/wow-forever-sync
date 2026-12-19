# WoW Addon Sync

| | |
|---|---|
| **Project name** | WoW Addon Sync (Claude skill: `wow-addon-sync`) |
| **Current goal** | Keep WoW Forever addons, keybinds, Edit Mode layouts and addon settings identical between the Windows PC and the Steam Deck, through the private repo `meyaht/wow-forever-data` |
| **Last completed** | 2026-12-19: switched the sync from a shared cloud folder to GitHub; voiceover packs excluded; Deck script `deck-sync.sh` tested end to end against a local test repo |
| **What's next** | First upload from the PC; GitHub sign-in on the Deck; copy the voiceover packs to the Deck once; first Deck download |
| **Standing rules** | Don't rewrite the scripts from memory, edit the files in `scripts/`. Windows and Deck write the exact same repo format. `WTF\Config.wtf` is never synced. The data repo stays private. Exclude lists match on every machine. |

## What's here

- `SKILL.md`: the Claude skill. How the sync works, setup, troubleshooting, Steam Deck steps.
- `scripts/WoWSync.ps1` + `scripts/Start WoW Sync.bat`: the Windows tool. Double-click the `.bat`.
- `scripts/deck-sync.sh`: the Steam Deck / Linux side (`status`, `download`, `upload`).

The addons and settings themselves live in the private repo **meyaht/wow-forever-data**, not here.

## Windows PC

Run `scripts/Start WoW Sync.bat`. Settings: WoW folder `C:\Program Files (x86)\World of Warcraft`, game version `_forever_`, GitHub repo `https://github.com/meyaht/wow-forever-data.git`. Press **Sync & Play** before every session.

## Steam Deck

Clone this repo into Claude Code's skills folder (Desktop Mode, Konsole), then start `claude`:

```bash
git clone https://github.com/meyaht/wow-forever-sync.git ~/.claude/skills/wow-addon-sync
claude
```

Then ask Claude to do the WoW Sync Steam Deck setup. The GitHub sign-in for the private data repo is a step you do yourself in Konsole (SKILL.md, "One-time setup on the Deck").

Every session: "wow sync download" before playing, "wow sync upload" after quitting WoW.

To update the skill later:

```bash
git -C ~/.claude/skills/wow-addon-sync pull
```
