#!/bin/bash
# Tests of the screenshot helpers outside the game: shots.sh (get, install,
# remove, report), report.lua and - when python3 has Pillow - crop.py.
# Builds a stand-in game folder in a temporary directory.
# Run from anywhere:  bash scripts/shots/test_shots_tools.sh
set -u
cd "$(dirname "$0")/../.."
REPO="$(pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fails=0
total=0
check() {   # check <name> <command...>
    local name="$1"
    shift
    total=$((total + 1))
    if "$@" >/dev/null 2>&1; then
        echo "PASS: $name"
    else
        echo "FAIL: $name"
        fails=$((fails + 1))
    fi
}
has() { grep -qF -- "$2" "$1"; }

# A game folder with a space in its path, two accounts, old and new screenshots.
GAME="$TMP/world of warcraft/_forever_"
mkdir -p "$GAME/Interface/AddOns" "$GAME/Screenshots" \
    "$GAME/WTF/Account/OLD/SavedVariables" "$GAME/WTF/Account/NEW/SavedVariables"
cat > "$TMP/run.lua" <<'LUA'
LPShotsDB = {
    ["schema"] = 1,
    ["run"] = {
        ["lines"] = { "LPShots walk", "== 01 crafts ==", "  [1] cols h=18 | 1 | 7x Vest", "", "== checks ==",
            "Crafts: 1 OK, 1 WRONG, 0 NOT SEEN", "  WRONG | crafts | seven vests | 6", "", "done: 2 screenshots" },
        ["shots"] = {
            { ["index"] = 1, ["name"] = "crafts", ["result"] = "ok", ["clock"] = "113026_181500",
              ["crop"] = "100 50 200 100", ["screen"] = "800 600" },
            { ["index"] = 2, ["name"] = "shopping", ["result"] = "failed", ["clock"] = "113026_181502",
              ["crop"] = "100 50 200 100", ["screen"] = "800 600" },
            { ["index"] = 3, ["name"] = "crafts-more", ["result"] = "ok", ["clock"] = "113026_181504",
              ["crop"] = "", ["screen"] = "800 600" },
        },
    },
}
LUA
echo 'LPShotsDB = { ["old"] = true }' > "$GAME/WTF/Account/OLD/SavedVariables/LPShots.lua"
echo 'LazyProfDB = { ["old"] = true }' > "$GAME/WTF/Account/OLD/SavedVariables/LazyProf.lua"
touch -t 202601010000 "$GAME/WTF/Account/OLD/SavedVariables/LPShots.lua"
cp "$TMP/run.lua" "$GAME/WTF/Account/NEW/SavedVariables/LPShots.lua"
echo 'LazyProfDB = { ["new"] = true }' > "$GAME/WTF/Account/NEW/SavedVariables/LazyProf.lua"
echo 'OtherDB = {}' > "$GAME/WTF/Account/NEW/SavedVariables/Other.lua"
for n in 181500 181504 181510 181511; do
    echo img > "$GAME/Screenshots/WoWScrnShot_113026_$n.jpg"
done
echo old > "$GAME/Screenshots/WoWScrnShot_010126_000000.jpg"
touch -t 202601010000 "$GAME/Screenshots/WoWScrnShot_010126_000000.jpg"
echo txt > "$GAME/Screenshots/notes.txt"

export WOW_DIR="$GAME" EXCHANGE_DIR="$TMP/exchange"
run() { bash "$REPO/scripts/shots/shots.sh" "$@"; }

# get
run get > "$TMP/get.out" 2>&1
check "get succeeds" test $? -eq 0
OUT="$(ls -d "$TMP"/exchange/inbox/get-* 2>/dev/null | head -1)"
check "get makes a folder under exchange/inbox" test -d "$OUT"
check "the probe's report comes from the account written last" has "$OUT/LPShots.lua" "crafts-more"
check "LazyProf's saved file comes from the same account" has "$OUT/LazyProf.lua" '"new"'
check "other saved files are not copied" test ! -e "$OUT/Other.lua"
check "new screenshots are copied" test -f "$OUT/WoWScrnShot_113026_181500.jpg"
check "old screenshots are not" test ! -e "$OUT/WoWScrnShot_010126_000000.jpg"
check "other files of the Screenshots folder are not" test ! -e "$OUT/notes.txt"
check "the count is reported" has "$TMP/get.out" "screenshots: 4"

SHOTS_MAX=2 run get > "$TMP/get2.out" 2>&1
check "SHOTS_MAX caps the screenshots" has "$TMP/get2.out" "screenshots: 2"

rm "$GAME/WTF/Account/NEW/SavedVariables/LPShots.lua" "$GAME/WTF/Account/OLD/SavedVariables/LPShots.lua"
EXCHANGE_DIR="$TMP/exchange-noprobe" run get > "$TMP/get3.out" 2>&1
check "without the probe, get still copies" test $? -eq 0
check "without the probe, it says so" has "$TMP/get3.out" "no probe report"
check "without the probe, LazyProf's saved file is copied" test -f "$(ls -d "$TMP"/exchange-noprobe/inbox/get-*)/LazyProf.lua"

WOW_DIR="$TMP/nowhere" run get > "$TMP/get4.out" 2>&1
check "a missing game folder is an error" test $? -ne 0
check "the error names the folder" has "$TMP/get4.out" "game folder not found"

# install / remove
run install > "$TMP/install.out" 2>&1
check "install links the probe" test -L "$GAME/Interface/AddOns/LPShots"
check "the link leads to the probe's TOC" test -f "$GAME/Interface/AddOns/LPShots/LPShots.toc"
run install > "$TMP/install2.out" 2>&1
check "a second install changes nothing" has "$TMP/install2.out" "already linked"
run remove > /dev/null 2>&1
check "remove takes the link away" test ! -e "$GAME/Interface/AddOns/LPShots"
check "remove leaves the probe itself" test -f "$REPO/scripts/shots/LPShots/LPShots.toc"
mkdir "$GAME/Interface/AddOns/LPShots"
run install > "$TMP/install3.out" 2>&1
check "install refuses a real folder in its place" test $? -ne 0
run remove > /dev/null 2>&1
check "remove leaves a real folder alone" test -d "$GAME/Interface/AddOns/LPShots"

# report
lua5.1 "$REPO/scripts/shots/report.lua" "$OUT" > "$TMP/report.out" 2>&1
check "report.lua succeeds" test $? -eq 0
check "report.txt has the view's rows" has "$OUT/report.txt" "7x Vest"
check "the checks are printed" has "$TMP/report.out" "  WRONG | crafts | seven vests | 6"
check "and only they" test "$(grep -c 'done: 2\|7x Vest' "$TMP/report.out")" -eq 0
check "shots.tsv has a line per screenshot" test "$(wc -l < "$OUT/shots.tsv")" -eq 4
check "shots.tsv has the crop" has "$OUT/shots.tsv" "1	crafts	ok	113026_181500	100	50	200	100	800	600"
mkdir "$TMP/empty"
echo 'LPShotsDB = { }' > "$TMP/empty/LPShots.lua"
lua5.1 "$REPO/scripts/shots/report.lua" "$TMP/empty" > "$TMP/report2.out" 2>&1
check "a saved file without a run is an error" test $? -ne 0
check "it writes no sales" test ! -e "$TMP/empty/sales.txt"
check "a run without kept sales writes none" test ! -e "$OUT/sales.txt"

# The sales reports kept at a logout: with a run, and alone.
SALES='["sales"] = {
    ["Main"] = { ["at"] = "2026-12-25 19:00:00", ["lines"] = { "main line" } },
    ["Seller"] = { ["at"] = "2026-12-25 20:00:00", ["lines"] = { "diag sales", "sold 3" } },
    ["Damaged"] = true,
},'
mkdir "$TMP/both"
{ sed '$d' "$TMP/run.lua"; echo "$SALES }"; } > "$TMP/both/LPShots.lua"
lua5.1 "$REPO/scripts/shots/report.lua" "$TMP/both" > "$TMP/report4.out" 2>&1
check "a run and sales: succeeds" test $? -eq 0
check "a run and sales: the report" has "$TMP/both/report.txt" "7x Vest"
printf '%s\n' "== diag sales: Seller, saved 2026-12-25 20:00:00 ==" "diag sales" "sold 3" "" \
    "== diag sales: Main, saved 2026-12-25 19:00:00 ==" "main line" > "$TMP/sales.want"
check "sales.txt: per character, the newest first" cmp "$TMP/sales.want" "$TMP/both/sales.txt"
SALES_EX="$TMP/exchange-sales"
mkdir -p "$SALES_EX/inbox/get-20261225-200500"
echo "LPShotsDB = { $SALES }" > "$SALES_EX/inbox/get-20261225-200500/LPShots.lua"
EXCHANGE_DIR="$SALES_EX" run report > "$TMP/report5.out" 2>&1
check "sales alone: shots.sh report succeeds" test $? -eq 0
check "sales alone: it says so" has "$TMP/report5.out" "no walk"
check "sales alone: sales.txt" cmp "$TMP/sales.want" "$SALES_EX/inbox/get-20261225-200500/sales.txt"
check "sales alone: nothing to crop" has "$TMP/report5.out" "no screenshots listed: nothing to crop"
check "sales alone: no crops" test ! -e "$SALES_EX/inbox/get-20261225-200500/cropped"
rm "$SALES_EX/inbox/get-20261225-200500/sales.txt"
EXCHANGE_DIR="$SALES_EX" TOPIC="alt sales" run file > "$TMP/file5.out" 2>&1
check "sales alone: file succeeds" test $? -eq 0
check "sales alone: filed with sales.txt" test -f "$SALES_EX/ui/2026-12-25-alt-sales/sales.txt"
echo 'os.execute("touch '"$TMP"'/pwned")' > "$TMP/empty/LPShots.lua"
lua5.1 "$REPO/scripts/shots/report.lua" "$TMP/empty" > /dev/null 2>&1
check "the saved file cannot run commands" test ! -e "$TMP/pwned"

# The log of the mailbox, the newest visit first, its verdict printed.
mkdir "$TMP/mail"
cat > "$TMP/mail/LPShots.lua" <<'LUA'
LPShotsDB = { ["mail"] = {
    { ["who"] = "Seller", ["at"] = "2026-12-29 21:00:00", ["lines"] = { "0.10 first" }, ["verdict"] = { "OK: 4 of 4" } },
    { ["who"] = "Seller", ["at"] = "2026-12-29 22:00:00", ["lines"] = { "0.10 second" }, ["verdict"] = { "WRONG: 3 of 4" } },
    "damaged",
} }
LUA
lua5.1 "$REPO/scripts/shots/report.lua" "$TMP/mail" > "$TMP/report6.out" 2>&1
check "the mailbox alone: succeeds" test $? -eq 0
check "the verdict is printed" has "$TMP/report6.out" "  Seller, 2026-12-29 22:00:00 | WRONG: 3 of 4"
check "the newest visit first" test "$(grep -n '0.10' "$TMP/mail/mail.txt" | head -1 | grep -c second)" -eq 1

# crop (needs Pillow)
if python3 -c "import PIL" 2>/dev/null; then
    python3 - "$OUT" <<'PY'
import os, sys, time
from PIL import Image
out = sys.argv[1]
# 1600x1200 images for an 800x600 screen (twice the size): red inside the
# first shot's rectangle (100,50 200x100 on screen), blue elsewhere.
for i, n in enumerate(("181500", "181504", "181510", "181511")):
    image = Image.new("RGB", (1600, 1200), (0, 0, 255))
    image.paste((255, 0, 0), (200, 100, 600, 300))
    path = os.path.join(out, "WoWScrnShot_113026_%s.jpg" % n)
    image.save(path, quality=95)
    os.utime(path, (time.time() - 100 + i, time.time() - 100 + i))
PY
    python3 "$REPO/scripts/shots/crop.py" "$OUT" > "$TMP/crop.out" 2>&1
    check "crop.py succeeds" test $? -eq 0
    check "the first screenshot is paired by its clock" has "$TMP/crop.out" "01-crafts: WoWScrnShot_113026_181500.jpg"
    check "a failed screenshot has no image" has "$TMP/crop.out" "02-shopping: no image (failed)"
    check "the third is paired by its clock, not by order" has "$TMP/crop.out" "03-crafts-more: WoWScrnShot_113026_181504.jpg"
    python3 - "$OUT" > "$TMP/crop.check" 2>&1 <<'PY'
import sys
from PIL import Image
out = sys.argv[1]
a = Image.open(out + "/cropped/01-crafts.png")
# (100-16)*2 .. (300+16)*2 by (50-16)*2 .. (150+16)*2
assert a.size == (464, 264), a.size
r, g, b = a.getpixel((232, 132))
assert r > 200 and b < 60, (r, g, b)          # the middle is the frame
r, g, b = a.getpixel((4, 4))
assert b > 200 and r < 60, (r, g, b)          # the margin is not
c = Image.open(out + "/cropped/03-crafts-more.png")
assert c.size == (1600, 1200), c.size          # no rectangle: the whole image
print("ok")
PY
    check "the crop is the scaled rectangle with its margin" has "$TMP/crop.check" "ok"
    # Names without a clock: paired by order (the last images, oldest first).
    for n in 181500 181504 181510 181511; do
        mv "$OUT/WoWScrnShot_113026_$n.jpg" "$OUT/shot-$n.jpg"
    done
    python3 "$REPO/scripts/shots/crop.py" "$OUT" > "$TMP/crop2.out" 2>&1
    check "without clocks in the names, pairing goes by order" has "$TMP/crop2.out" "03-crafts-more: shot-181511.jpg"
    DIR="$OUT" run report > "$TMP/report3.out" 2>&1
    check "shots.sh report runs both steps" has "$TMP/report3.out" "crop: 2 of 3"
else
    echo "SKIP: crop.py (python3 has no Pillow)"
fi

# file: report if needed, then move under exchange/ui/<date>-<topic>
FILE_EX="$TMP/exchange-file"
mkdir -p "$FILE_EX/inbox/get-20261130-181945"
cp "$TMP/run.lua" "$FILE_EX/inbox/get-20261130-181945/LPShots.lua"
EXCHANGE_DIR="$FILE_EX" run file > "$TMP/file0.out" 2>&1
check "file without a topic is an error" test $? -ne 0
EXCHANGE_DIR="$FILE_EX" TOPIC="Crafts tab LW 282" run file > "$TMP/file.out" 2>&1
check "file succeeds" test $? -eq 0
check "the folder is filed by its day and topic" test -d "$FILE_EX/ui/2026-11-30-crafts-tab-lw-282"
check "the report was written on the way" test -f "$FILE_EX/ui/2026-11-30-crafts-tab-lw-282/report.txt"
check "the inbox is empty afterwards" test ! -e "$FILE_EX/inbox/get-20261130-181945"
mkdir -p "$FILE_EX/inbox/get-20261130-190000"
EXCHANGE_DIR="$FILE_EX" TOPIC="crafts-tab-lw-282" run file > "$TMP/file2.out" 2>&1
check "a second folder of the same day and topic gets a number" test -d "$FILE_EX/ui/2026-11-30-crafts-tab-lw-282-2"

echo
echo "$((total - fails))/$total checks passed"
[ "$fails" -eq 0 ]
