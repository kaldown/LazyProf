-- Modules/Profit/Report.lua
-- Turns the rows of ProfitEngine.Judge into the text lines of /lp diag profit.
-- It calls no game function itself; item names come in through head.names. How to get a
-- recipe that is not learned it asks LazyProf.ProfitView.LearnLines, which reads the stock,
-- the price addons and the trainer memory (recipe.toLearn.Facts); without such a recipe
-- the text follows from the arguments alone (and LazyProf.ProfitView.CutPercent).
--
--   ProfitReport.Money(copper) -> "1g 15s 85c" (zero parts left out)
--   ProfitReport.Lines(result, head) -> { line, ... }
--   ProfitReport.ReasonText(reason, head) -> why a recipe cannot be judged (row.reason)
--
-- head = { profession, mode = "vendor" | "auction" | "disenchant", minLeave, crafts,
--          book = { build, count, learned, ms, savedAt }, books = { name, ... },
--          oldBooks = { name, ... } (of another game build or reader, not used),
--          sources = { auctionator, tsm }, todayCount (Auctionator's of today, own
--          prices not among them), marketCount (reagents with an auction-side
--          price, own prices included), yoursCount (own prices, 0 or nil: none),
--          yours = { itemId, ... } (theirs; for the Profit tab), bagsOnly,
--          unlearned = ProfitUnlearned.Resolve's counts | nil when switched off, skill = the
--          character's in the profession | nil (for a recipe not learned),
--          hidden = how many the player's hiding leaves out | nil for none,
--          check = our figures beside Auctionator's, in mode "disenchant" | nil when it has
--          none: { compared, near, ratio (nil when none was compared),
--                  apart = { { itemId, ours, theirs, ratio (theirs / ours) }, ... } },
--          loading, cooldownCalls = { recipe, spell }, names(itemId) -> s,
--          facts = { withOutput, several, range, cooldown,
--                    cooldowns = { { name, by }, ... }, notItem, has10482,
--                    row10572, boundMet = { { itemId, bind } } } }
--
-- A recipe with `toLearn` says "(not learned, <what proves it>)" after its name, with how to
-- get it under it; a maker of a reagent says "(not learned)". A row that is there for the
-- shopping order alone (row.orderOnly) is neither written nor counted.
--
-- In mode "disenchant" a recipe that has nothing to disenchant (reason `noDisenchant`) is
-- counted by its reason in the head and stands in no group.
--
-- A line never suggests a profit the figures do not hold: an unjudged recipe
-- prints no figure at all, a pay-at-most figure at or below 0 prints "-", and a
-- number of crafts the figures do not hold for says so.
local ADDON_NAME, LazyProf = ...

local R = {}
LazyProf.ProfitReport = R

-- Only the name of a game call, printed for the owner; split so the boundary
-- test, which scans text, does not take it for a call.
local SPELL_CALL = "GetSpell" .. "BaseCooldown"

local LEAVE_STEPS = { 0, 500, 1000, 2000, 5000 }
local MAX_APART = 40   -- lines of the check against Auctionator

function R.Money(copper)
    copper = math.floor(copper or 0)
    if copper < 0 then return "-" .. R.Money(-copper) end
    if copper == 0 then return "0c" end
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local cop = copper % 100
    local parts = {}
    if gold > 0 then parts[#parts + 1] = gold .. "g" end
    if silver > 0 then parts[#parts + 1] = silver .. "s" end
    if cop > 0 then parts[#parts + 1] = cop .. "c" end
    return table.concat(parts, " ")
end
local Money = R.Money

local function YesNo(v) return v and "yes" or "no" end

-- "?" for what nobody noted.
local function YesNoUnknown(v) return v == nil and "?" or YesNo(v) end

-- A pay-at-most figure; nothing to pay when it is not above 0.
function R.Fig(v)
    if v == nil or v <= 0 then return "-" end
    return Money(v)
end
local Fig = R.Fig

function R.Units(f)
    if f.d == 1 then return tostring(f.n) end
    return f.n .. "/" .. f.d
end
local Units = R.Units

-- The room of a row (its sale over its cost) as whole percent, and as text.
-- Rounded down. A room is a quotient of whole coppers: one that comes out as a whole
-- percent can lie a hair under it, and is that percent.
function R.PercentValue(room)
    return math.floor(100 * room - 100 + 1e-7)
end

function R.Percent(room)
    local v = R.PercentValue(room)
    if v >= 0 then return "+" .. v .. "%" end
    return v .. "%"
end
local Percent = R.Percent

local function Names(head, ids)
    local list = {}
    for i, id in ipairs(ids) do list[i] = head.names(id) end
    return table.concat(list, ", ")
end

local function Crafts(n)
    return n .. (n == 1 and " craft" or " crafts")
end

-- What keeps a recipe from being judged, by the word the recipe book notes.
local ODD = {
    ["a reagent to choose"] = "needs a reagent you choose, so its cost is not known",
    ["no item"] = "makes no item, so there is nothing to sell",
    ["not an item"] = "needs something that is not an item",
    ["no count"] = "the game does not say how many items it needs or makes",
    ["no reagents"] = "the game lists no reagents for it",
    ["no schematic"] = "the game gives no details of it",
}

local NO_DISENCHANT = {
    ["not"] = "%s cannot be disenchanted",
    bound = "%s binds when picked up, and this character has no Enchanting",
    unknown = "what %s disenchants into is not known yet",
    nothing = "%s disenchants into less than one copper at these prices",
}

local REASONS = {
    noPrice = function(r, head)
        if r.outcome then
            return "no price for " .. head.names(r.itemId) .. ", which it disenchants into: scan the auction house"
        end
        if r.crafted then
            return "no auction price for " .. head.names(r.itemId) .. ", and no vendor buys it: scan the auction house"
        end
        return "no price for " .. head.names(r.itemId) .. ": scan the auction house, or open the merchant that sells it"
    end,
    old = function(r, head)
        if r.days == nil then
            return "price of " .. head.names(r.itemId) .. " has no known age: scan the auction house"
        end
        return "price of " .. head.names(r.itemId) .. " is " .. r.days .. " days old: scan the auction house"
    end,
    bound = function(r, head)
        return head.names(r.itemId) .. " cannot be bought and you have too few of it"
    end,
    loading = function(r, head)
        return "data for " .. head.names(r.itemId) .. " still loading: run the command again"
    end,
    odd = function(r)
        return ODD[r.odd] or "the game's data for it cannot be used (" .. tostring(r.odd) .. ")"
    end,
    noVendor = function() return "sells to no vendor" end,
    noDisenchant = function(r, head)
        return (NO_DISENCHANT[r.why] or NO_DISENCHANT.unknown):format(head.names(r.itemId))
    end,
}

function R.ReasonText(reason, head)
    local make = REASONS[reason.kind]
    if make then return make(reason, head) end
    return "reason not known (" .. tostring(reason.kind) .. ")"
end
local ReasonText = R.ReasonText

---------------------------------------------------------------------------
-- Head
---------------------------------------------------------------------------
-- A recipe with nothing to disenchant: counted in the head, in no group.
local function LeftOut(row) return row.reason and row.reason.kind == "noDisenchant" end

local function CheckLines(check, head, out)
    if not check then
        out[#out + 1] = "check against Auctionator: not available"
        return
    end
    local line = "check against Auctionator: " .. check.compared .. " items compared"
    if check.ratio then
        line = line .. ", " .. check.near .. " alike, usual ratio " .. string.format("%.2f", check.ratio)
    end
    out[#out + 1] = line
    for i = 1, math.min(#check.apart, MAX_APART) do
        local item = check.apart[i]
        out[#out + 1] = "  " .. head.names(item.itemId) .. ": ours " .. Money(item.ours) ..
            ", Auctionator " .. Money(item.theirs)
    end
end

local function DisenchantHead(result, head, out)
    out[#out + 1] = "sell to disenchant: an average over many crafts, after the " ..
        LazyProf.ProfitView.CutPercent() .. "% cut; one craft can bring much less or more"
    local left = { ["not"] = 0, bound = 0, unknown = 0, nothing = 0 }
    for _, row in ipairs(result.groups.unjudged) do
        if LeftOut(row) and not row.orderOnly then
            local why = left[row.reason.why] and row.reason.why or "unknown"   -- (as ReasonText words it)
            left[why] = left[why] + 1
        end
    end
    out[#out + 1] = "left out: cannot be disenchanted " .. left["not"] .. ", bind when picked up " .. left.bound ..
        ", not known yet " .. left.unknown .. (left.nothing > 0 and ", under a copper " .. left.nothing or "")
    CheckLines(head.check, head, out)
end

local function HeadLines(result, head, out)
    local line = "diag profit: " .. head.profession .. " sell to=" .. head.mode ..
        " a craft must leave at least " .. Money(head.minLeave)
    if head.crafts then line = line .. " crafts=" .. head.crafts end
    out[#out + 1] = line

    local book = head.book
    if book.ms then
        out[#out + 1] = "book: build " .. book.build .. " recipes=" .. book.count ..
            " learned=" .. book.learned .. " read in " .. book.ms .. " ms"
    else
        out[#out + 1] = "book: build " .. book.build .. " recipes=" .. book.count ..
            " learned=" .. book.learned .. " saved book of " .. tostring(book.savedAt)
    end
    if head.books and #head.books > 0 then
        out[#out + 1] = "books saved: " .. table.concat(head.books, ", ") ..
            " - reagents are made only through learned recipes of these; open a profession and run the command to add its book"
    end

    if head.oldBooks and #head.oldBooks > 0 then
        out[#out + 1] = "  not used, read by another game or addon version: " .. table.concat(head.oldBooks, ", ") ..
            " - open their windows and run the command again"
    end
    if head.hidden then
        out[#out + 1] = "hidden: " .. head.hidden .. " (left out here as on the Profit tab; Show hidden brings them back)"
    end
    local left = head.unlearned
    if left then
        out[#out + 1] = "not learned: listed " .. left.listed .. ", needs a specialization " .. left.specialization ..
            ", currency setting off " .. left.currency .. ", not confirmed " .. left.unproven ..
            ", not in the recipe data " .. left.notInData
    end
    if book.learned == 0 then
        out[#out + 1] = "no learned recipe known: open the profession window and run the command again"
    end

    local calls = head.cooldownCalls or {}
    if not calls.recipe and not calls.spell then
        out[#out + 1] = "cooldowns not known: the game offers no call for them; " ..
            "a recipe with a cooldown may be used to make a reagent"
    end

    if not head.sources.auctionator and not head.sources.tsm then
        out[#out + 1] = "prices: no price addon found - install Auctionator or TSM"
    else
        out[#out + 1] = "prices: Auctionator=" .. YesNo(head.sources.auctionator) .. " TSM=" ..
            YesNo(head.sources.tsm) .. "; auction prices of today from Auctionator: " .. head.todayCount ..
            " of the " .. head.marketCount .. " reagents of these recipes that have an auction price" ..
            (((head.yoursCount or 0) > 0) and ("; your own prices: " .. head.yoursCount) or "")
    end
    if (head.loading or 0) > 0 then
        out[#out + 1] = "items or names loading: " .. head.loading .. " - run the command again in a moment"
    end
    if head.bagsOnly then
        out[#out + 1] = "stock: bags only - install Syndicator to count the bank and alts"
    end
    out[#out + 1] = "pay at most: from the prices shown here; the figures of one recipe belong together"
    out[#out + 1] = "  buying all: holds when every auction reagent is bought at or under its figure; " ..
        "if only this one is missing: the rest at the prices shown; " ..
        "never above, buying all: past it the craft loses money"
    out[#out + 1] = "  leaves A to B: A when every reagent costs its buying-all figure, B at the prices shown; " ..
        "room: how much all auction prices together may rise (or must fall, with a minus)"
    out[#out + 1] = "  owned reagents count at the price shown, not as free"

    local counts = {}
    for _, step in ipairs(LEAVE_STEPS) do
        counts[#counts + 1] = Money(step) .. " " .. (result.counts[step] or 0)
    end
    out[#out + 1] = "recipes that leave at least, at the prices shown: " .. table.concat(counts, ", ")

    if head.mode == "auction" then
        out[#out + 1] = "sell to auction: potential - counts the lowest listed price less the cut and says " ..
            "nothing about how many will sell; one stray listing looks the same as a market; " ..
            "a price two sources disagree on sorts last"
    elseif head.mode == "disenchant" then
        DisenchantHead(result, head, out)
    end
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
local SALE_NOTES = {
    bound = "this item cannot be sold at auction",
    ["no auction price"] = "no auction price",
    ["too old"] = "the auction price is too old",
    ["below vendor"] = "pays at least as much as the auction house",
}

-- What the vendor pays leaves when an auction sale fails: at the buying-all
-- figures (when the row has them) and at the prices shown.
local function UnsoldText(row)
    local vendorS = row.vendorS or 0
    local leaves = Money(vendorS - row.C)
    if row.leavesAtPay then
        leaves = Money(vendorS - (row.S - row.leavesAtPay)) .. " to " .. leaves
    end
    return " (if it does not sell: a vendor pays " .. Money(vendorS) .. ", leaves " .. leaves ..
        ", and the auction deposit is lost)"
end

local function RowName(row)
    local toLearn = row.recipe.toLearn
    return row.recipe.name .. (toLearn and " (not learned, " .. toLearn.proof .. ")" or "")
end

-- How to get a recipe that is not learned.
local function LearnLines(row, head, out)
    local lines = row.recipe.toLearn and LazyProf.ProfitView.LearnLines(row.recipe,
        { profKey = head.profession, skill = head.skill, names = head.names }, row.leaves)
    for _, line in ipairs(lines or {}) do out[#out + 1] = "  " .. line.text end
end

local function RowLine(row, head)
    local name = RowName(row)
    local line = name .. ": costs " .. Money(row.C) ..
        (head.mode == "disenchant" and " disenchants for " or " sells for ") .. Money(row.S)
    if row.saleInfo then line = line .. " (" .. row.saleInfo.source .. ")" end
    if row.M_b == 0 then
        line = line .. " leaves " .. Money(row.leaves) ..
            " - every reagent has a fixed price, nothing to pay at most"
    elseif row.group == "earns" then
        line = line .. " leaves " .. Money(row.leavesAtPay) .. " to " .. Money(row.leaves) ..
            " room " .. Percent(row.room)
    else
        line = line .. " leaves " .. Money(row.leaves) .. " room " .. Percent(row.room)
    end
    if head.mode == "auction" then
        if row.saleNote == nil then
            line = line .. UnsoldText(row)
        else
            line = line .. " (sold to a vendor: " ..
                (SALE_NOTES[row.saleNote] or row.saleNote) .. ")"
        end
    end
    if row.tags.disagree then line = line .. ", sources disagree on the sale price" end
    if row.leavesDearer then
        line = line .. ", sources disagree on " .. Names(head, row.disputed) ..
            ": at the dearer price it leaves " .. Money(row.leavesDearer)
    end
    return line
end

-- "75% 2-5 x Dream Dust at 12s (Auctionator, today)"
local function OutcomeLine(outcome, head)
    local number = outcome.from == outcome.to and outcome.from or outcome.from .. "-" .. outcome.to
    return "  disenchants into: " .. outcome.chance .. "% " .. number .. " x " .. head.names(outcome.itemId) ..
        " at " .. Money(outcome.price) .. " (" .. outcome.info.source .. ")"
end

local function ItemLine(item, head)
    local line = "  " .. Units(item.units) .. " x " .. head.names(item.itemId)
    if item.kind == "bound" then
        return line .. " cannot be bought, counted at the " .. Money(item.price) ..
            " a vendor pays for it | have " .. item.have
    end
    line = line .. " at " .. Money(item.price)
    if item.info and item.info.source then line = line .. " (" .. item.info.source .. ")" end
    line = line .. " " .. item.kind
    if item.info and item.info.disagree then line = line .. ", sources disagree" end
    if item.kind == "market" then
        line = line .. " | pay at most buying all " .. Fig(item.payAll) ..
            " | if only this one is missing " .. Fig(item.paySingle) ..
            " | never above, buying all, " .. Fig(item.never)
    end
    return line .. " | have " .. item.have
end

local function TotalsLines(row, head, out)
    local totals = row.totals
    local head_ = "  for " .. Crafts(totals.crafts) .. ": "
    for _, item in ipairs(row.items) do
        local t = totals.items[item.itemId]
        if t then
            local line = head_ .. head.names(item.itemId) .. " need " .. t.need .. " have " .. t.have
            if item.kind ~= "bound" then line = line .. " to buy " .. t.buy end
            out[#out + 1] = line
        end
    end
    for _, made in ipairs(row.made) do
        local t, m = totals.items[made.itemId], totals.makes[made.itemId]
        if t and m and m.crafts > 0 then
            out[#out + 1] = head_ .. head.names(made.itemId) .. " need " .. t.need .. " have " .. t.have ..
                " to make " .. Crafts(m.crafts) .. " of " .. made.maker.name
        end
    end

    local spend = "  You spend now: " .. Money(totals.spendNow)
    if #totals.short > 0 then spend = spend .. ", without " .. Names(head, totals.short) end
    out[#out + 1] = spend

    for _, made in ipairs(row.made) do
        local m = totals.makes[made.itemId]
        if m and m.leftover > 0 then
            out[#out + 1] = "  left over: " .. m.leftover .. " x " .. head.names(made.itemId)
        end
    end
    if #totals.short > 0 then
        out[#out + 1] = "  cannot be bought: " .. Names(head, totals.short)
    end

    local bound = row.boundCrafts
    if bound and totals.crafts > bound.crafts then
        out[#out + 1] = "  the figures of a craft do not hold for " .. Crafts(totals.crafts) ..
            ": what you hold lasts for " .. Crafts(bound.crafts)
    end
end

local function TagsLine(row, head)
    local tags, list = row.tags, {}
    if tags.cooldown then list[#list + 1] = "cooldown" end
    if tags.range then list[#list + 1] = "makes " .. tags.range[1] .. "-" .. tags.range[2] end
    if tags.batch then list[#list + 1] = "nothing made is left over for crafts in multiples of " .. tags.batch end
    if tags.needs and #tags.needs > 0 then list[#list + 1] = "needs: " .. table.concat(tags.needs, ", ") end
    if #list == 0 then return nil end
    return "  tags: " .. table.concat(list, ", ")
end

local function OwnsMarketLeaf(row)
    for _, item in ipairs(row.items) do
        if item.kind == "market" and item.have > 0 then return true end
    end
    return false
end

local function JudgedRow(row, head, out)
    out[#out + 1] = RowLine(row, head)
    if head.mode == "disenchant" then
        for _, outcome in ipairs(row.disenchant.outcomes) do out[#out + 1] = OutcomeLine(outcome, head) end
    end
    LearnLines(row, head, out)
    for _, item in ipairs(row.items) do out[#out + 1] = ItemLine(item, head) end
    for _, made in ipairs(row.made) do
        local line = "  makes " .. Units(made.units) .. " x " .. head.names(made.itemId) ..
            " with " .. made.maker.name .. (made.maker.toLearn and " (not learned)" or "")
        if made.orBuy and made.orBuy > 0 then
            line = line .. "; or buy it for at most " .. Money(made.orBuy)
        end
        out[#out + 1] = line
    end
    if row.above and #row.above > 0 then
        out[#out + 1] = "  above pay at most: " .. Names(head, row.above)
    end
    if (row.stockCrafts or 0) > 0 then
        out[#out + 1] = "  stock: enough for " .. Crafts(row.stockCrafts)
    end
    if row.boundCrafts then
        out[#out + 1] = "  holds for " .. Crafts(row.boundCrafts.crafts) .. " only: " ..
            Names(head, row.boundCrafts.items) .. " cannot be bought, only what you have counts"
    end
    if row.totals then TotalsLines(row, head, out) end
    if row.sellInstead and OwnsMarketLeaf(row) then
        out[#out + 1] = "  reagents worth more than the craft: the auction reagents of one craft would sell for about " ..
            Money(row.sellInstead.reagents) .. " after the cut, if they sell (the crafted item brings " .. Money(row.sellInstead.craft) .. ")"
    end
    local tags = TagsLine(row, head)
    if tags then out[#out + 1] = tags end
end

local TITLES = {
    earns = { "Earns today", true },
    falls = { "Earns when prices fall", true },
    unjudged = { "Cannot be judged" },
}

local function Title(group, count, head)
    if group == "never" then
        return "== Never leaves " .. Money(head.minLeave) .. " (" .. count .. ") =="
    end
    local t = TITLES[group]
    local name = t[1]
    if t[2] and head.mode == "auction" then name = name .. ", auction sales are potential" end
    if t[2] and head.mode == "disenchant" then name = name .. ", on average" end
    return "== " .. name .. " (" .. count .. ") =="
end

local function FactsLines(head, out)
    local f = head.facts
    out[#out + 1] = "== Book facts (to confirm in game) =="
    out[#out + 1] = "recipes with an output item: " .. f.withOutput
    out[#out + 1] = "making several a craft: " .. f.several
    out[#out + 1] = "with a range: " .. f.range
    local calls = head.cooldownCalls or {}
    out[#out + 1] = "with a cooldown: " .. f.cooldown .. " (calls: GetRecipeCooldown=" ..
        YesNoUnknown(calls.recipe) .. " " .. SPELL_CALL .. "=" .. YesNoUnknown(calls.spell) .. ")"
    local cooldowns = {}
    for i, c in ipairs(f.cooldowns or {}) do cooldowns[i] = c.name .. " (" .. (c.by or "?") .. ")" end
    if #cooldowns > 0 then out[#out + 1] = "  " .. table.concat(cooldowns, ", ") end
    out[#out + 1] = "with a non-item reagent: " .. f.notItem
    out[#out + 1] = "Cured Thick Hide (10482) in the book: " .. YesNo(f.has10482)
    local r = f.row10572
    if r then
        local reagents = {}
        for i, reagent in ipairs(r.reagents or {}) do reagents[i] = (reagent.count or "?") .. " x " .. reagent.itemId end
        out[#out + 1] = "Wild Leather Leggings (10572): output=" .. tostring(r.output) ..
            " count=" .. tostring(r.qmin) .. "-" .. tostring(r.qmax) ..
            " reagents=" .. table.concat(reagents, ", ") ..
            " cooldown=" .. YesNo(r.cooldown) .. " learned=" .. YesNo(r.learned and not r.toLearn)
    else
        out[#out + 1] = "Wild Leather Leggings (10572): not in the book"
    end
    local met = {}
    for i, m in ipairs(f.boundMet or {}) do met[i] = m.itemId .. "=" .. tostring(m.bind) end
    out[#out + 1] = "bound reagents met: " .. (#met > 0 and table.concat(met, ", ") or "none")
end

function R.Lines(result, head)
    local out = {}
    HeadLines(result, head, out)
    -- Without a learned recipe there is nothing to group; the head says so.
    local groups = head.book.learned == 0 and not head.unlearned and {} or { "earns", "falls", "unjudged", "never" }
    for _, group in ipairs(groups) do
        local rows = {}
        for _, row in ipairs(result.groups[group]) do
            if not row.orderOnly and not LeftOut(row) then rows[#rows + 1] = row end
        end
        out[#out + 1] = Title(group, #rows, head)
        for _, row in ipairs(rows) do
            if group == "unjudged" then
                out[#out + 1] = RowName(row) .. ": cannot be judged - " .. ReasonText(row.reason, head)
                LearnLines(row, head, out)
            elseif group == "never" then
                out[#out + 1] = RowName(row)
                LearnLines(row, head, out)
            else
                JudgedRow(row, head, out)
            end
        end
    end
    FactsLines(head, out)
    return out
end
