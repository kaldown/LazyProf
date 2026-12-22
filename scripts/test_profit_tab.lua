-- scripts/test_profit_tab.lua
--
-- The Profit tab in the window (WoW Forever, always there): its
-- head (status, Sell to, the amount a craft must leave, the order, the cost
-- amount, the auction notice), the list drawn from the profit view, and what
-- each click changes. The real window on the fake UI; the real Profit:TabState
-- and its cache, with the book, the requirement and the judgement stubbed: the
-- judgement runs the real engine on the recipes and prices of the owner's
-- reports (vendor, a craft must leave 10s) and is counted.
--
-- Run from the addon root:  lua5.1 scripts/test_profit_tab.lua

package.path = "./?.lua;" .. package.path
local W = require("scripts.lib.window")
local fakeui = require("scripts.lib.fakeui")
local T = require("scripts.lib.check").new()

local PROFIT_FILES = { "Modules/Profit/Report.lua", "Modules/Profit/Engine.lua", "Modules/Profit/Items.lua",
    "Modules/Profit/Profit.lua" }

-- The recipes and prices of the reports (as in test_profit_view) -------------------

local function PInfo(kind, price, source, age)
    return { kind = kind, price = price, source = source, ageDays = age, tooOld = false, disagree = false }
end
local function Today(p) return PInfo("market", p, "Auctionator, today", 0) end
local function Vendor(p) return PInfo("fixed", p, "vendor (list)", nil) end
local NAMES = { [4304] = "Thick Leather", [8172] = "Cured Thick Hide", [8153] = "Wildvine", [8171] = "Thick Hide",
    [8150] = "Deeprock Salt", [9101] = "Fixed Thread", [9102] = "Auction Dye" }
local function NameOf(id) return NAMES[id] or ("item " .. id) end
local function Rec(id, name, output, reagents)
    local r = { id = id, name = name, learned = true, output = output, qmin = 1, qmax = 1, reagents = {} }
    for i, pair in ipairs(reagents) do r.reagents[i] = { itemId = pair[1], count = pair[2] } end
    return r
end
local RECIPES = {
    [10572] = Rec(10572, "Wild Leather Leggings", 8212, { { 4304, 16 }, { 8153, 2 }, { 8172, 2 } }),
    [10482] = Rec(10482, "Cured Thick Hide", 8172, { { 8171, 1 }, { 8150, 1 } }),
    [10544] = Rec(10544, "Wild Leather Vest", 8211, { { 4304, 12 }, { 8153, 2 }, { 8172, 1 } }),
    [10574] = Rec(10574, "Wild Leather Cloak", 8214, { { 4304, 16 }, { 8153, 2 }, { 8172, 2 } }),
    [9001] = Rec(9001, "Never Cloak", 9201, { { 9101, 1 }, { 9102, 1 } }),
    [9002] = Rec(9002, "Fixed Belt", 9202, { { 9101, 1 } }),
}
local JUDGE = { 10572, 10544, 10574, 9001, 9002 }
local PRICES = { [4304] = Today(499), [8153] = Today(33), [8171] = Today(691), [8150] = Today(283),
    [9101] = Vendor(900), [9102] = Today(50) }
local SELL = { [8212] = 11585, [8211] = 8002, [8214] = 9017, [9201] = 1500, [9202] = 2000 }
local STOCK = { [4304] = 100, [8150] = 18 }

-- The window with the Profit tab at the cap (Tailoring at 300 reads the book above).
local function load(opts)
    opts = opts or {}
    local env = W.load(opts.family or "forever", PROFIT_FILES)
    local addon = env.addon
    env.line = "tailoring"
    env.addon.Client.GetLine = function() return env.line, 300, 300 end
    addon.db.profile.profit = { minLeave = 1000, mode = "vendor", sort = "leaves" }
    env.house = opts.house == nil and "EU-PvP-Alliance" or (opts.house or nil)
    env.judges, env.tabStates, env.yours = 0, 0, {}

    local book = { savedAt = 1, count = 6, recipes = {} }
    addon.ProfitBook = {
        Capture = function() return book, { ms = 1 } end,
        All = function() return { tailoring = book, alchemy = book } end,
        Current = function() return true end,
        Learned = function() return {} end,
    }
    addon.Pathfinder.Requirement = function() return env.requirement end
    addon.ProfitPrices = {
        HouseKey = function() return env.house end,
        SetYours = function(_, itemId, copper)
            env.yours[#env.yours + 1] = { itemId = itemId, copper = copper }
            addon.Profit:Invalidate()
            return true
        end,
    }
    local E = addon.ProfitEngine
    -- env.realItems: item ids whose facts are asked of the real ProfitItems, and
    -- the names then read by the real name reader (env.itemNames through the client).
    addon.Profit.Judgement = function(profKey, _, _, o)
        env.judges = env.judges + 1
        local names, nameless, waiting = NameOf, {}, nil
        if env.realItems then
            local Items = addon.ProfitItems
            Items:BeginRun()
            local met = {}
            for _, id in ipairs(env.realItems) do met[id] = Items:Facts(id) or false end
            names, nameless, waiting = addon.Profit.NameReader(met)
        end
        local function PriceOf(id)
            local house = addon.CharStore:Get().profitHouse
            local own = env.yoursAt and house and env.yoursAt[house]
            return (own and own[id]) or (env.prices or PRICES)[id] or { kind = "none", source = "none" }
        end
        local result = E.Judge({
            mode = o.mode, minLeave = o.minLeave, cutPercent = 5, staleDays = 3,
            recipes = RECIPES, judge = JUDGE,
            price = PriceOf,
            market = function() return { kind = "none", source = "none" } end,
            facts = function(id) return { sell = SELL[id] or 0, bind = 0 } end,
            bound = function() return false end,
            stock = STOCK,
        })
        local head = { mode = o.mode, minLeave = o.minLeave, book = { learned = #JUDGE }, loading = 0, names = names,
            nameless = nameless, namelessSet = waiting,
            sources = { auctionator = true }, todayCount = 4, marketCount = 4, yoursCount = 0 }
        return result, head, STOCK
    end
    local tabState = addon.Profit.TabState
    addon.Profit.TabState = function(self, ...)
        env.tabStates = env.tabStates + 1
        return tabState(self, ...)
    end
    env.window:Update(W.path({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true,
        actualSkill = 300, currentSkill = 300 }))
    return env
end

local function plain(text) return W.plain(text) end

local function recipeRow(window, name)
    for i, row in ipairs(window.list.rows) do
        if row.desc.kind == "recipe" and row.desc.text == name then return row, i end
    end
end

local function openRecipes(window)
    local out = {}
    for _, row in ipairs(window.list.rows) do
        if row.desc.kind == "recipe" and row.desc.toggle == "open" then out[#out + 1] = row.desc.text end
    end
    return table.concat(out, ",")
end

local function rowWithText(window, needle)
    for i, row in ipairs(window.list.rows) do
        local text = row.desc.text
        if type(text) == "string" and text:find(needle, 1, true) then return row, i end
    end
end

local function chipsText(window)
    for _, row in ipairs(window.list.rows) do
        if row.desc.kind == "chips" then
            local list = {}
            for i, c in ipairs(row.desc.chips) do list[i] = c.text .. " [" .. tostring(c.tag or "ok") .. "]" end
            return table.concat(list, ", ")
        end
    end
end

local function enter(ui, box, text)
    box:SetFocus()
    box:SetText(text)
    ui.fire(box, "OnEnterPressed")
end

T.section("the head and the list on the reports' figures", function()
    local env = load()
    local window, head = env.window, env.window.profitHead
    T.eq("the Profit tab shown", window.tab, "profit")
    T.check("the head is built and shown", head ~= nil and head.shown)
    T.eq("one judgement", env.judges, 1)
    T.eq("known", head.known.text, "5 recipes you know")
    T.eq("prices", head.prices.text, "Prices: Auctionator, today")
    T.check("prices ticked", head.tick.shown)
    T.eq("Sell to label", head.sellLabel.text, "Sell to")
    T.eq("Sell to buttons", head.sell.buttons.vendor.text .. " / " .. head.sell.buttons.auction.text,
        "Vendor - sure / Auction - if it sells")
    T.eq("vendor selected", head.sell:GetSelected(), "vendor")
    T.eq("Z label", head.minLabel.text, "A craft must leave at least")
    T.eq("Z box", plain(head.minBox:GetText()), "10s")
    T.eq("Z box width", head.minBox.width, 56)
    T.eq("Z hint", head.minHint.text, "sets the pay at most figures")
    T.eq("Sort label", head.sortLabel.text, "Sort by")
    T.eq("Sort shows", head.sort.button.overrideText, "Leaves most")
    T.eq("cost label", head.maxLabel.text, "Skip crafts that cost over")
    T.eq("cost box empty", head.maxBox:GetText(), "")
    T.eq("cost box width", head.maxBox.width, 56)
    T.check("no notice in vendor mode", not head.notice.shown)
    T.eq("list title", window.listTitle.title.text, "Your recipes - most profitable first")
    T.check("list title counts", (window.listTitle.right.text or ""):find("earn", 1, true) ~= nil,
        window.listTitle.right.text)
    T.check("the head sits between the status line and the list title",
        -head.points[1][5] >= 52 and -window.listTitle.points[1][5] == -head.points[1][5] + head.height)
    local legs = recipeRow(window, "Wild Leather Leggings")
    T.check("the leggings drawn", legs ~= nil)
    T.eq("the first row is open on first show", openRecipes(window), "Wild Leather Leggings")
    T.check("its reagent table", rowWithText(window, "16 Thick Leather") ~= nil)
    T.check("a Today cell is a button with a house key",
        rowWithText(window, "16 Thick Leather").desc.colButtons[2] ~= nil)
end)

T.section("asked once per redraw, never on another tab", function()
    local env = load()
    local window = env.window
    local before = env.tabStates
    window:Render()
    T.eq("one ask per Render", env.tabStates - before, 1)
    before = env.tabStates
    window:RenderTab()
    T.eq("one ask per RenderTab", env.tabStates - before, 1)
    T.eq("no new judgement for a redraw", env.judges, 1)
    env.ui.fire(window.tabs.buttons[2], "OnClick")
    T.eq("Shopping shown", window.tab, "shopping")
    before = env.tabStates
    window:Render()
    T.eq("not asked on Shopping", env.tabStates - before, 0)
    T.check("the head hidden on Shopping", not window.profitHead.shown)
    window.frame:Hide()
    env.ui.fire(window.tabs.buttons[3], "OnClick")
    before = env.tabStates
    window:Refresh()
    T.eq("not asked while hidden", env.tabStates - before, 0)
end)

T.section("Sell to judges once and redraws", function()
    local env = load()
    local window, head = env.window, env.window.profitHead
    env.ui.fire(head.sell.buttons.auction, "OnClick")
    T.eq("mode saved", env.addon.db.profile.profit.mode, "auction")
    T.eq("one more judgement", env.judges, 2)
    T.check("the notice shows", head.notice.shown)
    T.check("the notice text", (head.noticeText.text or ""):find("Potential, not sure.", 1, true) == 1)
    T.eq("notice box style", head.notice.style, "potential")
    T.eq("auction sort options in the menu", #fakeui.openMenu(head.sort.button).radios, 3)
    env.ui.fire(head.sell.buttons.vendor, "OnClick")
    T.eq("back to vendor", env.addon.db.profile.profit.mode, "vendor")
    T.check("notice gone", not head.notice.shown)
end)

T.section("the order and the cost amount judge nothing", function()
    local env = load()
    local window, head = env.window, env.window.profitHead
    local menu = fakeui.openMenu(head.sort.button)
    T.eq("two orders in vendor mode", #menu.radios, 2)
    T.check("leaves checked", menu.radios[1].isSelected() and not menu.radios[2].isSelected())
    menu.radios[2].setSelected()
    T.eq("sort saved", env.addon.db.profile.profit.sort, "return")
    T.eq("title", window.listTitle.title.text, "Your recipes - best return first")
    T.eq("Sort shows", head.sort.button.overrideText, "Best return")
    T.eq("no judgement", env.judges, 1)

    enter(env.ui, head.maxBox, "5000")
    T.eq("cost amount saved", env.addon.db.profile.profit.maxCost, 5000)
    T.check("counts name it", (window.listTitle.right.text or ""):find("over 50s", 1, true) ~= nil,
        window.listTitle.right.text)
    T.eq("box shows it as the view writes money", plain(head.maxBox:GetText()), "50s")
    enter(env.ui, head.maxBox, "0")
    T.eq("0 refused", env.addon.db.profile.profit.maxCost, 5000)
    T.eq("old text back", plain(head.maxBox:GetText()), "50s")
    enter(env.ui, head.maxBox, "abc")
    T.eq("abc refused", env.addon.db.profile.profit.maxCost, 5000)
    enter(env.ui, head.maxBox, "  ")
    T.eq("empty clears", env.addon.db.profile.profit.maxCost, nil)
    T.eq("box empty", head.maxBox:GetText(), "")
    T.eq("still no judgement", env.judges, 1)
end)

T.section("the amount a craft must leave", function()
    local env = load()
    local head = env.window.profitHead
    enter(env.ui, head.minBox, "5s")
    T.eq("saved", env.addon.db.profile.profit.minLeave, 500)
    T.eq("judged again", env.judges, 2)
    T.eq("box", plain(head.minBox:GetText()), "5s")
    enter(env.ui, head.minBox, "abc")
    T.eq("refused", env.addon.db.profile.profit.minLeave, 500)
    T.eq("old text back", plain(head.minBox:GetText()), "5s")
    T.eq("no judgement for a refused text", env.judges, 2)
    enter(env.ui, head.minBox, "0")
    T.eq("0 allowed", env.addon.db.profile.profit.minLeave, 0)
    T.eq("box 0", plain(head.minBox:GetText()), "0c")
end)

T.section("one row open at a time, the first only until a hand click", function()
    local env = load()
    local window = env.window
    local vest = recipeRow(window, "Wild Leather Vest")
    env.ui.fire(vest, "OnClick", "LeftButton")
    T.eq("the vest opened, the leggings closed", openRecipes(window), "Wild Leather Vest")
    T.eq("no judgement", env.judges, 1)
    vest = recipeRow(window, "Wild Leather Vest")
    env.ui.fire(vest, "OnClick", "LeftButton")
    T.eq("closed by hand", openRecipes(window), "")
    window:Render()
    T.eq("the first does not open again", openRecipes(window), "")
    env.addon.db.profile.profit.sort = "return"
    window:Render()
    T.eq("nor after another order", openRecipes(window), "")
    local legs = recipeRow(window, "Wild Leather Leggings")
    env.ui.fire(legs.chevron, "OnClick", "LeftButton")
    T.eq("the chevron opens", openRecipes(window), "Wild Leather Leggings")
    T.eq("open follows the recipe", window.profitUi.open, 10572)
end)

T.section("folds", function()
    local env = load()
    local window = env.window
    local function foldRow()
        for _, row in ipairs(window.list.rows) do
            if row.desc.kind == "group" and row.desc.fold then return row end
        end
    end
    local fold = foldRow()
    T.check("a fold head", fold ~= nil)
    local name = fold.desc.fold
    local count = #window.list.rows
    env.ui.fire(fold, "OnClick", "LeftButton")
    T.eq("opened", window.profitUi.folds[name], true)
    T.check("more rows", #window.list.rows > count)
    env.ui.fire(foldRow(), "OnClick", "LeftButton")
    T.eq("closed again", window.profitUi.folds[name], false)
    T.eq("as before", #window.list.rows, count)
    T.eq("no judgement", env.judges, 1)
end)

T.section("the number of crafts", function()
    local env = load()
    local window = env.window
    local row = rowWithText(window, "Crafts")
    T.eq("one craft at first", row.input:GetText(), "1")
    enter(env.ui, row.input, "10")
    T.eq("kept for the recipe", window.profitUi.crafts[10572], 10)
    T.eq("chips of ten", chipsText(window),
        "160 Thick Leather [buy 60], 20 Wildvine [buy 20], 20 Thick Hide [buy 20], 20 Deeprock Salt [buy 2]")
    T.eq("box shows 10", rowWithText(window, "Crafts").input:GetText(), "10")
    for _, bad in ipairs({ "0", "10000", "2.5", "abc", "1e3", "0x10", "+5", "-1" }) do
        enter(env.ui, rowWithText(window, "Crafts").input, bad)
        T.eq(bad .. " refused", window.profitUi.crafts[10572], 10)
    end
    enter(env.ui, rowWithText(window, "Crafts").input, "9999")
    T.eq("9999 taken", window.profitUi.crafts[10572], 9999)
    T.eq("no judgement", env.judges, 1)
end)

T.section("a price of your own", function()
    local env = load()
    local window = env.window
    local row, index = rowWithText(window, "16 Thick Leather")
    env.ui.fire(row.colButtons[2], "OnClick", "LeftButton")
    local r, c = window.list:EditingCell()
    T.eq("editing the Today cell", tostring(r) .. "," .. tostring(c), index .. ",2")
    local box = window.list.editBox
    T.eq("holding today's price", plain(box:GetText()), "4s 99c")
    enter(env.ui, box, "4s 50c")
    T.eq("set", #env.yours == 1 and (env.yours[1].itemId .. "=" .. tostring(env.yours[1].copper)), "4304=450")
    T.eq("judged once", env.judges, 2)
    T.eq("box closed", window.list:EditingCell(), nil)

    row = rowWithText(window, "16 Thick Leather")
    env.ui.fire(row.colButtons[2], "OnClick", "LeftButton")
    enter(env.ui, window.list.editBox, "")
    T.eq("empty clears", #env.yours == 2 and (env.yours[2].itemId .. "=" .. tostring(env.yours[2].copper)), "4304=nil")

    row = rowWithText(window, "16 Thick Leather")
    env.ui.fire(row.colButtons[2], "OnClick", "LeftButton")
    local judges = env.judges
    enter(env.ui, window.list.editBox, "abc")
    T.eq("abc: no price set", #env.yours, 2)
    T.eq("abc: no judgement", env.judges, judges)
    local red, at = rowWithText(window, "did not understand 'abc'")
    T.check("a red line", red ~= nil and red.desc.color[1] == 1 and red.desc.color[2] < 0.5)
    local _, tableEnd = rowWithText(window, "16 Thick Leather")
    local lastCols = 0
    for i, rr in ipairs(window.list.rows) do if rr.desc.kind == "cols" then lastCols = i end end
    T.check("under the table", at and tableEnd and at == lastCols + 1, tostring(at) .. " after " .. lastCols)
    T.eq("in the card", red and red.desc.card, "profit:10572")
    fakeui.openMenu(window.profitHead.sort.button).radios[2].setSelected()
    T.check("gone at the next redraw", rowWithText(window, "did not understand") == nil)
end)

-- Prices, bags and item data redraw the tab at any moment: what is being typed stays.
T.section("a redraw while a number is typed", function()
    local env = load()
    local window = env.window
    env.ui.fire(rowWithText(window, "16 Thick Leather").colButtons[2], "OnClick", "LeftButton")
    window.list.editBox:type("1")
    window:Refresh()
    window.list.editBox:type("2s")
    T.eq("the price goes on where it was", window.list.editBox:GetText(), "12s")
    window.list.editBox:SetCursorPosition(1)
    window:Refresh()
    window.list.editBox:type("5")
    T.eq("at the cursor", window.list.editBox:GetText(), "152s")
    env.ui.fire(window.list.editBox, "OnEnterPressed")
    T.eq("and is the price saved", env.yours[1] and env.yours[1].copper, 15200)

    env.ui.fire(rowWithText(window, "16 Thick Leather").colButtons[2], "OnClick", "LeftButton")
    window:Refresh()
    window.list.editBox:type("3s")
    T.eq("nothing typed yet: the first key still replaces the price", window.list.editBox:GetText(), "3s")
    env.ui.fire(window.list.editBox, "OnEscapePressed")

    local box = rowWithText(window, "Crafts").input
    box:SetFocus()
    box:type("2")
    window:Refresh()
    box = rowWithText(window, "Crafts").input
    T.check("the Crafts box keeps the keyboard", box:HasFocus())
    box:type("5")
    T.eq("and what was typed", box:GetText(), "25")
    T.eq("not taken before Enter", window.profitUi.crafts[10572], nil)
    env.ui.fire(box, "OnEnterPressed")
    T.eq("taken with Enter", window.profitUi.crafts[10572], 25)
    box = rowWithText(window, "Crafts").input
    T.check("the box is done", not box:HasFocus() and box:GetText() == "25", box:GetText())
    box:SetFocus()
    box:type("9")
    env.ui.fire(box, "OnEscapePressed")
    window:Refresh()
    T.eq("Escape: nothing comes back", rowWithText(window, "Crafts").input:GetText(), "25")
    box = rowWithText(window, "Crafts").input
    box:SetFocus()
    box:type("9")
    env.addon.ProfitTab:OnRow(window, 10544)
    box = rowWithText(window, "Crafts").input
    T.check("another recipe's card: not carried over", box:GetText() == "1" and not box:HasFocus(), box:GetText())
end)

T.section("a refused price whose card is not shown: the list's first row", function()
    local env = load()
    local window = env.window
    env.addon.ProfitTab:CommitPrice(window, 99999, "abc")
    local first = window.list.rows[1].desc
    T.eq("first row", first.text, "did not understand 'abc'")
    T.check("red, in no card", first.color[1] == 1 and first.card == nil)
end)

T.section("each profession keeps its own list state", function()
    local env = load()
    local window = env.window
    local function switch(key)
        env.line = key
        window:Update(W.path({ professionKey = key, profession = key, steps = {}, gaps = {}, totalCost = 0,
            nothingLeft = true, actualSkill = 300, currentSkill = 300 }))
    end
    local function foldOpen()
        for _, row in ipairs(window.list.rows) do
            if row.desc.kind == "group" and row.desc.fold and row.desc.toggle == "open" then return row.desc.fold end
        end
    end
    -- Tailoring: the vest opened by hand, a fold open, a refused price, a price box open.
    env.ui.fire(recipeRow(window, "Wild Leather Vest"), "OnClick", "LeftButton")
    for _, row in ipairs(window.list.rows) do
        if row.desc.kind == "group" and row.desc.fold then env.ui.fire(row, "OnClick", "LeftButton"); break end
    end
    local fold = foldOpen()
    T.check("tailoring: a fold open", fold ~= nil)
    local row = rowWithText(window, "12 Thick Leather")
    env.ui.fire(row.colButtons[2], "OnClick", "LeftButton")
    enter(env.ui, window.list.editBox, "abc")
    T.check("tailoring: the red line", rowWithText(window, "did not understand") ~= nil)
    row = rowWithText(window, "12 Thick Leather")
    env.ui.fire(row.colButtons[2], "OnClick", "LeftButton")
    window.list.editBox:SetText("4s")
    T.check("tailoring: a box open", window.list:EditingCell() ~= nil)
    env.addon.ProfitTab:CommitPrice(window, 99999, "xyz")   -- a red line waiting for the next redraw

    switch("alchemy")
    T.eq("alchemy shown", window:ProfitProfession(), "alchemy")
    T.eq("alchemy: its first row open", openRecipes(window), "Wild Leather Leggings")
    T.eq("alchemy: no fold open", foldOpen(), nil)
    T.eq("alchemy: no box open", window.list:EditingCell(), nil)
    T.check("alchemy: no red line", rowWithText(window, "did not understand") == nil)

    switch("tailoring")
    T.eq("tailoring again: the vest open", openRecipes(window), "Wild Leather Vest")
    T.eq("tailoring again: its fold open", foldOpen(), fold)
    T.eq("tailoring again: no box open", window.list:EditingCell(), nil)
    T.check("tailoring again: no red line", rowWithText(window, "did not understand") == nil)
end)

T.section("the status line on the Profit tab and on the others", function()
    local env = load()
    local window, head = env.window, env.window.profitHead
    T.check("Profit: the window's status hidden", not window.status.shown)
    T.check("Profit: the count on the status line", head.known.points[1][2] == window.body
        and head.known.points[1][5] == -38 and head.known.shown)
    T.check("Profit: the prices on it too", head.prices.points[1][2] == window.body and head.prices.points[1][5] == -38)
    T.check("Profit: no More options switch", not window.moreBtn.shown)
    env.ui.fire(window.tabs.buttons[2], "OnClick")
    T.check("Shopping: the status line back", window.status.shown)
    T.check("Shopping: the head hidden", not head:IsVisible())
    env.ui.fire(window.tabs.buttons[3], "OnClick")
    env.requirement = "noAddon"
    env.addon.Profit:Invalidate()
    window:Render()
    T.check("a notice: the status line hidden too", not window.status.shown and not head:IsVisible())
    T.check("a notice: nothing clickable on the line", not window.moreBtn.shown)
end)

T.section("no profession: nothing of an old judgement stays", function()
    local env = load()
    local window = env.window
    T.check("a state at first", window.profitState ~= nil)
    env.line = nil   -- no profession window line any more
    window:ProfitRows()
    T.eq("state cleared", window.profitState, nil)
    T.eq("prefs cleared", window.profitPrefs, nil)
end)

T.section("no house key: no cell is a button", function()
    local env = load({ house = false })
    local row = rowWithText(env.window, "16 Thick Leather")
    T.check("no button", row and not (row.desc.colButtons and row.desc.colButtons[2]))
end)

-- At the smallest size every text of the head has its room, nothing overlaps
-- on a row, nothing leaves the window, and the list keeps 200.
local function checkFit(env, label)
    local window, head = env.window, env.window.profitHead
    local width = window.frame:GetWidth()
    local Widgets = env.addon.Widgets
    for name, span in pairs(head.spans) do
        if span.region and span.region.shown ~= false then
            if span.text then
                local need = Widgets.OneLineWidth(span.region)
                T.check(label .. ": " .. name .. " has its room", (span.region.width or 0) >= need,
                    tostring(span.region.width) .. " < " .. need)
            end
            T.check(label .. ": " .. name .. " inside the window", span.left >= 12 and span.right <= width - 12,
                span.left .. "-" .. span.right)
        end
    end
    for a, sa in pairs(head.spans) do
        for b, sb in pairs(head.spans) do
            if a < b and sa.row == sb.row and sa.region.shown ~= false and sb.region.shown ~= false then
                T.check(label .. ": " .. a .. " and " .. b .. " apart", sa.right <= sb.left or sb.right <= sa.left,
                    sa.left .. "-" .. sa.right .. " / " .. sb.left .. "-" .. sb.right)
            end
        end
    end
    local top = -window.list.frame.points[1][5]
    T.check(label .. ": the list keeps 200", window.frame:GetHeight() - top - 20 >= 200,
        window.frame:GetHeight() - top - 20)
end

T.section("the smallest window", function()
    local env = load()
    local window = env.window
    T.eq("460 wide", window.frame:GetWidth(), 460)
    window.frame:SetHeight(660)
    window:Render()
    checkFit(env, "vendor")
    env.ui.fire(window.profitHead.sell.buttons.auction, "OnClick")
    env.addon.db.profile.profit.maxCost = 1234567
    window:Render()
    checkFit(env, "auction")
end)

T.section("combat hides it with the window", function()
    local env = load()
    local window = env.window
    env.ui.event("PLAYER_REGEN_DISABLED")
    env.ui.combat = true
    T.check("hidden", not window.frame.shown)
    T.check("its head is not visible", not window.profitHead:IsVisible())
    env.ui.combat = false
    env.ui.event("PLAYER_REGEN_ENABLED")
    T.check("back", window.frame.shown and window.profitHead:IsVisible())
end)

T.section("Classic: nothing of it", function()
    local env = load({ family = "classic" })
    T.eq("Classic: no Profit tab", env.window.tab, "path")
    T.eq("Classic: no head built", env.window.profitHead, nil)
    T.eq("Classic: nothing judged", env.judges, 0)
end)

T.section("a notice instead of a list", function()
    local env = load()
    env.requirement = "noAddon"
    env.addon.Profit:Invalidate()
    env.window:Render()
    T.check("the head's controls hidden", not env.window.profitHead.shown)
    T.check("the notice line", #env.window.list.rows == 1 and env.window.list.rows[1].desc.kind == "line")
end)

-- What judges again and what only redraws ---------------------------------------------
--
-- Core/Init.lua's event handlers loaded over the window: every input of the
-- judgement, fired with the Profit tab shown at the cap (no leveling path) and
-- below it (a path shown), counting judgements, redraws, the leveling side's
-- stock scans and the planner's entry points.
local function withEvents(env, opts)
    opts = opts or {}
    local addon = env.addon
    _G.LibStub = function() return { NewAddon = function(_, a) return a end } end
    _G.GetBuildInfo = function() return "1.60.1", "70938", "", 16001 end
    _G.strlower = string.lower
    assert(loadfile("Core/Init.lua"))("LazyProf", addon)
    env.planner, env.scans, env.redraws, env.levelRefresh = 0, 0, 0, 0
    local P = addon.Pathfinder
    P.Calculate = function()
        env.planner = env.planner + 1
        P.currentPath = env.levelPath
        return env.levelPath
    end
    P.PlanRoutes = function() env.planner = env.planner + 1 end
    local plan = P.CalculateForProfession
    P.CalculateForProfession = function(...)
        env.planner = env.planner + 1
        return plan(...)
    end
    addon.Inventory.InvalidateCache = function() end
    local scan = addon.Inventory.ScanAll
    addon.Inventory.ScanAll = function(...)
        env.scans = env.scans + 1
        return scan(...)
    end
    if not opts.realItems then
        addon.ProfitItems = { LoadingCount = function() return #(env.loadingIds or {}) end,
            LoadingIds = function() return env.loadingIds or {} end }
    end
    env.factsAsked, env.itemFacts, env.itemNames = {}, {}, {}
    addon.Client.ItemFacts = function(_, id)
        env.factsAsked[id] = (env.factsAsked[id] or 0) + 1
        return env.itemFacts[id]
    end
    addon.Client.GetItemInfo = function(_, id) return env.itemNames[id] end
    addon.Client.AuctionHouseKey = function() return env.newHouse end
    addon.SaleValue.OnItemInfo = function() return false end
    addon.PriceManager.OnAuctionHouseVisited = function() end
    local render = env.window.Render
    env.window.Render = function(...)
        env.redraws = env.redraws + 1
        return render(...)
    end
    if opts.below then
        env.addon.Client.GetLine = function() return env.line, 250, 300 end
        env.levelPath = W.path({ actualSkill = 250, currentSkill = 250 })
        P.currentPath = env.levelPath
        env.window:Update(env.levelPath)
        if opts.tab then env.ui.fire(env.window.tabs.buttons[opts.tab], "OnClick") end
    else
        env.levelPath = W.path({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true,
            actualSkill = 300, currentSkill = 300 })
        if opts.tab then env.ui.fire(env.window.tabs.buttons[opts.tab], "OnClick") end
    end
    env.judges, env.redraws, env.scans, env.planner = 0, 0, 0, 0
    return env
end

local function counts(env)
    return string.format("judges=%d redraws=%d scans=%d planner=%d",
        env.judges, env.redraws, env.scans, env.planner)
end

local function settle(env)
    for _ = 1, 5 do env.ui.runTimers() end
end

T.section("events at the cap, the Profit tab shown", function()
    local env = withEvents(load())
    local addon, window = env.addon, env.window
    T.eq("the Profit tab shown", window.tab, "profit")

    addon:OnBagUpdate("BAG_UPDATE", 0)
    T.eq("bag change: nothing at once", counts(env), "judges=0 redraws=0 scans=0 planner=0")
    for _ = 1, 4 do addon:OnBagUpdate("BAG_UPDATE", 1) end
    settle(env)
    T.eq("bag changes: one judgement, one redraw, no leveling scan", counts(env),
        "judges=1 redraws=1 scans=0 planner=0")

    env.judges, env.redraws = 0, 0
    addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 12345, true)
    settle(env)
    T.eq("an item nothing waits for: nothing", counts(env), "judges=0 redraws=0 scans=0 planner=0")
    addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 4304, true)
    settle(env)
    T.eq("a reagent whose icon waits: a redraw only", counts(env), "judges=0 redraws=1 scans=0 planner=0")
    env.loadingIds = { 12345, 12346 }
    addon.Profit:Invalidate()
    window:Render()
    env.judges, env.redraws = 0, 0
    for _ = 1, 3 do addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 12345, true) end
    settle(env)
    T.eq("an item the judgement waits for, three events: one judgement, one redraw", counts(env),
        "judges=1 redraws=1 scans=0 planner=0")
    env.loadingIds = nil

    env.judges, env.redraws = 0, 0
    env.open = false
    addon:OnAuctionHouseClosed()
    addon:OnAuctionHouseClosed()
    settle(env)
    T.eq("auction house closed, profession window closed: one judgement", counts(env),
        "judges=1 redraws=1 scans=0 planner=0")
    env.open = true
    env.judges, env.redraws = 0, 0
    addon:OnAuctionHouseClosed()
    addon:OnAuctionHouseClosed()
    settle(env)
    T.eq("auction house closed, profession open: the leveling recalculation as today, one judgement",
        counts(env), "judges=1 redraws=1 scans=0 planner=1")

    env.judges, env.redraws, env.planner = 0, 0, 0
    addon:ProfitInputChanged("vendor price")
    settle(env)
    T.eq("a profit input alone: one judgement, one redraw", counts(env), "judges=1 redraws=1 scans=0 planner=0")
    env.judges, env.redraws = 0, 0
    addon:ProfitInputChanged("vendor price")
    addon:ScheduleRecalculation("vendor price seen")
    settle(env)
    T.eq("with a recalculation on its way: it redraws, one judgement", counts(env),
        "judges=1 redraws=1 scans=0 planner=1")

    env.judges, env.redraws, env.planner = 0, 0, 0
    addon.ProfitTab:CommitPrice(window, 4304, "4s 50c")
    settle(env)
    T.eq("own price: one judgement", env.judges, 1)
    env.judges = 0
    addon.ProfitTab:OnSort(window, "return")
    addon.ProfitTab:OnMaxCost(window, "5g")
    addon.ProfitTab:OnRow(window, 10574)
    settle(env)
    T.eq("sort, cost amount, row click: no judgement", env.judges, 0)
    T.eq("no planner call from any of them", env.planner, 0)

    env.judges, env.redraws = 0, 0
    window.frame:Hide()
    addon:OnBagUpdate("BAG_UPDATE", 0)
    addon:ProfitInputChanged("vendor price")
    settle(env)
    T.eq("window hidden: nothing judged", env.judges, 0)
    window.frame:Show()
    T.eq("shown again: judged once", env.judges, 1)

    env.judges = 0
    addon:Recalculate("skill changed")
    T.eq("a recalculation judges again", env.judges, 1)
    env.addon.Profit:Invalidate()
    env.judges = 0
    window:Refresh()
    T.eq("a redraw judges when the cache is gone", env.judges, 1)
    env.judges = 0
    window:Refresh()
    T.eq("a redraw again: the cache answers", env.judges, 0)
end)

T.section("events below the cap", function()
    -- The leveling side alone (Crafts tab): what it does today.
    local base = withEvents(load(), { below = true })
    T.eq("Crafts shown", base.window.tab, "path")
    base.addon:OnBagUpdate("BAG_UPDATE", 0)
    settle(base)
    T.eq("bag change, Crafts: the leveling refresh, no judgement", counts(base),
        "judges=0 redraws=1 scans=1 planner=0")
    base.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 4304, true)
    base.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 4305, true)
    settle(base)
    T.eq("item data, Crafts: nothing judged", base.judges, 0)
    T.eq("an icon redraw only where the Crafts tab waits (none here)", base.redraws, 1)
    base.redraws = 0
    base.ui.fire(base.window.tabs.buttons[3], "OnClick")
    T.eq("Profit chosen: the changes seen while it was not shown judge once", base.judges, 1)

    local env = withEvents(load(), { below = true, tab = 3 })
    T.eq("Profit shown below the cap", env.window.tab, "profit")
    env.addon:OnBagUpdate("BAG_UPDATE", 0)
    env.addon:OnBagUpdate("BAG_UPDATE", 1)
    settle(env)
    T.eq("bag change: the leveling refresh as today and one judgement", counts(env),
        "judges=1 redraws=1 scans=1 planner=0")
    env.loadingIds = { 12345 }
    env.addon.Profit:Invalidate()
    env.window:Render()
    env.judges, env.redraws, env.scans = 0, 0, 0
    env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 12345, true)
    settle(env)
    T.eq("item data waited for: one judgement, no planner", counts(env), "judges=1 redraws=1 scans=0 planner=0")
    env.loadingIds = nil
    env.judges, env.redraws = 0, 0
    env.addon.ProfitTab:CommitPrice(env.window, 4304, "4s")
    env.addon.ProfitTab:OnSort(env.window, "return")
    env.addon.ProfitTab:OnRow(env.window, 10574)
    settle(env)
    T.eq("own price, sort, row click: no planner call", env.planner, 0)
    T.eq("one judgement, for the price", env.judges, 1)
end)

T.section("the Profit tab not shown at the cap: nothing judges", function()
    local env = withEvents(load(), { tab = 2 })
    T.eq("Shopping shown", env.window.tab, "shopping")
    env.addon:OnBagUpdate("BAG_UPDATE", 0)
    env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 4304, true)
    env.addon:OnAuctionHouseClosed()
    env.open = false
    env.addon:OnAuctionHouseClosed()
    env.addon:ProfitInputChanged("vendor price")
    env.open = true
    settle(env)
    T.eq("no judgement", env.judges, 0)
    T.eq("no planner call but the auction house's recalculation", env.planner, 1)
end)

T.section("Classic: every event as today", function()
    local env = withEvents(load({ family = "classic" }))
    env.addon:OnBagUpdate("BAG_UPDATE", 0)
    env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 4304, true)
    env.addon:ProfitInputChanged("vendor price")
    settle(env)
    T.eq("bag change at the cap without a path: no refresh, no judgement", counts(env),
        "judges=0 redraws=0 scans=0 planner=0")
end)

T.section("item data: only what the kept judgement waits for, and only when it arrived", function()
    local FAIL, LATE = 9101, 9102
    local env = load()
    env.realItems = { FAIL, LATE }
    env = withEvents(env, { realItems = true })
    for id, name in pairs(NAMES) do env.itemNames[id] = name end
    env.addon.Profit:Invalidate()
    env.window:Render()
    T.eq("judged with two items loading", env.addon.ProfitItems:LoadingCount(), 2)
    env.judges, env.redraws = 0, 0
    for i = 1, 25 do
        env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 50000 + i, true)
        env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", FAIL, false)
    end
    settle(env)
    T.eq("50 events of unrelated items and of an item never served: no judgement", env.judges, 0)
    T.eq("... and no redraw", env.redraws, 0)
    env.itemFacts[LATE] = { sell = 100, bind = 0 }
    env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", LATE, true)
    env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 50001, true)
    settle(env)
    T.eq("the item waited for arrives: one judgement", env.judges, 1)
    env.judges = 0
    for i = 1, 10 do env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", FAIL, false) end
    env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", LATE, true)
    settle(env)
    T.eq("after it: the failing item and the answered one judge nothing", env.judges, 0)
end)

T.section("a name that arrives after the judgement, nothing loading", function()
    local env = load()
    env.realItems = {}
    env = withEvents(env, { realItems = true })
    for id, name in pairs(NAMES) do if id ~= 4304 and id ~= 9102 then env.itemNames[id] = name end end
    env.prices = {}
    for id, info in pairs(PRICES) do env.prices[id] = info end
    env.prices[9102] = nil   -- the Never Cloak cannot be judged: "no price for <Auction Dye>"
    env.addon.Profit:Invalidate()
    env.window:Render()
    T.eq("nothing loading", env.addon.ProfitItems:LoadingCount(), 0)
    T.check("the chip without the name", (chipsText(env.window) or ""):find("16 item 4304", 1, true) ~= nil,
        chipsText(env.window))
    local function reasonText()
        for _, row in ipairs(env.window.list.rows) do
            local d = row.desc
            for _, field in ipairs({ "sub", "text" }) do
                if type(d[field]) == "string" and d[field]:find("9102", 1, true) then return d[field] end
                if type(d[field]) == "string" and d[field]:find("Auction Dye", 1, true) then return d[field] end
            end
        end
    end
    for _, row in ipairs(env.window.list.rows) do
        if row.desc.kind == "group" and row.desc.fold then env.addon.ProfitTab:OnFold(env.window, row.desc.fold) end
    end
    T.check("a reason line names the item by number", (reasonText() or ""):find("item 9102", 1, true) ~= nil,
        tostring((reasonText())))
    env.judges, env.redraws = 0, 0
    env.itemNames[4304], env.itemNames[9102] = "Thick Leather", "Auction Dye"
    env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 4304, true)
    env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 9102, true)
    settle(env)
    T.eq("one judgement for the two names", env.judges, 1)
    T.check("the chip names it", (chipsText(env.window) or ""):find("16 Thick Leather", 1, true) ~= nil,
        chipsText(env.window))
    T.check("the reason line names it", (reasonText() or ""):find("Auction Dye", 1, true) ~= nil,
        tostring((reasonText())))
end)

T.section("the auction house opened with another key", function()
    local env = withEvents(load())
    env.yoursAt = { ["eu-pvp Horde"] = { [4304] = { kind = "market", price = 400, source = "yours", yours = true,
        ageDays = 0, tooOld = false, disagree = false } } }
    T.eq("today's price before", plain(rowWithText(env.window, "16 Thick Leather").desc.cols[2]), "4s 99c")
    env.newHouse = "eu-pvp Horde"
    env.addon:OnAuctionHouseShown()
    settle(env)
    T.eq("one judgement, one redraw", env.judges .. "/" .. env.redraws, "1/1")
    T.eq("the own price of the new house", plain(rowWithText(env.window, "16 Thick Leather").desc.cols[2]), "4s")
end)

-- The auction addon says its prices changed (its scan ended, a search was made).
T.section("new auction prices while the auction house is open", function()
    local watched, caller
    local function Listen()     -- (loading the window clears the global)
        _G.Auctionator = { API = { v1 = { RegisterForDBUpdate = function(id, fn) caller, watched = id, fn end } } }
    end
    local env = withEvents(load())
    local provider = {}
    assert(loadfile("Modules/Pricing/Providers/Auctionator.lua"))("LazyProf", provider)
    env.addon.PriceProviders = provider.PriceProviders
    Listen()
    local order = {}
    env.addon.ProfitPrices.NoteScan = function() order[#order + 1] = "noted" end
    local changed = env.addon.ProfitInputChanged
    env.addon.ProfitInputChanged = function(...)
        order[#order + 1] = "dropped"
        return changed(...)
    end
    env.addon:WatchAuctionPrices()
    T.check("asked to be told, under our name", caller == "LazyProf" and type(watched) == "function")
    watched()
    T.eq("the time noted before the judgement is dropped", table.concat(order, " "), "noted dropped")
    env.addon.ProfitInputChanged = changed
    settle(env)
    env.judges, env.redraws = 0, 0
    for _ = 1, 4 do watched() end
    T.eq("nothing at once", counts(env), "judges=0 redraws=0 scans=0 planner=0")
    settle(env)
    T.eq("one judgement, one redraw, nothing planned", counts(env), "judges=1 redraws=1 scans=0 planner=0")

    env = withEvents(load(), { below = true, tab = 2 })
    env.addon.PriceProviders = provider.PriceProviders
    Listen()
    env.addon:WatchAuctionPrices()
    watched()
    settle(env)
    T.eq("another tab shown: nothing", counts(env), "judges=0 redraws=0 scans=0 planner=0")

    _G.Auctionator.API.v1.RegisterForDBUpdate = function() error("refused") end
    T.check("a refusal is no error", pcall(env.addon.WatchAuctionPrices, env.addon))
    _G.Auctionator.API.v1.RegisterForDBUpdate = nil
    T.check("nor is an auction addon without the call", pcall(env.addon.WatchAuctionPrices, env.addon))
    _G.Auctionator = nil
    T.check("nor none at all", pcall(env.addon.WatchAuctionPrices, env.addon))
    watched = nil
    env.addon.ClientFamily = "classic"
    _G.Auctionator = { API = { v1 = { RegisterForDBUpdate = function(_, fn) watched = fn end } } }
    env.addon:WatchAuctionPrices()
    T.check("not asked on Classic, where the tab is not", watched == nil)
    _G.Auctionator = nil
end)

T.section("a craft that gains a skill point below the cap: one judgement", function()
    local env = withEvents(load(), { below = true, tab = 3 })
    env.addon:OnBagUpdate("BAG_UPDATE", 0)
    env.addon:ScheduleRecalculation("skill changed")
    settle(env)
    T.eq("one judgement", env.judges, 1)
    T.eq("the leveling side as today: one scan, one plan", env.scans .. "/" .. env.planner, "1/1")
    env.judges = 0
    env.addon:OnBagUpdate("BAG_UPDATE", 0)
    env.addon:ScheduleItemInfoRecalc()
    settle(env)
    T.eq("with the item-data recalculation on its way: one judgement", env.judges, 1)
end)

T.finish()
