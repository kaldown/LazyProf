-- Modules/Profit/OrderView.lua
-- The shopping order as data: the sums of all its recipes, a row and a table of materials
-- for each recipe, and one total to buy for everything together. Pure: no game function, no judgement, nothing
-- kept between calls and nothing written; the order, the state and `ctx` are not changed.
-- LazyProf.ProfitPlan does the sums, LazyProf.ProfitView draws the boxes and the tables, so
-- the order and the Profit tab say the same. The max prices are those of the plans saved
-- with the recipes: neither prices nor the wanted profit of now move them.
--
--   OV.Build(order, state, ctx) -> data
--       order   as ProfitOrder:Get gives it; state as Profit:TabState gives it, of any kind
--       ctx     what V.Totals and V.Materials take (priceOf with its three values, stock, breakdown, scan,
--               houseKey, nameOf, icon, loading, onWay, onPrice), and
--                 recipeOf(id) -> the game's recipe as the saved book has it | nil, also for
--                               the makers of reagents: nil for one he does not know; false
--                               and the profession's name for one whose book cannot be read
--                               now (for an "ok" state V.RecipeReader's). nil instead of a function: no
--                               book could be read, so nothing is said about any recipe
--                 skill, profession, profKey, patternName   as V.LearnLines takes them
--                 onCount(id, n), onRemove(id), onWay(itemId, way, recipe id),
--                 onUpdate(id, plan, mode): take this plan, whose max prices are of now
--               stock, breakdown, scan, nameOf default to the state's. A state that is not
--               "ok" has none of them, so there the caller hands them over; without
--                 stock       nothing is owned: every unit counts as to buy
--                 nameOf      items are called "item <id>"
--                 breakdown   "Have" does not say where the units are
--                 scan        "no scan" stands over the prices, none is marked as older
--               loading, recipeName: worked out here when absent.
--       data  = { count = 0, empty = text } for an order without recipes, else
--         count         recipes with crafts left. Those alone are in the figures: a finished one
--                       (n = 0) is in no sum, note or table, takes nothing from the stock and
--                       sets no max price
--         finished      a text, when every recipe is finished: then there is nothing below but
--                       `picks`, and `materials` is empty
--         cost          for CreateSumBoxes (V.Boxes). With a recipe added in auction mode or to
--                       disenchant the first box reads "Sells for", in blue, with "unsold"
--                       under the profit (what vendors pay for the whole items); when all are
--                       to be disenchanted "on average" under the sale and no "unsold".
--                       "-" in all three when one recipe has no cost or no sale. Under the
--                       cost what it takes to learn what `picks` says is to be learned first,
--                       each recipe once: "plus learning 3g 20s", without an amount when one of
--                       them has no known gold cost; none when all their patterns are owned.
--                       It is in no sum. Under the profit, with more than one recipe, what
--                       those with a `loss` lose together: "1 recipe loses 30g 84s 80c".
--         picks         a `picked` row for each recipe, in the order's order. A finished one has
--                       recipeId, itemId, text, color, icon, made = { text = "All 50 made",
--                       done = true } and action alone. The others: { made = { text =
--                       "12 of 50 made" } (of those made and left together) | nil before the first
--                       craft was counted, recipeId, itemId, text, color (V.UNLEARNED
--                       for a recipe he has not learned), icon, tag =
--                       "Auction" | "Disenchant" | nil, info = "Each: cost 73s 50c, AH price
--                       1g 44s", for one item (added for a vendor: "vendor pays ..."; both when
--                       it was added at auction and a vendor pays more; to disenchant:
--                       "disenchants for ...") | nil without a sale, learn = {
--                       { text = "Learn first: ...", itemId, loading as in V.LearnLines }, ... }
--                       | nil: how to get the recipe, and each maker that has crafts left to
--                       do for it, that he has not learned (also under a recipe he knows; not
--                       where the stock or what an earlier recipe leaves over is enough). Of
--                       several ways the one the note under the cost counts, loss = { text =
--                       "Loses 30g 84s 80c at today's prices, even if it sells. Blue Dragonscale
--                       costs 34s 79c, your max price is 9s 42c.", tooltip = lines } | nil: whole
--                       batches of this recipe alone sell for less than all their materials cost
--                       now, owned ones too ("sold to a vendor": added at auction, no listing
--                       counts; "on average": to disenchant; "at the last known prices": one that
--                       counts is not of today, a listing or a material it disenchants into
--                       among them); the
--                       material is the one furthest above the max price saved with this recipe,
--                       times its units ("(your own price)" after one he typed); never beside a
--                       sub. sub = why it has
--                       no cost | nil, stepper = { value,
--                       step (its whole batch), onChange(n) }, action = Remove,
--                       update = { text = "Update max prices", tooltip = lines (every max price
--                       of this recipe that changes, new and old), onClick } | nil: only where
--                       pressing it changes something and the recipe leaves the Min profit of
--                       now, sold the way it was added }
--         materials     [i] = of the i-th pick { titles, rows }: what it is made of, for one
--                       craft and for all that are left (V.MaterialTitles, V.Materials); nil
--                       for a finished one
--         total         { titles, titlesSorted, rows }: the one table of what the whole order
--                       needs, has and leaves to do (V.TotalTitles, V.Totals)
--         sum           P.Sum over the whole order
--   OV.MerchantRows(order, ctx) -> { { itemId, name, toBuy }, ... }
--       what the order still has to buy and a vendor's price counts for, in the order the
--       recipes need it; not what costs more than its max price in the order, nor for a
--       recipe that is finished, not known any more or changed since it was added. ctx =
--       { priceOf, stock, nameOf, recipeOf }: no state, no judgement; without them as above
--       (no recipeOf: nothing is known of the recipes, all count as saved).
--
-- What a recipe sells for is read from its judged row, by the mode it was added in and not
-- by the one the Profit tab shows: `data` is the same whichever of the three the state was
-- judged in. That the row itself has no figures (nobody buys it the
-- way the tab sells, too few of a reagent for a whole batch) does not matter here: the sum
-- over the saved plans finds what lacks a price or is short. No row, nobody who pays, or a
-- saved plan that no longer fits the game's recipes, or cannot be checked against them: no
-- sale, so no sums; the recipe's number, its reagents and its max prices still show.
local ADDON_NAME, LazyProf = ...

local OV = {}
LazyProf.ProfitOrderView = OV

local GOLD = { 1, 0.82, 0 }
local LOSS_TIP = "Materials you own count at their price too, not as free: "
    .. "together the materials cost more than this sells for."
local EMPTY = "Nothing here yet. Add a recipe on the Profit tab."
local TAGS = { auction = "Auction", disenchant = "Disenchant" }
local FINISHED = "Everything in this order is made."
local CHANGED = "recipe changed"
local GREY = { 0.7, 0.7, 0.7 }

local function RowsById(state)
    local byId = {}
    for _, row in ipairs(state.kind == "ok" and state.result and state.result.rows or {}) do
        byId[row.recipe.id] = row
    end
    return byId
end

-- What one craft of a judged row sells for the way `pick` was added, else nil and why not. Its
-- `listing`: the auction price that counts, nil where the vendor's does; its `outcomes`: the
-- materials it is disenchanted into (as in row.disenchant), nil when it is sold whole.
-- (An auction side that does not count, for want of a listing or by its age, is the
-- vendor's price. The two reasons are told apart only in a tab that sells at auction, so
-- both read the same here.)
local function SaleNow(pick, row, ctx)
    local reason = row.reason
    if reason and reason.kind == "odd" then
        return nil, LazyProf.ProfitReport.ReasonText(reason, { names = ctx.nameOf })
    end
    local auction = row.auction
    if not auction then return nil, "loading" end
    if pick.mode == "disenchant" then
        local side = row.disenchant or { S = 0, why = "unknown" }
        if side.S > 0 then return { S = side.S, vendorS = row.vendorS, outcomes = side.outcomes } end
        local why = side.missing or { kind = "noDisenchant", why = side.why, itemId = row.recipe.output }
        return nil, LazyProf.ProfitView.WhyNoCost(why, nil, ctx)[1].text
    end
    local S = pick.mode == "auction" and auction.S or row.vendorS
    if S > 0 then
        return { S = S, vendorS = row.vendorS, listing = pick.mode == "auction" and auction.info or nil }
    end
    if pick.mode == "auction" and (auction.note == "no auction price" or auction.note == "too old") then
        return nil, "no price for " .. ctx.nameOf(row.recipe.output)
    end
    return nil, "sells to no vendor"
end

-- The sale of a recipe of the order, as SaleNow gives it, while its saved plan still fits.
local function SaleOf(pick, row, state, ctx)
    if not ctx.recipeOf then return nil end   -- no book to ask: the state says why
    local recipe = ctx.recipeOf(pick.id)
    if recipe == nil or (recipe and state.kind == "ok" and not row) then return nil, "recipe not known" end
    -- Is the plan saved with it still made for what the game says it takes?
    local fits, misfit, owner = LazyProf.ProfitPlan.Fits(pick.plan, recipe, ctx.recipeOf)
    if misfit == "unread" then return nil, "open " .. owner .. " once to check this recipe" end
    if not fits then return nil, CHANGED end
    if not row then return nil end   -- nothing is judged: the state says why
    return SaleNow(pick, row, ctx)
end

-- Of `missing`, what this plan gets from outside with these ways.
local function MissingOf(plan, ways, missing)
    if #missing == 0 then return missing end
    local P, outside, out = LazyProf.ProfitPlan, {}, {}
    local function Go(node)
        if P.Way(node, ways) ~= "make" then
            outside[node.item] = true
        else
            for _, part in ipairs(node.make.parts) do Go(part) end
        end
    end
    for _, node in ipairs(plan.nodes) do Go(node) end
    for _, itemId in ipairs(missing) do
        if outside[itemId] then out[#out + 1] = itemId end
    end
    return out
end

-- Why a recipe of the order has no cost, in one line; nil when it has one.
-- `noSale`: why it has no sale. `before`: the recipes above it, which take from the stock
-- first.
local function Trouble(pick, noSale, before, sum, ways, ctx)
    if noSale then return noSale end
    local V = LazyProf.ProfitView
    local why = V.WhyNoCost(nil, MissingOf(pick.plan, ways, sum.missing), ctx)[1]
    if why then return why.text end
    if #sum.short > 0 then
        local text, most = V.LimitNote(pick.plan, ways, ctx.stock, pick.n, ctx.nameOf, before)
        if text and most < pick.n then return text end
    end
end

local function White(text) return "|cffffffff" .. text .. "|r" end

-- What one item of this recipe costs to make, the way the order makes it and at the prices
-- of now, and what it sells for. nil when it has no sale.
local function EachText(pick, row, sale, ways, ctx)
    if not (row and sale) then return nil end
    local V, Money = LazyProf.ProfitView, LazyProf.ProfitReport.Money
    local alone = { plan = pick.plan, n = pick.n, sale = { S = 0, vendorS = 0 } }
    local sum = LazyProf.ProfitPlan.Sum({ alone }, ways, ctx.stock, ctx.priceOf)
    local yield = math.max(1, row.recipe.qmin or 1)
    local cost = sum.cost and #sum.short == 0 and Money(math.ceil(sum.cost / (pick.n * yield))) or "-"
    local parts = { "cost " .. White(cost) }
    if pick.mode == "disenchant" then
        return "Each: " .. parts[1] .. ", disenchants for " .. White(Money(math.floor(sale.S / yield)))
    end
    local listing, counts = V.Listing(row)
    if pick.mode == "auction" then parts[2] = "AH price " .. White(listing and Money(listing) or "-") end
    if not (pick.mode == "auction" and counts) then
        parts[#parts + 1] = "vendor pays " .. White(Money(math.floor(sale.vendorS / yield)))
    end
    return "Each: " .. table.concat(parts, ", ")
end

-- Of what this recipe buys, the one material that costs him the most above the max price
-- saved with it, in words; nil when none is above. sum: P.Sum of whole batches of the recipe
-- alone, where the units bought are those used.
local function WorstMaterial(alone, sum, ctx)
    local Money = LazyProf.ProfitReport.Money
    local maxes, most, text = LazyProf.ProfitPlan.Maxes({ alone }), 0, nil
    for _, itemId in ipairs(sum.order) do
        local max = maxes[itemId] and maxes[itemId].max
        local price, _, now = ctx.priceOf(itemId)
        local over = max and price and (price - max) * sum.items[itemId].buy or 0
        if over > most then
            most = over
            text = ("%s costs %s%s, your max price is %s."):format(ctx.nameOf(itemId), Money(price),
                now and now.info and now.info.yours and " (your own price)" or "", Money(max))
        end
    end
    return text
end

-- Whether every auction price that counts in `sum` (of one recipe alone, without stock) is
-- of today; a price whose day nobody noted is not, one he typed is. sale: as SaleNow gives it.
local function AllOfToday(sum, sale, ctx)
    if sale.listing and sale.listing.ageDays ~= 0 then return false end
    for _, outcome in ipairs(sale.outcomes or {}) do
        if outcome.info.ageDays ~= 0 then return false end
    end
    for itemId, item in pairs(sum.items) do
        if item.buy > 0 then
            local _, kind, now = ctx.priceOf(itemId)
            if kind == "market" and now and now.info and now.info.ageDays ~= 0 then return false end
        end
    end
    return true
end

-- A recipe that loses money: judged alone, every unit used at its price of now, owned ones
-- too. (When one number of crafts loses, every number does.) -> what to say, copper lost |
-- nil. sale: as SaleOf gives it.
local function LossOf(pick, sale, ways, ctx)
    local P, V = LazyProf.ProfitPlan, LazyProf.ProfitView
    local function Alone(n) return { plan = pick.plan, n = n, ways = ways, sale = sale } end
    local function SumOf(alone) return P.Sum({ alone }, nil, nil, ctx.priceOf) end
    local sum = SumOf(Alone(pick.n))
    if not sum.profit or sum.profit >= 0 then return nil end
    local whole = Alone(P.Batch(pick.plan, ways))
    local batch = SumOf(whole)
    local when = AllOfToday(batch, sale, ctx) and " at today's prices" or " at the last known prices"
    local how = ""
    if pick.mode == "auction" then
        how = sale.listing and ", even if it sells" or ", sold to a vendor"
    elseif sale.outcomes then
        how = ", on average"
    end
    local why = WorstMaterial(whole, batch, ctx)
    local tooltip = { { text = LOSS_TIP } }
    local cut = " after the auction house's " .. V.CutPercent() .. "% cut."
    if sale.listing then   -- it can lose though it is listed above its cost
        tooltip[2] = { text = "The sale counts" .. cut }
    elseif sale.outcomes then
        tooltip[2] = { text = "The materials it disenchants into count" .. cut }
        for _, outcome in ipairs(sale.outcomes) do
            if outcome.info.yours then
                tooltip[#tooltip + 1] = { text = "Counts your own price for " .. ctx.nameOf(outcome.itemId) .. "." }
            end
        end
    end
    return { text = "Loses " .. LazyProf.ProfitReport.Money(-sum.profit) .. when .. how .. "."
        .. (why and " " .. why or ""), tooltip = tooltip }, -sum.profit
end

-- What changes for the player when `plan` takes the place of the pick's own: a line for each
-- max price the ways in use show, for each reagent that can no longer be got the way it is,
-- and for each way of getting one offered only now.
local function Changes(pick, plan, ways, ctx)
    local P, Money = LazyProf.ProfitPlan, LazyProf.ProfitReport.Money
    local kept = P.KeptWays(pick.plan, plan, ways)
    local function Of(p, own)
        local picks = { { plan = p, n = 1, ways = own } }
        return P.Maxes(picks), P.Walk(picks, nil, nil).order
    end
    local new, items = Of(plan, kept)
    local old, before = Of(pick.plan, ways)
    local lines, seen = {}, {}
    local function Compare(list)
        for _, itemId in ipairs(list) do
            local now, was = new[itemId] and new[itemId].max, old[itemId] and old[itemId].max
            if not seen[itemId] and now ~= was then
                lines[#lines + 1] = { text = ("%s: %s (%s)"):format(ctx.nameOf(itemId),
                    now and Money(now) or "no max price", was and "was " .. Money(was) or "had none") }
            end
            seen[itemId] = true
        end
    end
    Compare(items)
    Compare(before)
    local had = {}
    for _, node in ipairs(pick.plan.nodes) do had[node.item] = node end
    for _, node in ipairs(plan.nodes) do
        local was = had[node.item]
        local offered, moves = was and was.offer or {}, (was and P.Way(was, ways) or "") .. " " .. P.Way(node, kept)
        local function Say(text) lines[#lines + 1] = { text = ctx.nameOf(node.item) .. text } end
        if moves == "make buy" then
            Say(": bought from now on, not made")
        elseif moves == "buy make" then
            Say(": made from now on, not bought")
        else
            if node.offer.buy and not offered.buy then Say(": can be bought now") end
            if node.offer.make and not offered.make then Say(": can be made now") end
        end
    end
    return lines
end

-- The button that takes new max prices for a recipe; nil, and why, when there are none to
-- take. (The max prices of a recipe under Min profit would ask for prices nobody sells at.)
local function UpdateOf(pick, row, changed, ways, state, ctx)
    local minLeave = state.head and state.head.minLeave or 0
    local sold = row and LazyProf.ProfitEngine.SoldAs(row, pick.mode, minLeave)
    if not sold then return nil, "none" end
    if sold.group ~= "earns" then return nil, "under" end
    local plan = LazyProf.ProfitPlan.Build(sold, ctx.stock)
    if not (plan and plan.can) then return nil, "none" end
    local lines = Changes(pick, plan, ways, ctx)
    if #lines == 0 and not changed then return nil end
    table.insert(lines, 1, { text = "Max prices of this recipe at the prices known now and your Min profit of "
        .. LazyProf.ProfitReport.Money(minLeave) .. ":" })
    lines[#lines + 1] = { text = "It does not fetch new prices.", r = GREY[1], g = GREY[2], b = GREY[3] }
    return { text = "Update max prices", tooltip = lines,
        onClick = function() if ctx.onUpdate then ctx.onUpdate(pick.id, plan, pick.mode) end end }
end

-- What a recipe the game changed says, with `why` there is nothing to take for it.
-- (row.reason speaks of the way the Profit tab sells: where that brings nothing, what else is
-- wrong stands in costsReason.)
local function ChangedText(update, why, pick, row, ctx)
    if update then return CHANGED .. ": update max prices" end
    if why == "under" then return CHANGED .. ", and under your Min profit now" end
    local reason
    if row then
        local sale, noSale = SaleNow(pick, row, ctx)
        local wrong = row.reason
        if sale and row.S == 0 and wrong.kind ~= "loading" then wrong = row.costsReason end
        local cost = sale and LazyProf.ProfitView.WhyNoCost(wrong, nil, ctx)[1]
        reason = noSale or cost and cost.text
    end
    return CHANGED .. (reason and "; " .. reason or ": no new max prices now")
end

-- The recipes the i-th of the order needs that he has not learned: itself, then the makers
-- its ways use, as far as it has crafts of them left to do (crafts: P.Sum's). One the game
-- does not have any more needs nothing.
local function ToLearn(i, pick, ways, crafts, recipeOf)
    local recipe = recipeOf and recipeOf(pick.id)
    if recipe == nil then return {} end
    local list = { recipe and recipe.toLearn and recipe or nil }
    for _, maker in ipairs(LazyProf.ProfitPlan.ToLearn(pick.plan, ways, recipeOf)) do
        if crafts[maker.id] and crafts[maker.id][i] then list[#list + 1] = maker end
    end
    return list
end

-- "Learn first: ..." for each of them; nil without any. (One nothing can be told of has none.)
local function LearnTexts(pick, list, ctx)
    local out = {}
    for _, recipe in ipairs(list) do
        local lines = LazyProf.ProfitView.LearnLines(recipe, ctx)
        if lines then
            local maker = recipe.id ~= pick.id and (recipe.name or "recipe " .. recipe.id) .. ", " or ""
            lines[1].text = "Learn first: " .. maker .. lines[1].text
            out[#out + 1] = lines[1]
        end
    end
    return #out > 0 and out or nil
end

-- What learning all of `lists` costs, each recipe once, as V.Boxes takes it.
local function LearnCost(lists)
    local gold, known, seen = 0, true, {}
    for _, list in ipairs(lists) do
        for _, recipe in ipairs(list) do
            if not seen[recipe.id] then
                seen[recipe.id] = true
                -- (Asked of stock and price addons: an error is an answer not known.)
                local ok, cost = pcall(function() return LazyProf.ProfitUnlearned.Gold(recipe.toLearn.Facts()) end)
                if ok and cost then gold = gold + cost else known = false end
            end
        end
    end
    if not known then return {} end
    return gold > 0 and { gold = gold } or nil
end

local function NameReader(ctx, head)
    return ctx.nameOf or head and head.names or function(itemId) return "item " .. itemId end
end

-- `ctx` with what is left out taken from the state and the order.
local function Filled(ctx, order, state, byId)
    local head, names, rows = state.head or {}, {}, {}
    for _, pick in ipairs(order.picks) do
        local recipe = ctx.recipeOf and ctx.recipeOf(pick.id)
        names[pick.id] = recipe and recipe.name or pick.name
        rows[#rows + 1] = byId[pick.id]
    end
    return setmetatable({
        profKey = ctx.profKey or state.profKey, cheapest = true,
        stock = ctx.stock or state.stock, breakdown = ctx.breakdown or state.breakdown,
        scan = ctx.scan or head.scan, nameOf = NameReader(ctx, head),
        loading = ctx.loading or LazyProf.ProfitView.LoadingReader(state, rows, ctx.priceOf),
        recipeName = ctx.recipeName or function(id) return names[id] or "recipe " .. id end,
    }, { __index = ctx })
end

-- The recipes of an order with crafts left to do.
local function WithCraftsLeft(order)
    local left = {}
    for _, pick in ipairs(order.picks) do
        if pick.n > 0 then left[#left + 1] = pick end
    end
    return left
end

-- What was counted of a recipe, in words; nil before its first craft.
local function MadeText(pick)
    local made = pick.made or 0
    if pick.n == 0 then return { text = "All " .. made .. " made", done = true } end
    return made > 0 and { text = made .. " of " .. made + pick.n .. " made" } or nil
end

function OV.Build(order, state, ctx)
    if #order.picks == 0 then return { count = 0, empty = EMPTY } end

    local P, V = LazyProf.ProfitPlan, LazyProf.ProfitView
    local byId = RowsById(state)
    ctx = Filled(ctx, order, state, byId)

    -- (summed, noSale, before, toLearn and all of `sum` go by the place in `left`.)
    local left = WithCraftsLeft(order)
    local count = #left
    local summed, noSale, crafts, sold = {}, {}, 0, {}   -- sold: how many recipes, by mode
    for i, pick in ipairs(left) do
        summed[i] = { plan = pick.plan, n = pick.n, ways = P.WaysOf(pick, order.ways) }
        summed[i].sale, noSale[i] = SaleOf(pick, byId[pick.id], state, ctx)
        crafts, sold[pick.mode] = crafts + pick.n, (sold[pick.mode] or 0) + 1
    end
    local sum = P.Sum(summed, nil, ctx.stock, ctx.priceOf)

    local before, toLearn = {}, {}
    local losing = { count = 0, copper = 0 }
    -- What the row of the i-th recipe with crafts left says besides its name.
    local function Fill(row, i)
        local pick, ways, id = left[i], summed[i].ways, row.recipeId
        toLearn[i] = ToLearn(i, pick, ways, sum.crafts, ctx.recipeOf)
        row.tag = TAGS[pick.mode]
        row.info = EachText(pick, byId[id], summed[i].sale, ways, ctx)
        row.learn = LearnTexts(pick, toLearn[i], ctx)
        row.sub = Trouble(pick, noSale[i], before, sum, ways, ctx)
        row.stepper = { value = pick.n, step = P.Batch(pick.plan, ways),
            onChange = function(n) if ctx.onCount then ctx.onCount(id, n) end end }
        local changed = noSale[i] == CHANGED
        if summed[i].sale or changed then
            local why
            row.update, why = UpdateOf(pick, byId[id], changed, ways, state, ctx)
            if changed then row.sub = ChangedText(row.update, why, pick, byId[id], ctx) end
        end
        -- (Where something is wrong the orange line says so, and no figure is sure.)
        if summed[i].sale and not row.sub then
            local loss, lost = LossOf(pick, summed[i].sale, ways, ctx)
            if loss then
                row.loss = loss
                losing.count, losing.copper = losing.count + 1, losing.copper + lost
            end
        end
        before[i] = summed[i]
    end

    local picks, materials, i = {}, {}, 0
    for place, pick in ipairs(order.picks) do
        local id, output = pick.id, type(pick.plan.out) == "number" and pick.plan.out or nil
        local recipe = ctx.recipeOf and ctx.recipeOf(id)
        picks[place] = {
            kind = "picked", recipeId = id, itemId = output, text = ctx.recipeName(id),
            color = recipe and recipe.toLearn and V.UNLEARNED or GOLD,
            icon = output and ctx.icon and ctx.icon(output) or nil,
            made = MadeText(pick),
            action = { text = "Remove", onClick = function() if ctx.onRemove then ctx.onRemove(id) end end },
        }
        if pick.n > 0 then
            i = i + 1
            Fill(picks[place], i)
            materials[place] = { titles = V.MaterialTitles(pick.n), rows = V.Materials(summed[i], nil, ctx) }
        end
    end
    if count == 0 then return { count = 0, finished = FINISHED, picks = picks, materials = materials } end

    -- (One that may not bring what is said makes the whole sum potential; "unsold" says
    -- something as long as one is sold whole.)
    local mode = sold.disenchant == count and "disenchant" or (sold.auction or sold.disenchant) and "auction" or "vendor"
    local totalTitles, totalSorted = V.TotalTitles(ctx.scan)
    return {
        materials = materials,
        total = { titles = totalTitles, titlesSorted = totalSorted, rows = V.Totals(summed, nil, sum, ctx) },
        count = count, picks = picks, sum = sum,
        cost = V.Boxes(sum, mode, mode ~= "vendor" and "Sells for" or nil,
            crafts * (state.head and state.head.minLeave or 0), true, nil, LearnCost(toLearn),
            count > 1 and losing.count > 0 and losing or nil),
    }
end

-- Does the game still make this recipe as saved, as far as the books can say?
local function StillMade(pick, recipeOf)
    if not recipeOf then return true end
    local recipe = recipeOf(pick.id)
    if recipe == nil then return false end
    local fits, why = LazyProf.ProfitPlan.Fits(pick.plan, recipe, recipeOf)
    return fits or why == "unread"
end

function OV.MerchantRows(order, ctx)
    local P, out, nameOf = LazyProf.ProfitPlan, {}, NameReader(ctx)
    local left, picks = WithCraftsLeft(order), {}   -- (each with its own ways)
    for _, pick in ipairs(left) do
        if StillMade(pick, ctx.recipeOf) then picks[#picks + 1] = pick end
    end
    -- (The max prices are those the table shows: of all recipes with crafts left.)
    local walk, maxes = P.Walk(picks, order.ways, ctx.stock), P.Maxes(left, order.ways)
    for _, itemId in ipairs(walk.order) do
        local toBuy = walk.items[itemId].buy
        if toBuy > 0 then
            local price, kind = ctx.priceOf(itemId)
            local max = maxes[itemId] and maxes[itemId].max   -- none: planned at a vendor's price
            if price and kind == "fixed" and not (max and price > max) then
                out[#out + 1] = { itemId = itemId, name = nameOf(itemId), toBuy = toBuy }
            end
        end
    end
    return out
end
