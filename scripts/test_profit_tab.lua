-- scripts/test_profit_tab.lua
--
-- The Profit tab in the window (WoW Forever, always there): the controls, the recipe
-- list under its titles, the chosen recipe under the list, what each click changes and
-- what it does not. The real window on the fake UI; the real Profit:TabState and its
-- cache, Profit.PriceNow and shopping order, with the book, the requirement, the prices
-- and the judgement stubbed: the judgement runs the real engine on recipes and prices of
-- real reports (vendor, a craft must leave 10s) and is counted.
--
-- Run from the addon root:  lua5.1 scripts/test_profit_tab.lua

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
    [11176] = "Dream Dust", [16202] = "Lesser Eternal Essence", [14343] = "Small Brilliant Shard",
    [8211] = "Wild Leather Vest", [9660] = "Runed Ceremonial Thread of the Nine Weavers" }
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
    [9461] = Rec(9461, "Ceremonial Thread", 9660, { { 9104, 400000 } }),
    -- made up, for the room it takes: nine reagents, one of them made
    [COAT] = Rec(COAT, "Embroidered Ceremonial Coat of the Nine Weavers", 9203, { { 4304, 16 }, { 8153, 2 },
        { 8172, 2 }, { 9101, 1 }, { 9102, 1 }, { 9103, 3 }, { 9104, 3 }, { 9105, 3 }, { 9106, 3 } }),
}
local JUDGE = { LEGGINGS, VEST, CLOAK, 9001, 9002, COAT }
local PRICES = { [4304] = Today(499), [8153] = Today(33), [8171] = Today(691), [8150] = Today(283),
    [9101] = Vendor(900), [9102] = Today(50), [9103] = Today(5), [9104] = Today(5), [9105] = Today(5),
    [9106] = Today(5) }
local SELL = { [8212] = 11585, [8211] = 8100, [8214] = 9017, [9201] = 1500, [9202] = 2000, [9203] = 11500 }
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
--   env.gear     [itemId] = { quality, level, class }: what disenchanting goes by
--   env.judges, env.tabStates   counted
-- With profile.profit.unlearned on, a recipe with `toLearn` (Unlearned) is judged like the
-- others, without slices (scripts/test_profit_slices.lua has those); off, not at all.
local function load(opts)
    opts = opts or {}
    local env = W.load(opts.family or "forever", PROFIT_FILES)
    local addon = env.addon
    env.line = "tailoring"
    env.addon.Client.GetLine = function() return env.line, 300, 300 end
    addon.Client.ItemFacts = function(_, id)
        if env.unknown[id] then return nil end
        return { sell = SELL[id] or 0, bind = 0 }
    end
    addon.Client.Now = function() return NOW end
    addon.Client.GetItemInfo = function(_, id)
        if not opts.noItems then return ItemInfo(NameOf(id), "icon" .. id) end
    end
    addon.db.profile.profit = { minLeave = 1000, mode = "vendor", sort = "profit" }
    env.house = opts.house == nil and "EU-PvP-Alliance" or (opts.house or nil)
    env.judges, env.tabStates, env.yours, env.own, env.prices, env.unknown = 0, 0, {}, {}, {}, {}
    env.gear = {}

    local book = { savedAt = 1, count = 7, recipes = {} }
    addon.ProfitBook = {
        Capture = function() return book, { ms = 1 } end,
        All = function() return { tailoring = book, alchemy = book } end,
        Current = function() return true end,
        Learned = function() return {} end,
        Has = function() return true end,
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
        local names, nameless, waiting, waits = NameOf, {}, nil, {}
        if env.realItems then
            local Items = addon.ProfitItems
            Items:BeginRun()
            local met = {}
            for _, id in ipairs(env.realItems) do
                met[id] = Items:Facts(id) or false
                if not met[id] then waits[id] = true end
            end
            names, nameless, waiting = addon.Profit.NameReader(met)
        end
        local shows, judge = addon.db.profile.profit.unlearned, {}
        for _, id in ipairs(env.judge or JUDGE) do
            if shows or not RECIPES[id].toLearn then judge[#judge + 1] = id end
        end
        local yours = {}
        local result = E.Judge({
            mode = o.mode, minLeave = o.minLeave, cutPercent = 5, staleDays = 3,
            recipes = RECIPES, judge = judge,
            price = PriceOf,
            market = function(id) return (env.sales or {})[id] or { kind = "none", source = "none" } end,
            facts = function(id)
                local gear = env.gear[id] or {}
                return { sell = SELL[id] or 0, bind = 0, quality = gear.quality or 1, level = gear.level or 1,
                    class = gear.class or 0 }
            end,
            bound = function() return false end,
            disenchant = function(id, facts) return addon.ProfitDisenchant.Of(id, facts, false) end,
            material = function(id)
                local info = PriceOf(id)
                if info.yours and o.mode == "disenchant" and not yours[id] then
                    yours[id], yours[#yours + 1] = true, id
                end
                return info
            end,
            stock = env.owned or STOCK,
        })
        local head = { mode = o.mode, minLeave = o.minLeave, book = { learned = #JUDGE }, loading = 0, names = names,
            nameless = nameless, namelessSet = waiting, scan = { time = NOW - 60, age = 0, now = NOW },
            sources = { auctionator = true }, todayCount = 4, marketCount = 4, yoursCount = #yours,
            yours = yours }
        for _, id in ipairs(env.loadingIds or {}) do waits[id] = true end
        return result, head, env.owned or STOCK, {}, not shows and { waits = waits } or nil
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
        if row.desc.kind == "entry" and row.desc.text == name then return row, i end
    end
end

local function recipeNames(window)
    local out = {}
    for _, row in ipairs(window.list.rows) do out[#out + 1] = row.desc.text end
    return table.concat(out, ", ")
end

local function selected(window)
    local out = {}
    for _, row in ipairs(window.list.rows) do
        if row.desc.selected then out[#out + 1] = row.desc.text end
    end
    return table.concat(out, ",")
end

local function reagent(window, name)
    for i, row in ipairs(window.profitPanel.list.rows) do
        if row.desc.text == name then return row, i end
    end
end

-- "Vendor pays 1g 15s; Reagents 1g; Profit 15s" of the boxes as drawn.
local function sums(window)
    local out = {}
    for i, box in ipairs(window.profitPanel.sums.boxes) do
        out[i] = plain(box.caption.text) .. " " .. plain(box.amount.text)
    end
    return table.concat(out, "; ")
end

local function button(window)
    local b = window.profitPanel.button
    return b.text .. (b.enabled and "" or " (off)")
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

-- What stands in the Min profit boxes: gold/silver/copper.
local function minProfit(head)
    local box = head.minBox
    return box.gold.text .. "/" .. box.silver.text .. "/" .. box.copper.text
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

T.section("what the view is told of the character", function()
    local env = load()
    local V, told = env.addon.ProfitView, {}
    for _, name in ipairs({ "List", "Panel" }) do
        local real = V[name]
        V[name] = function(state, second, ui)
            told[name] = tostring(ui.skill) .. " " .. tostring(ui.profession) .. " " .. tostring(ui.patternName(4304))
            return real(state, second, ui)
        end
    end
    env.addon.ProfitTab:Rows(env.window, "tailoring")
    T.eq("the list: skill, profession, an item's name", told.List, "300 Tailoring Thick Leather")
    T.eq("the panel: the same", told.Panel, told.List)
    T.eq("no rank in a profession is no skill of 0", env.window:SkillIn("alchemy"), nil)
end)

T.section("as it opens", function()
    local env = load()
    local window, head, panel = env.window, env.window.profitHead, env.window.profitPanel
    T.eq("the Profit tab shown", window.tab, "profit")
    T.check("the controls and the panel shown", head:IsVisible() and panel:IsVisible())
    T.eq("one judgement", env.judges, 1)
    T.eq("the controls' words", table.concat({ head.sellLabel.text, head.sell.buttons.vendor.text,
        head.sell.buttons.auction.text, head.minLabel.text, minProfit(head), head.perCraft.text }, " | "),
        "Sell to | Vendor | Auction | Min profit | 0/10/0 | per craft")
    T.eq("Vendor selected", head.sell:GetSelected(), "vendor")
    T.check("no list title", not window.listTitle.shown)
    local titles = {}
    for i, column in ipairs(head.titles.columns) do titles[i] = head.titles.cells[i].text.text end
    T.eq("the titles, the search over the names", table.concat(titles, " | "), " | Cost | Vendor pays | Profit")
    T.eq("the first row is the chosen one", selected(window), "Wild Leather Leggings")
    T.eq("its name", panel.name.text, "Wild Leather Leggings")
    T.eq("its icon", panel.icon.texture, "icon8212")
    T.eq("one craft", panel.stepper:Get(), 1)
    T.eq("the sums", sums(window), "Vendor pays 1g 15s 85c; Reagents 99s 98c; Profit 15s 87c")
    T.eq("the button", button(window), "Add 1 to Shopping")
    T.check("the reagents", reagent(window, "Thick Leather") and reagent(window, "Thick Hide"))
    T.eq("nothing in the order", #order(env).picks, 0)
    local tip = head.sell.buttons.auction
    env.ui.fire(tip, "OnEnter")
    T.check("Auction says what it counts", env.ui.tooltip:Text():find("Potential, not sure", 1, true) ~= nil,
        env.ui.tooltip:Text())
    T.check("without the word today", not env.ui.tooltip:Text():lower():find("today", 1, true))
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
    T.check("nothing of it on Shopping", not window.profitHead.shown and not window.profitPanel.shown)
    T.eq("the list goes down to the bottom again", window.list.frame.points[2][5], 20)
    window.frame:Hide()
    env.ui.fire(window.tabs.buttons[3], "OnClick")
    before = env.tabStates
    window:Refresh()
    T.eq("not asked while hidden", env.tabStates - before, 0)
end)

T.section("choosing a recipe", function()
    local env = load()
    local window, panel = env.window, env.window.profitPanel
    choose(env, "Wild Leather Vest")
    T.eq("chosen", selected(window) .. " / " .. panel.name.text, "Wild Leather Vest / Wild Leather Vest")
    T.eq("its figures", sums(window), "Vendor pays 81s; Reagents 70s 28c; Profit 10s 72c")
    window:Render()
    T.eq("kept over a redraw", selected(window), "Wild Leather Vest")
    T.eq("judged once in all", env.judges, 1)
    -- its price rises: under Min profit it goes, and the first one of the list is chosen
    env.prices = { [8153] = Today(2000) }
    env.addon.Profit:Invalidate()
    window:Render()
    T.eq("off the list: the first one", selected(window) .. " / " .. panel.name.text, "Fixed Belt / Fixed Belt")
    -- its recipe is gone from the book
    env.prices, env.judge = {}, { LEGGINGS }
    env.addon.Profit:Invalidate()
    window:Render()
    T.eq("gone from the list: the first one", selected(window) .. " / " .. panel.name.text,
        window.list.rows[1].desc.text .. " / " .. window.list.rows[1].desc.text)
    env.judge = {}
    env.addon.Profit:Invalidate()
    window:Render()
    T.check("no recipe at all: no panel, no error", not panel.shown and window.profitHead.shown)
    T.eq("a line instead", recipeNames(window), "No recipe can be judged.")
end)

T.section("the number of crafts", function()
    local env = load()
    local window, panel = env.window, env.window.profitPanel
    local listRows, asked = window.list.rows, env.tabStates
    local box = typeNumber(env, "5")
    T.eq("5: the sums follow at once", sums(window), "Vendor pays 5g 79s 25c; Reagents 4g 99s 90c; Profit 79s 35c")
    T.eq("5: the button", button(window), "Add 5 to Shopping")
    typeNumber(env, "0")
    T.eq("0 stays in the box", box.text, "0")
    T.check("0: the figures stay", sums(window):find("^Vendor pays 5g 79s 25c") ~= nil, sums(window))
    typeNumber(env, "")
    T.eq("empty stays empty", box.text, "")
    T.eq("empty: the figures stay", button(window), "Add 5 to Shopping")
    box:type("5")
    box:type("0")
    T.eq("50", button(window) .. " / " .. box.text, "Add 50 to Shopping / 50")
    T.check("50: the sums", sums(window):find("^Vendor pays 57g 92s 50c") ~= nil, sums(window))
    T.check("still typing", box:HasFocus())
    T.check("the list is not drawn again, nothing asked or judged", window.list.rows == listRows
        and env.tabStates == asked and env.judges == 1)
    choose(env, "Wild Leather Vest")
    T.eq("the number goes with him to the next recipe", panel.stepper:Get() .. " " .. button(window),
        "50 Add 50 to Shopping")
    T.eq("in the box", box.text, "50")
    env.ui.fire(panel.stepper.plus, "OnClick")
    T.eq("[+]", button(window), "Add 51 to Shopping")
    -- half typed when another recipe is chosen
    typeNumber(env, "")
    choose(env, "Wild Leather Leggings")
    T.eq("a number half typed does not go on in the next recipe", box.text, "51")
end)

-- For the chat or the auction house's search: neither chooses nor opens a thing.
T.section("a shift-click links the item", function()
    local env = load()
    local window, panel = env.window, env.window.profitPanel
    local plainInfo = env.addon.Client.GetItemInfo
    env.addon.Client.GetItemInfo = function(client, id)
        return (plainInfo(client, id)), "link " .. id
    end
    env.ui.shift = true
    choose(env, "Wild Leather Vest")
    T.eq("a recipe: its crafted item", env.ui.linked, "link " .. recipeRow(window, "Wild Leather Vest").desc.itemId)
    T.eq("the chosen recipe stays", selected(window) .. " / " .. panel.name.text, "Wild Leather Leggings / Wild Leather Leggings")
    local thick = reagent(window, "Thick Leather")
    env.ui.linked = nil
    env.ui.fire(thick, "OnClick", "LeftButton")
    T.eq("a reagent", env.ui.linked, "link " .. thick.desc.itemId)
    env.ui.linked = nil
    env.ui.fire(thick.colButtons[3], "OnClick", "LeftButton")
    T.eq("its price", env.ui.linked, "link " .. thick.desc.itemId)
    T.check("and no price box", not (panel.list.editBox and panel.list.editBox.shown))
    env.ui.linked = nil
    env.ui.fire(panel.hover, "OnMouseUp", "LeftButton")
    T.eq("the chosen recipe's own name", env.ui.linked, "link " .. panel.data.itemId)
    press(env)
    env.ui.shift = false
    T.eq("a button is a button with shift too", order(env) and #order(env).picks or 0, 1)
    env.ui.fire(window.tabs.buttons[2], "OnClick")
    env.ui.shift = true
    local linked = {}
    for _, row in ipairs(window.list.rows) do
        if row.desc.kind == "picked" or (row.desc.kind == "cols" and row.desc.itemId) then
            env.ui.linked = nil
            env.ui.fire(row, "OnClick", "LeftButton")
            if env.ui.linked == "link " .. row.desc.itemId then linked[row.desc.kind] = true end
        end
    end
    env.ui.shift = false
    T.check("in the order: its recipes and reagents", linked.picked and linked.cols)
end)

T.section("a redraw while something is typed", function()
    local env = load()
    local window, head, panel = env.window, env.window.profitHead, env.window.profitPanel
    local box = typeNumber(env, "12")
    window:Render()
    box:type("3")
    T.eq("the number goes on", box.text .. " " .. button(window), "123 Add 123 to Shopping")
    typeNumber(env, "")
    window:Render()
    T.check("an empty number stays empty", box.text == "" and box:HasFocus())
    box:ClearFocus()

    local min = head.minBox.silver
    min:SetFocus()
    min:type("1")
    min:type("5")
    min:SetCursorPosition(1)
    window:Render()
    window:RenderTab()
    T.eq("Min profit: text and cursor stay", min.text .. "@" .. min:GetCursorPosition(), "15@1")
    T.check("and the keyboard", min:HasFocus())
    min:ClearFocus()

    env.ui.fire(reagent(window, "Thick Leather").colButtons[3], "OnClick", "LeftButton")
    local price = panel.list.editBox
    T.check("a price box", price ~= nil and price.shown and price:HasFocus())
    price:HighlightText()
    price:type("4")
    price:type("s")
    price:SetCursorPosition(1)
    window:Render()
    T.check("the price box is open after a redraw", panel.list:EditingCell() ~= nil and price:HasFocus())
    T.eq("with text and cursor", price.text .. "@" .. price:GetCursorPosition(), "4s@1")
    price:type("5")
    T.eq("typing goes on", price.text, "45s")
    typeNumber(env, "7")
    T.eq("the panel redrawn for a number keeps no lost price box", env.judges, 2)   -- (Min profit, once)
end)

T.section("Sell to and Min profit", function()
    local env = load()
    local window, head = env.window, env.window.profitHead
    env.sales = { [8212] = Today(20000) }
    env.ui.fire(head.sell.buttons.auction, "OnClick")
    T.eq("saved", env.addon.db.profile.profit.mode, "auction")
    T.eq("judged once", env.judges, 2)
    local titles = {}
    for i, column in ipairs(head.titles.columns) do titles[i] = column.text end
    T.eq("auction titles", table.concat(titles, " | "), " | Cost | AH price | If sold | If unsold")
    T.check("auction boxes", sums(window):find("^If sold ") ~= nil, sums(window))
    env.ui.fire(head.sell.buttons.vendor, "OnClick")
    T.eq("back: judged once more", env.judges, 3)

    local saved = env.addon.db.profile.profit
    local function leatherMax() return plain(reagent(window, "Thick Leather").desc.cols[4]) end
    local before = leatherMax()
    head.minBox.silver:SetFocus()
    head.minBox.silver:type("2")
    T.eq("what is written is saved, no Enter", saved.minLeave, 200)
    T.eq("not judged at every key", env.judges, 3)
    T.eq("the old max prices until then", leatherMax(), before)
    env.ui.runTimers()
    T.eq("judged when the typing rests", env.judges, 4)
    T.check("the max prices follow at once", leatherMax() ~= before, before .. " " .. leatherMax())
    T.check("the box keeps the keyboard", head.minBox.silver:HasFocus())
    head.minBox.silver:type("0")
    env.ui.runTimers()
    T.eq("20 silver", saved.minLeave .. " " .. minProfit(head), "2000 0/20/0")
    env.ui.fire(head.minBox.silver, "OnTabPressed")
    env.ui.fire(head.minBox.silver, "OnEditFocusLost")
    T.eq("leaving it judges nothing more", env.judges, 5)
    head.minBox.gold:SetFocus()
    head.minBox.gold:type("1")
    T.eq("1 gold 20 silver", saved.minLeave, 12000)
    head.minBox.gold:type("0")
    head.minBox.gold:HighlightText()
    head.minBox.gold:erase()
    head.minBox.silver:SetFocus()
    head.minBox.silver:type("0")
    T.eq("nothing is allowed", saved.minLeave, 0)
    env.ui.runTimers()
    T.eq("five keys and an erasing in a row: judged once", env.judges, 6)
end)

T.section("the add button right after a key in Min profit takes the new max prices", function()
    local env = load()
    local window = env.window
    local silver = window.profitHead.minBox.silver
    silver:SetFocus()
    silver:HighlightText()
    silver:type("5")
    env.ui.fire(window.profitPanel.button, "OnClick")
    local pick = env.addon.ProfitOrder:Find("tailoring", 10572)
    T.check("added", pick ~= nil)
    local shown = window.profitPanel.data.plan
    local function maxes(plan)
        local out = {}
        for i, node in ipairs(plan.nodes) do out[i] = tostring(node.max) end
        return table.concat(out, ",")
    end
    T.eq("with what 5 silver allows", maxes(pick.plan), maxes(shown))
    T.eq("judged for it", env.judges, 2)
    env.ui.runTimers()
    T.eq("and not again", env.judges, 2)

    silver:type("9")
    env.addon.db.profile.profit.minLeave = 100000000
    window.profitUi.sel = 10544
    window:Render()
    env.addon.db.profile.profit.minLeave = 1000
    T.check("a redraw in between ends the wait", (pcall(env.ui.runTimers)))
end)

T.section("the titles sort", function()
    local env = load()
    local window, cells = env.window, env.window.profitHead.titles.cells
    env.ui.fire(cells[2], "OnClick")
    T.eq("saved", env.addon.db.profile.profit.sort, "cost")
    T.eq("lowest cost first", window.list.rows[1].desc.text, "Fixed Belt")
    T.check("an arrow up over it, over no other", cells[2].arrow:IsShown() and cells[2].arrow.texture:find("Up%-Up") ~= nil
        and not cells[3].arrow:IsShown() and not cells[4].arrow:IsShown())
    env.ui.fire(cells[2], "OnClick")
    T.eq("again: highest cost first", window.list.rows[1].desc.text ~= "Fixed Belt" and env.addon.db.profile.profit.reversed, true)
    T.check("the arrow turns", cells[2].arrow.texture:find("Down%-Up") ~= nil)
    env.ui.fire(cells[2], "OnClick")
    T.eq("a third time: as at first", window.list.rows[1].desc.text, "Fixed Belt")
    env.ui.fire(cells[2], "OnClick")
    env.ui.fire(cells[3], "OnClick")
    T.eq("saved: sale", env.addon.db.profile.profit.sort, "sale")
    T.eq("another title starts its own way: highest first", window.list.rows[1].desc.text, "Wild Leather Leggings")
    env.ui.fire(cells[1], "OnClick")
    T.eq("the name does not sort", env.addon.db.profile.profit.sort, "sale")
    T.eq("nothing judged", env.judges, 1)
    T.eq("the chosen recipe stays", window.profitPanel.name.text, "Wild Leather Leggings")
end)

T.section("the fold of what has no price", function()
    local env = load()
    local window = env.window
    env.prices = { [9102] = PInfo("none", nil, "none") }
    env.addon.Profit:Invalidate()
    window:Render()
    local judges = env.judges
    local function fold()
        for _, row in ipairs(window.list.rows) do if row.desc.fold == "unjudged" then return row end end
    end
    local before = #window.list.rows
    env.ui.fire(fold(), "OnClick", "LeftButton")
    T.check("opened", #window.list.rows > before and window.profitUi.folds.unjudged == true)
    env.ui.fire(fold(), "OnClick", "LeftButton")
    T.eq("closed", #window.list.rows, before)
    T.eq("nothing judged", env.judges, judges)
end)

T.section("finding a recipe by its name", function()
    local env = load()
    local window, head = env.window, env.window.profitHead
    local box = head.find.frame
    local function names()
        local out = {}
        for i, row in ipairs(window.list.rows) do out[i] = W.plain(row.desc.text) end
        return table.concat(out, ", ")
    end
    local function typeIn(text) box:SetFocus() for key in text:gmatch(".") do box:type(key) end end
    local all, judges = names(), env.judges
    T.check("its hint", head.find.hint.shown and head.find.hint.text == "Find a recipe")

    -- where it stands
    for _, case in ipairs({ { 460, "auction" }, { 560, "auction" }, { 460, "vendor" } }) do
        window.frame:SetSize(case[1], 660)
        env.addon.ProfitTab:OnMode(window, case[2])
        window:Render()
        local l, t, right, b = Rect(box, window.frame)
        local costLeft = Rect(head.titles.cells[2], window.frame)
        local _, listTop = Rect(window.list.frame, window.frame)
        local _, headBottom = Rect(head.minBox, window.frame)
        T.check("over the names, " .. case[2] .. " at " .. case[1], l >= 10 and right <= costLeft and right - l >= 80
            and t >= headBottom and b <= listTop, table.concat({ l, t, right, b, costLeft, listTop }, " "))
    end
    judges = env.judges

    window.list.frame:SetVerticalScroll(30)
    typeIn("ves")
    T.eq("filters at every key", names(), "Wild Leather Vest")
    T.eq("the one found is chosen", window.profitPanel.data.name, "Wild Leather Vest")
    T.eq("the list at its top", window.list.frame:GetVerticalScroll(), 0)
    T.check("he goes on typing", box:HasFocus() and box.text == "ves")
    env.addon.Profit:Invalidate()
    window:Refresh()                                   -- (bags changed)
    T.check("... through a redraw", box:HasFocus() and box.text == "ves" and names() == "Wild Leather Vest")
    judges = env.judges
    typeIn("tz")
    T.eq("nothing found", names(), "No recipe you know has this in its name.")
    T.eq("the panel stays", window.profitPanel:IsShown() and window.profitPanel.data.name, "Wild Leather Vest")
    env.ui.fire(box, "OnEscapePressed")
    T.eq("Escape: the whole list", names(), all)
    T.eq("... and the chosen one stays", window.profitPanel.data.name, "Wild Leather Vest")

    -- one Min profit hides: to look at, not to add
    typeIn("cloak")
    T.check("found under a line", names():find("^Under your Min profit, .*Wild Leather Cloak") ~= nil, names())
    choose(env, "Wild Leather Cloak")
    local panel = window.profitPanel
    T.check("shown", panel.data.name == "Wild Leather Cloak" and not panel.button:IsEnabled()
        and (panel.data.note or ""):find("under your Min profit of 10s", 1, true) or (panel.data.note or ""):find("Loses", 1, true),
        tostring(panel.data.note))
    for _, row in ipairs(panel.data.rows) do T.eq("no max price: " .. row.text, row.cols[4], "-") end
    window:Refresh()
    T.eq("through a redraw", panel.data.name, "Wild Leather Cloak")
    env.ui.fire(head.find.clear, "OnClick")
    T.eq("cleared: the whole list", names(), all)
    T.eq("... and a recipe of it chosen", selected(window), panel.data.name)
    T.check("... not the hidden one", panel.data.name ~= "Wild Leather Cloak")

    -- added with the search on
    typeIn("vest")
    env.ui.fire(panel.button, "OnClick")
    T.eq("added", order(env).picks[1].name, "Wild Leather Vest")
    T.eq("the text stays", box.text .. " / " .. names(), "vest / Wild Leather Vest")
    T.eq("nothing judged for any of it", env.judges, judges)

    -- each profession its own
    env.playerSkill, env.playerCap = 300, 300
    window:OpenPlanning("alchemy")
    T.eq("another profession: no text", box.text, "")
    window:ClosePlanning()
end)

T.section("Min profit filters the list", function()
    local env = load()
    local window, panel, money = env.window, env.window.profitPanel, env.window.profitHead.minBox
    local saved, Tab = env.addon.db.profile.profit, env.addon.ProfitTab
    local function outline()
        local out = {}
        for i, row in ipairs(window.list.rows) do out[i] = row.desc.text end
        return table.concat(out, " | ")
    end
    local function typeMin(part, text)
        local box = money[part]
        box:SetFocus()
        box:HighlightText()
        if text == "" then box:erase() end
        for key in text:gmatch(".") do box:type(key) end
        return box
    end
    local MOST = " at today's prices. The most is 11s 99c: Wild Leather Leggings."
    -- the owner's prices, and nothing chosen yet
    env.prices = { [4304] = Today(504), [8153] = Today(187), [8171] = Today(684), [8150] = Today(290) }
    env.judge = { LEGGINGS, VEST }
    saved.minLeave = 50000
    window.profitUi.sel = nil
    env.addon.Profit:Invalidate()
    window:Render()
    T.eq("5g: a line alone", outline(), "Nothing leaves 5g" .. MOST)
    T.check("nothing drawn, nothing chosen: no panel", window.profitUi.sel == nil and not panel.shown
        and window.profitHead.shown)

    local gold = typeMin("gold", "1")
    T.eq("typed: not before it rests", outline(), "Nothing leaves 5g" .. MOST)
    env.ui.runTimers()
    T.eq("1g", outline() .. " " .. tostring(panel.shown), "Nothing leaves 1g" .. MOST .. " false")
    T.eq("the digits and the keyboard survive it", gold.text .. " " .. tostring(gold:HasFocus()), "1 true")

    typeMin("gold", "")
    typeMin("silver", "10")
    env.ui.runTimers()
    T.eq("10s: the leggings, chosen", outline() .. " / " .. selected(window) .. " / " .. panel.name.text,
        "Wild Leather Leggings / Wild Leather Leggings / Wild Leather Leggings")
    Tab:OnCount(window, 50)

    typeMin("silver", "")
    typeMin("gold", "1")
    env.ui.runTimers()
    T.check("1g again: no recipe, no panel", outline() == "Nothing leaves 1g" .. MOST and not panel.shown)
    typeMin("gold", "")
    typeMin("silver", "10")
    env.ui.runTimers()
    T.eq("back at 10s: the same recipe and number", panel.name.text .. " " .. panel.data.n, "Wild Leather Leggings 50")

    -- in the order it stays in the panel, with the max prices it was added with
    env.ui.fire(panel.button, "OnClick")
    local max = plain(reagent(window, "Thick Leather").desc.cols[4])
    typeMin("silver", "")
    typeMin("gold", "1")
    env.ui.runTimers()
    T.eq("in the order: shown, not listed", outline() .. " " .. tostring(panel.shown), "Nothing leaves 1g" .. MOST .. " true")
    T.check("its max prices stand, and cannot be taken anew", plain(reagent(window, "Thick Leather").desc.cols[4]) == max
        and panel.button.text == "In Shopping" and not panel.button:IsEnabled())
end)

T.section("a click on the button while Min profit is typed never adds another recipe", function()
    local env = load()
    local window, panel, money = env.window, env.window.profitPanel, env.window.profitHead.minBox
    local Order = env.addon.ProfitOrder
    env.addon.ProfitTab:OnRow(window, VEST)
    T.eq("fixture: the vest, with 10s 72c", panel.name.text .. " " .. button(window), "Wild Leather Vest Add 1 to Shopping")
    money.silver:SetFocus()
    money.silver:HighlightText()
    money.silver:type("1")
    money.silver:type("1")
    env.ui.fire(panel.button, "OnClick")
    T.check("11s hides the vest, another recipe is chosen", recipeRow(window, "Wild Leather Vest") == nil
        and panel.shown and panel.name.text ~= "Wild Leather Vest", recipeNames(window))
    T.eq("nothing is added", Order:Count("tailoring"), 0)
    env.ui.fire(panel.button, "OnClick")
    T.eq("a click on what is shown now adds it", Order:Get("tailoring").picks[1].id, panel.data.id)
end)

T.section("a price of his own that empties the list can be cleared", function()
    local env = load()
    local window = env.window
    env.judge = { LEGGINGS }
    env.own[4304] = Yours(90000)
    local judgement = env.addon.Profit.Judgement
    env.addon.Profit.Judgement = function(...)
        local result, head, stock, more = judgement(...)
        head.yours = { (next(env.own)) }
        head.yoursCount = #head.yours
        return result, head, stock, more
    end
    env.addon.Profit:Invalidate()
    window:Render()
    local row = window.list.rows[2]
    T.check("no recipe, and the line that clears it", not window.profitPanel.shown
        and row.desc.text == "1 price of your own counts" and row.action:IsShown())
    env.ui.fire(row.action, "OnClick", "LeftButton")
    T.eq("cleared: the recipe is back", #env.yours .. " " .. env.yours[1].itemId .. " " .. window.list.rows[1].desc.text .. " "
        .. #window.list.rows, "1 4304 Wild Leather Leggings 1")
end)

T.section("the shopping order", function()
    local env = load()
    local window, panel = env.window, env.window.profitPanel
    window.profitUi.ways = { [LEGGINGS] = { [8172] = "buy" }, [VEST] = { [8172] = "buy" } }
    env.own[8172] = Yours(900)
    env.addon.Profit:Invalidate()
    window:Render()
    env.judges = 1
    typeNumber(env, "50")
    local typing = typeNumber(env, "")
    press(env)
    local pick = order(env).picks[1]
    T.eq("added with the number that counted", pick and (pick.id .. " x" .. pick.n .. " " .. pick.mode),
        LEGGINGS .. " x50 vendor")
    T.check("with its plan", pick and pick.plan and pick.plan.id == LEGGINGS)
    T.eq("the ways shown go with it", order(env).picks[1].ways[8172], window.profitPanel.data.ways[8172])
    T.eq("and are his order's now", window.profitUi.ways[LEGGINGS], nil)
    T.eq("another recipe's stay", window.profitUi.ways[VEST][8172], "buy")
    T.eq("Shopping will show the order", window.shoppingView, "order")
    T.eq("the button", button(window), "In Shopping (off)")
    T.eq("the box shows the number", typing.text, "50")
    T.eq("the list says it", recipeRow(window, "Wild Leather Leggings").desc.suffix, "x50")
    press(env)
    T.eq("pressed again: nothing", #order(env).picks, 1)

    typeNumber(env, "30")
    T.eq("another number", button(window), "Set to 30")
    press(env)
    T.eq("set", order(env).picks[1].n .. " " .. button(window), "30 In Shopping (off)")
    T.eq("nothing judged so far", env.judges, 1)

    env.prices = { [4304] = Today(450) }
    env.addon.Profit:Invalidate()
    window:Render()
    T.eq("prices moved: new max prices are Shopping's to take", button(window), "In Shopping (off)")
    env.addon.db.profile.profit.mode = "auction"
    window:Render()
    T.eq("sold another way here", button(window), "Sell at auction")
    local tip = env.ui.tooltip
    tip.lines = {}
    env.ui.fire(panel.button, "OnEnter")
    T.check("a hint says what it is for", tip:Text():find("counts as sold to a vendor", 1, true)
        and tip.shown ~= false, tip:Text())
    local old = order(env).picks[1].plan
    press(env)
    T.check("a new plan", not env.addon.ProfitPlan.Same(old, order(env).picks[1].plan))
    T.eq("done", button(window), "In Shopping (off)")
    tip.lines = {}
    env.ui.fire(panel.button, "OnEnter")
    T.eq("no hint on another button", #tip.lines, 0)
    T.eq("the number stays", order(env).picks[1].n, 30)

    -- the number changed on the other tab
    env.addon.ProfitOrder:SetCount("tailoring", LEGGINGS, 12)
    window:Render()
    T.eq("the panel follows the order", panel.stepper.box.text .. " " .. button(window), "12 In Shopping (off)")
    choose(env, "Wild Leather Vest")
    T.eq("a recipe not in the order: the number typed last", button(window), "Add 30 to Shopping")
    choose(env, "Wild Leather Leggings")
    T.eq("one in the order: its own", button(window), "In Shopping (off)")

    -- a refusal changes nothing
    choose(env, "Wild Leather Vest")
    local add, redraws = env.addon.ProfitOrder.Add, 0
    env.addon.ProfitOrder.Add = function() return false end
    window.shoppingView = nil
    local render = window.RenderTab
    window.RenderTab = function(...) redraws = redraws + 1 return render(...) end
    press(env)
    T.check("refused: nothing", window.shoppingView == nil and redraws == 0 and button(window) == "Add 30 to Shopping")
    env.addon.ProfitOrder.Add = add
    press(env)
    T.eq("added: one redraw", redraws, 1)
end)

T.section("a recipe of the order that is finished", function()
    local env = load()
    env.prices = { [8172] = Today(990) }
    env.addon.Profit:Invalidate()
    local window, panel, O = env.window, env.window.profitPanel, env.addon.ProfitOrder
    window:Render()
    local function craft(n)
        for _ = 1, n do O:CountCraft(LEGGINGS) end
        window:Refresh()
    end
    typeNumber(env, "50")
    press(env)
    O:SetWay("tailoring", LEGGINGS, 8172, "buy")
    craft(12)
    T.eq("the number follows what is left", panel.stepper.box.text .. " " .. button(window), "38 In Shopping (off)")
    T.eq("so does the list", recipeRow(window, "Wild Leather Leggings").desc.suffix, "x38")

    local box = typeNumber(env, "10")
    craft(1)
    T.check("typed while he crafts: it stays", box:HasFocus() and box.text == "10" and button(window) == "Set to 10", button(window))
    typeNumber(env, "50")
    box:ClearFocus()
    craft(1)
    T.eq("not typing any more: it follows again", box.text .. " " .. button(window), "36 In Shopping (off)")

    craft(36)
    T.eq("finished: the number typed last", box.text .. " " .. button(window), "50 Set to 50")
    T.eq("no number in the list", recipeRow(window, "Wild Leather Leggings").desc.suffix, nil)
    T.eq("the order's way", reagent(window, "Cured Thick Hide").desc.switch.way, "buy")
    env.ui.fire(reagent(window, "Cured Thick Hide").switch.make, "OnClick", "LeftButton")
    T.eq("a switch is the order's", order(env).picks[1].ways[8172] .. " " .. tostring(window.profitUi.ways[LEGGINGS]), "make nil")
    env.addon.db.profile.profit.minLeave = 500000
    window:Render()
    T.check("shown though Min profit hides it", panel.data and panel.data.id == LEGGINGS)
    env.addon.db.profile.profit.minLeave = 1000
    window:Render()
    choose(env, "Wild Leather Vest")
    choose(env, "Wild Leather Leggings")
    T.eq("chosen again: the same", button(window), "Set to 50")
    typeNumber(env, "10")
    press(env)
    local pick = order(env).picks[1]
    T.eq("put back as left", pick.n .. " left, " .. pick.made .. " made, " .. button(window), "10 left, 50 made, In Shopping (off)")

    -- nothing typed this session
    craft(10)
    window.profitUi.last = nil
    choose(env, "Wild Leather Vest")
    choose(env, "Wild Leather Leggings")
    T.eq("no number typed: one", button(window), "Set to 1")
end)

-- The game changed the recipe since it was put into the order.
local function alterSavedPlan(env)
    local node = env.addon.CharStore:Profession("tailoring").profitOrder.picks[1].plan.nodes[1]
    node.n = node.n + 1
    env.window:Render()
end

T.section("a craft counted while the box has no other number", function()
    for _, keys in ipairs({ "", "50" }) do
        local env = load()
        local window, O = env.window, env.addon.ProfitOrder
        typeNumber(env, "50")
        press(env)
        local box = typeNumber(env, keys)
        O:CountCraft(LEGGINGS)
        window:Refresh()
        local name = keys == "" and "emptied: " or "typed again: "
        T.check(name .. "what stands in the box stays", box:HasFocus() and box.text == keys, box.text)
        T.eq(name .. "nothing to press", button(window), "In Shopping (off)")
        box:ClearFocus()
        T.eq(name .. "left: what the order has", box.text .. " " .. button(window), "49 In Shopping (off)")
    end
end)

T.section("a finished recipe that the game changed", function()
    local env = load()
    local window, O = env.window, env.addon.ProfitOrder
    typeNumber(env, "1")
    press(env)
    O:CountCraft(LEGGINGS)
    window:Refresh()
    typeNumber(env, "10")
    T.eq("fixture: finished", button(window), "Set to 10")
    alterSavedPlan(env)
    T.eq("what he can do", button(window) .. ", " .. window.profitPanel.note:GetText(),
        "In Shopping (off), recipe changed: remove it in Shopping to add it again")
    O:Remove("tailoring", LEGGINGS)
    window:Refresh()
    T.eq("removed: it can be added", button(window) .. ", " .. tostring(window.profitPanel.data.note), "Add 10 to Shopping, nil")
    press(env)
    T.eq("added again", order(env).picks[1].n, 10)
end)

T.section("a finished recipe sets no max price for another", function()
    local env = load()
    local window = env.window
    local function max() return plain(reagent(window, "Thick Leather").desc.cols[4]) end
    local alone = max()
    choose(env, "Wild Leather Vest")
    press(env)
    choose(env, "Wild Leather Leggings")
    T.check("fixture: the vest lowers it", max() ~= alone, max())
    env.addon.ProfitOrder:CountCraft(VEST)
    window:Refresh()
    T.eq("fixture: finished", env.addon.ProfitOrder:Left("tailoring"), 0)
    T.eq("as without it", max(), alone)
end)

T.section("make or buy", function()
    local env = load()
    env.prices = { [8172] = Today(990) }
    env.addon.Profit:Invalidate()
    env.window:Render()
    local window = env.window
    local judged = env.judges
    local function way() return plain(reagent(window, "Cured Thick Hide").desc.cols[2]) end
    local calls, OnWay = 0, env.addon.ProfitTab.OnWay
    env.addon.ProfitTab.OnWay = function(...) calls = calls + 1 return OnWay(...) end
    local function top() return reagent(window, "Cured Thick Hide").points[1][5] end
    local function switch()
        local row = reagent(window, "Cured Thick Hide")
        local before, at = calls, top()
        env.ui.fire(row.switch[row.desc.switch.way == "make" and "buy" or "make"], "OnClick", "LeftButton")
        T.eq("a click: one call, the row where it was", calls - before .. " " .. top(), "1 " .. at)
    end
    T.eq("made, as it is cheaper", way(), "make 2")
    switch()
    T.eq("bought", way(), "2")
    T.check("bought: no materials", reagent(window, "Thick Hide") == nil and reagent(window, "Deeprock Salt") == nil)
    T.eq("kept for the session", window.profitUi.ways[LEGGINGS][8172], "buy")
    T.eq("not in an order", #order(env).picks, 0)
    choose(env, "Wild Leather Vest")
    T.eq("another recipe keeps its own way", way(), "make 1")
    choose(env, "Wild Leather Leggings")
    window:Render()
    T.eq("over a redraw too", way(), "2")
    press(env)
    T.eq("added so", order(env).picks[1].ways[8172], "buy")
    switch()
    T.eq("in the order: the order's way", way() .. " " .. order(env).picks[1].ways[8172], "make 2 make")
    T.eq("not the session's", window.profitUi.ways[LEGGINGS], nil)
    T.eq("nothing judged", env.judges, judged)
end)

-- What the button in Shopping does.
local function update(env)
    local pick = env.addon.CharStore:Profession("tailoring").profitOrder.picks[1]
    env.addon.ProfitOrder:Update("tailoring", pick.id, env.window.profitPanel.data.plan, pick.mode)
    env.window:Render()
end

T.section("make or buy of a changed recipe in the order", function()
    local env = load()
    env.prices = { [8172] = Today(990) }
    env.addon.Profit:Invalidate()
    local window = env.window
    window:Render()
    local function way() return plain(reagent(window, "Cured Thick Hide").desc.cols[2]) end
    press(env)
    alterSavedPlan(env)
    T.eq("changed: the plan of now, nothing to press", button(window) .. ", " .. way(), "In Shopping (off), make 2")
    window.profitUi.ways[LEGGINGS] = { [8172] = "buy" }     -- left from before
    window:Render()
    T.eq("the order's way, not the session's", way(), "make 2")
    env.ui.fire(reagent(window, "Cured Thick Hide").switch.buy, "OnClick", "LeftButton")
    T.eq("switched: the order has it", way() .. " " .. tostring(order(env).picks[1].ways[8172]), "2 buy")
    T.eq("nothing of it in the session", window.profitUi.ways[LEGGINGS], nil)
    update(env)
    T.eq("updated: nothing to say", tostring(window.profitPanel.data.note), "nil")
    T.eq("the way confirmed is the way kept", way() .. " " .. tostring(order(env).picks[1].ways[8172]), "2 buy")
    T.eq("still nothing in the session", window.profitUi.ways[LEGGINGS], nil)
end)

T.section("the recipe of a made reagent in the order changed", function()
    local env = load()
    press(env)
    local part = env.addon.CharStore:Profession("tailoring").profitOrder.picks[1].plan.nodes[3].make.parts[1]
    part.n = part.n + 2
    env.window:Render()
    T.eq("maker changed: the note", env.window.profitPanel.note:GetText(), "recipe changed: update it in Shopping")
    update(env)
    T.eq("maker changed: updated", tostring(env.window.profitPanel.data.note), "nil")
end)

T.section("two recipes of the order, one makes and one buys", function()
    local env = load()
    env.prices = { [8172] = Today(990) }
    env.addon.Profit:Invalidate()
    local window = env.window
    window:Render()
    press(env)                                         -- the leggings, made
    choose(env, "Wild Leather Vest")
    env.ui.fire(reagent(window, "Cured Thick Hide").switch.buy, "OnClick", "LeftButton")
    press(env)
    local picks = order(env).picks
    T.eq("each as added", picks[1].ways[8172] .. " " .. picks[2].ways[8172], "make buy")
    env.ui.fire(reagent(window, "Cured Thick Hide").switch.make, "OnClick", "LeftButton")
    choose(env, "Wild Leather Leggings")
    env.ui.fire(reagent(window, "Cured Thick Hide").switch.buy, "OnClick", "LeftButton")
    picks = order(env).picks
    T.eq("a click changes the one shown", picks[1].ways[8172] .. " " .. picks[2].ways[8172], "buy make")
end)

T.section("a refused price's line goes with the tab", function()
    local env = load()
    local window, list = env.window, env.window.profitPanel.list
    env.ui.fire(reagent(window, "Thick Leather").colButtons[3], "OnClick")
    list.editBox:HighlightText()
    list.editBox:type("nonsense")
    env.ui.fire(list.editBox, "OnEnterPressed")
    T.check("fixture: refused", window.profitUi.priceError ~= nil)
    window:SelectTab("shopping")
    window:SelectTab("profit")
    T.eq("left and come back: gone", window.profitUi.priceError, nil)
    T.check("... from the list too", reagent(window, "Thick Leather") == list.rows[1])
end)

-- `count` more recipes that leave a lot, named "Belt 1", "Belt 2", ...: of two reagents, one
-- of them from the auction house; added to `judge`, which is judged from now on.
local function belts(env, count, judge)
    for i = 1, count do
        local id = 9500 + i
        RECIPES[id] = Rec(id, "Belt " .. i, 9700 + i, { { 9101, 1 }, { 9102, 1 } })
        SELL[9700 + i] = 30000 + i
        judge[#judge + 1] = id
    end
    env.judge = judge
    env.addon.Profit:Invalidate()
    env.window:Render()
end

T.section("the clicked recipe stays in view", function()
    local env = load()
    local window = env.window
    env.addon.db.profile.profit.minLeave = 0
    window.frame:SetSize(460, 660)
    belts(env, 20, {})
    local frame = window.list.frame
    -- the chosen row within the list, in pixels from the list's top
    local function place()
        for _, row in ipairs(window.list.rows) do
            if row.desc.selected then
                local top = -row.points[1][5] - frame:GetVerticalScroll()
                return top, top + row.height
            end
        end
    end
    frame:SetVerticalScroll(0)
    local cut
    for _, row in ipairs(window.list.rows) do
        local top = -row.points[1][5]
        if top < frame.height and top + row.height > frame.height then cut = row end
    end
    T.check("fixture: a row half in view at the end", cut ~= nil)
    env.ui.fire(cut, "OnClick", "LeftButton")
    local top, bottom = place()
    T.eq("scrolled just so far that it shows", bottom, frame.height)
    T.check("whole", top >= 0)
    T.check("the scroll bar goes that far", frame.ScrollBar.max >= frame:GetVerticalScroll())
    frame:SetVerticalScroll(3)
    window:Render()
    T.eq("a redraw does not move the list", frame:GetVerticalScroll(), 3)
    local at = frame:GetVerticalScrollRange()
    frame:SetVerticalScroll(at)
    env.ui.fire(window.list.rows[#window.list.rows], "OnClick", "LeftButton")
    T.eq("a recipe in view: no scroll", frame:GetVerticalScroll(), at)
    env.addon.ProfitTab:OnRow(window, window.list.rows[1].desc.recipeId)   -- above the visible part
    T.eq("above: up to its top", (place()), 0)
end)

T.section("a price of your own", function()
    local env = load()
    local window, panel = env.window, env.window.profitPanel
    local function open(name) env.ui.fire(reagent(window, name).colButtons[3], "OnClick", "LeftButton") end
    open("Thick Leather")
    T.eq("the box holds the price", plain(panel.list.editBox.text), "4s 99c")
    enter(env.ui, panel.list.editBox, "4s 50c")
    T.eq("set once", #env.yours .. " " .. env.yours[1].itemId .. " " .. env.yours[1].copper, "1 4304 450")
    T.eq("judged once", env.judges, 2)
    T.eq("shown", plain(reagent(window, "Thick Leather").desc.cols[3]), "4s 50c")
    T.check("as his own", (reagent(window, "Thick Leather").desc.colSubs[3] or ""):find("yours", 1, true) ~= nil)
    T.eq("no box left", panel.list:EditingCell(), nil)

    open("Thick Leather")
    enter(env.ui, panel.list.editBox, "0")
    T.eq("0 refused: not judged", env.judges, 2)
    local _, at = reagent(window, "Thick Leather")
    local line = panel.list.rows[at + 1].desc
    T.eq("a red line under the item", line.kind .. " " .. line.text, "line a price must be more than 0c")
    local function refused()
        for _, row in ipairs(panel.list.rows) do if row.desc.kind == "line" then return true end end
        return false
    end
    window:Render()
    env.addon.Profit:Invalidate()
    window:RenderTab()
    T.check("it stays over redraws", refused())
    -- any click or edit in the tab takes it away
    local ProfitTab = env.addon.ProfitTab
    local acts = {
        { "a title", function() ProfitTab:OnSort(window, "cost") end },
        { "a fold", function() ProfitTab:OnFold(window, "cheaper") end },
        { "the number", function() typeNumber(env, "7") end },
        { "Sell to", function() ProfitTab:OnMode(window, "vendor") end },
        { "Min profit", function()
            window.profitHead.minBox.copper:SetFocus()
            window.profitHead.minBox.copper:type("5")
            window.profitHead.minBox.copper:ClearFocus()
            env.ui.runTimers()
        end },
        { "the chosen recipe", function() choose(env, "Wild Leather Leggings") end },
        { "the button", function() press(env) end },
        { "another price", function() open("Wildvine") end },
    }
    for _, act in ipairs(acts) do
        open("Thick Leather")
        enter(env.ui, panel.list.editBox, "0")
        T.check("refused again, before " .. act[1], refused())
        act[2]()
        T.check("gone with " .. act[1], not refused())
    end
    T.eq("the box is over the price clicked", panel.list.rows[(panel.list:EditingCell())].desc.text, "Wildvine")
    env.judges = 3
    open("Thick Leather")
    enter(env.ui, panel.list.editBox, "")
    T.eq("empty clears it", tostring(env.yours[2].copper) .. " " .. plain(reagent(window, "Thick Leather").desc.cols[3]),
        "nil 4s 99c")

    -- an item nobody sells: the box starts empty
    env.prices = { [9102] = PInfo("none", nil, "none") }
    env.addon.db.profile.profit.minLeave = 100
    env.addon.Profit:Invalidate()
    window:Render()
    env.addon.ProfitTab:OnRow(window, 9001)
    open("Auction Dye")
    T.eq("no price: an empty box", panel.list.editBox.text, "")
    enter(env.ui, panel.list.editBox, "50c")
    T.eq("and it counts", plain(reagent(window, "Auction Dye").desc.cols[3]), "50c")
end)

T.section("prices as the window reads them", function()
    local env = load()
    env.prices = { [8153] = Today(33, 2), }
    env.addon.Profit:Invalidate()
    env.window:Render()
    local vine, day = reagent(env.window, "Wildvine").desc, env.addon.ProfitView.DayText(NOW, 2)
    T.eq("an older day under the price", plain(vine.cols[3]) .. " " .. vine.colSubs[3]:gsub("|c%x%x%x%x%x%x%x%x", "")
        :gsub("|r", ""), "33c " .. day)
    T.check("the note names it", env.window.profitPanel.note.shown
        and env.window.profitPanel.note.text:find("price of ", 1, true) == 1, env.window.profitPanel.note.text)
end)

T.section("no house key: no price to type", function()
    local env = load({ house = false })
    local cell = reagent(env.window, "Thick Leather").desc.colButtons[3]
    T.check("the cell does nothing", not (cell and cell.onClick))
end)

T.section("each profession keeps its own", function()
    local env = load()
    local window = env.window
    choose(env, "Wild Leather Vest")
    typeNumber(env, "5")
    env.ui.fire(reagent(window, "Thick Leather").colButtons[3], "OnClick", "LeftButton")
    local function switch(key)
        env.line = key
        window:Update(W.path({ professionKey = key, profession = key, steps = {}, gaps = {}, totalCost = 0,
            nothingLeft = true, actualSkill = 300, currentSkill = 300 }))
    end
    switch("alchemy")
    T.eq("another: its first recipe", window.profitPanel.name.text, "Wild Leather Leggings")
    T.eq("and one craft", window.profitPanel.stepper:Get(), 1)
    T.eq("its box", window.profitPanel.stepper.box.text, "1")
    T.eq("no price box", window.profitPanel.list:EditingCell(), nil)
    switch("tailoring")
    T.eq("back: the one chosen, with its number", window.profitPanel.name.text .. " " .. window.profitPanel.stepper:Get(),
        "Wild Leather Vest 5")
    T.eq("the price box is not opened again", window.profitPanel.list:EditingCell(), nil)
    T.check("two states", window.profitUis.alchemy ~= nil and window.profitUis.tailoring == window.profitUi)
end)

T.section("the status line on the Profit tab and on the others", function()
    local env = load()
    local window = env.window
    T.check("hidden on Profit", not window.status.shown)
    env.ui.fire(window.tabs.buttons[2], "OnClick")
    T.check("shown on Shopping", window.status.shown)
    env.ui.fire(window.tabs.buttons[3], "OnClick")
    T.check("hidden again", not window.status.shown and window.profitPanel.shown)
end)

T.section("no profession: nothing of an old judgement stays", function()
    local env = load()
    env.line = nil
    env.window.ProfitProfession = function() return nil end
    env.window.tab = "profit"
    local rows = env.window:ProfitRows()
    env.window:Layout()
    T.eq("no rows", #rows, 0)
    T.check("no state, nothing shown", env.window.profitState == nil and not env.window.profitHead.shown
        and not env.window.profitPanel.shown)
end)

T.section("states without a list", function()
    local env = load()
    local window = env.window
    local function only(text)
        T.eq("one line: " .. text, recipeNames(window), text)
        T.check("no titles, no controls, no panel", not window.profitHead.shown and not window.profitPanel.shown)
    end
    env.requirement = "noAddon"
    env.addon.Profit:Invalidate()
    window:Render()
    only(env.addon.GuideText.RequirementNotice("noAddon"))
    T.eq("a click on nothing does nothing", pcall(env.addon.ProfitTab.OnButton, env.addon.ProfitTab, window), true)
    env.requirement = nil
    env.addon.Profit.Judgement = function() error("boom", 0) end
    env.addon.Profit:Invalidate()
    window:Render()
    only("The profit list could not be worked out: boom. Run /lp diag profit and paste what it shows.")
end)

T.section("combat hides it with the window", function()
    local env = load()
    local window = env.window
    env.ui.event("PLAYER_REGEN_DISABLED")
    T.check("hidden in combat", not window.profitHead:IsVisible() and not window.profitPanel:IsVisible())
    env.ui.event("PLAYER_REGEN_ENABLED")
    T.check("back", window.profitHead:IsVisible() and window.profitPanel:IsVisible())
end)

T.section("Classic: nothing of it", function()
    local env = load({ family = "classic" })
    T.eq("Classic: no Profit tab", env.window.tab, "path")
    T.check("Classic: nothing built", env.window.profitHead == nil and env.window.profitPanel == nil)
    T.eq("Classic: nothing judged", env.judges, 0)
end)

-- Where things are --------------------------------------------------------------------

local function Whole(fs) return fs.width == nil or fs.width >= fs:GetUnboundedStringWidth() end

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

local function CheckLayout(name, window)
    local frame, head, panel = window.frame, window.profitHead, window.profitPanel
    local bad = {}
    local function Apart(parts, l, t, r, b)
        local rects = {}
        for i, part in ipairs(parts) do
            local x1, y1, x2, y2 = Rect(part[2], frame)
            rects[i] = { x1, y1, x2, y2 }
            if x1 < l or y1 < t or x2 > r or y2 > b then
                bad[#bad + 1] = string.format("%s outside (%d,%d,%d,%d)", part[1], x1, y1, x2, y2)
            end
            for j = 1, i - 1 do
                local o = rects[j]
                if x1 < o[3] and o[1] < x2 and y1 < o[4] and o[2] < y2 then
                    bad[#bad + 1] = part[1] .. " over " .. parts[j][1]
                end
            end
        end
    end
    local blocks = { { "sell", head.sell.frame }, { "min label", head.minLabel }, { "min box", head.minBox },
        { "unlearned", head.unlearned }, { "titles", head.titles }, { "list box", window.listBox }, { "panel", panel } }
    if head.hidden.shown then blocks[#blocks + 1] = { "show hidden", head.hidden } end
    if head.sellLabel.shown then blocks[#blocks + 1] = { "sell label", head.sellLabel } end
    if head.perCraft.shown then blocks[#blocks + 1] = { "per craft", head.perCraft } end
    Apart(blocks, 0, 24, frame.width, frame.height)
    local out = panel.outcomes.frame.shown
    local parts = { { "icon", panel.icon }, { "name", panel.name }, { "craft", panel.craftLabel },
        { "stepper", panel.stepper }, { "reagent titles", panel.titles }, { "reagents", panel.list.frame },
        { "button", panel.button }, { "hide", panel.hide } }
    if panel.note.shown then parts[#parts + 1] = { "note", panel.note } end
    if out then
        parts[#parts + 1] = { "outcome titles", panel.outcomeTitles }
        parts[#parts + 1] = { "outcomes", panel.outcomes.frame }
    end
    if panel.learn.frame.shown then parts[#parts + 1] = { "how to get it", panel.learn.frame } end
    for i, box in ipairs(panel.sums.boxes) do parts[#parts + 1] = { "box " .. i, box.frame } end
    Apart(parts, Rect(panel, frame))
    -- the resize grip's corner
    local _, _, right, bottom = Rect(panel, frame)
    if right > frame.width - 20 and bottom > frame.height - 20 then bad[#bad + 1] = "panel over the grip" end
    local _, top, _, low = Rect(window.list.frame, frame)
    if low - top < math.min(110, window.list.content.height) then bad[#bad + 1] = "only " .. (low - top) .. " of list" end
    for _, list in ipairs({ window.list, panel.list, out and panel.outcomes or nil }) do
        for _, row in ipairs(list.rows) do
            if (row.desc.kind == "entry" or row.desc.kind == "cols") and NameCut(row, frame) then
                bad[#bad + 1] = "name cut: " .. row.text.text
            end
        end
    end
    -- the first column's line keeps off the search box
    local _, _, findEnd = Rect(head.find.frame, frame)
    local line = head.titles.columnLines[2]
    if line.shown and Rect(line, frame) < findEnd then bad[#bad + 1] = "a line through the search box" end
    -- no figure cut
    local function Figures(texts, what)
        for i, fs in ipairs(texts) do
            if fs.shown ~= false and not Whole(fs) then bad[#bad + 1] = what .. " " .. i .. " cut: " .. fs.text end
        end
    end
    for _, row in ipairs(window.list.rows) do if row.desc.kind == "entry" then Figures(row.cells, "cell") end end
    for _, list in ipairs({ panel.list, panel.outcomes }) do
        for _, row in ipairs(list.rows) do if row.desc.kind == "cols" then Figures(row.cols, "figure") end end
    end
    for _, box in ipairs(panel.sums.boxes) do
        Figures({ box.amount }, "sum")
        for _, note in ipairs(box.notes) do Figures({ note.amount }, "note") end
    end
    for _, titles in ipairs({ head.titles, panel.titles, out and panel.outcomeTitles or nil }) do
        for i, column in ipairs(titles.columns) do
            local cell = titles.cells[i]
            if cell.text:GetUnboundedStringWidth() > cell.width then bad[#bad + 1] = "title cut: " .. column.text end
        end
    end
    T.eq(name, table.concat(bad, "; "), "")
end

-- Is every title right over its column?
local function CheckColumns(name, window)
    local frame, wrong = window.frame, {}
    -- (texts: a value in a box, and the plain ones of its column, stand 8 left of the column's end.)
    local function Compare(titles, row, texts, spansFrom, boxed)
        for i = 2, #titles.columns do
            local _, _, titleRight = Rect(titles.cells[i], frame)
            local _, _, right = Rect(texts[i - 1], frame)
            if boxed and boxed[i - 1] then right = right + 8 end
            -- (a ticked number stands left of its tick)
            if titleRight ~= right and not (spansFrom and spansFrom[i - 1]) then
                wrong[#wrong + 1] = titles.columns[i].text .. " " .. titleRight .. "/" .. right
            end
        end
    end
    Compare(window.profitHead.titles, window.list.rows[1], window.list.rows[1].cells)
    for _, row in ipairs(window.profitPanel.list.rows) do
        if row.desc.kind == "cols" then
            Compare(window.profitPanel.titles, row, row.cols, row.desc.colChecks,
                window.profitPanel.list.boxedColumns.order)
        end
    end
    for _, row in ipairs(window.profitPanel.outcomes.rows) do
        if row.desc.kind == "cols" then
            Compare(window.profitPanel.outcomeTitles, row, row.cols, nil, window.profitPanel.outcomes.boxedColumns.item)
        end
    end
    T.eq(name, table.concat(wrong, "; "), "")
end

T.section("the smallest window, every combination", function()
    local env = load()
    env.prices = { [8172] = Today(990) }
    env.addon.Profit:Invalidate()
    local window = env.window
    window.frame:SetSize(460, 660)
    window:Render()
    for _, id in ipairs({ LEGGINGS, COAT }) do
        for _, n in ipairs({ 1, 9999 }) do
            env.addon.ProfitTab:OnRow(window, id)
            env.addon.ProfitTab:OnCount(window, n)
            for _, note in ipairs({ false, "price of Cured Thick Hide is from 21 Dec" }) do
                window.profitPanel.data.note = note or nil
                window.profitPanel.note:SetText(note or "")
                env.addon.ProfitTab:PlaceUnder(window)
                local name = string.format("recipe %d, %d crafts, %s", id, n, note and "a note" or "no note")
                CheckLayout(name, window)
                CheckColumns(name .. ": the titles over the columns", window)
            end
        end
    end
    T.check("nine reagents: the panel's list scrolls", window.profitPanel.list.content.height
        >= window.profitPanel.list.frame.height)
    T.check("names give way to figures", window.profitPanel.name.width > 0)
    env.addon.db.profile.profit.mode = "auction"
    env.sales = { [8212] = Today(20000), [9203] = Today(1234567) }
    window:Render()
    CheckLayout("at auction, 9999 crafts", window)
    CheckColumns("at auction: the titles over the columns", window)
    window.frame:SetSize(640, 900)
    window:Render()
    CheckLayout("the largest window", window)
end)

-- The panel's standard size counts on these two; both are drawn by other files.
T.section("the sums and the titles are no taller than the room kept for them", function()
    local env = load()
    env.prices = { [8172] = Today(990) }
    env.sales = { [8212] = Today(20000), [9203] = Today(1234567) }
    local window, tab = env.window, env.addon.ProfitTab
    local panel, tallest, notes = window.profitPanel, {}, {}
    env.gear = { [8212] = { quality = 2, level = 52, class = 4 }, [9203] = { quality = 3, level = 60, class = 4 } }
    for id, price in pairs({ [11176] = 4000, [16202] = 4000, [14343] = 20000, [14344] = 150000 }) do
        env.prices[id] = Today(price)
    end
    for _, mode in ipairs({ "vendor", "auction", "disenchant" }) do
        env.addon.db.profile.profit.mode = mode
        if mode == "disenchant" then env.sales[8212] = Today(987654321098) end   -- a long line on what it leaves sold
        env.addon.Profit:Invalidate()
        for _, size in ipairs({ { 460, 660 }, { 640, 900 } }) do
            window.frame:SetSize(size[1], size[2])
            window:Render()
            for _, id in ipairs({ LEGGINGS, COAT }) do
                tab:OnRow(window, id)
                for _, n in ipairs({ 1, 9999 }) do
                    tab:OnCount(window, n)
                    for _, box in ipairs(panel.sums.boxes) do
                        tallest[mode] = math.max(tallest[mode] or 0, box.frame.height)
                        for _, note in ipairs(box.notes) do
                            if note.label.shown then notes[plain(note.label.text)] = true end
                        end
                    end
                    T.check("titles: " .. mode .. " " .. id .. " x" .. n, panel.titles.height <= tab.TITLES_HEIGHT,
                        panel.titles.height)
                end
            end
        end
    end
    T.check("every small line was there", notes["to buy"] and notes["at max prices"] and notes["unsold"]
        and notes["if sold"] and notes["on average"])
    T.eq("the sums at their tallest", math.max(tallest.vendor, tallest.auction), tab.SUMS_HEIGHT)
    T.eq("... with two notes under the profit", tallest.disenchant, tab.SUMS_HEIGHT_DISENCHANT)
end)

T.section("the small sums explain themselves", function()
    local env = load()
    local boxes, tip = env.window.profitPanel.sums.boxes, env.ui.tooltip
    env.ui.fire(boxes[2].notes[1].hover, "OnEnter")
    T.eq("to buy", plain(boxes[2].notes[1].label.text) .. ": " .. tip:Text(),
        "to buy: What the reagents you do not have yet cost at the prices shown.")
    local beside
    for _, point in ipairs(tip.points) do beside = beside or point[1] == "LEFT" and point[2] == env.window.frame end
    T.check("beside the window", beside)
    env.ui.fire(boxes[2].notes[1].hover, "OnLeave")
    T.eq("the profit in a plain box, its amount large", boxes[3].frame.style .. " " .. boxes[3].amount.font,
        boxes[1].frame.style .. " GameFontNormalLarge")
end)

T.section("the planning view", function()
    local env = load()
    env.playerSkill, env.playerCap = 300, 300
    env.window:OpenPlanning("tailoring")
    T.eq("Profit there too", env.window.tab, "profit")
    env.window.frame:SetSize(460, 660)
    env.window:Render()
    CheckLayout("under the profession's dropdown", env.window)
    local _, row = Rect(env.window.planRow, env.window.frame)
    local _, _, _, controls = Rect(env.window.profitHead.sell.frame, env.window.frame)
    T.check("the controls over it", controls <= row, controls .. " " .. row)
    env.addon.ProfitTab:OnRow(env.window, COAT)
    env.addon.ProfitTab:OnCount(env.window, 9999)
    local note = "price of Cured Thick Hide is from 21 Dec"
    env.window.profitPanel.data.note = note
    env.window.profitPanel.note:SetText(note)
    env.addon.ProfitTab:PlaceUnder(env.window)
    CheckLayout("nine reagents, 9999 crafts and a note", env.window)
    CheckColumns("nine reagents: the titles over the columns", env.window)
end)

T.section("kept open after the profession window: the same recipe, number and way", function()
    local env = load()
    local window = env.window
    env.playerSkill, env.playerCap = 300, 300
    env.addon.db.profile.stayOpen = true
    env.addon.ProfitTab:OnRow(window, LEGGINGS)
    env.addon.ProfitTab:OnCount(window, 50)
    local button = window.profitPanel.button.text
    env.open, env.line = false, nil
    window:OnProfessionClosed()
    T.check("shown on Profit", window.frame.shown and window.tab == "profit")
    T.eq("the recipe chosen", window.profitPanel.data.id, LEGGINGS)
    T.eq("fifty", window.profitPanel.data.n, 50)
    T.eq("its button", window.profitPanel.button.text, button)
    env.addon.ProfitTab:OnButton(window)
    T.eq("a recipe can still be added", env.addon.ProfitOrder:Count("tailoring"), 1)
end)

-- The height of the list, and the panel under it ----------------------------------------

-- top, bottom, height of a region in the window
local function Span(window, region)
    local _, top, _, bottom = Rect(region, window.frame)
    return top, bottom, bottom - top
end
local function listHeight(window) return (select(3, Span(window, window.list.frame))) end
local function panelTop(window) return (Span(window, window.profitPanel)) end
local function gapUnderList(window) return panelTop(window) - select(2, Span(window, window.listBox)) end
-- In a window 460 wide and 660 high: a panel with its note and six reagents fits under it. (The
-- controls take a second line of 24 there.)
local CAP = 190

local function small(judge, minLeave)
    local env = load()
    env.prices = { [8172] = Today(990), [8153] = Today(33, 1) }   -- a day old: the leggings have a note
    env.addon.db.profile.profit.minLeave = minLeave or 0
    env.window.frame:SetSize(460, 660)
    env.judge = judge
    env.addon.Profit:Invalidate()
    env.window:Render()
    return env, env.window
end

-- The leggings, the vest and, closed, the fold of a cloak without a price.
local function withFold()
    local env, window = small({ LEGGINGS, VEST, 9001 }, 0)
    env.prices[9102] = PInfo("none", nil, "none")
    env.addon.Profit:Invalidate()
    window:Render()
    return env, window
end

T.section("the list is as tall as its rows, the panel right under it", function()
    local env, window = withFold()
    local content = window.list.content
    T.eq("fixture: the leggings, the vest, a fold", #window.list.rows, 3)
    T.eq("as tall as its rows", listHeight(window), content.height)
    T.check("which is under five rows", content.height < 5 * 22 + 8)
    T.eq("the panel right under its box", gapUnderList(window), 4)
    T.check("nothing scrolls, no bar", window.list.frame:GetVerticalScrollRange() == 0
        and not window.list.frame.ScrollBar.shown)
    CheckLayout("three rows", window)

    env.judge = { LEGGINGS, VEST }
    env.addon.Profit:Invalidate()
    window:Render()
    T.eq("fixture: two rows", #window.list.rows, 2)
    T.eq("two rows are two rows high", listHeight(window), 2 * 22 + 8)
    T.eq("the panel follows", gapUnderList(window), 4)

    -- a name on two lines counts as drawn
    window.frame:SetSize(520, 660)
    env.judge = { LEGGINGS, COAT }
    env.prices[9102] = Today(1)
    SELL[9203] = 40000
    env.addon.Profit:Invalidate()
    window:Render()
    for _, row in ipairs(window.list.rows) do row.text.stringHeight = 24 end
    window:Render()
    SELL[9203] = 11500
    T.eq("a wrapped name: 30 and 22", listHeight(window), 30 + 22 + 8)
    T.eq("the panel under it", gapUnderList(window), 4)
end)

T.section("no recipe to choose: the list alone, as tall as its rows", function()
    local env = load()
    local window = env.window
    window.frame:SetSize(460, 660)
    env.judge = { LEGGINGS, VEST }
    env.addon.db.profile.profit.minLeave = 50000
    window.profitUi.sel = nil
    env.addon.Profit:Invalidate()
    window:Render()
    T.check("fixture: lines only, no panel", window.profitUi.sel == nil and not window.profitPanel.shown)
    T.eq("as tall as its rows", listHeight(window), window.list.content.height)
    T.check("not down to the bottom", listHeight(window) < CAP)
end)

T.section("a long list ends where a panel of the usual size fits", function()
    local env, window = small({ LEGGINGS }, 0)
    local panel, Tab = window.profitPanel, env.addon.ProfitTab
    belts(env, 29, { LEGGINGS })
    T.eq("fixture: thirty rows", #window.list.rows, 30)
    Tab:OnRow(window, LEGGINGS)
    T.check("fixture: five reagent rows and a note", #panel.list.rows == 5 and panel.note.shown,
        #panel.list.rows .. " " .. tostring(panel.note.text))
    T.eq("the list's height", listHeight(window), CAP)
    T.check("it scrolls", window.list.frame:GetVerticalScrollRange() > 0 and window.list.frame.ScrollBar.shown)
    local top = panelTop(window)
    T.eq("the panel under it", gapUnderList(window), 4)
    CheckLayout("thirty rows", window)

    Tab:OnRow(window, 9501)
    T.check("fixture: two reagent rows, no note", #panel.list.rows == 2 and not panel.note.shown)
    T.eq("a small recipe: the same height", listHeight(window), CAP)
    T.eq("the panel's top has not moved", panelTop(window), top)
    T.eq("only as high as it needs: its last part", select(2, Span(window, panel)),
        select(2, Span(window, panel.list.frame)) + 28 + 4)
    T.check("room is left at the bottom", select(2, Span(window, panel)) < 640 - 3 * 22)

    -- six reagent rows and a note are what fits
    RECIPES[9450] = Rec(9450, "Six Reagents", 9650, { { 8153, 2 }, { 9101, 1 }, { 9102, 1 }, { 9103, 3 },
        { 9104, 3 }, { 9105, 3 } })
    SELL[9650] = 40000
    env.judge[#env.judge + 1] = 9450
    env.addon.Profit:Invalidate()
    window:Render()
    Tab:OnRow(window, 9450)
    T.check("fixture: six reagent rows and a note", #panel.list.rows == 6 and panel.note.shown)
    T.eq("fixture: one with an old price's day under it", panel.list.content.height, 6 * 22 + 12 + 8)
    T.eq("that day is all that does not fit", panel.list.frame.height, 6 * 22 + 8)
    T.eq("the panel ends at the window's end", select(2, Span(window, panel)), 640)
    env.prices[8153] = Today(33)
    env.addon.Profit:Invalidate()
    window:Render()
    T.eq("six plain rows fit", panel.list.frame.height, panel.list.content.height)
    T.check("without a bar", not panel.list.frame.ScrollBar.shown)

    -- nine and the materials of one: what does not fit scrolls
    env.judge[#env.judge + 1] = COAT
    env.addon.db.profile.profit.minLeave = 0
    env.addon.Profit:Invalidate()
    window:Render()
    Tab:OnRow(window, COAT)
    T.eq("nine reagents: the panel's top", panelTop(window), top)
    T.eq("its bottom stays off the window's edge", select(2, Span(window, panel)), 640)
    T.check("its list scrolls", panel.list.frame.height < panel.list.content.height
        and panel.list.frame.ScrollBar.shown)
    CheckLayout("nine reagents under thirty rows", window)
    Tab:OnRow(window, 9501)
    T.check("a short table after it: no bar", not panel.list.frame.ScrollBar.shown)
end)

T.section("what does not move the panel", function()
    local env, window = withFold()
    local panel, Tab, ui = window.profitPanel, env.addon.ProfitTab, env.ui
    local function hideTop() return (Span(window, (reagent(window, "Cured Thick Hide")))) end
    local top, height, row = panelTop(window), listHeight(window), hideTop()
    choose(env, "Wild Leather Vest")
    T.eq("a click on a recipe", panelTop(window), top)
    choose(env, "Wild Leather Leggings")
    T.eq("and back", panelTop(window), top)

    local rows, asked = window.list.rows, env.tabStates
    Tab:OnCount(window, 50)
    T.eq("fifty crafts", panelTop(window), top)
    T.eq("... the reagents neither", hideTop(), row)
    local way = window.profitPanel.data.ways[8172] == "buy" and "make" or "buy"
    Tab:OnWay(window, 8172, way)
    T.eq("the other way", panelTop(window), top)
    T.eq("... the row with the switch", hideTop(), row)
    Tab:OnWay(window, 8172, way == "buy" and "make" or "buy")
    T.eq("and back again", panelTop(window), top)
    T.eq("... the row with the switch, back", hideTop(), row)
    T.eq("the list as tall as before", listHeight(window), height)
    T.check("and not drawn again, nothing asked", window.list.rows == rows and env.tabStates == asked)

    -- the note comes and goes: its line is always kept (the note alone, by hand: with the
    -- old price that brings it goes the day under that price)
    T.check("fixture: a note", panel.note.shown)
    panel.data.note = nil
    Tab:PlaceUnder(window)
    T.check("fixture: no note any more", not panel.note.shown)
    T.eq("a note that goes", panelTop(window) .. " " .. hideTop(), top .. " " .. row)
end)

T.section("the switch stays under the mouse where a name has no room beside its figures", function()
    local LONG = 9460
    local env, window = small({ LEGGINGS, VEST }, 0)
    local panel, Tab, ui = window.profitPanel, env.addon.ProfitTab, env.ui
    -- made, "make 40" and the 16000000 of its material widen Buy
    RECIPES[LONG] = Rec(LONG, "Weavers' Coat", 9661, { { 9660, 40 } })
    env.prices[9660], SELL[9661] = Today(900), 90000000
    env.judge[#env.judge + 1] = LONG
    env.addon.Profit:Invalidate()
    window:Render()
    Tab:OnRow(window, LONG)
    local function row() return panel.list.rows[1] end
    local function widths() return table.concat(panel.list.columnWidths.order, ",") end
    local function left() return (Rect(row().switch.buy, window.frame)) end
    local function click(part) ui.fire(row().switch[part], "OnClick", "LeftButton") end
    if row().desc.switch.way == "buy" then click("make") end
    T.eq("fixture: made, with a material", #panel.list.rows, 2)
    T.check("fixture: the name stands above them, whole", row().nameAbove and Whole(row().text), row().text.text)
    local at, wide = left(), widths()
    click("buy")
    T.eq("fixture: bought", #panel.list.rows, 1)
    T.eq("Buy: the switch where it was", left() .. " " .. widths(), at .. " " .. wide)
    window:Render()
    T.eq("over a redraw", left(), at)
    click("make")
    T.eq("Make: where it was", left(), at)
    click("buy")
    Tab:OnRow(window, VEST)
    Tab:OnRow(window, LONG)
    T.eq("fixture: still bought", row().desc.switch.way, "buy")
    T.check("another recipe: the columns shrink again", widths() ~= wide, widths())
end)

T.section("a switch in a table scrolled to its end", function()
    local env, window = small({ LEGGINGS }, 0)
    local panel, Tab, ui = window.profitPanel, env.addon.ProfitTab, env.ui
    local LAST = 9470
    -- ten reagents, the last one made
    RECIPES[LAST] = Rec(LAST, "Ten Reagents", 9670, { { 4304, 1 }, { 8153, 1 }, { 9101, 1 }, { 9102, 1 }, { 9103, 1 },
        { 9104, 1 }, { 9105, 1 }, { 9106, 1 }, { 8171, 1 }, { 8172, 1 } })
    env.prices[8172], SELL[9670] = Today(2000), 90000
    belts(env, 29, { LEGGINGS, LAST })
    Tab:OnRow(window, LAST)
    local frame = panel.list.frame
    local function hide() return (reagent(window, "Cured Thick Hide")) end
    local function y() return (Span(window, hide())) - frame:GetVerticalScroll() end
    local function click(part) ui.fire(hide().switch[part], "OnClick", "LeftButton") end
    T.eq("fixture: made", hide().desc.switch.way, "make")
    frame:SetVerticalScroll(frame:GetVerticalScrollRange())
    T.check("fixture: it scrolls", frame:GetVerticalScroll() > 0)
    local at, scroll = y(), frame:GetVerticalScroll()
    click("buy")
    T.eq("Buy: the row under the mouse", y(), at)
    T.check("... within what scrolls", frame:GetVerticalScrollRange() >= scroll)
    window:Render()
    T.eq("over a redraw", y(), at)
    click("make")
    T.eq("Make: the same", y(), at)
    click("buy")
    Tab:OnRow(window, LEGGINGS)
    T.eq("another recipe: from its top", frame:GetVerticalScroll(), 0)
    local rows = panel.list.rows
    T.eq("... with no room kept", panel.list.content.height, -rows[#rows].points[1][5] + rows[#rows].height + 8)
end)

T.section("a price box over a switch", function()
    local env, window = small({ LEGGINGS }, 0)
    local panel, ui, set = window.profitPanel, env.ui, #env.yours
    local function click(part) ui.fire(reagent(window, "Cured Thick Hide").switch[part], "OnClick", "LeftButton") end
    local function open(name)
        ui.fire(reagent(window, name).colButtons[3], "OnClick", "LeftButton")
        return panel.list.editBox
    end
    if reagent(window, "Cured Thick Hide").desc.switch.way == "buy" then click("make") end
    local box = open("Thick Leather")
    local row = reagent(window, "Thick Leather")
    T.eq("over the box drawn", box.width .. "@" .. -box.points[1][4],
        row.cellSpans[3].box.width .. "@" .. row.cellSpans[3].box.right)
    box:SetText("3s 7")
    window:RenderTab()
    T.eq("half typed, over a bag's redraw", panel.list:EditingCell() and panel.list.editBox.text, "3s 7")
    click("buy")
    T.eq("half typed, over a switch", panel.list:EditingCell() and panel.list.editBox.text, "3s 7")
    click("make")
    open("Thick Hide"):SetText("9s")
    click("buy")
    T.eq("its row went: closed", panel.list:EditingCell(), nil)
    T.eq("... nothing saved, no error", #env.yours - set .. " " .. tostring(window.profitUi.priceError), "0 nil")
    click("make")
    T.eq("... and it stays closed", panel.list:EditingCell(), nil)
end)

T.section("typing survives a switch and a redraw from a timer", function()
    local env, window = small({ LEGGINGS, VEST }, 0)
    local panel, Tab = window.profitPanel, env.addon.ProfitTab
    local box = typeNumber(env, "12")
    box:SetCursorPosition(1)
    Tab:OnWay(window, 8172, "buy")
    T.eq("the number over a switch", box.text .. "@" .. box:GetCursorPosition() .. " " .. tostring(box:HasFocus()),
        "12@1 true")
    C_Timer.After(0, function() window:RenderTab() end)
    env.ui.runTimers()
    T.eq("the number over a timer's redraw", box.text .. "@" .. box:GetCursorPosition() .. " " .. tostring(box:HasFocus()),
        "12@1 true")
    typeNumber(env, "")
    Tab:OnWay(window, 8172, "make")
    T.eq("an empty number stays empty", box.text, "")
    box:ClearFocus()

    local silver = window.profitHead.minBox.silver
    silver:SetFocus()
    silver:HighlightText()
    silver:type("1")
    silver:type("5")
    silver:SetCursorPosition(1)
    Tab:OnWay(window, 8172, "buy")
    T.eq("Min profit over a switch", silver.text .. "@" .. silver:GetCursorPosition() .. " " .. tostring(silver:HasFocus()),
        "15@1 true")
    env.ui.runTimers()
    T.eq("Min profit over the redraw it asked for", silver.text .. "@" .. silver:GetCursorPosition() .. " "
        .. tostring(silver:HasFocus()), "15@1 true")
    T.check("fixture: drawn", window.minTyped == nil and panel.shown)
end)

T.section("a fold moves the panel by the rows it adds, up to the longest list", function()
    local env, window = withFold()
    local function fold()
        for _, row in ipairs(window.list.rows) do if row.desc.fold then return row end end
    end
    local top, rows = panelTop(window), #window.list.rows
    T.eq("fixture: closed", fold().desc.toggle, "closed")
    env.ui.fire(fold(), "OnClick", "LeftButton")
    T.eq("one recipe more", #window.list.rows, rows + 1)
    T.eq("one row lower", panelTop(window), top + 22)
    T.eq("right under the list", gapUnderList(window), 4)
    T.check("nothing scrolls, no bar", not window.list.frame.ScrollBar.shown)
    env.ui.fire(fold(), "OnClick", "LeftButton")
    T.eq("closed: back", panelTop(window), top)

    -- seven recipes and a fold of seven
    local judge = { LEGGINGS, VEST }
    for i = 1, 7 do
        RECIPES[9460 + i] = Rec(9460 + i, "Dear " .. i, 9660 + i, { { 9102, 100 } })
        SELL[9660 + i] = 4000 + i
        judge[#judge + 1] = 9460 + i
    end
    belts(env, 5, judge)
    T.check("fixture: short of the longest list", listHeight(window) < CAP and fold().desc.toggle == "closed")
    env.ui.fire(fold(), "OnClick", "LeftButton")
    T.check("fixture: more rows than fit", window.list.content.height > CAP)
    T.eq("no taller than that", listHeight(window), CAP)
    T.eq("the panel right under it", gapUnderList(window), 4)
end)

T.section("another window size", function()
    local env, window = small({ LEGGINGS }, 0)
    belts(env, 40, { LEGGINGS })
    env.addon.ProfitTab:OnRow(window, LEGGINGS)
    env.addon.ProfitTab:OnCount(window, 50)
    window.frame:SetSize(600, 800)
    env.ui.fire(window.resizeGrip, "OnMouseUp")
    T.eq("140 higher, the controls on one line: so much more list", listHeight(window), CAP + 24 + 140)
    T.eq("the panel under it", gapUnderList(window), 4)
    CheckLayout("600 x 800", window)
    CheckColumns("600 x 800: the titles over the columns", window)
    -- far too small (no window can be dragged to it): five rows stay
    window.frame:SetSize(460, 480)
    window:Render()
    T.eq("five rows at least", listHeight(window), 5 * 22 + 8)
end)

-- Recipes not learned -------------------------------------------------------------------

-- Not learned: the recipe can be had in these ways.
local function Unlearned(id, ways, skill)
    RECIPES[id].toLearn = { proof = "data", Facts = function()
        return { id = id, name = RECIPES[id].name, skill = skill, ways = ways }
    end }
end
local function Learned() for _, recipe in pairs(RECIPES) do recipe.toLearn = nil end end
local PATTERN = 7449
NAMES[PATTERN] = "Pattern: Wild Leather Vest"
local function VestToLearn()
    Unlearned(VEST, { { kind = "auction", itemId = PATTERN, cost = 12000, source = "Auctionator", ageDays = 0 },
        { kind = "drop", itemId = PATTERN } }, 310)
end

-- The leggings known, the vest not; the button on.
local function withGrey(width)
    local env, window = small({ LEGGINGS, VEST }, 0)
    VestToLearn()
    env.addon.db.profile.profit.unlearned = true
    window.frame:SetSize(width or 460, 660)
    env.addon.Profit:Invalidate()
    window:Render()
    return env, window, window.profitPanel
end
local function learnTexts(panel)
    local out = {}
    for i, row in ipairs(panel.learn.rows) do out[i] = row.desc.text end
    return table.concat(out, " | ")
end

T.section("the button for recipes not learned", function()
    local env, window = withGrey(560)
    local head, tip = window.profitHead, env.ui.tooltip
    local b = head.unlearned
    T.eq("its word", b.text, "Unlearned")
    T.check("on: looks selected", b.selected)
    T.check("both recipes listed", recipeRow(window, "Wild Leather Vest") and recipeRow(window, "Wild Leather Leggings"))
    env.ui.fire(b, "OnEnter")
    T.check("what it is for", tip:Text():find("Show recipes you have not learned, in grey, with how to get them.", 1, true),
        tip:Text())
    env.ui.fire(b, "OnLeave")

    CheckLayout("560 wide", window)
    window.frame:SetSize(640, 660)
    window:Render()
    CheckLayout("640 wide", window)
    T.check("per craft beside it", head.perCraft.shown and head.sellLabel.shown)
    window.frame:SetSize(600, 660)
    window:Render()
    CheckLayout("600 wide", window)
    window.frame:SetSize(500, 660)
    window:Render()
    CheckLayout("500 wide", window)
    window.frame:SetSize(460, 660)
    window:Render()
    CheckLayout("460 wide", window)
    T.check("the button shows at the smallest width", b:IsVisible() and not head.perCraft.shown)
    T.check("Sell to gives way there as well", not head.sellLabel.shown)
    window.frame:SetSize(640, 660)
    window:Render()
    T.check("wide again: the words are back", head.perCraft.shown and head.sellLabel.shown)

    choose(env, "Wild Leather Vest")
    env.addon.ProfitTab:OnPrice(window, 4304)
    T.check("fixture: a price is being typed", window.profitPanel.list:EditingCell())
    env.ui.fire(b, "OnClick", "LeftButton")
    T.eq("off is kept", env.addon.db.profile.profit.unlearned, false)
    T.check("off: not selected", not b.selected)
    T.check("its rows are gone", not recipeRow(window, "Wild Leather Vest"))
    T.eq("the chosen one gives way to the first", selected(window) .. " " .. window.profitPanel.name.text,
        "Wild Leather Leggings Wild Leather Leggings")
    T.check("the typing is dropped", not window.profitPanel.list:EditingCell() and window.profitUi.editing == nil)
    T.eq("no price was taken", #env.yours, 0)
    env.ui.fire(b, "OnClick", "LeftButton")
    T.eq("on again", tostring(env.addon.db.profile.profit.unlearned) .. " " .. tostring(b.selected), "true true")
    T.check("they are back", recipeRow(window, "Wild Leather Vest"))
    Learned()
end)

T.section("how to get the chosen recipe", function()
    local env, window, panel = withGrey()
    local V, Tab = env.addon.ProfitView, env.addon.ProfitTab
    env.ui.wrapped = true
    choose(env, "Wild Leather Leggings")
    local top, height = panelTop(window), listHeight(window)
    T.check("a known one: no block, a white name", not panel.learn.frame.shown and panel.name.color[1] == 1)
    choose(env, "Wild Leather Vest")
    T.eq("a grey name", table.concat(panel.name.color, " ", 1, 3), table.concat(V.UNLEARNED, " ", 1, 3))
    T.check("the block", panel.learn.frame:IsVisible() and #panel.learn.rows == 3, learnTexts(panel))
    T.check("the pattern first", learnTexts(panel):find("^Pattern: Wild Leather Vest, 1g 20s at the auction house"),
        learnTexts(panel))
    T.eq("in one frame of the look for learning", #panel.learn.cards .. " " .. panel.learn.cards[1].style, "1 learn")
    T.eq("neither the list nor the panel's top moved", panelTop(window) .. " " .. listHeight(window), top .. " " .. height)
    T.check("a long line wraps at 460", panel.learn.rows[1].height > 24, panel.learn.rows[1].height)
    T.eq("the block shows whole", panel.learn.frame.height, panel.learn.content.height)
    T.check("fixture: a note under it", panel.note.shown)
    local _, blockBottom = Span(window, panel.learn.frame)
    T.check("the note under the block", (Span(window, panel.note)) >= blockBottom)
    CheckLayout("a block at 460", window)
    CheckColumns("a block: the titles over the columns", window)

    local linked
    local link = env.addon.Widgets.LinkItem
    env.addon.Widgets.LinkItem = function(itemId) linked = itemId end
    _G.IsShiftKeyDown = function() return true end
    env.ui.fire(panel.learn.rows[1], "OnClick", "LeftButton")
    _G.IsShiftKeyDown = function() return false end
    env.addon.Widgets.LinkItem = link
    T.eq("a shift-click links the pattern", linked, PATTERN)
    env.ui.fire(panel.learn.rows[1], "OnEnter")
    T.eq("its tooltip", env.ui.tooltip.itemId, PATTERN)

    Tab:OnCount(window, 50)
    T.eq("fifty of it", button(window), "Add 50 to Shopping")
    press(env)
    local pick = env.addon.ProfitOrder:Find("tailoring", VEST)
    T.eq("in the order", pick and pick.n, 50)

    -- learned while it is shown
    Tab:OnWay(window, 8172, "make")
    local ways = panel.data.ways[8172]
    Learned()
    env.addon.Profit:Invalidate()
    window:Refresh()
    T.eq("learned: still chosen, fifty", panel.data.id .. " " .. panel.stepper:Get(), VEST .. " 50")
    T.eq("the way too", panel.data.ways[8172], ways)
    T.eq("and the order", env.addon.ProfitOrder:Find("tailoring", VEST).n, 50)
    T.check("block and grey are gone", not panel.learn.frame.shown and panel.name.color[1] == 1)
    T.eq("no room is kept for it", (Span(window, panel.note)), panelTop(window) + 4 + 24 + 7 - 6)
end)

T.section("a block with more lines than fit", function()
    local env, window, panel = withGrey()
    env.ui.wrapped = true
    belts(env, 29, { LEGGINGS, VEST, COAT })
    local long = string.rep("a very long name ", 24)
    NAMES[PATTERN] = long
    env.addon.ProfitTab:OnRow(window, VEST)
    NAMES[PATTERN] = "Pattern: Wild Leather Vest"
    T.eq("fixture: the longest list", listHeight(window), CAP)
    T.check("it scrolls", panel.learn.frame.height < panel.learn.content.height and panel.learn.frame.ScrollBar.shown)
    T.check("a reagent still shows", panel.list.frame.height >= 30, panel.list.frame.height)
    T.eq("the panel ends at the window's end", select(2, Span(window, panel)), 640)
    local _, _, right = Rect(panel.learn.frame, window.frame)
    local _, _, panelRight = Rect(panel, window.frame)
    T.check("room for the bar", panelRight - right >= 24, panelRight - right)
    CheckLayout("a block that scrolls", window)
    Learned()
end)

T.section("a maker to learn: its line comes and goes with the switch", function()
    local env, window, panel = withGrey()
    Learned()
    Unlearned(10482, { { kind = "trainer", cost = 1800 } })
    env.addon.Profit:Invalidate()
    window:Render()
    local Tab = env.addon.ProfitTab
    Tab:OnRow(window, LEGGINGS)
    Tab:OnWay(window, 8172, "make")
    T.check("made: how to learn the maker", learnTexts(panel):find("^Cured Thick Hide: Taught by"), learnTexts(panel))
    T.check("the recipe itself is known: a white name", panel.name.color[1] == 1)
    local function hideTop() return (Span(window, (reagent(window, "Cured Thick Hide")))) end
    local at = hideTop()
    Tab:OnWay(window, 8172, "buy")
    T.check("bought: nothing to learn", not panel.learn.frame.shown)
    T.eq("the switch stays under the mouse", hideTop(), at)
    window:Render()
    T.eq("over a redraw", hideTop(), at)
    Tab:OnWay(window, 8172, "make")
    T.eq("and back", hideTop(), at)
    Tab:OnWay(window, 8172, "buy")
    Tab:OnRow(window, VEST)
    Tab:OnRow(window, LEGGINGS)
    T.check("another recipe ends it", hideTop() < at, hideTop() .. " " .. at)
    Learned()
end)

T.section("a maker is learned: the room of its line goes", function()
    for _, last in ipairs({ "make", "buy" }) do
        local env, window, panel = withGrey()
        Learned()
        local Tab = env.addon.ProfitTab
        local function hideTop() return (Span(window, (reagent(window, "Cured Thick Hide")))) end
        local function judged()
            env.addon.Profit:Invalidate()
            window:Refresh()
        end
        Tab:OnRow(window, LEGGINGS)
        Tab:OnWay(window, 8172, last)
        local known = hideTop()
        Unlearned(10482, { { kind = "trainer", cost = 1800 } })
        judged()
        Tab:OnWay(window, 8172, "make")
        Tab:OnWay(window, 8172, last)
        T.check(last .. ": fixture: room is kept", hideTop() > known, hideTop() .. " " .. known)
        judged()
        T.check(last .. ": and stays over a new judgement", hideTop() > known)
        Learned()
        judged()
        T.check(last .. ": learned: no line", not panel.learn.frame.shown)
        T.eq(last .. ": and no room", hideTop(), known)
        T.eq(last .. ": the way stays", panel.data.ways[8172], last)
    end
end)

T.section("a maker is learned in the order: the room goes too", function()
    local env, window, panel = withGrey()
    Learned()
    Unlearned(10482, { { kind = "trainer", cost = 1800 } })
    env.addon.Profit:Invalidate()
    window:Refresh()
    local Tab = env.addon.ProfitTab
    Tab:OnRow(window, LEGGINGS)
    press(env)
    T.check("fixture: in the order", env.addon.ProfitOrder:Find("tailoring", LEGGINGS))
    Tab:OnWay(window, 8172, "make")
    Tab:OnWay(window, 8172, "buy")
    T.check("fixture: room is kept", panel.learnRoom > 0)
    Learned()
    env.addon.Profit:Invalidate()
    window:Refresh()
    T.eq("no room", panel.learnRoom, 0)
end)

T.section("the pattern's name arrives", function()
    local env, window, panel = withGrey()
    local name = NAMES[PATTERN]
    local info = env.addon.Client.GetItemInfo
    env.addon.Client.GetItemInfo = function(self, id) if id ~= PATTERN then return info(self, id) end end
    env.addon.ProfitTab:OnRow(window, VEST)
    T.check("fixture: without its name", not learnTexts(panel):find(name, 1, true), learnTexts(panel))
    T.check("it is waited for", window:ProfitWaitsForIcon(PATTERN))
    env.addon.Client.GetItemInfo = info
    window:Refresh()
    T.check("drawn with it", learnTexts(panel):find(name, 1, true), learnTexts(panel))
    T.check("and waited for no more", not window:ProfitWaitsForIcon(PATTERN))
    Learned()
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
            BeginRun = function() end,
            IsLoading = function() return false end, Bound = function() return false end,
            Facts = function(_, id)
                if not env.unknown[id] then return { sell = SELL[id] or 0, bind = 0 } end
            end }
    end
    env.factsAsked, env.itemFacts, env.itemNames = {}, {}, {}
    addon.Client.ItemFacts = function(_, id)
        env.factsAsked[id] = (env.factsAsked[id] or 0) + 1
        return env.itemFacts[id]
    end
    addon.Client.GetItemInfo = function(_, id)
        return ItemInfo(env.itemNames[id], env.itemIcons and env.itemIcons[id] or nil)
    end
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

T.section("the leveling tabs stand where they stood", function()
    local env = withEvents(load(), { below = true })
    local window = env.window
    window.frame:SetSize(460, 660)
    local function At(region) return table.concat({ Rect(region, window.frame) }, ",") end
    for _, visit in ipairs({ "before the Profit tab was shown", "after it" }) do
        for i, name in ipairs({ "Crafts", "Shopping" }) do
            env.ui.fire(window.tabs.buttons[i], "OnClick")
            T.eq(name .. ": the list, " .. visit, At(window.list.frame), "10,206,430,640")
            T.eq(name .. ": the cost, " .. visit, At(window.costBlock), "0,86,460,176")
            T.eq(name .. ": the list's title, " .. visit, At(window.listTitle), "0,176,460,198")
        end
        env.ui.fire(window.tabs.buttons[3], "OnClick")
        T.eq("fixture: Profit", window.tab, "profit")
    end
end)

T.section("events at the cap, the Profit tab shown", function()
    local env = withEvents(load({ noItems = true }))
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
    addon.ProfitTab:OnSort(window, "cost")
    addon.ProfitTab:OnRow(window, VEST)
    addon.ProfitTab:OnFold(window, "cheaper")
    addon.ProfitTab:OnCount(window, 7)
    addon.ProfitTab:OnWay(window, 8172, "buy")
    press(env)
    addon.ProfitTab:OnWay(window, 8172, "make")
    addon.ProfitTab:OnCount(window, 8)
    press(env)
    settle(env)
    T.eq("really in the order", order(env).picks[1] and order(env).picks[1].n, 8)
    T.eq("sort, row, fold, number, way, button: no judgement", env.judges, 0)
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
    env.addon.ProfitTab:OnSort(env.window, "cost")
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

T.section("the shopping order shown: it follows like the Profit tab", function()
    local env = load({ noItems = true })
    press(env)                                          -- the leggings
    env = withEvents(env, { tab = 2 })
    T.check("fixture: the order shown", env.window.orderShown and env.window.orderCount == 1)
    env.judges, env.redraws = 0, 0
    for _ = 1, 5 do env.addon:OnBagUpdate("BAG_UPDATE", 0) end
    T.eq("nothing at once", env.judges .. "/" .. env.redraws, "0/0")
    settle(env)
    T.eq("a burst of bag updates: one judgement, one redraw", env.judges .. "/" .. env.redraws, "1/1")
    env.addon:ProfitInputChanged("vendor price")
    settle(env)
    T.eq("a new price: the same", env.judges .. "/" .. env.redraws, "2/2")
    env.itemNames[8153] = "Wildvine"
    env.itemIcons = { [8153] = "icon8153" }
    for _ = 1, 3 do env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 8153, true) end
    settle(env)
    T.eq("an icon only the order lacks: one redraw, no judgement", env.judges .. "/" .. env.redraws, "2/3")

    env = load()
    press(env)
    env = withEvents(env, { below = true, tab = 2 })
    T.check("fixture: the order shown below the cap", env.window.orderShown and env.window.orderSwitchShown)
    env.judges, env.scans, env.planner = 0, 0, 0
    env.addon:OnBagUpdate("BAG_UPDATE", 0)
    env.addon:ScheduleRecalculation("skill changed")
    settle(env)
    T.eq("a craft with a skill point: one judgement, the leveling side as ever",
        env.judges .. "/" .. env.scans .. "/" .. env.planner, "1/1/1")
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
    env.prices = { [9102] = PInfo("none", nil, "none") }   -- the Never Cloak cannot be judged: "no price for <Auction Dye>"
    env.addon.Profit:Invalidate()
    env.window:Render()
    T.eq("nothing loading", env.addon.ProfitItems:LoadingCount(), 0)
    T.check("the reagent without its name", reagent(env.window, "item 4304") ~= nil)
    local function reasonText()
        for _, row in ipairs(env.window.list.rows) do
            for _, line in ipairs(row.desc.tooltip or {}) do
                if line[1]:find("9102", 1, true) or line[1]:find("Auction Dye", 1, true) then return line[1] end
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
    T.check("the reagent has its name", reagent(env.window, "Thick Leather") ~= nil)
    T.check("the reason line names it", (reasonText() or ""):find("Auction Dye", 1, true) ~= nil,
        tostring((reasonText())))
end)

T.section("item data only the chosen recipe waits for", function()
    -- (The hide's own price is asked by the panel alone here: the judgement knew it.)
    local env = withEvents(load({ noItems = true }))
    env.itemIcons = {}
    for id, name in pairs(NAMES) do
        if id ~= 8212 then env.itemNames[id], env.itemIcons[id] = name, "icon" .. id end
    end
    env.unknown[8153] = true
    env.window:Render()
    T.eq("loading", reagent(env.window, "Wildvine").desc.cols[3], "loading")
    env.judges, env.redraws = 0, 0
    env.unknown[8153] = nil
    for _ = 1, 3 do env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 8153, true) end
    T.eq("nothing at once", counts(env), "judges=0 redraws=0 scans=0 planner=0")
    settle(env)
    T.eq("one redraw for them, no judgement", counts(env), "judges=0 redraws=1 scans=0 planner=0")
    T.eq("the price", plain(reagent(env.window, "Wildvine").desc.cols[3]), "33c")
    env.redraws = 0
    env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 8153, true)
    settle(env)
    T.eq("nothing waits any more", counts(env), "judges=0 redraws=0 scans=0 planner=0")
    T.check("no icon yet", env.window.profitPanel.icon.texture ~= "icon8212")
    env.itemNames[8212], env.itemIcons[8212] = "Wild Leather Leggings", "icon8212"
    env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 8212, true)
    settle(env)
    T.eq("the icon of the chosen recipe", env.window.profitPanel.icon.texture, "icon8212")
end)

T.section("the auction house opened with another key", function()
    local env = withEvents(load())
    env.yoursAt = { ["eu-pvp Horde"] = { [4304] = { kind = "market", price = 400, source = "yours", yours = true,
        ageDays = 0, tooOld = false, disagree = false } } }
    T.eq("the price before", plain(reagent(env.window, "Thick Leather").desc.cols[3]), "4s 99c")
    env.newHouse = "eu-pvp Horde"
    env.addon:OnAuctionHouseShown()
    settle(env)
    T.eq("one judgement, one redraw", env.judges .. "/" .. env.redraws, "1/1")
    T.eq("the own price of the new house", plain(reagent(env.window, "Thick Leather").desc.cols[3]), "4s")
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

-- Hidden recipes ------------------------------------------------------------------------

local function hiddenIds(env)
    local ids = {}
    for id in pairs(env.addon.ProfitHidden:Ids("tailoring")) do ids[#ids + 1] = id end
    table.sort(ids)
    return table.concat(ids, ",")
end
local function pressHide(env) env.ui.fire(env.window.profitPanel.hide, "OnClick", "LeftButton") end
local function pressShowHidden(env) env.ui.fire(env.window.profitHead.hidden, "OnClick", "LeftButton") end
local function hideText(window)
    return window.profitPanel.hide.text .. " " .. tostring(window.profitHead.hidden.shown)
end

T.section("Hide takes the chosen recipe off the list", function()
    local env, window = small({ LEGGINGS, VEST, COAT }, 0)
    env.prices[9102] = Today(1)
    env.addon.Profit:Invalidate()
    window:Render()
    local names = {}
    for i, row in ipairs(window.list.rows) do names[i] = row.desc.text end
    T.eq("fixture: three rows", #names, 3)
    T.eq("nothing hidden: no button for them", hideText(window), "Hide false")
    CheckLayout("with Hide", window)
    env.ui.fire(window.profitPanel.hide, "OnEnter")
    T.check("what it does", env.ui.tooltip:Text():find("Take this recipe off the list.", 1, true), env.ui.tooltip:Text())
    env.ui.fire(window.profitPanel.hide, "OnLeave")

    choose(env, names[2])
    local judges = env.judges
    pressHide(env)
    T.eq("its row is gone", recipeNames(window), names[1] .. ", " .. names[3])
    T.eq("the next one is chosen", selected(window) .. "=" .. window.profitPanel.name.text, names[3] .. "=" .. names[3])
    T.check("the button for them is there, off", window.profitHead.hidden.shown and not window.profitHead.hidden.selected)
    pressHide(env)
    T.eq("the last row: the one before is chosen", selected(window) .. "/" .. recipeNames(window), names[1] .. "/" .. names[1])
    pressHide(env)
    T.eq("the only one: no recipe, no panel", recipeNames(window) .. " " .. tostring(window.profitPanel.shown),
        "Every recipe here is hidden. false")
    T.check("the way back stays", window.profitHead.hidden:IsVisible())
    T.eq("nothing was judged for it", env.judges, judges)

    pressShowHidden(env)
    T.eq("shown: all as they stood", recipeNames(window), table.concat(names, ", "))
    T.check("the button looks selected", window.profitHead.hidden.selected)
    T.check("all rows faded", window.list.rows[1].alpha < 1 and window.list.rows[3].alpha < 1)
    T.eq("one of them is chosen", selected(window), names[1])
    T.eq("which can be put back", hideText(window), "Unhide true")
    pressHide(env)
    T.eq("put back: chosen still, no longer faded", selected(window) .. " " .. hideText(window) .. " " .. window.list.rows[1].alpha,
        names[1] .. " Hide true 1")
    pressShowHidden(env)
    T.eq("away again", recipeNames(window), names[1])
    env.addon.ProfitHidden:Show("tailoring", true)
    window:Render()
    choose(env, names[2])
    pressHide(env)
    choose(env, names[3])
    pressHide(env)
    T.eq("the last one put back: the button goes", hideText(window) .. " " .. hiddenIds(env), "Hide false ")
    T.eq("and is off for the next one", env.addon.ProfitHidden:Shown("tailoring"), false)
    T.eq("still nothing judged", env.judges, judges)
end)

T.section("Hide while hidden ones are shown", function()
    local env, window = small({ LEGGINGS, VEST }, 0)
    pressHide(env)
    pressShowHidden(env)
    choose(env, "Wild Leather Vest")
    pressHide(env)
    T.eq("the row stays, chosen", selected(window) .. " " .. hideText(window), "Wild Leather Vest Unhide true")
    pressShowHidden(env)
    T.eq("until they are switched off", recipeNames(window), "Every recipe here is hidden.")
end)

T.section("Show hidden switched off with a hidden one chosen", function()
    local env, window = small({ LEGGINGS, VEST }, 0)
    choose(env, "Wild Leather Leggings")
    pressHide(env)
    pressShowHidden(env)
    choose(env, "Wild Leather Leggings")
    env.addon.ProfitTab:OnPrice(window, 4304)
    T.check("fixture: a price is being typed", window.profitPanel.list:EditingCell())
    pressShowHidden(env)
    T.eq("the first of the list is chosen", selected(window) .. " " .. window.profitPanel.name.text,
        "Wild Leather Vest Wild Leather Vest")
    T.check("the typing is dropped, no price taken", window.profitUi.editing == nil and #env.yours == 0)
end)

T.section("a hidden recipe and the shopping order", function()
    local env, window = small({ LEGGINGS, VEST }, 0)
    choose(env, "Wild Leather Leggings")
    press(env)
    T.eq("fixture: in the order", #order(env).picks, 1)
    local n = order(env).picks[1].n
    pressHide(env)
    T.eq("off the list, another chosen", recipeNames(window) .. " " .. selected(window), "Wild Leather Vest Wild Leather Vest")
    T.eq("the order has it as before", order(env).picks[1].id .. " " .. order(env).picks[1].n, LEGGINGS .. " " .. n)
    pressShowHidden(env)
    choose(env, "Wild Leather Leggings")
    T.eq("fixture: shown and chosen", selected(window), "Wild Leather Leggings")
    pressShowHidden(env)
    T.eq("switched off: the panel does not keep it for the order's sake", window.profitPanel.name.text, "Wild Leather Vest")
end)

T.section("hiding right after Min profit was typed", function()
    local env, window = small({ LEGGINGS, VEST }, 0)
    choose(env, "Wild Leather Vest")
    env.addon.ProfitTab:OnMinLeave(window, 4000)   -- the vest leaves less
    pressHide(env)
    T.eq("the recipe of the panel is the one hidden", hiddenIds(env), tostring(VEST))
end)

T.section("a hidden recipe not learned", function()
    local env, window = withGrey(600)
    choose(env, "Wild Leather Vest")
    pressHide(env)
    T.eq("off the list", recipeNames(window), "Wild Leather Leggings")
    env.ui.fire(window.profitHead.unlearned, "OnClick", "LeftButton")
    pressShowHidden(env)
    T.eq("Unlearned off: a line says where it is", recipeNames(window),
        "Wild Leather Leggings, 1 hidden recipe is not learned: switch on Unlearned to see it.")
    env.ui.fire(window.profitHead.unlearned, "OnClick", "LeftButton")
    T.check("on: there", recipeRow(window, "Wild Leather Vest"))
    Learned()
end)

T.section("the room for Show hidden", function()
    local env, window = small({ LEGGINGS, VEST }, 0)
    local head = window.profitHead
    pressHide(env)
    local function At(width)
        window.frame:SetSize(width, 660)
        window:Render()
        CheckLayout(width .. " wide", window)
        return table.concat({ head.sellLabel.shown and "Sell to" or "-", head.minLabel.text,
            head.perCraft.shown and "per craft" or "-", head.hidden.text }, ", ")
    end
    T.eq("wide: per craft and Sell to give way", At(640), "-, Min profit, -, Show hidden")
    T.eq("narrower: short words", At(560), "-, Min, -, Hidden")
    T.check("... still one line", head.unlearned.points[1][5] == head.sell.frame.points[1][5])
    T.eq("the smallest window: a second line, long words", At(460), "-, Min profit, -, Show hidden")
    T.check("both buttons show", head.hidden:IsVisible() and head.unlearned:IsVisible())
    for width = 460, 640, 5 do At(width) end
    env.ui.fire(head.hidden, "OnEnter")
    T.check("how many", env.ui.tooltip:Text():find("1 recipe hidden.", 1, true), env.ui.tooltip:Text())
    env.ui.fire(head.hidden, "OnLeave")
    pressShowHidden(env)
    choose(env, "Wild Leather Leggings")
    pressHide(env)
    T.eq("none hidden: the words as before", At(600) .. " " .. tostring(head.hidden.shown), "Sell to, Min profit, -, Show hidden false")
end)

T.section("a visit to the History tab leaves the list and the panel where they were", function()
    local env = load()
    local addon, window = env.addon, env.window
    local house, char, day = "eu-pvp Horde", addon.CharStore:Guid(), NOW - 86400
    addon.Client.AuctionHouseKey = function() return house end
    _G.LazyProfHistory = { version = 1, costs = {}, paid = {}, records = {
        { kind = "craft", item = 8212, time = day, house = house, char = char, id = 1, units = 1, crafts = 1,
            name = "Wild Leather Leggings",
            spent = { copper = 5000, about = false, parts = { { item = 4304, n = 16, copper = 5000 } } } },
        { kind = "list", item = 8212, time = day + 60, house = house, char = char, units = 1, price = 20000, duration = 3,
            deposit = 720, auction = 11, auctions = { 11 }, several = false, posted = 1 },
    } }
    addon.History:Open()
    choose(env, "Wild Leather Vest")
    local function look()
        local list, panel = window.list, window.profitPanel
        local place, under = list.frame.points[1], panel.points[1]
        return string.format("box %s, content %s, room %s, list at %s high %s, panel %s at %s %s high %s, %s",
            tostring(window.listBox.shown), list.content:GetHeight(), tostring(list.bottomRoom), tostring(place[5]),
            list.frame:GetHeight(), tostring(panel.shown), tostring(under[4]), tostring(under[5]), panel:GetHeight(), selected(window))
    end
    T.check("a list of recipes, one chosen, its panel", #window.list.rows > 1 and window.profitPanel and window.profitPanel.shown
        and window.listBox.shown and selected(window) == "Wild Leather Vest", selected(window))
    local before = look()
    window:SelectTab("history")
    T.check("on History: an item with its block, no dark box", window.historyPanel and window.historyPanel.shown
        and window.historyPanel.data ~= nil and not window.listBox.shown and not window.profitPanel.shown)
    window:SelectTab("profit")
    T.eq("back on Profit", look(), before)
    T.check("nothing of History", not window.historyHead.shown and not window.historyPanel.shown)
end)

-- Sold as what it disenchants into --------------------------------------------------------

local DUST, ESSENCE, SHARD = 11176, 16202, 14343

-- The leggings bring 1g 17s 99c on average and leave 18s 1c; the vest is no gear.
local function disenchanting(over)
    local env = load(over)
    env.judge = { LEGGINGS, VEST }
    env.gear = { [8212] = { quality = 2, level = 52, class = 4 } }
    env.prices = { [DUST] = Today(4000), [ESSENCE] = Today(4000), [SHARD] = Today(20000) }
    env.addon.Profit:Invalidate()
    env.ui.fire(env.window.profitHead.sell.buttons.disenchant, "OnClick")
    return env, env.window, env.window.profitPanel
end
local function outcome(window, name)
    for i, row in ipairs(window.profitPanel.outcomes.rows) do
        if row.desc.text == name then return row, i end
    end
end
local function outcomeTexts(panel)
    local out = {}
    for i, row in ipairs(panel.outcomes.rows) do
        out[i] = row.desc.text .. (row.desc.cols and ": " .. plain(table.concat(row.desc.cols, " | ")) or "")
    end
    return table.concat(out, "; ")
end
local function openPrice(env, row) env.ui.fire(row.colButtons[3], "OnClick", "LeftButton") end

T.section("Sell to: Disenchant", function()
    local env, window, panel = disenchanting()
    local head = window.profitHead
    T.eq("saved", env.addon.db.profile.profit.mode .. " " .. head.sell:GetSelected(), "disenchant disenchant")
    T.eq("its word", head.sell.buttons.disenchant.text, "Disenchant")
    env.ui.fire(head.sell.buttons.disenchant, "OnEnter")
    T.check("what it counts", env.ui.tooltip:Text():find(env.addon.ProfitView.DisenchantTip(), 1, true), env.ui.tooltip:Text())
    env.ui.fire(head.sell.buttons.disenchant, "OnLeave")
    local titles = {}
    for i, column in ipairs(head.titles.columns) do titles[i] = column.text end
    T.eq("titles", table.concat(titles, " | "), " | Cost | Disenchant | Profit | If sold")
    T.eq("the recipe, and what is left out", recipeNames(window),
        "Wild Leather Leggings, 1 recipe left out: nothing to disenchant.")
    env.ui.fire(window.list.rows[2], "OnEnter")
    T.check("why", env.ui.tooltip:Text():find("1 cannot be disenchanted", 1, true), env.ui.tooltip:Text())
    env.ui.fire(window.list.rows[2], "OnLeave")
    T.eq("the sums", sums(window), "Disenchants for 1g 17s 99c; Reagents 99s 98c; Profit 18s 1c")
    T.eq("the block", outcomeTexts(panel), "Dream Dust: 75% | 2-5 | 40s; Lesser Eternal Essence: 22% | 1-2 | 40s; "
        .. "Small Brilliant Shard: 3% | 1 | 2g")
    T.check("shown, with its titles", panel.outcomes.frame:IsVisible() and panel.outcomeTitles:IsVisible()
        and panel.outcomeTitles.cells[1].text.text == "Disenchants into")
    local _, sumsEnd = Span(window, panel.sums.boxes[1].frame)
    T.check("between the sums and the reagents", (Span(window, panel.outcomeTitles)) >= sumsEnd
        and select(2, Span(window, panel.outcomes.frame)) <= (Span(window, panel.titles)))
    env.addon.ProfitTab:OnCount(window, 10)
    env.ui.fire(outcome(window, "Dream Dust"), "OnEnter")
    T.check("how many of it", env.ui.tooltip:Text():find("About 26 from 10 crafts.", 1, true), env.ui.tooltip:Text())
    env.ui.fire(outcome(window, "Dream Dust"), "OnLeave")

    env.ui.fire(head.titles.cells[5], "OnClick")
    T.eq("sorted by its own column", env.addon.db.profile.profit.sort, "ifsold")
    for _, mode in ipairs({ "vendor", "auction" }) do
        env.ui.fire(head.sell.buttons[mode], "OnClick")
        T.check(mode .. ": no block", not panel.outcomes.frame.shown and not panel.outcomeTitles.shown
            and #panel.outcomes.rows == 0)
    end
end)

T.section("the line under the block", function()
    local env = load()
    local window = env.window
    env.judge = { LEGGINGS }
    env.gear = { [8212] = { quality = 4, level = 62, class = 4 } }
    env.addon.db.profile.profit.mode = "disenchant"
    env.addon.Profit:Invalidate()
    window:Render()
    env.ui.fire(window.list.rows[1], "OnClick", "LeftButton")
    if not window.profitPanel.data then env.addon.ProfitTab:OnRow(window, LEGGINGS) end
    local also = env.addon.ProfitDisenchant.Of(8212, { quality = 4, level = 62, class = 4, bind = 0 }).also
    local rows = window.profitPanel.outcomes.rows
    T.eq("unpriced: no item sent its name yet", #rows .. " " .. rows[1].desc.cols[3], "1 -")
    T.check("its name is waited for", window.profitPanel:IsShown() and env.addon.ProfitTab:WaitsFor(window, also))
    NAMES[also] = "Malleable Essence"
    window:Render()
    rows = window.profitPanel.outcomes.rows
    T.eq("the last row", rows[#rows].desc.text, "Sometimes also gives Malleable Essence. Not counted.")
    T.check("and no more", not env.addon.ProfitTab:WaitsFor(window, also))
    NAMES[also] = nil
end)

T.section("the block's items are waited for", function()
    local env = load()
    local window, real = env.window, env.addon.Client.GetItemInfo
    env.judge = { LEGGINGS }
    env.gear = { [8212] = { quality = 2, level = 52, class = 4 } }
    env.prices = { [DUST] = Today(4000), [ESSENCE] = Today(4000), [SHARD] = Today(20000) }
    env.addon.Profit:Invalidate()
    env.addon.Client.GetItemInfo = function(self, id) if id ~= DUST then return real(self, id) end end
    env.ui.fire(window.profitHead.sell.buttons.disenchant, "OnClick")
    T.check("no icon yet", window:ProfitWaitsForIcon(DUST) and not window:ProfitWaitsForIcon(SHARD))
    env.addon.Client.GetItemInfo = real
    window:Render()
    T.check("all there", not window:ProfitWaitsForIcon(DUST))
end)

T.section("a price of his own for a material", function()
    local env, window, panel = disenchanting()
    openPrice(env, outcome(window, "Dream Dust"))
    local box = panel.outcomes.editBox
    T.eq("the box holds the price", plain(box.text), "40s")
    box:SetText("5")
    window:RenderTab()
    T.eq("half typed, over a redraw", panel.outcomes:EditingCell() and panel.outcomes.editBox.text, "5")
    env.addon.ProfitTab:OnWay(window, 8172, "buy")
    T.eq("... and over a switch", panel.outcomes:EditingCell() and panel.outcomes.editBox.text, "5")
    T.eq("no box among the reagents", panel.list:EditingCell(), nil)
    env.addon.ProfitTab:OnWay(window, 8172, "make")
    enter(env.ui, panel.outcomes.editBox, "50s")
    T.eq("kept", env.yours[1].itemId .. " " .. env.yours[1].copper, DUST .. " 5000")
    T.eq("the figure follows", sums(window), "Disenchants for 1g 42s 92c; Reagents 99s 98c; Profit 42s 94c")
    T.check("as his own", outcome(window, "Dream Dust").desc.colSubs[3] == "yours")
    local line
    for _, row in ipairs(window.list.rows) do if row.desc.note == "yours" then line = row end end
    T.eq("the list says so", line and line.desc.text, "1 price of your own counts")
    env.ui.fire(line.action, "OnClick", "LeftButton")
    T.eq("Clear: as before", sums(window), "Disenchants for 1g 17s 99c; Reagents 99s 98c; Profit 18s 1c")

    openPrice(env, outcome(window, "Dream Dust"))
    enter(env.ui, panel.outcomes.editBox, "0")
    local _, at = outcome(window, "Dream Dust")
    T.eq("refused: a line under it", panel.outcomes.rows[at + 1].desc.text, "a price must be more than 0c")
    for _, row in ipairs(panel.list.rows) do T.check("none among the reagents", row.desc.kind ~= "line") end
    openPrice(env, outcome(window, "Small Brilliant Shard"))
    T.check("another price: the line goes, the box opens", #panel.outcomes.rows == 3
        and panel.outcomes.rows[(panel.outcomes:EditingCell())].desc.text == "Small Brilliant Shard")
    env.ui.fire(window.profitHead.sell.buttons.vendor, "OnClick")
    T.eq("another way of selling: closed", tostring(panel.outcomes:EditingCell()) .. " " .. tostring(window.profitUi.editing),
        "nil nil")
end)

T.section("a shard that is also a reagent", function()
    local BOTH = 9471
    RECIPES[BOTH] = Rec(BOTH, "Shard Leggings", 9671, { { SHARD, 1 }, { 4304, 1 } })
    local env, window, panel = disenchanting()
    env.gear[9671] = { quality = 3, level = 52, class = 4 }   -- one shard
    env.judge = { BOTH }
    env.addon.db.profile.profit.minLeave = 0
    env.addon.Profit:Invalidate()
    window:Render()
    env.addon.ProfitTab:OnFind(window, "shard")   -- (it earns nothing)
    env.addon.ProfitTab:OnRow(window, BOTH)
    T.check("fixture: in both", outcome(window, "Small Brilliant Shard") and reagent(window, "Small Brilliant Shard"))
    openPrice(env, outcome(window, "Small Brilliant Shard"))
    T.check("clicked in the block", panel.outcomes:EditingCell() and not panel.list:EditingCell())
    enter(env.ui, panel.outcomes.editBox, "0")
    T.check("refused there", #panel.outcomes.rows == 2 and #panel.list.rows == 2)
    openPrice(env, reagent(window, "Small Brilliant Shard"))
    T.check("clicked among the reagents", panel.list:EditingCell() and not panel.outcomes:EditingCell())
    window:RenderTab()
    T.check("... over a redraw", panel.list:EditingCell() and not panel.outcomes:EditingCell())
    enter(env.ui, panel.list.editBox, "0")
    T.check("refused there", #panel.outcomes.rows == 1 and #panel.list.rows == 3)

    -- From one box straight into the other: the first closes, nothing of it is kept.
    openPrice(env, outcome(window, "Small Brilliant Shard"))
    panel.outcomes.editBox:SetText("7")
    openPrice(env, reagent(window, "Small Brilliant Shard"))
    T.check("the block's box is closed", panel.list:EditingCell() and not panel.outcomes:EditingCell()
        and not panel.outcomes.editBox:IsShown() and panel.list.editBox:HasFocus())
    openPrice(env, outcome(window, "Small Brilliant Shard"))
    T.check("and the other way round", panel.outcomes:EditingCell() and not panel.list:EditingCell()
        and not panel.list.editBox:IsShown() and panel.outcomes.editBox:HasFocus())
    T.eq("nothing typed was taken", #env.yours, 0)
    enter(env.ui, panel.outcomes.editBox, "3g")
    T.eq("one price for both", outcome(window, "Small Brilliant Shard").desc.cols[3] .. " "
        .. reagent(window, "Small Brilliant Shard").desc.cols[3], "3g 3g")
    for _, row in ipairs(window.list.rows) do if row.desc.note == "yours" then env.ui.fire(row.action, "OnClick", "LeftButton") end end
    T.eq("Clear: gone from both", outcome(window, "Small Brilliant Shard").desc.cols[3] .. " "
        .. reagent(window, "Small Brilliant Shard").desc.cols[3], "2g 2g")
end)

T.section("a recipe without a price for a material: typed, it is listed", function()
    local env, window, panel = disenchanting()
    env.prices[SHARD] = nil
    env.addon.Profit:Invalidate()
    window:Render()
    T.eq("not among those that earn", recipeRow(window, "Wild Leather Leggings"), nil)
    choose(env, "Wild Leather Leggings")
    T.check("its block, a price missing", outcomeTexts(panel):find("Small Brilliant Shard: 3% | 1 | -", 1, true), outcomeTexts(panel))
    openPrice(env, outcome(window, "Small Brilliant Shard"))
    T.eq("an empty box", panel.outcomes.editBox.text, "")
    enter(env.ui, panel.outcomes.editBox, "2g")
    T.eq("first in the list", window.list.rows[1].desc.text, "Wild Leather Leggings")
    T.eq("with its figures", sums(window), "Disenchants for 1g 17s 99c; Reagents 99s 98c; Profit 18s 1c")
end)

T.section("the block does not move, nor does the panel", function()
    local env, window, panel = disenchanting()
    window.frame:SetSize(460, 660)
    env.addon.db.profile.profit.minLeave = 0
    env.judge = { LEGGINGS, VEST }
    env.gear[8211] = { quality = 3, level = 52, class = 4 }
    env.addon.Profit:Invalidate()
    window:Render()
    choose(env, "Wild Leather Leggings")
    local Tab = env.addon.ProfitTab
    local function at() return panelTop(window) .. " " .. (Span(window, panel.outcomes.frame)) end
    local before = at()
    for _, way in ipairs({ "buy", "make", "buy" }) do
        Tab:OnWay(window, 8172, way)
        T.eq(way, at(), before)
    end
    for _, n in ipairs({ 1, 50, 9999 }) do
        Tab:OnCount(window, n)
        T.eq(n .. " crafts", at(), before)
    end
    Tab:OnCount(window, 1)
    choose(env, "Wild Leather Vest")
    T.eq("another recipe", at(), before)
end)

T.section("Disenchant at every width", function()
    local env, window, panel = disenchanting()
    local Tab, head = env.addon.ProfitTab, window.profitHead
    env.addon.db.profile.profit.minLeave = 0
    env.sales = { [8212] = Today(20000), [9203] = Today(1234567) }
    env.gear[9203] = { quality = 2, level = 52, class = 4 }
    env.prices[DUST], env.prices[SHARD] = Today(4000, 1), Today(123456, 1)
    env.prices[ESSENCE] = Yours(4000)
    belts(env, 30, { LEGGINGS, COAT, CLOAK, VEST })
    for i = 1, 30 do env.gear[9700 + i] = { quality = 2, level = 52, class = 4 } end
    env.addon.Profit:Invalidate()
    window:Render()
    T.check("fixture: a longer list than fits", window.list.content.height > 300)
    for _, hidden in ipairs({ false, true }) do
        if hidden then
            Tab:OnRow(window, 9501)
            pressHide(env)
        end
        T.eq("Show hidden", head.hidden.shown, hidden)
        for width = 460, 640, 20 do
            window.frame:SetSize(width, 660)
            window:Render()
            for _, id in ipairs({ LEGGINGS, COAT }) do
                Tab:OnRow(window, id)
                for _, n in ipairs({ 1, 9999 }) do
                    Tab:OnCount(window, n)
                    local name = width .. " wide, recipe " .. id .. " x" .. n .. (hidden and ", Show hidden" or "")
                    CheckLayout(name, window)
                    CheckColumns(name .. ": columns", window)
                    T.eq(name .. ": every row of the block", panel.outcomes.frame.height, panel.outcomes.content.height)
                    T.check(name .. ": a reagent", panel.list.frame.height >= 30, panel.list.frame.height)
                end
            end
            T.check(width .. ": the whole block is no taller than its room",
                panel.outcomeTitles.height + panel.outcomes.content.height <= Tab.OUTCOMES_HEIGHT,
                panel.outcomeTitles.height + panel.outcomes.content.height)
            T.check(width .. ": five recipes show", listHeight(window) >= 118, listHeight(window))
        end
    end
    window.frame:SetSize(460, 660)
    window:Render()
    T.check("460 wide: the two toggles on a line of their own, in full", head.unlearned.points[1][5] == head.hidden.points[1][5]
        and head.unlearned.points[1][5] == head.sell.frame.points[1][5] - 24 and head.hidden.text == "Show hidden"
        and head.minLabel.text == "Min profit")
    window.frame:SetSize(640, 660)
    window:Render()
    T.eq("640 wide: one line", head.unlearned.points[1][5], head.sell.frame.points[1][5])
end)

T.section("too low a window for a block on how to get it as well: the lower one scrolls", function()
    local env, window, panel = disenchanting()
    env.ui.wrapped = true
    env.addon.db.profile.profit.minLeave = 0
    env.addon.db.profile.profit.unlearned = true
    for _, id in ipairs({ DUST, ESSENCE, SHARD }) do env.prices[id] = Today(4000, 1) end
    Unlearned(LEGGINGS, { { kind = "auction", itemId = PATTERN, cost = 12000, source = "Auctionator", ageDays = 0 },
        { kind = "drop", itemId = PATTERN } }, 310)
    belts(env, 30, { LEGGINGS })
    for i = 1, 30 do env.gear[9700 + i] = { quality = 2, level = 52, class = 4 } end
    window.frame:SetSize(460, 660)
    env.addon.Profit:Invalidate()
    window:Render()
    env.addon.ProfitTab:OnRow(window, LEGGINGS)
    T.check("fixture: both blocks", panel.learn.frame.shown and panel.outcomes.frame.shown and panel.data.id == LEGGINGS)
    T.check("it scrolls", panel.outcomes.frame.height < panel.outcomes.content.height)
    T.check("inside the window", select(2, Span(window, panel)) <= 640, select(2, Span(window, panel)))
    CheckLayout("both blocks at 460", window)
    Learned()
end)

T.finish()
