-- Modules/UI/OrderTab.lua
-- The shopping order on the Shopping tab (WoW Forever): the switch between it and the
-- leveling list, its three sums, and in the window's one list the recipes ordered, the
-- reagent table's titles and the reagents. Thin: every figure and text comes from the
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
-- window.orderUi      the session's state for the profession shown (window.orderUiKey),
--                     dropped when the order is no longer shown: editing, editingPlace,
--                     editingText, priceError as in ProfitTab.PriceBox; held = the column
--                     widths and the list's height at the last click on a Buy / Make switch:
--                     the switch stays under the mouse, so the columns get no narrower and the
--                     list keeps its scroll, until the order's recipes change
--
-- What a click does. None has the recipes judged again but a new price of the player's own:
--   OnView(window, view)               "leveling" | "order"
--   OnCount(window, id, n)             every valid number typed is the order's at once
--   OnRemove(window, id), OnWay(window, itemId, way)   the way is the whole order's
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

local PRICE_COL = 3
local GOLD = { 1, 0.82, 0 }
local TITLE = { 0.9, 0.9, 0.9 }
local GREY = { 0.7, 0.7, 0.7 }

local TEXT = { leveling = "Leveling", order = "Profit order" }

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

-- The table's titles as a row of the list: they scroll with the reagents, and their
-- widths count for the columns.
local function TitleRow(titles, sorted)
    local row = { kind = "cols", layout = "order", header = true, goldCol = 4, text = titles[1].text, color = TITLE,
        cols = {}, colColors = {}, colSubs = {}, colButtons = {} }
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
        onWay = function(itemId, way) self:OnWay(window, itemId, way) end,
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

-- The reagent rows, each with a line under it for every recipe it is for. (What was wrong
-- with a typed price stays next to that price.)
local USE_HEIGHT, USE_INDENT, LEVEL_INDENT = 15, 16, 14   -- level with the reagent's name
local USE_COLOR = { 0.85, 0.85, 0.85 }
local SHADE = { 1, 1, 1, 0.07 }   -- behind every second reagent and its lines
local function AddReagents(rows, reagents)
    local waiting, shade
    local function Put(row)
        row.bg, row.bgWide = shade, true
        rows[#rows + 1] = row
    end
    local function Flush()
        for _, text in ipairs(waiting and waiting.uses or {}) do
            Put({ kind = "line", text = text, color = USE_COLOR, height = USE_HEIGHT, columnLines = true,
                indent = USE_INDENT + LEVEL_INDENT * (waiting.indent or 0), use = waiting.itemId })
        end
    end
    for _, row in ipairs(reagents) do
        if row.kind == "cols" then
            Flush()
            if waiting then shade = not shade and SHADE or nil end
            waiting = row
        end
        Put(row)
    end
    Flush()
end

function OrderTab:Rows(window, profKey)
    local ui = UseProfession(window, profKey)
    local order = Order():Get(profKey)
    local head, OV = Head(window), LazyProf.ProfitOrderView
    head.filled = #order.picks > 0
    local recipes = {}
    for i, pick in ipairs(order.picks) do recipes[i] = pick.id end
    recipes = table.concat(recipes, ",")
    if ui.recipes ~= recipes then ui.held = nil end
    ui.recipes = recipes
    window.list:SetColumnFloor("order", ui.held and ui.held.widths or LazyProf.Widgets.RowListMetrics.ORDER_FLOORS)
    if not head.filled then
        return { { kind = "line", text = OV.Build(order).empty, color = TITLE, wrap = true } }
    end

    local state = LazyProf.Profit:TabState(profKey)
    local rows = state.kind ~= "ok" and LazyProf.ProfitView.StateRows(state, ProfessionName(profKey)) or {}
    local data = OV.Build(order, state, Context(self, window, profKey, state))
    head.sums:Fill(data.cost)
    for _, row in ipairs(data.picks) do
        row.card = "picks"
        rows[#rows + 1] = row
    end
    rows[#rows + 1] = TitleRow(data.titles, data.titlesSorted)
    PriceBox().AddError(ui, data.rows)
    AddReagents(rows, data.rows)
    return rows
end

-- Typing through a redraw --------------------------------------------------------------

local function CommitTo(self, window)
    return function(itemId, text) return self:CommitPrice(window, itemId, text) end
end

function OrderTab:BeforeRender(window)
    local ui = window.orderUi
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

function OrderTab:AfterRender(window)
    local ui = window.orderUi
    if not (ui and window.orderShown) then return end
    local typing = ui.typing
    ui.typing = nil
    if typing then
        for _, row in ipairs(window.list.rows) do
            if row.desc.kind == "picked" and row.desc.recipeId == typing.id then
                row.stepper:ResumeTyping(typing.text)
            end
        end
    end
    if ui.held and ui.scroll and ui.held.height == window.list.frame:GetHeight() then
        window.list:HoldScroll(ui.scroll)
    end
    PriceBox().Restore(ui, window.list, CommitTo(self, window))
end

-- (Rows drawn without their icon are the window's to find.)
function OrderTab:WaitsFor(window, itemId)
    for _, row in ipairs(window.list.rows) do
        local desc = row.desc
        if desc.itemId == itemId and desc.kind == "cols" and desc.cols[PRICE_COL] == "loading" then return true end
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

function OrderTab:OnView(window, view)
    window.shoppingView = view
    window:Render()
    window.list.frame:SetVerticalScroll(0)
end

function OrderTab:OnCount(window, id, n)
    DropPriceError(window)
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

function OrderTab:OnWay(window, itemId, way)
    DropPriceError(window)
    window.orderUi.held = { widths = window.list.columnWidths.order, height = window.list.frame:GetHeight() }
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
