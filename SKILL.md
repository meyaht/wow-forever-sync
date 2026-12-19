---
name: wow-addon-sync
description: Sets up and troubleshoots WoW Sync, a Windows tool that keeps World of Warcraft addons and addon settings identical between two machines through a shared cloud folder, including a Steam Deck or other Linux machine handled by hand in the same format. Use when someone wants to sync WoW addons, SavedVariables or UI settings across computers or to and from a Steam Deck, or reports addons, guide progress or settings not carrying over.
---

# WoW Sync

WoW Sync is a small Windows tool (PowerShell with a window) that keeps World of
Warcraft addons and their settings the same on two PCs. It works through any
folder both PCs can see, normally OneDrive or Dropbox. A Steam Deck (or other
Linux machine) can be one of the two; the tool doesn't run there, so follow
**Steam Deck / Linux side** below for that machine.

The tool is bundled with this skill in `scripts/`:

- `WoWSync.ps1`: the tool itself
- `Start WoW Sync.bat`: the file the user double-clicks to open it

## Giving someone the tool

Zip both files from `scripts/` together into one folder named `WoWSync`
(`WoWSync/WoWSync.ps1` and `WoWSync/Start WoW Sync.bat`), send the zip as a
single download, and walk them through the setup below. Always deliver both
files in one zip: the `.bat` only works next to the `.ps1`.

Don't rewrite or regenerate the scripts from memory. Copy them from `scripts/`.
If a change is needed, edit the copy and re-zip.

## What it syncs, and what it leaves alone

For the chosen game version folder (`_retail_`, `_classic_era_`,
`_anniversary_`, etc.):

- `Interface\AddOns`: the addons themselves
- `WTF\Account`: all addon settings (SavedVariables), per-character settings,
  macros and chat layout caches. That includes, in `WTF\Account\<account>\`
  and each `<realm>\<character>\` folder: `bindings-cache.wtf` (keybinds),
  `edit-mode-cache-account.txt` / `edit-mode-cache-character.txt` (Edit Mode
  layouts and which one each character uses), `macros-cache.txt`,
  `config-cache.wtf` (interface options), `chat-cache.txt` and
  `click-bindings-cache.txt`. Only `*.bak` files are skipped.

It deliberately does **not** sync `WTF\Config.wtf` (graphics, resolution,
sound device), so a desktop and a laptop keep their own display settings.
Keybindings, macros and Edit Mode layouts are also stored on Blizzard's servers
by default, so those follow the account anyway.

## How it works

The shared folder gets one subfolder per game version, each holding a single
`sync.zip` and a `last_push.txt` marker. Zipping matters: addons are tens of
thousands of small files, and cloud clients choke on syncing them loose.

- **Sync & Play**: downloads the latest copy if it's newer than this PC's,
  waits while the user launches WoW from Battle.net and plays, then uploads
  automatically when the game closes. This is the button to use every session.
- **Download only / Upload only**: either half by hand, each with a
  confirmation before overwriting.
- Before every download it backs up this PC's `WTF\Account` to
  `<version folder>\WTF_sync_backups\<timestamp>` and keeps the last 5.
- Each upload records the zip's SHA-256 in `last_push.txt`. A download refuses
  to run until the zip in the shared folder matches, which stops it from
  installing a half-synced zip.
- A shared copy uploaded from a different game version is refused.
- Downloads **mirror**: addons on this PC that aren't in the shared copy are
  removed. That's what keeps both PCs identical.

Settings (WoW folder, game version, shared folder, last-seen upload per
version) are saved per PC in `%APPDATA%\WoWSync\config.json`. Replacing the
script files doesn't reset them.

## First-time setup (tell the user)

1. Extract the zip somewhere permanent on **both** PCs, e.g. `Documents\WoWSync`.
2. Double-click `Start WoW Sync.bat`.
3. In the window, set:
   - **WoW folder**: the folder containing `_retail_`, `_classic_era_`, etc.
     (often `C:\Program Files (x86)\World of Warcraft`, but check)
   - **Game version**: pick from the dropdown; it lists whatever version
     folders exist, so new clients show up automatically
   - **Shared folder**: a folder both PCs sync, e.g. `OneDrive\WoWSync`.
     It must be the same cloud folder on both machines.
4. On the PC whose addons and settings they want to keep, press
   **Upload only**.
5. Wait until the cloud client shows it's fully synced on the other PC, then
   press **Sync & Play** (or **Download only**) there.
6. From then on, open WoW Sync and press **Sync & Play** before every session,
   on whichever PC they're using, and leave the window open until the game
   closes.

## Rules that prevent problems

- **Always start through Sync & Play.** Playing without it means that
  session never gets uploaded, and the next download on that PC overwrites it.
  If they forget, press **Upload only** afterward.
- **Fully exit WoW before switching PCs.** Addons write their settings to disk
  only on logout, `/reload` or exit. A crash or force-quit loses the session's
  addon data no matter what syncs.
- **Let the cloud folder finish syncing before downloading.** The tool refuses
  an incomplete zip, but the user still has to wait for it.
- **Update addons on one PC only** (or not on both at once). The other PC
  receives them on its next download.
- **Different screen sizes:** UI addons like ElvUI, WeakAuras and Details
  store layouts per character or profile, not per PC. A laptop may need its own
  profile that the user switches to by hand.

## Troubleshooting

Work from the evidence on the user's machine where possible, not guesses. Useful files:

- `%APPDATA%\WoWSync\config.json`: which WoW folder, version and shared folder
  this PC uses, and the last upload it saw per version
- `%APPDATA%\WoWSync\last_robocopy.log`: the last copy step's log
- `%APPDATA%\WoWSync\last_error.log`: the last zip or unzip failure
- `<shared folder>\<version>\last_push.txt`: line 1 is `<PC name> <time>` of
  the last upload; then `Flavor` and `Zip <sha256> <bytes>`

Common cases:

- **"The zip doesn't match the last upload yet":** the cloud client is still
  syncing. Wait, check its tray icon, and try again. If it never matches, the
  uploading PC's cloud client is stuck; fix that and press **Upload only**
  there again.
- **"Made by an older version of WoW Sync":** the shared folder has the old
  loose-file format. Press **Upload only** once on the PC that was played last.
  That upload also deletes the old loose `AddOns`/`Account` folders.
- **An addon (e.g. Questie) is missing or empty after a download:** check the
  addon's folder in the shared copy's zip and on the uploading PC. Empty addon
  folders usually mean a download ran on an incomplete copy. Reinstall the
  addon on the good PC, then **Upload only** and download again.
- **Guide progress (RestedXP, Zygor, etc.) resets:** these save per character
  in `WTF\Account\<account>\<realm>\<character>\SavedVariables\`. Check that
  the session was uploaded (`last_push.txt` names the right PC and time) and
  that the game was exited cleanly.
- **Lost settings after a download:** restore from
  `<version folder>\WTF_sync_backups\<newest>` with WoW closed, then
  **Upload only**. The tool backs up settings, not addons; addons come back by
  reinstalling them or downloading again from a good copy.
- **Characters' settings don't line up across versions:** settings are keyed by
  account, realm and character name, so they only carry over between game
  versions when those match.
- **Window doesn't open:** run this in PowerShell from the WoWSync folder to
  see the error:
  `powershell -NoProfile -ExecutionPolicy Bypass -File .\WoWSync.ps1`

## Steam Deck / Linux side

`WoWSync.ps1` can't run on a Steam Deck or any Linux machine: it needs
Windows PowerShell 5.1, Windows Forms and robocopy. Don't give the user the zip
for the Deck. The Windows PC keeps using the tool unchanged. On the Deck,
Claude does the two halves by hand in the terminal (Desktop Mode), writing the
exact same `sync.zip` + `last_push.txt` format so the PC tool accepts the
Deck's uploads and the Deck accepts the PC's.

The Deck has no window waiting for the game to close, so the user asks for a
**download** before playing on the Deck and an **upload** after exiting WoW
there. Forgetting the upload means the PC's next download overwrites the Deck
session, same as playing without Sync & Play on a PC.

Everything below uses only `bash`, coreutils and `python3`, which SteamOS
ships with; its system partition is read-only, so don't plan on installing
packages. Check first: `command -v python3 sha256sum stat`. If any is
missing, stop and tell the user.

### One-time setup on the Deck

1. **Shared folder.** The Deck must see the same cloud folder as the PC (the
   PC's path is in `%APPDATA%\WoWSync\config.json`, key `Share`). OneDrive has
   no official Linux client, so if the PC uses OneDrive, a third-party client
   has to be set up on the Deck first. Confirm with `ls` that
   `<shared>/<version>/sync.zip` and `last_push.txt` are visible on the Deck
   and match the PC's.
2. **WoW folder.** WoW runs under Proton or Wine, so it sits inside a Wine
   prefix. Find it (swap `_retail_` for the version in use; WoW Forever is
   `_forever_`):

   ```bash
   find ~ /run/media -type d -name '_retail_' -path '*World of Warcraft*' 2>/dev/null
   ```

   The parent of the folder found is the WoW folder. If several turn up, ask
   the user which install they launch.
3. **Save the paths** so later sessions skip the search. Fill in the three
   values:

   ```bash
   mkdir -p ~/.config/wowsync ~/.cache/wowsync
   cat > ~/.config/wowsync/config <<'EOF'
   WOW="/full/path/to/World of Warcraft"
   VER="_retail_"
   SHARE="/full/path/to/shared/WoWSync"
   EOF
   ```

Every download or upload starts with this, and stops if it doesn't print
PATHS-OK (the steps below delete and replace folders, so never run them with
empty paths):

```bash
source ~/.config/wowsync/config
G="$WOW/$VER"; S="$SHARE/$VER"; T=~/.cache/wowsync
[ -n "$WOW" ] && [ -n "$VER" ] && [ -n "$SHARE" ] && [ -d "$G" ] && echo PATHS-OK
```

`T` is used instead of `/tmp`, which is RAM on SteamOS.

### Download to the Deck (before playing)

1. **WoW must be closed:**
   `pgrep -fi 'World of Warcraft/_' >/dev/null && echo RUNNING`. If it prints
   RUNNING, stop and tell the user to exit the game.
2. **Read the manifest.** Windows writes `last_push.txt` with CRLF, so strip
   `\r`:

   ```bash
   mapfile -t M < <(tr -d '\r' < "$S/last_push.txt")
   STAMP="${M[0]}"; FLAVOR=$(printf '%s\n' "${M[@]}" | sed -n 's/^Flavor //p')
   ZIPLINE=$(printf '%s\n' "${M[@]}" | sed -n 's/^Zip //p')
   ```

   - If the file is missing: nothing uploaded yet; stop.
   - If `ZIPLINE` is empty: old loose-file format; the PC must press
     **Upload only** once. Stop.
   - If `FLAVOR` is set and differs from `$VER`: wrong game version. Stop.
   - If `$STAMP` equals the contents of `~/.config/wowsync/last_seen_$VER`:
     the Deck is already up to date. Stop, no download needed.
3. **Check the zip finished syncing.** The manifest's hash is uppercase hex;
   compare case-insensitively:

   ```bash
   H=$(sha256sum "$S/sync.zip" | cut -d' ' -f1); B=$(stat -c %s "$S/sync.zip")
   [ "${ZIPLINE,,}" = "${H,,} $B" ] && echo MATCH || echo NOMATCH
   ```

   NOMATCH means the cloud client is still syncing. Change nothing; tell the
   user to wait and retry.
4. **Unzip to a scratch folder and check it:**

   ```bash
   rm -rf "$T/extract" && python3 -m zipfile -e "$S/sync.zip" "$T/extract"
   [ -d "$T/extract/AddOns" ] && [ -d "$T/extract/Account" ] && echo OK
   ```

   No OK: stop, change nothing.
5. **Back up this machine's settings** and keep the newest 5:

   ```bash
   if [ -d "$G/WTF/Account" ]; then
     mkdir -p "$G/WTF_sync_backups"
     cp -a "$G/WTF/Account" "$G/WTF_sync_backups/$(date +%Y%m%d-%H%M%S)"
     ls -1d "$G/WTF_sync_backups"/*/ | sort -r | tail -n +6 | xargs -r -d '\n' rm -rf
   fi
   ```

6. **Mirror in** (replace, don't merge, so both machines end up identical):

   ```bash
   mkdir -p "$G/Interface" "$G/WTF"
   rm -rf "$G/Interface/AddOns" && cp -a "$T/extract/AddOns" "$G/Interface/AddOns"
   rm -rf "$G/WTF/Account"      && cp -a "$T/extract/Account" "$G/WTF/Account"
   rm -rf "$T/extract"
   printf '%s\n' "$STAMP" > ~/.config/wowsync/last_seen_$VER
   ```

   `WTF/Config.wtf` is left alone, as on Windows, so the Deck keeps its own
   graphics settings.

### Upload from the Deck (after exiting WoW)

1. **WoW must be closed** (same `pgrep` check as above).
2. **Check for a newer shared copy.** If line 1 of `$S/last_push.txt` (CRLF
   stripped) differs from `~/.config/wowsync/last_seen_$VER`, the PC uploaded
   since the Deck last downloaded. Tell the user that uploading will overwrite
   the PC's newer session, and upload only if they confirm.
3. **Zip** with the entry names the PC tool expects (`AddOns/...` and
   `Account/...`, forward slashes, `.bak` files skipped):

   ```bash
   python3 - "$G" "$T/upload.zip" <<'EOF'
   import os, sys, zipfile
   game, out = sys.argv[1], sys.argv[2]
   pairs = (('AddOns', os.path.join(game, 'Interface', 'AddOns')),
            ('Account', os.path.join(game, 'WTF', 'Account')))
   for _, base in pairs:
       if not os.path.isdir(base):
           sys.exit('Missing ' + base + ' - log in to the game once first.')
   with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED, compresslevel=1) as z:
       for prefix, base in pairs:
           for root, dirs, files in os.walk(base):
               rel = os.path.relpath(root, base)
               arc = prefix if rel == '.' else prefix + '/' + rel.replace(os.sep, '/')
               if rel != '.' and not dirs and not files:
                   z.writestr(arc + '/', '')
               for f in files:
                   if not f.endswith('.bak'):
                       z.write(os.path.join(root, f), arc + '/' + f)
   EOF
   ```

4. **Hash, move into the shared folder, then write the manifest** in the PC
   tool's format (line 1 `<machine> <yyyy-MM-dd HH:mm:ss>`, then
   `Flavor <version>`, then `Zip <SHA256 uppercase> <bytes>`):

   ```bash
   H=$(sha256sum "$T/upload.zip" | cut -d' ' -f1 | tr a-f A-F)
   B=$(stat -c %s "$T/upload.zip")
   mkdir -p "$S" && mv -f "$T/upload.zip" "$S/sync.zip"
   STAMP="$(uname -n) $(date '+%Y-%m-%d %H:%M:%S')"
   printf '%s\r\n%s\r\n%s\r\n' "$STAMP" "Flavor $VER" "Zip $H $B" > "$S/last_push.txt"
   printf '%s\n' "$STAMP" > ~/.config/wowsync/last_seen_$VER
   ```

   Tell the user to let the cloud client finish uploading before they press
   **Sync & Play** on the PC. The PC sees the new stamp and downloads.

### Steam Deck troubleshooting

- **PC says "zip doesn't match" after a Deck upload:** the Deck's cloud
  client hasn't finished, or the client isn't running in Desktop Mode. Check
  the client on the Deck.
- **Addons missing in game on the Deck after a download:** confirm the
  download went into the prefix WoW actually launches from (the `find` in
  setup can turn up a stale second prefix).
- **Restoring settings:** same as Windows, from
  `$G/WTF_sync_backups/<newest>` with WoW closed, then upload.

## Requirements

The tool itself: Windows 10 or 11 (uses the built-in Windows PowerShell 5.1,
robocopy and Windows Forms; nothing to install). Not for macOS. A Steam Deck
or other Linux machine joins by hand through the Steam Deck section above
(`python3` and coreutils; nothing to install).
