-- Modules/UI/HistoryTab.lua
-- The History tab of the LazyProf window (WoW Forever): what was crafted and put up for
-- sale, in three framed blocks on the window's stone. All sales: a heading band and the three
-- sum boxes. Items: a band with the search box, the column titles and the window's list. The
-- chosen item, with a gold edge: its name in the band, its counts as cells, the marks and the
-- figures (Earned first; they scroll together when the room is short), then the tabs
-- standing on the frame of the table they choose. Thin: every figure and every word comes
-- from the history view (Modules/History/View.lua) over the ledger
-- (Modules/History/Ledger.lua); this file keeps the ledger, places frames, colours what is
-- said beside a figure (Soft) and passes clicks on.
--
--   HistoryTab:Build(window)           the frames, once, inside the window's body, hidden
--   HistoryTab:Rows(window) -> rows, {}   brings the ledger up to date, fills the head and
--                                      the panel, returns the list's rows (no list title)
--   HistoryTab:Layout(window, top, centre) -> listTop, height   before the list is
--                                      drawn: the first block with its words `centre` below
--                                      the body's top (the window hides its status line
--                                      there), or from `top` on when something stands between
--                                      (the profession's row of a planning view); the items'
--                                      block under it. The window puts its list LIST_ROOM
--                                      under listTop. Without figures there is one block down
--                                      to the foot with the list in it
--   HistoryTab:PlaceUnder(window)      after the list is drawn: as tall as its rows, its
--                                      titles over its columns, the block round it, the
--                                      chosen item's block from there to the foot
--   HistoryTab:Hide(window)            another tab is shown: the window's list gets its dark
--                                      box and the room under its last row back
--   HistoryTab:WaitsFor(window, itemId)   is it drawn without its name or its icon?
--   HistoryTab:Continue(window, ms) -> done   go on with a ledger in work
--   HistoryTab:OnSort / OnRow / OnFind / OnView   the clicks
--
-- Heights: the list is as tall as its rows, at most what leaves the item's block
--   STANDARD_PANEL, but MIN_ROWS rows. The table has at least MIN_TABLE for its rows: the
--   information over it scrolls before that, down to MIN_FACTS. Where that does not fit
--   either the list goes down to LEAST_ROWS. What the item's block has over is the table's.
--
-- window.historyHead = { sales, items (the blocks), title, house, itemsTitle, sums, titles, find,
--   foot, figures }; window.historyPanel = the item's block { icon, name, facts, switch,
--   tableBox, titles, list, data }.
-- window.historyUi = { sel, view, search }: the chosen item, the table shown, the search. The
--   session's, never saved. Only the sort is a setting (profile.history).
-- window.historyLedger = { ledger, stamp, house; run, closed, next, runStamp, runHouse }: worked
--   out when the tab is drawn and kept until the store's stamp (History:Stamp) moves or a
--   listing runs out (ledger.turns). Nothing is worked out while the tab or the window is
--   hidden: a redraw then has what there was. A long history does not fit one frame: what is
--   not done in the first PROFIT_SLICE_MS goes on in slices (LazyProf:ScheduleHistorySlices),
--   and until then the old ledger stands, or a line that says so.
local ADDON_NAME, LazyProf = ...

LazyProf.HistoryTab = {}
local HistoryTab = LazyProf.HistoryTab

local TEXT = {
    title = "Crafted and put up for sale",
    items = "Items",
    houseOf = "%s, all your characters",
    find = "Find an item",
    reading = "Reading your history ...",
    noHouse = "The game does not say which auction house is yours here.",
}

-- Sizes: first guesses until seen in game.
local SIDE, GAP = 6, 8                   -- the stone beside the blocks, and between two
local BAND_SALES, BAND_ITEMS, BAND_ITEM = 20, 24, 26
local BAND_COLOR, BAND_GOLD = { 0.15, 0.12, 0.075 }, { 0.23, 0.17, 0.067 }
local INSIDE = 2                         -- under a band, and round what is in a block
local MARGIN = 12                        -- the texts of the bands and the foot
local SUMS_EDGE = 4                      -- from the sums to their block's edge
local BETWEEN = 14                       -- `top` further than this under `centre`: something is there
local FIND_WIDTH, FIND_RIGHT = 190, 5
local LABEL_GAP = 8
local LIST_LEFT, LIST_RIGHT = 10, 34
local LIST_ROOM = 8                      -- the window puts its list this far under what Layout returns
local ROW = 22
local MIN_ROWS, LEAST_ROWS = 5, 3        -- of the list
local ICON_SIZE, ICON_LEFT = 20, 6
local SCROLL_ROOM = 24
local LABEL = 84                         -- the figures' label column
local LINE_EDGE = 4                      -- a row's text from the row's edges
local FACT, FACT_STRONG, FACT_SUB, MARKS = 16, 20, 13, 16
local FACT_PAD = 2
local MIN_FACTS = 54
local TAB_LEFT, TAB_OVER = 8, 3          -- the tabs from the table's left, and over its edge
local TAB_BUTTON = 32                    -- the tabs take clicks this far up from their foot
local TABLE_SIDE, TABLE_PAD, TABLE_TITLES = 6, 3, 20
local MIN_TABLE = 4 * ROW + 2
local STANDARD_PANEL = 384               -- what the list leaves the item's block, when it can
local FOOT_BOTTOM, FOOT_LINE, FOOT_GAP = 8, 12, 4
local GRIP = 20                          -- the resize grip in the corner
local STRIPE = { 1, 1, 1, 0.035 }
local GOLD, WHITE = { 1, 0.82, 0 }, { 1, 1, 1 }
local UNKNOWN = "not known"

local function View() return LazyProf.HistoryView end
local function Settings() return LazyProf.db.profile.history end

local function Ui(window)
    if not window.historyUi then window.historyUi = { sel = nil, view = "listings", search = "" } end
    return window.historyUi
end

-- The ledger -----------------------------------------------------------------------------

local function Clock()
    local clock = _G.debugprofilestop
    return clock and clock() or nil
end

-- What the ledger needs beside the records.
local function Options(records, house)
    local C, History = LazyProf.Constants, LazyProf.History
    local since, oldest = {}, nil
    for _, record in ipairs(records) do
        local char = record.char
        if char ~= nil and since[char] == nil then since[char] = History:Since(char) or false end
    end
    for char, moment in pairs(since) do
        if not moment then since[char] = nil end
    end
    -- (Only a full store has lost records, or one that was: those before its oldest.)
    if records[1] and History:Lost() then oldest = LazyProf.HistoryReport.Time(records[1].time) end
    return { house = house, now = LazyProf.Client:Now(), since = since, oldest = oldest,
        mailLife = C.HISTORY_MAIL_LIFE, moneyDelay = C.HISTORY_MONEY_DELAY,
        slack = C.HISTORY_RETURN_SLACK, steps = C.HISTORY_JOINT_STEPS }
end

-- One step: an item's ties, and when all have theirs, an item's figures (the ledger keeps
-- them, so a redraw works out none). An item is not cut in two. -> are all done?
local function Step(held)
    local L = LazyProf.HistoryLedger
    if not held.closed then
        if L.Step(held.run) then held.closed, held.next = L.Close(held.run), 1 end
        return held.closed ~= nil and #held.closed.ids == 0
    end
    local id = held.closed.ids[held.next]
    L.Figures(held.closed.items[id], held.closed)
    held.next = held.next + 1
    return held.next > #held.closed.ids
end

-- Without the client's clock: all of it.
function HistoryTab:Continue(window, ms)
    local held = window.historyLedger
    if not (held and held.run) then return true end
    local clock, done = Clock(), false
    repeat
        done = Step(held)
        local now = Clock()
    until done or (clock and now and now - clock >= ms)
    if clock then held.ms, held.slices = (held.ms or 0) + Clock() - clock, (held.slices or 0) + 1 end
    if not done then return false end
    held.ledger, held.stamp, held.house = held.closed, held.runStamp, held.runHouse
    held.run, held.closed = nil, nil
    if clock and LazyProf:IsDebugEnabled("ui") then
        LazyProf:Debug("ui", string.format("history tab: %d items of %d records, opened in %.1f ms, then %.1f ms in %d slices",
            #held.ledger.ids, held.ledger.records, held.openMs or 0, held.ms or 0, held.slices))
    end
    return true
end

-- -> ledger | nil, house | nil
local function LedgerNow(self, window)
    local house = LazyProf.Client:AuctionHouseKey(false)
    if not house then return nil, nil end
    local held = window.historyLedger
    if not held then
        held = {}
        window.historyLedger = held
    end
    local old = held.house == house and held.ledger or nil
    -- (Drawn before it is shown, closed by the player, in combat: the redraw at its show does it.)
    if not window.frame:IsShown() then return old, house end
    local stamp, turns = LazyProf.History:Stamp(), old and old.turns
    if old and held.stamp == stamp and not (turns and LazyProf.Client:Now() >= turns) then
        held.run, held.closed = nil, nil   -- (one begun for another house)
        return old, house
    end
    if not (held.run and held.runStamp == stamp and held.runHouse == house) then
        local clock = Clock()
        local records = LazyProf.History:Records()
        held.run, held.closed = LazyProf.HistoryLedger.Open(records, Options(records, house)), nil
        held.runStamp, held.runHouse, held.ms, held.slices = stamp, house, 0, 0
        held.openMs = clock and Clock() - clock or nil
        if self:Continue(window, LazyProf.Constants.PROFIT_SLICE_MS) then return held.ledger, house end
    end
    LazyProf:ScheduleHistorySlices()
    return old, house
end

-- Frames ---------------------------------------------------------------------------------

local function Text(parent, font, text)
    local fs = parent:CreateFontString(nil, "OVERLAY", LazyProf.Widgets.Fonts[font])
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    fs:SetText(text or "")
    return fs
end

-- What is said beside a figure: a part in brackets is sand, the words "not known" are grey
-- wherever they stand. (Written one after the other, never one colour inside another.)
local function Soft(text)
    if not text then return text end
    local function Code(color)
        return string.format("|cff%02x%02x%02x", math.floor(color[1] * 255 + 0.5), math.floor(color[2] * 255 + 0.5),
            math.floor(color[3] * 255 + 0.5))
    end
    local sand, grey = Code(View().SAND), Code(View().DIM) .. UNKNOWN .. "|r"
    text = text:gsub("%b()", function(part) return sand .. part:gsub(UNKNOWN, "|r\1" .. sand) .. "|r" end)
    return (text:gsub(UNKNOWN, grey):gsub("\1", grey))
end

local function Tint(region, color) region:SetTextColor(color[1], color[2], color[3]) end

local function BuildHead(self, window)
    local Widgets, SAND = LazyProf.Widgets, View().SAND
    local head = CreateFrame("Frame", nil, window.body)
    head:SetPoint("TOPLEFT", window.body, "TOPLEFT", 0, 0)
    head:SetPoint("TOPRIGHT", window.body, "TOPRIGHT", 0, 0)
    head:SetHeight(1)
    head:Hide()
    head.sales = Widgets.CreateBlock(head)
    head.sales:SetBand(BAND_SALES, BAND_COLOR)
    head.title = Text(head, "title", TEXT.title)
    head.house = Text(head, "body")
    head.house:SetJustifyH("RIGHT")
    Tint(head.house, SAND)
    head.foot = Text(head, "body")
    head.foot:SetWordWrap(true)
    Tint(head.foot, SAND)
    -- (Its parts are shown and hidden together: the boxes, the items' block, titles, search.)
    head.figures = CreateFrame("Frame", nil, head)
    head.figures:SetAllPoints(head)
    head.sums = Widgets.CreateSumBoxes(head.figures)
    head.sums:SetLook({ box = "sum", strong = "sumGold", caption = GOLD, note = SAND, noteAmount = WHITE, padY = 4,
        footX = MARGIN - SIDE - SUMS_EDGE })
    head.sums:SetTooltipAnchor(window.frame)
    head.items = Widgets.CreateBlock(head.figures)
    head.items:SetBand(BAND_ITEMS, BAND_COLOR)
    head.itemsTitle = Text(head.figures, "title", TEXT.items)
    head.titles = Widgets.CreateColumnTitles(head.figures, function(key) self:OnSort(window, key) end)
    head.titles:SetInset(MARGIN - LIST_LEFT)
    head.find = Widgets.CreateSearchBox(head.figures, "LazyProfHistoryFind", TEXT.find,
        function(text) self:OnFind(window, text) end)
    head.find.frame:SetWidth(FIND_WIDTH)
    return head
end

-- The blocks under the window's list, the tabs that are not chosen under the edge of the
-- table's frame and the chosen one over it. (Again at every layout: the window's own level
-- moves with the frame it is docked to.)
local function SetLevels(window)
    local head, panel = window.historyHead, window.historyPanel
    local under, level = window.listBox:GetFrameLevel() or 0, panel:GetFrameLevel() or 1
    head.sales:SetFrameLevel(under)
    head.items:SetFrameLevel(under)
    panel.tableBox:SetFrameLevel(level + 3)
    panel.switch:SetLevels(level + 2, level + 4)
end

local function BuildPanel(self, window)
    local Widgets = LazyProf.Widgets
    local panel = Widgets.CreateBlock(window.body, "blockGold")
    panel:SetBand(BAND_ITEM, BAND_GOLD)
    panel:Hide()
    panel.icon = panel:CreateTexture(nil, "ARTWORK")
    panel.icon:SetSize(ICON_SIZE, ICON_SIZE)
    panel.name = Text(panel, "title")
    panel.hover = CreateFrame("Frame", nil, panel)
    panel.hover:EnableMouse(true)
    panel.hover:SetScript("OnEnter", function(owner)
        if not panel.data then return end
        GameTooltip:SetOwner(owner, "ANCHOR_NONE")
        GameTooltip:SetPoint("TOP", owner, "TOP", 0, 0)
        GameTooltip:SetPoint("LEFT", window.frame, "RIGHT", 2, 0)
        GameTooltip:SetItemByID(panel.data.itemId)
        GameTooltip:AddLine("Shift-click to link", 0.5, 0.5, 0.5, true)
        GameTooltip:Show()
    end)
    panel.hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    panel.hover:SetScript("OnMouseUp", function(_, mouseButton)
        if mouseButton == "LeftButton" and panel.data and IsShiftKeyDown() then Widgets.LinkItem(panel.data.itemId) end
    end)
    panel.facts = Widgets.CreateRowList(panel, "LazyProfHistoryFacts")
    panel.facts:SetTooltipAnchor(window.frame)
    panel.facts:SetBottomRoom(0)
    panel.measure = Text(panel, "body")
    panel.measure:Hide()
    local options = {}
    for i, view in ipairs(View().Views) do options[i] = { text = view.text, value = view.key } end
    panel.switch = Widgets.CreateTopTabs(panel, options, function(key) self:OnView(window, key) end)
    -- (Its level before its children are made: they start from it.)
    panel.tableBox = Widgets.CreateBox(panel, "table")
    panel.tableBox:SetFrameLevel((panel:GetFrameLevel() or 1) + 3)
    panel.titles = Widgets.CreateColumnTitles(panel.tableBox, function() end)
    panel.titles:SetInset(LINE_EDGE)
    panel.list = Widgets.CreateRowList(panel.tableBox, "LazyProfHistoryTable")
    panel.list:SetTooltipAnchor(window.frame)
    panel.list:SetBottomRoom(0)
    return panel
end

function HistoryTab:Build(window)
    if window.historyHead then return end
    window.historyHead = BuildHead(self, window)
    window.historyPanel = BuildPanel(self, window)
end

-- Filling --------------------------------------------------------------------------------

-- What the view asks of the items and of the clicks. An item drawn without its name or its
-- icon is noted: its data's arrival is worth a redraw.
local function Reader(self, window)
    local ui = Ui(window)
    local function Info(id, wanted)
        local name, _, icon = LazyProf.Utils.GetItemInfo(id)
        local value = wanted == "icon" and icon or wanted == "name" and name or nil
        if not value then window.historyWaits[id] = true end
        return value
    end
    return { sel = ui.sel, view = ui.view, search = ui.search,
        nameOf = function(id) return Info(id, "name") end,
        icon = function(id) return Info(id, "icon") end,
        onRow = function(id) self:OnRow(window, id) end }
end

-- What he has now of an item, without what is at auction (his and his other characters').
local function HaveNow(itemId)
    local stock, sources, meta = LazyProf.Inventory:ScanAll()
    local n, from = stock and stock[itemId] or 0, sources and sources[itemId]
    if from then
        n = n - (from.auctions or 0)
        for _, alt in pairs(from.alts or {}) do n = n - (type(alt) == "table" and alt.auctions or 0) end
    end
    return { n = math.max(0, n), bagsOnly = meta and meta.bagsOnly or nil }
end

local function OneLine(panel, text, font)
    panel.measure:SetFontObject(LazyProf.Widgets.Font(font))
    panel.measure:SetText(LazyProf.Widgets.Coins(text))
    return math.ceil(LazyProf.Widgets.OneLineWidth(panel.measure))
end

-- The counts, the marks under them, then the figures in rows `width` wide. Earned stands
-- first and large with a thin line after it; what belongs beside its amount goes under it
-- when both do not fit on the line.
local function FactRows(panel, width)
    local data, HV = panel.data, View()
    local rows = { { kind = "cells", cells = data.cells } }
    local function Add(row) rows[#rows + 1] = row end
    if data.marks then
        Add({ kind = "line", height = MARKS, text = data.marks, color = HV.ORANGE, wrap = true, pad = FACT_PAD })
    end
    for _, fact in ipairs(data.facts) do
        local function Under(text)
            Add({ kind = "line", sub = true, height = FACT_SUB, indent = LABEL, text = Soft(text), color = HV.SAND,
                tooltip = fact.tooltip, wrap = true, pad = FACT_PAD })
        end
        local row = { kind = "line", height = FACT, lead = fact.label, leadWidth = LABEL, tooltip = fact.tooltip }
        Add(row)
        if fact.strong and fact.text ~= UNKNOWN then
            row.height, row.text, row.color, row.font = FACT_STRONG, fact.text, fact.color, LazyProf.Widgets.Fonts.total
            local after = fact.more and "  " .. fact.more
            if after and OneLine(panel, fact.text, "total") + OneLine(panel, after, "body")
                    <= width - LABEL - 2 * LINE_EDGE then
                row.after, row.afterFont, row.afterColor = after, LazyProf.Widgets.Fonts.body, HV.SAND
            elseif after then
                Under(fact.more)
            end
        else
            if fact.strong then row.height = FACT_STRONG end
            row.text, row.color, row.wrap, row.pad = Soft(fact.text), fact.color, true, FACT_PAD
        end
        if fact.sub then Under(fact.sub) end
        if fact.strong then Add({ kind = "sep" }) end
    end
    return rows
end

-- The view's rows, every second one a little lighter with the lines that belong to it, and
-- the line under the table.
local function TableRows(data)
    local rows, count = {}, 0
    for i, row in ipairs(data.rows) do
        if row.kind == "cols" then count = count + 1 end
        if count > 0 and count % 2 == 0 then row.bg, row.bgWide = STRIPE, true end
        rows[i] = row
    end
    if data.foot then rows[#rows + 1] = { kind = "line", text = data.foot, color = View().SAND, wrap = true } end
    return rows
end

local function FillPanel(self, window)
    local panel, ui = window.historyPanel, Ui(window)
    local held = window.historyLedger
    local reader = Reader(self, window)
    local data = held and held.ledger and ui.sel and View().Panel(held.ledger, ui.sel, reader, HaveNow(ui.sel)) or nil
    panel.data = data
    if not data then return end
    panel.icon:SetTexture(reader.icon(data.itemId) or 134400)   -- (the question mark)
    panel.name:SetText(data.name)
    panel.switch:SetSelected(data.view)
    panel.tableRows = TableRows(data)
    -- (Another table starts at its top; the information goes there only for another item.)
    local shown = data.itemId .. data.view
    panel.toTop = panel.toTop or panel.shownFor ~= shown
    panel.factsToTop = panel.factsToTop or panel.factsFor ~= data.itemId
    panel.shownFor, panel.factsFor = shown, data.itemId
end

function HistoryTab:Rows(window)
    self:Build(window)
    window.historyWaits = {}
    local HV, head, ui = View(), window.historyHead, Ui(window)
    local ledger, house = LedgerNow(self, window)
    head.house:SetText(house and string.format(TEXT.houseOf, house) or "")
    window.historyFigures = false
    window.historyPanel.data = nil
    head.foot:SetText(ledger and ledger.records > 0 and HV.Foot(ledger, LazyProf.History.MOST_RECORDS, LazyProf.History:Lost()) or "")
    if not ledger then
        return { { kind = "line", text = house and TEXT.reading or TEXT.noHouse, color = HV.SAND, wrap = true } }, {}
    end
    local settings = Settings()
    local reader = Reader(self, window)
    local rows, first = HV.List(ledger, settings, reader)
    if #ledger.ids == 0 then return rows, {} end

    window.historyFigures = true
    local chosen
    for _, row in ipairs(rows) do chosen = chosen or row.selected and row.itemId end
    -- (A search that finds nothing keeps the choice for when it is cleared.)
    if not chosen and first then
        ui.sel, rows[1].selected = first, true
    end
    for _, row in ipairs(rows) do row.selectedStyle = "gold" end
    local cost = HV.Boxes(LazyProf.HistoryLedger.Totals(ledger))
    for _, foot in ipairs(cost.footnotes) do foot.text = Soft(foot.text) end
    head.sums:Fill(cost)
    local columns, sort, direction = HV.Columns(settings.sort, settings.reversed)
    head.titles:Set(columns, sort, direction)
    if head.find:GetText() ~= ui.search then head.find:SetText(ui.search) end
    local natural, floor = head.titles:NaturalWidths(), {}
    for i = 2, #columns do floor[i - 1] = natural[columns[i].key] end
    window.list:SetColumnFloor("entry", floor)
    if first then FillPanel(self, window) end
    return rows, {}
end

-- Placing --------------------------------------------------------------------------------

local function PlaceAt(region, parent, x, centre)
    region:ClearAllPoints()
    region:SetPoint("LEFT", parent, "TOPLEFT", x, -centre)
end

-- The titles over the columns the list drew last, else as wide as they need.
local function PlaceTitles(titles, list, kind, left, top, width)
    local drawn, natural = kind and list.columnWidths[kind], titles:NaturalWidths()
    for i = 2, #titles.columns do
        local column = titles.columns[i]
        column.width = drawn and drawn[i - 1] or natural[column.key]
    end
    return titles:Layout(left, top, width - LazyProf.Widgets.RowListMetrics.ENTRY_EDGE)
end

local function PlaceListTitles(window, top)
    return PlaceTitles(window.historyHead.titles, window.list, "entry", LIST_LEFT, top,
        window.frame:GetWidth() - LIST_LEFT - LIST_RIGHT)
end

-- A block over the whole width of the window, from `top` to `bottom` below the body's top.
local function PlaceBlock(window, block, top, bottom)
    block:ClearAllPoints()
    block:SetPoint("TOPLEFT", window.body, "TOPLEFT", SIDE, -top)
    block:SetSize(window.frame:GetWidth() - 2 * SIDE, bottom - top)
end

local function PlaceList(parent, list, left, top, height)
    list.frame:ClearAllPoints()
    list.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", left, -top)
    list.frame:SetWidth(list.width)
    list:SetHeight(height)
end

-- The middle of a band (its ground starts inside the block's edge).
local function BandCentre(height) return height / 2 + 1 end

-- The room of the tabs over the table's frame: their art, and all that takes their clicks.
local function TabRoom(panel) return math.max(panel.switch.height, TAB_BUTTON - TAB_OVER) end

-- What the item's block takes beside its information and the rows of its table.
local function PanelRest(panel)
    return BAND_ITEM + 2 * INSIDE + TabRoom(panel) + 2 * TABLE_PAD + TABLE_TITLES + TABLE_SIDE
end

-- The item's block, from `top` to `bottom`.
local function LayoutPanel(window, top, bottom)
    local panel = window.historyPanel
    local width, height = window.frame:GetWidth() - 2 * SIDE, bottom - top
    PlaceBlock(window, panel, top, bottom)

    local centre, nameLeft = BandCentre(BAND_ITEM), ICON_LEFT + ICON_SIZE + LABEL_GAP
    PlaceAt(panel.icon, panel, ICON_LEFT, centre)
    PlaceAt(panel.name, panel, nameLeft, centre)
    panel.name:SetWidth(math.max(1, width - ICON_LEFT - nameLeft))
    panel.hover:ClearAllPoints()
    panel.hover:SetPoint("TOPLEFT", panel, "TOPLEFT", ICON_LEFT, 0)
    panel.hover:SetSize(width - 2 * ICON_LEFT, BAND_ITEM)

    -- The information, as high as its rows while the table keeps its least.
    local facts = panel.facts
    facts:SetWidth(width - INSIDE - SCROLL_ROOM)
    facts:Render(FactRows(panel, facts.width), panel.factsToTop)
    local y = BAND_ITEM + INSIDE
    local room = math.min(facts.content:GetHeight(), math.max(MIN_FACTS, height - PanelRest(panel) - MIN_TABLE))
    PlaceList(panel, facts, INSIDE, y, room)
    y = y + room + INSIDE + TabRoom(panel)

    -- The table's frame from here to the block's end, the tabs on its top edge.
    local box = panel.tableBox
    local boxHeight = height - y - TABLE_SIDE
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", panel, "TOPLEFT", TABLE_SIDE, -y)
    box:SetSize(width - 2 * TABLE_SIDE, boxHeight)
    panel.switch.frame:ClearAllPoints()
    panel.switch.frame:SetPoint("BOTTOMLEFT", panel, "TOPLEFT", TABLE_SIDE + TAB_LEFT, -(y + TAB_OVER))

    local list, titles = panel.list, panel.titles
    local kind
    for _, row in ipairs(panel.tableRows) do kind = kind or row.layout end
    titles:SetShown(kind ~= nil)
    titles:Set(panel.data.titles)
    if kind then
        local natural, floor = titles:NaturalWidths(), {}
        for i = 2, #titles.columns do floor[i - 1] = natural[titles.columns[i].key] end
        list:SetColumnFloor(kind, floor)
    end
    list:SetWidth(width - 2 * TABLE_SIDE - TABLE_PAD - SCROLL_ROOM)
    list:Render(panel.tableRows, panel.toTop)
    panel.toTop, panel.factsToTop = nil, nil
    local listTop = TABLE_PAD
    if kind then listTop = listTop + PlaceTitles(titles, list, kind, TABLE_PAD, TABLE_PAD, list.width) end
    PlaceList(box, list, TABLE_PAD, listTop, math.max(ROW, boxHeight - listTop - TABLE_PAD))
    panel:Show()
end

-- The item's block under the list, which keeps the height it has.
local function PlacePanel(window)
    if not window.historyPanel.data then
        window.historyPanel:Hide()
        return
    end
    local place = window.historyPlace
    LayoutPanel(window, place.itemsBottom + GAP, window.frame:GetHeight() - place.bottom)
end

-- The items' block round the list's height of now.
local function PlaceItems(window)
    local place = window.historyPlace
    place.itemsBottom = place.listTop + LIST_ROOM + place.height + INSIDE
    PlaceBlock(window, window.historyHead.items, place.itemsTop, place.itemsBottom)
end

function HistoryTab:Layout(window, top, centre)
    local head = window.historyHead
    local width = window.frame:GetWidth()
    window.listBox:Hide()
    window.list:SetBottomRoom(INSIDE)
    SetLevels(window)

    local salesTop = centre - BAND_SALES / 2
    if top - centre > BETWEEN then salesTop, centre = top, top + BAND_SALES / 2 end
    PlaceAt(head.title, head, MARGIN, centre)
    head.title:SetWidth(math.ceil(LazyProf.Widgets.OneLineWidth(head.title)))
    head.house:ClearAllPoints()
    head.house:SetPoint("RIGHT", head, "TOPRIGHT", -MARGIN, -centre)
    head.house:SetWidth(math.max(1, width - 2 * MARGIN - head.title:GetWidth() - LABEL_GAP))
    -- The foot, at the window's bottom left of the resize grip.
    head.foot:ClearAllPoints()
    head.foot:SetPoint("BOTTOMLEFT", window.body, "BOTTOMLEFT", MARGIN, FOOT_BOTTOM)
    head.foot:SetWidth(width - 2 * MARGIN - GRIP)
    head:Show()
    head.figures:SetShown(window.historyFigures and true or false)

    local place = window.historyPlace or {}
    window.historyPlace = place
    local foot = (head.foot:GetText() or "") ~= "" and head.foot:GetStringHeight() or 0
    place.bottom = FOOT_BOTTOM + math.max(FOOT_LINE, foot) + FOOT_GAP
    local bottom = window.frame:GetHeight() - place.bottom
    local y = salesTop + BAND_SALES + INSIDE
    if not window.historyFigures then
        window.historyPanel:Hide()
        PlaceBlock(window, head.sales, salesTop, bottom)
        return y - LIST_ROOM, math.max(ROW, bottom - INSIDE - y)
    end
    y = y + head.sums:Layout(SIDE + SUMS_EDGE, y, width - 2 * (SIDE + SUMS_EDGE)) + SUMS_EDGE
    PlaceBlock(window, head.sales, salesTop, y)

    place.itemsTop = y + GAP
    PlaceAt(head.itemsTitle, head, MARGIN, place.itemsTop + BandCentre(BAND_ITEMS))
    head.find.frame:ClearAllPoints()
    head.find.frame:SetPoint("RIGHT", head, "TOPRIGHT", -(SIDE + FIND_RIGHT), -(place.itemsTop + BandCentre(BAND_ITEMS)))
    place.titlesTop = place.itemsTop + BAND_ITEMS
    local listTop = place.titlesTop + PlaceListTitles(window, place.titlesTop) + INSIDE
    place.listTop = listTop - LIST_ROOM

    -- (See "Heights" in the header.)
    local most = bottom - GAP - INSIDE - listTop
    local cap = math.max(MIN_ROWS * ROW + INSIDE, most - STANDARD_PANEL)
    cap = math.min(cap, most - PanelRest(window.historyPanel) - MIN_FACTS - MIN_TABLE)
    place.cap = math.max(LEAST_ROWS * ROW + INSIDE, cap)
    place.height = math.min(place.height or place.cap, place.cap)
    PlaceItems(window)
    return place.listTop, place.height
end

function HistoryTab:PlaceUnder(window)
    if not window.historyFigures then return end
    local place, list = window.historyPlace, window.list
    PlaceListTitles(window, place.titlesTop)
    place.height = math.min(list.content:GetHeight(), place.cap)
    list:SetHeight(place.height)
    PlaceItems(window)
    PlacePanel(window)
end

function HistoryTab:Hide(window)
    if not window.historyHead then return end
    window.historyPanel:Hide()
    window.historyHead:Hide()
    window.listBox:Show()
    window.list:SetBottomRoom(nil)
end

function HistoryTab:WaitsFor(window, itemId)
    return window.historyWaits ~= nil and window.historyWaits[itemId] == true
end

-- Clicks ---------------------------------------------------------------------------------

function HistoryTab:OnSort(window, key)
    local settings = Settings()
    local _, shown, direction = View().Columns(settings.sort, settings.reversed)
    local _, _, starts = View().Columns(key)
    settings.reversed = key == shown and direction == starts   -- (the same title again: the other way round)
    settings.sort = key
    window:RenderTab()
end

-- Another item: the list stays as it is but for the band of the chosen one.
function HistoryTab:OnRow(window, itemId)
    local ui = Ui(window)
    if ui.sel == itemId then return end
    ui.sel = itemId
    window:RenderTab()
end

function HistoryTab:OnFind(window, text)
    Ui(window).search = text or ""
    window:RenderTab(true)
end

function HistoryTab:OnView(window, key)
    Ui(window).view = key
    FillPanel(self, window)
    PlacePanel(window)
end
