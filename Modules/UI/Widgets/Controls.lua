-- Modules/UI/Widgets/Controls.lua
-- Small controls for the LazyProf window, built from templates every supported
-- client has (WoW Forever: Blizzard UI source, 1.60.1,
-- Interface/AddOns/Blizzard_SharedXML: UICheckButtonTemplate
-- Shared/Button/CheckButtonTemplates.xml:50, InputBoxTemplate
-- Shared/InputBox/InputBoxTemplates.xml:70; SetResizeBounds, SetHitRectInsets,
-- SetChecked, SetNumeric and SetMaxLetters are in the client's widget API
-- dump) and from the quiet buttons of Widgets/Kit.lua (the button group,
-- [-] and [+]). No family split is needed here.
--
--   Widgets.SetResizeBounds(frame, minW, minH, maxW, maxH)
--   Widgets.CreateResizeGrip(frame, onDone)
--   Widgets.CreateButtonGroup(parent, options, onSelect)   options: { text, value, width, tooltip }
--   Widgets.CreateToggleButton(parent, text, width, tooltip, onClick)   a quiet button; the
--                             caller says whether it is on (Widgets.SetQuietSelected).
--                             tooltip: text, or a function that gives it at the hover
--   Widgets.CreateNumericInput(parent, name, width, maxLetters, onCommit)
--   Widgets.CreateAmountInput(parent, name, width, onCommit)   any text, e.g. "1g 50s"
--   Widgets.CreateMoneyInput(parent, onChange)   gold, silver and copper in a box each
--   Widgets.CreateStepper(parent, onChange)   [-] number [+], follows the typing
--   Widgets.CreateColumnTitles(parent, onClick)   the titles over a table; titles:SetInset(n):
--                             the first begins n inside its column, from the next Set on
--   Widgets.CreateCheckbox(parent, name, label, onChange)
--   Widgets.CreateSearchBox(parent, name, placeholder, onChange)
--   Widgets.LinkItem(itemId, link)   what a shift-click on an item does
local ADDON_NAME, LazyProf = ...

LazyProf.Widgets = LazyProf.Widgets or {}
local Widgets = LazyProf.Widgets

-- Is this text box one of the LazyProf window's own?
local function IsOwnBox(box)
    local frame = box
    while frame do
        local name = frame.GetName and frame:GetName()
        if type(name) == "string" and name:find("^LazyProf") then return true end
        frame = frame.GetParent and frame:GetParent()
    end
    return false
end

-- The text box another addon has the player typing in, beside the open
-- auction house (a search box on a tab of its own). nil for a number box, a
-- box of many lines and LazyProf's own boxes. Only beside the auction house:
-- elsewhere the box could be a letter's.
local function AuctionSearchBox()
    if not (AuctionHouseFrame and AuctionHouseFrame:IsShown() and GetCurrentKeyBoardFocus) then return nil end
    local box = GetCurrentKeyBoardFocus()
    if not box or (box.IsForbidden and box:IsForbidden()) then return nil end
    if not (box.SetText and box.GetText) or IsOwnBox(box) then return nil end
    if (box.IsNumeric and box:IsNumeric()) or (box.IsMultiLine and box:IsMultiLine()) then return nil end
    return box
end

-- A shift-click on an item: what the client does for one in the bags - the
-- link goes into the open chat line, else the name into the auction house's
-- search (HandleModifiedItemClick, ItemButtonTemplate.lua:372, and
-- ChatFrameUtil.InsertLink, ChatFrameUtilOverrides.lua:14; other addons hook
-- these two). Where nobody took it, the name goes into the text box another
-- addon has open beside the auction house. `link` may be nil: it is looked up
-- now. Returns false when the item's data has not arrived (it is on its way
-- then) or nobody took it.
function Widgets.LinkItem(itemId, link)
    local name, found
    if LazyProf.Client and (itemId or link) then
        name, found = LazyProf.Client:GetItemInfo(itemId or link)
    end
    link = link or found
    if not link then return false end
    local box = AuctionSearchBox()
    local before = box and box:GetText()
    if HandleModifiedItemClick(link) then return true end
    if not (box and name) then return false end
    -- (An addon that listens has filled its box itself.)
    if box:GetText() == before then box:SetText(name) end
    return true
end

local function Sound(key)
    if PlaySound and SOUNDKIT and SOUNDKIT[key] then
        PlaySound(SOUNDKIT[key])
    end
end

local function ShowTextTooltip(owner, title, text)
    if not title then return end
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(title)
    if text then
        GameTooltip:AddLine(text, 0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
end

-- Resize limits: newer clients have one call, older ones a pair.
function Widgets.SetResizeBounds(frame, minW, minH, maxW, maxH)
    if frame.SetResizeBounds then
        frame:SetResizeBounds(minW, minH, maxW, maxH)
    else
        frame:SetMinResize(minW, minH)
        frame:SetMaxResize(maxW, maxH)
    end
end

-- The bottom-right resize grip. onDone() runs when the user lets go. It
-- takes clicks in a square of RESIZE_GRIP_SIZE around its 16 x 16 icon:
-- whatever a window puts in that corner has to end above or left of it.
local RESIZE_GRIP_SIZE = 20
function Widgets.CreateResizeGrip(frame, onDone)
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(RESIZE_GRIP_SIZE, RESIZE_GRIP_SIZE)
    grip:SetPoint("BOTTOMRIGHT", 0, 0)
    -- A nearly invisible texture so the whole corner takes the click
    grip:SetNormalTexture("Interface\\Buttons\\WHITE8x8")
    grip:GetNormalTexture():SetVertexColor(0, 0, 0, 0.01)
    grip.icon = grip:CreateTexture(nil, "OVERLAY")
    grip.icon:SetPoint("BOTTOMRIGHT", 0, 0)
    grip.icon:SetSize(16, 16)
    grip.icon:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then
            frame:StartSizing("BOTTOMRIGHT")
        end
    end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        if onDone then onDone() end
    end)
    return grip
end

-- Two or three quiet buttons (Widgets/Kit.lua) in a row, one of them shown
-- selected. Clicking another selects it and calls onSelect(value).
local GROUP_HEIGHT = 22
local ButtonGroup = {}
ButtonGroup.__index = ButtonGroup

function ButtonGroup:SetSelected(value)
    self.selected = value
    for _, button in ipairs(self.list) do
        Widgets.SetQuietSelected(button, button.value == value)
    end
end

function ButtonGroup:GetSelected()
    return self.selected
end

function ButtonGroup:SetPoint(...)
    self.frame:SetPoint(...)
end

function Widgets.CreateButtonGroup(parent, options, onSelect)
    local group = setmetatable({ buttons = {}, list = {} }, ButtonGroup)
    group.frame = CreateFrame("Frame", nil, parent)
    local x = 0
    for _, option in ipairs(options) do
        local width = option.width or 70
        local button = Widgets.CreateQuietButton(group.frame, option.text, width, GROUP_HEIGHT)
        button:SetPoint("LEFT", group.frame, "LEFT", x, 0)
        button.value = option.value
        button:SetScript("OnClick", function()
            if group.selected == option.value then return end
            group:SetSelected(option.value)
            Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
            onSelect(option.value)
        end)
        button:SetScript("OnEnter", function(self) ShowTextTooltip(self, option.tooltip and option.text, option.tooltip) end)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)
        group.buttons[option.value] = button
        group.list[#group.list + 1] = button
        x = x + width
    end
    group.frame:SetSize(x, GROUP_HEIGHT)
    return group
end

-- One quiet button that is on or off, beside a group of them.
function Widgets.CreateToggleButton(parent, text, width, tooltip, onClick)
    local button = Widgets.CreateQuietButton(parent, text, width, GROUP_HEIGHT)
    button:SetScript("OnClick", function()
        Sound(button.selected and "IG_MAINMENU_OPTION_CHECKBOX_OFF" or "IG_MAINMENU_OPTION_CHECKBOX_ON")
        onClick()
    end)
    button:SetScript("OnEnter", function(self) ShowTextTooltip(self, text, type(tooltip) == "function" and tooltip() or tooltip) end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return button
end

-- A small number box. onCommit(number) runs on Enter with a changed number;
-- what it returns (a corrected value) is shown. Only Enter commits: digits
-- half typed when the box loses the keyboard (a click elsewhere, the window
-- hiding) are not a number the player chose, so losing it, like Escape, puts
-- the value back.
--   input:SetValue(value)         the value, shown at once
--   input:SetValue(value, true)   the value; while the player is typing in
--                                 the box the digits stay and the value is
--                                 shown when the box is left
local NumericInput = {}
NumericInput.__index = NumericInput

function NumericInput:SetValue(value, keepTyping)
    self.value = value
    if keepTyping and self.frame:HasFocus() then return end
    self.frame:SetText(value ~= nil and tostring(value) or "")
end

function NumericInput:GetValue()
    return self.value
end

function NumericInput:SetPoint(...)
    self.frame:SetPoint(...)
end

function Widgets.CreateNumericInput(parent, name, width, maxLetters, onCommit)
    local input = setmetatable({}, NumericInput)
    local box = CreateFrame("EditBox", name, parent, "InputBoxTemplate")
    input.frame = box
    box:SetSize(width, 20)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(maxLetters or 4)

    local function commit()
        local typed = tonumber(box:GetText())
        if not typed then
            input:SetValue(input.value)
            return
        end
        if typed == input.value then return end
        local corrected = onCommit(typed)
        input:SetValue(corrected or typed)
    end
    box:SetScript("OnEnterPressed", function(self)
        commit()
        self:ClearFocus()
    end)
    box:SetScript("OnEscapePressed", function(self)
        input:SetValue(input.value)
        self:ClearFocus()
    end)
    box:SetScript("OnEditFocusLost", function()
        input:SetValue(input.value)
    end)
    return input
end

-- A box for an amount the player types as text ("1g 50s"); the caller reads
-- it. Returns the edit box itself, with:
--   box:SetValueText(text)   the text to show. While the player types in the
--                            box the typing is never overwritten: the text is
--                            kept and shown when the box loses the keyboard
--   box:GetValueText()       the value in force: the text last set or kept,
--                            never the half-typed one
-- Enter calls onCommit(text) (none given: kept). A true answer keeps the
-- typed text, unless the commit itself set a text (a redraw with the view's
-- form of it): that one is shown. Any other answer puts the value in force
-- back. Escape and losing the keyboard put the value in force back, a text
-- set while typing included.
-- A redraw that hides the box and draws it again keeps the typing with
--   box:Typing()             what is being typed: { text, cursor, touched }
--                            (touched false: still the value in force); nil
--                            without the keyboard
--   box:ResumeTyping(typing) the keyboard back, with that text and cursor.
--                            The template selects the whole text when a box
--                            gets the keyboard, so the next key would replace
--                            it: undone, unless nothing was typed yet
local AMOUNT_MAX_LETTERS = 16

function Widgets.CreateAmountInput(parent, name, width, onCommit)
    local box = CreateFrame("EditBox", name, parent, "InputBoxTemplate")
    box:SetSize(width, 20)
    box:SetAutoFocus(false)
    box:SetMaxLetters(AMOUNT_MAX_LETTERS)
    box.valueText = ""

    function box:SetValueText(text)
        self.valueText = text or ""
        if self:HasFocus() then
            self.valueSetWhileFocused = true
            return
        end
        self:SetText(self.valueText)
    end

    function box:GetValueText()
        return self.valueText
    end

    function box:Typing()
        if not self:HasFocus() then return nil end
        local text = self:GetText() or ""
        return { text = text, cursor = self:GetCursorPosition(), touched = text ~= self.valueText }
    end

    function box:ResumeTyping(typing)
        self:SetFocus()
        if not typing.touched then return end
        self:SetText(typing.text)
        self:HighlightText(0, 0)
        self:SetCursorPosition(typing.cursor or #typing.text)
    end

    box:SetScript("OnEnterPressed", function(self)
        local typed = self:GetText() or ""
        self.valueSetWhileFocused = nil
        local kept = true
        if onCommit then kept = onCommit(typed) end
        if kept and not self.valueSetWhileFocused then
            self.valueText = typed
        end
        self.valueSetWhileFocused = nil
        self:SetText(self.valueText)
        self:ClearFocus()
    end)
    box:SetScript("OnEscapePressed", function(self)
        self.valueSetWhileFocused = nil
        self:SetText(self.valueText)
        self:ClearFocus()
    end)
    box:SetScript("OnEditFocusLost", function(self)
        self.valueSetWhileFocused = nil
        self:SetText(self.valueText)
    end)
    return box
end

-- An amount of money in three number boxes, gold, silver and copper, a coin in
-- each. Returns one frame (place it with SetPoint; it has its own size), with:
--   money:SetCopper(copper)  the amount to show. Calls nothing. The box the
--                            player types in is never overwritten: it shows
--                            its part of the amount when it is left
--   money:GetCopper()        the amount in force
--   money.gold, .silver, .copper   the edit boxes
-- What is written is the amount: onChange(copper) runs at every key that makes
-- it another one (no Enter needed), an empty box counting as 0. Tab goes to the
-- next box, Enter and Escape give the keyboard up; neither changes the amount.
-- (Sizes: a digit of the input font is about 7 wide on the first screenshots.)
local MONEY_PARTS = {
    { key = "gold", unit = "g", worth = 10000, letters = 4, width = 50 },
    { key = "silver", unit = "s", worth = 100, letters = 2, width = 34 },
    { key = "copper", unit = "c", worth = 1, letters = 2, width = 34 },
}
local MONEY_GAP = 7                -- between two boxes: the art reaches 5 left of a box
local MONEY_COIN = 17              -- the coin's room at a box's right end

function Widgets.CreateMoneyInput(parent, onChange)
    local money = CreateFrame("Frame", nil, parent)
    local boxes, amount = {}, 0

    -- An amount over what the boxes hold shows as the most they hold.
    local function PartOf(part)
        local value = math.floor(amount / part.worth)
        return part.unit == "g" and math.min(value, 9999) or value % 100
    end

    local function Show(i)
        boxes[i]:SetText(tostring(PartOf(MONEY_PARTS[i])))
    end

    function money:SetCopper(copper)
        amount = math.max(0, math.floor(copper or 0))
        for i, part in ipairs(MONEY_PARTS) do
            boxes[i].coin:SetText(Widgets.Coin(part.unit))
            if not boxes[i]:HasFocus() then Show(i) end
        end
    end

    function money:GetCopper()
        return amount
    end

    local function Typed()
        local sum = 0
        for i, part in ipairs(MONEY_PARTS) do
            sum = sum + (tonumber(boxes[i]:GetText()) or 0) * part.worth
        end
        if sum == amount then return end
        amount = sum
        onChange(sum)
    end

    local x = 0
    for i, part in ipairs(MONEY_PARTS) do
        local box = CreateFrame("EditBox", nil, money, "InputBoxTemplate")
        boxes[i], money[part.key] = box, box
        box:SetSize(part.width, 20)
        box:SetPoint("LEFT", money, "LEFT", x, 0)
        box:SetAutoFocus(false)
        box:SetNumeric(true)
        box:SetMaxLetters(part.letters)
        box:SetTextInsets(0, MONEY_COIN, 0, 0)
        box.coin = box:CreateFontString(nil, "OVERLAY", Widgets.Fonts.strong)
        box.coin:SetPoint("RIGHT", box, "RIGHT", -4, 0)
        box:SetScript("OnTextChanged", function(_, byPlayer)
            if byPlayer then Typed() end
        end)
        box:SetScript("OnTabPressed", function(self)
            self:ClearFocus()
            boxes[i % #boxes + 1]:SetFocus()
        end)
        box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        box:HookScript("OnEditFocusLost", function() Show(i) end)
        x = x + part.width + MONEY_GAP
    end
    money:SetSize(x - MONEY_GAP, 20)
    money:SetCopper(0)
    return money
end

-- A number box between [-] and [+], for a number of crafts: 1 to 9999. Returns
-- one frame (place it with SetPoint), with:
--   stepper:Set(value, step)  the number, and what [-] and [+] step by (1 when
--                             not given). Calls nothing. What the player has
--                             typed is never overwritten: the number is then
--                             shown when the box is left
--   stepper:Reset(value, step)   the same for another thing's number: what is
--                             being typed belonged to the one before and ends
--   stepper:Get()             the number in force: the last whole one, also
--                             while the box is empty or half typed
--   stepper:Typing(), stepper:ResumeTyping(typing)
--                             as the amount box has them, for a redraw that
--                             hides the box and shows it again
--   stepper.box, .minus, .plus   its parts
-- onChange(number) runs whenever the number becomes another one: at every key
-- that leaves a whole number of 1 to 9999 in the box (no Enter needed), and at
-- a button. Nothing, 0 or other text calls nothing; Enter, Escape and leaving
-- the box then put the number in force back. [-] and [+] go to the next lower
-- or higher multiple of the step; with no lower one left, [-] does nothing.
local STEPPER_MAX = 9999
-- (Sizes are first guesses until a screenshot.)
local STEPPER_HEIGHT = 22
local STEPPER_BUTTON = 22          -- a button's width
local STEPPER_BOX = 44             -- four digits in the input font
local STEPPER_BOX_LEFT = 9         -- [-] to the box: the box's art reaches 5 left of it
local STEPPER_BOX_RIGHT = 4        -- the box to [+]

local function WholeCount(text)
    local n = text and text:match("^%d+$") and tonumber(text)
    if n and n >= 1 and n <= STEPPER_MAX then return n end
end

function Widgets.CreateStepper(parent, onChange)
    local stepper = CreateFrame("Frame", nil, parent)
    stepper:SetSize(2 * STEPPER_BUTTON + STEPPER_BOX_LEFT + STEPPER_BOX + STEPPER_BOX_RIGHT, STEPPER_HEIGHT)
    stepper.value, stepper.step = 1, 1

    -- The amount box keeps typing through a redraw; its text in force is
    -- always the number in force, so whatever leaves the box shows that.
    local box = Widgets.CreateAmountInput(stepper, nil, STEPPER_BOX, function() return false end)
    stepper.box = box
    box:SetNumeric(true)
    box:SetMaxLetters(#tostring(STEPPER_MAX))
    box:SetJustifyH("CENTER")
    box:SetPoint("LEFT", stepper, "LEFT", STEPPER_BUTTON + STEPPER_BOX_LEFT, 0)

    -- box.typed: the player changed the text since the box got the keyboard.
    -- (Comparing the text with the number in force is not enough here: every
    -- number typed becomes the number in force at once.)
    box:SetScript("OnTextChanged", function(self, userInput)
        if not userInput then return end
        self.typed = true
        local n = WholeCount(self:GetText())
        if not n or n == stepper.value then return end
        stepper.value = n
        self:SetValueText(tostring(n))
        onChange(n)
    end)
    box:HookScript("OnEditFocusLost", function(self) self.typed = nil end)

    function stepper:Set(value, step)
        self.value = math.max(1, math.min(STEPPER_MAX, math.floor(tonumber(value) or 1)))
        self.step = math.max(1, math.floor(tonumber(step) or 1))
        local text = tostring(self.value)
        local untouched = box:HasFocus() and not box.typed and box:GetText() == box:GetValueText()
        box:SetValueText(text)
        if untouched and box:GetText() ~= text then
            box:SetText(text)
            box:HighlightText()   -- as the box got the keyboard: the next key replaces it
        end
    end

    function stepper:Reset(value, step)
        box:ClearFocus()
        box.typed = nil
        self:Set(value, step)
    end

    function stepper:Get()
        return self.value
    end

    function stepper:Typing()
        local typing = box:Typing()
        if typing and box.typed then typing.touched = true end
        return typing
    end

    function stepper:ResumeTyping(typing)
        box:ResumeTyping(typing)
        box.typed = typing.touched or nil
    end

    -- (A click on a button does not take the keyboard from the box.)
    local function StepTo(n)
        box:ClearFocus()
        if n > STEPPER_MAX or n == stepper.value then return end
        stepper.value = n
        box:SetValueText(tostring(n))
        onChange(n)
    end
    local function StepButton(text, point, target)
        local button = Widgets.CreateQuietButton(stepper, text, STEPPER_BUTTON, STEPPER_HEIGHT)
        button:SetPoint(point, stepper, point, 0, 0)
        button:SetScript("OnClick", function() StepTo(target(stepper.value, stepper.step)) end)
        return button
    end
    stepper.minus = StepButton("-", "LEFT", function(value, step)
        local lower = (math.ceil(value / step) - 1) * step
        return lower >= 1 and lower or value
    end)
    stepper.plus = StepButton("+", "RIGHT", function(value, step)
        return (math.floor(value / step) + 1) * step
    end)
    return stepper
end

-- The titles over a table, in one frame without rows. Returns the frame, with:
--   titles:Set(columns, sortedKey, direction)   columns, left to right:
--       { key, text, sub, width, sortable, tooltip }
--         sub       a small grey line under the title
--         width     the column's width, the air between columns included; the
--                   first has none: it is left-aligned and takes the rest, the
--                   others are right-aligned
--         sortable  a click calls onClick(key), and it is lit under the mouse
--         tooltip   lines: the first in white, the others grey and wrapped
--       the title whose key is sortedKey is gold; direction "up" | "down": with an
--       arrow over it (in the room of the second line, so no column gets wider)
--   titles:NaturalWidths()           { [key] = pixels }: what each column of
--       the last Set needs for its own title and small line, 6 of air
--       included (a list's column floors; then give each column its width and
--       Set again)
--   titles:Layout(left, top, width)  place it (`top` downwards) from its
--       parent's top left corner; returns its height: two lines when a column
--       of the last Set has a `sub`, else one
--   titles.cells[i]   { text, sub, hover, arrow } of column i
-- A title is not cut: one wider than its column reaches over to the left, the
-- first one to the right.
local TITLE_LINE = 14              -- a title (sizes: first guesses until a screenshot)
local TITLE_SUB_LINE = 11          -- the small line under it
local TITLE_PAD = 3                -- above and below
-- Table columns (these titles and the row list's fitted columns): the air left of a
-- column's widest text, and the thin line in the middle of it.
Widgets.COLUMN_AIR = 13
local LINE_X = 6                   -- from the column's left edge
local LINE_COLOR = { 0.90, 0.84, 0.70, 0.75 }
local TITLE_AIR = Widgets.COLUMN_AIR

-- region.columnLines[i]: the line at the left of column i, over the region's height
-- (from `top` below its top edge, default 0).
-- `edge` = the column's left edge, from the region's right; nil hides the line. One pixel
-- wide at every UI scale: one unit can be 1.2 pixels, drawn as one here and as two there.
function Widgets.SetColumnLine(region, i, edge, top)
    region.columnLines = region.columnLines or {}
    local line = region.columnLines[i]
    if not edge then
        if line then line:Hide() end
        return
    end
    if not line then
        line = region:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(LINE_COLOR[1], LINE_COLOR[2], LINE_COLOR[3], LINE_COLOR[4])
        region.columnLines[i] = line
    end
    if PixelUtil and PixelUtil.SetWidth then PixelUtil.SetWidth(line, 1, 1) else line:SetWidth(1) end
    line:ClearAllPoints()
    line:SetPoint("TOPRIGHT", region, "TOPRIGHT", LINE_X - edge, 0 - (top or 0))
    line:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", LINE_X - edge, 0)
    line:Show()
end
local TITLE_ARROW = 12             -- the arrow over the title the table is sorted by
local TITLE_ARROWS = { up = "Interface\\Buttons\\Arrow-Up-Up", down = "Interface\\Buttons\\Arrow-Down-Up" }
local TITLE_COLOR = { 0.9, 0.9, 0.9 }
local TITLE_SORTED = { 1, 0.82, 0 }
local TITLE_SUB_COLOR = { 0.6, 0.6, 0.6 }

local function TitleCell(titles, index, onClick)
    local cell = titles.cells[index]
    if cell then return cell end
    cell = CreateFrame("Button", nil, titles)
    cell.hover = cell:CreateTexture(nil, "BACKGROUND")
    cell.hover:SetAllPoints(cell)
    cell.hover:SetColorTexture(1, 1, 1, 0.08)
    cell.hover:Hide()
    local side = index == 1 and "LEFT" or "RIGHT"
    for _, key in ipairs({ "text", "sub" }) do
        cell[key] = cell:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
        cell[key]:SetJustifyH(side)
        cell[key]:SetWordWrap(false)
    end
    cell.sub:SetPoint("BOTTOM" .. side, cell, "BOTTOM" .. side, 0, TITLE_PAD)
    cell.sub:SetTextColor(TITLE_SUB_COLOR[1], TITLE_SUB_COLOR[2], TITLE_SUB_COLOR[3])
    cell.arrow = cell:CreateTexture(nil, "OVERLAY")
    cell.arrow:SetSize(TITLE_ARROW, TITLE_ARROW)
    cell.arrow:SetPoint("BOTTOM" .. side, cell.text, "TOP" .. side, 0, 0)
    cell.arrow:Hide()
    cell:SetScript("OnClick", function(self)
        if not self.column.sortable then return end
        Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
        onClick(self.column.key)
    end)
    cell:SetScript("OnEnter", function(self)
        local column = self.column
        self.hover:SetShown(column.sortable and true or false)
        if not column.tooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        for i, line in ipairs(column.tooltip) do
            local shade = i == 1 and 1 or 0.7
            GameTooltip:AddLine(line, shade, shade, shade, i > 1)
        end
        GameTooltip:Show()
    end)
    cell:SetScript("OnLeave", function(self)
        self.hover:Hide()
        GameTooltip:Hide()
    end)
    titles.cells[index] = cell
    return cell
end

function Widgets.CreateColumnTitles(parent, onClick)
    local titles = CreateFrame("Frame", nil, parent)
    titles.cells, titles.columns = {}, {}

    function titles:Set(columns, sortedKey, direction)
        self.columns, self.hasArrow = columns, TITLE_ARROWS[direction] ~= nil
        for i, column in ipairs(columns) do
            local cell = TitleCell(self, i, onClick)
            cell.column = column
            cell:EnableMouse((column.sortable or column.tooltip) and true or false)
            if not column.sortable then cell.hover:Hide() end
            local sorted = sortedKey ~= nil and column.key == sortedKey
            local color = sorted and TITLE_SORTED or TITLE_COLOR
            cell.arrow:SetShown(sorted and self.hasArrow)
            if sorted and self.hasArrow then cell.arrow:SetTexture(TITLE_ARROWS[direction]) end
            cell.text:SetText(column.text)
            cell.text:SetTextColor(color[1], color[2], color[3])
            cell.sub:SetText(column.sub or "")
            cell.sub:SetShown(column.sub ~= nil)
            -- (Titles without a small line stand on the bottom line.)
            -- (align = "LEFT": over a column of text, clear of the line before it.)
            local fromLeft = i > 1 and column.align == "LEFT"
            local side = (i == 1 or fromLeft) and "LEFT" or "RIGHT"
            cell.text:SetJustifyH(side)
            cell.text:ClearAllPoints()
            local inset = fromLeft and Widgets.COLUMN_AIR or i == 1 and self.inset or 0
            cell.text:SetPoint("BOTTOM" .. side, cell, "BOTTOM" .. side, inset,
                TITLE_PAD + (column.sub and TITLE_SUB_LINE or 0))
            cell:Show()
        end
        for i = #columns + 1, #self.cells do
            self.cells[i]:Hide()
        end
    end

    -- The names' title begins this far inside its column, from the next Set on.
    function titles:SetInset(inset)
        self.inset = inset
    end

    function titles:NaturalWidths()
        local widths = {}
        for i, column in ipairs(self.columns) do
            local cell = self.cells[i]
            widths[column.key] = math.ceil(math.max(Widgets.OneLineWidth(cell.text),
                Widgets.OneLineWidth(cell.sub))) + TITLE_AIR
        end
        return widths
    end

    function titles:Layout(left, top, width)
        local height, rest = TITLE_LINE + 2 * TITLE_PAD, width
        for i, column in ipairs(self.columns) do
            if column.sub or self.hasArrow then height = TITLE_LINE + TITLE_SUB_LINE + 2 * TITLE_PAD end
            if i > 1 then rest = rest - column.width end
        end
        self:ClearAllPoints()
        self:SetPoint("TOPLEFT", parent, "TOPLEFT", left, -top)
        self:SetSize(width, height)
        local x = 0
        for i, column in ipairs(self.columns) do
            local cell = self.cells[i]
            local cellWidth = i == 1 and math.max(1, rest) or column.width
            cell:ClearAllPoints()
            cell:SetPoint("TOPLEFT", self, "TOPLEFT", x, 0)
            cell:SetSize(cellWidth, height)
            Widgets.SetColumnLine(self, i, i > 1 and width - x or nil)
            x = x + cellWidth
        end
        for i = #self.columns + 1, #self.cells do Widgets.SetColumnLine(self, i, nil) end
        return height
    end
    return titles
end

-- A check button with its own label (the template's label key differs
-- between clients). onChange(checked) runs on a click.
local Checkbox = {}
Checkbox.__index = Checkbox

function Checkbox:SetChecked(checked)
    self.frame:SetChecked(checked and true or false)
end

function Checkbox:GetChecked()
    return self.frame:GetChecked() and true or false
end

function Checkbox:SetLabel(text)
    self.label:SetText(text)
    -- The label is part of the click area
    self.frame:SetHitRectInsets(0, -(self.label:GetStringWidth() + 4), 0, 0)
end

function Checkbox:SetPoint(...)
    self.frame:SetPoint(...)
end

function Checkbox:SetShown(shown)
    if shown then self.frame:Show() else self.frame:Hide() end
end

function Widgets.CreateCheckbox(parent, name, label, onChange, tooltip)
    local box = setmetatable({}, Checkbox)
    local check = CreateFrame("CheckButton", name, parent, "UICheckButtonTemplate")
    box.frame = check
    check:SetSize(24, 24)
    box.label = check:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    box.label:SetPoint("LEFT", check, "RIGHT", 0, 1)
    box:SetLabel(label)
    check:SetScript("OnClick", function(self)
        local checked = self:GetChecked() and true or false
        Sound(checked and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
        onChange(checked)
    end)
    check:SetScript("OnEnter", function(self) ShowTextTooltip(self, tooltip and label, tooltip) end)
    check:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return box
end

-- A text box with a grey hint while empty and a clear button. onChange(text)
-- runs as the player types (not for text set by code).
local SearchBox = {}
SearchBox.__index = SearchBox

function SearchBox:SetText(text)
    self.frame:SetText(text or "")
end

function SearchBox:GetText()
    return self.frame:GetText() or ""
end

function SearchBox:ClearFocus()
    self.frame:ClearFocus()
end

function Widgets.CreateSearchBox(parent, name, placeholder, onChange)
    local search = setmetatable({}, SearchBox)
    local box = CreateFrame("EditBox", name, parent, "InputBoxTemplate")
    search.frame = box
    box:SetHeight(20)
    box:SetAutoFocus(false)
    box:SetFontObject(_G.GameFontHighlightSmall or "GameFontHighlightSmall")
    box:SetMaxLetters(50)

    search.hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    search.hint:SetPoint("LEFT", box, "LEFT", 4, 0)
    search.hint:SetText(placeholder or "")

    local clear = CreateFrame("Button", nil, box)
    search.clear = clear
    clear:SetSize(18, 18)
    clear:SetPoint("RIGHT", box, "RIGHT", -2, 0)
    clear.text = clear:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    clear.text:SetPoint("CENTER")
    clear.text:SetText("x")
    clear:Hide()
    clear:SetScript("OnClick", function()
        box:SetText("")
        box:ClearFocus()
        onChange("")
    end)

    box:SetScript("OnTextChanged", function(self, userInput)
        local text = self:GetText() or ""
        search.hint:SetShown(text == "")
        clear:SetShown(text ~= "")
        if userInput then
            onChange(text)
        end
    end)
    box:SetScript("OnEscapePressed", function(self)
        if (self:GetText() or "") ~= "" then
            self:SetText("")
            onChange("")
        end
        self:ClearFocus()
    end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return search
end
