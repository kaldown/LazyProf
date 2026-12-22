-- Modules/Profit/View.lua
-- The Profit tab as data: the recipe list, the chosen recipe under it, and the line that
-- stands where there is no list. Pure: it calls no game function but `date`, and judges
-- nothing. LazyProf.ProfitPlan does the sums and max prices, LazyProf.ProfitReport
-- words the reasons. Nothing is written, and nothing is remembered between calls but
-- whether a judged row's plan can be added (as long as the row lives); the
-- number, the ways, the selection and the folds come in through `ui`. Texts carry money
-- as "1g 2s 3c". Colour tables handed out are shared: read-only.
--
--   V.StateRows(state, profName) -> rows | nil, listFollows
--       RowList line rows for the list's place. noBook / oldBook, notice, error: one
--       line, no list. ok: a grey loading line when head.loading > 0, else "No recipe
--       can be judged." when no row is judged; listFollows = true (V.List draws the
--       list); nil rows when nothing stands above the list.
--   V.Unsold(row) -> vendorS - C: what a craft leaves when it does not sell at auction
--   V.AuctionTip() -> text   what selling at auction counts, for that button's tooltip
--   V.Columns(mode, sort, reversed) -> columns, sortShown, "up" | "down"
--       for CreateColumnTitles, without widths; "up": the lowest first
--       { key, text, sub, sortable }; keys name, cost, sale, profit (vendor) or name, cost,
--       profit, unsold (auction). A sort the mode has no column for shows as profit,
--       and then `reversed` (the other way round than the column starts) does not count.
--   V.List(state, prefs, ui) -> rows, firstId        state as Profit:TabState gives it;
--       prefs = { sort, reversed, mode } (mode only when head.mode says none)
--       ui = { sel, folds = { cheaper, never, unjudged }, order, icon(itemId),
--       names(itemId) (else head.names), onRow(recipeId), onFold(name of a fold) }
--       Min profit (head.minLeave) filters: on top only the recipes that leave it today
--       (row.group "earns"), as `entry` rows { recipeId, itemId, text, icon, mark, suffix
--       "x50", cells, selected, tooltip, onClick }. Then the folds, `group` rows { fold,
--       text, toggle = "open" | "closed", auto, tooltip, onClick }, each followed by its
--       recipes when open, none drawn when empty:
--         cheaper   "falls": would leave it with cheaper auction reagents
--         never     "never", and a "falls" row whose plan of now cannot be added (plan.can
--                   is false): exactly the recipes V.Panel, not showing a saved plan, calls
--                   "under Min profit at any price"
--         unjudged  no figures, by name
--       ui.folds[name]: true = the player opened it, false = closed it, nil = automatic:
--       closed, but `cheaper` is open while nothing is on top (then `auto` = true). With
--       nothing on top, a recipe judged and nothing loading, a grey `line` row (note =
--       "none") stands first and says so.
--       The recipes on top and those of each fold are sorted on their own. Cost: lowest
--       first; the others highest first (prefs.reversed: the other way round); then the
--       higher `leaves`, name, id; a sale price
--       two sources disagree on last. firstId: the first recipe drawn, on top or in a
--       fold, nil when none is.
--   V.ScanText(scan) -> "21 Dec 23:50" | "21 Dec" | "TSM" | "no scan"   (head.scan)
--   V.DayText(now, ageDays) -> "21 Dec"              local time
--   V.Notes(row, sum, plan, n, ctx) -> { text, ... } what to know, the most pressing first
--       ctx = { nameOf, scan, stock (as judged with), ways, priceOf, loading, changed, unread,
--       mode, minLeave, stale }. A list row has neither sum nor plan (n = 1): then the judged
--       row's own figures speak. With minLeave, a "falls" row in reach says by how many percent
--       its auction reagents must get cheaper together, in whole batches with nothing owned:
--       for the ways shown, rounded up. Not when changed, unread or stale (the max prices
--       shown are not those of now).
--   V.WhyNoCost(reason, missing, ctx) -> { { text, long }, ... }   what a cost waits for:
--       reason = a judged row's `reason` | nil, missing = P.Sum's list | nil, ctx = { nameOf,
--       scan, priceOf (with `missing`), loading }. Nothing about crafts the stock limits.
--   V.LimitNote(plan, ways, stock, n, nameOf, before) -> text, most | nil   "only 3 crafts:
--       <reagent> cannot be bought"; nil when nothing limits the crafts. `before`: picks that
--       take from the same stock first. most < n: n crafts cannot be made.
--   V.RecipeReader(state) -> function(recipeId) -> recipe | nil | false, profession   the
--       recipes this character knows, of every profession judged with; false for one in a
--       saved book that cannot be read until that profession was opened (state.unread);
--       none for a state that is not "ok"
--   V.LoadingReader(state, rows, priceOf) -> function(itemId) -> bool   whether an item's data
--       is still on its way, as far as these judged rows wait for it
--   V.Boxes(sum, mode, saleCaption, wanted, plain) -> cost  for CreateSumBoxes; keys sale,
--       cost, profit. `wanted`: copper all crafts together are to leave (under it the profit is
--       pale). "-" in all three without a sum, or when something that cannot be bought is
--       short. saleCaption nil: "Vendor pays" / "If sold". plain: no gold frame for the profit.
--       The notes "to buy", "at max prices" and "unsold" carry a tooltip.
--   V.ReagentColumns(scan, inOrder) -> columns, sortedKey     titles of the reagent table;
--       inOrder: of the order's, whose max prices are those each recipe was added with
--   V.Reagents(picks, ways, sum, ctx) -> rows        the reagent table of one recipe or an
--       order; sum = P.Sum(picks, ways, ctx.stock, ctx.priceOf).
--       ctx = { plans = picks that count for the max prices (default picks), priceOf, stock,
--       breakdown, scan, houseKey, nameOf(itemId), recipeName(recipeId), icon(itemId),
--       loading(itemId) -> bool (optional), onWay(itemId, way), onPrice(itemId, desc) }
--       priceOf(itemId) -> copper | nil, kind, now (Profit.PriceNow's table)
--       `cols` rows of layout "order": cells Have, Buy, Price, Max price, and as numbers
--       have, toBuy, toMake (only in the row with the counts of its item), price, max; `place`
--       names the row's place in the table and stays the same between redraws.
--       Only what the ways chosen use has a row: an own reagent, and under one that is made
--       its materials. An item at several places has its counts once: at the own reagent,
--       else at its first material. Its way is one for the table; what recipes that do not
--       offer it still get the other way stands under it.
--       `switch` { way, onWay, tooltip }: on every own reagent both ways are offered for,
--       whatever the stock covers. Buy: units to buy, "make N" in grey (no button), a tick
--       when neither is left to do.
--       Price: colBoxes[3] exactly where a click types a price of his own (an auction price,
--       "no price", one too old to count; only with ctx.houseKey), "yours" on one he typed.
--       Red: above the max with units to buy.
--       Max price: the lowest over ctx.plans for what is bought; for what is only made, what
--       it would be bought ready, in a dimmer gold beside a grey price ("-" when buying is
--       not offered); "vendor" when bought there.
--   V.Panel(state, row, ui) -> panel                 the chosen recipe
--       ui = { n, ways = { [itemId] = way }, order, priceOf, houseKey, icon, names, onWay,
--       onPrice, recipeOf (optional: V.RecipeReader's; without it a changed recipe of a made
--       reagent is not noticed) }; order as ProfitOrder:Get gives it. n: 1 to 9999; anything else is brought
--       into that range (a fraction cut off, no number 1) and panel.n says what was used.
--       "at max prices" is every needed unit at the max price the table shows.
--       panel = { id, itemId, icon, name, tooltip, note (first of the notes | nil), n, step,
--       mode, inOrder, cost, titles, titlesSorted, rows, sum,
--       button = { text, enabled, action = "add" | "count" | "update" | nil },
--       plan = the plan of now, to add or update with, ways = the ways shown, to add with }
--       A recipe in the order shows the order's plan and ways. One whose saved plan no
--       longer fits the game's recipes is shown as if it were not there.
local ADDON_NAME, LazyProf = ...

local V = {}
LazyProf.ProfitView = V

local GREY = { 0.7, 0.7, 0.7 }
local GREEN = { 0.4, 1, 0.4 }
local ORANGE = { 1, 0.5, 0 }

local WHITE = { 1, 1, 1 }
local PALE = { 1, 0.85, 0.45 }
local RED = { 1, 0.3, 0.3 }
local BLUE = { 0.45, 0.75, 1 }
local ORANGE_CODE = "|cffff8000"

function V.Unsold(row)
    return row.vendorS - row.C
end

local function Disputed(row) return row.tags and row.tags.disagree and true or false end

local function ByName(a, b)
    local nameA, nameB = a.recipe.name or "", b.recipe.name or ""
    if nameA ~= nameB then return nameA < nameB end
    return a.recipe.id < b.recipe.id
end

local function Plural(n, one, many) return n .. " " .. (n == 1 and one or many) end

local function Report() return LazyProf.ProfitReport end
local function Money(copper) return Report().Money(copper) end

-- A row whose sale is a vendor's: vendor mode, or no auction price counted.
local function SoldToVendor(row, mode) return mode ~= "auction" or row.saleInfo == nil end

function V.AuctionTip()
    local cut = math.floor((LazyProf.Constants.AUCTION_CUT or 0) * 100 + 0.5)
    return "Potential, not sure. Counts the lowest listing less the " .. cut ..
        "% cut; one of an earlier day says so. It cannot tell one stray listing from a market, " ..
        "nor whether yours will sell. Unsold, the deposit is lost."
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

local GOLD = { 1, 0.82, 0 }
local DIM_GOLD = { 0.62, 0.52, 0.14 }   -- the max of what is made, not bought (a guess until a screenshot)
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

function V.Columns(mode, sort, reversed)
    local columns, shown = Copied(COLUMNS[mode] or COLUMNS.vendor), "profit"
    for _, column in ipairs(columns) do
        if column.sortable and column.key == sort then shown = sort end
    end
    local up = shown == "cost"
    if reversed and shown == sort then up = not up end
    return columns, shown, up and "up" or "down"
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
-- `before` (optional): picks that take from the stock first; what they lack is not counted.
local function CraftLimit(plan, ways, stock, n, before)
    local function Short(crafts, owned)
        local picks = {}
        for i, pick in ipairs(before or {}) do picks[i] = pick end
        local lacked = #picks > 0 and Plans().Walk(picks, ways, owned).lack or {}
        picks[#picks + 1] = { plan = plan, n = crafts }
        local walk, short = Plans().Walk(picks, ways, owned), {}
        for _, itemId in ipairs(walk.short) do
            if walk.lack[itemId] > (lacked[itemId] or 0) then short[#short + 1] = itemId end
        end
        return short
    end
    local low, high = 0, n
    if #Short(n, stock) == 0 then
        if #Short(1, nil) == 0 then return nil end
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

function V.LimitNote(plan, ways, stock, n, nameOf, before)
    local most, short = CraftLimit(plan, ways, stock, n, before)
    if not most then return nil end
    return "only " .. Plural(most, "craft", "crafts") .. ": " .. JoinedNames(short, nameOf) .. " cannot be bought", most
end

local function PriceDayNote(itemId, info, ctx)
    local day = DateOf(info or {}, ctx.scan)
    return "price of " .. ctx.nameOf(itemId) .. (day and " is from " .. day or " has no known age")
end

function V.WhyNoCost(reason, missing, ctx)
    local out, old = {}, {}
    local function Add(text, long) out[#out + 1] = { text = text, long = long } end
    if reason then   -- what the engine says, then what the sum lacks
        local long = Report().ReasonText(reason, { names = ctx.nameOf })
        if reason.kind == "loading" then
            Add("loading")
        elseif reason.kind == "noPrice" then
            Add("no price for " .. ctx.nameOf(reason.itemId), long)
        elseif reason.kind == "old" then
            old[1] = { itemId = reason.itemId, info = { ageDays = reason.days }, long = long }
        elseif reason.kind ~= "bound" then
            Add(long)
        end
    end
    for _, itemId in ipairs(missing or {}) do
        local _, _, now = ctx.priceOf(itemId)
        if ctx.loading and ctx.loading(itemId) then
            Add("loading")
        elseif now and now.old then
            old[#old + 1] = { itemId = itemId, info = now.info }
        else
            Add("no price for " .. ctx.nameOf(itemId))
        end
    end
    for _, entry in ipairs(old) do Add(PriceDayNote(entry.itemId, entry.info, ctx), entry.long) end
    return out
end

-- A price of this many days ago or more puts the dot on a recipe; a younger one is only
-- in its tooltip. (After one search on a new day nearly every other price is of yesterday.)
local MARK_DAYS = 2

-- The recipe's plan as of now: what the panel shows and adds, and what the list asks.
local function LivePlan(row, stock) return Plans().Build(row, stock) end

-- [judged row] = whether its plan says Min profit is out of reach. A row belongs to one
-- judgement and its stock, so the answer holds as long as the row: a redraw builds no plan.
local outOfReach = setmetatable({}, { __mode = "k" })

local function OutOfReach(row, stock)
    local answer = outOfReach[row]
    if answer == nil then
        local plan = LivePlan(row, stock)
        answer = plan ~= nil and not plan.can
        outOfReach[row] = answer
    end
    return answer
end

-- By how many whole percent the auction-priced reagents must fall together so that a craft
-- leaves Min profit, rounded up; nil when they need not, or when that is not known. With a
-- plan for the ways shown, else for the engine's. All in whole copper: 100 is multiplied in
-- before the one division, so a figure that comes out even is not rounded away from it.
local function PercentCheaper(row, plan, ctx)
    local market, short   -- a whole batch: what its auction units cost, what it leaves too little
    if not plan then
        market = row.M_b
        short = market and market + row.F_b + row.Z_b - row.S_b
    elseif ctx.priceOf then
        local n = Plans().Batch(plan, ctx.ways)
        local sum = Plans().Sum({ { plan = plan, n = n, sale = { S = row.S, vendorS = row.vendorS } } },
            ctx.ways, nil, ctx.priceOf)
        if sum.profit then
            market, short = 0, n * ctx.minLeave - sum.profit
            for itemId, item in pairs(sum.items) do
                local price, kind = ctx.priceOf(itemId)
                if item.buy > 0 and kind == "market" then market = market + item.buy * price end
            end
        end
    end
    if not market or market <= 0 or short <= 0 then return nil end
    return math.ceil(100 * short / market)
end

-- -> text, long
local function CheaperNote(percent, minLeave, auction)
    local cheaper = (percent > 99 and "over 99%" or percent .. "%") .. " cheaper "
    local goal = (minLeave > 0 and "leave " .. Money(minLeave) or "break even") .. (auction and " if it sells" or "")
    return "Reagents must get " .. cheaper .. "to " .. goal,
        "Reagents bought at the auction house must get " .. cheaper .. "for a craft to " .. goal
            .. ". Vendor prices do not move."
end

-- The notes of V.Notes as { text, long, quiet }; `long` (or the text) is for tooltips.
-- quiet: worth no dot in the list, for the row shows it already or it is true of most.
local function CollectNotes(row, sum, plan, n, ctx)
    n = WholeCrafts(n)
    local nameOf, scan, reason = ctx.nameOf, ctx.scan, row.reason
    local out, had = {}, {}
    local function Add(text, long, quiet)
        if had[text] then return end
        had[text] = true
        out[#out + 1] = { text = text, long = long, quiet = quiet }
    end
    local dated = {}
    local function From(itemId, info) dated[#dated + 1] = { itemId = itemId, info = info } end
    local function AddDated(quiet)
        for _, entry in ipairs(dated) do
            if (entry.info.ageDays < MARK_DAYS) == quiet then
                Add(PriceDayNote(entry.itemId, entry.info, ctx), nil, quiet)
            end
        end
    end

    -- First what he can act on, for only the first note is drawn. (A changed recipe cannot
    -- be updated while a price is missing: then that comes first.)
    local why = V.WhyNoCost(reason, sum and sum.missing, ctx)
    local changed = ctx.changed and "recipe changed: update max prices" or nil
    if ctx.unread then
        Add("open " .. ctx.unread .. " once to check max prices")
    elseif changed and #why == 0 then
        Add(changed)
    end
    for _, reasonNote in ipairs(why) do Add(reasonNote.text, reasonNote.long) end
    if changed then Add(changed) end

    -- prices that count, of an earlier day than the others: the old ones here, those of
    -- yesterday after what matters more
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
    AddDated(false)

    -- crafts the stock allows
    local walked = plan
    if not walked and (row.boundCrafts or reason and reason.kind == "bound") then
        walked = Plans().Build(row, ctx.stock)
    end
    if walked then
        local limit = V.LimitNote(walked, ctx.ways, ctx.stock, n, nameOf)
        if limit then Add(limit) end
    end

    -- how far today's prices are from Min profit
    local far = row.group == "falls" and OutOfReach(row, ctx.stock)
    if row.group == "falls" and not far and ctx.minLeave and (not plan or plan.can)
        and not (ctx.changed or ctx.unread or ctx.stale) then
        local percent = PercentCheaper(row, plan, ctx)
        if percent then
            local text, long = CheaperNote(percent, ctx.minLeave, not SoldToVendor(row, ctx.mode))
            Add(text, long, true)
        end
    end
    AddDated(true)

    if plan then far = row.group ~= "unjudged" and not plan.can end
    if row.group == "never" or far then
        Add("under Min profit at any price", nil, true)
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
    if row.sellInstead then Add("reagents sell for more than the craft", nil, true) end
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

local function SortValue(row, sort)
    if sort == "cost" then return row.C end
    if sort == "sale" then return row.S end
    if sort == "unsold" then return V.Unsold(row) end
    return row.leaves
end

local function InOrderOf(sort, direction)
    return function(a, b)
        local da, db = Disputed(a), Disputed(b)
        if da ~= db then return db end
        local va, vb = SortValue(a, sort), SortValue(b, sort)
        if va ~= vb then
            if direction == "up" then return va < vb end
            return va > vb
        end
        if a.leaves ~= b.leaves then return a.leaves > b.leaves end
        return ByName(a, b)
    end
end

-- The rows by where they stand in the list, each part in its order: `top`, and the folds
-- `cheaper`, `never` and `unjudged`. The engine's groups decide, but for a "falls" row
-- that the panel would call out of reach.
local function Sections(state, sort, direction)
    local parts = { top = {}, cheaper = {}, never = {}, unjudged = {} }
    for _, row in ipairs(state.result and state.result.rows or {}) do
        local name = "never"
        if row.group == "unjudged" then
            name = "unjudged"
        elseif row.group == "earns" then
            name = "top"
        elseif row.group == "falls" and not OutOfReach(row, state.stock) then
            name = "cheaper"
        end
        local part = parts[name]
        part[#part + 1] = row
    end
    for name, part in pairs(parts) do
        table.sort(part, name == "unjudged" and ByName or InOrderOf(sort, direction))
    end
    return parts
end

-- What the list says when no recipe leaves Min profit `Z` today. `reachable`: some would
-- with cheaper reagents.
local function NothingText(mode, Z, reachable)
    if not reachable then
        return Z > 0 and "No recipe with prices can leave " .. Money(Z) .. "." or "No recipe with prices can earn."
    end
    return (Z > 0 and "Nothing leaves " .. Money(Z) or "Nothing earns") .. " at today's prices"
        .. (mode == "auction" and ", even if it sells." or ".")
end

local NEVER_TIP = "At no auction price of the reagents, each got the way that is cheaper today."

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
    local _, sort, direction = V.Columns(mode, prefs.sort, prefs.reversed)
    local ctx = { nameOf = ui.names or head.names, scan = head.scan, stock = state.stock,
        mode = mode, minLeave = Z }
    local ordered = {}
    for _, pick in ipairs(ui.order and ui.order.picks or {}) do ordered[pick.id] = pick.n end

    local out, firstId = {}, nil
    local function Recipe(row)
        local id, output = row.recipe.id, row.recipe.output
        local notes = CollectNotes(row, nil, nil, 1, ctx)
        local mark
        for _, note in ipairs(notes) do
            -- (A recipe without a figure stands under a line that says so.)
            if not note.quiet and row.group ~= "unjudged" then mark = true end
        end
        firstId = firstId or id
        out[#out + 1] = {
            kind = "entry", recipeId = id, itemId = output, text = RecipeName(row.recipe),
            icon = output and ui.icon and ui.icon(output) or nil,
            mark = mark, suffix = ordered[id] and "x" .. ordered[id] or nil,
            cells = MoneyCells(row, mode, Z), selected = ui.sel == id,
            tooltip = #notes > 0 and NoteLines(notes, {}) or nil,
            onClick = function() if ui.onRow then ui.onRow(id) end end,
        }
    end
    local function FoldOf(name, one, many, rows, auto, tip)
        if #rows == 0 then return end
        local open = ui.folds and ui.folds[name]
        auto = auto and open == nil
        open = open or auto
        out[#out + 1] = { kind = "group", fold = name, text = Plural(#rows, one, many),
            toggle = open and "open" or "closed", auto = auto or nil, tooltip = tip and { { tip } } or nil,
            onClick = function() if ui.onFold then ui.onFold(name) end end }
        if open then for _, row in ipairs(rows) do Recipe(row) end end
    end

    local parts = Sections(state, sort, direction)
    local nothing = #parts.top == 0
    if nothing and #parts.cheaper + #parts.never > 0 and (head.loading or 0) == 0 then
        local line = Line(NothingText(mode, Z, #parts.cheaper > 0))
        line.note = "none"
        out[#out + 1] = line
    end
    for _, row in ipairs(parts.top) do Recipe(row) end
    FoldOf("cheaper", "needs cheaper reagents", "need cheaper reagents", parts.cheaper, nothing)
    if Z > 0 then
        FoldOf("never", "never reaches " .. Money(Z), "never reach " .. Money(Z), parts.never, false, NEVER_TIP)
    else
        FoldOf("never", "loses money at any price", "lose money at any price", parts.never, false, NEVER_TIP)
    end
    FoldOf("unjudged", "without a price", "without a price", parts.unjudged)
    return out, firstId
end

-- The three boxes -------------------------------------------------------------------

local TO_BUY_TIP = "What the reagents you do not have yet cost at the prices shown."
local AT_MAX_TIP = "The profit if every reagent costs its max price. "
    .. "Pay at most the max prices and you keep at least this."
local UNSOLD_TIP = "What the vendor's price leaves if it does not sell."

function V.Boxes(sum, mode, saleCaption, wanted, plain)
    local auction = mode == "auction"
    local sale = { key = "sale", caption = saleCaption or (auction and "If sold" or "Vendor pays"), notes = {} }
    local cost = { key = "cost", caption = "Reagents", notes = {} }
    local profit = { key = "profit", caption = "Profit", strong = true, plain = plain or nil, notes = {} }
    local boxes = { sale, cost, profit }
    -- (Crafts that cannot be made for want of something nobody sells have no sum.)
    if sum and sum.profit and #sum.short == 0 then
        sale.amount, sale.amountColor = Money(sum.sale), auction and BLUE or GREEN
        cost.amount, cost.amountColor = Money(sum.cost), WHITE
        cost.notes[1] = { label = "to buy", amount = Money(sum.stillToBuy), tooltip = TO_BUY_TIP }
        profit.amount = Money(sum.profit)
        if auction then
            profit.amountColor = sum.profit < 0 and RED or BLUE
            profit.notes[1] = { label = "unsold", amount = Money(sum.unsoldProfit), tooltip = UNSOLD_TIP }
        else
            profit.amountColor = SureColor(sum.profit, wanted or 0)
            if sum.atMax then
                profit.notes[1] = { label = "at max prices", amount = Money(sum.atMax), amountColor = GOLD,
                    tooltip = AT_MAX_TIP }
            end
        end
    else
        for _, box in ipairs(boxes) do box.amount, box.amountColor = "-", GREY end
    end
    return { boxes = boxes, operators = { "-", "=" }, footnotes = {} }
end

-- The reagent table -----------------------------------------------------------------

local MAX_TIP = "The most to pay for one, so that a craft still leaves your Min profit."
local ORDER_MAX_TIP = "The most to pay for one, so that a craft still leaves the Min profit it was added with."
local SWITCH_TIP = "Buy it ready, or make it from the reagents listed under it."
local TOO_DEAR_TIP = "Above its max price: too dear now."

function V.ReagentColumns(scan, inOrder)
    return {
        { key = "name", text = "Reagent" },
        { key = "have", text = "Have" },
        { key = "buy", text = "Buy" },
        { key = "price", text = "Price", sub = V.ScanText(scan),
          tooltip = { "Last price update.", "A search updates only the items it found." } },
        { key = "max", text = "Max price", sub = "each", tooltip = { inOrder and ORDER_MAX_TIP or MAX_TIP } },
    }, "max"
end

-- The places items are used at: the recipes' own reagents, and under each the materials
-- of making it, merged by item. place = { item, nodes, used (by the ways chosen now),
-- depth, key = the items from the own reagent down to it, parts = { place, ... } }.
local function Places(picks, ways)
    local P, places = Plans(), {}
    local function Put(list, node, used, depth, above)
        local place
        for _, other in ipairs(list) do if other.item == node.item then place = other end end
        if not place then
            place = { item = node.item, nodes = {}, used = false, depth = depth, parts = {},
                key = (above and above.key .. "/" or "") .. node.item }
            list[#list + 1] = place
        end
        place.nodes[#place.nodes + 1] = node
        place.used = place.used or used
        for _, part in ipairs(node.make and node.make.parts or {}) do
            Put(place.parts, part, used and P.Way(node, ways) == "make", depth + 1, place)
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

-- Can one recipe get it either way? (One that only buys it and one that only makes it leave
-- nothing to switch.)
local function OffersBoth(place)
    return AnyNode(place, function(node) return node.offer ~= nil and node.offer.buy and node.offer.make end)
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

-- The items these ways get ready-made at some place, bought or from the stock: a set.
local function GotReady(picks, ways)
    local P, ready = Plans(), {}
    local function Go(node)
        if P.Way(node, ways) ~= "make" then
            ready[node.item] = true
        else
            for _, part in ipairs(node.make.parts) do Go(part) end
        end
    end
    for _, pick in ipairs(picks) do
        for _, node in ipairs(pick.plan.nodes) do Go(node) end
    end
    return ready
end

-- The Max price of a place in use: function(place) -> copper | "vendor" | nil, by.
local function MaxReader(picks, plans, ways, kindOf)
    local P = Plans()
    local bought, now = P.Maxes(picks, ways), P.Maxes(plans, ways)

    -- What the item's max would be with its way switched to buying.
    local function BoughtReady(itemId)
        local switched = {}
        for id, chosen in pairs(ways) do switched[id] = chosen end
        switched[itemId] = "buy"
        return P.Maxes(plans, switched)[itemId]
    end

    return function(place)
        if AnyNode(place, IsBound) then return nil end
        local made = AnyNode(place, function(node) return P.Way(node, ways) == "make" end)
        if made and place.depth == 0 and not bought[place.item] then   -- his own to switch
            if not Offers(place, "buy") then return nil end
            local entry = BoughtReady(place.item)
            if entry then return entry.max, entry.by end
        end
        local entry = now[place.item] or made and MadeMax(plans, ways, place.item)
        if entry then return entry.max, entry.by end
        if AnyNode(place, function(node) return node.vendor end) and kindOf(place.item) == "fixed" then
            return "vendor"
        end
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

-- The Price cell: what one costs now. made: none of it is bought.
local function PutPrice(desc, place, ctx, toBuy, max, made)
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
        text, color = Money(price), made and GREY or WHITE
        if toBuy > 0 and type(max) == "number" and price > max then color = RED end
        if kind == "fixed" then typed = false end
        if info and info.yours then
            sub = "yours"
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
    if color == RED then lines[#lines + 1] = { TOO_DEAR_TIP } end
    local onClick
    if typed and ctx.houseKey and ctx.onPrice then
        lines[#lines + 1] = { "Click to type your own price" }
        onClick = function() ctx.onPrice(itemId, desc) end
        desc.colBoxes[3] = info and info.yours and "yours" or true
    end
    if #lines > 0 then desc.colButtons[3] = { tooltip = lines, onClick = onClick } end
end

-- The Buy cell of the one place that has the counts of an item, and the switch after its name.
local function PutBuy(desc, place, ways, sum, ctx)
    local itemId, P = place.item, Plans()
    local item, make = sum.items[itemId], sum.makes[itemId]
    local toBuy, toMake = item and item.buy or 0, make and make.units or 0
    desc.toBuy, desc.toMake = toBuy, toMake
    -- the way chosen for the item; a recipe that does not offer it keeps its own
    local way = ways[itemId]
    if not (way and Offers(place, way)) then way = P.Way(place.nodes[1], ways) end
    if way ~= "make" then way = "buy" end
    if OffersBoth(place) then
        desc.switch = { way = way, tooltip = { { SWITCH_TIP } },
            onWay = function(other) if ctx.onWay then ctx.onWay(itemId, other) end end }
    end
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
    -- (The stock may cover what is got the chosen way: then the other one's units show.)
    if toMake > 0 and (way == "make" or toBuy == 0) then
        desc.cols[2], desc.colColors[2] = "make " .. toMake, GREY
        if toBuy > 0 then desc.colSubs[2] = "buy " .. toBuy end
    else
        desc.cols[2] = tostring(toBuy)
        if toMake > 0 then desc.colSubs[2] = "make " .. toMake end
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
    local ready = GotReady(picks, ways)

    -- The places in use, and of each item the one with its counts: an own reagent, else its
    -- first material.
    local holder, drawn = {}, {}
    local function List(place)
        if not place.used then return end
        drawn[#drawn + 1] = place
        for _, part in ipairs(place.parts) do List(part) end
    end
    for _, place in ipairs(tree) do
        List(place)
        holder[place.item] = place
    end
    for _, place in ipairs(drawn) do holder[place.item] = holder[place.item] or place end

    local rows = {}
    for i, place in ipairs(drawn) do
        local itemId = place.item
        local made = not ready[itemId]
        local desc = { kind = "cols", layout = "order", goldCol = 4, indent = place.depth, itemId = itemId,
            text = ctx.nameOf(itemId), icon = ctx.icon and ctx.icon(itemId) or nil,
            place = place.key, cols = { "", "", "", "" },
            colColors = {}, colSubs = {}, colChecks = {}, colButtons = {}, colBoxes = {} }
        rows[i] = desc
        if holder[itemId] == place then
            local have = ctx.stock and ctx.stock[itemId] or 0
            desc.cols[1], desc.have = tostring(have), have
            local lines = have > 0 and WhereLines(ctx.breakdown and ctx.breakdown[itemId])
            if lines then desc.colButtons[1] = { tooltip = lines } end
            PutBuy(desc, place, ways, sum, ctx)
        end

        local max, by = MaxOf(place)
        desc.cols[4] = type(max) == "number" and Money(max) or max or "-"
        desc.colColors[4] = type(max) == "number" and (made and DIM_GOLD or GOLD) or GREY
        desc.max = type(max) == "number" and max or nil
        if desc.max and by and (#picks > 1 or by ~= picks[1].plan.id) and #plans > 1 then
            desc.colButtons[4] = { tooltip = { { "Set by " .. ctx.recipeName(by) } } }
        end
        local item = sum.items[itemId]
        PutPrice(desc, place, ctx, item and item.buy or 0, max, made)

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

function V.RecipeReader(state)
    local recipes = state.result and state.result.recipes or {}
    return function(id)
        local recipe = recipes[id]
        if recipe then return recipe.learned and recipe or nil end
        local owner = state.unread and state.unread(id)
        if owner then return false, owner end
        return nil
    end
end

-- Items whose data the game has not sent yet, as far as these recipes wait for them.
-- An item priceOf knows nothing at all of (not even that it has no price) is one of them.
function V.LoadingReader(state, rows, priceOf)
    local waiting = {}
    for _, row in ipairs(rows) do
        for i, option in ipairs(row.choices or {}) do
            local missing = option.how == "missing" and option.missing
            if missing and missing.kind == "loading" then
                waiting[row.recipe.reagents[i].itemId], waiting[missing.itemId] = true, true
            end
        end
    end
    return function(itemId)
        if waiting[itemId] or state.waits and state.waits[itemId] then return true end
        local price, kind, now = priceOf(itemId)
        return price == nil and kind == "none" and now ~= nil and now.info == nil
    end
end

function V.Panel(state, row, ui)
    local P, head = Plans(), state.head or {}
    local id, n, mode = row.recipe.id, WholeCrafts(ui.n), head.mode or "vendor"
    local order = ui.order or { picks = {}, ways = {} }
    local live = LivePlan(row, state.stock)
    local saved, others, recipeNames = nil, {}, { [id] = RecipeName(row.recipe) }
    for _, pick in ipairs(order.picks) do
        recipeNames[pick.id] = recipeNames[pick.id] or pick.name
        if pick.id == id then saved = pick else others[#others + 1] = pick end
    end
    local changed, unread = false, nil   -- unread: the saved plan could not be checked
    if saved then
        local fits, _, owner = P.Fits(saved.plan, row.recipe, ui.recipeOf)
        changed, unread = not fits and not owner, owner
    end
    local inOrder = saved ~= nil and not changed
    -- the max prices saved are of another Min profit, other prices or another way to sell
    local stale = inOrder and (saved.mode ~= mode or not P.Same(live, saved.plan))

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
        onPrice = ui.onPrice, loading = V.LoadingReader(state, { row }, ui.priceOf), changed = changed, unread = unread,
        mode = mode, minLeave = head.minLeave or 0, stale = stale,
        recipeName = function(recipeId) return recipeNames[recipeId] or "recipe " .. recipeId end,
    }
    local sum, rows, step = nil, {}, 1
    if plan then
        local pick = { plan = plan, n = n }
        -- a recipe without figures in the list has none here, nor has one that could not be
        -- checked: its counts and the order's max prices alone, as the order shows it (a plan
        -- of now would lack the maker and give the same reagents other max prices)
        if row.group ~= "unjudged" and not unread then pick.sale = { S = row.S, vendorS = row.vendorS } end
        ctx.plans = { pick }   -- first: of two alike it is not said that another sets it
        for _, other in ipairs(others) do ctx.plans[#ctx.plans + 1] = other end
        sum = P.Sum({ pick }, ways, state.stock, ui.priceOf, ctx.plans)   -- the max prices the table shows
        rows = V.Reagents({ pick }, ways, sum, ctx)
        step = P.Batch(plan, ways)
    end

    local short = sum ~= nil and #sum.short > 0
    local addable = sum ~= nil and sum.profit ~= nil and not short and live ~= nil and live.can
    local button
    if unread then
        -- (Taking the plan of now would lose the max prices saved.)
        button = { text = "Update max prices", enabled = false }
    elseif changed then
        button = { text = "Update max prices", enabled = addable, action = "update" }
    elseif inOrder and n ~= saved.n then
        button = { text = "Set to " .. n, enabled = not short, action = "count" }
    elseif inOrder and live and live.can and stale then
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
        cost = V.Boxes(sum, toVendor and "vendor" or "auction", nil, n * (head.minLeave or 0), true),
        titles = titles, titlesSorted = sorted, rows = rows, button = button, plan = live, ways = ways, sum = sum,
    }
end
