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
local ADDON_NAME, LazyProf = ...

local V = {}
LazyProf.ProfitView = V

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
