-- Modules/Guide/Stages.lua
-- Folds a calculated path into the steps a player follows.
--
-- The planner's steps are fragments: about five crafts each, cut at every
-- recipe unlock and colour change, with fractional skill boundaries. A stage
-- is what a person does:
--   craft  consecutive fragments of one recipe, merged
--   learn  "learn this recipe", before the first craft stage of each recipe
--          the character does not know (opts.includeLearn)
--   rank   "train the next rank", before the first fragment that ends above a
--          cap the character has not trained past yet (opts.liveCap)
--   gap    a skill range no recipe covers, with what could cover it
--          (GapAlternatives: alternatives, patterns, leftOut)
--
-- Fragments are never re-cut: the planner's output (and its snapshots) stay
-- as they are, so the craft stage after a rank step may start a few points
-- below the cap.
--
-- Pure: no frames and no client calls except item names through Utils.
local ADDON_NAME, LazyProf = ...
local Utils = LazyProf.Utils

local Stages = {}
LazyProf.Stages = Stages

local QUESTION_MARK = "Interface\\Icons\\INV_Misc_QuestionMark"

-- Whole copper. A price can be a fraction of a copper; every cost is rounded
-- where it is produced and sums add up the rounded costs, so what the window
-- shows can be added up to the copper.
local function Round(copper)
    return math.floor(copper + 0.5)
end

-- One-time cost of getting an unlearned recipe (0 when learned, free or unknown).
function Stages.RecipeFee(recipe)
    local info = recipe and not recipe.learned and recipe._sourceInfo
    if not info then return 0 end
    if info.type == "trainer" or info.type == "vendor" then
        return Round(info.cost or 0)
    elseif info.type == "ah" then
        return Round(info.price or 0)
    end
    return 0
end

-- What could cover a gap, for the Other recipes panel, each with its `kind`:
--   "unpriced"  (a "no price" gap) left out for a reagent without a price,
--               with the names of those reagents
--   "pattern"   not obtainable for the plan (unavailable = true): its source,
--               its cost a point, and `points`, how much of the stretch it is
--               orange or yellow for (at least one point, or all of a
--               shorter stretch: others are dropped)
--   "green"     a priced green recipe the plan did not use, with its cost a
--               point (the fee not in it)
--   "leftOut"   left out for a long cooldown: seconds, itemId, name
-- in this order; the patterns by points, then the cheaper point, any other
-- kind by the better chance, then the recipe id. Returns the list, its
-- patterns and its left-out ones. (A gap without these lists: empty.)
local function GapAlternatives(gap, racialBonus)
    local noPrice = {}
    for _, item in ipairs(gap.items or {}) do noPrice[item.itemId] = true end
    local function byChance(a, b)
        if a.expectedSkillups ~= b.expectedSkillups then return a.expectedSkillups > b.expectedSkillups end
        return a.recipe.id < b.recipe.id
    end
    local function byPoints(a, b)
        if a.points ~= b.points then return a.points > b.points end
        if a.costPerPoint ~= b.costPerPoint then return a.costPerPoint < b.costPerPoint end
        return a.recipe.id < b.recipe.id
    end
    local function entries(list, kind, order, add)
        local out = {}
        for _, c in ipairs(list or {}) do
            local entry = { recipe = c.recipe, color = c.color, expectedSkillups = c.expectedSkillups,
                chance = Utils.GetSkillUpChance(gap.from - racialBonus, c.recipe.skillRange),
                fee = Stages.RecipeFee(c.recipe), kind = kind, costPerPoint = c.costPerPoint, unavailable = false }
            if not add or add(entry, c) ~= false then out[#out + 1] = entry end
        end
        table.sort(out, order)
        return out
    end

    local unpriced = entries(gap.candidates, "unpriced", byChance, function(entry, c)
        entry.unpricedNames = {}
        for _, reagent in ipairs(c.recipe.reagents or {}) do
            if noPrice[reagent.itemId] then
                entry.unpricedNames[#entry.unpricedNames + 1] = reagent.name or "?"
            end
        end
    end)
    local patterns = entries(gap.patterns, "pattern", byPoints, function(entry, c)
        entry.source, entry.unavailable = c.source, true
        entry.points = math.min(gap.to, c.recipe.skillRange.green + racialBonus)
            - math.max(gap.from, c.recipe.skillRequired)
        return entry.points >= math.min(1, gap.to - gap.from) - 1e-6
    end)
    local greens = entries(gap.greens, "green", byChance)
    local leftOut = entries(gap.leftOut, "leftOut", byChance, function(entry, c)
        entry.seconds, entry.itemId, entry.name = c.seconds, c.itemId, c.name
    end)

    local all = {}
    for _, list in ipairs({ unpriced, patterns, greens, leftOut }) do
        for _, entry in ipairs(list) do all[#all + 1] = entry end
    end
    return all, patterns, leftOut
end

-- The cap a character works under: the real one, or the first cap for a
-- profession not learned yet.
function Stages.LiveCap(maxRank, milestones)
    if maxRank and maxRank > 0 then return maxRank end
    return milestones and milestones[1] or nil
end

-- Margin: extra crafts for bad luck, rounded up once per stage.
local function WithMargin(quantity, percent)
    if not percent or percent <= 0 then return quantity end
    return math.ceil(quantity * (1 + percent / 100) - 1e-9)
end

-- Reagent rows for `quantity` crafts: first from what earlier runs made
-- (`made`, a Utils.MadePool; onTake is told which run's crafts were used),
-- then against `remaining` (owned counts left after earlier stages),
-- consuming what is used. Returns the rows, the market cost of all reagents
-- and the cost of what is missing (each reagent's cost in whole copper, the
-- sums of those). A row's `have` includes what earlier runs made (`made`),
-- and `madeBy` lists the runs (stages) those came from, in the order taken.
local function Materials(recipe, quantity, remaining, prices, made, onTake)
    local rows, cost, pay = {}, 0, 0
    for _, reagent in ipairs(recipe.reagents or {}) do
        local need = reagent.count * quantity
        -- (onTake is shared by every run and does not know the row, so the
        -- row's own list of makers is kept here.)
        local makers = nil
        local function took(maker, n)
            makers = makers or {}
            makers[#makers + 1] = maker
            if onTake then onTake(maker, n) end
        end
        local fromPath = made and made.Take(reagent.itemId, need, took) or 0
        local have = remaining[reagent.itemId] or 0
        local used = math.min(need - fromPath, have)
        local missing = need - fromPath - used
        remaining[reagent.itemId] = have - used
        local price = prices[reagent.itemId]
        local missingCost = Round((price or 0) * missing)
        local name, link, icon = Utils.GetItemInfo(reagent.itemId)
        rows[#rows + 1] = {
            itemId = reagent.itemId,
            name = name or reagent.name or "Unknown",
            icon = icon or QUESTION_MARK,
            link = link,
            need = need,
            have = have + fromPath,
            made = fromPath > 0 and fromPath or nil,
            madeBy = makers,
            missing = missing,
            price = price,
            estimatedCost = missingCost,
        }
        cost = cost + Round((price or 0) * need)
        pay = pay + missingCost
    end
    return rows, cost, pay
end

-- The icon of the item a recipe makes: the question mark while the item's
-- data has not arrived (then also true: the icon is still missing), nil for
-- a recipe that makes no item (an enchant). (Also the icon of an other
-- recipe in the Other recipes panel.)
function Stages.RunIcon(recipe)
    if not recipe.itemId then return nil end
    local _, _, icon = Utils.GetItemInfo(recipe.itemId)
    if icon then return icon end
    return QUESTION_MARK, true
end

-- The skill a craft stage has to bring the character to: its end, but never
-- beyond its recipe's grey point, where no craft of it helps.
local function RunEnd(stage, racialBonus)
    return math.max(stage.from, math.min(stage.to, stage.recipe.skillRange.gray + racialBonus))
end

-- Colour at the stage's start and the skills inside it where it changes.
-- Grey is no change inside a run: it is where a run ends at the latest.
local function Colors(recipe, from, to, racialBonus)
    local range = recipe.skillRange
    local color = Utils.GetSkillColor(from - racialBonus, range)
    local changes = {}
    for _, t in ipairs({
        { skill = range.yellow + racialBonus, color = "yellow" },
        { skill = range.green + racialBonus, color = "green" },
    }) do
        if t.skill > from and t.skill < to then
            changes[#changes + 1] = t
        end
    end
    return color, changes
end

-- How many crafts of a recipe it takes to bring the skill from `from` to
-- `to`, counted the way the planner counts a run: craft by craft, each craft
-- moving the skill by the recipe's skill-up chance at that skill. (The span
-- over the chance at the start would be wrong for every recipe that changes
-- colour on the way.) Returns the crafts, and the skill the recipe gets to
-- when it cannot reach `to`: it goes grey first, or it would take more than
-- MAX_RUN_CRAFTS.
local MAX_RUN_CRAFTS = 1000
local REACHED = 1e-6
local function CraftsOver(recipe, from, to, racialBonus)
    local range = recipe.skillRange
    if not range then return 1, nil end
    local greyAt = range.gray + racialBonus
    if greyAt < to - REACHED then
        return nil, math.max(from, greyAt)
    end
    local crafts, skill = 0, from
    -- While the recipe is orange every craft is one point: those crafts are
    -- counted in one go (the same number the loop below would give).
    local orangeUntil = math.min(to - REACHED, range.yellow + racialBonus)
    if range.yellow < range.gray and skill < orangeUntil then
        crafts = math.ceil(orangeUntil - skill)
        skill = skill + crafts
    end
    while skill < to - REACHED do
        local chance = Utils.GetSkillUpChance(skill - racialBonus, range)
        if chance <= 0 or crafts >= MAX_RUN_CRAFTS then
            return nil, skill
        end
        crafts = crafts + 1
        skill = Utils.SkillAfterCraft(skill, range, racialBonus)
    end
    return math.max(1, crafts), nil
end

-- The other recipes that could cover the stage, from the first fragment's
-- scored list, with what choosing each would mean for the stage: crafts and
-- cost over the stage's range, against what the stage costs the player. Both
-- sides are net of what the crafts sell for (saleValues by recipe id) and both
-- carry the margin when it is on, so like is compared with like.
-- An alternative with a reagent that has no price (priced = false) names
-- those reagents in unpricedNames.
-- One left out for a long cooldown carries leftOut (Cooldowns:Of).
-- An alternative that cannot bring the skill to the stage's end (RunEnd) has
-- covers = false and coversTo, the skill it gets to, and no projected figures
-- or differences: they would compare a part of the run with the whole.
local function Alternatives(stage, inventoryBefore, prices, stagePay, saleValues, margin, racialBonus, madePrices)
    local out = {}
    madePrices = madePrices or {}
    -- What a unit costs to get: its buy price, else what making it costs
    -- (the path's made prices); nil when neither.
    local function priceOf(itemId)
        local price = prices[itemId]
        if price ~= nil and price > 0 then return price end
        local made = madePrices[itemId]
        if made ~= nil and made > 0 then return made end
        return nil
    end
    local runEnd = RunEnd(stage, racialBonus)
    for _, alt in ipairs(stage.fragments[1].alternatives or {}) do
        if alt.recipe.id ~= stage.recipe.id then
            local crafts, reached = CraftsOver(alt.recipe, stage.from, runEnd, racialBonus)
            if crafts then crafts = WithMargin(crafts, margin) end
            -- Priced when every reagent has a price (to buy, or to make), or
            -- the stock before the stage covers it: for all the crafts over
            -- the run when they are known, else for one craft (as the
            -- planner's stock rule).
            local unpricedNames
            for _, reagent in ipairs(alt.recipe.reagents or {}) do
                if priceOf(reagent.itemId) == nil
                        and (inventoryBefore[reagent.itemId] or 0) < reagent.count * (crafts or 1) then
                    unpricedNames = unpricedNames or {}
                    unpricedNames[#unpricedNames + 1] = reagent.name or "?"
                end
            end
            local priced = unpricedNames == nil
            local fee = Stages.RecipeFee(alt.recipe)
            local saleEach = saleValues[alt.recipe.id] or 0
            local entry = {
                recipe = alt.recipe,
                score = alt.score,
                color = alt.color,
                expectedSkillups = alt.expectedSkillups,
                chance = Utils.GetSkillUpChance(stage.from - racialBonus, alt.recipe.skillRange),
                craftCost = alt.craftCost,
                fee = fee,
                priced = priced,
                saleEach = saleEach,
                covers = true,
                unavailable = alt.recipe._isUnavailable and true or false,
                leftOut = alt.leftOut,
                -- The reagents it needs bought at an old price ({ itemId, name })
                old = alt.old,
                -- The reagents with no price to buy or make them and not
                -- owned for its crafts, by name ("no auction price for ...").
                unpricedNames = unpricedNames,
            }
            if crafts then
                local reagentCost = 0
                for _, reagent in ipairs(alt.recipe.reagents or {}) do
                    local missing = math.max(0, reagent.count * crafts - (inventoryBefore[reagent.itemId] or 0))
                    reagentCost = reagentCost + Round((priceOf(reagent.itemId) or 0) * missing)
                end
                entry.projectedCrafts = crafts
                entry.projectedCost = reagentCost + fee
                entry.projectedSale = crafts * saleEach
                entry.projectedNet = entry.projectedCost - entry.projectedSale
                entry.craftsDelta = crafts - stage.quantity
                entry.costDelta = entry.projectedNet - (stagePay - stage.sale)
            else
                entry.covers = false
                entry.coversTo = math.floor(reached + REACHED)
            end
            out[#out + 1] = entry
        end
    end
    -- Usable ones first (then those left out for a long cooldown, then those
    -- that cannot be obtained); of those, the ones that cover the run, cheapest for
    -- the player first (one that rests on an old price after the others), then the ones that do not, furthest reach first.
    table.sort(out, function(a, b)
        if a.unavailable ~= b.unavailable then return not a.unavailable end
        if (a.leftOut ~= nil) ~= (b.leftOut ~= nil) then return a.leftOut == nil end
        if a.covers ~= b.covers then return a.covers end
        if not a.covers then
            if a.coversTo ~= b.coversTo then return a.coversTo > b.coversTo end
            return (a.recipe.name or "") < (b.recipe.name or "")
        end
        if a.priced ~= b.priced then return a.priced end
        if (a.old ~= nil) ~= (b.old ~= nil) then return a.old == nil end
        if a.projectedNet ~= b.projectedNet then return a.projectedNet < b.projectedNet end
        return (a.recipe.name or "") < (b.recipe.name or "")
    end)
    return out
end

-- Steps and gaps in skill order: each gap goes before the first step that
-- starts above it.
local function Entries(path)
    local entries = {}
    local gaps = path.gaps or {}
    local gi = 1
    for _, step in ipairs(path.steps or {}) do
        while gaps[gi] and gaps[gi].from < step.skillStart do
            entries[#entries + 1] = { gap = gaps[gi], to = gaps[gi].to }
            gi = gi + 1
        end
        entries[#entries + 1] = { step = step, to = step.skillEnd }
    end
    for i = gi, #gaps do
        entries[#entries + 1] = { gap = gaps[i], to = gaps[i].to }
    end
    return entries
end

-- Totals of a stage list (all stages, or the stages of one range):
--   cost / pay              market cost and what the player still pays (owned
--                           stock taken off), recipe fees included, expected
--                           quantities
--   sale / net              what the crafts sell for, and pay less that
--   marginCost / marginPay / marginSale / marginNet
--                           the same with the margin (nil when the margin is off)
--   columnPay / shownSale   as the window shows them (the stages' own
--                           quantities, margin included when on): the craft
--                           stages' reagent costs without recipe fees, and
--                           what their crafts sell for
--   fees, crafts
function Stages.Totals(stages)
    local t = { cost = 0, pay = 0, fees = 0, crafts = 0, sale = 0, columnPay = 0, shownSale = 0 }
    local margin = false
    local marginCost, marginPay = 0, 0
    for _, stage in ipairs(stages) do
        if stage.kind == "craft" then
            local feeInside = stage.feeIncluded and stage.fee or 0
            t.cost = t.cost + stage.baseCost + feeInside
            t.pay = t.pay + stage.basePay + feeInside
            t.fees = t.fees + feeInside
            t.crafts = t.crafts + stage.quantity
            t.sale = t.sale + (stage.baseSale or 0)
            t.columnPay = t.columnPay + stage.outOfPocketCost - feeInside
            t.shownSale = t.shownSale + (stage.sale or 0)
            marginCost = marginCost + stage.cost
            marginPay = marginPay + stage.outOfPocketCost
            if stage.quantity ~= stage.baseQuantity or stage.margin then margin = true end
        elseif stage.kind == "learn" then
            t.cost = t.cost + stage.fee
            t.pay = t.pay + stage.fee
            t.fees = t.fees + stage.fee
            marginCost = marginCost + stage.fee
            marginPay = marginPay + stage.fee
        end
    end
    t.net = t.pay - t.sale
    if margin then
        t.marginCost, t.marginPay = marginCost, marginPay
        t.marginSale = t.shownSale
        t.marginNet = marginPay - t.shownSale
    end
    return t
end

-- What the shopping list is computed from: one entry per craft stage, with
-- the stage's quantity (margin included).
function Stages.ShoppingSteps(stages)
    local steps = {}
    for _, stage in ipairs(stages) do
        if stage.kind == "craft" then
            steps[#steps + 1] = { recipe = stage.recipe, quantity = stage.quantity, skillStart = stage.from }
        end
    end
    return steps
end

-- Build the stage list of a path.
-- opts:
--   actualSkill    the character's real skill (default path.actualSkill); nil = nothing is done
--   liveCap        the cap the character works under; nil = no rank steps
--   includeLearn   add learn steps and move recipe fees into them
--   marginPercent  nil / 0 = off
--   inventory      owned counts { [itemId] = n } (default none)
--   prices         { [itemId] = copper } (default path.prices)
--   madePrices     { [itemId] = copper } what a reagent without a buy price
--                  costs to make (default path.madePrices; see Pathfinder)
--   racialBonus    default path.racialBonus
--   milestones     the profession's caps (default path.milestones)
--   pins           pin list, to mark pinned stages
--   sale           { [recipeId] = copper } what one craft sells for (default
--                  path.sale.values; none: nothing is counted as sold)
-- Returns stages, summary (Stages.Totals of all stages plus currentIndex).
-- A craft stage carries, among others, `icon` (the crafted item's icon, see
-- Stages.RunIcon; `iconMissing` = true while it is the question mark because the
-- item's data has not arrived) and `materials` (the Materials rows of its shown quantity, each
-- with `madeBy`: the earlier craft stages that supplied part of it).
function Stages.Build(path, opts)
    opts = opts or {}
    local prices = opts.prices or path.prices or {}
    local madePrices = opts.madePrices or path.madePrices or {}
    local racialBonus = opts.racialBonus or path.racialBonus or 0
    local milestones = opts.milestones or path.milestones or {}
    local actual = opts.actualSkill
    if actual == nil then actual = path.actualSkill end
    local target = path.targetSkill or 0
    local margin = opts.marginPercent
    if margin and margin <= 0 then margin = nil end
    local saleValues = opts.sale or (path.sale and path.sale.values) or {}

    -- Caps still to train, in order.
    local caps = {}
    if opts.liveCap then
        for _, cap in ipairs(milestones) do
            if cap >= opts.liveCap and cap < target then
                caps[#caps + 1] = cap
            end
        end
    end
    local capIndex = 1

    local stages = {}
    local current = nil          -- the craft stage being merged into
    local learnAdded = {}        -- [recipeId] = true once its learn step exists
    local firstUse = {}          -- [recipeId] = true once a craft stage used it

    local function close()
        current = nil
    end

    for _, entry in ipairs(Entries(path)) do
        -- A rank step goes before the first entry that ends above a cap.
        while caps[capIndex] and entry.to > caps[capIndex] do
            close()
            local cap = caps[capIndex]
            stages[#stages + 1] = { kind = "rank", cap = cap, at = cap, from = cap, to = cap,
                                    fromDisplay = cap, toDisplay = cap }
            capIndex = capIndex + 1
        end

        if entry.gap then
            close()
            local gap = entry.gap
            local alternatives, patterns, leftOut = GapAlternatives(gap, racialBonus)
            stages[#stages + 1] = { kind = "gap", from = gap.from, to = gap.to, reason = gap.reason,
                                    items = gap.items, alternatives = alternatives,
                                    patterns = patterns, leftOut = leftOut,
                                    fromDisplay = math.floor(gap.from), toDisplay = math.floor(gap.to) }
        else
            local step = entry.step
            local recipe = step.recipe
            local sameRun = current and current.recipe.id == recipe.id
                and (current.bridge or false) == (step.bridge or false)
            if sameRun then
                current.fragments[#current.fragments + 1] = step
                current.baseQuantity = current.baseQuantity + step.quantity
                current.to = step.skillEnd
                current.toDisplay = math.floor(step.skillEnd)
            else
                close()
                local fee = 0
                if not firstUse[recipe.id] then
                    firstUse[recipe.id] = true
                    fee = Stages.RecipeFee(recipe)
                end
                if opts.includeLearn and not recipe.learned and not learnAdded[recipe.id] then
                    learnAdded[recipe.id] = true
                    local info = recipe._sourceInfo
                    stages[#stages + 1] = {
                        kind = "learn", recipe = recipe, sourceInfo = info, fee = fee,
                        currency = info and info.currency or nil,
                        at = math.floor(step.skillStart), from = step.skillStart, to = step.skillStart,
                        fromDisplay = math.floor(step.skillStart), toDisplay = math.floor(step.skillStart),
                    }
                end
                local icon, iconMissing = Stages.RunIcon(recipe)
                current = {
                    kind = "craft", recipe = recipe, bridge = step.bridge and true or nil,
                    icon = icon, iconMissing = iconMissing,
                    fragments = { step }, baseQuantity = step.quantity,
                    from = step.skillStart, to = step.skillEnd,
                    fromDisplay = math.floor(step.skillStart), toDisplay = math.floor(step.skillEnd),
                    fee = fee, feeIncluded = (fee > 0 and not opts.includeLearn) or nil,
                }
                stages[#stages + 1] = current
            end
        end
    end

    -- Quantities, reagents and costs. Two passes over the owned stock: one
    -- with the expected quantities (the totals the path reports) and, when
    -- the margin is on, one with the margin (what the window shows).
    local remainingBase, remainingShown = {}, {}
    for itemId, count in pairs(opts.inventory or {}) do
        remainingBase[itemId] = count
        remainingShown[itemId] = count
    end
    -- What each run makes is there for the later runs, before any owned
    -- stock (ruling P118). The crafts used that way are not sold: the run
    -- that made them sells that many fewer (usedLater says how many).
    local madeBase, madeShown = Utils.MadePool(), Utils.MadePool()
    local function usedBase(maker, n)
        maker.baseSale = maker.baseSale - n * maker.saleEach
    end
    local function usedShown(maker, n)
        maker.sale = maker.sale - n * maker.saleEach
        maker.usedLater = (maker.usedLater or 0) + n
    end
    for index, stage in ipairs(stages) do
        stage.index = index
        -- A key for the stage within this stage list (it contains the start
        -- skill, so it moves when the skill does; the window keys opened rows
        -- by the run's recipe instead)
        stage.key = stage.kind .. ":" .. tostring(stage.recipe and stage.recipe.id or stage.cap or "") .. ":"
            .. tostring(stage.fromDisplay)
        if stage.kind == "craft" then
            local feeInside = stage.feeIncluded and stage.fee or 0
            local before = {}
            for itemId, count in pairs(remainingShown) do before[itemId] = count end
            -- An alternative may use what earlier runs made as well.
            local counted = {}
            for _, alt in ipairs(stage.fragments[1].alternatives or {}) do
                for _, reagent in ipairs(alt.recipe.reagents or {}) do
                    local itemId = reagent.itemId
                    if not counted[itemId] then
                        counted[itemId] = true
                        local left = madeShown.Left(itemId)
                        if left > 0 then before[itemId] = (before[itemId] or 0) + left end
                    end
                end
            end

            local _, baseCost, basePay = Materials(stage.recipe, stage.baseQuantity, remainingBase, prices,
                madeBase, usedBase)
            stage.baseCost, stage.basePay = baseCost, basePay
            stage.quantity = WithMargin(stage.baseQuantity, margin)
            stage.margin = margin and true or nil
            local rows, cost, pay = Materials(stage.recipe, stage.quantity, remainingShown, prices,
                madeShown, usedShown)
            stage.materials = rows
            stage.cost = cost + feeInside
            stage.outOfPocketCost = pay + feeInside
            stage.saleEach = saleValues[stage.recipe.id] or 0
            stage.baseSale = stage.baseQuantity * stage.saleEach
            stage.sale = stage.quantity * stage.saleEach
            madeBase.Add(stage.recipe.itemId, stage.baseQuantity, stage)
            madeShown.Add(stage.recipe.itemId, stage.quantity, stage)
            stage.color, stage.colorChanges = Colors(stage.recipe, stage.from, stage.to, racialBonus)
            stage.pinnedAt = LazyProf.Pins.Within(opts.pins, stage.recipe.id, stage.from, stage.to)
            stage.pinned = stage.pinnedAt and true or nil
            stage.alternatives = Alternatives(stage, before, prices,
                stage.outOfPocketCost + (stage.feeIncluded and 0 or stage.fee), saleValues, margin, racialBonus,
                madePrices)
        end
    end

    -- Done marks, last to first (a learn or rank step is done when the stage
    -- after it is), then the current stage: the first one not done.
    for i = #stages, 1, -1 do
        local stage = stages[i]
        if stage.kind == "craft" or stage.kind == "gap" then
            local stageEnd = stage.kind == "craft" and RunEnd(stage, racialBonus) or stage.to
            stage.done = (actual ~= nil and actual >= stageEnd) or false
        else
            stage.done = (stages[i + 1] ~= nil and stages[i + 1].done) or false
        end
    end
    local summary = Stages.Totals(stages)
    for i, stage in ipairs(stages) do
        if not stage.done then
            stage.current = true
            summary.currentIndex = i
            break
        end
    end
    return stages, summary
end
