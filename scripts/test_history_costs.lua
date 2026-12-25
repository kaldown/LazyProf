-- scripts/test_history_costs.lua
--
-- What an item cost the player: units bought at their average price, crafted
-- lots with the cost of the craft they came from, the order in which both leave,
-- and the lowest price that gives a cost back.
--
-- Run from the addon root:  lua5.1 scripts/test_history_costs.lua

package.path = "./?.lua;" .. package.path
local T = require("scripts.lib.check").new()

local addon = { Constants = { AUCTION_CUT = 0.05 } }
assert(loadfile("Modules/History/Costs.lua"))("LazyProf", addon)
local C = addon.HistoryCosts

local HIDE, SALT, LEATHER, LEGGINGS, THREAD = 8172, 8150, 4304, 8212, 14341

-- A use whose cost is known, as C.Use answers it.
local function Paid(copper) return { copper = copper, about = false } end
-- "n x each[ about][ lacks N]; ..." of an item's crafted lots, the oldest first.
local function Lots(s, item)
    local out = {}
    for i, lot in ipairs(s[item] and s[item].lots or {}) do
        out[i] = lot.n .. "x" .. tostring(lot.each) .. (lot.about and " about" or "")
            .. (lot.lacks and " lacks " .. lot.lacks or "")
    end
    return table.concat(out, "; ")
end

-- "craft x units, ..." of what an answer says the units came from; nil when it says nothing.
local function From(answer)
    if not answer.from then return nil end
    local out = {}
    for i, part in ipairs(answer.from) do out[i] = part.craft .. "x" .. part.n end
    return table.concat(out, ", ")
end

---------------------------------------------------------------------------
T.section("what was bought", function()
    local s = {}
    C.Buy(s, HIDE, 10, 10000)
    C.Buy(s, HIDE, 20, 26000)
    local use = C.Use(s, HIDE, 6, { price = 5000 })
    T.check("average of what was paid", use.copper == 7200 and not use.about, use.copper)
    T.eq("nothing lacks", use.lacks, nil)
    T.check("what is left keeps its average", s[HIDE].bought.n == 24 and s[HIDE].bought.copper == 28800)
    use = C.Use(s, HIDE, 30, { price = 1000 })
    T.check("the rest at the price of now", use.copper == 24 * 1200 + 6000 and use.about, use.copper)
    T.eq("an item with nothing left is not kept", s[HIDE], nil)

    use = C.Use(s, SALT, 2, { price = 40, paid = true })
    T.check("a vendor's price is paid", use.copper == 80 and not use.about)
    use = C.Use(s, SALT, 2, { price = 40 })
    T.check("any other price is an estimate", use.copper == 80 and use.about)
    use = C.Use(s, 99, 1, {})
    T.eq("no price: not known", use.lacks, 99)
    T.eq("and no copper", use.copper, nil)
    T.eq("nor without a word on the price", C.Use(s, 99, 1).lacks, 99)
    T.eq("asking keeps nothing", next(s), nil)

    C.Buy(s, HIDE, 2, 2000)
    use = C.Use(s, HIDE, 3, {})
    T.check("partly paid, the rest without a price: not known", use.copper == nil and use.lacks == HIDE)
    T.eq("the paid units are gone all the same", s[HIDE], nil)

    C.Buy(s, HIDE, 0, 500)
    C.Buy(s, HIDE, 3, nil)
    T.eq("no units or no price: not a purchase", next(s), nil)

    -- 100 copper for 3: no copper is lost or made by the fractions.
    C.Buy(s, HIDE, 3, 100)
    local sum = 0
    for _ = 1, 3 do sum = sum + C.Use(s, HIDE, 1, {}).copper end
    T.check("a price that does not divide adds up", math.abs(sum - 100) < 1e-9, sum)
    T.eq("and leaves nothing", next(s), nil)
end)

---------------------------------------------------------------------------
T.section("what was crafted", function()
    local s = {}
    local cost = C.Craft(s, LEGGINGS, 1, { Paid(200000), Paid(80000) })
    T.check("a craft costs its reagents", cost.copper == 280000 and not cost.about and cost.lacks == nil)
    C.Craft(s, LEGGINGS, 1, { Paid(291200) })
    local of = C.Of(s, LEGGINGS)
    T.check("two lots: from the lowest to the highest", of.n == 2 and of.low == 280000 and of.high == 291200)
    local sale = C.Leave(s, LEGGINGS, 1)
    T.check("a sale takes the oldest", sale.copper == 280000 and sale.n == 1 and not sale.about and sale.lacks == nil)
    of = C.Of(s, LEGGINGS)
    T.check("one unit at 291200 is left", of.n == 1 and of.low == 291200 and of.high == 291200)
    C.Buy(s, LEGGINGS, 5, 5)
    of = C.Of(s, LEGGINGS)
    T.check("bought units do not change it", of.n == 1 and of.low == 291200 and of.high == 291200)
    sale = C.Leave(s, LEGGINGS, 3)
    T.check("crafted lots leave before bought units", sale.copper == 291202 and sale.n == 3, sale.copper)
    T.eq("no lot left: nothing to say", C.Of(s, LEGGINGS), nil)
    sale = C.Leave(s, LEGGINGS, 10)
    T.check("a sale of more than is known covers what there is", sale.copper == 3 and sale.n == 3, sale.copper)
    sale = C.Leave(s, LEGGINGS, 1)
    T.check("a sale of nothing known has no cost", sale.copper == nil and sale.n == 0 and sale.lacks == nil)
    T.eq("Of an item never seen", C.Of(s, 1), nil)
    T.eq("and nothing is kept", next(s), nil)
end)

T.section("a material he made", function()
    local s = {}
    C.Craft(s, HIDE, 2, { Paid(1600) })
    T.eq("a hide costs 800", C.Of(s, HIDE).low, 800)
    C.Buy(s, HIDE, 1, 1500)
    C.Buy(s, LEATHER, 16, 5600)
    local uses = { C.Use(s, LEATHER, 16, {}), C.Use(s, HIDE, 2, { price = 9999 }) }
    local cost = C.Craft(s, LEGGINGS, 1, uses)
    T.eq("no hide he made is left", C.Of(s, HIDE), nil)
    T.eq("the bought one is", s[HIDE].bought.n, 1)
    T.check("the leggings hold 800 a hide", cost.copper == 5600 + 1600 and C.Of(s, LEGGINGS).low == 7200)
end)

T.section("lots", function()
    local s = {}
    C.Craft(s, HIDE, 3, { Paid(300) })
    T.eq("three units for 300", Lots(s, HIDE), "3x100")
    C.Craft(s, HIDE, 1, { Paid(100) })
    T.eq("the same cost next to it is one lot", Lots(s, HIDE), "4x100")
    C.Craft(s, HIDE, 1, { { copper = 100, about = true } })
    T.eq("an estimate is a lot of its own", Lots(s, HIDE), "4x100; 1x100 about")
    C.Craft(s, HIDE, 1, { Paid(100) })
    T.eq("only neighbours are one", Lots(s, HIDE), "4x100; 1x100 about; 1x100")
    T.check("one estimate makes it about", C.Of(s, HIDE).about == true)
    local use = C.Use(s, HIDE, 5, {})
    T.check("its use is an estimate too", use.copper == 500 and use.about == true)
    T.check("the rest is exact again", C.Of(s, HIDE).about == false and C.Of(s, HIDE).n == 1)

    C.Craft(s, HIDE, 0, { Paid(5) })
    T.eq("a craft without units adds no lot", Lots(s, HIDE), "1x100")
end)

T.section("a cost not known", function()
    local s = {}
    local cost = C.Craft(s, HIDE, 1, { Paid(50), C.Use(s, THREAD, 1, {}), C.Use(s, 77, 1, {}) })
    T.check("the first reagent without a price is named", cost.copper == nil and cost.lacks == THREAD)
    C.Craft(s, HIDE, 1, { Paid(100) })
    T.eq("the lot says so", Lots(s, HIDE), "1xnil lacks " .. THREAD .. "; 1x100")
    local of = C.Of(s, HIDE)
    T.check("Of gives no figure while one lot is not known", of.n == 2 and of.lacks == THREAD and of.low == nil
        and of.high == nil)
    local use = C.Use(s, HIDE, 2, { price = 10 })
    T.check("its later use is not known either", use.copper == nil and use.lacks == THREAD)
    C.Craft(s, LEGGINGS, 1, { use })
    of = C.Of(s, LEGGINGS)
    T.check("nor what is made of it", of.lacks == THREAD and of.low == nil and of.high == nil)
    local sale = C.Leave(s, LEGGINGS, 1)
    T.check("nor its sale", sale.copper == nil and sale.lacks == THREAD and sale.n == 1)
end)

T.section("a cost not known, without a word on why", function()
    local s = {}
    local cost = C.Craft(s, HIDE, 1, { Paid(50), { about = true } })
    T.check("lacks says true", cost.copper == nil and cost.lacks == true and cost.about == false)
    C.Craft(s, HIDE, 1, { Paid(100) })
    local of = C.Of(s, HIDE)
    T.check("it never reads as known", of.n == 2 and of.lacks == true and of.low == nil and of.high == nil)
    local use = C.Use(s, HIDE, 1, { price = 10 })
    T.check("nor its use", use.copper == nil and use.lacks == true)
    of = C.Of(s, HIDE)
    T.check("once it is gone the rest is known", of.low == 100 and of.high == 100 and of.lacks == nil)

    cost = C.Craft(s, LEGGINGS, 1, {})
    T.check("a craft nothing is told of is not free", cost.copper == nil and cost.lacks == true)
    T.check("nor its lot", C.Of(s, LEGGINGS).lacks == true and C.Of(s, LEGGINGS).low == nil)
    cost = C.Craft(s, LEGGINGS, 1, { {}, { lacks = THREAD } })
    T.eq("a reagent with a name goes before one without", cost.lacks, THREAD)
    T.eq("in what is left too", C.Of(s, LEGGINGS).lacks, THREAD)
end)

T.section("when it was crafted", function()
    local s = {}
    local function Made(copper, at) C.Craft(s, HIDE, 1, { { copper = copper, about = false } }, at) end
    Made(100)
    T.eq("a craft without a time", C.Of(s, HIDE).last, nil)
    Made(100, 5000)
    T.check("one lot, the time of its last craft", #s[HIDE].lots == 1 and C.Of(s, HIDE).last == 5000)
    Made(200, 6000)
    T.eq("the newest of all that are left", C.Of(s, HIDE).last, 6000)
    C.Leave(s, HIDE, 1)
    T.eq("the oldest leave first", C.Of(s, HIDE).last, 6000)
    Made(300)
    T.eq("not known for the newest: none", C.Of(s, HIDE).last, nil)
    for _, bad in ipairs({ "x", -1, 1 / 0 }) do
        s = { [HIDE] = { bought = { n = 0, copper = 0 }, lots = { { n = 1, each = 5, about = false, at = bad } } } }
        T.check("a damaged time: the lot stays, without it", C.Of(s, HIDE).low == 5 and C.Of(s, HIDE).last == nil)
    end
end)

T.section("lots carry their craft", function()
    local s = {}
    C.Craft(s, HIDE, 2, { Paid(200) }, 1000, 7)
    C.Craft(s, HIDE, 2, { Paid(200) }, 2000, 8)
    T.check("two crafts at one cost: two lots", Lots(s, HIDE) == "2x100; 2x100" and s[HIDE].lots[1].craft == 7
        and s[HIDE].lots[2].craft == 8, Lots(s, HIDE))
    local sale = C.Leave(s, HIDE, 3)
    T.eq("a sale names both, the oldest first", From(sale), "7x2, 8x1")
    T.check("and has its cost as before", sale.copper == 300 and sale.n == 3)
    T.eq("a use names what it took", From(C.Use(s, HIDE, 1, {})), "8x1")
    T.eq("nothing is left", next(s), nil)

    C.Craft(s, HIDE, 2, { Paid(200) }, 1000, 7)
    C.Craft(s, HIDE, 2, { Paid(200) }, 2000, 7)
    T.eq("the same craft at the same cost: one lot", Lots(s, HIDE), "4x100")
    C.Craft(s, HIDE, 1, { Paid(150) }, 3000, 7)
    C.Craft(s, HIDE, 1, { Paid(100) }, 4000, 8)
    C.Craft(s, HIDE, 1, { Paid(150) }, 5000, 7)
    T.eq("a craft is named once, however many lots it left", From(C.Leave(s, HIDE, 7)), "7x6, 8x1")

    -- A lot saved before crafts had numbers.
    s = { [HIDE] = { bought = { n = 0, copper = 0 }, lots = { { n = 2, each = 100, about = false, at = 500 } } } }
    C.Craft(s, HIDE, 1, { Paid(100) }, 1000, 9)
    T.eq("an old lot and a new craft at its cost: two lots", Lots(s, HIDE), "2x100; 1x100")
    sale = C.Leave(s, HIDE, 2)
    T.check("the old one has a cost and says no craft", sale.copper == 200 and sale.from == nil)
    T.eq("the new one does", From(C.Leave(s, HIDE, 1)), "9x1")

    C.Craft(s, HIDE, 1, { Paid(100) }, 1000, 9)
    C.Buy(s, HIDE, 3, 600)
    sale = C.Leave(s, HIDE, 3)
    T.check("bought units are of no craft", From(sale) == "9x1" and sale.n == 3 and sale.copper == 500, From(sale))
    T.eq("bought ones alone: nothing said", C.Use(s, HIDE, 1, {}).from, nil)
    C.Craft(s, HIDE, 1, { Paid(100) }, 1000, 9)
    T.eq("nor are units nothing is known of", From(C.Use(s, HIDE, 5, { price = 7 })), "9x1")
    T.eq("a sale of nothing says nothing", C.Leave(s, HIDE, 1).from, nil)

    C.Craft(s, HIDE, 1, {}, 1000, 4)
    sale = C.Leave(s, HIDE, 1)
    T.check("a cost not known: its craft is", sale.lacks == true and From(sale) == "4x1")
    for _, bad in ipairs({ "x", -1, 1 / 0, {} }) do
        s = { [HIDE] = { bought = { n = 0, copper = 0 }, lots = { { n = 1, each = 5, about = false, craft = bad } } } }
        sale = C.Leave(s, HIDE, 1)
        T.check("a damaged number: the lot counts, without it", sale.copper == 5 and sale.from == nil)
    end

    for i = 1, 205 do C.Craft(s, HIDE, 1, { Paid(i) }, i, i) end
    T.check("205 crafts: 200 lots, the oldest gone", #s[HIDE].lots == 200 and s[HIDE].lots[1].craft == 6)
end)

T.section("at most 200 lots", function()
    local s = {}
    for i = 1, 201 do C.Craft(s, HIDE, 1, { Paid(i) }) end
    T.eq("200 stay", #s[HIDE].lots, 200)
    T.check("the oldest is gone", C.Of(s, HIDE).low == 2 and C.Of(s, HIDE).high == 201)
end)

T.section("the lowest price", function()
    T.eq("29g", C.LowestPrice(290000), 305264)
    T.eq("even: not a copper too many", C.LowestPrice(95), 100)
    T.eq("a fraction goes up", C.LowestPrice(100 / 3), 36)
    T.eq("nothing", C.LowestPrice(0), 0)
    local low, high
    for each = 1, 200000, 7 do
        local price = C.LowestPrice(each)
        -- In whole numbers: 95 of 100 parts of the price are left after the cut.
        if price * 95 < each * 100 then low = low or each end
        if (price - 1) * 95 >= each * 100 then high = high or each end
    end
    T.eq("it always gives the cost back", low, nil)
    T.eq("and a copper less never does", high, nil)
end)

T.section("a damaged entry", function()
    local s = { [HIDE] = "broken", [LEATHER] = { bought = 5, lots = "x" } }
    T.eq("is no lot", C.Of(s, HIDE), nil)
    T.eq("nor are its parts", C.Of(s, LEATHER), nil)
    C.Buy(s, HIDE, 1, 10)
    T.eq("and is replaced", C.Use(s, HIDE, 1, {}).copper, 10)
    T.eq("a part too", C.Use(s, LEATHER, 1, { price = 7 }).copper, 7)

    local nan, inf = 0 / 0, math.huge
    for name, bought in pairs({ empty = {}, text = { n = "2", copper = 5 }, noCopper = { n = 2 }, noUnits = { n = 0, copper = 500 },
            negative = { n = 2, copper = -1 }, nan = { n = nan, copper = 1 }, inf = { n = 1, copper = inf } }) do
        s = { [HIDE] = { bought = bought, lots = {} } }
        T.eq("bought, " .. name .. ": nothing was", C.Use(s, HIDE, 1, { price = 7 }).copper, 7)
        s = { [HIDE] = { bought = bought, lots = {} } }
        C.Buy(s, HIDE, 1, 10)
        T.eq("bought, " .. name .. ": a purchase counts alone", C.Use(s, HIDE, 1, {}).copper, 10)
    end
    for name, lot in pairs({ number = 5, noUnits = { each = 5 }, noneLeft = { n = 0, each = 5 }, nanUnits = { n = nan, each = 5 },
            text = { n = 1, each = "x" }, negative = { n = 1, each = -5 }, nanEach = { n = 1, each = nan } }) do
        s = { [HIDE] = { bought = { n = 0, copper = 0 }, lots = { lot, { n = 1, each = 100, about = false } } } }
        local of = C.Of(s, HIDE)
        T.check("a lot, " .. name .. ": dropped, the good one stays", of.n == 1 and of.low == 100 and of.high == 100)
        s = { [HIDE] = { bought = { n = 0, copper = 0 }, lots = { lot } } }
        T.eq("a lot, " .. name .. ": its use counts at the price of now", C.Use(s, HIDE, 1, { price = 7 }).copper, 7)
        s = { [HIDE] = { bought = { n = 0, copper = 0 }, lots = { lot } } }
        T.eq("a lot, " .. name .. ": alone it is no lot", C.Of(s, HIDE), nil)
    end
    s = { [HIDE] = { bought = { n = 0, copper = 0 }, lots = { { n = 1 }, { n = 1, each = 100, about = false } } } }
    local of = C.Of(s, HIDE)
    T.check("a lot without a cost and a reason is not known", of.n == 2 and of.lacks == true and of.low == nil)
    s = { [HIDE] = { bought = { n = 0, copper = 0 }, lots = { { n = 1, each = 5, lacks = THREAD } } } }
    of = C.Of(s, HIDE)
    T.check("nor one with both", of.lacks == THREAD and of.low == nil)
end)

T.finish()
