-- scripts/test_profit_order_tab.lua
--
-- The shopping order on the Shopping tab (WoW Forever): which of the two lists shows,
-- the tab's label, the sums, the recipes with their numbers, the reagent table, what the
-- clicks change, typing through redraws, states without a judgement, the room in the
-- smallest window, and what the merchant panel is given. The real window on the fake UI,
-- with the fixture of scripts/test_profit_tab.lua.
--
-- Run from the addon root:  lua5.1 scripts/test_profit_order_tab.lua

package.path = "./?.lua;" .. package.path
local W = require("scripts.lib.window")
local T = require("scripts.lib.check").new()

local PROFIT_FILES = { "Modules/Profit/Report.lua", "Modules/Profit/Engine.lua", "Modules/Profit/Items.lua",
    "Modules/Profit/DisenchantData.lua", "Modules/Profit/Disenchant.lua",
    "Modules/Profit/Profit.lua" }
date = date or os.date   -- a global of the game

-- The recipes and prices ------------------------------------------------------------

local NOW = 1700000000
local function PInfo(kind, price, source, age)
    return { kind = kind, price = price, source = source, ageDays = age, tooOld = false, disagree = false }
end
local function Today(p, age) return PInfo("market", p, "Auctionator", age or 0) end
local function Vendor(p) return PInfo("fixed", p, "vendor (list)", nil) end
local NAMES = { [4304] = "Thick Leather", [8172] = "Cured Thick Hide", [8153] = "Wildvine", [8171] = "Thick Hide",
    [8150] = "Deeprock Salt", [9101] = "Fixed Thread", [9102] = "Auction Dye", [8212] = "Wild Leather Leggings",
    [8211] = "Wild Leather Vest" }
local function NameOf(id) return NAMES[id] or ("item " .. id) end
local function Rec(id, name, output, reagents)
    local r = { id = id, name = name, learned = true, output = output, qmin = 1, qmax = 1, reagents = {} }
    for i, pair in ipairs(reagents) do r.reagents[i] = { itemId = pair[1], count = pair[2] } end
    return r
end
local LEGGINGS, VEST, CLOAK, COAT = 10572, 10544, 10574, 9003
local RECIPES = {
    [LEGGINGS] = Rec(LEGGINGS, "Wild Leather Leggings", 8212, { { 4304, 16 }, { 8153, 2 }, { 8172, 2 } }),
    [10482] = Rec(10482, "Cured Thick Hide", 8172, { { 8171, 1 }, { 8150, 1 } }),
    [VEST] = Rec(VEST, "Wild Leather Vest", 8211, { { 4304, 12 }, { 8153, 2 }, { 8172, 1 } }),
    [CLOAK] = Rec(CLOAK, "Wild Leather Cloak", 8214, { { 4304, 16 }, { 8153, 2 }, { 8172, 2 } }),
    [9001] = Rec(9001, "Never Cloak", 9201, { { 9101, 1 }, { 9102, 1 } }),
    [9002] = Rec(9002, "Fixed Belt", 9202, { { 9101, 1 } }),
    -- made up, for the room it takes: nine reagents, one of them made
    [COAT] = Rec(COAT, "Embroidered Ceremonial Coat of the Nine Weavers", 9203, { { 4304, 16 }, { 8153, 2 },
        { 8172, 2 }, { 9101, 1 }, { 9102, 1 }, { 9103, 3 }, { 9104, 3 }, { 9105, 3 }, { 9106, 3 } }),
}
local JUDGE = { LEGGINGS, VEST, CLOAK, 9001, 9002, COAT }
local PRICES = { [4304] = Today(499), [8153] = Today(33), [8171] = Today(691), [8150] = Today(283),
    [9101] = Vendor(900), [9102] = Today(50), [9103] = Today(5), [9104] = Today(5), [9105] = Today(5),
    [9106] = Today(5) }
local SELL = { [8212] = 11585, [8211] = 8100, [8214] = 9017, [9201] = 1500, [9202] = 2000, [9203] = 16000 }
local STOCK = { [4304] = 100, [8150] = 18 }

local function Yours(copper)
    return { kind = "market", price = copper, source = "your price", yours = true, ageDays = 0, tooOld = false,
        disagree = false }
end

-- What the client answers for an item: its name first, its icon tenth.
local function ItemInfo(name, icon) return name, nil, nil, nil, nil, nil, nil, nil, nil, icon end

-- The window with the Profit tab at the cap (Tailoring at 300 reads the book above).
--   env.prices   price infos laid over PRICES; env.own  the player's own (CommitPrice)
--   env.unknown  [itemId] = true: PriceNow finds its data still loading
--   env.bound    [itemId] = true: it cannot be bought or sold
--   env.owned, env.breakdown   the stock and where it is, when not STOCK in the bags
--   env.judges, env.tabStates   counted
local function load(opts)
    opts = opts or {}
    local env = W.load(opts.family or "forever", PROFIT_FILES)
    local addon = env.addon
    env.line = "tailoring"
    env.addon.Client.GetLine = function() return env.line, 300, 300 end
    addon.Client.ItemFacts = function(_, id)
        if env.unknown[id] then return nil end
        return { sell = SELL[id] or 0, bind = env.bound[id] and 1 or 0 }
    end
    addon.Client.Now = function() return NOW end
    addon.Client.GetItemInfo = function(_, id)
        if not opts.noItems then return ItemInfo(NameOf(id), "icon" .. id) end
    end
    addon.Inventory.ScanAll = function() return env.owned or STOCK, env.breakdown or {} end
    addon.db.profile.profit = { minLeave = 1000, mode = "vendor", sort = "profit" }
    env.house = opts.house == nil and "EU-PvP-Alliance" or (opts.house or nil)
    env.judges, env.tabStates, env.yours, env.own, env.prices, env.unknown = 0, 0, {}, {}, {}, {}
    env.bound = {}

    env.recipes = {}
    for id, recipe in pairs(RECIPES) do env.recipes[id] = recipe end
    env.learned = {}
    for id in pairs(RECIPES) do env.learned[id] = true end
    local book = { savedAt = 1, count = 7, recipes = env.recipes }
    -- The hide's recipe moves to a second profession's book; old: of another game build
    -- (then nothing is made with it); gone: read, without the recipe.
    function env.secondBook(how)
        local recipes = {}
        for id, recipe in pairs(env.recipes) do recipes[id] = recipe end
        recipes[10482] = how == "read" and RECIPES[10482] or nil
        env.recipes = recipes
        book.recipes = {}
        for id, recipe in pairs(recipes) do if id ~= 10482 then book.recipes[id] = recipe end end
        env.books = { tailoring = book, mining = { savedAt = 2, count = 1, old = how == "old",
            recipes = how ~= "gone" and { [10482] = RECIPES[10482] } or {} } }
        addon.Profit:Invalidate()
        env.window:Render()
    end
    addon.ProfitBook = {
        Capture = function() return not env.noBook and book or nil, { ms = 1 } end,
        All = function() return env.books or env.noBook and {} or { tailoring = book, alchemy = book } end,
        Current = function(_, saved) return not env.oldBook and not (saved and saved.old) end,
        Has = function() return true end,
        Learned = function() return env.learned end,
    }
    addon.Pathfinder.Requirement = function() return env.requirement end
    local function PriceOf(id)
        local house = addon.CharStore:Get().profitHouse
        local own = env.yoursAt and house and env.yoursAt[house]
        return own and own[id] or env.own[id] or env.prices[id] or PRICES[id]
            or { kind = "none", source = "none", tooOld = false, disagree = false }
    end
    addon.ProfitPrices = {
        HouseKey = function() return env.house end,
        BeginRun = function() end,
        ScanTime = function() return NOW - 60 end,
        Lookup = function(_, id) return PriceOf(id) end,
        SetYours = function(_, itemId, copper)
            env.yours[#env.yours + 1] = { itemId = itemId, copper = copper }
            env.own[itemId] = copper and Yours(copper) or nil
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
        local result = E.Judge({
            mode = o.mode, minLeave = o.minLeave, cutPercent = 5, staleDays = 3,
            recipes = env.recipes, judge = env.judge or JUDGE,
            price = PriceOf,
            market = function(id) return (env.sales or {})[id] or { kind = "none", source = "none" } end,
            facts = function(id) return { sell = SELL[id] or 0, bind = env.bound[id] and 1 or 0 } end,
            bound = function(facts) return facts.bind == 1 end,
            stock = env.owned or STOCK,
        })
        local head = { mode = o.mode, minLeave = o.minLeave, book = { learned = #JUDGE }, loading = 0, names = names,
            nameless = nameless, namelessSet = waiting, scan = { time = NOW - 60, age = 0, now = NOW },
            sources = { auctionator = true }, todayCount = 4, marketCount = 4, yoursCount = 0 }
        return result, head, env.owned or STOCK, env.breakdown or {}
    end
    local tabState = addon.Profit.TabState
    addon.Profit.TabState = function(self, ...)
        env.tabStates = env.tabStates + 1
        return tabState(self, ...)
    end
    if opts.setup then opts.setup(env) end
    if opts.below then
        addon.Client.GetLine = function() return env.line, 250, 300 end
        env.window:Update(W.path({ actualSkill = 250, currentSkill = 250 }))
    else
        env.window:Update(W.path({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true,
            actualSkill = 300, currentSkill = 300 }))
    end
    return env
end

local function plain(text) return W.plain(text) end

local function recipeRow(window, name)
    for i, row in ipairs(window.list.rows) do
        if row.desc.kind == "entry" and row.desc.text == name then return row, i end
    end
end

-- A click on a recipe; its fold is opened first when it stands in a closed one.
local function choose(env, name)
    for _, fold in ipairs({ "unjudged" }) do
        if recipeRow(env.window, name) then break end
        for _, row in ipairs(env.window.list.rows) do
            if row.desc.fold == fold and row.desc.toggle == "closed" then
                env.ui.fire(row, "OnClick", "LeftButton")
                break
            end
        end
    end
    local row = assert(recipeRow(env.window, name), name .. " is not in the list")
    env.ui.fire(row, "OnClick", "LeftButton")
end

local function typeNumber(env, text)
    local box = env.window.profitPanel.stepper.box
    box:SetFocus()
    box:HighlightText()
    if text == "" then box:erase() end
    for key in text:gmatch(".") do box:type(key) end
    return box
end

local function press(env) env.ui.fire(env.window.profitPanel.button, "OnClick") end

local function order(env) return env.addon.ProfitOrder:Get("tailoring") end

local function enter(ui, box, text)
    box:SetFocus()
    box:SetText(text)
    ui.fire(box, "OnEnterPressed")
end

-- The rectangle of a region from its anchors: left, top, right, bottom, downwards from
-- the window's top left corner.
local function Rect(region, frame)
    if region == frame then return 0, 0, frame.width, frame.height end
    local left, right, top, bottom, midX, midY
    for _, point in ipairs(region.points) do
        local at, to, toAt, x, y = point[1], point[2], point[3], point[4], point[5]
        if type(to) ~= "table" then to, toAt, x, y = region.parent, at, to, toAt end
        local l, t, r, b = Rect(to, frame)
        if at == "ALL" then return l, t, r, b end
        toAt, x, y = toAt or at, x or 0, y or 0
        local px = toAt:find("LEFT") and l or toAt:find("RIGHT") and r or (l + r) / 2
        local py = toAt:find("TOP") and t or toAt:find("BOTTOM") and b or (t + b) / 2
        px, py = px + x, py - y
        if at:find("LEFT") then left = px elseif at:find("RIGHT") then right = px else midX = px end
        if at:find("TOP") then top = py elseif at:find("BOTTOM") then bottom = py else midY = py end
    end
    if #region.points == 0 then left, top = Rect(region.parent, frame) end   -- a scrolled list's content
    local width, height = region.width or 0, region.height or 0
    if region.kind == "FontString" and height == 0 then height = 12 end
    if not left then left = right and right - width or midX - width / 2 end
    if not right then right = left + width end
    if not top then top = bottom and bottom - height or midY - height / 2 end
    if not bottom then bottom = top + height end
    return left, top, right, bottom
end

-- The order's own helpers ---------------------------------------------------------------

local SHOPPING, PROFIT = 2, 3
local EMPTY = "Nothing here yet. Add a recipe on the Profit tab."

local function tab(env, index) env.ui.fire(env.window.tabs.buttons[index], "OnClick") end
local function label(env) return env.window.tabs.buttons[SHOPPING].text end

-- Add recipes on the Profit tab: { name, number } each; ends on the Shopping tab.
local function fill(env, ...)
    tab(env, PROFIT)
    for _, entry in ipairs({ ... }) do
        choose(env, entry[1])
        typeNumber(env, tostring(entry[2]))
        press(env)
    end
    tab(env, SHOPPING)
end
local function both(env) fill(env, { "Wild Leather Leggings", 50 }, { "Wild Leather Vest", 20 }) end

local function pickRow(env, name)
    for _, row in ipairs(env.window.list.rows) do
        if row.desc.kind == "picked" and row.desc.text == name then return row end
    end
end
local function picks(env)
    local out = {}
    for _, row in ipairs(env.window.list.rows) do
        if row.desc.kind == "picked" then
            out[#out + 1] = row.desc.text .. " x" .. row.stepper.box.text .. (row.desc.sub and " !" .. row.desc.sub or "")
        end
    end
    return table.concat(out, "; ")
end
local function item(env, name)
    for _, row in ipairs(env.window.list.rows) do
        if row.desc.kind == "cols" and row.desc.text == name then return row end
    end
end
-- The row of an item in the one total.
local function total(env, name)
    for _, row in ipairs(env.window.list.rows) do
        if row.desc.layout == "total" and row.desc.text == name then return row end
    end
    return nil
end
-- The materials of the total, top down.
local function TotalNames(env)
    local names = {}
    for _, row in ipairs(env.window.list.rows) do
        if row.desc.layout == "total" and not row.desc.header then names[#names + 1] = row.desc.text end
    end
    return table.concat(names, ", ")
end
-- The row of a material in the table of recipe `id`.
local function material(env, id, name)
    for _, row in ipairs(env.window.list.rows) do
        if row.desc.layout == "item" and row.desc.recipeId == id and row.desc.text == name then return row end
    end
end
local function boxes(env)
    local head, out = env.window.orderHead, {}
    if not (head and head:IsVisible()) then return "hidden" end
    for i, box in ipairs(head.sums.boxes) do
        out[i] = plain(box.caption.text) .. " " .. plain(box.amount.text)
    end
    return table.concat(out, "; ")
end
local function saved(env, key)
    local out = {}
    for i, pick in ipairs(env.addon.ProfitOrder:Get(key or "tailoring").picks) do out[i] = pick.id .. " x" .. pick.n end
    return table.concat(out, "; ")
end
local function switch(env)
    local group = env.window.orderSwitch
    return group and group:IsVisible() and group.group:GetSelected() or nil
end
local function click(env, value) env.ui.fire(env.window.orderSwitch.group.buttons[value], "OnClick") end
local function leveling(env)
    return table.concat(W.rowTexts(env.window), "\n")
end
local function keys(box, text)
    box:SetFocus()
    box:HighlightText()
    for key in text:gmatch(".") do box:type(key) end
end

T.section("at the cap Shopping is the order", function()
    local env = load()
    local window = env.window
    T.eq("no recipe: a plain label", label(env), "Shopping")
    tab(env, SHOPPING)
    T.eq("empty: one line", leveling(env), EMPTY)
    T.eq("empty: no sums", boxes(env), "hidden")
    T.eq("empty: no judgement for it", env.judges, 1)
    T.check("empty: nothing to follow", not window:ProfitShown())
    both(env)
    T.eq("the label", label(env), "Shopping (2)")
    T.eq("no switch", switch(env), nil)
    T.eq("the recipes", picks(env), "Wild Leather Leggings x50; Wild Leather Vest x20")
    T.check("three sums", boxes(env):find("^Vendor pays %d.*; Reagents %d.*; Profit %d"), boxes(env))
    T.check("no leveling top", not window.targetRow.shown and not window.costBlock.shown and not window.moreBtn.shown
        and not window.nextBlock.shown and not window.optionsFrame.shown and not window.listTitle.shown)
    T.check("the order is followed", window:ProfitShown())
    local titles = total(env, "Material")
    T.eq("the titles", table.concat(titles.desc.cols, " | "), "Need | Have | To do | Price | Max price")
    T.check("the time of the prices under Price", titles.desc.colSubs[4]:find("%d%d:%d%d") ~= nil, titles.desc.colSubs[4])
    env.ui.fire(titles.colButtons[4], "OnEnter")
    T.check("and what it is on hover", env.ui.tooltip:Text():find("Last price update", 1, true) ~= nil)
    T.eq("the leather: owned, to buy", total(env, "Thick Leather").desc.cols[2], "100")
    T.eq("... for both", total(env, "Thick Leather").desc.cols[3], "buy " .. 50 * 16 + 20 * 12 - 100)
    T.eq("nothing judged again", env.judges, 1)
    tab(env, PROFIT)
    T.check("on Profit nothing of it", not window.orderHead.shown)
    T.eq("on Profit the label stays", label(env), "Shopping (2)")
end)

T.section("below the cap: a switch while the order has a recipe", function()
    local env = load({ below = true })
    local window = env.window
    tab(env, SHOPPING)
    local before = leveling(env)
    T.eq("no recipe: no switch", switch(env), nil)
    T.check("nothing built for it", window.orderHead == nil and window.orderSwitch == nil)
    T.check("the leveling top", window.targetRow.shown and window.costBlock.shown)
    local top = window.targetRow.points[1][5]
    both(env)
    T.eq("adding turned it to the order", switch(env), "order")
    T.eq("its words", window.orderSwitch.group.buttons.leveling.text .. " | " .. window.orderSwitch.group.buttons.order.text,
        "Leveling | Profit order")
    T.eq("the recipes", picks(env), "Wild Leather Leggings x50; Wild Leather Vest x20")
    T.check("no leveling top", not window.targetRow.shown and not window.costBlock.shown and not window.moreBtn.shown)
    local judges = env.judges
    click(env, "leveling")
    T.eq("Leveling", switch(env), "leveling")
    T.eq("the leveling rows, unchanged", leveling(env), before)
    T.check("the leveling top is back", window.targetRow.shown and window.costBlock.shown and window.moreBtn.shown)
    T.eq("no sums", boxes(env), "hidden")
    T.check("the top starts under the switch", window.targetRow.points[1][5] < top)
    T.check("not followed", not window:ProfitShown())
    T.eq("the label stays", label(env), "Shopping (2)")
    click(env, "order")
    T.eq("and back", picks(env), "Wild Leather Leggings x50; Wild Leather Vest x20")
    T.eq("no judgement for it", env.judges, judges)
    tab(env, 1)
    T.eq("no switch on Crafts", switch(env), nil)
    tab(env, SHOPPING)
    env.ui.fire(pickRow(env, "Wild Leather Leggings").action, "OnClick")
    T.eq("one left", picks(env) .. " " .. label(env), "Wild Leather Vest x20 Shopping (1)")
    env.ui.fire(pickRow(env, "Wild Leather Vest").action, "OnClick")
    T.eq("none left: the leveling list", leveling(env), before)
    T.eq("no switch", switch(env), nil)
    T.eq("a plain label", label(env), "Shopping")
    T.check("the top where it was", window.targetRow.shown and window.targetRow.points[1][5] == top)
end)

T.section("a saved order below the cap opens on Leveling", function()
    local first = load()
    both(first)
    local kept = first.addon.ProfitOrder:Get("tailoring")
    local env = load({ below = true, setup = function(e)
        e.addon.CharStore:Profession("tailoring").profitOrder = kept
    end })
    T.eq("the label from the start", label(env), "Shopping (2)")
    tab(env, SHOPPING)
    T.eq("Leveling", switch(env), "leveling")
end)

T.section("the numbers", function()
    local env = load()
    local window = env.window
    both(env)
    local judges, states = env.judges, env.tabStates
    local stepper = pickRow(env, "Wild Leather Leggings").stepper
    env.ui.fire(stepper.minus, "OnClick")
    T.eq("[-]", saved(env), LEGGINGS .. " x49; " .. VEST .. " x20")
    T.eq("one redraw", env.tabStates, states + 1)
    T.eq("the table follows", total(env, "Thick Leather").desc.cols[3], "buy " .. 49 * 16 + 20 * 12 - 100)
    env.ui.fire(pickRow(env, "Wild Leather Leggings").stepper.plus, "OnClick")
    T.eq("[+]", saved(env), LEGGINGS .. " x50; " .. VEST .. " x20")
    keys(pickRow(env, "Wild Leather Vest").stepper.box, "135")
    T.eq("typed: in the order at once", saved(env), LEGGINGS .. " x50; " .. VEST .. " x135")
    local box = pickRow(env, "Wild Leather Vest").stepper.box
    T.check("still typing there", box:HasFocus() and box.text == "135")
    T.check("nowhere else", not pickRow(env, "Wild Leather Leggings").stepper.box:HasFocus())
    env.addon.Profit:Invalidate()
    window:Refresh()                                   -- (bags changed)
    box = pickRow(env, "Wild Leather Vest").stepper.box
    T.check("a redraw in the middle: goes on", box:HasFocus() and box.text == "135")
    box:erase()
    T.eq("a digit less", saved(env), LEGGINGS .. " x50; " .. VEST .. " x13")
    box = pickRow(env, "Wild Leather Vest").stepper.box
    box:HighlightText()
    box:erase()
    T.eq("an empty box changes nothing", saved(env), LEGGINGS .. " x50; " .. VEST .. " x13")
    window:Refresh()
    box = pickRow(env, "Wild Leather Vest").stepper.box
    T.check("and stays empty through a redraw", box:HasFocus() and box.text == "")
    -- the recipe above goes: the row being typed in moves up
    env.addon.ProfitOrder:Remove("tailoring", LEGGINGS)
    window:Refresh()
    box = pickRow(env, "Wild Leather Vest").stepper.box
    T.check("typing goes with the recipe", box:HasFocus() and box.text == "")
    box:type("7")
    T.eq("into the right one", saved(env), VEST .. " x7")
    env.ui.fire(pickRow(env, "Wild Leather Vest").action, "OnClick")
    T.eq("removed: the empty text", leveling(env), EMPTY)
    T.eq("one judgement, for the bags", env.judges, judges + 1)
end)

local function count(env, id, crafts)
    for _ = 1, crafts do env.addon.ProfitOrder:CountCraft(id) end
    env.window:Refresh()
end
local function said(env, text)
    for _, row in ipairs(env.window.list.rows) do if row.desc.text == text then return true end end
    return false
end
local FINISHED = "Everything in this order is made."

T.section("crafts counted", function()
    local env = load()
    both(env)
    local judges = env.judges
    count(env, LEGGINGS, 12)
    local row = pickRow(env, "Wild Leather Leggings")
    T.check("the line", row.made.shown and row.made.text == "12 of 50 made")
    T.eq("the box: what is left", row.stepper.box.text, "38")
    T.eq("the total follows", total(env, "Thick Leather").desc.cols[3], "buy " .. 38 * 16 + 20 * 12 - 100)
    T.check("the other has none", not pickRow(env, "Wild Leather Vest").made.shown)
    env.ui.fire(row, "OnClick", "LeftButton")
    row = pickRow(env, "Wild Leather Leggings")
    T.check("folded: still there", row.desc.toggle == "closed" and row.made.shown)
    T.eq("nothing judged for it", env.judges, judges)

    -- a number half typed for the vest while leggings are crafted
    local box = pickRow(env, "Wild Leather Vest").stepper.box
    keys(box, "13")
    count(env, LEGGINGS, 1)
    box = pickRow(env, "Wild Leather Vest").stepper.box
    T.check("typing goes on", box:HasFocus() and box.text == "13")
    box:type("5")
    T.eq("into the vest", saved(env), LEGGINGS .. " x37; " .. VEST .. " x135")
    count(env, LEGGINGS, 37)   -- (its row above has no box from now on)
    box = pickRow(env, "Wild Leather Vest").stepper.box
    T.check("also when the other is finished", box:HasFocus() and box.text == "135")
end)

T.section("an order that opens finished", function()
    local first = load()
    both(first)
    for _ = 1, 50 do first.addon.ProfitOrder:CountCraft(LEGGINGS) end
    for _ = 1, 20 do first.addon.ProfitOrder:CountCraft(VEST) end
    local kept = first.addon.ProfitOrder:Get("tailoring")
    local env = load({ setup = function(e) e.addon.CharStore:Profession("tailoring").profitOrder = kept end })
    tab(env, SHOPPING)      -- (rows that never had a box)
    env.window:Refresh()
    T.check("drawn and drawn again", said(env, FINISHED) and pickRow(env, "Wild Leather Vest") ~= nil)
    env.requirement = "noAddon"
    env.addon.Profit:Invalidate()
    env.window:Refresh()
    T.eq("no word on why there are no figures", W.plain(env.window.list.rows[1].desc.text), FINISHED)
end)

T.section("below the cap the switch stays with a finished order", function()
    local env = load({ below = true })
    both(env)
    count(env, LEGGINGS, 50)
    T.eq("one left", label(env) .. " " .. tostring(switch(env)), "Shopping (1) order")
    count(env, VEST, 20)
    T.eq("none left", label(env) .. " " .. tostring(switch(env)), "Shopping order")
    click(env, "leveling")
    T.eq("Leveling", switch(env), "leveling")
    click(env, "order")
    T.check("and back", said(env, FINISHED))
end)

T.section("a half-typed number ends with its recipe", function()
    local env = load()
    both(env)
    local box = pickRow(env, "Wild Leather Leggings").stepper.box
    box:SetFocus()
    box:HighlightText()
    box:erase()
    env.ui.fire(pickRow(env, "Wild Leather Leggings").action, "OnClick")
    T.eq("the other shows its own number", picks(env), "Wild Leather Vest x20")
    T.check("nobody types", not pickRow(env, "Wild Leather Vest").stepper.box:HasFocus())
    env.window:Refresh()
    T.eq("also after a redraw", picks(env), "Wild Leather Vest x20")
    box = pickRow(env, "Wild Leather Vest").stepper.box
    box:SetFocus()
    box:HighlightText()
    box:erase()
    tab(env, PROFIT)
    tab(env, SHOPPING)
    T.eq("left for another tab: over", picks(env), "Wild Leather Vest x20")
    T.check("... and not typing", not pickRow(env, "Wild Leather Vest").stepper.box:HasFocus())
end)

T.section("whole batches", function()
    local env = load({ setup = function(e)
        -- a hide's maker that yields three: the leggings take two
        local hide = {}
        for k, v in pairs(RECIPES[10482]) do hide[k] = v end
        hide.qmin, hide.qmax = 3, 3
        e.recipes[10482] = hide
        e.prices[8172] = Today(990)   -- (ready-made too, so there is a switch)
    end })
    fill(env, { "Wild Leather Leggings", 10 })
    local switch = item(env, "Cured Thick Hide").desc.switch
    T.check("fixture: the hide has a switch", switch ~= nil)
    if switch.way == "buy" then
        env.ui.fire(item(env, "Cured Thick Hide").switch.make, "OnClick")
    end
    T.eq("fixture: a batch is three", pickRow(env, "Wild Leather Leggings").desc.stepper.step, 3)
    env.ui.fire(pickRow(env, "Wild Leather Leggings").stepper.minus, "OnClick")
    T.eq("[-] to the next lower batch", saved(env), LEGGINGS .. " x9")
    env.ui.fire(pickRow(env, "Wild Leather Leggings").stepper.minus, "OnClick")
    T.eq("[-] a batch", saved(env), LEGGINGS .. " x6")
end)

T.section("the items, each with its materials, then the total", function()
    local env = load({ setup = function(e) e.prices[8172] = Today(990) end })
    both(env)
    local window, out = env.window, {}
    for i, row in ipairs(window.list.rows) do
        local cols = row.desc.kind == "cols" and " " .. plain(table.concat(row.desc.cols, "|", 1, 2)) or ""
        out[i] = tostring(row.desc.card) .. " " .. row.desc.kind .. " " .. plain(row.desc.text) .. cols
    end
    T.eq("in this order", table.concat(out, "\n"), table.concat({
        "item10572 picked Wild Leather Leggings",
        "item10572 cols Material for 1|for 50",
        "item10572 cols Thick Leather 16|800",
        "item10572 cols Wildvine 2|100",
        "item10572 cols Cured Thick Hide 2|100",
        "item10572 cols Thick Hide 2|100",
        "item10572 cols Deeprock Salt 2|100",
        "item10544 picked Wild Leather Vest",
        "item10544 cols Material for 1|for 20",
        "item10544 cols Thick Leather 12|240",
        "item10544 cols Wildvine 2|40",
        "item10544 cols Cured Thick Hide 1|20",
        "item10544 cols Thick Hide 1|20",
        "item10544 cols Deeprock Salt 1|20",
        "nil group Materials in total  for all 2 items",
        "total cols Material Need|Have",
        "total cols Thick Leather 1040|100",
        "total cols Wildvine 140|0",
        "total cols Thick Hide 120|0",
        "total cols Deeprock Salt 120|18",
        "total cols Cured Thick Hide 120|0" }, "\n"))
    T.eq("three frames", #window.list.cards, 3)
    keys(pickRow(env, "Wild Leather Leggings").stepper.box, "49")
    T.eq("a number typed: title and total at once", item(env, "Material").desc.cols[2] .. " "
        .. total(env, "Thick Leather").desc.cols[1], "for 49 1024")

    -- lines unbroken from a table's title to its last row; every second row shaded
    local rows, last, shade, broken = window.list.rows, nil, nil, {}
    for i, row in ipairs(rows) do
        if row.desc.kind == "cols" then
            for c = 1, #row.desc.cols do
                if not (row.columnLines[c] and row.columnLines[c].shown) then broken[#broken + 1] = i .. "/" .. c end
            end
            if last and last.desc.card == row.desc.card and -last.points[1][5] + last:GetHeight() ~= -row.points[1][5] then broken[#broken + 1] = "gap " .. i end
            if row.desc.header then shade = false else
                if (row.desc.bg ~= nil) ~= shade then broken[#broken + 1] = "shade " .. i end
                shade = not shade
            end
            last = row
        end
    end
    T.eq("lines and shades", table.concat(broken, " "), "")
    fill(env)
    env.ui.fire(pickRow(env, "Wild Leather Vest").action, "OnClick")
    local head
    for _, row in ipairs(window.list.rows) do if row.desc.kind == "group" then head = plain(row.desc.text) end end
    T.eq("one item", head, "Materials in total  for 1 item")
end)

T.section("an item folded away", function()
    local env = load()
    both(env)
    local function shown() return (material(env, LEGGINGS, "Wildvine") and "leggings " or "")
        .. (material(env, VEST, "Wildvine") and "vest " or "") .. total(env, "Wildvine").desc.cols[1] end
    T.eq("open from the start", shown(), "leggings vest 140")
    env.ui.fire(pickRow(env, "Wild Leather Leggings"), "OnClick", "LeftButton")
    T.eq("a click on its head", shown(), "vest 140")
    T.eq("the head says so", pickRow(env, "Wild Leather Leggings").desc.toggle, "closed")
    env.ui.fire(pickRow(env, "Wild Leather Leggings").stepper.plus, "OnClick")
    T.eq("its number works and does not unfold", shown(), "vest 142")
    tab(env, PROFIT)
    tab(env, SHOPPING)
    T.eq("another tab and back", shown(), "vest 142")
    env.ui.fire(pickRow(env, "Wild Leather Leggings").chevron, "OnClick")
    T.eq("open again", shown(), "leggings vest 142")
end)

T.section("make or buy, each item for itself", function()
    local env = load({ setup = function(e) e.prices[8172] = Today(990) end })
    both(env)
    local judges = env.judges
    local function state()
        local out = {}
        for i, id in ipairs({ LEGGINGS, VEST }) do
            out[i] = material(env, id, "Cured Thick Hide").desc.switch.way .. (material(env, id, "Thick Hide") and "+" or "")
        end
        for _, name in ipairs({ "Cured Thick Hide", "Thick Hide", "Deeprock Salt" }) do
            local row = total(env, name)
            out[#out + 1] = row and row.desc.cols[1] or "none"
        end
        return table.concat(out, " ")
    end
    local function press(id, way) env.ui.fire(material(env, id, "Cured Thick Hide").switch[way], "OnClick") end
    local sums = boxes(env)
    T.eq("both make it", state(), "make+ make+ 120 120 120")
    press(VEST, "buy")
    T.eq("the vest buys, the leggings still make", state(), "make+ buy 120 100 100")
    T.check("the sums differ", boxes(env) ~= sums, sums)
    local mixed = boxes(env)
    T.eq("saved for that recipe", order(env).picks[1].ways[8172] .. " " .. order(env).picks[2].ways[8172], "make buy")
    env.window:Refresh()
    T.eq("through a redraw", state(), "make+ buy 120 100 100")
    press(LEGGINGS, "buy")
    T.eq("both buy", state(), "buy buy 120 none none")
    press(VEST, "make")
    T.eq("the other way round", state(), "buy make+ 120 20 20")
    T.check("other sums again", boxes(env) ~= mixed and boxes(env) ~= sums, boxes(env))
    press(LEGGINGS, "make")
    T.eq("as it was", state() .. boxes(env), "make+ make+ 120 120 120" .. sums)
    T.eq("no judgement", env.judges, judges)
end)

T.section("the switch of the order stays under the mouse", function()
    local env = load({ setup = function(e) e.prices[8172] = Today(990) end })
    env.window.frame:SetSize(460, 660)
    fill(env, { "Wild Leather Leggings", 9999 }, { "Wild Leather Vest", 9999 })
    local window, list = env.window, env.window.list
    local BOTH = "Thick Leather, Wildvine, Thick Hide, Deeprock Salt, Cured Thick Hide / "
        .. "Thick Leather, Wildvine, Cured Thick Hide, Thick Hide, Deeprock Salt"
    for _, case in ipairs({ { "first item", LEGGINGS, 0, BOTH }, { "second item, at the top", VEST, 0, BOTH },
        { "second item, further down", VEST, 90, BOTH } }) do
        local name, id = case[1], case[2]
        list.frame:SetVerticalScroll(case[3])
        local function hide() return material(env, id, "Cured Thick Hide") end
        local function at()
            local left, top = Rect(hide().switch.buy, list.content)
            return left .. " " .. top - list.frame:GetVerticalScroll()
        end
        T.eq(name .. ": fixture: made", hide().desc.switch.way, "make")
        local before, first = at(), list.rows[1].points[1][5]
        local materials = TotalNames(env)
        env.ui.fire(hide().switch.buy, "OnClick")
        T.eq(name .. ": fixture: the total's rows before and after", materials .. " / " .. TotalNames(env), case[4])
        T.eq(name .. ": Buy", at() .. " " .. list.rows[1].points[1][5], before .. " " .. first)
        window:Refresh()
        T.eq(name .. ": through a redraw", at(), before)
        env.ui.fire(hide().switch.make, "OnClick")
        T.eq(name .. ": Make", at(), before)
    end
    -- a list shorter than its rows, scrolled to its end
    list.frame.height = list.content.height - 200
    list.frame:SetVerticalScroll(200)
    local function at()
        local _, top = Rect(material(env, VEST, "Cured Thick Hide").switch.buy, list.content)
        return top - list.frame:GetVerticalScroll()
    end
    local before = at()
    env.ui.fire(material(env, VEST, "Cured Thick Hide").switch.buy, "OnClick")
    T.eq("scrolled to the end: the switch where it was", at(), before)
    env.addon.OrderTab:OnRemove(window, VEST)
    T.eq("another set of recipes: nothing held", window.orderUi.held, nil)

    -- one recipe: the hide's materials leave the total and come back
    local MADE, BOUGHT = "Thick Leather, Wildvine, Thick Hide, Deeprock Salt, Cured Thick Hide",
        "Thick Leather, Wildvine, Cured Thick Hide"
    local function top()
        local _, y = Rect(material(env, LEGGINGS, "Cured Thick Hide").switch.buy, list.content)
        return y - list.frame:GetVerticalScroll()
    end
    list.frame.height = nil
    list.frame:SetVerticalScroll(0)
    window:Refresh()
    T.eq("one recipe: fixture: made", TotalNames(env), MADE)
    before = top()
    env.ui.fire(material(env, LEGGINGS, "Cured Thick Hide").switch.buy, "OnClick")
    T.eq("one recipe: Buy, the total", TotalNames(env), BOUGHT)
    T.eq("one recipe: Buy, the switch", top(), before)
    env.ui.fire(material(env, LEGGINGS, "Cured Thick Hide").switch.make, "OnClick")
    T.eq("one recipe: Make, the total", TotalNames(env), MADE)
    T.eq("one recipe: Make, the switch", top(), before)
end)

T.section("a price of your own", function()
    local env = load()
    both(env)
    local list = env.window.list
    local function open() env.ui.fire(total(env, "Thick Leather").colButtons[4], "OnClick") end
    open()
    T.check("a box over the price", list:EditingCell() ~= nil and list.editBox.text == "4s 99c")
    list.editBox:HighlightText()
    list.editBox:type("4s 5")
    env.window:Refresh()
    T.check("a redraw: goes on", list:EditingCell() ~= nil and list.editBox.text == "4s 5")
    list.editBox:type("0c")
    env.ui.fire(list.editBox, "OnEnterPressed")
    T.eq("taken", env.yours[1].itemId .. " " .. env.yours[1].copper, "4304 450")
    T.eq("shown", plain(total(env, "Thick Leather").desc.cols[4]), "4s 50c")
    T.check("the box is gone", list:EditingCell() == nil)
    open()
    enter(env.ui, list.editBox, "nonsense")
    local texts = leveling(env)
    T.check("refused: a line says why", texts:find("did not understand 'nonsense'", 1, true) ~= nil, texts)
    for i, row in ipairs(list.rows) do
        if row == total(env, "Thick Leather") then
            T.check("... under it, in its frame", list.rows[i + 1].desc.kind == "line" and list.rows[i + 1].desc.card == "total")
        end
    end
    env.window:Refresh()
    T.check("it stays through a redraw", leveling(env):find("did not understand", 1, true) ~= nil)
    env.ui.fire(pickRow(env, "Wild Leather Vest").stepper.plus, "OnClick")
    T.check("the next click takes it away", leveling(env):find("did not understand", 1, true) == nil)
    open()
    enter(env.ui, list.editBox, "nonsense")
    tab(env, PROFIT)
    tab(env, SHOPPING)
    T.check("so does leaving the tab", leveling(env):find("did not understand", 1, true) == nil)
    open()
    tab(env, PROFIT)
    T.check("a box left open is not left behind", list:EditingCell() == nil)
    tab(env, SHOPPING)
    T.check("nor opened again", list:EditingCell() == nil)
end)

T.section("the Profit tab follows", function()
    local env = load()
    both(env)
    tab(env, PROFIT)
    choose(env, "Wild Leather Leggings")
    tab(env, SHOPPING)
    env.ui.fire(pickRow(env, "Wild Leather Leggings").stepper.minus, "OnClick")
    tab(env, PROFIT)
    T.eq("the number", env.window.profitPanel.stepper.box.text, "49")
end)

T.section("states without a judgement", function()
    local function drawn(name, change, line, sub)
        local env = load()
        both(env)
        local count = total(env, "Thick Leather").desc.cols[3]
        change(env)
        env.addon.Profit:Invalidate()
        env.window:Render()
        T.check(name .. ": why, first", W.rowTexts(env.window)[1]:find(line, 1, true) ~= nil, W.rowTexts(env.window)[1])
        T.eq(name .. ": the recipes", picks(env), sub or "Wild Leather Leggings x50; Wild Leather Vest x20")
        T.eq(name .. ": no sums", boxes(env), "Vendor pays -; Reagents -; Profit -")
        T.eq(name .. ": what to buy", total(env, "Thick Leather").desc.cols[3], count)
        T.check(name .. ": the max prices", plain(total(env, "Thick Leather").desc.cols[5]):find("%d") ~= nil)
        T.check(name .. ": names", item(env, "Wildvine") ~= nil)
        env.ui.fire(pickRow(env, "Wild Leather Vest").stepper.plus, "OnClick")
        T.eq(name .. ": numbers work", saved(env), LEGGINGS .. " x50; " .. VEST .. " x21")
    end
    drawn("no book", function(env) env.noBook = true end, "Open Tailoring once")
    drawn("another game version", function(env) env.oldBook = true end, "Open Tailoring once")
    drawn("no price addon", function(env) env.requirement = "noAddon" end, "Auctionator or TSM")
    drawn("an error", function(env) env.addon.Profit.Judgement = function() error("boom", 0) end end, "boom")
    drawn("a recipe unlearned meanwhile", function(env)
        env.requirement = "noAddon"
        env.learned[VEST] = nil
    end, "Auctionator or TSM")   -- the order needs it: it counts as if he knew it
    drawn("a recipe gone from the book", function(env)
        env.requirement = "noAddon"
        env.recipes[VEST] = nil
    end, "Auctionator or TSM", "Wild Leather Leggings x50; Wild Leather Vest x20 !recipe not known")
    local env = load()
    both(env)
    env.addon.Profit.Judgement = function() error("boom", 0) end
    env.addon.Profit.PriceNow = function() error("bang", 0) end
    env.addon.Profit:Invalidate()
    T.check("prices that fail too: no error", pcall(env.window.Render, env.window))
    T.check("the line still says why", W.rowTexts(env.window)[1]:find("boom", 1, true) ~= nil)
end)

T.section("the state's fallback breaks as well: no error", function()
    local env = load()
    both(env)
    env.requirement = "noAddon"
    env.books = { tailoring = { savedAt = 1, count = 1 } }
    T.check("a book without recipes", pcall(env.window.Render, env.window))
    T.check("the order is drawn", pickRow(env, "Wild Leather Leggings") ~= nil)
    env.books, env.requirement = nil, nil
    env.addon.ProfitBook.All = function() error("no books", 0) end
    T.check("the books fail", pcall(env.window.Render, env.window))
    T.eq("nothing said of the recipes", picks(env), "Wild Leather Leggings x50; Wild Leather Vest x20")
    env = load()
    both(env)
    env.addon.Inventory.ScanAll = function() error("no bags", 0) end
    env.addon.Profit.Judgement = function() return env.addon.Inventory:ScanAll() end
    env.addon.Profit:Invalidate()
    T.check("the stock fails", pcall(env.window.Render, env.window))
    T.check("the line says why", W.rowTexts(env.window)[1]:find("no bags", 1, true) ~= nil, W.rowTexts(env.window)[1])
    T.eq("the recipes", picks(env), "Wild Leather Leggings x50; Wild Leather Vest x20")
end)

T.section("a maker's profession not read since an update", function()
    -- (The hide can be bought too: a plan without its maker could be taken.)
    local env = load({ setup = function(e) e.prices[8172] = Today(990) end })
    both(env)
    env.secondBook("read")
    local function maxes()
        local out = {}
        for _, row in ipairs(env.window.list.rows) do
            if row.desc.layout == "total" and not row.desc.header then
                out[#out + 1] = row.desc.text .. " " .. row.desc.cols[3] .. " " .. row.desc.cols[5]
            end
        end
        return table.concat(out, "; ")
    end
    local function profitNote()
        tab(env, PROFIT)
        local panel = env.window.profitPanel
        local text = panel.data.name .. ": " .. tostring(panel.data.note) .. " / " .. panel.data.button.text
        tab(env, SHOPPING)
        return text
    end
    local ASK = "open Mining once to check this recipe"
    tab(env, PROFIT)
    choose(env, "Wild Leather Leggings")   -- (stays the chosen one)
    tab(env, SHOPPING)
    local sums, prices, recipes = boxes(env), maxes(), picks(env)
    T.check("fixture: sums", sums:find("%d") ~= nil)
    T.eq("fixture: no note", profitNote(), "Wild Leather Leggings: nil / In Shopping")

    env.secondBook("old")
    for _, requirement in ipairs({ false, "noAddon" }) do
        env.requirement = requirement or nil
        env.window:Render()
        local name = requirement or "ok"
        T.eq(name .. ": asked to open it", picks(env), "Wild Leather Leggings x50 !" .. ASK
            .. "; Wild Leather Vest x20 !" .. ASK)
        T.eq(name .. ": no sums", boxes(env), "Vendor pays -; Reagents -; Profit -")
        T.eq(name .. ": counts and max prices as they were", maxes(), prices)
    end
    env.requirement = nil
    env.window:Render()
    T.eq("the Profit tab", profitNote(), "Wild Leather Leggings: open Mining once to check max prices / In Shopping")

    -- One recipe, one set of max prices: a second one, worked out without the maker, could
    -- be paid together with the order's and leave less than Min profit.
    env.prices[8172] = Today(400)
    env.addon.Profit:Invalidate()
    env.window:Render()
    tab(env, PROFIT)
    local data, order = env.window.profitPanel.data, env.addon.ProfitOrder:Get("tailoring")
    local fixed, compared = env.addon.ProfitPlan.Maxes(order.picks), 0
    for _, row in ipairs(data.rows) do
        if row.max and fixed[row.itemId] then   -- (a made one has the max of buying it)
            compared = compared + 1
            T.eq("the Profit tab: the order's max price of " .. row.text, row.max, fixed[row.itemId].max)
        end
    end
    T.check("... of its own reagents and the hide's", compared >= 4, compared)
    local amounts = {}
    for i, box in ipairs(data.cost.boxes) do amounts[i] = box.amount end
    T.eq("... and no sum, as in the order", table.concat(amounts, " "), "- - -")
    env.prices[8172] = Today(990)
    env.addon.Profit:Invalidate()
    env.window:Render()
    tab(env, SHOPPING)

    tab(env, PROFIT)
    local O, updates = env.addon.ProfitOrder, 0
    local update = O.Update
    O.Update = function(...) updates = updates + 1 return update(...) end
    T.check("the button is off", not env.window.profitPanel.button:IsEnabled())
    env.addon.ProfitTab:OnButton(env.window)           -- (even if a click got through)
    T.eq("a click writes nothing", updates, 0)
    env.window.profitPanel.data.button.action = "update"
    env.addon.ProfitTab:OnButton(env.window)
    T.eq("nor does an action handed over with a disabled button", updates, 0)
    O.Update = update
    tab(env, SHOPPING)

    env.secondBook("read")
    T.eq("opened: the sums, to the copper", boxes(env), sums)
    T.eq("opened: the max prices", maxes(), prices)
    T.eq("opened: nothing to say", picks(env), recipes)
    T.eq("opened: the Profit tab", profitNote(), "Wild Leather Leggings: nil / In Shopping")

    env.secondBook("gone")
    T.check("read, and the recipe gone: changed", picks(env):find("!recipe changed", 1, true) ~= nil,
        picks(env))
    T.check("... on the Profit tab too", profitNote():find("recipe changed", 1, true) ~= nil, profitNote())
end)

T.section("the leveling Shopping list button", function()
    local env = load({ below = true })
    both(env)
    T.eq("fixture: the order", env.window.shoppingView .. " " .. env.window.shoppingSource, "order order")
    tab(env, 1)
    env.ui.fire(env.window.nextBlock.button, "OnClick")
    T.eq("Shopping", env.window.tab, "shopping")
    T.eq("the leveling list", switch(env), "leveling")
    T.eq("for the merchant too", env.window.shoppingSource, "path")
end)

T.section("Leveling without a path", function()
    local env = load({ below = true })
    local window = env.window
    both(env)
    window:ShowNotice("No path today.")
    tab(env, SHOPPING)
    T.eq("fixture: the order", window.shoppingSource, "order")
    click(env, "leveling")
    T.eq("the notice", leveling(env), "No path today.")
    T.eq("the merchant panel leaves the order", window.shoppingSource, "path")
    click(env, "order")
    env.open = false
    window:OnProfessionClosed()
    window:HideLive()
    T.eq("closing the profession keeps the list shown last", window.shoppingSource, "order")
end)

T.section("another profession's order in planning", function()
    local env = load()
    both(env)
    env.playerSkill, env.playerCap = 300, 300
    env.window:OpenPlanning("alchemy")
    T.eq("its own label", label(env), "Shopping")
    tab(env, SHOPPING)
    T.eq("its own order", leveling(env), EMPTY)
    fill(env, { "Wild Leather Vest", 3 })
    T.eq("shown", picks(env), "Wild Leather Vest x3")
    env.ui.fire(pickRow(env, "Wild Leather Vest").stepper.plus, "OnClick")
    T.eq("saved as its own", saved(env, "alchemy"), VEST .. " x4")
    T.eq("the other untouched", saved(env), LEGGINGS .. " x50; " .. VEST .. " x20")
    T.check("the profession's dropdown stays", env.window.planRow.shown)
end)

T.section("what was in the bank is in the bags", function()
    local env = load()
    env.owned, env.breakdown = { [4304] = 2000 }, { [4304] = { bags = 1960, bank = 40 } }
    env.addon.Profit:Invalidate()
    fill(env, { "Wild Leather Leggings", 125 })
    local function todo()
        local row = total(env, "Thick Leather")
        return plain(row.desc.cols[3]) .. (row.colTicks[3].shown and "tick" or "")
    end
    T.eq("fixture: to fetch", todo(), "bank 40")
    env.breakdown = { [4304] = { bags = 2000 } }
    env.addon.Profit:Invalidate()
    env.window:Refresh()                                   -- (bags changed)
    T.eq("a tick", todo(), "tick")
end)

T.section("item data the order waits for", function()
    local env = load({ noItems = true })
    both(env)
    T.check("a reagent without its icon", env.window:ProfitWaitsForIcon(4304))
    T.check("the recipe's item", env.window:ProfitWaitsForIcon(8212))
    T.check("not another", not env.window:ProfitWaitsForIcon(12345))
    env.unknown[8153] = true
    env.addon.db.global.profitItems = nil              -- (the facts saved so far)
    env.window:Render()
    T.eq("a price on its way", item(env, "Wildvine").desc.cols[3] .. " " .. total(env, "Wildvine").desc.cols[4], "loading loading")
    for _, row in ipairs(env.window.list.rows) do if row.desc.itemId == 8153 then row.desc.icon = "icon8153" end end
    T.check("is waited for, its icon there or not", env.window:ProfitWaitsForIcon(8153))
    -- what is only made shows "-" for its price; its name is waited for by its icon
    env = load({ noItems = true })
    both(env)
    env.ui.fire(pickRow(env, "Wild Leather Leggings"), "OnClick", "LeftButton")
    env.ui.fire(pickRow(env, "Wild Leather Vest"), "OnClick", "LeftButton")
    T.eq("fixture: only made, folded away", total(env, "Cured Thick Hide").desc.cols[4], "-")
    T.check("its row is waited for", env.window:ProfitWaitsForIcon(8172))
    env = load()
    both(env)
    T.check("all there: nothing waits", not env.window:ProfitWaitsForIcon(4304))

    -- A name that comes late: its number until then, waited for, and there after the redraw.
    local opts = { noItems = true }
    env = load(opts)
    env.realItems = {}
    env.addon.Profit:Invalidate()
    both(env)
    T.check("nameless: its number, twice", item(env, "item 8153") ~= nil and total(env, "item 8153") ~= nil)
    T.check("waited for", env.window:ProfitWaitsForIcon(8153))
    opts.noItems = nil
    env.addon.Profit:Invalidate()
    env.window:Refresh()
    T.check("drawn with its name and icon", item(env, "Wildvine") ~= nil and total(env, "Wildvine").desc.icon == "icon8153")
    T.check("no number left", total(env, "item 8153") == nil and not env.window:ProfitWaitsForIcon(8153))
end)

T.section("what the merchant panel is given", function()
    local env = load({ below = true })
    local window = env.window
    local function rows()
        local list, name = window:MerchantRows()
        local out = {}
        for i, row in ipairs(list or {}) do out[i] = row.itemId .. " " .. tostring(row.name) .. " " .. row.toBuy end
        return table.concat(out, "; ") .. " @ " .. tostring(name)
    end
    env.account = { missing = { rows = { { itemId = 1, name = "Path Thread", toBuy = 5, need = 5, have = 0 } },
        recipeRows = {}, buyTotal = 0, recipeCosts = 0 }, reagents = 0, recipes = 0, spend = 0, sale = 0, net = 0 }
    T.eq("no order shown: the path's", rows(), "1 Path Thread 5 @ Tailoring")
    fill(env, { "Embroidered Ceremonial Coat of the Nine Weavers", 2 })
    T.eq("fixture: the order shown", window.shoppingSource, "order")
    T.eq("the order's vendor reagents", rows(), "9101 Fixed Thread 2 @ Tailoring")
    tab(env, 1)
    T.eq("still, on another tab", rows(), "9101 Fixed Thread 2 @ Tailoring")
    env.open = false
    window:OnProfessionClosed()
    T.eq("the profession window closed", rows(), "9101 Fixed Thread 2 @ Tailoring")
    env.owned = { [9101] = 1 }
    T.eq("bought one", rows(), "9101 Fixed Thread 1 @ Tailoring")
    env.open, env.owned = true, nil
    window:Update(W.path({ actualSkill = 250, currentSkill = 250 }))
    tab(env, SHOPPING)
    click(env, "leveling")
    T.eq("the leveling list shown last: the path's", rows(), "1 Path Thread 5 @ Tailoring")
    local nudges = 0
    env.addon.Client.IsMerchantOpen = function() return true end
    env.addon.MerchantPanel = { ScheduleRefresh = function() nudges = nudges + 1 end }
    window:Render()
    T.eq("a redraw tells the merchant panel nothing", nudges, 0)
    click(env, "order")
    T.eq("another list does", nudges, 1)
    env.ui.fire(pickRow(env, RECIPES[COAT].name).stepper.plus, "OnClick")
    T.eq("a new number too", nudges, 2)
end)

T.section("the merchant panel and a recipe the game changed", function()
    local env = load()
    fill(env, { RECIPES[COAT].name, 2 })
    local function rows()
        local out = {}
        for i, row in ipairs((env.window:MerchantRows())) do out[i] = row.itemId .. " " .. row.toBuy end
        return table.concat(out, "; ")
    end
    T.eq("fixture: its thread", rows(), "9101 2")
    env.recipes[COAT] = Rec(COAT, RECIPES[COAT].name, 9203, { { 4304, 16 }, { 9101, 1 } })
    env.addon.Profit:Invalidate()
    env.window:Render()
    T.check("fixture: its row says so", picks(env):find("!recipe changed", 1, true) ~= nil, picks(env))
    local judges = env.judges
    T.eq("nothing is bought for it", rows(), "")
    T.eq("asking judges nothing", env.judges, judges)
    env.noBook = true
    T.eq("no book to ask: as saved", rows(), "9101 2")
end)

T.section("Classic: nothing of it", function()
    local env = load({ family = "classic", setup = function(e)
        e.addon.CharStore:Profession("tailoring").profitOrder = { version = 1, picks = { { id = LEGGINGS, n = 5,
            mode = "vendor", name = "x", at = 0, plan = { id = LEGGINGS, nodes = {} } } }, ways = {} }
    end })
    T.eq("fixture: an order is there", env.addon.ProfitOrder:Count("tailoring"), 1)
    tab(env, SHOPPING)
    T.eq("a plain label", label(env), "Shopping")
    T.check("nothing built", env.window.orderHead == nil and env.window.orderSwitch == nil)
    T.eq("the source is the path", env.window.shoppingSource ~= "order", true)
end)

-- Where things are ------------------------------------------------------------------------

local function Whole(fs) return fs.width == nil or fs.width == 0 or fs.width >= fs:GetUnboundedStringWidth() end

-- What is wrong with a row of a table of materials: a word of its name broken, a text, a box
-- or its switch over another or past the row.
local function TableRowFaults(row, frame)
    local faults, parts = {}, {}
    local name, text, longest = row.text, row.text.text, 0
    local left, _, right = Rect(name, frame)
    for word in text:gmatch("%S+") do
        name:SetText(word)
        longest = math.max(longest, name:GetUnboundedStringWidth())
    end
    name:SetText(text)
    if os.getenv("WIDTHS") then
        print(("%s: room %d, longest word %d, above %s: %s / %s"):format(text, right - left, longest,
            tostring(row.nameAbove), plain(row.cols[3].text or ""), plain(row.colSubs[3] and row.colSubs[3].text or "")))
    end
    if longest > right - left then faults[1] = "a word of a name broken: " .. text end

    local _, rowTop, rowRight, rowBottom = Rect(row, frame)
    local function Add(what, region, width, height, fromRight, cell)
        local l, t, r, b = Rect(region, frame)
        local middle = (t + b) / 2
        if fromRight then l = r - width else r = l + width end
        t, b = middle - height / 2, middle + height / 2
        if t < rowTop or b > rowBottom or r > rowRight then faults[#faults + 1] = what .. " past the row: " .. text end
        for _, other in ipairs(parts) do
            -- (a value stands in its own box)
            if l < other[3] and other[1] < r and t < other[4] and other[2] < b and not (cell and cell == other.cell) then
                faults[#faults + 1] = what .. " over " .. other.what .. ": " .. text
            end
        end
        parts[#parts + 1] = { l, t, r, b, what = what, cell = cell }
    end
    name.width = right - left   -- (between two anchors: what its lines are broken by)
    Add("name", name, math.min(right - left, name:GetUnboundedStringWidth()), name:GetStringHeight())
    name.width = 0
    if row.icon.shown then Add("icon", row.icon, 14, 14) end
    if row.desc.switch then Add("switch", row.switch, row.switch.width, row.switch.height) end
    for i, value in ipairs(row.cols) do
        if (value.text or "") ~= "" then
            Add("figure " .. i, value, value:GetUnboundedStringWidth(), 12, true, i)
        end
        if row.colTicks[i].shown then Add("tick " .. i, row.colTicks[i], 12, 12, true) end
        if row.colSubs[i].shown then
            Add("small line " .. i, row.colSubs[i], row.colSubs[i]:GetUnboundedStringWidth(), 12, true)
        end
        local box = row.cellBoxes[i]
        if box and box.shown then Add("box " .. i, box, box.width, box.height, true, i) end
    end
    return faults
end

-- Is a word of a name cut in the room it was given? (What stands on one line has to fit whole.)
local function NameCut(row, frame)
    local name, text = row.text, row.text.text
    local left, _, right = Rect(name, frame)
    local longest = name:GetUnboundedStringWidth()
    if name.wordWrap then
        longest = 0
        for word in text:gmatch("%S+") do
            name:SetText(word)
            longest = math.max(longest, name:GetUnboundedStringWidth())
        end
        name:SetText(text)
    end
    return longest > right - left
end

local function CheckLayout(name, env)
    local window, bad = env.window, {}
    local frame = window.frame
    local parts = { { "list box", window.listBox } }
    for i, box in ipairs(boxes(env) ~= "hidden" and window.orderHead.sums.boxes or {}) do
        parts[#parts + 1] = { "box " .. i, box.frame }
        if not Whole(box.amount) then bad[#bad + 1] = "sum cut: " .. box.amount.text end
        local inside = box.frame.width - 16
        if box.amount:GetUnboundedStringWidth() > inside then bad[#bad + 1] = "sum past its box: " .. box.amount.text end
        for _, note in ipairs(box.notes) do
            if note.amount.shown ~= false and not Whole(note.amount) then bad[#bad + 1] = "note cut: " .. note.amount.text end
            if note.amount.shown ~= false and note.amount:GetUnboundedStringWidth() > inside then
                bad[#bad + 1] = "note past its box: " .. note.amount.text
            end
        end
    end
    if window.orderSwitch and window.orderSwitch:IsVisible() then
        for value, button in pairs(window.orderSwitch.group.buttons) do parts[#parts + 1] = { value, button } end
    end
    if window.planRow.shown then parts[#parts + 1] = { "profession", window.planRow } end
    if window.status.shown then parts[#parts + 1] = { "status", window.status } end
    local rects = {}
    for i, part in ipairs(parts) do
        local l, t, r, b = Rect(part[2], frame)
        rects[i] = { l, t, r, b }
        if l < 0 or t < 24 or r > frame.width or b > frame.height then bad[#bad + 1] = part[1] .. " outside" end
        for j = 1, i - 1 do
            local o = rects[j]
            if l < o[3] and o[1] < r and t < o[4] and o[2] < b then bad[#bad + 1] = part[1] .. " over " .. parts[j][1] end
        end
    end
    local _, top, _, bottom = Rect(window.list.frame, frame)
    if bottom - top < 300 then bad[#bad + 1] = "only " .. (bottom - top) .. " of list" end
    local below = 0
    for _, row in ipairs(window.list.rows) do
        local l, t, r, b = Rect(row, window.list.content)
        if t < below then bad[#bad + 1] = "row over row: " .. tostring(row.desc.text) end
        below = b
        if l < 0 or r > window.list.width then bad[#bad + 1] = "row outside: " .. tostring(row.desc.text) end
        if (row.desc.kind == "cols" or row.desc.kind == "picked") and NameCut(row, frame) then
            bad[#bad + 1] = "name cut: " .. row.text.text
        end
        if row.desc.kind == "cols" then
            local name = row.text
            local full = name:GetUnboundedStringWidth()
            local _, _, nameEnd = Rect(name, frame)
            if row.desc.layout then
                for _, fault in ipairs(TableRowFaults(row, frame)) do bad[#bad + 1] = fault end
            end
            for i, fs in ipairs(row.cols) do
                if fs.shown ~= false and not Whole(fs) then bad[#bad + 1] = "figure cut: " .. fs.text end
                local sub = row.colSubs[i]
                if sub.shown and not Whole(sub) then bad[#bad + 1] = "small line cut: " .. sub.text end
            end
        elseif row.desc.kind == "picked" then
            local _, _, nameEnd = Rect(row.text, frame)
            local stepLeft, _, stepRight = Rect(row.stepper, frame)
            local actionLeft = Rect(row.action, frame)
            if nameEnd > stepLeft or stepRight > actionLeft then bad[#bad + 1] = "a recipe's parts overlap" end
            for _, key in ipairs({ "made", "info", "loss", "sub" }) do
                local line = row[key]
                local lineLeft, lineTop = Rect(line, frame)
                local _, _, _, stepEnd = Rect(row.stepper, frame)
                if line.shown and row.stepper.shown and lineTop < stepEnd
                        and lineLeft + math.min(line.width, line:GetUnboundedStringWidth()) > stepLeft then
                    bad[#bad + 1] = key .. " under the number: " .. row.text.text
                end
            end
        end
    end
    T.eq(name, table.concat(bad, "; "), "")
end

T.section("the smallest window, three recipes, nine reagents, 9999 crafts", function()
    local env = load()
    env.ui.wrapped = true
    env.prices = { [8172] = Today(990) }
    env.window.frame:SetSize(460, 660)
    env.addon.Profit:Invalidate()
    fill(env, { RECIPES[COAT].name, 9999 }, { "Wild Leather Leggings", 9999 }, { "Wild Leather Vest", 9999 })
    T.eq("fixture: three", #order(env).picks, 3)
    CheckLayout("at the cap", env)
    env.playerSkill, env.playerCap = 300, 300
    env.window:OpenPlanning("tailoring")
    env.window.frame:SetSize(460, 660)
    env.window:Render()
    T.check("fixture: planning, the order", env.window.planRow.shown and env.window.orderShown)
    CheckLayout("in planning", env)
    env = load({ below = true })
    env.ui.wrapped = true
    env.window.frame:SetSize(460, 660)
    fill(env, { RECIPES[COAT].name, 9999 }, { "Wild Leather Leggings", 9999 }, { "Wild Leather Vest", 9999 })
    CheckLayout("below the cap", env)
    env.addon.db.profile.profit.mode = "auction"
    env.sales = { [8214] = Today(50000) }
    env.addon.Profit:Invalidate()
    fill(env, { "Wild Leather Cloak", 9999 })
    T.eq("fixture: one for the auction house", pickRow(env, "Wild Leather Cloak").desc.tag, "Auction")
    CheckLayout("with an auction recipe", env)
    env.window.frame:SetSize(640, 900)
    env.window:Render()
    CheckLayout("the largest window", env)
end)

-- An order made at everyday prices (at dear ones nothing would be listed to add), then
-- these prices, this stock and these places of it, in a window `width` wide.
local function Stocked(width, price, owned, breakdown, setup)
    local env = load({ setup = setup })
    env.ui.wrapped = true
    env.window.frame:SetSize(460, 660)
    fill(env, { "Wild Leather Leggings", 370 }, { "Wild Leather Vest", 100 })
    for _, id in ipairs({ 4304, 8153, 8171, 8150 }) do env.prices[id] = price and Today(price) end
    env.owned, env.breakdown = owned, breakdown
    env.addon.Profit:Invalidate()
    env.window.frame:SetSize(width, 660)
    env.window:Refresh()
    return env
end
local function Above(env)
    local names = {}
    for _, row in ipairs(env.window.list.rows) do
        if row.nameAbove then names[#names + 1] = row.text.text end
    end
    return table.concat(names, ", ")
end
local function Step(env, name)
    local desc = total(env, name).desc
    return plain(desc.cols[3]) .. "(" .. plain(desc.colSubs[3] or "") .. ")"
end
local DEAR = 129148   -- 12g 91s 48c

-- As the owner's order looked in the smallest window: names, and what each costs and sells for.
T.section("long names beside prices of many gold", function()
    for _, width in ipairs({ 460, 520, 600 }) do
        for _, price in ipairs({ 1261, DEAR, 1129999 }) do
            local env = load()
            env.ui.wrapped = true
            env.window.frame:SetSize(width, 660)
            local name = width .. " wide, " .. price .. " copper"
            fill(env, { RECIPES[COAT].name, 3 }, { "Wild Leather Leggings", 20 }, { "Wild Leather Vest", 99 })
            T.eq(name .. ": three", #order(env).picks, 3)
            for id in pairs(NAMES) do env.prices[id] = Today(price) end
            env.addon.Profit:Invalidate()
            env.window:Refresh()
            CheckLayout(name, env)
        end
    end
end)

-- The widest the To do cell gets, beside prices of more than ten gold.
T.section("the widest steps to fetch", function()
    -- each item with its own places; Cured Thick Hide: fetched and made
    local owned = { [4304] = 300, [8153] = 400, [8171] = 400, [8150] = 450, [8172] = 200 }
    local breakdown = {
        [4304] = { bags = 100, bank = 150, mail = 50 },
        [8153] = { bags = 200, guildBank = 150, auctions = 50 },
        [8171] = { bags = 100, mail = 150, guildBank = 150 },
        [8150] = { bags = 100, mail = 150, guildBank = 150, alts = { ["Bankalton-PvP"] = { bank = 50 } } },
        [8172] = { bags = 50, alts = { ["Bankalton-PvP"] = { bank = 150 } } },
    }
    local env = Stocked(460, DEAR, owned, breakdown)
    CheckLayout("the smallest window", env)
    T.check("fixture: names above their figures", Above(env):find("Thick Leather", 1, true) ~= nil, Above(env))
    env.window.frame:SetSize(560, 660)
    env.window:Refresh()
    CheckLayout("the same window as wide as it opens", env)
    T.eq("... every name beside its figures again", Above(env), "")
    CheckLayout("the smallest window, everyday prices", Stocked(460, nil, owned, breakdown))
end)

T.section("the smallest window, to buy and to fetch", function()
    local owned, breakdown = { [4304] = 300 }, { [4304] = { bags = 100, bank = 150, mail = 50 } }
    local env = Stocked(460, nil, owned, breakdown)
    CheckLayout("everyday prices", env)
    T.eq("... every name beside its figures", Above(env), "")
    CheckLayout("prices over ten gold", Stocked(460, DEAR, owned, breakdown))
    env = Stocked(560, nil, owned, breakdown)
    CheckLayout("as it opens, everyday prices", env)
    T.eq("... every name beside its figures", Above(env), "")
end)

T.section("the smallest window: his own auctions, missing, crafts", function()
    local env = Stocked(460, DEAR, { [4304] = 7120, [8153] = 940 },
        { [4304] = { bags = 7080, auctions = 40 }, [8153] = { bags = 790, guildBank = 150 } })
    T.eq("fixture: one step each", Step(env, "Thick Leather") .. " " .. Step(env, "Wildvine"),
        "your auctions 40() guild bank 150()")
    CheckLayout("a long single step", env)

    -- the hide three a craft, and a reagent nobody sells
    env = Stocked(460, DEAR, { [9107] = 95 }, { [9107] = { bags = 95 } }, function(e)
        e.recipes[10482] = Rec(10482, "Cured Thick Hide", 8172, { { 8171, 1 }, { 8150, 1 } })
        e.recipes[10482].qmin, e.recipes[10482].qmax = 3, 3
        e.recipes[VEST] = Rec(VEST, "Wild Leather Vest", 8211, { { 4304, 12 }, { 8153, 2 }, { 8172, 1 }, { 9107, 1 } })
        e.bound[9107] = true
        e.owned = { [9107] = 1000 }
    end)
    T.eq("fixture: missing and crafts", Step(env, "item 9107") .. " " .. Step(env, "Cured Thick Hide"), "missing 5() make 840(280 crafts)")
    CheckLayout("missing, and a number of crafts", env)
end)

T.section("a recipe that loses money, in the window", function()
    for _, width in ipairs({ 460, 560 }) do
        local env = load({ setup = function(e) e.prices[8172] = Today(990) end })
        env.ui.wrapped = true
        env.window.frame:SetSize(width, 660)
        fill(env, { "Wild Leather Leggings", 370 }, { "Wild Leather Vest", 100 })
        local name = width .. " wide: "
        local row = pickRow(env, "Wild Leather Leggings")
        local bare, sums, infoAt = row.height, env.window.orderHead.height, -row.info.points[1][5]
        T.check(name .. "none loses", not row.loss.shown and row.desc.loss == nil)
        env.prices[4304] = Today(800)
        env.addon.Profit:Invalidate()
        env.window:Refresh()
        row = pickRow(env, "Wild Leather Leggings")
        -- (The line over it can have moved down, clear of the number: it got longer.)
        local moved = -row.info.points[1][5] - infoAt
        T.check(name .. "the red line, wrapped, and the frame grows", row.loss.shown and (moved == 0 or moved == 4)
            and row.loss:GetStringHeight() >= 24 and row.height == bare + moved + row.loss:GetStringHeight(), row.height .. " " .. bare)
        T.check(name .. "says what and why", plain(row.desc.loss.text):find("^Loses .- at today's prices%. "
            .. "Thick Leather costs 8s, your max price is ") ~= nil, row.desc.loss.text)
        local notes = env.window.orderHead.sums.boxes[3].notes
        T.check(name .. "the note under the profit", notes[2].label.text:find("2 recipes lose", 1, true) ~= nil
            and notes[2].amount.shown and env.window.orderHead.height > sums)
        CheckLayout(name .. "nothing overlaps", env)

        -- a switch the line has nothing to do with (the materials of the other recipe)
        local switched = material(env, LEGGINGS, "Cured Thick Hide")
        local _, before = Rect(switched, env.window.frame)
        local other = material(env, VEST, "Cured Thick Hide").switch
        env.ui.fire(other.buy, "OnClick")
        local _, after = Rect(material(env, LEGGINGS, "Cured Thick Hide"), env.window.frame)
        T.eq(name .. "a switch of the other recipe moves nothing here", after, before)

        env.ui.fire(pickRow(env, "Wild Leather Leggings"), "OnClick", "LeftButton")
        row = pickRow(env, "Wild Leather Leggings")
        T.check(name .. "folded: still there", row.desc.toggle == "closed" and row.loss.shown)
        env.ui.fire(row.lossHover, "OnClick", "LeftButton")
        T.eq(name .. "a click on the line opens it again", pickRow(env, "Wild Leather Leggings").desc.toggle, "open")
    end
end)

T.section("a finished recipe in the window", function()
    for _, width in ipairs({ 460, 560 }) do
        local env = load()
        local window, name = env.window, width .. " wide: "
        window.frame:SetSize(width, 660)
        both(env)
        count(env, LEGGINGS, 50)
        T.eq(name .. "the label counts what is left", label(env), "Shopping (1)")
        local row = pickRow(env, "Wild Leather Leggings")
        T.check(name .. "what it says, in green", row.made.shown and row.made.text == "All 50 made"
            and row.made.color[2] > row.made.color[1])
        T.check(name .. "no chevron, no box", not (row.chevron and row.chevron.shown) and not (row.stepper and row.stepper.shown))
        T.eq(name .. "no materials", material(env, LEGGINGS, "Thick Leather"), nil)
        T.check(name .. "the vest's stay", material(env, VEST, "Thick Leather") ~= nil and boxes(env) ~= "hidden")
        T.check(name .. "the total is for one", said(env, "Materials in total|cffb3b3b3  for 1 item|r"))
        CheckLayout(name .. "nothing overlaps", env)
        env.ui.fire(row, "OnClick", "LeftButton")
        T.check(name .. "a click folds nothing", next(window.orderFolds or {}) == nil)

        count(env, VEST, 20)
        T.eq(name .. "all made: a plain label", label(env), "Shopping")
        T.eq(name .. "no sums", boxes(env), "hidden")
        T.check(name .. "the line instead", said(env, FINISHED))
        T.eq(name .. "no total", TotalNames(env), "")
        CheckLayout(name .. "all made: nothing overlaps", env)
        env.ui.fire(pickRow(env, "Wild Leather Leggings").action, "OnClick")
        T.eq(name .. "Remove", saved(env), VEST .. " x0")
        T.check(name .. "the other stays, with the line", pickRow(env, "Wild Leather Vest") ~= nil and said(env, FINISHED))
        env.ui.fire(pickRow(env, "Wild Leather Vest").action, "OnClick")
        T.eq(name .. "the last one removed", leveling(env), EMPTY)
    end
end)

T.section("the price box in a row with its name above", function()
    local env = Stocked(460, DEAR, { [4304] = 300 }, { [4304] = { bags = 100, bank = 150, mail = 50 } })
    local list = env.window.list
    local row = total(env, "Thick Leather")
    T.eq("fixture: above", row.nameAbove, true)
    env.ui.fire(row.colButtons[4], "OnClick")
    T.check("open", list:EditingCell() ~= nil)
    row = total(env, "Thick Leather")
    local l, t, r, b = Rect(list.editBox, list.content)
    local cl, ct, cr, cb = Rect(row.cellBoxes[4], list.content)
    T.eq("on its cell", l .. " " .. r .. " " .. (t + b) / 2, cl .. " " .. cr .. " " .. (ct + cb) / 2)
end)

T.section("taking new max prices in the window", function()
    for _, width in ipairs({ 460, 560 }) do
        local env = load({ setup = function(e) e.prices[8172] = Today(990) end })
        env.window.frame:SetSize(width, 660)
        both(env)
        local name = width .. " wide: "
        local row = pickRow(env, "Wild Leather Leggings")
        T.check(name .. "nothing to take after adding", not (row.update and row.update.shown))
        local old = env.addon.ProfitOrder:Find("tailoring", LEGGINGS)
        env.prices[4304] = Today(400)
        env.addon.Profit:Invalidate()
        env.window:Refresh()
        row = pickRow(env, "Wild Leather Leggings")
        T.check(name .. "a new price: the button", row.update and row.update.shown)
        CheckLayout(name .. "nothing overlaps", env)
        local judged = env.judges
        env.ui.fire(row.update, "OnClick", "LeftButton")
        local pick, index = env.addon.ProfitOrder:Find("tailoring", LEGGINGS)
        T.check(name .. "taken: another plan, the same number, place, sale and ways", index == 1 and pick.n == 50
            and pick.mode == old.mode and pick.ways[8172] == old.ways[8172]
            and not env.addon.ProfitPlan.Same(pick.plan, old.plan))
        T.eq(name .. "nothing judged", env.judges, judged)
        row = pickRow(env, "Wild Leather Leggings")
        T.check(name .. "the button goes", not row.update.shown)
        T.check(name .. "the other recipe keeps its own", pickRow(env, "Wild Leather Vest").update.shown)
    end
end)

T.section("where the order's sums and list stand", function()
    for _, case in ipairs({ { "at the cap", nil, "0,52,460,132", "10,140,430,640" },
        { "below the cap", { below = true }, "0,80,460,160", "10,168,430,640" } }) do
        local env = load(case[2])
        local window = env.window
        window.frame:SetSize(460, 660)
        fill(env, { "Wild Leather Leggings", 50 })
        T.check("fixture: the order after the Profit tab, " .. case[1], window.orderShown)
        T.eq("the sums, " .. case[1], table.concat({ Rect(window.orderHead, window.frame) }, ","), case[3])
        T.eq("the list, " .. case[1], table.concat({ Rect(window.list.frame, window.frame) }, ","), case[4])
    end
end)

T.finish()
