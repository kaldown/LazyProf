-- LPShots/Panel.lua
--
-- The probe's small panel: two numbered buttons, and a line that says which
-- one is next. Nothing is typed in game. 1 walks the LazyProf window and
-- takes the screenshots; 2 reloads the interface, which is when the game
-- writes the report to disk.
--
-- LPShots enabled in the addon list is all it needs: the panel shows while
-- the LazyProf window is shown and goes with it, whatever opened the window: a
-- profession window, or a pick in the list of LazyProf's minimap button. (Not
-- with that list itself: the panel comes once something is picked.) Button 1
-- always walks. A line in the chat after login says that it is loaded. A switch in LazyProf's
-- options (Debug, "Screenshot panel") turns it off; the switch is kept in the
-- probe's own saved table and is put into the options from here: LazyProf
-- knows nothing of it.

local ADDON_NAME, NS = ...

local Panel = {}
NS.Panel = Panel

local GREEN, YELLOW, RED = { 0.2, 1, 0.2 }, { 1, 0.82, 0 }, { 1, 0.3, 0.3 }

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

Panel.walkButton = Button("1  Walk the window, take screenshots", -46)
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

local function Start()
    SetStep("Step 1 of 2: press 1", YELLOW, Panel.walkButton)
    status:SetText("Keep the mouse off the LazyProf window until the sound says it is done.")
end

-- Showing and hiding ------------------------------------------------------------

local walking, inCombat = false, false

local function Addon()
    return _G.LazyProf
end

local function Enabled()
    return not (type(_G.LPShotsDB) == "table" and _G.LPShotsDB.panelOff)
end

-- The LazyProf window's frame while it is shown, in any of its modes.
local function ShownFrame()
    local window = Addon() and Addon().GuideWindow
    local shown = window and window.frame
    return shown and shown:IsShown() and shown or nil
end

-- Beside the window's bottom right corner (recipe details opens at its top right), unless
-- the player dragged the panel somewhere.
local function Refresh()
    local anchor = ShownFrame()
    local show = Enabled() and anchor ~= nil and not walking and not inCombat
    if show and not frame:IsShown() and not Panel.moved then
        frame:ClearAllPoints()
        frame:SetPoint("BOTTOMLEFT", anchor, "BOTTOMRIGHT", 8, 0)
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

-- No view changes while the plan data is gathered: said once, so that nobody takes it for the end.
local gathering = false
local function OnStatus(text)
    local now = text:find("^plan data") ~= nil
    if now and not gathering then ScreenLine("LPShots: working out plans, wait for the sound") end
    gathering = now
end

local function OnDone(summary, info)
    gathering = false
    walking = false
    if info.stopped or info.shots == 0 then
        SetStep("Stopped: " .. tostring(info.stopped or "nothing to show") .. ". Press 1 again", RED, Panel.walkButton)
        status:SetText(info.shots .. " screenshots taken before it stopped.")
        Refresh()
        return
    end
    SetStep("Step 2 of 2: press 2 now", GREEN, Panel.reloadButton)
    local wrong = info.wrong or 0
    status:SetText(string.format("Done: %d screenshots%s%s. After the reload run 'make get'.", info.shots,
        info.failed > 0 and (", " .. info.failed .. " failed") or "",
        wrong > 0 and (", " .. wrong .. (wrong == 1 and " check wrong" or " checks wrong")) or ""))
    Refresh()
    PlaySound(SOUNDKIT.READY_CHECK)
    ScreenLine("LPShots: done - press 2 on the panel")
end

Panel.walkButton:SetScript("OnClick", function()
    local ok, why = NS.Walk:Start({
        onStart = function()
            walking = true
            Refresh()
        end,
        onStatus = OnStatus,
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
        desc = "Show the LPShots panel beside the LazyProf window. " ..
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

frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        _G.LPShotsDB = _G.LPShotsDB or {}
        local addon = Addon()
        if addon and not addon.dependencyCheckFailed then
            WatchWindow(addon)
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
                    and "LPShots is on: open a profession, or pick one from LazyProf's minimap button. "
                        .. "Its panel comes at the bottom right of the LazyProf window."
                    or "LPShots: the panel is switched off (LazyProf options, Debug, Screenshot panel).")
            end)
        end
        Refresh()
        return
    end
    inCombat = (event == "PLAYER_REGEN_DISABLED")
    Refresh()
end)
