# Testing Guide

LazyProf is tested in two ways: headless suites that run outside the game, and by hand in game with the steps below.

## Headless Suites

The pure logic (path, candidate routes, sale value, stages, shopping rows, purchase queue, what each tab shows) and the frames (against a fake UI) run under Lua 5.1 without the game:

```bash
make test                         # everything, before each commit
make test ONLY="history shots"    # while working: suites with one of these words in their name
```

The suites run side by side with `lua5.1`, long ones in parts, then every Lua file under `Core`, `Modules`, `Professions` and `scripts/shots` is parse-checked with `luac5.1` (`scripts/run_tests.sh`). It takes about 20 seconds and must end with `OK: ... suites passed`; only what failed is printed. The same script runs on every push. A single suite runs from the repo root, for example `lua5.1 scripts/test_views.lua`.

| Suite | What it covers |
|-------|----------------|
| `test_paths.lua` | Snapshots of the paths both strategies compute from the bundled recipe data (16 files in `scripts/snapshots/`) |
| `test_stages.lua` | Path steps folded into craft runs, learn steps, rank steps and gaps; spare crafts, done / current marks, totals, alternatives over a run (one stage snapshot) |
| `test_routes.lua` | The route the planner keeps: ranking by cost after sale value, stock counted against whole runs, the candidate routes, the remembered route, a searched route carried on, range edges, the planner always finishing |
| `test_route_search.lua` | The search over the whole way to the target, and when a found route may be carried on |
| `test_account.lua` | The one accounting of what the player pays (shopping list of a set of steps, less what the crafts sell for), and on real recipe data that the receipt's amounts are the shopping list's |
| `test_salevalue.lua` | What one craft sells for (vendor, auction after the cut, nothing), the loading wait, and which recipes may be ranked by it |
| `test_loop.lua` | The whole loop on real recipe data: plan with stock, buy the list, craft point by point while the path is calculated again at every skill; following the planner must not cost more than following the plan that was shopped for (within 1% of the list) |
| `test_pins.lua` | Recipes chosen over a skill range |
| `test_gaps.lua` | Skill gaps: bridging with a green recipe, or a reported gap |
| `test_target.lua` | The target skill, where a path starts, and the settings migration (also the saved bag and bank memory of an unreleased build dropped) |
| `test_shopping.lua` | The shopping list as one row per item, where owned stock is collected, the craft-or-buy choice |
| `test_sources.lua` | Currency-only and unknown-source recipes |
| `test_prices.lua` | Where each reagent price comes from, the path's price summary, `/lp diag prices` |
| `test_vendor.lua` | Remembered vendor prices and the order of the vendor price sources |
| `test_purchase.lua` | What to buy at a merchant and buying it chunk by chunk |
| `test_merchant.lua` | The merchant panel and `/lp diag merchant` |
| `test_trainers.lua` | Remembered trainers and fees |
| `test_scanner.lua` | Which owned stock counts: the bags through the client adapter, Syndicator's bank, mail, auctions, alts and guild bank as each setting says, the bags only without it (and the scan saying so), the frame cache, the stock options, the wiring in `Core/Init.lua` (bag updates, the refresh, the reset) and `/lp diag stock`, with the block of characters Syndicator knows read defensively |
| `test_views.lua` | What the window shows, as data: header, cost boxes, target model, Crafts list (numbers, uses lines), Shopping list (with the craft notes and its first line when only the bags are counted), recipe search, arrow tooltip |
| `test_otherrecipes.lua` | The Other recipes panel: opened from a step, following the plan when it is planned again, closing with the window, back after combat, on both client families |
| `test_recipedetails.lua` | The Recipe details panel's layout: threshold lines under the difficulty bar, spacing, no source for a known recipe, money as coins |
| `test_window.lua` | The window's frames on both client families: header, More options, target box and slider, cost boxes, the two tabs (the Shopping tab's line when only the bags are counted), closed state, combat, planning mode |
| `test_controls.lua` | The widget layer: tabs, button group, number box, checkbox, search box, slider, resize bounds, the row list |
| `test_widgets.lua` | The row pool and the per-client dropdown |
| `test_panelshell.lua` | Panel position, size, closed state and combat hide / restore |
| `test_arrow.lua` | The recipe arrow and its tooltip |
| `test_client.lua`, `test_forever_client.lua` | The Classic and the WoW Forever client adapter |
| `test_boundaries.lua` | Client API calls stay inside `Core/Client/` and `Modules/UI/Widgets/` (container, bank and realm calls among them), the client's own item count and whether crafts may take reagents from the bank inside `Core/Client/` alone, `Syndicator.API` inside the stock scanner alone, and `BAG_UPDATE` registered in one place |
| `test_charstore.lua` | Per-character planner data kept under the character's GUID |
| `test_learned.lua` | Learned-recipe detection |
| `test_profile.lua` | Per-client branches: Wowhead links, racial bonuses, skill brackets |
| `test_brackets.lua` | A what-if path from skill 1: the arrow follows the real skill |
| `test_perf.lua` | Debounced recalculation, the item-info trailing debounce, the availability memo, a burst of bag updates (light refreshes only, no recalculation), no debug lines built by a stock scan while debugging is off |
| `test_debuglog.lua` | The debug-log buffer and its rendering |
| `test_utils.lua` | The pure helpers in `Core/Utils.lua` |

Shared helpers live in `scripts/lib/` (`window.lua` also reads the window as text for the suites: `rowTexts`, `costTexts`, `findButton`, `findRow` and `findGroup` give a step's, a cost box's, a button's or a Shopping group's contents without touching frames; `plain` turns coin icons back into "65g 49s 63c"): `harness.lua` (stubs the game's globals, loads the recipe data of a chosen client and the addon's modules), `check.lua` (pass / fail bookkeeping), `fakeui.lua` (a fake frame API), `window.lua` (loads the window against the fake UI) and `shown.lua` (reads the amounts a view shows back into numbers, so a suite can check that what a player sees adds up).

Path and stage snapshots are rewritten with `UPDATE_SNAPSHOTS=1 lua5.1 scripts/test_paths.lua` (and `scripts/test_stages.lua`). Read the diff before committing it: with no sale values and no owned stock a snapshot only changes when the planner's choices or the recipe data changed.

New content of the window is tested as data in `test_views.lua`, not through frames.

## Screenshots of the Window

A finished feature brings its checks in game: every point under `[Unreleased]` in `CHANGELOG.md` has an entry in `scripts/shots/LPShots/Checks.lua` (its views and what must be true in each), else `scripts/test_probe_checks.lua` fails.

`make shots-install` links a small probe addon (`scripts/shots/LPShots`, WoW Forever only, not part
of the package) into the game. Its panel shows beside the LazyProf window, however that was
opened; LPShots enabled in the addon list is all it needs (a line in the chat after login says so).
It has two numbered buttons: 1 walks the LazyProf window and takes a screenshot of each view, 2
reloads so the game writes its text report. `make get` then
copies the report, LazyProf's saved file and the screenshots of the last hour into
`exchange/inbox/` (not tracked), and `make shots-report` turns them into `report.txt` and cropped
images. Details: `scripts/shots/README.md`.

## In-Game Testing

### Basic Verification

After making changes, run `/reload` and verify:

1. Open any profession window (Cooking, First Aid, etc.)
2. The LazyProf window should appear beside it with two tabs under it, Path and Shopping (it opens on the tab used last)
3. The header shows the skill line, "Level to" with a number box and a slider, and the cost boxes ("You spend", ...)
4. Arrow should point to recommended recipe

### Testing Commands

```
/lp          - Open settings
/lazyprof    - Same as /lp
```

### Testing Path Calculation

1. Open profession at various skill levels
2. Verify the Crafts tab lists the plan: one framed, numbered step per craft ("7x <recipe>", skill range, what is still to buy) with its reagents as chips under it ("buy N", "make N", "from N", a tick for what you have); the step you are on has a gold frame and "NOW"; nothing is open until clicked; the "Before you craft" line above the list says what to do first
3. Check that costs are reasonable (not 0, not astronomical)
4. Verify the Shopping tab matches what the crafts use, and each reagent names its craft
5. Verify the cost boxes add up: "You spend" equals the totals in the heads of the "Buy" and "Learn" groups on the Shopping tab, and "Net cost" equals "You spend" minus "Back from selling"

### Testing the Target ("Level to")

1. Drag the slider: the number in the box follows, the path does not change while dragging
2. Let go: the path, the cost boxes and the shopping list are planned to the new target, once
3. Type a number and press Enter: same result; a number outside the range is corrected (lowest: your skill + 1, highest: the last cap)
4. Type a number and click elsewhere, or press Escape: the planned target comes back
5. Set the target to your current bracket's end: the Shopping tab lists only what that part needs
6. /reload - the target is still there (it is kept per character and profession)

### Testing Sale Value and the Cost Boxes

1. Click "More options": "Spare crafts", "Selling crafts to" and the price line appear (there is no Cheapest / Fastest choice); click "Fewer options" and they go. The state survives /reload
2. Set "Selling" to "Vendor": "Back from selling" and "Net cost" appear when the crafts sell for something; an opened row says "Sells for ... each (vendor)"
3. Set "Selling" to "Auction house" (with TSM or Auctionator): the note says the crafts are sold at auction after the 5% cut, or to a vendor where that pays more
4. Set "Selling" to "Do not count": only "You spend" is left
5. Tick "Plan 15% extra crafts for bad luck": the craft counts and costs go up and the cost boxes say "Includes 15% spare crafts"; the recipes do not change
6. Run `/lp diag prices`: the `route:` line names the kept route and each `candidate` line its amounts

### Testing Pricing Providers

**With TSM installed:**
- Prices should use TSM market values
- Check items with known prices

**With Auctionator only:**
- Disable TSM, enable Auctionator
- Prices should use Auctionator scan data

**Standalone (no pricing addons):**
- Disable both TSM and Auctionator
- Vendor-sold reagents LazyProf knows (seen at a merchant, or on the built-in vendor list) keep their vendor price; everything else has no price
- The window says LazyProf needs Auctionator or TSM for prices, and no path is planned

### Testing Inventory Integration

1. Put materials in bags
2. Open profession
3. On the Shopping tab the Have column counts them and Buy goes down; fully owned reagents sit at the end of the table, dimmed
4. The cost boxes say "your own stock saves ..."

**With Syndicator** ("Include bank items" and "Include alt characters" are on by default):
1. Put materials in bank
2. The Shopping tab shows a "Collect first" block with a "From bank" row for them
3. `/lp diag stock` says `source: Syndicator (...)` and lists every character Syndicator knows (`syndicator character: "<name>" [current] ...`). On WoW Forever, paste the lines: the same character twice under two realm names means Syndicator keeps it twice

**Extended inventory sources (all require Syndicator):**
- Mail items on current character always scanned - verify a "Check mail" row appears
- Active AH listings always scanned - verify a "Cancel from AH" row in orange
- Enable "Include guild bank" - verify a "From guild bank" row appears
- "Include alt characters" - verify a "From alts" row with character names

**Without Syndicator:** the three stock options are greyed out and say that they need it, only the bags of the character played count (on WoW Forever the reagent bag too), and with "Include bank items" or "Include alt characters" on the Shopping tab starts with "Only the bags of this character are counted. Install Syndicator to count your bank and alts too." `/lp diag stock` says `source: the bags only (Syndicator is not installed)` and `syndicator: not installed`.

**Stock and the route (Cheapest):**
1. Own enough reagents for a whole run of a recipe that is not on the path
2. Open the profession: when using them is cheaper for you, the path uses that recipe and `/lp diag prices` shows `kept=stock`
3. Buy the shopping list, craft a few points: the path should keep its recipes (`/lp diag prices` shows `kept=previous` while the plan in hand is kept)

### Testing Alternative Recipes

1. Open profession with multiple recipe choices at same skill level
2. On the Crafts tab, click a step to open it, then "Other recipes (N)": a panel opens beside the window listing the other recipes for that range
3. Hover an alternative: the tooltip shows materials and, for unlearned recipes (`[!]`), the source
4. Click "Use" - verify the path is planned again at once and the opened step shows "Your choice" with a "Reset" button
5. /reload - verify the choice is still there
6. Click "Reset" - verify the planner's own recipe is back
7. Close the rows: where the closest alternative costs less or at most 10% more, a "Close alternative: <recipe>" line with a "Compare" button sits under the step

### Testing Planning Mode

1. Left-click the minimap button (addon compartment on WoW Forever) or type `/lp browse`, pick a profession
2. The window opens undocked with a profession dropdown; Escape closes it
3. With More options on, a profession the character has offers "Plan from skill 1"; finished runs are listed dimmed

## Debugging

### BugSack/BugGrabber Setup

Install both BugSack + !BugGrabber to capture Lua errors.

**In-game commands:**
```
/bugsack       - Open BugSack UI to view errors
/bugsack show  - Show most recent error
```

### Reading Errors from SavedVariables

BugGrabber stores captured errors in SavedVariables. To read errors programmatically:

**Error file location (user-specific path):**
```
/Volumes/kaldown/battlenet/world of warcraft/_anniversary_/WTF/Account/KALDOWN/SavedVariables/!BugGrabber.lua
```

**Generic path structure:**
```
<WoW Install>/WTF/Account/<ACCOUNT>/SavedVariables/!BugGrabber.lua
```

**Error data structure:**
```lua
BugGrabberDB = {
    errors = {
        {
            message = "Error text here",
            stack = "Stack trace with file:line",
            time = "2026/01/25 15:49:53",
            locals = "Local variables at error time",
            session = 115,  -- Game session number
            counter = 1,    -- How many times this error occurred
        },
        -- ... more errors
    }
}
```

**Important:** Errors are only captured after the user:
1. Triggers the bug in-game
2. The error gets caught by BugGrabber
3. Logs out or `/reload` to save the data

### WoW Log Files

Additional logs are in the Logs directory:
```
/Volumes/kaldown/battlenet/world of warcraft/_anniversary_/Logs/
```

Key files:
- `FrameXML.log` - Addon loading errors
- `Client.log` - General client issues

### Common Issues

**"CraftLib is nil"**
- CraftLib addon not installed or not loaded
- Check addon list in character select

**Path shows 0 cost**
- Everything the path needs is already owned (the cost boxes say what your stock saves), or
- A chosen recipe has a reagent with no auction price: it is marked "get it yourself", and the cost boxes say "Not counted: ..."

**UI not appearing**
- Check for Lua errors in BugSack
- Verify both addons enabled

See [TROUBLESHOOTING.md](TROUBLESHOOTING.md) for the diagnostic commands (`/lp diag ...`).

## Test Checklist for PRs

- [ ] `bash scripts/run_tests.sh` ends with `OK: 38 suites passed`
- [ ] Opens without errors on each supported profession
- [ ] Path and Shopping tabs display correctly
- [ ] The cost boxes add up to the Shopping tab
- [ ] Shopping list is accurate
- [ ] Works with TSM pricing
- [ ] Works with Auctionator pricing
- [ ] Works standalone (vendor prices)
- [ ] Existing features still work
