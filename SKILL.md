---
name: wow-addon-sync
description: Sets up and troubleshoots WoW Sync, which keeps World of Warcraft addons and addon settings (keybinds, Edit Mode layouts, macros, SavedVariables) identical between a Windows PC and a Steam Deck or other Linux machine through a private GitHub repo. Use when someone wants to sync WoW addons or settings across machines or to and from a Steam Deck, runs a WoW sync download or upload, or reports addons, guide progress or settings not carrying over.
---

# WoW Sync

WoW Sync keeps World of Warcraft addons and their settings the same on two or
more machines by storing them in a **private GitHub repo**. Git only sends
what changed, so after the first upload each sync moves a few files.

Bundled in `scripts/`:

- `WoWSync.ps1` + `Start WoW Sync.bat`: the Windows tool (a window with
  buttons). The user double-clicks the `.bat`.
- `deck-sync.sh`: the same sync for a Steam Deck or other Linux machine,
  run from a terminal: `status`, `download`, `upload`.

Don't rewrite or regenerate the scripts from memory. Run or copy them from
`scripts/`. If a change is needed, edit the file there.

## What it syncs, and what it leaves alone

For one game version folder (`_retail_`, `_classic_era_`, `_forever_`, etc.):

- `Interface\AddOns`: the addons themselves.
- `WTF\Account`: everything account- and character-specific. In
  `WTF\Account\<account>\` and each `<realm>\<character>\` folder that
  includes `bindings-cache.wtf` (keybinds), `edit-mode-cache-account.txt` /
  `edit-mode-cache-character.txt` (Edit Mode layouts and which one each
  character uses), `macros-cache.txt`, `config-cache.wtf` (interface
  options), `chat-cache.txt`, `click-bindings-cache.txt` and the
  `SavedVariables` folders (addon settings).

Left alone:

- `WTF\Config.wtf` (graphics, resolution, sound device), so each machine
  keeps its own display settings.
- `*.bak` files.
- Addon folders matching the **exclude list** (default:
  `SpokenQuestsAudio*`, `SpokenReadablesAudio*`, `SpokenPlacesAudio*`, the
  ~2.9 GB of voiceover audio packs). Excluded folders are never uploaded,
  downloaded or deleted, so they're installed on each machine once by hand.
  Anything big or static belongs here: GitHub refuses any file over 100 MB
  and gets slow past ~1 GB per repo.

Keybinds, macros and Edit Mode layouts are also saved to Blizzard's servers
by default (`synchronizeBindings` etc. in `Config.wtf`), so they follow the
account even without this tool. With server sync off, the synced files are
what the game uses.

## How it works

The repo holds one folder per game version:

```
<version>/AddOns/...        the addons (minus excluded folders)
<version>/Account/...       WTF\Account
<version>/last_push.txt     line 1 "<machine> <yyyy-MM-dd HH:mm:ss>", line 2 "Flavor <version>"
.gitattributes              "* -text" so files stay byte-identical across Windows and Linux
```

- **Download**: fetch, make the local clone match GitHub exactly, back up
  this machine's `WTF\Account` to `<version folder>\WTF_sync_backups\<timestamp>`
  (newest 5 kept), then **mirror** the repo's AddOns and Account onto the
  game: addons not in the repo are removed (excluded ones aside).
- **Upload**: fetch, refuse (or ask) if GitHub has an upload this machine
  never downloaded, mirror the game's AddOns and Account into the clone,
  write `last_push.txt`, commit and push.
- Each machine remembers the last `last_push.txt` line 1 it synced, per
  version. That is how it knows whether GitHub is newer.

## Windows PC

### Giving someone the tool

Zip `WoWSync.ps1` and `Start WoW Sync.bat` together into one folder named
`WoWSync` and send the zip. The `.bat` only works next to the `.ps1`.
Windows may show "The publisher could not be verified" the first time; the
user clicks **Run**.

### Requirements

Windows 10 or 11 with **Git for Windows** (git-scm.com). Git Credential
Manager comes with it and handles the GitHub sign-in. Nothing else to
install: the window uses the built-in Windows PowerShell 5.1, robocopy and
Windows Forms.

### First-time setup (tell the user)

1. Create an empty **private** repo on GitHub, e.g. `wow-data`. No README.
2. Extract the zip somewhere permanent, e.g. `Documents\WoWSync`
   (not inside a OneDrive or Dropbox folder).
3. Double-click `Start WoW Sync.bat`.
4. In the window, set:
   - **WoW folder**: the folder containing `_retail_`, `_forever_`, etc.
     (often `C:\Program Files (x86)\World of Warcraft`)
   - **Game version**: pick from the dropdown
   - **GitHub repo**: the repo's HTTPS URL, e.g.
     `https://github.com/<user>/wow-data.git`
5. Exit WoW, then press **Upload only** on the PC whose setup they want to
   keep. The first time, a GitHub sign-in window opens: sign in there. The
   first upload sends everything and can take a while.
6. From then on press **Sync & Play** before every session and leave the
   window open until the game closes. It downloads if GitHub is newer,
   waits for WoW to start and exit, then uploads.

Settings live in `%APPDATA%\WoWSync\config.json`: `WowRoot`, `Flavor`,
`RepoUrl`, `LastSeen` (per version) and `ExcludeAddOns` (list of folder-name
patterns; edit it with the window closed). The local clone is
`%LOCALAPPDATA%\WoWSync\repo`.

## Steam Deck / Linux side

`WoWSync.ps1` doesn't run on Linux. Use `scripts/deck-sync.sh`, which writes
the identical repo format. On a Steam Deck, work in Desktop Mode (Konsole).
Nothing watches for the game to close, so the user asks for a **download**
before playing and an **upload** after exiting WoW. Forgetting the upload
means the PC's next download overwrites the Deck session.

Needs `bash`, `git` and coreutils, which SteamOS ships with; its system
partition is read-only, so don't plan on installing packages. Check with
`command -v git pgrep` and stop and tell the user if either is missing.

### One-time setup on the Deck

1. **GitHub sign-in (the user does this, not Claude).** The repo is
   private, so git needs a credential. Never ask for, read, type or store a
   token or password yourself; have the user do these steps in Konsole:
   1. On github.com: Settings → Developer settings → Personal access
      tokens → Fine-grained tokens → Generate. Repository access: only the
      WoW data repo. Permissions: Contents → Read and write.
   2. In Konsole:

      ```bash
      git config --global credential.helper store
      git clone https://github.com/<user>/<repo>.git ~/WoWSyncData
      ```

      Username: their GitHub username. Password: the token. Git saves it in
      `~/.git-credentials` (plain text, only readable by their account),
      so later pulls and pushes don't ask again.
2. **Find the WoW folder.** WoW runs under Proton or Wine, so it sits inside
   a Wine prefix. Search for the version folder:

   ```bash
   find ~ /run/media -type d -name '_forever_' -path '*World of Warcraft*' 2>/dev/null
   ```

   Its parent is the WoW folder. If several turn up, ask which install the
   user launches. If none turns up, WoW hasn't been installed and launched
   once on the Deck yet.
3. **Excluded addons.** Copy the excluded folders (the voiceover packs) into
   the Deck's `Interface/AddOns` once, from the PC or from where they were
   downloaded. The sync never touches them.
4. **Write the config.** Fill in the WoW folder path; keep `EXCLUDE` the
   same as `ExcludeAddOns` in the PC's `config.json`:

   ```bash
   mkdir -p ~/.config/wowsync
   cat > ~/.config/wowsync/config <<'EOF'
   WOW="/full/path/to/World of Warcraft"
   VER="_forever_"
   REPO="$HOME/WoWSyncData"
   EXCLUDE=('SpokenQuestsAudio*' 'SpokenReadablesAudio*' 'SpokenPlacesAudio*')
   EOF
   ```

5. Run `status`, then `download` (below).

### Every session

The script is in this skill's folder, e.g.
`~/.claude/skills/wow-addon-sync/scripts/deck-sync.sh`:

```bash
bash ~/.claude/skills/wow-addon-sync/scripts/deck-sync.sh status
bash ~/.claude/skills/wow-addon-sync/scripts/deck-sync.sh download   # before playing
bash ~/.claude/skills/wow-addon-sync/scripts/deck-sync.sh upload     # after exiting WoW
```

- `download` says "Already up to date" when nothing changed; `--force`
  downloads anyway.
- `upload` stops with exit code 3 if GitHub has an upload this machine never
  downloaded. Tell the user it would replace that newer session, and run
  `upload --force` only if they say so.
- Both refuse to run while WoW (`Wow*.exe` under Proton) is running.

## Rules that prevent problems

- **Always sync around play.** On Windows, start through Sync & Play. On the
  Deck, download before and upload after. A session that isn't uploaded is
  overwritten by the next download on that machine. If they forget, upload
  afterward.
- **Fully exit WoW before switching machines.** Addons write their settings
  only on logout, `/reload` or exit. A crash or force-quit loses that
  session's addon data no matter what syncs.
- **Update addons on one machine** (or not on both at once). The other gets
  them on its next download.
- **Different screen sizes:** the Deck's 1280×800 screen may need its own
  Edit Mode layout or addon profile. Which layout is active is also saved
  server-side, so switching layouts on one machine affects the others.

## Troubleshooting

Work from the evidence on the user's machine, not guesses:

- Windows: `%APPDATA%\WoWSync\config.json`, `%APPDATA%\WoWSync\last_git.log`
  (every git command and its output from the last sync),
  `%APPDATA%\WoWSync\last_robocopy.log`.
- Either machine: `git -C <clone> log --oneline -5` shows recent uploads;
  `<version>/last_push.txt` names the machine and time of the last one.

Common cases:

- **Git sign-in fails on Windows** (`Authentication failed`, exit code 128 in
  `last_git.log`): have the user open a terminal and run
  `git clone <repo URL> %TEMP%\wowsync-test` once; Git Credential Manager
  signs in and remembers it. Then delete that test folder and retry.
- **"Git for Windows is not installed":** install it from git-scm.com and
  reopen the window.
- **Push rejected as too large / a file over 100 MB:** the window or script
  names the file. Add that addon's folder to the exclude list on every
  machine, and install it by hand instead.
- **Deck: `Authentication failed` or a password prompt:** the saved token is
  missing or expired. The user makes a new fine-grained token and runs any
  `git -C ~/WoWSyncData fetch` in Konsole to enter it.
- **An addon missing or empty after a download:** check it's in the repo
  (`git -C <clone> ls-files <version>/AddOns/<name> | head`) and not matched
  by the exclude list. Reinstall it on the good machine, upload, then
  download.
- **Guide progress (RestedXP, Zygor, Questie) resets:** these save per
  character in `WTF/Account/<account>/<realm>/<character>/SavedVariables/`.
  Check the session was uploaded (`last_push.txt` names the right machine and
  time) and that the game was exited cleanly.
- **Lost settings after a download:** restore from
  `<version folder>/WTF_sync_backups/<newest>` with WoW closed, then upload.
  Older versions are also in git history:
  `git -C <clone> log -- <version>/Account/<path>`.
- **Window doesn't open:** run this in PowerShell from the WoWSync folder to
  see the error:
  `powershell -NoProfile -ExecutionPolicy Bypass -File .\WoWSync.ps1`
