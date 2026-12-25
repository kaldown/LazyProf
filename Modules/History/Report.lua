-- Modules/History/Report.lua
-- What is shown of the history: the lines in an item's tooltip and the text of
-- /lp diag sales. Pure: costs and records in, lines of text out. It tells what was
-- recorded and one figure, the lowest price that gives a cost back; it warns of nothing
-- and judges nothing. (Shown by Core/Init.lua: StartItemTooltip, RunSalesDiagnostic.)
--
--   Report.Tooltip(facts, nameOf, bound) -> { { title, color }, { left, right, color }, ... } | nil
--       the title and the rows under it; color = { r, g, b } of the title or of `right`
--       facts   HistoryCosts.Of's answer, nil without a crafted unit left (no line then)
--       nameOf(itemId) -> name | nil
--       bound   the item cannot be put up at auction (it binds when picked up): its cost
--               alone, no price to list at
--     Copper is rounded to the nearest one where it is a cost, but a cost over 0 never to
--     0. The price to list at is
--     worked out from the exact cost of the dearest unit and rounded up (LowestPrice), so
--     95% of it is never less than that cost.
--
--   Report.Sales(records, costs, notes, opts) -> { line, ... }
--       records  History:Records(), the oldest first
--       costs    the cost state of opts.house (History:Costs)
--       notes    Recorder:Notes()
--       opts = { now = server time, house = auction house key | nil, nameOf,
--                reason = why the history cannot be written | nil }
--     1. How many records, since when, and whose auction house's costs are meant.
--     2. A line for each item he crafted or put up, by name; an item only bought has none.
--        Records of another auction house make lines of their own, which name it. A record
--        that has a name alone counts for the item of that name when there is just one.
--        sold ... for: what came of the sales after the cut, without the deposit that came
--        back. "about" when the mail had no invoice: a deposit may be in it. earned: that
--        less the cost, over the sales whose cost is known; "about" with an estimate in it.
--        The line under it: the units still in the costs, as the tooltip tells of them.
--     3. The last 40 records in words. 4. The notes of this session as they are.
--   A value a damaged save has wrong counts as one that is absent.
local ADDON_NAME, LazyProf = ...

local Report = {}
LazyProf.HistoryReport = Report

local LAST = 40    -- records told in words
local DAY = 86400

---------------------------------------------------------------------------
-- Values and words
---------------------------------------------------------------------------
-- A number of units or copper, else nil.
local function Num(value)
    return type(value) == "number" and value >= 0 and value < 1e15 and value or nil
end

local function Str(value)
    return type(value) == "string" and value ~= "" and value or nil
end

local function Time(value)
    value = Num(value)
    return value and value < 1e11 and value or nil
end

-- An amount to the nearest copper; below zero with a "-".
local function Money(copper)
    local whole = math.floor(math.abs(copper) + 0.5)
    return (copper < 0 and whole > 0 and "-" or "") .. LazyProf.Utils.FormatMoney(whole)
end

local function About(copper, about)
    return (about and "about " or "") .. Money(copper)
end

local function Plural(n, word)
    return n .. " " .. word .. (n == 1 and "" or "s")
end

-- Why a cost is not known.
local function NoPrice(lacks, nameOf)
    return "no price for " .. (Num(lacks) and Str(nameOf(lacks)) or "a reagent")
end

-- "28g 40s to 29g 12s"; nil when the cost is not known.
local function Cost(facts)
    if not facts.high then return nil end
    -- (A part of a copper is not nothing.)
    local function Each(copper) return Money(copper > 0 and math.max(copper, 1) or 0) end
    local low, high = Each(facts.low), Each(facts.high)
    return (facts.about and "about " or "") .. (low == high and high or low .. " to " .. high)
end

-- "crafted for 28g 40s to 29g 12s", or why that is not known.
local function CraftedFor(facts, nameOf)
    local cost = Cost(facts)
    if not cost then return nil, "cost not known (" .. NoPrice(facts.lacks, nameOf) .. ")" end
    return "crafted for " .. cost
end

---------------------------------------------------------------------------
-- The tooltip
---------------------------------------------------------------------------
local BLUE, WHITE, GREEN, GREY = { 0.45, 0.75, 1 }, { 1, 1, 1 }, { 0.4, 1, 0.4 }, { 0.7, 0.7, 0.7 }

function Report.Tooltip(facts, nameOf, bound)
    if not facts then return nil end
    local rows = { { title = "LazyProf", color = BLUE } }
    local function Row(left, right, color) rows[#rows + 1] = { left = left, right = right, color = color } end
    local cost = Cost(facts)
    if cost then
        Row("Crafted for", cost, WHITE)
        local price = LazyProf.HistoryCosts.LowestPrice(facts.high)
        if price > 0 and not bound then
            Row("List for at least (" .. LazyProf.ProfitView.CutPercent() .. "% cut)", Money(price), GREEN)
        end
    else
        Row("Crafted for", "not known (" .. NoPrice(facts.lacks, nameOf) .. ")", GREY)
    end
    local last = Time(facts.last)
    if last then Row("Last crafted", date("%Y-%m-%d %H:%M", last), GREY) end
    return rows
end

---------------------------------------------------------------------------
-- A line an item
---------------------------------------------------------------------------
local IN_LINE = { craft = "crafted", list = "listed", sold = "sold", expired = "expired", cancelled = "cancelled" }

-- What came of a sale after the cut, without the deposit; true when a deposit may be in it.
local function Received(record)
    local price, cut, received = Num(record.price), Num(record.cut), Num(record.received)
    if price and cut and cut <= price then return price - cut, false end
    local deposit = Num(record.deposit)
    if received and deposit and deposit <= received then return received - deposit, false end
    return received, received ~= nil
end

local function AddSale(group, record)
    local received, about = Received(record)
    local cost = Num(record.cost)
    group.sales = group.sales + 1
    if received then
        group.received, group.receivedAbout = (group.received or 0) + received, group.receivedAbout or about
    else
        group.receivedLacks = true
    end
    if received and cost then
        group.earned = (group.earned or 0) + received - cost
        group.earnedAbout = group.earnedAbout or about or record.costAbout == true
    else
        group.costless = group.costless + 1
    end
end

-- [name] = the one item recorded under it, false when there are more.
local function ItemsByName(records)
    local items = {}
    for _, record in ipairs(records) do
        local name, item = Str(record.name), Num(record.item)
        if name and item then
            if items[name] == nil then items[name] = item elseif items[name] ~= item then items[name] = false end
        end
    end
    return items
end

local function Groups(records, opts)
    local groups, byKey, byName = {}, {}, ItemsByName(records)
    for _, record in ipairs(records) do
        local name, item, house = Str(record.name), Num(record.item), Str(record.house)
        item = item or name and byName[name] or nil
        if IN_LINE[record.kind] and (item or name) then
            local key = tostring(item or name) .. "\n" .. type(item) .. "\n" .. (house or "")
            local group = byKey[key]
            if not group then
                group = { key = key, item = item, mine = house == opts.house, units = {}, lacks = {}, sales = 0, costless = 0,
                          name = item and Str(opts.nameOf(item)) or name or "item " .. item }
                if not group.mine then group.name = group.name .. " (" .. (house or "auction house not known") .. ")" end
                byKey[key] = group
                groups[#groups + 1] = group
            end
            local units = Num(record.units)
            group.units[record.kind] = (group.units[record.kind] or 0) + (units or 0)
            if not units then group.lacks[record.kind] = true end
            if record.kind == "sold" then AddSale(group, record) end
        end
    end
    table.sort(groups, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.key < b.key
    end)
    return groups
end

local function SaleText(group)
    local got
    if group.received then
        got = About(group.received, group.receivedAbout) .. (group.receivedLacks and " and an unknown amount" or "")
    else
        got = "an unknown amount"
    end
    local earned = "not known"
    if group.earned then
        earned = About(group.earned, group.earnedAbout)
            .. (group.costless > 0 and ", not known for " .. Plural(group.costless, "sale") or "")
    end
    return " for " .. got .. " (earned " .. earned .. ")"
end

local function ItemLine(group)
    local parts = {}
    for _, kind in ipairs({ "craft", "list", "sold", "expired", "cancelled" }) do
        local units, lacks = group.units[kind] or 0, group.lacks[kind]
        if units > 0 or lacks then
            parts[#parts + 1] = IN_LINE[kind] .. " " .. (units > 0 and units or "")
                .. (lacks and (units > 0 and " and " or "") .. "an unknown number" or "")
                .. (kind == "sold" and SaleText(group) or "")
        end
    end
    return parts[1] and group.name .. ": " .. table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- A record in words
---------------------------------------------------------------------------
-- "2 x Blue Leggings", "Blue Leggings (units not known)"
local function What(record, nameOf)
    local item, units = Num(record.item), Num(record.units)
    local name = Str(record.name) or item and (Str(nameOf(item)) or "item " .. item)
    if not name then
        local recipe = Num(record.recipe)
        return recipe and "recipe " .. recipe or "something without a name"
    end
    return units and units .. " x " .. name or name .. " (units not known)"
end

-- text .. amount when the amount is there.
local function Add(parts, before, copper, after)
    if Num(copper) then parts[#parts + 1] = before .. Money(copper) .. (after or "") end
end

local SELL_TO = { auction = ", to sell at auction", vendor = ", to sell to a vendor" }

local function Materials(spent, nameOf)
    spent = type(spent) == "table" and spent or {}
    local parts = {}
    for _, part in ipairs(type(spent.parts) == "table" and spent.parts or {}) do
        if type(part) == "table" and Num(part.n) then
            local item, copper = Num(part.item), Num(part.copper)
            parts[#parts + 1] = part.n .. " x " .. (item and (Str(nameOf(item)) or "item " .. item) or "an unknown item")
                .. " " .. (copper and Money(copper) or "not known")
        end
    end
    local list, copper = table.concat(parts, ", "), Num(spent.copper)
    if copper then return About(copper, spent.about == true) .. (parts[1] and " (" .. list .. ")" or "") end
    return "not known (" .. NoPrice(spent.lacks, nameOf) .. (parts[1] and "; " .. list or "") .. ")"
end

local WORDS = {}

function WORDS.craft(record, nameOf)
    local crafts, days = Num(record.crafts), Num(record.listingDays)
    local text = "crafted " .. What(record, nameOf) .. " (" .. (crafts and Plural(crafts, "craft") or "crafts not known")
        .. (record.order == true and ", counted in the order" .. (SELL_TO[record.sellTo] or "") or "")
        .. "): materials " .. Materials(record.spent, nameOf)
    local then_ = {}
    Add(then_, "one craft ", record.cost)
    Add(then_, "a vendor pays ", record.vendor, " each")
    Add(then_, "the auction price ", record.listing,
        " each" .. (days and days > 0 and " (" .. Plural(days, "day") .. " old)" or ""))
    return text .. (then_[1] and "; at that time: " .. table.concat(then_, ", ") or "")
end

function WORDS.buy(record, nameOf)
    local parts = {}
    Add(parts, " for ", record.paid)
    if not parts[1] then parts[1] = ", price not known" end
    Add(parts, ", max price ", record.max)
    return "bought " .. What(record, nameOf) .. table.concat(parts)
end

function WORDS.list(record, nameOf)
    local parts, duration, auction = {}, Num(record.duration), Num(record.auction)
    Add(parts, " at ", record.price, " each")
    Add(parts, ", bid ", record.bid)
    if duration then parts[#parts + 1] = ", duration " .. duration .. " of 3" end
    Add(parts, ", deposit ", record.deposit)
    if auction then parts[#parts + 1] = ", auction " .. auction end
    return "listed " .. What(record, nameOf) .. table.concat(parts)
end

function WORDS.sold(record, nameOf)
    local parts, cost = {}, Num(record.cost)
    Add(parts, " for ", record.price)
    Add(parts, ", cut ", record.cut)
    Add(parts, ", deposit back ", record.deposit)
    Add(parts, ", received ", record.received)
    return "sold " .. What(record, nameOf) .. table.concat(parts)
        .. (cost and "; cost " .. About(cost, record.costAbout == true) or "; cost not known")
end

local function Words(record, nameOf)
    local time, say = Time(record.time), WORDS[record.kind]
    return (time and date("%Y-%m-%d %H:%M", time) or "time not known") .. " "
        .. (say and say(record, nameOf) or record.kind .. ": " .. What(record, nameOf))
end

---------------------------------------------------------------------------
-- The report
---------------------------------------------------------------------------
local function Head(records, opts)
    if opts.reason then return "sales: " .. opts.reason end
    if not records[1] then return "sales: nothing recorded yet." end
    local oldest
    for _, record in ipairs(records) do
        local time = Time(record.time)
        if time and time < (oldest or math.huge) then oldest = time end
    end
    return "sales: " .. Plural(#records, "record") .. (oldest and " since " .. date("%Y-%m-%d", oldest)
        .. " (" .. Plural(math.max(0, math.floor((opts.now - oldest) / DAY)), "day") .. ")" or "")
end

function Report.Sales(records, costs, notes, opts)
    local house = opts.house or nil
    opts = { now = opts.now, house = house, nameOf = opts.nameOf, reason = opts.reason }
    local lines = { Head(records, opts), "auction house: " .. (house or "not known, so no cost is kept") }
    local function add(line) lines[#lines + 1] = line end

    if records[1] then
        local items = {}
        for _, group in ipairs(Groups(records, opts)) do
            local line = ItemLine(group)
            if line then items[#items + 1] = { line = line, group = group } end
        end
        add("")
        add("== Items you crafted or put up (" .. #items .. ") ==")
        for _, item in ipairs(items) do
            add(item.line)
            local facts = item.group.mine and item.group.item and LazyProf.HistoryCosts.Of(costs, item.group.item)
            if facts then
                local cost, unknown = CraftedFor(facts, opts.nameOf)
                add("  not sold or used yet, as far as recorded: " .. facts.n .. ", " .. (cost or unknown))
            end
        end
        add("")
        add("== The last " .. LAST .. " records (oldest first) ==")
        for i = math.max(1, #records - LAST + 1), #records do add(Words(records[i], opts.nameOf)) end
    end

    add("")
    add("== What the game said this session (the last 40, oldest first) ==")
    if not notes[1] then add("nothing yet") end
    for _, note in ipairs(notes) do add(note) end
    return lines
end
