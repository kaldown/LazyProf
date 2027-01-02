-- scripts/test_views.lua
--
-- What the LazyProf window shows, checked as data: the header lines, the
-- receipt, the "nothing left" states and the recipe search; the path list,
-- the shopping list, the target model and the arrow tooltip. No frames are
-- involved.
--
-- Run from the addon root:  lua5.1 scripts/test_views.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")
local T = require("scripts.lib.check").new()
local Shown = require("scripts.lib.shown")
local copper = Shown.copper

harness.stubWow({ interface = 11508 })
local LazyProf = harness.loadLazyProf({
    "Core/Constants.lua",
    "Core/Utils.lua",
    "Core/Client/Family.lua",
    "Core/Client/Classic.lua",
    "Core/Config.lua",
    "Core/CharStore.lua",
    "Modules/Recipes/Cooldowns.lua",
    "Modules/Pathfinder/Pins.lua",
    "Modules/Pathfinder/StrategyCore.lua",
    "Modules/Pathfinder/RouteSearch.lua",
    "Modules/Pathfinder/MaterialResolver.lua",
    "Modules/Pathfinder/Pathfinder.lua",
    "Modules/Guide/Text.lua",
    "Modules/Guide/Stages.lua",
    "Modules/Guide/Views.lua",
    -- (Definitions only, no frames: a view reads the row list's metrics.)
    "Modules/UI/Widgets/Kit.lua",
    "Modules/UI/Widgets/RowList.lua",
})
local Stages, Views = LazyProf.Stages, LazyProf.GuideViews
local Pathfinder = LazyProf.Pathfinder
local MILESTONES = { 75, 150, 225, 300 }
local PRICES = { [101] = 100, [102] = 200, [103] = 300 }

local function recipe(id, name, orange, yellow, green, gray, opts)
    opts = opts or {}
    return {
        id = id, name = name, learned = not opts.unlearned, skillRequired = opts.required or orange,
        skillRange = { orange = orange, yellow = yellow, green = green, gray = gray },
        reagents = opts.reagents or { { itemId = 100 + id, count = 1, name = "Mat" .. name } },
        _sourceInfo = opts.sourceInfo,
    }
end
local function step(r, from, to, quantity, cost, extra)
    local s = { recipe = r, skillStart = from, skillEnd = to, quantity = quantity, totalCost = cost, alternatives = {} }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end

local A = recipe(1, "Gloves", 100, 150, 160, 170)
local B = recipe(2, "Shirt", 150, 200, 210, 220)
local C = recipe(3, "Mystery", 200, 250, 260, 270, { reagents = { { itemId = 999, count = 2, name = "Odd Dust" } } })

local function makePath(extra)
    local path = {
        profession = "Tailoring", professionKey = "tailoring", hasProfession = true,
        currentSkill = 143, actualSkill = 143, targetSkill = 300, capSkill = 300, racialBonus = 0,
        milestones = MILESTONES, prices = PRICES, complete = false,
        steps = {
            step(A, 143, 150, 7, 700), step(A, 150, 160, 12, 1200),
            step(B, 160, 180, 20, 4000, { bridge = true }),
            step(C, 200, 230, 30, 0),
        },
        gaps = { { from = 180, to = 200, reason = "no recipe" }, { from = 230, to = 300, reason = "no recipe" } },
        totalCost = 5900,
    }
    for k, v in pairs(extra or {}) do path[k] = v end
    return path
end

-- The view the window computes.
local function makeView(path, opts)
    opts = opts or {}
    local stages, summary = Stages.Build(path, { inventory = opts.inventory, marginPercent = opts.margin })
    return {
        path = path, stages = stages, summary = summary,
        skill = path.actualSkill, cap = opts.cap,
        priceSummary = opts.priceSummary, priceLines = opts.priceLines,
        marginPercent = opts.margin, expanded = opts.expanded or {},
    }
end

-- Craft or buy in the shopping list: Bolt (150) is made from 3 Cloth (151)
-- and Bar (152) from 2 Ore (153), by recipes the character knows.
local BOLT, CLOTH, BAR, ORE = 150, 151, 152, 153
local PRODUCERS = {
    [BOLT] = { { professionKey = "tailoring", recipe = { id = 500, name = "Bolt of Cloth", source = { type = "trainer" },
        reagents = { { itemId = CLOTH, count = 3, name = "Cloth" } } } } },
    [BAR] = { { professionKey = "mining", recipe = { id = 501, name = "Smelt Bar", source = { type = "trainer" },
        reagents = { { itemId = ORE, count = 2, name = "Ore" } } } } },
}
_G.CraftLib = { GetRecipeByProduct = function(_, itemId) return PRODUCERS[itemId] end }
LazyProf.Client.PlayerSkill = function() return 0 end
LazyProf.db.char.learnedRecipes = { tailoring = { [500] = true }, mining = { [501] = true } }

-- The view as the window builds it for the receipt and the reworked tabs:
-- stages with learn steps, and the account of the whole path (the shopping
-- list of its stages, less what the crafts sell for).
local function shopView(path, opts)
    opts = opts or {}
    local inventory = opts.inventory or {}
    -- In the bags unless opts.breakdown says where the stock is.
    local breakdown = opts.breakdown
    if not breakdown then
        breakdown = {}
        for itemId, count in pairs(inventory) do breakdown[itemId] = { bags = count } end
    end
    local stages, summary = Stages.Build(path, { inventory = inventory, marginPercent = opts.margin,
        includeLearn = true, liveCap = opts.liveCap, pins = opts.pins })
    local steps = Stages.ShoppingSteps(stages)
    local account = Pathfinder:Account(steps, inventory, breakdown, path.prices, path.sale and path.sale.values)
    account.stockSaves = Pathfinder:StockSaving(steps, path.prices, account.spend)
    return {
        path = path, stages = stages, summary = summary, account = account, missing = account.missing,
        sale = path.sale, saleLoading = opts.saleLoading or 0,
        skill = path.actualSkill, cap = opts.cap, liveCap = opts.liveCap, profile = opts.profile or "FOREVER",
        priceSummary = opts.priceSummary, priceLines = opts.priceLines,
        marginPercent = opts.margin, expanded = opts.expanded or {},
        advanced = opts.advanced or false, hideOwned = opts.hideOwned or false,
    }
end

-- What the receipt, the Shopping tab and the Path tab SHOW for a view, read
-- back from their texts as copper: the amounts a player would add up.
local function shown(view)
    return Shown.amounts(Views, view)
end

T.section("header", function()
    local h = Views.Header(makeView(makePath(), { cap = 150 }))
    T.eq("title names the profession", h.title, "LazyProf - Tailoring")
    T.eq("status: skill and cap", h.status, "Skill 143 / 150")
    T.eq("status: no cap known", Views.Header(makeView(makePath())).status, "Skill 143")
    T.eq("status: racial bonus", Views.Header(makeView(makePath({ racialBonus = 15 }), { cap = 150 })).status,
        "Skill 143 / 150 (+15 racial)")
    T.eq("status: not learned", Views.Header(makeView(makePath({ hasProfession = false, actualSkill = 1 }))).status,
        "Not learned yet - planned from skill 1")
    T.eq("status: what-if from 1", Views.Header(makeView(makePath({ planFromOne = true }), { cap = 150 })).status,
        "Skill 143 / 150 - planned from skill 1")
    -- The strategy buttons sit under More options: a path that is not the
    -- cheapest says so on the status line.
    local fast = makeView(makePath(), { cap = 150 })
    fast.strategy = "fastest"
    T.eq("status: the Fastest strategy is named", Views.Header(fast).status, "Skill 143 / 150 - fastest path")
    local cheap = makeView(makePath(), { cap = 150 })
    cheap.strategy = "cheapest"
    T.eq("status: Cheapest, the default, is not", Views.Header(cheap).status, "Skill 143 / 150")
    local fastNew = makeView(makePath({ hasProfession = false, actualSkill = 1 }))
    fastNew.strategy = "fastest"
    T.eq("status: not learned, Fastest", Views.Header(fastNew).status, "Not learned yet - planned from skill 1 - fastest path")

    local lines = { { text = "Prices: TSM 2, vendor 1", r = 0.6, g = 0.6, b = 0.6 }, { text = "more" } }
    h = Views.Header(makeView(makePath(), { priceLines = lines, priceSummary = { total = 3, stale = 0, unpriced = 0 } }))
    T.eq("price line is the summary's first line", h.priceText, "Prices: TSM 2, vendor 1")
    T.eq("price line is grey when all is well", h.priceColor[1], 0.7)
    T.eq("the tooltip carries every summary line", #h.priceTooltip, 2)
    h = Views.Header(makeView(makePath(), { priceLines = lines, priceSummary = { total = 3, stale = 2, unpriced = 0 } }))
    T.check("price line turns orange when prices are stale", h.priceColor[1] == 1 and h.priceColor[2] == 0.5)
    h = Views.Header(makeView(makePath(), { priceLines = lines, priceSummary = { total = 3, stale = 0, unpriced = 1 } }))
    T.check("and when a reagent has no price", h.priceColor[2] == 0.5)
    h = Views.Header(makeView(makePath(), { priceLines = lines, priceSummary = { total = 3, stale = 0, unpriced = 0, average = 1 } }))
    T.check("and when one is not listed now", h.priceColor[2] == 0.5)
    T.eq("no price lines: empty text", Views.Header(makeView(makePath())).priceText, "")
    T.eq("no path: bare title", Views.Header({}).title, "LazyProf")
end)

T.section("receipt", function()
    -- Lines by key, and the keys in order.
    local function receipt(view)
        local byKey, keys = {}, {}
        for _, line in ipairs(Views.Receipt(view)) do
            byKey[line.key] = line
            keys[#keys + 1] = line.key
        end
        return byKey, table.concat(keys, ",")
    end
    local function sold(mode, values)
        local sources = {}
        for id in pairs(values) do sources[id] = mode end
        return { mode = mode, values = values, sources = sources, rank = {}, loading = 0, loadingItems = {} }
    end

    -- The fixture path's last run needs a reagent that has no price; most
    -- checks here are about a path whose prices are all known.
    local function priced(extra)
        local path = makePath(extra)
        table.remove(path.steps)
        return path
    end

    -- Nothing sells, nothing owned, every recipe known: one line.
    -- Gloves 19 x 1s + Shirt 20 x 2s.
    local r, keys = receipt(shopView(priced()))
    T.eq("no sale value, no stock: one line", keys, "spend")
    -- The label is the same with and without gaps (a longer one would take
    -- the note's room): the note says the gaps are left out.
    T.eq("spend: label", r.spend.label, "You spend")
    T.eq("spend: the amount", r.spend.amount, "59s")
    T.eq("spend: a path with gaps says so in the note", r.spend.note, "excluding gaps")
    T.check("spend: and is marked for whoever shows no notes", r.spend.gaps == true)
    r = receipt(shopView(priced({ complete = true })))
    T.eq("spend: label of a path without gaps", r.spend.label, "You spend")
    T.check("spend: no note when no recipe costs anything and nothing is left out", r.spend.note == nil, r.spend.note)
    T.check("spend: not marked", r.spend.gaps == nil)
    -- A reagent to buy without a price: left out of the amount, and said.
    r, keys = receipt(shopView(makePath()))
    T.eq("a reagent without a price adds nothing", r.spend.amount, "59s")
    T.eq("a reagent without a price: the receipt says so", keys, "spend,notcounted")
    T.eq("a reagent without a price: wording", r.notcounted.note, "Not counted: 60 Odd Dust (no auction price)")

    -- A recipe to learn: the note splits the amount.
    local boots = recipe(4, "Boots", 143, 200, 210, 220, { unlearned = true, sourceInfo = { type = "vendor", cost = 2000 } })
    local learnPath = makePath({ complete = true, gaps = {}, prices = { [104] = 100 },
        steps = { step(boots, 143, 150, 7, 2700), step(boots, 150, 160, 10, 1000) } })
    r, keys = receipt(shopView(learnPath))
    T.eq("recipes: amount is reagents plus recipes", r.spend.amount, "37s")
    T.eq("recipes: the note says both parts", r.spend.note, "reagents 17s + recipes 20s")
    local gapped = makePath({ gaps = { { from = 160, to = 300, reason = "no recipe" } }, prices = { [104] = 100 },
        steps = { step(boots, 143, 150, 7, 2700), step(boots, 150, 160, 10, 1000) } })
    r = receipt(shopView(gapped))
    T.eq("recipes and gaps: both parts, then the gaps", r.spend.note, "reagents 17s + recipes 20s (excluding gaps)")
    T.eq("recipes and gaps: the label stays short", r.spend.label, "You spend")
    local shownGapped = shown(shopView(gapped))
    T.eq("recipes and gaps: the two parts still read back", shownGapped.noteReagents .. "+" .. shownGapped.noteRecipes, "1700+2000")
    T.eq("recipes: still one line", keys, "spend")

    -- Sold to a vendor: three lines.
    local view = shopView(priced({ complete = true, sale = sold("vendor", { [1] = 30 }) }))
    r, keys = receipt(view)
    T.eq("vendor: three lines", keys, "spend,back,net")
    T.eq("vendor: back label", r.back.label, "Back from selling")
    T.eq("vendor: 19 gloves at 30c come back, shown as a minus", r.back.amount, "-5s 70c")
    T.check("vendor: the amount is green", r.back.amountColor[1] < 1 and r.back.amountColor[2] == 1)
    T.eq("vendor: note", r.back.note, "crafts sold to a vendor")
    T.eq("vendor: net label", r.net.label, "Net cost")
    T.eq("vendor: net is spend less back", r.net.amount, "53s 30c")
    T.check("vendor: no stock note without stock", r.net.note == nil, r.net.note)
    T.eq("the lines add up", view.account.spend - view.account.sale, view.account.net)

    r = receipt(shopView(priced({ complete = true, sale = sold("auction", { [1] = 30 }) })))
    T.eq("auction: note", r.back.note, "crafts sold at auction, after the 5% cut")

    -- The note follows where the values of the runs that sell came from, not
    -- the setting: in auction mode a craft without an auction price is
    -- counted at the vendor's price.
    local function soldAs(mode, sources, values)
        local sale = sold(mode, values or { [1] = 30, [2] = 40 })
        sale.sources = sources
        return receipt(shopView(priced({ complete = true, sale = sale }))).back.note
    end
    T.eq("auction mode, every value from a vendor", soldAs("auction", { [1] = "vendor", [2] = "vendor" }), "crafts sold to a vendor")
    T.eq("auction mode, every value from the auction house", soldAs("auction", { [1] = "auction", [2] = "auction" }),
        "crafts sold at auction, after the 5% cut")
    T.eq("auction mode, some of each", soldAs("auction", { [1] = "auction", [2] = "vendor" }),
        "crafts sold at auction (after the 5% cut) or to a vendor, whichever pays more")
    T.eq("only the runs that sell count", soldAs("auction", { [1] = "auction", [2] = "vendor" }, { [1] = 30 }),
        "crafts sold at auction, after the 5% cut")
    T.eq("a recipe that is not on the path does not count", soldAs("auction", { [1] = "vendor", [2] = "vendor", [77] = "auction" }),
        "crafts sold to a vendor")

    -- Sale values still loading: the amount known so far, and a note.
    r, keys = receipt(shopView(priced({ complete = true, sale = sold("vendor", { [1] = 30 }) }), { saleLoading = 2 }))
    T.eq("loading: note", r.back.note, "crafts sold to a vendor, still loading")
    T.eq("loading: the amount known so far", r.back.amount, "-5s 70c")
    r, keys = receipt(shopView(priced({ complete = true, sale = sold("vendor", {}) }), { saleLoading = 1 }))
    T.eq("loading, nothing known yet: the lines are there", keys, "spend,back,net")
    T.eq("loading, nothing known yet: zero without a minus", r.back.amount, "0c")
    T.eq("loading, nothing known yet: net is the spend", r.net.amount, "59s")
    T.eq("loading, nothing known yet: the note goes by the setting", r.back.note, "crafts sold to a vendor, still loading")
    r = receipt(shopView(priced({ complete = true, sale = sold("auction", {}) }), { saleLoading = 1 }))
    T.eq("loading, nothing known yet, auction mode", r.back.note, "crafts sold at auction, after the 5% cut, still loading")
    -- The count frozen on the path is not what is read.
    local frozen = sold("vendor", {})
    frozen.loading = 3
    r, keys = receipt(shopView(priced({ complete = true, sale = frozen })))
    T.eq("the path's own loading count is ignored", keys, "spend")

    r, keys = receipt(shopView(priced({ complete = true, sale = sold("vendor", {}) })))
    T.eq("nothing sells and nothing is loading: one line", keys, "spend")
    r, keys = receipt(shopView(priced({ complete = true, sale = sold("none", {}) }), { saleLoading = 2 }))
    T.eq("sale values not counted: one line", keys, "spend")

    -- The crafts sell for more than is spent: a gain, never a negative cost.
    r = receipt(shopView(priced({ complete = true, sale = sold("auction", { [1] = 400 }) })))
    T.eq("gain: label", r.net.label, "Net gain")
    T.eq("gain: a positive amount", r.net.amount, "17s")
    T.check("gain: green", r.net.amountColor[1] < 1 and r.net.amountColor[2] == 1)
    r = receipt(shopView(priced({ complete = true, sale = sold("vendor", { [1] = 30 }) })))
    T.check("a cost is not green", r.net.amountColor[1] == 1)

    -- The crafts sell for exactly what is spent: a cost of nothing, not a gain.
    r = receipt(shopView(priced({ complete = true, sale = sold("vendor", { [2] = 295 }) })))
    T.eq("net of exactly zero: worded as a cost", r.net.label, "Net cost")
    T.eq("net of exactly zero: 0c", r.net.amount, "0c")
    T.check("net of exactly zero: not green", r.net.amountColor[1] == 1)

    -- Owned stock: the note sits on the net line, or on a line of its own.
    r, keys = receipt(shopView(priced({ complete = true, sale = sold("vendor", { [1] = 30 }) }), { inventory = { [101] = 19 } }))
    T.eq("stock: spend is what is left to buy", r.spend.amount, "40s")
    T.eq("stock: note on the net line", r.net.note, "your own stock saves 19s")
    T.eq("stock: no extra line then", keys, "spend,back,net")
    r, keys = receipt(shopView(priced({ complete = true }), { inventory = { [101] = 19 } }))
    T.eq("stock, no net line: a line of its own", keys, "spend,stock")
    T.eq("stock line text", r.stock.note, "Your own stock saves 19s")
    T.check("stock line has no amount", r.stock.amount == nil and r.stock.label == nil)
    T.eq("stock line is grey", r.stock.color[1], 0.7)

    -- Margin
    r, keys = receipt(shopView(priced({ complete = true }), { margin = 15 }))
    T.eq("margin: a line says so", keys, "spend,margin")
    T.eq("margin: text", r.margin.note, "Includes 15% spare crafts")
    T.eq("margin: the amount covers the larger counts (22 and 23 crafts)", r.spend.amount, "68s")
    T.check("margin: note-only", r.margin.amount == nil)

    -- Prices missing, loading or too old: the first problem line, in orange.
    local priceLines = {
        { text = "Prices: TSM 2, none 1", r = 0.6, g = 0.6, b = 0.6 },
        { text = "1 reagent has no price at all - scan the auction house (needs TSM or Auctionator).", r = 1, g = 0.5, b = 0, problem = true },
        { text = "Auctionator prices up to 6 days old - rescan the auction house.", r = 1, g = 0.5, b = 0, problem = true },
        { text = "/lp diag prices lists every price and its source.", r = 0.5, g = 0.5, b = 0.5 },
    }
    view = shopView(priced({ complete = true }))
    view.priceLines = priceLines
    r, keys = receipt(view)
    T.eq("problem: one more line", keys, "spend,problem")
    T.eq("problem: the first problem line of the price summary", r.problem.note, priceLines[2].text)
    T.check("problem: orange", r.problem.color[1] == 1 and r.problem.color[2] == 0.5 and r.problem.color[3] == 0)
    T.check("problem: note-only", r.problem.amount == nil)
    view.priceLines = { priceLines[1] }
    r, keys = receipt(view)
    T.eq("no problem line when the prices are fine", keys, "spend")

    -- Everything at once, in order.
    view = shopView(priced({ sale = sold("vendor", { [1] = 30 }) }), { inventory = { [101] = 5 }, margin = 15 })
    view.priceLines = priceLines
    r, keys = receipt(view)
    T.eq("order of the lines", keys, "spend,back,net,margin,problem")

    -- The list makes a reagent instead of buying it: the Path tab's cost
    -- column prices the run's direct reagents, so the receipt names the
    -- difference. 10 Shirts need 20 Bolt (5s each) or 60 Cloth (1s each).
    local shirt = recipe(20, "Shirt", 100, 150, 160, 170, { reagents = { { itemId = BOLT, count = 2, name = "Bolt" } } })
    local sword = recipe(21, "Sword", 110, 150, 160, 170, { reagents = { { itemId = BAR, count = 1, name = "Bar" } } })
    local function craftPath(prices, steps)
        return makePath({ complete = true, gaps = {}, currentSkill = 100, actualSkill = 100, prices = prices,
            steps = steps or { step(shirt, 100, 110, 10, 0) } })
    end
    view = shopView(craftPath({ [BOLT] = 500, [CLOTH] = 100 }))
    r, keys = receipt(view)
    T.eq("making: spend is the cloth", r.spend.amount, "60s")
    T.eq("making: the line names the reagent and the saving", r.making.note, "Making 20 Bolt yourself saves 40s")
    T.eq("making: after the amounts", keys, "spend,making")
    T.check("making: grey, note-only", r.making.amount == nil and r.making.color[1] == 0.7)
    T.eq("cost column total + recipes - the saving = You spend",
        view.summary.columnPay + view.account.recipes - 4000, view.account.spend)

    -- The bank holds some of the reagent the list makes: that stock is used
    -- before any is made, and the sums still add up. 8 Bolt owned, 12 made
    -- from 36 Cloth; the run's cost column prices the 12 at 5s each.
    view = shopView(craftPath({ [BOLT] = 500, [CLOTH] = 100 }), { inventory = { [BOLT] = 8 }, breakdown = { [BOLT] = { bank = 8 } } })
    r, keys = receipt(view)
    T.eq("made reagent partly in the bank: only the rest is made", r.making.note, "Making 12 Bolt yourself saves 24s")
    T.eq("made reagent partly in the bank: spend", r.spend.amount, "36s")
    T.eq("made reagent partly in the bank: what the stock saves", r.stock.note, "Your own stock saves 24s")
    T.eq("made reagent partly in the bank: order", keys, "spend,stock,making")
    T.eq("made reagent partly in the bank: cost column + recipes - the saving = You spend",
        view.summary.columnPay + view.account.recipes - 2400, view.account.spend)
    T.eq("the bank stock is under Collect first", view.account.missing.fromBank[1] and view.account.missing.fromBank[1].missing, 8)

    -- "I craft it" although buying is cheaper: said as it is.
    LazyProf.CharStore:Get().craftChoices[BOLT] = "craft"
    view = shopView(craftPath({ [BOLT] = 500, [CLOTH] = 200 }))
    r = receipt(view)
    T.eq("making, dearer: the line says so", r.making.note, "Making 20 Bolt yourself costs 20s more than buying")
    T.eq("making, dearer: the sums still hold", view.summary.columnPay + view.account.recipes + 2000, view.account.spend)
    view = shopView(craftPath({ [BOLT] = 300, [CLOTH] = 100 }))
    r, keys = receipt(view)
    T.eq("making, same cost: no line", keys, "spend")
    LazyProf.CharStore:Get().craftChoices[BOLT] = nil

    -- The player makes the Bolt, but the Cloth they are made from has no
    -- price: what making saves is not known, so nothing is claimed, and the
    -- receipt says a price is missing even though every reagent of the path
    -- itself (the Bolt) has one.
    LazyProf.CharStore:Get().craftChoices[BOLT] = "craft"
    view = shopView(craftPath({ [BOLT] = 500 }))
    view.priceLines = { { text = "Prices: TSM 1", r = 0.6, g = 0.6, b = 0.6 } }
    r, keys = receipt(view)
    T.eq("unpriced source: nothing is spent that is known", r.spend.amount, "0c")
    -- (The Cloth is bought, not made, and has no auction price: the player
    -- gets it himself, and the line names it.)
    T.eq("unpriced source: no making line, and a not counted line", keys, "spend,notcounted")
    T.eq("unpriced source: the line says what is left out", r.notcounted.note,
        "Not counted: 60 Cloth (no auction price)")
    T.check("unpriced source: in orange", r.notcounted.color[1] == 1 and r.notcounted.color[2] == 0.5)
    -- The price summary's own problem line comes first when there is one.
    view.priceLines = { { text = "Prices: none 1" }, { text = "1 reagent has no price at all - scan.", problem = true } }
    r = receipt(view)
    T.eq("unpriced source: the price summary's problem wins", r.problem.note, "1 reagent has no price at all - scan.")
    -- Two reagents without a price.
    LazyProf.CharStore:Get().craftChoices[BAR] = "craft"
    view = shopView(craftPath({ [BOLT] = 500, [BAR] = 300 }, { step(shirt, 100, 110, 10, 0), step(sword, 110, 120, 10, 0) }))
    r, keys = receipt(view)
    T.eq("two unpriced sources", r.notcounted and r.notcounted.note, "Not counted: 60 Cloth and 20 Ore (no auction price)")
    T.eq("two unpriced sources: no making line", keys, "spend,notcounted")
    LazyProf.CharStore:Get().craftChoices[BOLT] = nil
    LazyProf.CharStore:Get().craftChoices[BAR] = nil
    -- The player makes the Bolt, which has no price to buy it, from Cloth
    -- that has one (ruling P129). What the list spends is known (the Cloth),
    -- so there is no problem line; but there is nothing to compare making
    -- with, so no making line either (it said "costs 60s more than buying").
    LazyProf.CharStore:Get().craftChoices[BOLT] = "craft"
    view = shopView(craftPath({ [CLOTH] = 100 }))
    r, keys = receipt(view)
    T.eq("made, no buy price: spend is the cloth", r.spend.amount, "60s")
    T.eq("made, no buy price: no making line and no problem line", keys, "spend")
    -- The Crafts tab says the same: the run's cost (its reagents at what
    -- they cost to buy) is not known, and its reagent's chip says why.
    local pathRows = Views.Path(view, { onToggleExpand = function() end })
    local run, uses = pathRows[1], pathRows[2]
    T.eq("made, no buy price: the run's cost is a question mark", run.amount, "?")
    T.check("made, no buy price: in orange", run.amountColor and run.amountColor[2] == 0.5)
    T.eq("made, no buy price: the chip says it", uses.chips[1].text .. " [" .. tostring(uses.chips[1].tag) .. "]",
        "20 Bolt [make 20, no buy price]")
    T.check("made, no buy price: in orange", uses.chips[1].color[1] == 1 and uses.chips[1].color[2] == 0.5)
    local said
    for _, line in ipairs(run.tooltip) do
        if line.text:find("no price to buy", 1, true) then said = line.text end
    end
    T.eq("made, no buy price: the run's tooltip says why, and where its own reagents are", said,
        "A reagent you make has no price to buy it, so the run's cost is not known. The Shopping tab lists what you make it from.")
    -- Another made reagent with a buy price: still no making line, since
    -- the saving can only be stated when every made reagent has one.
    view = shopView(craftPath({ [CLOTH] = 100, [BAR] = 300, [ORE] = 100 },
        { step(shirt, 100, 110, 10, 0), step(sword, 110, 120, 10, 0) }))
    r, keys = receipt(view)
    T.eq("made, one without a buy price: no making line", keys, "spend")
    LazyProf.CharStore:Get().craftChoices[BOLT] = nil
    -- An unpriced reagent that is owned in full needs no price.
    view = shopView(makePath({ complete = true }), { inventory = { [999] = 60 } })
    r, keys = receipt(view)
    T.eq("unpriced but owned: no problem line", keys, "spend")

    -- Several crafted reagents: counted, not named.
    view = shopView(craftPath({ [BOLT] = 500, [CLOTH] = 100, [BAR] = 300, [ORE] = 100 },
        { step(shirt, 100, 110, 10, 0), step(sword, 110, 120, 10, 0) }))
    r = receipt(view)
    T.eq("making, several: a count", r.making.note, "Making 2 reagents yourself saves 50s")

    -- No lines without a path, without an account, or with nothing left.
    T.eq("no path: empty", #Views.Receipt({}), 0)
    T.eq("no account: empty", #Views.Receipt({ path = makePath() }), 0)
    local done = makePath({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true, actualSkill = 300, currentSkill = 300 })
    T.eq("nothing left: empty", #Views.Receipt(shopView(done)), 0)

    for _, line in ipairs(Views.Receipt(view)) do
        for _, text in ipairs({ line.label or "", line.amount or "", line.note or "" }) do
            if text:find("[\128-\255]") then T.check("receipt text is plain ASCII", false, text) end
        end
    end
end)

-- Amounts that are added up, or are the sum of something visible, are shown
-- to the copper: the short money format drops the smallest unit ("108g"
-- beside "107g + 68s").
T.section("amounts add up as shown", function()
    T.eq("the reader of money text: three units", copper("1g 2s 3c"), 10203)
    T.eq("the reader of money text: a minus", copper("-5s 70c"), -570)
    T.check("the reader of money text: not an amount", copper("?") == nil and copper("-") == nil and copper("") == nil and copper("done") == nil)

    -- Awkward amounts on purpose: three units, and more than a hundred gold.
    -- Ten Big (3 Gem each), ten Huge (a Pearl and two Bolt each; pattern at
    -- auction). The Bolt are made from Cloth.
    local GEM, PEARL = 171, 172
    local big = recipe(50, "Big", 100, 150, 160, 170, { reagents = { { itemId = GEM, count = 3, name = "Gem" } } })
    local huge = recipe(51, "Huge", 110, 150, 160, 170, { unlearned = true, sourceInfo = { type = "ah", price = 6789, source = "TSM" },
        reagents = { { itemId = PEARL, count = 1, name = "Pearl" }, { itemId = BOLT, count = 2, name = "Bolt" } } })
    local prices = { [GEM] = 12345, [PEARL] = 1070103, [BOLT] = 500, [CLOTH] = 133 }
    local function pricey(extra)
        local path = makePath({ complete = true, gaps = {}, currentSkill = 100, actualSkill = 100, prices = prices,
            sale = { mode = "vendor", values = { [50] = 2444 }, sources = { [50] = "vendor" }, rank = {}, loading = 0, loadingItems = {} },
            steps = { step(big, 100, 110, 10, 0), step(huge, 110, 120, 10, 0) } })
        for k, v in pairs(extra or {}) do path[k] = v end
        return path
    end
    local function check(label, view)
        local s, account = shown(view), view.account
        T.eq(label .. ": You spend is what is spent", s.spend, account.spend)
        T.eq(label .. ": its note adds up to it", s.noteReagents + s.noteRecipes, s.spend)
        T.eq(label .. ": net is spend less back", s.net, s.spend + s.back)
        T.eq(label .. ": the Buy frame's total is the Cost cells added up", s.reagentsTotal, s.cells)
        T.eq(label .. ": and the account's reagents amount", s.reagentsTotal, account.reagents)
        T.eq(label .. ": and the receipt's reagents part", s.reagentsTotal, s.noteReagents)
        T.eq(label .. ": the Learn frame's total is the recipe rows added up", s.recipesTotal, s.recipeRows)
        T.eq(label .. ": and the receipt's recipes part", s.recipesTotal, s.noteRecipes)
        T.eq(label .. ": cost column + learn fees - what making saves = You spend", s.column + s.fees - s.making, s.spend)
        return s
    end

    local view = shopView(pricey())
    local r = {}
    for _, line in ipairs(Views.Receipt(view)) do r[line.key] = line end
    T.eq("to the copper: spend", r.spend.amount, "1108g 61s 49c")
    T.eq("to the copper: its parts", r.spend.note, "reagents 1107g 93s 60c + recipes 67s 89c")
    T.eq("to the copper: back", r.back.amount, "-2g 44s 40c")
    T.eq("to the copper: net", r.net.amount, "1106g 17s 9c")
    T.eq("to the copper: making", r.making.note, "Making 20 Bolt yourself saves 20s 20c")
    local s = check("nothing owned", view)
    T.eq("fixture: the making line is in the sums", s.making, 2020)
    T.eq("fixture: a recipe fee is in the sums", s.fees, 6789)

    local closedRuns = { ["craft:50"] = false, ["craft:51"] = false }
    local rows = Views.Path(shopView(pricey(), { expanded = closedRuns }), {})
    T.eq("to the copper: a run's cost", rows[1].amount, "37g 3s 50c")
    T.eq("to the copper: the fee of a learn strip", rows[4].text .. ", " .. rows[4].right, "Learn first: auction house, 67s 89c")
    rows = Views.Shopping(view, {})
    local function rowNamed(text)
        for _, r in ipairs(rows) do
            if r.text == text then return r end
        end
    end
    T.eq("to the copper: a Cost cell", rows[3].text .. " " .. rows[3].cols[4], "Pearl 1070g 10s 30c")
    T.eq("to the copper: Buy's total", rowNamed("Buy").right, "1107g 93s 60c")
    T.eq("to the copper: a recipe row", rowNamed("Huge").cols[4], "67s 89c")
    T.eq("to the copper: Learn's total", rowNamed("Learn").right, "67s 89c")

    -- With stock, spare crafts and both.
    view = shopView(pricey(), { inventory = { [GEM] = 7, [CLOTH] = 11 } })
    s = check("stock", view)
    T.eq("stock: what it saves, to the copper", s.stock, view.account.stockSaves)
    T.eq("stock: 7 Gem and 11 Cloth", s.stock, 7 * 12345 + 11 * 133)
    check("spare crafts", shopView(pricey(), { margin = 15 }))
    check("stock and spare crafts", shopView(pricey(), { margin = 15, inventory = { [GEM] = 40, [PEARL] = 3 } }))

    -- The what-if from skill 1 keeps the runs below the real skill in the
    -- account, so they stay in the cost column and keep their learn line.
    view = shopView(pricey({ planFromOne = true, actualSkill = 125 }), { expanded = closedRuns })
    s = check("what-if with finished runs", view)
    rows = Views.Path(view, {})
    T.eq("a finished run keeps its cost", rows[1].amount, "37g 3s 50c")
    T.eq("and is dimmed", rows[1].alpha, 0.5)
    T.eq("its learn strip stays", rows[4].text .. ", " .. rows[4].right, "Learn first: auction house, 67s 89c")
    T.eq("dimmed too", rows[4].alpha, 0.5)

    -- Opened runs: the reagent table's Cost cells add up to the run's cost.
    view = shopView(pricey(), { inventory = { [GEM] = 7 }, expanded = { ["craft:50"] = true, ["craft:51"] = true } })
    local run, cells
    for _, row in ipairs(Views.Path(view, {})) do
        if row.kind == "step" then
            if run then T.eq(run.text .. ": the reagent cells add up to the run's cost", cells, copper(run.amount)) end
            run, cells = row, 0
        elseif row.itemId and row.cols and not row.header then
            cells = cells + (copper(row.cols[4]) or 0)
        end
    end
    T.eq(run.text .. ": the reagent cells add up to the run's cost", cells, copper(run.amount))

    -- Differences and the per-craft figure are comparisons, not addends: short.
    local pants = recipe(52, "Pants", 100, 150, 160, 170, { reagents = { { itemId = 173, count = 1, name = "Hide" } } })
    local altPath = pricey()
    altPath.prices = { [GEM] = 12345, [PEARL] = 1070103, [BOLT] = 500, [CLOTH] = 133, [173] = 40000 }
    altPath.sale = nil
    altPath.steps[1].alternatives = { { recipe = big, score = 1, color = "orange", expectedSkillups = 1 },
        { recipe = pants, score = 2, color = "orange", expectedSkillups = 1 } }
    rows = Views.Path(shopView(altPath, { expanded = { ["craft:50"] = false, ["craft:51"] = false }, advanced = true }), {})
    T.eq("an alternative's difference stays short", rows[3].text, "Close alternative: Pants, +2g 96s")
    rows = Views.Path(shopView(altPath, { expanded = { ["craft:50"] = true }, advanced = true }), {})
    T.eq("the per-craft figure stays short", rows[2].text, "3g 70s per craft")
end)

-- A bare pipe wrapped in a colour ("|cFF888888||r") is read by the client as
-- a colour, an escaped pipe and a stray "r". Nothing in the views may build one.
T.section("no pipe inside a colour code", function()
    local f = assert(io.open("Modules/Guide/Views.lua", "r"))
    local source = f:read("*a")
    f:close()
    T.check("no literal colour code closes right after a pipe", source:find("||r", 1, true) == nil)
    local helpers = { "Grey", "Green", "White", "Orange" }
    local function pipeHandedTo(text)
        for _, helper in ipairs(helpers) do
            local hit = text:match(helper .. '%(%s*"[^"\n]*|[^"\n]*"')
            if hit then return hit end
        end
        return nil
    end
    for _, helper in ipairs(helpers) do
        T.check("the check sees a pipe handed to " .. helper,
            pipeHandedTo("x = " .. helper .. '("a | b")') ~= nil)
    end
    local found = pipeHandedTo(source)
    T.check("no colour helper is handed a text with a pipe", found == nil, found)
    -- And what the views build: a pipe is only ever the start of a colour
    -- code or its end, or part of a well-formed texture escape (|T...|t, the
    -- tick in an owned row's Buy cell).
    local function scan(text)
        local rest = text:gsub("|T[^|]+|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        return rest:find("|", 1, true) == nil
    end
    T.check("the scan passes a texture escape", scan("buy " .. Views.TICK))
    T.check("the scan still catches a stray pipe", not scan("a | b") and not scan("|Tbroken"))
    -- (Some of one reagent owned, all of another: an owned row's Buy cell is
    -- the tick, a texture escape.)
    local view = shopView(makePath({ sale = { mode = "vendor", values = { [1] = 30 }, sources = { [1] = "vendor" } } }),
        { inventory = { [101] = 5, [102] = 200 }, margin = 15, advanced = true, expanded = { ["craft:2"] = true } })
    local ticked = false
    for _, row in ipairs(Views.Shopping(view, {})) do
        if row.cols and row.cols[3] == Views.TICK then ticked = true end
    end
    T.check("fixture: an owned row, its Buy cell the tick", ticked)
    local texts = {}
    for _, line in ipairs(Views.Receipt(view)) do
        texts[#texts + 1] = line.label
        texts[#texts + 1] = line.amount
        texts[#texts + 1] = line.note
    end
    for _, rows in ipairs({ Views.Path(view, {}), Views.Shopping(view, {}) }) do
        for _, row in ipairs(rows) do
            texts[#texts + 1] = row.text
            texts[#texts + 1] = row.right
            -- (A Shopping note is a sub-line: `sub = true` there.)
            if type(row.sub) == "string" then texts[#texts + 1] = row.sub end
            texts[#texts + 1] = row.after
            for _, badge in ipairs(row.badges or {}) do texts[#texts + 1] = badge end
            texts[#texts + 1] = row.amount
            for _, col in ipairs(row.cols or {}) do texts[#texts + 1] = col end
            for _, chip in ipairs(row.chips or {}) do
                texts[#texts + 1] = chip.text
                texts[#texts + 1] = chip.tag
            end
        end
    end
    local clean = true
    for _, text in pairs(texts) do
        if not scan(text) then
            clean = false
            T.check("pipes only in colour codes", false, text)
        end
    end
    T.check("the receipt and both lists: pipes only in colour codes", clean and next(texts) ~= nil)
end)

T.section("nothing left", function()
    local done = makePath({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true, actualSkill = 300, currentSkill = 300 })
    local rows = Views.Path(shopView(done), {})
    T.eq("at the cap", rows[1].text, "Nothing left: Tailoring is at its cap of 300.")
    T.eq("only that", #rows, 1)
    local reached = makePath({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true, actualSkill = 200, currentSkill = 200,
        targetSkill = 200 })
    rows = Views.Path(shopView(reached), {})
    T.eq("target reached", rows[1].text, "Target reached: skill 200, target 200.")
    T.eq("with a hint", rows[2].text, "Raise the target to keep planning.")
    T.eq("the shopping list says the same", Views.Shopping(shopView(reached), {})[1].text, "Target reached: skill 200, target 200.")
    T.eq("no receipt for nothing", #Views.Receipt(shopView(reached)), 0)
    T.check("a path with steps has no such notice", Views.Notice(shopView(makePath())) == nil)
end)

T.section("search", function()
    local list = { recipe(1, "Woolen Cape", 75, 0, 0, 0), recipe(2, "Heavy Woolen Gloves", 85, 0, 0, 0),
        recipe(3, "Linen Bag", 45, 0, 0, 0), recipe(4, "Woolen Bag", 80, 0, 0, 0) }
    local matches = Views.SearchRecipes(list, "WOOL")
    T.eq("matches any case, by required skill", matches[1].name .. "," .. matches[2].name .. "," .. matches[3].name,
        "Woolen Cape,Woolen Bag,Heavy Woolen Gloves")
    T.eq("an empty query matches nothing", #Views.SearchRecipes(list, ""), 0)
    T.eq("special characters are plain text", #Views.SearchRecipes(list, "%a+"), 0)
    local shown
    local rows = Views.SearchResults(matches, { onShowRecipe = function(r) shown = r end })
    T.eq("one row per match plus a count", #rows, 4)
    T.eq("row text", rows[1].text, "Woolen Cape")
    T.eq("required skill on the right", rows[1].right, "Requires 75")
    T.eq("count line", rows[4].text, "3 results")
    rows[2].onClick()
    T.eq("a click opens that recipe", shown and shown.name, "Woolen Bag")
    T.eq("no matches", Views.SearchResults({}, {})[1].text, "No recipes found")
end)

T.section("learn and rank text", function()
    local Text = LazyProf.GuideText
    local R = recipe(8, "Boots", 150, 200, 210, 220, { unlearned = true })
    local function learn(info) return { kind = "learn", recipe = R, sourceInfo = info, fee = 0, at = 150 } end
    local function texts(lines)
        local out = {}
        for _, l in ipairs(lines) do out[#out + 1] = l.text end
        return table.concat(out, " / ")
    end

    T.eq("trainer", texts(Text.LearnLines(learn({ type = "trainer", cost = 500, npcName = "Any Tailoring Trainer" }), "FOREVER", "Tailoring")),
        "Learn from: any Tailoring trainer / Cost: 5s / Requires skill 150")
    T.eq("trainer without a known fee: it says so", texts(Text.LearnLines(learn({ type = "trainer" }), "FOREVER", "Tailoring")),
        "Learn from: any Tailoring trainer / Cost: not known / Requires skill 150")
    T.eq("a trainer who asks nothing", texts(Text.LearnLines(learn({ type = "trainer", cost = 0 }), "FOREVER", "Tailoring")),
        "Learn from: any Tailoring trainer / Requires skill 150")
    T.eq("a named trainer note is kept", texts(Text.LearnLines(learn({ type = "trainer", npcName = "Special trainer", cost = 0 }), "FOREVER", "Alchemy")),
        "Learn from: Special trainer / Requires skill 150")
    T.eq("vendor", texts(Text.LearnLines(learn({ type = "vendor", cost = 1500 }), "TBC", "Tailoring")),
        "Sold by a vendor. / Cost: 15s / Requires skill 150")
    T.eq("vendor with a currency price", texts(Text.LearnLines(learn({ type = "vendor", cost = 0,
        currency = { name = "Merchant's Favor", amount = 45 } }), "FOREVER", "Tailoring")),
        "Sold by a vendor. / Price: 45 Merchant's Favor / Requires skill 150")
    T.eq("in the bags", texts(Text.LearnLines(learn({ type = "inventory", location = { type = "bags", count = 1 } }), "SOD", "Tailoring")),
        "The recipe is in your bags. Use it to learn the recipe. / Requires skill 150")
    T.eq("on an alt", texts(Text.LearnLines(learn({ type = "inventory", location = { type = "alt", character = "Bankalt" } }), "SOD", "Tailoring")),
        "The recipe is on your alt Bankalt. Use it to learn the recipe. / Requires skill 150")
    T.eq("in the own auctions", texts(Text.LearnLines(learn({ type = "inventory", location = { type = "auctions" } }), "FOREVER", "Tailoring")),
        "The recipe is in your own auctions. Use it to learn the recipe. / Requires skill 150")
    T.eq("in the guild bank", texts(Text.LearnLines(learn({ type = "inventory", location = { type = "guildBank" } }), "FOREVER", "Tailoring")),
        "The recipe is in the guild bank. Use it to learn the recipe. / Requires skill 150")
    T.eq("comes with the profession", texts(Text.LearnLines(learn({ type = "starter", cost = 0 }), "FOREVER", "Tailoring")),
        "Comes with the profession. / Requires skill 150")
    T.eq("comes with the profession, in few words", Text.LearnShort(learn({ type = "starter", cost = 0 }), "FOREVER"), "comes with the profession")
    T.eq("auction house, with its price", texts(Text.LearnLines(learn({ type = "ah", price = 7000, source = "TSM" }), "WOTLK", "Tailoring")),
        "Listed on the auction house. / Price: 70s (TSM) / Requires skill 150")
    T.eq("no resolved source", texts(Text.LearnLines(learn(nil), "FOREVER", "Tailoring")),
        "Not currently obtainable from a trainer, a vendor or the auction house. / You chose this recipe yourself; you will need to obtain it. / Requires skill 150")
    -- The Vanilla data types every recipe as trainer-taught: say nothing about the source.
    T.eq("VANILLA profile never names a source", texts(Text.LearnLines(learn({ type = "trainer", cost = 500 }), "VANILLA", "Tailoring")),
        "Learn the recipe. The recipe details show what is known about it. / Requires skill 150")
    T.check("VANILLA profile: no short source", Text.LearnShort(learn({ type = "trainer" }), "VANILLA") == nil)
    T.eq("short: trainer", Text.LearnShort(learn({ type = "trainer" }), "FOREVER"), "trainer")
    T.eq("short: bank", Text.LearnShort(learn({ type = "inventory", location = { type = "bank" } }), "FOREVER"), "in your bank")
    T.eq("short: auction house", Text.LearnShort(learn({ type = "ah", price = 1 }), "FOREVER"), "auction house")
    T.eq("short: currency vendor", Text.LearnShort(learn({ type = "vendor", currency = { name = "Favor", amount = 3 } }), "FOREVER"), "vendor, 3 Favor")
    T.eq("short: none", Text.LearnShort(learn(nil), "FOREVER"), "not currently obtainable")

    -- The words of a step's "Learn first" strip: where the recipe comes from
    -- (the fee is the strip's own right text, checked with the Crafts tab).
    local function where(info, profile)
        local stage = learn(info)
        stage.fee = (info and (info.cost or info.price)) or 0
        return Text.LearnWhere(stage, profile or "FOREVER")
    end
    T.eq("learn where: trainer", where({ type = "trainer", cost = 400 }), "Learn first: trainer")
    T.eq("learn where: vendor", where({ type = "vendor", cost = 2000 }), "Learn first: vendor")
    T.eq("learn where: currency vendor", where({ type = "vendor", currency = { name = "Favor", amount = 3 } }),
        "Learn first: vendor, 3 Favor")
    T.eq("learn where: auction house", where({ type = "ah", price = 4000 }), "Learn first: auction house")
    T.eq("learn where: in the bags", where({ type = "inventory", location = { type = "bags" } }), "Learn first: in your bags")
    T.eq("learn where: no source", where(nil), "Learn first: not currently obtainable")
    T.eq("learn where: VANILLA names no source", where({ type = "trainer", cost = 400 }, "VANILLA"), "Learn the recipe first")
    T.eq("learn where: a source kind it has no words for", where({ type = "quest" }), "Learn the recipe first")

    -- What one craft sells for, by where the value comes from.
    T.eq("sells for: vendor", Text.SellsFor(4500, "vendor"), "Sells for 45s each (vendor)")
    T.eq("sells for: auction, to the copper", Text.SellsFor(12345, "auction"), "Sells for 1g 23s 45c each (auction, after the 5% cut)")
    T.eq("sells for: source unknown", Text.SellsFor(45, nil), "Sells for 45c each")
    T.eq("sold note: vendor", Text.SoldNote("vendor"), "crafts sold to a vendor")
    T.eq("sold note: auction", Text.SoldNote("auction"), "crafts sold at auction, after the 5% cut")
    T.eq("sold note: both", Text.SoldNote("both"), "crafts sold at auction (after the 5% cut) or to a vendor, whichever pays more")

    local rank = { kind = "rank", cap = 150, at = 150 }
    T.eq("rank: the character's own cap", Text.RankLine(rank, 150, "Tailoring", true),
        "Your cap is 150. Train the next rank at a Tailoring trainer before you reach 150.")
    T.eq("rank: a later cap", Text.RankLine({ kind = "rank", cap = 225 }, 150, "Tailoring", true),
        "Skill cap 225: train the next rank at a Tailoring trainer before you reach 225.")
    T.eq("rank: a profession not learned yet", Text.RankLine({ kind = "rank", cap = 75 }, 75, "Tailoring", false),
        "Skill cap 75: train the next rank at a Tailoring trainer before you reach 75.")
end)

-- The in-game case of 2026-11-26 (WoW Forever, Leatherworking 250, "Level
-- to 255"): 7 Wild Leather Leggings, then 1 Blue Suede Shoes. The plan was
-- there, but the player could not tell: the Crafts tab names every craft,
-- numbered, with what it uses.
local LEGS = recipe(60, "Wild Leather Leggings", 225, 245, 255, 265, { reagents = {
    { itemId = 4304, count = 16, name = "Thick Leather" }, { itemId = 8153, count = 2, name = "Wildvine" },
    { itemId = 8172, count = 2, name = "Cured Thick Hide" } } })
LEGS.itemId = 8211
local SHOES = recipe(61, "Blue Suede Shoes", 235, 255, 265, 275, { reagents = {
    { itemId = 8170, count = 8, name = "Rugged Leather" }, { itemId = 14341, count = 1, name = "Rune Thread" },
    { itemId = 6260, count = 1, name = "Blue Dye" } } })
SHOES.itemId = 252467
local LW_STOCK = { [4304] = 208, [8172] = 14, [8170] = 59 }
local function leatherPath(extra)
    local path = {
        profession = "Leatherworking", professionKey = "leatherworking", hasProfession = true,
        currentSkill = 250, actualSkill = 250, targetSkill = 255, capSkill = 300, racialBonus = 0,
        milestones = MILESTONES, complete = true,
        prices = { [4304] = 300, [8153] = 50, [8172] = 2000, [8170] = 400, [14341] = 4275, [6260] = 43 },
        steps = { step(LEGS, 250, 254, 7, 0), step(SHOES, 254, 255, 1, 0) },
        gaps = {},
    }
    for k, v in pairs(extra or {}) do path[k] = v end
    return path
end

-- Reading the Crafts tab. Every craft run is a framed step: its rows share
-- the card "step:<n>" - the step's row, a "Learn first" strip, its reagents
-- as chips or, opened, its details and an actions row.
local function plain(s)
    return ((tostring(s or "")):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
local function stepRows(rows)
    local out = {}
    for _, r in ipairs(rows) do
        if r.kind == "step" then out[#out + 1] = r end
    end
    return out
end
local function cardRows(rows, card)
    local out = {}
    for _, r in ipairs(rows) do
        if r.card == card then out[#out + 1] = r end
    end
    return out
end
local function kinds(rows)
    local out = {}
    for _, r in ipairs(rows) do out[#out + 1] = r.kind end
    return table.concat(out, ",")
end
-- The first row of a card that is of that kind.
local function inCard(rows, card, kind)
    for _, r in ipairs(rows) do
        if r.card == card and r.kind == kind then return r end
    end
end
-- A card's chips as "<text> [<tag, or ok>]", joined with " / ".
local function chipTexts(rows, card)
    local chips = inCard(rows, card, "chips")
    if not chips then return nil end
    local out = {}
    for _, c in ipairs(chips.chips) do out[#out + 1] = c.text .. " [" .. (c.tag or "ok") .. "]" end
    return table.concat(out, " / ")
end
local function countRows(rows, pred)
    local n = 0
    for _, r in ipairs(rows) do
        if pred(r) then n = n + 1 end
    end
    return n
end
-- One line per row, colour codes left out: a step as "<n>. <title> [<tag>] |
-- <sub-line> | <amount>"; the rows inside a step indented; chips as
-- "<text> [<tag, or ok>]" and the toggle in brackets; the actions row as its
-- buttons and toggle; a line's action in angle brackets.
local function rowLines(rows)
    local out = {}
    for _, r in ipairs(rows) do
        local line
        if r.kind == "step" then
            line = r.badge.text .. ". " .. r.text .. (r.tag and (" [" .. r.tag .. "]") or "") .. " | " .. plain(r.sub)
                .. " | " .. r.amount
        elseif r.kind == "chips" then
            local parts = {}
            for _, c in ipairs(r.chips) do parts[#parts + 1] = c.text .. " [" .. (c.tag or "ok") .. "]" end
            line = table.concat(parts, " / ") .. " (" .. r.toggle.text .. ")"
        elseif r.kind == "actions" then
            local parts = {}
            for _, b in ipairs(r.buttons) do parts[#parts + 1] = "[" .. b.text .. "]" end
            line = table.concat(parts, " ") .. " (" .. r.toggle.text .. ")"
        else
            line = plain(r.text)
                .. (r.cols and (" | " .. table.concat(r.cols, ",")) or "")
                .. ((r.right and r.right ~= "") and (" | " .. plain(r.right)) or "")
                .. (r.button and (" [" .. r.button.text .. "]") or "")
                .. (r.action and (" <" .. r.action.text .. ">") or "")
        end
        if r.kind ~= "step" and r.card and r.card:find("^step:") then line = "  " .. line end
        out[#out + 1] = line
    end
    return out
end
-- The colour code of one of Views.DIFFICULTY_COLOR's colours.
local function hex(color)
    return string.format("|cff%02x%02x%02x", math.floor(color[1] * 255 + 0.5), math.floor(color[2] * 255 + 0.5),
        math.floor(color[3] * 255 + 0.5))
end
local function title(t)
    return t.title .. " | " .. t.right
end

-- The screenshots' case (2026-11-30, WoW Forever, Leatherworking 282): 12
-- Blue Suede Shoulders to 290, then 10 Blue Suede Hat, whose pattern is on
-- the auction house; the player is on the first.
local RUGGED, RUNE, DYE = 8170, 14341, 6260
local function suede(id, name, orange, yellow, green, gray, counts, opts)
    opts = opts or {}
    opts.reagents = {
        { itemId = RUGGED, count = counts[1], name = "Rugged Leather" },
        { itemId = RUNE, count = counts[2], name = "Rune Thread" },
        { itemId = DYE, count = counts[3], name = "Blue Dye" },
    }
    return recipe(id, name, orange, yellow, green, gray, opts)
end
local SUEDE_SHOULDERS = suede(70, "Blue Suede Shoulders", 270, 280, 290, 300, { 10, 1, 2 })
local SUEDE_HAT = suede(71, "Blue Suede Hat", 290, 300, 310, 320, { 16, 1, 4 },
    { unlearned = true, sourceInfo = { type = "ah", price = 42015, source = "TSM" } })
SUEDE_SHOULDERS.itemId, SUEDE_HAT.itemId = 270070, 270071
local SUEDE_STOCK = { [RUGGED] = 4, [DYE] = 64 }
local function suedePath(extra)
    -- Three other recipes for the shoulders' range, none of them close.
    local alts = {}
    for i, name in ipairs({ "Heavy Scorpid Leggings", "Tooled Leather Crown", "Runic Leather Headband" }) do
        alts[i] = { recipe = recipe(71 + i, name, 270, 300, 310, 320), score = i, color = "orange", expectedSkillups = 1 }
    end
    local path = {
        profession = "Leatherworking", professionKey = "leatherworking", hasProfession = true,
        currentSkill = 282, actualSkill = 282, targetSkill = 300, capSkill = 300, racialBonus = 0,
        milestones = MILESTONES, complete = true, gaps = {},
        prices = { [RUGGED] = 1916, [RUNE] = 4050, [DYE] = 45, [172] = 50000, [173] = 60000, [174] = 70000 },
        -- (The shoulders end a little past 290, where they turn green.)
        steps = { step(SUEDE_SHOULDERS, 282, 290.5, 12, 0, { alternatives = alts }), step(SUEDE_HAT, 290.5, 300, 10, 0) },
    }
    for k, v in pairs(extra or {}) do path[k] = v end
    return path
end

T.section("crafts tab: framed steps", function()
    local calls = {}
    local ctx = {
        onToggleExpand = function(stage, open) calls[#calls + 1] = "toggle:" .. Views.RowKey(stage) .. ":" .. tostring(open) end,
        onShowRecipe = function(r, skill) calls[#calls + 1] = "recipe:" .. r.name .. ":" .. tostring(skill) end,
        onOtherRecipes = function(stage) calls[#calls + 1] = "other:" .. Views.RowKey(stage) end,
        onResetPin = function() end,
    }
    local function suedeView(opts)
        opts = opts or {}
        opts.inventory = opts.inventory or SUEDE_STOCK
        opts.liveCap = opts.liveCap or 300
        return shopView(opts.path or suedePath(), opts)
    end

    local view = suedeView()
    local rows = Views.Path(view, ctx)
    local steps = {}
    for _, row in ipairs(rows) do if row.kind == "step" then steps[#steps + 1] = row end end
    T.eq("crafts: one step row per run", #steps, 2)
    T.eq("crafts: numbered on the rail", steps[1].badge.text .. steps[2].badge.text, "12")
    T.eq("crafts: the run the player is on", steps[1].cardStyle .. "/" .. tostring(steps[1].tag), "current/NOW")
    T.eq("crafts: the other", steps[2].cardStyle .. "/" .. tostring(steps[2].tag), "plain/nil")
    T.eq("crafts: the badges in their frames' style", steps[1].badge.style .. "/" .. steps[2].badge.style, "current/plain")
    T.eq("crafts: each step its own frame", steps[1].card .. "," .. steps[2].card, "step:1,step:2")
    T.eq("crafts: the title", steps[1].text, "12x Blue Suede Shoulders")
    T.eq("crafts: in the run's colour", steps[1].color, Views.DIFFICULTY_COLOR.yellow)
    T.eq("crafts: the crafted item's icon", steps[1].icon, "Interface\\Icons\\INV_Misc_QuestionMark")
    T.eq("fixture: the colour codes", hex(Views.DIFFICULTY_COLOR.yellow) .. hex(Views.DIFFICULTY_COLOR.green),
        "|cffffff00|cff40bf40")
    T.eq("crafts: the sub-line", steps[1].sub, "Skill 282 to 290 - " .. hex(Views.DIFFICULTY_COLOR.yellow)
        .. "yellow|r until 290, then " .. hex(Views.DIFFICULTY_COLOR.green) .. "green|r")
    T.eq("crafts: one colour all the way", steps[2].sub, "Skill 290 to 300 - " .. hex(Views.DIFFICULTY_COLOR.orange)
        .. "orange|r all the way")
    T.eq("crafts: the cost", steps[1].amount, "27g 8s 56c")
    T.eq("crafts: cost caption", steps[1].caption, "reagents to buy")
    T.check("crafts: the cost is white", steps[1].amountColor == nil)
    T.eq("crafts: chips of step 1", chipTexts(rows, "step:1"), "120 Rugged Leather [buy 116] / 12 Rune Thread [buy 12] / 24 Blue Dye [ok]")
    T.eq("crafts: chips of step 2", chipTexts(rows, "step:2"), "160 Rugged Leather [buy 160] / 10 Rune Thread [buy 10] / 40 Blue Dye [ok]")
    local chips = inCard(rows, "step:1", "chips")
    T.check("chips: a covered reagent is green with a tick", chips.chips[3].check == true
        and table.concat(chips.chips[3].color, ",") == "0.4,1,0.4")
    T.check("chips: one to get is white, without a tick", chips.chips[1].check == nil
        and table.concat(chips.chips[1].color, ",") == "1,1,1")
    T.eq("chips: the item and its icon", chips.chips[1].itemId .. " " .. chips.chips[1].icon,
        RUGGED .. " Interface\\Icons\\INV_Misc_QuestionMark")
    T.eq("chips: the Details toggle", chips.toggle.text, "Details")
    local strip = inCard(rows, "step:2", "line")
    T.eq("crafts: the learn strip", strip.text .. " | " .. strip.right, "Learn first: auction house | 4g 20s 15c")
    T.eq("crafts: the strip's box", strip.box, "learn")
    T.eq("crafts: the strip's icon", strip.icon, Views.ICON_LEARN)
    T.eq("crafts: the scroll", Views.ICON_LEARN, "Interface\\Icons\\INV_Scroll_03")
    T.eq("crafts: in the learn colour", strip.color[2] .. "," .. strip.rightColor[2], "0.75,0.75")
    T.eq("crafts: the strip under its step's row", kinds(cardRows(rows, "step:2")), "step,line,chips")
    T.eq("crafts: nothing but the plan", countRows(rows, function(r) return r.alt ~= nil or (r.button and r.button.text == "Use") end), 0)
    T.check("crafts: no header row", rows[1].kind == "step")
    T.eq("crafts: the hint", rows[#rows].text, "Details shows a step's costs and its other recipes.")
    T.check("crafts: the hint is in no frame", rows[#rows].card == nil)
    T.eq("crafts: nothing else", #rows, 6)
    T.eq("crafts: a step's tooltip is the run's", steps[1].tooltip[1].text, "12x Blue Suede Shoulders")
    T.eq("crafts: and says how to open it", steps[1].tooltip[#steps[1].tooltip].text, "Click to open or close")

    -- Clicks anywhere in a closed step open it.
    T.eq("closed: says so", steps[1].open, false)
    steps[1].onClick("LeftButton")
    T.eq("a click on a closed step asks to open it", calls[#calls], "toggle:craft:70:true")
    chips.onClick("LeftButton")
    T.eq("so does a click on its reagents", calls[#calls], "toggle:craft:70:true")
    chips.toggle.onClick()
    T.eq("and on Details", calls[#calls], "toggle:craft:70:true")
    strip.onClick("LeftButton")
    T.eq("the learn strip opens its own step", calls[#calls], "toggle:craft:71:true")

    -- Opened, a step still to learn: the lines on how it is learned are as
    -- high as the 16-high lines around them, and still wrap.
    local learnView = suedeView({ expanded = { ["craft:71"] = true } })
    local learnRows = cardRows(Views.Path(learnView, ctx), "step:2")
    local learnLine
    for _, r in ipairs(learnRows) do
        if r.kind == "line" and r.text and r.text:find("Requires skill", 1, true) then learnLine = r end
    end
    T.check("opened, to learn: a line says what skill it needs", learnLine ~= nil)
    if learnLine then
        T.eq("opened, to learn: the learning lines are 16 high and wrap", tostring(learnLine.height) .. " " .. tostring(learnLine.wrap), "16 true")
    end

    -- Opened: its details in place of the chips, in the same frame.
    view = suedeView({ expanded = { ["craft:70"] = true } })
    rows = Views.Path(view, ctx)
    local card = cardRows(rows, "step:1")
    T.eq("opened: the rows of the step", kinds(card), "step,cols,cols,cols,cols,actions")
    local together = true
    for i = 1, #card do
        if rows[i] ~= card[i] then together = false end
    end
    T.check("opened: its rows all carry the step's card, one after another", together and rows[#card + 1].card == "step:2")
    T.eq("opened: no chips row", inCard(rows, "step:1", "chips"), nil)
    T.check("opened: the step says it is open", card[1].open == true)
    T.check("opened: the reagent table without the mark column", card[2].header == true and card[2].layout == "nomark"
        and card[3].layout == "nomark")
    local actions = inCard(rows, "step:1", "actions")
    T.eq("opened: the buttons", actions.buttons[1].text .. " / " .. actions.buttons[2].text, "Recipe details / Other recipes (3)")
    T.eq("opened: the toggle", actions.toggle.text .. ":" .. tostring(actions.toggle.up), "Hide details:true")
    T.eq("opened: Other recipes not pressed while the panel shows no step", actions.buttons[2].pressed, false)
    actions.buttons[1].onClick()
    T.eq("Recipe details shows the run's recipe at its start", calls[#calls], "recipe:Blue Suede Shoulders:282")
    actions.buttons[2].onClick()
    T.eq("Other recipes asks for the panel on this step", calls[#calls], "other:craft:70")
    actions.toggle.onClick()
    T.eq("Hide details asks to close it", calls[#calls], "toggle:craft:70:false")
    card[1].onClick("LeftButton")
    T.eq("so does a click on its row", calls[#calls], "toggle:craft:70:false")
    view.otherRecipesFrom = 282
    T.eq("opened: pressed while the panel shows this step", inCard(Views.Path(view, ctx), "step:1", "actions").buttons[2].pressed, true)
    view.otherRecipesFrom = 290.5
    T.eq("opened: not while it shows another", inCard(Views.Path(view, ctx), "step:1", "actions").buttons[2].pressed, false)

    -- One button: a run without other recipes, and a finished run.
    rows = Views.Path(suedeView({ expanded = { ["craft:71"] = true } }), ctx)
    T.eq("a run without other recipes: only Recipe details", #inCard(rows, "step:2", "actions").buttons, 1)
    rows = Views.Path(suedeView({ path = suedePath({ actualSkill = 295, planFromOne = true }), expanded = { ["craft:70"] = true } }), ctx)
    T.eq("a finished run: only Recipe details", #inCard(rows, "step:1", "actions").buttons, 1)
    T.eq("a finished run: dimmed", stepRows(rows)[1].alpha, 0.5)
    T.eq("a finished run: the next one is the current one", stepRows(rows)[1].cardStyle .. "/" .. stepRows(rows)[2].cardStyle,
        "plain/current")
    -- A finished run is dimmed as a whole: its frame and every row in it,
    -- opened or closed; the runs after it are not.
    local function dimmed(list, card)
        local all = #cardRows(list, card) > 0
        for _, r in ipairs(cardRows(list, card)) do
            if r.alpha ~= 0.5 then all = false end
        end
        return all
    end
    T.eq("a finished run: its frame dimmed", stepRows(rows)[1].cardAlpha, 0.5)
    T.check("a finished run, opened: every row of it dimmed", dimmed(rows, "step:1"), kinds(cardRows(rows, "step:1")))
    T.check("the run after it: its frame at full strength", stepRows(rows)[2].cardAlpha == nil)
    T.check("the run after it: its rows too", countRows(cardRows(rows, "step:2"), function(r) return r.alpha == 0.5 end) == 0)
    local closedDone = Views.Path(suedeView({ path = suedePath({ actualSkill = 295, planFromOne = true }) }), ctx)
    T.check("a finished run, closed: every row of it dimmed", dimmed(closedDone, "step:1"), kinds(cardRows(closedDone, "step:1")))
    T.eq("a finished run, closed: its frame dimmed", stepRows(closedDone)[1].cardAlpha, 0.5)

    -- A run without reagents still has its chips row, for the toggle.
    local glow = recipe(75, "Enchant Glow", 270, 280, 290, 300, { reagents = {} })
    rows = Views.Path(suedeView({ path = suedePath({ steps = { step(glow, 282, 290.5, 12, 0) } }) }), ctx)
    local bare = inCard(rows, "step:1", "chips")
    T.check("no reagents: a chips row all the same", bare ~= nil and #bare.chips == 0)
    T.eq("no reagents: with its toggle", bare and bare.toggle.text, "Details")

    -- Everything in stock: nothing to buy, in green, without a caption.
    rows = Views.Path(suedeView({ inventory = { [RUGGED] = 120, [RUNE] = 12, [DYE] = 64 } }), ctx)
    local s = stepRows(rows)[1]
    T.eq("in stock: nothing to buy", s.amount, "nothing to buy")
    T.check("in stock: in green", s.amountColor ~= nil and table.concat(s.amountColor, ",") == "0.4,1,0.4")
    T.eq("in stock: no caption", s.caption, nil)
    T.eq("in stock: every chip ticked", chipTexts(rows, "step:1"), "120 Rugged Leather [ok] / 12 Rune Thread [ok] / 24 Blue Dye [ok]")

    -- A reagent to buy at a price nobody may ask any more: the step says which.
    local older = suedePath()
    older.planArgs = { oldPrices = { [RUGGED] = true, [DYE] = true } }
    local function oldLines(view)
        local out = {}
        for _, r in ipairs(Views.Path(view, ctx)) do
            if r.card == "step:1" and r.kind == "line" and r.text and r.text:find("price", 1, true) then
                out[#out + 1] = r.text .. "@" .. table.concat(r.color, ",")
            end
        end
        return table.concat(out, " / ")
    end
    T.eq("old price: named in the step, in orange", oldLines(suedeView({ path = older, inventory = { [DYE] = 64 } })),
        "Rugged Leather: no current price, an older one is counted@1,0.5,0")
    local madeView = suedeView({ path = older, inventory = { [DYE] = 64 } })
    madeView.missing = { rows = { { itemId = RUGGED, crafted = true } } }
    T.eq("old price: of what the list makes it from", oldLines(madeView),
        "Rugged Leather: made of materials without a current price, older ones are counted@1,0.5,0")
    T.eq("old price: nothing to buy, nothing said", oldLines(suedeView({ path = older, inventory = { [DYE] = 64, [RUGGED] = 120 } })), "")

    -- A reagent to buy without a price: a question mark, in orange.
    local unpriced = suedePath()
    unpriced.prices[RUNE] = nil
    rows = Views.Path(suedeView({ path = unpriced }), ctx)
    s = stepRows(rows)[1]
    T.eq("unpriced: a question mark", s.amount, "?")
    T.check("unpriced: in orange", s.amountColor ~= nil and s.amountColor[1] == 1 and s.amountColor[2] == 0.5)
    T.eq("unpriced: the caption stays", s.caption, "reagents to buy")
    T.eq("unpriced: its chip says to get it yourself", chipTexts(rows, "step:1"),
        "120 Rugged Leather [buy 116] / 12 Rune Thread [get 12] / 24 Blue Dye [ok]")
    T.check("unpriced: the chip is orange", inCard(rows, "step:1", "chips").chips[2].color[2] == 0.5)

    -- The title above the list.
    view = suedeView()
    T.eq("list title: the plan", title(Views.ListTitle(view, "path")), "Your plan | 2 recipes, 22 crafts")
    T.eq("list title: search results", title(Views.ListTitle(view, "path", 3)), "Recipes found | 3")
    T.eq("list title: none found", title(Views.ListTitle(view, "path", 0)), "Recipes found | 0")
    T.eq("list title: the shopping list", title(Views.ListTitle(view, "shopping")), "Your shopping list | 2 reagents and 1 recipe to buy")
    local function shopping(list, recipes)
        return Views.ListTitle({ path = suedePath(), missing = { rows = list, recipeRows = recipes } }, "shopping").right
    end
    T.eq("list title: one reagent", shopping({ { toBuy = 3 }, { toBuy = 0 } }, {}), "1 reagent to buy")
    T.eq("list title: recipes only", shopping({ { toBuy = 0 } }, { {}, {}, {} }), "3 recipes to buy")
    T.eq("list title: one of each", shopping({ { toBuy = 1 } }, { {} }), "1 reagent and 1 recipe to buy")
    T.eq("list title: nothing to buy", shopping({ { toBuy = 0 } }, {}), "nothing to buy")
    T.eq("list title: one recipe, one craft", title(Views.ListTitle(suedeView({ path = suedePath({
        steps = { step(SUEDE_SHOULDERS, 282, 283, 1, 0) } }) }), "path")), "Your plan | 1 recipe, 1 craft")
    local gapOnly = suedePath({ steps = {}, gaps = { { from = 282, to = 300, reason = "no recipe" } }, complete = false })
    T.eq("list title: no craft run, no count", title(Views.ListTitle(suedeView({ path = gapOnly }), "path")), "Your plan | ")
    T.eq("list title: no path", title(Views.ListTitle({}, "path")), " | ")
    T.eq("list title: no path, shopping", title(Views.ListTitle({}, "shopping")), " | ")
    local done = suedePath({ steps = {}, nothingLeft = true, actualSkill = 300, currentSkill = 300 })
    T.eq("list title: nothing left", title(Views.ListTitle(suedeView({ path = done }), "path")), " | ")
    T.eq("list title: nothing left, shopping", title(Views.ListTitle(suedeView({ path = done }), "shopping")), " | ")
end)

-- The Other recipes panel beside the window (spec 5.6): every other recipe
-- that could cover one step, each against the plan, with a full-size Use.
T.section("other recipes panel", function()
    local calls = {}
    local ctx = {
        onShowRecipe = function(r, skill) calls[#calls + 1] = "recipe:" .. r.name .. ":" .. tostring(skill) end,
        onUseAlternative = function(stage, alt) calls[#calls + 1] = "use:" .. alt.recipe.name .. ":" .. stage.from .. "-" .. stage.to end,
        onResetPin = function(stage) calls[#calls + 1] = "reset:" .. Views.RowKey(stage) end,
    }
    local count = countRows
    local function pick(rows, name)
        for _, r in ipairs(rows) do
            if r.kind == "pick" and r.text == name then return r end
        end
    end
    -- The screenshots' three, for the shoulders' 282-290: the leggings'
    -- pattern is on the auction house (55s 90c) and they take as many crafts;
    -- the crown is orange all the way (9 crafts) and cheaper; the headband
    -- turns grey sooner (16 crafts).
    local LEGGINGS = recipe(72, "Heavy Scorpid Leggings", 265, 280, 292, 305,
        { unlearned = true, sourceInfo = { type = "ah", price = 5590, source = "TSM" } })
    local CROWN = recipe(73, "Tooled Leather Crown", 270, 300, 310, 320)
    local HEADBAND = recipe(74, "Runic Leather Headband", 265, 275, 288, 300)
    LEGGINGS.itemId, CROWN.itemId, HEADBAND.itemId = 270072, 270073, 270074
    local function alt(r, score) return { recipe = r, score = score, color = "orange", expectedSkillups = 1 } end
    local function otherPath(alts, extra)
        local path = suedePath(extra)
        path.steps[1].alternatives = alts or { alt(LEGGINGS, 1), alt(CROWN, 2), alt(HEADBAND, 3) }
        -- 12 leggings: 29g 87s 76c of reagents and 55s 90c for the pattern,
        -- 3g 35s 10c more than the shoulders' 27g 8s 56c to buy; 9 crowns
        -- 18g; 16 headbands 28g 80s.
        path.prices[172], path.prices[173], path.prices[174] = 24898, 20000, 18000
        return path
    end
    local function otherView(opts)
        opts = opts or {}
        opts.inventory = opts.inventory or SUEDE_STOCK
        opts.liveCap = opts.liveCap or 300
        return shopView(opts.path or otherPath(), opts)
    end
    local function craftStage(view, name)
        for _, s in ipairs(view.stages) do
            if s.kind == "craft" and s.recipe.name == name then return s end
        end
    end

    local view = otherView()
    local stage = view.stages[1]
    local rows = Views.OtherRecipes(view, stage, ctx)
    T.eq("other: the step it is about", rows[1].text .. " | " .. rows[1].right, "Step 1 | skill 282 to 290")
    T.eq("other: a section title", rows[1].kind, "group")
    T.eq("other: its skill range in grey", table.concat(rows[1].rightColor, ","), "0.7,0.7,0.7")
    T.eq("other: the plan's own recipe first", rows[2].sub .. " | " .. rows[2].text, "In your plan | 12x Blue Suede Shoulders")
    T.eq("other: in a gold frame", rows[2].kind .. " / " .. rows[2].card .. " / " .. rows[2].cardStyle, "pick / plan / current")
    T.eq("other: in its colour", rows[2].color, Views.DIFFICULTY_COLOR.yellow)
    T.eq("other: with the run's icon", rows[2].icon, stage.icon)
    T.eq("other: the run's cost as its step shows it", rows[2].right, "27g 8s 56c")
    T.check("other: no Reset while the planner chose it", rows[2].button == nil)
    T.eq("other: the column titles", rows[3].kind .. " | " .. rows[3].text .. " | " .. rows[3].right, "line | Recipe | Cost against the plan")
    T.eq("other: the column titles in gold, small", rows[3].font .. " " .. rows[3].color[2] .. " " .. rows[3].rightColor[2],
        "GameFontNormalSmall 0.82 0.82")
    local buttonRoom = LazyProf.Widgets.RowListMetrics.PICK_BUTTON_ROOM
    T.check("other: the cost's title keeps the room of the Use buttons free",
        buttonRoom ~= nil and rows[3].rightInset == buttonRoom, tostring(rows[3].rightInset) .. " / " .. tostring(buttonRoom))
    T.eq("other: every alternative has a row", count(rows, function(r) return r.alt ~= nil end), #stage.alternatives)
    T.eq("fixture: three of them", #stage.alternatives, 3)
    local inOrder = true
    for i, a in ipairs(stage.alternatives) do
        if rows[3 + i].alt ~= a then inOrder = false end
    end
    T.check("other: in the stage's order, cheapest first", inOrder)
    T.eq("other: to learn", pick(rows, "Heavy Scorpid Leggings").sub, "to learn: 55s 90c")
    T.eq("other: a shift-click links the crafted item", pick(rows, "Heavy Scorpid Leggings").linkId, 270072)
    T.eq("other: against the plan", pick(rows, "Heavy Scorpid Leggings").right .. " / " .. pick(rows, "Heavy Scorpid Leggings").right2, "+3g 35s / same crafts")
    T.eq("other: dearer in white, the same crafts in grey", table.concat(pick(rows, "Heavy Scorpid Leggings").rightColor, ",")
        .. " / " .. table.concat(pick(rows, "Heavy Scorpid Leggings").right2Color, ","), "1,1,1 / 0.7,0.7,0.7")
    T.eq("other: fewer crafts", pick(rows, "Tooled Leather Crown").right2, "3 crafts fewer")
    T.eq("other: cheaper, in green", pick(rows, "Tooled Leather Crown").right .. " " .. table.concat(pick(rows, "Tooled Leather Crown").rightColor, ","),
        "-9g 8s 0.4,1,0.4")
    T.eq("other: fewer crafts in green", table.concat(pick(rows, "Tooled Leather Crown").right2Color, ","), "0.4,1,0.4")
    T.eq("other: more crafts, in white", pick(rows, "Runic Leather Headband").right2 .. " "
        .. table.concat(pick(rows, "Runic Leather Headband").right2Color, ","), "4 crafts more 1,1,1")
    T.eq("other: a recipe the character knows", pick(rows, "Tooled Leather Crown").sub, "you know it")
    T.eq("other: the name in its difficulty colour", pick(rows, "Heavy Scorpid Leggings").color, Views.DIFFICULTY_COLOR.orange)
    T.eq("other: the crafted item's icon, a question mark without its data", pick(rows, "Tooled Leather Crown").icon,
        "Interface\\Icons\\INV_Misc_QuestionMark")
    T.check("other: at full strength", pick(rows, "Tooled Leather Crown").alpha == nil)
    T.eq("other: a full-size Use", pick(rows, "Tooled Leather Crown").button.text, "Use")
    T.check("other: Use at its full size (no width of its own)", pick(rows, "Tooled Leather Crown").button.width == nil)
    T.eq("other: Use's tooltip", pick(rows, "Tooled Leather Crown").button.tooltip[1].text, "Use this recipe instead")
    T.eq("other: the row's tooltip names the recipe", pick(rows, "Heavy Scorpid Leggings").tooltip[1].text, "Heavy Scorpid Leggings")
    T.check("other: and how much it costs over the run", (function()
        for _, line in ipairs(pick(rows, "Heavy Scorpid Leggings").tooltip) do
            if line.text == "About 12 crafts for this run: 30g 43s 66c" then return true end
        end
        return false
    end)())
    pick(rows, "Heavy Scorpid Leggings").onClick("LeftButton")
    T.eq("other: a click on a row shows its recipe at the step's start", calls[#calls], "recipe:Heavy Scorpid Leggings:282")
    pick(rows, "Tooled Leather Crown").button.onClick()
    T.eq("other: Use puts it over the run", calls[#calls], "use:Tooled Leather Crown:282-290.5")
    T.eq("other: the last line", rows[#rows].text, "Use puts the recipe into the plan for skill 282 to 290 and plans again.")
    T.eq("other: the last line wraps, in grey", tostring(rows[#rows].wrap) .. " " .. rows[#rows].color[1], "true 0.7")
    T.eq("other: nothing else", #rows, 3 + 3 + 1)

    -- A pinned run: the player chose it, and can give it back.
    local pins = {}
    LazyProf.Pins.Add(pins, 282, 290.5, 70)
    rows = Views.OtherRecipes(otherView({ pins = pins }), otherView({ pins = pins }).stages[1], ctx)
    local plan = rows[2]
    T.eq("pinned: your choice", plan.sub .. " | " .. plan.text, "Your choice | 12x Blue Suede Shoulders")
    T.eq("pinned: with Reset", plan.button and plan.button.text, "Reset")
    plan.button.onClick()
    T.eq("pinned: Reset asks to unpin the run", calls[#calls], "reset:craft:70")

    -- The second step: its own number and range.
    view = otherView({ path = otherPath(nil, { steps = { step(SUEDE_SHOULDERS, 282, 290.5, 12, 0),
        step(SUEDE_HAT, 290.5, 300, 10, 0, { alternatives = { alt(CROWN, 1) } }) } }) })
    rows = Views.OtherRecipes(view, craftStage(view, "Blue Suede Hat"), ctx)
    T.eq("the second step: its number and range", rows[1].text .. " | " .. rows[1].right, "Step 2 | skill 290 to 300")
    T.eq("the second step: the last line", rows[#rows].text, "Use puts the recipe into the plan for skill 290 to 300 and plans again.")

    -- What an alternative can be: one that cannot cover the run says how far
    -- it gets and nothing more; one without a price says so; one that cannot
    -- be obtained is at half strength; one to learn without a known fee is
    -- "to learn".
    local BOOTS = recipe(75, "Wild Leather Boots", 260, 275, 282, 288)            -- grey at 288
    local BELT = recipe(76, "Grey Belt", 250, 265, 272, 280)                      -- grey before 282
    local ODD = recipe(77, "Odd Gloves", 270, 300, 310, 320, { reagents = { { itemId = 999, count = 1, name = "Odd Dust" } } })
    local LOST = recipe(78, "Lost Hat", 270, 300, 310, 320)
    LOST._isUnavailable = true
    local DROP = recipe(79, "Dropped Cloak", 270, 300, 310, 320, { unlearned = true, sourceInfo = { type = "drop" } })
    view = otherView({ path = otherPath({ alt(BOOTS, 1), alt(BELT, 2), alt(ODD, 3), alt(LOST, 4), alt(DROP, 5) }) })
    rows = Views.OtherRecipes(view, view.stages[1], ctx)
    T.eq("every one of them has a row", count(rows, function(r) return r.alt ~= nil end), 5)
    local boots = pick(rows, "Wild Leather Boots")
    T.eq("cannot cover: how far it gets", boots.right, "only up to 288")
    T.eq("cannot cover: in grey", table.concat(boots.rightColor, ","), "0.7,0.7,0.7")
    T.check("cannot cover: no second line", boots.right2 == nil)
    T.eq("cannot cover at all", pick(rows, "Grey Belt").right, "no skill-ups here")
    T.check("cannot cover at all: no second line", pick(rows, "Grey Belt").right2 == nil)
    local odd = pick(rows, "Odd Gloves")
    T.eq("unpriced: which reagent has no price, under its name", odd.sub, "you know it, no auction price for Odd Dust")
    T.eq("unpriced: no right text", odd.right, nil)
    T.check("unpriced: no second line", odd.right2 == nil)
    T.eq("unavailable: half strength", pick(rows, "Lost Hat").alpha, 0.5)
    T.eq("unavailable: still a Use", pick(rows, "Lost Hat").button.text, "Use")
    T.eq("unavailable: Use says to get it yourself", pick(rows, "Lost Hat").button.tooltip[3].text, "You will need to obtain this recipe yourself.")
    T.eq("to learn, no fee known", pick(rows, "Dropped Cloak").sub, "to learn, no auction price for MatDropped Cloak")
    -- On the VANILLA profile the recipe data's fees are not trusted.
    view = otherView({ profile = "VANILLA" })
    T.eq("VANILLA: to learn, without the fee", pick(Views.OtherRecipes(view, view.stages[1], ctx), "Heavy Scorpid Leggings").sub, "to learn")

    -- One that rests on a price nobody may ask any more: after the others, and said.
    local stale = alt(CROWN, 1)
    stale.old = { { itemId = 1, name = "Rugged Leather" } }
    view = otherView({ path = otherPath({ stale, alt(BOOTS, 2), alt(LOST, 4) }) })
    local first = view.stages[1].alternatives[1]
    T.eq("an old price: known by the stage", first.old and first.old[1].name, "Rugged Leather")
    rows = Views.OtherRecipes(view, view.stages[1], ctx)
    T.eq("an old price: said under its name", pick(rows, "Tooled Leather Crown").sub, "you know it, no current price for Rugged Leather")
    T.check("an old price: in the tooltip", (function()
        for _, line in ipairs(pick(rows, "Tooled Leather Crown").tooltip) do
            if line.text == "No current price for Rugged Leather: an older one is used" then return true end
        end
        return false
    end)())

    -- The differences, word by word (on a run built by hand).
    local function handRun(alts)
        local s = { kind = "craft", recipe = SUEDE_SHOULDERS, from = 282, to = 290.5, fromDisplay = 282, toDisplay = 290,
            quantity = 12, color = "yellow", outOfPocketCost = 100, materials = {}, alternatives = alts }
        return { stages = { s }, profile = "FOREVER" }, s
    end
    local function priced(name, costDelta, craftsDelta)
        return { recipe = recipe(80, name, 270, 300, 310, 320), color = "orange", expectedSkillups = 1, fee = 0,
            priced = true, covers = true, costDelta = costDelta, craftsDelta = craftsDelta,
            projectedCrafts = 12 + craftsDelta, projectedCost = 100 + costDelta, projectedSale = 0 }
    end
    local hv, hs = handRun({ priced("Same", 0, 1), priced("Cheaper", -4000, -1), priced("Round", 0.4, 0) })
    rows = Views.OtherRecipes(hv, hs, ctx)
    T.eq("the same cost, in grey", pick(rows, "Same").right .. " " .. table.concat(pick(rows, "Same").rightColor, ","), "same cost 0.7,0.7,0.7")
    T.eq("one craft more", pick(rows, "Same").right2, "1 craft more")
    T.eq("one craft fewer", pick(rows, "Cheaper").right2, "1 craft fewer")
    T.eq("cheaper by 40s", pick(rows, "Cheaper").right, "-40s")
    T.eq("less than half a copper is the same cost", pick(rows, "Round").right, "same cost")
    -- The run's own cost leaves out a reagent without a price to buy it (one
    -- the shopping list makes, or one to get yourself): a cost difference
    -- against it would compare unlike amounts, so only the crafts are said.
    hs.materials = { { itemId = 9001, name = "Bolt", need = 12, missing = 12, price = nil } }
    rows = Views.OtherRecipes(hv, hs, ctx)
    T.eq("run cost not known: no cost difference, the crafts only", pick(rows, "Cheaper").right, "1 craft fewer")
    T.check("run cost not known: nothing on the second line", pick(rows, "Cheaper").right2 == nil)
    hs.materials = {}
    hs.outOfPocketCost = 0
    plan = Views.OtherRecipes(hv, hs, ctx)[2]
    T.eq("the plan's run needs nothing bought: said as its step says it, in green",
        plan.right .. " " .. table.concat(plan.rightColor, ","), "nothing to buy 0.4,1,0.4")

    for _, r in ipairs(Views.OtherRecipes(otherView(), otherView().stages[1], ctx)) do
        for _, text in ipairs({ r.text or "", r.right or "", r.right2 or "", r.sub or "", r.button and r.button.text or "" }) do
            if text:find("[\128-\255]") then T.check("other recipes text is plain ASCII", false, text) end
            if text:find("|", 1, true) then T.check("other recipes text: no colour codes, colours are fields", false, text) end
        end
    end
end)

-- A trainer's fee nobody has told LazyProf is said wherever a fee would stand.
T.section("a fee not known", function()
    local function view(info, profile, second)
        local boots = recipe(1, "Boots", 143, 200, 210, 220, { unlearned = true, sourceInfo = info })
        local cape = recipe(2, "Cape", 150, 200, 210, 220, { unlearned = true, sourceInfo = second })
        local other = { recipe = recipe(3, "Hood", 143, 200, 210, 220, { unlearned = true, sourceInfo = info }),
            score = 1, color = "orange", expectedSkillups = 1, craftCost = 300 }
        local steps = { step(boots, 143, 150, 7, 700, { alternatives = { other } }) }
        if second then steps[2] = step(cape, 150, 160, 10, 2000) end
        return shopView(makePath({ targetSkill = second and 160 or 150, complete = true, gaps = {}, steps = steps }), { profile = profile })
    end
    local function find(rows, key, value)
        for _, row in ipairs(rows) do if row[key] == value then return row end end
    end
    local function receipt(v)
        for _, line in ipairs(Views.Receipt(v)) do if line.key == "feeunknown" then return line end end
    end
    local v = view({ type = "trainer" })
    T.eq("the step's learn strip", find(Views.Path(v, {}), "box", "learn").right, "fee not known")
    local line = receipt(v)
    T.eq("under the cost", line and line.note, "Not counted: what learning Boots costs (fee not known)")
    T.check("in orange", line and line.color[1] == 1 and line.color[2] == 0.5)
    local rows = Views.Shopping(v, {})
    T.eq("the shopping list's Learn frame", find(rows, "text", "Learn").right, "not known")
    T.eq("its row", find(rows, "text", "Boots").cols[4], "not known")
    T.eq("the list's title counts it", Views.ListTitle(v, "shopping").right, "1 reagent and 1 recipe to buy")
    local tip = {}
    for _, l in ipairs(Views.ArrowTooltip(v)) do tip[#tip + 1] = l.text .. (l.right and (" " .. l.right) or "") end
    tip = table.concat(tip, "\n")
    T.check("the arrow's tooltip", tip:find("Learn Boots fee not known", 1, true) and tip:find("Not counted: what learning", 1, true), tip)
    local pick
    for _, row in ipairs(Views.OtherRecipes(v, v.stages[2], {})) do
        if row.kind == "pick" and row.text and row.text:find("Hood", 1, true) then pick = row end
    end
    T.check("another recipe that would have to be learned", pick and pick.sub and pick.sub:find("to learn, fee not known", 1, true), pick and pick.sub)

    v = view({ type = "trainer" }, nil, { type = "vendor", cost = 500 })
    rows = Views.Shopping(v, {})
    T.eq("one of two known: the Learn frame has what is known", find(rows, "text", "Learn").right, "5s")
    T.eq("the other is named", receipt(v).note, "Not counted: what learning Boots costs (fee not known)")
    v = view({ type = "trainer" }, nil, { type = "trainer" })
    T.eq("two not known", receipt(v).note, "Not counted: what learning Boots and Cape costs (fees not known)")

    v = view({ type = "trainer", cost = 400 })
    T.eq("a known fee: no such line", receipt(v), nil)
    T.eq("a known fee: on the strip", find(Views.Path(v, {}), "box", "learn").right, "4s")
    T.eq("a fee of nothing is known", receipt(view({ type = "trainer", cost = 0 })), nil)
    T.eq("paid with a currency: that is its price", receipt(view({ type = "vendor", currency = { name = "Favor", amount = 3 } })), nil)
    T.eq("owned: nothing to pay", receipt(view({ type = "inventory", location = { type = "bags" } })), nil)
    -- Where the source may not be named the strip stays as it is; the total still says it.
    v = view({ type = "trainer" }, "VANILLA")
    T.eq("VANILLA: the strip names nothing", find(Views.Path(v, {}), "box", "learn").right, nil)
    T.check("VANILLA: the total says it", receipt(v) ~= nil)
end)

-- What it costs, as three boxes that read as one sum: the receipt's lines
-- reshaped, never an amount worked out a second way.
T.section("cost boxes", function()
    local function sold(mode)
        return { mode = mode, values = {}, sources = {}, rank = {}, loading = 0, loadingItems = {} }
    end
    -- The screenshots' account (Leatherworking 282): spend 65g 49s 63c of
    -- which recipes 4g 20s 15c, 32g 34s 26c back from a vendor, the stock
    -- saves 1g 2s 16c. opts.account changes any of it.
    local function costView(opts)
        opts = opts or {}
        local path = suedePath({ sale = sold(opts.mode or "vendor") })
        if opts.gaps then
            path.complete, path.gaps = false, { { from = 295, to = 300, reason = "no recipe" } }
        end
        local view = shopView(path, { inventory = SUEDE_STOCK, liveCap = 300, margin = opts.margin,
            saleLoading = opts.saleLoading })
        local a = view.account
        a.spend, a.reagents, a.recipes, a.sale, a.stockSaves = 654963, 612948, 42015, 323426, 10216
        for k, v in pairs(opts.account or {}) do a[k] = v end
        view.priceLines = opts.priceLines
        return view
    end
    local function amountLines(lines)
        local out = {}
        for _, line in ipairs(lines) do
            if line.amount then out[#out + 1] = line end
        end
        return out
    end
    local function noteTexts(box)
        local out = {}
        for _, note in ipairs(box.notes) do
            out[#out + 1] = note.text or (note.label .. " " .. note.amount)
        end
        return table.concat(out, ", ")
    end

    local view = costView()
    local c = Views.CostBoxes(view)
    T.eq("cost: three boxes", #c.boxes, 3)
    T.eq("cost: the sum's signs", table.concat(c.operators, " "), "- =")
    T.eq("cost: spend", c.boxes[1].caption .. " " .. c.boxes[1].amount, "You spend 65g 49s 63c")
    T.eq("cost: its parts", c.boxes[1].notes[1].label .. " " .. c.boxes[1].notes[1].amount .. ", " ..
        c.boxes[1].notes[2].label .. " " .. c.boxes[1].notes[2].amount, "reagents 61g 29s 48c, recipes 4g 20s 15c")
    T.eq("cost: back, without a minus", c.boxes[2].amount, "32g 34s 26c")
    T.eq("cost: the result", c.boxes[3].caption .. " " .. c.boxes[3].amount .. " " .. tostring(c.boxes[3].strong), "Net cost 33g 15s 37c true")
    -- (A label and an amount: in a narrow box the amount moves whole to a
    -- line of its own instead of wrapping inside it.)
    T.eq("cost: its note, the amount apart", tostring(c.boxes[3].notes[1].label) .. " | " .. tostring(c.boxes[3].notes[1].amount),
        "your own stock saves | 1g 2s 16c")
    T.check("cost: not a text that wraps", c.boxes[3].notes[1].text == nil)
    T.eq("cost: the title's right", c.right, "to reach 300")
    -- the same amounts as the receipt, whatever the account
    for i, line in ipairs(amountLines(Views.Receipt(view))) do
        T.eq("cost: box " .. i .. " is the receipt's amount", c.boxes[i].amount, (line.amount:gsub("^%-", "")))
    end
    T.eq("cost: the title", c.title, "What it costs")
    T.eq("cost: the boxes by key", c.boxes[1].key .. "," .. c.boxes[2].key .. "," .. c.boxes[3].key, "spend,back,net")
    T.eq("cost: back's note says how the crafts were sold", noteTexts(c.boxes[2]), "crafts sold to a vendor")
    T.eq("cost: money that comes back is green", table.concat(c.boxes[2].amountColor, ","), "0.4,1,0.4")
    T.eq("cost: a net cost is gold", table.concat(c.boxes[3].amountColor, ","), "1,0.82,0")
    T.check("cost: only the result is the strong box", not c.boxes[1].strong and not c.boxes[2].strong)
    T.eq("cost: no footnotes here", #c.footnotes, 0)

    -- The same amounts as the receipt for other accounts too.
    local accounts = {
        { account = { sale = 700000 } },                         -- a gain
        { account = { recipes = 0, reagents = 654963 } },        -- no recipe to buy
        { mode = "none" },                                       -- sale values not counted
        { gaps = true },
        { account = { sale = 0 }, saleLoading = 2 },             -- nothing known yet
    }
    for n, opts in ipairs(accounts) do
        local v = costView(opts)
        local boxes, lines = Views.CostBoxes(v).boxes, amountLines(Views.Receipt(v))
        T.eq("account " .. n .. ": one box per amount", #boxes, #lines)
        for i, line in ipairs(lines) do
            T.eq("account " .. n .. ": box " .. i .. " is the receipt's amount", boxes[i].amount, (line.amount:gsub("^%-", "")))
            T.eq("account " .. n .. ": box " .. i .. " is captioned with its label", boxes[i].caption, line.label)
        end
    end

    -- Sale values not counted: the spend is the only box, and the result.
    c = Views.CostBoxes(costView({ mode = "none" }))
    T.eq("one box: the spend", #c.boxes .. " " .. c.boxes[1].caption, "1 You spend")
    T.eq("one box: it is the result", c.boxes[1].strong, true)
    T.eq("one box: gold, as a result", table.concat(c.boxes[1].amountColor, ","), "1,0.82,0")
    T.eq("one box: no signs", #c.operators, 0)
    T.eq("one box: what the stock saves is a footnote", c.footnotes[1] and c.footnotes[1].text, "Your own stock saves 1g 2s 16c")
    T.eq("one box: in grey", c.footnotes[1] and c.footnotes[1].color[1], 0.7)

    -- A gain.
    c = Views.CostBoxes(costView({ account = { sale = 700000 } }))
    T.eq("a gain: its caption", c.boxes[3].caption, "Net gain")
    T.eq("a gain: what is left over", c.boxes[3].amount, "4g 50s 37c")
    T.eq("a gain: green", table.concat(c.boxes[3].amountColor, ","), "0.4,1,0.4")

    -- No recipe to buy: no parts under the spend; gaps: said under it.
    c = Views.CostBoxes(costView({ account = { recipes = 0, reagents = 654963 } }))
    T.eq("no recipe to buy: nothing under the spend", #c.boxes[1].notes, 0)
    c = Views.CostBoxes(costView({ gaps = true }))
    T.eq("gaps: under the spend, after its parts", noteTexts(c.boxes[1]),
        "reagents 61g 29s 48c, recipes 4g 20s 15c, excluding gaps")
    c = Views.CostBoxes(costView({ gaps = true, account = { recipes = 0, reagents = 654963 } }))
    T.eq("gaps without recipes: only that", noteTexts(c.boxes[1]), "excluding gaps")

    -- Still loading: said under what comes back.
    c = Views.CostBoxes(costView({ saleLoading = 2 }))
    T.eq("loading: said under what comes back", noteTexts(c.boxes[2]), "crafts sold to a vendor, still loading")

    -- The receipt's lines without an amount are footnotes, in order: the
    -- margin, the making line and a price problem (orange).
    local priceLines = { { text = "Prices: TSM 2" },
        { text = "1 reagent has no price at all - scan the auction house (needs TSM or Auctionator).", problem = true } }
    view = costView({ margin = 15, priceLines = priceLines })
    c = Views.CostBoxes(view)
    local notes = {}
    for _, line in ipairs(Views.Receipt(view)) do
        if not line.amount then notes[#notes + 1] = line.note end
    end
    local feet = {}
    for _, foot in ipairs(c.footnotes) do feet[#feet + 1] = foot.text end
    T.eq("footnotes: the receipt's note lines, in order", table.concat(feet, " / "), table.concat(notes, " / "))
    T.eq("footnotes: the margin and the problem", table.concat(feet, " / "),
        "Includes 15% spare crafts / 1 reagent has no price at all - scan the auction house (needs TSM or Auctionator).")
    T.eq("footnotes: the problem in orange", table.concat(c.footnotes[2].color, ","), "1,0.5,0")
    -- (The making line: 10 Shirts made from Bolt the list makes of Cloth.)
    local shirt = recipe(20, "Shirt", 100, 150, 160, 170, { reagents = { { itemId = BOLT, count = 2, name = "Bolt" } } })
    local making = shopView(makePath({ complete = true, gaps = {}, currentSkill = 100, actualSkill = 100,
        prices = { [BOLT] = 500, [CLOTH] = 100 }, steps = { step(shirt, 100, 110, 10, 0) } }))
    c = Views.CostBoxes(making)
    T.eq("footnotes: the making line", c.footnotes[1] and c.footnotes[1].text, "Making 20 Bolt yourself saves 40s")

    -- Nothing to show: no boxes.
    for name, v in pairs({ ["no path"] = {}, ["no account"] = { path = makePath() },
            ["nothing left"] = shopView(makePath({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true,
                actualSkill = 300, currentSkill = 300 })) }) do
        c = Views.CostBoxes(v)
        T.eq(name .. ": no boxes", #c.boxes .. " " .. #c.operators .. " " .. #c.footnotes, "0 0 0")
    end
end)

T.section("crafts list", function()
    local toggled = {}
    local ctx = {
        onToggleExpand = function(stage, open) toggled[#toggled + 1] = { stage = stage, open = open } end,
        onShowRecipe = function() end, onOtherRecipes = function() end, onResetPin = function() end,
    }
    local function lwView(opts)
        opts = opts or {}
        opts.inventory = opts.inventory or LW_STOCK
        opts.liveCap = opts.liveCap or 300
        return shopView(opts.path or leatherPath(), opts)
    end
    local function find(rows, needle)
        for i, r in ipairs(rows) do
            if r.text and r.text:find(needle, 1, true) then return r, i end
        end
    end

    local view = lwView()
    local rows = Views.Path(view, ctx)
    T.eq("title: recipes and crafts", Views.ListTitle(view, "path").right, "2 recipes, 8 crafts")
    T.eq("craft 1: its number", rows[1].badge.text, "1")
    T.eq("craft 1: how many of what", rows[1].text, "7x Wild Leather Leggings")
    T.eq("craft 1: skill and cost", plain(rows[1].sub) .. " | " .. rows[1].amount, "Skill 250 to 254 - yellow all the way | 7s")
    T.check("craft 1: closed although the player is on it", rows[1].open == false)
    T.eq("craft 1: the crafted item's icon", rows[1].icon, "Interface\\Icons\\INV_Misc_QuestionMark")
    T.eq("craft 1: what it uses", chipTexts(rows, "step:1"), "112 Thick Leather [ok] / 14 Wildvine [buy 14] / 14 Cured Thick Hide [ok]")
    T.eq("craft 2: its number", rows[3].badge.text, "2")
    T.eq("craft 2: how many of what", rows[3].text, "1x Blue Suede Shoes")
    T.eq("craft 2: cost", rows[3].amount, "43s 18c")
    T.eq("craft 2: what it uses", chipTexts(rows, "step:2"), "8 Rugged Leather [ok] / 1 Rune Thread [buy 1] / 1 Blue Dye [buy 1]")
    T.eq("last: how to see more", rows[5].text, "Details shows a step's costs and its other recipes.")
    T.eq("nothing else", #rows, 5)

    rows[2].onClick("LeftButton")
    T.check("a click on the reagents opens the craft", #toggled == 1 and toggled[1].open == true
        and toggled[1].stage == rows[1].stage)

    -- Opened by the player: its details follow the step's row.
    rows = Views.Path(lwView({ expanded = { ["craft:60"] = true } }), ctx)
    T.check("opened: open", rows[1].open == true)
    T.check("opened by its place: open", Views.Path(lwView({ expanded = { ["craft:60"] = 1 } }), ctx)[1].open == true)
    T.eq("opened: the reagent table follows the step's row", rows[2].text, "Reagent")

    -- The profession window hides the recipe: the arrow cannot point at it,
    -- and the closed craft says why.
    -- (The window sets hiddenRecipeId for a recipe still to learn: the run
    -- with its "Learn first" strip says it, opened or closed.)
    local unlearned = {}
    for k, v in pairs(LEGS) do unlearned[k] = v end
    unlearned.learned = false
    unlearned._sourceInfo = { type = "trainer", cost = 100, npcName = "Any Leatherworking Trainer" }
    local hiddenPath = leatherPath()
    hiddenPath.steps[1].recipe = unlearned
    view = lwView({ path = hiddenPath })
    view.hiddenRecipeId = 60
    rows = Views.Path(view, ctx)
    T.eq("fixture: learn strip, then reagents", kinds({ rows[1], rows[2], rows[3] }), "step,line,chips")
    T.check("hidden recipe: said in the closed craft", rows[4].text:find("hides unlearned recipes", 1, true) ~= nil)
    T.eq("hidden recipe: in its frame", rows[4].card, "step:1")
    T.eq("hidden recipe: in orange", rows[4].color[2], 0.5)
    -- A rank step splits the recipe into two runs: said once, in the run
    -- that is learned first.
    local hiddenGloves = {}
    for k, v in pairs(A) do hiddenGloves[k] = v end
    hiddenGloves.learned = false
    hiddenGloves._sourceInfo = { type = "trainer", cost = 100, npcName = "Any Tailoring Trainer" }
    local split = makePath()
    split.steps[1].recipe, split.steps[2].recipe = hiddenGloves, hiddenGloves
    view = shopView(split, { liveCap = 150 })
    view.hiddenRecipeId = 1
    local hints, firstChips = 0, nil
    for i, r in ipairs(Views.Path(view, ctx)) do
        if r.kind == "chips" and r.stage.recipe == hiddenGloves and not firstChips then firstChips = i end
        if r.text and r.text:find("hides unlearned recipes", 1, true) then
            hints = hints + 1
            T.eq("split recipe: the hint follows the first run's reagents", i, firstChips + 1)
        end
    end
    T.eq("split recipe: the hint once", hints, 1)
    -- One key for both runs of the split recipe; which of them is open is
    -- the run's place among them, counted from 1.
    local function glovesOpen(expanded)
        local v = shopView(makePath(), { liveCap = 150, expanded = expanded })
        local out = {}
        for _, r in ipairs(Views.Path(v, ctx)) do
            if r.kind == "step" and r.stage.recipe == A then out[#out + 1] = tostring(r.open) end
        end
        return table.concat(out, "/"), v
    end
    T.eq("split recipe: the second run open alone", (glovesOpen({ ["craft:1"] = 2 })), "false/true")
    T.eq("split recipe: the first run open alone", (glovesOpen({ ["craft:1"] = 1 })), "true/false")
    T.eq("split recipe: a stored true is the first", (glovesOpen({ ["craft:1"] = true })), "true/false")
    local _, splitView = glovesOpen({})
    local places, order = Views.RunPlaces(splitView.stages), {}
    for _, stage in ipairs(splitView.stages) do
        if stage.kind == "craft" then order[#order + 1] = Views.RowKey(stage) .. "=" .. places[stage] end
    end
    T.eq("run places: each run's place among the runs of its recipe", table.concat(order, ","),
        "craft:1=1,craft:1=2,craft:2=1,craft:3=1")
    view = lwView({ path = hiddenPath, expanded = { ["craft:60"] = true } })
    view.hiddenRecipeId = 60
    local said = 0
    for _, r in ipairs(Views.Path(view, ctx)) do
        if r.text and r.text:find("hides unlearned recipes", 1, true) then said = said + 1 end
    end
    T.eq("hidden recipe: once when the craft is open", said, 1)

    -- The shopping list makes the reagent instead of buying it.
    view = lwView()
    view.missing = { rows = { { itemId = 8153, crafted = true } } }
    T.check("made by the list: make, not buy",
        chipTexts(Views.Path(view, ctx), "step:1"):find("14 Wildvine [make 14]", 1, true) ~= nil)

    -- A reagent to buy with no price.
    rows = Views.Path(shopView(makePath(), {}), ctx)
    local dust
    for _, r in ipairs(rows) do
        if r.kind == "chips" then
            for _, c in ipairs(r.chips) do
                if c.text == "60 Odd Dust" then dust = c end
            end
        end
    end
    T.check("no auction price: the chip says to get it yourself, in orange", dust ~= nil and dust.tag == "get 60" and dust.color[2] == 0.5)

    -- Numbers count craft runs only: a rank step between two runs of one
    -- recipe makes them two numbered crafts; rank and gap rows have none.
    view = shopView(makePath(), { liveCap = 150 })
    rows = Views.Path(view, ctx)
    local numbers, unnumbered = {}, true
    for _, r in ipairs(rows) do
        if r.kind == "step" then numbers[#numbers + 1] = r.badge.text end
        if r.stage and (r.stage.kind == "rank" or r.stage.kind == "gap") and r.badge then unnumbered = false end
    end
    T.eq("numbers: one per craft run, in order", table.concat(numbers, ","), "1,2,3,4")
    T.check("numbers: none on rank and gap rows", unnumbered)
    local index = Views.CraftIndex(view.stages)
    T.eq("title: from the craft index", Views.ListTitle(view, "path").right,
        string.format("%d recipes, %d crafts", index.recipes, view.summary.crafts))
    T.eq("craft index: three recipes, 69 crafts", index.recipes .. "," .. index.crafts, "3,69")
    -- A bridge run: its title is the recipe as any step's is; why a green
    -- recipe is there ends its skill line (which wraps), not its title.
    local bridge = find(rows, "x Shirt")
    T.eq("a bridge run: its title is the plain recipe", bridge.text, "20x Shirt")
    T.check("a bridge run: its skill line ends saying why",
        bridge.sub:sub(-#" (no better recipe)") == " (no better recipe)", bridge.sub)
    T.check("a bridge run: the skill line still starts with the range", bridge.sub:find("^Skill 160 to 180 %- ") ~= nil, bridge.sub)
    T.check("fixture: an ordinary run's skill line says nothing of it",
        find(rows, "x Gloves").sub:find("no better recipe", 1, true) == nil)

    -- Spare crafts: the counts are the shown ones.
    view = lwView({ margin = 15 })
    rows = Views.Path(view, ctx)
    local legs = rows[1].stage
    T.eq("spare crafts: the title counts the shown crafts", Views.ListTitle(view, "path").right,
        string.format("2 recipes, %d crafts", view.summary.crafts))
    T.check("spare crafts: the chips have the shown need",
        chipTexts(rows, "step:1"):find(tostring(legs.materials[2].need) .. " Wildvine", 1, true) ~= nil)

    -- Planned from skill 1: a finished craft keeps its number, dimmed with
    -- its reagents.
    rows = Views.Path(lwView({ path = leatherPath({ actualSkill = 254, planFromOne = true }) }), ctx)
    T.eq("finished: still numbered", rows[1].badge.text, "1")
    T.check("finished: dimmed with its reagents", rows[1].alpha == 0.5 and rows[2].alpha == 0.5)

    T.eq("join: one", Views.JoinAnd({ "1" }), "1")
    T.eq("join: two", Views.JoinAnd({ "1", "4" }), "1 and 4")
    T.eq("join: three", Views.JoinAnd({ "1", "3", "4" }), "1, 3 and 4")
end)

-- The Path tab: a framed step per recipe run, the learn step and the closest
-- alternative folded into its frame, a step opened in place.
T.section("path list", function()
    -- Leatherworking at 117 with the cap at 150: Dark Boots (to learn at a
    -- trainer) 117-125, Shoulders 125-140 (with other recipes that could do
    -- that range), Armor Kit 140-150, the next rank, Barbaric Gloves (pattern
    -- on the auction house) 150-170, then nothing for 170-190.
    local function listPath(opts)
        opts = opts or {}
        local boots = recipe(31, "Dark Boots", 117, 150, 160, 170, { unlearned = true,
            sourceInfo = { type = "trainer", cost = 400, npcName = "Any Leatherworking Trainer" } })
        local shoulders = recipe(32, "Shoulders", 125, 150, 160, 170)
        local kit = recipe(33, "Armor Kit", 140, 165, 175, 185)
        local gloves = recipe(34, "Barbaric Gloves", 150, 170, 180, 190, { unlearned = true,
            sourceInfo = { type = "ah", price = 8500, source = "TSM" } })
        local pants = recipe(35, "Dark Pants", 120, 150, 160, 170)
        local vest = recipe(36, "Vest", 120, 130, 140, 150)     -- yellow from 130: 19 crafts for 125-140
        local fine = recipe(37, "Fine Pants", 120, 150, 160, 170, { unlearned = true, sourceInfo = { type = "vendor", cost = 3000 } })
        fine.source = { type = "vendor" }
        local belt = recipe(38, "Belt", 120, 150, 160, 170)
        local hat = recipe(39, "Hat", 120, 150, 160, 170)
        hat._isUnavailable = true
        local alts = {
            { recipe = shoulders, score = 1, color = "orange", expectedSkillups = 1 },
            { recipe = pants, score = 2, color = "orange", expectedSkillups = 1 },
            { recipe = vest, score = 3, color = "orange", expectedSkillups = 1 },
            { recipe = fine, score = 4, color = "orange", expectedSkillups = 1 },
            { recipe = belt, score = 5, color = "orange", expectedSkillups = 1 },
            { recipe = hat, score = math.huge, color = "orange", expectedSkillups = 1 },
        }
        if opts.scarf then
            -- Cheap, but grey at 134: it cannot do the whole of 125-140.
            alts[#alts + 1] = { recipe = recipe(43, "Scarf", 120, 126, 130, 134), score = 6, color = "orange", expectedSkillups = 1 }
        end
        if opts.onlyScarf then
            alts = { alts[1], alts[#alts] }
        end
        -- The boots make what the shoulders use (item 132): 10 boots, 15 shoulders.
        if opts.bootsMake then boots.itemId = 132 end
        return {
            profession = "Leatherworking", professionKey = "leatherworking", hasProfession = true,
            currentSkill = 117, actualSkill = opts.skill or 117, targetSkill = 190, capSkill = 300, racialBonus = 0,
            milestones = MILESTONES, complete = false, sale = opts.sale,
            prices = { [131] = 100, [132] = 100, [133] = 80, [134] = 105, [135] = opts.pantsPrice or 110,
                       [136] = 150, [137] = 120, [138] = 200, [139] = 50, [143] = 10 },
            steps = {
                step(boots, 117, 121, 5, 0), step(boots, 121, 125, 5, 0),
                step(shoulders, 125, 140, 15, 0, { alternatives = alts }),
                step(kit, 140, 150, 12, 0),
                step(gloves, 150, 170, 24, 0),
            },
            gaps = { { from = 170, to = 190, reason = "no recipe" } },
        }
    end
    -- What is open is kept per recipe (Views.RowKey), so it survives the
    -- run's start moving with the skill.
    local BOOTS_KEY, SHOULDERS_KEY, KIT_KEY = "craft:31", "craft:32", "craft:33"
    local calls = {}
    local ctx = {
        onToggleExpand = function(stage, open) calls[#calls + 1] = "toggle:" .. Views.RowKey(stage) .. ":" .. tostring(open) end,
        onShowRecipe = function(r, skill) calls[#calls + 1] = "recipe:" .. r.name .. ":" .. tostring(skill) end,
        onResetPin = function(stage) calls[#calls + 1] = "reset:" .. Views.RowKey(stage) end,
        onOtherRecipes = function(stage) calls[#calls + 1] = "other:" .. Views.RowKey(stage) .. ":" .. stage.from .. "-" .. stage.to end,
    }
    local function find(rows, needle)
        for i, r in ipairs(rows) do
            if r.text and r.text:find(needle, 1, true) then return r, i end
        end
    end
    -- The close alternative's line (the only row that carries an alternative);
    -- `card`: the one in that step's frame.
    local function closeAlt(rows, card)
        for _, r in ipairs(rows) do
            if r.alt and (not card or r.card == card) then return r end
        end
    end
    local function tipText(row)
        local out = {}
        for _, line in ipairs(row.tooltip) do out[#out + 1] = line.text end
        return table.concat(out, " / ")
    end
    local function closed(extra)
        local expanded = { [BOOTS_KEY] = false }
        for k, v in pairs(extra or {}) do expanded[k] = v end
        return expanded
    end
    local function list(pathOpts, viewOpts)
        viewOpts = viewOpts or {}
        viewOpts.liveCap = viewOpts.liveCap or 150
        viewOpts.expanded = viewOpts.expanded or closed()
        local view = shopView(listPath(pathOpts), viewOpts)
        return Views.Path(view, ctx), view
    end

    T.eq("the closest alternative counts as close within a tenth of the run's cost", Views.CLOSE_ALTERNATIVE, 0.10)

    -- Every step closed.
    local rows, view = list()
    local t = rowLines(rows)
    T.eq("the list title", title(Views.ListTitle(view, "path")), "Your plan | 4 recipes, 61 crafts")
    T.eq("the run the player is on", t[1], "1. 10x Dark Boots [NOW] | Skill 117 to 125 - orange all the way | 10s")
    T.eq("its recipe is still to learn: a strip in its frame", t[2], "  Learn first: trainer | 4s")
    T.eq("then what it uses", t[3], "  10 MatDark Boots [buy 10] (Details)")
    T.eq("a run with a close alternative", t[4], "2. 15x Shoulders | Skill 125 to 140 - orange all the way | 15s")
    T.eq("what it uses", t[5], "  15 MatShoulders [buy 15] (Details)")
    T.eq("the close alternative in its frame, with Compare", t[6], "  Close alternative: Dark Pants, +1s 50c <Compare>")
    T.eq("a plain run", t[7], "3. 12x Armor Kit | Skill 140 to 150 - orange all the way | 9s 60c")
    T.eq("a plain run's uses", t[8], "  12 MatArmor Kit [buy 12] (Details)")
    T.eq("the rank step is a frame of its own", t[9], "Train the next rank before 150")
    T.eq("the run after it", t[10], "4. 24x Barbaric Gloves | Skill 150 to 170 - orange all the way | 25s 20c")
    T.eq("with its pattern on the auction house", t[11], "  Learn first: auction house | 85s")
    T.eq("and its uses", t[12], "  24 MatBarbaric Gloves [buy 24] (Details)")
    T.eq("the gap", t[13], "No recipe for 170-190: train elsewhere or missing data")
    T.eq("the hint", t[14], "Details shows a step's costs and its other recipes.")
    T.eq("nothing else", #t, 14)

    local boots, shoulders, rank, gap = rows[1], rows[4], rows[9], rows[13]
    T.eq("steps: numbered on the rail", boots.badge.text .. "," .. shoulders.badge.text .. "," .. rows[7].badge.text
        .. "," .. rows[10].badge.text, "1,2,3,4")
    T.check("rank and gap rows: no number", rank.badge == nil and gap.badge == nil)
    T.eq("a step's stage", boots.stage, view.stages[2])
    T.eq("difficulty colour at the start (orange)", boots.color[2], 0.5)
    T.eq("the run the player is on is singled out", boots.cardStyle .. "/" .. boots.badge.style .. "/" .. boots.tag,
        "current/current/NOW")
    T.eq("another run is not", shoulders.cardStyle .. "/" .. shoulders.badge.style .. "/" .. tostring(shoulders.tag),
        "plain/plain/nil")
    T.eq("the rows under a step share its frame", rows[2].card .. "," .. rows[3].card, "step:1,step:1")
    T.eq("so does the close alternative", rows[6].card, "step:2")
    T.eq("no mark before a name", shoulders.text, "15x Shoulders")
    T.eq("the learn strip carries the learn step", rows[2].stage.kind, "learn")
    T.check("the learn strip has the learn step's tooltip",
        rows[2].tooltip[1].text == "Learn Dark Boots" and rows[2].tooltip[2].text == "Learn from: any Leatherworking trainer")
    T.eq("rank row: a frame of its own", rank.card, "rank:" .. rank.stage.key)
    T.eq("rank row: gold", rank.color[2], 0.82)
    T.eq("rank row: tooltip is the rank sentence", rank.tooltip[1].text,
        "Your cap is 150. Train the next rank at a Leatherworking trainer before you reach 150.")
    T.eq("gap row: a frame of its own, red-tinted", gap.card .. "/" .. gap.cardStyle, "gap:" .. gap.stage.key .. "/gap")
    T.check("gap row: red", gap.color[1] == 1 and gap.color[2] < 0.6)
    T.check("gap row: no background of its own, and no NOW while the player is elsewhere", gap.bg == nil and gap.right == nil)
    T.eq("gap row: today's tooltip", gap.tooltip[2].text, "No available recipe gives skill-ups in this range.")
    T.eq("craft tooltip: title", boots.tooltip[1].text, "10x Dark Boots")
    T.eq("craft tooltip: how to open", boots.tooltip[#boots.tooltip].text, "Click to open or close")

    -- A click says which state it asks for; the row says which it is in.
    T.eq("a closed step says so", boots.open, false)
    boots.onClick()
    T.eq("a click on a closed step asks to open it", calls[#calls], "toggle:" .. BOOTS_KEY .. ":true")
    rows[2].onClick()
    T.eq("so does a click on its learn strip", calls[#calls], "toggle:" .. BOOTS_KEY .. ":true")
    rows[3].onClick()
    T.eq("so does a click on its reagents", calls[#calls], "toggle:" .. BOOTS_KEY .. ":true")
    rows[3].toggle.onClick()
    T.eq("and on Details", calls[#calls], "toggle:" .. BOOTS_KEY .. ":true")
    local opened = list(nil, { expanded = {} })
    T.eq("the run the player is on is closed while nothing is stored", opened[1].open, false)
    opened[1].onClick()
    T.eq("a click on it asks to open it", calls[#calls], "toggle:" .. BOOTS_KEY .. ":true")
    T.eq("another run is closed while nothing is stored", (find(opened, "Armor Kit")).open, false)
    opened = list(nil, { expanded = { [BOOTS_KEY] = true } })
    opened[1].onClick()
    T.eq("a click on an opened step asks to close it", calls[#calls], "toggle:" .. BOOTS_KEY .. ":false")
    local alt = rows[6]
    T.eq("the close alternative is an alternative of the run", alt.alt.recipe.name, "Dark Pants")
    T.eq("the close alternative's action", alt.action.text, "Compare")
    T.check("the close alternative has no button", alt.button == nil)
    T.eq("in grey", alt.color[1], 0.7)
    alt.action.onClick()
    T.eq("Compare opens the other recipes of that run", calls[#calls], "other:" .. SHOULDERS_KEY .. ":125-140")

    -- Learn strip on the VANILLA profile: no source, no fee.
    rows = list(nil, { profile = "VANILLA" })
    T.eq("VANILLA: the learn strip names no source and no fee", rowLines(rows)[2], "  Learn the recipe first")

    -- Owned stock lowers a run's cost; the cost stays white (its tooltip
    -- says what the stock saved).
    rows = list(nil, { inventory = { [132] = 5 } })
    T.eq("stock: the run costs what is left to buy", rows[4].amount, "10s")
    T.check("stock: in white", rows[4].amountColor == nil)
    T.check("stock: the tooltip says so", tipText(rows[4]):find("You pay: 10s (market price 15s)", 1, true) ~= nil, tipText(rows[4]))
    T.eq("stock: the chips say what is owned and what to buy", rowLines(rows)[5], "  15 MatShoulders [buy 10] (Details)")

    -- A reagent to buy without a price: no made-up cost.
    local unpricedPath = listPath()
    unpricedPath.prices[133] = nil
    rows = Views.Path(shopView(unpricedPath, { liveCap = 150, expanded = closed() }), ctx)
    T.eq("a run with an unpriced reagent shows a question mark", rows[7].amount, "?")
    T.check("in orange", rows[7].amountColor[1] == 1 and rows[7].amountColor[2] == 0.5)

    -- Finished runs (the what-if from skill 1 has them): dimmed, with their
    -- cost and their learn strip - the account still counts them - and no
    -- alternative.
    rows = list({ skill = 141, pantsPrice = 60 })
    t = rowLines(rows)
    T.eq("done: the cost stays", t[1], "1. 10x Dark Boots | Skill 117 to 125 - orange all the way | 10s")
    T.eq("done: dimmed", rows[1].alpha, 0.5)
    T.eq("done: the learn strip stays", t[2], "  Learn first: trainer | 4s")
    T.eq("done: dimmed as well", rows[2].alpha, 0.5)
    T.eq("done: its reagents too", rows[3].alpha, 0.5)
    T.eq("done: no alternative; the next run follows", t[4] .. " / " .. t[5] .. " / " .. t[6],
        "2. 15x Shoulders | Skill 125 to 140 - orange all the way | 15s /   15 MatShoulders [buy 15] (Details) / "
        .. "3. 12x Armor Kit [NOW] | Skill 140 to 150 - orange all the way | 9s 60c")
    T.check("done: the next run is the current one", rows[6].cardStyle == "current" and rows[4].cardStyle == "plain"
        and rows[1].cardStyle == "plain")
    -- The skill is inside the gap: the gap is where the player is.
    rows = list({ skill = 175 })
    local inGap = rows[#rows - 1]
    T.eq("in a gap: NOW at its right", plain(inGap.text) .. " | " .. tostring(inGap.right),
        "No recipe for 170-190: train elsewhere or missing data | NOW")
    T.eq("in a gap: in gold", inGap.rightColor and inGap.rightColor[2], 0.82)
    T.eq("in a gap: still its red frame", inGap.cardStyle, "gap")
    -- A rank step, then a gap: the gap is still where the player is.
    local capGap = makePath({ complete = false, currentSkill = 143, actualSkill = 150, prices = PRICES,
        steps = { step(A, 143, 150, 7, 0), step(B, 170, 180, 10, 0) },
        gaps = { { from = 150, to = 170, reason = "no recipe" } } })
    t = rowLines(Views.Path(shopView(capGap, { liveCap = 150 }), ctx))
    T.eq("rank step before a gap: the rank row", t[3], "Train the next rank before 150")
    T.eq("rank step before a gap: the gap is where the player is", t[4], "No recipe for 150-170: train elsewhere or missing data | NOW")
    -- The rank step is next: the run after it is still the one to craft.
    rows = list({ skill = 150 })
    t = rowLines(rows)
    T.eq("rank step next: it is not marked", t[8], "Train the next rank before 150")
    T.eq("rank step next: the run after it is the current one", t[9],
        "4. 24x Barbaric Gloves [NOW] | Skill 150 to 170 - orange all the way | 25s 20c")

    -- The closest alternative: shown within a tenth of what the run costs
    -- the player, and always when it is cheaper.
    T.check("exactly a tenth dearer: shown", closeAlt((list({ pantsPrice = 110 }))) ~= nil)
    T.check("a copper more than that: not shown", closeAlt((list({ pantsPrice = 111 }))) == nil)
    T.eq("cheaper: always shown, the difference in green", closeAlt((list({ pantsPrice = 60 }))).text,
        "Close alternative: Dark Pants, |cFF66FF66-6s|r")
    T.eq("the same cost", closeAlt((list({ pantsPrice = 100 }))).text, "Close alternative: Dark Pants, same cost")
    -- "What the run costs the player" is its net cost: after what its crafts
    -- sell for. Shoulders: 15s of reagents, 9s back, 6s net. Dark Pants sell
    -- for the same and cost 1s 50c more: inside a tenth of the 15s, outside a
    -- tenth of the 6s.
    local sale = { mode = "vendor", values = { [32] = 60, [35] = 60 }, sources = { [32] = "vendor", [35] = "vendor" } }
    T.check("measured against the net cost, not the gross", closeAlt((list({ sale = sale, pantsPrice = 110 }))) == nil)
    local within = closeAlt((list({ sale = sale, pantsPrice = 104 })))
    T.eq("inside a tenth of the net cost: shown", within and within.text, "Close alternative: Dark Pants, +60c")
    T.check("a copper over: not shown", closeAlt((list({ sale = sale, pantsPrice = 105 }))) == nil)
    -- A recipe that has to be learned first: its fee is part of what the run
    -- costs. Dark Boots: 10s of reagents and 4s at the trainer; an alternative
    -- 1s 20c dearer (eight crafts for the eight points) is inside a tenth of
    -- the 14s, outside a tenth of the 10s.
    local feeRun = listPath()
    feeRun.prices[143] = 190
    feeRun.steps[1].alternatives = {
        { recipe = feeRun.steps[1].recipe, score = 1, color = "orange", expectedSkillups = 1 },
        { recipe = recipe(43, "Sandals", 110, 150, 160, 170), score = 2, color = "orange", expectedSkillups = 1 },
    }
    rows = Views.Path(shopView(feeRun, { liveCap = 150, expanded = closed() }), ctx)
    T.eq("the learn fee counts in what the run costs", closeAlt(rows, "step:1").text, "Close alternative: Sandals, +1s 20c")
    feeRun.prices[143] = 193
    T.check("over a tenth of reagents and fee: not shown",
        closeAlt(Views.Path(shopView(feeRun, { liveCap = 150, expanded = closed() }), ctx), "step:1") == nil)
    -- A run that pays for itself gets no alternative at all: with nothing to
    -- save, the "cheaper" one is the one whose crafts sell for more, and the
    -- list does not chase profit.
    sale = { mode = "vendor", values = { [32] = 100 }, sources = { [32] = "vendor" } }
    T.check("run with no net cost: a dearer alternative is not shown", closeAlt((list({ sale = sale }))) == nil)
    sale = { mode = "vendor", values = { [32] = 100, [35] = 120 }, sources = { [32] = "vendor", [35] = "vendor" } }
    T.check("run with no net cost: nor one that nets less", closeAlt((list({ sale = sale }))) == nil)
    local gain = { mode = "vendor", values = { [32] = 150, [35] = 200 }, sources = { [32] = "vendor", [35] = "vendor" } }
    T.check("run that gains money: none either", closeAlt((list({ sale = gain, pantsPrice = 60 }))) == nil)
    -- Only the best alternative is considered: when that one cannot be
    -- obtained or has no price, none is offered.
    local onlyHat = listPath()
    onlyHat.steps[3].alternatives = { onlyHat.steps[3].alternatives[1], onlyHat.steps[3].alternatives[6] }
    T.eq("fixture: the unobtainable one is cheaper", Stages.Build(onlyHat, {})[2].alternatives[1].costDelta, -750)
    T.check("best alternative unobtainable: none offered",
        closeAlt(Views.Path(shopView(onlyHat, { liveCap = 150, expanded = closed() }), ctx)) == nil)
    local onCooldown = listPath()
    onCooldown.steps[3].alternatives = { onCooldown.steps[3].alternatives[1], onCooldown.steps[3].alternatives[2] }
    onCooldown.steps[3].alternatives[2].leftOut = { seconds = 342000, name = "Dark Pants" }
    T.check("best alternative left out for a long cooldown: none offered",
        closeAlt(Views.Path(shopView(onCooldown, { liveCap = 150, expanded = closed() }), ctx)) == nil)
    local oldPrice = listPath()
    oldPrice.steps[3].alternatives = { oldPrice.steps[3].alternatives[1], oldPrice.steps[3].alternatives[2] }
    oldPrice.steps[3].alternatives[2].old = { { itemId = 135, name = "MatDark Pants" } }
    T.check("best alternative at an old price: none offered",
        closeAlt(Views.Path(shopView(oldPrice, { liveCap = 150, expanded = closed() }), ctx)) == nil)
    oldPrice = listPath()
    oldPrice.steps[3].alternatives[2].old = { { itemId = 135, name = "MatDark Pants" } }
    T.eq("one at an old price stands after those with a current one",
        Stages.Build(oldPrice, {})[2].alternatives[1].recipe.name ~= "Dark Pants", true)
    local noPrice = listPath()
    noPrice.steps[3].alternatives = { noPrice.steps[3].alternatives[1], noPrice.steps[3].alternatives[2] }
    noPrice.prices[135] = nil
    T.check("best alternative without a price: none offered",
        closeAlt(Views.Path(shopView(noPrice, { liveCap = 150, expanded = closed() }), ctx)) == nil)
    -- A run that goes grey inside the range cannot cover it: never offered.
    T.check("an alternative that goes grey inside the run: never offered", closeAlt((list({ onlyScarf = true }))) == nil)
    -- A run whose own cost is not known has nothing to compare with: one of
    -- its two reagents has no price, and against the part that is known the
    -- alternative would look close.
    local unknownRun = listPath({ pantsPrice = 110 })
    unknownRun.steps[3].recipe.reagents = { { itemId = 132, count = 1, name = "MatShoulders" }, { itemId = 144, count = 1, name = "Odd Thread" } }
    rows = Views.Path(shopView(unknownRun, { liveCap = 150, expanded = closed() }), ctx)
    T.eq("fixture: the run's cost is not known", rows[4].amount, "?")
    T.check("unpriced run: no close alternative", closeAlt(rows) == nil)
    T.eq("unpriced run: its tooltip says why there is no cost", rows[4].tooltip[4].text, "A reagent has no auction price - get it yourself. The cost leaves it out.")
    T.check("unpriced run: and states none", (function()
        for _, line in ipairs(rows[4].tooltip) do
            if line.text:find("Cost", 1, true) or line.text:find("Per craft", 1, true) then return false end
        end
        return true
    end)())
    -- An alternative whose recipe has to be learned says so.
    local learnAlt = listPath()
    for _, itemId in ipairs({ 135, 136, 138 }) do learnAlt.prices[itemId] = 500 end
    learnAlt.prices[137] = 1                                -- Fine Pants: 15c of reagents and 30s to learn
    learnAlt.steps[3].recipe.reagents[1].count = 3          -- Shoulders: 45s
    rows = Views.Path(shopView(learnAlt, { liveCap = 150, expanded = closed() }), ctx)
    T.eq("an alternative to learn names the fee", closeAlt(rows).text, "Close alternative: Fine Pants (learn 30s), |cFF66FF66-14s 85c|r")
    local otherTip = tipText(closeAlt(rows))
    T.check("elsewhere the tooltip names the source", otherTip:find("[!] Unlearned: Vendor", 1, true) ~= nil, otherTip)
    T.check("and the fee", otherTip:find("Includes 30s to learn the recipe", 1, true) ~= nil, otherTip)
    -- On the VANILLA profile the recipe data's sources are not trusted: an
    -- alternative to learn names neither a fee nor where it comes from.
    rows = Views.Path(shopView(learnAlt, { liveCap = 150, expanded = closed(), profile = "VANILLA" }), ctx)
    T.eq("VANILLA: no fee in an alternative's name", closeAlt(rows).text, "Close alternative: Fine Pants (to learn), |cFF66FF66-14s 85c|r")
    local vanillaTip = tipText(closeAlt(rows))
    T.check("VANILLA: its tooltip says unlearned, and no more", vanillaTip:find(" / [!] Unlearned / ", 1, true) ~= nil, vanillaTip)
    T.check("VANILLA: no source in the tooltip", vanillaTip:find("Vendor", 1, true) == nil, vanillaTip)
    T.check("VANILLA: no fee in the tooltip", vanillaTip:find("to learn the recipe", 1, true) == nil, vanillaTip)

    -- A pinned run: the player already chose.
    local pins = {}
    LazyProf.Pins.Add(pins, 125, 140, 32)
    T.check("pinned run: no close alternative", closeAlt((list({ pantsPrice = 60 }, { pins = pins }))) == nil)

    -- The alternative's tooltip says what the line says: cost over the run,
    -- what its crafts sell for, and the net.
    sale = { mode = "vendor", values = { [32] = 50, [35] = 120 }, sources = { [32] = "vendor", [35] = "vendor" } }
    rows = list({ sale = sale })
    T.eq("fixture: the alternative nets less than the run", closeAlt(rows).text, "Close alternative: Dark Pants, |cFF66FF66-9s|r")
    local tip = tipText(closeAlt(rows))
    T.check("alternative tooltip: cost and sale over the run",
        tip:find("About 15 crafts for this run: 16s 50c, sells for 18s", 1, true) ~= nil, tip)
    T.check("alternative tooltip: the net", tip:find("Net gain: 1s 50c", 1, true) ~= nil, tip)
    tip = tipText(closeAlt((list())))
    T.check("alternative tooltip, nothing sells: the cost alone",
        tip:find("About 15 crafts for this run: 16s 50c / ", 1, true) ~= nil and tip:find("Net", 1, true) == nil, tip)

    -- Opened in place, by the player: nothing is open until then.
    T.eq("closed while nothing is stored: the next step follows the reagents",
        rowLines(list(nil, { expanded = {} }))[4], "2. 15x Shoulders | Skill 125 to 140 - orange all the way | 15s")
    rows, view = list(nil, { expanded = { [BOOTS_KEY] = true } })
    t = rowLines(rows)
    T.eq("opened: the learn strip stays, then the reagent table", t[2] .. " / " .. t[3],
        "  Learn first: trainer | 4s /   Reagent | Need,Have,Buy,Cost")
    T.eq("its reagent", t[4], "  MatDark Boots | 10,0,10,10s")
    T.check("the Buy number is white, not red", rows[4].colColors[3][1] == 1 and rows[4].colColors[3][2] == 1)
    -- No row of this table has a mark or a button, so it is laid out without
    -- the mark column: the room goes to the reagent's name.
    T.check("the run's reagent table has no mark column", rows[3].layout == "nomark" and rows[4].layout == "nomark")
    T.eq("still to learn: where", t[5], "  Learn from: any Leatherworking trainer")
    T.eq("and the fee", t[6], "  Cost: 4s")
    T.eq("and the skill", t[7], "  Requires skill 117")
    T.eq("the last row of an opened step: its actions", t[8], "  [Recipe details] (Hide details)")
    T.eq("then the next step", t[9], "2. 15x Shoulders | Skill 125 to 140 - orange all the way | 15s")
    T.eq("every row of the opened step is in its frame", #cardRows(rows, "step:1"), 8)
    T.check("no chips while it is open", inCard(rows, "step:1", "chips") == nil)
    rows[8].buttons[1].onClick()
    T.eq("Recipe details opens the run's recipe", calls[#calls], "recipe:Dark Boots:117")
    rows[8].toggle.onClick()
    T.eq("Hide details asks to close it", calls[#calls], "toggle:" .. BOOTS_KEY .. ":false")
    T.eq("closed by the player: nothing under it but the strip and the reagents",
        rowLines(list(nil, { expanded = { [BOOTS_KEY] = false } }))[4], "2. 15x Shoulders | Skill 125 to 140 - orange all the way | 15s")

    -- Another run opened: its other recipes are a button away.
    rows, view = list(nil, { expanded = closed({ [SHOULDERS_KEY] = true }) })
    t = rowLines(rows)
    T.eq("opened run: no close alternative line, the reagent table", t[5], "  Reagent | Need,Have,Buy,Cost")
    T.check("opened run: no close alternative at all", closeAlt(rows) == nil)
    T.eq("opened run: Recipe details and its other recipes", t[7], "  [Recipe details] [Other recipes (5)] (Hide details)")
    T.eq("then the next step", t[8], "3. 12x Armor Kit | Skill 140 to 150 - orange all the way | 9s 60c")
    local actions = rows[7]
    T.eq("not pressed while the panel shows no step", actions.buttons[2].pressed, false)
    actions.buttons[2].onClick()
    T.eq("Other recipes asks for the panel on that run", calls[#calls], "other:" .. SHOULDERS_KEY .. ":125-140")
    actions.buttons[1].onClick()
    T.eq("Recipe details of that run", calls[#calls], "recipe:Shoulders:125")
    view.otherRecipesFrom = 125
    T.eq("pressed while the panel shows that run", inCard(Views.Path(view, ctx), "step:2", "actions").buttons[2].pressed, true)
    T.check("nothing in the list offers Use", countRows(Views.Path(view, ctx), function(r)
        return r.alt ~= nil or (r.button and r.button.text == "Use") end) == 0)

    -- What the player opened or closed is found again after a skill-up: the
    -- run of the same recipe then starts at another skill.
    T.eq("row key of a craft run: its recipe", Views.RowKey({ kind = "craft", recipe = { id = 31 }, key = "craft:31:117" }), "craft:31")
    T.eq("row key of any other row: its own key", Views.RowKey({ kind = "gap", key = "gap::170" }), "gap::170")
    local later = listPath({ skill = 119 })
    later.currentSkill = 119
    later.steps[1] = step(later.steps[1].recipe, 119, 121, 2, 0)
    local laterView = shopView(later, { liveCap = 150, expanded = { [BOOTS_KEY] = false, [SHOULDERS_KEY] = true } })
    T.eq("fixture: the run's own key moved with the skill", laterView.stages[2].key, "craft:31:119")
    rows = Views.Path(laterView, ctx)
    T.eq("after a skill-up: the run the player closed stays closed", rows[1].text .. ":" .. tostring(rows[1].open), "7x Dark Boots:false")
    local sh = find(rows, "15x Shoulders")
    T.eq("after a skill-up: the run the player opened stays open", sh.text .. ":" .. tostring(sh.open), "15x Shoulders:true")
    T.check("after a skill-up: with its actions", inCard(rows, "step:2", "actions") ~= nil)

    -- A finished run can be opened, but nothing can be changed there: no
    -- other recipes are offered.
    rows = list({ skill = 141 }, { expanded = { [SHOULDERS_KEY] = true, [KIT_KEY] = false } })
    T.eq("finished run, opened: its reagents", rowLines(rows)[5], "  Reagent | Need,Have,Buy,Cost")
    T.eq("finished run, opened: Recipe details only", rowLines(rows)[7], "  [Recipe details] (Hide details)")

    -- A pinned run says so and offers Reset.
    rows = list(nil, { expanded = closed({ [SHOULDERS_KEY] = true }), pins = pins })
    t = rowLines(rows)
    T.eq("pinned: your choice, with Reset", t[5], "  Your choice [Reset]")
    T.check("pinned: Reset at the full size, as wide as its label needs",
        rows[5].button.full == true and rows[5].button.width == nil)
    rows[5].button.onClick()
    T.eq("Reset asks to unpin the run", calls[#calls], "reset:" .. SHOULDERS_KEY)

    -- More options: the cost per craft and the market price (the colours are
    -- on the step's own row).
    rows = list(nil, { expanded = { [BOOTS_KEY] = true }, advanced = true })
    T.eq("more options: the cost per craft", rowLines(rows)[3], "  1s per craft")
    rows = list(nil, { expanded = { [BOOTS_KEY] = true }, advanced = true, inventory = { [131] = 4 } })
    T.eq("more options, with stock: what the run costs at market prices too", rowLines(rows)[3],
        "  60c per craft; 10s at market prices for the run")
    -- A run with a reagent that has no price: no row at all.
    local advancedUnknown = listPath()
    advancedUnknown.prices[131] = nil
    rows = Views.Path(shopView(advancedUnknown, { liveCap = 150, expanded = { [BOOTS_KEY] = true }, advanced = true, inventory = { [131] = 4 } }), ctx)
    T.eq("more options, unpriced run: the reagent to get yourself first", rowLines(rows)[3], "  MatDark Boots: no auction price - get it yourself")
    T.eq("more options, unpriced run: no per-craft line", rowLines(rows)[4], "  Reagent | Need,Have,Buy,Cost")
    rows = list(nil, { expanded = { [BOOTS_KEY] = true }, inventory = { [131] = 4 } })
    T.eq("without more options: straight to the reagents", rowLines(rows)[3], "  Reagent | Need,Have,Buy,Cost")
    T.eq("stock in the reagent table", rowLines(rows)[4], "  MatDark Boots | 10,4,6,6s")

    -- What a craft sells for.
    sale = { mode = "vendor", values = { [31] = 45 }, sources = { [31] = "vendor" } }
    rows = list({ sale = sale }, { expanded = { [BOOTS_KEY] = true } })
    T.eq("sells for, vendor", rowLines(rows)[5], "  Sells for 45c each (vendor)")
    sale = { mode = "auction", values = { [31] = 45 }, sources = { [31] = "auction" } }
    rows = list({ sale = sale }, { expanded = { [BOOTS_KEY] = true } })
    T.eq("sells for, auction", rowLines(rows)[5], "  Sells for 45c each (auction, after the 5% cut)")
    sale = { mode = "auction", values = { [31] = 45 }, sources = { [31] = "vendor" } }
    rows = list({ sale = sale }, { expanded = { [BOOTS_KEY] = true } })
    T.eq("sells for, auction mode but only a vendor value", rowLines(rows)[5], "  Sells for 45c each (vendor)")
    -- Crafts a later run uses are not sold: the run says so (ruling P118).
    sale = { mode = "vendor", values = { [31] = 45 }, sources = { [31] = "vendor" } }
    rows = list({ sale = sale, bootsMake = true }, { expanded = { [BOOTS_KEY] = true } })
    T.eq("used later: under what a craft sells for", rowLines(rows)[6], "  All of these go into later runs and are not sold.")
    -- ...and the run that uses them says where they come from.
    T.eq("made by an earlier run: the chip names it", chipTexts(rows, "step:2"), "15 MatShoulders [from 1, buy 5]")
    T.eq("in white: some is still to buy", table.concat(inCard(rows, "step:2", "chips").chips[1].color, ","), "1,1,1")
    -- When the earlier run makes all of it (15 boots for 15 shoulders), the
    -- chip is ticked and still names the run it comes from.
    local allMade = listPath({ sale = sale, bootsMake = true })
    allMade.steps[1].quantity, allMade.steps[2].quantity = 8, 7
    local madeChip = inCard(Views.Path(shopView(allMade, { liveCap = 150, expanded = closed() }), ctx), "step:2", "chips").chips[1]
    T.eq("made by an earlier run, all of it: ticked and named",
        tostring(madeChip.check) .. " | " .. tostring(madeChip.tag) .. " | " .. madeChip.text, "true | from 1 | 15 MatShoulders")
    T.eq("made by an earlier run, all of it: in green", table.concat(madeChip.color, ","), "0.4,1,0.4")
    T.eq("text: some used later", LazyProf.GuideText.UsedLater(4, 10), "4 of these go into later runs and are not sold.")
    T.eq("text: all used later", LazyProf.GuideText.UsedLater(10, 10), "All of these go into later runs and are not sold.")
    rows = list({ sale = sale }, { expanded = { [BOOTS_KEY] = true } })
    T.check("nothing used later: no such line", find(rows, "later runs") == nil)

    -- Spare crafts.
    rows = list(nil, { expanded = { [BOOTS_KEY] = true }, margin = 15 })
    T.eq("margin: the step shows the larger count", rowLines(rows)[1],
        "1. 12x Dark Boots [NOW] | Skill 117 to 125 - orange all the way | 12s")
    T.check("margin: both counts when opened", find(rows, "10 crafts expected, 12 with spare crafts") ~= nil)

    -- The profession window hides the unlearned recipe: said where it is learned.
    rows, view = list(nil, { expanded = { [BOOTS_KEY] = true } })
    view.hiddenRecipeId = 31
    rows = Views.Path(view, ctx)
    local hint = find(rows, "The profession window hides unlearned recipes")
    T.check("hidden by the profession window's filter: the hint, in the opened step", hint ~= nil and hint.card == "step:1")
    view.hiddenRecipeId = 34
    rows = Views.Path(view, ctx)
    local hints, hintAt = 0, nil
    for i, r in ipairs(rows) do
        if r.text and r.text:find("The profession window hides unlearned recipes", 1, true) then hints, hintAt = hints + 1, i end
    end
    T.check("another recipe hidden: said once, in that run's frame (closed), after its reagents",
        hints == 1 and rows[hintAt].card == "step:4" and rows[hintAt - 1].kind == "chips")

    -- Trainers the player visited: under the learn lines and in the rank tooltip.
    LazyProf.TrainerMemory = { Trainers = function(_, profKey, recipeId)
        if profKey ~= "leatherworking" then return {} end
        return { { name = recipeId and "Bob" or "Ann", zone = "Stormwind", x = 0.53, y = 0.81 } }
    end }
    rows = list(nil, { expanded = { [BOOTS_KEY] = true } })
    local _, at = find(rows, "Trainers you visited that teach it:")
    T.check("visited trainers are named", at ~= nil and rows[at + 1].text == "Bob - Stormwind (53, 81)")
    T.eq("in the step's frame", at and rows[at + 1].card, "step:1")
    local rankRow = find(rows, "Train the next rank")
    T.eq("rank tooltip: visited trainers", rankRow.tooltip[#rankRow.tooltip].text, "  Ann - Stormwind (53, 81)")
    rows = list(nil, { expanded = { [BOOTS_KEY] = true }, profile = "VANILLA" })
    T.check("VANILLA: no trainer is named for a recipe", find(rows, "Trainers you visited that teach it:") == nil)
    -- Barbaric Gloves come from the auction house: no trainer teaches them.
    local auctioned = list(nil, { expanded = closed({ ["craft:34"] = true }) })
    T.check("fixture: the run is open and still to learn", find(auctioned, "Listed on the auction house.") ~= nil)
    T.check("trainers are named only for a trainer-taught recipe", find(auctioned, "Trainers you visited that teach it:") == nil)
    T.eq("VANILLA: the opened run says only to learn it", rowLines(rows)[5], "  Learn the recipe. The recipe details show what is known about it.")
    LazyProf.TrainerMemory = nil

    -- A green recipe bridging a gap says why it is there.
    local bridge = makePath({ complete = true })
    rows = Views.Path(shopView(bridge, { expanded = { ["craft:1"] = false, ["craft:2"] = true } }), ctx)
    T.check("bridge: the sentence", find(rows, "No orange or yellow recipe is available here") ~= nil)
    T.eq("colour changes of a run that crosses a threshold", LazyProf.GuideText.ColorChanges(Stages.Build(bridge)[1]),
        "orange until 150, then yellow")

    -- Nothing left, no path, no stages.
    local done = makePath({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true, actualSkill = 300, currentSkill = 300 })
    T.eq("nothing left: the notice replaces the list", Views.Path(shopView(done), ctx)[1].text,
        "Nothing left: Tailoring is at its cap of 300.")
    T.eq("no path: no rows", #Views.Path({}, ctx), 0)

    for _, r in ipairs(Views.Path(shopView(listPath(), { liveCap = 150, expanded = { [SHOULDERS_KEY] = true }, advanced = true }), ctx)) do
        local texts = { r.text or "", r.right or "", r.sub or "", r.amount or "", r.caption or "" }
        for _, c in ipairs(r.chips or {}) do
            texts[#texts + 1] = c.text
            texts[#texts + 1] = c.tag or ""
        end
        for _, b in ipairs(r.buttons or {}) do texts[#texts + 1] = b.text end
        if r.toggle then texts[#texts + 1] = r.toggle.text end
        if r.action then texts[#texts + 1] = r.action.text end
        for _, text in ipairs(texts) do
            if text:find("[\128-\255]") then T.check("path text is plain ASCII", false, text) end
            if text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):find("|", 1, true) then
                T.check("path text: pipes only in colour codes", false, text)
            end
        end
    end
end)

T.section("shopping rows", function()
    local chosen = {}
    local ctx = { onCraftChoice = function(row, choice) chosen[#chosen + 1] = { row.itemId, choice == nil and "auto" or choice } end }
    -- (The craft / buy button belongs to the advanced controls.)
    local function shop(rows)
        return Views.Shopping({ path = makePath(), missing = { rows = rows }, advanced = true }, ctx)
    end
    local function find(rows, name)
        for _, r in ipairs(rows) do
            if r.text == name then return r end
        end
    end
    local function item(id, name, extra)
        local row = { itemId = id, name = name, need = 10, have = 0, toBuy = 0, cost = 0, sources = {}, craftable = true, crafted = false }
        for k, v in pairs(extra or {}) do row[k] = v end
        return row
    end

    -- Without More options a choice the player made still acts, so its
    -- button stays to show it and undo it; an automatic one has none.
    local plain = Views.Shopping({ path = makePath(), missing = { rows = {
        item(BOLT, "Chosen buy", { choice = "buy" }), item(BAR, "Automatic", {}) } } }, ctx)
    T.eq("more options off: a choice made is shown", find(plain, "Chosen buy").button and find(plain, "Chosen buy").button.text, "I buy it")
    T.check("more options off: an automatic row has no button", find(plain, "Automatic").button == nil)

    -- A crafted reagent can have a part to buy (what other crafted reagents
    -- are made from): the row says how many and what they cost.
    local rows = shop({
        item(1, "Bar", { crafted = true, need = 9, toBuy = 6, cost = 1800, unitPrice = 300, craftQuantity = 3, craftRecipeName = "Smelt Bar", children = {} }),
        item(2, "Bolt", { crafted = true, craftQuantity = 10, craftRecipeName = "Bolt of Cloth", children = {} }),
    })
    T.eq("crafted with a part to buy: the buy count", find(rows, "Bar").cols[3], "6")
    T.eq("crafted with a part to buy: its cost is shown", find(rows, "Bar").cols[4], "18s")
    T.eq("crafted, nothing to buy: no cost", find(rows, "Bolt").cols[4], "")
    T.eq("crafted, nothing to buy: no count", find(rows, "Bolt").cols[3], "-")

    -- The craft / buy button says the choice in force, also when the stock
    -- covers the need and nothing is crafted right now.
    rows = shop({
        item(3, "Chosen craft, covered", { choice = "craft", have = 20 }),
        item(4, "Chosen buy", { choice = "buy", toBuy = 10, cost = 100 }),
        item(5, "Automatic craft", { crafted = true, craftQuantity = 10, children = {} }),
        item(6, "Automatic buy", { toBuy = 10, cost = 100 }),
    })
    local covered = find(rows, "Chosen craft, covered").button
    T.eq("chosen craft, stock covers it: still says craft", covered.text, "I craft it")
    T.check("its tooltip says it was chosen", covered.tooltip[1].text:find("You chose to craft", 1, true) ~= nil, covered.tooltip[1].text)
    T.check("and that nothing needs making now", covered.tooltip[2].text:find("covers", 1, true) ~= nil, covered.tooltip[2].text)
    covered.onClick("LeftButton")
    T.check("a click switches it to buy", chosen[#chosen][1] == 3 and chosen[#chosen][2] == "buy")
    local buy = find(rows, "Chosen buy").button
    T.eq("chosen buy", buy.text, "I buy it")
    T.check("its tooltip", buy.tooltip[1].text:find("You chose to buy", 1, true) ~= nil)
    buy.onClick("LeftButton")
    T.check("a click switches it to craft", chosen[#chosen][2] == "craft")
    T.check("it takes right-clicks", buy.rightClick == true)
    buy.onClick("RightButton")
    T.check("a right-click goes back to automatic", chosen[#chosen][2] == "auto")
    T.eq("automatic craft", find(rows, "Automatic craft").button.text, "I craft it")
    T.check("automatic craft: tooltip", find(rows, "Automatic craft").button.tooltip[1].text:find("automatically", 1, true) ~= nil)
    T.eq("automatic buy", find(rows, "Automatic buy").button.text, "I buy it")
    rows = shop({ item(5, "Set to craft", { crafted = true, craftQuantity = 10, children = {}, alwaysCraft = true }) })
    T.eq("crafted because the settings say so, cheaper or not", find(rows, "Set to craft").button.tooltip[1].text,
        "Chosen automatically: your settings craft what can be crafted.")
end)

-- The Shopping tab: what is left to buy first, dearest first; then what the
-- character makes; then what is already owned; the two sums of the receipt.
T.section("shopping list", function()
    local THREAD, LEATHER, DYE, DUST, SILK = 161, 162, 163, 164, 165
    local shirt = recipe(40, "Shirt", 100, 150, 160, 170, { reagents = {
        { itemId = BOLT, count = 2, name = "Bolt" }, { itemId = THREAD, count = 1, name = "Thread" } } })
    local hat = recipe(41, "Hat", 110, 150, 160, 170, { unlearned = true, sourceInfo = { type = "ah", price = 8500, source = "TSM" },
        reagents = { { itemId = LEATHER, count = 2, name = "Leather" }, { itemId = DUST, count = 1, name = "Dust" } } })
    local belt = recipe(42, "Belt", 120, 150, 160, 170, { unlearned = true, sourceInfo = { type = "trainer", cost = 400 },
        reagents = { { itemId = DYE, count = 1, name = "Dye" }, { itemId = SILK, count = 3, name = "Silk" } } })
    -- Dust has no price. Ten of each recipe: 20 Bolt (made from 60 Cloth),
    -- 10 Thread, 20 Leather, 10 Dust, 10 Dye, 30 Silk.
    local prices = { [BOLT] = 500, [CLOTH] = 100, [THREAD] = 10, [LEATHER] = 300, [DYE] = 50, [SILK] = 200 }
    local function shopPath()
        return makePath({ complete = true, gaps = {}, currentSkill = 100, actualSkill = 100, prices = prices,
            steps = { step(shirt, 100, 110, 10, 0), step(hat, 110, 120, 10, 0), step(belt, 120, 130, 10, 0) } })
    end
    local stock = { [DYE] = 25, [SILK] = 12 }
    local chosen, shown = {}, {}
    local ctx = {
        onCraftChoice = function(row, choice) chosen[#chosen + 1] = { row.itemId, choice == nil and "auto" or choice } end,
        onShowRecipe = function(r) shown[#shown + 1] = r.name end,
    }
    -- A frame's head as "== <title> | <total>".
    local function texts(rows)
        local out = {}
        for _, r in ipairs(rows) do
            if r.kind == "group" then
                out[#out + 1] = "== " .. r.text .. ((r.right and r.right ~= "") and (" | " .. r.right) or "")
            else
                out[#out + 1] = (r.text or "") .. (r.cols and (" | " .. table.concat(r.cols, ",")) or "")
                    .. (r.button and (" [" .. r.button.text .. "]") or "")
            end
        end
        return out
    end
    local function group(rows, title)
        for _, r in ipairs(rows) do
            if r.kind == "group" and r.text == title then return r end
        end
    end
    local function named(rows, name)
        for i, r in ipairs(rows) do
            if (r.item or r.recipe) and r.text == name then return r, rows[i + 1] end
        end
    end
    local TICK = Views.TICK
    -- (The note under each reagent - what it is for - has its own section,
    -- "shopping notes"; the rows here are read without it.)
    local function withoutNotes(rows)
        local out = {}
        for _, r in ipairs(rows) do
            if not r.note then out[#out + 1] = r end
        end
        return out
    end
    local function shopping(opts)
        opts = opts or {}
        opts.inventory = opts.inventory or stock
        local view = shopView(shopPath(), opts)
        return withoutNotes(Views.Shopping(view, ctx)), view
    end

    local rows, view = shopping()
    local t = texts(rows)
    T.eq("the Buy frame first, its total at its head", t[1], "== Buy | 1g 57s")
    T.eq("table header", t[2], "Reagent | Need,Have,Buy,Cost")
    T.check("the shopping table keeps its mark column", rows[2].layout == nil)
    T.eq("to buy, dearest first (same cost: by name)", t[3], "Cloth | 60,0,60,60s")
    T.eq("second", t[4], "Leather | 20,0,20,60s")
    T.eq("third, partly owned", t[5], "Silk | 30,12,18,36s")
    T.eq("the cheapest priced one", t[6], "Thread | 10,0,10,1s")
    T.eq("then what the character makes", t[7], "Bolt | 20,0,-,")
    T.eq("with what it is made from beneath", t[8], "Cloth | 60,,,")
    T.eq("then what is already owned, under its title", t[9] .. " / " .. t[10], "You already have / Dye | 10,25," .. TICK .. ",-")
    T.eq("a reagent without an auction price: a frame of its own, no total", t[11], "== Get yourself (no auction price)")
    T.eq("in it, its Cost cell empty", t[12], "Dust | 10,0,10,")
    T.eq("then the Learn frame, its total at its head", t[13], "== Learn | 89s")
    T.eq("a recipe to learn: its name and price", t[14], "Belt | ,,,4s")
    T.eq("by name", t[15], "Hat | ,,,85s")
    T.eq("nothing else", #t, 15)
    -- Where a recipe comes from and the step it is for, under it.
    local _, note = named(Views.Shopping(view, ctx), "Belt")
    T.eq("a recipe's note: where from, and its step", note.text .. " " .. table.concat(note.badges, ","), "trainer, for step 3")
    _, note = named(Views.Shopping(view, ctx), "Hat")
    T.eq("the other recipe's", note.text .. " " .. table.concat(note.badges, ","), "auction house, for step 2")

    -- The two totals are the receipt's two parts.
    T.eq("Buy's total is the account's reagents", copper(group(rows, "Buy").right), view.account.reagents)
    T.eq("Learn's total is the account's recipes", copper(group(rows, "Learn").right), view.account.recipes)
    T.eq("and the receipt says the same", Views.Receipt(view)[1].note, "reagents 1g 57s + recipes 89s")
    local costs, fees = 0, 0
    for _, r in ipairs(rows) do
        if r.item then costs = costs + (r.item.cost or 0) end
        if r.recipe then fees = fees + (copper(r.cols[4]) or 0) end
    end
    T.eq("the Cost column adds up to the reagents total", costs, view.account.reagents)
    T.eq("the recipe rows add up to the recipes total", fees, copper(group(rows, "Learn").right))

    -- Colours: nothing red; Have is green when it covers Need; owned rows dimmed.
    local silk, dye, dust, bolt = rows[5], rows[10], rows[12], rows[7]
    T.check("the Buy number is white", silk.colColors[3][1] == 1 and silk.colColors[3][2] == 1 and silk.colColors[3][3] == 1)
    T.check("Have is white while it does not cover Need", silk.colColors[2][1] == 1)
    T.check("Have is green when it does", dye.colColors[2][1] < 1 and dye.colColors[2][2] == 1)
    T.eq("a fully owned row is dimmed", dye.alpha, 0.55)
    T.check("rows to buy are not", silk.alpha == nil or silk.alpha == 1)
    T.check("a missing price is orange", dust.colColors[4][1] == 1 and dust.colColors[4][2] == 0.5)
    T.eq("the child row is indented", rows[8].indent, 14)

    -- The craft / buy button and "Hide what I have" belong to More options.
    T.check("more options off: no craft / buy button", bolt.button == nil)
    rows = shopping({ hideOwned = true })
    T.check("more options off: hide-owned does not act (its checkbox is hidden)",
        texts(rows)[9] == "You already have" and texts(rows)[10] == "Dye | 10,25," .. TICK .. ",-")
    rows = shopping({ advanced = true })
    t = texts(rows)
    T.eq("more options on: the button, on a reagent the character can make", t[7], "Bolt | 20,0,-, [I craft it]")
    T.check("and on no other row", rows[3].button == nil and rows[10].button == nil and rows[12].button == nil)
    rows[7].button.onClick("LeftButton")
    T.check("its click switches the choice", chosen[#chosen][1] == BOLT and chosen[#chosen][2] == "buy")
    rows = shopping({ advanced = true, hideOwned = true })
    t = texts(rows)
    T.eq("more options on, hide-owned: owned rows and their title go", t[9], "== Get yourself (no auction price)")
    T.eq("and the Learn frame follows", t[11], "== Learn | 89s")
    T.eq("crafted rows stay", t[7], "Bolt | 20,0,-, [I craft it]")
    T.eq("the total stays", t[1], "== Buy | 1g 57s")

    -- A recipe row opens the recipe; its tooltip says how to learn it.
    rows = shopping()
    rows[15].onClick()
    T.eq("a click on a recipe row opens the recipe", shown[#shown], "Hat")
    T.eq("recipe row tooltip", rows[15].tooltip[2].text, "Listed on the auction house.")
    _, note = named(Views.Shopping(view, ctx), "Hat")
    note.onClick()
    T.eq("so does a click on its note", shown[#shown], "Hat")

    -- VANILLA: the recipe data's sources are not trusted, so none is named;
    -- the amounts stay, because the receipt has to add up from these rows.
    rows = shopping({ profile = "VANILLA" })
    t = texts(rows)
    T.eq("VANILLA: recipe and price only", t[14], "Belt | ,,,4s")
    T.eq("VANILLA: second", t[15], "Hat | ,,,85s")
    T.eq("VANILLA: the total is unchanged", t[13], "== Learn | 89s")
    T.eq("VANILLA: the tooltip names no source", rows[15].tooltip[2].text,
        "Learn the recipe. The recipe details show what is known about it.")
    _, note = named(Views.Shopping(shopView(shopPath(), { inventory = stock, profile = "VANILLA" }), ctx), "Hat")
    T.eq("VANILLA: the note names only the step", note.text .. " " .. table.concat(note.badges, ","), "for step 2")

    -- A recipe paid for with a currency costs something too: it has a row.
    -- The currency is named with where the recipe comes from, never in the
    -- cost column (it does not fit there, and the column is gold that adds
    -- up); the gold total is unchanged.
    local cape = recipe(44, "Cape", 130, 150, 160, 170, { unlearned = true,
        sourceInfo = { type = "vendor", cost = 0, currency = { name = "Merchant's Favor", amount = 5 } },
        reagents = { { itemId = THREAD, count = 1, name = "Thread" } } })
    local gown = recipe(45, "Gown", 140, 150, 160, 170, { unlearned = true,
        sourceInfo = { type = "vendor", cost = 1200, currency = { name = "Merchant's Favor", amount = 2 } },
        reagents = { { itemId = THREAD, count = 1, name = "Thread" } } })
    local favor = shopPath()
    favor.steps[#favor.steps + 1] = step(cape, 130, 140, 10, 0)
    favor.steps[#favor.steps + 1] = step(gown, 140, 150, 10, 0)
    local favorView = shopView(favor, { inventory = stock })
    rows = Views.Shopping(favorView, ctx)
    local row
    row, note = named(rows, "Cape")
    T.eq("currency recipe: a row, no cost", texts({ row })[1], "Cape | ,,,")
    T.eq("currency recipe: the currency with the source", note.text .. " " .. table.concat(note.badges, ","),
        "vendor, 5 Merchant's Favor, for step 4")
    row, note = named(rows, "Gown")
    T.eq("gold and currency: the gold in the price's place", texts({ row })[1], "Gown | ,,,12s")
    T.eq("gold and currency: the currency with the source", note.text, "vendor, 2 Merchant's Favor, for step")
    for _, r in ipairs(rows) do
        if r.recipe then
            T.check("no currency in the cost column: " .. r.text, r.cols[4] == "" or copper(r.cols[4]) ~= nil, r.cols[4])
        end
    end
    T.eq("the gold total counts gold only", group(rows, "Learn").right, "1g 1s")
    T.eq("which is still the account's recipes amount", favorView.account.recipes, 8500 + 400 + 1200)
    rows = Views.Shopping(shopView(favor, { inventory = stock, profile = "VANILLA" }), ctx)
    _, note = named(rows, "Cape")
    T.eq("VANILLA: the currency note names no source, only what it costs", note.text, "5 Merchant's Favor, for step")

    -- No recipe costs anything: no Learn frame.
    local known = shopPath()
    known.steps = { step(shirt, 100, 110, 10, 0) }
    rows = Views.Shopping(shopView(known), ctx)
    T.eq("no recipes to learn: no Learn frame", group(rows, "Learn"), nil)
    T.eq("no recipes to learn: the Buy frame's total", group(rows, "Buy").right, "61s")

    -- Everything owned.
    rows = shopping({ inventory = { [BOLT] = 20, [THREAD] = 10, [LEATHER] = 20, [DUST] = 10, [DYE] = 10, [SILK] = 30 } })
    t = texts(rows)
    T.eq("nothing to buy: said at the head", t[1], "== Buy | nothing to buy")
    T.eq("no reagent left to buy says so - of reagents only, a recipe still costs", t[2], "No reagents left to buy.")
    T.eq("the owned rows follow, by name", t[4] .. " / " .. t[5] .. " / " .. t[6],
        "You already have / Bolt | 20,20," .. TICK .. ",- / Dust | 10,10," .. TICK .. ",-")
    T.eq("the recipes still cost", group(rows, "Learn").right, "89s")

    -- Owned stock that is not in the bags: collect it first, as before.
    local view2 = shopView(shopPath())
    view2.account = Pathfinder:Account(Stages.ShoppingSteps(view2.stages), { [SILK] = 30 }, { [SILK] = { bank = 30 } }, prices)
    view2.missing = view2.account.missing
    t = texts(Views.Shopping(view2, ctx))
    T.eq("collect first frame", t[1], "== Collect first")
    T.eq("from the bank", t[2], "30x Silk")
    T.eq("then the Buy frame", t[3] .. " / " .. t[4], "== Buy | 1g 26s / Reagent | Need,Have,Buy,Cost")

    -- Without callbacks the list is still drawn; its rows just do nothing.
    local bare = Views.Shopping(shopView(shopPath(), { inventory = stock, advanced = true }), nil)
    T.eq("no callbacks: the same rows", #bare, #Views.Shopping(shopView(shopPath(), { inventory = stock, advanced = true }), ctx))
    local clickable = 0
    for _, r in ipairs(bare) do
        if r.onClick or r.button then clickable = clickable + 1 end
    end
    T.eq("no callbacks: nothing to click", clickable, 0)

    -- No reagents at all, nothing left.
    T.eq("no reagents needed", table.concat(texts(Views.Shopping({ path = makePath(), missing = { rows = {} } }, ctx)), " / "),
        "== Buy | nothing to buy / No reagents needed in this path.")
    local done = makePath({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true, actualSkill = 300, currentSkill = 300 })
    T.eq("nothing left: the notice", Views.Shopping(shopView(done), ctx)[1].text, "Nothing left: Tailoring is at its cap of 300.")
end)

-- Every reagent of the Shopping tab says which craft wants it, by the
-- Crafts tab's numbers (the 2026-11-26 case: Rune Thread and Blue Dye are for
-- the shoes).
T.section("shopping notes", function()
    local function noteAfter(rows, name)
        for i, r in ipairs(rows) do
            if r.item and r.text == name then
                local nxt = rows[i + 1]
                return (nxt and nxt.note) and nxt or nil, r
            end
        end
    end

    -- A note as "<text> [<badges>]<after>".
    local function said(note)
        if not note then return nil end
        return note.text .. (note.badges and (" [" .. table.concat(note.badges, ",") .. "]") or "") .. (note.after or "")
    end

    local view = shopView(leatherPath(), { inventory = LW_STOCK, liveCap = 300 })
    local rows = Views.Shopping(view, {})
    local note, row = noteAfter(rows, "Rune Thread")
    T.eq("one craft: its number", said(note), "for step [2]")
    T.check("a sub-line under the row", note ~= nil and note.kind == "line" and note.sub == true
        and note.indent == 16 and note.height == 14 and note.item == nil)
    T.check("same background as its row", note ~= nil and note.bg == row.bg)
    T.check("in its row's frame", note ~= nil and note.card == row.card and row.card == "buy")
    T.eq("the other craft", said((noteAfter(rows, "Wildvine"))), "for step [1]")
    note, row = noteAfter(rows, "Thick Leather")
    T.eq("an owned reagent too", said(note), "for step [1]")
    T.check("dimmed with its row", note ~= nil and note.alpha == 0.55 and row.alpha == 0.55)
    local tip = {}
    for _, line in ipairs((noteAfter(rows, "Rune Thread")).tooltip) do tip[#tip + 1] = line.text end
    tip = table.concat(tip, " / ")
    T.check("tooltip: which crafts use it, and how many", tip:find("Used by: /   2. Blue Suede Shoes: 1", 1, true) ~= nil, tip)
    T.check("the row's tooltip says it too", select(2, noteAfter(rows, "Rune Thread")).tooltip ~= nil)

    -- One recipe in two runs (a rank step between them).
    rows = Views.Shopping(shopView(makePath(), { liveCap = 150 }), {})
    T.eq("one recipe, two runs", said((noteAfter(rows, "MatGloves"))), "for steps [1,2]")

    -- Two recipes share a reagent.
    local X = recipe(80, "Xa", 100, 120, 130, 140, { reagents = { { itemId = 301, count = 1, name = "Shared" } } })
    local Y = recipe(81, "Yb", 100, 130, 140, 150, { reagents = { { itemId = 302, count = 1, name = "Own" } } })
    local Z = recipe(82, "Zc", 100, 140, 150, 160, { reagents = { { itemId = 301, count = 1, name = "Shared" } } })
    local shared = makePath({ currentSkill = 100, actualSkill = 100, targetSkill = 130, prices = { [301] = 10, [302] = 10 },
        steps = { step(X, 100, 110, 5, 0), step(Y, 110, 120, 5, 0), step(Z, 120, 130, 5, 0) }, gaps = {} })
    rows = Views.Shopping(shopView(shared, {}), {})
    T.eq("several recipes", said((noteAfter(rows, "Shared"))), "for steps [1,3]")

    -- A reagent only needed to make another one, then also used directly.
    local P = recipe(90, "Pa", 100, 120, 130, 140, { reagents = { { itemId = BOLT, count = 1, name = "Bolt of Linen Cloth" } } })
    local Q = recipe(91, "Qb", 100, 130, 140, 150, { reagents = { { itemId = 401, count = 1, name = "Other" } } })
    local R = recipe(92, "Rc", 100, 140, 150, 160, { reagents = { { itemId = BOLT, count = 1, name = "Bolt of Linen Cloth" } } })
    local boltPath = makePath({ currentSkill = 100, actualSkill = 100, targetSkill = 130, prices = { [BOLT] = 500, [401] = 10 },
        steps = { step(P, 100, 110, 5, 0), step(Q, 110, 120, 5, 0), step(R, 120, 130, 5, 0) }, gaps = {} })
    local stages = Stages.Build(boltPath, {})
    local missing = { rows = {
        { itemId = BOLT, name = "Bolt of Linen Cloth", need = 10, have = 0, toBuy = 0, cost = 0, sources = {}, crafted = true,
          craftQuantity = 10, craftRecipeName = "Bolt of Linen Cloth", children = { { itemId = CLOTH, name = "Linen Cloth", need = 30 } } },
        { itemId = CLOTH, name = "Linen Cloth", need = 30, have = 0, toBuy = 30, cost = 300, unitPrice = 10, sources = {} },
    } }
    rows = Views.Shopping({ path = boltPath, stages = stages, missing = missing }, {})
    T.eq("a crafted reagent: the steps it is for", said((noteAfter(rows, "Bolt of Linen Cloth"))), "for steps [1,3]")
    T.eq("only to make another reagent: no badges", said((noteAfter(rows, "Linen Cloth"))), "to make Bolt of Linen Cloth")
    T.eq("the made reagent's own reagent is in the frame too", rows[#rows].text .. " | " .. rows[#rows].mark .. " | "
        .. rows[#rows].card, "Linen Cloth | in list | buy")
    P.reagents[2] = { itemId = CLOTH, count = 1, name = "Linen Cloth" }
    R.reagents[2] = { itemId = CLOTH, count = 1, name = "Linen Cloth" }
    rows = Views.Shopping({ path = boltPath, stages = Stages.Build(boltPath, {}), missing = missing }, {})
    T.eq("both: the steps, then what it is made into", said((noteAfter(rows, "Linen Cloth"))),
        "for steps [1,3], to make Bolt of Linen Cloth")

    -- Hide what I have hides the notes of the rows it hides.
    view = shopView(leatherPath(), { inventory = LW_STOCK, liveCap = 300, advanced = true, hideOwned = true })
    rows = Views.Shopping(view, {})
    local items, notes = 0, 0
    for _, r in ipairs(rows) do
        if r.item then items = items + 1 end
        if r.note then notes = notes + 1 end
    end
    T.check("hidden rows: no note left behind", items == 3 and notes == 3, items .. " items, " .. notes .. " notes")
end)

-- Without the Syndicator addon only the carried bags count. When bank or
-- alt stock was asked for (the scan's meta.bagsOnly), the player is told in
-- one grey line on top of the Shopping tab, before "Collect first", or the
-- Have column is simply lower without a word.
T.section("shopping: only the bags count says so", function()
    local SILK = 165
    local robe = recipe(50, "Robe", 100, 150, 160, 170, { reagents = { { itemId = SILK, count = 3, name = "Silk" } } })
    local LINE = "Only the bags of this character are counted. Install Syndicator to count your bank and alts too."
    local function rowsWith(meta, inventory, breakdown, extra)
        local fields = { complete = true, gaps = {}, currentSkill = 100, actualSkill = 100, prices = { [SILK] = 200 },
            steps = { step(robe, 100, 110, 10, 0) }, inventory = inventory or {}, sourceBreakdown = breakdown or {}, stockMeta = meta }
        for k, v in pairs(extra or {}) do fields[k] = v end
        local v = shopView(makePath(fields), { inventory = inventory or {}, breakdown = breakdown })
        v.stockMeta = meta
        return Views.Shopping(v)
    end

    T.eq("the text, word for word", Views.BAGS_ONLY_LINE, LINE)
    T.check("plain ASCII, no arrows or symbols", not LINE:find("[\128-\255]") and not LINE:find("[<>|]"))
    local plain = rowsWith(nil)
    local rows = rowsWith({ bagsOnly = true })
    T.eq("bags only: the line is the first row", rows[1].text, LINE)
    T.check("a plain grey line that wraps", rows[1].kind == "line" and rows[1].wrap == true
        and rows[1].color[1] == 0.7 and rows[1].color[2] == 0.7 and rows[1].color[3] == 0.7)
    T.check("nothing to click or hover on it", rows[1].onClick == nil and rows[1].button == nil and rows[1].itemId == nil
        and rows[1].tooltip == nil)
    T.eq("the list follows as it would without it", #rows, #plain + 1)
    T.eq("its next row is the list's first", rows[2].text, plain[1].text)

    -- Stock in the bags is never collected from: the table follows the line.
    local stock = { [SILK] = 10 }
    rows = rowsWith({ bagsOnly = true }, stock, { [SILK] = { bags = 10 } })
    T.eq("with stock in the bags: still the first row", rows[1].text, LINE)
    T.check("no collect block for the bags", rows[2].text ~= "Collect first", rows[2].text)

    -- Nothing to say.
    T.check("nothing asked for or Syndicator installed (no meta): no line", plain[1].text ~= LINE)
    T.eq("a meta without the mark: no line", #rowsWith({}), #plain)
    rows = rowsWith({ bagsOnly = true }, nil, nil, { steps = {}, nothingLeft = true, actualSkill = 300, currentSkill = 300, totalCost = 0 })
    T.check("nothing left to level: the notice alone", #rows >= 1 and rows[1].text ~= LINE)
    local count = 0
    for _, row in ipairs(rowsWith({ bagsOnly = true })) do
        if row.text == LINE then count = count + 1 end
    end
    T.eq("said once", count, 1)
end)

-- The Shopping tab in up to three frames, in the order the player acts:
-- "Collect first", "Buy" and "Learn", each under a head row with its total;
-- a reagent's note names the Crafts tab's steps as small badges.
T.section("shopping: three frames", function()
    local function groupTexts(rows)
        local out = {}
        for _, r in ipairs(rows) do
            if r.kind == "group" then
                out[#out + 1] = r.text .. " |" .. ((r.right and r.right ~= "") and (" " .. r.right) or "")
            end
        end
        return table.concat(out, " ; ")
    end
    local function groupOf(rows, title)
        for _, r in ipairs(rows) do
            if r.kind == "group" and r.text == title then return r end
        end
    end
    -- The reagent (or recipe) row of that name, and the note right under it.
    local function rowOf(rows, name)
        for i, r in ipairs(rows) do
            if (r.item or r.recipe) and r.text == name then return r, i end
        end
    end
    local function noteOf(rows, name)
        local _, i = rowOf(rows, name)
        local nxt = i and rows[i + 1]
        return (nxt and nxt.note) and nxt or nil
    end
    local function textBefore(rows, name)
        local _, i = rowOf(rows, name)
        return i and rows[i - 1] and rows[i - 1].text
    end
    local function stepNumber(pathRows, name)
        for _, r in ipairs(pathRows) do
            if r.kind == "step" and r.text:find(name, 1, true) then return r.badge.text end
        end
    end
    local function count(rows, pred)
        local n = 0
        for _, r in ipairs(rows) do
            if pred(r) then n = n + 1 end
        end
        return n
    end
    local function Money(copper) return LazyProf.Utils.FormatMoney(copper) end
    local ctx = { onToggleExpand = function() end, onShowRecipe = function() end, onOtherRecipes = function() end,
        onResetPin = function() end }

    -- The screenshots' list (Leatherworking 282): Rugged Leather at the
    -- auction price of that day (52g 38s 48c for 276), 4 of it in the bags,
    -- 64 Blue Dye in the bank, the hat's pattern on the auction house.
    local function screenshotView(opts)
        opts = opts or {}
        local path = suedePath()
        path.prices[RUGGED] = 1898
        opts.inventory = opts.inventory or { [RUGGED] = 4, [DYE] = 64 }
        opts.breakdown = opts.breakdown or { [RUGGED] = { bags = 4 }, [DYE] = { bank = 64 } }
        opts.liveCap = 300
        return shopView(path, opts)
    end
    local view = screenshotView()
    local rows = Views.Shopping(view, ctx)
    T.eq("shopping: the groups", groupTexts(rows), "Collect first | ; Buy | 61g 29s 48c ; Learn | 4g 20s 15c")
    T.eq("shopping: Buy's total is the list's", groupOf(rows, "Buy").right, Money(view.missing.buyTotal))
    T.eq("shopping: Learn's total is the list's", groupOf(rows, "Learn").right, Money(view.missing.recipeCosts))
    T.eq("shopping: a note names its steps by number", noteOf(rows, "Rugged Leather").text .. " " ..
        table.concat(noteOf(rows, "Rugged Leather").badges, ","), "for steps 1,2")
    T.eq("shopping: the numbers are the Crafts tab's", noteOf(rows, "Rune Thread").badges[2],
        stepNumber(Views.Path(view, ctx), "Blue Suede Hat"))
    T.eq("shopping: owned under its own title", textBefore(rows, "Blue Dye"), "You already have")
    T.eq("shopping: a tick, not a count", rowOf(rows, "Blue Dye").cols[3], Views.TICK)
    T.eq("shopping: where a recipe comes from", noteOf(rows, "Blue Suede Hat").text .. " " ..
        noteOf(rows, "Blue Suede Hat").badges[1], "auction house, for step 2")
    do
        local hat
        for _, stage in ipairs(view.stages) do
            if stage.kind == "learn" and stage.recipe.name == "Blue Suede Hat" then hat = stage end
        end
        local function learnRow() return rowOf(Views.Shopping(view, ctx), "Blue Suede Hat") end
        T.check("fixture: no pattern's id in the data", hat ~= nil and learnRow().linkId == nil)
        hat.recipe.source = { type = "drop", itemId = 15000 }
        T.eq("shopping: a shift-click links the pattern to buy", learnRow().linkId, 15000)
        local strip
        for _, r in ipairs(Views.Path(view, ctx)) do if r.box == "learn" then strip = r end end
        T.eq("crafts: so does the learn strip", strip and strip.linkId, 15000)
        hat.recipe.source = nil
    end
    T.eq("shopping: no sum rows", count(rows, function(r) return r.total end), 0)
    T.eq("shopping: every row of a group is in its frame", count(rows, function(r) return r.item and r.card ~= "buy" end), 0)

    -- The frames, row by row.
    T.eq("the shared names", Views.ICON_COLLECT .. " " .. Views.ICON_BUY .. " " .. Views.TICK,
        "Interface\\Icons\\INV_Misc_Bag_08 Interface\\Icons\\INV_Misc_Coin_01 |TInterface\\RaidFrame\\ReadyCheck-Ready:12|t")
    local collect, buy, learn = groupOf(rows, "Collect first"), groupOf(rows, "Buy"), groupOf(rows, "Learn")
    T.eq("collect: its head", collect.card .. " " .. collect.icon .. " " .. tostring(collect.right),
        "collect " .. Views.ICON_COLLECT .. " nil")
    T.eq("buy: its head", buy.card .. " " .. buy.icon, "buy " .. Views.ICON_BUY)
    T.check("buy: its total in the strong white", buy.rightColor == nil)
    T.eq("learn: its head", learn.card .. " " .. learn.icon, "learn " .. Views.ICON_LEARN)
    T.eq("the heads with a total stand over the Cost column", tostring(buy.rightInset) .. " " .. tostring(learn.rightInset)
        .. " " .. tostring(collect.rightInset),
        (LazyProf.Widgets.RowListMetrics.COL_MARK_WIDTH - 4) .. " " .. (LazyProf.Widgets.RowListMetrics.COL_MARK_WIDTH - 4) .. " nil")
    T.eq("collect first comes first", rows[1], collect)
    T.eq("the collect row in its frame", rows[2].lead .. " | " .. rows[2].text .. " | " .. rows[2].card,
        "From bank | 64x Blue Dye | collect")
    T.eq("then Buy", rows[3], buy)
    local kindsOf = {}
    for _, r in ipairs(rows) do
        kindsOf[#kindsOf + 1] = (r.card or "-") .. ":" .. r.kind .. (r.note and "(note)" or "")
    end
    T.eq("every row in its frame, in order", table.concat(kindsOf, ","),
        "collect:group,collect:line,buy:group,buy:cols,buy:cols,buy:line(note),buy:cols,buy:line(note),"
        .. "buy:line,buy:cols,buy:line(note),learn:group,learn:cols,learn:line(note)")
    T.eq("buy: the table header first", rows[4].header and rows[4].text, "Reagent")
    T.eq("buy: the dearest first", rows[5].text .. " " .. rows[5].cols[4], "Rugged Leather 52g 38s 48c")
    T.eq("buy: no rule, no separator", count(rows, function(r) return r.kind == "sep" end), 0)
    local title = rows[9]
    T.eq("owned: the dim title", title.text .. " " .. table.concat(title.color, ","), "You already have 0.5,0.5,0.5")
    T.eq("owned: dimmed", rowOf(rows, "Blue Dye").alpha, 0.55)
    T.eq("owned: no cost", rowOf(rows, "Blue Dye").cols[4], "-")
    T.eq("owned: its note dimmed with it", noteOf(rows, "Blue Dye").alpha, 0.55)
    T.eq("a note: a low sub-line", noteOf(rows, "Rune Thread").kind .. " " .. tostring(noteOf(rows, "Rune Thread").sub)
        .. " " .. noteOf(rows, "Rune Thread").indent .. " " .. noteOf(rows, "Rune Thread").height, "line true 16 14")
    T.eq("a note: nothing after the badges when nothing is made of it", noteOf(rows, "Rune Thread").after, nil)
    T.eq("a note: the badges are strings", type(noteOf(rows, "Rune Thread").badges[1]), "string")
    T.eq("learn: the recipe's name alone", rowOf(rows, "Blue Suede Hat").cols[4], "4g 20s 15c")
    T.eq("learn: its note is a note", noteOf(rows, "Blue Suede Hat").card .. " " .. tostring(noteOf(rows, "Blue Suede Hat").note)
        .. " " .. tostring(noteOf(rows, "Blue Suede Hat").sub), "learn true true")
    T.check("learn: no reagent rows in it", count(rows, function(r) return r.recipe and r.card ~= "learn" end) == 0)

    -- One run: "for step" and one badge.
    local one = suedePath({ steps = { step(SUEDE_SHOULDERS, 282, 290.5, 12, 0) } })
    rows = Views.Shopping(shopView(one, { liveCap = 300 }), ctx)
    T.eq("one run: for step", noteOf(rows, "Rune Thread").text .. " " .. table.concat(noteOf(rows, "Rune Thread").badges, ","),
        "for step 1")
    T.eq("no recipe to buy: no Learn frame", groupOf(rows, "Learn"), nil)
    T.eq("nothing to collect: no Collect frame", groupOf(rows, "Collect first"), nil)
    T.eq("nothing to collect: Buy is the first row", rows[1].text, "Buy")

    -- A recipe nothing in the path makes uses: no "for step"; with no source
    -- that may be named, only "for step"; neither: no note.
    local missing = { rows = {}, buyTotal = 0, recipeCosts = 300, recipeRows = {
        { recipe = { id = 900 }, name = "Unused", cost = 300, sourceInfo = { type = "ah" } } } }
    rows = Views.Shopping({ path = suedePath(), stages = view.stages, missing = missing, profile = "FOREVER" }, ctx)
    T.eq("a recipe no run uses: where only", noteOf(rows, "Unused").text, "auction house")
    T.eq("and no badge", noteOf(rows, "Unused").badges, nil)
    rows = Views.Shopping({ path = suedePath(), stages = view.stages, missing = missing, profile = "VANILLA" }, ctx)
    T.eq("no source to name, no run: no note", noteOf(rows, "Unused"), nil)
    rows = Views.Shopping(screenshotView({ profile = "VANILLA" }), ctx)
    T.eq("no source to name: for step alone", noteOf(rows, "Blue Suede Hat").text .. " " .. noteOf(rows, "Blue Suede Hat").badges[1],
        "for step 2")

    -- Nothing left to buy: the head says so in green, and a green line.
    rows = Views.Shopping(screenshotView({ inventory = { [RUGGED] = 280, [RUNE] = 22, [DYE] = 64 },
        breakdown = { [RUGGED] = { bags = 280 }, [RUNE] = { bags = 22 }, [DYE] = { bags = 64 } } }), ctx)
    buy = groupOf(rows, "Buy")
    T.eq("nothing to buy: said at the head", buy.right, "nothing to buy")
    T.eq("in green", table.concat(buy.rightColor, ","), "0.4,1,0.4")
    T.eq("nothing to buy: the green line in the frame", rows[2].text .. " " .. table.concat(rows[2].color, ",") .. " " .. rows[2].card,
        "No reagents left to buy. 0.4,1,0.4 buy")
    T.eq("then the table and what is owned", rows[3].text .. " / " .. rows[4].text, "Reagent / You already have")
    T.eq("every reagent owned", rowOf(rows, "Rune Thread").cols[3], Views.TICK)

    -- No reagents at all.
    rows = Views.Shopping({ path = makePath(), missing = { rows = {}, buyTotal = 0, recipeCosts = 0, recipeRows = {} } }, ctx)
    T.eq("no reagents: the Buy frame says so", groupTexts(rows), "Buy | nothing to buy")
    T.eq("no reagents: the dim line in it", rows[2].text .. " " .. rows[2].color[1] .. " " .. rows[2].card,
        "No reagents needed in this path. 0.5 buy")
    T.eq("no reagents: nothing else", #rows, 2)

    -- Hide what I have (with More options): the owned title and rows go.
    rows = Views.Shopping(screenshotView({ advanced = true, hideOwned = true }), ctx)
    T.eq("hidden: no owned title", count(rows, function(r) return r.text == "You already have" end), 0)
    T.eq("hidden: no owned row", rowOf(rows, "Blue Dye"), nil)
    T.eq("hidden: the total stays", groupOf(rows, "Buy").right, "61g 29s 48c")
    rows = Views.Shopping(screenshotView({ hideOwned = true }), ctx)
    T.check("without More options the filter does not act", rowOf(rows, "Blue Dye") ~= nil)

    -- The bags-only line comes first, in no frame.
    local bagsOnly = screenshotView()
    bagsOnly.stockMeta = { bagsOnly = true }
    rows = Views.Shopping(bagsOnly, ctx)
    T.eq("bags only: first", rows[1].text, Views.BAGS_ONLY_LINE)
    T.eq("bags only: in no frame", rows[1].card, nil)
    T.eq("bags only: the frames after it", rows[2].text, "Collect first")
end)

-- The target slider's model: from the real skill to the last cap.
T.section("target", function()
    local function target(extra)
        return Views.Target({ path = makePath(extra), skill = (extra or {}).actualSkill or 143 })
    end
    local m = target({ currentSkill = 117, actualSkill = 117, targetSkill = 225 })
    T.eq("left end: the real skill", m.min, 117)
    T.eq("right end: the last cap", m.max, 300)
    T.eq("value: the target", m.value, 225)
    T.eq("it can be moved", m.enabled, true)
    T.eq("left label", m.leftLabel, "117")
    T.eq("right label", m.rightLabel, "300")

    m = target({ currentSkill = 117, actualSkill = 117, targetSkill = 300 })
    T.eq("target at the cap: the handle is at the right end", m.value, 300)
    T.eq("and can be moved down", m.enabled, true)

    -- No room to move: the target cannot go below the real skill + 1.
    m = target({ currentSkill = 299, actualSkill = 299, targetSkill = 300 })
    T.check("skill one below the cap: the only target is the cap", m.enabled == false and m.value == 300)
    T.check("its range is not inverted", m.min == 299 and m.max == 300 and m.min <= m.max)
    m = target({ currentSkill = 298, actualSkill = 298, targetSkill = 300 })
    T.eq("two below the cap: there is a choice", m.enabled, true)
    m = target({ currentSkill = 300, actualSkill = 300, targetSkill = 300, steps = {}, gaps = {}, nothingLeft = true })
    T.check("skill at the cap: nothing to move", m.enabled == false and m.min == 300 and m.max == 300 and m.value == 300)
    m = target({ currentSkill = 315, actualSkill = 315, targetSkill = 300, steps = {}, gaps = {}, nothingLeft = true })
    T.check("skill past the cap: still no inverted range", m.enabled == false and m.min <= m.max and m.value == 300)

    -- Target reached (the stored target is at or below the skill): the
    -- handle sits at the left end and the target can be raised.
    m = target({ currentSkill = 200, actualSkill = 200, targetSkill = 180, steps = {}, gaps = {}, nothingLeft = true })
    T.check("target reached: clamped to the real skill, still movable", m.value == 200 and m.min == 200 and m.enabled == true)

    -- A profession the character does not have starts at 1.
    m = target({ hasProfession = false, currentSkill = 1, actualSkill = 1, targetSkill = 150 })
    T.check("not learned: the left end is 1", m.min == 1 and m.leftLabel == "1" and m.value == 150 and m.enabled == true)
    -- "Plan from skill 1" changes where the plan starts, not the left end.
    m = target({ planFromOne = true, currentSkill = 1, actualSkill = 143, targetSkill = 225 })
    T.eq("what-if from 1: the left end stays the real skill", m.min, 143)
    -- The view's skill wins over the path's when both are there.
    m = Views.Target({ path = makePath({ actualSkill = 143, targetSkill = 225 }), skill = 150 })
    T.eq("the view's skill is the real skill", m.min, 150)
    m = Views.Target({ path = makePath({ actualSkill = 143, targetSkill = 225 }) })
    T.eq("else the path's", m.min, 143)

    T.check("no path: no model", Views.Target({}) == nil)
    T.check("no cap known: no model", Views.Target({ path = makePath({ capSkill = false, milestones = {} }) }) == nil)
    m = Views.Target({ path = makePath({ capSkill = false, actualSkill = 117, targetSkill = 225 }) })
    T.eq("the cap from the profession's milestones when the path names none", m.max, 300)
end)

T.section("arrow tooltip", function()
    local function lines(view)
        local out = {}
        for _, l in ipairs(Views.ArrowTooltip(view)) do
            out[#out + 1] = l.right and ((l.text:gsub("%s+$", "")) .. " | " .. l.right) or l.text
        end
        return out
    end
    local function sold(mode, values)
        return { mode = mode, values = values, sources = {}, rank = {}, loading = 0, loadingItems = {} }
    end
    local view = shopView(makePath(), { priceLines = { { text = "Prices: TSM 2", r = 0.6, g = 0.6, b = 0.6 } } })
    local t = lines(view)
    T.eq("title", t[1], "LazyProf - Optimal Path")
    T.eq("the current step and its cost", t[3], "Now: 19x Gloves | 19s")
    T.eq("its skill range", t[4], "   Skill 143 to 160")
    T.eq("the next step", t[5], "Then: 20x Shirt (green: no better recipe) | 40s")
    T.eq("the one after", t[6], "Then: No recipe for 180-200: train elsewhere or missing data")
    T.eq("the rest is on the Crafts tab", t[7], "... and 2 more steps (see the Crafts tab)")
    T.eq("what is spent, flagged when the path has gaps", t[9], "You spend (excluding gaps): | 59s")
    T.eq("labels keep their colon and space for the two-column line", Views.ArrowTooltip(view)[9].text, "You spend (excluding gaps): ")
    -- (Mystery's Odd Dust has no price: the total says what it leaves out.)
    T.eq("what the total leaves out, under it", t[10], "Not counted: 60 Odd Dust (no auction price)")
    T.eq("price lines last", t[12], "Prices: TSM 2")
    T.eq("no more lines than that: nothing sells, so no other amount", #t, 12)

    -- What the crafts sell for: the receipt's three lines.
    view = shopView(makePath({ complete = true, sale = sold("vendor", { [1] = 30 }) }))
    t = lines(view)
    T.eq("sale value: spend", t[9], "You spend: | 59s")
    T.eq("sale value: back", t[10], "Back from selling: | -5s 70c")
    T.eq("sale value: net", t[11], "Net cost: | 53s 30c")
    T.eq("sale value: then what the total leaves out", t[12], "Not counted: 60 Odd Dust (no auction price)")
    T.eq("sale value: nothing after that", #t, 12)
    local all = Views.ArrowTooltip(view)
    T.check("money that comes back is green", all[10].rr < 1 and all[10].rg == 1)
    T.check("what is spent is not", all[9].rr == 1 and all[9].rg == 1 and all[9].rb == 1)
    view = shopView(makePath({ complete = true, sale = sold("auction", { [1] = 400 }) }))
    t = lines(view)
    T.eq("a gain is worded as a gain", t[11], "Net gain: | 17s")
    T.eq("the receipt and the tooltip agree", t[11], Views.Receipt(view)[3].label .. ": | " .. Views.Receipt(view)[3].amount)

    -- A reagent nobody sells: no amount, as on the step itself.
    view = shopView(makePath({ complete = true, prices = {} }))
    T.eq("no price: the step's amount is not known", lines(view)[3], "Now: 19x Gloves | ?")

    -- Owned stock: the amount is what is left to pay.
    view = shopView(makePath({ complete = true }), { inventory = { [101] = 19 } })
    t = lines(view)
    T.eq("stock: the current step costs nothing", t[3], "Now: 19x Gloves | 0c")
    T.eq("stock: what is spent", t[9], "You spend: | 40s")
    -- With no net line to say it on, the receipt's stock line follows.
    T.eq("stock: what it saves, under the amount", t[10], "Your own stock saves 19s")
    T.eq("stock: then what the total leaves out", t[11], "Not counted: 60 Odd Dust (no auction price)")
    T.eq("stock: nothing after it", #t, 11)

    -- Spare crafts: the amount covers them, and says so.
    view = shopView(makePath({ complete = true }), { margin = 15 })
    t = lines(view)
    T.eq("margin: the larger count", t[3], "Now: 22x Gloves | 22s")
    T.eq("margin: the amount covers the spare crafts", t[9], "You spend: | 68s")
    T.eq("margin: and says so", t[10], "Includes 15% spare crafts")

    -- The list makes a reagent: the step costs more than is spent, and the
    -- tooltip says why (ten Shirts need 20 Bolt at 5s, made from 60 Cloth at 1s).
    local shirt = recipe(20, "Shirt", 100, 150, 160, 170, { reagents = { { itemId = BOLT, count = 2, name = "Bolt" } } })
    view = shopView(makePath({ complete = true, gaps = {}, currentSkill = 100, actualSkill = 100,
        prices = { [BOLT] = 500, [CLOTH] = 100 }, steps = { step(shirt, 100, 110, 10, 0) } }))
    t = lines(view)
    T.eq("made reagent: the step at buy prices", t[3], "Now: 10x Shirt | 1g")
    T.eq("made reagent: what is spent", t[6], "You spend: | 60s")
    T.eq("made reagent: the difference is explained", t[7], "Making 20 Bolt yourself saves 40s")
    T.check("made reagent: in grey", Views.ArrowTooltip(view)[7].r == 0.7)

    -- Learn and rank steps as the current step
    local boots = recipe(8, "Boots", 143, 200, 210, 220, { unlearned = true, sourceInfo = { type = "vendor", cost = 1500 } })
    local path = makePath({ complete = true, gaps = {}, totalCost = 3200, prices = { [108] = 100 },
        steps = { step(boots, 143, 150, 7, 7 * 100 + 1500), step(boots, 150, 160, 10, 1000) } })
    view = shopView(path, { liveCap = 150 })
    t = lines(view)
    T.eq("learn step first, with its fee", t[3], "Now: Learn Boots | 15s")
    T.eq("where it comes from", t[4], "   Sold by a vendor.")
    T.eq("then the craft", t[7], "Then: 7x Boots | 7s")
    T.eq("then the rank step", t[8], "Then: Train the next rank before 150")
    T.eq("one more step, on the Crafts tab", t[9], "... and 1 more step (see the Crafts tab)")
    T.eq("what is spent includes the fee", t[11], "You spend: | 32s")
    -- On the VANILLA profile a learn step shows no fee (it comes from recipe
    -- data that types every recipe as trainer-taught).
    view = shopView(path, { liveCap = 150, profile = "VANILLA" })
    t = lines(view)
    T.eq("VANILLA: the learn step without its fee", t[3], "Now: Learn Boots")
    T.eq("VANILLA: the total still counts it", t[#t], "You spend: | 32s")
    local rankFirst = makePath({ complete = true, gaps = {}, prices = { [108] = 100 }, actualSkill = 143,
        steps = { step(A, 143, 150, 7, 0), step(boots, 150, 160, 10, 0) } })
    t = lines(shopView(rankFirst, { liveCap = 150, profile = "VANILLA" }))
    T.eq("VANILLA: nor on a later step", t[6], "Then: Learn Boots")
    t = lines(shopView(rankFirst, { liveCap = 150 }))
    T.eq("elsewhere a later learn step has its fee", t[6], "Then: Learn Boots | 15s")

    -- Nothing left, and no path
    local done = makePath({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true, actualSkill = 300, currentSkill = 300 })
    t = lines(shopView(done))
    T.eq("nothing left says so", t[3], "Nothing left: Tailoring is at its cap of 300.")
    T.eq("nothing left: no amounts", #t, 3)
    T.eq("no path: just the title", #lines({}), 1)
    -- A view without an account (none was worked out) shows no amounts.
    t = lines(makeView(makePath()))
    T.eq("no account: the steps only", #t, 7)
    for _, l in ipairs(Views.ArrowTooltip(view)) do
        if l.text:find("[\128-\255]") then T.check("tooltip text is plain ASCII", false, l.text) end
    end
end)

T.section("merchant panel: the rows add up to the button", function()
    -- Costs the two-unit format would cut short.
    local plan = { entries = {
        { name = "Thread", itemId = 1, quantity = 37, unitPrice = 333, cost = 12321 },
        { name = "Dye", itemId = 2, quantity = 3, unitPrice = 415, cost = 1245 },
    }, skipped = {}, total = 13566 }
    local rows = Views.Merchant(plan, {}, { onBuy = function() end })
    T.eq("a row shows its cost to the copper", rows[1].right, "37   1g 23s 21c")
    T.eq("the other row", rows[2].right, "3   12s 45c")
    T.eq("the button's total is their sum", Views.MerchantBuyAll(plan, {}), "Buy all - 1g 35s 66c")
end)

-- Last: it loads the bundled WoW Forever data and a fresh addon, which
-- replaces the stubs the sections above use.
T.section("uses line on bundled Forever data: what an earlier craft made", function()
    local CraftLib = harness.loadCraftLib(16001, { camelot = true })
    local LP = harness.loadLazyProf({
        "Core/Constants.lua", "Core/Utils.lua", "Core/Client/Family.lua", "Core/Client/Classic.lua",
        "Core/Config.lua", "Core/CharStore.lua", "Modules/Recipes/Availability.lua",
        "Modules/Recipes/Cooldowns.lua",
        "Modules/Pathfinder/Pins.lua", "Modules/Pathfinder/StrategyCore.lua", "Modules/Pathfinder/RouteSearch.lua",
        "Modules/Pathfinder/Strategies/Cheapest.lua", "Modules/Pathfinder/MaterialResolver.lua",
        "Modules/Pathfinder/Pathfinder.lua", "Modules/Guide/Text.lua", "Modules/Guide/Stages.lua",
        "Modules/Guide/Views.lua",
    })
    LP.Client = LP.Client or {}
    LP.Client.PlayerSkill = function() return 0 end
    LP.Client.GetItemInfo = function() return nil end
    LP.db.profile.strategy = "cheapest"
    local prof = CraftLib:GetProfession("tailoring")
    local recipes = LP.Utils.DeepCopy(prof.recipes)
    for _, r in ipairs(recipes) do r.learned = false end
    local prices = harness.priceTable(recipes)
    LP.RecipeAvailability:BeginRecalc()
    local steps, meta = LP.PathfinderStrategies.cheapest:Calculate(1, 150, recipes, {}, prices, 0, {})
    LP.RecipeAvailability:EndRecalc()
    local path = { steps = steps, gaps = meta.gaps, complete = meta.complete, prices = prices,
        currentSkill = 1, actualSkill = 1, targetSkill = 150, racialBonus = 0, milestones = prof.milestones,
        profession = prof.name, professionKey = "tailoring" }
    local stages, summary = LP.Stages.Build(path, { prices = prices, includeLearn = true })
    local account = LP.Pathfinder:Account(LP.Stages.ShoppingSteps(stages), {}, {}, prices)
    local view = { path = path, stages = stages, summary = summary, account = account, missing = account.missing,
        profile = "FOREVER", expanded = {}, skill = 1 }
    local BOLT_OF_MAGEWEAVE = 4339
    local index = LP.GuideViews.CraftIndex(stages)
    local makers = {}
    for _, stage in ipairs(stages) do
        if stage.kind == "craft" and stage.recipe.itemId == BOLT_OF_MAGEWEAVE then
            makers[#makers + 1] = tostring(index.numberOf[stage])
        end
    end
    T.eq("fixture: one run makes Bolts of Mageweave", #makers, 1)
    local rows = LP.GuideViews.Path(view, { onToggleExpand = function() end })
    local uses
    for _, row in ipairs(rows) do
        -- (Its "Learn first" strip comes before its reagents.)
        if row.kind == "chips" and row.stage.recipe.name == "Tuxedo Pants" then uses = row end
    end
    T.check("fixture: the Tuxedo Pants run has its reagents", uses ~= nil)
    local bolts
    for _, chip in ipairs(uses and uses.chips or {}) do
        if chip.text == "12 Bolt of Mageweave" then bolts = chip end
    end
    T.check("the run takes the Bolts the earlier run made, and buys the rest",
        bolts ~= nil and bolts.tag == "from " .. tostring(makers[1]) .. ", buy 5"
        and table.concat(bolts.color, ",") == "1,1,1", bolts and bolts.tag)
    -- And the shopping list buys only those 5.
    local bought
    for _, row in ipairs(account.missing.rows) do
        if row.itemId == BOLT_OF_MAGEWEAVE then bought = row.toBuy end
    end
    T.eq("the Shopping tab buys only the rest", bought, 5)
end)

-- The line over the Crafts list: what to do before crafting.
do
    local function craftStage(name, quantity) return { kind = "craft", quantity = quantity, recipe = { name = name } } end
    local function nview(opts)
        opts = opts or {}
        local stages = opts.stages or { craftStage("Gloves", 7) }
        return { path = { nothingLeft = opts.nothingLeft }, stages = stages,
                 summary = { currentIndex = opts.current or 1 }, missing = opts.missing or { rows = {}, recipeRows = {} } }
    end
    local base = { fromBank = { { name = "Blue Dye", missing = 64 } },
        rows = { { toBuy = 2 }, { toBuy = 5 }, { toBuy = 0 } }, recipeRows = { {} } }
    local view = nview({ missing = base })
    T.eq("next: fetch and buy", Views.NextStep(view).text,
        "Before you craft: take 64 Blue Dye from the bank, then buy 2 reagents and 1 recipe.")
    T.eq("next: it points at the shopping list", Views.NextStep(view).kind .. tostring(Views.NextStep(view).button), "shoptrue")
    local twoPlaces = nview({ missing = { fromBank = { { name = "A", missing = 1 } }, fromMail = { { name = "B", missing = 2 } },
        rows = { { toBuy = 4 } }, recipeRows = {} } })
    T.eq("next: several things to fetch", Views.NextStep(twoPlaces).text, "Before you craft: collect 2 items, then buy 1 reagent.")
    T.eq("next: one place each", Views.NextStep(nview({ missing = { fromAlts = { { name = "Silk", missing = 3 } },
        rows = {}, recipeRows = {} } })).text, "Before you craft: take 3 Silk from your alts.")
    T.eq("next: only recipes", Views.NextStep(nview({ missing = { rows = {}, recipeRows = { {}, {}, {} } } })).text,
        "Before you craft: buy 3 recipes.")
    T.eq("next: reagents to make are not ready", Views.NextStep(nview({ missing = { recipeRows = {},
        rows = { { crafted = true, name = "Bolt of Linen Cloth", craftQuantity = 55, toBuy = 0 } } } })).text,
        "Before you craft: make 55 Bolt of Linen Cloth.")
    T.eq("next: a made reagent that still needs buying", Views.NextStep(nview({ missing = { recipeRows = {},
        rows = { { crafted = true, craftQuantity = 55, name = "Bolt of Linen Cloth", toBuy = 2 } } } })).text,
        "Before you craft: buy 1 reagent, then make 55 Bolt of Linen Cloth.")
    T.eq("next: buy, then make", Views.NextStep(nview({ missing = { recipeRows = {}, rows = { { toBuy = 3 },
        { crafted = true, name = "A", craftQuantity = 1, toBuy = 0 }, { crafted = true, name = "B", craftQuantity = 1, toBuy = 0 } } } })).text,
        "Before you craft: buy 1 reagent, then make 2 reagents.")
    T.eq("next: a free recipe to learn", Views.NextStep(nview({ stages = { { kind = "learn", recipe = { name = "Gloves" } },
        craftStage("Gloves", 7) } })).text, "Before you craft: learn Gloves.")
    local rank = { kind = "rank", cap = 150 }
    local rankText = LazyProf.GuideText.RankShort(rank)
    T.eq("next: a rank first", Views.NextStep(nview({ stages = { rank, craftStage("Gloves", 7) } })).text,
        "Before you craft: " .. rankText:sub(1, 1):lower() .. rankText:sub(2) .. ".")
    T.eq("next: a rank first, in words", Views.NextStep(nview({ stages = { rank } })).text, "Before you craft: train the next rank before 150.")
    T.eq("next: ready", Views.NextStep(nview()).text, "Ready: craft 7x Gloves.")
    T.eq("next: ready has no button", Views.NextStep(nview()).button, nil)
    T.eq("next: ready kind", Views.NextStep(nview()).kind, "ready")
    T.eq("next: on a gap", Views.NextStep(nview({ stages = { { kind = "gap" } } })), nil)
    T.eq("next: nothing left", Views.NextStep(nview({ nothingLeft = true })), nil)
    T.eq("next: no path", Views.NextStep({ missing = base }), nil)
end


T.section("no-price gap", function()
    local Text = LazyProf.GuideText
    local Utils = LazyProf.Utils
    local BASS = recipe(60, "Smoked Summer Bass", 225, 250, 262, 275,
        { reagents = { { itemId = 13756, count = 1, name = "Raw Summer Bass" } } })
    local GREENR = recipe(61, "Spiced Chili", 200, 215, 230, 252)
    local function gapOf(extra)
        local g = { from = 245, to = 250, reason = "no price",
            items = { { itemId = 13756, name = "Raw Summer Bass" } },
            candidates = { { recipe = BASS, color = "orange", expectedSkillups = 1 } }, greens = {} }
        for k, v in pairs(extra or {}) do g[k] = v end
        return g
    end
    local gap = gapOf()
    T.eq("gap text", Text.GapText(gap), "No priced recipe for 245-250: no auction price for Raw Summer Bass.")
    -- A pattern the player cannot get yet is listed, without Use; a recipe
    -- left out for a cooldown can be used.
    local more = LazyProf.Stages.Build({ targetSkill = 250, steps = {}, prices = {}, gaps = { gapOf({
        patterns = { { recipe = BASS, color = "orange", expectedSkillups = 1, costPerPoint = 5, source = "drop" } },
        leftOut = { { recipe = GREENR, color = "yellow", expectedSkillups = 1, seconds = 3600, name = "Chili" } },
    }) } }, {})
    local shownRows = Views.OtherRecipes({ path = { prices = {} }, stages = more }, more[1], {})
    local picks = {}
    for _, row in ipairs(shownRows) do
        if row.kind == "pick" then picks[#picks + 1] = row.alt.kind .. (row.button and " Use" or " -") end
    end
    T.eq("gap panel: every row, Use on all but the pattern", table.concat(picks, ", "), "unpriced Use, pattern -, leftOut Use")
    T.eq("item list: one", Text.ItemList({ "A" }), "A")
    T.eq("item list: two", Text.ItemList({ "A", "B" }), "A and B")
    T.eq("item list: five", Text.ItemList({ "A", "B", "C", "D", "E" }), "A, B and 3 more")
    T.eq("no price for", Text.NoPriceFor({ "A", "B" }), "no auction price for A and B")
    local five = gapOf({ items = { { name = "Raw Summer Bass" }, { name = "Raw Spotted Yellowtail" },
        { name = "C" }, { name = "D" }, { name = "E" } } })
    T.eq("gap text: five items", Text.GapText(five),
        "No priced recipe for 245-250: no auction price for Raw Summer Bass, Raw Spotted Yellowtail and 3 more.")
    T.eq("gap text: two items", Text.GapText(gapOf({ items = { { name = "A" }, { name = "B" } } })),
        "No priced recipe for 245-250: no auction price for A and B.")
    T.eq("gap text: no recipe unchanged", Text.GapText({ from = 38, to = 50, reason = "no recipe" }),
        "No recipe for 38-50: train elsewhere or missing data")
    T.eq("hint", Text.GAP_NO_PRICE_HINT, "Scan the auction house, or choose a recipe and get the reagents yourself.")

    local calls = {}
    local ctx = {
        onShowRecipe = function(r) calls[#calls + 1] = "recipe:" .. r.name end,
        onUseAlternative = function(stage, alt) calls[#calls + 1] = "use:" .. alt.recipe.name .. ":" .. stage.kind
            .. ":" .. stage.from .. "-" .. stage.to end,
        onResetPin = function() end,
        onOtherRecipes = function(stage) calls[#calls + 1] = "other:" .. stage.kind .. ":" .. stage.from end,
        onToggleExpand = function() end,
    }
    local function gapPath(g)
        return makePath({ currentSkill = 245, actualSkill = 245, targetSkill = 250, steps = {}, gaps = { g },
            totalCost = 0, prices = { [161] = 100 } })
    end
    local view = shopView(gapPath(gap))
    local gapStage = view.stages[1]
    T.eq("fixture: a gap stage", gapStage and gapStage.kind, "gap")
    local rows = Views.Path(view, ctx)
    local card = "gap:" .. gapStage.key
    local inCard = {}
    for _, r in ipairs(rows) do if r.card == card then inCard[#inCard + 1] = r end end
    T.eq("crafts: three rows in the gap card", #inCard, 3)
    T.eq("crafts: the red line", inCard[1] and inCard[1].text, Text.GapText(gap))
    T.eq("crafts: the hint line", inCard[2] and inCard[2].text, Text.GAP_NO_PRICE_HINT)
    T.check("crafts: the hint wraps", inCard[2] and inCard[2].wrap == true)
    local actions = inCard[3] or {}
    T.eq("crafts: an actions row", actions.kind, "actions")
    local button = actions.buttons and actions.buttons[1] or {}
    T.eq("crafts: its button", button.text, "Other recipes (1)")
    T.eq("crafts: not pressed", button.pressed, false)
    button.onClick()
    T.eq("crafts: it opens the panel for the gap", calls[#calls], "other:gap:245")
    view.otherRecipesFrom = 245
    local pressed = Views.Path(view, ctx)
    for _, r in ipairs(pressed) do
        if r.kind == "actions" then T.eq("crafts: pressed while the panel shows it", r.buttons[1].pressed, true) end
    end
    local plainRows = Views.Path(shopView(gapPath({ from = 245, to = 250, reason = "no recipe" })), ctx)
    T.eq("crafts: a no recipe gap: one row", #plainRows, 1)
    T.eq("crafts: a no recipe gap: as before", plainRows[1].text, "No recipe for 245-250: train elsewhere or missing data")
    local tip = inCard[1].tooltip or {}
    T.eq("tooltip: gap text, hint, continues", (tip[1] and tip[1].text or "") .. " | " .. (tip[2] and tip[2].text or "")
        .. " | " .. (tip[3] and tip[3].text or ""),
        Text.GapText(gap) .. " | " .. Text.GAP_NO_PRICE_HINT .. " | The path continues after the gap; totals exclude it.")

    -- The panel for the gap.
    local withGreen = gapOf({ greens = { { recipe = GREENR, color = "green", expectedSkillups = 0.08, costPerPoint = 12345.4 } } })
    view = shopView(gapPath(withGreen))
    gapStage = view.stages[1]
    rows = Views.OtherRecipes(view, gapStage, ctx)
    T.eq("panel: group", rows[1].kind .. " | " .. rows[1].text .. " | " .. rows[1].right, "group | Gap | skill 245 to 250")
    T.eq("panel: hint", rows[2].text, Text.GAP_NO_PRICE_HINT)
    T.eq("panel: column titles", rows[3].text .. " | " .. rows[3].right, "Recipe | Cost a point")
    local bass, chili = rows[4], rows[5]
    T.eq("panel: bass row", bass.kind .. " | " .. bass.text, "pick | Smoked Summer Bass")
    T.eq("panel: bass sub", bass.sub, "you know it, no auction price for Raw Summer Bass")
    T.eq("panel: bass no right", bass.right, nil)
    T.eq("panel: green row", chili.text, "Spiced Chili")
    T.eq("panel: green sub", chili.sub, "you know it")
    T.eq("panel: green right", chili.right, Utils.FormatMoneyShort(12345) .. " a point")
    T.eq("panel: green right2", chili.right2, "19% chance")
    T.eq("panel: last line", rows[#rows].text, "Use puts the recipe into the plan for skill 245 to 250 and plans again.")
    bass.button.onClick()
    T.eq("panel: Use calls onUseAlternative with the gap", calls[#calls], "use:Smoked Summer Bass:gap:245-250")
    chili.button.onClick()
    T.eq("panel: Use on the green", calls[#calls], "use:Spiced Chili:gap:245-250")
end)

-- A recipe chosen with Use though a reagent has no auction price (the owner
-- fishes his Raw Summer Bass): the window says that reagent is his to get
-- and that the amounts leave it out.
T.section("not counted", function()
    local Text = LazyProf.GuideText
    local HSB = recipe(70, "Hot Smoked Bass", 240, 260, 270, 280, { reagents = {
        { itemId = 13756, count = 1, name = "Raw Summer Bass" }, { itemId = 2692, count = 1, name = "Hot Spices" } } })
    local function bassPath(prices, extra)
        return makePath({ currentSkill = 245, actualSkill = 245, targetSkill = 250, complete = true, gaps = {},
            steps = { step(HSB, 245, 250, 20, 0, extra) }, totalCost = 0, prices = prices })
    end
    local view = shopView(bassPath({ [2692] = 33 }))

    -- Receipt and cost boxes.
    local foot
    for _, line in ipairs(Views.Receipt(view)) do
        if line.key == "notcounted" then foot = line end
    end
    T.eq("receipt: the footnote", foot and foot.note, "Not counted: 20 Raw Summer Bass (no auction price)")
    T.eq("receipt: orange", foot and foot.color and foot.color[1], 1)
    local problems = 0
    for _, line in ipairs(Views.Receipt(view)) do
        if line.key == "problem" then problems = problems + 1 end
    end
    T.eq("receipt: no second line about the same reagent", problems, 0)
    local withLine = shopView(bassPath({ [2692] = 33 }), { priceLines = {
        { text = "1 reagent has no auction price.", problem = true, kind = "unpriced" } } })
    for _, line in ipairs(Views.Receipt(withLine)) do
        T.check("receipt: the price summary's unpriced line is not the problem", line.key ~= "problem", line.note)
    end
    local boxes = Views.CostBoxes(view)
    local inBoxes = false
    for _, f in ipairs(boxes.footnotes) do
        if f.text == "Not counted: 20 Raw Summer Bass (no auction price)" then inBoxes = true end
    end
    T.check("cost boxes: carried as a footnote", inBoxes)
    local three = shopView(bassPath({ [2692] = 33 }))
    three.account.missing.rows = {
        { itemId = 1, name = "A", toBuy = 20, need = 20, have = 0, unpriced = true },
        { itemId = 2, name = "B", toBuy = 5, need = 5, have = 0, unpriced = true },
        { itemId = 3, name = "C", toBuy = 1, need = 1, have = 0, unpriced = true },
    }
    local threeFoot
    for _, line in ipairs(Views.Receipt(three)) do
        if line.key == "notcounted" then threeFoot = line.note end
    end
    T.eq("receipt: three rows", threeFoot, "Not counted: 20 A, 5 B and 1 more (no auction price)")
    -- A part to buy of a reagent the list makes, without a price: the old
    -- line, and no "not counted" line (the player does not get it himself).
    local made = shopView(bassPath({ [2692] = 33 }))
    made.account.missing.rows = { { itemId = 1, name = "Bolt", toBuy = 5, need = 5, have = 0, unpriced = true, crafted = true } }
    local madeKeys, madeProblem = {}, nil
    for _, line in ipairs(Views.Receipt(made)) do
        madeKeys[#madeKeys + 1] = line.key
        if line.key == "problem" then madeProblem = line.note end
    end
    T.eq("receipt: a made reagent's part: keys", table.concat(madeKeys, ","), "spend,problem")
    T.eq("receipt: a made reagent's part: the old line", madeProblem, "1 reagent on the list has no price - the amounts leave it out.")

    -- Shopping.
    local rows = Views.Shopping(view, {})
    local getHead, buyHead, bassInBuy, bassInGet, cards = nil, nil, false, false, {}
    for _, r in ipairs(rows) do
        if r.card and cards[#cards] ~= r.card then cards[#cards + 1] = r.card end
        if r.kind == "group" and r.card == "getself" then getHead = r end
        if r.kind == "group" and r.card == "buy" then buyHead = r end
        if r.item and r.item.itemId == 13756 then
            if r.card == "buy" then bassInBuy = true end
            if r.card == "getself" then
                bassInGet = true
                T.eq("shopping: its cost cell is empty", r.cols[4], "")
            end
        end
    end
    T.eq("shopping: the get yourself head", getHead and getHead.text, "Get yourself (no auction price)")
    T.eq("shopping: no total on it", getHead and getHead.right, nil)
    T.check("shopping: bass not in Buy", not bassInBuy)
    T.check("shopping: bass under Get yourself", bassInGet)
    T.eq("shopping: Buy's total is the priced rows'", buyHead and buyHead.right, Text.Money(view.missing.buyTotal))
    T.eq("shopping: Buy's total is the spices", view.missing.buyTotal, 20 * 33)
    T.eq("shopping: frame order", table.concat(cards, ","), "buy,getself")
    local note
    for i, r in ipairs(rows) do
        if r.item and r.item.itemId == 13756 then note = rows[i + 1] end
    end
    T.check("shopping: the bass keeps its note", note and note.note == true and note.card == "getself")

    -- The step.
    local prows = Views.Path(view, {})
    local line, tag
    for _, r in ipairs(prows) do
        if r.card == "step:1" and r.kind == "line" and r.text == "Raw Summer Bass: no auction price - get it yourself" then
            line = r
        end
        if r.kind == "chips" then
            for _, chip in ipairs(r.chips) do
                if chip.itemId == 13756 then tag = chip.tag end
            end
        end
    end
    T.check("step: a line for the bass", line ~= nil)
    T.check("step: it wraps, in orange", line and line.wrap == true and line.color and line.color[1] == 1)
    T.eq("step: the bass chip", tag, "get 20")
    local opened = shopView(bassPath({ [2692] = 33 }), { expanded = { [Views.RowKey(view.stages[1])] = 1 } })
    local inOpened = false
    for _, r in ipairs(Views.Path(opened, { onShowRecipe = function() end, onOtherRecipes = function() end })) do
        if r.text == "Raw Summer Bass: no auction price - get it yourself" then inOpened = true end
    end
    T.check("step: the line stays when the step is open", inOpened)
    local tip = {}
    for _, r in ipairs(prows) do
        if r.kind == "step" then for _, l in ipairs(r.tooltip) do tip[#tip + 1] = l.text end end
    end
    T.check("step: tooltip says the cost leaves it out",
        table.concat(tip, "|"):find("A reagent has no auction price - get it yourself. The cost leaves it out.", 1, true) ~= nil)

    -- The list's title counts what the Buy frame buys.
    T.eq("list title: the bass is not to buy", Views.ListTitle(view, "shopping").right, "1 reagent to buy")
    local onlyOwn = shopView(bassPath({ [2692] = 33 }))
    onlyOwn.missing.rows = { { itemId = 13756, name = "Raw Summer Bass", toBuy = 20, need = 20, have = 0, unpriced = true } }
    T.eq("list title: nothing to buy when all is to get yourself", Views.ListTitle(onlyOwn, "shopping").right, "nothing to buy")
    -- With nothing in the Buy frame's table, the Get yourself frame has the
    -- column header.
    local ownRows, headerIn = Views.Shopping(onlyOwn, {}), nil
    for _, r in ipairs(ownRows) do
        if r.text == "Reagent" and r.cols then headerIn = r.card end
    end
    T.eq("get yourself alone: the column header is in its frame", headerIn, "getself")
    local bothHeaders = 0
    for _, r in ipairs(rows) do
        if r.text == "Reagent" and r.cols then bothHeaders = bothHeaders + 1 end
    end
    T.eq("with a Buy table: one header, in Buy", bothHeaders, 1)

    -- The arrow tooltip says what its total leaves out.
    local arrowHas = false
    for _, l in ipairs(Views.ArrowTooltip(view)) do
        if l.text == "Not counted: 20 Raw Summer Bass (no auction price)" then arrowHas = true end
    end
    T.check("arrow tooltip: the not counted line", arrowHas)

    -- Before you craft.
    T.eq("next step", Views.NextStep(view).text, "Before you craft: buy 1 reagent, then get 20 Raw Summer Bass yourself.")
    local several = shopView(bassPath({ [2692] = 33 }))
    several.missing.rows = {
        { itemId = 1, name = "A", toBuy = 20, need = 20, have = 0, unpriced = true },
        { itemId = 2, name = "B", toBuy = 5, need = 5, have = 0, unpriced = true },
        { itemId = 3, name = "C", toBuy = 1, need = 1, have = 0, unpriced = true },
    }
    T.eq("next step: several", Views.NextStep(several).text, "Before you craft: get 3 reagents yourself.")

    -- The price arrives.
    local priced = shopView(bassPath({ [2692] = 33, [13756] = 9 }))
    for _, l in ipairs(Views.Receipt(priced)) do
        T.check("not counted: the footnote goes when the price arrives", l.key ~= "notcounted")
    end
    local inBuy = false
    for _, r in ipairs(Views.Shopping(priced, {})) do
        T.check("priced: no get yourself frame", r.card ~= "getself")
        if r.item and r.item.itemId == 13756 and r.card == "buy" then inBuy = true end
    end
    T.check("priced: bass in Buy", inBuy)

    -- Craft-step Other recipes: an unpriced alternative says why.
    local SPICE = recipe(71, "Spiced Thing", 240, 260, 270, 280, { reagents = { { itemId = 2692, count = 1, name = "Hot Spices" } } })
    local altPath = makePath({ currentSkill = 245, actualSkill = 245, targetSkill = 250, complete = true, gaps = {},
        steps = { step(SPICE, 245, 250, 20, 0, { alternatives = {
            { recipe = HSB, score = math.huge, color = "orange", expectedSkillups = 1, craftCost = 0 } } }) },
        totalCost = 0, prices = { [2692] = 33 } })
    local altView = shopView(altPath)
    local stage = altView.stages[1]
    T.eq("stages: the alternative's unpriced names", table.concat(stage.alternatives[1].unpricedNames or {}, ","), "Raw Summer Bass")
    local orows = Views.OtherRecipes(altView, stage, { onShowRecipe = function() end, onUseAlternative = function() end,
        onResetPin = function() end })
    local altRow
    for _, r in ipairs(orows) do if r.alt then altRow = r end end
    T.eq("other recipes: sub names the reagent", altRow and altRow.sub, "you know it, no auction price for Raw Summer Bass")
    T.eq("other recipes: no right text", altRow and altRow.right, nil)
    local tipText = {}
    for _, l in ipairs(altRow and altRow.tooltip or {}) do tipText[#tipText + 1] = l.text end
    T.check("other recipes: tooltip says which reagent", table.concat(tipText, "|"):find("No auction price for Raw Summer Bass", 1, true) ~= nil)
    stage.alternatives[1].unpricedNames = {}
    for _, r in ipairs(Views.OtherRecipes(altView, stage, {})) do
        if r.alt then T.eq("other recipes: no names, the learn note alone", r.sub, "you know it") end
    end

    -- Guards for a "no price" gap without items.
    T.eq("gap text: no items", Text.GapText({ from = 245, to = 250, reason = "no price", items = {} }), "No priced recipe for 245-250.")
    local BASS = recipe(60, "Smoked Summer Bass", 225, 250, 262, 275,
        { reagents = { { itemId = 13756, count = 1, name = "Raw Summer Bass" } } })
    local gapView = shopView(makePath({ currentSkill = 245, actualSkill = 245, targetSkill = 250, steps = {}, totalCost = 0,
        prices = {}, gaps = { { from = 245, to = 250, reason = "no price", items = {},
            candidates = { { recipe = BASS, color = "orange", expectedSkillups = 1 } }, greens = {} } } }))
    for _, r in ipairs(Views.OtherRecipes(gapView, gapView.stages[1], {})) do
        if r.alt then T.eq("gap panel: no names, the learn note alone", r.sub, "you know it") end
    end
end)


-- Long cooldowns, patterns that would help, green recipes ---------------------------

T.section("cooldown words", function()
    local Text = LazyProf.GuideText
    for _, case in ipairs({ { 3600, "once an hour" }, { 18000, "once every 5 hours" }, { 71999, "once every 20 hours" },
            { 72000, "once a day" }, { 82800, "once a day" }, { 86400, "once a day" }, { 169200, "once every 2 days" },
            { 255600, "once every 3 days" }, { 342000, "once every 4 days" } }) do
        T.eq("every " .. case[1] .. " s", Text.Every(case[1]), case[2])
    end
    local own, moon = { seconds = 342000, name = "Mooncloth" }, { seconds = 342000, name = "Mooncloth", itemId = 14342 }
    T.eq("61 Mooncloth", Text.CooldownRun(own, 61, 0), "One craft every 4 days: about 238 days.")
    T.eq("one craft waits for nothing", Text.CooldownRun(own, 1, 0), "One craft every 4 days.")
    T.eq("two a day apart", Text.CooldownRun({ seconds = 82800 }, 2, 0), "One craft a day: about 1 day.")
    T.eq("hours", Text.CooldownRun({ seconds = 18000 }, 3, 0), "One craft every 5 hours: about 10 hours.")
    T.eq("one hour", Text.CooldownRun({ seconds = 3600 }, 2, 0), "One craft an hour: about 1 hour.")
    T.eq("hours that become days", Text.CooldownRun({ seconds = 3600 }, 25, 0), "One craft an hour: about 1 day.")
    T.eq("22 Robes", Text.CooldownRun(moon, 22, 88), "Needs 88 Mooncloth, made once every 4 days.")
    T.eq("note: material", Text.LeftOutNote(moon), "needs Mooncloth, once every 4 days")
    T.eq("note: own", Text.LeftOutNote(own), "one craft every 4 days")

    local function help(...)
        local list = {}
        for i, source in ipairs({ ... }) do list[i] = { recipe = { name = "P" .. i }, source = source } end
        return Text.PatternHelp(list)
    end
    T.eq("no pattern: no line", help(), nil)
    T.eq("nil: no line", Text.PatternHelp(nil), nil)
    T.eq("one", help("drop"), "A pattern would help: P1 (drop).")
    T.eq("two", help("quest", "unknown"), "A pattern would help: P1 (quest) and P2 (source not known).")
    T.eq("three", help("reputation", "drop", "drop"), "A pattern would help: P1 (reputation), P2 (drop) and 1 more.")
    T.eq("eleven", help("drop", "drop", "drop", "drop", "drop", "drop", "drop", "drop", "drop", "drop", "drop"),
        "A pattern would help: P1 (drop), P2 (drop) and 9 more.")

    local function offer(kind, reaches, points, crafts, copper)
        return Text.GreenOffer({ kind = kind, reaches = reaches, points = points, crafts = crafts, copper = copper })
    end
    T.eq("offer: further", offer("further", 295, 15, 110, 4341820),
        "Green recipes would take this plan to 295: about 110 more crafts, about 434g more after selling what you make.")
    T.eq("offer: points", offer("further", nil, 7.2, 1, 95050),
        "Green recipes would cover 7 more points: about 1 more craft, about 9g 50s 50c more after selling what you make.")
    -- Up to 20 crafts to the craft, more to the nearest ten.
    for crafts, text in pairs({ [14] = "14 more", [20] = "20 more", [21] = "20 more", [25] = "30 more", [169] = "170 more",
            [-20] = "20 fewer", [-37] = "40 fewer" }) do
        T.eq("offer: " .. crafts .. " crafts", offer("further", 290, 9, crafts, 0),
            "Green recipes would take this plan to 290: about " .. text .. " crafts.")
    end
    T.eq("offer: one point", offer("further", nil, 1.2, 2, 0), "Green recipes would cover 1 more point: about 2 more crafts.")
    T.eq("offer: further and less", offer("further", 290, 9, -3, -120000),
        "Green recipes would take this plan to 290: about 3 fewer crafts, about 12g less after selling what you make.")
    T.eq("offer: no crafts more, no money", offer("further", 290, 9, 0, 0.4), "Green recipes would take this plan to 290.")
    T.eq("offer: cheaper", offer("cheaper", nil, 0, 170, 230000),
        "Green recipes would save about 23g after selling what you make: about 170 more crafts.")
    T.eq("offer: cheaper, as many crafts", offer("cheaper", nil, 0, 0, 230000),
        "Green recipes would save about 23g after selling what you make.")
end)

-- Rows as "<kind> <text> | <right> [<button>]", for one card.
local function told(rows, card)
    local out = {}
    for _, r in ipairs(rows) do
        if r.card == card then
            local text = r.text or ""
            if r.right and r.right ~= "" then text = text .. " | " .. r.right end
            for _, b in ipairs(r.buttons or { r.button }) do text = text .. "[" .. b.text .. "]" end
            out[#out + 1] = text
        end
    end
    return table.concat(out, "\n")
end

T.section("a gap left by long cooldowns", function()
    local GREENR = recipe(61, "Spiced Chili", 200, 215, 230, 252)
    local MOON = recipe(62, "Mooncloth", 200, 215, 230, 252)
    MOON.itemId = 14342
    local ROBE = recipe(63, "Robe", 200, 215, 230, 252)
    local GLOVE = recipe(64, "Inferno Gloves", 240, 250, 262, 275, { unlearned = true })
    local item = { itemId = 14342, name = "Mooncloth", seconds = 342000 }
    local arcanite = { itemId = 12360, name = "Arcanite Bar", seconds = 172800 }
    local function gap(extra)
        local g = { from = 245, to = 250, reason = "cooldown", items = { item }, candidates = {},
            patterns = { { recipe = GLOVE, color = "orange", expectedSkillups = 1, costPerPoint = 5000, source = "drop" } },
            greens = { { recipe = GREENR, color = "green", expectedSkillups = 0.1, costPerPoint = 900 } },
            leftOut = { { recipe = MOON, color = "orange", expectedSkillups = 1, seconds = 342000, name = "Mooncloth" },
                { recipe = ROBE, color = "orange", expectedSkillups = 1, seconds = 342000, itemId = 14342, name = "Mooncloth" } } }
        for k, v in pairs(extra or {}) do g[k] = v end
        return g
    end
    local calls = {}
    local ctx = { onOtherRecipes = function() calls[#calls + 1] = "other" end, onToggleExpand = function() end,
        onShowRecipe = function() end, onResetPin = function() end,
        onUseAlternative = function(stage, alt) calls[#calls + 1] = alt.recipe.name .. " " .. stage.from .. "-" .. stage.to end }
    local function viewOf(g)
        return shopView(makePath({ currentSkill = 245, actualSkill = 245, targetSkill = 250, steps = {}, gaps = { g }, totalCost = 0 }))
    end
    local function drawn(g)
        local view = viewOf(g)
        local rows = Views.Path(view, ctx)
        return told(rows, "gap:" .. view.stages[1].key), rows, view
    end
    local text, rows, view = drawn(gap())
    T.eq("title, why, patterns, button", text, "No recipe without Mooncloth for 245-250. | NOW\n"
        .. "It is made once every 4 days, so LazyProf never picks it itself.\n"
        .. "A pattern would help: Inferno Gloves (drop).\n[Other recipes (4)]")
    for i = 1, 3 do T.check("row " .. i .. " wraps", rows[i].wrap == true) end
    T.eq("several materials", (drawn(gap({ items = { item, arcanite }, patterns = {} }))),
        "No recipe without Mooncloth and Arcanite Bar for 245-250. | NOW\n"
        .. "They have long cooldowns, so LazyProf never picks them itself.\n[Other recipes (3)]")
    local cloth = { itemId = 24271, name = "Spellcloth", seconds = 331200 }
    T.check("several materials, one wait", (drawn(gap({ items = { item, cloth }, patterns = {} }))):find(
        "They are made once every 4 days, so LazyProf never picks them itself.", 1, true))
    T.eq("cooldowns of their own only", (drawn(gap({ items = {}, patterns = {}, greens = {} }))),
        "No recipe without a long cooldown for 245-250. | NOW\nLazyProf never picks those by itself.\n[Other recipes (2)]")
    -- Both kinds in one stretch: a transmute that takes no Arcanite Bar, beside
    -- a recipe that does.
    local transmute = recipe(65, "Transmute: Iron to Gold", 200, 215, 230, 252)
    transmute.itemId = 3577
    local both = gap({ items = { arcanite }, patterns = {}, greens = {}, leftOut = {
        { recipe = ROBE, color = "orange", expectedSkillups = 1, seconds = 172800, itemId = 12360, name = "Arcanite Bar" },
        { recipe = transmute, color = "orange", expectedSkillups = 1, seconds = 82800, name = "Transmute: Iron to Gold" } } })
    T.eq("a cooldown of its own that makes none of the materials", (drawn(both)),
        "No recipe without a long cooldown for 245-250. | NOW\nLazyProf never picks those by itself.\n[Other recipes (2)]")
    transmute.itemId = 12360
    T.check("one that makes the material", (drawn(both)):find("No recipe without Arcanite Bar for 245-250.", 1, true))
    transmute.itemId = nil
    T.check("one that makes no item", (drawn(both)):find("No recipe without a long cooldown", 1, true))
    T.eq("no recipe, but a pattern", (drawn({ from = 245, to = 250, reason = "no recipe", patterns = gap().patterns })),
        "No recipe for 245-250: train elsewhere or missing data | NOW\n"
        .. "A pattern would help: Inferno Gloves (drop).\n[Other recipes (1)]")
    local tip = {}
    for _, line in ipairs(rows[1].tooltip) do tip[#tip + 1] = line.text end
    T.eq("its tooltip claims no missing data", table.concat(tip, " | "),
        "No recipe without Mooncloth for 245-250. | It is made once every 4 days, so LazyProf never picks it itself. | "
        .. "The path continues after the gap; totals exclude it.")
    local arrow = {}
    for _, line in ipairs(Views.ArrowTooltip(view)) do arrow[#arrow + 1] = line.text or line.left or "" end
    T.check("the arrow says the same", table.concat(arrow, "\n"):find("No recipe without Mooncloth for 245-250.", 1, true), table.concat(arrow, " / "))
    T.eq("nothing before you craft", Views.NextStep(view), nil)

    local panel = Views.OtherRecipes(view, view.stages[1], ctx)
    local lines = {}
    for _, r in ipairs(panel) do
        if r.kind == "pick" then
            lines[#lines + 1] = r.text .. " / " .. r.sub .. " / " .. (r.right or "-") .. " / " .. (r.button and r.button.text or "-")
        end
    end
    T.eq("the panel's rows", table.concat(lines, "\n"),
        "Inferno Gloves / pattern: drop / 50s a point / -\n"
        .. "Spiced Chili / you know it / 9s a point / Use\n"
        .. "Mooncloth / you know it, one craft every 4 days / - / Use\n"
        .. "Robe / you know it, needs Mooncloth, once every 4 days / - / Use")
    T.eq("its hint", panel[2].text, "It is made once every 4 days, so LazyProf never picks it itself.")
    panel[#panel - 1].button.onClick()
    T.eq("Use on a left-out recipe, over the gap", calls[#calls], "Robe 245-250")
    local only = viewOf({ from = 245, to = 250, reason = "no recipe", patterns = gap().patterns })
    panel = Views.OtherRecipes(only, only.stages[1], ctx)
    T.eq("patterns only: no hint", panel[2].text, "Recipe")
    T.eq("and no line about Use", panel[#panel].kind, "pick")

    -- Among the other recipes of an ordinary run.
    local run = shopView(makePath({ currentSkill = 143, actualSkill = 143, targetSkill = 160, gaps = {},
        prices = { [101] = 100, [163] = 100 }, steps = {
        step(A, 143, 160, 19, 1900, { alternatives = {
            { recipe = ROBE, color = "orange", expectedSkillups = 1, craftCost = 100, score = math.huge,
              leftOut = { seconds = 342000, itemId = 14342, name = "Mooncloth" } } } }) } }))
    local marked
    for _, r in ipairs(Views.OtherRecipes(run, run.stages[1], ctx)) do if r.alt then marked = r end end
    T.eq("an ordinary run's panel marks it", marked and marked.sub, "you know it, needs Mooncloth, once every 4 days")
    T.eq("with Use", marked and marked.button and marked.button.text, "Use")
end)

T.section("green recipes above the plan", function()
    local answers = {}
    local ctx = { onGreen = function(answer) answers[#answers + 1] = answer end, onToggleExpand = function() end,
        onOtherRecipes = function() end, onShowRecipe = function() end, onResetPin = function() end }
    local view = shopView(makePath())
    T.eq("nothing to offer: nothing", told(Views.Path(view, ctx), "green"), "")
    view.greenOffer = { kind = "further", reaches = 295, points = 15, crafts = 110, copper = 4341820 }
    local rows = Views.Path(view, ctx)
    T.eq("the offer", told(rows, "green"),
        "Green recipes would take this plan to 295: about 110 more crafts, about 434g more after selling what you make.\n"
        .. "Green crafts give a point only now and then, so the real number can differ.\n[Use green recipes][No thanks]")
    T.check("on top, wrapped", rows[1].card == "green" and rows[1].wrap and rows[2].wrap)
    rows[3].buttons[1].onClick()
    rows[3].buttons[2].onClick()
    view.greenOffer = { kind = "cheaper", points = 0, crafts = 170, copper = 230000 }
    T.check("cheaper", told(Views.Path(view, ctx), "green"):find("^Green recipes would save about 23g after"))
    view.greenOffer, view.greenTaken = nil, true
    rows = Views.Path(view, ctx)
    T.eq("taken, but no step is green", told(rows, "green"),
        "Green recipes are allowed; this plan needs none.[Leave them out]")
    T.check("wrapped", rows[1].wrap)
    rows[1].button.onClick()
    local run
    for _, stage in ipairs(view.stages) do
        if stage.kind == "craft" then run = stage end
    end
    local color, changes = run.color, run.colorChanges
    run.color = "green"
    T.eq("taken: a run green from its start", told(Views.Path(view, ctx), "green"), "Green recipes are in this plan.[Leave them out]")
    run.color, run.colorChanges = "yellow", { { skill = run.to - 0.5, color = "green" } }
    T.eq("taken: a run that turns green", told(Views.Path(view, ctx), "green"), "Green recipes are in this plan.[Leave them out]")
    run.color, run.colorChanges = color, changes
    T.eq("the answers", table.concat(answers, ","), "yes,no,no")
end)

-- The planner's own plan on the bundled data, through the views. (Last: it
-- puts another CraftLib in place.)
T.section("Use and Reset on real data", function()
    local World = require("scripts.lib.cooldownworld")
    local function plan(pin)
        local path, addon, lib = World.run({ prof = "tailoring", from = 280, to = 300, learned = "moon", felcloth = 4700,
            mooncloth = 210000, pins = pin and { { from = 280, to = 300, recipeId = pin } } })
        addon.PriceManager.PriceLine = function() return "" end
        for _, f in ipairs({ "Modules/Guide/Views.lua", "Modules/UI/Widgets/Kit.lua", "Modules/UI/Widgets/RowList.lua" }) do
            assert(loadfile(f))("LazyProf", addon)
        end
        local stages, summary = addon.Stages.Build(path, { inventory = {}, includeLearn = true,
            pins = addon.Pathfinder:GetPins("tailoring") })
        local ctx = {}
        for _, name in ipairs({ "onToggleExpand", "onOtherRecipes", "onShowRecipe", "onResetPin", "onGreen" }) do ctx[name] = function() end end
        local view = { path = path, stages = stages, summary = summary, skill = 280, expanded = {}, missing = { rows = {}, recipeRows = {} } }
        function ctx.onUseAlternative(stage, alt) addon.Pathfinder:PinRange("tailoring", stage.from, stage.to, alt.recipe.id) end
        return view, addon, ctx, lib
    end
    local function lineWith(view, addon, ctx, needle)
        for _, r in ipairs(addon.GuideViews.Path(view, ctx)) do
            if r.text and r.text:find(needle, 1, true) then return r end
        end
    end
    local view, addon, ctx = plan()
    T.eq("the gap", view.stages[1].kind .. " " .. view.stages[1].reason, "gap cooldown")
    T.check("its title", lineWith(view, addon, ctx, "No recipe without Mooncloth for 280-300.") ~= nil)
    local robe
    for _, r in ipairs(addon.GuideViews.OtherRecipes(view, view.stages[1], ctx)) do
        if r.kind == "pick" and r.text == "Mooncloth Robe" then robe = r end
    end
    T.check("the Robe is offered", robe and robe.button)
    robe.button.onClick()
    local pin = addon.Pathfinder:GetPins("tailoring")[1]
    T.eq("Use pins the gap", pin.from .. "-" .. pin.to, "280-300")

    local pinned, padd, pctx = plan(pin.recipeId)
    local stage
    for _, s in ipairs(pinned.stages) do if s.kind == "craft" then stage = stage or s end end
    T.eq("the Robe is the run", stage and stage.recipe.name, "Mooncloth Robe")
    local want = "Needs " .. (stage.quantity * 4) .. " Mooncloth, made once every 4 days."
    local line = lineWith(pinned, padd, pctx, want)
    T.check("its line", line ~= nil and line.wrap, want)
    pinned.expanded[padd.GuideViews.RowKey(stage)] = 1
    T.check("opened too", lineWith(pinned, padd, pctx, want) ~= nil)
    padd.Pathfinder:UnpinAt("tailoring", 280)
    T.eq("Reset takes the choice back", #padd.Pathfinder:GetPins("tailoring"), 0)

    pinned, padd, pctx = plan(World.MOONCLOTH_RECIPE)
    for _, s in ipairs(pinned.stages) do if s.kind == "craft" then stage = s end end
    T.eq("Mooncloth is the run", stage.recipe.name, "Mooncloth")
    T.check("one craft every 4 days", lineWith(pinned, padd, pctx, "One craft every 4 days: about ") ~= nil)
end)

T.finish()
