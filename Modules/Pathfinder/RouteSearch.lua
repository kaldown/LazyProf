-- Modules/Pathfinder/RouteSearch.lua
-- Which recipe to craft at which skill point so that the whole way from the
-- start to the target costs least. The simulation loop (StrategyCore) takes
-- what is cheapest at the skill it has reached; the search sees that a recipe
-- learned for a fee pays off over the points still ahead, and may change the
-- recipe at every point. Its answer is a list of skill ranges the loop can
-- follow (ctx.replay).
--
--   RouteSearch.Ranges(args, stock) -> ranges, cost
--     args    { strategy, startSkill, targetSkill (whole skills), recipes, prices,
--             madePrices, oldPrices, racialBonus, pins, sale = { rank },
--             allowGreen }, as Pathfinder:PlanRoutes has them; allowGreen
--             nil: by the setting. Only the marks the strategy's
--             GetCandidates puts on the recipes change.
--     stock   { [itemId] = count } to count as owned, or nil
--     ranges  { { from, to, recipeId }, ... }: whole skills, in order,
--             neighbours of one recipe joined. Skills no recipe covers are in
--             no range. nil when there is no range at all, or the strategy
--             has no GetCandidates
--     cost    copper by the rule below, below zero when the crafts leave more
--
-- The rule. Least cost of standing at a skill with a recipe in hand:
--   cost(s + 1, r) = crafts(s, r) x net(r) - leaves(r)
--                    + min(cost(s, r), least cost(s, any recipe) + fee(r))
--   crafts   1 / skill-up chance at that point
--   net      reagents to buy for one craft less what it sells for (sale.rank),
--            not under zero
--   leaves   what ONE craft leaves above zero, once a point: of two recipes that
--            pay for themselves the better one wins, but crafting more than
--            the skill needs is never worth anything
--   fee      what learning the recipe costs, paid when changing to it. A route
--            that comes back to a recipe pays again here, which the player
--            does not: too dear, never too cheap
-- Equal costs: the recipe in hand stays (of two ways the one with fewer
-- changes), else the lower recipe id.
-- Owned stock: all of a reagent goes to the recipe looked at, over all the
-- points it could be crafted for, so the ranges of two recipes that share a
-- reagent can count it twice.
--
-- What may be crafted at a point follows the loop: obtainable, every reagent to
-- buy priced, not on a long cooldown (LazyProf.Cooldowns); one that buys at an
-- old price only where no other covers the point; a green one when allowed,
-- else only where nothing else covers the point, from
-- Constants.BRIDGE_MIN_CHANCE up and not where the loop would hold the bridge
-- back for a recipe on a cooldown. A pinned recipe is the only one over its
-- range, wherever it can give a point there.
local ADDON_NAME, LazyProf = ...
local Utils = LazyProf.Utils

local RouteSearch = {}
LazyProf.RouteSearch = RouteSearch

local huge, max, min = math.huge, math.max, math.min

-- What learning the recipe costs (as Cheapest:ScoreRecipe reads it).
local function Fee(recipe)
    local source = not recipe.learned and recipe._sourceInfo
    if not source then return 0 end
    if source.type == "trainer" or source.type == "vendor" then return source.cost or 0 end
    if source.type == "ah" then return source.price or 0 end
    return 0
end

-- Crafts from skill `from` to `to`, at least 1.
local function CraftsOver(recipe, from, to, racialBonus)
    local crafts = 0
    for skill = from, to - 1 do
        local chance = Utils.GetSkillUpChance(skill - racialBonus, recipe.skillRange)
        if chance <= 0 then break end
        crafts = crafts + 1 / chance
    end
    return max(1, crafts)
end

-- Would the loop keep green recipes from bridging a point because of this
-- recipe, left out for a long cooldown? As BridgeHeld in StrategyCore.lua:
-- when it lacks nothing else but the price of a cooldown's material.
local function HoldsBridge(recipe, args, stock)
    if recipe._isUnavailable then return false end
    for _, item in ipairs(LazyProf.StrategyCore.UnpricedReagents(recipe, stock, args.prices, args.madePrices)) do
        if not LazyProf.Cooldowns:Direct(item.itemId) then return false end
    end
    return true
end

-- All the search asks about a recipe that can be crafted over the skills
-- [first, last): it does not change from point to point.
local function Know(recipe, first, last, args, stock, racialBonus)
    local cost, priced, old, crafts = 0, true, false, nil
    for _, reagent in ipairs(recipe.reagents) do
        local itemId = reagent.itemId
        local price = args.prices[itemId]
        if not (price and price > 0) then price = args.madePrices and args.madePrices[itemId] end
        if not (price and price > 0) then price = nil end
        local owned = stock and stock[itemId] or 0
        local toBuy = reagent.count   -- a craft
        if owned > 0 then
            crafts = crafts or CraftsOver(recipe, first, last, racialBonus)
            toBuy = max(0, reagent.count * crafts - owned) / crafts
        end
        if toBuy > 0 then
            priced = priced and price ~= nil
            old = old or (args.oldPrices ~= nil and args.oldPrices[itemId] ~= nil)
            cost = cost + toBuy * (price or 0)
        end
    end
    local sells = args.sale and args.sale.rank and args.sale.rank[recipe.id] or 0
    local cooldown = LazyProf.Cooldowns:Of(recipe) ~= nil
    return {
        recipe = recipe, id = recipe.id, first = first, last = last,
        usable = priced and not cooldown and not recipe._isUnavailable,
        holds = cooldown and HoldsBridge(recipe, args, stock),
        old = old,
        net = max(0, cost - sells), leaves = max(0, sells - cost), fee = Fee(recipe),
    }
end

-- The recipes that give a skill point somewhere on the way. The strategy is
-- asked once a recipe, at the first skill it can be crafted at; from there to
-- its grey point only its colour and its chance change.
local function Entries(args, stock, racialBonus)
    local entries = {}
    for _, recipe in ipairs(args.recipes) do
        local first = max(args.startSkill, recipe.skillRequired)
        local last = min(args.targetSkill, recipe.skillRange.gray + racialBonus)
        if first < last and args.strategy:GetCandidates({ recipe }, first, racialBonus, true)[1] then
            entries[#entries + 1] = Know(recipe, first, last, args, stock, racialBonus)
        end
    end
    return entries
end

-- What may be crafted at `skill`: a list of entries, and the chance of each by
-- entry.
local function Choices(entries, skill, racialBonus, pinnedId, allowGreen)
    local effectiveSkill = skill - racialBonus
    local minChance = LazyProf.Constants.BRIDGE_MIN_CHANCE
    local chances, usable, greens, held = {}, {}, {}, false
    for _, entry in ipairs(entries) do
        if skill >= entry.first and skill < entry.last then
            local range = entry.recipe.skillRange
            local chance = Utils.GetSkillUpChance(effectiveSkill, range)
            if chance > 0 then
                chances[entry] = chance
                if entry.id == pinnedId then return { entry }, chances end
                if allowGreen or Utils.GetSkillColor(effectiveSkill, range) ~= "green" then
                    held = held or entry.holds
                    if entry.usable then usable[#usable + 1] = entry end
                elseif entry.usable and chance >= minChance then
                    greens[#greens + 1] = entry
                end
            end
        end
    end
    if #usable == 0 and not held then usable = greens end

    local current = {}
    for _, entry in ipairs(usable) do
        if not entry.old then current[#current + 1] = entry end
    end
    return #current > 0 and current or usable, chances
end

function RouteSearch.Ranges(args, stock)
    if not (args.strategy and args.strategy.GetCandidates) then return nil end
    local racialBonus = args.racialBonus or 0
    local allowGreen = args.allowGreen
    if allowGreen == nil then allowGreen = LazyProf.StrategyCore.GreenSetting() end
    local entries = Entries(args, stock, racialBonus)

    -- cost[entry]: the least the way so far costs with this recipe in hand;
    -- changes[entry]: how often that way changes the recipe; least, leastEntry:
    -- the lowest cost of them. before[skill][entry]: the recipe
    -- in hand before that point was made with `entry` (false: none yet).
    local cost, changes, least, leastEntry = {}, {}, 0, false
    local before = {}
    for skill = args.startSkill, args.targetSkill - 1 do
        local pinnedId = args.pins and LazyProf.Pins.Find(args.pins, skill) or nil
        local choices, chances = Choices(entries, skill, racialBonus, pinnedId, allowGreen)
        if #choices > 0 then
            local newCost, newChanges, from, newLeast, newEntry = {}, {}, {}, huge, nil
            for _, entry in ipairs(choices) do
                local stay, change = cost[entry] or huge, least + entry.fee
                local total = min(stay, change) + entry.net / chances[entry] - entry.leaves
                newCost[entry] = total
                if stay <= change then
                    from[entry], newChanges[entry] = entry, changes[entry]
                else
                    from[entry], newChanges[entry] = leastEntry, (changes[leastEntry] or 0) + 1
                end
                local more = newEntry and newChanges[entry] - newChanges[newEntry] or 0
                if total < newLeast or (total == newLeast
                        and (more < 0 or (more == 0 and entry.id < newEntry.id))) then
                    newLeast, newEntry = total, entry
                end
            end
            cost, changes, least, leastEntry = newCost, newChanges, newLeast, newEntry
            before[skill] = from
        end
    end
    if not leastEntry then return nil end

    -- Back from the target, then turned around.
    local backwards, entry = {}, leastEntry
    for skill = args.targetSkill - 1, args.startSkill, -1 do
        if before[skill] then
            local range = backwards[#backwards]
            if range and range.recipeId == entry.id and range.from == skill + 1 then
                range.from = skill
            else
                backwards[#backwards + 1] = { from = skill, to = skill + 1, recipeId = entry.id }
            end
            entry = before[skill][entry]
        end
    end
    local ranges = {}
    for i = #backwards, 1, -1 do ranges[#ranges + 1] = backwards[i] end
    return ranges, least
end
