#!/usr/bin/env bash
# WoW Sync for a Steam Deck or other Linux machine.
# Same GitHub repo format as WoWSync.ps1 on Windows:
#   <version>/AddOns/...   <version>/Account/...   <version>/last_push.txt
# Usage:
#   deck-sync.sh status
#   deck-sync.sh download [--force]   # before playing on this machine
#   deck-sync.sh upload [--force]     # after fully exiting WoW
# Config (bash syntax) at ~/.config/wowsync/config, or $WOWSYNC_CONFIG:
#   WOW="/path/to/World of Warcraft"   # folder that holds _forever_, _retail_ ...
#   VER="_forever_"
#   REPO="$HOME/WoWSyncData"           # local clone of the GitHub repo
#   EXCLUDE=('SpokenQuestsAudio*' 'SpokenReadablesAudio*' 'SpokenPlacesAudio*')
# EXCLUDE must match ExcludeAddOns in the Windows PC's config.json. Excluded
# addon folders are never uploaded, downloaded or deleted.
set -euo pipefail

die() { echo "ERROR: $*" >&2; exit 1; }

CFG="${WOWSYNC_CONFIG:-$HOME/.config/wowsync/config}"
[ -f "$CFG" ] || die "No config at $CFG"
WOW=""; VER=""; REPO=""; EXCLUDE=()
# shellcheck disable=SC1090
source "$CFG"
[ -n "$WOW" ] && [ -n "$VER" ] && [ -n "$REPO" ] || die "WOW, VER and REPO must all be set in $CFG"
G="$WOW/$VER"
R="$REPO/$VER"
[ -d "$G" ] || die "WoW version folder not found: $G"
[ -d "$REPO/.git" ] || die "No git clone at $REPO"
STATE_DIR="$(dirname "$CFG")"
LAST="$STATE_DIR/last_seen_$VER"

git_() { git -C "$REPO" "$@"; }
is_excluded() {
    local p
    for p in ${EXCLUDE[@]+"${EXCLUDE[@]}"}; do
        # shellcheck disable=SC2254
        case "$1" in $p) return 0 ;; esac
    done
    return 1
}
# Under Proton/Wine the game shows up as Wow.exe, WowClassic.exe and the like.
game_running() {
    pgrep -i '^wow[a-z]*\.exe$' >/dev/null 2>&1 || pgrep -if '\\wow[a-z]*\.exe' >/dev/null 2>&1
}
has_remote() { git_ rev-parse --verify --quiet refs/remotes/origin/main >/dev/null; }
remote_stamp() {
    if has_remote; then
        { git_ show "origin/main:$VER/last_push.txt" 2>/dev/null || true; } | head -n 1 | tr -d '\r'
    fi
}
last_seen() { if [ -f "$LAST" ]; then head -n 1 "$LAST" | tr -d '\r'; fi; }

prepare_repo() {
    git_ config core.autocrlf false
    git_ config core.fileMode false
    git_ config core.quotepath false
    echo "Checking GitHub..."
    git_ fetch --prune origin
}

checkout_remote() {
    if has_remote; then
        git_ checkout -q -f -B main origin/main
    else
        git_ symbolic-ref HEAD refs/heads/main
    fi
    git_ clean -fdxq
}

# Replace every non-excluded entry of $2 with the matching entry of $1.
mirror_addons() {
    local src="$1" dst="$2" e n
    mkdir -p "$dst"
    shopt -s nullglob dotglob
    for e in "$dst"/*; do
        n="${e##*/}"
        is_excluded "$n" && continue
        rm -rf -- "$e"
    done
    for e in "$src"/*; do
        n="${e##*/}"
        is_excluded "$n" && continue
        [ "$n" = ".git" ] && continue
        cp -a -- "$e" "$dst/"
    done
    shopt -u nullglob dotglob
}

mirror_dir() {
    local src="$1" dst="$2"
    rm -rf -- "$dst"
    mkdir -p "$(dirname "$dst")"
    cp -a -- "$src" "$dst"
}

cmd_status() {
    prepare_repo
    local st; st="$(remote_stamp)"
    echo "GitHub ($VER):         ${st:-nothing uploaded yet}"
    echo "Last sync on this machine: $(last_seen || true)"
    if game_running; then echo "WoW: running"; else echo "WoW: not running"; fi
}

cmd_download() {
    local force="${1:-}"
    game_running && die "WoW is running. Exit the game completely first."
    prepare_repo
    has_remote || die "Nothing has been uploaded yet. Upload from the main PC first."
    local st; st="$(remote_stamp)"
    [ -n "$st" ] || die "Nothing has been uploaded for $VER yet."
    if [ "$st" = "$(last_seen)" ] && [ "$force" != "--force" ]; then
        echo "Already up to date ($st)."
        return 0
    fi
    checkout_remote
    [ -d "$R/AddOns" ] && [ -d "$R/Account" ] || die "GitHub has no AddOns or Account folder for $VER. Nothing was changed."

    if [ -d "$G/WTF/Account" ]; then
        echo "Backing up this machine's settings..."
        mkdir -p "$G/WTF_sync_backups"
        cp -a "$G/WTF/Account" "$G/WTF_sync_backups/$(date +%Y%m%d-%H%M%S)"
        ls -1d "$G/WTF_sync_backups"/*/ | sort -r | tail -n +6 | xargs -r -d '\n' rm -rf --
    fi

    echo "Installing addons..."
    mirror_addons "$R/AddOns" "$G/Interface/AddOns"
    echo "Installing settings..."
    mirror_dir "$R/Account" "$G/WTF/Account"
    printf '%s\n' "$st" > "$LAST"
    echo "Download complete: $st"
}

cmd_upload() {
    local force="${1:-}"
    game_running && die "WoW is running. Exit the game completely first."
    [ -d "$G/Interface/AddOns" ] && [ -d "$G/WTF/Account" ] || die "No AddOns or WTF/Account folder yet. Log in to the game once first."
    prepare_repo
    local st; st="$(remote_stamp)"
    if [ -n "$st" ] && [ "$st" != "$(last_seen)" ] && [ "$force" != "--force" ]; then
        echo "GitHub has a newer upload ($st) than this machine last downloaded."
        echo "Uploading would replace it. Nothing was changed. Run 'upload --force' to replace it anyway."
        exit 3
    fi
    checkout_remote
    [ -f "$REPO/.gitattributes" ] || printf '* -text\n' > "$REPO/.gitattributes"

    echo "Copying addons and settings into the repo..."
    mirror_addons "$G/Interface/AddOns" "$R/AddOns"
    mirror_dir "$G/WTF/Account" "$R/Account"
    find "$R" -type f -name '*.bak' -delete
    find "$R/AddOns" -mindepth 1 -type d -name .git -prune -exec rm -rf {} +

    local big; big="$(find "$R" -type f -size +95M -printf '%P (%s bytes)\n')"
    [ -z "$big" ] || die "Nothing was uploaded. These files are over GitHub's 100 MB limit (add the addon to EXCLUDE):
$big"

    local stamp; stamp="$(uname -n) $(date '+%Y-%m-%d %H:%M:%S')"
    printf '%s\r\n%s\r\n' "$stamp" "Flavor $VER" > "$R/last_push.txt"
    git_ add -A -f
    git_ -c user.name="$(uname -n)" -c user.email="wowsync@$(uname -n).local" commit -q -m "$VER $stamp"
    echo "Uploading to GitHub..."
    git_ push -u origin main
    printf '%s\n' "$stamp" > "$LAST"
    echo "Upload complete: $stamp"
}

case "${1:-}" in
    status)   cmd_status ;;
    download) cmd_download "${2:-}" ;;
    upload)   cmd_upload "${2:-}" ;;
    *) echo "Usage: $0 status | download [--force] | upload [--force]"; exit 2 ;;
esac
