-- scripts/test_gaps.lua
--
-- Skill gaps: when no recipe can be chosen at the simulated skill, the shared
-- strategy loop must bridge with a green recipe (while its skill-up chance is
-- at least Constants.BRIDGE_MIN_CHANCE) or record a gap and continue from the
-- next learnable recipe. A path never ends silently.
--
-- Run from the addon root:  lua5.1 scripts/test_gaps.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")

local FILES = {
    "Core/Constants.lua",
    "Core/Utils.lua",
    "Core/Client/Family.lua",
    "Core/Client/Classic.lua",
    "Core/Config.lua",
    "Core/CharStore.lua",
    "Modules/Pricing/SaleValue.lua",
    "Modules/Recipes/Availability.lua",
    "Modules/Recipes/Cooldowns.lua",
    "Modules/Pathfinder/Pins.lua",
    "Modules/Pathfinder/StrategyCore.lua",
    "Modules/Pathfinder/RouteSearch.lua",
    "Modules/Pathfinder/Strategies/Cheapest.lua",
    "Modules/Pathfinder/Strategies/Fastest.lua",
    "Modules/Pathfinder/Pathfinder.lua",
    "Modules/Guide/Text.lua",
    "Modules/Guide/Stages.lua",
}

harness.stubWow({ interface = 11508 })
local LazyProf = harness.loadLazyProf(FILES)
local Utils = LazyProf.Utils
local Text, Stages = LazyProf.GuideText, LazyProf.Stages

local failures, total = 0, 0
local function check(name, cond, detail)
    total = total + 1
    if cond then
        print("PASS: " .. name)
    else
        failures = failures + 1
        print("FAIL: " .. name .. (detail ~= nil and ("  -> " .. tostring(detail)) or ""))
    end
end
local function section(name, fn)
    local ok, err = pcall(fn)
    if not ok then check(name .. " executed without error", false, err) end
end

local function recipe(id, name, orange, yellow, green, gray, opts)
    opts = opts or {}
    return {
        id = id, name = name, learned = not opts.unlearned,
        skillRequired = opts.required or orange,
        skillRange = { orange = orange, yellow = yellow, green = green, gray = gray },
        reagents = { { itemId = 100 + id, count = 1, name = "Mat" .. name } },
    }
end

-- The measured probe: A (1/20/30/40) and B (50/60/70/80).
local A = recipe(1, "A", 1, 20, 30, 40)
local B = recipe(2, "B", 50, 60, 70, 80)
local PRICES = { [101] = 100, [102] = 200, [103] = 300 }
local STRATEGIES = { "cheapest", "fastest" }

-- opts (optional): { prices, pins, inventory, ctx }
local function run(strategyName, from, to, recipes, opts)
    opts = opts or {}
    LazyProf.RecipeAvailability:BeginRecalc()
    local steps, meta = LazyProf.PathfinderStrategies[strategyName]:Calculate(
        from, to, Utils.DeepCopy(recipes), opts.inventory or {}, opts.prices or PRICES, 0, opts.pins or {}, opts.ctx)
    LazyProf.RecipeAvailability:EndRecalc()
    return steps, meta
end

local function chance(skill, r) return Utils.GetSkillUpChance(skill, r.skillRange) end
local function lastEnd(steps) return steps[#steps] and steps[#steps].skillEnd or 0 end
local function uses(steps, id)
    for _, s in ipairs(steps) do if s.recipe.id == id then return true end end
    return false
end
local function countBridges(steps)
    local n = 0
    for _, s in ipairs(steps) do if s.bridge then n = n + 1 end end
    return n
end

-- Every crafted unit of a bridge step must have had chance >= the floor.
local function bridgesRespectFloor(steps)
    local floorChance = LazyProf.Constants.BRIDGE_MIN_CHANCE
    for _, s in ipairs(steps) do
        if s.bridge then
            local sim = s.skillStart
            for _ = 1, s.quantity do
                local c = chance(sim, s.recipe)
                if c < floorChance then
                    return false, string.format("%s crafted at %.2f with chance %.3f", s.recipe.name, sim, c)
                end
                sim = sim + c
            end
        end
    end
    return true
end

-- Steps are contiguous; any jump is covered by exactly one recorded gap.
local function noSilentJumps(steps, meta, from)
    local at = from
    local gi = 1
    for _, s in ipairs(steps) do
        if math.abs(s.skillStart - at) > 1e-9 then
            local g = meta.gaps[gi]
            if not (g and math.abs(g.from - at) < 1e-9 and math.abs(g.to - s.skillStart) < 1e-9) then
                return false, string.format("jump %.2f to %.2f without a gap", at, s.skillStart)
            end
            gi = gi + 1
        end
        at = s.skillEnd
    end
    return true
end

local function hasHighBytes(s)
    return s:find("[\128-\255]") ~= nil
end

-- ===========================================================================
-- 1. The probe: green excluded, A then B learnable at 50, target 90
-- ===========================================================================
for _, strategyName in ipairs(STRATEGIES) do
    section("probe " .. strategyName, function()
        local p = "probe " .. strategyName .. ": "
        local steps, meta = run(strategyName, 1, 90, { A, B })
        check(p .. "Calculate returns meta", type(meta) == "table", type(meta))
        check(p .. "steps reach >= 50", lastEnd(steps) >= 50, lastEnd(steps))
        check(p .. "B is used", uses(steps, 2))
        check(p .. "complete == false", meta.complete == false, tostring(meta.complete))
        local g1 = meta.gaps[1]
        check(p .. "first gap ends at 50", g1 and g1.to == 50, g1 and g1.to)
        check(p .. "first gap reason", g1 and g1.reason == "no recipe", g1 and g1.reason)
        check(p .. "first gap starts where A fell under 10%",
            g1 and g1.from >= 38 and chance(g1.from, A) < LazyProf.Constants.BRIDGE_MIN_CHANCE,
            g1 and g1.from)
        local gl = meta.gaps[#meta.gaps]
        check(p .. "last gap ends at the target", gl and gl.to == 90, gl and gl.to)
        check(p .. "two gaps", #meta.gaps == 2, #meta.gaps)
        check(p .. "bridge steps exist", countBridges(steps) > 0, countBridges(steps))
        local ok, why = bridgesRespectFloor(steps)
        check(p .. "bridges respect the 10% floor", ok, why)
        ok, why = noSilentJumps(steps, meta, 1)
        check(p .. "every jump is a recorded gap", ok, why)
    end)
end

-- ===========================================================================
-- 2. Only A, target 90: the path ends with a gap up to the target
-- ===========================================================================
for _, strategyName in ipairs(STRATEGIES) do
    section("only A " .. strategyName, function()
        local p = "only A " .. strategyName .. ": "
        local steps, meta = run(strategyName, 1, 90, { A })
        check(p .. "one gap", #meta.gaps == 1, #meta.gaps)
        local g = meta.gaps[1]
        check(p .. "gap ends at 90", g and g.to == 90, g and g.to)
        check(p .. "gap starts at the last step end", g and math.abs(g.from - lastEnd(steps)) < 1e-9,
            g and (g.from .. " vs " .. lastEnd(steps)))
        check(p .. "gap starts past the 10% floor", g and g.from >= 38, g and g.from)
        check(p .. "complete == false", meta.complete == false)
    end)
end

-- ===========================================================================
-- 3. Bridge: A turns green at 30, B learnable at 32, target 50
-- ===========================================================================
local B32 = recipe(2, "B", 32, 45, 55, 65)
for _, strategyName in ipairs(STRATEGIES) do
    section("bridge " .. strategyName, function()
        local p = "bridge " .. strategyName .. ": "
        local steps, meta = run(strategyName, 1, 50, { A, B32 })
        local bridge
        for _, s in ipairs(steps) do if s.bridge then bridge = s; break end end
        check(p .. "a step is marked bridge = true", bridge ~= nil and bridge.bridge == true)
        check(p .. "the bridge crafts A", bridge and bridge.recipe.id == 1, bridge and bridge.recipe.id)
        check(p .. "the bridge recipe is green", bridge
            and Utils.GetSkillColor(bridge.skillStart, A.skillRange) == "green",
            bridge and bridge.skillStart)
        check(p .. "the bridge stops at B's unlock", bridge and bridge.skillEnd < 33, bridge and bridge.skillEnd)
        check(p .. "complete == true", meta.complete == true, tostring(meta.complete))
        check(p .. "no gaps", #meta.gaps == 0, #meta.gaps)
        check(p .. "reaches 50", lastEnd(steps) == 50, lastEnd(steps))
        for _, s in ipairs(steps) do
            if not s.bridge and s.bridge ~= nil then
                check(p .. "non-bridge steps carry no bridge flag", false, tostring(s.bridge))
            end
        end
    end)
end

-- ===========================================================================
-- 4. Candidates exist but none is available (unlearned, not suggested):
--    still bridged / reported, as in TBC Leatherworking at 370
-- ===========================================================================
local C = recipe(3, "C", 25, 45, 55, 65, { unlearned = true })
for _, strategyName in ipairs(STRATEGIES) do
    section("unavailable " .. strategyName, function()
        local p = "unavailable " .. strategyName .. ": "
        LazyProf.db.profile.suggestUnlearnedRecipes = false
        local steps, meta = run(strategyName, 1, 45, { A, C })
        LazyProf.db.profile.suggestUnlearnedRecipes = true
        check(p .. "never picks the unavailable recipe", not uses(steps, 3))
        check(p .. "bridges with A", countBridges(steps) > 0, countBridges(steps))
        local listsC = false
        for _, s in ipairs(steps) do
            if s.bridge then
                for _, alt in ipairs(s.alternatives or {}) do
                    if alt.recipe.id == 3 then listsC = true end
                end
            end
        end
        check(p .. "bridge alternatives still list C", listsC)
        local g = meta.gaps[1]
        check(p .. "gap up to the target", #meta.gaps == 1 and g.to == 45, g and g.to)
        check(p .. "gap starts past the 10% floor", g and g.from >= 38, g and g.from)
    end)
end

-- ===========================================================================
-- 5. Green recipes included by the setting: no bridge marking, gaps still recorded
-- ===========================================================================
section("green included", function()
    LazyProf.db.profile.includeGreenRecipes = true
    for _, strategyName in ipairs(STRATEGIES) do
        local p = "green included " .. strategyName .. ": "
        local steps, meta = run(strategyName, 1, 90, { A, B })
        check(p .. "no bridge steps", countBridges(steps) == 0, countBridges(steps))
        check(p .. "B is used", uses(steps, 2))
        check(p .. "first gap ends at 50", meta.gaps[1] and meta.gaps[1].to == 50)
        check(p .. "complete == false", meta.complete == false)
        local ok, why = noSilentJumps(steps, meta, 1)
        check(p .. "every jump is a recorded gap", ok, why)
    end
    LazyProf.db.profile.includeGreenRecipes = false
end)

-- ===========================================================================
-- 6. Starting inside a gap; 7. a complete path is unchanged
-- ===========================================================================
for _, strategyName in ipairs(STRATEGIES) do
    section("start in gap " .. strategyName, function()
        local p = "start in gap " .. strategyName .. ": "
        local steps, meta = run(strategyName, 41, 90, { A, B })
        local g = meta.gaps[1]
        check(p .. "gap 41-50 first", g and g.from == 41 and g.to == 50,
            g and (g.from .. "-" .. g.to))
        check(p .. "first step starts at 50", steps[1] and steps[1].skillStart == 50,
            steps[1] and steps[1].skillStart)
    end)
    section("complete " .. strategyName, function()
        local p = "complete " .. strategyName .. ": "
        local steps, meta = run(strategyName, 1, 25, { A })
        check(p .. "complete == true", meta.complete == true)
        check(p .. "no gaps", #meta.gaps == 0)
        check(p .. "no bridges", countBridges(steps) == 0)
        check(p .. "reaches 25", lastEnd(steps) == 25, lastEnd(steps))
    end)
end

-- ===========================================================================
-- 8. Pathfinder stores complete + gaps; totals cover the steps it has
-- ===========================================================================
section("pathfinder", function()
    local p = "pathfinder: "
    LazyProf.Professions = {
        Get = function(_self, key)
            if key ~= "testprof" then return nil end
            return { name = "Test", milestones = { 90 }, recipes = Utils.DeepCopy({ A, B }) }
        end,
    }
    LazyProf.db.char.learnedRecipes = { testprof = { [1] = true, [2] = true } }
    LazyProf.PriceManager = { GetPrices = function() return PRICES end, cache = {},
        PeekPriceInfo = function() return { price = 100, source = "TSM" } end }
    LazyProf.Inventory.ScanBags = function() return {} end
    LazyProf.db.profile.strategy = "cheapest"
    LazyProf.Client.PlayerSkill = function() return 0 end   -- not learned: planned from 1
    local path = LazyProf.Pathfinder:CalculateForProfession("testprof")
    check(p .. "path built", type(path) == "table")
    check(p .. "path.complete == false", path.complete == false, tostring(path.complete))
    check(p .. "path.gaps stored", type(path.gaps) == "table" and #path.gaps == 2,
        path.gaps and #path.gaps)
    check(p .. "totalCost sums existing steps", path.totalCost == Utils.Sum(path.steps, "totalCost"))
    local bridged = false
    local stages = Stages.Build(path, {})
    for _, stage in ipairs(stages) do
        if stage.bridge then bridged = true end
    end
    check(p .. "the stages carry the bridge flag", bridged)
    -- The planner asks which prices are old and hands them to every route.
    LazyProf.PriceManager.OldPrices = function(_, ids)
        check(p .. "asked about the reagents", #ids == 2, #ids)
        return { [101] = true }
    end
    path = LazyProf.Pathfinder:CalculateForProfession("testprof")
    local marked
    for _, a in ipairs(path.steps[1].alternatives) do if a.recipe.id == 1 then marked = a.old end end
    check(p .. "old prices reach the plan", marked and marked[1].itemId == 101)
    -- An old price of a reagent the list makes is no question: it goes by what the list buys.
    local savedResolver, sourceItem = LazyProf.MaterialResolver, 900
    LazyProf.MaterialResolver = { ResolveMaterial = function(_, itemId)
        if itemId ~= 101 then return { shouldCraft = false, fromInventory = 0, toBuy = 1, sourceItems = {} } end
        return { shouldCraft = true, fromInventory = 0, toBuy = 0, craftRecipe = { name = "Making" }, craftsNeeded = 1,
            yield = 1, craftCost = 5, sourceItems = { { itemId = sourceItem, name = "Ore", totalNeeded = 1, fromInventory = 0, toBuy = 1 } } }
    end }
    path = LazyProf.Pathfinder:CalculateForProfession("testprof")
    check(p .. "made from what has a current price: not old", not (path.planArgs.oldPrices or {})[101])
    LazyProf.PriceManager.OldPrices = function() return { [sourceItem] = true } end
    path = LazyProf.Pathfinder:CalculateForProfession("testprof")
    check(p .. "made from what has an old one: old, though it could be bought", path.planArgs.oldPrices[101] == true)
    LazyProf.MaterialResolver = savedResolver
    LazyProf.PriceManager.OldPrices = nil
    check(p .. "the path carries what the stages are built from",
        path.prices ~= nil and path.inventory ~= nil and path.milestones ~= nil)
end)

-- ===========================================================================
-- 9. Gap text and ordering in the stage list (pure helpers, no frames)
-- ===========================================================================
section("stages", function()
    local p = "stages: "
    local gapText = Text.GapText({ from = 38.01, to = 50 })
    check(p .. "gap row text", gapText == "No recipe for 38-50: train elsewhere or missing data", gapText)
    check(p .. "gap row text is ASCII", not hasHighBytes(gapText))
    local bridgeText = Text.StepRecipeText({ quantity = 3, recipe = { name = "A" }, bridge = true })
    check(p .. "bridge suffix", bridgeText == "3x A (green: no better recipe)", bridgeText)
    local plainText = Text.StepRecipeText({ quantity = 3, recipe = { name = "A" } })
    check(p .. "no suffix on normal steps", plainText == "3x A", plainText)

    local function st(r, from, to) return { recipe = r, skillStart = from, skillEnd = to, quantity = 1, totalCost = 0, alternatives = {} } end
    local path = { targetSkill = 90, steps = { st(A, 1, 30), st(A, 30, 38), st(B, 50, 70) },
        gaps = { { from = 38, to = 50, reason = "no recipe" }, { from = 78, to = 90, reason = "no recipe" } } }
    local stages = Stages.Build(path, { prices = PRICES })
    local order = {}
    for _, stage in ipairs(stages) do order[#order + 1] = stage.kind end
    check(p .. "gaps interleave by skill", table.concat(order, ",") == "craft,gap,craft,gap", table.concat(order, ","))
    check(p .. "the gap after the last run starts where it does", stages[4].kind == "gap" and stages[4].from == 78, stages[4].from)
end)


-- ===========================================================================
-- 10. No price: a recipe whose reagent to buy has no price is never picked
--     by the planner; the stretch is recorded as a "no price" gap
-- ===========================================================================
local SC = LazyProf.StrategyCore
local U = recipe(11, "U", 1, 20, 30, 40)          -- reagent 111: no price
local function allSteps(steps, id)
    if #steps == 0 then return false end
    for _, s in ipairs(steps) do if s.recipe.id ~= id then return false end end
    return true
end
local function sumQuantity(steps, id)
    local n = 0
    for _, s in ipairs(steps) do if s.recipe.id == id then n = n + s.quantity end end
    return n
end

section("no price: never picked", function()
    local p = "no price: an unpriced recipe is never picked automatically: "
    check(p .. "the constants", SC.GAP_NO_RECIPE == "no recipe" and SC.GAP_NO_PRICE == "no price")
    local steps, meta = run("cheapest", 1, 40, { U })
    check(p .. "no steps", #steps == 0, #steps)
    check(p .. "one gap", #meta.gaps == 1, #meta.gaps)
    local g = meta.gaps[1] or {}
    check(p .. "gap 1-40", g.from == 1 and g.to == 40, tostring(g.from) .. "-" .. tostring(g.to))
    check(p .. "reason", g.reason == "no price", g.reason)
    check(p .. "item id", g.items and g.items[1] and g.items[1].itemId == 111)
    check(p .. "item name", g.items and g.items[1] and g.items[1].name == "MatU")
    check(p .. "candidate", g.candidates and g.candidates[1] and g.candidates[1].recipe.id == 11)
    check(p .. "candidate colour and skill-ups", g.candidates and g.candidates[1]
        and g.candidates[1].color == "orange" and g.candidates[1].expectedSkillups == 1)
    check(p .. "greens empty", g.greens and #g.greens == 0)
    check(p .. "complete == false", meta.complete == false)
end)

-- A price nobody may ask any more (ctx.oldPrices: Auctionator last saw the item days ago, or
-- TSM knows an average only) does not rank like one of today.
local OLD = recipe(12, "Old", 1, 20, 30, 40)
section("old price: ranks after the current ones", function()
    local p = "old price: "
    local prices = { [101] = 100, [112] = 10 }
    local ctx = { oldPrices = { [112] = true } }
    local steps, meta = run("cheapest", 1, 30, { OLD, A }, { prices = prices })
    check(p .. "with both of today the cheap one wins", allSteps(steps, 12))
    steps, meta = run("cheapest", 1, 30, { OLD, A }, { prices = prices, ctx = ctx })
    check(p .. "old: the one with a current price is planned", allSteps(steps, 1))
    local alt
    for _, a in ipairs(steps[1].alternatives) do if a.recipe.id == 12 then alt = a end end
    check(p .. "the other is among the alternatives, with what is old", alt and alt.old and alt.old[1].itemId == 112
        and alt.old[1].name == "MatOld")
    steps, meta = run("cheapest", 1, 30, { OLD }, { prices = prices, ctx = ctx })
    check(p .. "nothing else: planned with it, no gap", #meta.gaps == 0 and allSteps(steps, 12))
    steps = run("cheapest", 1, 6, { OLD, A }, { prices = prices, ctx = ctx, inventory = { [112] = 5 } })
    check(p .. "what is owned needs no price", allSteps(steps, 12))
    local replay = { { from = 1, to = 40, recipeId = 12 }, at = 1 }
    steps = run("cheapest", 1, 30, { OLD, A }, { prices = prices, ctx = { oldPrices = ctx.oldPrices, replay = replay } })
    check(p .. "a remembered route does not bring it back", allSteps(steps, 1))
    steps = run("cheapest", 1, 30, { OLD }, { prices = prices, ctx = { oldPrices = ctx.oldPrices, replay = replay } })
    check(p .. "but is followed where nothing better is known", allSteps(steps, 12))
    steps = run("cheapest", 1, 30, { OLD, A }, { prices = prices, ctx = ctx, pins = { { from = 1, to = 40, recipeId = 12 } } })
    check(p .. "a pin is obeyed", allSteps(steps, 12))
    local before = run("fastest", 1, 30, { OLD, A }, { prices = prices })
    local after = run("fastest", 1, 30, { OLD, A }, { prices = prices, ctx = ctx })
    check(p .. "Fastest does not rank by price", before[1].recipe.id == after[1].recipe.id)
end)

section("no price: fastest", function()
    local p = "no price: fastest still picks it: "
    local steps, meta = run("fastest", 1, 30, { U })
    check(p .. "no gap", #meta.gaps == 0, #meta.gaps)
    check(p .. "every step is U", allSteps(steps, 11))
end)

section("no price: priced wins", function()
    local p = "no price: a priced recipe wins: "
    local steps, meta = run("cheapest", 1, 30, { U, A })
    check(p .. "every step is A", allSteps(steps, 1))
    check(p .. "no gap", #meta.gaps == 0, #meta.gaps)
end)

section("no price: pin", function()
    local p = "no price: a pin is obeyed: "
    local pins = { { from = 1, to = 40, recipeId = 11 } }
    local steps, meta = run("cheapest", 1, 30, { U, A }, { pins = pins })
    check(p .. "every step is U", allSteps(steps, 11))
    check(p .. "no gap", #meta.gaps == 0, #meta.gaps)

    p = "no price: a pin holds when the price appears: "
    steps, meta = run("cheapest", 1, 30, { U, A },
        { pins = pins, prices = { [101] = 100, [111] = 500 } })
    check(p .. "every step is U (the pin)", allSteps(steps, 11))
    check(p .. "no gap", #meta.gaps == 0, #meta.gaps)
end)

section("no price: mixed", function()
    local p = "no price: mixed candidates: "
    local C1 = recipe(3, "C", 1, 20, 30, 40, { unlearned = true })
    LazyProf.db.profile.suggestUnlearnedRecipes = false
    local steps, meta = run("cheapest", 1, 40, { U, C1 })
    LazyProf.db.profile.suggestUnlearnedRecipes = true
    check(p .. "no steps", #steps == 0, #steps)
    check(p .. "one gap", #meta.gaps == 1, #meta.gaps)
    local g = meta.gaps[1] or {}
    check(p .. "reason", g.reason == "no price", g.reason)
    check(p .. "only U is a candidate", g.candidates and #g.candidates == 1 and g.candidates[1].recipe.id == 11,
        g.candidates and #g.candidates)
end)

section("no price: reasons do not merge", function()
    local p = "no price: gaps of different reasons do not merge: "
    local U10 = recipe(11, "U", 10, 20, 30, 40)
    local steps, meta = run("cheapest", 1, 40, { U10 })
    check(p .. "two gaps", #meta.gaps == 2, #meta.gaps)
    local g1, g2 = meta.gaps[1] or {}, meta.gaps[2] or {}
    check(p .. "1-10 no recipe", g1.from == 1 and g1.to == 10 and g1.reason == "no recipe",
        tostring(g1.from) .. "-" .. tostring(g1.to) .. " " .. tostring(g1.reason))
    check(p .. "no recipe gap carries no items", g1.items == nil)
    check(p .. "10-40 no price", g2.from == 10 and g2.to == 40 and g2.reason == "no price",
        tostring(g2.from) .. "-" .. tostring(g2.to) .. " " .. tostring(g2.reason))
end)

section("no price: merge", function()
    local p = "no price: adjacent no-price gaps merge with their items: "
    local V = recipe(12, "V", 20, 40, 50, 60)       -- reagent 112: no price
    local steps, meta = run("cheapest", 1, 40, { U, V })
    check(p .. "one gap", #meta.gaps == 1, #meta.gaps)
    local g = meta.gaps[1] or {}
    check(p .. "1-40", g.from == 1 and g.to == 40, tostring(g.from) .. "-" .. tostring(g.to))
    check(p .. "two items", g.items and #g.items == 2, g.items and #g.items)
    check(p .. "items sorted by name", g.items and g.items[1].name == "MatU" and g.items[2].name == "MatV")
    check(p .. "two candidates", g.candidates and #g.candidates == 2, g.candidates and #g.candidates)
end)

section("no price: greens", function()
    local p = "no price: priced greens the bridge rejected are listed: "
    LazyProf.db.profile.includeGreenRecipes = false
    local U50 = recipe(11, "U", 50, 70, 80, 90)
    local G = recipe(4, "G", 1, 10, 20, 52)
    local prices = { [104] = 100 }
    check(p .. "G under the floor at 50", chance(50, G) < LazyProf.Constants.BRIDGE_MIN_CHANCE, chance(50, G))
    local steps, meta = run("cheapest", 1, 60, { U50, G }, { prices = prices })
    local gap
    for _, g in ipairs(meta.gaps) do if g.from == 50 then gap = g end end
    check(p .. "a gap at 50", gap ~= nil)
    check(p .. "it is no price", gap and gap.reason == "no price", gap and gap.reason)
    check(p .. "G is listed", gap and gap.greens and gap.greens[1] and gap.greens[1].recipe.id == 4)
    check(p .. "its cost a point", gap and gap.greens and gap.greens[1] and gap.greens[1].costPerPoint > 0)
    check(p .. "its colour", gap and gap.greens and gap.greens[1] and gap.greens[1].color == "green")
    local before = meta.gaps[1] or {}
    check(p .. "the stretch before 50 is a no recipe gap", before.reason == "no recipe" and before.to == 50,
        tostring(before.reason) .. " " .. tostring(before.to))
end)

section("no price: unpriced greens", function()
    local p = "no price: only unpriced green recipes -> no price gap: "
    LazyProf.db.profile.includeGreenRecipes = false
    local W = recipe(13, "W", 1, 5, 10, 60)          -- reagent 113: no price
    check(p .. "W is green and over the floor at 20",
        Utils.GetSkillColor(20, W.skillRange) == "green" and chance(20, W) >= LazyProf.Constants.BRIDGE_MIN_CHANCE)
    local steps, meta = run("cheapest", 20, 30, { W })
    check(p .. "no steps", #steps == 0, #steps)
    check(p .. "one gap", #meta.gaps == 1, #meta.gaps)
    local g = meta.gaps[1] or {}
    check(p .. "reason", g.reason == "no price", g.reason)
    check(p .. "W in candidates", g.candidates and #g.candidates == 1 and g.candidates[1].recipe.id == 13,
        g.candidates and #g.candidates)
    check(p .. "its reagent", g.items and g.items[1] and g.items[1].itemId == 113)
    check(p .. "not listed as a rejected green", g.greens and #g.greens == 0)
end)

section("no price: stock", function()
    local p = "no price: owned stock covers part of the run: "
    local steps, meta = run("cheapest", 1, 40, { U }, { inventory = { [111] = 10 } })
    check(p .. "first step is U", steps[1] and steps[1].recipe.id == 11)
    check(p .. "every step is U", allSteps(steps, 11))
    check(p .. "ten crafts in all", sumQuantity(steps, 11) == 10, sumQuantity(steps, 11))
    check(p .. "ends at 11", math.abs(lastEnd(steps) - 11) < 1e-9, lastEnd(steps))
    check(p .. "one gap", #meta.gaps == 1, #meta.gaps)
    local g = meta.gaps[1] or {}
    check(p .. "gap from 11, no price", math.abs((g.from or 0) - 11) < 1e-9 and g.reason == "no price",
        tostring(g.from) .. " " .. tostring(g.reason))

    -- 7 owned: a five-craft run, then a run cut to the 2 the stock covers
    p = "no price: a run is cut to what the stock covers: "
    steps, meta = run("cheapest", 1, 40, { U }, { inventory = { [111] = 7 } })
    check(p .. "seven crafts in all", sumQuantity(steps, 11) == 7, sumQuantity(steps, 11))
    check(p .. "the last run is 2", steps[#steps] and steps[#steps].quantity == 2,
        steps[#steps] and steps[#steps].quantity)
    check(p .. "ends at 8", math.abs(lastEnd(steps) - 8) < 1e-9, lastEnd(steps))
    check(p .. "then a no price gap", meta.gaps[1] and meta.gaps[1].reason == "no price")

    p = "no price: fastest ignores the stock cap: "
    steps, meta = run("fastest", 1, 30, { U }, { inventory = { [111] = 7 } })
    check(p .. "no gap", #meta.gaps == 0, #meta.gaps)
    check(p .. "more than the stock", sumQuantity(steps, 11) > 7, sumQuantity(steps, 11))
    check(p .. "first run as CalculateQuantity gives", steps[1] and steps[1].quantity
        == LazyProf.PathfinderStrategies.fastest:CalculateQuantity(U, 1, 30, { U }, 0))
end)

section("no price: replay", function()
    local p = "no price: a remembered range naming an unpriced recipe is not replayed: "
    local ctx = { replay = { { from = 1, to = 40, recipeId = 11 }, at = 1 } }
    local steps, meta = run("cheapest", 1, 30, { U, A }, { ctx = ctx })
    check(p .. "every step is A", allSteps(steps, 1))
end)

section("no price: ReagentCostPerCraft", function()
    local p = "no price: stock cap: "
    local strategy = LazyProf.PathfinderStrategies.cheapest
    local cost, priced, cap = SC.ReagentCostPerCraft(strategy, U, 1, 40, { [111] = 2 }, {}, 0, nil)
    check(p .. "priced over the stock", priced == true)
    check(p .. "cap 2", cap == 2, cap)
    check(p .. "cost 0", cost == 0, cost)
    cost, priced, cap = SC.ReagentCostPerCraft(strategy, U, 1, 40, {}, {}, 0, nil)
    check(p .. "nothing owned: not priced, no cap", priced == false and cap == nil)
    cost, priced, cap = SC.ReagentCostPerCraft(strategy, U, 1, 40, { [111] = 50 }, {}, 0, nil)
    check(p .. "whole run owned: priced, no cap", priced == true and cap == nil)
end)

section("no price: UnpricedReagents", function()
    local p = "no price: UnpricedReagents: "
    local list = SC.UnpricedReagents(U, {}, {})
    check(p .. "one entry", #list == 1 and list[1].itemId == 111 and list[1].name == "MatU")
    check(p .. "owned for a craft: empty", #SC.UnpricedReagents(U, { [111] = 1 }, {}) == 0)
    check(p .. "priced: empty", #SC.UnpricedReagents(U, {}, { [111] = 5 }) == 0)
    check(p .. "zero price counts as none", #SC.UnpricedReagents(U, {}, { [111] = 0 }) == 1)
end)

-- A reagent without a buy price that the character makes from priced
-- reagents has a made price (Pathfinder's madePrices, handed in the run
-- context): the recipe is priced by it, never through the buy-price table.
section("no price: made prices", function()
    local p = "no price: made prices: "
    local strategy = LazyProf.PathfinderStrategies.cheapest
    local cost, priced = SC.ReagentCostPerCraft(strategy, U, 1, 40, {}, {}, 0, { madePrices = { [111] = 70 } })
    check(p .. "priced by the made price", priced == true, priced)
    check(p .. "costs the made price", cost == 70, cost)
    cost, priced = SC.ReagentCostPerCraft(strategy, U, 1, 40, {}, { [111] = 50 }, 0, { madePrices = { [111] = 70 } })
    check(p .. "a buy price wins over the made price", cost == 50, cost)
    check(p .. "UnpricedReagents: a made price covers it", #SC.UnpricedReagents(U, {}, {}, { [111] = 70 }) == 0)
    check(p .. "UnpricedReagents: a made price of zero does not count",
        #SC.UnpricedReagents(U, {}, {}, { [111] = 0 }) == 1)
    cost, priced = SC.ReagentCostPerCraft(strategy, U, 1, 40, {}, {}, 0, { madePrices = { [111] = 0 } })
    check(p .. "ReagentCostPerCraft agrees on a zero made price", priced == false)
    local steps, meta = run("cheapest", 1, 30, { U }, { prices = {}, ctx = { madePrices = { [111] = 70 } } })
    check(p .. "planned with no gap", #meta.gaps == 0 and allSteps(steps, 11), #meta.gaps)
    steps, meta = run("cheapest", 1, 30, { U }, { prices = {} })
    check(p .. "without it a no-price gap", meta.gaps[1] and meta.gaps[1].reason == SC.GAP_NO_PRICE)
end)


section("no price: gap stage", function()
    local p = "no price: the gap stage carries what the window shows: "
    local steps, meta = run("cheapest", 1, 40, { U })
    local path = { targetSkill = 40, steps = steps, gaps = meta.gaps }
    local stages = Stages.Build(path, { prices = PRICES })
    local gap = stages[1] or {}
    check(p .. "a gap stage", gap.kind == "gap", gap.kind)
    check(p .. "its reason", gap.reason == "no price", gap.reason)
    check(p .. "its items", gap.items and gap.items[1] and gap.items[1].name == "MatU")
    check(p .. "one alternative", gap.alternatives and #gap.alternatives == 1, gap.alternatives and #gap.alternatives)
    local alt = gap.alternatives and gap.alternatives[1] or {}
    check(p .. "unpriced", alt.kind == "unpriced", alt.kind)
    check(p .. "its unpriced reagent", alt.unpricedNames and alt.unpricedNames[1] == "MatU")
    check(p .. "its recipe, colour, skill-ups", alt.recipe and alt.recipe.id == 11 and alt.color == "orange"
        and alt.expectedSkillups == 1)
    check(p .. "fee and unavailable", alt.fee == 0 and alt.unavailable == false)

    p = "no price: gap stage with greens: unpriced first: "
    LazyProf.db.profile.includeGreenRecipes = false
    local U50 = recipe(11, "U", 50, 70, 80, 90)
    local G = recipe(4, "G", 1, 10, 20, 52)
    steps, meta = run("cheapest", 1, 60, { U50, G }, { prices = { [104] = 100 } })
    stages = Stages.Build({ targetSkill = 60, steps = steps, gaps = meta.gaps }, { prices = { [104] = 100 } })
    local priced
    for _, s in ipairs(stages) do if s.kind == "gap" and s.reason == "no price" then priced = s end end
    check(p .. "a no price gap stage", priced ~= nil)
    local alts = priced and priced.alternatives or {}
    check(p .. "two alternatives", #alts == 2, #alts)
    check(p .. "unpriced U first", alts[1] and alts[1].kind == "unpriced" and alts[1].recipe.id == 11)
    check(p .. "then green G with its cost a point", alts[2] and alts[2].kind == "green" and alts[2].recipe.id == 4
        and alts[2].costPerPoint > 0 and alts[2].unpricedNames == nil)
    local noRecipe
    for _, s in ipairs(stages) do if s.kind == "gap" and s.reason == "no recipe" then noRecipe = s end end
    check(p .. "a no recipe gap stage has no alternatives", noRecipe and #(noRecipe.alternatives or {}) == 0)
end)


-- ===========================================================================
-- 11. What a gap knows: patterns that would cover it, recipes left out for a
--     long cooldown, green recipes that were not used
-- ===========================================================================
local function ids(list)
    local out = {}
    for _, entry in ipairs(list or { { recipe = { id = "none" } } }) do out[#out + 1] = entry.recipe.id end
    return table.concat(out, " ")
end
local function find(list, id)
    for _, entry in ipairs(list or {}) do if entry.recipe.id == id then return entry end end
    return nil
end
local function pattern(id, name, orange, yellow, green, gray, source)
    local r = recipe(id, name, orange, yellow, green, gray, { unlearned = true })
    r.source = source
    return r
end

section("patterns", function()
    local p = "patterns: "
    local prices = {}
    for id = 121, 140 do prices[id] = 100 end
    prices[128] = nil
    local all = {
        pattern(21, "Drop", 40, 50, 60, 70, { type = "drop", itemId = 9021 }),
        pattern(22, "World", 40, 50, 60, 70, { type = "world_drop", itemId = 9022 }),
        pattern(23, "Quest", 40, 50, 60, 70, { type = "quest" }),
        pattern(24, "Faction", 40, 50, 60, 70, { type = "reputation", cost = 500, itemId = 9024 }),
        pattern(25, "Unknown", 40, 50, 60, 70, { type = "unknown" }),
        pattern(26, "Nothing", 40, 50, 60, 70, nil),
        pattern(27, "Later", 52, 60, 70, 80, { type = "drop", itemId = 9027 }),
        -- Not patterns to look for:
        pattern(28, "Unpriced", 40, 50, 60, 70, { type = "drop", itemId = 9028 }),
        pattern(29, "Green", 20, 30, 38, 70, { type = "drop", itemId = 9029 }),
        pattern(30, "Favor", 40, 50, 60, 70, { type = "vendor", currency = { name = "Favor", amount = 3 } }),
        pattern(31, "Favor faction", 40, 50, 60, 70, { type = "reputation", currency = { name = "Favor", amount = 3 } }),
        pattern(32, "Discovery", 40, 50, 60, 70, { type = "discovery" }),
        pattern(33, "Other trainer", 40, 50, 60, 70, { type = "trainer", faction = "Nobody" }),
        pattern(34, "Over", 60, 70, 80, 90, { type = "drop", itemId = 9034 }),
    }
    all[#all + 1] = pattern(35, "Specialist", 40, 50, 60, 70, { type = "drop", itemId = 9035 })
    all[#all].specialization = { unknown = true }
    for _, strategyName in ipairs(STRATEGIES) do
        local _, meta = run(strategyName, 40, 60, all, { prices = prices })
        local gap = meta.gaps[1] or {}
        check(p .. strategyName .. ": one no recipe gap", #meta.gaps == 1 and gap.reason == "no recipe" and gap.to == 60)
        check(p .. strategyName .. ": those of the whole stretch, once each", ids(gap.patterns) == "21 22 23 24 25 26 27",
            ids(gap.patterns))
        local sources = {}
        for _, entry in ipairs(gap.patterns or {}) do sources[#sources + 1] = entry.source end
        check(p .. strategyName .. ": where they come from",
            table.concat(sources, " ") == "drop drop quest reputation unknown unknown drop", table.concat(sources, " "))
        local first = gap.patterns and gap.patterns[1] or {}
        check(p .. strategyName .. ": colour, chance and cost a point",
            first.color == "orange" and first.expectedSkillups == 1 and first.costPerPoint == 100)
        check(p .. strategyName .. ": nothing left out, no greens, no items",
            gap.leftOut and #gap.leftOut == 0 and gap.greens == nil and gap.items == nil)
    end
    local _, meta = run("cheapest", 40, 60, { all[8] }, { prices = {}, ctx = { madePrices = { [128] = 70 } } })
    check(p .. "a made price counts", ids(meta.gaps[1].patterns) == "28", ids(meta.gaps[1].patterns))

    -- Every reagent needs a price, whatever the bags hold: a run the stock
    -- covers in part, and the last piece of a stretch it covers whole.
    local cloth = pattern(36, "Cloth", 40, 50, 60, 70, { type = "drop" })
    cloth.reagents[2] = { itemId = 137, count = 1, name = "Thread" }
    for _, owned in ipairs({ 1, 2, 3, 500 }) do
        _, meta = run("cheapest", 40, 45, { cloth, pattern(37, "Unlock", 43, 50, 60, 70, { type = "trainer", faction = "Nobody" }) },
            { prices = { [137] = 100 }, inventory = { [136] = owned } })
        check(p .. owned .. " owned of a reagent without a price: not listed", ids(meta.gaps[1].patterns) == "",
            ids(meta.gaps[1].patterns))
    end
    _, meta = run("cheapest", 40, 45, { cloth }, { prices = { [136] = 50, [137] = 100 }, inventory = { [136] = 1 } })
    check(p .. "one owned of a priced reagent: listed", ids(meta.gaps[1].patterns) == "36", ids(meta.gaps[1].patterns))

    LazyProf.db.profile.suggestUnlearnedRecipes = false
    for _, strategyName in ipairs(STRATEGIES) do
        _, meta = run(strategyName, 40, 60, all, { prices = prices })
        check(p .. strategyName .. ": none with unlearned recipes switched off",
            meta.gaps[1] and meta.gaps[1].patterns and #meta.gaps[1].patterns == 0, ids(meta.gaps[1].patterns))
    end
    LazyProf.db.profile.suggestUnlearnedRecipes = true

    -- An obtainable recipe without a price beside them.
    local steps
    steps, meta = run("cheapest", 1, 40, { U, pattern(21, "Drop", 1, 20, 30, 40, { type = "drop" }) }, { prices = prices })
    local gap = meta.gaps[1] or {}
    check(p .. "a no price gap has them too", gap.reason == "no price" and ids(gap.patterns) == "21" and #steps == 0)
    check(p .. "and its old fields", ids(gap.candidates) == "11" and #gap.items == 1 and #gap.greens == 0)
end)

-- WoW Forever Tailoring on the bundled data. (Loads the addon anew: last.)
local World = require("scripts.lib.cooldownworld")
local MOON, ROBE, CUFFS, INFERNO, FELCLOTH_ROBE = World.MOONCLOTH_RECIPE, 22902, 1257487, 22868, 18451
local FELCLOTH_ROBE_PATTERN = 14506
local function world(o)
    o.prof, o.to, o.learned = "tailoring", 300, o.learned or "moon"
    if o.felcloth == nil then o.felcloth = 4700 end
    if o.mooncloth == nil then o.mooncloth = 210000 end
    o.felcloth, o.mooncloth = o.felcloth or nil, o.mooncloth or nil
    return World.run(o)
end
local function takes(r, itemId)
    for _, reagent in ipairs(r.reagents) do if reagent.itemId == itemId then return true end end
    return false
end
local function hasItem(gap, itemId)
    for _, item in ipairs(gap.items) do if item.itemId == itemId then return true end end
    return false
end
local function once(list)
    local seen = {}
    for _, entry in ipairs(list) do
        if seen[entry.recipe.id] then return false end
        seen[entry.recipe.id] = true
    end
    return true
end

for _, strategyName in ipairs(STRATEGIES) do
    section("cooldown gap " .. strategyName, function()
        local p = "cooldown gap " .. strategyName .. ": "
        local path, LP = world({ from = 280, profile = { strategy = strategyName } })
        local gap = path.gaps[1] or {}
        check(p .. "280-300, cooldown", #path.gaps == 1 and gap.reason == "cooldown" and gap.from == 280 and gap.to == 300)
        check(p .. "its material is Mooncloth only", gap.items and #gap.items == 1 and gap.items[1].itemId == World.MOONCLOTH
            and gap.items[1].name == "Mooncloth" and gap.items[1].seconds == 342000)
        local robe, moon = find(gap.leftOut, ROBE), find(gap.leftOut, MOON)
        check(p .. "the Robe is left out for it", robe and robe.itemId == World.MOONCLOTH and robe.name == "Mooncloth"
            and robe.seconds == 342000 and robe.color == "orange" and robe.expectedSkillups == 1)
        check(p .. "Mooncloth for its own cooldown", moon and moon.itemId == nil and moon.seconds == 342000)
        local obtainable = true
        for _, entry in ipairs(gap.leftOut or {}) do obtainable = obtainable and not entry.recipe._isUnavailable end
        check(p .. "only obtainable ones", obtainable and gap.leftOut and #gap.leftOut > 0)
        local inferno = find(gap.patterns, INFERNO)
        check(p .. "Inferno Gloves would help (drop)", inferno and inferno.source == "drop" and inferno.costPerPoint > 0)
        local later = find(gap.patterns, 1297120)
        check(p .. "one learnable only at 285 too", later and later.source == "reputation")
        local plain = true
        for _, entry in ipairs(gap.patterns or {}) do
            plain = plain and not LP.Cooldowns:Of(entry.recipe) and not takes(entry.recipe, World.MOONCLOTH)
                and #LP.StrategyCore.UnpricedReagents(entry.recipe, {}, path.prices, path.madePrices) == 0
        end
        check(p .. "no pattern takes Mooncloth or lacks a price", plain)
        local cuffs = find(gap.greens, CUFFS)
        check(p .. "Runecloth Cuffs among the greens", cuffs and cuffs.color == "green" and cuffs.costPerPoint > 0)
        check(p .. "each recipe once", once(gap.leftOut) and once(gap.patterns) and once(gap.greens))

        local stage = LP.Stages.Build(path, { prices = path.prices })[1]
        local order = {}
        for _, alt in ipairs(stage.alternatives) do
            if order[#order] ~= alt.kind then order[#order + 1] = alt.kind end
        end
        check(p .. "the stage: patterns, greens, left out", table.concat(order, " ") == "pattern green leftOut",
            table.concat(order, " "))
        check(p .. "the stage has all of them", #stage.alternatives == #gap.patterns + #gap.greens + #gap.leftOut
            and #stage.patterns == #gap.patterns and #stage.leftOut == #gap.leftOut)
    end)
end

section("cooldown gap, unlearned recipes switched off", function()
    local path = world({ from = 280, learned = "trainer", patterns = 400000, profile = { suggestUnlearnedRecipes = false } })
    local listed = path.gaps[1] and path.gaps[1].patterns
    check("unlearned recipes switched off: no pattern that is for sale would help", listed and #listed == 0, ids(listed))
end)

section("cooldown gap, few chances left", function()
    -- From 293 the Cuffs (grey at 295) are under the bridge's floor.
    local path = world({ from = 293 })
    local cuffs = find(path.gaps[1] and path.gaps[1].greens, CUFFS)
    check("cooldown gap at 293: the Cuffs whatever their chance",
        cuffs and cuffs.expectedSkillups < LazyProf.Constants.BRIDGE_MIN_CHANCE, cuffs and cuffs.expectedSkillups)
    path = world({ from = 280, felcloth = false })
    check("Felcloth unpriced: no pattern that takes it", find(path.gaps[1].patterns, FELCLOTH_ROBE) == nil
        and find(path.gaps[1].patterns, INFERNO) ~= nil)
end)

section("no price where the bridge is held back", function()
    local p = "no price, bridge held: "
    local path = world({ from = 280, felcloth = false, patterns = { [FELCLOTH_ROBE_PATTERN] = 50000 } })
    local gap = path.gaps[1] or {}
    check(p .. "no price from 280", gap.reason == "no price" and gap.from == 280, gap.reason)
    check(p .. "Felcloth Robe lacks it", find(gap.candidates, FELCLOTH_ROBE) and hasItem(gap, World.FELCLOTH))
    check(p .. "Runecloth Cuffs among the greens", find(gap.greens, CUFFS) ~= nil, ids(gap.greens))
    check(p .. "the Robe is left out", find(gap.leftOut, ROBE) ~= nil)
    check(p .. "Mooncloth is not among the reagents without a price", not hasItem(gap, World.MOONCLOTH))
end)


print(string.format("\n%d/%d checks passed", total - failures, total))
os.exit(failures == 0 and 0 or 1)
