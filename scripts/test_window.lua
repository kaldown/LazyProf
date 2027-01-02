-- scripts/test_window.lua
--
-- The LazyProf window: built once, docked beside the profession window; its
-- header (status, More options, target box and slider, the cost), the Path
-- and Shopping tabs, the notice state, the closed state, combat hide and
-- restore, planning mode. Driven on both client families with the fake UI.
--
-- Run from the addon root:  lua5.1 scripts/test_window.lua

package.path = "./?.lua;" .. package.path
local W = require("scripts.lib.window")
local fakeui = require("scripts.lib.fakeui")
local T = require("scripts.lib.check").new()

-- How far below the window's top a header block (or the list) starts.
local function top(frame)
    return -(frame.points[1][5] or 0)
end

-- The header's blocks, top down.
local BLOCKS = { "optionsFrame", "planRow", "targetRow", "costBlock", "nextBlock", "listTitle" }

-- The names of the blocks shown, in order - when each starts where the one
-- above it ends and the list starts below the last. Otherwise what is wrong.
local function stacked(window)
    local names, y = {}, nil
    for _, name in ipairs(BLOCKS) do
        local block = window[name]
        if block.shown then
            if y and top(block) ~= y then
                return name .. " starts at " .. top(block) .. ", the block above ends at " .. y
            end
            y = top(block) + block.height
            names[#names + 1] = name
        end
    end
    if y and top(window.list.frame) < y then
        return "the list starts at " .. top(window.list.frame) .. ", the header ends at " .. y
    end
    return table.concat(names, ",")
end

-- A run's step on the Crafts tab, as "<count>x <recipe> | <amount>".
local function runRow(window, name)
    for _, row in ipairs(window.list.rows) do
        local d = row.desc
        if d.kind == "step" and d.stage and d.stage.recipe.name == name then
            return d.text .. " | " .. d.amount
        end
    end
end

-- The row of step n on the Crafts tab.
local function stepRow(window, n)
    for _, row in ipairs(window.list.rows) do
        local d = row.desc
        if d.kind == "step" and d.badge and d.badge.text == tostring(n) then return row end
    end
end

-- A click on step n's row: opens it, or closes it when it is open.
local function open(env, n)
    env.ui.fire(stepRow(env.window, n), "OnClick", "LeftButton")
end

-- The numbers of the steps shown open, joined with ",".
local function openSteps(env)
    local out = {}
    for _, row in ipairs(env.window.list.rows) do
        local d = row.desc
        if d.kind == "step" and d.open then out[#out + 1] = d.badge.text end
    end
    return table.concat(out, ",")
end

-- The button with this text on the list (W.findButton's frame).
local function button(window, text)
    return select(2, W.findButton(window, text))
end

local function count(list, value)
    local n = 0
    for _, v in ipairs(list) do
        if v == value then n = n + 1 end
    end
    return n
end

local function escapeCloses()
    for _, name in ipairs(UISpecialFrames) do
        if name == "LazyProfGuideWindow" then return true end
    end
    return false
end

-- The client's CloseSpecialWindows: every shown frame on its list is hidden.
local function closeSpecialWindows()
    for _, name in ipairs(UISpecialFrames) do
        local frame = _G[name]
        if frame and frame:IsShown() then frame:Hide() end
    end
end

-- One press of Escape: the client closes its own windows, then the listed ones. `late`: the
-- profession window's closing is only reported after both (the Classic clients' event).
local function pressEscape(env, late)
    local wasOpen = env.open
    env.open = false
    if wasOpen and not late then env.window:OnProfessionClosed() end
    closeSpecialWindows()
    if wasOpen and late then env.window:OnProfessionClosed() end
end

for _, family in ipairs({ "forever", "classic" }) do
    T.section(family .. " shell", function()
        local p = family .. ": "
        local env = W.load(family)
        local window, ui = env.window, env.ui

        T.check(p .. "no frame before the first path", window.frame == nil)
        window:Update(W.path())
        local frame = window.frame
        T.check(p .. "the window is built and shown", frame ~= nil and frame.shown)
        T.eq(p .. "it has a global name (tabs, layout tools)", frame.name, "LazyProfGuideWindow")
        local pt = frame.points[#frame.points]
        T.check(p .. "docked: TOPLEFT to the profession window's TOPRIGHT",
            pt[1] == "TOPLEFT" and pt[2] == env.anchor and pt[3] == "TOPRIGHT")
        T.eq(p .. "at the client's panel offset", pt[4], family == "forever" and 65 or 10)
        T.eq(p .. "default width", frame.width, 560)
        T.eq(p .. "beside a profession window lower than its minimum: as tall as the minimum", frame.height, 660)

        -- A row's tooltip sits beside the window, not on the row.
        local row = W.findRow(window, "Gloves")
        T.check(p .. "fixture: a row with a tooltip", row ~= nil)
        if row then
            ui.fire(row, "OnEnter")
            T.eq(p .. "a row's tooltip sits beside the window", ui.tooltip.anchor, "ANCHOR_NONE")
            ui.fire(row, "OnLeave")
        end
        T.check(p .. "resizable and clamped to the screen", frame.resizable == true)
        T.eq(p .. "it cannot be made narrower than 460 or lower than 660",
            frame.resizeBounds[1] .. "x" .. frame.resizeBounds[2], "460x660")

        if family == "forever" then
            T.eq(p .. "native frame art", frame.NineSlice and frame.NineSlice.layout, "ButtonFrameTemplateNoPortrait")
            T.check(p .. "controls sit above the border art", window.body.level > frame.NineSlice.level)
            T.check(p .. "no backdrop", frame.backdrop == nil)
        else
            T.check(p .. "tooltip-style backdrop", frame.backdrop ~= nil)
        end

        -- Header: status, the options switch, the target, the cost
        T.eq(p .. "title", frame.title.text, "LazyProf - Tailoring")
        T.eq(p .. "status line", window.status.text, "Skill 143 / 300")
        T.eq(p .. "status line: in the strong font", window.status.font, "GameFontHighlight")
        T.eq(p .. "the options switch", window.moreBtn.text, "More options")
        T.eq(p .. "the options switch: a full-size button", window.moreBtn.height, 22)
        T.eq(p .. "the options switch: in the normal font", window.moreBtn.normalFont, "GameFontNormal")
        T.eq(p .. "the options switch: as wide as its label needs", window.moreBtn.width, #"More options" * 6 + 24)
        T.check(p .. "the options strip is closed", not window.optionsFrame.shown)
        T.eq(p .. "target label", window.targetLabel.text, "Level to")
        T.eq(p .. "target label: in the title font", window.targetLabel.font, "GameFontNormal")
        T.eq(p .. "target box shows the target", window.targetInput.frame.text, "300")
        -- "Level to" on one row: the label, the box, the low end, the
        -- slider, the high end, each placed after the one before.
        local function after(region) return region.points[1] and region.points[1][2] end
        T.eq(p .. "level row: one row", window.targetRow.height, 34)
        T.check(p .. "level row: label, box, low end, slider, high end",
            after(window.targetLabel) == window.targetRow and after(window.targetInput.frame) == window.targetLabel
            and after(window.sliderMin) == window.targetInput.frame and after(window.slider.frame) == window.sliderMin
            and window.slider.frame.points[2][2] == window.sliderMax and after(window.sliderMax) == window.targetRow)
        T.check(p .. "level row: the ends sit beside the track, not under it",
            window.sliderMin.points[1][1] == "LEFT" and window.sliderMax.points[1][1] == "RIGHT"
            and window.slider.frame.points[1][3] == "RIGHT" and window.slider.frame.points[2][3] == "LEFT")
        local centred = true
        for _, region in ipairs({ window.targetLabel, window.targetInput.frame, window.sliderMin, window.slider.frame, window.sliderMax }) do
            for _, pt in ipairs(region.points) do
                if pt[5] ~= 0 then centred = false end
            end
        end
        T.check(p .. "level row: all on its centre line", centred)
        local slider = window.slider.frame
        T.eq(p .. "a slider", slider.ftype, "Slider")
        if family == "forever" then
            T.eq(p .. "the client's plain slider", slider.template, "MinimalSliderTemplate")
        else
            T.check(p .. "a plain slider frame", slider.template == nil)
        end
        T.eq(p .. "slider: from the real skill to the last cap", slider.min .. "-" .. slider.max, "143-300")
        T.eq(p .. "slider: at the target", slider.value, 300)
        T.eq(p .. "slider: end labels", window.sliderMin.text .. " " .. window.sliderMax.text, "143 300")
        local cost = W.costTexts(window)
        T.eq(p .. "cost: what is spent", cost[1], "You spend | 0c | excluding gaps")
        T.eq(p .. "cost: nothing else", #cost, 1)
        T.eq(p .. "cost: its title", window.costBlock.title.text .. " | " .. window.costBlock.right.text, "What it costs | to reach 300")
        T.check(p .. "cost: its title has the list title's look", window.costBlock.title.font == window.listTitle.title.font
            and window.costBlock.right.font == window.listTitle.right.font and window.costBlock.rule ~= nil
            and window.costBlock.right.color[1] == window.listTitle.right.color[1])
        T.eq(p .. "the header's blocks", stacked(window), "targetRow,costBlock,nextBlock,listTitle")
        T.eq(p .. "the line is shown on Crafts", env.window.nextBlock.shown, true)
        T.eq(p .. "the line: the run is ready", env.window.nextBlock.text.text, "Ready: craft 19x Gloves.")
        T.eq(p .. "the line: framed in green", env.window.nextBlock.box.style, "ready")
        T.check(p .. "the line: ready has no button", not env.window.nextBlock.button.shown)
        -- A line with a button: the text wraps before it and the block grows with the text.
        do
            local block = window.nextBlock
            window:FillNext({ kind = "shop", button = true, text = "Before you craft: buy 2 reagents and 1 recipe." })
            block.text.stringHeight = 36
            local h = window:LayoutNext(window.frame:GetWidth())
            T.check(p .. "the line: the button is shown, amber frame", block.button.shown and block.box.style == "learn")
            T.eq(p .. "the line: the text ends before the button", block.text.width,
                window.frame:GetWidth() - 24 - 16 - block.button:GetWidth() - 8)
            T.eq(p .. "the line: as tall as three lines of text need", h, 4 + 36 + 12 + 2)
            window:FillNext(nil)
            T.check(p .. "the line: no step clears the text and the button", block.text.text == "" and not block.button.shown)
            window:Render()
        end
        ui.fire(env.window.nextBlock.button, "OnClick")
        T.eq(p .. "its button selects Shopping", env.window.tab, "shopping")
        T.eq(p .. "and the line is not on Shopping", env.window.nextBlock.shown, false)
        ui.fire(window.tabs.buttons[1], "OnClick")
        T.eq(p .. "back on Crafts: the line is back", env.window.nextBlock.shown, true)

        -- The tabs; the path list first
        T.eq(p .. "four tabs", #window.TABS, 4)
        T.eq(p .. "a tab button per tab", #window.tabs.buttons, 4)
        -- Classic: two buttons shown, the others hidden, the two with the
        -- anchors the tab widget gave them. WoW Forever: the Profit tab too,
        -- always (below the cap after Shopping), and History last.
        local tb = window.tabs.buttons
        if family == "forever" then
            T.check(p .. "Crafts, Shopping, Profit and History shown", tb[1].shown and tb[2].shown and tb[3].shown
                and tb[4].shown)
        else
            T.check(p .. "Crafts and Shopping shown, Profit and History hidden", tb[1].shown and tb[2].shown
                and not tb[3].shown and not tb[4].shown)
        end
        local a1 = tb[1].points
        T.check(p .. "Crafts anchored to the window as before", #a1 == 1 and a1[1][1] == "TOPLEFT"
            and a1[1][2] == window.frame and a1[1][3] == "BOTTOMLEFT" and a1[1][4] == 11 and a1[1][5] == 2)
        local a2 = tb[2].points
        if family == "forever" then
            T.check(p .. "Shopping after Crafts, Profit after Shopping, then History", #a2 == 1 and a2[1][2] == tb[1]
                and tb[3].points[1][2] == tb[2] and tb[4].points[1][2] == tb[3])
        else
            T.check(p .. "Shopping after Crafts as before", #a2 == 1 and a2[1][1] == "LEFT" and a2[1][2] == tb[1]
                and a2[1][3] == "RIGHT" and a2[1][4] == -16 and a2[1][5] == 0)
        end
        T.eq(p .. "their labels", window.tabs.buttons[1].text .. "," .. window.tabs.buttons[2].text, "Crafts,Shopping")
        T.eq(p .. "opens on the Crafts tab (its key is still path)", window.tab, "path")
        local rows = W.rowTexts(window)
        T.eq(p .. "list title", env.window.listTitle.title.text .. " | " .. env.window.listTitle.right.text, "Your plan | 2 recipes, 59 crafts")
        T.check(p .. "list title: shown, with its rule", window.listTitle.shown and window.listTitle.rule ~= nil)
        T.eq(p .. "list title: the right text in grey", window.listTitle.right.color[1], 0.7)
        T.eq(p .. "the list sits in a box", env.window.listBox.style, "well")
        local box, listPoints = window.listBox.points, window.list.frame.points
        T.check(p .. "the box reaches 4 beyond the list", box[1][1] == "TOPLEFT" and box[1][2] == window.list.frame
            and box[1][4] == -4 and box[1][5] == 4 and box[2][1] == "BOTTOMRIGHT" and box[2][4] == 4 and box[2][5] == -4)
        T.check(p .. "the box under the list", window.listBox.level < window.list.frame.level)
        T.eq(p .. "frames on the list", #env.window.list.cards >= 2, true)
        T.eq(p .. "crafts: the run the player is on, numbered", rows[1], "1 | 19x Gloves | 19s")
        T.eq(p .. "crafts: closed, with what it uses", rows[2], "19 MatGloves [buy 19]")
        T.eq(p .. "crafts: the next run", rows[3], "2 | 40x Shirt | 80s")
        T.eq(p .. "crafts: the gap", rows[5], "No recipe for 200-300: train elsewhere or missing data")
        T.eq(p .. "crafts: the hint", rows[6], "Details shows a step's costs and its other recipes.")
        T.eq(p .. "crafts: nothing more", #rows, 6)
        T.eq(p .. "crafts: the step's number on the rail", window.list.cards[1].badge.text.text, "1")
        T.eq(p .. "crafts: the step the player is on in its gold frame", window.list.cards[1].frame.style, "current")
        T.eq(p .. "crafts: a step's frame holds its rows", window.list.cards[1].first .. "-" .. window.list.cards[1].last, "1-2")
        -- One step open at a time.
        open(env, 1); open(env, 2)
        T.eq(p .. "opening the second closes the first", openSteps(env), "2")
        -- Recipe details from the action row
        ui.fire(button(window, "Recipe details"), "OnClick", "LeftButton")
        T.eq(p .. "Recipe details opens the panel", env.details.recipe, W.SHIRT)
        open(env, 2)
        T.eq(p .. "a click on the open step closes it", openSteps(env), "")
        T.check(p .. "no search box without More options", not window.searchBox.frame:IsVisible())
        ui.fire(window.tabs.buttons[2], "OnClick")
        T.eq(p .. "a tab click switches", window.tab, "shopping")
        T.eq(p .. "shopping: the list", table.concat(W.rowTexts(window), " / "), "Buy | nothing to buy / No reagents needed in this path.")
        T.check(p .. "no hide-owned box without More options", not window.hideOwnedBox.frame:IsVisible())
        ui.fire(window.tabs.buttons[1], "OnClick")
        T.eq(p .. "and back", window.tab, "path")

        -- The list ends above the resize grip in the bottom right corner, so
        -- the grip does not sit on the list's scroll-down button.
        local grip = window.resizeGrip
        local listBottom = window.list.frame.points[2]
        T.check(p .. "the grip is in the bottom right corner", grip.points[1][1] == "BOTTOMRIGHT" and grip.points[1][2] == 0
            and grip.points[1][3] == 0)
        T.check(p .. "the list is anchored to the bottom", listBottom[1] == "BOTTOMRIGHT")
        T.check(p .. "the list ends above the grip", listBottom[5] >= grip.height, tostring(listBottom[5]) .. " under " .. tostring(grip.height))
        T.check(p .. "the grip is no smaller than its icon", grip.height >= grip.icon.height and grip.width >= grip.icon.width)

        -- What the window no longer has
        T.check(p .. "no footer", window.footer1 == nil and window.footer2 == nil)
        T.check(p .. "no step navigation", window.nav == nil and window.prevBtn == nil and window.nextBtn == nil)
        T.check(p .. "no range dropdown", window.rangeDropdown == nil and window.rangeLabel == nil
            and ui.count(function(f) return f.name ~= nil and f.name:find("Range", 1, true) ~= nil end) == 0)
        T.check(p .. "no path bar", window.bar == nil)
        T.check(p .. "no total strip under the shopping list", window.shopStrip == nil and window.shopTotal == nil)

        -- The same on both families: moving the slider's handle plans
        -- nothing, letting it go plans once; the switch opens the strip.
        ui.fire(slider, "OnMouseDown", "LeftButton")
        ui.slide(slider, 200)
        T.eq(p .. "drag: the box follows", window.targetInput.frame.text, "200")
        T.eq(p .. "drag: nothing planned", #env.recalcs, 0)
        ui.fire(slider, "OnMouseUp", "LeftButton")
        T.eq(p .. "release: planned once", #env.recalcs, 1)
        T.eq(p .. "release: with the new target", env.targetArgs[2], 200)
        ui.fire(window.moreBtn, "OnClick")
        T.check(p .. "More options opens the strip", window.optionsFrame.shown and window.moreBtn.text == "Fewer options")
        local selling = family == "forever" and window.sellingDropdown.button.overrideText or window.sellingDropdown.frame.ddText
        T.eq(p .. "selling shows the setting", selling, "Vendor")
        T.eq(p .. "no strategy group", env.window.strategyGroup, nil)
        T.eq(p .. "no Cheapest / Fastest button", ui.count(function(f)
            return f.text == "Fastest" or f.text == "Cheapest" end), 0)
        T.eq(p .. "settings: no strategy select", env.addon.options and env.addon.options.args.general.args.strategy, nil)
        T.eq(p .. "settings: no strategy warning", env.addon.options and env.addon.options.args.general.args.strategyWarning, nil)
        ui.fire(window.moreBtn, "OnClick")
        T.check(p .. "and closes it again", not window.optionsFrame.shown)

        -- A second update builds nothing new.
        window:Update(W.path())
        local made = #ui.frames
        window:Update(W.path())
        T.eq(p .. "a second update reuses every frame", #ui.frames, made)
    end)
end

-- The screenshots' account (2026-11-30, Leatherworking 282): spend 65g 49s
-- 63c, of it recipes 4g 20s 15c; 32g 34s 26c back from a vendor; the stock
-- saves 1g 2s 16c (env.stockSaves).
local function screenshotsAccount()
    return { missing = { rows = {}, recipeRows = {}, buyTotal = 612948, recipeCosts = 42015 },
        reagents = 612948, recipes = 42015, spend = 654963, sale = 323426, net = 331537 }
end

-- A size saved the way PanelShell:SaveSize saves it: the frame dragged to
-- that size, then saved.
local function saveGuideSize(env, width, height)
    local frame = env.window.frame
    local w, h = frame.width, frame.height
    frame.width, frame.height = width, height
    env.shell:SaveSize(frame)
    frame.width, frame.height = w, h
end

-- The window as the next session finds it: sized afresh from what is saved.
local function reopen(env)
    env.window.sized = nil
    env.window:Update(env.window.path)
end

-- A { label, amount } note whose amount went on a line of its own, under
-- its label.
local function noteAmountBelowLabel(note)
    return note.amount.shown ~= false and top(note.amount) > top(note.label),
        "label at " .. top(note.label) .. ", amount at " .. top(note.amount)
end

-- Every amount shown in the boxes (each box's own and its notes') is at
-- least as wide as its text, and stays inside its box (8 in from each side).
local function noRegionNarrowerThanItsText(boxes)
    for i, box in ipairs(boxes) do
        if box.frame.shown then
            local regions = { box.amount }
            for _, note in ipairs(box.notes) do
                if note.amount.shown ~= false and (note.amount.text or "") ~= "" then
                    regions[#regions + 1] = note.amount
                end
            end
            for _, region in ipairs(regions) do
                local text = W.plain(region.text)
                if (region.width or 0) < region:GetStringWidth() then
                    return false, "box " .. i .. ": " .. text .. " is " .. region:GetStringWidth() .. " wide in " .. tostring(region.width)
                end
                if region.width > box.frame.width - 16 then
                    return false, "box " .. i .. ": " .. text .. " is wider than the box's inside"
                end
            end
        end
    end
    return true
end

-- The cost as one sum in three boxes, on both families.
for _, family in ipairs({ "forever", "classic" }) do
    T.section(family .. " cost boxes", function()
        local p = family .. ": "
        local env = W.load(family)
        env.account = screenshotsAccount()
        env.stockSaves = 10216
        env.window:Update(W.path({ sale = { mode = "vendor", values = {}, sources = {} }, complete = true, gaps = {} }))
        T.eq(p .. "boxes drawn", table.concat(W.costTexts(env.window), "\n"),
            "You spend | 65g 49s 63c | reagents 61g 29s 48c | recipes 4g 20s 15c\n" ..
            "Back from selling | 32g 34s 26c | crafts sold to a vendor\n" ..
            "Net cost | 33g 15s 37c | your own stock saves 1g 2s 16c")
        T.eq(p .. "the result's box is the gold one", env.window.costBoxes[3].frame.style, "current")
        T.eq(p .. "the result in the large font", env.window.costBoxes[3].amount.font, "GameFontNormalLarge")
        T.eq(p .. "default width", env.window.frame.width, 560)
        -- a size saved by an older build is raised (write it in the shape PanelShell:SaveSize writes)
        saveGuideSize(env, 426, 781)
        reopen(env)
        T.eq(p .. "a saved 426 becomes 460", env.window.frame.width, 460)
        T.eq(p .. "its height is kept", env.window.frame.height, 781)
        T.eq(p .. "what is saved is left as it is", env.addon.db.profile.panelSizes.guide.width, 426)
        -- a height saved under today's minimum is raised the same way
        saveGuideSize(env, 426, 540)
        reopen(env)
        T.eq(p .. "a saved 426 x 540 becomes 460 x 660", env.window.frame.width .. "x" .. env.window.frame.height, "460x660")
        T.eq(p .. "what is saved is left as it is, height too", env.addon.db.profile.panelSizes.guide.width .. "x"
            .. env.addon.db.profile.panelSizes.guide.height, "426x540")
        saveGuideSize(env, 426, 781)
        reopen(env)
        -- Amounts with four gold digits at the minimum width: a note's amount
        -- that does not fit beside its label goes on a line of its own, the
        -- net amount falls back to the strong font, and no amount is cut.
        env.account.spend, env.account.reagents, env.account.recipes, env.account.sale = 12345678, 12303663, 42015, 3234260
        env.window:Render()
        T.check(p .. "a note that does not fit puts its amount on its own line", noteAmountBelowLabel(env.window.costBoxes[1].notes[1]))
        T.eq(p .. "the net amount falls back to the strong font", env.window.costBoxes[3].amount.font, "GameFontHighlight")
        T.check(p .. "no amount is narrower than its text", noRegionNarrowerThanItsText(env.window.costBoxes))
        -- The note's amount goes right-aligned on its own line.
        local note = env.window.costBoxes[1].notes[1]
        T.eq(p .. "the amount on its own line: right-aligned", note.amount.points[1][1] .. " " .. note.amount.points[1][4], "TOPRIGHT -8")
    end)
end

-- The smallest window with every block of the header shown - planning, a
-- profession the character has (so "Plan from skill 1" shows), More options,
-- the Crafts tab (the line before the list, the search row), the cost as
-- three boxes with a footnote - still leaves the list room for two closed
-- steps and the gap between them (about 80 each, 8 apart).
local LIST_ROOM_LEAST = 170
for _, family in ipairs({ "forever", "classic" }) do
    T.section(family .. " smallest window", function()
        local p = family .. ": smallest: "
        local env = W.load(family)
        local window = env.window
        env.account = screenshotsAccount()
        env.stockSaves = 10216
        env.addon.db.profile.showAdvanced = true
        env.addon.db.profile.useMargin = true
        env.planPath = function(key)
            return W.path({ planning = true, professionKey = key, profession = "Tailoring",
                sale = { mode = "vendor", values = {}, sources = {} } })
        end
        window:OpenPlanning("tailoring")
        window:SelectTab("path")
        local frame = window.frame
        frame.width, frame.height = frame.resizeBounds[1], frame.resizeBounds[2]
        window:Layout()
        T.eq(p .. "fixture: every block of the header", stacked(window),
            "optionsFrame,planRow,targetRow,costBlock,nextBlock,listTitle")
        T.check(p .. "fixture: the what-if row", window.fromOneBox.frame:IsVisible())
        T.check(p .. "fixture: the search row", window.searchBox.frame:IsVisible())
        T.eq(p .. "fixture: three boxes", #window.cost.boxes, 3)
        T.check(p .. "fixture: and a footnote", #window.cost.footnotes >= 1)
        -- From the anchors Layout() sets: the list's top under the header,
        -- its bottom above the window's bottom edge.
        local list = window.list.frame
        local room = frame.height - top(list) - list.points[2][5]
        T.check(p .. "the list has room for two closed steps", room >= LIST_ROOM_LEAST, room)
        -- Planning opens taller than the smallest window.
        window.sized = nil
        window:ApplySize()
        T.check(p .. "planning opens taller than the smallest", frame.height > frame.resizeBounds[2], frame.height)
    end)
end

-- The cost block in detail: the title, three boxes sharing a row as one
-- sum, the footnotes under them, and what long texts do to it.
T.section("cost block", function()
    local env = W.load("forever")
    local window = env.window
    env.account = { missing = { rows = {}, recipeRows = {}, buyTotal = 131000, recipeCosts = 12000 },
        reagents = 131000, recipes = 12000, spend = 143000, sale = 19000, net = 124000 }
    env.stockSaves = 31500
    local sale = { mode = "vendor", values = {}, sources = {} }
    window:Update(W.path({ sale = sale, complete = true, gaps = {} }))
    window.frame:SetSize(460, 660)   -- at its narrowest
    window:Layout()
    local lines = W.costTexts(window)
    T.eq("spend, with its two parts", lines[1], "You spend | 14g 30s | reagents 13g 10s | recipes 1g 20s")
    T.eq("what comes back, without a minus", lines[2], "Back from selling | 1g 90s | crafts sold to a vendor")
    T.eq("the net, with what the stock saves", lines[3], "Net cost | 12g 40s | your own stock saves 3g 15s")
    T.eq("three boxes, no footnote", #lines, 3)
    local boxes = window.costBoxes
    -- The amounts are the receipt's (Views.CostBoxes only reshapes its lines).
    local receipt = env.addon.GuideViews.Receipt(window.view)
    T.eq("the amounts are the receipt's", W.plain(boxes[1].amount.text) .. " " .. W.plain(boxes[2].amount.text) .. " "
        .. W.plain(boxes[3].amount.text), receipt[1].amount .. " " .. receipt[2].amount:sub(2) .. " " .. receipt[3].amount)
    T.check("amounts carry coin icons", boxes[1].amount.text:find("UI-GoldIcon", 1, true) ~= nil
        and boxes[2].amount.text:find("UI-SilverIcon", 1, true) ~= nil)
    T.check("so do the notes", boxes[1].notes[1].amount.text:find("UI-GoldIcon", 1, true) ~= nil
        and boxes[3].notes[1].amount.text:find("UI-GoldIcon", 1, true) ~= nil)
    T.check("what the stock saves: an amount of its own, kept whole", boxes[3].notes[1].amount.shown ~= false
        and boxes[3].notes[1].amount.wordWrap == false and W.plain(boxes[3].notes[1].label.text) == "your own stock saves")
    T.eq("the title over them", window.costBlock.title.text, "What it costs")
    T.eq("in the title font", window.costBlock.title.font, "GameFontNormal")

    -- The result is the strong box (gold frame); captions grey, the
    -- result's gold; amounts in the strong font, the result's in the large one.
    local function rgb(region) return table.concat(region.color, ",", 1, 3) end
    T.eq("styles", boxes[1].frame.style .. "," .. boxes[2].frame.style .. "," .. boxes[3].frame.style, "plain,plain,current")
    T.eq("captions in the body font", boxes[1].caption.font, "GameFontHighlightSmall")
    T.eq("a caption in grey", rgb(boxes[1].caption), "0.7,0.7,0.7")
    T.eq("the result's caption in gold", rgb(boxes[3].caption), "1,0.82,0")
    T.eq("amounts in the strong font", boxes[1].amount.font .. "," .. boxes[2].amount.font, "GameFontHighlight,GameFontHighlight")
    T.eq("the result's in the large font", boxes[3].amount.font, "GameFontNormalLarge")
    T.eq("what is spent in white", rgb(boxes[1].amount), "1,1,1")
    T.eq("money that comes back in green", rgb(boxes[2].amount), "0.4,1,0.4")
    T.eq("the net cost in gold", rgb(boxes[3].amount), "1,0.82,0")
    T.eq("notes in the body font", boxes[1].notes[1].label.font .. "," .. boxes[1].notes[1].amount.font,
        "GameFontHighlightSmall,GameFontHighlightSmall")
    T.eq("notes in grey", rgb(boxes[2].notes[1].label), "0.7,0.7,0.7")
    T.check("amounts never wrap", boxes[1].amount.wordWrap == false and boxes[1].notes[1].amount.wordWrap == false)
    T.check("a note's text wraps", boxes[2].notes[1].label.wordWrap == true)
    T.check("a caption wraps", boxes[1].caption.wordWrap == true)
    T.check("a text note has no amount", boxes[2].notes[1].amount.shown == false)

    -- The sum's signs between the boxes: the strong font, grey.
    local ops = window.costOperators
    T.eq("the signs", ops[1].text .. " " .. ops[2].text, "- =")
    T.eq("the signs in the large white font", ops[1].font .. "," .. ops[2].font, "GameFontHighlightLarge,GameFontHighlightLarge")
    T.eq("the signs in light grey", rgb(ops[1]) .. " " .. rgb(ops[2]), "0.85,0.85,0.85 0.85,0.85,0.85")

    -- One row from margin to margin: what is left after the signs (16 each)
    -- and the 4 between the parts, shared 1.15 : 0.95 : 1.2.
    local function x(region) return region.points[1][4] end
    T.eq("the row starts at the margin", x(boxes[1].frame), 12)
    T.eq("the widths", boxes[1].frame.width .. "," .. boxes[2].frame.width .. "," .. boxes[3].frame.width, "135,111,142")
    T.eq("the row ends at the margin", x(boxes[3].frame) + boxes[3].frame.width, 460 - 12)
    T.eq("the minus in the middle of its place", x(ops[1]), 12 + 135 + 4 + 8)
    T.eq("the middle box after it", x(boxes[2].frame), 12 + 135 + 4 + 16 + 4)
    T.eq("the equals sign", x(ops[2]), x(boxes[2].frame) + 111 + 4 + 8)
    T.check("one top for the boxes", top(boxes[1].frame) == top(boxes[2].frame) and top(boxes[2].frame) == top(boxes[3].frame))
    T.check("the boxes under the title", top(boxes[1].frame) >= 22)
    T.check("as tall as the tallest", boxes[1].frame.height == boxes[2].frame.height
        and boxes[2].frame.height == boxes[3].frame.height)
    T.eq("8 in and 6 down inside a box", boxes[1].caption.points[1][4] .. "," .. boxes[1].caption.points[1][5], "8,-6")
    T.eq("captions as wide as the inside", boxes[2].caption.width, 111 - 16)
    -- A note that fits: label left, amount right, on one line.
    local note = boxes[1].notes[1]
    T.check("a note that fits: one line", top(note.amount) == top(note.label))
    T.eq("its amount at the right", note.amount.points[1][1] .. " " .. note.amount.points[1][4], "TOPRIGHT -8")

    -- What the stock saves does not fit beside its label in the net box: its
    -- amount takes a line of its own, whole. That makes the net box the
    -- tallest (74: the spend box with its two notes is 70).
    T.check("what the stock saves: its amount on a line of its own", noteAmountBelowLabel(boxes[3].notes[1]))
    T.eq("fixture: the net box sets the row", boxes[1].frame.height, 74)

    -- A caption or a note that wraps makes its box taller, and the row, the
    -- block and the list's top with it.
    local height, listTop = window.costBlock.height, top(window.list.frame)
    boxes[1].caption.stringHeight = 26
    window:Layout()
    -- (14 more for the caption makes the spend box 84, 10 taller than the row was.)
    T.eq("a caption on two lines: the block grows", window.costBlock.height, height + 10)
    T.eq("the list starts lower", top(window.list.frame), listTop + 10)
    T.check("the other boxes as tall as it", boxes[2].frame.height == boxes[1].frame.height
        and boxes[3].frame.height == boxes[1].frame.height)
    boxes[1].caption.stringHeight = nil
    -- (The back box has one note: 28 more for it makes the back box 84, 10
    -- taller than the row was.)
    boxes[2].notes[1].label.stringHeight = 40
    window:Layout()
    T.eq("a note on three lines: the block grows by what its box outgrows the row", window.costBlock.height, height + 10)
    T.check("the row follows that box", boxes[1].frame.height == boxes[2].frame.height)
    boxes[2].notes[1].label.stringHeight = nil
    window:Layout()
    T.eq("back to one line each", window.costBlock.height, height)

    -- Wider: the boxes share the room.
    window.frame.width = 640
    window:Layout()
    T.eq("wider: the row still ends at the margin", x(boxes[3].frame) + boxes[3].frame.width, 640 - 12)
    T.check("wider: the boxes keep their order of size", boxes[3].frame.width > boxes[1].frame.width
        and boxes[1].frame.width > boxes[2].frame.width)
    window.frame.width = 460
    window:Layout()

    -- Lines without an amount are footnotes under the boxes.
    env.account = { missing = { rows = {}, recipeRows = {}, buyTotal = 5000, recipeCosts = 0 },
        reagents = 5000, recipes = 0, spend = 5000, sale = 0, net = 5000 }
    env.addon.db.profile.useMargin = true
    env.priceLines = { { text = "Prices: TSM 2", r = 0.6, g = 0.6, b = 0.6 },
        { text = "1 reagent has no price at all - scan the auction house (needs TSM or Auctionator).", r = 1, g = 0.5, b = 0, problem = true } }
    window:Update(W.path({ complete = true, gaps = {} }))
    lines = W.costTexts(window)
    T.eq("no sale counted: one box", lines[1], "You spend | 50s")
    T.eq("what the stock saves under it", lines[2], "Your own stock saves 3g 15s")
    T.eq("spare crafts are named", lines[3], "Includes 15% spare crafts")
    T.eq("a price problem is said", lines[4],
        "1 reagent has no price at all - scan the auction house (needs TSM or Auctionator).")
    T.eq("nothing else", #lines, 4)
    local foot = window.costFoot
    T.eq("the problem in orange", foot[3].color[2], 0.5)
    T.eq("the others in grey", rgb(foot[1]), "0.7,0.7,0.7")
    T.eq("footnotes in the body font", foot[1].font, "GameFontHighlightSmall")
    T.check("they wrap", foot[3].wordWrap == true)
    T.eq("from the margin", x(foot[1]), 12)
    T.eq("as wide as the row", foot[3].width, 460 - 24)
    T.check("under the boxes", top(foot[1]) >= top(boxes[1].frame) + boxes[1].frame.height)
    T.check("one under the other", top(foot[2]) > top(foot[1]) and top(foot[3]) > top(foot[2]))
    T.eq("one box: the whole row", boxes[1].frame.width, 460 - 24)
    T.eq("one box: the result, gold", boxes[1].frame.style, "current")
    T.check("one box: no signs", ops[1].shown == false and ops[2].shown == false)
    T.check("one box: the others hidden", boxes[2].frame.shown == false and boxes[3].frame.shown == false)
    local h = window.costBlock.height
    foot[3].stringHeight = 36
    window:Layout()
    T.eq("a footnote on three lines makes the block taller", window.costBlock.height, h + 24)
    foot[3].stringHeight = nil
    env.addon.db.profile.useMargin = false
    env.priceLines = nil

    -- Nothing left to plan: no block, the target stays.
    window:Update(W.path({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true, actualSkill = 225, currentSkill = 225, targetSkill = 225 }))
    T.eq("target reached: no cost lines", #W.costTexts(window), 0)
    T.check("target reached: the block takes no room", not window.costBlock.shown)
    T.eq("target reached: the list says so", W.rowTexts(window)[1], "Target reached: skill 225, target 225.")
    T.check("target reached: the slider stays, so the target can be raised",
        window.targetRow.shown and window.slider.frame.enabled == true)
    T.eq("target reached: slider from the skill to the cap", window.slider.frame.min .. "-" .. window.slider.frame.max, "225-300")
end)

T.section("target", function()
    local env = W.load("forever")
    local window, ui = env.window, env.ui
    window:Update(W.path())
    local box, slider = window.targetInput.frame, window.slider
    local handle = slider.frame

    -- The box
    box.focused = true
    box.text = "225"
    ui.fire(box, "OnEnterPressed")
    T.eq("box: stored through the planner", table.concat({ env.targetArgs[1], env.targetArgs[2], env.targetArgs[3] }, ","), "tailoring,225,143")
    T.eq("box: a new path is asked for", env.recalcs[1], "target changed")
    T.eq("box: once", #env.recalcs, 1)
    T.eq("box: the slider follows", slider:GetValue(), 225)
    box.focused = true
    box.text = "100"
    ui.fire(box, "OnEnterPressed")
    T.eq("box: the corrected value is shown", box.text, "144")
    T.eq("box: and on the slider", slider:GetValue(), 144)
    box.focused = true
    box.text = "300"
    ui.fire(box, "OnEnterPressed")
    local before = #env.recalcs
    window:Update(W.path())
    box.focused = true
    box.text = "999"
    ui.fire(box, "OnEnterPressed")
    T.eq("box: a value that changes nothing does not recalculate", #env.recalcs, before)
    T.eq("box: and shows the cap", box.text, "300")

    -- The slider: dragging only rewrites the number in the box.
    window:Update(W.path())
    local recalcs, stored = #env.recalcs, count(env.calls, "target")
    ui.fire(handle, "OnMouseDown", "LeftButton")
    ui.slide(handle, 250)
    T.eq("drag: the box shows the number", box.text, "250")
    ui.slide(handle, 225)
    T.eq("drag: and follows", box.text, "225")
    T.eq("drag: nothing is planned", #env.recalcs, recalcs)
    T.eq("drag: nothing is stored", count(env.calls, "target"), stored)

    -- A redraw while the handle is held (a bag update, even a new path)
    -- leaves the slider and the box alone.
    window:Refresh()
    T.eq("held: a redraw leaves the handle", slider:GetValue(), 225)
    T.eq("held: and the box", box.text, "225")
    window:Update(W.path())
    T.eq("held: a new path leaves the handle too", slider:GetValue(), 225)
    T.eq("held: and the box", box.text, "225")
    T.eq("held: still nothing planned", #env.recalcs, recalcs)

    -- Letting go commits once.
    ui.fire(handle, "OnMouseUp", "LeftButton")
    T.eq("release: stored through the planner", table.concat({ env.targetArgs[1], env.targetArgs[2], env.targetArgs[3] }, ","), "tailoring,225,143")
    T.eq("release: stored once", count(env.calls, "target"), stored + 1)
    T.eq("release: planned once", #env.recalcs, recalcs + 1)
    T.eq("release: because the target changed", env.recalcs[#env.recalcs], "target changed")
    ui.fire(handle, "OnMouseUp", "LeftButton")
    T.eq("release: a second mouse-up does nothing", #env.recalcs, recalcs + 1)

    -- The planner answers with the new target.
    window:Update(W.path({ targetSkill = 225 }))
    T.eq("new path: the slider shows its target", slider:GetValue(), 225)
    T.eq("new path: so does the box", box.text, "225")

    -- Let go where it was: nothing to plan.
    recalcs = #env.recalcs
    ui.fire(handle, "OnMouseDown", "LeftButton")
    ui.slide(handle, 260)
    ui.slide(handle, 225)
    ui.fire(handle, "OnMouseUp", "LeftButton")
    T.eq("dragged away and back: nothing planned", #env.recalcs, recalcs)

    -- The left end is the real skill; the target cannot be below skill + 1.
    ui.fire(handle, "OnMouseDown", "LeftButton")
    ui.slide(handle, 143)
    T.eq("left end: the box shows it while dragging", box.text, "143")
    ui.fire(handle, "OnMouseUp", "LeftButton")
    T.eq("left end: the target in force is shown", box.text, "144")
    T.eq("left end: the handle goes there", slider:GetValue(), 144)
    T.eq("left end: planned once", #env.recalcs, recalcs + 1)
    -- ...also when the client still calls the handle dragged while its
    -- mouse-up script runs.
    window:Update(W.path({ targetSkill = 225 }))
    ui.fire(handle, "OnMouseDown", "LeftButton")
    handle.draggingThumb = true
    ui.slide(handle, 143)
    ui.fire(handle, "OnMouseUp", "LeftButton")
    handle.draggingThumb = false
    T.eq("left end, still called dragged inside the release: corrected all the same",
        box.text .. " " .. slider:GetValue(), "144 144")
    -- ...and when the box still has the keyboard from an earlier click: the
    -- slider was used last, so the box shows what it committed.
    window:Update(W.path({ targetSkill = 225 }))
    box.focused = true
    ui.fire(handle, "OnMouseDown", "LeftButton")
    ui.slide(handle, 143)
    ui.fire(handle, "OnMouseUp", "LeftButton")
    T.eq("left end with the box focused: corrected all the same", box.text .. " " .. slider:GetValue(), "144 144")
    box.focused = false

    -- The box is not overwritten while the player types in it.
    window:Update(W.path())
    box.focused = true
    box.text = "22"
    window:Refresh()
    T.eq("typing: a redraw leaves the typed digits", box.text, "22")
    recalcs, stored = #env.recalcs, count(env.calls, "target")
    box:ClearFocus()
    T.eq("typing: leaving the box puts the planned target back", box.text, "300")
    T.eq("typing: and stores nothing", count(env.calls, "target"), stored)
    T.eq("typing: and plans nothing", #env.recalcs, recalcs)

    -- Hidden while the handle is held (combat): the hold is gone, nothing is
    -- planned, and the next redraw puts the handle back.
    recalcs = #env.recalcs
    ui.fire(handle, "OnMouseDown", "LeftButton")
    ui.slide(handle, 200)
    ui.event("PLAYER_REGEN_DISABLED")
    ui.combat = true
    T.check("combat while held: the window hides", not window.frame.shown)
    T.check("combat while held: the hold is over", slider:IsHeld() == false)
    T.eq("combat while held: the handle is back at the target", slider:GetValue(), 300)
    T.eq("combat while held: and the box", box.text, "300")
    ui.combat = false
    ui.event("PLAYER_REGEN_ENABLED")
    T.check("combat over: the window is back", window.frame.shown)
    ui.fire(handle, "OnMouseUp", "LeftButton")
    T.eq("combat while held: nothing was planned, a late mouse-up included", #env.recalcs, recalcs)
    T.eq("combat over: still at the target", slider:GetValue() .. " " .. box.text, "300 300")

    -- No room to move: one point below the cap, and at the cap.
    window:Update(W.path({ actualSkill = 299, currentSkill = 299, steps = { W.step(W.SHIRT, 299, 300, 2, 400) }, gaps = {}, complete = true }))
    T.check("one point below the cap: the slider is off", handle.enabled == false)
    T.check("one point below the cap: still a real range", handle.min < handle.max)
    T.eq("one point below the cap: end labels", window.sliderMin.text .. " " .. window.sliderMax.text, "299 300")
    window:Update(W.path({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true, actualSkill = 300, currentSkill = 300 }))
    T.check("at the cap: the slider is off", handle.enabled == false)
    T.check("at the cap: still a real range", handle.min < handle.max)
    T.eq("at the cap: end labels", window.sliderMin.text .. " " .. window.sliderMax.text, "300 300")
    T.eq("at the cap: the list says so", W.rowTexts(window)[1], "Nothing left: Tailoring is at its cap of 300.")
    window:Update(W.path())
    T.check("room again: the slider is on", handle.enabled == true)
end)

-- The target when things do not go by the book: a release the slider does
-- not hear, the window hidden and shown in the middle of a drag, half-typed
-- digits. The planner answers each stored target with its path at once, as
-- it does in the game.
T.section("target: unheard releases, shown again, half-typed", function()
    local env = W.load("forever")
    local window, ui, addon = env.window, env.ui, env.addon
    local stored = {}
    local setTarget = addon.Pathfinder.SetTargetSkill
    addon.Pathfinder.SetTargetSkill = function(self, key, value, ...)
        local target = setTarget(self, key, value, ...)
        stored[#stored + 1] = target
        return target
    end
    -- Each plan brings a path with the stored target and a cost of its own.
    addon.Recalculate = function(_, reason)
        env.recalcs[#env.recalcs + 1] = reason
        local target = addon.CharStore:Profession("tailoring").target or 300
        env.account = { missing = { rows = {}, recipeRows = {}, buyTotal = target * 100, recipeCosts = 0 },
            reagents = target * 100, recipes = 0, spend = target * 100, sale = 0, net = target * 100 }
        window:Update(W.path({ targetSkill = target, complete = true, gaps = {} }))
    end
    local function fresh()
        addon.CharStore:Profession("tailoring").target = nil
        env.account = nil
        stored, env.recalcs = {}, {}
        ui.release()
        window:Update(W.path({ complete = true, gaps = {} }))
    end
    fresh()
    local box, slider = window.targetInput.frame, window.slider
    local handle = slider.frame
    local function shown()
        return slider:GetValue() .. " " .. box.text .. " " .. tostring(W.costTexts(window)[1])
    end

    -- The button is let go outside the slider, which hears no mouse-up: the
    -- next redraw finds the hold over and commits it, once.
    ui.fire(handle, "OnMouseDown", "LeftButton")
    ui.slide(handle, 200)
    window:Refresh()
    T.eq("button down: a redraw leaves the drag alone", slider:GetValue() .. " " .. box.text .. " " .. #stored, "200 200 0")
    ui.release("LeftButton")
    T.eq("let go unheard: nothing yet", #stored, 0)
    window:Refresh()
    T.eq("let go unheard, then a redraw: stored once", table.concat(stored, ","), "200")
    T.eq("let go unheard: planned once", #env.recalcs, 1)
    T.check("let go unheard: no longer held", slider:IsHeld() == false)
    -- The redraw that found it draws the path the commit brought, not the
    -- one it started with.
    T.eq("let go unheard: handle, box and cost show the new path", shown(), "200 200 You spend | 2g")
    T.eq("let go unheard: the slider's range is the new path's", window.target.value, 200)
    window:Refresh()
    ui.fire(handle, "OnMouseUp", "LeftButton")
    T.eq("let go unheard: nothing more on a second redraw or a late mouse-up", #stored .. " " .. #env.recalcs, "1 1")

    -- A skill-up's plan finds it, not a redraw: that plan was made for the old target, the one
    -- the commit brings is newer and stays.
    fresh()
    ui.fire(handle, "OnMouseDown", "LeftButton")
    ui.slide(handle, 200)
    ui.release("LeftButton")
    window:Update(W.path({ complete = true, gaps = {}, currentSkill = 144, actualSkill = 144 }))
    T.eq("let go unheard, then a new plan: the target let go at is shown", shown(), "200 200 You spend | 2g")
    T.eq("and its plan", window.path.targetSkill .. " " .. window.livePath.targetSkill, "200 200")
    window:Update(W.path({ complete = true, gaps = {}, targetSkill = 250 }))
    T.eq("the next plan is taken as ever", window.path.targetSkill, 250)

    -- The mouse-up does arrive: one commit, a redraw adds none.
    fresh()
    ui.fire(handle, "OnMouseDown", "LeftButton")
    ui.slide(handle, 210)
    ui.fire(handle, "OnMouseUp", "LeftButton")
    window:Refresh()
    T.eq("mouse-up heard: stored once", table.concat(stored, ","), "210")
    T.eq("mouse-up heard: planned once", #env.recalcs, 1)
    T.eq("mouse-up heard: shown", shown(), "210 210 You spend | 2g 10s")

    -- A target typed after an unheard release wins: the drag came first and
    -- is committed first.
    fresh()
    ui.fire(handle, "OnMouseDown", "LeftButton")
    ui.slide(handle, 200)
    ui.release()
    box.focused = true
    box.text = "250"
    ui.fire(box, "OnEnterPressed")
    T.eq("unheard release, then a typed target: the drag first, then the typed one", table.concat(stored, ","), "200,250")
    T.eq("the typed target is the one in force", addon.CharStore:Profession("tailoring").target, 250)
    T.eq("and the one shown", shown(), "250 250 You spend | 2g 50s")
    T.check("the slider is free again", slider:IsHeld() == false)

    -- Hidden in the middle of a drag while the client still calls the handle
    -- dragged (so nothing can be put back yet); shown again: the handle and
    -- the box are at the planned target.
    fresh()
    ui.fire(handle, "OnMouseDown", "LeftButton")
    handle.draggingThumb = true
    ui.slide(handle, 180)
    ui.event("PLAYER_REGEN_DISABLED")
    ui.combat = true
    T.check("hidden mid-drag", not window.frame.shown)
    handle.draggingThumb = false
    ui.release()
    ui.combat = false
    ui.event("PLAYER_REGEN_ENABLED")
    T.check("shown again", window.frame.shown)
    T.eq("shown again: the handle and the box are back at the planned target", slider:GetValue() .. " " .. box.text, "300 300")
    T.eq("shown again: nothing was stored or planned", #stored .. " " .. #env.recalcs, "0 0")

    -- Half-typed digits are never a target: only Enter commits.
    fresh()
    box.focused = true
    box.text = "2"
    ui.event("PLAYER_REGEN_DISABLED")
    ui.combat = true
    box:ClearFocus()   -- a hidden box loses the keyboard
    ui.combat = false
    ui.event("PLAYER_REGEN_ENABLED")
    T.eq("half-typed, then combat: nothing stored", #stored, 0)
    T.eq("half-typed, then combat: the box shows the planned target again", box.text, "300")
    box.focused = true
    box.text = "25"
    ui.fire(box, "OnEscapePressed")
    T.eq("Escape: nothing stored, the planned target back", #stored .. " " .. box.text, "0 300")
    box.focused = true
    box.text = "250"
    ui.fire(box, "OnEnterPressed")
    T.eq("Enter: stored", table.concat(stored, ","), "250")
    T.eq("Enter: shown", shown(), "250 250 You spend | 2g 50s")

    -- A new path arrives while the box has the keyboard: the digits being
    -- typed stay, but the box knows the target that is now planned.
    fresh()
    box.focused = true
    box.text = "30"
    addon.CharStore:Profession("tailoring").target = 200
    window:Update(W.path({ targetSkill = 200, complete = true, gaps = {} }))
    T.eq("typing over a new path: the digits stay", box.text, "30")
    box.text = "200"
    ui.fire(box, "OnEnterPressed")
    T.eq("typing the target already planned stores nothing", #stored, 0)
    T.eq("and shows it", box.text, "200")
    box.focused = true
    box.text = "300"
    ui.fire(box, "OnEnterPressed")
    T.eq("typing the old target after that is a change", table.concat(stored, ","), "300")
    box.focused = true
    box.text = "31"
    addon.CharStore:Profession("tailoring").target = 220
    window:Update(W.path({ targetSkill = 220, complete = true, gaps = {} }))
    box:ClearFocus()
    T.eq("leaving the box after a new path: that path's target", box.text, "220")
end)

T.section("more options", function()
    local env = W.load("forever")
    local window, ui, addon = env.window, env.ui, env.addon
    local profile = addon.db.profile
    window:Update(W.path())

    -- Off by default: only how far, what it costs and the list.
    T.check("off by default", profile.showAdvanced == false and not window.optionsFrame.shown)
    T.check("off: no spare crafts, selling or price line on screen",
        not window.marginBox.frame:IsVisible()
        and not window.sellingDropdown.frame:IsVisible() and not window.pricesBtn:IsVisible())
    T.check("off: no search box", not window.searchBox.frame:IsVisible())
    T.check("off: the view says so", window.view.advanced == false)

    ui.fire(window.moreBtn, "OnClick")
    T.check("on: remembered in the settings", profile.showAdvanced == true)
    T.check("on: the strip is shown", window.optionsFrame.shown)
    T.eq("on: the switch says how to go back", window.moreBtn.text, "Fewer options")
    T.check("on: the view says so", window.view.advanced == true)
    T.eq("on: the header's blocks", stacked(window), "optionsFrame,targetRow,costBlock,nextBlock,listTitle")
    T.check("on: everything in the strip is on screen",
        window.marginBox.frame:IsVisible()
        and window.sellingDropdown.frame:IsVisible() and window.pricesBtn:IsVisible())
    open(env, 1)
    T.eq("on: an opened run gets its advanced line", W.rowTexts(window)[2], "1s per craft")
    open(env, 1)
    T.check("fixture: closed again", W.rowTexts(window)[3] == "2 | 40x Shirt | 80s")

    -- The price line lives in the strip only.
    T.eq("price line", window.prices.text, "Prices: TSM 2")
    T.check("price line: part of the strip", window.pricesBtn.parent == window.optionsFrame)
    env.priceSummary = { total = 2, stale = 1, unpriced = 0 }
    env.priceLines = { { text = "Prices: Auctionator 2", r = 0.6, g = 0.6, b = 0.6 },
        { text = "Auctionator prices up to 5 days old", r = 1, g = 0.5, b = 0, problem = true } }
    window:Update(W.path())
    T.eq("price line: orange when stale", window.prices.color[2], 0.5)
    ui.fire(window.pricesBtn, "OnEnter")
    T.check("price line: tooltip lists the lines", ui.tooltip:Text():find("5 days old", 1, true) ~= nil)
    T.eq("a price problem is also said under the cost", W.costTexts(window)[2], "Auctionator prices up to 5 days old")
    env.priceSummary, env.priceLines = nil, nil
    window:Update(W.path())

    local before
    -- Spare crafts
    T.eq("spare crafts: the label carries the percentage", window.marginBox.label.text, "Plan 15% extra crafts for bad luck")
    T.check("spare crafts: unticked", window.marginBox:GetChecked() == false)
    before = #env.recalcs
    window.marginBox.frame.checked = true
    ui.fire(window.marginBox.frame, "OnClick")
    T.check("spare crafts: the setting changes", profile.useMargin == true)
    T.eq("spare crafts: no recalculation (recipes do not change)", #env.recalcs, before)
    T.eq("spare crafts: rows show the larger count", W.rowTexts(window)[1], "1 | 22x Gloves | 22s")
    T.eq("spare crafts: so does the list title", window.listTitle.right.text, "2 recipes, 68 crafts")
    T.eq("spare crafts: the cost says so", W.costTexts(window)[2], "Includes 15% spare crafts")
    profile.marginPercent = 20
    window:Refresh()
    T.eq("spare crafts: the label follows the setting", window.marginBox.label.text, "Plan 20% extra crafts for bad luck")
    profile.marginPercent = 15
    window.marginBox.frame.checked = false
    ui.fire(window.marginBox.frame, "OnClick")

    -- Selling
    T.eq("selling: shows the setting", window.sellingDropdown.button.overrideText, "Vendor")
    local root = fakeui.openMenu(window.sellingDropdown.button)
    local names, selected = {}, {}
    for _, radio in ipairs(root.radios) do
        names[#names + 1] = radio.text
        if radio.isSelected() then selected[#selected + 1] = radio.text end
    end
    T.eq("selling: three choices", table.concat(names, ","), "Vendor,Auction house,Do not count")
    T.eq("selling: the one in force is marked", table.concat(selected, ","), "Vendor")
    before = #env.recalcs
    root.radios[3].setSelected()
    T.eq("selling: the setting changes", profile.saleValueMode, "none")
    T.eq("selling: the dropdown says so", window.sellingDropdown.button.overrideText, "Do not count")
    T.eq("selling: a new path is asked for", env.recalcs[#env.recalcs], "sale value change")
    T.eq("selling: once", #env.recalcs, before + 1)
    fakeui.openMenu(window.sellingDropdown.button).radios[3].setSelected()
    T.eq("selling: picking the same again plans nothing", #env.recalcs, before + 1)
    fakeui.openMenu(window.sellingDropdown.button).radios[2].setSelected()
    T.eq("selling: auction house", profile.saleValueMode, "auction")

    -- Search: with More options, on the Path tab only.
    T.check("search box shown on the Path tab", window.searchBox.frame:IsVisible())
    window.searchBox.frame.text = "CA"
    ui.fire(window.searchBox.frame, "OnTextChanged", true)
    local rows = W.rowTexts(window)
    T.eq("search: the line before the list gives way", window.nextBlock.shown, false)
    T.eq("search: results replace the list", rows[1], "Cape | Requires 100")
    T.eq("search: count line", rows[2], "1 result")
    T.eq("search: the list title says so", window.listTitle.title.text .. " | " .. window.listTitle.right.text, "Recipes found | 1")
    ui.fire(window.list.rows[1], "OnClick", "LeftButton")
    T.eq("search: a result opens the recipe details", env.details and env.details.recipe.name, "Cape")
    ui.fire(window.tabs.buttons[2], "OnClick")
    T.check("search: no box on the Shopping tab", not window.searchBox.frame:IsVisible())
    T.check("hide-owned box shown on the Shopping tab", window.hideOwnedBox.frame:IsVisible())
    T.eq("shopping: the header's blocks", stacked(window), "optionsFrame,targetRow,costBlock,listTitle")
    T.eq("shopping: the search does not reach its list", W.rowTexts(window)[2], "No reagents needed in this path.")
    T.eq("shopping: its own title", window.listTitle.title.text .. " | " .. window.listTitle.right.text,
        "Your shopping list | nothing to buy")
    ui.fire(window.tabs.buttons[1], "OnClick")
    T.eq("search: kept when coming back", W.rowTexts(window)[1], "Cape | Requires 100")

    -- Turned off with a search typed: the box is hidden, so the search must
    -- not act.
    ui.fire(window.moreBtn, "OnClick")
    T.check("off again: remembered", profile.showAdvanced == false)
    T.eq("off again: the switch", window.moreBtn.text, "More options")
    T.check("off again: strip and search box gone", not window.optionsFrame.shown and not window.searchBox.frame:IsVisible())
    T.eq("off again: the path is listed, not the search results", W.rowTexts(window)[1], "1 | 19x Gloves | 19s")
    T.eq("off again: the plan's title", window.listTitle.title.text, "Your plan")
    T.eq("off again: the header's blocks", stacked(window), "targetRow,costBlock,nextBlock,listTitle")
    ui.fire(window.moreBtn, "OnClick")
    T.eq("on again: the search is back with its box", W.rowTexts(window)[1], "Cape | Requires 100")
    ui.fire(window.searchBox.clear, "OnClick")
    T.eq("search: clearing brings the path back", W.rowTexts(window)[1], "1 | 19x Gloves | 19s")
    T.eq("search: and its title", window.listTitle.title.text, "Your plan")

    -- The search belongs to the profession.
    window.searchBox.frame.text = "sh"
    ui.fire(window.searchBox.frame, "OnTextChanged", true)
    T.eq("search: typed for tailoring", W.rowTexts(window)[1], "Shirt | Requires 150")
    window:Update(W.path({ profession = "Alchemy", professionKey = "alchemy" }))
    T.eq("another profession: its own, empty search", window.searchBox:GetText(), "")
    T.eq("another profession: its path", W.rowTexts(window)[1], "1 | 19x Gloves | 19s")
    T.eq("another profession: title", window.frame.title.text, "LazyProf - Alchemy")
    window:Update(W.path())
    T.eq("back: the search typed for it", window.searchBox:GetText(), "sh")
    T.eq("back: and its results", W.rowTexts(window)[1], "Shirt | Requires 150")

    -- The setting is read when a window is built.
    local env2 = W.load("forever")
    env2.addon.db.profile.showAdvanced = true
    env2.window:Update(W.path())
    T.check("a new window opens with the options it was left with",
        env2.window.optionsFrame.shown and env2.window.moreBtn.text == "Fewer options")
end)

-- The rows of the More options frame shown last: their keys, or their labels.
local function optionKeys(window)
    local out = {}
    for _, row in ipairs(window.optionRows or {}) do out[#out + 1] = row.key end
    return table.concat(out, ",")
end
local function optionLabels(window)
    local out = {}
    for _, row in ipairs(window.optionRows or {}) do out[#out + 1] = row.label.text end
    return table.concat(out, ",")
end

-- What More options shows depends on where the window is and what it has to
-- show; the boxes say what is saved.
T.section("more options: what shows where, and what is ticked", function()
    local env = W.load("forever")
    local window, ui, addon = env.window, env.ui, env.addon
    local profile = addon.db.profile
    profile.showAdvanced = true

    -- Docked: no "Plan from skill 1", which is a what-if of planning.
    window:Update(W.path())
    T.check("docked, More options on: the strip is there", window.optionsFrame.shown and window.marginBox.frame:IsVisible())
    T.check("docked: no \"Plan from skill 1\"", not window.fromOneBox.frame:IsVisible())
    T.eq("rows on Crafts", optionKeys(window), "margin,selling,search")
    T.eq("labels", optionLabels(window), "Spare crafts,Selling crafts to,Find a recipe")
    T.eq("the spare-crafts text", window.marginBox.label.text, "Plan 15% extra crafts for bad luck")
    T.eq("the frame is as tall as its rows", window.optionsFrame.height, 3 * 26 + 14 + 2 * 6)
    do
        -- The text fits its room at the default width: from where it starts
        -- (label column, then the check box) to the frame's inner right edge.
        local m = window.OPTIONS_METRICS
        local frameWidth = window.frame:GetWidth() - 2 * m.margin
        local room = frameWidth - m.padX - (m.padX + m.labelWidth + window.marginBox.frame:GetWidth())
        local width = window.marginBox.label:GetStringWidth()
        T.check("the spare-crafts text fits its room at width " .. window.frame:GetWidth(), width <= room,
            width .. " > " .. room)
    end
    T.check("the price line is inside the frame", window.pricesBtn.parent == window.optionsFrame)
    ui.fire(window.tabs.buttons[2], "OnClick")
    T.eq("rows on Shopping", optionKeys(window), "margin,selling,hideOwned")
    T.check("Shopping: the search is out of sight, the box there",
        not window.searchBox.frame:IsVisible() and window.hideOwnedBox.frame:IsVisible())
    ui.fire(window.tabs.buttons[1], "OnClick")
    profile.showAdvanced = false
    window:Update(W.path())
    T.check("More options off: no frame", not window.optionsFrame.shown)
    profile.showAdvanced = true
    window:Update(W.path())

    -- A profession without recipe data: its notice, and nothing of the
    -- options, although they are switched on.
    window:ShowNotice("No recipe data for Engineering yet.")
    T.eq("notice with More options on: the notice", W.rowTexts(window)[1], "No recipe data for Engineering yet.")
    T.check("notice with More options on: no strip, no search, no hide-owned box, no switch",
        not window.optionsFrame.shown and not window.searchBox.frame:IsVisible() and not window.hideOwnedBox.frame:IsVisible() and not window.moreBtn.shown)
    T.eq("notice with More options on: no header block at all", stacked(window), "")
    ui.fire(window.tabs.buttons[2], "OnClick")
    T.check("notice on the Shopping tab: the same", not window.optionsFrame.shown and not window.hideOwnedBox.frame:IsVisible())
    ui.fire(window.tabs.buttons[1], "OnClick")

    -- The boxes are ticked from what is saved, each time the window is drawn.
    profile.useMargin = true
    addon.CharStore:Get().hideOwned = true
    window:Update(W.path())
    T.check("spare crafts: ticked from the setting", window.marginBox:GetChecked() == true)
    T.check("hide what I have: ticked from the character's choice", window.hideOwnedBox:GetChecked() == true)
    profile.useMargin = false
    addon.CharStore:Get().hideOwned = nil
    window:Refresh()
    T.check("spare crafts: unticked when the setting is off", window.marginBox:GetChecked() == false)
    T.check("hide what I have: unticked when the choice is gone", window.hideOwnedBox:GetChecked() == false)

    -- Planning: the what-if is offered, ticked from the plan it shows.
    env.open = false
    env.playerSkill, env.playerCap = 143, 150
    addon.CharStore:Get().planFromOne = { tailoring = true }
    window:OpenPlanning("tailoring")
    T.check("planning a profession the character has: \"Plan from skill 1\" is there", window.fromOneBox.frame:IsVisible())
    T.check("ticked, as that plan is from skill 1", window.fromOneBox:GetChecked() == true)
    addon.CharStore:Get().planFromOne = nil
    window:OpenPlanning("tailoring")
    T.check("unticked for a plan from the real skill", window.fromOneBox:GetChecked() == false)
    window:OpenPlanning("mining")
    T.eq("planning without recipe data, More options on: only the profession picker", stacked(window), "planRow")
    T.check("and no switch", not window.moreBtn.shown)

    -- A setting that is one for every path, changed in planning while a
    -- profession window is open: that profession is planned again as well.
    env.open = true
    addon.Professions.active = "tailoring"
    window:Update(W.path())             -- the open profession's path: kept, planning stays
    window:OpenPlanning("alchemy")
    local recalcs, plans = #env.recalcs, #env.planCalls
    fakeui.openMenu(window.sellingDropdown.button).radios[3].setSelected()
    T.eq("selling in planning, a profession window open: the open profession is planned again", #env.recalcs, recalcs + 1)
    T.eq("with its reason", env.recalcs[#env.recalcs], "sale value change")
    T.eq("planning itself is left to that recalculation", #env.planCalls, plans)
    -- No profession window: only planning is planned again.
    env.open = false
    recalcs, plans = #env.recalcs, #env.planCalls
    fakeui.openMenu(window.sellingDropdown.button).radios[1].setSelected()
    T.eq("no profession window: the live planner is not asked", #env.recalcs, recalcs)
    T.eq("no profession window: planning is planned again", #env.planCalls, plans + 1)
end)

-- The window is laid out again when it is shown: what was measured while it
-- was hidden may not hold on screen.
T.section("shown again: laid out and drawn again", function()
    local env = W.load("forever")
    local window, ui = env.window, env.ui
    env.account = { missing = { rows = {}, recipeRows = {}, buyTotal = 100, recipeCosts = 50 },
        reagents = 100, recipes = 50, spend = 150, sale = 0, net = 150 }
    window:Update(W.path({ complete = true, gaps = {} }))
    local frame = window.frame
    local height, listTop = window.costBlock.height, top(window.list.frame)
    local draws = 0
    local render = window.list.Render
    window.list.Render = function(...)
        draws = draws + 1
        return render(...)
    end
    frame:Hide()
    -- On screen the caption turns out to need three lines.
    window.costBoxes[1].caption.stringHeight = 36
    T.eq("hidden: nothing is laid out", window.costBlock.height, height)
    frame:Show()
    T.eq("shown: the cost is measured again", window.costBlock.height, height + 24)
    T.eq("shown: the list starts where the header now ends", top(window.list.frame), listTop + 24)
    T.eq("shown: the list is drawn again", draws, 1)
    frame:Show()
    T.eq("already shown: nothing is done twice", draws, 1)
    window.list.Render = render
end)

T.section("path tab", function()
    local env = W.load("forever")
    local window, ui, addon = env.window, env.ui, env.addon
    local VEST = W.recipe(4, "Vest", 150, 200, 210, 220)
    local alts = {
        { recipe = W.GLOVES, score = 1, color = "orange", expectedSkillups = 1, craftCost = 100 },
        { recipe = W.CAPE, score = 2, color = "orange", expectedSkillups = 1, craftCost = 300 },
    }
    local shirtAlts = {
        { recipe = W.SHIRT, score = 1, color = "orange", expectedSkillups = 1, craftCost = 200 },
        { recipe = VEST, score = 2, color = "orange", expectedSkillups = 1, craftCost = 200 },
    }
    local function path(extra)
        local p = W.path(extra)
        p.prices = { [101] = 100, [102] = 200, [103] = 300, [104] = 200 }
        if p.steps[1] then p.steps[1].alternatives = alts end
        if p.steps[3] then p.steps[3].alternatives = shirtAlts end
        return p
    end
    -- The stage of a run's step, and one of its alternatives.
    local function stageOf(name)
        return W.findRow(window, name).desc.stage
    end
    local function altOf(stage, recipe)
        for _, alt in ipairs(stage.alternatives) do
            if alt.recipe == recipe then return alt end
        end
    end
    local function expandedKeys()
        local n = 0
        for _ in pairs(window.expanded) do n = n + 1 end
        return n
    end
    -- The keys stored open, sorted and joined with ",".
    local function openKeys()
        local keys = {}
        for key, on in pairs(window.expanded) do
            if on then keys[#keys + 1] = key end
        end
        table.sort(keys)
        return table.concat(keys, ",")
    end
    window:Update(path())

    -- Nothing is open until the player opens it, the run they are on too.
    T.eq("the current run is closed by default", openSteps(env), "")
    T.check("nothing is stored for that", next(window.expanded) == nil)
    local made = #W.rowTexts(window)
    ui.fire(W.findRow(window, "19x Gloves"), "OnClick", "LeftButton")
    T.check("a click opens it", openSteps(env) == "1" and #W.rowTexts(window) > made)
    T.check("opened: its details in its frame", W.findRow(window, "Reagent") ~= nil and W.findRow(window, "Reagent").desc.card == "step:1")
    T.check("opened: no chips in it any more", (function()
        for _, row in ipairs(window.list.rows) do
            if row.desc.kind == "chips" and row.desc.card == "step:1" then return false end
        end
        return true
    end)())
    ui.fire(W.findRow(window, "19x Gloves"), "OnClick", "LeftButton")
    T.eq("another click closes it", openSteps(env), "")
    window:Update(path())
    T.eq("closed: kept over a new path", openSteps(env), "")
    -- A skill-up moves the run's start; it is still the same run.
    window:Update(path({ currentSkill = 150, actualSkill = 150,
        steps = { W.step(W.GLOVES, 150, 160, 12, 1200, { alternatives = alts }), W.step(W.SHIRT, 160, 200, 40, 8000) } }))
    T.eq("closed: the run after a skill-up", W.rowTexts(window)[1], "1 | 12x Gloves | 12s")
    T.eq("closed: kept after the skill-up", openSteps(env), "")
    window:Update(path())
    open(env, 1)
    T.eq("a click opens it again", openSteps(env), "1")

    -- Another step: a click opens it, and closes the one that was open.
    ui.fire(W.findRow(window, "Shirt"), "OnClick", "LeftButton")
    T.eq("opening another step closes the first", openSteps(env), "2")
    T.eq("one step is kept open", expandedKeys(), 1)
    window:Refresh()
    T.eq("open: kept over a redraw", openSteps(env), "2")
    window:Update(path())
    T.eq("open: kept over a new path", openSteps(env), "2")

    -- What is open belongs to the profession.
    window:Update(path({ profession = "Alchemy", professionKey = "alchemy" }))
    T.eq("another profession starts with its own steps closed", openSteps(env), "")
    window:Update(path())
    T.eq("back: the step is open as it was left", openSteps(env), "2")
    ui.fire(button(window, "Hide details"), "OnClick")
    T.eq("Hide details closes it", openSteps(env), "")
    ui.fire(button(window, "Details"), "OnClick")
    T.eq("Details opens its step", openSteps(env), "1")
    open(env, 1)

    -- A closed step offers its closest alternative in its frame, with
    -- Compare to see the other recipes; no Use button in the list.
    local inline = W.findRow(window, "Close alternative: Vest")
    T.check("the closest alternative is offered in the closed step", inline ~= nil and inline.desc.card == "step:2")
    T.eq("its text", inline and inline.desc.text, "Close alternative: Vest, same cost")
    T.check("with Compare", inline and inline.action and inline.action.shown and inline.desc.action.text == "Compare")
    T.check("and no button", inline and inline.desc.button == nil)
    local before = #env.recalcs
    ui.fire(inline.action, "OnClick")
    T.eq("Compare without the Other recipes panel: nothing happens", #env.recalcs, before)
    addon.OtherRecipes = {
        Toggle = function(_, stage) env.otherFor = stage end,
        ShownFrom = function() return nil end, Refresh = function() end, Hide = function() end,
        WaitsForIcon = function() return false end,
    }
    ui.fire(inline.action, "OnClick")
    T.eq("Compare opens the Other recipes panel on that step", env.otherFor and env.otherFor.recipe, W.SHIRT)
    T.check("nothing in the list offers Use", W.findButton(window, "Use") == nil)
    ui.fire(W.findRow(window, "Shirt"), "OnClick", "LeftButton")
    T.check("not while the step is open: Other recipes does that", W.findRow(window, "Close alternative") == nil)

    -- The opened step's actions.
    ui.fire(button(window, "Recipe details"), "OnClick", "LeftButton")
    T.eq("recipe details of the opened run", env.details and env.details.recipe.name, "Shirt")
    env.otherFor = nil
    ui.fire(button(window, "Other recipes (1)"), "OnClick", "LeftButton")
    T.eq("Other recipes opens the panel on that step", env.otherFor and env.otherFor.recipe, W.SHIRT)
    addon.OtherRecipes = nil
    T.check("Other recipes without the panel: nothing happens", pcall(ui.fire, button(window, "Other recipes (1)"), "OnClick", "LeftButton"))
    ui.fire(W.findRow(window, "Shirt"), "OnClick", "LeftButton")

    -- Use (the Other recipes panel offers it): pin the recipe over the run's
    -- range and plan again at once. An open run's open state moves to its
    -- new recipe: one step stays open.
    local ctx = window:Context()
    open(env, 1)
    local gloves = stageOf("19x Gloves")
    before = #env.recalcs
    ctx.onUseAlternative(gloves, altOf(gloves, W.CAPE))
    T.eq("use on an open run: the open state moves to the new recipe", openKeys(), "craft:3")
    local pins = addon.CharStore:Profession("tailoring").pins
    T.check("use: a pin over the run's exact range", #pins == 1 and pins[1].from == 143 and pins[1].to == 160 and pins[1].recipeId == 3)
    T.eq("use: planned again at once", env.recalcs[#env.recalcs], "recipe pinned")
    T.eq("use: once", #env.recalcs, before + 1)

    -- The planner answers with the pinned recipe in that range.
    local pinned = path()
    pinned.steps[1] = W.step(W.CAPE, 143, 150, 7, 2100, { alternatives = alts })
    pinned.steps[2] = W.step(W.CAPE, 150, 160, 12, 3600)
    pinned.totalCost = 13700
    window:Update(pinned)
    T.eq("use: the run is listed under its new recipe", W.rowTexts(window)[1], "1 | 19x Cape | 57s")
    T.eq("use: still open", openSteps(env), "1")
    local resetRow = W.findRow(window, "Your choice")
    T.check("use: the pinned run offers Reset", resetRow ~= nil and resetRow.button.text == "Reset")
    T.check("use: its Reset at the full size, as the panel's", resetRow.button.height == 22 and resetRow.height >= 26
        and resetRow.button.normalFont == "GameFontNormal", resetRow.button.height .. " on " .. resetRow.height)
    T.check("use: the planner's own choice is now one of its other recipes", W.findButton(window, "Other recipes (1)") ~= nil
        and altOf(stageOf("19x Cape"), W.GLOVES) ~= nil)

    before = #env.recalcs
    ui.fire(resetRow.button, "OnClick", "LeftButton")
    T.eq("reset: the pin is gone", #addon.CharStore:Profession("tailoring").pins, 0)
    T.eq("reset: planned again at once", env.recalcs[#env.recalcs], "pin removed")
    T.eq("reset: once", #env.recalcs, before + 1)
    window:Update(path())
    T.eq("reset: the planner's recipe is back", W.rowTexts(window)[1], "1 | 19x Gloves | 19s")
    T.check("reset: no pinned line", W.findRow(window, "Your choice") == nil)

    -- Use on an opened run that is not the current one: it stays open under
    -- its new recipe.
    local vested = path()
    vested.steps[3] = W.step(VEST, 160, 200, 40, 8000, { alternatives = shirtAlts })
    ui.fire(W.findRow(window, "Shirt"), "OnClick", "LeftButton")
    T.eq("fixture: the Shirt step is the open one", openSteps(env), "2")
    local shirt = stageOf("40x Shirt")
    before = #env.recalcs
    ctx.onUseAlternative(shirt, altOf(shirt, VEST))
    pins = addon.CharStore:Profession("tailoring").pins
    T.check("use on an opened run: a pin over that run's range",
        #pins == 1 and pins[1].from == 160 and pins[1].to == 200 and pins[1].recipeId == 4)
    T.eq("use on an opened run: planned once", #env.recalcs, before + 1)
    T.eq("use on an opened run: only the new recipe is open", openKeys(), "craft:4")
    window:Update(vested)
    T.eq("the run under its new recipe", runRow(window, "Vest"), "40x Vest | 80s")
    T.eq("it is still open", openSteps(env), "2")
    ui.fire(W.findRow(window, "Your choice").button, "OnClick", "LeftButton")
    T.eq("reset there removes that pin", #addon.CharStore:Profession("tailoring").pins, 0)

    -- The planner's recipe back: closed, as the open state went to the Vest.
    window:Update(path())
    T.eq("the planner's recipe is back, closed", openSteps(env), "")
    T.eq("the Vest's key is still the open one", openKeys(), "craft:4")

    -- Use on a closed run with nothing open: it stays closed.
    open(env, 1); open(env, 1)
    T.eq("fixture: nothing open", openKeys(), "")
    ctx.onUseAlternative(stageOf("40x Shirt"), altOf(stageOf("40x Shirt"), VEST))
    T.eq("use on a closed run: a pin", #addon.CharStore:Profession("tailoring").pins, 1)
    T.eq("use on a closed run: nothing is opened", openKeys(), "")
    window:Update(vested)
    T.check("use on a closed run: the run is listed", W.findRow(window, "Vest") ~= nil)
    T.eq("use on a closed run: it stays closed", openSteps(env), "")
    addon.Pins.RemoveAt(addon.CharStore:Profession("tailoring").pins, 160)
    window:Update(path())
    -- Reset takes back every choice of the run, also one that begins inside it.
    addon.Pins.Add(addon.CharStore:Profession("tailoring").pins, 150, 155, 20)
    addon.Pins.Add(addon.CharStore:Profession("tailoring").pins, 158, 160, 20)
    ctx.onResetPin({ from = 143, to = 165, pinned = true, pinnedAt = { 150, 158 } })
    T.eq("reset: every choice of the run", #addon.CharStore:Profession("tailoring").pins, 0)
    open(env, 1)
    ctx.onUseAlternative(stageOf("40x Shirt"), altOf(stageOf("40x Shirt"), VEST))
    T.eq("use on a closed run while another is open: that one stays the open one", openKeys(), "craft:1")
    addon.Pins.RemoveAt(addon.CharStore:Profession("tailoring").pins, 160)
    open(env, 1)

    -- Many other recipes: none of them in the list; the opened step counts
    -- them on its button.
    local many = path()
    local list = {}
    for i = 1, 6 do
        list[i] = { recipe = W.recipe(20 + i, "Alt" .. i, 100, 150, 160, 170), score = i, color = "orange", expectedSkillups = 1, craftCost = 100 }
    end
    many.steps[1].alternatives = list
    many.prices = setmetatable({}, { __index = function() return 100 end })
    window:Update(many)
    open(env, 1)
    T.check("other recipes: none listed in the list", W.findRow(window, "Alt1") == nil and W.findRow(window, "Alt6") == nil)
    T.check("other recipes: counted on the step's button", W.findButton(window, "Other recipes (6)") ~= nil)
    T.check("other recipes: no Show all", W.findRow(window, "Show all") == nil)
    open(env, 1)

    -- Stock: a redraw from the stored path takes it off.
    window:Update(path())
    window.path.inventory = { [101] = 19 }
    window:Refresh()
    T.eq("refresh: stock is taken off the run's cost", W.rowTexts(window)[1], "1 | 19x Gloves | nothing to buy")
end)

-- A close alternative's line wraps rather than cutting its difference: at
-- the window's minimum width a long name with a learn fee takes two lines.
T.section("a close alternative wraps at the minimum width", function()
    local env = W.load("forever")
    local window = env.window
    local leggings = W.recipe(5, "Heavy Scorpid Leggings", 150, 200, 210, 220,
        { unlearned = true, sourceInfo = { type = "ah", price = 9, source = "TSM" } })
    local p = W.path()
    p.prices = { [101] = 100, [102] = 200, [103] = 300, [105] = 200 }
    p.steps[3].alternatives = {
        { recipe = W.SHIRT, score = 1, color = "orange", expectedSkillups = 1 },
        { recipe = leggings, score = 2, color = "orange", expectedSkillups = 1 },
    }
    window:Update(p)
    window.frame.width = window.frame.resizeBounds[1]
    window:Refresh()
    local name = "Close alternative: Heavy Scorpid Leggings"
    local row = W.findRow(window, name)
    T.eq("fixture: a long name with its fee", row and row.desc.text, "Close alternative: Heavy Scorpid Leggings (learn 9c), +9c")
    T.check("it wraps", row.desc.wrap == true and row.text.wordWrap == true)
    T.check("fixture: longer than one line at this width", row.text:GetUnboundedStringWidth() > row.text.width)
    T.check("its text ends before Compare", row.text.width + row.action.width <= row.width, row.text.width .. "+" .. row.action.width)
    -- On screen it takes two lines: the row grows with it.
    row.text.stringHeight = 28
    window:Refresh()
    row = W.findRow(window, name)
    T.check("the row grows with its text", row.height > 20, row.height)
    T.eq("the difference is kept whole", row.text.text:find("+9", 1, true) ~= nil, true)
end)

-- Without the Syndicator addon only the carried bags count; with bank or
-- alt stock asked for, the Shopping tab says so in its first line, on both
-- client families.
for _, family in ipairs({ "forever", "classic" }) do
    T.section(family .. " shopping tab: only the bags count", function()
        local p = family .. ": "
        local env = W.load(family)
        local window, ui = env.window, env.ui
        local LINE = "Only the bags of this character are counted. Install Syndicator to count your bank and alts too."
        window:Update(W.path({ stockMeta = { bagsOnly = true } }))
        ui.fire(window.tabs.buttons[2], "OnClick")
        T.eq(p .. "shopping tab selected", window.tab, "shopping")
        T.check(p .. "the view carries what the scan said", window.view.stockMeta ~= nil and window.view.stockMeta.bagsOnly == true)
        local first = window.list.rows[1]
        T.check(p .. "the line is the first row", first ~= nil and first.desc.text == LINE, first and first.desc.text)
        T.check(p .. "drawn, in grey, wrapping", first.text.text == LINE and first.text.color[1] == 0.7
            and first.desc.wrap == true and first:IsVisible(), first.text.text)
        T.eq(p .. "said once", select(2, (table.concat(W.rowTexts(window), "\n")):gsub(LINE:gsub("%p", "%%%0"), "")), 1)
        -- The Path tab does not say it.
        ui.fire(window.tabs.buttons[1], "OnClick")
        T.check(p .. "not on the Path tab", W.findRow(window, "Only the bags of this character") == nil)
        -- Nothing to say (Syndicator installed, or bank and alts off): no line.
        window:Update(W.path())
        ui.fire(window.tabs.buttons[2], "OnClick")
        T.check(p .. "no meta: no line", W.findRow(window, "Only the bags of this character") == nil)
        -- A refresh that scans again brings it back.
        window:Update(W.path({ stockMeta = { bagsOnly = true } }))
        T.check(p .. "back with the next update", W.findRow(window, "Only the bags of this character") ~= nil)
    end)
end

T.section("shopping tab", function()
    local env = W.load("forever")
    local window, ui, addon = env.window, env.ui, env.addon
    local function row(itemId, name, need, have, toBuy, extra)
        local r = { itemId = itemId, name = name, icon = "icon", need = need, have = have, inBags = have, sources = {},
            toBuy = toBuy, unitPrice = 100, cost = toBuy * 100, craftable = false, crafted = false, firstUsedAtSkill = 1 }
        for k, v in pairs(extra or {}) do r[k] = v end
        return r
    end
    -- The account of the whole path, as the planner works it out.
    local missing
    local function account()
        env.account = { missing = missing, reagents = missing.buyTotal, recipes = missing.recipeCosts,
            spend = missing.buyTotal + missing.recipeCosts, sale = 0, net = missing.buyTotal + missing.recipeCosts }
    end
    local function fresh()
        missing = {
            fromBank = { { itemId = 101, name = "Wool", icon = "icon", have = 40, missing = 40, purpose = "for bolts" } },
            fromMail = {}, fromAuctions = {}, fromGuildBank = {},
            fromAlts = { { itemId = 101, name = "Wool", icon = "icon", have = 20, missing = 20,
                characters = { { name = "Bankalt-Realm", count = 20 } } } },
            toCraft = {}, fromAH = {}, recipeCosts = 350,
            recipeRows = { { recipe = W.CAPE, name = "Cape", cost = 350, sourceInfo = { type = "vendor", cost = 350 } } },
            rows = {
                row(101, "Wool", 260, 100, 160),
                row(102, "Bolt", 55, 0, 0, { craftable = true, crafted = true, craftRecipeName = "Bolt of Wool", craftQuantity = 55,
                    children = { { itemId = 101, name = "Wool", need = 165 } } }),
                row(103, "Thread", 96, 12, 84, { isVendor = true, priceSource = "Vendor", craftable = false }),
                row(104, "Dye", 12, 12, 0),
                row(105, "Bar", 5, 0, 5, { craftable = true, choice = "buy" }),
                row(106, "Dust", 4, 0, 4, { unpriced = true, unitPrice = nil, cost = 0 }),
            },
            buyTotal = 16000 + 8400 + 500,
        }
        account()
    end
    fresh()
    window:Update(W.path())
    ui.fire(window.tabs.buttons[2], "OnClick")
    T.eq("shopping tab selected", window.tab, "shopping")

    -- The bank row's tooltip says what is in the bank.
    ui.fire(W.findRow(window, "From bank"), "OnEnter")
    T.check("the bank row's tooltip", ui.tooltip:Text():find("In bank: 40 | Grab:", 1, true) ~= nil, ui.tooltip:Text())
    local call = env.accountCalls[#env.accountCalls]
    T.eq("the list is the whole path's: every craft run", #call.steps, 2)
    T.eq("from the runs' quantities", call.steps[1].quantity, 19)
    T.check("with the path's stock and prices", call.inventory == window.path.inventory and call.prices == window.path.prices)
    T.check("the view's list is the account's", window.view.missing == missing)

    local rows = W.rowTexts(window)
    T.eq("collect first frame", rows[1], "Collect first")
    T.eq("from bank, with its purpose", rows[2], "From bank | 40x Wool |cFF888888(for bolts)|r")
    T.eq("from alts, with the character", rows[3], "From alts | 20x Wool |cFF888888(Bankalt:20)|r")
    T.eq("then the Buy frame, its total at its head", rows[4], "Buy | 2g 49s")
    T.eq("table header", rows[5], "Reagent | Need,Have,Buy,Cost")
    T.eq("to buy, the dearest first", rows[6], "Wool | 260,100,160,1g 60s")
    T.eq("under it, the steps it is for", rows[7], "for step [1], to make Bolt")
    T.check("drawn as a low sub-line", window.list.rows[7].desc.note == true and window.list.rows[7].height == 14)
    T.eq("its badge drawn after the text", window.list.rows[7].badges[1].text.text, "1")
    T.eq("a vendor reagent", rows[8], "Thread | 96,12,84,84s")
    T.eq("the cheapest of those to buy", rows[9], "Bar | 5,0,5,5s")
    T.eq("then a crafted reagent: nothing to buy", rows[10], "Bolt | 55,0,-,")
    T.eq("the step it is for", rows[11], "for step [2]")
    T.eq("its sub-reagent indented beneath", rows[12], "Wool | 165,,,")
    T.eq("then the owned reagents under their title", rows[13], "You already have")
    T.eq("an owned reagent: a tick for its Buy", rows[14], "Dye | 12,12," .. addon.GuideViews.TICK .. ",-")
    T.eq("a reagent with no auction price: a frame of its own", rows[15], "Get yourself (no auction price)")
    T.eq("in it, the reagent, its Cost cell empty", rows[16], "Dust | 4,0,4,")
    T.eq("then the Learn frame, its total at its head", rows[17], "Learn | 3s 50c")
    T.eq("a recipe with its price", rows[18], "Cape | ,,,3s 50c")
    T.eq("under it, where it comes from (no step of the path uses it)", rows[19], "vendor")
    T.eq("nothing else", #rows, 19)
    T.eq("vendor mark", W.findRow(window, "Thread").mark.text, "vendor")
    -- Three frames, each its own card.
    local cards = {}
    for _, card in ipairs(window.list.cards) do cards[#cards + 1] = card.key .. ":" .. (card.last - card.first + 1) end
    T.eq("four frames, every row of a group in its own", table.concat(cards, ","), "collect:3,buy:11,getself:2,learn:3")
    T.eq("the frames' heads", W.findGroup(window, "Collect first").desc.icon .. " " .. W.findGroup(window, "Buy").desc.icon
        .. " " .. W.findGroup(window, "Learn").desc.icon, addon.GuideViews.ICON_COLLECT .. " " .. addon.GuideViews.ICON_BUY
        .. " " .. addon.GuideViews.ICON_LEARN)
    T.check("no sum rows", W.findRow(window, "Reagents to buy") == nil and W.findRow(window, "Recipes") == nil)

    -- The cost above it is the list added up: its two parts are the two
    -- frames' totals.
    local cost = W.costTexts(window)
    T.eq("cost: the two totals of the list", cost[1], "You spend | 2g 52s 50c | reagents 2g 49s | recipes 3s 50c | excluding gaps")
    T.eq("cost: reagents is Buy's total", "reagents " .. W.plain(W.findGroup(window, "Buy").right.text),
        (cost[1]:match("| (reagents [^|]-) |")))
    T.eq("cost: recipes is Learn's total", "recipes " .. W.plain(W.findGroup(window, "Learn").right.text),
        (cost[1]:match("| (recipes [^|]-) |")))
    T.eq("cost: a reagent without a price is said", cost[2], "Not counted: 4 Dust (no auction price)")

    -- The craft / buy buttons and the hide-owned filter are advanced controls:
    -- without More options the filter does not act, and only a reagent with
    -- a choice the player made (Bar, bought by choice) keeps its button.
    local function hasButton(name)
        local button = W.findRow(window, name).button
        return button ~= nil and button.shown ~= false
    end
    T.check("no craft / buy button without More options on an automatic reagent", not hasButton("Bolt"))
    T.check("a choice made keeps its button without More options", hasButton("Bar"))
    T.check("no hide-owned box either", not window.hideOwnedBox.frame:IsVisible())
    addon.CharStore:Get().hideOwned = true
    window:Refresh()
    T.check("hide what I have does not act then", W.findRow(window, "Dye") ~= nil)
    addon.CharStore:Get().hideOwned = nil
    ui.fire(window.moreBtn, "OnClick")
    T.check("More options: the hide-owned box is there", window.hideOwnedBox.frame:IsVisible())
    T.eq("crafted: the button says so", W.findRow(window, "Bolt").button.text, "I craft it")
    T.eq("bought by choice: the button says so", W.findRow(window, "Bar").button.text, "I buy it")
    T.check("no button on a reagent the character cannot make", not hasButton("Thread"))

    -- Craft / buy choice: stored per character, redrawn at once, no new path;
    -- the offer of green recipes is worked out again.
    local reconsidered = 0
    addon.ReconsiderGreenOffers = function() reconsidered = reconsidered + 1 end
    local recalcs, accounts = #env.recalcs, #env.accountCalls
    ui.fire(W.findRow(window, "Bolt").button, "OnClick", "LeftButton")
    T.eq("click on a crafted reagent chooses buy", addon.CharStore:Get().craftChoices[102], "buy")
    ui.fire(W.findRow(window, "Bar").button, "OnClick", "LeftButton")
    T.eq("click on a bought reagent chooses craft", addon.CharStore:Get().craftChoices[105], "craft")
    ui.fire(W.findRow(window, "Bar").button, "OnClick", "RightButton")
    T.check("right-click goes back to automatic", addon.CharStore:Get().craftChoices[105] == nil)
    T.eq("each lets the offer be worked out again", reconsidered, 3)
    T.eq("the path is not planned again", #env.recalcs, recalcs)
    T.eq("the list and the cost are worked out again each time", #env.accountCalls, accounts + 3)

    -- Hide what I have
    ui.fire(W.findRow(window, "Thread"), "OnEnter")
    T.check("row tooltip: need, have and buy", ui.tooltip:Text():find("Need: 96 | Have: 12 | Buy: 84", 1, true) ~= nil, ui.tooltip:Text())
    window.hideOwnedBox.frame.checked = true
    ui.fire(window.hideOwnedBox.frame, "OnClick")
    T.check("hide what I have: owned rows go", W.findRow(window, "Dye") == nil)
    T.check("hide what I have: and their title", W.findRow(window, "You already have") == nil)
    T.check("hide what I have: crafted rows stay", W.findRow(window, "Bolt") ~= nil)
    T.check("hide what I have: remembered for the character", addon.CharStore:Get().hideOwned == true)
    ui.fire(window.moreBtn, "OnClick")
    T.check("More options off: the filter stops acting with its box", W.findRow(window, "Dye") ~= nil)
    ui.fire(window.moreBtn, "OnClick")
    T.check("More options on: the saved choice is back", W.findRow(window, "Dye") == nil and window.hideOwnedBox:GetChecked())
    window.hideOwnedBox.frame.checked = false
    ui.fire(window.hideOwnedBox.frame, "OnClick")
    T.check("hide what I have: off again", W.findRow(window, "Dye") ~= nil and W.findRow(window, "You already have") ~= nil)
    T.check("hide what I have: unticked is stored as no choice", addon.CharStore:Get().hideOwned == nil)

    -- Spare crafts reach the list.
    addon.db.profile.useMargin = true
    window:Refresh()
    T.eq("spare crafts: the larger counts go to the list", env.accountCalls[#env.accountCalls].steps[1].quantity, 22)
    addon.db.profile.useMargin = false

    -- Nothing to buy
    missing = { fromBank = {}, fromMail = {}, fromAuctions = {}, fromGuildBank = {}, fromAlts = {}, toCraft = {}, fromAH = {},
        recipeCosts = 0, recipeRows = {}, rows = { row(104, "Dye", 12, 12, 0) }, buyTotal = 0 }
    account()
    window:Render()
    T.eq("nothing to buy: said at the Buy frame's head", W.rowTexts(window)[1], "Buy | nothing to buy")
    T.eq("in green", table.concat(W.findGroup(window, "Buy").right.color, ",", 1, 3), "0.4,1,0.4")
    T.eq("no reagent left to buy says so", W.rowTexts(window)[2], "No reagents left to buy.")
    T.eq("and the cost is at nothing", W.costTexts(window)[1], "You spend | 0c | excluding gaps")
    T.eq("no recipe to learn: no Learn frame", W.findGroup(window, "Learn"), nil)
    missing.rows = {}
    window:Render()
    T.eq("no reagents at all", W.rowTexts(window)[2], "No reagents needed in this path.")

    -- A stock change redraws the list.
    fresh()
    local before = #env.accountCalls
    window.path.inventory = { [101] = 1 }
    window:Refresh()
    T.eq("stock refresh works the list out again", #env.accountCalls, before + 1)

    -- The merchant panel buys from the whole path's list.
    env.stock, env.stockSources = { [101] = 7 }, { [101] = { bags = 7 } }
    env.stockMeta = { bagsOnly = true }
    local merchantRows, name = window:MerchantRows()
    T.check("merchant rows: what the scan says is refreshed with the stock", window.shoppingPath.stockMeta == env.stockMeta)
    env.stockMeta = nil
    T.check("merchant rows: the whole path's shopping rows", merchantRows == missing.rows)
    T.eq("merchant rows: named after the profession", name, "Tailoring")
    T.eq("merchant rows: every craft run", #env.accountCalls[#env.accountCalls].steps, 2)
    T.check("merchant rows: from the stock as it is now", env.accountCalls[#env.accountCalls].inventory == env.stock)
end)

-- The receipt is built from the shopping list of the whole path, so every
-- view carries the account of it (what is spent, what comes back, the net).
T.section("the view carries the account", function()
    local env = W.load("forever")
    local window, addon = env.window, env.addon

    -- The merchant panel's list needs no frame, and there is none before a
    -- path was shown.
    T.check("no path shown yet: no merchant rows", window:MerchantRows() == nil)
    window.mode = "live"
    window:SetPath(W.path())
    local early, earlyName = window:MerchantRows()
    T.check("a path was taken: its rows, with no frame built", type(early) == "table" and earlyName == "Tailoring" and window.frame == nil)
    window:SetPath(nil)
    window.mode = nil

    env.account = { missing = { rows = {}, recipeRows = {}, buyTotal = 5000, recipeCosts = 300 },
        reagents = 5000, recipes = 300, spend = 5300, sale = 450, net = 4850 }
    env.stockSaves = 1200
    env.saleLoading = 2
    local sale = { mode = "vendor", values = { [1] = 45 }, sources = { [1] = "vendor" }, rank = {}, loading = 5, loadingItems = {} }
    local path = W.path({ sale = sale, inventory = { [101] = 3 }, sourceBreakdown = { [101] = { bags = 3 } } })
    window:Update(path)

    local before, savings = #env.accountCalls, #env.savingCalls
    window:Refresh()
    T.eq("worked out once per redraw", #env.accountCalls, before + 1)
    T.eq("and what the stock saves once", #env.savingCalls, savings + 1)
    local view, call, saving = window.view, env.accountCalls[#env.accountCalls], env.savingCalls[#env.savingCalls]
    T.eq("from every craft run of the path", #call.steps, 2)
    T.eq("with the runs' quantities", call.steps[1].quantity, 19)
    T.check("with the path's stock, where it is, its prices and what its crafts sell for",
        call.inventory == path.inventory and call.breakdown == path.sourceBreakdown
        and call.prices == path.prices and call.saleValues == sale.values)
    T.eq("the view carries it", view.account.spend, 5300)
    T.eq("the net with it", view.account.net, 4850)
    T.eq("and what the owned stock saves", view.account.stockSaves, 1200)
    T.check("its shopping list is the view's", view.missing == view.account.missing)
    T.check("the saving is asked for the same steps, prices and amount",
        saving.steps == call.steps and saving.prices == path.prices and saving.spend == 5300)
    T.check("the path's sale values are on the view", view.sale == sale)
    T.eq("with how many are still loading now, not when the path was built", view.saleLoading, 2)
    T.eq("more options are off by default", view.advanced, false)
    addon.db.profile.showAdvanced = true
    window:Refresh()
    T.eq("more options follow the setting", window.view.advanced, true)
    addon.db.profile.showAdvanced = false
    T.check("no range is left on the view", view.bracket == nil and view.rangeStages == nil and view.rangeLabel == nil
        and view.selectedStage == nil)

    addon.db.profile.useMargin = true
    window:Refresh()
    T.eq("margin: the larger counts are accounted", env.accountCalls[#env.accountCalls].steps[1].quantity, 22)
    addon.db.profile.useMargin = false

    -- The arrow tooltip's view of the open profession has it too.
    addon.Pathfinder.currentPath = path
    before = #env.accountCalls
    local live = window:LiveView()
    T.eq("the arrow tooltip's view: worked out once", #env.accountCalls, before + 1)
    T.check("and carried, with the sale values", live.account.net == 4850 and live.account.stockSaves == 1200
        and live.sale == sale and live.saleLoading == 2)
    T.check("it does not share the window's opened rows", live.expanded ~= window.expanded and next(live.expanded) == nil)

    -- A path planned without sale values: none are handed on.
    window:Update(W.path())
    T.check("no sale values: nothing counted as sold",
        env.accountCalls[#env.accountCalls].saleValues == nil and window.view.sale == nil)
    T.eq("what is still loading is counted now, whatever the path carries", window.view.saleLoading, 2)

    -- No path, no account.
    T.check("no path: no account", window:BuildView(nil, "live").account == nil)
end)

T.section("states", function()
    local env = W.load("forever")
    local window, ui, addon = env.window, env.ui, env.addon

    -- The setting that turns the window off.
    addon.db.profile.openWithProfession = false
    window:Update(W.path())
    T.check("turned off: not built, not shown", window.frame == nil)
    T.check("turned off: the path is still kept for the shopping list", window.path ~= nil)
    addon.db.profile.openWithProfession = true

    window:Update(W.path())
    local frame = window.frame

    -- Notice
    window:ShowNotice("No recipe data for Engineering yet.")
    T.check("notice: shown", frame.shown and frame.showsNotice == true)
    T.eq("notice: one row with the text", W.rowTexts(window)[1], "No recipe data for Engineering yet.")
    T.check("notice: nothing of the header is left", not window.moreBtn.shown and not window.optionsFrame.shown
        and not window.targetRow.shown and not window.costBlock.shown and not window.optionsFrame.shown and not window.searchBox.frame:IsVisible() and not window.hideOwnedBox.frame:IsVisible())
    T.eq("notice: plain title", frame.title.text, "LazyProf")
    T.eq("notice: no status", window.status.text, "")
    T.eq("notice: no cost", #W.costTexts(window), 0)
    T.eq("notice: the list starts right under the title", stacked(window), "")
    window:Update(W.path())
    T.check("a path replaces the notice", window.targetRow.shown and window.costBlock.shown and window.moreBtn.shown
        and frame.showsNotice == nil)

    -- The next recipe is unlearned and the profession window hides unlearned
    -- recipes: its step says so.
    env.hidden = true
    local unlearned = W.recipe(9, "Boots", 100, 150, 160, 170, { unlearned = true, sourceInfo = { type = "trainer", cost = 100 } })
    local function unlearnedPath()
        return W.path({ steps = { W.step(unlearned, 143, 160, 19, 2000) }, gaps = {}, totalCost = 2000,
            prices = { [109] = 100 } })
    end
    window:Update(unlearnedPath())
    local rows = W.rowTexts(window)
    T.eq("the run that is next", rows[1], "1 | 19x Boots | 19s")
    T.eq("what has to be done first, under it", rows[2], "Learn first: trainer | 1s")
    T.check("that line is the step's learn strip", window.list.rows[2].desc.box == "learn"
        and window.list.rows[2].box.shown and window.list.rows[2].box.style == "learn")
    T.check("the filter hint is in the step", W.findRow(window, "hides unlearned recipes") ~= nil
        and W.findRow(window, "hides unlearned recipes").desc.card == "step:1")
    env.hidden = false
    window:Update(unlearnedPath())
    T.check("no hint when the filter shows unlearned recipes", W.findRow(window, "hides unlearned recipes") == nil)
    window:Update(W.path())

    -- Close button: stays closed until the profession window reopens.
    ui.fire(frame.closeBtn, "OnClick")
    T.check("close: hidden", not frame.shown and frame.userClosed == true)
    window:Update(W.path())
    T.check("close: an update does not bring it back", not frame.shown)
    env.shell:ResetClosed()
    window:Update(W.path())
    T.check("close: shown again after the profession window reopened", frame.shown)

    -- Profession window closed.
    window:OnProfessionClosed()
    T.check("profession closed: hidden", not frame.shown)
    window:Update(W.path())

    -- Combat
    ui.combat = true
    ui.event("PLAYER_REGEN_DISABLED")
    T.check("combat: hidden", not frame.shown)
    window:Update(W.path())
    T.check("combat: an update during combat does not show it", not frame.shown)
    ui.combat = false
    ui.event("PLAYER_REGEN_ENABLED")
    T.check("combat over: shown again", frame.shown)

    ui.combat = true
    ui.event("PLAYER_REGEN_DISABLED")
    env.open = false
    ui.combat = false
    ui.event("PLAYER_REGEN_ENABLED")
    T.check("combat over, profession window gone: stays hidden", not frame.shown)
    env.open = true
    window:Update(W.path())

    ui.fire(frame.closeBtn, "OnClick")
    ui.combat = true
    ui.event("PLAYER_REGEN_DISABLED")
    ui.combat = false
    ui.event("PLAYER_REGEN_ENABLED")
    T.check("combat over, closed by the player: stays closed", not frame.shown)
    env.shell:ResetClosed()
    window:Update(W.path())

    -- A size saved by a build that allowed a smaller window is raised to the
    -- minimum when the window takes it.
    addon.db.profile.panelSizes.guide = { width = 500, height = 360 }
    env.shell:ResetClosed()
    window.sized = nil
    window:Update(W.path())
    T.eq("a saved size under the minimum: the height is raised", frame.height, 660)
    T.eq("a saved size under the minimum: the width it had is kept", frame.width, 500)
    addon.db.profile.panelSizes.guide = { width = 300, height = 700 }
    window.sized = nil
    window:Update(W.path())
    T.eq("a saved width under the minimum is raised too", frame.width .. "x" .. frame.height, "460x700")
    addon.db.profile.panelSizes.guide = nil
    window.sized = nil
    -- Docked beside a low profession window, the default height is the
    -- minimum; beside one between the minimum and 700, as tall as it; beside
    -- a taller one, 700.
    env.anchor.height = 300
    window:Update(W.path())
    T.eq("a low profession window: the window is as tall as its minimum", frame.height, 660)
    env.anchor.height = 690
    window.sized = nil
    window:Update(W.path())
    T.eq("a profession window of 690: as tall as it", frame.height, 690)
    env.anchor.height = 952
    window.sized = nil
    window:Update(W.path())
    T.eq("a tall profession window: 700", frame.height, 700)
    env.anchor.height = 500
    window.sized = nil
    window:Update(W.path())

    -- Size and reset
    frame.width, frame.height = 500, 600
    ui.fire(window.resizeGrip, "OnMouseUp")
    T.eq("resize: size saved", addon.db.profile.panelSizes.guide.width, 500)
    T.eq("resize: rows follow the new width", window.list.width, 500 - 44)
    frame.left, frame.top = 300, 700
    ui.fire(frame, "OnDragStop")
    T.eq("drag: position saved", addon.db.profile.panelPositions.guide.x, 300)
    env.shell:ResetPositions()
    T.check("reset: saved spot and size forgotten",
        addon.db.profile.panelPositions.guide == nil and addon.db.profile.panelSizes.guide == nil)
    T.eq("reset: default width back", frame.width, 560)
    local pt = frame.points[#frame.points]
    T.check("reset: docked again", pt[2] == env.anchor)

    -- Tab memory
    window:SelectTab("shopping", true)
    T.eq("tab chosen by the player is remembered for the character",
        addon.CharStore:Get().lastTab, "shopping")
    addon.CharStore:Get().lastTab = "no-such-tab"
    window:SelectTab(addon.CharStore:Get().lastTab)
    T.eq("an unknown saved tab falls back to the first", window.tab, "path")

    -- Nothing left
    window:Update(W.path({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true, actualSkill = 300, currentSkill = 300 }))
    T.eq("nothing left: message instead of rows", W.rowTexts(window)[1], "Nothing left: Tailoring is at its cap of 300.")
end)

-- The tabs "Guide" and "Steps" became "Path": a tab saved under an old name
-- opens it.
for _, saved in ipairs({ "guide", "steps", "shopping" }) do
    T.section("saved tab " .. saved, function()
        local env = W.load("forever")
        env.addon.CharStore:Get().lastTab = saved
        env.window:Update(W.path())
        T.eq("saved '" .. saved .. "' opens", env.window.tab, saved == "shopping" and "shopping" or "path")
        T.eq("with its tab button selected", env.window.tabs:GetSelected(), saved == "shopping" and 2 or 1)
    end)
end

T.section("learn and rank steps", function()
    local env = W.load("forever")
    local window, ui, addon = env.window, env.ui, env.addon
    env.cap = 150
    local boots = W.recipe(9, "Boots", 150, 200, 210, 220, { unlearned = true, sourceInfo = { type = "vendor", cost = 1500 } })
    local function path()
        return W.path({
            steps = { W.step(W.GLOVES, 143, 150, 7, 700), W.step(W.GLOVES, 150, 152, 3, 300),
                      W.step(boots, 152, 225, 73, 73 * 100 + 1500), W.step(boots, 225, 300, 75, 7500) },
            gaps = {}, totalCost = 700 + 300 + 8800 + 7500, complete = true,
            prices = { [101] = 100, [109] = 100 },
        })
    end
    window:Update(path())
    T.eq("status shows the live cap", window.status.text, "Skill 143 / 150")

    -- Every run closed (nothing is open until the player opens it).
    local rows = W.rowTexts(window)
    T.eq("craft up to the cap", rows[1], "1 | 7x Gloves | 7s")
    T.eq("the rank step at the cap, a frame of its own", rows[3], "Train the next rank before 150")
    T.check("without a number", window.list.rows[3].desc.badge == nil and window.list.rows[3].desc.card ~= nil)
    T.eq("the crossing fragment starts the next run", rows[4], "2 | 3x Gloves | 3s")
    T.eq("the run of a recipe still to learn costs its reagents only", rows[6], "3 | 73x Boots | 73s")
    T.eq("learning it is a strip in the step, with the fee", rows[7], "Learn first: vendor | 15s")
    T.check("as a learn strip", window.list.rows[7].desc.box == "learn" and window.list.rows[7].desc.card == "step:3")
    T.eq("then what the run uses", window.list.rows[8].desc.kind, "chips")
    T.eq("the next cap", rows[9], "Train the next rank before 225")
    T.eq("the run after it", rows[10], "4 | 75x Boots | 75s")
    T.eq("nothing else but its reagents and the hint", #rows, 12)

    -- The rank row's tooltip is the rank sentence.
    ui.fire(W.findRow(window, "Train the next rank before 150"), "OnEnter")
    T.check("rank row: the cap the client reports is called yours", ui.tooltip:Text():find(
        "Your cap is 150. Train the next rank at a Tailoring trainer before you reach 150.", 1, true) ~= nil, ui.tooltip:Text())
    ui.fire(W.findRow(window, "Train the next rank before 225"), "OnEnter")
    T.check("rank row: a later cap is not", ui.tooltip:Text():find(
        "Skill cap 225: train the next rank at a Tailoring trainer before you reach 225.", 1, true) ~= nil, ui.tooltip:Text())

    -- A recipe split by a rank step: two runs, one key; only the run
    -- clicked opens.
    open(env, 4)
    T.eq("split recipe: the second run opens alone", openSteps(env), "4")
    T.eq("split recipe: its place is kept", window.expanded["craft:9"], 2)
    open(env, 3)
    T.eq("split recipe: then the first alone", openSteps(env), "3")
    open(env, 3)
    T.eq("split recipe: closed again", openSteps(env), "")
    -- Use moves the open state to the new recipe and keeps the place.
    open(env, 4)
    window:Context().onUseAlternative(stepRow(window, 4).desc.stage, { recipe = W.CAPE })
    T.eq("use on the second run: its place goes with it", window.expanded["craft:3"], 2)
    T.eq("use on the second run: the only key", window.expanded["craft:9"], nil)
    addon.Pins.RemoveAt(addon.CharStore:Profession("tailoring").pins, 225)
    open(env, 4)
    open(env, 4)

    -- An opened run of a recipe still to learn says how to learn it.
    ui.fire(W.findRow(window, "Boots"), "OnClick", "LeftButton")
    T.eq("learn: only the run clicked is open", openSteps(env), "3")
    T.check("learn: source kind", W.findRow(window, "Sold by a vendor.") ~= nil)
    T.check("learn: fee", W.findRow(window, "Cost: 15s") ~= nil)
    T.check("learn: required skill", W.findRow(window, "Requires skill 150") ~= nil)
    ui.fire(button(window, "Recipe details"), "OnClick", "LeftButton")
    T.eq("learn: recipe details offered", env.details.recipe.name, "Boots")
    ui.fire(W.findRow(window, "Boots"), "OnClick", "LeftButton")

    -- Cap already at the top: no rank steps.
    env.cap = 300
    window:Update(path())
    T.check("cap trained: no rank rows", W.findRow(window, "Train the next rank") == nil)
    -- Cap unknown: no rank steps either, and no cap in the status line.
    env.cap = nil
    window:Update(path())
    T.check("cap unknown: no rank rows", W.findRow(window, "Train the next rank") == nil)
    T.eq("cap unknown: status without a cap", window.status.text, "Skill 143")
end)

T.section("planning mode", function()
    local env = W.load("forever", { "Modules/UI/ProfessionBrowser.lua" })
    local window, ui, addon = env.window, env.ui, env.addon
    local function anchoredTo(frame)
        local pt = window.frame.points[#window.frame.points]
        return pt and pt[2] == frame
    end

    -- Opened with no profession window: undocked, on any profession.
    env.open = false
    window:OpenPlanning("tailoring")
    local frame = window.frame
    T.check("planning: shown", frame ~= nil and frame.shown)
    T.eq("planning: mode", window.mode, "planning")
    T.check("planning: not docked to the profession window", anchoredTo(UIParent))
    T.check("planning: Escape closes it", escapeCloses())
    T.eq("planning: title", frame.title.text, "LazyProf - Tailoring")
    T.eq("planning: status of a profession not learned", window.status.text, "Not learned yet - planned from skill 1")
    T.check("planning: profession picker shown without More options", window.planRow.shown
        and window.professionDropdown.frame:IsVisible() and not window.optionsFrame.shown)
    T.eq("planning: picker names the profession", window.professionDropdown.button.overrideText, "Tailoring")
    T.eq("planning: the header's blocks", stacked(window), "planRow,targetRow,costBlock,nextBlock,listTitle")
    T.eq("planning: the path is the planner's for that profession", env.planCalls[1].key, "tailoring")
    T.check("planning: tabs work as when docked", W.findRow(window, "7x Gloves") ~= nil
        and W.findRow(window, "7x Gloves").desc.kind == "step")
    T.eq("planning: the list title", window.listTitle.title.text .. " | " .. window.listTitle.right.text, "Your plan | 2 recipes, 59 crafts")
    T.eq("planning: a profession not learned is planned from 1", window.slider.frame.min .. "-" .. window.slider.frame.max, "1-300")

    -- The picker lists professions that have data and opens the chosen one.
    local root = fakeui.openMenu(window.professionDropdown.button)
    local names = {}
    for _, radio in ipairs(root.radios) do names[#names + 1] = radio.text end
    T.eq("picker: professions with recipe data, by name", table.concat(names, ","), "Alchemy,Tailoring")
    root.radios[1].setSelected()
    T.eq("picker: another profession is planned", env.planCalls[#env.planCalls].key, "alchemy")
    T.eq("picker: and shown", frame.title.text, "LazyProf - Alchemy")

    -- "Plan from skill 1" is an advanced control: behind More options, and
    -- only for a profession the character has.
    T.check("what-if: not on screen without More options", not window.fromOneBox.frame:IsVisible())
    ui.fire(window.moreBtn, "OnClick")
    T.eq("planning with More options: the header's blocks", stacked(window), "optionsFrame,planRow,targetRow,costBlock,nextBlock,listTitle")
    T.check("what-if: none for a profession not learned", not window.fromOneBox.frame:IsVisible())
    env.playerSkill, env.playerCap = 143, 150
    window:OpenPlanning("tailoring")
    T.eq("learned: status with the cap the client reports", window.status.text, "Skill 143 / 150")
    T.check("learned: what-if offered, off", window.fromOneBox.frame:IsVisible() and not window.fromOneBox:GetChecked())
    T.eq("rows in planning", optionKeys(window), "margin,selling,fromOne,search")
    T.eq("planning: the what-if's label", optionLabels(window), "Spare crafts,Selling crafts to,What if,Find a recipe")
    T.eq("learned: the slider starts at the real skill", window.slider.frame.min, 143)
    window.fromOneBox.frame.checked = true
    ui.fire(window.fromOneBox.frame, "OnClick")
    T.check("what-if: remembered for the character and profession", addon.CharStore:Get().planFromOne.tailoring == true)
    T.check("what-if: planned again from 1", env.planCalls[#env.planCalls].opts.planFromOne == true)
    T.eq("what-if: status says so", window.status.text, "Skill 143 / 150 - planned from skill 1")
    T.eq("what-if: the slider still starts at the real skill", window.slider.frame.min, 143)
    window.fromOneBox.frame.checked = false
    ui.fire(window.fromOneBox.frame, "OnClick")
    T.check("what-if: off again", env.planCalls[#env.planCalls].opts.planFromOne == false)

    -- Header controls plan the shown profession, not the open one.
    local plans, recalcs = #env.planCalls, #env.recalcs
    window.targetInput.frame.focused = true
    window.targetInput.frame.text = "225"
    ui.fire(window.targetInput.frame, "OnEnterPressed")
    T.eq("target: planning is planned again", #env.planCalls, plans + 1)
    T.eq("target: the live planner is not asked", #env.recalcs, recalcs)
    ui.fire(window.slider.frame, "OnMouseDown", "LeftButton")
    ui.slide(window.slider.frame, 200)
    T.eq("slider: dragging plans nothing", #env.planCalls, plans + 1)
    ui.fire(window.slider.frame, "OnMouseUp", "LeftButton")
    T.eq("slider: letting go plans planning again", #env.planCalls, plans + 2)
    fakeui.openMenu(window.sellingDropdown.button).radios[3].setSelected()
    T.eq("selling: planning is planned again", #env.planCalls, plans + 3)
    T.eq("none of them asked the live planner", #env.recalcs, recalcs)
    ui.fire(window.moreBtn, "OnClick")

    -- Its own saved spot.
    frame.left, frame.top = 500, 800
    ui.fire(frame, "OnDragStop")
    T.check("planning keeps its own saved spot", addon.db.profile.panelPositions.guidePlanning ~= nil
        and addon.db.profile.panelPositions.guide == nil)

    -- A profession window opens: the window docks; when it closes, planning is back.
    env.open = true
    window:OnProfessionOpened()
    window:Update(W.path({ profession = "Alchemy", professionKey = "alchemy" }))
    T.eq("dock: live mode", window.mode, "live")
    T.eq("dock: shows the open profession", frame.title.text, "LazyProf - Alchemy")
    T.check("dock: beside the profession window", anchoredTo(env.anchor))
    T.check("dock: Escape closes it", escapeCloses())
    T.check("dock: no profession picker", not window.planRow.shown)
    env.open = false
    window:OnProfessionClosed()
    T.eq("undock: back to planning", window.mode, "planning")
    T.eq("undock: on the profession it had", frame.title.text, "LazyProf - Tailoring")
    T.check("undock: shown, undocked, Escape closes again", frame.shown and escapeCloses())
    T.check("undock: at its own saved spot", frame.points[#frame.points][4] == 500)

    -- Planning opened on top of an open profession window stays put.
    env.open = true
    window:Update(W.path())
    T.eq("on top: a live path does not take the window", window.mode, "planning")
    T.check("on top: but is kept", window.livePath ~= nil)
    window:OnProfessionClosed()
    T.check("on top: closing the profession window leaves planning", frame.shown and window.mode == "planning")

    -- Closing planning.
    env.open = false
    ui.fire(frame.closeBtn, "OnClick")
    T.check("close button: hidden, no planning view left", not frame.shown and window.planning == nil)
    T.check("closing planning closes its recipe details", env.calls[#env.calls] == "detailsHide")
    window:OpenPlanning("tailoring")
    T.check("reopened after a close", frame.shown)
    -- The whole interface hidden (the frame itself stays "shown"): planning is kept.
    ui.fire(frame, "OnHide")
    T.check("hiding the whole interface does not close planning", window.planning ~= nil)
    frame:Hide()   -- what Escape does
    T.check("Escape closes planning", window.planning == nil and window.mode ~= "planning")

    -- Closing planning while a profession window is open: the window is that
    -- window's again, closed until it is opened again.
    env.open = true
    window:Update(W.path())
    window:OpenPlanning("alchemy")
    ui.fire(frame.closeBtn, "OnClick")
    T.check("closed over an open profession window: hidden", not frame.shown and window.mode == "live")
    window:Update(W.path())
    T.check("and stays closed on the next live update", not frame.shown)
    env.shell:ResetClosed()
    window:Update(W.path())
    T.check("until the profession window is opened again", frame.shown and anchoredTo(env.anchor))
    window:OnProfessionClosed()
    T.check("no planning to return to: hidden", not frame.shown)

    -- Combat
    env.open = false
    window:OpenPlanning("tailoring")
    ui.event("PLAYER_REGEN_DISABLED")
    ui.combat = true
    T.check("combat: planning hides but is not closed", not frame.shown and window.planning ~= nil)
    T.check("combat: counts as shown for the panels it owns", window:IsPlanningShown())
    window:OpenPlanning("alchemy")
    T.eq("combat: cannot be opened on another profession", window.planning.profKey, "tailoring")
    ui.combat = false
    ui.event("PLAYER_REGEN_ENABLED")
    T.check("combat over: planning is back", frame.shown and window.mode == "planning")

    -- A profession with no recipe data.
    window:OpenPlanning("mining")
    T.eq("no data: says so", W.rowTexts(window)[1], "No recipe data for Mining yet.")
    T.check("no data: the picker stays usable", window.planRow.shown and window.professionDropdown.frame:IsVisible())
    T.check("no data: nothing else of the header is left", not window.moreBtn.shown and not window.optionsFrame.shown
        and not window.targetRow.shown and not window.costBlock.shown)
    T.eq("no data: the header's blocks", stacked(window), "planRow")
    window:OpenPlanning("tailoring")
    T.check("a profession with data brings them back", window.targetRow.shown and window.targetInput.frame:IsVisible())

    -- A live recalculation plans the planning view again; a stock change reaches it.
    plans = #env.planCalls
    window:RefreshPlanning("setting changed")
    T.eq("refresh: planned again", #env.planCalls, plans + 1)
    T.check("the planning path is exposed for stock refreshes", window:PlanningPath() == window.path)

    -- "Open with the profession window" off: planning is not set aside.
    addon.db.profile.openWithProfession = false
    env.open = true
    window:OnProfessionOpened()
    window:Update(W.path())
    T.check("setting off: planning stays when a profession window opens", frame.shown and window.mode == "planning")
    addon.db.profile.openWithProfession = true
    ui.fire(frame.closeBtn, "OnClick")
    env.open = false
    window:OnProfessionClosed()

    -- The profession browser opens planning.
    addon.ProfessionBrowser:Initialize()
    local browserRow = ui.find(function(f) return f.ftype == "Button" and f.parent == addon.ProfessionBrowser.frame
        and f.scripts.OnClick ~= nil end)
    T.check("browser: has a clickable profession row", browserRow ~= nil)
    ui.fire(browserRow, "OnClick")
    T.check("browser: a click opens planning in the window", frame.shown and window.mode == "planning")
end)

T.section("visited trainers", function()
    local env = W.load("forever", { "Modules/Guide/TrainerMemory.lua" })
    local window, ui, addon = env.window, env.ui, env.addon
    env.cap = 150
    _G.CraftLib = { GetActiveProfile = function() return "FOREVER" end }
    local boots = W.recipe(9, "Boots", 150, 200, 210, 220, { unlearned = true, sourceInfo = { type = "trainer", cost = 250, costSeen = true } })
    addon.Professions.registry = { tailoring = { name = "Tailoring", recipes = { boots, W.GLOVES } } }
    local function path()
        return W.path({
            steps = { W.step(W.GLOVES, 143, 150, 7, 700), W.step(boots, 150, 225, 75, 7750), W.step(boots, 225, 300, 75, 7500) },
            gaps = {}, totalCost = 15950, complete = true, prices = { [101] = 100, [109] = 100 },
        })
    end
    local function rankTooltip()
        ui.fire(W.findRow(window, "Train the next rank before 150"), "OnEnter")
        return ui.tooltip:Text()
    end
    window:Update(path())
    -- Open the run of the recipe still to learn.
    ui.fire(W.findRow(window, "Boots"), "OnClick", "LeftButton")

    -- Nothing remembered: nobody is named.
    T.check("rank row: no trainer named before any visit", rankTooltip():find("trainers you have visited", 1, true) == nil)
    T.check("the strip in the step names the fee", W.findRow(window, "Learn first: trainer") ~= nil
        and W.findRow(window, "Learn first: trainer").desc.right == "2s 50c")
    T.check("opened run: no trainer named before any visit", W.findRow(window, "Trainers you visited") == nil)
    T.check("a remembered fee says where it comes from", W.findRow(window, "Cost: 2s 50c (as charged at a trainer you visited)") ~= nil)

    -- Two visits: one trainer listed Boots, the other did not.
    local Memory = addon.TrainerMemory
    Memory:Record({ name = "Georgio Bolero", npcId = 1346, zone = "Stormwind City", mapId = 84, x = 0.53, y = 0.81, faction = "Alliance" },
        { { name = "Boots", cost = 250, state = "available" }, { name = "Gloves", cost = 10, state = "used" } })
    Memory:Record({ name = "Sellandus", npcId = 1103, zone = "Stormwind City", mapId = 84, x = 0.44, y = 0.77, faction = "Alliance" },
        { { name = "Gloves", cost = 10, state = "available" } })
    Memory:Record({ name = "Magar", npcId = 3363, zone = "Orgrimmar", mapId = 85, x = 0.6, y = 0.5, faction = "Horde" },
        { { name = "Boots", cost = 250, state = "available" } })
    window:Refresh()
    T.check("opened run: the label", W.findRow(window, "Trainers you visited that teach it:") ~= nil)
    T.check("opened run: the trainer that listed the recipe, with where the player stood",
        W.findRow(window, "Georgio Bolero - Stormwind City (53, 81)") ~= nil)
    T.check("opened run: a trainer that did not list it is not named", W.findRow(window, "Sellandus") == nil)
    T.check("opened run: the other faction's trainer is not named", W.findRow(window, "Magar") == nil)

    local tip = rankTooltip()
    T.check("rank row: the label does not promise the rank",
        tip:find("Tailoring trainers you have visited (not every trainer teaches every rank):", 1, true) ~= nil, tip)
    T.check("rank row: both visited trainers of the faction", tip:find("Georgio Bolero", 1, true) ~= nil
        and tip:find("Sellandus - Stormwind City (44, 77)", 1, true) ~= nil and tip:find("Magar", 1, true) == nil, tip)

    -- The VANILLA profile never names a trainer on a learn step.
    _G.CraftLib = { GetActiveProfile = function() return "VANILLA" end }
    Memory:Record({ name = "Era Trainer", npcId = 5, zone = "Ironforge", faction = "Alliance" },
        { { name = "Boots", cost = 250, state = "available" } })
    window:Refresh()
    T.check("VANILLA: the opened run names no trainer", W.findRow(window, "Trainers you visited") == nil
        and W.findRow(window, "Era Trainer") == nil)
    T.check("VANILLA: the line under the run names no source", W.findRow(window, "Learn the recipe first") ~= nil
        and W.findRow(window, "Learn first: trainer") == nil)
    _G.CraftLib = nil

    -- A visit refreshes a shown window.
    _G.CraftLib = { GetActiveProfile = function() return "FOREVER" end }
    addon.Client.TrainerInfo = function()
        return { name = "New Trainer", npcId = 9, zone = "Darnassus", faction = "Alliance" }
    end
    addon.Client.TrainerServices = function() return { { name = "Boots", cost = 250, state = "available" } } end
    Memory:Capture()
    T.check("a trainer visit shows up in the open window at once", W.findRow(window, "New Trainer - Darnassus") ~= nil)
    addon.Client.TrainerInfo = function() return nil end
    T.check("no profession trainer open: capture does nothing", pcall(Memory.Capture, Memory))
    _G.CraftLib = nil
end)

T.section("docking and planning order", function()
    local env = W.load("forever")
    local window, ui, addon = env.window, env.ui, env.addon
    addon.Professions.active = "tailoring"
    window:Update(W.path())
    local frame = window.frame

    -- Resizing lays the header out again and keeps the spot the frame was sized at.
    local boxWidth = function() return window.costBoxes[1].frame.width end
    env.account = { missing = { rows = {}, recipeRows = {}, buyTotal = 100, recipeCosts = 50 },
        reagents = 100, recipes = 50, spend = 150, sale = 0, net = 150 }
    -- (Nothing sells: the spend is the only box and takes the whole row.)
    window:Update(W.path({ complete = true, gaps = {} }))
    local before = boxWidth()
    frame.width, frame.height, frame.left, frame.top = 600, 600, 120, 880
    ui.fire(window.resizeGrip, "OnMouseUp")
    T.eq("resize: the cost gets the new room", boxWidth(), before + 40)
    T.eq("resize: the list follows", window.list.width, 600 - 44)
    T.eq("resize: the spot is saved with the size", addon.db.profile.panelPositions.guide.x, 120)
    env.shell:ResetPositions()
    T.eq("reset: the header follows the default width again", boxWidth(), before)

    -- Planning the profession whose window is open: its own path follows too.
    env.playerSkill, env.playerCap = 143, 300
    window:OpenPlanning("tailoring")
    local recalcs, plans = #env.recalcs, #env.planCalls
    window.targetInput.frame.focused = true
    window.targetInput.frame.text = "225"
    ui.fire(window.targetInput.frame, "OnEnterPressed")
    T.eq("planning the open profession: its live path is planned again", env.recalcs[#env.recalcs], "target changed")
    T.eq("once", #env.recalcs, recalcs + 1)
    window:OpenPlanning("alchemy")
    recalcs, plans = #env.recalcs, #env.planCalls
    window.targetInput.frame.focused = true
    window.targetInput.frame.text = "226"
    ui.fire(window.targetInput.frame, "OnEnterPressed")
    T.eq("planning another profession: only planning is planned again", #env.recalcs, recalcs)
    T.eq("planning another profession: planned", #env.planCalls, plans + 1)
    ui.fire(frame.closeBtn, "OnClick")
    env.shell:ResetClosed()

    -- A profession window opening over planning: nothing changes until its
    -- path arrives; then the window docks.
    env.open = false
    window:OpenPlanning("alchemy")
    env.open = true
    window:OnProfessionOpened()
    T.eq("opened over planning: still planning until the path arrives", window.mode, "planning")
    window:Refresh()
    T.eq("a redraw in between still shows planning", frame.title.text, "LazyProf - Alchemy")
    T.check("with its profession picker", window.planRow.shown)
    window:Update(W.path())
    T.eq("the path arrived: docked", window.mode, "live")
    T.eq("docked on the open profession", frame.title.text, "LazyProf - Tailoring")

    -- The docked window is closed with its button; the planning view that was
    -- set aside still comes back when the profession window closes.
    ui.fire(frame.closeBtn, "OnClick")
    T.check("docked window closed by the player", not frame.shown and frame.userClosed == true)
    env.open = false
    window:OnProfessionClosed()
    T.check("the planning view set aside is shown again", frame.shown and window.mode == "planning")
    T.eq("on its profession", frame.title.text, "LazyProf - Alchemy")
    T.check("and can be closed with Escape", escapeCloses())

    -- A profession window that closes before its path arrived leaves planning alone.
    env.open = true
    window:OnProfessionOpened()
    env.open = false
    window:OnProfessionClosed()
    T.check("opened and closed before a path: planning untouched", frame.shown and window.mode == "planning")
    env.open = true
    window:Update(W.path())
    T.eq("a late path does not dock a window whose profession is gone", window.mode, "planning")

    -- A profession without data docks with its notice.
    window:OnProfessionOpened()
    window:HideLive()
    T.eq("no path yet for the opened profession: planning stays", window.mode, "planning")
    window:ShowNotice("No recipe data for Engineering yet.")
    T.eq("its notice docks the window", window.mode, "live")
    T.eq("and is shown", W.rowTexts(window)[1], "No recipe data for Engineering yet.")
end)

-- The window stays when the profession window closes (Settings, Display: "Keep it open ...").
T.section("kept open after the profession window", function()
    local env = W.load("forever", { "Modules/UI/ProfessionBrowser.lua" })
    local window, ui, addon = env.window, env.ui, env.addon
    env.playerSkill, env.playerCap = 143, 150
    local profile = addon.db.profile
    local function spot()
        local pt = window.frame.points[#window.frame.points]
        return pt[2] == UIParent and table.concat({ pt[1], pt[3], pt[4], pt[5] }, " ") or "docked"
    end
    local function open(path)
        env.open = true
        env.shell:ResetClosed()
        window:OnProfessionOpened()
        window:Update(path or W.path())
    end
    local function close()
        env.open = false
        window:OnProfessionClosed()
    end

    open()
    local frame = window.frame
    close()
    T.check("setting off: it closes with it", not frame.shown and window.planning == nil)

    profile.stayOpen = true
    open()
    T.eq("fixture: docked", spot(), "docked")
    frame:SetSize(520, 700)
    frame.left, frame.top = 700, 850
    window:SelectTab("shopping", true)
    local path, plans = window.path, #env.planCalls
    close()
    T.check("it stays", frame.shown)
    T.check("with the same path, nothing planned", window.path == path and #env.planCalls == plans)
    T.eq("on the same tab", window.tab, "shopping")
    T.eq("where it was", spot(), "TOPLEFT BOTTOMLEFT 700 850")
    T.eq("as large as it was", frame.width .. " x " .. frame.height, "520 x 700")
    T.eq("its title", frame.title.text, "LazyProf - Tailoring")
    T.check("the profession can be changed", window.planRow.shown)
    T.check("Escape closes it", escapeCloses())
    T.check("a change of stock reaches it", window:PlanningPath() == path)

    -- A saved "Plan from skill 1" is not what was shown.
    addon.CharStore:Get().planFromOne = { tailoring = true }
    window:RefreshPlanning("setting changed")
    T.check("planned again: from the real skill", not env.planCalls[#env.planCalls].opts.planFromOne)
    window:OnPlanFromOne(true)
    T.check("until it is asked for", env.planCalls[#env.planCalls].opts.planFromOne == true)
    addon.CharStore:Get().planFromOne = nil

    -- Moved: remembered for the next time, the docked and planning spots untouched.
    frame.left, frame.top = 300, 600
    ui.fire(frame, "OnDragStop")
    T.check("its own spot is saved", profile.panelPositions.guideKept.x == 300 and profile.panelPositions.guide == nil
        and profile.panelPositions.guidePlanning == nil)
    window:OpenPlanning("alchemy")
    T.eq("another profession in it: the same place", spot(), "TOPLEFT BOTTOMLEFT 300 600")

    -- The profession window again: docked, then kept with the profession of then.
    open()
    T.check("opened again: docked, the kept view is gone", spot() == "docked" and window.mode == "live" and window.planning == nil)
    open(W.path({ profession = "Alchemy", professionKey = "alchemy" }))
    close()
    T.eq("closed again: the profession shown last", frame.title.text, "LazyProf - Alchemy")
    T.eq("at the spot it was dragged to", spot(), "TOPLEFT BOTTOMLEFT 300 600")
    ui.fire(frame.closeBtn, "OnClick")
    T.check("its close button closes it", not frame.shown and window.planning == nil and window.kept == nil)
    window:OpenPlanning("tailoring")
    T.check("planning from the minimap: its own place, Escape closes it",
        spot() ~= "TOPLEFT BOTTOMLEFT 300 600" and escapeCloses())

    -- A planning view set aside makes room for what was kept.
    open(W.path({ profession = "Alchemy", professionKey = "alchemy" }))
    close()
    T.eq("over a planning view set aside", frame.title.text, "LazyProf - Alchemy")

    -- Closed by its button while docked: it stays closed.
    ui.fire(frame.closeBtn, "OnClick")
    open()
    ui.fire(frame.closeBtn, "OnClick")
    close()
    T.check("closed by the player before: not brought back", not frame.shown and window.planning == nil)

    -- Combat hides it; the profession window closes meanwhile.
    open()
    ui.event("PLAYER_REGEN_DISABLED")
    ui.combat = true
    close()
    T.check("combat: hidden", not frame.shown)
    ui.combat = false
    ui.event("PLAYER_REGEN_ENABLED")
    T.check("combat over: there again", frame.shown and window.mode == "planning")
    ui.fire(frame.closeBtn, "OnClick")

    -- A profession without recipe data has nothing to keep.
    env.open = true
    env.shell:ResetClosed()
    addon.Client.GetLine = function() return nil end
    window:OnProfessionOpened()
    window:ShowNotice("No recipe data for Engineering yet.")
    close()
    T.check("no recipe data: closes", not frame.shown)
end)

-- One press of Escape closes the window with everything else, whatever state it is in.
T.section("Escape closes the window", function()
    for _, late in ipairs({ false, true }) do
        for _, stay in ipairs({ false, true }) do
            local p = (stay and "kept open" or "setting off") .. (late and ", reported late: " or ": ")
            local env = W.load("forever")
            local window, addon = env.window, env.addon
            env.playerSkill, env.playerCap = 143, 150
            addon.db.profile.stayOpen = stay
            local function open()
                env.open = true
                env.shell:ResetClosed()
                window:OnProfessionOpened()
                window:Update(W.path())
            end
            local function gone(name)
                T.check(p .. name, not window.frame.shown and window.planning == nil and window.kept == nil
                    and not window.returnToPlanning)
            end

            open()
            local frame = window.frame
            pressEscape(env, late)
            gone("docked beside the profession window")

            open()
            T.check(p .. "the profession opened again: there again", frame.shown and window.mode == "live")

            -- Closed by its own button the profession window leaves a kept one: Escape takes that.
            env.open = false
            window:OnProfessionClosed()
            T.eq(p .. "the profession window closed by itself", frame.shown, stay)
            pressEscape(env, late)
            gone("alone on the screen")

            -- A planning view set aside does not come back.
            window:OpenPlanning("alchemy")
            open()
            T.check(p .. "fixture: planning set aside", window.mode == "live" and window.returnToPlanning)
            pressEscape(env, late)
            gone("docked over a planning view")

            -- Planning opened on top of the profession window.
            open()
            window:OpenPlanning("alchemy")
            pressEscape(env, late)
            gone("planning over the profession window")
            open()
            T.check(p .. "and the next open docks", frame.shown and window.mode == "live")

            -- Escape reached LazyProf only: closed until the profession window opens again.
            closeSpecialWindows()
            window:Update(W.path())
            T.check(p .. "a new path does not bring it back", not frame.shown)

            -- Combat hides it: that is no Escape.
            open()
            env.ui.event("PLAYER_REGEN_DISABLED")
            pressEscape({ window = window, open = false })
            env.ui.event("PLAYER_REGEN_ENABLED")
            T.check(p .. "hidden by combat: back after it", frame.shown and window.mode == "live")
        end
    end
end)

-- A loading screen runs the same closing as Escape. A window that is to stay open stays.
T.section("a loading screen", function()
    for _, stay in ipairs({ false, true }) do
        local p = stay and "kept open: " or "setting off: "
        local env = W.load("forever")
        local window, ui = env.window, env.ui
        env.playerSkill, env.playerCap = 143, 150
        env.addon.db.profile.stayOpen = stay
        local function load()
            ui.event("PLAYER_LEAVING_WORLD")
            pressEscape(env)   -- (the client's own handler of PLAYER_ENTERING_WORLD)
            ui.event("PLAYER_ENTERING_WORLD")
            ui.runTimers()
        end
        env.open = true
        window:OnProfessionOpened()
        window:Update(W.path())
        load()
        T.eq(p .. "docked", window.frame.shown, stay)
        if stay then
            load()
            T.check(p .. "again", window.frame.shown)
        end
        T.check(p .. "Escape closes it afterwards", escapeCloses())
        pressEscape(env)
        T.check(p .. "gone", not window.frame.shown and window.planning == nil)
    end
end)

-- The merchant panel shops for a plan the character follows: never for the
-- "Plan from skill 1" what-if, whose runs below the real skill are done.
T.section("merchant rows never come from the what-if", function()
    local env = W.load("forever")
    local window, addon = env.window, env.addon
    env.playerSkill = 143
    local function builtFrom()
        env.accountCalls = {}
        local _, name = window:MerchantRows()
        local call = env.accountCalls[#env.accountCalls]
        if not call then return tostring(name) .. ": nothing" end
        local parts = {}
        for _, s in ipairs(call.steps) do parts[#parts + 1] = s.recipe.name .. "@" .. s.skillStart end
        return tostring(name) .. ": " .. table.concat(parts, ", ")
    end
    local bolt = W.recipe(4, "Bolt", 1, 50, 60, 70)
    env.planPath = function(key, opts)
        if opts.planFromOne then
            return W.path({ planning = true, professionKey = key, planFromOne = true, currentSkill = 1,
                complete = true, gaps = {},
                steps = { W.step(bolt, 1, 60, 80, 8000), W.step(W.GLOVES, 60, 143, 90, 9000),
                    W.step(W.SHIRT, 143, 200, 40, 8000) } })
        end
        return W.path({ planning = true, professionKey = key, complete = true, gaps = {},
            steps = { W.step(W.CAPE, 143, 160, 20, 2000), W.step(W.SHIRT, 160, 200, 40, 8000) } })
    end

    -- Only the what-if was shown: nothing to shop for.
    addon.CharStore:Get().planFromOne = { tailoring = true }
    window:OpenPlanning("tailoring")
    window:ClosePlanning()
    T.check("only the what-if was shown: no merchant rows", window:MerchantRows() == nil)

    -- The live path was shown, then the what-if: the live path is shopped for.
    window.mode = "live"
    window:SetPath(W.path())
    window.mode = nil
    window:OpenPlanning("tailoring")
    window:ClosePlanning()
    T.eq("after the what-if: the live path's runs", builtFrom(), "Tailoring: Gloves@143, Shirt@160")

    -- A plan from the real skill (no what-if) is one to shop for.
    addon.CharStore:Get().planFromOne = nil
    window:OpenPlanning("tailoring")
    window:ClosePlanning()
    T.eq("a plan from the real skill: its runs", builtFrom(), "Tailoring: Cape@143, Shirt@160")
end)

-- A drag of the slider whose release was not heard belongs to the path it
-- started on: when another profession's path arrives first, the drag is
-- committed to the old one, never to the new one.
T.section("an unheard release, then another profession", function()
    local env = W.load("forever")
    local ui, window, addon = env.ui, env.window, env.addon
    window:Update(W.path({ complete = true, gaps = {} }))
    local handle = window.slider.frame
    ui.fire(handle, "OnMouseDown", "LeftButton")
    ui.slide(handle, 200)
    ui.release()
    window:Update(W.path({ professionKey = "alchemy", profession = "Alchemy", complete = true, gaps = {} }))
    T.eq("the drag's target is stored on the profession it was made on", addon.CharStore:Profession("tailoring").target, 200)
    T.check("and not on the one that came next", addon.CharStore:Profession("alchemy").target == nil,
        tostring(addon.CharStore:Profession("alchemy").target))
    T.eq("the new profession is shown", window.path.professionKey, "alchemy")
end)

-- A redraw asked for while the window is hidden (combat hides it; a bag
-- update or the sale-value timer can come meanwhile) is done when it shows
-- again, not at the next change after that.
T.section("a redraw missed while hidden", function()
    local env = W.load("forever")
    local ui, window = env.ui, env.window
    local function account(spend)
        return { missing = { rows = {}, recipeRows = {}, buyTotal = spend, recipeCosts = 0 },
            reagents = spend, recipes = 0, spend = spend, sale = 0, net = spend }
    end
    env.account = account(50000)
    window:Update(W.path({ complete = true, gaps = {} }))
    T.eq("fixture: before combat", W.costTexts(window)[1], "You spend | 5g")
    ui.event("PLAYER_REGEN_DISABLED")
    ui.combat = true
    T.check("fixture: combat hides the window", not window.frame.shown)
    env.account = account(10000)
    window:Refresh()
    ui.combat = false
    ui.event("PLAYER_REGEN_ENABLED")
    T.check("fixture: shown again after combat", window.frame.shown)
    T.eq("after combat: the stock that came during combat is shown", W.costTexts(window)[1], "You spend | 1g")
end)

-- The view carries the strategy in force, for the status line.
T.section("the view knows the strategy", function()
    local env = W.load("forever")
    local window, addon = env.window, env.addon
    addon.db.profile.strategy = "fastest"
    window:Update(W.path({ complete = true, gaps = {} }))
    T.eq("Fastest: named on the status line", window.status.text:match("fastest path$"), "fastest path")
    addon.db.profile.strategy = "cheapest"
    window:Refresh()
    T.check("Cheapest: not named", window.status.text:find("fastest", 1, true) == nil, window.status.text)
end)

-- Crafted-item icons that were question marks because the item's data had
-- not arrived (row C9): the window says which items it waits for, so the
-- arrival of one can redraw it (Core/Init.lua), never plan again.
T.section("icons waiting for item data", function()
    for _, family in ipairs({ "forever", "classic" }) do
        local env = W.load(family)
        local window, addon = env.window, env.addon
        local gloves, shirt = {}, {}
        for k, v in pairs(W.GLOVES) do gloves[k] = v end
        for k, v in pairs(W.SHIRT) do shirt[k] = v end
        gloves.itemId, shirt.itemId = 9001, 9002
        local loaded = {}
        addon.Client.GetItemInfo = function(_, itemId)
            if loaded[itemId] then
                return "Item " .. itemId, "link", nil, nil, nil, nil, nil, nil, nil, "Interface\\Icons\\Item" .. itemId
            end
            return nil
        end
        local path = W.path({ complete = true, gaps = {}, steps = {
            W.step(gloves, 143, 160, 19, 1900), W.step(shirt, 160, 200, 40, 8000) } })
        window:Update(path)
        local p = family .. ": "
        T.check(p .. "fixture: the Crafts tab", window.tab == "path")
        T.check(p .. "waits for a shown run's crafted item", window:WaitsForIcon(9001) == true)
        T.check(p .. "and for the other run's", window:WaitsForIcon(9002) == true)
        T.check(p .. "not for a reagent or another item", window:WaitsForIcon(101) == false and window:WaitsForIcon(12345) == false)
        loaded[9001] = true
        window:Refresh()
        T.check(p .. "redrawn after the data came: no longer waits for it", window:WaitsForIcon(9001) == false)
        T.check(p .. "still waits for the one not loaded", window:WaitsForIcon(9002) == true)
        local icon
        for _, row in ipairs(window.list.rows) do
            if row.desc and row.desc.kind == "step" and row.desc.stage.recipe == gloves then
                icon = row.desc.icon
            end
        end
        T.eq(p .. "and the run shows the item's icon", icon, "Interface\\Icons\\Item9001")
        -- The Shopping tab shows no runs: nothing to wait for there (the
        -- Crafts tab is drawn afresh when it is chosen).
        window:SelectTab("shopping", true)
        T.check(p .. "Shopping tab: waits for nothing", window:WaitsForIcon(9002) == false)
        window:SelectTab("path", true)
        T.check(p .. "back on the Crafts tab: waits again", window:WaitsForIcon(9002) == true)
        -- A recipe search shows no runs, but data that arrives during it must
        -- still be drawn: clearing the search only redraws the tab from the
        -- view in hand.
        addon.db.profile.showAdvanced = true
        window:Refresh()
        window:OnSearch("Shirt")
        T.check(p .. "during a recipe search: still waits", window:WaitsForIcon(9002) == true)
        loaded[9002] = true
        window:Refresh()
        window:OnSearch("")
        local shirtIcon
        for _, row in ipairs(window.list.rows) do
            if row.desc and row.desc.kind == "step" and row.desc.stage.recipe == shirt then
                shirtIcon = row.desc.icon
            end
        end
        T.eq(p .. "search cleared: the icon that came meanwhile is shown", shirtIcon, "Interface\\Icons\\Item9002")
        addon.db.profile.showAdvanced = false
        -- No window drawn yet: nothing.
        local fresh = W.load(family).window
        T.check(p .. "a window never drawn waits for nothing", fresh:WaitsForIcon(9002) == false)
    end
end)

-- A missing requirement (no auction addon, no data, Self-Found): the window
-- says what to do, and the merchant panel has nothing to shop for.
T.section("requirement: planning shows the notice and drops the merchant path", function()
    local env = W.load("forever")
    local window = env.window
    local NO_ADDON = "LazyProf needs Auctionator or TSM for prices. Install one, visit the auction house and scan it, then reopen the profession."
    window.mode = "live"
    window:SetPath(W.path())
    window.mode = nil
    T.check("fixture: a live path to shop for", window:MerchantRows() ~= nil)
    env.planPath = function() return nil, "noAddon" end
    window:OpenPlanning("cooking")
    T.eq("planning: the no-addon notice", W.rowTexts(window)[1], NO_ADDON)
    T.check("planning: the merchant path is dropped", window:MerchantRows() == nil)
    -- Without a key the old "no recipe data" notice stays.
    env.planPath = function() return nil end
    window:OpenPlanning("cooking")
    T.eq("planning without a key: no recipe data", W.rowTexts(window)[1], "No recipe data for Cooking yet.")
end)

T.section("requirement: the live notice drops the merchant path", function()
    local env = W.load("forever")
    local window = env.window
    local SELF_FOUND = "LazyProf plans with auction house prices, so it does not plan for Self-Found characters."
    env.open = true
    window:OnProfessionOpened()
    window:Update(W.path())
    T.check("fixture: a live path to shop for", window:MerchantRows() ~= nil)
    window:ShowRequirementNotice(SELF_FOUND)
    T.eq("live: the notice is shown", W.rowTexts(window)[1], SELF_FOUND)
    T.check("live: the merchant path is dropped", window:MerchantRows() == nil)
end)

-- The Profit tab (WoW Forever only, always there): below the
-- cap Crafts, Shopping, Profit; at the cap Profit, Shopping; History last. "At the cap" is
-- read from the character's skill, never from the path.
-- The labels of the tab buttons shown, left to right: the one anchored to the
-- window first, then each one anchored to the one before. (A button the
-- window left to the client's own anchoring follows by its index.)
local function tabStrip(window)
    local buttons, order, used = window.tabs.buttons, {}, {}
    local function anchoredTo(target)
        for i, button in ipairs(buttons) do
            local point = button.points[1]
            if button.shown and not used[i] and point and point[2] == target then return i end
        end
    end
    local index = anchoredTo(window.frame)
    while index do
        used[index] = true
        order[#order + 1] = buttons[index].text
        index = anchoredTo(buttons[index])
    end
    for i, button in ipairs(buttons) do
        if button.shown and not used[i] then order[#order + 1] = button.text end
    end
    return table.concat(order, ",")
end

local function profitEnv(family, skill, cap)
    local env = W.load(family)
    env.skill, env.lineCap = skill, cap or 300
    env.addon.Client.GetLine = function() return "tailoring", env.skill, env.lineCap end
    env.addon.db.profile.profit = { minLeave = 1000, mode = "vendor" }
    return env
end

T.section("profit tab: on WoW Forever without any setting", function()
    local env = W.load("forever")
    local window = env.window
    window:Update(W.path())
    T.eq("four tabs shown", tabStrip(window), "Crafts,Shopping,Profit,History")
    T.eq("shown tabs", table.concat(window:ShownTabs(), ","), "path,shopping,profit,history")
    T.check("a profit profession", window:ProfitProfession() ~= nil)
    T.eq("no Profit view setting", env.addon.db.profile.profit and env.addon.db.profile.profit.view, nil)
    window:SelectTab("profit")
    T.eq("a click on Profit: Profit", window.tab, "profit")
end)

T.section("profit tab: Classic - as today", function()
    local env = profitEnv("classic", 300, 300)
    local window = env.window
    window:Update(W.path({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true, actualSkill = 300, currentSkill = 300 }))
    T.eq("two tabs shown", tabStrip(window), "Crafts,Shopping")
    T.eq("no profit profession on Classic", window:ProfitProfession(), nil)
    T.eq("Crafts selected", window.tab, "path")
end)

T.section("profit tab: below the cap", function()
    local env = profitEnv("forever", 282, 300)
    local window = env.window
    window:Update(W.path({ actualSkill = 282, currentSkill = 282 }))
    T.eq("four tabs", tabStrip(window), "Crafts,Shopping,Profit,History")
    T.eq("shown tabs", table.concat(window:ShownTabs(), ","), "path,shopping,profit,history")
    T.eq("the profit profession", window:ProfitProfession(), "tailoring")
    T.eq("not at the cap", window:AtCap("tailoring"), false)
    T.eq("opens on Crafts", window.tab, "path")
    T.check("the leveling top on Crafts", window.targetRow.shown and window.moreBtn.shown)
    T.check("the Profit tab: a button after Shopping", window.tabs.buttons[3].points[1][2] == window.tabs.buttons[2])
    env.ui.fire(window.tabs.buttons[3], "OnClick")
    T.eq("a click selects Profit", window.tab, "profit")
    T.eq("and is remembered", env.addon.CharStore:Get().lastTab, "profit")
    T.eq("the Profit list is empty", #W.rowTexts(window), 0)
    T.check("no leveling top on Profit", not window.targetRow.shown and not window.costBlock.shown
        and not window.nextBlock.shown and not window.moreBtn.shown and not window.optionsFrame.shown)
    env.addon.db.profile.showAdvanced = true
    window:Render()
    T.check("no options strip on Profit, even with More options", not window.optionsFrame.shown)
    env.ui.fire(window.tabs.buttons[2], "OnClick")
    T.check("below the cap Shopping keeps the leveling top", window.targetRow.shown and window.moreBtn.shown
        and window.optionsFrame.shown)
    env.addon.db.profile.showAdvanced = nil
    -- A target reached below the cap keeps the Crafts tab.
    env.ui.fire(window.tabs.buttons[1], "OnClick")
    env.skill = 280
    window:Update(W.path({ steps = {}, gaps = {}, totalCost = 0, actualSkill = 280, currentSkill = 280, targetSkill = 280 }))
    T.eq("target reached at 280: Crafts kept", window.tab, "path")
    T.eq("four tabs still", tabStrip(window), "Crafts,Shopping,Profit,History")
end)

T.section("profit tab: at the cap", function()
    local env = profitEnv("forever", 300, 300)
    local window = env.window
    window:Update(W.path({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true, actualSkill = 300, currentSkill = 300 }))
    T.eq("Profit, Shopping, History", tabStrip(window), "Profit,Shopping,History")
    T.eq("shown tabs", table.concat(window:ShownTabs(), ","), "profit,shopping,history")
    T.eq("at the cap", window:AtCap("tailoring"), true)
    T.eq("Profit selected", window.tab, "profit")
    T.eq("its button selected", window.tabs:GetSelected(), 3)
    local first = window.tabs.buttons[3].points[1]
    T.check("the Profit button anchored to the frame", first[1] == "TOPLEFT" and first[2] == window.frame and first[3] == "BOTTOMLEFT")
    T.check("Shopping beside it", window.tabs.buttons[2].points[1][2] == window.tabs.buttons[3])
    T.check("no Crafts button", not window.tabs.buttons[1].shown)
    T.check("no leveling top", not window.targetRow.shown and not window.costBlock.shown
        and not window.nextBlock.shown and not window.moreBtn.shown and not window.optionsFrame.shown)
    window:SelectTab("path")
    T.eq("Crafts asked for at the cap: Profit", window.tab, "profit")
    env.ui.fire(window.tabs.buttons[2], "OnClick")
    T.eq("Shopping at the cap", window.tab, "shopping")
    T.eq("Shopping: today's notice", W.rowTexts(window)[1], "Nothing left: Tailoring is at its cap of 300.")
    T.check("Shopping at the cap: no leveling top", not window.targetRow.shown and not window.costBlock.shown
        and not window.moreBtn.shown and not window.optionsFrame.shown)
    env.addon.db.profile.showAdvanced = true
    window:Render()
    T.check("no options strip (so no Plan from skill 1) at the cap", not window.optionsFrame.shown
        and not window.fromOneBox.frame:IsVisible())
end)

T.section("profit tab: at the cap with only a notice", function()
    local env = profitEnv("forever", 300, 300)
    local window = env.window
    window:ShowRequirementNotice("LazyProf needs Auctionator or TSM for prices.")
    T.eq("no path, still Profit, Shopping, History", tabStrip(window), "Profit,Shopping,History")
    T.eq("Profit selected", window.tab, "profit")
    env.ui.fire(window.tabs.buttons[2], "OnClick")
    T.eq("Shopping shows the notice", W.rowTexts(window)[1], "LazyProf needs Auctionator or TSM for prices.")
end)

T.section("profit tab: the milestones decide the cap", function()
    local env = profitEnv("forever", 225, 225)
    local window = env.window
    window:Update(W.path({ actualSkill = 225, currentSkill = 225 }))
    T.eq("at 225 of a 225 cap the last milestone is 300: below the cap", window:AtCap("tailoring"), false)
    T.eq("four tabs", tabStrip(window), "Crafts,Shopping,Profit,History")
end)

for _, saved in ipairs({ "path", "shopping", "profit" }) do
    T.section("profit tab: lastTab " .. saved .. " at the cap", function()
        local env = profitEnv("forever", 300, 300)
        env.addon.CharStore:Get().lastTab = saved
        env.window:Update(W.path({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true, actualSkill = 300, currentSkill = 300 }))
        T.eq("opens", env.window.tab, saved == "shopping" and "shopping" or "profit")
        T.eq("lastTab not changed", env.addon.CharStore:Get().lastTab, saved)
    end)
end

T.section("profit tab: lastTab profit below the cap", function()
    local env = W.load("forever")
    env.addon.CharStore:Get().lastTab = "profit"
    env.window:Update(W.path())
    T.eq("opens on Profit", env.window.tab, "profit")
    env = W.load("classic")
    env.addon.CharStore:Get().lastTab = "profit"
    env.window:Update(W.path())
    T.eq("Classic: opens on Crafts", env.window.tab, "path")
end)

T.section("profit tab: a skill-up to the cap", function()
    local env = profitEnv("forever", 299, 300)
    local window = env.window
    window:Update(W.path({ actualSkill = 299, currentSkill = 299 }))
    T.eq("at 299: Crafts", window.tab, "path")
    env.skill = 300
    window:Update(W.path({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true, actualSkill = 300, currentSkill = 300 }))
    T.eq("at 300: Profit, Shopping, History", tabStrip(window), "Profit,Shopping,History")
    T.eq("Profit selected", window.tab, "profit")
    T.eq("not saved as the last tab", env.addon.CharStore:Get().lastTab, nil)
end)

T.section("profit tab: a saved Plan from skill 1 at the cap", function()
    local env = profitEnv("forever", 143, 300)
    local window, addon = env.window, env.addon
    env.open = false
    env.playerSkill, env.playerCap = 300, 300
    addon.CharStore:Get().planFromOne = { tailoring = true }
    window:OpenPlanning("tailoring")
    T.eq("option on at the cap: planned without the what-if", env.planCalls[#env.planCalls].opts.planFromOne, false)
    T.eq("no what-if path", window.path.planFromOne, nil)
    T.eq("the saved value stays", addon.CharStore:Get().planFromOne.tailoring, true)
    -- Below the cap the saved what-if is used.
    env.playerSkill = 143
    window:OpenPlanning("tailoring")
    T.eq("below the cap: the what-if", env.planCalls[#env.planCalls].opts.planFromOne, true)
end)

-- The player's choice is one thing; the tab shown is worked out from it at
-- every redraw. Docked on Alchemy at 150 (below the cap) after Tailoring 300.
local function openAlchemy(env, window)
    env.addon.Client.GetLine = function() return "alchemy", 150, 225 end
    window:Update(W.path({ professionKey = "alchemy", profession = "Alchemy", actualSkill = 150, currentSkill = 150 }))
end

local function capped()
    return W.path({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true, actualSkill = 300, currentSkill = 300 })
end

T.section("profit tab: a forced move is not the choice", function()
    local env = profitEnv("forever", 300, 300)
    local window = env.window
    window:Update(capped())
    T.eq("Tailoring at the cap shows Profit", window.tab, "profit")
    T.eq("the choice is still Crafts", window.chosenTab or "path", "path")
    openAlchemy(env, window)
    T.eq("Alchemy below the cap: four tabs", tabStrip(window), "Crafts,Shopping,Profit,History")
    T.eq("Alchemy opens on Crafts", window.tab, "path")
    T.eq("nothing saved", env.addon.CharStore:Get().lastTab, nil)
end)

T.section("profit tab: the first open in planning keeps a saved Profit", function()
    local env = profitEnv("forever", 143, 300)
    local window = env.window
    env.open = false
    env.playerSkill, env.playerCap = 143, 300
    env.addon.CharStore:Get().lastTab = "profit"
    window:OpenPlanning("tailoring")
    T.eq("four tabs", tabStrip(window), "Crafts,Shopping,Profit,History")
    T.eq("opens on Profit", window.tab, "profit")
    T.eq("saved value kept", env.addon.CharStore:Get().lastTab, "profit")
end)

T.section("profit tab: clicks at the cap keep Crafts as the choice", function()
    local env = profitEnv("forever", 300, 300)
    local window, ui = env.window, env.ui
    window:Update(capped())
    ui.fire(window.tabs.buttons[2], "OnClick")
    T.eq("Shopping chosen", env.addon.CharStore:Get().lastTab, "shopping")
    ui.fire(window.tabs.buttons[3], "OnClick")
    T.eq("Profit shown", window.tab, "profit")
    T.eq("a click on Profit at the cap: the choice is Crafts", window.chosenTab, "path")
    T.eq("and saved so", env.addon.CharStore:Get().lastTab, "path")
    openAlchemy(env, window)
    T.eq("the leveling profession opens on Crafts", window.tab, "path")
    env.addon.Client.GetLine = function() return "tailoring", 300, 300 end
    window:Update(capped())
    T.eq("the capped one shows Profit again", window.tab, "profit")
end)

T.section("profit tab: Profit chosen below the cap", function()
    local env = profitEnv("forever", 300, 300)
    local window, ui = env.window, env.ui
    openAlchemy(env, window)
    ui.fire(window.tabs.buttons[3], "OnClick")
    T.eq("a click on Profit below the cap: the choice is Profit", window.chosenTab, "profit")
    T.eq("and saved so", env.addon.CharStore:Get().lastTab, "profit")
    env.addon.Client.GetLine = function() return "tailoring", 300, 300 end
    window:Update(capped())
    T.eq("the capped profession opens on Profit", window.tab, "profit")
    ui.fire(window.tabs.buttons[3], "OnClick")
    T.eq("a click on Profit at the cap keeps the choice Profit", window.chosenTab, "profit")
    openAlchemy(env, window)
    T.eq("the leveling one on Profit too", window.tab, "profit")
end)

T.section("profit tab: the strip follows the path shown until the new one arrives", function()
    local env = profitEnv("forever", 300, 300)
    local window = env.window
    window:Update(capped())
    -- The profession window switched to Alchemy; Tailoring's path is still
    -- shown, and Tailoring's skill is read from the character's lines.
    env.playerSkill, env.playerCap = 300, 300
    env.addon.Client.GetLine = function() return "alchemy", 150, 225 end
    window:Render()
    T.eq("still Tailoring's strip", tabStrip(window), "Profit,Shopping,History")
    T.eq("its profession", window:ProfitProfession(), "tailoring")
    openAlchemy(env, window)
    T.eq("Alchemy's path: its strip", tabStrip(window), "Crafts,Shopping,Profit,History")
end)

T.section("profit tab: no Plan from skill 1 in planning at the cap", function()
    local env = profitEnv("forever", 143, 300)
    local window = env.window
    env.open = false
    env.playerSkill, env.playerCap = 300, 300
    env.addon.db.profile.showAdvanced = true
    env.planPath = function(key)
        return W.path({ planning = true, professionKey = key, hasProfession = true, steps = {}, gaps = {},
            totalCost = 0, nothingLeft = true, actualSkill = 300, currentSkill = 300 })
    end
    env.playerSkill = 143
    window:OpenPlanning("tailoring")
    T.check("below the cap: the what-if is offered (the check below can fail)", window.optionsFrame.shown
        and window.fromOneBox.frame:IsVisible())
    env.playerSkill = 300
    window:OpenPlanning("tailoring")
    T.check("at the cap: no options frame", not window.optionsFrame.shown)
    T.check("and no Plan from skill 1", not window.fromOneBox.frame:IsVisible())
end)

T.section("profit tab: planning", function()
    local env = profitEnv("forever", 143, 300)
    local window = env.window
    env.open = false
    env.playerSkill, env.playerCap = 0, nil
    window:OpenPlanning("alchemy")
    T.eq("a profession the character does not have: no Profit tab", tabStrip(window), "Crafts,Shopping,History")
    T.eq("no profit profession", window:ProfitProfession(), nil)
    env.playerSkill, env.playerCap = 143, 300
    window:OpenPlanning("tailoring")
    T.eq("a profession the character has: four tabs", tabStrip(window), "Crafts,Shopping,Profit,History")
    T.eq("its profit profession", window:ProfitProfession(), "tailoring")
    env.playerSkill = 300
    env.planPath = function() return nil, "noAddon" end
    window:OpenPlanning("tailoring")
    T.eq("at the cap in planning (rank 300): Profit, Shopping, History", tabStrip(window), "Profit,Shopping,History")
    T.check("the profession dropdown stays", window.planRow.shown)
end)

-- The Shopping tab's other list, the profit order (Modules/UI/OrderTab.lua), exists on
-- WoW Forever only.
T.section("profit order: Classic shows nothing of it", function()
    local env = profitEnv("classic", 143, 300)
    local window = env.window
    window:Update(W.path())
    window:SelectTab("shopping", true)
    local rows, title = table.concat(W.rowTexts(window), "\n"), window.listTitle.title.text
    env.addon.CharStore:Profession("tailoring").profitOrder = { version = 1, ways = {},
        picks = { { id = 1, name = "Gloves", n = 5, mode = "vendor", at = 0, plan = { id = 1, nodes = {} } } } }
    window.shoppingView = "order"
    window:Render()
    T.eq("the leveling rows", table.concat(W.rowTexts(window), "\n"), rows)
    T.eq("their title", window.listTitle.title.text, title)
    T.eq("the label", window.tabs.buttons[2].text, "Shopping")
    T.check("no switch, no sums, nothing built", window.orderSwitch == nil and window.orderHead == nil)
    T.check("the leveling top", window.targetRow.shown and window.costBlock.shown)
end)

-- Green recipes: the offer, the answers, and what stands there after a yes.
T.section("green recipes", function()
    local OFFER = "Green recipes would take this plan to 295: about 110 more crafts, about 434g more after selling what you make."
    local TAKEN, UNUSED = "Green recipes are in this plan.", "Green recipes are allowed; this plan needs none."
    -- A path whose first run is made with a green recipe.
    local function greenPath(o)
        local path = W.path(o)
        local range = path.steps[1].recipe.skillRange
        range.green, range.yellow, range.orange = 3, 2, 1
        return path
    end
    local function open(planning)
        local env = W.load("forever")
        local Pathfinder = env.addon.Pathfinder
        Pathfinder.greenOffers = { tailoring = { offer = { kind = "further", reaches = 295, points = 15, crafts = 110, copper = 4341820 } } }
        function Pathfinder:SetGreen(key, answer)
            env.answer = key .. " " .. answer
            env.addon.CharStore:Profession(key).green = answer
            self.greenOffers[key] = nil
        end
        if planning then env.window:OpenPlanning("tailoring") else env.window:Update(W.path()) end
        return env
    end
    local function press(env, text)
        local _, button = W.findButton(env.window, text)
        assert(button, "no button " .. text)
        env.ui.fire(button, "OnClick", "LeftButton")
    end
    for _, planning in ipairs({ false, true }) do
        local p = planning and "planning: " or "live: "
        local env = open(planning)
        T.eq(p .. "the offer on top", W.rowTexts(env.window)[1], OFFER)
        T.eq(p .. "its buttons", W.rowTexts(env.window)[3], "[Use green recipes] [No thanks]")
        press(env, "Use green recipes")
        T.eq(p .. "yes", env.answer, "tailoring yes")
        T.check(p .. "planned again", planning and #env.planCalls > 1 or #env.recalcs == 1)
        env.window:Refresh()
        T.eq(p .. "allowed, and none in this plan", W.rowTexts(env.window)[1], UNUSED)
        press(env, "Leave them out")
        T.eq(p .. "taken back", env.answer, "tailoring no")
        env.window:Refresh()
        T.check(p .. "nothing after a no", W.findRow(env.window, "Green recipes") == nil)
    end
    local env = open()
    env.addon.db.profile.includeGreenRecipes = true
    env.window:Refresh()
    T.check("with the option on: nothing", W.findRow(env.window, "Green recipes") == nil)
    env.addon.CharStore:Profession("tailoring").green = "yes"
    env.window:Refresh()
    T.check("nor after a yes", W.findRow(env.window, "Green recipes") == nil)
    env = open()
    local path = W.path({ planFromOne = true })
    env.window:Update(path)
    T.check("not on a plan from skill 1", W.findRow(env.window, "Green recipes") == nil)
    env.addon.CharStore:Profession("tailoring").green = "yes"
    env.window:Refresh()
    T.eq("a plan from skill 1 after a yes, no green step", W.rowTexts(env.window)[1], UNUSED)
    env.window:Update(greenPath({ planFromOne = true }))
    T.eq("and with one", W.rowTexts(env.window)[1], TAKEN)

    -- At the smallest and the default width nothing is cut.
    for _, width in ipairs({ 460, 560 }) do
        env = open()
        env.window.frame:SetWidth(width)
        env.window:Update(W.path({ currentSkill = 200, actualSkill = 200, steps = {}, gaps = { { from = 200, to = 300, reason = "cooldown",
            items = { { itemId = 1, name = "Mooncloth", seconds = 342000 }, { itemId = 2, name = "Refined Deeprock Salt", seconds = 259200 } },
            leftOut = { { recipe = W.CAPE, color = "orange", expectedSkillups = 1, seconds = 342000, itemId = 1, name = "Mooncloth" } } } } }))
        local seen = 0
        for _, row in ipairs(env.window.list.rows) do
            local d = row.desc
            if d.kind == "line" and (d.card or ""):find("^g") then
                seen = seen + 1
                local taken = row.text.width + (d.right and row.right:GetStringWidth() or 0)
                T.check(width .. ": wraps in its room: " .. d.text, row.text.wordWrap and taken <= row.width, taken .. " of " .. row.width)
            elseif d.kind == "actions" then
                local used = 0
                for i in ipairs(d.buttons) do used = used + row.buttons[i]:GetWidth() + 8 end
                T.check(width .. ": the buttons fit", used <= row.width + 8, used .. " of " .. row.width)
            end
        end
        T.eq(width .. ": the rows looked at", seen, 4)
    end
end)

-- The plan's rows stay where they are when the frame about green recipes comes,
-- changes its height or goes while the list is scrolled.
T.section("green recipes: a scrolled list", function()
    for _, family in ipairs({ "forever", "classic" }) do
        local p = family .. ": "
        local env = W.load(family)
        local window = env.window
        local offers = {}
        env.addon.Pathfinder.greenOffers = offers
        window:Update(W.path())
        local frame = window.list.frame
        frame.height = 60   -- (the rows do not fit)
        local store = env.addon.CharStore:Profession("tailoring")
        local function place()   -- of the Shirt's step in the frame
            for _, row in ipairs(window.list.rows) do
                if row.desc.kind == "step" and row.desc.text:find("Shirt", 1, true) then
                    return -row.points[1][5] - frame:GetVerticalScroll()
                end
            end
        end
        local function offer(on)
            offers.tailoring = on and { offer = { kind = "further", reaches = 295, points = 15, crafts = 110, copper = 4341820 } } or nil
            window:Refresh()
        end
        frame:SetVerticalScroll(0)
        local top = place()
        offer(true)
        T.check(p .. "at the top: the offer is seen", frame:GetVerticalScroll() == 0 and place() > top)
        offer(false)
        frame:SetVerticalScroll(30)
        local before = place()
        offer(true)
        T.eq(p .. "it comes: the step stays", place(), before)
        T.check(p .. "scrolled further", frame:GetVerticalScroll() > 30)
        store.green, offers.tailoring = "yes", nil
        window:Refresh()
        T.eq(p .. "one line in place of the offer: the step stays", place(), before)
        window:Refresh()
        T.eq(p .. "nothing changed: the step stays", place(), before)
        store.green = "no"
        window:Refresh()
        T.eq(p .. "it goes: the step stays", place(), before)
        T.eq(p .. "at the old place", frame:GetVerticalScroll(), 30)
        offer(true)
        frame:SetVerticalScroll(5)
        offer(false)
        T.eq(p .. "gone while its frame was on screen: the top", frame:GetVerticalScroll(), 0)
        offer(true)
        frame:SetVerticalScroll(40)
        window:SelectTab("shopping")
        T.eq(p .. "another tab starts at its top", frame:GetVerticalScroll(), 0)
        window:SelectTab("path")
        T.eq(p .. "and so does this one again", frame:GetVerticalScroll(), 0)
    end
end)

-- The three buttons with the planner's own SetGreen: what is stored, and the
-- plan made again under the answer.
T.section("green recipes: the answers", function()
    local LEAF = W.recipe(8, "Leaf", 100, 110, 120, 170)
    local function open(answer)
        local env = W.load("forever")
        local addon = env.addon
        local stub = addon.Pathfinder
        assert(loadfile("Modules/Pathfinder/Pathfinder.lua"))("LazyProf", addon)
        local real = addon.Pathfinder
        addon.Pathfinder = stub
        for _, name in ipairs({ "SetGreen", "GreensAllowed", "ForgetRoute" }) do stub[name] = real[name] end
        stub.greenOffers = {}
        env.store = addon.CharStore:Profession("tailoring")
        env.store.green = answer
        env.store.route = { { from = 143, to = 300, recipeId = 1 }, at = 143 }
        if not answer then
            stub.greenOffers.tailoring = { offer = { kind = "cheaper", points = 0, crafts = 170, copper = 230000 } }
        end
        env.plans = 0
        local function plan()
            env.plans = env.plans + 1
            env.window:Update(W.path(stub:GreensAllowed("tailoring") and { steps = { W.step(LEAF, 143, 170, 60, 700) } } or nil))
        end
        addon.Recalculate = plan
        plan()
        return env
    end
    local function press(env, text)
        local _, button = W.findButton(env.window, text)
        assert(button, "no button " .. text)
        env.ui.fire(button, "OnClick", "LeftButton")
    end
    local env = open()
    press(env, "Use green recipes")
    T.eq("yes: stored", env.store.green, "yes")
    T.eq("yes: the route remembered without them is forgotten", env.store.route, nil)
    T.eq("yes: planned again", env.plans, 2)
    T.eq("yes: they are in the plan", W.rowTexts(env.window)[1], "Green recipes are in this plan.")
    T.check("yes: the plan's step", W.findRow(env.window, "60x Leaf") ~= nil)

    env = open()
    press(env, "No thanks")
    T.eq("no: stored", env.store.green, "no")
    T.check("no: the route stays", env.store.route ~= nil)
    T.eq("no: planned again", env.plans, 2)
    T.check("no: the frame is gone", W.findRow(env.window, "Green recipes") == nil)
    T.check("no: the plan as before", W.findRow(env.window, "Leaf") == nil and W.findRow(env.window, "19x Gloves") ~= nil)

    env = open("yes")
    press(env, "Leave them out")
    T.eq("leave them out: stored", env.store.green, "no")
    T.eq("leave them out: the route made with them is forgotten", env.store.route, nil)
    T.eq("leave them out: planned again", env.plans, 2)
    T.check("leave them out: gone from the plan", W.findRow(env.window, "Green recipes") == nil
        and W.findRow(env.window, "Leaf") == nil)
end)

T.finish()
