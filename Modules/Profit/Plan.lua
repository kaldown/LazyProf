-- Modules/Profit/Plan.lua
-- The plan of a recipe: its reagents and the materials of those that can be made,
-- the highest price worth paying for each, and which ways of getting a reagent are
-- offered; and the sums over one recipe or several. The profit tab reads it for the
-- chosen recipe, the shopping order for all of its recipes, so both say the same.
-- Pure: no game function; prices and stock arrive as arguments. It takes the engine's
-- rows (LazyProf.ProfitEngine, read when a function is called).
--
--   P.Build(row, stock) -> plan | nil       nil for a row whose recipe was read wrong
--   P.Way(node, ways) -> "buy" | "make" | "bound" | "none"
--   P.Walk(picks, ways, stock) -> { items = { [itemId] = { need, have, buy } },
--                                   makes = { [itemId] = { crafts, units, leftover } },
--                                   short = { itemId, ... }, lack = { [itemId] = units },
--                                   order = { itemId, ... } }
--   P.Maxes(picks, ways) -> { [itemId] = { max = copper | nil, by = recipe id } }
--   P.Batch(plan, ways) -> crafts
--   P.Sum(picks, ways, stock, priceOf) -> sum
--   P.Same(planA, planB) -> bool
--   P.Fits(plan, recipe) -> bool
--
-- plan = { id = recipe id, out = crafted item, can = bool, nodes = { node, ... } }
--   One node per reagent of the recipe, in reagent order. Plain data that holds nothing
--   of the row: an order saves it, and that is what makes its max prices stand still.
--   can   the recipe can be added to an order: it leaves the wanted profit now or at
--         lower auction prices, and every reagent has a way that is offered (or
--         cannot be bought and is owned).
-- node = { item, n = count for one craft of what it goes into,
--          way    the cheaper way when the plan was built: "buy", "make", "bound" (cannot
--                 be bought, comes from the stock) or "none" (no price, nobody makes it),
--          max    whole copper, at least 1; nil when there is none,
--          vendor = true when buying it is buying from a vendor,
--          offer  = { buy = bool, make = bool }, only on the recipe's own reagents: a
--                 material always follows its `way`,
--          make   = { id = maker's recipe id, q = its lowest yield, needs = { text, ... } | nil
--                 (tools and stations), parts = { node, ... } }, also when it is bought }
-- picks = { { plan = plan, n = crafts, sale = { S, vendorS } | nil }, ... }; `sale` is
--   what one craft sells for and what a vendor gives for it, read by P.Sum only.
-- ways = { [itemId] = "buy" | "make" }: the ways chosen, one for the whole list. nil and
--   a way that is not offered leave a node on its own way.
-- stock = { [itemId] = units owned }; nil = nothing.
--
-- Max prices. What a craft sells for less the wanted profit and less what is bought from
-- vendors is shared among the auction-priced reagents by their prices: k = (S_b - Z_b -
-- F_b) / M_b, and an own reagent may cost fixed + k * market of its cheaper way (its
-- limit); one that is cheapest at a vendor may cost the vendor's price. The materials of
-- a reagent that can be made share its limit the same way, with a factor of their own:
-- k2 = (limit - fixed) / market of the making. The factors are exact fractions, only a
-- max price is rounded, down. No max: a vendor's price (`vendor`), what would round to
-- less than 1 copper, and every reagent of a recipe that cannot leave the wanted profit
-- or cannot be judged.
-- Ways offered. Buying: from a vendor when the price is within the limit, at the auction
-- house when there is a max. Making: when the vendor-priced materials alone are within the
-- limit, everything to buy at the auction house has a max, and the stock has what cannot
-- be bought for one whole batch of the recipe with this reagent made.
-- What that gives: in whole batches (P.Batch), with any mix of the ways offered and every
-- unit bought at its max or under it, a craft leaves the wanted profit; the same for each
-- recipe of a list at the list's max prices (P.Maxes).
--
-- P.Walk takes the units of all picks in turn, as the engine does for one recipe: owned
-- units first (one stock for all), then what an earlier craft of the same maker left over,
-- then whole crafts of the maker. `makes`: crafts of the maker, the units they give and
-- those nobody uses. `short`: items that cannot be bought and are not owned, `lack` how
-- many of each. `order`: every item of `items`, as they come up.
-- P.Maxes: the lowest max among the places an item is bought at with these ways, and the
-- recipe that sets it. A place without a max leaves the item without one. Places that buy
-- from a vendor set nothing, and neither do the materials of a way that is not taken.
-- P.Batch: the fewest crafts for which every maker's crafts are used up.
--
-- sum = { sale, unsold, cost, profit, unsoldProfit, stillToBuy, atMax, missing, leftover,
--         items, makes, short, order }
--   priceOf(itemId) -> copper, kind = "fixed" | "market" | "bound" (then the vendor value),
--                nil without a usable price; further values are not read.
--   sale, unsold what the crafts sell for, and what a vendor gives for them.
--   cost         every unit at its price of now, owned ones too.
--   stillToBuy   what the stock does not cover.
--   atMax        what is left with every auction-priced unit at its max; nil when one has none.
--   missing      items without a price; then, and when a pick has no sale, every money
--                field is nil.
--   leftover     { [itemId] = units } made and not used, counted in `cost`.
--   items, makes, short, order   P.Walk over the stock.
--
-- P.Same: everything but the `way` of the recipe's own reagents (a scan can turn which one
-- is cheaper and leave every figure as it was). P.Fits: the recipe still takes the reagents
-- the plan was made for.
local ADDON_NAME, LazyProf = ...

local P = {}
LazyProf.ProfitPlan = P

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
-- fixed + k * market of an option in whole copper, rounded down; nil below 1. Not
-- reduced on the way: where the terms are too long to be held exactly the figure is
-- still right but for a copper, and whole copper cannot add up to over the budget.
local function MaxOf(option, k)
    local fixed, market = option.fixed, option.market
    local top = fixed.n * k.d * market.d + k.n * market.n * fixed.d
    local max = math.floor(top / (fixed.d * k.d * market.d))
    return max >= 1 and max or nil
end

local function IsVendor(option)
    return option ~= nil and option.how == "buy" and option.kind == "fixed"
end

local WAY = { buy = "buy", make = "make", bound = "bound", missing = "none" }

local Making

local function Node(reagent, option, k)
    local node = { item = reagent.itemId, n = reagent.count, way = WAY[option.how] }
    if IsVendor(option.ways and option.ways.buy) then node.vendor = true end
    if k and (option.how == "make" or option.how == "buy" and not IsVendor(option)) then
        node.max = MaxOf(option, k)
    end
    return node
end

-- How an option makes its item; the materials without max prices when `k` is nil.
Making = function(option, k)
    local maker = option.maker
    local make = { id = maker.id, q = maker.qmin, parts = {} }
    if maker.needs and #maker.needs > 0 then
        make.needs = {}
        for i, tool in ipairs(maker.needs) do make.needs[i] = tool end
    end
    for i, part in ipairs(option.parts) do
        local node = Node(maker.reagents[i], part.option, k)
        if part.option.how == "make" then node.make = Making(part.option, k) end
        make.parts[i] = node
    end
    return make
end

-- Whether everything these nodes buy at the auction house has a max.
local function AllHaveMax(nodes)
    for _, node in ipairs(nodes) do
        if node.way == "make" then
            if not AllHaveMax(node.make.parts) then return false end
        elseif node.way == "buy" and not node.vendor and not node.max then
            return false
        end
    end
    return true
end

-- The factor the materials of a making share `limit` with; nil when what they cost at
-- vendors is above it.
local function Factor(E, making, limit)
    local room = E.Add(limit, E.Mul(making.fixed, E.Frac(-1, 1)))
    if room.n < 0 then return nil end
    if making.market.n == 0 then return E.Frac(1, 1) end
    return E.Mul(room, E.Frac(making.market.d, making.market.n))
end

-- An own reagent of the recipe. `k` is nil when the recipe has no max prices.
local function OwnNode(E, reagent, option, k)
    local node = Node(reagent, option, k)
    local ways = option.ways or {}
    local limit = k and E.Add(option.fixed, E.Mul(k, option.market))
    local offer = { buy = false, make = false }
    node.offer = offer
    if limit and ways.buy then
        if node.vendor then
            offer.buy = ways.buy.price * limit.d <= limit.n
        else
            offer.buy = node.max ~= nil
        end
    end
    if ways.make then
        local k2 = limit and Factor(E, ways.make, limit)
        node.make = Making(ways.make, k2)
        offer.make = k2 ~= nil and AllHaveMax(node.make.parts)
    end
    return node
end

---------------------------------------------------------------------------
-- Walking
---------------------------------------------------------------------------
-- A node that offers ways is one of the recipe's own reagents.
function P.Way(node, ways)
    local offer = node.offer
    if not offer then return node.way end
    local chosen = ways and ways[node.item]
    if chosen and offer[chosen] then return chosen end
    if offer[node.way] then return node.way end
    return offer.buy and "buy" or offer.make and "make" or node.way
end

local function Chosen(ways)
    return function(node) return P.Way(node, ways) end
end

local function Take(state, node, units)
    local walk, itemId = state.walk, node.item
    local item = walk.items[itemId]
    if not item then
        item = { need = 0, have = 0, buy = 0 }
        walk.items[itemId] = item
        walk.order[#walk.order + 1] = itemId
    end
    local owned = math.min(units, (state.stock[itemId] or 0) - item.have)
    item.need, item.have = item.need + units, item.have + owned
    local left = units - owned
    if left == 0 then return end

    local way = state.wayOf(node)
    if way == "bound" then
        if not walk.lack[itemId] then walk.short[#walk.short + 1] = itemId end
        walk.lack[itemId] = (walk.lack[itemId] or 0) + left
    elseif way ~= "make" then
        item.buy = item.buy + left
    else
        local making = node.make
        local make = walk.makes[itemId]
        if not make then
            make = { crafts = 0, units = 0, leftover = 0 }
            walk.makes[itemId] = make
        end
        local spare = state.spare[making.id] or 0
        local used = math.min(left, spare)
        left = left - used
        local crafts = math.ceil(left / making.q)
        local over = crafts * making.q - left - used
        make.crafts, make.units = make.crafts + crafts, make.units + crafts * making.q
        make.leftover = make.leftover + over
        state.spare[making.id] = spare + over
        if crafts == 0 then return end
        for _, part in ipairs(making.parts) do Take(state, part, part.n * crafts) end
    end
end

local function Walk(picks, wayOf, stock)
    local walk = { items = {}, makes = {}, short = {}, lack = {}, order = {} }
    local state = { walk = walk, wayOf = wayOf, stock = stock or {}, spare = {} }
    for _, pick in ipairs(picks) do
        for _, node in ipairs(pick.plan.nodes) do Take(state, node, node.n * pick.n) end
    end
    return walk
end

function P.Walk(picks, ways, stock)
    return Walk(picks, Chosen(ways), stock)
end

local function Batch(plan, wayOf)
    local E = LazyProf.ProfitEngine
    local batch = 1
    local function Go(node, units)
        if wayOf(node) ~= "make" then return end
        local crafts = E.Mul(units, E.Frac(1, node.make.q))
        batch = E.Lcm(batch, crafts.d)
        for _, part in ipairs(node.make.parts) do Go(part, E.Mul(crafts, E.Frac(part.n, 1))) end
    end
    for _, node in ipairs(plan.nodes) do Go(node, E.Frac(node.n, 1)) end
    return batch
end

function P.Batch(plan, ways)
    return Batch(plan, Chosen(ways))
end

function P.Maxes(picks, ways)
    local maxes = {}
    local function Go(node, recipeId)
        local way = P.Way(node, ways)
        if way == "make" then
            for _, part in ipairs(node.make.parts) do Go(part, recipeId) end
        elseif way ~= "bound" and not node.vendor then
            local entry = maxes[node.item]
            if not entry then
                maxes[node.item] = { max = node.max, by = recipeId }
            elseif entry.max and (not node.max or node.max < entry.max) then
                entry.max, entry.by = node.max, recipeId
            end
        end
    end
    for _, pick in ipairs(picks) do
        for _, node in ipairs(pick.plan.nodes) do Go(node, pick.plan.id) end
    end
    return maxes
end

---------------------------------------------------------------------------
-- The plan of a row
---------------------------------------------------------------------------
-- Whether the stock lacks something that cannot be bought when one whole batch of the
-- recipe is crafted with `own` made and every other reagent got its cheaper way. Only
-- what the making itself needs is looked at.
local function LacksToMake(plan, own, stock)
    local function WayOf(node)
        return node.offer and node.item == own.item and node.make and "make" or node.way
    end
    local lack = Walk({ { plan = plan, n = Batch(plan, WayOf) } }, WayOf, stock).lack
    local function Lacks(parts)
        for _, part in ipairs(parts) do
            if part.way == "bound" and lack[part.item] then return true end
            if part.way == "make" and Lacks(part.make.parts) then return true end
        end
        return false
    end
    return Lacks(own.make.parts)
end

function P.Build(row, stock)
    if not row.choices then return nil end
    local E = LazyProf.ProfitEngine
    local judged = row.group == "earns" or row.group == "falls"
    local k
    if judged then   -- without auction-priced reagents there is nothing to share: any factor does
        k = row.M_b > 0 and E.Frac(row.S_b - row.Z_b - row.F_b, row.M_b) or E.Frac(1, 1)
    end

    local plan = { id = row.recipe.id, out = row.recipe.output, can = judged, nodes = {} }
    for i, option in ipairs(row.choices) do
        plan.nodes[i] = OwnNode(E, row.recipe.reagents[i], option, k)
    end
    for _, node in ipairs(plan.nodes) do
        local offer = node.offer
        if offer.make and LacksToMake(plan, node, stock) then offer.make = false end
        if not (offer.buy or offer.make or node.way == "bound") then plan.can = false end
    end
    return plan
end

---------------------------------------------------------------------------
-- Sums
---------------------------------------------------------------------------
-- fn(itemId, units) for everything a walk takes from outside: units to buy, and units
-- that cannot be bought and are not owned.
local function EachFromOutside(walk, fn)
    for _, itemId in ipairs(walk.order) do
        local units = walk.items[itemId].buy + (walk.lack[itemId] or 0)
        if units > 0 then fn(itemId, units) end
    end
end

function P.Sum(picks, ways, stock, priceOf)
    local all, rest = P.Walk(picks, ways, nil), P.Walk(picks, ways, stock)
    local sum = { missing = {}, leftover = {}, items = rest.items, makes = rest.makes, short = rest.short,
                  order = rest.order }
    for itemId, make in pairs(all.makes) do
        if make.leftover > 0 then sum.leftover[itemId] = make.leftover end
    end

    local prices, kinds, asked = {}, {}, {}
    local function Ask(itemId)
        if asked[itemId] then return end
        asked[itemId] = true
        local price, kind = priceOf(itemId)
        prices[itemId], kinds[itemId] = price, kind
        if not price then sum.missing[#sum.missing + 1] = itemId end
    end
    -- The walk over the stock can reach a material the other one does not: units left over
    -- by an earlier craft are not there when the stock covered that craft.
    EachFromOutside(all, Ask)
    EachFromOutside(rest, Ask)
    if #sum.missing > 0 then return sum end

    local sale, unsold = 0, 0
    for _, pick in ipairs(picks) do
        local each = pick.sale
        if not (each and each.S and each.vendorS) then return sum end
        sale, unsold = sale + pick.n * each.S, unsold + pick.n * each.vendorS
    end

    local maxes = P.Maxes(picks, ways)
    local cost, stillToBuy, atMost = 0, 0, 0
    EachFromOutside(all, function(itemId, units)
        cost = cost + units * prices[itemId]
        local highest = prices[itemId]
        if kinds[itemId] == "market" then highest = maxes[itemId] and maxes[itemId].max end
        atMost = atMost and highest and atMost + units * highest
    end)
    for itemId, item in pairs(rest.items) do
        if item.buy > 0 then stillToBuy = stillToBuy + item.buy * prices[itemId] end
    end
    sum.sale, sum.unsold, sum.cost = sale, unsold, cost
    sum.profit, sum.unsoldProfit = sale - cost, unsold - cost
    sum.stillToBuy = stillToBuy
    sum.atMax = atMost and sale - atMost
    return sum
end

---------------------------------------------------------------------------
-- Comparing
---------------------------------------------------------------------------
local function Alike(a, b, skip)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for key, value in pairs(a) do
        if key ~= skip and not Alike(value, b[key]) then return false end
    end
    for key in pairs(b) do
        if key ~= skip and a[key] == nil then return false end
    end
    return true
end

function P.Same(planA, planB)
    if not (planA and planB) or #planA.nodes ~= #planB.nodes then return false end
    if not Alike(planA, planB, "nodes") then return false end
    for i, node in ipairs(planA.nodes) do
        if not Alike(node, planB.nodes[i], "way") then return false end
    end
    return true
end

function P.Fits(plan, recipe)
    local reagents = recipe and recipe.reagents
    if not reagents or #reagents ~= #plan.nodes then return false end
    for i, node in ipairs(plan.nodes) do
        if reagents[i].itemId ~= node.item or reagents[i].count ~= node.n then return false end
    end
    return true
end
