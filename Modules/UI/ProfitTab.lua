-- Modules/UI/ProfitTab.lua
-- The Profit tab of the LazyProf window (WoW Forever, the option
-- profile.profit.view): its head and the clicks of its list. Thin: every
-- figure and every text of the list comes from the profit view
-- (Modules/Profit/View.lua, LazyProf.ProfitView) over the state
-- Profit:TabState gives; this file places controls and passes clicks on.
--
--   ProfitTab:Build(window)            the head inside the window's body, hidden
--   ProfitTab:Rows(window, profKey)    -> rows, title: asks Profit:TabState once,
--                                      fills the head from that answer (V.Head) and
--                                      returns the list's rows (V.StateRows, V.Rows)
--                                      and the list title { title, right }. The one
--                                      place the state is asked for
--                                      (GuideWindow:ProfitRows)
--   ProfitTab:Layout(window, top, statusCentre) -> bottom   puts the status row on
--                                      the window's status line (centre `statusCentre`
--                                      below the body's top; the window hides its own
--                                      status there) and the other rows from `top` down
--                                      (heights from content); the window's list title
--                                      and list follow
--   ProfitTab:AfterRender(window)      after the list is drawn: a price box that was
--                                      open (window.profitUi.editing) is opened again,
--                                      and a number half typed in it or in the Crafts
--                                      box goes on where it was
--
-- The head, top down: status row ("N recipes you know" left, the prices' state
-- right; on the window's status line; prices that do not fit beside the count
-- go to the first row under it), "Sell to" (Vendor - sure / Auction - if it sells), "A craft must leave
-- at least" + amount box + a grey note, "Sort by" + dropdown and "Skip crafts that
-- cost over" + amount box (empty: none), the auction notice (auction mode). A row
-- whose right part does not fit beside its left part puts it on a line of its own.
-- head.spans[name] = { region, row, left, right, text } (pixels from the body's
-- left) says where each part went at the last Layout.
--
-- window.profitUi (the session's, never saved): the state of the profession
-- shown; window.profitUis[profKey] keeps one per profession for the session
-- (ProfitTab:UseProfession; a switch drops `editing` and `priceError`):
--   open     recipe id of the open card (follows the recipe across redraws)
--   opened   true once a row was opened or closed by hand; while false the first
--            shown row is open
--   folds    [name] = true: the fold "lose" | "over" | "unjudged" is open
--   crafts   [recipeId] = n: the Crafts number of a card (1 to 9999; default 1)
--   editing  item id whose Today cell has the price box open
--   priceError  { itemId, text } of a refused price, shown under the reagent
--            table of the card with that item (else as the list's first row) at
--            the next redraw only
--
-- What each control does (settings are written only here, by the player):
--   Sell to          profile.profit.mode; the state's key changes, so the next
--                    redraw judges once (Profit:TabState's cache)
--   the Z box        Profit.ParseAmount (0 allowed) -> profile.profit.minLeave
--   Sort by          profile.profit.sort; redraw only
--   the cost box     empty clears profile.profit.maxCost, else ParseAmount (0
--                    refused); redraw only
--   a row, chevron   opens it (one open at a time) or closes it; redraw
--   a fold head      opens or closes the fold; redraw
--   Crafts box       profitUi.crafts[id]; redraw
--   Today cell       list:EditCell; Enter -> ParseAmount -> ProfitPrices:SetYours
--                    (empty clears; SetYours asks for the judgement again itself);
--                    a refused text leaves the price and says so under the table
-- A refused text in a box puts the old text back. Every redraw is the window's
-- RenderTab: nothing here plans a leveling path.
local ADDON_NAME, LazyProf = ...

local ProfitTab = {}
LazyProf.ProfitTab = ProfitTab

local MAX_CRAFTS = 9999

-- Geometry (first guesses until a screenshot).
local MARGIN = 12
local ROW_STATUS = 20          -- the status row
local ROW_CONTROL = 28         -- a row with buttons or a box
local ROW_SORT = 32            -- the row with the dropdown
local ROW_NOTE = 16            -- a part moved to a line of its own (a text)
local LABEL_GAP = 8            -- between a label and a button group / dropdown
local LABEL_BOX_GAP = 12       -- between a label and an amount box (the box's art reaches left of it)
local BOX_NOTE_GAP = 8         -- between a box and the grey note after it
local PART_GAP = 12            -- between a row's left and right parts
local TICK_SIZE, TICK_GAP = 14, 2
local BOX_WIDTH = 56
local DROPDOWN_WIDTH = 140
local DROPDOWN_SHIFT = 16      -- the menu button's art starts this far right of its frame
local SELL_WIDTHS = { vendor = 110, auction = 150 }
local NOTICE_TOP, NOTICE_BOTTOM = 4, 4
local NOTICE_PAD_X, NOTICE_PAD_Y = 8, 6
local NOTICE_LINE = 12
local TICK = "Interface\\RaidFrame\\ReadyCheck-Ready"
local RED = { 1, 0.3, 0.3 }
local HINT_COLOR = { 0.7, 0.7, 0.7 }

-- The head's own words (the view has the rest).
local TEXT = {
    sellTo = "Sell to", vendor = "Vendor - sure", auction = "Auction - if it sells",
    minLeave = "A craft must leave at least", minHint = "sets the pay at most figures",
    sortBy = "Sort by", maxCost = "Skip crafts that cost over",
    zeroPrice = "a price must be more than 0c",
}

local function View() return LazyProf.ProfitView end
local function Money(copper) return LazyProf.ProfitReport.Money(copper) end
local function Trim(text) return ((text or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function Settings() return LazyProf.db.profile.profit end

local function Prefs()
    local s = Settings()
    return { sort = s.sort or "leaves", mode = s.mode or "vendor", maxCost = s.maxCost }
end

local function NewUi() return { open = nil, opened = false, folds = {}, crafts = {}, editing = nil } end

-- The session's state of the list (of the profession shown last).
function ProfitTab:Ui(window)
    if not window.profitUi then window.profitUi = NewUi() end
    return window.profitUi
end

-- The state of profKey's list becomes window.profitUi: each profession keeps
-- its own for the session (window.profitUis). At a switch a price box being
-- edited and a refused price's line are dropped, not kept.
function ProfitTab:UseProfession(window, profKey)
    window.profitUis = window.profitUis or {}
    if window.profitUiKey == profKey and window.profitUi then
        window.profitUis[profKey] = window.profitUi   -- (a table put in its place is the one kept)
        return window.profitUi
    end
    local old = window.profitUi
    if old then old.editing, old.editingText, old.priceError = nil, nil, nil end
    local ui = window.profitUis[profKey] or NewUi()
    ui.editing, ui.editingText, ui.priceError = nil, nil, nil
    window.profitUis[profKey] = ui
    window.profitUi, window.profitUiKey = ui, profKey
    return ui
end

local function Redraw(window)
    window:RenderTab()
end

-- Building ---------------------------------------------------------------------------

local function Text(parent, font, color)
    local fs = parent:CreateFontString(nil, "OVERLAY", LazyProf.Widgets.Fonts[font] or font)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    if color then fs:SetTextColor(color[1], color[2], color[3]) end
    return fs
end

function ProfitTab:Build(window)
    if window.profitHead then return window.profitHead end
    local Widgets = LazyProf.Widgets
    local head = CreateFrame("Frame", nil, window.body)
    head:SetHeight(1)
    head:Hide()
    window.profitHead = head
    head.spans = {}

    head.known = Text(head, "strong")
    head.prices = Text(head, "body")
    head.prices:SetJustifyH("RIGHT")
    head.tick = head:CreateTexture(nil, "ARTWORK")
    head.tick:SetTexture(TICK)
    head.tick:SetSize(TICK_SIZE, TICK_SIZE)

    head.sellLabel = Text(head, "title")
    head.sellLabel:SetText(TEXT.sellTo)
    head.sell = Widgets.CreateButtonGroup(head, {
        { text = TEXT.vendor, value = "vendor", width = SELL_WIDTHS.vendor },
        { text = TEXT.auction, value = "auction", width = SELL_WIDTHS.auction },
    }, function(value) self:OnMode(window, value) end)

    head.minLabel = Text(head, "title")
    head.minLabel:SetText(TEXT.minLeave)
    head.minBox = Widgets.CreateAmountInput(head, nil, BOX_WIDTH, function(text)
        return self:OnMinLeave(window, text)
    end)
    head.minHint = Text(head, "body", HINT_COLOR)
    head.minHint:SetText(TEXT.minHint)

    head.sortLabel = Text(head, "title")
    head.sortLabel:SetText(TEXT.sortBy)
    head.sort = Widgets.CreateDropdown(head, nil, DROPDOWN_WIDTH)
    head.sort:SetOptions(function()
        local sort = self:SortShown()
        local options = {}
        for i, option in ipairs(View().SortOptions(Settings().mode)) do
            options[i] = { text = option.text, value = option.value, checked = option.value == sort }
        end
        return options
    end, function(value) self:OnSort(window, value) end)
    head.maxLabel = Text(head, "title")
    head.maxLabel:SetText(TEXT.maxCost)
    head.maxBox = Widgets.CreateAmountInput(head, nil, BOX_WIDTH, function(text)
        return self:OnMaxCost(window, text)
    end)

    head.notice = Widgets.CreateBox(head, "potential")
    head.noticeText = head.notice:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
    head.noticeText:SetJustifyH("LEFT")
    head.noticeText:SetJustifyV("TOP")
    head.noticeText:SetWordWrap(true)
    head.notice:Hide()
    return head
end

-- The order shown: the saved one, read as "leaves" where the mode has no such order.
function ProfitTab:SortShown()
    local sort = Settings().sort or "leaves"
    for _, option in ipairs(View().SortOptions(Settings().mode)) do
        if option.value == sort then return sort, option.text end
    end
    local first = View().SortOptions(Settings().mode)[1]
    return first.value, first.text
end

-- Filling ----------------------------------------------------------------------------

local function Fill(self, window, headTexts)
    local head = window.profitHead
    local profit = Settings()
    head.known:SetText(headTexts.known or "")
    local prices = headTexts.prices or { text = "", color = HINT_COLOR }
    head.prices:SetText(prices.text)
    head.prices:SetTextColor(prices.color[1], prices.color[2], prices.color[3])
    head.tick:SetShown(prices.tick and true or false)
    head.sell:SetSelected(profit.mode or "vendor")
    head.minBox:SetValueText(Money(profit.minLeave or 0))
    head.maxBox:SetValueText(profit.maxCost and Money(profit.maxCost) or "")
    local _, sortText = self:SortShown()
    head.sort:SetText(sortText)
    head.noticeText:SetText(headTexts.notice or "")
    head.hasNotice = headTexts.notice ~= nil
end

-- The open card's recipe id now.
function ProfitTab:OpenId(window, state, prefs)
    local ui = self:Ui(window)
    if ui.opened then return ui.open end
    return View().FirstShown(state, prefs)
end

-- The red line of a refused price: under the reagent table of the card that
-- shows the item's Today cell; as the list's first row when no card shows it.
local function AddPriceError(rows, refused)
    local card
    for _, row in ipairs(rows) do
        if row.kind == "cols" and row.card and row.itemId == refused.itemId then card = row.card; break end
    end
    local line = { kind = "line", text = refused.text, color = RED, wrap = true }
    local at
    if card then
        for i, row in ipairs(rows) do
            if row.card == card and (row.kind == "cols" or row.kind == "head") then at = i end
        end
    end
    if not at then
        table.insert(rows, 1, line)
        return
    end
    line.card = card
    table.insert(rows, at + 1, line)
end

function ProfitTab:Rows(window, profKey)
    self:Build(window)
    local V = View()
    local ui = self:UseProfession(window, profKey)
    local list = window.list
    -- What is being typed goes on after the redraw (AfterRender): a price box
    -- still open, or the Crafts number, unless it was just taken with Enter.
    if ui.editing then
        if list:EditingCell() and list.editBox then
            ui.editingText = list.editBox:Typing()
        else
            ui.editing, ui.editingText = nil, nil
        end
    end
    ui.craftsTyping = nil
    for _, row in ipairs(list.rows or {}) do
        local typing = row.inputSpec and not ui.craftsTaken and row.input:Typing()
        if typing then ui.craftsTyping = { card = row.desc.card, typing = typing } end
    end

    local state = LazyProf.Profit:TabState(profKey)
    local prefs = Prefs()
    local headTexts = V.Head(state, prefs)
    window.profitHeadShown = state.kind == "ok"
    Fill(self, window, headTexts)

    local info = LazyProf.Constants.PROFESSIONS[profKey or ""]
    local stateRows, follows = V.StateRows(state, info and info.name)
    local rows = {}
    for _, row in ipairs(stateRows or {}) do rows[#rows + 1] = row end
    local refused = ui.priceError
    ui.priceError = nil
    if follows and state.kind == "ok" then
        local open = self:OpenId(window, state, prefs)
        local view = V.Rows(state, prefs, {
            open = open, folds = ui.folds, crafts = ui.crafts,
            houseKey = LazyProf.ProfitPrices and LazyProf.ProfitPrices:HouseKey() or nil,
            icon = function(itemId)
                local _, _, icon = LazyProf.Utils.GetItemInfo(itemId)
                return icon
            end,
            onRow = function(id) self:OnRow(window, id) end,
            onFold = function(name) self:OnFold(window, name) end,
            onCrafts = function(id, text) return self:OnCrafts(window, id, text) end,
            onPrice = function(itemId, desc) self:OnPrice(window, itemId, desc) end,
        })
        for _, row in ipairs(view) do rows[#rows + 1] = row end
        if refused then AddPriceError(rows, refused) end
    end
    window.profitState, window.profitPrefs = state, prefs
    return rows, { title = headTexts.title, right = headTexts.counts }
end

function ProfitTab:AfterRender(window)
    local ui = window.profitUi
    local crafts = ui and ui.craftsTyping
    if crafts then
        ui.craftsTyping = nil
        for _, row in ipairs(window.list.rows) do
            if row.inputSpec and row.desc.card == crafts.card then row.input:ResumeTyping(crafts.typing) end
        end
    end
    if not (ui and ui.editing) then return end
    for index, row in ipairs(window.list.rows) do
        local desc = row.desc
        if desc.itemId == ui.editing and desc.kind == "cols" and desc.colButtons and desc.colButtons[2] then
            local itemId, typing = ui.editing, ui.editingText
            window.list:EditCell(index, 2, desc.cols[2] or "", function(text)
                return self:CommitPrice(window, itemId, text)
            end)
            if typing then window.list.editBox:ResumeTyping(typing) end
            return
        end
    end
    ui.editing, ui.editingText = nil, nil
end

-- Clicks -----------------------------------------------------------------------------

function ProfitTab:OnMode(window, mode)
    Settings().mode = mode
    Redraw(window)
end

function ProfitTab:OnMinLeave(window, text)
    local copper = LazyProf.Profit.ParseAmount(text)
    if not copper then return false end
    Settings().minLeave = copper
    Redraw(window)
    return true
end

function ProfitTab:OnSort(window, value)
    Settings().sort = value
    Redraw(window)
end

function ProfitTab:OnMaxCost(window, text)
    if Trim(text) == "" then
        Settings().maxCost = nil
        Redraw(window)
        return true
    end
    local copper = LazyProf.Profit.ParseAmount(text)
    if not copper or copper <= 0 then return false end
    Settings().maxCost = copper
    Redraw(window)
    return true
end

function ProfitTab:OnRow(window, id)
    local ui = self:Ui(window)
    local current = self:OpenId(window, window.profitState or {}, window.profitPrefs or Prefs())
    ui.open = (current ~= id) and id or nil
    ui.opened = true
    Redraw(window)
end

function ProfitTab:OnFold(window, name)
    local ui = self:Ui(window)
    ui.folds[name] = not ui.folds[name]
    Redraw(window)
end

function ProfitTab:OnCrafts(window, id, text)
    local digits = Trim(text)
    local n = digits:find("^%d+$") and tonumber(digits)
    if not (n and n >= 1 and n <= MAX_CRAFTS) then return false end
    local ui = self:Ui(window)
    ui.crafts[id] = n
    ui.craftsTaken = true
    Redraw(window)
    ui.craftsTaken = nil
    return true
end

-- A Today cell: a box over it holding the price shown there.
function ProfitTab:OnPrice(window, itemId, desc)
    local list = window.list
    for index, row in ipairs(list.rows) do
        if row.desc == desc then
            self:Ui(window).editing = itemId
            list:EditCell(index, 2, desc.cols and desc.cols[2] or "", function(text)
                return self:CommitPrice(window, itemId, text)
            end)
            return
        end
    end
end

function ProfitTab:CommitPrice(window, itemId, text)
    local ui = self:Ui(window)
    ui.editing, ui.editingText = nil, nil
    local Prices = LazyProf.ProfitPrices
    if Trim(text) == "" then
        Prices:SetYours(itemId, nil)
        Redraw(window)
        return true
    end
    local copper, why = LazyProf.Profit.ParseAmount(text)
    if copper == 0 then copper, why = nil, TEXT.zeroPrice end
    if not copper then
        ui.priceError = { itemId = itemId, text = why }
        Redraw(window)
        return false
    end
    Prices:SetYours(itemId, copper)
    Redraw(window)
    return true
end

-- Layout -----------------------------------------------------------------------------

-- Put a font string at `left` (pixels from the body's left) on the line whose
-- centre is `centre` below the head's top, as wide as its text.
local function PlaceText(head, name, fs, rowKey, left, centre, width, anchor)
    width = width or LazyProf.Widgets.OneLineWidth(fs)
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", anchor or head, "TOPLEFT", left, -centre)
    fs:SetWidth(width)
    fs:Show()
    head.spans[name] = { region = fs, row = rowKey, left = left, right = left + width, text = true }
    return left + width
end

local function PlaceFrame(head, name, frame, rowKey, left, centre, width, region)
    frame:ClearAllPoints()
    frame:SetPoint("LEFT", head, "TOPLEFT", left, -centre)
    head.spans[name] = { region = region or frame, row = rowKey, left = left, right = left + width }
end

function ProfitTab:Layout(window, top, statusCentre)
    local head = window.profitHead
    local width = window.frame:GetWidth()
    local Widgets = LazyProf.Widgets
    local right = width - MARGIN
    head.spans = {}
    local y = 0

    -- Status, on the window's status line: known left, prices right (on the
    -- head's first row when they do not fit beside it).
    local body = window.body
    local knownEnd = PlaceText(head, "known", head.known, 1, MARGIN, statusCentre, nil, body)
    local tickRoom = head.tick:IsShown() and (TICK_SIZE + TICK_GAP) or 0
    local pricesW = Widgets.OneLineWidth(head.prices)
    local pricesRow, pricesCentre, pricesAnchor = 1, statusCentre, body
    if knownEnd + PART_GAP + tickRoom + pricesW > right then
        pricesRow, pricesCentre, pricesAnchor = 2, y + ROW_STATUS / 2, head
        pricesW = math.min(pricesW, right - MARGIN - tickRoom)
        y = y + ROW_STATUS
    end
    PlaceText(head, "prices", head.prices, pricesRow, right - pricesW, pricesCentre, pricesW, pricesAnchor)
    head.tick:ClearAllPoints()
    head.tick:SetPoint("RIGHT", pricesAnchor, "TOPLEFT", right - pricesW - TICK_GAP, -pricesCentre)

    -- Sell to
    local centre = y + ROW_CONTROL / 2
    local x = PlaceText(head, "sellLabel", head.sellLabel, 3, MARGIN, centre)
    local groupW = SELL_WIDTHS.vendor + SELL_WIDTHS.auction
    PlaceFrame(head, "sell", head.sell.frame, 3, x + LABEL_GAP, centre, groupW)
    y = y + ROW_CONTROL

    -- A craft must leave at least [box] sets the pay at most figures
    centre = y + ROW_CONTROL / 2
    x = PlaceText(head, "minLabel", head.minLabel, 4, MARGIN, centre)
    PlaceFrame(head, "minBox", head.minBox, 4, x + LABEL_BOX_GAP, centre, BOX_WIDTH)
    head.minBox:SetSize(BOX_WIDTH, 20)
    x = x + LABEL_BOX_GAP + BOX_WIDTH + BOX_NOTE_GAP
    local hintW = Widgets.OneLineWidth(head.minHint)
    y = y + ROW_CONTROL
    if x + hintW > right then
        PlaceText(head, "minHint", head.minHint, 5, MARGIN, y + ROW_NOTE / 2, math.min(hintW, right - MARGIN))
        y = y + ROW_NOTE
    else
        PlaceText(head, "minHint", head.minHint, 4, x, centre)
    end

    -- Sort by [dropdown]     Skip crafts that cost over [box]
    centre = y + ROW_SORT / 2
    x = PlaceText(head, "sortLabel", head.sortLabel, 6, MARGIN, centre)
    local artLeft = x + LABEL_GAP
    PlaceFrame(head, "sort", head.sort.frame, 6, artLeft - DROPDOWN_SHIFT, centre, DROPDOWN_WIDTH)
    head.spans.sort.left, head.spans.sort.right = artLeft, artLeft + DROPDOWN_WIDTH
    head.sort:Show()
    local maxW = Widgets.OneLineWidth(head.maxLabel)
    local boxLeft = right - BOX_WIDTH
    local rowKey = 6
    if boxLeft - LABEL_BOX_GAP - maxW < artLeft + DROPDOWN_WIDTH + PART_GAP then
        y = y + ROW_SORT
        rowKey = 7
        centre = y + ROW_CONTROL / 2
        PlaceText(head, "maxLabel", head.maxLabel, rowKey, MARGIN, centre)
        boxLeft = MARGIN + maxW + LABEL_BOX_GAP
        y = y + ROW_CONTROL
    else
        PlaceText(head, "maxLabel", head.maxLabel, rowKey, boxLeft - LABEL_BOX_GAP - maxW, centre)
        y = y + ROW_SORT
    end
    PlaceFrame(head, "maxBox", head.maxBox, rowKey, boxLeft, centre, BOX_WIDTH)
    head.maxBox:SetSize(BOX_WIDTH, 20)

    -- The auction notice: a framed text as tall as it wraps.
    if head.hasNotice then
        local boxWidth = width - 2 * MARGIN
        head.noticeText:ClearAllPoints()
        head.noticeText:SetWidth(boxWidth - 2 * NOTICE_PAD_X)
        head.noticeText:SetPoint("TOPLEFT", head.notice, "TOPLEFT", NOTICE_PAD_X, -NOTICE_PAD_Y)
        local textHeight = math.max(NOTICE_LINE, head.noticeText:GetStringHeight() or 0)
        local boxHeight = textHeight + 2 * NOTICE_PAD_Y
        head.notice:ClearAllPoints()
        head.notice:SetPoint("TOPLEFT", head, "TOPLEFT", MARGIN, -(y + NOTICE_TOP))
        head.notice:SetSize(boxWidth, boxHeight)
        head.notice:Show()
        y = y + NOTICE_TOP + boxHeight + NOTICE_BOTTOM
    else
        head.notice:Hide()
    end

    head:ClearAllPoints()
    head:SetPoint("TOPLEFT", window.body, "TOPLEFT", 0, -top)
    head:SetPoint("TOPRIGHT", window.body, "TOPRIGHT", 0, -top)
    head:SetHeight(y)
    head:Show()
    return top + y
end

function ProfitTab:Hide(window)
    if window.profitHead then window.profitHead:Hide() end
end
