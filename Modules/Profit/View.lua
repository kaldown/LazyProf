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
    return "Potential, not sure. Counts the lowest listing of today less the " .. cut .. "% cut. " ..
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
