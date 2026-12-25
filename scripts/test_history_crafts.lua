-- scripts/test_history_crafts.lua
--
-- The matcher of the history: the casts of the player's recipes and the results the
-- game tells of apart from them, brought together, so that every cast is one craft
-- and every result is counted once.
--
-- Run from the addon root:  lua5.1 scripts/test_history_crafts.lua

package.path = "./?.lua;" .. package.path
local T = require("scripts.lib.check").new()

local addon = {}
assert(loadfile("Modules/History/Crafts.lua"))("LazyProf", addon)
local Crafts = addon.HistoryCrafts

local LEGGINGS = { id = 10572, output = 8212, qmin = 1 }
local BOLTS = { id = 1, output = 2996, qmin = 2 }
local ENCHANT = { id = 2 }

-- "recipe:units told|guessed, ..." in the order given.
local function Text(crafts)
    local out = {}
    for i, craft in ipairs(crafts) do
        out[i] = craft.recipe.id .. ":" .. tostring(craft.units) .. (craft.told and " told" or " guessed")
    end
    return table.concat(out, ", ")
end

---------------------------------------------------------------------------
T.section("one craft", function()
    local log = Crafts.New()
    T.check("a new log waits for nothing", log:Waits() == false and #log:Take(100) == 0)
    log:Cast(BOLTS, 10)
    log:Result(2996, 3, 0, 10.2)
    T.eq("it waits", log:Waits(), true)
    T.eq("not given before a second has passed", #log:Take(11), 0)
    T.eq("cast, then result: the units of the result", Text(log:Take(11.1)), "1:3 told")
    T.check("given once", #log:Take(20) == 0 and log:Waits() == false)

    log:Result(2996, 4, 0, 30)
    log:Cast(BOLTS, 30.9)
    T.eq("the result before its cast", Text(log:Take(32)), "1:4 told")
    log:Result(2996, 4, 0, 40)
    log:Cast(BOLTS, 41.5)
    T.eq("a result more than a second before is not of this cast", Text(log:Take(43)), "1:2 guessed")

    log:Cast(BOLTS, 50)
    T.eq("no result: the lowest yield", Text(log:Take(51.1)), "1:2 guessed")
    log:Cast(ENCHANT, 60)
    log:Result(2996, 1, 0, 60)
    local crafts = log:Take(61.1)
    T.check("a recipe that makes no item: no units", #crafts == 1 and crafts[1].units == nil and crafts[1].told == false)
    T.eq("the recipe comes back as it was given", crafts[1].recipe, ENCHANT)
end)

T.section("results of one operation", function()
    local log = Crafts.New()
    log:Cast(BOLTS, 10)
    log:Result(2996, 2, 7, 10.1)
    log:Result(2996, 1, 7, 10.2)
    T.eq("one craft, the units added", Text(log:Take(11.1)), "1:3 told")
    log:Result(2996, 2, 8, 20)
    log:Result(2996, 1, 8, 20)
    log:Cast(BOLTS, 20.1)
    T.eq("also when both come before the cast", Text(log:Take(21.2)), "1:3 told")

    log:Cast(BOLTS, 30)
    log:Cast(BOLTS, 30.1)
    log:Result(2996, 2, 9, 30.2)
    log:Result(2996, 1, 9, 30.3)
    log:Result(2996, 5, 10, 30.4)
    T.eq("the second part never goes to the next craft", Text(log:Take(32)), "1:3 told, 1:5 told")

    log:Cast(BOLTS, 40)
    log:Result(2996, 2, 11, 40.5)
    T.eq("the first part in time", Text(log:Take(41.1)), "1:2 told")
    log:Cast(BOLTS, 41.2)
    log:Result(2996, 1, 11, 41.3)
    T.eq("which is waited with", log:Waits(), true)
    local crafts, unused = log:Take(42.3)
    T.eq("the second after its craft was given: of no other craft", Text(crafts), "1:2 guessed")
    T.check("but told as unused, and why", #unused == 1 and unused[1].item == 2996 and unused[1].units == 1
        and unused[1].late == true, #unused)
    T.check("once", log:Waits() == false and #select(2, log:Take(43)) == 0)

    log:Cast(BOLTS, 50)
    log:Result(777, 1, 12, 50.1)
    log:Result(2996, 4, 12, 50.2)
    T.eq("another item of the same operation does not take the craft's place", Text(log:Take(51.1)), "1:4 told")
end)

T.section("results without an operation", function()
    local log = Crafts.New()
    log:Cast(BOLTS, 10)
    log:Cast(BOLTS, 10.1)
    log:Result(2996, 2, 0, 10.2)
    log:Result(2996, 3, 0, 10.3)
    T.eq("two casts, two results: one each", Text(log:Take(12)), "1:2 told, 1:3 told")
end)

T.section("a result nobody waits for", function()
    local log = Crafts.New()
    log:Cast(LEGGINGS, 10)
    log:Result(2996, 5, 0, 10.1)
    T.eq("another item is not the craft's", Text(log:Take(11.05)), "10572:1 guessed")
    T.eq("it is still waited with", log:Waits(), true)
    local crafts, unused = log:Take(11.2)
    T.check("then told as unused", #crafts == 0 and #unused == 1 and unused[1].item == 2996 and unused[1].units == 5
        and not unused[1].late)
    T.check("once", log:Waits() == false and #select(2, log:Take(30)) == 0)
    log:Cast(LEGGINGS, 40)
    log:Result(8212, 0, 0, 40)
    log:Result(8212, nil, nil, 40)
    T.eq("a result without units says nothing", Text(log:Take(41.1)), "10572:1 guessed")
end)

T.section("everything at once", function()
    local log = Crafts.New()
    log:Cast(BOLTS, 10)
    log:Result(2996, 3, 0, 10)
    log:Cast(LEGGINGS, 10)
    log:Result(777, 1, 0, 10)
    local crafts, unused = log:Take(math.huge)
    T.eq("whatever its age", Text(crafts), "1:3 told, 10572:1 guessed")
    T.check("nothing is left", #unused == 1 and log:Waits() == false)
end)

T.section("different recipes together", function()
    local log = Crafts.New()
    log:Cast(BOLTS, 10)
    log:Cast(LEGGINGS, 10.3)
    log:Result(8212, 1, 0, 10.4)
    log:Result(2996, 2, 0, 10.5)
    log:Cast(BOLTS, 10.9)
    T.eq("those older than a second, in the order cast", Text(log:Take(11.4)), "1:2 told, 10572:1 told")
    T.eq("the rest later", Text(log:Take(12)), "1:2 guessed")
end)

---------------------------------------------------------------------------
-- 50 crafts in a row, a cast every 0.2 s; result i has i % 3 + 1 units and comes `lag`
-- after its cast (under 0: before it). `flush`: how often what is ready is taken.
local function Row(lag, operation, flush)
    local log, events = Crafts.New(), {}
    for i = 1, 50 do
        events[#events + 1] = { at = i * 0.2, order = 1, run = function(at) log:Cast(BOLTS, at) end }
        events[#events + 1] = { at = i * 0.2 + lag, order = 2, run = function(at)
            log:Result(2996, i % 3 + 1, operation and 100 + i or 0, at)
        end }
    end
    if flush then
        for at = flush, 10 + flush, flush do
            events[#events + 1] = { at = at, order = 3, run = function(now) return log:Take(now) end }
        end
    end
    events[#events + 1] = { at = 20, order = 3, run = function(now) return log:Take(now) end }
    table.sort(events, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.order < b.order
    end)
    local crafts, units, told = 0, 0, 0
    for _, event in ipairs(events) do
        for _, craft in ipairs(event.run(event.at) or {}) do
            crafts, units, told = crafts + 1, units + craft.units, told + (craft.told and 1 or 0)
        end
    end
    return crafts .. " crafts, " .. units .. " units, " .. told .. " told"
end

T.section("fifty in a row", function()
    local units = 0
    for i = 1, 50 do units = units + i % 3 + 1 end
    local want = "50 crafts, " .. units .. " units, 50 told"
    for _, lag in ipairs({ 0.1, 0.5, 0.9, -0.1, -0.5 }) do
        for _, operation in ipairs({ false, true }) do
            local name = "results " .. lag .. " s after, " .. (operation and "with" or "without") .. " operations"
            T.eq(name .. ", taken at the end", Row(lag, operation), want)
            T.eq(name .. ", taken while crafting", Row(lag, operation, 1.1), want)
        end
    end
    T.check("results later than a second: still 50 crafts", Row(1.5, true, 1.1):find("^50 crafts") ~= nil, Row(1.5, true, 1.1))
end)

T.finish()
