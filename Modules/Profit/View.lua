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
--       can be judged." when no row is judged and none is still to be (state.pending) - but not
--       when all of them have nothing to disenchant: the list's own line says that;
--       listFollows = true (V.List draws the list); nil rows when nothing stands above it.
--   V.UNLEARNED   the colour of a recipe's name while he has not learned it (recipe.toLearn).
--       Everything said of that goes by the recipe of now: once it is learned nothing is left.
--   V.LearnLines(recipe, ui, leaves) -> { { text, itemId = pattern | nil, loading = true | nil },
--       ... } | nil   how to get a recipe with `toLearn`, as ProfitUnlearned.Lines words it;
--       nil for any other and when it cannot be told (a price addon that raised an error).
--       leaves: what a craft leaves, for "Paid back after ..."; loading: its text lacks the
--       pattern's name, which is still to come. Reads stock, prices and trainers the first
--       time it is asked of a recipe.
--       ui = { profession = the shown one's name, skill = the character's in it | nil,
--       profKey = its key, patternName(itemId) -> name | nil while it loads (else names),
--       cheapest = as in ProfitUnlearned.Lines }
--   V.Unsold(row) -> vendorS - C: what a craft leaves when it does not sell at auction
--   V.Listing(row) -> copper | nil, counts   the auction house's price of one crafted item,
--       before the cut, in either mode; counts = false when a vendor pays more
--   V.IfSold(row) -> copper | nil   what a craft leaves sold at auction instead, in any mode: the
--       auction mode's "If sold"; nil where no listing counts and for a row without figures
--   V.AuctionTip() -> text   what selling at auction counts, for that button's tooltip
--   V.DisenchantTip() -> text   the same of disenchanting
--   V.Resell(mode, savedMode) -> text, tooltip   the button of a recipe that is in Shopping
--       sold the way `savedMode`, on a tab that sells the way `mode`
--   V.Columns(mode, sort, reversed) -> columns, sortShown, "up" | "down"
--       for CreateColumnTitles, without widths; "up": the lowest first
--       { key, text, sub, sortable, tooltip }; keys name, cost, sale, profit (vendor), then also
--       unsold (auction: there `sale` is V.Listing, for one item) or ifsold (disenchant:
--       V.IfSold). A sort the mode has no column for shows as profit, and then `reversed` (the
--       other way round than the column starts) does not count.
--   V.List(state, prefs, ui) -> rows, firstId        state as Profit:TabState gives it;
--       prefs = { sort, reversed, mode } (mode only when head.mode says none)
--       ui = { sel, folds = { unjudged }, search (text | nil), order, icon(itemId), names(itemId) (else
--       head.names), onRow(recipeId), onFold(name of a fold), onClearPrices(itemIds),
--       skill, profession, patternName (as V.LearnLines takes them) }
--       Min profit (head.minLeave) filters: only the recipes that leave it at the prices of
--       now are drawn (row.group "earns"), as `entry` rows { recipeId, itemId, text, icon,
--       mark, suffix "x50", cells, selected, tooltip, onClick }. So no max price asks for a
--       price under today's. When there is none, a recipe is judged and nothing is loading,
--       a grey `line` row (note = "none") says so and names the recipe that leaves most.
--       Then, each only when there is something to say: a `group` row { fold = "unjudged",
--       text, toggle = "open" | "closed", onClick } followed by the recipes without
--       figures, by name, while ui.folds.unjudged; and a line (note = "yours") when prices
--       of his own count, with an action that clears them: one of them may be what keeps a
--       recipe, and with it the box to clear the price in, off the list.
--       Cost: lowest first; the others highest first (prefs.reversed: the other way round);
--       then the higher `leaves`, name, id; a sale price two sources disagree on last. Without
--       a value for the column (sale at auction, ifsold): after those that have one, either way round.
--       In mode "disenchant" what has nothing to disenchant (reason `noDisenchant`) is in no
--       fold: one line at the end (note = "noDisenchant") counts what the list would else show,
--       its tooltip by the reasons; not while state.pending, nor in a search.
--       A recipe he has not learned stands among the others with color = V.UNLEARNED; its
--       tooltip is a function (how to get it is worked out at the hover). A row that is there
--       for the shopping order alone (row.orderOnly) is not drawn. At the end one line: while
--       recipes not learned are still to be judged and none is drawn yet, note = "pending";
--       afterwards, and not in a search, note = "leftOut", how many nothing confirms. While
--       state.pending neither "none" nor "notFound" is said, for either could be untrue.
--       A recipe the player has hidden (state.hidden) is not drawn, whatever its row says;
--       while hidden ones are shown it stands where its figures put it, the row faded (alpha),
--       and a line (note = "hiddenToLearn") says how many more there would be with recipes not
--       learned switched on. A search only says how many it finds (note = "hiddenFound").
--       firstId: the first recipe drawn, nil when none is.
--       With a search of more than spaces: of all recipes only those whose name has it: what
--       leaves Min profit, then under a line (note = "under") what does not, in the same
--       order, then under a line (note = "unpriced") those without figures, then under a
--       line (note = "cannot") those with nothing to disenchant; no fold, no word on what
--       leaves most. None at all: one line (note = "notFound").
--   V.Matches(row, text) -> bool    is the text in the recipe's name? Upper and lower case are
--       the same, spaces at its ends do not count, no text is in every name
--   V.Listed(row, state) -> bool     whether the list has a place for a judged row (above)
--   V.HiddenButton(state) -> { on, tooltip } | nil   the button that shows the hidden ones
--   V.ScanText(scan) -> "21 Dec 23:50" | "21 Dec" | "TSM" | "no scan"   (head.scan)
--   V.DayText(now, ageDays) -> "21 Dec"              local time
--   V.Notes(row, sum, plan, n, ctx) -> { text, ... } what to know, the most pressing first
--       ctx = { nameOf, scan, stock (as judged with), ways, priceOf, loading, changed, unread,
--       mode, minLeave, recipeOf (V.RecipeReader's; without it no maker is named) }. A list row has
--       neither sum nor plan (n = 1): then the judged row's own figures speak.
--       After a missing price: "Learn <maker> first", for a maker he has not learned that the
--       ways (of a list row: the figures) use. "or buy it ready" follows when that leaves Min
--       profit (the panel's own sum after switching to Buy), else that it does not; neither when
--       buying it is not offered or there is no such sum (a recipe that is not judged).
--   V.WhyNoCost(reason, missing, ctx) -> { { text, long }, ... }   what a cost waits for:
--       reason = a judged row's `reason` | nil, missing = P.Sum's list | nil, ctx = { nameOf,
--       scan, priceOf (with `missing`), loading }. Nothing about crafts the stock limits.
--   V.LimitNote(plan, ways, stock, n, nameOf, before) -> text, most | nil   "only 3 crafts:
--       <reagent> cannot be bought"; nil when nothing limits the crafts. `before`: picks that
--       take from the same stock first. most < n: n crafts cannot be made.
--   V.RecipeReader(state) -> function(recipeId) -> recipe | nil | false, profession   the
--       recipes this character knows, or that count as if he did (they have `toLearn`), of
--       every profession judged with; false for one in a
--       saved book that cannot be read until that profession was opened (state.unread);
--       none for a state that is not "ok"
--   V.LoadingReader(state, rows, priceOf) -> function(itemId) -> bool   whether an item's data
--       is still on its way, as far as these judged rows wait for it
--   V.CutPercent() -> 5   what the auction house keeps of a sale
--   V.Boxes(sum, mode, saleCaption, wanted, plain, listing, learning, losing, ifSold) -> cost
--       for CreateSumBoxes; keys sale, cost, profit. `wanted`: copper all crafts together are to
--       leave (under it a sure profit is pale). "-" in all three without a sum, or when something
--       that cannot be bought is short. saleCaption nil: "Vendor pays" / "If sold" / "Disenchants
--       for" (with a note "on average" whatever the caption). plain: no gold frame for the profit.
--       listing: V.Listing's price, a note under the sale. learning = { gold = copper | nil when
--       not known }: a note under the cost, "plus learning 3g 20s", which is in no sum; none
--       without a sum. losing = { count, copper }: a red note under the profit, "2 recipes lose 4g
--       22s 70c", also without a sum. ifSold (mode "disenchant" only): what all crafts leave sold
--       at auction, a note under the profit. The notes under the cost and the profit carry a
--       tooltip, and so do that of the listing and "on average".
--   V.ReagentColumns(scan, inOrder) -> columns, sortedKey     titles of the reagent table;
--       inOrder: of the order's, whose max prices are those each recipe was added with
--   V.Reagents(picks, ways, sum, ctx) -> rows        the reagent table of the chosen recipe
--       (or of several); sum = P.Sum(picks, ways, ctx.stock, ctx.priceOf).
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
--       whatever the stock covers. Buy: units to buy, "make N" in grey (no button); when
--       neither is left to do, the units needed with a tick.
--       Price: colBoxes[3] exactly where a click types a price of his own (an auction price,
--       "no price", one too old to count; only with ctx.houseKey), "yours" on one he typed.
--       Red: above the max with units to buy.
--       Under it, for what he can make or makes: "make 8s 69c", what making one costs at the
--       prices of now (its materials added up), green when that is less than the price. It is
--       the same on either way; what goes into it is in the cell's tooltip. The day of an
--       older price is then in the tooltip as well, and the price is orange.
--       Max price: the lowest over ctx.plans for what is bought; for what is only made, what
--       it would be bought ready, in a dimmer gold beside a grey price ("-" when buying is
--       not offered, or costs more than that now); "vendor" when bought there.
--   V.Materials(pick, ways, ctx) -> rows      what one item of an order is made of, for one
--       craft and for its pick.n; ctx as V.Reagents takes it. `cols` rows of layout "item"
--       in the recipe's own order, what a made one takes indented under it: cells for 1,
--       for n, Price, and as numbers forOne, forAll, price; recipeId, place, priceCol = 3,
--       `switch` as in V.Reagents (its click: ctx.onWay(itemId, way, recipeId)). Units
--       owned are NOT taken off, so nothing is said of what to buy: no box, no red.
--   V.MaterialTitles(n) -> columns
--   V.Totals(picks, ways, sum, ctx) -> rows   the one total of an order; sum as for
--       V.Reagents. `cols` rows of layout "total", one for each item that is needed, also
--       for one that is only made. Cells Need, Have, To do, Price, Max price; priceCol = 4,
--       place; numbers need (all units, those to make included), have, toBuy, toGet (owned,
--       not in the bags), toMake, price, max. The Need cell's tooltip says for which
--       recipes, and why the units are fewer than V.Materials lists.
--       To do: the steps left - buy, missing, fetch, make -, the first in the cell and the
--       second under it (" ..." when there are more), all as sentences in its tooltip; a
--       tick alone when every unit is in the bags. Without ctx.breakdown what is owned
--       counts as in the bags.
--       First what the auction house has, then a vendor's, then what cannot be bought, then
--       what is only made, a material before what is made from it.
--       Price and Max price as in V.Reagents, without the "make" line; "-" for what is only
--       made.
--   V.TotalTitles(scan) -> columns, sortedKey
--   V.Panel(state, row, ui) -> panel                 the chosen recipe
--       ui = { n, ways = { [itemId] = way }, order, priceOf, houseKey, icon, names, onWay,
--       onPrice, found (a search shows it though Min profit hides it: unless it is in the
--       order it has no max prices, which would ask for prices under today's, and the
--       note says what it leaves), recipeOf (optional: V.RecipeReader's; without it a changed recipe of a made
--       reagent is not noticed), skill, profession, patternName (as V.LearnLines takes them) };
--       order as ProfitOrder:Get gives it. n: 1 to 9999; anything else is brought
--       into that range (a fraction cut off, no number 1) and panel.n says what was used.
--       "at max prices" is every needed unit at the max price the table shows.
--       panel = { id, itemId, icon, name, nameColor (V.UNLEARNED | nil), learn = V.LearnLines'
--       lines of the recipe, then the first one of each maker the ways use that he has not
--       learned, led by its name | nil without any, tooltip, note (first of the notes | nil), n, step,
--       mode, inOrder, cost, titles, titlesSorted, rows, sum,
--       button = { text, enabled, action = "add" | "count" | "update" | nil,
--                  tooltip = lines | nil }; "update": sold the way this tab sells from now
--                  on (new max prices alone are taken in the order: ProfitOrderView),
--       plan = the plan of now, to add or update with, ways = the ways shown, to add with,
--       outcomes = { titles, rows, foot, footItem } | nil }
--       outcomes: what the item disenchants into, in mode "disenchant", also when a price is
--       missing (nil when that is not known or nothing). titles for CreateColumnTitles, keys
--       name, chance, gives, price; rows: `cols` rows of layout "item", priceCol = 3, place =
--       "out/<itemId>", the Price cell and its box as in V.Reagents but "-" without a price,
--       the tooltip how many come from the crafts chosen; it counts at the auction house's
--       price or his own, also where a vendor sells it. foot: a line on what sometimes comes
--       besides | nil (also while its name loads); footItem = that item | nil.
--       A recipe in the order shows the order's plan and ways, also a finished one (its
--       button puts n back as what is left). One whose saved plan no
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
local VIOLET = { 0.8, 0.65, 1 }
V.UNLEARNED = { 0.55, 0.55, 0.55 }
local ORANGE_CODE = "|cffff8000"
local GREEN_CODE = "|cff66ff66"

function V.Unsold(row)
    return row.vendorS - row.C
end

local function Disputed(row) return row.tags and row.tags.disagree and true or false end

local function ByName(a, b)
    local nameA, nameB = a.recipe.name or "", b.recipe.name or ""
    if nameA ~= nameB then return nameA < nameB end
    return a.recipe.id < b.recipe.id
end

local function RecipeName(recipe) return recipe.name or ("recipe " .. recipe.id) end

local function Plural(n, one, many) return n .. " " .. (n == 1 and one or many) end

local function Colored(text, color)
    local function Byte(share) return math.floor(share * 255 + 0.5) end
    return ("|cff%02x%02x%02x%s|r"):format(Byte(color[1]), Byte(color[2]), Byte(color[3]), text)
end

local function Report() return LazyProf.ProfitReport end
local function Money(copper) return Report().Money(copper) end

-- A row whose sale is a vendor's: vendor mode, or no auction price counted.
local function SoldToVendor(row, mode)
    return mode ~= "disenchant" and (mode ~= "auction" or row.saleInfo == nil)
end

-- A row that has nothing to disenchant.
local function LeftOut(row) return row.reason ~= nil and row.reason.kind == "noDisenchant" end

function V.Listing(row)
    local auction = row.auction
    if not (auction and auction.listing) then return nil, false end
    return auction.listing, auction.info ~= nil
end

function V.IfSold(row)
    local auction = row.auction
    if not (row.C and auction and auction.info) then return nil end
    return auction.S - row.C
end

local function CutPercent() return math.floor((LazyProf.Constants.AUCTION_CUT or 0) * 100 + 0.5) end
V.CutPercent = CutPercent

local function ListingTip()
    return "The auction house's price of one item, before the " .. CutPercent() .. "% cut."
end

function V.AuctionTip()
    local cut = CutPercent()
    return "Potential, not sure. Counts the lowest listing less the " .. cut ..
        "% cut; one of an earlier day says so. It cannot tell one stray listing from a market, " ..
        "nor whether yours will sell. Unsold, the deposit is lost."
end

function V.DisenchantTip()
    return "What the dust, essences and shards bring on average, after the " .. CutPercent() ..
        "% cut. One craft can bring much less or more; over many it evens out."
end

local WAYS_SOLD = {   -- the button, and how Shopping counts it
    vendor = { "Sell to a vendor", "sold to a vendor" },
    auction = { "Sell at auction", "sold at auction" },
    disenchant = { "Disenchant", "disenchanted" },
}

function V.Resell(mode, savedMode)
    local new, now = WAYS_SOLD[mode] or WAYS_SOLD.vendor, WAYS_SOLD[savedMode] or WAYS_SOLD.vendor
    return new[1], "In Shopping this recipe counts as " .. now[2] .. ". Press to count it as " .. new[2]
        .. ", with new max prices."
end

local function Line(text, color)
    return { kind = "line", height = 26, text = text, color = color or GREY, wrap = true }
end

-- The player's hiding (state.hidden, Profit:TabState's): is this recipe hidden, and is it
-- away for that, because hidden ones are not shown?
local function IsHidden(state, row)
    local hidden = state and state.hidden
    return hidden ~= nil and hidden.ids[row.recipe.id] == true
end
local function IsAway(state, row) return IsHidden(state, row) and not state.hidden.shown end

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
    local judged, any, others = false, false, false   -- others: with another reason than nothing to disenchant
    for _, row in ipairs(state.result and state.result.rows or {}) do
        if not row.orderOnly and not IsAway(state, row) then
            any = true
            if row.group ~= "unjudged" then judged = true; break end
            others = others or not LeftOut(row)
        end
    end
    if not judged and (others or not any) and loading == 0 and not state.pending then
        local allHidden = not any and state.hidden and state.hidden.away > 0
        rows[#rows + 1] = Line(allHidden and "Every recipe here is hidden." or "No recipe can be judged.")
    end
    if #rows == 0 then return nil, true end
    return rows, true
end

local GOLD = { 1, 0.82, 0 }
local DIM_GOLD = { 0.62, 0.52, 0.14 }   -- the max of what is made, not bought (a guess until a screenshot)
local MOST_CRAFTS = 9999
local HIDDEN_ALPHA = 0.5       -- a hidden recipe's row while hidden ones are shown (a guess until a screenshot)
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
        { key = "sale", text = "AH price", sub = "each", sortable = true },
        { key = "profit", text = "If sold", sortable = true },
        { key = "unsold", text = "If unsold", sortable = true },
    },
    disenchant = {
        { key = "name", text = "Recipe", sub = "per craft" },
        { key = "cost", text = "Cost", sortable = true },
        { key = "sale", text = "Disenchant", sub = "on average", sortable = true },
        { key = "profit", text = "Profit", sortable = true },
        { key = "ifsold", text = "If sold", sortable = true },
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
    if mode == "auction" then
        columns[3].tooltip = { ListingTip(), "Grey: a vendor pays more, and that is what counts." }
    end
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

-- An item's name; nil while there is none yet (nameOf then gives what stands for it).
local function KnownName(itemId, nameOf)
    local name = nameOf and nameOf(itemId)
    return name and name:lower() ~= "item " .. itemId and name or nil
end

-- Recipes not learned ---------------------------------------------------------------

function V.LearnLines(recipe, ui, leaves)
    local toLearn = recipe.toLearn
    if not toLearn then return nil end
    local function NameOf(itemId)
        if ui.patternName then return ui.patternName(itemId) end
        return KnownName(itemId, ui.names)
    end
    -- A maker can be of another profession than the one shown.
    local info = LazyProf.Constants.PROFESSIONS[toLearn.profKey or ""]
    local foreign = toLearn.profKey and ui.profKey and toLearn.profKey ~= ui.profKey
    local owned
    local ok, lines = pcall(function()
        local facts = toLearn.Facts()
        owned = facts.ways[1].kind == "stock"
        return LazyProf.ProfitUnlearned.Lines(facts, {
            nameOf = NameOf, profession = info and info.name or ui.profession or "profession",
            skill = not foreign and ui.skill or nil, leaves = leaves, cheapest = ui.cheapest,
        })
    end)
    if not ok then
        LazyProf:Debug("pricing", "profit: how to get " .. RecipeName(recipe) .. " could not be told: " .. tostring(lines))
        return nil
    end
    for i, line in ipairs(lines) do
        -- (The first line on a pattern he owns does not name it.)
        if line.itemId and not (owned and i == 1) and not NameOf(line.itemId) then line.loading = true end
    end
    return lines
end

-- Whether the figures of a judged row rest on a maker not learned.
local function CountsOnMaker(row, recipeOf)
    local function Go(option)
        if option.how ~= "make" then return false end
        local maker = recipeOf(option.maker.id)
        if maker and maker.toLearn then return true end
        for _, part in ipairs(option.parts) do
            if Go(part.option) then return true end
        end
        return false
    end
    for _, option in ipairs(row.choices or {}) do
        if Go(option) then return true end
    end
    return false
end

-- P.Sum's priceOf from what a row was judged with: of everything its choices buy, and of
-- what they make but could buy.
local function JudgedPrices(row)
    local prices = {}
    local function Go(itemId, option)
        local buy = option.how == "make" and option.ways.buy or option
        if buy.how == "buy" then
            prices[itemId] = { buy.price, buy.kind }
        elseif buy.how == "bound" then
            prices[itemId] = { buy.price, "bound" }
        end
        for i, part in ipairs(option.parts or {}) do Go(option.maker.reagents[i].itemId, part.option) end
    end
    for i, option in ipairs(row.choices) do Go(row.recipe.reagents[i].itemId, option) end
    return function(itemId)
        local known = prices[itemId]
        if known then return known[1], known[2] end
    end
end

-- What whole batches of a judged row's recipe leave with this plan and these ways, and how
-- many crafts those are: the panel's own sum. nil without one (a price is missing).
local function BatchLeaves(row, plan, ways, priceOf)
    local P = Plans()
    local n = P.Batch(plan, ways)
    return P.Sum({ { plan = plan, n = n, sale = { S = row.S, vendorS = row.vendorS } } }, ways, nil, priceOf).profit, n
end

-- Whether a craft still leaves Min profit with the made item bought ready instead, all else
-- as it is: the sum the panel shows after that switch, over whole batches. nil when buying it
-- is not offered (a material of what is made has no switch) or there is no such sum.
local function WorthReady(row, plan, itemId, makerId, ways, priceOf, ctx)
    local P, switched = Plans(), { [itemId] = "buy" }
    for id, way in pairs(ways or {}) do
        if id ~= itemId then switched[id] = way end
    end
    for _, maker in ipairs(P.ToLearn(plan, switched, ctx.recipeOf)) do
        if maker.id == makerId then return nil end   -- still made, here or for another reagent
    end
    local profit, n = BatchLeaves(row, plan, switched, priceOf)
    return profit and profit >= n * (ctx.minLeave or 0)
end

-- What to learn first, one text for each maker not learned. plan: the panel's, with ctx.ways;
-- without one the judged row's own choices, which are the plan's before any way is chosen.
local function MakerNotes(row, plan, ctx)
    local P, ways, priceOf = Plans(), ctx.ways, ctx.priceOf
    if not ctx.recipeOf then return {} end
    local listed = plan == nil
    if listed then
        plan = CountsOnMaker(row, ctx.recipeOf) and LivePlan(row, ctx.stock)
        if not plan then return {} end
        ways, priceOf = nil, JudgedPrices(row)
    end

    local out, had = {}, {}
    local function Go(node)
        if (listed and node.way or P.Way(node, ways)) ~= "make" then return end
        local id = node.make.id
        local maker = ctx.recipeOf(id)
        if maker and maker.toLearn and not had[id] then
            had[id] = true
            local worth
            if row.group ~= "unjudged" and not ctx.unread then
                worth = WorthReady(row, plan, node.item, id, ways, priceOf, ctx)
            end
            local text = "Learn " .. RecipeName(maker) .. " first"
            if worth then
                text = text .. ", or buy it ready."
            elseif worth == false then
                text = text .. ": bought ready it leaves less than your Min profit."
            else
                text = text .. "."
            end
            out[#out + 1] = text
        end
        for _, part in ipairs(node.make.parts) do Go(part) end
    end
    for _, node in ipairs(plan.nodes) do Go(node) end
    return out
end

-- The notes -------------------------------------------------------------------------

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
    -- (There the button needs a recipe that leaves Min profit the way it is sold in the order.)
    local changed = ctx.changed and "recipe changed: update it in Shopping" or nil
    if changed and ctx.finished then
        -- (Its row in Shopping has no button but Remove, and only what earns can be added.)
        changed = (row.group == "earns" or row.group == "unjudged")
            and "recipe changed: remove it in Shopping to add it again" or "recipe changed"
    elseif changed and row.group ~= "unjudged" then
        local there = LazyProf.ProfitEngine.SoldAs(row, ctx.savedMode)
        if not (there and there.group == "earns") then changed = "recipe changed" end
    end
    if ctx.unread then
        Add("open " .. ctx.unread .. " once to check max prices")
    elseif changed and #why == 0 then
        Add(changed)
    end
    for _, reasonNote in ipairs(why) do Add(reasonNote.text, reasonNote.long) end
    for _, text in ipairs(MakerNotes(row, plan, ctx)) do Add(text) end
    if changed then Add(changed) end
    if ctx.noMax and row.leaves then   -- found by its name: why it cannot be added
        local loses, leaves = " even if it sells", " if it sells"
        if ctx.mode == "disenchant" then
            loses, leaves = " at today's prices, on average", " on average"
        elseif SoldToVendor(row, ctx.mode) then
            loses, leaves = " at today's prices", ""
        end
        if row.leaves < 0 then
            Add("Loses " .. Money(-row.leaves) .. loses)
        else
            Add("Leaves " .. Money(row.leaves) .. leaves .. ", under your Min profit of "
                .. Money(ctx.minLeave or 0))
        end
    end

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
    if row.group ~= "unjudged" and ctx.mode == "disenchant" then
        for _, outcome in ipairs(row.disenchant and row.disenchant.outcomes or {}) do
            if IsOlder(outcome.info, scan) then From(outcome.itemId, outcome.info) end
        end
    end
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

    AddDated(true)

    -- (Not in the list: only a recipe of the order is still shown.)
    if (row.group == "falls" or row.group == "never") and not ctx.noMax then
        Add("under Min profit at today's prices", nil, true)
    end
    if ctx.mode == "disenchant" and (row.S or 0) > 0 and row.vendorS > row.S then
        Add("A vendor pays " .. Money(row.vendorS) .. ", more than disenchanting.", nil, true)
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

local function SortValue(row, sort, mode)
    if sort == "sale" and mode == "auction" then return (V.Listing(row)) end
    if sort == "cost" then return row.C end
    if sort == "sale" then return row.S end
    if sort == "unsold" then return V.Unsold(row) end
    if sort == "ifsold" then return V.IfSold(row) end
    return row.leaves
end

local function InOrderOf(sort, direction, mode)
    return function(a, b)
        local da, db = Disputed(a), Disputed(b)
        if da ~= db then return db end
        local va, vb = SortValue(a, sort, mode), SortValue(b, sort, mode)
        if va ~= vb then
            if not (va and vb) then return va ~= nil end   -- without a value: last
            if direction == "up" then return va < vb end
            return va > vb
        end
        if a.leaves ~= b.leaves then return a.leaves > b.leaves end
        return ByName(a, b)
    end
end

local function Trimmed(text) return ((text or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

function V.Matches(row, text)
    text = Trimmed(text)
    return text == "" or RecipeName(row.recipe):lower():find(text:lower(), 1, true) ~= nil
end

function V.Listed(row, state)
    return not row.orderOnly and not IsAway(state, row) and not LeftOut(row)
        and (row.group == "earns" or row.group == "unjudged")
end

-- The rows drawn, each part in its order, and the one that leaves most of those that leave
-- less than Min profit; last the rows with nothing to disenchant.
local function Sections(state, sort, direction, mode, search)
    local top, unjudged, under, leftOut, best = {}, {}, {}, {}, nil
    local more = InOrderOf("profit", "down")
    for _, row in ipairs(state.result and state.result.rows or {}) do
        if row.orderOnly or IsAway(state, row) or not V.Matches(row, search) then
            -- (there for the order, hidden, or not asked for)
        elseif row.group == "earns" then
            top[#top + 1] = row
        elseif LeftOut(row) then
            leftOut[#leftOut + 1] = row
        elseif row.group == "unjudged" then
            unjudged[#unjudged + 1] = row
        else
            under[#under + 1] = row
            if not best or more(row, best) then best = row end
        end
    end
    table.sort(top, InOrderOf(sort, direction, mode))
    table.sort(under, InOrderOf(sort, direction, mode))
    table.sort(unjudged, ByName)
    table.sort(leftOut, ByName)
    return top, unjudged, best, under, leftOut
end

-- Why rows have nothing to disenchant, as tooltip lines: how many for each reason that has any.
local function LeftOutLines(rows)
    local counts, lines = { ["not"] = 0, bound = 0, unknown = 0, nothing = 0 }, {}
    for _, row in ipairs(rows) do
        local why = counts[row.reason.why] and row.reason.why or "unknown"   -- (as ReasonText words it)
        counts[why] = counts[why] + 1
    end
    local function Say(n, one, many) if n > 0 then lines[#lines + 1] = { Plural(n, one, many) } end end
    Say(counts["not"], "cannot be disenchanted", "cannot be disenchanted")
    Say(counts.bound, "binds when picked up, and you have no Enchanting",
        "bind when picked up, and you have no Enchanting")
    Say(counts.unknown, "not known yet", "not known yet")
    Say(counts.nothing, "brings less than a copper", "bring less than a copper")
    return lines
end

-- How many of the hidden recipes that are away have the search text in their name.
local function HiddenMatches(state, search)
    local recipes, n = state.result and state.result.recipes or {}, 0
    for _, id in ipairs(state.hidden and state.hidden.list or {}) do
        if recipes[id] and V.Matches({ recipe = recipes[id] }, search) then n = n + 1 end
    end
    return n
end

-- "Show hidden": nil while the profession has no hidden recipe.
function V.HiddenButton(state)
    local hidden = state.hidden
    if not hidden or hidden.count == 0 then return nil end
    return { on = hidden.shown, tooltip = Plural(hidden.count, "recipe", "recipes") .. " hidden." }
end

local function SureColor(copper, wanted)
    return copper < 0 and RED or copper < wanted and PALE or GREEN
end

local function MoneyCells(row, mode, Z)
    local none = { text = "-", color = GREY }
    local listing, counts = V.Listing(row)
    listing = listing and { text = Money(listing), color = counts and WHITE or GREY } or none
    if row.group == "unjudged" then
        if mode == "auction" then return { none, listing, none, none } end
        if mode == "disenchant" then return { none, none, none, none } end
        return { none, none, none }
    end
    local cost = { text = Money(row.C), color = WHITE }
    local profit = { text = Money(row.leaves) }
    if SoldToVendor(row, mode) then
        profit.color = SureColor(row.leaves, Z)
    else
        profit.color = row.leaves < 0 and RED or BLUE
    end
    if mode ~= "auction" then
        local cells = { cost, { text = Money(row.S), color = WHITE }, profit }
        if mode == "disenchant" then
            local ifSold = V.IfSold(row)
            cells[4] = ifSold and { text = Money(ifSold), color = ifSold < 0 and RED or BLUE } or none
        end
        return cells
    end
    local unsold = V.Unsold(row)
    return { cost, listing, profit, { text = Money(unsold), color = unsold < 0 and RED or GREEN } }
end

local LEFT_OUT_TIP = "They appear once a trainer offers them, their pattern is seen at the auction house, or "
    .. "the recipe data confirms them."

-- The tooltip of a recipe he has not learned.
local function UnlearnedLines(recipe, notes, ui)
    local lines = { { "Not learned", V.UNLEARNED[1], V.UNLEARNED[2], V.UNLEARNED[3] } }
    local learn = V.LearnLines(recipe, ui)
    if learn then lines[2] = { learn[1].text } end
    return NoteLines(notes, lines)
end

-- `ui` as V.LearnLines takes it, for the profession of this state.
local function LearnUi(state, ui)
    return { profession = ui.profession, skill = ui.skill, patternName = ui.patternName, profKey = state.profKey,
        names = ui.names or state.head and state.head.names }
end

function V.List(state, prefs, ui)
    prefs, ui = prefs or {}, ui or {}
    if state.kind ~= "ok" then return {}, nil end
    local head = state.head or {}
    local mode, Z = head.mode or prefs.mode or "vendor", head.minLeave or 0
    local _, sort, direction = V.Columns(mode, prefs.sort, prefs.reversed)
    local ctx = { nameOf = ui.names or head.names, scan = head.scan, stock = state.stock,
        mode = mode, minLeave = Z, recipeOf = V.RecipeReader(state) }
    local learnUi = LearnUi(state, ui)
    local ordered = {}
    for _, pick in ipairs(ui.order and ui.order.picks or {}) do
        if pick.n > 0 then ordered[pick.id] = pick.n end   -- (0: finished)
    end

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
        local tooltip, toLearn = #notes > 0 and NoteLines(notes, {}) or nil, row.recipe.toLearn
        if toLearn then tooltip = function() return UnlearnedLines(row.recipe, notes, learnUi) end end
        out[#out + 1] = {
            kind = "entry", recipeId = id, itemId = output, text = RecipeName(row.recipe),
            color = toLearn and V.UNLEARNED or nil, alpha = IsHidden(state, row) and HIDDEN_ALPHA or nil,
            icon = output and ui.icon and ui.icon(output) or nil,
            mark = mark, suffix = ordered[id] and "x" .. ordered[id] or nil,
            cells = MoneyCells(row, mode, Z), selected = ui.sel == id,
            tooltip = tooltip,
            onClick = function() if ui.onRow then ui.onRow(id) end end,
        }
    end
    local searching = Trimmed(ui.search) ~= ""
    local top, unjudged, best, under, leftOut = Sections(state, sort, direction, mode, ui.search)
    local function Note(note, text)
        local line = Line(text)
        line.note = note
        out[#out + 1] = line
        return line
    end
    local hiddenMatches = searching and HiddenMatches(state, ui.search) or 0
    if searching and #top + #unjudged + #under + #leftOut == 0 then
        if not state.pending and hiddenMatches == 0 then
            Note("notFound", "No recipe" .. (head.unlearned and "" or " you know") .. " has this in its name.")
        end
    elseif #top == 0 and not searching and best and (head.loading or 0) == 0 and not state.pending then
        local text = (Z > 0 and "Nothing leaves " .. Money(Z) or "Nothing earns") .. " at today's prices"
            .. (mode == "auction" and ", even if it sells." or mode == "disenchant" and ", on average." or ".")
        if best.leaves > 0 then
            text = text .. " The most is " .. Money(best.leaves) .. ": " .. RecipeName(best.recipe) .. "."
        end
        Note("none", text)
    end
    for _, row in ipairs(top) do Recipe(row) end
    if searching then
        if #under > 0 then
            Note("under", Z > 0 and "Under your Min profit" or "Earn nothing today")
            for _, row in ipairs(under) do Recipe(row) end
        end
        if #unjudged > 0 then
            Note("unpriced", "Without a price")
            for _, row in ipairs(unjudged) do Recipe(row) end
        end
        if #leftOut > 0 then
            Note("cannot", "Cannot be disenchanted")
            for _, row in ipairs(leftOut) do Recipe(row) end
        end
    elseif #unjudged > 0 then
        local open = ui.folds and ui.folds.unjudged
        out[#out + 1] = { kind = "group", fold = "unjudged", toggle = open and "open" or "closed",
            text = Plural(#unjudged, "without a price", "without a price"),
            onClick = function() if ui.onFold then ui.onFold("unjudged") end end }
        if open then for _, row in ipairs(unjudged) do Recipe(row) end end
    end
    if hiddenMatches > 0 then
        Note("hiddenFound", hiddenMatches == 1 and "1 hidden recipe has this in its name."
            or hiddenMatches .. " hidden recipes have this in their name.")
    end
    local yours = head.yoursCount or 0
    if yours > 0 then
        out[#out + 1] = { kind = "line", height = 22, note = "yours", color = GREY,
            text = Plural(yours, "price of your own counts", "prices of your own count"),
            action = { text = "Clear", onClick = function() if ui.onClearPrices then ui.onClearPrices(head.yours) end end } }
    end
    local toLearn = not searching and state.hidden and state.hidden.shown and state.hidden.toLearn or 0
    if toLearn > 0 then
        Note("hiddenToLearn", toLearn == 1 and "1 hidden recipe is not learned: switch on Unlearned to see it."
            or toLearn .. " hidden recipes are not learned: switch on Unlearned to see them.")
    end
    if #leftOut > 0 and not searching and not state.pending then
        Note("noDisenchant", Plural(#leftOut, "recipe", "recipes") .. " left out: nothing to disenchant.").tooltip =
            LeftOutLines(leftOut)
    end
    local unproven = head.unlearned and head.unlearned.unproven or 0
    if state.pending then
        if state.grey == "none" then Note("pending", "Looking at recipes you have not learned ...") end
    elseif unproven > 0 and not searching then
        Note("leftOut", Plural(unproven, "recipe", "recipes") .. " left out: not confirmed on WoW Forever.").tooltip =
            { { LEFT_OUT_TIP } }
    end
    return out, firstId
end

-- The three boxes -------------------------------------------------------------------

local TO_BUY_TIP = "What the reagents you do not have yet cost at the prices shown."
local TO_BUY_SPARE_TIP = TO_BUY_TIP .. " Some made units will be left over: what you buy for them "
    .. "is in this sum, not in the cost above, as you keep them."
local AT_MAX_TIP = "The profit if every reagent costs its max price. "
    .. "Pay at most the max prices and you keep at least this."
local LEARNING_TIP = "What learning the recipes named below costs. It is not part of these sums."
local LEARNING_PART_TIP = LEARNING_TIP .. " Not known in gold for all of them."
local LOSING_TIP = "Each judged alone. A red line under the recipe's name says how much it loses."
local UNSOLD_TIP = "What the vendor's price leaves if it does not sell."
local IF_SOLD_TIP = "What it leaves sold at the auction house instead, if it sells."
local SALE_CAPTIONS = { vendor = "Vendor pays", auction = "If sold", disenchant = "Disenchants for" }

function V.Boxes(sum, mode, saleCaption, wanted, plain, listing, learning, losing, ifSold)
    local auction, disenchant = mode == "auction", mode == "disenchant"
    local potential = auction or disenchant
    local sale = { key = "sale", caption = saleCaption or SALE_CAPTIONS[mode] or SALE_CAPTIONS.vendor, notes = {} }
    if listing then sale.notes[1] = { label = "AH price each", amount = Money(listing), tooltip = ListingTip() } end
    local cost = { key = "cost", caption = "Reagents", notes = {} }
    local profit = { key = "profit", caption = "Profit", strong = true, plain = plain or nil, notes = {} }
    local boxes = { sale, cost, profit }
    -- (Crafts that cannot be made for want of something nobody sells have no sum.)
    if sum and sum.profit and #sum.short == 0 then
        sale.amount, sale.amountColor = Money(sum.sale), potential and BLUE or GREEN
        if disenchant then
            sale.notes[#sale.notes + 1] = { text = "on average", tooltip = V.DisenchantTip() }
        end
        cost.amount, cost.amountColor = Money(sum.cost), WHITE
        cost.notes[1] = { label = "to buy", amount = Money(sum.stillToBuy),
            tooltip = sum.leftover and next(sum.leftover) and TO_BUY_SPARE_TIP or TO_BUY_TIP }
        if learning and learning.gold then
            cost.notes[2] = { label = "plus learning", amount = Money(learning.gold), tooltip = LEARNING_TIP }
        elseif learning then
            cost.notes[2] = { text = "plus learning", tooltip = LEARNING_PART_TIP }
        end
        profit.amount = Money(sum.profit)
        if potential then
            profit.amountColor = sum.profit < 0 and RED or BLUE
        else
            profit.amountColor = SureColor(sum.profit, wanted or 0)
        end
        if auction then
            profit.notes[1] = { label = "unsold", amount = Money(sum.unsoldProfit), tooltip = UNSOLD_TIP }
        elseif disenchant and ifSold then
            profit.notes[1] = { label = "if sold", amount = Money(ifSold), tooltip = IF_SOLD_TIP }
        end
        if not auction and sum.atMax then
            profit.notes[#profit.notes + 1] = { label = "at max prices", amount = Money(sum.atMax), amountColor = GOLD,
                tooltip = AT_MAX_TIP }
        end
    else
        for _, box in ipairs(boxes) do box.amount, box.amountColor = "-", GREY end
    end
    if losing then
        profit.notes[#profit.notes + 1] = { label = Colored(Plural(losing.count, "recipe loses", "recipes lose"), RED),
            amount = Money(losing.copper), amountColor = RED, tooltip = LOSING_TIP }
    end
    return { boxes = boxes, operators = { "-", "=" }, footnotes = {} }
end

-- The reagent table -----------------------------------------------------------------

local MAX_TIP = "The most to pay for one, so that a craft still leaves your Min profit."
local ORDER_MAX_TIP = "The most to pay for one, so that a craft still leaves the Min profit it was added with."
local SWITCH_TIP = "Buy it ready, or make it from the reagents listed under it."
local HIDE_TIP = "Take this recipe off the list. It is not worked out again until you press Show hidden."
local UNHIDE_TIP = "Put this recipe back into the list for good."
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
    local P, entry, chosen = Plans(), nil, nil
    local function Go(node, recipeId)
        if P.Way(node, chosen) ~= "make" then return end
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
        chosen = P.WaysOf(pick, ways)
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

-- The Max price of a place in use: function(place) -> copper | "vendor" | nil, by, whether
-- it is what an item that is made there may cost ready-made.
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
            if entry then return entry.max, entry.by, true end
        end
        local entry = now[place.item]
        if entry then return entry.max, entry.by end
        entry = made and MadeMax(plans, ways, place.item)
        if entry then return entry.max, entry.by, true end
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

-- What making one of a place's item costs at the prices of now, whole copper: the dearest
-- of its makers' (recipes may plan it differently), nil without one or with a price missing.
-- Then the same as tooltip lines.
local function MakeCost(place, ways, ctx)
    local P = Plans()
    local UnitCost
    local function CraftCost(make)
        local cost = 0
        for _, part in ipairs(make.parts) do
            local one = UnitCost(part)
            if not one then return nil end
            cost = cost + part.n * one
        end
        return cost
    end
    UnitCost = function(node)
        if node.make and P.Way(node, ways) == "make" then
            local cost = CraftCost(node.make)
            return cost and cost / node.make.q
        end
        return (ctx.priceOf(node.item))
    end
    local function Up(copper) return math.ceil(copper - 1e-6) end

    local best, from
    for _, node in ipairs(place.nodes) do
        local cost = node.make and CraftCost(node.make)
        if cost and (not best or cost / node.make.q > best) then best, from = cost / node.make.q, node.make end
    end
    if not best then return nil end
    local lines = { { "Make one: " .. Money(Up(best)) .. (from.q > 1 and ", " .. from.q .. " at a time from" or "") } }
    for _, part in ipairs(from.parts) do
        lines[#lines + 1] = { part.n .. " x " .. ctx.nameOf(part.item) .. ": " .. Money(Up(part.n * UnitCost(part))) }
    end
    return Up(best), lines
end

-- The Price cell: what one costs now. made: none of it is bought. Of a reagent he can make,
-- under the price what making one costs, whichever way is in use: the two figures to compare
-- (not with desc.noMake). desc.priceCol: the cell, 3 when it names none.
local function PutPrice(desc, place, ways, ctx, toBuy, max, made)
    local itemId, P, col = place.item, Plans(), desc.priceCol or 3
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
    if #lines == 0 and info and info.source and info.source ~= "none" then lines[1] = { info.source } end

    local cost, costLines
    if not desc.noMake and (desc.switch or AnyNode(place, function(node) return P.Way(node, ways) == "make" end)) then
        cost, costLines = MakeCost(place, ways, ctx)
    end
    if cost then
        -- (The line is taken: an older price is orange itself, its day in the tooltip.)
        if sub and sub:find(ORANGE_CODE, 1, true) then
            if color ~= RED then color = ORANGE end
            lines[#lines + 1] = { "Price from " .. (DateOf(info, scan) or "a day nobody noted") }
        end
        sub = "make " .. Money(cost)
        if desc.price and cost < desc.price then sub = GREEN_CODE .. sub .. "|r" end
    end
    desc.cols[col], desc.colColors[col], desc.colSubs[col] = text, color, sub

    if color == RED then lines[#lines + 1] = { TOO_DEAR_TIP } end
    for _, line in ipairs(costLines or {}) do lines[#lines + 1] = line end
    local onClick
    if typed and ctx.houseKey and ctx.onPrice then
        lines[#lines + 1] = { "Click to type your own price" }
        onClick = function() ctx.onPrice(itemId, desc) end
        desc.colBoxes[col] = info and info.yours and "yours" or true
    end
    if #lines > 0 then desc.colButtons[col] = { tooltip = lines, onClick = onClick } end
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
        -- (All owned: how many it takes still shows, beside the tick.)
        if item and item.need > 0 then desc.cols[2] = tostring(item.need) end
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

        local max, by, readyMade
        if not ctx.noMax then max, by, readyMade = MaxOf(place) end
        -- (What is made costs too much ready-made: a max under its price would ask for a
        -- price nobody sells at. It shows once buying it is worth it as well.)
        local price = readyMade and type(max) == "number" and ctx.priceOf(itemId)
        if price and max < price then max, by = nil, nil end
        desc.cols[4] = type(max) == "number" and Money(max) or max or "-"
        desc.colColors[4] = type(max) == "number" and (made and DIM_GOLD or GOLD) or GREY
        desc.max = type(max) == "number" and max or nil
        if desc.max and by and (#picks > 1 or by ~= picks[1].plan.id) and #plans > 1 then
            desc.colButtons[4] = { tooltip = { { "Set by " .. ctx.recipeName(by) } } }
        end
        local item = sum.items[itemId]
        PutPrice(desc, place, ways, ctx, item and item.buy or 0, max, made)

        for _, node in ipairs(place.nodes) do
            local needs = node.make and node.make.needs
            if needs and not desc.tooltip then desc.tooltip = { { "needs " .. table.concat(needs, ", ") } } end
        end
    end
    return rows
end

-- The order's tables ----------------------------------------------------------------

function V.MaterialTitles(n)
    return {
        { key = "name", text = "Material" },
        { key = "one", text = "for 1", tooltip = { "For one craft." } },
        { key = "all", text = "for " .. n },
        { key = "price", text = "Price", tooltip = { "Today's price of one." } },
    }
end

-- visit(node, depth, key, one, all) for what a recipe is made of with these ways, a made
-- reagent before its materials. one: units for one craft (a maker of several leaves a
-- share); all: for its n crafts, whole crafts of every maker. Nothing owned is taken off.
local function EachMaterial(pick, ways, visit)
    local P = Plans()
    ways = P.WaysOf(pick, ways)
    local function Go(node, depth, above, one, all)
        local key = above .. node.item
        visit(node, depth, key, one, all)
        if P.Way(node, ways) ~= "make" then return end
        local crafts = math.ceil(all / node.make.q)
        for _, part in ipairs(node.make.parts) do
            Go(part, depth + 1, key .. "/", one * part.n / node.make.q, crafts * part.n)
        end
    end
    for _, node in ipairs(pick.plan.nodes) do Go(node, 0, "", node.n, node.n * pick.n) end
end

-- At most two decimals, none for a whole number.
local function Amount(units)
    local whole = math.floor(units + 0.5)
    if math.abs(units - whole) < 0.005 then return tostring(whole) end
    return (("%.2f"):format(units):gsub("0$", ""))
end

local function TableRow(layout, itemId, ctx, over)
    local desc = { kind = "cols", layout = layout, itemId = itemId, text = ctx.nameOf(itemId),
        icon = ctx.icon and ctx.icon(itemId) or nil, cols = {}, colColors = {}, colSubs = {}, colChecks = {},
        colButtons = {}, colBoxes = {} }
    for key, value in pairs(over) do desc[key] = value end
    return desc
end

function V.Materials(pick, ways, ctx)
    local P, rows, id = Plans(), {}, pick.plan.id
    ways = P.WaysOf(pick, ways) or {}
    -- (Prices are typed in the total, and judged there.)
    ctx = setmetatable({ houseKey = false }, { __index = ctx })
    EachMaterial(pick, ways, function(node, depth, key, one, all)
        local made = P.Way(node, ways) == "make"
        local desc = TableRow("item", node.item, ctx, { recipeId = id, indent = depth, place = key, priceCol = 3,
            forOne = one, forAll = all })
        desc.cols[1], desc.cols[2] = Amount(one), tostring(all)
        if node.offer and node.offer.buy and node.offer.make then
            desc.switch = { way = made and "make" or "buy", tooltip = { { SWITCH_TIP } },
                onWay = function(way) if ctx.onWay then ctx.onWay(node.item, way, id) end end }
        end
        PutPrice(desc, { item = node.item, nodes = { node }, depth = depth, parts = {} }, ways, ctx, 0, nil, made)
        local needs = made and node.make.needs
        if needs then desc.tooltip = { { "needs " .. table.concat(needs, ", ") } } end
        rows[#rows + 1] = desc
    end)
    return rows
end

function V.TotalTitles(scan)
    local order = V.ReagentColumns(scan, true)
    return {
        { key = "name", text = "Material" },
        { key = "need", text = "Need", tooltip = { "For all items together.", "What you have is counted in." } },
        { key = "have", text = "Have" },
        { key = "todo", text = "To do", tooltip = { "What is left to do for it.", "A tick: all of it is in your bags." } },
        order[4], order[5],
    }, "max"
end

-- Of each item the nodes that are got (bought, or from the stock), and those that are made.
local function GotAndMade(picks, ways)
    local got, made = {}, {}
    for _, pick in ipairs(picks) do
        EachMaterial(pick, ways, function(node)
            local list = Plans().Way(node, Plans().WaysOf(pick, ways)) == "make" and made or got
            list[node.item] = list[node.item] or {}
            table.insert(list[node.item], node)
        end)
    end
    return got, made
end

-- Whose the units needed are, as tooltip lines, and why they are fewer than the items'
-- tables add up to (`listed`): the materials of what is owned or left over already are not
-- needed at all.
local function NeedLines(itemId, need, listed, picks, sum, ctx)
    local lines = {}
    for i, pick in ipairs(picks) do
        local units = sum.uses[itemId] and sum.uses[itemId][i] or 0
        if units > 0 then lines[#lines + 1] = { ctx.recipeName(pick.plan.id) .. ": " .. units } end
    end
    if listed > need then
        lines[#lines + 1] = { "Fewer than listed above: some of what it makes is there already.", GREY[1], GREY[2], GREY[3] }
    end
    return lines
end

-- Where units are fetched from, in this order; the alts come after these, his own auctions last.
local FETCH = {
    { "bank", "bank", "Take %d from your bank." },
    { "mail", "mail", "Take %d out of your mail." },
    { "guildBank", "guild bank", "Take %d from the guild bank." },
}

-- The alts that have some of an item, the one with the most first.
local function AltsWith(where)
    local alts = {}
    for name, has in pairs(where.alts or {}) do
        local units = 0
        for _, source in ipairs(SOURCES) do units = units + (has[source[1]] or 0) end
        if units > 0 then alts[#alts + 1] = { name = name, units = units } end
    end
    table.sort(alts, function(a, b)
        if a.units ~= b.units then return a.units > b.units end
        return a.name < b.name
    end)
    return alts
end

-- The steps that bring `units` owned ones into the bags, and how many units they bring.
-- where: the item's places; what they do not account for counts as in the bags.
local function Fetch(units, where)
    local steps, toGet = {}, 0
    if not where then return steps, toGet end
    local left = math.max(0, units - (where.bags or 0))
    local function Take(there)
        local taken = math.min(left, there or 0)
        left, toGet = left - taken, toGet + taken
        return taken
    end
    local function Add(name, count, lines, sub)
        steps[#steps + 1] = { text = name .. " " .. count, color = BLUE, lines = lines, sub = sub }
    end

    for _, place in ipairs(FETCH) do
        local count = Take(where[place[1]])
        if count > 0 then Add(place[2], count, { place[3]:format(count) }) end
    end
    local fromAlts, lines, lastName = 0, {}, nil
    for _, alt in ipairs(AltsWith(where)) do
        local count = Take(alt.units)
        if count > 0 then
            lastName = alt.name:match("^[^-]+") or alt.name   -- (without the realm)
            fromAlts = fromAlts + count
            lines[#lines + 1] = ("Get %d from %s."):format(count, lastName)
        end
    end
    if fromAlts > 0 then Add("alt", fromAlts, lines, #lines == 1 and lastName or nil) end
    local listed = Take(where.auctions)
    if listed > 0 then Add("your auctions", listed, { ("Cancel your own auctions: %d."):format(listed) }) end

    if #steps > 0 then
        table.insert(steps[#steps].lines, "Only what is in your bags can be crafted with.")
    end
    return steps, toGet
end

-- The step of making `units`: make = the walk's crafts of the item, node = one that is made.
local function MakeStep(units, make, node, ctx)
    local crafts, parts = Plural(make.crafts, "craft", "crafts"), {}
    for i, part in ipairs(node.make.parts) do parts[i] = part.n .. " x " .. ctx.nameOf(part.item) end
    local lines = { ("Make %d yourself: %s."):format(units, crafts), "One craft takes " .. table.concat(parts, ", ") .. "." }
    if node.make.needs then lines[3] = "Needs " .. table.concat(node.make.needs, ", ") .. "." end
    -- (A craft that gives several: how many crafts it takes is not the number of units.)
    return { text = "make " .. units, color = VIOLET, lines = lines, sub = make.units ~= make.crafts and crafts or nil }
end

-- The To do cell: what is left to do until all units needed are there. node: one that is
-- made, nil when none is.
local function ToDo(desc, itemId, item, lack, make, node, ctx)
    local steps = {}
    if item.buy > 0 then
        steps[1] = { text = "buy " .. item.buy, color = WHITE, lines = { "Buy " .. item.buy .. "." } }
    end
    if lack > 0 then
        steps[#steps + 1] = { text = "missing " .. lack, color = ORANGE, lines = { "Missing " .. lack .. ": it cannot be bought." } }
    end
    local fetches, toGet = Fetch(item.have, ctx.breakdown and ctx.breakdown[itemId])
    for _, step in ipairs(fetches) do steps[#steps + 1] = step end
    local toMake = item.need - item.have - item.buy - lack
    if toMake > 0 then steps[#steps + 1] = MakeStep(toMake, make, node, ctx) end
    desc.toBuy, desc.toGet, desc.toMake = item.buy, toGet, toMake

    if #steps == 0 then
        desc.cols[3], desc.colChecks[3] = "", true
        desc.colButtons[3] = { tooltip = { { "All of it is in your bags." } } }
        return
    end
    desc.cols[3], desc.colColors[3], desc.colSubs[3] = steps[1].text, steps[1].color, steps[1].sub
    -- (One step there: two side by side leave the material's name no room in the smallest window.)
    if #steps > 1 then
        desc.colSubs[3] = Colored(steps[2].text, steps[2].color) .. (#steps > 2 and " ..." or "")
    end
    local lines = {}
    for _, step in ipairs(steps) do
        for _, line in ipairs(step.lines) do lines[#lines + 1] = { line } end
    end
    desc.colButtons[3] = { tooltip = lines }
end

-- The place of each made item in the order to craft in: its materials come before it.
local function CraftOrder(made, order)
    local places, count, seen = {}, 0, {}
    local function Go(itemId)
        if seen[itemId] or not made[itemId] then return end
        seen[itemId] = true
        for _, node in ipairs(made[itemId]) do
            for _, part in ipairs(node.make.parts) do Go(part.item) end
        end
        count = count + 1
        places[itemId] = count
    end
    for _, itemId in ipairs(order) do Go(itemId) end
    return places
end

function V.Totals(picks, ways, sum, ctx)
    ways = ways or {}
    local got, made = GotAndMade(picks, ways)
    local maxes, listed = Plans().Maxes(ctx.plans or picks, ways), {}
    for _, pick in ipairs(picks) do
        EachMaterial(pick, ways, function(node, _, _, _, all) listed[node.item] = (listed[node.item] or 0) + all end)
    end

    -- the auction house's, a vendor's, what cannot be bought, what is only made
    local classes = { {}, {}, {}, {} }
    for _, itemId in ipairs(sum.order) do
        local item, lack = sum.items[itemId], sum.lack[itemId] or 0
        local need, onlyMade = item.need, not got[itemId]
        if need > 0 then
            local place = { item = itemId, nodes = got[itemId] or made[itemId] or {}, depth = 0, parts = {} }
            local bound, vendor = AnyNode(place, IsBound), AnyNode(place, function(node) return node.vendor end)
            local have = ctx.stock and ctx.stock[itemId] or 0
            local desc = TableRow("total", itemId, ctx, { place = tostring(itemId), priceCol = 4, goldCol = 5, noMake = true,
                need = need, have = have })
            desc.cols[1], desc.cols[2] = tostring(need), tostring(have)
            desc.colButtons[1] = { tooltip = NeedLines(itemId, need, listed[itemId] or 0, picks, sum, ctx) }
            local where = have > 0 and WhereLines(ctx.breakdown and ctx.breakdown[itemId])
            if where then desc.colButtons[2] = { tooltip = where } end
            ToDo(desc, itemId, item, lack, sum.makes[itemId], made[itemId] and made[itemId][1], ctx)

            local entry, _, kind = not (bound or onlyMade) and maxes[itemId] or nil, ctx.priceOf(itemId)
            local max = entry and entry.max
            desc.max = max
            if max then
                desc.cols[5], desc.colColors[5] = Money(max), GOLD
                if #picks > 1 then desc.colButtons[5] = { tooltip = { { "Set by " .. ctx.recipeName(entry.by) } } } end
            else
                desc.cols[5] = not entry and not onlyMade and vendor and kind == "fixed" and "vendor" or "-"
                desc.colColors[5] = GREY
            end
            if onlyMade then
                desc.cols[4], desc.colColors[4] = "-", GREY
            else
                PutPrice(desc, place, ways, ctx, item.buy, max, false)
            end
            local class = classes[onlyMade and 4 or bound and 3 or vendor and 2 or 1]
            class[#class + 1] = desc
        end
    end
    local places = CraftOrder(made, sum.order)
    table.sort(classes[4], function(a, b) return places[a.itemId] < places[b.itemId] end)
    local rows = {}
    for _, class in ipairs(classes) do for _, desc in ipairs(class) do rows[#rows + 1] = desc end end
    return rows
end

-- The chosen recipe -----------------------------------------------------------------

-- The ways the panel of a recipe that is not in the order shows, which it is added with:
-- the ones chosen for it here, and the cheaper way said out loud where none was.
local function ShownWays(plan, chosen)
    local ways = {}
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

-- The panel's block on how to get what he has not learned: the recipe, and the makers its
-- ways use. Paid back by what one craft leaves with the ways shown, whatever number is asked
-- for; nothing is said of that where the panel has no sum (ctx.unread too).
local function LearnBlock(state, row, plan, ctx, ui)
    local learnUi, ways, recipeOf, out = LearnUi(state, ui), ctx.ways, ctx.recipeOf, {}
    local leaves
    if row.recipe.toLearn and plan and row.group ~= "unjudged" and not ctx.unread then
        local profit, crafts = BatchLeaves(row, plan, ways, ctx.priceOf)
        leaves = profit and profit / crafts
    end
    for _, line in ipairs(V.LearnLines(row.recipe, learnUi, leaves) or {}) do
        out[#out + 1] = line
    end
    for _, maker in ipairs(plan and Plans().ToLearn(plan, ways, recipeOf) or {}) do
        local lines = V.LearnLines(maker, learnUi)
        if lines then
            lines[1].text = RecipeName(maker) .. ": " .. lines[1].text
            out[#out + 1] = lines[1]
        end
    end
    return #out > 0 and out or nil
end

-- The block on what the crafted item disenchants into, for n crafts. (Not by ctx.priceOf: a
-- reagent counts at a vendor's price, what is to be sold never does.)
local function Outcomes(row, n, ctx)
    local side = row.disenchant
    if ctx.mode ~= "disenchant" or not (side and side.outcomes) then return nil end
    local E, stale, prices = LazyProf.ProfitEngine, { staleDays = LazyProf.Constants.PRICE_STALE_DAYS }, {}
    ctx = setmetatable({ loading = false, priceOf = function(itemId)
        local price, info = prices[itemId].price, prices[itemId].info
        local old = price ~= nil and E.TooOld(info, stale)
        return not old and price or nil, price and "market" or "none", { info = info, old = old }
    end }, { __index = ctx })

    local rows, items = {}, n * math.max(1, row.recipe.qmin or 1)
    for i, outcome in ipairs(side.outcomes) do
        local itemId, from, to = outcome.itemId, outcome.from, outcome.to
        prices[itemId] = outcome
        local desc = TableRow("item", itemId, ctx, { place = "out/" .. itemId, priceCol = 3, noMake = true, indent = 0 })
        desc.cols[1], desc.cols[2] = outcome.chance .. "%", from == to and tostring(from) or from .. "-" .. to
        PutPrice(desc, { item = itemId, nodes = {}, depth = 0, parts = {} }, {}, ctx, 0, nil, false)
        if not outcome.price then desc.cols[3] = "-" end
        local units = LazyProf.ProfitDisenchant.Expected({ itemId, outcome.chance, from, to }, items)
        desc.tooltip = { { (units < 1 and "Less than 1" or "About " .. math.floor(units + 0.5)) .. " from "
            .. Plural(n, "craft", "crafts") .. "." } }
        rows[i] = desc
    end
    local also = side.also and KnownName(side.also, ctx.nameOf)
    return {
        titles = {
            { key = "name", text = "Disenchants into" },
            { key = "chance", text = "Chance" },
            { key = "gives", text = "Gives" },
            { key = "price", text = "Price" },
        },
        rows = rows, foot = also and "Sometimes also gives " .. also .. ". Not counted." or nil,
        footItem = side.also,
    }
end

function V.Panel(state, row, ui)
    local P, head = Plans(), state.head or {}
    local id, n, mode = row.recipe.id, WholeCrafts(ui.n), head.mode or "vendor"
    local order = ui.order or { picks = {} }
    local live = LivePlan(row, state.stock)
    local saved, others, recipeNames = nil, {}, { [id] = RecipeName(row.recipe) }
    for _, pick in ipairs(order.picks) do
        recipeNames[pick.id] = recipeNames[pick.id] or pick.name
        if pick.id == id then
            saved = pick
        elseif pick.n > 0 then   -- (a finished one asks for no max price)
            others[#others + 1] = pick
        end
    end
    local changed, unread = false, nil   -- unread: the saved plan could not be checked
    if saved then
        local fits, _, owner = P.Fits(saved.plan, row.recipe, ui.recipeOf)
        changed, unread = not fits and not owner, owner
    end
    local inOrder = saved ~= nil and not changed

    local plan = inOrder and saved.plan or live
    local ways
    if inOrder then
        ways = {}
        for itemId, way in pairs(P.WaysOf(saved, order.ways) or {}) do ways[itemId] = way end
    else
        ways = ShownWays(live, saved and live and P.KeptWays(saved.plan, live, P.WaysOf(saved, order.ways)) or ui.ways)
    end

    -- at auction, a row that sells better to a vendor has a sure sum
    local soldAs = mode == "auction" and row.group ~= "unjudged" and SoldToVendor(row, mode) and "vendor" or mode
    local recipeOf = ui.recipeOf or V.RecipeReader(state)
    local ctx = {
        recipeOf = recipeOf, ways = ways,
        priceOf = ui.priceOf, stock = state.stock, breakdown = state.breakdown, scan = head.scan,
        houseKey = ui.houseKey, nameOf = ui.names or head.names, icon = ui.icon, onWay = ui.onWay,
        onPrice = ui.onPrice, loading = V.LoadingReader(state, { row }, ui.priceOf), changed = changed, unread = unread,
        savedMode = saved and saved.mode, finished = saved ~= nil and saved.n == 0,
        mode = mode, minLeave = head.minLeave,
        recipeName = function(recipeId) return recipeNames[recipeId] or "recipe " .. recipeId end,
    }
    ctx.noMax = ui.found and not inOrder and (row.group == "falls" or row.group == "never")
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
    local addable = row.group == "earns" and sum ~= nil and sum.profit ~= nil and not short and live ~= nil and live.can
    local button
    local resell = saved and saved.mode ~= mode and live and live.can
    if unread or changed and not (resell and row.group == "earns") then
        button = { text = "In Shopping", enabled = false }
    elseif inOrder and n ~= saved.n then
        button = { text = "Set to " .. n, enabled = not short, action = "count" }
    elseif resell then
        -- (A changed recipe too: Shopping has no button for one that earns only this way.
        -- Under Min profit today its max prices would ask for prices nobody sells at.)
        local text, tip = V.Resell(mode, saved.mode)
        button = { text = text, enabled = row.group == "earns", action = "update", tooltip = { { tip } } }
    elseif inOrder then
        button = { text = "In Shopping", enabled = false }
    else
        button = { text = "Add " .. n .. " to Shopping", enabled = addable, action = "add" }
    end

    local notes = CollectNotes(row, sum, plan, n, ctx)
    local isHidden = IsHidden(state, row)
    local hide = { text = isHidden and "Unhide" or "Hide", hidden = isHidden,
        tooltip = { { isHidden and UNHIDE_TIP or HIDE_TIP } } }
    local titles, sorted = V.ReagentColumns(head.scan)
    if ctx.noMax and sum then sum.atMax = nil end
    local ifSold = sum and sum.cost and V.IfSold(row) and n * row.auction.S - sum.cost or nil
    local output = row.recipe.output
    return {
        id = id, itemId = output, icon = output and ui.icon and ui.icon(output) or nil, name = recipeNames[id],
        nameColor = row.recipe.toLearn and V.UNLEARNED or nil,
        learn = LearnBlock(state, row, plan, ctx, ui),
        tooltip = NoteLines(notes, { { recipeNames[id] } }), note = notes[1] and notes[1].text or nil,
        n = n, step = step, mode = mode, inOrder = inOrder,
        cost = V.Boxes(sum, soldAs, nil, n * (head.minLeave or 0), true,
            mode == "auction" and V.Listing(row) or nil, nil, nil, ifSold),
        outcomes = Outcomes(row, n, ctx),
        titles = titles, titlesSorted = sorted, rows = rows, button = button, hide = hide, plan = live, ways = ways,
        sum = sum,
    }
end
