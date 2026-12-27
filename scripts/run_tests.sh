#!/bin/bash
# Runs the headless suites (scripts/test_*.lua) with lua5.1 and the test of the
# screenshot helpers side by side, then parse-checks every Lua file under Core,
# Modules, Professions and scripts/shots with luac5.1.
#
#   run_tests.sh                  everything (before every commit)
#   run_tests.sh history shots    only suites with one of these words in their
#                                 name (while working); every file is still parsed
#
#   JOBS=4      how many at once (default: one per core, at most 8)
#   VERBOSE=1   the whole output of every suite, not only of those that failed
#
# Long suites are cut into parts (PARTS below): a part runs every n-th section
# (TEST_PART, see scripts/lib/check.lua).
# Run from anywhere; the script switches to the repo root.
cd "$(dirname "$0")/.." || exit 1

PARTS="test_shots:4 test_profit_slices:2"   # suites that take longest, first

JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)}"
[ "$JOBS" -le 8 ] 2>/dev/null || JOBS=8
OUT="$(mktemp -d "${TMPDIR:-/tmp}/lazyprof-tests.XXXXXX")" || exit 1
trap 'rm -rf "$OUT"' EXIT

wanted() {   # wanted <suite name>: does it have one of the words asked for?
    [ "${#WORDS[@]}" -eq 0 ] && return 0
    local word
    for word in "${WORDS[@]}"; do
        case "$1" in *"$word"*) return 0 ;; esac
    done
    return 1
}
WORDS=("$@")

# The jobs: "<file> <part>", the longest first.
suites=0
for entry in $PARTS; do
    name="${entry%%:*}"
    wanted "$name" || continue
    suites=$((suites + 1))
    n="${entry##*:}"
    for i in $(seq 1 "$n"); do echo "scripts/$name.lua $i/$n"; done
done > "$OUT/jobs"
for file in $(ls -S scripts/test_*.lua) scripts/shots/test_shots_tools.sh; do
    name="$(basename "$file")"
    name="${name%.*}"
    case " $PARTS" in *" $name:"*) continue ;; esac
    wanted "$name" || continue
    suites=$((suites + 1))
    echo "$file -"
done >> "$OUT/jobs"
if [ "$suites" -eq 0 ]; then
    echo "no suite has one of these words in its name: ${WORDS[*]}"
    exit 1
fi

run_one() {   # run_one <file> <part> <out folder>
    local log="$3/$(basename "$1").${2%%/*}.log" status
    [ "$2" = "-" ] || export TEST_PART="$2"
    case "$1" in
        *.sh) bash "$1" ;;
        *) lua5.1 "$1" ;;
    esac > "$log" 2>&1
    status=$?
    if [ "$status" -eq 0 ]; then echo ok >> "$3/passed"; else echo "$1 $2 $log" >> "$3/failed"; fi
}
export -f run_one
xargs -P "$JOBS" -L 1 bash -c 'run_one "$0" "$1" "'"$OUT"'"' < "$OUT/jobs"

if [ -n "$VERBOSE" ]; then cat "$OUT"/*.log; fi
bad=0
if [ -f "$OUT/failed" ]; then
    while read -r file part log; do
        bad=$((bad + 1))
        echo "== FAILED: $file$([ "$part" = "-" ] || echo " (part $part)")"
        grep -E '^FAIL|checks passed' "$log" || tail -20 "$log"
    done < "$OUT/failed"
fi
jobs="$(wc -l < "$OUT/jobs")"
ran="$(cat "$OUT"/passed "$OUT"/failed 2>/dev/null | wc -l)"
if [ "$ran" -ne "$jobs" ]; then
    echo "only $((ran)) of $((jobs)) test runs came to an end"
    bad=$((bad + 1))
fi

files=0
while IFS= read -r f; do
    luac5.1 -p "$f" || bad=$((bad + 1))
    files=$((files + 1))
done < <(find Core Modules Professions scripts/shots -name '*.lua' | sort)

if [ "$bad" -gt 0 ]; then
    echo "NOT OK: $bad failed"
    exit 1
fi
checks="$(cat "$OUT"/*.log | sed -n 's|^\([0-9]*\)/[0-9]* checks passed$|\1|p' | awk '{ n += $1 } END { print n + 0 }')"
echo "OK: $suites suites passed ($checks checks), $files files parse-checked"
