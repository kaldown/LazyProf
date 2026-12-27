-- scripts/test_profit_order_view.lua
--
-- The shopping order as data: its three sums, its recipes and its reagents, held
-- against the leggings and vests of scripts/lib/profitworld.lua, and against random
-- orders.

-- Run from the addon root:  lua5.1 scripts/test_profit_order_view.lua

package.path = "./?.lua;" .. package.path
local T = require("scripts.lib.check").new()
local World = require("scripts.lib.profitworld")

local LazyProf = {}
for _, file in ipairs({ "Core/Constants.lua", "Modules/Guide/Text.lua", "Modules/Profit/Report.lua",
    "Modules/Profit/Engine.lua", "Modules/Profit/Plan.lua", "Modules/Profit/Unlearned.lua",
    "Modules/Profit/View.lua", "Modules/Profit/OrderView.lua" }) do
    assert(loadfile(file))("LazyProf", LazyProf)
end
local OV, P = LazyProf.ProfitOrderView, LazyProf.ProfitPlan
date = date or os.date   -- a global of the game

local LEGGINGS, VEST, HIDE = 10572, 10544, 8172
local GREEN, PALE, RED, BLUE = "0.4 1 0.4", "1 0.85 0.45", "1 0.3 0.3", "0.45 0.75 1"
local WHITE = "1 1 1"
local function Color(c) return c and table.concat(c, " ", 1, 3) or "none" end

-- An order as the order module hands it out: { id, n, mode } each, with the plans of
-- `rows` (the judged rows of the day it was made).
local function OrderOf(rows, ways, ...)
    local order = { version = 1, picks = {}, ways = ways }
    for i, entry in ipairs({ ... }) do
        local row = rows[entry[1]]
        order.picks[i] = { id = entry[1], name = row.recipe.name, n = entry[2], mode = entry[3] or "vendor", at = 0,
            plan = P.Build(row, World.STOCK) }
    end
    return order
end
local function Both()   -- the picture: 50 leggings and 20 vests, hides made
    local _, rows = World.state()
    return OrderOf(rows, { [HIDE] = "make" }, { LEGGINGS, 50 }, { VEST, 20 })
end

-- What the order is drawn with in the world of `overrides`; `over` lies over the ctx.
local function Drawn(order, overrides, over, state)
    local judged, _, world = World.state(overrides)
    local clicks = {}
    local ctx = { priceOf = World.priceNow(world), stock = world.stock, nameOf = judged.head.names,
        icon = function(itemId) return "icon" .. itemId end, recipeOf = function(id) return world.recipes[id] end,
        onCount = function(id, n) clicks[#clicks + 1] = "count " .. id .. " " .. n end,
        onRemove = function(id) clicks[#clicks + 1] = "remove " .. id end,
        onWay = function(itemId, way) clicks[#clicks + 1] = itemId .. " " .. way end,
        onUpdate = function(id, plan, mode) clicks[#clicks + 1] = { id = id, plan = plan, mode = mode } end }
    for key, value in pairs(over or {}) do ctx[key] = value end
    return OV.Build(order, state or judged, ctx), clicks, ctx
end

local function BoxText(cost)
    local out = {}
    for i, box in ipairs(cost.boxes) do
        out[i] = box.caption .. " " .. box.amount
        for _, note in ipairs(box.notes) do out[i] = out[i] .. " (" .. note.label .. " " .. note.amount .. ")" end
    end
    return table.concat(out, "; ")
end
local function BoxColors(cost)
    return Color(cost.boxes[1].amountColor) .. ", " .. Color(cost.boxes[3].amountColor)
end
local function PickText(picks)
    local out = {}
    for i, row in ipairs(picks) do
        out[i] = row.text .. " x" .. row.stepper.value .. (row.tag and " [" .. row.tag .. "]" or "")
            .. (row.sub and " !" .. row.sub or "")
    end
    return table.concat(out, "; ")
end
local function Each(data)
    local out = {}
    for i, row in ipairs(data.picks) do out[i] = (row.info or "none"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
    return table.concat(out, "; ")
end
local function Column(rows, i)
    local out = {}
    for r, row in ipairs(rows) do out[r] = row.cols[i] end
    return table.concat(out, ", ")
end

local function Bare(text) return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
-- The rows of an item's table or of the total: a box in [ ], a tick as OK.
local function Lines(rows)
    local out = {}
    for i, row in ipairs(rows) do
        local cells = {}
        for c, text in ipairs(row.cols) do
            if row.colBoxes[c] then text = "[" .. text .. "]" end
            cells[c] = text .. (row.colChecks[c] and "OK" or "")
                .. (row.colSubs[c] and "(" .. Bare(row.colSubs[c]) .. ")" or "")
        end
        out[i] = ("  "):rep(row.indent or 0) .. row.text
            .. (row.switch and (row.switch.way == "make" and " {Buy|MAKE}" or " {BUY|Make}") or "")
            .. ": " .. table.concat(cells, " | ")
    end
    return table.concat(out, "\n")
end

local PICTURE = table.concat({
    "Thick Leather: 1040 | 103 | buy 937 | 3s 50c | 4s 80c",
    "Wildvine: 140 | 0 | buy 140 | 28c | 38c",
    "Thick Hide: 120 | 0 | buy 120 | 5s 68c | 7s 79c",
    "Deeprock Salt: 120 | 18 | buy 102 | 2s 79c | 3s 82c",
    "Cured Thick Hide: 120 | 0 | make 120 | - | -" }, "\n")
local COUNTS = "buy 937, buy 140, buy 120, buy 102, make 120"
local MAXES = "4s 80c, 38c, 7s 79c, 3s 82c, -"
local NO_SUM = "Vendor pays -; Reagents -; Profit -"

T.section("50 leggings and 20 vests", function()
    local data, clicks = Drawn(Both())
    T.eq("sums", BoxText(data.cost), "Vendor pays 73g 92s 90c; Reagents 46g 95s 60c (to buy 42g 84s 88c); "
        .. "Profit 26g 97s 30c (at max prices 9g 54s 50c)")
    T.eq("sums: colours", BoxColors(data.cost), GREEN .. ", " .. GREEN)
    T.check("sums: the profit in a plain box", data.cost.boxes[3].strong and data.cost.boxes[3].plain)
    T.eq("reagents", Lines(data.total.rows), PICTURE)
    T.eq("recipes", PickText(data.picks), "Wild Leather Leggings x50; Wild Leather Vest x20")
    T.eq("number for the tab", data.count, 2)
    T.eq("not empty", data.empty, nil)
    T.eq("the title of the max prices", data.total.titles[6].tooltip[1],
        "The most to pay for one, so that a craft still leaves the Min profit it was added with.")

    local row = data.picks[1]
    T.check("a recipe's row", row.kind == "picked" and row.recipeId == LEGGINGS and row.itemId == 8212
        and row.icon == "icon8212" and row.stepper.step == 1 and row.action.text == "Remove")
    row.stepper.onChange(49)
    data.picks[2].action.onClick()
    data.materials[2].rows[3].switch.onWay("buy")
    T.eq("clicks", table.concat(clicks, "; "), "count 10572 49; remove 10544; 8172 buy")
end)

local function RowOf(rows, name)
    for _, row in ipairs(rows) do if row.text == name then return row end end
end
local function Tip(row, c)
    local out = {}
    for i, line in ipairs(row.colButtons[c] and row.colButtons[c].tooltip or {}) do out[i] = line[1] end
    return table.concat(out, "; ")
end
local FEWER = "Fewer than listed above: some of what it makes is there already."

T.section("each item with its own materials", function()
    local data, clicks = Drawn(Both(), nil, { houseKey = "h", onPrice = function() end,
        onWay = function(itemId, way, id) error(itemId .. " " .. way .. " " .. id, 0) end })
    T.eq("the leggings", Lines(data.materials[1].rows), table.concat({
        "Thick Leather: 16 | 800 | 3s 50c",
        "Wildvine: 2 | 100 | 28c",
        "Cured Thick Hide {Buy|MAKE}: 2 | 100 | 9s 90c(make 8s 47c)",
        "  Thick Hide: 2 | 100 | 5s 68c",
        "  Deeprock Salt: 2 | 100 | 2s 79c" }, "\n"))
    T.eq("the vest", Lines(data.materials[2].rows), table.concat({
        "Thick Leather: 12 | 240 | 3s 50c",
        "Wildvine: 2 | 40 | 28c",
        "Cured Thick Hide {Buy|MAKE}: 1 | 20 | 9s 90c(make 8s 47c)",
        "  Thick Hide: 1 | 20 | 5s 68c",
        "  Deeprock Salt: 1 | 20 | 2s 79c" }, "\n"))
    local titles = {}
    for i, title in ipairs(data.materials[2].titles) do titles[i] = title.text end
    T.eq("titles", table.concat(titles, ", "), "Material, for 1, for 20, Price")
    local row = data.materials[2].rows[3]
    T.check("whose row", row.layout == "item" and row.recipeId == VEST and row.itemId == HIDE and row.priceCol == 3)
    local ok, said = pcall(row.switch.onWay, "buy")
    T.eq("a click says for which item", said, "8172 buy 10544")
    T.eq("no other click", #clicks, 0)
    T.eq("no price to type here", row.colButtons[3].onClick, nil)
    T.eq("a dear reagent is not red here", Color(Drawn(Both(), { prices = { [4304] = World.market(540) } })
        .materials[1].rows[1].colColors[3]), WHITE)
    T.check("the names stand out", Color(data.picks[1].color) == "1 0.82 0")
end)

T.section("one total to buy", function()
    local boxed = { houseKey = "h", onPrice = function() end }
    local order = Both()
    local data = Drawn(order, nil, boxed)
    T.eq("hides made", Lines(data.total.rows), table.concat({
        "Thick Leather: 1040 | 103 | buy 937 | [3s 50c] | 4s 80c",
        "Wildvine: 140 | 0 | buy 140 | [28c] | 38c",
        "Thick Hide: 120 | 0 | buy 120 | [5s 68c] | 7s 79c",
        "Deeprock Salt: 120 | 18 | buy 102 | [2s 79c] | 3s 82c",
        "Cured Thick Hide: 120 | 0 | make 120 | - | -" }, "\n"))
    T.eq("for whom", Tip(data.total.rows[1], 1), "Wild Leather Leggings: 800; Wild Leather Vest: 240")
    T.eq("who sets the max", Tip(data.total.rows[1], 5), "Set by Wild Leather Vest")
    local titles = {}
    for i, title in ipairs(data.total.titles) do titles[i] = title.text end
    T.eq("titles", table.concat(titles, " ") .. " " .. data.total.titlesSorted, "Material Need Have To do Price Max price max")
    T.check("its layout", data.total.rows[1].layout == "total" and data.total.rows[1].priceCol == 4 and data.total.rows[1].goldCol == 5)

    order.ways = { [HIDE] = "buy" }
    data = Drawn(order, nil, boxed)
    T.eq("hides bought", Lines(data.total.rows), table.concat({
        "Thick Leather: 1040 | 103 | buy 937 | [3s 50c] | 4s 80c",
        "Wildvine: 140 | 0 | buy 140 | [28c] | 38c",
        "Cured Thick Hide: 120 | 0 | buy 120 | [9s 90c] | 11s 62c" }, "\n"))
    T.check("the items follow", Lines(data.materials[1].rows):find("{BUY|Make}: 2 | 100", 1, true)
        and not Lines(data.materials[1].rows):find("Salt", 1, true))
    T.eq("too dear in red", Color(RowOf(Drawn(Both(), { prices = { [4304] = World.market(540) } }).total.rows,
        "Thick Leather").colColors[4]), RED)

    -- some of what is made is owned
    data = Drawn(Both(), { stock = { [HIDE] = 110 } })
    T.eq("110 hides owned", Lines({ RowOf(data.total.rows, "Cured Thick Hide"), RowOf(data.total.rows, "Thick Hide") }),
        "Cured Thick Hide: 120 | 110 | make 10 | - | -\nThick Hide: 10 | 0 | buy 10 | 5s 68c | 7s 79c")
    T.eq("... for whom", Tip(RowOf(data.total.rows, "Cured Thick Hide"), 1),
        "Wild Leather Leggings: 100; Wild Leather Vest: 20")
    T.eq("... and why fewer", Tip(RowOf(data.total.rows, "Thick Hide"), 1), "Wild Leather Vest: 10; " .. FEWER)
    T.check("... the items say what they take", Lines(data.materials[1].rows):find("  Thick Hide: 2 | 100", 1, true))
    data = Drawn(Both(), { stock = { [HIDE] = 120 } })
    T.eq("all hides owned: no materials", RowOf(data.total.rows, "Thick Hide"), nil)
    T.eq("all owned: the number and a tick", Lines({ Drawn(Both(), { stock = { [4304] = 2000 } }).total.rows[1] }),
        "Thick Leather: 1040 | 2000 | OK | 3s 50c | 4s 80c")

    -- a maker that gives three
    do
        local maker = World.recipe(901, 900, 3, { { 4304, 1 } }, { name = "Maker" })
        local user = World.recipe(902, 8212, 1, { { 900, 1 } }, { name = "User" })
        local world = { recipes = { maker, user }, judge = { 902 }, stock = {}, names = { [900] = "Part" } }
        local _, rows = World.state(world)
        data = Drawn(OrderOf(rows, { [900] = "make" }, { 902, 6 }), world)
        T.eq("a share for one, whole crafts for all", Lines(data.materials[1].rows),
            "Part: 1 | 6 | no price(make 1s 17c)\n  Thick Leather: 0.33 | 2 | 3s 50c")
        T.eq("... in the total", data.total.rows[1].need, 2)
    end
end)

T.section("what to do for each", function()
    local LEATHER, NAME = 4304, { [4304] = "Thick Leather", [HIDE] = "Cured Thick Hide" }
    local ORANGE, VIOLET, FETCH = "1 0.5 0", "0.8 0.65 1", BLUE
    -- The row of an item with this much of it owned, and nothing else.
    local function Row(itemId, owned, where)
        local data = Drawn(Both(), { stock = { [itemId] = owned } }, { breakdown = where and { [itemId] = where } })
        return RowOf(data.total.rows, NAME[itemId]), data
    end
    local function Cells(row) return (Lines({ row }):gsub("^.-: ", ""):gsub("^(.- | .- | .-) |.*$", "%1")) end
    local function Leather(owned, where) return Cells(Row(LEATHER, owned, where)) end
    local one = { bags = 1000, alts = { ["Bank Kaldown-PvP"] = { bags = 30, bank = 10 } } }
    local two = { bags = 1000, alts = { ["Aa-PvP"] = { bags = 10 }, ["Bb-PvP"] = { mail = 30 } } }

    T.eq("in the bank", Leather(1040, { bags = 1000, bank = 40 }), "1040 | 1040 | bank 40")
    T.eq("enough in the bags, more in the bank", Leather(2000, { bags = 1040, bank = 960 }), "1040 | 2000 | OK")
    T.eq("not known where", Leather(1040), "1040 | 1040 | OK")
    T.eq("on an alt, wherever there", Leather(1040, one), "1040 | 1040 | alt 40(Bank Kaldown)")
    T.eq("on two alts", Leather(1040, two), "1040 | 1040 | alt 40")
    T.eq("the alt with the most first", Leather(1020, { bags = 1000, bank = 0,
        alts = { ["Aa-PvP"] = { bags = 5 }, ["Bb-PvP"] = { mail = 15 } } }), "1040 | 1020 | buy 20(alt 20)")
    T.eq("in his auctions", Leather(1040, { bags = 1000, auctions = 40 }), "1040 | 1040 | your auctions 40")
    T.eq("in the guild bank", Leather(1040, { bags = 1000, guildBank = 40 }), "1040 | 1040 | guild bank 40")
    T.eq("three steps: one under the first", Leather(300, { bags = 100, bank = 150, mail = 50 }), "1040 | 300 | buy 740(bank 150 ...)")
    T.eq("more than three", Leather(300, { bags = 100, bank = 50, mail = 50, guildBank = 50, auctions = 20,
        alts = { ["Aa-PvP"] = { bags = 30 } } }), "1040 | 300 | buy 740(bank 50 ...)")
    T.eq("only as many as it takes", Leather(1500, { bags = 1000, bank = 30, mail = 470 }), "1040 | 1500 | bank 30(mail 10)")
    local hides = Row(HIDE, 110, { bags = 100, bank = 10 })
    T.eq("some there, the rest to make", Cells(hides), "120 | 110 | bank 10(make 10)")
    local all, data = Row(HIDE, 120, { bags = 120 })
    T.eq("all made already", Cells(all), "120 | 120 | OK")
    T.eq("... and nothing to make them of", RowOf(data.total.rows, "Thick Hide"), nil)

    local row = Row(LEATHER, 1030, { bags = 1000, bank = 10 })
    T.eq("units nobody knows the place of count as in the bags", Cells(row) .. ", " .. row.toGet, "1040 | 1030 | buy 10(bank 10), 10")
    T.eq("the numbers", hides.need .. " " .. hides.have .. " " .. hides.toBuy .. " " .. hides.toGet .. " " .. hides.toMake
        .. " " .. tostring(hides.price) .. " " .. tostring(hides.max), "120 110 0 10 10 nil nil")
    T.eq("only made: no price in white or gold", Color(hides.colColors[4]) .. ", " .. Color(hides.colColors[5]), "0.7 0.7 0.7, 0.7 0.7 0.7")
    T.eq("fetch is blue", Color(hides.colColors[3]), FETCH)
    T.eq("a second step in its own colour", hides.colSubs[3], "|cffcca6ffmake 10|r")
    T.eq("one step: the small line keeps its grey", Row(LEATHER, 1040, one).colSubs[3], "Bank Kaldown")
    T.eq("buy is white", Color(Row(LEATHER, 0).colColors[3]), WHITE)
    T.eq("make is violet", Color(Row(HIDE, 0).colColors[3]), VIOLET)

    local BAGS = "Only what is in your bags can be crafted with."
    local function Said(...) return Tip(Row(...), 3) end
    T.eq("said: bank", Said(LEATHER, 1040, { bags = 1000, bank = 40 }), "Take 40 from your bank.; " .. BAGS)
    T.eq("said: alts", Said(LEATHER, 1040, two), "Get 30 from Bb.; Get 10 from Aa.; " .. BAGS)
    T.eq("said: everything", Said(LEATHER, 300, { bags = 100, bank = 50, mail = 50, guildBank = 50, auctions = 20,
        alts = { ["Aa-PvP"] = { bags = 30 } } }), "Buy 740.; Take 50 from your bank.; Take 50 out of your mail.; "
        .. "Take 50 from the guild bank.; Get 30 from Aa.; Cancel your own auctions: 20.; " .. BAGS)
    T.eq("said: make", Said(HIDE, 0), "Make 120 yourself: 120 crafts.; One craft takes 1 x Thick Hide, 1 x Deeprock Salt.")
    T.eq("said: a tick", Said(LEATHER, 1040), "All of it is in your bags.")
    local order = Both()
    for _, pick in ipairs(order.picks) do pick.plan.nodes[3].make.needs = { "Tanning Rack" } end
    T.eq("said: where to make it", Tip(RowOf(Drawn(order).total.rows, "Cured Thick Hide"), 3),
        "Make 120 yourself: 120 crafts.; One craft takes 1 x Thick Hide, 1 x Deeprock Salt.; Needs Tanning Rack.")
    T.eq("said: the title", table.concat(data.total.titles[4].tooltip, "; "), "What is left to do for it.; A tick: all of it is in your bags.")

    -- a maker that gives three
    local maker = World.recipe(901, 900, 3, { { LEATHER, 1 } }, { name = "Maker" })
    local user = World.recipe(902, 8212, 1, { { 900, 1 } }, { name = "User" })
    local world = { recipes = { maker, user }, judge = { 902 }, stock = {}, names = { [900] = "Part" } }
    local _, rows = World.state(world)
    local function Parts(n) return RowOf(Drawn(OrderOf(rows, { [900] = "make" }, { 902, n }), world).total.rows, "Part") end
    T.eq("whole crafts", Cells(Parts(6)) .. "; " .. Cells(Parts(5)) .. "; " .. Cells(Parts(3)) .. "; " .. Cells(Parts(1)),
        "6 | 0 | make 6(2 crafts); 5 | 0 | make 5(2 crafts); 3 | 0 | make 3(1 craft); 1 | 0 | make 1(1 craft)")
    T.eq("said: one craft", Tip(Parts(3), 3), "Make 3 yourself: 1 craft.; One craft takes 1 x Thick Leather.")

    -- something nobody sells
    world = { recipes = { World.recipe(1, 90, 1, { { 60, 2 } }) }, judge = { 1 }, stock = { [60] = 3 },
        facts = { [90] = { sell = 5000, bind = 0 }, [60] = { sell = 40, bind = 1 } }, names = { [60] = "Soul" } }
    _, rows = World.state(world)
    local soul = Drawn(OrderOf(rows, {}, { 1, 4 }), world, { breakdown = { [60] = { bags = 1, bank = 2 } } }).total.rows[1]
    T.eq("missing", Lines({ soul }) .. " " .. Color(soul.colColors[3]), "Soul: 8 | 3 | missing 5(bank 2) | - | - " .. ORANGE)
    T.eq("said: missing", Tip(soul, 3), "Missing 5: it cannot be bought.; Take 2 from your bank.; " .. BAGS)
end)

T.section("what is made stands in the order to craft in", function()
    local frame = World.recipe(904, 950, 1, { { HIDE, 2 } }, { name = "Frame" })
    local case = World.recipe(905, 8301, 1, { { 950, 1 } }, { name = "Case" })
    local world = { recipes = { frame, case }, judge = { 905 }, stock = {}, facts = { [8301] = { sell = 9000, bind = 0 } },
        prices = { [HIDE] = World.market(5000) }, names = { [950] = "Frame" } }
    local _, rows = World.state(world)
    local names = {}
    for i, row in ipairs(Drawn(OrderOf(rows, { [950] = "make" }, { 905, 5 }), world).total.rows) do
        names[i] = row.text .. " " .. row.cols[3]
    end
    T.eq("the hides before the frames", table.concat(names, ", "),
        "Thick Hide buy 10, Deeprock Salt buy 10, Cured Thick Hide make 10, Frame make 5")
end)

T.section("why the total needs fewer than the items list", function()
    -- a case takes a frame, a frame two hides: both can be made, some of each is owned
    local frame = World.recipe(904, 950, 1, { { HIDE, 2 } }, { name = "Frame" })
    local case = World.recipe(905, 8301, 1, { { 950, 1 } }, { name = "Case" })
    local world = { recipes = { frame, case }, judge = { LEGGINGS, 905 }, facts = { [8301] = { sell = 9000, bind = 0 } },
        names = { [950] = "Frame" } }
    local _, rows = World.state(world)
    local order = OrderOf(rows, { [HIDE] = "make" }, { LEGGINGS, 10 }, { 905, 20 })
    local function hides(frames, owned)
        world.stock = { [950] = frames, [HIDE] = owned }
        return Tip(RowOf(Drawn(order, world).total.rows, "Cured Thick Hide"), 1)
    end
    T.eq("some of it is made", hides(0, 30), "Wild Leather Leggings: 20; Case: 40")
    T.eq("none is made: half the frames are there", hides(10, 100), "Wild Leather Leggings: 20; Case: 20; " .. FEWER)
    T.eq("both", hides(10, 30), "Wild Leather Leggings: 20; Case: 20; " .. FEWER)
end)

T.section("one item, used itself and as a material", function()
    local direct = World.recipe(903, 8300, 1, { { 8171, 3 } }, { name = "Hide Cloak" })
    local world = { recipes = { direct }, judge = { LEGGINGS, 903 }, facts = { [8300] = { sell = 2900, bind = 0 } } }
    local _, rows = World.state(world)
    local order = OrderOf(rows, { [HIDE] = "make" }, { LEGGINGS, 50 }, { 903, 5 })
    local data = Drawn(order, world)
    local seen, hide = 0, RowOf(data.total.rows, "Thick Hide")
    for _, row in ipairs(data.total.rows) do if row.itemId == 8171 then seen = seen + 1 end end
    local lowest = P.Maxes(order.picks, order.ways)[8171]
    T.eq("one row", seen .. " " .. hide.need .. " " .. hide.toBuy, "1 115 115")
    T.eq("the lowest max, by the cloak", hide.max .. " " .. lowest.by .. " " .. Tip(hide, 5), lowest.max .. " 903 Set by Hide Cloak")
end)

T.section("an item that keeps its own way", function()
    local order = Both()
    order.picks[2].plan.nodes[3].offer.buy = false
    order.ways[HIDE] = "buy"
    local data = Drawn(order)
    T.check("the vest makes it all the same", Lines(data.materials[2].rows):find("Cured Thick Hide: 1 | 20 | 9s 90c(make 8s 47c)\n  Thick Hide: 1 | 20", 1, true),
        Lines(data.materials[2].rows))
    T.check("the leggings buy it", Lines(data.materials[1].rows):find("{BUY|Make}: 2 | 100", 1, true))
    T.eq("the total has both", RowOf(data.total.rows, "Cured Thick Hide").need .. " " .. RowOf(data.total.rows, "Thick Hide").need, "120 20")
end)

T.section("one item makes it, the other buys it", function()
    local order = Both()
    order.ways = nil
    order.picks[1].ways, order.picks[2].ways = { [HIDE] = "make" }, { [HIDE] = "buy" }
    local data = Drawn(order)
    T.check("the leggings make it", Lines(data.materials[1].rows):find("{Buy|MAKE}: 2 | 100 | 9s 90c(make 8s 47c)\n  Thick Hide: 2 | 100", 1, true),
        Lines(data.materials[1].rows))
    T.check("the vest buys it", Lines(data.materials[2].rows):find("{BUY|Make}: 1 | 20 | 9s 90c(make 8s 47c)", 1, true)
        and #data.materials[2].rows == 3, Lines(data.materials[2].rows))
    T.eq("the total: 20 ready, materials for 100", Lines(data.total.rows), table.concat({
        "Thick Leather: 1040 | 103 | buy 937 | 3s 50c | 4s 80c",
        "Wildvine: 140 | 0 | buy 140 | 28c | 38c",
        "Cured Thick Hide: 120 | 0 | buy 20(make 100) | 9s 90c | 11s 62c",
        "Thick Hide: 100 | 0 | buy 100 | 5s 68c | 8s 17c",
        "Deeprock Salt: 100 | 18 | buy 82 | 2s 79c | 4s 1c" }, "\n"))
    -- between all made (46g 95s 60c) and all bought: 20 hides at 1s 43c more
    T.eq("the sums", BoxText(data.cost), "Vendor pays 73g 92s 90c; Reagents 47g 24s 20c (to buy 43g 13s 48c); "
        .. "Profit 26g 68s 70c (at max prices " .. LazyProf.ProfitReport.Money(data.sum.atMax) .. ")")
    order.picks[1].ways, order.picks[2].ways = { [HIDE] = "buy" }, { [HIDE] = "make" }
    data = Drawn(order)
    T.eq("the other way round", RowOf(data.total.rows, "Cured Thick Hide").need .. " " .. RowOf(data.total.rows, "Thick Hide").need, "120 20")
    -- the merchant panel buys the same
    local salt = {}
    for i, row in ipairs(OV.MerchantRows(order, select(3, Drawn(order, { prices = { [8150] = World.fixed(279) } })))) do
        salt[i] = row.itemId .. " " .. row.toBuy
    end
    T.eq("at the merchant: salt for 20, 18 owned", table.concat(salt, "; "), "8150 2")
end)

T.section("one craft covers what two recipes need", function()
    local maker = World.recipe(901, 900, 3, { { 4304, 1 } }, { name = "Maker" })
    local first = World.recipe(902, 8212, 1, { { 900, 1 } }, { name = "First" })
    local second = World.recipe(903, 8211, 1, { { 900, 1 } }, { name = "Second" })
    local world = { recipes = { maker, first, second }, judge = { 902, 903 }, stock = {}, names = { [900] = "Part" } }
    local _, rows = World.state(world)
    local data = Drawn(OrderOf(rows, { [900] = "make" }, { 902, 1 }, { 903, 1 }), world)
    T.eq("two of three", (Lines({ RowOf(data.total.rows, "Part") })), "Part: 2 | 0 | make 2(1 craft) | - | -")
end)

-- Today's behaviour, pinned: the ways say it is bought, so the row is a bought good's.
T.section("one recipe buys what is all owned, the other makes it", function()
    local order = OrderOf(select(2, World.state()), nil, { VEST, 20 }, { LEGGINGS, 50 })
    order.picks[1].ways, order.picks[2].ways = { [HIDE] = "buy" }, { [HIDE] = "make" }
    local data = Drawn(order, { stock = { [HIDE] = 20 } })
    local hides = RowOf(data.total.rows, "Cured Thick Hide")
    T.eq("to make, with a price and a max", (Lines({ hides })), "Cured Thick Hide: 120 | 20 | make 100 | 9s 90c | 11s 62c")
    local names = {}
    for i, row in ipairs(data.total.rows) do names[i] = row.text end
    T.eq("among the bought goods", table.concat(names, ", "),
        "Thick Leather, Wildvine, Cured Thick Hide, Thick Hide, Deeprock Salt")
end)

T.section("auction goods first, then a vendor's", function()
    local world = { prices = { [8153] = World.fixed(28) } }
    local _, rows = World.state(world)
    local data = Drawn(OrderOf(rows, { [HIDE] = "make" }, { LEGGINGS, 50 }), world)
    local names = {}
    for i, row in ipairs(data.total.rows) do names[i] = row.text .. " " .. (row.cols[5] == "vendor" and "v" or "a") end
    T.eq("the vendor's after them, what is made last", table.concat(names, ", "), "Thick Leather a, Thick Hide a, Deeprock Salt a, Wildvine v, Cured Thick Hide a")
    T.eq("in the item as the recipe has them", data.materials[1].rows[2].text, "Wildvine")
end)

T.section("the total of something nobody sells", function()
    local world = { recipes = { World.recipe(1, 90, 1, { { 51, 1 }, { 60, 2 } }) }, judge = { 1 }, stock = { [60] = 3 },
        prices = { [51] = World.market(1000) }, facts = { [90] = { sell = 5000, bind = 0 }, [60] = { sell = 40, bind = 1 } },
        names = { [51] = "Hide", [60] = "Soul" } }
    local _, rows = World.state(world)
    T.eq("short: how many are missing", Lines({ Drawn(OrderOf(rows, {}, { 1, 4 }), world).total.rows[2] }), "Soul: 8 | 3 | missing 5 | - | -")
    T.eq("enough: a tick", Lines({ Drawn(OrderOf(rows, {}, { 1, 1 }), world).total.rows[2] }), "Soul: 2 | 3 | OK | - | -")
end)

T.section("one removed, none left", function()
    local order = Both()
    table.remove(order.picks, 2)
    T.eq("without the vest the leggings' own max", Drawn(order).total.rows[1].cols[5], "5s 4c")
    order.picks = {}
    local data = Drawn(order)
    T.eq("empty: the line", data.empty, "Nothing here yet. Add a recipe on the Profit tab.")
    local keys = 0
    for _ in pairs(data) do keys = keys + 1 end
    T.check("empty: only that and the count", keys == 2 and data.count == 0)
    T.eq("empty: nothing at a merchant", #OV.MerchantRows(order, { priceOf = error }), 0)
end)

-- Crafts counted ---------------------------------------------------------------------------

-- 50 leggings and 20 vests of which some are made: { left, made } of each.
local function Counted(leggings, vests)
    local order = Both()
    for i, counts in ipairs({ leggings, vests or { 20, 0 } }) do
        order.picks[i].n, order.picks[i].made = counts[1], counts[2]
    end
    return order
end
-- The same order without the i-th recipe.
local function Without(order, i)
    table.remove(order.picks, i)
    return order
end
-- A value as text, to hold two of them against each other: functions by their kind alone.
local function Dump(value)
    if type(value) == "function" then return "function" end
    if type(value) ~= "table" then return type(value) .. ":" .. tostring(value) end
    local out = {}
    for key, entry in pairs(value) do out[#out + 1] = tostring(key) .. "=" .. Dump(entry) end
    table.sort(out)
    return "{" .. table.concat(out, ",") .. "}"
end

T.section("nothing counted: as without the count", function()
    local data = Drawn(Counted({ 50, 0 }))
    T.eq("every field", Dump(data), Dump(Drawn(Both())))
    T.check("no line on what is made", data.picks[1].made == nil and data.finished == nil)
end)

T.section("some of it made: what is left", function()
    local data, left = Drawn(Counted({ 38, 12 })), Drawn(Counted({ 38, 0 }))
    T.eq("the line", Dump(data.picks[1].made), Dump({ text = "12 of 50 made" }))
    T.eq("none on the other", data.picks[2].made, nil)
    data.picks[1].made = nil
    T.eq("all else is that of an order for what is left", Dump(data), Dump(left))
    T.check("fixture: not that of 50", BoxText(data.cost) ~= BoxText(Drawn(Both()).cost))
    T.eq("its number", data.picks[1].stepper.value, 38)
end)

T.section("one recipe finished", function()
    local data, clicks = Drawn(Counted({ 0, 50 }))
    local alone = Drawn(Without(Both(), 1))
    T.eq("the sums are the vests'", Dump(data.cost), Dump(alone.cost))
    T.eq("so is the total", Dump(data.total), Dump(alone.total))
    T.eq("and the number for the tab", data.count, 1)
    T.eq("the vest's row and materials", Dump({ data.picks[2], data.materials[2] }), Dump({ alone.picks[1], alone.materials[1] }))
    T.eq("no materials of its own", data.materials[1], nil)
    local row = data.picks[1]
    row.action.onClick()
    T.eq("Remove", row.action.text .. " " .. table.concat(clicks, "; "), "Remove remove 10572")
    row.action = nil
    T.eq("its row: no more than this", Dump(row), Dump({ kind = "picked", recipeId = LEGGINGS, itemId = 8212,
        text = "Wild Leather Leggings", color = { 1, 0.82, 0 }, icon = "icon8212", made = { text = "All 50 made", done = true } }))
    T.eq("finished as the second", Dump(Drawn(Counted({ 50, 0 }, { 0, 20 })).total), Dump(Drawn(Without(Both(), 2)).total))
end)

T.section("a finished recipe takes and asks for nothing", function()
    local world = { recipes = { World.recipe(1, 90, 1, { { 51, 1 }, { 60, 2 } }), World.recipe(2, 91, 1, { { 51, 1 }, { 60, 1 } }) },
        judge = { 1, 2 }, stock = { [60] = 3 }, prices = { [51] = World.market(1000) },
        facts = { [90] = { sell = 5000, bind = 0 }, [91] = { sell = 5000, bind = 0 }, [60] = { sell = 40, bind = 1 } },
        names = { [51] = "Hide", [60] = "Soul" } }
    local _, rows = World.state(world)
    local order = OrderOf(rows, {}, { 1, 0, "auction" }, { 2, 3 })
    order.picks[1].made = 9
    local data = Drawn(order, world)
    T.eq("the other has all of the stock", data.picks[2].sub, nil)
    T.eq("one short: its own limit", Drawn(OrderOf(rows, {}, { 2, 4 }), world).picks[1].sub, "only 3 crafts: Soul cannot be bought")
    order.picks[2].n = 4
    T.eq("... the same beside a finished one", Drawn(order, world).picks[2].sub, "only 3 crafts: Soul cannot be bought")
    T.eq("how it was sold does not count", data.cost.boxes[1].caption, "Vendor pays")

    -- both lose at a leather price of 8s: the finished one is not among them
    local dear = { prices = { [4304] = World.market(800) } }
    local function Losing(what)
        for _, note in ipairs(Drawn(what, dear).cost.boxes[3].notes) do
            if note.label:find("lose", 1, true) then return Bare(note.label) end
        end
        return "none"
    end
    T.eq("fixture: both lose", Losing(Both()), "2 recipes lose")
    T.eq("a finished one loses nothing", Losing(Counted({ 0, 50 })), Losing(Without(Both(), 1)))
end)

T.section("all of it made", function()
    local data = Drawn(Counted({ 0, 50 }, { 0, 21 }))
    T.eq("none left", data.count, 0)
    T.eq("the line", data.finished, "Everything in this order is made.")
    T.check("no sums, no total, not empty", data.cost == nil and data.total == nil and data.empty == nil)
    T.eq("the rows stay", #data.picks .. " " .. data.picks[2].made.text, "2 All 21 made")
    T.eq("no materials", next(data.materials), nil)
    for _, state in ipairs({ { kind = "noBook", profKey = "leatherworking" }, { kind = "error", message = "boom" } }) do
        T.eq(state.kind .. ": the same", Drawn(Counted({ 0, 50 }, { 0, 20 }), nil, nil, state).finished, data.finished)
    end
end)

T.section("at the merchant with a finished recipe", function()
    local function Rows(order, prices)
        local _, _, ctx = Drawn(order, { prices = prices })
        return Dump(OV.MerchantRows(order, ctx))
    end
    local salt = { [8150] = World.fixed(279), [8153] = World.fixed(38) }
    T.eq("only the other's", Rows(Counted({ 0, 50 }), salt), Rows(Without(Both(), 1), salt))
    -- (the vest's max price for the vine is the lower one: it no longer holds once the vests are made)
    local dear = { [8153] = World.fixed(39) }
    T.eq("fixture: too dear for the vest", Rows(Both(), dear), "{}")
    T.eq("a finished one's max price is gone", Rows(Counted({ 50, 0 }, { 0, 20 }), dear), Rows(Without(Both(), 2), dear))
    T.check("... and it is bought", Rows(Counted({ 50, 0 }, { 0, 20 }), dear) ~= "{}")
    T.eq("all made: nothing", Rows(Counted({ 0, 50 }, { 0, 20 }), salt), "{}")
end)

T.section("crafting it down", function()
    local owner = { ProfitEngine = LazyProf.ProfitEngine, ProfitPlan = P, Client = { Now = function() return 1 end } }
    owner.Utils = { DeepCopy = function(value)
        local function Copy(v)
            if type(v) ~= "table" then return v end
            local out = {}
            for key, entry in pairs(v) do out[key] = Copy(entry) end
            return out
        end
        return Copy(value)
    end }
    local record = {}
    owner.CharStore = { Profession = function() return record end, Get = function() return { professions = { lw = record } } end }
    assert(loadfile("Modules/Profit/Order.lua"))("LazyProf", owner)
    local O = owner.ProfitOrder
    local pick = Without(Both(), 2).picks[1]
    T.check("fixture: added", O:Add("lw", pick, { [HIDE] = "make" }))

    local ONE = { [4304] = 16, [8153] = 2, [8171] = 2, [8150] = 2 }   -- one craft, its hides made
    local stock = { [4304] = 163, [8150] = 18 }
    local function ToBuy()
        local units = 0
        for _, row in ipairs((Drawn(O:Get("lw"), { stock = stock }).total or { rows = {} }).rows) do units = units + row.toBuy end
        return units
    end
    local before, rose = ToBuy(), 0
    T.eq("at first", before, 50 * 22 - 163 - 18)
    for craft = 1, 50 do
        for itemId, n in pairs(ONE) do   -- what is not there is bought first
            stock[itemId] = math.max(stock[itemId] or 0, n)
        end
        local bought = ToBuy()
        for itemId, n in pairs(ONE) do stock[itemId] = stock[itemId] - n end
        O:CountCraft(LEGGINGS)
        local now = ToBuy()
        if bought > before or now ~= bought then rose = rose + 1 end
        before = now
        if craft == 12 then T.eq("after twelve", Drawn(O:Get("lw")).picks[1].made.text, "12 of 50 made") end
    end
    T.eq("what is to buy never rises, and a craft does not change it", rose, 0)
    T.eq("nothing at the end", before, 0)
    T.eq("all made", Drawn(O:Get("lw")).picks[1].made.text, "All 50 made")
end)

T.section("a new scan", function()
    local order = Both()
    local data = Drawn(order, { prices = { [4304] = World.market(540) } })
    T.eq("scan: price above the max red", data.total.rows[1].cols[4] .. " " .. Color(data.total.rows[1].colColors[4]), "5s 40c " .. RED)
    T.eq("scan: the others white", Color(data.total.rows[2].colColors[4]), WHITE)
    T.eq("scan: cost", data.sum.cost, 667160)
    T.eq("scan: profit", data.sum.profit, 72130)
    T.eq("scan: still to buy", data.sum.stillToBuy, 606518)
    T.eq("scan: at max prices as before", data.sum.atMax, 95450)
    T.eq("scan: every max as before", Column(data.total.rows, 5), MAXES)

    data = Drawn(order, { minLeave = 5000 })
    T.eq("Min profit: no max moves", Column(data.total.rows, 5), MAXES)
    T.eq("Min profit: the profit under it is pale", Color(data.cost.boxes[3].amountColor), PALE)
    T.eq("Min profit: of every craft", Color(Drawn(order, { minLeave = 3853 }).cost.boxes[3].amountColor), GREEN)
    T.eq("Min profit: of every craft, one copper more", Color(Drawn(order, { minLeave = 3854 }).cost.boxes[3].amountColor), PALE)
end)

T.section("recipes that cannot be costed", function()
    local function Without(id) return { recipeOf = function(other) return id ~= other and World.ctx().recipes[other] or nil end } end
    local data = Drawn(Both(), { judge = { LEGGINGS } }, Without(VEST))
    T.eq("forgotten: its row says so", PickText(data.picks), "Wild Leather Leggings x50; Wild Leather Vest x20 !recipe not known")
    T.eq("forgotten: no sum", BoxText(data.cost), NO_SUM)
    T.eq("forgotten: counts and max prices", Lines(data.total.rows), PICTURE)
    data = Drawn(Both(), { judge = { LEGGINGS } })
    T.eq("in the book and not learned", data.picks[2].sub, "recipe not known")

    -- the game's vest takes 14 Thick Leather now
    local vest = World.recipe(VEST, 8211, 1, { { 4304, 14 }, { 8153, 2 }, { HIDE, 1 } }, { name = "Wild Leather Vest" })
    data = Drawn(Both(), { recipes = { vest } })
    T.eq("changed: its row says what to do", PickText(data.picks),
        "Wild Leather Leggings x50; Wild Leather Vest x20 !recipe changed: update max prices")
    T.eq("changed: no sum", BoxText(data.cost), NO_SUM)
    T.eq("changed: counts and max prices of the plan saved", Lines(data.total.rows), PICTURE)

    -- a hide takes 3 Thick Hide now
    local hide = World.recipe(10482, HIDE, 1, { { 8171, 3 }, { 8150, 1 } }, { name = "Cured Thick Hide" })
    data = Drawn(Both(), { recipes = { hide } })
    T.eq("maker changed: every recipe with it", PickText(data.picks),
        "Wild Leather Leggings x50 !recipe changed: update max prices; "
        .. "Wild Leather Vest x20 !recipe changed: update max prices")
    T.eq("maker changed: no sum", BoxText(data.cost), NO_SUM)
    T.eq("maker changed: counts and max prices of the plans saved", Column(data.total.rows, 3) .. "; " .. Column(data.total.rows, 5),
        COUNTS .. "; " .. MAXES)

    -- a cooldown noted after they were added, and no hide to buy
    hide = World.recipe(10482, HIDE, 1, { { 8171, 1 }, { 8150, 1 } }, { name = "Cured Thick Hide", cooldown = true })
    data = Drawn(Both(), { recipes = { hide }, prices = { [HIDE] = false } })
    T.eq("maker on a cooldown: every recipe with it", PickText(data.picks),
        "Wild Leather Leggings x50 !recipe changed; no price for Cured Thick Hide; "
        .. "Wild Leather Vest x20 !recipe changed; no price for Cured Thick Hide")
    T.eq("maker on a cooldown: no sum", BoxText(data.cost), NO_SUM)
    T.eq("maker on a cooldown: counts and max prices of the plans saved", Column(data.total.rows, 3) .. "; "
        .. Column(data.total.rows, 5), COUNTS .. "; " .. MAXES)

    data = Drawn(Both(), { prices = { [8153] = false } })
    T.eq("no price: every recipe that needs it", data.picks[1].sub .. ", " .. data.picks[2].sub,
        "no price for Wildvine, no price for Wildvine")
    T.eq("no price: the row", data.total.rows[2].cols[3] .. " " .. data.total.rows[2].cols[4] .. " " .. data.total.rows[2].cols[5], "buy 140 no price 38c")
    T.eq("no price: no sum", BoxText(data.cost), NO_SUM)
    data = Drawn(Both(), { facts = { [8153] = false } })
    T.eq("loading", data.picks[1].sub .. ", " .. data.total.rows[2].cols[4], "loading, loading")
    data = Drawn(Both(), { facts = { [8211] = false } })
    T.eq("loading: what is sold", PickText(data.picks), "Wild Leather Leggings x50; Wild Leather Vest x20 !loading")
    T.eq("loading: no sum", BoxText(data.cost), NO_SUM)
    local now = os.time({ year = 2026, month = 12, day = 21, hour = 12 })
    data = Drawn(Both(), { scan = { now = now, age = 0 }, prices = { [4304] = World.market(350, 4) } })
    T.eq("a price too old", data.picks[1].sub .. ", " .. data.cost.boxes[1].amount, "price of Thick Leather is from 17 Dec, -")
    data = Drawn(Both(), { scan = { now = now, age = 0 }, prices = { [4304] = World.market(350, 1) } })
    T.eq("a price of yesterday counts", tostring(data.picks[1].sub) .. ", " .. data.cost.boxes[1].amount, "nil, 73g 92s 90c")

    -- the way chosen has no price, the other one would do
    local order = Both()
    order.ways[HIDE] = "buy"
    data = Drawn(order, { prices = { [HIDE] = false } })
    T.eq("no price for the way chosen", data.picks[1].sub .. ", " .. data.cost.boxes[1].amount, "no price for Cured Thick Hide, -")
end)

T.section("something nobody sells", function()
    local world = { recipes = { World.recipe(1, 90, 1, { { 51, 1 }, { 60, 2 } }), World.recipe(2, 91, 1, { { 51, 1 }, { 60, 1 } }) },
        judge = { 1, 2 }, stock = { [60] = 9 }, prices = { [51] = World.market(1000) },
        facts = { [90] = { sell = 5000, bind = 0 }, [91] = { sell = 5000, bind = 0 }, [60] = { sell = 40, bind = 1 } },
        names = { [51] = "Hide", [60] = "Soul" } }
    local _, rows = World.state(world)
    local function Of(first, second)
        local order = OrderOf(rows, {}, { 1, first }, { 2, second })
        return Drawn(order, world)
    end
    T.eq("enough for all", PickText(Of(3, 3).picks) .. ", " .. Of(3, 3).cost.boxes[1].amount, "Recipe 1 x3; Recipe 2 x3, 3g")
    T.eq("the second has what the first leaves", PickText(Of(3, 5).picks),
        "Recipe 1 x3; Recipe 2 x5 !only 3 crafts: Soul cannot be bought")
    T.eq("the first takes all it can", PickText(Of(5, 1).picks), "Recipe 1 x5 !only 4 crafts: Soul cannot be bought; "
        .. "Recipe 2 x1 !only 0 crafts: Soul cannot be bought")
    T.eq("no sum", BoxText(Of(3, 5).cost), NO_SUM)
    world.stock = {}
    T.eq("none owned", Of(1, 1).picks[1].sub, "only 0 crafts: Soul cannot be bought")
end)

T.section("states without a list", function()
    for _, state in ipairs({ { kind = "noBook", profKey = "leatherworking" }, { kind = "oldBook", profKey = "leatherworking" },
        { kind = "notice", key = "noAddon" }, { kind = "error", message = "boom" } }) do
        local data = Drawn(Both(), nil, nil, state)
        T.eq(state.kind .. ": recipes", PickText(data.picks), "Wild Leather Leggings x50; Wild Leather Vest x20")
        T.eq(state.kind .. ": no sum", BoxText(data.cost), NO_SUM)
        T.eq(state.kind .. ": reagents", Lines(data.total.rows), PICTURE)
    end
    local data = Drawn(Both(), nil, { recipeOf = function() end }, { kind = "noBook" })
    T.eq("noBook: nothing known of the recipes", PickText(data.picks),
        "Wild Leather Leggings x50 !recipe not known; Wild Leather Vest x20 !recipe not known")
    data = Drawn(Both(), nil, { nameOf = function(id) return "item " .. id end, priceOf = function() return nil, "none",
        { kind = "none", old = false } end }, { kind = "error", message = "boom" })
    T.eq("error: no price known at all", Column(data.total.rows, 5) .. "; " .. BoxText(data.cost), MAXES .. "; " .. NO_SUM)
end)

T.section("a maker whose book cannot be read now", function()
    local _, _, world = World.state()
    local unread = { recipeOf = function(id)
        if id == 10482 then return false, "Tailoring" end
        return world.recipes[id]
    end }
    local ASK = "open Tailoring once to check this recipe"
    for _, state in ipairs({ false, { kind = "notice", key = "noAddon" } }) do
        local name = state and "noAddon" or "ok"
        local data = Drawn(Both(), nil, unread, state or nil)
        T.eq(name .. ": every recipe with it", PickText(data.picks),
            "Wild Leather Leggings x50 !" .. ASK .. "; Wild Leather Vest x20 !" .. ASK)
        T.eq(name .. ": no sum", BoxText(data.cost), NO_SUM)
        T.eq(name .. ": counts and max prices", Lines(data.total.rows), PICTURE)
    end
    local data = Drawn(Both(), nil, { recipeOf = function(id)
        if id == LEGGINGS then return false, "Leatherworking" end
        return world.recipes[id]
    end }, { kind = "notice", key = "noAddon" })
    T.eq("the recipe itself", PickText(data.picks),
        "Wild Leather Leggings x50 !open Leatherworking once to check this recipe; Wild Leather Vest x20")
end)

T.section("no book to ask about the recipes", function()
    local _, _, world = World.state()
    for _, state in ipairs({ { kind = "noBook", profKey = "leatherworking" }, { kind = "error", message = "boom" } }) do
        local data = OV.Build(Both(), state, { priceOf = World.priceNow(world), stock = world.stock })
        T.eq(state.kind .. ": nothing said of them, their saved names", PickText(data.picks),
            "Wild Leather Leggings x50; Wild Leather Vest x20")
        T.eq(state.kind .. ": still no sum", BoxText(data.cost), NO_SUM)
    end
end)

T.section("no names handed over", function()
    local _, _, world = World.state()
    local data = OV.Build(Both(), { kind = "error", message = "boom" }, { priceOf = World.priceNow(world),
        stock = world.stock, recipeOf = function(id) return world.recipes[id] end })
    T.eq("no names: the items by number", data.total.rows[1].text .. ", " .. data.total.rows[2].text, "item 4304, item 8153")
end)

T.section("a recipe that keeps its own way", function()
    local order = Both()
    order.picks[2].plan.nodes[3].offer.make = false
    local data = Drawn(order)
    T.eq("made for one, bought for the other", Lines(data.total.rows), table.concat({
        "Thick Leather: 1040 | 103 | buy 937 | 3s 50c | 4s 80c",
        "Wildvine: 140 | 0 | buy 140 | 28c | 38c",
        "Cured Thick Hide: 120 | 0 | buy 20(make 100) | 9s 90c | 11s 62c",
        "Thick Hide: 100 | 0 | buy 100 | 5s 68c | 8s 17c",
        "Deeprock Salt: 100 | 18 | buy 82 | 2s 79c | 4s 1c" }, "\n"))
    T.eq("for whom", Tip(data.total.rows[3], 1),
        "Wild Leather Leggings: 100; Wild Leather Vest: 20")
    local total = 0
    for _, row in ipairs(data.total.rows) do total = total + row.toBuy * row.price end
    T.eq("the sums agree", total, data.sum.stillToBuy)
end)

T.section("sold at auction", function()
    local sales = { [8212] = World.market(20000) }
    local _, rows = World.state()
    local order = OrderOf(rows, { [HIDE] = "make" }, { LEGGINGS, 50, "auction" }, { VEST, 20 })
    for _, mode in ipairs({ "vendor", "auction" }) do   -- whatever the Profit tab shows
        local data = Drawn(order, { mode = mode, sales = sales })
        T.eq(mode .. ": the sums", BoxText(data.cost), "Sells for 111g 40c; Reagents 46g 95s 60c (to buy 42g 84s 88c); "
            .. "Profit 64g 4s 80c (unsold 26g 97s 30c)")
        T.eq(mode .. ": blue", BoxColors(data.cost), BLUE .. ", " .. BLUE)
        T.eq(mode .. ": the tag", PickText(data.picks), "Wild Leather Leggings x50 [Auction]; Wild Leather Vest x20")
    end
    local data = Drawn(Both(), { mode = "auction", sales = sales })
    T.eq("added for a vendor stays there", data.cost.boxes[1].caption .. " " .. data.cost.boxes[1].amount, "Vendor pays 73g 92s 90c")
    T.eq("each: before the cut, for one", Each(Drawn(order, { sales = sales })),
        "Each: cost 73s 50c, AH price 2g; Each: cost 51s 3c, vendor pays 80s 2c")
    T.eq("each: a vendor pays more", Each(Drawn(order, { sales = { [8212] = World.market(9000) } })),
        "Each: cost 73s 50c, AH price 90s, vendor pays 1g 15s 85c; Each: cost 51s 3c, vendor pays 80s 2c")
    T.eq("each: no listing", Each(Drawn(order)),
        "Each: cost 73s 50c, AH price -, vendor pays 1g 15s 85c; Each: cost 51s 3c, vendor pays 80s 2c")
    T.eq("each: a reagent without a price", Each(Drawn(order, { sales = sales, prices = { [8153] = false } })),
        "Each: cost -, AH price 2g; Each: cost -, vendor pays 80s 2c")
    T.eq("each: nothing judged", Each(Drawn(order, { judge = { LEGGINGS } })),
        "Each: cost 73s 50c, AH price -, vendor pays 1g 15s 85c; none")
    order.ways = { [HIDE] = "buy" }
    T.eq("each: the way the order goes", Each(Drawn(order, { sales = sales })),
        "Each: cost 76s 36c, AH price 2g; Each: cost 52s 46c, vendor pays 80s 2c")
    order.ways = { [HIDE] = "make" }
    -- a craft of three: everything is for one of them
    do
        local three = World.recipe(900, 8212, 3, { { 4304, 2 } }, { name = "Three" })
        local world = { recipes = { three }, judge = { 900 }, sales = sales, facts = { [8212] = { sell = 100, bind = 0 } } }
        local _, made = World.state(world)
        T.eq("each: of a craft of three", Each(Drawn(OrderOf(made, {}, { 900, 4, "auction" }), world)),
            "Each: cost " .. LazyProf.ProfitReport.Money(math.ceil(2 * World.priceNow(select(3, World.state(world)))(4304) / 3))
            .. ", AH price 2g")
    end
    data = Drawn(order, { judge = { LEGGINGS } })
    T.eq("no sum: still its word", BoxText(data.cost), "Sells for -; Reagents -; Profit -")
end)

T.section("an auction recipe no vendor buys", function()
    local sales = { [8212] = World.market(20000) }
    local worthless = { [8212] = { sell = 0, bind = 0 } }
    local _, rows = World.state({ mode = "auction", sales = sales, facts = worthless })
    local order = OrderOf(rows, { [HIDE] = "make" }, { LEGGINGS, 50, "auction" }, { VEST, 20 })
    local function In(mode, over)
        local world = { mode = mode, sales = sales, facts = worthless }
        for key, value in pairs(over or {}) do world[key] = value end
        return Drawn(order, world)
    end
    for _, mode in ipairs({ "auction", "vendor" }) do
        local data = In(mode)
        T.eq(mode .. ": its sale", BoxText(data.cost), "Sells for 111g 40c; Reagents 46g 95s 60c (to buy 42g 84s 88c); "
            .. "Profit 64g 4s 80c (unsold -30g 95s 20c)")
        T.eq(mode .. ": nothing to say", PickText(data.picks), "Wild Leather Leggings x50 [Auction]; Wild Leather Vest x20")
        T.eq(mode .. ": reagents", Lines(data.total.rows), PICTURE)
        data = In(mode, { prices = { [8153] = false } })
        T.eq(mode .. ": a reagent's price still counts", data.picks[1].sub .. ", " .. data.cost.boxes[1].amount,
            "no price for Wildvine, -")
        data = In(mode, { sales = {} })
        T.eq(mode .. ": no listing and no vendor", data.picks[1].sub .. ", " .. data.cost.boxes[1].amount,
            "no price for Wild Leather Leggings, -")
        data = In(mode, { sales = { [8212] = World.market(20000, 4) } })
        T.eq(mode .. ": an old listing and no vendor", data.picks[1].sub .. ", " .. data.cost.boxes[1].amount,
            "no price for Wild Leather Leggings, -")
    end
    order.picks[1].mode = "vendor"
    for _, mode in ipairs({ "auction", "vendor" }) do
        local data = In(mode)
        T.eq(mode .. ": added for a vendor who pays nothing now", data.picks[1].sub .. ", " .. data.cost.boxes[1].amount,
            "sells to no vendor, -")
    end
end)

T.section("a listing that no longer counts", function()
    local _, rows = World.state()
    local order = OrderOf(rows, { [HIDE] = "make" }, { LEGGINGS, 50, "auction" }, { VEST, 20 })
    for name, sale in pairs({ vanished = false, ["too old"] = World.market(20000, 4) }) do
        for _, mode in ipairs({ "auction", "vendor" }) do
            local data = Drawn(order, { mode = mode, sales = { [8212] = sale } })
            T.eq(name .. ", " .. mode .. ": what a vendor pays", BoxText(data.cost), "Sells for 73g 92s 90c; "
                .. "Reagents 46g 95s 60c (to buy 42g 84s 88c); Profit 26g 97s 30c (unsold 26g 97s 30c)")
            T.eq(name .. ", " .. mode .. ": nothing to say", data.picks[1].sub, nil)
        end
    end
end)

-- The red lines under the recipes ("-" without one), and the note under the profit.
local function Losses(data)
    local out = {}
    for i, row in ipairs(data.picks) do out[i] = row.loss and row.loss.text or "-" end
    return table.concat(out, "; ")
end
local function LossNote(data)
    for _, note in ipairs(data.cost.boxes[3].notes) do
        if note.label:find("lose", 1, true) then return Bare(note.label) .. " " .. note.amount, note end
    end
    return nil
end

T.section("a recipe that loses money is named", function()
    local DEAR = { prices = { [4304] = World.market(650) } }
    T.eq("none loses: nothing said", Losses(Drawn(Both())) .. " " .. tostring(LossNote(Drawn(Both()))), "-; - nil")
    local data = Drawn(Both(), DEAR)
    T.eq("both: its own loss, its own max price", Losses(data),
        "Loses 2g 82s 50c at today's prices. Thick Leather costs 6s 50c, your max price is 5s 4c.; "
        .. "Loses 1g 40s 20c at today's prices. Thick Leather costs 6s 50c, your max price is 4s 80c.")
    local text, note = LossNote(data)
    T.eq("the note adds them up", text, "2 recipes lose 4g 22s 70c")
    T.eq("... in red", Color(note.amountColor) .. " " .. note.label:sub(1, 10), RED .. " |cffff4d4d")
    T.check("... the last one under the profit", data.cost.boxes[3].notes[#data.cost.boxes[3].notes] == note
        and #data.cost.boxes[3].notes == 2)
    T.eq("the hover", #data.picks[1].loss.tooltip .. " " .. data.picks[1].loss.tooltip[1].text,
        "1 Materials you own count at their price too, not as free: "
        .. "together the materials cost more than this sells for.")
    data = Drawn(Both(), { prices = DEAR.prices, facts = { [8211] = { sell = 9000, bind = 0 } } })
    T.eq("one of two", Losses(data) .. " | " .. LossNote(data), "Loses 2g 82s 50c at today's prices. "
        .. "Thick Leather costs 6s 50c, your max price is 5s 4c.; - | 1 recipe loses 2g 82s 50c")

    local _, rows = World.state()
    data = Drawn(OrderOf(rows, { [HIDE] = "make" }, { LEGGINGS, 50 }), DEAR)
    T.eq("the only recipe: the line, no note", tostring(data.picks[1].loss ~= nil) .. " " .. tostring(LossNote(data)), "true nil")
    data = Drawn(Both(), { prices = DEAR.prices, stock = { [4304] = 5000, [8171] = 500, [8150] = 500 } })
    T.eq("all owned: the same", LossNote(data), "2 recipes lose 4g 22s 70c")
    data = Drawn(Both(), { minLeave = 9000 })
    T.eq("under Min profit is no loss", Losses(data), "-; -")
    -- (It sells for 11585; 16 x 614 + 2 x 28 + 2 x 847 = 11574, with leather at 615 it is 11590.)
    data = Drawn(Both(), { prices = { [4304] = World.market(614) } })
    T.eq("11 copper left", data.picks[1].loss, nil)
    data = Drawn(Both(), { prices = { [4304] = World.market(615) } })
    T.eq("5 copper short, 50 times", data.picks[1].loss.text:sub(1, 32), "Loses 2s 50c at today's prices. ")
end)

T.section("the material a loss names", function()
    local order = Both()
    -- both above their max: 14c over on 800 units is less than 20s over on 100
    local data = Drawn(order, { prices = { [4304] = World.market(518), [8171] = World.market(2700) } })
    T.eq("the one that costs him the most", data.picks[1].loss.text:match("%. (.*)$"),
        "Thick Hide costs 27s, your max price is 8s 17c.")
    -- a dear hide costs nothing where it is made
    data = Drawn(order, { prices = { [HIDE] = World.market(90000), [4304] = World.market(650) } })
    T.eq("only what is bought", data.picks[1].loss.text:match("%. (.*)$"), "Thick Leather costs 6s 50c, your max price is 5s 4c.")
    order.picks[1].ways, order.picks[2].ways = { [HIDE] = "buy" }, { [HIDE] = "make" }
    data = Drawn(order, { prices = { [HIDE] = World.market(90000) } })
    T.check("each by its own ways", data.picks[1].loss.text:find("Cured Thick Hide costs 9g,", 1, true)
        and data.picks[2].loss == nil, Losses(data))
    data = Drawn(Both(), { facts = { [8212] = { sell = 100, bind = 0 } } })
    T.eq("no price above its max: no reason guessed", Losses(data), "Loses 36g 25s at today's prices.; -")
    data = Drawn(Both(), { prices = { [4304] = World.fixed(650) } })
    T.check("a price that is a vendor's now", data.picks[1].loss.text:find("Thick Leather costs 6s 50c, your max price is 5s 4c.", 1, true))
end)

T.section("a loss with a maker of two", function()
    local world = { recipes = { World.recipe(1, 90, 1, { { 50, 1 } }), World.recipe(2, 50, 2, { { 51, 1 } }) }, judge = { 1 },
        stock = {}, prices = { [51] = World.market(1000) }, facts = { [90] = { sell = 5000, bind = 0 } } }
    local _, rows = World.state(world)
    local function At(price, n)
        world.prices = { [51] = World.market(price) }
        local data = Drawn(OrderOf(rows, {}, { 1, n }), world)
        return data.sum.profit .. " " .. Losses(data)
    end
    T.eq("half a batch pays for half of it", At(8000, 1), "1000 -")
    T.eq("a craft that breaks even", At(10000, 1), "0 -")
    T.check("a craft that loses", At(10002, 1):find("^%-1 Loses 1c at today's prices%. Item 51 costs 1g 2c, ") ~= nil, At(10002, 1))
    T.check("... three times", At(10002, 3):find("^%-3 Loses 3c ") ~= nil, At(10002, 3))
end)

T.section("the material a loss names, with a maker of ten", function()
    -- One craft uses a tenth of the 10 x 51 a maker's craft takes, and 2 x 52.
    local world = { recipes = { World.recipe(1, 90, 1, { { 50, 1 }, { 52, 2 } }), World.recipe(2, 50, 10, { { 51, 10 } }) },
        judge = { 1 }, stock = {}, minLeave = 0, facts = { [90] = { sell = 3000, bind = 0 } },
        prices = { [51] = World.market(1000), [52] = World.market(1000) } }
    local _, rows = World.state(world)
    world.prices = { [51] = World.market(1100), [52] = World.market(1200) }
    local data = Drawn(OrderOf(rows, {}, { 1, 1 }), world)
    T.eq("by what the craft uses: 1 x 1s over against 2 x 2s", data.picks[1].loss.text,
        "Loses 5s at today's prices. Item 52 costs 12s, your max price is 10s.")
end)

T.section("a loss at auction", function()
    local _, rows = World.state()
    local order = OrderOf(rows, { [HIDE] = "make" }, { LEGGINGS, 50, "auction" }, { VEST, 20 })
    local function First(sale, over)
        local world = { sales = { [8212] = sale }, prices = { [4304] = World.market(1000) } }
        for key, value in pairs(over or {}) do world[key] = value end
        return Losses(Drawn(order, world)):match("^(.-%.)")
    end
    T.eq("a listing that counts", First(World.market(13000)), "Loses 27g at today's prices, even if it sells.")
    T.eq("... in either mode of the tab", First(World.market(13000), { mode = "auction" }), "Loses 27g at today's prices, even if it sells.")
    T.eq("a vendor pays more", First(World.market(9000)), "Loses 30g 82s 50c at today's prices, sold to a vendor.")
    T.eq("no listing", First(false), "Loses 30g 82s 50c at today's prices, sold to a vendor.")
    T.eq("a listing too old", First(World.market(90000, 4)), "Loses 30g 82s 50c at today's prices, sold to a vendor.")
end)

T.section("a loss at prices that are not all of today", function()
    local _, rows = World.state()
    local function First(order, price, sale)
        local data = Drawn(order, { prices = { [4304] = price }, sales = { [8212] = sale } })
        return data.picks[1].loss.text
    end
    local vendor = OrderOf(rows, { [HIDE] = "make" }, { LEGGINGS, 50 })
    local auction = OrderOf(rows, { [HIDE] = "make" }, { LEGGINGS, 50, "auction" })
    local WHY = " Thick Leather costs 6s 50c, your max price is 5s 4c."
    T.eq("of today", First(vendor, World.market(650)), "Loses 2g 82s 50c at today's prices." .. WHY)
    T.eq("a material seen yesterday", First(vendor, World.market(650, 1)), "Loses 2g 82s 50c at the last known prices." .. WHY)
    local unknown = World.market(650)
    unknown.ageDays = nil
    T.eq("... on a day nobody noted", First(vendor, unknown), "Loses 2g 82s 50c at the last known prices." .. WHY)
    T.eq("a vendor's price has no day", First(vendor, World.fixed(650)), "Loses 2g 82s 50c at today's prices." .. WHY)
    T.eq("the listing it would sell at", First(auction, World.market(1000), World.market(13000, 1)):match("^.-%."),
        "Loses 27g at the last known prices, even if it sells.")
    T.eq("an old listing that counts for nothing", First(auction, World.market(1000), World.market(9000, 1)):match("^.-%."),
        "Loses 30g 82s 50c at today's prices, sold to a vendor.")
    local toVendor = Drawn(vendor, { prices = { [4304] = World.market(650) }, sales = { [8212] = World.market(13000, 1) } }).picks[1].loss
    T.eq("added for the vendor: no word of a listing", toVendor.text .. #toVendor.tooltip, "Loses 2g 82s 50c at today's prices." .. WHY .. 1)
    -- (The hide is made: what buying one would cost does not count.)
    local data = Drawn(vendor, { prices = { [4304] = World.market(650), [HIDE] = World.market(1500, 1) } })
    T.check("a price that does not count", data.picks[1].loss.text:find("at today's prices", 1, true) ~= nil, data.picks[1].loss.text)
    local mine = World.market(650)
    mine.yours, mine.source = true, "your price, typed 2026-12-21"
    T.eq("a price he typed is called his", First(vendor, mine), "Loses 2g 82s 50c at today's prices. "
        .. "Thick Leather costs 6s 50c (your own price), your max price is 5s 4c.")
end)

T.section("the cut, where only it makes the loss", function()
    -- 16 x 614 + 2 x 28 + 2 x 847 = 11574 to make; a listing of 12000 brings 11400.
    local _, rows = World.state()
    local order = OrderOf(rows, { [HIDE] = "make" }, { LEGGINGS, 50, "auction" }, { VEST, 20 })
    local world = { prices = { [4304] = World.market(614) }, sales = { [8212] = World.market(12000) },
        facts = { [8212] = { sell = 100, bind = 0 } } }
    local row = Drawn(order, world).picks[1]
    T.check("listed above its cost, and a loss", Bare(row.info):find("cost 1g 15s 74c, AH price 1g 20s", 1, true)
        and row.loss.text:find("^Loses 87s at today's prices, even if it sells%.") ~= nil, Bare(row.info) .. " " .. row.loss.text)
    T.eq("the hover tells of the cut", row.loss.tooltip[2] and row.loss.tooltip[2].text,
        "The sale counts after the auction house's 5% cut.")
    world.sales = { [8212] = false }
    T.eq("not where a vendor's price counts", #Drawn(order, world).picks[1].loss.tooltip, 1)
end)

T.section("no word on a loss where something is wrong already", function()
    local function Say(name, order, overrides, over, state)
        overrides.prices = overrides.prices or {}
        if overrides.prices[4304] == nil then overrides.prices[4304] = World.market(650) end
        local data = Drawn(order, overrides, over, state)
        for i, row in ipairs(data.picks) do
            T.check(name .. ": recipe " .. i, not (row.loss and row.sub), tostring(row.sub) .. " / " .. Losses(data))
        end
        return data
    end
    local data = Say("a price missing", Both(), { prices = { [8153] = false } })
    T.eq("a price missing: no line, no note", Losses(data) .. tostring(LossNote(data)), "-; -nil")
    T.eq("loading", Losses(Say("loading", Both(), { facts = { [8153] = false } })), "-; -")
    local vest = World.recipe(VEST, 8211, 1, { { 4304, 14 }, { 8153, 2 }, { HIDE, 1 } }, { name = "Wild Leather Vest" })
    data = Say("changed", Both(), { recipes = { vest } })
    T.check("changed: the other one still says it", data.picks[1].loss and not data.picks[2].loss and data.picks[2].sub)
    T.eq("... and the note, though there is no sum", data.cost.boxes[3].amount .. " " .. LossNote(data), "- 1 recipe loses 2g 82s 50c")
    T.eq("no judgement", Losses(Drawn(Both(), { prices = { [4304] = World.market(650) } }, nil,
        { kind = "error", message = "boom", profKey = "leatherworking" })), "-; -")

    -- something nobody sells, enough of it for the first only
    local world = { recipes = { World.recipe(1, 90, 1, { { 51, 1 }, { 60, 2 } }), World.recipe(2, 91, 1, { { 51, 1 }, { 60, 1 } }) },
        judge = { 1, 2 }, stock = { [60] = 9 }, prices = { [51] = World.market(1000) },
        facts = { [90] = { sell = 5000, bind = 0 }, [91] = { sell = 5000, bind = 0 }, [60] = { sell = 40, bind = 1 } } }
    local _, rows = World.state(world)
    world.prices = { [51] = World.market(6000) }
    data = Drawn(OrderOf(rows, {}, { 1, 3 }, { 2, 5 }), world)
    T.eq("short: the first loses, the second is short", tostring(data.picks[1].loss ~= nil and data.picks[1].sub == nil) .. " "
        .. tostring(data.picks[2].loss) .. " " .. data.picks[2].sub, "true nil only 3 crafts: Item 60 cannot be bought")
end)

T.section("steps of whole batches", function()
    local world = { recipes = { World.recipe(1, 90, 1, { { 50, 1 } }), World.recipe(2, 50, 2, { { 51, 1 } }) }, judge = { 1 },
        stock = {}, prices = { [51] = World.market(1000) }, facts = { [90] = { sell = 5000, bind = 0 } } }
    local _, rows = World.state(world)
    T.eq("a maker of two", Drawn(OrderOf(rows, {}, { 1, 3 }), world).picks[1].stepper.step, 2)
end)

T.section("at the merchant", function()
    local function Rows(order, overrides, over)
        local _, _, ctx = Drawn(order, overrides, over)
        local out = {}
        for i, row in ipairs(OV.MerchantRows(order, ctx)) do out[i] = row.itemId .. " " .. row.name .. " " .. row.toBuy end
        return table.concat(out, "; ")
    end
    T.eq("nothing a vendor sells", Rows(Both()), "")
    local vendors = { prices = { [8150] = World.fixed(279), [HIDE] = World.fixed(990) } }
    T.eq("what is left to buy, not what is made", Rows(Both(), vendors), "8150 Deeprock Salt 102")
    vendors.stock = { [8150] = 200 }
    T.eq("owned in full", Rows(Both(), vendors), "")
    local order = Both()
    order.ways[HIDE] = "buy"
    T.eq("bought ready", Rows(order, vendors), "8172 Cured Thick Hide 120")

    -- added at a max of 38c, a vendor asks now
    local dear = { prices = { [8153] = World.fixed(600) } }
    local vine = RowOf(Drawn(Both(), dear).total.rows, "Wildvine")
    T.eq("above its max: in the table, red", vine.cols[3] .. " " .. vine.cols[4] .. " " .. vine.cols[5] .. " "
        .. Color(vine.colColors[4]), "buy 140 6s 38c " .. RED)
    T.eq("above its max: not at the merchant", Rows(Both(), dear), "")
    T.eq("at its max", Rows(Both(), { prices = { [8153] = World.fixed(38) } }), "8153 Wildvine 140")
    T.eq("under its max", Rows(Both(), { prices = { [8153] = World.fixed(30) } }), "8153 Wildvine 140")
    local _, planned = World.state({ prices = { [8153] = World.fixed(28) } })
    T.eq("a vendor's from the start has no max", Rows(OrderOf(planned, { [HIDE] = "make" }, { LEGGINGS, 50 }), dear),
        "8153 Wildvine 100")

    -- a recipe the game changed, or he does not know any more: nothing is bought for it
    local vest = World.recipe(VEST, 8211, 1, { { 4304, 14 }, { 8153, 2 }, { HIDE, 1 } }, { name = "Wild Leather Vest" })
    local salt = { prices = { [8150] = World.fixed(279) }, recipes = { vest } }
    T.eq("a changed recipe: only the other's", Rows(Both(), salt), "8150 Deeprock Salt 82")
    local known = World.ctx().recipes
    T.eq("a forgotten recipe: only the other's", Rows(Both(), { prices = salt.prices },
        { recipeOf = function(id) return id ~= VEST and known[id] or nil end }), "8150 Deeprock Salt 82")
    T.eq("a maker not read since an update: as saved", Rows(Both(), { prices = salt.prices },
        { recipeOf = function(id) if id == 10482 then return false, "Tailoring" end return known[id] end }),
        "8150 Deeprock Salt 102")
    -- ... and the max price is still the lowest the table shows, the changed recipe's too
    T.eq("a changed recipe's max price still holds", Rows(Both(), { prices = { [8153] = World.fixed(39) },
        recipes = { vest } }), "")

    local rows = OV.MerchantRows(Both(), { stock = {},
        priceOf = function(itemId) return 5, itemId == 8150 and "fixed" or "market" end })
    T.check("needs no judgement", #rows == 1 and rows[1].toBuy == 120 and rows[1].name == "item 8150")
end)

-- Recipes not learned --------------------------------------------------------------------

local PATTERN, SOLD = 7449, { type = "vendor", itemId = 7449, cost = 12000 }
local TAUGHT = { type = "trainer", trainingCost = 1800 }
-- A recipe of the world as one he has not learned: its data's source, World.toLearn's answers.
local function Grey(recipe, source, answers)
    local copy = {}
    for key, value in pairs(recipe) do copy[key] = value end
    copy.toLearn = World.toLearn(source, answers)
    return copy
end
local function Learn(data)
    local out = {}
    for i, row in ipairs(data.picks) do
        local lines = {}
        for l, line in ipairs(row.learn or {}) do lines[l] = line.text end
        out[i] = table.concat(lines, " + ")
    end
    return table.concat(out, "; ")
end
local function CostNotes(data)
    local out = {}
    for i, note in ipairs(data.cost.boxes[2].notes) do
        out[i] = note.text or note.label .. " " .. note.amount
    end
    return table.concat(out, "; ")
end
local NAMED = { profession = "Leatherworking", profKey = "leatherworking", skill = 275,
    patternName = function(itemId) return itemId == PATTERN and "Pattern: Vest" or nil end }

T.section("what to learn first", function()
    local known = Drawn(Both(), nil, NAMED)
    T.eq("all known: nothing", Learn(known) .. CostNotes(known), "; to buy 42g 84s 88c")
    local function Now(vest, hide, order)
        local recipes = {}
        if vest then recipes[#recipes + 1] = vest end
        if hide then recipes[#recipes + 1] = hide end
        return (Drawn(order or Both(), { recipes = recipes }, NAMED))
    end
    local VEST_TEXT = "Learn first: Pattern: Vest, 1g 20s at a vendor."
    local HIDE_TEXT = "Learn first: Cured Thick Hide, Taught by any Leatherworking trainer, 18s."

    local data = Now(Grey(World.VEST, SOLD, { skill = 290 }))
    T.eq("a recipe: under its row alone", Learn(data), "; " .. VEST_TEXT)
    T.eq("its name in grey, the other as ever", Color(data.picks[1].color) .. "; " .. Color(data.picks[2].color),
        "1 0.82 0; 0.55 0.55 0.55")
    T.eq("its pattern", data.picks[2].learn[1].itemId, PATTERN)
    T.eq("the cost beside the sums", CostNotes(data), "to buy 42g 84s 88c; plus learning 1g 20s")
    T.eq("which stay", BoxText(known.cost), (BoxText(data.cost):gsub(" %(plus learning 1g 20s%)", "")))
    T.eq("and all else", PickText(data.picks) .. Each(data) .. Lines(data.total.rows) .. BoxColors(data.cost),
        PickText(known.picks) .. Each(known) .. Lines(known.total.rows) .. BoxColors(known.cost))

    data = Now(nil, Grey(World.HIDE, TAUGHT))
    T.eq("a maker: under both that use it, known ones", Learn(data), HIDE_TEXT .. "; " .. HIDE_TEXT)
    T.eq("their names as ever", Color(data.picks[1].color) .. "; " .. Color(data.picks[2].color), "1 0.82 0; 1 0.82 0")
    T.eq("counted once", CostNotes(data), "to buy 42g 84s 88c; plus learning 18s")

    data = Now(Grey(World.VEST, SOLD), Grey(World.HIDE, TAUGHT))
    T.eq("both", Learn(data), HIDE_TEXT .. "; " .. VEST_TEXT .. " + " .. HIDE_TEXT)
    T.eq("both: together", CostNotes(data), "to buy 42g 84s 88c; plus learning 1g 38s")

    -- each by its own ways
    local order = Both()
    order.picks[1].ways = { [HIDE] = "buy" }
    T.eq("bought ready there: nothing to learn for it", Learn(Now(nil, Grey(World.HIDE, TAUGHT), order)), "; " .. HIDE_TEXT)
    order.picks[2].ways = { [HIDE] = "buy" }
    data = Now(nil, Grey(World.HIDE, TAUGHT), order)
    T.check("bought everywhere: nothing at all", Learn(data) == "; " and not CostNotes(data):find("learning"))

    -- a recipe of the order that also makes a reagent of another one
    local bag = World.recipe(903, 905, 1, { { HIDE, 1 }, { 4304, 1 } }, { name = "Bag" })
    local hide = Grey(World.HIDE, TAUGHT)
    local world = { recipes = { bag, hide }, judge = { 903, 10482 }, facts = { [905] = { sell = 9000, bind = 0 },
        [HIDE] = { sell = 5000, bind = 0 } } }
    local _, rows = World.state(world)
    data = Drawn(OrderOf(rows, { [HIDE] = "make" }, { 903, 2 }, { 10482, 1 }), world, NAMED)
    T.eq("itself and as a maker", Learn(data), HIDE_TEXT .. "; Learn first: Taught by any Leatherworking trainer, 18s.")
    T.check("itself and as a maker: once", CostNotes(data):find("plus learning 18s", 1, true), CostNotes(data))
end)

T.section("a maker is to be learned only when something is left to make", function()
    local HIDE_TEXT = "Learn first: Cured Thick Hide, Taught by any Leatherworking trainer, 18s."
    local function Now(hides, order)
        local data = Drawn(order or Both(), { recipes = { Grey(World.HIDE, TAUGHT) }, stock = { [HIDE] = hides } }, NAMED)
        return Learn(data) .. " / " .. tostring(CostNotes(data):match("plus learning.*")), data
    end
    local text, data = Now(1000)
    T.eq("all owned: no line, no cost", text, ";  / nil")
    T.check("... as its row says", RowOf(data.total.rows, "Cured Thick Hide").toMake == nil
        or RowOf(data.total.rows, "Cured Thick Hide").toMake == 0)
    T.eq("one short: the recipe that is short", (Now(119)), "; " .. HIDE_TEXT .. " / plus learning 18s")
    T.eq("the first uses the stock up", (Now(100)), "; " .. HIDE_TEXT .. " / plus learning 18s")
    T.eq("not enough for the first", (Now(99)), HIDE_TEXT .. "; " .. HIDE_TEXT .. " / plus learning 18s")

    -- the recipe itself is to be learned whatever is owned
    data = Drawn(Both(), { recipes = { Grey(World.VEST, SOLD), Grey(World.HIDE, TAUGHT) }, stock = { [HIDE] = 1000 } }, NAMED)
    T.eq("the recipe itself stays", Learn(data) .. " / " .. CostNotes(data):match("plus learning.*"),
        "; Learn first: Pattern: Vest, 1g 20s at a vendor. / plus learning 1g 20s")

    -- a material of what is made, with a maker of its own
    local salt = Grey(World.recipe(904, 8150, 5, { { 4304, 1 } }, { name = "Salt Shaker" }), { type = "trainer", trainingCost = 500 })
    local function Deep(stock)
        local world = { recipes = { salt, Grey(World.HIDE, TAUGHT) } }
        local _, rows = World.state(world)
        local order = OrderOf(rows, { [HIDE] = "make" }, { LEGGINGS, 1 }, { VEST, 1 })
        world.stock = stock
        local deep = Drawn(order, world, NAMED)
        return (Learn(deep):gsub("Learn first: ", ""):gsub(", Taught by any Leatherworking trainer", ""))
            .. " / " .. tostring(CostNotes(deep):match("plus learning.*"))
    end
    T.eq("both makers; what the first left over serves the second", Deep({}),
        "Cured Thick Hide, 18s. + Salt Shaker, 5s.; Cured Thick Hide, 18s. / plus learning 23s")
    T.eq("the item owned: nor its materials' maker", Deep({ [HIDE] = 3 }), ";  / nil")
    T.eq("the material owned", Deep({ [8150] = 3 }), "Cured Thick Hide, 18s.; Cured Thick Hide, 18s. / plus learning 18s")
end)

T.section("the line tells the way that is counted", function()
    local function At(copper) return function() return copper, "Auctionator", 0 end end
    local function Now(source, answers)
        local data = Drawn(Both(), { recipes = { Grey(World.VEST, source, answers) } }, NAMED)
        return Learn(data):gsub("^; Learn first: ", "") .. " / " .. tostring(CostNotes(data):match("plus learning.*"))
    end
    T.eq("the vendor under the auction house", Now(SOLD, { auction = At(50000) }),
        "Pattern: Vest, 1g 20s at a vendor. / plus learning 1g 20s")
    T.eq("the auction house under the vendor", Now(SOLD, { auction = At(5000) }),
        "Pattern: Vest, 50s at the auction house (Auctionator, today). / plus learning 50s")
    T.eq("owned", Now(SOLD, { auction = At(5000), location = function() return { type = "bags" } end }),
        "The pattern is in your bags: use it to learn the recipe. / nil")
    T.eq("no cost known", Now({ type = "drop", itemId = PATTERN }), "Pattern: Vest is a drop. / plus learning")

    local function Tip(source)
        return Drawn(Both(), { recipes = { Grey(World.VEST, source) } }, NAMED).cost.boxes[2].notes[2].tooltip
    end
    local WHAT = "What learning the recipes named below costs. It is not part of these sums."
    T.eq("the note's tooltip", Tip(SOLD), WHAT)
    T.eq("without an amount it says why", Tip({ type = "drop", itemId = PATTERN }),
        WHAT .. " Not known in gold for all of them.")
end)

T.section("what learning costs", function()
    local OWNED = { location = function() return { type = "bags" } end }
    local FAVOR = { type = "vendor", itemId = PATTERN, currency = { name = "Merchant's Favor", amount = 30 } }
    local function Note(vest, hide)
        local data = Drawn(Both(), { recipes = { vest, hide } }, NAMED)
        return (CostNotes(data):gsub("^to buy 42g 84s 88c;? ?", "")), data
    end
    local function Vest(source, answers) return Grey(World.VEST, source, answers) end
    T.eq("the pattern owned: nothing", Note(Vest(SOLD, OWNED), World.HIDE), "")
    T.eq("owned, the other for gold", Note(Vest(SOLD, OWNED), Grey(World.HIDE, TAUGHT)), "plus learning 18s")
    T.eq("a currency is no gold", Note(Vest(FAVOR), World.HIDE), "plus learning")
    T.eq("one not known: no amount for the other either", Note(Vest(FAVOR), Grey(World.HIDE, TAUGHT)), "plus learning")
    T.eq("owned, the other not known", Note(Vest(SOLD, OWNED), Grey(World.HIDE, { type = "trainer" })), "plus learning")
    T.eq("a drop", Note(Vest({ type = "drop", itemId = PATTERN }), World.HIDE), "plus learning")
    T.eq("the cheapest way", Note(Vest(SOLD, { auction = function() return 5000, "Auctionator", 0 end }), World.HIDE),
        "plus learning 50s")

    -- it cannot be told (a price addon raised an error)
    local broken = Vest(SOLD)
    broken.toLearn.Facts = function() error("no answer") end
    LazyProf.Debug = function() end
    local text, data = Note(broken, World.HIDE)
    T.check("cannot be told: no line, no amount, the rest stands", text == "plus learning" and Learn(data) == "; "
        and data.cost.boxes[3].amount == "26g 97s 30c", text .. Learn(data))
    T.eq("still grey", Color(data.picks[2].color), "0.55 0.55 0.55")

    -- no sum: nothing to add to
    data = Drawn(Both(), { recipes = { Vest(SOLD) }, prices = { [8153] = false } }, NAMED)
    T.eq("without a sum", BoxText(data.cost), NO_SUM)
    T.eq("... the row still says it", Learn(data), "; Learn first: Pattern: Vest, 1g 20s at a vendor.")
end)

T.section("to learn: names on their way, another profession, no judgement", function()
    local vest = Grey(World.VEST, SOLD)
    local data = Drawn(Both(), { recipes = { vest } }, { profession = "Leatherworking", patternName = function() end })
    local line = data.picks[2].learn[1]
    T.eq("the pattern's name still to come", line.text .. " " .. line.itemId .. " " .. tostring(line.loading),
        "Learn first: The pattern, 1g 20s at a vendor. 7449 true")
    local tailors = Grey(World.HIDE, TAUGHT, { profKey = "tailoring" })
    data = Drawn(Both(), { recipes = { tailors } }, NAMED)
    T.eq("a maker of another profession", data.picks[1].learn[1].text,
        "Learn first: Cured Thick Hide, Taught by any Tailoring trainer, 18s.")
    data = Drawn(Both(), { recipes = { vest, Grey(World.HIDE, TAUGHT) } }, NAMED, { kind = "notice", key = "noAddon" })
    T.eq("no judgement: said all the same", Learn(data),
        "Learn first: Cured Thick Hide, Taught by any Leatherworking trainer, 18s.; Learn first: Pattern: Vest, "
        .. "1g 20s at a vendor. + Learn first: Cured Thick Hide, Taught by any Leatherworking trainer, 18s.")
    T.eq("... grey", Color(data.picks[2].color), "0.55 0.55 0.55")
    data = Drawn(Both(), { recipes = { Grey(World.HIDE, TAUGHT) } }, { recipeOf = function(id)
        if id ~= VEST then return World.ctx({ recipes = { Grey(World.HIDE, TAUGHT) } }).recipes[id] end
    end, profession = "Leatherworking" })
    T.eq("a recipe that is gone needs no maker", Learn(data),
        "Learn first: Cured Thick Hide, Taught by any Leatherworking trainer, 18s.; ")
end)

T.section("at the merchant: recipes and makers to learn", function()
    local function Rows(recipes)
        local overrides = { recipes = recipes, prices = { [8150] = World.fixed(279), [8153] = World.fixed(30) } }
        local _, _, ctx = Drawn(Both(), overrides)
        local out = {}
        for i, row in ipairs(OV.MerchantRows(Both(), ctx)) do out[i] = row.itemId .. " " .. row.toBuy end
        return table.concat(out, "; ")
    end
    local all = Rows({})
    T.eq("fixture", all, "8153 140; 8150 102")
    T.eq("a recipe to learn", Rows({ Grey(World.VEST, SOLD) }), all)
    T.eq("a maker to learn", Rows({ Grey(World.HIDE, TAUGHT) }), all)
end)

T.section("nothing handed in is changed", function()
    local order = Both()
    local copy = Both()
    local function Alike(a, b)
        if type(a) ~= "table" or type(b) ~= "table" then return a == b end
        for key, value in pairs(a) do if not Alike(value, b[key]) then return false end end
        for key in pairs(b) do if a[key] == nil then return false end end
        return true
    end
    Drawn(order)
    T.check("the order", Alike(order, copy))
end)

-- Orders of two recipes over random goods, seen at other prices and with other stock than
-- they were made with: a sum is there or a recipe says why not, and no max moves.
-- "Thick Leather: 4s 80c (was 5s 4c); ..." of the hover, without its first and last line.
local function NewMaxes(update)
    local out = {}
    for i = 2, #update.tooltip - 1 do out[#out + 1] = update.tooltip[i].text end
    return table.concat(out, "; ")
end

T.section("new max prices to take", function()
    local order = Both()
    local data = Drawn(order)
    T.check("nothing would change: no button", data.picks[1].update == nil and data.picks[2].update == nil)

    -- Min profit of 15s instead of 10s: worked out by the plan of now
    local clicks
    data, clicks = Drawn(order, { minLeave = 1500 })
    local update = data.picks[1].update
    T.eq("Min profit changed: a button", update.text, "Update max prices")
    T.eq("... the hover says for what", update.tooltip[1].text,
        "Max prices of this recipe at the prices known now and your Min profit of 15s:")
    local _, rows = World.state({ minLeave = 1500 })
    local plan = P.Build(rows[LEGGINGS], World.STOCK)
    local now = P.Maxes({ { plan = plan, ways = { [HIDE] = "make" } } })
    local was = P.Maxes({ { plan = order.picks[1].plan, ways = { [HIDE] = "make" } } })
    local Money, want = LazyProf.ProfitReport.Money, {}
    for _, id in ipairs({ 4304, 8153, 8171, 8150 }) do
        T.check("fixture: another max " .. id, now[id].max < was[id].max)
        want[#want + 1] = World.NAMES[id] .. ": " .. Money(now[id].max) .. " (was " .. Money(was[id].max) .. ")"
    end
    T.eq("... each material that changes, new and old", NewMaxes(update), table.concat(want, "; "))
    T.eq("... and that nothing is scanned", update.tooltip[#update.tooltip].text, "It does not fetch new prices.")
    T.eq("the max prices drawn are still the saved ones", Column(data.total.rows, 5), MAXES)
    update.onClick()
    T.check("a click hands the plan of now and the way it is sold over", clicks[1].id == LEGGINGS
        and clicks[1].mode == "vendor" and P.Same(clicks[1].plan, plan))
    order.picks[1].plan = clicks[1].plan
    data = Drawn(order, { minLeave = 1500 })
    T.check("taken: gone here, still there on the other recipe", data.picks[1].update == nil and data.picks[2].update ~= nil)

    -- only what the ways in use show counts
    order = Both()
    data = Drawn(order, { prices = { [HIDE] = World.market(1400) } })
    local shown = data.picks[1].update and NewMaxes(data.picks[1].update) or ""
    T.check("a price of the way not in use moves no max shown", not shown:find("Cured Thick Hide", 1, true), shown)

    T.eq("under Min profit: no new ones", Drawn(Both(), { prices = { [4304] = World.market(900) } }).picks[1].update, nil)
    T.eq("a price missing: none", Drawn(Both(), { prices = { [8153] = false } }).picks[1].update, nil)
    T.eq("no judgement: none", Drawn(Both(), nil, nil, { kind = "noBook" }).picks[1].update, nil)
end)

T.section("new max prices and the way a reagent is got", function()
    -- added while the hide could only be bought; made it is cheaper now
    local ready = World.market(990)
    local _, rows = World.state({ prices = { [HIDE] = ready, [8171] = false } })
    local order = OrderOf(rows, {}, { LEGGINGS, 50 })
    T.check("fixture: only bought", rows[LEGGINGS] and not order.picks[1].plan.nodes[3].offer.make)
    local update = Drawn(order, { prices = { [HIDE] = ready } }).picks[1].update
    local text = update and NewMaxes(update) or "no button"
    T.check("he can make it now", text:find("Cured Thick Hide: can be made now", 1, true), text)
    T.check("but goes on buying it: no max price for what it is made from", not text:find("; Thick Hide: ", 1, true), text)

    -- making it is chosen, and does not leave Min profit any more
    order = Both()
    update = Drawn(order, { prices = { [HIDE] = ready, [8171] = false } }).picks[1].update
    text = update and NewMaxes(update) or "no button"
    T.check("the way in use goes: said", text:find("Cured Thick Hide: bought from now on, not made", 1, true), text)
end)

T.section("new max prices follow the way the recipe is sold in the order", function()
    -- the leggings listed at 2g: at auction they leave more, so their max prices are higher
    local world = { sales = { [8212] = World.market(20000) } }
    local _, rows = World.state({ mode = "auction", sales = world.sales })
    local order = OrderOf(rows, { [HIDE] = "make" }, { LEGGINGS, 50, "auction" })
    T.eq("added at auction, the tab sells to a vendor: nothing to take", Drawn(order, world).picks[1].update, nil)
    T.eq("... nor with the tab at auction", Drawn(order, { sales = world.sales, mode = "auction" }).picks[1].update, nil)
    local _, vendorRows = World.state(world)
    local vendor = OrderOf(vendorRows, { [HIDE] = "make" }, { LEGGINGS, 50 })
    T.eq("added for a vendor, the tab at auction: nothing to take",
        Drawn(vendor, { sales = world.sales, mode = "auction" }).picks[1].update, nil)

    -- a dearer leather: the vendor's price leaves nothing, the listing does
    local dear = { sales = world.sales, prices = { [4304] = World.market(700) } }
    T.eq("fixture: for a vendor there are none", Drawn(vendor, dear).picks[1].update, nil)
    local data, clicks = Drawn(order, dear)
    T.check("at auction there are, whatever the tab shows", data.picks[1].update ~= nil)
    data.picks[1].update.onClick()
    local _, now = World.state({ sales = world.sales, prices = dear.prices, mode = "auction" })
    T.check("... those of the auction sale, and it stays one", clicks[1].mode == "auction"
        and P.Same(clicks[1].plan, P.Build(now[LEGGINGS], World.STOCK)))
end)

T.section("new max prices of a recipe the game changed", function()
    local vest = World.recipe(VEST, 8211, 1, { { 4304, 14 }, { 8153, 2 }, { HIDE, 1 } }, { name = "Wild Leather Vest" })
    local order = Both()
    local data, clicks = Drawn(order, { recipes = { vest } })
    T.eq("changed: what to do, and the button for it", data.picks[2].sub .. " / " .. data.picks[2].update.text,
        "recipe changed: update max prices / Update max prices")
    T.eq("the other one has nothing to take", data.picks[1].update, nil)
    data.picks[2].update.onClick()
    order.picks[2].plan = clicks[1].plan
    data = Drawn(order, { recipes = { vest } })
    T.check("taken: the line and the button go, the sums are back", data.picks[2].sub == nil
        and data.picks[2].update == nil and data.cost.boxes[1].amount ~= "-")

    data = Drawn(Both(), { recipes = { vest }, prices = { [4304] = World.market(900) } })
    T.eq("changed and under Min profit: says why there is no button", data.picks[2].sub .. " / " .. tostring(data.picks[2].update),
        "recipe changed, and under your Min profit now / nil")
    data = Drawn(Both(), { recipes = { vest }, prices = { [8153] = false } })
    T.eq("changed and a price missing", data.picks[2].sub .. " / " .. tostring(data.picks[2].update),
        "recipe changed; no price for Wildvine / nil")
end)

T.section("a changed recipe no vendor buys, sold at auction", function()
    local world = { sales = { [8212] = World.market(20000) }, facts = { [8212] = { sell = 0, bind = 0 } }, mode = "auction" }
    local _, rows = World.state(world)
    local order = OrderOf(rows, { [HIDE] = "make" }, { LEGGINGS, 50, "auction" })
    order.picks[1].plan.nodes[1].n = 18
    T.eq("the tab at auction: the button", Drawn(order, world).picks[1].sub, "recipe changed: update max prices")
    world.mode = "vendor"
    local pick = Drawn(order, world).picks[1]
    T.eq("the tab sells to a vendor: the same", pick.sub .. " / " .. pick.update.text,
        "recipe changed: update max prices / Update max prices")
end)

-- To disenchant -----------------------------------------------------------------------------

local GAUNTLETS, SHARD, HARD = 8347, 11177, 5001
local DUST, ESSENCE, BRILLIANT = 11176, 16202, 14343   -- green armour of item level 51 to 55
local MATERIALS = { [SHARD] = "Small Radiant Shard", [DUST] = "Dream Dust", [ESSENCE] = "Lesser Eternal Essence",
    [BRILLIANT] = "Small Brilliant Shard", [GAUNTLETS] = "Dragonscale Gauntlets", [HARD] = "Hard Leather" }
local function Gear(quality, level, sell, bind)
    return { sell = sell or 0, bind = bind or 0, quality = quality, level = level, class = 4 }
end
local function Laid(base, over)
    for key, value in pairs(over or {}) do base[key] = value end
    return base
end
-- Recipe 1 makes `yield` gauntlets of two pieces of leather at 1g each; each gives one shard at
-- 3g, 2g 85s after the cut.
local function Shards(over, yield)
    return Laid({ recipes = { World.recipe(1, GAUNTLETS, yield or 1, { { HARD, 2 } }, { name = "Gauntlets" }) },
        judge = { 1 }, stock = {}, prices = { [HARD] = World.market(10000) }, names = MATERIALS,
        facts = { [GAUNTLETS] = Gear(3, 44, 11600) }, materials = { [SHARD] = World.market(30000) } }, over)
end
local function ToDisenchant(n, yield)
    local _, rows = World.state(Shards({ mode = "disenchant" }, yield))
    return OrderOf(rows, {}, { 1, n, "disenchant" })
end

T.section("sold by disenchanting", function()
    local order = ToDisenchant(10)
    for _, mode in ipairs({ "vendor", "auction", "disenchant" }) do   -- whatever the Profit tab shows
        local data = Drawn(order, Shards({ mode = mode }))
        T.eq(mode .. ": tag, and nothing to say", PickText(data.picks), "Gauntlets x10 [Disenchant]")
        T.eq(mode .. ": each", Each(data), "Each: cost 2g, disenchants for 2g 85s")
        T.eq(mode .. ": no loss, nothing new to take", tostring(data.picks[1].loss) .. tostring(data.picks[1].update), "nilnil")
        local boxes = data.cost.boxes
        T.eq(mode .. ": what the boxes say", boxes[1].caption .. " " .. boxes[1].amount .. " " .. boxes[1].notes[1].text
            .. "; " .. boxes[3].amount, "Sells for 28g 50s on average; 8g 50s")
        T.eq(mode .. ": blue", BoxColors(data.cost), BLUE .. ", " .. BLUE)
        T.check(mode .. ": no word of unsold", #boxes[3].notes == 1 and boxes[3].notes[1].label == "at max prices")
    end
    T.eq("each: of a craft of three, for one", Each(Drawn(ToDisenchant(4, 3), Shards(nil, 3))),
        "Each: cost 66s 67c, disenchants for 2g 85s")

    -- beside a recipe for a vendor: what is unsold counts again
    local both = Shards({ judge = { 1, VEST } })
    local _, rows = World.state(both)
    local data = Drawn(OrderOf(rows, { [HIDE] = "make" }, { 1, 10, "disenchant" }, { VEST, 20 }), both)
    local boxes = data.cost.boxes
    T.check("with another way beside it", boxes[1].caption == "Sells for" and #boxes[1].notes == 0
        and Color(boxes[1].amountColor) == BLUE and boxes[3].notes[1].label == "unsold", BoxText({ boxes = { boxes[2] } }))
    order = OrderOf(rows, { [HIDE] = "make" }, { 1, 10, "disenchant" }, { VEST, 20 })
    order.picks[2].n, order.picks[2].made = 0, 20
    T.eq("a finished one does not count as another way", Drawn(order, both).cost.boxes[1].notes[1].text, "on average")
end)

T.section("nothing to disenchant it into, or no price", function()
    local now = os.time({ year = 2026, month = 12, day = 21, hour = 12 })
    local function Sub(name, over, want)
        for _, mode in ipairs({ "vendor", "auction", "disenchant" }) do
            local data = Drawn(ToDisenchant(10), Shards(Laid({ mode = mode, scan = { now = now, age = 0 } }, over)))
            local row = data.picks[1]
            T.eq(name .. ", " .. mode, tostring(row.sub), want)
            T.check(name .. ", " .. mode .. ": no sums", data.cost.boxes[1].amount == "-" and data.cost.boxes[3].amount == "-"
                and row.info == nil and row.loss == nil and row.update == nil and row.tag == "Disenchant")
        end
    end
    local SOUL = { [GAUNTLETS] = Gear(3, 44, 11600, 1) }
    Sub("no price", { materials = {} }, "no price for Small Radiant Shard")
    Sub("an old price", { materials = { [SHARD] = World.market(30000, 4) } }, "price of Small Radiant Shard is from 17 Dec")
    Sub("Enchanting lost", { facts = SOUL },
        "Dragonscale Gauntlets binds when picked up, and this character has no Enchanting")
    Sub("no gear", { facts = { [GAUNTLETS] = { sell = 11600, bind = 0 } } }, "Dragonscale Gauntlets cannot be disenchanted")
    Sub("not known", { facts = { [GAUNTLETS] = Gear(3, 10, 11600) } },
        "what Dragonscale Gauntlets disenchants into is not known yet")
    Sub("a shard for a copper", { materials = { [SHARD] = World.market(1) } },
        "Dragonscale Gauntlets disenchants into less than one copper at these prices")
    Sub("loading", { facts = { [GAUNTLETS] = false } }, "loading")
    T.eq("with Enchanting it counts", Drawn(ToDisenchant(10), Shards({ facts = SOUL, enchanting = true })).picks[1].sub, nil)
end)

T.section("a loss by disenchanting", function()
    local function Loss(material, over)
        local _, rows = World.state(Shards({ mode = "disenchant" }))
        return Drawn(OrderOf(rows, {}, { 1, 1, "disenchant" }), Shards(Laid({ prices = { [HARD] = World.market(11907) },
            materials = { [SHARD] = material } }, over))).picks[1].loss
    end
    local function First(loss) return loss.text:match("^.-%.") end
    local function Hover(loss)
        local out = {}
        for i, line in ipairs(loss.tooltip) do out[i] = line.text end
        return table.concat(out, " | ", 2)
    end
    local CUT = "The materials it disenchants into count after the auction house's 5% cut."
    local loss = Loss(World.market(10587))
    T.eq("of today", First(loss), "Loses 1g 37s 57c at today's prices, on average.")
    T.eq("the hover: the cut", Hover(loss), CUT)
    T.eq("a shard seen yesterday", First(Loss(World.market(10587, 1))), "Loses 1g 37s 57c at the last known prices, on average.")
    local info = World.market(10587)
    info.ageDays = nil
    T.eq("... on a day nobody noted", First(Loss(info)), "Loses 1g 37s 57c at the last known prices, on average.")
    info = World.market(10587)
    info.yours = true
    T.eq("his own price is of today", First(Loss(info)), "Loses 1g 37s 57c at today's prices, on average.")
    T.eq("... and the hover says it is his", Hover(Loss(info)), CUT .. " | Counts your own price for Small Radiant Shard.")
    T.check("a listing of the item itself does not count", First(Loss(World.market(10587),
        { sales = { [GAUNTLETS] = World.market(90000, 1) } })) == "Loses 1g 37s 57c at today's prices, on average.")

    -- three materials: each counts for the day, each own price has its line
    local dust, shard = World.market(300), World.market(9001)
    dust.yours, shard.yours = true, true
    local three = { facts = { [GAUNTLETS] = Gear(2, 53) },
        materials = { [DUST] = dust, [ESSENCE] = World.market(4000, 1), [BRILLIANT] = shard } }
    loss = Loss(nil, three)
    T.check("one of three seen yesterday", loss.text:find("at the last known prices, on average.", 1, true), loss.text)
    T.eq("a line for each own price", Hover(loss), CUT .. " | Counts your own price for Dream Dust."
        .. " | Counts your own price for Small Brilliant Shard.")
end)

T.section("an order says the same whatever the Profit tab sells to", function()
    -- a vest for a vendor, leggings at auction, gauntlets to disenchant
    local function Same(name, over, change, wantUpdate)
        local world = Laid({ recipes = Shards().recipes, judge = { VEST, LEGGINGS, 1 }, sales = { [8212] = World.market(20000) },
            prices = { [HARD] = World.market(10000) }, materials = { [SHARD] = World.market(30000) },
            facts = { [GAUNTLETS] = Gear(3, 44, 11600) }, names = Laid(Laid({}, World.NAMES), MATERIALS) }, nil)
        local rows = {}
        for i, mode in ipairs({ "vendor", "auction", "disenchant" }) do
            world.mode = mode
            local _, judged = World.state(world)
            local id = world.judge[i]
            rows[id] = judged[id]
        end
        local order = OrderOf(rows, { [HIDE] = "make" }, { VEST, 20 }, { LEGGINGS, 50, "auction" }, { 1, 10, "disenchant" })
        if change then change(order) end
        for key, value in pairs(over or {}) do
            world[key] = type(value) == "table" and type(world[key]) == "table" and key ~= "recipes"
                and Laid(Laid({}, world[key]), value) or value
        end
        local first, buttons
        for _, mode in ipairs({ "vendor", "auction", "disenchant" }) do
            world.mode = mode
            local data = Drawn(order, world)
            local text = Dump(data)
            first = first or text
            T.check(name .. ": " .. mode, text == first, PickText(data.picks))
            buttons = {}
            for i, row in ipairs(data.picks) do buttons[i] = row.update and "yes" or "no" end
            T.eq(name .. ": " .. mode .. ": new max prices to take", table.concat(buttons, " "), wantUpdate)
        end
    end
    local NOBODY = { [8212] = { sell = 0, bind = 0 }, [GAUNTLETS] = Gear(3, 44) }
    T.eq("fixture: the vest is no gear", World.ctx().facts(8211).class, nil)
    Same("as added", nil, nil, "no no no")
    Same("another Min profit", { minLeave = 1500 }, nil, "yes yes yes")
    Same("no vendor buys two of them", { facts = NOBODY }, nil, "no no no")
    Same("... and another Min profit", { facts = NOBODY, minLeave = 1500 }, nil, "yes yes yes")
    Same("the vest is gear too", { facts = { [8211] = Gear(3, 44, 8002) }, minLeave = 1500 }, nil, "yes yes yes")
    Same("all lose", { prices = { [4304] = World.market(3000), [HARD] = World.market(90000) } }, nil, "no no no")
    Same("a reagent without a price", { prices = { [8153] = false }, facts = NOBODY, minLeave = 1500 }, nil, "no no yes")
    Same("a shard without a price", { materials = { [SHARD] = false } }, nil, "no no no")
    Same("data on its way", { facts = { [8153] = false } }, nil, "no no no")
    local function Changed(order) for _, pick in ipairs(order.picks) do pick.plan.nodes[1].n = 5 end end
    Same("all changed", { facts = NOBODY }, Changed, "yes yes yes")
    Same("changed, reagents without a price", { facts = NOBODY, prices = { [8153] = false, [HARD] = false } }, Changed, "no no no")
    Same("changed, an old price", { facts = NOBODY, prices = { [8153] = World.market(28, 5), [HARD] = World.market(28, 5) } },
        Changed, "no no no")
    Same("changed, under Min profit", { facts = NOBODY, minLeave = 900000 }, Changed, "no no no")
    Same("changed, nobody pays", { facts = { [8211] = { sell = 0, bind = 0 }, [8212] = { sell = 0, bind = 0 } },
        sales = { [8212] = false }, materials = { [SHARD] = false } }, Changed, "no no no")
end)

T.section("a changed recipe to disenchant", function()
    local function Sub(over)
        local order = ToDisenchant(10)
        order.picks[1].plan.nodes[1].n = 5
        local data, clicks = Drawn(order, Shards(Laid({ facts = { [GAUNTLETS] = Gear(3, 44) } }, over)))
        return data.picks[1].sub, data.picks[1].update, clicks
    end
    local sub, update, clicks = Sub()
    T.eq("no vendor buys it, the tab sells to one", sub, "recipe changed: update max prices")
    update.onClick()
    T.eq("the click keeps the way it is sold", clicks[1].mode, "disenchant")
    T.eq("a reagent without a price", (Sub({ prices = {} })), "recipe changed; no price for Hard Leather")
    T.eq("a shard without one", (Sub({ materials = {} })), "recipe changed; no price for Small Radiant Shard")
    T.eq("under Min profit", (Sub({ minLeave = 20000 })), "recipe changed, and under your Min profit now")
end)

T.section("random worlds: new max prices", function()
    math.randomseed(20261224)
    local E, offered, other = World.engine, 0, 0
    local wrongSale, wrongPlan, stays, tooLow = 0, 0, 0, 0
    local modes, choice = { "vendor", "auction", "disenchant" }, { "buy", "make" }
    local gear = { [8211] = Gear(3, 44, 8002), [8212] = Gear(3, 44) }   -- no vendor buys the leggings
    for _ = 1, 400 do
        local prices, sales = {}, {}
        for _, id in ipairs({ 4304, 8153, 8171, 8150, HIDE }) do
            if math.random(12) > 1 then prices[id] = World.market(math.random(20, 1500), math.random(0, 3)) end
        end
        for _, id in ipairs({ 8211, 8212 }) do
            sales[id] = math.random(4) > 1 and World.market(math.random(3000, 30000), math.random(0, 3)) or false
        end
        local world = { prices = prices, sales = sales, minLeave = math.random(0, 3) * 500, facts = {},
            materials = { [SHARD] = math.random(4) > 1 and World.market(math.random(3000, 30000), math.random(0, 3)) or nil } }
        for _, id in ipairs({ 8211, 8212 }) do if math.random(2) == 1 then world.facts[id] = gear[id] end end
        local judged = {}
        for _, mode in ipairs(modes) do
            local _, rows = World.state({ prices = prices, sales = sales, minLeave = world.minLeave, mode = mode,
                materials = world.materials, facts = world.facts })
            judged[mode] = rows
        end
        for _, id in ipairs({ LEGGINGS, VEST }) do
            for i = 0, 5 do   -- each way, read from a judgement in each of the other two
                local mode, from = modes[i % 3 + 1], modes[(i + (i < 3 and 1 or 2)) % 3 + 1]
                local want, sold = judged[mode][id], E.SoldAs(judged[from][id], mode, world.minLeave)
                if sold then
                    other = other + 1
                    if sold.S ~= want.S or sold.leaves ~= want.leaves or sold.group ~= want.group then wrongSale = wrongSale + 1 end
                    if not P.Same(P.Build(sold, World.STOCK), P.Build(want, World.STOCK)) then wrongPlan = wrongPlan + 1 end
                end
            end
        end
        local order = Both()
        order.picks[1].mode, order.picks[2].mode = modes[math.random(3)], modes[math.random(3)]
        order.ways[HIDE], world.mode = choice[math.random(2)], modes[math.random(3)]
        local data, clicks = Drawn(order, world)
        for i, row in ipairs(data.picks) do
            if row.update then
                offered = offered + 1
                row.update.onClick()
                local plan = clicks[#clicks].plan
                order.picks[i].plan = plan
                -- whole batches, every auction-priced unit bought at its new max price
                local pick, sold = order.picks[i], judged[order.picks[i].mode][order.picks[i].id]
                local alone = { plan = plan, n = P.Batch(plan, order.ways), ways = order.ways,
                    sale = { S = sold.S, vendorS = sold.vendorS } }
                local sum = P.Sum({ alone }, nil, nil, World.priceOf(World.ctx({ prices = prices, mode = pick.mode })))
                if sum.atMax and sum.atMax < alone.n * world.minLeave then tooLow = tooLow + 1 end
            end
        end
        for _, row in ipairs(Drawn(order, world).picks) do if row.update then stays = stays + 1 end end
    end
    T.eq("sold the other way: the figures of a judgement in that mode", wrongSale, 0)
    T.eq("... and the same max prices", wrongPlan, 0)
    T.eq("a button pressed is gone", stays, 0)
    T.eq("at the new max prices a craft leaves Min profit", tooLow, 0)
    T.check("enough of both was tried", offered > 100 and other > 300, offered .. " " .. other)
end)

T.section("random orders", function()
    local MODES = { "vendor", "auction", "disenchant" }
    local seed = 11
    local function Random(from, to)
        seed = seed * 16807 % 2147483647
        return from + seed % (to - from + 1)
    end
    local bad, seen = { unsaid = 0, needless = 0, moved = 0, sum = 0, merchant = 0, mode = 0, crafts = 0, loss = 0, number = 0, reason = 0, note = 0 }, { orders = 0, sums = 0, short = 0, vendor = 0, dear = 0, losses = 0, named = 0 }
    for _ = 1, 1500 do
        local recipes, id = {}, 0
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
        local judge = { Add(21, 1, 1), Add(22, 1, 1) }
        local facts = { [21] = { sell = Random(200, 9000), bind = 0 }, [22] = { sell = Random(200, 9000), bind = 0 } }
        if Random(1, 4) == 1 then facts[21].sell = 0 end
        for item = 21, 22 do   -- (some of it gear)
            if Random(1, 3) > 1 then facts[item] = Gear(3, 44, facts[item].sell, Random(1, 6) == 1 and 1 or 0) end
        end
        for item = 1, 9 do facts[item] = { sell = Random(0, 20), bind = Random(1, 12) == 1 and 1 or 0 } end
        local function Day()
            local prices, stock = {}, {}
            for item = 1, 9 do
                local kind = Random(1, 20)
                prices[item] = kind <= 13 and World.market(Random(1, 900), Random(1, 12) == 1 and 4 or 0)
                    or kind <= 19 and World.fixed(Random(1, 900)) or false
                if Random(1, 2) == 1 then stock[item] = Random(1, 90) end
            end
            return { recipes = recipes, prices = prices, facts = facts, stock = stock, judge = judge, minLeave = Random(0, 500),
                materials = { [SHARD] = Random(1, 6) > 1 and World.market(Random(200, 12000), Random(1, 8) == 1 and 4 or 0) or nil },
                sales = { [21] = Random(1, 4) > 1 and World.market(Random(200, 12000), Random(1, 6) == 1 and 4 or 0) or false } }
        end
        local first, second = Day(), Day()
        local _, rows = World.state(first)
        local ways = {}
        for item = 1, 5 do ways[item] = Random(1, 2) == 1 and "make" or "buy" end
        local order = OrderOf(rows, ways, { judge[1], Random(1, 30), MODES[Random(1, 3)] }, { judge[2], Random(1, 30), MODES[Random(1, 3)] })
        for _, pick in ipairs(order.picks) do   -- (each its own)
            pick.ways = {}
            for item = 1, 5 do pick.ways[item] = Random(1, 2) == 1 and "make" or "buy" end
        end
        local data, _, ctx = Drawn(order, second)
        for itemId, make in pairs(data.sum.makes) do   -- (one maker an item)
            for recipeId, recipe in pairs(recipes) do
                local by = recipe.output == itemId and (data.sum.crafts[recipeId] or {})
                if by and (by[1] or 0) + (by[2] or 0) ~= make.crafts then bad.crafts = bad.crafts + 1 end
            end
        end
        seen.orders = seen.orders + 1
        local node = order.picks[1].plan.nodes[1]
        local count = node.n
        for _, n in ipairs({ count, 50 }) do   -- as saved, and as if the game had changed it since
            node.n = n
            local all
            for _, mode in ipairs(MODES) do
                second.mode = mode
                local drawn = Dump((Drawn(order, second)))
                all = all or drawn
                if drawn ~= all then bad.mode = bad.mode + 1 end
            end
        end
        node.n = count
        -- Warned exactly when it loses alone, whatever the number; the material named is above its max.
        local lost, count = 0, 0
        for i, pick in ipairs(order.picks) do
            local row, judged = data.picks[i], World.state(second).result
            local S
            for _, r in ipairs(judged.rows) do
                if r.recipe.id == pick.id and r.auction then
                    S = pick.mode == "disenchant" and r.disenchant.S or pick.mode == "auction" and r.auction.S or r.vendorS
                end
            end
            local function Leaves(n)
                return P.Sum({ { plan = pick.plan, n = n, sale = S and { S = S, vendorS = 0 } } }, pick.ways, nil, ctx.priceOf).profit
            end
            local all, batch = Leaves(pick.n), Leaves(P.Batch(pick.plan, pick.ways))
            local loses = not row.sub and all and all < 0 or false
            if loses ~= (row.loss ~= nil) then bad.loss = bad.loss + 1 end
            if all and (all < 0) ~= (batch < 0) then bad.number = bad.number + 1 end
            if row.loss then
                count, lost = count + 1, lost - all
                if row.loss.text:find("Loses " .. LazyProf.ProfitReport.Money(-all) .. " at today's prices", 1, true) ~= 1 then bad.loss = bad.loss + 1 end
                local item, most = row.loss.text:match("Item (%d+) costs .-, your max price is (.*)%.$")
                -- (weighed by what the crafts use, so over a whole batch)
                local own = P.Maxes({ pick }, pick.ways)
                local walk = P.Walk({ { plan = pick.plan, n = P.Batch(pick.plan, pick.ways) } }, pick.ways, nil)
                local worst = 0
                for itemId, entry in pairs(own) do
                    if entry.max then worst = math.max(worst, (ctx.priceOf(itemId) - entry.max) * walk.items[itemId].buy) end
                end
                item = tonumber(item)
                if item then seen.named = seen.named + 1 end
                local over = item and own[item] and own[item].max and (ctx.priceOf(item) - own[item].max) * walk.items[item].buy or 0
                if over ~= worst or item and LazyProf.ProfitReport.Money(own[item].max) ~= most then bad.reason = bad.reason + 1 end
            end
        end
        seen.losses = seen.losses + count
        if LossNote(data) ~= (count > 0 and (count == 1 and "1 recipe loses " or "2 recipes lose ") .. LazyProf.ProfitReport.Money(lost) or nil) then
            bad.note = bad.note + 1
        end
        local said = (data.picks[1].sub or data.picks[2].sub) ~= nil
        local shown = data.cost.boxes[3].amount ~= "-"
        if not shown and not said then bad.unsaid = bad.unsaid + 1 end
        if shown and said then bad.needless = bad.needless + 1 end
        if shown then
            seen.sums = seen.sums + 1
            local total = 0
            for _, row in ipairs(data.total.rows) do total = total + (row.toBuy or 0) * (row.price or 0) end
            if total ~= data.sum.stillToBuy then bad.sum = bad.sum + 1 end
        end
        if #data.sum.short > 0 then seen.short = seen.short + 1 end
        local maxes = P.Maxes(order.picks, ways)
        for _, row in ipairs(data.total.rows) do
            local entry = maxes[row.itemId]
            if entry and row.max ~= entry.max then bad.moved = bad.moved + 1 end
        end
        local buys = {}
        for _, row in ipairs(data.total.rows) do
            local _, kind = ctx.priceOf(row.itemId)
            local above = maxes[row.itemId] and maxes[row.itemId].max and (row.price or 0) > maxes[row.itemId].max
            if (row.toBuy or 0) > 0 and kind == "fixed" and above then seen.dear = seen.dear + 1 end
            if (row.toBuy or 0) > 0 and kind == "fixed" and not above then buys[row.itemId] = row.toBuy end
        end
        for _, row in ipairs(OV.MerchantRows(order, ctx)) do
            seen.vendor = seen.vendor + 1
            if buys[row.itemId] ~= row.toBuy then bad.merchant = bad.merchant + 1 end
            buys[row.itemId] = nil
        end
        if next(buys) then bad.merchant = bad.merchant + 1 end
    end
    T.eq("random: without a sum a recipe says why", bad.unsaid, 0)
    T.eq("random: with a sum none complains", bad.needless, 0)
    T.eq("random: no max moves", bad.moved, 0)
    T.eq("random: Buy x Price is still to buy", bad.sum, 0)
    T.eq("random: the merchant's rows are the table's, none above its max", bad.merchant, 0)
    T.eq("random: the crafts of each recipe are all crafts", bad.crafts, 0)
    T.eq("random: the same whatever the Profit tab sells to", bad.mode, 0)
    T.eq("random: warned exactly when it loses", bad.loss, 0)
    T.eq("random: ... and so does any other number of crafts", bad.number, 0)
    T.eq("random: the material named is the worst above its max", bad.reason, 0)
    T.eq("random: the note adds the losses up", bad.note, 0)
    T.check("random: enough losses", seen.losses > 300 and seen.named > 100, seen.losses .. " " .. seen.named)
    T.check("random: enough was tried", seen.sums > 300 and seen.short > 100 and seen.vendor > 500 and seen.dear > 50,
        seen.orders .. " " .. seen.sums .. " " .. seen.short .. " " .. seen.vendor .. " " .. seen.dear)
end)

T.finish()
