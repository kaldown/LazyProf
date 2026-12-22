-- Modules/Profit/OrderView.lua
-- The shopping order as data: the sums of all its recipes, a row for each recipe and one
-- reagent table for everything together. Pure: no game function, no judgement, nothing
-- kept between calls and nothing written; the order, the state and `ctx` are not changed.
-- LazyProf.ProfitPlan does the sums, LazyProf.ProfitView draws the boxes and the table, so
-- the order and the Profit tab say the same. The max prices are those of the plans saved
-- with the recipes: neither prices nor the wanted profit of now move them.
--
--   OV.Build(order, state, ctx) -> data
--       order   as ProfitOrder:Get gives it; state as Profit:TabState gives it, of any kind
--       ctx     what V.Reagents takes (priceOf with its three values, stock, breakdown, scan,
--               houseKey, nameOf, icon, loading, onWay, onPrice), and
--                 recipeOf(id) -> the game's recipe as the saved book has it | nil
--                 onCount(id, n), onRemove(id)
--               stock, breakdown, scan, nameOf: default to the state's. Only a state of kind
--               "ok" has them, so the caller hands over the stock itself in the others.
--               loading, recipeName: worked out here when absent.
--       data  = { count = number of recipes, empty = text } for an order without recipes, else
--         count
--         cost          for CreateSumBoxes (V.Boxes). With a recipe added in auction mode the
--                       first box reads "Sells for", in blue, with "unsold" under the profit.
--                       "-" in all three when one recipe has no cost or no sale.
--         picks         a `picked` row for each recipe: { recipeId, itemId, text, icon, tag =
--                       "Auction" | nil, sub = why it has no cost | nil, stepper = { value,
--                       step (its whole batch), onChange(n) }, action = Remove }
--         titles, titlesSorted, rows     the reagent table (V.ReagentColumns, V.Reagents)
--         sum           P.Sum over the whole order
--   OV.MerchantRows(order, ctx) -> { { itemId, name, toBuy }, ... }
--       what the order still has to buy and a vendor's price counts for, in the order the
--       recipes need it. ctx = { priceOf, stock, nameOf }: no state, no judgement.
--
-- What a recipe sells for is read from its judged row, by the mode it was added in and not
-- by the one the Profit tab shows. No row, one without figures, or a saved plan that no
-- longer fits the game's recipe: no sale, so no sums; the recipe's number, its reagents and
-- its max prices still show.
local ADDON_NAME, LazyProf = ...

local OV = {}
LazyProf.ProfitOrderView = OV

local EMPTY = "Nothing here yet. Add a recipe on the Profit tab."

local function RowsById(state)
    local byId = {}
    for _, row in ipairs(state.kind == "ok" and state.result and state.result.rows or {}) do
        byId[row.recipe.id] = row
    end
    return byId
end

-- Whether the plan saved with a recipe is still made for what the game says it takes.
local function IsCurrent(pick, ctx)
    local recipe = ctx.recipeOf(pick.id)
    return recipe ~= nil and LazyProf.ProfitPlan.Fits(pick.plan, recipe)
end

local function SaleOf(pick, row, ctx)
    if not row or row.group == "unjudged" or not IsCurrent(pick, ctx) then return nil end
    if pick.mode ~= "auction" then return { S = row.vendorS, vendorS = row.vendorS } end
    return row.auction and { S = row.auction.S, vendorS = row.vendorS }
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
-- `before`: the recipes above it, which take from the stock first.
local function Trouble(pick, before, row, state, sum, ways, ctx)
    local V = LazyProf.ProfitView
    if not ctx.recipeOf(pick.id) or (state.kind == "ok" and not row) then return "recipe not known" end
    if not IsCurrent(pick, ctx) then return "recipe changed: update it on the Profit tab" end

    local reason = row and row.group == "unjudged" and row.reason or nil
    local why = V.WhyNoCost(reason, MissingOf(pick.plan, ways, sum.missing), ctx)[1]
    if why then return why.text end
    if #sum.short > 0 or reason then
        local text, most = V.LimitNote(pick.plan, ways, ctx.stock, pick.n, ctx.nameOf, before)
        if text and (reason or most < pick.n) then return text end
    end
    return reason and LazyProf.ProfitReport.ReasonText(reason, { names = ctx.nameOf }) or nil
end

-- `ctx` with what is left out taken from the state and the order.
local function Filled(ctx, order, state, byId)
    local head, names, rows = state.head or {}, {}, {}
    for _, pick in ipairs(order.picks) do
        local recipe = ctx.recipeOf(pick.id)
        names[pick.id] = recipe and recipe.name or pick.name
        rows[#rows + 1] = byId[pick.id]
    end
    return setmetatable({
        stock = ctx.stock or state.stock, breakdown = ctx.breakdown or state.breakdown,
        scan = ctx.scan or head.scan, nameOf = ctx.nameOf or head.names,
        loading = ctx.loading or LazyProf.ProfitView.LoadingReader(state, rows, ctx.priceOf),
        recipeName = ctx.recipeName or function(id) return names[id] or "recipe " .. id end,
    }, { __index = ctx })
end

function OV.Build(order, state, ctx)
    local count = #order.picks
    if count == 0 then return { count = 0, empty = EMPTY } end

    local P, V = LazyProf.ProfitPlan, LazyProf.ProfitView
    local byId, ways = RowsById(state), order.ways
    ctx = Filled(ctx, order, state, byId)

    local summed, crafts, auction = {}, 0, false
    for i, pick in ipairs(order.picks) do
        summed[i] = { plan = pick.plan, n = pick.n, sale = SaleOf(pick, byId[pick.id], ctx) }
        crafts, auction = crafts + pick.n, auction or pick.mode == "auction"
    end
    local sum = P.Sum(summed, ways, ctx.stock, ctx.priceOf)

    local picks, before = {}, {}
    for i, pick in ipairs(order.picks) do
        local id, output = pick.id, type(pick.plan.out) == "number" and pick.plan.out or nil
        picks[i] = {
            kind = "picked", recipeId = id, itemId = output, text = ctx.recipeName(id),
            icon = output and ctx.icon and ctx.icon(output) or nil,
            tag = pick.mode == "auction" and "Auction" or nil,
            sub = Trouble(pick, before, byId[id], state, sum, ways, ctx),
            stepper = { value = pick.n, step = P.Batch(pick.plan, ways),
                onChange = function(n) if ctx.onCount then ctx.onCount(id, n) end end },
            action = { text = "Remove", onClick = function() if ctx.onRemove then ctx.onRemove(id) end end },
        }
        before[i] = summed[i]
    end

    local titles, sorted = V.ReagentColumns(ctx.scan)
    return {
        count = count, picks = picks, titles = titles, titlesSorted = sorted, sum = sum,
        cost = V.Boxes(sum, auction and "auction" or "vendor", auction and "Sells for" or nil,
            crafts * (state.head and state.head.minLeave or 0)),
        rows = V.Reagents(summed, ways, sum, ctx),
    }
end

function OV.MerchantRows(order, ctx)
    local walk, out = LazyProf.ProfitPlan.Walk(order.picks, order.ways, ctx.stock), {}
    for _, itemId in ipairs(walk.order) do
        local toBuy = walk.items[itemId].buy
        if toBuy > 0 then
            local price, kind = ctx.priceOf(itemId)
            if price and kind == "fixed" then
                out[#out + 1] = { itemId = itemId, name = ctx.nameOf(itemId), toBuy = toBuy }
            end
        end
    end
    return out
end
