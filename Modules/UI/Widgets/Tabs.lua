-- Modules/UI/Widgets/Tabs.lua
-- Bottom tabs for a window, one implementation per client family, chosen once
-- at load (like the dropdown widget).
--
--   local tabs = LazyProf.Widgets.CreateTabs(frame, { "Crafts", "Shopping" }, onSelect)
--   tabs:Select(index)       show a tab as selected (does not call onSelect)
--   tabs:GetSelected()
--   tabs.buttons[index]
--   tabs:Show(order)         show only the tabs whose indices `order` lists,
--                            left to right in that order (e.g. { 3, 2 }); the
--                            others are hidden. The first is put where tab 1
--                            sits, each next one beside the one before it,
--                            with the family's own anchor (below). Indices,
--                            labels and onSelect do not change. Without a
--                            call every tab shows as created. An index given
--                            twice counts once (the first time); one with no
--                            button is skipped. Show does not change which
--                            tab is selected: the caller selects a shown one.
--   tabs:SetLabel(index, text)
--                            another text on a tab ("Shopping (2)"); the tab
--                            takes the width the text needs. No tab is
--                            anchored again: the ones after it hang on its
--                            edge and follow. An index with no button is
--                            skipped
--   onSelect(index) runs when the player clicks a tab.
--
-- Show anchors by hand and never calls PanelTemplates_SetNumTabs again: that
-- helper anchors tab i to tab i-1 by index (PanelTemplates_AnchorTabs,
-- SharedUIPanelTemplates.lua:558-563) and would undo the order. Select stays
-- safe after it: PanelTemplates_SetTab (:441) only stores frame.selectedTab
-- and runs PanelTemplates_UpdateTabs (:454), which calls Select / Deselect /
-- SetDisabledTabState on each tab (:611, :629, :653): they show or hide the
-- tab's own art pieces and move its text, never the tab itself and never its
-- anchor. Selecting a hidden tab therefore leaves it hidden.
--
-- The window must have a global name: the stock tab helpers find tab i as
-- <FrameName>Tab<i>. The helpers keep the tab count and the selected tab in
-- frame.numTabs / frame.selectedTab.
--
-- forever - PanelTabButtonTemplate driven by PanelTemplates_SetNumTabs /
--   PanelTemplates_SetTab (Blizzard UI source 1.60.1, Interface/AddOns/
--   Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml:932 and
--   SharedUIPanelTemplates.lua:441, 542). SetNumTabs anchors tabs 2..n to the
--   tab before them itself (:557-563), so only tab 1 is anchored here, where
--   Blizzard puts it under a framed window
--   (Blizzard_InspectUI/Camelot/Blizzard_InspectUI.xml:17). The character-
--   frame tab template of the Classic clients is not loaded on this client.
-- classic - CharacterFrameTabButtonTemplate, the Classic clients' own tab.
--   Whether their SetNumTabs anchors the tabs is not confirmed, so every tab
--   is anchored here and only the select / resize helpers are used, each
--   guarded.
local ADDON_NAME, LazyProf = ...

LazyProf.Widgets = LazyProf.Widgets or {}
local Widgets = LazyProf.Widgets

local Tabs = {}
Tabs.__index = Tabs

function Tabs:GetSelected()
    return self.selected
end

local function OnTabClick(tabs, index)
    if tabs.selected == index then return end
    tabs:Select(index)
    if PlaySound and SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB then
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
    end
    tabs.onSelect(index)
end

local function MakeButtons(tabs, frame, labels, template)
    local name = frame:GetName()
    assert(name, "a window with tabs needs a global name")
    for i, label in ipairs(labels) do
        local button = CreateFrame("Button", name .. "Tab" .. i, frame, template)
        button:SetID(i)
        button:SetText(label)
        button:SetScript("OnClick", function() OnTabClick(tabs, i) end)
        tabs.buttons[i] = button
    end
end

-- Where tab 1 sits under the window, on both families.
local FIRST_ANCHOR = { "TOPLEFT", "BOTTOMLEFT", 11, 2 }

function Tabs:Show(order)
    local wanted, list = {}, {}
    for _, index in ipairs(order) do
        if not wanted[index] and self.buttons[index] then
            wanted[index] = true
            list[#list + 1] = index
        end
    end
    for index, button in ipairs(self.buttons) do
        if not wanted[index] then button:Hide() end
    end
    local previous
    for _, index in ipairs(list) do
        local button = self.buttons[index]
        button:ClearAllPoints()
        if previous then
            local a = self.nextAnchor
            button:SetPoint(a[1], previous, a[2], a[3], a[4])
        else
            button:SetPoint(FIRST_ANCHOR[1], self.frame, FIRST_ANCHOR[2], FIRST_ANCHOR[3], FIRST_ANCHOR[4])
        end
        button:Show()
        previous = button
    end
end

-- The width is the client's own helper's (WoW Forever:
-- PanelTemplates_TabResize, SharedUIPanelTemplates.lua:477: the text's width
-- and the padding, never narrower than the tab's side art), which sets the
-- text's and the tab's width and no anchor.
function Tabs:SetLabel(index, text)
    local button = self.buttons[index]
    if not button then return end
    button:SetText(text)
    self:Resize(button)
end

-- Forever -----------------------------------------------------------------

local ForeverTabs = setmetatable({}, { __index = Tabs })
ForeverTabs.__index = ForeverTabs
-- As PanelTemplates_AnchorTabs puts tab i beside tab i-1.
ForeverTabs.nextAnchor = { "TOPLEFT", "TOPRIGHT", 3, 0 }

local function CreateForever(frame, labels, onSelect)
    local tabs = setmetatable({ frame = frame, buttons = {}, onSelect = onSelect }, ForeverTabs)
    MakeButtons(tabs, frame, labels, "PanelTabButtonTemplate")
    tabs.buttons[1]:SetPoint(FIRST_ANCHOR[1], frame, FIRST_ANCHOR[2], FIRST_ANCHOR[3], FIRST_ANCHOR[4])
    PanelTemplates_SetNumTabs(frame, #labels)
    return tabs
end

function ForeverTabs:Select(index)
    self.selected = index
    PanelTemplates_SetTab(self.frame, index)
end

-- With what the template's own OnShow passes (PanelTabButtonMixin:OnShow,
-- SharedUIPanelTemplates.lua:264), so showing the tab again changes nothing.
function ForeverTabs:Resize(button)
    local frame = self.frame
    PanelTemplates_TabResize(button, frame.tabPadding, nil, frame.minTabWidth, frame.maxTabWidth)
end

-- Classic -----------------------------------------------------------------

local ClassicTabs = setmetatable({}, { __index = Tabs })
ClassicTabs.__index = ClassicTabs
ClassicTabs.nextAnchor = { "LEFT", "RIGHT", -16, 0 }

function ClassicTabs:Resize(button)
    if PanelTemplates_TabResize then
        PanelTemplates_TabResize(button, 0)
    end
end

local function CreateClassic(frame, labels, onSelect)
    local tabs = setmetatable({ frame = frame, buttons = {}, onSelect = onSelect }, ClassicTabs)
    MakeButtons(tabs, frame, labels, "CharacterFrameTabButtonTemplate")
    frame.numTabs = #labels
    for i, button in ipairs(tabs.buttons) do
        if i == 1 then
            button:SetPoint(FIRST_ANCHOR[1], frame, FIRST_ANCHOR[2], FIRST_ANCHOR[3], FIRST_ANCHOR[4])
        else
            local a = ClassicTabs.nextAnchor
            button:SetPoint(a[1], tabs.buttons[i - 1], a[2], a[3], a[4])
        end
        tabs:Resize(button)
    end
    return tabs
end

function ClassicTabs:Select(index)
    self.selected = index
    if PanelTemplates_SetTab then
        PanelTemplates_SetTab(self.frame, index)
    end
end

-- Chosen once ---------------------------------------------------------------

local create = (LazyProf.ClientFamily == "forever") and CreateForever or CreateClassic

function Widgets.CreateTabs(frame, labels, onSelect)
    local tabs = create(frame, labels, onSelect)
    tabs:Select(1)
    return tabs
end
