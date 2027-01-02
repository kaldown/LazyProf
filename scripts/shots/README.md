# Screenshots of the window, as the player sees it

Development helpers. Nothing here is part of the addon package (`.pkgmeta` leaves out
`scripts` and `Makefile`), and `exchange/` is not tracked.

## What there is

| Piece | What it does |
|---|---|
| `LPShots/` | A second, small addon for WoW Forever (interface 16001). It shows a panel with two numbered buttons and a line that says which one is next. **1** walks the LazyProf window through the views asked for (see "The checks" below), takes one screenshot per view with the game's own screenshot call and checks each view. **2** reloads the interface, which is when the game writes the report to disk. |
| `shots.sh` | `get`: copies the probe's report (`LPShots.lua`), LazyProf's saved file (`LazyProf.lua`) and the screenshots of the last hour into `exchange/inbox/get-<date>-<time>/`. `install` / `remove`: the link in the game's AddOns folder. `report`: the two scripts below on the newest copy. `file`: report, then move the folder to `exchange/ui/<date>-<topic>/`. |
| `LPShots/Mail.lua` | The mailbox log: no button, no command. While a mailbox is open it writes down who takes what, what the game answers, how the inbox changes and what LazyProf records, and ends with a verdict (see "The mailbox" below). |
| `LPShots/Plans.lua` | The plan data: what the leveling planner plans from, for every profession (see "The plan data" below). Only with the extra `plans`. |
| `report.lua` | `LPShots.lua` to `report.txt` (what every view showed, see "The report" below) and `shots.tsv`; the sales reports of the characters that logged out to `sales.txt`; the visits to the mailbox to `mail.txt`. Prints what the checks found. |
| `crop.py` | Cuts each screenshot to the LazyProf frames (`cropped/NN-scene.png`). Needs Pillow. |

## Use

Once:

1. `make shots-install`.
2. `/reload` and enable **LPShots** in its addon list. Nothing else has to be switched on.

After every login a green line in the chat says "LPShots is on". No line: the addon is not
loaded (not enabled, or no `/reload` since the install).

The panel shows while the LazyProf window is shown, at its bottom right, and goes with it: beside
a profession window, or after a pick in the list of LazyProf's minimap button (not with that list
itself), and not in combat. To be rid of it without disabling the addon, untick
**Screenshot panel (LPShots test tool)** in LazyProf's options under Debug.

Each time:

1. In game, open a profession (or pick one from the minimap button). The panel appears beside the LazyProf window and says
   "Step 1 of 2: press 1", with button 1 marked green. Press **1**. The panel hides, the window
   changes by itself, also to its smallest size, about two seconds a view, and the game says "Screen Captured" for each. Leave the mouse off the window meanwhile.
2. When it is done a sound plays, the panel is back and says "Step 2 of 2: press 2 now", with
   button 2 marked green. Press **2** (reload). After the reload a green line on the screen and
   in the chat says the report is saved.
3. On the computer: `make get`.

Screenshots taken by hand with the game's own key in the last hour come along too, so `make get`
alone is enough to hand over a single view.

`make shots-report` then prints what the checks found and writes `report.txt`, `shots.tsv` and `cropped/` into the newest
`exchange/inbox/get-*` folder (`DIR=<folder>` for another one).

`make shots-file TOPIC=crafts-tab-lw-282` does the report (if it is not there yet) and moves the
folder to `exchange/ui/<date>-<topic>/`, where looked-at screenshots are kept.

## The checks

`LPShots/Checks.lua` lists what is built and not seen in the game yet, a feature at a time: its
views, those to make once more at the window's smallest size, what must be true in each view, and
what is left for the eye. The walk makes those views and no others. **A feature is not finished
until it stands there**: `scripts/test_probe_checks.lua` fails while a point under `[Unreleased]`
in `CHANGELOG.md` is named by no feature. It is taken out once its views were looked at; the same
suite fails when it is left there a release too long. The head of the file says how an entry is
written.

In the report each view ends with a line per check,
`check: <OK|WRONG|NOT SEEN> | <what must be true> | <why not>`, and the last part, `== checks ==`,
has the counts per feature, every check that is not OK with its view, and a line `LOOK | ...` for
each thing only the pictures can show. `NOT SEEN` says why it could not be told (the view was
skipped, the walk was stopped). That no text is cut short and that every item has its name
is checked in every view of a feature (a view waits up to 10 seconds for names on their way).

A view at the smallest size is called `<scene>-small`. The player's own size is put back at the
end and never saved.

The report's head says what was asked for:
`runs: as-found, history (2 of 43 scenes); smallest window: history (1); extras: sales`. An entry's
`extras` adds `sales`, `profit`, `disenchant`, `times` or `plans` (below) to the report.

## The views

In this order; a view that is asked for and has nothing to show is skipped, and the report says so
(`crafts-open-3: skipped`, with the reason where there is one).

| Scene | What it shows |
|---|---|
| `as-found` | The window as the player left it. |
| `crafts` | The Crafts tab, nothing opened, More options off. |
| `crafts-open-1` to `-3` | The first three steps, each opened on its own. |
| `crafts-hover` | The tooltip of the first step. |
| `recipe-details` | Step 1 opened and its "Recipe details" pressed: the panel beside the window. |
| `other-recipes` | The first step that has other recipes opened and its "Other recipes (N)" pressed: the panel beside the window. Skipped when no step has any, or when the LazyProf build has no such panel. |
| `crafts-bottom` | The end of the Crafts tab (only when the list scrolls). |
| `shopping` | The Shopping tab with the leveling list. Skipped, with the other `shopping` views, at the profession's cap: the tab is the shopping order there. |
| `shopping-hover` | The tooltip of the first Shopping row that has one. |
| `shopping-bottom` | The end of the Shopping tab (only when the list scrolls). |
| `crafts-more`, `shopping-more` | Both tabs with More options. |
| `profit` | The Profit tab as found (only where it is shown: a profession the character has): the list, and the chosen recipe under it. The Crafts scenes above are skipped at the profession's cap, where there is no Crafts tab. Where the Profit tab does not exist (another client, a profession the character does not have) the `profit*` scenes leave no line in the report. |
| `profit-2` | The second recipe of the list chosen (the first when the second already was). When none leaves the player's Min profit, this and every other scene that needs a recipe is drawn at no Min profit; the amount is put back. |
| `profit-folds` | The fold "without a price" open (skipped when no recipe is in it). |
| `profit-cost` | A click on the column title "Cost": the list sorted by it (the sort is put back). |
| `profit-auction` | "Sell to" set to auction (put back afterwards; the list is judged again each way). For a player who already sells at auction the scene sets vendor and is named `profit-vendor`. |
| `profit-search` | The first word of the chosen recipe's name typed into the search box; the report says how many recipes it finds and whether the box kept the keyboard (`search: "wild" finds 4 recipes, keyboard kept: yes`). The search text is put back. |
| `profit-50` | 50 crafts of the chosen recipe: the number of the session alone, no button pressed. |
| `profit-switch` | The Buy / Make switch of a reagent, its other part clicked once the view has settled: the first recipe that has one and is not in the shopping order (the chosen one, then the list from the top, at most 15). The report says what was clicked and whether the switch or the panel moved by it, in screen pixels (`switch: <reagent> Buy -> Make`, `switch moved: no` or `<n> px sideways, <m> px down`, `panel top moved: no` or `<n> px`; a minus is left or up; `not measured` when the client gives no places; `(NOT switched)` after a click that changed nothing): neither should. The choice is the session's alone and is put back. Skipped when no recipe has a switch. |
| `profit-dear` | The first such recipe that also has another reagent of 1g or more: how much room the wide figures leave the name. The report says `switch below the name: yes` or `no`. Skipped when there is none. |
| `profit-min-10s`, `profit-min-1g-2s-3c`, `profit-min-widest` | The walk types these amounts into the Min profit boxes, key by key. The report says whether what is saved is what was typed (`typed: ... ok` or `WRONG`), how long the slowest key took (`keys:`), whether the box kept the keyboard, whether the tab's own redraw came once the typing rested (`redrawn by the tab's timer: yes` or `NO (still waiting)`), the panel's max prices before and after (`: same` when they did not change), and whether a craft at the max prices leaves the amount. The player's own amount is put back. |
| `profit-reached` | Min profit typed down to 0, so that every recipe that earns is listed; the same report lines. Skipped when nothing earns at all. The player's own amount is put back. |
| `profit-unlearned` | The button "Unlearned" turned on (put back after) and, once all is judged, the first grey recipe of the list chosen, at no Min profit when none is listed. Skipped when there is no recipe not learned. |
| `profit-hidden` | "Show hidden" pressed and the first hidden recipe chosen. When the player has hidden none, the walk hides the chosen one for this view. What was hidden, and whether it was shown, is put back. |
| `profit-disenchant` | "Sell to" set to Disenchant (put back after), and the first listed recipe that says what it disenchants into chosen, at no Min profit when none is listed. The report has the block under the sums (`chosen outcomes titles:` and a row per material: name, chance, how many, price). Skipped when no listed recipe has the block. |
| `profit-disenchant-out` | "Sell to" Disenchant, and the first recipe left out as having nothing to disenchant (by name) typed into the search box and chosen (`left out: <name>`). Skipped when nothing is left out. |
| `profit-price-box` | The box of a price of the player's own, over the first reagent that offers it. The walk types nothing, and Enter in this box saves nothing: it only closes it. The box holds the keyboard until the next view (a redraw meanwhile closes it). |
| `profit-bottom` | The end of the Profit list (only when it scrolls). |
| `history-tooltip` | The game's tooltip of an item the player crafted, beside the window: of those with crafted units left the one crafted last. The report has `item: <id> <name>`, `costs: <n> crafted left, low <copper>, high <copper>, about <yes or no>, lacks <item id, yes or no>, last <date and time>` (`not known` where it is not), `block: <yes or no>` (does the tooltip have the part LazyProf adds?), and the tooltip's lines under `tooltip:`. Skipped when no crafted item with a recorded cost is left, or in a build without the history. |
| `order` | The Shopping tab with the shopping order (at the cap that tab is the order anyway; the `shopping*` scenes above show the leveling list below the cap). No line in the report while the order is empty. |
| `order-disenchant` | An order the walk fills with one craft of a recipe, added while "Sell to" is Disenchant. Skipped as `order-50` is, and when no recipe can be added that way. |
| `order-50` | An order the walk fills itself with the button "Add 50 to Shopping", for the chosen recipe (the next one that can be added when it cannot). The player's own order is set aside and put back. Skipped while a merchant is open. |
| `order-two`, `order-two-bottom` | The same with 50 crafts of one recipe and 20 of another, at no Min profit; skipped when fewer than two recipes earn. The end of the list when it scrolls. |
| `order-made` | An order of two of its own after some crafts: 12 of 50 counted for the first recipe, the second finished ("All 1 made"). Skipped as `order-two` is. |
| `order-unlearned` | An order the walk fills with 50 crafts of a recipe not learned (the button "Unlearned" turned on for it). Skipped when none can be added, or while a merchant is open. |
| `order-switch` | The order of two again, and one click on the last recipe's first Buy / Make switch, on the part not in use. The report says what the total listed before and after (`total before:`, `total after:`, with `(WRONG: the same)` when nothing changed) and whether the switch moved. Skipped when no material has a switch. |

With the extra `times` the walk then judges the Profit tab three times with the button "Unlearned" off and
three times on (the game stands still for about a second) and writes the times under
`== judging times ==`; the button is put back. When the player sells another way, the same is done
once more with "Sell to" Disenchant (`sell to disenchant, ...`, as long again), and the way of selling
is put back.

With the extra `profit` the text of `/lp diag profit`, at the player's own settings, goes into the
report under `== diag profit ==`: there is nothing to type or to paste.

With the extra `disenchant` the text of `/lp diag profit disenchant` follows under
`== diag profit disenchant ==`.

With the extra `sales` the text of `/lp diag sales` follows under `== diag sales ==`.

## The plan data

With the extra `plans` the walk goes on after its last view for up to about a minute: the screen
says to wait for the sound. Every profession is planned from skill 1 to its cap, the recipes this
character knows as known, and `LPShotsDB.run.plans` keeps all such a plan depends on: the prices
with their source and age, the last auction scan, what the crafts sell for, the owned stock, how each recipe can be had and
for what fee, the settings, each candidate route's cost and the planner's milliseconds: three times for a
plan searched anew without a plan in hand, and once for a skill-up at each of a few skills (2, 75,
150, 225), when it carries the searched route on and has the plan in hand to compare.
The head of `LPShots/Plans.lua` names the fields; the report has a line per profession under
`== plan data ==`, ending `planned anew in <ms> <ms> <ms> ms, a skill-up in ms: <ms> at 2, <ms> at 75, ...`
(`not carried on` when there was no searched route). A skill-up must take under 150 ms in every
profession at every one of these skills: a check of its own that names the longest, `NOT SEEN`
without a figure. Whether the
data is enough is a check too: `WRONG` names what is missing (an
old auction scan, no stock, crafted items without data of recipes a plan can choose, a profession never opened). Nothing of the player's saved plan data is used or changed. A planner that is
given this data outside the game makes the same plans to the copper (`scripts/test_shots_plans.lua`).

## The plan the leveling views are made on

An entry's `plan = "tailoring"` makes the `crafts*`, `shopping*`, `recipe-details` and
`other-recipes` views on that profession's plan, whatever the window shows: at 300 of 300 there is
nothing to level and nothing to check. The walk opens the plan itself (the report says so), goes
back to what the window showed, and puts back that profession's saved plan data. So any LazyProf
window will do to press 1.

## The mailbox

Every visit to a mailbox is kept, on every character, also over a reload (the last 12):
`LPShotsDB.mail`. When the mailbox closes a green line in the chat has the verdict, and
`make shots-report` prints it and writes `mail.txt`, the newest visit first:
`OK: 5 auction mails emptied, 5 recorded, 5 requests` or `WRONG: ...; not recorded: 1 expired
<item>`. The lines under it tell what happened in order, with the seconds: each request and which
addon made it (`by Blizzard_MailFrame` is the game's own window), `MAIL_SUCCESS` / `MAIL_FAILED`,
the inbox at each change (`told` by an event, or `seen, not told`), each record, and what still lay
there at the end. What lay there and is gone at the character's next visit without a record is
said at that visit. Letters that are not the auction house's are only counted: no sender, no
subject. The log listens and looks; it takes nothing.

## Sales reports without a walk

At every logout and reload the probe keeps the text of `/lp diag sales` of the character played
(the last six characters, `LPShotsDB.sales`). A character without a profession, such as one that
only sells, just logs out (or opens History from the minimap button and walks it); then `make get` and `make shots-report` give `sales.txt`: per character
`== diag sales: <name>, saved <date and time> ==` and the text, the newest first. It is there also
when nothing was walked; `report.txt` is then missing. A walk made earlier stays in the saved file
and is reported again with it. The text is taken as late as the probe can, but the game promises no
order at a logout: a record written in the last moment can be missing in it, never in LazyProf's
own saved file.

## The report

Per view, under `== NN scene ==`:

- `frame: <name> px=<x>,<y>,<w>,<h>`: each LazyProf frame on screen (the window, its tabs, recipe
  details, the Other recipes panel, the merchant panel, the browser, the tooltip) in screen
  pixels; the screenshot is cut to them all.
- `title:`, `status:`, `tab: <tab>  more options: <on|off>`.
- `cost: <caption> | <amount> | <note>; <note>` per box of the cost, `cost note: <text>` per
  footnote.
- `greens: offered`, `greens: in the plan` or `greens: allowed, none needed`: the frame about green recipes above the
  plan, Crafts tab only; no line without one. The walk never presses its buttons.
- `next: <kind> | <text>`: the line before the list ("Before you craft: ..."), Crafts tab only.
- `list: <title> | <right>`: the title over the list ("Your plan | 2 recipes, 59 crafts").
- `frames: <count>`, then one line per frame of rows: `<n> <style> rows <first>-<last>`, and
  `badge <number>` when it has a number on the rail.
- `rows: <count>, scrolled <offset> of <range>`, then one line per row, `[<n>] <kind> h=<height> |
  ...`: a step `step <number> | <title> | <tag> | <sub-line> | <amount>`; a reagents row
  `chips | <text> [<buy N, or ok>] ; ...`; the buttons of an opened step `actions | [<button>]
  ...`; a frame's head `group | <title> | <total>`; a recipe in the Other recipes panel `pick |
  <name> | <sub-line> | <right> | <right2>` (the empty ones left out); a Shopping note `line | <text> [1][2]<text after>`;
  any other row its texts as drawn, left to right (an owned reagent's tick reads `ok`). Then the
  row's buttons `[Use]`, `(opened)` on an opened step, and `TRUNC:"<text>"` for every text that
  is cut short, on the row or on one of its chips, tags or buttons.
- With a shopping order: `shopping tab: Shopping (<number>)`, and on the Shopping tab below the
  cap `switch: Leveling | Profit order`, `(chosen)` on the one shown.
- The order: `order sum: <caption> | <amount> | <note>` per box (`order sum note:` per
  footnote), then in `rows:` its recipes, `picked | <name> | <tag> | x<number> | Each: ... |
  Loses ... | <sub-line>  [Remove]` (`Loses ...` only for a recipe that loses money; the Profit
  box then has the note `2 recipes lose <amount>`), and its reagent table.
- A reagent table with a max price (the order's, and the chosen recipe's): `cols | <name> [<tag>] |
  <have> | <buy, "make <n>", or ok> | <price> | <max price>`. A reagent with a Buy / Make switch
  has it after its name, the part in use in capitals (`{BUY|Make}`, `{Buy|MAKE}`). A price in
  square brackets stands in a box: a click types a price of the player's own there. The small
  line under a value follows it in round brackets (on the titles row: the scan under "Price"),
  and `(indent <n>)` marks a material.
- `price box: row <n> (<reagent>), column <c>, text "<text>"` while the box is open.
- On the Profit tab: `profit head: sell to=<mode> | min profit=<amount> | order=<column>` and
  `profit titles: <title (its small line)> | ...`, `[sorted]` on the sorted one, then `list: <n>
  leave Min profit`, `list: nothing leaves Min profit`, `list: loading, nothing yet` or
  `list: no recipe judged`; a recipe row reads `entry | <name> | x<number in
  the shopping order> | <cost> | ...` (a star after the name when its tooltip has notes, `(chosen)`
  on the chosen one, `(opened)` on an opened fold). After the list the panel under it:
  `chosen: <name> | x<number> | <note> | [<button>]`, `chosen sum: <caption> | <amount> | <note>` per
  box, `chosen titles:`, then its reagents as `frames:` and `rows:`.
- With the button "Unlearned": `unlearned: <on|off>, <n> grey rows, pending <yes|no>` and `head
  labels: sell to <shown|hidden>, per craft <shown|hidden>` (`button TRUNC` when its word is cut),
  `(grey)` behind the name of a recipe not learned (list, chosen recipe, order), `learn: <line>` per
  line of how to get the chosen one, and in an order's `picked` row its `Learn first: ...` lines.
  While the profession has a hidden recipe: `hidden: <shown|away>, <n> of the rows, button "<its word>"`
  and `hide button: <Hide|Unhide>`, `(hidden)` behind the name of a faded row.
  `pending yes` means a view was shot before the tab had judged everything. The scene at which the
  walk stopped waiting for that has a line `<scene>: gave up waiting for the judgement, ...`; an
  order it fills after that line may rest on a list judged in part.
- `panel: Other recipes` while that panel shows, then its `frames:` and `rows:` the same way.
- `tooltip:` and its lines, while a tooltip shows.
- `shot: <ok|failed|no answer> at <clock>`.

## Adding a view or more detail

The walk is a list of scenes in `LPShots/Walk.lua` (`SCENES`). A scene has a `name`, a `setup`
that brings the window into the view and returns whether there is something to shoot, and
optionally a `late` step that runs once the view has settled (used for scrolling to a list's end,
to check that the Other recipes panel still shows, and to measure what a click moved). Both can
say why there is nothing to shoot; the report then has it: `<scene>: skipped (<why>)`. A view of the
Profit tab is set up, run `late` and shot only once the tab has judged all it shows; after one wait
of ten seconds that runs out, the walk stops waiting. Start a scene from `Base(self, tab,
moreOptions)`, which closes what the scene before it opened. What a view is reported as is
written by `Describe` (frames, title, status, cost, the line before the list, the list's title,
the panel, tooltip), `ListLines` (a list: its frames and rows) and `RowLine` (one row); add lines
there when a report should say more. The panel's own texts and its switch are in
`LPShots/Panel.lua`.

Keep to the rule below: a new scene may read anything, but may only press what changes nothing
the player keeps. Name the scene in `LPShots/Checks.lua` with what must be true in it. `scripts/test_shots.lua` runs every scene against the real window, so add
the scene's name to the expected list there and a check for what it reports. The probe is linked
into the game from this repository, so after a change a `/reload` is enough (a new file in
`LPShots.toc` needs the game to be started again).

## What the probe touches

Only the window's tab, More options, the click of a Crafts step, the "Recipe details" and "Other
recipes" buttons of an opened step, a row's hover, the list's scroll offset, and planning when it
opened planning itself. It never presses Use, Reset, a craft / buy choice, Buy or "Shopping list"
(it sets the tab itself), and never changes the target, the strategy, selling, the search or the
saved size, nor on the Profit tab a price of the player's own, nor anything in the player's own shopping
order. For the `profit-min-*` and `profit-reached` views it types into the Min profit boxes, for
`profit-switch` it clicks one Buy / Make switch of a recipe that is not in the order,
for `profit-unlearned` and `order-unlearned` it turns the button "Unlearned" on, for `profit-hidden` it presses "Show hidden" and, with
nothing hidden, "Hide",
and for `order-50`, `order-two`, `order-made`, `order-switch` and `order-unlearned` it sets the player's order aside and fills one of its own;
the amount, the way, the buttons, what is hidden and the order are put back right after, also when the walk is cut short. On the Profit tab it does change, and put back, the chosen recipe, folds, sort, "Sell to"
(through the tab's own controls), the number of crafts of the session and it opens a price box
that cannot save; a price half typed before the walk is lost (its box is closed). It also
switches the Shopping tab to the order and back. At its end, or when combat, a reload or a logout
stops it, the tab the player chose, the open step, More options and the scroll offsets are as they
were; the Other recipes panel is closed, or shown on the step it showed; recipe details is closed
when the walk opened it, or shown on the recipe it showed (its colours then at the profession's
skill). It does not start in combat.

## Settings

Environment variables of `shots.sh`: `WOW_DIR` (the game folder, default
`/Volumes/kaldown/battlenet/world of warcraft/_forever_`), `EXCHANGE_DIR`, `SHOTS_MINUTES` (60),
`SHOTS_MAX` (40), `DIR` (for `report`).

## Tests

`scripts/test_shots.lua` runs the walk, and the checks as they are, against the real window on the
fake UI; `scripts/test_probe_checks.lua` holds the rule above;
`scripts/shots/test_shots_tools.sh` runs the scripts against a stand-in game folder. All are part
of `scripts/run_tests.sh`.
