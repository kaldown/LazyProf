-- Modules/UI/Widgets/RowList.lua
-- A scrolling list drawn from row descriptors. The tabs of the LazyProf
-- window describe what they show as plain tables (built by pure code, so it
-- can be tested without frames); this widget turns them into pooled rows.
--
--   local list = LazyProf.Widgets.CreateRowList(parent, name)
--   list.frame                  the scroll frame to anchor (UIPanelScrollFrameTemplate)
--   list:Render(descriptors)    draw; rows are reused between renders
--   list:Render(descriptors, true)   same, back at the top
--   list.rows                   the rows of the last render, in order (row.desc is its descriptor)
--
-- Descriptor fields shared by the row kinds:
--   kind      "line" | "cols" | "step" | "chips" | "actions" | "group" |
--             "pick" | "recipe" | "head" | "entry" | "picked" | "sep"
--             (none or another: "line")
--   height    row height (default per kind)
--   indent    pixels from the left
--   bg        { r, g, b, a } background; hoverBg while the mouse is over it
--   alpha     row alpha (dimmed rows)
--   icon      texture path
--   onClick   function(mouseButton)
--   itemId    item tooltip on hover; link: shift-click links it
--   tooltip   { { text, r, g, b }, ... } lines (added under the item when both)
--   button    { text, width, onClick, tooltip = lines, enabled, rightClick }
--             (onClick gets the mouse button; right-clicks reach it only with
--             rightClick = true): a small button (small font, `width`, 20
--             high at most) on "line" and "cols" rows
--
-- "line": lead (text in a fixed column of leadWidth, default 62), text, color
--   { r, g, b }, font (font object name), right (right-aligned text),
--   rightColor, wrap (true: the text wraps and the row grows with it),
--   button2 (a second button, left of the first). sub = true makes it a
--   sub-line of the row above: lower (16), indented (18) and grey, each
--   unless the descriptor says otherwise. A button (or button2) with full =
--   true is the kit's full-size stock button instead (22 high, the normal
--   fonts, as wide as its label needs; `width` is not used) and the row is
--   at least 26 high. rightInset: pixels kept free at the row's right end,
--   before the action, the buttons and the right text (e.g.
--   RowListMetrics.PICK_BUTTON_ROOM, so a right text stands over a pick
--   row's right texts).
-- "cols": text, color, cols = { ... } strings for the right-aligned columns,
--   colColors = { [i] = { r, g, b } }, header = true for the column titles;
--   the icon at the left, the text after it.
--   layout picks the columns:
--     nil        need / have / buy / cost, then a mark column: mark (short
--                text, e.g. "vendor") or a button in its place
--     "nomark"   need / have / buy / cost up to the right edge, with neither
--                mark nor button
--     "profit"   the Profit tab's reagent table: have / today / buying all /
--                only this one missing, 36 / 68 / 74 / 84 wide, up to the
--                right edge, no mark; `indent` counts levels here (0 to 3,
--                ten pixels each)
--     "order"    the reagent table with a max price, of a recipe or of an
--                order: Have / Buy / Price / Max price, up to the right edge,
--                no mark; the columns are fitted (see "Fitted columns");
--                `indent` counts levels (0 to 3, 14 pixels each); rows are
--                22 high, never dimmed below alpha 0.55, and a name that is
--                cut is in the tooltip (unless the item's tooltip is)
--   Per cell i: colFonts[i] (font object name of the value), colSubs[i]
--   (small grey text under the value, may carry colour codes; the row is 30
--   high when any cell has one, row.colSubs[i]), colChecks[i] (a green tick
--   after the number, inside its column, row.colTicks[i]), colButtons[i] =
--   { onClick, tooltip } (the cell is a button: onClick(mouseButton), a
--   tooltip as `tooltip` above; row.colButtons[i]); with plate = true it is
--   drawn as one, a small stock button with the cell's text in place of the
--   text (row.colPlates[i]; rightClick as on `button`; no button of either
--   kind while the cell's text is empty). goldCol = i: a faint
--   gold ground behind column i over the whole height of the row (row.gold),
--   so that rows that all have it show one gold band. tag: a small grey plate
--   after the name (e.g. "make"); the name gives way to it. row.cellSpans[i]
--   = { right, width } says where each column of the last render is.
--   The text ends where the first column that has something in it begins, so
--   a row that only fills its last column has the room of the empty ones.
--   More on "line" rows: box (a Widgets.BOX_STYLES name: a tinted, bordered
--   strip behind the row, row.box), badges ({ "1", "2" }: small round badges
--   after the text, then `after`, more text in the row's font and colour;
--   neither is drawn on a wrap = true line), action ({ text, onClick }: a text
--   button at the right end, row.action; the text ends before it), input =
--   { width (default 40), text, onCommit } (an amount box right after the
--   text, before the badges and `after`, row.input - Widgets.CreateAmountInput:
--   Enter calls onCommit(text), which returns true to keep it; a redraw never
--   overwrites typing; the row is at least 24 high; not on a wrap = true line).
-- "step": icon (32), text (row.title, strong, `color`), tag (text in a gold
--   plate after the title, level with its last line, row.tag), sub (under
--   the title, grey, may carry colour codes), amount (right-aligned on the
--   title's first line, `amountColor`), caption (under the amount, dim). The
--   title (less its tag) and the sub wrap in the room left of the amount /
--   caption column and the row grows with them. Height 44 at least.
-- "chips": chips = { { icon, text, color, tag, check, itemId }, ... } as
--   buttons (row.chips[i]) laid out left to right, wrapping as wholes; a click
--   on one is the row's onClick, itemId shows the item's tooltip. toggle =
--   { text, up, onClick }: a text button with an arrow at the bottom right
--   (row.toggle). The row is as tall as its lines.
-- "actions": buttons = { { text, onClick, pressed, tooltip }, ... } full-size
--   stock buttons from the left (row.buttons[i]), toggle as in "chips". Height 28.
-- "group": icon, text (title font), right (strong), rightColor, rightInset (as
--   on "line": pixels kept free at the row's right end, e.g.
--   RowListMetrics.COL_MARK_WIDTH - 4 so a total ends where the Cost column of
--   the table under it ends). Height 24. A fold head: toggle = "open" |
--   "closed" puts a chevron at the left (down while closed, up while open,
--   row.chevron), before the icon; a click on it is the row's onClick.
-- "pick": icon (28), text (strong, `color`), sub (dim, under the text), right
--   and right2 (right-aligned, rightColor / right2Color), button = { text,
--   onClick, tooltip } at the right (row.button). The text and the sub wrap
--   in the room left of the right texts and the button and the row grows
--   with them. Height 40 at least.
-- "recipe" (the Profit tab's list): icon (28; an item id is that item's
--   icon, else a texture path), text (the name, strong, `color`; wraps in the
--   room left of the outcomes), sub (grey line 2, may carry colour codes:
--   beside the outcomes when it fits there on one line, else under them as
--   wide as the row), outcomes = 1 or 2 of { caption, text, color, under }
--   (right-aligned columns, the last one nearest the chevron: `caption`
--   small and grey over the amount, `text` the amount in the strong font and
--   `color`, `under` small and grey under it; a column is as wide as its
--   widest line, 10 between two, 12 before them), tags = { "needs Sewing
--   Machine", ... } (grey plates on lines of their own under the rest,
--   right-aligned, wrapping as wholes; row.tagPlates[i]), toggle = "open" |
--   "closed" (a chevron at the top right, up while open, row.chevron; a
--   click on it is the row's onClick). Height from content, 44 at least
--   (two lines; a line under an amount and each line of tags add to it).
-- "entry" (a recipe of the Profit tab's list): one line, 22 high: icon, text
--   (the name), mark (true: a small orange dot after the name), suffix (short
--   grey text after that), cells = 3 of { text, color }, right-aligned in
--   fitted columns (see "Fitted columns"), the last one ENTRY_EDGE from the
--   right edge (row.cells[i]; a text may be empty). selected = true tints the
--   row gold (row.selected). Only the name is ever cut, and a cut name is the
--   first line of the tooltip, before the caller's `tooltip` lines (on a row
--   with an itemId the item's tooltip names it, and nothing is added).
-- "picked" (a recipe of an order): 26 high: icon, text (the name), tag (a
--   small grey plate after it), sub (an orange second line; the row grows
--   with it), stepper = { value, step, onChange } (row.stepper, a
--   Widgets.CreateStepper), action = { text, onClick } (a text button at the
--   right end, row.action). A cut name is in the tooltip, as on "entry". A render takes the
--   keyboard from the stepper's box: a caller that draws again while the
--   player may be typing reads row.stepper:Typing() before Render and calls
--   ResumeTyping on the recipe's row after it.
-- "head" (the Profit tab's reagent table head): text (the name column's
--   title), cols = titles of the columns, at the bottom, wrapping upwards
--   when a title is longer than its column, caption (gold, over the last two
--   columns, with a thin line under it), layout (default "profit"). Height
--   44 at least.
-- "sep": a thin line.
--
-- Fitted columns ("entry" rows, and "cols" rows of layout "order"): all rows
-- of one kind in a render share their column widths. A column is the widest
-- thing in it (a cell's text with its coins, the line under it, a tick's
-- room, a plate's button) and 6 pixels of air, and never under its floor.
--   list:SetColumnFloor("entry", { w1, w2, w3 })      kept until set again;
--   list:SetColumnFloor("order", { w1, w2, w3, w4 })  what the caller's titles
--       need. Never set: RowListMetrics.ENTRY_FLOORS (56 each) and
--       ORDER_FLOORS (36 / 56 / 60 / 60)
--   list.columnWidths = { entry = { w1, w2, w3 }, order = { w1, w2, w3, w4 } }
--       what the last render used; nil for a kind it did not draw
-- The name has all that is left. The columns are never narrowed for it, not
-- even under RowListMetrics.NAME_FLOOR: a figure is never cut.
--
-- Cards and the rail (any kind): neighbouring rows with the same `card` value
-- share one bordered frame (Widgets.CreateBox, style `cardStyle` of the
-- card's first row, default "plain") drawn under them, at the alpha
-- `cardAlpha` of that first row (default 1: a finished step's frame is
-- dimmed with its rows); `badge` = { text,
-- style } puts a round badge on the rail at the left, level with the middle
-- of that row (the rail exists while any descriptor has a badge). After a
-- render list.cards holds { key, style, frame, top, height, first, last,
-- badge } per card (first / last index list.rows). Frame levels, bottom up:
-- the cards, a line's box, the rows, the rail's badges. Every text a row sets and
-- every tooltip line goes through Widgets.Coins; row.desc keeps the plain
-- text. list:SetTooltipAnchor(frame) puts the tooltips right of that frame.
--
-- Editing a cell: list:EditCell(rowIndex, col, text, onCommit) puts an amount
-- box over cell `col` of row `rowIndex` of the last render (a "cols" row:
-- row.cellSpans), above the rows, focused, holding `text`. Enter closes it
-- and calls onCommit(text); Escape, the focus leaving it and the next Render
-- close it with nothing committed. list:EditingCell() -> rowIndex, col, or
-- nil while none is edited (list.editBox is the box). A cell that is not there
-- gets no box and leaves an open one alone. The list does not scroll: a row
-- scrolled out of view gets its box there, out of view with it.
--
-- The scroll bar is only there while something scrolls: the stock scroll
-- frame hides and shows it by itself once the frame carries
-- scrollBarHideable (WoW Forever: Blizzard UI source 1.60.1,
-- Interface/AddOns/Blizzard_SharedXML/SecureScrollTemplates.xml:44-53 - the
-- bar is frame.ScrollBar - and SecureScrollTemplates.lua:64-103, where
-- ScrollFrame_OnScrollRangeChanged, called without a range, reads the
-- frame's own (:67-69); set after load as :254-255 does). The room the bar
-- takes is the caller's to leave free, so rows keep their width when it
-- comes and goes.
local ADDON_NAME, LazyProf = ...

LazyProf.Widgets = LazyProf.Widgets or {}
local Widgets = LazyProf.Widgets

local WHITE = "Interface\\Buttons\\WHITE8x8"
local DEFAULT_HEIGHT = { line = 20, cols = 18, sep = 8, step = 44, chips = 24, actions = 28, group = 24, pick = 40,
    recipe = 44, head = 44, entry = 22, picked = 26 }
local SUB_HEIGHT = 16
local SUB_INDENT = 18
local SUB_COLOR = { 0.7, 0.7, 0.7 }

-- Card layout (first guesses until a screenshot).
local CARD_GAP = 8
local CARD_PAD_X = 8
local CARD_PAD_Y = 6
local RAIL_WIDTH = 26
local RAIL_THICKNESS = 2
local RAIL_COLOR = { 0.36, 0.30, 0.18, 1 }

-- New row kinds (first guesses until a screenshot).
local STEP_ICON = 32
local STEP_TEXT_X = 40
local STEP_TITLE_TOP = 6       -- the title's top in a step row
local STEP_TITLE_LINE = 14     -- one line of the title (strong font)
local STEP_LINE_GAP = 4        -- between the title's last line and the skill line
local STEP_SUB_TOP = 24        -- the skill line's top under a one-line title
local STEP_SUB_BOTTOM = 8      -- room under the skill line's last line
local STEP_COLUMN_GAP = 12     -- between the texts and the amount / caption column
local TAG_HEIGHT = 14
local TAG_PAD = 10
local TAG_GAP = 6
local CHIP_HEIGHT = 18
local CHIP_LINE = 20
local CHIP_GAP = 14
local CHIP_ICON = 16
local CHIP_TEXT_X = 20
local CHIP_TAG_GAP = 4
local CHIP_CHECK = 14
local CHIP_CHECK_ROOM = 16
local CHIP_TICK = "Interface\\RaidFrame\\ReadyCheck-Ready"
local TOGGLE_ARROW_ROOM = 16
local TOGGLE_EDGE = 8
local ACTION_GAP = 6
local GROUP_ICON = 16
local PICK_ICON = 28
local PICK_TEXT_X = 36
local PICK_TEXT_TOP = 6        -- the name's top in a pick row
local PICK_SUB_TOP = 23        -- the line under it, under a one-line name
local PICK_LINE_GAP = 3        -- between the name's last line and the line under it
local PICK_BOTTOM = 6          -- room under the last line
local PICK_BUTTON_GAP = 8      -- between a pick row's button and its right texts
local LINE_FULL_HEIGHT = 26    -- a line with a full-size button is at least this high
local BADGE_SIZE = 14
local BADGE_GAP = 2
-- The Profit tab's rows (first guesses until a screenshot).
local RECIPE_ICON = 28
local RECIPE_TEXT_X = 36
local RECIPE_TEXT_TOP = 6      -- the name's top
local RECIPE_LINE = 14         -- one line of the name (strong font)
local RECIPE_SMALL_LINE = 12   -- one line of the small fonts
local RECIPE_SUB_TOP = 24      -- the grey line's top under a one-line name
local RECIPE_LINE_GAP = 3      -- between the name's last line and the grey line
local RECIPE_BOTTOM = 6        -- room under the last line
local RECIPE_COLUMN_GAP = 12   -- between the name and the outcomes
local OUTCOME_GAP = 10         -- between two outcomes
local OUTCOME_CAPTION_TOP = 4
local OUTCOME_AMOUNT_TOP = 15
local OUTCOME_UNDER_TOP = 30
local CHEVRON_GAP = 6          -- between the outcomes and the chevron
local TAG_LINE_GAP = 4         -- above the tags and between their lines
local TAG_PLATE_GAP = 6        -- between two tags of a line
local COL_CHECK_ROOM = 14      -- a ticked cell: the tick's room right of the number
local COL_CHECK = 12
local COL_VALUE_LIFT = 6       -- a cell with a line under it: the value moves up
local COL_SUB_DROP = 7         -- and the line under it sits this far below the middle
local COL_SUB_HEIGHT = 30      -- a cols row with any line under a value
local HEAD_CAPTION_TOP = 3
local HEAD_TITLES_TOP = 18     -- the column titles' room starts here (under the caption)
local HEAD_BOTTOM = 4
local INPUT_GAP = 6            -- around a line's amount box
local INPUT_WIDTH = 40
local INPUT_HEIGHT = 20
local LINE_INPUT_HEIGHT = 24   -- a line with an amount box is at least this high
local EDIT_HEIGHT = 20
local QUESTION_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
-- The recipe list, the order's reagent table and its recipes (first guesses
-- until a screenshot).
local ENTRY_ICON = 16
local FIT_PAD = 6              -- the air a fitted column keeps left of its widest
local NAME_FLOOR = 60          -- the least a name is meant to have (the columns win)
local SUFFIX_GAP = 4
local MARK_SIZE = 6
local MARK_GAP = 3
local MARK_TEXTURE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"   -- a disc
local ORANGE = { 1, 0.55, 0.10 }
local SELECTED_TINT = { 1, 0.82, 0, 0.18 }
local GOLD_TINT = { 1, 0.82, 0, 0.14 }
local PLATE_HEIGHT = 18
local PLATE_PAD = 16
local PICKED_HEIGHT = DEFAULT_HEIGHT.picked
local PICKED_ICON = 16
local PICKED_SUB_TOP = 21      -- the second line's top
local PICKED_SUB_LINE = 12
local PICKED_BOTTOM = 4
local PICKED_STEPPER_GAP = 8   -- left of the stepper
local TAG_GOLD = { 1, 0.82, 0 }
local TAG_DARK = { 0.10, 0.08, 0.03 }
local TAG_GREY = { 0.7, 0.7, 0.7 }
Widgets.RowListMetrics = { CARD_GAP = CARD_GAP, CARD_PAD_X = CARD_PAD_X, CARD_PAD_Y = CARD_PAD_Y, RAIL_WIDTH = RAIL_WIDTH,
    -- The room a pick row keeps at its right for a button of the least width
    -- and the gap after it (a line's rightInset puts its right text over the
    -- pick rows' right texts). From the kit's button size: nil while the kit
    -- is not loaded (in game it loads first; a pick row needs its buttons).
    PICK_BUTTON_ROOM = Widgets.BUTTON_MIN_WIDTH and (Widgets.BUTTON_MIN_WIDTH + PICK_BUTTON_GAP) }

-- Column geometry of a "cols" row: the widths of its right-aligned columns,
-- left to right, and what is kept free right of the last one (the mark
-- column, or a little air before the row's edge). The cost column is as
-- wide as an amount written to the copper ("888g 88s 88c") in the small
-- font; a number column holds four digits and the titles "Need" and "Have";
-- the mark column holds "vendor", "in list" and the craft / buy button.
-- What they leave is the name's, so they are no wider than that needs.
local COL_MARK_WIDTH = 56
local COL_COST_WIDTH = 84
local COL_NUMBER_WIDTH = 36
local COL_EDGE = 4
Widgets.RowListMetrics.COL_MARK_WIDTH = COL_MARK_WIDTH
Widgets.RowListMetrics.COL_NUMBER_WIDTH = COL_NUMBER_WIDTH
local MAX_COLUMNS = 4
local REAGENT_WIDTHS = { COL_NUMBER_WIDTH, COL_NUMBER_WIDTH, COL_NUMBER_WIDTH, COL_COST_WIDTH }
local DEFAULT_LAYOUT = { widths = REAGENT_WIDTHS, trailing = COL_MARK_WIDTH, mark = true }
local ENTRY_FLOORS = { 56, 56, 56 }
local ORDER_FLOORS = { COL_NUMBER_WIDTH, 56, 60, 60 }
Widgets.RowListMetrics.ENTRY_FLOORS = ENTRY_FLOORS
Widgets.RowListMetrics.ORDER_FLOORS = ORDER_FLOORS
Widgets.RowListMetrics.NAME_FLOOR = NAME_FLOOR
Widgets.RowListMetrics.ENTRY_EDGE = COL_EDGE
-- "profit": the Profit tab's reagent table - Have (a number, room for a
-- tick), Today (an amount), buying all and only this one missing (amounts to
-- the copper). Its rows' `indent` counts levels (0 to 3), ten pixels each: at
-- list width 416, in a card, a name three levels in keeps 82.
local PROFIT_WIDTHS = { COL_NUMBER_WIDTH, 68, 74, COL_COST_WIDTH }
local MAX_INDENT_LEVEL = 3
local LAYOUTS = {
    nomark = { widths = REAGENT_WIDTHS, trailing = COL_EDGE },
    profit = { widths = PROFIT_WIDTHS, trailing = COL_EDGE, indentStep = 10 },
    order = { widths = ORDER_FLOORS, fit = "order", trailing = COL_EDGE, indentStep = 14, height = 22,
        minAlpha = 0.55, nameTooltip = true },
}

local function Font(name)
    return _G[name] or name
end

local function SetColor(fontString, color, default)
    color = color or default
    fontString:SetTextColor(color[1] or color.r, color[2] or color.g, color[3] or color.b)
end

local function SetBackground(row, color)
    if color then
        row.bg:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
        row.bg:Show()
    else
        row.bg:Hide()
    end
end

local function Coins(text)
    return Widgets.Coins and Widgets.Coins(text) or text
end

-- The frame tooltips go beside, when the list was given one (a row, or the
-- button on it).
local function TooltipAnchor(owner)
    local list = owner.rowList
    if not list and owner.GetParent then
        local parent = owner:GetParent()
        list = parent and parent.rowList
    end
    return list and list.tooltipAnchor
end

local function ShowTooltip(owner, desc)
    if not (desc.itemId or desc.tooltip) then return end
    local anchor = TooltipAnchor(owner)
    if anchor then
        GameTooltip:SetOwner(owner, "ANCHOR_NONE")
        GameTooltip:SetPoint("TOP", owner, "TOP", 0, 0)
        GameTooltip:SetPoint("LEFT", anchor, "RIGHT", 2, 0)
    else
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    end
    if desc.itemId then
        GameTooltip:SetItemByID(desc.itemId)
        if desc.tooltip and #desc.tooltip > 0 then
            GameTooltip:AddLine(" ")
        end
    end
    for _, line in ipairs(desc.tooltip or {}) do
        GameTooltip:AddLine(Coins(line.text or line[1]), line.r or line[2] or 1, line.g or line[3] or 1,
            line.b or line[4] or 1, true)
    end
    GameTooltip:Show()
end

-- Hover, click and tooltip of a row (every interactive kind).
local function SetRowScripts(row, desc)
    row:SetScript("OnClick", function(_, mouseButton)
        if desc.link and IsShiftKeyDown() then
            HandleModifiedItemClick(desc.link)
            return
        end
        if desc.onClick then desc.onClick(mouseButton) end
    end)
    row:SetScript("OnEnter", function(self)
        if desc.hoverBg then SetBackground(self, desc.hoverBg) end
        ShowTooltip(self, desc)
    end)
    row:SetScript("OnLeave", function(self)
        SetBackground(self, desc.bg)
        GameTooltip:Hide()
    end)
end

-- A name that did not fit goes first into the row's tooltip, unless the
-- item's own tooltip is there to name it.
local function NameInTooltip(row, desc, name)
    if desc.itemId then return end
    local lines = desc.tooltip or {}
    if lines[1] and (lines[1].text or lines[1][1]) == name then return end
    local all = { { text = name } }
    for _, line in ipairs(lines) do all[#all + 1] = line end
    SetRowScripts(row, setmetatable({ tooltip = all }, { __index = desc }))
end

local function ClearRowScripts(row)
    row:SetScript("OnClick", nil)
    row:SetScript("OnEnter", nil)
    row:SetScript("OnLeave", nil)
    for _, key in ipairs({ "button", "button2" }) do
        local button = row[key]
        if button then
            button:SetScript("OnClick", nil)
            button:SetScript("OnEnter", nil)
            button:Hide()
        end
        -- (A line keeps a small and a full-size button per key.)
        for _, kept in pairs(row.buttonKinds and row.buttonKinds[key] or {}) do
            kept:SetScript("OnClick", nil)
            kept:SetScript("OnEnter", nil)
            kept:Hide()
        end
    end
    -- What the new kinds and the line extras carry.
    for _, key in ipairs({ "chips", "buttons" }) do
        for _, button in ipairs(row[key] or {}) do
            button:SetScript("OnClick", nil)
            button:SetScript("OnEnter", nil)
            button:SetScript("OnLeave", nil)
            button:Hide()
        end
    end
    for _, key in ipairs({ "toggle", "action", "chevron" }) do
        local button = row[key]
        if button then
            button:SetScript("OnClick", nil)
            button:Hide()
        end
    end
    for _, cell in pairs(row.colButtons or {}) do
        cell:SetScript("OnClick", nil)
        cell:SetScript("OnEnter", nil)
        cell:Hide()
    end
    for _, plate in pairs(row.colPlates or {}) do
        plate:SetScript("OnClick", nil)
        plate:SetScript("OnEnter", nil)
        plate:Hide()
    end
    row.stepperSpec = nil
    if row.stepper then
        row.stepper.box:ClearFocus()   -- (as the client does for a hidden box)
        row.stepper:Hide()
    end
    row.inputSpec = nil
    if row.input then row.input:ClearFocus() end   -- (as the client does for a hidden box)
    for _, badge in ipairs(row.badges or {}) do badge:Hide() end
    if row.box then row.box:Hide() end
    if row.after then row.after:Hide() end
    row.desc = nil
end

-- A stock button on a row, made the first time a row needs one: a small one
-- (the small fonts), or with `full` the kit's full-size one. A row keeps one
-- of each kind per key; row[key] is the one in use, the other is hidden.
local function RowButton(row, key, full)
    row.buttonKinds = row.buttonKinds or {}
    local kinds = row.buttonKinds[key] or {}
    row.buttonKinds[key] = kinds
    local kind = full and "full" or "small"
    local button = kinds[kind]
    if not button then
        if full then
            button = Widgets.CreateButton(row, "", nil)
        else
            button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
            button:SetNormalFontObject(Font("GameFontNormalSmall"))
            button:SetHighlightFontObject(Font("GameFontHighlightSmall"))
            button:SetDisabledFontObject(Font("GameFontDisableSmall"))
        end
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)
        kinds[kind] = button
    end
    local other = kinds[full and "small" or "full"]
    if other then other:Hide() end
    row[key] = button
    return button
end

-- Show a descriptor's button on a row, right-aligned at `rightOffset` from the
-- row's right edge: small (`width`, at most 20 high), or full size (spec.full).
-- Returns the width it takes (0 when there is none).
local function ApplyButton(row, key, spec, rightOffset, height)
    if not spec then
        if row[key] then row[key]:Hide() end
        return 0
    end
    local button = RowButton(row, key, spec.full)
    local width
    if spec.full then
        Widgets.SetButton(button, Coins(spec.text or ""), false)
        width = button:GetWidth()
    else
        width = spec.width or 60
        button:SetSize(width, math.min(20, height))
        button:SetText(spec.text)
    end
    button:ClearAllPoints()
    button:SetPoint("RIGHT", row, "RIGHT", -rightOffset, 0)
    button:SetEnabled(spec.enabled ~= false)
    -- The stock template takes left clicks only.
    if spec.rightClick then
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    else
        button:RegisterForClicks("LeftButtonUp")
    end
    button:SetScript("OnClick", function(_, mouseButton)
        if spec.onClick then spec.onClick(mouseButton) end
    end)
    button:SetScript("OnEnter", function(self)
        if spec.tooltip then ShowTooltip(self, { tooltip = spec.tooltip }) end
    end)
    button:Show()
    return width + 4
end

-- A small plate with a text: a box with `.text`.
local function MakeTag(parent, style)
    local tag = Widgets.CreateBox(parent, style)
    tag.text = tag:CreateFontString(nil, "OVERLAY", Widgets.Fonts.label)
    tag.text:SetPoint("CENTER", tag, "CENTER", 0, 0)
    return tag
end

-- Put `text` on a tag and size the plate to it; returns the plate's width.
local function SetTag(tag, text, color)
    tag.text:SetText(Coins(text))
    SetColor(tag.text, color, TAG_GREY)
    local width = math.ceil(Widgets.OneLineWidth(tag.text)) + TAG_PAD
    tag:SetSize(width, TAG_HEIGHT)
    return width
end

-- The text button at the right of a chips / actions row; returns its width.
local function ApplyToggle(row, spec, anchor)
    local button = row.toggle
    if not spec then
        if button then button:Hide() end
        return 0
    end
    if not button then
        button = Widgets.CreateTextButton(row)
        row.toggle = button
    end
    button:Set(Coins(spec.text or ""), spec.up and "up" or "down")
    button:ClearAllPoints()
    button:SetPoint(anchor, row, anchor, -2, anchor == "BOTTOMRIGHT" and 2 or 0)
    button:SetScript("OnClick", function()
        if spec.onClick then spec.onClick() end
    end)
    button:Show()
    return button:GetWidth()
end

-- The action (a text button) at the right end of a line; returns the room it takes.
local function ApplyAction(row, spec, rightOffset)
    local button = row.action
    if type(spec) ~= "table" then
        if button then button:Hide() end
        return 0
    end
    if not button then
        button = Widgets.CreateTextButton(row)
        row.action = button
    end
    button:Set(Coins(spec.text or ""), nil)
    button:ClearAllPoints()
    button:SetPoint("RIGHT", row, "RIGHT", -rightOffset, 0)
    button:SetScript("OnClick", function()
        if spec.onClick then spec.onClick() end
    end)
    button:Show()
    return button:GetWidth() + 6
end

-- The chevron of a recipe row or a fold head: a text button with no text,
-- only the kit's arrow (down while closed, up while open). Shown when
-- `toggle` is "open" or "closed"; a click is the row's onClick. Returns its
-- width (0 when there is none); the caller places it.
local CHEVRON_HIT_WIDTH = 24
local function ApplyChevron(row, toggle, onClick)
    local button = row.chevron
    if toggle ~= "open" and toggle ~= "closed" then
        if button then button:Hide() end
        return 0
    end
    if not button then
        button = Widgets.CreateTextButton(row)
        row.chevron = button
    end
    button:Set("", toggle == "open" and "up" or "down")
    -- A click area wider than the arrow (WoW Forever: SetHitRectInsets,
    -- SimpleFrameAPIDocumentation.lua:1315; negative insets grow it); the
    -- caller grows it to the row's height (SetChevronHeight).
    local side = -math.max(0, math.floor((CHEVRON_HIT_WIDTH - button:GetWidth()) / 2))
    button.hitSide = side
    if button.SetHitRectInsets then button:SetHitRectInsets(side, side, 0, 0) end
    button:SetScript("OnClick", function(_, mouseButton)
        if onClick then onClick(mouseButton or "LeftButton") end
    end)
    button:Show()
    return button:GetWidth()
end

-- The chevron's click area as tall as the row: `above` and `below` are the
-- pixels between the arrow and the row's top and bottom.
local function SetChevronReach(row, above, below)
    local button = row.chevron
    if button and button.SetHitRectInsets then
        button:SetHitRectInsets(button.hitSide or 0, button.hitSide or 0, -math.max(0, above), -math.max(0, below))
    end
end

-- An icon given as an item id is that item's icon (WoW Forever:
-- C_Item.GetItemIconByID, ItemDocumentation.lua:611); a path is used as it is.
local function IconTexture(icon)
    if type(icon) == "number" and C_Item and C_Item.GetItemIconByID then
        return C_Item.GetItemIconByID(icon) or QUESTION_ICON
    end
    return icon
end

-- The amount box of a line, made the first time a line needs one; it calls
-- the onCommit of the descriptor drawn last (row.inputSpec).
local function LineInput(row)
    if not row.input then
        row.input = Widgets.CreateAmountInput(row, nil, INPUT_WIDTH, function(text)
            local spec = row.inputSpec
            if spec and spec.onCommit then return spec.onCommit(text) end
            return false
        end)
    end
    return row.input
end

-- A stock button of the full size on a row (actions, pick), made once per key.
local function FullButton(row, list, key, index)
    local holder = key and row or list
    local slot = key or index
    local button = holder[slot]
    if not button then
        button = Widgets.CreateButton(row, "", nil)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)
        holder[slot] = button
    end
    return button
end

local function SetFullButton(button, spec)
    Widgets.SetButton(button, Coins(spec.text or ""), spec.pressed)
    button:SetScript("OnClick", function(_, mouseButton)
        if spec.onClick then spec.onClick(mouseButton) end
    end)
    button:SetScript("OnEnter", function(self)
        if spec.tooltip then ShowTooltip(self, { tooltip = spec.tooltip }) end
    end)
    button:Show()
end

-- Row kinds: build once, apply per render ------------------------------------

local KINDS = {}

KINDS.line = {
    build = function(content)
        local row = CreateFrame("Button", nil, content)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("LEFT", 2, 0)
        row.lead = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        row.lead:SetJustifyH("LEFT")
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetJustifyH("LEFT")
        row.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.right:SetJustifyH("RIGHT")
        return row
    end,
    apply = function(row, desc, width, height)
        local x = 4
        if desc.box then
            if not row.box then
                row.box = Widgets.CreateBox(row.rowList.content, desc.box)
            end
            row.box:SetStyle(desc.box)
            row.box:ClearAllPoints()
            row.box:SetAllPoints(row)
            row.box:SetFrameLevel(row.rowList.levels.box)
            -- (A child of the list's content, not of the row: it takes the
            -- row's alpha itself, on every render.)
            row.box:SetAlpha(desc.alpha or 1)
            row.box:Show()
        elseif row.box then
            row.box:Hide()
        end
        if desc.icon then
            row.icon:SetTexture(desc.icon)
            row.icon:Show()
            x = 22
        else
            row.icon:Hide()
        end
        if desc.lead then
            local leadWidth = desc.leadWidth or 62
            row.lead:ClearAllPoints()
            row.lead:SetPoint("LEFT", row, "LEFT", x, 0)
            row.lead:SetWidth(leadWidth)
            row.lead:SetText(Coins(desc.lead))
            SetColor(row.lead, desc.leadColor, { 1, 0.82, 0 })
            row.lead:Show()
            x = x + leadWidth
        else
            row.lead:Hide()
        end

        -- A full-size button needs a taller row.
        if (desc.button and desc.button.full) or (desc.button2 and desc.button2.full) then
            height = math.max(height, LINE_FULL_HEIGHT)
        end
        local rightOffset = 4 + (desc.rightInset or 0)
        rightOffset = rightOffset + ApplyAction(row, desc.action, rightOffset)
        rightOffset = rightOffset + ApplyButton(row, "button", desc.button, rightOffset, height)
        rightOffset = rightOffset + ApplyButton(row, "button2", desc.button2, rightOffset, height)

        row.right:ClearAllPoints()
        row.right:SetPoint("RIGHT", row, "RIGHT", -rightOffset, 0)
        row.right:SetText(Coins(desc.right or ""))
        SetColor(row.right, desc.rightColor, { 1, 1, 1 })

        row.text:SetFontObject(Font(desc.font or "GameFontHighlightSmall"))
        row.text:ClearAllPoints()
        row.text:SetPoint("LEFT", row, "LEFT", x, 0)
        if desc.right and desc.right ~= "" then
            row.text:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
        else
            row.text:SetPoint("RIGHT", row, "RIGHT", -rightOffset, 0)
        end
        row.text:SetWordWrap(desc.wrap and true or false)
        row.text:SetText(Coins(desc.text or ""))
        SetColor(row.text, desc.color, desc.sub and SUB_COLOR or { 1, 1, 1 })

        -- Badges after the text, then more text.
        local tail = not desc.wrap and ((desc.badges and #desc.badges > 0) or desc.after or desc.input)
        for _, badge in ipairs(row.badges or {}) do badge:Hide() end
        if row.after then row.after:Hide() end
        row.inputSpec = nil
        if not (tail and desc.input) and row.input then row.input:Hide() end
        if tail then
            local rightRoom = (desc.right and desc.right ~= "") and (Widgets.OneLineWidth(row.right) + 6) or 0
            -- The text gives way to the amount box and the badges after it.
            local boxRoom = desc.input and (INPUT_GAP + (desc.input.width or INPUT_WIDTH) + INPUT_GAP) or 0
            local badgeRoom = (desc.badges and #desc.badges > 0)
                and (4 + #desc.badges * (BADGE_SIZE + BADGE_GAP) + BADGE_GAP) or 0
            local textW = math.ceil(Widgets.OneLineWidth(row.text))
            textW = math.min(textW, math.max(40, width - x - rightOffset - rightRoom - boxRoom - badgeRoom))
            row.text:ClearAllPoints()
            row.text:SetPoint("LEFT", row, "LEFT", x, 0)
            row.text:SetWidth(textW)
            local cursor = x + textW
            if desc.input then
                -- The amount box right after the text.
                local box = LineInput(row)
                local boxW = desc.input.width or INPUT_WIDTH
                row.inputSpec = desc.input
                cursor = cursor + INPUT_GAP
                box:SetSize(boxW, INPUT_HEIGHT)
                box:ClearAllPoints()
                box:SetPoint("LEFT", row, "LEFT", cursor, 0)
                box:SetValueText(desc.input.text or "")
                box:Show()
                cursor = cursor + boxW + INPUT_GAP
                height = math.max(height, LINE_INPUT_HEIGHT)
            end
            if desc.badges and #desc.badges > 0 then
                row.badges = row.badges or {}
                cursor = cursor + 4
                for i, label in ipairs(desc.badges) do
                    local badge = row.badges[i]
                    if not badge then
                        badge = Widgets.CreateBadge(row, BADGE_SIZE)
                        row.badges[i] = badge
                    end
                    local style = type(label) == "table" and label.style or "plain"
                    badge:Set(Coins(type(label) == "table" and label.text or tostring(label)), style)
                    badge:ClearAllPoints()
                    badge:SetPoint("LEFT", row, "LEFT", cursor, 0)
                    badge:Show()
                    cursor = cursor + BADGE_SIZE + BADGE_GAP
                end
                cursor = cursor + BADGE_GAP
            end
            if desc.after then
                if not row.after then
                    row.after = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                    row.after:SetJustifyH("LEFT")
                    row.after:SetWordWrap(false)
                end
                row.after:SetFontObject(Font(desc.font or "GameFontHighlightSmall"))
                row.after:ClearAllPoints()
                row.after:SetPoint("LEFT", row, "LEFT", cursor, 0)
                row.after:SetWidth(math.max(20, width - cursor - rightOffset - rightRoom))
                row.after:SetText(Coins(desc.after))
                SetColor(row.after, desc.color, desc.sub and SUB_COLOR or { 1, 1, 1 })
                row.after:Show()
            end
        end

        -- A wrapped line is as tall as its text needs.
        if desc.wrap then
            row.text:SetWidth(math.max(40, width - x - rightOffset))
            local needed = (row.text:GetStringHeight() or 0) + 6
            if needed > height then height = needed end
        end
        return height
    end,
}

KINDS.cols = {
    build = function(content)
        local row = CreateFrame("Button", nil, content)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(14, 14)
        row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row.mark = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.mark:SetJustifyH("LEFT")
        row.mark:SetPoint("LEFT", row, "RIGHT", -COL_MARK_WIDTH + 4, 0)
        -- Placed per render: a pooled row serves every layout.
        row.cols, row.colTicks, row.colSubs, row.colButtons, row.cellSpans = {}, {}, {}, {}, {}
        row.colPlates = {}
        for i = 1, MAX_COLUMNS do
            local col = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            col:SetJustifyH("RIGHT")
            row.cols[i] = col
            local tick = row:CreateTexture(nil, "OVERLAY")
            tick:SetTexture(CHIP_TICK)
            tick:SetSize(COL_CHECK, COL_CHECK)
            tick:Hide()
            row.colTicks[i] = tick
            local sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            sub:SetJustifyH("RIGHT")
            sub:SetWordWrap(false)
            sub:Hide()
            row.colSubs[i] = sub
        end
        return row
    end,
    apply = function(row, desc, width, height)
        -- Icon and text, from the left: the icon at the row's edge (2, as on
        -- "line" rows), the text after it.
        local x = 4
        if desc.icon then
            row.icon:SetTexture(desc.icon)
            row.icon:Show()
            x = 20
        else
            row.icon:Hide()
        end
        local header = desc.header
        local layout = LAYOUTS[desc.layout] or DEFAULT_LAYOUT
        local widths = layout.fit and row.rowList.columnWidths[layout.fit] or layout.widths
        -- Columns from the right edge inwards. The text ends where the
        -- first column with something in it begins. A ticked cell keeps
        -- the tick's room right of its number; a line under a value lifts
        -- the value and makes the row 30 high.
        local right = layout.trailing
        local textEnd = right
        local hasSub = false
        local cells = {}
        for i = MAX_COLUMNS, 1, -1 do
            local col, tick, sub = row.cols[i], row.colTicks[i], row.colSubs[i]
            local cellButton = row.colButtons[i]
            row.cellSpans[i] = nil
            if widths[i] then
                local value = desc.cols and desc.cols[i] or ""
                local subText = desc.colSubs and desc.colSubs[i] or ""
                local checked = desc.colChecks and desc.colChecks[i]
                local checkRoom = checked and COL_CHECK_ROOM or 0
                local y = subText ~= "" and COL_VALUE_LIFT or 0
                col:SetFontObject(Font(desc.colFonts and desc.colFonts[i]
                    or (header and "GameFontNormalSmall" or "GameFontHighlightSmall")))
                col:ClearAllPoints()
                col:SetWidth(widths[i] - checkRoom)
                col:SetPoint("RIGHT", row, "RIGHT", -(right + checkRoom), y)
                col:SetText(Coins(value))
                SetColor(col, desc.colColors and desc.colColors[i], header and { 1, 0.82, 0 } or { 1, 1, 1 })
                col:Show()
                if checked then
                    tick:ClearAllPoints()
                    tick:SetPoint("RIGHT", row, "RIGHT", -right, y)
                    tick:Show()
                else
                    tick:Hide()
                end
                if subText ~= "" then
                    sub:ClearAllPoints()
                    sub:SetWidth(widths[i])
                    sub:SetPoint("RIGHT", row, "RIGHT", -right, -COL_SUB_DROP)
                    sub:SetText(Coins(subText))
                    SetColor(sub, nil, SUB_COLOR)
                    sub:Show()
                    hasSub = true
                else
                    sub:SetText("")
                    sub:Hide()
                end
                row.cellSpans[i] = { right = right, width = widths[i] }
                local spec = desc.colButtons and desc.colButtons[i]
                local plate = row.colPlates[i]
                -- (A plate without a text is no button at all.)
                if spec and spec.plate and value == "" then spec = nil end
                if spec and spec.plate then
                    -- The cell's text on a small stock button.
                    if not plate then
                        plate = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
                        plate:SetNormalFontObject(Font("GameFontNormalSmall"))
                        plate:SetHighlightFontObject(Font("GameFontHighlightSmall"))
                        plate:SetScript("OnLeave", function() GameTooltip:Hide() end)
                        row.colPlates[i] = plate
                    end
                    local plateW = math.ceil(Widgets.OneLineWidth(col)) + PLATE_PAD
                    plate:SetSize(math.min(plateW, widths[i] - checkRoom), PLATE_HEIGHT)
                    plate:SetText(Coins(value))
                    plate:ClearAllPoints()
                    plate:SetPoint("RIGHT", row, "RIGHT", -(right + checkRoom), y)
                    if spec.rightClick then
                        plate:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                    else
                        plate:RegisterForClicks("LeftButtonUp")
                    end
                    plate:SetScript("OnClick", function(_, mouseButton)
                        if spec.onClick then spec.onClick(mouseButton) end
                    end)
                    plate:SetScript("OnEnter", function(self)
                        if spec.tooltip then ShowTooltip(self, { tooltip = spec.tooltip }) end
                    end)
                    plate:Show()
                    col:Hide()
                    if cellButton then cellButton:Hide() end
                elseif spec then
                    if plate then plate:Hide() end
                    if not cellButton then
                        cellButton = CreateFrame("Button", nil, row)
                        local glow = cellButton:CreateTexture(nil, "HIGHLIGHT")
                        glow:SetAllPoints()
                        glow:SetColorTexture(1, 1, 1, 0.08)
                        cellButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
                        row.colButtons[i] = cellButton
                    end
                    cellButton:ClearAllPoints()
                    cellButton:SetPoint("RIGHT", row, "RIGHT", -right, 0)
                    cellButton:SetScript("OnClick", function(_, mouseButton)
                        if spec.onClick then spec.onClick(mouseButton) end
                    end)
                    cellButton:SetScript("OnEnter", function(self)
                        if spec.tooltip then ShowTooltip(self, { tooltip = spec.tooltip }) end
                    end)
                    cellButton:Show()
                    cells[#cells + 1] = { button = cellButton, width = widths[i] }
                else
                    if plate then plate:Hide() end
                    if cellButton then cellButton:Hide() end
                end
                right = right + widths[i]
                if value ~= "" then textEnd = right end
            else
                col:SetText("")
                col:Hide()
                tick:Hide()
                sub:SetText("")
                sub:Hide()
                if cellButton then cellButton:Hide() end
                if row.colPlates[i] then row.colPlates[i]:Hide() end
            end
        end
        -- The gold column: behind the texts, the whole height of the row (the
        -- last column takes the room right of it too).
        local gold = desc.goldCol and row.cellSpans[desc.goldCol]
        if gold then
            if not row.gold then
                row.gold = row:CreateTexture(nil, "BORDER")
                row.gold:SetColorTexture(GOLD_TINT[1], GOLD_TINT[2], GOLD_TINT[3], GOLD_TINT[4])
            end
            local edge = desc.goldCol == #widths and 0 or gold.right
            row.gold:ClearAllPoints()
            row.gold:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0 - edge, 0)
            row.gold:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0 - edge, 0)
            row.gold:SetWidth(gold.right + gold.width - edge)
            row.gold:Show()
        elseif row.gold then
            row.gold:Hide()
        end
        if layout.minAlpha then row:SetAlpha(math.max(layout.minAlpha, desc.alpha or 1)) end
        if hasSub then height = math.max(height, COL_SUB_HEIGHT) end
        for _, cell in ipairs(cells) do
            cell.button:SetSize(cell.width, height)
        end
        row.text:SetFontObject(Font(header and "GameFontNormalSmall" or "GameFontHighlightSmall"))
        row.text:ClearAllPoints()
        row.text:SetPoint("LEFT", row, "LEFT", x, 0)
        row.text:SetText(Coins(desc.text or ""))
        SetColor(row.text, desc.color, header and { 1, 0.82, 0 } or { 1, 1, 1 })
        -- The room the name has before the first column with something in it.
        local nameRoom = width - x - textEnd - 2
        if desc.tag then
            -- A small plate after the name; the name gives way to it.
            if not row.tag then row.tag = MakeTag(row, "well") end
            local plate = SetTag(row.tag, desc.tag, TAG_GREY)
            nameRoom = nameRoom - plate - TAG_GAP
            local room = math.max(20, nameRoom)
            local nameW = math.min(math.ceil(Widgets.OneLineWidth(row.text)), room)
            row.text:SetWidth(math.max(1, nameW))
            row.tag:ClearAllPoints()
            row.tag:SetPoint("LEFT", row, "LEFT", x + nameW + TAG_GAP, 0)
            row.tag:Show()
        else
            if row.tag then row.tag:Hide() end
            row.text:SetWidth(0)
            row.text:SetPoint("RIGHT", row, "RIGHT", -textEnd - 2, 0)
        end
        if layout.nameTooltip and Widgets.OneLineWidth(row.text) > nameRoom then
            NameInTooltip(row, desc, desc.text)
        end
        if not layout.mark then
            ApplyButton(row, "button", nil, 0, height)
            row.mark:SetText("")
        elseif desc.button then
            row.mark:SetText("")
            local spec = desc.button
            if not spec.width then
                spec = setmetatable({ width = COL_MARK_WIDTH - 4 }, { __index = desc.button })
            end
            ApplyButton(row, "button", spec, 2, height)
        else
            ApplyButton(row, "button", nil, 0, height)
            row.mark:SetText(Coins(desc.mark or ""))
        end
        return height
    end,
}

KINDS.step = {
    build = function(content)
        local row = CreateFrame("Button", nil, content)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(STEP_ICON, STEP_ICON)
        row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
        row.title = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.strong)
        row.title:SetJustifyH("LEFT")
        row.title:SetJustifyV("TOP")
        row.title:SetWordWrap(true)
        row.tag = MakeTag(row, "plain")
        row.tag:SetBackdropColor(TAG_GOLD[1], TAG_GOLD[2], TAG_GOLD[3], 1)
        row.tag:SetBackdropBorderColor(TAG_GOLD[1], TAG_GOLD[2], TAG_GOLD[3], 1)
        row.sub = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
        row.sub:SetJustifyH("LEFT")
        row.sub:SetJustifyV("TOP")
        row.sub:SetWordWrap(true)
        row.amount = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.strong)
        row.amount:SetJustifyH("RIGHT")
        row.caption = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.dim)
        row.caption:SetJustifyH("RIGHT")
        return row
    end,
    apply = function(row, desc, width, height)
        if desc.icon then
            row.icon:SetTexture(desc.icon)
            row.icon:Show()
        else
            row.icon:Hide()
        end
        row.amount:ClearAllPoints()
        row.amount:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, -6)
        row.amount:SetText(Coins(desc.amount or ""))
        SetColor(row.amount, desc.amountColor, { 1, 1, 1 })
        local amountW = math.ceil(Widgets.OneLineWidth(row.amount))
        row.amount:SetWidth(math.max(1, amountW))
        row.caption:ClearAllPoints()
        row.caption:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, -24)
        row.caption:SetText(Coins(desc.caption or ""))
        local captionW = math.ceil(Widgets.OneLineWidth(row.caption))
        row.caption:SetWidth(math.max(1, captionW))
        -- The title and the skill line share the room left of the amount /
        -- caption column.
        local columnW = math.max(amountW, captionW)
        local room = math.max(20, width - STEP_TEXT_X - (columnW > 0 and columnW + STEP_COLUMN_GAP or 4))

        -- The title wraps in that room, less the tag's; the tag follows the
        -- title, level with its last line (so never over the amount).
        row.title:SetText(Coins(desc.text or ""))
        SetColor(row.title, desc.color, { 1, 1, 1 })
        local tagW = 0
        if desc.tag then
            tagW = SetTag(row.tag, desc.tag, TAG_DARK) + TAG_GAP
        end
        local titleW = math.min(math.ceil(Widgets.OneLineWidth(row.title)), math.max(20, room - tagW))
        row.title:ClearAllPoints()
        row.title:SetPoint("TOPLEFT", row, "TOPLEFT", STEP_TEXT_X, -STEP_TITLE_TOP)
        row.title:SetWidth(math.max(1, titleW))
        local titleH = row.title:GetStringHeight() or 0
        if desc.tag then
            local lastLine = STEP_TITLE_TOP + math.max(STEP_TITLE_LINE, titleH) - STEP_TITLE_LINE / 2
            row.tag:ClearAllPoints()
            row.tag:SetPoint("LEFT", row, "TOPLEFT", STEP_TEXT_X + titleW + TAG_GAP, -lastLine)
            row.tag:Show()
        else
            row.tag:Hide()
        end

        -- The skill line under the title's last line, wrapping in the same
        -- room; the row is as tall as both need.
        local subTop = math.max(STEP_SUB_TOP, STEP_TITLE_TOP + titleH + STEP_LINE_GAP)
        row.sub:ClearAllPoints()
        row.sub:SetPoint("TOPLEFT", row, "TOPLEFT", STEP_TEXT_X, -subTop)
        row.sub:SetWidth(room)
        row.sub:SetText(Coins(desc.sub or ""))
        SetColor(row.sub, nil, SUB_COLOR)
        local needed = subTop + (row.sub:GetStringHeight() or 0) + STEP_SUB_BOTTOM
        return math.max(height, needed)
    end,
}

-- One chip of a chips row, made the first time a row needs it.
local function MakeChip(row)
    local chip = CreateFrame("Button", nil, row)
    chip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    chip.icon = chip:CreateTexture(nil, "ARTWORK")
    chip.icon:SetSize(CHIP_ICON, CHIP_ICON)
    chip.icon:SetPoint("LEFT", chip, "LEFT", 0, 0)
    chip.text = chip:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
    chip.text:SetJustifyH("LEFT")
    chip.text:SetWordWrap(false)
    chip.tag = MakeTag(chip, "well")
    chip.check = chip:CreateTexture(nil, "OVERLAY")
    chip.check:SetTexture(CHIP_TICK)
    chip.check:SetSize(CHIP_CHECK, CHIP_CHECK)
    return chip
end

KINDS.chips = {
    build = function(content)
        local row = CreateFrame("Button", nil, content)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        row.chips = {}
        return row
    end,
    apply = function(row, desc, width, height)
        local toggleW = ApplyToggle(row, desc.toggle, "BOTTOMRIGHT")
        local room = width - (toggleW > 0 and toggleW + TOGGLE_EDGE or 0)
        local x, line = 0, 0
        for i, spec in ipairs(desc.chips or {}) do
            local chip = row.chips[i]
            if not chip then
                chip = MakeChip(row)
                row.chips[i] = chip
            end
            if spec.icon then
                chip.icon:SetTexture(spec.icon)
                chip.icon:Show()
            else
                chip.icon:Hide()
            end
            chip.text:ClearAllPoints()
            chip.text:SetPoint("LEFT", chip, "LEFT", CHIP_TEXT_X, 0)
            chip.text:SetText(Coins(spec.text or ""))
            SetColor(chip.text, spec.color, { 1, 1, 1 })
            local textW = math.ceil(Widgets.OneLineWidth(chip.text))
            chip.text:SetWidth(math.max(1, textW))
            local w = CHIP_TEXT_X + textW
            if spec.tag then
                local plate = SetTag(chip.tag, spec.tag, TAG_GREY)
                chip.tag:ClearAllPoints()
                chip.tag:SetPoint("LEFT", chip, "LEFT", w + CHIP_TAG_GAP, 0)
                chip.tag:Show()
                w = w + plate + CHIP_TAG_GAP
            else
                chip.tag:Hide()
            end
            if spec.check then
                chip.check:ClearAllPoints()
                chip.check:SetPoint("LEFT", chip, "LEFT", w + 2, 0)
                chip.check:Show()
                w = w + CHIP_CHECK_ROOM
            else
                chip.check:Hide()
            end
            if x > 0 and x + w > room then
                x, line = 0, line + 1
            end
            chip:SetSize(w, CHIP_HEIGHT)
            chip:ClearAllPoints()
            chip:SetPoint("TOPLEFT", row, "TOPLEFT", x, -CHIP_LINE * line)
            chip:SetScript("OnClick", function(_, mouseButton)
                if desc.onClick then desc.onClick(mouseButton) end
            end)
            chip:SetScript("OnEnter", function(self)
                if spec.itemId then ShowTooltip(self, { itemId = spec.itemId }) end
            end)
            chip:SetScript("OnLeave", function() GameTooltip:Hide() end)
            chip:Show()
            x = x + w + CHIP_GAP
        end
        for i = #(desc.chips or {}) + 1, #row.chips do row.chips[i]:Hide() end
        return (line + 1) * CHIP_LINE + 4
    end,
}

KINDS.actions = {
    build = function(content)
        local row = CreateFrame("Button", nil, content)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        row.buttons = {}
        return row
    end,
    apply = function(row, desc, _, height)
        ApplyToggle(row, desc.toggle, "RIGHT")
        local x = 0
        local specs = desc.buttons or {}
        for i, spec in ipairs(specs) do
            local button = FullButton(row, row.buttons, nil, i)
            SetFullButton(button, spec)
            button:ClearAllPoints()
            button:SetPoint("LEFT", row, "LEFT", x, 0)
            x = x + button:GetWidth() + ACTION_GAP
        end
        for i = #specs + 1, #row.buttons do row.buttons[i]:Hide() end
        return height
    end,
}

KINDS.group = {
    build = function(content)
        local row = CreateFrame("Button", nil, content)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(GROUP_ICON, GROUP_ICON)
        row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
        row.text = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.title)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row.right = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.strong)
        row.right:SetJustifyH("RIGHT")
        return row
    end,
    apply = function(row, desc, _, height)
        local x = 4
        -- A fold head: the chevron first, at the left.
        local chevronW = ApplyChevron(row, desc.toggle, desc.onClick)
        if chevronW > 0 then
            row.chevron:ClearAllPoints()
            row.chevron:SetPoint("LEFT", row, "LEFT", x, 0)
            local spare = math.max(0, (height - row.chevron:GetHeight()) / 2)
            SetChevronReach(row, spare, spare)
            x = x + chevronW + 4
        end
        if desc.icon then
            row.icon:ClearAllPoints()
            row.icon:SetPoint("LEFT", row, "LEFT", x - 2, 0)
            row.icon:SetTexture(desc.icon)
            row.icon:Show()
            x = x + 18
        else
            row.icon:Hide()
        end
        row.right:ClearAllPoints()
        row.right:SetPoint("RIGHT", row, "RIGHT", -(4 + (desc.rightInset or 0)), 0)
        row.right:SetText(Coins(desc.right or ""))
        SetColor(row.right, desc.rightColor, { 1, 1, 1 })
        row.text:ClearAllPoints()
        row.text:SetPoint("LEFT", row, "LEFT", x, 0)
        row.text:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
        row.text:SetText(Coins(desc.text or ""))
        SetColor(row.text, desc.color, { 1, 0.82, 0 })
        return height
    end,
}

-- One outcome column of a recipe row: caption, amount, line under it.
local function MakeOutcome(row)
    local out = {}
    out.caption = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.dim)
    out.amount = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.strong)
    out.under = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.dim)
    for _, key in ipairs({ "caption", "amount", "under" }) do
        out[key]:SetJustifyH("RIGHT")
        out[key]:SetWordWrap(false)
    end
    return out
end

local OUTCOME_TOPS = { caption = OUTCOME_CAPTION_TOP, amount = OUTCOME_AMOUNT_TOP, under = OUTCOME_UNDER_TOP }
local OUTCOME_LINES = { caption = RECIPE_SMALL_LINE - 1, amount = RECIPE_LINE, under = RECIPE_SMALL_LINE - 1 }

KINDS.recipe = {
    build = function(content)
        local row = CreateFrame("Button", nil, content)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(RECIPE_ICON, RECIPE_ICON)
        row.icon:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -RECIPE_TEXT_TOP)
        row.text = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.strong)
        row.text:SetJustifyH("LEFT")
        row.text:SetJustifyV("TOP")
        row.text:SetWordWrap(true)
        row.sub = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
        row.sub:SetJustifyH("LEFT")
        row.sub:SetJustifyV("TOP")
        row.sub:SetWordWrap(true)
        row.outcomes = { MakeOutcome(row), MakeOutcome(row) }
        row.tagPlates = {}
        return row
    end,
    apply = function(row, desc, width, height)
        if desc.icon then
            row.icon:SetTexture(IconTexture(desc.icon))
            row.icon:Show()
        else
            row.icon:Hide()
        end
        -- From the right: the chevron (level with the amounts), then the
        -- outcomes, the last one nearest the chevron.
        local right = 4
        local chevronW = ApplyChevron(row, desc.toggle, desc.onClick)
        if chevronW > 0 then
            row.chevron:ClearAllPoints()
            row.chevron:SetPoint("TOPRIGHT", row, "TOPRIGHT", -right, -OUTCOME_AMOUNT_TOP)
            right = right + chevronW + CHEVRON_GAP
        end
        local outcomes = desc.outcomes or {}
        local outBottom = chevronW > 0 and (OUTCOME_AMOUNT_TOP + RECIPE_LINE) or 0
        local anyOutcome = false
        for i = #row.outcomes, 1, -1 do
            local out, spec = row.outcomes[i], outcomes[i]
            if spec then
                local columnW = 0
                local values = { caption = spec.caption, amount = spec.text, under = spec.under }
                for key in pairs(OUTCOME_TOPS) do
                    -- (Every line set, an absent one empty: a reused row keeps none.)
                    local value = values[key]
                    local fs = out[key]
                    fs:SetText(Coins(value or ""))
                    if value and value ~= "" then
                        columnW = math.max(columnW, math.ceil(Widgets.OneLineWidth(fs)))
                        outBottom = math.max(outBottom, OUTCOME_TOPS[key] + OUTCOME_LINES[key])
                    end
                end
                for key in pairs(OUTCOME_TOPS) do
                    local fs = out[key]
                    fs:ClearAllPoints()
                    fs:SetPoint("TOPRIGHT", row, "TOPRIGHT", -right, -OUTCOME_TOPS[key])
                    fs:SetWidth(math.max(1, columnW))
                    if fs:GetText() ~= "" then fs:Show() else fs:Hide() end
                end
                SetColor(out.amount, spec.color, { 1, 1, 1 })
                SetColor(out.caption, nil, SUB_COLOR)
                SetColor(out.under, nil, SUB_COLOR)
                right = right + columnW + OUTCOME_GAP
                anyOutcome = true
            else
                for key in pairs(OUTCOME_TOPS) do
                    out[key]:SetText("")
                    out[key]:Hide()
                end
            end
        end
        -- (The gap after the last outcome becomes the gap before the name.)
        if anyOutcome then right = right - OUTCOME_GAP + RECIPE_COLUMN_GAP end

        -- The name wraps in the room left of them.
        local room = math.max(20, width - RECIPE_TEXT_X - right)
        local full = math.max(20, width - RECIPE_TEXT_X - 4)
        row.text:ClearAllPoints()
        row.text:SetPoint("TOPLEFT", row, "TOPLEFT", RECIPE_TEXT_X, -RECIPE_TEXT_TOP)
        row.text:SetWidth(room)
        row.text:SetText(Coins(desc.text or ""))
        SetColor(row.text, desc.color, { 1, 1, 1 })
        local textH = math.max(RECIPE_LINE, row.text:GetStringHeight() or 0)
        local bottom = math.max(outBottom, RECIPE_TEXT_TOP + textH)

        -- The grey line under the name: beside the outcomes when it fits
        -- there on one line, else under them, as wide as the row.
        local subText = desc.sub or ""
        row.sub:SetText(Coins(subText))
        SetColor(row.sub, nil, SUB_COLOR)
        row.sub:ClearAllPoints()
        if subText ~= "" then
            local subTop = math.max(RECIPE_SUB_TOP, RECIPE_TEXT_TOP + textH + RECIPE_LINE_GAP)
            local subW = full
            if subTop < outBottom then
                if math.ceil(Widgets.OneLineWidth(row.sub)) <= room then
                    subW = room
                else
                    subTop = outBottom + RECIPE_LINE_GAP
                end
            end
            row.sub:SetPoint("TOPLEFT", row, "TOPLEFT", RECIPE_TEXT_X, -subTop)
            row.sub:SetWidth(subW)
            row.sub:Show()
            bottom = math.max(bottom, subTop + math.max(RECIPE_SMALL_LINE, row.sub:GetStringHeight() or 0))
        else
            row.sub:Hide()
        end

        -- Tags: plates on lines of their own, right-aligned, wrapping as wholes.
        local tags = desc.tags or {}
        local lines, line, lineW = {}, nil, 0
        for i, text in ipairs(tags) do
            local plate = row.tagPlates[i]
            if not plate then
                plate = MakeTag(row, "well")
                row.tagPlates[i] = plate
            end
            local w = SetTag(plate, text, TAG_GREY)
            if line and lineW + TAG_PLATE_GAP + w > full then line = nil end
            if not line then
                line = { plates = {}, widths = {} }
                lines[#lines + 1] = line
                lineW = w
            else
                lineW = lineW + TAG_PLATE_GAP + w
            end
            line.plates[#line.plates + 1] = plate
            line.widths[#line.widths + 1] = w
        end
        for i = #tags + 1, #row.tagPlates do row.tagPlates[i]:Hide() end
        local top = bottom + TAG_LINE_GAP
        for _, l in ipairs(lines) do
            local offset = 4
            for j = #l.plates, 1, -1 do
                local plate = l.plates[j]
                plate:ClearAllPoints()
                plate:SetPoint("TOPRIGHT", row, "TOPRIGHT", -offset, -top)
                plate:Show()
                offset = offset + l.widths[j] + TAG_PLATE_GAP
            end
            bottom = top + TAG_HEIGHT
            top = bottom + TAG_LINE_GAP
        end
        height = math.max(height, bottom + RECIPE_BOTTOM)
        if chevronW > 0 then
            SetChevronReach(row, OUTCOME_AMOUNT_TOP, height - OUTCOME_AMOUNT_TOP - row.chevron:GetHeight())
        end
        return height
    end,
}

-- The head of the Profit tab's reagent table: the name's title, the column
-- titles (they may wrap upwards) and over the last two columns a caption
-- with a thin line under it.
KINDS.head = {
    build = function(content)
        local row = CreateFrame("Button", nil, content)
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row.caption = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        row.caption:SetJustifyH("CENTER")
        row.caption:SetWordWrap(false)
        row.rule = row:CreateTexture(nil, "ARTWORK")
        row.rule:SetColorTexture(RAIL_COLOR[1], RAIL_COLOR[2], RAIL_COLOR[3], RAIL_COLOR[4])
        row.cols = {}
        for i = 1, MAX_COLUMNS do
            local col = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            col:SetJustifyH("RIGHT")
            col:SetJustifyV("BOTTOM")
            col:SetWordWrap(true)
            row.cols[i] = col
        end
        return row
    end,
    apply = function(row, desc, _, height)
        local layout = LAYOUTS[desc.layout or "profit"] or LAYOUTS.profit
        local widths = layout.widths
        local right = layout.trailing
        local spans = {}
        local titlesH = 0
        for i = MAX_COLUMNS, 1, -1 do
            local col = row.cols[i]
            if widths[i] then
                spans[i] = { right = right, width = widths[i] }
                col:ClearAllPoints()
                col:SetWidth(widths[i])
                col:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -right, HEAD_BOTTOM)
                col:SetText(Coins(desc.cols and desc.cols[i] or ""))
                SetColor(col, nil, SUB_COLOR)
                col:Show()
                titlesH = math.max(titlesH, col:GetStringHeight() or 0)
                right = right + widths[i]
            else
                col:SetText("")
                col:Hide()
            end
        end
        row.text:ClearAllPoints()
        row.text:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 4, HEAD_BOTTOM)
        row.text:SetPoint("RIGHT", row, "RIGHT", -right - 2, 0)
        row.text:SetText(Coins(desc.text or ""))
        SetColor(row.text, nil, SUB_COLOR)
        -- The caption over the last two columns.
        local last, before = spans[#widths], spans[#widths - 1]
        if desc.caption and desc.caption ~= "" and last and before then
            local spanW = last.width + before.width
            row.caption:ClearAllPoints()
            row.caption:SetPoint("TOPRIGHT", row, "TOPRIGHT", -last.right, -HEAD_CAPTION_TOP)
            row.caption:SetWidth(spanW)
            row.caption:SetText(Coins(desc.caption))
            row.caption:Show()
            row.rule:ClearAllPoints()
            row.rule:SetPoint("TOPRIGHT", row, "TOPRIGHT", -last.right, -(HEAD_TITLES_TOP - 2))
            row.rule:SetSize(spanW, 1)
            row.rule:Show()
        else
            row.caption:SetText("")
            row.caption:Hide()
            row.rule:Hide()
        end
        return math.max(height, HEAD_TITLES_TOP + titlesH + HEAD_BOTTOM)
    end,
}

KINDS.pick = {
    build = function(content)
        local row = CreateFrame("Button", nil, content)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(PICK_ICON, PICK_ICON)
        row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
        row.text = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.strong)
        row.text:SetJustifyH("LEFT")
        row.text:SetJustifyV("TOP")
        row.text:SetWordWrap(true)
        row.sub = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.dim)
        row.sub:SetJustifyH("LEFT")
        row.sub:SetJustifyV("TOP")
        row.sub:SetWordWrap(true)
        row.right = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
        row.right:SetJustifyH("RIGHT")
        row.right2 = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
        row.right2:SetJustifyH("RIGHT")
        return row
    end,
    apply = function(row, desc, width, height)
        if desc.icon then
            row.icon:SetTexture(desc.icon)
            row.icon:Show()
        else
            row.icon:Hide()
        end
        local rightOffset = 4
        if desc.button then
            local button = FullButton(row, nil, "button")
            SetFullButton(button, desc.button)
            button:ClearAllPoints()
            button:SetPoint("RIGHT", row, "RIGHT", -rightOffset, 0)
            rightOffset = rightOffset + button:GetWidth() + PICK_BUTTON_GAP
        elseif row.button then
            row.button:Hide()
        end
        local rightW = 0
        for _, key in ipairs({ "right", "right2" }) do
            local fs = row[key]
            fs:ClearAllPoints()
            fs:SetPoint("RIGHT", row, "RIGHT", -rightOffset, key == "right" and 8 or -8)
            fs:SetText(Coins(desc[key] or ""))
            SetColor(fs, desc[key .. "Color"], { 1, 1, 1 })
            local w = math.ceil(Widgets.OneLineWidth(fs))
            fs:SetWidth(math.max(1, w))
            rightW = math.max(rightW, w)
        end
        -- The name and the line under it wrap left of the right texts and
        -- the button; the row is as tall as they need.
        local room = math.max(20, width - PICK_TEXT_X - rightOffset - (rightW > 0 and rightW + 8 or 0))
        row.text:ClearAllPoints()
        row.text:SetPoint("TOPLEFT", row, "TOPLEFT", PICK_TEXT_X, -PICK_TEXT_TOP)
        row.text:SetWidth(room)
        row.text:SetText(Coins(desc.text or ""))
        SetColor(row.text, desc.color, { 1, 1, 1 })
        local textH = row.text:GetStringHeight() or 0
        local subTop = math.max(PICK_SUB_TOP, PICK_TEXT_TOP + textH + PICK_LINE_GAP)
        row.sub:ClearAllPoints()
        row.sub:SetPoint("TOPLEFT", row, "TOPLEFT", PICK_TEXT_X, -subTop)
        row.sub:SetWidth(room)
        row.sub:SetText(Coins(desc.sub or ""))
        local needed
        if desc.sub and desc.sub ~= "" then
            needed = subTop + (row.sub:GetStringHeight() or 0) + PICK_BOTTOM
        else
            needed = PICK_TEXT_TOP + textH + PICK_BOTTOM
        end
        return math.max(height, needed)
    end,
}

KINDS.entry = {
    build = function(content)
        local row = CreateFrame("Button", nil, content)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        row.selected = row:CreateTexture(nil, "BORDER")
        row.selected:SetAllPoints()
        row.selected:SetColorTexture(SELECTED_TINT[1], SELECTED_TINT[2], SELECTED_TINT[3], SELECTED_TINT[4])
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(ENTRY_ICON, ENTRY_ICON)
        row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
        row.text = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row.mark = row:CreateTexture(nil, "OVERLAY")
        row.mark:SetTexture(MARK_TEXTURE)
        row.mark:SetVertexColor(ORANGE[1], ORANGE[2], ORANGE[3], 1)
        row.mark:SetSize(MARK_SIZE, MARK_SIZE)
        row.suffix = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.dim)
        row.suffix:SetJustifyH("LEFT")
        row.suffix:SetWordWrap(false)
        row.cells = {}
        for i = 1, 3 do
            local cell = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
            cell:SetJustifyH("RIGHT")
            cell:SetWordWrap(false)
            row.cells[i] = cell
        end
        return row
    end,
    apply = function(row, desc, width, height)
        row.selected:SetShown(desc.selected and true or false)
        local x = 4
        if desc.icon then
            row.icon:SetTexture(desc.icon)
            row.icon:Show()
            x = ENTRY_ICON + 6
        else
            row.icon:Hide()
        end
        local widths = row.rowList.columnWidths.entry
        local right = COL_EDGE
        for i = #row.cells, 1, -1 do
            local cell, spec = row.cells[i], desc.cells and desc.cells[i]
            cell:ClearAllPoints()
            cell:SetWidth(widths[i])
            cell:SetPoint("RIGHT", row, "RIGHT", -right, 0)
            cell:SetText(Coins(spec and spec.text or ""))
            SetColor(cell, spec and spec.color, { 1, 1, 1 })
            right = right + widths[i]
        end
        local suffixW = 0
        row.suffix:SetText(Coins(desc.suffix or ""))
        if desc.suffix and desc.suffix ~= "" then
            suffixW = math.ceil(Widgets.OneLineWidth(row.suffix))
            row.suffix:SetWidth(suffixW)
        end
        -- The name takes what the mark, the suffix and the cells leave.
        local room = width - x - right
            - (desc.mark and MARK_GAP + MARK_SIZE or 0)
            - (suffixW > 0 and SUFFIX_GAP + suffixW or 0)
        row.text:SetText(Coins(desc.text or ""))
        SetColor(row.text, desc.color, { 1, 1, 1 })
        local full = math.ceil(Widgets.OneLineWidth(row.text))
        local nameW = math.max(1, math.min(full, room))
        row.text:ClearAllPoints()
        row.text:SetPoint("LEFT", row, "LEFT", x, 0)
        row.text:SetWidth(nameW)
        local cursor = x + nameW
        if desc.mark then
            row.mark:ClearAllPoints()
            row.mark:SetPoint("LEFT", row, "LEFT", cursor + MARK_GAP, 0)
            row.mark:Show()
            cursor = cursor + MARK_GAP + MARK_SIZE
        else
            row.mark:Hide()
        end
        if suffixW > 0 then
            row.suffix:ClearAllPoints()
            row.suffix:SetPoint("LEFT", row, "LEFT", cursor + SUFFIX_GAP, 0)
            row.suffix:Show()
        else
            row.suffix:Hide()
        end
        if full > room then NameInTooltip(row, desc, desc.text) end
        return height
    end,
}

-- The number box of an order's recipe, made the first time a row needs one;
-- it calls the onChange of the descriptor drawn last (row.stepperSpec).
local function RowStepper(row)
    if not row.stepper then
        row.stepper = Widgets.CreateStepper(row, function(n)
            local spec = row.stepperSpec
            if spec and spec.onChange then spec.onChange(n) end
        end)
    end
    return row.stepper
end

KINDS.picked = {
    build = function(content)
        local row = CreateFrame("Button", nil, content)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(PICKED_ICON, PICKED_ICON)
        row.text = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row.tag = MakeTag(row, "well")
        row.sub = row:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
        row.sub:SetJustifyH("LEFT")
        row.sub:SetJustifyV("TOP")
        row.sub:SetWordWrap(true)
        return row
    end,
    apply = function(row, desc, width, height)
        -- Everything of the first line hangs from the top: the row may grow.
        local middle = -PICKED_HEIGHT / 2
        local x = 4
        if desc.icon then
            row.icon:ClearAllPoints()
            row.icon:SetPoint("LEFT", row, "TOPLEFT", 2, middle)
            row.icon:SetTexture(desc.icon)
            row.icon:Show()
            x = PICKED_ICON + 6
        else
            row.icon:Hide()
        end
        local right = 4
        local actionW = ApplyAction(row, desc.action, right)
        if actionW > 0 then
            row.action:ClearAllPoints()
            row.action:SetPoint("RIGHT", row, "TOPRIGHT", -right, middle)
            right = right + actionW
        end
        if desc.stepper then
            local stepper = RowStepper(row)
            row.stepperSpec = desc.stepper
            stepper:ClearAllPoints()
            stepper:SetPoint("RIGHT", row, "TOPRIGHT", -right, middle)
            stepper:Set(desc.stepper.value, desc.stepper.step)
            stepper:Show()
            right = right + stepper:GetWidth() + PICKED_STEPPER_GAP
        elseif row.stepper then
            row.stepper:Hide()
        end
        local tagW = 0
        if desc.tag then
            tagW = SetTag(row.tag, desc.tag, TAG_GREY) + TAG_GAP
        end
        local room = width - x - right - tagW
        row.text:SetText(Coins(desc.text or ""))
        SetColor(row.text, desc.color, { 1, 1, 1 })
        local full = math.ceil(Widgets.OneLineWidth(row.text))
        local nameW = math.max(1, math.min(full, room))
        row.text:ClearAllPoints()
        row.text:SetPoint("LEFT", row, "TOPLEFT", x, middle)
        row.text:SetWidth(nameW)
        if desc.tag then
            row.tag:ClearAllPoints()
            row.tag:SetPoint("LEFT", row, "TOPLEFT", x + nameW + TAG_GAP, middle)
            row.tag:Show()
        else
            row.tag:Hide()
        end
        if full > room then NameInTooltip(row, desc, desc.text) end
        row.sub:SetText(Coins(desc.sub or ""))
        if not desc.sub or desc.sub == "" then
            row.sub:Hide()
            return height
        end
        SetColor(row.sub, nil, ORANGE)
        row.sub:ClearAllPoints()
        row.sub:SetPoint("TOPLEFT", row, "TOPLEFT", x, -PICKED_SUB_TOP)
        row.sub:SetWidth(math.max(20, width - x - right))
        row.sub:Show()
        local subH = math.max(PICKED_SUB_LINE, row.sub:GetStringHeight() or 0)
        return math.max(height, PICKED_SUB_TOP + subH + PICKED_BOTTOM)
    end,
}

KINDS.sep = {
    build = function(content)
        local row = CreateFrame("Frame", nil, content)
        row.line = row:CreateTexture(nil, "ARTWORK")
        row.line:SetTexture(WHITE)
        row.line:SetVertexColor(0.4, 0.4, 0.4, 0.6)
        row.line:SetHeight(1)
        row.line:SetPoint("LEFT", 2, 0)
        row.line:SetPoint("RIGHT", -2, 0)
        return row
    end,
    apply = function(_, _, _, height)
        return height
    end,
    plain = true,   -- no scripts
}

-- The list -------------------------------------------------------------------

local RowList = {}
RowList.__index = RowList

-- Fitted columns (see the header): what the descriptors put in them, measured
-- as it is drawn, on the list's one hidden font string.

local function TextWidth(list, text, font)
    if not text or text == "" then return 0 end
    list.measure:SetFontObject(Font(font))
    list.measure:SetText(Coins(text))
    return math.ceil(Widgets.OneLineWidth(list.measure))
end

local function EntryCellWidth(list, desc, i)
    local spec = desc.cells and desc.cells[i]
    return TextWidth(list, spec and spec.text, Widgets.Fonts.body)
end

local function OrderCellWidth(list, desc, i)
    local text = desc.cols and desc.cols[i]
    local font = desc.colFonts and desc.colFonts[i]
        or (desc.header and "GameFontNormalSmall" or "GameFontHighlightSmall")
    local width = TextWidth(list, text, font)
    local button = desc.colButtons and desc.colButtons[i]
    if button and button.plate and width > 0 then width = width + PLATE_PAD end
    if desc.colChecks and desc.colChecks[i] then width = width + COL_CHECK_ROOM end
    return math.max(width, TextWidth(list, desc.colSubs and desc.colSubs[i], "GameFontDisableSmall"))
end

local FITS = {
    entry = { floors = ENTRY_FLOORS, measure = EntryCellWidth },
    order = { floors = ORDER_FLOORS, measure = OrderCellWidth },
}

local function FitName(desc)
    if desc.kind == "entry" then return "entry" end
    local layout = desc.kind == "cols" and LAYOUTS[desc.layout]
    return layout and layout.fit
end

local function FitColumns(list, descriptors)
    local fitted = {}
    for _, desc in ipairs(descriptors) do
        local name = FitName(desc)
        if name then
            local fit = FITS[name]
            local floors = list.floors[name] or fit.floors
            local widths = fitted[name]
            if not widths then
                widths = {}
                for i = 1, #fit.floors do widths[i] = floors[i] or fit.floors[i] end
                fitted[name] = widths
            end
            for i = 1, #widths do
                local need = fit.measure(list, desc, i)
                if need > 0 then widths[i] = math.max(widths[i], need + FIT_PAD) end
            end
        end
    end
    return fitted
end

-- The least widths of the fitted columns of `name` ("entry" or "order").
function RowList:SetColumnFloor(name, widths)
    local kept = {}
    for i, width in ipairs(widths) do kept[i] = width end
    self.floors[name] = kept
end

function Widgets.CreateRowList(parent, name)
    local list = setmetatable({ rows = {}, pools = {}, floors = {}, columnWidths = {} }, RowList)
    list.frame = CreateFrame("ScrollFrame", name, parent, "UIPanelScrollFrameTemplate")
    list.content = CreateFrame("Frame", nil, list.frame)
    list.content:SetSize(100, 100)
    list.frame:SetScrollChild(list.content)
    list.measure = list.content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    list.measure:Hide()
    -- The bar may hide while nothing scrolls (see the header). Both the bar
    -- and the stock handler are looked up first: without them the bar stays
    -- as the template made it.
    local bar = list.frame.ScrollBar
    if type(bar) == "table" and type(ScrollFrame_OnScrollRangeChanged) == "function" then
        list.frame.scrollBarHideable = 1
        bar:Hide()
        list.barHides = true
    end
    list.rail = list.content:CreateTexture(nil, "BACKGROUND")
    list.rail:SetColorTexture(RAIL_COLOR[1], RAIL_COLOR[2], RAIL_COLOR[3], RAIL_COLOR[4])
    list.rail:Hide()
    list.railShown = false
    list.cards = {}
    list.cardPool = Widgets.RowPool.New(function()
        return Widgets.CreateBox(list.content, "plain")
    end)
    list.badgePool = Widgets.RowPool.New(function()
        return Widgets.CreateBadge(list.content)
    end)
    for kind, def in pairs(KINDS) do
        list.pools[kind] = Widgets.RowPool.New(function()
            return def.build(list.content)
        end, (not def.plain) and ClearRowScripts or nil)
    end
    return list
end

-- Width rows are laid out to. The scroll frame has no size before its first
-- layout; `fallback` (the window's inner width) is used then.
function RowList:SetWidth(width)
    self.width = width
    self.content:SetWidth(width)
end

-- Tooltips of the rows go right of `frame` (see the header).
function RowList:SetTooltipAnchor(frame)
    self.tooltipAnchor = frame
end

-- The amount box over a cell (list:EditCell) goes away: hidden, nothing
-- committed.
local function StopEditing(list)
    local box = list.editBox
    if not box then return end
    list.editing = nil
    list.editCommit = nil
    box:Hide()
    if box:HasFocus() then box:ClearFocus() end
end

-- Put an amount box over cell `col` of row `rowIndex` (of the last render),
-- focused, holding `text`. Enter closes it and calls onCommit(text); Escape,
-- a click elsewhere and the next render close it with nothing committed.
-- A row without that cell gets none.
function RowList:EditCell(rowIndex, col, text, onCommit)
    local row = self.rows[rowIndex]
    local span = row and row.cellSpans and row.cellSpans[col]
    -- (A cell that is not there leaves an open edit alone.)
    if not span then return end
    StopEditing(self)
    local box = self.editBox
    if not box then
        local list = self
        box = Widgets.CreateAmountInput(self.content, nil, span.width, function(typed)
            local commit = list.editCommit
            StopEditing(list)
            if commit then return commit(typed) end
            return false
        end)
        box:HookScript("OnEscapePressed", function() StopEditing(list) end)
        box:HookScript("OnEditFocusLost", function() StopEditing(list) end)
        self.editBox = box
    end
    box:SetSize(span.width, EDIT_HEIGHT)
    box:ClearAllPoints()
    box:SetPoint("RIGHT", row, "RIGHT", -span.right, 0)
    box:SetFrameLevel((self.levels and self.levels.badge or ((self.content:GetFrameLevel() or 1) + 3)) + 1)
    box:SetValueText(text or "")
    box:Show()
    self.editing = { rowIndex, col }
    self.editCommit = onCommit
    box:SetFocus()
end

-- The cell being edited: rowIndex, col; nil when none.
function RowList:EditingCell()
    if self.editing then return self.editing[1], self.editing[2] end
    return nil
end

function RowList:Render(descriptors, toTop)
    StopEditing(self)
    for _, pool in pairs(self.pools) do
        pool:ReleaseAll()
    end
    self.cardPool:ReleaseAll()
    self.badgePool:ReleaseAll()
    self.rows = {}
    self.cards = {}
    -- (Before any row: the rows of a kind share their columns.)
    self.columnWidths = FitColumns(self, descriptors)
    local railX = 0
    for _, desc in ipairs(descriptors) do
        if desc.badge then railX = RAIL_WIDTH break end
    end
    self.railShown = railX > 0
    -- Frame levels, bottom up: the cards at the content's own level, a
    -- line's box (a strip inside a card) above them, the rows above that,
    -- the rail's badges on top.
    local base = self.content:GetFrameLevel() or 1
    self.levels = { card = base, box = base + 1, row = base + 2, badge = base + 3 }
    local width = self.width or self.frame:GetWidth() or 0
    local y = 0
    local open          -- the card being filled
    local badgeYs = {}  -- vertical centres of the badges
    local function closeCard()
        if not open then return end
        y = y + CARD_PAD_Y
        open.height = y - open.top
        open.frame:SetHeight(open.height)
        open = nil
    end
    for index, desc in ipairs(descriptors) do
        local def = KINDS[desc.kind] or KINDS.line
        local row = self.pools[KINDS[desc.kind] and desc.kind or "line"]:Acquire()
        local sub = desc.sub and def == KINDS.line
        local indent = desc.indent or (sub and SUB_INDENT or 0)
        -- A layout with indent levels counts `indent` in levels.
        local layout = def == KINDS.cols and LAYOUTS[desc.layout]
        local levels = layout and layout.indentStep
        if levels then
            indent = math.max(0, math.min(MAX_INDENT_LEVEL, desc.indent or 0)) * levels
        end
        local height = desc.height or (sub and SUB_HEIGHT) or (layout and layout.height)
            or DEFAULT_HEIGHT[desc.kind] or DEFAULT_HEIGHT.line
        -- Cards open and close here, so every row kind gets them.
        if desc.card then
            if not (open and open.key == desc.card) then
                closeCard()
                if y > 0 then y = y + CARD_GAP end
                local frame = self.cardPool:Acquire()
                frame:SetStyle(desc.cardStyle or "plain")
                -- (Set on every acquire: a reused frame keeps no old alpha.)
                frame:SetAlpha(desc.cardAlpha or 1)
                frame:SetFrameLevel(self.levels.card)
                frame:SetWidth(math.max(1, width - railX))
                frame:SetPoint("TOPLEFT", self.content, "TOPLEFT", railX, -y)
                frame:Show()
                open = { key = desc.card, style = frame.style, frame = frame, top = y, first = #self.rows + 1 }
                self.cards[#self.cards + 1] = open
                y = y + CARD_PAD_Y
            end
        elseif open then
            closeCard()
            y = y + CARD_GAP
        end
        local inset = railX + (open and CARD_PAD_X or 0)
        local avail = width - inset - (open and CARD_PAD_X or 0)
        row.desc = desc
        row.rowList = self
        row:SetFrameLevel(self.levels.row)
        row:SetAlpha(desc.alpha or 1)
        if not def.plain then
            SetBackground(row, desc.bg)
            SetRowScripts(row, desc)
        end
        -- Placed and shown before it is filled, so wrapped text is measured
        -- on a row that has its place and width.
        row:SetWidth(math.max(1, avail - indent))
        row:SetHeight(height)
        row:SetPoint("TOPLEFT", self.content, "TOPLEFT", inset + indent, -y)
        row:Show()
        height = def.apply(row, desc, avail - indent, height)
        row:SetHeight(height)
        self.rows[#self.rows + 1] = row
        if open then open.last = #self.rows end
        if desc.badge then
            local badge = self.badgePool:Acquire()
            local centre = y + height / 2
            badge:Set(desc.badge.text or "", desc.badge.style)
            badge:SetFrameLevel(self.levels.badge)
            badge:SetPoint("CENTER", self.content, "TOPLEFT", RAIL_WIDTH / 2, -centre)
            badge:Show()
            badgeYs[#badgeYs + 1] = centre
            if open and not open.badge then open.badge = badge end
        end
        y = y + height
    end
    closeCard()
    if #badgeYs >= 2 then
        local first, last = badgeYs[1], badgeYs[#badgeYs]
        self.rail:ClearAllPoints()
        self.rail:SetPoint("TOPLEFT", self.content, "TOPLEFT", RAIL_WIDTH / 2 - RAIL_THICKNESS / 2, -first)
        self.rail:SetSize(RAIL_THICKNESS, last - first)
        self.rail:Show()
    else
        self.rail:Hide()
    end
    self.content:SetHeight(math.max(y + 8, 1))
    if toTop then
        self.frame:SetVerticalScroll(0)
    end
    -- Have the stock handler read the new scroll range: it shows the bar
    -- when the rows no longer fit and hides it when they do.
    if self.barHides then
        ScrollFrame_OnScrollRangeChanged(self.frame)
    end
end
