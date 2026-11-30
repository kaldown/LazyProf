# Screenshots of the window, as the player sees it

Development helpers. Nothing here is part of the addon package (`.pkgmeta` leaves out
`scripts` and `Makefile`), and `exchange/` is not tracked.

## What there is

| Piece | What it does |
|---|---|
| `LPShots/` | A second, small addon for WoW Forever (interface 16001). It shows a panel with two numbered buttons. **1** walks the LazyProf window - the Crafts and Shopping tabs, the first runs opened one at a time, a tooltip, recipe details, the end of a list that scrolls, both tabs with More options - and takes one screenshot per view with the game's own screenshot call. **2** reloads the interface, which is when the game writes the report to disk. |
| `shots.sh` | `get`: copies the probe's report (`LPShots.lua`), LazyProf's saved file (`LazyProf.lua`) and the screenshots of the last hour into `exchange/inbox/get-<date>-<time>/`. `install` / `remove`: the link in the game's AddOns folder. `report`: the two scripts below on the newest copy. |
| `report.lua` | `LPShots.lua` to `report.txt` (title, status, receipt, every row as drawn, cut texts marked `TRUNC`, tooltip lines, frame rectangles in pixels) and `shots.tsv`. |
| `crop.py` | Cuts each screenshot to the LazyProf frames (`cropped/NN-scene.png`). Needs Pillow. |

## Use

Once: `make shots-install`, then enable **LPShots** in the game's addon list.

Each time:

1. In game, open a profession (or nothing: the probe then opens planning on a trained profession
   and closes it again). Press **1** on the LPShots panel. The panel hides, the window changes tab
   and opens runs by itself for about twenty seconds, and the game says "Screen Captured" for
   each view. Leave the mouse off the window meanwhile.
2. Press **2** (reload).
3. On the computer: `make get`.

Screenshots taken by hand with the game's own key in the last hour come along too, so `make get`
alone is enough to hand over a single view.

`make shots-report` then writes `report.txt`, `shots.tsv` and `cropped/` into the newest
`exchange/inbox/get-*` folder (`DIR=<folder>` for another one).

## What the probe touches

Only the window's tab, More options, the click of a Crafts run, the "Recipe details" button, a
row's hover, the list's scroll offset, and planning when it opened planning itself. It never
presses Use, Reset, a craft / buy choice or Buy, and never changes the target, the strategy,
selling, the search or a size. At its end, or when combat stops it, the tab, the opened runs,
More options and the scroll offset are as they were. It does not start in combat.

## Settings

Environment variables of `shots.sh`: `WOW_DIR` (the game folder, default
`/Volumes/kaldown/battlenet/world of warcraft/_forever_`), `EXCHANGE_DIR`, `SHOTS_MINUTES` (60),
`SHOTS_MAX` (40), `DIR` (for `report`).

## Tests

`scripts/test_shots.lua` runs the walk against the real window on the fake UI;
`scripts/shots/test_shots_tools.sh` runs the scripts against a stand-in game folder. Both are part
of `scripts/run_tests.sh`.
