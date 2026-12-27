-- Modules/History/LedgerFigures.lua
-- The ledger, third part: what the listings and ends of an item (Ledger.lua, LedgerTies.lua)
-- say in figures. Pure. A figure is exact, has `about`, or is nil: not known. It tells what
-- was; the two marks (`under`, `over`) go by what was recorded at that moment, never by a
-- price of today.
--
--   L.Figures(item, opts) -> figures     opts = the ledger, of which it takes `now`, for the
--       rate a week, and `slack`; without that 900
--     It sets listing.under and buy.over of the item (below), and changes nothing else.
--     An item of the ledger given is worked out once, then kept in ledger.figures: a ledger
--     does not change once it is closed.
--     A SALE here is an end `sold` whose money was taken. Which mail belongs to which of
--     several sales (`either`) does not matter to a sum or a middle of all of them.
-- figures = {
--   since, crafted = units, listed = auctions, listedLacks, up = auctions listed now as far as recorded,
--       listedLacks = true: there were more than those `listed`: an end is or can be of none of
--       them (item.holes), or an `unlisted` record that names the item, by its id or by
--       the auction's, is of none. One that names no item is in unplaced.unlisted alone, which
--       HV.Foot tells: it says nothing of an item
--   sold = { units, sales, weekly, uncounted }
--       uncounted: sales whose mail did not say how many. weekly: units a week since `since`,
--       nil in the first day
--   price = { mid, low, high, about, missing }
--       of one unit, before the cut: the middle one of the sales. missing: sales without a
--       price or a count; with any it is `about`
--   took = { mid, low, high, known, of }
--       seconds from the listing to the sale, of the `known` of `of` sales the game told the
--       moment of, and whose listing's moment is proven
--   back = { expired, cancelled, about, several, apart }
--       auctions. about: returned mails can be one auction or several (several: item.open), or
--       one can be of an auction that is not counted (apart: item.apart). The deposits lost are
--       those of the auctions counted, so they are `about` then as well
--   backPrices, lost = { copper, unknown, noFee, about }     as the item has them
--   lostWhy = { which, unrecorded, parts }     why lost deposits are not known: which listing came
--       back is not known, its deposit was not recorded, or what parts that sold gave back of it
--   cost = { low, high, mean, ofSold, about, lacks, lacking, crafts }
--       of one unit: the cheapest and the dearest craft; mean: of the sold ones, with ofSold,
--       else of all crafts. lacking: how many of the `crafts` have no known cost, and lacks why
--       of the first (item id | true). With one of them it is `about`
--   earned = { copper, about, each, withoutLost, sold, soldAbout, crafting, craftingAbout, sales }
--       copper = sold - crafting - lost.copper, over the `sales` whose cost is known; whole
--       copper all three. each: a sale. withoutLost: lost deposits that are not known and not
--       in it. soldAbout: a deposit can be in what the sales brought. copper is nil with
--       only sales without a known cost, only unknown deposits, or when nothing ended
--   noCost = { sales, copper, about, unread }   the sales left out and what they brought;
--       unread: of these, how many do not say it
--   under, over = how many listings and purchases have the mark }
-- listing.under = { price, high, floor, about }: listed for `price` a unit, under `floor`, the
--     lowest price that gives back `high`, what the dearest crafted unit he had then had cost.
-- item.buys[i].over = true: one unit cost more than the max price of his order then.
--
--   L.Totals(ledger) -> { sold, soldAbout, sales, crafting, craftingAbout, lost, lostAbout,
--                         earned, earnedAbout, noCost = { sales, copper, about, unread, lost, lostAbout },
--                         withoutLost, noFee, since }
--     sums of the figures, so sold - crafting - lost = earned, and that is the sum of the
--     items' earned. An item without a figure for it is in none of the four; what it lost in
--     deposits is noCost.lost then (lostAbout: `about` of that one alone).
--
--   L.Materials(item) -> { rows = { { item, n, each, copper, about, vendor }, ... }, total,
--                          about, lacks, basis = "sold" | "all", crafts }
--     what one unit took, the dearest first: the average over the crafts the sold units came
--     from, each as often as units of it were sold; without a sale that says so over all
--     crafts. crafts: how many recorded ones are in it (of crafts, not of records).
--     copper, each, total: nil when a craft in it does not know it. A record tells that an
--     estimate is in a craft, not in which material: then all of them are `about`.
--     vendor: its price is a vendor's: exact, and no purchase or craft of it is recorded
--     (what is not recorded counts at an estimate, unless a vendor sells it).
local ADDON_NAME, LazyProf = ...

local L = LazyProf.HistoryLedger

local DAY = 86400
local LATE = 900   -- seconds a sale may seem to come after its auction was over, without opts.slack

local function Num(value)
    if type(value) == "number" and value >= 0 and value < 1e15 then return value end
end
local function Some(value)
    value = Num(value)
    return value and value > 0 and value or nil
end
local function Tab(value) return type(value) == "table" and value or {} end
local function Round(copper) return math.floor(copper + 0.5) end

-- { mid, low, high } of a list of numbers, which it sorts.
local function Spread(list)
    local n = #list
    if n == 0 then return {} end
    table.sort(list)
    local half = math.floor(n / 2)
    return { mid = n % 2 == 1 and list[half + 1] or (list[half] + list[half + 1]) / 2, low = list[1], high = list[n] }
end

-- What a sale brought after the cut, without the deposit that came back; true when a
-- deposit can be in it (a mail without an invoice).
function L.Brought(e)
    return LazyProf.HistoryReport.Received(e)
end

-- Seconds an auction was up until it ended; nil when that is not known (e.swapped). A word that came
-- later than the auction can have lasted does not tell when it was.
function L.Took(e, slack)
    local from = e.listing or e.known
    local at, start = Num(e.at), from and Num(from.at)
    if e.swapped or not (at and start and at >= start) then return nil end
    local most = L.SECONDS[from.duration]
    if most and at - start > most + (slack or LATE) then return nil end
    return math.min(at - start, most or at - start)
end

-- The cost of one unit of a craft record -> copper | nil, about, lacks.
function L.CraftCost(craft)
    local spent, units = Tab(craft.spent), Some(craft.units)
    local copper = Num(spent.copper)
    if copper and units and not spent.lacks then return copper / units, spent.about ~= false end
    return nil, false, Num(spent.lacks) or true
end

-- Whether the money of a sale was taken: a mail tells of it, also one without a moment.
function L.Paid(e)
    if e.taken then return true end
    for _, record in ipairs(e.records) do
        if record.kind == "sold" then return true end
    end
    return false
end

local function Mark(listing)
    listing.under = nil
    local cost, price = Tab(listing.cost), Num(listing.price) or Num(listing.bid)
    local high = Num(cost.high)
    if not (high and price) then return false end
    local floor = LazyProf.HistoryCosts.LowestPrice(high)
    if price >= floor then return false end
    listing.under = { price = price, high = high, floor = floor, about = cost.about ~= false }
    return true
end

local function Cost(item)
    local cost = { lacking = 0, crafts = #item.crafts, about = false }
    local units, copper = 0, 0
    for _, craft in ipairs(item.crafts) do
        local each, about, lacks = L.CraftCost(craft)
        if each then
            cost.low, cost.high = math.min(cost.low or each, each), math.max(cost.high or each, each)
            cost.about = cost.about or about
            units, copper = units + craft.units, copper + craft.units * each
        else
            cost.lacking = cost.lacking + 1
            if type(cost.lacks) ~= "number" then cost.lacks = lacks end
        end
    end
    if units > 0 then
        cost.mean = copper / units
        cost.about = cost.about or cost.lacking > 0
    end
    return cost
end

-- Whether auctions are missing among the listings: see `listedLacks`. More ends without a
-- listing than are left to be theirs say so as well, where the ties did not look (item.open).
local function Lacks(item)
    if item.holes or item.unlisted then return true end
    local left = {}
    for _, listing in ipairs(item.listings) do
        local char = tostring(listing.char)
        if not listing["end"] then left[char] = (left[char] or 0) + (listing.units == 1 and 1 or math.huge) end
    end
    for _, e in ipairs(item.ends) do
        if not e.listing and not e.covered then
            local char = tostring(e.char)
            left[char] = (left[char] or 0) - 1
            if left[char] < 0 then return true end
        end
    end
    return nil
end

local function LostWhy(item)
    local why, untied, unrecorded = {}, item.holes, 0
    if item.lost.unknown == 0 then return why end
    for _, e in ipairs(item.ends) do
        if e.how ~= "sold" then
            if not e.listing then untied = true
            elseif not Num(e.listing.deposit) then unrecorded = unrecorded + 1 end
        end
    end
    why.unrecorded = unrecorded > 0 or nil
    if unrecorded < item.lost.unknown then why[untied and "which" or "parts"] = true end
    return why
end

local function Work(item, opts)
    local now, slack, lost = opts and Num(opts.now), opts and Num(opts.slack), item.lost
    local figures = { since = Num(item.since), crafted = 0, listed = #item.listings, up = 0, under = 0, over = 0,
                      backPrices = item.backPrices, lost = lost, lostWhy = LostWhy(item), listedLacks = Lacks(item), cost = Cost(item) }
    for _, craft in ipairs(item.crafts) do figures.crafted = figures.crafted + (Num(craft.units) or 0) end
    for _, listing in ipairs(item.listings) do
        if listing.state == "up" then figures.up = figures.up + 1 end
        if Mark(listing) then figures.under = figures.under + 1 end
    end
    for _, buy in ipairs(item.buys) do
        buy.over = buy.each ~= nil and buy.max ~= nil and buy.each > buy.max or nil
        if buy.over then figures.over = figures.over + 1 end
    end

    ---- the ends
    local sold = { units = 0, sales = 0, uncounted = 0 }
    local back = { expired = 0, cancelled = 0, about = item.open or item.apart or nil,
                   several = item.open, apart = item.apart }
    local noCost = { sales = 0, copper = 0, unread = 0, about = false }
    local prices, times, missing = {}, {}, 0
    local brought, crafting, sales, units, soldAbout, costAbout = 0, 0, 0, 0, false, false
    for _, e in ipairs(item.ends) do
        if e.how ~= "sold" then
            back[e.how] = back[e.how] + 1
        elseif not e.covered and L.Paid(e) then
            local n, price = Some(e.units), Num(e.price)
            sold.sales = sold.sales + 1
            if n then sold.units = sold.units + n else sold.uncounted = sold.uncounted + 1 end
            if n and price then prices[#prices + 1] = price / n else missing = missing + 1 end
            times[#times + 1] = L.Took(e, slack)
            local got, about = L.Brought(e)
            local cost = Num(e.cost)
            if got and cost then
                brought, crafting, sales = brought + got, crafting + cost, sales + 1
                units = units + (n or 0)
                soldAbout, costAbout = soldAbout or about, costAbout or e.costAbout ~= false
            else
                noCost.sales, noCost.copper = noCost.sales + 1, noCost.copper + (got or 0)
                noCost.about = noCost.about or about
                if not got then noCost.unread = noCost.unread + 1 end
            end
        end
    end
    local days = now and figures.since and (now - figures.since) / DAY
    if days and days >= 1 then sold.weekly = sold.units / days * 7 end
    figures.sold, figures.back, figures.noCost = sold, back, noCost
    figures.price = Spread(prices)
    figures.price.missing, figures.price.about = missing, #prices > 0 and missing > 0
    figures.took = Spread(times)
    figures.took.known, figures.took.of = #times, sold.sales

    local cost = figures.cost
    if units > 0 then
        cost.mean, cost.ofSold = crafting / units, true
        cost.about = cost.about or costAbout
    end

    ---- earned
    -- (Rounded once an item: so the sums of all items add up to the copper as well.)
    local spent, gone = Round(crafting), Round(lost.copper)
    local earned = { sales = sales, sold = brought, soldAbout = soldAbout, crafting = spent, craftingAbout = costAbout,
                     withoutLost = lost.unknown > 0 and lost.unknown or nil }
    local came = back.expired + back.cancelled
    if sales > 0 or noCost.sales == 0 and came > 0 and (gone > 0 or lost.unknown == 0) then
        earned.copper = brought - spent - gone
        if sales > 0 then earned.each = earned.copper / sales end
    end
    earned.about = soldAbout or costAbout or lost.about or lost.unknown > 0 or lost.noFee > 0
        or noCost.sales > 0 or back.about or false
    figures.earned = earned
    return figures
end

function L.Figures(item, opts)
    local whole = opts and opts.items and opts.items[item.id] == item
    if not whole then return Work(item, opts) end
    opts.figures = opts.figures or {}
    opts.figures[item.id] = opts.figures[item.id] or Work(item, opts)
    return opts.figures[item.id]
end

function L.Totals(ledger)
    local all = { sold = 0, soldAbout = false, sales = 0, crafting = 0, craftingAbout = false, lost = 0, lostAbout = false,
                  earned = 0, earnedAbout = false, withoutLost = 0, noFee = 0,
                  noCost = { sales = 0, copper = 0, unread = 0, lost = 0, about = false, lostAbout = false } }
    for _, id in ipairs(ledger.ids) do
        local figures = L.Figures(ledger.items[id], ledger)
        local earned, lost, noCost = figures.earned, Round(figures.lost.copper), all.noCost
        if earned.copper then
            all.sold, all.sales = all.sold + earned.sold, all.sales + earned.sales
            all.crafting, all.lost = all.crafting + earned.crafting, all.lost + lost
            all.earned = all.earned + earned.copper
            all.lostAbout = all.lostAbout or figures.lost.about or figures.back.apart or false
        else
            noCost.lost = noCost.lost + lost
            noCost.lostAbout = noCost.lostAbout or figures.lost.about or figures.back.apart or false
        end
        all.soldAbout = all.soldAbout or earned.soldAbout
        noCost.about = noCost.about or figures.noCost.about
        all.craftingAbout = all.craftingAbout or earned.craftingAbout
        all.earnedAbout = all.earnedAbout or earned.about
        all.withoutLost, all.noFee = all.withoutLost + figures.lost.unknown, all.noFee + figures.lost.noFee
        for _, key in ipairs({ "sales", "copper", "unread" }) do noCost[key] = noCost[key] + figures.noCost[key] end
        if figures.since then all.since = math.min(all.since or figures.since, figures.since) end
    end
    return all
end

function L.Materials(item)
    ---- how much each craft counts for
    local byId, weight, basis = {}, {}, "all"
    for _, craft in ipairs(item.crafts) do
        if craft.id ~= nil and Some(craft.units) then byId[craft.id] = craft end
    end
    for _, e in ipairs(item.ends) do
        if e.how == "sold" then
            for _, part in ipairs(Tab(e.from)) do
                local craft = type(part) == "table" and part.craft ~= nil and byId[part.craft]
                if craft and Some(part.n) then
                    weight[craft], basis = (weight[craft] or 0) + part.n, "sold"
                end
            end
        end
    end

    local result = { rows = {}, basis = basis, crafts = 0, total = 0, about = false }
    local rows, units = {}, 0
    for _, craft in ipairs(item.crafts) do
        local made = Some(craft.units)
        local n = made and (basis == "all" and made or weight[craft])
        local parts = Tab(Tab(craft.spent).parts)
        if n and #parts > 0 then
            local each, about, lacks = L.CraftCost(craft)
            local exact = each ~= nil and not about
            units, result.crafts = units + n, result.crafts + (Some(craft.crafts) or 1)
            result.about = result.about or not exact
            if lacks and type(result.lacks) ~= "number" then result.lacks = lacks end
            for _, part in ipairs(parts) do
                part = Tab(part)
                local id, count, copper = Some(part.item), Some(part.n), Num(part.copper)
                if id and count then
                    local row = rows[id]
                    if not row then
                        row = { item = id, n = 0, copper = 0, about = false }
                        rows[id], result.rows[#result.rows + 1] = row, row
                    end
                    row.n = row.n + count / made * n
                    row.copper = row.copper and copper and row.copper + copper / made * n or nil
                    row.about = row.about or not exact
                end
            end
            result.total = result.total and each and result.total + each * n or nil
        end
    end
    result.total = units > 0 and result.total and result.total / units or nil
    for _, row in ipairs(result.rows) do
        row.each = row.copper and row.copper / row.n
        row.n, row.copper = row.n / units, row.copper and row.copper / units
        row.about = row.about and row.copper ~= nil
        row.vendor = row.copper ~= nil and not row.about and not item.got[row.item] or nil
    end
    result.about = result.about and result.total ~= nil
    table.sort(result.rows, function(a, b)
        if (a.copper or -1) ~= (b.copper or -1) then return (a.copper or -1) > (b.copper or -1) end
        return a.item < b.item
    end)
    return result
end
