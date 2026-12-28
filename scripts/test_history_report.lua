-- scripts/test_history_report.lua
--
-- What is shown of the history: the lines in an item's tooltip, the report of
-- /lp diag sales, and the texts of a settings reset. The real costs and save; fake: the
-- client adapter and the window the report is shown in.
--
-- Run from the addon root:  lua5.1 scripts/test_history_report.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")
local T = require("scripts.lib.check").new()

local LEGGINGS, HIDE, THREAD, BOOTS = 8212, 8172, 14341, 8197
local NAMES = { [LEGGINGS] = "Blue Leggings", [HIDE] = "Cured Hide", [THREAD] = "Rune Thread", [BOOTS] = "Red Boots" }
local HOUSE, DAY = "eu-pvp Horde", 86400
local NOW = 1766600000

local function NameOf(id) return NAMES[id] end

local function Setup()
    harness.stubWow({ interface = 16001, camelot = true })
    _G.date = os.date
    local addon = harness.loadLazyProf({ "Core/Constants.lua", "Core/Utils.lua", "Core/Config.lua", "Core/CharStore.lua",
        "Modules/Profit/Book.lua", "Modules/Profit/Items.lua", "Modules/Profit/View.lua",
        "Modules/History/Costs.lua", "Modules/History/Store.lua", "Modules/History/Crafts.lua",
        "Modules/History/Takes.lua", "Modules/History/Recorder.lua", "Modules/History/Report.lua", "Core/Init.lua" })
    addon.ClientFamily = "forever"
    local env = { addon = addon, printed = {}, names = NAMES }
    addon.Client = {
        Now = function() return NOW end,
        AuctionHouseKey = function() return HOUSE end,
        GetItemInfo = function(_, id) return env.names[id] end,
        ItemFacts = function(_, id) return env.facts and env.facts[id] end,
        StartItemTooltip = function(_, linesOf) env.linesOf = linesOf return env.missing end,
    }
    addon.Print = function(_, text) env.printed[#env.printed + 1] = text end
    addon.ShowDiagnosticOutput = function(_, text) env.text = text end
    addon.Recalculate = function() end
    _G.LazyProfHistory = nil
    addon.History:Open()
    return env
end

local addon = Setup().addon
local Report, C = addon.HistoryReport, addon.HistoryCosts

local function Join(lines) return lines and table.concat(lines, "\n") end
local function Known(copper, about) return { { copper = copper, about = about or false } } end
local function Has(text, line) return ("\n" .. text .. "\n"):find("\n" .. line .. "\n", 1, true) ~= nil end

---------------------------------------------------------------------------
-- "left: right" of each row, the title alone.
local function Rows(rows)
    local out = {}
    for i, row in ipairs(rows or {}) do out[i] = row.title or row.left .. ": " .. row.right end
    return rows and table.concat(out, "\n") or nil
end
local LAST = NOW - 3 * DAY
local DATED = "Last crafted: " .. os.date("%Y-%m-%d %H:%M", LAST)

T.section("the tooltip", function()
    local function Lines(...)
        local state = {}
        for _, uses in ipairs({ ... }) do C.Craft(state, LEGGINGS, 1, uses) end
        return Rows(Report.Tooltip(C.Of(state, LEGGINGS), NameOf))
    end
    T.eq("one cost", Lines(Known(290000)),
        "LazyProf\nCrafted for: 29g\nList for at least (5% cut): 30g 52s 64c")
    T.eq("an estimate", Lines(Known(290000, true)),
        "LazyProf\nCrafted for: about 29g\nList for at least (5% cut): 30g 52s 64c")
    T.eq("two costs: the dearer one is what it lists at", Lines(Known(291200), Known(284000)),
        "LazyProf\nCrafted for: 28g 40s to 29g 12s\nList for at least (5% cut): 30g 65s 27c")
    T.eq("two costs, one an estimate", Lines(Known(291200, true), Known(284000)),
        "LazyProf\nCrafted for: about 28g 40s to 29g 12s\nList for at least (5% cut): 30g 65s 27c")
    T.eq("two costs that read the same are one", Lines(Known(1000.2), Known(1000.4)),
        "LazyProf\nCrafted for: 10s\nList for at least (5% cut): 10s 54c")
    T.eq("a reagent without a price", Lines({ { about = false, lacks = THREAD } }),
        "LazyProf\nCrafted for: not known (no price for Rune Thread)")
    T.eq("one lot of two: no figure", Lines(Known(290000), { { about = false, lacks = THREAD } }),
        "LazyProf\nCrafted for: not known (no price for Rune Thread)")
    T.eq("not known which", Lines({ { about = false, lacks = true } }),
        "LazyProf\nCrafted for: not known (no price for a reagent)")
    T.eq("a name that is not there yet", Lines({ { about = false, lacks = 99 } }),
        "LazyProf\nCrafted for: not known (no price for a reagent)")
    T.eq("it cost nothing: no price to list at", Lines(Known(0)), "LazyProf\nCrafted for: 0c")
    T.eq("under half a copper is not nothing", Lines(Known(0.3)),
        "LazyProf\nCrafted for: 1c\nList for at least (5% cut): 1c")
    T.eq("nor beside a dearer one", Lines(Known(0.3, true), Known(500)),
        "LazyProf\nCrafted for: about 1c to 5s\nList for at least (5% cut): 5s 27c")
    T.eq("no lot", Report.Tooltip(nil, NameOf), nil)
    T.eq("one that cannot be put up: its cost alone",
        Rows(Report.Tooltip({ n = 1, low = 290000, high = 290000, about = false }, NameOf, true)), "LazyProf\nCrafted for: 29g")
    local state = {}
    C.Craft(state, LEGGINGS, 1, Known(290000), LAST)
    T.eq("the day of the last craft", Rows(Report.Tooltip(C.Of(state, LEGGINGS), NameOf)),
        "LazyProf\nCrafted for: 29g\nList for at least (5% cut): 30g 52s 64c\n" .. DATED)
    C.Craft(state, LEGGINGS, 1, { { about = false, lacks = THREAD } }, LAST)
    T.eq("also without a cost", Rows(Report.Tooltip(C.Of(state, LEGGINGS), NameOf)),
        "LazyProf\nCrafted for: not known (no price for Rune Thread)\n" .. DATED)

    local rows = Report.Tooltip({ n = 1, low = 5, high = 5, about = false, last = LAST }, NameOf)
    T.check("the price to list at stands out", rows[3].color ~= rows[2].color and rows[3].color ~= rows[4].color)

    -- A sale at the price shown gives the cost back, a copper less does not.
    local bad
    for copper = 1, 3000 do
        local each = copper * 7 / 3
        local price = C.LowestPrice(each)
        if price * 0.95 < each - 1e-4 or (price - 1) * 0.95 >= each then bad = bad or each end
    end
    T.eq("never a price that loses, never one too high", bad, nil)
end)

---------------------------------------------------------------------------
local function Sales(records, costs, notes, opts)
    opts = opts or {}
    opts.now, opts.nameOf = opts.now or NOW, opts.nameOf or NameOf
    if opts.house == nil then opts.house = HOUSE end
    return Join(Report.Sales(records, costs or {}, notes or {}, opts))
end

local function Rec(kind, fields)
    local record = { kind = kind, time = NOW, char = "Player-1", house = HOUSE, item = LEGGINGS,
                     name = "Blue Leggings", units = 1 }
    for k, v in pairs(fields or {}) do
        if v == "none" then record[k] = nil else record[k] = v end
    end
    return record
end
local function Sold(fields)
    local record = Rec("sold", { price = 320000, cut = 16000, deposit = 1500, received = 305500, cost = 290000, costAbout = false })
    for k, v in pairs(fields or {}) do
        if v == "none" then record[k] = nil else record[k] = v end
    end
    return record
end

T.section("the report: its head", function()
    local text = Sales({})
    T.eq("nothing", text:match("^[^\n]*"), "sales: nothing recorded yet.")
    T.check("the house", Has(text, "auction house: eu-pvp Horde"))
    T.check("and no event", Has(text, "nothing yet"))
    T.check("no empty lists", not text:find("records ==", 1, true) and not text:find("Items", 1, true))
    T.check("a house not known", Has(Sales({}, nil, nil, { house = false }), "auction house: not known, so no cost is kept"))
    text = Sales({}, nil, { "10:00:00 cast 1" }, { reason = "The saved history is from a newer version of LazyProf." })
    T.eq("why it is not written", text:match("^[^\n]*"), "sales: The saved history is from a newer version of LazyProf.")
    T.check("it does not say that nothing is recorded", not text:find("nothing recorded", 1, true))
    T.check("the events are still there", Has(text, "10:00:00 cast 1"))

    text = Sales({ Rec("craft", { time = NOW - 5 * DAY }), Rec("buy", { time = NOW - 7 * DAY }), Sold() })
    T.eq("records and the oldest day", text:match("^[^\n]*"),
        "sales: 3 records since " .. os.date("%Y-%m-%d", NOW - 7 * DAY) .. " (7 days)")
    T.eq("one", Sales({ Sold() }):match("^[^\n]*"), "sales: 1 record since " .. os.date("%Y-%m-%d", NOW) .. " (0 days)")
end)

T.section("the report: a line an item", function()
    T.check("sold: after the cut, without the deposit", Has(Sales({ Sold() }), "Blue Leggings: sold 1 for 30g 40s (earned 1g 40s)"))
    local records = { Rec("craft", { units = 12, crafts = 12 }), Rec("list", { units = 12 }) }
    for i = 1, 7 do records[#records + 1] = Sold({ price = 40000, cut = 2000, cost = 36000, received = 38000, deposit = 0 }) end
    records[#records + 1] = Rec("expired", { units = 3 })
    records[#records + 1] = Rec("cancelled", { units = 2 })
    T.check("every part", Has(Sales(records),
        "Blue Leggings: crafted 12, listed 12, sold 7 for 26g 60s (earned 1g 40s), expired 3, cancelled 2"))
    T.check("a loss is a figure too", Has(Sales({ Sold({ cost = 320050 }) }), "Blue Leggings: sold 1 for 30g 40s (earned -1g 60s 50c)"))
    T.check("an estimated cost", Has(Sales({ Sold({ costAbout = true }) }), "Blue Leggings: sold 1 for 30g 40s (earned about 1g 40s)"))
    T.check("no cost", Has(Sales({ Sold({ cost = "none" }) }), "Blue Leggings: sold 1 for 30g 40s (earned not known)"))
    T.check("one of two", Has(Sales({ Sold(), Sold({ cost = "none" }) }),
        "Blue Leggings: sold 2 for 60g 80s (earned 1g 40s, not known for 1 sale)"))
    T.check("no invoice: the deposit can be in it", Has(Sales({ Sold({ price = "none", cut = "none", deposit = "none" }) }),
        "Blue Leggings: sold 1 for about 30g 55s (earned about 1g 55s)"))
    T.check("units not known", Has(Sales({ Sold({ units = "none", cost = "none" }), Sold({ units = 2, cost = "none" }),
        Rec("list", { units = "none" }) }),
        "Blue Leggings: listed an unknown number, sold 2 and an unknown number for 60g 80s (earned not known)"))
    T.check("only bought: no line", not Has(Sales({ Rec("buy", { item = HIDE, name = "Cured Hide", paid = 5 }) }), "Cured Hide:"))
    T.check("nothing for a craft without an item", Sales({ Rec("craft", { item = "none", name = "none", units = "none", recipe = 7418 }) })
        :find("== Items you crafted or put up (0) ==", 1, true) ~= nil)

    -- A sale of which only the name is known.
    T.check("goes to the one item of that name", Has(Sales({ Rec("list"), Sold({ item = "none", cost = "none" }) }),
        "Blue Leggings: listed 1, sold 1 for 30g 40s (earned not known)"))
    local text = Sales({ Rec("list"), Rec("list", { item = 77 }), Sold({ item = "none", cost = "none" }) })
    T.check("two items of that name: a line of its own", Has(text, "Blue Leggings: sold 1 for 30g 40s (earned not known)")
        and Has(text, "Blue Leggings: listed 1"))
    text = Sales({ Rec("craft"), Rec("craft", { house = "eu-pvp Alliance", units = 3 }), Rec("craft", { house = "none", units = 4 }) })
    T.check("another house has lines of its own", Has(text, "Blue Leggings: crafted 1")
        and Has(text, "Blue Leggings (eu-pvp Alliance): crafted 3") and Has(text, "Blue Leggings (auction house not known): crafted 4"))

    -- What is left, as the tooltip counts it.
    local costs = {}
    C.Craft(costs, LEGGINGS, 2, Known(568000))
    C.Craft(costs, LEGGINGS, 1, Known(291200, true))
    C.Craft(costs, BOOTS, 1, { { lacks = THREAD } })
    text = Sales({ Rec("craft", { units = 3 }), Rec("craft", { item = BOOTS, name = "Red Boots" }) }, costs)
    T.check("what is left and its cost", Has(text, "Blue Leggings: crafted 3\n  not sold or used yet, as far as recorded: 3, crafted for about 28g 40s to 29g 12s"))
    T.check("its cost not known", Has(text, "Red Boots: crafted 1\n  not sold or used yet, as far as recorded: 1, cost not known (no price for Rune Thread)"))
    T.check("by name", text:find("Blue Leggings:", 1, true) < text:find("Red Boots:", 1, true))
end)

T.section("the report: the records in words", function()
    local at = os.date("%Y-%m-%d %H:%M", NOW)
    local function Words(record) return Sales({ record }):match("oldest first%) ==\n([^\n]*)") end
    T.eq("a craft of the order", Words(Rec("craft", { crafts = 2, units = 2, order = true, sellTo = "auction", cost = 285000,
        vendor = 11585, listing = 320000, listingDays = 0,
        spent = { copper = 580000, about = true, parts = { { item = HIDE, n = 12, copper = 540000.4 }, { item = THREAD, n = 2, copper = 40000 } } } })),
        at .. " crafted 2 x Blue Leggings (2 crafts, counted in the order, to sell at auction): materials about 58g"
        .. " (12 x Cured Hide 54g, 2 x Rune Thread 4g); at that time: one craft 28g 50s, a vendor pays 1g 15s 85c each, the auction price 32g each")
    T.eq("several items a craft: what is for a craft and what for one item", Words(Rec("craft", { crafts = 2, units = 10,
        order = true, sellTo = "vendor", cost = 1000, vendor = 100, listing = 300, listingDays = 1, spent = { copper = 2000, parts = {} } })),
        at .. " crafted 10 x Blue Leggings (2 crafts, counted in the order, to sell to a vendor): materials 20s"
        .. "; at that time: one craft 10s, a vendor pays 1s each, the auction price 3s each (1 day old)")
    T.check("a craft of the order to disenchant", Words(Rec("craft", { crafts = 1, units = 1, order = true,
        sellTo = "disenchant", spent = { copper = 2000, parts = {} } })):find("counted in the order, to disenchant)", 1, true))
    T.eq("a craft of no order, cost not known", Words(Rec("craft", { crafts = 1, vendor = 0, listing = 5, listingDays = 4,
        spent = { lacks = THREAD, parts = { { item = THREAD, n = 1 } } } })),
        at .. " crafted 1 x Blue Leggings (1 craft): materials not known (no price for Rune Thread; 1 x Rune Thread not known)"
        .. "; at that time: a vendor pays 0c each, the auction price 5c each (4 days old)")
    T.eq("an enchant", Words(Rec("craft", { item = "none", name = "none", units = "none", recipe = 7418, crafts = 1,
        spent = { copper = 100, parts = {} } })), at .. " crafted recipe 7418 (1 craft): materials 1s")
    T.eq("a purchase", Words(Rec("buy", { item = HIDE, name = "Cured Hide", units = 20, paid = 10000, max = 505 })),
        at .. " bought 20 x Cured Hide for 1g, max price 5s 5c")
    T.eq("a purchase without a price", Words(Rec("buy", { units = 1 })), at .. " bought 1 x Blue Leggings, price not known")
    T.eq("a listing", Words(Rec("list", { units = 3, price = 320000, bid = 300000, duration = 2, deposit = 1500, auction = 55 })),
        at .. " listed 3 x Blue Leggings at 32g each, bid 30g, duration 2 of 3, deposit 15s, auction 55")
    T.eq("a listing with a bid alone, units not known", Words(Rec("list", { units = "none", bid = 300000 })),
        at .. " listed Blue Leggings (units not known), bid 30g")
    T.eq("a sale", Words(Sold()), at .. " sold 1 x Blue Leggings for 32g, cut 1g 60s, deposit back 15s, received 30g 55s; cost 29g")
    T.eq("a sale without an invoice", Words(Sold({ price = "none", cut = "none", deposit = "none", cost = "none" })),
        at .. " sold 1 x Blue Leggings, received 30g 55s; cost not known")
    T.eq("expired", Words(Rec("expired", { units = 2 })), at .. " expired: 2 x Blue Leggings")
    T.eq("cancelled", Words(Rec("cancelled")), at .. " cancelled: 1 x Blue Leggings")
    T.eq("a name from the item", Words(Rec("expired", { name = "none" })), at .. " expired: 1 x Blue Leggings")
    T.eq("a kind of another version", Words(Rec("vendor")), at .. " vendor: 1 x Blue Leggings")

    local records = {}
    for i = 1, 45 do records[i] = Rec("expired", { units = i }) end
    local text = Sales(records)
    T.check("the last 40", Has(text, "== The last 40 records (oldest first) ==") and Has(text, at .. " expired: 6 x Blue Leggings")
        and not Has(text, at .. " expired: 5 x Blue Leggings") and Has(text, at .. " expired: 45 x Blue Leggings"))
end)

---------------------------------------------------------------------------
-- A save of before an auction's end, the own list and the numbers of a row were recorded:
-- the report of it, to the byte.
local function OldSave()
    local costs = {}
    C.Craft(costs, LEGGINGS, 2, Known(580000, true), NOW - DAY)
    return {
        Rec("buy", { time = NOW - 2 * DAY, last = NOW - 2 * DAY, item = HIDE, name = "Cured Hide", units = 20, paid = 10000,
            max = 505, daysLeft = 29.75 }),
        Rec("craft", { time = NOW - DAY, last = NOW - DAY, recipe = 7, crafts = 3, units = 3, order = true, sellTo = "auction",
            cost = 285000, vendor = 11585, listing = 320000, listingDays = 0,
            spent = { copper = 870000, about = true, parts = { { item = HIDE, n = 12, copper = 870000 } } } }),
        Rec("list", { units = 3, price = 320000, bid = 300000, duration = 2, deposit = 1500, auction = 55 }),
        Rec("list", { units = "none", price = 330000, duration = 3 }),
        Sold({ daysLeft = 29.9 }),
        Sold({ item = "none", name = "Blue Hat", cost = "none", costAbout = "none", daysLeft = 28.5 }),
        Rec("expired", { daysLeft = 29.96 }),
        Rec("cancelled", { daysLeft = 29.99 }),
    }, costs, { "10:00:00 cast 1", "10:00:02 auction 55 recorded" }
end
local OLD_REPORT = [[
sales: 8 records since @DAY (2 days)
auction house: eu-pvp Horde

== Items you crafted or put up (2) ==
Blue Hat: sold 1 for 30g 40s (earned not known)
Blue Leggings: crafted 3, listed 3 and an unknown number, sold 1 for 30g 40s (earned 1g 40s), expired 1, cancelled 1
  not sold or used yet, as far as recorded: 2, crafted for about 29g

== The last 40 records (oldest first) ==
@BUY bought 20 x Cured Hide for 1g, max price 5s 5c
@CRAFT crafted 3 x Blue Leggings (3 crafts, counted in the order, to sell at auction): materials about 87g (12 x Cured Hide 87g); at that time: one craft 28g 50s, a vendor pays 1g 15s 85c each, the auction price 32g each
@NOW listed 3 x Blue Leggings at 32g each, bid 30g, duration 2 of 3, deposit 15s, auction 55
@NOW listed Blue Leggings (units not known) at 33g each, duration 3 of 3
@NOW sold 1 x Blue Leggings for 32g, cut 1g 60s, deposit back 15s, received 30g 55s; cost 29g
@NOW sold 1 x Blue Hat for 32g, cut 1g 60s, deposit back 15s, received 30g 55s; cost not known
@NOW expired: 1 x Blue Leggings
@NOW cancelled: 1 x Blue Leggings

== What the game said this session (the last 40, oldest first) ==
10:00:00 cast 1
10:00:02 auction 55 recorded]]

T.section("the report: a save of the version before", function()
    local function At(time) return os.date("%Y-%m-%d %H:%M", time) end
    local want = OLD_REPORT:gsub("@%u+", { ["@BUY"] = At(NOW - 2 * DAY), ["@CRAFT"] = At(NOW - DAY), ["@NOW"] = At(NOW),
        ["@DAY"] = os.date("%Y-%m-%d", NOW - 2 * DAY) })
    T.eq("reads as it did", Sales(OldSave()), want)
end)

T.section("the report: what the mailbox did", function()
    local text = Sales(OldSave(), nil, { "a note" }, { mailbox = "mailbox this session: asked for 3 things" })
    T.check("its line stands under the heading", text:find("oldest first) ==\nmailbox this session: asked for 3 things\na note", 1, true) ~= nil,
        text:sub(-200))
end)

T.section("the report: how auctions ended", function()
    local at = os.date("%Y-%m-%d %H:%M", NOW)
    local function Words(record) return Sales({ record }):match("oldest first%) ==\n([^\n]*)") end
    local function Bare(kind, fields)
        local record = Rec(kind, { item = "none", name = "none", units = "none" })
        for key, value in pairs(fields or {}) do record[key] = value end
        return record
    end
    T.eq("a cancel", Words(Bare("ended", { via = "cancel", auction = 77, fee = 1200 })), at .. " cancelled: auction 77, fee 12s")
    T.eq("asked for, no fee told", Words(Bare("ended", { via = "cancel", auction = 77, asked = true })), at .. " cancelled: auction 77")
    T.eq("not asked for", Words(Bare("ended", { via = "cancel", auction = 77 })), at .. " cancelled or run out: auction 77")
    T.eq("with its item", Words(Bare("ended", { via = "cancel", auction = 77, fee = 1200, item = LEGGINGS })),
        at .. " cancelled: auction 77, fee 12s, Blue Leggings")
    T.eq("run out", Words(Bare("ended", { via = "expire", auction = 88 })), at .. " expired: auction 88")
    T.eq("a notice", Words(Bare("ended", { via = "notice", notice = 4, auction = 91, name = "Blue Hat" })),
        at .. " notice of a sale: auction 91, Blue Hat")
    T.eq("without its number", Words(Bare("ended", { via = "notice", notice = 5, name = "Blue Hat" })),
        at .. " notice of an expiry: auction not known, Blue Hat")
    T.eq("removed, and nothing told", Words(Bare("ended", { via = "notice", notice = 1 })),
        at .. " notice of a removal: auction not known")

    T.eq("a listing that was lost", Words(Bare("unlisted", { why = "answer", item = LEGGINGS, units = 3 })),
        at .. " listing not recorded (no sure answer came): 3 x Blue Leggings")
    T.eq("an auction of no post", Words(Bare("unlisted", { why = "nopost", auction = 9 })),
        at .. " listing not recorded (no post is known for it): auction 9")
    T.eq("nothing but the moment", Words(Bare("unlisted", { why = "unread" })),
        at .. " listing not recorded (the post could not be read)")
    T.check("every reason has words", Words(Bare("unlisted", { why = "which", auction = 9 })):find("(more than one post waited)", 1, true)
        and Words(Bare("unlisted", { why = "unreadable", auction = 9 })):find("(its post could not be read)", 1, true))

    local owned = { asked = NOW, up = { [1] = 60, [2] = false, [3] = 5 }, sold = { [4] = 5 }, other = { { auction = 3 } } }
    T.eq("his list", Words(Bare("owned", owned)), at .. " own auctions seen: 3 up, 1 sold, 1 not recorded")
    owned.unread, owned.asked = 2, nil
    T.eq("a list with holes", Words(Bare("owned", owned)),
        at .. " own auctions seen: 3 up, 1 sold, 1 not recorded, 2 not read, not known when asked for")

    T.eq("a row", Words(Rec("list", { units = 3, price = 320000, auction = 501, auctions = { 501, 502, 503 } })),
        at .. " listed 3 x Blue Leggings at 32g each, auctions 501, 502, 503")
    T.eq("a row of one", Words(Rec("list", { price = 320000, auction = 501, auctions = { 501 } })),
        at .. " listed 1 x Blue Leggings at 32g each, auction 501")

    local records = { Rec("list", { auctions = { 1 } }), Sold({ daysLeft = 29.5 }), Sold({ daysLeft = 29.958333 }),
        Rec("expired", { daysLeft = 28 }), Rec("buy", { daysLeft = 30 }) }
    T.check("the longest life seen of each mail", Has(Sales(records),
        "largest days left seen: sold 29.9583, expired 28, cancelled not seen"), Sales(records))
    T.check("in the head", Sales(records):find("auction house: eu-pvp Horde\nlargest days left seen", 1, true))
    T.check("none of these makes an item's line", Sales({ Bare("ended", { via = "expire", auction = 1, item = LEGGINGS }),
        Bare("unlisted", { item = LEGGINGS }) }):find("put up (0) ==", 1, true))

    local notes = {}
    for i = 1, 80 do notes[i] = "note " .. i end
    T.check("how many of the notes there are", Has(Sales(records, nil, notes), "== What the game said this session (the last 80, oldest first) =="))
end)

T.section("the report: what others use of it", function()
    T.eq("money", Report.Money(-12345), "-1g 23s 45c")
    T.eq("about", Report.About(10000, true), "about 1g")
    T.check("a time that can be read", Report.Time(NOW) == NOW and Report.Time("x") == nil and Report.Time(-1) == nil)
    T.eq("why no cost", Report.NoPrice(THREAD, NameOf), "no price for Rune Thread")
end)

T.section("the report: damaged records", function()
    local records = {}
    for _, bad in ipairs({ "x", -1, 0 / 0, math.huge, {}, false }) do
        for _, kind in ipairs({ "craft", "buy", "list", "sold", "expired", "ended", "unlisted", "owned" }) do
            local record = { kind = kind }
            for _, key in ipairs({ "time", "house", "item", "name", "units", "crafts", "recipe", "order", "sellTo", "cost", "vendor",
                "listing", "listingDays", "spent", "price", "bid", "duration", "deposit", "auction", "cut", "received", "paid",
                "max", "costAbout", "auctions", "via", "notice", "fee", "why", "up", "sold", "other", "unread", "asked", "daysLeft" }) do record[key] = bad end
            records[#records + 1] = record
        end
        records[#records + 1] = Rec("craft", { spent = { copper = bad, lacks = bad, parts = { bad, { item = bad, n = bad, copper = bad } } } })
    end
    local ok, text = pcall(Sales, records, { [LEGGINGS] = { lots = "x" } })
    T.check("no error", ok, text)
    T.check("nothing unreadable in it", ok and not text:find("nan", 1, true) and not text:find("inf", 1, true)
        and not text:find("table: ", 1, true), text)
end)

---------------------------------------------------------------------------
T.section("the command", function()
    local env = Setup()
    local addon = env.addon
    addon:SlashCommand("diag sales")
    T.check("shown to copy", env.text and env.text:match("^sales: nothing recorded yet%.\n") ~= nil, env.text)
    T.eq("and said", env.printed[1], "diag sales: output ready - copy it from the window that opened.")

    local calm = _G.InCombatLockdown
    _G.InCombatLockdown = function() return true end
    for _, command in ipairs({ "diag sales", "diag profit x2", "history", "browse", "log" }) do
        env.printed, env.text = {}, nil
        addon:SlashCommand(command)
        T.eq(command .. " in combat: one word, and no other", Join(env.printed), "Not in combat: try again after the fight.")
        T.eq(command .. " in combat: nothing opens", env.text, nil)
    end
    _G.InCombatLockdown = calm
    env.printed = {}

    addon.History:Add({ kind = "craft", item = LEGGINGS, units = 1, crafts = 1 })
    C = addon.HistoryCosts
    C.Craft(addon.History:Costs(), LEGGINGS, 1, Known(290000))
    addon.Recorder:Note("a cast")
    addon:SlashCommand("diag sales")
    T.check("records, costs and events", env.text:find("Blue Leggings: crafted 1\n  not sold or used yet, as far as recorded: 1, crafted for 29g\n", 1, true)
        and env.text:find(" a cast", 1, true), env.text)

    _G.LazyProfHistory = { version = 2, records = {} }
    addon.History:Open()
    addon:SlashCommand("diag sales")
    T.check("a newer save: why, first", env.text:match("^sales: The saved history is from a newer version") ~= nil, env.text)

    addon.HistoryReport.Sales = function() error("broken") end
    addon:SlashCommand("diag sales")
    T.check("an error is text to paste", env.text:find("SECTION ERROR: sales: ", 1, true) and env.text:find("broken", 1, true), env.text)

    local HELP = "Diagnostics: /lp diag sales - what you crafted, listed and sold, as LazyProf recorded it."
    env.printed = {}
    addon:SlashCommand("diag")
    T.check("the help names it", Has(Join(env.printed), HELP))
    addon.ClientFamily, env.printed, env.text = "classic", {}, nil
    addon:SlashCommand("diag")
    T.check("on Forever alone", not Has(Join(env.printed), HELP))
    env.printed = {}
    addon:SlashCommand("diag sales")
    T.check("Classic has none", env.text == nil and env.printed[1] == "diag sales is not available on this client")
end)

T.section("the tooltip of the game", function()
    local env = Setup()
    local addon = env.addon
    addon:StartItemTooltip()
    local costs = addon.History:Costs()
    addon.HistoryCosts.Craft(costs, LEGGINGS, 1, Known(290000))
    T.eq("the rows of the item", Rows(env.linesOf(LEGGINGS)),
        "LazyProf\nCrafted for: 29g\nList for at least (5% cut): 30g 52s 64c")
    addon.Widgets = { Coins = function(text) return (text:gsub("g", " gold")) end }
    T.eq("amounts with coins, the words as they are", Rows(env.linesOf(LEGGINGS)),
        "LazyProf\nCrafted for: 29 gold\nList for at least (5% cut): 30 gold 52s 64c")
    addon.Widgets = nil
    T.eq("none for another", env.linesOf(HIDE), nil)
    env.facts = { [LEGGINGS] = { sell = 1, bind = 2 } }
    T.eq("bound when worn: it can be listed", #env.linesOf(LEGGINGS), 3)
    env.facts = { [LEGGINGS] = { sell = 1, bind = 1 } }
    T.eq("bound when picked up: no price to list at", Rows(env.linesOf(LEGGINGS)), "LazyProf\nCrafted for: 29g")
    env.facts = nil
    -- Hovers come often: the records are not gone through.
    addon.History.Records = function() error("the records were read") end
    T.check("the records are not read", env.linesOf(LEGGINGS) ~= nil)
    costs[LEGGINGS] = "x"
    T.eq("a damaged item", env.linesOf(LEGGINGS), nil)
    T.eq("no note of any of it", #addon.Recorder:Notes(), 0)
    addon.History.Costs = function() error("broken") end
    T.eq("a failure: no line", env.linesOf(LEGGINGS), nil)
    env.linesOf(LEGGINGS)
    T.check("noted once", #addon.Recorder:Notes() == 1 and addon.Recorder:Notes()[1]:find("tooltip", 1, true))

    env = Setup()
    _G.LazyProfHistory = { version = 2, costs = { [HOUSE] = { [LEGGINGS] = { lots = { { n = 1, each = 5 } } } } } }
    env.addon.History:Open()
    env.missing = { "TooltipDataProcessor" }
    env.addon:StartItemTooltip()
    T.eq("a save that is not read: no line", env.linesOf(LEGGINGS), nil)
    T.check("a client without it: noted", env.addon.Recorder:Notes()[1]:find("does not know TooltipDataProcessor", 1, true))
end)

T.section("the reset", function()
    local KEPT = "Not cleared: the history of what you crafted, bought and sold."
    local found = {}
    local function Look(options)
        for key, option in pairs(options) do
            if type(option) == "table" then
                if key == "resetDB" then found = option end
                Look(option.args or {})
            end
        end
    end
    local addon = Setup().addon
    local registered
    _G.LibStub = function() return { RegisterOptionsTable = function(_, _, options) registered = options end,
        AddToBlizOptions = function() end } end
    addon:SetupConfig()
    Look(type(registered) == "function" and registered().args or registered.args)
    T.check("the message", addon.RESET_MESSAGE:find(KEPT, 1, true))
    T.check("the option", found.desc and found.desc:find(KEPT, 1, true))
    T.check("the question", found.confirmText and found.confirmText:find(KEPT, 1, true))
end)

T.section("the toc", function()
    local toc = assert(io.open("LazyProf.toc")):read("*a"):gsub("\r", "")
    T.check("loads the report after the recorder", toc:find("Modules\\History\\Recorder.lua\nModules\\History\\Report.lua\n", 1, true))
end)

T.finish()
