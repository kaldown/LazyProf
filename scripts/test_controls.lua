-- scripts/test_controls.lua
--
-- The window's widget layer: tabs (one template per client family), the
-- button group, numeric input, checkbox, search box, resize bounds and the
-- row list that draws the tabs' row descriptors with pooled rows.
--
-- Run from the addon root:  lua5.1 scripts/test_controls.lua

package.path = "./?.lua;" .. package.path
local fakeui = require("scripts.lib.fakeui")
local T = require("scripts.lib.check").new()

-- (`kit`: with the kit, which the button group and the stepper draw with; the
-- rows then show money as coins.)
local function load(family, kit)
    local ui = fakeui.install({ family = family })
    local addon = { ClientFamily = family, Widgets = {} }
    for _, path in ipairs({
        "Modules/UI/Widgets/RowPool.lua",
        "Modules/UI/Widgets/Controls.lua",
        "Modules/UI/Widgets/Slider.lua",
        "Modules/UI/Widgets/Tabs.lua",
        "Modules/UI/Widgets/RowList.lua",
    }) do
        assert(loadfile(path))("LazyProf", addon)
    end
    if kit then assert(loadfile("Modules/UI/Widgets/Kit.lua"))("LazyProf", addon) end
    return ui, addon.Widgets, addon
end

-- The slider: one implementation per client family, same behaviour. Moving
-- the handle only reports values; letting go commits once.
for _, family in ipairs({ "forever", "classic" }) do
    T.section(family .. " slider", function()
        local p = family .. " slider: "
        local ui, W = load(family)
        local parent = CreateFrame("Frame", nil, UIParent)
        local moving, released = {}, {}
        local slider = W.CreateSlider(parent, "TestSlider", {
            onChanging = function(v) moving[#moving + 1] = v end,
            onReleased = function(v) released[#released + 1] = v end,
        })
        local frame = slider.frame
        local function calls() return table.concat(moving, ",") .. " / " .. table.concat(released, ",") end
        local function reset() moving, released = {}, {} end
        -- No range ever reaches the frame empty or the wrong way round.
        local function rangesSound()
            for _, range in ipairs(frame.rangeCalls) do
                if not (range[1] < range[2]) then return false end
            end
            return #frame.rangeCalls > 0
        end

        T.eq(p .. "a slider frame", frame.ftype, "Slider")
        T.eq(p .. "with the given name", frame.name, "TestSlider")
        T.check(p .. "child of the given parent", frame.parent == parent)
        if family == "forever" then
            T.eq(p .. "the client's plain slider", frame.template, "MinimalSliderTemplate")
            T.check(p .. "no thumb of its own", frame.thumbTexture == nil)
        else
            T.check(p .. "no template", frame.template == nil)
            T.eq(p .. "horizontal", frame.orientation, "HORIZONTAL")
            T.eq(p .. "the stock thumb", frame.thumbTexture and frame.thumbTexture.texture,
                "Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
            T.check(p .. "a track of its own", slider.track ~= nil and slider.track.kind == "Texture")
            T.check(p .. "a size of its own", frame.height > 0)
            -- The track has to show on a dark window: a light grey, nearly
            -- opaque, with a thin darker edge drawn under it.
            local c, e = slider.track.vertexColor, slider.trackEdge and slider.trackEdge.vertexColor
            T.check(p .. "the track is a light grey", c[1] >= 0.3 and c[1] == c[2] and c[2] == c[3] and c[4] >= 0.85, table.concat(c, ","))
            T.check(p .. "with a darker edge", e ~= nil and e[1] < c[1] and e[4] >= 0.8)
            T.check(p .. "the edge is a little larger than the track", slider.trackEdge ~= nil
                and slider.trackEdge.height == slider.track.height + 2)
            T.check(p .. "and drawn under it", slider.trackEdge ~= nil and slider.trackEdge.layer == "BACKGROUND"
                and slider.track.layer == "BORDER")
        end
        T.eq(p .. "whole steps", frame.step, 1)
        T.check(p .. "steps obeyed while dragging", frame.obeyStep == true)
        slider:SetPoint("TOPLEFT", parent, "TOPLEFT", 14, -80)
        T.check(p .. "SetPoint places the frame", frame.points[1][1] == "TOPLEFT" and frame.points[1][4] == 14)

        -- Set from code: silent.
        slider:SetRange(117, 300, 225)
        T.eq(p .. "range on the frame", frame.min .. "-" .. frame.max, "117-300")
        T.eq(p .. "value on the frame", frame.value, 225)
        T.eq(p .. "GetValue", slider:GetValue(), 225)
        T.check(p .. "enabled when there is room", frame.enabled == true)
        slider:SetValue(200)
        T.eq(p .. "SetValue moves the handle", frame.value, 200)
        slider:SetValue(999)
        T.eq(p .. "a value above the range is held at its end", slider:GetValue(), 300)
        slider:SetValue(1)
        T.eq(p .. "a value below it at its start", slider:GetValue(), 117)
        slider:SetValue(224.6)
        T.eq(p .. "values are whole numbers", slider:GetValue(), 225)
        T.eq(p .. "values set from code call neither callback", calls(), " / ")
        T.check(p .. "not held", slider:IsHeld() == false)

        -- Dragging reports every new value and commits nothing.
        ui.fire(frame, "OnMouseDown", "LeftButton")
        T.check(p .. "held while the button is down", slider:IsHeld() == true)
        ui.slide(frame, 117)
        ui.slide(frame, 130)
        ui.slide(frame, 160)
        T.eq(p .. "dragging: a call per value, nothing released", calls(), "117,130,160 / ")
        ui.slide(frame, 160)
        ui.slide(frame, 160.3)
        T.eq(p .. "dragging: the same whole number is not reported twice", #moving, 3)
        T.eq(p .. "GetValue follows the drag", slider:GetValue(), 160)

        -- A redraw while the handle is held leaves it alone.
        slider:SetRange(120, 300, 300)
        T.eq(p .. "SetRange while held: range untouched", frame.min .. "-" .. frame.max, "117-300")
        T.eq(p .. "SetRange while held: value untouched", slider:GetValue(), 160)
        slider:SetValue(250)
        T.eq(p .. "SetValue while held: ignored too", slider:GetValue(), 160)

        -- Letting go commits once.
        ui.fire(frame, "OnMouseUp", "LeftButton")
        T.eq(p .. "letting go releases once, with the value", calls(), "117,130,160 / 160")
        T.check(p .. "no longer held", slider:IsHeld() == false)
        ui.fire(frame, "OnMouseUp", "LeftButton")
        T.eq(p .. "a second mouse-up releases nothing", #released, 1)

        -- Back where it was committed: nothing to commit.
        reset()
        ui.fire(frame, "OnMouseDown", "LeftButton")
        ui.slide(frame, 200)
        ui.slide(frame, 160)
        ui.fire(frame, "OnMouseUp", "LeftButton")
        T.eq(p .. "dragged away and back: moving reported, nothing released", calls(), "200,160 / ")

        -- A click that moves nothing.
        ui.fire(frame, "OnMouseDown", "LeftButton")
        ui.fire(frame, "OnMouseUp", "LeftButton")
        T.eq(p .. "a click that moves nothing calls nothing", calls(), "200,160 / ")

        -- Any mouse button holds the handle and lets it go.
        reset()
        ui.fire(frame, "OnMouseDown", "RightButton")
        T.check(p .. "another mouse button holds it too", slider:IsHeld() == true)
        ui.slide(frame, 150)
        ui.slide(frame, 140)
        T.eq(p .. "a drag with another button: values reported, nothing released", calls(), "150,140 / ")
        ui.fire(frame, "OnMouseUp", "RightButton")
        T.eq(p .. "and its release commits once", calls(), "150,140 / 140")
        T.check(p .. "after which it is not held", slider:IsHeld() == false)
        -- ...also while the client calls the handle dragged.
        reset()
        ui.fire(frame, "OnMouseDown", "MiddleButton")
        frame.draggingThumb = true
        ui.slide(frame, 160)
        frame.draggingThumb = false
        ui.fire(frame, "OnMouseUp", "MiddleButton")
        T.eq(p .. "another button's release is not lost while the handle counts as dragged", calls(), "160 / 160")

        -- A value from the player with no button held commits at once.
        reset()
        ui.slide(frame, 180)
        T.eq(p .. "moved without a held button: committed at once", calls(), "180 / 180")

        -- The client says the handle is being dragged although no mouse-down
        -- was seen: values still wait for the release.
        reset()
        frame.draggingThumb = true
        ui.slide(frame, 190)
        T.eq(p .. "the client's own drag state also counts as held", calls(), "190 / ")
        T.check(p .. "IsHeld says so", slider:IsHeld() == true)
        frame.draggingThumb = false
        ui.fire(frame, "OnMouseUp", "LeftButton")
        T.eq(p .. "and its release commits", calls(), "190 / 190")

        -- The button is let go where the slider hears nothing of it (no
        -- mouse-up script): once no mouse button is down the hold is over,
        -- and it ends like a release.
        reset()
        slider:SetRange(117, 300, 225)
        ui.fire(frame, "OnMouseDown", "LeftButton")
        ui.slide(frame, 200)
        slider:SetRange(120, 300, 225)
        T.eq(p .. "button still down: a redraw is ignored", frame.min .. ":" .. slider:GetValue(), "117:200")
        ui.release("LeftButton")
        T.eq(p .. "let go unheard: nothing happens by itself", calls(), "200 / ")
        slider:SetRange(120, 300, 225)
        T.eq(p .. "let go unheard, then a redraw: committed once", calls(), "200 / 200")
        T.check(p .. "let go unheard: no longer held", slider:IsHeld() == false)
        T.eq(p .. "let go unheard: the redraw is taken", frame.min .. ":" .. slider:GetValue(), "120:225")
        slider:SetRange(117, 300, 225)
        T.eq(p .. "let go unheard: a second redraw commits nothing more", #released, 1)
        ui.fire(frame, "OnMouseUp", "LeftButton")
        T.eq(p .. "let go unheard: nor does a mouse-up that comes late", #released, 1)
        -- Asking whether it is held finds it as well.
        reset()
        ui.fire(frame, "OnMouseDown", "LeftButton")
        ui.slide(frame, 190)
        ui.release()
        T.check(p .. "let go unheard: asking finds the hold over", slider:IsHeld() == false)
        T.eq(p .. "and commits", calls(), "190 / 190")
        -- So does a value set from code.
        reset()
        ui.fire(frame, "OnMouseDown", "LeftButton")
        ui.slide(frame, 180)
        ui.release()
        slider:SetValue(250)
        T.eq(p .. "let go unheard, then a value from code: committed once, then set", calls() .. " " .. slider:GetValue(), "180 / 180 250")
        -- When the mouse-up does arrive, nothing is committed twice.
        reset()
        ui.fire(frame, "OnMouseDown", "LeftButton")
        ui.slide(frame, 210)
        ui.fire(frame, "OnMouseUp", "LeftButton")
        slider:SetRange(117, 300, 210)
        T.check(p .. "mouse-up heard: not held", slider:IsHeld() == false)
        T.eq(p .. "mouse-up heard: one commit, also after a redraw", calls(), "210 / 210")
        -- While the client still calls the handle dragged the hold is not over.
        reset()
        ui.fire(frame, "OnMouseDown", "LeftButton")
        frame.draggingThumb = true
        ui.slide(frame, 170)
        ui.release()
        T.check(p .. "no button down but the handle still counts as dragged: held", slider:IsHeld() == true)
        T.eq(p .. "and nothing is committed yet", #released, 0)
        frame.draggingThumb = false
        T.check(p .. "once it no longer does: over", slider:IsHeld() == false)
        T.eq(p .. "and committed once", calls(), "170 / 170")
        -- A press that moved nothing and was let go unheard commits nothing.
        reset()
        ui.fire(frame, "OnMouseDown", "LeftButton")
        ui.release()
        T.check(p .. "a press let go unheard without a move: over", slider:IsHeld() == false)
        T.eq(p .. "and nothing to commit", calls(), " / ")
        -- A client that cannot say which buttons are down keeps the hold
        -- until the mouse-up (or until the slider goes out of sight).
        reset()
        local buttonDown = _G.IsMouseButtonDown
        _G.IsMouseButtonDown = nil
        ui.fire(frame, "OnMouseDown", "LeftButton")
        ui.slide(frame, 130)
        ui.release()
        slider:SetRange(120, 300, 225)
        T.check(p .. "no way to ask for the buttons: still held", slider:IsHeld() == true)
        T.eq(p .. "no way to ask: the redraw is ignored, nothing committed", calls() .. " " .. slider:GetValue(), "130 /  130")
        ui.fire(frame, "OnMouseUp", "LeftButton")
        T.eq(p .. "no way to ask: the mouse-up commits", calls(), "130 / 130")
        _G.IsMouseButtonDown = buttonDown

        -- The owner redraws from inside the release (a new path arrives):
        -- that range is taken, even if the client still calls the handle
        -- dragged while its mouse-up script runs.
        local redraw = W.CreateSlider(parent, nil, {})
        redraw.onReleased = function() redraw:SetRange(118, 300, 118) end
        redraw:SetRange(117, 300, 225)
        ui.fire(redraw.frame, "OnMouseDown", "LeftButton")
        redraw.frame.draggingThumb = true
        ui.slide(redraw.frame, 117)
        ui.fire(redraw.frame, "OnMouseUp", "LeftButton")
        redraw.frame.draggingThumb = false
        T.eq(p .. "a range set from inside the release is applied", redraw.frame.min .. ":" .. redraw:GetValue(), "118:118")

        -- Hidden while held (combat, the window closing): the hold is gone,
        -- nothing is committed.
        reset()
        ui.fire(frame, "OnMouseDown", "LeftButton")
        ui.slide(frame, 210)
        frame:Hide()
        T.check(p .. "hiding the frame clears the hold", slider:IsHeld() == false)
        T.eq(p .. "and commits nothing", #released, 0)
        frame:Show()
        ui.fire(frame, "OnMouseUp", "LeftButton")
        T.eq(p .. "a late mouse-up commits nothing either", #released, 0)
        slider:SetRange(117, 300, 190)
        T.eq(p .. "the next range puts the handle back", slider:GetValue(), 190)
        -- ...also when it is a parent that was hidden.
        ui.fire(frame, "OnMouseDown", "LeftButton")
        parent:Hide()
        T.check(p .. "a hidden parent clears the hold as well", slider:IsHeld() == false)
        parent:Show()
        slider:SetRange(117, 300, 225)
        T.eq(p .. "and the next range is applied", slider:GetValue(), 225)

        -- No room to move: disabled, and never an empty or inverted range.
        reset()
        slider:SetRange(300, 300, 300)
        T.check(p .. "no room: disabled", frame.enabled == false)
        T.check(p .. "no room: the frame still has a real range", frame.min < frame.max)
        T.eq(p .. "no room: the value is the end", slider:GetValue(), 300)
        slider:SetRange(300, 299, 300)
        T.check(p .. "inverted: disabled", frame.enabled == false)
        T.check(p .. "inverted: the frame still has a real range", frame.min < frame.max)
        T.check(p .. "no range ever reached the frame empty or inverted", rangesSound())
        ui.fire(frame, "OnMouseDown", "LeftButton")
        T.check(p .. "a disabled slider is not held by a press", slider:IsHeld() == false)
        slider:SetEnabled(true)
        T.check(p .. "it cannot be enabled without room", frame.enabled == false)
        slider:SetRange(117, 300, 225)
        T.check(p .. "room again: enabled again", frame.enabled == true)
        slider:SetEnabled(false)
        T.check(p .. "SetEnabled(false) disables", frame.enabled == false)
        slider:SetRange(117, 300, 225)
        T.check(p .. "and a new range does not enable it by itself", frame.enabled == false)
        slider:SetEnabled(true)
        T.check(p .. "SetEnabled(true) enables", frame.enabled == true)
        T.eq(p .. "none of that called a callback", calls(), " / ")

        -- Callbacks are optional.
        local bare = W.CreateSlider(parent, nil)
        bare:SetRange(1, 10, 5)
        ui.slide(bare.frame, 7)
        T.eq(p .. "works without callbacks", bare:GetValue(), 7)
    end)
end

for _, family in ipairs({ "forever", "classic" }) do
    T.section(family .. " tabs", function()
        local p = family .. " tabs: "
        local ui, W = load(family)
        local frame = CreateFrame("Frame", "TestWindow", UIParent)
        local picked = {}
        local tabs = W.CreateTabs(frame, { "Guide", "Steps", "Shopping" }, function(i) picked[#picked + 1] = i end)
        local template = family == "forever" and "PanelTabButtonTemplate" or "CharacterFrameTabButtonTemplate"
        T.eq(p .. "three tab buttons", #tabs.buttons, 3)
        T.eq(p .. "the family's template", tabs.buttons[1].template, template)
        T.eq(p .. "named <Frame>Tab<i>", tabs.buttons[2].name, "TestWindowTab2")
        T.eq(p .. "ids set", tabs.buttons[3]:GetID(), 3)
        T.eq(p .. "labels set", tabs.buttons[3].text, "Shopping")
        T.eq(p .. "tab 1 anchored under the window", tabs.buttons[1].points[1][3], "BOTTOMLEFT")
        T.eq(p .. "tab count stored on the window", frame.numTabs, 3)
        T.eq(p .. "tab 1 selected at first", tabs:GetSelected(), 1)
        T.eq(p .. "the stock helper was told", frame.selectedTab, 1)
        if family == "forever" then
            T.eq(p .. "only tab 1 is anchored by hand", #tabs.buttons[2].points, 0)
            T.eq(p .. "the stock helper anchors the rest", ui.tabCalls.setNumTabs, 1)
        else
            T.eq(p .. "each tab anchored by hand", #tabs.buttons[2].points, 1)
            T.eq(p .. "the anchoring helper is not relied on", ui.tabCalls.setNumTabs, 0)
        end
        ui.fire(tabs.buttons[3], "OnClick")
        T.eq(p .. "a click selects the tab", tabs:GetSelected(), 3)
        T.eq(p .. "and calls back once", table.concat(picked, ","), "3")
        ui.fire(tabs.buttons[3], "OnClick")
        T.eq(p .. "clicking the selected tab does nothing", table.concat(picked, ","), "3")
        tabs:Select(2)
        T.eq(p .. "Select does not call back", table.concat(picked, ","), "3")
        T.eq(p .. "Select moves the selection", frame.selectedTab, 2)

        -- Today's anchors, as the window gets them with no Show call.
        local today = {}
        for i = 1, 3 do today[i] = table.concat(ui.tabAnchors["TestWindowTab" .. i], ";") end
        T.eq(p .. "tab 1 at the frame's bottom left", today[1], "TOPLEFT TestWindow BOTTOMLEFT 11 2")
        if family == "classic" then
            T.eq(p .. "tab 2 beside tab 1", today[2], "LEFT TestWindowTab1 RIGHT -16 0")
        end

        -- A strip of chosen tabs, in a chosen order.
        local numTabsCalls = ui.tabCalls.setNumTabs
        local next = family == "forever" and "TOPLEFT %s TOPRIGHT 3 0" or "LEFT %s RIGHT -16 0"
        tabs:Show({ 3, 2 })
        T.check(p .. "Show: a tab not asked for is hidden", tabs.buttons[1].shown == false)
        T.check(p .. "Show: the others are shown", tabs.buttons[2].shown and tabs.buttons[3].shown)
        T.eq(p .. "Show: the first asked for sits where tab 1 sat",
            table.concat(ui.tabAnchors.TestWindowTab3, ";"), "TOPLEFT TestWindow BOTTOMLEFT 11 2")
        T.eq(p .. "Show: the next beside it",
            table.concat(ui.tabAnchors.TestWindowTab2, ";"), next:format("TestWindowTab3"))
        T.eq(p .. "Show: the stock helper is not asked to anchor again", ui.tabCalls.setNumTabs, numTabsCalls)
        T.eq(p .. "Show: the tab count stays", frame.numTabs, 3)
        local before = {}
        for i = 1, 3 do
            before[i] = table.concat(ui.tabAnchors["TestWindowTab" .. i], ";") .. tostring(tabs.buttons[i].shown)
        end
        tabs:Select(1)
        for i = 1, 3 do
            T.eq(p .. "Select of a hidden tab changes no tab " .. i,
                table.concat(ui.tabAnchors["TestWindowTab" .. i], ";") .. tostring(tabs.buttons[i].shown), before[i])
        end
        tabs:Select(3)
        T.eq(p .. "Select of a shown tab still selects", frame.selectedTab, 3)
        T.eq(p .. "and moves no anchor", table.concat(ui.tabAnchors.TestWindowTab2, ";"), next:format("TestWindowTab3"))
        -- An index given twice is taken once, the first time; one with no
        -- button is skipped.
        tabs:Show({ 2, 3, 2, 7 })
        T.eq(p .. "Show: a repeated index is not anchored to itself",
            table.concat(ui.tabAnchors.TestWindowTab2, ";"), "TOPLEFT TestWindow BOTTOMLEFT 11 2")
        T.eq(p .. "Show: the next after it as given",
            table.concat(ui.tabAnchors.TestWindowTab3, ";"), next:format("TestWindowTab2"))
        T.check(p .. "Show: both shown", tabs.buttons[2].shown and tabs.buttons[3].shown)
        tabs:Show({ 1, 2, 3 })
        for i = 1, 3 do
            T.check(p .. "Show all: tab " .. i .. " shown", tabs.buttons[i].shown == true)
        end
        T.eq(p .. "Show all: tab 1 where it was", table.concat(ui.tabAnchors.TestWindowTab1, ";"), today[1])
        T.eq(p .. "Show all: tab 2 beside tab 1", table.concat(ui.tabAnchors.TestWindowTab2, ";"),
            next:format("TestWindowTab1"))
        T.eq(p .. "Show all: tab 3 beside tab 2", table.concat(ui.tabAnchors.TestWindowTab3, ";"),
            next:format("TestWindowTab2"))
        if family == "classic" then
            for i = 1, 3 do
                T.eq(p .. "Show all: tab " .. i .. " as today", table.concat(ui.tabAnchors["TestWindowTab" .. i], ";"), today[i])
            end
        end

        -- A client without the stock helpers must not error (Classic branch).
        if family == "classic" then
            _G.PanelTemplates_SetTab, _G.PanelTemplates_TabResize = nil, nil
            local frame2 = CreateFrame("Frame", "TestWindowB", UIParent)
            local tabs2 = W.CreateTabs(frame2, { "A", "B" }, function() end)
            tabs2:Select(2)
            T.eq(p .. "works without the stock helpers", tabs2:GetSelected(), 2)
        end
    end)
end

T.section("controls", function()
    local ui, W = load("forever", true)
    local parent = CreateFrame("Frame", nil, UIParent)

    -- Button group
    local picked = {}
    local group = W.CreateButtonGroup(parent, {
        { text = "Cheapest", value = "cheapest", width = 72, tooltip = "Least gold" },
        { text = "Fastest", value = "fastest", width = 64 },
    }, function(v) picked[#picked + 1] = v end)
    T.check("group: one quiet button per option, never the red stock one", #group.list == 2
        and group.buttons.cheapest.template == "BackdropTemplate" and group.buttons.fastest.template == "BackdropTemplate")
    T.eq("group: explicit widths", group.buttons.cheapest.width, 72)
    T.eq("group: frame as wide as its buttons", group.frame.width, 136)
    group:SetSelected("cheapest")
    T.eq("group: the selected button is selected", group.buttons.cheapest.selected, true)
    T.eq("group: the other is not", group.buttons.fastest.selected, false)
    T.eq("group: SetSelected does not call back", #picked, 0)
    ui.fire(group.buttons.fastest, "OnClick")
    T.eq("group: a click selects", group:GetSelected(), "fastest")
    T.eq("group: and calls back with the value", table.concat(picked, ","), "fastest")
    T.eq("group: the old one is released", group.buttons.cheapest.selected, false)
    T.eq("group: the new one is selected", group.buttons.fastest.selected, true)
    ui.fire(group.buttons.fastest, "OnClick")
    T.eq("group: clicking the selected one does not call back again", #picked, 1)
    T.eq("group: and it stays selected", group.buttons.fastest.selected, true)
    ui.fire(group.buttons.cheapest, "OnEnter")
    T.check("group: tooltip text", ui.tooltip:Text():find("Least gold", 1, true) ~= nil)

    -- The selected one must be unmistakable: a lighter plate and white text;
    -- the other one dark with grey text.
    local function light(button) return button.backdropColor[1] + button.backdropColor[2] + button.backdropColor[3] end
    T.check("group: the selected plate is lighter", light(group.buttons.fastest) > light(group.buttons.cheapest))
    T.eq("group: its text is white", group.buttons.fastest.normalFont, "GameFontHighlight")
    T.eq("group: the other's is grey", group.buttons.cheapest.normalFont, "GameFontDisable")
    group:SetSelected("cheapest")
    T.check("group: the look follows the selection", light(group.buttons.cheapest) > light(group.buttons.fastest)
        and group.buttons.cheapest.normalFont == "GameFontHighlight" and group.buttons.fastest.normalFont == "GameFontDisable")

    -- Amount input: any text (an amount like "1g 50s"), committed on Enter
    -- only, kept when the callback says so.
    local amounts, accept = {}, true
    local amount = W.CreateAmountInput(parent, "TestAmount", 90, function(text)
        amounts[#amounts + 1] = text
        return accept
    end)
    T.eq("amount: stock input box", amount.template, "InputBoxTemplate")
    T.eq("amount: named", amount.name, "TestAmount")
    T.check("amount: any characters, no auto focus", amount.numeric ~= true and amount.autoFocus == false)
    T.eq("amount: sixteen letters", amount.maxLetters, 16)
    T.eq("amount: its width", amount.width, 90)
    amount:SetValueText("10s")
    T.eq("amount: shows its text", amount.text, "10s")
    T.eq("amount: and gives it back", amount:GetValueText(), "10s")
    amount.focused = true
    amount.text = "1g 50s"
    ui.fire(amount, "OnEnterPressed")
    T.eq("amount: Enter hands the text over", table.concat(amounts, ","), "1g 50s")
    T.eq("amount: a true answer keeps it", amount.text, "1g 50s")
    T.eq("amount: as its value", amount:GetValueText(), "1g 50s")
    T.check("amount: focus dropped", amount.focused == false)
    T.eq("amount: losing focus after Enter commits nothing more", #amounts, 1)
    accept = false
    amount.focused = true
    amount.text = "lots"
    ui.fire(amount, "OnEnterPressed")
    T.eq("amount: a refused text was handed over", amounts[2], "lots")
    T.eq("amount: a refused text gives the old one back", amount.text, "1g 50s")
    T.eq("amount: and the value stays", amount:GetValueText(), "1g 50s")
    accept = true
    amount.focused = true
    amount.text = "3s"
    ui.fire(amount, "OnEscapePressed")
    T.eq("amount: Escape puts the old text back", amount.text, "1g 50s")
    T.eq("amount: and commits nothing", #amounts, 2)
    T.check("amount: and gives the keyboard up", amount.focused == false)
    amount.focused = true
    amount.text = "3s"
    ui.fire(amount, "OnEditFocusLost")
    T.eq("amount: losing focus puts the old text back", amount.text, "1g 50s")
    T.eq("amount: and commits nothing", #amounts, 2)
    -- A redraw while the player types never overwrites the typing.
    amount.focused = true
    amount.text = "7"
    amount:SetValueText("20s")
    T.eq("amount: a redraw while typing leaves the text", amount.text, "7")
    T.eq("amount: but its text is the value in force", amount:GetValueText(), "20s")
    amount:ClearFocus()
    T.eq("amount: after the keyboard goes, the redraw's text", amount.text, "20s")
    amount.focused = true
    amount.text = "9"
    amount:SetValueText("30s")
    ui.fire(amount, "OnEscapePressed")
    T.eq("amount: Escape after a redraw shows the new value, not the stale one", amount.text, "30s")
    accept = false
    amount.focused = true
    amount.text = "x"
    amount:SetValueText("40s")
    ui.fire(amount, "OnEnterPressed")
    T.eq("amount: a refused commit after a redraw shows the redraw's text", amount.text, "40s")
    accept = true
    -- A kept commit that redraws: the view's text wins over the typed one.
    local redraws = W.CreateAmountInput(parent, "TestAmountRedraw", 90, function(text)
        if text == "1g50" then _G.TestAmountRedraw:SetValueText("1g 50s") end
        return true
    end)
    redraws:SetValueText("10s")
    redraws.focused = true
    redraws:SetValueText("15s")   -- a redraw before Enter does not beat a kept commit
    redraws.text = "1g50"
    ui.fire(redraws, "OnEnterPressed")
    T.eq("amount: a commit that redraws shows the view's text", redraws.text, "1g 50s")
    T.eq("amount: as the value", redraws:GetValueText(), "1g 50s")
    redraws.focused = true
    redraws:SetValueText("15s")
    redraws.text = "2s"
    ui.fire(redraws, "OnEnterPressed")
    T.eq("amount: a kept commit without a redraw keeps the typed text", redraws.text, "2s")
    T.eq("amount: as the value too", redraws:GetValueText(), "2s")
    -- No callback: Enter keeps the text, without an error.
    local bare = W.CreateAmountInput(parent, "TestAmountBare", 90)
    bare.focused = true
    bare.text = "5s"
    ui.fire(bare, "OnEnterPressed")
    T.eq("amount: no callback keeps the text", bare.text, "5s")
    amount:SetValueText("20s")
    T.eq("amount: a redraw without focus sets the text", amount.text, "20s")
    T.eq("amount: and the value", amount:GetValueText(), "20s")
    amount:SetValueText(nil)
    T.eq("amount: no text is an empty box", amount.text, "")

    -- Numeric input
    local commits = {}
    local input = W.CreateNumericInput(parent, "TestTarget", 44, 3, function(n)
        commits[#commits + 1] = n
        if n > 300 then return 300 end
    end)
    T.eq("input: stock input box", input.frame.template, "InputBoxTemplate")
    T.check("input: numbers only, no auto focus", input.frame.numeric == true and input.frame.autoFocus == false)
    T.eq("input: max letters", input.frame.maxLetters, 3)
    input:SetValue(300)
    T.eq("input: shows its value", input.frame.text, "300")
    input.frame.focused = true
    input.frame.text = "225"
    ui.fire(input.frame, "OnEnterPressed")
    T.eq("input: Enter commits the number", table.concat(commits, ","), "225")
    T.eq("input: value kept", input:GetValue(), 225)
    T.check("input: focus dropped", input.frame.focused == false)
    T.eq("input: losing focus after Enter does not commit twice", #commits, 1)
    input.frame.focused = true
    input.frame.text = "999"
    ui.fire(input.frame, "OnEnterPressed")
    T.eq("input: Enter commits again", commits[2], 999)
    T.eq("input: the corrected value is shown", input.frame.text, "300")
    -- Only Enter commits: half-typed digits are not a number the player chose.
    input.frame.focused = true
    input.frame.text = "12"
    ui.fire(input.frame, "OnEditFocusLost")
    T.eq("input: losing the keyboard commits nothing", #commits, 2)
    T.eq("input: and puts the value back", input.frame.text, "300")
    input.frame.focused = true
    input.frame.text = "12"
    ui.fire(input.frame, "OnEscapePressed")
    T.eq("input: Escape puts the value back", input.frame.text, "300")
    T.eq("input: and commits nothing", #commits, 2)
    T.check("input: and gives the keyboard up", input.frame.focused == false)
    input.frame.text = ""
    ui.fire(input.frame, "OnEnterPressed")
    T.eq("input: empty text restores the value", input.frame.text, "300")
    T.eq("input: and commits nothing either", #commits, 2)
    -- A value that arrives while the player types: the digits stay when asked
    -- for, the value is known all the same.
    input.frame.focused = true
    input.frame.text = "4"
    input:SetValue(250, true)
    T.eq("input: a value given while typing leaves the digits", input.frame.text, "4")
    T.eq("input: but it is the value", input:GetValue(), 250)
    input.frame.text = "250"
    ui.fire(input.frame, "OnEnterPressed")
    T.eq("input: typing that value changes nothing", #commits, 2)
    input.frame.focused = true
    input.frame.text = "4"
    input:SetValue(260, true)
    ui.fire(input.frame, "OnEditFocusLost")
    T.eq("input: leaving the box shows the value given meanwhile", input.frame.text, "260")
    input.frame.focused = false
    input:SetValue(270, true)
    T.eq("input: not typing: the value is shown at once", input.frame.text, "270")
    input.frame.focused = true
    input.frame.text = "4"
    input:SetValue(280)
    T.eq("input: a plain SetValue replaces what is typed", input.frame.text, "280")
    input.frame.focused = false

    -- Checkbox
    local changes = {}
    local box = W.CreateCheckbox(parent, "TestMargin", "With margin", function(c) changes[#changes + 1] = c end)
    T.eq("checkbox: stock check button", box.frame.template, "UICheckButtonTemplate")
    T.eq("checkbox: its own label", box.label.text, "With margin")
    T.check("checkbox: the label is not the template's", box.label ~= box.frame.Text)
    box:SetChecked(true)
    T.check("checkbox: SetChecked", box:GetChecked() == true)
    T.eq("checkbox: SetChecked does not call back", #changes, 0)
    box.frame.checked = false
    ui.fire(box.frame, "OnClick")
    T.check("checkbox: a click calls back with the new state", #changes == 1 and changes[1] == false)

    -- Search box
    local queries = {}
    local search = W.CreateSearchBox(parent, "TestSearch", "Search recipes...", function(t) queries[#queries + 1] = t end)
    T.eq("search: hint text", search.hint.text, "Search recipes...")
    search.frame.text = "wool"
    ui.fire(search.frame, "OnTextChanged", true)
    T.eq("search: typing calls back", queries[1], "wool")
    T.check("search: hint hidden, clear button shown", search.hint.shown == false and search.clear.shown == true)
    search:SetText("silk")
    T.eq("search: text set by code does not call back", #queries, 1)
    ui.fire(search.clear, "OnClick")
    T.eq("search: clear empties the box", search:GetText(), "")
    T.eq("search: and reports the empty query", queries[2], "")
    T.check("search: hint back", search.hint.shown == true)

    -- Resize bounds
    local modern = { SetResizeBounds = function(self, a, b, c, d) self.bounds = { a, b, c, d } end }
    W.SetResizeBounds(modern, 380, 300, 600, 800)
    T.eq("resize: the single call when the client has it", table.concat(modern.bounds, ","), "380,300,600,800")
    local old = { SetMinResize = function(self, a, b) self.min = { a, b } end,
                  SetMaxResize = function(self, a, b) self.max = { a, b } end }
    W.SetResizeBounds(old, 380, 300, 600, 800)
    T.eq("resize: the old pair otherwise", table.concat(old.min, ",") .. ";" .. table.concat(old.max, ","), "380,300;600,800")
end)

-- A shift-click on anything that stands for an item.
T.section("shift-click links the item", function()
    local ui, W, addon = load("forever", true)
    local list = W.CreateRowList(CreateFrame("Frame", nil, UIParent), "TestLinks")
    list:SetWidth(440)
    -- Every row and control of an item links it, also without a link of its own
    local done = {}
    addon.Client = { GetItemInfo = function(_, id) if id ~= 404 then return "Item " .. id, "link " .. id end end }
    local function mark(name) return function() done[#done + 1] = name end end
    local function shifted(frame, button)
        ui.linked, done, ui.shift = nil, {}, true
        ui.fire(frame, "OnClick", button or "LeftButton")
        ui.shift = false
        return tostring(ui.linked) .. " " .. table.concat(done, ",")
    end
    list:Render({
        { kind = "entry", text = "Leggings", itemId = 8212, cells = {}, onClick = mark("chosen") },
        { kind = "cols", layout = "order", text = "Thick Leather", itemId = 4304, cols = { "1", "", "5s", "6s" },
          colBoxes = { [3] = true }, colButtons = { [1] = { tooltip = { { "Bags 1" } } },
          [3] = { onClick = mark("price"), tooltip = { { "Auctionator" } } } } },
        { kind = "chips", onClick = mark("toggled"), chips = { { icon = "i", text = "Wildvine", itemId = 8153 }, { icon = "i", text = "?" } } },
        { kind = "line", text = "Learn it", linkId = 777, tooltip = { { text = "Learn it" } }, onClick = mark("opened") },
        { kind = "line", text = "Not here yet", itemId = 404, onClick = mark("opened") },
        { kind = "line", text = "No item", onClick = mark("opened") },
    })
    local r = list.rows
    T.eq("link: a recipe, and it is not chosen", shifted(r[1]), "link 8212 ")
    T.eq("link: a reagent", shifted(r[2]), "link 4304 ")
    T.eq("link: on its price, which is not opened", shifted(r[2].colButtons[3]), "link 4304 ")
    T.eq("link: on a cell that only has a tooltip", shifted(r[2].colButtons[1]), "link 4304 ")
    T.eq("link: a chip", shifted(r[3].chips[1]), "link 8153 ")
    T.eq("link: a chip without an item is the row's click", shifted(r[3].chips[2]), "nil toggled")
    T.eq("link: an item the row only stands for", shifted(r[4]), "link 777 ")
    T.eq("link: data not there yet: nothing, not the row's click", shifted(r[5]), "nil ")
    T.eq("link: a row without an item: its click", shifted(r[6]), "nil opened")
    done = {}
    ui.fire(r[2].colButtons[3], "OnClick", "LeftButton")
    T.eq("no shift: the price as before", table.concat(done, ","), "price")
    ui.fire(r[1], "OnEnter")
    T.check("link: the tooltip says so", ui.tooltip.itemId == 8212 and ui.tooltip:Text():find("Shift-click to link", 1, true) ~= nil)
    ui.fire(r[4], "OnEnter")
    T.check("link: also where the tooltip is the row's own", ui.tooltip:Text() == "Learn it\nShift-click to link", ui.tooltip:Text())

    -- Beside the open auction house, where neither the chat nor the
    -- client's own search took it: the text box the player types in.
    local taken, fills = false, nil
    _G.HandleModifiedItemClick = function(link)
        ui.linked = link
        if fills then fills:SetText("filled by its addon") end
        return taken
    end
    local house = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
    local box = CreateFrame("EditBox", nil, house)
    box.text = "old search"
    box.IsNumeric = function(self) return self.numericBox or false end
    box.IsMultiLine = function(self) return self.manyLines or false end
    _G.GetCurrentKeyBoardFocus = function() return box end
    local function after()
        box.text = "old search"
        W.LinkItem(4304)
        return box.text
    end
    house:Show()
    T.eq("search box: the item's name", after(), "Item 4304")
    taken = true
    T.eq("search box: left alone when the client took the link", after(), "old search")
    taken, fills = false, box
    T.eq("search box: left alone when its addon filled it", after(), "filled by its addon")
    fills = nil
    box.numericBox = true
    T.eq("search box: not a number box", after(), "old search")
    box.numericBox, box.manyLines = nil, true
    T.eq("search box: not a box of many lines", after(), "old search")
    box.manyLines = nil
    house:Hide()
    T.eq("search box: only beside the auction house", after(), "old search")
    house:Show()
    local own = CreateFrame("Frame", "LazyProfGuideWindow", UIParent)
    box.parent = own
    box.GetParent = function() return own end
    own.GetName = function() return "LazyProfGuideWindow" end
    T.eq("search box: not one of our own", after(), "old search")
    _G.GetCurrentKeyBoardFocus, _G.AuctionHouseFrame = nil, nil
    _G.HandleModifiedItemClick = function(link) ui.linked = link end
end)

T.section("row list", function()
    local ui, W = load("forever")
    local parent = CreateFrame("Frame", nil, UIParent)
    local list = W.CreateRowList(parent, "TestList")
    list:SetWidth(380)
    T.eq("list: scroll frame template", list.frame.template, "UIPanelScrollFrameTemplate")
    T.check("list: content is the scroll child", list.frame.scrollChild == list.content)

    local clicks, buttonClicks = {}, 0
    local descs = {
        { kind = "line", lead = "143-165", text = "41x Gloves", right = "4g 97s", color = { 1, 0.5, 0.25 },
          bg = { 0.2, 0.2, 0.1, 0.5 }, hoverBg = { 0.3, 0.3, 0.2, 0.6 },
          onClick = function(b) clicks[#clicks + 1] = b end,
          tooltip = { { text = "41x Gloves", r = 1, g = 1, b = 1 }, { text = "Skill 143 to 165" } },
          button = { text = "Guide", width = 50, onClick = function() buttonClicks = buttonClicks + 1 end } },
        { kind = "cols", header = true, text = "Reagent", cols = { "Need", "Have", "Buy", "Cost" } },
        { kind = "cols", text = "Wool Cloth", icon = "icon", cols = { "123", "40", "83", "4g 15s" }, mark = "vendor",
          itemId = 2592, link = "|Hitem:2592|h[Wool Cloth]|h", indent = 8,
          colColors = { [3] = { 1, 0.4, 0.4 } }, tooltip = { { text = "Price: 5s each" } } },
        { kind = "sep" },
        { kind = "line", text = "Dimmed", alpha = 0.5, height = 24 },
    }
    list:Render(descs)
    T.eq("list: one row per descriptor", #list.rows, 5)
    local first, header, wool, sep, dim = list.rows[1], list.rows[2], list.rows[3], list.rows[4], list.rows[5]
    T.eq("line: lead text", first.lead.text, "143-165")
    T.eq("line: text", first.text.text, "41x Gloves")
    T.eq("line: right text", first.right.text, "4g 97s")
    T.eq("line: text colour", first.text.color[2], 0.5)
    T.eq("line: background", first.bg.colorTexture[1], 0.2)
    T.eq("line: default height", first.height, 20)
    T.eq("line: full width", first.width, 380)
    T.eq("line: button text", first.button.text, "Guide")
    ui.fire(first, "OnClick", "LeftButton")
    T.eq("line: click passes the mouse button", clicks[1], "LeftButton")
    ui.fire(first.button, "OnClick", "LeftButton")
    T.eq("line: the row's button has its own click", buttonClicks, 1)
    ui.fire(first, "OnEnter")
    T.eq("line: hover background", first.bg.colorTexture[1], 0.3)
    T.check("line: tooltip lines", ui.tooltip:Text() == "41x Gloves\nSkill 143 to 165", ui.tooltip:Text())
    ui.fire(first, "OnLeave")
    T.eq("line: background restored", first.bg.colorTexture[1], 0.2)

    T.eq("cols: header text", header.text.text, "Reagent")
    T.eq("cols: header columns", header.cols[4].text, "Cost")
    T.eq("cols: name", wool.text.text, "Wool Cloth")
    T.eq("cols: need / have / buy / cost", wool.cols[1].text .. "," .. wool.cols[2].text .. "," .. wool.cols[3].text .. "," .. wool.cols[4].text,
        "123,40,83,4g 15s")
    T.eq("cols: column colour", wool.cols[3].color[2], 0.4)
    T.eq("cols: mark", wool.mark.text, "vendor")
    T.eq("cols: indent narrows the row", wool.width, 372)
    ui.fire(wool, "OnEnter")
    T.eq("cols: item tooltip", ui.tooltip.itemId, 2592)
    T.check("cols: extra tooltip lines under the item", ui.tooltip:Text():find("Price: 5s each", 1, true) ~= nil)
    ui.shift = true
    ui.fire(wool, "OnClick", "LeftButton")
    T.eq("cols: shift-click links the item", ui.linked, "|Hitem:2592|h[Wool Cloth]|h")
    ui.shift = false

    T.eq("sep: default height", sep.height, 8)
    T.eq("dimmed row alpha", dim.alpha, 0.5)
    T.eq("explicit height", dim.height, 24)
    T.eq("rows stack downwards", dim.points[1][5], -(20 + 18 + 18 + 8))
    T.eq("content height covers the rows", list.content.height, 20 + 18 + 18 + 8 + 24 + 8)

    -- Reuse: a second render makes no new frames for the same shape.
    local made = #ui.frames
    list:Render(descs)
    T.eq("list: a second render reuses every row", #ui.frames, made)
    T.check("list: same frames in the same spots", list.rows[1] == first and list.rows[3] == wool)

    -- A released row drops its handlers and its button.
    list:Render({ { kind = "line", text = "Only" } })
    T.eq("list: fewer rows", #list.rows, 1)
    T.check("list: unused rows are hidden", wool.shown == false and dim.shown == false)
    T.check("list: released rows drop their click handler", dim.scripts.OnClick == nil)
    T.check("list: a reused row without a button hides it", list.rows[1].button.shown == false)
    T.check("list: no right text left over", list.rows[1].right.text == "")

    -- Wrapped text grows the row.
    list:Render({ { kind = "line", text = "long", wrap = true } })
    list.rows[1].text.stringHeight = 40
    list:Render({ { kind = "line", text = "long", wrap = true } })
    T.eq("list: a wrapped line is as tall as its text", list.rows[1].height, 46)

    -- A cols row with a button instead of a mark.
    list:Render({ { kind = "cols", text = "Bolt", cols = { "55", "0", "-", "" },
        button = { text = "I craft it", rightClick = true, onClick = function() buttonClicks = buttonClicks + 1 end } } })
    T.eq("cols: button text", list.rows[1].button.text, "I craft it")
    T.eq("cols: no mark beside a button", list.rows[1].mark.text, "")
    ui.fire(list.rows[1].button, "OnClick", "RightButton")
    T.eq("cols: a button that asks for right-clicks gets them", buttonClicks, 2)
    -- A button that does not ask takes left clicks only (the stock button
    -- template registers nothing else).
    list:Render({ { kind = "cols", text = "Bolt", cols = { "55", "0", "-", "" },
        button = { text = "Use", onClick = function() buttonClicks = buttonClicks + 1 end } } })
    ui.fire(list.rows[1].button, "OnClick", "RightButton")
    T.eq("cols: a right-click on a left-click button does nothing", buttonClicks, 2)
    ui.fire(list.rows[1].button, "OnClick", "LeftButton")
    T.eq("cols: its left click still works", buttonClicks, 3)

    list.frame.scroll = 120
    list:Render({ { kind = "line", text = "a" } })
    T.eq("list: scroll kept on a plain render", list.frame.scroll, 120)
    list:Render({ { kind = "line", text = "a" } }, true)
    T.eq("list: back to the top when asked", list.frame.scroll, 0)
end)

-- Where a column sits: its width and how far its right edge is from the
-- row's right edge.
local function column(row, i)
    local col = row.cols[i]
    local point = col.points[#col.points]
    return tostring(col.width) .. "@" .. tostring(-point[4])
end
-- How far the name's right edge is from the row's right edge.
local function nameEnd(row)
    local point = row.text.points[#row.text.points]
    return -point[4]
end

T.section("column layouts", function()
    local ui, W = load("forever")
    local list = W.CreateRowList(CreateFrame("Frame", nil, UIParent), "TestColumns")
    list:SetWidth(376)

    -- The reagent table: need / have / buy / cost, then the mark column.
    list:Render({
        { kind = "cols", header = true, text = "Reagent", cols = { "Need", "Have", "Buy", "Cost" } },
        { kind = "cols", text = "Wool Cloth", cols = { "123", "40", "83", "888g 88s 88c" }, mark = "vendor" },
    })
    local row = list.rows[2]
    T.eq("reagents: the cost column holds an amount to the copper", column(row, 4), "84@56")
    T.eq("reagents: buy", column(row, 3), "36@140")
    T.eq("reagents: have", column(row, 2), "36@176")
    T.eq("reagents: need", column(row, 1), "36@212")
    T.eq("reagents: the name ends where the numbers begin", nameEnd(row), 250)
    T.eq("reagents: the mark", row.mark.text, "vendor")
    T.eq("reagents: the mark starts inside its column", -row.mark.points[1][4], 52)

    -- An icon and a coloured name, the columns as the layout has them, a
    -- column in its own colour; a row without an icon has its name at the
    -- left.
    local clicked
    list:Render({
        { kind = "cols", layout = "nomark", header = true, text = "Reagent", cols = { "Need", "Have", "Buy", "Cost" } },
        { kind = "cols", layout = "nomark", icon = "icon", text = "7x Gloves", color = { 1, 0.5, 0.25 },
          cols = { "7", "0", "7", "108g 63s 28c" }, colColors = { [4] = { 0.4, 1, 0.4 } }, onClick = function() clicked = true end },
        { kind = "cols", layout = "nomark", text = "1x Enchant Bracer", cols = { "1", "0", "1", "1s" } },
    })
    local header, run, noIcon = list.rows[1], list.rows[2], list.rows[3]
    T.eq("row: name", run.text.text, "7x Gloves")
    T.eq("row: name colour", run.text.color[2], 0.5)
    T.eq("row: column colour", run.cols[4].color[1], 0.4)
    T.eq("row: no mark", run.mark.text, "")
    T.eq("row: the icon at the edge", run.icon.points[1][4], 2)
    T.eq("row: the name after the icon", run.text.points[1][4], 20)
    T.check("row: a row without an icon has none", noIcon.icon.shown == false)
    T.eq("row: without an icon its name at the left", noIcon.text.points[1][4], 4)
    ui.fire(run, "OnClick", "LeftButton")
    T.check("row: a row is clickable", clicked == true)

    -- A reagent table without the mark column (inside an opened run).
    list:Render({
        { kind = "cols", layout = "nomark", header = true, text = "Reagent", cols = { "Need", "Have", "Buy", "Cost" } },
        { kind = "cols", layout = "nomark", text = "Heavy Scorpid Scale", cols = { "28", "0", "28", "3g 82s" } },
    })
    row = list.rows[2]
    T.eq("no mark column: cost at the right edge", column(row, 4), "84@4")
    T.eq("no mark column: need", column(row, 1), "36@160")
    T.eq("no mark column: the name gets the room", nameEnd(row), 198)

    -- A pooled row laid out one way is laid out again for the next.
    list:Render({ { kind = "cols", text = "Wool Cloth", cols = { "1", "2", "3", "4c" }, mark = "vendor" } })
    T.check("a reused row is the same frame", list.rows[1] == header)
    T.eq("a reused row takes the new layout", column(list.rows[1], 4), "84@56")
    T.check("and shows its fourth column again", list.rows[1].cols[4].shown ~= false)

    -- A row whose first columns are empty lets its text run over them.
    list:Render({
        { kind = "cols", text = "Charged Scorpid Bracers - auction house", cols = { "", "", "", "68s 63c" } },
        { kind = "cols", text = "Wool", cols = { "165", "", "", "" }, mark = "in list" },
    })
    T.eq("empty leading columns: the name runs up to the first one used", nameEnd(list.rows[1]), 142)
    T.eq("a first column in use: the name ends before it", nameEnd(list.rows[2]), 250)

    -- Nothing sits on anything else, at the narrowest, the default and the
    -- widest window (the list is the window's width less 44), and the
    -- reagent's name keeps a column worth reading.
    local function spans(r, rowWidth)
        -- { what, left, right } of each part, measured from the row's left edge
        local out = {}
        local nameLeft = r.text.points[1][4]
        out[#out + 1] = { "name", nameLeft, rowWidth - nameEnd(r) }
        if r.icon.shown ~= false then
            local left = r.icon.points[1][4]
            out[#out + 1] = { "icon", left, left + r.icon.width }
        end
        for i, col in ipairs(r.cols) do
            if col.shown ~= false then
                local right = rowWidth + col.points[#col.points][4]
                out[#out + 1] = { "column " .. i, right - col.width, right }
            end
        end
        if r.button and r.button.shown then
            local right = rowWidth + r.button.points[#r.button.points][4]
            out[#out + 1] = { "button", right - r.button.width, right }
        elseif r.mark.text ~= "" then
            local left = rowWidth + r.mark.points[1][4]
            out[#out + 1] = { "mark", left, left + r.mark:GetStringWidth() }
        end
        return out
    end
    local function overlap(r, rowWidth)
        local parts = spans(r, rowWidth)
        table.sort(parts, function(a, b) return a[2] < b[2] end)
        for i, part in ipairs(parts) do
            if part[2] < 0 or part[3] > rowWidth then return part[1] .. " leaves the row" end
            if part[3] <= part[2] then return part[1] .. " has no width" end
            if parts[i + 1] and part[3] > parts[i + 1][2] then return part[1] .. " runs into " .. parts[i + 1][1] end
        end
        return nil
    end
    for _, window in ipairs({ 380, 420, 640 }) do
        local width = window - 44
        list:SetWidth(width)
        list:Render({
            { kind = "cols", header = true, text = "Reagent", cols = { "Need", "Have", "Buy", "Cost" } },
            { kind = "cols", icon = "icon", text = "Heavy Scorpid Scale", cols = { "1234", "1234", "1234", "888g 88s 88c" }, mark = "vendor" },
            { kind = "cols", icon = "icon", text = "Bolt of Runecloth", cols = { "55", "0", "-", "" },
              button = { text = "I craft it", onClick = function() end } },
            { kind = "cols", layout = "nomark", indent = 14, icon = "icon", text = "Heavy Scorpid Scale", cols = { "28", "0", "28", "3g 82s" } },
        })
        local p = "window " .. window .. ": "
        for i, name in ipairs({ "header", "reagent with a mark", "reagent with a button", "run's reagent" }) do
            local r = list.rows[i]
            T.check(p .. name .. ": nothing overlaps", overlap(r, r.width) == nil, overlap(r, r.width))
        end
        local marked, button = list.rows[2], list.rows[3].button
        T.check(p .. "the craft / buy button stays inside the mark column",
            button.width <= 56 and -button.points[#button.points][4] + button.width <= 56, button.width)
        local name = spans(marked, marked.width)[1]
        T.check(p .. "a reagent's name keeps at least 64 wide", name[3] - name[2] >= 64, name[3] - name[2])
    end
    list:SetWidth(376)
    list:Render({ { kind = "cols", icon = "icon", text = "Heavy Scorpid Scale", cols = { "28", "0", "28", "3g 82s" }, mark = "vendor" } })
    local name = spans(list.rows[1], 376)[1]
    T.eq("default width: the reagent's name column", name[3] - name[2], 106)
end)

T.section("sub-lines", function()
    local ui, W = load("forever")
    local list = W.CreateRowList(CreateFrame("Frame", nil, UIParent), "TestSubLines")
    list:SetWidth(376)
    local used
    list:Render({
        { kind = "line", text = "A run" },
        { kind = "line", sub = true, text = "Learn first: trainer, 4s" },
        { kind = "line", sub = true, text = "or: Cape, +14s", color = { 1, 0.75, 0.3 },
          button = { text = "Use", width = 40, onClick = function() used = true end } },
        { kind = "line", sub = true, indent = 30, height = 22, text = "given" },
        { kind = "line", text = "The next run" },
    })
    local run, learn, alt, given, after = list.rows[1], list.rows[2], list.rows[3], list.rows[4], list.rows[5]
    T.eq("sub-line: lower than a row", learn.height, 16)
    T.eq("sub-line: indented", learn.points[1][4], 18)
    T.eq("sub-line: as wide as what is left", learn.width, 376 - 18)
    T.eq("sub-line: grey unless coloured", learn.text.color[1], 0.7)
    T.eq("sub-line: small font", learn.text.font, "GameFontHighlightSmall")
    T.eq("sub-line: its own colour when given", alt.text.color[2], 0.75)
    T.eq("sub-line: a button fits its height", alt.button.height, 16)
    ui.fire(alt.button, "OnClick", "LeftButton")
    T.check("sub-line: the button works", used == true)
    T.eq("sub-line: a given indent wins", given.points[1][4], 30)
    T.eq("sub-line: a given height wins", given.height, 22)
    T.eq("an ordinary line is unchanged", run.height .. "," .. run.points[1][4] .. "," .. run.text.color[1], "20,0,1")
    T.eq("rows stack under the sub-lines", after.points[1][5], -(20 + 16 + 16 + 22))
end)

-- Rows are pooled: the frame that drew one row draws another on the next
-- render. Nothing of what it showed before may be left on it.
T.section("a reused row shows nothing of its previous use", function()
    local ui, W = load("forever")
    W.OneLineWidth = function(fs) return fs:GetUnboundedStringWidth() end   -- (Kit.lua's)
    local list = W.CreateRowList(CreateFrame("Frame", nil, UIParent), "TestReuse")
    list:SetWidth(376)
    local function nothing() end

    -- A line with everything on it, then a bare one.
    list:Render({ { kind = "line", sub = true, alpha = 0.5, icon = "icon", lead = "143-165", leadColor = { 0.2, 0.8, 0.8 },
        text = "rich", color = { 1, 0.5, 0.25 }, font = "GameFontNormalLarge", right = "4g 97s", rightColor = { 0.4, 1, 0.4 },
        wrap = true, bg = { 0.2, 0.2, 0.1, 0.5 }, hoverBg = { 0.3, 0.3, 0.2, 0.6 }, onClick = nothing,
        tooltip = { { text = "tip" } }, itemId = 2592,
        button = { text = "Use", width = 40, onClick = nothing }, button2 = { text = "Other", width = 50, onClick = nothing } } })
    local line = list.rows[1]
    T.check("fixture: the rich line shows all of it", line.icon.shown and line.lead.shown and line.bg.shown
        and line.button.shown and line.button2.shown and line.alpha == 0.5 and line.height == 16 and line.points[1][4] == 18)
    list:Render({ { kind = "line", text = "bare" } })
    T.check("line: the same frame", list.rows[1] == line)
    T.eq("line: text", line.text.text, "bare")
    T.eq("line: full strength again", line.alpha, 1)
    T.check("line: no icon", line.icon.shown == false)
    T.check("line: no lead text", line.lead.shown == false)
    T.check("line: no background", line.bg.shown == false)
    T.eq("line: no right-hand text", line.right.text, "")
    T.check("line: no button", line.button.shown == false)
    T.check("line: no second button", line.button2.shown == false)
    T.eq("line: an ordinary row's height again, not a sub-line's", line.height, 20)
    T.eq("line: not indented any more", line.points[1][4], 0)
    T.eq("line: as wide as the list again", line.width, 376)
    T.eq("line: white again, not the sub-line's grey or the old colour", table.concat(line.text.color, ","), "1,1,1")
    T.eq("line: the small font again", line.text.font, "GameFontHighlightSmall")
    T.check("line: not wrapping any more", line.text.wordWrap == false)
    T.check("line: no click left over", (function()
        local clicked = false
        list:Render({ { kind = "line", text = "clickable", onClick = function() clicked = true end } })
        list:Render({ { kind = "line", text = "bare" } })
        ui.fire(line, "OnClick", "LeftButton")
        return clicked == false
    end)())
    ui.fire(line, "OnEnter")
    T.check("line: no tooltip and no hover colour left over", ui.tooltip.itemId ~= 2592 and line.bg.shown == false)

    -- A reagent row with everything on it, then a plain one in the same frame.
    list:Render({ { kind = "cols", alpha = 0.55, icon = "icon", text = "Wool Cloth", color = { 0.7, 0.7, 0.7 },
        cols = { "123", "40", "83", "4g 15s" }, colColors = { [2] = { 0.4, 1, 0.4 }, [4] = { 1, 0.5, 0 } },
        bg = { 0.12, 0.12, 0.12, 0.5 }, indent = 14, itemId = 2592,
        button = { text = "I craft it", onClick = nothing } } })
    local cols = list.rows[1]
    T.check("fixture: the rich reagent row shows all of it", cols.icon.shown and cols.bg.shown and cols.button.shown
        and cols.alpha == 0.55 and cols.cols[4].text == "4g 15s")
    list:Render({ { kind = "cols", layout = "nomark", text = "Gloves", cols = { "19", "0", "19" } } })
    T.check("cols: the same frame", list.rows[1] == cols)
    T.eq("cols: full strength again", cols.alpha, 1)
    T.check("cols: no icon", cols.icon.shown == false)
    T.check("cols: no background", cols.bg.shown == false)
    T.check("cols: no button", cols.button.shown == false)
    T.eq("cols: a column it is not given is empty", cols.cols[4].text, "")
    T.eq("cols: its columns are white again", table.concat(cols.cols[4].color, ","), "1,1,1")
    T.eq("cols: its name is white again", table.concat(cols.text.color, ","), "1,1,1")
    T.eq("cols: not indented any more", cols.points[1][4], 0)
    -- ...and a marked reagent row, then one of the table without a mark column.
    list:Render({ { kind = "cols", text = "Thread", cols = { "9", "0", "9", "9s" }, mark = "vendor" } })
    T.eq("fixture: the mark", cols.mark.text, "vendor")
    list:Render({ { kind = "cols", layout = "nomark", text = "Thread", cols = { "9", "0", "9", "9s" } } })
    T.eq("cols: nor on a row of the table without a mark column", cols.mark.text, "")
    list:Render({ { kind = "cols", text = "Bolt", cols = { "5", "0", "-", "" }, button = { text = "I craft it", onClick = nothing } } })
    list:Render({ { kind = "cols", layout = "nomark", text = "Thread", cols = { "9", "0", "9", "9s" } } })
    T.check("cols: no button left over there either", cols.button.shown == false)
    -- A header, then a plain row: the header's font and gold are gone.
    list:Render({ { kind = "cols", header = true, text = "Reagent", cols = { "Need", "Have", "Buy", "Cost" } } })
    list:Render({ { kind = "cols", text = "Thread", cols = { "9", "0", "9", "9s" } } })
    T.eq("cols: a header's font is not left on a row", cols.text.font .. "," .. cols.cols[1].font, "GameFontHighlightSmall,GameFontHighlightSmall")
    T.eq("cols: nor its gold", table.concat(cols.cols[1].color, ","), "1,1,1")

    -- Only a line can be a sub-line: on a column row the mark changes nothing.
    list:Render({ { kind = "cols", sub = true, text = "Thread", cols = { "9", "0", "9", "9s" } } })
    T.eq("a column row marked as a sub-line keeps its height", cols.height, 18)
    T.eq("and is not indented", cols.points[1][4], 0)
end)

T.section("scroll bar only when something scrolls", function()
    local function rows(n)
        local out = {}
        for i = 1, n do out[i] = { kind = "line", text = "row " .. i } end
        return out
    end
    local ui, W = load("forever")
    local list = W.CreateRowList(CreateFrame("Frame", nil, UIParent), "TestScrollBar")
    list:SetWidth(376)
    list.frame.height = 400
    local bar = list.frame.ScrollBar
    T.check("the stock template is told its bar may hide", list.frame.scrollBarHideable ~= nil)
    T.check("hidden before anything is drawn", bar.shown == false)
    list:Render(rows(3))
    T.check("three rows in a tall list: no bar", bar.shown == false)
    list:Render(rows(60))
    T.check("sixty rows: the bar is there", bar.shown == true)
    list:Render(rows(3))
    T.check("back to three: hidden again", bar.shown == false)
    list.frame.height = 20
    list:Render(rows(3))
    T.check("drawn into a frame too low for them: a bar", bar.shown == true)
    list:SetHeight(list.content:GetHeight())
    T.check("made as tall as its rows: no bar", bar.shown == false and list.frame.height == list.content.height)
    list:SetHeight(list.content:GetHeight() - 10)
    T.check("10 less: a bar with that range", bar.shown == true and bar.max == 10)
    list.frame.height = 400
    local calls = ui.scrollRangeCalls
    list:Render(rows(3))
    T.eq("the range is read once per render", ui.scrollRangeCalls, calls + 1)

    -- A client without the stock range handler keeps the bar as it was.
    ui, W = load("classic")
    _G.ScrollFrame_OnScrollRangeChanged = nil
    list = W.CreateRowList(CreateFrame("Frame", nil, UIParent), "TestScrollBarOld")
    list:SetWidth(376)
    list.frame.height = 400
    T.check("no handler: the frame is not marked", list.frame.scrollBarHideable == nil)
    list:Render(rows(3))
    T.check("no handler: the bar stays", list.frame.ScrollBar.shown == true)

    -- So does one whose scroll frame has no bar under the usual key.
    ui, W = load("classic")
    ui.noScrollBar = true
    list = W.CreateRowList(CreateFrame("Frame", nil, UIParent), "TestScrollBarNone")
    list:SetWidth(376)
    T.check("no bar key: the frame is not marked", list.frame.scrollBarHideable == nil)
    list:Render(rows(3))
    T.eq("no bar key: the handler is left alone", ui.scrollRangeCalls, 0)
end)

-- Tabs that stand on a frame's top edge.
T.section("top tabs", function()
    local OPTIONS = {
        { text = "Listings", value = "listings" }, { text = "Crafts", value = "crafts" },
        { text = "Materials", value = "materials" },
    }
    local ui, W = load("forever")
    local window = CreateFrame("Frame", "TopTabWindow", UIParent)
    local bottom = W.CreateTabs(window, { "Crafts", "History" }, function() end)
    bottom:Select(2)
    local setTabs, setNums = #ui.tabCalls.setTab, ui.tabCalls.setNumTabs
    local picked = {}
    local tabs = W.CreateTopTabs(window, OPTIONS, function(value) picked[#picked + 1] = value end)
    local b = tabs.buttons

    -- "listings- crafts+ materials-": which tab shows the bright art alone and takes no click.
    local function state()
        local out = {}
        for i, option in ipairs(OPTIONS) do
            local button = b[option.value]
            local on = button.LeftActive.shown and not button.Left.shown and not button.enabled
            local off = button.Left.shown and not button.LeftActive.shown and button.enabled
            out[i] = option.value .. (on and "+" or off and "-" or "?")
        end
        return table.concat(out, " ")
    end
    local function levels() return b.listings.level .. " " .. b.crafts.level .. " " .. b.materials.level end

    for _, option in ipairs(OPTIONS) do
        local button = b[option.value]
        T.check(option.value .. ": the game's top tab, no global name, its text",
            button.template == "PanelTopTabButtonTemplate" and button.name == nil and button.text == option.text)
        T.eq(option.value .. ": as wide as its text needs", button.width, 6 * #option.text + 20)
        T.check(option.value .. ": in the holder", button.parent == tabs.frame)
    end
    T.check("the holder is a frame of its own on the parent", tabs.frame ~= window and tabs.frame.parent == window
        and tabs.frame.name == nil and tabs.frame.template == nil)
    T.eq("the first at the holder's bottom left", table.concat({ b.listings.points[1][1], b.listings.points[1][3],
        b.listings.points[1][4], b.listings.points[1][5] }, " "), "BOTTOMLEFT BOTTOMLEFT 0 0")
    T.check("(of the holder)", b.listings.points[1][2] == tabs.frame)
    T.check("each next one 3 beside the one before", b.crafts.points[1][2] == b.listings and b.materials.points[1][2] == b.crafts)
    T.eq("(at its foot)", table.concat({ b.crafts.points[1][1], b.crafts.points[1][3],
        b.crafts.points[1][4], b.crafts.points[1][5] }, " "), "BOTTOMLEFT BOTTOMRIGHT 3 0")
    T.eq("the height is the art's, whole", tabs.height, 32)
    T.eq("the holder has it", tabs.frame.height, 32)
    local wide = b.listings.width + b.crafts.width + b.materials.width + 6
    T.eq("the holder is as wide as its tabs", tabs.frame.width, wide)
    b.crafts:SetWidth(b.crafts.width + 10)
    ui.fire(b.crafts, "OnSizeChanged")
    T.eq("and follows a tab the client sizes again", tabs.frame.width, wide + 10)

    T.eq("the first is selected at first", tabs:GetSelected() .. ": " .. state(), "listings: listings+ crafts- materials-")
    T.eq("levels are the template's until they are set", levels(), "5 5 5")
    tabs:SetSelected("crafts")
    T.eq("SetSelected selects one and deselects two", tabs:GetSelected() .. ": " .. state(), "crafts: listings- crafts+ materials-")
    tabs:SetLevels(10, 20)
    T.eq("levels at once", levels(), "10 20 10")
    T.eq("SetSelected calls nothing and makes no sound", #picked + #ui.sounds, 0)
    tabs:SetSelected("nothing")
    T.eq("a value without a tab is skipped", tabs:GetSelected() .. ": " .. state(), "crafts: listings- crafts+ materials-")

    ui.fire(b.materials, "OnClick")
    T.eq("a click selects", tabs:GetSelected() .. ": " .. state(), "materials: listings- crafts- materials+")
    T.eq("and calls back once with the value", table.concat(picked, ","), "materials")
    T.eq("with the bottom tabs' sound", table.concat(ui.sounds, ","), tostring(SOUNDKIT.IG_CHARACTER_INFO_TAB))
    T.eq("levels after a click", levels(), "10 10 20")
    ui.fire(b.materials, "OnClick")
    T.eq("a click on the chosen one does nothing", #picked .. " " .. #ui.sounds, "1 1")
    ui.fire(b.listings, "OnClick")
    T.eq("levels after another click", levels(), "20 10 10")
    tabs:SetSelected("crafts")
    T.eq("levels after SetSelected", levels(), "10 20 10")

    T.check("the window's own tabs are its own", #window.Tabs == 2 and window.Tabs[1] == bottom.buttons[1]
        and window.Tabs[2] == bottom.buttons[2])
    T.eq("their count and selection too", window.numTabs .. " " .. window.selectedTab .. " " .. bottom:GetSelected(), "2 2 2")
    T.eq("the helpers that go by the window are not called", #ui.tabCalls.setTab .. " " .. ui.tabCalls.setNumTabs,
        setTabs .. " " .. setNums)

    local function height(art)
        ui.topTabArt = art
        local made = W.CreateTopTabs(window, OPTIONS, function() end)
        T.eq("the holder is as high as said", made.frame.height, made.height)
        return made.height
    end
    T.eq("height: the larger of the two", height({ 27, 30.2 }), 30)
    T.eq("height: no less than 24", height({ 12, 10 }), 24)
    T.eq("height: no more than 36", height({ 48, 40 }), 36)
    T.eq("height: 32 when the art says 0", height({ 0, 0 }), 32)
    -- (The client's helpers need the art; here only the reading of it matters.)
    T.eq("height: 32 without art", height(false), 32)
end)

-- A tab's text changes (the number of recipes in "Shopping (2)"): the button
-- takes the new text's width, no tab is anchored again.
for _, family in ipairs({ "forever", "classic" }) do
    T.section(family .. " tab label", function()
        local p = family .. " tab label: "
        local ui, W = load(family)
        local frame = CreateFrame("Frame", "TestLabelWindow", UIParent)
        local tabs = W.CreateTabs(frame, { "Crafts", "Shopping", "Profit" }, function() end)
        tabs:Show({ 3, 2 })
        tabs:Select(3)
        local function anchors()
            local out = {}
            for i = 1, 3 do out[i] = table.concat(ui.tabAnchors["TestLabelWindowTab" .. i], ";") end
            return table.concat(out, " / ")
        end
        local before, numCalls = anchors(), ui.tabCalls.setNumTabs
        tabs:SetLabel(2, "Shopping (2)")
        T.eq(p .. "the text", tabs.buttons[2].text, "Shopping (2)")
        T.eq(p .. "as wide as the text needs", tabs.buttons[2].width, 6 * #"Shopping (2)" + 20)
        T.eq(p .. "no tab moved", anchors(), before)
        T.eq(p .. "the client did not anchor them either", ui.tabCalls.setNumTabs, numCalls)
        T.eq(p .. "the selected tab stays", tabs:GetSelected(), 3)
        T.check(p .. "a hidden tab stays hidden", tabs.buttons[1].shown == false)
        tabs:SetLabel(2, "Shopping")
        T.eq(p .. "narrower again", tabs.buttons[2].width, 6 * #"Shopping" + 20)
        tabs:SetLabel(9, "Nothing")   -- no such tab: no error
        if family == "forever" then
            -- (What the template's own OnShow passes.)
            frame.tabPadding, frame.minTabWidth, frame.maxTabWidth = 4, 100, 110
            tabs:SetLabel(2, "Shopping")
            T.eq(p .. "the window's least tab width holds", tabs.buttons[2].width, 100)
        else
            local resize = PanelTemplates_TabResize
            _G.PanelTemplates_TabResize = nil
            tabs:SetLabel(2, "Shopping (3)")
            _G.PanelTemplates_TabResize = resize
            T.eq(p .. "no resize helper: the text is set all the same", tabs.buttons[2].text, "Shopping (3)")
        end
    end)
end

-- The number box between [-] and [+]: follows the typing without Enter, and
-- a redraw never takes away what is being typed.
T.section("stepper", function()
    local ui, W = load("forever", true)
    local parent = CreateFrame("Frame", nil, UIParent)
    local calls, onChange = {}, nil
    local stepper = W.CreateStepper(parent, function(n)
        calls[#calls + 1] = n
        if onChange then onChange(n) end
    end)
    local box = stepper.box
    local function take()
        local text = table.concat(calls, ",")
        calls = {}
        return text
    end
    T.check("stepper: one frame on the parent", stepper.parent == parent and box.parent == stepper
        and stepper.minus.parent == stepper and stepper.plus.parent == stepper)
    T.eq("stepper: the buttons' texts", stepper.minus.text .. " " .. stepper.plus.text, "- +")
    T.check("stepper: quiet buttons, never selected", stepper.minus.template == "BackdropTemplate"
        and stepper.plus.template == "BackdropTemplate" and stepper.minus.selected == false and stepper.plus.selected == false)
    T.check("stepper: digits only, four, no auto focus", box.numeric == true and box.maxLetters == 4 and box.autoFocus == false)
    T.check("stepper: a size of its own", stepper.width > 0 and stepper.height > 0)

    stepper:Set(1, 1)
    T.eq("stepper: shows its number", box.text, "1")
    T.eq("stepper: and answers it", stepper:Get(), 1)
    T.eq("stepper: set by code calls nothing", take(), "")

    -- Typing 5, 50, nothing, 0.
    box:SetFocus()
    T.check("stepper: nothing typed yet", stepper:Typing().touched == false)
    box:type("5")
    box:type("0")
    T.eq("stepper: every number on the way, without Enter", take(), "5,50")
    T.eq("stepper: the number typed", stepper:Get(), 50)
    box:erase()
    box:erase()
    T.eq("stepper: 5 again, then empty calls nothing", take(), "5")
    T.eq("stepper: empty: the last number stays", stepper:Get(), 5)
    stepper:Set(5, 1)
    T.eq("stepper: a redraw leaves the empty box empty", box.text, "")
    box:type("0")
    stepper:Set(5, 1)
    T.eq("stepper: 0 stays in the box through a redraw", box.text, "0")
    T.eq("stepper: and calls nothing", take(), "")
    T.eq("stepper: the last number stays the value", stepper:Get(), 5)
    ui.fire(box, "OnEscapePressed")
    T.eq("stepper: Escape puts the last number back", box.text, "5")
    T.check("stepper: and gives the keyboard up", box:HasFocus() == false and stepper:Typing() == nil)
    box:SetFocus()
    box:erase()
    box:ClearFocus()
    T.eq("stepper: so does leaving the box", box.text, "5")
    box:SetFocus()
    box:erase()
    ui.fire(box, "OnEnterPressed")
    T.eq("stepper: Enter on an empty box too", box.text, "5")
    box:SetFocus()
    for _, key in ipairs({ "0", "0", "7" }) do box:type(key) end
    ui.fire(box, "OnEnterPressed")
    T.eq("stepper: leading zeros count for nothing", take() .. " " .. box.text, "7 7")
    box:SetFocus()
    box:type("7")
    T.eq("stepper: the number it has already calls nothing", take(), "")
    box:type("x")
    T.eq("stepper: other text calls nothing", take() .. stepper:Get(), "7")
    box:ClearFocus()

    -- Another number set while something is typed waits for the box to be left.
    box:SetFocus()
    box:type("5")
    stepper:Set(20, 1)
    T.eq("stepper: another number does not touch the typing", box.text, "5")
    T.eq("stepper: it is the value", stepper:Get(), 20)
    box:ClearFocus()
    T.eq("stepper: shown when the box is left", box.text, "20")
    box:SetFocus()
    stepper:Set(30, 1)
    T.eq("stepper: nothing typed: the new number shows", box.text, "30")
    box:type("4")
    T.eq("stepper: and the next key replaces it", box.text, "4")
    box:ClearFocus()
    take()

    -- A redraw on every number that hides the box and draws it again.
    onChange = function(n)
        local typing = stepper:Typing()
        box:ClearFocus()
        stepper:Set(n, 1)
        if typing then stepper:ResumeTyping(typing) end
    end
    box:SetFocus()
    for _, key in ipairs({ "1", "2", "5" }) do box:type(key) end
    T.eq("stepper: redrawn at every key: all digits stay", box.text, "125")
    T.eq("stepper: redrawn at every key: the calls", take(), "1,12,125")
    T.check("stepper: redrawn at every key: still typing", stepper:Typing().touched == true)
    for _ = 1, 3 do box:erase() end
    onChange(stepper:Get())
    T.eq("stepper: an empty box comes back empty", box.text, "")
    T.eq("stepper: with its last number", stepper:Get(), 1)
    box:ClearFocus()
    T.eq("stepper: which it shows when left", box.text, "1")
    box:SetFocus()
    onChange(1)
    box:type("9")
    T.eq("stepper: nothing typed before the redraw: the next key replaces the number", box.text, "9")
    box:ClearFocus()
    onChange = nil
    take()

    -- [-] and [+].
    local function press(from, step, button)
        stepper:Set(from, step)
        ui.fire(stepper[button], "OnClick")
        return stepper:Get() .. " " .. box.text .. " (" .. take() .. ")"
    end
    T.eq("stepper: step 1 up", press(50, 1, "plus"), "51 51 (51)")
    T.eq("stepper: step 1 down", press(50, 1, "minus"), "49 49 (49)")
    T.eq("stepper: step 1 down from 1 stays", press(1, 1, "minus"), "1 1 ()")
    T.eq("stepper: step 2 up from 3", press(3, 2, "plus"), "4 4 (4)")
    T.eq("stepper: step 2 down from 3", press(3, 2, "minus"), "2 2 (2)")
    T.eq("stepper: step 2 down from 4", press(4, 2, "minus"), "2 2 (2)")
    T.eq("stepper: step 2 down from 2 stays", press(2, 2, "minus"), "2 2 ()")
    T.eq("stepper: step 2 down from 1 stays: [-] never raises the number", press(1, 2, "minus"), "1 1 ()")
    T.eq("stepper: step 5 down from 3 stays", press(3, 5, "minus"), "3 3 ()")
    T.eq("stepper: step 5 down from 7", press(7, 5, "minus"), "5 5 (5)")
    T.eq("stepper: step 5 up from 10", press(10, 5, "plus"), "15 15 (15)")
    T.eq("stepper: up to 9999", press(9998, 1, "plus"), "9999 9999 (9999)")
    T.eq("stepper: no further", press(9999, 1, "plus"), "9999 9999 ()")
    T.eq("stepper: no multiple left under 9999", press(9998, 2, "plus"), "9998 9998 ()")
    stepper:Set(8)
    ui.fire(stepper.plus, "OnClick")
    T.eq("stepper: no step given is 1", stepper:Get(), 9)
    T.check("stepper: a pressed button is not selected", stepper.plus.selected == false)
    -- A button pressed while the box still has the keyboard.
    box:SetFocus()
    for _, key in ipairs({ "5", "0" }) do box:type(key) end
    ui.fire(stepper.plus, "OnClick")
    T.eq("stepper: a button counts from the number typed and shows the result", box.text .. " " .. stepper:Get(), "51 51")
    T.check("stepper: and ends the typing", box:HasFocus() == false)
    box:SetFocus()
    box:erase()
    take()
    ui.fire(stepper.minus, "OnClick")
    T.eq("stepper: from an empty box, from the last number", box.text .. " (" .. take() .. ")", "50 (50)")

    -- Another thing's number: what was being typed belonged to the one before.
    box:SetFocus()
    box:type("7")
    take()
    stepper:Reset(30, 5)
    T.eq("stepper: reset in the middle of typing: the new number", box.text .. " " .. stepper:Get(), "30 30")
    T.check("stepper: reset ends the typing", box:HasFocus() == false and stepper:Typing() == nil)
    T.eq("stepper: reset calls nothing", take(), "")
    ui.fire(stepper.plus, "OnClick")
    T.eq("stepper: reset sets the step", take(), "35")
    box:SetFocus()
    box:erase()
    stepper:Reset(30, 5)
    T.eq("stepper: reset from an empty box", box.text, "30")
    box:SetFocus()
    T.check("stepper: nothing typed since the reset", stepper:Typing().touched == false)
    box:ClearFocus()
end)

-- The rows of the recipe list, the reagent table with its max price and the
-- picked recipes of an order. (With the kit: coins are measured as drawn.)
local function loadRows()
    local ui = fakeui.install({ family = "forever" })
    local addon = { ClientFamily = "forever", Widgets = {} }
    for _, path in ipairs({
        "Modules/UI/Widgets/RowPool.lua",
        "Modules/UI/Widgets/Kit.lua",
        "Modules/UI/Widgets/Controls.lua",
        "Modules/UI/Widgets/RowList.lua",
    }) do
        assert(loadfile(path))("LazyProf", addon)
    end
    local list = addon.Widgets.CreateRowList(CreateFrame("Frame", nil, UIParent), "TestRows")
    list:SetWidth(416)
    return ui, addon.Widgets, list
end

local function whole(fs) return fs.width >= fs:GetUnboundedStringWidth() end
-- Where a region's left edge is, anchored from the row's left.
local function left(region) return region.points[#region.points][4] end

T.section("entry rows", function()
    local ui, W, list = loadRows()
    local BIG = "8888g 88s 88c"
    local clicks = {}
    local GREEN = { 0.4, 1, 0.4 }
    local function cells(a, b, c)
        return { { text = a }, { text = b }, { text = c, color = GREEN } }
    end
    list:Render({
        { kind = "entry", icon = "i", text = "Wild Leather Leggings of the Very Long Name", suffix = "x50", mark = true,
          selected = true, cells = cells(BIG, BIG, BIG), tooltip = { { text = "cooldown" } },
          onClick = function(b) clicks[#clicks + 1] = b end },
        { kind = "entry", text = "Short", cells = cells("73s 50c", "1g 15s 85c", "") },
    })
    local row, short = list.rows[1], list.rows[2]
    T.eq("entry: 22 high", short.height, 22)
    for i = 1, 3 do
        T.check("entry: cell " .. i .. " holds the largest amount", whole(row.cells[i]),
            row.cells[i].width .. " < " .. row.cells[i]:GetUnboundedStringWidth())
        T.check("entry: cell " .. i .. " is coins", row.cells[i].text:find("|T", 1, true) ~= nil)
    end
    local w = list.columnWidths.entry[1]
    T.check("entry: one width a column", w == list.columnWidths.entry[3] and row.cells[1].width == w
        and short.cells[1].width == w)
    T.eq("entry: the last cell at the edge", -row.cells[3].points[1][4], W.RowListMetrics.ENTRY_EDGE)
    T.eq("entry: the middle one left of it", -row.cells[2].points[1][4], W.RowListMetrics.ENTRY_EDGE + w)
    T.eq("entry: the first left of that", -row.cells[1].points[1][4], W.RowListMetrics.ENTRY_EDGE + 2 * w)
    T.eq("entry: a cell's colour", row.cells[3].color[1], 0.4)
    T.eq("entry: a cell without one is white", row.cells[1].color[2], 1)
    T.eq("entry: an empty cell", short.cells[3].text, "")

    -- Its words have no room beside such figures: a line of its own.
    local function middle(region)   -- downwards from the row's top
        return (region.points[1][3]:find("TOP") and 0 or row.height / 2) - region.points[1][5]
    end
    T.check("entry: a long name is whole, above its figures", row.nameAbove == true and whole(row.text) and not row.text.wordWrap)
    T.eq("entry: a line for it, then as high as ever", row.height, 18 + 22)
    T.eq("entry: name, icon, mark and suffix in that line", middle(row.text) .. " " .. middle(row.icon) .. " "
        .. middle(row.mark) .. " " .. middle(row.suffix), "9 9 9 9")
    T.eq("entry: the figures under it", middle(row.cells[1]) .. " " .. middle(row.cells[3]), "29 29")
    T.eq("entry: the lines too", row.columnLines[1].points[1][5] .. " " .. row.columnLines[1].points[2][5], "-18 0")
    T.check("entry: the suffix is whole", row.suffix.shown and whole(row.suffix) and row.suffix.text == "x50")
    T.check("entry: the mark after the name", row.mark.shown and left(row.mark) >= left(row.text) + row.text.width)
    T.check("entry: the suffix after the mark", left(row.suffix) >= left(row.mark) + row.mark.width)
    T.check("entry: name, mark and suffix end inside the row", left(row.suffix) + row.suffix.width <= 416)
    T.check("entry: a short name is whole", whole(short.text))
    T.check("entry: nothing extra on a plain row", not short.mark.shown and not short.suffix.shown
        and not short.selected.shown and not short.icon.shown)
    local band = row.selected.colorTexture
    T.check("entry: the selected row has a quiet light band, not a gold one", row.selected.shown
        and band[1] == band[2] and band[2] == band[3] and band[4] > 0 and band[4] <= 0.15)

    ui.fire(row, "OnEnter")
    local tip = ui.tooltip:Text()
    T.eq("entry: the caller's lines in the tooltip", tip, "cooldown")
    ui.fire(short, "OnEnter")
    ui.tooltip.lines = {}
    ui.fire(short, "OnEnter")
    T.eq("entry: a whole name needs no tooltip", #ui.tooltip.lines, 0)
    ui.fire(row, "OnClick", "LeftButton")
    T.eq("entry: a click anywhere", clicks[1], "LeftButton")

    list:Render({ { kind = "entry", text = "Bare", cells = cells("1c", "2c", "3c") } })
    local reused = list.rows[1]
    T.check("entry reuse: the same frame", reused == row)
    T.check("entry reuse: nothing left over", not reused.mark.shown and not reused.suffix.shown
        and not reused.selected.shown and not reused.icon.shown)
    ui.tooltip.lines = {}
    ui.fire(reused, "OnEnter")
    T.eq("entry reuse: no tooltip left over", #ui.tooltip.lines, 0)
    ui.fire(reused, "OnClick", "LeftButton")
    T.eq("entry reuse: no click left over", #clicks, 1)

    list:Render({ { kind = "entry", text = "Wild Leather Leggings of the Very Long Name", cells = cells(BIG, BIG, BIG) } })
    ui.fire(list.rows[1], "OnEnter")
    T.eq("entry: one line, 22 high", list.rows[1].height, 22)
    list.rows[1].text.stringHeight = 26
    list:Render({ { kind = "entry", text = "Wild Leather Leggings of the Very Long Name", cells = cells(BIG, BIG, BIG) } })
    T.eq("entry: two lines, the row grows", list.rows[1].height, 32)
    list:Render({ { kind = "entry", text = "Bare", cells = cells("1c", "2c", "3c") } })
    T.check("entry: a name with room wraps no more", list.rows[1].height == 22 and not list.rows[1].text.wordWrap)
    list:Render({ { kind = "entry", text = "Wild Leather Leggings of the Very Long Name", cells = cells(BIG, BIG, BIG) } })
    ui.tooltip.lines = {}
    ui.fire(list.rows[1], "OnEnter")
    T.eq("entry: a cut name is a tooltip of its own", ui.tooltip:Text(), "Wild Leather Leggings of the Very Long Name")

    -- Tooltip lines that cost something to work out: a function, asked at the hover.
    local asked = 0
    local function costly()
        asked = asked + 1
        return asked < 4 and { { "Not learned" } } or nil
    end
    list:Render({ { kind = "entry", text = "Short", itemId = 8212, color = GREEN, cells = cells("1c", "2c", "3c"), tooltip = costly },
        { kind = "entry", text = "Wild Leather Leggings of the Very Long Name", cells = cells(BIG, BIG, BIG), tooltip = costly } })
    T.eq("lazy tooltip: not asked by drawing", asked, 0)
    T.eq("entry: the name's colour", list.rows[1].text.color[1], 0.4)
    ui.tooltip.lines = {}
    ui.fire(list.rows[1], "OnEnter")
    T.check("lazy tooltip: under the item", ui.tooltip.itemId == 8212 and ui.tooltip:Text():find("Not learned", 1, true) ~= nil,
        ui.tooltip:Text())
    ui.tooltip.lines = {}
    ui.fire(list.rows[2], "OnEnter")
    T.eq("lazy tooltip: after a cut name", ui.tooltip:Text(), "Wild Leather Leggings of the Very Long Name\nNot learned")
    ui.fire(list.rows[1], "OnEnter")
    T.eq("lazy tooltip: asked at every hover", asked, 3)
    ui.tooltip.lines = {}
    ui.fire(list.rows[1], "OnEnter")
    T.check("lazy tooltip: none this time", not ui.tooltip:Text():find("Not learned", 1, true), ui.tooltip:Text())
end)

T.section("money input", function()
    local ui, W, list = loadRows()
    local parent = list.content
    -- Money input: gold, silver and copper in a box each; what is written is
    -- the amount, at every key.
    local given = {}
    local money = W.CreateMoneyInput(parent, function(copper) given[#given + 1] = copper end)
    local function written() return money.gold.text .. "/" .. money.silver.text .. "/" .. money.copper.text end
    money:SetCopper(10000)
    T.eq("money: 1g", written(), "1/0/0")
    T.eq("money: set by code calls nothing", #given, 0)
    money:SetCopper(1234567)
    T.eq("money: each coin in its box", written(), "123/45/67")
    T.eq("money: and back", money:GetCopper(), 1234567)
    for _, coin in ipairs({ "gold", "silver", "copper" }) do
        T.check("money: digits only, " .. coin, money[coin].numeric == true and money[coin].autoFocus == false)
    end
    T.eq("money: 99 silver and copper at most", money.silver.maxLetters .. money.copper.maxLetters, "22")
    T.check("money: a coin in each box, no letter", money.gold.coin.text:find("GoldIcon", 1, true)
        and money.silver.coin.text:find("SilverIcon", 1, true) and money.copper.coin.text:find("CopperIcon", 1, true))
    money:SetCopper(10000)
    money.gold:SetFocus()
    money.gold:type("2")
    T.eq("money: counts without Enter", given[#given], 20000)
    money.gold:type("5")
    T.eq("money: at every key", given[#given], 250000)
    ui.fire(money.gold, "OnTabPressed")
    T.check("money: Tab goes on to silver", money.silver:HasFocus() and not money.gold:HasFocus())
    money.silver:type("7")
    T.eq("money: gold and silver together", given[#given], 250700)
    ui.fire(money.silver, "OnTabPressed")
    T.check("money: then to copper", money.copper:HasFocus())
    ui.fire(money.copper, "OnTabPressed")
    T.check("money: and round to gold", money.gold:HasFocus())
    money.gold:erase()
    T.eq("money: an empty box is nothing of that coin", given[#given], 700)
    money:SetCopper(700)
    T.eq("money: a redraw leaves the box typed in alone", written(), "/7/0")
    ui.fire(money.gold, "OnEnterPressed")
    T.eq("money: left empty it shows 0", written(), "0/7/0")
    T.check("money: Enter gives the keyboard up", not money.gold:HasFocus())
    local calls = #given
    money.silver:SetFocus()
    money.silver:type("9")
    ui.fire(money.silver, "OnEscapePressed")
    T.eq("money: Escape keeps what is written", written() .. " " .. money:GetCopper(), "0/9/0 900")
    T.eq("money: leaving calls nothing more", #given, calls + 1)
    money.copper:SetFocus()
    money.copper:type("0")
    T.eq("money: the same amount calls nothing", #given, calls + 1)
    money.copper:ClearFocus()
end)

T.section("order rows", function()
    local ui, W, list = loadRows()
    local BIG = "999g 99s 99c"
    local typed
    list:Render({
        { kind = "cols", layout = "order", icon = "i", text = "Cured Thick Hide", goldCol = 4,
          cols = { "0", "make 100", BIG, BIG }, colChecks = { [1] = true },
          colSubs = { [3] = "vendor" }, colColors = { [4] = { 1, 0.82, 0 } } },
        { kind = "cols", layout = "order", icon = "i", indent = 1, text = "A Very Long Reagent Name That Cannot Fit",
          goldCol = 4, alpha = 0.3, cols = { "103", "697", "3s 50c", BIG } },
    })
    local row, dim = list.rows[1], list.rows[2]
    local function colAt(r, i) return r.cols[i].width .. "@" .. -r.cols[i].points[#r.cols[i].points][4] end
    -- ("999g 99s 99c" is 90 on the fake UI, "make 100" 48; 13 of air.)
    T.eq("order: max price", colAt(row, 4), "103@4")
    T.eq("order: price", colAt(row, 3), "103@107")
    T.eq("order: buy", row.cellSpans[2].width .. "@" .. row.cellSpans[2].right, "61@210")
    T.eq("order: have", row.cellSpans[1].width .. "@" .. row.cellSpans[1].right, "36@271")
    local function spanAt(r, i) return r.cellSpans[i].width .. "@" .. r.cellSpans[i].right end
    for i = 1, 4 do
        T.eq("order: column " .. i .. " aligned in an indented row", spanAt(dim, i), spanAt(row, i))
    end
    T.eq("order: reported", table.concat(list.columnWidths.order, ","), "36,61,103,103")
    T.check("order: no entry columns", list.columnWidths.entry == nil)
    T.check("order: the largest price whole", whole(row.cols[3]), row.cols[3]:GetUnboundedStringWidth())
    T.check("order: the largest max price whole", whole(row.cols[4]), row.cols[4]:GetUnboundedStringWidth())
    T.eq("order: an indent level is 14", dim.points[1][4], 14)
    T.check("order: the tick", row.colTicks[1].shown)
    T.check("order: a small grey line", row.colSubs[3].shown and row.colSubs[3].text == "vendor")

    -- The gold column: behind the text, the row's whole height, one band.
    T.check("gold: shown", row.gold.shown and row.gold.layer ~= "OVERLAY")
    local function band(r)
        local a, b = r.gold.points[1], r.gold.points[2]
        return a[1] .. " " .. a[4] .. " " .. a[5] .. " " .. b[1] .. " " .. b[4] .. " " .. b[5] .. " " .. r.gold.width
    end
    T.eq("gold: top to bottom over the column and the edge", band(row), "TOPRIGHT 0 0 BOTTOMRIGHT 0 0 101")
    T.eq("gold: the same in an indented row", band(dim), band(row))
    T.eq("gold: no gap between the rows", -dim.points[1][5], -row.points[1][5] + row.height)
    T.check("gold: faint", row.gold.colorTexture[4] <= 0.25)

    T.check("dimmed: readable", dim.alpha >= 0.55, dim.alpha)
    T.check("dimmed: the max price whole", whole(dim.cols[4]))
    T.check("order: the name ends before the first column", -dim.text.points[2][4] > dim.cellSpans[1].right)
    ui.fire(dim, "OnEnter")
    T.check("order: a cut name in the tooltip", ui.tooltip:Text():find("A Very Long Reagent Name That Cannot Fit", 1, true) ~= nil,
        ui.tooltip:Text())

    -- A price of one's own: the box over column 3.
    list:EditCell(2, 3, "3s 50c", function(text) typed = text return true end)
    T.check("order: a cell can be edited", list.editBox and list.editBox.shown and list.editBox.width == 103
        and -list.editBox.points[1][4] == 107)
    local price = list.rows[2].cols[3]
    T.eq("order: the value under the box is out of sight", price.alpha, 0)
    list.editBox:SetText("4s")
    ui.fire(list.editBox, "OnEnterPressed")
    T.eq("order: and committed", typed, "4s")
    T.eq("order: the value is back", price.alpha, 1)

    list:Render({ { kind = "cols", layout = "order", text = "Wildvine", cols = { "0", "100", "28c", "40c" } } })
    local reused = list.rows[1]
    T.check("order reuse: the same frame", reused == row)
    T.check("order reuse: its own text", reused.cols[2].shown and reused.cols[2].text == "100")
    T.check("order reuse: no gold", not reused.gold.shown)
    T.check("order reuse: full strength", reused.alpha == 1)

    -- Another layout in the same frame keeps no gold.
    list:Render({ { kind = "cols", layout = "order", text = "a", goldCol = 4, cols = { "0", "make 1", "", "" } } })
    list:Render({ { kind = "cols", text = "Wool", cols = { "1", "2", "3", "4c" }, mark = "vendor" } })
    local plain = list.rows[1]
    T.check("other layout: no gold", not plain.gold.shown)
    T.eq("other layout: 18 high", plain.height, 18)
    T.eq("other layout: its own columns", column(plain, 4), "84@56")
end)

-- What a cell can carry besides its text, and that a reused row drops it.
T.section("order rows: ticks, lines under values, buttons, fonts", function()
    local ui, _, list = loadRows()
    local pressed, tip = {}, { { text = "Auctionator" }, { text = "Click to type your own price" } }
    list:Render({
        { kind = "cols", layout = "order", text = "Thick Leather", cols = { "100", "16", "4s 99c", "5s 28c" },
          colChecks = { [1] = true }, colButtons = { [3] = { tooltip = tip,
              onClick = function(b) pressed[#pressed + 1] = b end } } },
        { kind = "cols", layout = "order", indent = 3, text = "Deeprock Salt", cols = { "0", "2", "9s 74c", "" },
          colSubs = { [2] = "make 1", [3] = "yours" }, colFonts = { [4] = "GameFontNormalSmall" },
          colColors = { [3] = { 1, 0.5, 0 } } },
    })
    local row, second = list.rows[1], list.rows[2]
    local have = row.cellSpans[1]
    T.eq("a row without a line under a value is 22 high", row.height, 22)
    T.eq("tick: at its column's right edge", row.colTicks[1].points[1][4], -have.right)
    T.eq("tick: the number moved left for it", column(row, 1), (have.width - 14) .. "@" .. (have.right + 14))
    T.check("tick: none on the others", not (row.colTicks[2] and row.colTicks[2].shown))

    local cell, price = row.colButtons[3], row.cellSpans[3]
    T.eq("cell button: over its column", cell.width .. "@" .. -cell.points[1][4], price.width .. "@" .. price.right)
    ui.fire(cell, "OnClick", "LeftButton")
    T.eq("cell button: calls its handler", pressed[1], "LeftButton")
    ui.fire(cell, "OnEnter")
    T.check("cell button: its tooltip", ui.tooltip:Text():find("Click to type your own price", 1, true) ~= nil,
        ui.tooltip:Text())
    T.check("cell button: none on cells without one", not (row.colButtons[2] and row.colButtons[2].shown))

    T.eq("lines under values: 30 high", second.height, 30)
    T.eq("lines under values: the text", second.colSubs[2].text .. " " .. second.colSubs[3].text, "make 1 yours")
    T.eq("lines under values: grey", second.colSubs[3].color[1], 0.7)
    T.check("lines under values: below the value", second.colSubs[3].points[1][5] < 0 and second.cols[3].points[1][5] > 0)
    T.check("lines under values: none elsewhere", not second.colSubs[1].shown)
    T.eq("a cell's own font", second.cols[4].font, "GameFontNormalSmall")
    T.eq("the others the body font", second.cols[3].font, "GameFontHighlightSmall")
    T.eq("a cell's own colour", second.cols[3].color[2], 0.5)
    T.eq("indent: three levels", second.points[1][4], 42)

    list:Render({
        { kind = "cols", layout = "order", text = "Wildvine", cols = { "0", "33", "34c", "3s 26c" } },
        { kind = "cols", layout = "order", text = "Fixed Thread", cols = { "0", "1", "9s", "9s" } },
    })
    T.check("reuse: the same rows", list.rows[1] == row and list.rows[2] == second)
    T.check("reuse: no tick", not row.colTicks[1].shown)
    T.eq("reuse: the number back at its column's edge", column(row, 1), row.cellSpans[1].width .. "@" .. row.cellSpans[1].right)
    T.check("reuse: no cell button", not row.colButtons[3].shown)
    T.check("reuse: no line under a value", not second.colSubs[2].shown and not second.colSubs[3].shown)
    T.eq("reuse: 22 high again", second.height, 22)
    T.eq("reuse: the value back in the middle", second.cols[3].points[1][5] or 0, 0)
    T.eq("reuse: the body font, white", second.cols[4].font .. " " .. second.cols[3].color[2], "GameFontHighlightSmall 1")
    T.eq("reuse: not indented", second.points[1][4], 0)
end)

-- A two-part switch after a reagent's name.
T.section("order rows: the Buy / Make switch", function()
    local ui, W, list = loadRows()
    list:SetWidth(436)
    local BIG = "999g 99s 99c"
    local NAME = "Cured Thick Hide"   -- 96 wide on the fake UI
    local ways = {}
    local function switch(way)
        return { way = way, onWay = function(w) ways[#ways + 1] = w end, tooltip = { { "Buy it ready, or make it" } } }
    end
    local function render(way, price, more)
        local desc = { kind = "cols", layout = "order", icon = "i", text = NAME, goldCol = 4,
            cols = { "0", "make 2", price, price }, switch = way and switch(way) or nil }
        for key, value in pairs(more or {}) do desc[key] = value end
        list:Render({ desc, { kind = "cols", layout = "order", text = "Next", cols = { "1", "2", "3c", "4c" } } })
        return list.rows[1]
    end
    local function box(part, holder)   -- a part's left and right edge in the row
        local x = left(holder) + part.points[1][4]
        return x, x + part.width
    end
    local function middle(region) return region.points[1][5] end

    local row = render("make", "17s 50c")
    local buy, make = row.switch.buy, row.switch.make
    T.check("switch: two parts shown", row.switch.shown and buy.shown and make.shown)
    T.eq("switch: their texts", buy.text .. " " .. make.text, "Buy Make")
    T.check("switch: the way in use is selected", make.selected == true and buy.selected == false)
    T.eq("switch: a short name is whole", row.text.width, 96)
    local buyLeft, buyRight = box(buy, row.switch)
    local makeLeft, makeRight = box(make, row.switch)
    T.check("switch: the name ends before it", left(row.text) + row.text.width < buyLeft)
    T.check("switch: Buy, then Make", buyRight <= makeLeft)
    T.check("switch: it ends before the first column", makeRight <= row.width - row.cellSpans[1].right - row.cellSpans[1].width)
    T.check("switch: on the name's line", not row.switchBelow and row.height == 22 and middle(row.switch) == middle(row.text))
    ui.fire(make, "OnClick", "LeftButton")
    T.eq("switch: a click on the way in use does nothing", #ways, 0)
    ui.fire(buy, "OnClick", "LeftButton")
    T.eq("switch: a click on the other calls once with it", table.concat(ways, ","), "buy")
    ui.fire(buy, "OnEnter")
    T.check("switch: its tooltip", ui.tooltip.shown and ui.tooltip:Text() == "Buy it ready, or make it"
        and ui.tooltip.anchor == "ANCHOR_RIGHT")
    ui.fire(buy, "OnLeave")
    T.check("switch: gone on leave", not ui.tooltip.shown)
    local window = CreateFrame("Frame", nil, UIParent)
    list:SetTooltipAnchor(window)
    ui.fire(make, "OnEnter")
    T.check("switch: the tooltip beside the window", ui.tooltip.anchor == "ANCHOR_NONE"
        and ui.tooltip.points[#ui.tooltip.points][2] == window)

    local at = middle(row.switch)
    row = render("buy", "17s 50c", { colSubs = { [2] = "make 1" } })
    T.check("switch: the other way selected", row.switch.buy.selected and not row.switch.make.selected)
    T.check("switch: a row that grows does not move it", row.height == 30 and middle(row.switch) == at
        and row.switch.points[1][3] == "TOPLEFT")
    ui.fire(row.switch.make, "OnClick", "LeftButton")
    T.eq("switch: and to make", ways[2], "make")

    -- A name without the room before the columns: a line for it and the switch, above the figures.
    row = render("make", "17s 50c", { text = "Cured Thick Hide of a Very Long Name", itemId = nil,
        colButtons = { [3] = { onClick = function() end } } })
    local function middleOf(region)   -- downwards from the row's top
        return (region.points[1][3]:find("TOP") and 0 or row.height / 2) - region.points[1][5]
    end
    T.check("above: the name is whole", row.nameAbove == true and whole(row.text) and not row.switchBelow)
    T.eq("above: the row is that line and the figures' own", row.height, 18 + 22)
    T.eq("above: name, icon and switch in it", middleOf(row.text) .. " " .. middleOf(row.icon) .. " " .. middleOf(row.switch), "9 9 9")
    buyLeft = box(row.switch.buy, row.switch)
    makeLeft, makeRight = box(row.switch.make, row.switch)
    T.check("above: the switch after the name, inside the row", buyLeft > left(row.text) + row.text.width and makeRight <= row.width)
    for i = 1, 4 do T.eq("above: figure " .. i .. " under it", middleOf(row.cols[i]), 18 + 11) end
    T.eq("above: a click on a cell too", row.colButtons[3].height .. " " .. middleOf(row.colButtons[3]), "22 29")

    -- Room for the name, not for the switch after it: under the name.
    list:SetWidth(480)
    row = render(nil, BIG)
    local plain = {}
    for i = 1, 4 do plain[i] = column(row, i) end
    row = render("make", BIG, { colButtons = { [3] = { onClick = function() end } } })
    T.check("below: the switch under the name", row.switchBelow == true and middle(row.switch) < middle(row.text))
    T.check("below: the row as high as that needs", row.height >= -middle(row.switch) + row.switch.height / 2 and row.height > 22)
    T.eq("below: the next row starts after it", -list.rows[2].points[1][5], row.height)
    buyLeft = box(row.switch.buy, row.switch)
    makeLeft, makeRight = box(row.switch.make, row.switch)
    T.check("below: both parts inside the row", buyLeft >= 0 and makeRight <= row.width)
    T.check("below: whatever name fits keeps its line", row.text.width > 0
        and left(row.text) + row.text.width <= row.width - row.cellSpans[1].right - row.cellSpans[1].width)
    for i = 1, 4 do
        T.eq("below: column " .. i .. " where it was", column(row, i), plain[i])
        T.check("below: figure " .. i .. " whole", whole(row.cols[i]))
        -- (cells hang from the row's middle, the name from its top)
        T.eq("below: figure " .. i .. " level with the name", middle(row.cols[i]) - row.height / 2, middle(row.text))
    end
    T.check("below: the name is whole", whole(row.text) and not row.nameAbove)
    T.check("below: a cell's button keeps off the switch", row.colButtons[3].height == 22
        and row.colButtons[3].points[1][5] == middle(row.cols[3]))
    -- A name that is whole in little room has the switch beside it.
    list:SetWidth(380)
    row = render("make", "99s 99c")
    T.check("fixture: too little for a longer name", row.switchBelow or row.nameAbove)
    row = render("make", "99s 99c", { text = "Salt" })
    T.check("a short name needs no floor", not row.switchBelow and whole(row.text))

    local held = row.switch
    row = render(nil, "17s 50c")
    T.check("switch reuse: the same row, none shown", row.switch == held and not held.shown and not row.switchBelow)
    T.check("switch reuse: no click left over", held.buy.scripts.OnClick == nil and held.make.scripts.OnClick == nil)
    T.check("switch reuse: 22 high, all in the middle", row.height == 22 and middle(row.cols[3]) == 0 and middle(row.text) == 0
        and middle(row.icon) == 0)
    render("make", "17s 50c")
    list:Render({ { kind = "cols", text = "Wool", cols = { "1", "2", "3", "4c" }, switch = switch("buy"), colBoxes = { [4] = true } } })
    T.check("switch: only in the order layout", list.rows[1].switch == held and not held.shown
        and not (list.rows[1].cellBoxes[4] and list.rows[1].cellBoxes[4].shown))
end)

-- A dark inset behind a value that can be typed.
T.section("order rows: boxed cells", function()
    local ui, W, list = loadRows()
    list:SetWidth(380)
    local BIG = "999g 99s 99c"
    local clicked, typed = 0, nil
    local function rows(third, more)
        local desc = { kind = "cols", layout = "order", icon = "i", text = "Thick Leather", goldCol = 4,
            cols = { "103", "697", BIG, BIG }, colBoxes = { [3] = third },
            colButtons = { [3] = { onClick = function() clicked = clicked + 1 end } } }
        for key, value in pairs(more or {}) do desc[key] = value end
        return { desc, { kind = "cols", layout = "order", text = "Rune Thread", cols = { "1", "2", "50s", "vendor" } } }
    end
    -- What a region anchored by its right takes, from the row's right edge.
    local function spanOf(region) local r = -region.points[1][4] return r, r + region.width end

    list:Render(rows(true))
    local row, plain = list.rows[1], list.rows[2]
    local box, value = row.cellBoxes[3], row.cols[3]
    T.check("box: shown behind its value", box.shown and box.fill.shown and box.layer ~= "OVERLAY")
    local boxRight, boxLeft = spanOf(box)
    local valueRight = spanOf(value)
    T.check("box: the value whole inside it, right-aligned", whole(value) and valueRight > boxRight
        and valueRight + value:GetUnboundedStringWidth() < boxLeft)
    T.check("box: inside its column", boxRight >= row.cellSpans[3].right
        and boxLeft <= row.cellSpans[3].right + row.cellSpans[3].width)
    T.check("box: inside its row", box.height <= row.height and row.height == 22)
    T.check("box: a dark ground", box.fill.colorTexture[1] < 0.15)
    T.check("box: none on the other cells", not (row.cellBoxes[2] and row.cellBoxes[2].shown)
        and not (plain.cellBoxes[3] and plain.cellBoxes[3].shown))
    for i = 1, 4 do
        T.check("box: figure " .. i .. " whole at 380", whole(row.cols[i]))
        T.eq("box: column " .. i .. " the same in every row", plain.cellSpans[i].width .. "@" .. plain.cellSpans[i].right,
            row.cellSpans[i].width .. "@" .. row.cellSpans[i].right)
    end
    local buttonRight, buttonLeft = spanOf(row.colButtons[3])
    T.check("box: a click anywhere on it", buttonRight <= boxRight and buttonLeft >= boxLeft and row.colButtons[3].height >= box.height)
    ui.fire(row.colButtons[3], "OnClick", "LeftButton")
    T.eq("box: calls the cell's handler", clicked, 1)

    -- The edit box takes the box's place.
    local function covers(name)
        local editRight, editLeft = spanOf(list.editBox)
        T.check(name .. ": over the whole box", editRight == boxRight and editLeft == boxLeft
            and list.editBox.height >= row.cellBoxes[3].height and list.editBox.points[1][5] == row.cellBoxes[3].points[1][5])
    end
    list:EditCell(1, 3, "5s 4c", function(text) typed = text return true end)
    covers("edit")
    T.check("edit: the box does not show through", box.alpha == 0 and box.fill.alpha == 0)
    list.editBox:SetText("4s")
    ui.fire(list.editBox, "OnEnterPressed")
    T.check("edit: committed, the box back", typed == "4s" and box.alpha == 1 and box.fill.alpha == 1)

    local edge = table.concat(box.colorTexture, ",")
    list:Render(rows("yours", { colSubs = { [3] = "yours" }, switch = { way = "buy" } }))
    T.check("yours: the same box, another border", row.cellBoxes[3] == box and box.shown
        and table.concat(box.colorTexture, ",") ~= edge)
    local top = row.height / 2 - box.points[1][5] - box.height / 2
    T.check("yours: the box inside the row, the word under it", top >= 0
        and row.colSubs[3].shown and row.colSubs[3].points[1][5] < box.points[1][5] - box.height / 2)
    T.eq("yours: the value in the box's middle", value.points[1][5], box.points[1][5])
    boxRight, boxLeft = spanOf(box)
    list:EditCell(1, 3, "", function() return true end)
    covers("yours, edit")
    list:Render(rows(true))
    T.eq("true again: the plain border", table.concat(box.colorTexture, ","), edge)

    list:Render(rows(nil))
    T.check("box reuse: hidden", row.cellBoxes[3] == box and not box.shown and not box.fill.shown)
    T.eq("box reuse: the value back at its column's edge", spanOf(value), row.cellSpans[3].right)
    list:EditCell(1, 3, "", function() return true end)
    T.eq("box reuse: an edit over the whole cell", list.editBox.width, row.cellSpans[3].width)
    list:Render(rows(true))
    list:Render({})
    T.check("box: a row put away shows none", not box.shown and not box.fill.shown)
end)

-- Boxed or not, the figures of one column end at the same place.
T.section("order rows: figures line up with boxed ones", function()
    local _, _, list = loadRows()
    local BIG = "999g 99s 99c"
    local function endOf(region) return -region.points[1][4] end
    local function row(price, box, sub)
        return { kind = "cols", layout = "order", text = "Reagent", cols = { "1", "2", price, "5s" },
            colBoxes = { [3] = box }, colSubs = { [3] = sub } }
    end
    local title = { kind = "cols", layout = "order", header = true, text = "Reagent",
        cols = { "Have", "Buy", "Price", "Max price" } }
    list:Render({ row("5s 4c", true), row(BIG, nil, "vendor"), row("4s 50c", "yours", "yours"), title })
    local rows = list.rows
    T.eq("line up: without a box as with one", endOf(rows[2].cols[3]), endOf(rows[1].cols[3]))
    T.eq("line up: and as one of the player's own", endOf(rows[3].cols[3]), endOf(rows[1].cols[3]))
    T.check("line up: inside the box", endOf(rows[1].cols[3]) > endOf(rows[1].cellBoxes[3]))
    T.eq("line up: the word under a figure ends with it", endOf(rows[2].colSubs[3]), endOf(rows[2].cols[3]))
    T.eq("line up: under a boxed one too", endOf(rows[3].colSubs[3]), endOf(rows[3].cols[3]))
    T.check("line up: the widest one, not boxed, is whole", whole(rows[2].cols[3]))
    T.eq("line up: the title keeps the column's edge", endOf(rows[4].cols[3]), rows[4].cellSpans[3].right)
    for _, i in ipairs({ 1, 2, 4 }) do
        T.eq("line up: column " .. i .. " has no box and stays", endOf(rows[2].cols[i]), rows[2].cellSpans[i].right)
    end
    -- A line under a value that is wider than any figure has its room as well.
    list:Render({ row("1c", true), row("2c", nil, "a long word under it") })
    T.check("line up: a wide word under a figure is whole", whole(list.rows[2].colSubs[3]))

    list:Render({ row("5s 4c"), row(BIG, nil, "vendor"), row("4s 50c") })
    for n = 1, 3 do
        T.eq("no box in the render: row " .. n .. " at the column's edge", endOf(list.rows[n].cols[3]), 4 + 60)
    end
    T.eq("no box in the render: the word too", endOf(list.rows[2].colSubs[3]), 4 + 60)
    T.eq("no box in the render: the column as wide as its figure", list.rows[1].cellSpans[3].width, 103)
end)

T.section("order rows: the switch under the name or beside it on a line of its own", function()
    local _, _, list = loadRows()
    local BIG = "999g 99s 99c"
    local LINE = 12   -- a line of the small font
    local function check(name, width, made)
        local at = name:match("^%a+")
        list:SetWidth(width)
        list:Render({ { kind = "cols", layout = "order", icon = "i", text = "Cured Thick Hide",
            cols = { "103", made, BIG, BIG }, colBoxes = { [3] = "yours" },
            colSubs = { [2] = made, [3] = "yours" }, switch = { way = "make" } } })
        local row = list.rows[1]
        T.check(name .. ": " .. at, row.switchBelow == (at == "below" or nil) and row.nameAbove == (at == "above" or nil))
        -- Rectangles from the row's top left: left, right, top, bottom.
        local sw = row.switch
        local sl, sm = sw.points[1][4], -sw.points[1][5]
        local s = { sl, sl + sw.width, sm - sw.height / 2, sm + sw.height / 2 }
        local deepest = s[4]
        local function apart(what, region, w, h)
            local right = row.width + region.points[1][4]
            local mid = row.height / 2 - region.points[1][5]
            local r = { right - w, right, mid - h / 2, mid + h / 2 }
            deepest = math.max(deepest, r[4])
            T.check(name .. ": clear of " .. what, r[2] <= s[1] or r[1] >= s[2] or r[4] <= s[3] or r[3] >= s[4],
                table.concat(r, ",") .. " against " .. table.concat(s, ","))
            T.check(name .. ": " .. what .. " inside the row", r[3] >= 0 and r[4] <= row.height)
        end
        for i = 1, 4 do
            apart("figure " .. i, row.cols[i], row.cols[i]:GetUnboundedStringWidth(), LINE)
        end
        for _, i in ipairs({ 2, 3 }) do
            apart("the word under " .. i, row.colSubs[i], row.colSubs[i]:GetUnboundedStringWidth(), LINE)
        end
        apart("the box", row.cellBoxes[3], row.cellBoxes[3].width, row.cellBoxes[3].height)
        T.check(name .. ": as high as the tallest needs", row.height >= deepest and row.height <= deepest + 4,
            row.height .. " for " .. deepest)
    end
    check("below, 450", 450, "make 2")
    check("above, 380", 380, "make 2")
    -- (so narrow that the word under Buy reaches over the switch's place)
    check("above, 340", 340, "make 1000")
end)

T.section("picked rows", function()
    local ui, W, list = loadRows()
    local changes, removed = {}, 0
    local function order()
        return {
            { kind = "picked", icon = "i", text = "Wild Leather Leggings", tag = "Auction",
              stepper = { value = 50, step = 1, onChange = function(n) changes[#changes + 1] = n end },
              action = { text = "Remove", onClick = function() removed = removed + 1 end } },
            { kind = "picked", icon = "i", text = "Wild Leather Vest", sub = "No price for Wildvine",
              stepper = { value = 20, step = 2, onChange = function() end },
              action = { text = "Remove", onClick = function() end } },
        }
    end
    list:Render(order())
    local row, second = list.rows[1], list.rows[2]
    T.eq("picked: 26 high", row.height, 26)
    T.check("picked: the stepper shows its number", row.stepper.shown and row.stepper:Get() == 50)
    T.eq("picked: and its step", second.stepper.step, 2)
    T.check("picked: the tag after the name", row.tag.shown and row.tag.text.text == "Auction"
        and left(row.tag) >= left(row.text) + row.text.width)
    T.check("picked: the action at the right", row.action.shown and row.action.label.text == "Remove")
    T.check("picked: the stepper left of the action",
        -row.stepper.points[1][4] >= -row.action.points[1][4] + row.action.width)
    T.check("picked: name and tag left of the stepper",
        left(row.tag) + row.tag.width <= row.width + row.stepper.points[1][4] - row.stepper.width)
    T.check("picked: a second line in orange", second.sub.shown and second.sub.text == "No price for Wildvine"
        and second.sub.color[1] == 1 and second.sub.color[2] < 0.8 and second.sub.color[3] < 0.5)
    T.check("picked: and the row grows", second.height > 26, second.height)
    ui.fire(row.stepper.plus, "OnClick")
    T.eq("picked: the stepper's change", changes[1], 51)
    ui.fire(row.action, "OnClick")
    T.eq("picked: the action's click", removed, 1)

    -- Half typed while the list is drawn again.
    local box = row.stepper.box
    box:SetFocus()
    box:type("7")
    box:erase()
    local typing = row.stepper:Typing()
    list:Render(order())
    T.check("picked: the same frame and stepper", list.rows[1] == row and row.stepper.box == box)
    row.stepper:ResumeTyping(typing)
    T.check("picked: the box is as it was left", box:HasFocus() and box.text == "", box.text)
    box:type("1")
    box:type("2")
    typing = row.stepper:Typing()
    local shorter = order()
    shorter[1].stepper.value = 12
    list:Render(shorter)
    row.stepper:ResumeTyping(typing)
    T.eq("picked: typed digits stay", box.text, "12")
    box:type("5")
    T.eq("picked: and the next one is added", box.text, "125")
    T.eq("picked: told at once", changes[#changes], 125)

    -- A grey line of the row's whole width, and what is wrong under it.
    local told = order()
    told[1].info = "Each: cost |cffffffff73s 50c|r, AH price |cffffffff1g 44s 50c|r"
    told[2].info = told[1].info
    list:Render(told)
    row, second = list.rows[1], list.rows[2]
    T.check("picked: the info line, with coins", row.info.shown and row.info.text:find("|T", 1, true) ~= nil
        and row.info.color[1] == 0.7 and not row.sub.shown)
    T.check("picked: it has the row's width and fits", row.info.width > row.text.width
        and row.info.width >= row.info:GetUnboundedStringWidth(), row.info.width)
    T.check("picked: the row grows with it", row.height > 26 and second.height > row.height, second.height)
    T.check("picked: what is wrong stands under it", second.sub.points[1][5] < second.info.points[1][5])

    -- What to learn first: lines of their own between the two.
    local info = told[1].info
    local learn = { { text = "Learn first: Pattern: Vest, 1g 20s at a vendor." }, { text = "Learn first: Hide, 18s." } }
    list:Render({ { kind = "picked", text = "Vest", info = info, learn = learn, sub = "No price" },
        { kind = "picked", text = "Vest", learn = { learn[1] }, sub = "No price",
          stepper = { value = 20, step = 2, onChange = function() end } } })
    local first, bare = list.rows[1], list.rows[2]
    local function top(region) return -region.points[1][5] end
    T.check("picked: under the info, over what is wrong", top(first.info) < top(first.learn[1])
        and top(first.learn[1]) < top(first.learn[2]) and top(first.learn[2]) < top(first.sub))
    T.check("picked: with coins, wrapping", first.learn[1].shown and first.learn[1].text:find("|T", 1, true)
        and first.learn[1].wordWrap ~= false)
    T.check("picked: the row holds them", first.height >= top(first.sub) + 12, first.height)
    T.check("picked: straight under the name it stops at the number", bare.learn[1].width < first.learn[1].width
        and bare.sub.width == first.sub.width, bare.learn[1].width)
    list:Render({ { kind = "picked", text = "Vest", learn = { learn[2] } }, { kind = "picked", text = "Bare" } })
    T.check("picked reuse: no line left over", list.rows[1].learn[1].shown and not list.rows[1].learn[2].shown
        and not list.rows[2].learn[1].shown and list.rows[2].height == 26)
    list:Render(told)
    row, second = list.rows[1], list.rows[2]

    -- A fold head: the chevron first, a click on it is the row's.
    local folds, plainLeft = 0, left(row.text)
    local folding = order()
    for _, desc in ipairs(folding) do desc.toggle, desc.onClick = "closed", function() folds = folds + 1 end end
    list:Render(folding)
    T.check("picked: a chevron, icon and name after it", row.chevron.shown
        and left(row.icon) >= left(row.chevron) + row.chevron:GetWidth() and left(row.text) > plainLeft)
    ui.fire(row.chevron, "OnClick", "LeftButton")
    ui.fire(row, "OnClick", "LeftButton")
    ui.fire(row.stepper.plus, "OnClick")
    T.eq("picked: folded by chevron and row, not by the number", folds, 2)

    list:Render({ { kind = "picked", text = "Bare" } })
    local reused = list.rows[1]
    T.check("picked reuse: the same frame", reused == row)
    T.check("picked reuse: nothing left over", not reused.stepper.shown and not reused.tag.shown
        and not reused.action.shown and not reused.sub.shown and not reused.info.shown and not reused.icon.shown and not reused.chevron.shown
        and reused.height == 26)
    T.check("picked reuse: the box gave the keyboard up", not box:HasFocus())

    list:Render({ { kind = "picked", text = "A Very Long Recipe Name That Cannot Possibly Fit In The Row At All",
        stepper = { value = 3, step = 1, onChange = function(n) changes[#changes + 1] = n end },
        action = { text = "Remove", onClick = function() end } } })
    reused = list.rows[1]
    T.eq("picked: a new stepper spec", reused.stepper:Get(), 3)
    ui.fire(reused.stepper.plus, "OnClick")
    T.eq("picked: and its own change", changes[#changes], 4)
    T.check("picked: a long name wraps", reused.text.width < reused.text:GetUnboundedStringWidth() and reused.text.wordWrap)
    ui.fire(reused, "OnEnter")
    T.check("picked: with the full name in the tooltip", ui.tooltip:Text():find("At All", 1, true) ~= nil, ui.tooltip:Text())
end)

T.section("a picked row with a long name", function()
    local ui, _, list = loadRows()
    ui.wrapped = true
    local function pick(name, more)
        local desc = { kind = "picked", recipeId = 1, icon = "i", text = name, tag = "Auction", toggle = "open",
            stepper = { value = 3, step = 1, onChange = function() end }, action = { text = "Remove", onClick = function() end } }
        for key, value in pairs(more or {}) do desc[key] = value end
        return desc
    end
    local function top(region) return -region.points[1][5] end
    local INFO = { info = "Each: cost 14g 7s 98c, AH price 14g 87s 99c", made = { text = "1 of 4 made" } }
    list:Render({ pick("Vest", INFO), pick("Vest") })
    local row, bare = list.rows[1], list.rows[2]
    local height, info, made, name = row.height, top(row.info), top(row.made), top(row.text)
    T.eq("one line: its middle is the row's first", name .. " " .. bare.height, "7 26")
    list:Render({ pick("Blue Dragonscale Shoulders of Two Lines", INFO), pick("Blue Dragonscale Shoulders of Two Lines") })
    local more = row.text:GetStringHeight() - 12
    T.check("it wraps, no word is lost", row.text.wordWrap and more >= 12)
    T.eq("its first line stays where it was", top(row.text), name)
    T.eq("tag, number and Remove stay in it", top(row.tag) .. " " .. top(row.stepper) .. " " .. top(row.action), "13 13 13")
    T.eq("what is under it moves down by its other lines", top(row.info) - info .. " " .. top(row.made) - made .. " "
        .. row.height - height, more .. " " .. more .. " " .. more)
    T.eq("a row with nothing under it grows as well", bare.height, 26 + more)
    T.check("clear of the tag", row.text.points[1][4] + row.text.width <= row.tag.points[1][4])
    -- the line that has the whole width keeps off the number
    list:Render({ pick("Vest", { info = "Each: cost 114g 7s 98c, AH price 114g 87s 99c each and more of it" }) })
    T.eq("a longer line starts under the number", top(row.info), 25)
    list:Render({ pick("Vest", INFO), pick("Vest") })
    T.check("a reused row: as before", row.height == height and bare.height == 26 and not row.text.wordWrap)
end)

T.section("a picked row that loses money", function()
    local ui, _, list = loadRows()
    ui.wrapped = true
    local clicks = {}
    local TEXT = "Loses 30g 84s 80c at today's prices, even if it sells. "
        .. "Blue Dragonscale costs 34s 79c, your max price is 9s 42c."
    local function desc(loss)
        return { kind = "picked", text = "Vest", itemId = 8211, info = "Each: cost 73s", loss = loss,
            learn = { { text = "Learn first: Hide, 18s." } }, sub = "No price", toggle = "open",
            onClick = function(button) clicks[#clicks + 1] = button end }
    end
    local function top(region) return -region.points[1][5] end
    list:Render({ desc() })
    local row = list.rows[1]
    local height = row.height
    T.check("without a loss: nothing made for it", not row.lossHover)
    list:Render({ desc({ text = TEXT, tooltip = { { text = "Why." } } }) })
    T.check("the same row", list.rows[1] == row)
    T.check("red, with coins, wrapping", row.loss.shown and row.loss.color[1] == 1 and row.loss.color[2] < 0.5
        and row.loss.text:find("|T", 1, true) ~= nil and row.loss.wordWrap ~= false)
    T.check("under Each, over the rest", top(row.info) < top(row.loss) and top(row.loss) < top(row.learn[1])
        and top(row.learn[1]) < top(row.sub))
    T.check("the lines after it start under its last line", top(row.learn[1]) >= top(row.loss) + row.loss:GetStringHeight()
        and row.loss:GetStringHeight() >= 24, row.loss:GetStringHeight())
    T.eq("the row grows by its height", row.height, height + row.loss:GetStringHeight())
    local hover = row.lossHover
    T.eq("the mouse area covers it", hover.width .. "x" .. hover.height, row.loss.width .. "x" .. row.loss:GetStringHeight())
    T.check("... from its top left", hover.points[1][2] == row.loss and hover.points[1][4] == 0 and hover.points[1][5] == 0)
    ui.fire(hover, "OnEnter")
    T.eq("its own hover, not the item's", ui.tooltip:Text(), "Why.")
    ui.fire(hover, "OnClick", "LeftButton")
    T.eq("a click there folds, as on the row", table.concat(clicks, ","), "LeftButton")
    list:Render({ desc() })
    T.check("reused without one: gone", not row.loss.shown and not hover.shown and row.height == height, row.height)
end)

T.section("a picked row that says what is made", function()
    local _, _, list = loadRows()
    local function pick(more)
        local desc = { kind = "picked", recipeId = 1, text = "Vest", info = "Each: cost 73s", sub = "No price",
            loss = { text = "Loses 1s.", tooltip = {} }, stepper = { value = 38, step = 1, onChange = function() end } }
        for key, value in pairs(more) do desc[key] = value end
        return desc
    end
    list:Render({ pick({}) })
    local row = list.rows[1]
    local height, top = row.height, function(region) return -region.points[1][5] end
    T.check("without: hidden", not row.made.shown)
    list:Render({ pick({ made = { text = "12 of 50 made" } }) })
    T.check("first under the name, in grey", row.made.shown and row.made.text == "12 of 50 made"
        and top(row.made) < top(row.info) and top(row.info) < top(row.loss)
        and row.made.color[1] == 0.7 and row.made.color[2] == 0.7)
    T.check("the row grows, and it stops at the number", row.height == height + 12 and row.made.width < row.info.width)
    list:Render({ { kind = "picked", recipeId = 1, text = "Vest", made = { text = "All 50 made", done = true },
        action = { text = "Remove", onClick = function() end } } })
    T.eq("done: green", table.concat(row.made.color, " ", 1, 3), "0.25 0.75 0.25")
    T.check("nothing else but the action", row.action.shown and not row.stepper.shown and not row.info.shown
        and not row.loss.shown and not row.sub.shown and not (row.chevron and row.chevron.shown))
    T.check("the row holds it", row.height >= top(row.made) + 12)
    list:Render({ pick({}) })
    T.check("reused without: gone", not row.made.shown and row.height == height)
end)

T.section("a picked row that stands for another recipe", function()
    local _, _, list = loadRows()
    local function pick(id, value)
        return { kind = "picked", recipeId = id, text = "Recipe " .. id, stepper = { value = value, step = 1,
            onChange = function() end } }
    end
    list:Render({ pick(1, 50), pick(2, 20) })
    local box = list.rows[1].stepper.box
    box:SetFocus()
    box:HighlightText()
    box:erase()
    list:Render({ pick(2, 20) })
    T.eq("its own number, not what was left in the box", list.rows[1].stepper.box.text, "20")
    T.eq("one row", #list.rows, 1)
end)

-- A thin line before every column, clear of the figures on both sides.
T.section("lines between the columns", function()
    local ui, W, list = loadRows()
    local BIG = "888g 88s 88c"
    -- from the row's right edge: where a figure starts and ends, and the line
    local function check(label, row, cells, edges)
        for i, cell in ipairs(cells) do
            local line = row.columnLines and row.columnLines[i]
            T.check(label .. ": a line before column " .. i, line and line.shown and line.width == 1)
            local at = -line.points[1][4]
            local start = -cell.points[1][4] + cell:GetUnboundedStringWidth()
            T.check(label .. ": clear of figure " .. i, at - start >= 5, at - start)
            if i > 1 then
                T.check(label .. ": and of the one before", -cells[i - 1].points[1][4] - at >= 5, at)
            end
            T.check(label .. ": top to bottom", line.points[1][1] == "TOPRIGHT" and line.points[2][1] == "BOTTOMRIGHT")
        end
    end
    list:SetColumnFloor("entry", { 40, 40, 40, 40 })
    list:Render({ { kind = "entry", text = "A", cells = { { text = BIG }, { text = BIG }, { text = BIG }, { text = BIG } } },
        { kind = "cols", layout = "order", goldCol = 4, text = "B", cols = { "1040", "make 1040", BIG, BIG }, colBoxes = { [3] = true } } })
    check("recipes", list.rows[1], list.rows[1].cells)
    local cols = list.rows[2].cols
    check("reagents", list.rows[2], { cols[1], cols[2], cols[3], cols[4] })
    list:SetColumnFloor("entry", { 40, 40, 40 })
    list:Render({ { kind = "entry", text = "A", cells = { { text = BIG }, { text = BIG }, { text = BIG } } },
        { kind = "cols", layout = "order", text = "The same at a second place", cols = { "", "", "1s", "2s" } },
        { kind = "cols", text = "Leveling", cols = { "1", "2", "3", "4" } } })
    T.check("a column less, a line less", not list.rows[1].columnLines[4].shown)
    local lines = list.rows[2].columnLines
    T.check("none where the name reaches", not (lines[1] and lines[1].shown) and not (lines[2] and lines[2].shown)
        and lines[3].shown and lines[4].shown)
    lines = list.rows[3].columnLines or {}
    T.check("none in the leveling tables", not (lines[1] and lines[1].shown) and not (lines[4] and lines[4].shown))

    -- Shaded from the list's edge, also an indented row.
    list:Render({ { kind = "cols", layout = "order", text = "B", indent = 1, cols = { "1", "2", "3s", "4s" },
        bg = { 1, 1, 1, 0.1 }, bgWide = true } })
    T.check("shaded from the list's edge", list.rows[1].bg.points[1][4] == -14 and list.rows[1].bg.shown)

    -- The titles have theirs at the same places.
    local titles = W.CreateColumnTitles(_G.UIParent, function() end)
    titles:Set({ { key = "a", text = "A" }, { key = "b", text = "B", width = 70 }, { key = "c", text = "C", width = 80 } })
    titles:Layout(0, 0, 400)
    T.check("titles: no line before the names", not titles.columnLines[1])
    T.eq("titles: before each column", titles.columnLines[2].points[1][4] .. " " .. titles.columnLines[3].points[1][4], "-144 -74")
end)

T.section("item and total: two tables in one list", function()
    local _, _, list = loadRows()
    local function rows()
        return {
            { kind = "cols", layout = "item", text = "Thick Leather", cols = { "16", "800", "3s 50c" } },
            { kind = "cols", layout = "item", indent = 1, text = "Salt", cols = { "2", "100", "2s 79c" } },
            { kind = "cols", layout = "item", text = "Hide", cols = { "2", "100", "9s 90c" }, colSubs = { [3] = "make 8s 47c" },
              switch = { way = "make", onWay = function() end } },
            { kind = "cols", layout = "total", goldCol = 5, text = "Thick Leather",
              cols = { "1040", "103", "937", "3s 50c", "4s 80c" }, colBoxes = { [4] = true } },
            { kind = "cols", layout = "total", goldCol = 5, text = "Salt", cols = { "120", "18", "", "2s 79c", "vendor" },
              colChecks = { [3] = true } },
        }
    end
    list:Render(rows())
    local R = list.rows
    T.eq("three columns and five", #list.columnWidths.item .. " " .. #list.columnWidths.total, "3 5")
    T.check("no order columns", list.columnWidths.order == nil)
    T.eq("the total's boxes move nothing in the item table", -R[1].cols[3].points[1][4], 4)
    T.check("a figure beside a box ends where the boxed one does", R[4].cols[4].points[1][4] == R[5].cols[4].points[1][4]
        and R[5].cols[4].points[1][4] < R[5].cols[5].points[1][4] - R[5].cols[5].width)
    T.eq("the gold behind the last column", R[4].gold.shown and R[4].gold.points[1][4], 0)
    T.check("every cell of the total", R[4].cols[1].text == "1040" and R[4].cols[5].shown and whole(R[4].cols[5]))
    T.check("an indented row, the switch", R[2].points[1][4] == 14 and R[3].switch.shown)

    -- lines: each row has every one, over its whole height, at one place per table
    for i, row in ipairs(R) do
        local first = R[i <= 3 and 1 or 4]
        for c = 1, i <= 3 and 3 or 5 do
            local line = row.columnLines[c]
            T.check("line " .. c .. " of row " .. i, line.shown and line.points[1][1] == "TOPRIGHT"
                and line.points[2][1] == "BOTTOMRIGHT" and line.points[1][5] == 0 and line.points[2][5] == 0)
            T.eq("at one place " .. i .. "/" .. c, line.points[1][4], first.columnLines[c].points[1][4])
        end
        if R[i + 1] then T.eq("no gap under row " .. i, -R[i + 1].points[1][5], -row.points[1][5] + row.height) end
    end

    local five = R[4]
    list:Render({ rows()[1], rows()[2], rows()[3], rows()[1] })
    T.check("a reused row keeps no fourth and fifth", list.rows[4] == five and not five.columnLines[4].shown
        and not five.columnLines[5].shown and not five.cols[5].shown)
    list:SetColumnFloor("total", { 90, 36, 44, 60, 60 })
    list:Render(rows())
    T.eq("a floor of its own", list.columnWidths.total[1] .. " " .. (list.columnWidths.item[1] < 90 and "less" or "?"), "90 less")
end)

T.section("story: the last column is a sentence", function()
    local ui, W, list = loadRows()
    ui.wrapped = true
    local LONG = "3 sold, listed until Dec 24, 18:40 and one more word after it"
    local function row(last, layout)
        return { kind = "cols", layout = layout or "story", text = "Dec 24, 18:40", cols = { "2", "12g 34s 56c", last } }
    end
    list:Render({ row("sold"), row(LONG), row("9s 90c", "item") })
    local R, widths = list.rows, list.columnWidths.story
    T.eq("three columns", #widths, 3)
    local sum = widths[1] + widths[2] + widths[3]
    T.check("the first column keeps its room", list.width - sum - 4 >= W.RowListMetrics.STORY_NAME, list.width - sum)
    local short, long = R[1].cols[3], R[2].cols[3]
    T.eq("from the left", short.justifyH .. " " .. long.justifyH, "LEFT LEFT")
    T.eq("the figures from the right", R[1].cols[2].justifyH, "RIGHT")
    T.eq("inside its column, clear of the line", short.width, widths[3] - W.COLUMN_AIR)
    T.eq("one line: a plain row", R[1].height, 22)
    T.check("a long one wraps and its row grows", R[2].height >= long:GetStringHeight() + 6 and R[2].height > 22, R[2].height)
    T.eq("no gap under it", -R[3].points[1][5], -R[2].points[1][5] + R[2].height)
    local pooled = R[1]
    list:Render({ row("9s 90c", "item"), row("9s 90c", "item"), row("9s 90c", "item") })
    T.eq("a reused row of another table is as ever", pooled.cols[3].justifyH .. " " .. pooled.height, "RIGHT 22")
    -- its title stands over the text
    local titles = W.CreateColumnTitles(ui.UIParent or UIParent, function() end)
    titles:Set({ { key = "a", text = "When" }, { key = "b", text = "Price", width = 70 },
        { key = "c", text = "What came of it", width = 150, align = "LEFT" } })
    local cell = titles.cells[3].text
    T.eq("a title from the left", cell.justifyH .. " " .. cell.points[1][1] .. " " .. cell.points[1][4], "LEFT BOTTOMLEFT " .. W.COLUMN_AIR)
    titles:Set({ { key = "a", text = "Material" }, { key = "b", text = "Price", width = 70 }, { key = "c", text = "Cost", width = 60 } })
    T.eq("and from the right again", cell.justifyH .. " " .. cell.points[1][1] .. " " .. cell.points[1][4], "RIGHT BOTTOMRIGHT 0")
end)

T.section("item and total: a name without the room for one line", function()
    local _, _, list = loadRows()
    local function rows(name)
        return {
            { kind = "cols", layout = "total", goldCol = 5, text = name, cols = { "279972", "100", "279872", "10g 25s 50c", "" },
              colBoxes = { [4] = true }, colButtons = { [4] = { onClick = function() end } } },
            { kind = "cols", layout = "item", text = "Salt", cols = { "2", "100", "2s 79c" } },
        }
    end
    list:Render(rows("Enchanted Heavy Scorpid Scale of the Long Name"))
    local row = list.rows[1]
    T.check("it wraps", row.text.wordWrap and row.height == 22)
    row.text.stringHeight = 26
    list:Render(rows("Enchanted Heavy Scorpid Scale of the Long Name"))
    T.eq("two lines: the row grows", row.height, 32)
    T.check("... the figures in its middle", row.cols[4].points[1][5] == 0 and row.cols[1].points[1][5] == 0)
    T.eq("... a click counts over all of it", row.colButtons[4].height, 32)
    T.check("a name with room does not", not list.rows[2].text.wordWrap and list.rows[2].height == 22)
    list:Render(rows("Salt"))
    T.check("a reused row wraps no more", not row.text.wordWrap and row.height == 22)
    local order = { kind = "cols", layout = "order", text = "Enchanted Heavy Scorpid Scale of the Long Name",
        cols = { "279972", "279872", "10g 25s 50c", "10g 25s 50c" } }
    list:Render({ order })
    T.check("the chosen recipe's table too", list.rows[1].text.wordWrap or list.rows[1].nameAbove)
end)

T.section("total: a name whose words do not fit stands above its figures", function()
    local ui, _, list = loadRows()
    ui.wrapped = true
    local BIG = "12g 91s 48c"
    local clicked
    local function row(name, todo, sub)
        return { kind = "cols", layout = "total", goldCol = 5, icon = "i", text = name, cols = { "6820", "300", todo, BIG, BIG },
            colSubs = { [3] = sub }, colBoxes = { [4] = true }, colChecks = { [2] = true },
            colButtons = { [4] = { onClick = function() clicked = true end } } }
    end
    -- middles, downwards from the row's top
    local function middle(r, region)
        local at = region.points[1]
        return (at[3]:find("TOP") and 0 or r.height / 2) - at[5]
    end
    list:SetWidth(416)
    list:Render({ row("Thick Leather", "buy 6820", "guild bank 150 ..."), row("Salt", "missing 5") })
    local first, second = list.rows[1], list.rows[2]
    T.eq("above", first.nameAbove, true)
    T.eq("the row: a line for the name, then as high as ever", first.height, 18 + 34)
    T.eq("name and icon in that line", middle(first, first.text) .. " " .. middle(first, first.icon), "9 9")
    T.eq("the name has the whole row", first.text.points[2][3] .. " " .. first.text.points[2][4] .. " " .. first.text.points[2][5],
        "TOPRIGHT -4 " .. first.text.points[1][5])
    T.eq("value, small line, box, tick under it",
        middle(first, first.cols[3]) .. " " .. middle(first, first.colSubs[3]) .. " " .. middle(first, first.cellBoxes[4])
        .. " " .. middle(first, first.colTicks[2]), 18 + 17 - 6 .. " " .. 18 + 17 + 9 .. " 35 35")
    T.eq("a click on a cell: the cells' height, under the name",
        first.colButtons[4].height .. " " .. middle(first, first.colButtons[4]), "34 35")
    T.eq("where the cell is, for the price box", first.cellSpans[4].y, first.cellBoxes[4].points[1][5])
    T.eq("gold and lines from under the name", first.gold.points[1][5] .. " " .. first.columnLines[1].points[1][5] .. " "
        .. first.columnLines[5].points[1][5], "-18 -18 -18")
    T.eq("... to the row's end", first.gold.points[2][5] .. " " .. first.columnLines[5].points[2][5], "0 0")

    -- each row for itself, and longer names on two lines of their own
    T.eq("a row without a line under a value", second.nameAbove and second.height, 18 + 22)
    local long = "Enchanted Heavy Scorpid Scale of the Long Name and of a Second One, Longer Still"
    list:Render({ row(long, "buy 6820", "guild bank 150 ...") })
    T.eq("two lines", first.height .. " " .. middle(first, first.text), 30 + 34 .. " 15")
    T.eq("... the cells under both", first.columnLines[1].points[1][5] .. " " .. middle(first, first.cellBoxes[4]), "-30 47")

    -- the titles go the same way; the same frame with room is as it always was
    list:Render({ { kind = "cols", layout = "total", header = true, text = "Material", cols = { "Need", "Have", "To do", "Price", "Max" } },
        row("Thick Leather", "buy 6820", "guild bank 150 ...") })
    T.eq("the titles", list.rows[1].nameAbove, true)
    list:SetWidth(516)
    list:Render({ row("Thick Leather", "buy 6820", "guild bank 150 ...") })
    T.check("beside its figures again", first == list.rows[1] and first.nameAbove == nil and first.height == 34)
    T.eq("... in the row's middle", first.text.points[1][3] .. first.text.points[1][5] .. " " .. first.icon.points[1][3]
        .. first.icon.points[1][5] .. " " .. first.text.points[2][3] .. first.text.points[2][5], "LEFT0 LEFT0 RIGHT0")
    T.eq("... the cells", middle(first, first.cellBoxes[4]) .. " " .. first.gold.points[1][5] .. " "
        .. first.columnLines[1].points[1][5] .. " " .. first.cellSpans[3].y, "17 0 0 0")

    -- the other tables of materials the same, a story never
    list:SetWidth(240)
    local small = { "6820", BIG, BIG }
    list:Render({ { kind = "cols", layout = "item", text = "Enchanted", cols = small },
        { kind = "cols", layout = "order", text = "Enchanted", cols = small },
        { kind = "cols", layout = "story", text = "Enchanted", cols = small } })
    T.check("an item's, a recipe's", list.rows[1].nameAbove and list.rows[2].nameAbove and list.rows[1].height == 40)
    T.check("not a story's", list.rows[3].nameAbove == nil)
end)

T.section("lines one pixel wide at every scale", function()
    local _, W = loadRows()
    local region = CreateFrame("Frame", nil, UIParent)
    W.SetColumnLine(region, 1, 50)
    T.eq("without the client's help: one unit", region.columnLines[1].width, 1)
    local asked = {}
    _G.PixelUtil = { SetWidth = function(line, width, least)
        asked[#asked + 1] = width .. "/" .. least
        line:SetWidth(0.83)
    end }
    W.SetColumnLine(region, 1, 60)
    _G.PixelUtil = nil
    T.eq("one pixel, asked at every drawing", table.concat(asked, " ") .. " " .. region.columnLines[1].width, "1/1 0.83")
end)

-- The money columns are as wide as what the render puts in them.
T.section("fitted columns", function()
    local ui, W, list = loadRows()
    local BIG = "8888g 88s 88c"
    local function entry(a, b, c, more)
        local desc = { kind = "entry", text = "Wild Leather Leggings", cells = { { text = a }, { text = b }, { text = c } } }
        for k, v in pairs(more or {}) do desc[k] = v end
        return desc
    end
    local function widths(name) return table.concat(list.columnWidths[name] or {}, ",") end
    local function room(row) return 416 - left(row.text) - (-row.cells[1].points[1][4] + row.cells[1].width) end
    local function uncut(label)
        for r, row in ipairs(list.rows) do
            for i = 1, 3 do
                T.check(label .. ": row " .. r .. " cell " .. i .. " whole", whole(row.cells[i]), row.cells[i].width)
            end
        end
    end

    local normal = { entry("73s 50c", "1g 15s 85c", "42s 35c"), entry("73s 50c", "1g 15s 85c", "42s 35c", { icon = "i" }) }
    list:Render(normal)
    T.eq("fit: the figures and their air", widths("entry"), "67,91,67")
    T.check("fit: room for the name", room(list.rows[1]) >= 180, room(list.rows[1]))
    T.check("fit: with an icon too", room(list.rows[2]) >= 164, room(list.rows[2]))
    T.check("fit: the name is whole", whole(list.rows[1].text) and whole(list.rows[2].text))
    T.check("fit: no order columns", list.columnWidths.order == nil)
    uncut("fit")

    list:Render({ normal[1], entry("1c", BIG, "") })
    T.eq("fit: one long figure widens its column for all rows", widths("entry"), "67,109,67")
    T.eq("fit: in the first row too", list.rows[1].cells[2].width, 109)
    uncut("fit, long")
    list:Render(normal)
    T.eq("fit: and narrows again", widths("entry"), "67,91,67")

    -- Four figures, as many as the titles' floors are.
    local before = list.width
    list:SetWidth(516)   -- the window at its default width
    list:SetColumnFloor("entry", { 50, 50, 50, 50 })
    local four = entry("73s 50c", "1g 44s 50c", "1g 3s 50c")
    four.cells[4], four.icon = { text = "42s 35c" }, "i"
    list:Render({ four })
    local row = list.rows[1]
    T.check("fit: a fourth figure", widths("entry"):find("^67,91,%d+,67$") ~= nil and row.cells[4].shown
        and row.cells[4].text:find("42", 1, true) ~= nil, widths("entry"))
    T.check("fit: beside four the name is whole at the default width", whole(row.text) and not row.text.wordWrap)
    list:SetColumnFloor("entry", { 50, 50, 50 })
    list:Render(normal)
    T.check("fit: back to three, the fourth is gone", widths("entry") == "67,91,67" and not list.rows[1].cells[4].shown)
    list:SetWidth(before)
    list.floors.entry = nil
    list:Render(normal)

    list:Render({ entry("1c", "", "2c") })
    T.eq("fit: the default floors", widths("entry"), "56,56,56")
    list:SetColumnFloor("entry", { 70, 40, 90 })
    list:Render({ entry("1c", "", "1g 15s 85c") })
    T.eq("fit: floors given, an empty column keeps its own", widths("entry"), "70,40,91")
    list:Render({ entry(BIG, "", "") })
    T.eq("fit: a figure over its floor", widths("entry"), "109,40,90")

    -- The columns win over the name.
    list:SetWidth(300)
    list:Render({ entry(BIG, BIG, BIG) })
    uncut("narrow")
    T.check("narrow: the name is whole, above them", list.rows[1].nameAbove == true and whole(list.rows[1].text))
    list:SetWidth(416)

    -- The reagent table of an order.
    local HUGE = "999g 99s 99c"
    local function reagent(cols, more)
        local desc = { kind = "cols", layout = "order", text = "Hide", cols = cols }
        for k, v in pairs(more or {}) do desc[k] = v end
        return desc
    end
    list:Render({ reagent({ "1", "5", "1c", "2c" }) })
    T.eq("order fit: the default floors", widths("order"), "36,56,60,60")
    list:Render({
        reagent({ "0", "make 9999", HUGE, HUGE }),
        reagent({ "1", "5", "1c", "2c" }, { indent = 2, colSubs = { [1] = "in the bank" } }),
    })
    -- (the line under Have: 11 letters, 66, and 6)
    T.eq("order fit: a number to make, line under a value, amounts", widths("order"), "79,67,103,103")
    local top, under = list.rows[1], list.rows[2]
    T.check("order fit: the number to make whole", whole(top.cols[2]))
    for _, row in ipairs(list.rows) do
        T.check("order fit: prices whole", whole(row.cols[3]) and whole(row.cols[4]))
    end
    for i = 1, 4 do
        T.check("order fit: column " .. i .. " the same in an indented row",
            top.cellSpans[i].width == under.cellSpans[i].width and top.cellSpans[i].right == under.cellSpans[i].right)
    end
    list:SetColumnFloor("order", { 40, 90, 50, 50 })
    list:Render({ reagent({ "1", "5", "", "2c" }) })
    T.eq("order fit: floors given", widths("order"), "40,90,50,50")

    list:Render({ { kind = "cols", text = "Wool", cols = { "1", "2", "3", "4c" }, mark = "vendor" } })
    T.check("fit: other layouts untouched", list.columnWidths.order == nil and list.columnWidths.entry == nil
        and list.rows[1].cellSpans[4].width == 84 and list.rows[1].cellSpans[1].width == 36)

    -- Held where it was scrolled to, when fewer rows would pull it down.
    local many = {}
    for i = 1, 10 do many[i] = reagent({ "1", "5", "1c", "2c" }) end
    list:Render(many)
    list:SetHeight(100)
    list.frame:SetVerticalScroll(128)
    for i = 10, 8, -1 do many[i] = nil end
    list:Render(many)
    list:SetHeight(100)
    T.eq("hold: fixture, 62 are left to scroll", list.frame:GetVerticalScrollRange(), 62)
    list:HoldScroll(128)
    T.eq("hold: as it was, with room for it", list.frame:GetVerticalScroll() .. " " .. list.frame:GetVerticalScrollRange(), "128 128")
    T.eq("hold: the bar knows", list.frame.ScrollBar.max, 128)
    list:Render(many)
    list:HoldScroll(30)
    T.eq("hold: no room added where there is enough", list.frame:GetVerticalScroll() .. " " .. list.content.height, "30 162")
    list:Render({ many[1] })
    list.frame:SetVerticalScroll(0)
    list:HoldScroll(30)
    T.eq("hold: nothing where all rows fit", list.frame:GetVerticalScroll() .. " " .. list.content.height, "0 30")

    -- A cut name of a row with an item is the item's tooltip alone.
    local long = "A Very Long Recipe Name That Cannot Possibly Fit In The Row At All"
    for _, desc in ipairs({
        entry(BIG, BIG, BIG, { text = long, itemId = 8170 }),
        { kind = "picked", text = long, itemId = 8170 },
        reagent({ "1", "5", HUGE, HUGE }, { text = long, itemId = 8170 }),
    }) do
        list:Render({ desc })
        ui.fire(list.rows[1], "OnEnter")
        T.check(desc.kind .. " with an item: no second name",
            ui.tooltip.itemId == 8170 and ui.tooltip:Text() == "Shift-click to link", ui.tooltip:Text())
    end
end)

T.section("a picked row with new max prices to take", function()
    local ui, _, list = loadRows()
    local pressed, folded = 0, 0
    local function desc(update)
        return { kind = "picked", text = "Vest", itemId = 8211, info = "Each: cost 73s", sub = "recipe changed",
            toggle = "open", onClick = function() folded = folded + 1 end, update = update,
            action = { text = "Remove", onClick = function() end } }
    end
    list:Render({ desc() })
    local row = list.rows[1]
    local height = row.height
    T.check("without: nothing made for it", not row.update)
    list:Render({ desc({ text = "Update max prices", tooltip = { { text = "Why." } },
        onClick = function() pressed = pressed + 1 end }) })
    local button = row.update
    T.check("a text button of its own, Remove untouched", button.shown and button.label.text == "Update max prices"
        and row.action.shown and row.action.label.text == "Remove")
    T.check("the last line, at the left of the others", -button.points[1][5] >= -row.sub.points[1][5] + row.sub:GetStringHeight()
        and button.points[1][4] == row.sub.points[1][4], button.points[1][5])
    T.check("the row grows by it", row.height >= height + button:GetHeight() and row.height <= height + button:GetHeight() + 6, row.height)
    ui.fire(button, "OnEnter")
    T.eq("its own hover", ui.tooltip:Text(), "Why.")
    ui.fire(button, "OnClick", "LeftButton")
    T.eq("a click is the button's, it folds nothing", pressed .. " " .. folded, "1 0")
    list:Render({ desc() })
    T.check("reused without: gone", not button.shown and row.height == height, row.height)
end)

T.section("column titles: natural widths", function()
    local _, W = loadRows()
    local titles = W.CreateColumnTitles(CreateFrame("Frame", nil, UIParent), function() end)
    titles:Set({
        { key = "name", text = "Recipe", sub = "per craft" },
        { key = "cost", text = "Cost", width = 10 },
        { key = "price", text = "Price", sub = "scan 21 Dec 23:50", width = 10 },
    })
    local natural = titles:NaturalWidths()
    -- (the wider of title and line under it, and 6)
    T.eq("natural: the line under a title", natural.name, 67)
    T.eq("natural: the title", natural.cost, 37)
    T.eq("natural: a long line under it", natural.price, 115)
    titles:Set({ { key = "name", text = "Reagent" } })
    local again = titles:NaturalWidths()
    T.check("natural: the columns set last only", again.name == 55 and again.cost == nil and again.price == nil)
end)

T.section("entry rows: a gold selection", function()
    local _, _, list = loadRows()
    local function render(extra)
        local desc = { kind = "entry", text = "Hat", cells = { { text = "1g" } } }
        for key, value in pairs(extra) do desc[key] = value end
        list:Render({ desc })
        return list.rows[1]
    end
    local function tint(row) return table.concat(row.selected.colorTexture, ",") end
    local row = render({ selected = true })
    T.check("usual: the light band, no bar", row.selected.shown and tint(row) == "1,1,1,0.09"
        and not (row.selectedBar and row.selectedBar.shown), tint(row))
    T.check("gold: the same row", render({ selected = true, selectedStyle = "gold" }) == row)
    T.eq("gold: its tint", tint(row), "1,0.82,0,0.16")
    local bar = row.selectedBar
    T.check("gold: a bar 2 wide", bar.shown and bar.width == 2 and table.concat(bar.colorTexture, ",") == "1,0.82,0,1")
    T.check("gold: at the left edge, the row high", bar.points[1][1] == "TOPLEFT" and bar.points[1][4] == 0
        and bar.points[2][1] == "BOTTOMLEFT" and bar.points[2][4] == 0)
    render({ selected = true })
    T.check("reused, the usual selection: its tint, no bar", tint(row) == "1,1,1,0.09" and row.selected.shown and not bar.shown, tint(row))
    render({ selected = true, selectedStyle = "gold" })
    render({ selectedStyle = "gold" })
    T.check("not selected: neither tint nor bar", not row.selected.shown and not bar.shown)
end)

T.section("line: the text after, and a wrapped line's room", function()
    local _, _, list = loadRows()
    local function render(desc)
        desc.kind = "line"
        list:Render({ desc })
        return list.rows[1]
    end
    local function look(row) return row.after.font .. " " .. table.concat({ row.after.color[1], row.after.color[2], row.after.color[3] }, ",") end
    local row = render({ text = "2g", after = "a sale", font = "GameFontNormalLarge", color = { 0.4, 1, 0.4 } })
    T.eq("after: the line's font and colour", look(row), "GameFontNormalLarge 0.4,1,0.4")
    render({ text = "2g", after = "a sale", font = "GameFontNormalLarge", color = { 0.4, 1, 0.4 },
        afterFont = "GameFontHighlightSmall", afterColor = { 0.78, 0.73, 0.63 } })
    T.eq("after: its own", look(row), "GameFontHighlightSmall 0.78,0.73,0.63")
    T.check("after: the text keeps the line's", row.text.font == "GameFontNormalLarge" and row.text.color[1] == 0.4)
    render({ text = "2g", after = "a sale", color = { 0.4, 1, 0.4 } })
    T.eq("after: reused without: the line's again", look(row), "GameFontHighlightSmall 0.4,1,0.4")

    row.text.stringHeight = 36
    render({ text = "long", wrap = true })
    T.eq("wrapped: 6 higher than its text", row.height, 42)
    render({ text = "long", wrap = true, pad = 2 })
    T.eq("wrapped: by the pad given", row.height, 38)
    render({ text = "long", wrap = true, pad = 0 })
    T.eq("wrapped: also none", row.height, 36)
    render({ text = "long", wrap = true })
    T.eq("wrapped: reused without: 6 again", row.height, 42)
end)

T.section("the room under the last row", function()
    local _, _, list = loadRows()
    local rows = { { kind = "line", text = "a" }, { kind = "line", text = "b" } }
    local function height()
        list:Render(rows)
        return list.content.height
    end
    T.eq("8 as it is", height(), 48)
    list:SetBottomRoom(2)
    T.eq("2: the content 6 lower", height(), 42)
    T.eq("kept for the next render", height(), 42)
    list:SetBottomRoom(0)
    T.eq("none", height(), 40)
    list:SetBottomRoom(nil)
    T.eq("nil: 8 again", height(), 48)
end)

T.section("a row of cells", function()
    local ui, W, list = loadRows()
    local SAND = { 0.78, 0.73, 0.63 }
    local LONG = "since 26 Dec (about 3 a week)"
    local function six(soldNote)
        return { kind = "cells", cells = {
            { number = "24", word = "Crafted" },
            { number = "22", word = "Listed", note = "as far as recorded" },
            { number = "6", word = "Listed now", note = "as far as recorded" },
            { number = "11", word = "Sold", note = soldNote or "since 26 Dec", tooltip = { { text = "2 mails did not say." }, { text = "5g" } } },
            { number = "|cffc7baa1about|r 13", word = "Came back" },
            { number = "-", numberColor = SAND, word = "Have now", note = "(bags only)" },
        } }
    end
    local function render(width, desc)
        list:SetWidth(width)
        list:Render({ desc })
        return list.rows[1]
    end
    -- The cells' edges as the lines between them and the row's end give them.
    local function widths(row, count)
        local out, from = {}, 0
        for i = 1, count do
            local to = i < count and row.cellLines[i].points[1][4] or row.width
            out[i], from = to - from, to
        end
        return out
    end
    -- Each text 6 inside its cell, centred in it, and (`bounded`) no wider than that when on one line.
    local function sound(row, count, bounded)
        local from = 0
        for i, width in ipairs(widths(row, count)) do
            local cell = row.cells[i]
            if width < 13 or (i < count and width ~= math.floor(width)) then return false, i .. " is " .. width end
            for _, key in ipairs({ "number", "word", "note" }) do
                local text = cell[key]
                if text.shown then
                    if text.points[1][4] ~= from + 6 or text.width ~= width - 12 or text.justifyH ~= "CENTER" then
                        return false, i .. " " .. key .. " at " .. text.points[1][4] .. ", " .. text.width .. " of " .. width
                    end
                    if (bounded or key ~= "note") and text:GetUnboundedStringWidth() > text.width then return false, i .. " " .. key end
                end
            end
            from = from + width
        end
        return from == row.width, from
    end

    ui.wrapped = true
    local row = render(560, six())
    T.eq("560: as wide as the list", row.width, 560)
    T.check("560: the cells fill the row, every text on one line in its cell", sound(row, 6, true))
    T.eq("560: 34 and a line of notes", row.height, 46)
    T.eq("fonts", row.cells[1].number.font .. " " .. row.cells[1].word.font .. " " .. row.cells[2].note.font,
        "GameFontHighlight GameFontNormalSmall GameFontHighlightSmall")
    T.eq("colours", table.concat(row.cells[1].number.color, ",") .. " " .. table.concat(row.cells[1].word.color, ",") .. " "
        .. table.concat(row.cells[2].note.color, ","), "1,1,1 1,0.82,0 0.78,0.73,0.63")
    T.eq("a number's own colour", table.concat(row.cells[6].number.color, ","), "0.78,0.73,0.63")
    T.eq("a number keeps the colours in it", row.cells[5].number.text, "|cffc7baa1about|r 13")
    T.eq("number, word and note from the top", row.cells[2].number.points[1][5] .. " " .. row.cells[2].word.points[1][5] .. " "
        .. row.cells[2].note.points[1][5], "-3 -19 -31")
    T.check("a line 1 wide between two, none after the last", #row.cellLines == 5 and row.cellLines[1].width == 1
        and table.concat(row.cellLines[1].colorTexture, ",") == "0.36,0.3,0.18,1")

    row = render(560, six(LONG))
    T.eq("560, a long note: one line higher", row.height, 58)
    T.check("560, a long note: still filled", sound(row, 6))
    T.check("560, a long note: only that cell gave way", widths(row, 6)[2] >= 120 and widths(row, 6)[3] >= 120
        and widths(row, 6)[4] < #LONG * 6 + 12, table.concat(widths(row, 6), " "))
    for _, i in ipairs({ 1, 5, 6 }) do
        for _, key in ipairs({ "number", "word", "note" }) do
            local text = row.cells[i][key]
            T.check("560, a long note: cell " .. i .. ", its " .. key .. " on one line",
                not text.shown or text:GetUnboundedStringWidth() <= text.width, text.width)
        end
    end

    row = render(408, six())
    T.check("408: higher than at 560", row.height > 46, row.height)
    T.check("408: filled, numbers and words whole", sound(row, 6))
    local at408 = widths(row, 6)
    T.check("408: the widest cut to one width", at408[2] == at408[3] and at408[2] == at408[4], table.concat(at408, " "))

    -- At 300 not even the numbers and words of six fit: the row is filled and nothing leaves its cell.
    row = render(300, six())
    local sum, least = 0, math.huge
    for i, width in ipairs(widths(row, 6)) do
        sum, least = sum + width, math.min(least, width)
        T.check("300: cell " .. i .. ": its texts inside it", row.cells[i].word.width == width - 12 and row.cells[i].word.wordWrap == false)
    end
    T.check("300: filled", sum == 300 and least >= 36, sum .. " " .. least)
    T.check("300: three cells: numbers and words whole", sound(render(300, { kind = "cells", cells = {
        { number = "2", word = "Crafted" }, { number = "1", word = "Listed", note = "as far as recorded" },
        { number = "1", word = "Sold", note = LONG } } }), 3))

    local same = { number = "2", word = "Sold", note = "today" }
    row = render(300, { kind = "cells", cells = { same, same, same } })
    T.eq("equal texts: equal cells", table.concat(widths(row, 3), " "), "100 100 100")
    row = render(302, { kind = "cells", cells = { same, same, same } })
    T.eq("the last takes the remainder", table.concat(widths(row, 3), " "), "100 100 102")

    row = render(560, six())
    local hover = row.cells[4].hover
    T.check("a tooltip: a mouse area over its cell", hover.shown and hover.mouse == true
        and hover.width == widths(row, 6)[4] and hover.points[1][4] == row.cellLines[3].points[1][4] and hover.height == row.height)
    T.check("without one: none", not (row.cells[1].hover and row.cells[1].hover.shown))
    ui.fire(hover, "OnEnter")
    T.eq("its lines, money as coins", ui.tooltip:Text(), "2 mails did not say.\n" .. W.Coins("5g"))
    T.check("beside it", ui.tooltip.shown and ui.tooltip.owner == hover and ui.tooltip.anchor == "ANCHOR_RIGHT")
    ui.fire(hover, "OnLeave")
    T.check("gone after", not ui.tooltip.shown)
    local window = CreateFrame("Frame", nil, UIParent)
    list:SetTooltipAnchor(window)
    ui.fire(hover, "OnEnter")
    T.check("beside the list's anchor", ui.tooltip.anchor == "ANCHOR_NONE" and ui.tooltip.points[2][2] == window)
    ui.fire(hover, "OnLeave")

    local before = row
    row = render(560, { kind = "cells", cells = { { number = "1", word = "a" }, { number = "1", word = "b" }, { number = "1", word = "c" },
        { number = "1", word = "d" }, { number = "7", word = "e" } } })
    T.check("reused: the same row", row == before)
    T.eq("reused: without notes 34 high", row.height, 34)
    T.check("reused: no note, no mouse area", not row.cells[2].note.shown and not row.cells[4].note.shown and not hover.shown)
    T.check("reused: no cell and no line too many", not row.cells[6].number.shown and not row.cells[6].word.shown
        and not row.cells[6].note.shown and row.cellLines[4].shown and not row.cellLines[5].shown)
    row = render(560, { kind = "cells", cells = { { number = "1", word = "a" }, { number = "1", word = "b" }, { number = "1", word = "c" },
        { number = "1", word = "d" }, { number = "7", word = "e" }, { number = "3", word = "f" } } })
    T.eq("reused: a number is white again", table.concat(row.cells[6].number.color, ","), "1,1,1")
    list:Render({ { kind = "cells", cells = {} }, { kind = "line", text = "x" } })
    T.check("no cells: nothing drawn, the next row under it", not list.rows[1].cells[1].number.shown and list.rows[2].points[1][5] == -34)
end)

T.finish()
