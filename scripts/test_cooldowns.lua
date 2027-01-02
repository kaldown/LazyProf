-- scripts/test_cooldowns.lua
--
-- The planner never chooses by itself a recipe on a long cooldown, nor one
-- that takes a material only such a cooldown makes, and never makes such a
-- material by itself, nor anything from one. The player's own choice (a pin, "I craft it") holds.
-- On the bundled WoW Forever data (scripts/lib/cooldownworld.lua).
--
-- Run from the addon root:  lua5.1 scripts/test_cooldowns.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")
local World = require("scripts.lib.cooldownworld")
local T = require("scripts.lib.check").new()

local FELCLOTH, MOONCLOTH, SALT = World.FELCLOTH, World.MOONCLOTH, World.SALT
local MOON_RECIPE = World.MOONCLOTH_RECIPE
local ROBE, CUFFS, BELT = 22902, 1257487, 24902   -- Mooncloth Robe, Runecloth Cuffs, Runed Stygian Belt
local RUNECLOTH_BOLT, HIDE, ARCANITE, OIL, RUGGED_LEATHER = 14048, 15407, 12360, 13423, 8170
local CONVERTER = 16006   -- Delicate Arcanite Converter: an Arcanite Bar and a silk
local BRACERS, MODULATOR = 19048, 19819   -- Heavy Scorpid Bracers, Voice Amplification Modulator

-- Tailoring to 300: Felcloth 47s, Mooncloth 21g, Mooncloth known, no pattern
-- at the auction house. `false` for a price: none.
local function tailoring(o)
    o.prof, o.to = "tailoring", 300
    o.learned = o.learned or "moon"
    if o.felcloth == nil then o.felcloth = 4700 end
    if o.mooncloth == nil then o.mooncloth = 210000 end
    o.felcloth, o.mooncloth = o.felcloth or nil, o.mooncloth or nil
    return World.run(o)
end

-- o.also: { [itemId] = copper }, prices besides the evening's; false: none.
local function leatherworking(o)
    o.prof, o.to, o.prices = "leatherworking", 300, {}
    for itemId, price in pairs(World.LEATHERWORKING_PRICES) do o.prices[itemId] = price end
    for itemId, price in pairs(o.also or {}) do o.prices[itemId] = price or nil end
    return World.run(o)
end

local function cooldownStep(path)
    for _, step in ipairs(path.steps) do
        if step.recipe.id == MOON_RECIPE then return step.recipe.name .. " at " .. step.skillStart end
        for _, reagent in ipairs(step.recipe.reagents) do
            if reagent.itemId == MOONCLOTH then return step.recipe.name .. " at " .. step.skillStart end
        end
    end
    return nil
end
local function gapText(path)
    local parts = {}
    for _, gap in ipairs(path.gaps) do
        parts[#parts + 1] = string.format("%.0f-%.0f %s", gap.from, gap.to, gap.reason)
    end
    return table.concat(parts, "; ")
end
local function planText(path) return harness.formatSteps(path.steps, path) end
local function routeOf(LazyProf, profKey) return LazyProf.CharStore:Profession(profKey).route or {} end
local function has(list, field, value)
    for _, entry in ipairs(list) do
        if entry[field] == value then return entry end
    end
    return nil
end
local function reagentRow(path, LazyProf, itemId)
    local missing = LazyProf.Pathfinder:CalculateMissingMaterials(path.steps, path.inventory, path.sourceBreakdown, path.prices)
    return has(missing.rows, "itemId", itemId)
end

T.section("which recipes are left out", function()
    local _, LazyProf = tailoring({ from = 280 })
    local Cooldowns = LazyProf.Cooldowns
    local function reagent(itemId, name) return { itemId = itemId, name = name, count = 1 } end
    local own = Cooldowns:Of({ id = MOON_RECIPE, name = "Mooncloth", reagents = { reagent(ARCANITE, "Arcanite Bar") } })
    T.check("its own cooldown comes first, under the recipe's name",
        own and own.seconds == 342000 and own.itemId == nil and own.name == "Mooncloth")
    local takes = Cooldowns:Of({ id = 1, name = "Both", reagents = { reagent(1, "Thread"), reagent(ARCANITE, "Arcanite Bar"),
        reagent(MOONCLOTH, "Mooncloth"), reagent(HIDE, "Cured Rugged Hide") } })
    T.check("else the material with the longest one",
        takes and takes.seconds == 342000 and takes.itemId == MOONCLOTH and takes.name == "Mooncloth")
    T.check("an ordinary recipe is not", Cooldowns:Of({ id = 2, name = "Plain", reagents = { reagent(1, "Thread") } }) == nil)
    T.check("the answer is kept", Cooldowns:Of({ id = 1, reagents = {} }) == takes)
    T.check("Direct: the salt, not the hide made from it, not a thread",
        Cooldowns:Direct(SALT) and not Cooldowns:Direct(HIDE) and not Cooldowns:Direct(1))
    _G.CraftLib.GetActiveProfile = function() return "WOTLK" end
    T.check("another client: asked again", Cooldowns:Of({ id = 1, reagents = {} }) == nil)
end)

T.section("tailoring 230-300", function()
    for _, strategy in ipairs({ "cheapest", "fastest" }) do
        for _, resolution in ipairs({ "cost", "craft", "none" }) do
            local path, LazyProf = tailoring({ from = 230, profile = { strategy = strategy, materialResolution = resolution } })
            local p = "tailoring 230-300, " .. strategy .. ", " .. resolution .. ": "
            T.check(p .. "no step is Mooncloth or takes it", cooldownStep(path) == nil, cooldownStep(path))
            T.eq(p .. "planned up to 280, then one gap", gapText(path), "280-300 cooldown")
            T.check(p .. "none on the shopping list", reagentRow(path, LazyProf, MOONCLOTH) == nil)
        end
    end
    local path = tailoring({ from = 230, profile = { includeGreenRecipes = true } })
    T.check("greens allowed: no Mooncloth either", cooldownStep(path) == nil, cooldownStep(path))
    T.eq("greens allowed: they go to 295", gapText(path), "295-300 cooldown")
    path = tailoring({ from = 230, patterns = 50000 })
    T.check("patterns listed: no Mooncloth, no gap", cooldownStep(path) == nil and #path.gaps == 0, gapText(path))
end)

T.section("tailoring 280-300: only Mooncloth recipes are left", function()
    for _, case in ipairs({
        { "all priced", {} },
        { "Mooncloth unpriced", { mooncloth = false } },
        { "Mooncloth unpriced and unknown", { mooncloth = false, learned = "trainer" } },
        { "Felcloth unpriced", { felcloth = false } },
        { "both unpriced", { mooncloth = false, felcloth = false } },
        { "both unpriced, unknown", { mooncloth = false, felcloth = false, learned = "trainer" } },
        { "fastest", { profile = { strategy = "fastest" } } },
    }) do
        case[2].from = 280
        local path, LazyProf = tailoring(case[2])
        T.eq(case[1] .. ": one gap 280 to 300, no green slipped in", gapText(path) .. " / " .. #path.steps, "280-300 cooldown / 0")
        local stages = LazyProf.Stages.Build(path, { prices = path.prices })
        T.check(case[1] .. ": its stage and text are there", stages[1].kind == "gap" and stages[1].reason == "cooldown"
            and #stages[1].alternatives > 0 and LazyProf.GuideText.GapText(stages[1]):find("280-300", 1, true) ~= nil)
    end
end)

T.section("owned stock changes nothing", function()
    local function same(name, plain, owning)
        T.eq(name, planText(owning) .. owning.route.kept, planText(plain) .. plain.route.kept)
    end
    same("40 Mooncloth, 230-300", (tailoring({ from = 230 })), (tailoring({ from = 230, own = { [MOONCLOTH] = 40 } })))
    same("40 Mooncloth, 280-300", (tailoring({ from = 280 })), (tailoring({ from = 280, own = { [MOONCLOTH] = 40 } })))
    for _, from in ipairs({ 225, 250, 285 }) do
        same("11 Refined Deeprock Salt, leatherworking " .. from, (leatherworking({ from = from, learned = "all" })),
            (leatherworking({ from = from, learned = "all", own = { [SALT] = 11 } })))
    end
end)

-- The bridge is held only for a recipe that lacks nothing but its cooldown.
T.section("a green bridge without such a recipe works as before", function()
    local path = leatherworking({ from = 260, learned = "trainer" })
    T.check("leatherworking 260-270 is bridged", path.steps[1].skillStart == 260 and #path.gaps == 0, gapText(path))
    local bridges, waits = 0, false
    for _, step in ipairs(path.steps) do
        if step.bridge then
            bridges = bridges + 1
            for _, alt in ipairs(step.alternatives) do
                waits = waits or (alt.leftOut and not alt.recipe._isUnavailable) or false
            end
        end
    end
    T.check("by green recipes", bridges > 0, bridges)
    T.check("though recipes that take the unpriced hide stand there", waits)
    -- With a price for everything else those recipes take, only the hide is
    -- missing. It is made from the salt, so it has no price by itself, and
    -- the bridge stays.
    for _, resolution in ipairs({ "cost", "craft" }) do
        local oil = leatherworking({ from = 260, learned = "trainer", also = { [OIL] = 3000 },
            profile = { materialResolution = resolution } })
        T.check("Stonescale Oil priced, " .. resolution .. ": the hide has no made price", oil.madePrices[HIDE] == nil,
            oil.madePrices[HIDE])
        T.eq("Stonescale Oil priced, " .. resolution .. ": the steps stay", planText(oil), planText(path))
    end
end)

T.section("leatherworking at real prices: today's recipes", function()
    -- The recipes of the runs as planned before cooldown recipes were left out;
    -- the first is the searched route, which saves changing to 19048 and back.
    for _, case in ipairs({
        { 225, "trainer", nil, "10548 10558 19049 1254974", 1999002 },
        { 250, "trainer", nil, "19049 1254974" },
        { 285, "trainer", nil, "1254974" },
        { 225, "all", nil, "10548 10558 19051 19075 1255019" },
        { 250, "all", nil, "19051 19075 1255019" },
        { 285, "all", nil, "19075 1255019" },
        { 225, "trainer", 50000, "10548 10558 19051 19075 1255019" },
        { 250, "trainer", 50000, "19051 19075 1255019" },
        { 285, "trainer", 50000, "1255019" },
    }) do
        local path = leatherworking({ from = case[1], learned = case[2], patterns = case[3] })
        local p = string.format("leatherworking %d, %s known, patterns %s", case[1], case[2], tostring(case[3]))
        T.eq(p, table.concat(World.recipes(path), " "), case[4])
        T.eq(p .. ": no gap", #path.gaps, 0)
        if case[5] then
            T.eq(p .. ": the searched route is kept", path.route.kept, "search")
            T.eq(p .. ": its net", math.floor(has(path.route.candidates, "key", "search").net + 0.5), case[5])
        end
    end
end)

T.section("craft or buy: a reagent is not made on a cooldown", function()
    local _, LazyProf = tailoring({ from = 280 })
    local Resolver, prices = LazyProf.MaterialResolver, { [FELCLOTH] = 4700 }
    local function resolve(mode, choice, allow, withPrices)
        return Resolver:ResolveMaterial(MOONCLOTH, 4, {}, withPrices or prices, {}, mode, choice, allow)
    end
    for _, mode in ipairs({ "cost", "craft" }) do
        local result = resolve(mode)
        T.check(mode .. ": bought", result.shouldCraft == false)
        T.check(mode .. ": still something the character can craft", result.craftable == true)
        T.check(mode .. ", dearer to buy: still bought",
            resolve(mode, nil, nil, { [FELCLOTH] = 4700, [MOONCLOTH] = 210000 }).shouldCraft == false)
    end
    local result = resolve("cost", "craft")
    T.check("the player's I craft it: made", result.shouldCraft == true and result.craftRecipe.id == MOON_RECIPE)
    T.check("allowed without the choice: made", resolve("craft", nil, true).shouldCraft == true)
    T.check("GetEffectivePrice: no price from it", Resolver:GetEffectivePrice(MOONCLOTH, {}, prices, "craft") == nil)
end)

T.section("craft or buy: nor made from a material on a cooldown", function()
    -- The hide from the salt: bought even where the salt is a bargain.
    local _, LazyProf = leatherworking({ from = 260, learned = "trainer" })
    local prices = { [8171] = 100, [SALT] = 100, [HIDE] = 90000 }
    for _, mode in ipairs({ "cost", "craft" }) do
        local result = LazyProf.MaterialResolver:ResolveMaterial(HIDE, 2, {}, prices, {}, mode)
        T.check(mode .. ": the hide is bought", result.shouldCraft == false and result.craftable == true)
        T.check(mode .. ": also with the salt owned",
            LazyProf.MaterialResolver:ResolveMaterial(HIDE, 2, { [SALT] = 9 }, prices, {}, mode).shouldCraft == false)
    end
    T.check("the hide with I craft it: made",
        LazyProf.MaterialResolver:ResolveMaterial(HIDE, 2, {}, prices, {}, "cost", "craft").shouldCraft == true)

    -- A reagent made from Arcanite Bars is a cooldown material as well: what
    -- takes it is the player's choice, and then it is bought, not made.
    local function modulators(o)
        o.prof, o.from, o.to, o.learned = "engineering", 290, 300, "all"
        o.prices = { [CONVERTER] = 300000, [ARCANITE] = 1000, [14227] = 100, [10558] = 100, [15994] = 100, [12799] = 100 }
        return World.run(o)
    end
    local pin = { { from = 290, to = 300, recipeId = MODULATOR } }
    for _, resolution in ipairs({ "cost", "craft" }) do
        local path, LP = modulators({ profile = { materialResolution = resolution } })
        local planned = false
        for _, step in ipairs(path.steps) do planned = planned or step.recipe.id == MODULATOR end
        T.check(resolution .. ": no modulator by itself", not planned)
        T.check(resolution .. ": nor a converter", reagentRow(path, LP, CONVERTER) == nil)
        path, LP = modulators({ profile = { materialResolution = resolution }, pins = pin })
        local row = reagentRow(path, LP, CONVERTER)
        T.check(resolution .. ": pinned: the modulators are planned", path.steps[1]
            and path.steps[1].recipe.id == MODULATOR)
        T.check(resolution .. ": pinned: their converters are bought", row and not row.crafted and row.toBuy == row.need)
        T.check(resolution .. ": pinned: no Arcanite Bar", reagentRow(path, LP, ARCANITE) == nil)
    end
    local path, LP = modulators({ choices = { [CONVERTER] = "craft" }, pins = pin })
    local row, bar = reagentRow(path, LP, CONVERTER), reagentRow(path, LP, ARCANITE)
    T.check("I craft it: made from bought bars", row and row.crafted and row.toBuy == 0 and bar and bar.toBuy > 0)
end)

T.section("made prices", function()
    local path = tailoring({ from = 280, mooncloth = false })
    T.check("Mooncloth has none by itself", path.madePrices[MOONCLOTH] == nil, path.madePrices[MOONCLOTH])
    path = tailoring({ from = 280, mooncloth = false, profile = { materialResolution = "craft" } })
    T.check("nor with the setting that always crafts", path.madePrices[MOONCLOTH] == nil, path.madePrices[MOONCLOTH])
    path = tailoring({ from = 280, mooncloth = false, choices = { [MOONCLOTH] = "craft" } })
    T.eq("I craft it: two Felcloth", path.madePrices[MOONCLOTH], 9400)
    T.eq("I craft it: such recipes stay left out", gapText(path), "280-300 cooldown")
    path = tailoring({ from = 280, mooncloth = false, felcloth = false, choices = { [MOONCLOTH] = "craft" } })
    T.check("I craft it, Felcloth unpriced: no made price", path.madePrices[MOONCLOTH] == nil, path.madePrices[MOONCLOTH])
end)

T.section("a pin is followed", function()
    local path = tailoring({ from = 230, pins = { { from = 230, to = 240, recipeId = MOON_RECIPE } } })
    local inside, after = true, true
    for _, step in ipairs(path.steps) do
        if step.skillStart < 239.99 then
            inside = inside and step.recipe.id == MOON_RECIPE
        else
            after = after and step.recipe.id ~= MOON_RECIPE
        end
    end
    T.check("Mooncloth over 230-240", inside and path.steps[1].skillStart == 230)
    T.check("from 240 on none", after and #path.steps > 2)

    local robePin = { { from = 280, to = 300, recipeId = ROBE } }
    local pinned, LazyProf = tailoring({ from = 280, pins = robePin })
    T.eq("Mooncloth Robe over 280-300: no gap", gapText(pinned), "")
    local row = reagentRow(pinned, LazyProf, MOONCLOTH)
    T.check("its Mooncloth is bought", row and row.toBuy > 0 and not row.crafted)
    pinned, LazyProf = tailoring({ from = 280, pins = robePin, choices = { [MOONCLOTH] = "craft" } })
    row = reagentRow(pinned, LazyProf, MOONCLOTH)
    T.check("I craft it: its Mooncloth is made", row and row.crafted and row.toBuy == 0)
    pinned, LazyProf = tailoring({ from = 280, pins = robePin, own = { [MOONCLOTH] = 40 } })
    T.check("its owned Mooncloth is planned with", has(pinned.route.candidates, "key", "stock") ~= nil)

    -- Where the bridge is held back a pinned green recipe is still the
    -- player's word, whatever its chance.
    path = tailoring({ from = 280, pins = { { from = 280, to = 300, recipeId = CUFFS } } })
    T.eq("Runecloth Cuffs (green) over 280-300: used to their grey point",
        table.concat(World.recipes(path), " ") .. " / " .. gapText(path), CUFFS .. " / 295-300 cooldown")
    path = tailoring({ from = 293, pins = { { from = 293, to = 300, recipeId = CUFFS } } })
    T.eq("and from 293, under the bridge's floor", path.steps[1] and path.steps[1].recipe.id, CUFFS)

    -- The same in an ordinary bridge stretch and in a "no price" gap: grey at
    -- 270, the bracers fall under the floor (10%) from 268 on.
    local function bracers(case)
        case.learned, case.pins = "trainer", { { from = 265, to = 270, recipeId = BRACERS } }
        local plan, low, other = leatherworking(case), false, false
        for _, step in ipairs(plan.steps) do
            if step.skillStart >= 265 and step.skillStart < 270 then
                other = other or step.recipe.id ~= BRACERS
                low = low or (step.recipe.id == BRACERS and step.skillStart > 268)
            end
        end
        return plan, low and not other
    end
    local plan, held = bracers({ from = 265 })
    T.check("a bridge stretch: the pin holds to 270, under the floor too", held and #plan.gaps == 0, planText(plan))
    plan, held = bracers({ from = 260, also = { [RUGGED_LEATHER] = false } })
    T.check("a no price gap: the pin holds to 270", held, planText(plan))
    T.eq("a no price gap: open on both sides of it", gapText(plan), "260-265 no price; 270-300 no price")
end)

T.section("a remembered route", function()
    local route = { { from = 230, to = 285, recipeId = MOON_RECIPE }, { from = 285, to = 300, recipeId = BELT }, at = 230 }
    local path, LazyProf = tailoring({ from = 230, patterns = 50000, own = { [RUNECLOTH_BOLT] = 20 }, route = route })
    T.eq("fixture: the plan in hand is kept", path.route.kept, "previous")
    T.check("no Mooncloth step", cooldownStep(path) == nil, cooldownStep(path))
    T.check("the rest of it is followed", path.steps[#path.steps].recipe.id == BELT)
    local saved = routeOf(LazyProf, "tailoring")
    T.check("the saved route names Mooncloth no more", has(saved, "recipeId", MOON_RECIPE) == nil)
    T.check("and says what replaced it", saved[1].from == 230 and saved[1].recipeId == path.steps[1].recipe.id)
    T.eq("the rest stays as it was", saved[#saved].from .. "-" .. saved[#saved].to .. " " .. saved[#saved].recipeId, "285-300 " .. BELT)
    path = tailoring({ from = 230, patterns = 50000, own = { [RUNECLOTH_BOLT] = 20 },
        route = { { from = 230, to = 300, recipeId = MOON_RECIPE }, at = 230 } })
    T.check("nothing else remembered: planned afresh",
        cooldownStep(path) == nil and has(path.route.candidates, "key", "previous") == nil)
end)

T.section("the other recipes of a run", function()
    local path, LazyProf = tailoring({ from = 270 })
    local alt
    for _, entry in ipairs(path.steps[1].alternatives) do
        if entry.recipe.id == MOON_RECIPE then alt = entry end
    end
    T.check("the planner's list has Mooncloth, marked, without a score",
        alt and alt.leftOut and alt.leftOut.seconds == 342000 and alt.score == math.huge and alt.leaves == nil)
    local stages = LazyProf.Stages.Build(path, { prices = path.prices })
    local shown, rank, ordered, marked = stages[1].alternatives, 0, true, 0
    for _, entry in ipairs(shown) do
        local r = (entry.unavailable and 2 or 0) + (entry.leftOut and 1 or 0)
        ordered = ordered and r >= rank
        rank = r
        if entry.leftOut then marked = marked + 1 end
    end
    T.check("the run's list has it after the usable ones", ordered and marked > 0, marked)
end)

T.section("a CraftLib without cooldowns", function()
    local path, LazyProf = tailoring({ from = 230, craftLib = function(CraftLib)
        CraftLib.GetRecipeCooldown, CraftLib.GetCooldownItem = nil, nil
    end })
    T.check("nothing is left out", LazyProf.Cooldowns:Of({ id = MOON_RECIPE, reagents = {} }) == nil
        and not LazyProf.Cooldowns:Direct(MOONCLOTH))
    T.eq("the old plan: Mooncloth, then the Robe", table.concat(World.recipes(path), " "), MOON_RECIPE .. " " .. ROBE)
end)

T.finish()
