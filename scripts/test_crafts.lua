-- scripts/test_crafts.lua
-- How many crafts a plan asks for, against what they take on average: a point
-- of a real (whole) skill needs 1 / chance crafts, the chance read at that
-- skill. All nine WoW Forever professions, green recipes left out and allowed.
-- Run from the addon root:  lua5.1 scripts/test_crafts.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")
local T = require("scripts.lib.check").new()

local CraftLib = harness.loadCraftLib(16001, { camelot = true })
local LazyProf = harness.loadLazyProf({
    "Core/Constants.lua", "Core/Utils.lua", "Core/Client/Family.lua", "Core/Client/Classic.lua", "Core/Config.lua",
    "Modules/Recipes/Availability.lua", "Modules/Recipes/Cooldowns.lua", "Modules/Pathfinder/Pins.lua",
    "Modules/Pathfinder/StrategyCore.lua", "Modules/Pathfinder/Strategies/Cheapest.lua",
    "Modules/Pathfinder/Strategies/Fastest.lua",
})

-- The crafts from skill `from` to `to`, worked out on its own.
local function Expected(range, from, to)
    local crafts = 0
    for point = math.floor(from), math.ceil(to) - 1 do
        local part = math.min(to, point + 1) - math.max(from, point)
        local chance = point < range.yellow and 1 or (range.gray - point) / (range.gray - range.yellow)
        crafts = crafts + part / chance
    end
    return crafts
end

local PROFESSIONS = { "alchemy", "blacksmithing", "cooking", "enchanting", "engineering", "firstAid", "leatherworking",
    "mining", "tailoring" }

for _, key in ipairs(PROFESSIONS) do
    T.section(key, function()
        local prof = CraftLib:GetProfession(key)
        for _, strategyName in ipairs({ "cheapest", "fastest" }) do
            for _, green in ipairs({ false, true }) do
                LazyProf.db.profile.includeGreenRecipes = green
                local recipes = LazyProf.Utils.DeepCopy(prof.recipes)
                for _, r in ipairs(recipes) do r.learned = false end
                LazyProf.RecipeAvailability:BeginRecalc()
                local steps, meta = LazyProf.PathfinderStrategies[strategyName]:Calculate(1, 300, recipes, {},
                    harness.priceTable(recipes), 0, {})
                LazyProf.RecipeAvailability:EndRecalc()
                local label = string.format("%s, %s, green %s", key, strategyName, tostring(green))
                local worst, where, planned, expected = 0, "", 0, 0
                for _, s in ipairs(steps) do
                    local e = Expected(s.recipe.skillRange, s.skillStart, s.skillEnd)
                    planned, expected = planned + s.quantity, expected + e
                    -- The last craft of a step can end past the target or gray: under one craft.
                    local off = math.abs(s.quantity - e)
                    if off > worst then
                        worst, where = off, string.format("%s %.3f-%.3f: %d crafts, %.2f expected", s.recipe.name,
                            s.skillStart, s.skillEnd, s.quantity, e)
                    end
                end
                T.check(label .. ": a plan", #steps > 0)
                T.check(label .. ": every step has the crafts it takes", worst < 1, where)
                T.check(label .. ": and the whole plan", planned <= expected * 1.02 + 1,
                    string.format("%d planned, %.1f expected", planned, expected))
                for _, gap in ipairs(meta.gaps) do
                    T.check(label .. ": no empty gap", gap.to - gap.from > 1e-6, gap.from)
                end
            end
        end
    end)
end

T.finish()
