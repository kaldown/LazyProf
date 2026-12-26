-- scripts/test_profit_plan.lua
--
-- The plan of a recipe: the max price of every reagent and material, which ways
-- of getting a reagent are offered, and the sums of one recipe or of several.
-- The figures are those of Wild Leather Leggings and Vest (scripts/lib/profitworld.lua);
-- the promise behind a max price is held against random worlds: whole batches, any
-- mix of the ways offered, every unit bought at its max, and a craft still leaves
-- the wanted profit.
--
-- Run from the addon root:  lua5.1 scripts/test_profit_plan.lua

package.path = "./?.lua;" .. package.path
local T = require("scripts.lib.check").new()
local World = require("scripts.lib.profitworld")

local LazyProf = {}
assert(loadfile("Modules/Profit/Plan.lua"))("LazyProf", LazyProf)
local P = LazyProf.ProfitPlan
local E = World.engine
LazyProf.ProfitEngine = E   -- after the plan: it is read when a function is called

local market, fixed, Recipe = World.market, World.fixed, World.recipe
local BOUND = { sell = 40, bind = 1 }

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
-- { [item] = value } as "item=value item=value", by item id.
local function ByItem(map, text)
    local ids, out = {}, {}
    for id in pairs(map) do ids[#ids + 1] = id end
    table.sort(ids)
    for i, id in ipairs(ids) do out[i] = id .. "=" .. text(map[id]) end
    return table.concat(out, " ")
end
local function MaxText(maxes) return ByItem(maxes, function(m) return tostring(m.max) end) end
local function ItemText(items)
    return ByItem(items, function(i) return i.need .. "/" .. i.have .. "/" .. i.buy end)
end
local function MakeText(makes)
    return ByItem(makes, function(m) return m.crafts .. "/" .. m.units .. "/" .. m.leftover end)
end

-- The first path at which two values differ, or nil.
local function Differs(a, b, path)
    if type(a) ~= "table" or type(b) ~= "table" then return a ~= b and (path or "value") or nil end
    for key in pairs(a) do
        local found = Differs(a[key], b[key], (path or "") .. "." .. tostring(key))
        if found then return found end
    end
    for key in pairs(b) do if a[key] == nil then return (path or "") .. "." .. tostring(key) end end
end

-- A value written the way saved variables are, and read again.
local function Written(value)
    if type(value) == "string" then return string.format("%q", value) end
    if type(value) ~= "table" then
        assert(type(value) == "number" or type(value) == "boolean", "not plain data: " .. type(value))
        return tostring(value)
    end
    local out = {}
    for key, v in pairs(value) do out[#out + 1] = "[" .. Written(key) .. "] = " .. Written(v) end
    return "{ " .. table.concat(out, ", ") .. " }"
end
local function Saved(value) return assert(loadstring("return " .. Written(value)))() end

local function Pick(row, n, stock)
    return { plan = P.Build(row, stock), n = n, sale = { S = row.S, vendorS = row.vendorS } }
end

-- The plan of recipe 1 of a small world, its row and what its reagents cost.
local function PlanOf(overrides)
    overrides.judge = overrides.judge or { 1 }
    overrides.stock = overrides.stock or {}
    local _, rows, ctx = World.judge(overrides)
    return P.Build(rows[1], ctx.stock), rows[1], World.priceOf(ctx), ctx
end

---------------------------------------------------------------------------
-- Leggings and vests
---------------------------------------------------------------------------
local _, ROWS, CTX = World.judge()
local PRICE_OF = World.priceOf(CTX)

T.section("leggings: the plan", function()
    local plan = P.Build(ROWS[10572], World.STOCK)
    T.check("plan: names the recipe and the crafted item", plan.id == 10572 and plan.out == 8212 and plan.can == true)
    local leather, vine, hide = plan.nodes[1], plan.nodes[2], plan.nodes[3]
    T.check("plan: one node per reagent, in order", #plan.nodes == 3 and leather.item == 4304 and leather.n == 16
        and vine.item == 8153 and vine.n == 2 and hide.item == 8172 and hide.n == 2)
    T.check("plan: bought reagents", leather.way == "buy" and leather.max == 504 and vine.max == 40
        and leather.vendor == nil and leather.make == nil and leather.offer.buy == true and leather.offer.make == false)
    T.check("plan: the reagent that can be made has a max of its own", hide.way == "make" and hide.max == 1219
        and hide.offer.buy == true and hide.offer.make == true, hide.max)
    T.check("plan: its materials", hide.make.id == 10482 and hide.make.q == 1 and hide.make.needs == nil
        and hide.make.parts[1].item == 8171 and hide.make.parts[1].max == 817 and hide.make.parts[1].n == 1
        and hide.make.parts[2].item == 8150 and hide.make.parts[2].max == 401)
    T.eq("plan: a material offers no way of its own", hide.make.parts[1].offer, nil)
    T.eq("plan: no plan for a recipe read wrong", P.Build({ recipe = { id = 1 }, items = {}, made = {},
        group = "unjudged" }), nil)
end)

T.section("leggings and vests: sums", function()
    local MADE = "4304=504 8150=401 8153=40 8171=817"
    local cases = {
        { "50 leggings, hides made", 50, 0, {}, 579250, 367500, 211750, 326428, 50250, MADE },
        { "50 leggings, hides bought", 50, 0, { [8172] = "buy" }, 579250, 381800, 197450, 345750, 50150,
          "4304=504 8153=40 8172=1219" },
        { "50 leggings and 20 vests, hides made", 50, 20, {}, 739290, 469560, 269730, 428488, 95450,
          "4304=480 8150=382 8153=38 8171=779" },
        { "50 leggings and 20 vests, hides bought", 50, 20, { [8172] = "buy" }, 739290, 486720, 252570, 450670, 95330,
          "4304=480 8153=38 8172=1162" },
    }
    for _, c in ipairs(cases) do
        local name, picks, ways = c[1], { Pick(ROWS[10572], c[2], World.STOCK) }, c[4]
        if c[3] > 0 then picks[2] = Pick(ROWS[10544], c[3], World.STOCK) end
        local sum = P.Sum(picks, ways, World.STOCK, PRICE_OF)
        T.eq(name .. ": sale", sum.sale, c[5])
        T.eq(name .. ": cost", sum.cost, c[6])
        T.eq(name .. ": profit", sum.profit, c[7])
        T.eq(name .. ": still to buy", sum.stillToBuy, c[8])
        T.eq(name .. ": at max prices", sum.atMax, c[9])
        T.eq(name .. ": max prices", MaxText(P.Maxes(picks, ways)), c[10])
        T.check(name .. ": nothing missing, short or left over", #sum.missing == 0 and #sum.short == 0
            and next(sum.leftover) == nil)
    end
end)

T.section("a sum at the max prices of a longer list", function()
    local leggings, vests = Pick(ROWS[10572], 50, World.STOCK), Pick(ROWS[10544], 20, World.STOCK)
    local alone = P.Sum({ leggings }, {}, World.STOCK, PRICE_OF)
    local sum = P.Sum({ leggings }, {}, World.STOCK, PRICE_OF, { leggings, vests })
    T.check("longer list: only what is left at max prices follows it", alone.atMax == 50250 and sum.atMax == 75350
        and sum.sale == alone.sale and sum.cost == alone.cost and sum.stillToBuy == alone.stillToBuy, sum.atMax)
    T.eq("longer list: the picks themselves are the default",
        P.Sum({ leggings }, {}, World.STOCK, PRICE_OF, { leggings }).atMax, alone.atMax)
    local without = Pick(ROWS[10544], 20, World.STOCK)
    without.plan.nodes[1].max = nil
    T.eq("longer list: an item without a max in it, none", P.Sum({ leggings }, {}, World.STOCK, PRICE_OF,
        { leggings, without }).atMax, nil)
end)

T.section("leggings and vests: what to get", function()
    local picks = { Pick(ROWS[10572], 50, World.STOCK), Pick(ROWS[10544], 20, World.STOCK) }
    local ITEMS = "4304=1040/103/937 8150=120/18/102 8153=140/0/140 8171=120/0/120 8172=120/0/0"
    local walk = P.Walk(picks, {}, World.STOCK)
    T.eq("walk: need, have, buy over both recipes", ItemText(walk.items), ITEMS)
    T.eq("walk: made in crafts, units, left over", MakeText(walk.makes), "8172=120/120/0")
    T.eq("walk: items in the order they come up", table.concat(walk.order, " "), "4304 8153 8172 8171 8150")
    local sum = P.Sum(picks, {}, World.STOCK, PRICE_OF)
    T.check("sum: the same walk", ItemText(sum.items) == ITEMS and MakeText(sum.makes) == "8172=120/120/0"
        and table.concat(sum.order, " ") == "4304 8153 8172 8171 8150")

    local maxes = P.Maxes(picks, {})
    T.check("max: the recipe that sets it", maxes[4304].by == 10544 and maxes[8171].by == 10544)
    T.eq("max: of two alike the first sets it", P.Maxes({ picks[1], picks[1] }, {})[4304].by, 10572)
    T.eq("walk: the stock is not used up", World.STOCK[4304], 103)

    -- 120 hides wanted, 30 owned: 90 made; bought instead they are to buy
    local stock = { [8172] = 30 }
    T.eq("walk: owned made units first", MakeText(P.Walk(picks, {}, stock).makes), "8172=90/90/0")
    T.eq("walk: bought instead", ItemText(P.Walk(picks, { [8172] = "buy" }, stock).items),
        "4304=1040/0/1040 8153=140/0/140 8172=120/30/90")
    T.eq("sum: owned units do not make the crafts cheaper", P.Sum(picks, {}, stock, PRICE_OF).cost, 469560)
    T.eq("walk: without a stock nothing is owned", ItemText(P.Walk({ Pick(ROWS[10572], 1) }, {}).items),
        "4304=16/0/16 8150=2/0/2 8153=2/0/2 8171=2/0/2 8172=2/0/0")
end)

---------------------------------------------------------------------------
-- Ways
---------------------------------------------------------------------------
T.section("ways: materials of the way not taken", function()
    -- 10 Rugged Leather (8170) for something a vendor takes at 1g 20s: ready 8s, or 5 Thick Leather
    local _, rows, ctx = World.judge({
        recipes = { Recipe(1, 8301, 1, { { 8170, 10 } }), Recipe(20650, 8170, 1, { { 4304, 5 } }) },
        prices = { [8170] = market(800) }, facts = { [8301] = { sell = 12000, bind = 0 } }, judge = { 10572, 1 },
    })
    local picks = { Pick(rows[10572], 1, ctx.stock), Pick(rows[1], 1, ctx.stock) }
    local rugged = picks[2].plan.nodes[1]
    T.check("unused way: it has its figures", rugged.way == "buy" and rugged.max == 1100
        and rugged.make.parts[1].max == 220 and rugged.offer.make, rugged.max)
    T.eq("unused way: it lowers no other max", P.Maxes(picks, {})[4304].max, 504)
    local made = P.Maxes(picks, { [8170] = "make" })
    T.check("used way: the lower figure counts", made[4304].max == 220 and made[4304].by == 1 and made[8170] == nil)
end)

local SELLS = { [90] = { sell = 2000, bind = 0 } }
local function Sells(copper) return { [90] = { sell = copper, bind = 0 } } end

T.section("ways: vendors", function()
    local MAKER = Recipe(2, 50, 1, { { 51, 2 } })
    local both = { Recipe(1, 90, 1, { { 50, 1 }, { 52, 1 } }), MAKER }
    local plan = PlanOf({ recipes = both, facts = SELLS, minLeave = 0,
        prices = { [50] = fixed(500), [51] = market(300), [52] = market(100) } })
    local node = plan.nodes[1]
    T.check("vendor cheaper than making: no max, the materials get the vendor's price to share", node.way == "buy"
        and node.vendor == true and node.max == nil and node.make.parts[1].max == 250 and node.offer.buy
        and node.offer.make)
    T.eq("vendor: sets no max price", MaxText(P.Maxes({ { plan = plan, n = 1 } }, {})), "52=1500")

    plan = PlanOf({ recipes = both, facts = SELLS, minLeave = 0,
        prices = { [50] = fixed(500), [51] = fixed(300), [52] = market(100) } })
    node = plan.nodes[1]
    T.check("materials at a vendor cost more than the item: making not offered", node.offer.buy
        and node.offer.make == false and node.make.parts[1].max == nil and node.make.parts[1].vendor == true)
    T.eq("way: one not offered is not taken", P.Way(node, { [50] = "make" }), "buy")

    local one = { Recipe(1, 90, 1, { { 50, 1 } }), MAKER }
    local prices = { [50] = fixed(500), [51] = market(100) }
    plan = PlanOf({ recipes = one, facts = Sells(300), minLeave = 0, prices = prices })
    node = plan.nodes[1]
    T.check("vendor above the max: buying not offered", node.way == "make" and node.max == 300
        and node.offer.buy == false and node.offer.make and node.make.parts[1].max == 150 and plan.can)
    plan = PlanOf({ recipes = one, facts = Sells(600), minLeave = 0, prices = prices })
    node = plan.nodes[1]
    T.check("vendor under the max: both offered", node.max == 600 and node.offer.buy and node.offer.make)
    T.eq("vendor under the max: bought there, no max price",
        MaxText(P.Maxes({ { plan = plan, n = 1 } }, { [50] = "buy" })), "")

    plan = PlanOf({ recipes = one, facts = Sells(700), minLeave = 100, prices = { [50] = fixed(500), [51] = fixed(200) } })
    node = plan.nodes[1]
    T.check("everything from a vendor and the profit kept: can be added", plan.can and node.offer.make
        and node.make.parts[1].vendor and node.make.parts[1].max == nil)
    T.check("everything from a vendor: the limit is what the cheaper way costs", node.max == 400
        and node.offer.buy == false)
end)

T.section("ways: what is not offered", function()
    local recipes = { Recipe(1, 90, 1, { { 50, 1 } }), Recipe(2, 50, 1, { { 51, 2 } }) }
    local plan, row = PlanOf({ recipes = recipes, facts = Sells(300), minLeave = 300,
        prices = { [50] = market(500), [51] = market(100) } })
    local node = plan.nodes[1]
    T.check("under the wanted profit at any price: nothing offered", row.group == "never" and plan.can == false
        and node.max == nil and node.make.parts[1].max == nil and not node.offer.buy and not node.offer.make)
    local maxes = P.Maxes({ { plan = plan, n = 1 } }, {})
    T.check("no max: said, with the recipe", maxes[51] ~= nil and maxes[51].max == nil and maxes[51].by == 1)

    plan, row = PlanOf({ recipes = recipes, facts = Sells(300), minLeave = 0, prices = {} })
    T.check("no price at all: a plan without figures", row.group == "unjudged" and plan.can == false
        and plan.nodes[1].way == "none" and plan.nodes[1].max == nil and not plan.nodes[1].offer.buy)

    -- 50 may cost 250; made it takes 300 of a material, less than 1 copper each
    plan = PlanOf({ recipes = { Recipe(1, 90, 1, { { 50, 1 } }), Recipe(2, 50, 1, { { 53, 300 } }) },
        facts = Sells(250), minLeave = 0, prices = { [50] = market(280), [53] = market(1) } })
    node = plan.nodes[1]
    T.check("a material's max under 1 copper: making not offered", node.make.parts[1].max == nil
        and node.offer.make == false and node.offer.buy == true and node.max == 250, node.max)

    plan = PlanOf({ recipes = { Recipe(1, 90, 1, { { 50, 300 } }) }, facts = Sells(250), minLeave = 0,
        prices = { [50] = market(1) } })
    T.check("a max under 1 copper is none", plan.nodes[1].max == nil and not plan.nodes[1].offer.buy
        and plan.can == false)
end)

T.section("ways: a reagent that cannot be bought", function()
    -- 50 ready 500, or from 1 x 51 (100) and 2 x 60 (soulbound)
    local recipes = { Recipe(1, 90, 1, { { 50, 1 } }), Recipe(2, 50, 1, { { 51, 1 }, { 60, 2 } }) }
    local function Of(prices, stock, list)
        return PlanOf({ recipes = list or recipes, prices = prices, stock = stock, minLeave = 0,
            facts = { [90] = { sell = 2000, bind = 0 }, [60] = BOUND } })
    end
    local dearer = { [50] = market(150), [51] = market(100) }   -- buying is the cheaper way
    local cases = { { "none owned", {}, false }, { "one of two owned", { [60] = 1 }, false },
                    { "enough owned", { [60] = 2 }, true }, { "the made item owned", { [50] = 1 }, true } }
    for _, c in ipairs(cases) do
        local plan = Of(dearer, c[2])
        T.check("cannot be bought, " .. c[1] .. ": making " .. (c[3] and "" or "not ") .. "offered",
            plan.nodes[1].way == "buy" and plan.nodes[1].offer.make == c[3] and plan.nodes[1].offer.buy)
    end
    local plan, _, priceOf = Of({ [50] = market(500), [51] = market(100) }, { [60] = 2 })
    local node = plan.nodes[1]
    T.check("cannot be bought: its way, no max", node.way == "make" and node.offer.make
        and node.make.parts[2].way == "bound" and node.make.parts[2].max == nil)
    local sum = P.Sum({ { plan = plan, n = 1, sale = { S = 2000, vendorS = 2000 } } }, {}, { [60] = 2 }, priceOf)
    T.check("cannot be bought: counts at its vendor value, is not to buy", sum.cost == 180 and sum.stillToBuy == 100
        and #sum.short == 0 and sum.atMax == 2000 - 80 - node.make.parts[1].max, sum.cost)
    sum = P.Sum({ { plan = plan, n = 3, sale = { S = 2000, vendorS = 2000 } } }, {}, { [60] = 2 }, priceOf)
    T.check("cannot be bought: short beyond the stock", #sum.short == 1 and sum.short[1] == 60
        and ItemText(sum.items) == "50=3/0/0 51=3/0/3 60=6/2/0" and sum.cost == 540)

    -- two of the recipe's own reagents need the same soulbound item: one is owned for the first
    local twice = { Recipe(1, 90, 1, { { 50, 1 }, { 55, 1 } }), Recipe(2, 50, 1, { { 51, 1 }, { 60, 1 } }),
                    Recipe(3, 55, 1, { { 51, 1 }, { 60, 1 } }) }
    plan = Of({ [50] = market(500), [55] = market(120), [51] = market(100) }, { [60] = 1 }, twice)
    T.check("cannot be bought: what another reagent uses is not counted twice", plan.nodes[1].way == "make"
        and plan.nodes[1].offer.make and plan.nodes[2].way == "buy" and plan.nodes[2].offer.make == false)

    plan = PlanOf({ recipes = { Recipe(1, 90, 1, { { 51, 1 }, { 60, 2 } }) }, prices = { [51] = market(100) },
        facts = { [90] = { sell = 2000, bind = 0 }, [60] = BOUND }, stock = { [60] = 2 }, minLeave = 0 })
    T.check("cannot be bought: the recipe's own reagent, the recipe can be added", plan.can
        and plan.nodes[2].way == "bound" and P.Way(plan.nodes[2], { [60] = "buy" }) == "bound"
        and P.Maxes({ { plan = plan, n = 1 } }, {})[60] == nil)
end)

T.section("max: what cannot be bought has none", function()
    local recipes = { Recipe(1, 90, 1, { { 50, 1 } }), Recipe(2, 50, 1, { { 51, 2 } }) }
    local function Of(prices, facts)
        facts[90] = { sell = 1000, bind = 0 }
        return PlanOf({ recipes = recipes, prices = prices, facts = facts, minLeave = 0 }).nodes[1]
    end
    local node = Of({ [51] = market(100) }, { [50] = BOUND })
    T.check("soulbound and made: marked, no max", node.bound == true and node.max == nil and node.way == "make"
        and node.offer.buy == false and node.offer.make, node.max)
    T.eq("soulbound and made: its materials share what it may cost", node.make.parts[1].max, 500)
    node = Of({ [51] = market(100) }, {})
    T.check("no price and made: not marked, a max", node.bound == nil and node.max == 1000 and node.way == "make"
        and node.offer.buy == false and node.offer.make, node.max)

    -- the same one level down: 50 = 1 x 51, made from 2 x 52
    recipes = { recipes[1], Recipe(2, 50, 1, { { 51, 1 } }), Recipe(3, 51, 1, { { 52, 2 } }) }
    local part = Of({ [52] = market(100) }, { [51] = BOUND }).make.parts[1]
    T.check("a soulbound material that is made: marked, no max", part.bound == true and part.max == nil
        and part.make.parts[1].max == 500, part.max)
    part = Of({ [52] = market(100) }, {}).make.parts[1]
    T.check("a material without a price that is made: a max", part.bound == nil and part.max == 1000)

    node = PlanOf({ recipes = { Recipe(1, 90, 1, { { 51, 1 }, { 60, 1 } }) }, prices = { [51] = market(100) },
        facts = { [90] = { sell = 1000, bind = 0 }, [60] = BOUND }, stock = { [60] = 1 }, minLeave = 0 }).nodes[2]
    T.check("soulbound and nobody makes it: marked as well", node.way == "bound" and node.bound == true
        and node.max == nil)
end)

T.section("ways: which one is taken", function()
    local node = { item = 5, way = "make", offer = { buy = true, make = true } }
    T.eq("way: the cheaper one by itself", P.Way(node, {}), "make")
    T.eq("way: the one chosen", P.Way(node, { [5] = "buy" }), "buy")
    T.eq("way: a choice for another item", P.Way(node, { [6] = "buy" }), "make")
    T.eq("way: without choices", P.Way(node), "make")
    node.offer = { buy = true, make = false }
    T.eq("way: the cheaper one is not offered", P.Way(node, { [5] = "make" }), "buy")
    node.offer = { buy = false, make = false }
    T.eq("way: none offered", P.Way(node, { [5] = "buy" }), "make")
    T.eq("way: a material follows the cheaper one", P.Way({ item = 5, way = "make" }, { [5] = "buy" }), "make")
end)

T.section("a material that is itself made", function()
    -- 50 = 1 x 51 (made from 2 x 52 at 100) and 1 x 53 at a vendor's 50; the recipe sells for 1000
    local plan = PlanOf({ recipes = { Recipe(1, 90, 1, { { 50, 1 } }), Recipe(2, 50, 1, { { 51, 1 }, { 53, 1 } }),
            Recipe(3, 51, 1, { { 52, 2 }, { 53, 1 } }, { needs = { "Tanning Rack" } }) },
        facts = Sells(1000), minLeave = 0, prices = { [50] = market(600), [51] = market(400), [52] = market(100),
            [53] = fixed(50) } })
    local inner = plan.nodes[1].make.parts[1]
    T.check("two levels down: its own max and its materials'", inner.way == "make" and inner.max == 950
        and inner.make.parts[1].max == 450 and inner.make.parts[2].vendor and inner.make.parts[2].max == nil, inner.max)
    T.check("two levels down: the maker's station, copied", inner.make.needs[1] == "Tanning Rack" and #inner.make.needs == 1)
    T.eq("two levels down: only what is bought has a max price", MaxText(P.Maxes({ { plan = plan, n = 1 } }, {})), "52=450")
end)

T.section("a maker of two", function()
    local plan, row, priceOf = PlanOf({ recipes = { Recipe(1, 90, 1, { { 50, 1 }, { 52, 1 } }),
        Recipe(2, 50, 2, { { 51, 2 } }) }, facts = Sells(400), minLeave = 0,
        prices = { [51] = market(100), [52] = market(50) } })
    T.eq("yield: a whole batch is two crafts", P.Batch(plan, {}), 2)
    local function SumOf(n, stock)
        return P.Sum({ { plan = plan, n = n, sale = { S = row.S, vendorS = row.vendorS } } }, {}, stock, priceOf)
    end
    -- A 50 costs the 100 of one 51: a craft 150, whether or not another uses the second 50.
    for _, c in ipairs({ { 1, "50=1/2/1", 1, 250 }, { 2, "50=1/2/0", nil, 300 }, { 3, "50=2/4/1", 1, 550 } }) do
        local n, sum = c[1], SumOf(c[1], {})
        T.eq("yield: " .. n .. " crafts, made", MakeText(sum.makes), c[2])
        T.eq("yield: " .. n .. " crafts, left over", sum.leftover[50], c[3])
        T.eq("yield: " .. n .. " crafts, each pays for the units it uses", sum.cost, n * 150)
        T.eq("yield: " .. n .. " crafts, each leaves the same", sum.profit, n * 250)
        T.eq("yield: " .. n .. " crafts, whole crafts of the maker are bought for", sum.stillToBuy, c[4])
        T.eq("yield: " .. n .. " crafts, at max prices each leaves the same", sum.atMax, n * SumOf(1, {}).atMax)
    end
    T.eq("yield: nothing left over of what is owned", next(SumOf(3, { [50] = 16 }).leftover), nil)
    T.eq("yield: owned units change no cost", SumOf(3, { [50] = 16 }).cost, 450)
    local done = { plan = plan, n = 0, sale = { S = row.S, vendorS = row.vendorS } }
    local sum = P.Sum({ done, { plan = { id = 3, out = 91, can = true, nodes = { { item = 60, n = 2, way = "buy", max = 9 } } },
        n = 1, sale = { S = 50, vendorS = 50 } } }, {}, {}, function(itemId) if itemId == 60 then return 7, "market" end end)
    T.check("yield: a finished recipe needs no price and costs nothing", #sum.missing == 0 and sum.cost == 14, sum.cost)
    T.eq("yield: left over once the owned ones are used up", SumOf(3, { [50] = 2 }).leftover[50], 1)
    local pick = { plan = plan, n = 1 }
    T.eq("yield: what one recipe leaves over the next uses", MakeText(P.Walk({ pick, pick }, {}, {}).makes), "50=1/2/0")
end)

T.section("a share that is no whole copper", function()
    -- A 50 costs a third of 100; the reagent table of three crafts is exact, of one it is rounded up once.
    local plan, row, priceOf = PlanOf({ recipes = { Recipe(1, 90, 1, { { 50, 1 } }), Recipe(2, 50, 3, { { 51, 1 } }) },
        facts = Sells(400), minLeave = 0, prices = { [51] = market(100) } })
    local costs = {}
    for n = 1, 6 do costs[n] = P.Sum({ { plan = plan, n = n, sale = { S = row.S, vendorS = row.vendorS } } }, {}, {}, priceOf).cost end
    T.eq("share: rounded up once for all crafts", table.concat(costs, " "), "34 67 100 134 167 200")
    T.eq("share: one craft costs what the list says", costs[1], row.C)
end)

T.section("a max price that rounds to nothing", function()
    -- Under the wanted profit: 100 for a craft that costs 4 x 90 to make, 4 x 95 to buy. The 2-copper
    -- thread of the maker would have to cost less than one.
    local plan, row, priceOf = PlanOf({ recipes = { Recipe(1, 90, 1, { { 50, 4 } }), Recipe(2, 50, 1, { { 51, 1 }, { 52, 1 } }) },
        facts = Sells(100), minLeave = 0, prices = { [50] = market(95), [51] = market(88), [52] = market(2) } })
    T.check("tiny max: under the wanted profit, and making is cheaper", row.group == "falls" and row.choices[1].how == "make")
    T.eq("tiny max: the plan gets it the way the list counts", P.Way(plan.nodes[1], {}), "make")
    T.eq("tiny max: so both cost the same", P.Sum({ { plan = plan, n = 1, sale = { S = row.S, vendorS = row.vendorS } } },
        {}, {}, priceOf).cost, row.C)
    T.eq("tiny max: no max prices to promise, so not to be added", plan.can, false)
end)

T.section("whose the units are", function()
    local part = { item = 51, n = 2, way = "buy", max = 100 }
    local function Using(n)
        return { plan = { nodes = { { item = 50, n = 1, way = "make", make = { id = 7, q = 1, parts = { part } } } } }, n = n }
    end
    local uses = P.Walk({ Using(4), Using(3) }, {}, { [50] = 5 }).uses
    T.eq("uses: all a recipe needs, those to make included", uses[50][1] .. " " .. uses[50][2], "4 3")
    T.eq("uses: of the materials what is still to make takes", tostring(uses[51][1]) .. " " .. uses[51][2], "nil 4")
end)

T.section("one item made in two manners", function()
    -- Two recipes each use one 50, which makers give two at a time.
    local function Using(id, makerId, part)
        return { plan = { id = id, out = 90 + id, can = true, nodes = { { item = 50, n = 1, way = "make",
            offer = { buy = false, make = true }, make = { id = makerId, q = 2, parts = { part } } } } }, n = 1,
            sale = { S = 1000, vendorS = 1000 } }
    end
    local bought = { item = 51, n = 1, way = "buy", max = 100 }
    local walk = P.Walk({ Using(1, 7, bought), Using(2, 8, bought) }, {}, {})
    T.check("two makers: what one leaves over is not taken for the other's", MakeText(walk.makes) == "50=2/4/2"
        and walk.items[51].buy == 2, MakeText(walk.makes))

    -- The same maker, its material bought for one recipe and made for the other. With one 50
    -- owned the first recipe crafts nothing, so the second does, from what it uses.
    local made = { item = 51, n = 1, way = "make", make = { id = 9, q = 1, parts = { { item = 52, n = 3, way = "buy",
        max = 30 } } } }
    local picks = { Using(1, 7, bought), Using(2, 7, made) }
    local prices = { [51] = 80, [52] = 20 }
    local function PriceOf(itemId) return prices[itemId], "market" end
    local sum = P.Sum(picks, {}, { [50] = 1 }, PriceOf)
    -- each uses half a craft of the maker: of 1 x 80, and of 3 x 20
    T.check("one maker, two materials: each pays for its own, whole crafts are bought for", sum.cost == 70 and sum.stillToBuy == 60,
        tostring(sum.cost) .. " " .. tostring(sum.stillToBuy))
    prices[52] = nil
    sum = P.Sum(picks, {}, { [50] = 1 }, PriceOf)
    T.check("one maker, two materials: a price missing from either is missing", sum.missing[1] == 52 and sum.cost == nil)
end)

---------------------------------------------------------------------------
-- Sums that are not known
---------------------------------------------------------------------------
T.section("sums: nothing made up", function()
    local MONEY = { "sale", "unsold", "cost", "profit", "unsoldProfit", "stillToBuy", "atMax" }
    local function NoMoney(sum)
        for _, field in ipairs(MONEY) do if sum[field] ~= nil then return false end end
        return true
    end
    local picks = { Pick(ROWS[10572], 50, World.STOCK) }
    local function Without(itemId)
        return function(id) if id ~= itemId then return PRICE_OF(id) end end
    end
    local sum = P.Sum(picks, {}, World.STOCK, Without(8171))
    T.check("missing price: no money figure at all", NoMoney(sum) and #sum.missing == 1 and sum.missing[1] == 8171)
    T.eq("missing price: the counts stay", ItemText(sum.items),
        "4304=800/103/697 8150=100/18/82 8153=100/0/100 8171=100/0/100 8172=100/0/0")
    T.check("missing price: also of what the stock covers", NoMoney(P.Sum(picks, {}, { [8153] = 1000 }, Without(8153))))
    T.check("missing price: of a way not taken it does not count", P.Sum(picks, { [8172] = "buy" }, World.STOCK,
        Without(8171)).cost == 381800)
    sum = P.Sum({ picks[1], { plan = picks[1].plan, n = 1 } }, {}, World.STOCK, PRICE_OF)
    T.check("no sale: no money figure", NoMoney(sum) and #sum.missing == 0 and sum.items[4304].need == 816)

    -- in auction mode: what a sale gives, and what is left when it does not sell
    local _, rows = World.judge({ mode = "auction", sales = { [8212] = market(20000) } })
    sum = P.Sum({ Pick(rows[10572], 50, World.STOCK) }, {}, World.STOCK, PRICE_OF)
    T.check("auction: sold and unsold", sum.sale == 950000 and sum.profit == 582500 and sum.unsold == 579250
        and sum.unsoldProfit == 211750, sum.profit)

    -- a plan without a max: the sum stands, but not at max prices
    local plan, row, priceOf = PlanOf({ recipes = { Recipe(1, 90, 1, { { 51, 1 } }) }, facts = Sells(300),
        minLeave = 300, prices = { [51] = market(100) } })
    sum = P.Sum({ { plan = plan, n = 2, sale = { S = row.S, vendorS = row.vendorS } } }, {}, {}, priceOf)
    T.check("no max: nothing at max prices", sum.profit == 400 and sum.atMax == nil)
    -- the day's price decides what is a vendor's: a max is only for the auction house
    sum = P.Sum(picks, {}, {}, function(id) if id == 8153 then return 30, "fixed" end return PRICE_OF(id) end)
    T.eq("at max prices: a vendor's price as it is", sum.atMax, 50250 + 100 * 40 - 100 * 30)
    -- a third value of the price function is left alone
    sum = P.Sum(picks, {}, World.STOCK, function(id) local p, kind = PRICE_OF(id); return p, kind, { old = true } end)
    T.eq("price function: a third value changes nothing", sum.cost, 367500)
end)

---------------------------------------------------------------------------
-- Same, Fits
---------------------------------------------------------------------------
T.section("same plan", function()
    local plan = P.Build(ROWS[10572], World.STOCK)
    local function Changed(change)
        local copy = Saved(plan)
        change(copy)
        return P.Same(plan, copy) or P.Same(copy, plan)
    end
    T.check("same: written and read again", P.Same(plan, Saved(plan)) and Differs(plan, Saved(plan)) == nil)
    T.check("same: worked out again", P.Same(plan, P.Build(ROWS[10572], World.STOCK)))
    local turned = Saved(plan)
    turned.nodes[3].way = "buy"
    T.check("same: the cheaper way of a reagent may change", P.Same(plan, turned) and P.Same(turned, plan))
    T.check("same: not with another max", not Changed(function(p) p.nodes[1].max = 505 end)
        and not Changed(function(p) p.nodes[1].max = nil end)
        and not Changed(function(p) p.nodes[3].make.parts[1].max = 816 end))
    T.check("same: not with another offer", not Changed(function(p) p.nodes[3].offer.make = false end)
        and not Changed(function(p) p.can = false end))
    T.check("same: not with another maker", not Changed(function(p) p.nodes[3].make.id = 1 end)
        and not Changed(function(p) p.nodes[3].make.q = 2 end)
        and not Changed(function(p) p.nodes[3].make.needs = { "Anvil" } end))
    T.check("same: not with a material got another way", not Changed(function(p) p.nodes[3].make.parts[1].way = "make" end))
    T.check("same: not with a vendor's price", not Changed(function(p) p.nodes[1].vendor = true end))
    T.check("same: not with other reagents", not Changed(function(p) p.nodes[1], p.nodes[2] = p.nodes[2], p.nodes[1] end)
        and not Changed(function(p) p.nodes[1].n = 15 end) and not Changed(function(p) p.nodes[3] = nil end))
    T.check("same: no plan is like none", not P.Same(plan, nil) and not P.Same(nil, plan) and not P.Same(nil, nil))
end)

T.section("plan and recipe", function()
    local plan = P.Build(ROWS[10572], World.STOCK)
    T.check("fits: its own recipe", P.Fits(plan, World.LEGGINGS) and P.Fits(Saved(plan), World.LEGGINGS))
    T.check("fits: not another count, item, order or length",
        not P.Fits(plan, Recipe(10572, 8212, 1, { { 4304, 15 }, { 8153, 2 }, { 8172, 2 } }))
        and not P.Fits(plan, Recipe(10572, 8212, 1, { { 4305, 16 }, { 8153, 2 }, { 8172, 2 } }))
        and not P.Fits(plan, Recipe(10572, 8212, 1, { { 8153, 2 }, { 4304, 16 }, { 8172, 2 } }))
        and not P.Fits(plan, Recipe(10572, 8212, 1, { { 4304, 16 }, { 8153, 2 } }))
        and not P.Fits(plan, Recipe(10572, 8212, 1, { { 4304, 16 }, { 8153, 2 }, { 8172, 2 }, { 8150, 1 } })))
    T.check("fits: no recipe, no reagents", not P.Fits(plan, nil) and not P.Fits(plan, { id = 10572 }))

    -- with the game's recipes at hand the makers count too
    local function With(...)
        local recipes = { [10482] = World.HIDE }
        for _, recipe in ipairs({ ... }) do recipes[recipe.id] = recipe end
        return function(id) return recipes[id] end
    end
    T.check("fits: its own makers", P.Fits(plan, World.LEGGINGS, With()) and P.Fits(Saved(plan), World.LEGGINGS, With()))
    T.check("fits: its own reagents still count", not P.Fits(plan, World.VEST, With()))
    local dearer = With(Recipe(10482, 8172, 1, { { 8171, 3 }, { 8150, 1 } }))
    T.eq("fits: not when the maker takes more", P.Fits(plan, World.LEGGINGS, dearer), false)
    T.eq("fits: without the recipes the makers are not looked at", P.Fits(plan, World.LEGGINGS), true)
    T.eq("fits: not when the maker yields more", P.Fits(plan, World.LEGGINGS,
        With(Recipe(10482, 8172, 2, { { 8171, 1 }, { 8150, 1 } }))), false)
    T.eq("fits: not when the maker is gone", P.Fits(plan, World.LEGGINGS, function() end), false)
    local function Hide(extra) return With(Recipe(10482, 8172, 1, { { 8171, 1 }, { 8150, 1 } }, extra)) end
    T.eq("fits: the maker as it was", P.Fits(plan, World.LEGGINGS, Hide()), true)
    T.eq("fits: not when the maker has a cooldown now", P.Fits(plan, World.LEGGINGS, Hide({ cooldown = true })), false)
    T.eq("fits: not when the maker cannot be read any more", P.Fits(plan, World.LEGGINGS, Hide({ odd = "no count" })), false)
    T.eq("fits: not when he unlearned the maker", P.Fits(plan, World.LEGGINGS, Hide({ learned = false })), false)
    T.eq("fits: a saved book does not say who learned it", P.Fits(plan, World.LEGGINGS, function()
        return { id = 10482, output = 8172, qmin = 1, reagents = World.HIDE.reagents } end), true)
    T.eq("fits: without the recipes a cooldown is not looked at", P.Fits(plan, World.LEGGINGS, nil), true)
    local bought = Saved(plan)
    bought.nodes[3].way = "buy"
    T.eq("fits: a cooldown counts also while it is bought", P.Fits(bought, World.LEGGINGS, Hide({ cooldown = true })), false)
    local _, today = World.judge({ recipes = { Hide({ cooldown = true })(10482) } })
    T.eq("fits: the plan of now, only bought, does", P.Fits(P.Build(today[10572], World.STOCK), World.LEGGINGS,
        Hide({ cooldown = true })), true)
    T.eq("fits: the maker of a way not taken counts too", P.Fits(bought, World.LEGGINGS, dearer), false)

    local top, mid, low = Recipe(1, 90, 1, { { 50, 1 } }), Recipe(2, 50, 1, { { 51, 1 } }), Recipe(3, 51, 1, { { 52, 2 } })
    local deep = PlanOf({ recipes = { top, mid, low }, facts = { [90] = { sell = 1000, bind = 0 } }, minLeave = 0,
        prices = { [50] = market(600), [51] = market(400), [52] = market(100) } })
    T.eq("fits: two levels down", P.Fits(deep, top, With(mid, low)), true)
    T.eq("fits: not when the lower maker changed", P.Fits(deep, top, With(mid, Recipe(3, 51, 1, { { 52, 3 } }))), false)
    T.eq("fits: not when the lower maker is gone", P.Fits(deep, top, With(mid)), false)
    T.eq("fits: not when the lower maker has a cooldown", P.Fits(deep, top,
        With(mid, Recipe(3, 51, 1, { { 52, 2 } }, { cooldown = true }))), false)

    -- a recipe whose saved book cannot be read now: `false` and whose book it is
    local function Unread(id, name, ...)
        local known = With(...)
        return function(other) if other == id then return false, name end return known(other) end
    end
    local function Why(...)
        local fits, reason, name = P.Fits(...)
        return tostring(fits) .. " " .. tostring(reason) .. " " .. tostring(name)
    end
    T.eq("fits: nothing to say", Why(plan, World.LEGGINGS, With()), "true nil nil")
    T.eq("fits: a maker changed", Why(plan, World.LEGGINGS, dearer), "false changed nil")
    T.eq("fits: a maker gone", Why(plan, World.LEGGINGS, function() end), "false changed nil")
    T.eq("fits: a maker not read", Why(plan, World.LEGGINGS, Unread(10482, "Tailoring")), "false unread Tailoring")
    T.eq("fits: a lower maker not read", Why(deep, top, Unread(3, "Mining", mid)), "false unread Mining")
    T.eq("fits: a maker not read, the recipe changed", Why(plan, World.VEST, Unread(10482, "Tailoring")), "false changed nil")
    T.eq("fits: ... with the change after it", Why(plan, Recipe(10572, 8212, 1,
        { { 4304, 16 }, { 8153, 2 }, { 8172, 3 } }), Unread(10482, "Tailoring")), "false changed nil")
    T.eq("fits: the recipe itself not read", Why(plan, false, Unread(10572, "Leatherworking")), "false unread Leatherworking")
    local two = PlanOf({ recipes = { Recipe(1, 90, 1, { { 50, 1 }, { 51, 1 } }), Recipe(2, 50, 1, { { 52, 1 } }),
        Recipe(3, 51, 1, { { 52, 2 } }) }, facts = { [90] = { sell = 1000, bind = 0 } }, minLeave = 0,
        prices = { [50] = market(600), [51] = market(400), [52] = market(100) } })
    T.eq("fits: one maker not read, the next one gone", Why(two, Recipe(1, 90, 1, { { 50, 1 }, { 51, 1 } }),
        Unread(2, "Mining")), "false changed nil")
end)

---------------------------------------------------------------------------
-- Random worlds
---------------------------------------------------------------------------
-- The same numbers on every machine.
local seed = 20261222
local function Random(from, to)
    seed = seed * 16807 % 2147483647
    return from + seed % (to - from + 1)
end

-- Items 1 to 9 are reagents (some from a vendor, some without a price, some
-- soulbound), 1 to 5 can be made from later ones, up to two makers each, of which a few
-- have a cooldown or were read wrong; 21 to 23
-- are sold. One world in six has prices of many gold; `top` sets the highest price,
-- `most` the highest yield and count.
local function RandomWorld(top, most)
    top = top or Random(1, 6) == 1 and 3000000 or 900
    local prices, facts, recipes, stock, judge = {}, {}, {}, {}, {}
    for item = 1, 9 do
        local kind = Random(1, 20)
        prices[item] = kind <= 12 and market(Random(1, top)) or kind <= 17 and fixed(Random(1, top)) or false
        facts[item] = { sell = Random(0, 20), bind = kind == 20 and 1 or 0 }
        if Random(1, 3) == 1 then stock[item] = Random(1, 30) end
    end
    local id = 0
    local function Add(output, from, yield)
        local reagents, seen = {}, {}
        for _ = 1, Random(1, 3) do
            local item = Random(from, 9)
            if not seen[item] then
                seen[item] = true
                reagents[#reagents + 1] = { item, Random(1, most or 6) }
            end
        end
        id = id + 1
        recipes[id] = Recipe(id, output, yield, reagents)
        return id
    end
    for item = 1, 5 do
        for _ = 1, Random(0, 2) do
            local maker, kind = recipes[Add(item, item + 1, Random(1, most or 3))], Random(1, 12)
            if kind == 1 then maker.cooldown = true elseif kind == 2 then maker.odd = "no count" end
        end
    end
    for item = 21, 23 do
        facts[item] = { sell = Random(200, 10 * top), bind = 0 }
        judge[#judge + 1] = Add(item, 1, 1)
    end
    local _, rows, ctx = World.judge({ recipes = recipes, prices = prices, facts = facts, stock = stock,
        judge = judge, minLeave = Random(0, 1) * Random(0, 1000) })
    return rows, ctx, judge
end

-- Copper left over the wanted profit when `n` crafts of a pick are made with every unit
-- at its max (a vendor's price, a soulbound unit at its value); nil when one has no max.
local function LeftAtMax(pick, ways, maxes, ctx, priceOf)
    local cost, walk = 0, P.Walk({ pick }, ways, {})
    for itemId, item in pairs(walk.items) do
        local price, kind = priceOf(itemId)
        local units = item.buy
        if kind == "bound" and not walk.makes[itemId] then units = item.need end
        if units > 0 then
            if kind == "market" then price = maxes[itemId] and maxes[itemId].max end
            if not price then return nil end
            cost = cost + units * price
        end
    end
    return pick.n * (pick.sale.S - ctx.minLeave) - cost
end

-- Every mix of the ways a plan offers.
local function EachMix(plan, visit)
    local free, seen = {}, {}
    for _, node in ipairs(plan.nodes) do
        if node.offer.buy and node.offer.make and not seen[node.item] then
            seen[node.item] = true
            free[#free + 1] = node.item
        end
    end
    for mask = 0, 2 ^ #free - 1 do
        local ways = {}
        for bit, item in ipairs(free) do
            ways[item] = math.floor(mask / 2 ^ (bit - 1)) % 2 == 1 and "make" or "buy"
        end
        visit(ways)
    end
end

-- Items under the nodes of `item` among the recipes' own reagents, itself included.
local function Under(picks, item)
    local found = { [item] = true }
    local function Go(node)
        found[node.item] = true
        for _, part in ipairs(node.make and node.make.parts or {}) do Go(part) end
    end
    for _, pick in ipairs(picks) do
        for _, node in ipairs(pick.plan.nodes) do if node.item == item then Go(node) end end
    end
    return found
end

local function SameWalk(walk, need)
    for itemId, item in pairs(need.items) do
        local mine = walk.items[itemId]
        if not mine or mine.need ~= item.need or mine.have ~= item.have or mine.buy ~= item.buy then return false end
    end
    for itemId in pairs(walk.items) do if not need.items[itemId] then return false end end
    for itemId, make in pairs(need.makes) do
        local mine = walk.makes[itemId]
        if not mine or mine.crafts ~= make.crafts or mine.leftover ~= make.leftover then return false end
    end
    for itemId in pairs(walk.makes) do if not need.makes[itemId] then return false end end
    return table.concat(walk.short, " ") == table.concat(need.short, " ")
end

T.section("random worlds", function()
    local seen = { rows = 0, otherWay = 0, mixes = 0, orders = 0, switches = 0, unkept = 0, made = 0, soulbound = 0,
        figures = 0, unbuyable = 0, makers = 0 }
    local bad = { walk = 0, cost = 0, batch = 0, promise = 0, noMax = 0, leftover = 0, order = 0, total = 0,
                  moved = 0, short = 0, saved = 0, figure = 0, fits = 0, refused = 0, anyNumber = 0 }
    local function Bad(what, wrong) if wrong then bad[what] = bad[what] + 1 end end

    -- (b) the promise for one recipe, every mix of the ways its plan offers
    local function Broken(pick, ctx, priceOf)
        local broken = 0
        EachMix(pick.plan, function(ways)
            pick.n = P.Batch(pick.plan, ways)
            local left = LeftAtMax(pick, ways, P.Maxes({ pick }, ways), ctx, priceOf)
            if left and left < 0 then broken = broken + 1 end
        end)
        return broken
    end

    for _ = 1, 6000 do
        local rows, ctx, judge = RandomWorld()
        local priceOf, good = World.priceOf(ctx), {}
        for _, id in ipairs(judge) do
            local row = rows[id]
            local pick = Pick(row, 1, ctx.stock)
            local plan = pick.plan
            Bad("fits", plan and not P.Fits(plan, row.recipe, function(id) return ctx.recipes[id] end))
            -- and no longer once one of its makers can make nothing
            local function Refused(nodes)
                for _, node in ipairs(nodes) do
                    if node.make then
                        seen.makers = seen.makers + 1
                        local out = setmetatable({ [seen.makers % 2 == 0 and "cooldown" or "odd"] = true },
                            { __index = ctx.recipes[node.make.id] })
                        Bad("refused", P.Fits(plan, row.recipe, function(id)
                            return id == node.make.id and out or ctx.recipes[id] end))
                        Refused(node.make.parts)
                    end
                end
            end
            Refused(plan and plan.nodes or {})
            if row.group == "earns" or row.group == "falls" then
                seen.rows = seen.rows + 1
                Bad("saved", not P.Same(plan, Saved(plan)))
                local figures = {}   -- the engine's own: payAll of a bought reagent, orBuy of a made one
                for _, item in ipairs(row.items) do figures[item.itemId .. "buy"] = item.payAll end
                for _, made in ipairs(row.made) do figures[made.itemId .. "make"] = made.orBuy end
                for _, node in ipairs(plan.nodes) do
                    local figure = figures[node.item .. node.way]
                    if ctx.bound(ctx.facts(node.item)) then
                        seen.unbuyable = seen.unbuyable + 1
                        Bad("figure", node.max ~= nil or figure ~= nil or not node.bound)
                    elseif node.bound then
                        Bad("figure", true)
                    elseif figure then
                        seen.figures = seen.figures + 1
                        Bad("figure", (node.max or 0) ~= figure)
                    end
                end
                local cheaper = true
                for _, node in ipairs(plan.nodes) do cheaper = cheaper and P.Way(node, {}) == node.way end
                if cheaper then   -- (a) the engine's own counts and cost
                    for _, n in ipairs({ row.batch, 7 }) do
                        for _, stock in ipairs({ {}, ctx.stock }) do
                            pick.n = n
                            Bad("walk", not SameWalk(P.Walk({ pick }, {}, stock), E.RowTotals(row, n, stock)))
                        end
                    end
                    Bad("batch", P.Batch(plan, {}) ~= row.batch)
                    for _, n in ipairs({ row.batch, 1, 2, 3, 7 }) do
                        pick.n = n
                        Bad("cost", P.Sum({ pick }, {}, ctx.stock, priceOf).cost ~= math.ceil(n * (row.F_b + row.M_b) / row.batch))
                    end
                else
                    seen.otherWay = seen.otherWay + 1
                end
            end
            if plan.can then
                good[#good + 1] = pick
                EachMix(plan, function(ways)
                    seen.mixes = seen.mixes + 1
                    pick.n = P.Batch(plan, ways)
                    local left = LeftAtMax(pick, ways, P.Maxes({ pick }, ways), ctx, priceOf)
                    Bad("noMax", left == nil)
                    Bad("promise", left ~= nil and left < 0)
                    Bad("leftover", next(P.Sum({ pick }, ways, {}, priceOf).leftover) ~= nil)
                    for n = 1, 3 do   -- any number of crafts, not only whole batches
                        pick.n = n
                        Bad("anyNumber", P.Sum({ pick }, ways, ctx.stock, priceOf).atMax < n * ctx.minLeave)
                    end
                end)
                -- a way that is offered can be taken for a whole batch: what cannot be bought is there
                for _, node in ipairs(plan.nodes) do
                    if node.offer.make then
                        local ways = { [node.item] = "make" }
                        pick.n = P.Batch(plan, ways)
                        local under = Under({ pick }, node.item)
                        seen.made = seen.made + 1
                        for itemId in pairs(under) do
                            if ctx.bound(ctx.facts(itemId)) then seen.soulbound = seen.soulbound + 1 end
                        end
                        for _, itemId in ipairs(P.Walk({ pick }, ways, ctx.stock).short) do
                            Bad("short", under[itemId])
                        end
                    end
                end
            end
            -- the same with every way there is taken for offered: the test must see it fail
            local open = Pick(row, 1, ctx.stock)
            for i, node in ipairs(open.plan.nodes) do
                local ways = row.choices[i].ways or {}
                node.offer = { buy = ways.buy ~= nil, make = ways.make ~= nil }
            end
            if row.group == "earns" or row.group == "falls" then
                seen.unkept = seen.unkept + Broken(open, ctx, priceOf)
            end
        end

        if #good >= 2 then   -- (c) an order: the lowest max of all counts for each
            local ways = {}
            for item = 1, 5 do ways[item] = Random(1, 2) == 1 and "make" or "buy" end
            local wanted = 0
            for _, pick in ipairs(good) do
                pick.n = P.Batch(pick.plan, ways) * Random(1, 3)
                wanted = wanted + pick.n * ctx.minLeave
            end
            local maxes = P.Maxes(good, ways)
            seen.orders = seen.orders + 1
            for _, pick in ipairs(good) do
                local left = LeftAtMax(pick, ways, maxes, ctx, priceOf)
                Bad("order", left == nil or left < 0)
            end
            local sum = P.Sum(good, ways, ctx.stock, priceOf)
            Bad("total", sum.atMax == nil or sum.atMax < wanted)

            for item = 1, 5 do   -- (d) a switch moves no max of what is used only elsewhere
                local under = Under(good, item)
                local before, after = {}, {}
                for key, way in pairs(ways) do before[key], after[key] = way, way end
                before[item], after[item] = "buy", "make"
                local a, b = P.Maxes(good, before), P.Maxes(good, after)
                seen.switches = seen.switches + 1
                for other = 1, 9 do
                    if not under[other] then Bad("moved", Differs(a[other], b[other]) ~= nil) end
                end
            end
        end
    end

    local function None(name, what) T.eq("random: " .. name, bad[what], 0) end
    None("a plan of today fits the recipes of today", "fits")
    None("no plan fits a maker on a cooldown or read wrong", "refused")
    T.check("random: enough makers were tried", seen.makers > 5000, seen.makers)
    None("a reagent's max is the engine's", "figure")
    None("needs, owned and bought units are the engine's", "walk")
    None("any number of crafts costs that many times what the engine says", "cost")
    None("... and leaves the wanted profit at the max prices", "anyNumber")
    None("the batch is the engine's", "batch")
    None("a craft leaves the wanted profit at the max prices, whichever offered ways", "promise")
    None("everything to buy at the auction house has a max", "noMax")
    None("whole batches leave nothing over", "leftover")
    None("the same for every recipe of an order", "order")
    None("and for the order's own sum", "total")
    None("a switch moves no max of an item used only elsewhere", "moved")
    None("making is offered only with enough of what cannot be bought", "short")
    None("a plan is the same after it was saved", "saved")
    T.check("random: ways that are not offered would break it", seen.unkept > 100, seen.unkept)
    T.check("random: enough was tried", seen.rows > 5000 and seen.mixes > 5000 and seen.orders > 1000
        and seen.made > 1000 and seen.soulbound > 100 and seen.figures > 5000 and seen.unbuyable > 100, seen.rows .. " recipes, " .. seen.mixes .. " mixes, "
        .. seen.orders .. " orders, " .. seen.made .. " made, " .. seen.soulbound .. " soulbound")
    T.check("random: the cheaper way is rarely not offered", seen.otherWay * 100 < seen.rows,
        seen.otherWay .. " of " .. seen.rows)
    print(string.format("      %d recipes (%d left out of the comparison with the engine), %d mixes of ways, "
        .. "%d orders, %d switches; %d mixes fail when every way counts as offered", seen.rows, seen.otherWay,
        seen.mixes, seen.orders, seen.switches, seen.unkept))
end)

---------------------------------------------------------------------------
-- Very large prices, against exact arithmetic
---------------------------------------------------------------------------
-- Whole numbers of any length: digits in base 10^7, the lowest first.
local BASE = 10000000
local function Big(n)
    local out = {}
    repeat
        out[#out + 1] = n % BASE
        n = math.floor(n / BASE)
    until n == 0
    return out
end
local function Trim(a)
    while #a > 1 and a[#a] == 0 do a[#a] = nil end
    return a
end
local function BigAdd(a, b, sign)   -- a + b, or a - b with sign -1 (a not below b)
    local out, carry = {}, 0
    for i = 1, math.max(#a, #b) + 1 do
        local digit = (a[i] or 0) + (sign or 1) * (b[i] or 0) + carry
        carry = math.floor(digit / BASE)
        out[i] = digit - carry * BASE
    end
    assert(carry == 0, "below zero")
    return Trim(out)
end
local function BigMul(a, b)
    local out = {}
    for i = 1, #a + #b do out[i] = 0 end
    for i = 1, #a do
        local carry = 0
        for j = 1, #b do
            local digit = out[i + j - 1] + a[i] * b[j] + carry
            carry = math.floor(digit / BASE)
            out[i + j - 1] = digit - carry * BASE
        end
        out[i + #b] = carry
    end
    return Trim(out)
end
local function NotAbove(a, b)
    if #a ~= #b then return #a < #b end
    for i = #a, 1, -1 do if a[i] ~= b[i] then return a[i] < b[i] end end
    return true
end
-- Fractions of them, never reduced.
local function Exact(n) return { n = Big(n), d = Big(1) } end
local function Plus(a, b, sign)
    return { n = BigAdd(BigMul(a.n, b.d), BigMul(b.n, a.d), sign), d = BigMul(a.d, b.d) }
end
local function Times(a, b) return { n = BigMul(a.n, b.n), d = BigMul(a.d, b.d) } end
local function Over(a, b) return { n = BigMul(a.n, b.d), d = BigMul(a.d, b.n) } end
local function IsZero(a) return #a.n == 1 and a.n[1] == 0 end
local function AtMost(copper, a) return NotAbove(BigMul(Big(copper), a.d), a.n) end

T.section("exact arithmetic of this test", function()
    local x = BigMul(Big(123456789012345), Big(987654321098765))   -- 121932631137021071359549253925
    T.eq("exact: a product of thirty digits", table.concat({ x[5], x[4], x[3], x[2], x[1] }, " "),
        "12 1932631 1370210 7135954 9253925")
    T.check("exact: added, taken away, compared", NotAbove(BigAdd(x, Big(1), -1), x)
        and not NotAbove(BigAdd(x, Big(1)), x) and NotAbove(BigAdd(BigAdd(x, Big(1)), Big(1), -1), x))
    local third = Over(Exact(1), Exact(3))
    T.check("exact: fractions", AtMost(2, Plus(Times(third, Exact(5)), third)) and AtMost(1, Over(Exact(5), Exact(3)))
        and not AtMost(2, Over(Exact(5), Exact(3))) and IsZero(Plus(third, third, -1)))
end)

T.section("a figure a hair under a whole copper", function()
    -- 50 is made from one 51 and seven 52. The sale times the price of 51 is one short of a
    -- multiple of what the two cost, so the exact figure of 51 is 77873118.999999998, and a
    -- plain division gives 77873119.
    local prices, sale = { [51] = market(78245586), [52] = market(63421693) }, 519711657
    local making = 78245586 + 7 * 63421693
    T.check("a hair under: the exact figure is below the next copper", NotAbove(BigAdd(BigMul(Big(sale), Big(78245586)),
        Big(1)), BigMul(Big(77873119), Big(making))) and sale * 78245586 / making == 77873119)
    for name, price in pairs({ made = false, bought = market(500000000) }) do
        prices[50] = price
        local node = PlanOf({ recipes = { Recipe(1, 90, 1, { { 50, 1 } }), Recipe(2, 50, 1, { { 51, 1 }, { 52, 7 } }) },
            facts = Sells(sale), minLeave = 0, prices = prices }).nodes[1]
        T.check("a hair under, " .. name .. ": not rounded up", node.way == (price and "buy" or "make")
            and (node.make.parts[1].max == 77873118 or node.make.parts[1].max == 77873117), node.make.parts[1].max)
    end
end)

T.section("very large prices", function()
    local seen = { max = 0, low = 0, vendor = 0 }
    local above, farBelow, unkept = 0, 0, 0

    -- What one unit costs at vendors and at the auction house, worked out from the prices alone.
    local function CostOf(node, way, priceOf)
        if way == "make" then
            local fixedPart, marketPart = Exact(0), Exact(0)
            for _, part in ipairs(node.make.parts) do
                local f, m = CostOf(part, part.way, priceOf)
                fixedPart = Plus(fixedPart, Times(f, Exact(part.n)))
                marketPart = Plus(marketPart, Times(m, Exact(part.n)))
            end
            return Over(fixedPart, Exact(node.make.q)), Over(marketPart, Exact(node.make.q))
        end
        local price, kind = priceOf(node.item)
        if kind == "market" then return Exact(0), Exact(price) end
        return Exact(price), Exact(0)
    end
    local function Check(node, limit)
        if not node.max then return end
        seen.max = seen.max + 1
        if not AtMost(node.max, limit) then above = above + 1 end
        if AtMost(node.max + 1, limit) then seen.low = seen.low + 1 end
        if AtMost(node.max + 2, limit) then farBelow = farBelow + 1 end
    end
    local function CheckParts(making, share, priceOf)
        for _, part in ipairs(making.parts) do
            local f, m = CostOf(part, part.way, priceOf)
            Check(part, Plus(f, Times(share, m)))
            if part.way == "make" then CheckParts(part.make, share, priceOf) end
        end
    end

    -- Up to 9,000 gold a unit, up to eleven made or used at a time.
    for _ = 1, 500 do
        local rows, ctx, judge = RandomWorld(90000000, 11)
        local priceOf = World.priceOf(ctx)
        for _, id in ipairs(judge) do
            local row = rows[id]
            if row.group == "earns" or row.group == "falls" then
                local pick = Pick(row, 1, ctx.stock)
                local plan = pick.plan
                local fixedPart, marketPart = Exact(0), Exact(0)
                for _, node in ipairs(plan.nodes) do
                    local f, m = CostOf(node, node.way, priceOf)
                    fixedPart = Plus(fixedPart, Times(f, Exact(node.n)))
                    marketPart = Plus(marketPart, Times(m, Exact(node.n)))
                end
                local share = IsZero(marketPart) and Exact(1)
                    or Over(Plus(Exact(row.S - ctx.minLeave), fixedPart, -1), marketPart)
                for _, node in ipairs(plan.nodes) do
                    local f, m = CostOf(node, node.way, priceOf)
                    local limit = Plus(f, Times(share, m))
                    Check(node, limit)
                    if node.vendor and node.offer.buy then
                        seen.vendor = seen.vendor + 1
                        if not AtMost(priceOf(node.item), limit) then above = above + 1 end
                    end
                    if node.offer.make then
                        local makeFixed, makeMarket = CostOf(node, "make", priceOf)
                        local room = Plus(limit, makeFixed, -1)   -- raises when vendors alone cost more
                        CheckParts(node.make, IsZero(makeMarket) and Exact(1) or Over(room, makeMarket), priceOf)
                    end
                end
                if plan.can then
                    EachMix(plan, function(ways)
                        pick.n = P.Batch(plan, ways)
                        local left = LeftAtMax(pick, ways, P.Maxes({ pick }, ways), ctx, priceOf)
                        if not left or left < 0 then unkept = unkept + 1 end
                    end)
                end
            end
        end
    end
    T.eq("large prices: no max, and no vendor's price offered, above the exact figure", above, 0)
    T.eq("large prices: none more than a copper below it", farBelow, 0)
    T.eq("large prices: a craft leaves the wanted profit", unkept, 0)
    T.check("large prices: enough was tried", seen.max > 2000 and seen.vendor > 100, seen.max .. ", " .. seen.vendor)
    print(string.format("      %d max prices, %d of them a copper lower than the exact figure", seen.max, seen.low))
end)


T.section("makers", function()
    -- 1 takes 11 (made by 21 with 12, itself made by 22) and 13 (made by 21's twin 23), and 12 again.
    local function Made(item, id, parts, way, offer)
        return { item = item, n = 1, way = way or "make", offer = offer, make = { id = id, q = 1, parts = parts } }
    end
    local both = { buy = true, make = true }
    local plan = { id = 1, out = 2, can = true, nodes = {
        Made(11, 21, { Made(12, 22, { { item = 31, n = 1, way = "buy" } }) }, "make", both),
        Made(13, 23, { { item = 32, n = 1, way = "buy" }, Made(14, 24, {}, "buy") }, "buy", both),
        Made(12, 22, {}, "make", both),
        { item = 33, n = 1, way = "buy", offer = { buy = true, make = false } },
    } }
    local function Ids(list)
        local ids = {}
        for i, recipe in ipairs(list) do ids[i] = recipe.id end
        return table.concat(ids, ",")
    end
    local grey = { [21] = true, [22] = true, [23] = true, [24] = true }
    local function recipeOf(id) return { id = id, toLearn = grey[id] and {} or nil } end
    T.eq("to learn: in the plan's order, each once", Ids(P.ToLearn(plan, nil, recipeOf)), "21,22")
    T.eq("to learn: only of the ways chosen", Ids(P.ToLearn(plan, { [11] = "buy", [13] = "make" }, recipeOf)), "23,22")
    T.eq("to learn: none when all is bought", Ids(P.ToLearn(plan, { [11] = "buy", [12] = "buy" }, recipeOf)), "")
    grey[21] = nil
    T.eq("to learn: a learned maker's own maker counts", Ids(P.ToLearn(plan, nil, recipeOf)), "22")
    T.eq("to learn: a maker nobody can read is none", Ids(P.ToLearn(plan, nil, function(id)
        if id == 21 then return false, "Tailoring" end
    end)), "")
    T.eq("maker ids: every depth, whatever the way", ByItem(P.MakerIds(plan), tostring),
        "21=true 22=true 23=true 24=true")
    T.eq("maker ids: none", next(P.MakerIds({ nodes = { plan.nodes[4] } })), nil)
end)

T.finish()
