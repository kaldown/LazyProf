-- scripts/test_shots.lua
--
-- The screenshot probe (scripts/shots/LPShots, a development addon that is
-- not part of the package): its walk through the LazyProf window, run here
-- against the real window on the fake UI. Checks the scenes it shoots, the
-- report it writes, that it leaves the window as it found it and that it
-- never presses anything that changes a plan.
--
-- Run from the addon root:  lua5.1 scripts/test_shots.lua

package.path = "./?.lua;" .. package.path
local W = require("scripts.lib.window")
local T = require("scripts.lib.check").new()

local PROBE = "scripts/shots/LPShots/"

-- A window environment with the probe loaded. opts.panel: load the panel too.
local function setup(opts)
    opts = opts or {}
    local env = W.load("forever")
    local ui = env.ui
    _G.LazyProf = env.addon
    env.shots = 0          -- Screenshot() calls
    env.pending = false    -- a screenshot was asked for and not answered yet
    _G.Screenshot = function()
        env.shots = env.shots + 1
        env.pending = true
    end
    _G.GetPhysicalScreenSize = function() return 2560, 1440 end
    _G.GetBuildInfo = function() return "1.60.0", "99999", "Nov 1 2026", 16001 end
    _G.date = function() return "113026_181500" end
    _G.time = function() return 1764526500 end
    _G.ReloadUI = function() env.reloaded = true end
    function ui.tooltip:IsShown() return self.shown == true end
    _G.SOUNDKIT.READY_CHECK = 8960
    _G.UIErrorsFrame = { AddMessage = function(_, text) env.screenMessage = text end }
    _G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) env.chatMessage = text end }
    _G.hooksecurefunc = function(t, name, fn)
        local original = t[name]
        t[name] = function(...)
            local results = { original(...) }
            fn(...)
            return unpack(results)
        end
    end
    _G.LPShotsDB = opts.saved
    env.ns = {}
    assert(loadfile(PROBE .. "Walk.lua"))("LPShots", env.ns)
    if opts.panel then
        assert(loadfile(PROBE .. "Panel.lua"))("LPShots", env.ns)
    end
    env.walk = env.ns.Walk
    return env
end

-- The live window on the suite's Tailoring path, with a list that fits (no
-- scrolling) unless `scrolls` gives a range.
local function live(env, scrolls)
    env.window:Update(W.path())
    env.window.list.frame.scrollRange = scrolls or 0
end

-- Run the walk to its end. answer(n): what the n-th screenshot is answered
-- with ("ok" by default, "failed", or "none" for no event at all).
local function drive(env, answer)
    for _ = 1, 400 do
        if not env.walk.running then return true end
        env.ui.runTimers()
        if env.pending then
            env.pending = false
            local a = answer and answer(env.shots) or "ok"
            if a == "ok" then
                env.ui.event("SCREENSHOT_SUCCEEDED")
            elseif a == "failed" then
                env.ui.event("SCREENSHOT_FAILED")
            end
        end
    end
    return false
end

local function names(run)
    local out = {}
    for _, shot in ipairs(run.shots) do out[#out + 1] = shot.name end
    return table.concat(out, ",")
end

local function report(run)
    return table.concat(run.lines, "\n")
end

local function has(calls, name)
    for _, call in ipairs(calls) do
        if call == name then return true end
    end
    return false
end

T.section("the walk shoots every view of the live window", function()
    local env = setup()
    live(env)
    local ok, why = env.walk:Start({})
    T.check("the walk starts", ok, why)
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB and _G.LPShotsDB.run
    T.check("the run is kept in the saved table", type(run) == "table")
    T.eq("scenes shot, in order", names(run),
        "as-found,crafts,crafts-open-1,crafts-open-2,crafts-hover,recipe-details,shopping,crafts-more,shopping-more")
    T.eq("one screenshot per scene", env.shots, #run.shots)
    T.eq("every screenshot answered ok", run.shots[3].result, "ok")
    T.eq("the clock of a screenshot is kept", run.shots[1].clock, "113026_181500")
    local text = report(run)
    T.check("the report names the client build", text:find("1.60.0", 1, true) ~= nil, text)
    T.check("the report has the screen size", text:find("2560x1440", 1, true) ~= nil)
    T.check("the report lists a run of the Crafts tab", text:find("Gloves", 1, true) ~= nil)
    T.check("the report has the opened run's button", text:find("[Recipe details]", 1, true) ~= nil)
    T.check("the report has the hover's tooltip", text:find("tooltip:", 1, true) ~= nil)
    T.check("the report says which scenes were skipped", text:find("crafts-bottom: skipped", 1, true) ~= nil)
    T.check("recipe details was asked for", has(env.calls, "details"))
end)

T.section("a list that scrolls is also shot at its end", function()
    local env = setup()
    live(env, 120)
    env.window.list.frame:SetVerticalScroll(30)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    T.check("the Crafts tab's end", names(run):find("crafts-bottom", 1, true) ~= nil, names(run))
    T.check("the Shopping tab's end", names(run):find("shopping-bottom", 1, true) ~= nil)
    T.check("the report says how far it is scrolled", report(run):find("scrolled 120 of 120", 1, true) ~= nil)
    T.eq("the scroll offset is back", env.window.list.frame:GetVerticalScroll(), 30)
end)

T.section("the walk leaves the window as it found it", function()
    local env = setup()
    live(env)
    env.window:SelectTab("shopping", true)
    env.addon.db.profile.showAdvanced = true
    env.window:Render()
    env.window.expanded["craft:1"] = true
    local lastTab = env.addon.CharStore:Get().lastTab
    env.calls = {}
    for k in pairs(env.calls) do env.calls[k] = nil end
    T.check("the walk starts", env.walk:Start({}))
    T.check("the walk ends", drive(env))
    T.eq("the tab is back", env.window.tab, "shopping")
    T.eq("More options is back", env.addon.db.profile.showAdvanced, true)
    T.eq("the opened run is opened again", env.window.expanded["craft:1"], true)
    local opened = 0
    for _ in pairs(env.window.expanded) do opened = opened + 1 end
    T.eq("no other run is left opened or closed", opened, 1)
    T.eq("the remembered tab is not changed", env.addon.CharStore:Get().lastTab, lastTab)
    T.check("the tooltip is hidden", not env.ui.tooltip.shown)
    T.check("recipe details is closed again", has(env.calls, "detailsHide"))
    T.check("the window is still shown", env.window.frame:IsShown())
end)

T.section("the walk presses nothing that changes a plan", function()
    local env = setup()
    live(env)
    env.walk:Start({})
    drive(env)
    for _, forbidden in ipairs({ "pin", "unpin", "target", "recalc", "plan" }) do
        T.check("no '" .. forbidden .. "' call", not has(env.calls, forbidden))
    end
    T.eq("no craft-or-buy choice is stored", next(env.addon.CharStore:Get().craftChoices or {}), nil)
end)

T.section("without a window the walk opens planning and closes it again", function()
    local env = setup()
    env.playerSkill = 143
    T.check("no window before", env.window.frame == nil)
    T.check("the walk starts", env.walk:Start({}))
    T.check("planning was opened", env.window.mode == "planning" and env.window.frame:IsShown())
    T.check("the walk ends", drive(env))
    T.check("planning is closed again", env.window.planning == nil and not env.window.frame:IsShown())
    T.check("scenes were shot", #_G.LPShotsDB.run.shots >= 3, names(_G.LPShotsDB.run))
    T.check("the report says the probe opened planning",
        report(_G.LPShotsDB.run):find("opened by the probe", 1, true) ~= nil)
end)

T.section("opened runs go back to the profession they belong to", function()
    local env = setup()
    env.playerSkill = 143
    -- Alchemy (the first trained profession by name) has a run the player
    -- opened earlier this session; no window is on screen now.
    env.window.states.alchemy = { expanded = { ["craft:1"] = true }, search = "" }
    T.check("the walk starts", env.walk:Start({}))
    T.eq("planning opened on the first trained profession", env.window.planning.profKey, "alchemy")
    T.check("the walk ends", drive(env))
    T.eq("its opened run is opened again", env.window.states.alchemy.expanded["craft:1"], true)
    T.eq("the view left behind got none of it", env.window.expanded["craft:1"], nil)
end)

T.section("a failed or unanswered screenshot is recorded and the walk goes on", function()
    local env = setup()
    live(env)
    env.walk:Start({})
    T.check("the walk ends", drive(env, function(n)
        if n == 2 then return "failed" end
        if n == 3 then return "none" end
        return "ok"
    end))
    local run = _G.LPShotsDB.run
    T.eq("the failed one", run.shots[2].result, "failed")
    T.eq("the unanswered one", run.shots[3].result, "no answer")
    T.eq("the next one is fine", run.shots[4].result, "ok")
    T.eq("all scenes were tried", #run.shots, 9)
end)

T.section("combat: no start, and a walk under way stops and tidies up", function()
    local env = setup()
    live(env)
    env.ui.combat = true
    local ok, why = env.walk:Start({})
    T.check("no start in combat", not ok and tostring(why):find("combat") ~= nil, why)
    env.ui.combat = false
    env.walk:Start({})
    env.ui.runTimers()
    env.ui.combat = true
    env.ui.event("PLAYER_REGEN_DISABLED")
    T.check("the walk stopped", not env.walk.running)
    T.check("the report says why", report(_G.LPShotsDB.run):find("stopped: combat", 1, true) ~= nil)
    T.eq("the tab is back", env.window.tab, "path")
    -- A new walk right away: the stopped walk's timer must not drive it.
    env.ui.combat = false
    env.ui.event("PLAYER_REGEN_ENABLED")   -- LazyProf shows its window again
    env.pending = false
    local before = env.shots
    T.check("a new walk starts", env.walk:Start({}))
    env.ui.runTimers()
    T.eq("one screenshot per round of timers, not two", env.shots - before, 1)
    T.check("the new walk ends", drive(env))
    T.eq("with every scene once", #_G.LPShotsDB.run.shots, 9)
end)

T.section("a second start while walking is refused", function()
    local env = setup()
    live(env)
    T.check("first start", env.walk:Start({}))
    local ok = env.walk:Start({})
    T.check("second start refused", not ok)
    drive(env)
end)

T.section("frame rectangles are reported in screen pixels", function()
    local env = setup()
    live(env)
    local frame = env.window.frame
    function frame:GetRect() return 100, 200, 380, 500 end
    function frame:GetEffectiveScale() return 0.75 end
    env.walk:Start({})
    drive(env)
    local run = _G.LPShotsDB.run
    -- factor = 0.75 * 1440 / 768 = 1.40625
    T.eq("crop of the first scene (x y w h)", run.shots[1].crop, "141 456 534 703")
    T.eq("screen size kept with the shot", run.shots[1].screen, "2560 1440")
    T.check("the rectangle is in the report",
        report(run):find("LazyProfGuideWindow px=141,456,534,703", 1, true) ~= nil, report(run))
end)

T.section("rows are reported as drawn, with cut texts marked", function()
    local env = setup()
    live(env)
    local row = W.findRow(env.window, "Gloves")
    for _, region in ipairs(row.regions) do
        if region.kind == "FontString" and region.shown and tostring(region.text):find("Gloves", 1, true) then
            function region:IsTruncated() return true end
        end
    end
    env.walk:Start({})
    drive(env)
    local text = report(_G.LPShotsDB.run)
    T.check("a step: its number, title, tag, sub-line and amount",
        text:find("step 1 h=44 | 19x Gloves | NOW | Skill 143 to 160 - orange until 150, then yellow | 19s", 1, true) ~= nil, text)
    T.check("a cut text is marked", text:find('TRUNC:"19x Gloves"', 1, true) ~= nil)
    T.check("a chips row: each chip with what is to do", text:find("chips h=24 | 19 MatGloves [buy 19] ; ", 1, true) == nil
        and text:find("chips h=24 | 19 MatGloves [buy 19]", 1, true) ~= nil, text)
    T.check("an opened step's actions row: its buttons", text:find("actions h=28 | [Recipe details]", 1, true) ~= nil, text)
    T.check("the opened step says so", text:find("19x Gloves | NOW | Skill 143 to 160 - orange until 150, then yellow | 19s  (opened)", 1, true) ~= nil, text)
    T.check("colour codes are stripped", text:find("|c", 1, true) == nil)
end)

T.section("the cost is reported per box, in plain letters", function()
    local env = setup()
    env.account = { missing = { rows = {}, recipeRows = {}, buyTotal = 612948, recipeCosts = 42015 },
        reagents = 612948, recipes = 42015, spend = 654963, sale = 323426, net = 331537 }
    env.stockSaves = 10216
    env.addon.db.profile.useMargin = true
    env.window:Update(W.path({ sale = { mode = "vendor", values = {}, sources = {} } }))
    env.window.list.frame.scrollRange = 0
    env.walk:Start({})
    drive(env)
    local text = report(_G.LPShotsDB.run)
    T.check("a box: caption, amount and its notes",
        text:find("cost: You spend | 65g 49s 63c | reagents 61g 29s 48c; recipes 4g 20s 15c; excluding gaps", 1, true) ~= nil, text)
    T.check("the box of what comes back", text:find("cost: Back from selling | 32g 34s 26c | crafts sold to a vendor", 1, true) ~= nil)
    T.check("the result", text:find("cost: Net cost | 33g 15s 37c | your own stock saves 1g 2s 16c", 1, true) ~= nil)
    T.check("a footnote", text:find("cost note: Includes 15% spare crafts", 1, true) ~= nil)
    T.check("no coin icons in the report", text:find("|T", 1, true) == nil)
    T.check("no receipt lines any more", text:find("receipt:", 1, true) == nil)
end)

T.section("the line before the list is reported in plain letters", function()
    local env = setup()
    env.account = { missing = { rows = {}, recipeRows = { {}, {} }, buyTotal = 0, recipeCosts = 0 },
        reagents = 0, recipes = 0, spend = 0, sale = 0, net = 0 }
    env.window:Update(W.path({ sale = { mode = "vendor", values = {}, sources = {} } }))
    env.window.list.frame.scrollRange = 0
    env.walk:Start({})
    drive(env)
    local text = report(_G.LPShotsDB.run)
    T.check("the line: kind and text", text:find("next: shop | Before you craft: buy 2 recipes.", 1, true) ~= nil, text)
    T.check("on the Shopping view there is none", select(2, text:gsub("next: ", "")) < select(2, text:gsub("tab: ", "")))
end)

T.section("the Shopping tab is reported frame by frame, notes with their badges", function()
    local env = setup()
    local function row(itemId, name, need, have, toBuy, extra)
        local r = { itemId = itemId, name = name, icon = "icon", need = need, have = have, inBags = have, sources = {},
            toBuy = toBuy, unitPrice = 100, cost = toBuy * 100, craftable = false, crafted = false }
        for k, v in pairs(extra or {}) do r[k] = v end
        return r
    end
    local missing = {
        fromBank = { { itemId = 101, name = "Wool", icon = "icon", have = 40, missing = 40 } },
        fromMail = {}, fromAuctions = {}, fromGuildBank = {}, fromAlts = {}, toCraft = {}, fromAH = {},
        recipeCosts = 350, recipeRows = { { recipe = W.CAPE, name = "Cape", cost = 350, sourceInfo = { type = "vendor", cost = 350 } } },
        rows = {
            row(101, "Wool", 260, 100, 160),
            row(102, "Bolt", 55, 0, 0, { craftable = true, crafted = true, craftRecipeName = "Bolt of Wool", craftQuantity = 55,
                children = { { itemId = 101, name = "Wool", need = 165 } } }),
            row(104, "Dye", 12, 12, 0),
        },
        buyTotal = 16000,
    }
    env.account = { missing = missing, reagents = 16000, recipes = 350, spend = 16350, sale = 0, net = 16350 }
    live(env)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    local text = report(run)
    T.check("a frame's head: its title and its total", text:find("group h=24 | Buy | 1g 60s\n", 1, true) ~= nil, text)
    T.check("a frame's head without a total", text:find("group h=24 | Collect first\n", 1, true) ~= nil)
    T.check("the Learn frame's head", text:find("group h=24 | Learn | 3s 50c\n", 1, true) ~= nil)
    T.check("a note: its text, its badges and what follows them",
        text:find("line h=14 | for step [1], to make Bolt\n", 1, true) ~= nil)
    T.check("a note with only a badge", text:find("line h=14 | for step [2]\n", 1, true) ~= nil)
    T.check("the owned reagents' title", text:find("line h=20 | You already have\n", 1, true) ~= nil)
    T.check("no sum rows any more", text:find("Reagents to buy", 1, true) == nil and text:find("Recipes to learn", 1, true) == nil)
    T.check("the Shopping tab's hover is still shot", names(run):find("shopping-hover", 1, true) ~= nil, names(run))
end)

T.section("callbacks: start, status and done", function()
    local env = setup()
    live(env)
    local seen = { status = 0 }
    env.walk:Start({
        onStart = function() seen.start = true end,
        onStatus = function(text) seen.status = seen.status + 1; seen.last = text end,
        onDone = function(summary) seen.done = summary end,
    })
    drive(env)
    T.check("onStart ran", seen.start)
    T.check("onStatus ran per scene", seen.status >= 9, seen.status)
    T.check("onDone has the count", tostring(seen.done):find("9 screenshots", 1, true) ~= nil, seen.done)
end)

-- The panel -----------------------------------------------------------------------

-- A window environment with the panel loaded and logged in. `on`: the
-- config switch and LazyProf's debug mode are on (the panel may show).
local function withPanel(on, saved)
    local env = setup({ panel = true, saved = saved })
    if on then
        _G.LPShotsDB = _G.LPShotsDB or {}
        _G.LPShotsDB.panel = true
        env.addon.db.profile.debug = true
    end
    env.ui.event("PLAYER_LOGIN")
    return env, env.ns.Panel
end

T.section("the panel shows only with the switch, debug mode and an open profession", function()
    local env, panel = withPanel(false)
    T.check("hidden at login", not panel.frame:IsShown())
    live(env)
    T.check("hidden with a profession open: the switch is off", not panel.frame:IsShown())

    local option = env.addon.options.args.debug.args.lpshotsPanel
    T.check("the switch is in LazyProf's debug options", type(option) == "table" and option.type == "toggle")
    T.eq("the switch is hidden while debug mode is off", option.hidden(), true)
    T.eq("the switch starts off", option.get(), false)
    option.set(nil, true)
    T.eq("the switch is kept in the probe's own saved table", _G.LPShotsDB.panel, true)
    T.check("still hidden: debug mode is off", not panel.frame:IsShown())

    env.addon.options.args.debug.args.debugMode.set(nil, true)
    T.eq("the switch shows with debug mode on", option.hidden(), false)
    T.check("shown: switch on, debug on, profession open", panel.frame:IsShown())

    env.window:OnProfessionClosed()
    T.check("hidden when the LazyProf window closes", not panel.frame:IsShown())
    live(env)
    T.check("shown again with the next profession window", panel.frame:IsShown())

    env.addon.options.args.debug.args.debugMode.set(nil, false)
    T.check("hidden when debug mode is turned off", not panel.frame:IsShown())
    env.addon.options.args.debug.args.debugMode.set(nil, true)
    option.set(nil, false)
    T.check("hidden when the switch is turned off", not panel.frame:IsShown())
end)

T.section("the panel does not show over planning", function()
    local env, panel = withPanel(true)
    env.playerSkill = 143
    env.open = false
    env.window:OpenPlanning("tailoring")
    T.check("the planning view is shown", env.window.frame:IsShown() and env.window.mode == "planning")
    T.check("the panel is not", not panel.frame:IsShown())
end)

T.section("the panel: two numbered buttons, and it says which one is next", function()
    local env, panel = withPanel(true)
    live(env)
    T.check("the panel is shown", panel.frame:IsShown())
    T.check("button 1 is numbered", tostring(panel.walkButton:GetText()):find("^1 ") ~= nil, panel.walkButton:GetText())
    T.check("button 2 is numbered", tostring(panel.reloadButton:GetText()):find("^2 ") ~= nil)
    T.check("it starts at step 1", tostring(panel.step:GetText()):find("Step 1 of 2: press 1", 1, true) ~= nil, panel.step:GetText())
    T.check("button 1 is the marked one", panel.next == panel.walkButton)
    env.ui.fire(panel.walkButton, "OnClick", "LeftButton")
    T.check("button 1 starts the walk", env.walk.running)
    T.check("the panel hides while walking", not panel.frame:IsShown())
    T.eq("no sound yet", #env.ui.sounds, 0)
    drive(env)
    T.check("the panel is back", panel.frame:IsShown())
    T.check("it says step 2", tostring(panel.step:GetText()):find("Step 2 of 2: press 2 now", 1, true) ~= nil, panel.step:GetText())
    T.check("button 2 is the marked one", panel.next == panel.reloadButton)
    T.check("the mark is shown", panel.mark:IsShown())
    T.check("the status has the count", tostring(panel.status:GetText()):find("9 screenshots", 1, true) ~= nil,
        panel.status:GetText())
    T.eq("a sound says it is done", env.ui.sounds[#env.ui.sounds], 8960)
    T.check("so does a line on the screen", tostring(env.screenMessage):find("press 2", 1, true) ~= nil, env.screenMessage)
    T.check("the report waits to be fetched", _G.LPShotsDB.awaitingGet == true)
    -- The panel in its "done" state is photographed too, a moment later.
    env.ui.runTimers()
    local run = _G.LPShotsDB.run
    T.eq("a last screenshot of the panel", run.shots[#run.shots].name, "probe-panel")
    T.eq("ten screenshots asked for", env.shots, 10)
    env.ui.event("SCREENSHOT_SUCCEEDED")
    T.eq("it is answered like the others", run.shots[#run.shots].result, "ok")
    -- Closing the profession before pressing 2: the step is still there after.
    env.window:OnProfessionClosed()
    live(env)
    T.check("step 2 is kept across a closed window", tostring(panel.step:GetText()):find("Step 2 of 2", 1, true) ~= nil)
    env.ui.fire(panel.reloadButton, "OnClick", "LeftButton")
    T.check("button 2 reloads", env.reloaded)
    env.ui.combat = true
    env.ui.event("PLAYER_REGEN_DISABLED")
    T.check("the panel hides in combat", not panel.frame:IsShown())
    env.ui.combat = false
    env.ui.event("PLAYER_REGEN_ENABLED")
    T.check("the panel is back after combat", panel.frame:IsShown())
end)

T.section("after the reload: a line says to fetch the files", function()
    local env, panel = withPanel(true, { schema = 1, awaitingGet = true, run = { lines = {}, shots = {} } })
    env.ui.runTimers()
    T.check("the screen says the report is saved", tostring(env.screenMessage):find("make get", 1, true) ~= nil, env.screenMessage)
    T.check("so does the chat", tostring(env.chatMessage):find("make get", 1, true) ~= nil, env.chatMessage)
    T.eq("it says so once", _G.LPShotsDB.awaitingGet, nil)
    T.eq("the switch survives the reload", _G.LPShotsDB.panel, true)
    T.check("the panel stays hidden without a profession window", not panel.frame:IsShown())
    live(env)
    T.check("and starts at step 1 with the next one", tostring(panel.step:GetText()):find("Step 1 of 2", 1, true) ~= nil)
end)

T.section("the panel after a walk that was stopped: press 1 again", function()
    local env, panel = withPanel(true)
    live(env)
    env.ui.fire(panel.walkButton, "OnClick", "LeftButton")
    env.ui.runTimers()
    env.ui.combat = true
    env.ui.event("PLAYER_REGEN_DISABLED")
    env.ui.combat = false
    env.ui.event("PLAYER_REGEN_ENABLED")
    T.check("the panel is back", panel.frame:IsShown())
    T.check("it says the walk stopped", tostring(panel.step:GetText()):find("Stopped", 1, true) ~= nil, panel.step:GetText())
    T.check("button 1 is the marked one", panel.next == panel.walkButton)
    T.check("nothing waits to be fetched", not _G.LPShotsDB.awaitingGet)
end)

T.section("a start that is refused says why", function()
    local env, panel = withPanel(true)
    live(env)
    env.ui.combat = true    -- (no combat event: only the walk's own check)
    env.ui.fire(panel.walkButton, "OnClick", "LeftButton")
    T.check("the status says why", tostring(panel.status:GetText()):find("combat", 1, true) ~= nil, panel.status:GetText())
    T.check("still at step 1", panel.next == panel.walkButton)
end)

T.finish()
