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
--   P.WaysOf(pick, ways) -> the ways that count for a pick: its own, else those given
--   P.KeptWays(old, new, ways) -> ways   for `new` in the place of `old`: each reagent is got
--       the way it was with `ways`, wherever that is still offered
--   P.Walk(picks, ways, stock) -> { items = { [itemId] = { need, have, buy } },
--                                   makes = { [itemId] = { crafts, units, leftover } },
--                                   short = { itemId, ... }, lack = { [itemId] = units },
--                                   order = { itemId, ... },       lack: units of each short item
--                                   crafts = { [maker's recipe id] = { [i] = crafts } } }
--   P.Maxes(picks, ways) -> { [itemId] = { max = copper | nil, by = recipe id } }
--   P.Batch(plan, ways) -> crafts
--   P.Sum(picks, ways, stock, priceOf, listed) -> sum
--   P.ToLearn(plan, ways, recipeOf) -> { recipe, ... }   the makers these ways use that he has
--       not learned (their recipe has `toLearn`), each once, in the plan's order: a maker
--       before those of its own materials. Whatever is owned: `crafts` of a walk over the
--       stock tells which of them something is left to make with
--   P.MakerIds(plan) -> { [recipe id] = true }   every maker the plan names, at any depth and
--       also of a way not taken
--   P.Same(planA, planB) -> bool
--   P.Fits(plan, recipe, recipeOf) -> true | false, "changed" | false, "unread", profession
--       recipeOf(recipe id) -> recipe | nil | false, name of the profession whose saved book
--       holds the recipe but cannot be read now (another game build); optional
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
--          vendor = true when buying it is buying from a vendor. A node can have both
--                 `vendor` and `max` (making is cheaper, a vendor sells it too): "vendor"
--                 stands for the price only while the node is bought,
--          bound  = true when it can never be bought (soulbound), made or not; without it,
--                 an item with no way to buy only lacks a price now. Never with a `max`,
--          offer  = { buy = bool, make = bool }, only on the recipe's own reagents: a
--                 material always follows its `way`,
--          make   = { id = maker's recipe id, q = its lowest yield, needs = { text, ... } | nil
--                 (tools and stations), parts = { node, ... } }, also when it is bought }
-- picks = { { plan = plan, n = crafts, ways = its own | nil, sale = { S, vendorS } | nil }, ... }; `sale` is
--   what one craft sells for and what a vendor gives for it, read by P.Sum only.
-- ways = { [itemId] = "buy" | "make" }: the ways chosen, for every pick without ways of its
--   own (two recipes of an order may get the same item differently). nil and a way that is
--   not offered leave a node on its own way.
-- stock = { [itemId] = units owned }; nil = nothing.
--
-- Max prices. What a craft sells for less the wanted profit and less what is bought from
-- vendors is shared among the auction-priced reagents by their prices: k = (S_b - Z_b -
-- F_b) / M_b, and an own reagent may cost fixed + k * market of its cheaper way (its
-- limit); one that is cheapest at a vendor may cost the vendor's price. The materials of
-- a reagent that can be made share its limit the same way, with a factor of their own:
-- k2 = (limit - fixed) / market of the making. The factors are exact fractions, only a
-- max price is rounded, down. A max is never above the exact figure: at prices of
-- thousands of gold, where a fraction gets too long to be held, it can be a copper under.
-- No max: a reagent cheapest at a vendor, one that cannot be bought, what would round to
-- less than 1 copper, and every reagent of a recipe that cannot leave the wanted profit
-- or cannot be judged.
-- Ways offered. Buying: from a vendor when the price is within the limit, at the auction
-- house when there is a max. Making: when the vendor-priced materials alone are within the
-- limit, everything to buy at the auction house has a max, and the stock has what cannot
-- be bought for one whole batch of the recipe with this reagent made. Neither when the
-- cheaper way misses the first two.
-- What that gives: with any number of crafts (P.Sum), any mix of the ways offered and every
-- unit bought at its max or under it, a craft leaves the wanted profit; the same for each
-- recipe of a list at the list's max prices (P.Maxes).
--
-- P.Walk takes the units of all picks in turn, as the engine does for one recipe: owned
-- units first (one stock for all), then what an earlier craft of the same maker left over,
-- then whole crafts of the maker. `makes`: crafts of the maker, the units they give and
-- those nobody uses. `short`: items that cannot be bought and are not owned, `lack` how
-- many of each. `order`: every item of `items`, as they come up. `uses[itemId][i]`: all
-- units the i-th pick needs of an item, those to make included. `crafts[id][i]`: the crafts
-- of a maker the i-th pick adds to those the picks before it need; nil without any.
-- P.Maxes: the lowest max among the places an item is bought at with these ways, and the
-- recipe that sets it. A place without a max leaves the item without one. Places that buy
-- from a vendor set nothing, and neither do the materials of a way that is not taken.
-- P.Batch: the fewest crafts for which every maker's crafts are used up.
--
-- sum = { sale, unsold, cost, profit, unsoldProfit, stillToBuy, atMax, missing, leftover,
--         items, makes, short, order, uses, lack, crafts }
--   priceOf(itemId) -> copper, kind = "fixed" | "market" | "bound" (then the vendor value),
--                nil without a usable price; further values are not read.
--   listed       the picks whose max prices count for `atMax`, the summed ones among them:
--                a recipe shown beside an order is to be bought at the order's max
--                prices. Default: `picks`. It changes no other field.
--   sale, unsold what the crafts sell for, and what a vendor gives for them.
--   cost         every unit used at its price of now, owned ones too. Of what a maker gives
--                several of, a craft pays for the units it uses and no more: n crafts cost n
--                times what the list says of one, rounded up once.
--   stillToBuy   what the stock does not cover, for whole crafts of every maker.
--   atMax        what is left with every auction-priced unit at its max; nil when one has none.
--   missing      items without a price; then, and when a pick has no sale, every money
--                field is nil.
--   leftover     { [itemId] = units } made beside the stock and not used. What is bought
--                for them is in `stillToBuy`, not in `cost`.
--   items, makes, short, order, uses, lack, crafts   P.Walk over the stock.
--
-- P.Same: everything but the `way` of the recipe's own reagents (a scan can turn which one
-- is cheaper and leave every figure as it was). P.Fits: the recipe still takes the reagents
-- the plan was made for. With `recipeOf` so does every maker of the plan, at every depth and
-- also of a way not taken, it still yields as much, and the engine would still make with it;
-- one that recipeOf does not know (he cannot make it any more) does not fit. Without it the
-- makers are not looked at. "unread": nothing is known to be wrong, but a maker (or the
-- recipe itself, given as false) cannot be read; "changed" wins when both occur.
local ADDON_NAME, LazyProf = ...

local P = {}
LazyProf.ProfitPlan = P

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
-- Fractions whose value is never above the exact one. A number holds whole numbers
-- exactly up to 2^53, and the terms of large prices can multiply to more. Both functions
-- reduce before they multiply; where a term still reaches EXACT the fraction is replaced
-- by one a hair lower that can be held. What is worked out from a value that is too low
-- is too low as well (it is only added to, multiplied by what is not negative, and rounded
-- down), so a max can come out a copper under the exact figure and never above it.
local EXACT = 2 ^ 52
local MARGIN = 2 ^ -49   -- more than the few roundings (2^-53 of `longest` each) of n / d

-- n / d; `longest` is the largest term `n` was added up from.
local function Held(E, n, d, longest)
    if longest < EXACT and d < EXACT then return E.Frac(n, d) end
    local value = n / d - longest / d * MARGIN
    local parts = 2 ^ 50   -- a power of two: multiplying by it rounds nothing
    while parts > 1 and math.abs(value) * parts >= 2 ^ 50 do parts = parts / 2 end
    return E.Frac(math.floor(value * parts), parts)
end

-- a * b, neither of them negative.
local function Times(E, a, b)
    local across, back = E.Gcd(a.n, b.d), E.Gcd(b.n, a.d)
    local n, d = (a.n / across) * (b.n / back), (a.d / back) * (b.d / across)
    local product = Held(E, n, d, n)
    return product.n < 0 and E.Frac(0, 1) or product
end

-- a + b; b may be negative.
local function Plus(E, a, b)
    local common = E.Gcd(a.d, b.d)
    local left, right = a.n * (b.d / common), b.n * (a.d / common)
    return Held(E, left + right, a.d / common * b.d, math.max(math.abs(left), math.abs(right)))
end

-- What a unit may cost by an option: fixed + k * market.
local function Limit(E, option, k)
    return Plus(E, option.fixed, Times(E, k, option.market))
end

local function Floor(f) return math.floor(f.n / f.d) end

local function IsVendor(option)
    return option ~= nil and option.how == "buy" and option.kind == "fixed"
end

local WAY = { buy = "buy", make = "make", bound = "bound", missing = "none" }

local Making

local function Node(E, reagent, option, k)
    local node = { item = reagent.itemId, n = reagent.count, way = WAY[option.how] }
    local ways = option.ways
    if IsVendor(ways and ways.buy) then node.vendor = true end
    if option.how == "bound" or ways and ways.bound then node.bound = true end
    if k and ways and not ways.bound and not IsVendor(option) then
        local max = Floor(Limit(E, option, k))
        if max >= 1 then node.max = max end
    end
    return node
end

-- How an option makes its item; the materials without max prices when `k` is nil.
Making = function(E, option, k)
    local maker = option.maker
    local make = { id = maker.id, q = maker.qmin, parts = {} }
    if maker.needs and #maker.needs > 0 then
        make.needs = {}
        for i, tool in ipairs(maker.needs) do make.needs[i] = tool end
    end
    for i, part in ipairs(option.parts) do
        local node = Node(E, maker.reagents[i], part.option, k)
        if part.option.how == "make" then node.make = Making(E, part.option, k) end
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
    local room = Plus(E, limit, { n = -making.fixed.n, d = making.fixed.d })
    if room.n < 0 then return nil end
    if making.market.n == 0 then return E.Frac(1, 1) end
    return Times(E, room, { n = making.market.d, d = making.market.n })
end

-- An own reagent of the recipe. `k` is nil when the recipe has no max prices.
local function OwnNode(E, reagent, option, k)
    local node = Node(E, reagent, option, k)
    local ways = option.ways or {}
    local limit = k and Limit(E, option, k)
    local offer = { buy = false, make = false }
    node.offer = offer
    if limit and ways.buy then
        if node.vendor then
            offer.buy = ways.buy.price <= Floor(limit)   -- a price is whole copper
        else
            offer.buy = node.max ~= nil
        end
    end
    if ways.make then
        -- the cheaper way's materials share by the recipe's own factor
        local k2 = option == ways.make and k or limit and Factor(E, ways.make, limit)
        node.make = Making(E, ways.make, k2)
        offer.make = k2 ~= nil and AllHaveMax(node.make.parts)
    end
    -- Under the wanted profit a max can round to nothing, and with it the cheaper way. The
    -- dearer one is not offered in its place: the recipe costs what the list says.
    if not offer[node.way] then offer.buy, offer.make = false, false end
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

function P.WaysOf(pick, ways) return pick.ways or ways end

function P.KeptWays(old, new, ways)
    local kept, used = {}, {}
    for itemId, way in pairs(ways or {}) do kept[itemId] = way end
    for _, node in ipairs(old.nodes) do used[node.item] = P.Way(node, ways) end
    for _, node in ipairs(new.nodes) do
        local way = used[node.item]
        if way and node.offer and node.offer[way] then kept[node.item] = way end
    end
    return kept
end

local function Chosen(ways)
    return function(node) return P.Way(node, ways) end
end

-- The engine's Take (Engine.lua) over plans: a change here belongs there as well.
local function Take(state, node, units)
    local walk, itemId = state.walk, node.item
    local item = walk.items[itemId]
    if not item then
        item = { need = 0, have = 0, buy = 0 }
        walk.items[itemId], walk.uses[itemId] = item, {}
        walk.order[#walk.order + 1] = itemId
    end
    local owned = math.min(units, (state.stock[itemId] or 0) - item.have)
    item.need, item.have = item.need + units, item.have + owned
    local left = units - owned
    local way = state.wayOf(node)
    if units > 0 then
        local uses = walk.uses[itemId]
        uses[state.pick] = (uses[state.pick] or 0) + units
    end
    if left == 0 then return end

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
        local by = walk.crafts[making.id] or {}
        walk.crafts[making.id], by[state.pick] = by, (by[state.pick] or 0) + crafts
        for _, part in ipairs(making.parts) do Take(state, part, part.n * crafts) end
    end
end

local function Walk(picks, wayOf, stock)
    local walk = { items = {}, makes = {}, short = {}, lack = {}, order = {}, uses = {}, crafts = {} }
    local state = { walk = walk, wayOf = wayOf, stock = stock or {}, spare = {} }
    for i, pick in ipairs(picks) do
        state.pick, state.wayOf = i, pick.ways and Chosen(pick.ways) or wayOf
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
    local maxes, chosen = {}, nil
    local function Go(node, recipeId)
        local way = P.Way(node, chosen)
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
        chosen = P.WaysOf(pick, ways)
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
-- The units the crafts use of everything that comes from outside, as if nothing were owned:
-- { [itemId] = exact fraction } and the items as they come up. Every item a walk over any
-- stock buys or lacks is among them.
local function Used(picks, ways)
    local E = LazyProf.ProfitEngine
    local used, order, chosen = {}, {}, nil
    local function Go(node, units)
        if P.Way(node, chosen) == "make" then
            local crafts = E.Mul(units, E.Frac(1, node.make.q))
            for _, part in ipairs(node.make.parts) do Go(part, E.Mul(crafts, E.Frac(part.n, 1))) end
            return
        end
        if not used[node.item] then order[#order + 1] = node.item end
        used[node.item] = E.Add(used[node.item] or E.Frac(0, 1), units)
    end
    for _, pick in ipairs(picks) do
        chosen = P.WaysOf(pick, ways)
        if pick.n > 0 then
            for _, node in ipairs(pick.plan.nodes) do Go(node, E.Frac(node.n * pick.n, 1)) end
        end
    end
    return used, order
end

local function Ceil(f) return math.ceil(f.n / f.d) end

function P.Sum(picks, ways, stock, priceOf, listed)
    local E = LazyProf.ProfitEngine
    local rest = P.Walk(picks, ways, stock)
    local used, order = Used(picks, ways)
    local sum = { missing = {}, leftover = {}, items = rest.items, makes = rest.makes, short = rest.short,
                  order = rest.order, uses = rest.uses, lack = rest.lack, crafts = rest.crafts }
    for itemId, make in pairs(rest.makes) do
        if make.leftover > 0 then sum.leftover[itemId] = make.leftover end
    end

    local prices, kinds = {}, {}
    for _, itemId in ipairs(order) do
        prices[itemId], kinds[itemId] = priceOf(itemId)
        if not prices[itemId] then sum.missing[#sum.missing + 1] = itemId end
    end
    if #sum.missing > 0 then return sum end

    local sale, unsold = 0, 0
    for _, pick in ipairs(picks) do
        local each = pick.sale
        if not (each and each.S and each.vendorS) then return sum end
        sale, unsold = sale + pick.n * each.S, unsold + pick.n * each.vendorS
    end

    local maxes = P.Maxes(listed or picks, ways)
    local stillToBuy, exact, atMost = 0, E.Frac(0, 1), E.Frac(0, 1)
    for _, itemId in ipairs(order) do
        exact = E.Add(exact, E.Mul(used[itemId], E.Frac(prices[itemId], 1)))
        local highest = prices[itemId]
        if kinds[itemId] == "market" then highest = maxes[itemId] and maxes[itemId].max end
        atMost = atMost and highest and E.Add(atMost, E.Mul(used[itemId], E.Frac(highest, 1)))
    end
    local cost = Ceil(exact)
    for itemId, item in pairs(rest.items) do
        if item.buy > 0 then stillToBuy = stillToBuy + item.buy * prices[itemId] end
    end
    sum.sale, sum.unsold, sum.cost = sale, unsold, cost
    sum.profit, sum.unsoldProfit = sale - cost, unsold - cost
    sum.stillToBuy = stillToBuy
    sum.atMax = atMost and sale - Ceil(atMost)
    return sum
end

---------------------------------------------------------------------------
-- Makers
---------------------------------------------------------------------------
function P.ToLearn(plan, ways, recipeOf)
    local list, seen = {}, {}
    local function Go(node)
        if P.Way(node, ways) ~= "make" then return end
        local maker = recipeOf(node.make.id)
        if maker and maker.toLearn and not seen[node.make.id] then
            seen[node.make.id] = true
            list[#list + 1] = maker
        end
        for _, part in ipairs(node.make.parts) do Go(part) end
    end
    for _, node in ipairs(plan.nodes) do Go(node) end
    return list
end

function P.MakerIds(plan)
    local ids = {}
    local function Go(nodes)
        for _, node in ipairs(nodes) do
            if node.make then
                ids[node.make.id] = true
                Go(node.make.parts)
            end
        end
    end
    Go(plan.nodes)
    return ids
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

-- The engine's CanMake (Engine.lua) for a maker recipeOf answers with: a change there
-- belongs here as well. An answer means that he knows the recipe, or that it counts as if he
-- did (`toLearn`); one from a saved book does not carry `learned`.
local function CanMake(R)
    return R.learned ~= false and not R.cooldown and not R.odd and type(R.qmin) == "number" and R.qmin >= 1
end

-- -> true (as far as could be read), the profession of the first maker not read | false
local function NodesFit(nodes, recipe, recipeOf)
    local reagents = recipe and recipe.reagents
    if not reagents or #reagents ~= #nodes then return false end
    local unread
    for i, node in ipairs(nodes) do
        if reagents[i].itemId ~= node.item or reagents[i].count ~= node.n then return false end
        local make = recipeOf and node.make
        if make then
            local maker, owner = recipeOf(make.id)
            if maker ~= false then
                if not maker or not CanMake(maker) or maker.qmin ~= make.q then return false end
                local fits
                fits, owner = NodesFit(make.parts, maker, recipeOf)
                if not fits then return false end
            end
            unread = unread or owner
        end
    end
    return true, unread
end

function P.Fits(plan, recipe, recipeOf)
    local fits, unread
    if recipe == false then
        fits, unread = true, select(2, recipeOf(plan.id))
    else
        fits, unread = NodesFit(plan.nodes, recipe, recipeOf)
    end
    if not fits then return false, "changed" end
    if unread then return false, "unread", unread end
    return true
end
