-- scripts/test_paths.lua
--
-- Characterization snapshots: pins the paths the Cheapest and Fastest
-- strategies compute from bundled CraftLib data, so later refactors can prove
-- they changed nothing.
--
-- Run from the addon root:  lua5.1 scripts/test_paths.lua
-- Rewrite snapshots:        UPDATE_SNAPSHOTS=1 lua5.1 scripts/test_paths.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")

local UPDATE = os.getenv("UPDATE_SNAPSHOTS") == "1"

local LAZYPROF_FILES = {
    "Core/Constants.lua",
    "Core/Utils.lua",
    "Core/Client/Family.lua",
    "Core/Client/Classic.lua",
    "Core/Config.lua",
    "Modules/Recipes/Availability.lua",
    "Modules/Recipes/Cooldowns.lua",
    "Modules/Pathfinder/Pins.lua",
    "Modules/Pathfinder/StrategyCore.lua",
    "Modules/Pathfinder/Strategies/Cheapest.lua",
    "Modules/Pathfinder/Strategies/Fastest.lua",
}

local CASES = {
    { name = "tbc_leatherworking_300_375", interface = 20505, prof = "leatherworking", from = 300, to = 375 },
    { name = "vanilla_enchanting_1_300", interface = 11508, prof = "enchanting", from = 1, to = 300 },
    { name = "tbc_engineering_1_375", interface = 20505, prof = "engineering", from = 1, to = 375 },
    { name = "wotlk_alchemy_1_450", interface = 30403, prof = "alchemy", from = 1, to = 450 },
    { name = "sod_tailoring_1_300", interface = 11508, sod = true, prof = "tailoring", from = 1, to = 300 },
    { name = "forever_tailoring_1_300", interface = 16001, camelot = true, forever = true, prof = "tailoring", from = 1, to = 300 },
    { name = "forever_alchemy_1_300", interface = 16001, camelot = true, forever = true, prof = "alchemy", from = 1, to = 300 },
    -- A target below the cap (the player's own target skill): the path ends there.
    { name = "forever_tailoring_1_225", interface = 16001, camelot = true, forever = true, prof = "tailoring", from = 1, to = 225 },
}
local STRATEGIES = { "cheapest", "fastest" }

local failures, total = 0, 0
local function check(name, cond, detail)
    total = total + 1
    if cond then
        print("PASS: " .. name)
    else
        failures = failures + 1
        print("FAIL: " .. name .. (detail and ("\n" .. detail) or ""))
    end
end

local function readFile(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

local function lastSkill(steps)
    local last = steps[#steps]
    return last and last.skillEnd or 0
end

local summary = {}

for _, case in ipairs(CASES) do
    local CraftLib = harness.loadCraftLib(case.interface, { sod = case.sod, camelot = case.camelot })
    local LazyProf = harness.loadLazyProf(LAZYPROF_FILES)
    if case.forever then
        check(case.name .. " active profile is FOREVER", CraftLib:GetActiveProfile() == "FOREVER")
    end
    local prof = CraftLib:GetProfession(case.prof)
    assert(prof, case.name .. ": CraftLib has no profession " .. case.prof)

    local recipes = LazyProf.Utils.DeepCopy(prof.recipes)
    for _, r in ipairs(recipes) do r.learned = false end
    local prices = harness.priceTable(recipes)

    for _, strategyName in ipairs(STRATEGIES) do
        local label = case.name .. "_" .. strategyName
        LazyProf.db.profile.strategy = strategyName
        local strategy = LazyProf.PathfinderStrategies[strategyName]
        assert(strategy, "missing strategy " .. strategyName)

        LazyProf.RecipeAvailability:BeginRecalc()
        local steps, meta = strategy:Calculate(case.from, case.to, LazyProf.Utils.DeepCopy(recipes), {}, prices, 0, {})
        LazyProf.RecipeAvailability:EndRecalc()

        if case.forever then
            check(label .. " path non-empty", #steps > 0)
            check(label .. " starts at 1", steps[1] ~= nil and steps[1].skillStart == case.from)
            check(label .. " never passes its target", lastSkill(steps) <= case.to, lastSkill(steps))
        end

        local text = harness.formatSteps(steps, meta)
        local path = "scripts/snapshots/" .. label .. ".txt"
        local bridges = 0
        for _, s in ipairs(steps) do if s.bridge then bridges = bridges + 1 end end
        summary[#summary + 1] = string.format("%s: %d steps, final skill %.2f, %d bridge steps, %d gaps",
            label, #steps, lastSkill(steps), bridges, #meta.gaps)

        if UPDATE then
            local f = assert(io.open(path, "w"))
            f:write(text)
            f:close()
            check(label .. " (snapshot written)", #steps > 0)
        else
            local expected = readFile(path)
            check(label, expected == text,
                expected and ("expected:\n" .. expected .. "got:\n" .. text) or ("missing snapshot " .. path))
        end
    end
end

-- Forever Tailoring with its own made reagents (bolts, mooncloth) not on the
-- auction house: without made prices most of the range is "no price" gaps;
-- with them (what the reagents cost to make from priced cloth, as the
-- planner's made prices give) the range is covered up to about 280, where only
-- Mooncloth recipes are left.
do
    local CraftLib = harness.loadCraftLib(16001, { camelot = true })
    local LazyProf = harness.loadLazyProf(LAZYPROF_FILES)
    local recipes = LazyProf.Utils.DeepCopy(CraftLib:GetProfession("tailoring").recipes)
    for _, r in ipairs(recipes) do r.learned = false end
    local prices = harness.priceTable(recipes)
    local makes = {}
    for _, r in ipairs(recipes) do
        if r.itemId then makes[r.itemId] = makes[r.itemId] or r end
    end
    local madePrices, removed = {}, 0
    for _, r in ipairs(recipes) do
        for _, reagent in ipairs(r.reagents) do
            local maker = makes[reagent.itemId]
            if maker and prices[reagent.itemId] and not madePrices[reagent.itemId] then
                local cost, priced = 0, true
                for _, source in ipairs(maker.reagents) do
                    if makes[source.itemId] or not prices[source.itemId] then priced = false end
                    cost = cost + (prices[source.itemId] or 0) * source.count
                end
                if priced then
                    madePrices[reagent.itemId] = cost
                    removed = removed + 1
                end
            end
        end
    end
    for itemId in pairs(madePrices) do prices[itemId] = nil end
    local function uncovered(ctx)
        LazyProf.db.profile.strategy = "cheapest"
        LazyProf.RecipeAvailability:BeginRecalc()
        local steps, meta = LazyProf.PathfinderStrategies.cheapest:Calculate(1, 300, LazyProf.Utils.DeepCopy(recipes),
            {}, prices, 0, {}, ctx)
        LazyProf.RecipeAvailability:EndRecalc()
        local length = 0
        for _, gap in ipairs(meta.gaps) do length = length + (gap.to - gap.from) end
        return length, steps, meta.gaps
    end
    check("forever tailoring made reagents: fixture removes their prices", removed >= 4, removed)
    local without = uncovered(nil)
    check("forever tailoring made reagents: without made prices, gaps", without > 50, without)
    local with, steps, gaps = uncovered({ madePrices = madePrices })
    check("forever tailoring made reagents: with made prices, one cooldown gap from about 280",
        #gaps == 1 and gaps[1].reason == "cooldown" and math.abs(gaps[1].from - 280) < 1 and gaps[1].to == 300, with)
    check("forever tailoring made reagents: planned up to it", lastSkill(steps) >= 279, lastSkill(steps))
    summary[#summary + 1] = string.format("forever tailoring, %d made reagents unpriced: %.1f points uncovered without made prices, %.1f with",
        removed, without, with)
end

-- Followed to its grey point, a green recipe needs about 1 / chance crafts for
-- each whole point, the last one included: Runecloth Cuffs (grey at 295) alone
-- from 280 take 100 crafts by that sum, and the plan stays near it.
do
    local CraftLib = harness.loadCraftLib(16001, { camelot = true })
    local LazyProf = harness.loadLazyProf(LAZYPROF_FILES)
    local CUFFS = 1257487
    local cuffs
    for _, r in ipairs(CraftLib:GetProfession("tailoring").recipes) do
        if r.id == CUFFS then cuffs = LazyProf.Utils.DeepCopy(r) end
    end
    assert(cuffs, "Runecloth Cuffs are not in the Forever data")
    cuffs.learned = true
    LazyProf.db.profile.includeGreenRecipes = true
    for _, strategyName in ipairs(STRATEGIES) do
        LazyProf.RecipeAvailability:BeginRecalc()
        local steps, meta = LazyProf.PathfinderStrategies[strategyName]:Calculate(280, 300, { cuffs }, {},
            harness.priceTable({ cuffs }), 0, {})
        LazyProf.RecipeAvailability:EndRecalc()
        local crafts = 0
        for _, s in ipairs(steps) do crafts = crafts + s.quantity end
        local label = "forever tailoring, Runecloth Cuffs to their grey point (" .. strategyName .. ")"
        check(label .. ": under 130 crafts", crafts > 90 and crafts < 130, crafts)
        check(label .. ": gets to 295", lastSkill(steps) >= 295 and lastSkill(steps) < 295.1, lastSkill(steps))
        check(label .. ": nothing after it", #meta.gaps == 1 and meta.gaps[1].to == 300)
        summary[#summary + 1] = string.format("%s: %d crafts, %.2f", label, crafts, lastSkill(steps))
    end
end

for _, line in ipairs(summary) do print("INFO: " .. line) end
print(string.format("\n%d/%d checks passed", total - failures, total))
os.exit(failures == 0 and 0 or 1)
