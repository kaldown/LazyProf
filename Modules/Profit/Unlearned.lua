-- Modules/Profit/Unlearned.lua
-- Recipes the character has not learned: which of them count on the profit tab, how each
-- can be had and what that costs, and the lines that say so.
-- Pure: no game function; the recipes, the settings and every answer about the world
-- arrive as arguments. Reads Constants (PROFIT_PROOF) and, when a line is written,
-- LazyProf.ProfitReport.Money. A recipe needs no skill thresholds and no learn skill.
--
--   U.Resolve(ctx) -> take, counts
--   U.Facts(recipe, ask) -> facts
--   U.Gold(facts) -> copper | nil       the lowest known gold cost of a way: 0 for a pattern
--                                       owned; nil when none is known (a currency is no gold)
--   U.Lines(facts, ctx) -> { { text, itemId = pattern | nil }, ... }
--   U.Short(facts, ctx) -> the first line's text; it lacks the payback when the cheapest way
--                                       is the second line (unless ctx.cheapest)
--
-- U.Resolve, ctx = {
--   on        recipes not learned are shown at all,
--   recipes   = { [id] = recipe }, the profession's book,
--   learned   = { [id] = true },
--   data      = { [id] = bundled recipe }, read for its `source`,
--   order     = { [id] = true }, recipes the shopping order needs,
--   currency  = recipes sold only for a currency count,
--   blocked(bundled recipe) -> bool     needs a specialization the character lacks,
--   offered(id) -> bool                 a trainer who was visited offered it,
--   inStock(itemId) -> bool             the pattern is owned,
--   buyable(itemId) -> bool             it has an auction price recent enough to buy at,
--   seenAtAuction(itemId) -> bool       it has an auction record of any age }
-- take[id] = what proves that the recipe can be had: "data" (the source's certainty),
--   "trainer", "stock", "auction", or "order": it counts only because the order needs it.
-- A recipe counts when the data has it, no specialization keeps it away, it is not sold
-- for a currency alone (unless those count, or the pattern is owned or buyable), and
-- something proves it. The questions are asked in that order and only as far as needed;
-- the auction records come last.
-- One the order needs always counts, whatever the answers. Switched off, only those of the
-- order count, and no question is asked at all.
-- counts = { listed = recipes of the book not learned, taken, and why the others were left
--   out: specialization, currency, unproven, notInData }. Switched on, the last five add up
--   to `listed`: a recipe kept for the order counts as taken and not under the reason that
--   would have left it out. Switched off, only `listed` and `taken` are filled.
--
-- U.Facts takes the bundled recipe, or the book's when the data has none, and
-- ask = { location(itemId) -> { type = "bags" | "bank" | "mail" | "alt" | other, character } | nil,
--         auction(itemId) -> price | nil, source, ageDays, lastSeenDays      a price only when it
--                            is recent enough to buy at; else the age of the old record,
--         fee(id) -> what a visited trainer charged | nil,
--         offered(id) -> bool   optional: a visited trainer offered it }
-- facts = { id, name, skill = the skill it is learned at | nil, ways = { way, ... },
--           lastSeenDays = age of the auction record when there is no current price }
-- way = { kind, itemId = pattern | nil, cost = copper | nil when not known (never 0), and by kind:
--   stock       location
--   auction     source, ageDays (nil: not told)
--   trainer     trainer = its name | nil for any trainer of the profession
--   vendor      -
--   currency    currency = { name, amount }, at a vendor
--   reputation  faction, level, currency | nil
--   starter     comes with the profession: no pattern, no cost
--   quest, drop, unknown }
-- In this order: owned, at auction, a trainer seen offering it (where the data names another
-- source), the data's own source.
--
-- U.Lines, ctx = { nameOf(itemId) -> name | nil while it loads, profession = its name,
--   skill = the character's | nil, leaves = copper one craft leaves | nil,
--   cheapest = true: of the ways only the one U.Gold counts, when a gold cost is known }.
-- At most two ways, the second led by "Or: "; a source that is not known is no second way.
-- "Paid back after N crafts." stands with the way it is counted for, the cheapest one.
-- Then the skill, when the character's is too low.
local ADDON_NAME, LazyProf = ...

local U = {}
LazyProf.ProfitUnlearned = U

local MAX_WAYS = 2

-- A cost of 0 in the data stands for one nobody recorded.
local function Known(copper)
    return type(copper) == "number" and copper > 0 and copper or nil
end

---------------------------------------------------------------------------
-- Which recipes count
---------------------------------------------------------------------------
local function ProvenByData(source)
    local proof = LazyProf.Constants.PROFIT_PROOF[source.certainty or ""]
    return proof == true or (proof == "notClassic" and not source.classic)
end

local function OnlyForCurrency(source)
    return (source.type == "vendor" or source.type == "reputation")
        and source.currency ~= nil and not Known(source.cost)
end

-- What proves the recipe, or nil and the count it is left out under.
local function Proof(id, ctx)
    local recipe = ctx.data[id]
    if not recipe then return nil, "notInData" end
    if ctx.blocked(recipe) then return nil, "specialization" end

    local source = recipe.source or {}
    local pattern = source.itemId
    local owned, buyable
    if OnlyForCurrency(source) and not ctx.currency then
        owned = pattern and ctx.inStock(pattern)
        buyable = pattern and not owned and ctx.buyable(pattern)
        if not (owned or buyable) then return nil, "currency" end
    end

    if ProvenByData(source) then return "data" end
    if ctx.offered(id) then return "trainer" end
    if pattern then
        if owned or ctx.inStock(pattern) then return "stock" end
        if buyable or ctx.seenAtAuction(pattern) then return "auction" end
    end
    return nil, "unproven"
end

function U.Resolve(ctx)
    local take = {}
    local counts = { listed = 0, taken = 0, specialization = 0, currency = 0, unproven = 0, notInData = 0 }
    for id in pairs(ctx.recipes) do
        if not ctx.learned[id] then
            counts.listed = counts.listed + 1
            local proof, reason
            if ctx.on then proof, reason = Proof(id, ctx) end
            if not proof and ctx.order[id] then proof = "order" end
            if proof then
                take[id] = proof
                counts.taken = counts.taken + 1
            elseif reason then
                counts[reason] = counts[reason] + 1
            end
        end
    end
    return take, counts
end

---------------------------------------------------------------------------
-- How to get one
---------------------------------------------------------------------------
-- The bundled data's source types; any other has no words of its own.
local KINDS = { trainer = "trainer", vendor = "vendor", reputation = "reputation", quest = "quest",
                drop = "drop", world_drop = "drop", starter = "starter" }

function U.Facts(recipe, ask)
    local source = recipe.source or {}
    local pattern = source.itemId
    local facts = { id = recipe.id, name = recipe.name, skill = recipe.skillRequired, ways = {} }
    local function Add(way) facts.ways[#facts.ways + 1] = way end

    if pattern then
        local location = ask.location(pattern)
        if location then Add({ kind = "stock", itemId = pattern, location = location }) end
        local price, from, ageDays, lastSeenDays = ask.auction(pattern)
        if Known(price) then
            Add({ kind = "auction", itemId = pattern, cost = price, source = from, ageDays = ageDays })
        else
            facts.lastSeenDays = lastSeenDays
        end
    end

    local kind = KINDS[source.type or ""] or "unknown"
    local fee = Known(ask.fee(recipe.id))
    if kind ~= "trainer" and (fee or (ask.offered and ask.offered(recipe.id))) then
        Add({ kind = "trainer", cost = fee })
    end

    local way = { kind = kind, itemId = kind ~= "starter" and pattern or nil }
    if kind == "trainer" then
        way.cost = Known(source.trainingCost) or Known(source.cost) or fee
        local name = source.npcName
        if name and not name:find("^Any ") then way.trainer = name end
    elseif kind == "vendor" or kind == "reputation" then
        way.cost = Known(source.cost)
        if OnlyForCurrency(source) then
            way.currency = source.currency
            if kind == "vendor" then way.kind = "currency" end
        end
        way.faction, way.level = source.factionName, source.level
    end
    Add(way)
    return facts
end

-- The way with the lowest known gold cost, and that cost.
local function Cheapest(facts)
    local best, gold
    for _, way in ipairs(facts.ways) do
        local cost = way.cost
        if way.kind == "stock" then cost = 0 end
        if cost and (not gold or cost < gold) then best, gold = way, cost end
    end
    return best, gold
end

function U.Gold(facts)
    local _, gold = Cheapest(facts)
    return gold
end

---------------------------------------------------------------------------
-- The lines
---------------------------------------------------------------------------
local function DaysAgo(days)
    if days <= 0 then return "today" end
    return days == 1 and "1 day ago" or days .. " days ago"
end

local function StockText(location)
    local where
    if location.type == "bags" or location.type == "bank" or location.type == "mail" then
        where = "in your " .. location.type
    elseif location.type == "alt" then
        where = "on your alt " .. tostring(location.character)
    end
    return (where and "The pattern is " .. where or "You already own the pattern") .. ": use it to learn the recipe."
end

-- "<pattern>, <price> <place>." or, without a price, "<pattern> <place>, price not known."
local function SoldText(pattern, way, place)
    local currency = way.currency
    local price
    if way.cost then
        price = LazyProf.ProfitReport.Money(way.cost)
    elseif currency and Known(currency.amount) then
        price = currency.amount .. " " .. tostring(currency.name)
    end
    if price then return pattern .. ", " .. price .. " " .. place .. "." end
    if currency and currency.name then place = place .. " for " .. currency.name end
    return pattern .. " " .. place .. ", price not known."
end

local function WayText(way, ctx)
    if way.kind == "stock" then return StockText(way.location) end
    if way.kind == "starter" then return "Comes with the profession." end
    if way.kind == "trainer" then
        local who = "any " .. ctx.profession .. " trainer"
        if way.trainer == "Special trainer" then
            who = "a special trainer"   -- the data's words for a trainer it cannot name
        elseif way.trainer then
            who = way.trainer
        end
        return "Taught by " .. who .. ", " .. (way.cost and LazyProf.ProfitReport.Money(way.cost) or "fee not known") .. "."
    end

    -- An item's name says itself what it is ("Pattern: ...", "Plans: ...").
    local pattern = way.itemId and (ctx.nameOf(way.itemId) or "The pattern")
    if way.kind == "unknown" then
        return (pattern and pattern .. ". " or "") .. "Where it comes from is not known yet."
    end
    pattern = pattern or "The recipe"
    if way.kind == "auction" then
        local seen = tostring(way.source) .. (way.ageDays and ", " .. DaysAgo(way.ageDays) or "")
        return SoldText(pattern, way, "at the auction house (" .. seen .. ")")
    elseif way.kind == "reputation" then
        return SoldText(pattern, way, "from " .. (way.faction or "a faction") .. (way.level and " at " .. way.level or ""))
    elseif way.kind == "quest" then
        return pattern .. " is a quest reward."
    elseif way.kind == "drop" then
        return pattern .. " is a drop."
    end
    return SoldText(pattern, way, "at a vendor")
end

local function PaybackText(gold, leaves)
    local crafts = math.ceil(gold / leaves)
    return " Paid back after " .. crafts .. (crafts == 1 and " craft." or " crafts.")
end

function U.Lines(facts, ctx)
    local lines = {}
    local best, gold = Cheapest(facts)
    local owned = facts.ways[1] and facts.ways[1].kind == "stock"
    for _, way in ipairs(ctx.cheapest and best and { best } or facts.ways) do
        if #lines == MAX_WAYS then break end
        if #lines == 0 or way.kind ~= "unknown" then
            local text = (#lines > 0 and "Or: " or "") .. WayText(way, ctx)
            if facts.lastSeenDays and way.itemId and not owned then
                text = text .. " Last seen at the auction house " .. DaysAgo(facts.lastSeenDays) .. "."
            end
            if way == best and gold > 0 and ctx.leaves and ctx.leaves > 0 then
                text = text .. PaybackText(gold, ctx.leaves)
            end
            lines[#lines + 1] = { text = text, itemId = way.itemId }
        end
    end
    if facts.skill and ctx.skill and ctx.skill < facts.skill then
        lines[#lines + 1] = { text = "Needs " .. ctx.profession .. " " .. facts.skill .. " (you have " .. ctx.skill .. ")." }
    end
    return lines
end

function U.Short(facts, ctx)
    return U.Lines(facts, ctx)[1].text
end
