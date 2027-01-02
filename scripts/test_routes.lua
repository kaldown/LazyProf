-- scripts/test_routes.lua
--
-- The route the planner keeps. Cheapest ranks recipes by what a craft costs
-- after what it sells for and builds candidate routes (market prices / ranked
-- with sale value), keeping the one the player pays least for - so no route
-- is dearer for the player than the market-price route.
--
-- Run from the addon root:  lua5.1 scripts/test_routes.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")
local T = require("scripts.lib.check").new()

local STRATEGY_FILES = {
    "Core/Constants.lua",
    "Core/Utils.lua",
    "Core/Client/Family.lua",
    "Core/Client/Classic.lua",
    "Core/Config.lua",
    "Core/CharStore.lua",
    "Modules/Recipes/Availability.lua",
    "Modules/Recipes/Cooldowns.lua",
    "Modules/Pathfinder/Pins.lua",
    "Modules/Pathfinder/StrategyCore.lua",
    "Modules/Pathfinder/RouteSearch.lua",
    "Modules/Pathfinder/Strategies/Cheapest.lua",
    "Modules/Pathfinder/Strategies/Fastest.lua",
}

-- A fresh addon with synthetic recipes. An unlearned recipe is obtainable
-- when the fixture gives it a `_testSource` (what availability would resolve).
local function load(files)
    harness.stubWow({ interface = 11508 })
    local LazyProf = harness.loadLazyProf(files or STRATEGY_FILES)
    LazyProf.RecipeAvailability.IsRecipeAvailable = function(_, recipe)
        return recipe._testSource ~= nil, recipe._testSource
    end
    return LazyProf
end

local function recipe(id, name, opts)
    opts = opts or {}
    return {
        id = id, name = name, itemId = opts.itemId, learned = not opts.source,
        skillRequired = opts.required or opts.orange or 100,
        skillRange = { orange = opts.orange or 100, yellow = opts.yellow or 120,
                       green = opts.green or 130, gray = opts.gray or 140 },
        reagents = opts.reagents,
        _testSource = opts.source,
    }
end

local function run(LazyProf, strategyName, from, to, recipes, inventory, prices, ctx)
    local strategy = LazyProf.PathfinderStrategies[strategyName]
    LazyProf.db.profile.strategy = strategyName
    LazyProf.RecipeAvailability:BeginRecalc()
    local steps, meta = strategy:Calculate(from, to, recipes, inventory or {}, prices, 0, {}, ctx)
    LazyProf.RecipeAvailability:EndRecalc()
    return steps, meta
end

local function onlyRecipe(steps)
    local id
    for _, step in ipairs(steps) do
        if id and step.recipe.id ~= id then return "mixed" end
        id = step.recipe.id
    end
    return id
end

-- The owner's example: two recipes need the same leather, one sells for 30s
-- more but its pattern has to be bought.
local LEATHER = 10
local function example()
    local gauntlets = recipe(1, "Wicked Leather Gauntlets", { itemId = 501,
        reagents = { { itemId = LEATHER, count = 4, name = "Leather" } } })
    local shoes = recipe(2, "Blue Suede Shoes", { itemId = 502,
        reagents = { { itemId = LEATHER, count = 4, name = "Leather" } },
        source = { type = "ah", price = 20000, source = "TSM" } })
    return { gauntlets, shoes }, { [LEATHER] = 1000 }, { [1] = 500, [2] = 3500 }
end

T.section("ranking by cost after the sale", function()
    local LazyProf = load()
    local recipes, prices, sale = example()

    local steps = run(LazyProf, "cheapest", 100, 120, recipes, {}, prices)
    T.eq("without sale values the learned recipe is cheaper", onlyRecipe(steps), 1)
    T.check("and steps carry no sale fields", steps[1].saleEach == nil and steps[1].sale == nil)

    recipes = example()
    steps = run(LazyProf, "cheapest", 100, 120, recipes, {}, prices, { rankSale = sale, sale = sale })
    T.eq("with sale values the one that sells for more wins, pattern included", onlyRecipe(steps), 2)
    T.eq("a step carries what one craft sells for", steps[1].saleEach, 3500)
    T.eq("and the amount for its crafts", steps[1].sale, 3500 * steps[1].quantity)

    -- Sale values known but not offered for ranking: the route does not move,
    -- the steps still say what they sell for.
    recipes = example()
    steps = run(LazyProf, "cheapest", 100, 120, recipes, {}, prices, { rankSale = {}, sale = sale })
    T.eq("not offered for ranking: the route does not move", onlyRecipe(steps), 1)
    T.eq("the steps still carry the sale value", steps[1].saleEach, 500)

    -- Fastest ignores cost and sale alike, and still carries the value.
    recipes = example()
    steps = run(LazyProf, "fastest", 100, 120, recipes, {}, prices, { rankSale = sale, sale = sale })
    T.check("fastest: steps carry the sale value of their recipe",
        steps[1].saleEach == sale[steps[1].recipe.id])
end)

T.section("ranking: equal scores are ordered by recipe id", function()
    local LazyProf = load()
    local SC = LazyProf.StrategyCore
    local prices = { [40] = 100 }
    local function pair()
        local opts = { yellow = 130, green = 140, gray = 150,
                       reagents = { { itemId = 40, count = 1, name = "Reagent" } } }
        return recipe(7, "Seven", opts), recipe(3, "Three", opts)
    end

    local r7, r3 = pair()
    local steps = run(LazyProf, "cheapest", 100, 110, { r7, r3 }, {}, prices)
    T.eq("input order 7,3: recipe 3 first", steps[1].recipe.id, 3)

    r7, r3 = pair()
    steps = run(LazyProf, "cheapest", 100, 110, { r3, r7 }, {}, prices)
    T.eq("input order 3,7: recipe 3 first", steps[1].recipe.id, 3)
    T.eq("alternatives in id order", steps[1].alternatives[1].recipe.id, 3)
    T.eq("alternatives in id order (second)", steps[1].alternatives[2].recipe.id, 7)

    T.check("Better is total",
        type(SC.Better) == "function"
        and SC.Better({ recipe = { id = 3 }, score = 1 }, { recipe = { id = 7 }, score = 1 })
        and not SC.Better({ recipe = { id = 7 }, score = 1 }, { recipe = { id = 3 }, score = 1 }))
end)

T.section("the zero floor", function()
    local LazyProf = load()
    local cheapest = LazyProf.PathfinderStrategies.cheapest
    local mat = { { itemId = 20, count = 1, name = "Mat" } }
    -- At skill 100: O is orange (chance 1), Y is half way from yellow to grey (chance 0.5).
    local orange = recipe(1, "O", { orange = 100, yellow = 150, green = 160, gray = 170, reagents = mat })
    local yellow = recipe(2, "Y", { orange = 80, yellow = 90, green = 105, gray = 110, required = 80, reagents = mat })
    local prices = { [20] = 100 }
    local ctx = { rankSale = { [1] = 300, [2] = 300 } }
    T.eq("fixture: Y's chance is one half", cheapest:GetExpectedSkillups(yellow, 100, 0), 0.5)
    local scoreO = cheapest:ScoreRecipe(orange, 100, 200, {}, prices, 0, {}, ctx)
    local scoreY = cheapest:ScoreRecipe(yellow, 100, 200, {}, prices, 0, {}, ctx)
    T.check("a recipe that pays for itself does not win by having the lower chance", scoreO < scoreY,
        tostring(scoreO) .. " vs " .. tostring(scoreY))
    T.check("its cost is floored at zero, not negative", scoreY > -1 and scoreO > -1)

    -- A sale value below the cost is simply taken off.
    local part = cheapest:ScoreRecipe(orange, 100, 200, {}, prices, 0, {}, { rankSale = { [1] = 40 } })
    local full = cheapest:ScoreRecipe(orange, 100, 200, {}, prices, 0, {})
    T.eq("a smaller sale value comes off the cost per skill-up", full - part, 40)
    T.eq("no context: the score is the old one", cheapest:ScoreRecipe(orange, 100, 200, {}, prices, 0, {}, nil), full)
    T.eq("an empty context: the same", cheapest:ScoreRecipe(orange, 100, 200, {}, prices, 0, {}, {}), full)
end)

-- Recipes that pay for themselves (ruling P130). Their cost after the sale is
-- zero, so the zero floor cannot tell them apart; they are ranked by what one
-- craft leaves the player - per craft, never per skill-up, so a lower chance
-- never helps - and only then by the old score (range, chance).
T.section("recipes that pay for themselves", function()
    local LazyProf = load()
    local mat = { { itemId = 20, count = 1, name = "Mat" } }
    local function pair(yellowSale)
        -- At 100: O orange (chance 1), Y yellow (chance 0.5); both cost 100.
        local o = recipe(1, "O", { itemId = 601, orange = 100, yellow = 150, green = 160, gray = 170, reagents = mat })
        local y = recipe(2, "Y", { itemId = 602, orange = 80, yellow = 90, green = 105, gray = 110, required = 80,
            reagents = mat })
        return { o, y }, { [1] = 300, [2] = yellowSale }
    end
    local prices = { [20] = 100 }
    local function first(recipes, values)
        local steps = run(LazyProf, "cheapest", 100, 101, recipes, {}, prices, { rankSale = values, sale = values })
        return steps[1].recipe.id, steps[1].alternatives
    end
    local recipes, values = pair(300)
    local id = first(recipes, values)
    T.eq("both leave 200 a craft: the higher chance first, as before", id, 1)
    recipes, values = pair(500)
    local alts
    id, alts = first(recipes, values)
    T.eq("Y leaves 400 a craft, O 200: Y first, although its chance is lower", id, 2)
    T.eq("and the list of alternatives in that order", alts[1].recipe.id .. "," .. alts[2].recipe.id, "2,1")
    -- (A score is the cost per skill-up, zero here, plus the old range and
    -- chance tie-breakers, which are a little below zero.)
    T.check("the scores are what they were: zero cost plus the old tie-breakers, Y's the worse",
        alts[1].score > -1 and alts[2].score > -1 and alts[1].score > alts[2].score)

    -- A recipe that costs something comes after every one that costs nothing.
    local dear = recipe(3, "D", { itemId = 603, orange = 100, yellow = 150, green = 160, gray = 170,
        reagents = { { itemId = 21, count = 1, name = "Cheap" } } })
    recipes = pair(500)
    recipes[3] = dear
    local steps = run(LazyProf, "cheapest", 100, 101, recipes, {}, { [20] = 100, [21] = 1 },
        { rankSale = { [1] = 300, [2] = 500 }, sale = { [1] = 300, [2] = 500 } })
    local order = {}
    for _, alt in ipairs(steps[1].alternatives) do order[#order + 1] = alt.recipe.id end
    T.eq("one copper a craft is dearer than paying for itself", table.concat(order, ","), "2,1,3")

    -- Property: for a recipe that pays for itself, a lower chance never moves
    -- it ahead of a competitor. R and R2 differ only in their yellow point,
    -- so at 100 R2's chance is far lower while every other number is the same
    -- (grey point, skill points left, cost, sale, fee). R is unlearned with a
    -- 10000 fee: spread over its crafts, the fee per craft would shrink as the
    -- chance falls (R2 needs about 513 crafts to grey, R about 214) and put
    -- R2 ahead of C; spread over the 40 skill points left it does not.
    local function trio(yellow)
        local c = recipe(1, "C", { itemId = 611, orange = 100, yellow = 150, green = 160, gray = 170, reagents = mat })
        local r = recipe(2, "R", { itemId = 612, orange = 0, yellow = yellow, green = 120, gray = 140, required = 1,
            reagents = mat, source = { type = "trainer", cost = 10000 } })
        return { c, r }
    end
    local trioSale = { [1] = 300, [2] = 330 }
    local ahead = {}
    for _, yellow in ipairs({ 90, 60, 20 }) do
        local list = trio(yellow)
        local chance = LazyProf.PathfinderStrategies.cheapest:GetExpectedSkillups(list[2], 100, 0)
        local steps2 = run(LazyProf, "cheapest", 100, 101, list, {}, prices, { rankSale = trioSale, sale = trioSale })
        ahead[#ahead + 1] = string.format("%.2f:%s", chance, steps2[1].recipe.id == 2 and "R" or "C")
    end
    T.eq("R never gets ahead of C as its chance falls", table.concat(ahead, " "), "0.80:C 0.50:C 0.33:C")
end)

T.section("no sale values: the planner's output is unchanged", function()
    local CraftLib = harness.loadCraftLib(16001, { camelot = true })
    local LazyProf = harness.loadLazyProf(STRATEGY_FILES)
    local prof = CraftLib:GetProfession("tailoring")
    local function fresh()
        local recipes = LazyProf.Utils.DeepCopy(prof.recipes)
        for _, r in ipairs(recipes) do r.learned = false end
        return recipes
    end
    local prices = harness.priceTable(fresh())
    local function text(ctx)
        local steps, meta = run(LazyProf, "cheapest", 1, 300, fresh(), {}, prices, ctx)
        return harness.formatSteps(steps, meta)
    end
    local f = assert(io.open("scripts/snapshots/forever_tailoring_1_300_cheapest.txt", "r"))
    local snapshot = f:read("*a")
    f:close()
    T.check("no context: the snapshot", text(nil) == snapshot)
    T.check("an empty context: the snapshot", text({}) == snapshot)
    T.check("empty sale tables: the snapshot", text({ rankSale = {}, sale = {} }) == snapshot)
end)

-- Owned stock in the scoring ------------------------------------------------------

T.section("stock scoring: nothing owned is the old score, to the last bit", function()
    local LazyProf = load()
    local cheapest = LazyProf.PathfinderStrategies.cheapest
    local Utils = LazyProf.Utils
    local prices = { [61] = 33.3, [62] = 0.7, [63] = 1234.5 }
    local recipes = {
        recipe(1, "One", { reagents = { { itemId = 61, count = 3 }, { itemId = 62, count = 7 } } }),
        recipe(2, "Two", { yellow = 104, green = 112, gray = 121, reagents = { { itemId = 63, count = 1 }, { itemId = 61, count = 2 } } }),
        recipe(3, "Three", { orange = 90, yellow = 95, green = 108, gray = 131, required = 90,
            reagents = { { itemId = 62, count = 11 } } }),
    }
    -- The score as it was computed before stock was scored against the run.
    local function old(r, skill, target)
        local actualCost = 0
        for _, reagent in ipairs(r.reagents) do
            local price = prices[reagent.itemId]
            local toBuy = math.max(0, reagent.count - 0)
            actualCost = actualCost + (price * toBuy)
        end
        local expected = Utils.SkillAfterCraft(skill, r.skillRange) - skill
        local costPerSkillup = actualCost / expected
        local rangeBonus = 0
        if r.skillRange.gray > skill then
            rangeBonus = -(math.min(r.skillRange.gray, target) - skill) * 0.001
        end
        return costPerSkillup + rangeBonus + (-expected / 100)
    end
    local same = true
    local detail = ""
    for _, r in ipairs(recipes) do
        for _, skill in ipairs({ 100, 103.25, 107.5 }) do
            for _, inventory in ipairs({ {}, { [61] = 0, [62] = 0, [63] = 0 } }) do
                local got = cheapest:ScoreRecipe(r, skill, 150, inventory, prices, 0, {}, { recipes = recipes })
                local want = old(r, skill, 150)
                if got ~= want then
                    same = false
                    detail = string.format("%s at %s: %.17g vs %.17g", r.name, tostring(skill), got, want)
                end
            end
        end
    end
    T.check("every score equals the old formula exactly", same, detail)
end)

T.section("stock scoring: against the whole run, not one craft", function()
    local LazyProf = load()
    local X, Y = 70, 71
    local function fixture()
        return {
            recipe(1, "A", { yellow = 130, green = 140, gray = 150, reagents = { { itemId = X, count = 1, name = "X" } } }),
            recipe(2, "B", { yellow = 130, green = 140, gray = 150, reagents = { { itemId = Y, count = 1, name = "Y" } } }),
        }
    end
    local prices = { [X] = 100, [Y] = 300 }

    -- Stock for a single craft of the dear recipe does not make a run of five look free.
    local steps = run(LazyProf, "cheapest", 100, 110, fixture(), { [Y] = 1 }, prices)
    T.eq("one Y owned: the route does not move", onlyRecipe(steps), 1)
    T.eq("fixture: a run is five crafts", steps[1].quantity, 5)
    local altB
    for _, alt in ipairs(steps[1].alternatives) do
        if alt.recipe.id == 2 then altB = alt end
    end
    T.eq("the other recipe's shown cost per craft counts the run: 4 of 5 bought", altB.craftCost, 300 * 4 / 5)
    for _, alt in ipairs(steps[1].alternatives) do
        if alt.recipe.id == 1 then T.eq("nothing owned of X: its cost per craft is its price", alt.craftCost, 100) end
    end

    -- Three owned: two of five bought is 120 a craft, still dearer than 100.
    steps = run(LazyProf, "cheapest", 100, 110, fixture(), { [Y] = 3 }, prices)
    T.eq("three Y owned: still the cheap recipe", onlyRecipe(steps), 1)

    -- Four owned: one of five bought is 60 a craft: the stock is worth using.
    steps = run(LazyProf, "cheapest", 100, 110, fixture(), { [Y] = 4 }, prices)
    T.eq("four Y owned: the first run uses them", steps[1].recipe.id, 2)
    T.eq("and what it pays is the one missing", steps[1].totalCost, 300)
    T.eq("the next run is back on the cheap recipe", steps[2].recipe.id, 1)

    -- Ten owned cover two runs; the third has nothing left.
    steps = run(LazyProf, "cheapest", 100, 115, fixture(), { [Y] = 10 }, prices)
    T.eq("ten Y owned: first run", steps[1].recipe.id, 2)
    T.eq("ten Y owned: second run", steps[2].recipe.id, 2)
    T.eq("ten Y owned: the third run has no stock left", steps[3].recipe.id, 1)
    T.eq("the stocked runs cost nothing", steps[1].totalCost + steps[2].totalCost, 0)

    -- The shared helper: an unpriced reagent counts as zero and is flagged.
    local cheapest = LazyProf.PathfinderStrategies.cheapest
    local odd = recipe(3, "Odd", { reagents = { { itemId = X, count = 2 }, { itemId = 999, count = 1 } } })
    local cost, priced = LazyProf.StrategyCore.ReagentCostPerCraft(cheapest, odd, 100, 110, {}, prices, 0, { recipes = { odd } })
    T.eq("unpriced reagent: the priced part", cost, 200)
    T.check("unpriced reagent: flagged", priced == false)
    T.eq("and the score stays out of reach", cheapest:ScoreRecipe(odd, 100, 110, {}, prices, 0, {}, { recipes = { odd } }), math.huge)
    cost, priced = LazyProf.StrategyCore.ReagentCostPerCraft(cheapest, fixture()[1], 100, 110, {}, prices, 0, { recipes = fixture() })
    T.check("all priced", priced == true and cost == 100)

    -- A reagent without a price that the stock covers for the whole run costs
    -- nothing and does not block the recipe; a part that must be bought does.
    local unpricedOwned = recipe(4, "Owned odd", { reagents = { { itemId = X, count = 1 }, { itemId = 999, count = 1 } } })
    cost, priced = LazyProf.StrategyCore.ReagentCostPerCraft(cheapest, unpricedOwned, 100, 110, { [999] = 500 }, prices, 0,
        { recipes = { unpricedOwned } })
    T.check("unpriced but owned for the whole run: priced", priced == true and cost == 100, tostring(cost))
    cost, priced = LazyProf.StrategyCore.ReagentCostPerCraft(cheapest, unpricedOwned, 100, 110, { [999] = 3 }, prices, 0,
        { recipes = { unpricedOwned } })
    -- Owned for some crafts but not the whole run: the run is capped at what
    -- the stock covers and the cost is worked out over those crafts.
    local cap
    cost, priced, cap = LazyProf.StrategyCore.ReagentCostPerCraft(cheapest, unpricedOwned, 100, 110, { [999] = 3 }, prices, 0,
        { recipes = { unpricedOwned } })
    T.check("unpriced and only partly owned: priced over the stock", priced == true and cap == 3 and cost == 100,
        tostring(priced) .. " " .. tostring(cap) .. " " .. tostring(cost))
    -- Owned for less than one craft: not priced.
    local unpricedTwo = recipe(5, "Two odd", { reagents = { { itemId = X, count = 1 }, { itemId = 999, count = 2 } } })
    cost, priced, cap = LazyProf.StrategyCore.ReagentCostPerCraft(cheapest, unpricedTwo, 100, 110, { [999] = 1 }, prices, 0,
        { recipes = { unpricedTwo } })
    T.check("unpriced and owned for less than one craft: not priced", priced == false and cap == nil)

    -- Nothing owned (or zero counts): the run's quantity is never needed.
    local noQuantity = setmetatable({ CalculateQuantity = function() error("quantity asked for with nothing owned") end },
        { __index = cheapest })
    local ok, err = pcall(function()
        for _, inventory in ipairs({ {}, { [X] = 0, [Y] = 0 } }) do
            local c = LazyProf.StrategyCore.ReagentCostPerCraft(noQuantity, fixture()[2], 100, 110, inventory, prices, 0,
                { recipes = fixture() })
            assert(c == 300, "cost " .. tostring(c))
        end
    end)
    T.check("nothing owned: price x count without working out a quantity", ok, err)

    -- The run's quantity honours the recipe list: a recipe unlocking at 102
    -- cuts the run to two crafts, which two owned Y cover.
    local function withUnlock()
        local recipes = fixture()
        recipes[#recipes + 1] = recipe(5, "Later", { orange = 102, required = 102, yellow = 130, green = 140, gray = 150,
            reagents = { { itemId = 74, count = 1, name = "W" } } })
        return recipes
    end
    local unlockPrices = { [X] = 100, [Y] = 300, [74] = 5000 }
    local list = withUnlock()
    cost = LazyProf.StrategyCore.ReagentCostPerCraft(cheapest, list[2], 100, 110, { [Y] = 2 }, unlockPrices, 0, { recipes = list })
    T.eq("a run cut short by a recipe unlock: two owned cover it", cost, 0)
    steps = run(LazyProf, "cheapest", 100, 110, withUnlock(), { [Y] = 2 }, unlockPrices)
    T.check("and the route uses them for that short run", steps[1].recipe.id == 2 and steps[1].quantity == 2,
        tostring(steps[1].recipe.id) .. " x" .. tostring(steps[1].quantity))

    -- The racial bonus moves the colour change that ends a run: a recipe
    -- yellow at 104 runs four crafts from 100, five with a bonus of 15.
    local short = recipe(6, "Short", { yellow = 104, green = 110, gray = 120, reagents = { { itemId = Y, count = 1, name = "Y" } } })
    cost = LazyProf.StrategyCore.ReagentCostPerCraft(cheapest, short, 100, 130, { [Y] = 4 }, prices, 0, { recipes = { short } })
    T.eq("no bonus: four crafts, four owned", cost, 0)
    cost = LazyProf.StrategyCore.ReagentCostPerCraft(cheapest, short, 100, 130, { [Y] = 4 }, prices, 15, { recipes = { short } })
    T.eq("bonus 15: five crafts, one of them bought", cost, 300 * 1 / 5)

    -- The quantity of a recipe is worked out once per scoring pass (it is
    -- needed for the score and for the shown cost), plus once for the chosen run.
    local calls = 0
    local original = cheapest.CalculateQuantity
    cheapest.CalculateQuantity = function(self, r, skill, ...)
        if r.id == 2 and skill == 100 then calls = calls + 1 end
        return original(self, r, skill, ...)
    end
    run(LazyProf, "cheapest", 100, 105, fixture(), { [Y] = 5 }, prices)
    cheapest.CalculateQuantity = original
    T.eq("quantity worked out once for scoring and once for the run", calls, 2)
end)

T.section("stock scoring: the next recipe unlock is found per skill, and it is the nearest", function()
    local LazyProf = load()
    local X, Y = 70, 71
    local function fixture()
        return {
            recipe(1, "A", { yellow = 130, green = 140, gray = 150, reagents = { { itemId = X, count = 1, name = "X" } } }),
            recipe(2, "B", { yellow = 130, green = 140, gray = 150, reagents = { { itemId = Y, count = 1, name = "Y" } } }),
            recipe(5, "At 102", { orange = 102, required = 102, yellow = 130, green = 140, gray = 150,
                reagents = { { itemId = 74, count = 1, name = "W" } } }),
            recipe(6, "At 104", { orange = 104, required = 104, yellow = 130, green = 140, gray = 150,
                reagents = { { itemId = 74, count = 1, name = "W" } } }),
        }
    end
    local prices = { [X] = 100, [Y] = 300, [74] = 5000 }
    local steps = run(LazyProf, "cheapest", 100, 110, fixture(), { [Y] = 1 }, prices)
    local function costOfB(step)
        for _, alt in ipairs(step.alternatives) do
            if alt.recipe.id == 2 then return alt.craftCost end
        end
    end
    T.check("fixture: runs are cut at 102 and at 104", steps[1].skillEnd == 102 and steps[2].skillEnd == 104)
    T.eq("at 100 the nearest unlock (102) cuts the run to two crafts: one of two bought", costOfB(steps[1]), 300 * 1 / 2)
    T.eq("at 102 the unlock is looked up again (104): again one of two bought", costOfB(steps[2]), 300 * 1 / 2)
    T.eq("at 104 no unlock is left: a run of five, four bought", costOfB(steps[3]), 300 * 4 / 5)

    -- Both strategies: a known next unlock gives the same quantity as walking the list.
    local same = true
    for _, name in ipairs({ "cheapest", "fastest" }) do
        local strategy = LazyProf.PathfinderStrategies[name]
        local list = fixture()
        for _, r in ipairs(list) do
            for _, skill in ipairs({ 100, 101.5, 102, 103, 104, 108 }) do
                local unlock = false
                for _, other in ipairs(list) do
                    if other.skillRequired > skill and (not unlock or other.skillRequired < unlock) then unlock = other.skillRequired end
                end
                if strategy:CalculateQuantity(r, skill, 120, list, 0) ~= strategy:CalculateQuantity(r, skill, 120, list, 0, unlock) then
                    same = false
                end
            end
        end
    end
    T.check("a known next unlock gives the same quantity as walking the recipe list", same)
end)

T.section("stock scoring: only a bridge pass is scored as a bridge", function()
    local LazyProf = load()
    local X, Y = 70, 71
    LazyProf.db.profile.includeGreenRecipes = true   -- green recipes are ordinary candidates: no bridge
    local function greens()
        return {
            recipe(1, "G1", { orange = 60, required = 60, yellow = 80, green = 100, gray = 120, reagents = { { itemId = X, count = 1, name = "X" } } }),
            recipe(2, "G2", { orange = 60, required = 60, yellow = 80, green = 100, gray = 120, reagents = { { itemId = Y, count = 1, name = "Y" } } }),
        }
    end
    local prices = { [X] = 100, [Y] = 300 }
    local full = LazyProf.PathfinderStrategies.cheapest:CalculateQuantity(greens()[2], 114, 125, greens(), 0)
    local steps = run(LazyProf, "cheapest", 114, 125, greens(), { [Y] = 20 }, prices)
    T.check("fixture: not a bridge step", not steps[1].bridge)
    local shown
    for _, alt in ipairs(steps[1].alternatives) do
        if alt.recipe.id == 2 then shown = alt.craftCost end
    end
    T.eq("an ordinary pass counts the stock against the full run", shown, 300 * (full - 20) / full)
    LazyProf.db.profile.includeGreenRecipes = false
end)

T.section("stock scoring: a green bridge is scored by the crafts it really gets", function()
    local LazyProf = load()
    local X, Y = 70, 71
    LazyProf.db.profile.includeGreenRecipes = false
    local function bridge()
        return {
            recipe(1, "G1", { orange = 60, required = 60, yellow = 80, green = 100, gray = 120, reagents = { { itemId = X, count = 1, name = "X" } } }),
            recipe(2, "G2", { orange = 60, required = 60, yellow = 80, green = 100, gray = 120, reagents = { { itemId = Y, count = 1, name = "Y" } } }),
        }
    end
    local prices = { [X] = 100, [Y] = 300 }
    local steps = run(LazyProf, "cheapest", 114, 125, bridge(), {}, prices)
    T.check("fixture: a bridge step", steps[1].bridge == true)
    T.eq("fixture: nothing owned, the cheap recipe bridges", steps[1].recipe.id, 1)
    local crafts = steps[1].quantity
    T.check("fixture: the bridge is cut short of the full run",
        crafts < LazyProf.PathfinderStrategies.cheapest:CalculateQuantity(bridge()[2], 114, 125, bridge(), 0))

    -- Stock that covers every craft the bridge really makes: free, so it is used.
    steps = run(LazyProf, "cheapest", 114, 125, bridge(), { [Y] = crafts }, prices)
    T.eq("stock covering the cut run is used", steps[1].recipe.id, 2)
    T.eq("and costs nothing", steps[1].totalCost, 0)
end)

-- Candidate routes ---------------------------------------------------------------

local ROUTE_FILES = {}
for _, file in ipairs(STRATEGY_FILES) do ROUTE_FILES[#ROUTE_FILES + 1] = file end
ROUTE_FILES[#ROUTE_FILES + 1] = "Modules/Pricing/SaleValue.lua"
ROUTE_FILES[#ROUTE_FILES + 1] = "Modules/Pathfinder/MaterialResolver.lua"
ROUTE_FILES[#ROUTE_FILES + 1] = "Modules/Pathfinder/Pathfinder.lua"

-- The planner with nothing craftable and every price a real one.
local function loadRoutes()
    local LazyProf = load(ROUTE_FILES)
    _G.CraftLib = { GetRecipeByProduct = function() return nil end }
    LazyProf.Client.PlayerSkill = function() return 0 end
    LazyProf.Client.GetItemInfo = function() return nil end
    LazyProf.PriceManager = {
        PeekPriceInfo = function() return { price = 1, source = "TSM" } end,
        IsRealSource = function(info) return info ~= nil and info.source == "TSM" end,
        MarketPrice = function() return nil end,
    }
    return LazyProf
end

local function plan(LazyProf, strategyName, from, to, recipes, prices, sale, inventory, breakdown, strategy, pins, previous,
                    racialBonus)
    LazyProf.db.profile.strategy = strategyName
    LazyProf.RecipeAvailability:BeginRecalc()
    local steps, meta, route = LazyProf.Pathfinder:PlanRoutes({
        strategy = strategy or LazyProf.PathfinderStrategies[strategyName], strategyName = strategyName,
        startSkill = from, targetSkill = to, recipes = recipes, prices = prices, racialBonus = racialBonus or 0,
        pins = pins or {},
        inventory = inventory or {}, sourceBreakdown = breakdown or {}, sale = sale, previous = previous,
    })
    LazyProf.RecipeAvailability:EndRecalc()
    return steps, meta, route
end

local function candidate(route, key)
    for _, c in ipairs(route.candidates) do
        if c.key == key then return c end
    end
end

T.section("candidates: the owner's example", function()
    local LazyProf = loadRoutes()
    local recipes, prices, values = example()
    local steps, meta, route = plan(LazyProf, "cheapest", 100, 120, recipes, prices, { values = values, rank = values })
    T.eq("three candidates: the searched one is the third", #route.candidates, 3)
    T.eq("the first is the market-price route", route.candidates[1].key, "market")
    T.eq("the second ranks with sale values", route.candidates[2].key, "sale")
    T.eq("market route: 80000 of leather, ten gauntlets' worth back twice over", candidate(route, "market").net, 80000 - 20 * 500)
    T.eq("market route: what is spent", candidate(route, "market").spend, 80000)
    T.eq("market route: what comes back", candidate(route, "market").sale, 10000)
    T.eq("sale route: leather and the pattern, less twenty shoes", candidate(route, "sale").net, 80000 + 20000 - 20 * 3500)
    T.eq("the cheaper one for the player is kept", route.kept, "sale")
    T.eq("and its steps are returned", onlyRecipe(steps), 2)
    T.check("with its meta", meta.complete == true and #meta.gaps == 0)
    T.check("both are eligible", candidate(route, "market").eligible and candidate(route, "sale").eligible)
    T.eq("no gaps: no gap length", candidate(route, "sale").gapLength, 0)
end)

T.section("candidates: costed with what the player owns", function()
    local LazyProf = loadRoutes()
    -- A: X at 100, sells 10. B: Y at 150, sells 80. Ranked with sale values B
    -- nets less per craft (70 against 90), so with nothing owned it wins.
    local function fixture()
        return {
            recipe(1, "A", { itemId = 701, reagents = { { itemId = 50, count = 1, name = "X" } } }),
            recipe(2, "B", { itemId = 702, reagents = { { itemId = 51, count = 1, name = "Y" } } }),
        }
    end
    local prices = { [50] = 100, [51] = 150 }
    local values = { [1] = 10, [2] = 80 }
    local steps, _, route = plan(LazyProf, "cheapest", 100, 120, fixture(), prices, { values = values, rank = values })
    T.eq("nothing owned: market route", candidate(route, "market").net, 20 * 100 - 20 * 10)
    T.eq("nothing owned: sale route", candidate(route, "sale").net, 20 * 150 - 20 * 80)
    T.eq("nothing owned: the sale route is kept", route.kept, "sale")

    -- Twenty X in the bags: the market route costs nothing now.
    steps, _, route = plan(LazyProf, "cheapest", 100, 120, fixture(), prices, { values = values, rank = values },
        { [50] = 20 }, { [50] = { bags = 20 } })
    T.eq("stock owned: the market route only sells", candidate(route, "market").net, -200)
    T.eq("stock owned: nothing is spent on it", candidate(route, "market").spend, 0)
    T.eq("stock owned: the sale route still buys everything", candidate(route, "sale").net, 1400)
    T.eq("stock owned: the market route is kept", route.kept, "market")
    T.eq("and returned", onlyRecipe(steps), 1)
end)

T.section("candidates: pins hold in every candidate", function()
    local LazyProf = loadRoutes()
    local recipes, prices, values = example()
    local pins = {}
    LazyProf.Pins.Add(pins, 100, 120, 1)
    local steps, _, route = plan(LazyProf, "cheapest", 100, 120, recipes, prices, { values = values, rank = values },
        nil, nil, nil, pins)
    T.eq("three candidates are still built", #route.candidates, 3)
    T.eq("the pinned recipe in the market route", candidate(route, "market").net, 70000)
    T.eq("and in the sale route, although the other would rank better", candidate(route, "sale").net, 70000)
    T.eq("and in the searched route", candidate(route, "search").net, 70000)
    T.eq("every step is the pinned recipe", onlyRecipe(steps), 1)
end)

T.section("candidates: nothing to rank by", function()
    local LazyProf = loadRoutes()
    local recipes, prices, values = example()
    local direct = run(LazyProf, "cheapest", 100, 120, example(), {}, prices)

    local steps, _, route = plan(LazyProf, "cheapest", 100, 120, recipes, prices, nil)
    T.eq("no sale table: market and search", #route.candidates, 2)
    T.eq("it is the market-price route", route.kept, "market")
    T.eq("the same steps as a plain run", harness.formatSteps(steps), harness.formatSteps(direct))

    recipes = example()
    steps, _, route = plan(LazyProf, "cheapest", 100, 120, recipes, prices, { values = values, rank = {} })
    T.eq("sale values that may not rank: no sale route", #route.candidates, 2)
    T.check("only market and search", candidate(route, "market") ~= nil and candidate(route, "search") ~= nil)
    T.eq("whose net counts what the crafts sell for", route.candidates[1].net, 80000 - 20 * 500)
    T.eq("and whose steps carry the value", steps[1].saleEach, 500)
end)

T.section("candidates: the zero floor cannot make the route dearer", function()
    local LazyProf = loadRoutes()
    -- Both pay for themselves. P (orange) leaves 300 a craft, so the
    -- sale-value ranking takes it (P130). Q leaves 250 a craft but is the
    -- cheaper per skill-up at market prices, so the market route takes it;
    -- at its lower chance it takes many more crafts, each sold, and by what
    -- the player pays the Q route costs less. The market route is always a
    -- candidate, so the dearer sale route is not kept.
    -- (Until P130 this fixture was Q 100 -> 500 against P 140 -> 150: with
    -- both at zero the tie went to P's longer range though Q left 400 a
    -- craft and P 10. That is the tie P130 removes: the ranking now takes Q
    -- there, and that sale route is the cheaper one.)
    local function fixture()
        local q = recipe(1, "Q", { itemId = 601, orange = 40, yellow = 60, green = 130, gray = 140, required = 40,
            reagents = { { itemId = 30, count = 1, name = "Q mat" } } })
        local p = recipe(2, "P", { itemId = 602, orange = 100, yellow = 130, green = 140, gray = 150,
            reagents = { { itemId = 31, count = 1, name = "P mat" } } })
        return { q, p }
    end
    local prices = { [30] = 50, [31] = 200 }
    local values = { [1] = 300, [2] = 500 }
    T.eq("fixture: Q's chance at 100 is one half",
        LazyProf.PathfinderStrategies.cheapest:GetExpectedSkillups(fixture()[1], 100, 0), 0.5)
    local ranked = run(LazyProf, "cheapest", 100, 120, fixture(), {}, prices, { rankSale = values, sale = values })
    T.eq("fixture: ranking with sale values picks P throughout", onlyRecipe(ranked), 2)
    local market = run(LazyProf, "cheapest", 100, 120, fixture(), {}, prices)
    T.eq("fixture: the market route takes Q throughout", onlyRecipe(market), 1)

    local steps, _, route = plan(LazyProf, "cheapest", 100, 120, fixture(), prices, { values = values, rank = values })
    T.check("the sale route would cost the player more", candidate(route, "sale").net > candidate(route, "market").net,
        tostring(candidate(route, "sale").net) .. " vs " .. tostring(candidate(route, "market").net))
    T.eq("so the market route is kept", route.kept, "market")
    T.eq("and returned", steps[1].recipe.id, 1)
end)

T.section("candidates: a route that covers less cannot win", function()
    local LazyProf = loadRoutes()
    local a = recipe(1, "A", { reagents = { { itemId = 40, count = 1, name = "Mat" } } })
    local prices = { [40] = 100 }
    local function fake(secondGaps, secondQuantity)
        local calls = 0
        return { Calculate = function()
            calls = calls + 1
            if calls == 1 then
                return { { recipe = a, quantity = 10, skillStart = 100, skillEnd = 110, totalCost = 1000 } },
                    { complete = true, gaps = {} }
            end
            return { { recipe = a, quantity = secondQuantity, skillStart = 100, skillEnd = 105, totalCost = 500 } },
                { complete = #secondGaps == 0, gaps = secondGaps }
        end }
    end
    local sale = { values = { [1] = 10 }, rank = { [1] = 10 } }

    local steps, meta, route = plan(LazyProf, "cheapest", 100, 110, { a }, prices, sale, nil, nil,
        fake({ { from = 105, to = 110, reason = "no recipe" } }, 5))
    T.check("the second candidate is cheaper", route.candidates[2].net < route.candidates[1].net)
    T.eq("its gap length is known", route.candidates[2].gapLength, 5)
    T.check("but it leaves five points uncovered: not eligible", route.candidates[2].eligible == false)
    T.eq("the full route is kept", route.kept, "market")
    T.eq("with its steps", steps[1].quantity, 10)
    T.check("and its meta", meta.complete == true)

    -- Within one skill point of the market route's coverage it may win.
    steps, meta, route = plan(LazyProf, "cheapest", 100, 110, { a }, prices, sale, nil, nil,
        fake({ { from = 109.5, to = 110, reason = "no recipe" } }, 9))
    T.check("half a point short: eligible", route.candidates[2].eligible == true)
    T.eq("and kept, being cheaper", route.kept, "sale")
    T.eq("its steps", steps[1].quantity, 9)

    -- A tie keeps the earlier candidate.
    steps, meta, route = plan(LazyProf, "cheapest", 100, 110, { a }, prices, sale, nil, nil, fake({}, 10))
    T.eq("fixture: same amount", route.candidates[2].net, route.candidates[1].net)
    T.eq("a tie keeps the earlier candidate", route.kept, "market")
end)

T.section("candidates: covering more beats costing less", function()
    local LazyProf = loadRoutes()
    local a = recipe(1, "A", { reagents = { { itemId = 40, count = 1, name = "Mat" } } })
    local prices = { [40] = 100 }
    -- The market route leaves 105-110 uncovered (no price there); the second
    -- candidate pays for those points and covers everything.
    local calls = 0
    local fake = { Calculate = function()
        calls = calls + 1
        if calls == 1 then
            return { { recipe = a, quantity = 5, skillStart = 100, skillEnd = 105, totalCost = 500 } },
                { complete = false, gaps = { { from = 105, to = 110, reason = "no price" } } }
        end
        return { { recipe = a, quantity = 10, skillStart = 100, skillEnd = 110, totalCost = 1000 } },
            { complete = true, gaps = {} }
    end }
    local sale = { values = { [1] = 10 }, rank = { [1] = 10 } }
    local steps, meta, route = plan(LazyProf, "cheapest", 100, 110, { a }, prices, sale, nil, nil, fake)
    T.check("fixture: the market route is cheaper", candidate(route, "market").net < candidate(route, "sale").net)
    T.eq("the route that covers more is kept", route.kept, "sale")
    T.check("the market route covers less", candidate(route, "market").eligible == false)
    T.check("the kept route is eligible", candidate(route, "sale").eligible == true)
    T.eq("with its steps", steps[1].quantity, 10)
    T.check("and its meta", meta.complete == true)
end)

T.section("candidates: tolerance does not stack", function()
    local LazyProf = loadRoutes()
    local X = 70
    local a = recipe(1, "A", { yellow = 130, green = 140, gray = 150, reagents = { { itemId = X, count = 1, name = "X" } } })
    -- market leaves 0, sale 0.9 and is cheaper, stock 1.8 and is cheaper still.
    local plans = {
        { quantity = 10, gaps = {} },
        { quantity = 9, gaps = { { from = 109.1, to = 110, reason = "no price" } } },
        { quantity = 8, gaps = { { from = 108.2, to = 110, reason = "no price" } } },
    }
    local calls = 0
    local fake = { Calculate = function()
        calls = calls + 1
        local p = plans[calls]
        return { { recipe = a, quantity = p.quantity, skillStart = 100, skillEnd = 110 - (10 - p.quantity), totalCost = 0 } },
            { complete = #p.gaps == 0, gaps = p.gaps }
    end }
    local sale = { values = { [1] = 10 }, rank = { [1] = 10 } }
    local _, _, route = plan(LazyProf, "cheapest", 100, 110, { a }, { [X] = 100 }, sale,
        { [X] = 1 }, { [X] = { bags = 1 } }, fake)
    T.eq("fixture: three candidates", #route.candidates, 3)
    T.eq("fixture: the third is the stock route", route.candidates[3].key, "stock")
    T.check("fixture: nets fall", candidate(route, "sale").net < candidate(route, "market").net
        and candidate(route, "stock").net < candidate(route, "sale").net)
    T.eq("the cheaper of the routes within tolerance of the best coverage is kept", route.kept, "sale")
    T.check("the stock route covers less", candidate(route, "stock").eligible == false)
    T.check("the market route covers as much", candidate(route, "market").eligible == true)
end)

T.section("candidates: the plan in hand that covers more is kept over a cheaper market route", function()
    local LazyProf = loadRoutes()
    local X, Y = 70, 71
    local a = recipe(1, "A", { yellow = 130, green = 140, gray = 150, reagents = { { itemId = X, count = 1, name = "X" } } })
    local b = recipe(2, "B", { yellow = 130, green = 140, gray = 150, reagents = { { itemId = Y, count = 1, name = "Y" } } })
    -- Market and stock leave 105-110 uncovered; the remembered plan covers it all.
    local fake = { Calculate = function(_, _, _, _, _, _, _, _, ctx)
        if ctx and ctx.replay then
            return { { recipe = a, quantity = 10, skillStart = 100, skillEnd = 110, totalCost = 1000 } },
                { complete = true, gaps = {} }
        end
        return { { recipe = a, quantity = 5, skillStart = 100, skillEnd = 105, totalCost = 500 } },
            { complete = false, gaps = { { from = 105, to = 110, reason = "no price" } } }
    end }
    local memory = { { from = 100, to = 110, recipeId = 1 } }
    local _, _, route = plan(LazyProf, "cheapest", 100, 110, { a, b }, { [X] = 100, [Y] = 100 }, nil,
        { [Y] = 1 }, { [Y] = { bags = 1 } }, fake, nil, memory)
    T.check("fixture: the market route is cheaper", candidate(route, "market").net < candidate(route, "previous").net)
    T.eq("the plan in hand that covers more is kept", route.kept, "previous")
    T.check("the market route covers less", candidate(route, "market").eligible == false)
    T.check("so does the stock route", candidate(route, "stock").eligible == false)
end)

T.section("candidates: owned stock can shape the route", function()
    local LazyProf = loadRoutes()
    local X, Y = 70, 71
    local function fixture(extra)
        local recipes = {
            recipe(1, "A", { itemId = 801, yellow = 130, green = 140, gray = 150, reagents = { { itemId = X, count = 1, name = "X" } } }),
            recipe(2, "B", { itemId = 802, yellow = 130, green = 140, gray = 150, reagents = { { itemId = Y, count = 1, name = "Y" } } }),
        }
        for _, r in ipairs(extra or {}) do recipes[#recipes + 1] = r end
        return recipes
    end

    -- Ten Y in the bank: making B costs nothing, although Y is dearer than X.
    local prices = { [X] = 100, [Y] = 120 }
    local steps, _, route = plan(LazyProf, "cheapest", 100, 110, fixture(), prices, nil,
        { [Y] = 10 }, { [Y] = { bank = 10 } })
    T.eq("four candidates: market, stock and the two searched ones", #route.candidates, 4)
    T.eq("the second is the stock route", route.candidates[2].key, "stock")
    T.eq("market route: ten X to buy", candidate(route, "market").net, 1000)
    T.eq("stock route: nothing to buy", candidate(route, "stock").net, 0)
    T.eq("the stock route is kept", route.kept, "stock")
    T.eq("and returned", onlyRecipe(steps), 2)

    -- The old trap: one Y owned, Y far dearer. The stock route does not move,
    -- and a tie keeps the market route.
    prices = { [X] = 100, [Y] = 300 }
    steps, _, route = plan(LazyProf, "cheapest", 100, 110, fixture(), prices, nil, { [Y] = 1 }, { [Y] = { bags = 1 } })
    T.eq("one Y owned: a stock route is still planned", route.candidates[2].key, "stock")
    T.eq("it costs what the market route costs", candidate(route, "stock").net, candidate(route, "market").net)
    T.eq("the market route is kept", route.kept, "market")
    T.eq("all on the cheap recipe", onlyRecipe(steps), 1)

    -- Stock no recipe on the path can use: no third route is planned.
    steps, _, route = plan(LazyProf, "cheapest", 100, 110, fixture(), prices, nil, { [555] = 40 }, { [555] = { bags = 40 } })
    T.eq("irrelevant stock: market and search", #route.candidates, 2)
    T.check("no stock route", candidate(route, "stock") == nil)
    -- Nor for a reagent of a recipe that is grey before the start.
    local old = recipe(3, "Old", { orange = 50, yellow = 60, green = 70, gray = 80, required = 50,
        reagents = { { itemId = 72, count = 1, name = "Z" } } })
    steps, _, route = plan(LazyProf, "cheapest", 100, 110, fixture({ old }), prices, nil, { [72] = 40 }, { [72] = { bags = 40 } })
    T.eq("stock for a recipe out of range: market and search", #route.candidates, 2)
    T.check("no stock route for it", candidate(route, "stock") == nil)
    -- Nor when nothing is owned at all.
    steps, _, route = plan(LazyProf, "cheapest", 100, 110, fixture(), prices, nil, {}, {})
    T.eq("nothing owned: market and search", #route.candidates, 2)
    T.check("nothing owned: no stock route", candidate(route, "stock") == nil)

    -- With sale values too: market, sale, stock first, in that order; the stock
    -- route ranks with sale values as well.
    local values = { [1] = 10, [2] = 20 }
    prices = { [X] = 100, [Y] = 120 }
    steps, _, route = plan(LazyProf, "cheapest", 100, 110, fixture(), prices, { values = values, rank = values },
        { [Y] = 10 }, { [Y] = { bags = 10 } })
    T.eq("five candidates", #route.candidates, 5)
    T.check("in the order market, sale, stock, then the searched ones", route.candidates[1].key == "market"
        and route.candidates[2].key == "sale" and route.candidates[3].key == "stock"
        and route.candidates[4].key == "search" and route.candidates[5].key == "searchstock")
    T.eq("market: ten X bought, ten A sold", candidate(route, "market").net, 1000 - 100)
    T.eq("stock: nothing bought, ten B sold", candidate(route, "stock").net, -200)
    T.eq("the stock route is kept", route.kept, "stock")

    -- Fastest never plans a stock route.
    steps, _, route = plan(LazyProf, "fastest", 100, 110, fixture(), prices, nil, { [Y] = 10 }, { [Y] = { bags = 10 } })
    T.eq("fastest: one candidate even with stock", #route.candidates, 1)
end)

T.section("candidates: the stock route obeys pins, sale values and coverage", function()
    local LazyProf = loadRoutes()
    local X, Y = 70, 71
    local function fixture(extra)
        local recipes = {
            recipe(1, "A", { itemId = 801, yellow = 130, green = 140, gray = 150, reagents = { { itemId = X, count = 1, name = "X" } } }),
            recipe(2, "B", { itemId = 802, yellow = 130, green = 140, gray = 150, reagents = { { itemId = Y, count = 1, name = "Y" } } }),
        }
        for _, r in ipairs(extra or {}) do recipes[#recipes + 1] = r end
        return recipes
    end
    local prices = { [X] = 100, [Y] = 120 }

    -- Pinned to A: the stock route may not use the ten Y either.
    local pins = {}
    LazyProf.Pins.Add(pins, 100, 110, 1)
    local steps, _, route = plan(LazyProf, "cheapest", 100, 110, fixture(), prices, nil,
        { [Y] = 10 }, { [Y] = { bags = 10 } }, nil, pins)
    T.check("pinned: a stock route is still planned", candidate(route, "stock") ~= nil)
    T.eq("pinned: it buys ten X like the market route", candidate(route, "stock").net, 1000)
    T.eq("pinned: every step is the pinned recipe", onlyRecipe(steps), 1)

    -- Ranked with sale values: with one X owned A costs 80 a craft for the
    -- run; B costs 100 and sells for 60, so by net B wins - only when the
    -- stock route ranks with sale values.
    local salePrices = { [X] = 100, [Y] = 100 }
    local values = { [2] = 60 }
    steps, _, route = plan(LazyProf, "cheapest", 100, 105, fixture(), salePrices, { values = values, rank = values },
        { [X] = 1 }, { [X] = { bags = 1 } })
    T.eq("the stock route ranks with sale values: five B, 500 spent, 300 back", candidate(route, "stock").net, 200)

    -- A stock route that leaves more of the range uncovered cannot win.
    local a = fixture()[1]
    local calls = 0
    local fake = { Calculate = function()
        calls = calls + 1
        if calls < 2 then
            return { { recipe = a, quantity = 10, skillStart = 100, skillEnd = 110, totalCost = 1000 } }, { complete = true, gaps = {} }
        end
        return { { recipe = a, quantity = 5, skillStart = 100, skillEnd = 105, totalCost = 0 } },
            { complete = false, gaps = { { from = 105, to = 110, reason = "no recipe" } } }
    end }
    steps, _, route = plan(LazyProf, "cheapest", 100, 110, fixture(), prices, nil, { [X] = 5 }, { [X] = { bags = 5 } }, fake)
    T.eq("fixture: the second candidate is the stock route", route.candidates[2].key, "stock")
    T.check("it is cheaper", route.candidates[2].net < route.candidates[1].net)
    T.check("but covers less: not eligible", route.candidates[2].eligible == false)
    T.eq("the market route is kept", route.kept, "market")

    -- The strategy is handed only the stock it can use.
    local seen
    local spy = { Calculate = function(_, _, _, _, inventory)
        seen = inventory
        return { { recipe = a, quantity = 10, skillStart = 100, skillEnd = 110, totalCost = 0 } }, { complete = true, gaps = {} }
    end }
    local old = recipe(3, "Old", { orange = 50, yellow = 60, green = 70, gray = 80, required = 50,
        reagents = { { itemId = 72, count = 1, name = "Z" } } })
    plan(LazyProf, "cheapest", 100, 110, fixture({ old }), prices, nil,
        { [Y] = 10, [72] = 7, [555] = 40, [X] = 0 }, { [Y] = { bags = 10 } }, spy)
    local keys = {}
    for itemId, count in pairs(seen or {}) do keys[#keys + 1] = itemId .. "=" .. count end
    table.sort(keys)
    T.eq("only owned reagents of usable recipes reach the strategy", table.concat(keys, " "), "71=10")

    -- A recipe kept alive only by the racial bonus counts as usable.
    local alive = recipe(4, "Alive", { orange = 55, yellow = 75, green = 85, gray = 95, required = 55,
        reagents = { { itemId = 73, count = 1, name = "V" } } })
    steps, _, route = plan(LazyProf, "cheapest", 100, 110, fixture({ alive }), prices, nil, { [73] = 3 }, { [73] = { bags = 3 } })
    T.check("grey without a bonus: its reagent does not count", candidate(route, "stock") == nil)
    T.eq("market and search", #route.candidates, 2)
    steps, _, route = plan(LazyProf, "cheapest", 100, 110, fixture({ alive }), prices, nil, { [73] = 3 }, { [73] = { bags = 3 } },
        nil, nil, nil, 15)
    T.check("with a bonus of 15 it is usable: a stock route is planned", candidate(route, "stock") ~= nil)
    T.eq("market, stock and search", #route.candidates, 3)

    -- A recipe that can only be learned above the target does not count.
    local later = recipe(5, "Later", { orange = 120, required = 120, yellow = 140, green = 150, gray = 160,
        reagents = { { itemId = 75, count = 1, name = "U" } } })
    steps, _, route = plan(LazyProf, "cheapest", 100, 110, fixture({ later }), prices, nil, { [75] = 9 }, { [75] = { bags = 9 } })
    T.check("a recipe learnable only above the target: its reagent does not count", candidate(route, "stock") == nil)
    T.eq("only market and search there", #route.candidates, 2)
end)

-- What the player holds after buying a route's whole shopping list.
local function afterShopping(LazyProf, steps, inventory, breakdown, prices)
    local account = LazyProf.Pathfinder:Account(steps, inventory, breakdown, prices, {})
    local held, where = {}, {}
    for itemId, count in pairs(inventory) do held[itemId] = count end
    for itemId, sources in pairs(breakdown) do
        where[itemId] = {}
        for key, count in pairs(sources) do where[itemId][key] = count end
    end
    for _, row in ipairs(account.missing.rows) do
        if row.toBuy > 0 then
            held[row.itemId] = (held[row.itemId] or 0) + row.toBuy
            where[row.itemId] = where[row.itemId] or {}
            where[row.itemId].bags = (where[row.itemId].bags or 0) + row.toBuy
        end
    end
    return held, where
end

T.section("candidates: the plan that was shopped for stays", function()
    local LazyProf = loadRoutes()
    local PF = LazyProf.Pathfinder
    local X, Y = 70, 71
    -- A: X at 1s, orange until 130. B: Y at 3s, yellow at 105, grey at 115.
    local function fixture()
        return {
            recipe(1, "A", { yellow = 130, green = 140, gray = 150, reagents = { { itemId = X, count = 1, name = "X" } } }),
            recipe(2, "B", { yellow = 105, green = 110, gray = 115, reagents = { { itemId = Y, count = 1, name = "Y" } } }),
        }
    end
    local prices = { [X] = 100, [Y] = 300 }
    local inventory, breakdown = { [Y] = 5 }, { [Y] = { bags = 5 } }

    local steps, _, route = plan(LazyProf, "cheapest", 100, 120, fixture(), prices, nil, inventory, breakdown)
    T.eq("first plan: the stock route is kept", route.kept, "stock")
    T.eq("first plan: the owned Y is used first", steps[1].recipe.id, 2)
    T.eq("first plan: fifteen X to buy", candidate(route, "stock").spend, 1500)

    -- The ranges of the kept route, as they are remembered.
    local ranges = PF:RouteRanges(steps)
    T.eq("remembered as one range per run of a recipe", #ranges, 2)
    T.check("first range", ranges[1].recipeId == 2 and ranges[1].from == 100 and ranges[1].to == 105)
    T.check("second range", ranges[2].recipeId == 1 and ranges[2].from == 105 and ranges[2].to == 120)

    -- The player buys the list and comes back. Planned from scratch the
    -- planner drifts: every recipe is free at first, the long-lived one is
    -- used up first and the Y is left to go grey.
    local held, where = afterShopping(LazyProf, steps, inventory, breakdown, prices)
    local drift, _, driftRoute = plan(LazyProf, "cheapest", 100, 120, fixture(), prices, nil, held, where)
    T.check("fixture: planned from scratch, more has to be bought", candidate(driftRoute, driftRoute.kept).spend > 0,
        candidate(driftRoute, driftRoute.kept).spend)

    local again, _, againRoute = plan(LazyProf, "cheapest", 100, 120, fixture(), prices, nil, held, where, nil, nil, ranges)
    T.check("the remembered plan is a candidate", candidate(againRoute, "previous") ~= nil)
    T.eq("holding its list, it needs nothing bought", candidate(againRoute, "previous").spend, 0)
    T.eq("and it is kept", againRoute.kept, "previous")
    T.eq("the Y is still used first", again[1].recipe.id, 2)
    local function shape(list)
        local out = {}
        for _, step in ipairs(list) do
            out[#out + 1] = string.format("%.2f-%.2f %s x%d", step.skillStart, step.skillEnd, tostring(step.recipe.id), step.quantity)
        end
        return table.concat(out, " | ")
    end
    T.eq("the same runs as the plan that was shopped for", shape(again), shape(steps))

    -- Carrying on from a later skill, mid-run: the remembered recipe is held
    -- to the end of its range and no further.
    for _, at in ipairs({ 101, 102, 103, 104 }) do
        local later = plan(LazyProf, "cheapest", at, 120, fixture(), prices, nil, held, where, nil, nil, ranges)
        T.eq("from " .. at .. ": still the Y recipe first", later[1].recipe.id, 2)
        T.eq("from " .. at .. ": only up to the end of its range", later[1].skillEnd, 105)
        T.eq("from " .. at .. ": then the other recipe", later[2].recipe.id, 1)
    end
    -- The plan's own bounds are expected skills, with fractions. Carried on
    -- from the skill it was planned at they are used as they are; from a
    -- later (whole) skill they are read as whole skills, so the point from
    -- 105 to 106 belongs to the recipe that starts at 105.25, not to one more
    -- craft of the recipe before it.
    local fractional = { at = 100, { from = 100, to = 105.25, recipeId = 2 }, { from = 105.25, to = 120, recipeId = 1 } }
    local function craftsOf(list, recipeId)
        local crafts = 0
        for _, step in ipairs(list) do
            if step.recipe.id == recipeId then crafts = crafts + step.quantity end
        end
        return crafts
    end
    local sameSkill = plan(LazyProf, "cheapest", 100, 120, fixture(), prices, nil, held, where, nil, nil, fractional)
    T.eq("from the skill it was planned at: the first recipe goes on to its exact end (six crafts)", craftsOf(sameSkill, 2), 6)
    local laterSkill = plan(LazyProf, "cheapest", 104, 120, fixture(), prices, nil, held, where, nil, nil, fractional)
    T.eq("from a later skill: one craft to 105, not two", craftsOf(laterSkill, 2), 1)
    T.check("then the next recipe from 105", laterSkill[2].recipe.id == 1 and laterSkill[2].skillStart == 105)
    local atBoundary = plan(LazyProf, "cheapest", 105, 120, fixture(), prices, nil, held, where, nil, nil, fractional)
    T.eq("at 105 itself the next recipe is used", atBoundary[1].recipe.id, 1)

    -- A range end that is a hair above where a replayed run lands does not
    -- cost one more craft.
    local hair = { { from = 100, to = 105.0000001, recipeId = 2 }, { from = 105.0000001, to = 120, recipeId = 1 } }
    local hairSteps = plan(LazyProf, "cheapest", 100, 120, fixture(), prices, nil, held, where, nil, nil, hair)
    T.eq("a range end a hair above the landing skill: no extra craft", hairSteps[1].quantity, 5)

    -- A pin of the player wins where it applies; the rest of the remembered
    -- plan stays.
    local pins = {}
    LazyProf.Pins.Add(pins, 100, 102, 1)
    local pinned = plan(LazyProf, "cheapest", 100, 120, fixture(), prices, nil, held, where, nil, pins, ranges)
    T.eq("a pin wins over the remembered plan", pinned[1].recipe.id, 1)
    local back
    for _, step in ipairs(pinned) do
        if step.skillStart >= 102 and step.skillStart < 105 then back = step.recipe.id end
    end
    T.eq("past the pin, the remembered recipe is back for the rest of its range", back, 2)

    -- A remembered plan that ended below the start is not replayed.
    local _, _, late = plan(LazyProf, "cheapest", 121, 125, fixture(), prices, nil, held, where, nil, nil, ranges)
    T.check("a plan the skill has passed is not a candidate", candidate(late, "previous") == nil)
    -- Nor is one built for Fastest, or when nothing usable is owned (nothing
    -- was bought for it, so nothing can be stranded).
    local _, _, fast = plan(LazyProf, "fastest", 100, 120, fixture(), prices, nil, held, where, nil, nil, ranges)
    T.eq("fastest: one candidate", #fast.candidates, 1)
    local _, _, bare = plan(LazyProf, "cheapest", 100, 120, fixture(), prices, nil, {}, {}, nil, nil, ranges)
    T.check("nothing owned: the remembered plan is not replayed", candidate(bare, "previous") == nil)

    -- A remembered plan that would cost more than the market route is not kept.
    local dear = { { from = 100, to = 120, recipeId = 2 } }
    local _, _, dearRoute = plan(LazyProf, "cheapest", 100, 120, fixture(), prices, nil, { [X] = 1 }, { [X] = { bags = 1 } },
        nil, nil, dear)
    T.check("a remembered plan that is dearer is a candidate", candidate(dearRoute, "previous") ~= nil)
    T.check("but is not kept", dearRoute.kept ~= "previous")

    -- Saved data that is not what it should be is ignored, never an error.
    for label, bad in pairs({
        number = 5, string = "route", empty = {}, numbers = { 1, 2, 3 }, booleans = { true },
        ["string bounds"] = { { from = "a", to = "b", recipeId = 2 } },
        ["table bound"] = { { from = {}, to = 120, recipeId = 2 } },
        ["no recipe"] = { { from = 100, to = 120 } },
        inverted = { { from = 120, to = 100, recipeId = 2 } },
        mixed = { 7, { from = 100, to = 105, recipeId = 2 }, "x", { from = 105, to = 120, recipeId = 1 } },
    }) do
        local ok, err = pcall(plan, LazyProf, "cheapest", 100, 120, fixture(), prices, nil, held, where, nil, nil, bad)
        T.check("malformed memory (" .. label .. "): no error", ok, err)
    end
    local _, _, mixedRoute = plan(LazyProf, "cheapest", 100, 120, fixture(), prices, nil, held, where, nil, nil,
        { 7, { from = 100, to = 105, recipeId = 2 }, "x", { from = 105, to = 120, recipeId = 1 } })
    T.eq("the well-formed part of it is still used", mixedRoute.kept, "previous")
end)

T.section("the planner always finishes", function()
    local LazyProf = load()
    local cheapest = LazyProf.PathfinderStrategies.cheapest
    local X, Y = 70, 71
    local prices = { [X] = 100, [Y] = 300 }
    -- A step limit turns an endless loop into a failed check instead of a hung suite.
    local function bounded(from, to, recipes, inventory, pins, ctx)
        local steps = 0
        local original = cheapest.CalculateTotalCostAndSkillups
        cheapest.CalculateTotalCostAndSkillups = function(...)
            steps = steps + 1
            if steps > 5000 then error("the planner does not finish") end
            return original(...)
        end
        LazyProf.db.profile.strategy = "cheapest"
        LazyProf.RecipeAvailability:BeginRecalc()
        local ok, result, meta = pcall(cheapest.Calculate, cheapest, from, to, recipes, inventory or {}, prices, 0, pins or {}, ctx)
        LazyProf.RecipeAvailability:EndRecalc()
        cheapest.CalculateTotalCostAndSkillups = original
        return ok, result, meta
    end

    -- A remembered range that ends where its recipe goes grey, with green
    -- recipes allowed: close to grey a craft gains only a small part of a point.
    LazyProf.db.profile.includeGreenRecipes = true
    local function fading()
        return {
            recipe(1, "Fading", { orange = 60, required = 60, yellow = 80, green = 100, gray = 125,
                reagents = { { itemId = X, count = 1, name = "X" } } }),
            recipe(2, "Other", { orange = 60, required = 60, yellow = 150, green = 160, gray = 170,
                reagents = { { itemId = Y, count = 1, name = "Y" } } }),
        }
    end
    for label, memory in pairs({
        ["exact bounds"] = { at = 100, { from = 100, to = 125.00000000000001, recipeId = 1 }, { from = 125.00000000000001, to = 140, recipeId = 2 } },
        ["whole bounds"] = { at = 90, { from = 100, to = 125.00000000000001, recipeId = 1 }, { from = 125.00000000000001, to = 140, recipeId = 2 } },
        ["no end in sight"] = { at = 100, { from = 100, to = 200, recipeId = 1 } },
    }) do
        local ok, steps = bounded(100, 140, fading(), { [X] = 5 }, nil, { replay = memory })
        T.check("a remembered range ending at the grey point (" .. label .. "): finishes", ok, steps)
        if ok then
            T.check("and reaches the target (" .. label .. ")", steps[#steps].skillEnd == 140, steps[#steps].skillEnd)
        end
    end
    -- The same for a pin of the player.
    local pins = {}
    LazyProf.Pins.Add(pins, 100, 125, 1)
    local ok, steps = bounded(100, 140, fading(), {}, pins)
    T.check("a pin ending at the grey point: finishes", ok, steps)
    pins = {}
    LazyProf.Pins.Add(pins, 100, 140, 1)
    ok, steps = bounded(100, 140, fading(), {}, pins)
    T.check("a pin reaching past the grey point: finishes", ok, steps)
    LazyProf.db.profile.includeGreenRecipes = false

    -- A pinned recipe that can never give a point (yellow and grey at the
    -- same skill): the range is a gap, not an endless run.
    local function dead()
        return {
            recipe(1, "Dead", { orange = 100, yellow = 105, green = 105, gray = 105, reagents = { { itemId = X, count = 1, name = "X" } } }),
            recipe(2, "Fine", { orange = 100, yellow = 150, green = 160, gray = 170, reagents = { { itemId = Y, count = 1, name = "Y" } } }),
        }
    end
    pins = {}
    LazyProf.Pins.Add(pins, 100, 110, 1)
    local meta
    ok, steps, meta = bounded(100, 120, dead(), {}, pins)
    T.check("a pinned recipe that gives no points: finishes", ok, steps)
    if ok then
        T.check("no step is made of crafts that gain nothing", (function()
            for _, step in ipairs(steps) do
                if step.skillEnd <= step.skillStart then return false end
            end
            return true
        end)())
        T.check("the path still reaches the target or says where it could not", steps[#steps].skillEnd == 120 or #meta.gaps > 0)
    end
end)

T.section("carrying on through a green bridge", function()
    local LazyProf = load()
    local X, Y = 70, 71
    LazyProf.db.profile.includeGreenRecipes = false
    -- Both recipes are green from 100 and grey at 120; at 114 only a bridge can use them.
    local function greens()
        return {
            recipe(1, "G1", { orange = 60, required = 60, yellow = 80, green = 100, gray = 120, reagents = { { itemId = X, count = 1, name = "X" } } }),
            recipe(2, "G2", { orange = 60, required = 60, yellow = 80, green = 100, gray = 120, reagents = { { itemId = Y, count = 1, name = "Y" } } }),
        }
    end
    local prices = { [X] = 100, [Y] = 300 }
    local free = run(LazyProf, "cheapest", 114, 125, greens(), {}, prices)
    T.check("fixture: left alone, the cheap recipe bridges", free[1].bridge == true and free[1].recipe.id == 1)

    -- The remembered route used the dear one: the bridge carries on with it.
    local memory = { at = 114, { from = 114, to = 125, recipeId = 2 } }
    local steps = run(LazyProf, "cheapest", 114, 125, greens(), {}, prices, { replay = memory })
    T.check("the remembered recipe is used for the bridge", steps[1].bridge == true and steps[1].recipe.id == 2,
        tostring(steps[1].recipe.id))
    T.eq("for as many crafts as a bridge gets", steps[1].quantity, free[1].quantity)

    -- Past the point where its chance is under the bridge's floor it is not
    -- carried on with: a memory does not force crafts the planner would not make.
    local meta
    steps, meta = run(LazyProf, "cheapest", 117, 125, greens(), {}, prices, { replay = memory })
    T.eq("under the chance floor: no step", #steps, 0)
    T.check("but a gap, as without the memory", #meta.gaps == 1 and meta.gaps[1].from == 117)
end)

T.section("ranges are held exactly: no cracks, no overruns", function()
    local LazyProf = loadRoutes()
    local X, Y = 70, 71
    local function fixture()
        return {
            recipe(1, "A", { yellow = 130, green = 140, gray = 150, reagents = { { itemId = X, count = 1, name = "X" } } }),
            recipe(2, "B", { yellow = 130, green = 140, gray = 150, reagents = { { itemId = Y, count = 1, name = "Y" } } }),
        }
    end
    local prices = { [X] = 100, [Y] = 300 }
    local stock, where = { [Y] = 50, [X] = 50 }, { [Y] = { bags = 50 }, [X] = { bags = 50 } }
    local function craftsOf(list, recipeId, below)
        local crafts = 0
        for _, step in ipairs(list) do
            if step.recipe.id == recipeId and (not below or step.skillStart < below) then crafts = crafts + step.quantity end
        end
        return crafts
    end

    -- Carried on from the skill it was planned at: a range end a hair above
    -- where the run lands costs no extra craft, and the next range starts there.
    local hair = { at = 100, { from = 100, to = 103.0000001, recipeId = 2 }, { from = 103.0000001, to = 120, recipeId = 1 } }
    local steps = plan(LazyProf, "cheapest", 100, 120, fixture(), prices, nil, stock, where, nil, nil, hair)
    T.eq("a range end a hair above the landing skill: three crafts, not four", craftsOf(steps, 2), 3)
    T.eq("and the next range's recipe takes over at once", craftsOf(steps, 1), 17)

    -- Carried on from a later skill: the bounds are whole skills, at the
    -- start of a range and at its end (103.6 reads as 103).
    local fractional = { at = 100, { from = 100, to = 103.6, recipeId = 2 }, { from = 103.6, to = 120, recipeId = 1 } }
    steps = plan(LazyProf, "cheapest", 101, 120, fixture(), prices, nil, stock, where, nil, nil, fractional)
    T.eq("from a later skill the run ends at the whole skill: two crafts to 103", craftsOf(steps, 2), 2)
    T.eq("then the next recipe for the rest", craftsOf(steps, 1), 17)

    -- A run the planner chooses freely stops where a pin or a remembered
    -- range begins, instead of carrying on into it.
    local later = { at = 100, { from = 103, to = 120, recipeId = 2 } }
    steps = plan(LazyProf, "cheapest", 100, 120, fixture(), prices, nil, stock, where, nil, nil, later)
    T.eq("a free run stops where the remembered range begins: three crafts of the free choice", craftsOf(steps, 1), 3)
    T.eq("and the remembered recipe has its whole range", craftsOf(steps, 2), 17)
    local pins = {}
    LazyProf.Pins.Add(pins, 103, 106, 2)
    steps = plan(LazyProf, "cheapest", 100, 120, fixture(), prices, nil, {}, {}, nil, pins)
    T.eq("a free run stops where a pin begins", craftsOf(steps, 1, 104), 3)
    T.eq("the pinned recipe has exactly its range", craftsOf(steps, 2), 3)
end)

T.section("candidates: the plan in hand is planned like the stock route beyond what it remembers", function()
    local LazyProf = loadRoutes()
    local X, Y = 70, 71
    local function fixture()
        return {
            recipe(1, "A", { itemId = 801, yellow = 130, green = 140, gray = 150, reagents = { { itemId = X, count = 1, name = "X" } } }),
            recipe(2, "B", { itemId = 802, yellow = 130, green = 140, gray = 150, reagents = { { itemId = Y, count = 1, name = "Y" } } }),
        }
    end
    -- Remembered: A up to 105. Beyond that nothing is remembered.
    local memory = { { from = 100, to = 105, recipeId = 1 } }

    -- With ten Y owned, the part beyond the memory uses them (B costs nothing there).
    local prices = { [X] = 100, [Y] = 120 }
    local _, _, route = plan(LazyProf, "cheapest", 100, 110, fixture(), prices, nil,
        { [Y] = 10 }, { [Y] = { bags = 10 } }, nil, nil, memory)
    T.eq("beyond the memory the owned stock is used: five X bought, nothing else", candidate(route, "previous").spend, 500)

    -- With sale values, the part beyond the memory is ranked with them: one X
    -- owned makes A cost 80 a craft there, B costs 100 and sells for 60.
    local salePrices = { [X] = 100, [Y] = 100 }
    local values = { [2] = 60 }
    _, _, route = plan(LazyProf, "cheapest", 100, 110, fixture(), salePrices, { values = values, rank = values },
        { [X] = 1 }, { [X] = { bags = 1 } }, nil, nil, memory)
    T.eq("beyond the memory recipes are ranked with sale values: 4 X and 5 Y bought, 300 back",
        candidate(route, "previous").net, 400 + 500 - 300)

    -- The coverage rule holds for it too.
    local a = fixture()[1]
    local fake = { Calculate = function(_, _, _, _, _, _, _, _, ctx)
        if ctx and ctx.replay then
            return { { recipe = a, quantity = 1, skillStart = 100, skillEnd = 101, totalCost = 0 } },
                { complete = false, gaps = { { from = 101, to = 110, reason = "no recipe" } } }
        end
        return { { recipe = a, quantity = 10, skillStart = 100, skillEnd = 110, totalCost = 1000 } }, { complete = true, gaps = {} }
    end }
    _, _, route = plan(LazyProf, "cheapest", 100, 110, fixture(), prices, nil, { [Y] = 1 }, { [Y] = { bags = 1 } }, fake, nil, memory)
    T.check("a plan in hand that covers less is not eligible", candidate(route, "previous").eligible == false)
    T.check("and is not kept, however cheap", route.kept ~= "previous")
end)

T.section("the remembered route: what is kept of it and what is added", function()
    local LazyProf = loadRoutes()
    local PF = LazyProf.Pathfinder
    local a = recipe(1, "A", {})
    local b = recipe(2, "B", {})
    local function step(r, from, to) return { recipe = r, quantity = 1, skillStart = from, skillEnd = to } end

    -- The skill a route was planned from is the start skill, also when the
    -- path begins with a gap.
    local ranges = PF:RouteRanges({ step(a, 105, 110) }, 100)
    T.eq("planned-at is the start skill, not the first step's", ranges.at, 100)
    T.eq("without a start skill it is the first step's", PF:RouteRanges({ step(a, 105, 110) }).at, 105)

    -- Carrying on keeps the remembered ranges and where they were planned from.
    local remembered = { at = 100, { from = 100, to = 110, recipeId = 1 }, { from = 110, to = 120, recipeId = 2 } }
    local extended = PF:ExtendRanges(remembered, { step(a, 104, 110), step(b, 110, 120), step(a, 120, 130) }, 104)
    T.eq("planned-at survives", extended.at, 100)
    T.eq("what lies beyond the remembered end is added", #extended, 3)
    T.check("the remembered ranges are unchanged", extended[1].from == 100 and extended[1].to == 110 and extended[2].to == 120)
    T.check("the addition starts where the memory ended", extended[3].from == 120 and extended[3].to == 130 and extended[3].recipeId == 1)

    -- A hole in the middle (a pin was reset there) is filled from what was planned.
    local holed = { at = 100, { from = 100, to = 105, recipeId = 1 }, { from = 115, to = 120, recipeId = 2 } }
    local filled = PF:ExtendRanges(holed, { step(a, 100, 105), step(b, 105, 112), step(a, 112, 116), step(b, 116, 120) }, 100)
    local text = {}
    for _, range in ipairs(filled) do text[#text + 1] = string.format("%g-%g:%s", range.from, range.to, tostring(range.recipeId)) end
    T.eq("a hole is filled, remembered ranges win where they exist", table.concat(text, " "),
        "100-105:1 105-112:2 112-115:1 115-120:2")
    T.eq("planned-at survives the filling", filled.at, 100)

    -- Ranges the skill has passed are dropped.
    local pruned = PF:ExtendRanges(remembered, { step(b, 112, 120) }, 112)
    T.check("ranges below the current skill are dropped", #pruned == 1 and pruned[1].from == 110)

    -- Clipping for a pin keeps planned-at too.
    LazyProf.CharStore:Profession("alchemy").route = { at = 100, { from = 100, to = 120, recipeId = 1 } }
    PF:ForgetRoute("alchemy", 105, 110)
    local clipped = LazyProf.CharStore:Profession("alchemy").route
    T.check("clipped around the pin", #clipped == 2 and clipped[1].to == 105 and clipped[2].from == 110)
    T.eq("planned-at survives the clipping", clipped.at, 100)
end)

T.section("candidates: the remembered plan never forces a recipe the planner would refuse", function()
    local LazyProf = loadRoutes()
    local X, Y = 70, 71
    -- B is unlearned: its pattern is on the auction house for 5s.
    local function fixture(source)
        local b = recipe(2, "B", { yellow = 130, green = 140, gray = 150, reagents = { { itemId = Y, count = 1, name = "Y" } },
            source = source })
        b.learned = false   -- not known whether or not a source resolves
        return {
            recipe(1, "A", { yellow = 130, green = 140, gray = 150, reagents = { { itemId = X, count = 1, name = "X" } } }),
            b,
        }
    end
    local prices = { [X] = 100, [Y] = 10 }
    local listed = { type = "ah", price = 500, source = "TSM" }
    local stock, where = { [X] = 1 }, { [X] = { bags = 1 } }
    local memory = { { from = 100, to = 120, recipeId = 2 } }

    local steps, _, route = plan(LazyProf, "cheapest", 100, 120, fixture(listed), prices, nil, stock, where, nil, nil, memory)
    T.eq("fixture: while the pattern is listed the remembered plan is followed", onlyRecipe(steps), 2)

    -- The listing is gone: B cannot be obtained, so it is not replayed.
    steps, _, route = plan(LazyProf, "cheapest", 100, 120, fixture(nil), prices, nil, stock, where, nil, nil, memory)
    T.eq("pattern no longer obtainable: the planner's own choice", onlyRecipe(steps), 1)
    for _, c in ipairs(route.candidates) do
        T.check("no candidate is costed as if the pattern were free (" .. c.key .. ")", c.spend >= 1900, c.spend)
    end

    -- A reagent that lost its price: the recipe cannot be costed, so it is not replayed.
    steps = plan(LazyProf, "cheapest", 100, 120, fixture(listed), { [X] = 100 }, nil, stock, where, nil, nil, memory)
    T.eq("reagent without a price: the planner's own choice", onlyRecipe(steps), 1)

    -- The player's own pin still may: that is a choice, not a memory.
    local pins = {}
    LazyProf.Pins.Add(pins, 100, 120, 2)
    steps = plan(LazyProf, "cheapest", 100, 120, fixture(nil), prices, nil, stock, where, nil, pins, nil)
    T.eq("a pin on an unobtainable recipe is still obeyed", onlyRecipe(steps), 2)
end)

T.section("candidates: the plan in hand is kept unless another route is clearly cheaper", function()
    local LazyProf = loadRoutes()
    local X, Y = 70, 71
    local function fixture()
        return {
            recipe(1, "A", { yellow = 130, green = 140, gray = 150, reagents = { { itemId = X, count = 1, name = "X" } } }),
            recipe(2, "B", { yellow = 130, green = 140, gray = 150, reagents = { { itemId = Y, count = 1, name = "Y" } } }),
        }
    end
    local a = fixture()[1]
    -- Canned routes: market 1000, a challenger, and the remembered plan.
    local function canned(challengerCost, previousCost, marketCost)
        local calls = 0
        return { Calculate = function(_, _, _, _, _, _, _, _, ctx)
            calls = calls + 1
            local cost = (ctx and ctx.replay) and previousCost or ((calls == 1) and (marketCost or 1000) or challengerCost)
            return { { recipe = a, quantity = cost / 100, skillStart = 100, skillEnd = 110, totalCost = cost } },
                { complete = true, gaps = {} }
        end }
    end
    -- The margin's yardstick is the market route with NOTHING owned: here the
    -- market route takes ten X, four of which are owned.
    do
        local _, _, owned = plan(LazyProf, "cheapest", 100, 110, fixture(), { [X] = 100, [Y] = 100 }, nil,
            { [X] = 4, [Y] = 1 }, { [X] = { bags = 4 }, [Y] = { bags = 1 } }, canned(600, 600), nil,
            { { from = 100, to = 110, recipeId = 1 } })
        T.eq("fixture: with the stock the market route costs 600", owned.candidates[1].spend, 600)
        T.eq("the margin is 5% of its cost with nothing owned (1000)", owned.keepMargin, 50)
    end
    local prices = { [X] = 100, [Y] = 100 }
    local memory = { { from = 100, to = 110, recipeId = 1 } }
    -- Y is owned (so the stock route and the remembered plan are planned)
    -- but the canned routes only use X: each costs what it says.
    local stock, where = { [Y] = 1 }, { [Y] = { bags = 1 } }
    local function kept(challengerCost, previousCost, marketCost)
        local _, _, route = plan(LazyProf, "cheapest", 100, 110, fixture(), prices, nil, stock, where,
            canned(challengerCost, previousCost, marketCost), nil, memory)
        return route.kept, route
    end
    local name, route = kept(800, 800)
    T.eq("fixture: market, stock, previous", #route.candidates, 3)
    T.eq("a tie with the best other route: the plan in hand stays", name, "previous")
    T.eq("slightly dearer than the best other route (within 5% of the market route's full cost): stays", kept(800, 840), "previous")
    T.eq("clearly dearer than the best other route: replaced", kept(800, 900), "stock")
    T.eq("dearer than the market route, however little: replaced", kept(1000, 1010), "market")
    T.eq("cheaper than everything: stays", kept(900, 500), "previous")
    T.eq("the margin is measured on the market route with nothing owned", route.keepMargin, 50)
end)

T.section("candidates: the search over the whole route", function()
    local LazyProf = loadRoutes()
    local X, Y, Z = 70, 71, 72
    local function one(id, itemId, opts)
        opts = opts or {}
        opts.yellow, opts.green, opts.gray = opts.yellow or 130, opts.green or 140, opts.gray or 150
        opts.reagents = opts.reagents or { { itemId = itemId, count = 1, name = "Reagent " .. itemId } }
        return recipe(id, "Recipe " .. id, opts)
    end
    local function keys(route)
        local out = {}
        for _, c in ipairs(route.candidates) do out[#out + 1] = c.key end
        return table.concat(out, " ")
    end

    -- B costs 500 to learn. At 100 its fee, spread over thirty crafts, makes
    -- it dearer than A, so the step by step routes craft A until it is grey at
    -- 105 - and pay the fee then all the same, for five points fewer.
    local function feeWorld()
        return { one(1, X, { yellow = 104, green = 105, gray = 105 }),
                 one(2, Y, { source = { type = "trainer", cost = 500 } }) }
    end
    local prices = { [X] = 20, [Y] = 10 }
    local steps, meta, route = plan(LazyProf, "cheapest", 100, 130, feeWorld(), prices)
    T.eq("nothing owned: market and search", keys(route), "market search")
    T.eq("market: five A, the fee, twenty-five B", candidate(route, "market").net, 5 * 20 + 500 + 25 * 10)
    T.eq("search: the fee and thirty B", candidate(route, "search").net, 500 + 30 * 10)
    T.eq("the search is kept", route.kept, "search")
    T.eq("and its steps are returned", onlyRecipe(steps), 2)
    T.check("with its meta", meta.complete == true)

    -- Where step by step finds the same route, the tie keeps the market route.
    _, _, route = plan(LazyProf, "cheapest", 100, 130,
        { one(1, X), one(2, Y, { source = { type = "trainer", cost = 500 } }) }, { [X] = 100, [Y] = 10 })
    T.eq("fixture: the same amount", candidate(route, "search").net, candidate(route, "market").net)
    T.eq("a tie keeps the market route", route.kept, "market")

    -- The search ranks with sale values where the sale route does: A sells for
    -- what it costs, so it is worth crafting first.
    local values = { [1] = 20 }
    _, _, route = plan(LazyProf, "cheapest", 100, 130, feeWorld(), prices, { values = values, rank = values })
    T.eq("with sale values: market, sale, search", keys(route), "market sale search")
    T.eq("the search counts what A sells for", candidate(route, "search").net, 500 + 25 * 10)

    -- Five X owned: with the stock A costs nothing, without it B is crafted
    -- throughout. Two searched routes, behind the stock route and before the
    -- plan in hand.
    _, _, route = plan(LazyProf, "cheapest", 100, 130, feeWorld(), prices, nil, { [X] = 5 }, { [X] = { bags = 5 } },
        nil, nil, { { from = 100, to = 130, recipeId = 2 } })
    T.eq("with stock: both searched routes, in their place", keys(route), "market stock search searchstock previous")
    T.eq("searched without the stock: B", candidate(route, "search").net, 800)
    T.eq("searched with it: the owned X first", candidate(route, "searchstock").net, 750)

    -- One X changes nothing: the second search finds the same ranges.
    _, _, route = plan(LazyProf, "cheapest", 100, 130, feeWorld(), prices, nil, { [X] = 1 }, { [X] = { bags = 1 } })
    T.eq("the same ranges with and without the stock: one searched route", keys(route), "market stock search")

    -- Ten X owned, and X has no price. Recipe 4 takes them above 110, where
    -- nothing else is left. The search counts all ten for recipe 3 below 110
    -- as well (its fee is less than what 1 and 2 cost together) and finds
    -- none left above: cheaper, and ten points short.
    local function sharedWorld()
        return {
            one(1, Y, { yellow = 104, green = 105, gray = 105 }),
            one(2, Z, { orange = 105, yellow = 109, green = 110, gray = 110 }),
            one(3, X, { yellow = 109, green = 110, gray = 110, source = { type = "trainer", cost = 500 } }),
            one(4, X, { orange = 110 }),
        }
    end
    steps, meta, route = plan(LazyProf, "cheapest", 100, 120, sharedWorld(), { [Y] = 40, [Z] = 90 }, nil,
        { [X] = 10 }, { [X] = { bags = 10 } })
    T.eq("fixture: the stock route covers everything", candidate(route, "stock").gapLength, 0)
    T.eq("fixture: the searched route leaves ten points open", candidate(route, "searchstock").gapLength, 10)
    T.check("fixture: and is cheaper", candidate(route, "searchstock").net < candidate(route, "stock").net)
    T.check("it is not eligible", candidate(route, "searchstock").eligible == false)
    T.eq("the stock route is kept", route.kept, "stock")
    T.check("with its meta", meta.complete == true)

    -- No recipe gives a point: nothing to search for.
    _, _, route = plan(LazyProf, "cheapest", 100, 130, { one(1, Z) }, {})
    T.eq("no usable recipe: no searched route", keys(route), "market")

    _, _, route = plan(LazyProf, "fastest", 100, 130, feeWorld(), prices, nil, { [X] = 30 }, { [X] = { bags = 30 } })
    T.eq("fastest: its one route, never searched", keys(route), "fastest")
end)

T.section("a searched route is carried on", function()
    local LazyProf = loadRoutes()
    local searches, Ranges = 0, LazyProf.RouteSearch.Ranges
    LazyProf.RouteSearch.Ranges = function(...) searches = searches + 1 return Ranges(...) end
    local X, Y, Z = 70, 71, 72
    local PRICES, VALUES = { [X] = 20, [Y] = 10, [Z] = 400 }, { [1] = 2, [3] = 1 }
    -- 1 until it is grey at 105, 2 for a fee, 3 far too dear, 4 not to be had.
    local function one(id, itemId, opts)
        opts.yellow, opts.green, opts.gray = opts.yellow or 130, opts.green or 140, opts.gray or 150
        opts.reagents = { { itemId = itemId, count = 1, name = "Reagent " .. itemId } }
        return recipe(id, "Recipe " .. id, opts)
    end
    local function facts(from, memo)
        local hidden = one(4, Y, {})
        hidden.learned = false
        local a = {
            strategy = LazyProf.PathfinderStrategies.cheapest, strategyName = "cheapest",
            startSkill = from, targetSkill = 130, racialBonus = 0, allowGreen = false, memo = memo,
            recipes = { one(1, X, { yellow = 104, green = 105, gray = 105 }),
                        one(2, Y, { source = { type = "trainer", cost = 500 } }),
                        one(3, Z, { source = { type = "trainer", cost = 9000 } }), hidden },
            prices = {}, pins = {}, inventory = { [X] = 5 }, sourceBreakdown = { [X] = { bags = 5 } },
            sale = { values = {}, rank = {} },
        }
        for id, price in pairs(PRICES) do a.prices[id] = price end
        for id, value in pairs(VALUES) do a.sale.values[id], a.sale.rank[id] = value, value end
        return a
    end
    local function go(a)
        searches = 0
        LazyProf.RecipeAvailability:BeginRecalc()
        local steps, meta, route = LazyProf.Pathfinder:PlanRoutes(a)
        LazyProf.RecipeAvailability:EndRecalc()
        return steps, route, meta
    end
    local function own(a, count)
        a.inventory, a.sourceBreakdown = count > 0 and { [X] = count } or {}, count > 0 and { [X] = { bags = count } } or {}
        return a
    end
    local function recipesOf(steps)
        local out = {}
        for _, step in ipairs(steps) do
            if out[#out] ~= step.recipe.id then out[#out + 1] = step.recipe.id end
        end
        return table.concat(out, " ")
    end
    local function searched(route) return candidate(route, "search") or candidate(route, "searchstock") end

    local _, route = go(facts(100))
    T.check("without a memo it is searched", searches == 2 and route.searched == "new", searches)
    _, route = go(facts(100))
    T.eq("every time", searches, 2)

    -- Two points further, two of the owned X used up.
    local memo = {}
    _, route = go(facts(100, memo))
    T.check("the first plan: both searches", searches == 2 and route.searched == "new", searches)
    T.check("fixture: two searched routes, the one with the stock cheaper", candidate(route, "search") ~= nil
        and candidate(route, "searchstock").net < candidate(route, "search").net)
    T.eq("the cheaper one is kept", memo.key, "searchstock")
    for skill = 101, 102 do
        local steps, on = go(own(facts(skill, memo), 105 - skill))
        T.check("at " .. skill .. ": nothing is searched", searches == 0 and on.searched == "carried", searches)
        T.check("one searched route, under its name", candidate(on, "searchstock") ~= nil and candidate(on, "search") == nil)
        local freshSteps, fresh = go(own(facts(skill), 105 - skill))
        T.eq("the same recipes as a fresh one", recipesOf(steps), recipesOf(freshSteps))
        local net, want = searched(on).net, math.min(candidate(fresh, "searchstock").net, candidate(fresh, "search").net)
        T.check("and within a hundredth of its cost", math.abs(net - want) <= 0.01 * want, net .. " / " .. want)
    end

    -- The plan in hand that is the searched route is not walked a second time.
    local cheapest = LazyProf.PathfinderStrategies.cheapest
    local Calculate, replays = cheapest.Calculate, 0
    cheapest.Calculate = function(self, from, to, recipes, inventory, prices, bonus, pins, ctx)
        if ctx and ctx.replay then replays = replays + 1 end
        return Calculate(self, from, to, recipes, inventory, prices, bonus, pins, ctx)
    end
    local function walk(steps)
        local out = {}
        for _, step in ipairs(steps) do
            out[#out + 1] = string.format("%d %d %.9f", step.recipe.id, step.quantity, step.skillEnd)
        end
        return table.concat(out, ", ")
    end
    memo = {}
    local first, firstRoute = go(facts(100, memo))
    T.eq("fixture: the plan in hand is the searched route, whatever its name",
        candidate(firstRoute, firstRoute.kept).net, candidate(firstRoute, "searchstock").net)
    local inHand = LazyProf.Pathfinder:RouteRanges(first, 100)
    local function carriedOn(skill, previous)
        local a = own(facts(skill, memo), 105 - skill)
        a.previous, replays = previous, 0
        local steps, on = go(a)
        return steps, on, replays
    end
    local steps, on, walked = carriedOn(101, inHand)
    T.check("fixture: carried on", on.searched == "carried")
    T.eq("the plan in hand is the same route: one walk", walked, 1)
    T.eq("and both stand among the candidates", candidate(on, "previous").net, candidate(on, "searchstock").net)
    local a = own(facts(101), 4)
    local alone = Calculate(cheapest, 101, 130, a.recipes, a.inventory, a.prices, 0, {},
        { rankSale = a.sale.rank, sale = a.sale.values, replay = inHand, allowGreen = false })
    T.eq("what walking it gives", walk(steps), walk(alone))
    local other = {}
    for i, range in ipairs(inHand) do other[i] = { from = range.from, to = range.to, recipeId = range.recipeId } end
    other.at, other[#other].to = 100, other[#other].to - 2
    _, on, walked = carriedOn(101, other)
    T.eq("another route is walked", walked, 2)
    T.check("as a candidate of its own", candidate(on, "previous") ~= nil and candidate(on, "searchstock") ~= nil)
    _, _, walked = carriedOn(100, inHand)
    T.eq("from the skill it was planned at its bounds are no whole skills: walked", walked, 2)
    cheapest.Calculate = Calculate

    -- Covering more goes before costing less (the world of "the search over the
    -- whole route" where the stock is counted twice).
    memo = {}
    local short = facts(100, memo)
    short.targetSkill, short.sale, short.prices = 120, nil, { [Y] = 40, [Z] = 90 }
    short.recipes = { one(1, Y, { yellow = 104, green = 105, gray = 105 }),
                      one(2, Z, { orange = 105, yellow = 109, green = 110, gray = 110 }),
                      one(3, X, { yellow = 109, green = 110, gray = 110, source = { type = "trainer", cost = 500 } }),
                      one(4, X, { orange = 110 }) }
    _, route = go(own(short, 10))
    T.check("fixture: the one with the stock is cheaper and leaves points open",
        candidate(route, "searchstock").gapLength == 10 and candidate(route, "search").gapLength == 0
        and candidate(route, "searchstock").net < candidate(route, "search").net)
    T.eq("the one that covers more is kept", memo.key, "search")

    -- What changes the facts is planned from the new ones.
    local function after(name, change, from, count)
        local kept = {}
        go(facts(100, kept))
        local a = own(facts(from or 101, kept), count or 4)
        change(a)
        local _, now = go(a)
        T.check("searched again after " .. name, searches == 2 and now.searched == "new", searches)
        return now
    end
    local none = function() end
    after("a changed price", function(a) a.prices[Y] = 11 end)
    after("a changed sale value", function(a) a.sale.rank[1] = 3 end)
    after("a changed target", function(a) a.targetSkill = 125 end)
    after("a new pin", function(a) a.pins = { { from = 120, to = 122, recipeId = 1 } } end)
    after("another recipe learned", function(a) a.recipes[3].learned = true end)
    after("a recipe that came on sale", function(a) a.recipes[4]._testSource = { type = "ah", price = 5 } end)
    after("green recipes allowed", function(a) a.allowGreen = true end)
    after("more of an item owned", none, 101, 6)
    after("a lower start", none, 99)

    memo = {}
    go(facts(100, memo))
    local learned = own(facts(101, memo), 4)
    learned.recipes[2].learned = true
    _, route = go(learned)
    T.check("the planned recipe learned: carried on", searches == 0 and route.searched == "carried", searches)
    for _, c in ipairs(route.candidates) do
        T.check("its fee is in no candidate (" .. c.key .. ")", c.spend < 500, c.spend)
    end
    _, route = go(own(facts(105, memo), 0))
    T.check("all of an item used up: carried on", searches == 0 and candidate(route, "searchstock") ~= nil, searches)

    -- Six points gained some other way: what he would have learned at 100 is
    -- not learned, and for the points left its fee does not pay off any more.
    local function aside(skill, kept, known)
        local a = own(facts(skill, kept), 0)
        a.targetSkill, a.sale, a.prices = 112, nil, { [X] = 100, [Y] = 10 }
        a.recipes = { one(1, X, {}), one(2, Y, { source = { type = "trainer", cost = 800 } }) }
        a.recipes[2].learned = known or false
        return a
    end
    memo = {}
    go(aside(100, memo))
    T.check("fixture: learned at the start", #memo.ranges == 1 and memo.ranges[1].recipeId == 2)
    _, route = go(aside(106, memo, true))
    T.check("learned as planned: carried on", searches == 0 and route.searched == "carried", searches)
    _, route = go(aside(106, memo))
    T.check("not learned on the way: searched again", searches == 1 and route.searched == "new", searches)
    T.eq("and the new route leaves it alone", candidate(route, "search").net, 600)

    memo = {}
    local pinned = facts(100, memo)
    pinned.pins = { { from = 100, to = 102, recipeId = 3 } }
    go(pinned)
    _, route = go(own(facts(102, memo), 3))
    T.check("a pin the skill has passed: carried on", searches == 0 and route.searched == "carried", searches)

    memo = {}
    local fast = facts(100, memo)
    fast.strategy, fast.strategyName = LazyProf.PathfinderStrategies.fastest, "fastest"
    _, route = go(fast)
    T.check("fastest: no search, no memo", searches == 0 and route.searched == nil and next(memo) == nil)
    local hopeless = facts(100, {})
    hopeless.prices = {}
    hopeless.inventory = {}
    _, route = go(hopeless)
    T.check("nothing to find: says nothing of a search", route.searched == nil)
end)

-- The same through BuildPath: what the player does between two plans.
T.section("carried on from calculation to calculation", function()
    local LazyProf = loadRoutes()
    local PF = LazyProf.Pathfinder
    local searches, Ranges = 0, LazyProf.RouteSearch.Ranges
    LazyProf.RouteSearch.Ranges = function(...) searches = searches + 1 return Ranges(...) end
    local milestones = { 75, 150, 225, 300 }
    local CLOTH, BOLT, SILK = 30, 31, 32
    local boltRecipe = { id = 900, name = "Bolt", itemId = BOLT, learned = true, skillRequired = 1,
        skillRange = { orange = 1, yellow = 25, green = 35, gray = 50 },
        reagents = { { itemId = CLOTH, count = 2, name = "Cloth" } } }
    _G.CraftLib.GetRecipeByProduct = function(_, itemId)
        return itemId == BOLT and { { recipe = boltRecipe, professionKey = "tailoring" } } or nil
    end
    LazyProf.db.char.learnedRecipes = { tailoring = { [900] = true } }
    local market = { [CLOTH] = 100, [SILK] = 900 }
    LazyProf.PriceManager.PeekPriceInfo = function(_, id)
        return market[id] and { price = market[id], source = "TSM" } or { source = "none" }
    end
    LazyProf.PriceManager.GetPrices = function(_, ids)
        local prices = {}
        for _, id in ipairs(ids) do prices[id] = market[id] end
        return prices
    end
    LazyProf.PriceProviders = { tsm = { IsAvailable = function() return true end } }
    LazyProf.Client.IsSelfFoundCharacter = function() return false end
    LazyProf.Inventory.ScanAll = function() return {}, {} end
    local known = true
    local function build(skill, more)
        searches = 0
        local long = { yellow = 130, green = 140, gray = 150 }
        local function opts(itemId, source)
            return { yellow = long.yellow, green = long.green, gray = long.gray, source = source,
                     reagents = { { itemId = itemId, count = 1, name = "Reagent" } } }
        end
        local run = {
            profKey = "tailoring", profData = { name = "Tailoring", milestones = milestones },
            recipes = { recipe(1, "Shirt", opts(BOLT, not known and { type = "trainer", cost = 300 } or nil)),
                        recipe(2, "Robe", opts(SILK)) },
            startSkill = skill, actualSkill = skill, hasProfession = true,
        }
        for key, value in pairs(more or {}) do run[key] = value end
        return PF:BuildPath(run)
    end
    local choices = LazyProf.CharStore:Get().craftChoices
    PF:SetTargetSkill("tailoring", 130, 100, milestones)

    T.eq("the first plan is searched", build(100).route.searched, "new")
    T.eq("the next carried on", build(101).route.searched, "carried")
    T.eq("without a search", searches, 0)
    local function again(name, skill)
        T.eq("searched again after " .. name, build(skill).route.searched, "new")
        T.eq("and carried on from there (" .. name .. ")", build(skill).route.searched, "carried")
    end
    choices[BOLT] = "buy"
    again("a choice that takes a made price away", 102)
    T.eq("fixture: the made price is gone", next(build(102).madePrices), nil)
    choices[BOLT] = nil
    again("taking it back", 102)
    market[BOLT] = 250
    again("a scan", 102)
    choices[BOLT] = "craft"
    again("a choice for an item that has a price", 102)
    LazyProf.db.profile.materialResolution = "none"
    again("a changed setting", 102)
    LazyProf.db.profile.materialResolution = "cost"
    PF:SetTargetSkill("tailoring", 125, 102, milestones)
    again("a changed target", 102)
    PF:PinRange("tailoring", 110, 112, 2)
    again("a pin", 102)
    PF:UnpinAt("tailoring", 110)
    again("its reset", 102)
    PF:PinRange("tailoring", 102, 103, 2)
    again("a pin right here", 102)
    T.eq("carried on past it", build(103).route.searched, "carried")

    -- A plan from skill 1 is no step on the way.
    local memo = PF.searched.tailoring
    local ranges, key = memo.ranges, memo.key
    T.eq("plan from skill 1: searched", build(1, { planFromOne = true, planning = true }).route.searched, "new")
    T.check("the memo is as it was", PF.searched.tailoring == memo and memo.ranges == ranges and memo.key == key)
    T.eq("and the plan goes on", build(104).route.searched, "carried")

    -- The recipe the plan said to learn.
    known = false
    again("a recipe that is not known", 104)
    known = true
    T.eq("learned as planned: carried on", build(105).route.searched, "carried")
    LazyProf.db.profile.strategy = "fastest"
    T.eq("fastest: no search", build(105).route.searched, nil)
    LazyProf.db.profile.strategy = "cheapest"
    _G.CraftLib.GetRecipeByProduct = function() return nil end
end)

T.section("candidates: fastest keeps its single run", function()
    local LazyProf = loadRoutes()
    local recipes, prices, values = example()
    local steps, _, route = plan(LazyProf, "fastest", 100, 120, recipes, prices, { values = values, rank = values })
    T.eq("one candidate", #route.candidates, 1)
    T.eq("named after the strategy", route.kept, "fastest")
    -- Worked out here from the steps it returned: leather, the pattern when
    -- shoes are on the route, and what each craft sells for.
    local spend, back, shoes = 0, 0, false
    for _, step in ipairs(steps) do
        spend = spend + step.quantity * 4 * 1000
        back = back + step.quantity * values[step.recipe.id]
        if step.recipe.id == 2 then shoes = true end
    end
    if shoes then spend = spend + 20000 end
    T.check("fixture: the run has steps", #steps > 0 and spend > 0)
    T.eq("what it spends, by the same accounting", route.candidates[1].spend, spend)
    T.eq("what comes back", route.candidates[1].sale, back)
    T.eq("its net", route.candidates[1].net, spend - back)
    T.check("its steps carry the sale value", steps[1].saleEach == values[steps[1].recipe.id])
end)

T.section("the whole calculation", function()
    local LazyProf = loadRoutes()
    local PF = LazyProf.Pathfinder
    local sell = { [501] = 500, [502] = 3500, [503] = 100, [504] = 100 }
    LazyProf.Client.GetItemInfo = function(_, itemId)
        if not sell[itemId] then return nil end
        return "Item " .. itemId, nil, 1, 1, 1, "", "", 1, "", "icon", sell[itemId]
    end
    LazyProf.PriceManager.GetPrices = function(_, ids)
        local prices = {}
        for _, id in ipairs(ids) do prices[id] = (id == LEATHER) and 1000 or nil end
        return prices
    end
    local milestones = { 75, 150, 225, 300 }
    local function build(profKey)
        local recipes = example()
        -- Grey long before the start (80), and grey at 95: only a racial
        -- bonus of 15 keeps the second one in range at skill 100.
        recipes[#recipes + 1] = recipe(3, "Old Boots", { itemId = 503, orange = 50, yellow = 60, green = 70, gray = 80,
            reagents = { { itemId = LEATHER, count = 1, name = "Leather" } } })
        recipes[#recipes + 1] = recipe(4, "Old Gloves", { itemId = 504, orange = 55, yellow = 75, green = 85, gray = 95,
            reagents = { { itemId = LEATHER, count = 1, name = "Leather" } } })
        return PF:BuildPath({
            profKey = profKey or "leatherworking", profData = { name = "Leatherworking", milestones = milestones },
            recipes = recipes, startSkill = 100, actualSkill = 100, hasProfession = true,
        })
    end
    PF:SetTargetSkill("leatherworking", 120, 100, milestones)
    PF:SetTargetSkill("engineering", 120, 100, milestones)

    local path = build()
    T.eq("the path carries the sale table", path.sale.values[2], 3500)
    T.eq("its mode", path.sale.mode, "vendor")
    T.eq("the route that was kept", path.route.kept, "sale")
    T.eq("the steps are that route's", onlyRecipe(path.steps), 2)
    T.eq("all three candidates are reported", #path.route.candidates, 3)
    T.check("a recipe grey before the start is not looked up", path.sale.values[3] == nil and path.sale.values[4] == nil)

    -- The racial bonus reaches the sale table: a gnome's +15 Engineering
    -- keeps the recipe that goes grey at 95 in range.
    _G.CraftLib.GetActiveProfile = function() return "TBC" end
    _G.UnitRace = function() return "Gnome", "Gnome" end
    local gnome = build("engineering")
    T.eq("fixture: the bonus is in force", gnome.racialBonus, 15)
    T.eq("a recipe the racial bonus keeps alive is looked up", gnome.sale.values[4], 100)
    T.check("one that is grey even so is not", gnome.sale.values[3] == nil)
    _G.CraftLib.GetActiveProfile = nil
    _G.UnitRace = function() return "Human", "Human" end

    -- The kept route is remembered per character and profession.
    local store = LazyProf.CharStore:Profession("leatherworking")
    local remembered = store.route
    T.check("the kept route is remembered", type(remembered) == "table" and #remembered == 1 and remembered[1].recipeId == 2)
    T.check("with its range", remembered[1].from == 100 and remembered[1].to == 120)

    -- With reagents in hand the next calculation plans it as a candidate, and
    -- while it is kept the memory is left as it was (not rewritten from the replay).
    LazyProf.Inventory.ScanAll = function() return { [LEATHER] = 80 }, { [LEATHER] = { bags = 80 } } end
    store.route = { { from = 100, to = 110, recipeId = 2 }, { from = 110, to = 120, recipeId = 2 } }
    path = build()
    T.eq("with reagents in hand the remembered plan is kept", path.route.kept, "previous")
    T.check("and the memory keeps its two ranges as they were", #store.route == 2 and store.route[1].from == 100
        and store.route[1].to == 110 and store.route[2].from == 110 and store.route[2].to == 120)
    -- A raised target: what lies beyond the remembered plan is added to it.
    -- (Sale values off and plenty of leather owned, so every route costs the
    -- same nothing and the plan in hand stays.)
    LazyProf.db.profile.saleValueMode = "none"
    LazyProf.Inventory.ScanAll = function() return { [LEATHER] = 400 }, { [LEATHER] = { bags = 400 } } end
    store.route = { at = 100, { from = 100, to = 110, recipeId = 1 }, { from = 110, to = 120, recipeId = 1 } }
    PF:SetTargetSkill("leatherworking", 130, 100, milestones)
    path = build()
    T.eq("a raised target: the plan in hand is still kept", path.route.kept, "previous")
    T.check("its remembered part stays", store.route[1].from == 100 and store.route[1].to == 110 and store.route[2].to == 120)
    T.check("what lies beyond it is added", store.route[#store.route].to == 130, store.route[#store.route].to)
    T.eq("and it still knows where it was planned from", store.route.at, 100)
    PF:SetTargetSkill("leatherworking", 120, 100, milestones)
    LazyProf.db.profile.saleValueMode = "vendor"

    -- When another route is kept, that route is what is remembered from then on.
    store.route = { at = 100, { from = 100, to = 120, recipeId = 1 } }   -- gauntlets: clearly dearer by net than shoes
    LazyProf.Inventory.ScanAll = function() return { [LEATHER] = 1 }, { [LEATHER] = { bags = 1 } } end
    path = build()
    T.check("fixture: the plan in hand was a candidate and lost", path.route.kept ~= "previous"
        and path.route.candidates[#path.route.candidates].key == "previous", path.route.kept)
    T.eq("the newly kept route replaces the memory", store.route[1].recipeId, 2)
    T.eq("with the skill it was planned at", store.route.at, 100)
    LazyProf.Inventory.ScanAll = function() return {}, {} end

    -- Choosing a recipe for a range forgets what was remembered there, and
    -- only there; resetting it does the same, so the planner chooses again.
    store.route = { { from = 100, to = 110, recipeId = 2 }, { from = 110, to = 120, recipeId = 2 } }
    PF:PinRange("leatherworking", 104, 112, 1)
    T.eq("pinning clips the remembered ranges around the pin", #store.route, 2)
    T.check("the part before the pin stays", store.route[1].from == 100 and store.route[1].to == 104)
    T.check("the part after the pin stays", store.route[2].from == 112 and store.route[2].to == 120)
    store.route = { { from = 100, to = 120, recipeId = 1 } }
    PF:UnpinAt("leatherworking", 105)
    T.eq("unpinning forgets the pin's range", #store.route, 2)
    T.check("and keeps the rest", store.route[1].to == 104 and store.route[2].from == 112)
    PF:UnpinAt("leatherworking", 105)
    T.eq("unpinning where no pin is changes nothing", #store.route, 2)
    PF:PinRange("leatherworking", 100, 120, 1)
    T.check("a pin over everything leaves nothing remembered", store.route == nil or #store.route == 0)
    store.route = { { from = 100, to = 120, recipeId = 2 } }
    PF:ClearPins("leatherworking")
    T.check("clearing the pins forgets the route", store.route == nil)

    -- A what-if from skill 1 neither uses nor replaces the memory.
    build()
    local before = store.route
    T.check("fixture: remembered again", before ~= nil)
    local whatIf = PF:BuildPath({
        profKey = "leatherworking", profData = { name = "Leatherworking", milestones = milestones },
        recipes = example(), startSkill = 100, actualSkill = 100, hasProfession = true, planFromOne = true, planning = true,
    })
    T.check("a what-if does not replace the remembered route", store.route == before)
    for _, c in ipairs(whatIf.route.candidates) do
        T.check("a what-if does not replay it (" .. c.key .. ")", c.key ~= "previous")
    end
    -- Fastest has one route; a look at it leaves the memory alone.
    LazyProf.db.profile.strategy = "fastest"
    local fastPath = PF:BuildPath({
        profKey = "leatherworking", profData = { name = "Leatherworking", milestones = milestones },
        recipes = example(), startSkill = 100, actualSkill = 100, hasProfession = true,
    })
    T.eq("fastest: its own route", fastPath.route.kept, "fastest")
    T.check("fastest: the remembered route is still there", store.route == before)
    LazyProf.db.profile.strategy = "cheapest"
    -- Nothing left to plan: nothing to remember.
    PF:SetTargetSkill("leatherworking", 101, 100, milestones)
    local done = PF:BuildPath({
        profKey = "leatherworking", profData = { name = "Leatherworking", milestones = milestones },
        recipes = example(), startSkill = 101, actualSkill = 101, hasProfession = true,
    })
    T.check("fixture: nothing left", #done.steps == 0)
    T.check("an empty path forgets the route", store.route == nil)
    PF:SetTargetSkill("leatherworking", 120, 100, milestones)

    -- The stock the scan reports reaches the planner.
    local stockMeta = { bagsOnly = true }
    LazyProf.Inventory.ScanAll = function() return { [LEATHER] = 80 }, { [LEATHER] = { bank = 80 } }, stockMeta end
    path = build()
    T.check("scanned stock: what the scan says of it travels on the path", path.stockMeta == stockMeta)
    local stockCandidate
    for _, c in ipairs(path.route.candidates) do
        if c.key == "stock" then stockCandidate = c end
    end
    T.check("scanned stock: a stock route is planned", stockCandidate ~= nil)
    -- (With the leather owned both recipes pay for themselves; the Shoes
    -- leave more per craft (P130), so the stock route buys their pattern,
    -- 20000, and nothing else.)
    T.eq("scanned stock: the leather in the bank is not bought again, only the Shoes' pattern",
        stockCandidate and stockCandidate.spend, 20000)
    T.eq("scanned stock: the market route is costed with it too", path.route.candidates[1].spend, 0)
    T.check("scanned stock: the path carries it", path.inventory[LEATHER] == 80)
    LazyProf.Inventory.ScanAll = function() return {}, {} end
    store.route = nil
    T.check("a scan with nothing to say: nothing on the path", build().stockMeta == nil)
    store.route = nil

    LazyProf.db.profile.saleValueMode = "none"
    path = build()
    T.eq("sale values off: the market route", path.route.kept, "market")
    T.eq("with the learned recipe", onlyRecipe(path.steps), 1)
    T.check("and nothing counted as sold", next(path.sale.values) == nil)
    LazyProf.db.profile.saleValueMode = "vendor"
end)

-- What the planner needs before it plans anything: a character that is not
-- Self-Found, an auction addon, and auction data for the reagents that are
-- not vendor items.
T.section("requirement", function()
    local LazyProf = loadRoutes()
    local PF = LazyProf.Pathfinder
    local milestones = { 75, 150, 225, 300 }
    local THREAD = 20
    local sources = {}
    LazyProf.PriceManager.PeekPriceInfo = function(_, id)
        local source = sources[id] or "none"
        return { price = source ~= "none" and 100 or nil, source = source }
    end
    LazyProf.PriceManager.GetPrices = function(_, ids)
        local prices = {}
        for _, id in ipairs(ids) do
            if sources[id] and sources[id] ~= "none" then prices[id] = 1000 end
        end
        return prices
    end
    local tsm = { IsAvailable = function() return true end }
    local auctionator = { IsAvailable = function() return false end }
    LazyProf.PriceProviders = { tsm = tsm, auctionator = auctionator }
    local selfFound = false
    LazyProf.Client.IsSelfFoundCharacter = function()
        if selfFound == "fail" then error("flag unreadable") end
        return selfFound
    end
    local function recipes()
        local list = example()
        list[1].reagents[#list[1].reagents + 1] = { itemId = THREAD, count = 1, name = "Thread" }
        -- Grey before 100: its reagent is out of range and counts for nothing.
        list[#list + 1] = recipe(3, "Old Boots", { itemId = 503, orange = 50, yellow = 60, green = 70, gray = 80,
            reagents = { { itemId = 99, count = 1, name = "Old Hide" } } })
        return list
    end
    local function build(from)
        return PF:BuildPath({
            profKey = "leatherworking", profData = { name = "Leatherworking", milestones = milestones },
            recipes = recipes(), startSkill = from or 100, actualSkill = from or 100, hasProfession = true,
        })
    end
    PF:SetTargetSkill("leatherworking", 120, 100, milestones)

    -- Self-Found comes first, whatever else is missing.
    selfFound = true
    tsm.IsAvailable = function() return false end
    T.eq("game Self-Found: no plan", PF:Requirement(recipes(), 100, 120, 0), "selfFound")
    local path, key = build()
    T.check("game Self-Found: BuildPath returns no path but the key", path == nil and key == "selfFound", tostring(key))
    T.eq("and the planner remembers why", PF.lastNotice, "selfFound")

    -- No auction addon.
    selfFound = false
    T.eq("no auction addon", PF:Requirement(recipes(), 100, 120, 0), "noAddon")
    selfFound = "fail"
    T.eq("a Self-Found flag that cannot be read counts as not Self-Found", PF:Requirement(recipes(), 100, 120, 0), "noAddon")
    selfFound = false
    auctionator.IsAvailable = function() return true end
    T.check("Auctionator alone is enough", PF:Requirement(recipes(), 100, 120, 0) ~= "noAddon")
    auctionator.IsAvailable = function() return false end
    tsm.IsAvailable = function() return true end

    -- An addon, but no auction price for any reagent that is not a vendor item.
    sources = { [THREAD] = "Vendor" }
    T.eq("addon, no auction data", PF:Requirement(recipes(), 100, 120, 0), "noData")
    path, key = build()
    T.check("addon, no auction data: no path, the key", path == nil and key == "noData", tostring(key))
    -- A planning calculation keeps its verdict apart from the live one.
    PF.lastNotice = nil
    local planned, planKey = PF:BuildPath({
        profKey = "leatherworking", profData = { name = "Leatherworking", milestones = milestones },
        recipes = recipes(), startSkill = 100, actualSkill = 100, hasProfession = true, planning = true,
    })
    T.check("planning, no data: no path, the key", planned == nil and planKey == "noData", tostring(planKey))
    T.eq("planning: its verdict is kept apart", PF.planningNotice, "noData")
    T.eq("planning: the live notice is untouched", PF.lastNotice, nil)
    build()

    -- A calculation that returns early (no open profession, unknown
    -- profession) forgets the reason a calculation before it gave.
    T.eq("the refusal is remembered", PF.lastNotice, "noData")
    local savedProfessions = LazyProf.Professions
    LazyProf.Professions = { GetActive = function() return nil end, Get = function() return nil end }
    PF:Calculate("test")
    T.eq("an early return from Calculate leaves no notice", PF.lastNotice, nil)
    PF.planningNotice = "noData"
    PF.lastNotice = "noAddon"
    PF:CalculateForProfession("nothing")
    T.eq("an early return from CalculateForProfession leaves no planning notice", PF.planningNotice, nil)
    T.eq("and leaves the live notice alone", PF.lastNotice, "noAddon")
    PF.lastNotice = nil
    LazyProf.Professions = savedProfessions

    -- A reagent without an item id is skipped, not an error.
    do
        local list = recipes()
        list[1].reagents[#list[1].reagents + 1] = { count = 1, name = "Nameless" }
        local ok, result = pcall(PF.Requirement, PF, list, 100, 120, 0)
        T.check("a reagent without an item id: no error", ok, tostring(result))
        T.eq("and the answer is unchanged", result, "noData")
    end

    -- One reagent with a TSM price among unpriced ones is enough.
    sources = { [THREAD] = "none", [LEATHER] = "TSM" }
    T.eq("one TSM-priced reagent: plan", PF:Requirement(recipes(), 100, 120, 0), nil)
    sources = { [LEATHER] = "Auctionator" }
    T.eq("one Auctionator-priced reagent: plan", PF:Requirement(recipes(), 100, 120, 0), nil)
    -- The verdict is about the auction addon having data at all, not about
    -- the range: one TSM price for a reagent of a recipe outside the range
    -- (grey before the start) is enough to plan, and the range's unpriced
    -- reagents speak as "no price" gaps.
    sources = { [99] = "TSM" }
    T.eq("a priced reagent anywhere in the profession: plan", PF:Requirement(recipes(), 100, 120, 0), nil)
    path, key = build()
    T.check("a path, not the no-data notice", path ~= nil and key == nil, tostring(key))
    local noPrice = path and path.gaps[1]
    T.check("the range shows as a no-price gap", noPrice ~= nil and noPrice.reason == LazyProf.StrategyCore.GAP_NO_PRICE,
        noPrice and noPrice.reason)
    T.eq("and no notice remembered", PF.lastNotice, nil)
    -- The set asked about is the calculation's (CollectPrices: every reagent
    -- of the profession and what those are made from), when given.
    sources = { [77] = "TSM" }
    T.eq("a priced item of the asked set: plan", PF:Requirement(recipes(), 100, 120, 0, { 77 }), nil)
    T.eq("not in the asked set: no data", PF:Requirement(recipes(), 100, 120, 0, { 99, THREAD }), "noData")

    -- Owned reagents never make a range "no data": with no auction price at
    -- all, a reagent of the range in the bags still lets the planner plan.
    sources = {}
    T.eq("no auction price, nothing owned: no data", PF:Requirement(recipes(), 100, 120, 0, nil, {}), "noData")
    T.eq("no auction price, a reagent of the range owned: plan",
        PF:Requirement(recipes(), 100, 120, 0, nil, { [LEATHER] = 40 }), nil)
    T.eq("owned, but only for a recipe outside the range: no data",
        PF:Requirement(recipes(), 100, 120, 0, nil, { [99] = 40 }), "noData")
end)

T.section("requirement: all vendor reagents plan", function()
    local LazyProf = loadRoutes()
    local PF = LazyProf.Pathfinder
    local milestones = { 75, 150, 225, 300 }
    LazyProf.PriceManager.PeekPriceInfo = function() return { price = 1000, source = "Vendor" } end
    LazyProf.PriceManager.GetPrices = function(_, ids)
        local prices = {}
        for _, id in ipairs(ids) do prices[id] = 1000 end
        return prices
    end
    LazyProf.Client.IsSelfFoundCharacter = function() return false end
    T.eq("every reagent from a vendor: nothing missing", PF:Requirement(example(), 100, 120, 0), nil)
    PF:SetTargetSkill("leatherworking", 120, 100, milestones)
    local path, key = PF:BuildPath({
        profKey = "leatherworking", profData = { name = "Leatherworking", milestones = milestones },
        recipes = example(), startSkill = 100, actualSkill = 100, hasProfession = true,
    })
    T.check("a path with steps", path ~= nil and #path.steps > 0 and key == nil, tostring(key))
    T.eq("and no notice remembered", PF.lastNotice, nil)
end)

T.section("requirement: nothing left is not a missing-data case", function()
    local LazyProf = loadRoutes()
    local PF = LazyProf.Pathfinder
    local milestones = { 75, 150, 225, 300 }
    LazyProf.PriceManager.PeekPriceInfo = function() return { source = "none" } end
    LazyProf.PriceManager.GetPrices = function() return {} end
    LazyProf.Client.IsSelfFoundCharacter = function() return false end
    T.eq("start at the target: no notice", PF:Requirement(example(), 120, 120, 0), nil)
    PF:SetTargetSkill("leatherworking", 120, 100, milestones)
    local path = PF:BuildPath({
        profKey = "leatherworking", profData = { name = "Leatherworking", milestones = milestones },
        recipes = example(), startSkill = 120, actualSkill = 120, hasProfession = true,
    })
    T.check("nothing left", path ~= nil and path.nothingLeft == true)
end)

-- A reagent the character makes from priced reagents (a bolt from cloth) and
-- that has no buy price is planned at its made price: the recipe using it is
-- not a "no price" stretch, the shopping list makes it, and the made price
-- never stands in the buy-price table (no Shopping row shows it as a buy
-- price). Not when the shopping list would not make it: material resolution
-- "never" (always buy) or the player's choice "buy" for the item.
T.section("made prices: a reagent made from priced reagents", function()
    local LazyProf = loadRoutes()
    local PF = LazyProf.Pathfinder
    local milestones = { 75, 150, 225, 300 }
    local CLOTH, BOLT, BOLT_RECIPE = 30, 31, 900
    local boltRecipe = { id = BOLT_RECIPE, name = "Bolt", itemId = BOLT, learned = true, skillRequired = 1,
        skillRange = { orange = 1, yellow = 25, green = 35, gray = 50 },
        reagents = { { itemId = CLOTH, count = 2, name = "Cloth" } } }
    _G.CraftLib.GetRecipeByProduct = function(_, itemId)
        if itemId == BOLT then return { { recipe = boltRecipe, professionKey = "tailoring" } } end
        return nil
    end
    LazyProf.db.char.learnedRecipes = { tailoring = { [BOLT_RECIPE] = true } }
    LazyProf.PriceManager.PeekPriceInfo = function(_, id)
        if id == CLOTH then return { price = 100, source = "TSM" } end
        return { source = "none" }
    end
    LazyProf.PriceManager.GetPrices = function(_, ids)
        local prices = {}
        for _, id in ipairs(ids) do if id == CLOTH then prices[id] = 100 end end
        return prices
    end
    LazyProf.PriceProviders = { tsm = { IsAvailable = function() return true end } }
    LazyProf.Client.IsSelfFoundCharacter = function() return false end
    LazyProf.Inventory.ScanAll = function() return {}, {} end
    local function shirts()
        return { recipe(1, "Shirt", { itemId = 601, reagents = { { itemId = BOLT, count = 1, name = "Bolt" } } }) }
    end
    local function build()
        return PF:BuildPath({
            profKey = "tailoring", profData = { name = "Tailoring", milestones = milestones },
            recipes = shirts(), startSkill = 100, actualSkill = 100, hasProfession = true,
        })
    end
    PF:SetTargetSkill("tailoring", 120, 100, milestones)
    LazyProf.db.profile.strategy = "cheapest"
    LazyProf.db.profile.materialResolution = "cost"
    local choices = LazyProf.CharStore:Get().craftChoices

    local path = build()
    T.check("fixture: a path", path ~= nil)
    T.eq("no gap: the bolt is priced as made", path and #path.gaps, 0)
    T.check("the shirt is planned", path and #path.steps > 0 and onlyRecipe(path.steps) == 1)
    T.check("the made price is not in the buy-price table", path and path.prices[BOLT] == nil)
    T.eq("the path carries the made price (2 cloth)", path and path.madePrices and path.madePrices[BOLT], 200)
    local missing = PF:CalculateMissingMaterials(path.steps, {}, {}, path.prices)
    local boltRow, clothRow
    for _, row in ipairs(missing.rows or {}) do
        if row.itemId == BOLT then boltRow = row end
        if row.itemId == CLOTH then clothRow = row end
    end
    T.check("the shopping list makes the bolt", boltRow ~= nil and boltRow.crafted == true)
    T.check("its row shows no buy price", boltRow ~= nil and boltRow.unitPrice == nil)
    T.check("and buys the cloth", clothRow ~= nil and clothRow.unitPrice == 100)

    -- Always buy: the list would not make it, so no made price.
    LazyProf.db.profile.materialResolution = "none"
    path = build()
    T.check("always buy: a no-price gap", path and path.gaps[1] and path.gaps[1].reason == LazyProf.StrategyCore.GAP_NO_PRICE)
    T.check("always buy: no made price", path and (path.madePrices or {})[BOLT] == nil)
    LazyProf.db.profile.materialResolution = "cost"

    -- The player's choice "buy" for the bolt: the same.
    choices[BOLT] = "buy"
    path = build()
    T.check("choice buy: a no-price gap", path and path.gaps[1] and path.gaps[1].reason == LazyProf.StrategyCore.GAP_NO_PRICE)
    choices[BOLT] = nil

    -- A bolt whose cloth has no price either: no made price.
    LazyProf.PriceManager.GetPrices = function() return {} end
    path = build()
    T.check("cloth unpriced too: a no-price gap", path and path.gaps[1] and path.gaps[1].reason == LazyProf.StrategyCore.GAP_NO_PRICE)
    -- Owned cloth without a price gives no made price: a made price comes
    -- only from priced reagents (the stretch is a "no price" gap).
    LazyProf.Inventory.ScanAll = function() return { [CLOTH] = 100 }, { [CLOTH] = { bags = 100 } } end
    path = build()
    T.check("cloth owned but unpriced: no made price", path and (path.madePrices or {})[BOLT] == nil)
    T.check("cloth owned but unpriced: a no-price gap",
        path and path.gaps[1] and path.gaps[1].reason == LazyProf.StrategyCore.GAP_NO_PRICE)
    _G.CraftLib.GetRecipeByProduct = function() return nil end
end)

-- Property: on real recipe data the kept route never costs the player more than
-- the market-price route, whatever is owned and whatever the crafts sell for;
-- and with neither, the market-price route is the snapshot's.
-- market, search: what those two routes cost in copper with nothing owned and
-- no sale values.
local CASES = {
    { name = "tbc_leatherworking_300_375", interface = 20505, prof = "leatherworking", from = 300, to = 375,
      market = 1845483, search = 1845483 },
    { name = "vanilla_enchanting_1_300", interface = 11508, prof = "enchanting", from = 1, to = 300,
      market = 1108485, search = 1108624 },
    { name = "tbc_engineering_1_375", interface = 20505, prof = "engineering", from = 1, to = 375,
      market = 2262368, search = 2345295 },
    { name = "wotlk_alchemy_1_450", interface = 30403, prof = "alchemy", from = 1, to = 450,
      market = 3094435, search = 2994417 },
    { name = "sod_tailoring_1_300", interface = 11508, sod = true, prof = "tailoring", from = 1, to = 300,
      market = 2483954, search = 2405203 },
    { name = "forever_tailoring_1_300", interface = 16001, camelot = true, prof = "tailoring", from = 1, to = 300,
      market = 2955378, search = 2932329 },
    { name = "forever_alchemy_1_300", interface = 16001, camelot = true, prof = "alchemy", from = 1, to = 300,
      market = 1844404, search = 1846211 },
    { name = "forever_tailoring_1_225", interface = 16001, camelot = true, prof = "tailoring", from = 1, to = 225,
      market = 1359138, search = 1329714 },
}

-- The owner's case of 2026-11-26 on the bundled WoW Forever data:
-- Leatherworking 250-255 with 208 Thick Leather, 14 Cured Thick Hide and 59
-- Rugged Leather owned, the prices the receipt showed and the vendor values
-- of the crafts. Wild Leather Leggings (yellow) use owned leather and sell
-- for 1g 15s 85c; Blue Suede Shoes (orange) need a bought Rune Thread and
-- Blue Dye and sell for 96s 65c. Both pay for themselves.
T.section("the owner's Leatherworking 250-255 on Forever data", function()
    local CraftLib = harness.loadCraftLib(16001, { camelot = true })
    local LazyProf = harness.loadLazyProf(ROUTE_FILES)
    LazyProf.Client = LazyProf.Client or {}
    LazyProf.Client.PlayerSkill = function() return 0 end
    LazyProf.Client.GetItemInfo = function() return nil end
    LazyProf.Client.KnowsSpell = function() return false end
    LazyProf.PriceManager = { PeekPriceInfo = function() return { price = 1, source = "TSM" } end }
    LazyProf.db.profile.strategy = "cheapest"
    local PF = LazyProf.Pathfinder
    local LEGS, CLOAK, SHOES = 10572, 10574, 1255048
    local THICK, WILDVINE, HIDE, RUGGED, RUNE_THREAD, BLUE_DYE = 4304, 8153, 8172, 8170, 14341, 6260
    local function known()
        local recipes = LazyProf.Utils.DeepCopy(CraftLib:GetProfession("leatherworking").recipes)
        for _, r in ipairs(recipes) do r.learned = true end
        return recipes
    end
    local byId = {}
    for _, r in ipairs(known()) do byId[r.id] = r end
    local stock = { [THICK] = 208, [HIDE] = 14, [RUGGED] = 59 }
    local breakdown = {}
    for itemId, n in pairs(stock) do breakdown[itemId] = { bags = n } end
    local values = { [LEGS] = 11585, [CLOAK] = 9028, [SHOES] = 9665 }
    local function pricesWith(hide)
        local prices = harness.priceTable(known())
        prices[THICK], prices[WILDVINE], prices[HIDE] = 300, 50, hide
        prices[RUGGED], prices[RUNE_THREAD], prices[BLUE_DYE] = 400, 4275, 43
        return prices
    end
    local function account(steps, hide)
        return PF:Account(steps, stock, breakdown, pricesWith(hide), values)
    end

    -- The plan the owner saw: its account is the receipt in the screenshot.
    local seen = { { recipe = byId[LEGS], quantity = 7, skillStart = 250 },
                   { recipe = byId[SHOES], quantity = 1, skillStart = 254.525 } }
    local a = account(seen, 2000)
    T.eq("fixture: the plan seen in game costs what its receipt said (50s 18c, back 9g 7s 60c)",
        a.spend .. "/" .. a.sale, "5018/90760")

    for _, case in ipairs({
        { hide = 2000, last = LEGS, why = "a hide at 20s: an 8th legging leaves 74s 85c, the shoes 53s 47c" },
        { hide = 3000, last = LEGS, why = "a hide at 30s: 54s 85c against 53s 47c" },
        { hide = 3100, last = SHOES, why = "a hide at 31s: 52s 85c against 53s 47c" },
        { hide = 10000, last = SHOES, why = "a hide at 1g: the legging costs more than it sells for" },
    }) do
        local steps, _, route = plan(LazyProf, "cheapest", 250, 255, known(), pricesWith(case.hide),
            { values = values, rank = values }, stock, breakdown)
        local p = "hide " .. case.hide .. ": "
        T.check(p .. "the route opens with the leggings from owned leather",
            steps[1].recipe.id == LEGS and steps[1].quantity == 7, steps[1].recipe.name .. " x" .. steps[1].quantity)
        T.eq(p .. "the last point (" .. case.why .. ")", steps[#steps].recipe.id, case.last)
        -- Checked against the one accounting: the kept route costs no more
        -- than the other last point, nor than five shoes from 250.
        local other = { { recipe = byId[LEGS], quantity = 7, skillStart = 250 },
            { recipe = byId[case.last == LEGS and SHOES or LEGS], quantity = 1, skillStart = 254.525 } }
        local shoes = { { recipe = byId[SHOES], quantity = 5, skillStart = 250 } }
        local kept = candidate(route, route.kept)
        T.check(p .. "no dearer than the other last point", kept.net <= account(other, case.hide).net,
            tostring(kept.net) .. " vs " .. tostring(account(other, case.hide).net))
        T.check(p .. "far cheaper than five shoes", kept.net < account(shoes, case.hide).net,
            tostring(kept.net) .. " vs " .. tostring(account(shoes, case.hide).net))
    end
end)

T.section("property: never dearer than a market route that covers as much", function()
    local kept = {}
    for _, case in ipairs(CASES) do
        local CraftLib = harness.loadCraftLib(case.interface, { sod = case.sod, camelot = case.camelot })
        local LazyProf = harness.loadLazyProf(ROUTE_FILES)
        LazyProf.Client = LazyProf.Client or {}
        LazyProf.Client.PlayerSkill = function() return 0 end
        LazyProf.Client.GetItemInfo = function() return nil end
        LazyProf.PriceManager = { PeekPriceInfo = function() return { price = 1, source = "TSM" } end }
        local prof = CraftLib:GetProfession(case.prof)
        local function fresh()
            local recipes = LazyProf.Utils.DeepCopy(prof.recipes)
            for _, r in ipairs(recipes) do r.learned = false end
            return recipes
        end
        local prices = harness.priceTable(fresh())

        -- Synthetic sale values on every third recipe, synthetic stock of
        -- every fourth reagent.
        local values, n = {}, 0
        for _, r in ipairs(fresh()) do
            n = n + 1
            if n % 3 == 0 then values[r.id] = (r.id * 13) % 400 end
        end
        local ids = {}
        for itemId in pairs(prices) do ids[#ids + 1] = itemId end
        table.sort(ids)
        local inventory, breakdown = {}, {}
        for i, itemId in ipairs(ids) do
            if i % 4 == 0 then
                inventory[itemId] = 20
                breakdown[itemId] = { bags = 20 }
            end
        end

        for _, variant in ipairs({
            { label = "sale", sale = { values = values, rank = values } },
            { label = "stock", inventory = inventory, breakdown = breakdown },
            { label = "sale and stock", sale = { values = values, rank = values }, inventory = inventory, breakdown = breakdown },
        }) do
            local steps, meta, route = plan(LazyProf, "cheapest", case.from, case.to, fresh(), prices, variant.sale,
                variant.inventory, variant.breakdown)
            local market, keptCandidate = candidate(route, "market"), candidate(route, route.kept)
            T.check(case.name .. " (" .. variant.label .. "): the kept route covers at least as much as the market route",
                keptCandidate.gapLength <= market.gapLength + 1,
                tostring(keptCandidate.gapLength) .. " vs " .. tostring(market.gapLength))
            if math.abs(market.gapLength - keptCandidate.gapLength) <= 1 then
                T.check(case.name .. " (" .. variant.label .. "): not dearer than the market route when it covers as much",
                    keptCandidate.net <= market.net, tostring(keptCandidate.net) .. " vs " .. tostring(market.net))
            end
            local best, lowest = math.huge, math.huge
            for _, c in ipairs(route.candidates) do best = math.min(best, c.gapLength) end
            for _, key in ipairs({ "market", "sale", "stock" }) do
                local c = candidate(route, key)
                if c and c.gapLength <= best + 1 then lowest = math.min(lowest, c.net) end
            end
            T.check(case.name .. " (" .. variant.label .. "): not dearer than any route planned step by step that covers as much",
                keptCandidate.net <= lowest, tostring(keptCandidate.net) .. " vs " .. tostring(lowest))
            T.check(case.name .. " (" .. variant.label .. "): a searched route was planned", candidate(route, "search") ~= nil)
            T.check(case.name .. " (" .. variant.label .. "): more than one route was planned", #route.candidates > 1)
            kept[#kept + 1] = string.format("%s (%s): kept %s of %d", case.name, variant.label, route.kept, #route.candidates)
        end

        -- Buy the kept route's whole list, come back and plan again: the
        -- plan that was shopped for needs nothing more, and whatever is kept
        -- costs the player no more than it. (Recipes are known here, so
        -- "spend" is reagents only.)
        local function known()
            local recipes = fresh()
            for _, r in ipairs(recipes) do r.learned = true end
            return recipes
        end
        local first, _, firstRoute = plan(LazyProf, "cheapest", case.from, case.to, known(), prices, nil, inventory, breakdown)
        local held, where = afterShopping(LazyProf, first, inventory, breakdown, prices)
        local _, _, secondRoute = plan(LazyProf, "cheapest", case.from, case.to, known(), prices, nil, held, where,
            nil, nil, LazyProf.Pathfinder:RouteRanges(first))
        local previous = candidate(secondRoute, "previous")
        T.check(case.name .. ": the plan that was shopped for is a candidate", previous ~= nil)
        T.eq(case.name .. ": holding its list, it needs nothing bought", previous and previous.spend, 0)
        T.check(case.name .. ": what is kept after shopping costs no more than it",
            candidate(secondRoute, secondRoute.kept).net <= (previous and previous.net or -math.huge))
        kept[#kept + 1] = string.format("%s (after shopping for the %s route): kept %s", case.name, firstRoute.kept, secondRoute.kept)

        LazyProf.db.profile.strategy = "cheapest"
        local steps, meta = run(LazyProf, "cheapest", case.from, case.to, fresh(), {}, prices)
        local f = assert(io.open("scripts/snapshots/" .. case.name .. "_cheapest.txt", "r"))
        local snapshot = f:read("*a")
        f:close()
        T.check(case.name .. ": no sale values, no stock: the snapshot's route",
            harness.formatSteps(steps, meta) == snapshot)
        local _, _, route = plan(LazyProf, "cheapest", case.from, case.to, fresh(), prices, nil, {}, {})
        local market, search = candidate(route, "market"), candidate(route, "search")
        T.eq(case.name .. ": net of the market and the searched route",
            string.format("%.0f %.0f", market.net, search.net), case.market .. " " .. case.search)
        T.eq(case.name .. ": the cheaper one is kept, a tie keeps the market route", route.kept,
            case.search < case.market and "search" or "market")
    end
    for _, line in ipairs(kept) do print("INFO: " .. line) end
end)

T.finish()
