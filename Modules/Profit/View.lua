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
