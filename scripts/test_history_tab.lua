-- scripts/test_history_tab.lua
--
-- The History tab in the window (WoW Forever): the boxes, the list, the chosen item under
-- it, what each click changes and what it does not, the window with the history alone, when
-- the ledger is worked out, the slices of a long history, /lp history and the line of the
-- profession list. The real window, store, ledger, view and Core/Init.lua on the fake UI.
--
-- Run from the addon root:  lua5.1 scripts/test_history_tab.lua   (prints the ledger's times;
-- with HISTORY_HEIGHTS=1 also where the blocks stand in each size)

package.path = "./?.lua;" .. package.path
local W = require("scripts.lib.window")
local T = require("scripts.lib.check").new()
date = date or os.date   -- a global of the game

local HOUSE, KAL = "eu-pvp Horde", "Player-1-WINDOW01"
local HOUR, DAY = 3600, 86400
local T0 = os.time({ year = 2026, month = 11, day = 25, hour = 10 })
local LEATHER, BELT, CAP, BOOTS = 4304, 1, 2, 3
local NAMES = { [LEATHER] = "Thick Leather", [BELT] = "Belt", [CAP] = "Cap", [BOOTS] = "Boots" }

local function Rec(kind, item, time, fields)
    local record = { kind = kind, item = item, time = time, house = HOUSE, char = KAL }
    for key, value in pairs(fields or {}) do record[key] = value end
    return record
end
local serial = 0
local function Craft(item, time, units, each)
    serial = serial + 1
    return Rec("craft", item, time, { id = serial, units = units, crafts = units, name = NAMES[item],
        spent = { copper = units * each, about = false, parts = { { item = LEATHER, n = 10 * units, copper = units * each } } } })
end
local function List(item, time, id, price)
    return Rec("list", item, time, { units = 1, price = price, duration = 3, deposit = 720, auction = id, auctions = { id },
        several = false, posted = 1 })
end
local function Sold(item, time, price, cost)
    local cut = math.floor(price * 0.05)
    return Rec("sold", item, time, { units = 1, price = price, cut = cut, deposit = 720, received = price - cut + 720,
        cost = cost, costAbout = false, daysLeft = 30 })
end
-- The Belt earned more than the Cap.
local function TwoItems()
    return { Craft(BELT, T0, 2, 5000), List(BELT, T0 + HOUR, 11, 20000), Sold(BELT, T0 + 5 * HOUR, 20000, 5000),
        Craft(CAP, T0, 1, 4000), List(CAP, T0 + HOUR, 12, 9000), Sold(CAP, T0 + 6 * HOUR, 9000, 4000) }
end

-- opts: records, family, clock (ms a call of Step costs; without it the client has no clock)
local function load(records, opts)
    opts = opts or {}
    _G.LazyProfHistory = { version = 1, records = records or {}, costs = {}, paid = {} }
    local env = W.load(opts.family or "forever")
    local addon = env.addon
    env.now = T0 + 30 * DAY
    _G.LibStub = function() return { NewAddon = function(_, a) return a end, Open = function() end } end
    _G.GetBuildInfo = function() return "1.60.1", "1", "", 16001 end
    _G.strlower = string.lower
    local debug, enabled, print = addon.Debug, addon.IsDebugEnabled, addon.Print
    local recalculate, display = addon.Recalculate, addon.UpdateDisplay
    assert(loadfile("Core/Init.lua"))("LazyProf", addon)
    addon.Debug, addon.IsDebugEnabled, addon.Print = debug, enabled, print
    addon.Recalculate, addon.UpdateDisplay = recalculate, display
    addon.SaleValue.OnItemInfo = function() return false end
    env.names = {}
    for id, name in pairs(NAMES) do env.names[id] = name end
    addon.Client.GetItemInfo = function(_, id)
        local name = env.names[id]
        if name then return name, "link" .. id, nil, nil, nil, nil, nil, nil, nil, "icon" .. id end
    end
    env.opened, env.steps = 0, 0
    local L = addon.HistoryLedger
    local open, step = L.Open, L.Step
    L.Open = function(rows, o) env.opened, env.options = env.opened + 1, o; return open(rows, o) end
    L.Step = function(run)
        env.steps = env.steps + 1
        env.clock = (env.clock or 0) + (opts.clock or 0)
        return step(run)
    end
    _G.debugprofilestop = opts.clock and function() return env.clock or 0 end or nil
    addon.History:Open()
    return env
end
local function docked(env)
    env.open = true
    env.window:Update(W.path())
    env.ui.fire(env.window.tabs.buttons[4], "OnClick")
    return env.window
end
local function names(window)
    local list = {}
    for i, row in ipairs(window.list.rows) do list[i] = row.desc.text end
    return table.concat(list, ",")
end
local function chosen(window)
    for _, row in ipairs(window.list.rows) do if row.desc.selected then return row.desc.text end end
end
local function row(window, name)
    for _, r in ipairs(window.list.rows) do if r.desc.text == name then return r end end
end
local function top(frame) return frame.points[1][5] end
local function shown(window) return window.frame.shown and window.tab == "history" end
local function titles(t)
    local list = {}
    for i, column in ipairs(t.columns) do list[i] = t.cells[i].text.text end
    return table.concat(list, "|")
end
-- A value as text: what of the settings changed?
local function flat(value, skip)
    if type(value) ~= "table" then return tostring(value) end
    local keys, parts = {}, {}
    for key in pairs(value) do if key ~= skip then keys[#keys + 1] = tostring(key) end end
    table.sort(keys)
    for i, key in ipairs(keys) do
        local v = value[key]
        if v == nil then v = value[tonumber(key)] end
        parts[i] = key .. "=" .. flat(v)
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

T.section("two items: boxes, list, the first one chosen", function()
    local env = load(TwoItems())
    local window = docked(env)
    local head, panel = window.historyHead, window.historyPanel
    T.eq("the tab", window.tab, "history")
    T.check("its words", head.shown and head.title.text == "Crafted and put up for sale"
        and head.house.text == HOUSE .. ", all your characters", head.house.text)
    T.check("the leveling top is gone", not window.targetRow.shown and not window.moreBtn.shown
        and not window.costBlock.shown and not window.status.shown)
    T.check("three boxes", head.figures.shown and #head.sums.boxes == 3, #head.sums.boxes)
    T.eq("the titles, the names' too", titles(head.titles), "Item|Sold|Usual price|Came back|Earned")
    T.eq("two rows, the most earned first", names(window), "Belt,Cap")
    T.eq("the first is chosen", chosen(window), "Belt")
    T.check("its panel", panel.shown and panel.name.text == "Belt" and panel.icon.texture == "icon1")
    local cells = panel.facts.rows[1]
    T.check("the counts on top of the figures", cells.desc.kind == "cells" and cells.cells[1].number.text == "2"
        and cells.cells[1].word.text == "Crafted", cells.desc.kind)
    T.check("no mark: earned next", panel.data.marks == nil and panel.facts.rows[2].desc.lead == "Earned"
        and panel.facts.rows[3].desc.kind == "sep")
    T.check("the listings", #panel.list.rows > 0 and panel.list.rows[1].desc.layout == "story")
    T.check("the foot", head.foot.text:find("6 of 10,000 records", 1, true) ~= nil, head.foot.text)
    T.check("the list is as tall as its rows, the panel under it",
        -top(panel) >= window.historyPlace.listTop + window.list.content:GetHeight())
    T.check("the panel ends in the window", -top(panel) + panel:GetHeight() <= window.frame:GetHeight() - 20,
        -top(panel) + panel:GetHeight() .. " of " .. window.frame:GetHeight())

    local opened, at, scroll = env.opened, top(panel), window.list.frame:GetVerticalScroll()
    env.ui.fire(row(window, "Cap"), "OnClick", "LeftButton")
    T.eq("a click on the second: its panel", panel.name.text, "Cap")
    T.eq("and its band", chosen(window), "Cap")
    T.eq("the list as it was", names(window), "Belt,Cap")
    T.check("nothing moved", top(panel) == at and window.list.frame:GetVerticalScroll() == scroll)
    T.eq("and nothing worked out again", env.opened, opened)
    for _, key in ipairs({ "crafts", "materials", "listings" }) do
        env.ui.fire(panel.switch.buttons[key], "OnClick")
        T.eq(key .. ": the table", window.historyUi.view, key)
        T.eq(key .. ": its titles", titles(panel.titles), (function()
            local list = {}
            for i, column in ipairs(panel.data.titles) do list[i] = column.text end
            return table.concat(list, "|")
        end)())
        T.check(key .. ": rows", #panel.list.rows > 0)
        T.eq(key .. ": the panel stays", top(panel), at)
    end
end)

T.section("the marks under the counts, what a sale earned beside the sum", function()
    local cheap = List(BELT, T0 + 8 * HOUR, 13, 5100)
    cheap.cost = { low = 5000, high = 5000, about = false }
    local records = TwoItems()
    records[7], records[8] = Sold(BELT, T0 + 9 * HOUR, 20000, 5000), cheap
    local env = load(records)
    local rows = docked(env).historyPanel.facts.rows
    T.check("one line, in orange", rows[2].desc.kind == "line" and rows[2].text.text == "1 listed under cost"
        and rows[2].desc.color == env.addon.HistoryView.ORANGE, rows[2].text.text)
    T.check("a sale", rows[3].desc.lead == "Earned" and rows[3].desc.text .. rows[3].desc.after == "2g 80s  (1g 40s a sale)",
        rows[3].desc.text .. tostring(rows[3].desc.after))
end)

T.section("the sort is kept, nothing else is", function()
    local env = load(TwoItems())
    local window = docked(env)
    local profile = env.addon.db.profile
    local before = flat(profile, "history")
    local cells = window.historyHead.titles.cells
    window.historyHead.titles.cells[1]:GetScript("OnClick")(cells[1])
    T.eq("by name", profile.history.sort .. " " .. names(window), "item Belt,Cap")
    cells[1]:GetScript("OnClick")(cells[1])
    T.eq("again: the other way round", tostring(profile.history.reversed) .. " " .. names(window), "true Cap,Belt")
    cells[5]:GetScript("OnClick")(cells[5])
    T.eq("another title starts its own way", profile.history.sort .. " " .. tostring(profile.history.reversed) .. " "
        .. names(window), "earned false Belt,Cap")
    env.ui.fire(row(window, "Cap"), "OnClick", "LeftButton")
    env.addon.HistoryTab:OnFind(window, "bel")
    T.eq("the search", names(window), "Belt")
    T.eq("the chosen one is not in it: the first", window.historyPanel.name.text, "Belt")
    env.addon.HistoryTab:OnFind(window, "zzz")
    T.check("nothing found: a line, no panel, the search box stays", not window.historyPanel.shown
        and window.historyHead.figures.shown and #window.list.rows == 1)
    env.addon.HistoryTab:OnFind(window, "")
    T.eq("cleared", names(window), "Belt,Cap")
    env.addon.HistoryTab:OnView(window, "crafts")
    T.eq("nothing else of the settings moved", flat(profile, "history"), before)
end)

T.section("no records, no auction house", function()
    local env = load({})
    local window = docked(env)
    T.eq("one grey line", names(window), "Nothing here yet. Items you craft and put up for sale show here.")
    T.check("no boxes, no panel", not window.historyHead.figures.shown and not window.historyPanel.shown)
    T.eq("no foot", window.historyHead.foot.text, "")
    env = load(TwoItems())
    env.house = false
    window = docked(env)
    T.check("no key: a line, no figures", #window.list.rows == 1 and not window.historyHead.figures.shown
        and window.list.rows[1].desc.kind == "line", names(window))
    T.eq("and no ledger", env.opened, 0)
    env.house = "eu-pvp Alliance"
    window:Refresh()
    T.check("the empty list ends over the foot", window.historyHead.foot.text ~= "" and window.historyPlace.bottom >= 12 + 12
        and -top(window.list.frame) + window.list.frame.height <= window.frame:GetHeight() - window.historyPlace.bottom,
        -top(window.list.frame) + window.list.frame.height)
    env.house = "eu-pvp Alliance"
    window:Refresh()
    T.eq("another house: nothing of this one", names(window), "Nothing here yet. Items you craft and put up for sale show here.")
    env.house = HOUSE
    window:Refresh()
    T.eq("back: its items", names(window), "Belt,Cap")
end)

T.section("what the ledger is given", function()
    local records = TwoItems()
    records[1].char = "Player-1-OTHER"
    local env = load(records)
    LazyProfHistory.since = { [KAL] = T0 - DAY, ["Player-1-OTHER"] = T0 - 2 * DAY }
    docked(env)
    local o, C = env.options, env.addon.Constants
    T.check("house and now", o.house == HOUSE and o.now == env.now)
    T.check("since of every character", o.since[KAL] == T0 - DAY and o.since["Player-1-OTHER"] == T0 - 2 * DAY)
    T.eq("no oldest while the store is not full", o.oldest, nil)
    T.check("the constants as they are", o.mailLife == C.HISTORY_MAIL_LIFE and o.moneyDelay == C.HISTORY_MONEY_DELAY
        and o.slack == C.HISTORY_RETURN_SLACK and o.steps == C.HISTORY_JOINT_STEPS)
    env = load(records)
    env.addon.History.MOST_RECORDS = 6
    docked(env)
    T.eq("a full store: the time of its oldest", env.options.oldest, T0)
    env = load(records)
    LazyProfHistory.lost = true
    docked(env)
    T.eq("one that was full: too", env.options.oldest, T0)
end)

T.section("what he has now, without what is at auction", function()
    local env = load(TwoItems())
    env.stock = { [BELT] = 9 }
    env.stockSources = { [BELT] = { bags = 2, bank = 1, mail = 1, auctions = 2, alts = { Alt = { bags = 0, auctions = 3 } } } }
    local window = docked(env)
    local text = {}
    for i, cell in ipairs(window.historyPanel.data.cells) do text[i] = cell.number .. " " .. cell.word .. " " .. (cell.note or "") end
    text = table.concat(text, " ")
    T.check("4 of 9", text:find("4") ~= nil and not text:find("9"), text)
end)

T.section("the ledger is worked out only for the tab, and only when the records moved", function()
    local env = load(TwoItems())
    env.open = true
    local window = env.window
    window:Update(W.path())
    window:Render()
    T.eq("on Crafts: not at all", env.opened, 0)
    T.check("no frames either", window.historyHead == nil)
    env.ui.fire(window.tabs.buttons[4], "OnClick")
    window:Render()
    window:Refresh()
    T.eq("once for several redraws", env.opened, 1)
    env.addon.History:Touch()
    T.eq("a change draws nothing by itself", env.opened, 1)
    window:Refresh()
    T.eq("again at the next redraw", env.opened, 2)
    env.ui.fire(window.tabs.buttons[2], "OnClick")
    T.check("another tab: its frames go", not window.historyHead.shown and not window.historyPanel.shown)
    env.addon.History:Add(Craft(BOOTS, T0, 1, 100))
    window:Refresh()
    T.eq("a record while it is hidden: nothing", env.opened, 2)
end)

T.section("the history alone: no profession, no plan", function()
    local env = load(TwoItems())
    local window, ui = env.window, env.ui
    window.shoppingPath = W.path()
    local path, rows = window.shoppingPath, window:MerchantRows()
    window:OpenHistory()
    T.eq("its mode", window.mode, "history")
    T.check("shown", shown(window))
    T.eq("one tab", table.concat(window:ShownTabs(), ","), "history")
    local buttons = {}
    for i, button in ipairs(window.tabs.buttons) do if button.shown then buttons[#buttons + 1] = i end end
    T.eq("one button", table.concat(buttons, ","), "4")
    T.eq("title", window.frame.title.text, "LazyProf")
    T.eq("nothing planned", env.calls.plan or 0, 0)
    T.eq("nor recalculated", #env.recalcs, 0)
    T.check("the merchant panel's list as before", window.shoppingPath == path
        and #window:MerchantRows() == #rows and window.shoppingSource == nil)
    T.check("undocked", window.frame.points[1][2] == UIParent)
    T.check("no profession picker", not window.planRow.shown and not window.targetRow.shown)
    T.eq("the items", names(window), "Belt,Cap")

    ui.event("PLAYER_REGEN_DISABLED")
    ui.combat = true
    T.check("combat hides it", not window.frame.shown)
    window:OpenHistory()
    T.check("and it does not open in combat", not window.frame.shown)
    ui.combat = false
    ui.event("PLAYER_REGEN_ENABLED")
    T.check("after it: back", shown(window) and window.mode == "history")

    window:OnProfessionClosed()
    window:HideLive()
    T.check("a profession that goes does not touch it", shown(window) and window.mode == "history")

    window.frame:Hide()   -- (what Escape does)
    T.check("Escape closes it", not window.frame.shown and window.mode == nil)
    window:OpenHistory()
    T.check("and it opens again", shown(window))
    ui.fire(window.frame.closeBtn, "OnClick")
    T.check("its X", not window.frame.shown and window.mode == nil and not window.frame.userClosed)

    window:OpenHistory()
    env.open = true
    window:OnProfessionOpened()
    T.eq("a profession opens: until its path is there nothing changes", window.mode, "history")
    window:Update(W.path())
    T.eq("then live", window.mode, "live")
    T.eq("four tabs", table.concat(window:ShownTabs(), ","), "path,shopping,profit,history")
    T.eq("on the tab chosen last", window.tab, "path")
    T.check("docked", window.frame.points[1][2] ~= UIParent)
    T.check("without the history's frames", not window.historyHead.shown and not window.historyPanel.shown)
    env.open = false
    window:OnProfessionClosed()
    T.check("it closes: gone", not window.frame.shown)
    window:OpenPlanning("tailoring")
    T.check("planning as before", window.mode == "planning" and window.planRow.shown and window.tab == "path")
end)

T.section("over a docked window he closed", function()
    local env = load(TwoItems())
    local window = env.window
    env.open = true
    window:Update(W.path())
    env.ui.fire(window.frame.closeBtn, "OnClick")
    window:OpenHistory()
    T.check("alone", shown(window) and window.mode == "history")
    window:Update(W.path())
    T.eq("a new plan for the open profession does not take it away", window.mode, "history")
    env.ui.fire(window.frame.closeBtn, "OnClick")
    window:Update(W.path())
    T.check("closed: the docked window stays closed", not window.frame.shown and window.mode == "live")
end)

T.section("with a window on screen only the tab changes", function()
    local env = load(TwoItems())
    local window = env.window
    env.open = true
    window:Update(W.path())
    window:OpenHistory()
    T.check("docked, on the tab", window.mode == "live" and shown(window) and window.frame.points[1][2] ~= UIParent)
    T.eq("nothing planned", (env.calls.plan or 0) + #env.recalcs, 0)
    T.eq("not a click on a tab: not remembered", env.addon.CharStore:Get().lastTab, nil)
    env = load(TwoItems())
    window = env.window
    window:OpenPlanning("tailoring")
    local plans = env.calls.plan
    window:OpenHistory()
    T.check("planning stays planning", window.mode == "planning" and shown(window) and env.calls.plan == plans)
end)

T.section("item data that comes later: one redraw", function()
    local env = load(TwoItems())
    env.names[CAP] = nil
    local window = docked(env)
    T.check("without a name", names(window):find("Cap", 1, true) ~= nil or names(window):find("Item 2", 1, true) ~= nil, names(window))
    local asked = 0
    env.addon.ScheduleIconRedraw = function() asked = asked + 1 end
    env.addon:OnItemInfoReceived(nil, 77, true)
    T.eq("another item: nothing", asked, 0)
    env.addon:OnItemInfoReceived(nil, BELT, true)
    T.eq("one that is drawn: nothing", asked, 0)
    env.names[CAP] = "Cap"
    env.addon:OnItemInfoReceived(nil, CAP, true)
    T.eq("the one it waits for: one redraw", asked, 1)
    env.ui.fire(window.tabs.buttons[1], "OnClick")
    env.addon:OnItemInfoReceived(nil, CAP, true)
    T.eq("not on another tab", asked, 1)
end)

T.section("a long history: in slices", function()
    local env = load(TwoItems(), { clock = 5 })   -- two items a slice of 8 ms
    local records = env.addon.History:Records()
    for id = 20, 27 do
        records = { Craft(id, T0, 1, 100), List(id, T0 + HOUR, 100 + id, 500) }
        for _, record in ipairs(records) do env.addon.History:Add(record) end
    end
    local window = docked(env)
    T.eq("meanwhile a line", names(window), "Reading your history ...")
    T.check("no figures", not window.historyHead.figures.shown and not window.historyPanel.shown)
    T.eq("opened once", env.opened, 1)
    local steps, redraws, render = env.steps, 0, window.Render
    window.Render = function(...) redraws = redraws + 1; return render(...) end
    T.eq("two steps a slice", steps, 2)
    env.ui.runTimers()
    T.eq("one slice a frame", env.steps, steps + 2)
    window:Refresh()
    T.eq("a redraw meanwhile starts nothing", env.opened .. " " .. env.steps, "1 " .. steps + 2)
    redraws = 0
    for _ = 1, 20 do env.ui.runTimers() end
    T.eq("one redraw when done", redraws, 1)
    T.eq("all items", #window.list.rows, 10)
    T.eq("of one ledger", env.opened, 1)

    env.addon.History:Touch()
    window:Refresh()
    T.eq("a change: the old figures stand", #window.list.rows, 10)
    env.ui.fire(window.tabs.buttons[1], "OnClick")
    steps = env.steps
    for _ = 1, 5 do env.ui.runTimers() end
    T.eq("hidden: it stops", env.steps, steps)
    env.ui.fire(window.tabs.buttons[4], "OnClick")
    env.ui.combat = true
    steps = env.steps
    env.ui.runTimers()
    T.eq("in combat: it stops", env.steps, steps)
    env.ui.combat = false
    window:Refresh()
    for _ = 1, 20 do env.ui.runTimers() end
    T.eq("then it is done", window.historyLedger.stamp, env.addon.History:Stamp())
end)

T.section("a listing that runs out while the ledger is kept", function()
    local posted = T0 + 30 * DAY - HOUR
    local env = load({ Craft(BELT, T0, 1, 5000), List(BELT, posted, 11, 20000) })
    local window = docked(env)
    local function told()
        local panel, parts = window.historyPanel, {}
        local function take(value)
            if type(value) == "table" then for _, v in pairs(value) do take(v) end
            elseif type(value) == "string" then parts[#parts + 1] = value end
        end
        for _, r in ipairs(panel.facts.rows) do take(r.desc) end
        for _, r in ipairs(panel.list.rows) do take(r.desc) end
        return table.concat(parts, " ")
    end
    T.check("up", told():find("Listed now", 1, true) and told():find("listed until", 1, true), told())
    local opened = env.opened
    env.now = posted + DAY - 1
    window:Refresh()
    T.eq("a second before its end: kept", env.opened, opened)
    env.now = posted + DAY
    env.ui.fire(window.tabs.buttons[1], "OnClick")
    T.eq("on another tab: nothing", env.opened, opened)
    env.ui.fire(window.tabs.buttons[4], "OnClick")
    T.eq("back on it: worked out again", env.opened, opened + 1)
    T.check("ended", not told():find("Listed now", 1, true) and not told():find("listed until", 1, true)
        and told():find("ended", 1, true), told())
    env.now = env.now + 9 * DAY
    window:Refresh()
    T.eq("nothing up any more: kept", env.opened, opened + 1)
end)

T.section("a hidden window works nothing out", function()
    local env = load(TwoItems())
    local window = docked(env)
    env.ui.fire(window.frame.closeBtn, "OnClick")
    T.check("closed with its X", not window.frame.shown)
    for id = 30, 32 do
        env.addon.History:Add(Craft(id, T0, 1, 100))
        window:Update(W.path())
    end
    T.eq("closed: records and plans open nothing", env.opened, 1)
    env.addon.History:Add(Craft(BOOTS, T0, 1, 100))
    env.addon.History:Add(List(BOOTS, T0 + HOUR, 77, 500))
    env.shell:ResetClosed()   -- (the profession window opens again)
    window:OnProfessionOpened()
    window:Update(W.path())
    T.check("opened again: filled", shown(window) and names(window):find("Boots", 1, true) ~= nil, names(window))
    T.eq("by one ledger", env.opened, 2)

    env.ui.event("PLAYER_REGEN_DISABLED")
    env.ui.combat = true
    env.addon.History:Touch()
    window:Update(W.path())
    window:Refresh()
    T.eq("in combat: nothing", env.opened, 2)
    env.ui.combat = false
    env.ui.event("PLAYER_REGEN_ENABLED")
    T.check("after it: back and up to date", shown(window) and env.opened == 3
        and window.historyLedger.stamp == env.addon.History:Stamp(), env.opened)

    -- The first show of all is filled by the redraw at its show.
    env = load(TwoItems())
    env.window:OpenHistory()
    T.check("the history alone: filled at once", names(env.window) == "Belt,Cap" and env.window.historyHead.figures.shown
        and env.window.historyPanel.shown, names(env.window))
    T.eq("by one ledger", env.opened, 1)
    env = load(TwoItems())
    env.addon.CharStore:Get().lastTab = "history"
    env.window.chosenTab = "history"
    env.open = true
    env.window:Update(W.path())
    T.check("docked, first shown on the tab: filled", shown(env.window) and names(env.window) == "Belt,Cap"
        and env.window.historyPanel.shown and env.opened == 1, names(env.window))
end)

T.section("a ledger in work when the window is hidden", function()
    local records = TwoItems()
    for id = 20, 27 do
        records[#records + 1] = Craft(id, T0, 1, 100)
        records[#records + 1] = List(id, T0 + HOUR, 100 + id, 500)
    end
    local env = load(records, { clock = 5 })
    local window = docked(env)
    env.ui.fire(window.frame.closeBtn, "OnClick")
    local steps = env.steps
    window:Update(W.path())
    for _ = 1, 5 do env.ui.runTimers() end
    T.eq("not gone on with", env.steps, steps)
    env.shell:ResetClosed()   -- (the profession window opens again)
    window:OnProfessionOpened()
    window:Update(W.path())
    for _ = 1, 20 do env.ui.runTimers() end
    T.check("shown again: done, from where it stood", #window.list.rows == 10 and env.opened == 1, env.opened)
end)

T.section("the other recipes panel waits for its icons on this tab too", function()
    local env = load(TwoItems())
    local window = docked(env)
    env.addon.OtherRecipes = env.addon.OtherRecipes or {}
    env.addon.OtherRecipes.WaitsForIcon = function(_, id) return id == 555 end
    T.check("its item", window:WaitsForIcon(555) == true)
    T.check("not another", not window:WaitsForIcon(556))
end)

T.section("the bags change while a recalculation is on its way", function()
    local env = load(TwoItems())
    local window = env.window
    window:OpenHistory()
    local redraws, render = 0, window.Render
    window.Render = function(...) redraws = redraws + 1; return render(...) end
    env.addon:ScheduleRecalculation("test")
    env.addon:RefreshShoppingList()
    T.eq("the history alone: drawn, that recalculation does not", redraws, 1)
end)

T.section("/lp history and the profession list", function()
    for _, family in ipairs({ "forever", "classic" }) do
        local env = load(TwoItems(), { family = family })
        local addon, opened = env.addon, 0
        addon.GuideWindow.OpenHistory = function() opened = opened + 1 end
        addon:SlashCommand("history")
        local forever = family == "forever"
        T.eq(family .. ": /lp history", opened, forever and 1 or 0)
        if not forever then T.eq("classic: says so", env.printed, "history is not available on this client") end
        addon.configRegistered = nil
        addon:SlashCommand("")
        T.check(family .. ": the commands name it", env.printed:find("/lp history", 1, true) ~= nil, env.printed)
        addon.Professions.Get = addon.Professions.Get or function() end
        addon.Utils.AddCombatLockdown = addon.Utils.AddCombatLockdown or function() end
        assert(loadfile("Modules/UI/ProfessionBrowser.lua"))("LazyProf", addon)
        local browser = addon.ProfessionBrowser
        browser:Toggle()
        T.check("typed as a command, with no button to stand at: in the middle of the screen",
            browser.frame:IsShown() and #browser.frame.points == 1 and browser.frame.points[1][1] == "CENTER", #browser.frame.points)
        browser:Hide()
        browser:Initialize()
        T.eq(family .. ": a line in the list", browser.historyRow ~= nil, forever)
        T.eq(family .. ": the list's height", browser.frame:GetHeight(), (forever and 11 or 10) * 24 + 16)
        if forever then
            opened = 0
            T.eq("its word", browser.historyRow.text.text, "History")
            browser.frame:Show()
            env.ui.fire(browser.historyRow, "OnClick")
            T.check("a click opens the history and closes the list", opened == 1 and not browser.frame.shown)
        end
    end
    local env = load(TwoItems(), { family = "classic" })
    env.window:OpenHistory()
    T.check("Classic has no such window", env.window.frame == nil)
end)

T.section("at the smallest size", function()
    local env = load(TwoItems())
    local window = docked(env)
    env.ui.wrapped = true
    window.frame:SetSize(460, 660)
    window:Render()
    local panel = window.historyPanel
    T.check("the panel ends in the window", -top(panel) + panel:GetHeight() <= 660 - 20, -top(panel) + panel:GetHeight())
    T.eq("room for the search", window.historyHead.find.frame:GetWidth(), 190)
    env.ui.wrapped = nil
end)

-- The three blocks ---------------------------------------------------------------------
-- `count` items with everything the story can tell: listings, sales, returns whose listing
-- is not known, one that is up under its cost (the sales were read last: rows of one line on top). times: how much dearer; about: every cost an
-- estimate.
local function Stories(count, times, about)
    times = times or 1
    local now, records = T0 + 30 * DAY, {}
    local function add(record) records[#records + 1] = record end
    for i = 1, count do
        local item, at = 100 + i, T0 + 28 * DAY
        NAMES[item] = "Item " .. string.char(64 + i)
        local made = Craft(item, at, 12, 5000 * times)
        made.spent.about = about or false
        add(made)
        for k = 1, 5 do add(List(item, at + k * 60, i * 100 + k, 20000 * times + k * 100)) end
        for k = 1, 4 do
            local sale = Sold(item, now - 1800 + k * 60, 20000 * times + k * 100, 5000 * times)
            sale.costAbout = about or false
            add(sale)
        end
        for k = 1, 2 do add(Rec("expired", item, at + (25 + k) * HOUR, { units = 1, daysLeft = 30 })) end
        local up = List(item, now - HOUR, i * 100 + 50, 5100 * times)
        up.cost = { low = 5000 * times, high = 5000 * times, about = false }
        add(up)
    end
    return records
end
local function sized(records, width, height, opts)
    local env = load(records, opts)
    env.ui.wrapped = true
    env.stock = { [101] = 2 }
    local window = docked(env)
    window.frame:SetSize(width, height)
    window:Render()
    return env, window
end
-- Where a block stands: from the top of the window's body to its first and last unit.
local function span(block) return top(block) and -top(block), -top(block) + block:GetHeight() end
local function place(block) return table.concat({ span(block) }, "-") end
-- The rows of the table that show whole.
local function wholeRows(list)
    local room, n = list.frame:GetHeight(), 0
    for _, r in ipairs(list.rows) do
        if -r.points[1][5] + r:GetHeight() <= room then n = n + 1 end
    end
    return n
end
local function range(list) return math.max(0, list.content:GetHeight() - list.frame:GetHeight()) end
-- Everything of the item's block that a tab must not move.
local function still(window)
    local head, panel, parts = window.historyHead, window.historyPanel, {}
    for _, frame in ipairs({ head.sales, head.items, head.titles, head.find.frame, window.list.frame, panel, panel.facts.frame,
        panel.switch.frame, panel.tableBox, panel.hover, panel.titles, panel.list.frame }) do
        local p = frame.points[1]
        parts[#parts + 1] = table.concat({ #frame.points, p[1], p[3], tostring(p[4]), tostring(p[5]), frame.width, frame.height }, ",")
    end
    return table.concat(parts, " ")
end
-- The parts in their places: nothing over something else, every block in the window.
local function sound(what, window)
    local head, panel = window.historyHead, window.historyPanel
    local salesTop, salesEnd = span(head.sales)
    local itemsTop, itemsEnd = span(head.items)
    local panelTop, panelEnd = span(panel)
    local W1, H = window.frame:GetWidth(), window.frame:GetHeight()
    T.eq(what .. ": 8 between the blocks", (itemsTop - salesEnd) .. " " .. (panelTop - itemsEnd), "8 8")
    T.eq(what .. ": the item's reaches the foot", panelEnd, H - window.historyPlace.bottom)
    for _, block in ipairs({ head.sales, head.items, panel }) do
        T.check(what .. ": 6 of stone beside", block.points[1][4] == 6 and block:GetWidth() == W1 - 12)
    end
    local lowest = salesTop
    for _, box in ipairs(head.sums.boxes) do lowest = math.max(lowest, -box.frame.points[1][5] + box.frame:GetHeight()) end
    for i = 1, #head.sums.cost.footnotes do
        local note = head.sums.footnotes[i]
        lowest = math.max(lowest, -note.points[1][5] + note:GetStringHeight())
    end
    T.eq(what .. ": the sums end 4 before their block does", salesEnd - lowest, 4)
    local listTop = -top(window.list.frame)
    T.eq(what .. ": band, titles, list", (-top(head.titles) - itemsTop) .. " " .. (listTop + top(head.titles)) .. " "
        .. (itemsEnd - listTop - window.list.frame:GetHeight()), "24 33 2")
    -- The item's block, from its own top.
    local factsEnd = select(2, span(panel.facts.frame))
    local boxTop, boxEnd = span(panel.tableBox)
    local tabsFoot = -panel.switch.frame.points[1][5]
    T.eq(what .. ": the information under the band", -top(panel.facts.frame), 28)
    T.check(what .. ": the tabs under the information", tabsFoot - panel.switch.height >= factsEnd and tabsFoot - 32 >= factsEnd,
        tabsFoot .. " " .. factsEnd)
    T.eq(what .. ": the tabs 3 over the table's edge", tabsFoot - boxTop, 3)
    T.eq(what .. ": 6 under the table", panel:GetHeight() - boxEnd, 6)
    T.check(what .. ": the rows inside the table's frame",
        select(2, span(panel.list.frame)) == panel.tableBox:GetHeight() - 3, select(2, span(panel.list.frame)))
    -- (Room for four rows of one line; how many show whole depends on their second lines.)
    T.check(what .. ": the table has the room of four rows", panel.list.frame:GetHeight() >= 4 * 22, panel.list.frame:GetHeight())
    if panel.data.view == "listings" then
        T.check(what .. ": four whole rows of the listings", wholeRows(panel.list) >= math.min(4, #panel.list.rows), wholeRows(panel.list))
    end
    -- (What is written begins clear of the frames: under the band's text, over the rows' own.)
    local function begins(text, parent) return text.points[1][4] + (parent and parent.points[1][4] or 0) end
    T.eq(what .. ": the first title under the band's", begins(head.titles.cells[1].text, head.titles), begins(head.title))
    for i = 1, #head.sums.cost.footnotes do
        local note = head.sums.footnotes[i]
        T.check(what .. ": footnote " .. i .. " too, inside the block", begins(note) == begins(head.title)
            and begins(note) + note:GetWidth() <= W1 - 12)
    end
    if panel.titles.shown and panel.list.rows[1] and panel.list.rows[1].text then
        T.eq(what .. ": the table's title over its rows' names", begins(panel.titles.cells[1].text, panel.titles),
            panel.list.rows[1].icon.shown and 7 or begins(panel.list.rows[1].text, panel.list.frame))
    end
    T.check(what .. ": the information at least 54", panel.facts.frame:GetHeight() >= 54)
end
-- What is drawn wider than its room, in the information and the lists.
local function cut(window)
    local found = {}
    local function fits(text, room, what)
        if text:GetUnboundedStringWidth() > room + 0.01 then
            found[#found + 1] = what .. " '" .. text.text .. "' " .. text:GetUnboundedStringWidth() .. " in " .. room
        end
    end
    local function words(text, room, what)
        for word in tostring(text.text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "XX"):gmatch("%S+") do
            if #word * 6 > room then found[#found + 1] = what .. " " .. word end
        end
    end
    local facts = window.historyPanel.facts
    for _, r in ipairs(facts.rows) do
        if r.desc.kind == "cells" then
            local last = r.cells[#r.desc.cells]
            if last.number.points[1][4] + last.number.width + 6 > r:GetWidth() + 0.01 then found[#found + 1] = "cells" end
            for i = 1, #r.desc.cells do
                local cell = r.cells[i]
                fits(cell.number, cell.number.width, "number")
                fits(cell.word, cell.word.width, "word")
                if cell.note.shown then words(cell.note, cell.note.width, "note") end
            end
        elseif r.desc.kind == "line" then
            if r.desc.wrap then words(r.text, r.text.width, "line") else fits(r.text, r.text.width, "text") end
            if r.desc.lead then fits(r.lead, r.desc.leadWidth, "label") end
            if r.desc.after then
                fits(r.after, r.after.width, "after")
                if r.after.points[1][4] + r.after.width > r:GetWidth() then found[#found + 1] = "after leaves the row" end
            end
        end
    end
    for _, list in ipairs({ window.list, window.historyPanel.list }) do
        for _, r in ipairs(list.rows) do
            local kind = r.desc.kind == "entry" and "entry" or r.desc.layout
            local widths, used = kind and list.columnWidths[kind], 0
            for i, col in ipairs(widths and (r.cols or r.cells) or {}) do
                if widths[i] then
                    used = used + widths[i]
                    if kind == "story" and i == 3 then words(col, widths[i], "story") else fits(col, widths[i], kind) end
                end
            end
            if widths and used > r:GetWidth() then found[#found + 1] = kind .. " columns " .. used .. " of " .. r:GetWidth() end
        end
    end
    return table.concat(found, "; ")
end
local MEASURED = {}
local function measured(what, window)
    local head, panel = window.historyHead, window.historyPanel
    MEASURED[#MEASURED + 1] = string.format("%-34s sales %s, items %s (list %d), item %s = %d, information %d of %d, table rows %d (%d)",
        what, place(head.sales), place(head.items), window.list.frame:GetHeight(), place(panel), panel:GetHeight(),
        panel.facts.frame:GetHeight(), panel.facts.content:GetHeight(), wholeRows(panel.list), panel.list.frame:GetHeight())
end

T.section("three blocks at 600 x 811", function()
    local _, window = sized(Stories(8), 600, 811)
    local head, panel = window.historyHead, window.historyPanel
    measured("600 x 811, 8 items", window)
    sound("8 items", window)
    T.eq("all sales", place(head.sales), "28-136")
    T.eq("the items, all eight", place(head.items) .. " " .. range(window.list), "144-381 0")
    T.eq("the item", place(panel), "389-787")
    T.eq("all of the information shows", range(panel.facts), 0)
    T.check("five rows of the table", wholeRows(panel.list) >= 5, wholeRows(panel.list))
    T.eq("nothing cut", cut(window), "")
    T.check("each with its band and edge", head.sales.style == "block" and head.items.style == "block" and panel.style == "blockGold"
        and head.sales.band.shown and head.items.band.shown and panel.band.shown and panel.tableBox.style == "table")
    T.eq("its heading", head.itemsTitle.text, "Items")
    T.check("the chosen row in gold", window.list.rows[1].desc.selected and window.list.rows[1].desc.selectedStyle == "gold")
    T.check("only the chosen tab over the table's edge", panel.switch.buttons.listings:GetFrameLevel() > panel.tableBox:GetFrameLevel()
        and panel.switch.buttons.crafts:GetFrameLevel() < panel.tableBox:GetFrameLevel()
        and panel.switch.buttons.materials:GetFrameLevel() > panel:GetFrameLevel())
    T.check("the search in the band", head.find.frame:GetWidth() == 190 and head.find.frame.points[1][1] == "RIGHT"
        and -head.find.frame.points[1][5] == 144 + 13)

    _, window = sized(Stories(1), 600, 811)
    measured("600 x 811, 1 item", window)
    sound("1 item", window)
    T.eq("1 item: the blocks", place(window.historyHead.items) .. " " .. place(window.historyPanel), "144-227 235-787")
    T.eq("1 item: all of the information", range(window.historyPanel.facts), 0)

    _, window = sized(Stories(20), 600, 811)
    measured("600 x 811, 20 items", window)
    sound("20 items", window)
    T.eq("20 items: the item keeps 384", place(window.historyPanel), "403-787")
    T.check("20 items: eight whole rows, the rest scrolls", wholeRows(window.list) == 8 and range(window.list) > 0, wholeRows(window.list))
    -- (Four, not five: "since 23 Dec (about 14 a week)" under Sold takes a second line, so the
    -- information is 12 higher than with notes of one line, and the table 12 lower.)
    T.check("20 items: the information whole, four rows of the table", range(window.historyPanel.facts) == 0
        and wholeRows(window.historyPanel.list) >= 4, wholeRows(window.historyPanel.list))
end)

T.section("three blocks at the smallest size", function()
    for _, count in ipairs({ 1, 8, 20 }) do
        local _, window = sized(Stories(count), 460, 660)
        measured("460 x 660, " .. count .. " items", window)
        sound(count .. " items", window)
        T.eq(count .. ": the items", place(window.historyHead.items), count == 1 and "144-227" or "144-315")
        T.eq(count .. ": the item", place(window.historyPanel), count == 1 and "235-636" or "323-636")
        if count > 1 then T.eq(count .. ": five rows of the list", wholeRows(window.list), 5) end
        T.eq(count .. ": nothing cut", cut(window), "")
    end
end)

T.section("prices of a thousand gold, all about, at the smallest size", function()
    for _, width in ipairs({ 460, 600 }) do
        local env, window = sized(Stories(8, 1000.0678, true), width, width == 460 and 660 or 811)
        measured(width .. ", thousands of gold", window)
        sound(width .. " dear", window)
        T.eq(width .. ": nothing cut", cut(window), "")
        for _, key in ipairs({ "crafts", "materials", "listings" }) do
            env.ui.fire(window.historyPanel.switch.buttons[key], "OnClick")
            T.check(width .. " " .. key .. ": its rows are drawn", window.historyPanel.data.view == key and #window.historyPanel.list.rows > 0)
            sound(width .. " dear, " .. key, window)
            T.eq(width .. " " .. key .. ": nothing cut", cut(window), "")
        end
        local rows = window.historyPanel.facts.rows
        local fact = window.historyPanel.data.facts[1]
        T.check(width .. ": about, thousands", fact.text:find("^about %d%d%d%dg %d+s %d+c$") ~= nil, fact.text)
        T.eq(width .. ": Earned in the large font", rows[3].desc.lead .. " " .. rows[3].text.font .. " " .. rows[3].desc.text,
            "Earned GameFontNormalLarge " .. fact.text)
        if width == 460 then
            T.check("its bracket whole on a line of its own", rows[3].desc.after == nil and rows[4].desc.sub
                and rows[4].text.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") == env.addon.Widgets.Coins(fact.more),
                rows[4].text.text)
            T.check("then what is left out", rows[5].desc.text:find("^without ") ~= nil and rows[6].desc.kind == "sep")
        else
            T.eq("there is room beside it", rows[3].desc.after, "  " .. fact.more)
        end
    end
end)

T.section("a planning view: the first block starts under the profession's row", function()
    for _, height in ipairs({ 740, 660 }) do
        for _, notes in ipairs({ 1, 3 }) do
            local env = load(Stories(8))
            env.ui.wrapped = true
            local boxes = env.addon.HistoryView.Boxes
            env.addon.HistoryView.Boxes = function(...)
                local cost = boxes(...)
                for i = #cost.footnotes + 1, notes do cost.footnotes[i] = { text = "without " .. i .. " cancel fees not known" } end
                return cost
            end
            local window = env.window
            window:OpenPlanning("tailoring")
            window:OpenHistory()
            window.frame:SetSize(460, height)
            window:Render()
            local what = height .. " high, " .. notes .. " footnotes"
            measured("planning " .. what, window)
            T.check(what .. ": the row is there", window.planRow.shown)
            T.check(what .. ": the block under it", span(window.historyHead.sales) >= -window.planRow.points[1][5] + window.planRow:GetHeight(),
                place(window.historyHead.sales))
            T.check(what .. ": its words in its band", -window.historyHead.title.points[1][5] == span(window.historyHead.sales) + 10)
            sound(what, window)
            T.check(what .. ": three rows of the list", wholeRows(window.list) >= 3, wholeRows(window.list))
        end
    end
end)

T.section("the tabs move nothing, another item nothing above its information", function()
    for _, size in ipairs({ { 600, 811 }, { 460, 660 } }) do
        local env, window = sized(Stories(8), size[1], size[2])
        local panel = window.historyPanel
        panel.facts.frame:SetVerticalScroll(7)
        panel.list.frame:SetVerticalScroll(9)
        local before, drawn = still(window), env.opened
        for _, key in ipairs({ "crafts", "materials", "listings" }) do
            env.ui.fire(panel.switch.buttons[key], "OnClick")
            T.eq(size[1] .. " " .. key .. ": nothing moves", still(window), before)
            T.check(key .. ": the chosen tab is the table shown", panel.switch:GetSelected() == key and panel.data.view == key
                and panel.switch.buttons[key]:GetFrameLevel() > panel.tableBox:GetFrameLevel())
            T.eq(key .. ": the information keeps its scroll, the table starts at its top",
                panel.facts.frame:GetVerticalScroll() .. " " .. panel.list.frame:GetVerticalScroll(), "7 0")
        end
        T.eq("the ledger as it was", env.opened, drawn)
        local above = place(window.historyHead.items) .. place(panel) .. top(panel.facts.frame)
        env.ui.fire(window.list.rows[2], "OnClick", "LeftButton")
        T.eq("another item", place(window.historyHead.items) .. place(panel) .. top(panel.facts.frame), above)
        T.eq("its information from the top", panel.facts.frame:GetVerticalScroll(), 0)
    end
end)

T.section("an item without a sale, an end or a recorded listing", function()
    local records = { Craft(BELT, T0, 1, 5000), List(BELT, T0 + 30 * DAY - HOUR, 11, 20000) }
    local _, window = sized(records, 460, 660)
    local panel = window.historyPanel
    sound("only listed", window)
    for _, r in ipairs(panel.facts.rows) do T.check("no thin line without Earned", r.desc.kind ~= "sep" and r.desc.lead ~= "Earned") end
    T.eq("the counts, then the cost", panel.facts.rows[2].desc.lead, "Crafted for")
    local env
    env, window = sized({ Craft(BELT, T0, 1, 5000), Rec("expired", BELT, T0 + 26 * HOUR, { units = 1, daysLeft = 30 }) }, 460, 660)
    panel = window.historyPanel
    sound("only an end", window)
    T.eq("nothing cut", cut(window), "")
    local earned = panel.facts.rows[2]
    T.check("Earned not known: small and grey", earned.desc.lead == "Earned" and earned.text.font ~= "GameFontNormalLarge"
        and earned.desc.color == env.addon.HistoryView.DIM, earned.desc.text)
    T.eq("one line, its reason, the thin line", panel.facts.rows[4].desc.kind, "sep")
end)

T.section("the words beside a figure are sand, only 'not known' is grey", function()
    local env, window = sized(Stories(1), 600, 811)
    local HV = env.addon.HistoryView
    local function code(color)
        return string.format("|cff%02x%02x%02x", math.floor(color[1] * 255 + 0.5), math.floor(color[2] * 255 + 0.5), math.floor(color[3] * 255 + 0.5))
    end
    local by = {}
    for i, r in ipairs(window.historyPanel.facts.rows) do if r.desc.lead then by[r.desc.lead] = i end end
    local rows = window.historyPanel.facts.rows
    T.check("a part in brackets", rows[by["Sold for"]].desc.text:find(code(HV.SAND) .. "(2g 1s to 2g 4s)|r", 1, true) ~= nil,
        rows[by["Sold for"]].desc.text)
    local under = rows[by["Came back"] + 1].desc
    T.eq("a second line", under.text, "deposits lost " .. code(HV.DIM) .. "not known|r; listed at: " .. code(HV.DIM) .. "not known|r")
    T.eq("is sand", under.color, HV.SAND)
    T.check("so is what stands beside Earned", rows[by.Earned].desc.afterColor == HV.SAND and rows[by.Earned].desc.after:find("a sale)", 1, true))
    local foot = window.historyHead.sums.footnotes[1]
    T.check("a footnote", foot.text == "without 2 lost deposits " .. code(HV.DIM) .. "not known|r" and foot.color[1] == HV.SAND[1], foot.text)
    T.check("house and foot", window.historyHead.house.color[1] == HV.SAND[1] and window.historyHead.foot.color[1] == HV.SAND[1])
end)

T.section("every second row of a table is lighter, with the lines that belong to it", function()
    local records = Stories(1)
    for k = 1, 3 do
        local made = Craft(101, T0 + k * HOUR, 1, 5000)
        made.spent.about = true
        records[#records + 1] = made
    end
    local env, window = sized(records, 600, 811)
    for _, key in ipairs({ "listings", "crafts", "materials" }) do
        env.ui.fire(window.historyPanel.switch.buttons[key], "OnClick")
        local n, wrong, lighter, foot = 0, 0, 0, window.historyPanel.data.foot
        for _, r in ipairs(window.historyPanel.list.rows) do
            if r.desc.kind == "cols" then n = n + 1 end
            local wanted = n % 2 == 0 and not (foot and r.desc.text == foot)
            if (r.desc.bg ~= nil) ~= wanted or wanted and not r.desc.bgWide then wrong = wrong + 1 end
            if r.desc.bg then lighter = lighter + 1 end
        end
        T.check(key, wrong == 0 and lighter > 0, wrong .. " wrong, " .. lighter .. " lighter")
    end
end)

T.section("leaving the tab gives the window's list back as it was", function()
    local env = load(Stories(8))
    env.open = true
    local window = env.window
    window:Update(W.path())
    -- (How a tab's list and its box stand. The Profit tab has no recipes here: with a list and
    -- a chosen recipe the same visit is in scripts/test_profit_tab.lua.)
    local function look()
        return table.concat({ tostring(window.listBox.shown), window.list.content:GetHeight(), tostring(window.list.bottomRoom),
            tostring(window.list.frame.points[1][5]), window.list.frame.points[2][1], tostring(window.list.frame.points[2][5]) }, " ")
    end
    for _, index in ipairs({ 1, 2, 3 }) do
        env.ui.fire(window.tabs.buttons[index], "OnClick")
        window:Render()
        local before = look()
        T.check(index .. ": in its dark box", window.listBox.shown)
        env.ui.fire(window.tabs.buttons[4], "OnClick")
        T.check(index .. ": not on History", not window.listBox.shown and window.historyHead.shown)
        env.ui.fire(window.tabs.buttons[index], "OnClick")
        T.eq(index .. ": as before", look(), before)
        T.check(index .. ": the blocks are gone", not window.historyHead.shown and not window.historyPanel.shown)
    end
    env.ui.fire(window.tabs.buttons[4], "OnClick")
    env.ui.event("PLAYER_REGEN_DISABLED")
    env.ui.combat = true
    T.check("hidden in combat", not window.frame.shown)
    env.ui.combat = false
    env.ui.event("PLAYER_REGEN_ENABLED")
    T.check("after combat still the three blocks", shown(window) and not window.listBox.shown and window.historyPanel.shown)
    env.ui.fire(window.frame.closeBtn, "OnClick")
    env.shell:ResetClosed()
    window:OnProfessionOpened()
    window:Update(W.path())
    T.check("closed and opened on it", shown(window) and not window.listBox.shown)
    env.ui.fire(window.frame.closeBtn, "OnClick")
    window:SelectTab("path")
    env.shell:ResetClosed()
    window:OnProfessionOpened()
    window:Update(W.path())
    T.check("closed on it, opened on another", window.frame.shown and window.tab == "path" and window.listBox.shown
        and window.list.bottomRoom == nil)
    window:SelectTab("history")
    window:OpenPlanning("tailoring")
    window:SelectTab("shopping")
    T.check("another profession, another tab", window.listBox.shown and not window.historyPanel.shown)
end)

T.section("the foot, a search, and the tab without figures", function()
    local env, window = sized(Stories(8), 460, 660)
    local foot = env.addon.HistoryView.Foot
    env.addon.HistoryView.Foot = function(...)
        return foot(...) .. "; 3 records without an auction house, 2 mails without a date"
    end
    window:Render()
    T.eq("two lines of foot: the item ends higher", select(2, span(window.historyPanel)), 660 - 36)
    sound("a long foot", window)
    env.addon.HistoryView.Foot = foot
    window:Render()

    local head, panel = window.historyHead, window.historyPanel
    env.ui.fire(window.list.rows[3], "OnClick", "LeftButton")
    local chosenName, blocks = panel.name.text, place(head.sales) .. " " .. place(panel)
    head.find.frame.text = ""
    head.find.frame:type("zzz")
    T.check("typed in the band: no hit, no item's block", #window.list.rows == 1 and window.list.rows[1].desc.kind == "line"
        and not panel.shown and head.items:IsVisible() and head.find.frame:IsVisible())
    T.check("the items' block round the one line", select(1, span(head.items)) == 144 and select(2, span(head.items)) < 315, place(head.items))
    head.find.frame:GetScript("OnEscapePressed")(head.find.frame)
    T.eq("cleared: the item chosen before", panel.name.text .. " " .. place(head.sales) .. " " .. place(panel), chosenName .. " " .. blocks)
    head.find.frame:type("item c")
    T.eq("typing filters", names(window), "Item C")

    -- One block down to the foot.
    local function alone(what, e)
        local w = e.window
        T.eq(what .. ": one block", place(w.historyHead.sales), "28-636")
        T.check(what .. ": no items, no item", not w.historyHead.items:IsVisible() and not w.historyHead.find.frame:IsVisible()
            and not w.historyPanel.shown and not w.listBox.shown)
        local first, last = span(w.list.frame)
        T.check(what .. ": the line in it", #w.list.rows == 1 and first >= 50 and last <= 636, first .. "-" .. last)
    end
    env = sized({}, 460, 660)
    alone("nothing recorded", env)
    env = sized(Stories(8), 460, 660, { clock = 50 })
    alone("being read", env)
    env = load(Stories(8))
    env.house = false
    docked(env).frame:SetSize(460, 660)
    env.window:Render()
    alone("no auction house", env)
end)
if os.getenv("HISTORY_HEIGHTS") then
    for _, line in ipairs(MEASURED) do io.write(line, "\n") end
end

-- Times: 10,000 records, 1,500 listings in 40 items ------------------------------------
T.section("times", function()
    local records, id = {}, 0
    for i = 1, 1500 do
        local item, at = 100 + i % 40, T0 + i * 1200
        id = id + 1
        records[#records + 1] = Craft(item, at, 1, 5000)
        records[#records + 1] = List(item, at + 60, id, 20000 + i % 7 * 100)
        records[#records + 1] = i % 3 > 0 and Sold(item, at + 5 * HOUR, 20000 + i % 7 * 100, 5000)
            or Rec("expired", item, at + 26 * HOUR, { units = 1, daysLeft = 30 })
    end
    while #records < 10000 do
        records[#records + 1] = Rec("buy", LEATHER, T0 + #records * 60, { units = 20, price = 2000, copper = 40000 })
    end
    local env = load(records)
    env.now = T0 + 60 * DAY
    local addon = env.addon
    local L = addon.HistoryLedger
    local start = os.clock()
    local list = addon.History:Records()
    local run = L.Open(list, { house = HOUSE, now = env.now, since = { [KAL] = T0 - DAY }, oldest = T0,
        slack = addon.Constants.HISTORY_RETURN_SLACK, steps = addon.Constants.HISTORY_JOINT_STEPS })
    local opened, longest, steps = os.clock(), 0, 0
    repeat
        local at = os.clock()
        local done = L.Step(run)
        longest, steps = math.max(longest, os.clock() - at), steps + 1
    until done
    local stepped = os.clock()
    L.Close(run)
    local window = docked(env)
    local drawing = os.clock()
    window:Refresh()
    local drawn = os.clock()
    io.write(string.format("history tab, %d records, %d items: open %.0f ms, %d steps %.0f ms (longest %.1f), a redraw %.0f ms\n",
        #list, #window.list.rows, (opened - start) * 1000, steps, (stepped - opened) * 1000, longest * 1000, (drawn - drawing) * 1000))
    T.eq("all items are there", #window.list.rows, 40)
end)

T.finish()
