-- scripts/test_history_tab.lua
--
-- The History tab in the window (WoW Forever): the boxes, the list, the chosen item under
-- it, what each click changes and what it does not, the window with the history alone, when
-- the ledger is worked out, the slices of a long history, /lp history and the line of the
-- profession list. The real window, store, ledger, view and Core/Init.lua on the fake UI.
--
-- Run from the addon root:  lua5.1 scripts/test_history_tab.lua   (prints the ledger's times)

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
    T.eq("the titles, the search over the names", titles(head.titles):match("^|") and #head.titles.columns, 5)
    T.eq("two rows, the most earned first", names(window), "Belt,Cap")
    T.eq("the first is chosen", chosen(window), "Belt")
    T.check("its panel", panel.shown and panel.name.text == "Belt" and panel.icon.texture == "icon1")
    local cells = panel.facts.rows[1]
    T.check("the counts on top of the figures", cells.desc.kind == "cells" and cells.cells[1].number.text == "2"
        and cells.cells[1].word.text == "Crafted", cells.desc.kind)
    T.check("no mark: earned next", panel.data.marks == nil and panel.facts.rows[2].desc.lead == "Earned")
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
    T.check("a sale", rows[3].desc.lead == "Earned" and rows[3].desc.text == "2g 80s (1g 40s a sale)", rows[3].desc.text)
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
    T.check("room for the search", window.historyHead.find.frame:GetWidth() >= 80)
    env.ui.wrapped = nil
end)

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
