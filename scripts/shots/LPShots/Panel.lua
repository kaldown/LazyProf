-- LPShots/Panel.lua
--
-- The probe's small panel: two numbered buttons and a status line. Nothing
-- is typed in game. 1 walks the LazyProf window and takes the screenshots;
-- 2 reloads the interface, which is when the game writes the report to disk.

local ADDON_NAME, NS = ...

local Panel = {}
NS.Panel = Panel

local frame = CreateFrame("Frame", "LPShotsPanel", UIParent)
Panel.frame = frame
frame:SetSize(250, 104)
frame:SetPoint("TOP", UIParent, "TOP", 0, -140)
frame:SetFrameStrata("DIALOG")
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)

local bg = frame:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints(frame)
bg:SetColorTexture(0, 0, 0, 0.85)

local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOP", frame, "TOP", 0, -8)
title:SetText("LPShots - LazyProf test tool")

local function Button(text, y)
    local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    button:SetSize(226, 22)
    button:SetPoint("TOP", frame, "TOP", 0, y)
    button:SetText(text)
    return button
end

Panel.walkButton = Button("1  Walk the window, take screenshots", -26)
Panel.reloadButton = Button("2  Reload (saves the report)", -50)

local status = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
Panel.status = status
status:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -76)
status:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
status:SetJustifyH("LEFT")
status:SetWordWrap(true)
status:SetText("Open a profession, then press 1.")

local hiddenForWalk, hiddenForCombat = false, false

local function Refresh()
    frame:SetShown(not hiddenForWalk and not hiddenForCombat)
end

Panel.walkButton:SetScript("OnClick", function()
    local ok, why = NS.Walk:Start({
        onStart = function()
            hiddenForWalk = true
            Refresh()
        end,
        onStatus = function(text) status:SetText(text) end,
        onDone = function(summary)
            hiddenForWalk = false
            status:SetText(summary)
            Refresh()
        end,
    })
    if not ok then status:SetText(why) end
end)

Panel.reloadButton:SetScript("OnClick", function()
    if InCombatLockdown() then return end
    ReloadUI()
end)

frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(_, event)
    hiddenForCombat = (event == "PLAYER_REGEN_DISABLED")
    Refresh()
end)
