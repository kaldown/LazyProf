# Troubleshooting Guide

This guide helps you diagnose issues and capture information for bug reports.

---

## Quick Diagnostic Commands

Run these in-game to check addon health:

```
/lp                    -- Open settings panel
/lp browse             -- Open profession browser
/lp log                -- Open debug log window
/lp diag               -- List available diagnostics
/lp diag learned       -- Dump learned-recipe detection state (copyable window; Classic-family clients)
/lp diag forever       -- Dump WoW Forever client facts and adapter results (copyable window)
/lp diag profit [auction | disenchant] [x<N>] [<amount>] -- Your recipes of the open (or last read) profession judged for profit (copyable window; WoW Forever)
/lp diag sales         -- What you crafted, listed and sold, as LazyProf recorded it (copyable window; WoW Forever)
/lp history            -- What you crafted and put up for sale (WoW Forever)
/lp diag prices        -- List every reagent price of the path, where it came from and which route was kept (copyable window)
/lp diag merchant      -- At a merchant: what it sells as LazyProf reads it, and what would be bought (copyable window)
/lp diag trainer       -- At a profession trainer: what it lists as LazyProf reads it, and what is remembered (copyable window)
/lp diag stock         -- Where your stock is counted from, your bags as LazyProf reads them, and the characters Syndicator knows (copyable window)
/lp diag spec          -- The profession specializations you know, the recipes left out for them, and what unknown patterns require (copyable window)
/lp resetpanels        -- Move the LazyProf window and its panels back to their default place and size
/lp reset              -- Reset database to defaults (the history of what you crafted and sold stays)
```

Enable debug mode in LazyProf settings to see detailed logging.

---

## Diagnostic Commands (`/lp diag`)

`/lp diag <topic>` runs a focused, read-only inspection and prints the result to a
**copyable popup window** (the same selectable text box as `/lp log` - chat output
cannot be copied out of the WoW client, so diagnostics always open a window). Each
diagnostic only reads game/addon state; it never changes settings or moves frames.

Use a diagnostic when a behavior is *silently wrong* (no Lua error, but the addon
does the wrong thing) and you need to see what the addon actually sees in-game.
Run the command, click **Select All**, press Ctrl+C, and paste the output into the
bug report or dev chat.

### `/lp diag learned` - learned-recipe detection

**When to use:** recipes you have already learned are treated as still to learn (a
"Learn first: ..." line under a craft of the Crafts tab (on Classic Era data: "Learn the recipe first"), "(to learn)" or "[!] Unlearned" on
an alternative, a learn step in the arrow tooltip), or the wrong recipes are
treated as known. Open the profession window first, then run it.

**What each line means:**

| Line | Meaning |
|------|---------|
| `diag learned: <Prof> (key=...) skill=cur/max` | Active profession LazyProf detected, and your current/max skill. `key=nil` means detection failed (LazyProf has no data for this profession). |
| `scan: GetNumTradeSkills=N headers=H recipeRows=R parsedIds=P unparsed=U` | The LEGACY recipe-link scan. `recipeRows` = non-header rows enumerated; `parsedIds` = rows that yielded a spell id from `GetTradeSkillRecipeLink`. `parsedIds=0` while `recipeRows>0` means the recipe-link API is non-functional on this client (see below). |
| `api: GetTradeSkillRecipeLink=.. GetTradeSkillItemLink=..` | Whether each link API exists as a function. |
| `row[i] <name> type=.. avail=..` + `recipeLink=..` + `itemLink=..` | Raw per-row data for the first 8 recipe rows. `recipeLink=nil` with a valid `itemLink=|Hitem:...` is the signature of the SoD/Anniversary client quirk. |
| `filter: nameFilter=".."` / `haveMaterials..` / `hasSubClassFilter..` | Active filter signals. A non-empty name filter, an enabled "Have Materials" toggle, or collapsed headers hide rows from the legacy scan. |
| `craftlib: recipes=T matchedLearned=M flaggedUnlearned=F` | Of CraftLib's `T` recipes for this profession, how many the legacy scan matched as learned. (`matchedLearned` reflects the legacy scan only - see `result:` for the real outcome.) |
| `craftlib: sample flagged-unlearned: <name>(id=..)` | A few recipes the legacy scan did not match, with their CraftLib spell id. |
| `craftlib: scannedIdsWithNoCraftLibMatch=N` | Scanned spell ids that match no CraftLib recipe id (high = a CraftLib data/id-mapping gap). |
| `result: GetRecipesWithLearnedStatus -> N/total learned` | **The real resolver's outcome.** This is what the UI uses. `N` should be roughly your known-recipe count; `0/total` means detection is fully broken. |
| `probe: C_TradeSkillUI=.. GetAllRecipeIDs=.. GetRecipeInfo=..` | Whether the modern filter-immune profession API is available (it is absent on Classic Era/Anniversary/TBC). |

**Reading the output:**

- `result:` shows a healthy count and the symptom is gone -> detection is working.
- `parsedIds=0` but `itemLink` lines are valid and `result:` is healthy -> the client
  has the recipe-link quirk (`GetTradeSkillRecipeLink` returns nil); LazyProf falls
  back to mapping the crafted-item id and recipe name, which is the expected path here.
- `result: 0/total` with a non-empty name filter or collapsed headers -> recipes are
  hidden from the scan; clear the search box, turn off "Have Materials", and expand all
  category headers, then re-run.
- `scannedIdsWithNoCraftLibMatch` is high -> the scan reads recipes CraftLib doesn't
  know by that id; likely a CraftLib data issue rather than a LazyProf one.

### `/lp diag forever` - WoW Forever client state

**When to use:** on WoW Forever, the arrow or panels are missing, recipes show as
unlearned/unknown, the wrong profession or skill is detected, or a path stops short.
Open the profession window (recipe list page) first, then run it. On Forever
`/lp diag` lists this command instead of `/lp diag learned`. If a section fails it
prints `SECTION ERROR: <section>: <message>` and the other sections still print.

| Line | Meaning |
|------|---------|
| `diag forever: build=.. interface=.. WOW_PROJECT_ID=.. WOW_PROJECT_CAMELOT=.. family=..` | Client build, interface number and project ids. `family` must be `forever`. |
| `craftlib: version=.. profile=.. ready=..` | Bundled CraftLib version, active profile (expect `FOREVER`) and whether it is ready. |
| `craftlib: professions=N recipes=T [key=n ...]` | Professions CraftLib provides and their recipe counts. |
| `window: IsOpen=.. ProfessionsFrame=.. CraftingPageShown=..` | What the adapter treats as "profession window open". `CraftingPageShown=false` is the profession-book page: guidance is hidden there. |
| `local crafting: linked=.. guild=.. guildMember=.. npc=.. showsOwnList=..` | The checks for whose list the window shows. Anything but `showsOwnList=true` means no path is built. |
| `child: ...` / `base: ...` | `professionID`, `parentProfessionID`, `skillLevel`, `maxSkillLevel`, `skillModifier` of the child and base profession lines. The adapter uses the child line unless its `professionID` is 0. |
| `adapter GetLine: key=.. skill=cur/max` | What LazyProf derived. `key=nil` means no registered profession matched. |
| `craftlib milestones: ...` | The profession's CraftLib milestones; the last one is the skill cap the path aims for. |
| `recipes=N learned=L craftlibMatched=M craftlibRecipes=C` | Recipe ids the client lists, how many are learned, how many of them CraftLib has, and CraftLib's total. `GetAllRecipeIDs returned nil` is reported instead when the API gives nothing. |
| `notInCraftLib=N sample=[...]` | Client recipe ids CraftLib lacks (first 10): a data gap. |
| `notInClient=N sample=[...]` | CraftLib recipe ids the client does not list (first 10): removed or other-profession recipes. |
| `filters: GetShowLearned=.. GetShowUnlearned=.. UnlearnedHiddenByFilter=..` | The list filters. With unlearned hidden the arrow cannot point at an unlearned next recipe. |
| `scrollbox: present visibleFrames=N firstFrameDataKeys=..` | Whether the recipe list ScrollBox was found, how many row frames are live, and the data keys of the first one (`recipeInfo` for a recipe, `categoryInfo` for a header). |
| `path: steps=N complete=.. gaps=G` | The current calculated path: step count, whether it reaches the cap, and the number of gaps (levels no available recipe covers). `path: none` means no path exists. |
| `NOTE: the profession window is closed ...` | Printed first when no profession window is open: the profession, recipe and check lines then describe nothing useful. Open a profession and run it again. |
| `recipes=N learned=L (no open profession to compare with CraftLib)` | Shown instead of the CraftLib counts when no profession is detected. |
| `check: <profession>, N recipes in both the client and CraftLib` | The data check below ran over these recipes (window open only). |
| `check: skipped - ...` | The window shows another player's, a guild or an NPC list, or a profession without recipe data: nothing to check. |
| `check difficulty at skill S (+M): agree=A differ=D sample(id:client/craftlib)=[...]` | For learned recipes: the difficulty the client shows at your skill (`S` includes the profession's skill modifier `M`) against the one CraftLib's thresholds give. `optimal` = orange, `medium` = yellow, `easy` = green, `trivial` = gray; `belowOrange` = you know the recipe but your skill is below CraftLib's orange level, so that level is too high. Differences mean a wrong threshold in the data. |
| `check gray (client maxTrivialLevel): agree=A differ=D noClientValue=N sample(...)` | The skill at which the client says the recipe turns gray against CraftLib's gray level. `noClientValue` counts recipes for which the client gives none. |
| `check reagents: agree=A differ=D errors=E sample(id)=[...]` | The client's reagent list (basic reagents and counts) against CraftLib's. `errors` counts recipes whose reagent list the client could not give. |
| `check product: agree=A differ=D sample(id:client/craftlib)=[...]` | The item the recipe crafts according to the client against CraftLib's item id (recipes without an item, like enchants, are left out). |

If the check lines show differences, paste the whole output: the sampled recipe ids
are what the data needs fixing for.

### `/lp diag prices` - where the prices come from

**When to use:** the path's cost looks wrong, a reagent seems too cheap or too expensive,
the path chose other recipes than you expected, or you are not sure whether your auction
data is current. Run it with a path calculated (open a profession window first). Works on
every client.

**Which price wins:** a vendor price first (what this character saw at a merchant, else the
highest of TSM's and Auctionator's merchant data and the list of vendor items LazyProf ships,
else what another of your characters saw: a reputation discount is one character's alone); then an
Auctionator price `seen today`, once you have been at the auction house since login or
/reload (a scan made this session is newer than the TSM data loaded at login; Auctionator
only reports whole days, so "today" alone could be this morning); then the market sources in
`order` (TSM first by default, with its own fallback values), the first one that is not old.
Old means nobody may ask it any more: an Auctionator price `staleAfterDays` or more old, or a
TSM average (`DBMarket`, `DBRegionMarketAvg`) of an item TSM knows no listing of. An old price
is used only when there is no other, and a recipe that needs one comes after every recipe that
does not (when no auction price is current they all rank as usual). Nothing else: a reagent none of
these prices has no price, and LazyProf never makes one up (no vendor sell value, no
placeholder copper). Closing the auction house expires the 5-minute price cache, so the next
path reads a scan you just made.

A recipe (pattern) bought at the auction house needs a recent price: a fresh Auctionator
price, else TSM's minimum buyout, else an Auctionator price less than `staleAfterDays` old.
An older Auctionator price, or one whose age Auctionator cannot tell, does not make the
recipe buyable.

LazyProf plans only with TSM or Auctionator installed and with auction data for the reagents
in range that are not vendor items; it does not plan for a Self-Found character. The
`requirement:` line says which of these stopped it.

| Line | Meaning |
|------|---------|
| `diag prices: tsm=.. auctionator=.. auctionatorAge=.. vendor=.. order=.. tsmSource=.. staleAfterDays=N` | Which price sources are installed, the market source order, the TSM value LazyProf asks for, and after how many days an Auctionator price counts as stale. `auctionatorAge=false` means Auctionator cannot tell the age of its prices (then no Auctionator price counts for a recipe at all, only TSM's). |
| `note: ...` | TSM does not tell other addons when its data was synced: check the TSM desktop app for its last sync. |
| `requirement: tsm=.. auctionator=.. planning=on` / `planning=off (<reason>)` | Whether the planner may plan. `selfFound` = the game marks the character Self-Found; `noAddon` = neither TSM nor Auctionator is installed; `noData` = an auction addon is there but has no price for any reagent in range that is not a vendor item (visit the auction house and scan it). Printed before `path: no path yet`. |
| `summary: reagents=N tsm=.. auctionator=.. vendor=.. noPrice=.. stale=.. notListed=.. oldestAuctionatorDays=..` | How the path's reagents were priced, as the last calculation used them. `noPrice` = no vendor and no auction price, so a scan is needed (or get the reagent yourself); `stale` = Auctionator prices `staleAfterDays` or more days old; `notListed` = TSM averages of items TSM knows no listing of. |
| `route: kept=<name> candidates=N planned in <ms> ms keep margin=<money> search=<new or carried>` | Which candidate route the planner kept. Under Cheapest it plans up to six and keeps the one you pay least for: `market` (market prices, nothing owned: the route as it was before sale value and stock counted), `sale` (recipes ranked by cost after what the craft sells for), `stock` (as `sale`, with your stock counted against whole runs), `search` (the cheapest recipe for every skill point, searched over the whole way to your target as if nothing were owned; it takes a recipe with a fee when that pays off later), `searchstock` (the same, searched with your stock; only when it differs from `search`) and `previous` (the plan in hand: the route kept by the last calculation, carried on from your current skill; planned only while you own a reagent that some usable recipe takes). Of all but `previous` the cheapest wins; `previous` is kept instead unless it is dearer than `market` or another route is clearly cheaper (by more than 5% of what the market route costs with nothing owned), so a plan you bought the reagents for does not change over small differences. `keep margin` is that amount (printed only when a plan in hand was planned). `search=new` = the whole way was searched for this plan; `search=carried` = the route found earlier still holds and was followed on, as at a skill-up (then only the better of `search` and `searchstock` is among the candidates, and planning is quicker). It is searched again when a price, your target, a setting, a pin, a craft-or-buy choice or what a recipe costs to learn or sells for has changed, when you own more of a reagent than before, or when you gained the points without learning the recipe the plan had there. No `search=` = no searched route was planned. Pinning or resetting a recipe forgets the remembered recipe for that skill range. Fastest plans one route, named `fastest`. |
| `candidate <name>: net=.. spend=.. sale=..` | What that route costs you: `spend` = reagents still to buy with your stock taken off, plus recipes; `sale` = what its crafts sell for; `net` = spend minus sale (`gain` when the crafts sell for more). `(covers less: leaves N more skill points uncovered)` marks a route that covers less of the skill range than the best candidate, so it cannot be kept. |
| `sale values: mode=.. counted=N ranked=N loading=N` | The "Count what crafts sell for" setting, how many recipes have a sale value, how many of those may be used for ranking (every reagent has a real price) and how many crafted items are still waiting for item data. |
| `cooldowns: data yes\|no, N recipes left out in range` | Whether the bundled CraftLib knows recipe cooldowns (`no` = an older CraftLib: nothing is left out), and how many recipes between your skill and the target, obtainable or not, are never chosen by themselves: a cooldown of one hour or more, or a material only such a cooldown makes. |
| `gap <from>-<to> <reason>: <itemId> <name>, ... \| candidates: <recipeId> <name>, ... \| left out: <itemId> <name>, recipe <id> <name>, ...` | A stretch the plan does not cover. `no recipe` = no usable recipe there; `no price` = recipes exist but a reagent they need has no price (the items listed after the reason); `cooldown` = an obtainable recipe is there but is left out for a long cooldown (no items after the reason). `candidates` are the recipes that could cover it if you get those reagents yourself. `left out` names what keeps obtainable recipes out: a material on a cooldown, or a recipe with a cooldown of its own. Each part is left out when there is nothing to list. |
| `recipe <id> <name>: <price> <source>` | A recipe of the plan bought at the auction house, once per recipe: the price counted and where it came from (`Auctionator, seen 2 days ago`, `TSM price`). |
| `<itemId> <name>: <price> <source> \| tsm=.. auctionator=.. vendor=.. sell=..` | One reagent: the price LazyProf uses and where it came from, then what each source says (`n/a` = source not installed, `-` = no value; `(DBMarket)` is the TSM value that answered, `(2d)` the Auctionator age in days). |
| `... DISAGREE` | TSM and Auctionator differ by more than half for this item: one of them is likely out of date. |
| `... AH ABOVE VENDOR` | An auction price is more than 1.5 times the vendor price of this item: the vendor price is the one used; buy it at a vendor. |
| `... STALE` | The price used is an Auctionator price at least `staleAfterDays` old: rescan the auction house. |

What to do: `noPrice`, `stale` or `DISAGREE` items need a fresh auction scan (Auctionator)
or a desktop-app sync (TSM). The arrow tooltip shows the same summary and warnings, so does
the price line of the window (under More options; hover it), the cost boxes show the first
warning in orange, and the tooltip of a reagent row shows that item's price and source.

### `/lp diag merchant` - what a merchant sells, and what would be bought

**When to use:** the panel beside the merchant window does not appear, lists the wrong
reagents or amounts, "Buy all" stops early, or a vendor reagent is not marked "vendor".
Run it **with the merchant window open**. Works on every client; the raw lines differ per
client family.

| Line | Meaning |
|------|---------|
| `diag merchant: build=.. interface=.. family=..` | Client build and which adapter is active. |
| `NOTE: no merchant window is open ...` | The item lines below will be empty: open a merchant and run it again. |
| `merchant: open=.. frameShown=.. numItems=N money=.. freeSlots=N` | Whether LazyProf saw the merchant open, how many items it lists, the character's copper and the free general-purpose bag slots (special bags are not counted). |
| `raw[i] id=.. name=.. price=.. stackCount=.. numAvailable=.. isPurchasable=.. hasExtendedCost=.. currencyID=.. maxStack=..` | What the client reports for list index `i` (first 12). `numAvailable` is the stock: above zero is a limited supply, zero is sold out, **below zero is treated as unlimited**. `stackCount` is how many one purchase unit holds; `maxStack` the most one purchase may ask for. |
| `adapter items=N` / `item[i] id=.. price=.. bundle=.. stock=.. maxStack=.. extendedCost=.. purchasable=..` | The same items as LazyProf uses them. |
| `remembered vendor prices: N` | How many vendor prices LazyProf has seen at merchants so far (all characters together). Only reagents sold for gold without a stock limit are remembered. |
| `purchases: onePerClick=.. running=..` | `onePerClick=true` means a purchase made after the click never arrived, so this session buys one stack per click ("click again to continue"). |
| `shopping list: <profession>, rows=N toBuyHere=N skipped=N total=..` | The list the panel works from (the whole shopping list of the path last shown in the LazyProf window this session) and what this merchant covers. `none yet this session` = open a profession or the LazyProf window first. |
| `buy: Nx <name> (id ..) for ..` | One reagent "Buy all" would buy. |
| `skip: <name> (id ..): <reason>` | A reagent this merchant sells that is not bought automatically: `limited stock`, `sold out`, `not sold for gold`, `not available to you`. |

Reading it: an expected reagent with no `buy:` or `skip:` line is either not sold here (no
`raw` line with its id), already owned (the Shopping tab shows Buy "-"), crafted instead of
bought (its row on the Shopping tab shows nothing to buy), or needed only beyond the "Level
to" target (the list ends where the path ends). A wrong amount is the Shopping tab's Buy
figure rounded up to whole bundles.

### `/lp diag trainer` - what a trainer lists, and what is remembered

**When to use:** a craft of the Crafts tab (for a recipe still to learn) or the tooltip
of a "Train the next rank" row does not list a trainer you have visited, or a recipe's
fee is missing or wrong. Run it **with the trainer's window open**. Trainers are recorded on
WoW Forever only; on other clients the dump says so.

| Line | Meaning |
|------|---------|
| `trainer: open=.. IsTradeskillTrainer=.. services=N` | Whether a trainer window is open, whether the client calls it a profession trainer, and how many services it lists (the trainer window's own filter applies). |
| `npc: nameSecret=.. name=..` | The trainer's name. `nameSecret=true` means the client would not give the name out; such a trainer is not remembered (its fees are). |
| `trainer rank values: rank=.. maxRank=.. modifier=..` | Your rank and cap in the trainer's profession, as the client reports them. |
| `raw[i] name=.. type=.. reqLevel=.. subText=.. category=.. cost=.. isProfession=.. skillReq=.. skillLine=..` | What the client reports for service `i` (first 10). `type` is `available`, `unavailable` or `used`. |
| `adapter info: name=.. npcId=.. zone=.. subZone=.. mapId=.. x=.. y=.. faction=..` | The trainer as LazyProf would remember it. `x` / `y` are **your** position on the map (0-1), not the NPC's. |
| `remembered: professions=N trainers=N fees=N` | What is remembered for this client so far. |
| `this trainer: profession=.. services=N` | The profession LazyProf matched this trainer to: the one most of whose recipe names appear in its list. `nil` means no listed service is a recipe LazyProf knows (a class trainer, a filter hiding everything, or a client language whose recipe names differ from the recipe data). |
| `known <profession> trainer: Name - Zone (x, y) mapId=.. faction=.. recipesListed=N` | Each remembered trainer of that profession. A recipe still to learn names a trainer only when the trainer listed that recipe; a "Train the next rank" row names every remembered trainer of the profession. Only trainers visited by a character of your faction are shown. |

### `/lp diag spec` - profession specializations

**When to use:** a recipe that needs a specialization (Tribal Leatherworking, Armorsmith,
Gnomish Engineer, ...) is offered although you do not have it, or one of your own
specialization's recipes is missing from the path. LazyProf leaves out every recipe not yet
learned that needs a specialization you do not know, and every recipe whose pattern has no
entry in the game data its recipe data was built from (so what it requires is not known).
Learned recipes always stay.

| Line | Meaning |
|------|---------|
| `diag spec: build=.. (..) interface=.. family=..` | The client, as for the other dumps. |
| `<profession>: N specializations, N recipes need one, N unknown` | Each profession whose recipe data names specializations. |
| `  <Name> (<spell id>): known=yes/no recipes=N left out=N (N learned)` | Whether the client says you know that specialization, how many recipes need it, and how many of those are left out of every path (not learned). If your own specialization says `known=no`, the client's answer is wrong for it: report it with this dump. |
| `  unknown: <recipe> (<id>) item <item id> left out/learned \| <tooltip line> \| ...` | A recipe whose teaching item has no entry in the game data LazyProf's data was built from. The lines after it are that item's tooltip as the client shows it: a "Requires ..." line there names the specialization. `no item data yet (asked for it)` means the item's data was not in the client and was asked for, and a note at the end of the window says so: data normally arrives within a second, so an item that still has none on a second run is not in the game now (its recipe cannot be learned, and LazyProf leaves it out); `not loaded, and the client knows no such item` means the client has no such item at all. The tooltips are read on WoW Forever only. |
| `no specialization data in this CraftLib` | The recipe data carries no specializations (an older CraftLib). |

A recipe taught by a trainer is judged by the item it makes: when only a specialist can use that
item (Dimensional Ripper - Everlook needs Goblin Engineer), the recipe needs the specialization too.
A trainer recipe whose item says nothing carries no specialization in the data.

### `/lp diag stock` - where your stock is counted from

**When to use:** the Have column or "Collect first" on the Shopping tab is missing stock you
own, or counts stock you do not have; or (on WoW Forever) to see what Syndicator remembers of
your characters. Bank, mail, auction listings, alts and the guild bank come from the
Syndicator addon only; without it only the bags of the character you play count.

| Line | Meaning |
|------|---------|
| `diag stock: build=.. (..) interface=.. family=..` | The client, as for the other dumps. |
| `bag[N] slots=.. used=..` | Each carried bag as the client reports it: bags 0-5 on WoW Forever (5 is the reagent bag), 0-4 on the other clients (there without `used=`, and after an `api:` line saying which container calls the client has). |
| `adapter bags: items=N` | How many different items LazyProf reads in your bags. |
| `source: Syndicator (...)` / `source: the bags only (Syndicator is not installed)` | Where stock outside the bags comes from. |
| `settings: bank=.. alts=.. guildBank=.. gameSelfFound=..` | The three stock options and the game's own Self-Found flag. LazyProf does not plan for a Self-Found character (it plans with auction house prices). |
| `syndicator: not installed` | Syndicator is missing: only the bags count. |
| `syndicator: characters=N current="Name-Realm"` | How many characters Syndicator knows, and which one it takes for the character you play. |
| `syndicator character: "Name-Realm" [current] key=value ...` | One line per character Syndicator knows (at most 60, then `syndicator: N more`): its full name, `[current]` for the one you play, and every plain value (text, number, true/false) of its record's `details`, sorted by key. `details: none`, `record: none` or `record: <error>` say that part could not be read. On WoW Forever Syndicator records the ruleset as the realm ("PvP"). |
| `syndicator alts: counted "A-Realm", ...; not counted "B-Realm" (other faction), ...` | Which characters count as alts, by the scan's own rule: the same realm and the same faction as the character you play, as Syndicator recorded both. The reason is given for each one that does not count (`other faction`, `other realm`, `faction unknown`, `realm unknown`, `no details`, `no record`; every alt says `the played character's realm or faction is unknown` when Syndicator has no details for you). Soulbound items of a counted alt are left out. |
| `syndicator item fields: isBound=... itemCount=... itemID=... ...` | The plain fields of the first item Syndicator stores for you (bags, then bank); text longer than 30 characters (an item link) is shown by its length. `isBound` is the field the scan reads to leave an alt's soulbound items out; if it is missing here, Syndicator stores no such mark and an alt's soulbound items still count. `no stored item` when Syndicator has none. |
| `SECTION ERROR: adapter: ..` / `SECTION ERROR: stock: ..` / `SECTION ERROR: bags: ..` | A part of the dump failed; the rest still prints. |

### `/lp diag profit` - which recipes earn

**When to use:** to see which of your recipes earn when the reagents are bought and the
result is sold, and how much to pay per reagent at most; or when a figure of that report looks
wrong. It follows the Profit tab's `Unlearned` button: with it on, recipes you have not learned are
judged too (all at once). WoW Forever only: on another client the command prints one line and does nothing.

`/lp diag profit [auction | disenchant] [x<N>] [<amount>]`, in any order, for this one run only:

| Argument | Meaning |
|----------|---------|
| (none) | Sell to a vendor; a craft must leave at least 10s. |
| `auction` / `vendor` / `disenchant` | Where the crafted item goes. An auction sale is potential: nothing says how many will sell. `disenchant`: what its dust, essences and shards bring on average. |
| `x20` | Also count need, have and to buy for 20 crafts (1 to 10000). |
| `20s`, `1g50s`, `1g 50s`, `0`, `150` | What a craft must leave at least; a plain number is copper. Give one amount: a second one that does not go on with the first in a smaller coin (`20s 30s`, `150 20s`) is not understood. |

Open the profession window once and run the command: LazyProf saves the list of recipes the game
gives. After that the command also works with the window closed, for the profession this
character read last. Run it with each profession open once, so that reagents made by another of
your professions are known. Prices come from Auctionator or TSM: scan the auction house first.

Two things only a visit settles:

- A price marked `vendor (TSM)` or `vendor (Auctionator)` was recorded by that addon and may be
  another character's, with a reputation discount yours does not get. Open that merchant once with
  this character: the price then says `your merchant`.
- After dropping a profession and learning it again, open its window once. Until then the recipes
  you knew before still count as learned.

**The top lines**

| Line | Meaning |
|------|---------|
| `diag profit: <profession> sell to=vendor a craft must leave at least 10s` | What was judged and how; `crafts=N` at the end when `x<N>` was given. |
| `book: build .. recipes=N learned=N read in N ms` | The recipe list was read from the game just now. `saved book of <date>` instead: the saved one was used. It is read again with the window open after a game update, after an addon update that changed what is read, or when the number of recipes changed. A list read by another game or addon version is never used: with the window closed the command then prints one line asking you to open it. |
| `books saved: ..` | The professions with a saved recipe list. A reagent is made only through a recipe of these that this character has learned, in a profession it still has. |
| `  not used, read by another game or addon version: ..` | These lists were saved before an update of the game or of LazyProf, so no reagent is made through them. Open each profession and run the command again. |
| `hidden: N (left out here as on the Profit tab; Show hidden brings them back)` | Only while recipes you have hidden are not shown. They have no row below. Press `Show hidden` on the Profit tab and run the command again to see their figures. |
| `not learned: listed N, needs a specialization N, currency setting off N, not confirmed N, not in the recipe data N` | Only with `Unlearned` on. `listed`: recipes of the game's list you have not learned. The others: why some of them were left out, and `not confirmed` counts those nothing shows to exist on WoW Forever (see "Recipes you have not learned" below). Those judged are the rest. |
| `no learned recipe known: ..` | LazyProf does not know what this character has learned, so there are no groups. Open the profession window and run the command again. |
| `cooldowns not known: ..` | The game has neither of the two calls that tell a recipe's cooldown (or the saved list does not say). A recipe with a cooldown then looks like any other, also as the maker of a reagent. |
| `prices: Auctionator=.. TSM=..; auction prices of today from Auctionator: A of the B reagents of these recipes that have an auction price` | Which price addons are there, and how many of the prices are of today. TSM does not say how old its prices are, so they are never counted as today's. `no price addon found`: nothing sold only at auction can be judged. |
| `items or names loading: N` | The game had not sent the data or the name of N items yet (an item without a name shows as `item 4304`). Run the command again in a moment. |
| `stock: bags only` | Bank or alts are asked for in the options, but only the bags count without Syndicator. |
| `pay at most: ..` and the three lines under it | How to read the figures (below). |
| `recipes that leave at least, at the prices shown: 0c N, 5s N, ..` | How many judged recipes leave that much a craft at those prices, which can be a day or two old. |
| `sell to auction: potential - ..` | With `auction` only: what the sale price does not say. |
| `sell to disenchant: an average over many crafts, after the 5% cut; one craft can bring much less or more` | With `disenchant` only: what the figures mean. |
| `left out: cannot be disenchanted N, bind when picked up N, not known yet N` | With `disenchant` only: recipes with nothing to disenchant; they stand in no group. `cannot be disenchanted`: no gear, or gear the game marks so. `bind when picked up`: this character has no Enchanting, so nobody else can disenchant it for you. `not known yet`: what the item disenchants into is not known (blue gear of item level 5 to 20, and items the game's data does not describe). `, under a copper N` follows when an item brings less than one copper at these prices. |
| `check against Auctionator: N items compared, N alike, usual ratio R` | With `disenchant` only. For each item whose materials all have an Auctionator price, LazyProf's sum before the cut (from Auctionator's prices alone, however old) is set beside Auctionator's own disenchant value. The ratio is Auctionator's figure divided by ours, the middle one of all: `0.95` means Auctionator takes the 5% cut off, `1.00` that it does not. `alike`: within 5% of that ratio, or no more than a copper off. Under it, up to 40 lines `<item>: ours X, Auctionator Y`, furthest first: our chances, or the prices Auctionator used, differ for that item. Two groups always stand there (seen 2026-12-28), because Auctionator uses the Classic table: blue gear of item level 56 and up (it adds a 0.5% chance of a Nexus Crystal) and epic gear of 61 and up (it counts 1-2 Nexus Crystals; on WoW Forever each gave one). `check against Auctionator: not available`: this Auctionator has no such figure to give. |

**The rows with `disenchant`** say `disenchants for X` in place of `sells for X`, the value of one craft
on average after the cut, and under the row one line per material:
`disenchants into: 75% 2-5 x Dream Dust at 12s (Auctionator, today)`, the chance, how many come out,
and the price that counts (yours first, then the auction price; three days old or more does not
count). A recipe with a material without a counting price is under `Cannot be judged`, with
`no price for <material>, which it disenchants into: scan the auction house`. The group titles
end in `, on average`.

**The four groups**

| Group | Meaning |
|-------|---------|
| `== Earns today (N) ==` | A craft leaves at least the amount asked for. The one that leaves most comes first. |
| `== Earns when prices fall (N) ==` | It would leave that amount if the auction prices were lower. The nearest comes first. |
| `== Cannot be judged (N) ==` | One reason per recipe and no figures: no price, an Auctionator price that is too old (3 days or more, or of unknown age; a TSM price has no known age, is used and says so), an item that cannot be bought and that you have too little of, data still loading, something that is not an item, a reagent you choose yourself, a craft that makes no item (an enchant), or nobody buys the result. |
| `== Never leaves 10s (N) ==` | What the merchant and unbuyable reagents cost leaves no room, whatever the auction house asks. |

A recipe you have not learned reads `<recipe> (not learned, <proof>)`, with how to get it on the
lines under it (the same texts as in the tab). The proof is `data` (the bundled recipe data
confirms it), `trainer` (a trainer you visited offered it), `stock` (you own its pattern) or
`auction` (the auction house has or had its pattern). A reagent made with a recipe you have not
learned says `(not learned)` after the maker's name. A recipe that is there for your shopping
order only is not written.

With `auction`, the first two titles add `auction sales are potential`, and in each group a recipe
whose sale price two sources disagree on comes last.

**A recipe and its reagents**

| Line | Meaning |
|------|---------|
| `<recipe>: costs C sells for S leaves A to B room +16%` | One craft. `B` is what is left at the prices listed under it, `A` what is left when every auction reagent costs its "buying all" figure. `room`: how much all auction prices together may rise; with a minus, how much they must fall. Reagents you own count at the same price, not as free. |
| `.. every reagent has a fixed price, nothing to pay at most` | All reagents come from merchants or cannot be bought. |
| `sells for S (Auctionator, 2 days old)` | With `auction`: where the auction price of the crafted item comes from and how old it is. S is that price after the cut. No source is named when the vendor's price counts. |
| `(if it does not sell: a vendor pays V, leaves A to B, and the auction deposit is lost)` | With `auction`: the sure outcome, which can be a loss: `A` when every auction reagent costs its "buying all" figure, `B` at the prices listed. One amount when there are no such figures. The deposit is not in them: its size is not known here. `(sold to a vendor: ..)` says why the vendor's price was counted instead of the auction price. |
| `  16 x <reagent> at 3s 50c (Auctionator, today) market \| pay at most .. \| have N` | Units a craft needs, the price used, where it comes from and how old it is, the three figures explained below, and how many you own. `fixed` instead of `market`: a merchant's price, with no figures. `sources disagree`: Auctionator and TSM are far apart. |
| `.., sources disagree on <reagents>: at the dearer price it leaves L` | At the end of the recipe's first line: for these reagents the higher of the two prices is above the one used. `L` is what a craft leaves when all of them cost the higher one. The groups and the order do not count it: check these reagents at the auction house before you buy. |
| `  2 x <reagent> cannot be bought, counted at the .. a vendor pays for it` | A bound reagent. Only what you own can be used. |
| `  makes 2 x <reagent> with <recipe>; or buy it for at most ..` | Making it is cheaper than buying it, or it has no price that counts. The reagents listed are those of making it. It is not made when making needs a bound reagent you have too few of. No "or buy it" when it is made at two costs, or bought in another place of the same recipe. |
| `  above pay at most: ..` | In "Earns when prices fall": the reagents that cost more than their "buying all" figure. |
| `  stock: enough for N crafts` | What you own covers N crafts with nothing to buy. |
| `  holds for N crafts only: ..` | A reagent that cannot be bought runs out after N crafts. |
| `  for N crafts: <reagent> need .. have .. to buy ..` | With `x<N>`: the totals, `to make ..` for a reagent you make. |
| `  You spend now: ..` | With `x<N>`: what the units still to buy cost at the prices above. `without <item>`: that one cannot be bought and is not in the sum. |
| `  left over: ..`, `  cannot be bought: ..` | With `x<N>`: made reagents not used up, and bound reagents you are short of. |
| `  the figures of a craft do not hold for N crafts: ..` | With `x<N>`: what you own of a reagent that cannot be bought does not last for N crafts. |
| `  reagents worth more than the craft: ..` | You own some of the reagents, and those of one craft would bring more at auction than the crafted item does, if they sell. |
| `  tags: ..` | `cooldown`; `makes 1-3` (the lowest number is counted); `nothing made is left over for crafts in multiples of N` (a made reagent comes several at a time; the cost of a craft counts only what it uses); `needs: Anvil` (a tool or place). |

**How to read "pay at most"**

- `buying all`: the figures of one recipe belong together. Buy every auction reagent at or under its
  figure and a craft leaves at least the amount asked for. Do not mix figures of two different days.
- `if only this one is missing`: the highest price for this reagent alone, with all others at the
  prices listed. Use it for one reagent, never for two at once.
- `never above, buying all`: when every auction reagent costs this much a craft leaves nothing; past it
  the craft loses money.
- `-` means there is no price worth paying.

**`== Book facts (to confirm in game) ==`** counts what the game said about the recipes of this
profession, learned or not:

| Line | Meaning |
|------|---------|
| `recipes with an output item` / `making several a craft` / `with a range` | Recipes that make an item, that make at least 2 a craft, and whose number varies. |
| `with a cooldown: N (calls: ..)` | Recipes with a cooldown, and whether the client had each of the two calls that tell (`?`: not noted when the book was read). The line under it names them, each with what told: `spell` (the spell's base cooldown), `recipe` (it was cooling down) or `charges`. A cooldown seen once stays noted: with the window open the recipes you know are asked again on every run. |
| `with a non-item reagent` | Recipes that need something that is not an item, such as a currency. |
| `Cured Thick Hide (10482) in the book` / `Wild Leather Leggings (10572): ..` | Two Leatherworking recipes to compare with the profession window. |
| `SECTION ERROR: profit: ..` | The report could not be made; the line says where it failed. Paste it. |
| `bound reagents met: <item id>=<bind type>, ..` | Reagents of the judged recipes that cannot be bought, with the bind type the client reports. |

### `/lp diag sales` - what you crafted, listed and sold

**When to use:** to see what LazyProf recorded of your crafts and auctions, or when the cost in an
item's tooltip looks wrong or a craft, purchase or sale is missing. WoW Forever only: on another
client the command prints one line and does nothing. It works anywhere, with every window closed.

**What is recorded:** each craft when it is finished; a listing when the game says the auction was
created (every auction of a row of single items with its own number, and the price with what the item
had cost you then); how an auction ended when the game says so (sold, expired or cancelled, with the
cancel fee); the list of your own auctions when the game shows it; a purchase, a sale with the crafts its
items came from, and an expired or cancelled auction when you **take the money or the item out of the
mail** (by hand, with "Open all" or with another addon). An auction that only stands in the mailbox is
not recorded yet. In doubt nothing is recorded: a missed mail is better than one counted twice. No name
of another player is kept.

| Line | Meaning |
|------|---------|
| `sales: N records since <date> (N days)` | All records of this account and the oldest day among them. At most 10000 are kept; the oldest go first. |
| `sales: nothing recorded yet.` | No craft, listing or mail was recorded so far. |
| `sales: The saved history is from a newer version ...`, `... has a version that cannot be read ...` | The save is left as it is: nothing is read from it or added to it. Update LazyProf. |
| `auction house: eu-pvp Horde` | The auction house of this character: region, ruleset, faction. Costs are kept for each one apart. `not known`: no cost is kept. |
| `== Items you crafted or put up (N) ==` | A line for each item; parts that are zero are left out. An item you only bought has no line. |
| `<name>: crafted 12, listed 12, sold 7 for 26g 60s (earned 1g 40s), expired 3, cancelled 2` | Numbers of items. `sold ... for`: what came in after the auction house's cut, without the deposit that came back. `earned`: that less what the items had cost; below zero it has a `-`. |
| `sold 1 for about ..` | The mail had no invoice that could be read, so a returned deposit may be in the amount. |
| `earned about ..` | An estimate is in the cost or in the amount. |
| `earned not known`, `.. not known for N sales` | What was sold had no recorded cost, for all of it or for N of the sales, which are then not in `earned`. |
| `an unknown number` | The game did not say how many. |
| `<name> (<auction house>): ..` | Records of a character at another auction house. |
| `  not sold or used yet, as far as recorded: 5, crafted for ..` | The items whose cost the tooltip still tells, and that cost. |
| `largest days left seen: sold 29.5, expired 29.9, cancelled not seen` | The most days a mail of each kind had left when you took it. It shows how long such a mail lives. |
| `listing not recorded (..)` | Something was put up, or an auction created, that no listing record tells of: `no sure answer came`, `the post could not be read`, `no post is known for it`, `more than one post waited`, `its post could not be read`. |
| `cancelled: auction 123, fee ..`, `expired: auction 123` | The game said that this auction of yours ended. `cancelled or run out: auction 123`: the game said "cancelled" and LazyProf did not see you cancel it; the game says that of an auction that ran out, too. `notice of a sale`, `of an expiry`, `of a removal`: the game's own message. |
| `own auctions seen: 3 up, 1 sold, 0 not recorded` | The list of your auctions as the game showed it. `not recorded`: auctions in it that no listing record names (also any with another status). `not read`: rows that could not be read. `not known when asked for`: the list came without the question for it being seen, so its moment is not known. |
| `== The last 40 records (oldest first) ==` | Each with its time. A craft tells what each material cost, and after `at that time:` what one craft was expected to cost (only in the order), what a vendor pays and the auction price of one item then. A run of crafts of one recipe is one record. |
| `mailbox this session: asked for N things, ...` | Stands first under the next heading when something was taken from mail of the auction house. A thing counts as taken only when the inbox shows it gone ("shown as taken"). "refused": the game answers so when a mail is asked for while it is still giving out another; the others are not lost for it. "still waiting" after the mailbox was closed: those were taken or refused without the game showing it, and are not in the history. |
| `== What the game said this session ... ==` | The last 80 casts, results, mails, posts, purchases, cancels, expiries and notices with their values, and for each whether it was recorded or why not. Not saved: gone after a `/reload`. |
| `cancelled, not asked for: 477 auctions that no record names, not recorded: ..` | Among those lines. The game also says "cancelled" of auctions that are not yours. One you did not cancel yourself is recorded only when a record names it, or as soon as one does; the others are counted in this one line, with the first and the last of them. |
| `removed from the history: 1301 cancelled auctions that no other record names` | Among those lines, once: such cancels were recorded before, and were taken out of the saved history at this login. |
| `SECTION ERROR: sales: ..` | The report could not be made; the line says where it failed. Paste it. |

**The tooltip of an item you crafted**

| Text | Meaning |
|------|---------|
| `LazyProf` | The title of the block, at the end of the tooltip. The rows under it have their text on the left and the figure on the right. |
| `Crafted for` `29g` | What the materials of one item cost you: what you paid at the auction house, as far as it is recorded, and a vendor's price for a vendor's goods. `28g 40s to 29g 12s`: the items you have left cost differently. |
| `Crafted for` `about ..` | For some materials nothing is recorded (gathered, or bought before LazyProf recorded): they count at their price at the time of the craft. |
| `List for at least (5% cut)` `30g 52s 64c` | The lowest price for one item that gives the cost of the dearest one back after the auction house's cut, rounded up to the copper. The deposit is not in it: it comes back with a sale. An item that binds when picked up has no such line: it cannot be listed. |
| `Crafted for` `not known (no price for Rune Thread)` | For at least one of the items left, a material had neither a recorded nor a known price. No price to list at is given then. |
| `Last crafted` `2026-12-25 18:20` | When you crafted the newest of the items left. Missing when it was crafted before LazyProf kept the time. |

**Known limits**

- Items crafted before this version have no line.
- What you sell to a vendor, trade, mail away or destroy is not noticed: it stays counted, and the
  tooltip keeps its lines.
- When several items at different costs are left, the oldest are taken to be sold or used first.
- As with every addon, a crash of the game loses what was recorded since the last `/reload` or logout.
- Going back to an older version of LazyProf after this one is not supported for the history.
- The history is in `LazyProf.lua` in SavedVariables, beside the settings. `/lp reset` leaves it
  alone; deleting that file deletes it too.

### The Profit tab

**When to use:** to see, inside the LazyProf window, which of your learned recipes earn, to work
out what a number of crafts costs and leaves, and to get the most to pay for each reagent. WoW
Forever only. It can also show recipes you have not learned (below). Cost, sale and profit of one craft are the ones `/lp diag profit` prints for the
same moment: if the two disagree, paste both.

**Where it shows:** always, for a profession the character has; there is no setting for it. Below
the profession's skill cap the window has three tabs: Crafts, Shopping and Profit. At the cap the
tabs are Profit and Shopping, with no Crafts tab: the window shows the tab you chose last, and
Profit where that was Crafts.

**The top row**

| Control | What it does |
|---------|--------------|
| `Sell to` | `Vendor`: the crafted item is sold to a vendor; that money is sure and drawn green. `Auction`: sold at the auction house after the cut; that money is potential, drawn blue, and every row also says what the craft leaves if it does not sell. `Disenchant`: the crafted item is disenchanted and its materials sold; drawn blue, and an average (see below). |
| `Min profit` | The amount one craft must leave. It filters the list and sets every max price. Three boxes: gold, silver, copper. What is written counts when the typing rests, without Enter; an empty box is 0. |
| `Unlearned` | On (lit, the default): recipes you have not learned are judged and listed too. Off: they go at once, and nothing is worked out for them. The choice is kept, for every profession. |
| `Show hidden` | Only while the profession has a recipe you have hidden (hover it: how many). On (lit): they stand in the list where their figures put them, faded. Off (always after a login or `/reload`): they are not there, and nothing is worked out for them, unless the shopping order has them. In a narrow window it says `Hidden`. |
| `Hide`, `Unhide` | At the bottom left of the chosen recipe. Hides that recipe, or puts it back. Kept for this character and profession until you change it, also when you learn the recipe. Hiding never changes the shopping order, and other recipes can still count on making a reagent with it. |

In a narrow window the words `per craft` and then the label `Sell to` give way (at the default width
the label `Sell to` is gone already), and at the narrowest the buttons `Unlearned` and `Show hidden`
go to a line of their own.

**`Sell to` `Disenchant`:** every figure is what the materials bring on average, after the 5% cut:
one craft can bring much less or much more. The list has `Cost`, `Disenchant` (on average), `Profit`
and `If sold` (what a craft would leave sold at auction instead, `-` without a counting listing).
Under the sums the block `Disenchants into` lists each material with its chance, how many come out
and its price; hover a row for about how many to expect from the number of crafts chosen, and click a
price to type your own. The boxes read `Disenchants for` (with `on average`) - `Reagents` = `Profit`.
A recipe whose materials have no counting price is under `N without a price`. Recipes with nothing to
disenchant are not listed: a line says `N recipes left out: nothing to disenchant.` (hover it for how
many for which reason), and the search finds them under `Cannot be disenchanted`, without figures.

**The list:** only the recipes that leave at least `Min profit` at today's prices, one row each with
what a craft costs, what it sells for and its profit. A recipe that would need cheaper reagents than
there are today is not shown. Click a column title to sort by it, again to turn the order around
(the arrow over the title shows the way). At `Auction` the columns are `Cost`, `AH price`, `If sold`
and `If unsold` (what the craft leaves). `AH price` is the auction house's price of ONE item, before
the cut, so it can be held against what other addons show; grey where a vendor pays more, `-`
without a listing or with one of three days ago or older. The first box of the chosen recipe counts
all crafts after the cut and repeats that price under it (`AH price each`). Click a row to choose the recipe. A recipe that is in your
order carries its number, such as `x50`.

`N without a price` under the list is a fold; click it to open or close it. It holds the recipes
without figures: mostly a price is missing or too old, but also a reagent that cannot be bought and
that you have too few of, or a crafted item no vendor buys. Hover a recipe: its tooltip names the
reason.

| Grey line | Meaning |
|-----------|---------|
| `Nothing leaves 1g at today's prices. The most is 16s 3c: Wild Leather Leggings.` | No recipe reaches your `Min profit` now; the second part names the one that comes closest and what it leaves (left out when every recipe loses money). At auction it says `, even if it sells`. At `Min profit` 0 it reads `Nothing earns at today's prices.` |
| `N prices of your own count` | Prices you typed yourself are used instead of the auction house's. `Clear` forgets those counted here, also on what a reagent is made from: one that is too high can keep a recipe off the list. |
| `Looking at recipes you have not learned ...` | They are still being judged, over the next frames. Your own recipes are already there. |
| `Every recipe here is hidden.` | You have hidden all there is to list: press `Show hidden`. |
| `N hidden recipes have this in their name.` | Your search also fits recipes you have hidden. Press `Show hidden` to see them. |
| `N hidden recipes are not learned: switch on Unlearned to see them.` | `Show hidden` is on, `Unlearned` is off. |
| `N recipes left out: not confirmed on WoW Forever.` | Only with `Unlearned` on. They are in the recipe data, but nothing shows they exist here. Hover it: they appear once a trainer offers them, their pattern is seen at the auction house, or the recipe data confirms them. |
| `N items are still loading; their recipes follow.` | The game has not sent the data of some items yet. |
| `No recipe can be judged.` | Every recipe is in `without a price`. Open the fold and hover a recipe for its reason; a scan of the auction house mends missing and old auction prices, not the other reasons. |

**Recipes you have not learned** stand in the same list with a grey name; icon and figures keep their
colours. They are judged as if you knew them, sorted and filtered like yours, and their
tooltip says `Not learned` with how to get it. One is listed when all of this holds: the recipe data
has it, no specialization you lack keeps it from you, a recipe sold only for a currency counts only
with "Include recipes bought with currency" on (or when you own its pattern or it is at the auction
house), and something shows it exists on WoW Forever: the recipe data, a trainer you visited offering
it (a trainer's offer proves no recipe whose name another recipe of the profession shares), its
pattern in your stock, or a price of its pattern at the auction house, of any age. A recipe in your
shopping order is judged whatever the settings; one taken only for that is not in the list.

- With the profession's recipes never read on this character there are none: open its window once.
  A recipe you learn while the profession window is closed stays grey until you open it.
- A recipe not learned that the bundled data marks as a long-cooldown one is never used to make a
  reagent.
- A grey recipe can make a reagent for another (also one of yours). The other one then has the orange
  mark and the note `Learn <maker> first, or buy it ready.`; `Learn <maker> first: bought ready it
  leaves less than your Min profit.`; or `Learn <maker> first.` when there is no price to buy it at.
- While they are judged, the list keeps the height it had, so the panel does not move under the mouse.

**Find a recipe:** the box over the names shows, as you type, only recipes with that text in their
name; upper and lower case are the same. It finds every recipe you know, and the grey ones: those that do not leave
your `Min profit` stand under a line that says so. You can look at one of them, but not add it, and
it shows no max prices, for they would be under today's prices; its note says what it leaves. The
`x` or Escape brings the whole list back.

The list is as tall as its rows, up to what the chosen recipe under it needs, and scrolls beyond
that. So the chosen recipe moves when the fold opens or `Min profit` changes, not when you choose
another recipe, change the number or switch between `Buy` and `Make`.

**The chosen recipe** stands under the list. When it no longer leaves `Min profit` the first one of the
list is chosen instead; one in your order stays, with the max prices it was added with.

- A recipe you have not learned has its name grey and, under it, how to get it: your pattern (bags,
  bank, mail, alt), its price at the auction house or a vendor (with the age of an older auction
  price), a trainer and fee (`fee not known` when nobody recorded it), a reputation, a quest or a
  drop, or `Where it comes from is not known yet.` At most two ways, the second after `Or: `, then
  `Needs <profession> <skill> (you have <skill>).` when your skill is too low. `Paid back after N
  crafts.` is the gold to learn divided by the profit one craft leaves with the ways shown. It is
  missing when either is not known, when there is nothing to pay (you own the pattern) and when a
  craft leaves no profit. A recipe that comes with the profession says so. A maker you have not learned adds a line of its own.

- The number of crafts: type it, or use `-` and `+`. When the recipe makes a reagent in batches,
  the buttons step by whole batches.
- Three boxes: what the crafts sell for, minus the reagents, equals the profit. The reagents are the
  units the crafts use, at the prices of now, also those you own. Of a reagent that is made several
  at a time each craft pays for the units it uses, so 5 crafts leave 5 times what the list says of
  one. Under the reagents: `to buy`, what the units you lack cost at the prices of now. It is for
  whole crafts of what you make: when units will be left over, a note says so (`1 Cured Rugged Hide
  left over`), and what you buy for them is in `to buy`, not in the reagents or the profit. Under
  the profit:
  `at max prices`, what is left when every unit is bought at its max price; at auction instead
  `unsold`, what is left when the crafts go to a vendor. A box reads `-` when a
  price is missing: a sum is never shown smaller than it is.
- The reagent table: `Have` (bags, and with Syndicator the bank, mail and alts; hover it),
  `Buy` (the units still to get; when you have them all, the units needed with a tick), `Price` and `Max price`, both per unit. Under `Price`
  stands the time of the last price update, such as `22 Dec 23:50`.
- A reagent you can buy or make has a switch after its name, `Buy` / `Make`; the lighter part is
  the way in use, a click on the other part changes it. On `Make` the `Buy` column says `make N`
  (the number with a tick when nothing is left to make), and its materials stand under it with their own prices and
  max prices; its own price is then grey. When buying it ready-made would also leave `Min profit`, its
  max stands beside it in a darker gold; when it costs more than that, there is a `-`. On
  `Buy` the materials go. When the name has too little room,
  the switch stands under it.
- Under the price of such a reagent stands what making one costs, such as `make 8s 69c`: its
  materials at their prices of now, added up. It is green when that is less than the price above
  it, and stays there on either way. Hover the price for what goes into one. When the price above
  is from an older day it is orange, with the day in the same tooltip.
- `Add N to Shopping` puts the recipe with this number into your order.

**Max price:** the most to pay for one unit so that a craft still leaves `Min profit` when every
reagent you buy costs its max price at the same time. So it is today's price or more, never less:
buy up to it. (Only a recipe already in your order, or a reagent you switched to its dearer way, can
show a max under today's price, in red.) It is rounded down, and it does not depend
on the materials of a way you are not using. `vendor` stands for a reagent with a fixed vendor
price, `-` where there is none, as for a reagent that cannot be bought. A price above its max is
drawn red while you still have some of it to buy.

**A price of your own:** a `Price` in a box can be typed: click it, enter an amount such as `4s
50c`, press Enter. The box then has a gold border and `yours` under it. Empty text clears it; `0`
and text that is no amount are refused with a red line. Your price is kept per auction house and
counts only for buying that reagent: never as a sale price, and a vendor's fixed price still wins
over it.

A price without a box cannot be typed: a vendor's fixed price, a reagent that cannot be bought
(`-`), or an item still `loading`. When no price at all has a box, LazyProf does not know yet which
auction house your prices belong to: visit the auction house once.

**Shift-click links an item** (every tab, the order and the panels): a recipe gives the item it
makes, a recipe still to learn on the Shopping tab gives its pattern. It does what a shift-click on
an item in your bags does: with a chat line open the link goes there; with the auction house open on
its Buy tab the name goes into the search box (press Search). On a tab another addon adds to the
auction house, click into that addon's search box first. Nothing happens when neither is open, or
for the first click on an item whose data the game has not loaded yet. An enchant has no item.

**The order (Shopping tab):** the recipes you added, each with its number, `-`, `+` and `Remove`,
the three boxes for all of them together, under each recipe the table of its own materials, and at
the end `Materials in total`, one table for the whole order. The tab's label counts the recipes:
`Shopping (2)`. A click on a recipe's name folds its materials away until you log out; the total
counts them all the same.

- **A recipe's materials:** `for 1` and `for 50` say what one craft and all of its crafts take.
  What you own is not taken off here. `Buy` / `Make` stands after the name of what you can get
  either way; on `Make` its own materials are listed under it. Every recipe has
  its own choice: one can buy what another one makes, and the total then lists both.
- **Materials in total:** every material once, added up over all recipes, and it follows each
  switch and number at once. What you only make stands after the rest, a material before what is
  made from it: the order to craft in. What one recipe buys and another makes stays among the
  bought goods, with `make N` in To do. `Need` is the full number, also when you own enough (hover
  it for how many each recipe gets); `Have` is what you own, as far as your stock settings count it.
  In a narrow window a name without the room for its longest word stands above its figures.
  The materials of what you make are counted for the units still to make only, so they can be fewer
  than in the recipes' tables. Prices of your own are typed here; a row you only make has no price.
- **To do** says what is left, in this order: `buy 15`; `missing 5` (orange: it cannot be bought
  and you do not own it); `bank 3`, `mail 2`, `guild bank 4`, `alt 5`, `your auctions 2` (yours, but
  not in your bags: what is in the bags counts first, then these places, the alt with the most
  first); `make 4` (yourself). The first step is in the cell and the second under it, ` ...` when
  there are more; hover the cell to read them all. A single step can have a small line under it: the
  alt's name, or the number of crafts when one craft gives several (that is the number to type in
  the profession window). **A tick means that every unit needed is in your bags**, never anything
  else. The game crafts only with what is in your bags. Without Syndicator only your bags are
  counted, so nothing is ever to be fetched.
- Under a recipe's name stands what one item of it costs to make at today's prices, the way the
  order makes it, and what it sells for: `Each: cost 73s 50c, AH price 1g 44s 50c` (before the cut),
  or `vendor pays` for a recipe added with `Sell to` on `Vendor`. Where a vendor pays more than the
  auction house it says both; the boxes then count the vendor. A recipe added with `Sell to` on
  `Disenchant` has the tag `Disenchant` and reads `Each: cost 1g 85s, disenchants for 2g 40s`, on
  average after the cut; with a material without a counting price, an orange line says which instead.
  Over an order with such a recipe the first box reads `Sells for`, in blue, with `on average` when
  every recipe is to be disenchanted.
- **A red line `Loses 30g 84s 80c at today's prices, even if it sells. Blue Dragonscale costs 34s 79c,
  your max price is 9s 42c.`** stands under a recipe that sells for less than its materials cost now.
  It is judged alone, with its number of crafts and its own `Buy` / `Make` choices, and what you own
  counts at its price too, not as free. `at the last known prices` stands there instead of `at
  today's prices` when an auction price that counts is of an earlier day, or its day is not known
  (`TSM`). A sale at auction counts after the 5% cut, so a recipe listed a little above its cost can
  lose: hover the line, it says so. The material named is the one that adds most to the loss by being above the max price
  this recipe was added with (in the total a lower one of another recipe can stand); none is named
  when all are at or under it. `(your own price)` follows a price you typed.
  A recipe to disenchant ends its loss with `..., on average.` in place of `..., even if it sells.`
  `..., sold to a vendor`: the recipe was added for the auction house, but no listing counts there
  (none, too old, or a vendor pays more). A recipe that earns less than your `Min profit` has no such
  line, nor one with an orange line. With more than one recipe in the order, `1 recipe loses 30g 84s 80c`
  under the profit adds up the losses; it is there also when the boxes show `-`. Nothing is removed or
  changed by it.
- The max prices of a recipe are fixed when you add it. New prices move `Price`, the reagents'
  cost and the profit, never a max price or `at max prices`.
- A reagent two recipes share shows the lower of their max prices; hover it for the recipe that
  sets it.
- `Update max prices` under a recipe takes the max prices that fit the prices known now and your
  `Min profit` of now. Hover it for each new max price beside the old one. It fetches no prices, keeps
  the number, `Buy` / `Make` and the way the recipe is sold, and shows only when something would
  change and the recipe still leaves your `Min profit`. With another recipe in the order that has a
  lower max price for the same reagent, the total goes on showing the lower one.
- Back on the Profit tab the button of such a recipe reads `In Shopping`, `Set to N` after you
  changed the number, or `Sell at auction` / `Sell to a vendor` / `Disenchant` when the tab sells
  another way than the recipe was added with; that changes the way it is sold and takes new max prices
  with it.
- A recipe you have not learned keeps its grey name in the order, with `Learn first: ...` under
  `Each:`; a maker you have not learned gets `Learn first: <maker>, ...`, but only when crafts of it
  are left to do after your stock. That line tells the cheapest way with a known price, the one the
  note under the reagents box counts: `plus learning 3g 20s`, or `plus learning` without an amount
  when a cost is not known. Each recipe to learn is counted once and it is not in the sums. All of it
  goes once the recipe is learned.
- Every craft of a recipe in the order takes one off its number, also with the windows closed, and
  `12 of 50 made` stands under it. Everything shown is for what is left. `All 50 made`: that recipe is
  in no sum any more and stays until you press `Remove`. Changing the number changes what is left,
  never what was made. An item that is both sold and a material in the same order counts for the
  recipe that sells it.
- Below the skill cap the Shopping tab has a switch, `Leveling` / `Profit order`. At the cap it
  shows the order; an empty order says `Nothing here yet. Add a recipe on the Profit tab.`
- At a vendor, the merchant panel offers the order's vendor reagents while the order is the list
  shown last on the Shopping tab. An item whose vendor price is above its max is left out.

**Notes you may see**

| Text | Meaning |
|------|---------|
| `only N crafts: <reagent> cannot be bought` | The recipe needs a reagent that cannot be bought and your stock covers N crafts. Above N no sum is shown. |
| `recipe changed: update it in Shopping` (Profit tab), `recipe changed: update max prices` (order), or `recipe changed` and why there are no new max prices to take | The game's recipe no longer matches the saved one (a patch, or a reagent's own recipe now has a cooldown). The order shows no sum, and the merchant panel buys nothing for it, until you update. When it leaves `Min profit` only the way the Profit tab sells and not the way it is sold in the order, the update is on the Profit tab: `Sell at auction`, `Sell to a vendor` or `Disenchant`. `recipe changed: remove it in Shopping to add it again` stands for one that is all made: its row there has nothing to update. |
| `open <Profession> once to check ...` | A reagent is made with another profession whose recipe list was not read since a game update. Open that profession's window once; the sums come back with the same max prices. Until then both tabs show the saved max prices and no sum, and there is no `Update max prices`. |
| `no price`, `no auction price`, `no price for <reagent>` | Nobody charges a price LazyProf knows: scan the auction house or type a price of your own. |
| `too old` | The listing is older than LazyProf counts; its date stands small under the price. |
| `prices disagree` | Two price sources are far apart for the crafted item (Auction only). |
| `under Min profit at today's prices` | A recipe in your order that would not leave `Min profit` if you bought at the prices of now. Its max prices stay as added, and there is no `Update max prices` in Shopping. |

**Figures that change by themselves:** the tab judges again when your bags change, when
Auctionator has new prices (also while the auction house is open; TSM's count when it closes),
after a merchant visit that records a price this character pays that differs from the one kept,
after a trainer visit, when you learn a recipe, switch `Unlearned` or the currency setting,
when item data that was still loading arrives, when you set or clear a price of your own, and
when you change `Sell to` or `Min profit`. The first `Show hidden` judges the hidden recipes alone. Choosing a recipe, sorting, a fold, `Hide`, `Unhide`, the number of crafts,
a `Buy` / `Make` switch and everything in the order only redraw.

**The time of a judgement:** with "UI Updates" on under Debug, `/lp log` has a line
`profit tab: judged N recipes in M ms` for each judgement. Recipes you have not learned follow over the next
frames; when they are done a second line adds `K more in J slices, longest L ms, put together in P ms`
(P: grouping all of them into one result; the redraw after it is in none of the figures). A recipe
you click before its turn is judged at once: it counts among the K, its time in no figure.

What there is to buy and to make is counted in whole crafts of a made reagent, such as a bolt of
cloth, wherever the recipe uses it, also at two places of one recipe. The cost and the profit count
only the units the crafts use.

### The Profit tab is missing

- The client is not WoW Forever: the tab is not built there.
- The tab shows a line asking you to open the profession once: no list of its recipes is saved
  yet. Open the profession window once.
- In the planning view of a profession that has never been read, the same line shows. Open the
  profession window once.
- LazyProf was just updated and the tab is still missing: quit and start the game again. `/reload`
  does not load files added by an update.
- Still nothing: the tab is only for a profession your character has.

### The History tab

**When to use:** a figure on the History tab looks wrong, reads "not known", or an item you sold is
missing. WoW Forever only. It shows what was recorded and nothing else; `/lp diag sales` prints the
records behind it.

**What it shows:** the items you crafted and put up for sale at this character's auction house, of all
your characters. An item that was only crafted, or only sold to a vendor, has no line. **Sales to a
vendor are not recorded.** Everything recorded counts: there is no period to choose. The account keeps at
most 10,000 records; the oldest are dropped first, and the line at the bottom says how many there are
and since when. Records that cannot be placed (no auction house, no item, no date, a listing that is not
known, or that does not say how many auctions it was) are counted there.

**The boxes:** "Sold for" is what the sales brought after the 5% cut. "Spent" is what the sold items had
cost you ("crafting") and the deposits of auctions that came back, with cancel fees ("deposits lost").
"Earned" is the first less the second. They cover only the sales whose cost is known; a line under them
says how many sales have no known cost. A deposit of a sold auction is no cost: it comes back with the
money.

**The list:** Item, Sold, Usual price (the middle of your sale prices of one item, before the cut), Came
back (expired or cancelled), Earned. Click a title to sort, again to turn the order. Only a loss is red.

**The layout:** three blocks: all sales (the boxes), the list of items, and the chosen item with a gold
edge. A chosen item shows, from the top: its name, its counts side by side, the marks, its figures and,
under them, the table chosen by the tabs on its edge.

**The counts:** "Crafted", "Listed", "Listed now", "Sold", "Came back" and "Have now", in this order.
"Listed now" is there only while something is listed. The small line under "Sold" says since when and
about how many a week. "Listed now" and "as far as recorded" mean what the record holds, not a fresh look
at the auction house; "Listed" with `-` and "not recorded" means no listing of the item is known. "Have
now" is your bags, bank, mail and alts without what is at auction, with Syndicator; else "(bags only)".

**The figures:** "Earned", "Sold for", "Crafted for", "Came back" and "A sale took", in this order.
"Earned" is larger unless it reads "not known", and is there once something has sold or come back. "Sold
for" and "A sale took" need a sale, "Came back" a return; "Crafted for" is always there.

**The tables:** "Listings" (one row an auction), "Crafts" (one row for each time you crafted), "Materials
for one" (what one item took on average).

**Colours:** in "What came of it" green is sold, also a stack sold in parts and one with a part sold and
the rest come back. Blue is still listed, also with a part sold ("1 sold, listed until .."). Tan is came
back (expired or cancelled), and an orange "under cost" behind a result is the mark below. Grey is only
for what is not known: "not known", "?", and a result (or the rest of a stack) not read yet. "Earned" in
the chosen item and in the boxes is green above zero and red for a loss. What is said beside a figure (notes, lines under a row) is in a
sand colour.

**Exact, "about", "not known":** a figure is exact, says "about", or says "not known". "about" means the
figure can be off: an estimate is in it, something is left out of it, or the record allows more than
one reading. "not known" means the record cannot settle it. In a chosen item, most reasons are on the
hover of the figure or the count, in the small line under it, or on a line under a row; the list and the
boxes have no hover for them.

`about` on **Earned** (box, list and item) has any of these causes, not only an estimated material:

| What the tab says | Why Earned reads "about" |
|---|---|
| "An estimate is in the cost: a material had no recorded purchase and counts at that day's auction price." | Gathered, or bought before LazyProf recorded. |
| "A sale's mail had no invoice: its deposit can be in what it brought." | The money is known, the split is not. |
| "The deposits lost can be some coppers off." | Only shares of a row's deposit are known; or a stack sold in parts, a row was not created whole, or the money of a sale can be of an auction that was not recorded. |
| "without 1 lost deposit that is not known" (or "... lost deposits that are not known") | It is left out of the figure. |
| "without 1 cancel fee that is not known" (or "... cancel fees that are not known") | It is left out of the figure. |
| "without 2 sales for .. whose cost is not known"; on the hover "A sale counts only when it is known what all its units had cost." | Those sales are left out. In the boxes: "and 2 sales for .. whose cost is not known". |
| "Returned mails can be one auction or several." | How many came back is not certain. |
| "A returned mail can be of an auction that is not counted here." | The game said that one auction ended, and a returned mail fits that one and another auction, without a result or not recorded: one or two came back. |

Under the boxes, "without 2 lost deposits not known" and "without 1 cancel fee not known" name what is
left out.

| What else you see | Why |
|---|---|
| `about` on Sold for (item), Usual price, or the Sold for box | A sale's mail had no invoice. The hover of Sold for says "2 sales had no invoice that says the price and how many." |
| `about` on Came back | Returned mails can be one auction or several, or one can be of an auction that is not counted. |
| `about` on the Spent box or deposits lost | An estimate is in the crafting cost, or the deposits lost can be some coppers off or miss an auction that is not counted. |
| `about` on Crafted for | An estimate is in the cost, or some crafts have no known cost and are left out ("without 2 crafts whose cost is not known"). |
| `about` in Crafts, Materials for one or "What you had then cost about up to .." | An estimate is in that cost, or in the craft it comes from: the record does not say in which material. In Crafts the line under the row says so; with no cost for the craft, the largest material reads "about" too. |
| `about` before a time, or "about 3 a week" | A rounded time or rate, not an estimate of money. |
| `not known` for Usual price | "The mails of these sales had no invoice that says the price and how many." |
| `not known` for A sale took | "The game did not say when it sold, or it is not known which listing it was." With "known for 2 of 5" under a time, the other three are like that. |
| `not known` for Crafted for or a cost; "no price for .." | A material had no recorded purchase and no price. "no price for a reagent": the record does not say which. |
| `not known` in Paid each or Cost (Materials for one) | A craft that took this material has no recorded cost for it. The hover of its "Crafted for" row names the missing price. |
| `not known` for Earned | There are sales and none has a known cost, or all there is to count are lost deposits that are not known. |
| "and an unknown number" under "Sold", `3+` in the list | A mail did not say how many were sold. |
| "deposits lost not known", "1 not known", "1 cancel fee not known" under Came back | See the next three rows; a cancel fee is not known when the game did not say it. |
| "Which listing came back is not known, so neither is its deposit." | More than one listing fits an expired or returned item, or none that was recorded. |
| "The deposit of a listing that came back was not recorded." | The game gave no deposit when it was posted, or it was put up before LazyProf recorded your auctions. |
| "How much of its deposit a stack that came back had left is not known." | Part of a stack had sold, or can have, and it is not known what of the deposit went with it. |
| `listed at: not known` | Not every returned auction's price is known. |
| "The price of a listing that came back is not known: it was not recorded, or more than one fits." | The hover of Came back, beside the reasons above for a deposit. |
| On a listing's hover, "No mail with its money is recorded: it was not taken yet, or LazyProf did not see it." | Take the money from the mail of the character that listed it. When it was taken already, the game did not show LazyProf that the mail was emptied: see the line `mailbox this session` of `/lp diag sales`. |
| "Which mail was its money is not known." | The money is not taken yet for one of several like auctions. |
| "What it earned is not known: its mail can be that of another auction." | Mails of like auctions can have changed places, or the mail fits an auction without a result or one that was not recorded. |
| "What it earned is not known: its cost is not known." | The crafts it came from have no full cost, or what it brought was not read. |
| "Deposit not known", `not known` in Price each or When, `?` in Units | It was not recorded or the game did not say it; `?` also when mails of like auctions can have changed places. |
| Result `ended .., result not read yet` | The auction is over and nothing was read of it: open the mailbox on the character that listed it. |
| Result `ended .., result not known` | It may be one of the auctions of this item whose listing is not known, or a mail that stands with another auction can be its own. |
| Result `sold, all or a part` | A stack sold, and which of several mails with different numbers is its own is not known. |
| "Which listing it was is not known" on a row | It was not recorded, or more than one fits. |
| `What these took is not recorded.` | The crafts counted here do not record their materials. |

The totals of an item and of the boxes can be exact while one row is not: a sale that is counted can
still say on its row that its own mail, or what it earned, is not known.

**Why a failed auction's price can read "not known":** a mail carries no auction number. An expired or
returned item is tied to its listing only when the records allow one answer: the game gave the auction's
number (it does when you cancel, and when an auction runs out while you are online), or only one
listing can fit.
The days a mail has left tell when the auction ended (such a mail lives 30 days), but not for goods that
stack: a mail of their sale always comes with all its days left. Records made before this version
hold one auction number for a whole row and nothing of how auctions ended: what sold, for how much and what it
cost is shown, while which listing came back, and so its price and deposit, can be "not known".

**The two marks** are the only judgement the tab makes:
- "under cost" on a listing: its price for one item was under what gives back the cost of the dearest
  crafted item you had then, after the 5% cut (the figure of the tooltip's "List for at least").
- "over max" on a purchase, under the material in "Materials for one": you paid more for one than the
  max price of your shopping order at that moment. No order, no max, no mark.

Both are also counted on a line of their own under the item's counts, in orange ("N listed under cost",
"N purchases over max").

### Adding a new diagnostic

`/lp diag` is meant to grow. To add `/lp diag <topic>`: add an `elseif cmd == "diag <topic>"`
branch in `LazyProf:SlashCommand` (Core/Init.lua), write a `RunXxxDiagnostic` that
collects lines into a table, and finish with `self:ShowDiagnosticOutput(table.concat(out, "\n"))`
- `ShowDiagnosticOutput` is the shared copyable-popup primitive. Keep diagnostics
read-only (no `Show`/`Hide`/`SetAttribute`), so they are safe to run any time, including
in combat-adjacent situations. Document the new topic's output lines in this section.
Lines that read the profession window or other client APIs belong in the client
adapter (`Core/Client/Classic.lua` for Classic clients, `Core/Client/Forever.lua` for
WoW Forever, `Core/Client/ForeverTrade.lua` for what the history listens to there): `/lp diag learned` gets its lines from `LazyProf.Client:RunDiagnostic(lines)`,
`/lp diag merchant` from `Client:RunMerchantDiagnostic(lines)`, `/lp diag trainer` from
`Client:RunTrainerDiagnostic(lines)` and `/lp diag stock` from `Client:RunStockDiagnostic(lines)`,
so each client family reports what its own API sees.

---

## Capturing Debug Logs

### Step-by-Step

1. **Enable debug mode:**
   - Open `/lp` settings, Debug page
   - Check "Enable debug messages"
   - Enable specific categories you want to capture

2. **Reproduce the issue** - do whatever triggers the problem

3. **Open log window:**
   ```
   /lp log
   ```

4. **Filter by category** (optional) - use the dropdown to show only relevant messages:
   - `Pathfinder Scoring` - recipe scoring loops, candidate comparisons (verbose)
   - `Pathfinder Core` - path calculation start/end, summaries
   - `UI Updates` - window/panel state, visibility changes
   - `Professions` - profession registration, detection
   - `Pricing` - price provider selection, lookups
   - `Arrow` - arrow positioning, strategy changes

5. **Copy logs:**
   - Click **"Copy Filtered"** - copies only messages matching current filter
   - Click **"Copy All"** - copies everything

6. **Include in bug report** - share the copied logs

### What to Include When Reporting Issues

```
1. LazyProf version (shown on /reload or in addon list)
2. What you expected to happen
3. What actually happened
4. Debug logs (filtered to relevant category)
5. Any error messages from BugGrabber
```

---

## Checking for Lua Errors

LazyProf uses BugGrabber to capture Lua errors. Errors don't always show in chat.

### In-Game

If you have BugSack installed:
```
/bugsack
```

### From SavedVariables File

```bash
cat "/Volumes/kaldown/battlenet/world of warcraft/_anniversary_/WTF/Account/KALDOWN/SavedVariables/!BugGrabber.lua"
```

Or search for LazyProf-specific errors:
```bash
grep -A 5 "LazyProf" "/Volumes/kaldown/battlenet/world of warcraft/_anniversary_/WTF/Account/KALDOWN/SavedVariables/!BugGrabber.lua"
```

---

## Extracting Debug Data

### SavedVariables (Database State)

View current LazyProf database:
```bash
cat "/Volumes/kaldown/battlenet/world of warcraft/_anniversary_/WTF/Account/KALDOWN/SavedVariables/LazyProf.lua"
```

### CraftLib Data Check

Verify CraftLib is loaded and has profession data:
```
/run print(CraftLib and "CraftLib loaded" or "CraftLib NOT loaded")
/run local p = CraftLib:GetProfessions(); for k in pairs(p) do print(k) end
```

---

## Common Issues

### Arrow Not Showing

**Symptoms:** Open profession window but no arrow appears

**Check:**
1. Is debug showing arrow messages?
   - Enable debug mode, enable "Arrow" category
   - Open profession window
   - Check `/lp log` for `[Arrow]` messages

2. Is a valid path calculated?
   ```
   /lp log
   ```
   Look for `[Pathfinder Core]` messages showing path steps

3. Is the profession supported?
   - LazyProf requires CraftLib to have data for the profession
   - Check CraftLib version matches LazyProf requirements

4. Is the next recipe still to learn?
   - When the profession window hides unlearned recipes, the arrow has no row to point at
     until you learn it; the craft on the Crafts tab says so, under what it uses.

### LazyProf Window Not Showing

**Symptoms:** Open a profession window but no LazyProf window appears beside it

**Check:**
1. Is "Open with the profession window" on? (Settings, Display.) When off, the arrow still
   works and the window opens only from the minimap button, the addon compartment or
   `/lp browse`.
2. Did you close it? A closed window stays closed until the profession window is opened
   again.
3. Is it off screen or tiny? `/lp resetpanels` puts it back beside the profession window at
   its default size.
4. Are you in combat? The window hides in combat and returns afterwards.
5. Is a planning view open? Planning opened from the minimap button stays until you close it
   (close button or Escape); the docked view comes back the next time the profession window
   is opened.

### LazyProf Window Closes With the Profession Window

That is the default. Turn on "Keep it open when the profession window closes" (Settings,
Display; it needs "Open with the profession window"). The window then stays where it was, with
the same tab, recipe and order. Drag it and it goes to that place the next time. Escape closes it
together with every other window (the profession window, the auction house), and so does its own
close button; a loading screen does not. The game also closes it together with its own
windows when you hide the interface, open the game menu or the settings, die, or lose control
of your character. To keep it, close the profession window with that
window's own close button. Opening a profession puts it back beside the profession window; a
window you closed yourself stays closed.

### Empty Leveling Path

**Symptoms:** The window shows no steps, only a gap, or a "No recipe data" line

**Check:**
1. Is CraftLib loaded?
   ```
   /run print(CraftLib and "CraftLib: " .. (CraftLib.version or "?") or "NOT LOADED")
   ```

2. Does CraftLib have data for this profession?
   ```
   /run local r = CraftLib:GetRecipes("engineering"); print(r and #r .. " recipes" or "no data")
   ```
   Replace "engineering" with your profession key.

3. Check pathfinder debug:
   - Enable "Pathfinder Core" and "Pathfinder Scoring" categories
   - Open profession window
   - Review `/lp log` for why no candidates were found

### Wrong Recipe Recommended

**Symptoms:** Arrow points to a recipe that seems suboptimal

**Check:**
1. Enable "Pathfinder Scoring" debug category
2. Open profession window to trigger calculation
3. Review `/lp log` for scoring details:
   - Look for `=== Scoring candidates at skill X ===`
   - Compare costs and expected skillups
   - Check if recipe acquisition cost is a factor

4. Verify pricing:
   - `/lp diag prices` lists every reagent price of the path and where it came from
   - A reagent with no vendor or auction price has no price: recipes that need it are not
     ranked on a guess; the stretch they would cover is shown as uncovered (`gap ...` lines)

5. Under Cheapest the recipe is not chosen by reagent cost alone: what the craft sells
   for and what you own count too. See "My Path Changed Although Nothing Looks Different".

### My Path Changed Although Nothing Looks Different

**Symptoms:** The Crafts tab lists other recipes than before, with the same skill and target

Under the Cheapest strategy four things decide the route besides the reagent prices:

1. **What the crafts sell for.** Recipes whose reagents all have a real price (a vendor's
   or an auction addon's) are ranked by what a craft costs after what it sells for. The
   "Selling" mode (More options; "Count what crafts sell for" in the settings), a changed
   auction price of a crafted item, or sale values that arrived after the first calculation
   can move the route.
2. **Your stock.** Reagents you own count when the route is chosen, against whole runs of
   a recipe: your bags, and with Syndicator your bank, mail, auctions and alts (the guild
   bank if it is turned on). A bag change alone never plans again; the route is planned
   again when the profession window opens, your skill changes, you change the target, the
   strategy, a recipe or a setting, item data arrives, you close the auction house, or a
   merchant shows a vendor price LazyProf had not seen (with the profession window open).
3. **The candidate routes.** Each calculation plans up to six routes and keeps the one you
   pay least for: `market` (market prices, nothing owned), `sale` (ranked with sale value),
   `stock` (as `sale`, with your stock), `search` and `searchstock` (searched over the
   whole way to your target, without and with your stock: the recipe can change at every
   skill point, and one with a fee is taken when it pays off later) and `previous` (the
   plan you already follow). At a skill-up the searched route is carried on, without a new
   search, as long as nothing it was found from has changed.
4. **The remembered route.** The route kept last is remembered per character and
   profession and carried on from your current skill, so a plan you bought the reagents
   for does not change over small differences. It is given up when it costs more than the
   `market` route, or when another route is cheaper by more than 5% of what the `market`
   route costs with nothing owned. It is only planned while you own a reagent that some
   usable recipe takes. "Use" and "Reset" on a recipe forget what was remembered for that
   skill range. Fastest and "Plan from skill 1" neither use nor change it.

**Check:** run `/lp diag prices` with the profession window open. The `route: kept=...`
line names the route that was kept, and each `candidate ...` line says what that route would
cost you (`spend`, `sale`, `net`). `sale values:` says how many recipes have a sale value
and how many are still waiting for item data. Paste the whole output into a bug report if
the kept route is not the one with the lowest `net` (within the `keep margin` for
`previous`; a candidate marked `not eligible` cannot be kept).

### "Back from selling" Says "still loading"

**Symptoms:** The "Back from selling" box ends with "still loading", or shows
`0c` at first

What a crafted item sells for to a vendor comes from the game's item data. Until the client
has delivered it for every crafted item the path could use, the line shows the amount known
so far and its note ends with "still loading". Nothing needs to be done:

1. When the data arrives, the path is planned again by itself and the note goes.
2. An item whose data does not arrive stops counting as loading 20 seconds after it was
   first asked for, and counts as selling for nothing unless its data arrives after all;
   the window is redrawn once for that.
3. `/lp diag prices` shows the count in `sale values: ... loading=N`.

With "Selling" set to "Do not count" the line is not shown at all.

### Where Did the Path Bar, Range, Prev / Next and the Guide and Steps Tabs Go

**Symptoms:** After an update the window has two tabs and no coloured bar

| Before | Now |
|--------|-----|
| Guide and Steps tabs | The **Crafts** tab: one numbered row per craft, with what it uses under it. Click a craft to open it in place; the opened craft shows what the Guide card showed (reagents, how to learn the recipe, the other recipes with "Use"). The craft you are on is highlighted; nothing is open until you click it. |
| The coloured path bar | No bar. The Crafts tab shows every run with its skill range in skill order, a "Train the next rank before N" row at each rank still to train, and gaps as red rows. |
| Range dropdown | **"Level to"**: set the target to the end of a bracket and the path, the cost boxes and the shopping list cover only that part. |
| The footer with its totals | The **cost boxes** above the tabs: "You spend", "Back from selling", "Net cost". |
| Prev / Current step / Next | Click any craft of the Crafts tab to open it. |
| "Target" box | "Level to", with a slider under the number box. A typed number counts on Enter. |
| "With margin" | "Plan 15% extra crafts for bad luck", under More options. |
| The price line, the recipe search, "Hide what I have", "I craft it / I buy it", "Plan from skill 1" | Under **More options** (the button on the right of the status line; it stays as you left it). |
| "Use this" / "Pinned" | "Use" / "Your choice" (with "Reset") in the opened row. |

A window that was last on the Guide or Steps tab opens on Path.

### The Amounts Show Copper Now

**Symptoms:** Costs read "1g 2s 3c" where they used to read "1g 2s"

Every amount that is part of a sum is written to the copper, so that what the window shows
adds up: the cost boxes, the cost of each step, "Learn first" fees, the recipe rows and
the totals, and the merchant panel. "You spend" equals the total in the head of the
"Buy" group plus the total in the head of the "Learn" group on the Shopping tab, and the
merchant panel's rows add up to "Buy all". The cost columns and
the merchant panel's rows used to show only the two largest units, and then they did not.
Only comparisons stay short: the difference shown for an alternative ("+14s") and the cost
per craft in an opened row (More options).

### Bank or Alt Stock Is Not Counted

**Symptoms:** Reagents in your bank or on an alt are still on the list to buy

Stock outside your bags (bank, mail, your auctions, alts, guild bank) is read from the
Syndicator addon. "Include bank items" and "Include alt characters" are on by default
(Settings, Display, "Your stock"); without Syndicator they are greyed out and only the bags
of the character you play count, and the Shopping tab says so in its first line ("Only the
bags of this character are counted. Install Syndicator to count your bank and alts too.").
"Include guild bank" is off by default. LazyProf does not plan for a character the game
marks Self-Found. Stock that is counted but not in your bags is listed under "Collect first"
on the Shopping tab. `/lp diag stock` shows where the
stock is counted from and what Syndicator knows of each character.

### Nothing Left / Target Reached

**Symptoms:** The window says "Nothing left" or "Target reached" instead of a path

The path runs to the **"Level to"** target. "Target reached" means your skill is at or past
it: drag the slider to the right, or type a higher number and press Enter. "Nothing left"
means the skill is at the profession's last cap.

### Alternatives Not Showing

**Symptoms:** A step of the Crafts tab has no "Close alternative" line under it, or its "Other
recipes" button is missing

**Check:**
1. The "Close alternative" line (with its "Compare" button) is only an offer of the closest
   alternative. It appears when that
   alternative costs you less than the run, or at most 10% more. It is not shown on an
   opened row (the same recipe is listed inside), on a recipe you chose yourself, on a
   finished run, on a run with a reagent that has no price, or on a run that pays for
   itself.

2. Does the run have other candidates at all? Open the step and click "Other recipes (N)":
   the panel beside the window lists them, each with a "Use" button. The button is missing
   when there are none, and on a finished run.
   - Enable "Pathfinder Scoring" debug category
   - Look for `=== Scoring candidates at skill X ===`
   - If only 1 recipe scored, no alternatives exist at that skill level

3. Are all other recipes gray?
   - Gray recipes are filtered from candidates

4. An alternative that says "only up to N" or "no skill-ups here" cannot cover the whole
   run, so no difference is shown for it.

### "Use" Did Not Change the Recipe

**Symptoms:** Click "Use" on an alternative but the row keeps its recipe, or the opened
row has no "Your choice" line

**Check:**
1. Is the chosen recipe still usable in that skill range?
   - A recipe that has gone gray there, or that cannot be learned yet at that skill, cannot
     be used; the planner's own choice stays for those points.

2. Check pathfinder debug:
   - Enable "Pathfinder Scoring" category
   - Look for `>>> PINNED:` messages after the click
   - If missing, the chosen recipe did not match any candidate at that skill

3. A choice covers a skill range and is saved per character and profession. It is dropped
   by itself once your skill has passed its range; "Reset" in the opened row removes it at
   once.

### Merchant Panel Not Showing

**Symptoms:** At a vendor that sells a reagent you need, no LazyProf panel appears

**Check:**
1. Was a path shown this play session? The panel works from the shopping list of the path
   the LazyProf window showed last; after a login or /reload, open the profession (or the
   LazyProf window) once.
2. Is the reagent still to buy? The Shopping tab must show a Buy number for it. The list
   covers the whole path up to the "Level to" target; reagents you craft yourself are not
   bought.
3. Run `/lp diag merchant` with the merchant open (see above): it shows what the merchant
   sells as LazyProf reads it and why a reagent is skipped.

### Buy All Stops Early

**Symptoms:** "Buy all" buys one stack and stops, or reports a reason

The report line says why: `the merchant window closed`, `not enough money`, `no free bag
slot` (special-purpose bags are not counted), or `The game allows one purchase per click
here` (click again for each stack). `the purchase did not go through` means nothing arrived
for the first purchase; `the last purchase is still on its way` means the game had not answered
it yet and LazyProf does not buy the same thing twice (click again after a few seconds); `/lp diag merchant` shows the stock, price and stack values involved.

### Trainers Not Listed for a Recipe or a Rank

**Symptoms:** The opened row of a recipe still to learn names no trainer, or the tooltip of
a "Train the next rank" row lists none

No trainer or vendor names are shipped: the window lists only trainers **you have visited**
with LazyProf installed, on WoW Forever. A recipe lists a trainer only if that trainer's
list contained the recipe (the trainer window's filter must show it). Run `/lp diag trainer`
at the trainer to see what was matched.

### Settings Not Saving

**Symptoms:** Settings reset after `/reload`

**Check:**
1. Is SavedVariables being written?
   ```bash
   ls -la "/Volumes/kaldown/battlenet/world of warcraft/_anniversary_/WTF/Account/KALDOWN/SavedVariables/LazyProf.lua"
   ```

2. Check for write errors in BugGrabber

3. Verify settings structure:
   ```bash
   grep -A 10 "profile" "/Volumes/kaldown/battlenet/world of warcraft/_anniversary_/WTF/Account/KALDOWN/SavedVariables/LazyProf.lua"
   ```

### Minimap Button Missing

**Symptoms:** No LazyProf icon on minimap

On WoW Forever there is no separate minimap button: LazyProf is listed in the addon
compartment, the small button with a number (the count of addons in it) next to the
calendar at the top of the minimap. Click it and pick LazyProf (left click: profession
browser, right click: settings). On the other clients:

**Check:**
1. Is it hidden in settings?
   ```
   /lp
   ```
   Look for "Show minimap button" option

2. Is LibDBIcon loaded?
   ```
   /run print(LibStub and LibStub("LibDBIcon-1.0", true) and "LibDBIcon loaded" or "LibDBIcon NOT loaded")
   ```

---

## Sharing Debug Information

When reporting an issue, provide:

```markdown
## Issue
<What's broken>

## Expected
<What should happen>

## Actual
<What happens instead>

## Version
LazyProf: <version from addon list or /reload message>
CraftLib: <version>
WoW Client: <Retail/Classic/TBC/Anniversary>

## Debug Logs
```
<paste from /lp log>
```

## Errors (if any)
```
<paste from BugGrabber>
```

## Settings (if relevant)
- Level to: <target>, Spare crafts: yes/no
- Selling: Vendor/Auction house/Do not count
- Include bank/alts/guild bank: yes/no, Syndicator installed: yes/no
- Price source: TSM/Auctionator/Vendor
```

---

## Reset to Defaults

If all else fails, reset LazyProf's database:

1. Exit WoW completely
2. Delete or rename SavedVariables (on WoW Forever the history of what you crafted and sold is in the same file and goes with it; `/lp reset` keeps it):
   ```bash
   mv "/Volumes/kaldown/battlenet/world of warcraft/_anniversary_/WTF/Account/KALDOWN/SavedVariables/LazyProf.lua" \
      "/Volumes/kaldown/battlenet/world of warcraft/_anniversary_/WTF/Account/KALDOWN/SavedVariables/LazyProf.lua.backup"
   ```
3. Restart WoW - fresh database will be created
