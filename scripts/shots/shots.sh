#!/bin/bash
# Development helper for looking at the addon as the player sees it. Not part
# of the addon package. Runs on macOS's bash 3.2 and on Linux.
#
#   shots.sh get       copy the newest saved files and screenshots from the
#                      game into exchange/inbox/get-<date>-<time>/
#   shots.sh install   link the LPShots probe into the game's AddOns folder
#   shots.sh remove    remove that link
#   shots.sh report    turn the newest exchange/inbox/get-* (or DIR=...) into
#                      report.txt, shots.tsv and cropped/ (needs lua5.1; the
#                      crops need python3 with Pillow)
#
# Settings (environment):
#   WOW_DIR        the game folder (default below)
#   EXCHANGE_DIR   where the copies go (default: exchange/ in this repository)
#   SHOTS_MINUTES  how old a screenshot may be, in minutes (default 60)
#   SHOTS_MAX      how many screenshots at most, newest first (default 40)
#   DIR            report: the folder to work on
set -e

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
WOW_DIR="${WOW_DIR:-/Volumes/kaldown/battlenet/world of warcraft/_forever_}"
EXCHANGE_DIR="${EXCHANGE_DIR:-$REPO/exchange}"
SHOTS_MINUTES="${SHOTS_MINUTES:-60}"
SHOTS_MAX="${SHOTS_MAX:-40}"
PROBE="$REPO/scripts/shots/LPShots"
LINK="$WOW_DIR/Interface/AddOns/LPShots"

die() {
    echo "shots: $*" >&2
    exit 1
}

need_game() {
    [ -d "$WOW_DIR" ] || die "game folder not found: $WOW_DIR (set WOW_DIR)"
}

# The newest file of that name under any account's SavedVariables.
newest_saved() {
    local best="" f
    for f in "$WOW_DIR"/WTF/Account/*/SavedVariables/"$1"; do
        [ -f "$f" ] || continue
        if [ -z "$best" ] || [ "$f" -nt "$best" ]; then best="$f"; fi
    done
    echo "$best"
}

cmd_get() {
    need_game
    local probe_file saved_dir out count name file
    probe_file="$(newest_saved LPShots.lua)"
    if [ -z "$probe_file" ]; then
        probe_file="$(newest_saved LazyProf.lua)"
    fi
    out="$EXCHANGE_DIR/inbox/get-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$out"

    if [ -n "$probe_file" ]; then
        saved_dir="$(dirname "$probe_file")"
        for name in LPShots.lua LazyProf.lua; do
            if [ -f "$saved_dir/$name" ]; then
                cp -p "$saved_dir/$name" "$out/"
                echo "saved file: $name"
            fi
        done
    else
        echo "no saved file of LPShots or LazyProf found under $WOW_DIR/WTF/Account"
    fi
    if [ -f "$out/LPShots.lua" ]; then
        if [ -z "$(find "$out/LPShots.lua" -mmin "-$SHOTS_MINUTES")" ]; then
            echo "note: the probe's report is older than $SHOTS_MINUTES minutes (press 2 in game after a walk to save a new one)"
        fi
    else
        echo "note: no probe report (LPShots.lua); only screenshots and LazyProf's saved file are copied"
    fi

    count=0
    if [ -d "$WOW_DIR/Screenshots" ]; then
        # Newest first; stop at the first one that is too old.
        while IFS= read -r name; do
            case "$name" in
                *.jpg|*.jpeg|*.png|*.tga|*.JPG|*.JPEG|*.PNG|*.TGA) ;;
                *) continue ;;
            esac
            file="$WOW_DIR/Screenshots/$name"
            [ -f "$file" ] || continue
            [ -n "$(find "$file" -mmin "-$SHOTS_MINUTES")" ] || break
            cp -p "$file" "$out/"
            count=$((count + 1))
            [ "$count" -lt "$SHOTS_MAX" ] || break
        done <<LIST
$(ls -t "$WOW_DIR/Screenshots")
LIST
    else
        echo "note: no Screenshots folder in $WOW_DIR"
    fi
    echo "screenshots: $count (of the last $SHOTS_MINUTES minutes)"
    echo "copied to: $out"
}

cmd_install() {
    need_game
    [ -d "$WOW_DIR/Interface/AddOns" ] || die "no Interface/AddOns in $WOW_DIR"
    if [ -L "$LINK" ]; then
        echo "already linked: $LINK"
        return
    fi
    [ ! -e "$LINK" ] || die "$LINK exists and is not a link; remove it by hand"
    ln -s "$PROBE" "$LINK"
    echo "linked: $LINK -> $PROBE"
    echo "Enable LPShots in the game's addon list (it needs LazyProf), then log in."
}

cmd_remove() {
    if [ -L "$LINK" ]; then
        rm "$LINK"
        echo "removed: $LINK"
    else
        echo "nothing to remove: $LINK is not a link"
    fi
}

cmd_report() {
    local dir="${DIR:-}" d
    if [ -z "$dir" ]; then
        for d in "$EXCHANGE_DIR"/inbox/get-*; do
            [ -d "$d" ] && dir="$d"
        done
    fi
    [ -n "$dir" ] && [ -d "$dir" ] || die "no exchange/inbox/get-* folder (run 'make get' first, or set DIR)"
    echo "folder: $dir"
    if [ -f "$dir/LPShots.lua" ]; then
        lua5.1 "$REPO/scripts/shots/report.lua" "$dir"
        if python3 -c "import PIL" 2>/dev/null; then
            python3 "$REPO/scripts/shots/crop.py" "$dir"
        else
            echo "no crops: python3 with Pillow is needed (pip install pillow)"
        fi
    else
        echo "no LPShots.lua in it: nothing to report (the screenshots are there as they are)"
    fi
}

case "${1:-}" in
    get) cmd_get ;;
    install) cmd_install ;;
    remove) cmd_remove ;;
    report) cmd_report ;;
    *) die "usage: shots.sh get|install|remove|report" ;;
esac
