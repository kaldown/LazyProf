-- Modules/History/Costs.lua
-- What an item cost the player: what was paid for the units bought, and what the
-- craft cost that a crafted unit came from. Pure: no game call, nothing saved
-- here; every function works on the state it is given (Modules/History/Store.lua
-- keeps one per auction house) and changes it in place.
--
--   state = { [itemId] = { bought = { n = units, copper = paid for all of them },
--                          lots = { { n = units, each = copper for one | nil,
--                                     about = bool, lacks = itemId | true | nil,
--                                     at = time of its last craft | nil,
--                                     craft = id of the craft record they are of | nil }, ... } } }
--     lots: the crafted units, the oldest first. Neighbours with equal each, about,
--     lacks and craft are one lot. At most 200 an item: the oldest goes first. Lots
--     saved before crafts had ids have no craft.
--     about: an estimate is in the cost (a reagent counted at the price of that
--     moment, not at one paid). lacks: why the cost is not known: the item id of a
--     reagent nobody had a price for, or true when it is not known which. Here and in
--     every answer below a cost has either its copper or `lacks`, never both and never
--     neither (except Leave of no unit); without copper `about` is false.
--     An item nothing is left of has no entry. Damaged values of a save are mended when
--     the item is asked for: a `bought` without sound numbers counts as nothing bought, a
--     lot without units or with an `each` that is no sum is dropped.
--
--   C.Buy(state, itemId, n, copper)   n units bought for copper together
--   C.Use(state, itemId, n, now)      n units go into a craft
--       -> { copper = for all n | nil, about = bool, lacks = itemId | true | nil, from }
--       from = { { craft = id, n = units }, ... }: the crafts the units came from, one entry
--       a craft, the oldest first. Units bought, of an old lot or not recorded are in none;
--       absent when that is all of them.
--       now = { price = copper for one | nil, paid = bool } | nil: what the units
--       nothing is known of count at; paid: that is what he pays (a vendor's price),
--       else it is an estimate. Without a price the cost is not known.
--   C.Craft(state, itemId, n, uses, at, craftId)   n units crafted at that time, all crafts
--       together; adds the lot. craftId: the id of their craft record, nil without one
--       uses = what C.Use gave for each reagent -> { copper, about, lacks } of them all.
--       A use with neither copper nor lacks, or no use at all: not known, lacks = true.
--       n nil: the cost alone, no lot.
--   C.Leave(state, itemId, n)         n units sold; takes only what is there
--       -> { copper, about, lacks, n, from }: the cost of the n units covered, which may be
--       fewer than asked for; from as for Use. n = 0: no copper (not known is not free).
--   C.Of(state, itemId)               the crafted lots left -> nil without one, else
--       { n = units, low, high = copper for one, about, lacks, last }. last: when the newest
--       of them was crafted, nil when that is not known. low and high are
--       nil as long as the cost of any lot left is not known (lacks); about: of any lot.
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

-- A number of units or copper a save can hold: not negative, not infinite, not NaN.
local function Sound(value)
    return type(value) == "number" and value >= 0 and value < math.huge
end

-- The first reagent named says why a cost is not known; true only while none is named.
local function Why(before, lacks)
    if type(before) == "number" then return before end
    return lacks or before
end

-- Makes a saved lot keep the promises of the header; false when it cannot.
local function Mend(lot)
    if type(lot) ~= "table" or not Sound(lot.n) or lot.n == 0 then return false end
    if lot.each ~= nil and not Sound(lot.each) then return false end
    if type(lot.lacks) ~= "number" and lot.lacks ~= true then lot.lacks = nil end
    if lot.lacks then lot.each = nil end
    if not lot.each then lot.lacks = lot.lacks or true end
    lot.about = lot.each ~= nil and lot.about == true
    if not Sound(lot.at) then lot.at = nil end
    if not Sound(lot.craft) then lot.craft = nil end
    return true
end

-- The entry of an item, its values mended; `make`: a missing or damaged one is made.
local function Entry(state, itemId, make)
    local entry = state[itemId]
    if type(entry) ~= "table" then
        if not make then return nil end
        entry = {}
        state[itemId] = entry
    end
    local bought = entry.bought
    if not (type(bought) == "table" and Sound(bought.n) and bought.n > 0 and Sound(bought.copper)) then
        entry.bought = { n = 0, copper = 0 }
    end
    if type(entry.lots) ~= "table" then entry.lots = {} end
    for i = #entry.lots, 1, -1 do
        if not Mend(entry.lots[i]) then table.remove(entry.lots, i) end
    end
    return entry
end

-- A sum of costs: one part not known makes the whole not known.
local function Total() return { copper = 0, about = false } end
local function Add(total, copper, about, lacks)
    if lacks or not copper then total.lacks = Why(total.lacks, lacks or true) end
    if not total.lacks then
        total.copper = total.copper + copper
        total.about = total.about or about or false
    else
        total.copper, total.about = nil, false
    end
end

-- Notes in `total` that n of its units came from this craft.
local function Came(total, craft, n)
    if not craft then return end
    total.from = total.from or {}
    for _, part in ipairs(total.from) do
        if part.craft == craft then
            part.n = part.n + n
            return
        end
    end
    total.from[#total.from + 1] = { craft = craft, n = n }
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
        Came(total, lot.craft, units)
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

function C.Craft(state, itemId, n, uses, at, craftId)
    local total = Total()
    if not uses[1] then Add(total, nil) end
    for _, use in ipairs(uses) do Add(total, use.copper, use.about, use.lacks) end
    if not (n and n > 0) then return total end

    local each = total.copper and total.copper / n
    local lots = Entry(state, itemId, true).lots
    local last = lots[#lots]
    if last and last.each == each and last.about == total.about and last.lacks == total.lacks
            and last.craft == craftId then
        last.n, last.at = last.n + n, at
    else
        lots[#lots + 1] = { n = n, each = each, about = total.about, lacks = total.lacks, at = at, craft = craftId }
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
        if lot.lacks then of.lacks = Why(of.lacks, lot.lacks) end
        if lot.each then
            of.low = math.min(of.low or lot.each, lot.each)
            of.high = math.max(of.high or lot.each, lot.each)
        end
    end
    if of.lacks then of.low, of.high, of.about = nil, nil, false end
    of.last = entry.lots[#entry.lots].at
    return of
end

function C.LowestPrice(each)
    -- (The millionth taken off is the error of the fractions: 95 / 0.95 is a hair over 100.)
    return math.max(0, math.ceil(each / (1 - LazyProf.Constants.AUCTION_CUT) - 1e-6))
end
