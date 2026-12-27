-- Modules/UI/ProfitTab.lua
-- The Profit tab of the LazyProf window (WoW Forever): a line of controls, the recipe
-- list under its column titles, and the chosen recipe in a panel under the list. Thin:
-- every figure and every text comes from the profit view (Modules/Profit/View.lua) over
-- the state Profit:TabState gives and the prices Profit.PriceNow gives; this file places
-- frames and passes clicks on.
--
--   ProfitTab:Build(window)            the frames, once, inside the window's body, hidden
--   ProfitTab:Rows(window, profKey)    -> rows, {}: asks Profit:TabState (the one
--                                      place that does, GuideWindow:ProfitRows), fills the
--                                      controls and the panel, returns the list's rows.
--                                      Asks for the slices of a state that is pending
--                                      (LazyProf:ScheduleProfitSlices)
--   ProfitTab:Layout(window, top, centre) -> listTop, height   before the list is drawn:
--                                      places the controls, centred `centre` below the
--                                      body's top (the window hides its status line
--                                      there), and the titles at `top`; the list's room
--                                      starts at `listTop`. `height`: what the list had
--                                      last, until it is drawn
--   ProfitTab:PlaceUnder(window)       after the list is drawn: its titles over its columns,
--                                      its height, the panel under it (draws the panel's
--                                      list)
--   ProfitTab:Hide(window)
--   ProfitTab:WaitsFor(window, itemId) -> bool   does the panel lack this item's data?
--
-- window.profitHead   .sell, .minBox, .unlearned, .hidden (controls; the last one only while the
--                     profession has a recipe he has hidden), .titles (the list's column
--                     titles), .find (the search box, in the place of the names' title). In a
--                     narrow window words go or get shorter, and at last the two toggles stand on a
--                     line of their own (PlaceControls): the buttons always fit
-- window.profitPanel  .icon, .name, .stepper, .learn (a row list: how to get what he has not
--                     learned, between the name and the note), .note, .sums, .outcomeTitles, .outcomes
--                     (what the item disenchants into, only while the tab sells that way: a
--                     row list), .titles, .list (the reagents), .hide, .button, and
--                     .data = what V.Panel gave for the last redraw (nil: no recipe)
-- window.profitState, window.profitPrefs   the state and the choices last drawn
-- window.profitPlace  .titlesTop, .listTop, .cap (the most the list may have), .height (what
--                     it has), .profKey (whose list that is)
--
-- Who is how high. The list is as tall as its rows, at most the cap: what a panel of the
-- usual size (STANDARD_PANEL) leaves of the window, never less than five rows (MIN_LIST).
-- The panel starts right under the list and is as high as it needs; when that is more than
-- the window has, its reagents scroll. The cap goes by the window and the way of selling
-- alone, and the panel keeps the room of the note and of the tallest sums whether it has
-- them or not. So the panel's top moves only when the list's rows change, and a reagent's
-- row stays under the mouse: neither another recipe nor OnCount nor OnWay (which leave the
-- list alone) moves the panel.
-- (Except: a switch that makes the block on how to get it longer, by a maker to learn or by
-- the payback, moves what stands under it down, once.)
-- While recipes not learned are still to be judged (state.pending) the list keeps the height
-- it had, at a profession's first drawing the cap; the redraw with all of them goes by the
-- rows again.
-- The block on how to get a recipe comes on top of the panel's usual size: what stands under
-- it is lower for a recipe that has one, and the reagents scroll sooner. Where not even one
-- reagent would be left, the block scrolls.
-- So does the one on what the item disenchants into, between the sums and the reagents. In
-- that mode the sums are taller too, and the cap leaves the panel at least what the whole
-- block and one reagent take (DISENCHANT_LEAST), as far as the list has its five rows. Only
-- in a window too low for all of it with a block on how to get the recipe does this one scroll.
-- From its first click on, a Buy / Make switch also holds the reagents' column widths (its
-- own place goes by them where a name is cut) and how far they are scrolled, both until
-- another recipe is chosen (panel.held). Only a table that fits once it is shorter goes to
-- its top. The room of the block is held with them, for a switch can take the line on a maker
-- to learn away and bring it back. All of it ends when the recipe, or a maker its plan can
-- use, is learned (or no longer shown: "Unlearned" switched off).
--
-- window.profitUis[profKey] is the session's state of a profession, never saved;
-- window.profitUi is the one shown (its key: window.profitUiKey):
--   sel      the chosen recipe's id. Kept while the list has it (V.Listed) or the order;
--            else the first recipe drawn is taken, and with none drawn there is no panel.
--            The panel never shows a figure of before (row.old): the state is asked for the
--            chosen recipe, again when the choice falls on another one here. One not learned
--            that leaves too little by its new figures stays until the others are of now too
--   n        its number of crafts; what the order has left of it when it was chosen from there
--   last     the number typed last, for a recipe the order has nothing left to make of: one
--            that is not in it, or is finished
--   ordered  the order's number of it as drawn last (nil: nothing left): when that changes,
--            n follows, but not while another number is being typed
--   ways     [recipe id][itemId] = "buy" | "make" chosen for recipes that are not in the order
--   folds    { unjudged = true | false }: he opened or closed that fold
--   search   what stands in the search box. While it has text the list is what it finds
--            (V.List), sel one of those when there is any, also one Min profit hides
--   editing, editingPlace, editingText   the price box: its item, the place of
--            its row (the view's desc.place), and what is typed while it is drawn again;
--            the box goes, with nothing saved, when a switch takes that row away
--   priceError   { itemId, place, text } of a refused price: a red line under the item until the
--            next click or edit in the tab
--
-- What a click does. OnMode, OnMinLeave, CommitPrice, OnClearPrices and OnUnlearned have the
-- recipes judged again (Profit:TabState sees that its inputs changed), OnRow at most the one
-- chosen; nothing here plans a leveling path:
--   OnMode(window, mode)         profile.profit.mode
--   OnMinLeave(window, copper)   profile.profit.minLeave (0 allowed), saved at every key; the
--                                recipes are judged when the typing rests (TYPING_REST), or
--                                before OnButton acts
--   CommitPrice(window, itemId, text)   ProfitPrices:SetYours; empty clears it
--   OnSort(window, key)          profile.profit.sort; the title it is sorted by again: .reversed
--   OnRow(window, id)            the list scrolls as far as the recipe needs to show
--   OnUnlearned(window)          profile.profit.unlearned, the other way; off, a chosen recipe
--                                he has not learned gives way to the first of the list
--   OnHide(window)               ProfitHidden: hides the chosen recipe, or puts it back. A row
--                                that goes leaves the choice to the next one
--   OnShowHidden(window)         hidden recipes in the list or not, for the session. Only the
--                                first showing judges, and only them
--   OnFind(window, text)         at every key; the list goes to its top
--   OnFold(window, name)         the opposite of what the fold shows, for the session
--   OnPrice(window, itemId, desc)
--   OnCount(window, n)           every number typed; the panel only
--   OnWay(window, itemId, way)   the order's way when the order has the recipe, also one
--                                the game changed since; else this session's; the panel only
--   OnButton(window)             adds the recipe to the order, sets its number or takes
--                                new max prices (LazyProf.ProfitOrder)
-- Typing survives every redraw: the stepper, the search and the Min profit boxes are never hidden by one,
-- and the price box is opened again as it was.
--
-- (A material of the block on what the item disenchants into has a price to type as well, also
-- when it is what the recipe has no figures for. That row's place tells which of the two lists
-- has the box, and a refused price's line stands in the one it was typed in.)
--
-- What the shopping order's reagent table (Modules/UI/OrderTab.lua) shares with the panel's:
--   ProfitTab.PriceReader() -> function(itemId) -> price, kind, now   each item read once
--   ProfitTab.PriceBox      the box of the player's own price, for any `ui` with the fields
--                           editing, editingPlace, editingText, priceError and any row list:
--     Keep(ui, list)            before the list is drawn: what is being typed
--     Restore(ui, list, commit) after it: the box again as it was; commit(itemId, text)
--     Open(ui, list, itemId, desc, commit, redraw)   a click on a price; redraw() is called
--                               first when a refused price's line has to go
--     Take(ui, itemId, text) -> bool   the text typed becomes the item's own price (empty:
--                               none any more); false and ui.priceError when it is refused
--     DropError(ui) -> bool     forget a refused price; was there one
--     AddError(ui, rows)        its red line among the rows
--                           (With two lists only the one the row is in is handed over.)
local ADDON_NAME, LazyProf = ...

local ProfitTab = {}
LazyProf.ProfitTab = ProfitTab

-- Geometry (first guesses until a screenshot).
local MARGIN = 12
local FIND_LEFT = 6            -- the search box in the names' title: its art reaches left
local FIND_AIR = 13            -- between it and the column right of it
local FIND_LEAST = 80
local FIND_BOTTOM = 3
local LABEL_GAP = 8            -- between a label and what it names
local BOX_GAP = 12             -- between a label and a number box (its art reaches left)
local GROUP_GAP = 12           -- between "Sell to" with its buttons and "Min profit"
local MODE_WIDTH = 58          -- a "Sell to" button
local DISENCHANT_WIDTH = 80    -- ... and the longest of them
local SELL_WIDTH = 2 * MODE_WIDTH + DISENCHANT_WIDTH
local CONTROL_LINE = 24        -- a second line of controls
local UNLEARNED_WIDTH = 74
local HIDDEN_WIDTH, HIDDEN_WIDTH_SHORT = 86, 56   -- "Show hidden", "Hidden"
local HIDE_WIDTH = 64
local TIGHT_GAP = 6            -- between two toggles; in a narrow window between all groups
local LIST_LEFT = 10           -- the window's list: its left, and its scroll bar's room
local LIST_RIGHT = 34
local LIST_BOX_INSET = 4       -- the window's list: its box reaches this far beyond it on every side
local LIST_ROOM = 4 + LIST_BOX_INSET   -- from the titles to the list: a gap, then the box's edge
local MIN_LIST = 5 * 22 + 8    -- five recipes always show (rows of 22, and 8 under a list's last row)
local PANEL_INSET = 6          -- the panel is as far out as the list's box
local PANEL_BOTTOM = 20        -- the window's resize grip stays free
local PANEL_GAP = 4            -- between the list's box and the panel
local PAD = 8                  -- inside the panel
local HEAD_HEIGHT = 24         -- the panel's icon, name and number
local ICON_SIZE = 20
local NOTE_HEIGHT = 14
local PART_GAP = 4             -- between the panel's parts
local SCROLL_ROOM = 24         -- right of the panel's list
local LEARN_LINE = 16          -- a line of the block on how to get a recipe
local LEARN_LEAST = 40         -- of that block one line always shows
local MIN_REAGENTS = 22 + 8    -- the panel's list never goes under one row
local BUTTON_ROW = 28
local SUMS_HEIGHT = 74         -- the sums at their tallest: large amount, note on two lines (Widgets/SumBoxes.lua)
local SUMS_HEIGHT_DISENCHANT = 102   -- ... with two notes on two lines each under the profit
local TITLES_HEIGHT = 31       -- the reagents' titles with a small line under them
-- What an item disenchants into: titles and three rows with a line under the price (one with a
-- foot has a single row).
local OUTCOMES_HEIGHT = 20 + 3 * 34 + 8
local STANDARD_REAGENTS = 6 * 22 + 8
-- All of a panel but its sums and its reagents.
local PANEL_REST = PART_GAP + HEAD_HEIGHT + NOTE_HEIGHT + PART_GAP + PART_GAP + TITLES_HEIGHT + BUTTON_ROW + PART_GAP
local STANDARD_PANEL = PANEL_REST + SUMS_HEIGHT + STANDARD_REAGENTS
local DISENCHANT_LEAST = PANEL_REST + SUMS_HEIGHT_DISENCHANT + OUTCOMES_HEIGHT + MIN_REAGENTS
-- (These repeat what other files draw; the tests hold them against the real thing.)
ProfitTab.SUMS_HEIGHT, ProfitTab.TITLES_HEIGHT = SUMS_HEIGHT, TITLES_HEIGHT
ProfitTab.SUMS_HEIGHT_DISENCHANT, ProfitTab.OUTCOMES_HEIGHT = SUMS_HEIGHT_DISENCHANT, OUTCOMES_HEIGHT

local QUESTION_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local RED = { 1, 0.3, 0.3 }
local ORANGE = { 1, 0.5, 0 }
local WHITE = { 1, 1, 1 }
local GREY = { 0.7, 0.7, 0.7 }
local PRICE_COL = 3

local TEXT = {
    sellTo = "Sell to", vendor = "Vendor", auction = "Auction", disenchant = "Disenchant",
    minProfit = "Min profit", perCraft = "per craft", craft = "Craft",
    find = "Find a recipe",
    unlearned = "Unlearned",
    unlearnedTip = "Show recipes you have not learned, in grey, with how to get them.",
    hidden = "Show hidden", hiddenShort = "Hidden", minShort = "Min",
    zeroPrice = "a price must be more than 0c",
}

local function View() return LazyProf.ProfitView end
local function Trim(text) return ((text or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function Settings() return LazyProf.db.profile.profit end

local function Icon(itemId)
    local _, _, icon = LazyProf.Utils.GetItemInfo(itemId)
    return icon
end

-- What the views are told of the profession and of the items that teach its recipes (`ui` as
-- V.LearnLines takes it; the shopping order's context too).
function ProfitTab.LearnInputs(window, profKey, ui)
    local info = LazyProf.Constants.PROFESSIONS[profKey or ""]
    ui.skill, ui.profession = window:SkillIn(profKey), info and info.name
    ui.patternName = function(itemId) return (LazyProf.Utils.GetItemInfo(itemId)) end
    return ui
end

-- The session's state ------------------------------------------------------------------

local function NewUi() return { sel = nil, n = 1, last = 1, ways = {}, folds = {} } end

local function DropEditing(ui)
    ui.editing, ui.editingPlace, ui.editingText = nil, nil, nil
end

-- The box of the player's own price (see the header).
local PriceBox = {}
ProfitTab.PriceBox = PriceBox

-- Every click and edit in a tab takes a refused price's line away with its redraw.
function PriceBox.DropError(ui)
    local had = ui.priceError ~= nil
    ui.priceError = nil
    return had
end

-- The line stands under the row it was typed in, else under the item, else first.
function PriceBox.AddError(ui, rows)
    local refused = ui.priceError
    if not refused then return end
    local at
    for i, row in ipairs(rows) do
        if row.itemId == refused.itemId then
            if row.place == refused.place then at = i + 1 break end
            at = at or i + 1
        end
    end
    at = at or 1
    table.insert(rows, at, { kind = "line", text = refused.text, color = RED, wrap = true })
end

local function PriceCol(desc) return desc.priceCol or PRICE_COL end

-- The row at `place` (nil: the first one) with that item and a price to type.
local function PriceRow(list, itemId, place)
    for index, row in ipairs(list.rows) do
        local button = row.desc.itemId == itemId and row.desc.colButtons and row.desc.colButtons[PriceCol(row.desc)]
        if button and button.onClick and (place == nil or row.desc.place == place) then return index, row.desc end
    end
end

local function OpenAt(list, index, desc, commit)
    local itemId, col = desc.itemId, PriceCol(desc)
    list:EditCell(index, col, desc.price and desc.cols[col] or "", function(text)
        return commit(itemId, text)
    end)
end

function PriceBox.Keep(ui, list)
    if not ui.editing then return end
    if list:EditingCell() then ui.editingText = list.editBox:Typing() else DropEditing(ui) end
end

function PriceBox.Restore(ui, list, commit)
    if not ui.editing then return end
    local index, desc = PriceRow(list, ui.editing, ui.editingPlace)
    if not index then
        DropEditing(ui)
        return
    end
    OpenAt(list, index, desc, commit)
    if ui.editingText then list.editBox:ResumeTyping(ui.editingText) end
end

-- desc: the row clicked, when the item has several.
function PriceBox.Open(ui, list, itemId, desc, commit, redraw)
    local index, found = PriceRow(list, itemId, desc and desc.place)
    if not index then return end
    local place = found.place
    if PriceBox.DropError(ui) then
        redraw()
        index, found = PriceRow(list, itemId, place)
    end
    ui.editing, ui.editingPlace, ui.editingText = itemId, place, nil
    OpenAt(list, index, found, commit)
end

function PriceBox.Take(ui, itemId, text)
    local Prices, place = LazyProf.ProfitPrices, ui.editingPlace
    DropEditing(ui)
    PriceBox.DropError(ui)
    if Trim(text) == "" then
        Prices:SetYours(itemId, nil)
        return true
    end
    local copper, why = LazyProf.Profit.ParseAmount(text)
    if copper == 0 then copper, why = nil, TEXT.zeroPrice end
    if not copper then
        ui.priceError = { itemId = itemId, place = place, text = why }
        return false
    end
    Prices:SetYours(itemId, copper)
    return true
end

function ProfitTab:Ui(window)
    if not window.profitUi then window.profitUi = NewUi() end
    return window.profitUi
end

-- profKey's state becomes window.profitUi. At a switch a price being typed and a refused
-- price's line are dropped.
function ProfitTab:UseProfession(window, profKey)
    window.profitUis = window.profitUis or {}
    local old = window.profitUi
    if not (window.profitUiKey == profKey and old) then
        local ui = window.profitUis[profKey] or NewUi()
        for _, state in ipairs({ old or ui, ui }) do
            DropEditing(state)
            state.priceError = nil
        end
        window.profitUi, window.profitUiKey = ui, profKey
    end
    window.profitUis[profKey] = window.profitUi
    return window.profitUi
end

local function Redraw(window)
    window:RenderTab()
end

-- Building -----------------------------------------------------------------------------

local function Text(parent, font, text)
    local fs = parent:CreateFontString(nil, "OVERLAY", LazyProf.Widgets.Fonts[font])
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    fs:SetText(text or "")
    return fs
end

-- The item's tooltip with the notes under it, right of the window.
local function ShowPanelTip(window, owner)
    local data = window.profitPanel.data
    if not data then return end
    GameTooltip:SetOwner(owner, "ANCHOR_NONE")
    GameTooltip:SetPoint("TOP", owner, "TOP", 0, 0)
    GameTooltip:SetPoint("LEFT", window.frame, "RIGHT", 2, 0)
    if data.itemId then GameTooltip:SetItemByID(data.itemId) end
    for i, line in ipairs(data.tooltip) do
        if i > 1 or not data.itemId then
            GameTooltip:AddLine(LazyProf.Widgets.Coins(line[1]), line[2] or 1, line[3] or 1, line[4] or 1, true)
        end
    end
    if data.itemId then GameTooltip:AddLine("Shift-click to link", 0.5, 0.5, 0.5, true) end
    GameTooltip:Show()
end

-- What the panel's button is for, right of the window; nothing for one that says it itself.
local function ShowButtonTip(window, button, key)
    local data = window.profitPanel.data
    local lines = data and data[key].tooltip
    if not lines then return end
    GameTooltip:SetOwner(button, "ANCHOR_NONE")
    GameTooltip:SetPoint("TOP", button, "TOP", 0, 0)
    GameTooltip:SetPoint("LEFT", window.frame, "RIGHT", 2, 0)
    for _, line in ipairs(lines) do GameTooltip:AddLine(line[1], line[2] or 1, line[3] or 1, line[4] or 1, true) end
    GameTooltip:Show()
end

local function BuildHead(self, window)
    local Widgets = LazyProf.Widgets
    local head = CreateFrame("Frame", nil, window.body)
    head:SetPoint("TOPLEFT", window.body, "TOPLEFT", 0, 0)
    head:SetPoint("TOPRIGHT", window.body, "TOPRIGHT", 0, 0)
    head:SetHeight(1)
    head:Hide()

    head.sellLabel = Text(head, "title", TEXT.sellTo)
    head.sell = Widgets.CreateButtonGroup(head, {
        { text = TEXT.vendor, value = "vendor", width = MODE_WIDTH },
        { text = TEXT.auction, value = "auction", width = MODE_WIDTH, tooltip = View().AuctionTip() },
        { text = TEXT.disenchant, value = "disenchant", width = DISENCHANT_WIDTH, tooltip = View().DisenchantTip() },
    }, function(mode) self:OnMode(window, mode) end)
    head.minLabel = Text(head, "title", TEXT.minProfit)
    head.minBox = Widgets.CreateMoneyInput(head, function(copper) self:OnMinLeave(window, copper) end)
    head.perCraft = Text(head, "body", TEXT.perCraft)
    head.unlearned = Widgets.CreateToggleButton(head, TEXT.unlearned, UNLEARNED_WIDTH, TEXT.unlearnedTip,
        function() self:OnUnlearned(window) end)
    head.hidden = Widgets.CreateToggleButton(head, TEXT.hidden, HIDDEN_WIDTH, function() return head.hiddenTip end,
        function() self:OnShowHidden(window) end)
    head.titles = Widgets.CreateColumnTitles(head, function(key) self:OnSort(window, key) end)
    head.find = Widgets.CreateSearchBox(head, "LazyProfProfitFind", TEXT.find, function(text) self:OnFind(window, text) end)
    head.find.frame:SetFrameLevel((head.titles:GetFrameLevel() or 1) + 5)   -- (it stands on a title's button)
    return head
end

local function BuildPanel(self, window)
    local Widgets = LazyProf.Widgets
    local panel = Widgets.CreateBox(window.body, "plain")
    panel:Hide()
    panel.icon = panel:CreateTexture(nil, "ARTWORK")
    panel.icon:SetSize(ICON_SIZE, ICON_SIZE)
    panel.name = Text(panel, "strong")
    panel.note = Text(panel, "body")
    panel.note:SetTextColor(ORANGE[1], ORANGE[2], ORANGE[3])
    -- (Over the name and over the note: the block on how to get it can stand between them.)
    for _, key in ipairs({ "hover", "noteHover" }) do
        local hover = CreateFrame("Frame", nil, panel)
        panel[key] = hover
        hover:EnableMouse(true)
        hover:SetScript("OnEnter", function(owner) ShowPanelTip(window, owner) end)
        hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
        hover:SetScript("OnMouseUp", function(_, mouseButton)
            local data = panel.data
            if mouseButton == "LeftButton" and data and data.itemId and IsShiftKeyDown() then
                Widgets.LinkItem(data.itemId)
            end
        end)
    end
    panel.learn = Widgets.CreateRowList(panel, "LazyProfProfitLearn")
    panel.learn:SetTooltipAnchor(window.frame)
    panel.craftLabel = Text(panel, "title", TEXT.craft)
    panel.stepper = Widgets.CreateStepper(panel, function(n) self:OnCount(window, n) end)
    panel.sums = Widgets.CreateSumBoxes(panel)
    panel.sums:SetTooltipAnchor(window.frame)
    panel.outcomeTitles = Widgets.CreateColumnTitles(panel, function() end)
    panel.outcomes = Widgets.CreateRowList(panel, "LazyProfProfitOutcomes")
    panel.outcomes:SetTooltipAnchor(window.frame)
    panel.titles = Widgets.CreateColumnTitles(panel, function() end)
    panel.list = Widgets.CreateRowList(panel, "LazyProfProfitReagents")
    panel.list:SetTooltipAnchor(window.frame)
    panel.button = Widgets.CreateButton(panel, "", function()
        GameTooltip:Hide()   -- (the button may stand for something else now)
        self:OnButton(window)
    end)
    panel.button:SetMotionScriptsWhileDisabled(true)
    panel.button:SetScript("OnEnter", function(button) ShowButtonTip(window, button, "button") end)
    panel.button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    panel.hide = Widgets.CreateQuietButton(panel, "", HIDE_WIDTH, 20)
    panel.hide:SetScript("OnClick", function()
        GameTooltip:Hide()
        self:OnHide(window)
    end)
    panel.hide:SetScript("OnEnter", function(button) ShowButtonTip(window, button, "hide") end)
    panel.hide:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return panel
end

function ProfitTab:Build(window)
    if window.profitHead then return end
    window.profitHead = BuildHead(self, window)
    window.profitPanel = BuildPanel(self, window)
end

-- Filling ------------------------------------------------------------------------------

-- The prices as the view asks for them, each item read once per redraw.
function ProfitTab.PriceReader()
    local known = {}
    return function(itemId)
        local now = known[itemId]
        if not now then
            now = LazyProf.Profit.PriceNow(itemId)
            known[itemId] = now
        end
        return now.price, now.kind, now
    end
end

local function RowById(state, id)
    for _, row in ipairs(id and state.result and state.result.rows or {}) do
        if row.recipe.id == id then return row end
    end
end

local function InOrder(order, id)
    for _, pick in ipairs(order.picks) do
        if pick.id == id then return true end
    end
    return false
end

-- The crafts the order has left of a recipe; nil for none: finished, or not in it.
local function OrderedNumber(order, id)
    for _, pick in ipairs(order.picks) do
        if pick.id == id and pick.n > 0 then return pick.n end
    end
end

local function Searching(ui) return Trim(ui.search) ~= "" end

-- The chosen recipe's row, unless he has hidden it or Min profit keeps it off the list. One in the order is
-- shown all the same: its max prices are those it was added with (but for one judged for the
-- order alone, which this tab does not list). So is one found by name,
-- and one not learned while the others are still judged: clicked with an old figure in the
-- list, it does not vanish under the mouse.
local function Shown(state, ui, order)
    local row = RowById(state, ui.sel)
    local hidden = state.hidden
    if row and hidden.ids[row.recipe.id] and not hidden.shown then return nil end
    return row and not row.orderOnly and (View().Listed(row, state) or InOrder(order, row.recipe.id) or Searching(ui)
        or state.pending and row.recipe.toLearn) and row or nil
end

local function Choose(ui, id, order)
    ui.sel, ui.ordered = id, OrderedNumber(order, id)
    ui.n = ui.ordered or ui.last
    DropEditing(ui)
    ui.priceError = nil
end

-- The recipes he has not learned among the chosen one and all the makers its plans can use,
-- whatever the ways: [id] = true.
local function ToLearn(window)
    local data = window.profitPanel.data
    local ids = {}
    if not data then return ids end
    local recipes = window.profitState.result.recipes
    local function Note(id) if recipes[id] and recipes[id].toLearn then ids[id] = true end end
    local pick = LazyProf.ProfitOrder:Find(window.profitUiKey, data.id)
    Note(data.id)
    for _, plan in pairs({ now = data.plan, saved = pick and pick.plan }) do
        for id in pairs(LazyProf.ProfitPlan.MakerIds(plan)) do Note(id) end
    end
    return ids
end

-- Whether one of what the panel holds the room for has been learned.
local function Learned(held, recipes)
    for id in pairs(held.toLearn) do
        if not (recipes[id] and recipes[id].toLearn) then return true end
    end
    return false
end

-- Is this the place of a row of the block on what the item disenchants into? (The view names them.)
local function IsOutcome(place) return place ~= nil and place:find("^out/") ~= nil end

-- Put the chosen recipe into the panel: its number, its way or the order changed. Judges
-- nothing. PlacePanel places it and draws its reagents.
local function FillPanel(self, window, order)
    local panel, ui, state = window.profitPanel, window.profitUi, window.profitState
    local row = Shown(state, ui, order)
    if not row then
        panel.data = nil
        return
    end
    local ordered, inOrder = OrderedNumber(order, ui.sel), InOrder(order, ui.sel)
    -- (Being typed: another number than the order's. An emptied box, or the same number
    -- typed again, is none.)
    local typing = panel.stepper:Typing()
    local typed = typing and typing.touched and ui.n ~= ui.ordered
    if ordered ~= ui.ordered and inOrder and not typed then ui.n = ordered or ui.last end
    ui.ordered = ordered

    local data = View().Panel(state, row, ProfitTab.LearnInputs(window, window.profitUiKey, {
        -- (A recipe the order has goes by its ways there alone.)
        n = ui.n, ways = not inOrder and ui.ways[ui.sel] or {}, order = order, priceOf = ProfitTab.PriceReader(),
        found = not View().Listed(row, state),
        houseKey = LazyProf.ProfitPrices:HouseKey(), icon = Icon, recipeOf = View().RecipeReader(state),
        onWay = function(itemId, way) self:OnWay(window, itemId, way) end,
        onPrice = function(itemId, desc) self:OnPrice(window, itemId, desc) end,
    }))
    ui.n = data.n
    local out = data.outcomes
    if out and out.foot then
        out.rows[#out.rows + 1] = { kind = "line", text = out.foot, color = GREY, wrap = true, height = 16 }
    end
    PriceBox.AddError(ui, out and ui.priceError and IsOutcome(ui.priceError.place) and out.rows or data.rows)

    local shownFor = window.profitUiKey .. ":" .. data.id
    local another = panel.shownFor ~= shownFor
    panel.shownFor, panel.data = shownFor, data
    panel.toTop = panel.toTop or another
    if another or panel.held and Learned(panel.held, state.result.recipes) then panel.held = nil end

    panel.icon:SetTexture(data.icon or QUESTION_ICON)
    panel.name:SetText(data.name)
    local color = data.nameColor or WHITE
    panel.name:SetTextColor(color[1], color[2], color[3])
    panel.note:SetText(data.note or "")
    -- (What is being typed is the number of the recipe it was typed for.)
    if another then panel.stepper:Reset(data.n, data.step) else panel.stepper:Set(data.n, data.step) end
    panel.sums:Fill(data.cost)
    if out then panel.outcomeTitles:Set(out.titles) end
    panel.titles:Set(data.titles, data.titlesSorted)
    LazyProf.Widgets.SetButton(panel.button, data.button.text)
    panel.button:SetEnabled(data.button.enabled and true or false)
    panel.hide:SetText(data.hide.text)
end

function ProfitTab:Rows(window, profKey, again)
    self:Build(window)
    local V, head = View(), window.profitHead
    local ui = self:UseProfession(window, profKey)
    local state = LazyProf.Profit:TabState(profKey, { sel = ui.sel })
    local settings = Settings()
    local prefs = { sort = settings.sort, reversed = settings.reversed, mode = settings.mode or "vendor" }
    window.profitState, window.profitPrefs = state, prefs
    window.profitHeadShown = state.kind == "ok"
    if state.pending then LazyProf:ScheduleProfitSlices() end

    local info = LazyProf.Constants.PROFESSIONS[profKey or ""]
    local rows, follows = V.StateRows(state, info and info.name)
    rows = rows or {}
    if not (follows and state.kind == "ok") then
        window.profitPanel.data = nil
        return rows, {}
    end

    head.sell:SetSelected(prefs.mode)
    head.minBox:SetCopper(settings.minLeave or 0)
    LazyProf.Widgets.SetQuietSelected(head.unlearned, settings.unlearned)
    local hidden = V.HiddenButton(state)
    head.hidden:SetShown(hidden ~= nil)
    if hidden then
        head.hiddenTip = hidden.tooltip
        LazyProf.Widgets.SetQuietSelected(head.hidden, hidden.on)
    else
        LazyProf.ProfitHidden:Show(profKey, false)   -- (else the next one he hides would stay in the list)
    end
    local columns, sorted, direction = V.Columns(state.head.mode or prefs.mode, prefs.sort, prefs.reversed)
    if head.find:GetText() ~= (ui.search or "") then head.find:SetText(ui.search) end   -- (another profession's)
    columns[1].text, columns[1].sub = "", nil   -- (the search box stands there)
    head.titles:Set(columns, sorted, direction)
    local natural, floor = head.titles:NaturalWidths(), {}
    for i = 2, #columns do floor[i - 1] = natural[columns[i].key] end
    window.list:SetColumnFloor("entry", floor)

    local order = LazyProf.ProfitOrder:Get(profKey)
    local drawn, firstId = V.List(state, prefs, ProfitTab.LearnInputs(window, profKey, {
        sel = ui.sel, folds = ui.folds, search = ui.search, order = order, icon = Icon,
        onRow = function(id) self:OnRow(window, id) end,
        onFold = function(name) self:OnFold(window, name) end,
        onClearPrices = function(itemIds) self:OnClearPrices(window, itemIds) end,
    }))
    -- While he searches the chosen recipe is one of those found, if any is.
    local astray = Searching(ui) and firstId ~= nil
    for _, row in ipairs(drawn) do if row.recipeId and row.recipeId == ui.sel then astray = false end end
    -- (With no other recipe to choose, one kept off the list is chosen again once it is back.)
    if astray or not Shown(state, ui, order) and (firstId or not RowById(state, ui.sel)) then
        Choose(ui, firstId, order)
        local chosen = RowById(state, ui.sel)
        if chosen and chosen.old and not again then return self:Rows(window, profKey, true) end
        for _, row in ipairs(drawn) do
            if row.recipeId then row.selected = row.recipeId == ui.sel end
        end
    end
    for _, row in ipairs(drawn) do rows[#rows + 1] = row end
    FillPanel(self, window, order)
    return rows, {}
end

-- Placing ------------------------------------------------------------------------------

-- `region` with its left edge at x, centred `centre` below the parent's top; -> its right.
local function PlaceAt(region, parent, x, centre, width)
    region:ClearAllPoints()
    region:SetPoint("LEFT", parent, "TOPLEFT", x, -centre)
    return x + width
end

local function PlaceText(fs, parent, x, centre)
    local width = math.ceil(LazyProf.Widgets.OneLineWidth(fs))
    fs:SetWidth(width)
    return PlaceAt(fs, parent, x, centre, width)
end

-- The titles over the columns the list drew last, else as wide as they need.
local function PlaceTitles(titles, list, kind, left, top, width)
    local drawn, natural = list.columnWidths[kind], titles:NaturalWidths()
    for i = 2, #titles.columns do
        local column = titles.columns[i]
        column.width = drawn and drawn[i - 1] or natural[column.key]
    end
    return titles:Layout(left, top, width - LazyProf.Widgets.RowListMetrics.ENTRY_EDGE)
end

local function PlaceListTitles(window, top)
    local head = window.profitHead
    local height = PlaceTitles(head.titles, window.list, "entry", LIST_LEFT, top,
        window.frame:GetWidth() - LIST_LEFT - LIST_RIGHT)
    local names, box = head.titles.cells[1], head.find.frame
    box:ClearAllPoints()
    box:SetPoint("BOTTOMLEFT", names, "BOTTOMLEFT", FIND_LEFT, FIND_BOTTOM)
    local room = names:GetWidth() - FIND_LEFT - FIND_AIR
    box:SetWidth(math.max(FIND_LEAST, room))
    if room < FIND_LEAST then LazyProf.Widgets.SetColumnLine(head.titles, 2, nil) end   -- (the box stands over it)
    return height
end

local function Commit(self, window)
    return function(itemId, text) return self:CommitPrice(window, itemId, text) end
end

-- Draw one of the panel's two tables `width` wide, its columns no narrower than its titles
-- (nor than `held`); a price being typed in it goes on where it was.
local function RenderTable(self, window, list, titles, layout, rows, width, held)
    local panel, ui = window.profitPanel, window.profitUi
    local edited = (IsOutcome(ui.editingPlace) and panel.outcomes or panel.list) == list
    if edited then PriceBox.Keep(ui, list) end
    local natural, floor = titles:NaturalWidths(), {}
    for i = 2, #titles.columns do
        floor[i - 1] = math.max(natural[titles.columns[i].key], held and held[i - 1] or 0)
    end
    list:SetColumnFloor(layout, floor)
    list:SetWidth(width)
    list:Render(rows, panel.toTop)
    if edited then PriceBox.Restore(ui, list, Commit(self, window)) end
end

-- Draw the block on how to get what he has not learned, at most `most` high; -> the room it
-- takes. Its rows end with a gap (RowList), so none is added under it.
local function LayoutLearn(panel, top, inner, most)
    local block, lines, height = panel.learn, panel.data.learn, 0
    block.frame:SetShown(lines ~= nil)
    if lines then
        local rows = {}
        for i, line in ipairs(lines) do
            rows[i] = { kind = "line", text = line.text, itemId = line.itemId, wrap = true, height = LEARN_LINE,
                card = "learn", cardStyle = "learn" }
        end
        local function Draw(width)
            block.frame:SetWidth(width)
            block:SetWidth(width)
            block:Render(rows, panel.toTop)
            return block.content:GetHeight()
        end
        height = Draw(inner)
        if height > most then   -- (its scroll bar needs room)
            Draw(inner - SCROLL_ROOM)
            height = most
        end
        block.frame:ClearAllPoints()
        block.frame:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -top)
        block:SetHeight(height)
    end
    -- (Never more than fits now, in a window made smaller.)
    if panel.held then height = math.max(height, math.min(panel.held.learn, most)) end
    panel.learnRoom = height
    return height
end

local function PlaceTable(panel, list, top, width, height)
    list.frame:ClearAllPoints()
    list.frame:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -top)
    list.frame:SetWidth(width)
    list:SetHeight(height)
end

-- Lay the panel out with its top `panelTop` under the body's; at most `most` high.
local function LayoutPanel(self, window, panelTop, most)
    local panel = window.profitPanel
    local data = panel.data
    local width = window.frame:GetWidth() - 2 * PANEL_INSET
    local inner = width - 2 * PAD
    local top = PART_GAP

    local centre = top + HEAD_HEIGHT / 2
    PlaceAt(panel.icon, panel, PAD, centre, ICON_SIZE)
    local stepperLeft = width - PAD - panel.stepper:GetWidth()
    PlaceAt(panel.stepper, panel, stepperLeft, centre, 0)
    local craftLeft = stepperLeft - LABEL_GAP - math.ceil(LazyProf.Widgets.OneLineWidth(panel.craftLabel))
    PlaceText(panel.craftLabel, panel, craftLeft, centre)
    local nameLeft = PAD + ICON_SIZE + LABEL_GAP
    PlaceAt(panel.name, panel, nameLeft, centre, 0)
    panel.name:SetWidth(math.max(1, craftLeft - LABEL_GAP - nameLeft))
    panel.hover:ClearAllPoints()
    panel.hover:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -top)
    panel.hover:SetSize(math.max(1, craftLeft - LABEL_GAP - PAD), HEAD_HEIGHT)
    top = top + HEAD_HEIGHT

    -- (Drawn first: how tall it is says what the block above it may take.)
    local out, listWidth, outTitles, outRows = data.outcomes, inner - SCROLL_ROOM, 0, 0
    RenderTable(self, window, panel.outcomes, panel.outcomeTitles, "item", out and out.rows or {}, listWidth)
    panel.outcomeTitles:SetShown(out ~= nil)
    panel.outcomes.frame:SetShown(out ~= nil)
    if out then
        outTitles = PlaceTitles(panel.outcomeTitles, panel.outcomes, "item", PAD, top, listWidth)
        outRows = panel.outcomes.content:GetHeight()
    end

    local sumsHeight = data.mode == "disenchant" and SUMS_HEIGHT_DISENCHANT or SUMS_HEIGHT
    local least = TITLES_HEIGHT + MIN_REAGENTS + BUTTON_ROW + PART_GAP   -- of what stands under the block
    local below = NOTE_HEIGHT + PART_GAP + sumsHeight + PART_GAP + outTitles + outRows + least
    top = top + LayoutLearn(panel, top, inner, math.max(LEARN_LEAST, most - top - below))

    panel.note:SetShown(data.note ~= nil)
    PlaceAt(panel.note, panel, PAD, top + NOTE_HEIGHT / 2, 0)
    panel.note:SetWidth(inner)
    panel.noteHover:SetShown(data.note ~= nil)
    panel.noteHover:ClearAllPoints()
    panel.noteHover:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -top)
    panel.noteHover:SetSize(inner, NOTE_HEIGHT)

    -- (The room of the note and of the tallest sums is always kept: see the header.)
    top = top + NOTE_HEIGHT + PART_GAP
    top = top + math.max(sumsHeight, panel.sums:Layout(PAD, top, inner)) + PART_GAP

    if out then
        PlaceTitles(panel.outcomeTitles, panel.outcomes, "item", PAD, top, listWidth)
        top = top + outTitles
        outRows = math.min(outRows, math.max(MIN_REAGENTS, most - top - least))
        PlaceTable(panel, panel.outcomes, top, listWidth, outRows)
        top = top + outRows
    end

    -- (In a window of another height the reagents scroll as they come.)
    local hold = panel.held and panel.held.most == most and not panel.toTop
    local scroll = panel.list.frame:GetVerticalScroll()
    panel.most = most
    RenderTable(self, window, panel.list, panel.titles, "order", data.rows, listWidth, panel.held and panel.held.widths)
    panel.toTop = nil
    top = top + PlaceTitles(panel.titles, panel.list, "order", PAD, top, listWidth)
    local room = math.max(MIN_REAGENTS, most - top - BUTTON_ROW - PART_GAP)
    local height = math.min(panel.list.content:GetHeight(), room)
    PlaceTable(panel, panel.list, top, listWidth, height)
    if hold then panel.list:HoldScroll(scroll) end
    top = top + height

    panel.button:ClearAllPoints()
    panel.button:SetPoint("RIGHT", panel, "TOPRIGHT", -PAD, -(top + BUTTON_ROW / 2))
    PlaceAt(panel.hide, panel, PAD, top + BUTTON_ROW / 2, 0)
    top = top + BUTTON_ROW + PART_GAP

    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", window.body, "TOPLEFT", PANEL_INSET, -panelTop)
    panel:SetSize(width, top)
    panel:Show()
end

-- The panel under the list, which keeps the height it has.
local function PlacePanel(self, window)
    if not window.profitPanel.data then
        self:HidePanel(window)
        return
    end
    local place = window.profitPlace
    local top = place.listTop + LIST_ROOM + place.height + LIST_BOX_INSET + PANEL_GAP
    LayoutPanel(self, window, top, window.frame:GetHeight() - PANEL_BOTTOM - top)
end

-- The controls, on one line, its middle at `centre`; -> the height of a second one, else 0.
-- What does not fit goes in this order: "per craft", "Sell to", the long word on the button
-- for hidden recipes (only there with one), "profit" of "Min profit", the wide gaps. When that
-- is not enough the two toggles go to a line of their own, and the words come back as far as
-- there is room.
local function PlaceControls(window, centre)
    local head, Widgets = window.profitHead, LazyProf.Widgets
    local function Wide(fs) return math.ceil(Widgets.OneLineWidth(fs)) end
    local hidden = head.hidden:IsShown()
    local gap, minWide, hiddenWidth, second
    local function Words(short)
        head.minLabel:SetText(short and TEXT.minShort or TEXT.minProfit)
        minWide = Wide(head.minLabel)
    end
    local function Spare()
        local spare = window.frame:GetWidth() - 2 * MARGIN - SELL_WIDTH - gap - minWide - BOX_GAP
            - head.minBox:GetWidth()
        if second then return spare end
        return spare - gap - UNLEARNED_WIDTH - (hidden and hiddenWidth + TIGHT_GAP or 0)
    end
    local function Fit()
        gap, hiddenWidth = GROUP_GAP, HIDDEN_WIDTH
        Words(false)
        local sellTo = Wide(head.sellLabel) + LABEL_GAP
        head.sellLabel:SetShown(Spare() >= sellTo)
        head.perCraft:SetShown(Spare() >= sellTo + Wide(head.perCraft) + LABEL_GAP)
        if hidden and not second and Spare() < 0 then hiddenWidth = HIDDEN_WIDTH_SHORT end
        if Spare() < 0 then Words(true) end
        if Spare() < 0 then gap = TIGHT_GAP end
        return Spare() >= 0
    end
    if not Fit() then
        second = true
        Fit()
    end

    local x = MARGIN
    if head.sellLabel:IsShown() then x = PlaceText(head.sellLabel, head, x, centre) + LABEL_GAP end
    x = PlaceAt(head.sell.frame, head, x, centre, SELL_WIDTH) + gap
    x = PlaceText(head.minLabel, head, x, centre) + BOX_GAP
    x = PlaceAt(head.minBox, head, x, centre, head.minBox:GetWidth())
    if head.perCraft:IsShown() then x = PlaceText(head.perCraft, head, x + LABEL_GAP, centre) end
    x = x + gap
    if second then x, centre = MARGIN, centre + CONTROL_LINE end
    x = PlaceAt(head.unlearned, head, x, centre, UNLEARNED_WIDTH)
    if hidden then
        head.hidden:SetText(hiddenWidth == HIDDEN_WIDTH_SHORT and TEXT.hiddenShort or TEXT.hidden)
        head.hidden:SetWidth(hiddenWidth)
        PlaceAt(head.hidden, head, x + TIGHT_GAP, centre, 0)
    end
    return second and CONTROL_LINE or 0
end

function ProfitTab:Layout(window, top, centre)
    local head = window.profitHead
    top = top + PlaceControls(window, centre)
    head:Show()

    local place = window.profitPlace or {}
    window.profitPlace = place
    place.titlesTop, place.listTop = top, top + PlaceListTitles(window, top)
    place.cap = math.max(MIN_LIST, window.frame:GetHeight() - place.listTop - LIST_ROOM - LIST_BOX_INSET - PANEL_GAP
        - (window.profitPrefs.mode == "disenchant" and math.max(STANDARD_PANEL, DISENCHANT_LEAST) or STANDARD_PANEL)
        - PANEL_BOTTOM)
    if place.profKey ~= window.profitUiKey then place.profKey, place.height = window.profitUiKey, nil end
    place.height = math.min(place.height or place.cap, place.cap)
    return place.listTop, place.height
end

function ProfitTab:PlaceUnder(window)
    local place, list = window.profitPlace, window.list
    PlaceListTitles(window, place.titlesTop)
    if not window.profitState.pending then place.height = math.min(list.content:GetHeight(), place.cap) end
    list:SetHeight(place.height)
    PlacePanel(self, window)
end

function ProfitTab:HidePanel(window)
    local panel = window.profitPanel
    if not panel:IsShown() then return end
    local ui = self:Ui(window)
    DropEditing(ui)
    ui.priceError = nil
    panel.list:Render({})        -- (closes a price box)
    panel.outcomes:Render({})
    panel.shownFor = nil         -- (the next recipe's number is set afresh)
    panel:Hide()
end

function ProfitTab:Hide(window)
    if not window.profitHead then return end
    self:HidePanel(window)
    window.profitHead:Hide()
end

-- Rows the panel draws without an icon or a price, and a line without its pattern's name,
-- wait for the item's data; no judgement does, so its arrival is worth a redraw.
function ProfitTab:WaitsFor(window, itemId)
    local panel = window.profitPanel
    local data = panel and panel:IsShown() and panel.data
    if not data then return false end
    if data.itemId == itemId and not data.icon then return true end
    for _, line in ipairs(data.learn or {}) do
        if line.loading and line.itemId == itemId then return true end
    end
    for _, row in ipairs(data.rows) do
        if row.itemId == itemId and (not row.icon or row.cols[PRICE_COL] == "loading") then return true end
    end
    local out = data.outcomes
    if out then
        if out.footItem == itemId and not out.foot then return true end
        for _, row in ipairs(out.rows) do
            if row.itemId == itemId and not row.icon then return true end
        end
    end
    return false
end

-- Clicks -------------------------------------------------------------------------------

local function RedrawPanel(self, window)
    FillPanel(self, window, LazyProf.ProfitOrder:Get(window.profitUiKey))
    PlacePanel(self, window)
end

-- The row just clicked may lie half beyond the list's end: scroll no further than it takes
-- to show it whole.
local function ShowChosen(window)
    local list, height = window.list, window.profitPlace.height
    local top, bottom = 0, nil
    for _, row in ipairs(list.rows) do
        bottom = top + row:GetHeight()
        if row.desc.selected then break end
        top, bottom = bottom, nil
    end
    if not bottom then return end
    local frame = list.frame
    local range = math.max(0, list.content:GetHeight() - height)
    local now = frame:GetVerticalScroll()
    local scroll = math.max(math.min(now, range, top), bottom - height)
    if scroll == now then return end
    -- The bar takes no value beyond its range.
    if frame.ScrollBar then frame.ScrollBar:SetMinMaxValues(0, math.max(range, scroll)) end
    frame:SetVerticalScroll(scroll)
end

local function DropPriceError(window) return PriceBox.DropError(ProfitTab:Ui(window)) end

function ProfitTab:OnMode(window, mode)
    DropPriceError(window)
    Settings().mode = mode
    Redraw(window)
end

function ProfitTab:OnUnlearned(window)
    local ui, settings, state = self:Ui(window), Settings(), window.profitState
    DropEditing(ui)
    DropPriceError(window)
    settings.unlearned = not settings.unlearned
    local row = not settings.unlearned and state and RowById(state, ui.sel)
    if row and row.recipe.toLearn then ui.sel = nil end
    Redraw(window)
end

-- The recipe that takes the place of `id` when its row goes: the next one drawn, else the one
-- before; nil when the list has no other or does not draw it.
local function Beside(window, id)
    local before, found
    for _, row in ipairs(window.list.rows) do
        local other = row.desc.recipeId
        if found and other then return other end
        if other == id then found = true elseif other then before = other end
    end
    return found and before or nil
end

function ProfitTab:OnHide(window)
    local ui, profKey, Hidden = self:Ui(window), window.profitUiKey, LazyProf.ProfitHidden
    local data = window.profitPanel.data
    if not data then return end
    DropPriceError(window)
    local hide = not data.hide.hidden
    Hidden:Set(profKey, data.id, hide)
    if hide and not Hidden:Shown(profKey) then
        Choose(ui, Beside(window, data.id), LazyProf.ProfitOrder:Get(profKey))
    end
    Redraw(window)
    ShowChosen(window)
end

function ProfitTab:OnShowHidden(window)
    local profKey, Hidden = window.profitUiKey, LazyProf.ProfitHidden
    DropEditing(self:Ui(window))
    DropPriceError(window)
    Hidden:Show(profKey, not Hidden:Shown(profKey))
    Redraw(window)
end

-- Judging takes 45 to 85 ms in game, too long to do between two keys.
local TYPING_REST = 0.3   -- seconds

-- Draw what was typed into Min profit, if that is still to be done.
local function ShowMinLeave(window)
    if not window.minTyped then return end
    window.minTyped = nil
    Redraw(window)
end

function ProfitTab:OnMinLeave(window, copper)
    DropPriceError(window)
    Settings().minLeave = copper
    local typed = {}
    window.minTyped = typed
    C_Timer.After(TYPING_REST, function()
        if window.minTyped == typed then ShowMinLeave(window) end
    end)
end

function ProfitTab:OnSort(window, key)
    DropPriceError(window)
    local settings = Settings()
    local mode = settings.mode or "vendor"
    local _, shown, direction = LazyProf.ProfitView.Columns(mode, settings.sort, settings.reversed)
    local _, _, starts = LazyProf.ProfitView.Columns(mode, key)
    settings.reversed = key == shown and direction == starts or nil   -- the same title again: the other way round
    settings.sort = key
    Redraw(window)
end

function ProfitTab:OnRow(window, id)
    local ui = self:Ui(window)
    if ui.sel == id then
        if DropPriceError(window) then RedrawPanel(self, window) end
        return
    end
    Choose(ui, id, LazyProf.ProfitOrder:Get(window.profitUiKey))
    Redraw(window)
    ShowChosen(window)
end

-- Typed into the search box, or cleared.
function ProfitTab:OnFind(window, text)
    DropPriceError(window)
    self:Ui(window).search = text
    Redraw(window)
    window.list.frame:SetVerticalScroll(0)
end

function ProfitTab:OnFold(window, name)
    local ui = self:Ui(window)
    DropPriceError(window)
    for _, row in ipairs(window.list.rows) do
        if row.desc.fold == name then ui.folds[name] = row.desc.toggle ~= "open" end
    end
    Redraw(window)
end

-- The prices of his own that count here (head.yours), forgotten.
function ProfitTab:OnClearPrices(window, itemIds)
    DropPriceError(window)
    for _, itemId in ipairs(itemIds or {}) do LazyProf.ProfitPrices:SetYours(itemId, nil) end
    Redraw(window)
end

function ProfitTab:OnCount(window, n)
    local ui = self:Ui(window)
    ui.n, ui.last = n, n
    DropPriceError(window)
    RedrawPanel(self, window)
end

function ProfitTab:OnWay(window, itemId, way)
    local ui, O, profKey = self:Ui(window), LazyProf.ProfitOrder, window.profitUiKey
    local panel = window.profitPanel
    DropPriceError(window)
    panel.held = { widths = panel.list.columnWidths.order, most = panel.most,
        learn = panel.learnRoom or 0, toLearn = ToLearn(window) }
    if O:Find(profKey, ui.sel) then
        O:SetWay(profKey, ui.sel, itemId, way)
        ui.ways[ui.sel] = nil     -- the choice made last holds
        window:OrderChanged()
    else
        ui.ways[ui.sel] = ui.ways[ui.sel] or {}
        ui.ways[ui.sel][itemId] = way
    end
    RedrawPanel(self, window)
end

function ProfitTab:OnButton(window)
    local panel = window.profitPanel
    local clicked = panel.data and panel.data.id
    ShowMinLeave(window)   -- never max prices of the amount before
    local ui, profKey = self:Ui(window), window.profitUiKey
    local data, O = panel.data, LazyProf.ProfitOrder
    -- (The amount just typed may have put another recipe in its place: not the one clicked.)
    if not (data and data.id == clicked and data.button.enabled) then return end
    local action, done = data.button.action, false
    local hadError = DropPriceError(window)
    if action == "add" then
        done = O:Add(profKey, { id = data.id, name = data.name, n = data.n, mode = data.mode, plan = data.plan },
            data.ways)
        if done then
            window.shoppingView = "order"
            ui.ways[data.id] = nil   -- (the order's now)
        end
    elseif action == "count" then
        done = O:SetCount(profKey, data.id, data.n)
    elseif action == "update" then
        done = O:Update(profKey, data.id, data.plan, data.mode)
    end
    if not done then
        if hadError then RedrawPanel(self, window) end
        return
    end
    panel.stepper:Reset(data.n, data.step)   -- a number half typed was not the one taken
    Redraw(window)
    window:OrderChanged()
end

-- A Price cell: a box over it holding the price shown there. desc: the row clicked, when
-- the item has several.
function ProfitTab:OnPrice(window, itemId, desc)
    local panel = window.profitPanel
    PriceBox.Open(self:Ui(window), desc and IsOutcome(desc.place) and panel.outcomes or panel.list, itemId, desc,
        Commit(self, window), function() RedrawPanel(self, window) end)
end

function ProfitTab:CommitPrice(window, itemId, text)
    local kept = PriceBox.Take(self:Ui(window), itemId, text)
    Redraw(window)
    return kept
end
