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
loadfile("Modules/Profit/View.lua")("LazyProf", LazyProf)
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
-- Every world the suite judges, for the check of the folds against the panels at the end.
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
            plan = plan or P.Build(row, World.STOCK) }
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
            (row.colSubs[i] and "(" .. row.colSubs[i] .. ")" or "")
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
        for _, note in ipairs(box.notes) do out[i] = out[i] .. " (" .. note.label .. " " .. note.amount .. ")" end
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
    T.eq("columns: auction", Text("auction", "unsold"), "name=Recipe cost=Cost* profit=If sold* unsold=If unsold* by unsold")
    for _, c in ipairs({ { "vendor", "unsold" }, { "auction", "sale" }, { "vendor", nil }, { "vendor", "name" } }) do
        local _, shown = V.Columns(c[1], c[2])
        T.eq("columns: " .. c[1] .. " has no " .. tostring(c[2]), shown, "profit")
    end
    local function Way(mode, sort, reversed) return (select(3, V.Columns(mode, sort, reversed))) end
    T.eq("columns: which way each goes", Way("vendor", "cost") .. " " .. Way("vendor", "sale") .. " " .. Way("vendor", "profit"),
        "up down down")
    T.eq("columns: reversed", Way("vendor", "cost", true) .. " " .. Way("vendor", "profit", true), "down up")
    T.eq("columns: reversed counts only for its own column", Way("auction", "sale", true), "down")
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
    list = V.List(World.state({ minLeave = 3000 }), {}, { folds = { cheaper = true } })
    T.eq("list: under Min profit pale, in its fold", list[2].text .. " " .. Color(list[3].cells[3].color),
        "1 needs cheaper reagents " .. PALE)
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
    T.eq("auction: cells", EntryText(list[3]), "A: 50s / 20s / -10s")
    T.eq("auction: a sale is blue, unsold a loss is red", Color(list[3].cells[2].color) .. ", " .. Color(list[3].cells[3].color),
        BLUE .. ", " .. RED)
    T.eq("auction: sold to a vendor is sure", Color(list[2].cells[2].color) .. ", " .. Color(list[2].cells[3].color),
        GREEN .. ", " .. GREEN)
    T.check("auction: disputed is marked", list[5].mark and TipText(list[5].tooltip) == "prices disagree")
    list = V.List(HandState("auction", { { "A", -5, 5000, 4000 } }), {}, {})
    T.eq("auction: a losing sale is red", Color(list[3].cells[2].color), RED)
end)

T.section("list: the dot is only for what the row does not show", function()
    local LEGGINGS = 10572
    local function Row(o)
        for _, desc in ipairs(V.List(World.state(o), {}, { folds = { cheaper = true, never = true } })) do
            if desc.recipeId == LEGGINGS then return desc end
        end
    end
    local never = Row({ minLeave = 90000000 })
    T.check("dot: none for under Min profit", not never.mark)
    T.check("dot: the tooltip still says it", TipText(never.tooltip):find("under Min profit at any price", 1, true) ~= nil,
        TipText(never.tooltip))
    T.check("dot: none for a price of yesterday", not Row({ prices = { [8171] = World.market(568, 1) } }).mark)
    T.check("dot: one for a price of two days ago", Row({ prices = { [8171] = World.market(568, 2) } }).mark)
end)

-- What the list says: its lines and fold heads "[...]", a fold's state, and the recipes' names.
local function Outline(list)
    local out = {}
    for i, row in ipairs(list) do
        out[i] = row.kind == "entry" and row.text or "[" .. row.text .. "]"
            .. (row.toggle and " " .. row.toggle or "") .. (row.auto and " by itself" or "")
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
    local state = World.state(HisPrices(10000))
    local list, first = V.List(state, {}, {})
    T.eq("filter: 1g", Outline(list), "[Nothing leaves 1g at today's prices.]\n[1 needs cheaper reagents] open by itself\n"
        .. "Wild Leather Leggings\n[1 never reaches 1g] closed")
    T.eq("filter: 1g, the first recipe drawn", first, LEGGINGS)
    T.check("filter: the line is a grey one", list[1].kind == "line" and list[1].note == "none"
        and Color(list[1].color) == GREY and not list[1].onClick)
    T.eq("filter: the fold's own words", TipText(list[4].tooltip),
        "At no auction price of the reagents, each got the way that is cheaper today.")
    T.eq("filter: under Min profit pale", EntryText(list[3]) .. " " .. Color(list[3].cells[3].color),
        "Wild Leather Leggings: 1g 3s 86c / 1g 15s 85c / 11s 99c " .. PALE)

    T.eq("filter: he closed it", Outline(V.List(state, {}, { folds = { cheaper = false } })),
        "[Nothing leaves 1g at today's prices.]\n[1 needs cheaper reagents] closed\n[1 never reaches 1g] closed")
    list = V.List(state, {}, { folds = { cheaper = true, never = true } })
    T.eq("filter: he opened both", Outline(list), "[Nothing leaves 1g at today's prices.]\n[1 needs cheaper reagents] open\n"
        .. "Wild Leather Leggings\n[1 never reaches 1g] open\nWild Leather Vest")

    state = World.state(HisPrices(1000))
    list, first = V.List(state, {}, {})
    T.eq("filter: 10s, the fold closed", Outline(list), "Wild Leather Leggings\n[1 needs cheaper reagents] closed")
    T.eq("filter: 10s, green on top", first .. " " .. Color(list[1].cells[3].color), LEGGINGS .. " " .. GREEN)
    T.eq("filter: 10s, he opened it", Outline(V.List(state, {}, { folds = { cheaper = true } })),
        "Wild Leather Leggings\n[1 needs cheaper reagents] open\nWild Leather Vest")

    list, first = V.List(World.state(HisPrices(50000)), {}, {})
    T.eq("filter: 5g, out of reach", Outline(list) .. " " .. tostring(first),
        "[No recipe with prices can leave 5g.]\n[2 never reach 5g] closed nil")

    state = World.state(HisPrices(10000))
    state.head.loading = 2
    T.eq("filter: no line while loading", V.List(state, {}, {})[1].text, "1 needs cheaper reagents")
end)

T.section("list: no Min profit", function()
    local loses = { recipes = { World.recipe(1, 90, 1, { { 51, 1 } }), World.recipe(2, 91, 1, { { 51, 1 } }) },
        prices = { [51] = World.fixed(900), [4304] = World.market(504) },
        facts = { [90] = { sell = 500, bind = 0 }, [91] = { sell = 400, bind = 0 } } }
    local function Of(judge, mode)
        loses.minLeave, loses.judge, loses.mode = 0, judge, mode
        return Outline(V.List(World.state(loses), {}, {}))
    end
    T.eq("zero: both that earn on top", Outline(V.List(World.state(HisPrices(0)), {}, {})),
        "Wild Leather Leggings\nWild Leather Vest")
    T.eq("zero: one loses", Of({ LEGGINGS, 1 }), "Wild Leather Leggings\n[1 loses money at any price] closed")
    T.eq("zero: two lose, nothing can earn", Of({ 1, 2 }),
        "[No recipe with prices can earn.]\n[2 lose money at any price] closed")
    local dear = HisPrices(0, { judge = { LEGGINGS } })
    dear.prices[4304] = World.market(5000)
    local nothing = "[Nothing earns at today's prices%s]\n[1 needs cheaper reagents] open by itself\nWild Leather Leggings"
    T.eq("zero: nothing earns today", Outline(V.List(World.state(dear), {}, {})), nothing:format("."))
    dear.mode = "auction"
    T.eq("zero: nor at auction", Outline(V.List(World.state(dear), {}, {})), nothing:format(", even if it sells."))
end)

T.section("list: the filter at auction", function()
    local auction = HisPrices(10000, { mode = "auction", sales = { [8212] = World.market(12000) } })
    T.eq("auction: a sale is not sure", V.List(World.state(auction), {}, {})[1].text,
        "Nothing leaves 1g at today's prices, even if it sells.")
    auction.sales[8212] = World.market(30000)
    local list = V.List(World.state(auction), {}, {})
    T.eq("auction: what a sale would leave counts", Outline(list), "Wild Leather Leggings\n[1 never reaches 1g] closed")
end)

T.section("list: a reagent under one copper", function()
    local state, rows, ctx = World.state({ recipes = { World.recipe(1, 90, 1, { { 51, 1 }, { 52, 1 } }) }, judge = { 1 },
        prices = { [51] = World.market(10000), [52] = World.market(1) }, facts = { [90] = { sell = 9000, bind = 0 } } })
    T.eq("copper: the engine's group", rows[1].group .. " " .. rows[1].items[2].payAll, "falls 0")
    T.eq("copper: never in the list", Outline(V.List(state, {}, {})),
        "[No recipe with prices can leave 10s.]\n[1 never reaches 10s] closed")
    local panel = V.Panel(state, rows[1], PanelUi(ctx))
    T.eq("copper: the panel agrees", panel.note .. ", " .. ButtonText(panel),
        "under Min profit at any price, Add 50 to Shopping off add")
end)

T.section("list: a material under one copper, its product bought ready", function()
    local o = HisPrices(10000, { judge = { LEGGINGS } })
    o.prices[8150] = World.market(2)
    local state, rows, ctx = World.state(o)
    T.eq("salt: the engine's way of today has no price for it", rows[LEGGINGS].group, "falls")
    T.eq("salt: still within reach", Outline(V.List(state, {}, {})),
        "[Nothing leaves 1g at today's prices.]\n[1 needs cheaper reagents] open by itself\nWild Leather Leggings")
    local panel = V.Panel(state, rows[LEGGINGS], PanelUi(ctx, { n = 1 }))
    T.check("salt: the panel does not say never", not TipText(panel.tooltip):find("at any price", 1, true), TipText(panel.tooltip))
    T.eq("salt: it can be added", ButtonText(panel), "Add 1 to Shopping on add")
end)

T.section("list: a plan is built once a judgement", function()
    local build, built = P.Build, 0
    P.Build = function(...) built = built + 1 return build(...) end
    local ok, err = pcall(function()
        local o = HisPrices(1000)
        local state = World.state(o)
        V.List(state, {}, {})
        T.eq("once: for the one row that is not decided by its group", built, 1)
        V.List(state, { sort = "cost" }, { folds = { cheaper = true } })
        T.eq("once: a redraw builds none", built, 1)
        V.List(World.state(o), {}, {})
        T.eq("once: a new judgement builds again", built, 2)
    end)
    P.Build = build
    T.check("once: no error", ok, err)
end)

T.section("list: folds", function()
    local many = { { "E1", 2000, 10 }, { "E2", 1500, 20 } }
    for i = 1, 5 do many[#many + 1] = { "C" .. i, 500 - 200 * i, 5000 - i } end
    for i = 1, 90 do many[#many + 1] = { "N" .. i, -i, 5000 - i, nil, { group = "never" } } end
    for i, kind in ipairs({ "noPrice", "loading", "noVendor", "old" }) do
        many[#many + 1] = { "U" .. i, nil, nil, nil, { reason = { kind = kind, itemId = 7, days = 5 } } }
    end
    local state, folded = HandState("vendor", many), {}
    state.head.scan.now = os.time({ year = 2026, month = 12, day = 21, hour = 12 })
    local list = V.List(state, {}, { onFold = function(name) folded[#folded + 1] = name end })
    T.eq("folds: closed, nothing fills up", Outline(list), "E1\nE2\n[5 need cheaper reagents] closed\n"
        .. "[90 never reach 10s] closed\n[4 without a price] closed")
    list[3].onClick(); list[4].onClick(); list[5].onClick()
    T.eq("folds: a click names them", table.concat(folded, " "), "cheaper never unjudged")
    T.check("folds: heads", list[3].kind == "group" and list[3].fold == "cheaper" and list[3].tooltip == nil)
    list = V.List(state, {}, { folds = { cheaper = true, never = true, unjudged = true } })
    T.check("folds: open", #list == 104 and list[4].text == "C1" and list[9].text == "90 never reach 10s"
        and list[10].text == "N1" and list[99].text == "N90")
    T.eq("folds: a loss is red", Color(list[8].cells[3].color), RED)
    T.eq("folds: no figure, never a 0", ListText({ list[101], list[102] }), "U1: - / - / -\nU2: - / - / -")
    T.eq("folds: the reason", TipText(list[101].tooltip),
        "no price for Item 7: scan the auction house, or open the merchant that sells it")
    T.eq("folds: loading is not a missing price", TipText(list[102].tooltip), "loading")
    T.eq("folds: sells to nobody", TipText(list[103].tooltip), "sells to no vendor")
    T.eq("folds: an old price", TipText(list[104].tooltip), "price of Item 7 is 5 days old: scan the auction house")
    list = V.List(state, { sort = "cost" }, { folds = { cheaper = true, never = true } })
    T.eq("folds: every part sorted on its own", table.concat({ list[1].text, list[2].text, list[4].text, list[8].text,
        list[10].text, list[99].text }, " "), "E1 E2 C5 C1 N90 N1")

    local first
    list, first = V.List(HandState("vendor", { { "U" } }), {}, {})
    T.check("folds: nothing drawn, nothing first, no line", Outline(list) == "[1 without a price] closed" and first == nil)
    T.eq("folds: nor by itself with nothing on top", Outline(V.List(HandState("vendor", {
        { "N", -5, 100, nil, { group = "never" } }, { "U" } }), {}, {})),
        "[No recipe with prices can leave 10s.]\n[1 never reaches 10s] closed\n[1 without a price] closed")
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
    "Cured Thick Hide {Buy|MAKE}: 0 | make 100 | 9s 90c | 12s 19c",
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
        "Cured Thick Hide {BUY|Make}: 0 | 100 | 9s 90c | 12s 19c" }, "\n"))
    T.eq("bought: the sums", BoxText(panel.cost), "Vendor pays 57g 92s 50c; Reagents 38g 18s (to buy 34g 57s 50c); "
        .. "Profit 19g 74s 50c (at max prices 5g 1s 50c)")
    panel.rows[3].switch.onWay("make")
    T.eq("bought: the switch goes back", ui.clicks[1], "8172 make")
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
        "Thick Leather: 103 | OK | [5s 4c] | 76c",
        "Wildvine: 0 | 2 | [1s 87c] | 28c",
        "Cured Thick Hide {Buy|MAKE}: 0 | make 2 | [17s 50c] | 1s 48c",
        "  Thick Hide: 0 | 2 | [6s 84c] | 1s 4c",
        "  Deeprock Salt: 18 | OK | [2s 90c] | 44c" }, "\n"))
    T.eq("make: nothing to buy, nothing red", Colors(panel.rows[1]), "none, " .. WHITE .. ", " .. GOLD)
    T.eq("make: too dear", Colors(panel.rows[2]), "none, " .. RED .. ", " .. GOLD)
    T.eq("make: what is made is grey, its max dim", Colors(panel.rows[3]), GREYED .. ", " .. GREYED .. ", " .. DIM)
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
        "Thick Leather: 103 | OK | [5s 4c] | 76c",
        "Wildvine: 0 | 2 | [1s 87c] | 28c",
        "Cured Thick Hide {BUY|Make}: 0 | 2 | [17s 50c] | 1s 48c" }, "\n"))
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
        .. RowOf(panel.rows, "Thick Hide").cols[4] .. " " .. RowOf(panel.rows, "Deeprock Salt").cols[4], "11s 62c 7s 79c 3s 82c")
    T.eq("order: the sums are this recipe's, at the max prices of the table", BoxText(panel.cost),
        "Vendor pays 57g 92s 50c; Reagents 36g 75s (to buy 32g 64s 28c); Profit 21g 17s 50c (at max prices 7g 53s 50c)")
    -- the order's way, and a click that holds until the recipe is added
    panel = PanelOf(nil, LEGGINGS, { order = OrderOf({ [HIDE] = "buy" }, { rows[VEST], 20 }) })
    T.eq("order: its way", RowOf(panel.rows, "Cured Thick Hide").cols[2] .. " " .. panel.ways[HIDE], "100 buy")
    panel = PanelOf(nil, LEGGINGS, { ways = { [HIDE] = "make" }, order = OrderOf({ [HIDE] = "buy" }, { rows[VEST], 20 }) })
    T.eq("order: the way chosen here first", RowOf(panel.rows, "Cured Thick Hide").cols[2] .. " " .. panel.ways[HIDE], "make 100 make")
    -- in the order, only the order's ways count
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
    T.eq("button: in the order", ButtonText(PanelOf(nil, LEGGINGS, { order = Order50() })), "In Shopping off nil")
    T.eq("button: another number", ButtonText(PanelOf(nil, LEGGINGS, { n = 30, order = Order50() })), "Set to 30 on count")
    T.eq("button: sold elsewhere when added", ButtonText(PanelOf(nil, LEGGINGS, { order = Order50("auction") })),
        "Update max prices on update")
    local dearer = { prices = { [4304] = World.market(400) } }
    local panel = PanelOf(dearer, LEGGINGS, { order = Order50() })
    T.eq("button: new prices", ButtonText(panel), "Update max prices on update")
    T.check("button: the order's max stands still, the plan of now goes along", panel.rows[1].cols[4] == "5s 4c"
        and panel.rows[1].cols[3] == "4s" and panel.plan.nodes[1].max ~= 504, panel.rows[1].cols[4])
    T.eq("button: the number goes first", ButtonText(PanelOf(dearer, LEGGINGS, { n = 30, order = Order50() })), "Set to 30 on count")
    panel = PanelOf({ minLeave = 12000 }, LEGGINGS, { order = Order50() })
    T.eq("button: no new figures to take", ButtonText(panel), "In Shopping off nil")
    T.eq("button: cannot leave it", ButtonText(PanelOf({ minLeave = 12000 }, LEGGINGS)), "Add 50 to Shopping off add")
    T.eq("button: a losing recipe can be added", ButtonText(PanelOf({ prices = { [4304] = World.market(900) } }, LEGGINGS)),
        "Add 50 to Shopping on add")
    T.eq("button: a price missing", ButtonText(PanelOf({ prices = { [8153] = false } }, LEGGINGS)), "Add 50 to Shopping off add")

    -- the game's recipe is another one now
    local old = P.Build(rows[LEGGINGS], World.STOCK)
    old.nodes[1].n, old.nodes[1].max = 18, 111
    panel = PanelOf(nil, LEGGINGS, { order = Order50(nil, old) })
    T.eq("button: a changed recipe", ButtonText(panel) .. ", " .. tostring(panel.note),
        "Update max prices on update, recipe changed: update max prices")
    T.eq("button: a changed recipe shows the plan of now", TableText(panel.rows), MADE_TABLE)
    panel = PanelOf({ prices = { [8153] = false } }, LEGGINGS, { order = Order50(nil, old) })
    T.eq("button: changed, and a price missing", ButtonText(panel), "Update max prices off update")
    T.eq("... the price first: without it nothing can be updated", panel.note .. "; " .. panel.tooltip[3][1],
        "no price for Wildvine; recipe changed: update max prices")
end)

T.section("panel: the recipe of a made reagent changed", function()
    local _, rows = World.state()
    local order = OrderOf({ [HIDE] = "make" }, { rows[LEGGINGS], 50 })
    local hide = World.recipe(10482, HIDE, 1, { { 8171, 3 }, { 8150, 1 } }, { name = "Cured Thick Hide" })
    local state, now, ctx = World.state({ recipes = { hide }, prices = { [HIDE] = World.market(3000) } })
    local panel = V.Panel(state, now[LEGGINGS], PanelUi(ctx, { order = order, recipeOf = V.RecipeReader(state) }))
    T.eq("maker changed: the button and the note", ButtonText(panel) .. ", " .. tostring(panel.note),
        "Update max prices on update, recipe changed: update max prices")
    T.eq("maker changed: the plan of now", RowOf(panel.rows, "Thick Hide").cols[2], "300")
    order.picks[1].plan = panel.plan
    panel = V.Panel(state, now[LEGGINGS], PanelUi(ctx, { order = order, recipeOf = V.RecipeReader(state) }))
    T.eq("maker changed: updated", ButtonText(panel) .. ", " .. tostring(panel.note), "In Shopping off nil, nil")

    -- a cooldown noted since: the plan of now buys the hide
    hide.cooldown = true
    state, now, ctx = World.state({ recipes = { hide }, prices = { [HIDE] = World.market(3000) } })
    panel = V.Panel(state, now[LEGGINGS], PanelUi(ctx, { order = order, recipeOf = V.RecipeReader(state) }))
    T.eq("maker on a cooldown: the button and the note", ButtonText(panel) .. ", " .. tostring(panel.note),
        "Update max prices on update, recipe changed: update max prices")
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
        "Update max prices off nil, open Tailoring once to check max prices")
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
        "Update max prices on update, recipe changed: update max prices")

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
    T.check("price: nothing to buy: a tick, no red", row.colChecks[2] and row.cols[2] == "" and row.colButtons[2] == nil
        and Color(row.colColors[3]) == WHITE and row.toBuy == 0)
    row = PanelOf({ stock = { [HIDE] = 100 } }, LEGGINGS).rows[3]
    T.eq("made reagent owned: a tick, and the switch", RowText(row), "Cured Thick Hide {Buy|MAKE}: 100 | OK | 9s 90c | 12s 19c")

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
    T.eq("vendor above the max: no switch, no max", RowText(row), "Cured Thick Hide: 0 | make 100 | 13s | -")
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
        "Reagents bought at the auction house must get 56% cheaper for a craft to leave 10s. Vendor prices do not move.; "
        .. "reagents sell for more than the craft")
    T.eq("note: under Min profit at any price", Notes(Note(Special(nil, nil, { minLeave = 6000 }))), "under Min profit at any price")

    local soul = Special({ cooldown = true }, { { 51, 1 }, { 60, 2 } }, { stock = { [60] = 7 } })
    local panel = Note(soul, { n = 3 })
    T.eq("note: only so many crafts, then the cooldown", Notes(panel), "only 3 crafts: Soul cannot be bought; cooldown")
    T.eq("note: enough for them", RowText(panel.rows[2]) .. ", " .. ButtonText(panel), "Soul: 7 | OK | - | -, Add 3 to Shopping on add")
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
    T.eq("made: units of whole crafts, only making possible", RowText(panel.rows[1]), "Strap: 0 | make 4 | no price | -")
    T.eq("made: the maker's station", TipText(panel.rows[1].tooltip), "needs Tanning Rack")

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
    T.eq("auction: the boxes", BoxText(panel.cost), "If sold 95g; Reagents 36g 75s (to buy 32g 64s 28c); "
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
        "Rugged Leather {Buy|MAKE}: 0 | make 10 | 20s | 26s 19c",
        "  Thick Leather:  |  | 3s 50c | 5s 23c" }, "\n"))
    T.eq("two places: Buy x Price is still to buy", Bought(panel.rows), panel.sum.stillToBuy)
    panel = PanelOf(o, 1, { n = 10, ways = { [8170] = "buy" } })
    T.eq("two places: the one of the way not in use has no row", TableText(panel.rows),
        "Thick Leather: 103 | 57 | 3s 50c | 5s 23c\nRugged Leather {BUY|Make}: 0 | 10 | 20s | 26s 19c")
end)

T.section("a material of a way not taken", function()
    -- 10 Rugged Leather, bought ready at 8s; making it could pay only 2s 20c for Thick Leather
    local o = { recipes = { World.recipe(1, 90, 1, { { 8170, 10 } }), World.recipe(2, 8170, 1, { { 4304, 5 } }) },
        judge = { LEGGINGS, 1 }, prices = { [8170] = World.market(800) }, facts = { [90] = { sell = 12000, bind = 0 } },
        names = { [8170] = "Rugged Leather" } }
    local _, rows = World.state(o)
    local order = OrderOf({}, { rows[LEGGINGS], 50 })
    local panel = PanelOf(o, 1, { n = 1, order = order })
    T.eq("not taken: no row", TableText(panel.rows), "Rugged Leather {BUY|Make}: 0 | 10 | 8s | 11s")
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
        "Cured Thick Hide {Buy|MAKE}: 0 | make 120 | 9s 90c | 11s 62c",
        "  Thick Hide: 0 | 120 | 5s 68c | 7s 79c",
        "  Deeprock Salt: 18 | 102 | 2s 79c | 3s 82c" }, "\n"))
    T.eq("order table: who sets the max", TipText(list[1].colButtons[4].tooltip), "Set by Wild Leather Vest")
    -- the vest may not make its hides: it keeps buying them
    order.picks[2].plan.nodes[3].offer.make = false
    list, sum = TableOf(order)
    T.eq("order table: a recipe that keeps its own way", RowText(list[3]), "Cured Thick Hide {Buy|MAKE}: 0 | make 100(buy 20) | 9s 90c | 11s 62c")
    T.eq("order table: still adds up", Bought(list), sum.stillToBuy)
end)

T.section("random worlds: the table is the sum", function()
    local seed = 7
    local function Random(from, to)
        seed = seed * 16807 % 2147483647
        return from + seed % (to - from + 1)
    end
    local bad, seen = { sum = 0, text = 0, twice = 0, switch = 0, unused = 0, max = 0, red = 0, vendor = 0, atMax = 0 },
        { tables = 0, several = 0, orders = 0, behind = 0, lower = 0, none = 0 }
    -- What is left with every needed unit at the max its row shows (a vendor's price, what an
    -- unbuyable one is counted at); nil when one shows none.
    local function LeftAtShown(panel, row, plan, priceOf)
        local cost, walk = 0, P.Walk({ { plan = plan, n = panel.n } }, panel.ways, nil)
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
        return panel.n * row.S - cost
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
    T.check("random: enough was tried", seen.tables > 2500 and seen.several > 500 and seen.orders > 800
        and seen.behind > 1500 and seen.lower > 300 and seen.none > 20, seen.tables .. " " .. seen.several .. " "
        .. seen.orders .. " " .. seen.behind .. " " .. seen.lower .. " " .. seen.none)
end)

-- How far the prices are from Min profit ----------------------------------------------

local function NoteOf(panel, starts)   -- the tooltip's line that starts so
    for _, line in ipairs(panel.tooltip) do if line[1]:find(starts, 1, true) == 1 then return line[1] end end
    return nil
end
local FAR = "Reagents bought at the auction house must get "
local NEVER = "under Min profit at any price"
local function BoxNote(panel, box) return panel.cost.boxes[box].notes[1] end

T.section("cheaper: his prices, a craft to leave 1g", function()
    local panel = PanelOf(HisPrices(10000), LEGGINGS, { n = 1 })
    T.eq("make: the note", panel.note, "Reagents must get 85% cheaper to leave 1g")
    T.eq("make: in full in the tooltip", NoteOf(panel, FAR),
        FAR .. "85% cheaper for a craft to leave 1g. Vendor prices do not move.")
    T.eq("make: the sums", BoxText(panel.cost), "Vendor pays 1g 15s 85c; Reagents 1g 3s 86c (to buy 17s 42c); "
        .. "Profit 11s 99c (at max prices 1g 17c)")
    panel = PanelOf(HisPrices(10000), LEGGINGS, { n = 1, ways = { [HIDE] = "buy" } })
    T.eq("buy: the note is of the ways shown", panel.note, "Reagents must get 87% cheaper to leave 1g")
    T.eq("buy: the sums", BoxText(panel.cost), "Vendor pays 1g 15s 85c; Reagents 1g 19s 38c (to buy 38s 74c); "
        .. "Profit -3s 53c (at max prices 1g 17c)")
    T.eq("the number of crafts changes nothing", PanelOf(HisPrices(10000), LEGGINGS).note,
        "Reagents must get 85% cheaper to leave 1g")
    T.eq("nor what he owns", PanelOf(HisPrices(10000, { stock = { [4304] = 9999, [8171] = 9999 } }), LEGGINGS).note,
        "Reagents must get 85% cheaper to leave 1g")
    T.eq("reached: no note", PanelOf(HisPrices(1000), LEGGINGS).note, nil)
    T.check("reached with the hide made, not with it bought", PanelOf(HisPrices(1100), LEGGINGS).note == nil
        and PanelOf(HisPrices(1100), LEGGINGS, { ways = { [HIDE] = "buy" } }).note == nil)

    local list = V.List(World.state(HisPrices(10000)), {}, {})
    T.eq("list: in the tooltip of its row", TipText(list[3].tooltip),
        FAR .. "85% cheaper for a craft to leave 1g. Vendor prices do not move.")
    T.check("list: no mark for it", list[3].text == "Wild Leather Leggings" and not list[3].mark)
end)

T.section("cheaper: the edges of the figure", function()
    -- one reagent at `price`, what a vendor pays, and Min profit
    local function Of(price, sell, minLeave, extra)
        local o = { recipes = { World.recipe(1, 90, 1, { { 51, 1 } }) }, judge = { 1 }, stock = {}, minLeave = minLeave,
            prices = { [51] = World.market(price) }, facts = { [90] = { sell = sell, bind = 0 } } }
        for key, value in pairs(extra or {}) do o[key] = value end
        local state, rows, ctx = World.state(o)
        return V.Panel(state, rows[1], PanelUi(ctx, { n = 1 })), V.List(state, {}, { folds = { cheaper = true, never = true } })
    end
    T.eq("a copper short", Of(10000, 19999, 10000).note, "Reagents must get 1% cheaper to leave 1g")
    T.eq("just there", Of(10000, 20000, 10000).note, nil)
    T.eq("one percent to the copper", Of(10000, 19900, 10000).note, "Reagents must get 1% cheaper to leave 1g")
    T.eq("a copper more", Of(10000, 19899, 10000).note, "Reagents must get 2% cheaper to leave 1g")
    T.eq("99 percent", Of(10000, 10100, 10000).note, "Reagents must get 99% cheaper to leave 1g")
    T.eq("half a percent left", Of(10000, 10050, 10000).note, "Reagents must get over 99% cheaper to leave 1g")
    -- 490 of 500 too much: 98 percent to the copper
    local panel, list = Of(500, 539, 529)
    T.eq("an even figure is not rounded away", panel.note, "Reagents must get 98% cheaper to leave 5s 29c")
    T.check("... nor in the list", TipText(list[#list].tooltip):find(" 98% ", 1, true) ~= nil, TipText(list[#list].tooltip))

    T.eq("no Min profit", Of(10000, 5000, 0).note, "Reagents must get 50% cheaper to break even")
    T.eq("no Min profit: in full", NoteOf(Of(10000, 5000, 0), FAR),
        FAR .. "50% cheaper for a craft to break even. Vendor prices do not move.")
    local sales = { mode = "auction", sales = { [90] = World.market(10000) } }   -- 9500 after the cut
    T.eq("no Min profit, at auction", Of(19000, 5000, 0, sales).note,
        "Reagents must get 50% cheaper to break even if it sells")
end)

T.section("cheaper: at auction", function()
    local o = HisPrices(10000, { mode = "auction", sales = { [8212] = World.market(15000) } })   -- 14250 after the cut
    local panel = PanelOf(o, LEGGINGS, { n = 1 })
    T.eq("a sale is not sure", panel.cost.boxes[1].caption .. ": " .. panel.note,
        "If sold: Reagents must get 60% cheaper to leave 1g if it sells")
    T.eq("in full", NoteOf(panel, FAR), FAR .. "60% cheaper for a craft to leave 1g if it sells. Vendor prices do not move.")
    o.sales[8212] = World.market(6000)
    panel = PanelOf(o, LEGGINGS, { n = 1 })
    T.eq("a vendor pays more: sure", panel.cost.boxes[1].caption .. ": " .. panel.note,
        "Vendor pays: Reagents must get 85% cheaper to leave 1g")
    T.check("the list says it the same way", not TipText(V.List(World.state(o), {}, {})[3].tooltip):find("sells", 1, true))
end)

T.section("cheaper: a recipe in the order", function()
    local _, low = World.state(HisPrices(1000))
    local _, high = World.state(HisPrices(10000))
    local both = { [HIDE] = "make" }
    local PERCENT = "Reagents must get 85% cheaper to leave 1g"
    local function Of(row, over)
        local ui = { order = OrderOf(over and over.ways or both, { row, 50, over and over.mode }), n = over and over.n }
        local panel = PanelOf(HisPrices(10000), LEGGINGS, ui)
        return ButtonText(panel) .. ": " .. tostring(NoteOf(panel, FAR) and panel.note)
    end
    T.eq("max prices of now", Of(high[LEGGINGS]), "In Shopping off nil: " .. PERCENT)
    T.eq("another number", Of(high[LEGGINGS], { n = 30 }), "Set to 30 on count: " .. PERCENT)
    T.eq("the order's way", Of(high[LEGGINGS], { ways = { [HIDE] = "buy" } }),
        "In Shopping off nil: Reagents must get 87% cheaper to leave 1g")
    T.eq("max prices of another Min profit", Of(low[LEGGINGS]), "Update max prices on update: nil")
    T.eq("... not while another number is typed either", Of(low[LEGGINGS], { n = 30 }), "Set to 30 on count: nil")
    T.eq("added to be sold another way", Of(high[LEGGINGS], { mode = "auction" }), "Update max prices on update: nil")

    local old = P.Build(high[LEGGINGS], World.STOCK)
    old.nodes[1].n = 18
    local panel = PanelOf(HisPrices(10000), LEGGINGS, { order = OrderOf(both, { high[LEGGINGS], 50, nil, old }) })
    T.check("a changed recipe", panel.note == "recipe changed: update max prices" and not NoteOf(panel, FAR))
    local state, rows, ctx = World.state(HisPrices(10000))
    panel = V.Panel(state, rows[LEGGINGS], PanelUi(ctx, { order = OrderOf(both, { high[LEGGINGS], 50 }), recipeOf = function(id)
        if id == 10482 then return false, "Tailoring" end
        return V.RecipeReader(state)(id)
    end }))
    T.check("a maker not read", panel.note == "open Tailoring once to check max prices" and not NoteOf(panel, FAR))
end)

T.section("cheaper: its place among the notes", function()
    local now = os.time({ year = 2026, month = 12, day = 21, hour = 12 })
    local PERCENT = "Reagents must get 85% cheaper to leave 1g"
    local function Of(age, extra)
        local o = HisPrices(10000, { scan = { now = now, age = 0 } })
        o.prices[8171] = World.market(684, age)
        for key, value in pairs(extra or {}) do o[key] = value end
        return PanelOf(o, LEGGINGS, { n = 1 })
    end
    T.eq("a price two days old goes first", Of(2).note, "price of Thick Hide is from 19 Dec")
    T.check("... and the percent is still told", NoteOf(Of(2), FAR))
    local panel = Of(1)
    T.eq("a price of yesterday goes after it", panel.note, PERCENT)
    T.eq("... and is still told", panel.tooltip[3][1], "price of Thick Hide is from 20 Dec")
    panel = PanelOf(HisPrices(10000, { prices = { [4304] = false } }), LEGGINGS)
    T.check("no price: no percent", panel.note == "no price for Thick Leather" and not NoteOf(panel, FAR))

    local soul = { recipes = { World.recipe(1, 90, 1, { { 51, 1 }, { 60, 2 } }, { cooldown = true }) }, judge = { 1 },
        stock = { [60] = 7 }, minLeave = 4500, prices = { [51] = World.market(1000) },
        facts = { [90] = { sell = 5000, bind = 0 }, [60] = { sell = 40, bind = 1 } }, names = { [51] = "Hide", [60] = "Soul" } }
    panel = PanelOf(soul, 1, { n = 4 })
    local texts = {}
    for i = 2, #panel.tooltip do texts[#texts + 1] = panel.tooltip[i][1] end
    -- (5000 - 4500 - 2 x 40 leaves 420 for a hide of 1000)
    T.eq("after the crafts the stock allows, before the rest", table.concat(texts, "; "),
        "only 3 crafts: Soul cannot be bought; " .. FAR .. "58% cheaper for a craft to leave 45s. Vendor prices do not move.; cooldown")
end)

T.section("cheaper: not for what never reaches it", function()
    local panel = PanelOf(HisPrices(10000), VEST)
    T.eq("never: the panel", panel.note .. ", " .. tostring(NoteOf(panel, FAR)), NEVER .. ", nil")
    local copper = { recipes = { World.recipe(1, 90, 1, { { 51, 1 }, { 52, 1 } }) }, judge = { 1 },
        prices = { [51] = World.market(10000), [52] = World.market(1) }, facts = { [90] = { sell = 9000, bind = 0 } } }
    panel = PanelOf(copper, 1)
    T.eq("under one copper: the panel", panel.note .. ", " .. tostring(NoteOf(panel, FAR)), NEVER .. ", nil")
    local list = V.List(World.state(copper), {}, { folds = { never = true } })
    T.eq("under one copper: its row says what the fold says", list[2].fold .. ": " .. list[3].tooltip[1][1], "never: " .. NEVER)
    T.check("under one copper: no mark for it", not list[3].mark)
end)

T.section("cheaper: vendor prices, makers of two", function()
    -- the thread is a vendor's: its 2 x 4050 stand still
    local panel = PanelOf({ recipes = { World.recipe(1, 90, 1, { { 51, 10 }, { 53, 2 } }) }, judge = { 1 }, minLeave = 10000,
        prices = { [51] = World.market(1000), [53] = World.fixed(4050) }, facts = { [90] = { sell = 21100, bind = 0 } } }, 1)
    T.eq("a vendor's thread stands still", panel.note, "Reagents must get 70% cheaper to leave 1g")
    -- a strap is half a craft of its maker: one craft of the recipe buys two hides and leaves a strap over
    local straps = { recipes = { World.recipe(1, 90, 1, { { 50, 1 } }), World.recipe(2, 50, 2, { { 51, 1 } }) }, judge = { 1 },
        stock = {}, minLeave = 1000, prices = { [51] = World.market(1000) }, facts = { [90] = { sell = 1200, bind = 0 } } }
    panel = PanelOf(straps, 1, { n = 1 })
    T.eq("two at a time: by the whole batch", panel.step .. " " .. panel.note, "2 Reagents must get 60% cheaper to leave 10s")
end)

T.section("cheaper: the engine's figure, in every world above", function()
    local R = LazyProf.ProfitReport
    local seen, bad = { own = 0, other = 0, fixed = 0, batch = 0 }, { room = 0, list = 0, silent = 0, enough = 0, less = 0 }
    local first
    local function Percent(text)
        if not text then return nil end
        return text:find("over 99%", 1, true) and 100 or tonumber(text:match("must get (%d+)%%"))
    end
    for _, world in ipairs(worlds) do
        local state, tips = world.state, {}
        for _, desc in ipairs(V.List(state, {}, { folds = { cheaper = true, never = true } })) do
            if desc.recipeId then tips[desc.recipeId] = desc end
        end
        for _, row in ipairs(state.result.rows) do
            if row.group == "falls" then
                for _, way in ipairs({ "none", "buy", "make" }) do
                    local ways = {}
                    if way ~= "none" then for item in pairs(World.NAMES) do ways[item] = way end end
                    for item = 1, 5 do ways[item] = way ~= "none" and way or nil end
                    local panel = V.Panel(state, row, PanelUi(world.ctx, { n = 1, ways = ways }))
                    local percent, own = Percent(NoteOf(panel, FAR)), true
                    for _, node in ipairs(panel.plan and panel.plan.nodes or {}) do
                        if P.Way(node, panel.ways) ~= node.way then own = false end
                    end
                    if panel.plan and panel.plan.can then
                        if own then
                            seen.own = seen.own + 1
                            if row.F_b > 0 then seen.fixed = seen.fixed + 1 end
                            if row.batch > 1 then seen.batch = seen.batch + 1 end
                            -- (The report divides first: where the percent comes out even it can
                            -- say one more. 10000 that must fall by 100: 2% there, 1% here.)
                            local even = 100 * (row.M_b + row.F_b + row.Z_b - row.S_b) % row.M_b == 0
                            local room = -R.PercentValue(row.room)
                            if percent ~= room and not (even and percent == room - 1) then
                                bad.room = bad.room + 1
                                first = first or tostring(percent) .. " for " .. -R.PercentValue(row.room)
                            end
                            if Percent(TipText(tips[row.recipe.id].tooltip)) ~= percent then bad.list = bad.list + 1 end
                        else
                            seen.other = seen.other + 1
                        end
                        -- by the sums themselves: so much cheaper is enough, a percent less is not
                        local priceOf, factor = World.priceNow(world.ctx), nil
                        local function Leaves()
                            local n = P.Batch(panel.plan, panel.ways)
                            local sum = P.Sum({ { plan = panel.plan, n = n, sale = { S = row.S, vendorS = row.vendorS } } },
                                panel.ways, nil, function(itemId)
                                    local price, kind = priceOf(itemId)
                                    if price and kind == "market" then price = price * factor end
                                    return price, kind
                                end)
                            return sum.profit and sum.profit - n * state.head.minLeave
                        end
                        if percent then
                            factor = (100 - percent) / 100
                            if percent < 100 and Leaves() < -1e-6 then bad.enough = bad.enough + 1 end
                            factor = (101 - percent) / 100
                            if Leaves() > 1e-6 then bad.less = bad.less + 1 end
                        else
                            factor = 1
                            if (Leaves() or 0) < 0 then bad.silent = bad.silent + 1 end
                        end
                    end
                end
            end
        end
    end
    T.eq("figure: the engine's with the engine's ways", bad.room .. " " .. tostring(first), "0 nil")
    T.eq("figure: the list row's is the panel's", bad.list, 0)
    T.eq("figure: always there when a craft leaves too little", bad.silent, 0)
    T.eq("figure: so much cheaper is enough", bad.enough, 0)
    T.eq("figure: a percent less is not", bad.less, 0)
    T.check("figure: enough was tried", seen.own > 300 and seen.other > 50 and seen.fixed > 30 and seen.batch > 30,
        seen.own .. " " .. seen.other .. " " .. seen.fixed .. " " .. seen.batch)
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

T.section("the folds and the panels agree, in every world above", function()
    local NOTE = "under Min profit at any price"
    local seen, bad = { cheaper = 0, never = 0 }, { cheaper = 0, never = 0, line = 0 }
    for _, world in ipairs(worlds) do
        local state, byId = world.state, {}
        for _, row in ipairs(state.result.rows) do byId[row.recipe.id] = row end
        local list, fold = V.List(state, {}, { folds = { cheaper = true, never = true } }), nil
        for _, desc in ipairs(list) do
            if desc.kind ~= "entry" then
                fold = desc.fold
                if desc.text:find(" 0c", 1, true) then bad.line = bad.line + 1 end
            elseif fold == "cheaper" or fold == "never" then
                local row = byId[desc.recipeId]
                local panel = V.Panel(state, row, PanelUi(world.ctx, { n = 1 }))
                local says = false
                for _, line in ipairs(panel.tooltip) do says = says or line[1] == NOTE end
                seen[fold] = seen[fold] + 1
                if says ~= (fold == "never") then bad[fold] = bad[fold] + 1 end
            end
        end
    end
    T.eq("agree: no panel of what needs cheaper reagents says never", bad.cheaper, 0)
    T.eq("agree: every panel of what never reaches it says so", bad.never, 0)
    T.eq("agree: no 0c in a line or a fold", bad.line, 0)
    T.check("agree: enough was tried", seen.cheaper > 200 and seen.never > 200, seen.cheaper .. " " .. seen.never)
end)

T.finish()
