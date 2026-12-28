-- scripts/test_profit_engine.lua
--
-- The profit engine: what a craft sells for, whether a reagent is made or
-- bought, what a batch of crafts costs, the highest price worth paying per
-- reagent and the group of each recipe. The engine is pure: it is loaded here
-- with an empty addon table and no game stubs at all. The sections on disenchanting at the
-- end judge the shared world (scripts/lib/profitworld.lua) instead.
--
-- Run from the addon root:  lua5.1 scripts/test_profit_engine.lua

package.path = "./?.lua;" .. package.path
local T = require("scripts.lib.check").new()

local LazyProf = {}
loadfile("Modules/Profit/Engine.lua")("LazyProf", LazyProf)
local E = LazyProf.ProfitEngine

-- PriceInfo fixtures (the shape Modules/Profit/Prices.lua returns)
local function fixed(p)
    return { kind = "fixed", price = p, source = "vendor", tooOld = false, disagree = false }
end
local function market(p, age)
    age = age or 0
    return { kind = "market", price = p, source = "auction", ageDays = age, tooOld = age >= 3, disagree = false }
end
local NONE = { kind = "none", source = "none", tooOld = false, disagree = false }

local BOUND = { [1] = true, [4] = true, [7] = true, [8] = true, [9] = true }

-- opts.prices[itemId] = PriceInfo; opts.market[itemId] = PriceInfo;
-- opts.facts[itemId] = { sell, bind } or false (loading); default { sell = 0, bind = 0 }
local function Ctx(opts)
    local prices, markets, facts = opts.prices or {}, opts.market or {}, opts.facts or {}
    return {
        mode = opts.mode or "vendor",
        minLeave = opts.minLeave or 0,
        cutPercent = 5,
        staleDays = 3,
        recipes = opts.recipes or {},
        judge = opts.judge or {},
        price = function(id) return prices[id] or NONE end,
        market = function(id) return markets[id] or NONE end,
        facts = function(id)
            local f = facts[id]
            if f == false then return nil end
            return f or { sell = 0, bind = 0 }
        end,
        bound = function(f) return f ~= nil and BOUND[f.bind] == true end,
        stock = opts.stock or {},
        crafts = opts.crafts,
    }
end

local function Recipe(id, output, qmin, reagents, extra)
    local r = { id = id, name = "R" .. id, learned = true, output = output, qmin = qmin, qmax = qmin,
                reagents = {} }
    for i, pair in ipairs(reagents) do r.reagents[i] = { itemId = pair[1], count = pair[2] } end
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end

local function FracIs(f, n, d) return f ~= nil and f.n == n and f.d == d end
local function Leaf(tree, itemId)
    for _, leaf in ipairs(tree.leaves) do if leaf.itemId == itemId then return leaf end end
end
local function Made(tree, itemId)
    for _, m in ipairs(tree.made) do if m.itemId == itemId then return m end end
end

-- Wild Leather Leggings: 16 Thick Leather (4304), 2 Cured Thick Hide (8172), 2 Wildvine (8153)
local LEGGINGS = Recipe(10572, 8212, 1, { { 4304, 16 }, { 8172, 2 }, { 8153, 2 } })
-- Cured Thick Hide: 1 Thick Hide (8171), 1 Salt (8150)
local HIDE = Recipe(10482, 8172, 1, { { 8171, 1 }, { 8150, 1 } })

local function LeggingsCtx(extra)
    extra = extra or {}
    local prices = { [4304] = market(350), [8172] = market(1250), [8153] = market(50) }
    for k, v in pairs(extra.prices or {}) do prices[k] = v end
    return Ctx({ prices = prices, market = extra.market, mode = extra.mode,
                 facts = extra.facts or { [8212] = { sell = 11585, bind = 0 } },
                 recipes = extra.recipes or { [10572] = LEGGINGS } })
end

T.section("fractions", function()
    local f = E.Frac(2, 4)
    T.check("fractions: reduced and added", FracIs(f, 1, 2) and FracIs(E.Add(E.Frac(1, 4), E.Frac(1, 6)), 5, 12)
        and E.Lcm(4, 6) == 12)
    T.check("fractions: denominator positive", FracIs(E.Frac(3, -6), -1, 2) and FracIs(E.Frac(0, 5), 0, 1))
    T.check("fractions: multiplied", FracIs(E.Mul(E.Frac(2, 3), E.Frac(3, 4)), 1, 2))
end)

T.section("sale", function()
    local s = E.Sale(LEGGINGS, LeggingsCtx())
    T.check("sale: vendor value times the lowest count", s.S == 11585 and s.vendorS == 11585 and s.note == nil)
    local range = Recipe(1, 77, 1, { { 4304, 1 } }, { qmax = 2 })
    local rs = E.Sale(range, Ctx({ facts = { [77] = { sell = 100, bind = 0 } } }))
    T.eq("sale: a range recipe counts its lowest count", rs.S, 100)

    local a = E.Sale(LEGGINGS, LeggingsCtx({ mode = "auction", market = { [8212] = market(15000) } }))
    T.check("sale: auction above vendor", a.S == 14250 and a.vendorS == 11585 and a.note == nil, a.S)
    T.check("sale: the auction price that counts comes with its source", a.info and a.info.price == 15000
        and a.info.source == "auction" and s.info == nil)

    local b = E.Sale(LEGGINGS, LeggingsCtx({ mode = "auction", market = { [8212] = market(12000) } }))
    T.check("sale: auction below vendor counts the vendor", b.S == 11585 and b.note == "below vendor", b.note)
    T.check("sale: no auction source where the vendor's price counts", b.info == nil)

    local c = E.Sale(LEGGINGS, LeggingsCtx({ mode = "auction", market = { [8212] = market(15000) },
        facts = { [8212] = { sell = 11585, bind = 1 } } }))
    T.check("sale: bound output sells to the vendor", c.S == 11585 and c.note == "bound")

    local d = E.Sale(LEGGINGS, LeggingsCtx({ mode = "auction", market = { [8212] = market(15000, 3) } }))
    T.check("sale: a 3-day-old auction price is not used", d.S == 11585 and d.note == "too old", d.note)

    local n = E.Sale(LEGGINGS, LeggingsCtx({ mode = "auction" }))
    T.check("sale: no auction price counts the vendor", n.S == 11585 and n.note == "no auction price")

    local dis = market(15000); dis.disagree = true
    local e = E.Sale(LEGGINGS, LeggingsCtx({ mode = "auction", market = { [8212] = dis } }))
    T.check("sale: a disagreeing auction price is marked", e.disagree == true and e.S == 14250)

    -- ... but only when the auction price is what counts
    local function Disagreeing(price, age, bind)
        local info = market(price, age); info.disagree = true
        return E.Sale(LEGGINGS, LeggingsCtx({ mode = "auction", market = { [8212] = info },
            facts = { [8212] = { sell = 11585, bind = bind or 0 } } }))
    end
    local dOld, dBelow, dBound = Disagreeing(15000, 3), Disagreeing(12000), Disagreeing(15000, 0, 1)
    T.check("sale: a disagreeing price too old to count is not marked", dOld.note == "too old" and dOld.disagree == false)
    T.check("sale: a disagreeing price below the vendor is not marked",
        dBelow.note == "below vendor" and dBelow.disagree == false)
    T.check("sale: a bound output is not marked", dBound.note == "bound" and dBound.disagree == false)
    T.check("sale: no auction price is not marked", n.disagree == false)

    -- 3 to 5 a craft: the lowest count sells, the cut is rounded down per item
    -- (333 less 5% is 316.35: 3 x 316 = 948, not 949)
    local three = Recipe(2, 78, 3, { { 4304, 1 } }, { qmax = 5 })
    local v3 = E.Sale(three, Ctx({ facts = { [78] = { sell = 100, bind = 0 } } }))
    T.check("sale: vendor value of a craft of three", v3.S == 300 and v3.vendorS == 300, v3.S)
    local a3 = E.Sale(three, Ctx({ mode = "auction", market = { [78] = market(333) },
        facts = { [78] = { sell = 100, bind = 0 } } }))
    T.check("sale: auction value of a craft of three, rounded per item",
        a3.S == 948 and a3.vendorS == 300 and a3.note == nil, a3.S)

    -- the price of one item, before the cut, to hold against other addons' prices
    T.eq("sale: the listing", a.listing, 15000)
    T.eq("sale: of one item, a craft of three", a3.listing, 333)
    T.eq("sale: the listing where a vendor pays more", b.listing, 12000)
    T.check("sale: none when bound, too old, not listed or sold to a vendor",
        c.listing == nil and d.listing == nil and n.listing == nil and s.listing == nil)

    -- 100 less 5% is exactly the vendor's 95: the sure sale counts
    local same = E.Sale(three, Ctx({ mode = "auction", market = { [78] = market(100) },
        facts = { [78] = { sell = 95, bind = 0 } } }))
    T.check("sale: auction equal to the vendor counts the vendor", same.S == 285 and same.note == "below vendor", same.note)

    local l = E.Sale(LEGGINGS, LeggingsCtx({ facts = { [8212] = false } }))
    T.check("sale: crafted item loading", l.loading == 8212 and l.S == nil and l.vendorS == nil)
end)

T.section("cost", function()
    local tree = E.Tree(LEGGINGS, LeggingsCtx())
    local c = E.Cost(tree)
    T.check("cost: wild leather leggings", tree.missing == nil and c.batch == 1 and c.F_b == 0 and c.M_b == 8200,
        c and (c.F_b .. " " .. c.M_b))
    T.check("cost: leaves in reagent order", #tree.leaves == 3 and tree.leaves[1].itemId == 4304
        and tree.leaves[2].itemId == 8172 and tree.leaves[3].itemId == 8153
        and FracIs(tree.leaves[1].units, 16, 1) and tree.leaves[1].kind == "market" and tree.leaves[1].price == 350
        and tree.leaves[1].info ~= nil and #tree.made == 0)
end)

T.section("make or buy", function()
    local function HideCtx(thickHide, hidePrice)
        return LeggingsCtx({ prices = { [8171] = market(thickHide), [8150] = fixed(50), [8172] = hidePrice },
                             recipes = { [10572] = LEGGINGS, [10482] = HIDE } })
    end
    local tree = E.Tree(LEGGINGS, HideCtx(900))
    local c = E.Cost(tree)
    local m = Made(tree, 8172)
    T.check("make or buy: the cheaper way", m and m.maker == HIDE and FracIs(m.units, 2, 1) and FracIs(m.crafts, 2, 1)
        and FracIs(m.fixedPart, 50, 1) and FracIs(m.marketPart, 900, 1)
        and Leaf(tree, 8172) == nil and Leaf(tree, 8150).kind == "fixed" and FracIs(Leaf(tree, 8171).units, 2, 1)
        and c.F_b == 100 and c.M_b == 7500, c and (c.F_b .. " " .. c.M_b))
    local order = {}
    for i, leaf in ipairs(tree.leaves) do order[i] = leaf.itemId end
    T.eq("make or buy: leaves of a made reagent take its place", table.concat(order, ","), "4304,8171,8150,8153")

    local bought = E.Tree(LEGGINGS, HideCtx(1300))
    T.check("make or buy: bought when making costs more", #bought.made == 0 and Leaf(bought, 8172) ~= nil
        and E.Cost(bought).M_b == 8200)

    local noPrice = E.Tree(LEGGINGS, HideCtx(1300, NONE))
    T.check("make or buy: made when it has no buy price", Made(noPrice, 8172) ~= nil and noPrice.missing == nil)

    local old = E.Tree(LEGGINGS, HideCtx(1300, market(1000, 3)))
    T.check("make or buy: made when its buy price is too old", Made(old, 8172) ~= nil and old.missing == nil)

    local unlearned = Recipe(10482, 8172, 1, { { 8171, 1 }, { 8150, 1 } }, { learned = false })
    local ul = E.Tree(LEGGINGS, LeggingsCtx({ prices = { [8171] = market(900), [8150] = fixed(50) },
        recipes = { [10572] = LEGGINGS, [10482] = unlearned } }))
    T.check("make or buy: a recipe not learned never makes", #ul.made == 0)

    local cd = Recipe(10482, 8172, 1, { { 8171, 1 }, { 8150, 1 } }, { cooldown = true })
    local cdt = E.Tree(LEGGINGS, LeggingsCtx({ prices = { [8171] = market(900), [8150] = fixed(50) },
        recipes = { [10572] = LEGGINGS, [10482] = cd } }))
    T.check("make or buy: a cooldown recipe never makes", #cdt.made == 0 and Leaf(cdt, 8172) ~= nil)

    local odd = Recipe(10482, 8172, 1, { { 8171, 1 }, { 8150, 1 } }, { odd = "no item" })
    local oddt = E.Tree(LEGGINGS, LeggingsCtx({ prices = { [8171] = market(900), [8150] = fixed(50) },
        recipes = { [10572] = LEGGINGS, [10482] = odd } }))
    T.check("make or buy: an odd recipe never makes", #oddt.made == 0 and oddt.missing == nil)

    local half = Recipe(10482, 8172, 1, { { 8171, 1 }, { 8150, 1 } })
    local unpriced = E.Tree(LEGGINGS, LeggingsCtx({ prices = { [8171] = market(1) },
        recipes = { [10572] = LEGGINGS, [10482] = half } }))
    T.check("make or buy: a maker whose reagents cannot all be costed is not used",
        #unpriced.made == 0 and Leaf(unpriced, 8171) == nil)

    -- several makers: 600 a unit against 900 for two (450 a unit)
    local J = Recipe(1, 100, 1, { { 50, 1 } })
    local m1 = Recipe(2, 50, 1, { { 60, 1 } })
    local m2 = Recipe(3, 50, 2, { { 61, 1 } })
    local sc = E.Tree(J, Ctx({ prices = { [50] = market(1000), [60] = market(600), [61] = market(900) },
        recipes = { [1] = J, [2] = m1, [3] = m2 } }))
    local sm = Made(sc, 50)
    T.check("make or buy: cheapest of several makers per unit", sm and sm.maker == m2 and FracIs(sm.crafts, 1, 2)
        and Leaf(sc, 61) and Leaf(sc, 60) == nil and FracIs(Leaf(sc, 61).units, 1, 2))
end)

T.section("depth and circles", function()
    -- A (judged) <- B <- C <- D <- E <- F; each made 1 for 1, making always cheaper
    local A = Recipe(1, 1, 1, { { 2, 1 } })
    local B = Recipe(2, 2, 1, { { 3, 1 } })
    local C = Recipe(3, 3, 1, { { 4, 1 } })
    local D = Recipe(4, 4, 1, { { 5, 1 } })
    local Er = Recipe(5, 5, 1, { { 6, 1 } })
    local ctx = Ctx({ prices = { [2] = market(1000), [3] = market(500), [4] = market(200), [5] = market(100),
                                 [6] = market(1) },
                      recipes = { [1] = A, [2] = B, [3] = C, [4] = D, [5] = Er } })
    local tree = E.Tree(A, ctx)
    T.check("make or buy: never deeper than 3", Made(tree, 2) and Made(tree, 3) and Made(tree, 4)
        and Made(tree, 5) == nil and Leaf(tree, 5) and Leaf(tree, 6) == nil and #tree.leaves == 1
        and E.Cost(tree).M_b == 100)

    -- X made from Y, Y made from X, one for one, same price: never made in a circle
    local J = Recipe(10, 100, 1, { { 20, 1 } })
    local X = Recipe(11, 20, 1, { { 21, 1 } })
    local Y = Recipe(12, 21, 1, { { 20, 1 } })
    local circle = E.Tree(J, Ctx({ prices = { [20] = market(100), [21] = market(100) },
        recipes = { [10] = J, [11] = X, [12] = Y } }))
    T.check("make or buy: never in a circle", #circle.made == 0 and Leaf(circle, 20) ~= nil)

    local none = E.Tree(J, Ctx({ recipes = { [10] = J, [11] = X, [12] = Y } }))
    T.check("make or buy: a circle with no price ends", none.missing and none.missing.kind == "noPrice"
        and none.missing.itemId == 20)

    -- With a yield of 2 going round the circle looks cheaper each time: 20 made
    -- from 21, 21 made two at a time from 20. The inner 20 is bought at 100, so
    -- a craft costs 50; made again from a bought 21 (60) it would say 30.
    local X2 = Recipe(13, 20, 1, { { 21, 1 } })
    local Y2 = Recipe(14, 21, 2, { { 20, 1 } })
    local loop = E.Tree(J, Ctx({ prices = { [20] = market(100), [21] = market(60) },
        recipes = { [10] = J, [13] = X2, [14] = Y2 } }))
    local lc = E.Cost(loop)
    T.check("make or buy: an item being made is bought further down", lc and lc.M_b / lc.batch == 50
        and Leaf(loop, 20) ~= nil and Leaf(loop, 21) == nil, lc and lc.M_b / lc.batch)

    -- One reagent made in two ways: below 2 <- 3 the depth ends at 4, so its 5 is
    -- bought at 900; the ten 4 needed directly get theirs made from 6 at 100.
    local function TwoWays(reagents, price6)
        local judged = Recipe(20, 1, 1, reagents)
        return E.Tree(judged, Ctx({ prices = { [5] = market(900), [6] = price6 or market(100) },
            recipes = { [20] = judged, [2] = B, [3] = C, [4] = D, [5] = Er } }))
    end
    for name, two in pairs({ ["short way last"] = TwoWays({ { 2, 1 }, { 4, 10 } }),
                             ["short way first"] = TwoWays({ { 4, 10 }, { 2, 1 } }) }) do
        local m4, entries = Made(two, 4), 0
        for _, m in ipairs(two.made) do if m.itemId == 4 then entries = entries + 1 end end
        T.check("made two ways, " .. name .. ": the cost is the average over all units", entries == 1
            and FracIs(m4.units, 11, 1) and FracIs(m4.crafts, 11, 1) and FracIs(m4.marketPart, 1900, 11)
            and FracIs(m4.fixedPart, 0, 1) and E.Cost(two).M_b == 1900,
            m4 and (m4.marketPart.n .. "/" .. m4.marketPart.d))
    end
    -- the same with 6 at a vendor's fixed price: the fixed part is averaged too
    for name, two in pairs({ ["short way last"] = TwoWays({ { 2, 1 }, { 4, 10 } }, fixed(100)),
                             ["short way first"] = TwoWays({ { 4, 10 }, { 2, 1 } }, fixed(100)) }) do
        local m4 = Made(two, 4)
        T.check("made two ways, " .. name .. ": the fixed part is averaged as well",
            FracIs(m4.fixedPart, 1000, 11) and FracIs(m4.marketPart, 900, 11)
            and E.Cost(two).F_b == 1000 and E.Cost(two).M_b == 900,
            m4.fixedPart.n .. "/" .. m4.fixedPart.d)
    end
end)

T.section("yield", function()
    local TR = Recipe(1, 900, 1, { { 901, 1 } })
    local RR = Recipe(2, 901, 4, { { 902, 1 } })
    local ctx = Ctx({ prices = { [902] = market(400) }, facts = { [900] = { sell = 500, bind = 0 } },
        recipes = { [1] = TR, [2] = RR } })
    local tree = E.Tree(TR, ctx)
    local c = E.Cost(tree)
    T.check("yield: batch 4, cost rounded up", FracIs(Leaf(tree, 902).units, 1, 4) and c.batch == 4
        and c.F_b == 0 and c.M_b == 400 and math.ceil((c.F_b + c.M_b) / c.batch) == 100)
    local m = Made(tree, 901)
    T.check("yield: the made reagent's crafts as a fraction", FracIs(m.units, 1, 1) and FracIs(m.crafts, 1, 4)
        and FracIs(m.marketPart, 100, 1))

    -- a bundle that does not divide: 3 made 3 at a time from 1 L at 100 -> 1/3 of 7 units
    local T2 = Recipe(3, 910, 1, { { 911, 7 }, { 912, 1 } })
    local R2 = Recipe(4, 911, 3, { { 913, 1 } })
    local t2 = E.Tree(T2, Ctx({ prices = { [913] = market(100), [912] = fixed(21) },
        recipes = { [3] = T2, [4] = R2 } }))
    local c2 = E.Cost(t2)
    T.check("yield: batch over a yield of 3", c2.batch == 3 and c2.M_b == 700 and c2.F_b == 63)

    -- a maker that gives 2 to 6: only the 2 are sure
    local T3 = Recipe(5, 920, 1, { { 921, 3 } })
    local R3 = Recipe(6, 921, 2, { { 922, 1 } }, { qmax = 6 })
    local row = E.Judge(Ctx({ prices = { [922] = market(100) }, facts = { [920] = { sell = 500, bind = 0 } },
        recipes = { [5] = T3, [6] = R3 }, judge = { 5 }, crafts = 2 })).rows[1]
    T.check("yield: a maker with a range counts its lowest: cost", row.C == 150 and row.leaves == 350, row.C)
    T.check("yield: a maker with a range counts its lowest: units and batch", row.batch == 2
        and FracIs(row.items[1].units, 3, 2), row.items[1].units.n .. "/" .. row.items[1].units.d)
    T.check("yield: a maker with a range counts its lowest: totals", row.totals.items[922].buy == 3
        and row.totals.makes[921].crafts == 3 and row.totals.makes[921].leftover == 0 and row.totals.spendNow == 300,
        row.totals.items[922].buy)
    -- made at 50 each for the sure 2; six would make it 17
    local dear = E.Tree(T3, Ctx({ prices = { [922] = market(100), [921] = market(40) }, recipes = { [5] = T3, [6] = R3 } }))
    T.check("yield: a maker with a range counts its lowest: make or buy", #dear.made == 0 and E.Cost(dear).M_b == 120,
        E.Cost(dear).M_b)
    -- 3 from a maker of 2 to 4 that takes 2: whole units already in one craft, whole crafts only in two
    local R4 = Recipe(7, 921, 2, { { 922, 2 } }, { qmax = 4 })
    local two = E.Cost(E.Tree(T3, Ctx({ prices = { [922] = market(100) }, recipes = { [5] = T3, [7] = R4 } })))
    T.check("yield: a maker with a range counts its lowest: whole crafts", two.batch == 2 and two.M_b == 600, two.batch)
end)

T.section("bound and missing", function()
    local J = Recipe(1, 100, 1, { { 50, 2 } })
    local tree = E.Tree(J, Ctx({ facts = { [50] = { sell = 25, bind = 1 } }, prices = { [50] = market(999) } }))
    local leaf = Leaf(tree, 50)
    T.check("bound: a bound reagent is fixed at its sell value", leaf and leaf.kind == "bound" and leaf.price == 25
        and tree.missing == nil and E.Cost(tree).F_b == 50 and E.Cost(tree).M_b == 0)

    local J2 = Recipe(2, 100, 1, { { 51, 1 }, { 52, 1 }, { 53, 1 } })
    local t2 = E.Tree(J2, Ctx({ prices = { [51] = market(10) } }))
    T.check("missing: no price for X", t2.missing and t2.missing.kind == "noPrice" and t2.missing.itemId == 52)
    T.check("missing: no cost while something is missing", E.Cost(t2) == nil)

    local t3 = E.Tree(J2, Ctx({ prices = { [51] = market(10), [52] = market(10, 4), [53] = NONE } }))
    T.check("missing: an old price", t3.missing and t3.missing.kind == "noPrice" and t3.missing.itemId == 53)
    local t4 = E.Tree(J2, Ctx({ prices = { [51] = market(10), [52] = market(10, 4), [53] = market(5) } }))
    T.check("missing: a price too old names its age", t4.missing and t4.missing.kind == "old"
        and t4.missing.itemId == 52 and t4.missing.days == 4)

    local ageless = market(10); ageless.ageDays, ageless.tooOld = nil, true
    local ta = E.Tree(J2, Ctx({ prices = { [51] = market(10), [52] = ageless, [53] = market(5) } }))
    T.check("missing: a price of no known age marked too old is not used", ta.missing and ta.missing.kind == "old"
        and ta.missing.itemId == 52 and ta.missing.days == nil and E.Cost(ta) == nil)

    local t5 = E.Tree(J2, Ctx({ prices = { [51] = market(10), [53] = market(5) }, facts = { [53] = false } }))
    T.check("missing: a reagent still loading comes before a missing price", t5.missing
        and t5.missing.kind == "loading" and t5.missing.itemId == 53)

    -- a maker held up only by an item still loading: say so, not "no price"
    local J5 = Recipe(6, 100, 1, { { 54, 1 } })
    local M5 = Recipe(7, 54, 1, { { 55, 1 }, { 56, 1 } })
    local M6 = Recipe(8, 56, 1, { { 57, 1 } })
    local function Held(prices, facts)
        return E.Tree(J5, Ctx({ prices = prices, facts = facts, recipes = { [6] = J5, [7] = M5, [8] = M6 } }))
    end
    local function MissingIs(tree, kind, itemId)
        return tree.missing ~= nil and tree.missing.kind == kind and tree.missing.itemId == itemId
    end
    local loading57 = { [57] = false }
    T.check("missing: a maker held up by a loading item names that item",
        MissingIs(Held({ [55] = market(5) }, loading57), "loading", 57))
    T.check("missing: the same when the buy price is too old",
        MissingIs(Held({ [54] = market(9, 4), [55] = market(5) }, loading57), "loading", 57))
    T.check("missing: the same for a bound reagent",
        MissingIs(Held({ [55] = market(5) }, { [57] = false, [54] = { sell = 25, bind = 1 } }), "loading", 57))
    T.check("missing: a maker that also lacks a price stays no price", MissingIs(Held({}, loading57), "noPrice", 54))
    local kept = Held({ [54] = market(9), [55] = market(5) }, loading57)
    T.check("missing: with a buy price it is bought meanwhile", kept.missing == nil and Leaf(kept, 54) ~= nil)

    local oddJ = Recipe(3, 100, 1, { { 51, 1 } }, { odd = "not an item" })
    local t6 = E.Tree(oddJ, Ctx({}))
    local uncounted = Recipe(10, 100, nil, { { 51, 1 } }, { odd = "no count" })
    local ur = E.Judge(Ctx({ prices = { [51] = market(10) }, facts = { [100] = { sell = 500, bind = 0 } },
        recipes = { [10] = uncounted }, judge = { 10 } })).rows[1]
    T.check("missing: a recipe without an item count is never judged", ur.group == "unjudged" and ur.reason.kind == "odd"
        and ur.reason.odd == "no count" and ur.leaves == nil)

    T.check("missing: odd recipe", t6.missing and t6.missing.kind == "odd" and t6.missing.odd == "not an item")

    -- a source price with a fraction of a copper is rounded up before it counts
    local J4 = Recipe(9, 100, 1, { { 58, 3 }, { 59, 3 } })
    local t8 = E.Tree(J4, Ctx({ prices = { [58] = fixed(1.5), [59] = market(2.1) } }))
    T.check("price: a fraction of a copper is rounded up per unit", Leaf(t8, 58).price == 2 and Leaf(t8, 59).price == 3
        and E.Cost(t8).F_b == 6 and E.Cost(t8).M_b == 9, E.Cost(t8).F_b .. " " .. E.Cost(t8).M_b)

    -- the same item reached directly and through a made reagent is one leaf
    local J3 = Recipe(4, 100, 1, { { 60, 1 }, { 61, 1 } })
    local M3 = Recipe(5, 61, 1, { { 60, 2 } })
    local t7 = E.Tree(J3, Ctx({ prices = { [60] = market(10) }, recipes = { [4] = J3, [5] = M3 } }))
    local l60 = Leaf(t7, 60)
    local count = 0
    for _, l in ipairs(t7.leaves) do if l.itemId == 60 then count = count + 1 end end
    T.check("merge: one leaf per item", count == 1 and FracIs(l60.units, 3, 1) and E.Cost(t7).M_b == 30)
end)

---------------------------------------------------------------------------
-- Judging: pay at most, groups, reasons
---------------------------------------------------------------------------
-- Judge one recipe; opts as for Ctx.
local function JudgeOne(R, opts)
    opts.recipes = opts.recipes or { [R.id] = R }
    opts.judge = { R.id }
    local result = E.Judge(Ctx(opts))
    return result.rows[1], result
end
local function Item(row, itemId)
    for _, item in ipairs(row.items) do if item.itemId == itemId then return item end end
end
-- "a / b / c" of one figure over the row's items
local function Figures(row, field)
    local out = {}
    for i, item in ipairs(row.items) do out[i] = tostring(item[field]) end
    return table.concat(out, " / ")
end
local function ReasonIs(row, kind, itemId, days)
    return row.group == "unjudged" and row.reason ~= nil and row.reason.kind == kind
        and row.reason.itemId == itemId and row.reason.days == days
end
local function ReasonText(row)
    local r = row.reason or {}
    return row.group .. " " .. tostring(r.kind) .. " " .. tostring(r.itemId) .. " " .. tostring(r.days)
end
local function Names(rows)
    local out = {}
    for i, row in ipairs(rows) do out[i] = row.recipe.name end
    return table.concat(out, ",")
end

local LEGGINGS_PRICES = { [4304] = market(350), [8172] = market(1250), [8153] = market(50) }
local LEGGINGS_FACTS = { [8212] = { sell = 11585, bind = 0 } }

T.section("pay at most: leggings", function()
    local row, result = JudgeOne(LEGGINGS, { prices = LEGGINGS_PRICES, facts = LEGGINGS_FACTS, minLeave = 2000,
                                             stock = { [4304] = 40 } })
    T.check("leggings: cost 8200, leaves 3385", row.group == "earns" and row.reason == nil and row.S == 11585
        and row.vendorS == 11585 and row.C == 8200 and row.leaves == 3385, row.C)
    T.check("leggings: the batch figures", row.batch == 1 and row.F_b == 0 and row.M_b == 8200
        and row.S_b == 11585 and row.Z_b == 2000 and math.abs(row.room - 9585 / 8200) < 1e-12)
    T.eq("leggings Z=2000: buying all 409 / 1461 / 58", Figures(row, "payAll"), "409 / 1461 / 58")
    T.eq("leggings Z=2000: leaves at the pay-at-most prices 2003", row.leavesAtPay, 2003)
    T.eq("leggings Z=2000: only this one 436 / 1942 / 742", Figures(row, "paySingle"), "436 / 1942 / 742")
    T.eq("leggings Z=2000: never above 494 / 1766 / 70", Figures(row, "never"), "494 / 1766 / 70")
    T.eq("leggings: owned units beside the figures", Figures(row, "have"), "40 / 0 / 0")
    T.check("leggings: an item carries its units, kind, price and source", FracIs(row.items[1].units, 16, 1)
        and row.items[1].kind == "market" and row.items[1].price == 350 and row.items[1].info == LEGGINGS_PRICES[4304])
    T.check("leggings: the row stands in its group", result.groups.earns[1] == row and #result.groups.falls == 0
        and #result.groups.unjudged == 0 and #result.groups.never == 0 and row.above == nil)

    local zero = JudgeOne(LEGGINGS, { prices = LEGGINGS_PRICES, facts = LEGGINGS_FACTS, minLeave = 0 })
    T.eq("leggings Z=0: buying all 494 / 1766 / 70", Figures(zero, "payAll"), "494 / 1766 / 70")
    T.eq("leggings Z=0: never above is the same", Figures(zero, "never"), "494 / 1766 / 70")
end)

T.section("pay at most: made hide", function()
    local function Hide(facts8172)
        return JudgeOne(LEGGINGS, { minLeave = 2000,
            prices = { [4304] = market(350), [8172] = market(1250), [8153] = market(50),
                       [8171] = market(900), [8150] = fixed(50) },
            facts = { [8212] = { sell = 11585, bind = 0 }, [8172] = facts8172 },
            recipes = { [10572] = LEGGINGS, [10482] = HIDE } })
    end
    local row = Hide()
    T.check("made hide Z=2000: cost 7600, leaves 3985", row.C == 7600 and row.leaves == 3985, row.C)
    T.eq("made hide Z=2000: buying all 442 / 1138 / 63", Figures(row, "payAll"), "442 / 1138 / nil / 63")
    T.eq("made hide Z=2000: only this one 474 / 1892 / 1042", Figures(row, "paySingle"), "474 / 1892 / nil / 1042")
    T.check("made hide: the vendor's salt has no figures", Item(row, 8150).kind == "fixed"
        and Item(row, 8150).never == nil and Item(row, 8150).price == 50)
    local made = row.made[1]
    T.check("made hide Z=2000: or buy the hide for at most 1188", #row.made == 1 and made.itemId == 8172
        and made.maker == HIDE and FracIs(made.units, 2, 1) and made.orBuy == 1188, made.orBuy)

    local bound = Hide({ sell = 100, bind = 1 })
    T.check('made bound reagent: no "or buy it" figure', bound.made[1].itemId == 8172 and bound.made[1].orBuy == nil
        and Figures(bound, "payAll") == "442 / 1138 / nil / 63")
end)

T.section("pay at most: random checks", function()
    math.randomseed(20261221)
    local random = math.random
    local wrongAll, wrongSingle, wrongMade, wrongGroup = nil, nil, nil, nil
    local checked, singles, mades, several = 0, 0, 0, 0
    for case = 1, 2000 do
        local prices, reagents = {}, {}
        for i = 1, random(1, 4) do
            prices[100 + i] = market(random(1, 5000))
            reagents[#reagents + 1] = { 100 + i, random(1, 20) }
        end
        for i = 1, random(0, 2) do
            prices[200 + i] = fixed(random(1, 500))
            reagents[#reagents + 1] = { 200 + i, random(1, 10) }
        end
        local recipes, maker = {}, nil
        if random(1, 2) == 1 then
            -- 300 has no buy price: made 1-5 at a time from 301, a vendor's 302
            -- and the 101 the recipe also needs directly
            prices[301], prices[302] = market(random(1, 5000)), fixed(random(1, 300))
            maker = Recipe(2, 300, random(1, 5), { { 301, random(1, 6) }, { 302, random(1, 3) }, { 101, random(1, 3) } })
            recipes[2] = maker
            reagents[#reagents + 1] = { 300, random(1, 20) }
        end
        local J = Recipe(1, 900, 1, reagents)
        recipes[1] = J
        local S, Z = random(1, 200000), random(0, 20000)
        local row = JudgeOne(J, { prices = prices, recipes = recipes, minLeave = Z,
                                  facts = { [900] = { sell = S, bind = 0 } } })
        local budget = (S - Z) * row.batch
        if row.batch > 1 then several = several + 1 end

        local function Units(item) return item.units.n * row.batch / item.units.d end
        -- cost of the batch with price(item) for each market item
        local function Cost(price)
            local sum = 0
            for _, item in ipairs(row.items) do
                sum = sum + Units(item) * (item.kind == "market" and price(item) or item.price)
            end
            return sum
        end
        local today = Cost(function(item) return item.price end)
        if (row.group == "earns") ~= (today <= budget) then wrongGroup = wrongGroup or case end

        if row.M_b > 0 and (row.group == "earns" or row.group == "falls") then
            checked = checked + 1
            local atMost = Cost(function(item) return item.payAll end)
            local drawn = Cost(function(item) return random(0, item.payAll) end)
            if atMost > budget or drawn > budget then wrongAll = wrongAll or case end
            for _, target in ipairs(row.items) do
                if target.kind == "market" and target.paySingle > 0 then
                    singles = singles + 1
                    local cost = Cost(function(item) return item == target and item.paySingle or item.price end)
                    -- one copper more would break it: the figure is the highest
                    if cost > budget or cost + Units(target) <= budget then wrongSingle = wrongSingle or case end
                end
            end
            if maker then
                -- the made reagent bought at "or buy it", the rest at the buying-all figures
                mades = mades + 1
                local made = row.made[1]
                local crafts = made.units.n * row.batch / made.units.d
                local cost = atMost + crafts * made.orBuy
                for _, reagent in ipairs(maker.reagents) do
                    local item = Item(row, reagent.itemId)
                    cost = cost - crafts / maker.qmin * reagent.count * (item.payAll or item.price)
                end
                if cost > budget + 1e-6 then wrongMade = wrongMade or case end
            end
        end
    end
    local seen = checked .. " rows, " .. singles .. " single figures, " .. mades .. " made, " .. several .. " batches"
    T.check("pay at most: random prices at or under the buying-all figures leave at least Z",
        wrongAll == nil and checked > 500, "case " .. tostring(wrongAll) .. "; " .. seen)
    T.check("pay at most: one reagent at its single figure leaves at least Z",
        wrongSingle == nil and singles > 500, "case " .. tostring(wrongSingle) .. "; " .. seen)
    T.check("pay at most: a made reagent bought at its figure leaves at least Z",
        wrongMade == nil and mades > 200 and several > 200, "case " .. tostring(wrongMade) .. "; " .. seen)
    T.check("groups: earns exactly when today's cost leaves Z", wrongGroup == nil, "case " .. tostring(wrongGroup))
end)

T.section("pay at most: two days", function()
    -- Day 1: 10 A at 100 and 10 B at 100; day 2: B costs 300. S 4000, Z 1000.
    local J = Recipe(1, 100, 1, { { 50, 10 }, { 51, 10 } })
    local function Day(a, b)
        return JudgeOne(J, { prices = { [50] = market(a), [51] = market(b) }, minLeave = 1000,
                             facts = { [100] = { sell = 4000, bind = 0 } } })
    end
    local one, two = Day(100, 100), Day(100, 300)
    T.eq("two days: day 1's figures", Figures(one, "payAll"), "150 / 150")
    T.eq("two days: day 2's figures follow day 2's prices", Figures(two, "payAll"), "75 / 225")
    local mixed = 4000 - 10 * Item(one, 50).payAll - 10 * Item(two, 51).payAll
    T.check("pay at most: counter-case, two days of prices mixed", mixed == 250 and mixed < 1000, mixed)
end)

T.section("rounding", function()
    -- 5 for 1s 1c is 20.2 each: 21. 3 x 333 at the market.
    local J = Recipe(1, 100, 1, { { 50, 1 }, { 51, 3 } })
    local row = JudgeOne(J, { prices = { [50] = fixed(101 / 5), [51] = market(333) }, minLeave = 100,
                              facts = { [100] = { sell = 1500, bind = 0 } } })
    local item = Item(row, 51)
    T.check("rounding: costs up, pay at most down, a bundle that does not divide", row.C == 1020 and row.leaves == 480
        and item.payAll == 459 and item.paySingle == 459 and item.never == 493 and row.leavesAtPay == 102,
        row.C .. " " .. item.payAll .. " " .. item.never .. " " .. row.leavesAtPay)

    -- 7 of a reagent made 3 at a time from one 100: 763 for a batch of 3 is 254.33 a craft
    local J3 = Recipe(3, 910, 1, { { 911, 7 }, { 912, 1 } })
    local M3 = Recipe(4, 911, 3, { { 913, 1 } })
    local three = JudgeOne(J3, { prices = { [913] = market(100), [912] = fixed(21) },
        recipes = { [3] = J3, [4] = M3 }, facts = { [910] = { sell = 500, bind = 0 } }, minLeave = 100 })
    T.check("rounding: a batch of three, per craft rounded up", three.batch == 3 and three.S_b == 1500
        and three.Z_b == 300 and three.C == 255 and three.leaves == 245 and three.tags.batch == 3
        and Item(three, 913).payAll == 162 and Item(three, 913).paySingle == 162 and three.leavesAtPay == 101
        and three.made[1].orBuy == 54, three.C .. " " .. Item(three, 913).payAll .. " " .. three.leavesAtPay)

    -- a source price of 2.1 counts as 3 in every figure (2.1 would share out 23)
    local J2 = Recipe(2, 100, 1, { { 50, 1 }, { 51, 1 } })
    local up = JudgeOne(J2, { prices = { [50] = market(2.1), [51] = market(7) },
                              facts = { [100] = { sell = 100, bind = 0 } } })
    T.check("rounding: figures come from the rounded price", up.C == 10 and Figures(up, "payAll") == "30 / 70"
        and Figures(up, "paySingle") == "93 / 97", Figures(up, "payAll"))
end)

T.section("all fixed", function()
    local J = Recipe(1, 100, 1, { { 50, 2 } })
    local M = Recipe(2, 50, 1, { { 51, 1 } })
    local function Fixed(minLeave)
        return JudgeOne(J, { prices = { [51] = fixed(400) }, minLeave = minLeave, recipes = { [1] = J, [2] = M },
                             facts = { [100] = { sell = 1000, bind = 0 } } })
    end
    local row = Fixed(100)
    T.check("all fixed: no pay-at-most figures", row.group == "earns" and row.leaves == 200 and row.M_b == 0
        and row.room == nil and row.leavesAtPay == nil and row.items[1].payAll == nil
        and row.items[1].paySingle == nil and row.items[1].never == nil and row.made[1].orBuy == nil)
    T.eq("all fixed: leaving exactly Z earns", Fixed(200).group, "earns")
    local never = Fixed(201)
    T.check("all fixed: never when it leaves less", never.group == "never" and never.leaves == 200 and never.room == nil)
end)

T.section("groups", function()
    local J = Recipe(1, 100, 1, { { 50, 1 } })
    local SELLS = { [100] = { sell = 1000, bind = 0 } }
    local falls = JudgeOne(J, { prices = { [50] = market(1200) }, facts = SELLS })
    T.check("groups: falls when k is below 1", falls.group == "falls" and falls.leaves == -200 and falls.room < 1
        and falls.items[1].payAll == 1000 and falls.above and #falls.above == 1 and falls.above[1] == 50, falls.group)
    T.eq("groups: leaving exactly Z earns", JudgeOne(J, { prices = { [50] = market(800) }, facts = SELLS,
        minLeave = 200 }).group, "earns")

    local JF = Recipe(2, 100, 1, { { 50, 1 }, { 51, 1 } })
    local function FixedPart(f)
        return JudgeOne(JF, { prices = { [50] = market(10), [51] = fixed(f) }, facts = SELLS, minLeave = 200 })
    end
    local never = FixedPart(900)
    T.check("groups: never when the fixed part alone leaves less than Z", never.group == "never"
        and never.leaves == 90 and never.items[1].payAll == nil and never.items[1].paySingle == nil
        and never.items[1].never == nil and never.leavesAtPay == nil and never.room == nil, never.group)
    T.eq("groups: never when the fixed part leaves exactly Z", FixedPart(800).group, "never")
    T.eq("groups: falls when the fixed part leaves a copper more", FixedPart(799).group, "falls")

    local old = JudgeOne(J, { prices = { [50] = market(10, 3) }, facts = SELLS })
    T.check("groups: a 3-day-old price is not judged", ReasonIs(old, "old", 50, 3) and old.C == nil
        and old.leaves == nil and old.items[1].payAll == nil, ReasonText(old))
    local none = JudgeOne(J, { facts = SELLS })
    T.check("groups: no price for X", ReasonIs(none, "noPrice", 50) and none.C == nil, ReasonText(none))

    local JB = Recipe(3, 100, 1, { { 50, 2 }, { 51, 1 } })
    local function Bound(have, price51)
        return JudgeOne(JB, { prices = { [51] = price51 or market(100) }, stock = { [50] = have },
            facts = { [100] = { sell = 1000, bind = 0 }, [50] = { sell = 25, bind = 1 } } })
    end
    T.check("groups: bound reagent with no stock", ReasonIs(Bound(nil), "bound", 50) and Bound(nil).leaves == nil,
        ReasonText(Bound(nil)))
    T.check("groups: bound reagent with too little stock", ReasonIs(Bound(1), "bound", 50), ReasonText(Bound(1)))
    local held = Bound(2)
    T.check("groups: bound reagent with stock is judged", held.group == "earns" and held.C == 150
        and held.items[1].kind == "bound" and held.items[1].payAll == nil and held.items[1].have == 2, held.group)
    T.check("groups: a bound reagent comes before an old price", ReasonIs(Bound(1, market(100, 5)), "bound", 50)
        and ReasonIs(Bound(2, market(100, 5)), "old", 51, 5))
    -- a quarter of a bound item a craft still needs a whole one
    local JQ = Recipe(4, 100, 1, { { 60, 1 } })
    local MQ = Recipe(5, 60, 4, { { 50, 1 } })
    local quarter = JudgeOne(JQ, { recipes = { [4] = JQ, [5] = MQ },
        facts = { [100] = { sell = 1000, bind = 0 }, [50] = { sell = 25, bind = 1 } } })
    T.check("groups: a part of a bound reagent needs a whole one", ReasonIs(quarter, "bound", 50), ReasonText(quarter))

    local loading = JudgeOne(J, { prices = { [50] = market(10) }, facts = { [100] = false } })
    T.check("groups: crafted item loading", ReasonIs(loading, "loading", 100) and loading.S == nil, ReasonText(loading))
    local reagentLoading = JudgeOne(J, { prices = { [50] = market(10) },
        facts = { [100] = { sell = 0, bind = 0 }, [50] = false } })
    T.check("groups: a reagent loading comes before no vendor value", ReasonIs(reagentLoading, "loading", 50),
        ReasonText(reagentLoading))

    local odd = Recipe(6, nil, nil, { { 50, 1 } }, { odd = "no item" })
    local oddRow = JudgeOne(odd, { prices = { [50] = market(10) } })
    T.check("groups: odd recipe", ReasonIs(oddRow, "odd") and oddRow.reason.odd == "no item" and #oddRow.items == 0,
        ReasonText(oddRow))
    local both = JudgeOne(Recipe(7, 100, 1, { { 50, 1 } }, { odd = "not an item" }), { facts = { [100] = false } })
    T.check("groups: one reason each", ReasonIs(both, "odd") and both.reason.odd == "not an item", ReasonText(both))

    local noVendor = JudgeOne(J, { prices = { [50] = market(10) } })
    T.check("groups: sells to no vendor", ReasonIs(noVendor, "noVendor", 100) and noVendor.leaves == nil,
        ReasonText(noVendor))
    local noVendorNoPrice = JudgeOne(J, {})
    T.check("groups: no vendor value comes before a missing price", ReasonIs(noVendorNoPrice, "noVendor", 100))
end)

T.section("auction mode", function()
    local J = Recipe(1, 100, 1, { { 50, 1 } })
    local function Auction(info, sell, bind)
        return JudgeOne(J, { mode = "auction", prices = { [50] = market(100) }, market = { [100] = info },
                             facts = { [100] = { sell = sell or 0, bind = bind or 0 } } })
    end
    T.check("auction mode: a crafted item with no vendor value and no auction price",
        ReasonIs(Auction(nil), "noPrice", 100), ReasonText(Auction(nil)))
    T.check("auction mode: that reason says it is the crafted item", Auction(nil).reason.crafted == true)
    T.check("auction mode: the same with a 3-day-old price", ReasonIs(Auction(market(900, 3)), "old", 100, 3),
        ReasonText(Auction(market(900, 3))))
    T.check("auction mode: the same when bound", ReasonIs(Auction(market(900), 0, 1), "noVendor", 100),
        ReasonText(Auction(market(900), 0, 1)))
    T.check("auction mode: a price the cut leaves nothing of", ReasonIs(Auction(market(1)), "noVendor", 100))
    local sold = Auction(market(1000), 200)
    T.check("auction mode: judged by the price after the cut", sold.group == "earns" and sold.S == 950
        and sold.vendorS == 200 and sold.leaves == 850 and sold.saleNote == nil)
    T.check("auction mode: the row carries the source of that price", sold.saleInfo and sold.saleInfo.price == 1000)
    local vendor = Auction(market(900, 3), 200)
    T.check("auction mode: an old price leaves the vendor's", vendor.group == "earns" and vendor.S == 200
        and vendor.saleNote == "too old" and vendor.saleInfo == nil)
end)

T.section("sources disagree on a reagent", function()
    local function Disputed(price, dearer)
        local info = market(price); info.disagree, info.dearer = true, dearer
        return info
    end
    local function Row(prices, extra)
        extra = extra or {}
        return JudgeOne(LEGGINGS, { prices = prices, facts = LEGGINGS_FACTS, minLeave = extra.minLeave or 2000,
                                    recipes = extra.recipes })
    end
    local plain = Row(LEGGINGS_PRICES)
    T.check("disagree: nothing on a row whose sources agree", plain.leavesDearer == nil and plain.disputed == nil)

    -- 16 x 700 + 2500 + 100 = 13800 against 11585
    local row = Row({ [4304] = Disputed(350, 700), [8172] = market(1250), [8153] = market(50) })
    T.eq("disagree: what is left at the dearer price", row.leavesDearer, -2215)
    T.eq("disagree: names the reagent", table.concat(row.disputed, ","), "4304")
    T.check("disagree: no other figure and not the group changes", row.group == plain.group and row.C == plain.C
        and row.leaves == plain.leaves and row.leavesAtPay == plain.leavesAtPay and row.room == plain.room
        and Figures(row, "payAll") == Figures(plain, "payAll") and Figures(row, "never") == Figures(plain, "never")
        and Figures(row, "paySingle") == Figures(plain, "paySingle"))

    -- the wildvine's dearer price has a fraction of a copper: 101 each
    local both = Row({ [4304] = Disputed(350, 700), [8172] = Disputed(1250, 1250), [8153] = Disputed(50, 100.5) })
    T.check("disagree: every reagent with a dearer price together", both.leavesDearer == -2317
        and table.concat(both.disputed, ",") == "4304,8153", both.leavesDearer)
    local used = Row({ [4304] = Disputed(350, 350), [8172] = market(1250), [8153] = market(50) })
    T.check("disagree: nothing when the price used is the dearer one", used.leavesDearer == nil and used.disputed == nil)

    -- 3 at a time: 7/3 crafts at 200 = 466.67 a craft, rounded up
    local J = Recipe(3, 910, 1, { { 911, 7 } })
    local M = Recipe(4, 911, 3, { { 913, 1 } })
    local made = JudgeOne(J, { recipes = { [3] = J, [4] = M }, prices = { [913] = Disputed(100, 200) },
                               facts = { [910] = { sell = 1000, bind = 0 } } })
    T.check("disagree: over the whole batch, the cost rounded up", made.batch == 3 and made.leaves == 766
        and made.leavesDearer == 533, made.leavesDearer)
end)

T.section("sort", function()
    -- one reagent each, at 1000; what the crafted item sells for decides
    local function Many(list, mode, minLeave)
        local recipes, prices, facts, markets, judge = {}, { [50] = market(1000), [51] = fixed(1000) }, {}, {}, {}
        for i, entry in ipairs(list) do
            local output = 100 + i
            recipes[i] = Recipe(i, output, 1, { { entry.reagent or 50, 1 } }, { name = entry[1] })
            facts[output] = { sell = mode == "auction" and 1 or entry[2], bind = 0 }
            if mode == "auction" then
                markets[output] = market(entry[2])
                markets[output].disagree = entry.disagree or false
            end
            judge[i] = i
        end
        return E.Judge(Ctx({ mode = mode, recipes = recipes, prices = prices, facts = facts, market = markets,
                             judge = judge, minLeave = minLeave }))
    end
    local r = Many({ { "low", 1500 }, { "high", 3000 }, { "far", 200 }, { "near", 900 }, { "tieB", 2000 },
                     { "tieB", 2000 }, { "zeta", 5000, reagent = 52 }, { "alpha", 5000, reagent = 52 },
                     { "yes", 500, reagent = 51 }, { "ade", 600, reagent = 51 } })
    T.eq("sort: earns by leaves", Names(r.groups.earns), "high,tieB,tieB,low")
    T.check("sort: ties by recipe id", r.groups.earns[2].recipe.id == 5 and r.groups.earns[3].recipe.id == 6)
    T.eq("sort: falls by room", Names(r.groups.falls), "near,far")
    T.eq("sort: not judged by name", Names(r.groups.unjudged), "alpha,zeta")
    T.eq("sort: never by name", Names(r.groups.never), "ade,yes")
    T.eq("rows: all groups in order", Names(r.rows), "high,tieB,tieB,low,near,far,alpha,zeta,ade,yes")

    local a = Many({ { "stray", 9000, disagree = true }, { "sure", 2000 }, { "surer", 3000 },
                     { "strayNear", 900, disagree = true }, { "far", 300 } }, "auction")
    T.eq("sort: auction disagree last among those that earn", Names(a.groups.earns), "surer,sure,stray")
    T.eq("sort: auction disagree last among those that fall", Names(a.groups.falls), "far,strayNear")
    T.check("tags: a disagreeing sale price", a.groups.earns[3].tags.disagree == true
        and a.groups.earns[1].tags.disagree == false)

    -- leaves 600 / 500 / 499 / -100 / 6000 / 2000 / 1000 and one not judged
    local c = Many({ { "a", 1600 }, { "b", 1500 }, { "c", 1499 }, { "d", 900 }, { "e", 7000 }, { "f", 3000 },
                     { "g", 2000 }, { "h", 9000, reagent = 52 }, { "i", 1000, reagent = 51 } }, nil, 10000).counts
    T.check("counts: by what a craft leaves today", c[0] == 7 and c[500] == 5 and c[1000] == 3 and c[2000] == 2
        and c[5000] == 1, c[0] .. " " .. c[500] .. " " .. c[1000] .. " " .. c[2000] .. " " .. c[5000])
end)

T.section("tags", function()
    local J = Recipe(1, 100, 1, { { 60, 1 } }, { qmax = 3, cooldown = true, needs = { "Anvil" } })
    local M = Recipe(2, 60, 4, { { 50, 1 } })
    local row = JudgeOne(J, { recipes = { [1] = J, [2] = M }, prices = { [50] = market(10) },
                              facts = { [100] = { sell = 1000, bind = 0 } } })
    T.check("tags: cooldown, range, batch, needs", row.tags.cooldown == true and row.tags.range[1] == 1
        and row.tags.range[2] == 3 and row.tags.batch == 4 and row.tags.needs[1] == "Anvil")
    local plain = JudgeOne(LEGGINGS, { prices = LEGGINGS_PRICES, facts = LEGGINGS_FACTS }).tags
    T.check("tags: none on a plain recipe", plain.cooldown == false and plain.range == nil and plain.batch == nil
        and plain.needs == nil and plain.disagree == false)
end)

T.section("sell instead", function()
    local J = Recipe(1, 100, 1, { { 50, 1 } })
    local function Row(price)
        return JudgeOne(J, { prices = { [50] = market(price) }, facts = { [100] = { sell = 1000, bind = 0 } } })
    end
    local s = Row(1200).sellInstead
    T.check("sell instead: reagents worth more at auction", s and s.reagents == 1140 and s.craft == 1000)
    T.check("sell instead: not when the cut eats the difference", Row(1050).sellInstead == nil)

    -- per craft, not per batch: 4 made at a time from one at 5000
    local JB, MB = Recipe(2, 100, 1, { { 60, 1 } }), Recipe(3, 60, 4, { { 50, 1 } })
    local b = JudgeOne(JB, { recipes = { [2] = JB, [3] = MB }, prices = { [50] = market(5000) },
                             facts = { [100] = { sell = 1000, bind = 0 } } })
    T.check("sell instead: both amounts are for one craft", b.batch == 4 and b.sellInstead
        and b.sellInstead.reagents == 1187 and b.sellInstead.craft == 1000)
end)

T.section("or buy it: a reagent made at two costs", function()
    -- 2 <- 3 <- 4 <- 5 <- 6, one for one. Three levels down 5 is bought at 900;
    -- the ten 4 needed directly are made from a 6 at 100: 1900 for eleven 4.
    local chain = {}
    for item = 2, 5 do chain[item] = Recipe(item, item, 1, { { item + 1, 1 } }) end
    local function MadeOf(reagents, prices)
        local judged = Recipe(20, 1, 1, reagents)
        local recipes = { [20] = judged }
        for id, R in pairs(chain) do recipes[id] = R end
        return JudgeOne(judged, { recipes = recipes, minLeave = 100,
                                  prices = prices or { [5] = market(900), [6] = market(100) },
                                  facts = { [1] = { sell = 2000, bind = 0 } } })
    end
    for name, reagents in pairs({ ["short way last"] = { { 2, 1 }, { 4, 10 } },
                                  ["short way first"] = { { 4, 10 }, { 2, 1 } } }) do
        local row = MadeOf(reagents)
        local m4 = Made(row, 4)
        T.check("two costs, " .. name .. ': no "or buy it" figure', row.group == "earns" and m4 ~= nil
            and m4.orBuy == nil and Made(row, 2).orBuy == 900, m4 and m4.orBuy)
        -- one 5 is bought at 900, ten are made at 100
        T.check("made and bought, " .. name .. ': no "or buy it" figure', Item(row, 5) and Made(row, 5)
            and Made(row, 5).orBuy == nil, Made(row, 5) and Made(row, 5).orBuy)
        T.check("made and bought, " .. name .. ": the bought unit's own figure holds",
            2000 - (1 * Item(row, 5).payAll + 10 * Item(row, 6).payAll) >= 100 and Item(row, 5).payAll == 900)
    end

    -- both ways at a vendor's prices: only the fixed parts differ
    local fixedOnly = MadeOf({ { 2, 1 }, { 4, 5 }, { 7, 1 } }, { [5] = fixed(900), [6] = fixed(100), [7] = market(10) })
    T.check('two costs that differ in the fixed part: no "or buy it" figure', fixedOnly.group == "earns"
        and Made(fixedOnly, 4).orBuy == nil and Made(fixedOnly, 2).orBuy == 900, Made(fixedOnly, 4).orBuy)

    -- needed directly and for another reagent, made from the same 100 both times
    local same = MadeOf({ { 5, 2 }, { 4, 3 } })
    T.check("one cost in two places: the figure stays", same.C == 500 and FracIs(Made(same, 5).units, 5, 1)
        and Made(same, 5).orBuy == 380 and Made(same, 4).orBuy == 380, Made(same, 5).orBuy)

    -- 30 is made from a 31 made from 32 at 100. Three levels down (36 <- 35 <- 30)
    -- the 31 can no longer be made, so there 30 comes from its other maker at 400.
    local two = Recipe(40, 1, 1, { { 30, 1 }, { 36, 1 } })
    local row = JudgeOne(two, { prices = { [32] = market(100), [33] = market(400) },
        facts = { [1] = { sell = 2000, bind = 0 } },
        recipes = { [40] = two, [41] = Recipe(41, 30, 1, { { 31, 1 } }), [42] = Recipe(42, 30, 1, { { 33, 1 } }),
                    [43] = Recipe(43, 31, 1, { { 32, 1 } }), [44] = Recipe(44, 35, 1, { { 30, 1 } }),
                    [45] = Recipe(45, 36, 1, { { 35, 1 } }) } })
    local entries, figures = 0, 0
    for _, m in ipairs(row.made) do
        if m.itemId == 30 then
            entries = entries + 1
            if m.orBuy then figures = figures + 1 end
        end
    end
    T.check('two makers at two costs: no "or buy it" figure', row.group == "earns" and entries == 2 and figures == 0,
        entries .. " " .. figures)
end)

T.section("rules held by a figure", function()
    -- 7 at 163 and 63 at the vendor: 1204 for a batch of 3 is 401.33 a craft
    local J3 = Recipe(3, 910, 1, { { 911, 7 }, { 912, 1 } })
    local M3 = Recipe(4, 911, 3, { { 913, 1 } })
    local three = JudgeOne(J3, { prices = { [913] = market(100), [912] = fixed(21) },
        recipes = { [3] = J3, [4] = M3 }, facts = { [910] = { sell = 500, bind = 0 } }, minLeave = 98 })
    T.check("rounding: the cost at the pay-at-most prices is rounded up", Item(three, 913).payAll == 163
        and three.leavesAtPay == 98, three.leavesAtPay)

    local J = Recipe(1, 100, 1, { { 50, 1 }, { 51, 1 } })
    local function Instead(price, mode)
        return JudgeOne(J, { mode = mode, prices = { [50] = market(price), [51] = fixed(500) },
            market = { [100] = market(1000) }, facts = { [100] = { sell = 800, bind = 0 } } }).sellInstead
    end
    local s = Instead(1200)
    T.check("sell instead: a vendor's reagent does not count", s and s.reagents == 1140 and Instead(840) == nil,
        s and s.reagents)
    local a = Instead(1200, "auction")
    T.check("sell instead: auction mode compares with the auction value", a and a.craft == 950
        and Instead(900, "auction") == nil, a and a.craft)

    local both = JudgeOne(J, { facts = { [100] = { sell = 800, bind = 0 }, [50] = { sell = 25, bind = 1 } } })
    T.check("groups: a missing price comes before a bound reagent", ReasonIs(both, "noPrice", 51), ReasonText(both))
end)

---------------------------------------------------------------------------
-- Stock and totals
---------------------------------------------------------------------------
-- "need / have / buy" of one item of a Need
local function NeedText(need, itemId)
    local item = need.items[itemId]
    return item and (item.need .. " / " .. item.have .. " / " .. item.buy) or "none"
end
local function MakesText(need, itemId)
    local make = need.makes[itemId]
    return make and (make.crafts .. " left " .. make.leftover) or "none"
end
-- Deep comparison; `skip` names fields left out at any level. The first path that differs, or nil.
-- `open` holds the tables being compared further up: an option leads back to itself through its ways.
local function Differs(a, b, skip, path, open)
    if a == b then return nil end
    if type(a) ~= "table" or type(b) ~= "table" then return path or "?" end
    open = open or {}
    if open[a] == b then return nil end
    open[a] = b
    for _, pair in ipairs({ { a, b }, { b, a } }) do
        for key in pairs(pair[1]) do
            if not skip[key] then
                local found = Differs(pair[1][key], pair[2][key], skip, (path or "row") .. "." .. tostring(key), open)
                if found then return found end
            end
        end
    end
end

T.section("stock: leggings", function()
    local OWNED = { [4304] = 40, [8172] = 5, [8153] = 10 }
    local function Leggings(stock, crafts)
        return JudgeOne(LEGGINGS, { prices = LEGGINGS_PRICES, facts = LEGGINGS_FACTS, minLeave = 2000,
                                    stock = stock, crafts = crafts })
    end
    local row, bare = Leggings(OWNED, 3), Leggings()
    T.eq("stock: enough for 2 crafts", row.stockCrafts, 2)
    T.check("stock: none means 0 crafts", bare.stockCrafts == 0 and bare.totals == nil and bare.boundCrafts == nil)
    T.eq("stock: figures unchanged", Differs(row, bare, { have = true, stockCrafts = true, totals = true }), nil)

    local t = row.totals
    T.check("totals: x3 need / have / to buy", t.crafts == 3 and NeedText(t, 4304) == "48 / 40 / 8"
        and NeedText(t, 8172) == "6 / 5 / 1" and NeedText(t, 8153) == "6 / 6 / 0" and #t.short == 0
        and next(t.makes) == nil, NeedText(t, 4304) .. ", " .. NeedText(t, 8172) .. ", " .. NeedText(t, 8153))
    T.eq("totals: spend now is what is still to buy", t.spendNow, 4050)
    T.eq("totals: nothing to spend when all is owned", Leggings(OWNED, 2).totals.spendNow, 0)
    T.check("stock: the owned units are not used up by judging", OWNED[4304] == 40 and OWNED[8172] == 5
        and OWNED[8153] == 10)
end)

T.section("stock: made reagents", function()
    local function Hides(stock, crafts)
        return JudgeOne(LEGGINGS, { stock = stock, crafts = crafts, facts = LEGGINGS_FACTS,
            prices = { [4304] = market(350), [8153] = market(50), [8171] = market(900), [8150] = fixed(50) },
            recipes = { [10572] = LEGGINGS, [10482] = HIDE } })
    end
    local t = Hides({ [8172] = 1 }, 2).totals
    T.check("totals: owned made reagents first", NeedText(t, 8172) == "4 / 1 / 0" and MakesText(t, 8172) == "3 left 0"
        and NeedText(t, 8171) == "3 / 0 / 3" and NeedText(t, 8150) == "3 / 0 / 3"
        and t.spendNow == 32 * 350 + 4 * 50 + 3 * 950, NeedText(t, 8172) .. ", " .. NeedText(t, 8171))
    T.eq("stock: made reagents and what makes them count together",
        Hides({ [4304] = 99, [8153] = 99, [8172] = 3, [8171] = 2, [8150] = 9 }).stockCrafts, 2)

    -- T sells for 500 and takes one R; R is made four at a time from one L at 400
    local TR, RR = Recipe(1, 900, 1, { { 901, 1 } }), Recipe(2, 901, 4, { { 902, 1 } })
    local function Yield(crafts, stock)
        return JudgeOne(TR, { prices = { [902] = market(400) }, facts = { [900] = { sell = 500, bind = 0 } },
            recipes = { [1] = TR, [2] = RR }, crafts = crafts, stock = stock })
    end
    local one = Yield(1)
    T.check("totals: one craft buys a whole L, 3 R left over", NeedText(one.totals, 902) == "1 / 0 / 1"
        and MakesText(one.totals, 901) == "1 left 3" and one.totals.spendNow == 400, MakesText(one.totals, 901))
    T.check("totals: one craft of a several-at-a-time reagent alone", one.leaves == 400 and one.batch == 4
        and one.S - one.totals.spendNow == 100)
    local five = Yield(5, { [901] = 2 }).totals
    T.check("totals: five crafts, two R owned", NeedText(five, 901) == "5 / 2 / 0" and MakesText(five, 901) == "1 left 1"
        and five.spendNow == 400, MakesText(five, 901))
    local owned = Yield(2, { [901] = 2 })
    T.check("totals: nothing is needed below an owned made reagent", owned.totals ~= nil
        and NeedText(owned.totals, 902) == "none" and MakesText(owned.totals, 901) == "none"
        and owned.totals.spendNow == 0 and owned.stockCrafts == 2)
    T.eq("stock: one L is enough for four crafts", Yield(nil, { [902] = 1 }).stockCrafts, 4)

    -- the same item directly and inside a made reagent: 60 once, and twice for each 61
    local J, M = Recipe(3, 100, 1, { { 60, 1 }, { 61, 1 } }), Recipe(4, 61, 1, { { 60, 2 } })
    local function Twice(stock, crafts)
        return JudgeOne(J, { prices = { [60] = market(10) }, facts = { [100] = { sell = 500, bind = 0 } },
            recipes = { [3] = J, [4] = M }, stock = stock, crafts = crafts })
    end
    local twice = Twice({ [60] = 4 }, 2)
    T.check("totals: an owned unit counts once", NeedText(twice.totals, 60) == "6 / 4 / 2"
        and twice.totals.spendNow == 20 and twice.stockCrafts == 1, NeedText(twice.totals, 60))

    -- one R directly and one inside 903: two R are one craft of the maker, not two
    local D, N = Recipe(5, 900, 1, { { 901, 1 }, { 903, 1 } }), Recipe(6, 903, 1, { { 901, 1 } })
    local shared = JudgeOne(D, { prices = { [902] = market(400) }, facts = { [900] = { sell = 500, bind = 0 } },
        recipes = { [2] = RR, [5] = D, [6] = N }, crafts = 1 }).totals
    T.check("totals: what one craft of a maker leaves serves the next place", MakesText(shared, 901) == "1 left 2"
        and NeedText(shared, 901) == "2 / 0 / 0" and shared.spendNow == 400, MakesText(shared, 901))
end)

T.section("stock: bound reagents", function()
    local J = Recipe(1, 100, 1, { { 50, 2 }, { 51, 1 } })
    local FACTS = { [100] = { sell = 1000, bind = 0 }, [50] = { sell = 25, bind = 1 } }
    local function Bound(have, crafts)
        return JudgeOne(J, { prices = { [51] = market(100) }, facts = FACTS, stock = { [50] = have }, crafts = crafts })
    end
    local t = Bound(2, 2).totals
    T.check("totals: a bound reagent short cannot be bought", #t.short == 1 and t.short[1] == 50
        and NeedText(t, 50) == "4 / 2 / 0" and t.spendNow == 200, NeedText(t, 50) .. ", " .. t.spendNow)
    local five = Bound(5)
    T.check("bound: judged for the crafts the stock covers", five.group == "earns" and five.boundCrafts.crafts == 2
        and #five.boundCrafts.items == 1 and five.boundCrafts.items[1] == 50 and five.stockCrafts == 0)
    local one = Bound(1, 3)
    T.check("bound: with too little for one craft nothing is shown", ReasonIs(one, "bound", 50) and one.totals == nil
        and one.boundCrafts == nil and one.leaves == nil and one.C == nil, ReasonText(one))

    -- 60 is made four at a time from two bound 50
    local Q, MQ = Recipe(2, 100, 1, { { 60, 1 } }), Recipe(3, 60, 4, { { 50, 2 } })
    local function Quarter(stock)
        return JudgeOne(Q, { recipes = { [2] = Q, [3] = MQ }, facts = FACTS, stock = stock })
    end
    T.check("bound: one craft needs a whole craft of the maker", ReasonIs(Quarter({ [50] = 1 }), "bound", 50)
        and Quarter({ [50] = 2 }).boundCrafts.crafts == 4)
    -- the figures hold for four crafts at a time: three 60 are not enough
    local three, seven = Quarter({ [60] = 3 }), Quarter({ [60] = 3, [50] = 2 })
    T.check("bound: owned units of what it goes into count", ReasonIs(three, "bound", 50) and three.leaves == nil
        and three.stockCrafts == 3 and Quarter({ [60] = 4 }).boundCrafts.crafts == 4
        and seven.group == "earns" and seven.boundCrafts.crafts == 4, ReasonText(three))

    -- sells for 350; one R, made four at a time from an L at 400, and one bound 50:
    -- a craft of four costs 101, but one craft alone costs 401
    local RR = Recipe(5, 901, 4, { { 902, 1 } })
    local function Alone(have, extra)
        local A = Recipe(4, 101, 1, { { 901, 1 }, { 50, 1 }, extra })
        return JudgeOne(A, { recipes = { [4] = A, [5] = RR }, prices = { [902] = market(400), [53] = market(1, 5) },
            facts = { [101] = { sell = 350, bind = 0 }, [50] = { sell = 1, bind = 1 } }, stock = { [50] = have } })
    end
    for _, have in ipairs({ 1, 3 }) do
        local row = Alone(have)
        T.check("bound: " .. have .. " of a batch of four is not judged", ReasonIs(row, "bound", 50) and row.C == nil
            and row.leaves == nil and row.batch == nil and row.boundCrafts == nil, ReasonText(row))
    end
    for _, have in ipairs({ 4, 7 }) do
        local row = Alone(have)
        T.check("bound: " .. have .. " cover one batch of four", row.group == "earns" and row.batch == 4
            and row.leaves == 249 and row.boundCrafts.crafts == 4, ReasonText(row))
    end
    T.eq("bound: eight cover two batches", Alone(8).boundCrafts.crafts, 8)
    T.check("bound: less than a batch comes before an old price", ReasonIs(Alone(3, { 53, 1 }), "bound", 50)
        and ReasonIs(Alone(4, { 53, 1 }), "old", 53, 5))

    -- 60 costs 40 to buy; making it from the bound 50 would be cheaper but takes a 50
    -- nobody can buy: without enough of them 60 is bought, the recipe is not hidden
    local function Buyable(have, price60, crafts)
        return JudgeOne(Q, { recipes = { [2] = Q, [3] = MQ }, facts = FACTS, crafts = crafts,
            prices = { [60] = price60 or market(40) }, stock = { [50] = have } })
    end
    for _, have in ipairs({ 0, 1 }) do
        local row = Buyable(have, nil, 3)
        T.check("bound: with " .. have .. " of the maker's bound reagent the reagent is bought", row.group == "earns"
            and row.C == 40 and row.leaves == 960 and #row.made == 0 and #row.items == 1 and row.items[1].itemId == 60
            and row.items[1].payAll == 1000 and row.boundCrafts == nil and row.batch == 1
            and row.totals.spendNow == 120 and #row.totals.short == 0, row.group .. " " .. ReasonText(row))
    end
    local own = Buyable(2)
    T.check("bound: with enough of it the reagent is made", own.group == "earns" and #own.made == 1
        and own.boundCrafts.crafts == 4, own.group)
    T.check("bound: an old price of the reagent that could be bought is the reason",
        ReasonIs(Buyable(0, market(40, 5)), "old", 60, 5), ReasonText(Buyable(0, market(40, 5))))
    T.check("bound: without a price for it the bound reagent stays the reason", ReasonIs(Buyable(0, NONE), "bound", 50),
        ReasonText(Buyable(0, NONE)))

    -- 60 needs bound 50 (not owned) and can be bought; 61 needs bound 52 (owned) and cannot
    local Two = Recipe(12, 100, 1, { { 60, 1 }, { 61, 1 } })
    local two = JudgeOne(Two, { recipes = { [12] = Two, [3] = MQ, [13] = Recipe(13, 61, 1, { { 52, 1 } }) },
        prices = { [60] = market(40) }, stock = { [52] = 3 },
        facts = { [100] = { sell = 1000, bind = 0 }, [50] = { sell = 25, bind = 1 }, [52] = { sell = 5, bind = 1 } } })
    T.check("bound: only the maker short of its bound reagent is left out", two.group == "earns" and two.C == 45
        and #two.made == 1 and two.made[1].itemId == 61 and two.boundCrafts.crafts == 3, ReasonText(two))

    -- short directly and again inside a made reagent
    local P, MP = Recipe(6, 100, 1, { { 50, 1 }, { 61, 1 }, { 52, 1 } }), Recipe(7, 61, 1, { { 50, 1 } })
    local ctx = Ctx({ recipes = { [6] = P, [7] = MP }, facts = { [50] = { sell = 1, bind = 1 }, [52] = { sell = 1, bind = 1 } } })
    local need = E.Need(P, E.Tree(P, ctx), 1, {})
    T.eq("totals: a bound reagent short in two places is listed once", table.concat(need.short, ","), "50,52")

    -- the counting ends at a cap, for a bound reagent at the last whole batch below it
    local plenty = { [50] = 1e9, [60] = 1e9 }
    T.eq("stock: the count ends at the cap", Quarter(plenty).stockCrafts, 100000)
    local MT = Recipe(8, 60, 3, { { 50, 1 } })
    T.eq("bound: the count ends at the last batch below the cap", JudgeOne(Q, { recipes = { [2] = Q, [8] = MT },
        facts = FACTS, stock = plenty }).boundCrafts.crafts, 99999)
end)

T.section("stock: rows without figures", function()
    local J = Recipe(1, 100, 1, { { 50, 1 } })
    local SELLS = { [100] = { sell = 1000, bind = 0 } }
    local none = JudgeOne(J, { facts = SELLS, stock = { [50] = 3 }, crafts = 2 })
    T.check("stock: a row not judged has no totals", ReasonIs(none, "noPrice", 50) and none.stockCrafts == 3
        and none.totals == nil and none.boundCrafts == nil and none.C == nil and none.leaves == nil)
    local odd = JudgeOne(Recipe(2, nil, nil, { { 50, 1 } }, { odd = "no item" }), { stock = { [50] = 3 }, crafts = 2 })
    T.check("stock: an odd recipe holds for no craft", odd.stockCrafts == 0 and odd.totals == nil)
    local never = JudgeOne(J, { prices = { [50] = fixed(2000) }, facts = SELLS, crafts = 2 })
    T.check("totals: a recipe that never leaves enough is judged too", never.group == "never"
        and never.totals.spendNow == 4000 and never.items[1].payAll == nil)
end)

T.section("stock: random checks", function()
    math.randomseed(20261222)
    local random = math.random
    local wrongCount, wrongBound, wrongSpend, wrongBatch
    local counted, bounds, shorts = 0, 0, 0
    for case = 1, 400 do
        -- 1 <- 11, 12, 13 (bound), 21, 22; 21 <- 11, 13, 22; 22 <- 11, 12
        local J = Recipe(1, 1, 1, { { 21, random(1, 5) }, { 11, random(1, 4) }, { 22, random(1, 6) }, { 12, 1 } })
        if random(1, 2) == 1 then table.insert(J.reagents, random(1, 4), { itemId = 13, count = random(1, 3) }) end
        local M1 = Recipe(2, 21, random(1, 5), { { 22, random(1, 3) }, { 11, random(1, 3) } })
        if random(1, 3) == 1 then table.insert(M1.reagents, { itemId = 13, count = 1 }) end
        local M2 = Recipe(3, 22, random(1, 4), { { 12, random(1, 3) }, { 11, random(1, 2) } })
        local stock = {}
        for _, itemId in ipairs({ 11, 12, 13, 21, 22 }) do stock[itemId] = random(0, 60) end
        local ctx = Ctx({ recipes = { [1] = J, [2] = M1, [3] = M2 }, prices = { [11] = market(7), [12] = fixed(3) },
                          facts = { [13] = { sell = 1, bind = 1 } } })
        local tree = E.Tree(J, ctx)
        local function Whole(crafts, boundOnly)
            local need = E.Need(J, tree, crafts, stock)
            for _, item in pairs(need.items) do
                if item.buy > 0 and not boundOnly then return false end
            end
            return #need.short == 0
        end
        -- counted up one craft at a time until it no longer holds
        local n = 0
        while Whole(n + 1) do n = n + 1 end
        if E.StockCrafts(J, tree, stock) ~= n then wrongCount = wrongCount or case end
        for more = n + 1, n + 20 do if Whole(more) then wrongCount = wrongCount or case end end
        if n > 0 then counted = counted + 1 end

        ctx.stock, ctx.judge = stock, { 1 }
        ctx.facts = function(id) return { sell = id == 1 and 100000 or 1, bind = id == 13 and 1 or 0 } end
        local row = E.Judge(ctx).rows[1]
        if row.boundCrafts then
            bounds = bounds + 1
            local n, batch = row.boundCrafts.crafts, row.batch
            if n < batch or n % batch ~= 0 or not Whole(n, true) or Whole(n + batch, true) then
                wrongBound = wrongBound or case
            end
        elseif row.reason then
            shorts = shorts + 1
            if not ReasonIs(row, "bound", 13) or Whole(E.Batch(tree), true) then wrongBound = wrongBound or case end
        end

        -- without stock: never less than the figures say, and exactly that for a whole batch
        local cost, crafts = E.Cost(tree), random(1, 30)
        local function Spend(count)
            local sum = 0
            for itemId, item in pairs(E.Need(J, tree, count, {}).items) do
                local need, price = item.need, itemId == 11 and 7 or itemId == 12 and 3 or itemId == 13 and 1
                if price then sum = sum + need * price end
            end
            return sum
        end
        if Spend(crafts) * cost.batch < (cost.F_b + cost.M_b) * crafts then wrongSpend = wrongSpend or case end
        if Spend(cost.batch) ~= cost.F_b + cost.M_b then wrongBatch = wrongBatch or case end
    end
    T.check("stock: the count is the last one that holds", wrongCount == nil and counted > 100,
        tostring(wrongCount) .. " of " .. counted)
    T.check("bound: the count is the last whole batch with nothing short", wrongBound == nil and bounds > 50
        and shorts > 20, tostring(wrongBound) .. " of " .. bounds .. " and " .. shorts)
    T.check("totals: never less than the cost of the crafts", wrongSpend == nil, "case " .. tostring(wrongSpend))
    T.check("totals: a whole batch costs what the figures say", wrongBatch == nil, "case " .. tostring(wrongBatch))
end)

T.section("batch: a maker at two places", function()
    -- What the units bought for `crafts` of J cost, with nothing owned.
    local function Spend(J, tree, crafts, prices)
        local sum = 0
        for itemId, item in pairs(E.Need(J, tree, crafts, {}).items) do
            if prices[itemId] then sum = sum + item.buy * prices[itemId] end
        end
        return sum
    end

    -- R (sells for 50s) needs 1 A and 1 X; A <- 1 B, B <- 1 X, so that X sits three
    -- levels down, where its P can no longer be made and is bought (10s). X is made
    -- two at a time from 2 P; P is made from 1 Q (1s). Directly needed, X's P is made.
    -- A craft costs 11s: half a craft of X with bought P (10s) and half a craft with
    -- made P (1s). Summed, X comes in one whole craft a craft of R, so the batch used
    -- to be 1 (11s), while one craft of R really buys the two P of a whole craft of X
    -- three levels down (20s), and three crafts 42s against 33s. Each place of X
    -- comes in whole crafts only every second craft of R: the batch is 2.
    local R = Recipe(1, 100, 1, { { 101, 1 }, { 103, 1 } })
    local recipes = { [1] = R, [2] = Recipe(2, 101, 1, { { 102, 1 } }), [3] = Recipe(3, 102, 1, { { 103, 1 } }),
                      [4] = Recipe(4, 103, 2, { { 104, 2 } }), [5] = Recipe(5, 104, 1, { { 105, 1 } }) }
    local PRICES = { [104] = 1000, [105] = 100 }
    local opts = { recipes = recipes, prices = { [104] = market(1000), [105] = market(100) },
                   facts = { [100] = { sell = 5000, bind = 0 } } }
    local row = JudgeOne(R, opts)
    local tree = E.Tree(R, Ctx(opts))
    local x = Made(tree, 103)
    T.check("two places: each place of X is half a craft", x ~= nil and FracIs(x.crafts, 1, 1)
        and x.places ~= nil and #x.places == 2 and FracIs(x.places[1], 1, 2) and FracIs(x.places[2], 1, 2))
    T.check("two places: the batch is 2", row.group == "earns" and row.batch == 2 and row.F_b == 0
        and row.M_b == 2200 and row.C == 1100 and row.leaves == 3900 and row.tags.batch == 2,
        tostring(row.batch) .. " " .. tostring(row.M_b) .. " " .. tostring(row.C))
    T.check("two places: the figures of a batch of two", Item(row, 104).payAll == 4545
        and Item(row, 105).payAll == 454 and row.leavesAtPay == 1)
    T.eq("two places: a whole batch buys what the figures say", Spend(R, tree, 2, PRICES), row.F_b + row.M_b)
    T.eq("two places: two batches buy twice that", Spend(R, tree, 4, PRICES), 2 * (row.F_b + row.M_b))
    T.check("two places: a craft that is not a whole batch still costs more", Spend(R, tree, 1, PRICES) == 2000
        and Spend(R, tree, 3, PRICES) == 4200)

    -- One cost at both places: R needs 1 X and 1 Y, Y is made from 1 X, X two at a
    -- time from 2 P bought at 10s at both depths. The two half crafts share what one
    -- craft of X leaves over, so every number of crafts is already exact (the batch
    -- used to be 1, C 2000). The engine takes the sure batch, 2; no figure of a craft
    -- differs by it: each is worked out here from the sums of one craft.
    local function OneCost(extra, minLeave)
        local J = Recipe(1, 200, 1, { { 201, 1 }, { 202, 1 } })
        for _, pair in ipairs(extra) do J.reagents[#J.reagents + 1] = { itemId = pair[1], count = pair[2] } end
        local list = { [1] = J, [2] = Recipe(2, 202, 1, { { 201, 1 } }), [3] = Recipe(3, 201, 2, { { 203, 2 } }) }
        local o = { recipes = list, minLeave = minLeave, facts = { [200] = { sell = 5000, bind = 0 } },
                    prices = { [203] = market(1000), [204] = fixed(300), [205] = market(70) } }
        return J, JudgeOne(J, o), E.Tree(J, Ctx(o))
    end
    local ONE_COST_PRICES = { [203] = 1000, [204] = 300, [205] = 70 }
    for name, case in pairs({ ["as found"] = { {}, 0 }, ["with more reagents"] = { { { 204, 1 }, { 205, 3 } }, 500 } }) do
        local J, one, oneTree = OneCost(case[1], case[2])
        local Z, S = case[2], one.S
        -- the sums of one craft, from the units of each item a craft takes
        local F1, M1 = 0, 0
        for _, item in ipairs(one.items) do
            local n = item.units.n / item.units.d
            if item.kind == "market" then M1 = M1 + n * item.price else F1 = F1 + n * item.price end
        end
        local budget1, atPay1, same = S - Z - F1, F1, true
        for _, item in ipairs(one.items) do
            if item.kind == "market" then
                local n = item.units.n / item.units.d
                local payAll = math.floor(budget1 * item.price / M1)
                same = same and item.payAll == payAll and item.never == math.floor((S - F1) * item.price / M1)
                    and item.paySingle == math.floor((budget1 - (M1 - n * item.price)) / n)
                atPay1 = atPay1 + n * payAll
            end
        end
        same = same and one.leavesAtPay == S - math.ceil(atPay1) and one.C == math.ceil(F1 + M1)
        T.check("one cost at two places, " .. name .. ": the sure batch of 2", one.group == "earns" and one.batch == 2
            and one.tags.batch == 2, tostring(one.batch))
        T.eq("one cost at two places, " .. name .. ": a whole batch buys what the figures say",
            Spend(J, oneTree, 2, ONE_COST_PRICES), one.F_b + one.M_b)
        T.check("one cost at two places, " .. name .. ": the figures are those of one craft", same,
            Figures(one, "payAll") .. " | " .. Figures(one, "paySingle") .. " | " .. Figures(one, "never")
            .. " | " .. tostring(one.leavesAtPay))
        T.check("one cost at two places, " .. name .. ": one and three crafts are already exact",
            Spend(J, oneTree, 1, ONE_COST_PRICES) == F1 + M1 and Spend(J, oneTree, 3, ONE_COST_PRICES) == 3 * (F1 + M1))
    end
    local _, asFound = OneCost({}, 0)
    T.check("one cost at two places: C as before", asFound.C == 2000 and asFound.leaves == 3000
        and Item(asFound, 203).payAll == 2500, tostring(asFound.C))

    -- Random trees of the same shape: J needs X directly (and maybe through item 106
    -- two levels down) and through A <- B three levels down, where X's part P is bought.
    math.randomseed(20261223)
    local random = math.random
    local wrongOne, wrongMore, wider = nil, nil, 0
    for case = 1, 400 do
        local J = Recipe(1, 1, 1, { { 101, random(1, 3) }, { 103, random(1, 4) } })
        if random(1, 2) == 1 then table.insert(J.reagents, { itemId = 106, count = random(1, 3) }) end
        if random(1, 3) == 1 then table.insert(J.reagents, { itemId = 107, count = random(1, 2) }) end
        local MX = Recipe(4, 103, random(2, 5), { { 104, random(1, 3) } })
        if random(1, 2) == 1 then table.insert(MX.reagents, { itemId = 107, count = random(1, 2) }) end
        local list = { [1] = J, [4] = MX,
            [2] = Recipe(2, 101, random(1, 3), { { 102, random(1, 3) } }),
            [3] = Recipe(3, 102, random(1, 3), { { 103, random(1, 3) } }),
            [5] = Recipe(5, 104, random(1, 3), { { 105, random(1, 2) } }),
            [6] = Recipe(6, 106, random(1, 3), { { 103, random(1, 3) } }) }
        local prices = { [104] = random(500, 1000), [105] = random(1, 50), [107] = random(1, 100) }
        local ctx = Ctx({ recipes = list, prices = { [104] = market(prices[104]), [105] = market(prices[105]),
                                                     [107] = fixed(prices[107]) } })
        local tree = E.Tree(J, ctx)
        local cost = E.Cost(tree)
        -- the batch of the crafts summed over places, as it was worked out before
        local summed = 1
        for _, made in ipairs(tree.made) do summed = E.Lcm(summed, made.crafts.d) end
        for _, leaf in ipairs(tree.leaves) do summed = E.Lcm(summed, leaf.units.d) end
        if cost.batch > summed then wider = wider + 1 end
        if Spend(J, tree, cost.batch, prices) ~= cost.F_b + cost.M_b then wrongOne = wrongOne or case end
        for k = 2, 3 do
            if Spend(J, tree, k * cost.batch, prices) ~= k * (cost.F_b + cost.M_b) then wrongMore = wrongMore or case end
        end
    end
    T.check("two places, random: a whole batch buys what the figures say", wrongOne == nil and wider > 20,
        "case " .. tostring(wrongOne) .. ", wider in " .. wider)
    T.check("two places, random: two and three batches buy two and three times that", wrongMore == nil,
        "case " .. tostring(wrongMore))
end)

---------------------------------------------------------------------------
-- Layout and totals
---------------------------------------------------------------------------
-- The leggings as in the owner's report: 16 Thick Leather at 4s 99c, 2 Wildvine at
-- 33c, 2 Cured Thick Hide made from Thick Hide at 6s 91c and Deeprock Salt at 2s 83c.
local PASTE_PRICES = { [4304] = market(499), [8153] = market(33), [8171] = market(691), [8150] = market(283) }
local function PasteLeggings(stock, crafts, minLeave)
    return JudgeOne(LEGGINGS, { prices = PASTE_PRICES, facts = LEGGINGS_FACTS, minLeave = minLeave or 0,
        recipes = { [10572] = LEGGINGS, [10482] = HIDE }, stock = stock, crafts = crafts })
end

-- A text of a table with sorted keys; a table met again on the way is written once.
local function Serialise(value, seen)
    if type(value) ~= "table" then return tostring(value) end
    seen = seen or {}
    if seen[value] then return "@" .. seen[value] end
    seen.n = (seen.n or 0) + 1
    seen[value] = seen.n
    local keys = {}
    for k in pairs(value) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. Serialise(value[k], seen) end
    return "{" .. table.concat(out, ",") .. "}"
end

T.section("layout and totals", function()
    local row = PasteLeggings(nil, nil, 1000)
    local L = row.layout
    T.check("layout: leggings, one entry a reagent in reagent order", L ~= nil and #L == 3 and L[1].itemId == 4304
        and L[2].itemId == 8172 and L[3].itemId == 8153)
    local tl, hide, vine = L[1], L[2], L[3]
    T.check("layout: leggings, Thick Leather bought at the auction house", FracIs(tl.units, 16, 1)
        and tl.how == "buy" and tl.kind == "market" and tl.price == 499 and tl.info ~= nil and tl.depth == 1
        and tl.parts == nil and tl.maker == nil)
    T.check("layout: leggings, Cured Thick Hide made", hide.how == "make" and hide.maker == HIDE
        and hide.maker.id == 10482 and FracIs(hide.units, 2, 1) and hide.kind == nil and hide.each == 974
        and hide.depth == 1 and hide.have == 0, tostring(hide.each))
    local p1, p2 = hide.parts and hide.parts[1], hide.parts and hide.parts[2]
    T.check("layout: leggings, the hide from 2 Thick Hide and 2 Deeprock Salt", #hide.parts == 2
        and p1.itemId == 8171 and FracIs(p1.units, 2, 1) and p1.how == "buy" and p1.price == 691 and p1.depth == 2
        and p2.itemId == 8150 and FracIs(p2.units, 2, 1) and p2.how == "buy" and p2.price == 283 and p2.depth == 2)
    T.check("layout: leggings, Wildvine bought", FracIs(vine.units, 2, 1) and vine.how == "buy" and vine.price == 33)
    T.check("layout: a bought entry is the row's item", tl.item == Item(row, 4304) and p1.item == Item(row, 8171)
        and p2.item == Item(row, 8150) and vine.item == Item(row, 8153) and hide.item == nil)
    T.check("layout: its pay at most is the row's", tl.item.payAll ~= nil and tl.item.payAll == Item(row, 4304).payAll
        and p2.item.paySingle == Item(row, 8150).paySingle and tl.item.never == Item(row, 4304).never)
    T.check("layout: a made entry is the row's made reagent", hide.made == row.made[1] and hide.made.itemId == 8172
        and hide.made.orBuy ~= nil and hide.made.orBuy == row.made[1].orBuy)
    T.eq("layout: a made entry says what is owned of it", PasteLeggings({ [8172] = 3 }).layout[2].have, 3)

    -- T sells for 500 and takes one R; R is made two at a time from one L at 401
    local TR, RR = Recipe(1, 900, 1, { { 901, 1 } }), Recipe(2, 901, 2, { { 902, 1 } }, { needs = { "Anvil" } })
    local yrow = JudgeOne(TR, { prices = { [902] = market(401) }, facts = { [900] = { sell = 500, bind = 0 } },
        recipes = { [1] = TR, [2] = RR } })
    local y = yrow.layout[1]
    T.check("layout: yield divides the units", y.how == "make" and FracIs(y.units, 1, 1)
        and FracIs(y.parts[1].units, 1, 2) and y.parts[1].itemId == 902 and y.each == 201, tostring(y.each))
    T.check("layout: needs of the maker", y.needs == RR.needs and y.parts[1].needs == nil)

    -- one 60 directly and two inside 61: one item of the row at both places
    local J, M = Recipe(3, 100, 1, { { 60, 1 }, { 61, 1 } }), Recipe(4, 61, 1, { { 60, 2 } })
    local twice = JudgeOne(J, { prices = { [60] = market(10) }, facts = { [100] = { sell = 500, bind = 0 } },
        recipes = { [3] = J, [4] = M } })
    local direct, inner = twice.layout[1], twice.layout[2].parts[1]
    T.check("layout: an item at two places, its own units and one item", FracIs(direct.units, 1, 1)
        and FracIs(inner.units, 2, 1) and direct.item == inner.item and direct.item == Item(twice, 60)
        and FracIs(direct.item.units, 3, 1))

    local B = Recipe(5, 100, 1, { { 50, 2 }, { 51, 1 } })
    local brow = JudgeOne(B, { prices = { [51] = market(100) }, stock = { [50] = 10 },
        facts = { [100] = { sell = 1000, bind = 0 }, [50] = { sell = 25, bind = 1 } } })
    local b = brow.layout[1]
    T.check("layout: bound reagent", b.how == "bound" and b.kind == "bound" and b.price == 25
        and FracIs(b.units, 2, 1) and b.item == Item(brow, 50) and b.item.have == 10 and brow.layout[2].how == "buy")

    local none = JudgeOne(B, { facts = { [100] = { sell = 1000, bind = 0 } } })
    T.check("layout: an unjudged row says what is missing", none.group == "unjudged" and none.layout ~= nil
        and none.layout[2].how == "missing" and none.layout[2].item == nil and none.tree == nil)
    local odd = JudgeOne(Recipe(6, 100, 1, { { 51, 1 } }, { odd = "no item" }), {})
    T.check("layout: odd rows have none", odd.group == "unjudged" and odd.layout == nil and odd.tree == nil)

    -- the function changes nothing it is given
    local cases = { row, yrow, twice, brow, none, (JudgeOne(LEGGINGS, { prices = LEGGINGS_PRICES,
        facts = LEGGINGS_FACTS })) }
    local same = true
    for _, r in ipairs(cases) do
        local tree = r.tree or E.Tree(r.recipe, Ctx({ prices = PASTE_PRICES, facts = LEGGINGS_FACTS }))
        local others = {}
        for k, v in pairs(r) do if k ~= "layout" then others[k] = v end end
        local before = Serialise({ tree, others })
        local again = E.Layout(r.recipe, tree, r.items, r.made, { [8172] = 1 })
        same = same and again ~= nil and Serialise({ tree, others }) == before
    end
    T.check("layout: every other row field is what it was", same)

    -- totals for any number of crafts
    local STOCK = { [4304] = 100, [8150] = 18 }
    local judged = PasteLeggings(STOCK, 10)
    local t = E.RowTotals(judged, 10, STOCK)
    T.eq("totals for any number: the same as a judgement of ten crafts", Differs(t, judged.totals, {}), nil)
    T.check("totals for any number: the owner's ten crafts", NeedText(t, 4304) == "160 / 100 / 60"
        and NeedText(t, 8153) == "20 / 0 / 20" and NeedText(t, 8171) == "20 / 0 / 20"
        and NeedText(t, 8150) == "20 / 18 / 2" and MakesText(t, 8172) == "20 left 0" and t.spendNow == 44986,
        NeedText(t, 4304) .. ", " .. NeedText(t, 8150) .. ", " .. tostring(t.spendNow))
    T.check("totals for any number: another number", E.RowTotals(judged, 3, STOCK).crafts == 3
        and E.RowTotals(judged, 3, STOCK).spendNow == 0 + 0 + 6 * 33 + 6 * 691 + 0)
    T.check("totals for any number: none without a cost", E.RowTotals(none, 10, {}) == nil
        and E.RowTotals(odd, 10, {}) == nil)

    -- what n crafts leave
    T.check("crafts leave: the leggings", row.S == 11585 and row.C == 9998 and row.batch == 1, tostring(row.C))
    T.eq("crafts leave: ten leggings", E.CraftsLeave(row, 10), 15870)
    T.eq("crafts leave: one craft gives none", E.CraftsLeave(row, 1), nil)
    T.eq("crafts leave: none without a cost", E.CraftsLeave(none, 10), nil)
    -- T sells for 500, one R made two at a time from one L at 401: a batch of two
    T.check("crafts leave: a batch of two", yrow.batch == 2 and E.CraftsLeave(yrow, 3) == nil
        and E.CraftsLeave(yrow, 4) == 4 * 500 - math.ceil(4 * (yrow.F_b + yrow.M_b) / 2)
        and E.CraftsLeave(yrow, 4) == 1198, tostring(E.CraftsLeave(yrow, 4)))
end)

---------------------------------------------------------------------------
-- Both ways of getting a reagent
---------------------------------------------------------------------------
T.section("both ways kept", function()
    local MAKERS = { [10572] = LEGGINGS, [10482] = HIDE }
    local function Leggings(hidePrice, extra)
        local opts = { facts = LEGGINGS_FACTS, recipes = MAKERS,
            prices = { [4304] = market(350), [8153] = market(50), [8172] = hidePrice,
                       [8171] = market(900), [8150] = fixed(50) } }
        for k, v in pairs(extra or {}) do opts[k] = v end
        return JudgeOne(LEGGINGS, opts)
    end

    local made = Leggings(market(1250))
    local hide = made.choices[2]
    T.check("ways: made for less, the auction house price kept", hide.how == "make" and hide.ways.buy.how == "buy"
        and hide.ways.buy.price == 1250 and hide.ways.make == hide and hide.ways.buy.ways == hide.ways)
    local bought = Leggings(market(100))
    hide = bought.choices[2]
    T.check("ways: bought for less, the maker kept", hide.how == "buy" and hide.ways.make.how == "make"
        and hide.ways.make.maker.id == 10482 and hide.ways.buy == hide and hide.ways.make.ways == hide.ways)
    T.check("ways: the way not taken has its own cost", FracIs(hide.ways.make.fixed, 50, 1)
        and FracIs(hide.ways.make.market, 900, 1))
    T.check("ways: a reagent nobody makes is only bought", made.choices[1].ways.buy == made.choices[1]
        and made.choices[1].ways.make == nil)
    local onlyMade = Leggings(NONE).choices[2]
    T.check("ways: a reagent without a price is only made", onlyMade.ways.make == onlyMade and onlyMade.ways.buy == nil)
    local tooOld = Leggings(market(1250, 3)).choices[2]
    T.check("ways: a price too old is no way to buy", tooOld.how == "make" and tooOld.ways.buy == nil)

    -- At every depth, under the way taken and under the one not taken: 51 is made from
    -- 52 (10 against 100) or bought, 50 made from 51 (10) or bought for `price`.
    local J = Recipe(1, 100, 1, { { 50, 1 } })
    local DEEP = { [1] = J, [2] = Recipe(2, 50, 1, { { 51, 1 } }), [3] = Recipe(3, 51, 1, { { 52, 1 } }),
                   [4] = Recipe(4, 51, 1, { { 53, 1 } }) }
    for _, case in ipairs({ { 500, "make" }, { 5, "buy" } }) do
        local top = JudgeOne(J, { recipes = DEEP, facts = { [100] = { sell = 1000, bind = 0 } }, prices = {
            [50] = market(case[1]), [51] = market(100), [52] = market(10), [53] = market(20) } }).choices[1]
        local inner = top.ways.make.parts[1].option
        T.check("ways: two levels down, the reagent " .. case[2], top.how == case[2] and inner.how == "make"
            and inner.ways.make == inner and inner.ways.buy.price == 100
            and inner.parts[1].option.ways.buy.price == 10)
        T.check("ways: the best of two makers, the reagent " .. case[2], inner.ways.make.maker.id == 3)
    end

    -- the choices of rows without a cost
    local missing = Leggings(market(1250), { prices = { [4304] = market(350), [8171] = market(900), [8150] = fixed(50) } })
    T.check("choices: on a row with a missing price", missing.group == "unjudged" and missing.tree == nil
        and #missing.choices == 3 and missing.choices[3].how == "missing" and missing.choices[3].ways == nil
        and missing.choices[2].ways.make ~= nil)
    T.check("choices: those of the tree the row was judged on", made.choices == made.tree.choices)
    -- 50 is made with a bound 60 the player has none of, so the row is judged with 50 bought
    local K = Recipe(1, 100, 1, { { 50, 1 } })
    local barred = JudgeOne(K, { recipes = { [1] = K, [2] = Recipe(2, 50, 1, { { 60, 1 } }) },
        prices = { [50] = market(300) }, facts = { [100] = { sell = 1000, bind = 0 }, [60] = { sell = 5, bind = 1 } } })
    T.check("choices: of the second tree when a bound reagent is short", barred.group == "earns"
        and barred.choices == barred.tree.choices and barred.choices[1].how == "buy"
        and barred.choices[1].ways.make == nil)
    local odd = JudgeOne(Recipe(6, 8212, 1, { { 4304, 1 } }, { odd = "no item" }),
        { facts = LEGGINGS_FACTS, market = { [8212] = market(20000) } })
    T.check("choices: an odd row has none, nor an auction sale", odd.choices == nil and odd.auction == nil)

    -- the sale at the auction house, whatever the mode
    local listed = { market = { [8212] = market(20000) } }
    local row = Leggings(market(1250), listed)
    T.check("auction sale: beside the vendor's", row.S == 11585 and row.saleInfo == nil and row.auction.S == 19000
        and row.auction.vendorS == 11585 and row.auction.note == nil and row.auction.info.price == 20000
        and row.auction.disagree == false, row.auction and row.auction.S)
    T.check("auction sale: no price, the vendor's counts", made.auction.S == 11585
        and made.auction.note == "no auction price" and made.saleNote == nil and made.auction.info == nil)
    listed.mode = "auction"
    local sold = Leggings(market(1250), listed)
    T.check("auction sale: the row's own when selling there", sold.S == 19000 and sold.auction.S == 19000
        and sold.auction.info == sold.saleInfo)
    local dis = market(20000); dis.disagree = true
    local disputed = Leggings(market(1250), { market = { [8212] = dis } })
    T.check("auction sale: a disputed price marks it, not the row", disputed.auction.disagree == true
        and disputed.tags.disagree == false)
    local loading = Leggings(market(1250), { facts = { [8212] = false } })
    T.check("auction sale: none while the item loads", loading.group == "unjudged" and loading.auction == nil
        and loading.choices ~= nil)
end)

-- A row as text, a line a field, without the ways, the choices and the auction sale:
-- a recipe as its id, a price as its kind and copper, a fraction as n/d.
local function RowText(row)
    local LEFT_OUT = { ways = true, choices = true, auction = true }
    local function Text(value)
        if type(value) ~= "table" then return tostring(value) end
        if value.reagents then return "R" .. value.id end
        if value.source then return value.kind .. ":" .. tostring(value.price) end
        if value.n and value.d then return value.n .. "/" .. value.d end
        local keys, out = {}, {}
        for k in pairs(value) do if not LEFT_OUT[k] then keys[#keys + 1] = k end end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        for _, k in ipairs(keys) do
            out[#out + 1] = (type(k) == "number" and k <= #value and "" or k .. "=") .. Text(value[k])
        end
        return "{" .. table.concat(out, " ") .. "}"
    end
    local fields = {}
    for k, v in pairs(row) do
        if not LEFT_OUT[k] then fields[#fields + 1] = k .. "=" .. Text(v) end
    end
    table.sort(fields)
    return table.concat(fields, "\n")
end

-- Whole rows, written down before the engine kept both ways: nothing else in them moved.
T.section("both ways kept: every other field as it was", function()
    local YARN = Recipe(1, 100, 1, { { 50, 1 } })
    local BONE = Recipe(2, 100, 1, { { 60, 2 }, { 50, 1 } })
    local SPIN = Recipe(3, 50, 2, { { 51, 1 } })
    local SELLS = { [100] = { sell = 500, bind = 0 }, [60] = { sell = 25, bind = 1 } }
    local WANT = {
["made, stock and ten crafts"] = [[
C=9998
F_b=0
M_b=9998
S=11585
S_b=11585
Z_b=1000
batch=1
group=earns
items={{have=100 info=market:499 itemId=4304 kind=market never=578 payAll=528 paySingle=535 price=499 units=16/1} {have=0 info=market:691 itemId=8171 kind=market never=800 payAll=731 paySingle=984 price=691 units=2/1} {have=18 info=market:283 itemId=8150 kind=market never=327 payAll=299 paySingle=576 price=283 units=2/1} {have=0 info=market:33 itemId=8153 kind=market never=38 payAll=34 paySingle=326 price=33 units=2/1}}
layout={{depth=1 how=buy info=market:499 item={have=100 info=market:499 itemId=4304 kind=market never=578 payAll=528 paySingle=535 price=499 units=16/1} itemId=4304 kind=market price=499 units=16/1} {depth=1 each=974 have=0 how=make itemId=8172 made={itemId=8172 maker=R10482 orBuy=1031 units=2/1} maker=R10482 parts={{depth=2 how=buy info=market:691 item={have=0 info=market:691 itemId=8171 kind=market never=800 payAll=731 paySingle=984 price=691 units=2/1} itemId=8171 kind=market price=691 units=2/1} {depth=2 how=buy info=market:283 item={have=18 info=market:283 itemId=8150 kind=market never=327 payAll=299 paySingle=576 price=283 units=2/1} itemId=8150 kind=market price=283 units=2/1}} units=2/1} {depth=1 how=buy info=market:33 item={have=0 info=market:33 itemId=8153 kind=market never=38 payAll=34 paySingle=326 price=33 units=2/1} itemId=8153 kind=market price=33 units=2/1}}
leaves=1587
leavesAtPay=1009
made={{itemId=8172 maker=R10482 orBuy=1031 units=2/1}}
recipe=R10572
room=1.0587117423485
stockCrafts=0
tags={cooldown=false disagree=false}
totals={crafts=10 items={4304={buy=60 have=100 need=160} 8150={buy=2 have=18 need=20} 8153={buy=20 have=0 need=20} 8171={buy=20 have=0 need=20} 8172={buy=0 have=0 need=20}} makes={8172={crafts=20 leftover=0}} short={} spendNow=44986}
tree={leaves={{info=market:499 itemId=4304 kind=market price=499 units=16/1} {info=market:691 itemId=8171 kind=market price=691 units=2/1} {info=market:283 itemId=8150 kind=market price=283 units=2/1} {info=market:33 itemId=8153 kind=market price=33 units=2/1}} made={{crafts=2/1 fixedPart=0/1 itemId=8172 maker=R10482 marketPart=974/1 places={2/1} units=2/1}} mixed={}}
vendorS=11585]],
["falls, all bought"] = [[
C=8200
F_b=0
M_b=8200
S=11585
S_b=11585
Z_b=5000
above={4304 8172 8153}
batch=1
group=falls
items={{have=0 info=market:350 itemId=4304 kind=market never=494 payAll=281 paySingle=249 price=350 units=16/1} {have=0 info=market:1250 itemId=8172 kind=market never=1766 payAll=1003 paySingle=442 price=1250 units=2/1} {have=0 info=market:50 itemId=8153 kind=market never=70 payAll=40 paySingle=-758 price=50 units=2/1}}
layout={{depth=1 how=buy info=market:350 item={have=0 info=market:350 itemId=4304 kind=market never=494 payAll=281 paySingle=249 price=350 units=16/1} itemId=4304 kind=market price=350 units=16/1} {depth=1 how=buy info=market:1250 item={have=0 info=market:1250 itemId=8172 kind=market never=1766 payAll=1003 paySingle=442 price=1250 units=2/1} itemId=8172 kind=market price=1250 units=2/1} {depth=1 how=buy info=market:50 item={have=0 info=market:50 itemId=8153 kind=market never=70 payAll=40 paySingle=-758 price=50 units=2/1} itemId=8153 kind=market price=50 units=2/1}}
leaves=3385
leavesAtPay=5003
made={}
recipe=R10572
room=0.8030487804878
stockCrafts=0
tags={cooldown=false disagree=false}
tree={leaves={{info=market:350 itemId=4304 kind=market price=350 units=16/1} {info=market:1250 itemId=8172 kind=market price=1250 units=2/1} {info=market:50 itemId=8153 kind=market price=50 units=2/1}} made={} mixed={}}
vendorS=11585]],
["a batch of two, sold at auction"] = [[
C=201
F_b=0
M_b=401
S=760
S_b=1520
Z_b=0
batch=2
group=earns
items={{have=0 info=market:401 itemId=51 kind=market never=1520 payAll=1520 paySingle=1520 price=401 units=1/2}}
layout={{depth=1 each=201 have=0 how=make itemId=50 made={itemId=50 maker=R3 orBuy=760 units=1/1} maker=R3 parts={{depth=2 how=buy info=market:401 item={have=0 info=market:401 itemId=51 kind=market never=1520 payAll=1520 paySingle=1520 price=401 units=1/2} itemId=51 kind=market price=401 units=1/2}} units=1/1}}
leaves=559
leavesAtPay=0
made={{itemId=50 maker=R3 orBuy=760 units=1/1}}
recipe=R1
room=3.7905236907731
saleInfo=market:800
stockCrafts=0
tags={batch=2 cooldown=false disagree=false}
tree={leaves={{info=market:401 itemId=51 kind=market price=401 units=1/2}} made={{crafts=1/2 fixedPart=0/1 itemId=50 maker=R3 marketPart=401/2 places={1/2} units=1/1}} mixed={}}
vendorS=500]],
["a bound reagent owned"] = [[
C=80
F_b=80
M_b=0
S=500
S_b=500
Z_b=0
batch=1
boundCrafts={crafts=2 items={60}}
group=earns
items={{have=5 info=none:nil itemId=60 kind=bound price=25 units=2/1} {have=0 info=fixed:30 itemId=50 kind=fixed price=30 units=1/1}}
layout={{depth=1 how=bound info=none:nil item={have=5 info=none:nil itemId=60 kind=bound price=25 units=2/1} itemId=60 kind=bound price=25 units=2/1} {depth=1 how=buy info=fixed:30 item={have=0 info=fixed:30 itemId=50 kind=fixed price=30 units=1/1} itemId=50 kind=fixed price=30 units=1/1}}
leaves=420
made={}
recipe=R2
stockCrafts=0
tags={cooldown=false disagree=false}
tree={leaves={{info=none:nil itemId=60 kind=bound price=25 units=2/1} {info=fixed:30 itemId=50 kind=fixed price=30 units=1/1}} made={} mixed={}}
vendorS=500]],
["a price missing"] = [[
S=500
group=unjudged
items={{have=5 info=none:nil itemId=60 kind=bound price=25 units=2/1}}
layout={{depth=1 how=bound info=none:nil item={have=5 info=none:nil itemId=60 kind=bound price=25 units=2/1} itemId=60 kind=bound price=25 units=2/1} {depth=1 how=missing info=none:nil itemId=50 units=1/1}}
made={}
reason={itemId=50 kind=noPrice}
recipe=R2
stockCrafts=0
tags={cooldown=false disagree=false}
vendorS=500]],
["never"] = [[
C=900
F_b=900
M_b=0
S=500
S_b=500
Z_b=0
batch=1
group=never
items={{have=0 info=fixed:900 itemId=50 kind=fixed price=900 units=1/1}}
layout={{depth=1 how=buy info=fixed:900 item={have=0 info=fixed:900 itemId=50 kind=fixed price=900 units=1/1} itemId=50 kind=fixed price=900 units=1/1}}
leaves=-400
made={}
recipe=R1
stockCrafts=0
tags={cooldown=false disagree=false}
tree={leaves={{info=fixed:900 itemId=50 kind=fixed price=900 units=1/1}} made={} mixed={}}
vendorS=500]],
["odd"] = [[
group=unjudged
items={}
made={}
reason={kind=odd odd=no item}
recipe=R6
stockCrafts=0
tags={cooldown=false disagree=false}]],
    }
    local rows = {
        ["made, stock and ten crafts"] = PasteLeggings({ [4304] = 100, [8150] = 18 }, 10, 1000),
        ["falls, all bought"] = JudgeOne(LEGGINGS, { prices = LEGGINGS_PRICES, facts = LEGGINGS_FACTS, minLeave = 5000 }),
        ["a batch of two, sold at auction"] = JudgeOne(YARN, { mode = "auction", facts = SELLS,
            recipes = { [1] = YARN, [3] = SPIN }, prices = { [50] = market(300), [51] = market(401) },
            market = { [100] = market(800) } }),
        ["a bound reagent owned"] = JudgeOne(BONE, { facts = SELLS, prices = { [50] = fixed(30) }, stock = { [60] = 5 } }),
        ["a price missing"] = JudgeOne(BONE, { facts = SELLS, stock = { [60] = 5 } }),
        ["never"] = JudgeOne(YARN, { facts = SELLS, prices = { [50] = fixed(900) } }),
        ["odd"] = JudgeOne(Recipe(6, 100, 1, { { 51, 1 } }, { odd = "no item" }), { facts = SELLS }),
    }
    for name, want in pairs(WANT) do T.eq("as it was: " .. name, RowText(rows[name]), want) end
end)

---------------------------------------------------------------------------
-- The third sale: what the crafted item disenchants into
---------------------------------------------------------------------------
local World = require("scripts.lib.profitworld")
local WE = World.engine
local PlanAddon = { ProfitEngine = WE }
loadfile("Modules/Profit/Plan.lua")("LazyProf", PlanAddon)
local Plan = PlanAddon.ProfitPlan

local GAUNTLETS, SHARD, LEATHER = 8347, 11177, 5001
local DUST, ESSENCE, BRILLIANT = 11176, 16202, 14343   -- green armour of item level 51 to 55
local function Gear(quality, level, sell, bind)
    return { sell = sell or 0, bind = bind or 0, quality = quality, level = level, class = 4 }
end
local function Disputed(price, dearer)
    local info = World.market(price)
    info.disagree, info.dearer = true, dearer
    return info
end
-- One recipe (id 1) that makes `yield` Dragonscale Gauntlets for 2g 38s 14c.
local function Gauntlets(overrides, yield)
    local o = { mode = "disenchant", recipes = { World.recipe(1, GAUNTLETS, yield or 1, { { LEATHER, 2 } }) },
                judge = { 1 }, prices = { [LEATHER] = World.market(11907) },
                facts = { [GAUNTLETS] = Gear(3, 44, 11600) }, materials = { [SHARD] = World.market(10587) } }
    for key, value in pairs(overrides or {}) do o[key] = value end
    local _, byId, ctx = World.judge(o)
    return byId[1], ctx
end

T.section("disenchant: the value of a craft", function()
    local row = Gauntlets()
    T.check("gauntlets: a shard at 1g 5s 87c brings 1g 0s 57c, the craft loses 1g 37s 57c", row.S == 10057
        and row.C == 23814 and row.leaves == -13757 and row.S_b == 10057 and row.reason == nil, row.S)
    T.check("gauntlets: no auction sale's source or note", row.saleInfo == nil and row.saleNote == nil
        and row.vendorS == 11600 and row.tags.disagree == false)
    local side = row.disenchant
    T.check("gauntlets: the side", side.S == 10057 and side.vendorS == 11600 and side.why == nil
        and side.missing == nil and side.also == nil and side.disagree == false and #side.outcomes == 1)
    local one = side.outcomes[1]
    T.check("gauntlets: what comes out", one.itemId == SHARD and one.chance == 100 and one.from == 1 and one.to == 1
        and one.price == 10587 and one.info.source == "Auctionator")
    T.eq("two at a time bring twice the rounded figure", Gauntlets(nil, 2).S, 20114)

    for _, mode in ipairs({ "vendor", "auction" }) do
        local other = Gauntlets({ mode = mode })
        T.check(mode .. " mode: the same side, the sale is the vendor's", other.S == 11600
            and Differs(other.disenchant, side, {}) == nil)
    end

    -- one item as reagent (dear) and as material (cheap): each figure follows its own reader
    local both = Gauntlets({ recipes = { World.recipe(1, GAUNTLETS, 1, { { SHARD, 1 } }) },
                             prices = { [SHARD] = World.market(5000) } })
    T.check("a reagent price and a material price of one item", both.C == 5000 and both.S == 10057
        and both.leaves == 5057, both.C)

    local three = Gauntlets({ facts = { [GAUNTLETS] = Gear(2, 53) }, materials = {
        [DUST] = World.market(300), [ESSENCE] = World.market(4000), [BRILLIANT] = World.market(9001) } })
    T.eq("green armour of 51 to 55: three outcomes", three.S,
        math.floor((525 * 300 + 66 * 4000 + 6 * 9001) * 95 / 20000))
    T.check("... each with its chance, number and price, in the data's order", #three.disenchant.outcomes == 3
        and three.disenchant.outcomes[2].itemId == ESSENCE and three.disenchant.outcomes[2].chance == 22
        and three.disenchant.outcomes[2].to == 2 and three.disenchant.outcomes[2].price == 4000)

    local epic = Gauntlets({ facts = { [GAUNTLETS] = Gear(4, 65) }, materials = { [20725] = World.market(90000) } })
    T.check("an epic: the essence that sometimes comes besides is named, not counted", epic.S == 85500
        and epic.disenchant.also == 274030 and #epic.disenchant.outcomes == 1, epic.S)
end)

T.section("disenchant: why there is no value", function()
    local GREEN = { [GAUNTLETS] = Gear(2, 53, 10000) }
    local function Green(dust, essence, shard)
        return Gauntlets({ facts = GREEN, materials = { [DUST] = dust, [ESSENCE] = essence, [BRILLIANT] = shard } })
    end
    local M = World.market
    local none = Green(M(300), nil, M(9000))
    T.check("one of three without a price: no value", ReasonIs(none, "noPrice", ESSENCE) and none.reason.outcome == true
        and none.S == 0 and none.leaves == nil and none.disenchant.S == 0
        and none.disenchant.missing.kind == "noPrice" and none.disenchant.missing.itemId == ESSENCE
        and none.disenchant.why == nil, ReasonText(none))
    T.check("... what is known of the others stands beside it", #none.disenchant.outcomes == 3
        and none.disenchant.outcomes[1].price == 300 and none.disenchant.outcomes[2].price == nil)
    local old = Green(M(300), M(4000), M(9000, 3))
    T.check("three days old: too old", ReasonIs(old, "old", BRILLIANT, 3) and old.reason.outcome == true
        and old.disenchant.missing.days == 3 and old.disenchant.outcomes[3].info.ageDays == 3, ReasonText(old))
    T.eq("two days old counts", Green(M(300), M(4000), M(9000, 2)).reason, nil)
    T.check("no price at all is said before one too old", ReasonIs(Green(M(300, 4), nil, M(9000)), "noPrice", ESSENCE))
    T.check("a vendor's price is none", ReasonIs(Green(World.fixed(300), M(4000), M(9000)), "noPrice", DUST))

    local function Why(facts, enchanting, output)
        local id = output or GAUNTLETS
        return Gauntlets({ recipes = { World.recipe(1, id, 1, { { LEATHER, 2 } }) }, facts = { [id] = facts },
                           enchanting = enchanting })
    end
    local function Says(row, why)
        return row.group == "unjudged" and row.reason.kind == "noDisenchant" and row.reason.why == why
            and row.reason.itemId == row.recipe.output and row.disenchant.why == why and row.S == 0
            and row.vendorS == 10000 and row.disenchant.missing == nil
    end
    T.check("no gear: not, though a vendor pays 1g", Says(Why({ sell = 10000, bind = 0 }), "not"))
    T.check("marked by the game: not", Says(Why(Gear(3, 44, 10000), nil, 11287), "not"))
    T.check("a band not known: unknown", Says(Why(Gear(3, 15, 10000)), "unknown"))
    T.check("binds when picked up, no Enchanting: bound", Says(Why(Gear(3, 44, 10000, 1)), "bound"))
    T.eq("... with Enchanting it counts", Why(Gear(3, 44, 10000, 1), true).S, 10057)
    T.check("everything known and worth less than a copper: nothing",
        Says(Gauntlets({ facts = { [GAUNTLETS] = Gear(3, 44, 10000) }, materials = { [SHARD] = M(1) } }), "nothing"))

    local loading = Gauntlets({ facts = { [GAUNTLETS] = false } })
    T.check("loading: no side, the reason of before", ReasonIs(loading, "loading", GAUNTLETS) and loading.disenchant == nil)
    local reagent = Gauntlets({ prices = {}, facts = { [GAUNTLETS] = { sell = 10000, bind = 0 } } })
    T.eq("no value comes before a reagent without a price", reagent.reason.kind, "noDisenchant")
    T.eq("a value and a reagent without a price: that one", ReasonText(Gauntlets({ prices = {} })),
        "unjudged noPrice " .. LEATHER .. " nil")
    local odd = Gauntlets({ recipes = { World.recipe(1, GAUNTLETS, 1, { { LEATHER, 2 } }, { odd = "no item" }) } })
    T.check("odd: no side", odd.disenchant == nil and odd.costs == nil)

    local bare = JudgeOne(LEGGINGS, { prices = LEGGINGS_PRICES, facts = LEGGINGS_FACTS })
    T.eq("without the readers no row has a side", bare.disenchant, nil)
end)

T.section("disenchant: sources disagree", function()
    local GREEN = { [GAUNTLETS] = Gear(2, 53, 100) }
    -- of 300, 4000 and 9000 the essence brings most (264000), then the dust (157500), the shard 54000
    local function Marked(dust, essence, shard, mode)
        return Gauntlets({ mode = mode, facts = GREEN,
            materials = { [DUST] = dust, [ESSENCE] = essence, [BRILLIANT] = shard } })
    end
    local M = World.market
    local dear = Marked(M(300), Disputed(4000), M(9000))
    T.check("the outcome that brings the most is disputed: marked", dear.tags.disagree == true
        and dear.disenchant.disagree == true)
    local cheap = Marked(Disputed(300), M(4000), Disputed(9000))
    T.check("the dearest alone brings less: not marked", cheap.tags.disagree == false
        and cheap.disenchant.disagree == false)
    T.eq("two bring the same, one of them disputed: marked", Marked(M(330), Disputed(2625), M(10)).tags.disagree, true)
    local vendor = Marked(M(300), Disputed(4000), M(9000), "vendor")
    T.check("in vendor mode the side is marked, not the row", vendor.tags.disagree == false
        and vendor.disenchant.disagree == true)
    local none = Marked(nil, Disputed(4000), M(9000))
    T.check("without a value nothing is marked", none.tags.disagree == false and none.disenchant.disagree == false)
end)

T.section("costs of a recipe that has no sale this way", function()
    local NOGEAR = { [GAUNTLETS] = { sell = 30000, bind = 0 } }
    local row = Gauntlets({ facts = NOGEAR })
    local costs = row.costs
    T.check("costs: beside a row without a value", row.group == "unjudged" and row.C == nil and row.tree == nil
        and costs.batch == 1 and costs.F_b == 0 and costs.M_b == 23814 and costs.C == 23814 and costs.tree ~= nil
        and costs.choices == costs.tree.choices and #costs.layout == 1 and costs.layout[1].item.price == 11907)
    local sold = WE.SoldAs(row, "vendor", 1000)
    T.check("sold to a vendor from there", sold.S == 30000 and sold.leaves == 6186 and sold.Z_b == 1000
        and sold.group == "earns" and sold.reason == false and sold.recipe == row.recipe)
    T.eq("without the amount to leave: none", WE.SoldAs(row, "vendor"), nil)
    T.eq("the way that brings nothing: none", WE.SoldAs(row, "disenchant", 1000), nil)
    local copy = WE.Regroup(row, 7000)
    local again = WE.SoldAs(copy, "vendor", 7000)
    local direct = WE.SoldAs(row, "vendor", 7000)
    T.eq("from a copy for another amount to leave: the group of that amount", again.group, "falls")
    for _, key in ipairs({ "S", "S_b", "Z_b", "F_b", "M_b", "C", "batch", "leaves", "group", "tree", "choices",
                           "layout", "reason", "recipe" }) do
        T.check("... and the same " .. key .. " as from the row", again[key] ~= nil and again[key] == direct[key])
    end
    T.check("nothing is written into the row", row.group == "unjudged" and row.S == 0 and row.batch == nil)
    T.eq("no way brings anything: no costs", Gauntlets({ facts = { [GAUNTLETS] = { sell = 0, bind = 0 } } }).costs, nil)
    local unpriced = Gauntlets({ facts = NOGEAR, prices = {} })
    T.check("a reagent without a price: no costs, and why", unpriced.costs == nil
        and unpriced.costsReason.kind == "noPrice" and unpriced.costsReason.itemId == LEATHER)
    T.check("... the reason it has where it sells", Differs(unpriced.costsReason,
        Gauntlets({ facts = NOGEAR, prices = {}, mode = "vendor" }).reason, {}) == nil)
    T.eq("with costs there is none", row.costsReason, nil)
    T.eq("a row with figures has none", Gauntlets().costs, nil)

    local unsold = Gauntlets({ mode = "vendor", facts = { [GAUNTLETS] = Gear(3, 44) } })
    T.check("no vendor buys it, disenchanting brings something", ReasonIs(unsold, "noVendor", GAUNTLETS)
        and WE.SoldAs(unsold, "disenchant", 0).leaves == -13757)

    -- 50 can be made with a bound 60 the player has none of: judged with 50 bought
    local barred = { recipes = { World.recipe(1, GAUNTLETS, 1, { { 50, 1 } }), World.recipe(2, 50, 1, { { 60, 1 } }) },
                     prices = { [50] = World.market(300) }, stock = {},
                     facts = { [GAUNTLETS] = { sell = 1000, bind = 0 }, [60] = { sell = 5, bind = 1 } } }
    local bought = Gauntlets(barred)
    T.check("a maker short of a bound reagent: the costs are of buying", bought.costs and bought.costs.C == 300
        and bought.costs.choices[1].how == "buy", bought.costs and bought.costs.C)
    barred.prices = {}
    T.eq("... and there are none when it cannot be bought", Gauntlets(barred).costs, nil)
end)

-- Random worlds: three recipes over makers three deep, vendor, auction, old and missing
-- prices, bound reagents, items still loading; what they make is gear or not, of a vendor
-- who pays or does not.
local function RandomWorld(random)
    local M, F = World.market, World.fixed
    local function Reagents(from)
        local list, had = {}, {}
        for _ = 1, random(1, 3) do
            local item = 100 + random(from, 9)
            if not had[item] then had[item] = true; list[#list + 1] = { item, random(1, 6) } end
        end
        return list
    end
    local o = { recipes = {}, judge = { 1, 2, 3 }, prices = {}, sales = {}, facts = {}, materials = {}, stock = {},
                minLeave = random(0, 4) * 500, enchanting = random(1, 2) == 1 }
    for id = 1, 3 do
        local output = 900 + id
        o.recipes[id] = World.recipe(id, output, random(1, 2), Reagents(1),
            random(1, 30) == 1 and { odd = "no item" } or nil)
        local sell = random(1, 3) > 1 and random(200, 30000) or 0
        local kind = random(1, 8)
        if kind == 1 then o.facts[output] = { sell = sell, bind = 0 }
        elseif kind == 2 and random(1, 4) == 1 then o.facts[output] = false
        else o.facts[output] = Gear(random(2, 4), random(10, 70), sell, random(1, 4) == 1 and 1 or 0) end
        if random(1, 3) > 1 then o.sales[output] = M(random(200, 40000), random(0, 3)) end
    end
    for item = 1, 9 do
        local id, kind = 100 + item, random(1, 20)
        if kind <= 13 then o.prices[id] = M(random(1, 900), random(1, 9) == 1 and 3 or random(0, 2))
        elseif kind <= 17 then o.prices[id] = F(random(1, 300)) end
        if random(1, 12) == 1 then o.facts[id] = { sell = random(0, 50), bind = 1 }
        elseif random(1, 60) == 1 then o.facts[id] = false end
        if random(1, 3) == 1 then o.stock[id] = random(1, 40) end
        if item < 6 and random(1, 2) == 1 then
            o.recipes[#o.recipes + 1] = World.recipe(10 + item, id, random(1, 3), Reagents(item + 1))
        end
    end
    for _, band in ipairs(World.bands) do
        for _, outcome in ipairs(band.outcomes or {}) do
            if o.materials[outcome[1]] == nil then
                local info = random(1, 5) == 1 and Disputed(random(1, 30000)) or M(random(1, 30000), random(0, 2))
                o.materials[outcome[1]] = random(1, 12) == 1 and M(500, 3) or random(1, 12) > 1 and info or false
            end
        end
    end
    return o
end
local MODES = { "vendor", "auction", "disenchant" }
local function InMode(o, mode)
    o.mode = mode
    return World.judge(o)
end

T.section("sold another way equals judging it that way", function()
    math.randomseed(20261227)
    local FIELDS = { "S", "S_b", "Z_b", "F_b", "M_b", "C", "leaves", "group", "batch", "vendorS" }
    local wrong, planned, made, nothing, why = nil, nil, nil, nil, nil
    local seen = { figures = 0, none = 0, costs = 0, sides = 0, reasons = 0 }
    for case = 1, 1500 do
        local o, judged = RandomWorld(math.random), {}
        for _, mode in ipairs(MODES) do local _, byId = InMode(o, mode); judged[mode] = byId end
        for id = 1, 3 do
            for _, a in ipairs(MODES) do
                for _, b in ipairs(MODES) do
                    local from, want = judged[a][id], judged[b][id]
                    local got = WE.SoldAs(from, b, o.minLeave)
                    local name = case .. ": " .. id .. " " .. a .. " to " .. b
                    if want.group == "unjudged" then
                        seen.none = seen.none + 1
                        if got then nothing = nothing or name end
                        if from.costsReason and want.S and want.S > 0 then
                            seen.reasons = seen.reasons + 1
                            if Differs(from.costsReason, want.reason, {}, "reason") then why = why or name end
                        end
                    elseif not got then
                        nothing = nothing or name
                    else
                        seen.figures = seen.figures + 1
                        if from.costs then seen.costs = seen.costs + 1 end
                        if b == "disenchant" then seen.sides = seen.sides + 1 end
                        for _, field in ipairs(FIELDS) do
                            if got[field] ~= want[field] then wrong = wrong or name .. " " .. field end
                        end
                        if got.reason then wrong = wrong or name .. " reason" end
                        local differs = Differs(Plan.Build(got, o.stock), Plan.Build(want, o.stock), {}, "plan")
                        if differs then planned = planned or name .. " " .. differs end
                        if Differs(got.choices, want.choices, {}, "choices") or Differs(got.tree, want.tree, {}, "tree")
                            then made = made or name end
                        local layout = Differs(got.layout, want.layout,
                            { payAll = true, paySingle = true, never = true, orBuy = true }, "layout")
                        if layout then made = made or name .. " " .. layout end
                    end
                end
            end
        end
    end
    local counts = seen.figures .. " with figures, " .. seen.none .. " without, " .. seen.costs .. " from costs, "
        .. seen.sides .. " to disenchant"
    T.eq("the figures of a row judged that way (" .. counts .. ")", wrong, nil)
    T.eq("the same plan", planned, nil)
    T.eq("the same choices, tree and layout", made, nil)
    T.eq("none exactly where that judgement has no figures", nothing, nil)
    T.eq("... and why it has none", why, nil)
    T.check("enough of each was tried", seen.figures > 3000 and seen.none > 3000 and seen.costs > 500
        and seen.sides > 1000 and seen.reasons > 300, counts .. " " .. seen.reasons)
end)

T.section("vendor and auction rows are what they were", function()
    math.randomseed(20261228)
    local moved, order, sides = nil, nil, 0
    local ADDED = { disenchant = true, costs = true, costsReason = true }
    for case = 1, 400 do
        local o = RandomWorld(math.random)
        o.crafts = 7
        for _, mode in ipairs({ "vendor", "auction" }) do
            o.mode = mode
            local ctx, bare = World.ctx(o), World.ctx(o)
            bare.disenchant, bare.material = nil, nil
            local with, without = WE.Judge(ctx), WE.Judge(bare)
            if Differs(with.counts, without.counts, {}) then order = order or case end
            for i, row in ipairs(without.rows) do
                if row.disenchant ~= nil then moved = moved or case .. " a side" end
                if with.rows[i].recipe ~= row.recipe then order = order or case
                else
                    if with.rows[i].disenchant then sides = sides + 1 end
                    local differs = Differs(with.rows[i], row, ADDED)
                    if differs then moved = moved or case .. " " .. differs end
                end
            end
        end
    end
    T.eq("every field of a row", moved, nil)
    T.eq("the order of the rows and the counts", order, nil)
    T.check("... with a side beside them", sides > 1500, sides)
end)

T.finish()
