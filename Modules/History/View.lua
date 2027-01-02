-- Modules/History/View.lua
-- What the History tab shows, as plain data: the boxes, the list of items, the story of the
-- chosen one. Pure: a ledger (HistoryLedger) and the session's state in, widget descriptors
-- out; no frame, no price of today, and nothing of the ledger or the records is changed (but
-- for the marks, which L.Figures sets on the ledger).
--
-- It tells figures and nothing else: a figure is exact, says "about", or says "not known"
-- with the reason in its tooltip. The two marks, in orange, are the only judgement: "under
-- cost" on a listing and "over max" on purchases.
--
-- The colours (HV.*): GREEN sold, and an Earned above zero (not in the list of items); RED a loss;
-- BLUE still up; TAN came back; ORANGE a mark; DIM says "not known" and nothing else; SAND all that is
-- said beside a figure: notes, lines under a row, the "-" of what there is none of. A color left out
-- is white, but for what has its own below.
--
--   HV.Columns(sort, reversed) -> columns, sort, "up" | "down"
--       for CreateColumnTitles. sort = item | sold | price | back | earned (without a known
--       one); names from A, all else the most on top; reversed: the other way around
--   HV.Boxes(totals) -> cost        for CreateSumBoxes; totals = L.Totals(ledger). Box keys
--       sale, cost, profit; "-" in all three when no sale has a known cost and nothing was lost
--       (footnotes: SAND)
--   HV.List(ledger, prefs, ui) -> rows, first
--       prefs = { sort, reversed }. rows: RowList `entry` rows with four cells, or one `line`
--       when there is none to show; first: the id of the first item, nil without one. An item
--       without the figure sorted by stands last, whichever way it is sorted
--   HV.Panel(ledger, itemId, ui, have) -> panel | nil (no such item)
--       have = { n, bagsOnly } | nil: what he has now, without what is at auction
--       panel = { name, itemId, view = "listings" | "crafts" | "materials",
--         cells = { { key, number, numberColor, word, note, tooltip }, ... }   the counts, as
--             RowList's row "cells" takes them. key = crafted | listed | up | sold | back |
--             have, in this order; "up" only with a listing that is up, "have" only with `have`.
--             number is text (SAND "about" in it); note: what limits it, or since when
--         marks = "2 listed under cost, 1 purchase over max" | nil   to be shown in ORANGE
--         facts = { { label, text, more, sub, color, tooltip, strong }, ... }   Earned first (strong;
--             not there while nothing has ended), then Sold for, Crafted for, Came back, A sale took
--             more: what belongs beside the text, "(1g 17s 13c a sale)". sub: a small line under
--             it. Both plain. tooltip: { { text }, ... }, as RowList takes it
--         titles = { { key, text, align }, ... }          the four columns of the table
--         rows    RowList rows: `cols` (the first column and three more) of layout "item", in
--                 the first two views "story" (the last column is text, its title align =
--                 "LEFT"), under one of them `line` rows that belong to it (sub = true)
--         foot    a line under the table (SAND), or nil }
--   HV.Views = { { key, text }, ... }   the switch over the table
--   HV.Foot(ledger, most, lost) -> text   how many records of the `most` that are kept
--       (History.MOST_RECORDS), since when, whether it was full before (lost: History:Lost()),
--       and those without a place
--   HV.Matches(name, search) -> bool
--
-- ui = { sel, view, search,             the session's
--        nameOf(itemId) -> name | nil, icon(itemId) -> texture | nil,
--        onRow(itemId) }                a click on an item of the list
local ADDON_NAME, LazyProf = ...

local HV = {}
LazyProf.HistoryView = HV

local WHITE, RED, ORANGE = { 1, 1, 1 }, { 1, 0.3, 0.3 }, { 1, 0.5, 0 }
local TAN = { 0.85, 0.65, 0.35 }   -- came back: neither a loss nor a mark
local GREEN, BLUE = { 0.4, 1, 0.4 }, { 0.45, 0.75, 1 }
local SAND, DIM = { 0.78, 0.73, 0.63 }, { 0.59, 0.57, 0.53 }
HV.RED, HV.ORANGE, HV.TAN, HV.GREEN, HV.BLUE, HV.SAND, HV.DIM = RED, ORANGE, TAN, GREEN, BLUE, SAND, DIM

local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
local UNKNOWN = "not known"

HV.Views = {
    { key = "listings", text = "Listings" },
    { key = "crafts", text = "Crafts" },
    { key = "materials", text = "Materials for one" },
}

local ESTIMATE = "a material had no recorded purchase and counts at that day's auction price"

---------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------
local function Ledger() return LazyProf.HistoryLedger end
local function Money(copper) return LazyProf.HistoryReport.Money(copper) end
local function About(copper, about) return LazyProf.HistoryReport.About(copper, about) end
local function Tab(value) return type(value) == "table" and value or {} end

local function Plural(n, word, words) return n .. " " .. (n == 1 and word or words or word .. "s") end

local function Colored(text, color)
    local function Byte(share) return math.floor(share * 255 + 0.5) end
    return string.format("|cff%02x%02x%02x%s|r", Byte(color[1]), Byte(color[2]), Byte(color[3]), text)
end

local function Thousands(n)
    local text = tostring(n)
    if #text > 3 then text = text:sub(1, -4) .. "," .. text:sub(-3) end
    return text
end

local function Day(time)
    time = LazyProf.HistoryReport.Time(time)
    if not time then return nil end
    local t = date("*t", time)
    return t.day .. " " .. MONTHS[t.month], t
end

local function Moment(time)
    local day, t = Day(time)
    return day and string.format("%s %02d:%02d", day, t.hour, t.min)
end

-- "40 min", "about 3 h" (long: "40 minutes", "3 hours", and the caller says about).
local function Lasted(seconds, long)
    local minutes = math.floor(seconds / 60 + 0.5)
    if minutes < 1 then return long and "under a minute" or "under 1 min" end
    if minutes < 60 then return long and Plural(minutes, "minute") or minutes .. " min" end
    local hours = math.floor(seconds / 3600 + 0.5)
    return long and Plural(hours, "hour") or "about " .. hours .. " h"
end

-- One unit of something: never "0c" for a part of a copper.
local function Each(copper) return Money(copper > 0 and math.max(copper, 1) or 0) end

local function Units(n)
    local tenths = math.floor(n * 10 + 0.5)
    if tenths == 0 then return "under 0.1" end
    return tenths % 10 == 0 and tostring(tenths / 10) or string.format("%.1f", tenths / 10)
end

local function Name(id, ui, known)
    return known or ui.nameOf and ui.nameOf(id) or "Item " .. id
end

local function NoPrice(lacks, ui)
    return LazyProf.HistoryReport.NoPrice(lacks, function(id) return ui.nameOf and ui.nameOf(id) end)
end

-- What was earned: by its sign.
local function SignColor(copper) return copper > 0 and GREEN or copper < 0 and RED or WHITE end

-- A value that says "not known" (or "?") is grey, any other white.
local function KnownColor(text) return (text == UNKNOWN or text:find("?", 1, true)) and DIM or WHITE end

local function Lines(list)
    local lines = {}
    for i, text in ipairs(list) do lines[i] = { text } end
    return #lines > 0 and lines or nil
end

local function Trimmed(text) return ((text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")) end

function HV.Matches(name, search)
    search = Trimmed(search)
    return search == "" or name:lower():find(search, 1, true) ~= nil
end

---------------------------------------------------------------------------
-- The boxes
---------------------------------------------------------------------------
function HV.Boxes(totals)
    local sale = { key = "sale", caption = "Sold for", notes = {} }
    local cost = { key = "cost", caption = "Spent", notes = {} }
    local profit = { key = "profit", caption = "Earned", strong = true, notes = {} }
    local boxes, footnotes = { sale, cost, profit }, {}
    local noCost = totals.noCost
    if totals.sales > 0 or totals.lost > 0 then
        sale.amount, sale.amountColor = About(totals.sold, totals.soldAbout), WHITE
        cost.amount, cost.amountColor = About(totals.crafting + totals.lost, totals.craftingAbout or totals.lostAbout), WHITE
        profit.amount, profit.amountColor = About(totals.earned, totals.earnedAbout), SignColor(totals.earned)
        cost.notes[1] = { label = "crafting", amount = About(totals.crafting, totals.craftingAbout) }
        cost.notes[2] = { label = "deposits lost", amount = About(totals.lost, totals.lostAbout) }
    else
        for _, box in ipairs(boxes) do box.amount, box.amountColor = "-", SAND end
    end
    sale.notes[1] = { text = Plural(totals.sales, "sale") .. ", after the " .. LazyProf.ProfitView.CutPercent() .. "% cut" }
    local since = Day(totals.since)
    if since then profit.notes[1] = { text = "since " .. since } end

    local function Foot(text) footnotes[#footnotes + 1] = { text = text, color = SAND } end
    if noCost.sales > 0 then
        local brought = noCost.unread < noCost.sales and " for " .. About(noCost.copper, noCost.about) or ""
        Foot("and " .. Plural(noCost.sales, "sale") .. brought .. " whose cost is not known"
            .. (noCost.lost > 0 and "; " .. About(noCost.lost, noCost.lostAbout) .. " of deposits lost go with them" or ""))
    end
    if totals.withoutLost > 0 then
        Foot("without " .. Plural(totals.withoutLost, "lost deposit") .. " not known")
    end
    if totals.noFee > 0 then Foot("without " .. Plural(totals.noFee, "cancel fee") .. " not known") end
    return { boxes = boxes, operators = { "-", "=" }, footnotes = footnotes }
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------
local COLUMNS = {
    { key = "item", text = "Item", sortable = true },
    { key = "sold", text = "Sold", sortable = true },
    { key = "price", text = "Usual price", sub = "each", sortable = true,
      tooltip = { "The middle one of your sale prices, before the cut." } },
    { key = "back", text = "Came back", sortable = true, tooltip = { "Auctions that expired or that you cancelled." } },
    { key = "earned", text = "Earned", sortable = true,
      tooltip = { "Sales after the cut, less what the sold ones cost you and the deposits lost." } },
}

function HV.Columns(sort, reversed)
    local columns, shown = {}, "earned"
    for i, column in ipairs(COLUMNS) do
        columns[i] = {}
        for key, value in pairs(column) do columns[i][key] = value end
        if column.key == sort then shown = sort end
    end
    local up = shown == "item"
    if reversed and shown == sort then up = not up end
    return columns, shown, up and "up" or "down"
end

local function Cells(figures)
    local sold, back, price, earned = figures.sold, figures.back, figures.price, figures.earned
    local came = back.expired + back.cancelled
    local ended = sold.sales + came > 0
    local function Cell(text, color) return { text = text, color = color or text ~= "-" and WHITE or SAND } end
    return {
        Cell(sold.sales == 0 and "-" or sold.units .. (sold.uncounted > 0 and "+" or "")),
        price.mid and Cell(About(price.mid, price.about)) or sold.sales > 0 and Cell(UNKNOWN, DIM) or Cell("-"),
        Cell(came > 0 and (back.about and "about " or "") .. came or "-"),
        earned.copper and Cell(About(earned.copper, earned.about), earned.copper < 0 and RED or WHITE)
            or ended and Cell(UNKNOWN, DIM) or Cell("-"),
    }
end

function HV.List(ledger, prefs, ui)
    local _, sort, direction = HV.Columns(prefs.sort, prefs.reversed)
    local entries = {}
    for _, id in ipairs(ledger.ids) do
        local item = ledger.items[id]
        local name = Name(id, ui, item.name)
        if HV.Matches(name, ui.search) then
            local figures = Ledger().Figures(item, ledger)
            entries[#entries + 1] = { id = id, name = name, figures = figures, item = name:lower(),
                sold = figures.sold.sales > 0 and figures.sold.units or nil, price = figures.price.mid,
                back = figures.back.expired + figures.back.cancelled, earned = figures.earned.copper }
        end
    end
    if #entries == 0 then
        local text = #ledger.ids > 0 and "No item here has this in its name."
            or "Nothing here yet. Items you craft and put up for sale show here."
        return { { kind = "line", text = text, color = SAND, wrap = true } }
    end
    table.sort(entries, function(a, b)
        local x, y = a[sort], b[sort]
        if x ~= y then
            if x == nil or y == nil then return y == nil end
            if direction == "up" then return x < y end
            return x > y
        end
        if a.item ~= b.item then return a.item < b.item end
        return a.id < b.id
    end)
    local rows = {}
    for i, entry in ipairs(entries) do
        local id = entry.id
        rows[i] = { kind = "entry", itemId = id, text = entry.name, icon = ui.icon and ui.icon(id) or nil,
            cells = Cells(entry.figures), selected = ui.sel == id,
            onClick = function() if ui.onRow then ui.onRow(id) end end }
    end
    return rows, entries[1].id
end

---------------------------------------------------------------------------
-- The figures of the chosen item
---------------------------------------------------------------------------
local LACKING = "as far as recorded"

local function Weekly(sold)
    if not sold.weekly or sold.units == 0 then return "" end
    if sold.weekly < 1 then return " (less than 1 a week)" end
    return " (about " .. math.floor(sold.weekly + 0.5) .. " a week)"
end

local function CountCells(figures, have)
    local cells, sold, back = {}, figures.sold, figures.back
    local function Add(key, number, word, note, tooltip)
        cells[#cells + 1] = { key = key, number = tostring(number), numberColor = number == "-" and SAND or nil, word = word,
            note = note, tooltip = tooltip }
    end
    Add("crafted", figures.crafted, "Crafted")
    if figures.listed == 0 then
        Add("listed", "-", "Listed", "not recorded")   -- (An item is in the ledger with a listing or an end.)
    else
        Add("listed", figures.listed, "Listed", figures.listedLacks and LACKING or nil)
    end
    if figures.up > 0 then Add("up", figures.up, "Listed now", LACKING) end
    local since, notes = Day(figures.since), {}
    if sold.uncounted > 0 then notes[1] = "and an unknown number" end
    if since then notes[#notes + 1] = "since " .. since end
    local note = (table.concat(notes, ", ") .. Weekly(sold)):gsub("^ ", "")
    Add("sold", sold.units, "Sold", note ~= "" and note or nil,
        sold.uncounted > 0 and Lines({ Plural(sold.uncounted, "mail") .. " did not say how many were sold." }) or nil)
    Add("back", (back.about and Colored("about", SAND) .. " " or "") .. back.expired + back.cancelled, "Came back")
    if have and have.n then Add("have", have.n, "Have now", have.bagsOnly and "(bags only)" or nil) end
    return cells
end

local function Marks(figures)
    local marks = {}
    if figures.under > 0 then marks[1] = figures.under .. " listed under cost" end
    if figures.over > 0 then marks[#marks + 1] = Plural(figures.over, "purchase") .. " over max" end
    return #marks > 0 and table.concat(marks, ", ") or nil
end

local function LostText(lost, apart)
    local parts = {}
    if lost.copper > 0 or lost.unknown == 0 then parts[1] = About(lost.copper, lost.about or apart) end
    if lost.unknown > 0 then parts[#parts + 1] = parts[1] and lost.unknown .. " not known" or UNKNOWN end
    if lost.noFee > 0 then parts[#parts + 1] = Plural(lost.noFee, "cancel fee") .. " not known" end
    return "deposits lost " .. table.concat(parts, ", ")
end

local function BackPrices(prices)
    if not prices then return "listed at: not known" end
    local texts = {}
    for i, one in ipairs(prices) do texts[i] = (one[2] > 1 and one[2] .. " x " or "") .. Each(one[1]) end
    return #texts > 0 and "listed at " .. table.concat(texts, ", ") or nil
end

local function PriceFact(figures)
    local price, sales = figures.price, figures.sold.sales
    if not price.mid then
        return UNKNOWN, DIM, { "The mails of these sales had no invoice that says the price and how many." }
    end
    local low, mid, high = Each(price.low), Each(price.mid), Each(price.high)
    local why = price.about and { Plural(price.missing, "sale") .. " had no invoice that says the price and how many." } or nil
    local about = price.about and "about " or ""
    if low == high then
        return about .. mid .. " each (" .. Plural(sales - price.missing, "sale") .. ")", nil, why
    end
    return "usually " .. about .. mid .. " each (" .. low .. " to " .. high .. ")", nil, why
end

local function TookFact(took)
    if took.known == 0 then
        return UNKNOWN, DIM, { "The game did not say when it sold, or it is not known which listing it was." }
    end
    local sub = took.known < took.of and "known for " .. took.known .. " of " .. took.of or nil
    local low, mid, high = Lasted(took.low, true), Lasted(took.mid, true), Lasted(took.high, true)
    if low == high then return "about " .. mid, nil, nil, sub end
    return "usually about " .. mid .. " (" .. low .. " to " .. high .. ")", nil, nil, sub
end

local function CostFact(cost, ui)
    if not cost.low then
        return cost.mean and About(cost.mean, cost.about) .. " each" or UNKNOWN, not cost.mean and DIM or nil,
            { NoPrice(cost.lacks, ui) }
    end
    local low, high = Each(cost.low), Each(cost.high)
    local text = (cost.about and "about " or "") .. low
    if low ~= high then text = text .. " to " .. high end
    text = text .. " each"
    local why = {}
    if low ~= high and cost.mean then
        text = text .. " (on average " .. Each(cost.mean) .. ")"
        why[1] = cost.ofSold and "On average: what the sold ones cost." or "On average: over all you crafted."
    end
    local sub
    if cost.lacking > 0 then
        why[#why + 1] = "Of " .. Plural(cost.lacking, "craft") .. " the cost is not known: " .. NoPrice(cost.lacks, ui) .. "."
        sub = "without " .. Plural(cost.lacking, "craft") .. " whose cost is not known"
    elseif cost.about then
        sub = "about: " .. ESTIMATE
    end
    return text, nil, why, sub
end

local LOST_WHY = {
    which = "Which listing came back is not known, so neither is its deposit.",
    unrecorded = "The deposit of a listing that came back was not recorded.",
    parts = "How much of its deposit a stack that came back had left is not known.",
}

local function LostWhy(figures, why)
    if figures.lost.unknown == 0 then return end
    for _, one in ipairs({ "which", "unrecorded", "parts" }) do
        if figures.lostWhy[one] then why[#why + 1] = LOST_WHY[one] end
    end
end

local NOT_COUNTED = "A returned mail can be of an auction that is not counted here."

-- -> text, color, why, sub, more
local function EarnedFact(figures)
    local earned, lost, noCost, why, without = figures.earned, figures.lost, figures.noCost, {}, {}
    if lost.unknown > 0 then
        without[1] = Plural(lost.unknown, "lost deposit") .. " that " .. (lost.unknown == 1 and "is" or "are") .. " not known"
        LostWhy(figures, why)
    end
    if lost.noFee > 0 then
        without[#without + 1] = Plural(lost.noFee, "cancel fee") .. " that " .. (lost.noFee == 1 and "is" or "are") .. " not known"
    end
    if noCost.sales > 0 then
        without[#without + 1] = Plural(noCost.sales, "sale")
            .. (noCost.unread < noCost.sales and " for " .. About(noCost.copper, noCost.about) or "") .. " whose cost is not known"
        why[#why + 1] = "A sale counts only when it is known what all its units had cost."
    end
    if earned.craftingAbout then why[#why + 1] = "An estimate is in the cost: " .. ESTIMATE .. "." end
    if earned.sales > 0 and figures.price.missing > 0 then
        why[#why + 1] = "A sale's mail had no invoice: its deposit can be in what it brought."
    end
    if lost.about then why[#why + 1] = "The deposits lost can be some coppers off." end
    if figures.back.several then why[#why + 1] = "Returned mails can be one auction or several." end
    if figures.back.apart then why[#why + 1] = NOT_COUNTED end
    local sub = #without > 0 and "without " .. table.concat(without, ", ") or nil
    if not earned.copper then return UNKNOWN, DIM, why, sub end
    return About(earned.copper, earned.about), SignColor(earned.copper), why, sub,
        earned.sales > 1 and "(" .. Money(earned.each) .. " a sale)" or nil
end

local function Facts(figures, ui)
    local facts, sold, back = {}, figures.sold, figures.back
    local function Add(label, text, color, why, sub, more)
        facts[#facts + 1] = { label = label, text = text, more = more, color = color or WHITE, tooltip = why and Lines(why), sub = sub }
    end
    local came = back.expired + back.cancelled
    if sold.sales + came > 0 then
        Add("Earned", EarnedFact(figures))
        facts[1].strong = true
    end
    if sold.sales > 0 then Add("Sold for", PriceFact(figures)) end
    Add("Crafted for", CostFact(figures.cost, ui))
    if came > 0 then
        local kinds = {}
        if back.expired > 0 then kinds[1] = back.expired .. " expired" end
        if back.cancelled > 0 then kinds[#kinds + 1] = back.cancelled .. " cancelled" end
        local why = {}
        if not figures.backPrices then
            why[1] = "The price of a listing that came back is not known: it was not recorded, or more than one fits."
        end
        LostWhy(figures, why)
        if back.apart then why[#why + 1] = NOT_COUNTED end
        local subs = { LostText(figures.lost, back.apart) }
        subs[2] = BackPrices(figures.backPrices)
        Add("Came back", (back.about and "about " or "") .. table.concat(kinds, ", "), nil, #why > 0 and why or nil, table.concat(subs, "; "))
    end
    if sold.sales > 0 then Add("A sale took", TookFact(figures.took)) end
    return facts
end

---------------------------------------------------------------------------
-- The listings
---------------------------------------------------------------------------
-- What the mails of a character that can have changed places (`either`) have in common ->
-- same(e, field): whether this end has that field whichever of them is its own. For sales
-- also "money": all of it; never of one with a listing while another listing without an end
-- can be the one such a mail is of (CanBeOf), as that one's own is not there to compare. (An
-- end without a listing tells of its own mail, unless a word of the game stands with it that can
-- be another auction's: `apart`.)
local MONEY = { "price", "cut", "deposit", "received", "cost", "costAbout", "units" }

-- Whether the mail of a sale can be of a listing, by what is recorded of both: what is not
-- recorded rules nothing out, nor do the moment and the bid of a listing that is `either`: they
-- can be another row's. taken: when the last mail like it was taken, nil when not known.
local function CanBeOf(e, listing, taken)
    if listing.at and taken and listing.at > taken and not listing.either then return false end
    -- (A single item that was still up when the mail was taken had not sold.)
    if listing.units == 1 and listing.upAt and taken and listing.upAt >= taken then return false end
    local units, price, buyout, bid = e.units, e.price, listing.price, listing.bid
    if not units then return true end
    if listing.units and (units > listing.units or listing.units == 1 and units ~= 1) then return false end
    if type(price) ~= "number" then return true end
    if buyout and price > buyout * units then return false end
    if listing.either then return true end
    if bid and price < bid * units then return false end
    return not buyout or bid ~= nil or price == buyout * units
end

local function Alike(item)
    local first, differs, last, moves = {}, {}, {}, {}
    for _, e in ipairs(item.ends) do
        if e.either and not e.covered then
            local key = tostring(e.char) .. "|" .. e.how
            local one = first[key]
            -- (When one of those that can have changed places has a mail that can be another
            -- auction's, each of them can be the one without its money.)
            if e.apart then moves[key] = true end
            -- (Mails that are alike can have changed places as well: the last one counts.)
            if e.how == "sold" and Ledger().Paid(e) then last[key] = math.max(last[key] or 0, e.taken or math.huge) end
            if not one then
                first[key], differs[key] = e, {}
            else
                for _, field in ipairs(MONEY) do
                    if one[field] ~= e[field] then differs[key][field], differs[key].money = true, true end
                end
            end
        end
    end
    local function Another(e)
        local taken = last[tostring(e.char) .. "|" .. e.how]
        for _, listing in ipairs(item.listings) do
            if listing ~= e.listing and listing.char == e.char and not listing["end"] and CanBeOf(e, listing, taken) then
                return true
            end
        end
        return false
    end
    return function(e, field)
        if field == "money" and (e.apart or e.either and (e.at or e.auction) and moves[tostring(e.char) .. "|" .. e.how]) then return false end
        if field == "money" and e.either and e.listing and Another(e) then return false end
        local set = e.either and differs[tostring(e.char) .. "|" .. e.how]
        return not (set and set[field])
    end
end

-- What a sale left, in words: nil for an auction that came back.
local function SaleLine(same, e)
    if e.how ~= "sold" or e.covered then return nil end
    if not Ledger().Paid(e) then
        return not e.either and "No mail with its money is recorded: it was not taken yet, or LazyProf did not see it." or "Which mail was its money is not known."
    end
    if not same(e, "money") then return "What it earned is not known: its mail can be that of another auction." end
    local brought, about = Ledger().Brought(e)
    local cost = type(e.cost) == "number" and e.cost or nil
    if not (brought and cost) then return "What it earned is not known: its cost is not known." end
    local left = brought - cost
    return (left < 0 and "Lost " or "Earned ") .. About(math.abs(left), about or e.costAbout ~= false)
        .. ": it brought " .. About(brought, about) .. " after the cut and had cost " .. About(cost, e.costAbout ~= false) .. "."
end

-- slack: seconds a listing may seem to have ended before its time.
local function EndText(e, listing, slack)
    local seconds = Ledger().Took(e, slack)
    if e.how == "sold" then return "sold" .. (seconds and " after " .. Lasted(seconds) or ""), GREEN end
    local from = listing or e.known
    if e.how == "expired" then
        -- (It ran its whole time, unless the game said earlier that it was over, as at a
        -- maintenance. A later word only came late.)
        local whole = from and Ledger().SECONDS[from.duration]
        if whole and seconds and whole - seconds > slack then return "expired after " .. Lasted(seconds), TAN end
        return "expired" .. (whole and " after " .. whole / 3600 .. " h" or ""), TAN
    end
    local text = seconds and Lasted(seconds):gsub("^about ", "")
    return "cancelled" .. (text and " after " .. text or ""), TAN
end

-- What came of a listing -> text, color, a line for the hover.
local function Outcome(listing, now, untied, slack)
    local all = listing.ends or listing["end"] and { listing["end"] } or {}
    local last = Ledger().SECONDS[listing.duration]
    last = last and listing.at and listing.at + last
    if #all == 1 and listing["end"] then return EndText(all[1], listing, slack) end
    if #all > 0 then
        -- A stack that sold in parts.
        local units, whole, rest, unsized = 0, true, nil, false
        for _, e in ipairs(all) do
            unsized = unsized or e.unsized
            if e.how ~= "sold" then rest = e.how
            elseif e.units and not e.unsized then units = units + e.units
            elseif not e.covered then whole = false end
            whole = whole and not e.unsized
        end
        local text = whole and units > 0 and units .. " sold" or "a part sold"
        if rest then return text .. ", the rest " .. rest, GREEN end
        if listing["end"] then return "sold in parts", GREEN end
        if unsized then return "sold, all or a part", GREEN, "Its mail can be that of another auction, with another number sold." end
        if listing.state == "up" then return text .. (last and ", listed until " .. Moment(last) or ", still listed"), BLUE end
        return text .. ", the rest not read yet", DIM
    end
    if listing.state == "up" then return last and "listed until " .. Moment(last) or "still listed", BLUE end
    local text = "ended" .. (last and last <= now and " " .. Moment(last) or "")
    if listing.maybe then
        return text .. ", result not known", DIM, "A mail that stands with another auction here can be its own."
    end
    -- (One with a number of its own is none of those the game named by another.)
    local other = untied[tostring(listing.char)]
    if other == "any" or other and (listing.either or not listing.auction) then
        return text .. ", result not known", DIM, "It may be one of the auctions here whose listing is not known."
    end
    return text .. ", result not read yet", DIM, "No mail of it is recorded. Open the mailbox on the character that listed it."
end

local function UnderLine(under)
    return "Listed for " .. Money(under.price) .. ". What you had then cost " .. (under.about and "about " or "") .. "up to "
        .. Each(under.high) .. " each: with the " .. LazyProf.ProfitView.CutPercent() .. "% cut, at least " .. Money(under.floor) .. "."
end

local function ListingTooltip(same, group)
    return function()
        local lines, listing, n = {}, group[1], #group
        if group.under then lines[1] = UnderLine(group.under) end
        if not listing.price and listing.bid then lines[#lines + 1] = "A bid only, no buyout." end
        local deposit = 0
        for _, one in ipairs(group) do deposit = deposit and one.deposit and deposit + one.deposit or nil end
        lines[#lines + 1] = deposit and "Deposit " .. Money(deposit) .. (n > 1 and " for all " .. n or "") or "Deposit not known"
        for _, one in ipairs(group) do
            for _, e in ipairs(one.ends or one["end"] and { one["end"] } or {}) do
                lines[#lines + 1] = SaleLine(same, e)
            end
        end
        if listing.market then
            local days = listing.marketDays
            lines[#lines + 1] = "Auction price when you listed it: " .. Money(listing.market)
                .. (days and days >= 1 and " (" .. Plural(math.floor(days), "day") .. " old)" or "")
        end
        lines[#lines + 1] = group.why
        return Lines(lines)
    end
end

local function Row(when, units, price, result, color, tooltip)
    return { kind = "cols", layout = "story", text = when, color = KnownColor(when), cols = { units, price or UNKNOWN, result },
        colColors = { KnownColor(units), price and WHITE or DIM, color }, tooltip = tooltip }
end

local function Listings(item, now, slack)
    local entries, untied, same = {}, {}, Alike(item)
    for _, e in ipairs(item.ends) do
        -- (One only a list told of can be of a row here as well.)
        if not e.covered and not (e.listing and e.listing.record) then
            local char = tostring(e.char)
            untied[char] = untied[char] == "any" and "any" or (e.listing or e.auction) and "numbered" or "any"
        end
    end

    ---- the auctions put up, equal ones of a post together
    local groups = {}
    for i, listing in ipairs(item.listings) do
        local price = listing.price or listing.bid
        local text, color, why = Outcome(listing, now, untied, slack)
        if listing.under then text = text .. " " .. Colored("under cost", ORANGE) end
        local key = listing.record and table.concat({ tostring(listing.record), tostring(listing.units), tostring(price), text }, "|")
        local group = key and groups[key]
        if not group then
            group = { price = price, text = text, color = color, why = why, under = listing.under,
                time = listing.at or listing.seen or 0, order = i }
            entries[#entries + 1] = group
            if key then groups[key] = group end
        end
        group[#group + 1] = listing
    end

    ---- the ends no listing is known of
    for i, e in ipairs(item.ends) do
        if not e.listing and not e.covered then
            local known = e.known or {}
            local price = known.price or known.bid
            if e.how == "sold" and type(e.price) == "number" and type(e.units) == "number" and e.units > 0 and same(e, "money") then price = e.price / e.units end
            local text, color = EndText(e, nil, slack)
            entries[#entries + 1] = { e = e, price = price, text = text, color = color, time = e.at or e.taken or 0,
                order = #item.listings + i }
        end
    end

    table.sort(entries, function(a, b)
        if a.time ~= b.time then return a.time > b.time end
        return a.order > b.order
    end)
    local rows = {}
    for i, entry in ipairs(entries) do
        local price, e, listing = entry.price and Each(entry.price), entry.e, entry[1]
        if e then
            -- (The moment a mail was taken says only the day.)
            local units = e.units and same(e, "units") and tostring(e.units) or "?"
            rows[i] = Row(e.at and Moment(e.at) or Day(e.taken) or UNKNOWN, units, price, entry.text, entry.color,
                function()
                    return Lines({ e.at and "The moment it ended." or "The day its mail was taken.",
                        "Which listing it was is not known: it was not recorded, or more than one fits.", SaleLine(same, e) })
                end)
        else
            local units = listing.units and tostring(listing.units) or "?"
            if #entry > 1 then units = #entry .. " x " .. units end
            rows[i] = Row(Moment(listing.at) or Day(listing.seen) or UNKNOWN, units, price, entry.text, entry.color,
                ListingTooltip(same, entry))
        end
    end
    return rows, { "When", "Units", "Price each", "What came of it" }
end

---------------------------------------------------------------------------
-- The crafts
---------------------------------------------------------------------------
local function SubLine(text, color, tooltip)
    return { kind = "line", sub = true, wrap = true, text = text, color = color or SAND, tooltip = tooltip }
end

-- The material that weighs most, with what one of it cost.
local function Largest(craft, about, ui)
    local most, copper
    for _, part in ipairs(Tab(Tab(craft.spent).parts)) do
        part = Tab(part)
        if type(part.item) == "number" then
            local cost = type(part.copper) == "number" and part.copper or -1
            if not most or cost > copper then most, copper = part, cost end
        end
    end
    if not most then return "-" end
    local n = type(most.n) == "number" and most.n > 0 and most.n
    return Name(most.item, ui) .. (n and copper >= 0 and " " .. (about and "about " or "") .. Each(copper / n) or "")
end

local function Crafts(item, ui)
    local crafts, rows = {}, {}
    for i, craft in ipairs(item.crafts) do
        crafts[i] = { craft = craft, order = i, time = LazyProf.HistoryReport.Time(craft.time) or 0 }
    end
    table.sort(crafts, function(a, b)
        if a.time ~= b.time then return a.time > b.time end
        return a.order > b.order
    end)
    for _, entry in ipairs(crafts) do
        local craft = entry.craft
        local each, about, lacks = Ledger().CraftCost(craft)
        local units = type(craft.units) == "number" and tostring(craft.units) or "?"
        local cost = each and (about and "about " or "") .. Each(each) or UNKNOWN
        -- (Without a sum the record does not say whether an estimate is in its parts.)
        local when, largest = Moment(craft.time) or UNKNOWN, Largest(craft, about or not each, ui)
        rows[#rows + 1] = { kind = "cols", layout = "story", text = when, color = KnownColor(when), cols = { units, cost, largest },
            colColors = { KnownColor(units), each and WHITE or DIM, largest == "-" and SAND or WHITE } }
        if not each then
            rows[#rows + 1] = SubLine(NoPrice(lacks, ui))
        elseif about then
            rows[#rows + 1] = SubLine("about: " .. ESTIMATE)
        end
    end
    return rows, { "When", "Crafted", "Cost each", "Largest material, paid each" },
        "One line for each time you crafted. A material costs what you paid for it on average, over all units you had bought by then: "
            .. "the game cannot tell one unit from another."
end

---------------------------------------------------------------------------
-- The materials for one
---------------------------------------------------------------------------
local function OverLine(item, material)
    local over = {}
    for i = #item.buys, 1, -1 do   -- the newest first
        local buy = item.buys[i]
        if buy.over and buy.item == material then over[#over + 1] = buy end
    end
    if #over == 0 then return nil end
    local lines = {}
    for i, buy in ipairs(over) do
        -- (Rounded up: a part of a copper over the max must not read as the max.)
        lines[i] = (Day(buy.time) or "day not known") .. ": " .. buy.units .. " at " .. Each(math.ceil(buy.each)) .. ", max " .. Money(buy.max)
    end
    return SubLine(Colored(Plural(#over, "purchase") .. " over max", ORANGE) .. "  " .. lines[1]
        .. (#over > 1 and ", and " .. #over - 1 .. " more" or ""), SAND, Lines(lines))
end

local function Materials(item, ui)
    local materials, rows = Ledger().Materials(item), {}
    local titles = { "Material", "Units", "Paid each", "Cost" }
    if #materials.rows == 0 then
        return { { kind = "line", text = "What these took is not recorded.", color = SAND, wrap = true } }, titles
    end
    for _, one in ipairs(materials.rows) do
        rows[#rows + 1] = { kind = "cols", layout = "item", itemId = one.item, icon = ui.icon and ui.icon(one.item) or nil,
            text = Name(one.item, ui),
            cols = { Units(one.n), one.each and (one.about and "about " or "") .. Each(one.each) or UNKNOWN,
                one.copper and (one.about and "about " or "") .. Each(one.copper) or UNKNOWN },
            colColors = { WHITE, one.each and WHITE or DIM, one.copper and WHITE or DIM },
            colSubs = one.vendor and { [2] = "vendor" } or nil }
        rows[#rows + 1] = OverLine(item, one.item)
    end
    rows[#rows + 1] = { kind = "cols", layout = "item", text = "Crafted for",
        cols = { "", "", materials.total and (materials.about and "about " or "") .. Each(materials.total) or UNKNOWN },
        colColors = { WHITE, WHITE, materials.total and WHITE or DIM },
        tooltip = not materials.total and Lines({ NoPrice(materials.lacks, ui) }) or nil }
    local n = materials.crafts
    local over = n == 1 and "your one craft" or "your " .. n .. " crafts"
    if materials.basis == "sold" then
        over = (n == 1 and "the craft" or "the " .. n .. " crafts") .. " the sold ones came from"
    end
    return rows, titles, "What you paid, on average over " .. over .. "."
end

---------------------------------------------------------------------------
-- The panel and the foot
---------------------------------------------------------------------------
function HV.Panel(ledger, itemId, ui, have)
    local item = ledger.items[itemId]
    if not item then return nil end
    local figures = Ledger().Figures(item, ledger)
    local panel = { name = Name(itemId, ui, item.name), itemId = itemId, view = "listings",
        cells = CountCells(figures, have), marks = Marks(figures), facts = Facts(figures, ui) }
    for _, view in ipairs(HV.Views) do
        if view.key == ui.view then panel.view = view.key end
    end
    local titles
    if panel.view == "crafts" then
        panel.rows, titles, panel.foot = Crafts(item, ui)
    elseif panel.view == "materials" then
        panel.rows, titles, panel.foot = Materials(item, ui)
    else
        panel.rows, titles, panel.foot = Listings(item, ledger.now, ledger.slack)
    end
    panel.titles = {}
    for i, text in ipairs(titles) do panel.titles[i] = { key = panel.view .. i, text = text } end
    if panel.view ~= "materials" then panel.titles[4].align = "LEFT" end   -- (over a sentence)
    return panel
end

function HV.Foot(ledger, most, lost)
    if ledger.records == 0 then return "No records yet." end
    local day, un = Day(ledger.oldest), ledger.unplaced
    local text = Thousands(ledger.records) .. (most and " of " .. Thousands(most) or "") .. " records" .. (day and ", the oldest of " .. day or "")
        .. (lost and ledger.records < most and "; older ones can be missing" or "")
    local parts = {}
    local function Add(n, word, rest) if n > 0 then parts[#parts + 1] = Plural(n, word) .. " " .. rest end end
    Add(un.noHouse, "record", "without an auction house")
    Add(un.noItem, "record", "without an item")
    Add(un.unlisted, "record", "of a listing that is not known")
    Add(un.noDate, "mail", "without a date")
    Add(un.noUnits, "listing", "without the number of auctions")
    return text .. (#parts > 0 and "; " .. table.concat(parts, ", ") or "")
end
