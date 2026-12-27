-- LPShots/Panel.lua
--
-- The probe's small panel: two numbered buttons, and a line that says which
-- one is next. Nothing is typed in game. 1 walks the LazyProf window and
-- takes the screenshots; 2 reloads the interface, which is when the game
-- writes the report to disk.
--
-- LPShots enabled in the addon list is all it needs: the panel shows while
-- the LazyProf window is open beside a profession window and goes with it.
-- Everything LazyProf's minimap button leads to has the panel as well: the list
-- of professions, and the planning view a click in it opens. There button 1
-- keeps the sales report ("/lp diag sales") instead of walking; this is how a
-- character without a profession reports. A
-- line in the chat after login says that it is loaded. A switch in LazyProf's
-- options (Debug, "Screenshot panel") turns it off; the switch is kept in the
-- probe's own saved table and is put into the options from here: LazyProf
-- knows nothing of it.

local ADDON_NAME, NS = ...

local Panel = {}
NS.Panel = Panel

local GREEN, YELLOW, RED = { 0.2, 1, 0.2 }, { 1, 0.82, 0 }, { 1, 0.3, 0.3 }
local ORANGE, WHITE = { 1, 0.5, 0.1 }, { 1, 1, 1 }

local frame = CreateFrame("Frame", "LPShotsPanel", UIParent)
Panel.frame = frame
frame:SetSize(270, 132)
frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
frame:SetFrameStrata("DIALOG")
frame:SetClampedToScreen(true)
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    Panel.moved = true
end)
frame:Hide()

local bg = frame:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints(frame)
bg:SetColorTexture(0, 0, 0, 0.9)

local title = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
title:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -7)
title:SetText("LPShots - LazyProf test tool")

-- The line that says what to do now.
local step = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
Panel.step = step
step:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -22)
step:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
step:SetJustifyH("LEFT")

-- A green plate behind the button to press next.
local mark = frame:CreateTexture(nil, "BORDER")
Panel.mark = mark
mark:SetColorTexture(0.1, 0.9, 0.1, 0.75)
mark:Hide()

local function Button(text, y)
    local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    button:SetSize(246, 22)
    button:SetPoint("TOP", frame, "TOP", 0, y)
    button:SetText(text)
    return button
end

local WALK_TEXT, REPORT_TEXT = "1  Walk the window, take screenshots", "1  Keep the sales report"
Panel.walkButton = Button(WALK_TEXT, -46)
Panel.reloadButton = Button("2  Reload (saves the report)", -76)

local status = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
Panel.status = status
status:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -104)
status:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
status:SetJustifyH("LEFT")
status:SetWordWrap(true)

-- Which button is next (nil: none), the step line and its colour.
local function SetStep(text, color, nextButton)
    step:SetText(text)
    step:SetTextColor(color[1], color[2], color[3])
    Panel.next = nextButton
    mark:ClearAllPoints()
    if nextButton then
        mark:SetPoint("TOPLEFT", nextButton, "TOPLEFT", -4, 4)
        mark:SetPoint("BOTTOMRIGHT", nextButton, "BOTTOMRIGHT", 4, -4)
        mark:Show()
    else
        mark:Hide()
    end
end

-- mode: "walk" beside the LazyProf window, "report" beside the list of professions.
local function Start(mode)
    SetStep("Step 1 of 2: press 1", YELLOW, Panel.walkButton)
    Panel.walkButton:SetText(mode == "report" and REPORT_TEXT or WALK_TEXT)
    -- Beside a view without a profession window nothing is walked: said in orange, so a
    -- press there is not taken for a walk.
    local report = mode == "report"
    status:SetText(report and "No screenshots here: open the profession window for them. 1 only keeps the sales report."
        or "Keep the mouse off the LazyProf window until the sound says it is done.")
    local color = report and ORANGE or WHITE
    status:SetTextColor(color[1], color[2], color[3])
end

-- Showing and hiding ------------------------------------------------------------

local walking, inCombat = false, false

local function Addon()
    return _G.LazyProf
end

local function Enabled()
    return not (type(_G.LPShotsDB) == "table" and _G.LPShotsDB.panelOff)
end

-- The LazyProf window when it is shown, in any of its modes.
local function ShownWindow()
    local window = Addon() and Addon().GuideWindow
    if window ~= nil and window.frame ~= nil and window.frame:IsShown() then return window end
    return nil
end

-- The list of professions (LazyProf's minimap button) when it is shown.
local function ShownList()
    local browser = Addon() and Addon().ProfessionBrowser
    if browser ~= nil and browser.frame ~= nil and browser.frame:IsShown() then return browser.frame end
    return nil
end

-- What the panel is for now, and the frame it stands beside; nil when nothing of
-- LazyProf is shown.
--   "walk"    the LazyProf window beside a profession window
--   "report"  everything the minimap button leads to: the list of professions, and the
--             planning view a click in it opens (the list closes then). Button 1 keeps
--             the sales report there; a planning view is not walked.
local function Mode()
    local window = ShownWindow()
    if window and window.mode == "live" then return "walk", window.frame end
    if window then return "report", window.frame end
    local list = ShownList()
    if list then return "report", list end
    return nil
end

-- Beside the window's bottom right corner (recipe details opens at its top right), or
-- left of the list of professions, unless the player dragged the panel somewhere.
local function Place(mode, anchor)
    if Panel.moved then return end
    frame:ClearAllPoints()
    if mode == "report" and anchor == ShownList() then
        frame:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -8, 0)
    else
        frame:SetPoint("BOTTOMLEFT", anchor, "BOTTOMRIGHT", 8, 0)
    end
end

local function Refresh()
    local mode, anchor = Mode()
    local show = Enabled() and mode ~= nil and not walking and not inCombat
    if show then
        if mode ~= Panel.mode then
            -- Another kind of view than the last one: its own first step. The same kind
            -- (the list, then the planning view) keeps the step it is at.
            Panel.mode = mode
            Start(mode)
        end
        if anchor ~= Panel.anchor or not frame:IsShown() then
            Panel.anchor = anchor
            Place(mode, anchor)
        end
    end
    frame:SetShown(show)
end
Panel.Refresh = Refresh

-- Buttons ------------------------------------------------------------------------

local function ChatLine(text)
    DEFAULT_CHAT_FRAME:AddMessage(text, GREEN[1], GREEN[2], GREEN[3])
end

local function ScreenLine(text)
    if UIErrorsFrame then UIErrorsFrame:AddMessage(text, GREEN[1], GREEN[2], GREEN[3], 1) end
end

local function OnDone(summary, info)
    walking = false
    if info.stopped or info.shots == 0 then
        SetStep("Stopped: " .. tostring(info.stopped or "nothing to show") .. ". Press 1 again", RED, Panel.walkButton)
        status:SetText(info.shots .. " screenshots taken before it stopped.")
        Refresh()
        return
    end
    SetStep("Step 2 of 2: press 2 now", GREEN, Panel.reloadButton)
    status:SetText(string.format("Done: %d screenshots%s. After the reload run 'make get'.", info.shots,
        info.failed > 0 and (", " .. info.failed .. " failed") or ""))
    Refresh()
    PlaySound(SOUNDKIT.READY_CHECK)
    ScreenLine("LPShots: done - press 2 on the panel")
    -- The panel as it stands now, for the report.
    if frame:IsShown() then
        C_Timer.After(0.3, function()
            if frame:IsShown() then NS.Walk:Snap("probe-panel", frame) end
        end)
    end
end

Panel.walkButton:SetScript("OnClick", function()
    if Panel.mode == "report" then
        local lines = NS.Walk:KeepSales()
        if not lines then
            status:SetText("LazyProf has no sales report here.")
            return
        end
        _G.LPShotsDB.awaitingGet = true
        SetStep("Step 2 of 2: press 2 now", GREEN, Panel.reloadButton)
        status:SetText(string.format("Kept: the sales report, %d lines, no screenshots. After the reload run 'make get'.", lines))
        PlaySound(SOUNDKIT.READY_CHECK)
        return
    end
    local ok, why = NS.Walk:Start({
        onStart = function()
            walking = true
            Refresh()
        end,
        onDone = OnDone,
    })
    if not ok then status:SetText(why) end
end)

Panel.reloadButton:SetScript("OnClick", function()
    if InCombatLockdown() then return end
    ReloadUI()
end)

-- The switch in LazyProf's options, and what tells the panel to look again ---------

local function AddSwitch(addon)
    local group = addon.options and addon.options.args and addon.options.args.debug
    if not (group and group.args) then return end
    group.args.lpshotsPanel = {
        name = "Screenshot panel (LPShots test tool)",
        desc = "Show the LPShots panel beside the LazyProf window while a profession window is open. " ..
               "Its button 1 walks the window and takes screenshots, button 2 reloads to save the report.",
        type = "toggle",
        order = 90,
        width = "full",
        get = function() return Enabled() end,
        set = function(_, value)
            _G.LPShotsDB = _G.LPShotsDB or {}
            _G.LPShotsDB.panelOff = not value or nil
            Refresh()
        end,
    }
end

-- The LazyProf window is built the first time it shows: its frame is hooked
-- then, and every change of what it shows asks the panel to look again.
local function WatchWindow(addon)
    local window = addon.GuideWindow
    if not window then return end
    local hooked = false
    local function HookFrame()
        if hooked or not window.frame then return end
        hooked = true
        window.frame:HookScript("OnShow", Refresh)
        window.frame:HookScript("OnHide", Refresh)
    end
    HookFrame()
    hooksecurefunc(window, "Build", function()
        HookFrame()
        Refresh()
    end)
    hooksecurefunc(window, "ApplyMode", Refresh)
end

-- The list of professions is built the first time it is asked for.
local function WatchList(addon)
    local browser = addon.ProfessionBrowser
    if not (browser and browser.Show) then return end
    local hooked = false
    hooksecurefunc(browser, "Show", function()
        if not hooked and browser.frame then
            hooked = true
            browser.frame:HookScript("OnShow", Refresh)
            browser.frame:HookScript("OnHide", Refresh)
        end
        Refresh()
    end)
end

frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        _G.LPShotsDB = _G.LPShotsDB or {}
        local addon = Addon()
        if addon and not addon.dependencyCheckFailed then
            WatchWindow(addon)
            WatchList(addon)
            AddSwitch(addon)
        end
        Start()
        if _G.LPShotsDB.awaitingGet then
            -- The reload after a walk: the report is on disk now.
            _G.LPShotsDB.awaitingGet = nil
            C_Timer.After(3, function()
                local text = "LPShots: the report is saved. Now run 'make get' on the computer."
                ScreenLine(text)
                ChatLine(text)
            end)
        else
            C_Timer.After(3, function()
                ChatLine(Enabled()
                    and "LPShots is on: open a profession, its panel comes at the bottom right of the LazyProf window. "
                        .. "Without one: LazyProf's minimap button, the panel comes beside what it opens."
                    or "LPShots: the panel is switched off (LazyProf options, Debug, Screenshot panel).")
            end)
        end
        Refresh()
        return
    end
    inCombat = (event == "PLAYER_REGEN_DISABLED")
    Refresh()
end)
