-- Modules/UI/HistoryTab.lua
-- The History tab of the LazyProf window (WoW Forever): what was crafted and put up for
-- sale. Three boxes, the items under their column titles, and the chosen item in a panel
-- under the list. Thin: every figure and every word comes from the history view
-- (Modules/History/View.lua) over the ledger (Modules/History/Ledger.lua); this file keeps
-- the ledger, places frames and passes clicks on.
--
--   HistoryTab:Build(window)           the frames, once, inside the window's body, hidden
--   HistoryTab:Rows(window) -> rows, {}   brings the ledger up to date, fills the head and
--                                      the panel, returns the list's rows (no list title)
--   HistoryTab:Layout(window, top, centre) -> listTop, height   before the list is
--                                      drawn: the head's words `centre` below the body's top
--                                      (the window hides its status line there), the boxes at
--                                      `top`, the titles under them. Without figures the
--                                      list has all the room over the foot
--   HistoryTab:PlaceUnder(window)      after the list is drawn: as tall as its rows, its
--                                      titles over its columns, the panel under it
--   HistoryTab:Hide(window)            another tab is shown
--   HistoryTab:WaitsFor(window, itemId)   is it drawn without its name or its icon?
--   HistoryTab:Continue(window, ms) -> done   go on with a ledger in work
--   HistoryTab:OnSort / OnRow / OnFind / OnView   the clicks
--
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
    houseOf = "%s, all your characters",
    find = "Find an item",
    reading = "Reading your history ...",
    noHouse = "The game does not say which auction house is yours here.",
}
local GREY = { 0.6, 0.6, 0.6 }

-- Sizes: the Profit tab's where it has the same part; the rest are first guesses.
local MARGIN = 12
local FIND_LEFT, FIND_AIR, FIND_LEAST, FIND_BOTTOM = 6, 13, 80, 3
local LABEL_GAP = 8
local LIST_LEFT, LIST_RIGHT = 10, 34
local LIST_BOX_INSET, LIST_ROOM = 4, 8
local MIN_LIST = 5 * 22 + 8
local PANEL_INSET, PANEL_BOTTOM, PANEL_GAP = 6, 20, 4
local PAD, HEAD_HEIGHT, ICON_SIZE, PART_GAP, SCROLL_ROOM = 8, 24, 20, 4, 24
local COUNT_LINE, COUNT_GAP = 16, 7      -- the counts: a line of them, the air beside a thin line
local FACT_LABEL = 104                   -- the figures' label column
local FACT_HEIGHT, FACT_SUB = 18, 14
local MIN_FACTS = 3 * FACT_HEIGHT
local SWITCH_ROW = 26
local MIN_TABLE = 4 * 22 + 8
local TITLES_ROOM = 31
local STANDARD_PANEL = 340               -- what the list leaves the panel, when it can
local VIEW_WIDTHS = { listings = 72, crafts = 64, materials = 124 }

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
    -- (Only a full store has lost records: those before its oldest.)
    if #records >= History.MOST_RECORDS then oldest = LazyProf.HistoryReport.Time(records[1].time) end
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

local function BuildHead(self, window)
    local Widgets = LazyProf.Widgets
    local head = CreateFrame("Frame", nil, window.body)
    head:SetPoint("TOPLEFT", window.body, "TOPLEFT", 0, 0)
    head:SetPoint("TOPRIGHT", window.body, "TOPRIGHT", 0, 0)
    head:SetHeight(1)
    head:Hide()
    head.title = Text(head, "title", TEXT.title)
    head.house = Text(head, "dim")
    head.house:SetJustifyH("RIGHT")
    head.foot = Text(head, "dim")
    head.foot:SetWordWrap(true)
    -- (Its parts are shown and hidden together: the boxes, the titles, the search.)
    head.figures = CreateFrame("Frame", nil, head)
    head.figures:SetAllPoints(head)
    head.sums = Widgets.CreateSumBoxes(head.figures)
    head.sums:SetTooltipAnchor(window.frame)
    head.titles = Widgets.CreateColumnTitles(head.figures, function(key) self:OnSort(window, key) end)
    head.find = Widgets.CreateSearchBox(head.figures, "LazyProfHistoryFind", TEXT.find,
        function(text) self:OnFind(window, text) end)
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
    panel.counts, panel.countLines = {}, {}
    panel.facts = Widgets.CreateRowList(panel, "LazyProfHistoryFacts")
    panel.facts:SetTooltipAnchor(window.frame)
    local options = {}
    for i, view in ipairs(View().Views) do
        options[i] = { text = view.text, value = view.key, width = VIEW_WIDTHS[view.key] }
    end
    panel.switch = Widgets.CreateButtonGroup(panel, options, function(key) self:OnView(window, key) end)
    panel.titles = Widgets.CreateColumnTitles(panel, function() end)
    panel.list = Widgets.CreateRowList(panel, "LazyProfHistoryTable")
    panel.list:SetTooltipAnchor(window.frame)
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

local function FactRows(facts)
    local rows = {}
    for _, fact in ipairs(facts) do
        rows[#rows + 1] = { kind = "line", height = FACT_HEIGHT, lead = fact.label, leadWidth = FACT_LABEL, text = fact.text,
            color = fact.color, tooltip = fact.tooltip, wrap = true }
        if fact.sub then
            rows[#rows + 1] = { kind = "line", sub = true, height = FACT_SUB, indent = FACT_LABEL, text = fact.sub,
                tooltip = fact.tooltip, wrap = true }
        end
    end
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
    panel.name:SetTextColor(1, 0.82, 0)
    panel.switch:SetSelected(data.view)
    panel.factRows, panel.tableRows = FactRows(data.facts), {}
    for i, row in ipairs(data.rows) do panel.tableRows[i] = row end
    if data.foot then
        panel.tableRows[#panel.tableRows + 1] = { kind = "line", text = data.foot, color = GREY, wrap = true }
    end
    local shown = data.itemId .. data.view
    panel.toTop = panel.toTop or panel.shownFor ~= shown
    panel.shownFor = shown
end

function HistoryTab:Rows(window)
    self:Build(window)
    window.historyWaits = {}
    local HV, head, ui = View(), window.historyHead, Ui(window)
    local ledger, house = LedgerNow(self, window)
    head.house:SetText(house and string.format(TEXT.houseOf, house) or "")
    window.historyFigures = false
    window.historyPanel.data = nil
    head.foot:SetText(ledger and ledger.records > 0 and HV.Foot(ledger, LazyProf.History.MOST_RECORDS) or "")
    if not ledger then
        return { { kind = "line", text = house and TEXT.reading or TEXT.noHouse, color = GREY, wrap = true } }, {}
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
    head.sums:Fill(HV.Boxes(LazyProf.HistoryLedger.Totals(ledger)))
    local columns, sort, direction = HV.Columns(settings.sort, settings.reversed)
    columns[1].text, columns[1].sub = "", nil   -- (the search box stands there)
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
    local head = window.historyHead
    local height = PlaceTitles(head.titles, window.list, "entry", LIST_LEFT, top,
        window.frame:GetWidth() - LIST_LEFT - LIST_RIGHT)
    local names, box = head.titles.cells[1], head.find.frame
    box:ClearAllPoints()
    box:SetPoint("BOTTOMLEFT", names, "BOTTOMLEFT", FIND_LEFT, FIND_BOTTOM)
    box:SetWidth(math.max(FIND_LEAST, names:GetWidth() - FIND_LEFT - FIND_AIR))
    return height
end

-- The counts side by side with a thin line between two, in as many lines as they need; ->
-- the room they take.
local function LayoutCounts(panel, top, width)
    local counts = panel.data.counts
    local x, y = PAD, top + COUNT_LINE / 2
    for i, count in ipairs(counts) do
        local fs, line = panel.counts[i], panel.countLines[i]
        if not fs then
            fs, line = Text(panel, "body"), panel:CreateTexture(nil, "ARTWORK")
            line:SetColorTexture(0.5, 0.5, 0.5, 0.8)
            line:SetSize(1, COUNT_LINE - 6)
            panel.counts[i], panel.countLines[i] = fs, line
        end
        fs:SetText(count.text)
        fs:SetTextColor(count.color[1], count.color[2], count.color[3])
        local wide = math.ceil(LazyProf.Widgets.OneLineWidth(fs))
        fs:SetWidth(wide)
        local starts = i == 1
        if not starts and x + 2 * COUNT_GAP + wide > PAD + width then
            x, y, starts = PAD, y + COUNT_LINE, true
        end
        line:SetShown(not starts)
        if not starts then
            PlaceAt(line, panel, x + COUNT_GAP, y)
            x = x + 2 * COUNT_GAP
        end
        PlaceAt(fs, panel, x, y)
        fs:Show()
        x = x + wide
    end
    for i = #counts + 1, #panel.counts do
        panel.counts[i]:Hide()
        panel.countLines[i]:Hide()
    end
    return y + COUNT_LINE / 2 - top
end

local function PlaceList(panel, list, top, width, height)
    list.frame:ClearAllPoints()
    list.frame:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -top)
    list.frame:SetWidth(width)
    list:SetHeight(height)
end

-- The panel at `panelTop`, at most `most` high. In a low window the figures scroll before
-- the table under them gets less than MIN_TABLE.
local function LayoutPanel(window, panelTop, most)
    local panel = window.historyPanel
    local width = window.frame:GetWidth() - 2 * PANEL_INSET
    local inner = width - 2 * PAD
    local top = PART_GAP
    local centre = top + HEAD_HEIGHT / 2
    PlaceAt(panel.icon, panel, PAD, centre)
    local nameLeft = PAD + ICON_SIZE + LABEL_GAP
    PlaceAt(panel.name, panel, nameLeft, centre)
    panel.name:SetWidth(math.max(1, width - PAD - nameLeft))
    panel.hover:ClearAllPoints()
    panel.hover:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -top)
    panel.hover:SetSize(inner, HEAD_HEIGHT)
    top = top + HEAD_HEIGHT
    top = top + LayoutCounts(panel, top, inner) + PART_GAP

    local listWidth = inner - SCROLL_ROOM
    panel.facts:SetWidth(listWidth)
    panel.facts:Render(panel.factRows, panel.toTop)
    local below = PART_GAP + SWITCH_ROW + TITLES_ROOM + MIN_TABLE + PART_GAP
    local facts = math.min(panel.facts.content:GetHeight(), math.max(MIN_FACTS, most - top - below))
    PlaceList(panel, panel.facts, top, listWidth, facts)
    top = top + facts + PART_GAP

    PlaceAt(panel.switch.frame, panel, PAD, top + SWITCH_ROW / 2)
    top = top + SWITCH_ROW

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
    list:SetWidth(listWidth)
    list:Render(panel.tableRows, panel.toTop)
    panel.toTop = nil
    if kind then top = top + PlaceTitles(titles, list, kind, PAD, top, listWidth) end
    local height = math.min(list.content:GetHeight(), math.max(MIN_TABLE, most - top - PART_GAP))
    PlaceList(panel, list, top, listWidth, height)
    top = top + height + PART_GAP

    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", window.body, "TOPLEFT", PANEL_INSET, -panelTop)
    panel:SetSize(width, top)
    panel:Show()
end

-- The panel under the list, which keeps the height it has.
local function PlacePanel(window)
    if not window.historyPanel.data then
        window.historyPanel:Hide()
        return
    end
    local place = window.historyPlace
    local top = place.listTop + LIST_ROOM + place.height + LIST_BOX_INSET + PANEL_GAP
    LayoutPanel(window, top, window.frame:GetHeight() - place.bottom - top)
end

function HistoryTab:Layout(window, top, centre)
    local head = window.historyHead
    local width = window.frame:GetWidth()
    PlaceAt(head.title, head, MARGIN, centre)
    head.title:SetWidth(math.ceil(LazyProf.Widgets.OneLineWidth(head.title)))
    head.house:ClearAllPoints()
    head.house:SetPoint("RIGHT", head, "TOPRIGHT", -MARGIN, -centre)
    head.house:SetWidth(math.max(1, width - 2 * MARGIN - head.title:GetWidth() - LABEL_GAP))
    -- The foot, at the window's bottom left of the resize grip.
    head.foot:ClearAllPoints()
    head.foot:SetPoint("BOTTOMLEFT", window.body, "BOTTOMLEFT", MARGIN, MARGIN)
    head.foot:SetWidth(width - 2 * MARGIN - PANEL_BOTTOM)
    head:Show()
    head.figures:SetShown(window.historyFigures and true or false)

    local place = window.historyPlace or {}
    window.historyPlace = place
    local foot = (head.foot:GetText() or "") ~= "" and math.max(12, head.foot:GetStringHeight() or 0) or 0
    place.bottom = math.max(PANEL_BOTTOM, MARGIN + foot + PART_GAP)
    if not window.historyFigures then
        window.historyPanel:Hide()
        return top, math.max(MIN_LIST, window.frame:GetHeight() - top - LIST_ROOM - LIST_BOX_INSET - place.bottom)
    end
    top = top + head.sums:Layout(MARGIN, top, width - 2 * MARGIN) + PART_GAP
    place.titlesTop, place.listTop = top, top + PlaceListTitles(window, top)
    place.cap = math.max(MIN_LIST, window.frame:GetHeight() - place.listTop - LIST_ROOM - LIST_BOX_INSET - PANEL_GAP
        - STANDARD_PANEL - place.bottom)
    place.height = math.min(place.height or place.cap, place.cap)
    return place.listTop, place.height
end

function HistoryTab:PlaceUnder(window)
    if not window.historyFigures then return end
    local place, list = window.historyPlace, window.list
    PlaceListTitles(window, place.titlesTop)
    place.height = math.min(list.content:GetHeight(), place.cap)
    list:SetHeight(place.height)
    PlacePanel(window)
end

function HistoryTab:Hide(window)
    if not window.historyHead then return end
    window.historyPanel:Hide()
    window.historyHead:Hide()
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
