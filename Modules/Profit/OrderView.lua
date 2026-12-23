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
--                 recipeOf(id) -> the game's recipe as the saved book has it | nil, also for
--                               the makers of reagents: nil for one he does not know; false
--                               and the profession's name for one whose book cannot be read
--                               now (for an "ok" state V.RecipeReader's). nil instead of a function: no
--                               book could be read, so nothing is said about any recipe
--                 onCount(id, n), onRemove(id)
--               stock, breakdown, scan, nameOf default to the state's. A state that is not
--               "ok" has none of them, so there the caller hands them over; without
--                 stock       nothing is owned: every unit counts as to buy
--                 nameOf      items are called "item <id>"
--                 breakdown   "Have" does not say where the units are
--                 scan        "no scan" stands over the prices, none is marked as older
--               loading, recipeName: worked out here when absent.
--       data  = { count = number of recipes, empty = text } for an order without recipes, else
--         count
--         cost          for CreateSumBoxes (V.Boxes). With a recipe added in auction mode the
--                       first box reads "Sells for", in blue, with "unsold" under the profit.
--                       "-" in all three when one recipe has no cost or no sale.
--         picks         a `picked` row for each recipe: { recipeId, itemId, text, icon, tag =
--                       "Auction" | nil, info = "Each: cost 73s 50c, AH price 1g 44s", for one
--                       item (added for a vendor: "vendor pays ..."; both when it was added at
--                       auction and a vendor pays more) | nil without a sale, sub = why it has
--                       no cost | nil, stepper = { value,
--                       step (its whole batch), onChange(n) }, action = Remove }
--         titles, titlesSorted, rows     the reagent table (V.ReagentColumns, V.Reagents);
--                       the row with an item's counts has uses = { text, ... }, a line for
--                       each recipe that needs it: "<recipe>: 16 per craft (800 total)". The
--                       totals add up to what the order needs, owned units included. Of a
--                       material they count what is still to be made: where some of what it
--                       makes is owned, less than the crafts times the number per craft.
--         sum           P.Sum over the whole order
--   OV.MerchantRows(order, ctx) -> { { itemId, name, toBuy }, ... }
--       what the order still has to buy and a vendor's price counts for, in the order the
--       recipes need it; not what costs more than its max price in the order, nor for a
--       recipe that is not known any more or changed since it was added. ctx =
--       { priceOf, stock, nameOf, recipeOf }: no state, no judgement; without them as above
--       (no recipeOf: nothing is known of the recipes, all count as saved).
--
-- What a recipe sells for is read from its judged row, by the mode it was added in and not
-- by the one the Profit tab shows; that the row itself has no figures (nobody buys it the
-- way the tab sells, too few of a reagent for a whole batch) does not matter here: the sum
-- over the saved plans finds what lacks a price or is short. No row, nobody who pays, or a
-- saved plan that no longer fits the game's recipes, or cannot be checked against them: no
-- sale, so no sums; the recipe's number, its reagents and its max prices still show.
local ADDON_NAME, LazyProf = ...

local OV = {}
LazyProf.ProfitOrderView = OV

local GOLD = { 1, 0.82, 0 }
local EMPTY = "Nothing here yet. Add a recipe on the Profit tab."

local function RowsById(state)
    local byId = {}
    for _, row in ipairs(state.kind == "ok" and state.result and state.result.rows or {}) do
        byId[row.recipe.id] = row
    end
    return byId
end

-- What one craft sells for the way it was added, else nil and why not.
-- (An auction side that does not count, for want of a listing or by its age, is the
-- vendor's price. The two reasons are told apart only in a tab that sells at auction, so
-- both read the same here.)
local function SaleOf(pick, row, state, ctx)
    if not ctx.recipeOf then return nil end   -- no book to ask: the state says why
    local recipe = ctx.recipeOf(pick.id)
    if recipe == nil or (recipe and state.kind == "ok" and not row) then return nil, "recipe not known" end
    -- Is the plan saved with it still made for what the game says it takes?
    local fits, misfit, owner = LazyProf.ProfitPlan.Fits(pick.plan, recipe, ctx.recipeOf)
    if misfit == "unread" then return nil, "open " .. owner .. " once to check this recipe" end
    if not fits then return nil, "recipe changed: update it on the Profit tab, or remove it" end
    if not row then return nil end   -- nothing is judged: the state says why
    local reason = row.reason
    if reason and reason.kind == "odd" then
        return nil, LazyProf.ProfitReport.ReasonText(reason, { names = ctx.nameOf })
    end
    local auction = row.auction
    if not auction then return nil, "loading" end
    local S = pick.mode == "auction" and auction.S or row.vendorS
    if S > 0 then return { S = S, vendorS = row.vendorS } end
    if pick.mode == "auction" and (auction.note == "no auction price" or auction.note == "too old") then
        return nil, "no price for " .. ctx.nameOf(row.recipe.output)
    end
    return nil, "sells to no vendor"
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
    local listing, counts = V.Listing(row)
    if pick.mode == "auction" then parts[2] = "AH price " .. White(listing and Money(listing) or "-") end
    if not (pick.mode == "auction" and counts) then
        parts[#parts + 1] = "vendor pays " .. White(Money(math.floor(sale.vendorS / yield)))
    end
    return "Each: " .. table.concat(parts, ", ")
end

-- Units of an item one craft takes, its own reagents and the materials of what is made. (A
-- maker that gives several leaves a fraction.)
local function PerCraft(nodes, itemId, ways)
    local P, units = LazyProf.ProfitPlan, 0
    for _, node in ipairs(nodes) do
        if node.item == itemId then units = units + node.n end
        if node.make and P.Way(node, ways) == "make" then
            units = units + node.n * PerCraft(node.make.parts, itemId, ways) / node.make.q
        end
    end
    return units
end

local function Amount(units)
    local whole = math.floor(units + 0.5)
    if math.abs(units - whole) < 0.005 then return tostring(whole) end
    return (("%.2f"):format(units):gsub("0$", ""))
end

local function AddUses(rows, picks, ids, ways, sum, ctx)
    for _, desc in ipairs(rows) do
        local uses = desc.toBuy and sum.uses[desc.itemId]
        if uses then
            desc.uses = {}
            for i, pick in ipairs(picks) do
                if (uses[i] or 0) > 0 then
                    desc.uses[#desc.uses + 1] = ctx.recipeName(ids[i]) .. ": "
                        .. White(Amount(PerCraft(pick.plan.nodes, desc.itemId, ways))) .. " per craft ("
                        .. White(uses[i]) .. " total)"
                end
            end
        end
    end
    return rows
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
        stock = ctx.stock or state.stock, breakdown = ctx.breakdown or state.breakdown,
        scan = ctx.scan or head.scan, nameOf = NameReader(ctx, head),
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

    local summed, noSale, crafts, auction = {}, {}, 0, false
    for i, pick in ipairs(order.picks) do
        summed[i] = { plan = pick.plan, n = pick.n }
        summed[i].sale, noSale[i] = SaleOf(pick, byId[pick.id], state, ctx)
        crafts, auction = crafts + pick.n, auction or pick.mode == "auction"
    end
    local sum = P.Sum(summed, ways, ctx.stock, ctx.priceOf)

    local picks, before, ids = {}, {}, {}
    for i, pick in ipairs(order.picks) do
        local id, output = pick.id, type(pick.plan.out) == "number" and pick.plan.out or nil
        picks[i] = {
            kind = "picked", recipeId = id, itemId = output, text = ctx.recipeName(id), color = GOLD,
            icon = output and ctx.icon and ctx.icon(output) or nil,
            tag = pick.mode == "auction" and "Auction" or nil,
            info = EachText(pick, byId[id], summed[i].sale, ways, ctx),
            sub = Trouble(pick, noSale[i], before, sum, ways, ctx),
            stepper = { value = pick.n, step = P.Batch(pick.plan, ways),
                onChange = function(n) if ctx.onCount then ctx.onCount(id, n) end end },
            action = { text = "Remove", onClick = function() if ctx.onRemove then ctx.onRemove(id) end end },
        }
        before[i], ids[i] = summed[i], id
    end

    local materials = {}
    for i, pick in ipairs(summed) do
        materials[i] = { titles = V.MaterialTitles(pick.n), rows = V.Materials(pick, ways, ctx) }
    end
    local totalTitles, totalSorted = V.TotalTitles(ctx.scan)
    local titles, sorted = V.ReagentColumns(ctx.scan, true)
    return {
        materials = materials,
        total = { titles = totalTitles, titlesSorted = totalSorted, rows = V.Totals(summed, ways, sum, ctx) },
        count = count, picks = picks, titles = titles, titlesSorted = sorted, sum = sum,
        cost = V.Boxes(sum, auction and "auction" or "vendor", auction and "Sells for" or nil,
            crafts * (state.head and state.head.minLeave or 0), true),
        rows = AddUses(V.Reagents(summed, ways, sum, ctx), summed, ids, ways, sum, ctx),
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
    local picks = {}
    for _, pick in ipairs(order.picks) do
        if StillMade(pick, ctx.recipeOf) then picks[#picks + 1] = pick end
    end
    -- (The max prices are those the table shows: of all recipes.)
    local walk, maxes = P.Walk(picks, order.ways, ctx.stock), P.Maxes(order.picks, order.ways)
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
