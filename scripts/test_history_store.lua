-- scripts/test_history_store.lua
--
-- The saved history (LazyProfHistory): what a new save looks like, what every
-- record is given, its limit, damaged and newer saves, that a settings reset
-- leaves it alone, and which item a name means.
--
-- Run from the addon root:  lua5.1 scripts/test_history_store.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")
local T = require("scripts.lib.check").new()

harness.stubWow({ interface = 16001, camelot = true })
local guid = "Player-1-0000AAAA"
_G.UnitGUID = function(unit) return unit == "player" and guid or nil end

local LazyProf = harness.loadLazyProf({ "Core/Constants.lua", "Core/Utils.lua", "Core/CharStore.lua",
    "Modules/Profit/Book.lua", "Modules/History/Costs.lua", "Modules/History/Store.lua" })
local now, house = 1000, "eu-pvp Horde"
LazyProf.Client = {
    Now = function() return now end,
    -- (false: the player's own house, not the one of an auctioneer.)
    AuctionHouseKey = function(_, atAuctionHouse) return atAuctionHouse == false and house or nil end,
}
local H, C = LazyProf.History, LazyProf.HistoryCosts
local Copy = LazyProf.Utils.DeepCopy

local function Open(saved)
    _G.LazyProfHistory = saved
    H:Open()
    return _G.LazyProfHistory
end

-- A table as text, keys sorted: two saves are equal when their texts are.
local function Dump(value)
    if type(value) ~= "table" then return type(value) .. ":" .. tostring(value) end
    local out = {}
    for k, v in pairs(value) do out[#out + 1] = Dump(k) .. "=" .. Dump(v) end
    table.sort(out)
    return "{" .. table.concat(out, ",") .. "}"
end

---------------------------------------------------------------------------
T.section("before it is opened", function()
    local ok, reason = H:Writable()
    T.check("nothing can be written", ok == false and type(reason) == "string", reason)
    T.eq("nor added", H:Add({ kind = "craft" }), nil)
    T.eq("nor read", #H:Records(), 0)
    T.eq("no save is made", _G.LazyProfHistory, nil)
end)

T.section("a fresh save", function()
    local saved = Open(nil)
    T.eq("version, records, costs", Dump(saved), Dump({ version = 1, records = {}, costs = {}, cleaned = true }))
    local ok, reason = H:Writable()
    T.check("can be written", ok == true and reason == nil)

    local mine = { kind = "craft", item = 8212, name = "Wild Leather Leggings", units = 1 }
    local record = H:Add(mine)
    T.check("the record itself comes back", record == mine and saved.records[1] == mine)
    T.check("with time, character and house", record.time == 1000 and record.char == guid and record.house == house)
    T.check("and what it had", record.kind == "craft" and record.item == 8212 and record.units == 1)

    house = nil
    record = H:Add({ kind = "buy" })
    T.check("a house not known is left out", record.house == nil and record.time == 1000)
    house = "eu-pvp Horde"
    T.eq("no table: no record", H:Add("craft"), nil)
    T.eq("no kind: no record", H:Add({ item = 1 }), nil)
    T.eq("two are kept", #H:Records(), 2)

    -- The next login reads what was saved.
    local text = Dump(saved)
    Open(saved)
    T.eq("opened again it is the same", Dump(_G.LazyProfHistory), text)
    T.eq("oldest first", H:Records()[1], mine)
end)

T.section("a record of an earlier moment", function()
    local saved = Open(nil)
    for _, time in ipairs({ 10, 20, 20, 30 }) do H:Add({ kind = "buy", item = time, time = time }) end
    H:Add({ kind = "ended", time = 20 })
    H:Add({ kind = "sold", time = 5 })
    H:Add({ kind = "craft", time = "x" })
    H:Add({ kind = "list", time = 1 })
    local order = {}
    for i, record in ipairs(saved.records) do order[i] = record.kind .. " " .. record.time end
    T.eq("stands before the newer ones, after those of the same", table.concat(order, ", "),
        "sold 5, buy 10, buy 20, buy 20, ended 20, buy 30, craft x, list 1")
end)

T.section("the cost state of a house", function()
    local saved = Open(nil)
    local costs = H:Costs()
    T.eq("of the house of now", saved.costs["eu-pvp Horde"], costs)
    T.eq("the same one each time", H:Costs("eu-pvp Horde"), costs)
    C.Buy(costs, 8172, 2, 200)
    T.eq("another house has its own", next(H:Costs("eu-pvp Alliance")), nil)
    T.eq("what was changed is saved", saved.costs["eu-pvp Horde"][8172].bought.copper, 200)
    saved.costs["eu-pvp Horde"] = 7
    T.eq("a damaged one is replaced", next(H:Costs()), nil)
    T.eq("in the save", type(saved.costs["eu-pvp Horde"]), "table")

    house = nil
    local before = Dump(saved)
    costs = H:Costs()
    C.Buy(costs, 1, 1, 1)
    T.eq("without a house nothing is saved", Dump(saved), before)
    house = "eu-pvp Horde"
end)

T.section("the limit", function()
    local saved = Open(nil)
    C.Craft(H:Costs(), 8212, 1, { { copper = 290000 } })
    local costs = Dump(saved.costs)
    for i = 1, 10001 do
        now = i
        H:Add({ kind = "buy", item = i })
    end
    now = 1000
    T.eq("10000 records", #saved.records, 10000)
    T.eq("as many as it says", H.MOST_RECORDS, 10000)
    T.check("the first is gone", saved.records[1].item == 2 and saved.records[10000].item == 10001)
    T.eq("the costs are as they were", Dump(saved.costs), costs)
end)

T.section("a damaged save", function()
    local good, last = { kind = "buy", item = 1 }, { kind = "sold", item = 2 }
    local saved = Open({ version = 1, records = { "text", good, 5, { item = 3 }, last }, costs = {} })
    local read = H:Records()
    T.check("unreadable records are skipped", #read == 2 and read[1] == good and read[2] == last)
    H:Add({ kind = "craft" })
    T.check("and stay in the save", #saved.records == 6 and saved.records[1] == "text" and saved.records[3] == 5
        and saved.records[4].item == 3)
    T.eq("the new one is read", #H:Records(), 3)

    saved = Open({ version = 1, records = "gone", costs = { x = { [1] = {} } } })
    T.check("records of a wrong type: empty ones", #saved.records == 0 and saved.costs.x ~= nil and H:Add({ kind = "buy" }) ~= nil)
    saved = Open({ version = 1, records = { good }, costs = 12 })
    T.check("costs of a wrong type: empty ones", next(saved.costs) == nil and saved.records[1] == good)
    saved = Open("text")
    T.eq("no table at all: a fresh save", Dump(saved), Dump({ version = 1, records = {}, costs = {}, cleaned = true }))
    saved = Open({ records = { good } })
    T.check("no version: ours", saved.version == 1 and saved.records[1] == good and H:Writable())
end)

T.section("holes in the records", function()
    local r = {}
    for i = 1, 5 do r[i] = { kind = "buy", item = i } end
    local records = { r[1], nil, r[3], "text", r[5] }
    records[9] = r[2]
    records.note = "kept"
    local saved = Open({ version = 1, records = records, costs = {} })
    local read = H:Records()
    T.check("all are read, in order", #read == 4 and read[1] == r[1] and read[2] == r[3] and read[3] == r[5]
        and read[4] == r[2])
    local new = H:Add({ kind = "sold" })
    T.check("a new one comes last", saved.records[6] == new and H:Records()[5] == new)
    T.check("nothing else is dropped", saved.records[3] == "text" and saved.records.note == "kept"
        and saved.records[7] == nil and saved.records[9] == nil)
end)

-- A save as one of 2026-12-27: many cancelled auctions that are not his among his own records.
T.section("cancelled auctions of others", function()
    local function Cancel(auction, more)
        local record = { kind = "ended", via = "cancel", auction = auction, time = 100, char = guid, house = house }
        for key, value in pairs(more or {}) do record[key] = value end
        return record
    end
    local function Foreign(from, to)
        local list = {}
        for id = from, to do list[#list + 1] = Cancel(id) end
        return list
    end
    local mine = {
        { kind = "list", item = 1, units = 3, auction = 10 },                              -- an old row
        { kind = "list", item = 1, units = 2, auction = 11, auctions = { 11, 12 } },
        Cancel(10), Cancel(12),
        { kind = "owned", up = { [20] = 5, [21] = false }, sold = { [22] = 9 }, other = { { auction = 23, item = 1, status = 7 } } },
        Cancel(20), Cancel(21), Cancel(22), Cancel(23),
        { kind = "unlisted", why = "which", auction = 24 }, Cancel(24),
        Cancel(25), { kind = "ended", via = "notice", notice = 4, auction = 25 },          -- named after it
        { kind = "ended", via = "expire", auction = 26 }, Cancel(26),
        { kind = "list", item = 1, auction = 27, char = "Player-1-0000BBBB" }, Cancel(27),
        Cancel(30, { asked = true }), Cancel(31, { fee = 0 }), Cancel(32, { item = 5 }), Cancel(33, { name = "Belt" }), Cancel(30),
        Cancel(34, { note = "a field nobody knows" }), { auction = 35, item = 3 }, Cancel(35),
        Cancel(nil), Cancel("x"), Cancel(0 / 0), Cancel(40, { via = "expire" }), Cancel(41, { via = "later" }),
        "text", 5, { item = 3 },
        { kind = "list", item = 1, auction = {}, auctions = 7 }, { kind = "owned", up = 1, sold = "x", other = { 5, {}, { auction = "y" } } },
    }
    local records, expected = {}, {}
    local function Put(list, keep)
        for _, record in ipairs(list) do
            records[#records + 1] = record
            if keep then expected[#expected + 1] = record end
        end
    end
    for i, record in ipairs(mine) do
        Put(Foreign(1000 * i, 1000 * i + 40), false)
        Put({ record }, true)
    end
    Put({ Cancel(0) }, false)
    Put(Foreign(90000, 90100), false)
    local gone, before = #records - #expected, H:Stamp()
    local saved = Open({ version = 1, serial = 4, records = records, costs = { x = {} }, since = { a = 5 } })
    T.eq("those are removed", H:Removed(), gone)
    T.check("the same table, still version 1", saved.records == records and saved.version == 1 and saved.serial == 4 and saved.since.a == 5)
    local same = #saved.records == #expected
    for i, record in ipairs(expected) do same = same and saved.records[i] == record end
    T.check("his are left, in their order, each untouched", same, #saved.records .. " of " .. #expected)
    T.check("nothing behind the last", saved.records[#expected + 1] == nil and next(saved.records, nil) ~= nil)
    T.check("another stamp: what was built of them is built again", H:Stamp() ~= before)
    T.eq("no record is missing for it", H:Lost(), false)

    before = H:Stamp()
    T.eq("the save says that it was done", saved.cleaned, true)
    Open(saved)
    T.check("opened again: nothing, the same stamp", H:Removed() == 0 and H:Stamp() == before and #saved.records == #expected)
    local text = Dump(saved)
    Open(saved)
    T.eq("to the last field", Dump(saved), text)

    T.check("whose number a record names", H:Names(12) and H:Names(20) and H:Names(23) and H:Names(24) and H:Names(25) and H:Names(30)
        and not H:Names(90000) and not H:Names(0) and not H:Names(nil) and not H:Names("x") and not H:Names(0 / 0))
    H:Add(Cancel(50))
    T.eq("a cancel names none", H:Names(50), false)
    H:Add({ kind = "list", auction = 50 })
    T.eq("a listing does at once", H:Names(50), true)
    H:Name(51)
    T.eq("one said to be his", H:Names(51), true)

    -- From then on the recorder keeps no others: what it kept stays, whatever names it later.
    local late = H:Add(Cancel(51))
    table.remove(saved.records, 2)
    local count = #saved.records
    Open(saved)
    T.check("done once: a cancel nothing names any more is not removed at a later login",
        H:Removed() == 0 and #saved.records == count and Dump(saved):find(Dump(late), 1, true) ~= nil)
    T.eq("nor does it name its auction", H:Names(51), false)
    Open(nil)
    T.eq("another save knows its own", H:Names(50), false)
    Open({ version = 2, records = Foreign(1, 5) })
    T.check("a newer save is left alone", H:Removed() == 0 and #_G.LazyProfHistory.records == 5 and H:Names(1) == false)
end)

T.section("cancelled auctions of others in a damaged save", function()
    local function Cancel(auction) return { kind = "ended", via = "cancel", auction = auction } end
    local odd = { "x", 5, true, 0 / 0, 1 / 0, -1, 0, 1.5, {}, { {} }, { x = 1 }, { [1.5] = 1, y = {} }, function() end }
    for _, field in ipairs({ "auction", "auctions", "up", "sold", "other", "kind", "via", "time", "char", "house" }) do
        for i, value in ipairs(odd) do
            local list, cancel, owned = { kind = "list", auction = 7 }, Cancel(8), { kind = "owned", up = { [9] = 1 } }
            list[field], cancel[field], owned[field] = value, value, value
            local last = { kind = "buy" }
            local records = { Cancel(7), [3] = list, [5] = cancel, [6] = owned, [9] = value, [11] = Cancel(99), [12] = last }
            local ok, why = pcall(Open, { version = 1, records = records, costs = {} })
            local left = {}
            for _, record in ipairs(ok and _G.LazyProfHistory.records or {}) do left[tostring(record)] = true end
            T.check(field .. " odd " .. i .. ": no error, his stay", ok and H:Writable() and left[tostring(list)] and left[tostring(owned)] and left[tostring(last)]
                and not H:Names(99), tostring(why))
        end
    end
    for _, records in ipairs({ "x", 5, {}, { [3] = Cancel(1) }, { x = Cancel(1) } }) do
        T.check("records of another kind", (pcall(Open, { version = 1, records = records })))
    end
end)

T.section("cancelled auctions of others in a full store", function()
    local records = {}
    for i = 1, H.MOST_RECORDS do
        records[i] = i % 2 == 0 and { kind = "buy", item = i, time = i } or { kind = "ended", via = "cancel", auction = i, time = i }
    end
    local saved = Open({ version = 1, records = records, costs = {} })
    T.check("half of it is his", #saved.records == H.MOST_RECORDS / 2 and H:Removed() == H.MOST_RECORDS / 2)
    T.eq("older ones can have been dropped for them: that is kept in mind", H:Lost(), true)
    Open(saved)
    T.eq("also at the next login", H:Lost(), true)
    Open(nil)
    T.eq("not of a fresh save", H:Lost(), false)
    for i = 1, H.MOST_RECORDS do records[i] = { kind = "buy", item = i, time = i } end
    saved = Open({ version = 1, records = records, costs = {} })
    T.check("a full one without any: as it was", #saved.records == H.MOST_RECORDS and saved.lost == nil and H:Lost() == true)
end)

T.section("a version nobody wrote", function()
    for _, version in ipairs({ "2", true, 0, 1.5, -1, 0 / 0 }) do
        local odd = { version = version, records = "packed", costs = 5 }
        local before = Dump(odd)
        local saved = Open(odd)
        local name = "version " .. tostring(version) .. ": "
        local ok, reason = H:Writable()
        T.check(name .. "not writable, with a reason of its own", ok == false and type(reason) == "string"
            and not reason:find("newer", 1, true), reason)
        T.eq(name .. "nothing is added", H:Add({ kind = "buy" }), nil)
        T.check(name .. "untouched", saved == odd and Dump(odd) == before)
    end
    Open(nil)
    T.check("a good save after it is writable", H:Writable())
end)

T.section("a save of a newer version", function()
    local newer = { version = 2, records = "packed", costs = { ["eu-pvp Horde"] = { [1] = { 5 } } }, more = { a = 1 } }
    local before = Dump(Copy(newer))
    local saved = Open(newer)
    T.eq("is the same table", saved, newer)
    local ok, reason = H:Writable()
    T.check("cannot be written, and says why", ok == false and reason:find("newer", 1, true) ~= nil, reason)
    T.eq("nothing is added", H:Add({ kind = "craft" }), nil)
    T.eq("nothing is read", #H:Records(), 0)
    C.Buy(H:Costs(), 1, 1, 1)
    C.Buy(H:Costs("eu-pvp Horde"), 1, 1, 1)
    T.eq("no name is looked up in it", H:Id("x"), nil)
    T.eq("untouched to the last field", Dump(newer), before)
end)

---------------------------------------------------------------------------
T.section("the number of a craft", function()
    local saved = Open(nil)
    T.check("1, then 2", H:NextId() == 1 and H:NextId() == 2)
    Open(saved)
    T.eq("goes on after a reload", H:NextId(), 3)
    T.eq("the last one is saved", saved.serial, 3)

    local function Damaged(serial)
        return { version = 1, serial = serial, costs = {}, records = { { kind = "craft", id = 4 }, { kind = "craft", id = 9 },
            { kind = "craft" }, { kind = "craft", id = "x" }, { kind = "craft", id = 1 / 0 }, { kind = "list", id = 50 }, "text" } }
    end
    Open(Damaged("x"))
    T.check("a damaged one: above every craft there is", H:NextId() == 10 and H:NextId() == 11)
    for _, bad in ipairs({ 0 / 0, 1 / 0, -3, 1.5 }) do
        Open(Damaged(bad))
        T.eq("also " .. tostring(bad), H:NextId(), 10)
    end
    Open(Damaged(nil))
    T.eq("none yet: too", H:NextId(), 10)

    local newer = { version = 2, serial = 5 }
    Open(newer)
    T.check("a newer save gives none and is untouched", H:NextId() == nil and newer.serial == 5)
end)

T.section("whether something changed", function()
    local saved = Open(nil)
    local before = H:Stamp()
    H:Records() H:Costs() H:Id("x") H:NextId() H:Add("no record")
    T.eq("reading changes nothing", H:Stamp(), before)
    H:Add({ kind = "buy" })
    local added = H:Stamp()
    T.check("a record does", type(added) == "number" and added ~= before)
    H:Touch()
    T.check("so does a record changed in place", H:Stamp() ~= added and H:Stamp() ~= before)
    T.eq("it is not saved", Dump(saved), Dump({ version = 1, serial = 1, cleaned = true, records = saved.records, costs = saved.costs }))
end)

T.section("since when all is recorded", function()
    local saved = Open(nil)
    T.check("not yet", H:Since(guid) == nil and saved.since == nil)
    now = 2000
    H:MarkSince()
    now = 3000
    H:MarkSince()
    T.eq("written once", H:Since(guid), 2000)
    Open(saved)
    T.eq("read after a reload", H:Since(guid), 2000)
    T.check("another character has none", H:Since("Player-1-0000BBBB") == nil and H:Since(nil) == nil)
    local mine = guid
    guid = "Player-1-0000BBBB"
    H:MarkSince()
    T.check("but his own", H:Since(guid) == 3000 and H:Since(mine) == 2000)
    guid = nil
    H:MarkSince()
    guid = mine

    for name, since in pairs({ ["the field"] = 5, ["the moment"] = { [guid] = "x" } }) do
        Open({ version = 1, since = since })
        T.eq(name .. " damaged: none", H:Since(guid), nil)
        H:MarkSince()
        T.eq(name .. " damaged: written anew", H:Since(guid), 3000)
    end
    local newer = { version = 2, since = { [guid] = 7 } }
    Open(newer)
    H:MarkSince()
    T.check("a newer save: unread, untouched", H:Since(guid) == nil and newer.since[guid] == 7)

    local record = { kind = "craft", id = 12 }
    saved = Open({ version = 1, serial = 12, since = { [guid] = 7 }, records = { record }, cleaned = true, costs = {} })
    T.check("a save with both opens as it is", H:Writable() and saved.version == 1 and saved.serial == 12
        and H:Since(guid) == 7 and H:Records()[1] == record)
    now = 1000
end)

---------------------------------------------------------------------------
T.section("which item a name means", function()
    Open(nil)
    LazyProf.db.global.profitBooks = {
        leatherworking = { recipes = {
            [1] = { id = 1, name = "Wild Leather Vest", output = 8211 },
            [2] = { id = 2, name = "Twice", output = 21 },
            [3] = { id = 3, name = "Enchant" },
            [4] = { id = 4, name = "Known", output = 41 },
        } },
        tailoring = { recipes = {
            [5] = { id = 5, name = "Twice", output = 22 },
            [6] = { id = 6, name = "Wild Leather Vest", output = 8211 },
        } },
        broken = 5,
        brokenRecipes = { recipes = "text" },
        brokenRecipe = { recipes = { [7] = 5, [8] = "x", [9] = { id = 9, name = "Beside", output = 91 } } },
    }
    H:Add({ kind = "craft", item = 8212, name = "Wild Leather Leggings" })
    H:Add({ kind = "list", item = 8212, name = "Wild Leather Leggings" })
    H:Add({ kind = "list", item = 31, name = "Doubled" })
    H:Add({ kind = "craft", item = 32, name = "Doubled" })
    H:Add({ kind = "buy", item = 33, name = "Bought" })
    H:Add({ kind = "craft", name = "Without id" })
    H:Add({ kind = "list", item = 40, name = "Known" })
    T.eq("crafted and listed", H:Id("Wild Leather Leggings"), 8212)
    T.eq("two items of one name", H:Id("Doubled"), nil)
    T.eq("a purchase does not count", H:Id("Bought"), nil)
    T.eq("a record without an item", H:Id("Without id"), nil)
    T.eq("what a recipe of a saved book makes", H:Id("Wild Leather Vest"), 8211)
    T.eq("two recipes of one name, two items", H:Id("Twice"), nil)
    T.eq("a recipe that makes no item", H:Id("Enchant"), nil)
    T.eq("a record goes before the books", H:Id("Known"), 40)
    T.eq("beside damaged recipes", H:Id("Beside"), 91)
    T.eq("nobody knows it", H:Id("Nothing"), nil)
    T.eq("no name", H:Id(nil), nil)
end)

---------------------------------------------------------------------------
T.section("what was paid, until its mail comes", function()
    local function Paid(item, units, total) return { item = item, units = units, total = total } end
    now, guid = 5000000, "Player-1-0000AAAA"
    local saved = Open(nil)
    T.eq("nothing remembered: nothing", H:TakePaid(4304, 20), nil)
    T.eq("and no field is made", saved.paid, nil)
    H:NotePaid(Paid(4304, 20, 6000))
    T.eq("another number of units", H:TakePaid(4304, 19), nil)
    T.eq("another item", H:TakePaid(4305, 20), nil)
    Open(saved)
    T.eq("the total, also after a reload", H:TakePaid(4304, 20), 6000)
    T.eq("once", H:TakePaid(4304, 20), nil)

    H:NotePaid(Paid(4304, 20, 6000))
    guid = "Player-1-0000BBBB"
    T.eq("another character has his own", H:TakePaid(4304, 20), nil)
    H:NotePaid(Paid(4304, 20, 9000))
    guid = "Player-1-0000AAAA"
    T.eq("and takes none of this one's", H:TakePaid(4304, 20), 6000)

    -- Two that fit.
    H:NotePaid(Paid(4304, 20, 6000))
    H:NotePaid(Paid(4304, 20, 7000))
    T.eq("two prices, nothing to tell them apart: none", H:TakePaid(4304, 20), nil)
    T.eq("the total of an invoice does", H:TakePaid(4304, 20, { units = 20, total = 6000 }), 6000)
    T.eq("which leaves the other", H:TakePaid(4304, 20), 7000)
    for _ = 1, 2 do H:NotePaid(Paid(4304, 20, 6000)) end
    T.check("two at one price: each once", H:TakePaid(4304, 20) == 6000 and H:TakePaid(4304, 20) == 6000
        and H:TakePaid(4304, 20) == nil)
    H:NotePaid(Paid(4304, 20, 6000))
    H:NotePaid(Paid(4304, 20, 7000))
    T.eq("an invoice of no known total: the newest goes", H:TakePaid(4304, 20, { units = 20, total = 5 }), 7000)
    T.eq("the older stays", H:TakePaid(4304, 20), 6000)

    -- In parts: the units of one mail come in several stacks.
    H:NotePaid(Paid(4304, 45, 9000))
    local cost, first = H:TakePaid(4304, 20, { rest = 45 })
    T.eq("a part: its share", cost, 4000)
    H:NotePaid(Paid(4304, 45, 4500))
    T.eq("a full mail is not one begun", H:TakePaid(4304, 20, { rest = 45 }), 2000)
    T.eq("two rests of two prices: none", H:TakePaid(4304, 20, { rest = 25 }), nil)
    T.eq("but the one the mail began with", H:TakePaid(4304, 20, { rest = 25, of = first }), 4000)
    T.eq("the rest of it", H:TakePaid(4304, 5), 1000)
    T.eq("not by the units of another mail", H:TakePaid(4304, 25, { units = 25 }), nil)
    T.eq("the rest of the other, by those of its own", H:TakePaid(4304, 25, { units = 45 }), 2500)
    T.eq("and none", H:TakePaid(4304, 5), nil)

    -- 50 kept, 31 days.
    saved = Open(nil)
    for i = 1, 51 do H:NotePaid(Paid(i, 1, i * 10)) end
    T.check("50 are kept, the oldest goes", H:TakePaid(1, 1) == nil and H:TakePaid(2, 1) == 20 and H:TakePaid(51, 1) == 510)
    saved = Open(nil)
    H:NotePaid(Paid(4304, 20, 6000))
    H:NotePaid(Paid(8153, 1, 28))
    now = now + 31 * 86400
    T.eq("31 days", H:TakePaid(4304, 20), 6000)
    now = now + 1
    T.eq("no longer", H:TakePaid(8153, 1), nil)
    H:NotePaid(Paid(4304, 20, 6000))
    T.eq("what is too old leaves the save", #saved.paid[guid], 1)

    -- What is no purchase.
    saved = Open(nil)
    for _, bad in ipairs({ "text", {}, Paid(4304, 0, 5), Paid(4304, 1, 0), Paid("4304", 1, 5), Paid(4304, 1, 0 / 0),
                           Paid(4304, 1, math.huge) }) do
        T.eq("refused", H:NotePaid(bad), false)
    end
    T.eq("none makes the field", saved.paid, nil)
    local mine = guid
    guid = nil
    T.check("no character: nothing", H:NotePaid(Paid(4304, 1, 5)) == false and H:TakePaid(4304, 1) == nil and saved.paid == nil)
    guid = mine

    -- Damaged.
    for name, damaged in pairs({ ["the field"] = 5, ["the character's"] = { [guid] = "x" } }) do
        saved = Open({ version = 1, paid = damaged })
        T.eq(name .. " of a wrong type: nothing", H:TakePaid(4304, 20), nil)
        T.check(name .. ": goes on", H:NotePaid(Paid(4304, 20, 6000)) == true and H:TakePaid(4304, 20) == 6000)
    end
    local good = { item = 4304, units = 20, total = 6000, time = now }
    local list = { "x", { item = 4304, units = 20, total = "much", time = now }, { item = 4304, units = 20, total = 5 },
        { item = 4304, units = 20, total = 5, time = now, left = "x" }, { item = 4304, units = 20, total = 5, time = now, left = 0 } }
    list[7] = good
    Open({ version = 1, paid = { [guid] = list, other = 7 } })
    T.check("damaged ones are passed over, holes too", H:TakePaid(4304, 20) == 6000 and H:TakePaid(4304, 20) == nil)

    local newer = { version = 2, paid = { [guid] = { good } } }
    local before = Dump(newer)
    Open(newer)
    T.check("a newer save: unused", H:TakePaid(4304, 20) == nil and H:NotePaid(Paid(4304, 1, 5)) == false)
    T.eq("and untouched", Dump(newer), before)
    now = 1000
end)

---------------------------------------------------------------------------
T.section("the addon", function()
    assert(loadfile("Core/Init.lua"))("LazyProf", LazyProf)
    LazyProf.Recalculate = function() end

    -- OnEnable opens it first, whatever comes after.
    _G.LazyProfHistory = nil
    LazyProf.Professions = { Initialize = function()
        T.eq("it is open before anything else starts", type(_G.LazyProfHistory), "table")
        error("far enough")
    end }
    LazyProf.dependencyCheckFailed = true
    LazyProf:OnEnable()
    T.eq("not without the recipe library", _G.LazyProfHistory, nil)
    LazyProf.dependencyCheckFailed = nil
    T.check("OnEnable came to the professions", not pcall(LazyProf.OnEnable, LazyProf))
    T.check("and records can be added", H:Writable())

    H:Add({ kind = "craft", item = 1 })
    C.Buy(H:Costs(), 1, 1, 1)
    local saved, before = _G.LazyProfHistory, Dump(_G.LazyProfHistory)
    LazyProf.db.ResetDB = function(db) db.global, db.profile, db.char = {}, {}, {} end
    LazyProf:ResetSettings()
    T.check("a settings reset leaves it", _G.LazyProfHistory == saved and Dump(saved) == before)
    T.eq("and it goes on", H:Add({ kind = "buy" }), saved.records[2])
end)

T.section("the toc", function()
    local toc = assert(io.open("LazyProf.toc")):read("*a"):gsub("\r", "")
    T.check("saves the history beside the settings",
        toc:find("## SavedVariables: LazyProfDB, LazyProfHistory\n", 1, true) ~= nil)
    T.check("loads both files after the profit view", toc:find("Modules\\Profit\\Profit.lua\nModules\\History\\Costs.lua\n"
        .. "Modules\\History\\Store.lua\n", 1, true) ~= nil)
end)

T.finish()
