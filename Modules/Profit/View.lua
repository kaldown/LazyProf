-- Modules/Profit/View.lua
-- The profit list's order and folds. Pure: it takes the engine's result
-- (`E.Judge`) and the player's choices and returns where each row goes. It
-- calls no game function and no engine function.
--
--   V.Return(row)  -> floor(leaves * 100 / C), rounded against the player (also
--                     below zero); nil when C is nil or 0
--   V.Unsold(row)  -> vendorS - C: what a craft leaves when it does not sell at auction
--   V.Before(a, b, sort, mode) -> true when a goes before b (a strict total order)
--       auction mode: a sale price two sources disagree on (tags.disagree) after the others;
--       sort "leaves": higher leaves; "return": higher leaves / C, compared exactly
--       (a row with C 0 and leaves above 0 first, C 0 and leaves 0 counts as a return of 0);
--       "unsold" (auction only, read as "leaves" in vendor mode): higher Unsold;
--       then higher leaves, then name, then recipe id.
--   V.Arrange(result, prefs) -> { shown, lose, over, unjudged, counts = { earn, lose, unjudged, over } }
--       prefs = { sort, mode, maxCost }. Judged rows (every group but "unjudged") in the
--       order of Before; C above maxCost -> over; else leaves below 0 -> lose; else shown.
--       With fewer than 3 shown rows the first rows of lose move up until shown has 3 or
--       lose is empty; they carry row.losing = true (the one field set on a row; cleared
--       on every other row at each call). unjudged by name, then id. counts: earn / lose =
--       judged rows with leaves >= 0 / below 0, whatever their cost; unjudged; over.
--       `result` is not changed otherwise and none of its tables is sorted in place.
--
--   V.Head(state, prefs) -> { known, prices = { text, color, tick }, title, counts, notice }
--       The tab's head as texts. prefs as for Arrange (mode defaults to state.head.mode).
--       known "N recipes you know" (head.book.learned). prices judges the auction-side
--       prices only: N = marketCount - yoursCount, M = todayCount, K = yoursCount;
--       N > 0: M == N "Prices: Auctionator, today" (green, tick), else with Auctionator
--       "M of N auction prices are of today" (orange), else TSM "Prices: TSM, age not
--       known" (grey); K > 0 adds "; K your own" (colour and tick unchanged). N == 0:
--       K > 0 "Prices: your own" (grey), else "No auction prices" (orange). title "Your
--       recipes - <order> first"; counts "A earn - B lose", then " - C cannot be judged"
--       and " - N over <amount>" when not 0 (over only with prefs.maxCost); notice: the
--       auction notice in auction mode, else nil. A state other than "ok" gives only
--       the title (no notice: no list stands under it). Colour tables handed out are
--       shared: read-only for callers.
--   V.SortOptions(mode) -> { { value, text }, ... }   "unsold" in auction mode only
--   V.StateRows(state, profName) -> rows | nil, listFollows
--       RowList line rows for the list's place. noBook / oldBook, notice, error: one
--       line, no list. ok: a grey loading line when head.loading > 0, else "No recipe
--       can be judged." when no row is judged; listFollows = true (V.Rows draws the
--       list, or only the unjudged fold); nil rows when nothing stands above the list.
--
--   V.FirstShown(state, prefs) -> recipeId | nil   the first row V.Rows shows (same
--       arrangement: the mode the state was judged in, the order read for it); nil
--       for a state other than "ok" or no shown row
--
--   V.Rows(state, prefs, ui) -> RowList descriptors of the list (state "ok"; prefs as
--       for Arrange, but the mode is head.mode, how the result was judged; prefs.mode
--       only when the head has none). ui = { open = recipeId | nil, folds = { lose, over, unjudged = bool },
--       crafts = { [recipeId] = n }, houseKey = key | nil, names(itemId) -> s (else
--       head.names), icon(itemId) -> texture | nil (reagent rows and chips; none without),
--       onRow(recipeId) (a recipe row's click), onFold(name) ("lose" | "over" |
--       "unjudged"), onPrice(itemId, desc) (a Today cell's click; desc is the cols
--       row, so the window finds its index for list:EditCell), onCommit of the Crafts
--       box calls onCrafts(recipeId, text) and returns what it returns }.
--       Shown rows, then the fold heads (kind "group", toggle; `fold` = its name; an
--       opened fold draws its rows closed below it): "N lose money at today's prices
--       (nearest: <name>, loses X)" (N = rows of the fold itself, nearest = its smallest loss), "N cost over <amount>
--       a craft" (with prefs.maxCost), "N cannot be judged: <why>" (one shared reason
--       or "open to see why"). With no judged row only the last fold.
--       A recipe row (kind "recipe", card "profit:<id>", icon and itemId = output):
--       line 2 "costs C - returns P% - a vendor pays S" (auction sale: "costs C -
--       returns P% if it sells - lowest listing less the cut S", with the listing's
--       source and age when it is not of today); outcomes: sold to a
--       vendor one: "leaves" green with "a craft, sure" (at least Z = head.minLeave),
--       "leaves" pale yellow with "under Z" (0 to under Z), "loses" red without a sign;
--       an auction sale two: "if it sells" blue ("under Z" from 0 to under Z) or red
--       (a loss), "if not" Unsold green (+) or red. Unjudged: the reason as line 2, no
--       outcome. Tags, first "only N crafts" for a row with a reagent from stock only.
--       An auction sale's card says "a sale", "if they sell"; a row judged at auction
--       and sold to a vendor says in its card why.
--       ui.open's row is the open card's head ("costs C today ...", cardStyle
--       "current") followed, in the same card, by the room line, the reagent table
--       (head + cols "profit" from row.layout; the stock of an item only at its
--       first place; Today "no price" without one, a market price a day old or more
--       with its age "Nd" in orange; a fixed price "fixed price" in both pay cells),
--       the two grey lines (only with pay columns), Crafts (line with input; then
--       E.RowTotals(row, n, state.stock) alone: a chip per item with units to buy,
--       a ticked chip per item its owned units cover, a "then make" line per maker
--       with crafts, and "N crafts leave X" | "" with "You spend now X" at the right;
--       when n is above what the stock of a bound reagent covers, only the orange
--       "only N crafts: <reagent> cannot be bought (you have H)", naming the bound
--       reagents that fall short at n in reagent order; short at or under N: "<reagent>
--       cannot be bought and your stock is short (you have H)"; a row unjudged for
--       such a reagent says it with 0), "Never above", the sell-instead and the
--       dearer-price lines. A row whose data is loading says so without the
--       report's "run the command again".
--
-- The list with the chosen recipe under it
-- ----------------------------------------
-- Pure as well: LazyProf.ProfitPlan does the sums and max prices, LazyProf.ProfitReport
-- words the reasons. Nothing is remembered between calls and nothing is written; the
-- number, the ways, the selection and the folds come in through `ui`. Texts carry money
-- as "1g 2s 3c". Colour tables handed out are shared: read-only.
--
--   V.Columns(mode, sort) -> columns, sortShown      for CreateColumnTitles, without widths
--       { key, text, sub, sortable }; keys name, cost, sale, profit (vendor) or name, cost,
--       profit, unsold (auction). A sort the mode has no column for shows as profit.
--   V.List(state, prefs, ui) -> rows, firstId        state as Profit:TabState gives it;
--       prefs = { sort, mode } (mode only when head.mode says none)
--       ui = { sel, folds = { lose, unjudged }, order, icon(itemId), names(itemId) (else
--       head.names), onRow(recipeId), onFold("lose" | "unjudged") }
--       `entry` rows { recipeId, itemId, text, icon, mark, suffix "x50", cells, selected,
--       tooltip, onClick }, then the folds (`group` rows with `fold`, `toggle`) and their
--       rows when open. Fewer than MIN_SHOWN earning recipes: the nearest losing ones
--       follow them. Cost: lowest first; the others highest first; then the higher
--       `leaves`, name, id; a sale price two sources disagree on last. firstId: the first
--       recipe drawn, nil when none is.
--   V.ScanText(scan) -> "21 Dec 23:50" | "21 Dec" | "TSM" | "no scan"   (head.scan)
--   V.DayText(now, ageDays) -> "21 Dec"              local time
--   V.Notes(row, sum, plan, n, ctx) -> { text, ... } what to know, the most pressing first
--       ctx = { nameOf, scan, stock, ways, priceOf, loading, changed }. A list row has
--       neither sum nor plan (n = 1): then the judged row's own figures speak.
--   V.Boxes(sum, mode, saleCaption, wanted) -> cost  for CreateSumBoxes; keys sale, cost,
--       profit. `wanted`: copper all crafts together are to leave (under it the profit is
--       pale). "-" in all three without a sum, or when something that cannot be bought is
--       short. saleCaption nil: "Vendor pays" / "If sold".
--   V.ReagentColumns(scan) -> columns, sortedKey     titles of the reagent table
--   V.Reagents(picks, ways, sum, ctx) -> rows        the reagent table of one recipe or an
--       order; sum = P.Sum(picks, ways, ctx.stock, ctx.priceOf).
--       ctx = { plans = picks that count for the max prices (default picks), priceOf, stock,
--       breakdown, scan, houseKey, nameOf(itemId), recipeName(recipeId), icon(itemId),
--       loading(itemId) -> bool (optional), onWay(itemId, way), onPrice(itemId, desc) }
--       priceOf(itemId) -> copper | nil, kind, now (Profit.PriceNow's table)
--       `cols` rows of layout "order": cells Have, Buy, Price, Max price, and as numbers
--       have, toBuy, toMake (only in the row with the counts of its item), price, max;
--       `dimmed` = a material of the way not taken. An own reagent he can make is followed
--       by the materials, whichever way is chosen. An item at several places has its counts
--       once: at the own reagent, else at the first material in use. Its way is one for the
--       table; what recipes that do not offer it still get the other way stands under it.
--       Max price: the lowest over ctx.plans for what is bought, else what it would be with
--       the way switched, "-" when that way is not offered; "vendor" when bought there.
--   V.Panel(state, row, ui) -> panel                 the chosen recipe
--       ui = { n, ways = { [itemId] = way }, order, priceOf, houseKey, icon, names, onWay,
--       onPrice }; order as ProfitOrder:Get gives it. n: 1 to 9999; anything else is brought
--       into that range (a fraction cut off, no number 1) and panel.n says what was used.
--       "at max prices" is every needed unit at the max price the table shows.
--       panel = { id, itemId, icon, name, tooltip, note (first of the notes | nil), n, step,
--       mode, inOrder, cost, titles, titlesSorted, rows, sum,
--       button = { text, enabled, action = "add" | "count" | "update" | nil },
--       plan = the plan of now, to add or update with, ways = the ways shown, to add with }
--       A recipe in the order shows the order's plan and ways. One whose saved plan no
--       longer fits the game's recipe is shown as if it were not there.
local ADDON_NAME, LazyProf = ...

local V = {}
LazyProf.ProfitView = V

local GREY = { 0.7, 0.7, 0.7 }
local GREEN = { 0.4, 1, 0.4 }
local ORANGE = { 1, 0.5, 0 }

V.MIN_SHOWN = 3

function V.Return(row)
    if not row.C or row.C == 0 then return nil end
    return math.floor(row.leaves * 100 / row.C)
end

function V.Unsold(row)
    return row.vendorS - row.C
end

local function Disputed(row) return row.tags and row.tags.disagree and true or false end

-- A return as a class and a fraction: class 1 is "above every return" (C 0,
-- leaves above 0), -1 below every return (C 0, leaves below 0), 0 a fraction.
local function ReturnKey(row)
    if row.C == 0 then
        if row.leaves > 0 then return 1, 0, 1 end
        if row.leaves < 0 then return -1, 0, 1 end
        return 0, 0, 1
    end
    return 0, row.leaves, row.C
end

local function ByName(a, b)
    local nameA, nameB = a.recipe.name or "", b.recipe.name or ""
    if nameA ~= nameB then return nameA < nameB end
    return a.recipe.id < b.recipe.id
end

function V.Before(a, b, sort, mode)
    if mode == "auction" then
        local da, db = Disputed(a), Disputed(b)
        if da ~= db then return db end
    end
    if sort == "return" then
        local ca, na, ka = ReturnKey(a)
        local cb, nb, kb = ReturnKey(b)
        if ca ~= cb then return ca > cb end
        if ca == 0 then
            local left, right = na * kb, nb * ka   -- whole copper: exact in doubles
            if left ~= right then return left > right end
        end
    elseif sort == "unsold" and mode == "auction" then
        local ua, ub = V.Unsold(a), V.Unsold(b)
        if ua ~= ub then return ua > ub end
    end
    if a.leaves ~= b.leaves then return a.leaves > b.leaves end
    return ByName(a, b)
end

local function Sorted(rows, less)
    local copy = {}
    for i, row in ipairs(rows) do copy[i] = row end
    table.sort(copy, less)
    return copy
end

function V.Arrange(result, prefs)
    prefs = prefs or {}
    local sort, mode, maxCost = prefs.sort or "leaves", prefs.mode or "vendor", prefs.maxCost
    local out = { shown = {}, lose = {}, over = {}, unjudged = {},
                  counts = { earn = 0, lose = 0, unjudged = 0, over = 0 } }

    local judged, unjudged = {}, {}
    for _, row in ipairs(result.rows or {}) do
        row.losing = nil
        if row.group == "unjudged" then
            unjudged[#unjudged + 1] = row
        else
            judged[#judged + 1] = row
        end
    end

    judged = Sorted(judged, function(a, b) return V.Before(a, b, sort, mode) end)
    for _, row in ipairs(judged) do
        if row.leaves >= 0 then
            out.counts.earn = out.counts.earn + 1
        else
            out.counts.lose = out.counts.lose + 1
        end
        if maxCost and row.C > maxCost then
            out.over[#out.over + 1] = row
        elseif row.leaves < 0 then
            out.lose[#out.lose + 1] = row
        else
            out.shown[#out.shown + 1] = row
        end
    end

    if #out.shown < V.MIN_SHOWN and #out.lose > 0 then
        local move = math.min(V.MIN_SHOWN - #out.shown, #out.lose)
        local rest = {}
        for i, row in ipairs(out.lose) do
            if i <= move then
                row.losing = true
                out.shown[#out.shown + 1] = row
            else
                rest[#rest + 1] = row
            end
        end
        out.lose = rest
    end

    out.unjudged = Sorted(unjudged, ByName)
    out.counts.unjudged = #out.unjudged
    out.counts.over = #out.over
    return out
end

-- The head and the list's place -----------------------------------------------

local ORDER_WORDS = { leaves = "most profitable", ["return"] = "best return", unsold = "least lost unsold" }

local function SortOf(prefs, mode)
    local sort = prefs.sort or "leaves"
    if sort == "unsold" and mode ~= "auction" then sort = "leaves" end
    if not ORDER_WORDS[sort] then sort = "leaves" end
    return sort
end

local function Plural(n, one, many) return n .. " " .. (n == 1 and one or many) end

local function PricesState(head)
    local yours = head.yoursCount or 0
    local n, m = (head.marketCount or 0) - yours, head.todayCount or 0
    local sources = head.sources or {}
    if n <= 0 then
        if yours > 0 then return { text = "Prices: your own", color = GREY } end
        return { text = "No auction prices", color = ORANGE }
    end
    local out
    if m >= n then
        out = { text = "Prices: Auctionator, today", color = GREEN, tick = true }
    elseif sources.auctionator or not sources.tsm then
        out = { text = m .. " of " .. n .. " auction prices are of today", color = ORANGE }
    else
        out = { text = "Prices: TSM, age not known", color = GREY }
    end
    if yours > 0 then out.text = out.text .. "; " .. yours .. " your own" end
    return out
end

local function AuctionNotice()
    local cut = math.floor(LazyProf.Constants.AUCTION_CUT * 100 + 0.5)
    return "Potential, not sure. Counts the lowest listing less the " .. cut .. "% cut; one not of today says so. " ..
        "It cannot tell one stray listing from a market, nor whether yours will sell. " ..
        "Unsold, the deposit is lost."
end

function V.Head(state, prefs)
    prefs = prefs or {}
    local head = state.head or {}
    local mode = prefs.mode or head.mode or "vendor"
    local out = { title = "Your recipes - " .. ORDER_WORDS[SortOf(prefs, mode)] .. " first" }
    if state.kind ~= "ok" then return out end
    out.notice = mode == "auction" and AuctionNotice() or nil

    out.known = Plural(head.book and head.book.learned or 0, "recipe you know", "recipes you know")
    out.prices = PricesState(head)
    local counts = V.Arrange(state.result, { sort = SortOf(prefs, mode), mode = mode, maxCost = prefs.maxCost }).counts
    local text = counts.earn .. " earn - " .. counts.lose .. " lose"
    if counts.unjudged > 0 then text = text .. " - " .. counts.unjudged .. " cannot be judged" end
    if prefs.maxCost and counts.over > 0 then
        text = text .. " - " .. counts.over .. " over " .. LazyProf.ProfitReport.Money(prefs.maxCost)
    end
    out.counts = text
    return out
end

function V.SortOptions(mode)
    local out = { { value = "leaves", text = "Leaves most" }, { value = "return", text = "Best return" } }
    if mode == "auction" then out[3] = { value = "unsold", text = "Least lost unsold" } end
    return out
end

local function Line(text, color)
    return { kind = "line", height = 26, text = text, color = color or GREY, wrap = true }
end

function V.StateRows(state, profName)
    local kind = state.kind
    if kind == "noBook" or kind == "oldBook" then
        return { Line("Open " .. (profName or "the profession") .. " once so its recipes can be read.") }
    elseif kind == "notice" then
        return { Line(LazyProf.GuideText.RequirementNotice(state.key) or "The profit list cannot be shown.") }
    elseif kind == "error" then
        local message = tostring(state.message)
        if message:sub(-1) ~= "." then message = message .. "." end
        return { Line("The profit list could not be worked out: " .. message ..
            " Run /lp diag profit and paste what it shows.") }
    elseif kind ~= "ok" then
        return nil
    end

    local rows = {}
    local loading = state.head and state.head.loading or 0
    if loading > 0 then
        rows[#rows + 1] = Line(loading == 1 and "1 item is still loading; its recipes follow." or
            (loading .. " items are still loading; their recipes follow."), GREY)
    end
    local judged = false
    for _, row in ipairs(state.result and state.result.rows or {}) do
        if row.group ~= "unjudged" then judged = true; break end
    end
    if not judged and loading == 0 then rows[#rows + 1] = Line("No recipe can be judged.") end
    if #rows == 0 then return nil, true end
    return rows, true
end

-- The rows of the list and the open card ----------------------------------------

local WHITE = { 1, 1, 1 }
local PALE = { 1, 0.85, 0.45 }
local RED = { 1, 0.3, 0.3 }
local BLUE = { 0.45, 0.75, 1 }
local ORANGE_CODE, GOLD_CODE = "|cffff8000", "|cffffd100"

local UNJUDGED_WHY = {
    noVendor = "they sell to no vendor", noPrice = "a reagent has no price", old = "a price is too old",
    bound = "a reagent cannot be bought", loading = "their data is loading", odd = "the game lists them oddly",
}

-- The shared reason text of loading data asks to run the command again; the tab has none.
local LOADING_CARD = "Its data is still loading; the list follows by itself."
local LOADING_SUB = "its data is still loading"

local function Report() return LazyProf.ProfitReport end
local function Money(copper) return Report().Money(copper) end

local function CardKey(row) return "profit:" .. row.recipe.id end

-- A row whose sale is a vendor's: vendor mode, or no auction price counted.
local function SoldToVendor(row, mode) return mode ~= "auction" or row.saleInfo == nil end

-- How old the listing a sale counts is: nothing for one of today.
local function ListingAge(info)
    if not info.source or info.ageDays == 0 then return "" end
    local text = "(" .. info.source .. ")"
    return " " .. (info.ageDays and ORANGE_CODE .. text .. "|r" or text)
end

-- Line 2 of a row; `today` in the open card's head.
local function CostLine(row, mode, today)
    local text = "costs " .. Money(row.C) .. (today and " today" or "")
    local potential = not SoldToVendor(row, mode)
    local ret = V.Return(row)
    if ret then text = text .. " - returns " .. ret .. "%" .. (potential and " if it sells" or "") end
    if potential then return text .. " - lowest listing less the cut " .. Money(row.S) .. ListingAge(row.saleInfo) end
    return text .. " - a vendor pays " .. Money(row.S)
end

local function Outcomes(row, mode, Z)
    local under = "under " .. Money(Z)
    if SoldToVendor(row, mode) then
        if row.leaves < 0 then return { { caption = "loses", text = Money(-row.leaves), color = RED } } end
        if row.leaves < Z then return { { caption = "leaves", text = Money(row.leaves), color = PALE, under = under } } end
        return { { caption = "leaves", text = Money(row.leaves), color = GREEN, under = "a craft, sure" } }
    end
    local unsold, loses = V.Unsold(row), row.leaves < 0
    return {
        { caption = "if it sells", text = Money(row.leaves), color = loses and RED or BLUE,
          under = not loses and row.leaves < Z and under or nil },
        { caption = "if not", text = (unsold > 0 and "+" or "") .. Money(unsold), color = unsold >= 0 and GREEN or RED },
    }
end

local function Tags(row)
    local tags, out = row.tags or {}, {}
    -- a reagent that cannot be bought: the row holds for the crafts the stock covers
    if row.boundCrafts then out[1] = "only " .. Plural(row.boundCrafts.crafts, "craft", "crafts") end
    if tags.batch then out[#out + 1] = "in multiples of " .. tags.batch end
    if tags.range then out[#out + 1] = "makes " .. tags.range[1] .. " to " .. tags.range[2] .. ", counted " .. tags.range[1] end
    for _, tool in ipairs(tags.needs or {}) do out[#out + 1] = "needs " .. tool end
    if row.sellInstead then out[#out + 1] = "reagents sell for more" end
    if row.disputed or tags.disagree then out[#out + 1] = "prices disagree" end
    if tags.cooldown then out[#out + 1] = "cooldown" end
    return out
end

local function Capital(text) return (text:gsub("^%l", string.upper)) end

-- One recipe row, closed or as the open card's head.
local function RecipeRow(row, mode, Z, ui, open, names)
    local judged = row.group ~= "unjudged"
    local desc = {
        kind = "recipe", card = CardKey(row), icon = row.recipe.output, itemId = row.recipe.output,
        text = row.recipe.name or ("recipe " .. row.recipe.id), recipeId = row.recipe.id,
        toggle = open and "open" or "closed", cardStyle = open and "current" or nil,
        tags = Tags(row), outcomes = {},
    }
    if judged then
        desc.sub = CostLine(row, mode, open)
        desc.outcomes = Outcomes(row, mode, Z)
    elseif row.reason and row.reason.kind == "loading" then
        desc.sub = LOADING_SUB
    elseif row.reason then
        desc.sub = Report().ReasonText(row.reason, { names = names })
    end
    local id = row.recipe.id
    desc.onClick = function() if ui.onRow then ui.onRow(id) end end
    return desc
end

local function Grey(card, text, color, indent)
    return { kind = "line", card = card, text = text, color = color or GREY, wrap = true, indent = indent }
end

-- Why a row counts a vendor's price although the list is judged at auction.
local VENDOR_WHY = {
    bound = "this item cannot be sold at auction",
    ["no auction price"] = "this item has no auction price",
    ["too old"] = "this item's auction price is too old, or of no known age",
    ["below vendor"] = "the auction house pays no more than a vendor",
}

-- The room line of the open card, and whether the table has pay-at-most columns.
-- A sale at auction is never worded as if it were sure.
local function RoomLine(row, mode, Z, names)
    local R = Report()
    local sale = not SoldToVendor(row, mode)
    if row.group == "unjudged" then
        if not row.reason then return nil, false end
        if row.reason.kind == "loading" then return LOADING_CARD, false end
        return Capital(R.ReasonText(row.reason, { names = names })) .. ".", false
    end
    if row.M_b == 0 then
        local x = Money(row.leaves)
        if row.leaves < 0 then x = "|cffff4d4d" .. x .. "|r" end
        local why = row.boundCrafts and "No reagent comes from the auction house: " or "Every reagent has a vendor's price: "
        if sale then return why .. "a sale at this listing leaves " .. x .. ".", false end
        return why .. "a craft leaves " .. x .. " whatever " ..
            (row.boundCrafts and "it" or "the auction house") .. " does.", false
    end
    if row.group == "never" then
        if row.S < Z then   -- whatever the reagents cost
            return sale and "A sale at this listing cannot leave " .. Money(Z) .. ": it brings only " .. Money(row.S) .. "."
                or "Cannot leave " .. Money(Z) .. " at any auction price: a vendor pays only " .. Money(row.S) .. ".", false
        end
        return (sale and "A sale at this listing cannot leave " .. Money(Z) or
            "Cannot leave " .. Money(Z) .. " at any auction price") .. ": the reagents " ..
            (row.boundCrafts and "not from the auction house" or "with a fixed price") .. " alone cost " ..
            Money(math.ceil(row.F_b / row.batch)) .. ".", false
    end
    if row.group == "earns" then
        return "Auction prices may rise " .. R.PercentValue(row.room) .. "% together and a " ..
            (sale and "sale" or "craft") .. " still leaves " ..
            Money(row.leavesAtPay) .. ".", true
    end
    return "Auction reagents must get " .. (-R.PercentValue(row.room)) .. "% cheaper. " ..
        "Buy when they are at or under these figures:", true
end

local function CoversOne(have, units) return have >= math.ceil(units.n / units.d) end

-- Today's small mark and the cell's tooltip for a bought market reagent.
local function MarketMark(info)
    if not info then return nil end
    if info.yours then return GOLD_CODE .. "yours|r" end
    if info.source and info.source:find("^TSM") then return "TSM" end   -- no field tells TSM apart
    if info.ageDays and info.ageDays >= 1 then
        return ORANGE_CODE .. info.ageDays .. "d|r"
    end
end

-- The table rows of one layout entry and its parts; `seen` keeps the items
-- whose stock is shown already (the engine uses it once).
local function EntryRows(out, entry, ctx)
    local R, card, pay = Report(), ctx.card, ctx.pay
    local first = not ctx.seen[entry.itemId]
    ctx.seen[entry.itemId] = true
    local desc = { kind = "cols", layout = "profit", card = card, indent = math.min(entry.depth - 1, 3),
        text = R.Units(entry.units) .. " " .. ctx.names(entry.itemId), itemId = entry.itemId,
        icon = ctx.ui.icon and ctx.ui.icon(entry.itemId) or nil,
        cols = { "", "", "", "" }, colColors = {}, colSubs = {}, colChecks = {}, colButtons = {} }

    local have, covers
    if entry.how == "make" then
        have = entry.have
        covers = entry.made and CoversOne(have, entry.made.units)
    elseif entry.item then
        have = entry.item.have
        covers = CoversOne(have, entry.item.units)
    end
    if first and have then
        desc.cols[1] = tostring(have)
        if covers then desc.colChecks[1], desc.colColors[1] = true, GREEN end
    end

    if entry.how == "make" then
        desc.tag = "make"
        desc.cols[2], desc.colSubs[2] = Money(entry.each), "made"
        local orBuy = entry.made and entry.made.orBuy
        if pay and orBuy then desc.cols[3], desc.colSubs[3] = R.Fig(orBuy), "if bought" end
    elseif entry.how == "bound" then
        desc.cols[2] = "from your stock only"
    elseif entry.how == "missing" and not entry.price then
        desc.cols[2] = "no price"   -- a price too old comes below with its age
    elseif entry.kind == "fixed" then
        desc.cols[2], desc.colSubs[2] = Money(entry.price), "vendor"
        if pay then desc.cols[3], desc.cols[4] = "fixed price", "fixed price" end
    elseif entry.kind == "market" then
        local item, info = entry.item or {}, entry.info
        desc.cols[2], desc.colSubs[2] = Money(entry.price), MarketMark(info)
        if item.payAll and entry.price > item.payAll then desc.colColors[2] = ORANGE end
        if pay then desc.cols[3], desc.cols[4] = R.Fig(item.payAll), R.Fig(item.paySingle) end
        if ctx.ui.houseKey then
            local itemId, ui = entry.itemId, ctx.ui
            desc.colButtons[2] = {
                tooltip = { { info and info.source or "price" }, { "Click to type your own price" } },
                onClick = function() if ui.onPrice then ui.onPrice(itemId, desc) end end,
            }
        end
    end
    out[#out + 1] = desc

    if entry.how == "make" and entry.parts then
        local needs = entry.needs and #entry.needs > 0 and table.concat(entry.needs, ", ")
        out[#out + 1] = Grey(card, needs and ("you make it at a " .. needs .. ", from:") or "you make it from:",
            GREY, math.min(entry.depth, 3) * 10)
        for _, part in ipairs(entry.parts) do EntryRows(out, part, ctx) end
    end
end

-- The bound reagents that fall short, as the engine names them (in reagent order:
-- it gives no count of crafts per reagent), each with the stock held. crafts = N:
-- "only N crafts: A cannot be bought (you have H), nor B (you have H2)"; crafts =
-- nil: "A cannot be bought and your stock is short (you have H), nor ...".
local function OnlyLine(card, crafts, short, stock, names)
    local parts = {}
    for i, itemId in ipairs(short) do
        local have = " (you have " .. ((stock or {})[itemId] or 0) .. ")"
        if i > 1 then
            parts[i] = names(itemId) .. have
        elseif crafts then
            parts[i] = names(itemId) .. " cannot be bought" .. have
        else
            parts[i] = names(itemId) .. " cannot be bought and your stock is short" .. have
        end
    end
    local text = table.concat(parts, ", nor ")
    if crafts then text = "only " .. crafts .. (crafts == 1 and " craft: " or " crafts: ") .. text end
    return Grey(card, text, ORANGE)
end

-- The first make place of each item in the layout, and the items in the order
-- they first appear there.
local function LayoutOrder(layout)
    local order, makers, seen = {}, {}, {}
    local function Walk(entry)
        if not seen[entry.itemId] then
            seen[entry.itemId] = true
            order[#order + 1] = entry.itemId
        end
        if entry.how == "make" and not makers[entry.itemId] then makers[entry.itemId] = entry end
        for _, part in ipairs(entry.parts or {}) do Walk(part) end
    end
    for _, entry in ipairs(layout or {}) do Walk(entry) end
    return order, makers
end

-- Chips and lines of what n crafts take: a rendering of E.RowTotals alone. Every
-- item with units to buy has a chip ("buy M"); an item fully covered by owned stock
-- (totals' `have`: owned units only, never what an earlier craft left over) has a
-- ticked chip; every maker with crafts has a "then make" line. When the stock of a
-- bound reagent does not cover the crafts, nothing is added up: one orange line.
local function CraftsRows(out, row, n, stock, ctx)
    local card, ui, id = ctx.card, ctx.ui, row.recipe.id
    out[#out + 1] = { kind = "line", card = card, text = "Crafts", after = "you buy:",
        input = { text = tostring(n), onCommit = function(text) return ui.onCrafts and ui.onCrafts(id, text) end } }
    local totals = LazyProf.ProfitEngine.RowTotals(row, n, stock or {})
    if not totals then return end

    local bound = row.boundCrafts
    if (bound and n > bound.crafts) or #totals.short > 0 then
        local E = LazyProf.ProfitEngine
        if bound and n > bound.crafts then
            -- the short ones at n; at a number that is not a whole batch possibly none:
            -- then those at the first whole batch past what the stock covers
            local short = totals.short
            if #short == 0 then short = E.RowTotals(row, bound.crafts + (row.batch or 1), stock or {}).short end
            out[#out + 1] = OnlyLine(card, bound.crafts, short, stock, ctx.names)
        else
            -- short at or under the crafts the engine says the stock covers (one maker
            -- serving two places): no number of crafts is said
            out[#out + 1] = OnlyLine(card, nil, totals.short, stock, ctx.names)
        end
        return
    end

    local order, makers = LayoutOrder(row.layout)
    local chips = {}
    for _, itemId in ipairs(order) do
        local t = totals.items[itemId]
        if t and (t.buy > 0 or (t.need > 0 and t.have >= t.need)) then
            local chip = { text = t.need .. " " .. ctx.names(itemId), itemId = itemId,
                icon = ui.icon and ui.icon(itemId) or nil }
            if t.buy > 0 then chip.tag = "buy " .. t.buy else chip.check = true end
            chips[#chips + 1] = chip
        end
    end
    if #chips > 0 then out[#out + 1] = { kind = "chips", card = card, chips = chips } end

    for _, itemId in ipairs(order) do
        local make, entry = totals.makes[itemId], makers[itemId]
        if make and make.crafts > 0 and entry then
            local units = make.crafts * (entry.maker.qmin or 1)
            local text = "then make " .. units .. " " .. ctx.names(itemId)
            local needs = entry.needs and #entry.needs > 0 and table.concat(entry.needs, ", ")
            if make.crafts ~= units or needs then
                text = text .. " (" .. make.crafts .. (make.crafts == 1 and " craft" or " crafts") ..
                    (needs and (", at a " .. needs) or "") .. ")"
            end
            out[#out + 1] = Grey(card, text, WHITE)
        end
    end
    local leave = LazyProf.ProfitEngine.CraftsLeave(row, n)
    out[#out + 1] = { kind = "line", card = card,
        color = leave and (leave < 0 and RED or ctx.sale and BLUE) or WHITE,
        text = leave and (n .. " crafts leave " .. Money(leave) .. (ctx.sale and " if they sell" or "")) or "",
        right = "You spend now " .. Money(totals.spendNow), rightColor = WHITE }
end

local function OpenCard(out, row, state, mode, Z, ui, names)
    local card = CardKey(row)
    local sale = not SoldToVendor(row, mode)
    local room, pay = RoomLine(row, mode, Z, names)
    if room then out[#out + 1] = Grey(card, room, row.group == "unjudged" and ORANGE or WHITE) end
    local why = mode == "auction" and row.group ~= "unjudged" and VENDOR_WHY[row.saleNote]
    if why then out[#out + 1] = Grey(card, "Counted as sold to a vendor: " .. why .. ".") end

    if row.layout and #row.layout > 0 then
        local headCols = pay and { "Have", "Today", "buying all", "only this one missing" } or { "Have", "Today", "", "" }
        out[#out + 1] = { kind = "head", card = card, layout = "profit", text = "Reagent", cols = headCols,
            caption = pay and "Pay at most, each" or nil }
        local ctx = { card = card, pay = pay, names = names, ui = ui, seen = {} }
        for _, entry in ipairs(row.layout) do EntryRows(out, entry, ctx) end
        if pay then
            out[#out + 1] = Grey(card, "Buying all: holds when you buy every auction reagent at or under its figure.")
            out[#out + 1] = Grey(card, "Only this one missing: for a single reagent, the rest at today's prices. " ..
                "Do not use two of them at once.")
        end
    end

    if row.group == "unjudged" and row.reason and row.reason.kind == "bound" then
        local itemId = row.reason.itemId
        out[#out + 1] = OnlyLine(card, 0, { itemId }, state.stock,
            names)
    elseif row.tree then
        CraftsRows(out, row, (ui.crafts or {})[row.recipe.id] or 1, state.stock,
            { card = card, names = names, ui = ui, sale = sale })
    end

    local never = {}
    for _, item in ipairs(row.items or {}) do
        if item.never then never[#never + 1] = names(item.itemId) .. " " .. Money(item.never) end
    end
    if #never > 0 then
        out[#out + 1] = Grey(card, "Never above (past these the craft loses money, buying all): " ..
            table.concat(never, ", "))
    end
    if row.sellInstead then
        out[#out + 1] = Grey(card, "Reagents worth more than the craft: the auction reagents of one craft would " ..
            "sell for about " .. Money(row.sellInstead.reagents) .. " after the cut, if they sell (the crafted item " ..
            "brings " .. Money(row.sellInstead.craft) .. (sale and " if it sells" or "") .. ").")
    end
    if row.disputed and row.leavesDearer then
        local list = {}
        for i, itemId in ipairs(row.disputed) do list[i] = names(itemId) end
        out[#out + 1] = Grey(card, "At the dearer price of " .. table.concat(list, ", ") .. " a " ..
            (sale and "sale" or "craft") .. " leaves " ..
            Money(row.leavesDearer) .. ".")
    end
end

local function UnjudgedWhy(rows)
    local why
    for _, row in ipairs(rows) do
        local reason = row.reason
        local key = reason and reason.kind
        if key == "noPrice" and reason.crafted then key = "noVendor" end
        if not (key and UNJUDGED_WHY[key]) or (why and why ~= key) then return "open to see why" end
        why = key
    end
    return why and UNJUDGED_WHY[why] or "open to see why"
end

local function Fold(out, name, text, rows, ctx)
    if #rows == 0 then return end
    local open = ctx.ui.folds and ctx.ui.folds[name]
    local ui = ctx.ui
    out[#out + 1] = { kind = "group", text = text, toggle = open and "open" or "closed", color = BLUE,
        fold = name, onClick = function() if ui.onFold then ui.onFold(name) end end }
    if open then
        for _, row in ipairs(rows) do ctx.Recipe(row) end
    end
end

-- The arrangement V.Rows draws: the mode the result was judged in, the order read for it.
local function Arranged(state, prefs)
    local mode = (state.head or {}).mode or prefs.mode or "vendor"   -- how the result was judged
    return V.Arrange(state.result or {}, { sort = SortOf(prefs, mode), mode = mode, maxCost = prefs.maxCost }), mode
end

function V.FirstShown(state, prefs)
    if state.kind ~= "ok" then return nil end
    local first = Arranged(state, prefs or {}).shown[1]
    return first and first.recipe.id or nil
end

function V.Rows(state, prefs, ui)
    prefs, ui = prefs or {}, ui or {}
    local head = state.head or {}
    local arranged, mode = Arranged(state, prefs)
    local Z = head.minLeave or 0
    local names = ui.names or head.names or function(itemId) return "item " .. itemId end

    local out = {}
    local ctx = { ui = ui }
    function ctx.Recipe(row)
        local open = ui.open ~= nil and ui.open == row.recipe.id
        out[#out + 1] = RecipeRow(row, mode, Z, ui, open, names)
        if open then OpenCard(out, row, state, mode, Z, ui, names) end
    end

    for _, row in ipairs(arranged.shown) do ctx.Recipe(row) end
    local lose = arranged.lose[1]
    for _, row in ipairs(arranged.lose) do   -- the smallest loss, whatever the order
        if row.leaves > lose.leaves then lose = row end
    end
    if lose then
        Fold(out, "lose", #arranged.lose .. " lose money at today's prices (nearest: " ..
            (lose.recipe.name or "") .. ", loses " .. Money(-lose.leaves) .. ")", arranged.lose, ctx)
    end
    if prefs.maxCost then
        Fold(out, "over", #arranged.over .. " cost over " .. Money(prefs.maxCost) .. " a craft", arranged.over, ctx)
    end
    Fold(out, "unjudged", #arranged.unjudged .. " cannot be judged: " .. UnjudgedWhy(arranged.unjudged),
        arranged.unjudged, ctx)
    return out
end

---------------------------------------------------------------------------
-- The list with the chosen recipe under it (V.Columns, V.List, V.Panel, ...)
---------------------------------------------------------------------------
local GOLD = { 1, 0.82, 0 }
local DIMMED = 0.6            -- a way that is not taken: its max prices stay readable
local MOST_CRAFTS = 9999
local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }

local function Plans() return LazyProf.ProfitPlan end

local COLUMNS = {
    vendor = {
        { key = "name", text = "Recipe", sub = "per craft" },
        { key = "cost", text = "Cost", sortable = true },
        { key = "sale", text = "Vendor pays", sortable = true },
        { key = "profit", text = "Profit", sortable = true },
    },
    auction = {
        { key = "name", text = "Recipe", sub = "per craft" },
        { key = "cost", text = "Cost", sortable = true },
        { key = "profit", text = "If sold", sortable = true },
        { key = "unsold", text = "If unsold", sortable = true },
    },
}

local function Copied(columns)
    local out = {}
    for i, column in ipairs(columns) do
        out[i] = {}
        for key, value in pairs(column) do out[i][key] = value end
    end
    return out
end

function V.Columns(mode, sort)
    local columns, shown = Copied(COLUMNS[mode] or COLUMNS.vendor), "profit"
    for _, column in ipairs(columns) do
        if column.sortable and column.key == sort then shown = sort end
    end
    return columns, shown
end

-- Days and times ----------------------------------------------------------------

local function Day(time)
    local t = date("*t", time)
    return t.day .. " " .. MONTHS[t.month], t
end

function V.DayText(now, ageDays)
    return (Day(now - ageDays * 86400))
end

function V.ScanText(scan)
    if not scan then return "no scan" end
    if scan.tsm then return "TSM" end   -- none of the prices is of the scan noted
    if scan.time and scan.now and math.floor((scan.now - scan.time) / 86400) <= (scan.age or 0) then
        local day, t = Day(scan.time)
        return string.format("%s %02d:%02d", day, t.hour, t.min)
    end
    if scan.age and scan.now then return V.DayText(scan.now, scan.age) end
    return "no scan"
end

-- Whether a price is of an earlier day than the one over the column.
local function IsOlder(info, scan)
    return info ~= nil and info.ageDays ~= nil and info.ageDays > (scan and scan.age or 0)
end

local function DateOf(info, scan)
    return info.ageDays and scan and scan.now and V.DayText(scan.now, info.ageDays) or nil
end

-- Things to know ------------------------------------------------------------------

-- How many crafts the stock allows because something cannot be bought, and what is short
-- for one more; nil when nothing limits them. `n`: the number asked for (it is never
-- answered with a limit at or above it when it is short itself), whole, 1 to MOST_CRAFTS.
local function CraftLimit(plan, ways, stock, n)
    local function Short(crafts, owned)
        return Plans().Walk({ { plan = plan, n = crafts } }, ways, owned).short
    end
    if #Short(1, nil) == 0 then return nil end
    local low, high = 0, n
    if #Short(n, stock) == 0 then
        low = n
        repeat
            if low >= MOST_CRAFTS then return nil end
            high = math.min(MOST_CRAFTS, math.max(1, low) * 2)   -- always above low
            local holds = #Short(high, stock) == 0
            if holds then low = high end
        until not holds
    end
    while high - low > 1 do
        local middle = math.floor((low + high) / 2)
        if #Short(middle, stock) == 0 then low = middle else high = middle end
    end
    return low, Short(high, stock)
end

-- A number of crafts as asked for, made whole and put within 1 to MOST_CRAFTS.
local function WholeCrafts(n)
    n = tonumber(n)
    if not n or n ~= n then return 1 end
    return math.floor(math.max(1, math.min(MOST_CRAFTS, n)))
end

local function JoinedNames(ids, nameOf)
    local out = {}
    for i, itemId in ipairs(ids) do out[i] = nameOf(itemId) end
    return table.concat(out, ", ")
end

-- The notes of V.Notes as { text, long }; `long` (or the text) is for tooltips.
local function CollectNotes(row, sum, plan, n, ctx)
    n = WholeCrafts(n)
    local nameOf, scan, reason = ctx.nameOf, ctx.scan, row.reason
    local out, had = {}, {}
    local function Add(text, long)
        if had[text] then return end
        had[text] = true
        out[#out + 1] = { text = text, long = long }
    end
    local function From(itemId, info, long)
        local day = DateOf(info or {}, scan)
        Add("price of " .. nameOf(itemId) .. (day and " is from " .. day or " has no known age"), long)
    end

    -- first: only the first note is drawn, and this one says why another plan than the order's shows
    if ctx.changed then Add("recipe changed: update max prices") end

    -- why it has no figures: what the engine says, then what the sum lacks
    local old = {}
    if reason then
        local long = Report().ReasonText(reason, { names = nameOf })
        if reason.kind == "loading" then
            Add("loading")
        elseif reason.kind == "noPrice" then
            Add("no price for " .. nameOf(reason.itemId), long)
        elseif reason.kind == "old" then
            old[1] = { itemId = reason.itemId, info = { ageDays = reason.days }, long = long }
        elseif reason.kind ~= "bound" then
            Add(long)
        end
    end
    for _, itemId in ipairs(sum and sum.missing or {}) do
        local _, _, now = ctx.priceOf(itemId)
        if ctx.loading and ctx.loading(itemId) then
            Add("loading")
        elseif now and now.old then
            old[#old + 1] = { itemId = itemId, info = now.info }
        else
            Add("no price for " .. nameOf(itemId))
        end
    end
    for _, entry in ipairs(old) do From(entry.itemId, entry.info, entry.long) end

    -- prices that count, of an earlier day than the others
    if plan and ctx.priceOf then
        local walk = Plans().Walk({ { plan = plan, n = n } }, ctx.ways, nil)
        for _, itemId in ipairs(walk.order) do
            if walk.items[itemId].buy > 0 then
                local price, kind, now = ctx.priceOf(itemId)
                if price and kind == "market" and now and IsOlder(now.info, scan) then From(itemId, now.info) end
            end
        end
    else
        for _, item in ipairs(row.items or {}) do
            if row.group ~= "unjudged" and item.kind == "market" and IsOlder(item.info, scan) then
                From(item.itemId, item.info)
            end
        end
    end
    if row.group ~= "unjudged" and IsOlder(row.saleInfo, scan) then From(row.recipe.output, row.saleInfo) end

    -- crafts the stock allows
    local walked = plan
    if not walked and (row.boundCrafts or reason and reason.kind == "bound") then
        walked = Plans().Build(row, ctx.stock)
    end
    if walked then
        local most, short = CraftLimit(walked, ctx.ways, ctx.stock, n)
        if most then
            Add("only " .. Plural(most, "craft", "crafts") .. ": " .. JoinedNames(short, nameOf) .. " cannot be bought")
        end
    end

    if row.group == "never" or (row.group ~= "unjudged" and plan and not plan.can) then
        Add("under Min profit at any price")
    end
    if sum then
        local ids = {}
        for itemId in pairs(sum.leftover) do ids[#ids + 1] = itemId end
        table.sort(ids)
        for _, itemId in ipairs(ids) do Add(sum.leftover[itemId] .. " " .. nameOf(itemId) .. " left over") end
    end
    local tags = row.tags or {}
    if tags.cooldown then Add("cooldown") end
    if tags.needs and #tags.needs > 0 then Add("needs " .. table.concat(tags.needs, ", ")) end
    if row.disputed or tags.disagree then Add("prices disagree") end
    if row.sellInstead then Add("reagents sell for more than the craft") end
    return out
end

function V.Notes(row, sum, plan, n, ctx)
    local out = {}
    for i, note in ipairs(CollectNotes(row, sum, plan, n, ctx)) do out[i] = note.text end
    return out
end

local function NoteLines(notes, lines)
    for _, note in ipairs(notes) do
        lines[#lines + 1] = { note.long or note.text, ORANGE[1], ORANGE[2], ORANGE[3] }
    end
    return lines
end

-- The list ------------------------------------------------------------------------

local function SortValue(row, sort)   -- the higher one goes first
    if sort == "cost" then return -row.C end
    if sort == "sale" then return row.S end
    if sort == "unsold" then return V.Unsold(row) end
    return row.leaves
end

local function InOrderOf(sort)
    return function(a, b)
        local da, db = Disputed(a), Disputed(b)
        if da ~= db then return db end
        local va, vb = SortValue(a, sort), SortValue(b, sort)
        if va ~= vb then return va > vb end
        if a.leaves ~= b.leaves then return a.leaves > b.leaves end
        return ByName(a, b)
    end
end

-- The judged rows that show, those that lose money, and those without a figure. Fewer
-- than MIN_SHOWN earning ones: the nearest losing ones follow them.
local function Sections(rows, sort)
    local shown, lose, unjudged = {}, {}, {}
    for _, row in ipairs(rows) do
        local list = row.group == "unjudged" and unjudged or row.leaves < 0 and lose or shown
        list[#list + 1] = row
    end
    table.sort(shown, InOrderOf(sort))
    table.sort(lose, InOrderOf("profit"))
    table.sort(unjudged, ByName)
    local near, rest = {}, {}
    for i, row in ipairs(lose) do
        local list = i <= V.MIN_SHOWN - #shown and near or rest
        list[#list + 1] = row
    end
    table.sort(near, InOrderOf(sort))
    table.sort(rest, InOrderOf(sort))
    for _, row in ipairs(near) do shown[#shown + 1] = row end
    return shown, rest, unjudged
end

local function SureColor(copper, wanted)
    return copper < 0 and RED or copper < wanted and PALE or GREEN
end

local function MoneyCells(row, mode, Z)
    if row.group == "unjudged" then
        local none = { text = "-", color = GREY }
        return { none, none, none }
    end
    local cost = { text = Money(row.C), color = WHITE }
    local profit = { text = Money(row.leaves) }
    if SoldToVendor(row, mode) then
        profit.color = SureColor(row.leaves, Z)
    else
        profit.color = row.leaves < 0 and RED or BLUE
    end
    if mode ~= "auction" then return { cost, { text = Money(row.S), color = WHITE }, profit } end
    local unsold = V.Unsold(row)
    return { cost, profit, { text = Money(unsold), color = unsold < 0 and RED or GREEN } }
end

local function RecipeName(recipe) return recipe.name or ("recipe " .. recipe.id) end

function V.List(state, prefs, ui)
    prefs, ui = prefs or {}, ui or {}
    if state.kind ~= "ok" then return {}, nil end
    local head = state.head or {}
    local mode, Z = head.mode or prefs.mode or "vendor", head.minLeave or 0
    local _, sort = V.Columns(mode, prefs.sort)
    local ctx = { nameOf = ui.names or head.names, scan = head.scan, stock = state.stock }
    local ordered = {}
    for _, pick in ipairs(ui.order and ui.order.picks or {}) do ordered[pick.id] = pick.n end

    local out, firstId = {}, nil
    local function Recipe(row)
        local id, output = row.recipe.id, row.recipe.output
        local notes = CollectNotes(row, nil, nil, 1, ctx)
        firstId = firstId or id
        out[#out + 1] = {
            kind = "entry", recipeId = id, itemId = output, text = RecipeName(row.recipe),
            icon = output and ui.icon and ui.icon(output) or nil,
            mark = #notes > 0 or nil, suffix = ordered[id] and "x" .. ordered[id] or nil,
            cells = MoneyCells(row, mode, Z), selected = ui.sel == id,
            tooltip = #notes > 0 and NoteLines(notes, {}) or nil,
            onClick = function() if ui.onRow then ui.onRow(id) end end,
        }
    end
    local function FoldOf(name, text, rows)
        if #rows == 0 then return end
        local open = ui.folds and ui.folds[name]
        out[#out + 1] = { kind = "group", fold = name, text = #rows .. text, toggle = open and "open" or "closed",
            onClick = function() if ui.onFold then ui.onFold(name) end end }
        if open then for _, row in ipairs(rows) do Recipe(row) end end
    end

    local shown, lose, unjudged = Sections(state.result and state.result.rows or {}, sort)
    for _, row in ipairs(shown) do Recipe(row) end
    FoldOf("lose", #lose == 1 and " loses money" or " lose money", lose)
    FoldOf("unjudged", " without a price", unjudged)
    return out, firstId
end

-- The three boxes -------------------------------------------------------------------

function V.Boxes(sum, mode, saleCaption, wanted)
    local auction = mode == "auction"
    local sale = { key = "sale", caption = saleCaption or (auction and "If sold" or "Vendor pays"), notes = {} }
    local cost = { key = "cost", caption = "Reagents", notes = {} }
    local profit = { key = "profit", caption = "Profit", strong = true, notes = {} }
    local boxes = { sale, cost, profit }
    -- (Crafts that cannot be made for want of something nobody sells have no sum.)
    if sum and sum.profit and #sum.short == 0 then
        sale.amount, sale.amountColor = Money(sum.sale), auction and BLUE or GREEN
        cost.amount, cost.amountColor = Money(sum.cost), WHITE
        cost.notes[1] = { label = "still to buy", amount = Money(sum.stillToBuy) }
        profit.amount = Money(sum.profit)
        if auction then
            profit.amountColor = sum.profit < 0 and RED or BLUE
            profit.notes[1] = { label = "unsold", amount = Money(sum.unsoldProfit) }
        else
            profit.amountColor = SureColor(sum.profit, wanted or 0)
            if sum.atMax then profit.notes[1] = { label = "at max prices", amount = Money(sum.atMax) } end
        end
    else
        for _, box in ipairs(boxes) do box.amount, box.amountColor = "-", GREY end
    end
    return { boxes = boxes, operators = { "-", "=" }, footnotes = {} }
end

-- The reagent table -----------------------------------------------------------------

function V.ReagentColumns(scan)
    return {
        { key = "name", text = "Reagent" },
        { key = "have", text = "Have" },
        { key = "buy", text = "Buy" },
        { key = "price", text = "Price", sub = V.ScanText(scan),
          tooltip = { "Last price update.", "A search updates only the items it found." } },
        { key = "max", text = "Max price", sub = "each" },
    }, "max"
end

-- The places items are used at: the recipes' own reagents, and under each the materials
-- of making it, merged by item. place = { item, nodes, used (by the ways chosen now),
-- depth, own = the own reagent it stands under (itself for one), parts = { place, ... } }.
local function Places(picks, ways)
    local P, places = Plans(), {}
    local function Put(list, node, used, depth, own)
        local place
        for _, other in ipairs(list) do if other.item == node.item then place = other end end
        if not place then
            place = { item = node.item, nodes = {}, used = false, depth = depth, parts = {} }
            place.own = own or place
            list[#list + 1] = place
        end
        place.nodes[#place.nodes + 1] = node
        place.used = place.used or used
        for _, part in ipairs(node.make and node.make.parts or {}) do
            Put(place.parts, part, used and P.Way(node, ways) == "make", depth + 1, place.own)
        end
    end
    for _, pick in ipairs(picks) do
        for _, node in ipairs(pick.plan.nodes) do Put(places, node, true, 0) end
    end
    return places
end

local function AnyNode(place, holds)
    for _, node in ipairs(place.nodes) do if holds(node) then return true end end
    return false
end

local function Offers(place, way)
    return AnyNode(place, function(node) return node.offer ~= nil and node.offer[way] end)
end

local function IsBound(node) return node.bound or node.way == "bound" end

-- Own reagents from the auction house (and those he can make: a switch must not move the
-- row under the mouse), then a vendor's, then what cannot be bought.
local function Class(place)
    if AnyNode(place, IsBound) and not AnyNode(place, function(node) return node.make end) then return 3 end
    if AnyNode(place, function(node) return node.vendor end) and not Offers(place, "make") then return 2 end
    return 1
end

local function InShoppingOrder(places)
    local out = {}
    for class = 1, 3 do
        for _, place in ipairs(places) do
            if Class(place) == class then out[#out + 1] = place end
        end
    end
    return out
end

-- The lowest max among the nodes of an item that these ways make: what one of it may cost
-- ready-made. P.Maxes leaves such nodes out.
local function MadeMax(plans, ways, itemId)
    local P, entry = Plans(), nil
    local function Go(node, recipeId)
        if P.Way(node, ways) ~= "make" then return end
        if node.item == itemId then
            if not entry then
                entry = { max = node.max, by = recipeId }
            elseif entry.max and (not node.max or node.max < entry.max) then
                entry.max, entry.by = node.max, recipeId
            end
        end
        for _, part in ipairs(node.make.parts) do Go(part, recipeId) end
    end
    for _, pick in ipairs(plans) do
        for _, node in ipairs(pick.plan.nodes) do Go(node, pick.plan.id) end
    end
    return entry
end

-- The Max price of a place: function(place) -> copper | "vendor" | nil, by.
local function MaxReader(picks, plans, ways, kindOf)
    local P = Plans()
    local bought, kept = P.Maxes(picks, ways), {}
    local function With(itemId, way)   -- the ways with one of them switched, and their max prices
        local key = itemId .. way
        if not kept[key] then
            local switched = {}
            for id, chosen in pairs(ways) do switched[id] = chosen end
            switched[itemId] = way
            kept[key] = { ways = switched, maxes = P.Maxes(plans, switched) }
        end
        return kept[key]
    end
    local now = { ways = ways, maxes = P.Maxes(plans, ways) }

    local function Under(place, set)   -- with `set`, under which the place is in use
        local entry = set.maxes[place.item]
        if not entry and AnyNode(place, function(node) return P.Way(node, set.ways) == "make" end) then
            entry = MadeMax(plans, set.ways, place.item)
        end
        if entry then return entry.max, entry.by end
        if AnyNode(place, function(node) return node.vendor end) and kindOf(place.item) == "fixed" then
            return "vendor"
        end
    end

    return function(place)
        if AnyNode(place, IsBound) then return nil end
        if not place.used then   -- a material of the way not taken
            if not Offers(place.own, "make") then return nil end
            return Under(place, With(place.own.item, "make"))
        end
        local made = AnyNode(place, function(node) return P.Way(node, ways) == "make" end)
        if made and place.own == place and not bought[place.item] then   -- his own to switch
            if not Offers(place, "buy") then return nil end
            local entry = With(place.item, "buy").maxes[place.item]
            if entry then return entry.max, entry.by end
        end
        return Under(place, now)
    end
end

local SOURCES = { { "bags", "Bags" }, { "bank", "Bank" }, { "mail", "Mail" }, { "auctions", "Auctions" },
                  { "guildBank", "Guild bank" } }

-- Where the units of an item are, as tooltip lines; nil when that is not known.
local function WhereLines(where)
    if not where then return nil end
    local lines, alts = {}, {}
    for _, source in ipairs(SOURCES) do
        if (where[source[1]] or 0) > 0 then lines[#lines + 1] = { source[2] .. " " .. where[source[1]] } end
    end
    for name in pairs(where.alts or {}) do alts[#alts + 1] = name end
    table.sort(alts)
    for _, name in ipairs(alts) do
        local parts = {}
        for _, source in ipairs(SOURCES) do
            local units = where.alts[name][source[1]] or 0
            if units > 0 then parts[#parts + 1] = source[2]:lower() .. " " .. units end
        end
        if #parts > 0 then lines[#lines + 1] = { name .. ": " .. table.concat(parts, ", ") } end
    end
    return #lines > 0 and lines or nil
end

-- The Price cell: what one costs now.
local function PutPrice(desc, place, ctx, toBuy, max)
    local itemId = place.item
    local price, kind, now = ctx.priceOf(itemId)
    local info, scan = now and now.info, ctx.scan
    local text, color, sub = "no price", GREY, nil
    local typed = true   -- a price of his own would count
    local lines = {}
    if ctx.loading and ctx.loading(itemId) then
        text, typed = "loading", false
    elseif kind == "bound" or AnyNode(place, IsBound) then
        text, typed = "-", false
        lines[1] = { "Cannot be bought." }
        if price and AnyNode(place, function(node) return node.way == "bound" end) then
            lines[2] = { "Counted at the " .. Money(price) .. " a vendor pays for it." }
        end
    elseif price then
        text, color = Money(price), WHITE
        if place.used and toBuy > 0 and type(max) == "number" and price > max then color = RED end
        if kind == "fixed" then typed = false end
        if info and info.yours then
            sub = GOLD_CODE .. "yours|r"
        elseif kind == "market" and IsOlder(info, scan) then
            sub = ORANGE_CODE .. (DateOf(info, scan) or "no date") .. "|r"
        elseif kind == "market" and info and (info.source or ""):find("^TSM") and not (scan and scan.tsm) then
            sub = "TSM"
        end
        desc.price = price
    elseif now and now.old and info and info.price then   -- too old to count: seen, not used
        text = Money(math.ceil(info.price))
        sub = ORANGE_CODE .. (DateOf(info, scan) or "no date") .. "|r"
    end
    desc.cols[3], desc.colColors[3], desc.colSubs[3] = text, color, sub

    if #lines == 0 and info and info.source and info.source ~= "none" then lines[1] = { info.source } end
    local onClick
    if typed and ctx.houseKey and ctx.onPrice then
        lines[#lines + 1] = { "Click to type your own price" }
        onClick = function() ctx.onPrice(itemId, desc) end
    end
    if #lines > 0 then desc.colButtons[3] = { tooltip = lines, onClick = onClick } end
end

-- The Buy cell of the one place that has the counts of an item.
local function PutBuy(desc, place, ways, sum, ctx)
    local itemId, P = place.item, Plans()
    local item, make = sum.items[itemId], sum.makes[itemId]
    local toBuy, toMake = item and item.buy or 0, make and make.units or 0
    desc.toBuy, desc.toMake = toBuy, toMake
    if toBuy == 0 and toMake == 0 then
        for _, short in ipairs(sum.short) do
            if short == itemId then
                desc.cols[2], desc.colColors[2] = "-", ORANGE
                return
            end
        end
        desc.colChecks[2] = true
        return
    end
    -- the way chosen for the item; a recipe that does not offer it keeps its own
    local way = ways[itemId]
    if not (way and Offers(place, way)) then way = P.Way(place.nodes[1], ways) end
    if way ~= "make" then way = "buy" end
    local switch = Offers(place, "buy") and Offers(place, "make")
    local units = way == "make" and toMake or toBuy
    if units == 0 then   -- the stock covers what is got the chosen way
        way, switch = way == "make" and "buy" or "make", false
        units = way == "make" and toMake or toBuy
    end
    if way == "make" then
        desc.cols[2] = "make " .. units
        if toBuy > 0 then desc.colSubs[2] = "buy " .. toBuy end
    else
        desc.cols[2] = switch and "buy " .. units or tostring(units)
        if toMake > 0 then desc.colSubs[2] = "make " .. toMake end
    end
    if switch then
        local other = way == "make" and "buy" or "make"
        desc.colButtons[2] = { plate = true, tooltip = { { "Click to " .. other .. " it instead" } },
            onClick = function() if ctx.onWay then ctx.onWay(itemId, other) end end }
    end
end

function V.Reagents(picks, ways, sum, ctx)
    ways = ways or {}
    local plans = ctx.plans or picks
    local tree = InShoppingOrder(Places(picks, ways))
    local function KindOf(itemId)
        local _, kind = ctx.priceOf(itemId)
        return kind
    end
    local MaxOf = MaxReader(picks, plans, ways, KindOf)

    -- The place with the counts of an item: an own reagent, else its first material in use,
    -- else its first material.
    local holder, drawn = {}, {}
    local function List(place)
        drawn[#drawn + 1] = place
        for _, part in ipairs(place.parts) do List(part) end
    end
    for _, place in ipairs(tree) do List(place) end
    for _, place in ipairs(tree) do holder[place.item] = place end
    for _, used in ipairs({ true, false }) do
        for _, place in ipairs(drawn) do
            if place.used == used and not holder[place.item] then holder[place.item] = place end
        end
    end

    local rows = {}
    for i, place in ipairs(drawn) do
        local itemId = place.item
        local desc = { kind = "cols", layout = "order", goldCol = 4, indent = place.depth, itemId = itemId,
            text = ctx.nameOf(itemId), icon = ctx.icon and ctx.icon(itemId) or nil,
            alpha = not place.used and DIMMED or nil, dimmed = not place.used or nil,
            cols = { "", "", "", "" }, colColors = {}, colSubs = {}, colChecks = {}, colButtons = {} }
        rows[i] = desc
        if holder[itemId] == place then
            local have = ctx.stock and ctx.stock[itemId] or 0
            desc.cols[1], desc.have = tostring(have), have
            local lines = have > 0 and WhereLines(ctx.breakdown and ctx.breakdown[itemId])
            if lines then desc.colButtons[1] = { tooltip = lines } end
            if place.used then PutBuy(desc, place, ways, sum, ctx) end
        end

        local max, by = MaxOf(place)
        desc.cols[4] = type(max) == "number" and Money(max) or max or "-"
        desc.colColors[4] = type(max) == "number" and GOLD or GREY
        desc.max = type(max) == "number" and max or nil
        if desc.max and by and (#picks > 1 or by ~= picks[1].plan.id) and #plans > 1 then
            desc.colButtons[4] = { tooltip = { { "Set by " .. ctx.recipeName(by) } } }
        end
        local item = sum.items[itemId]
        PutPrice(desc, place, ctx, item and item.buy or 0, max)

        for _, node in ipairs(place.nodes) do
            local needs = node.make and node.make.needs
            if needs and not desc.tooltip then desc.tooltip = { { "needs " .. table.concat(needs, ", ") } } end
        end
    end
    return rows
end

-- The chosen recipe -----------------------------------------------------------------

-- The ways the panel of a recipe that is not in the order shows, which adding it gives the
-- order: the order's own, over them the ones chosen here, and the cheaper way said out loud
-- where neither chose.
local function ShownWays(plan, chosen, ordered)
    local ways = {}
    for itemId, way in pairs(ordered) do ways[itemId] = way end
    for _, node in ipairs(plan and plan.nodes or {}) do
        local mine = chosen and chosen[node.item]
        if mine and node.offer[mine] then
            ways[node.item] = mine
        elseif not ways[node.item] and node.offer.buy and node.offer.make then
            ways[node.item] = Plans().Way(node, nil)
        end
    end
    return ways
end

-- Items whose data the game has not sent yet, as far as this recipe waits for them.
local function LoadingReader(state, row)
    local waiting = {}
    for i, option in ipairs(row.choices or {}) do
        local missing = option.how == "missing" and option.missing
        if missing and missing.kind == "loading" then
            waiting[row.recipe.reagents[i].itemId], waiting[missing.itemId] = true, true
        end
    end
    return function(itemId) return waiting[itemId] or (state.waits and state.waits[itemId]) or false end
end

function V.Panel(state, row, ui)
    local P, head = Plans(), state.head or {}
    local id, n, mode = row.recipe.id, WholeCrafts(ui.n), head.mode or "vendor"
    local order = ui.order or { picks = {}, ways = {} }
    local live = P.Build(row, state.stock)
    local saved, others, recipeNames = nil, {}, { [id] = RecipeName(row.recipe) }
    for _, pick in ipairs(order.picks) do
        recipeNames[pick.id] = recipeNames[pick.id] or pick.name
        if pick.id == id then saved = pick else others[#others + 1] = pick end
    end
    local changed = saved ~= nil and not P.Fits(saved.plan, row.recipe)
    local inOrder = saved ~= nil and not changed

    local plan = inOrder and saved.plan or live
    local ways
    if inOrder then
        ways = {}
        for itemId, way in pairs(order.ways) do ways[itemId] = way end
    else
        ways = ShownWays(live, ui.ways, order.ways)
    end

    -- at auction, a row that sells better to a vendor has a sure sum
    local toVendor = mode ~= "auction" or (row.group ~= "unjudged" and SoldToVendor(row, mode))
    local ctx = {
        ways = ways, priceOf = ui.priceOf, stock = state.stock, breakdown = state.breakdown, scan = head.scan,
        houseKey = ui.houseKey, nameOf = ui.names or head.names, icon = ui.icon, onWay = ui.onWay,
        onPrice = ui.onPrice, loading = LoadingReader(state, row), changed = changed,
        recipeName = function(recipeId) return recipeNames[recipeId] or "recipe " .. recipeId end,
    }
    local sum, rows, step = nil, {}, 1
    if plan then
        local pick = { plan = plan, n = n }
        -- a recipe without figures in the list has none here
        if row.group ~= "unjudged" then pick.sale = { S = row.S, vendorS = row.vendorS } end
        ctx.plans = { pick }   -- first: of two alike it is not said that another sets it
        for _, other in ipairs(others) do ctx.plans[#ctx.plans + 1] = other end
        sum = P.Sum({ pick }, ways, state.stock, ui.priceOf, ctx.plans)   -- the max prices the table shows
        rows = V.Reagents({ pick }, ways, sum, ctx)
        step = P.Batch(plan, ways)
    end

    local short = sum ~= nil and #sum.short > 0
    local addable = sum ~= nil and sum.profit ~= nil and not short and live ~= nil and live.can
    local button
    if changed then
        button = { text = "Update max prices", enabled = addable, action = "update" }
    elseif inOrder and n ~= saved.n then
        button = { text = "Set to " .. n, enabled = not short, action = "count" }
    elseif inOrder and live and live.can and (saved.mode ~= mode or not P.Same(live, saved.plan)) then
        button = { text = "Update max prices", enabled = true, action = "update" }
    elseif inOrder then
        button = { text = "In Shopping", enabled = false }
    else
        button = { text = "Add " .. n .. " to Shopping", enabled = addable, action = "add" }
    end

    local notes = CollectNotes(row, sum, plan, n, ctx)
    local titles, sorted = V.ReagentColumns(head.scan)
    local output = row.recipe.output
    return {
        id = id, itemId = output, icon = output and ui.icon and ui.icon(output) or nil, name = recipeNames[id],
        tooltip = NoteLines(notes, { { recipeNames[id] } }), note = notes[1] and notes[1].text or nil,
        n = n, step = step, mode = mode, inOrder = inOrder,
        cost = V.Boxes(sum, toVendor and "vendor" or "auction", nil, n * (head.minLeave or 0)),
        titles = titles, titlesSorted = sorted, rows = rows, button = button, plan = live, ways = ways, sum = sum,
    }
end
