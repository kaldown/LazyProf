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
    _G.LPShotsDB = nil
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
    env.window.states.alchemy = { expanded = { ["craft:1"] = true }, showAllAlts = {}, search = "" }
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
    T.check("the row's texts are joined left to right", text:find("| 1 | 19x Gloves | 143-160 |", 1, true) ~= nil, text)
    T.check("a cut text is marked", text:find('TRUNC:"19x Gloves"', 1, true) ~= nil)
    T.check("colour codes are stripped", text:find("|c", 1, true) == nil)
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

T.section("the panel: two numbered buttons", function()
    local env = setup({ panel = true })
    live(env)
    local panel = env.ns.Panel
    T.check("the panel exists", panel and panel.frame ~= nil)
    T.check("button 1 is numbered", tostring(panel.walkButton:GetText()):find("^1 ") ~= nil, panel.walkButton:GetText())
    T.check("button 2 is numbered", tostring(panel.reloadButton:GetText()):find("^2 ") ~= nil)
    env.ui.fire(panel.walkButton, "OnClick", "LeftButton")
    T.check("button 1 starts the walk", env.walk.running)
    T.check("the panel hides while walking", not panel.frame:IsShown())
    drive(env)
    T.check("the panel is back", panel.frame:IsShown())
    T.check("the status says what to do next", tostring(panel.status:GetText()):find("press 2", 1, true) ~= nil,
        panel.status:GetText())
    env.ui.fire(panel.reloadButton, "OnClick", "LeftButton")
    T.check("button 2 reloads", env.reloaded)
    env.ui.combat = true
    env.ui.event("PLAYER_REGEN_DISABLED")
    T.check("the panel hides in combat", not panel.frame:IsShown())
    env.ui.combat = false
    env.ui.event("PLAYER_REGEN_ENABLED")
    T.check("the panel is back after combat", panel.frame:IsShown())
end)

T.finish()
