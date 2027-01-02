-- Modules/Pathfinder/StrategyCore.lua
-- The one simulation loop shared by every pathfinder strategy.
-- A strategy supplies ScoreRecipe, GetCandidates, CalculateQuantity,
-- CalculateTotalCostAndSkillups, GetExpectedSkillups, ConsumeReagents and
-- FindNextRecipeSkill, plus an optional `logScoring` flag that enables the
-- per-skill scoring debug output and an optional `ranksByPrice` flag (a run
-- is then cut where owned stock of a reagent without a price runs out).
--
-- Run returns `steps, meta` with meta = { complete = bool, gaps = { {from, to, reason}, ... } }.
-- reason is GAP_NO_PRICE when recipes were there but each needs a reagent to
-- buy without a price; else GAP_COOLDOWN when an obtainable recipe was there
-- that is left out for a long cooldown; else GAP_NO_RECIPE. What a gap knows
-- (gaps that join keep each recipe and item once, as first met; colour,
-- expectedSkillups and costPerPoint are those at the skill where the stretch
-- first has the recipe; costPerPoint is without the fee):
--   patterns    every gap: { {recipe, color, expectedSkillups, costPerPoint,
--               source}, ... } - recipes that would cover some of it, orange
--               or yellow and every reagent priced, if the character could
--               get them (source: "drop", "quest", "reputation", "unknown");
--               none with the option "Suggest unlearned recipes" off
--   leftOut     every gap: { {recipe, color, expectedSkillups, seconds,
--               itemId, name}, ... } - obtainable recipes left out for a long
--               cooldown (the last three as Cooldowns:Of gives them)
--   items       "no price": { {itemId, name}, ... }, the reagents without a
--               price; "cooldown": { {itemId, name, seconds}, ... }, the
--               materials on a cooldown (empty: only cooldowns of the
--               recipes' own). By name.
--   candidates  "no price": { {recipe, color, expectedSkillups}, ... }
--   greens      "no price" and "cooldown": { {recipe, color,
--               expectedSkillups, costPerPoint}, ... } - the priced,
--               obtainable green recipes that were not used: under the
--               bridge floor, or any where the bridge was held back
-- The loop never picks a recipe whose score is math.huge itself; a pin may.
-- A recipe on a long cooldown, or one that takes a material only a long
-- cooldown makes (LazyProf.Cooldowns:Of), is left out: its alternative carries
-- leftOut = { seconds, itemId, name } and the score math.huge under every
-- strategy, so only a pin uses it.
-- When no recipe can be chosen at the simulated skill the loop never stops
-- silently: (1) with green recipes not allowed (ctx.allowGreen, else the
-- setting) it retries with green allowed, keeping only recipes whose
-- skill-up chance is at least Constants.BRIDGE_MIN_CHANCE, and marks that
-- step `bridge = true` - but not where a left-out recipe stands that lacks
-- nothing else (BridgeHeld): green recipes are not slipped in for it, only a
-- pinned one is used; (2) else it records a gap up to the next skill where a
-- recipe becomes learnable and continues there; (3) with no such skill it
-- records a gap up to the target.
local ADDON_NAME, LazyProf = ...
local Utils = LazyProf.Utils

local GAP_NO_RECIPE = "no recipe"
-- Recipes there were, but every one needs a reagent to buy that has no price
-- (Cheapest never picks such a recipe itself).
local GAP_NO_PRICE = "no price"
-- No recipe the loop may choose, but an obtainable one left out for a long
-- cooldown. (Green recipes may stand there too: the bridge is held back.)
local GAP_COOLDOWN = "cooldown"

-- The lowest skill above `skill` at which a recipe becomes learnable; false
-- when there is none. (A run is cut there: the new recipe may be better.)
local function NextUnlock(recipes, skill)
    local unlock = false
    for _, recipe in ipairs(recipes or {}) do
        local required = recipe.skillRequired
        if required > skill and (not unlock or required < unlock) then
            unlock = required
        end
    end
    return unlock
end

-- How many of `quantity` crafts a green bridge gets: it stops at the skill
-- where the recipe's chance falls under Constants.BRIDGE_MIN_CHANCE.
local function BridgeCut(strategy, recipe, skill, quantity, racialBonus)
    local minChance = LazyProf.Constants.BRIDGE_MIN_CHANCE
    local allowed, simSkill = 0, skill
    while allowed < quantity
            and Utils.GetSkillUpChance(simSkill - racialBonus, recipe.skillRange) >= minChance do
        allowed = allowed + 1
        simSkill = Utils.SkillAfterCraft(simSkill, recipe.skillRange, racialBonus)
    end
    return math.max(1, allowed)
end

-- What one unit of an item costs, nil when nothing says: a reagent with no buy
-- price that the shopping list makes is priced by what making it costs
-- (madePrices, see Pathfinder); never written into `prices`.
local function PriceOf(itemId, prices, madePrices)
    local price = prices[itemId]
    if price ~= nil and price > 0 then return price end
    local made = madePrices and madePrices[itemId]
    if made ~= nil and made > 0 then return made end
    return nil
end

-- The reagents to buy for one craft over a run of `quantity` crafts.
local function CostOver(recipe, quantity, inventory, prices, madePrices)
    local cost = 0
    for _, reagent in ipairs(recipe.reagents) do
        local price = PriceOf(reagent.itemId, prices, madePrices) or 0
        local owned = inventory[reagent.itemId] or 0
        if owned <= 0 then
            cost = cost + (price * reagent.count)
        else
            local toBuy = math.max(0, reagent.count * quantity - owned)
            if toBuy > 0 then
                cost = cost + price * toBuy / quantity
            end
        end
    end
    return cost
end

-- What one craft of `recipe` costs in reagents at `skill`, counting owned
-- stock against the whole run the recipe would get, not against one craft:
-- owning enough for a single craft must not make a run of fifty look free.
-- For a reagent the character owns, the run's quantity is worked out first
-- (strategy:CalculateQuantity, cut like a bridge when ctx.bridge is set) and
-- the reagent costs
--   price x max(0, count x quantity - owned) / quantity
-- per craft. A reagent with nothing owned costs price x count, exactly as it
-- always did, so with an empty inventory the result is unchanged to the bit.
-- ctx: the run's scoring context or nil ({ recipes, bridge, costMemo, ... }).
--   Within one scoring pass (same skill, same stock) a recipe's result is
--   kept in ctx.costMemo, and the next recipe unlock is looked up once.
-- Returns cost, priced, stockCap. priced is false when a reagent that has to
-- be bought has no price (or one not above zero); such a reagent adds
-- nothing to the cost. A reagent the stock covers for the whole run needs no
-- price. A reagent with no price that the stock covers for at least one
-- craft but not for the whole run caps the run: stockCap is the number of
-- crafts the stock covers (the lowest over such reagents), the cost is
-- worked out over that many crafts and priced stays true. stockCap is nil
-- otherwise.
local function ReagentCostPerCraft(strategy, recipe, skill, targetSkill, inventory, prices, racialBonus, ctx)
    local memo = ctx and ctx.costMemo
    local known = memo and memo[recipe]
    if known then
        return known[1], known[2], known[3]
    end
    local madePrices = ctx and ctx.madePrices

    local cost, priced, cap = 0, true, nil
    local quantity
    for _, reagent in ipairs(recipe.reagents) do
        local price = PriceOf(reagent.itemId, prices, madePrices)
        local hasPrice = price ~= nil
        if not hasPrice then
            price = 0
        end
        local owned = inventory[reagent.itemId] or 0
        if owned <= 0 then
            if not hasPrice then priced = false end
            cost = cost + (price * reagent.count)
        else
            if not quantity then
                local unlock
                if ctx then
                    if ctx.unlockSkill ~= skill then
                        ctx.unlockSkill = skill
                        ctx.unlock = NextUnlock(ctx.recipes, skill)
                    end
                    unlock = ctx.unlock
                end
                quantity = math.max(1, strategy:CalculateQuantity(recipe, skill, targetSkill,
                    ctx and ctx.recipes, racialBonus, unlock))
                if ctx and ctx.bridge then
                    quantity = BridgeCut(strategy, recipe, skill, quantity, racialBonus)
                end
            end
            local toBuy = math.max(0, reagent.count * quantity - owned)
            if toBuy > 0 then
                if hasPrice then
                    cost = cost + price * toBuy / quantity
                elseif owned >= reagent.count then
                    local covers = math.floor(owned / reagent.count)
                    cap = cap and math.min(cap, covers) or covers
                else
                    priced = false
                end
            end
        end
    end

    if not priced then
        cap = nil
    elseif cap then
        cost = CostOver(recipe, cap, inventory, prices, madePrices)
    end

    if memo then
        memo[recipe] = { cost, priced, cap }
    end
    return cost, priced, cap
end

-- The reagents of `recipe` that have no price (none, or not above zero; a
-- made price above zero, madePrices[itemId], counts as one, as in
-- ReagentCostPerCraft) and that the
-- stock does not cover for one craft: { { itemId, name }, ... } in the
-- recipe's order.
local function UnpricedReagents(recipe, inventory, prices, madePrices)
    local list = {}
    inventory = inventory or {}
    for _, reagent in ipairs(recipe.reagents or {}) do
        local price = prices[reagent.itemId]
        local made = madePrices and madePrices[reagent.itemId]
        if not (price ~= nil and price > 0) and not (made ~= nil and made > 0)
                and (inventory[reagent.itemId] or 0) < reagent.count then
            list[#list + 1] = { itemId = reagent.itemId, name = reagent.name }
        end
    end
    return list
end

-- The reagents of `recipe` that would have to be bought at an old price
-- (oldPrices[itemId], see PriceManager:OldPrices): { { itemId, name }, ... } in
-- the recipe's order, nil when there is none. What the stock covers for one
-- craft is no question of price.
local function OldPriced(recipe, inventory, oldPrices)
    if not oldPrices then return nil end
    local list
    for _, reagent in ipairs(recipe.reagents or {}) do
        if oldPrices[reagent.itemId] and (inventory[reagent.itemId] or 0) < reagent.count then
            list = list or {}
            list[#list + 1] = { itemId = reagent.itemId, name = reagent.name }
        end
    end
    return list
end

-- Best first. A recipe whose cost rests on an old price (alt.old: nobody may ask
-- it any more) comes after every one that does not, whatever it seems to cost.
-- Of the rest: a recipe that costs nothing (ScoreRecipe's second value,
-- `leaves`: what one craft leaves the player) comes before every recipe that
-- costs something; among those, the one that leaves more per craft; then the
-- lowest score. A strategy that gives no second value is ranked by score
-- alone, exactly as before (ruling P130). Equal on all of that, the lower
-- recipe id comes first, so the order is total: which of two equal recipes
-- wins never depends on the other candidates or on table.sort's order.
local function Better(a, b)
    if (a.old ~= nil) ~= (b.old ~= nil) then return a.old == nil end
    local freeA, freeB = a.leaves ~= nil, b.leaves ~= nil
    if freeA ~= freeB then return freeA end
    if freeA and a.leaves ~= b.leaves then return a.leaves > b.leaves end
    if a.score ~= b.score then return a.score < b.score end
    return a.recipe.id < b.recipe.id
end

-- Score every candidate and return the alternatives list, best first (Better).
-- ScoreRecipe is called with the superset
-- (recipe, skill, targetSkill, inventory, prices, racialBonus, purchasedRecipes, scoreCtx);
-- a strategy ignores what it does not use, and may leave out the values after
-- the score (`leaves`, see Better, and the expected skill-ups). scoreCtx is the run's context
-- (see Run): { rankSale, sale, recipes }; this pass also marks it as a bridge
-- pass or not and starts a fresh per-recipe cost memo. A recipe left out for
-- a long cooldown keeps its cost for display but no score (see the header).
local function ScoreCandidates(strategy, candidates, skill, targetSkill, inventory, prices, racialBonus, purchasedRecipes, label, scoreCtx, bridge)
    local effectiveSkill = skill - racialBonus
    if scoreCtx then
        scoreCtx.bridge = bridge or nil
        scoreCtx.costMemo = {}
    end
    if strategy.logScoring and LazyProf:IsDebugEnabled("scoring") then
        LazyProf:Debug("scoring", "=== Scoring candidates at skill " .. skill .. " (effective: " .. effectiveSkill .. ")"
            .. (label or "") .. " ===")
    end
    local alternatives = {}
    for _, recipe in ipairs(candidates) do
        local score, leaves, expectedSkillups = strategy:ScoreRecipe(recipe, skill, targetSkill, inventory, prices, racialBonus,
            purchasedRecipes, scoreCtx)
        local leftOut = LazyProf.Cooldowns:Of(recipe)
        if leftOut then score, leaves = math.huge, nil end
        local color = Utils.GetSkillColor(effectiveSkill, recipe.skillRange)
        expectedSkillups = expectedSkillups or strategy:GetExpectedSkillups(recipe, skill, racialBonus)

        -- Per-craft cost for display, by the same rule the scoring uses
        local craftCost, priced, stockCap = ReagentCostPerCraft(strategy, recipe, skill, targetSkill,
            inventory, prices, racialBonus, scoreCtx)

        table.insert(alternatives, {
            recipe = recipe,
            score = score,
            leaves = leaves,
            color = color,
            expectedSkillups = expectedSkillups,
            craftCost = craftCost,
            stockCap = stockCap,
            unpriced = (not priced) or nil,
            old = strategy.ranksByPrice and OldPriced(recipe, inventory, scoreCtx and scoreCtx.oldPrices) or nil,
            leftOut = leftOut,
        })
    end
    table.sort(alternatives, Better)

    -- Debug: log top 10 (guarded - this string + FormatMoney building is the
    -- bulk of the eager debug cost and would otherwise run even with debug off)
    if strategy.logScoring and LazyProf:IsDebugEnabled("scoring") then
        for i = 1, math.min(10, #alternatives) do
            local d = alternatives[i]
            LazyProf:Debug("scoring", string.format("  #%d: %s | score=%.2f | color=%s | skillup=%.2f | cost=%s%s",
                i, d.recipe.name, d.score, d.color, d.expectedSkillups, Utils.FormatMoney(d.craftCost),
                d.leaves and (" | pays for itself, leaves " .. Utils.FormatMoney(d.leaves)) or ""))
        end
    end
    return alternatives
end

-- Select the best available recipe: unavailable ones and ones whose score is
-- unknown (math.huge: a reagent to buy without a price, or left out for a long
-- cooldown) are never auto-selected; a pinned recipe overrides the optimizer,
-- whatever its score. `accept`, when given, must also hold for the recipe the
-- optimizer selects; a pin is the player's word and needs no leave.
local function PickBest(alternatives, pinnedId, accept)
    local best, bestScore
    for _, alt in ipairs(alternatives) do
        if not alt.recipe._isUnavailable and alt.score < math.huge
                and (not accept or accept(alt.recipe)) then
            best = alt.recipe
            bestScore = alt.score
            break
        end
    end

    if pinnedId then
        for _, alt in ipairs(alternatives) do
            if alt.recipe.id == pinnedId then
                best = alt.recipe
                bestScore = alt.score
                LazyProf:Debug("scoring", ">>> PINNED: " .. best.name .. " (overriding optimizer)")
                break
            end
        end
    end
    return best, bestScore
end

-- Skill ranges (pins, remembered routes) are read this far below their
-- written bounds: a range covers [from - tolerance, to - tolerance). A run
-- that lands a hair under a fractional end then does not get one more craft,
-- the next range takes over exactly where the run stops, and the sliver just
-- under a recipe's grey point belongs to no range: the planner's own choice
-- applies there.
local RANGE_END_TOLERANCE = 1e-6

-- The range (a pin, or a remembered route's range) covering `skill`, nil when
-- none does. `whole`: read the bounds as whole skills (see Run, ctx.replay).
local function FindRange(ranges, skill, whole)
    for _, range in ipairs(ranges) do
        local from, to = range.from, range.to
        if whole then
            from, to = math.floor(from), math.floor(to)
        end
        if skill >= from - RANGE_END_TOLERANCE and skill < to - RANGE_END_TOLERANCE then
            return range
        end
    end
    return nil
end

-- Where the next range above `skill` begins whose recipe can be crafted for
-- skill-ups at that point (canBegin(recipeId, skill)); nil when there is none.
-- A range whose recipe cannot be used there (not learnable yet, grey, gone)
-- changes nothing, so no run is cut for it.
local function NextRangeStart(ranges, skill, whole, canBegin)
    local nextStart
    for _, range in ipairs(ranges) do
        local from = whole and math.floor(range.from) or range.from
        if from - RANGE_END_TOLERANCE > skill and (not nextStart or from < nextStart)
                and canBegin(range.recipeId, from) then
            nextStart = from
        end
    end
    return nextStart
end

-- The scored entry of a remembered recipe, when the planner could choose it
-- itself: it is among the candidates, obtainable and its cost is known.
-- Nor one that rests on an old price while another recipe does not (those come
-- first in the list).
-- (A pin is the player's choice and may override that; a memory may not.)
local function Replayable(alternatives, recipeId, accept)
    local current = false
    for _, alt in ipairs(alternatives) do
        local usable = not alt.recipe._isUnavailable and alt.score < math.huge and (not accept or accept(alt.recipe))
        if alt.recipe.id == recipeId then
            return usable and not (alt.old and current) and alt or nil
        end
        current = current or (usable and not alt.old)
    end
    return nil
end

-- Is a bridge of green recipes held back here? It is when a recipe left out
-- for a long cooldown could be crafted but for that: it is obtainable, and no
-- reagent lacks a price except the materials on a cooldown themselves. (One
-- made from such a material, Cured Rugged Hide, has no made price by itself,
-- so without a buy price it does count as lacking one.)
local function BridgeHeld(alternatives, inventory, prices, madePrices)
    for _, alt in ipairs(alternatives) do
        if alt.leftOut and not alt.recipe._isUnavailable then
            local usable = true
            for _, item in ipairs(UnpricedReagents(alt.recipe, inventory, prices, madePrices)) do
                usable = usable and LazyProf.Cooldowns:Direct(item.itemId)
            end
            if usable then return true end
        end
    end
    return false
end

local function ItemOrder(a, b)
    local nameA, nameB = a.name or "", b.name or ""
    if nameA ~= nameB then return nameA < nameB end
    return a.itemId < b.itemId
end

-- Append the entries of `from` to `into` that are not there yet, `keyOf`
-- telling two entries apart (the first one seen is kept).
local function Union(into, from, keyOf)
    local seen = {}
    for _, entry in ipairs(into) do seen[keyOf(entry)] = true end
    for _, entry in ipairs(from or {}) do
        local key = keyOf(entry)
        if not seen[key] then
            seen[key] = true
            into[#into + 1] = entry
        end
    end
end
local function ItemKey(entry) return entry.itemId end
local function RecipeKey(entry) return entry.recipe.id end

-- What a gap's lists are joined by.
local GAP_LISTS = { items = ItemKey, candidates = RecipeKey, greens = RecipeKey, leftOut = RecipeKey,
                    patterns = RecipeKey }

-- Record a gap; a gap of the same reason that starts where the previous one
-- ended extends it. info: the gap's lists (GapInfo), joined into the extended
-- gap without repeats.
local function AddGap(gaps, from, to, reason, info)
    local gap = gaps[#gaps]
    if gap and gap.to == from and gap.reason == reason then
        gap.to = to
    else
        gap = { from = from, to = to, reason = reason }
        gaps[#gaps + 1] = gap
    end
    for list, keyOf in pairs(GAP_LISTS) do
        if info[list] then
            gap[list] = gap[list] or {}
            Union(gap[list], info[list], keyOf)
        end
    end
    if gap.items then table.sort(gap.items, ItemOrder) end
    if LazyProf:IsDebugEnabled("scoring") then
        LazyProf:Debug("scoring", string.format("GAP: %s for %.2f-%.2f (%s)",
            reason == GAP_NO_PRICE and "no priced recipe" or "no recipe", from, to, reason))
    end
end

-- The recipes a stretch has but for a reagent without a price, and those
-- reagents: candidates, items. main: the alternatives of the main pass;
-- wide: those of the bridge pass (nil when it did not run or was held back),
-- of which only the ones whose chance is at or over the bridge floor count
-- (ruling R3). Recipes left out for a long cooldown lack more than a price.
local function Unpriced(main, wide, effectiveSkill, inventory, prices, madePrices)
    local candidates, items, seenItem, seenRecipe = {}, {}, {}, {}
    local function add(alt)
        if seenRecipe[alt.recipe.id] or alt.recipe._isUnavailable or alt.leftOut
                or not alt.unpriced or alt.score < math.huge then
            return
        end
        seenRecipe[alt.recipe.id] = true
        candidates[#candidates + 1] = { recipe = alt.recipe, color = alt.color,
            expectedSkillups = alt.expectedSkillups }
        for _, item in ipairs(UnpricedReagents(alt.recipe, inventory, prices, madePrices)) do
            if not seenItem[item.itemId] then
                seenItem[item.itemId] = true
                items[#items + 1] = item
            end
        end
    end
    for _, alt in ipairs(main) do add(alt) end
    for _, alt in ipairs(wide or {}) do
        if Utils.GetSkillUpChance(effectiveSkill, alt.recipe.skillRange) >= LazyProf.Constants.BRIDGE_MIN_CHANCE then
            add(alt)
        end
    end
    return candidates, items
end

-- The obtainable recipes left out for a long cooldown, and the materials on a
-- cooldown they take: leftOut, items. Of the bridge pass (wide) only those
-- whose chance is at or over the bridge floor count, as in Unpriced.
local function LeftOut(main, wide, effectiveSkill)
    local leftOut, items, seenItem, seenRecipe = {}, {}, {}, {}
    local function add(alt)
        local why = alt.leftOut
        if not why or alt.recipe._isUnavailable or seenRecipe[alt.recipe.id] then return end
        seenRecipe[alt.recipe.id] = true
        leftOut[#leftOut + 1] = { recipe = alt.recipe, color = alt.color, expectedSkillups = alt.expectedSkillups,
            seconds = why.seconds, itemId = why.itemId, name = why.name }
        if why.itemId and not seenItem[why.itemId] then
            seenItem[why.itemId] = true
            items[#items + 1] = { itemId = why.itemId, name = why.name, seconds = why.seconds }
        end
    end
    for _, alt in ipairs(main) do add(alt) end
    for _, alt in ipairs(wide or {}) do
        if Utils.GetSkillUpChance(effectiveSkill, alt.recipe.skillRange) >= LazyProf.Constants.BRIDGE_MIN_CHANCE then
            add(alt)
        end
    end
    return leftOut, items
end

-- Where a pattern the plan cannot count on comes from; nil for a recipe that
-- is no pattern to look for (a trainer's or a vendor's, one for another
-- currency, a discovery).
local PATTERN_SOURCE = { drop = "drop", world_drop = "drop", quest = "quest", reputation = "reputation",
                         unknown = "unknown" }
local function PatternSource(recipe)
    local source = recipe.source
    if not source then return "unknown" end
    if source.currency ~= nil and source.cost == nil then return nil end
    return PATTERN_SOURCE[source.type]
end

-- The alternatives of `list` for which source(alt) gives a value, with their
-- cost a point.
local function WithCost(list, source)
    local out = {}
    for _, alt in ipairs(list or {}) do
        local from = not alt.leftOut and not alt.unpriced and alt.expectedSkillups > 0 and source(alt)
        if from then
            out[#out + 1] = { recipe = alt.recipe, color = alt.color, expectedSkillups = alt.expectedSkillups,
                costPerPoint = alt.craftCost / alt.expectedSkillups, source = from ~= true and from or nil }
        end
    end
    return out
end
local function AsGreen(alt)
    return not alt.recipe._isUnavailable and alt.color == "green"
end

-- Why nothing could be chosen at this skill, and what the gap knows (see the
-- header): reason, info. main: the alternatives of the main pass; wide: those
-- of the bridge pass (nil when it did not run); held: was the bridge held
-- back? Asked at every skill of a stretch where a recipe becomes learnable;
-- colours only fall in between, so the joined lists cover the whole stretch.
local function GapInfo(main, wide, held, effectiveSkill, inventory, prices, madePrices)
    -- With unlearned recipes switched off every one counts as unavailable,
    -- on sale or not, and the player asked for no such suggestion: none.
    -- Else every reagent needs a price, owned or not: the stock would hide
    -- what the rest of the run costs.
    local suggest = LazyProf.db.profile.suggestUnlearnedRecipes
    local function AsPattern(alt)
        return suggest and alt.recipe._isUnavailable and alt.color ~= "green"
            and #UnpricedReagents(alt.recipe, {}, prices, madePrices) == 0 and PatternSource(alt.recipe)
    end
    local leftOut, materials = LeftOut(main, wide, effectiveSkill)
    local info = { leftOut = leftOut, patterns = WithCost(main, AsPattern) }
    local candidates, items = Unpriced(main, not held and wide or nil, effectiveSkill, inventory, prices, madePrices)
    local reason = GAP_NO_RECIPE
    if #candidates > 0 then
        reason, info.items, info.candidates = GAP_NO_PRICE, items, candidates
    elseif #leftOut > 0 then
        reason, info.items = GAP_COOLDOWN, materials
    end
    if reason ~= GAP_NO_RECIPE then
        info.greens = WithCost(wide, AsGreen)
    end
    return reason, info
end

-- The option "Include green recipes": the one place outside the options that
-- reads it. What holds for a profession is Pathfinder:GreensAllowed.
local function GreenSetting()
    return LazyProf.db.profile.includeGreenRecipes and true or false
end

LazyProf.StrategyCore = {
    GreenSetting = GreenSetting,
    ReagentCostPerCraft = ReagentCostPerCraft,
    UnpricedReagents = UnpricedReagents,
    Better = Better,
    GAP_NO_RECIPE = GAP_NO_RECIPE,
    GAP_NO_PRICE = GAP_NO_PRICE,
    GAP_COOLDOWN = GAP_COOLDOWN,

    -- pins: optional pin list (Modules/Pathfinder/Pins.lua); with none the
    -- loop's output is what the optimizer picks.
    -- ctx: optional { rankSale = { [recipeId] = copper }, sale = { [recipeId] = copper },
    --                 replay = { { from, to, recipeId }, ... }, allowGreen = bool,
    --                 madePrices, oldPrices }
    --   allowGreen  are green recipes ordinary candidates? nil: by the setting
    --   rankSale  what one craft sells for, for the recipes whose ranking may
    --             use it (a strategy that ranks by cost takes it off)
    --   sale      what one craft sells for, put on the steps (saleEach, sale)
    --   replay    a route to follow, the remembered one or a searched one
    --             (RouteSearch.Ranges: whole skills, no `at`): where no pin
    --             applies, the recipe of the range covering the simulated
    --             skill is used when the planner could choose it itself, and
    --             its run ends where the range ends. A remembered route's bounds are
    --             expected skills, with fractions; carried on from the very
    --             skill it was planned at (replay.at) they are used as they
    --             are and the same steps come out. From any other skill the
    --             simulation is out of step with them, and the bounds are
    --             read as whole skills - a real skill is a whole number, and
    --             a recipe was meant to change at one. Otherwise every change
    --             of recipe would cost the earlier recipe one more craft.
    --   oldPrices { [itemId] = true }: prices nobody may ask any more. A
    --             recipe that needs one bought ranks after every other
    --             (a strategy that ranks by price)
    -- Without ctx the output is exactly what it was before sale values existed.
    Run = function(_core, self, currentSkill, targetSkill, recipes, inventory, prices, racialBonus, pins, ctx)
        racialBonus = racialBonus or 0
        local scoreCtx = { rankSale = ctx and ctx.rankSale or nil, sale = ctx and ctx.sale or nil, recipes = recipes,
            madePrices = ctx and ctx.madePrices or nil, oldPrices = ctx and ctx.oldPrices or nil }
        local replay = ctx and ctx.replay or nil
        local allowGreen = ctx and ctx.allowGreen
        if allowGreen == nil then allowGreen = GreenSetting() end
        local wholeBounds = replay ~= nil and replay.at ~= currentSkill

        -- Can the recipe be crafted for skill-ups at `skill`? (For cutting a
        -- run where a pin or a remembered range begins.) Not one that needs a
        -- specialization the character lacks: it is never a candidate (P121),
        -- so a pin or range naming it must cut nothing either.
        local recipeById
        local function canBegin(recipeId, skill)
            if not recipeById then
                recipeById = {}
                for _, recipe in ipairs(recipes) do
                    recipeById[recipe.id] = recipe
                end
            end
            local recipe = recipeById[recipeId]
            return recipe ~= nil and skill >= recipe.skillRequired
                and (skill - racialBonus) < recipe.skillRange.gray
                and not LazyProf.RecipeAvailability:SpecializationBlocks(recipe)
        end
        local path = {}
        local gaps = {}
        local simulatedSkill = currentSkill
        local simulatedInventory = Utils.DeepCopy(inventory)
        local purchasedRecipes = {}  -- Track recipes we've "bought" in simulation

        while simulatedSkill < targetSkill do
            -- The player's pin covering this skill, if any
            local pin = pins and FindRange(pins, simulatedSkill) or nil
            local pinnedId = pin and pin.recipeId or nil

            -- Get craftable recipes that can still give skillups
            -- Use effective skill (base - bonus) for color calculations
            local candidates = self:GetCandidates(recipes, simulatedSkill, racialBonus, allowGreen)
            local alternatives = ScoreCandidates(self, candidates, simulatedSkill, targetSkill,
                simulatedInventory, prices, racialBonus, purchasedRecipes, nil, scoreCtx)
            local best, bestScore = PickBest(alternatives, pinnedId)
            local bridge = false
            local main, wide = alternatives, nil

            -- Carrying on with a remembered route: its recipe for this skill,
            -- unless the player pinned something here.
            local range = (replay and not pinnedId) and FindRange(replay, simulatedSkill, wholeBounds) or nil
            local followed = nil
            if range then
                local alt = Replayable(alternatives, range.recipeId)
                if alt then
                    best, bestScore, followed = alt.recipe, alt.score, range
                end
            end

            -- (1) Bridge: nothing to choose while green recipes are not allowed -
            -- allow green ones whose chance is still >= BRIDGE_MIN_CHANCE.
            -- Held back (BridgeHeld) none is chosen, the gap only lists them; a pin is
            -- followed either way.
            local worthIt = nil
            local held = not best and not allowGreen
                and BridgeHeld(main, simulatedInventory, prices, scoreCtx.madePrices)
            if not best and not allowGreen then
                local minChance = LazyProf.Constants.BRIDGE_MIN_CHANCE
                local effectiveSkill = simulatedSkill - racialBonus
                local wideCandidates = self:GetCandidates(recipes, simulatedSkill, racialBonus, true)
                wide = ScoreCandidates(self, wideCandidates, simulatedSkill, targetSkill,
                    simulatedInventory, prices, racialBonus, purchasedRecipes, " [bridge: green allowed]", scoreCtx, true)
                local function overFloor(recipe)
                    return not held and Utils.GetSkillUpChance(effectiveSkill, recipe.skillRange) >= minChance
                end
                best, bestScore = PickBest(wide, pinnedId, overFloor)
                if range then
                    local alt = Replayable(wide, range.recipeId, overFloor)
                    if alt then
                        best, bestScore, followed = alt.recipe, alt.score, range
                    end
                end
                if best then
                    alternatives = wide
                    bridge = true
                    worthIt = overFloor
                end
            end

            -- Make the step. A recipe held by a pin or a remembered range that
            -- cannot move the skill (at its grey point a craft gains nothing)
            -- gives way once to the planner's own choice; a choice that cannot
            -- move the skill either is no recipe at all.
            local made = false
            local pinned = (pin ~= nil and best ~= nil and best.id == pinnedId)
            for attempt = 1, 2 do
                if not best then break end

                if self.logScoring and not pinnedId and LazyProf:IsDebugEnabled("scoring") then
                    LazyProf:Debug("scoring", ">>> WINNER: " .. best.name .. " with score " .. string.format("%.2f", bestScore)
                        .. (bridge and " (bridge)" or ""))
                end

                -- Calculate how many to craft (pass recipes for breakpoint detection).
                -- A run that follows a pin or a remembered range ends with it:
                -- the recipe was chosen for that skill range, not beyond. And
                -- no run carries on into a pin or a remembered range that
                -- begins further on.
                local runEnd = targetSkill
                if followed then
                    local rangeEnd = wholeBounds and math.floor(followed.to) or followed.to
                    runEnd = math.min(runEnd, rangeEnd - RANGE_END_TOLERANCE)
                elseif pinned then
                    runEnd = math.min(runEnd, pin.to - RANGE_END_TOLERANCE)
                end
                local nextPin = (pins and #pins > 0) and NextRangeStart(pins, simulatedSkill, false, canBegin) or nil
                if nextPin then
                    runEnd = math.min(runEnd, nextPin - RANGE_END_TOLERANCE)
                end
                if replay and not pinned then
                    local nextRange = NextRangeStart(replay, simulatedSkill, wholeBounds, canBegin)
                    if nextRange then
                        runEnd = math.min(runEnd, nextRange - RANGE_END_TOLERANCE)
                    end
                end
                local quantity = self:CalculateQuantity(best, simulatedSkill, runEnd, recipes, racialBonus)

                -- A bridge stops at the skill where its chance falls under the floor,
                -- so the gap (if any) starts there. (Not a pinned one: it is
                -- used over the range the player chose it for.)
                if bridge and not pinned then
                    quantity = BridgeCut(self, best, simulatedSkill, quantity, racialBonus)
                end

                -- A reagent without a price that the stock covers for only
                -- part of the run: the run stops where the stock runs out
                -- (a strategy that ranks by price; a pin is the player's call).
                if self.ranksByPrice and not pinned then
                    for _, alt in ipairs(alternatives) do
                        if alt.recipe.id == best.id then
                            if alt.stockCap then
                                quantity = math.max(1, math.min(quantity, alt.stockCap))
                            end
                            break
                        end
                    end
                end

                local totalSkillups, totalCost = self:CalculateTotalCostAndSkillups(best, simulatedSkill, quantity, simulatedInventory, prices, racialBonus, purchasedRecipes)
                local skillEnd = math.min(Utils.SnapSkill(simulatedSkill + totalSkillups), targetSkill)

                if skillEnd > simulatedSkill then
                    -- Add step to path (with alternatives for UI). What its
                    -- crafts sell for rides along when sale values were given.
                    local saleEach = scoreCtx.sale and scoreCtx.sale[best.id] or nil
                    table.insert(path, {
                        recipe = best,
                        quantity = quantity,
                        skillStart = simulatedSkill,
                        skillEnd = skillEnd,
                        totalCost = totalCost,
                        alternatives = alternatives,
                        bridge = bridge or nil,
                        saleEach = saleEach,
                        sale = saleEach and (saleEach * quantity) or nil,
                    })

                    -- Mark recipe as purchased in simulation (so future evaluations don't re-add cost)
                    if not best.learned and best._sourceInfo then
                        purchasedRecipes[best.id] = true
                    end

                    -- Update simulation
                    simulatedSkill = skillEnd
                    simulatedInventory = self:ConsumeReagents(simulatedInventory, best, quantity)
                    made = true
                    break
                end

                if attempt == 1 and (pinned or followed) then
                    best, bestScore = PickBest(alternatives, nil, worthIt)
                    pinned, followed = false, nil
                else
                    break
                end
            end

            if not made then
                -- (2) Gap up to the next skill where a recipe becomes learnable,
                -- (3) or up to the target when there is none.
                local reason, info = GapInfo(main, wide, held, simulatedSkill - racialBonus, simulatedInventory,
                    prices, scoreCtx.madePrices)
                local nextSkill = self:FindNextRecipeSkill(recipes, simulatedSkill, targetSkill, racialBonus)
                if nextSkill then
                    AddGap(gaps, simulatedSkill, nextSkill, reason, info)
                    simulatedSkill = nextSkill
                else
                    AddGap(gaps, simulatedSkill, targetSkill, reason, info)
                    break
                end
            end
        end

        return path, { complete = (#gaps == 0), gaps = gaps }
    end,
}
