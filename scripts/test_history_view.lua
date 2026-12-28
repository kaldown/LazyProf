-- scripts/test_history_view.lua
-- The rows and words of the History tab (Modules/History/View.lua), from records alone.
-- Run from the addon root: lua5.1 scripts/test_history_view.lua
local T = require("scripts.lib.check").new()
local harness = dofile("scripts/lib/harness.lua")
harness.stubWow({ interface = 16001, camelot = true })
_G.date = os.date
local LP = harness.loadLazyProf({ "Core/Constants.lua", "Core/Utils.lua", "Modules/Profit/View.lua", "Modules/History/Costs.lua",
    "Modules/History/Report.lua", "Modules/History/Ledger.lua", "Modules/History/LedgerTies.lua",
    "Modules/History/LedgerFigures.lua", "Modules/History/View.lua" })
local L, HV = LP.HistoryLedger, LP.HistoryView

local HOUSE, KAL = "eu-pvp Horde", "Player-1"
local HOUR, DAY = 3600, 86400
local T0 = os.time({ year = 2026, month = 11, day = 25, hour = 10 })
local LEATHER, SCALE = 4304, 8165
local NAMES = { [LEATHER] = "Thick Leather", [SCALE] = "Scorpid Scale", [1] = "Belt", [2] = "Cap", [3] = "Boots", [4] = "Axe", [5] = "Dirk", [6] = "Epaulets" }

local function Rec(kind, item, time, fields)
    local record = { kind = kind, item = item, time = time, house = HOUSE, char = KAL }
    for key, value in pairs(fields or {}) do record[key] = value end
    return record
end
local ids = 0
local function Craft(item, time, units, each, fields)
    ids = ids + 1
    local record = Rec("craft", item, time, { id = ids, units = units, crafts = units, name = NAMES[item],
        spent = { copper = units * each, about = false, parts = { { item = LEATHER, n = 10 * units, copper = units * each } } } })
    for key, value in pairs(fields or {}) do record[key] = value end
    return record
end
local function List(item, time, id, price, fields)
    local record = Rec("list", item, time, { units = 1, price = price, duration = 3, deposit = 720, auction = id, auctions = { id },
        several = false, posted = 1 })
    for key, value in pairs(fields or {}) do record[key] = value end
    return record
end
local function Sold(item, time, price, cost, fields)
    local cut = math.floor(price * 0.05)
    local record = Rec("sold", item, time, { units = 1, price = price, cut = cut, deposit = 720, received = price - cut + 720,
        cost = cost, costAbout = cost and false, daysLeft = 30 })
    for key, value in pairs(fields or {}) do record[key] = value end
    return record
end
local function Notice(item, time, notice, id) return Rec("ended", item, time, { via = "notice", notice = notice, auction = id }) end
local function Mail(kind, item, time) return Rec(kind, item, time, { units = 1, daysLeft = 30 }) end
local function Build(records, now)
    return L.Build(records, { house = HOUSE, now = now or T0 + 30 * DAY, since = { [KAL] = T0 - DAY } })
end
local function Ui(fields)
    local ui = { nameOf = function(id) return NAMES[id] end, icon = function(id) return "icon" .. id end }
    for key, value in pairs(fields or {}) do ui[key] = value end
    return ui
end
local function Plain(text) return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local RED, GREEN, BLUE, TAN, SAND, DIM = HV.RED, HV.GREEN, HV.BLUE, HV.TAN, HV.SAND, HV.DIM
local WHITE = { 1, 1, 1 }
local function Rgb(color) return color and table.concat(color, ",") or "none" end

-- Every string of a value; nothing outside ASCII may be in one.
local function Ascii(value, seen)
    seen = seen or {}
    if type(value) == "string" then return not value:find("[\128-\255]") end
    if type(value) == "function" then return true end
    if type(value) ~= "table" or seen[value] then return true end
    seen[value] = true
    for _, inner in pairs(value) do if not Ascii(inner, seen) then return false end end
    return true
end
local function Lines(tooltip)
    if type(tooltip) == "function" then tooltip = tooltip() end
    local out = {}
    for _, line in ipairs(tooltip or {}) do out[#out + 1] = line[1] end
    return table.concat(out, " / ")
end
local function Fact(panel, label)
    for _, fact in ipairs(panel.facts) do if fact.label == label then return fact end end
    return {}
end
local function Cell(panel, key)
    for _, cell in ipairs(panel.cells) do if cell.key == key then return cell end end
end
-- "Sold: 22, since 25 Nov", nil for a cell that is not there.
local function Count(panel, key)
    local cell = Cell(panel, key)
    return cell and cell.word .. ": " .. Plain(cell.number) .. (cell.note and ", " .. cell.note or "")
end
local function Labels(panel)
    local out = {}
    for i, fact in ipairs(panel.facts) do out[i] = fact.label end
    return table.concat(out, ", ")
end
local function Panel(records, item, ui, have, now)
    local ledger = Build(records, now)
    local panel = HV.Panel(ledger, item, Ui(ui), have)
    T.check("  plain characters", Ascii(panel))
    return panel, ledger
end
local function Cells(row) return Plain(table.concat({ row.text, row.cols[1], row.cols[2], row.cols[3] }, " | ")) end
local function Texts(rows)
    local out = {}
    for _, row in ipairs(rows) do out[#out + 1] = row.kind == "cols" and Cells(row) or Plain(row.text) end
    return out
end

local function Six()
    local records = {}
    local function Add(record) records[#records + 1] = record end
    local plan = { { 1, 3, 40000, 20000 }, { 2, 1, 20000, 30000 }, { 3, 2, 30000, 10000 }, { 4, 5, 9000, 8000 }, { 5, 1, 90000, nil } }
    for _, one in ipairs(plan) do
        Add(Craft(one[1], T0, 9, 1000))
        for i = 1, one[2] do Add(Sold(one[1], T0 + i * HOUR, one[3], one[4])) end
    end
    Add(Craft(6, T0, 1, 1000))
    Add(List(6, T0 + 1, 99, 5000))
    return records
end

T.section("columns", function()
    local columns, key, direction = HV.Columns(nil, false)
    T.check("five, by earned, the most on top", #columns == 5 and key == "earned" and direction == "down")
    T.eq("their keys", columns[1].key .. columns[2].key .. columns[3].key .. columns[4].key .. columns[5].key, "itemsoldpricebackearned")
    local _, item, up = HV.Columns("item", false)
    T.check("names from A", item == "item" and up == "up")
    T.eq("turned", select(3, HV.Columns("sold", true)), "up")
    T.eq("an unknown one", select(2, HV.Columns("nonsense", true)), "earned")
end)

T.section("the list", function()
    local ledger = Build(Six())
    local function Order(prefs, ui)
        local names, rows, first = {}, HV.List(ledger, prefs, Ui(ui))
        for _, row in ipairs(rows) do names[#names + 1] = row.text end
        return table.concat(names, " "), rows, first
    end
    local names, rows, first = Order({})
    -- Belt 3 x 18000, Boots 2 x 18500, Axe 5 x 550, Cap -11000; the others have no figure.
    T.eq("by earned", names, "Belt Boots Axe Cap Dirk Epaulets")
    T.eq("the first one", first, 1)
    T.eq("by a clicked title", Order({ sort = "sold" }), "Axe Belt Boots Cap Dirk Epaulets")
    T.eq("turned around, what has none stays last", Order({ sort = "earned", reversed = true }), "Cap Axe Boots Belt Dirk Epaulets")
    T.eq("by name", Order({ sort = "item" }), "Axe Belt Boots Cap Dirk Epaulets")
    T.eq("found", Order({}, { search = " bO" }), "Boots")
    local none = HV.List(ledger, {}, Ui({ search = "zzz" }))
    T.check("not found: a line", #none == 1 and none[1].kind == "line")
    T.eq("an empty history", HV.List(Build({}), {}, Ui())[1].text, "Nothing here yet. Items you craft and put up for sale show here.")

    local reds = 0
    for _, row in ipairs(rows) do
        T.check("  four cells of " .. row.text, row.kind == "entry" and #row.cells == 4 and row.icon == "icon" .. row.itemId)
        for _, cell in ipairs(row.cells) do if cell.color == RED then reds = reds + 1 end end
    end
    T.check("only the loss is red", reds == 1 and rows[4].cells[4].color == RED and rows[4].cells[4].text == "-1g 10s")
    T.check("what is earned is white here", Rgb(rows[1].cells[4].color) == "1,1,1")
    T.check("no known cost", rows[5].cells[4].text == "not known" and rows[5].cells[4].color == DIM)
    T.check("nothing sold", rows[6].cells[4].text == "-" and rows[6].cells[4].color == SAND)
    T.check("a line instead of rows", none[1].color == SAND)
    T.check("plain characters", Ascii(rows))
    local clicked
    names, rows = Order({}, { sel = 3, onRow = function(id) clicked = id end })
    rows[2].onClick()
    T.check("chosen and clicked", rows[2].selected and not rows[1].selected and clicked == 3)
end)

T.section("the boxes", function()
    local totals = L.Totals(Build(Six()))
    local cost = HV.Boxes(totals)
    T.check("three, as a sum", #cost.boxes == 3 and cost.operators[1] == "-" and cost.operators[2] == "=" and cost.boxes[1].key == "sale"
        and cost.boxes[2].key == "cost" and cost.boxes[3].key == "profit")
    T.eq("captions", cost.boxes[1].caption .. "," .. cost.boxes[2].caption .. "," .. cost.boxes[3].caption, "Sold for,Spent,Earned")
    local M = LP.HistoryReport.Money
    T.eq("sold for", cost.boxes[1].amount, M(3 * 38000 + 19000 + 2 * 28500 + 5 * 8550))
    T.eq("spent", cost.boxes[2].amount, M(3 * 20000 + 30000 + 2 * 10000 + 5 * 8000))
    T.eq("earned, about as a sale is left out", cost.boxes[3].amount, "about " .. M(totals.sold - totals.crafting - totals.lost))
    T.eq("how many", cost.boxes[1].notes[1].text, "11 sales, after the 5% cut")
    T.eq("since", cost.boxes[3].notes[1].text, "since 25 Nov")
    T.eq("the sale without a cost", cost.footnotes[1].text, "and 1 sale for 8g 55s whose cost is not known")
    T.check("its colour", cost.footnotes[1].color == SAND)
    T.check("what was earned is green, the rest white", cost.boxes[3].amountColor == GREEN and Rgb(cost.boxes[1].amountColor) == "1,1,1"
        and Rgb(cost.boxes[2].amountColor) == "1,1,1")
    T.eq("nothing earned, nothing lost", Rgb(HV.Boxes(L.Totals(Build({ Craft(1, T0, 1, 5), Sold(1, T0 + 1, 10000, 9500) }))).boxes[3].amountColor), "1,1,1")
    local function NoInvoice(time, cost) return Rec("sold", 1, time, { units = 1, received = 9500, cost = cost, costAbout = cost and false, daysLeft = 30 }) end
    local rough = HV.Boxes(L.Totals(Build({ Craft(1, T0, 9, 5), NoInvoice(T0 + 1, 4000), NoInvoice(T0 + 2) })))
    T.eq("a mail without an invoice: sold for about", rough.boxes[1].amount, "about 95s")
    T.eq("what was spent is exact", rough.boxes[2].amount, "40s")
    T.eq("the one left out", rough.footnotes[1].text, "and 1 sale for about 95s whose cost is not known")
    -- An item in none of the boxes, with a lost deposit that is known only about.
    totals = L.Totals(Build({ Craft(1, T0, 9, 20000), Sold(1, T0 + 1, 40000, 20000), Craft(2, T0, 9, 5), Sold(2, T0 + 1, 10000),
        List(2, T0 + 5, 81, 9000, { units = 3, posted = 3, several = true, auctions = { 81, 82, 83 }, deposit = 1000 }),
        Notice(2, T0 + DAY, 5, 82), Mail("expired", 2, T0 + DAY + 9) }))
    rough = HV.Boxes(totals)
    T.check("  its deposit is about", L.Figures(Build({ Craft(2, T0, 9, 5), List(2, T0 + 5, 81, 9000, { units = 3, posted = 3, several = true,
        auctions = { 81, 82, 83 }, deposit = 1000 }), Notice(2, T0 + DAY, 5, 82), Mail("expired", 2, T0 + DAY + 9) }).items[2], {}).lost.about)
    T.eq("what is not in the boxes leaves them exact", rough.boxes[2].amount .. ", " .. rough.boxes[2].notes[2].amount, "2g, 0c")
    T.eq("the footnote says about", rough.footnotes[1].text, "and 1 sale for 95s whose cost is not known; about 3s 33c of deposits lost go with them")
    local totals2 = L.Totals(Build({ Craft(1, T0, 9, 5), Sold(1, T0 + 1, 10000, 4000) }))
    totals2.lost, totals2.lostAbout, totals2.earned = 100, true, totals2.earned - 100
    rough = HV.Boxes(totals2)
    T.check("a lost deposit some coppers off", rough.boxes[2].notes[2].amount == "about 1s" and rough.boxes[2].amount == "about 41s")
    local loss = HV.Boxes(L.Totals(Build({ Craft(1, T0, 1, 5), Sold(1, T0 + 1, 100, 900) })))
    T.check("a loss is red", loss.boxes[3].amountColor == RED)
    local none = HV.Boxes(L.Totals(Build({ Craft(1, T0, 1, 5), Sold(1, T0 + 1, 100) })))
    T.check("no figure", none.boxes[3].amount == "-" and none.boxes[3].amountColor == SAND)
    T.check("plain characters", Ascii(cost))
end)

T.section("cells, marks and facts", function()
    local records = { Craft(1, T0, 30, 27000) }
    for i = 1, 22 do records[#records + 1] = Sold(1, T0 + i * DAY, i == 1 and 28000 or i == 2 and 39500 or 38500, 27000) end
    local panel = Panel(records, 1, nil, { n = 6 })
    T.eq("the figures, earned first", Labels(panel), "Earned, Sold for, Crafted for, A sale took")
    T.eq("price", Fact(panel, "Sold for").text, "usually 3g 85s each (2g 80s to 3g 95s)")
    T.eq("crafted for", Fact(panel, "Crafted for").text, "2g 70s each")
    local took = Fact(panel, "A sale took")
    T.check("not known, and why", took.text == "not known" and took.color == DIM and Lines(took.tooltip) ~= "")
    local earned, M = Fact(panel, "Earned"), LP.HistoryReport.Money
    local sum = 26600 + 37525 + 20 * 36575 - 22 * 27000
    T.eq("earned: the amount alone", earned.text, M(sum))
    T.eq("a sale, beside it", earned.more, "(" .. M(math.floor(sum / 22 + 0.5)) .. " a sale)")
    T.check("strong and green", earned.strong == true and earned.color == GREEN)
    T.check("only this one is strong", not Fact(panel, "Sold for").strong and not Fact(panel, "Crafted for").strong)
    local texts = {}
    for i, cell in ipairs(panel.cells) do texts[i] = Count(panel, cell.key) end
    T.eq("cells", table.concat(texts, " | "),
        "Crafted: 30 | Listed: -, not recorded | Sold: 22, since 25 Nov (about 5 a week) | Came back: 0 | Have now: 6")
    T.check("a dash is sand, a number has the row's white", Cell(panel, "listed").numberColor == SAND and Cell(panel, "sold").numberColor == nil)
    T.check("nothing to explain", Cell(panel, "sold").tooltip == nil)
    T.check("no mark", panel.marks == nil and panel.counts == nil)
    T.eq("only the bags", Count(Panel(records, 1, nil, { n = 6, bagsOnly = true }), "have"), "Have now: 6, (bags only)")
    T.eq("the stock is not known", Count(Panel(records, 1), "have"), nil)

    -- A mail that does not say how many were sold.
    local unread = Sold(1, T0 + 5, 40000, 20000)
    unread.units = nil
    panel = Panel({ Craft(1, T0, 9, 20000), Sold(1, T0 + 1, 40000, 20000), unread }, 1, nil, nil, T0 + 8 * DAY)
    T.eq("an unknown number", Count(panel, "sold"), "Sold: 1, and an unknown number, since 25 Nov (less than 1 a week)")
    T.eq("its hover", Lines(Cell(panel, "sold").tooltip), "1 mail did not say how many were sold.")

    local function Listed(...) return Count(Panel({ Craft(1, T0, 30, 27000), ... }, 1, nil, nil, T0 + 3 * DAY), "listed") end
    local up = { List(1, T0 + 3 * DAY - HOUR, 71, 40000), List(1, T0 + 3 * DAY - HOUR + 9, 72, 41000) }
    T.eq("all are there", Listed(up[1], up[2]), "Listed: 2")
    T.eq("a sale that is of none of them", Listed(up[1], up[2], Sold(1, T0 + DAY, 38000, 27000)), "Listed: 2, as far as recorded")
    T.eq("one of them", Listed(up[1], Sold(1, T0 + DAY, 38000, 27000)), "Listed: 1, as far as recorded")
    T.eq("a post that could not be recorded", Listed(up[1], Rec("unlisted", 1, T0 + 9, { why = "answer", units = 1 })), "Listed: 1, as far as recorded")
    T.eq("one of a character without another record of it", Listed(up[1], Rec("unlisted", 1, T0 + 9, { char = "Player-2" })), "Listed: 1, as far as recorded")
    T.eq("its number is in a record that names the item", Listed(up[1], Rec("unlisted", nil, T0 + 9, { auction = 99, char = "Player-2" }),
        Rec("ended", 1, T0 + 99, { via = "notice", notice = 4, auction = 99, char = "Player-2" })), "Listed: 1, as far as recorded")
    T.eq("its number is one that is listed", Listed(up[1], Rec("unlisted", nil, T0 + 3 * DAY - HOUR, { auction = 71 })), "Listed: 1")
    T.eq("one that names no item says nothing of this one", Listed(up[1], Rec("unlisted", nil, T0 + 9, { why = "unread" })), "Listed: 1")
    T.eq("all sold ones are there", Listed(List(1, T0 + 9, 73, 38000), Notice(1, T0 + HOUR, 4, 73), Sold(1, T0 + 2 * HOUR, 38000, 27000)), "Listed: 1")
    T.eq("an item that is not there", HV.Panel(Build(records), 77, Ui()), nil)

    local bad = { Craft(1, T0, 3, 27104), List(1, T0 + 1, 5, 26000, { cost = { low = 20000, high = 27104, about = false } }) }
    panel = Panel(bad, 1)
    T.eq("one under cost", panel.marks, "1 listed under cost")
    T.check("on its row, in orange", panel.rows[1].cols[3]:find(" |cffff8000under cost|r$") ~= nil, panel.rows[1].cols[3])
    T.eq("nothing has ended: no earned", Labels(panel), "Crafted for")
    T.eq("none up: no cell", Count(panel, "up"), nil)
    panel = Panel(bad, 1, nil, nil, T0 + HOUR)
    T.eq("one up, nothing sold", Count(panel, "up") .. " | " .. Count(panel, "sold"), "Listed now: 1, as far as recorded | Sold: 0, since 25 Nov")
    table.insert(bad, 1, Rec("buy", LEATHER, T0 - 9, { units = 3, paid = 1507, max = 502, daysLeft = 30 }))
    T.eq("both marks in one line", Panel(bad, 1).marks, "1 listed under cost, 1 purchase over max")
    T.check("in its hover", Lines(panel.rows[1].tooltip):find("Listed for 2g 60s. What you had then cost up to 2g 71s 4c each: with the 5% cut, at least 2g 85s 31c.", 1, true),
        Lines(panel.rows[1].tooltip))
end)

T.section("about, from each cause", function()
    local function Earned(...)
        local panel = Panel({ Craft(1, T0, 9, 27000), ... }, 1)
        return Fact(panel, "Earned"), panel
    end
    local exact = Earned(Sold(1, T0 + 1, 40000, 27000))
    T.check("exact, of one sale", exact.text == "1g 10s" and exact.more == nil, exact.more)
    local fact, panel = Earned(Sold(1, T0 + 1, 40000, 27000), Rec("sold", 1, T0 + 2, { units = 1, received = 38000, cost = 27000, costAbout = false, daysLeft = 30 }))
    T.check("no invoice", fact.text:find("^about ") and Lines(fact.tooltip):find("invoice"), fact.text)
    T.eq("its price too", Fact(panel, "Sold for").text, "about 4g each (1 sale)")
    fact = Earned(Sold(1, T0 + 1, 40000, 27000, { costAbout = true }))
    T.check("an estimated material", fact.text == "about 1g 10s" and Lines(fact.tooltip):find("recorded purchase"), fact.text)
    fact = Earned(Sold(1, T0 + 1, 40000, 27000), Sold(1, T0 + 2, 40000))
    T.check("a cost not known", fact.text:find("^about 1g 10s") and fact.sub == "without 1 sale for 3g 80s whose cost is not known", fact.sub)
    fact, panel = Earned(Sold(1, T0 + 1, 40000, 27000), Mail("expired", 1, T0 + 2))
    T.check("an untied return", fact.text:find("^about ") and fact.sub == "without 1 lost deposit that is not known", fact.sub)
    T.check("the reason", Lines(fact.tooltip):find("Which listing came back is not known", 1, true) ~= nil)
    fact = Earned(Sold(1, T0 + 1, 40000, 27000), List(1, T0 + 2, 6, 50000, { deposit = false }), Notice(1, T0 + DAY, 5, 6), Mail("expired", 1, T0 + DAY + 9))
    T.check("another reason when only the deposit is not", Lines(fact.tooltip):find("Which listing", 1, true) == nil
        and Lines(fact.tooltip):find("The deposit of a listing that came back was not recorded.", 1, true) ~= nil, Lines(fact.tooltip))
    fact = Earned(Sold(1, T0 + 2 * HOUR, 40000, 27000, { units = 4, deposit = false }), List(1, T0 + 2, 6, 10000, { units = 10 }),
        Notice(1, T0 + HOUR, 4, 6), Notice(1, T0 + DAY, 5, 6), Rec("expired", 1, T0 + DAY + 9, { units = 6, daysLeft = 30 }))
    T.eq("a stack of which a part sold", Lines(fact.tooltip):match("How much[^/]*%."), "How much of its deposit a stack that came back had left is not known.")
    T.check("came back, deposit not known", Fact(panel, "Came back").text == "1 expired" and Fact(panel, "Came back").sub == "deposits lost not known; listed at: not known")
    -- A hole: an auction came back that no record tells of being put up.
    fact = Earned(List(1, T0, 5, 40000), Rec("unlisted", 1, T0 + 5, { why = "answer", units = 1 }), Mail("expired", 1, T0 + 2 * DAY),
        Sold(1, T0 + 3 * DAY, 40000, 27000))
    T.check("a hole", fact.text:find("^about ") and fact.sub ~= nil, fact.text)
    fact = Earned(Sold(1, T0 + 1, 40000, nil))
    T.check("only without a cost: not known", fact.text == "not known" and fact.color == DIM and fact.more == nil)
    fact = Earned(Sold(1, T0 + 1, 20000, 27000))
    T.check("a loss is red", fact.color == RED and fact.text == "-80s")
    T.eq("neither is white", Rgb(Earned(Sold(1, T0 + 1, 40000, 38000)).color), "1,1,1")

    panel = Panel({ Craft(1, T0, 1, 0, { spent = { lacks = SCALE, about = false, parts = { { item = SCALE, n = 1 } } } }), Sold(1, T0 + 1, 100) }, 1)
    fact = Fact(panel, "Crafted for")
    T.check("crafted for: not known, and why", fact.text == "not known" and Lines(fact.tooltip) == "no price for Scorpid Scale", Lines(fact.tooltip))
    panel = Panel({ Craft(1, T0, 1, 26336), Craft(1, T0 + 1, 1, 28016), Sold(1, T0 + 2, 90000, 27104) }, 1)
    T.eq("lowest to highest with the average", Fact(panel, "Crafted for").text, "2g 63s 36c to 2g 80s 16c each (on average 2g 71s 4c)")
end)

T.section("the listings", function()
    local now = T0 + 10 * DAY
    local function At(days, hours) return T0 + days * DAY + (hours or 0) * HOUR end
    local panel, ledger = Panel({
        Craft(1, T0, 20, 20000),
        List(1, At(1), 11, 40000), Notice(1, At(1, 3) + 200, 4, 11), Sold(1, At(1, 5), 40000, 20000),
        List(1, At(2), 12, 41000), Notice(1, At(2) + 2400, 4, 12), Sold(1, At(2, 5), 41000, 20000),
        List(1, At(3), 13, 42000), Notice(1, At(3, 24), 5, 13), Mail("expired", 1, At(4, 2)),
        List(1, At(5), 14, 43000), Rec("ended", 1, At(5, 2), { via = "cancel", auction = 14, fee = 0 }), Mail("cancelled", 1, At(5, 4)),
        List(1, At(6), 15, 44000),
        List(1, At(9, 12), 16, 45000, { units = 3, posted = 3, several = true, auctions = { 16, 17, 18 }, deposit = 2160 }),
    }, 1, nil, nil, now)
    local want = {
        "4 Dec 22:00 | 3 x 1 | 4g 50s | listed until 5 Dec 22:00",
        "1 Dec 10:00 | 1 | 4g 40s | ended 2 Dec 10:00, result not read yet",
        "30 Nov 10:00 | 1 | 4g 30s | cancelled after 2 h",
        "28 Nov 10:00 | 1 | 4g 20s | expired after 24 h",
        "27 Nov 10:00 | 1 | 4g 10s | sold after 40 min",
        "26 Nov 10:00 | 1 | 4g | sold after about 3 h",
    }
    local got = Texts(panel.rows)
    for i, text in ipairs(want) do T.eq("row " .. i, got[i], text) end
    T.eq("no more", #got, #want)
    for i, color in ipairs({ BLUE, DIM, TAN, TAN, GREEN, GREEN }) do
        T.eq("colour of row " .. i, Rgb(panel.rows[i].colColors[3]), Rgb(color))
    end
    T.check("the view and its titles", panel.view == "listings" and #panel.titles == 4)
    T.check("deposit of all three", Lines(panel.rows[1].tooltip):find("Deposit 21s 60c for all 3", 1, true), Lines(panel.rows[1].tooltip))
    T.check("what a sale earned", Lines(panel.rows[6].tooltip):find("Earned 1g 80s", 1, true), Lines(panel.rows[6].tooltip))
    T.eq("took", Fact(panel, "A sale took").text, "usually about 2 hours (40 minutes to 3 hours)")
    T.eq("came back", Fact(panel, "Came back").text, "1 expired, 1 cancelled")
    T.eq("its deposits and prices", Fact(panel, "Came back").sub, "deposits lost 14s 40c; listed at 4g 20s, 4g 30s")
    T.eq("listed now", Count(panel, "up"), "Listed now: 3, as far as recorded")
    T.eq("all the figures", Labels(panel), "Earned, Sold for, Crafted for, Came back, A sale took")
    local before = #ledger.items[1].listings
    HV.Panel(ledger, 1, Ui())
    T.eq("the ledger is as it was", #ledger.items[1].listings, before)

    panel = Panel({ Craft(1, T0, 5, 20000), List(1, At(1), 31, 40000), Notice(1, At(1, 5), 5, 31), Mail("expired", 1, At(1, 6)) }, 1, nil, nil, now)
    local tight = L.Build({ Craft(1, T0, 5, 20000), List(1, At(1), 31, 40000), Notice(1, At(1, 23), 5, 31) },
        { house = HOUSE, now = now, since = { [KAL] = T0 - DAY }, slack = 7200 })
    T.check("how much earlier counts is the caller's", Texts(HV.Panel(tight, 1, Ui()).rows)[1]:find("expired after 24 h", 1, true) ~= nil)
    T.eq("back before its time", Texts(panel.rows)[1], "26 Nov 10:00 | 1 | 4g | expired after about 5 h")
    local nameless = { List(1, At(1), nil, 40000), Mail("expired", 1, At(2, 6)), Sold(1, At(2, 7), 30000, 20000), Sold(1, At(2, 8), 31000, 20000) }
    for _, record in ipairs(nameless) do record.char = nil end
    table.insert(nameless, 1, Craft(1, T0, 5, 20000))
    T.check("records without a character", Panel(nameless, 1, nil, nil, now) ~= nil)
    panel = Panel({ Craft(1, T0, 5, 20000), List(1, At(1), 32, 40000), Notice(1, At(1, 1), 4, 32), Sold(1, At(2), 40000, 20000) }, 1, nil, nil, now)
    T.eq("an hour", Texts(panel.rows)[1], "26 Nov 10:00 | 1 | 4g | sold after about 1 h")
    panel = Panel({ Craft(1, T0, 5, 20000), Mail("expired", 1, At(1)), Sold(1, At(2), 40000, 20000) }, 1)
    got = Texts(panel.rows)
    T.eq("a sale without a listing", got[1], "27 Nov | 1 | 4g | sold")
    T.eq("a return without one", got[2], "26 Nov | 1 | not known | expired")
    T.check("not known in grey, a day known in white", panel.rows[2].colColors[2] == DIM and Rgb(panel.rows[2].color or WHITE) == "1,1,1")
    panel = Panel({ Craft(1, T0, 5, 20000), Notice(1, T0 + HOUR, 4), Rec("sold", 1, T0 + 2 * HOUR, { received = 38000 }) }, 1)
    got = Texts(panel.rows)[1]
    T.check("no units: grey", got:find(" | ? | ", 1, true) and panel.rows[1].colColors[1] == DIM, got)
    panel = Panel({ Craft(1, nil, 5, 20000), List(1, T0, 5, 40000) }, 1, { view = "crafts" })
    T.check("no day: grey", panel.rows[1].text == "not known" and panel.rows[1].color == DIM, panel.rows[1].text)
end)

-- One stack of 60, what became of it by the words of the game and its mails.
T.section("a colour for each result", function()
    local function Stack() return List(1, T0, 5, 110, { units = 60, posted = 60 }) end
    local function Row(name, text, color, now, records)
        local row = Panel(records, 1, nil, nil, now).rows[1]
        T.eq(name, Plain(row.cols[3]) .. " " .. Rgb(row.colColors[3]), text .. " " .. Rgb(color))
    end
    local function One(name, text, color, now, ...)
        Row(name, text, color, now, { Craft(1, T0, 120, 35), Stack(), ... })
    end
    local function Part(time, n) return Sold(1, time, n * 110, n * 35, { units = n }) end
    local LATE = T0 + 9 * DAY
    One("sold", "sold after about 1 h", GREEN, LATE, Notice(1, T0 + HOUR, 4, 5), Part(T0 + 3 * HOUR, 60))
    One("a part, the rest expired", "20 sold, the rest expired", GREEN, LATE, Notice(1, T0 + HOUR, 4, 5), Part(T0 + 3 * HOUR, 20),
        Notice(1, T0 + DAY, 5, 5), Rec("expired", 1, T0 + DAY + 9, { units = 40, daysLeft = 30 }))
    One("expired", "expired after 24 h", TAN, LATE, Notice(1, T0 + DAY, 5, 5), Rec("expired", 1, T0 + DAY + 9, { units = 60, daysLeft = 30 }))
    One("cancelled", "cancelled after 2 h", TAN, LATE, Rec("ended", 1, T0 + 2 * HOUR, { via = "cancel", auction = 5, fee = 0 }),
        Rec("cancelled", 1, T0 + 3 * HOUR, { units = 60, daysLeft = 30 }))
    One("still up", "listed until 26 Nov 10:00", BLUE, T0 + HOUR)
    One("a part, still up", "20 sold, listed until 26 Nov 10:00", BLUE, T0 + 5 * HOUR, Notice(1, T0 + HOUR, 4, 5), Part(T0 + 3 * HOUR, 20))
    One("not read yet", "ended 26 Nov 10:00, result not read yet", DIM, LATE)
    One("a part, the rest not read yet", "20 sold, the rest not read yet", DIM, LATE, Notice(1, T0 + HOUR, 4, 5), Part(T0 + 3 * HOUR, 20))
    One("in parts", "sold in parts", GREEN, LATE, Notice(1, T0 + HOUR, 4, 5), Part(T0 + 3 * HOUR, 20), Notice(1, T0 + 5 * HOUR, 4, 5), Part(T0 + 7 * HOUR, 40))
    One("a part, the rest cancelled", "20 sold, the rest cancelled", GREEN, LATE, Notice(1, T0 + HOUR, 4, 5), Part(T0 + 3 * HOUR, 20),
        Rec("ended", 1, T0 + 5 * HOUR, { via = "cancel", auction = 5, fee = 0 }), Rec("cancelled", 1, T0 + 5 * HOUR + 9, { units = 40, daysLeft = 30 }))
    -- (A listing whose time the record does not say.)
    local function Timeless() local list = Stack() list.duration = nil return list end
    Row("still up, no end known", "still listed", BLUE, T0 + HOUR, { Craft(1, T0, 120, 35), Timeless() })
    Row("a part, still up, no end known", "20 sold, still listed", BLUE, T0 + 5 * HOUR, { Craft(1, T0, 120, 35), Timeless(),
        Notice(1, T0 + HOUR, 4, 5), Part(T0 + 3 * HOUR, 20) })
end)

T.section("which mail is whose", function()
    -- Two sales by bid, on one day, of which one cost more: either mail fits both.
    local function World(second)
        return Panel({ Craft(1, T0, 5, 20000),
            List(1, T0 + 1, 21, nil, { bid = 30000 }), List(1, T0 + 2, 22, nil, { bid = 30000 }),
            Notice(1, T0 + HOUR, 4, 21), Notice(1, T0 + 2 * HOUR, 4, 22),
            Sold(1, T0 + 5 * HOUR, 40000, 20000), Sold(1, T0 + 5 * HOUR, 40000, second) }, 1)
    end
    T.check("equal money: exact", Lines(World(20000).rows[1].tooltip):find("Earned 1g 80s", 1, true) ~= nil)
    local text = Lines(World(25000).rows[1].tooltip)
    T.check("different: not known", not text:find("Earned %d") and text:find("not known", 1, true) ~= nil, text)

    -- One word, one mail, two listings: the mail can be of the other one, whose word never came.
    local function Two(first, second, mail, now)
        local panel, ledger = Panel({ Craft(1, T0, 5, 20000), List(1, T0 + 1, 21, first.price, first), List(1, T0 + 2, 22, second.price, second),
            Notice(1, T0 + HOUR, 4, 21), mail }, 1, nil, nil, now)
        for i, listing in ipairs(ledger.items[1].listings) do
            if listing.auction == 21 then return Lines(panel.rows[#panel.rows + 1 - i].tooltip), listing["end"] end
        end
    end
    local late = Sold(1, T0 + 2 * DAY, 40000, 20000)
    local hover, e = Two({ bid = 30000 }, { bid = 30000 }, late)
    T.check("a listing without an end can be the mail's", e.either and not hover:find("Earned %d") and hover:find("not known", 1, true), hover)
    hover, e = Two({ price = 40000, bid = 30000 }, { bid = 30000 }, late)
    T.check("so with a buyout beside a bid", not e.either or not hover:find("Earned %d"), hover)
    hover, e = Two({ price = 40000 }, { price = 40000 }, late)
    T.check("equal buyouts: the cost is still the mail's", not e.either or not hover:find("Earned %d"), hover)
    hover = Two({ bid = 30000 }, { bid = 30000 }, late, T0 + 23 * HOUR)
    T.check("one that is not over by its age either", not hover:find("Earned %d"), hover)
    hover = Two({ price = 40000 }, { price = 90000 }, late)
    T.check("one it cannot be of: exact", hover:find("Earned 1g 80s", 1, true) ~= nil, hover)

    -- Two that sold alike, and a third auction that is still there: what is recorded of it decides.
    local function Third(third, sale, at)
        local panel, ledger = Panel({ Craft(1, T0, 90, 20000), List(1, T0 + 1, 21, 40000), List(1, T0 + 2, 22, 40000),
            List(1, at or T0 + 3, 23, third.price, third), Notice(1, T0 + HOUR, 4, 21), Notice(1, T0 + HOUR + 60, 4, 22),
            Sold(1, T0 + 2 * HOUR, 40000, 20000, sale), Sold(1, T0 + 4 * HOUR, 40000, 20000, sale) }, 1, nil, nil, T0 + 5 * HOUR)
        local either, text = 0, {}
        for _, e in ipairs(ledger.items[1].ends) do either = either + (e.either and e.listing and 1 or 0) end
        for i, row in ipairs(panel.rows) do
            local line = Lines(row.tooltip)
            if line:find("arned") then text[#text + 1] = line end
        end
        text = table.concat(text, " / ")
        return either > 0 and text:find("Earned 1g 80s", 1, true) ~= nil, either .. " either: " .. text
    end
    T.check("another buyout, no bid", Third({ price = 90000 }))
    T.check("a bid above the mail's price", Third({ price = 90000, bid = 50000 }))
    T.check("a bid alone, above it", Third({ bid = 50000 }))
    T.check("a buyout under the price", Third({ price = 30000, bid = 20000 }))
    T.check("a stack of single prices the mail is not of", Third({ price = 30000, units = 5 }))
    local function Open(name, ...)
        local exact, text = Third(...)
        T.check("it can be: " .. name, not exact and text:find("^[1-9]") ~= nil, text)
    end
    Open("the same buyout", { price = 40000 })
    Open("a bid at the price", { bid = 40000 })
    Open("a bid under it, a buyout above", { price = 90000, bid = 30000 })
    Open("no price recorded", {})
    Open("put up between the two mails", { price = 40000 }, nil, T0 + 3 * HOUR)
    Open("a mail that does not say its price", { price = 90000 }, { price = false, cut = false })
end)

T.section("the crafts", function()
    local about = Craft(1, T0 + DAY, 2, 21000)
    about.spent.about = true
    local panel = Panel({ Craft(1, T0, 4, 20000), about, Craft(1, T0 + 2 * DAY, 1, 0, { spent = { lacks = SCALE, about = false, parts = { { item = SCALE, n = 2 } } } }),
        List(1, T0, 5, 40000) }, 1, { view = "crafts" })
    local got = Texts(panel.rows)
    T.eq("newest first", got[1], "27 Nov 10:00 | 1 | not known | Scorpid Scale")
    T.check("why, in sand", got[2] == "no price for Scorpid Scale" and panel.rows[2].color == SAND and panel.rows[1].colColors[2] == DIM, got[2])
    T.eq("about", got[3], "26 Nov 10:00 | 2 | about 2g 10s | Thick Leather about 21s")
    T.check("its reason", got[4]:find("^about: ") and panel.rows[4].kind == "line")
    T.eq("exact", got[5], "25 Nov 10:00 | 4 | 2g | Thick Leather 20s")
    T.check("what a price is", panel.foot:find("on average") ~= nil)
end)

T.section("the materials", function()
    local function Buy(time, units, each, max) return Rec("buy", LEATHER, time, { units = units, paid = units * each, max = max, daysLeft = 30 }) end
    local records = { Buy(T0 - 9, 40, 500, 502), Buy(T0 - 8, 20, 600, 502), Buy(T0 - 7, 40, 540, 502), Craft(1, T0, 4, 20000), List(1, T0, 5, 40000) }
    local panel = Panel(records, 1, { view = "materials" })
    local got = Texts(panel.rows)
    T.eq("a material", got[1], "Thick Leather | 10 | 20s | 2g")
    T.eq("over max, under it", got[2], "2 purchases over max  25 Nov: 40 at 5s 40c, max 5s 2c, and 1 more")
    T.check("the words in orange", panel.rows[2].text:find("^|cffff8000") ~= nil)
    local part = Panel({ Rec("buy", LEATHER, T0 - 9, { units = 3, paid = 1507, max = 502 }), Craft(1, T0, 4, 20000), List(1, T0, 5, 40000) }, 1, { view = "materials" })
    T.eq("over by a part of a copper", Texts(part.rows)[2], "1 purchase over max  25 Nov: 3 at 5s 3c, max 5s 2c")
    T.eq("a line each", select(2, Lines(panel.rows[2].tooltip):gsub("max 5s 2c", "")), 2)
    T.eq("the sum", got[3], "Crafted for |  |  | 2g")
    T.eq("in the marks", panel.marks, "2 purchases over max")
    T.eq("which crafts", panel.foot, "What you paid, on average over your 4 crafts.")
    panel = Panel({ Craft(1, T0, 4, 20000), List(1, T0, 5, 40000) }, 1, { view = "materials" })
    T.check("a vendor's price", panel.rows[1].colSubs and panel.rows[1].colSubs[2] == "vendor")
end)

-- A word of the game and a mail are put together as one auction. The mail can be another's when
-- one is over that nothing was read of, or when a post was not recorded.
T.section("a mail that can be of an auction without a result", function()
    local function World(how, id, more)
        local records = { Craft(1, T0, 4, 20000), List(1, T0, 5, 40000, { duration = 1 }), List(1, T0 + 10 * HOUR, 6, 40000, { duration = 1 }) }
        if how == "sold" then
            records[4], records[5] = Notice(1, T0 + 11 * HOUR, 4, id), Sold(1, T0 + 20 * HOUR, 40000, 20000)
        else
            records[4], records[5] = Notice(1, T0 + 12 * HOUR, 5, id), Mail("expired", 1, T0 + 20 * HOUR)
        end
        for _, record in ipairs(more or {}) do records[#records + 1] = record end
        return records
    end
    local OTHER = "What it earned is not known: its mail can be that of another auction."
    for _, id in ipairs({ false, 6 }) do
        local name = id and ", with its number" or ", without a number"
        local panel = Panel(World("sold", id or nil), 1)
        T.eq("sold" .. name, Texts(panel.rows)[1], "25 Nov 20:00 | 1 | 4g | sold after about 1 h")
        T.check("its money is not told", Lines(panel.rows[1].tooltip):find(OTHER, 1, true) ~= nil, Lines(panel.rows[1].tooltip))
        T.eq("the other one: not that nothing was read", Texts(panel.rows)[2], "25 Nov 10:00 | 1 | 4g | ended 25 Nov 12:00, result not known")
        T.check("the other one: in grey", panel.rows[2].colColors[3] == DIM)
        T.check("the sum holds", Fact(panel, "Earned").text == "1g 80s", Fact(panel, "Earned").text)

        panel = Panel(World("expired", id or nil), 1)
        local back, earned = Fact(panel, "Came back"), Fact(panel, "Earned")
        T.eq("came back" .. name, back.text, "about 1 expired")
        T.check("its deposit", back.sub:find("deposits lost about 7s 20c", 1, true) ~= nil, back.sub)
        T.eq("earned", earned.text, "about -7s 20c")
        T.check("why", Lines(earned.tooltip):find("A returned mail can be of an auction that is not counted here.", 1, true) ~= nil
            and not Lines(earned.tooltip):find("some coppers off", 1, true), Lines(earned.tooltip))
        T.eq("in the list", HV.List(Build(World("expired", id or nil)), {}, Ui())[1].cells[3].text, "about 1")
    end

    -- The listing is known, only its deposit was not recorded: the reason says that and nothing else.
    local bare = List(1, T0, 5, 40000, { duration = 1 })
    bare.deposit = nil
    local came = Fact(Panel({ Craft(1, T0, 4, 20000), bare, Notice(1, T0 + 2 * HOUR, 5, 5) }, 1), "Came back")
    T.eq("no deposit in the record", came.text .. "; " .. came.sub, "1 expired; deposits lost not known; listed at 4g")
    T.eq("and why", Lines(came.tooltip), "The deposit of a listing that came back was not recorded.")
    came = Fact(Panel({ Craft(1, T0, 4, 20000), Mail("expired", 1, T0 + 20 * HOUR) }, 1), "Came back")
    T.check("no listing at all: not that several fit", Lines(came.tooltip):find("not recorded, or more than one fits", 1, true) ~= nil, Lines(came.tooltip))

    -- With both read nothing is open.
    local panel = Panel(World("expired", 6, { Mail("expired", 1, T0 + 21 * HOUR) }), 1)
    T.eq("both mails taken", Fact(panel, "Came back").text, "2 expired")
    panel = Panel(World("sold", 6, { Sold(1, T0 + 21 * HOUR, 40000, 20000) }), 1)
    T.check("both sales", Lines(panel.rows[1].tooltip):find("Earned 1g 80s", 1, true) ~= nil, Lines(panel.rows[1].tooltip))

    -- One still listed has not come back.
    local records = World("expired", 6)
    records[2].duration = 3
    T.eq("the other one is up", Fact(Panel(records, 1, nil, nil, T0 + 21 * HOUR), "Came back").text, "1 expired")

    -- Nor has it sold when a list shows it up after the money was taken.
    records = World("sold", 6)
    records[2].duration, records[3].duration = 3, 3
    records[6] = Rec("owned", nil, T0 + 21 * HOUR, { asked = T0 + 21 * HOUR, up = { [5] = 3 * HOUR }, sold = {}, other = {} })
    panel = Panel(records, 1, nil, nil, T0 + 22 * HOUR)
    T.check("the other one is up later", Lines(panel.rows[1].tooltip):find("Earned 1g 80s", 1, true) ~= nil, Lines(panel.rows[1].tooltip))

    -- A word and its mail that can be a silent one's, and a sale only its mail tells of: that one's
    -- money is its own.
    panel = Panel({ Craft(1, T0, 4, 20000), List(1, T0, 5, 40000), List(1, T0 + 60, 6, 40000), List(1, T0 + 120, 7, 40000),
        Notice(1, T0 + HOUR, 4, 5), Sold(1, T0 + 3 * HOUR, 40000, 20000), Sold(1, T0 + 3 * HOUR + 1, 40000, 20000) }, 1)
    local alone
    for _, row in ipairs(panel.rows) do
        if row.tooltip and Lines(row.tooltip):find("The day its mail was taken.", 1, true) then alone = Lines(row.tooltip) end
    end
    T.check("a sale only its mail tells of", alone and alone:find("Earned 1g 80s", 1, true) ~= nil, alone)

    -- Beside one that sold and that only a list told of: that is not one with another number, but can
    -- be one whose number is not known.
    local beside = { Craft(1, T0, 4, 20000), List(1, T0, 5, 40000, { duration = 1 }),
        Rec("owned", nil, T0 + 5 * HOUR, { asked = T0 + 5 * HOUR, up = {}, sold = {},
            other = { { auction = 8, item = 1, units = 1, buyout = 50000, status = "sold" } } }) }
    panel = Panel(beside, 1)
    T.check("one with a number: nothing was read of it", table.concat(Texts(panel.rows), "; "):find("ended 25 Nov 12:00, result not read yet", 1, true) ~= nil,
        table.concat(Texts(panel.rows), "; "))
    beside[2].auction, beside[2].auctions = nil, nil
    panel = Panel(beside, 1)
    T.check("not that nothing was read of it", table.concat(Texts(panel.rows), "; "):find("ended 25 Nov 12:00, result not known", 1, true) ~= nil,
        table.concat(Texts(panel.rows), "; "))
    for _, row in ipairs(panel.rows) do
        if (Plain(row.cols[3])):find("result not known", 1, true) then T.check("in grey", row.colColors[3] == DIM) end
    end

    -- Two sold, and one that ended unseen before the second mail was taken: either can be the one without its money.
    panel = Panel({ Craft(1, T0, 4, 20000), List(1, T0, 5, 40000), List(1, T0 + 60, 6, 40000), Notice(1, T0 + HOUR, 4),
        Notice(1, T0 + HOUR + 100, 4), Sold(1, T0 + 3 * HOUR, 40000, 20000), List(1, T0 + 4 * HOUR, 7, 40000, { duration = 1 }),
        Sold(1, T0 + 9 * HOUR, 40000, 20000) }, 1)
    local told, sales = 0, 0
    for _, row in ipairs(panel.rows) do
        local tip = Lines(row.tooltip)
        told, sales = told + (tip:find("Earned 1g", 1, true) and 1 or 0), sales + (tip:find(OTHER, 1, true) and 1 or 0)
    end
    T.check("neither is told its money", told == 0 and sales == 2, told .. " told, " .. sales .. " not known")

    -- A post that was not recorded has no listing.
    local lost = Rec("unlisted", 1, T0 + 1, { why = "unread" })
    local function One(how)
        local all = World(how, 6, { lost })
        table.remove(all, 2)
        return all
    end
    panel = Panel(One("sold"), 1)
    T.check("a sale beside a lost post", Lines(panel.rows[1].tooltip):find(OTHER, 1, true) ~= nil, Lines(panel.rows[1].tooltip))
    T.eq("a return beside one", Fact(Panel(One("expired"), 1), "Came back").text, "about 1 expired")
end)

T.section("how many units a stack sold, and how many stacks came back, when mails can be swapped", function()
    -- Two stacks sold at one price of a unit, 20 of one and all 60 of the other; both mails were taken at once.
    local function Stack(time, id) return List(1, time, id, 110, { units = 60, posted = 60 }) end
    local records = { Craft(1, T0, 120, 35), Stack(T0, 5), Stack(T0 + 24 * HOUR, 6), Notice(1, T0 + 20 * HOUR, 4, 5), Notice(1, T0 + 30 * HOUR, 4, 6) }
    local function Mails(a, b)
        records[6], records[7] = Sold(1, T0 + 50 * HOUR, a * 110, a * 35, { units = a }), Sold(1, T0 + 50 * HOUR, b * 110, b * 35, { units = b })
        return Texts(Panel(records, 1).rows)
    end
    for _, order in ipairs({ { 20, 60 }, { 60, 20 } }) do
        local rows = Mails(order[1], order[2])
        T.eq("which sold whole is not told", rows[1], "26 Nov 10:00 | 60 | 1s 10c | sold, all or a part")
        T.check("in green", Panel(records, 1).rows[1].colColors[3] == GREEN)
        T.eq("of neither", rows[2], "25 Nov 10:00 | 60 | 1s 10c | sold, all or a part")
    end
    T.eq("both whole: no matter whose mail is whose", Mails(60, 60)[1], "26 Nov 10:00 | 60 | 1s 10c | sold after about 6 h")

    -- Three attachments in one mail, and no stack is known they can be of.
    local function Back() return Mail("expired", 1, T0 + 60 * HOUR) end
    records = { Craft(1, T0, 120, 35), Stack(T0 + 70 * HOUR, 7), Back(), Back(), Back() }
    for i = 3, 5 do records[i].units = 20 end
    records[6] = Rec("unlisted", 1, T0 + HOUR, { why = "unread" })
    T.eq("one or three of a lost post", Fact(Panel(records, 1), "Came back").text, "about 3 expired")
    T.eq("in its cell", Cell(Panel(records, 1), "back").number, "|cffc7baa1about|r 3")
    records[6] = nil
    local panel = Panel(records, 1)
    T.eq("one auction or three", Fact(panel, "Came back").text, "about 3 expired")
    T.check("why", Lines(Fact(panel, "Earned").tooltip):find("Returned mails can be one auction or several.", 1, true) ~= nil,
        Lines(Fact(panel, "Earned").tooltip))
end)

T.section("the colours", function()
    T.eq("as they are", Rgb(GREEN) .. " " .. Rgb(BLUE) .. " " .. Rgb(SAND) .. " " .. Rgb(DIM), "0.4,1,0.4 0.45,0.75,1 0.78,0.73,0.63 0.59,0.57,0.53")
    T.eq("no other grey", HV.GREY, nil)
end)

T.section("the foot", function()
    T.eq("how many", HV.Foot(Build({ Craft(1, T0, 1, 5), List(1, T0, 5, 100) }), 10000), "2 of 10,000 records, the oldest of 25 Nov")
    T.eq("when it was full before", HV.Foot(Build({ Craft(1, T0, 1, 5), List(1, T0, 5, 100) }), 10000, true),
        "2 of 10,000 records, the oldest of 25 Nov; older ones can be missing")
    T.eq("full: the count says it", HV.Foot(Build({ Craft(1, T0, 1, 5), List(1, T0, 5, 100) }), 2, true),
        "2 of 2 records, the oldest of 25 Nov")
    local lost = Rec("sold", 1, T0, {})
    lost.house = nil
    local text = HV.Foot(Build({ Craft(1, T0, 1, 5), List(1, T0, 5, 100), lost, Rec("expired", 1, T0 + 1, { units = 1 }), Rec("buy", nil, T0, {}) }), 10000)
    T.check("what has no place", text:find("1 record without an auction house", 1, true) and text:find("1 mail without a date", 1, true)
        and text:find("1 record without an item", 1, true), text)
    T.check("plain characters", Ascii(text))
    text = HV.Foot(Build({ Craft(1, T0, 1, 5), List(1, T0, 5, 100), Rec("unlisted", nil, T0, { why = "unread" }), Rec("unlisted", nil, T0, { auction = 8 }),
        Rec("unlisted", 1, T0, {}), Rec("unlisted", nil, T0, { auction = 5 }) }), 10000)
    T.check("lost listings of no known item", text:find("; 2 records of a listing that is not known$") ~= nil, text)
    T.eq("none", HV.Foot(Build({}), 10000), "No records yet.")
end)

T.section("damaged records", function()
    local ledger = Build({ Rec("craft", 1, T0, { spent = 5, units = "x" }), Rec("list", 1, T0, { price = "a", cost = 7 }), Rec("sold", 1, nil, { units = 1, from = 3 }) })
    for _, view in ipairs({ "listings", "crafts", "materials", "what" }) do
        T.check(view, HV.Panel(ledger, 1, Ui({ view = view })) ~= nil)
    end
    local priced = Build({ Craft(1, T0 - 60, 1, 5), List(1, T0 - 30, 5, 100), Rec("sold", 1, T0, { units = 1, price = "3g", received = 5, cut = 1, deposit = 0 }) })
    T.check("a sale whose price is no number", (pcall(HV.Panel, priced, 1, Ui({ view = "listings" }))))
    T.check("list and boxes", #HV.List(ledger, {}, Ui()) == 1 and #HV.Boxes(L.Totals(ledger)).boxes == 3)
end)

T.finish()
