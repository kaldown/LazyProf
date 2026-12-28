-- scripts/test_profit_report.lua
--
-- The profit report: result rows of the engine turned into text lines. The
-- report is pure and is loaded here with an empty addon table. Most checks use
-- rows built by hand; one runs the real engine on the leggings so a renamed
-- field cannot pass unnoticed.
--
-- Run from the addon root:  lua5.1 scripts/test_profit_report.lua

package.path = "./?.lua;" .. package.path
local T = require("scripts.lib.check").new()

local LazyProf = {}
loadfile("Modules/Profit/Engine.lua")("LazyProf", LazyProf)
loadfile("Modules/Profit/Report.lua")("LazyProf", LazyProf)
for _, file in ipairs({ "Core/Constants.lua", "Modules/Profit/Unlearned.lua", "Modules/Profit/View.lua" }) do
    assert(loadfile(file))("LazyProf", LazyProf)   -- how to get a recipe
end
local World = require("scripts.lib.profitworld")
local E, R = LazyProf.ProfitEngine, LazyProf.ProfitReport

local NAMES = {
    [4304] = "Thick Leather", [8172] = "Cured Thick Hide", [8153] = "Wildvine", [8171] = "Thick Hide",
    [8150] = "Salt", [8212] = "Wild Leather Leggings", [500] = "Soulbound Gem",
}
local function names(id) return NAMES[id] or ("item " .. id) end

local function Head(extra)
    local head = {
        profession = "Leatherworking", mode = "vendor", minLeave = 2000,
        book = { build = "71037", count = 434, learned = 74, ms = 12 },
        books = {}, sources = { auctionator = true, tsm = false }, todayCount = 3, marketCount = 4,
        bagsOnly = false, loading = 0, cooldownCalls = { recipe = true, spell = false },
        names = names,
        facts = { withOutput = 400, several = 96, range = 5, cooldown = 3, notItem = 2, has10482 = true,
                  row10572 = { output = 8212, qmin = 1, qmax = 1, cooldown = false, learned = true,
                               reagents = { { itemId = 4304, count = 16 }, { itemId = 8172, count = 2 } } },
                  boundMet = { { itemId = 500, bind = 1 } } },
    }
    for k, v in pairs(extra or {}) do head[k] = v end
    return head
end

local function Has(lines, text)
    for _, l in ipairs(lines) do if l == text then return true end end
    return false
end
local function Contains(lines, part)
    for _, l in ipairs(lines) do if l:find(part, 1, true) then return true end end
    return false
end
local function Index(lines, text)
    for i, l in ipairs(lines) do if l == text then return i end end
end

local function Result(groups, counts)
    local g = { earns = {}, falls = {}, unjudged = {}, never = {} }
    for k, v in pairs(groups or {}) do g[k] = v end
    return { rows = {}, groups = g, counts = counts or { [0] = 5, [500] = 4, [1000] = 3, [2000] = 2, [5000] = 1 } }
end

local function Item(itemId, units, kind, price, extra)
    local item = { itemId = itemId, units = { n = units, d = 1 }, kind = kind, price = price, have = 0,
                   info = { kind = kind, source = kind == "fixed" and "vendor (list)" or "Auctionator, today", ageDays = 0,
                            disagree = false } }
    for k, v in pairs(extra or {}) do item[k] = v end
    return item
end

-- The leggings at Z = 2000 (what the engine gives for the owner's prices)
local function LeggingsRow(extra)
    local row = {
        recipe = { id = 10572, name = "Wild Leather Leggings" }, group = "earns",
        S = 11585, vendorS = 11585, C = 8200, leaves = 3385, leavesAtPay = 2003, room = 1.169,
        batch = 1, F_b = 0, M_b = 8200, tags = { disagree = false }, stockCrafts = 0,
        items = {
            Item(4304, 16, "market", 350, { payAll = 409, paySingle = 436, never = 494 }),
            Item(8153, 2, "market", 50, { payAll = 7, paySingle = 8, never = 7 }),
        },
        made = {},
    }
    for k, v in pairs(extra or {}) do row[k] = v end
    return row
end

T.section("money", function()
    T.eq("money: gold silver copper", R.Money(11585), "1g 15s 85c")
    T.eq("money: zero", R.Money(0), "0c")
    T.eq("money: zero parts dropped", R.Money(8200), "82s")
    T.eq("money: negative", R.Money(-8200), "-82s")
    T.eq("money: gold and copper", R.Money(10005), "1g 5c")
end)

T.section("helpers", function()
    T.eq("units: fraction", R.Units(E.Frac(3, 2)), "3/2")
    T.eq("units: whole", R.Units(E.Frac(4, 1)), "4")
    T.eq("fig: zero", R.Fig(0), "-")
    T.eq("fig: money", R.Fig(1234), "12s 34c")
    T.eq("percent: plus", R.Percent(1.0537), "+5%")
    T.eq("percent: minus", R.Percent(0.9961), "-1%")
    T.eq("percent: an even fall is not rounded past itself", R.Percent(98 / 100), "-2%")
    T.eq("percent: an even rise neither", R.Percent(115 / 100), "+15%")
    local off = 0
    for market = 1, 400 do
        for budget = 0, 2 * market do   -- in whole numbers: floor(100 * (budget - market) / market)
            if R.PercentValue(budget / market) ~= math.floor(100 * (budget - market) / market) then off = off + 1 end
        end
    end
    T.eq("percent: every ratio rounded down once", off, 0)
    T.eq("percent value: leggings", R.PercentValue(LeggingsRow({ room = 1.0537 }).room), 5)
    T.eq("percent value: vest", R.PercentValue(0.9961), -1)
    T.eq("reason text", R.ReasonText({ kind = "noVendor" }, { names = names }), "sells to no vendor")
end)

T.section("head", function()
    local lines = R.Lines(Result(), Head())
    T.eq("head: line 1", lines[1], "diag profit: Leatherworking sell to=vendor a craft must leave at least 20s")
    T.eq("head: line 2 read", lines[2], "book: build 71037 recipes=434 learned=74 read in 12 ms")
    local saved = R.Lines(Result(), Head({ book = { build = "71037", count = 434, learned = 74, savedAt = "2026-12-20" } }))
    T.eq("head: line 2 saved", saved[2], "book: build 71037 recipes=434 learned=74 saved book of 2026-12-20")
    T.eq("head: line 3", lines[3], "prices: Auctionator=yes TSM=no; auction prices of today from Auctionator: 3 of the 4 reagents of these recipes that have an auction price")
    T.eq("head: pay at most line", lines[4], "pay at most: from the prices shown here; the figures of one recipe belong together")
    T.eq("head: legend 1", lines[5], "  buying all: holds when every auction reagent is bought at or under its figure; if only this one is missing: the rest at the prices shown; never above, buying all: past it the craft loses money")
    T.eq("head: legend 2", lines[6], "  leaves A to B: A when every reagent costs its buying-all figure, B at the prices shown; room: how much all auction prices together may rise (or must fall, with a minus)")
    T.eq("head: legend 3", lines[7], "  owned reagents count at the price shown, not as free")
    T.eq("head: counts", lines[8], "recipes that leave at least, at the prices shown: 0c 5, 5s 4, 10s 3, 20s 2, 50s 1")
    T.eq("head: with crafts", R.Lines(Result(), Head({ crafts = 10 }))[1],
        "diag profit: Leatherworking sell to=vendor a craft must leave at least 20s crafts=10")
    T.check("head: no loading line when nothing loads", not Contains(lines, "names loading"))
    T.check("head: loading line", Has(R.Lines(Result(), Head({ loading = 3 })),
        "items or names loading: 3 - run the command again in a moment"))
    T.check("head: saved books line", Has(R.Lines(Result(), Head({ books = { "Alchemy", "Leatherworking" } })),
        "books saved: Alchemy, Leatherworking - reagents are made only through learned recipes of these; open a profession and run the command to add its book"))
    local old = R.Lines(Result(), Head({ books = { "Alchemy", "Cooking" }, oldBooks = { "Alchemy", "Cooking" } }))
    T.eq("head: books of another build follow the books line", old[4],
        "  not used, read by another game or addon version: Alchemy, Cooking - open their windows and run the command again")
    T.check("head: no such line without one", not Contains(R.Lines(Result(), Head({ books = { "Alchemy" }, oldBooks = {} })),
        "another game or addon version"))
    local NO_COOLDOWNS = "cooldowns not known: the game offers no call for them; a recipe with a cooldown may be used to make a reagent"
    T.check("head: a cooldown call the game has: no line", not Contains(lines, "cooldowns not known"))
    T.check("head: the other call alone: no line", not Contains(R.Lines(Result(),
        Head({ cooldownCalls = { recipe = false, spell = true } })), "cooldowns not known"))
    T.check("head: neither cooldown call", Has(R.Lines(Result(), Head({ cooldownCalls = { recipe = false, spell = false } })),
        NO_COOLDOWNS))
    local unnoted = Head(); unnoted.cooldownCalls = nil
    T.check("head: calls nobody noted count as not known", Has(R.Lines(Result(), unnoted), NO_COOLDOWNS))
    local none = R.Lines(Result(), Head({ book = { build = "71037", count = 434, learned = 0, ms = 12 } }))
    T.eq("head: no learned recipe known", none[3],
        "no learned recipe known: open the profession window and run the command again")
    T.check("head: then no empty groups, but the book facts", not Contains(none, "== Earns") and not Contains(none, "== Never")
        and Contains(none, "== Book facts"))
    T.check("head: no price addon", Has(R.Lines(Result(), Head({ sources = { auctionator = false, tsm = false } })),
        "prices: no price addon found - install Auctionator or TSM"))
    T.check("stock: bags only line", Has(R.Lines(Result(), Head({ bagsOnly = true })),
        "stock: bags only - install Syndicator to count the bank and alts"))
    T.check("head: no auction line in vendor mode", not Contains(lines, "sell to auction"))
end)

T.section("earns row", function()
    local lines = R.Lines(Result({ earns = { LeggingsRow() } }), Head())
    T.check("earns row: leggings at Z=2000",
        Has(lines, "Wild Leather Leggings: costs 82s sells for 1g 15s 85c leaves 20s 3c to 33s 85c room +16%"))
    T.check("item line: pay at most buying all 4s 9c | if only this one is missing 4s 36c | never above, buying all, 4s 94c",
        Contains(lines, "pay at most buying all 4s 9c | if only this one is missing 4s 36c | never above, buying all, 4s 94c"))
    T.check("item line: whole", Has(lines, "  16 x Thick Leather at 3s 50c (Auctionator, today) market | pay at most buying all 4s 9c | if only this one is missing 4s 36c | never above, buying all, 4s 94c | have 0"))
    local older = LeggingsRow()
    older.items[1].info = { kind = "market", source = "Auctionator, 2 days old", ageDays = 2, disagree = false }
    T.check("item line: an older price is not called today's", Contains(R.Lines(Result({ earns = { older } }), Head()),
        "  16 x Thick Leather at 3s 50c (Auctionator, 2 days old) market"))
    T.check("earns row: title", Has(lines, "== Earns today (1) =="))
    T.check("wording: no limit", not Contains(lines, "limit"))

    local row = LeggingsRow()
    row.items[2].paySingle = 0
    row.items[2].payAll = -3
    local l2 = R.Lines(Result({ earns = { row } }), Head())
    T.check("single at or below 0 shows -", Contains(l2, "if only this one is missing - |"))
    T.check("pay at most below 0 shows -", Contains(l2, "buying all - | if only"))

    local dis = LeggingsRow()
    dis.items[1].info.disagree = true
    T.check("item line: sources disagree is marked",
        Contains(R.Lines(Result({ earns = { dis } }), Head()), "(Auctionator, today) market, sources disagree | pay at most"))

    local dear = LeggingsRow({ leavesDearer = -2215, disputed = { 4304, 8153 } })
    T.check("earns row: ends with what is left at the dearer price", Has(R.Lines(Result({ earns = { dear } }), Head()),
        "Wild Leather Leggings: costs 82s sells for 1g 15s 85c leaves 20s 3c to 33s 85c room +16%"
        .. ", sources disagree on Thick Leather, Wildvine: at the dearer price it leaves -22s 15c"))

    local noInfo = LeggingsRow()
    noInfo.items[1].info = nil
    T.check("item line: no info", Contains(R.Lines(Result({ earns = { noInfo } }), Head()), "at 3s 50c market |"))

    local old = LeggingsRow()
    old.items[1].info.source = "Auctionator, 2 days old"
    local ol = R.Lines(Result({ earns = { old } }), Head())
    T.check("item line: the source label is printed as it is, the age once",
        Contains(ol, "(Auctionator, 2 days old) market") and not Contains(ol, "days old, "))
end)

T.section("falls row", function()
    local row = LeggingsRow({ group = "falls", leaves = 500, room = 0.9, above = { 4304 } })
    local lines = R.Lines(Result({ falls = { row } }), Head())
    T.check("falls row: room below zero", Has(lines, "Wild Leather Leggings: costs 82s sells for 1g 15s 85c leaves 5s room -10%"))
    T.check("falls row names the reagents above their pay at most", Has(lines, "  above pay at most: Thick Leather"))
    T.check("falls row: title", Has(lines, "== Earns when prices fall (1) =="))
end)

T.section("all fixed", function()
    local row = LeggingsRow({ M_b = 0, F_b = 8200, room = nil, leavesAtPay = nil,
        items = { Item(8150, 2, "fixed", 100) } })
    local lines = R.Lines(Result({ earns = { row } }), Head())
    T.check("all fixed: says so, no room",
        Has(lines, "Wild Leather Leggings: costs 82s sells for 1g 15s 85c leaves 33s 85c - every reagent has a fixed price, nothing to pay at most"))
    T.check("fixed and bound item lines have no pay-at-most figures",
        Has(lines, "  2 x Salt at 1s (vendor (list)) fixed | have 0"))
    local gem = Item(500, 1, "bound", 300)
    gem.info = nil
    local b = LeggingsRow({ items = { gem } })
    T.check("bound item line has no figures",
        Has(R.Lines(Result({ earns = { b } }), Head()), "  1 x Soulbound Gem cannot be bought, counted at the 3s a vendor pays for it | have 0"))
    local gem2 = Item(500, 1, "bound", 300, { have = 2 })   -- info is a market PriceInfo
    local l3 = R.Lines(Result({ earns = { LeggingsRow({ items = { gem2 } }) } }), Head())
    T.check("bound: no today, no source",
        Has(l3, "  1 x Soulbound Gem cannot be bought, counted at the 3s a vendor pays for it | have 2")
        and not Contains(l3, "Soulbound Gem today"))
end)

T.section("made items, units", function()
    local row = LeggingsRow({
        items = { Item(4304, 1, "market", 350, { payAll = 400, paySingle = 410, never = 450 }) },
        made = {
            { itemId = 8172, maker = { name = "Cured Thick Hide" }, units = { n = 2, d = 1 }, orBuy = 1500 },
            { itemId = 8171, maker = { name = "Thick Hide maker" }, units = { n = 1, d = 4 } },
        },
    })
    row.items[1].units = { n = 1, d = 4 }
    local lines = R.Lines(Result({ earns = { row } }), Head())
    T.check("made: with orBuy", Has(lines, "  makes 2 x Cured Thick Hide with Cured Thick Hide; or buy it for at most 15s"))
    T.check("made: without orBuy", Has(lines, "  makes 1/4 x Thick Hide with Thick Hide maker"))
    T.check("units: fraction", Contains(lines, "  1/4 x Thick Leather at 3s 50c"))
end)

T.section("stock", function()
    local row = LeggingsRow({ stockCrafts = 3, boundCrafts = { crafts = 4, items = { 500 } } })
    local lines = R.Lines(Result({ earns = { row } }), Head())
    T.check("stock: enough for", Has(lines, "  stock: enough for 3 crafts"))
    local one = LeggingsRow({ stockCrafts = 1, boundCrafts = { crafts = 1, items = { 500 } } })
    local ol = R.Lines(Result({ earns = { one } }), Head())
    T.check("1 craft, not 1 crafts", Has(ol, "  stock: enough for 1 craft")
        and Contains(ol, "  holds for 1 craft only: ") and not Contains(ol, "1 crafts"))
    T.check("bound: holds for n crafts only",
        Has(lines, "  holds for 4 crafts only: Soulbound Gem cannot be bought, only what you have counts"))
    local none = R.Lines(Result({ earns = { LeggingsRow() } }), Head())
    T.check("stock: no line at 0", not Contains(none, "stock: enough"))
end)

T.section("totals", function()
    local row = LeggingsRow({
        batch = 2, tags = { disagree = false, batch = 2 },
        boundCrafts = { crafts = 4, items = { 500 } },
        items = { Item(4304, 16, "market", 350, { have = 8, payAll = 409, paySingle = 436, never = 494 }),
                  Item(500, 1, "bound", 300, { have = 1 }) },
        made = { { itemId = 8172, maker = { name = "Cured Thick Hide" }, units = { n = 2, d = 1 } } },
        totals = { crafts = 5, spendNow = 24500,
                   items = { [4304] = { need = 80, have = 8, buy = 72 }, [500] = { need = 5, have = 1, buy = 0 },
                             [8172] = { need = 10, have = 0, buy = 0 } },
                   makes = { [8172] = { crafts = 10, leftover = 3 } }, short = { 500 } },
    })
    local lines = R.Lines(Result({ earns = { row } }), Head())
    T.check("totals: item", Has(lines, "  for 5 crafts: Thick Leather need 80 have 8 to buy 72"))
    T.check("totals: bound item has no to buy", Has(lines, "  for 5 crafts: Soulbound Gem need 5 have 1"))
    T.check("totals: made item", Has(lines, "  for 5 crafts: Cured Thick Hide need 10 have 0 to make 10 crafts of Cured Thick Hide"))
    T.check("totals: spend now says without", Has(lines, "  You spend now: 2g 45s, without Soulbound Gem"))
    T.check("totals: cannot be bought", Has(lines, "  cannot be bought: Soulbound Gem"))
    T.check("totals: left over", Has(lines, "  left over: 3 x Cured Thick Hide"))
    T.check("totals: figures do not hold",
        Has(lines, "  the figures of a craft do not hold for 5 crafts: what you hold lasts for 4 crafts"))
    T.check("tags: batch", Has(lines, "  tags: nothing made is left over for crafts in multiples of 2"))

    local ok = LeggingsRow({ totals = { crafts = 3, spendNow = 100, items = {}, makes = {}, short = {} } })
    local l2 = R.Lines(Result({ earns = { ok } }), Head())
    local single = LeggingsRow({ totals = { crafts = 1, spendNow = 100, items = { [4304] = { need = 16, have = 0, buy = 16 } }, makes = {}, short = {} } })
    T.check("totals: 1 craft", Contains(R.Lines(Result({ earns = { single } }), Head()), "  for 1 craft: Thick Leather need 16"))
    T.check("totals: plain spend now", Has(l2, "  You spend now: 1s"))
    T.check("totals: no warning when the figures hold", not Contains(l2, "do not hold"))
    T.check("totals: an item missing from the totals prints nothing", not Contains(l2, "for 3 crafts: Thick"))
end)

T.section("sell instead", function()
    local row = LeggingsRow({ sellInstead = { reagents = 12000, craft = 11585 } })
    row.items[1].have = 4
    T.check("sell instead: printed with a market reagent owned",
        Has(R.Lines(Result({ earns = { row } }), Head()),
            "  reagents worth more than the craft: the auction reagents of one craft would sell for about 1g 20s after the cut, if they sell (the crafted item brings 1g 15s 85c)"))
    local none = LeggingsRow({ sellInstead = { reagents = 12000, craft = 11585 } })
    T.check("sell instead: printed only with a market reagent owned",
        not Contains(R.Lines(Result({ earns = { none } }), Head()), "reagents worth more than the craft"))
end)

T.section("tags", function()
    local row = LeggingsRow({ tags = { disagree = true, cooldown = true, range = { 1, 2 }, needs = { "Anvil", "Forge" } } })
    local tl = R.Lines(Result({ earns = { row } }), Head({ mode = "auction" }))
    T.check("tags: all", Has(tl, "  tags: cooldown, makes 1-2, needs: Anvil, Forge"))
    local first = tl[Index(tl, "== Earns today, auction sales are potential (1) ==") + 1]
    T.check("sale price disagreement ends the first line",
        first:sub(-#", sources disagree on the sale price") == ", sources disagree on the sale price")
end)

T.section("unjudged", function()
    local function Row(reason) return { recipe = { id = 1, name = "X" }, group = "unjudged", reason = reason, items = {}, made = {},
                                        tags = {}, stockCrafts = 2 } end
    local function One(reason)
        return R.Lines(Result({ unjudged = { Row(reason) } }), Head())
    end
    T.check("unjudged: no price", Has(One({ kind = "noPrice", itemId = 4304 }),
        "X: cannot be judged - no price for Thick Leather: scan the auction house, or open the merchant that sells it"))
    T.check("unjudged: no price for the crafted item", Has(One({ kind = "noPrice", itemId = 8212, crafted = true }),
        "X: cannot be judged - no auction price for Wild Leather Leggings, and no vendor buys it: scan the auction house"))
    T.check("unjudged: a reagent to choose", Has(One({ kind = "odd", odd = "a reagent to choose" }),
        "X: cannot be judged - needs a reagent you choose, so its cost is not known"))
    T.check("unjudged: old", Has(One({ kind = "old", itemId = 4304, days = 5 }),
        "X: cannot be judged - price of Thick Leather is 5 days old: scan the auction house"))
    T.check("unjudged: old, no age", Has(One({ kind = "old", itemId = 4304 }),
        "X: cannot be judged - price of Thick Leather has no known age: scan the auction house"))
    T.check("unjudged: bound", Has(One({ kind = "bound", itemId = 500 }),
        "X: cannot be judged - Soulbound Gem cannot be bought and you have too few of it"))
    T.check("unjudged: loading", Has(One({ kind = "loading", itemId = 4304 }),
        "X: cannot be judged - data for Thick Leather still loading: run the command again"))
    for odd, text in pairs({
        ["no item"] = "makes no item, so there is nothing to sell",
        ["not an item"] = "needs something that is not an item",
        ["no count"] = "the game does not say how many items it needs or makes",
        ["no reagents"] = "the game lists no reagents for it",
        ["no schematic"] = "the game gives no details of it",
        ["something new"] = "the game's data for it cannot be used (something new)",
    }) do
        T.check("unjudged: odd, " .. odd, Has(One({ kind = "odd", odd = odd }), "X: cannot be judged - " .. text))
    end
    T.check("unjudged: no vendor", Has(One({ kind = "noVendor", itemId = 8212 }), "X: cannot be judged - sells to no vendor"))
    T.check("unjudged: no stock line", not Contains(One({ kind = "noVendor", itemId = 8212 }), "stock"))
    T.check("unjudged: title", Has(One({ kind = "noVendor", itemId = 8212 }), "== Cannot be judged (1) =="))
end)

T.section("never", function()
    local lines = R.Lines(Result({ never = { { recipe = { id = 2, name = "Dear Thing" }, group = "never", items = {}, made = {}, tags = {} } } }), Head())
    T.check("never: one line per recipe name", Has(lines, "== Never leaves 20s (1) ==") and Has(lines, "Dear Thing"))
    T.eq("never: nothing after the name but the facts", lines[Index(lines, "Dear Thing") + 1], "== Book facts (to confirm in game) ==")
end)

T.section("hidden recipes", function()
    T.eq("head: after the book", R.Lines(Result(), Head({ hidden = 3 }))[3],
        "hidden: 3 (left out here as on the Profit tab; Show hidden brings them back)")
    T.check("none: no word", not Contains(R.Lines(Result(), Head()), "hidden"))
end)

T.section("not learned", function()
    local counts = { listed = 490, taken = 251, specialization = 25, currency = 0, unproven = 77, notInData = 137 }
    local on = { profession = "leatherworking", unlearned = counts, skill = 275 }
    local line = "not learned: listed 490, needs a specialization 25, currency setting off 0, not confirmed 77, "
        .. "not in the recipe data 137"
    T.eq("head: after the book", R.Lines(Result(), Head(on))[3], line)
    T.check("head: switched off", not Contains(R.Lines(Result(), Head()), "not learned"))

    NAMES[7449] = "Pattern: Leggings"
    local function Recipe(name, proof, source, answers)
        local toLearn = World.toLearn(source, answers)
        toLearn.proof = proof
        return { id = 1, name = name, learned = true, toLearn = toLearn }
    end
    local SOLD = { type = "vendor", itemId = 7449, cost = 10000 }
    local grey = LeggingsRow({ recipe = Recipe("Wild Leather Leggings", "data", SOLD, { skill = 290 }) })
    local lines = R.Lines(Result({ earns = { grey } }), Head(on))
    local at = Index(lines, "Wild Leather Leggings (not learned, data): costs 82s sells for 1g 15s 85c leaves 20s 3c to 33s 85c room +16%")
    T.check("a judged row", at, table.concat(lines, "\n"))
    T.eq("how to get it", lines[at + 1], "  Pattern: Leggings, 1g at a vendor. Paid back after 3 crafts.")
    T.eq("the skill it takes", lines[at + 2], "  Needs Leatherworking 290 (you have 275).")
    T.check("then its reagents", lines[at + 3]:find("^  16 x Thick Leather"))

    lines = R.Lines(Result({
        unjudged = { { recipe = Recipe("Hood", "trainer", { type = "trainer" }), reason = { kind = "noVendor" }, group = "unjudged" } },
        never = { { recipe = Recipe("Gloves", "auction", { type = "drop", itemId = 7449 }), group = "never", leaves = -5 } },
    }), Head(on))
    at = Index(lines, "Hood (not learned, trainer): cannot be judged - sells to no vendor")
    T.check("one that cannot be judged", at and lines[at + 1] == "  Taught by any Leatherworking trainer, fee not known.",
        table.concat(lines, "\n"))
    at = Index(lines, "Gloves (not learned, auction)")
    T.check("one that never leaves it", at and lines[at + 1] == "  Pattern: Leggings is a drop.", table.concat(lines, "\n"))

    local broken = Recipe("Hood", "data", SOLD)
    broken.toLearn.Facts = function() error("no answer") end
    LazyProf.Debug = function() end
    T.check("cannot be told: the row all the same", Has(R.Lines(Result({ never = { { recipe = broken, group = "never" } } }),
        Head(on)), "Hood (not learned, data)"))

    T.check("no learned recipe: they are written all the same", Index(R.Lines(Result({ earns = { grey } }), Head({
        unlearned = counts, book = { build = "71037", count = 434, learned = 0, ms = 12 } })), "== Earns today (1) =="))

    -- made with one: no profit rests on it unsaid
    local made = LeggingsRow({ made = { { itemId = 8172, units = E.Frac(2, 1), maker = Recipe("Cured Thick Hide", "data", { type = "trainer" }) } } })
    T.check("a maker", Has(R.Lines(Result({ earns = { made } }), Head()), "  makes 2 x Cured Thick Hide with Cured Thick Hide (not learned)"))

    -- there for the shopping order alone
    local mine = LeggingsRow()
    grey.orderOnly = true
    local hidden = { recipe = Recipe("Hood", "order", SOLD), group = "never", orderOnly = true }
    T.eq("for the order alone: as if it were not there",
        table.concat(R.Lines(Result({ earns = { grey, mine }, never = { hidden } }), Head()), "\n"),
        table.concat(R.Lines(Result({ earns = { mine } }), Head()), "\n"))
end)

T.section("auction mode", function()
    local row = LeggingsRow({ S = 14250, vendorS = 11585, leaves = 6050, leavesAtPay = 2003,
        saleInfo = { kind = "market", source = "Auctionator, 2 days old", ageDays = 2 } })
    local lines = R.Lines(Result({ earns = { row } }), Head({ mode = "auction" }))
    T.check("auction mode: potential titles and the vendor outcome",
        Has(lines, "== Earns today, auction sales are potential (1) ==")
        and Has(lines, "== Earns when prices fall, auction sales are potential (0) ==")
        and Contains(lines, "leaves 20s 3c to 60s 50c room +16% (if it does not sell: a vendor pays 1g 15s 85c, "
            .. "leaves -6s 62c to 33s 85c, and the auction deposit is lost)"))
    T.check("auction mode: the sale price says its source and age",
        Contains(lines, "sells for 1g 42s 50c (Auctionator, 2 days old) leaves"))
    local allFixed = LeggingsRow({ S = 14250, vendorS = 11585, M_b = 0, F_b = 8200, leaves = 6050, items = {} })
    allFixed.leavesAtPay, allFixed.room = nil, nil
    T.check("auction mode: without buying-all figures one amount", Contains(R.Lines(Result({ earns = { allFixed } }),
        Head({ mode = "auction" })), "a vendor pays 1g 15s 85c, leaves 33s 85c, and the auction deposit is lost)"))
    T.check("auction mode: head line", Contains(lines, "sell to auction: potential - counts the lowest listed price"))
    T.check("auction mode: head says auction", lines[1]:find("sell to=auction", 1, true) ~= nil)
    local loss = LeggingsRow({ S = 14250, vendorS = 5000, leaves = 6050, leavesAtPay = 2003 })
    T.check("auction mode: the vendor outcome may be a loss",
        Contains(R.Lines(Result({ earns = { loss } }), Head({ mode = "auction" })), "a vendor pays 50s, leaves -72s 47c to -32s, and the auction deposit is lost)"))
    for note, text in pairs({ bound = "this item cannot be sold at auction", ["no auction price"] = "no auction price",
            ["too old"] = "the auction price is too old", ["below vendor"] = "pays at least as much as the auction house" }) do
        local vend = LeggingsRow({ saleNote = note })
        T.check("auction mode: vendor price counted says why: " .. note,
            Contains(R.Lines(Result({ earns = { vend } }), Head({ mode = "auction" })), "(sold to a vendor: " .. text .. ")"))
    end
end)

T.section("disenchant mode", function()
    NAMES[11176], NAMES[16202], NAMES[14343] = "Dream Dust", "Lesser Eternal Essence", "Small Brilliant Shard"
    local function Outcome(itemId, chance, from, to, price, source)
        return { itemId = itemId, chance = chance, from = from, to = to, price = price,
                 info = { kind = "market", price = price, source = source, ageDays = 0 } }
    end
    local row = LeggingsRow({ disenchant = { S = 11585, vendorS = 50, disagree = false, outcomes = {
        Outcome(11176, 75, 2, 5, 1200, "Auctionator, today"),
        Outcome(16202, 22, 1, 2, 9000, "TSM, age not known"),
        Outcome(14343, 3, 1, 1, 30050, "your price, typed 2026-12-27"),
    } } })
    local function Left(why, extra)
        local left = { recipe = { id = 1, name = "Left " .. tostring(why) }, group = "unjudged", items = {}, made = {}, tags = {},
                       reason = { kind = "noDisenchant", why = why, itemId = 8212 } }
        for k, v in pairs(extra or {}) do left[k] = v end
        return left
    end
    local missing = { recipe = { id = 9, name = "X" }, group = "unjudged", items = {}, made = {}, tags = {},
                      reason = { kind = "noPrice", itemId = 14343, outcome = true } }
    local DIS = { mode = "disenchant" }
    local lines = R.Lines(Result({ earns = { row }, unjudged = { Left("not"), Left("not"), Left("bound"),
        Left("unknown"), Left("not", { orderOnly = true }), missing } }), Head(DIS))
    T.eq("line 1", lines[1], "diag profit: Leatherworking sell to=disenchant a craft must leave at least 20s")
    local at = Index(lines, "sell to disenchant: an average over many crafts, after the 5% cut; "
        .. "one craft can bring much less or more")
    T.check("the head says what the figure is", at, table.concat(lines, "\n"))
    T.eq("then what is left out, not what the order alone needs", lines[at + 1],
        "left out: cannot be disenchanted 2, bind when picked up 1, not known yet 1")
    T.eq("then the check", lines[at + 2], "check against Auctionator: not available")
    T.check("no word of auction sales", not Contains(lines, "auction sales are potential")
        and not Contains(lines, "sell to auction"))
    T.check("titles", Has(lines, "== Earns today, on average (1) ==")
        and Has(lines, "== Earns when prices fall, on average (0) ==") and Has(lines, "== Never leaves 20s (0) =="))
    T.check("what is left out is not listed again", Has(lines, "== Cannot be judged (1) ==") and not Contains(lines, "Left "))
    T.check("a material without a price", Has(lines, "X: cannot be judged - no price for Small Brilliant Shard, "
        .. "which it disenchants into: scan the auction house"))
    at = Index(lines, "Wild Leather Leggings: costs 82s disenchants for 1g 15s 85c leaves 20s 3c to 33s 85c room +16%")
    T.check("a row", at, table.concat(lines, "\n"))
    T.eq("its materials 1", lines[at + 1], "  disenchants into: 75% 2-5 x Dream Dust at 12s (Auctionator, today)")
    T.eq("its materials 2", lines[at + 2], "  disenchants into: 22% 1-2 x Lesser Eternal Essence at 90s (TSM, age not known)")
    T.eq("its materials 3", lines[at + 3],
        "  disenchants into: 3% 1 x Small Brilliant Shard at 3g 50c (your price, typed 2026-12-27)")
    T.check("then its reagents", lines[at + 4]:find("^  16 x Thick Leather"))
    T.check("under a copper: counted when there is one", Has(R.Lines(Result({ unjudged = { Left("nothing") } }), Head(DIS)),
        "left out: cannot be disenchanted 0, bind when picked up 0, not known yet 0, under a copper 1"))
    T.check("a reason nobody named counts as not known", Has(R.Lines(Result({ unjudged = { Left("new"), Left(nil) } }), Head(DIS)),
        "left out: cannot be disenchanted 0, bind when picked up 0, not known yet 2"))
    for _, mode in ipairs({ "vendor", "auction" }) do
        local other = R.Lines(Result({ earns = { row } }), Head({ mode = mode }))
        T.check(mode .. ": not a word of it", not Contains(other, "disenchant") and not Contains(other, "check against")
            and not Contains(other, "left out"))
    end

    local function Says(reason) return R.ReasonText(reason, { names = names }) end
    T.eq("reason: not", Says({ kind = "noDisenchant", why = "not", itemId = 8212 }),
        "Wild Leather Leggings cannot be disenchanted")
    T.eq("reason: bound", Says({ kind = "noDisenchant", why = "bound", itemId = 8212 }),
        "Wild Leather Leggings binds when picked up, and this character has no Enchanting")
    T.eq("reason: unknown", Says({ kind = "noDisenchant", why = "unknown", itemId = 8212 }),
        "what Wild Leather Leggings disenchants into is not known yet")
    T.eq("reason: nothing", Says({ kind = "noDisenchant", why = "nothing", itemId = 8212 }),
        "Wild Leather Leggings disenchants into less than one copper at these prices")
    T.eq("reason: a material's price too old", Says({ kind = "old", itemId = 11176, days = 4, outcome = true }),
        "price of Dream Dust is 4 days old: scan the auction house")
end)

T.section("disenchant mode: the check", function()
    local function Lines(check)
        return R.Lines(Result(), Head({ mode = "disenchant", check = check }))
    end
    local apart = {}
    for i = 1, 41 do apart[i] = { itemId = i, ours = 10500, theirs = 9000 } end
    apart[1].itemId = 8212
    local lines = Lines({ compared = 312, near = 271, ratio = 0.95, apart = apart })
    local at = Index(lines, "check against Auctionator: 312 items compared, 271 alike, usual ratio 0.95")
    T.check("the numbers", at, table.concat(lines, "\n"))
    T.eq("one apart", lines[at + 1], "  Wild Leather Leggings: ours 1g 5s, Auctionator 90s")
    T.check("40 of them and no more", lines[at + 40] == "  item 40: ours 1g 5s, Auctionator 90s"
        and lines[at + 41] == "== Earns today, on average (0) ==", lines[at + 41])
    T.check("the ratio has two digits", Has(Lines({ compared = 2, near = 2, ratio = 1, apart = {} }),
        "check against Auctionator: 2 items compared, 2 alike, usual ratio 1.00"))
    T.check("nothing to compare", Has(Lines({ compared = 0, near = 0, apart = {} }),
        "check against Auctionator: 0 items compared"))
end)

T.section("book facts", function()
    local lines = R.Lines(Result(), Head())
    T.check("book facts block", Has(lines, "== Book facts (to confirm in game) ==")
        and Has(lines, "recipes with an output item: 400") and Has(lines, "making several a craft: 96")
        and Has(lines, "with a range: 5")
        and Has(lines, "with a cooldown: 3 (calls: GetRecipeCooldown=yes GetSpellBaseCooldown=no)")
        and Has(lines, "with a non-item reagent: 2")
        and Has(lines, "Cured Thick Hide (10482) in the book: yes")
        and Has(lines, "Wild Leather Leggings (10572): output=8212 count=1-1 reagents=16 x 4304, 2 x 8172 cooldown=no learned=yes")
        and Has(lines, "bound reagents met: 500=1"))
    T.check("book facts: no names without a cooldown list", not Contains(lines, "(spell)"))
    local named = Head()
    named.facts.cooldowns = { { name = "Mooncloth", by = "spell" }, { name = "Transmute: Arcanite", by = "recipe" }, { name = "Old" } }
    local nl = R.Lines(Result(), named)
    T.check("book facts: names each recipe with a cooldown and the call that told",
        nl[(Index(nl, "with a cooldown: 3 (calls: GetRecipeCooldown=yes GetSpellBaseCooldown=no)") or 0) + 1]
            == "  Mooncloth (spell), Transmute: Arcanite (recipe), Old (?)")
    local unknown = Head()
    unknown.cooldownCalls = nil
    unknown.facts.row10572.reagents[2].count = nil
    local l3 = R.Lines(Result(), unknown)
    T.check("book facts: cooldown calls nobody noted are ?, not no",
        Has(l3, "with a cooldown: 3 (calls: GetRecipeCooldown=? GetSpellBaseCooldown=?)"))
    T.check("book facts: a reagent without a count is ?", Contains(l3, "reagents=16 x 4304, ? x 8172"))
    local f = Head(); f.facts.row10572 = nil; f.facts.boundMet = {}; f.facts.has10482 = false
    local l2 = R.Lines(Result(), f)
    T.check("book facts: absent", Has(l2, "Wild Leather Leggings (10572): not in the book") and Has(l2, "bound reagents met: none")
        and Has(l2, "Cured Thick Hide (10482) in the book: no"))
end)

T.section("whole report", function()
    local lines = R.Lines(Result({ earns = { LeggingsRow({ stockCrafts = 2 }) },
        unjudged = { { recipe = { id = 1, name = "X" }, group = "unjudged", reason = { kind = "noVendor", itemId = 1 },
                       items = {}, made = {}, tags = {} } } }), Head({ mode = "auction", bagsOnly = true,
                       books = { "Alchemy" }, loading = 1 }))
    local bad, limit
    for _, l in ipairs(lines) do
        if l:find("[\128-\255]") then bad = l end
        if l:lower():find("limit", 1, true) then limit = l end
    end
    T.check("ascii only: every line", bad == nil, bad)
    T.check("wording: no \"limit\" anywhere", limit == nil, limit)
end)

-- The real engine on the leggings: the report reads the fields the engine writes.
T.section("end to end", function()
    local NONE = { kind = "none", source = "none", tooOld = false, disagree = false }
    local function market(p) return { kind = "market", price = p, source = "Auctionator, today", ageDays = 0, tooOld = false, disagree = false } end
    local prices = { [4304] = market(350), [8172] = market(1250), [8153] = market(50) }
    local LEGGINGS = { id = 10572, name = "Wild Leather Leggings", learned = true, output = 8212, qmin = 1, qmax = 1,
                       reagents = { { itemId = 4304, count = 16 }, { itemId = 8172, count = 2 }, { itemId = 8153, count = 2 } } }
    local ctx = {
        mode = "vendor", minLeave = 2000, cutPercent = 5, staleDays = 3,
        recipes = { [10572] = LEGGINGS }, judge = { 10572 },
        price = function(id) return prices[id] or NONE end,
        market = function() return NONE end,
        facts = function(id) return { sell = id == 8212 and 11585 or 0, bind = 0 } end,
        bound = function() return false end,
        stock = {}, crafts = nil,
    }
    local result = E.Judge(ctx)
    local lines = R.Lines(result, Head())
    T.check("end to end: the earns row",
        Has(lines, "Wild Leather Leggings: costs 82s sells for 1g 15s 85c leaves 20s 3c to 33s 85c room +16%"))
    T.check("end to end: the item line",
        Has(lines, "  16 x Thick Leather at 3s 50c (Auctionator, today) market | pay at most buying all 4s 9c | if only this one is missing 4s 36c | never above, buying all, 4s 94c | have 0"))

    ctx.crafts, ctx.stock = 3, { [4304] = 10 }
    local with = R.Lines(E.Judge(ctx), Head({ crafts = 3 }))
    T.check("end to end: totals", Has(with, "  for 3 crafts: Thick Leather need 48 have 10 to buy 38"))
    T.check("end to end: spend now", Has(with, "  You spend now: 2g 11s"), table.concat(with, "\n"))
    for _, l in ipairs(with) do if l:find("[\128-\255]") or l:find("nil", 1, true) then T.check("end to end: clean line", false, l) end end
end)

T.finish()
