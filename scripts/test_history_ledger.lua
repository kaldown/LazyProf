-- scripts/test_history_ledger.lua
--
-- The ledger: which auctions there were and how each ended, put together from the
-- records of the history.
--
-- Run from the addon root:  lua5.1 scripts/test_history_ledger.lua

package.path = "./?.lua;" .. package.path
local T = require("scripts.lib.check").new()

-- Loaded bare: nothing of the game is there. (The figures' constant and costs are loaded where they are tested.)
local addon = {}
assert(loadfile("Modules/History/Ledger.lua"))("LazyProf", addon)
assert(loadfile("Modules/History/LedgerTies.lua"))("LazyProf", addon)
assert(loadfile("Modules/History/LedgerFigures.lua"))("LazyProf", addon)
local L = addon.HistoryLedger

local HOUSE, KAL, ALT = "eu-pvp Horde", "Player-1", "Player-2"
local LEGGINGS, POTION, HAT = 8212, 3928, 4048
local T0 = 1000000
local HOUR = 3600

---------------------------------------------------------------------------
-- Records
---------------------------------------------------------------------------
local function Rec(kind, time, fields)
    local record = { kind = kind, time = time, char = KAL, house = HOUSE }
    for key, value in pairs(fields or {}) do record[key] = value end
    return record
end
local function Craft(item, time) return Rec("craft", time or T0, { item = item, units = 1, crafts = 1 }) end
local function List(time, fields)
    local record = Rec("list", time, { item = LEGGINGS, units = 1, price = 14450, duration = 3, deposit = 600 })
    for key, value in pairs(fields or {}) do record[key] = value end
    return record
end
local function Mail(kind, time, fields)
    local record = Rec(kind, time, { item = LEGGINGS, units = 1, daysLeft = 29.5 })
    for key, value in pairs(fields or {}) do record[key] = value end
    return record
end
local function Sold(time, price, fields)
    local record = Mail("sold", time, { price = price, cut = price * 0.05, deposit = 600, received = price * 0.95 + 600 })
    for key, value in pairs(fields or {}) do record[key] = value end
    return record
end
local function Ended(via, time, fields)
    local record = Rec("ended", time, { via = via })
    for key, value in pairs(fields or {}) do record[key] = value end
    return record
end
local function Notice(kind, time, auction, fields)
    local record = Ended("notice", time, { notice = kind, auction = auction, item = LEGGINGS })
    for key, value in pairs(fields or {}) do record[key] = value end
    return record
end
local function Owned(time, fields)
    local record = Rec("owned", time, { asked = time, up = {}, sold = {}, other = {} })
    for key, value in pairs(fields or {}) do record[key] = value end
    return record
end
local function Row(auction, fields)
    local row = { auction = auction, item = LEGGINGS, units = 1, buyout = 14450, status = "active" }
    for key, value in pairs(fields or {}) do row[key] = value end
    return row
end

local function Copy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, inner in pairs(value) do copy[key] = Copy(inner) end
    return copy
end
local function Same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for key, value in pairs(a) do if not Same(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end

-- The ledger of the records at `now` (by default an hour after T0). Every build also proves
-- that the records are left as they were.
local function Build(records, now, opts)
    opts = opts or {}
    opts.house, opts.now = opts.house or HOUSE, now or T0 + HOUR
    local before = Copy(records)
    local ledger = L.Build(records, opts)
    if not Same(before, records) then T.check("the records are not changed", false) end
    return ledger
end
-- The item of a world, with a craft of it added.
local function Item(records, now, item)
    table.insert(records, 1, Craft(item or LEGGINGS))
    return Build(records, now).items[item or LEGGINGS]
end
local function Count(list, key, value)
    local n = 0
    for _, entry in ipairs(list) do if entry[key] == value then n = n + 1 end end
    return n
end
local function ByNumber(list, auction)
    for _, entry in ipairs(list) do if entry.auction == auction then return entry end end
end

---------------------------------------------------------------------------
T.section("a row", function()
    local record = List(T0, { units = 5, deposit = 3000, bid = 9000, auction = 501, auctions = { 501, 502, 503, 504, 505 },
                              cost = { low = 5000, high = 7000 }, listing = 15000, listingDays = 1 })
    local item = Item({ record })
    T.eq("five listings", #item.listings, 5)
    T.eq("of one unit each", Count(item.listings, "units", 1), 5)
    T.eq("a fifth of the deposit each", Count(item.listings, "deposit", 600), 5)
    for i, listing in ipairs(item.listings) do T.eq("its own number", listing.auction, 500 + i) end
    local first = item.listings[1]
    T.check("what the record says", first.char == KAL and first.at == T0 and first.price == 14450 and first.bid == 9000
        and first.duration == 3 and first.record == record and first.cost == record.cost
        and first.market == 15000 and first.marketDays == 1)
    T.eq("up", Count(item.listings, "state", "up"), 5)

    item = Item({ List(T0, { item = POTION, units = 40, price = 50, deposit = 100, auction = 77, auctions = { 77 } }) }, nil, POTION)
    T.eq("a commodity post: one listing", #item.listings, 1)
    T.check("of all units, with the whole deposit", item.listings[1].units == 40 and item.listings[1].deposit == 100)

    item = Item({ List(T0, { units = 3, auction = 501, auctions = { 501, 502 }, deposit = 1800 }) })
    T.check("a number that could not be read: three all the same", #item.listings == 3 and item.listings[3].auction == nil)
end)

T.section("a row of today", function()
    local list = List(T0, { units = 5, auction = 501, deposit = 3000 })
    local up, other = { [501] = 80000 }, {}
    for id = 502, 505 do
        up[id] = 80000
        other[#other + 1] = Row(id)
    end
    local item = Item({ list, Owned(T0 + 100, { up = up, other = other }) })
    T.eq("five listings, not nine", #item.listings, 5)
    for id = 501, 505 do T.check("number " .. id .. " is one of the row", (ByNumber(item.listings, id) or {}).record == list) end

    up[600] = 80000
    other[5] = Row(600, { buyout = 20000, bid = 11 })
    item = Item({ list, Owned(T0 + 100, { up = up, other = other }), Owned(T0 + 200, { up = up, other = other }) })
    T.eq("another price: a sixth, also when it is seen twice", #item.listings, 6)
    local own = ByNumber(item.listings, 600)
    T.check("of its own, with what the list says", own.record == nil and own.at == nil and own.price == 20000 and own.bid == 11
        and own.units == 1 and own.deposit == nil and own.seen == T0 + 100 and own.state == "up")

    item = Item({ list, Owned(T0 + 30 * HOUR, { up = { [502] = 100 }, other = { Row(502) } }) }, T0 + 30 * HOUR)
    T.eq("seen when the row was long over: not of it", #item.listings, 6)

    item = Item({ List(T0, { units = 2, auction = 501 }), List(T0 + 10, { units = 2, auction = 511 }),
                  Owned(T0 + 100, { up = { [501] = 1, [502] = 1, [511] = 1 }, other = { Row(502) } }),
                  Notice(4, T0 + 200, 502) })
    T.eq("two equal rows it can be of: still four listings", #item.listings, 4)
    T.check("which of them it is, nobody knows: the end is not tied", #item.ends == 1 and item.ends[1].auction == 502
        and item.ends[1].listing == nil and item.ends[1].sure == nil)
    T.eq("but one of them is not up any more", Count(item.listings, "state", "over"), 1)

    item = Item({ List(T0, { auction = 501, auctions = { 501 } }), Owned(T0 + 100, { other = { Row(501, { status = 7 }) } }) })
    T.eq("a row with another status that a record names: no second listing", #item.listings, 1)
end)

T.section("a record that says what was posted", function()
    local function Shares(item)
        local out = {}
        for i, listing in ipairs(item.listings) do out[i] = tostring(listing.deposit) end
        return table.concat(out, " ")
    end
    local item = Item({ List(T0, { several = true, posted = 5, units = 2, deposit = 500, auction = 501, auctions = { 501, 502 } }) })
    T.check("a row that stopped: two listings", #item.listings == 2 and Count(item.listings, "units", 1) == 2)
    T.eq("each with its share of all five", Shares(item), "100 100")

    local row = { several = true, posted = 3, units = 3, deposit = 1000, auction = 1, auctions = { 1, 2, 3 } }
    T.eq("a share that does not divide: whole copper, together the deposit", Shares(Item({ List(T0, row) })), "334 333 333")
    T.eq("so for an older record", Shares(Item({ List(T0, { units = 3, deposit = 1000, auction = 1 }) })), "334 333 333")
    row.units, row.auctions = 2, { 1, 2 }
    T.eq("of a row that stopped, those of its first", Shares(Item({ List(T0, row) })), "334 333")

    -- Another record of the item got two ids: without the word this one would be a row.
    local two = List(T0, { units = 2, auction = 8, auctions = { 8, 9 } })
    item = Item({ two, List(T0 + 1, { several = false, posted = 5, units = 5, deposit = 500, auction = 7 }) })
    local stack = ByNumber(item.listings, 7)
    T.check("one auction of five", #item.listings == 3 and stack.units == 5 and stack.deposit == 500)

    row = List(T0, { several = true, posted = 3, units = 3, deposit = 900, auction = 1, auctions = { 1 } })
    item = Item({ row, Mail("expired", T0 + 90000) }, T0 + 90000)
    T.check("one mail back: a row still", #item.listings == 3 and Count(item.listings, "units", 1) == 3 and #item.ends == 1)
    item = Item({ row, Mail("expired", T0 + 90000), Mail("expired", T0 + 90000), Mail("expired", T0 + 90000) }, T0 + 90000)
    T.eq("three at once: three auctions", #item.ends, 3)
    item = Item({ row, Mail("expired", T0 + 90000, { units = 2 }) }, T0 + 90000)
    T.eq("whatever a mail of the item says", #item.listings, 3)
end)

T.section("posted, and not known how many were created", function()
    local function World(others, auctions, more)
        local row = List(T0, { several = true, posted = 5, deposit = 500, auction = auctions[1], auctions = auctions })
        row.units = nil
        local other = {}
        for i, id in ipairs(others) do other[i] = Row(id, more) end
        return Build({ Craft(LEGGINGS), row, Owned(T0 + 100, { other = other }) }), row
    end
    local ledger, row = World({}, { 501, 502 })
    local listings = ledger.items[LEGGINGS].listings
    T.check("those with a number", #listings == 2 and Count(listings, "units", 1) == 2 and Count(listings, "deposit", 100) == 2)
    T.eq("that there may be more is counted", ledger.unplaced.noUnits, 1)

    ledger, row = World({ 503, 504 }, { 501, 502 })
    listings = ledger.items[LEGGINGS].listings
    T.check("and those the own list shows", #listings == 4 and Count(listings, "record", row) == 4 and Count(listings, "deposit", 100) == 4)
    T.eq("one may be missing still", ledger.unplaced.noUnits, 1)
    ledger, row = World({ 503, 504, 505, 506 }, { 501, 502 })
    listings = ledger.items[LEGGINGS].listings
    T.check("never more than were posted: the last is one of its own", #listings == 6 and Count(listings, "record", row) == 5)
    T.eq("all are there", ledger.unplaced.noUnits, 0)
    ledger, row = World({ 503 }, { 501, 502 }, { buyout = 99 })
    T.eq("another price is not of it", Count(ledger.items[LEGGINGS].listings, "record", row), 2)
    ledger, row = World({}, {})
    T.eq("no number at all: the one the record was made for", #ledger.items[LEGGINGS].listings, 1)
end)

T.section("an alt whose listings no record knows", function()
    local item = Item({ Owned(T0, { char = ALT, up = { [1] = 7200, [2] = 7200 },
                                    other = { Row(1), Row(2, { units = 20, buyout = 100 }) } }) })
    T.eq("listings of their own", Count(item.listings, "char", ALT), 2)
    T.check("a stack: whether its price is for one or for all is not known", ByNumber(item.listings, 2).units == 20
        and ByNumber(item.listings, 2).price == nil)
    T.eq("no end", #item.ends, 0)
end)

T.section("by number", function()
    local list = List(T0, { auction = 77, auctions = { 77 } })
    local cancel = Ended("cancel", T0 + 500, { auction = 77, fee = 1200, item = LEGGINGS })
    local item = Item({ list, cancel, Mail("cancelled", T0 + 900) })
    local e = item.ends[1]
    T.eq("one end", #item.ends, 1)
    T.check("cancelled, for a fee", e.how == "cancelled" and e.fee == 1200)
    T.check("tied for sure", e.listing == item.listings[1] and e.sure == "id" and e.auction == 77)
    T.check("both moments", e.at == T0 + 500 and e.taken == T0 + 900 and e.daysLeft == 29.5)
    T.check("the listing knows it", item.listings[1]["end"] == e and item.listings[1].state == "ended")

    item = Item({ list, cancel })
    T.check("without the mail it came back too", #item.ends == 1 and item.ends[1].how == "cancelled" and item.ends[1].taken == nil)
    T.check("one unit", item.ends[1].units == 1)

    item = Item({ list, cancel, Notice(1, T0 + 500, nil, { item = false }), Mail("cancelled", T0 + 900) })
    T.eq("the game's word without number or name: the same one", #item.ends, 1)
    T.eq("and nothing that could not be placed", Build({ Craft(LEGGINGS), list, cancel,
        Notice(1, T0 + 500, nil, { item = false }) }).unplaced.noItem, 0)

    item = Item({ list, Ended("expire", T0 + 500, { auction = 77 }), Notice(5, T0 + 501), Mail("expired", T0 + 900) })
    T.check("an event with the number, a notice without, a mail: one end", #item.ends == 1 and item.ends[1].how == "expired"
        and item.ends[1].at == T0 + 500 and item.ends[1].listing == item.listings[1])

    item = Item({ list, cancel, Mail("cancelled", T0 + 400) })
    T.eq("a mail taken before it ended is another one's", #item.ends, 2)
    item = Item({ list, cancel, Mail("expired", T0 + 900) })
    T.eq("so is one that says something else", #item.ends, 2)
    item = Item({ list, cancel, Mail("cancelled", T0 + 900, { char = ALT }) })
    T.eq("and one of another character", #item.ends, 2)

    item = Item({ list, Ended("cancel", T0 + 500) })
    T.eq("a cancel nobody knows more of ends nothing", #item.ends, 0)
end)

-- As the game does it (seen 2026-12-26): of an auction that runs out it says "expired" and, in the same
-- second, "cancelled".
T.section("cancelled is said of one that ran out, too", function()
    local list = List(T0, { auction = 77, auctions = { 77 }, duration = 1 })
    local OVER = T0 + 2 * HOUR + 1
    local function How(records)
        local item = Item(records)
        local e = item.ends[1]
        return #item.ends .. " " .. e.how .. " " .. item.lost.noFee .. " " .. tostring(e.listing == item.listings[1])
    end
    local notice, cancel = Notice(5, OVER, 77), Ended("cancel", OVER, { auction = 77 })
    T.eq("both words: it expired, no fee is missing", How({ list, notice, cancel }), "1 expired 0 true")
    T.eq("in the other order", How({ list, cancel, notice }), "1 expired 0 true")
    T.eq("with its mail", How({ list, notice, cancel, Mail("expired", OVER + 60) }), "1 expired 0 true")
    T.eq("the one word alone, when its time was over", How({ list, cancel }), "1 expired 0 true")
    T.eq("before its time: cancelled, the fee not known", How({ list, Ended("cancel", T0 + HOUR, { auction = 77 }) }), "1 cancelled 1 true")
    T.eq("asked for at the last moment: cancelled",
        How({ list, Ended("cancel", OVER - 2, { auction = 77, asked = true }) }), "1 cancelled 1 true")
    T.eq("asked for, and an expiry is told as well: cancelled",
        How({ list, Notice(5, T0 + HOUR, 77), Ended("cancel", T0 + HOUR, { auction = 77, asked = true, fee = 0 }) }), "1 cancelled 0 true")
    T.eq("asked for by an older record: it has the item",
        How({ list, Notice(5, T0 + HOUR, 77), Ended("cancel", T0 + HOUR, { auction = 77, item = LEGGINGS }) }), "1 cancelled 1 true")
    -- Asked for in the last seconds and refused: it ran out, and the fee was not taken.
    local late = Item({ list, notice, Ended("cancel", OVER, { auction = 77, asked = true, fee = 500, item = LEGGINGS }), Mail("expired", OVER + 60) })
    T.check("asked for too late: expired, without the fee",
        #late.ends == 1 and late.ends[1].how == "expired" and late.ends[1].fee == nil and late.lost.copper == 600)
    -- Only a list of his own auctions tells of it, with the time it had left.
    local owned = Owned(T0, { up = { [77] = 600 }, other = { Row(77, { left = 600 }) } })
    local seen = Item({ Craft(LEGGINGS), owned, Ended("cancel", T0 + 600, { auction = 77 }) })
    T.check("by the time an own list gives: expired", #seen.ends == 1 and seen.ends[1].how == "expired")
    seen = Item({ Craft(LEGGINGS), owned, Ended("cancel", T0 + 300, { auction = 77 }) })
    T.check("before that: cancelled", #seen.ends == 1 and seen.ends[1].how == "cancelled")
    -- The word without a known item, beside the notice with it.
    local other = Build({ Craft(LEGGINGS), list, notice, Rec("ended", OVER, { via = "cancel", auction = 555 }) }, OVER + 60)
    T.eq("no word is left over", other.unplaced.noItem, 0)
    local item = Item({ Craft(LEGGINGS), notice, cancel })
    T.check("without a record of the listing", #item.ends == 1 and item.ends[1].how == "expired")
end)

T.section("several notices of one auction", function()
    local single = List(T0, { auction = 91, auctions = { 91 } })
    local item = Item({ single, Notice(4, T0 + 100, 91), Notice(4, T0 + 200, 91), Notice(5, T0 + 300, 91) })
    T.check("a single item: one end, the first moment", #item.ends == 1 and item.ends[1].how == "sold" and item.ends[1].at == T0 + 100)

    local stack = List(T0, { units = 40, price = 50, auction = 91, auctions = { 91 } })
    local records = { stack, Notice(4, T0 + 100, 91), Notice(4, T0 + 200, 91),
                      Sold(T0 + 1000, 500, { units = 10 }), Sold(T0 + 1001, 1000, { units = 20 }) }
    item = Item(records)
    T.check("a stack: each is a part sold", #item.ends == 2 and #item.listings[1].ends == 2)
    T.eq("with its units", item.ends[1].units + item.ends[2].units, 30)
    T.check("the rest is still up", item.listings[1].state == "up" and item.listings[1]["end"] == nil)
    table.remove(records, 1)
    records[#records + 1] = Notice(5, T0 + 300, 91)
    records[#records + 1] = Mail("expired", T0 + 1002, { units = 10 })
    item = Item(records)
    T.check("the rest came back", #item.ends == 3 and item.listings[1].state == "ended"
        and item.listings[1]["end"].how == "expired" and item.listings[1]["end"].units == 10)

    item = Item({ stack, Notice(4, T0 + 100, 91), Sold(T0 + 1000, 2000, { units = 40 }) })
    T.check("all of it sold: ended", item.listings[1].state == "ended" and item.listings[1]["end"] == item.ends[1])
    item = Item({ stack, Notice(4, T0 + 100, 91), Notice(4, T0 + 200, 91),
                  Sold(T0 + 1000, 1500, { units = 30 }), Sold(T0 + 1001, 1500, { units = 30 }) })
    T.check("never more units than were put up", Count(item.ends, "units", 30) == 2 and #item.ends == 3
        and Count(item.listings[1].ends, "units", 30) == 1)
end)

T.section("sold by the list", function()
    local list = List(T0, { auction = 91, auctions = { 91 } })
    local owned = Owned(T0 + 300, { sold = { [91] = 60 } })
    local item = Item({ list, owned })
    local e = item.ends[1]
    T.check("an end without a price", #item.ends == 1 and e.how == "sold" and e.price == nil and e.at == nil and e.taken == nil)
    T.check("tied", e.listing == item.listings[1] and e.sure == "id")

    local mail = Sold(T0 + 2000, 14450, { cost = 6000, costAbout = true, from = { { craft = 3, n = 1 } }, buyers = false })
    item = Item({ list, owned, mail })
    e = item.ends[1]
    T.check("its mail joins it", #item.ends == 1 and e.price == 14450 and e.taken == T0 + 2000 and e.listing == item.listings[1])
    T.check("with all it says", e.cut == mail.cut and e.deposit == 600 and e.received == mail.received and e.cost == 6000
        and e.costAbout == true and e.from == mail.from and e.buyers == false and e.either == nil)
    T.eq("a mail of another price does not", #Item({ list, owned, Sold(T0 + 2000, 9000) }).ends, 2)
    T.eq("one without an invoice does", #Item({ list, owned, Mail("sold", T0 + 2000) }).ends, 1)
    T.eq("a notice without a number is the same sale", #Item({ list, Notice(4, T0 + 200), owned, mail }).ends, 1)

    local bids = List(T0, { bid = 5000, auction = 92, auctions = { 92 } })
    item = Item({ bids, Notice(4, T0 + 100, 92), Sold(T0 + 2000, 7000) })
    T.check("a bid between the two prices fits", #item.ends == 1 and item.ends[1].price == 7000)
    T.eq("one under the lowest does not", #Item({ bids, Notice(4, T0 + 100, 92), Sold(T0 + 2000, 4000) }).ends, 2)

    -- The mail at 14450 fits both ends, the one at 7000 only the auction with a bid.
    item = Item({ bids, list, Notice(4, T0 + 100, 92), Notice(4, T0 + 200, 91), Sold(T0 + 2000, 14450), Sold(T0 + 2001, 7000) })
    T.check("every mail finds its end", #item.ends == 2 and ByNumber(item.ends, 91).price == 14450
        and ByNumber(item.ends, 92).price == 7000)
    T.check("that a mail fitted more than one is said", ByNumber(item.ends, 91).either == true)
end)

T.section("one mail, three attachments", function()
    local function Back(time) return Mail("expired", time or T0 + 90000, { item = POTION, daysLeft = 29.25 }) end
    local stack = List(T0, { item = POTION, units = 3, auction = 77, auctions = { 77 } })
    local item = Item({ stack, Back(), Back(), Back() }, T0 + 100000, POTION)
    T.check("a listing of three: one came back", #item.ends == 1 and item.ends[1].units == 3 and item.ends[1].how == "expired")
    T.eq("no tie without a number", item.ends[1].listing, nil)
    item = Item({ stack, Ended("expire", T0 + 86400, { auction = 77 }), Back(), Back(), Back() }, T0 + 100000, POTION)
    T.check("nor a second end with one", #item.ends == 1 and item.ends[1].units == 3 and item.ends[1].listing == item.listings[1])
    T.eq("no such listing: three", #Item({ Back(), Back(), Back() }, nil, POTION).ends, 3)
    T.eq("a row of three: three", #Item({ List(T0, { item = POTION, units = 3, auctions = { 1, 2, 3 } }), Back(), Back(), Back() },
        T0 + 100000, POTION).ends, 3)
    T.eq("another moment is another mail", #Item({ stack, Back(), Back(), Back(T0 + 90001) }, T0 + 100000, POTION).ends, 2)
end)

T.section("attachments after a long history", function()
    local function Stack(time, units, id)
        return List(time, { item = POTION, several = false, posted = units, units = units, auction = id, auctions = { id } })
    end
    local function Back(units) return Mail("cancelled", T0 + 9000, { item = POTION, units = units, daysLeft = 29.25 }) end
    local function World(more)
        local records = { Stack(T0, 20, 1), Stack(T0 + 1, 20, 2), Stack(T0 + 2, 20, 3), Stack(T0 + 3, 100, 4) }
        for _, record in ipairs(more) do records[#records + 1] = record end
        return Item(records, T0 + 10000, POTION)
    end
    local item = World({ Back(20), Back(20), Back(10) })
    T.check("one attachment is no post of its own: one mail", #item.ends == 1 and item.ends[1].units == 50)
    local cancel = Ended("cancel", T0 + 8000, { auction = 4, item = POTION })
    item = World({ cancel, Back(20), Back(20), Back(10) })
    T.check("tied, with all that came back", #item.ends == 1 and item.ends[1].units == 50
        and item.ends[1].listing == ByNumber(item.listings, 4))
    item = World({ cancel, Back(20), Back(20) })
    T.check("each as large as a post, but the larger stack is known to have ended", #item.ends == 1 and item.ends[1].units == 40)
    item = World({ Back(20), Back(20) })
    T.check("nothing known to have ended: one mail is one auction, said to be open", #item.ends == 1 and item.ends[1].units == 40
        and item.ends[1].either == true)
    T.eq("a post is that of one attachment only", #World({ Back(20), Back(20), Back(20), Back(20) }).ends, 1)
    item = World({ Ended("cancel", T0 + 8000, { auction = 1 }), Ended("cancel", T0 + 8001, { auction = 2 }), cancel, Back(20), Back(20) })
    T.check("two small ones known to have ended as well: still one mail, said to be open for all three", #item.ends == 3
        and ByNumber(item.ends, 4).units == 40 and Count(item.ends, "either", true) == 3)
end)

T.section("a mail taken before the list still showed it sold", function()
    local a, b = List(T0, { auction = 1, auctions = { 1 } }), List(T0, { auction = 2, auctions = { 2 } })
    local mail, owned = Sold(T0 + 5000, 14450, { cost = 6000 }), Owned(T0 + 9000, { asked = false, sold = { [2] = 60 } })
    local item = Item({ a, b, mail, owned }, T0 + 10000)
    T.check("two sales", #item.ends == 2 and Count(item.ends, "how", "sold") == 2)
    T.check("the other one has no price yet", ByNumber(item.ends, 2).price == nil and ByNumber(item.ends, 2).cost == nil)
    item = Item({ b, mail, owned }, T0 + 10000)
    T.check("so without a record of the first", #item.ends == 2 and ByNumber(item.ends, 2).taken == nil)
    item = Item({ b, owned, Sold(T0 + 9000, 14450) }, T0 + 10000)
    T.check("taken after it: its own", #item.ends == 1 and item.ends[1].price == 14450)
end)

T.section("a mail of another price than the rows an id can be of", function()
    local function World(price)
        return Item({ List(T0, { units = 2, auction = 1, price = 100 }), List(T0 + 10, { units = 2, auction = 11, price = 100 }),
                      Owned(T0 + 100, { up = { [1] = 1, [2] = 1, [11] = 1 }, other = { Row(2, { buyout = 100 }) } }),
                      Notice(4, T0 + 200, 2), List(T0, { price = 300, auction = 30, auctions = { 30 } }), Sold(T0 + 5000, price) })
    end
    local item = World(300)
    T.check("two sales", #item.ends == 2 and ByNumber(item.ends, 2).price == nil)
    item = World(100)
    T.check("at their price it is one, still not tied", #item.ends == 1 and item.ends[1].price == 100 and item.ends[1].listing == nil)
end)

T.section("parts of a stack in one mail", function()
    local function World(units)
        return Item({ List(T0, { units = 40, price = 50, several = false, posted = 40, auction = 9, auctions = { 9 } }),
                      Notice(4, T0 + 100, 9), Notice(4, T0 + 200, 9), Notice(4, T0 + 300, 9), Sold(T0 + 5000, 50 * units, { units = units, buyers = false }) })
    end
    local item = World(40)
    T.check("three sold, two of them covered by the mail of the third", #item.ends == 3 and Count(item.ends, "covered", true) == 2
        and Count(item.ends, "units", 40) == 1 and item.listings[1].state == "ended")
    T.eq("not while units are missing", Count(World(30).ends, "covered", true), 0)
end)

T.section("returned mails after others that are done", function()
    local function Stack(time, units, id)
        return List(time, { item = POTION, several = false, posted = units, units = units, auction = id, auctions = { id } })
    end
    local function Back(time, units, kind, days)
        return Mail(kind, time, { item = POTION, units = units, daysLeft = days or 29.25 })
    end
    local function Three(ended)
        local records = {}
        for i = 1, 3 do
            records[#records + 1] = Stack(T0 + i * 10, 20, i)
            if ended then records[#records + 1] = Ended("cancel", T0 + 1000 + i * 10, { auction = i }) end
            records[#records + 1] = Back(T0 + 2000 + i, 20, "cancelled", 29 + i / 100)
        end
        records[#records + 1] = Stack(T0 + 50000, 100, 9)
        if ended then records[#records + 1] = Ended("cancel", T0 + 55000, { auction = 9 }) end
        for _ = 1, 3 do records[#records + 1] = Back(T0 + 60000, 20, "cancelled") end
        return Item(records, T0 + 70000, POTION)
    end
    local item = Three(true)
    T.check("three small ones came back long ago: one mail, tied to the large one", #item.ends == 4
        and ByNumber(item.ends, 9).units == 60 and Count(item.ends, "units", 20) == 3)
    item = Three(false)
    T.check("the same without the game's word", #item.ends == 4 and Count(item.ends, "units", 60) == 1)

    for _, kind in ipairs({ "cancelled", "expired" }) do
        for _, ended in ipairs({ true, false }) do
            local records = { Stack(T0, 100, 4), Back(T0 + 81000, 100, kind), Stack(T0 + 200000, 20, 5), Stack(T0 + 200001, 20, 6),
                              Back(T0 + 300000, 20, kind), Back(T0 + 300000, 20, kind) }
            if ended then
                table.insert(records, 2, Ended(kind == "expired" and "expire" or "cancel", T0 + 80000, { auction = 4 }))
            end
            item = Item(records, T0 + 310000, POTION)
            T.check("a large one that is back takes no later ones: " .. kind, #item.ends == 3 and Count(item.ends, "units", 20) == 2)
        end
    end
    item = Item({ Stack(T0, 40, 4), Back(T0 + 81000, 40, "expired"), Stack(T0 + 200000, 20, 5), Stack(T0 + 200001, 20, 6),
                  Back(T0 + 300000, 20, "expired"), Back(T0 + 300000, 20, "expired") }, T0 + 310000, POTION)
    T.eq("nor one of just as many", #item.ends, 3)
end)

T.section("a list that shows it sold before and after the mail", function()
    local a, b = List(T0, { auction = 1, auctions = { 1 } }), List(T0, { auction = 2, auctions = { 2 } })
    local mail = Sold(T0 + 5000, 14450, { cost = 6000 })
    local first, last = Owned(T0 + 4000, { sold = { [2] = 60 } }), Owned(T0 + 9000, { sold = { [2] = 60 } })
    local worlds = { ["both recorded"] = { a, b, first, mail, last }, ["the other not recorded"] = { b, first, mail, last },
                     ["the other known to be missing"] = { b, Rec("unlisted", T0, { item = LEGGINGS }), first, mail, last },
                     ["the lists out of order"] = { b, last, mail, first } }
    for what, records in pairs(worlds) do
        local item = Item(records, T0 + 10000)
        local shown, alone = ByNumber(item.ends, 2), nil
        for _, e in ipairs(item.ends) do if e.taken then alone = e end end
        T.check(what .. ": two sales", #item.ends == 2 and Count(item.ends, "how", "sold") == 2)
        T.check(what .. ": the one shown has no price", shown.price == nil and shown.cost == nil and shown.taken == nil)
        T.check(what .. ": the mail stands alone", alone ~= shown and alone.price == 14450 and alone.listing == nil)
        T.check(what .. ": whose the mail is stays open, not which auction was shown", shown.either and alone.either
            and shown.sure == "id" and shown.listing == ByNumber(item.listings, 2) and not alone.sure)
        T.check(what .. ": the auction shown sold has ended all the same", ByNumber(item.listings, 2)["end"] == shown)
        if ByNumber(item.listings, 1) then
            T.check("the other one, not in the last list, is over without an end", ByNumber(item.listings, 1).ends == nil
                and ByNumber(item.listings, 1).state == "over")
        end
    end

    local item = Item({ a, b, first, mail, Owned(T0 + 9000, { sold = { [1] = 5 } }) }, T0 + 10000)
    local joined, other = ByNumber(item.ends, 2), ByNumber(item.ends, 1)
    T.check("another one shown sold only after it: the mail joins the first", #item.ends == 2 and joined.price == 14450)
    T.check("but it could be the other's", joined.either and joined.sure == "id" and other.either and other.sure == "id")

    item = Item({ a, b, first, mail, Owned(T0 + 9000, { sold = { [1] = 5, [2] = 60 } }) }, T0 + 10000)
    T.check("both still shown: three sales, no mail proven", #item.ends == 3 and Count(item.ends, "either", true) == 3
        and Count(item.ends, "sure", "id") == 2)

    item = Item({ a, b, Notice(4, T0 + 100, 1), first, mail, last }, T0 + 10000)
    joined, other = ByNumber(item.ends, 1), ByNumber(item.ends, 2)
    T.check("the other one with a notice of its own: the mail joins it", #item.ends == 2 and joined.price == 14450 and other.price == nil)
    T.check("both auctions are proven, whose the mail is not", joined.sure == "id" and other.sure == "id"
        and joined.at == T0 + 100 and joined.either and other.either)

    item = Item({ b, last, Sold(T0 + 9500, 14450) }, T0 + 10000)
    T.check("nothing else it could be: proven", #item.ends == 1 and item.ends[1].sure == "id" and item.ends[1].either == nil)
    item = Item({ b, Sold(T0 + 5000, 9000), last }, T0 + 10000)
    T.check("a mail its price speaks against leaves it alone", ByNumber(item.ends, 2).sure == "id" and Count(item.ends, "either", true) == 0)
end)

T.section("rows of two bids an id can be of", function()
    local function World(price)
        return Item({ List(T0, { units = 2, auction = 1, price = 100, bid = 50 }), List(T0 + 10, { units = 2, auction = 11, price = 100, bid = 90 }),
                      Owned(T0 + 100, { up = { [1] = 1, [2] = 1, [11] = 1 }, other = { Row(2, { buyout = 100 }) } }),
                      Notice(4, T0 + 200, 2), Sold(T0 + 5000, price) }, T0 + 10000)
    end
    T.check("from the lower bid on it is one sale", #World(60).ends == 1 and World(60).ends[1].price == 60)
    T.eq("under it not", #World(40).ends, 2)
    T.eq("nor over the buyout", #World(110).ends, 2)
end)

T.section("not read yet", function()
    local function State(age, records)
        records = records or {}
        table.insert(records, 1, List(T0, { auction = 5, auctions = { 5 } }))
        return Item(records, T0 + age).listings[1].state
    end
    T.eq("30 hours old, for 24", State(30 * HOUR), "over")
    T.eq("3 hours old", State(3 * HOUR), "up")
    T.eq("for 2 hours, 3 old", Item({ List(T0, { duration = 1 }) }, T0 + 3 * HOUR).listings[1].state, "over")
    T.eq("for 8 hours, 7 old", Item({ List(T0, { duration = 2 }) }, T0 + 7 * HOUR).listings[1].state, "up")
    T.eq("seen up in the newest list", State(25 * HOUR, { Owned(T0 + 24.5 * HOUR, { up = { [5] = HOUR } }) }), "up")
    T.eq("but its time is over since", State(26 * HOUR, { Owned(T0 + 24.5 * HOUR, { up = { [5] = HOUR } }) }), "over")
    T.eq("not in a complete list any more", State(3 * HOUR, { Owned(T0 + 2 * HOUR) }), "over")
    T.eq("a list nobody knows the question of proves nothing", State(3 * HOUR, { Owned(T0 + 2 * HOUR, { asked = false }) }), "up")
    T.eq("nor one with unread rows", State(3 * HOUR, { Owned(T0 + 2 * HOUR, { unread = 1 }) }), "up")
    T.eq("nor one asked for before it was posted", State(3 * HOUR, { Owned(T0 + 5, { asked = T0 - 5 }) }), "up")
    T.eq("nor one of another character", State(3 * HOUR, { Owned(T0 + 2 * HOUR, { char = ALT }) }), "up")
end)

T.section("holes", function()
    local records = {
        Craft(LEGGINGS), List(T0, { name = "Wild Leather Leggings" }),
        List(T0, { units = false }),
        Sold(T0 + 10, 14450, { item = false, name = "Wild Leather Leggings" }),
        Mail("sold", T0 + 20),
        Ended("expire", T0 + 30),
        Sold(T0 + 40, 14450, { house = false }),
        Sold(T0 + 50, 14450, { daysLeft = false }),
        Sold(T0 + 60, 14450, { item = false, name = "Nobody knows it" }),
    }
    for _, record in ipairs(records) do
        for key, value in pairs(record) do if value == false then record[key] = nil end end
    end
    local ledger = Build(records)
    local item = ledger.items[LEGGINGS]
    T.eq("without an auction house", ledger.unplaced.noHouse, 1)
    T.eq("without an item: the end and the unknown name", ledger.unplaced.noItem, 2)
    T.eq("a mail without a date", ledger.unplaced.noDate, 1)
    T.eq("the sales count all the same", Count(item.ends, "how", "sold"), 3)
    T.check("units not known: one listing", #item.listings == 2 and item.listings[2].units == nil and item.listings[2].deposit == nil)
    T.eq("the name", item.name, "Wild Leather Leggings")
    T.eq("since its first record", item.since, T0)
    T.check("records and the oldest", ledger.records == #records and ledger.oldest == T0)
    T.eq("two items of one name: neither", Build({ Craft(HAT), List(T0, { name = "Hat", item = HAT }),
        List(T0, { name = "Hat" }), Sold(T0, 5, { item = false, name = "Hat" }) }).unplaced.noItem, 1)

    -- Every field of every kind, one at a time, gone or of a wrong kind.
    local whole = { Craft(LEGGINGS), List(T0, { auction = 1, auctions = { 1, 2 }, units = 2, name = "a" }),
        List(T0, { auction = 3, units = 9, bid = 5 }), Notice(4, T0 + 5, 1, { name = "a" }), Notice(5, T0 + 6), Ended("cancel", T0 + 5, { auction = 3, fee = 3 }),
        Owned(T0 + 9, { up = { [2] = 5 }, sold = { [1] = false }, other = { Row(8), Row(9, { units = 5 }) } }),
        Sold(T0 + 90, 14450, { name = "a" }), Mail("expired", T0 + 90), Mail("cancelled", T0 + 91), Rec("buy", T0, { item = HAT }),
        List(T0, { several = true, posted = 4, units = 2, auctions = { 20, 21 } }), List(T0, { several = false, posted = 7, units = 7 }),
        Rec("unlisted", T0, { why = "unread" }), Rec("something new", T0) }
    local broken = {}
    for i, record in ipairs(whole) do
        for key in pairs(record) do
            for _, bad in ipairs({ "nil", "x", -1, 0, 0.5, 0 / 0, math.huge, 1e9, 1e300, true, {}, { "x", { "x" }, false } }) do
                local world = Copy(whole)
                if bad == "nil" then world[i][key] = nil else world[i][key] = bad end
                local ok, err = pcall(L.Build, world, { house = HOUSE, now = T0 + HOUR })
                if not ok then broken[#broken + 1] = i .. "." .. key .. "=" .. tostring(bad) .. ": " .. tostring(err) end
            end
        end
    end
    T.check("no damaged field raises", #broken == 0, broken[1])
    T.check("nor records that are none, nor an empty history", pcall(L.Build, { 5, "x", false, {}, { kind = 3 } }, { house = HOUSE, now = T0 })
        and #L.Build({}, { house = HOUSE, now = T0 }).ids == 0 and #L.Build({}, {}).ids == 0)
end)

T.section("only crafted and put up", function()
    local ledger = Build({ Craft(HAT), List(T0, { item = POTION }), Rec("buy", T0, { item = 4304, units = 5, paid = 100 }),
                           Craft(LEGGINGS), Sold(T0 + 5, 100) })
    T.check("one in the list: the one crafted and sold", #ledger.ids == 1 and ledger.ids[1] == LEGGINGS)
    T.check("nothing of the others", ledger.items[HAT] == nil and ledger.items[POTION] == nil and ledger.items[4304] == nil)
    T.check("its crafts, and room for the purchases", #ledger.items[LEGGINGS].crafts == 1 and #ledger.items[LEGGINGS].buys == 0)
end)

T.section("another auction house", function()
    local other = List(T0, { house = "eu-pvp Alliance", auction = 9 })
    local ledger = Build({ Craft(LEGGINGS), List(T0), other, Sold(T0 + 5, 14450, { house = "eu-pvp Alliance" }) })
    T.check("not in this ledger", #ledger.items[LEGGINGS].listings == 1 and #ledger.items[LEGGINGS].ends == 0)
    T.eq("and not one that could not be placed", ledger.unplaced.noHouse, 0)
end)

-- Random trade with everything heard, some of it more than once: each auction has one end,
-- each mail and each word is in one end, and no listing sold more than it had.
T.section("everything once", function()
    math.randomseed(7)
    local wrong, joined = {}, 0
    for world = 1, 300 do
        local records, id, ended, want = { Craft(LEGGINGS) }, 0, {}, 0
        local listed = 0
        for _ = 1, math.random(1, 6) do
            local at, n, price = T0 + math.random(0, 50) * 60, math.random(1, 4), 1000 * math.random(3, 5)
            local ids = {}
            for i = 1, n do
                id = id + 1
                ids[i] = id
                listed = listed + 1
                local over = at + math.random(1, 20) * 100
                local how = math.random(4)
                if how < 4 then
                    want = want + 1
                    local kind = ({ "sold", "expired", "cancelled" })[how]
                    if how == 1 and math.random(2) == 1 then
                        ended[#ended + 1] = Owned(over, { asked = false, sold = { [id] = 5 } })
                    else
                        ended[#ended + 1] = how == 3 and Ended("cancel", over, { auction = id }) or Notice(how == 1 and 4 or 5, over, id)
                    end
                    if how == 2 then ended[#ended + 1] = Ended("expire", over + 1, { auction = id }) end
                    if math.random(3) > 1 then
                        joined = joined + 1
                        local taken = over + math.random(1, 9000)
                        ended[#ended + 1] = how == 1 and Sold(taken, price) or Mail(kind, taken, { daysLeft = 29 + math.random() })
                    end
                end
            end
            records[#records + 1] = List(at, { units = n, price = price, auction = ids[1], auctions = ids })
        end
        for _, record in ipairs(ended) do records[#records + 1] = record end
        local item = Build(records, T0 + HOUR).items[LEGGINGS]
        local has, twice = {}, false
        for _, e in ipairs(item.ends) do
            for _, record in ipairs(e.records) do
                twice = twice or has[record] and record.kind ~= "owned"
                has[record] = true
            end
        end
        local all = true
        for _, record in ipairs(ended) do all = all and has[record] end
        if #item.ends ~= want or #item.listings ~= listed or twice or not all then
            wrong[#wrong + 1] = world .. ": " .. #item.ends .. " ends for " .. want
        end
    end
    T.check("300 worlds, " .. joined .. " mails", #wrong == 0, wrong[1])
end)

-- Returned stacks: every order in which the mails are taken, and in which records stand.
local function Stack(time, units, id)
    return List(time, { item = POTION, several = false, posted = units, units = units, auction = id, auctions = { id } })
end
-- mails = { { attachments, each of so many, daysLeft }, ... }; gap: seconds between two of them.
local function Taken(records, kind, mails, order, gap)
    local all = {}
    for _, record in ipairs(records) do all[#all + 1] = record end
    for place, i in ipairs(order) do
        for _ = 1, mails[i][1] do
            all[#all + 1] = Mail(kind, T0 + 90000 + place * gap, { item = POTION, units = mails[i][2], daysLeft = mails[i][3] })
        end
    end
    return Item(all, T0 + 100000, POTION)
end

T.section("returned mails in every order", function()
    for via, kind in pairs({ cancel = "cancelled", expire = "expired" }) do
        for _, gap in ipairs({ 0, 1, 5 }) do
            for _, order in ipairs({ { 1, 2 }, { 2, 1 } }) do
                local what = kind .. ", " .. order[1] .. " first, " .. gap .. " s apart"
                local item = Taken({ Stack(T0, 100, 1), Stack(T0 + 10, 40, 2), Ended(via, T0 + 1000, { auction = 1 }),
                                     Ended(via, T0 + 1010, { auction = 2 }) }, kind, { { 5, 20, 29.01 }, { 2, 20, 29.02 } }, order, gap)
                T.check("100 and 40 back whole: " .. what, #item.ends == 2 and ByNumber(item.ends, 1).units == 100
                    and ByNumber(item.ends, 2).units == 40 and Count(item.ends, "either", true) == 0)

                for _, ended in ipairs({ true, false }) do
                    local records = { Stack(T0, 100, 4), Stack(T0 + 1, 20, 5), Stack(T0 + 2, 20, 6) }
                    if ended then records[4] = Ended(via, T0 + 80000, { auction = 4 }) end
                    item = Taken(records, kind, { { 1, 100, 29.1 }, { 2, 20, 29.2 } }, order, gap)
                    T.check("100 and a pair of 20: " .. what .. (ended and ", known" or ""), #item.ends == 3
                        and Count(item.ends, "units", 100) == 1 and Count(item.ends, "units", 20) == 2
                        and (not ended or ByNumber(item.ends, 4).units == 100))
                end
            end
            for _, order in ipairs({ { 1, 2, 3, 4 }, { 4, 1, 2, 3 }, { 1, 4, 3, 2 } }) do
                for _, ended in ipairs({ true, false }) do
                    local records = {}
                    for i, size in ipairs({ 20, 20, 20, 100 }) do
                        records[#records + 1] = Stack(T0 + i, size, i)
                        if ended then records[#records + 1] = Ended(via, T0 + 1000 + i, { auction = i }) end
                    end
                    local item = Taken(records, kind, { { 1, 20, 29.01 }, { 1, 20, 29.02 }, { 1, 20, 29.03 }, { 3, 20, 29.9 } }, order, gap)
                    T.check("three of 20 and 60 of 100: " .. kind .. ", " .. table.concat(order) .. ", " .. gap .. (ended and ", known" or ""),
                        #item.ends == 4 and Count(item.ends, "units", 20) == 3 and Count(item.ends, "units", 60) == 1
                        and (not ended or ByNumber(item.ends, 4).units == 60))
                end
            end
        end
    end
end)

T.section("mails that could change places", function()
    local item = Item({ List(T0, { units = 2, auction = 1, price = 100, bid = 50 }), List(T0 + 10, { units = 2, auction = 11, price = 100, bid = 50 }),
                        Owned(T0 + 100, { up = { [1] = 1, [2] = 1, [11] = 1, [12] = 1 }, other = { Row(2, { buyout = 100 }), Row(12, { buyout = 100 }) } }),
                        Notice(4, T0 + 200, 2), Notice(4, T0 + 300, 12), Sold(T0 + 5000, 60), Sold(T0 + 5001, 90) }, T0 + 10000)
    T.check("two sales of rows not known: either could have either's", #item.ends == 2 and Count(item.ends, "either", true) == 2
        and Count(item.ends, "taken", nil) == 0)

    local function Two(first, second, cancelled)
        return Item({ Stack(T0, 100, 8), Stack(T0 + 1, 100, 9), Ended("cancel", T0 + 100, { auction = 8 }),
                      Ended("cancel", cancelled, { auction = 9 }), Mail("cancelled", T0 + 300, { item = POTION, units = first, daysLeft = 29.9 }),
                      Mail("cancelled", T0 + 301, { item = POTION, units = second, daysLeft = 29.8 }) }, T0 + 9000, POTION)
    end
    item = Two(20, 60, T0 + 200)
    T.check("two returns: the same, both auctions proven", #item.ends == 2 and Count(item.ends, "either", true) == 2
        and Count(item.ends, "sure", "id") == 2 and Count(item.ends, "units", 20) == 1 and Count(item.ends, "units", 60) == 1)
    item = Two(20, 60, T0 + 301)
    T.check("one taken before the other ended: only one way", ByNumber(item.ends, 8).units == 20 and ByNumber(item.ends, 9).units == 60
        and Count(item.ends, "either", true) == 0)
    item = Item({ Stack(T0, 100, 8), Stack(T0 + 1, 100, 9), Ended("cancel", T0 + 100, { auction = 8 }), Ended("cancel", T0 + 200, { auction = 9 }),
                  Mail("cancelled", T0 + 300, { item = POTION, units = 20 }) }, T0 + 9000, POTION)
    T.check("one mail for two: open for the one without as well", #item.ends == 2 and Count(item.ends, "either", true) == 2)
end)

T.section("over the step limit", function()
    local records = {}
    for i, size in ipairs({ 20, 20, 100 }) do records[i] = Stack(T0 + i, size, i) end
    for _ = 1, 2 do records[#records + 1] = Mail("expired", T0 + 90000, { item = POTION, units = 20 }) end
    records[#records + 1] = Mail("expired", T0 + 90001, { item = POTION, units = 100, daysLeft = 29.1 })
    records[#records + 1] = Craft(POTION)
    local item = L.Build(records, { house = HOUSE, now = T0 + 100000, steps = 0 }).items[POTION]
    T.check("the attachments of one mail are one auction, said to be open", #item.ends == 2 and Count(item.ends, "units", 40) == 1
        and Count(item.ends, "units", 100) == 1 and item.ends[1].either == true)

    -- The mail of 15 fits only the stack of 20, which the mail of 20 has to leave for that of 30.
    records = { Craft(POTION), Stack(T0, 20, 1), Ended("expire", T0 + 100, { auction = 1, item = POTION }), Stack(T0 + 1, 30, 2),
                Ended("expire", T0 + 50000, { auction = 2, item = POTION }), Mail("expired", T0 + 200, { item = POTION, units = 15 }),
                Mail("expired", T0 + 60000, { item = POTION, units = 20, daysLeft = 29.1 }) }
    item = L.Build(records, { house = HOUSE, now = T0 + 100000 }).items[POTION]
    T.check("inside the limit: only one way, both proven", #item.ends == 2 and ByNumber(item.ends, 1).units == 15
        and ByNumber(item.ends, 2).units == 20 and Count(item.ends, "either", true) == 0)
    item = L.Build(records, { house = HOUSE, now = T0 + 100000, steps = 0 }).items[POTION]
    T.eq("over it: nothing reads as proven", Count(item.ends, "either", true), #item.ends)
    -- Sales that only fit when others move on.
    records = { Craft(LEGGINGS) }
    for i = 1, 4 do
        records[#records + 1] = List(T0, { price = 100 * i, bid = 100, auction = i, auctions = { i } })
        records[#records + 1] = Notice(4, T0 + 100 + i, i)
        records[#records + 1] = Sold(T0 + 1000 + i, 100 * i)
    end
    item = L.Build(records, { house = HOUSE, now = T0 + 100000 }).items[LEGGINGS]
    T.check("sales inside the limit: every mail has its end", #item.ends == 4 and Count(item.ends, "taken", nil) == 0)
    item = L.Build(records, { house = HOUSE, now = T0 + 100000, steps = 0 }).items[LEGGINGS]
    T.check("over it as well; only the dearest, which fits no other, is proven", #item.ends == 4
        and Count(item.ends, "either", true) == 3 and not ByNumber(item.ends, 4).either)
end)

-- A returned mail names no auction: one on an end the game gave a number can as well be that of an
-- auction it told nothing of, as one that ran out while the player was away.
T.section("a returned mail that a listing without an end could have sent", function()
    local function Two(first, second, mail, more)
        local records = { Stack(T0, first, 1), Stack(T0 + 1, second, 2), Ended("expire", T0 + 1000, { auction = 1, item = POTION }),
                          Mail("expired", T0 + 90000, { item = POTION, units = mail }) }
        for _, record in ipairs(more or {}) do records[#records + 1] = record end
        return Item(records, T0 + 100000, POTION)
    end
    for _, sizes in ipairs({ { 20, 20, 20 }, { 100, 10, 10 }, { 10, 100, 10 } }) do
        local item = Two(sizes[1], sizes[2], sizes[3])
        local e, what = item.ends[1], sizes[1] .. " known, " .. sizes[2] .. " not, " .. sizes[3] .. " back: "
        T.check(what .. "one end, the auction proven", #item.ends == 1 and e.auction == 1 and e.sure == "id" and e.units == sizes[3])
        T.eq(what .. "whose the mail is stays open", e.either, true)
    end
    T.eq("one too small for it could not", Two(100, 10, 20).ends[1].either, nil)
    T.eq("nor one put up after the mail was taken", Item({ Stack(T0, 20, 1), Ended("expire", T0 + 1000, { auction = 1, item = POTION }),
        Mail("expired", T0 + 90000, { item = POTION, units = 20 }), Stack(T0 + 95000, 20, 2) }, T0 + 100000, POTION).ends[1].either, nil)
    T.eq("nor one a list shows up after it", Two(20, 20, 20, { Rec("owned", T0 + 91000, { asked = T0 + 91000, up = { [2] = 60 },
        sold = {}, other = {} }) }).ends[1].either, nil)
    local item = Two(20, 20, 20, { Ended("expire", T0 + 1001, { auction = 2, item = POTION }), Mail("expired", T0 + 90001, { item = POTION, units = 20, daysLeft = 29.1 }) })
    T.check("over another end of the other one as well", #item.ends == 2 and Count(item.ends, "either", true) == 2)
    -- 1 can only have the first mail or none; the second is of 2 or 3, and the first could be 2's.
    item = Item({ Stack(T0, 20, 1), Stack(T0 + 1, 20, 2), Stack(T0 + 2, 60, 3), Ended("expire", T0 + 1000, { auction = 1, item = POTION }),
                  Mail("expired", T0 + 90000, { item = POTION, units = 20 }), Mail("expired", T0 + 900, { item = POTION, units = 20, daysLeft = 29.1 }) },
                T0 + 100000, POTION)
    T.check("also when another mail must move on for it", ByNumber(item.ends, 1).taken == T0 + 90000 and ByNumber(item.ends, 1).either == true)

    local a, b = List(T0, { auction = 1, auctions = { 1 } }), List(T0 + 1, { auction = 2, auctions = { 2 } })
    local over, mail = Notice(5, T0 + 1000, 1), Mail("expired", T0 + 90000)
    item = Item({ a, b, over, mail }, T0 + 100000)
    T.check("single items: one end, the auction proven", #item.ends == 1 and item.ends[1].sure == "id" and item.ends[1].taken == T0 + 90000)
    T.eq("single items: whose the mail is stays open", item.ends[1].either, true)
    T.eq("single items: nothing else it could be", Item({ a, over, mail }, T0 + 100000).ends[1].either, nil)
    T.eq("single items: the other one is known to have sold", Item({ a, b, over, mail, Notice(4, T0 + 1000, 2) }, T0 + 100000).ends[1].either
        or ByNumber(Item({ a, b, over, mail, Notice(4, T0 + 1000, 2) }, T0 + 100000).ends, 1).either, nil)
    item = Item({ a, b, Notice(5, T0 + 1000, 1), Mail("expired", T0 + 500), mail }, T0 + 100000)
    T.check("single items: a mail of before it ended has no other place than the other one", #item.ends == 2
        and ByNumber(item.ends, 1).taken == T0 + 90000)
end)

-- Every shape in one step, in time and inside the step limit. They take a few tenths of a second at
-- most, and took up to a minute without a bound; the limit leaves room for a machine under load.
local IN_TIME = 8
T.section("many mails of one item", function()
    local function World(name, count, fn)
        local records = { Craft(POTION) }
        for i = 1, count do
            for _, record in ipairs({ fn(i) }) do records[#records + 1] = record end
        end
        local run = L.Open(records, { house = HOUSE, now = T0 + 9000000 })
        local before = os.clock()
        L.Step(run)
        local took = os.clock() - before
        T.check(name .. " (" .. #records .. " records): " .. "in time", took < IN_TIME, string.format("%.1f s", took))
        return L.Close(run).items[POTION]
    end
    local function Back(time, units, days) return Mail("expired", time, { item = POTION, units = units, daysLeft = days or 29 }) end
    local function One(time, id) return List(time, { item = POTION, several = true, posted = 1, auction = id, auctions = { id } }) end
    local function Sale(time, units, price) return Sold(time, price, { item = POTION, units = units }) end

    local item = World("400 stacks, 800 mails", 400, function(i)
        return Stack(T0 + i, 20, i), Back(T0 + 90000 + i, 20), Back(T0 + 95000 + i, 20)
    end)
    T.eq("each mail one auction", #item.ends, 800)
    item = World("400 mails, every other stack recorded", 400, function(i)
        return Back(T0 + 90000 + i * 3600, 20), i % 2 == 0 and Stack(T0 + i * 3600, 20, i) or nil
    end)
    T.eq("each mail one auction", #item.ends, 400)
    item = World("800 mails, the first 200 stacks missing", 800, function(i)
        return Back(T0 + 90000 + i * 3600, 20), i > 200 and Stack(T0 + i * 3600, 20, i) or nil
    end)
    T.eq("each mail one auction", #item.ends, 800)
    item = World("800 single items, half of them known to have ended", 800, function(i)
        return One(T0 + i * 3600, i), Back(T0 + 90000 + i * 3600, 1),
            i % 2 == 0 and Ended("expire", T0 + 86400 + i * 3600, { auction = i, item = POTION }) or nil
    end)
    T.check("each mail one auction, each known end with one", #item.ends == 800 and Count(item.ends, "taken", nil) == 0
        and Count(item.ends, "sure", "id") == 400)
    World("9000 listings, nothing known of their ends", 9000, function(i) return One(T0 + i, i) end)
    World("9000 listings, nothing known but of one", 9000, function(i)
        return One(T0 + i, i), i == 1 and Notice(4, T0 + 10000, i, { item = POTION }) or nil, i == 1 and Sale(T0 + 90000, 1, 14450) or nil
    end)
    World("4000 listings, 2000 of them with words and no number", 4000, function(i)
        return One(T0 + i, i), i % 2 == 0 and Notice(5, T0 + 10000 + i, nil, { item = POTION }) or nil
    end)
    item = World("800 sales, twice the mails", 800, function(i)
        return One(T0 + i, i), Notice(4, T0 + 10000 + i, i, { item = POTION }), Sale(T0 + 90000 + i, 1, 14450), Sale(T0 + 90000 + i, 1, 14450)
    end)
    T.check("each mail one sale", #item.ends == 1600 and Count(item.ends, "sure", "id") == 800 and Count(item.ends, "either", true) == 1600)
    item = World("3000 sales, each at its own price", 3000, function(i)
        local list = One(T0 + i, i)
        list.price = i
        return list, Notice(4, T0 + 10000 + i, i, { item = POTION }), Sale(T0 + 90000 - i, 1, i)
    end)
    T.check("each proven", #item.ends == 3000 and Count(item.ends, "either", true) == 0 and ByNumber(item.ends, 77).price == 77)
    item = World("3000 returns, each as large as only its own stack", 3000, function(i)
        return Stack(T0 + i * 10, i, i), Ended("expire", T0 + i * 10 + 5, { auction = i, item = POTION }), Back(T0 + i * 10 + 7, i)
    end)
    T.check("each proven", #item.ends == 3000 and Count(item.ends, "either", true) == 0 and ByNumber(item.ends, 77).units == 77)
    item = World("3300 mails of two attachments, stacks of one", 3300, function(i)
        return Stack(T0 + i, 10, i), Back(T0 + 90000 + i, 10), Back(T0 + 90000 + i, 10)
    end)
    T.check("too many ways: each mail one auction, said to be open", #item.ends == 3300 and Count(item.ends, "either", true) == 3300)
    item = World("9990 attachments nothing tells apart", 9990, function(i)
        return Back(T0 + 90000, i % 7 + 1), i <= 5 and Stack(T0, i == 1 and 1000000 or 10, i) or nil
    end)
    T.check("one auction, said to be open", #item.ends == 1 and item.ends[1].either == true)
end)

T.section("random returned stacks in every order", function()
    local SEED, WORLDS = 20251225, 300
    math.randomseed(SEED)
    local wrong, moved = {}, {}
    local function Figures(item)
        local lines = {}
        for _, e in ipairs(item.ends) do
            lines[#lines + 1] = table.concat({ e.how, tostring(e.auction), tostring(e.units), tostring(e.taken), tostring(e.daysLeft),
                tostring(e.sure), tostring(e.either), tostring(e.listing and e.listing.auction) }, " ")
        end
        for _, listing in ipairs(item.listings) do lines[#lines + 1] = tostring(listing.auction) .. " " .. listing.state end
        return table.concat(lines, "\n")
    end
    for world = 1, WORLDS do
        local known, count = world % 2 == 0, math.random(2, 5)
        local via, kind = "cancel", "cancelled"
        if math.random(2) == 1 then via, kind = "expire", "expired" end
        local records, mails, up, down = {}, {}, {}, {}
        for i = 1, count do
            local size = 20 * math.random(5)
            local left = math.random(3) == 1 and 20 * math.random(size / 20) or size
            records[#records + 1] = Stack(T0 + i * 10, size, i)
            if known then records[#records + 1] = Ended(via, T0 + 1000 + i * 10, { auction = i }) end
            mails[i] = { left / 20, 20, 29 + i / 100 }
            up[i], down[count + 1 - i] = i, i
        end
        for name, order in pairs({ oldest = up, newest = down }) do
            for _, gap in ipairs({ 0, 5 }) do
                local item = Taken(records, kind, mails, order, gap)
                local good = #item.ends == count
                for _, e in ipairs(item.ends) do
                    good = good and (e.either or not e.auction or e.units == mails[e.auction][1] * 20)
                end
                if not good then wrong[#wrong + 1] = "world " .. world .. ", " .. name .. " first, " .. gap .. " s: " .. #item.ends .. " ends for " .. count end
            end
        end
        -- The very same records, in another order.
        local all = { Craft(POTION) }
        for _, record in ipairs(records) do all[#all + 1] = record end
        for i, mail in ipairs(mails) do
            for _ = 1, mail[1] do all[#all + 1] = Mail(kind, T0 + 90000 + i % 2, { item = POTION, units = 20, daysLeft = mail[3] }) end
        end
        local first = Figures(Build(all, T0 + 100000).items[POTION])
        for _ = 1, 3 do
            for i = #all, 2, -1 do
                local j = math.random(i)
                all[i], all[j] = all[j], all[i]
            end
            if Figures(Build(all, T0 + 100000).items[POTION]) ~= first then moved[#moved + 1] = "world " .. world end
        end
    end
    local what = "seed " .. SEED .. ", " .. WORLDS .. " worlds: "
    T.check(what .. "as many ends as auctions, each with its units or said to be open", #wrong == 0, #wrong .. ", first " .. tostring(wrong[1]))
    T.check(what .. "the order of the records changes nothing", #moved == 0, #moved .. ", first " .. tostring(moved[1]))
end)

T.section("the order of the own lists", function()
    local early = Owned(T0 + 100, { up = { [77] = 5000 }, other = { Row(77, { buyout = 14000 }) } })
    local late = Owned(T0 + 900, { up = { [77] = 4000 }, other = { Row(77, { buyout = 15000 }) } })
    local one, other = Item({ early, late }), Item({ late, early })
    T.eq("one auction", #one.listings, 1)
    T.eq("as the first list had it", one.listings[1].price, 14000)
    T.check("also when the later one is saved first", Same(one.listings, other.listings))
end)

---------------------------------------------------------------------------
-- Ends without a number (LedgerTies.lua)
---------------------------------------------------------------------------
local LIFE, DELAY = 30 * 24 * HOUR, HOUR
-- The item with everything known: since when all is recorded, and what a mail tells of its moment.
-- without = names of those not known.
local function Facts(records, now, without, more)
    local opts = { since = { [KAL] = T0 - 10 * 24 * HOUR, [ALT] = T0 - 10 * 24 * HOUR }, mailLife = LIFE, moneyDelay = DELAY }
    for _, name in ipairs(without or {}) do opts[name] = nil end
    for name, value in pairs(more or {}) do opts[name] = value end
    local all = { Craft(LEGGINGS, T0 - 11 * 24 * HOUR) }
    for _, record in ipairs(records) do all[#all + 1] = record end
    return Build(all, now or T0 + 48 * HOUR, opts).items[LEGGINGS]
end
-- The days a mail has left when it is taken `after` seconds after it was sent.
local function Left(after) return (LIFE - after) / (24 * HOUR) end
local function Prices(item)
    if not item.backPrices then return "nil" end
    local list = {}
    for i, entry in ipairs(item.backPrices) do list[i] = entry[1] .. "x" .. entry[2] end
    return table.concat(list, " ")
end
local function Back(item) return Count(item.ends, "how", "expired") + Count(item.ends, "how", "cancelled") end
-- What the item tells, without what a number alone gives.
local function Told(item)
    return table.concat({ Prices(item), item.lost.copper, item.lost.unknown, item.lost.noFee, #item.listings, #item.ends, Back(item) }, "|")
end

-- The mail of goods that stack comes with all its days left whenever it is looked at (seen
-- 2026-12-26: four sales, 30 days to the last digit): it tells no moment.
T.section("a mail with all its days left tells no moment", function()
    -- Two listings, the second one up when the mail is taken.
    local function World(days)
        return Facts({ List(T0, { duration = 1 }), List(T0 + 19 * HOUR, { duration = 1, deposit = 700 }),
            Sold(T0 + 20 * HOUR, 14450, { daysLeft = days, deposit = 700 }) }).ends[1]
    end
    local e = World(Left(60))
    T.check("one that tells it: the listing up then", e.listing and e.listing.at == T0 + 19 * HOUR and e.sure == "facts")
    T.eq("all days left: which one is not known", World(LIFE / (24 * HOUR)).listing, nil)
end)

-- The days left are those of when the inbox was asked for: a mail taken from a mailbox that stood
-- open looks as if it was sent later than it was.
T.section("a mail taken from a mailbox open for long", function()
    local function World(waited, gap)
        local looked = T0 + 2 * HOUR + 200
        return Facts({ List(T0, { duration = 1, price = 10000, deposit = 100 }),
            List(T0 + 2 * HOUR + gap, { duration = 1, price = 9000, deposit = 700 }),
            Mail("expired", looked + waited, { daysLeft = Left(190) }) }, T0 + 5 * HOUR).ends[1]
    end
    local e = World(1200, 300)
    T.check("two can be its own: neither is told", e.listing == nil and not (e.known and e.known.price))
    e = World(0, 300)
    T.check("the later one was not up yet", e.listing and e.listing.price == 10000)
    local late = Facts({ List(T0, { duration = 1, price = 10000 }), List(T0 + 10 * HOUR, { duration = 1, price = 9000 }),
        Mail("expired", T0 + 12 * HOUR + 100, { daysLeft = Left(90) }) }, T0 + 13 * HOUR).ends[1]
    T.check("nobody waits for hours: the later one", late.listing and late.listing.price == 9000)
end)

T.section("the two timings of the mail, as the game has them", function()
    local bare = {}
    assert(loadfile("Core/Constants.lua"))("LazyProf", bare)
    T.eq("a mail lives 30 days", bare.Constants.HISTORY_MAIL_LIFE, 30 * 24 * HOUR)
    T.eq("a sale's is dated at the sale", bare.Constants.HISTORY_MONEY_DELAY, 0)
end)

T.section("a row of five at one price", function()
    local records = {
        List(T0, { units = 5, posted = 5, several = true, deposit = 3000 }),
        Ended("cancel", T0 + HOUR, { item = LEGGINGS, fee = 0 }),
        Sold(T0 + 5 * HOUR, 14450, { daysLeft = Left(HOUR) }), Sold(T0 + 6 * HOUR, 14450, { daysLeft = Left(HOUR) }),
        Mail("cancelled", T0 + 2 * HOUR, { daysLeft = Left(HOUR) }),
        Mail("expired", T0 + 25 * HOUR, { daysLeft = Left(HOUR) }), Mail("expired", T0 + 25 * HOUR, { daysLeft = Left(HOUR) }),
    }
    local item = Facts(records)
    T.eq("five ends", #item.ends, 5)
    for _, e in ipairs(item.ends) do
        T.check("a " .. e.how .. " one has its price", e.listing and e.listing.price == 14450 and e.sure == "facts")
    end
    T.eq("every auction has ended", Count(item.listings, "state", "ended"), 5)
    local used = {}
    for _, e in ipairs(item.ends) do used[e.listing] = true end
    local n = 0
    for _ in pairs(used) do n = n + 1 end
    T.eq("each end one of its own", n, 5)
    T.check("three fifths of the deposit are lost", item.lost.copper == 1800 and item.lost.unknown == 0, item.lost.copper)
    T.eq("by both ways", item.lostApart, nil)
    T.eq("three came back at that price", Prices(item), "14450x3")
    T.check("nothing is missing", not item.holes and not item.capped)
    -- 1000 over three auctions: 334, 333, 333.
    item = Facts({ List(T0, { units = 3, posted = 3, several = true, deposit = 1000 }), Sold(T0 + 5 * HOUR, 14450, { deposit = 333, daysLeft = Left(HOUR) }),
        Mail("expired", T0 + 25 * HOUR, { daysLeft = Left(HOUR) }), Mail("expired", T0 + 25 * HOUR, { daysLeft = Left(HOUR) }) })
    T.check("a deposit that does not divide: lost to the copper", item.lost.copper == 667 and item.lost.unknown == 0 and not item.lostApart, item.lost.copper)
end)

-- The game can give one number for a whole row: the auction that has it is one of the row like the others.
T.section("a row with one number", function()
    local function World(back, more)
        local records = { List(T0, { units = 5, posted = 5, several = true, deposit = 709, auction = 100, auctions = { 100 }, duration = 1 }) }
        for _ = 1, back do
            records[#records + 1] = Mail("expired", T0 + 2 * HOUR + 1200, { daysLeft = Left(1200) })
        end
        for _, record in ipairs(more or {}) do records[#records + 1] = record end
        return Facts(records, T0 + 3 * HOUR)
    end
    local function Again(id) return List(T0 + 2 * HOUR + 1260, { units = 5, posted = 5, several = true, deposit = 2839,
        auction = id, auctions = { id }, duration = 2 }) end
    for _, again in ipairs({ false, true }) do
        local name = again and "listed again: " or ""
        local item = World(5, again and { Again(200) } or nil)
        T.check(name .. "all came back: each is one of the row", Count(item.ends, "sure", "facts") == 5
            and Count(item.listings, "state", "ended") == 5, Told(item))
        T.check(name .. "and the whole deposit is lost", item.lost.copper == 709 and item.lost.unknown == 0 and not item.lost.about, item.lost.copper)
        item = World(4, again and { Again(200) } or nil)
        T.check(name .. "four came back: four of the row", Count(item.ends, "sure", "facts") == 4
            and Count(item.listings, "state", "ended") == 4, Told(item))
        T.check(name .. "their deposit but for a copper", item.lost.copper == 568 and item.lost.unknown == 0 and item.lost.about, item.lost.copper)
    end
    -- With the number of an end the one that has a number is not like the others.
    local item = World(0, { Ended("expire", T0 + 2 * HOUR, { auction = 104, item = LEGGINGS }), Mail("expired", T0 + 2 * HOUR + 1200, { daysLeft = Left(1200) }) })
    T.check("another number: not the one of 100", #item.ends == 1 and item.ends[1].listing and item.ends[1].listing.auction ~= 100, Told(item))
end)

-- What stands beside a word of the game: whether the mail put there can be another auction's.
T.section("a stack, and mails that can or cannot be another's", function()
    local function Lot(time, id, units) return List(time, { units = units or 60, posted = units or 60, several = false, price = 100,
        deposit = 60, auction = id, auctions = { id }, duration = 1 }) end
    local function Part(time, units) return Sold(time, 100 * units, { units = units, deposit = units }) end
    local function Back(time, units) return Mail("expired", time, { units = units }) end
    local function World(records) return Facts(records, T0 + 40 * HOUR, { "mailLife", "moneyDelay" }) end

    -- Two mails that can only change places inside one stack: all of it sold.
    local records = { Lot(T0, 5), Notice(4, T0 + 600, 5), Notice(4, T0 + 1200, 5), Part(T0 + 9 * HOUR, 20), Part(T0 + 9 * HOUR + 1, 40) }
    local item = World(records)
    T.check("sold in two parts", item.listings[1].state == "ended" and Count(item.ends, "unsized", nil) == 2, item.listings[1].state)
    -- And no other stack's mail can be of it.
    for _, record in ipairs({ Lot(T0 + 10 * HOUR, 6, 20), Notice(5, T0 + 12 * HOUR, 6), Back(T0 + 13 * HOUR, 20) }) do records[#records + 1] = record end
    T.eq("a later one that came back is its own", World(records).apart, nil)

    -- One mail of 60, and a second stack of 60 nothing is known of.
    for name, other in pairs({ ["another stack"] = Lot(T0 + 60, 6), ["a lost post"] = Rec("unlisted", T0 + 60, { why = "answer", units = 60, item = LEGGINGS }) }) do
        item = World({ Lot(T0, 5), other, Notice(4, T0 + HOUR, 5), Part(T0 + 9 * HOUR, 60) })
        local e = item.ends[1]
        T.check(name .. ": how many of the first sold is not known", e.apart and e.unsized and e.listing.auction == 5 and e.listing["end"] == nil)
    end

    -- Of one 20 are sold: at most 40 can come back of it.
    records = { Lot(T0, 5), Notice(4, T0 + 600, 5), Part(T0 + 9 * HOUR, 20), Lot(T0 + 10 * HOUR, 6), Notice(5, T0 + 12 * HOUR, 6), Back(T0 + 13 * HOUR, 60) }
    T.eq("60 back is not the one with 40 left", World(records).apart, nil)
    records[6] = Back(T0 + 13 * HOUR, 40)
    T.eq("40 back can be", World(records).apart, true)

    -- Of one 40 came back: the other 20 are sold, and their mail can be the one beside the other's word.
    item = World({ Lot(T0, 5, 20), Notice(4, T0 + 600, 5), Lot(T0 + 60, 6), Notice(5, T0 + 2 * HOUR, 6), Back(T0 + 9 * HOUR, 40), Part(T0 + 9 * HOUR, 20) })
    T.check("the money of a part that sold unseen", ByNumber(item.ends, 5).apart == true)

    -- Two stacks a list shows sold whole, and two mails of a half: they can both be of one stack.
    records = { Lot(T0, 5, 40), Lot(T0 + HOUR, 6, 40), Owned(T0 + 9 * HOUR, { sold = { [5] = false, [6] = false } }),
        Part(T0 + 20 * HOUR, 20), Part(T0 + 20 * HOUR, 20) }
    item = World(records)
    T.check("halves of two stacks sold", Count(item.listings, "state", "ended") == 2 and Count(item.ends, "apart", true) == 2,
        Count(item.listings, "state", "ended") .. " ended, " .. Count(item.ends, "apart", true) .. " apart")
    records[6], records[7] = Part(T0 + 20 * HOUR, 20), Part(T0 + 20 * HOUR, 20)
    T.eq("all four halves read", Count(World(records).ends, "apart", true), 0)

    -- Two words without a number, a stack a list shows sold, and the mail of another one: which word is whose is open.
    records = { Lot(T0, 5, 60), Lot(T0 + 3 * HOUR, 6, 40), Notice(4, T0 + 4 * HOUR), Notice(4, T0 + 5 * HOUR), Part(T0 + 20 * HOUR, 60),
        Owned(T0 + 98 * HOUR, { sold = { [6] = false } }) }
    records[1].duration, records[2].duration = 2, 2
    item = Facts(records, T0 + 110 * HOUR, { "mailLife", "moneyDelay" })
    T.eq("whose the word is", Count(item.ends, "apart", true), 1)

    -- Three attachments read as two stacks, and a lost post that can be all three.
    records = { Lot(T0, 5, 20), Lot(T0 + 60, 6, 40), Back(T0 + 30 * HOUR, 20), Back(T0 + 30 * HOUR, 20), Back(T0 + 30 * HOUR, 20) }
    T.check("two came back", World(records).open == nil and #World(records).ends == 2, #World(records).ends)
    records[6] = Rec("unlisted", T0 + 120, { why = "answer", units = 60, item = LEGGINGS })
    T.eq("one or two, beside a lost post", World(records).open, true)
end)

T.section("words, mails and lists beside another auction", function()
    local function One(time, id, fields)
        local record = List(time, { several = true, posted = 1, price = 100, duration = 1, auction = id, auctions = { id } })
        for key, value in pairs(fields or {}) do record[key] = value end
        return record
    end
    local function Pile(time, id, units) return One(time, id, { several = false, posted = units, units = units, duration = 3 }) end
    local function Part(time, units) return Sold(time, 100 * units, { units = units, deposit = units }) end
    local function World(records, now) return Facts(records, now or T0 + 5 * HOUR, { "mailLife", "moneyDelay" }) end

    -- Stacks of 60 and 20 with a mail each: the 60 are the first one's, so the 20 are the other's.
    local item = World({ Pile(T0, 5, 60), Pile(T0 + 60, 6, 20), Notice(4, T0 + HOUR, 5), Notice(4, T0 + HOUR + 60, 6),
        Part(T0 + 3 * HOUR, 60), Part(T0 + 3 * HOUR + 1, 20) })
    T.check("two stacks, a mail that fills each", Count(item.listings, "state", "ended") == 2 and Count(item.ends, "unsized", nil) == 2
        and Count(item.ends, "apart", nil) == 2 and not ByNumber(item.ends, 5).either)

    -- Two stacks of 60 sold, one known from a list alone, and one mail: a part of the first can be all that sold.
    item = World({ Pile(T0, 5, 60), Pile(T0 + 60, 6, 60), Notice(4, T0 + HOUR, 5), Owned(T0 + 2 * HOUR, { sold = { [6] = false } }), Part(T0 + 3 * HOUR, 60) })
    T.check("one mail for two that sold", ByNumber(item.ends, 5).unsized and ByNumber(item.listings, 5)["end"] == nil)

    -- A word with the number of an auction that is not recorded is none of a listing with a number.
    item = World({ One(T0, 5), One(T0 + 60, 6), Ended("expire", T0 + 2 * HOUR, { auction = 77, item = LEGGINGS }),
        Ended("expire", T0 + 2 * HOUR, { auction = 6 }), Mail("expired", T0 + 3 * HOUR), Mail("expired", T0 + 3 * HOUR + 1) })
    T.eq("a number of its own takes no other's place", item.apart, true)

    -- Two sales, words without a number, and a list that shows one of them sold: which word is whose is open.
    local records = { One(T0 - 3 * HOUR, 2, { duration = 2 }), One(T0, 1, { duration = 2 }), Notice(4, T0 + HOUR), Notice(4, T0 + 3 * HOUR),
        Owned(T0 + 5 * HOUR, { sold = { [2] = false } }), Sold(T0 + 6 * HOUR, 100), Sold(T0 + 6 * HOUR + 1, 100) }
    item = World(records, T0 + 9 * HOUR)
    local e = ByNumber(item.listings, 1)["end"]
    T.check("how long it took is not told", e and e.how == "sold" and L.Took(e) == nil)
    -- (The one the list shows was put up after that word: it cannot be its word.)
    records[1].time, records[3].time = T0 + 2 * HOUR, T0 + HOUR
    records[4].time = T0 + 4 * HOUR
    e = ByNumber(World(records, T0 + 9 * HOUR).listings, 1)["end"]
    T.check("told when only one word can be its own", e and L.Took(e) == HOUR, e and tostring(L.Took(e)))

    -- An auction that sold can be in the list as long as its mail lives: one of an older row it is not.
    local function Old(time, bid) return One(time, nil, { units = 2, posted = 2, bid = bid }) end
    records = { Old(T0), Old(T0 + 40 * 24 * HOUR), Owned(T0 + 40 * 24 * HOUR + HOUR, { other = { Row(12, { buyout = 100, status = "sold" }) } }) }
    item = World(records, T0 + 41 * 24 * HOUR)
    T.eq("the row of forty days ago", ByNumber(item.listings, 12).either, nil)
    records[1].time = T0 + 20 * 24 * HOUR
    T.eq("one that ran out twenty days ago", ByNumber(World(records, T0 + 41 * 24 * HOUR).listings, 12).either, true)

    -- The lowest bid of all rows it can be of counts for its money.
    item = World({ Old(T0 - 3 * HOUR, 50), Old(T0, 90), Owned(T0 + HOUR, { other = { Row(12, { buyout = 100, bid = 50, status = "sold" }) } }),
        Sold(T0 + 2 * HOUR, 50) })
    T.eq("one sale", Count(item.ends, "how", "sold"), 1)

    -- A post without a listing whose number a list shows is not lost.
    records = { Pile(T0, 5, 20), Pile(T0 + 60, 6, 40), Rec("unlisted", T0 + 120, { why = "which", auction = 77 }),
        Mail("expired", T0 + 30 * HOUR, { units = 20 }), Mail("expired", T0 + 30 * HOUR, { units = 20 }), Mail("expired", T0 + 30 * HOUR, { units = 20 }),
        Notice(4, T0 + HOUR, 77), Part(T0 + 20 * HOUR, 60) }
    T.eq("lost", World(records, T0 + 40 * HOUR).open, true)
    records[9] = Owned(T0 + 200, { up = { [5] = 23 * HOUR, [6] = 23 * HOUR, [77] = 23 * HOUR }, other = { Row(77, { units = 60, buyout = 100, left = 23 * HOUR }) } })
    T.eq("shown by a list", World(records, T0 + 40 * HOUR).open, nil)

    -- The first list that shows one sold counts, in whatever order the lists stand.
    records = { One(T0, 5, { duration = 2 }), Notice(4, T0 + 3 * HOUR), Owned(T0 + 4 * HOUR, { sold = { [5] = false } }), Owned(T0 + 2 * HOUR, { sold = { [5] = false } }) }
    local ends = #World(records, T0 + 9 * HOUR).ends
    records[3], records[4] = records[4], records[3]
    T.check("lists in another order", ends == 2 and #World(records, T0 + 9 * HOUR).ends == 2, ends)
end)

T.section("a single item, and mails that can or cannot be another's", function()
    local function One(time, id) return List(time, { several = true, posted = 1, auction = id, auctions = { id } }) end
    -- A lost post with its number is one auction: with its own mail read it can send no other.
    local records = { One(T0 - 60, 4), Rec("unlisted", T0, { why = "which", auction = 77 }), Ended("expire", T0 + 2 * HOUR, { auction = 77, item = LEGGINGS }),
        Mail("expired", T0 + 3 * HOUR), One(T0 + 4 * HOUR, 6), Ended("expire", T0 + 6 * HOUR, { auction = 6 }), Mail("expired", T0 + 7 * HOUR),
        Notice(4, T0 + HOUR, 4), Sold(T0 + 7 * HOUR, 14450) }
    T.eq("a lost post that ended", Facts(records, nil, { "mailLife", "moneyDelay" }).apart, nil)
    table.remove(records, 4)
    local item = Facts(records, nil, { "mailLife", "moneyDelay" })
    T.check("its mail not taken yet: two came back all the same", item.apart == nil and Back(item) == 2, Back(item))
    table.remove(records, 3)
    T.eq("nothing known of its end", Facts(records, nil, { "mailLife", "moneyDelay" }).apart, true)

    -- One that sold stays in the list until its money is taken, also when its time is over: of two rows
    -- that did not keep every number it can be either's.
    local function Three(time, id, units, deposit) return List(time, { units = units, posted = units, several = true, deposit = deposit, auction = id, auctions = { id } }) end
    for status, either in pairs({ sold = true, active = false }) do
        local item = Item({ Three(T0, 101, 3, 180), Three(T0 + 4 * HOUR, 104, 2, 202),
            Owned(T0 + 26 * HOUR, { other = { Row(103, { status = status, left = status == "active" and HOUR or nil }) } }) }, T0 + 27 * HOUR)
        T.eq("one of the later row, or of the earlier: " .. status, ByNumber(item.listings, 103).either or false, either)
    end

    -- One a list shows up after the mail was taken has not sold.
    records = { One(T0, 1), One(T0 + 60, 2), Notice(4, T0 + HOUR, 1), Sold(T0 + 3 * HOUR, 14450) }
    T.eq("the money can be the other one's", ByNumber(Facts(records, T0 + 5 * HOUR).ends, 1).apart, true)
    records[5] = Owned(T0 + 4 * HOUR, { up = { [2] = 20 * HOUR } })
    T.eq("not when that one is up later", ByNumber(Facts(records, T0 + 5 * HOUR).ends, 1).apart, nil)
end)

-- Two of one moment, at 4g and at 4g 20s.
local function TwoPrices(first, second)
    return { List(T0, { price = 40000, deposit = 500 }), List(T0, { price = 42000, deposit = 700 }), first, second }
end
local function Expired(fields)
    fields = fields or {}
    fields.daysLeft = fields.daysLeft or Left(HOUR)
    return Mail("expired", T0 + 25 * HOUR, fields)
end

T.section("two prices, one came back", function()
    local item = Facts(TwoPrices(Expired()), T0 + 25 * HOUR)
    T.check("which price is not known", item.backPrices == nil and Back(item) == 1)
    T.check("nor the deposit", item.lost.copper == 0 and item.lost.unknown == 1)
    T.check("the end has no auction, and no price", item.ends[1].listing == nil and (item.ends[1].known or {}).price == nil)
    T.eq("but its moment, the same for both", (item.ends[1].known or {}).at, T0)
    item = Facts(TwoPrices(Expired(), Expired()))
    T.eq("both back: both prices", Prices(item), "40000x1 42000x1")
    T.check("and both deposits", item.lost.copper == 1200 and item.lost.unknown == 0, item.lost.copper)
    T.check("which is which stays open", item.ends[1].listing == nil and item.ends[2].listing == nil)
end)

T.section("used up by a sale", function()
    local item = Facts({ List(T0, { price = 40000, deposit = 500 }), List(T0, { price = 50000, deposit = 500 }),
        Sold(T0 + 5 * HOUR, 50000, { deposit = 500, daysLeft = Left(HOUR) }), Expired() })
    T.eq("the other one came back", Prices(item), "40000x1")
    T.check("tied to it", item.ends[2].how == "expired" and item.ends[2].listing and item.ends[2].listing.price == 40000)
    -- The same with a bid under the buyout: the sale could be of both.
    item = Facts({ List(T0, { price = 40000, deposit = 500 }), List(T0, { price = 50000, bid = 30000, deposit = 500 }),
        Sold(T0 + 5 * HOUR, 40000, { deposit = 500, daysLeft = Left(HOUR) }), Expired() })
    T.eq("a sale two could be: not known", Prices(item), "nil")
    T.check("the deposit is, as both paid the same", item.lost.copper == 500 and item.lost.unknown == 0)
end)

T.section("a commodity in parts", function()
    local item = Facts({ List(T0, { units = 40, posted = 40, several = false, price = 100, deposit = 80 }),
        Sold(T0 + 3 * HOUR, 1000, { units = 10, deposit = 20, daysLeft = Left(HOUR) }),
        Sold(T0 + 4 * HOUR, 3000, { units = 30, deposit = 60, daysLeft = Left(HOUR) }) })
    T.check("one auction, two sales", #item.listings == 1 and #item.ends == 2 and #(item.listings[1].ends or {}) == 2)
    T.eq("ended", item.listings[1].state, "ended")
    T.check("nothing came back", Prices(item) == "" and item.lost.copper == 0 and item.lost.unknown == 0)
    item = Facts({ List(T0, { units = 40, posted = 40, several = false, price = 100, deposit = 80 }),
        Sold(T0 + 3 * HOUR, 1000, { units = 10, deposit = 20, daysLeft = Left(HOUR) }), Expired({ units = 30 }) })
    T.check("a part sold, the rest back: what did not come with the sale is lost", item.lost.copper == 60 and item.lost.unknown == 0
        and Prices(item) == "100x1" and not item.lostApart, Told(item))
    item = Facts({ List(T0, { units = 40, posted = 40, several = false, price = 100, deposit = 80, auction = 5, auctions = { 5 } }),
        List(T0 + HOUR, { units = 20, posted = 20, several = false, price = 300, deposit = 30 }),
        Sold(T0 + 3 * HOUR, 1000, { units = 10, deposit = 20, daysLeft = Left(HOUR) }),
        Ended("cancel", T0 + 5 * HOUR, { fee = 0, auction = 5 }), Mail("cancelled", T0 + 6 * HOUR, { units = 30, daysLeft = Left(HOUR) }) })
    T.check("the rest back by its number, the part by facts: the same", item.lost.copper == 60 and item.lost.unknown == 0, Told(item))
end)

T.section("a word and the money of two sales", function()
    -- (The word is of the first auction, whose money still lies there; the money is that of the second.)
    local function World(without)
        return Facts({ List(T0, { price = 40000, deposit = 500 }), List(T0 + 60, { price = 50000, deposit = 700 }),
            List(T0 + 5 * HOUR, { price = 50000, deposit = 700 }), Ended("notice", T0 + 4 * HOUR, { notice = 4, item = LEGGINGS }),
            Sold(T0 + 20 * HOUR, 50000, { deposit = 700, daysLeft = Left(HOUR) }) }, nil, without)
    end
    local sale = World({ "mailLife" }).ends[1]
    T.check("without a moment of the money: not tied", sale.at and sale.taken and not sale.listing, tostring(sale.sure))
    T.check("nor its price told", not (sale.known and sale.known.price))
    local item = World()
    for _, e in ipairs(item.ends) do T.check("with it: two auctions, nothing told", not e.listing and not e.known) end
    T.check("and said", item.holes == true)
end)

T.section("a word and the money of two sales of one quarter of an hour", function()
    -- The word is of the 14000 put up at half past, whose money still lies there; the money is that of
    -- number 3, sold minutes later without a word. Together they only fit the row at 16000 with a bid.
    local item = Facts({ List(T0, { price = 14000, deposit = 100, auction = 3, auctions = { 3 }, duration = 1 }),
        List(T0 + 1800, { units = 2, posted = 2, several = true, price = 16000, bid = 13000, deposit = 200, duration = 1 }),
        List(T0 + 1800, { price = 14000, deposit = 60, duration = 2 }), Notice(4, T0 + 1900, 1),
        Sold(T0 + 6 * HOUR, 14000, { deposit = 100, daysLeft = Left(6 * HOUR - 2000 - DELAY) }) })
    local e = item.ends[1]
    T.check("not tied, and no price", #item.ends == 1 and not e.listing and not (e.known and e.known.price), tostring(e.sure))
end)

T.section("a stack put up before all was recorded", function()
    local function World(since)
        return Facts({ List(T0, { units = 5, posted = 1, several = false, auction = 7, deposit = 3000 }),
            Ended("notice", T0 + 4 * HOUR, { notice = 5, item = LEGGINGS, auction = 7 }),
            Mail("expired", T0 + 5 * HOUR, { units = 5 }) }, nil, { "mailLife" }, { since = { [KAL] = since } })
    end
    T.eq("all recorded: its deposit is lost", World(T0 - 24 * HOUR).lost.copper, 3000)
    -- (The mail can be of an older one, which nothing tells of: a part of this one can have sold.)
    local item = World(T0 + HOUR)
    T.eq("not all: not known", item.lost.unknown, 1)
    T.eq("and no amount", item.lost.copper, 0)
end)

T.section("by number and by facts", function()
    local function World(ids)
        local function Id(record, id)
            if ids then record.auction = id end
            return record
        end
        local first, second = List(T0, { price = 40000, deposit = 500 }), List(T0 + 60, { price = 50000, deposit = 700 })
        return { Id(first, 1), Id(second, 2), Id(Ended("notice", T0 + 3 * HOUR, { notice = 4, item = LEGGINGS }), 2),
            Id(Ended("cancel", T0 + 4 * HOUR, { item = LEGGINGS, fee = 30 }), 1),
            Sold(T0 + 5 * HOUR, 50000, { deposit = 700, daysLeft = Left(HOUR) }), Mail("cancelled", T0 + 5 * HOUR, { daysLeft = Left(HOUR) }) }
    end
    local with, without = Facts(World(true)), Facts(World(false))
    T.check("tied by number", with.ends[1].sure == "id" and with.ends[2].sure == "id")
    T.check("tied by facts", without.ends[1].sure == "facts" and without.ends[2].sure == "facts")
    T.eq("the same figures", Told(without), Told(with))
    T.eq("the fee of the cancel is in what was lost", with.lost.copper, 530)
    for i = 1, 2 do T.eq("the same price", without.ends[i].listing.price, with.ends[i].listing.price) end
end)

T.section("a hole", function()
    local lost = Rec("unlisted", T0 + 60, { why = "answer" })
    local function Check(name, item)
        T.check(name .. ": no price, no deposit", item.backPrices == nil and item.lost.unknown == 2 and item.lost.copper == 0)
        T.check(name .. ": said", item.holes == true)
        T.check(name .. ": nothing tied", item.ends[1].listing == nil and item.ends[2].listing == nil)
    end
    local function World(more) return TwoPrices(Expired(), Expired()), more end
    local records = World()
    records[#records + 1] = lost
    Check("a post that was lost", Facts(records))
    Check("not known since when", Facts(World(), nil, { "since" }))
    Check("recorded only since after it was put up", Facts(World(), nil, nil, { since = { [KAL] = T0 + 1 } }))
    Check("older records dropped", Facts(World(), nil, nil, { oldest = T0 + 1 }))
    Check("no moment", Facts(World(), nil, { "mailLife" }))
    Check("a returned one too many", (function()
        local item = Facts({ List(T0, { price = 40000 }), Expired(), Expired() })
        return item
    end)())
    records = World()
    records[#records + 1] = Rec("unlisted", T0 + 60, { item = HAT, why = "answer" })
    T.eq("a lost post of another item is none", Prices(Facts(records)), "40000x1 42000x1")
    records[#records] = Rec("unlisted", T0 + 60, { char = ALT, why = "answer" })
    T.eq("nor one of another character", Prices(Facts(records)), "40000x1 42000x1")
    records[#records] = Rec("unlisted", T0 + 40 * HOUR, { why = "answer" })
    T.eq("nor one after they ended", Prices(Facts(records)), "40000x1 42000x1")
    -- An end with its number stands.
    local item = Facts({ List(T0, { price = 40000, deposit = 500, auction = 1 }), List(T0, { price = 42000, deposit = 700 }), lost,
        Ended("expire", T0 + 24 * HOUR, { auction = 1 }), Expired() })
    T.check("a tie by number holds", item.ends[1].sure == "id" and item.ends[1].listing.price == 40000)
end)

T.section("early return", function()
    local item = Facts({ List(T0, { price = 40000 }), List(T0 + 2 * HOUR, { price = 50000, duration = 1 }),
        Mail("expired", T0 + 5 * HOUR, { daysLeft = Left(HOUR) }) }, T0 + 5 * HOUR)
    T.check("one mail: either auction", item.backPrices == nil and item.ends[1].listing == nil and not (item.ends[1].known or {}).price)
    item = Facts({ List(T0, { price = 40000 }), List(T0 + 2 * HOUR, { price = 50000, duration = 1 }),
        Mail("expired", T0 + 5 * HOUR, { daysLeft = Left(HOUR) }), Mail("expired", T0 + 6 * HOUR, { daysLeft = Left(2 * HOUR) }) })
    T.check("two mails: neither has a price", not item.ends[1].listing and not item.ends[2].listing
        and not (item.ends[1].known or {}).price and not (item.ends[2].known or {}).price)
    T.eq("together they have both", Prices(item), "40000x1 50000x1")
end)

T.section("a late cancel mail", function()
    local item = Facts({ List(T0, { price = 40000 }), Ended("cancel", T0 + HOUR, { item = LEGGINGS, fee = 0 }), List(T0 + 2 * HOUR, { price = 50000 }),
        Mail("cancelled", T0 + 4 * HOUR, { daysLeft = Left(3 * HOUR) }) }, T0 + 5 * HOUR)
    T.eq("one end", #item.ends, 1)
    T.check("of the first auction", item.ends[1].listing and item.ends[1].listing.price == 40000 and item.ends[1].sure == "facts")
    T.check("the second is up", item.listings[2].state == "up")
    T.eq("its price", Prices(item), "40000x1")
end)

T.section("a save of today", function()
    local item = Facts({ List(T0), List(T0 + 60, { price = 15000 }), Sold(T0 + 5 * HOUR, 14450, { cost = 9000 }), Mail("expired", T0 + 25 * HOUR) },
        nil, { "since", "mailLife", "moneyDelay" })
    local sale
    for _, e in ipairs(item.ends) do if e.how == "sold" then sale = e end end
    T.check("a sale has its price and cost", sale.price == 14450 and sale.cost == 9000 and sale.listing == nil)
    T.check("at what price one came back is not known", item.backPrices == nil and item.lost.unknown == 1 and item.holes)
    T.eq("nothing came back: nothing is unknown", Prices(Facts({ List(T0) }, nil, { "since", "mailLife", "moneyDelay" })), "")
end)

T.section("too large", function()
    for _, equal in ipairs({ true, false }) do
        local records = {}
        for i = 1, 15 do
            records[#records + 1] = List(T0 + i * 60, { units = 20, posted = 20, several = true, deposit = 12000 + (equal and 0 or 20 * i),
                price = 14450 + (equal and 0 or i) })
        end
        for i = 1, 40 do records[#records + 1] = Expired({ daysLeft = Left(HOUR + i) }) end
        local from = os.clock()
        local item = Facts(records, nil, nil, { steps = 20000 })
        T.check("in time", os.clock() - from < IN_TIME, os.clock() - from)
        T.eq("all came back", Back(item), 40)
        if equal then
            T.check("one price: told, though there are too many ways", item.capped and Prices(item) == "14450x40", Told(item))
            T.check("and one deposit", item.lost.copper == 24000 and item.lost.unknown == 0, Told(item))
            T.check("no end has an auction", Count(item.ends, "listing", nil) == 40 and item.ends[1].known.price == 14450)
        else
            T.check("many prices: not known", item.backPrices == nil and item.lost.unknown == 40, Told(item))
        end
    end
end)

T.section("a deposit that does not divide", function()
    -- A row of n for `paid`, by number or without; then its sales with what each returned, the others back.
    local function Row(paid, n, returned, numbered, more)
        local ids, records = {}, {}
        for i = 1, n do ids[i] = i end
        records[1] = List(T0, { units = n, posted = more and more.posted or n, several = true, deposit = paid,
            auction = numbered and 1 or nil, auctions = numbered and ids or nil })
        for i = 1, n - (more and more.up or 0) do
            local back = returned[i]
            records[#records + 1] = Notice(back and 4 or 5, T0 + 3 * HOUR + i * 60, numbered and i or nil)
            records[#records + 1] = back and Sold(T0 + 5 * HOUR + i * 60, 14450, { deposit = back, daysLeft = Left(HOUR + 0) })
                or Mail("expired", T0 + 5 * HOUR + i * 60, { daysLeft = Left(2 * HOUR) })
        end
        return Facts(records, nil, numbered and { "mailLife", "moneyDelay" } or nil)
    end
    local function Check(name, item, copper, about)
        T.check(name, item.lost.copper == copper and item.lost.unknown == 0 and item.lost.about == about and not item.lostApart,
            Told(item) .. " about " .. tostring(item.lost.about))
    end
    -- (Without a moment the money can be that of an auction from before recording: a copper is open.)
    Check("1000 over 3 by number, 333 came with the sale: about", Row(1000, 3, { 333 }, true), 667, true)
    Check("a deposit that divides is exact all the same", Row(900, 3, { 300 }, true), 600)
    Check("1000 over 3 by facts, 334 came with the sale", Row(1000, 3, { 334 }), 666)
    Check("1003 over 7, three back", Row(1003, 7, { 144, 144, 143, 143 }), 429)
    -- One of two equal posts came back and its mail still lies there: which one is open, the sum is not.
    Check("121 over 2 beside a single one, the word of the return alone", Facts({ List(T0, { deposit = 60 }),
        List(T0 + HOUR, { units = 2, posted = 2, several = true, deposit = 121 }), Notice(5, T0 + 3 * HOUR),
        Sold(T0 + 5 * HOUR, 14450, { deposit = 61, daysLeft = Left(HOUR) }), Sold(T0 + 20 * HOUR, 14450, { deposit = 60, daysLeft = Left(HOUR) }) }), 60)
    -- Only shares are known as long as one is up.
    Check("one still up: about", Row(1000, 3, { 333 }, true, { up = 1 }), 333, true)
    Check("one still up, it divides: exact", Row(900, 3, { 300 }, true, { up = 1 }), 300)
    Check("all back: exact, whichever has the larger share", Row(1000, 3, {}, true), 1000)
    Check("none back: nothing lost", Row(1000, 3, { 334, 333, 333 }, true), 0)
    Check("one of those posted was never created: about", Row(1000, 2, {}, true, { posted = 3 }), 667, true)
    Check("and nothing lost when the others sold", Row(1000, 2, { 333, 333 }, true, { posted = 3 }), 0)
end)

T.section("a part of a stack whose money can be that of another auction", function()
    -- 40 units for 400 by number, posted at T0. 30 came back; the 10 that sold returned 100, and
    -- their money still lies there: what was taken is that of an auction from before recording.
    local function World(without, more)
        return Facts({ List(T0, { units = 40, posted = 40, several = false, price = 100, deposit = 400, auction = 5, auctions = { 5 } }),
            Notice(4, T0 + 3 * HOUR, 5), Notice(5, T0 + 24 * HOUR, 5),
            Sold(T0 + 5 * HOUR, 1000, { units = 10, deposit = more and more.deposit or 20, daysLeft = Left(HOUR) }),
            Mail("expired", T0 + 26 * HOUR, { units = 30, daysLeft = Left(2 * HOUR) }) }, nil, without, more and more.opts)
    end
    local none = { "mailLife", "moneyDelay" }
    local item = World(none)
    T.check("tied by number", Count(item.ends, "sure", "id") == 2 and not item.holes)
    T.check("its lost deposit is not known", item.lost.copper == 0 and item.lost.unknown == 1, Told(item))
    T.eq("the price it came back at is", Prices(item), "100x1")
    item = World(none, { opts = { since = { [KAL] = T0 - 1 } } })
    T.check("nor when recording began just before", item.lost.copper == 0 and item.lost.unknown == 1, Told(item))
    -- (A mail that tells its moment, four hours after the post, with all recorded since long before.)
    item = World(nil, { deposit = 100 })
    T.check("known when nothing can be missing", item.lost.copper == 300 and item.lost.unknown == 0, Told(item))
    -- Sold whole, and nothing of it is lost, whatever that money returned.
    item = Facts({ List(T0, { units = 40, posted = 40, several = false, price = 100, deposit = 400, auction = 5, auctions = { 5 } }),
        Notice(4, T0 + 3 * HOUR, 5), Sold(T0 + 5 * HOUR, 4000, { units = 40, deposit = 380 }) }, nil, none)
    T.check("sold whole: nothing lost", item.lost.copper == 0 and item.lost.unknown == 0, Told(item))
    item = Facts({ List(T0, { units = 40, posted = 40, several = false, price = 100, deposit = 400, auction = 5, auctions = { 5 } }),
        Notice(5, T0 + 24 * HOUR, 5), Mail("expired", T0 + 26 * HOUR, { units = 40 }) }, nil, none)
    T.check("back whole: its deposit", item.lost.copper == 400 and item.lost.unknown == 0, Told(item))
    -- A word of a sale, and a mail with all 40 units: that mail is of another auction.
    item = Facts({ List(T0, { units = 40, posted = 40, several = false, price = 100, deposit = 400, auction = 5, auctions = { 5 } }),
        Notice(4, T0 + 3 * HOUR, 5), Notice(5, T0 + 24 * HOUR, 5), Mail("expired", T0 + 26 * HOUR, { units = 40 }) }, nil, none)
    T.check("a part sold, yet all of it back: not known", item.lost.copper == 0 and item.lost.unknown == 1, Told(item))
end)

T.section("stacks sold in parts, and what the sums say", function()
    local function Pile(time, units, deposit, id)
        return List(time, { units = units, posted = units, several = false, price = 100, deposit = deposit, auction = id, auctions = id and { id } })
    end
    local function Sale(hours, units, deposit)
        return Sold(T0 + hours * HOUR, 100 * units, { units = units, deposit = deposit, daysLeft = Left(HOUR) })
    end
    local function Return(units) return Mail("expired", T0 + 26 * HOUR, { units = units, daysLeft = Left(2 * HOUR) }) end
    -- 100 over 60 units: 66 and 33 came back, a copper is lost by rounding, but not with a returned auction.
    local item = Facts({ Pile(T0, 60, 100), Pile(T0, 20, 100), Sale(4, 40, 66), Sale(5, 20, 33), Return(20) })
    T.check("a copper of rounding is no lost deposit", item.lost.copper == 100 and item.lost.unknown == 0 and not item.lost.about, Told(item))
    -- Which stack each part is of is open, so only the sum tells, and it can have such coppers in it.
    item = Facts({ Pile(T0, 60, 60), Pile(T0, 40, 100), Pile(T0, 40, 100), Sale(4, 20, 20), Sale(5, 10, 10), Sale(6, 20, 20),
        Sale(7, 40, 100), Sale(8, 10, 10), Return(40) })
    T.check("by the sum: about", item.lost.copper == 100 and item.lost.unknown == 0 and item.lost.about == true,
        Told(item) .. " about " .. tostring(item.lost.about))
    -- The money beside the number can as well be of a part of the second stack.
    item = Facts({ Pile(T0, 40, 400, 5), Pile(T0, 20, 40), Notice(4, T0 + 3 * HOUR, 5), Notice(5, T0 + 24 * HOUR, 5), Sale(4, 10, 20), Return(30) })
    T.check("a part whose money another stack fits: not known", item.lost.copper == 0 and item.lost.unknown == 1, Told(item))
end)

T.section("a stack back by its number, and a sale that can be a part of it", function()
    -- The money is of 20 of these 40; the 40 units that came back are of an auction from before.
    local function World(price)
        return Facts({ List(T0, { units = 40, posted = 40, several = false, price = 100, deposit = 60, auction = 5, auctions = { 5 } }),
            Notice(5, T0 + 4 * HOUR, 5), Sold(T0 + 5 * HOUR, 20 * price, { units = 20, deposit = 30 }),
            Mail("expired", T0 + 50 * HOUR, { units = 40 }) }, nil, { "mailLife", "moneyDelay" })
    end
    local item = World(100)
    T.check("not known", item.lost.copper == 0 and item.lost.unknown == 1, Told(item))
    item = World(300)
    T.check("known when the sale was at another price", item.lost.copper == 60 and item.lost.unknown == 0, Told(item))
end)

T.section("two parts of a stack in one mail, the rest back", function()
    local function World(without)
        return Facts({ List(T0, { units = 40, posted = 40, several = false, price = 100, deposit = 400, auction = 5, auctions = { 5 } }),
            Notice(4, T0 + 3 * HOUR, 5), Notice(4, T0 + 3 * HOUR + 60, 5), Notice(5, T0 + 24 * HOUR, 5),
            Sold(T0 + 5 * HOUR, 3000, { units = 30, deposit = 300, daysLeft = Left(HOUR) }),
            Mail("expired", T0 + 26 * HOUR, { units = 10, daysLeft = Left(2 * HOUR) }) }, nil, without)
    end
    local item = World()
    T.eq("one part has the mail, the other is covered", Count(item.ends, "covered", true), 1)
    T.check("its lost deposit is known", item.lost.copper == 100 and item.lost.unknown == 0, Told(item))
    item = World({ "mailLife", "moneyDelay" })
    T.check("not while the money can be another's", item.lost.copper == 0 and item.lost.unknown == 1, Told(item))
end)

T.section("what keeps a tie from being told too early", function()
    local function Pile(time, units, price, deposit)
        return List(time, { units = units, posted = units, several = false, price = price, deposit = deposit })
    end
    -- A mail that can be the sale the own list tells of, kept apart by what is assumed of that list.
    local item = Facts({ List(T0, { auction = 1, auctions = { 1 } }), List(T0 + 60, { auction = 2, auctions = { 2 } }),
        Sold(T0 + 5 * HOUR, 14450, { daysLeft = Left(HOUR) }), Owned(T0 + 6 * HOUR, { asked = false, sold = { [2] = 60 } }) })
    local mail
    for _, e in ipairs(item.ends) do if e.taken then mail = e end end
    T.check("the mail of one or the other: of neither", #item.ends == 2 and mail.either and not mail.listing and not mail.known)
    -- Two attachments of 20: the stack of 40, or both of 20.
    item = Facts({ Pile(T0, 40, 100, 80), Pile(T0, 20, 300, 60), Pile(T0, 20, 300, 60),
        Mail("expired", T0 + 25 * HOUR, { units = 20, daysLeft = Left(HOUR) }), Mail("expired", T0 + 25 * HOUR, { units = 20, daysLeft = Left(HOUR) }) })
    T.check("one mail or two: said, and no price", item.open == true and item.backPrices == nil and item.lost.unknown == 1
        and not item.ends[1].listing, Told(item))
    -- Both sales gave back 30: together more than was paid for the first stack.
    item = Facts({ Pile(T0, 40, 100, 40), Pile(T0 + 60, 40, 100, 60),
        Sold(T0 + 4 * HOUR, 2000, { units = 20, deposit = 30, daysLeft = Left(HOUR) }), Sold(T0 + 5 * HOUR, 2000, { units = 20, deposit = 30, daysLeft = Left(HOUR) }),
        Mail("expired", T0 + 25 * HOUR, { units = 40, daysLeft = Left(HOUR) }) })
    local back = item.ends[3]
    T.check("not more back than was paid: the first stack is the one that ran out", back.how == "expired" and back.listing
        and back.listing.deposit == 40 and item.lost.copper == 40, Told(item))
end)

T.section("a returned mail that can be the one of a stack known to have ended", function()
    -- 30 of the first stack sold, 10 came back at once. The mail with 40 is that of the last stack, whose
    -- end has one of an auction from before; but the number of the first one can have it too.
    local function Pile(time, units, id, duration)
        return List(time, { units = units, posted = units, several = false, price = 12, deposit = 60, duration = duration, auction = id, auctions = { id } })
    end
    local item = Facts({ Pile(T0, 40, 10, 2), Pile(T0, 20, 9, 3), Pile(T0 + HOUR, 40, 8, 3),
        Notice(4, T0 + 6 * HOUR, 10), Notice(5, T0 + 8 * HOUR, 10), Notice(5, T0 + 25 * HOUR, 8),
        Mail("expired", T0 + 8 * HOUR + 300, { units = 10, daysLeft = Left(300) }),
        Mail("expired", T0 + 50 * HOUR, { units = 30, daysLeft = Left(400 * HOUR) }),
        Mail("expired", T0 + 55 * HOUR, { units = 40, daysLeft = Left(30 * HOUR) }) }, T0 + 60 * HOUR)
    for _, e in ipairs(item.ends) do
        if e.units == 10 then
            T.check("not told to be of the other stack", e.sure == "id" and e.listing.auction == 10
                or not e.listing and not (e.known and e.known.duration), tostring(e.sure))
        end
    end
end)

T.section("a returned mail that an old sale mail kept from its stack", function()
    -- 20 of the first stack sold and 20 came back; the sale mail beside its number, 30 units, is weeks old.
    local function Pile(time, id, duration, price)
        return List(time, { units = 40, posted = 40, several = false, price = price, deposit = 60, duration = duration, auction = id, auctions = { id } })
    end
    local item = Facts({ Pile(T0, 16, 2, 14), Pile(T0, 15, 3, 16), Notice(4, T0 + 4 * HOUR, 16), Notice(5, T0 + 5 * HOUR, 16),
        Mail("expired", T0 + 10 * HOUR, { units = 20, daysLeft = Left(5 * HOUR) }),
        Sold(T0 + 20 * HOUR, 420, { units = 30, deposit = 20, daysLeft = Left(400 * HOUR) }) }, T0 + 30 * HOUR)
    for _, e in ipairs(item.ends) do
        if e.units == 20 then T.check("not told to be of the other stack", not e.listing and not (e.known and e.known.duration), tostring(e.sure)) end
    end
end)

T.section("item by item", function()
    local records = { Craft(LEGGINGS), List(T0), Craft(HAT), List(T0, { item = HAT }) }
    local opts = { house = HOUSE, now = T0 + 5 }
    local run = L.Open(records, opts)
    T.eq("one is done", L.Step(run), false)
    T.eq("both are", L.Step(run), true)
    T.eq("again: nothing happens", L.Step(run), true)
    T.check("the same as in one go", #L.Close(run).ids == 2 and Same(L.Close(run), L.Build(records, opts)))
end)

---------------------------------------------------------------------------
-- The figures
---------------------------------------------------------------------------
local LEATHER, SCALE, THREAD = 4304, 8165, 14341
local DAY = 24 * HOUR
_G.date = os.date
if not string.trim then function string.trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end end
addon.Constants = { AUCTION_CUT = 0.05 }
addon.Utils = { FormatMoney = function(copper) return copper .. "c" end }
addon.ProfitView = { CutPercent = function() return 5 end }
assert(loadfile("Modules/History/Costs.lua"))("LazyProf", addon)
assert(loadfile("Modules/History/Report.lua"))("LazyProf", addon)

-- A craft record: its units and its parts { item, n, copper }.
local function Made(time, id, units, parts, fields)
    local record = Rec("craft", time, { item = LEGGINGS, id = id, units = units, crafts = units })
    local copper, spent = 0, { about = false, parts = {} }
    for i, part in ipairs(parts) do
        spent.parts[i] = { item = part[1], n = part[2], copper = part[3] or nil }
        if part.lacks then spent.lacks = part.lacks else copper = copper + (part[3] or 0) end
        if part.about then spent.about = true end
    end
    spent.copper = not spent.lacks and copper or nil
    record.spent = spent
    for key, value in pairs(fields or {}) do record[key] = value end
    return record
end
local function Of(records, now, opts)
    local ledger = Build(records, now, opts)
    return ledger.items[LEGGINGS], ledger
end
local function Figures(records, now, opts)
    local item, ledger = Of(records, now, opts)
    return L.Figures(item, { now = ledger.now }), item, ledger
end

T.section("figures: sold, price, rate", function()
    local records = { Made(T0, 1, 30, { { LEATHER, 24, 3000 } }) }
    for i = 1, 22 do records[#records + 1] = Sold(T0 + i * DAY, 38500, { cost = 27000, costAbout = false }) end
    local f = Figures(records, T0 + 30 * DAY)
    T.check("22 units in 22 sales", f.sold.units == 22 and f.sold.sales == 22 and f.sold.uncounted == 0)
    T.check("about 5 a week", f.sold.weekly and math.abs(f.sold.weekly - 22 / 30 * 7) < 1e-9)
    T.eq("since its first record", f.since, T0)
    T.eq("crafted", f.crafted, 30)
    T.eq("none came back", f.back.expired + f.back.cancelled, 0)
    f = Figures({ Made(T0, 1, 3, {}), Sold(T0 + HOUR, 100) }, T0 + DAY - 1)
    T.eq("no rate before a day is over", f.sold.weekly, nil)

    f = Figures({ Made(T0, 1, 3, {}), Sold(T0 + 1, 39500), Sold(T0 + 2, 36000), Sold(T0 + 3, 38500) })
    T.check("the middle price", f.price.mid == 38500 and f.price.low == 36000 and f.price.high == 39500 and not f.price.about)
    f = Figures({ Made(T0, 1, 3, {}), Sold(T0 + 1, 400, { units = 2 }) })
    T.eq("of one unit", f.price.mid, 200)
    f = Figures({ Made(T0, 1, 3, {}), Sold(T0 + 1, 39500), Mail("sold", T0 + 2, { received = 30000 }) })
    T.check("a mail without an invoice: about", f.price.mid == 39500 and f.price.about and f.price.missing == 1)
    local none = Mail("sold", T0 + 2, { received = 30000 })
    none.units = nil
    f = Figures({ Made(T0, 1, 3, {}), none })
    T.check("a mail without a count", f.sold.sales == 1 and f.sold.uncounted == 1 and f.price.mid == nil, tostring(f.sold.uncounted))
end)

T.section("figures: earned", function()
    local records = { Made(T0, 1, 9, { { LEATHER, 9, 900 } }) }
    local want, seed = 0, 7
    for i = 1, 40 do
        seed = (seed * 1103 + 12345) % 100003
        local price, cost = 20000 + seed % 9000, 9000 + seed % 777
        local cut = math.floor(price * 0.05)
        records[#records + 1] = Sold(T0 + i * HOUR, price, { cut = cut, received = price - cut + 600, cost = cost, costAbout = false })
        want = want + price - cut - cost
    end
    local f = Figures(records, T0 + 3 * DAY)
    T.eq("the sum over its sales, to the copper", f.earned.copper, want)
    T.check("exact", not f.earned.about and f.earned.withoutLost == nil and f.noCost.sales == 0)
    T.eq("a sale", f.earned.each, want / 40)

    f = Figures({ Made(T0, 1, 9, {}), Sold(T0 + 1, 10000, { cost = 4000, costAbout = false }), Sold(T0 + 2, 20000) })
    T.check("a sale without a cost is left out", f.earned.copper == 5500 and f.noCost.sales == 1 and f.noCost.copper == 19000)
    T.check("and the figure is not exact", f.earned.about)
    f = Figures({ Made(T0, 1, 9, {}), Sold(T0 + 2, 20000) })
    T.eq("no cost at all: not known", f.earned.copper, nil)

    f = Figures({ Made(T0, 1, 9, {}), Sold(T0 + 1, 10000, { cost = 4000, costAbout = true }) })
    T.check("an estimated material", f.earned.copper == 5500 and f.earned.about)
    f = Figures({ Made(T0, 1, 9, {}), Mail("sold", T0 + 1, { received = 9500, cost = 4000, costAbout = false }) })
    T.check("no invoice", f.earned.copper == 5500 and f.earned.about)

    f = Figures({ Made(T0, 1, 9, {}), List(T0, { auction = 5, auctions = { 5 }, posted = 1, deposit = 700 }), Notice(5, T0 + 24 * HOUR, 5),
        Mail("expired", T0 + 25 * HOUR), Sold(T0 + 26 * HOUR, 10000, { cost = 4000, costAbout = false }) }, T0 + 2 * DAY)
    T.check("a deposit lost is taken off", f.lost.copper == 700 and f.earned.copper == 4800, tostring(f.earned.copper))
    f = Figures({ Made(T0, 1, 9, {}), Mail("expired", T0 + 25 * HOUR), Sold(T0 + 26 * HOUR, 10000, { cost = 4000, costAbout = false }) }, T0 + 2 * DAY)
    T.check("one that is not known is named", f.earned.copper == 5500 and f.earned.about and f.earned.withoutLost == 1 and f.backPrices == nil)
    f = Figures({ Made(T0, 1, 9, {}), Mail("expired", T0 + 25 * HOUR) }, T0 + 2 * DAY)
    T.check("only a return of an unknown deposit: not known", f.earned.copper == nil and f.earned.withoutLost == 1)
end)

T.section("figures: what a sale took", function()
    local records = { Made(T0, 1, 12, {}) }
    for i = 1, 12 do
        local at = T0 + i * 10 * HOUR
        records[#records + 1] = List(at, { auction = i, auctions = { i }, posted = 1 })
        if i <= 9 then records[#records + 1] = Notice(4, at + i * 1000, i) end
        records[#records + 1] = Sold(at + 9 * HOUR, 14450)
    end
    local f = Figures(records, T0 + 10 * DAY)
    T.check("known for 9 of 12", f.took.known == 9 and f.took.of == 12, f.took.known .. " of " .. f.took.of)
    T.check("middle, shortest, longest", f.took.mid == 5000 and f.took.low == 1000 and f.took.high == 9000)
    f = Figures({ Made(T0, 1, 1, {}), Sold(T0 + 1, 100) })
    T.check("known for none", f.took.known == 0 and f.took.mid == nil and f.took.of == 1)
end)

T.section("figures: crafted for", function()
    local f = Figures({ Made(T0, 1, 2, { { LEATHER, 2, 5000 } }), Made(T0 + 1, 2, 1, { { LEATHER, 1, 2700 } }),
        Sold(T0 + 2, 10000, { units = 2, cost = 5000, costAbout = false }) })
    T.check("the lowest and highest, and that of the sold ones", f.cost.low == 2500 and f.cost.high == 2700 and f.cost.mean == 2500
        and not f.cost.about)
    f = Figures({ Made(T0, 1, 1, { { LEATHER, 2, 5000 } }), Made(T0 + 1, 2, 1, { { SCALE, 1, lacks = SCALE } }), Sold(T0 + 2, 10000) })
    T.check("one craft without a cost: about", f.cost.low == 5000 and f.cost.about and f.cost.lacks == SCALE)
    f = Figures({ Made(T0 + 1, 2, 1, { { SCALE, 1, lacks = SCALE } }), Sold(T0 + 2, 10000) })
    T.check("none with one", f.cost.low == nil and f.cost.mean == nil and f.cost.lacks == SCALE)
end)

T.section("figures: totals", function()
    local records = { Made(T0, 1, 9, {}), Craft(HAT, T0 - 50), Craft(POTION) }
    for i, item in ipairs({ LEGGINGS, HAT, POTION }) do
        -- (Costs of a third of a copper: each item is rounded once.)
        for k = 1, 3 do records[#records + 1] = Sold(T0 + k, 10000 + i, { item = item, cut = 500, cost = 3000 + i + 1 / 3, costAbout = i == 2 }) end
        records[#records + 1] = List(T0, { item = item, auction = i, auctions = { i }, posted = 1, deposit = 100 * i })
        records[#records + 1] = Notice(5, T0 + 24 * HOUR, i, { item = item })
        records[#records + 1] = Mail("expired", T0 + 25 * HOUR, { item = item })
    end
    records[#records + 1] = Sold(T0 + 9, 4000, { item = HAT, cut = 200 })
    local ledger = Build(records, T0 + 3 * DAY)
    local totals, earned, crafting, lost, sold = L.Totals(ledger), 0, 0, 0, 0
    for _, id in ipairs(ledger.ids) do
        local f = L.Figures(ledger.items[id], { now = ledger.now })
        earned, crafting, lost, sold = earned + f.earned.copper, crafting + f.earned.crafting, lost + f.lost.copper, sold + f.earned.sold
    end
    T.check("three items", #ledger.ids == 3)
    T.check("the sums of the items", totals.earned == earned and totals.crafting == crafting and totals.lost == lost and totals.sold == sold)
    T.eq("sold less spent is earned", totals.sold - totals.crafting - totals.lost, totals.earned)
    T.check("whole copper", totals.earned == math.floor(totals.earned))
    T.check("about where one is", totals.craftingAbout and totals.earnedAbout)
    T.check("the sale without a cost", totals.sales == 9 and totals.noCost.sales == 1 and totals.noCost.copper == 3800)
    T.eq("since the first", totals.since, T0 - 50)
end)

T.section("marks: under cost", function()
    local C, Report = addon.HistoryCosts, addon.HistoryReport
    local cost = { low = 2000, high = 27104 / 7, about = false }
    local floor = C.LowestPrice(cost.high)
    local f, item = Figures({ Made(T0, 1, 9, {}), List(T0, { price = floor - 1, cost = cost }), List(T0 + 1, { price = floor, cost = cost }),
        List(T0 + 2, { price = 1 }), (function() local r = List(T0 + 3, { bid = floor - 1, cost = cost }) r.price = nil return r end)(),
        (function() local r = List(T0 + 4, { bid = 1, price = floor, cost = cost }) return r end)() })
    local at = {}
    for _, listing in ipairs(item.listings) do at[listing.at - T0] = listing end
    T.check("a copper under it", at[0].under and at[0].under.price == floor - 1 and at[0].under.floor == floor and at[0].under.high == cost.high)
    T.eq("at it: none", at[1].under, nil)
    T.eq("no cost: none", at[2].under, nil)
    T.check("only a bid: judged by it", at[3].under and at[3].under.price == floor - 1)
    T.eq("a low bid beside a buyout: none", at[4].under, nil)
    T.eq("counted", f.under, 2)
    local shown
    for _, row in ipairs(Report.Tooltip({ n = 1, low = cost.low, high = cost.high }, function() end)) do
        if row.left and row.left:find("^List for at least") then shown = row.right end
    end
    T.eq("the tooltip's figure", Report.Money(floor), shown)
end)

T.section("marks: over max", function()
    local function Buy(time, units, paid, max, fields)
        local record = Rec("buy", time, { item = LEATHER, units = units, paid = paid, max = max })
        for key, value in pairs(fields or {}) do record[key] = value end
        return record
    end
    local f, item = Figures({ Made(T0, 1, 9, { { LEATHER, 24, 12000 } }), Sold(T0 + 9, 100), Buy(T0 + 1, 40, 40 * 540, 502), Buy(T0 + 2, 40, 40 * 502, 502),
        Buy(T0 + 3, 40, 40 * 900), Buy(T0 + 4, 10, nil, 502), Buy(T0 + 5, 1, 9999, 1, { item = THREAD }), Buy(T0 + 6, 1, 9999, 1, { house = "other" }) })
    T.check("the purchases of its materials", #item.buys == 4)
    T.check("540 over a max of 502", item.buys[1].over and item.buys[1].each == 540)
    T.check("502 is not, nor without a max or a price", not (item.buys[2].over or item.buys[3].over or item.buys[4].over))
    T.eq("counted", f.over, 1)
end)

T.section("materials for one", function()
    local first = Made(T0, 1, 2, { { LEATHER, 48, 24000 }, { THREAD, 2, 900 } })
    local second = Made(T0 + 1, 2, 1, { { LEATHER, 24, 18000 }, { THREAD, 1, 450 } })
    local bought = Rec("buy", T0 - 5, { item = LEATHER, units = 72, paid = 42000 })
    local item = Of({ bought, first, second, Sold(T0 + 2, 90000, { units = 2, from = { { craft = 1, n = 2 } } }) })
    local m = L.Materials(item)
    T.check("the crafts the sold ones came from", m.basis == "sold" and #m.rows == 2 and m.rows[1].item == LEATHER and m.rows[1].n == 24
        and m.rows[1].each == 500 and m.rows[1].copper == 12000 and m.total == 12450, m.basis .. " " .. #m.rows .. " " .. tostring(m.rows[1].n) .. " " .. tostring(m.rows[1].each) .. " " .. tostring(m.total))
    T.check("a vendor's price, where no purchase is recorded", m.rows[2].vendor and not m.rows[1].vendor)
    item = Of({ bought, first, second, Sold(T0 + 2, 90000) })
    m = L.Materials(item)
    T.check("without that, all of them", m.basis == "all" and m.rows[1].copper == 14000 and m.rows[1].n == 24 and m.total == 14450, m.basis .. " " .. m.rows[1].copper .. " " .. m.total)
    item = Of({ first, Sold(T0 + 2, 90000) }, nil, { oldest = T0 - 100 })
    T.eq("records may have been dropped: no word of a vendor", L.Materials(item).rows[2].vendor, nil)
    item = Of({ Made(T0, 1, 1, { { LEATHER, 1, 500, about = true }, { THREAD, 1, 40 } }), Sold(T0 + 2, 90000) })
    m = L.Materials(item)
    -- (The record does not say which of them is the estimate.)
    T.check("an estimate in the craft: about, and no word of a vendor", m.rows[1].about and m.rows[2].about
        and not m.rows[1].vendor and not m.rows[2].vendor and m.about and m.total == 540)
    item = Of({ Made(T0, 1, 1, { { LEATHER, 1, 500 }, { SCALE, 1, lacks = SCALE } }), Sold(T0 + 2, 90000) })
    m = L.Materials(item)
    T.check("one without a price: no sum", m.rows[1].copper == 500 and m.rows[2].copper == nil and m.total == nil and m.lacks == SCALE)
end)

T.section("figures of damaged and old records", function()
    local f = Figures({ Rec("craft", T0, { item = LEGGINGS, spent = "x" }), Rec("craft", nil, { item = LEGGINGS, spent = { parts = { 5, { item = "a" } }, copper = "z" } }),
        List(T0, { cost = { high = "x" }, price = 0 }), Rec("sold", nil, { item = LEGGINGS, price = "no", cost = {} }), Rec("buy", T0, { item = LEATHER }) })
    T.check("figures, no error", f.sold.sales == 1 and f.cost.low == nil and f.under == 0, f.sold.sales)
    T.check("and materials", #L.Materials((Of({ Rec("craft", T0, { item = LEGGINGS, spent = "x" }), List(T0) }))).rows == 0)
end)

T.section("until when the states of a ledger hold", function()
    local DAY = 24 * HOUR
    local function At(records, now) return Build(records, now) end
    local function State(ledger, i) return ledger.items[LEGGINGS].listings[i].state end
    local two = { Craft(LEGGINGS), List(T0, { auction = 1, duration = 1 }), List(T0 + 10, { auction = 2, duration = 3 }) }
    local ledger = At(two, T0 + 60)
    T.eq("the one that runs out first", ledger.turns, T0 + 2 * HOUR)
    T.eq("a second before: up", State(At(two, ledger.turns - 1), 1), "up")
    local later = At(two, ledger.turns)
    T.check("at that moment: over, the other still up", State(later, 1) == "over" and State(later, 2) == "up")
    T.eq("then the other one's", later.turns, T0 + 10 + DAY)
    T.eq("nothing up: none", At(two, T0 + 3 * DAY).turns, nil)
    T.eq("sold while it was up: none", At({ Craft(LEGGINGS), List(T0, { auction = 1 }),
        Notice(4, T0 + HOUR, 1), Sold(T0 + 2 * HOUR, 14450) }, T0 + 3 * HOUR).turns, nil)

    -- Both a recorded posting and the game's own list say how long: the later one keeps it up.
    local seen = { Craft(LEGGINGS), List(T0, { auction = 1, duration = 1 }), Owned(T0 + HOUR, { up = { [1] = 5 * HOUR } }) }
    ledger = At(seen, T0 + HOUR)
    T.eq("the list's word, when it is later", ledger.turns, T0 + 6 * HOUR)
    T.check("up until then", State(At(seen, ledger.turns - 1), 1) == "up" and State(At(seen, ledger.turns), 1) == "over")
    seen[3] = Owned(T0 + HOUR, { up = { [1] = 60 } })
    T.eq("the posting's, when that is later", At(seen, T0 + HOUR).turns, T0 + 2 * HOUR)
end)

T.finish()
