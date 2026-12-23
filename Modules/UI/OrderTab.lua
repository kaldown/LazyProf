-- Modules/UI/OrderTab.lua
-- The shopping order on the Shopping tab (WoW Forever): the switch between it and the
-- leveling list, its three sums, and in the window's one list the recipes ordered, each
-- with the table of its materials, and the one total to buy. Thin: every figure and text comes from the
-- order view (Modules/Profit/OrderView.lua); this file places frames and passes clicks on.
-- Whether the order shows is the window's to say (GuideWindow:ApplyOrder).
--
--   OrderTab:Rows(window, profKey)     -> rows for the window's list; fills the sums. Asks
--                                      Profit:TabState once, for an order with recipes only
--   OrderTab:LayoutSwitch(window, top) -> bottom   the row with "Leveling" / "Profit order"
--   OrderTab:Layout(window, top)       -> bottom   the sums (both hide what is not shown)
--   OrderTab:BeforeRender(window), :AfterRender(window)   around every drawing of the
--                                      window's list: what is being typed in the order's
--                                      rows goes on in the row of the same recipe or item
--   OrderTab:WaitsFor(window, itemId)  -> bool   is a price drawn as "loading" for it?
--   OrderTab:MerchantRows(profKey)     -> rows, name   what the merchant panel buys of the
--                                      order: from the saved order, the bags as they are
--                                      now and the prices. Works with the window closed
--
-- window.orderSwitch  .group (the two buttons); window.orderHead  .sums, .top. Made when
-- they are first needed.
-- window.orderFolds   [recipe id] = true: its materials are folded away, for the session
-- window.orderUi      the session's state for the profession shown (window.orderUiKey),
--                     dropped when the order is no longer shown: editing, editingPlace,
--                     editingText, priceError as in ProfitTab.PriceBox; and since the last
--                     click on a Buy / Make switch, until something else is clicked or the
--                     recipes change: held = the column widths (they get no narrower) and
--                     the list's height, pad = room above the first row, so that the switch
--                     stays under the mouse (anchor: which one, between click and redraw)
--
-- What a click does. None has the recipes judged again but a new price of the player's own:
--   OnView(window, view)               "leveling" | "order"
--   OnCount(window, id, n)             every valid number typed is the order's at once
--   OnRemove(window, id), OnFold(window, id)
--   OnWay(window, itemId, way, id)     clicked at recipe id; the way is the whole order's
--   OnPrice(window, itemId, desc), CommitPrice(window, itemId, text)
local ADDON_NAME, LazyProf = ...

local OrderTab = {}
LazyProf.OrderTab = OrderTab

-- Geometry (first guesses until a screenshot).
local SWITCH_ROW = 28          -- the row of the two buttons (22 high)
local SWITCH_WIDTH = 96        -- one of them
local HEAD_INSET = 6           -- the sums are as far out as the list's box
local HEAD_TOP = 2             -- above the sums
local HEAD_BOTTOM = 4          -- under them, before the list's box

local GOLD = { 1, 0.82, 0 }
local TITLE = { 0.9, 0.9, 0.9 }
local GREY = { 0.7, 0.7, 0.7 }

local KeepSwitch   -- (below)

local TEXT = { leveling = "Leveling", order = "Profit order", total = "Buy in total" }

local function Order() return LazyProf.ProfitOrder end
local function PriceBox() return LazyProf.ProfitTab.PriceBox end
local function ProfessionName(profKey)
    local info = LazyProf.Constants.PROFESSIONS[profKey or ""]
    return info and info.name
end
local function Icon(itemId)
    local _, _, icon = LazyProf.Utils.GetItemInfo(itemId)
    return icon
end

-- The session's state ------------------------------------------------------------------

local function UseProfession(window, profKey)
    if not (window.orderUi and window.orderUiKey == profKey) then
        window.orderUi, window.orderUiKey = { fresh = true }, profKey
    end
    return window.orderUi
end

local function Redraw(window)
    window:RenderTab()
end

-- The switch clicked last need not stay where it was any more (see window.orderUi).
local function Release(ui)
    ui.held, ui.anchor, ui.pad = nil, nil, nil
end

-- Filling ------------------------------------------------------------------------------

local function Head(window)
    local head = window.orderHead
    if not head then
        head = CreateFrame("Frame", nil, window.body)
        head:Hide()
        head.sums = LazyProf.Widgets.CreateSumBoxes(head)
        head.sums:SetTooltipAnchor(window.frame)
        window.orderHead = head
    end
    return head
end

-- The titles of a table as a row of the list: they scroll with it, and their widths count
-- for the columns. layout "item" | "total".
local function TitleRow(titles, sorted, layout)
    local row = { kind = "cols", layout = layout, header = true, goldCol = layout == "total" and #titles - 1 or nil,
        text = titles[1].text, color = TITLE, cols = {}, colColors = {}, colSubs = {}, colButtons = {} }
    for i = 2, #titles do
        local title = titles[i]
        row.cols[i - 1] = title.text
        row.colColors[i - 1] = title.key == sorted and GOLD or TITLE
        row.colSubs[i - 1] = title.sub
        if title.tooltip then
            local lines = {}
            for n, text in ipairs(title.tooltip) do
                local color = n == 1 and { 1, 1, 1 } or GREY
                lines[n] = { text, color[1], color[2], color[3] }
            end
            row.colButtons[i - 1] = { tooltip = lines }
        end
    end
    return row
end

-- (What broke the judgement may break one of them as well: the order is still drawn.)
local function Try(read, ...)
    local ok, first, second = pcall(read, ...)
    if ok then return first, second end
end

-- What OV.Build needs besides the order and the state. A state without a judgement has no
-- stock, scan time or names: they are read here, and the recipes come from the saved books.
local function Context(self, window, profKey, state)
    local V, Prices = LazyProf.ProfitView, LazyProf.ProfitPrices
    local ctx = {
        priceOf = LazyProf.ProfitTab.PriceReader(), houseKey = Prices:HouseKey(), icon = Icon,
        onCount = function(id, n) self:OnCount(window, id, n) end,
        onRemove = function(id) self:OnRemove(window, id) end,
        onWay = function(itemId, way, id) self:OnWay(window, itemId, way, id) end,
        onPrice = function(itemId, desc) self:OnPrice(window, itemId, desc) end,
    }
    if state.kind == "ok" then
        ctx.recipeOf = V.RecipeReader(state)
        return ctx
    end
    ctx.recipeOf = Try(LazyProf.Profit.SavedRecipes, profKey)
    ctx.stock, ctx.breakdown = Try(LazyProf.Inventory.ScanAll, LazyProf.Inventory)
    ctx.nameOf = LazyProf.Profit.NameReader({})
    ctx.scan = { time = Prices:ScanTime(), now = LazyProf.Client:Now() }
    local read = ctx.priceOf
    ctx.priceOf = function(itemId)
        local ok, price, kind, now = pcall(read, itemId)
        if ok then return price, kind, now end
        return nil, "none", { kind = "none", old = false }
    end
    return ctx
end

local SHADE = { 1, 1, 1, 0.05 }   -- behind every second row of a table
local FOR_GREY = "|cffb3b3b3"

-- A table into `rows`: its titles, then what it lists, in the frame `card`.
local function AddTable(rows, card, titleRow, lines)
    titleRow.card = card
    rows[#rows + 1] = titleRow
    local shade
    for _, row in ipairs(lines) do
        row.card = card
        if row.kind == "cols" then
            row.bg, row.bgWide = shade, true
            shade = not shade and SHADE or nil
        end
        rows[#rows + 1] = row
    end
end

function OrderTab:Rows(window, profKey)
    local ui = UseProfession(window, profKey)
    local order = Order():Get(profKey)
    local head, OV = Head(window), LazyProf.ProfitOrderView
    head.filled = #order.picks > 0
    local recipes = {}
    for i, pick in ipairs(order.picks) do recipes[i] = pick.id end
    recipes = table.concat(recipes, ",")
    if ui.recipes ~= recipes then Release(ui) end
    ui.recipes = recipes
    local Metrics = LazyProf.Widgets.RowListMetrics
    window.list:SetColumnFloor("item", ui.held and ui.held.item or Metrics.ITEM_FLOORS)
    window.list:SetColumnFloor("total", ui.held and ui.held.total or Metrics.TOTAL_FLOORS)
    if not head.filled then
        return { { kind = "line", text = OV.Build(order).empty, color = TITLE, wrap = true } }
    end

    local state = LazyProf.Profit:TabState(profKey)
    local rows = state.kind ~= "ok" and LazyProf.ProfitView.StateRows(state, ProfessionName(profKey)) or {}
    local data = OV.Build(order, state, Context(self, window, profKey, state))
    head.sums:Fill(data.cost)
    local folds = window.orderFolds or {}
    for i, row in ipairs(data.picks) do
        local id, card = row.recipeId, "item" .. row.recipeId
        row.card, row.toggle = card, folds[id] and "closed" or "open"
        row.onClick = function() self:OnFold(window, id) end
        rows[#rows + 1] = row
        local materials = data.materials[i]
        if not folds[id] then AddTable(rows, card, TitleRow(materials.titles, nil, "item"), materials.rows) end
    end
    rows[#rows + 1] = { kind = "group", text = TEXT.total .. FOR_GREY
        .. (data.count == 1 and "  for 1 item" or "  for all " .. data.count .. " items") .. "|r" }
    PriceBox().AddError(ui, data.total.rows)
    AddTable(rows, "total", TitleRow(data.total.titles, data.total.titlesSorted, "total"), data.total.rows)
    return rows
end

-- Typing through a redraw --------------------------------------------------------------

local function CommitTo(self, window)
    return function(itemId, text) return self:CommitPrice(window, itemId, text) end
end

function OrderTab:BeforeRender(window)
    local ui = window.orderUi
    window.list.topPad = ui and window.orderShown and ui.pad or 0
    if not ui then return end
    if not window.orderShown then
        window.orderUi, window.orderUiKey = nil, nil
        return
    end
    ui.typing = nil
    -- (Another profession's order, or another tab, is what the list still shows.)
    if ui.fresh then
        ui.fresh = nil
        return
    end
    ui.scroll = window.list.frame:GetVerticalScroll()
    PriceBox().Keep(ui, window.list)
    for _, row in ipairs(window.list.rows) do
        local typing = row.desc.kind == "picked" and row.stepper:Typing()
        if typing then ui.typing = { id = row.desc.recipeId, text = typing } end
    end
end

-- Put the switch just clicked (ui.anchor) back where it was in the window. Rows above it
-- may have come or gone, for a way is the whole order's; where the list cannot scroll far
-- enough back, room is left above its first row (ui.pad) until something else is clicked.
KeepSwitch = function(window, ui)
    local list, anchor = window.list, ui.anchor
    ui.anchor = nil
    local function Top()
        for _, row in ipairs(list.rows) do
            local desc = row.desc
            if desc.switch and desc.recipeId == anchor.id and desc.itemId == anchor.itemId then return row.top end
        end
    end
    local top = Top()
    if not top then return end
    local scroll = top - (list.topPad or 0) - anchor.y
    local pad = math.max(0, -scroll)
    if pad ~= (list.topPad or 0) then
        local rows = {}
        for i, row in ipairs(list.rows) do rows[i] = row.desc end
        list.topPad, ui.pad = pad, pad
        list:Render(rows)
    end
    list:HoldScroll(math.max(0, scroll), true)
end

function OrderTab:AfterRender(window)
    local ui = window.orderUi
    if not (ui and window.orderShown) then return end
    if ui.anchor then
        KeepSwitch(window, ui)
    elseif ui.held and ui.scroll and ui.held.height == window.list.frame:GetHeight() then
        window.list:HoldScroll(ui.scroll)
    end
    local typing = ui.typing
    ui.typing = nil
    if typing then
        for _, row in ipairs(window.list.rows) do
            if row.desc.kind == "picked" and row.desc.recipeId == typing.id then
                row.stepper:ResumeTyping(typing.text)
            end
        end
    end
    PriceBox().Restore(ui, window.list, CommitTo(self, window))
end

-- (Rows drawn without their icon are the window's to find.)
function OrderTab:WaitsFor(window, itemId)
    for _, row in ipairs(window.list.rows) do
        local desc = row.desc
        if desc.itemId == itemId and desc.kind == "cols" and desc.cols[desc.priceCol] == "loading" then return true end
    end
    return false
end

-- Placing ------------------------------------------------------------------------------

local function PlaceBlock(block, window, top, height)
    block:ClearAllPoints()
    block:SetPoint("TOPLEFT", window.body, "TOPLEFT", 0, -top)
    block:SetPoint("TOPRIGHT", window.body, "TOPRIGHT", 0, -top)
    block:SetHeight(height)
    block:Show()
    return top + height
end

function OrderTab:LayoutSwitch(window, top)
    local block = window.orderSwitch
    if not window.orderSwitchShown then
        if block then block:Hide() end
        return top
    end
    if not block then
        block = CreateFrame("Frame", nil, window.body)
        block.group = LazyProf.Widgets.CreateButtonGroup(block, {
            { text = TEXT.leveling, value = "leveling", width = SWITCH_WIDTH },
            { text = TEXT.order, value = "order", width = SWITCH_WIDTH },
        }, function(view) self:OnView(window, view) end)
        block.group.frame:SetPoint("CENTER", block, "CENTER", 0, 0)
        window.orderSwitch = block
    end
    block.group:SetSelected(window.orderShown and "order" or "leveling")
    return PlaceBlock(block, window, top, SWITCH_ROW)
end

function OrderTab:Layout(window, top)
    local head = window.orderHead
    if not (window.orderShown and head and head.filled) then
        if head then head:Hide() end
        return top
    end
    local height = head.sums:Layout(HEAD_INSET, HEAD_TOP, window.frame:GetWidth() - 2 * HEAD_INSET)
    return PlaceBlock(head, window, top, HEAD_TOP + height + HEAD_BOTTOM)
end

-- Clicks -------------------------------------------------------------------------------

local function DropPriceError(window)
    if window.orderUi then PriceBox().DropError(window.orderUi) end
end

-- An item's materials folded away or shown again, for the session.
function OrderTab:OnFold(window, id)
    DropPriceError(window)
    Release(window.orderUi)
    window.orderFolds = window.orderFolds or {}
    window.orderFolds[id] = not window.orderFolds[id] or nil
    Redraw(window)
end

function OrderTab:OnView(window, view)
    window.shoppingView = view
    window:Render()
    window.list.frame:SetVerticalScroll(0)
end

function OrderTab:OnCount(window, id, n)
    DropPriceError(window)
    Release(window.orderUi)
    Order():SetCount(window.orderUiKey, id, n)
    Redraw(window)
    window:OrderChanged()
end

function OrderTab:OnRemove(window, id)
    DropPriceError(window)
    Order():Remove(window.orderUiKey, id)
    Redraw(window)
    window:OrderChanged()
end

function OrderTab:OnWay(window, itemId, way, id)
    DropPriceError(window)
    local ui, list = window.orderUi, window.list
    ui.held = { item = list.columnWidths.item, total = list.columnWidths.total, height = list.frame:GetHeight() }
    for _, row in ipairs(list.rows) do
        if row.desc.switch and row.desc.recipeId == id and row.desc.itemId == itemId then
            ui.anchor = { id = id, itemId = itemId, y = row.top - list.frame:GetVerticalScroll() }
        end
    end
    Order():SetWay(window.orderUiKey, itemId, way)
    -- The choice made last holds on the Profit tab too.
    local profit = window.profitUis and window.profitUis[window.orderUiKey]
    if profit then profit.ways[itemId] = nil end
    Redraw(window)
    window:OrderChanged()
end

function OrderTab:OnPrice(window, itemId, desc)
    PriceBox().Open(window.orderUi, window.list, itemId, desc, CommitTo(self, window), function() Redraw(window) end)
end

function OrderTab:CommitPrice(window, itemId, text)
    local kept = PriceBox().Take(window.orderUi, itemId, text)
    Redraw(window)
    window:OrderChanged()
    return kept
end

-- The merchant panel -------------------------------------------------------------------

function OrderTab:MerchantRows(profKey)
    return LazyProf.ProfitOrderView.MerchantRows(Order():Get(profKey), {
        priceOf = LazyProf.ProfitTab.PriceReader(), stock = (LazyProf.Inventory:ScanAll()),
        nameOf = LazyProf.Profit.NameReader({}), recipeOf = Try(LazyProf.Profit.SavedRecipes, profKey),
    }), ProfessionName(profKey)
end
