-- scripts/test_profit_engine.lua
--
-- The profit engine: what a craft sells for, whether a reagent is made or
-- bought, and what a batch of crafts costs. The engine is pure: it is loaded
-- here with an empty addon table and no game stubs at all.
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
        judge = {},
        price = function(id) return prices[id] or NONE end,
        market = function(id) return markets[id] or NONE end,
        facts = function(id)
            local f = facts[id]
            if f == false then return nil end
            return f or { sell = 0, bind = 0 }
        end,
        bound = function(f) return f ~= nil and BOUND[f.bind] == true end,
        stock = {},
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

    local b = E.Sale(LEGGINGS, LeggingsCtx({ mode = "auction", market = { [8212] = market(12000) } }))
    T.check("sale: auction below vendor counts the vendor", b.S == 11585 and b.note == "below vendor", b.note)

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

    -- the item itself is never made below a craft of the same item
    local X2 = Recipe(13, 20, 1, { { 21, 1 } })
    local Y2 = Recipe(14, 21, 2, { { 20, 1 } })
    local loop = E.Tree(J, Ctx({ prices = { [20] = market(100), [21] = market(300) },
        recipes = { [10] = J, [13] = X2, [14] = Y2 } }))
    local count20 = 0
    for _, m in ipairs(loop.made) do if m.itemId == 20 then count20 = count20 + 1 end end
    T.check("make or buy: an item being made is bought further down", count20 == 1 and Leaf(loop, 20) ~= nil)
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

    local t5 = E.Tree(J2, Ctx({ prices = { [51] = market(10), [53] = market(5) }, facts = { [53] = false } }))
    T.check("missing: a reagent still loading comes before a missing price", t5.missing
        and t5.missing.kind == "loading" and t5.missing.itemId == 53)

    local oddJ = Recipe(3, 100, 1, { { 51, 1 } }, { odd = "not an item" })
    local t6 = E.Tree(oddJ, Ctx({}))
    T.check("missing: odd recipe", t6.missing and t6.missing.kind == "odd" and t6.missing.odd == "not an item")

    -- the same item reached directly and through a made reagent is one leaf
    local J3 = Recipe(4, 100, 1, { { 60, 1 }, { 61, 1 } })
    local M3 = Recipe(5, 61, 1, { { 60, 2 } })
    local t7 = E.Tree(J3, Ctx({ prices = { [60] = market(10) }, recipes = { [4] = J3, [5] = M3 } }))
    local l60 = Leaf(t7, 60)
    local count = 0
    for _, l in ipairs(t7.leaves) do if l.itemId == 60 then count = count + 1 end end
    T.check("merge: one leaf per item", count == 1 and FracIs(l60.units, 3, 1) and E.Cost(t7).M_b == 30)
end)

T.finish()
