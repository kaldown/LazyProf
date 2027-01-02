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

-- Utils works the chance out in its loops instead of asking GetSkillUpChance for
-- every point, for speed: it must say the same to the last bit, or plans move.
T.section("the quick loops say what the plain ones say", function()
    local Utils = LazyProf.Utils
    local ROUNDING = 1e-6
    local function After(skill, range, bonus)
        local craft = 1
        while craft > ROUNDING do
            local chance = Utils.GetSkillUpChance(skill - bonus, range)
            if chance <= 0 then break end
            local pointEnd = math.floor(skill + ROUNDING) + 1
            local toFill = (pointEnd - skill) / chance
            if toFill > craft then
                skill = skill + craft * chance
                break
            end
            skill, craft = pointEnd, craft - toFill
        end
        return Utils.SnapSkill(skill)
    end
    local function Until(skill, stopAt, range, bonus)
        local crafts = 0
        while skill < stopAt do
            local chance = Utils.GetSkillUpChance(skill - bonus, range)
            if chance <= 0 then break end
            crafts, skill = crafts + 1 / chance, skill + 1
        end
        return crafts
    end
    math.randomseed(20270102)
    local cases, offAfter, offUntil, moved, some = 20000, 0, 0, 0, 0
    for i = 1, cases do
        local orange = math.random(1, 280)
        -- (every tenth one without a skill-up range, as broken data has it)
        local yellow = orange + math.random(0, 30)
        local gray = i % 10 == 0 and yellow - math.random(0, 3) or yellow + math.random(1, 60)
        local range = { orange = orange, yellow = yellow, green = math.floor((yellow + gray) / 2), gray = gray }
        local bonus = ({ 0, 0, 5, 15 })[math.random(4)]
        local skill = math.random(orange, math.max(orange, gray + 2)) + bonus
        if i % 3 ~= 0 then skill = skill + math.random() end
        if i % 7 == 0 then skill = math.floor(skill) + ROUNDING * (math.random() * 4 - 2) end
        local stopAt = skill + math.random(0, 80)
        local after, crafts = After(skill, range, bonus), Until(skill, stopAt, range, bonus)
        if Utils.SkillAfterCraft(skill, range, bonus) ~= after then offAfter = offAfter + 1 end
        if Utils.CraftsUntil(skill, stopAt, range, bonus) ~= crafts then offUntil = offUntil + 1 end
        if after > skill then moved = moved + 1 end
        if crafts > 0 then some = some + 1 end
    end
    T.check("the skill after a craft", offAfter == 0, offAfter .. " of " .. cases .. " differ")
    T.check("the crafts up to a skill", offUntil == 0, offUntil .. " of " .. cases .. " differ")
    T.check("most cases give a point", moved > cases / 2 and some > cases / 2, moved .. ", " .. some)
    T.check("no bonus is a bonus of 0", Utils.SkillAfterCraft(100, { orange = 90, yellow = 95, green = 105, gray = 115 })
        == Utils.SkillAfterCraft(100, { orange = 90, yellow = 95, green = 105, gray = 115 }, 0))
end)

T.finish()
