-- Modules/UI/Widgets/SumBoxes.lua
-- Boxes in a row that read as one sum: "Vendor pays - Reagents = Profit".
-- Each box holds a caption, an amount and small notes; the signs stand
-- between the boxes, footnotes under them.
--
--   local sums = LazyProf.Widgets.CreateSumBoxes(parent)
--   sums:Fill(cost)                    put a sum in; everything is made as it
--                                      is needed and hidden when it is not.
--                                      `cost` as Views.CostBoxes gives it:
--     boxes       { key, caption, amount, amountColor, strong, plain, notes }
--                 key     picks the box's share of the row (WEIGHTS)
--                 strong  the result: the gold box, its amount in the total
--                         font when that fits
--                 plain   beside strong: the frame and the grey caption of the
--                         other boxes, the amount still large
--                 notes   { label, amount } (label left, amount right, on a
--                         line of its own when both do not fit) or { text }
--                         (wraps). Either may carry
--                         amountColor  { r, g, b } of its amount (else grey)
--                         tooltip      a text, shown over the note's line as
--                                      one wrapped white line
--     operators   the signs, one between two boxes
--     footnotes   { text, color }
--   sums:Layout(left, top, width)      place what was filled in last, `left`
--                                      and `top` (downwards) from the parent's
--                                      top left corner; returns its height
--                                      (0 without a box)
--   sums:SetTooltipAnchor(frame)       the notes' tooltips go right of that
--                                      frame (default: right of the note)
--   sums:SetLook(look)                 for the next Fill and Layout; nil, or a
--                                      field left out: as described above
--     box, strong  Widgets.BOX_STYLES names: the frame, and the result's
--     caption      { r, g, b } of every caption, the result's too
--     note         of the notes (a footnote's colour is the caller's)
--     noteAmount   of a note's amount without an amountColor
--     padY         the room above and below what is in a box (default 6)
--     footX        the footnotes begin and end this far inside the row (default 0)
--   sums.boxes[i]      { frame, caption, amount, notes = { { label, amount, hover } } }
--                      (a note that is only a text uses its label; its amount
--                      is hidden. hover: the mouse area of a note with a
--                      tooltip, made when one is first needed, else hidden)
--   sums.operators[i]  the sign after box i
--   sums.footnotes[i]  footnote i
--
-- The frames are children of `parent`, which shows and hides them. Money is
-- plain "65g 49s 63c" text; the coin icons are put in here.
local ADDON_NAME, LazyProf = ...

LazyProf.Widgets = LazyProf.Widgets or {}
local Widgets = LazyProf.Widgets

-- Sizes (first guesses until a screenshot) --------------------------------------

local OPERATOR_COLOR = { 0.85, 0.85, 0.85 } -- the signs: lighter than the grey notes
local OPERATOR = 16          -- the room of a sign between two boxes
local GAP = 4                -- between a box and a sign
-- Shares of the row by box key (any other: 1).
local WEIGHTS = {
    spend = 1.15, back = 0.95, net = 1.2,     -- what leveling costs
    sale = 1, cost = 1.15, profit = 1.15,     -- what crafts for sale leave
}
local PAD_X, PAD_Y = 8, 6    -- inside a box (a look may give another PAD_Y)
local LINE = 12              -- a caption, note or footnote line (body font)
local AMOUNT_LINE = 16       -- an amount in the strong font
local TOTAL_LINE = 20        -- an amount in the total font
local SPACING = 2            -- between the lines of a box, and between footnotes
local NOTE_GAP = 6           -- between a note's label and its amount on one line
local FOOT_TOP = 4           -- between the boxes and the first footnote

local GOLD = { 1, 0.82, 0 }
local WHITE = { 1, 1, 1 }
local GREY = { 0.7, 0.7, 0.7 }

local function SetColor(region, color)
    region:SetTextColor(color[1], color[2], color[3])
end

local SumBoxes = {}
SumBoxes.__index = SumBoxes

-- Box `index` of the row: its frame (a box of the widget kit), its caption and
-- its amount, made the first time a sum has that many boxes.
local function Box(self, index)
    local box = self.boxes[index]
    if box then return box end
    local frame = Widgets.CreateBox(self.parent, "plain")
    box = { frame = frame, notes = {} }
    box.caption = frame:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
    box.caption:SetJustifyH("LEFT")
    box.caption:SetJustifyV("TOP")
    box.caption:SetWordWrap(true)
    box.amount = frame:CreateFontString(nil, "OVERLAY", Widgets.Fonts.strong)
    box.amount:SetJustifyH("LEFT")
    box.amount:SetWordWrap(false)
    self.boxes[index] = box
    return box
end

-- Note `index` of a box: a label and an amount (a note that is only a text
-- uses the label).
local function Note(box, index)
    local note = box.notes[index]
    if note then return note end
    note = {
        label = box.frame:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body),
        amount = box.frame:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body),
    }
    note.label:SetJustifyH("LEFT")
    note.label:SetJustifyV("TOP")
    note.amount:SetJustifyH("RIGHT")
    note.amount:SetWordWrap(false)
    box.notes[index] = note
    return note
end

-- The mouse area over a note with a tooltip (note.tooltip).
local function NoteHover(self, box, note)
    if note.hover then return note.hover end
    local hover = CreateFrame("Frame", nil, box.frame)
    hover:EnableMouse(true)
    hover:SetScript("OnEnter", function(owner)
        if self.tooltipAnchor then
            GameTooltip:SetOwner(owner, "ANCHOR_NONE")
            GameTooltip:SetPoint("TOP", owner, "TOP", 0, 0)
            GameTooltip:SetPoint("LEFT", self.tooltipAnchor, "RIGHT", 2, 0)
        else
            GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
        end
        GameTooltip:AddLine(Widgets.Coins(note.tooltip), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    note.hover = hover
    return hover
end

-- A font string of the parent (a sign between boxes, a footnote), from
-- `list`, made the first time it is needed.
local function Text(self, list, index, font)
    local text = list[index]
    if text then return text end
    text = self.parent:CreateFontString(nil, "OVERLAY", Widgets.Fonts[font])
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    list[index] = text
    return text
end

-- Every text goes through the coin icons. Layout places and sizes them.
function SumBoxes:Fill(cost)
    local Coins = Widgets.Coins
    local look = self.look
    self.cost = cost

    for i, data in ipairs(cost.boxes) do
        local box = Box(self, i)
        local gold = data.strong and not data.plain
        box.frame:SetStyle(gold and (look.strong or "current") or look.box or "plain")
        box.caption:SetText(Coins(data.caption or ""))
        SetColor(box.caption, look.caption or (gold and GOLD or GREY))
        box.amount:SetText(Coins(data.amount or ""))
        for n, item in ipairs(data.notes) do
            local note = Note(box, n)
            if item.text then
                note.label:SetText(Coins(item.text))
                note.label:SetWordWrap(true)
                note.amount:SetText("")
                note.amount:Hide()
            else
                note.label:SetText(Coins(item.label))
                note.label:SetWordWrap(false)
                note.amount:SetText(Coins(item.amount))
                note.amount:Show()
            end
            SetColor(note.label, look.note or GREY)
            SetColor(note.amount, item.amountColor or look.noteAmount or GREY)
            note.label:Show()
            note.tooltip = item.tooltip
            if item.tooltip then
                NoteHover(self, box, note):Show()
            elseif note.hover then
                note.hover:Hide()
            end
        end
        for n = #data.notes + 1, #box.notes do
            box.notes[n].label:Hide()
            box.notes[n].amount:Hide()
            if box.notes[n].hover then box.notes[n].hover:Hide() end
        end
        box.frame:Show()
    end
    for i = #cost.boxes + 1, #self.boxes do
        self.boxes[i].frame:Hide()
    end

    for i, sign in ipairs(cost.operators) do
        local op = Text(self, self.operators, i, "large")
        op:SetText(Coins(sign))
        SetColor(op, OPERATOR_COLOR)
        op:Show()
    end
    for i = #cost.operators + 1, #self.operators do
        self.operators[i]:Hide()
    end

    for i, foot in ipairs(cost.footnotes) do
        local line = Text(self, self.footnotes, i, "body")
        line:SetWordWrap(true)
        line:SetText(Coins(foot.text or ""))
        SetColor(line, foot.color or GREY)
        line:Show()
    end
    for i = #cost.footnotes + 1, #self.footnotes do
        self.footnotes[i]:Hide()
    end
end

-- Lay a box's content out top down for a box `width` wide, `padY` from its top
-- and bottom, and return the height it needs: the caption (wraps when it does not fit), the amount, the
-- notes. The result's amount is in the total font when it fits the inside in
-- it, else in the strong font. A note's label is at the left and its amount
-- at the right; when both do not fit the inside, the amount goes on a line
-- of its own, right-aligned. A note that is only a text wraps. Nothing is cut.
-- A note's mouse area covers all of its lines, the inside of the box wide.
-- (Measured with GetUnboundedStringWidth, and with GetStringHeight
-- once a width is set and wrapping is on: WoW Forever,
-- Blizzard_APIDocumentationGenerated/SimpleFontStringAPIDocumentation.lua:398,
-- 325, SetWordWrap :720.)
local function LayoutBox(box, data, width, padY)
    local frame = box.frame
    local inner = math.max(1, width - 2 * PAD_X)
    local y = padY

    box.caption:ClearAllPoints()
    box.caption:SetWidth(inner)
    box.caption:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD_X, -y)
    y = y + math.max(LINE, box.caption:GetStringHeight() or 0) + SPACING

    local amount, font, line = box.amount, "strong", AMOUNT_LINE
    if data.strong then
        amount:SetFontObject(Widgets.Font("total"))
        if Widgets.OneLineWidth(amount) <= inner then
            font, line = "total", TOTAL_LINE
        end
    end
    amount:SetFontObject(Widgets.Font(font))
    -- (After the font: a font object brings a colour of its own.)
    SetColor(amount, data.amountColor or WHITE)
    amount:ClearAllPoints()
    amount:SetWidth(math.max(inner, math.ceil(Widgets.OneLineWidth(amount))))
    amount:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD_X, -y)
    y = y + line + SPACING

    for n, item in ipairs(data.notes) do
        local note, noteTop = box.notes[n], y
        note.label:ClearAllPoints()
        note.amount:ClearAllPoints()
        note.label:SetWidth(inner)
        note.label:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD_X, -y)
        if item.text then
            y = y + math.max(LINE, note.label:GetStringHeight() or 0) + SPACING
        else
            local amountWidth = math.ceil(Widgets.OneLineWidth(note.amount))
            note.amount:SetWidth(amountWidth)
            if math.ceil(Widgets.OneLineWidth(note.label)) + NOTE_GAP + amountWidth > inner then
                y = y + LINE + SPACING
            end
            note.amount:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD_X, -y)
            y = y + LINE + SPACING
        end
        if item.tooltip then
            note.hover:ClearAllPoints()
            note.hover:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD_X, -noteTop)
            note.hover:SetSize(inner, y - SPACING - noteTop)
        end
    end
    return y - SPACING + padY
end

-- The boxes share one row `width` wide, with a sign between two (OPERATOR
-- each) and GAP between the parts; what is left goes to the boxes by WEIGHTS
-- (whole widths, the last box takes what rounding leaves). The boxes of the
-- row are as tall as the tallest. The footnotes span the row under them and
-- wrap.
function SumBoxes:Layout(left, top, width)
    local cost, block = self.cost, self.parent
    if #cost.boxes == 0 then return 0 end
    local boxes, signs = cost.boxes, #cost.operators
    local room = width - signs * OPERATOR - (#boxes + signs - 1) * GAP
    local total = 0
    for _, data in ipairs(boxes) do
        total = total + (WEIGHTS[data.key] or 1)
    end
    local widths, used = {}, 0
    for i, data in ipairs(boxes) do
        if i < #boxes then
            widths[i] = math.floor(room * (WEIGHTS[data.key] or 1) / total)
            used = used + widths[i]
        else
            widths[i] = room - used
        end
    end

    local rowHeight = 0
    for i, data in ipairs(boxes) do
        rowHeight = math.max(rowHeight, LayoutBox(self.boxes[i], data, widths[i], self.look.padY or PAD_Y))
    end
    local x = left
    for i = 1, #boxes do
        local frame = self.boxes[i].frame
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", block, "TOPLEFT", x, -top)
        frame:SetSize(widths[i], rowHeight)
        x = x + widths[i] + GAP
        if i <= signs then
            local op = self.operators[i]
            op:ClearAllPoints()
            op:SetPoint("CENTER", block, "TOPLEFT", x + OPERATOR / 2, -(top + rowHeight / 2))
            x = x + OPERATOR + GAP
        end
    end

    local y = top + rowHeight
    if #cost.footnotes > 0 then
        y = y + FOOT_TOP
        local inset = self.look.footX or 0
        for i = 1, #cost.footnotes do
            local line = self.footnotes[i]
            line:ClearAllPoints()
            line:SetWidth(width - 2 * inset)
            line:SetPoint("TOPLEFT", block, "TOPLEFT", left + inset, -y)
            y = y + math.max(LINE, line:GetStringHeight() or 0) + SPACING
        end
        y = y - SPACING
    end
    return y - top
end

function SumBoxes:SetLook(look)
    self.look = look or {}
end

function SumBoxes:SetTooltipAnchor(frame)
    self.tooltipAnchor = frame
end

function Widgets.CreateSumBoxes(parent)
    return setmetatable({
        parent = parent, boxes = {}, operators = {}, footnotes = {}, look = {},
        cost = { boxes = {}, operators = {}, footnotes = {} },
    }, SumBoxes)
end
