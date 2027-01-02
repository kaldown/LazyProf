# LazyProf

[![CurseForge](https://img.shields.io/badge/CurseForge-LazyProf-orange)](https://www.curseforge.com/wow/addons/lazyprof)
[![Wago](https://img.shields.io/badge/Wago-LazyProf-c1272d)](https://addons.wago.io/addons/lazyprof)
[![License: All Rights Reserved](https://img.shields.io/badge/License-All_Rights_Reserved-red.svg)](LICENSE)
[![PayPal](https://img.shields.io/badge/Donate-PayPal-00457C?logo=paypal&logoColor=white)](https://www.paypal.com/donate/?hosted_button_id=FG4KES3HNPLVG)
[![Buy Me a Coffee](https://img.shields.io/badge/Buy_Me_A_Coffee-FFDD00?logo=buy-me-a-coffee&logoColor=black)](https://buymeacoffee.com/kaldown)

If you find this useful, consider supporting development via [PayPal](https://www.paypal.com/donate/?hosted_button_id=FG4KES3HNPLVG) or [Buy Me a Coffee](https://buymeacoffee.com/kaldown).

Other addons:
- [VendorSniper](https://addons.wago.io/addons/vendorsniper) - Vendor restock sniper
- [Silencer](https://www.curseforge.com/wow/addons/silencer-whispers) - Whisper gatekeeper
- [Silencer Forever](https://www.curseforge.com/wow/addons/silencer-forever) - Whisper gatekeeper (Forever)
- [CraftLib](https://www.curseforge.com/wow/addons/craftlib) - Recipe database
- [PickMe](https://www.curseforge.com/wow/addons/pickme) - LFG listing browser
- [EyesOnMe](https://www.curseforge.com/wow/addons/eyesonme) - PvP targeting awareness

Calculate the cheapest path to level your professions in World of Warcraft.

**Requires [CraftLib](https://github.com/kaldown/CraftLib)** - Install both addons together.

## Supported Professions

See [CraftLib's profession coverage](https://github.com/kaldown/CraftLib#profession-coverage) for the current list of supported professions.

## Features

- **Plan, then shop** - Open a profession and see the cheapest path from your real skill, counting what you already own, current prices and what the crafted items sell for. Choose how far to level and get one total of what to buy
- **One window: Crafts and Shopping** - A window beside the profession window with two tabs under a shared header. The header answers how far ("Level to") and what it costs, in three boxes; above the Crafts list a "Before you craft" line says what to do first (collect, buy, make, learn) and a "Shopping list" button leads to the Shopping tab; Crafts lists what you will craft, in order; Shopping says what to collect, what to buy and what to learn
- **Level to** - A number box and a slider from your skill to the last cap. Drag the slider, or type a skill and press Enter: the path, the costs and the shopping list end there. To shop for the next bracket only, set it to that bracket's end
- **What it costs** - Three boxes: "You spend" (reagents still to buy plus recipes to buy or learn), "Back from selling" (what the crafts sell for) and "Net cost". Amounts are shown in gold, silver and copper with coin icons, exact to the copper, and "You spend" is the Shopping tab added up. Notes in the boxes say what your own stock saves and what making reagents yourself saves or costs
- **Sale value** - What the crafted items sell for is counted: sold to a vendor by default, at auction after the 5% cut, or not at all. Two recipes that need the same reagents are no longer equal when one sells for more
- **Your stock shapes the path** - Reagents you own are counted when the path is chosen, against whole runs of a recipe. The planner compares up to six routes, two of them searched over the whole way to your target, and keeps the one you pay least for, so the path never costs you more than the market-price path would, by the addon's own count
- **The plan you shopped for stays** - The route is remembered per character and profession, so after buying the list the path does not wander to other recipes. It gives way when it would cost more than the market-price path or another route is clearly cheaper; choosing a recipe yourself plans that range again
- **Crafts tab** - The plan as numbered steps in the order you make them, each in its own frame: "1  7x Wild Leather Leggings" with its icon, skill range and what is still to buy. The step you are on has a gold frame and a "NOW" mark. Under each step its reagents: green with a tick for what you have, "buy 14" for what you still need, "from 1" for what an earlier step makes. What has to be learned first is a strip inside the step, training the next rank is a step of its own, and the closest alternative is named with a "Compare" button. Click a step, or "Details", to open it: its reagents with need, have and buy, what a craft sells for, how to learn the recipe, and buttons for "Recipe details" and "Other recipes"
- **Other recipes** - A panel beside the window lists the other recipes for a step's skill range and what each would change in the cost. "Use" swaps the recipe over that range and plans again at once; "Reset" gives the choice back to the planner. Your choices are kept between sessions
- **Extra crafts for bad luck** - "Plan 15% extra crafts for bad luck" plans extra crafts and reagents for bad luck with skill-ups (5 to 30 percent, 15 by default)
- **More options** - One switch in the window shows the rest: the extra-crafts option, the selling mode, where the prices come from, the recipe search, "Hide what I have", "Plan from skill 1" and the craft-or-buy buttons. The path is always the cheapest one
- **Need / Have / Buy** - The Shopping tab has three groups: "Collect first" (what is in your bank, mail, auctions, guild bank or on alts), "Buy" and "Learn" (the recipes to buy or learn); "Buy" and "Learn" carry their totals. "Buy" is one table per reagent: what is still to buy first, the dearest on top, then what you make yourself, then what you already own. What is in your bags is taken off (on WoW Forever the reagent bag too), and with Syndicator also what is in your bank, mail, auctions and on alts (the guild bank if you turn it on). Without Syndicator the Shopping tab says that only your bags are counted. Vendor-sold reagents carry a "vendor" mark, every reagent says which craft it is for ("for 2. Blue Suede Shoes"), and the recipes still to buy or learn are listed with their price
- **Craft or buy per reagent** - LazyProf crafts intermediates (e.g., smelt ore into bars) when that is cheaper; under More options you can choose "I craft it" or "I buy it" per item instead. A material on a cooldown of an hour or more is made only when you choose "I craft it"
- **Buy vendor reagents in one click** - At a merchant that sells reagents on your list, a small panel offers a Buy button per reagent and "Buy all" with the total on the button. Limited-stock items and items not sold for gold are listed but never bought automatically
- **Skill gaps** - Paths bridge a gap with a green recipe while its skill-up chance is at least 10%, otherwise the gap is shown, with patterns that would help when there are any. When green recipes would take the plan further or make it clearly cheaper, the window asks whether to use them
- **No cooldown recipes by surprise** - Recipes on a cooldown of an hour or more (Mooncloth, transmutes), and recipes that need such a material, are never chosen for you; where only those are left, the gap says so instead of bridging it with green recipes
- **Recipe Availability Filtering** - Only suggests recipes you can actually obtain - checks inventory, trainers, vendors, and Auction House listings
- **History (WoW Forever)** - A History tab shows what you crafted and put up for sale: what sold and for how much, what it cost you and what you earned, with each item's listings, crafts and materials. A figure the record cannot settle reads "not known". Open it with `/lp history` or "History" in the minimap list; no profession is needed
- **Recipe details panel** - Opened with "Recipe details" on a step: ingredients, difficulty thresholds, sources, and Wowhead links; it moves aside when the Other recipes panel is open
- **Planning mode** - The same window, opened from the minimap button or `/lp browse`, plans any profession without opening it - or without having learned it
- **Every Classic expansion** - One install plans correctly on Classic Era / Vanilla, Season of Discovery, The Burning Crusade, and Wrath of the Lich King (including Inscription, skill cap 450) - it detects your client and uses the right recipes, caps, racial bonuses, and Wowhead links automatically
- **WoW Forever** - Runs on WoW Forever 1.60 from the same install, with native frames, tabs and dropdowns and an addon compartment entry instead of a minimap button. On Forever LazyProf also remembers the profession trainers you visit and the fees they charge, and names them where a recipe is still to learn or the next rank is to train. Forever recipe data covers all nine professions: Alchemy, Blacksmithing, Enchanting, Engineering, Leatherworking, Tailoring, Cooking, First Aid and Mining (smelting). No race has a profession bonus on Forever, so none is applied there. Known limits: required tools are not used for paths yet, and the skill cap is assumed to be 300 until confirmed

## Pricing

**Vendor prices always come first** - reagents sold by NPCs (dyes, threads, vials, flux, etc.) use their fixed vendor price: from merchants this character has visited with LazyProf installed (it remembers what they sell for gold without a stock limit), from TSM or Auctionator's recorded merchant data, or from the built-in vendor list. This prevents AH markup from inflating recipe costs.

For non-vendor items, market sources are checked in order:
1. **TSM** - Configurable pricing (Recent, MinBuyout, Market, or Regional)
2. **Auctionator** - Auctionator scan prices

An Auctionator price from a scan you made this session (since login or /reload) is used before TSM, because it is newer than the TSM data loaded at login. A price nobody may ask any more (Auctionator last saw the item three or more days ago, or TSM knows only an average) is used when there is no other, and recipes that need one come after the rest. A reagent no source can price has no price: LazyProf will not choose a recipe on a guess, and says which reagent needs an auction house scan.

**What crafts sell for** - Sold to a vendor, a crafted item counts at the vendor's price the game reports for it. Sold at auction, it counts at its TSM or Auctionator price after the 5% cut, never less than the vendor's price. One item per craft is assumed.

**Recommended:** Install [TSM](https://www.curseforge.com/wow/addons/tradeskill-master) + TSM Desktop App for the most accurate pricing.

## Optional Dependencies

| Addon | Feature |
|-------|---------|
| [TradeSkillMaster](https://www.curseforge.com/wow/addons/tradeskill-master) | TSM pricing integration |
| [Auctionator](https://www.curseforge.com/wow/addons/auctionator) | Auctionator pricing + shift-click search |
| [Syndicator](https://www.curseforge.com/wow/addons/syndicator) | Stock outside your bags: bank, mail, your auctions, alts, guild bank |

## Usage

1. **Open any profession window** - The LazyProf window opens beside it, and an arrow marks the next recipe in the profession's list
2. **Choose how far to level** - Drag the "Level to" slider, or type a skill and press Enter. The cost boxes under it say what that costs
3. **Shop** - The Shopping tab lists what to collect first (bank, mail, alts - with Syndicator) and what to buy
4. **Come back and craft** - The Crafts tab marks the step you are on with "NOW" and moves on by itself as your skill goes up
5. **Minimap button** (addon compartment on WoW Forever) - Plan any profession without opening it
   - Left-click: Open profession browser
   - Right-click: Open settings
6. **Craft for profit (WoW Forever)** - The Profit tab lists the recipes you know that leave at least your Min profit, with what a craft costs, sells for and leaves at today's prices. Sell to a vendor, at auction or by disenchanting (on average, with the materials and their prices shown). Choose one, set how many to craft, and see the total, what you still have to buy and the max price to pay per reagent. Buy or make a reagent with one click, and type a price of your own into any price box. Find a recipe by its name. Recipes you have not learned are listed too, if they are confirmed on WoW Forever, with grey names, judged as if you knew them: choose one to see how to get it and after how many crafts it is paid back (the "Unlearned" button turns them off). Hide the recipes you do not want to see for now, and bring them back with "Show hidden". Add it to an order on the Shopping tab, which shows each recipe with its materials and what is left to do for every material (buy, fetch or make): its max prices stay fixed while prices move, and every craft counts down by itself. The tooltip of an item you crafted says what it cost you and the lowest price to list it at to get that back after the 5% cut. At a profession's skill cap it replaces the Crafts tab
7. **At a vendor** - If the vendor sells reagents on your list, the LazyProf panel next to the merchant window buys them

The merchant panel uses the list the Shopping tab showed last in this play session (the leveling path's, or your profit order), so open the profession (or the LazyProf window) once before shopping.

Commands:
- `/lazyprof` or `/lp` - Open settings
- `/lp browse` - Open profession browser
- `/lp history` - Show what you crafted and put up for sale (WoW Forever)
- `/lp resetpanels` - Move the window and panels back to their default place and size
- `/lp log` - Open debug log window
- `/lp diag` - List the diagnostic dumps (prices, merchant, trainer, stock, client; on WoW Forever also profit and sales)

## Settings

Access via `/lp` or the Interface Options panel:

- **Count what crafts sell for** - Sold to a vendor (default), sold at auction after the 5% cut, or do not count; also "Selling" in the window, under More options
- **Spare crafts (percent)** - How many extra crafts the checkbox "Plan N% extra crafts for bad luck" plans per step (5-30, default 15)
- **Material Resolution** - What reagents without a choice of their own do: never craft intermediates, craft when cheaper, or always craft
- **Suggest unlearned recipes** - Include recipes you haven't learned yet in the leveling plan (the Profit tab has its own "Unlearned" button)
- **Open with the profession window** - Show the LazyProf window whenever you open a profession (on by default)
- **Keep it open when the profession window closes** - The LazyProf window stays where it is until you press Escape or close it with its own button (off by default)
- **Include bank items** - Count what is in your bank as owned, for the path and the shopping list (on by default; requires Syndicator)
- **Include alt characters** - Count materials on all your characters as owned (on by default; requires Syndicator)
- **Include guild bank** - Count guild bank materials as owned (off by default; requires Syndicator)
- **Include recipes bought with currency** - Suggest recipes sold for a currency (such as Merchant's Favor) even before you learn them (off by default)
- **Reset panel positions** - Move the window and panels back to their default place and size (also `/lp resetpanels`)

Without Syndicator the three stock options are greyed out and only the bags of the character you play are counted; with bank or alts switched on, the Shopping tab says so in its first line.

LazyProf needs Auctionator or TSM, and does not plan for Self-Found characters.

The target skill, the recipes you chose, the route you follow, craft-or-buy choices and the last tab you used are remembered per character.

## Supported Game Versions

One install works on every live Classic-family client - it detects which one you are on (via CraftLib) and plans with the correct recipes and skill cap:

- Classic Era / Anniversary (Vanilla) - cap 300
- Season of Discovery - cap 300
- The Burning Crusade Classic - cap 375
- Wrath of the Lich King Classic - cap 450, includes Inscription (also loads on the Titan 3.80 seasonal client)
- Hardcore (Classic Era)
- WoW Forever 1.60 - cap 300 (assumed until confirmed); all 9 professions

## License

All Rights Reserved - See [LICENSE](LICENSE) for details.
