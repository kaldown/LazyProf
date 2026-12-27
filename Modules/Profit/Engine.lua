-- Modules/Profit/Engine.lua
-- The profit engine: what a craft sells for, whether each reagent is made or
-- bought, what a batch of crafts costs today, and the highest price worth
-- paying for each reagent. Pure: it reads no game function, and of the addon it calls
-- ProfitDisenchant.Each alone (pure as well); everything else arrives in `ctx`.
--
--   E.Frac(n, d), E.Add(a, b), E.Mul(a, b), E.Lcm(a, b)   exact fractions { n, d }
--   E.Sale(R, ctx) -> { S, vendorS, note, disagree, loading, info, listing, side }
--       listing: at auction, the market price of one item before the cut, also where the
--       vendor's price counts instead; nil when there is none or it is too old to count
--       side: in mode "disenchant", what `row.disenchant` is (see below)
--   E.TooOld(info, ctx) -> whether a market price is too old to use
--   E.Tree(R, ctx) -> { leaves, made, mixed, choices, missing }
--   E.Cost(tree)   -> { batch, F_b, M_b } (nil while something is missing)
--   E.Need(R, tree, crafts, stock) -> { items, makes, short }
--   E.StockCrafts(R, tree, stock)  -> crafts with nothing to buy
--   E.Layout(R, tree, items, made, stock) -> how each reagent is got (row.layout)
--   E.RowTotals(row, crafts, stock) -> need, have, to buy for that many crafts
--   E.CraftsLeave(row, n) -> what n crafts leave, or nil
--   E.Judge(ctx)   -> { rows, groups = { earns, falls, unjudged, never }, counts, recipes = ctx.recipes }
--   E.JudgeOne(id, ctx)   -> the row of one recipe, nil when ctx.recipes has none of this id
--   E.Group(rows, ctx)    -> what E.Judge gives, from rows judged before; their order is free
--   E.Regroup(row, minLeave) -> a row of its own that says what `row` does, standing where
--       another ctx.minLeave puts it. Where it stands already its fields are read through to
--       `row`: read them by name, never walk it as plain data
--   E.SoldAs(row, mode, minLeave) -> the row as if its craft were sold that way, or nil
--
-- E.Judge is E.JudgeOne for every id of ctx.judge, then E.Group. Judged in parts, with one
-- `ctx`, the result is the same.
--
-- ctx = { mode = "vendor" | "auction" | "disenchant", minLeave, cutPercent, staleDays,
--         recipes = { [id] = R }, judge = { id, ... },
--         price(itemId) -> PriceInfo, market(itemId) -> PriceInfo,
--         facts(itemId) -> { sell, bind } | nil (loading), bound(facts) -> bool,
--         stock = { [itemId] = n }, crafts = n | nil,
--         orderOnly = { [id] = true } | nil: recipes judged for the shopping order alone;
--             their rows have `orderOnly` = true and `counts` leaves them out,
--         disenchant(itemId, facts) -> { outcomes, also } | nil, why   (as ProfitDisenchant.Of),
--         material(itemId) -> PriceInfo: what one of the materials is bought for at auction }
--             the last two are asked in every mode; without both no row has `disenchant`, and
--             nothing can be judged in mode "disenchant"
-- E.JudgeOne sets ctx.judging to the id of the recipe while it is at it, so what answers
-- `price` and `facts` can tell for which one it is asked.
--
-- Money: every figure is whole copper for a batch: the smallest number of crafts
-- for which every made reagent comes in whole crafts at every place of the tree it
-- is used. That is always enough; where two places make the same thing at one cost
-- a smaller number can already be exact, and the engine takes the sure one. No
-- figure of a craft differs by it (they are the same for any multiple of a number
-- that is exact). Units are exact
-- fractions; a float is used only to compare making against buying. A price
-- with a fraction of a copper is rounded up before it counts.
--
-- Make or buy: a reagent is made when a learned recipe without cooldown and
-- without an odd read makes it (qmin >= 1), it lies at most MAX_DEPTH below the
-- judged recipe, it is not already being made further up, every reagent of
-- that maker can be costed, and making costs less per unit than buying (or the
-- reagent has no usable buy price). Several makers: the lowest cost per unit.
-- A reagent without a usable buy price whose maker only waits for an item still
-- loading is reported as loading, with that item. When a maker needs a bound reagent
-- the stock does not cover for one batch, the recipe is judged again without the
-- makers that need it: what they make is then bought, if it has a price.
--
-- Pay at most: a craft must leave at least Z = ctx.minLeave. What a batch sells
-- for less Z and the fixed part is what its market reagents may cost together.
--   payAll      buying all: that sum shared out by today's prices. The figures of
--               one recipe belong together; at or under them the craft leaves Z.
--   paySingle   only this one missing: every other reagent at today's price.
--   never       the buying-all figure at Z = 0.
--   orBuy       a made reagent bought instead of made, beside the payAll figures;
--               none when the reagent is made at more than one cost, or bought in
--               another place of the tree.
-- They are rounded down, costs are rounded up.
--
-- Stock: owned units move no cost and no pay-at-most figure; they answer other
-- questions beside them (E.Need walks the same make-or-buy choices in whole
-- crafts, owned units first).
--   stockCrafts  crafts the stock is enough for, with nothing to buy.
--   totals       with ctx.crafts: need, have and to buy for that many crafts, and
--                what leaves the purse now. Crafts that are not whole batches can
--                cost more each than `C` says: a made reagent comes in whole crafts.
--                With nothing owned, whole batches need exactly the units the figures
--                count: the bought ones to buy, a bound one short.
--   boundCrafts  a recipe with a reagent that cannot be bought holds for this many
--                crafts only, in whole batches (the cost is true for those alone);
--                with too little of it for one batch it is not judged.
--
-- How each reagent is got (every row but an odd one; the text report reads none of it):
--   layout       one entry per reagent of the recipe, in reagent order:
--                { itemId, units (fraction a craft), how = "buy"|"bound"|"make"|"missing",
--                  kind = "fixed"|"market"|"bound"|nil, price, info, depth (1..MAX_DEPTH + 1),
--                  item   (buy, bound, an old price: the row's `items` entry of that item, where
--                          have and the pay-at-most figures are; one entry an item, also when it
--                          sits at two places: each place has its own `units`),
--                  maker, needs (the maker's tools), each (cost of one unit made, whole copper,
--                  rounded up), made (the row's `made` entry, where `orBuy` is), have (owned
--                  units of the made item), parts (entries of the maker's reagents; a part's
--                  units = units / maker.qmin * its count)   -- the last six for make only }
--   tree         the tree the row was judged on; only on rows with a cost.
--   E.RowTotals(row, crafts, stock)  the `totals` below for any number of crafts; nil
--                for a row without `tree`.
--   E.CraftsLeave(row, n)  n * S - ceil(n * (F_b + M_b) / batch): what n crafts leave
--                together, only for n of at least 2 that is a whole number of batches.
--
-- Both ways of getting a reagent (every row but an odd one; the figures above read none of it):
--   choices      one option per reagent of the recipe, in reagent order (the option
--                shapes are described above `Option`), of the tree the row was judged on.
--   option.ways  { buy = option|nil, make = option|nil, bound = true|nil } on every option
--                that buys or makes, at every depth: the way taken and the one not taken,
--                each with its own cost; `make` is the best maker, `buy` is there only with
--                a usable price, `bound` says the item can never be bought. Both options
--                hold the same `ways`, so an option leads back to itself: never walk one
--                as plain nested data. The stock was not looked at for the way not taken:
--                its maker may need a bound reagent the player has too few of.
--   auction      { S, vendorS, note, info, disagree, listing }: E.Sale at the auction house,
--                whatever ctx.mode is; nil while the crafted item is loading.
--
-- What the crafted item disenchants into (every row but an odd one, whatever ctx.mode is; nil
-- while the crafted item is loading; in the other two modes no figure of the row comes from it):
--   disenchant   { S = what the materials of one craft bring on average, after the cut (each
--                  item's figure rounded down, times the lowest yield), vendorS,
--                  outcomes = { { itemId, chance, from, to, price, info }, ... } | nil: the
--                    materials in the data's order; chance in whole percent; price = the auction
--                    price of one, there also when it is too old to count (E.TooOld(info, ctx)),
--                    nil without one; info = its PriceInfo,
--                  also = an item that sometimes comes out besides and is not counted | nil,
--                  why, missing: S is 0 exactly when one of them is there,
--                  disagree = the sources disagree on the price of the outcome that brings the
--                    most (false when S is 0) }
--     why        there is no value: "not", "unknown" or "bound" from ctx.disenchant (then there
--                are no outcomes), or "nothing": every price is known, and what one item brings
--                is less than a copper.
--     missing    { kind = "noPrice" | "old", itemId, days }: a material without a usable price;
--                with one of them missing there is no value.
--   In mode "disenchant" S is that of `disenchant`, tags.disagree its `disagree`, saleInfo and
--   saleNote are nil, and a recipe without a value has the reason { kind = "noDisenchant", why,
--   itemId = the crafted item } or `missing` with `outcome` = true. Without the two readers
--   the reason is `noDisenchant` with why "unknown", and the row has no `disenchant`.
--
-- Sold another way: a recipe that sells for nothing in ctx.mode has no figures, though its
-- cost may be known and another way of selling may bring something.
--   costs        { tree, choices, layout, batch, F_b, M_b, C } as a row with figures has them,
--                when the sale is all that is wrong and another way brings something. The row's
--                own `choices` and `layout` can be of another tree: what stands behind a missing
--                sale (a maker short of a bound reagent) is looked at for `costs` only.
--                E.SoldAs reads it, nobody else.
--   costsReason  why there are no `costs` though another way brings something: what else is
--                wrong with the recipe, the reason it has in a mode it sells in.
--
-- Sources that disagree: `leavesDearer` is what a craft leaves with every reagent of
-- `disputed` at the higher of its two prices (the same make-or-buy choices); nil when
-- the prices used are not the lower ones. It moves no other figure, group or order.
--
-- Groups: `earns` (leaves Z today), `falls` (would at lower market prices),
-- `never` (the fixed part alone is too dear), `unjudged` (one reason; no cost,
-- no figures: such a row never shows a profit; the one exception is `costs` above,
-- which speaks of another way of selling).
local ADDON_NAME, LazyProf = ...

local E = {}
LazyProf.ProfitEngine = E

E.MAX_DEPTH = 3
E.MAX_STOCK_CRAFTS = 100000   -- where counting the crafts a stock covers ends

-- Order in which a missing reason is reported (the most basic first).
local MISSING_ORDER = { odd = 1, loading = 2, noPrice = 3, bound = 4, old = 5 }

---------------------------------------------------------------------------
-- Fractions
---------------------------------------------------------------------------
local function Gcd(a, b)
    a, b = math.abs(a), math.abs(b)
    while b ~= 0 do a, b = b, a % b end
    return a
end
E.Gcd = Gcd

function E.Lcm(a, b)
    if a == 0 or b == 0 then return 0 end
    return math.abs(a / Gcd(a, b) * b)
end

function E.Frac(n, d)
    d = d or 1
    if d < 0 then n, d = -n, -d end
    local g = Gcd(n, d)
    if g == 0 then return { n = 0, d = 1 } end
    return { n = n / g, d = d / g }
end
local Frac = E.Frac

function E.Add(a, b)
    return Frac(a.n * b.d + b.n * a.d, a.d * b.d)
end

function E.Mul(a, b)
    return Frac(a.n * b.n, a.d * b.d)
end

local function Value(f) return f.n / f.d end
local function Same(a, b) return a.n == b.n and a.d == b.d end
local ZERO = function() return Frac(0, 1) end

---------------------------------------------------------------------------
-- Sale
---------------------------------------------------------------------------
local function Qmin(R)
    return (type(R.qmin) == "number" and R.qmin >= 1) and R.qmin or 1
end

local function TooOld(info, ctx)
    if not info then return false end
    if info.tooOld then return true end
    local stale = ctx.staleDays
    return stale ~= nil and info.ageDays ~= nil and info.ageDays >= stale
end
E.TooOld = TooOld

-- What the crafted item disenchants into and what that brings (row.disenchant, see the
-- header); nil when ctx cannot tell.
local function DisenchantSale(R, ctx, facts, vendorS)
    if not (ctx.disenchant and ctx.material) then return nil end
    local side = { S = 0, vendorS = vendorS, disagree = false }
    local found, why = ctx.disenchant(R.output, facts)
    if not found then
        side.why = why
        return side
    end
    side.outcomes, side.also = {}, found.also
    local prices, most, disagree = {}, -1, false
    for i, outcome in ipairs(found.outcomes) do
        local itemId, chance, from, to = outcome[1], outcome[2], outcome[3], outcome[4]
        local info = ctx.material(itemId)
        local price = info and info.kind == "market" and info.price or nil
        side.outcomes[i] = { itemId = itemId, chance = chance, from = from, to = to, price = price, info = info }
        local missing
        if not price then
            missing = { kind = "noPrice", itemId = itemId }
        elseif TooOld(info, ctx) then
            missing = { kind = "old", itemId = itemId, days = info.ageDays }
        end
        if missing then
            if not side.missing or MISSING_ORDER[missing.kind] < MISSING_ORDER[side.missing.kind] then
                side.missing = missing
            end
        else
            prices[i] = price
            local brings, disputed = chance * (from + to) * price, info.disagree and true or false
            if brings > most then
                most, disagree = brings, disputed
            elseif brings == most then
                disagree = disagree or disputed
            end
        end
    end
    if side.missing then return side end
    side.S = LazyProf.ProfitDisenchant.Each(found.outcomes, prices, ctx.cutPercent) * Qmin(R)
    if side.S > 0 then side.disagree = disagree else side.why = "nothing" end
    return side
end

function E.Sale(R, ctx)
    local result = { disagree = false }
    local facts = ctx.facts(R.output)
    if not facts then
        result.loading = R.output
        return result
    end
    local qmin = Qmin(R)
    local vendorS = (facts.sell or 0) * qmin
    result.vendorS, result.S = vendorS, vendorS
    if ctx.mode == "disenchant" then
        local side = DisenchantSale(R, ctx, facts, vendorS)
        result.side, result.S = side, side and side.S or 0
        result.disagree = side ~= nil and side.disagree
        return result
    end
    if ctx.mode ~= "auction" then return result end

    if ctx.bound(facts) then
        result.note = "bound"
        return result
    end
    local info = ctx.market(R.output)
    if not (info and info.kind == "market" and info.price) then
        result.note = "no auction price"
        return result
    end
    if TooOld(info, ctx) then
        result.note = "too old"
        return result
    end
    result.listing = info.price
    local auctionS = math.floor(info.price * (100 - ctx.cutPercent) / 100) * qmin
    if auctionS <= vendorS then
        result.note = "below vendor"
        return result
    end
    result.S, result.info = auctionS, info
    result.disagree = info.disagree and true or false   -- only where this price counts
    return result
end

-- The sale at the auction house, whatever the mode; nil while the item is loading.
local function AuctionSale(R, ctx)
    local sale = E.Sale(R, setmetatable({ mode = "auction" }, { __index = ctx }))
    if sale.loading then return nil end
    return { S = sale.S, vendorS = sale.vendorS, note = sale.note, info = sale.info, disagree = sale.disagree,
             listing = sale.listing }
end

---------------------------------------------------------------------------
-- Make or buy
---------------------------------------------------------------------------
-- Makers per crafted item, sorted by recipe id; built once per recipe table.
local makerCache = setmetatable({}, { __mode = "k" })

local function Makers(ctx, itemId)
    local index = makerCache[ctx.recipes]
    if not index then
        index = {}
        for _, R in pairs(ctx.recipes) do
            if R.output then
                index[R.output] = index[R.output] or {}
                table.insert(index[R.output], R)
            end
        end
        for _, list in pairs(index) do
            table.sort(list, function(a, b) return a.id < b.id end)
        end
        makerCache[ctx.recipes] = index
    end
    return index[itemId]
end

local function CanMake(R)
    return R.learned and not R.cooldown and not R.odd and type(R.qmin) == "number" and R.qmin >= 1
end

-- An option says how one unit of an item is had:
--   { how = "buy", kind = "fixed"|"market", price, info, fixed, market, unit }
--   { how = "bound", price = sell, info, fixed, market, unit }
--   { how = "make", maker, parts = { { option, count } }, fixed, market, unit }
--   { how = "missing", missing = { kind, itemId, days }, info }
-- `fixed` and `market` are the fixed and market cost of one unit (fractions);
-- `unit` is their sum as a float (for the comparison only). An option that buys or
-- makes also has `ways` = { buy, make, bound }, itself among them (see the header).
local Option

-- The option of making an item with this maker; nil when a reagent cannot be
-- costed, then with the first item still loading if nothing else is in the way.
local function MakeOption(ctx, maker, depth, path)
    local fixed, market, parts = ZERO(), ZERO(), {}
    local inner = setmetatable({ [maker.output] = true }, { __index = path })
    local loading
    for _, reagent in ipairs(maker.reagents or {}) do
        local child = Option(ctx, reagent.itemId, depth + 1, inner)
        if child.how == "missing" then
            if child.missing.kind ~= "loading" then return nil end
            loading = loading or child.missing.itemId
        elseif child.how == "bound" and ctx.barred and ctx.barred[reagent.itemId] then
            return nil
        else
            local count = Frac(reagent.count, 1)
            fixed = E.Add(fixed, E.Mul(count, child.fixed))
            market = E.Add(market, E.Mul(count, child.market))
            parts[#parts + 1] = { option = child, count = reagent.count }
        end
    end
    if loading then return nil, loading end
    if #parts == 0 then return nil end
    local per = Frac(1, maker.qmin)
    fixed, market = E.Mul(fixed, per), E.Mul(market, per)
    return { how = "make", maker = maker, parts = parts, fixed = fixed, market = market,
             unit = Value(fixed) + Value(market) }
end

Option = function(ctx, itemId, depth, path)
    local facts = ctx.facts(itemId)
    if not facts then
        return { how = "missing", missing = { kind = "loading", itemId = itemId } }
    end

    local buy
    local info = ctx.price(itemId)
    local price = info and info.price and math.ceil(info.price)
    local bound = ctx.bound(facts)
    if not bound and price and (info.kind == "fixed" or (info.kind == "market" and not TooOld(info, ctx))) then
        local p = Frac(price, 1)
        buy = { how = "buy", kind = info.kind, price = price, info = info,
                fixed = info.kind == "fixed" and p or ZERO(), market = info.kind == "market" and p or ZERO(),
                unit = price }
    end

    local best, loading
    if depth <= E.MAX_DEPTH and not path[itemId] then
        for _, maker in ipairs(Makers(ctx, itemId) or {}) do
            if CanMake(maker) then
                local made, waitsFor = MakeOption(ctx, maker, depth, path)
                loading = loading or waitsFor
                if made and (not best or made.unit < best.unit) then best = made end
            end
        end
    end

    local ways = { buy = buy, make = best, bound = bound and true or nil }
    if buy then buy.ways = ways end
    if best then best.ways = ways end

    if best and (not buy or best.unit < buy.unit) then return best end
    if buy then return buy end
    if loading then
        return { how = "missing", missing = { kind = "loading", itemId = loading } }
    end
    if bound then
        local sell = Frac(facts.sell or 0, 1)
        return { how = "bound", price = facts.sell or 0, info = info, fixed = sell, market = ZERO(),
                 unit = facts.sell or 0 }
    end
    if info and info.kind == "market" and price then
        return { how = "missing", info = info, kind = "market", price = price,
                 missing = { kind = "old", itemId = itemId, days = info.ageDays } }
    end
    return { how = "missing", info = info, missing = { kind = "noPrice", itemId = itemId } }
end

---------------------------------------------------------------------------
-- The tree of one judged recipe
---------------------------------------------------------------------------
local function NoteMissing(tree, missing)
    local current = tree.missing
    if not current or MISSING_ORDER[missing.kind] < MISSING_ORDER[current.kind] then
        tree.missing = missing
    end
end

local function AddLeaf(tree, byItem, itemId, units, kind, price, info)
    local leaf = byItem[itemId]
    if leaf then
        leaf.units = E.Add(leaf.units, units)
        return
    end
    leaf = { itemId = itemId, units = units, kind = kind, price = price, info = info }
    byItem[itemId] = leaf
    tree.leaves[#tree.leaves + 1] = leaf
end

-- Average of two costs per unit, weighted by the units each stands for.
local function Average(a, unitsA, b, unitsB)
    local units = E.Add(unitsA, unitsB)
    return E.Mul(E.Add(E.Mul(a, unitsA), E.Mul(b, unitsB)), Frac(units.d, units.n))
end

-- One entry per item and maker. The same reagent can be made at two costs in one
-- tree (the depth cap or the no-circle rule buys below it in one place and makes
-- in another), so its parts are the average over all its units. An average is no
-- price to buy some of the units at: such an item is noted in tree.mixed, and so is
-- one that is made in one place and bought (or bound) in another (E.Tree).
-- `crafts` is the maker's crafts summed over its places; `places` holds the crafts
-- of each place on its own (each comes in whole crafts: see Batch).
local function AddMade(tree, state, itemId, option, units)
    local byMaker, first = state.made, state.cost[itemId]
    if not first then
        state.cost[itemId] = option
    elseif not (Same(first.fixed, option.fixed) and Same(first.market, option.market)) then
        tree.mixed[itemId] = true
    end
    local key = itemId .. ":" .. option.maker.id
    local made = byMaker[key]
    local crafts = E.Mul(units, Frac(1, option.maker.qmin))
    if made then
        made.fixedPart = Average(made.fixedPart, made.units, option.fixed, units)
        made.marketPart = Average(made.marketPart, made.units, option.market, units)
        made.units = E.Add(made.units, units)
        made.crafts = E.Add(made.crafts, crafts)
        made.places[#made.places + 1] = crafts
        return
    end
    made = { itemId = itemId, maker = option.maker, units = units, crafts = crafts, places = { crafts },
             fixedPart = option.fixed, marketPart = option.market }
    byMaker[key] = made
    tree.made[#tree.made + 1] = made
end

local function Walk(tree, state, itemId, option, units)
    if option.how == "make" then
        AddMade(tree, state, itemId, option, units)
        local crafts = E.Mul(units, Frac(1, option.maker.qmin))
        for i, part in ipairs(option.parts) do
            local reagent = option.maker.reagents[i]
            Walk(tree, state, reagent.itemId, part.option, E.Mul(crafts, Frac(part.count, 1)))
        end
    elseif option.how == "buy" then
        AddLeaf(tree, state.leaves, itemId, units, option.kind, option.price, option.info)
    elseif option.how == "bound" then
        AddLeaf(tree, state.leaves, itemId, units, "bound", option.price, option.info)
    else
        NoteMissing(tree, option.missing)
        if option.kind then
            AddLeaf(tree, state.leaves, itemId, units, option.kind, option.price, option.info)
        end
    end
end

function E.Tree(R, ctx)
    local tree = { leaves = {}, made = {}, mixed = {}, choices = {} }
    if R.odd then NoteMissing(tree, { kind = "odd", odd = R.odd }) end
    local state = { leaves = {}, made = {}, cost = {} }
    local path = { [R.output or false] = true }
    for _, reagent in ipairs(R.reagents or {}) do
        local option = Option(ctx, reagent.itemId, 1, path)
        tree.choices[#tree.choices + 1] = option   -- one per reagent, in order
        Walk(tree, state, reagent.itemId, option, Frac(reagent.count, 1))
    end
    for _, made in ipairs(tree.made) do
        if state.leaves[made.itemId] then tree.mixed[made.itemId] = true end
    end
    return tree
end

---------------------------------------------------------------------------
-- Cost of a batch
---------------------------------------------------------------------------
-- The smallest number of crafts for which every made reagent comes in whole
-- crafts at every place it is used (and every leaf in whole units). E.Need crafts
-- each place on its own, so a maker's crafts summed over its places are not enough
-- where the places make it at different costs: two half crafts are one craft
-- summed, but E.Need makes that craft with the parts of the place it reaches first.
-- Where they make it at one cost, what one craft leaves over serves the other and
-- the summed crafts were already exact; whole crafts at every place is still
-- enough, and no figure of a craft differs by it.
local function Batch(tree)
    local batch = 1
    for _, made in ipairs(tree.made) do
        for _, crafts in ipairs(made.places) do batch = E.Lcm(batch, crafts.d) end
    end
    for _, leaf in ipairs(tree.leaves) do batch = E.Lcm(batch, leaf.units.d) end
    return batch
end
E.Batch = Batch

-- Units of a leaf in a batch (an integer).
local function BatchUnits(units, batch)
    return units.n * batch / units.d
end
E.BatchUnits = BatchUnits

function E.Cost(tree)
    if tree.missing then return nil end
    local batch = Batch(tree)
    local F_b, M_b = 0, 0
    for _, leaf in ipairs(tree.leaves) do
        local cost = BatchUnits(leaf.units, batch) * leaf.price
        if leaf.kind == "market" then M_b = M_b + cost else F_b = F_b + cost end
    end
    return { batch = batch, F_b = F_b, M_b = M_b }
end

---------------------------------------------------------------------------
-- Stock: what whole crafts need, and how many crafts the stock covers
---------------------------------------------------------------------------
-- Takes `units` of an item: owned units first, then what an earlier craft of the
-- same maker left over, then whole crafts of the maker (their reagents taken the
-- same way), or units to buy. A bound reagent is never to buy: it is short.
-- Plan.lua's Take does the same over plans: a change here belongs there as well.
local function Take(state, itemId, option, units)
    local need = state.need
    local item = need.items[itemId]
    if not item then
        item = { need = 0, have = 0, buy = 0 }
        need.items[itemId] = item
    end
    local owned = math.min(units, (state.stock[itemId] or 0) - item.have)
    item.need, item.have = item.need + units, item.have + owned
    local left = units - owned
    if left == 0 then return end

    if option.how == "bound" then
        if not state.short[itemId] then
            state.short[itemId] = true
            need.short[#need.short + 1] = itemId
        end
    elseif option.how ~= "make" then
        item.buy = item.buy + left
    else
        local maker = option.maker
        local make = need.makes[itemId]
        if not make then
            make = { crafts = 0, leftover = 0 }
            need.makes[itemId] = make
        end
        local spare = math.min(left, state.spare[maker] or 0)
        left = left - spare
        local crafts = math.ceil(left / maker.qmin)
        local over = crafts * maker.qmin - left
        make.crafts, make.leftover = make.crafts + crafts, make.leftover + over - spare
        state.spare[maker] = (state.spare[maker] or 0) + over - spare
        if crafts == 0 then return end
        for i, part in ipairs(option.parts) do
            Take(state, maker.reagents[i].itemId, part.option, part.count * crafts)
        end
    end
end

-- For whole crafts of R: `items[itemId]` = units needed, owned units used and
-- units to buy; `makes[itemId]` = crafts of a made reagent and units left over;
-- `short` = bound reagents the stock does not cover, in reagent order.
function E.Need(R, tree, crafts, stock)
    local need = { items = {}, makes = {}, short = {} }
    local state = { need = need, stock = stock, spare = {}, short = {} }
    for i, reagent in ipairs(R.reagents or {}) do
        Take(state, reagent.itemId, tree.choices[i], reagent.count * crafts)
    end
    return need
end

-- The largest multiple of `step` crafts for which holds(need), up to the cap. A
-- larger number nearly always needs more of everything; where one maker serves two
-- places of a tree a smaller number can fail and a larger one hold. The search can
-- then stop too low, never too high: the number it returns was itself checked.
local function MostCrafts(R, tree, stock, step, holds)
    local function Holds(steps) return holds(E.Need(R, tree, steps * step, stock)) end
    local cap = math.max(1, math.floor(E.MAX_STOCK_CRAFTS / step))
    local low, high = 0, 1
    while Holds(high) do
        low = high
        if low == cap then return low * step end
        high = math.min(high * 2, cap)
    end
    while high - low > 1 do
        local middle = math.floor((low + high) / 2)
        if Holds(middle) then low = middle else high = middle end
    end
    return low * step
end

local function NothingShort(need) return #need.short == 0 end

local function NothingToGet(need)
    for _, item in pairs(need.items) do
        if item.buy > 0 then return false end
    end
    return NothingShort(need)
end

function E.StockCrafts(R, tree, stock)
    return MostCrafts(R, tree, stock, 1, NothingToGet)
end

-- Need for a number of crafts, with what is still to buy at today's prices.
local function Totals(R, tree, crafts, stock)
    local need = E.Need(R, tree, crafts, stock)
    local spendNow = 0
    for _, leaf in ipairs(tree.leaves) do
        local item = need.items[leaf.itemId]   -- nil when owned made reagents cover it
        if item then spendNow = spendNow + item.buy * leaf.price end
    end
    return { crafts = crafts, items = need.items, makes = need.makes, short = need.short, spendNow = spendNow }
end

-- For how many crafts, in whole batches, the bound reagents in stock last; nil
-- for a recipe without any.
local function BoundCrafts(R, tree, stock)
    local items = {}
    for _, leaf in ipairs(tree.leaves) do
        if leaf.kind == "bound" then items[#items + 1] = leaf.itemId end
    end
    if #items == 0 then return nil end
    return { crafts = MostCrafts(R, tree, stock, Batch(tree), NothingShort), items = items }
end

---------------------------------------------------------------------------
-- How each reagent is got, and what a number of crafts leaves
---------------------------------------------------------------------------
local function CeilFrac(f) return math.ceil(f.n / f.d) end

-- The layout of a row from the choices of its tree (see the header). It writes
-- nothing into what it is given.
function E.Layout(R, tree, items, made, stock)
    local byItem, byMaker = {}, {}
    for _, item in ipairs(items) do byItem[item.itemId] = item end
    for _, m in ipairs(made) do byMaker[m.itemId .. ":" .. m.maker.id] = m end

    local function Entry(itemId, option, units, depth)
        local entry = { itemId = itemId, units = units, how = option.how, depth = depth }
        if option.how == "make" then
            local maker = option.maker
            entry.maker, entry.needs = maker, maker.needs
            entry.each = CeilFrac(E.Add(option.fixed, option.market))
            entry.made = byMaker[itemId .. ":" .. maker.id]
            entry.have = stock[itemId] or 0
            entry.parts = {}
            local crafts = E.Mul(units, Frac(1, maker.qmin))
            for i, part in ipairs(option.parts) do
                entry.parts[i] = Entry(maker.reagents[i].itemId, part.option,
                                       E.Mul(crafts, Frac(part.count, 1)), depth + 1)
            end
        else
            entry.kind = option.how == "bound" and "bound" or option.kind
            entry.price, entry.info, entry.item = option.price, option.info, byItem[itemId]
        end
        return entry
    end

    local layout = {}
    for i, reagent in ipairs(R.reagents or {}) do
        layout[i] = Entry(reagent.itemId, tree.choices[i], Frac(reagent.count, 1), 1)
    end
    return layout
end

function E.RowTotals(row, crafts, stock)
    if not row.tree then return nil end
    return Totals(row.recipe, row.tree, crafts, stock)
end

function E.CraftsLeave(row, n)
    local batch = row.batch
    if not (row.tree and batch and n >= 2 and n % batch == 0) then return nil end
    return n * row.S - math.ceil(n * (row.F_b + row.M_b) / batch)
end

---------------------------------------------------------------------------
-- Judging: pay at most, groups, reasons
---------------------------------------------------------------------------
-- "Leaves at least" steps of the counts (copper).
E.LEAVE_STEPS = { 0, 500, 1000, 2000, 5000 }

local GROUP_ORDER = { "earns", "falls", "unjudged", "never" }

-- Why a recipe that sells for nothing cannot be judged. An auction price that
-- is absent or too old may be the reason; else nobody pays for the item.
local function NoSaleReason(R, ctx, sale)
    if ctx.mode == "disenchant" then
        local side = sale.side or { why = "unknown" }
        local missing = side.missing
        if missing then
            return { kind = missing.kind, itemId = missing.itemId, days = missing.days, outcome = true }
        end
        return { kind = "noDisenchant", why = side.why, itemId = R.output }
    end
    if sale.note == "no auction price" then
        return { kind = "noPrice", itemId = R.output, crafted = true }
    end
    if sale.note == "too old" then
        return { kind = "old", itemId = R.output, days = ctx.market(R.output).ageDays }
    end
    return { kind = "noVendor", itemId = R.output }
end

-- The first bound reagent the stock does not cover for one batch: fewer crafts can
-- cost more each than the figures say, and more of it cannot be had.
local function ShortBound(R, tree, ctx)
    local itemId = E.Need(R, tree, Batch(tree), ctx.stock).short[1]
    return itemId and { kind = "bound", itemId = itemId }
end

-- The one reason a recipe cannot be judged (the most basic first), or nil.
local function Reason(R, ctx, sale, tree)
    local missing = tree.missing
    if sale.loading then return { kind = "loading", itemId = sale.loading } end
    if missing and missing.kind == "loading" then return missing end
    if sale.S <= 0 then return NoSaleReason(R, ctx, sale) end
    if missing and missing.kind == "noPrice" then return missing end
    return ShortBound(R, tree, ctx) or missing
end

-- The tree of a recipe and the reason it cannot be judged, if any. A maker whose
-- bound reagent is not owned makes nothing: then its product is to be bought.
local function TreeAndReason(R, ctx, sale)
    local tree = E.Tree(R, ctx)
    local reason = Reason(R, ctx, sale, tree)
    local barred = {}   -- [itemId] = true: bound reagents no maker may use
    local buying = setmetatable({ barred = barred }, { __index = ctx })
    local other, bought = reason, tree
    while other and other.kind == "bound" and not barred[other.itemId] do
        barred[other.itemId] = true
        bought = E.Tree(R, buying)
        other = Reason(R, buying, sale, bought)
    end
    if other and (other.kind == "bound" or other.kind == "noPrice") then return tree, reason end
    return bought, other
end

-- The figures of a recipe whose market reagents have room to pay for.
local function PayAtMost(row, tree, ctx)
    local batch, F_b, M_b = row.batch, row.F_b, row.M_b
    local budget = row.S_b - row.Z_b - F_b
    row.room = budget / M_b
    local atPay = F_b
    for _, item in ipairs(row.items) do
        if item.kind == "market" then
            local n = BatchUnits(item.units, batch)
            item.payAll = math.floor(budget * item.price / M_b)
            item.never = math.floor((row.S_b - F_b) * item.price / M_b)
            item.paySingle = math.floor((budget - (M_b - n * item.price)) / n)
            atPay = atPay + n * item.payAll
        end
    end
    row.leavesAtPay = row.S - math.ceil(atPay / batch)
    for i, made in ipairs(tree.made) do
        if not tree.mixed[made.itemId] and not ctx.bound(ctx.facts(made.itemId)) then
            local most = E.Add(made.fixedPart, E.Mul(Frac(budget, M_b), made.marketPart))
            row.made[i].orBuy = math.floor(Value(most))
        end
    end
end

-- What a craft leaves with every disagreeing reagent at the dearer of its two
-- prices, and which reagents those are.
local function Dispute(row, tree)
    local cost, disputed = row.F_b + row.M_b, {}
    for _, leaf in ipairs(tree.leaves) do
        local info = leaf.info
        local dearer = leaf.kind == "market" and info.disagree and info.dearer and math.ceil(info.dearer)
        if dearer and dearer > leaf.price then
            cost = cost + BatchUnits(leaf.units, row.batch) * (dearer - leaf.price)
            disputed[#disputed + 1] = leaf.itemId
        end
    end
    if #disputed == 0 then return end
    row.disputed, row.leavesDearer = disputed, row.S - math.ceil(cost / row.batch)
end

-- Where a row that can be judged belongs when a craft is to leave `minLeave` (its Z_b).
local function GroupOf(row, minLeave)
    if row.leaves >= minLeave then return "earns" end
    return (row.M_b == 0 or row.S_b - row.Z_b - row.F_b <= 0) and "never" or "falls"
end

-- The reagents of a tree as a row lists them: `items` (bought or bound) and `made`.
local function Listed(tree, ctx)
    local items, mades = {}, {}
    for i, leaf in ipairs(tree.leaves) do
        items[i] = { itemId = leaf.itemId, units = leaf.units, kind = leaf.kind, info = leaf.info,
                     price = leaf.price, have = ctx.stock[leaf.itemId] or 0 }
    end
    for i, made in ipairs(tree.made) do
        mades[i] = { itemId = made.itemId, maker = made.maker, units = made.units }
    end
    return items, mades
end

local function CraftCost(batch, F_b, M_b) return math.ceil((F_b + M_b) / batch) end

-- `row.costs` (see the header) of a recipe that sells for nothing in ctx.mode; nil, and
-- what it is, when something else is wrong with it too; nil when no way of selling brings
-- anything.
local function CostsUnsold(R, ctx, row)
    local auction, side = row.auction, row.disenchant
    -- (the auction sale is never under the vendor's)
    if not (auction and auction.S > 0 or side and side.S > 0) then return nil end
    local tree, reason = TreeAndReason(R, ctx, { S = 1 })
    if reason then return nil, reason end
    local items, made = Listed(tree, ctx)
    local cost = E.Cost(tree)
    return { tree = tree, choices = tree.choices, layout = E.Layout(R, tree, items, made, ctx.stock),
             batch = cost.batch, F_b = cost.F_b, M_b = cost.M_b, C = CraftCost(cost.batch, cost.F_b, cost.M_b) }
end

local function JudgeRecipe(R, ctx)
    local row = { recipe = R, items = {}, made = {} }
    row.tags = {
        cooldown = R.cooldown and true or false,
        range = R.qmin and R.qmax and R.qmax > R.qmin and { R.qmin, R.qmax } or nil,
        needs = R.needs,
        disagree = false,
    }
    -- An odd recipe may lack its output or a reagent: nothing of it is worked out.
    if R.odd then
        row.stockCrafts = 0
        row.group, row.reason = "unjudged", { kind = "odd", odd = R.odd }
        return row
    end

    local sale = E.Sale(R, ctx)
    local tree, reason = TreeAndReason(R, ctx, sale)
    row.S, row.vendorS, row.saleNote, row.saleInfo = sale.S, sale.vendorS, sale.note, sale.info
    row.auction, row.choices = AuctionSale(R, ctx), tree.choices
    row.disenchant = sale.side
    if not sale.loading and ctx.mode ~= "disenchant" then
        row.disenchant = DisenchantSale(R, ctx, ctx.facts(R.output), sale.vendorS)
    end
    row.tags.disagree = sale.disagree
    row.items, row.made = Listed(tree, ctx)
    row.layout = E.Layout(R, tree, row.items, row.made, ctx.stock)
    row.stockCrafts = E.StockCrafts(R, tree, ctx.stock)

    row.reason = reason
    if reason then
        row.group = "unjudged"
        if sale.S == 0 and reason.kind ~= "loading" then row.costs, row.costsReason = CostsUnsold(R, ctx, row) end
        return row
    end

    local Z, cost = ctx.minLeave, E.Cost(tree)
    local batch, F_b, M_b = cost.batch, cost.F_b, cost.M_b
    row.batch, row.F_b, row.M_b, row.tree = batch, F_b, M_b, tree
    row.S_b, row.Z_b = batch * row.S, batch * Z
    row.C = CraftCost(batch, F_b, M_b)
    row.leaves = row.S - row.C
    Dispute(row, tree)
    if batch > 1 then row.tags.batch = batch end
    row.boundCrafts = BoundCrafts(R, tree, ctx.stock)
    if ctx.crafts then row.totals = E.RowTotals(row, ctx.crafts, ctx.stock) end

    local kept = 100 - ctx.cutPercent
    if M_b * kept > row.S_b * 100 then
        row.sellInstead = { reagents = math.floor(M_b * kept / (100 * batch)), craft = row.S }
    end

    row.group = GroupOf(row, Z)
    if row.group == "never" then return row end
    if M_b > 0 then PayAtMost(row, tree, ctx) end

    if row.group == "falls" then
        row.above = {}
        for _, item in ipairs(row.items) do
            if item.payAll and item.price > item.payAll then row.above[#row.above + 1] = item.itemId end
        end
    end
    return row
end

-- Rows of one group: a sale price two sources disagree on goes last, then the
-- higher `field` first (without one: by name), then by recipe id.
local function SortRows(rows, field)
    table.sort(rows, function(a, b)
        if a.tags.disagree ~= b.tags.disagree then return b.tags.disagree end
        if field then
            if a[field] ~= b[field] then return a[field] > b[field] end
        else
            local nameA, nameB = a.recipe.name or "", b.recipe.name or ""
            if nameA ~= nameB then return nameA < nameB end
        end
        return a.recipe.id < b.recipe.id
    end)
end

function E.JudgeOne(id, ctx)
    local R = ctx.recipes[id]
    if not R then return nil end
    ctx.judging = id
    local row = JudgeRecipe(R, ctx)
    ctx.judging = nil
    row.orderOnly = ctx.orderOnly and ctx.orderOnly[id] or nil
    return row
end

-- `rows` holds the groups one after another; `counts[n]` is how many judged recipes leave at
-- least n copper a craft today, those of ctx.orderOnly not among them.
function E.Group(judged, ctx)
    local groups = { earns = {}, falls = {}, unjudged = {}, never = {} }
    local counts = {}
    for _, step in ipairs(E.LEAVE_STEPS) do counts[step] = 0 end

    for _, row in ipairs(judged) do
        table.insert(groups[row.group], row)
        if row.group ~= "unjudged" and not row.orderOnly then
            for _, step in ipairs(E.LEAVE_STEPS) do
                if row.leaves >= step then counts[step] = counts[step] + 1 end
            end
        end
    end

    SortRows(groups.earns, "leaves")
    SortRows(groups.falls, "room")
    SortRows(groups.unjudged)
    SortRows(groups.never)

    local rows = {}
    for _, name in ipairs(GROUP_ORDER) do
        for _, row in ipairs(groups[name]) do rows[#rows + 1] = row end
    end
    return { rows = rows, groups = groups, counts = counts, recipes = ctx.recipes }
end

-- What a craft costs and leaves does not depend on minLeave, so neither does anything the
-- copy says of that. Its group, `room` and `Z_b` are those of the new amount, and so is a
-- plan built from it (ProfitPlan). Not worked out again: the pay-at-most figures of its
-- reagents and `above`.
function E.Regroup(row, minLeave)
    -- (Hundreds of rows at every change of a price, before anything can be drawn.)
    if row.group == "unjudged" or row.Z_b == row.batch * minLeave then return setmetatable({}, { __index = row }) end
    local copy = {}
    for k, v in pairs(row) do copy[k] = v end
    copy.Z_b = row.batch * minLeave
    copy.group, copy.above = GroupOf(copy, minLeave), nil
    copy.room = row.M_b > 0 and copy.group ~= "never" and (row.S_b - copy.Z_b - row.F_b) / row.M_b or nil
    return copy
end

-- The row as if its craft were sold another way (mode "vendor" | "auction" | "disenchant"),
-- whatever the mode it was judged in: what it sells for, leaves, its group and `Z_b`; so also a
-- plan built from it (ProfitPlan). nil without that sale and for a row whose cost is not known.
-- A row without figures that has `costs` is sold with those and has no reason then (false): it
-- was never held against an amount to leave, so that needs `minLeave` (nil without it). A row
-- with figures keeps its own amount, and `minLeave` is not read. Not worked out again: what
-- else speaks of the sale of `row` (saleInfo, saleNote, its tags, leavesDearer, sellInstead), the
-- pay-at-most figures of its reagents, `room` and `above`; from `costs` also `items`, `made`
-- and what a row without figures lacks.
function E.SoldAs(row, mode, minLeave)
    local costs
    if row.group == "unjudged" then
        costs = row.costs
        if not (costs and minLeave) then return nil end
    end
    local S = row.vendorS
    if mode == "auction" then
        S = row.auction and row.auction.S
    elseif mode == "disenchant" then
        S = row.disenchant and row.disenchant.S
    end
    if not S or S <= 0 then return nil end
    if S == row.S then return row end
    local sold = { S = S }
    if costs then
        for key, value in pairs(costs) do sold[key] = value end
        sold.Z_b, sold.reason = costs.batch * minLeave, false
    end
    setmetatable(sold, { __index = row })
    sold.S_b, sold.leaves = sold.batch * S, S - sold.C
    sold.group = GroupOf(sold, sold.Z_b / sold.batch)
    return sold
end

function E.Judge(ctx)
    local rows = {}
    for _, id in ipairs(ctx.judge) do rows[#rows + 1] = E.JudgeOne(id, ctx) end
    return E.Group(rows, ctx)
end
