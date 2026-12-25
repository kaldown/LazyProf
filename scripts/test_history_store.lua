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
    T.eq("version, records, costs", Dump(saved), Dump({ version = 1, records = {}, costs = {} }))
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
    T.eq("no table at all: a fresh save", Dump(saved), Dump({ version = 1, records = {}, costs = {} }))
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
