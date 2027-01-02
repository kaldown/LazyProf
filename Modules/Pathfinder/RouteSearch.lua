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
-- For a player who follows a best route, the rest of it is the best rest: from
-- one skill point to the next only the skill changes, stock is used up, and the
-- recipe in hand has been learned. So a found route can be carried on as long
-- as what it was worked out from is the same and no fee it paid on the way is
-- still to be paid:
--
--   RouteSearch.Keep(memo, args, stock, ranges, key)
--     writes into memo (a table of the caller) the route, its name, and a copy
--     of the facts it was found from: nothing of args or stock is held on to.
--     ranges nil: nothing was found, and the memo holds no route
--   RouteSearch.Same(memo, args, stock) -> boolean
--     may memo.ranges be followed on for these args? When all of this holds:
--     the same target, racial bonus and allowGreen, the same args.settings and
--     args.choices (what else the caller's comparison of routes depends on: a
--     string and a table; both may be nil); equal prices, madePrices and
--     oldPrices; the same pins past the start; for every recipe that can still
--     give a point the same sale values (args.sale.rank and .values) and the
--     same cost of learning it (or the same way of being out of reach) - a
--     recipe of the route, the part behind the start included, may cost less by
--     now, as when it was learned or its pattern bought; no recipe whose range
--     the start lies inside still costs something to learn (the points were
--     gained another way, and its fee may not pay off over what is left); the
--     start is not lower; no item of stock is more than it was (less is taken
--     for used up, wherever it went); and a part of the route still lies ahead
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

-- The skills [first, last) of the way at which the recipe can give a point; nil
-- when there are none.
local function Reach(recipe, args, racialBonus)
    local first = max(args.startSkill, recipe.skillRequired)
    local last = min(args.targetSkill, recipe.skillRange.gray + racialBonus)
    if first < last then return first, last end
    return nil
end

-- Does the strategy consider the recipe at this skill? Asking puts the marks
-- of its availability on it.
local function IsCandidate(recipe, skill, args, racialBonus)
    return args.strategy:GetCandidates({ recipe }, skill, racialBonus, true)[1] ~= nil
end

local function AllowGreen(args)
    if args.allowGreen == nil then return LazyProf.StrategyCore.GreenSetting() end
    return args.allowGreen
end

-- The recipes that give a skill point somewhere on the way. The strategy is
-- asked once a recipe, at the first skill it can be crafted at; from there to
-- its grey point only its colour and its chance change.
local function Entries(args, stock, racialBonus)
    local entries = {}
    for _, recipe in ipairs(args.recipes) do
        local first, last = Reach(recipe, args, racialBonus)
        if first and IsCandidate(recipe, first, args, racialBonus) then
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
    local allowGreen = AllowGreen(args)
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

local NONE = {}

local function Copy(from)
    local copy = {}
    for key, value in pairs(from or NONE) do copy[key] = value end
    return copy
end

-- Do two flat tables hold the same? Nil is an empty one.
local function SameContents(a, b)
    a, b = a or NONE, b or NONE
    for key, value in pairs(a) do
        if b[key] ~= value then return false end
    end
    for key in pairs(b) do
        if a[key] == nil then return false end
    end
    return true
end

-- The pins that reach past `skill` (copies).
local function PinsPast(pins, skill)
    local past = {}
    for _, pin in ipairs(pins or NONE) do
        if pin.to > skill then past[#past + 1] = Copy(pin) end
    end
    return past
end

local function SamePins(a, b)
    if #a ~= #b then return false end
    for i, pin in ipairs(a) do
        if not SameContents(pin, b[i]) then return false end
    end
    return true
end

-- How a recipe stands for the character: the copper learning it costs (0 when
-- learned), "unavailable", or "never" for one the strategy does not consider.
local function Standing(recipe, skill, args, racialBonus)
    if not IsCandidate(recipe, skill, args, racialBonus) then return "never" end
    return recipe._isUnavailable and "unavailable" or Fee(recipe)
end

function RouteSearch.Keep(memo, args, stock, ranges, key)
    for field in pairs(memo) do memo[field] = nil end
    if not ranges then return end
    memo.ranges, memo.key = ranges, key
    memo.startSkill, memo.targetSkill = args.startSkill, args.targetSkill
    memo.racialBonus, memo.allowGreen = args.racialBonus or 0, AllowGreen(args)
    memo.settings, memo.choices = args.settings, Copy(args.choices)
    memo.prices, memo.madePrices = Copy(args.prices), Copy(args.madePrices)
    memo.oldPrices, memo.rank = Copy(args.oldPrices), Copy(args.sale and args.sale.rank)
    memo.values = Copy(args.sale and args.sale.values)
    memo.stock = Copy(stock)
    memo.pins = PinsPast(args.pins, args.startSkill)
    memo.standings = {}
    for _, recipe in ipairs(args.recipes) do
        local first = Reach(recipe, args, memo.racialBonus)
        if first then memo.standings[recipe.id] = Standing(recipe, first, args, memo.racialBonus) end
    end
end

function RouteSearch.Same(memo, args, stock)
    local ranges, racialBonus = memo.ranges, args.racialBonus or 0
    if not ranges or ranges[#ranges].to <= args.startSkill or args.startSkill < memo.startSkill
            or args.targetSkill ~= memo.targetSkill or racialBonus ~= memo.racialBonus
            or AllowGreen(args) ~= memo.allowGreen or args.settings ~= memo.settings then
        return false
    end
    for itemId, count in pairs(stock or NONE) do
        if count > (memo.stock[itemId] or 0) then return false end
    end
    if not (SameContents(args.choices, memo.choices) and SameContents(args.prices, memo.prices)
            and SameContents(args.madePrices, memo.madePrices) and SameContents(args.oldPrices, memo.oldPrices)
            and SamePins(PinsPast(args.pins, args.startSkill), PinsPast(memo.pins, args.startSkill))) then
        return false
    end

    -- On the route; and begun before the start, so to have been learned by now.
    local onRoute, begun = {}, {}
    for _, range in ipairs(ranges) do
        onRoute[range.recipeId] = true
        if range.from < args.startSkill and range.to > args.startSkill then begun[range.recipeId] = true end
    end
    local rank = args.sale and args.sale.rank or NONE
    local values = args.sale and args.sale.values or NONE
    for _, recipe in ipairs(args.recipes) do
        local id = recipe.id
        local first = Reach(recipe, args, racialBonus)
        if first then
            if rank[id] ~= memo.rank[id] or values[id] ~= memo.values[id] then return false end
            local before, now = memo.standings[id], Standing(recipe, first, args, racialBonus)
            local cheaper = onRoute[id] and type(before) == "number" and type(now) == "number" and now < before
            if now ~= before and not cheaper then return false end
            if begun[id] and type(now) == "number" and now > 0 then return false end
        end
    end
    return true
end
