-- scripts/lib/profitworld.lua
--
-- The world the profit suites share: Wild Leather Leggings and Wild Leather Vest,
-- the hide both can be made with, their prices and what the player owns. Every
-- price is an auction price of the day.
--
--   local World = require("scripts.lib.profitworld")
--   World.judge(overrides) -> result, rowsById, ctx   the engine's answer (E.Judge)
--   World.ctx(overrides)   -> what E.Judge takes
--   World.priceOf(ctx)     -> function(itemId) -> copper, kind (nil without a usable price)
--   World.priceNow(ctx)    -> the same, and as a third value what Profit.PriceNow gives
--   World.state(overrides) -> state, rowsById, ctx    an "ok" state as Profit:TabState gives it;
--                             overrides also `scan` (default: no time noted, prices of the day),
--                             `breakdown`, `names`
--   World.engine           -> the engine the world is judged with
--   World.bands            -> what gear disenchants into (ProfitDisenchantData.bands)
--   World.recipe(id, output, yield, { { itemId, count }, ... }, extra), World.market(copper, ageDays),
--   World.toLearn(source, answers) -> what the `toLearn` of a recipe is, for `extra`: its bundled
--       data has this `source`, `answers` (location, auction, fee) are ProfitUnlearned.Facts' ask;
--       answers.skill, .name, .profKey (default leatherworking). Its `asked` counts Facts() calls
--   World.fixed(copper), World.LEGGINGS, World.VEST, World.HIDE, World.STOCK, World.NAMES
--
-- overrides (all optional): `recipes` = a list of recipes known besides the three;
-- `prices`, `sales` (the auction side of crafted items) and `facts`, by item, laid over
-- the world's own (false = none: no price, item data still loading); `mode`, `minLeave`,
-- `judge`, `stock`, `crafts` replace the world's.
-- `facts` may also carry quality, level and class (without them an item is no gear and
-- disenchants into nothing); `materials` = PriceInfo by item of what disenchanting gives (an
-- item it does not name has no price; `prices` are not read for it); `enchanting` = true: the
-- character has Enchanting.
local M = {}

local addon = {}
assert(loadfile("Modules/Profit/Items.lua"))("LazyProf", addon)
assert(loadfile("Modules/Profit/DisenchantData.lua"))("LazyProf", addon)
assert(loadfile("Modules/Profit/Disenchant.lua"))("LazyProf", addon)
assert(loadfile("Modules/Profit/Engine.lua"))("LazyProf", addon)
assert(loadfile("Modules/Profit/Unlearned.lua"))("LazyProf", addon)
M.engine = addon.ProfitEngine
M.bands = addon.ProfitDisenchantData.bands

function M.toLearn(source, answers)
    answers = answers or {}
    local function None() end
    local toLearn = { proof = "data", profKey = answers.profKey or "leatherworking", asked = 0 }
    local bundled = { id = 1, name = answers.name, skillRequired = answers.skill, source = source }
    function toLearn.Facts()
        toLearn.asked = toLearn.asked + 1
        return addon.ProfitUnlearned.Facts(bundled, { location = answers.location or None,
            auction = answers.auction or None, fee = answers.fee or None })
    end
    return toLearn
end

function M.market(price, ageDays)
    ageDays = ageDays or 0
    return { kind = "market", price = price, source = "Auctionator", ageDays = ageDays,
             tooOld = ageDays >= 3, disagree = false }
end

function M.fixed(price)
    return { kind = "fixed", price = price, source = "vendor", tooOld = false, disagree = false }
end

local NONE = { kind = "none", source = "none", tooOld = false, disagree = false }

function M.recipe(id, output, yield, reagents, extra)
    local R = { id = id, name = "Recipe " .. id, learned = true, output = output, qmin = yield, qmax = yield,
                reagents = {} }
    for i, pair in ipairs(reagents) do R.reagents[i] = { itemId = pair[1], count = pair[2] } end
    for key, value in pairs(extra or {}) do R[key] = value end
    return R
end

M.LEGGINGS = M.recipe(10572, 8212, 1, { { 4304, 16 }, { 8153, 2 }, { 8172, 2 } }, { name = "Wild Leather Leggings" })
M.VEST = M.recipe(10544, 8211, 1, { { 4304, 12 }, { 8153, 2 }, { 8172, 1 } }, { name = "Wild Leather Vest" })
M.HIDE = M.recipe(10482, 8172, 1, { { 8171, 1 }, { 8150, 1 } }, { name = "Cured Thick Hide" })

M.NAMES = {
    [4304] = "Thick Leather", [8153] = "Wildvine", [8172] = "Cured Thick Hide", [8171] = "Thick Hide",
    [8150] = "Deeprock Salt", [8212] = "Wild Leather Leggings", [8211] = "Wild Leather Vest",
}

M.STOCK = { [4304] = 103, [8150] = 18 }

local PRICES = {
    [4304] = M.market(350), [8153] = M.market(28), [8171] = M.market(568), [8150] = M.market(279),
    [8172] = M.market(990),
}
local FACTS = { [8212] = { sell = 11585, bind = 0 }, [8211] = { sell = 8002, bind = 0 } }

-- What `over` says of an item, else what `base` says; false in `over` means none.
local function Laid(base, over)
    return function(itemId)
        local value = over and over[itemId]
        if value ~= nil then return value or nil end
        return base[itemId]
    end
end

function M.ctx(overrides)
    local o = overrides or {}
    local recipes = {}
    for _, R in ipairs({ M.LEGGINGS, M.VEST, M.HIDE }) do recipes[R.id] = R end
    for _, R in ipairs(o.recipes or {}) do recipes[R.id] = R end
    local prices, sales, facts = Laid(PRICES, o.prices), Laid({}, o.sales), Laid(FACTS, o.facts)
    return {
        mode = o.mode or "vendor", minLeave = o.minLeave or 1000, cutPercent = 5, staleDays = 3,
        recipes = recipes, judge = o.judge or { M.LEGGINGS.id, M.VEST.id },
        price = function(itemId) return prices(itemId) or NONE end,
        market = function(itemId) return sales(itemId) or NONE end,
        facts = function(itemId)
            if o.facts and o.facts[itemId] == false then return nil end
            return facts(itemId) or { sell = 0, bind = 0 }
        end,
        bound = function(f) return f ~= nil and f.bind == 1 end,
        stock = o.stock or M.STOCK, crafts = o.crafts,
        disenchant = function(itemId, f) return addon.ProfitDisenchant.Of(itemId, f, o.enchanting) end,
        material = function(itemId) return o.materials and o.materials[itemId] or NONE end,
    }
end

function M.judge(overrides)
    local ctx = M.ctx(overrides)
    local result, byId = M.engine.Judge(ctx), {}
    for _, row in ipairs(result.rows) do byId[row.recipe.id] = row end
    return result, byId, ctx
end

function M.priceOf(ctx)
    return function(itemId)
        local facts = ctx.facts(itemId)
        if facts and ctx.bound(facts) then return facts.sell, "bound" end
        local info = ctx.price(itemId)
        if info.kind == "none" or info.tooOld then return nil end
        return math.ceil(info.price), info.kind
    end
end

function M.priceNow(ctx)
    local priceOf = M.priceOf(ctx)
    return function(itemId)
        local price, kind = priceOf(itemId)
        if not ctx.facts(itemId) then return nil, "none", { kind = "none", old = false } end
        local info = ctx.price(itemId)
        local old = price == nil and info.tooOld
        kind = kind or old and info.kind or "none"
        return price, kind, { price = price, kind = kind, info = info, old = old }
    end
end

function M.state(overrides)
    local o = overrides or {}
    local result, byId, ctx = M.judge(o)
    local function Names(itemId) return o.names and o.names[itemId] or M.NAMES[itemId] or "Item " .. itemId end
    return { kind = "ok", result = result, stock = ctx.stock, breakdown = o.breakdown, profKey = "leatherworking",
             head = { mode = ctx.mode, minLeave = ctx.minLeave, names = Names, scan = o.scan or { age = 0 } } },
        byId, ctx
end

return M
