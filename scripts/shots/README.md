# Screenshots of the window, as the player sees it

Development helpers. Nothing here is part of the addon package (`.pkgmeta` leaves out
`scripts` and `Makefile`), and `exchange/` is not tracked.

## What there is

| Piece | What it does |
|---|---|
| `LPShots/` | A second, small addon for WoW Forever (interface 16001). It shows a panel with two numbered buttons and a line that says which one is next. **1** walks the LazyProf window - the Crafts and Shopping tabs, the first runs opened one at a time, a tooltip, recipe details, the end of a list that scrolls, both tabs with More options - and takes one screenshot per view with the game's own screenshot call. **2** reloads the interface, which is when the game writes the report to disk. |
| `shots.sh` | `get`: copies the probe's report (`LPShots.lua`), LazyProf's saved file (`LazyProf.lua`) and the screenshots of the last hour into `exchange/inbox/get-<date>-<time>/`. `install` / `remove`: the link in the game's AddOns folder. `report`: the two scripts below on the newest copy. `file`: report, then move the folder to `exchange/ui/<date>-<topic>/`. |
| `report.lua` | `LPShots.lua` to `report.txt` (title, status, the cost box by box and its footnotes, every row as drawn, cut texts marked `TRUNC`, tooltip lines, frame rectangles in pixels) and `shots.tsv`. |
| `crop.py` | Cuts each screenshot to the LazyProf frames (`cropped/NN-scene.png`). Needs Pillow. |

## Use

Once:

1. `make shots-install`, then enable **LPShots** in the game's addon list.
2. In LazyProf's options, under Debug: tick **Enable debug messages**, then **Screenshot panel
   (LPShots test tool)**. The second switch is there only while the first is on and LPShots is
   installed; it is kept in LPShots' own saved file.

The panel shows only while both switches are on and the LazyProf window is open beside a
profession window. It goes when the LazyProf window goes.

Each time:

1. In game, open a profession. The panel appears beside the LazyProf window and says
   "Step 1 of 2: press 1", with button 1 marked green. Press **1**. The panel hides, the window
   changes tab and opens runs by itself for about half a minute, and the game says "Screen
   Captured" for each view. Leave the mouse off the window meanwhile.
2. When it is done a sound plays, the panel is back and says "Step 2 of 2: press 2 now", with
   button 2 marked green. Press **2** (reload). After the reload a green line on the screen and
   in the chat says the report is saved.
3. On the computer: `make get`.

Screenshots taken by hand with the game's own key in the last hour come along too, so `make get`
alone is enough to hand over a single view.

`make shots-report` then writes `report.txt`, `shots.tsv` and `cropped/` into the newest
`exchange/inbox/get-*` folder (`DIR=<folder>` for another one).

`make shots-file TOPIC=crafts-tab-lw-282` does the report (if it is not there yet) and moves the
folder to `exchange/ui/<date>-<topic>/`, where looked-at screenshots are kept.

## Adding a view or more detail

The walk is a list of scenes in `LPShots/Walk.lua` (`SCENES`). A scene has a `name`, a `setup`
that brings the window into the view and returns whether there is something to shoot, and
optionally a `late` step that runs once the view has settled (used for scrolling to a list's end).
Start a scene from `Base(self, tab, moreOptions)`, which closes what the scene before it opened.
What a view is reported as is written by `Describe` (frames, title, status, cost, rows,
tooltip) and `RowLine` (one row); add lines there when a report should say more. The panel's own
texts and its switch are in `LPShots/Panel.lua`.

Keep to the rule below: a new scene may read anything, but may only press what changes nothing
the player keeps. `scripts/test_shots.lua` runs the whole walk against the real window, so add
the scene's name to the expected list there and a check for what it reports. The probe is linked
into the game from this repository, so after a change a `/reload` is enough.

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
