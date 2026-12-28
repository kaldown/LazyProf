-- scripts/test_profit_view.lua
--
-- The profit view: the recipe list, the chosen recipe under it and the lines that
-- stand where there is no list. Pure: held against the leggings and vests of
-- scripts/lib/profitworld.lua, and its reagent table against random worlds.

-- Run from the addon root:  lua5.1 scripts/test_profit_view.lua

package.path = "./?.lua;" .. package.path
local T = require("scripts.lib.check").new()

local LazyProf = {}
loadfile("Core/Constants.lua")("LazyProf", LazyProf)
loadfile("Modules/Guide/Text.lua")("LazyProf", LazyProf)
loadfile("Modules/Profit/Report.lua")("LazyProf", LazyProf)
loadfile("Modules/Profit/Engine.lua")("LazyProf", LazyProf)
loadfile("Modules/Profit/Disenchant.lua")("LazyProf", LazyProf)
loadfile("Modules/Profit/View.lua")("LazyProf", LazyProf)
loadfile("Modules/Profit/Unlearned.lua")("LazyProf", LazyProf)
local debugLines = {}
function LazyProf:Debug(category, text) debugLines[#debugLines + 1] = category .. ": " .. text end
local V = LazyProf.ProfitView

-- The lines in the list's place -------------------------------------------------

local function Color(c) return c and table.concat(c, ",") or "nil" end
local nextId = 1000
local Z = 1000

-- A judged row: what a craft leaves, what it costs, what a vendor pays.
local function Row(name, leaves, C, vendorS, extra)
    nextId = nextId + 1
    local row = {
        recipe = { id = nextId, name = name },
        S = C + leaves, vendorS = vendorS or (C + leaves), C = C, leaves = leaves,
        tags = { disagree = false }, saleInfo = {},
        group = leaves >= Z and "earns" or "falls",
    }
    for k, v in pairs(extra or {}) do row[k] = v end
    return row
end
local function Unjudged(name)
    nextId = nextId + 1
    return { recipe = { id = nextId, name = name }, tags = {}, group = "unjudged" }
end
local function OkState(rows, loading)
    return { kind = "ok", result = { rows = rows }, head = { mode = "vendor", loading = loading or 0 } }
end

T.section("state rows", function()
    local function Texts(rows)
        local out = {}
        for i, row in ipairs(rows) do out[i] = row.text end
        return table.concat(out, " | ")
    end
    local rows = V.StateRows({ kind = "noBook", profKey = "leatherworking" }, "Leatherworking")
    T.eq("no book", Texts(rows), "Open Leatherworking once so its recipes can be read.")
    T.eq("a line row", rows[1].kind, "line")
    rows = V.StateRows({ kind = "oldBook", profKey = "leatherworking" }, "Leatherworking")
    T.eq("old book", Texts(rows), "Open Leatherworking once so its recipes can be read.")
    rows = V.StateRows({ kind = "notice", key = "noAddon" }, "Leatherworking")
    T.eq("notice", Texts(rows), LazyProf.GuideText.RequirementNotice("noAddon"))
    rows = V.StateRows({ kind = "notice", key = "selfFound" }, "Leatherworking")
    T.eq("notice self-found", Texts(rows), LazyProf.GuideText.RequirementNotice("selfFound"))
    rows = V.StateRows({ kind = "error", message = "boom" }, "Leatherworking")
    T.eq("error", Texts(rows),
        "The profit list could not be worked out: boom. Run /lp diag profit and paste what it shows.")

    local follows
    rows, follows = V.StateRows(OkState({ Row("A", 1500, 500) }), "Leatherworking")
    T.eq("a list: nothing in its place", rows, nil)
    T.eq("a list follows", follows, true)

    rows, follows = V.StateRows(OkState({ Unjudged("A"), Unjudged("B") }), "Leatherworking")
    T.eq("nothing judged", Texts(rows), "No recipe can be judged.")
    T.eq("the unjudged fold follows", follows, true)

    rows, follows = V.StateRows(OkState({ Row("A", 1500, 500) }, 7), "Leatherworking")
    T.eq("loading line", Texts(rows), "7 items are still loading; their recipes follow.")
    T.eq("loading grey", Color(rows[1].color), "0.7,0.7,0.7")
    T.eq("list follows the loading line", follows, true)
    rows, follows = V.StateRows(OkState({ Unjudged("A") }, 1), "Leatherworking")
    T.eq("loading one, nothing judged: only the loading line", Texts(rows),
        "1 item is still loading; its recipes follow.")
    T.eq("the unjudged fold follows while loading", follows, true)

    rows = V.StateRows({ kind = "notice", key = "somethingNew" }, "Leatherworking")
    T.eq("notice without a text", Texts(rows), "The profit list cannot be shown.")
    rows = V.StateRows({ kind = "noBook" }, nil)
    T.eq("no book, no profession name", Texts(rows), "Open the profession once so its recipes can be read.")
    rows = V.StateRows({ kind = "error", message = "bad data." }, "Leatherworking")
    T.eq("error ending in a full stop", Texts(rows),
        "The profit list could not be worked out: bad data. Run /lp diag profit and paste what it shows.")

    for _, kind in ipairs({ "noBook", "notice", "error" }) do
        local _, f = V.StateRows({ kind = kind, key = "noAddon", message = "x" }, "Leatherworking")
        T.check("no list after " .. kind, not f)
    end
end)

T.section("what selling at auction counts", function()
    T.eq("the cut of the game's auction house", V.AuctionTip(), "Potential, not sure. Counts the lowest listing less the "
        .. "5% cut; one of an earlier day says so. It cannot tell one stray listing from a market, nor whether yours will "
        .. "sell. Unsold, the deposit is lost.")
end)

---------------------------------------------------------------------------
-- The list with the chosen recipe under it
---------------------------------------------------------------------------
assert(loadfile("Modules/Profit/Plan.lua"))("LazyProf", LazyProf)
local World = require("scripts.lib.profitworld")
local Shown = require("scripts.lib.shown")
local P = LazyProf.ProfitPlan
-- Every world the suite judges, for the check of the filter against the panels at the end.
local worlds, judged = {}, World.state
World.state = function(overrides)
    local state, rows, ctx = judged(overrides)
    worlds[#worlds + 1] = { state = state, ctx = ctx }
    return state, rows, ctx
end
date = date or os.date   -- a global of the game

local LEGGINGS, VEST, HIDE = 10572, 10544, 8172
local GREEN, PALE, RED, BLUE = "0.4 1 0.4", "1 0.85 0.45", "1 0.3 0.3", "0.45 0.75 1"
local GREY, WHITE, GOLD = "0.7 0.7 0.7", "1 1 1", "1 0.82 0"
local function Color(c) return c and table.concat(c, " ", 1, 3) or "none" end

-- What the panel is given besides the recipe, with the order as the order module hands it out.
local function PanelUi(ctx, over)
    local ui = { n = 50, ways = {}, order = { version = 1, picks = {}, ways = {} }, priceOf = World.priceNow(ctx),
        icon = function(itemId) return "icon" .. itemId end, clicks = {} }
    ui.onWay = function(itemId, way) ui.clicks[#ui.clicks + 1] = itemId .. " " .. way end
    ui.onPrice = function(itemId) ui.clicks[#ui.clicks + 1] = "price " .. itemId end
    for key, value in pairs(over or {}) do ui[key] = value end
    return ui
end
local function OrderOf(ways, ...)
    local order = { version = 1, picks = {}, ways = ways }
    for i, entry in ipairs({ ... }) do
        local row, n, mode, plan = entry[1], entry[2], entry[3], entry[4]
        order.picks[i] = { id = row.recipe.id, name = row.recipe.name, n = n, mode = mode or "vendor", at = 0,
            ways = ways, plan = plan or P.Build(row, World.STOCK) }
    end
    return order
end

-- A list row or a table row as one line: a value in a box in brackets, the switch after the
-- name with the way in use in capitals.
local function SwitchText(row)
    return row.switch and (row.switch.way == "make" and " {Buy|MAKE}" or " {BUY|Make}") or ""
end
local function EntryText(row)
    if row.kind ~= "entry" then return "[" .. row.text .. "]" end
    local cells = {}
    for i, cell in ipairs(row.cells) do cells[i] = cell.text end
    return row.text .. ": " .. table.concat(cells, " / ") .. (row.suffix and " " .. row.suffix or "")
        .. (row.mark and " !" or "")
end
local function ListText(rows)
    local out = {}
    for i, row in ipairs(rows) do out[i] = EntryText(row) end
    return table.concat(out, "\n")
end
local function RowText(row)
    local cells = {}
    for i = 1, 4 do
        cells[i] = (row.colBoxes[i] and "[" .. row.cols[i] .. "]" or row.cols[i]) .. (row.colChecks[i] and "OK" or "") ..
            (row.colSubs[i] and "(" .. row.colSubs[i]:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. ")" or "")
    end
    return ("  "):rep(row.indent) .. row.text .. SwitchText(row) .. ": " .. table.concat(cells, " | ")
end
local function TableText(rows)
    local out = {}
    for i, row in ipairs(rows) do out[i] = RowText(row) end
    return table.concat(out, "\n")
end
local function RowOf(rows, name)
    for _, row in ipairs(rows) do if row.text == name then return row end end
end
local function BoxText(cost)
    local out = {}
    for i, box in ipairs(cost.boxes) do
        out[i] = box.caption .. " " .. box.amount
        for _, note in ipairs(box.notes) do
            out[i] = out[i] .. " (" .. (note.text or note.label .. " " .. note.amount) .. ")"
        end
    end
    return table.concat(out, "; ")
end
local function TipText(lines)
    local out = {}
    for i, line in ipairs(lines or {}) do out[i] = line[1] end
    return table.concat(out, "; ")
end
local function ButtonText(panel)
    local b = panel.button
    return b.text .. " " .. (b.enabled and "on" or "off") .. " " .. tostring(b.action)
end
local function PanelOf(overrides, id, over)
    local state, rows, ctx = World.state(overrides)
    local ui = PanelUi(ctx, over)
    return V.Panel(state, rows[id], ui), ui, rows, ctx, state
end

T.section("columns", function()
    local function Text(mode, sort)
        local columns, shown = V.Columns(mode, sort)
        local out = {}
        for i, c in ipairs(columns) do out[i] = c.key .. "=" .. c.text .. (c.sortable and "*" or "") end
        return table.concat(out, " ") .. " by " .. shown, columns
    end
    local text, columns = Text("vendor", "sale")
    T.eq("columns: vendor", text, "name=Recipe cost=Cost* sale=Vendor pays* profit=Profit* by sale")
    T.eq("columns: per craft", columns[1].sub, "per craft")
    T.eq("columns: auction", Text("auction", "unsold"), "name=Recipe cost=Cost* sale=AH price* profit=If sold* unsold=If unsold* by unsold")
    T.eq("columns: auction, the price is of one item", select(2, Text("auction", "sale"))[3].sub, "each")
    T.eq("columns: before the cut", select(2, Text("auction", "sale"))[3].tooltip[1],
        "The auction house's price of one item, before the 5% cut.")
    for _, c in ipairs({ { "vendor", "unsold" }, { "auction", "name" }, { "vendor", nil }, { "vendor", "name" } }) do
        local _, shown = V.Columns(c[1], c[2])
        T.eq("columns: " .. c[1] .. " has no " .. tostring(c[2]), shown, "profit")
    end
    local function Way(mode, sort, reversed) return (select(3, V.Columns(mode, sort, reversed))) end
    T.eq("columns: which way each goes", Way("vendor", "cost") .. " " .. Way("vendor", "sale") .. " " .. Way("vendor", "profit"),
        "up down down")
    T.eq("columns: reversed", Way("vendor", "cost", true) .. " " .. Way("vendor", "profit", true), "down up")
    T.eq("columns: reversed counts only for its own column", Way("auction", "name", true), "down")
end)

T.section("list: vendor", function()
    local state, rows = World.state()
    local clicked
    local list, first = V.List(state, {}, { sel = VEST, order = OrderOf({}, { rows[LEGGINGS], 50 }),
        icon = function(itemId) return "icon" .. itemId end, onRow = function(id) clicked = id end })
    T.eq("list: names and money", ListText(list),
        "Wild Leather Leggings: 73s 50c / 1g 15s 85c / 42s 35c x50\nWild Leather Vest: 51s 3c / 80s 2c / 28s 99c")
    T.eq("list: the first row", first, LEGGINGS)
    T.check("list: selection, icon, no tooltip of its own", list[2].selected and not list[1].selected
        and list[1].icon == "icon8212" and list[1].tooltip == nil)
    list[2].onClick()
    T.eq("list: a click names the recipe", clicked, VEST)
    T.eq("list: the profit is green", Color(list[1].cells[3].color), GREEN)
    T.eq("list: under Min profit not there", ListText(V.List(World.state({ minLeave = 3000 }), {}, {})),
        "Wild Leather Leggings: 73s 50c / 1g 15s 85c / 42s 35c")
    T.eq("list: nothing without a judgement", #V.List({ kind = "noBook" }, {}, {}), 0)
end)

-- Rows made by hand: { name, leaves, cost, vendorS, extra }.
local function HandState(mode, list)
    local rows = {}
    for i, r in ipairs(list) do
        rows[i] = r[2] and Row(r[1], r[2], r[3], r[4], r[5]) or Unjudged(r[1])
        for key, value in pairs(not r[2] and r[5] or {}) do rows[i][key] = value end
        if r[2] and mode == "vendor" then rows[i].saleInfo = nil end
    end
    return { kind = "ok", result = { rows = rows }, stock = {},
        head = { mode = mode, minLeave = Z, names = function(id) return "Item " .. id end, scan = { age = 0 } } }
end
local function Order(list)
    local out = {}
    for i, row in ipairs(list) do out[i] = row.text end
    return table.concat(out, " ")
end

T.section("list: sorted", function()
    local state = HandState("vendor", { { "B", 2000, 5000 }, { "A", 2000, 5000 }, { "C", 3000, 9000 }, { "D", 1500, 100 } })
    T.eq("sort: profit, then name", Order(V.List(state, { sort = "profit" }, {})), "C A B D")
    T.eq("sort: cost, lowest first", Order(V.List(state, { sort = "cost" }, {})), "D A B C")
    T.eq("sort: what the vendor pays", Order(V.List(state, { sort = "sale" }, {})), "C A B D")
    T.eq("sort: profit reversed", Order(V.List(state, { sort = "profit", reversed = true }, {})), "D A B C")
    T.eq("sort: cost reversed", Order(V.List(state, { sort = "cost", reversed = true }, {})), "C A B D")
    T.eq("sort: one the mode has no column for, reversed", Order(V.List(state, { sort = "unsold", reversed = true }, {})), "C A B D")
    T.eq("sort: one the mode has no column for", Order(V.List(state, { sort = "unsold" }, {})), "C A B D")

    state = HandState("auction", {
        { "Disputed", 90000, 10, 100, { tags = { disagree = true } } }, { "A", 2000, 5000, 4000 }, { "B", 3000, 5000, 1000 },
        { "Sure", 1200, 800, 2000 }, { "Same", 1200, 900, 2100 } })
    state.result.rows[4].saleInfo = nil
    T.eq("sort: disputed last by profit", Order(V.List(state, { sort = "profit" }, {})), "B A Same Sure Disputed")
    T.check("sort: disputed last reversed too", Order(V.List(state, { sort = "profit", reversed = true }, {})):find("Disputed$") ~= nil)
    T.eq("sort: disputed last by cost", Order(V.List(state, { sort = "cost" }, {})), "Sure Same B A Disputed")
    local list = V.List(state, { sort = "unsold" }, {})
    T.eq("sort: unsold", Order(list), "Same Sure A B Disputed")
    T.eq("auction: cells", EntryText(list[3]), "A: 50s / - / 20s / -10s")
    T.eq("auction: a sale is blue, unsold a loss is red", Color(list[3].cells[3].color) .. ", " .. Color(list[3].cells[4].color),
        BLUE .. ", " .. RED)
    T.eq("auction: sold to a vendor is sure", Color(list[2].cells[3].color) .. ", " .. Color(list[2].cells[4].color),
        GREEN .. ", " .. GREEN)
    T.check("auction: disputed is marked", list[5].mark and TipText(list[5].tooltip) == "prices disagree")
end)

-- Finding a recipe by its name ------------------------------------------------------

T.section("list: a search", function()
    local function State(minLeave, mode)
        local rows = { Row("Turtle Scale Gloves", 2168, 7612), Row("Green Leather Armor", 3669, 3741),
            Row("Turtle Scale Breastplate", 932, 8888), Row("Turtle Scale Helm", 4833, 16796), Unjudged("Turtle Hat"),
            Row("Wool Bag (large)", 1500, 100), Row("Turtle Rag", -5, 100) }
        for _, row in ipairs(rows) do
            if row.leaves then row.group = row.leaves >= minLeave and "earns" or "falls" end
        end
        local state = OkState(rows)
        state.head.minLeave, state.head.mode, state.stock = minLeave, mode or "vendor", {}
        state.head.names = function(id) return "item " .. id end
        return state
    end
    local function Names(state, search, prefs, ui)
        ui = ui or {}
        ui.search = search
        local rows, firstId = V.List(state, prefs or { sort = "profit" }, ui)
        local out, first = {}, nil
        for i, row in ipairs(rows) do
            out[i] = row.recipeId and row.text or "[" .. row.text .. "]"
            if firstId and row.recipeId == firstId then first = first or row.text end
        end
        return table.concat(out, ", "), first
    end
    local state = State(1000)
    local names, first = Names(state, "  TURTLE ")
    T.eq("what leaves it, what does not, what has no price", names, "Turtle Scale Helm, Turtle Scale Gloves, "
        .. "[Under your Min profit], Turtle Scale Breastplate, Turtle Rag, [Without a price], Turtle Hat")
    T.eq("the first one", first, "Turtle Scale Helm")
    T.eq("in the order of the titles", Names(state, "scale", { sort = "cost" }),
        "Turtle Scale Gloves, Turtle Scale Helm, [Under your Min profit], Turtle Scale Breastplate")
    T.eq("... the other way round", Names(state, "scale", { sort = "cost", reversed = true }),
        "Turtle Scale Helm, Turtle Scale Gloves, [Under your Min profit], Turtle Scale Breastplate")
    T.eq("anywhere in the name", Names(state, "scale h"), "Turtle Scale Helm")
    names, first = Names(state, "breastp")
    T.eq("only one Min profit hides", names .. " " .. first, "[Under your Min profit], Turtle Scale Breastplate Turtle Scale Breastplate")
    T.eq("a bracket is a bracket", Names(state, "bag ("), "Wool Bag (large)")
    for _, text in ipairs({ "%", "t.r", "[", "scale-", "xyz" }) do
        names, first = Names(state, text)
        T.eq("nothing found: " .. text, names .. " " .. tostring(first), "[No recipe you know has this in its name.] nil")
    end
    for _, text in ipairs({ "", "   " }) do
        T.eq("no text, the list as always", Names(state, text), (Names(state, nil)))
    end
    T.eq("no Min profit", Names(State(0), "turtle s"), "Turtle Scale Helm, Turtle Scale Gloves, Turtle Scale Breastplate")
    T.eq("no Min profit: what loses", Names(State(0), "rag"), "[Earn nothing today], Turtle Rag")
    T.eq("nothing leaves so much", Names(State(90000), "helm"), "[Under your Min profit], Turtle Scale Helm")
    T.check("Matches", V.Matches(state.result.rows[1], "GLOVES ") and not V.Matches(state.result.rows[1], "helm")
        and V.Matches(state.result.rows[1], "") and V.Matches(state.result.rows[1], nil))
end)

T.section("panel: a recipe found that Min profit hides", function()
    local function Text(panel)
        local out = {}
        for i, row in ipairs(panel.rows) do
            out[i] = row.cols[4] .. (Color(row.colColors[3]) == "1 0.3 0.3" and " red" or "")
        end
        return tostring(panel.note) .. " / " .. table.concat(out, ",") .. " / " .. tostring(panel.button.enabled) .. " / "
            .. (BoxText(panel.cost):find("at max prices", 1, true) and "at max" or "no at max")
    end
    local state, rows, ctx = World.state({ minLeave = 10000 })   -- the leggings leave 42s 35c
    local ui = PanelUi(ctx, { n = 1, found = true })
    T.eq("fixture: hidden", V.Listed(rows[LEGGINGS]), false)
    T.eq("to a vendor", Text(V.Panel(state, rows[LEGGINGS], ui)),
        "Leaves 42s 35c, under your Min profit of 1g / -,-,-,-,- / false / no at max")
    state, rows, ctx = World.state({ minLeave = 20000, mode = "auction", sales = { [8212] = World.market(20000) } })
    T.eq("at auction", Text(V.Panel(state, rows[LEGGINGS], PanelUi(ctx, { n = 1, found = true }))),
        "Leaves 1g 16s 50c if it sells, under your Min profit of 2g / -,-,-,-,- / false / no at max")
    state, rows, ctx = World.state({ facts = { [8212] = { sell = 7248, bind = 0 } } })
    T.eq("a loss", Text(V.Panel(state, rows[LEGGINGS], PanelUi(ctx, { n = 1, found = true }))),
        "Loses 1s 2c at today's prices / -,-,-,-,- / false / no at max")
    state, rows, ctx = World.state({ mode = "auction", facts = { [8212] = { sell = 0, bind = 0 } }, sales = { [8212] = World.market(7630) } })
    T.eq("a loss at auction", (Text(V.Panel(state, rows[LEGGINGS], PanelUi(ctx, { n = 1, found = true }))):match("^[^/]+")),
        "Loses 1s 2c even if it sells ")
    state, rows, ctx = World.state()
    local shown = V.Panel(state, rows[LEGGINGS], PanelUi(ctx, { n = 1, found = true }))
    T.check("one that leaves it: as always", shown.button.enabled and shown.rows[1].max ~= nil and shown.note == nil)
end)

T.section("list: the auction house's price", function()
    local function List(sales, sort, reversed)
        return V.List(World.state({ mode = "auction", minLeave = 0, sales = sales }), { sort = sort, reversed = reversed }, {})
    end
    local both = { [8212] = World.market(20000), [8211] = World.market(8100) }
    local list = List(both, "sale")
    T.eq("listing: before the cut, for one", ListText(list),
        "Wild Leather Leggings: 73s 50c / 2g / 1g 16s 50c / 42s 35c\nWild Leather Vest: 51s 3c / 81s / 28s 99c / 28s 99c")
    T.eq("listing: grey where a vendor pays more", Color(list[1].cells[2].color) .. ", " .. Color(list[2].cells[2].color),
        "1 1 1, " .. GREY)
    T.eq("listing: lowest first", Order(List(both, "sale", true)), "Wild Leather Vest Wild Leather Leggings")
    local one = { [8211] = World.market(8100), [8212] = World.market(20000, 4) }
    T.eq("listing: too old is none, and last", ListText(List(one, "sale")),
        "Wild Leather Vest: 51s 3c / 81s / 28s 99c / 28s 99c\nWild Leather Leggings: 73s 50c / - / 42s 35c / 42s 35c")
    T.eq("listing: last the other way round too", Order(List(one, "sale", true)), "Wild Leather Vest Wild Leather Leggings")
    local vendor, rows = World.state({ sales = both })
    T.eq("listing: known in vendor mode too", V.Listing(rows[LEGGINGS]), 20000)
    T.eq("listing: but not drawn there", #V.List(vendor, {}, {})[1].cells, 3)
end)

T.section("list: the dot is only for what the row does not show", function()
    local LEGGINGS = 10572
    local function Row(o)
        for _, desc in ipairs(V.List(World.state(o), {}, {})) do
            if desc.recipeId == LEGGINGS then return desc end
        end
    end
    T.check("dot: none for a price of yesterday", not Row({ prices = { [8171] = World.market(568, 1) } }).mark)
    T.check("dot: one for a price of two days ago", Row({ prices = { [8171] = World.market(568, 2) } }).mark)
end)

-- What the list says: its lines and fold heads "[...]", a fold's state, and the recipes' names.
local function Outline(list)
    local out = {}
    for i, row in ipairs(list) do
        out[i] = row.kind == "entry" and row.text or "[" .. row.text .. "]"
            .. (row.toggle and " " .. row.toggle or "")
    end
    return table.concat(out, "\n")
end
local function HisPrices(minLeave, extra)
    local o = { minLeave = minLeave, prices = { [4304] = World.market(504), [8153] = World.market(187),
        [8171] = World.market(684), [8150] = World.market(290), [8172] = World.market(1750) } }
    for key, value in pairs(extra or {}) do o[key] = value end
    return o
end

T.section("list: Min profit filters", function()
    local list, first = V.List(World.state(HisPrices(10000)), {}, {})
    T.eq("filter: 1g, his prices: nothing, and what is the most", Outline(list),
        "[Nothing leaves 1g at today's prices. The most is 11s 99c: Wild Leather Leggings.]")
    T.check("filter: a grey line, no recipe", list[1].kind == "line" and list[1].note == "none"
        and Color(list[1].color) == GREY and not list[1].onClick and first == nil)
    list, first = V.List(World.state(HisPrices(1000)), {}, {})
    T.eq("filter: 10s: what leaves it, and nothing else", Outline(list), "Wild Leather Leggings")
    T.eq("filter: 10s, green", first .. " " .. Color(list[1].cells[3].color), LEGGINGS .. " " .. GREEN)
    T.eq("filter: to the copper", Outline(V.List(World.state(HisPrices(1199)), {}, {})), "Wild Leather Leggings")
    T.eq("filter: a copper more", V.List(World.state(HisPrices(1200)), {}, {})[1].note, "none")
    T.eq("filter: none asked", Outline(V.List(World.state(HisPrices(0)), {}, {})), "Wild Leather Leggings\nWild Leather Vest")

    local state = World.state(HisPrices(10000))
    state.head.loading = 2
    T.eq("filter: no line while loading", #V.List(state, {}, {}), 0)

    local dear = HisPrices(0, { judge = { LEGGINGS } })
    dear.prices[4304] = World.market(5000)
    T.eq("filter: all lose: no most", Outline(V.List(World.state(dear), {}, {})), "[Nothing earns at today's prices.]")
    dear.mode = "auction"
    T.eq("filter: nor at auction", Outline(V.List(World.state(dear), {}, {})), "[Nothing earns at today's prices, even if it sells.]")

    local auction = HisPrices(10000, { mode = "auction", sales = { [8212] = World.market(12000) } })
    T.eq("filter: at auction", Outline(V.List(World.state(auction), {}, {})),
        "[Nothing leaves 1g at today's prices, even if it sells. The most is 11s 99c: Wild Leather Leggings.]")
    auction.sales[8212] = World.market(30000)
    T.eq("filter: what a sale would leave counts", Outline(V.List(World.state(auction), {}, {})), "Wild Leather Leggings")
end)

T.section("list: no price, and prices of his own", function()
    local many = { { "E1", 2000, 10 }, { "E2", 1500, 20 }, { "C", -500, 100 }, { "N", 5, 100, nil, { group = "never" } } }
    for i, kind in ipairs({ "noPrice", "loading", "noVendor", "old" }) do
        many[#many + 1] = { "U" .. i, nil, nil, nil, { reason = { kind = kind, itemId = 7, days = 5 } } }
    end
    local state, clicks = HandState("vendor", many), {}
    state.head.scan.now = os.time({ year = 2026, month = 12, day = 21, hour = 12 })
    local list = V.List(state, {}, { onFold = function(name) clicks[#clicks + 1] = name end })
    T.eq("no price: one line", Outline(list), "E1\nE2\n[4 without a price] closed")
    list[3].onClick()
    list = V.List(state, {}, { folds = { unjudged = true } })
    T.eq("no price: opened", Outline(list), "E1\nE2\n[4 without a price] open\nU1\nU2\nU3\nU4")
    T.eq("no price: no figure, never a 0", ListText({ list[4], list[5] }), "U1: - / - / -\nU2: - / - / -")
    T.eq("no price: the reason", TipText(list[4].tooltip),
        "no price for Item 7: scan the auction house, or open the merchant that sells it")
    T.eq("no price: loading is not a missing price", TipText(list[5].tooltip), "loading")
    T.eq("no price: sells to nobody", TipText(list[6].tooltip), "sells to no vendor")
    T.eq("no price: an old price", TipText(list[7].tooltip), "price of Item 7 is 5 days old: scan the auction house")
    local only, first = V.List(HandState("vendor", { { "U" } }), {}, {})
    T.check("no price: nothing judged, no line of Min profit", Outline(only) == "[1 without a price] closed" and first == nil)

    state = World.state(HisPrices(10000))
    state.head.yoursCount, state.head.yours = 1, { 4304 }
    list = V.List(state, {}, { onClearPrices = function(ids) clicks[#clicks + 1] = "clear " .. table.concat(ids, ",") end })
    T.eq("his own price is named, also with no recipe left", list[2].text .. " [" .. list[2].action.text .. "]",
        "1 price of your own counts [Clear]")
    list[2].action.onClick()
    T.eq("clicks", table.concat(clicks, " "), "unjudged clear 4304")
    state.head.yoursCount = 3
    T.eq("several", V.List(state, {}, {})[2].text, "3 prices of your own count")
end)

-- Recipes not learned ----------------------------------------------------------------

local PATTERN = 7449
local AT_AUCTION = { type = "drop", itemId = PATTERN }
local function Auction() return 12000, "Auctionator", 0 end
local function LearnNames(itemId) return itemId == PATTERN and "Pattern: Leggings" or nil end
-- One of the world's recipes as it is while he has not learned it.
local function NotLearned(recipe, toLearn)
    local copy = {}
    for key, value in pairs(recipe) do copy[key] = value end
    copy.toLearn = toLearn
    return copy
end
local function GreyLeggings(answers)
    answers = answers or { auction = Auction }
    return NotLearned(World.LEGGINGS, World.toLearn(AT_AUCTION, answers))
end
local function GreyHide(profKey)
    return NotLearned(World.HIDE, World.toLearn({ type = "trainer", trainingCost = 18000 }, { profKey = profKey }))
end
local function LearnUi(over)
    local ui = { profession = "Leatherworking", skill = 275, patternName = LearnNames }
    for key, value in pairs(over or {}) do ui[key] = value end
    return ui
end
local function HoverText(row)
    return TipText(type(row.tooltip) == "function" and row.tooltip() or row.tooltip)
end
local function LearnText(panel)
    local out = {}
    for i, line in ipairs(panel.learn or {}) do
        out[i] = line.text .. (line.itemId and " <" .. line.itemId .. ">" or "") .. (line.loading and " loading" or "")
    end
    return table.concat(out, " | ")
end
local UNLEARNED = "0.55 0.55 0.55"

T.section("not learned: the list", function()
    local grey = GreyLeggings()
    local state = World.state({ recipes = { grey } })
    local list = V.List(state, {}, LearnUi())
    local known = V.List(World.state(), {}, LearnUi())
    T.eq("grey: the same figures, in the same place", ListText(list), ListText(known))
    T.eq("grey: the name, and only its own", Color(list[1].color) .. ", " .. Color(list[2].color), UNLEARNED .. ", none")
    T.eq("grey: the figures keep their colour", Color(list[1].cells[3].color), GREEN)
    T.check("grey: no dot for it", not list[1].mark)
    T.eq("grey: how to get it is not worked out for a row drawn", grey.toLearn.asked, 0)
    T.eq("grey: the tooltip", HoverText(list[1]),
        "Not learned; Pattern: Leggings, 1g 20s at the auction house (Auctionator, today).")
    T.eq("grey: asked at the hover", grey.toLearn.asked, 1)

    -- A learned one's row has no field more than before.
    local fields = {}
    for key in pairs(known[1]) do fields[#fields + 1] = key end
    table.sort(fields)
    T.eq("learned: the fields of its row", table.concat(fields, " "), "cells itemId kind onClick recipeId selected text")
    T.eq("learned: a table for a tooltip, when there is one",
        type(V.List(World.state({ prices = { [8171] = World.market(568, 2) } }), {}, LearnUi())[1].tooltip), "table")

    T.eq("grey: found by its name", Outline(V.List(state, {}, LearnUi({ search = "leggings" }))), "Wild Leather Leggings")
    T.eq("grey: may be what leaves most", Outline(V.List(World.state(HisPrices(10000, { recipes = { grey } })), {}, LearnUi())),
        "[Nothing leaves 1g at today's prices. The most is 11s 99c: Wild Leather Leggings.]")
    local dear = World.state({ recipes = { grey }, prices = { [8153] = false } })
    list = V.List(dear, {}, LearnUi({ folds = { unjudged = true } }))
    T.eq("grey: in the fold too", Outline(list) .. " " .. Color(list[2].color),
        "[2 without a price] open\nWild Leather Leggings\nWild Leather Vest " .. UNLEARNED)
    T.eq("grey: what is missing after how to get it", HoverText(list[2]),
        "Not learned; Pattern: Leggings, 1g 20s at the auction house (Auctionator, today).; "
        .. "no price for Wildvine: scan the auction house, or open the merchant that sells it")
end)

T.section("not learned: a price addon that fails", function()
    local broken = GreyLeggings({ auction = function() error("addon broke") end })
    local state, rows, ctx = World.state({ recipes = { broken } })
    local list = V.List(state, {}, LearnUi())
    debugLines = {}
    T.eq("fails: the row and its tooltip", HoverText(list[1]), "Not learned")
    T.check("fails: a debug line", #debugLines == 1 and debugLines[1]:find("addon broke", 1, true), debugLines[1])
    local panel = V.Panel(state, rows[LEGGINGS], PanelUi(ctx, LearnUi()))
    T.eq("fails: the panel without the block", Color(panel.nameColor) .. " " .. tostring(panel.learn) .. " " .. ButtonText(panel),
        UNLEARNED .. " nil Add 50 to Shopping on add")
end)

T.section("not learned: the lines of the list", function()
    local function Lines(over, ui, world)
        local state = World.state(world)
        for key, value in pairs(over) do
            if key == "unlearned" or key == "yoursCount" then state.head[key] = value else state[key] = value end
        end
        return Outline(V.List(state, {}, LearnUi(ui))), state
    end
    local LOOKING, BOTH = "[Looking at recipes you have not learned ...]", "Wild Leather Leggings\nWild Leather Vest"
    local counts = { listed = 90, taken = 10, unproven = 77, notInData = 3, currency = 0, specialization = 0 }
    T.eq("pending: said at the end", Lines({ pending = true, grey = "none", unlearned = counts, yoursCount = 1 }),
        BOTH .. "\n[1 price of your own counts]\n" .. LOOKING)
    T.eq("pending: old ones stand: nothing to say", Lines({ pending = true, grey = "old", unlearned = counts }), BOTH)
    T.eq("pending: not yet that nothing leaves it", Lines({ pending = true, grey = "none" }, nil, HisPrices(10000)), LOOKING)
    T.eq("pending: nor with old ones", Lines({ pending = true, grey = "old" }, nil, HisPrices(10000)), "")
    T.eq("pending: nor that nothing is found", Lines({ pending = true, grey = "none" }, { search = "xyz" }), LOOKING)
    T.eq("done: not found", Lines({ grey = "now", unlearned = counts }, { search = "xyz" }), "[No recipe has this in its name.]")
    T.eq("switched off: not found", Lines({ grey = "none" }, { search = "xyz" }), "[No recipe you know has this in its name.]")
    local text, state = Lines({ grey = "now", unlearned = counts })
    T.eq("left out: at the very end", text, BOTH .. "\n[77 recipes left out: not confirmed on WoW Forever.]")
    local list = V.List(state, {}, LearnUi())
    T.eq("left out: its tooltip", HoverText(list[3]), "They appear once a trainer offers them, their pattern is seen at the "
        .. "auction house, or the recipe data confirms them.")
    T.eq("left out: the notes' names", list[3].note, "leftOut")
    T.eq("left out: not in a search", Lines({ grey = "now", unlearned = counts }, { search = "vest" }), "Wild Leather Vest")
    counts.unproven = 1
    T.eq("left out: one", Lines({ grey = "now", unlearned = counts }), BOTH
        .. "\n[1 recipe left out: not confirmed on WoW Forever.]")
    counts.unproven = 0
    T.eq("left out: none", Lines({ grey = "now", unlearned = counts }), BOTH)

    local pending = OkState({ Unjudged("A") })
    T.eq("no recipe can be judged", V.StateRows(pending, "Leatherworking")[1].text, "No recipe can be judged.")
    pending.pending = true
    T.eq("... not said while some are to come", V.StateRows(pending, "Leatherworking"), nil)
end)

T.section("not learned: there for the order alone", function()
    local state, rows, ctx = World.state({ recipes = { GreyLeggings() } })
    rows[LEGGINGS].orderOnly = true
    T.eq("order only: not in the list", Outline(V.List(state, {}, LearnUi())), "Wild Leather Vest")
    T.eq("order only: nor found", Outline(V.List(state, {}, LearnUi({ search = "leggings" }))),
        "[No recipe you know has this in its name.]")
    T.check("order only: the list has no place for it", not V.Listed(rows[LEGGINGS]) and V.Listed(rows[VEST]))
    local panel = V.Panel(state, rows[LEGGINGS], PanelUi(ctx, LearnUi({ order = OrderOf({}, { rows[LEGGINGS], 50 }) })))
    T.eq("order only: the panel has it", ButtonText(panel) .. ", " .. LearnText(panel), "In Shopping off nil, "
        .. "Pattern: Leggings, 1g 20s at the auction house (Auctionator, today). Paid back after 3 crafts. <7449> | Or: Pattern: Leggings is a drop. <7449>")
    rows[LEGGINGS].orderOnly = nil   -- (the check of every world at the end reads it too)
end)

-- A state whose leggings and vest the player may have hidden, as Profit:TabState gives it.
local function Hiding(ids, shown, toLearn, overrides)
    local state, rows, ctx = World.state(overrides)
    local hidden = { ids = {}, shown = shown == true, toLearn = toLearn or 0, list = {} }
    for _, id in ipairs(ids) do
        hidden.ids[id] = true
        if not shown then hidden.list[#hidden.list + 1] = id end
    end
    hidden.count, hidden.away = #ids + hidden.toLearn, #hidden.list
    state.hidden = hidden
    return state, rows, ctx
end

T.section("hidden: the list", function()
    local state, rows = Hiding({ LEGGINGS })
    local list, first = V.List(state, {}, {})
    T.eq("away: not there", Outline(list) .. " " .. first, "Wild Leather Vest " .. VEST)
    T.check("away: the list has no place for it", not V.Listed(rows[LEGGINGS], state) and V.Listed(rows[VEST], state))
    state = Hiding({ LEGGINGS }, true)
    list = V.List(state, {}, {})
    T.eq("shown: the figures and the place it always had", ListText(list), ListText(V.List(World.state(), {}, {})))
    T.check("shown: the whole row is faded, only its own", list[1].alpha and list[1].alpha < 1 and not list[2].alpha,
        tostring(list[1].alpha) .. " " .. tostring(list[2].alpha))
    T.check("shown: a place in the list", V.Listed(rows[LEGGINGS], state))
    T.eq("none hidden: no field more", tostring(V.List(Hiding({}), {}, {})[1].alpha), "nil")

    T.eq("away: it does not leave the most either",
        Outline(V.List(Hiding({ LEGGINGS }, false, 0, HisPrices(10000)), {}, {})):find("Leggings", 1, true), nil)
    T.eq("away: nor is it without a price",
        Outline(V.List(Hiding({ LEGGINGS }, false, 0, { prices = { [8153] = false } }), {}, {})),
        "[1 without a price] closed")
end)

T.section("hidden: every recipe", function()
    local state = Hiding({ LEGGINGS, VEST })
    local list, first = V.List(state, {}, {})
    T.eq("no row", #list .. " " .. tostring(first), "0 nil")
    T.eq("what is said instead", V.StateRows(state, "Leatherworking")[1].text, "Every recipe here is hidden.")
    state.pending = true
    T.eq("not while some are to come", V.StateRows(state, "Leatherworking"), nil)
    state = Hiding({ LEGGINGS }, false, 0, { prices = { [8153] = false } })
    T.eq("one is left that cannot be judged", V.StateRows(state, "Leatherworking")[1].text, "No recipe can be judged.")
end)

T.section("hidden: a search", function()
    local function Found(text, ids, shown) return Outline(V.List(Hiding(ids, shown), {}, { search = text })) end
    T.eq("says there is one", Found("leggings", { LEGGINGS }), "[1 hidden recipe has this in its name.]")
    T.eq("beside what it found", Found("wild", { LEGGINGS }), "Wild Leather Vest\n[1 hidden recipe has this in its name.]")
    T.eq("two", Found("wild", { LEGGINGS, VEST }), "[2 hidden recipes have this in their name.]")
    T.eq("none of them", Found("xyz", { LEGGINGS }), "[No recipe you know has this in its name.]")
    T.eq("not without a search", Found(" ", { LEGGINGS }), "Wild Leather Vest")
    T.eq("shown: found like any other", Found("leggings", { LEGGINGS }, true), "Wild Leather Leggings")
end)

T.section("hidden: not learned while those are switched off", function()
    local BOTH = "Wild Leather Leggings\nWild Leather Vest"
    T.eq("two", Outline(V.List(Hiding({}, true, 2), {}, {})),
        BOTH .. "\n[2 hidden recipes are not learned: switch on Unlearned to see them.]")
    T.eq("one", Outline(V.List(Hiding({}, true, 1), {}, {})),
        BOTH .. "\n[1 hidden recipe is not learned: switch on Unlearned to see it.]")
    T.eq("not while they are away", Outline(V.List(Hiding({}, false, 2), {}, {})), BOTH)
    T.eq("not in a search", Outline(V.List(Hiding({}, true, 2), {}, { search = "vest" })), "Wild Leather Vest")
end)

T.section("hidden: the buttons", function()
    local function Hide(ids, shown)
        local state, rows, ctx = Hiding(ids, shown)
        return V.Panel(state, rows[LEGGINGS], PanelUi(ctx)).hide
    end
    local hide = Hide({})
    T.eq("Hide", hide.text .. " " .. tostring(hide.hidden) .. ": " .. TipText(hide.tooltip),
        "Hide false: Take this recipe off the list. It is not worked out again until you press Show hidden.")
    hide = Hide({ LEGGINGS }, true)
    T.eq("Unhide", hide.text .. " " .. tostring(hide.hidden) .. ": " .. TipText(hide.tooltip),
        "Unhide true: Put this recipe back into the list for good.")

    T.eq("Show hidden: none, no button", V.HiddenButton(Hiding({})), nil)
    T.eq("Show hidden: no state, no button", V.HiddenButton({ kind = "noBook" }), nil)
    local function Button(...)
        local b = V.HiddenButton(Hiding(...))
        return tostring(b.on) .. " " .. b.tooltip
    end
    T.eq("Show hidden: one", Button({ VEST }), "false 1 recipe hidden.")
    T.eq("Show hidden: more, on", Button({ LEGGINGS, VEST }, true, 1), "true 3 recipes hidden.")
end)

T.section("not learned: a maker", function()
    local function Notes(panel) return TipText({ unpack(panel.tooltip, 2) }) end
    local function Both(overrides, over)
        overrides.recipes = overrides.recipes or { GreyHide() }
        local state, rows, ctx = World.state(overrides)
        local list = V.List(state, {}, LearnUi({ folds = { unjudged = true } }))
        local panel = V.Panel(state, rows[LEGGINGS], PanelUi(ctx, LearnUi(over)))
        local row = RowOf(list, "Wild Leather Leggings")
        return row and HoverText(row) .. (row.mark and " !" or ""), Notes(panel), panel
    end
    local READY = "Learn Cured Thick Hide first, or buy it ready."
    local LESS = "Learn Cured Thick Hide first: bought ready it leaves less than your Min profit."
    local list, notes, panel = Both({})
    T.eq("maker: in the list, with the dot", list, READY .. " !")
    T.eq("maker: in the panel", notes .. " / " .. panel.note, READY .. " / " .. READY)
    T.eq("maker: the recipe's own name is as ever", panel.nameColor, nil)
    T.eq("maker: how to get it", LearnText(panel), "Cured Thick Hide: Taught by any Leatherworking trainer, 1g 80s.")
    local _, _, tailor = Both({ recipes = { GreyHide("tailoring") } })
    T.eq("maker: of another profession", LearnText(tailor), "Cured Thick Hide: Taught by any Tailoring trainer, 1g 80s.")

    list, notes, panel = Both({}, { ways = { [8172] = "buy" } })
    T.eq("maker: the hide bought: no word of it", tostring(notes) .. "/" .. tostring(panel.learn), "/nil")
    list, notes = Both(HisPrices(1000))
    T.eq("maker: ready-made it leaves less", list .. " / " .. notes, LESS .. " ! / " .. LESS)
    -- (Above its max price, 12s 19c, which shares what is to spare among all reagents: 33s 29c are left.)
    list, notes = Both({ prices = { [8172] = World.market(1300) } })
    T.eq("maker: above its max, and it leaves enough", list .. " / " .. notes, READY .. " ! / " .. READY)
    list, notes = Both({ prices = { [8172] = false } })
    T.eq("maker: no price ready-made: nothing is claimed", list .. " / " .. notes, "Learn Cured Thick Hide first. ! / "
        .. "Learn Cured Thick Hide first.")
    list, notes = Both({ prices = { [8153] = false } })
    T.eq("maker: after a missing price, no dot there", list, "no price for Wildvine: scan the auction house, or open the "
        .. "merchant that sells it; Learn Cured Thick Hide first.")
    T.eq("maker: ... in the panel", notes, "no price for Wildvine: scan the auction house, or open the merchant that sells it; "
        .. "Learn Cured Thick Hide first.")
    list = Both({ prices = { [8171] = World.market(568, 2) } })
    T.check("maker: before the day of a price", list:find("^Learn Cured Thick Hide first, or buy it ready%.; price of"), list)
    _, notes, panel = Both({ minLeave = 10000 }, { found = true, n = 1 })
    T.eq("maker: found by name, under Min profit", panel.note, LESS)

    -- (The recipe too: its own ways first.)
    _, _, panel = Both({ recipes = { GreyHide(), GreyLeggings() } })
    T.eq("maker and recipe", LearnText(panel), "Pattern: Leggings, 1g 20s at the auction house (Auctionator, today). Paid back "
        .. "after 3 crafts. <7449> | Or: Pattern: Leggings is a drop. <7449> | Cured Thick Hide: Taught by any Leatherworking trainer, 1g 80s.")

    -- A maker of a material: the glue goes into the hide.
    local glued = World.recipe(10482, 8172, 1, { { 8171, 1 }, { 60, 1 } }, { name = "Cured Thick Hide" })
    local function Glue(price)
        return { recipes = { glued, World.recipe(61, 60, 1, { { 8150, 1 } }, { name = "Hide Glue",
            toLearn = World.toLearn({ type = "trainer" }) }) }, prices = { [60] = World.market(price) } }
    end
    list, notes, panel = Both(Glue(300))
    T.eq("maker of a material: the tab offers no buying there", list .. " / " .. notes, "Learn Hide Glue first. ! / Learn Hide Glue first.")
    T.eq("maker of a material: how to get it", LearnText(panel), "Hide Glue: Taught by any Leatherworking trainer, fee not known.")
end)

T.section("not learned: the chosen recipe", function()
    local grey = GreyLeggings({ auction = Auction, skill = 290 })
    local state, rows, ctx = World.state({ recipes = { grey } })
    local ui = PanelUi(ctx, LearnUi({ ways = { [8172] = "buy" }, n = 7 }))
    local panel = V.Panel(state, rows[LEGGINGS], ui)
    T.eq("chosen: grey", Color(panel.nameColor), UNLEARNED)
    T.eq("chosen: how to get it", LearnText(panel), "Pattern: Leggings, 1g 20s at the auction house (Auctionator, today). Paid "
        .. "back after 4 crafts. <7449> | Or: Pattern: Leggings is a drop. <7449> | Needs Leatherworking 290 (you have 275).")
    ui.patternName = function() end
    T.eq("chosen: the pattern's name still to come", LearnText(V.Panel(state, rows[LEGGINGS], ui)):match("^[^|]+"),
        "The pattern, 1g 20s at the auction house (Auctionator, today). Paid back after 4 crafts. <7449> loading ")
    local owned = GreyLeggings({ location = function() return { type = "bags" } end })
    local state2, rows2, ctx2 = World.state({ recipes = { owned } })
    T.eq("chosen: a line without the name waits for none", (LearnText(V.Panel(state2, rows2[LEGGINGS], PanelUi(ctx2,
        LearnUi({ patternName = function() end })))):match("^[^|]+")),
        "The pattern is in your bags: use it to learn the recipe. <7449> ")

    -- He learns it with the tab open: only what says so goes.
    state, rows, ctx = World.state()
    local learned = V.Panel(state, rows[LEGGINGS], PanelUi(ctx, LearnUi({ ways = { [8172] = "buy" }, n = 7 })))
    T.eq("learned: nothing left of it", tostring(learned.nameColor) .. " " .. tostring(learned.learn) .. " "
        .. tostring(learned.note), "nil nil nil")
    T.eq("learned: number, ways, table, sums and button stay", learned.n .. TableText(learned.rows) .. BoxText(learned.cost)
        .. ButtonText(learned), panel.n .. TableText(panel.rows) .. BoxText(panel.cost) .. ButtonText(panel))

    state, rows, ctx = World.state({ recipes = { grey }, prices = { [8153] = false } })
    T.check("chosen: no figures, no payback", not LearnText(V.Panel(state, rows[LEGGINGS],
        PanelUi(ctx, LearnUi()))):find("Paid back", 1, true))
end)

T.section("not learned: paid back by the profit the panel shows", function()
    local grey = GreyLeggings()
    local function Panel(prices, over)
        local state, rows, ctx = World.state({ recipes = { grey }, prices = prices, minLeave = 0 })
        if over and over.order then over.order = OrderOf(over.order, { rows[LEGGINGS], 50 }) end
        return V.Panel(state, rows[LEGGINGS], PanelUi(ctx, LearnUi(over)))
    end
    local function Payback(panel) return (LearnText(panel):match("Paid back after (%d+)")) end
    local dear = { [8172] = World.market(1300) }
    for _, n in ipairs({ 1, 7, 50 }) do
        T.eq("payback: the hide made, " .. n, Payback(Panel(dear, { n = n, ways = { [8172] = "make" } })), "3")   -- 42s 35c
        T.eq("payback: the hide bought, " .. n, Payback(Panel(dear, { n = n, ways = { [8172] = "buy" } })), "4")   -- 33s 29c
    end
    T.eq("payback: the order's ways", Payback(Panel(dear, { order = { [8172] = "buy" } })), "4")
    local loses = Panel({ [8172] = World.market(4000) }, { n = 1, order = { [8172] = "buy" } })
    T.check("payback: none where the ways shown lose money", loses.sum.profit < 0 and Payback(loses) == nil, loses.sum.profit)
end)

T.section("not learned: the note on a maker is what buying it ready shows, in random worlds", function()
    math.randomseed(20261224)
    local seen, bad = { ready = 0, less = 0, open = 0, overMax = 0 }, { list = 0, wrong = 0 }
    for _ = 1, 1500 do
        local hide = GreyHide()
        hide.qmin = math.random(1, 3)
        hide.qmax = hide.qmin
        local function Price(low, high) return World.market(math.random(low, high)) end
        local state, rows, ctx = World.state({ recipes = { hide }, minLeave = math.random(0, 4) * 1000,
            stock = math.random(2) == 1 and {} or nil, prices = { [4304] = Price(200, 500), [8171] = Price(200, 900),
                [8150] = math.random(3) == 1 and World.fixed(200) or Price(100, 400),
                [8172] = math.random(8) > 1 and (math.random(4) == 1 and World.fixed(1500) or Price(500, 4000)) } })
        local row, listed = rows[LEGGINGS], nil
        for _, desc in ipairs(V.List(state, {}, LearnUi({ search = "leggings" }))) do
            if desc.recipeId == LEGGINGS then listed = HoverText(desc) or "" end
        end
        local function PanelWith(way, n)
            return V.Panel(state, row, PanelUi(ctx, LearnUi({ ways = { [8172] = way }, n = n, found = not V.Listed(row) })))
        end
        local panel = PanelWith(nil, 1)
        local text = TipText(panel.tooltip):match("Learn Cured Thick Hide first[^;]*")
        if text ~= listed:match("Learn Cured Thick Hide first[^;]*") then bad.list = bad.list + 1 end
        if text then
            local switched = PanelWith("buy", 6)
            local offered = switched.ways[8172] == "buy" and switched.sum.profit
            local want
            if not offered then
                want, seen.open = "Learn Cured Thick Hide first.", seen.open + 1
            elseif switched.sum.profit >= 6 * state.head.minLeave then
                want, seen.ready = "Learn Cured Thick Hide first, or buy it ready.", seen.ready + 1
                local node = panel.plan.nodes[3]
                if node.max and ctx.price(8172).price > node.max then seen.overMax = seen.overMax + 1 end
            else
                want = "Learn Cured Thick Hide first: bought ready it leaves less than your Min profit."
                seen.less = seen.less + 1
            end
            if text ~= want then bad.wrong = bad.wrong + 1 end
        end
    end
    T.eq("random: the note is what the panel shows with the hide bought", bad.wrong, 0)
    T.eq("random: the list says the same", bad.list, 0)
    T.check("random: enough of each", seen.ready > 100 and seen.less > 100 and seen.open > 50 and seen.overMax > 30,
        seen.ready .. " " .. seen.less .. " " .. seen.open .. " " .. seen.overMax)
end)

-- (Rows of the result before: their recipe is the one of now, their choices hold the old one.)
T.section("not learned: a maker learned since the row was judged", function()
    local state = World.state({ recipes = { GreyHide() } })
    local recipes = {}
    for id, recipe in pairs(state.result.recipes) do recipes[id] = recipe end
    recipes[World.HIDE.id] = World.HIDE
    state.result.recipes = recipes
    T.eq("learned since: no note", V.List(state, {}, LearnUi())[1].tooltip, nil)
end)

T.section("scan time", function()
    local now = os.time({ year = 2026, month = 12, day = 22, hour = 1, min = 30 })
    local scan = os.time({ year = 2026, month = 12, day = 21, hour = 23, min = 50 })
    local cases = {
        { "noted", { time = scan, now = now, age = 0 }, "21 Dec 23:50" },
        { "noted, no age told", { time = scan, now = now }, "21 Dec 23:50" },
        { "noted before the prices' day", { time = scan - 5 * 86400, now = now, age = 2 }, "20 Dec" },
        { "never noted", { now = now, age = 1 }, "21 Dec" },
        { "TSM alone", { now = now, tsm = true }, "TSM" },
        { "TSM alone, an older scan noted", { time = scan, now = now, tsm = true }, "TSM" },
        { "no prices", { now = now }, "no scan" },
        { "nothing", nil, "no scan" },
        { "over New Year", { now = os.time({ year = 2027, month = 1, day = 1, hour = 12 }), age = 1 }, "31 Dec" },
    }
    for _, c in ipairs(cases) do T.eq("scan: " .. c[1], V.ScanText(c[2]), c[3]) end
    T.eq("day: today", V.DayText(now, 0), "22 Dec")
end)

local MADE_TABLE = table.concat({
    "Thick Leather: 103 | 697 | 3s 50c | 5s 4c",
    "Wildvine: 0 | 100 | 28c | 40c",
    "Cured Thick Hide {Buy|MAKE}: 0 | make 100 | 9s 90c(make 8s 47c) | 12s 19c",
    "  Thick Hide: 0 | 100 | 5s 68c | 8s 17c",
    "  Deeprock Salt: 18 | 82 | 2s 79c | 4s 1c" }, "\n")

T.section("panel: 50 leggings", function()
    local panel, ui = PanelOf(nil, LEGGINGS)
    T.eq("panel: the sums", BoxText(panel.cost), "Vendor pays 57g 92s 50c; Reagents 36g 75s (to buy 32g 64s 28c); "
        .. "Profit 21g 17s 50c (at max prices 5g 2s 50c)")
    T.eq("panel: the reagents", TableText(panel.rows), MADE_TABLE)
    T.eq("panel: the button", ButtonText(panel), "Add 50 to Shopping on add")
    T.check("panel: name, icon, number, step, nothing to know", panel.name == "Wild Leather Leggings"
        and panel.icon == "icon8212" and panel.n == 50 and panel.step == 1 and panel.note == nil and #panel.tooltip == 1)
    local boxes = panel.cost.boxes
    T.eq("panel: colours of the sums", Color(boxes[1].amountColor) .. ", " .. Color(boxes[2].amountColor) .. ", "
        .. Color(boxes[3].amountColor), GREEN .. ", " .. WHITE .. ", " .. GREEN)
    T.check("panel: boxes for the widget", boxes[1].key == "sale" and boxes[2].key == "cost" and boxes[3].key == "profit"
        and boxes[3].strong and table.concat(panel.cost.operators) == "-=" and #panel.cost.footnotes == 0)
    local titles = {}
    for i, title in ipairs(panel.titles) do titles[i] = title.text .. (title.sub and "/" .. title.sub or "") end
    T.eq("panel: titles", table.concat(titles, " ") .. " " .. panel.titlesSorted,
        "Reagent Have Buy Price/no scan Max price/each max")
    T.check("panel: gold max, white price, icons", Color(panel.rows[1].colColors[4]) == GOLD and panel.rows[1].goldCol == 4
        and Color(panel.rows[1].colColors[3]) == WHITE and panel.rows[1].icon == "icon4304")
    panel.rows[3].switch.onWay("buy")
    T.eq("panel: the switch", ui.clicks[1], "8172 buy")
    T.check("panel: what adding takes", panel.plan.id == LEGGINGS and panel.ways[HIDE] == "make" and panel.mode == "vendor")
    T.eq("panel: no own price without an auction house", panel.rows[1].colButtons[3].onClick, nil)

    panel = PanelOf({ minLeave = 5000 }, LEGGINGS)
    T.eq("panel: under Min profit pale", Color(panel.cost.boxes[3].amountColor), PALE)
    panel = PanelOf({ facts = { [8212] = { sell = 5000, bind = 0 } } }, LEGGINGS)
    T.eq("panel: a loss red", panel.cost.boxes[3].amount .. " " .. Color(panel.cost.boxes[3].amountColor), "-11g 75s " .. RED)
end)

T.section("panel: hides bought", function()
    local panel, ui = PanelOf(nil, LEGGINGS, { ways = { [HIDE] = "buy" } })
    T.eq("bought: the reagents", TableText(panel.rows), table.concat({
        "Thick Leather: 103 | 697 | 3s 50c | 5s 4c",
        "Wildvine: 0 | 100 | 28c | 40c",
        "Cured Thick Hide {BUY|Make}: 0 | 100 | 9s 90c(make 8s 47c) | 12s 19c" }, "\n"))
    T.eq("bought: the sums", BoxText(panel.cost), "Vendor pays 57g 92s 50c; Reagents 38g 18s (to buy 34g 57s 50c); "
        .. "Profit 19g 74s 50c (at max prices 5g 1s 50c)")
    panel.rows[3].switch.onWay("make")
    T.eq("bought: the switch goes back", ui.clicks[1], "8172 make")
end)

T.section("what making one costs stands under what one costs ready-made", function()
    local GREEN_CODE, now = "|cff66ff66", os.time({ year = 2026, month = 12, day = 22, hour = 12 })
    local function Hide(o, over)
        over = over or {}
        over.n = 1
        return RowOf(PanelOf(o, LEGGINGS, over).rows, "Cured Thick Hide")
    end
    local function Prices(ready, raw, days)
        return { prices = { [HIDE] = ready and World.market(ready, days), [8171] = World.market(raw), [8150] = World.market(250) } }
    end
    -- the owner's prices of 2026-12-22: 14s 83c against 6s 19c + 2s 50c
    local row = Hide(Prices(1483, 619))
    T.eq("made: the parts added up, green when cheaper", row.cols[3] .. " " .. row.colSubs[3],
        "14s 83c " .. GREEN_CODE .. "make 8s 69c|r")
    T.eq("made: what goes into it", TipText(row.colButtons[3].tooltip),
        "Auctionator; Make one: 8s 69c; 1 x Thick Hide: 6s 19c; 1 x Deeprock Salt: 2s 50c")
    T.eq("bought: the same line, so the switch moves nothing", Hide(Prices(1483, 619), { ways = { [HIDE] = "buy" } }).colSubs[3],
        row.colSubs[3])
    T.eq("buying is cheaper: said without colour", Hide(Prices(800, 619)).colSubs[3], "make 8s 69c")
    T.eq("nobody sells it: what making costs", Hide(Prices(false, 619)).cols[3] .. " " .. Hide(Prices(false, 619)).colSubs[3],
        "no price make 8s 69c")
    T.eq("a reagent nobody makes has no such line", RowOf(PanelOf(nil, LEGGINGS).rows, "Wildvine").colSubs[3], nil)

    -- a price of two days ago: the line under it is taken, so the price itself is orange
    local state, rows, ctx = World.state(Prices(1483, 619, 2))
    state.head.scan = { now = now, age = 0 }
    row = RowOf(V.Panel(state, rows[LEGGINGS], PanelUi(ctx, { n = 1 })).rows, "Cured Thick Hide")
    T.check("older: orange, the day in the tooltip", Color(row.colColors[3]) == "1 0.5 0"
        and TipText(row.colButtons[3].tooltip):find("Price from 20 Dec", 1, true) ~= nil, TipText(row.colButtons[3].tooltip))

    -- a maker of three: one costs a third of the craft, rounded up
    local three = { minLeave = 0, judge = { 2001 }, prices = { [1] = World.market(100), [5] = World.market(90) },
        facts = { [101] = { sell = 900, bind = 0 } },
        recipes = { World.recipe(1005, 5, 3, { { 1, 2 } }), World.recipe(2001, 101, 1, { { 5, 3 } }) } }
    row = PanelOf(three, 2001, { n = 1 }).rows[1]
    T.eq("three at a time", row.colSubs[3] .. " " .. TipText(row.colButtons[3].tooltip),
        GREEN_CODE .. "make 67c|r Auctionator; Make one: 67c, 3 at a time from; 2 x Item 1: 2s")
end)

T.section("make or buy, and the prices he can type", function()
    local HOUSE, GREYED, DIM = "eu-pvp Horde", GREY, "0.62 0.52 0.14"
    local function Table(extra, over)
        over = over or {}
        over.n, over.houseKey = 1, over.houseKey == nil and HOUSE or over.houseKey or nil
        return PanelOf(HisPrices(10000, extra), LEGGINGS, over)
    end
    local function Colors(row) return Color(row.colColors[2]) .. ", " .. Color(row.colColors[3]) .. ", " .. Color(row.colColors[4]) end

    local panel, ui = Table()
    T.eq("make: the table", TableText(panel.rows), table.concat({
        "Thick Leather: 103 | 16OK | [5s 4c] | 76c",
        "Wildvine: 0 | 2 | [1s 87c] | 28c",
        "Cured Thick Hide {Buy|MAKE}: 0 | make 2 | [17s 50c](make 9s 74c) | -",
        "  Thick Hide: 0 | 2 | [6s 84c] | 1s 4c",
        "  Deeprock Salt: 18 | 2OK | [2s 90c] | 44c" }, "\n"))
    T.eq("make: nothing to buy, nothing red", Colors(panel.rows[1]), "none, " .. WHITE .. ", " .. GOLD)
    T.eq("make: too dear", Colors(panel.rows[2]), "none, " .. RED .. ", " .. GOLD)
    T.eq("make: what is made is grey, too dear to buy: no max", Colors(panel.rows[3]), GREYED .. ", " .. GREYED .. ", " .. GREYED)
    T.eq("make: worth buying as well: a dim max", Colors(PanelOf(nil, LEGGINGS).rows[3]), GREYED .. ", " .. GREYED .. ", " .. DIM)
    T.eq("make: its material as any reagent", Colors(panel.rows[4]), "none, " .. RED .. ", " .. GOLD)
    for _, row in ipairs(panel.rows) do
        T.check("make: no button in Buy, no dimmed row: " .. row.text, row.colButtons[2] == nil and row.alpha == nil)
    end
    T.eq("switch: its tooltip", TipText(panel.rows[3].switch.tooltip), "Buy it ready, or make it from the reagents listed under it.")
    panel.rows[3].switch.onWay("buy")
    panel.rows[3].colButtons[3].onClick()
    T.eq("clicks: the other way, a price", table.concat(ui.clicks, "; "), "8172 buy; price 8172")
    T.eq("red: why", TipText(panel.rows[2].colButtons[3].tooltip),
        "Auctionator; Above its max price: too dear now.; Click to type your own price")
    T.eq("not red: not said", TipText(panel.rows[1].colButtons[3].tooltip), "Auctionator; Click to type your own price")

    panel = Table(nil, { ways = { [HIDE] = "buy" } })
    T.eq("buy: the table", TableText(panel.rows), table.concat({
        "Thick Leather: 103 | 16OK | [5s 4c] | 76c",
        "Wildvine: 0 | 2 | [1s 87c] | 28c",
        "Cured Thick Hide {BUY|Make}: 0 | 2 | [17s 50c](make 9s 74c) | 1s 48c" }, "\n"))
    T.eq("buy: full gold", Colors(panel.rows[3]), "none, " .. RED .. ", " .. GOLD)

    for _, way in ipairs({ "buy", "make" }) do
        panel = Table({ stock = { [HIDE] = 5 } }, { ways = { [HIDE] = way } })
        T.eq("owned, " .. way .. ": the tick and the switch", panel.rows[3].switch.way .. " "
            .. tostring(panel.rows[3].colChecks[2]) .. " " .. #panel.rows, way .. " true " .. (way == "buy" and 3 or 5))
    end

    -- Thick Leather from two scraps
    local scraps = { recipes = { World.recipe(77, 4304, 1, { { 4303, 2 } }) } }
    local o = HisPrices(10000, scraps)
    o.prices[4303] = World.market(400)
    panel = PanelOf(o, LEGGINGS, { n = 1 })
    T.eq("makeable, bought: a switch, nothing under it", panel.rows[1].text .. SwitchText(panel.rows[1]) .. ", "
        .. panel.rows[2].text, "Thick Leather {BUY|Make}, Wildvine")

    panel = Table(nil, { houseKey = false })
    for _, row in ipairs(panel.rows) do
        T.check("no house key: no box, no click: " .. row.text, next(row.colBoxes) == nil
            and not (row.colButtons[3] and row.colButtons[3].onClick))
    end

    local function Vine(info, extra)
        local world = HisPrices(10000, extra)
        world.prices[8153] = info
        return RowOf(PanelOf(world, LEGGINGS, { n = 1, houseKey = HOUSE }).rows, "Wildvine")
    end
    local vine = Vine(World.fixed(100))
    T.eq("vendor: no box, no click", RowText(vine) .. " " .. tostring(vine.colButtons[3].onClick), "Wildvine: 0 | 2 | 1s | vendor nil")
    vine = Vine(false)
    T.eq("no price: grey in a box, clickable", RowText(vine) .. " " .. Color(vine.colColors[3]) .. " "
        .. type(vine.colButtons[3].onClick), "Wildvine: 0 | 2 | [no price] | - " .. GREY .. " function")
    vine = Vine(World.market(187, 4))
    T.check("too old: in a box", vine.colBoxes[3] == true and vine.cols[3] == "1s 87c")
    vine = Vine(false, { facts = { [8153] = false } })
    T.check("loading: no box", vine.colBoxes[3] == nil and vine.cols[3] == "loading")

    local places, twice = {}, false
    for _, row in ipairs(Table().rows) do
        twice = twice or places[row.place] ~= nil
        places[row.place] = true
    end
    T.check("each row has a place of its own", not twice)

    local function MaxTip(inOrder) return TipText({ V.ReagentColumns(nil, inOrder)[5].tooltip }) end
    T.eq("title: his Min profit", MaxTip(), "The most to pay for one, so that a craft still leaves your Min profit.")
    T.eq("title: the order's", MaxTip(true),
        "The most to pay for one, so that a craft still leaves the Min profit it was added with.")
    T.eq("title: the panel's", panel.titles[5].tooltip[1], MaxTip())
end)

T.section("what is made asks for no price nobody sells at", function()
    -- the owner's walk of 2026-12-22, 18:29: hides made for 8s 69c, ready-made at 14s 83c
    local world = { prices = { [4304] = World.market(510), [8153] = World.market(42), [8171] = World.market(619),
        [8150] = World.market(250), [HIDE] = World.market(1483) } }
    local function Hide(ready, over)
        world.prices[HIDE] = ready and World.market(ready)
        over = over or {}
        over.n = 1
        return PanelOf(world, LEGGINGS, over).rows[3]
    end
    T.eq("dearer than it may cost: no max", RowText(Hide(1483)), "Cured Thick Hide {Buy|MAKE}: 0 | make 2 | 14s 83c(make 8s 69c) | -")
    T.eq("grey, and no figure", Color(Hide(1483).colColors[4]) .. " " .. tostring(Hide(1483).max), GREY .. " nil")
    T.eq("at a price it may cost: the max", Hide(921).cols[4], "9s 21c")
    T.eq("a copper more: none", Hide(922).cols[4], "-")
    T.eq("nobody sells it: none", Hide(false).cols[4], "-")
    T.eq("switched to buying: his choice, so the max shows", RowText(Hide(1483, { ways = { [HIDE] = "buy" } })),
        "Cured Thick Hide {BUY|Make}: 0 | 2 | 14s 83c(make 8s 69c) | 9s 21c")
end)

T.section("made at one place, bought at another: the made one asks for no price either", function()
    -- item 5 is made for 8, and bought from a vendor for 6, too deep to be made there
    local state, byId, ctx = World.state({ minLeave = 108, judge = { 2001 },
        prices = { World.market(1204), World.fixed(138), World.market(1860), World.fixed(18), World.fixed(233),
            World.market(2348), World.market(633), World.market(2106) },
        facts = { [101] = { sell = 37168, bind = 0 } },
        recipes = { World.recipe(1005, 5, 1, { { 4, 1 } }), World.recipe(1006, 6, 2, { { 5, 3 } }),
            World.recipe(1007, 7, 2, { { 4, 1 }, { 6, 2 } }), World.recipe(1008, 8, 2, { { 7, 3 }, { 5, 1 }, { 4, 2 } }),
            World.recipe(2001, 101, 1, { { 8, 3 }, { 3, 3 }, { 4, 3 }, { 2, 3 } }) } })
    local panel = V.Panel(state, byId[2001], { n = 6, ways = {}, priceOf = World.priceNow(ctx),
        recipeOf = V.RecipeReader(state) })
    local seen, under = 0, {}
    for _, line in ipairs(panel.rows) do
        if line.itemId == 5 then seen = seen + 1 end
        if line.max and line.price and line.max < line.price then under[#under + 1] = line.place end
    end
    T.eq("fixture: at both places", seen, 2)
    T.eq("no max under its price", table.concat(under, " "), "")
end)

T.section("a material that is itself made", function()
    -- a coat of 1 hide; the hide of 1 leather; the leather of 2 scraps, all cheaper made
    local o = { recipes = { World.recipe(1, 90, 1, { { 51, 1 } }), World.recipe(2, 51, 1, { { 52, 1 } }),
        World.recipe(3, 52, 1, { { 53, 2 } }) }, judge = { 1 }, stock = {}, facts = { [90] = { sell = 9000, bind = 0 } },
        prices = { [51] = World.market(3000), [52] = World.market(2000), [53] = World.market(500) } }
    local rows = PanelOf(o, 1, { n = 1, houseKey = "eu-pvp Horde" }).rows
    T.eq("three levels, one switch", rows[1].text .. SwitchText(rows[1]) .. ", " .. rows[2].text .. SwitchText(rows[2])
        .. ", " .. rows[3].text .. SwitchText(rows[3]), "Item 51 {Buy|MAKE}, Item 52, Item 53")
    T.eq("made: grey, and its price", rows[2].cols[2] .. " " .. Color(rows[2].colColors[2]) .. " " .. Color(rows[2].colColors[3]),
        "make 1 " .. GREY .. " " .. GREY)
    T.check("made: a dim max", rows[2].max ~= nil and Color(rows[2].colColors[4]) ~= GOLD)
    T.eq("bought: white and gold", Color(rows[3].colColors[3]) .. " " .. Color(rows[3].colColors[4]), WHITE .. " " .. GOLD)
end)

T.section("panel: the order's max prices", function()
    local _, rows = World.state()
    local both = { [HIDE] = "make" }
    -- leggings in the order, vest chosen: the vest's own figures are the lower ones
    local panel = PanelOf(nil, VEST, { n = 20, order = OrderOf(both, { rows[LEGGINGS], 50 }) })
    local leather = RowOf(panel.rows, "Thick Leather")
    T.check("order: the vest's max is its own", leather.cols[4] == "4s 80c" and leather.colButtons[4] == nil, leather.cols[4])
    -- vest in the order, leggings chosen
    panel = PanelOf(nil, LEGGINGS, { order = OrderOf(both, { rows[VEST], 20 }) })
    leather = RowOf(panel.rows, "Thick Leather")
    T.eq("order: the lower max of the vest", leather.cols[4] .. ", " .. TipText(leather.colButtons[4].tooltip),
        "4s 80c, Set by Wild Leather Vest")
    T.eq("order: also of the hide and its materials", RowOf(panel.rows, "Cured Thick Hide").cols[4] .. " "
        .. RowOf(panel.rows, "Thick Hide").cols[4] .. " " .. RowOf(panel.rows, "Deeprock Salt").cols[4], "12s 19c 7s 79c 3s 82c")
    T.eq("order: the sums are this recipe's, at the max prices of the table", BoxText(panel.cost),
        "Vendor pays 57g 92s 50c; Reagents 36g 75s (to buy 32g 64s 28c); Profit 21g 17s 50c (at max prices 7g 53s 50c)")
    -- a recipe's way is its own
    panel = PanelOf(nil, LEGGINGS, { order = OrderOf({ [HIDE] = "buy" }, { rows[VEST], 20 }) })
    T.eq("order: another recipe's way is not this one's", RowOf(panel.rows, "Cured Thick Hide").cols[2] .. " " .. panel.ways[HIDE], "make 100 make")
    panel = PanelOf(nil, LEGGINGS, { ways = { [HIDE] = "make" }, order = OrderOf({ [HIDE] = "buy" }, { rows[VEST], 20 }) })
    T.eq("order: the way chosen here", RowOf(panel.rows, "Cured Thick Hide").cols[2] .. " " .. panel.ways[HIDE], "make 100 make")
    -- in the order, only its ways there count
    panel = PanelOf(nil, LEGGINGS, { ways = { [HIDE] = "make" }, order = OrderOf({ [HIDE] = "buy" }, { rows[LEGGINGS], 50 }) })
    T.eq("order: a recipe in it follows it", RowOf(panel.rows, "Cured Thick Hide").cols[2], "100")
    -- a way chosen for an item this recipe does not use is not handed on
    panel = PanelOf(nil, LEGGINGS, { ways = { [999] = "make" } })
    T.eq("order: no foreign way", panel.ways[999], nil)
    panel = PanelOf(nil, LEGGINGS, { ways = { [4304] = "make" } })
    T.eq("order: no way that is not offered", panel.ways[4304], nil)
end)

T.section("panel: the button", function()
    local _, rows = World.state()
    local both = { [HIDE] = "make" }
    local function Order50(mode, plan) return OrderOf(both, { rows[LEGGINGS], 50, mode, plan }) end
    local panel
    T.eq("button: in the order", ButtonText(PanelOf(nil, LEGGINGS, { order = Order50() })), "In Shopping off nil")
    T.eq("button: another number", ButtonText(PanelOf(nil, LEGGINGS, { n = 30, order = Order50() })), "Set to 30 on count")
    panel = PanelOf(nil, LEGGINGS, { order = Order50("auction") })
    T.eq("button: sold elsewhere when added", ButtonText(panel), "Sell to a vendor on update")
    T.eq("... its hover", TipText(panel.button.tooltip),
        "In Shopping this recipe counts as sold at auction. Press to count it as sold to a vendor, with new max prices.")
    panel = PanelOf({ mode = "auction", sales = { [8212] = World.market(20000) } }, LEGGINGS, { order = Order50() })
    T.eq("button: ... the other way round", ButtonText(panel), "Sell at auction on update")
    local dearer = { prices = { [4304] = World.market(400) } }
    panel = PanelOf(dearer, LEGGINGS, { order = Order50() })
    T.eq("button: new prices are taken in Shopping", ButtonText(panel), "In Shopping off nil")
    T.check("button: the order's max stands still, the plan of now goes along", panel.rows[1].cols[4] == "5s 4c"
        and panel.rows[1].cols[3] == "4s" and panel.plan.nodes[1].max ~= 504, panel.rows[1].cols[4])
    T.eq("button: the number goes first", ButtonText(PanelOf(dearer, LEGGINGS, { n = 30, order = Order50() })), "Set to 30 on count")
    panel = PanelOf({ minLeave = 12000 }, LEGGINGS, { order = Order50() })
    T.eq("button: no new figures to take", ButtonText(panel), "In Shopping off nil")
    T.eq("button: cannot leave it", ButtonText(PanelOf({ minLeave = 12000 }, LEGGINGS)), "Add 50 to Shopping off add")
    T.eq("button: a recipe under Min profit cannot be added", ButtonText(PanelOf({ prices = { [4304] = World.market(900) } }, LEGGINGS)),
        "Add 50 to Shopping off add")
    panel = PanelOf({ prices = { [4304] = World.market(900) } }, LEGGINGS, { order = Order50() })
    T.eq("button: nor its max prices taken anew", ButtonText(panel) .. ", " .. panel.note .. ", " .. panel.rows[1].cols[4],
        "In Shopping off nil, under Min profit at today's prices, 5s 4c")
    T.eq("button: a price missing", ButtonText(PanelOf({ prices = { [8153] = false } }, LEGGINGS)), "Add 50 to Shopping off add")

    -- the game's recipe is another one now
    local old = P.Build(rows[LEGGINGS], World.STOCK)
    old.nodes[1].n, old.nodes[1].max = 18, 111
    panel = PanelOf(nil, LEGGINGS, { order = Order50(nil, old) })
    T.eq("button: a changed recipe", ButtonText(panel) .. ", " .. tostring(panel.note),
        "In Shopping off nil, recipe changed: update it in Shopping")
    T.eq("button: a changed recipe shows the plan of now", TableText(panel.rows), MADE_TABLE)
    panel = PanelOf({ prices = { [8153] = false } }, LEGGINGS, { order = Order50(nil, old) })
    T.eq("button: changed, and a price missing", ButtonText(panel), "In Shopping off nil")
    T.eq("... the price first: without it nothing can be updated", panel.note .. "; " .. panel.tooltip[3][1],
        "no price for Wildvine; recipe changed: update it in Shopping")

    -- finished: its row in Shopping has nothing to update with
    local function Finished(over)
        local order = Order50(nil, old)
        order.picks[1].n, order.picks[1].made = 0, 50
        local made = PanelOf(over, LEGGINGS, { order = order })
        return ButtonText(made) .. ", " .. tostring(made.note)
    end
    T.eq("button: changed and finished", Finished(), "In Shopping off nil, recipe changed: remove it in Shopping to add it again")
    T.eq("... under Min profit: it could not be added again", Finished({ prices = { [4304] = World.market(900) } }),
        "In Shopping off nil, recipe changed")
end)

T.section("panel: a changed recipe that earns only one of the two ways", function()
    -- the leggings listed at 2g, a dear leather: at auction they earn, for a vendor they do not
    local world = { sales = { [8212] = World.market(20000) }, prices = { [4304] = World.market(700) } }
    local function With(mode, saved, more)
        local all = { sales = world.sales, prices = more or world.prices, mode = mode }
        local _, rows = World.state(all)
        local old = P.Build(select(2, World.state())[LEGGINGS], World.STOCK)
        old.nodes[1].n = 18
        return PanelOf(all, LEGGINGS, { order = OrderOf({ [HIDE] = "make" }, { rows[LEGGINGS], 50, saved, old }) })
    end
    local panel = With("auction", "vendor")
    T.eq("in Shopping it counts as sold to a vendor, where it is under Min profit: the way out is here",
        ButtonText(panel) .. ", " .. tostring(panel.note), "Sell at auction on update, recipe changed")
    T.eq("... with the plan of now", panel.plan.nodes[1].n, 16)
    panel = With("vendor", "auction")
    T.eq("the other way round it is there", ButtonText(panel) .. ", " .. panel.tooltip[2][1],
        "In Shopping off nil, recipe changed: update it in Shopping")
    panel = With("auction", "vendor", { [4304] = World.market(400) })
    T.eq("both earn: either", ButtonText(panel) .. ", " .. tostring(panel.note),
        "Sell at auction on update, recipe changed: update it in Shopping")
    panel = With("auction", "vendor", { [4304] = World.market(3000) })
    T.eq("neither: no button that says it helps", ButtonText(panel) .. ", " .. tostring(panel.note),
        "In Shopping off nil, recipe changed")
end)

T.section("panel: the recipe of a made reagent changed", function()
    local _, rows = World.state()
    local order = OrderOf({ [HIDE] = "make" }, { rows[LEGGINGS], 50 })
    local hide = World.recipe(10482, HIDE, 1, { { 8171, 3 }, { 8150, 1 } }, { name = "Cured Thick Hide" })
    local state, now, ctx = World.state({ recipes = { hide }, prices = { [HIDE] = World.market(3000) } })
    local panel = V.Panel(state, now[LEGGINGS], PanelUi(ctx, { order = order, recipeOf = V.RecipeReader(state) }))
    T.eq("maker changed: the button and the note", ButtonText(panel) .. ", " .. tostring(panel.note),
        "In Shopping off nil, recipe changed: update it in Shopping")
    T.eq("maker changed: the plan of now", RowOf(panel.rows, "Thick Hide").cols[2], "300")
    order.picks[1].plan = panel.plan
    panel = V.Panel(state, now[LEGGINGS], PanelUi(ctx, { order = order, recipeOf = V.RecipeReader(state) }))
    T.eq("maker changed: updated", ButtonText(panel) .. ", " .. tostring(panel.note), "In Shopping off nil, nil")

    -- a cooldown noted since: the plan of now buys the hide
    hide.cooldown = true
    state, now, ctx = World.state({ recipes = { hide }, prices = { [HIDE] = World.market(3000) } })
    panel = V.Panel(state, now[LEGGINGS], PanelUi(ctx, { order = order, recipeOf = V.RecipeReader(state) }))
    T.eq("maker on a cooldown, under Min profit without it: the button and the note",
        ButtonText(panel) .. ", " .. tostring(panel.note), "In Shopping off nil, recipe changed")
    T.eq("maker on a cooldown: the plan of now", RowOf(panel.rows, "Cured Thick Hide").cols[2], "100")

    -- the maker's book cannot be read now
    local before, thenRows, thenCtx = World.state()
    order = OrderOf({ [HIDE] = "make" }, { rows[LEGGINGS], 50 })
    local known = V.RecipeReader(before)
    panel = V.Panel(before, thenRows[LEGGINGS], PanelUi(thenCtx, { order = order, recipeOf = function(id)
        if id == 10482 then return false, "Tailoring" end
        return known(id)
    end }))
    T.eq("maker not read: the button and the note", ButtonText(panel) .. ", " .. tostring(panel.note),
        "In Shopping off nil, open Tailoring once to check max prices")
    order.picks[1].n, order.picks[1].made = 0, 50
    local function Finished(recipeOf)
        local made = V.Panel(before, thenRows[LEGGINGS], PanelUi(thenCtx, { n = 10, order = order, recipeOf = recipeOf }))
        return ButtonText(made) .. ", " .. tostring(made.note)
    end
    T.eq("maker not read, finished: the same", Finished(function(id)
        if id == 10482 then return false, "Tailoring" end
        return known(id)
    end), "In Shopping off nil, open Tailoring once to check max prices")
    T.eq("... and that helps", Finished(known), "Set to 10 on count, nil")
    order.picks[1].n, order.picks[1].made = 50, 0
    for _, line in ipairs(panel.tooltip) do
        T.check("maker not read: nothing called a change", not line[1]:find("changed", 1, true), line[1])
    end

    -- ... and the recipe itself changed: that is known, and can be taken over
    local less = World.recipe(LEGGINGS, 8212, 1, { { 4304, 15 }, { 8153, 2 }, { HIDE, 2 } }, { name = "Wild Leather Leggings" })
    local other, otherRows, otherCtx = World.state({ recipes = { less } })
    known = V.RecipeReader(other)
    panel = V.Panel(other, otherRows[LEGGINGS], PanelUi(otherCtx, { order = order, recipeOf = function(id)
        if id == 10482 then return false, "Tailoring" end
        return known(id)
    end }))
    T.eq("maker not read, recipe changed: the button and the note", ButtonText(panel) .. ", " .. tostring(panel.note),
        "In Shopping off nil, recipe changed: update it in Shopping")

    local asked = { kind = "ok", result = { recipes = {} }, unread = function(id) return id == 5 and "Mining" or nil end }
    local found, owner = V.RecipeReader(asked)(5)
    T.eq("recipes: one of a book not read", tostring(found) .. " " .. tostring(owner), "false Mining")
    T.eq("recipes: one of no book", V.RecipeReader(asked)(6), nil)

    hide.learned = false
    T.eq("recipes: only the ones he knows", V.RecipeReader(state)(10482), nil)
    T.eq("recipes: one he knows", V.RecipeReader(state)(LEGGINGS), World.LEGGINGS)
    T.eq("recipes: none without a judgement", V.RecipeReader({ kind = "noBook" })(LEGGINGS), nil)
end)

T.section("prices above the max, own and old ones", function()
    local _, rows = World.state()
    local order = OrderOf({ [HIDE] = "make" }, { rows[LEGGINGS], 50 })
    local dear = { prices = { [4304] = World.market(540) } }
    local row = PanelOf(dear, LEGGINGS, { order = order }).rows[1]
    T.eq("price: above the max red", row.cols[3] .. " " .. Color(row.colColors[3]), "5s 40c " .. RED)
    dear.stock = { [4304] = 1000 }
    row = PanelOf(dear, LEGGINGS, { order = order }).rows[1]
    T.check("price: nothing to buy: a tick beside the number, no red", row.colChecks[2] and row.cols[2] == "800" and row.colButtons[2] == nil
        and Color(row.colColors[3]) == WHITE and row.toBuy == 0)
    row = PanelOf({ stock = { [HIDE] = 100 } }, LEGGINGS).rows[3]
    T.eq("made reagent owned: a tick, and the switch", RowText(row), "Cured Thick Hide {Buy|MAKE}: 100 | 100OK | 9s 90c(make 8s 47c) | 12s 19c")

    local now = os.time({ year = 2026, month = 12, day = 21, hour = 12 })
    local yours = World.market(300)
    yours.yours, yours.source = true, "your price, typed 2026-12-21"
    local tsm = { kind = "market", price = 30, source = "TSM, age not known", tooOld = false, disagree = false }
    local panel, ui = PanelOf({ scan = { now = now, age = 0 }, prices = { [4304] = yours, [8153] = tsm,
        [8171] = World.market(568, 2) } }, LEGGINGS, { houseKey = "eu-pvp Horde" })
    T.eq("price: yours", panel.rows[1].cols[3] .. " " .. panel.rows[1].colSubs[3], "3s yours")
    T.eq("price: his own box", panel.rows[1].colBoxes[3], "yours")
    T.eq("price: of TSM under a scan time", panel.rows[2].colSubs[3], "TSM")
    T.eq("price: of an earlier day", panel.rows[4].cols[3] .. " " .. panel.rows[4].colSubs[3], "5s 68c |cffff800019 Dec|r")
    T.eq("price: the note says so", panel.note, "price of Thick Hide is from 19 Dec")
    T.eq("price: the header's day", panel.titles[4].sub, "21 Dec")
    panel.rows[1].colButtons[3].onClick()
    T.eq("price: a click types his own", ui.clicks[1], "price 4304")
    panel = PanelOf({ scan = { now = now, age = 2 }, prices = { [8171] = World.market(568, 2) } }, LEGGINGS)
    T.check("price: of the header's day says nothing", panel.rows[4].colSubs[3] == nil and panel.note == nil)

    panel = PanelOf({ scan = { now = now, age = 0 }, prices = { [4304] = World.market(350, 4) } }, LEGGINGS)
    T.eq("price: too old is seen, not used", panel.rows[1].cols[3] .. " " .. panel.rows[1].colSubs[3] .. " "
        .. Color(panel.rows[1].colColors[3]) .. "; " .. BoxText(panel.cost),
        "3s 50c |cffff800017 Dec|r " .. GREY .. "; Vendor pays -; Reagents -; Profit -")
    T.eq("price: too old, the note", panel.note, "price of Thick Leather is from 17 Dec")
end)

T.section("no price, loading, a vendor's price", function()
    local panel, ui = PanelOf({ prices = { [8153] = false } }, LEGGINGS, { houseKey = "eu-pvp Horde" })
    T.eq("no price: the table", TableText({ panel.rows[1], panel.rows[2] }),
        "Thick Leather: 103 | 697 | [3s 50c] | -\nWildvine: 0 | 100 | [no price] | -")
    T.eq("no price: no sum, no notes", BoxText(panel.cost), "Vendor pays -; Reagents -; Profit -")
    T.eq("no price: the note", panel.note, "no price for Wildvine")
    panel.rows[2].colButtons[3].onClick()
    T.eq("no price: he can type one", ui.clicks[1], "price 8153")
    local list = V.List(World.state({ prices = { [8153] = false } }), {}, { folds = { unjudged = true } })
    T.eq("no price: in the list", ListText(list),
        "[2 without a price]\nWild Leather Leggings: - / - / -\nWild Leather Vest: - / - / -")

    panel = PanelOf({ facts = { [8153] = false } }, LEGGINGS)
    T.eq("loading: not a missing price", panel.rows[2].cols[3] .. ", " .. panel.note .. ", " .. #panel.tooltip, "loading, loading, 2")

    panel = PanelOf({ prices = { [4304] = World.fixed(350) } }, LEGGINGS)
    T.eq("vendor: after the auction reagents, the word for a max", RowText(panel.rows[5]), "Thick Leather: 103 | 697 | 3s 50c | vendor")
    T.eq("vendor: its price is white", Color(panel.rows[5].colColors[3]), WHITE)

    -- made cheaper than the vendor sells it: a max while it is made, the word once it is bought
    local vendors = { prices = { [HIDE] = World.fixed(990) } }
    T.eq("vendor sells what he makes: made", PanelOf(vendors, LEGGINGS).rows[3].cols[4], "12s 19c")
    local bought = PanelOf(vendors, LEGGINGS, { ways = { [HIDE] = "buy" } }).rows
    T.eq("vendor sells what he makes: bought, at its place", bought[3].text .. " " .. bought[3].cols[4], "Cured Thick Hide vendor")
    vendors.prices[HIDE] = World.fixed(1300)
    local row = PanelOf(vendors, LEGGINGS).rows[3]
    T.eq("vendor above the max: no switch, no max", RowText(row), "Cured Thick Hide: 0 | make 100 | 13s(make 8s 47c) | -")
end)

T.section("loading: an item the prices know nothing of", function()
    local state, rows, ctx = World.state()
    local ui = PanelUi(ctx)
    local known = ui.priceOf
    ui.priceOf = function(itemId)   -- its data went after the recipe was judged
        if itemId == 8153 then return nil, "none", { kind = "none", old = false } end
        return known(itemId)
    end
    local panel = V.Panel(state, rows[LEGGINGS], ui)
    T.eq("the price cell says it", RowOf(panel.rows, "Wildvine").cols[3], "loading")
    T.eq("and so does the note", panel.note, "loading")
    T.check("nothing to type there", not (RowOf(panel.rows, "Wildvine").colButtons[3] or {}).onClick)
end)

T.section("notes", function()
    local function Special(extra, reagents, over)
        local o = { recipes = { World.recipe(1, 90, 1, reagents or { { 51, 1 } }, extra) }, judge = { 1 }, stock = {},
            prices = { [51] = World.market(1000) }, facts = { [90] = { sell = 5000, bind = 0 }, [60] = { sell = 40, bind = 1 } },
            names = { [51] = "Hide", [60] = "Soul", [50] = "Strap" } }
        for key, value in pairs(over or {}) do o[key] = value end
        return o
    end
    local function Note(o, over) return PanelOf(o, 1, over) end
    local function Notes(panel)
        local out = {}
        for i = 2, #panel.tooltip do out[#out + 1] = panel.tooltip[i][1] end
        return table.concat(out, "; ")
    end
    T.eq("note: none", Notes(Note(Special())), "")
    T.eq("note: cooldown", Notes(Note(Special({ cooldown = true }))), "cooldown")
    T.eq("note: a tool", Notes(Note(Special({ needs = { "Sewing Machine" } }))), "needs Sewing Machine")
    local disputed = World.market(1000)
    disputed.disagree, disputed.dearer = true, 2000
    T.eq("note: prices disagree", Notes(Note(Special(nil, nil, { prices = { [51] = disputed } }))), "prices disagree")
    T.eq("note: reagents sell for more", Notes(Note(Special(nil, nil, { prices = { [51] = World.market(9000) } }))),
        "under Min profit at today's prices; reagents sell for more than the craft")
    T.eq("note: under Min profit", Notes(Note(Special(nil, nil, { minLeave = 6000 }))), "under Min profit at today's prices")

    local soul = Special({ cooldown = true }, { { 51, 1 }, { 60, 2 } }, { stock = { [60] = 7 } })
    local panel = Note(soul, { n = 3 })
    T.eq("note: only so many crafts, then the cooldown", Notes(panel), "only 3 crafts: Soul cannot be bought; cooldown")
    T.eq("note: enough for them", RowText(panel.rows[2]) .. ", " .. ButtonText(panel), "Soul: 7 | 6OK | - | -, Add 3 to Shopping on add")
    panel = Note(soul, { n = 4 })
    T.eq("note: one craft more", panel.note .. ", " .. ButtonText(panel) .. ", " .. panel.rows[2].cols[2] .. ", "
        .. panel.cost.boxes[1].amount, "only 3 crafts: Soul cannot be bought, Add 4 to Shopping off add, -, -")
    local list = V.List(World.state(soul), {}, {})
    T.eq("note: the same in the list", TipText(list[1].tooltip), "only 3 crafts: Soul cannot be bought; cooldown")
    soul.stock = {}
    T.eq("note: none owned", Note(soul, { n = 1 }).note, "only 0 crafts: Soul cannot be bought")

    local straps = Special({ cooldown = true }, { { 50, 1 } }, { prices = { [51] = World.market(1000) } })
    straps.recipes[2] = World.recipe(2, 50, 2, { { 51, 1 } }, { needs = { "Tanning Rack" } })
    panel = Note(straps, { n = 3 })
    T.eq("note: units left over", Notes(panel) .. ", step " .. panel.step, "1 Strap left over; cooldown, step 2")
    T.eq("made: units of whole crafts, only making possible", RowText(panel.rows[1]), "Strap: 0 | make 4 | no price(make 5s) | -")
    T.eq("made: the maker's station", TipText(panel.rows[1].tooltip), "needs Tanning Rack")
    straps.stock = { [50] = 16 }
    T.eq("note: nothing is left over while the owned ones last", Notes(Note(straps, { n = 3 })), "cooldown")
    straps.stock = { [50] = 2 }
    T.eq("note: units left over beside the owned ones", Notes(Note(straps, { n = 3 })), "1 Strap left over; cooldown")

    panel = Note({ recipes = { World.recipe(1, 90, 1, { { 51, 1 } }, { odd = "no item", output = nil }) }, judge = { 1 } })
    T.eq("note: read wrong", panel.note .. ", " .. #panel.rows .. ", " .. panel.cost.boxes[1].amount .. ", " .. ButtonText(panel),
        "makes no item, so there is nothing to sell, 0, -, Add 50 to Shopping off add")
end)

T.section("the number of crafts", function()
    local soul = { recipes = { World.recipe(1, 90, 1, { { 51, 1 }, { 60, 2 } }) }, judge = { 1 }, stock = { [60] = 7 },
        prices = { [51] = World.market(1000) }, facts = { [90] = { sell = 5000, bind = 0 }, [60] = { sell = 40, bind = 1 } },
        names = { [51] = "Hide", [60] = "Soul" } }
    local state, rows, ctx = World.state(soul)
    -- (an endless search ends the section here instead of hanging the run)
    local function Of(n)
        local ui = PanelUi(ctx)
        ui.n = n
        debug.sethook(function() error("still searching") end, "", 5000000)
        local ok, panel = pcall(V.Panel, state, rows[1], ui)
        debug.sethook()
        return ok and panel.n .. " " .. panel.button.text .. ", " .. panel.note or panel
    end
    local only = "only 3 crafts: Soul cannot be bought"
    for _, c in ipairs({ { 0, 1 }, { -3, 1 }, { 2.5, 2 }, { 10000, 9999 }, { "abc", 1 }, { "12", 12 }, { 0 / 0, 1 },
        { math.huge, 9999 }, { nil, 1 } }) do
        local n = c[2] or 1
        T.eq("number: " .. tostring(c[1]), Of(c[1]), n .. " Add " .. n .. " to Shopping, " .. only)
    end
    debug.sethook(function() error("still searching") end, "", 5000000)
    local ok, notes = pcall(V.Notes, rows[1], nil, P.Build(rows[1], state.stock), 0,
        { nameOf = state.head.names, stock = state.stock, ways = {} })
    debug.sethook()
    T.eq("number: the notes of 0 crafts", ok and notes[1] or notes, only)
end)

T.section("crafts the stock allows after other recipes", function()
    local function Pick(n, each)
        return { n = n, plan = { id = 1, nodes = { { item = 60, n = each, way = "bound", bound = true, offer = {} } } } }
    end
    local function Of(n, before)
        local text, most = V.LimitNote(Pick(n, 2).plan, {}, { [60] = 9 }, n, function() return "Soul" end, before)
        return tostring(most) .. " " .. tostring(text)
    end
    T.eq("limit: alone", Of(3), "4 only 4 crafts: Soul cannot be bought")
    T.eq("limit: what another leaves", Of(3, { Pick(5, 1) }), "2 only 2 crafts: Soul cannot be bought")
    T.eq("limit: what another lacks is not this one's", Of(1, { Pick(20, 1) }), "0 only 0 crafts: Soul cannot be bought")
    T.eq("limit: nothing scarce", tostring(V.LimitNote({ id = 1, nodes = { { item = 51, n = 1, way = "buy" } } }, {}, {}, 5,
        tostring, { Pick(20, 1) })), "nil")
end)

T.section("auction", function()
    local auction = { mode = "auction", sales = { [8212] = World.market(20000) } }
    local panel = PanelOf(auction, LEGGINGS)
    T.eq("auction: the boxes", BoxText(panel.cost), "If sold 95g (AH price each 2g); Reagents 36g 75s (to buy 32g 64s 28c); "
        .. "Profit 58g 25s (unsold 21g 17s 50c)")
    T.eq("auction: blue", Color(panel.cost.boxes[1].amountColor) .. ", " .. Color(panel.cost.boxes[3].amountColor), BLUE .. ", " .. BLUE)
    panel = PanelOf(auction, VEST, { n = 1 })
    T.eq("auction: a vendor pays more, a sure sum", BoxText(panel.cost) .. " " .. Color(panel.cost.boxes[3].amountColor),
        "Vendor pays 80s 2c; Reagents 51s 3c (to buy 6s 24c); Profit 28s 99c (at max prices 10s 5c) " .. GREEN)
    local sum = { sale = 100, cost = 300, profit = -200, unsoldProfit = -250, stillToBuy = 0, short = {} }
    local cost = V.Boxes(sum, "auction", "Sells for")
    T.eq("auction: a loss red, the order's word", BoxText(cost) .. " " .. Color(cost.boxes[3].amountColor),
        "Sells for 1s; Reagents 3s (to buy 0c); Profit -2s (unsold -2s 50c) " .. RED)
    T.eq("boxes: nothing at max prices is left out", BoxText(V.Boxes({ sale = 300, cost = 100, profit = 200, stillToBuy = 5,
        short = {} }, "vendor")), "Vendor pays 3s; Reagents 1s (to buy 5c); Profit 2s")
    T.eq("boxes: no sum", BoxText(V.Boxes(nil, "auction")), "If sold -; Reagents -; Profit -")
    panel = PanelOf({ mode = "auction", scan = { now = os.time({ year = 2026, month = 12, day = 21, hour = 12 }), age = 0 },
        sales = { [8212] = World.market(20000, 1) } }, LEGGINGS)
    T.eq("auction: a listing of an earlier day", panel.note, "price of Wild Leather Leggings is from 20 Dec")
end)

T.section("where the stock is", function()
    local panel = PanelOf({ breakdown = { [4304] = { bags = 90, bank = 3, mail = 0, guildBank = 2,
        alts = { Zed = { bank = 4 }, Bob = { bags = 1, auctions = 3 } } } } }, LEGGINGS)
    T.eq("have: where they are", TipText(panel.rows[1].colButtons[1].tooltip),
        "Bags 90; Bank 3; Guild bank 2; Bob: bags 1, auctions 3; Zed: bank 4")
    T.eq("have: none, nothing to say", panel.rows[2].colButtons[1], nil)
end)

-- Units of a table to buy, times their prices, read from the numbers and from the text.
local function Bought(rows)
    local total, texts, seen, twice = 0, 0, {}, false
    for _, row in ipairs(rows) do
        if row.toBuy and row.toBuy > 0 then
            total = total + row.toBuy * (row.price or 0)
            local text = row.cols[2]:match("^(%d+)$") or (row.colSubs[2] or ""):match("^buy (%d+)$")
            texts = texts + (tonumber(text) or 0) * (Shown.copper(row.cols[3]) or 0)
        end
        if row.cols[1] ~= "" then
            twice = twice or seen[row.itemId]
            seen[row.itemId] = true
        end
    end
    return total, texts, twice
end

T.section("an item at several places", function()
    -- leggings of 16 Thick Leather and 1 Rugged Leather, which 5 Thick Leather make
    local o = { recipes = { World.recipe(1, 90, 1, { { 4304, 16 }, { 8170, 1 } }), World.recipe(2, 8170, 1, { { 4304, 5 } }) },
        judge = { 1 }, prices = { [8170] = World.market(2000) }, facts = { [90] = { sell = 12000, bind = 0 } },
        names = { [8170] = "Rugged Leather" } }
    local panel = PanelOf(o, 1, { n = 10 })
    T.eq("two places: counted once, one max", TableText(panel.rows), table.concat({
        "Thick Leather: 103 | 107 | 3s 50c | 5s 23c",
        "Rugged Leather {Buy|MAKE}: 0 | make 10 | 20s(make 17s 50c) | 26s 19c",
        "  Thick Leather:  |  | 3s 50c | 5s 23c" }, "\n"))
    T.eq("two places: Buy x Price is still to buy", Bought(panel.rows), panel.sum.stillToBuy)
    panel = PanelOf(o, 1, { n = 10, ways = { [8170] = "buy" } })
    T.eq("two places: the one of the way not in use has no row", TableText(panel.rows),
        "Thick Leather: 103 | 57 | 3s 50c | 5s 23c\nRugged Leather {BUY|Make}: 0 | 10 | 20s(make 17s 50c) | 26s 19c")
end)

T.section("a material of a way not taken", function()
    -- 10 Rugged Leather, bought ready at 8s; making it could pay only 2s 20c for Thick Leather
    local o = { recipes = { World.recipe(1, 90, 1, { { 8170, 10 } }), World.recipe(2, 8170, 1, { { 4304, 5 } }) },
        judge = { LEGGINGS, 1 }, prices = { [8170] = World.market(800) }, facts = { [90] = { sell = 12000, bind = 0 } },
        names = { [8170] = "Rugged Leather" } }
    local _, rows = World.state(o)
    local order = OrderOf({}, { rows[LEGGINGS], 50 })
    local panel = PanelOf(o, 1, { n = 1, order = order })
    T.eq("not taken: no row", TableText(panel.rows), "Rugged Leather {BUY|Make}: 0 | 10 | 8s(make 17s 50c) | 11s")
    order = OrderOf({ [8170] = "buy" }, { rows[1], 1 })
    T.eq("not taken: lowers nothing", PanelOf(o, LEGGINGS, { order = order }).rows[1].cols[4], "5s 4c")
    order.ways[8170] = "make"
    T.eq("taken: the lower one counts", PanelOf(o, LEGGINGS, { order = order }).rows[1].cols[4], "2s 20c")
end)

T.section("an order's table", function()
    local state, rows, ctx = World.state()
    local names = { [LEGGINGS] = "Wild Leather Leggings", [VEST] = "Wild Leather Vest" }
    local function TableOf(order, prices)
        local priceOf = prices or World.priceNow(ctx)
        local sum = P.Sum(order.picks, order.ways, state.stock, priceOf)
        return V.Reagents(order.picks, order.ways, sum, { priceOf = priceOf, stock = state.stock, scan = state.head.scan,
            nameOf = state.head.names, recipeName = function(id) return names[id] end }), sum
    end
    local order = OrderOf({ [HIDE] = "make" }, { rows[LEGGINGS], 50 }, { rows[VEST], 20 })
    for _, pick in ipairs(order.picks) do pick.sale = { S = rows[pick.id].S, vendorS = rows[pick.id].vendorS } end
    local list, sum = TableOf(order)
    T.eq("order table: one row an item", TableText(list), table.concat({
        "Thick Leather: 103 | 937 | 3s 50c | 4s 80c",
        "Wildvine: 0 | 140 | 28c | 38c",
        "Cured Thick Hide {Buy|MAKE}: 0 | make 120 | 9s 90c(make 8s 47c) | 11s 62c",
        "  Thick Hide: 0 | 120 | 5s 68c | 7s 79c",
        "  Deeprock Salt: 18 | 102 | 2s 79c | 3s 82c" }, "\n"))
    T.eq("order table: who sets the max", TipText(list[1].colButtons[4].tooltip), "Set by Wild Leather Vest")
    -- the vest may not make its hides: it keeps buying them
    order.picks[2].plan.nodes[3].offer.make = false
    list, sum = TableOf(order)
    T.eq("order table: a recipe that keeps its own way", RowText(list[3]), "Cured Thick Hide {Buy|MAKE}: 0 | make 100(buy 20) | 9s 90c(make 8s 47c) | 11s 62c")
    T.eq("order table: still adds up", Bought(list), sum.stillToBuy)
end)

-- Does this node, or one under it, come from a maker of several?
local function Yields(node)
    if not node.make then return false end
    if node.make.q > 1 then return true end
    for _, part in ipairs(node.make.parts) do if Yields(part) then return true end end
    return false
end

T.section("random worlds: the table is the sum", function()
    local seed = 7
    local function Random(from, to)
        seed = seed * 16807 % 2147483647
        return from + seed % (to - from + 1)
    end
    local bad, seen = { sum = 0, text = 0, twice = 0, switch = 0, unused = 0, max = 0, red = 0, vendor = 0, atMax = 0,
            total = 0, totalSum = 0, listed = 0, steps = 0, tick = 0 },
        { single = 0, tables = 0, several = 0, orders = 0, behind = 0, lower = 0, none = 0, ticks = 0, fetched = 0 }
    -- What is left with every needed unit at the max its row shows (a vendor's price, what an
    -- unbuyable one is counted at), each craft paying its share of a whole batch; nil when one
    -- shows none.
    local function LeftAtShown(panel, row, plan, priceOf)
        local batch = P.Batch(plan, panel.ways)
        local cost, walk = 0, P.Walk({ { plan = plan, n = batch } }, panel.ways, nil)
        for itemId, item in pairs(walk.items) do
            local units, shown = item.buy + (walk.lack[itemId] or 0), nil
            local price, kind = priceOf(itemId)
            for _, line in ipairs(panel.rows) do
                if line.itemId == itemId then shown = line.max end
            end
            if kind ~= "market" then shown = price end
            if units > 0 and not shown then return nil end
            cost = cost + units * (shown or 0)
        end
        return panel.n * row.S - math.ceil(panel.n * cost / batch)
    end
    -- One recipe chosen, the other in the order (added at other prices).
    local function Behind(state, rows, ctx, chosen, other, ways)
        local row, priceOf = rows[chosen], World.priceNow(ctx)
        local plan = P.Build(rows[other], state.stock)
        if row.group == "unjudged" or not plan then return end
        for _, node in ipairs(plan.nodes) do
            if node.max then node.max = math.max(1, math.floor(node.max * Random(50, 150) / 100)) end
        end
        local order = OrderOf(ways, { rows[other], Random(1, 20), nil, plan })
        local panel = V.Panel(state, row, PanelUi(ctx, { n = Random(1, 40), order = order }))
        local alone = V.Panel(state, row, PanelUi(ctx, { n = panel.n, ways = panel.ways }))
        if not panel.sum.profit then return end
        seen.behind = seen.behind + 1
        if panel.sum.atMax ~= alone.sum.atMax then seen.lower = seen.lower + 1 end
        if not panel.sum.atMax then seen.none = seen.none + 1 end
        if (panel.sum.atMax or nil) ~= LeftAtShown(panel, row, panel.plan, priceOf) then bad.atMax = bad.atMax + 1 end
    end
    -- Where the units owned are, each somewhere or other.
    local function Places(stock)
        local breakdown = {}
        for itemId = 1, 9 do
            local left, where = stock[itemId] or 0, { alts = { ["Aa-PvP"] = {}, ["Bb-PvP"] = {} } }
            local spots = { { where, "bags" }, { where, "bank" }, { where, "mail" }, { where, "auctions" }, { where, "guildBank" },
                { where.alts["Aa-PvP"], "bags" }, { where.alts["Aa-PvP"], "mail" }, { where.alts["Bb-PvP"], "bank" } }
            if Random(1, 3) == 1 then where.bags, left = left, 0 end
            while left > 0 do
                local spot, units = spots[Random(1, #spots)], Random(1, left)
                spot[1][spot[2]] = (spot[1][spot[2]] or 0) + units
                left = left - units
            end
            if stock[itemId] then breakdown[itemId] = where end
        end
        return breakdown
    end
    -- The one total of an order: its counts, its money, and with nothing owned and makers of
    -- one what the items list.
    local function CheckTotal(picks, ways, sum, priceOf, stock, names)
        local ctx = { priceOf = priceOf, stock = stock, breakdown = Places(stock), nameOf = names, recipeName = tostring }
        local money, had = 0, {}
        for _, row in ipairs(V.Totals(picks, ways, sum, ctx)) do
            local item = sum.items[row.itemId]
            local lack = sum.lack[row.itemId] or 0
            if had[row.itemId] or row.need ~= item.need or row.need == 0 or row.toBuy ~= item.buy then
                bad.total = bad.total + 1
            end
            local where = ctx.breakdown[row.itemId]
            local carried = math.min(where and where.bags or 0, item.have)
            if row.need ~= carried + row.toGet + row.toBuy + lack + row.toMake then bad.steps = bad.steps + 1 end
            local nothing = row.toGet == 0 and row.toBuy == 0 and lack == 0 and row.toMake == 0
            if (row.colChecks[3] or false) ~= nothing or (row.cols[3] == "") ~= nothing then bad.tick = bad.tick + 1 end
            if nothing then seen.ticks = seen.ticks + 1 end
            if row.toGet > 0 then seen.fetched = seen.fetched + 1 end
            had[row.itemId] = true
            money = money + row.toBuy * (row.price or 0)
        end
        for itemId, item in pairs(sum.items) do
            if item.need > 0 and not had[itemId] then bad.total = bad.total + 1 end
        end
        if sum.stillToBuy and money ~= sum.stillToBuy then bad.totalSum = bad.totalSum + 1 end

        local listed, single = {}, true
        for _, pick in ipairs(picks) do
            for _, row in ipairs(V.Materials(pick, ways, ctx)) do listed[row.itemId] = (listed[row.itemId] or 0) + row.forAll end
            for _, node in ipairs(pick.plan.nodes) do if node.make and Yields(node) then single = false end end
        end
        if not single then return end
        seen.single = seen.single + 1
        ctx.stock, ctx.breakdown = {}, nil
        for _, row in ipairs(V.Totals(picks, ways, P.Sum(picks, ways, {}, priceOf), ctx)) do
            if P.Walk(picks, ways, {}).makes[row.itemId] == nil and row.need ~= listed[row.itemId] then
                bad.listed = bad.listed + 1
            end
        end
    end
    for _ = 1, 1500 do
        local prices, facts, recipes, stock, id = {}, {}, {}, {}, 0
        for item = 1, 9 do
            local kind = Random(1, 20)
            prices[item] = kind <= 13 and World.market(Random(1, 900)) or kind <= 18 and World.fixed(Random(1, 900)) or false
            facts[item] = { sell = Random(0, 20), bind = kind == 20 and 1 or 0 }
            if Random(1, 3) == 1 then stock[item] = Random(1, 60) end
        end
        local function Add(output, from, yield)
            local reagents, had = {}, {}
            for _ = 1, Random(1, 4) do
                local item = Random(from, 9)
                if not had[item] then had[item] = true; reagents[#reagents + 1] = { item, Random(1, 6) } end
            end
            id = id + 1
            recipes[id] = World.recipe(id, output, yield, reagents)
            return id
        end
        for item = 1, 5 do if Random(1, 3) > 1 then Add(item, item + 1, Random(1, 3)) end end
        local judge = {}
        for item = 21, 22 do
            facts[item] = { sell = Random(200, 9000), bind = 0 }
            judge[#judge + 1] = Add(item, 1, 1)
        end
        local state, rows, ctx = World.state({ recipes = recipes, prices = prices, facts = facts, stock = stock, judge = judge,
            minLeave = Random(0, 500), mode = Random(1, 2) == 1 and "auction" or "vendor",
            sales = { [21] = World.market(Random(200, 12000)) } })
        local ways, priceOf = {}, World.priceNow(ctx)
        for item = 1, 5 do ways[item] = Random(1, 2) == 1 and "make" or "buy" end
        local function Check(list, sum, maxes, one)
            seen.tables = seen.tables + 1
            local total, texts, twice = Bought(list)
            if sum.stillToBuy and total ~= sum.stillToBuy then bad.sum = bad.sum + 1 end
            if sum.stillToBuy and texts ~= sum.stillToBuy then bad.text = bad.text + 1 end
            if twice then bad.twice = bad.twice + 1 end
            local places = {}
            for i, row in ipairs(list) do
                if places[row.itemId] then seen.several = seen.several + 1 end
                places[row.itemId] = true
                local entry = maxes[row.itemId]
                if entry and row.max ~= entry.max then bad.max = bad.max + 1 end
                local red = Color(row.colColors[3]) == RED
                if red and not (row.price > row.max and sum.items[row.itemId].buy > 0) then bad.red = bad.red + 1 end
                -- a switch only on an own reagent, and what is drawn under one follows it
                if row.switch and (row.indent > 0 or not row.toBuy) then bad.switch = bad.switch + 1 end
                -- (In an order a recipe that only makes it may keep doing so.)
                if one and row.switch and row.switch.way == "buy" and list[i + 1]
                    and list[i + 1].indent > 0 then bad.unused = bad.unused + 1 end
                if row.cols[4] == "vendor" and select(2, priceOf(row.itemId)) ~= "fixed" then bad.vendor = bad.vendor + 1 end
            end
        end
        Behind(state, rows, ctx, judge[1], judge[2], ways)
        Behind(state, rows, ctx, judge[2], judge[1], ways)
        local picks = {}
        for _, recipeId in ipairs(judge) do
            local row = rows[recipeId]
            local ok = row.group ~= "unjudged"
            local panel = V.Panel(state, row, PanelUi(ctx, { n = Random(1, 40), ways = ways }))
            if panel.plan then
                Check(panel.rows, panel.sum, P.Maxes({ { plan = panel.plan, n = 1 } }, panel.ways), true)
                if ok then
                    picks[#picks + 1] = { id = recipeId, plan = panel.plan, n = panel.n, sale = { S = row.S, vendorS = row.vendorS } }
                end
            end
        end
        if #picks == 2 then
            seen.orders = seen.orders + 1
            local sum = P.Sum(picks, ways, stock, priceOf)
            Check(V.Reagents(picks, ways, sum, { priceOf = priceOf, stock = stock, nameOf = state.head.names,
                recipeName = tostring }), sum, P.Maxes(picks, ways))
            CheckTotal(picks, ways, sum, priceOf, stock, state.head.names)
            for _, pick in ipairs(picks) do   -- each recipe with ways of its own
                pick.ways = {}
                for item = 1, 5 do pick.ways[item] = Random(1, 2) == 1 and "make" or "buy" end
            end
            CheckTotal(picks, nil, P.Sum(picks, nil, stock, priceOf), priceOf, stock, state.head.names)
        end
    end
    T.eq("random: Buy x Price over the rows is still to buy", bad.sum, 0)
    T.eq("random: also as written", bad.text, 0)
    T.eq("random: no item counted twice", bad.twice, 0)
    T.eq("random: every row in use shows the one max", bad.max, 0)
    T.eq("random: red only above the max with units to buy", bad.red, 0)
    T.eq("random: a switch only where the counts of an own reagent are", bad.switch, 0)
    T.eq("random: nothing stands under what is bought", bad.unused, 0)
    T.eq("random: the word vendor only at a vendor's price", bad.vendor, 0)
    T.eq("random: at max prices is every needed unit at the max shown, an order behind the panel", bad.atMax, 0)
    T.eq("random: the total's counts are the walk's, each item once", bad.total, 0)
    T.eq("random: the total's money is still to buy", bad.totalSum, 0)
    T.eq("random: with nothing owned the total is what the items list", bad.listed, 0)
    T.eq("random: what is in the bags and the steps are what is needed", bad.steps, 0)
    T.eq("random: a tick exactly when nothing is left to do", bad.tick, 0)
    T.check("random: enough ticks and places", seen.ticks > 200 and seen.fetched > 500, seen.ticks .. " " .. seen.fetched)
    T.check("random: enough of those", seen.single > 100, seen.single)
    T.check("random: enough was tried", seen.tables > 2500 and seen.several > 500 and seen.orders > 800
        and seen.behind > 1500 and seen.lower > 300 and seen.none > 20, seen.tables .. " " .. seen.several .. " "
        .. seen.orders .. " " .. seen.behind .. " " .. seen.lower .. " " .. seen.none)
end)

local function BoxNote(panel, box) return panel.cost.boxes[box].notes[1] end

-- Green Dragonscale Gauntlets as the game had them on 2026-12-26: one Cured Rugged Hide each,
-- which is made two at a time. The profit went -2g 95s, 1g 97s, -98s, 3g 94s, 99s.
T.section("the profit grows with the number of crafts", function()
    local GLOVES, CURED = 24655, 15407
    local function World16(hides)
        return { mode = "auction", minLeave = 6000, judge = { GLOVES }, recipes = {
                World.recipe(GLOVES, 20296, 1, { { 8170, 20 }, { 15412, 30 }, { CURED, 1 }, { 14341, 2 } }),
                World.recipe(19047, CURED, 2, { { 8171, 1 }, { 15409, 1 } }) },
            prices = { [8170] = World.market(1255), [15412] = World.market(500), [CURED] = World.market(43660),
                [8171] = World.market(504), [15409] = World.market(78298), [14341] = World.fixed(4050) },
            sales = { [20296] = World.market(102597) }, facts = { [20296] = { sell = 12590, bind = 2 } },
            stock = { [8170] = 140, [CURED] = hides, [15409] = 1 }, names = { [CURED] = "Cured Rugged Hide" } }
    end
    local function Panels(hides)
        local out = {}
        for n = 1, 5 do out[n] = PanelOf(World16(hides), GLOVES, { n = n }) end
        return out
    end
    local function Amounts(panels, read)
        local out = {}
        for n, panel in ipairs(panels) do out[n] = read(panel) end
        return table.concat(out, ", ")
    end
    local function Profit(panel) return panel.cost.boxes[3].amount end
    local function ToBuy(panel) return BoxNote(panel, 2).amount end
    local owned, none = Panels(16), Panels(0)
    local EVEN = "98s 66c, 1g 97s 32c, 2g 95s 98c, 3g 94s 64c, 4g 93s 30c"
    T.eq("with 16 hides", Amounts(owned, Profit), EVEN)
    T.eq("without any", Amounts(none, Profit), EVEN)
    local _, rows = World.state(World16(16))
    T.eq("one craft leaves what the list says", Profit(owned[1]), LazyProf.ProfitReport.Money(rows[GLOVES].leaves))
    T.eq("with 16 hides none is left over", Amounts(owned, function(panel) return tostring(next(panel.sum.leftover)) end),
        "nil, nil, nil, nil, nil")
    T.eq("to buy, with 16 hides", Amounts(owned, ToBuy), "2g 31s, 4g 62s, 6g 93s, 9g 24s, 11g 55s")
    -- 1, 1, 2, 2, 3 crafts of the hide, each a Rugged Hide of 5s 4c and a salt of 7g 82s 98c; one salt is owned
    T.eq("to buy, without any: whole crafts", Amounts(none, ToBuy), "2g 36s 4c, 4g 67s 4c, 14g 86s 6c, 17g 17s 6c, 27g 36s 8c")
    local TIP = "What the reagents you do not have yet cost at the prices shown."
    T.eq("the hover on to buy, nothing left over", BoxNote(none[2], 2).tooltip, TIP)
    T.eq("... and with a unit that is", BoxNote(none[1], 2).tooltip, TIP .. " Some made units will be left over: what you buy "
        .. "for them is in this sum, not in the cost above, as you keep them.")
end)

T.section("the small sums: tooltips, colours, a plain profit box", function()
    local panel = PanelOf(HisPrices(10000), LEGGINGS)
    local toBuy, atMax = BoxNote(panel, 2), BoxNote(panel, 3)
    T.eq("to buy", toBuy.label .. " / " .. toBuy.tooltip .. " / " .. Color(toBuy.amountColor),
        "to buy / What the reagents you do not have yet cost at the prices shown. / none")
    T.eq("at max prices, in the gold of its column", atMax.label .. " / " .. atMax.tooltip .. " / " .. Color(atMax.amountColor),
        "at max prices / The profit if every reagent costs its max price. Pay at most the max prices and you keep at "
        .. "least this. / " .. GOLD)
    T.check("the panel's profit box is plain", panel.cost.boxes[3].strong and panel.cost.boxes[3].plain)
    local unsold = BoxNote(PanelOf({ mode = "auction", sales = { [8212] = World.market(20000) } }, LEGGINGS), 3)
    T.eq("unsold, no gold", unsold.label .. " / " .. unsold.tooltip .. " / " .. Color(unsold.amountColor),
        "unsold / What the vendor's price leaves if it does not sell. / none")
    local box = V.Boxes(panel.sum, "vendor", nil, 0).boxes[3]
    T.check("plain only when asked for", box.strong and box.plain == nil)
    T.check("plain without a sum too", V.Boxes(nil, "vendor", nil, 0, true).boxes[3].plain)
end)

-- Sold as what it disenchants into ----------------------------------------------------

local DUST, ESSENCE, SHARD = 11176, 16202, 14343   -- of green armour of item level 51 to 55

-- The leggings bring 93s 5c on average and leave 19s 55c; the vest is no gear.
local function Disenchanting(over)
    local o = { mode = "disenchant", facts = { [8212] = { sell = 5000, bind = 0, quality = 2, level = 52, class = 4 } },
        materials = { [DUST] = World.market(3000), [ESSENCE] = World.market(4000), [SHARD] = World.market(20000) },
        names = { [DUST] = "Dream Dust", [ESSENCE] = "Lesser Eternal Essence", [SHARD] = "Small Brilliant Shard" } }
    for key, value in pairs(over or {}) do o[key] = value end
    return o
end

T.section("disenchant: the columns", function()
    local columns, shown, way = V.Columns("disenchant", "ifsold")
    local out = {}
    for i, c in ipairs(columns) do out[i] = c.key .. "=" .. c.text .. (c.sub and "(" .. c.sub .. ")" or "") .. (c.sortable and "*" or "") end
    T.eq("columns", table.concat(out, " "),
        "name=Recipe(per craft) cost=Cost* sale=Disenchant(on average)* profit=Profit* ifsold=If sold*")
    T.eq("sorted", shown .. " " .. way, "ifsold down")
    T.eq("no such column in the others", select(2, V.Columns("vendor", "ifsold")) .. " " .. select(2, V.Columns("auction", "ifsold")),
        "profit profit")
    T.eq("nor theirs here", select(2, V.Columns("disenchant", "unsold")), "profit")
    T.eq("what the way of selling counts", V.DisenchantTip(), "What the dust, essences and shards bring on average, after the "
        .. "5% cut. One craft can bring much less or more; over many it evens out.")
end)

T.section("disenchant: the list", function()
    local function List(over, ui, more)
        local state, rows = World.state(Disenchanting(over))
        for key, value in pairs(more or {}) do state[key] = value end
        local list, first = V.List(state, {}, ui or {})
        return ListText(list), list, first, rows, state
    end
    local LEFT = "\n[1 recipe left out: nothing to disenchant.]"
    local text, list, first, rows, state = List()
    T.eq("figures, and a line for what is left out", text, "Wild Leather Leggings: 73s 50c / 93s 5c / 19s 55c / -" .. LEFT)
    T.eq("profit blue", Color(list[1].cells[3].color), BLUE)
    T.eq("no listing: grey", Color(list[1].cells[4].color), GREY)
    T.check("left out: no place in the list", not V.Listed(rows[VEST], state) and V.Listed(rows[LEGGINGS], state))
    T.check("the line", list[2].kind == "line" and list[2].note == "noDisenchant" and first == LEGGINGS)
    T.eq("its hover", TipText(list[2].tooltip), "1 cannot be disenchanted")
    text, list = List({ minLeave = 3000 })
    T.eq("nothing leaves it", text, "[Nothing leaves 30s at today's prices, on average. The most is 19s 55c: "
        .. "Wild Leather Leggings.]" .. LEFT)
    T.eq("nothing earns", (List({ minLeave = 0, prices = { [4304] = World.market(900) } })),
        "[Nothing earns at today's prices, on average.]" .. LEFT)
    T.eq("held back while some are to come", (List(nil, nil, { pending = true })), "Wild Leather Leggings: 73s 50c / 93s 5c / 19s 55c / -")
    T.eq("a loss is red", Color(select(2, List({ minLeave = 0, prices = { [4304] = World.market(900) } },
        { search = "leggings" }))[2].cells[3].color), RED)

    T.eq("a search: last, under a line of their own", (List(nil, { search = "wild" })),
        "Wild Leather Leggings: 73s 50c / 93s 5c / 19s 55c / -\n[Cannot be disenchanted]\nWild Leather Vest: - / - / - / -")
    text, list, first = List(nil, { search = "vest" })
    T.eq("a search: only such a one", text .. " " .. first, "[Cannot be disenchanted]\nWild Leather Vest: - / - / - / - " .. VEST)
    T.eq("a search: its reason", TipText(list[2].tooltip), "Wild Leather Vest cannot be disenchanted")
    T.eq("a search: listed, it still has no figure", (List({ sales = { [8211] = World.market(20000) } }, { search = "vest" })),
        "[Cannot be disenchanted]\nWild Leather Vest: - / - / - / -")
    T.eq("a material without a price: like any other", (List({ materials = {} }, { folds = { unjudged = true } })),
        "[1 without a price]\nWild Leather Leggings: - / - / - / -" .. LEFT)
end)

T.section("disenchant: how many are left out, and why", function()
    local rows = { Row("Earns", 2000, 5000) }
    local function Left(why, name)
        local row = Unjudged(name or "Left")
        row.recipe.output = 1
        row.reason = { kind = "noDisenchant", why = why, itemId = 1 }
        rows[#rows + 1] = row
        return row
    end
    local state = { kind = "ok", result = { rows = rows }, stock = {},
        head = { mode = "disenchant", minLeave = Z, names = function(id) return "Item " .. id end, scan = { age = 0 } } }
    local function Line(ui)
        for _, line in ipairs(V.List(state, {}, ui or {})) do
            if line.note == "noDisenchant" then return line.text .. " / " .. TipText(line.tooltip) end
        end
    end
    T.eq("none: no line", Line(), nil)
    Left("unknown").orderOnly = true
    local hidden = Left("not")
    state.hidden = { ids = { [hidden.recipe.id] = true }, shown = false, count = 1, toLearn = 0, list = {}, away = 1 }
    T.eq("there for the order, or hidden: not counted", Line(), nil)
    Left("not") Left("not") Left("bound") Left("bound") Left("unknown") Left("unknown")
    T.eq("one line for each reason that has any", Line(), "6 recipes left out: nothing to disenchant. / 2 cannot be disenchanted; "
        .. "2 bind when picked up, and you have no Enchanting; 2 not known yet")
    Left("nothing") Left("nothing") Left("a new one")
    T.eq("under a copper; a reason nobody named", Line(), "9 recipes left out: nothing to disenchant. / 2 cannot be disenchanted; "
        .. "2 bind when picked up, and you have no Enchanting; 3 not known yet; 2 bring less than a copper")
    state.hidden.shown = true
    T.check("hidden ones shown: counted", Line():find("^10 recipes left out") ~= nil)
    T.eq("not in a search", Line({ search = "left" }), nil)
    T.eq("no fold for them", V.StateRows(state, "Leatherworking"), nil)

    -- (one he has not learned: as the list would show it)
    state.hidden.shown = false
    local grey = Left("not")
    grey.recipe.toLearn = { proof = "data" }
    T.check("not learned: counted", Line():find("^10 recipes left out") ~= nil, Line())
    grey.orderOnly = true
    T.check("not learned, there for the order: not counted", Line():find("^9 recipes left out") ~= nil, Line())
end)

T.section("disenchant: nothing but what is left out", function()
    local function Text(rows, mode)
        local out = {}
        for _, line in ipairs(V.StateRows({ kind = "ok", result = { rows = rows }, stock = {},
            head = { mode = mode or "disenchant" } }, "Leatherworking") or {}) do out[#out + 1] = line.text end
        return table.concat(out, " / ")
    end
    local function Left()
        local row = Unjudged("Left")
        row.reason = { kind = "noDisenchant", why = "not", itemId = 1 }
        return row
    end
    T.eq("its own line says it all", Text({ Left(), Left() }), "")
    T.eq("one lacks a price", Text({ Left(), Unjudged("Priceless") }), "No recipe can be judged.")
    T.eq("no recipe at all", Text({}), "No recipe can be judged.")
end)

T.section("disenchant: if sold", function()
    -- what the auction mode says under the same title, for the same recipes and prices
    local seen, bad, none = 0, 0, 0
    for i = 1, 60 do
        local over = { sales = { [8212] = World.market(3000 + i * 400), [8211] = i % 2 == 0 and World.market(i * 300) or nil },
            facts = { [8212] = { sell = 5000, bind = 0, quality = 2, level = 52, class = 4 },
                      [8211] = { sell = 4000, bind = 0, quality = 3, level = 52, class = 4 } }, minLeave = 0 }
        local _, here = World.state(Disenchanting(over))
        over.mode = "auction"
        local there = World.state(over)
        local cells = {}
        for _, row in ipairs(V.List(there, {}, { search = "wild" })) do
            if row.recipeId then cells[row.recipeId] = row.cells[3] end   -- (its "If sold")
        end
        for _, desc in ipairs(V.List(World.state(Disenchanting({ sales = over.sales, facts = over.facts, minLeave = 0 })), {},
            { search = "wild" })) do
            if desc.recipeId then
                local row, cell = here[desc.recipeId], desc.cells[4]
                if row.auction.info then
                    seen = seen + 1
                    if cell.text ~= cells[desc.recipeId].text or Color(cell.color) ~= Color(cells[desc.recipeId].color) then bad = bad + 1 end
                else
                    none = none + 1
                    if cell.text ~= "-" or V.IfSold(row) ~= nil then bad = bad + 1 end
                end
            end
        end
    end
    T.eq("the auction mode's figure and colour, else none", bad, 0)
    T.check("enough was tried", seen > 60 and none > 10, seen .. " " .. none)
    local state, rows = World.state(Disenchanting({ materials = {}, sales = { [8212] = World.market(20000) } }))
    local listed = V.List(state, {}, { folds = { unjudged = true } })
    T.check("a material without a price: none, though its listing counts", rows[LEGGINGS].auction.info ~= nil
        and V.IfSold(rows[LEGGINGS]) == nil)
    T.eq("... and its cell", listed[2].text .. " " .. listed[2].cells[4].text, "Wild Leather Leggings -")

    local function Sale(C, S, listed) return { C, { auction = { S = S, info = listed and {} or nil } } } end
    local list = {}
    for name, sale in pairs({ A = Sale(1000, 3000, true), B = Sale(1000, 9000, false), C = Sale(1000, 5000, true), D = Sale(9000, 5000, true) }) do
        list[#list + 1] = Row(name, 2000, sale[1], 100, sale[2])
    end
    local state = OkState(list)
    state.head = { mode = "disenchant", minLeave = Z, names = tostring }
    state.stock = {}
    T.eq("sorted by it, none last", Order(V.List(state, { sort = "ifsold" }, {})), "C A D B")
    T.eq("... the other way round too", Order(V.List(state, { sort = "ifsold", reversed = true }, {})), "D A C B")
    state.head.mode = "vendor"
    T.eq("a mode without it goes by profit", Order(V.List(state, { sort = "ifsold" }, {})), "A B C D")
end)

T.section("disenchant: the boxes", function()
    local panel = PanelOf(Disenchanting({ sales = { [8212] = World.market(20000) } }), LEGGINGS)
    -- (listed at 2g: 1g 90s after the cut)
    T.eq("fifty", BoxText(panel.cost), "Disenchants for 46g 52s 50c (on average); Reagents 36g 75s (to buy 32g 64s 28c); "
        .. "Profit 9g 77s 50c (if sold 58g 25s) (at max prices " .. LazyProf.ProfitReport.Money(panel.sum.atMax) .. ")")
    T.check("at max prices it still leaves Min profit", panel.sum.atMax >= 50 * Z, panel.sum.atMax)
    T.eq("blue", Color(panel.cost.boxes[1].amountColor) .. ", " .. Color(panel.cost.boxes[3].amountColor), BLUE .. ", " .. BLUE)
    for _, note in ipairs(panel.cost.boxes[3].notes) do T.check("a hover on " .. note.label, note.tooltip ~= nil) end
    panel = PanelOf(Disenchanting(), LEGGINGS, { n = 1 })
    T.check("no listing: nothing on it", not BoxText(panel.cost):find("if sold", 1, true), BoxText(panel.cost))
    local sum = { sale = 100, cost = 300, profit = -200, unsoldProfit = -250, stillToBuy = 0, short = {} }
    local cost = V.Boxes(sum, "disenchant", "Sells for", 0, nil, nil, nil, nil, -50)
    T.eq("a loss red, another caption", BoxText(cost) .. " " .. Color(cost.boxes[3].amountColor),
        "Sells for 1s (on average); Reagents 3s (to buy 0c); Profit -2s (if sold -50c) " .. RED)
    T.eq("no sum", BoxText(V.Boxes(nil, "disenchant", nil, 0, nil, nil, nil, nil, 7)), "Disenchants for -; Reagents -; Profit -")
end)

T.section("disenchant: what the recipe disenchants into", function()
    local function Text(row)
        return row.text .. ": " .. row.cols[1] .. " | " .. row.cols[2] .. " | "
            .. (row.colBoxes[3] and "[" .. row.cols[3] .. "]" or row.cols[3]) .. (row.colSubs[3] and " " .. row.colSubs[3] or "")
    end
    local now = os.time({ year = 2026, month = 12, day = 21, hour = 12 })
    local yours = World.market(4000)
    yours.yours, yours.source = true, "your price, typed 2026-12-21"
    local over = Disenchanting({ scan = { now = now, age = 0 }, materials = { [DUST] = World.market(3000, 2), [ESSENCE] = yours,
        [SHARD] = World.market(20000) } })
    local panel, ui = PanelOf(over, LEGGINGS, { n = 10, houseKey = "eu-pvp Horde" })
    local block = panel.outcomes
    local titles = {}
    for i, title in ipairs(block.titles) do titles[i] = title.key .. "=" .. title.text end
    T.eq("titles", table.concat(titles, " "), "name=Disenchants into chance=Chance gives=Gives price=Price")
    T.eq("dust, of an earlier day", Text(block.rows[1]), "Dream Dust: 75% | 2-5 | [30s] |cffff800019 Dec|r")
    T.eq("essence, his own price", Text(block.rows[2]) .. " " .. block.rows[2].colBoxes[3],
        "Lesser Eternal Essence: 22% | 1-2 | [40s] yours yours")
    T.eq("shard", Text(block.rows[3]), "Small Brilliant Shard: 3% | 1 | [2g]")
    local row = block.rows[1]
    T.eq("a row", table.concat({ row.kind, row.layout, row.priceCol, row.place, row.itemId, row.icon }, " "),
        "cols item 3 out/11176 11176 icon11176")
    T.eq("how many come", TipText(row.tooltip) .. " " .. TipText(block.rows[3].tooltip),
        "About 26 from 10 crafts. Less than 1 from 10 crafts.")
    T.eq("the price's hover", TipText(row.colButtons[3].tooltip), "Auctionator; Click to type your own price")
    row.colButtons[3].onClick()
    T.eq("a click types his own", ui.clicks[1], "price 11176")
    T.eq("the note says the day", panel.note, "price of Dream Dust is from 19 Dec")
    T.eq("no foot", block.foot, nil)
    panel = PanelOf(over, LEGGINGS, { n = 1 })
    T.eq("one craft, and without a house no box", TipText(panel.outcomes.rows[3].tooltip) .. " "
        .. tostring(panel.outcomes.rows[1].colBoxes[3]), "Less than 1 from 1 craft. nil")

    -- a price missing, and one too old: the block is where he can give them
    over = Disenchanting({ scan = { now = now, age = 0 }, materials = { [DUST] = World.market(3000, 4), [ESSENCE] = World.market(4000) } })
    panel = PanelOf(over, LEGGINGS, { houseKey = "eu-pvp Horde" })
    T.eq("none, and too old to count", Text(panel.outcomes.rows[1]) .. ", " .. Text(panel.outcomes.rows[3]),
        "Dream Dust: 75% | 2-5 | [30s] |cffff800017 Dec|r, Small Brilliant Shard: 3% | 1 | [-]")
    T.eq("... grey", Color(panel.outcomes.rows[1].colColors[3]) .. " " .. Color(panel.outcomes.rows[3].colColors[3]), GREY .. " " .. GREY)
    T.check("... no figure to start from", panel.outcomes.rows[1].price == nil and panel.outcomes.rows[3].price == nil)
    T.eq("... the boxes and the note", BoxText(panel.cost) .. " " .. panel.note .. " " .. panel.tooltip[2][1],
        "Disenchants for -; Reagents -; Profit - no price for Small Brilliant Shard no price for Small Brilliant Shard, "
        .. "which it disenchants into: scan the auction house")

    -- several items a craft, and gear that sometimes gives one thing more
    local epic = World.recipe(500, 600, 2, { { 4304, 1 } })
    local function Epic(name)
        return PanelOf(Disenchanting({ recipes = { epic }, judge = { 500 }, facts = { [600] = { sell = 1, bind = 0, quality = 4,
            level = 65, class = 2 } }, materials = { [20725] = World.market(50000) },
            names = { [20725] = "Nexus Crystal", [274030] = name } }), 500, { n = 3 })
    end
    block = Epic("Malleable Essence of Nature").outcomes
    T.eq("always one of two items", Text(block.rows[1]) .. " " .. TipText(block.rows[1].tooltip),
        "Nexus Crystal: 100% | 1 | 5g About 6 from 3 crafts.")
    T.eq("the foot", block.foot, "Sometimes also gives Malleable Essence of Nature. Not counted.")
    T.eq("no foot while its name loads", Epic("item 274030").outcomes.foot, nil)

    for _, mode in ipairs({ "vendor", "auction" }) do
        T.eq(mode .. ": no such block", PanelOf(Disenchanting({ mode = mode }), LEGGINGS).outcomes, nil)
    end
end)

T.section("disenchant: a recipe that is left out", function()
    local function Says(over, id)
        local panel = PanelOf(Disenchanting(over), id, { found = true, houseKey = "eu-pvp Horde" })
        return tostring(panel.note) .. " / " .. ButtonText(panel) .. " / " .. BoxText(panel.cost) .. " / "
            .. (panel.outcomes and #panel.outcomes.rows .. " outcomes" or "none")
    end
    local REST = " / Add 50 to Shopping off add / Disenchants for -; Reagents -; Profit - / "
    T.eq("no gear", Says(nil, VEST), "Wild Leather Vest cannot be disenchanted" .. REST .. "none")
    local bound = { [8212] = { sell = 5000, bind = 1, quality = 2, level = 52, class = 4 } }
    T.eq("bound", Says({ facts = bound }, LEGGINGS),
        "Wild Leather Leggings binds when picked up, and this character has no Enchanting" .. REST .. "none")
    T.eq("under a copper: he can put it right there", Says({ materials = { [DUST] = World.market(0), [ESSENCE] = World.market(0),
        [SHARD] = World.market(1) } }, LEGGINGS),
        "Wild Leather Leggings disenchants into less than one copper at these prices" .. REST .. "3 outcomes")
end)

T.section("disenchant: the notes", function()
    local function Found(over, id)
        return PanelOf(Disenchanting(over), id or LEGGINGS, { n = 1, found = true })
    end
    T.eq("under Min profit", Found({ minLeave = 10000 }).note, "Leaves 19s 55c on average, under your Min profit of 1g")
    T.eq("a loss", Found({ prices = { [4304] = World.market(900) } }).note, "Loses 68s 45c at today's prices, on average")
    local over = { facts = { [8212] = { sell = 11600, bind = 0, quality = 2, level = 52, class = 4 } } }
    T.eq("a vendor pays more", Found(over).note, "A vendor pays 1g 16s, more than disenchanting.")
    local list = V.List(World.state(Disenchanting(over)), {}, {})
    T.check("... no dot for it", not list[1].mark and TipText(list[1].tooltip) == "A vendor pays 1g 16s, more than disenchanting.")
    over.mode = "auction"
    T.check("... only here", not TipText(Found(over).tooltip):find("disenchanting", 1, true))
    local taken = World.market(3000)
    taken.disagree = true
    T.eq("a material two sources disagree on", Found({ materials = { [DUST] = taken, [ESSENCE] = World.market(4000),
        [SHARD] = World.market(20000) } }).note, "prices disagree")
end)

T.section("the button of a recipe in Shopping another way", function()
    local WAYS = { vendor = { "Sell to a vendor", "sold to a vendor" }, auction = { "Sell at auction", "sold at auction" },
        disenchant = { "Disenchant", "disenchanted" } }
    for mode, new in pairs(WAYS) do
        for saved, old in pairs(WAYS) do
            if mode ~= saved then
                local text, tip = V.Resell(mode, saved)
                T.eq(saved .. " to " .. mode, text .. ": " .. tip, new[1] .. ": In Shopping this recipe counts as " .. old[2]
                    .. ". Press to count it as " .. new[2] .. ", with new max prices.")
            end
        end
    end
    local _, rows = World.state()
    local panel = PanelOf(Disenchanting(), LEGGINGS, { order = OrderOf({ [HIDE] = "make" }, { rows[LEGGINGS], 50, "auction" }) })
    T.eq("on the panel", ButtonText(panel) .. ": " .. TipText(panel.button.tooltip), "Disenchant on update: "
        .. "In Shopping this recipe counts as sold at auction. Press to count it as disenchanted, with new max prices.")
    panel = PanelOf(nil, LEGGINGS, { order = OrderOf({ [HIDE] = "make" }, { rows[LEGGINGS], 50, "disenchant" }) })
    T.eq("back to a vendor", ButtonText(panel) .. ": " .. TipText(panel.button.tooltip), "Sell to a vendor on update: "
        .. "In Shopping this recipe counts as disenchanted. Press to count it as sold to a vendor, with new max prices.")
end)

T.section("list: no recipe asks for a price under today's, in every world above", function()
    local seen, bad = { rows = 0, max = 0 }, { under = 0, hidden = 0, add = 0, note = 0 }
    for _, world in ipairs(worlds) do
        local state, byId, listed = world.state, {}, {}
        for _, row in ipairs(state.result.rows) do byId[row.recipe.id] = row end
        for _, desc in ipairs(V.List(state, {}, { folds = { unjudged = true } })) do
            if desc.recipeId then listed[desc.recipeId] = true end
        end
        for id, row in pairs(byId) do
            local reaches = row.group ~= "unjudged" and row.leaves >= state.head.minLeave
            local away = state.hidden and state.hidden.ids[id] and not state.hidden.shown
            local priceless = row.group == "unjudged" and row.reason.kind ~= "noDisenchant"
            if (listed[id] or false) ~= (not away and (reaches or priceless)) then bad.hidden = bad.hidden + 1 end
            local panel = V.Panel(state, row, PanelUi(world.ctx, { n = 1 }))
            if panel.button.enabled and not reaches then bad.add = bad.add + 1 end
            if reaches then
                seen.rows = seen.rows + 1
                -- (Every row with a figure: also what the stock covers, and what is made.)
                for _, line in ipairs(panel.rows) do
                    if line.max and line.price then
                        seen.max = seen.max + 1
                        if line.max < line.price then bad.under = bad.under + 1 end
                    end
                end
                for _, line in ipairs(panel.tooltip) do
                    if line[1]:find("under Min profit", 1, true) then bad.note = bad.note + 1 end
                end
            end
        end
    end
    T.eq("worlds: drawn is what leaves Min profit, or has no price", bad.hidden, 0)
    T.eq("worlds: every max price is at or over today's price", bad.under, 0)
    T.eq("worlds: only such a recipe can be added", bad.add, 0)
    T.eq("worlds: none of them says it is under Min profit", bad.note, 0)
    T.check("worlds: enough was tried", seen.rows > 200 and seen.max > 200, seen.rows .. " " .. seen.max)
end)

T.finish()
