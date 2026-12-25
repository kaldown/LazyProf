-- Modules/History/Costs.lua
-- What an item cost the player: what was paid for the units bought, and what the
-- craft cost that a crafted unit came from. Pure: no game call, nothing saved
-- here; every function works on the state it is given (Modules/History/Store.lua
-- keeps one per auction house) and changes it in place.
--
--   state = { [itemId] = { bought = { n = units, copper = paid for all of them },
--                          lots = { { n = units, each = copper for one | nil,
--                                     about = bool, lacks = itemId | nil }, ... } } }
--     lots: the crafted units, the oldest first. Neighbours with equal each, about
--     and lacks are one lot. At most 200 an item: the oldest goes first.
--     about: an estimate is in the cost (a reagent counted at the price of that
--     moment, not at one paid). lacks: a reagent nobody had a price for; the cost is
--     then not known: no `each`, and `about` is false.
--     An item nothing is left of has no entry.
--
--   C.Buy(state, itemId, n, copper)   n units bought for copper together
--   C.Use(state, itemId, n, now)      n units go into a craft
--       -> { copper = for all n | nil, about = bool, lacks = itemId | nil }
--       now = { price = copper for one | nil, paid = bool } | nil: what the units
--       nothing is known of count at; paid: that is what he pays (a vendor's price),
--       else it is an estimate. Without a price the cost is not known.
--   C.Craft(state, itemId, n, uses)   n units crafted, all crafts together; adds the lot
--       uses = what C.Use gave for each reagent -> { copper, about, lacks } of them all.
--       Without any use nothing is known of the cost: no lot, no copper, no lacks.
--   C.Leave(state, itemId, n)         n units sold; takes only what is there
--       -> { copper, about, lacks, n }: the cost of the n units covered, which may be
--       fewer than asked for. n = 0: no copper (not known is not free).
--   C.Of(state, itemId)               the crafted lots left -> nil without one, else
--       { n = units, low, high = copper for one, about, lacks }. low and high are over
--       the lots whose cost is known (nil when none is); about, lacks: of any lot.
--       Bought units change nothing here.
--   C.LowestPrice(each)               the lowest whole price that leaves `each` after
--                                     the auction house's cut
--
-- What leaves (Use and Leave alike): crafted lots, the oldest first, then bought
-- units at the average of what was paid. Copper may be a fraction; it is rounded
-- where it is shown, never here.
local ADDON_NAME, LazyProf = ...

local C = {}
LazyProf.HistoryCosts = C

local MAX_LOTS = 200

-- The entry of an item; `make`: a missing or damaged one is made.
local function Entry(state, itemId, make)
    local entry = state[itemId]
    if type(entry) ~= "table" then
        if not make then return nil end
        entry = {}
        state[itemId] = entry
    end
    if type(entry.bought) ~= "table" then entry.bought = { n = 0, copper = 0 } end
    if type(entry.lots) ~= "table" then entry.lots = {} end
    return entry
end

-- A sum of costs: one part not known makes the whole not known.
local function Total() return { copper = 0, about = false } end
local function Add(total, copper, about, lacks)
    total.lacks = total.lacks or lacks
    if total.copper and copper then
        total.copper = total.copper + copper
        total.about = total.about or about or false
    else
        total.copper, total.about = nil, false
    end
end

-- Takes up to n units out of the state into `total`; returns how many it did not find.
local function Take(state, itemId, n, total)
    local entry = Entry(state, itemId)
    if not entry then return n end
    local lots, bought = entry.lots, entry.bought
    while n > 0 and lots[1] do
        local lot = lots[1]
        local units = math.min(n, lot.n)
        Add(total, lot.each and lot.each * units, lot.about, lot.lacks)
        lot.n = lot.n - units
        n = n - units
        if lot.n <= 0 then table.remove(lots, 1) end
    end
    if n > 0 and bought.n > 0 then
        local units = math.min(n, bought.n)
        -- (All that is left goes with all its copper: no crumb of a fraction stays.)
        local copper = units == bought.n and bought.copper or bought.copper * units / bought.n
        Add(total, copper, false)
        bought.n, bought.copper = bought.n - units, bought.copper - copper
        n = n - units
    end
    if bought.n <= 0 and not lots[1] then state[itemId] = nil end
    return n
end

function C.Buy(state, itemId, n, copper)
    if not (n and n > 0 and copper) then return end
    local bought = Entry(state, itemId, true).bought
    bought.n, bought.copper = bought.n + n, bought.copper + copper
end

function C.Use(state, itemId, n, now)
    local total = Total()
    local rest = Take(state, itemId, n, total)
    if rest > 0 then
        local price = now and now.price
        if price then
            Add(total, price * rest, not now.paid)
        else
            Add(total, nil, false, itemId)
        end
    end
    return total
end

function C.Craft(state, itemId, n, uses)
    if not uses[1] then return { about = false } end
    local total = Total()
    for _, use in ipairs(uses) do Add(total, use.copper, use.about, use.lacks) end
    if not (n and n > 0) then return total end

    local each = total.copper and total.copper / n
    local lots = Entry(state, itemId, true).lots
    local last = lots[#lots]
    if last and last.each == each and last.about == total.about and last.lacks == total.lacks then
        last.n = last.n + n
    else
        lots[#lots + 1] = { n = n, each = each, about = total.about, lacks = total.lacks }
        while #lots > MAX_LOTS do table.remove(lots, 1) end
    end
    return total
end

function C.Leave(state, itemId, n)
    local total = Total()
    total.n = n - Take(state, itemId, n, total)
    if total.n <= 0 then total.copper = nil end
    return total
end

function C.Of(state, itemId)
    local entry = Entry(state, itemId)
    if not (entry and entry.lots[1]) then return nil end
    local of = { n = 0, about = false }
    for _, lot in ipairs(entry.lots) do
        of.n = of.n + lot.n
        of.about = of.about or lot.about
        of.lacks = of.lacks or lot.lacks
        if lot.each then
            of.low = math.min(of.low or lot.each, lot.each)
            of.high = math.max(of.high or lot.each, lot.each)
        end
    end
    return of
end

function C.LowestPrice(each)
    -- (The millionth taken off is the error of the fractions: 95 / 0.95 is a hair over 100.)
    return math.max(0, math.ceil(each / (1 - LazyProf.Constants.AUCTION_CUT) - 1e-6))
end
