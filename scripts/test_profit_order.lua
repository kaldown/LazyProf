-- scripts/test_profit_order.lua
--
-- The shopping order of the profit view: recipes with a number of crafts and the
-- max prices they were added with, kept per character and profession; and that a
-- damaged save, or one of another version, is read without an error.
--
-- Run from the addon root:  lua5.1 scripts/test_profit_order.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")
local T = require("scripts.lib.check").new()
local World = require("scripts.lib.profitworld")

harness.stubWow({ interface = 16001, camelot = true })
local guid = "Player-1-0000AAAA"
_G.UnitGUID = function(unit) return unit == "player" and guid or nil end

local LazyProf = harness.loadLazyProf({ "Core/Constants.lua", "Core/Utils.lua", "Core/Config.lua",
    "Core/CharStore.lua", "Modules/Profit/Plan.lua", "Modules/Profit/Order.lua" })
LazyProf.ProfitEngine = World.engine
local now = 1000
LazyProf.Client = { Now = function() return now end }
local O, P, Store = LazyProf.ProfitOrder, LazyProf.ProfitPlan, LazyProf.CharStore
local Copy = LazyProf.Utils.DeepCopy
local LW = "leatherworking"

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function Fresh() LazyProf.db.global = { characters = {} } end
local function Saved(key) return Store:Profession(key or LW).profitOrder end

-- A plan as P.Build makes it: its own reagents are bought, `made` (optional) is one
-- that can be made from item 900.
local function Plan(id, items, made)
    local plan = { id = id, out = id + 1, can = true, nodes = {} }
    for i, item in ipairs(items) do
        plan.nodes[i] = { item = item, n = 2, way = "buy", max = 100, offer = { buy = true, make = false } }
        if item == made then
            plan.nodes[i].offer.make = true
            plan.nodes[i].make = { id = 70, q = 1, needs = { "Tanning Rack" },
                parts = { { item = 900, n = 3, way = "buy", max = 30 } } }
        end
    end
    return plan
end
local function Pick(id, items, made)
    return { id = id, name = "Recipe " .. id, n = 50, mode = "vendor", plan = Plan(id, items, made) }
end

-- "id x n mode, ..." and "item=way ..."
local function Text(key)
    local out = {}
    for i, pick in ipairs(O:Get(key or LW).picks) do out[i] = pick.id .. "x" .. pick.n .. " " .. pick.mode end
    return table.concat(out, ", ")
end
local function Ways(key)
    local out = {}
    for _, pick in ipairs(O:Get(key or LW).picks) do
        for item, way in pairs(pick.ways) do out[#out + 1] = pick.id .. ":" .. item .. "=" .. way end
    end
    table.sort(out)
    return table.concat(out, " ")
end
local function Two()
    Fresh()
    O:Add(LW, Pick(1, { 11, 12 }, 12), { [11] = "buy", [12] = "make" })
    O:Add(LW, Pick(2, { 12, 13 }, 12), { [12] = "make", [13] = "buy" })
end

---------------------------------------------------------------------------
T.section("adding and counting", function()
    Fresh()
    local order = O:Get(LW)
    T.check("nothing saved: an empty order", type(order.picks) == "table" and #order.picks == 0 and order.version == 1)
    T.eq("reading saves no order", Saved(), nil)
    T.eq("count of nothing", O:Count(LW), 0)
    T.eq("find in nothing", O:Find(LW, 1), nil)

    now = 1234
    T.eq("add", O:Add(LW, Pick(1, { 11, 12 }, 12), { [11] = "buy", [12] = "make" }), true)
    now = 1300
    T.eq("add a second", O:Add(LW, Pick(2, { 12, 13 }, 12), { [12] = "buy", [13] = "buy" }), true)
    T.eq("in the order they were added", Text(), "1x50 vendor, 2x50 vendor")
    T.eq("count", O:Count(LW), 2)
    T.eq("each with the ways it was shown with", Ways(), "1:11=buy 1:12=make 2:12=buy 2:13=buy")
    local pick, index = O:Find(LW, 2)
    T.check("find gives the pick and its place", pick.id == 2 and pick.name == "Recipe 2" and index == 2)
    T.eq("the time it was added", pick.at, 1300)
    T.check("the plan as it was given", P.Same(pick.plan, Plan(2, { 12, 13 }, 12)))
    T.eq("saved under the character's profession", Saved().version, 1)

    T.eq("the same recipe again: refused", O:Add(LW, Pick(1, { 11 }), { [11] = "make" }), false)
    T.check("and nothing changed", O:Count(LW) == 2 and Ways() == "1:11=buy 1:12=make 2:12=buy 2:13=buy")

    local bad = Pick(3, { 11 })
    bad.plan = nil
    T.eq("without a plan: refused", O:Add(LW, bad, {}), false)
    bad = Pick(3, { 11 })
    bad.n = 0
    T.eq("no crafts: refused", O:Add(LW, bad, {}), false)
    bad = Pick(3, { 11 })
    bad.plan.id = 4
    T.eq("another recipe's plan: refused", O:Add(LW, bad, {}), false)
    T.eq("no ways given: added", O:Add(LW, Pick(3, { 11 })), true)
end)

T.section("plans of the profit view", function()
    Fresh()
    local _, rows = World.judge()
    for i, id in ipairs({ 10572, 10544 }) do
        local plan = P.Build(rows[id], World.STOCK)
        T.eq("recipe " .. id .. ": added", O:Add(LW, { id = id, name = "R", n = 50, mode = "vendor", plan = plan },
            { [8172] = "make" }), true)
        T.check("recipe " .. id .. ": reads back as built", P.Same(O:Find(LW, id).plan, plan) and O:Count(LW) == i)
    end
    local order = O:Get(LW)
    T.eq("the lower max of the two", P.Maxes(order.picks, nil)[4304].max, 480)
    local dear = Pick(1, { 11 })
    dear.plan.nodes[1].max = 9000000000   -- 900,000 gold
    T.eq("a max of 900,000 gold", O:Add(LW, dear), true)
end)

-- The plan of recipe 1, whose item 11 is made from 12, 12 from 13 and 13 from 14: as
-- deep as the engine goes, though 14 could be made as well.
local function DeepPlan()
    local recipes, prices = { World.recipe(1, 10, 1, { { 11, 1 } }) }, { [15] = World.market(10) }
    for item = 11, 14 do
        recipes[#recipes + 1] = World.recipe(item + 100, item, 2, { { item + 1, 1 } })
        prices[item] = World.market(1000)
    end
    local _, rows = World.judge({ recipes = recipes, prices = prices, judge = { 1 }, stock = {},
        facts = { [10] = { sell = 5000, bind = 0 } } })
    return P.Build(rows[1], {})
end
-- The making `depth` levels down.
local function MakeAt(plan, depth)
    local make = plan.nodes[1].make
    for _ = 2, depth do make = make.parts[1].make end
    return make
end

T.section("the deepest plan", function()
    Fresh()
    local plan = DeepPlan()
    local lowest = MakeAt(plan, 3).parts[1]
    T.check("fixture: three makes deep, the next is bought", lowest.item == 14 and lowest.way == "buy"
        and lowest.make == nil)
    T.eq("added", O:Add(LW, { id = 1, name = "R", n = 5, mode = "vendor", plan = plan }, { [11] = "make" }), true)
    T.check("reads back as built", P.Same(O:Find(LW, 1).plan, plan))
end)

T.section("number of crafts", function()
    Two()
    T.eq("set", O:SetCount(LW, 1, 30), true)
    T.eq("one craft", O:SetCount(LW, 2, 1), true)
    T.eq("kept", Text(), "1x30 vendor, 2x1 vendor")
    T.eq("9999", O:SetCount(LW, 2, 9999), true)
    for _, n in ipairs({ 0, -1, 10000, 1.5, "5", 0 / 0 }) do
        T.eq("refused: " .. type(n) .. " " .. tostring(n), O:SetCount(LW, 1, n), false)
    end
    T.eq("no number: refused", O:SetCount(LW, 1, nil), false)
    T.eq("a recipe that is not there: refused", O:SetCount(LW, 9, 5), false)
    T.eq("the refused ones changed nothing", Text(), "1x30 vendor, 2x9999 vendor")
    T.eq("the max prices stand", O:Find(LW, 1).plan.nodes[1].max, 100)
end)

T.section("counting crafts", function()
    Two()
    T.eq("added: nothing made yet", O:Find(LW, 1).made, 0)
    O:SetCount(LW, 1, 2)
    local key, pick = O:CountCraft(1)
    T.check("one craft", key == LW and pick.n == 1 and pick.made == 1)
    T.check("saved", Saved().picks[1].n == 1 and Saved().picks[1].made == 1)
    pick.n, pick.made, pick.plan.nodes[1].max = 7, 7, 1
    pick = O:Find(LW, 1)
    T.check("what it gives is a copy", pick.n == 1 and pick.made == 1 and pick.plan.nodes[1].max == 100)
    T.eq("the other recipe is as it was", O:Find(LW, 2).n .. " " .. O:Find(LW, 2).made, "50 0")
    T.eq("two recipes left", O:Left(LW), 2)
    O:CountCraft(1)
    O:CountCraft(1)                       -- one past the end
    pick = O:Find(LW, 1)
    T.check("finished, and it goes on counting what was made", pick.n == 0 and pick.made == 3)
    T.eq("recipes left", O:Left(LW), 1)
    T.eq("recipes in the order", O:Count(LW), 2)
    local before = Saved()
    T.eq("a recipe in no order", O:CountCraft(99), nil)
    T.eq("... and nothing is written", Saved(), before)
    T.check("his way of a finished one leaves made alone", O:SetWay(LW, 1, 12, "buy")
        and O:Find(LW, 1).made == 3 and O:Find(LW, 1).n == 0)
    T.eq("no crafts cannot be set, finished or not", O:SetCount(LW, 1, 0), false)
    O:SetCount(LW, 1, 10)
    pick = O:Find(LW, 1)
    T.check("a new number is what is left; made stays", pick.n == 10 and pick.made == 3)
    O:Update(LW, 1, Plan(1, { 11, 12 }, 12), "auction")
    T.eq("new max prices leave made alone", O:Find(LW, 1).made, 3)
    O:Remove(LW, 1)
    O:Add(LW, Pick(1, { 11 }))
    T.eq("removed and added again: from nothing", O:Find(LW, 1).made, 0)

    pick = Pick(3, { 11 })
    pick.made = 5
    T.check("a number made handed to Add is not taken", O:Add(LW, pick) and O:Find(LW, 3).made == 0)
    pick = Pick(4, { 11 })
    pick.n, pick.made = 0, 5
    T.eq("no crafts to do: refused, whatever was made", O:Add(LW, pick), false)
end)

T.section("counting crafts: which order", function()
    Two()
    O:Add("tailoring", Pick(5, { 11 }))
    Store:Profession("alchemy")
    local key, pick = O:CountCraft(5)
    T.check("found in another profession's order", key == "tailoring" and pick.id == 5 and pick.n == 49 and pick.made == 1)
    T.eq("this one is as it was", Text(), "1x50 vendor, 2x50 vendor")
    T.check("nothing left of an empty order", O:Left("alchemy") == 0 and O:Left("tailoring") == 1)
    guid = "Player-1-0000BBBB"
    T.eq("another character's order is not looked at", O:CountCraft(5), nil)
    T.eq("... and nothing is written for that one", next(Store:Get().professions), nil)
    guid = "Player-1-0000AAAA"
    T.eq("the first one's stands", O:Find("tailoring", 5).made, 1)
end)

T.section("counting crafts: what a save says", function()
    -- n and made of recipe 1 as read from a save, or "dropped".
    local function Read(n, made)
        Fresh()
        local pick = Pick(1, { 11 })
        pick.n, pick.made = n, made
        Store:Profession(LW).profitOrder = { version = 1, picks = { pick } }
        local _, text = pcall(function()
            local order = O:Get(LW)
            if #order.picks == 0 then return "dropped" end
            order.picks[1].sale = { S = 1000, vendorS = 1000 }
            P.Walk(order.picks, nil, {})
            P.Sum(order.picks, nil, {}, function() return 5, "market" end)
            return order.picks[1].n .. " " .. order.picks[1].made
        end)
        return text
    end
    T.eq("a save of before", Read(50, nil), "50 0")
    T.eq("some made", Read(20, 30), "20 30")
    T.eq("finished", Read(0, 50), "0 50")
    T.eq("nothing to do and nothing made", Read(0, nil), "dropped")
    T.eq("... or made 0", Read(0, 0), "dropped")
    T.eq("n under 0", Read(-1, 5), "dropped")
    for _, made in ipairs({ -1, 1.5, "3" }) do
        T.eq("made " .. type(made) .. " " .. made .. ": counts as 0", Read(50, made), "50 0")
        T.eq("... and with nothing to do the pick is dropped", Read(0, made), "dropped")
    end
    Read(1, nil)
    O:CountCraft(1)
    T.check("a save of before counts on", O:Find(LW, 1).n == 0 and O:Find(LW, 1).made == 1)
end)

T.section("new figures", function()
    Two()
    O:SetCount(LW, 1, 30)
    local plan = Plan(1, { 11, 12 }, 12)
    plan.nodes[1].max = 80
    now = 2000
    T.eq("update: done", O:Update(LW, 1, plan, "auction"), true)
    T.eq("keeps the number and the place", Text(), "1x30 auction, 2x50 vendor")
    local pick = O:Find(LW, 1)
    T.check("the new max and time", pick.plan.nodes[1].max == 80 and pick.at == 2000)
    T.eq("update without a plan: refused", O:Update(LW, 1, nil, "vendor"), false)
    T.eq("update without a mode: refused", O:Update(LW, 1, plan, "gift"), false)
    T.eq("update with another recipe's plan: refused", O:Update(LW, 2, plan, "vendor"), false)
    T.eq("update of a recipe that is not there: refused", O:Update(LW, 9, Plan(9, { 11 }), "vendor"), false)
    T.eq("the refused ones changed nothing", Text(), "1x30 auction, 2x50 vendor")
end)

T.section("a recipe to disenchant", function()
    Fresh()
    local pick = Pick(1, { 11 })
    pick.mode = "disenchant"
    T.eq("added", O:Add(LW, pick, {}), true)
    T.eq("read back from the save", Text(), "1x50 disenchant")
    O:SetCount(LW, 1, 20)
    T.eq("found, with a new number", O:Find(LW, 1).mode .. " " .. O:Find(LW, 1).n, "disenchant 20")
    T.eq("sold another way", tostring(O:Update(LW, 1, Plan(1, { 11 }), "vendor")) .. " " .. Text(), "true 1x20 vendor")
    T.eq("and back", tostring(O:Update(LW, 1, Plan(1, { 11 }), "disenchant")) .. " " .. Text(), "true 1x20 disenchant")
end)

T.section("new max prices keep the way each reagent is got", function()
    Fresh()
    O:Add(LW, Pick(1, { 11, 12 }), {})                      -- both could only be bought
    local plan = Plan(1, { 11, 12 }, 12)
    plan.nodes[2].way = "make"                              -- making it is offered now, and cheaper
    O:Update(LW, 1, plan, "vendor")
    T.eq("bought until now: bought still", P.Way(O:Find(LW, 1).plan.nodes[2], O:Find(LW, 1).ways), "buy")
    O:SetWay(LW, 1, 12, "make")
    O:Update(LW, 1, Copy(plan), "auction")
    T.eq("his own choice stays", P.Way(O:Find(LW, 1).plan.nodes[2], O:Find(LW, 1).ways), "make")
    O:Update(LW, 1, Plan(1, { 11, 12 }), "vendor")          -- making it is not offered any more
    T.eq("a way not offered any more cannot", P.Way(O:Find(LW, 1).plan.nodes[2], O:Find(LW, 1).ways), "buy")
    O:Update(LW, 1, plan, "vendor")
    T.eq("... and does not come back by itself", P.Way(O:Find(LW, 1).plan.nodes[2], O:Find(LW, 1).ways), "buy")
    O:Update(LW, 1, Plan(1, { 13 }), "vendor")
    T.eq("other reagents: nothing of the old ones", Ways(), "")
end)

T.section("removing", function()
    Two()
    T.eq("remove: done", O:Remove(LW, 1), true)
    T.eq("the first is gone", Text(), "2x50 vendor")
    T.eq("its ways go with it, the other's stay", Ways(), "2:12=make 2:13=buy")
    T.eq("remove what is not there: refused", O:Remove(LW, 9), false)
    T.eq("a recipe that is not there: nothing changes", Text(), "2x50 vendor")
    O:Remove(LW, 2)
    T.check("the last: empty", O:Count(LW) == 0 and Ways() == "")

    Fresh()
    O:Add(LW, Pick(1, { 900 }), { [900] = "buy" })
    O:Add(LW, Pick(2, { 12 }, 12), { [12] = "make" })
    O:Remove(LW, 1)
    T.eq("one gone, the other as it was", Ways(), "2:12=make")
end)

T.section("ways", function()
    Two()
    local before = Ways()
    T.check("fixture: both make 12", before:find("1:12=make", 1, true) and before:find("2:12=make", 1, true), before)
    T.eq("set way: done", O:SetWay(LW, 2, 12, "buy"), true)
    T.eq("set for that recipe alone", Ways(), (before:gsub("2:12=make", "2:12=buy")))
    before = Ways()
    T.eq("another way: refused", O:SetWay(LW, 2, 12, "steal"), false)
    T.eq("an item that is no id: refused", O:SetWay(LW, 2, "12", "make"), false)
    T.eq("no reagent of its own: refused", O:SetWay(LW, 2, 900, "make"), false)
    T.eq("a recipe that is not there: refused", O:SetWay(LW, 9, 12, "make"), false)
    T.eq("the refused ones changed nothing", Ways(), before)
    -- a save of before, with one set of ways for the whole order
    local saved = Saved()
    for _, pick in ipairs(saved.picks) do pick.ways = nil end
    saved.ways = { [11] = "buy", [12] = "buy", [13] = "buy", [900] = "make" }
    T.eq("one set for the whole order: each takes its own", Ways(), "1:11=buy 1:12=buy 2:12=buy 2:13=buy")
end)

T.section("whose order it is", function()
    Two()
    O:Add("tailoring", Pick(5, { 11 }), { [11] = "buy" })
    T.check("another profession", Text("tailoring") == "5x50 vendor" and O:Count(LW) == 2)
    O:Remove("tailoring", 5)
    T.eq("removing there leaves this one", O:Count(LW), 2)
    guid = "Player-1-0000BBBB"
    T.eq("another character starts empty", O:Count(LW), 0)
    O:Add(LW, Pick(7, { 11 }), {})
    guid = "Player-1-0000AAAA"
    T.eq("and does not touch the first one's", Text(), "1x50 vendor, 2x50 vendor")
end)

T.section("what a caller holds is its own", function()
    Fresh()
    local given, ways = Pick(1, { 11, 12 }, 12), { [11] = "buy" }
    O:Add(LW, given, ways)
    given.n, given.plan.nodes[1].max, ways[11] = 7, 1, "make"
    T.check("changing what was added", Text() == "1x50 vendor" and Ways() == "1:11=buy"
        and O:Find(LW, 1).plan.nodes[1].max == 100)
    local order = O:Get(LW)
    order.picks[1].n, order.picks[1].plan.nodes[1].max, order.picks[1].ways[11] = 7, 1, "make"
    order.picks[2] = Pick(2, { 11 })
    O:Find(LW, 1).n = 8
    T.check("changing what was read", Text() == "1x50 vendor" and Ways() == "1:11=buy"
        and O:Find(LW, 1).plan.nodes[1].max == 100)
    local plan = Plan(1, { 11 })
    O:Update(LW, 1, plan, "vendor")
    plan.nodes[1].max = 1
    T.eq("changing a plan given as new", O:Find(LW, 1).plan.nodes[1].max, 100)
end)

---------------------------------------------------------------------------
-- Damaged saves
---------------------------------------------------------------------------
-- Reads the order and puts it through everything that walks its plans.
local function Used()
    local order = O:Get(LW)
    for _, pick in ipairs(order.picks) do
        pick.sale = { S = 1000, vendorS = 1000 }
        P.Fits(pick.plan, { reagents = {} })
        P.Same(pick.plan, pick.plan)
        P.Batch(pick.plan, pick.ways)
        assert(type(pick.name) == "string" and type(pick.at) == "number")
    end
    P.Walk(order.picks, nil, {})
    P.Sum(order.picks, nil, {}, function() return 5, "market" end)
    return Text()
end

T.section("damaged or newer saves: the order", function()
    local good = Copy(Pick(1, { 11 }))
    good.at = 5
    for name, order in pairs({
        ["a number"] = 5, ["a text"] = "x", ["true"] = true, ["nothing in it"] = {},
        ["picks a text"] = { version = 1, picks = "x", ways = {} },
        ["version 2"] = { version = 2, picks = { good }, ways = { [11] = "buy" } },
        ["no version"] = { picks = { good }, ways = {} },
    }) do
        Fresh()
        Store:Profession(LW).profitOrder = order
        local ok, text = pcall(Used)
        T.check(name .. ": reads as empty", ok and text == "" and Ways() == "", text)
        T.eq(name .. ": reading leaves the save alone", Saved(), order)
        O:Remove(LW, 1)
        T.eq(name .. ": a write that finds nothing to do as well", Saved(), order)
        T.check(name .. ": adding works", O:Add(LW, Pick(2, { 12 }), { [12] = "buy" })
            and Text() == "2x50 vendor" and Ways() == "2:12=buy" and Saved().version == 1)
    end
    for name, ways in pairs({ ["a text"] = "x", ["wrong entries"] = { [11] = 5, x = "buy", [12] = "steal" } }) do
        Fresh()
        Store:Profession(LW).profitOrder = { version = 1, picks = { good }, ways = ways }
        local ok, text = pcall(Used)
        T.check("ways " .. name .. ": the picks stay, no ways", ok and text == "1x50 vendor" and Ways() == "", text)
    end
end)

T.section("damaged saves: one pick", function()
    -- Each changes a sound pick of items 11 and 12, 12 made from 900.
    local function node(p) return p.plan.nodes[2] end
    local damage = {
        ["no id"] = function(p) p.id = nil end,
        ["id a text"] = function(p) p.id = "1" end,
        ["n 0"] = function(p) p.n = 0 end,
        ["n 10000"] = function(p) p.n = 10000 end,
        ["n 1.5"] = function(p) p.n = 1.5 end,
        ["n a text"] = function(p) p.n = "5" end,
        ["no mode"] = function(p) p.mode = nil end,
        ["another mode"] = function(p) p.mode = "mail" end,
        ["no plan"] = function(p) p.plan = nil end,
        ["plan a text"] = function(p) p.plan = "x" end,
        ["a plan without an id"] = function(p) p.plan.id = nil end,
        ["another recipe's plan"] = function(p) p.plan.id = 3 end,
        ["one make too deep"] = function(p)
            p.plan = DeepPlan()
            MakeAt(p.plan, 3).parts[1].make = { id = 114, q = 2, parts = { { item = 15, n = 1, way = "buy" } } }
        end,
        ["makes 40 deep with huge yields"] = function(p)
            local part = { item = 900, n = 1, way = "buy" }
            for i = 1, 40 do
                part = { item = 900 + i, n = 99991, way = "make", make = { id = 900 + i, q = 99989 - i, parts = { part } } }
            end
            p.plan.nodes[2] = part
        end,
        ["an absurd yield"] = function(p) node(p).make.q = 100000 end,
        ["no nodes"] = function(p) p.plan.nodes = nil end,
        ["nodes a number"] = function(p) p.plan.nodes = 3 end,
        ["a node a number"] = function(p) p.plan.nodes[2] = 3 end,
        ["a node missing"] = function(p) p.plan.nodes[1] = nil end,
        ["a node without item"] = function(p) node(p).item = nil end,
        ["a node's count a text"] = function(p) node(p).n = "2" end,
        ["a node's count endless"] = function(p) node(p).n = math.huge end,
        ["max a text"] = function(p) node(p).max = "100" end,
        ["offer a number"] = function(p) node(p).offer = 5 end,
        ["make a number"] = function(p) node(p).make = 5 end,
        ["making offered without a make"] = function(p) node(p).make = nil end,
        ["made without a make"] = function(p) node(p).way, node(p).offer, node(p).make = "make", nil, nil end,
        ["make without parts"] = function(p) node(p).make.parts = nil end,
        ["make without an id"] = function(p) node(p).make.id = nil end,
        ["yield 0"] = function(p) node(p).make.q = 0 end,
        ["no yield"] = function(p) node(p).make.q = nil end,
        ["needs a text"] = function(p) node(p).make.needs = "x" end,
        ["a need a table"] = function(p) node(p).make.needs = { {} } end,
        ["a material without count"] = function(p) node(p).make.parts[1].n = nil end,
        ["a deeper make without parts"] = function(p) node(p).make.parts[1].make = { id = 71, q = 1 } end,
    }
    local function Try(name, first, want)
        Fresh()
        local sound = Pick(2, { 13 })
        sound.at = 7
        Store:Profession(LW).profitOrder = { version = 1, picks = { first, sound },
            ways = { [12] = "make", [13] = "buy" } }
        local ok, text = pcall(Used)
        T.check(name, ok and text == want, text)
    end
    local function Sound()
        local pick = Pick(1, { 11, 12 }, 12)
        pick.at = 6
        return pick
    end
    Try("sound: both are read", Sound(), "1x50 vendor, 2x50 vendor")
    for name, change in pairs(damage) do
        local pick = Sound()
        change(pick)
        Try(name .. ": read without that pick", pick, "2x50 vendor")
    end
    local deep = Sound()
    deep.plan = DeepPlan()
    Try("as deep as the engine goes: the pick stays", deep, "1x50 vendor, 2x50 vendor")
    Try("a pick that is no table", 5, "2x50 vendor")
    Try("the same recipe twice: once", Pick(2, { 11 }), "2x50 vendor")

    local pick = Sound()
    pick.name, pick.at = nil, "x"
    Try("no name and no time: the pick stays", pick, "1x50 vendor, 2x50 vendor")

    pick = Sound()
    pick.plan = nil
    Try("read without it", pick, "2x50 vendor")
    T.eq("still saved after reading", #Saved().picks, 2)
    O:SetCount(LW, 2, 3)
    T.check("gone after a write", #Saved().picks == 1 and Saved().picks[1].id == 2 and Saved().picks[1].n == 3)

    -- Entries missing between the picks, and keys that are no place in a list.
    Fresh()
    local picks = { [2] = Pick(4, { 11 }), [5] = Pick(3, { 11 }), [900] = Pick(1, { 11 }), x = Pick(8, { 11 }) }
    Store:Profession(LW).profitOrder = { version = 1, picks = picks, ways = {} }
    local ok, text = pcall(Used)
    T.check("gaps: every pick is read, in its order", ok and text == "4x50 vendor, 3x50 vendor, 1x50 vendor", text)
    O:SetCount(LW, 3, 6)
    T.check("and still there after a write", Text() == "4x50 vendor, 3x6 vendor, 1x50 vendor" and #Saved().picks == 3)
end)

T.finish()
