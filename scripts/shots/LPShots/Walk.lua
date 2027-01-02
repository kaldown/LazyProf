-- LPShots/Walk.lua
--
-- Development tool, not part of the LazyProf package. Walks the LazyProf
-- window the way a player would look at it - each tab, a few opened steps, a
-- tooltip, recipe details, the Other recipes panel, More options - takes one
-- screenshot per view with the game's own Screenshot(), and keeps a text
-- report of what every view showed in LPShotsDB (written to disk at the next
-- reload).
--
-- What it may touch (and nothing else): the window's tab, More options, the
-- click of a Crafts step, the "Recipe details" and "Other recipes" buttons
-- of an opened step, a row's hover, the list's scroll offset, and planning
-- when it opened planning itself. On the Profit tab also: the chosen recipe,
-- the folds, the search box, "Sell to", a column title, the number of crafts (the session's
-- field alone), a click on a price, whose box it disarms and closes, the Min
-- profit boxes, into which it types amounts of its own, and one Buy / Make
-- switch of a recipe that is not in the shopping order (the session's choice
-- alone), and the button "Unlearned", turned on for the scenes
-- "profit-unlearned" and "order-unlearned"; for "profit-hidden" the buttons "Hide" and
-- "Show hidden"; for "profit-disenchant", "profit-disenchant-out" and "order-disenchant" "Sell
-- to" set to Disenchant. On the History tab: a row of the list and the buttons "Listings",
-- "Crafts" and "Materials for one"; the session's chosen item, table and search, which it
-- sets as its scenes need them. The sort and the records are left alone. On the Shopping
-- tab: the shopping order instead of the leveling list, and for the scenes
-- "order-disenchant", "order-50", "order-two", "order-made", "order-switch" and
-- "order-unlearned" an order it
-- fills itself with the add button (in "order-made" it counts crafts there as well) while
-- the player's own is set aside (not while a merchant is open: the merchant panel buys by
-- the order).
--
-- A view of the Profit tab is set up and shot only once the tab has judged all it
-- shows (the recipes not learned follow the others over some frames), and one of the
-- History tab only once the history is read (a long one takes some frames as well).
-- Either that takes WAIT_TRIES waits is not waited for again in that walk: the report says
-- at which scene it gave up, the views from there on are shot as they are, those of the
-- Profit tab say "pending yes" and the first of the History tab "still being read".
-- Every view waits as long for the names of the items it draws ("item 15415" stands for one
-- whose data is on its way); an item that never gets one is not waited for again, and each
-- view that shows it is wrong.
--
-- It never presses Use, Reset, a craft / buy choice, Buy or "Shopping list"
-- (it sets the tab itself), and never changes the target, the strategy,
-- selling, the search or a saved size, nor on the Profit tab a price of the player's
-- own, nor anything in the player's own shopping order.
--
-- The views of the leveling plan (Crafts, the leveling list on Shopping, and what opens from
-- them) need a profession that has something to level. When Walk.PLAN names one, they are made
-- on that profession's plan, whatever the window shows (a planning view, as a pick in the
-- minimap button's list opens it); the window then goes back to what it showed, and the
-- saved plan data of that profession and the merchant's list are put back.
--
-- A walk runs the scenes Walk.RUN names, no other, then those Walk.SMALL names with the
-- window at its smallest size (its own is put back and never saved); after the last one the
-- reports switched on in Walk.EXTRAS are added. The report's head says which these were.
-- Checks.lua fills the three from what is not seen in game yet, with what must be true in
-- each view (Walk.FEATURES): the report says OK, WRONG or NOT SEEN to each.
-- The scene "history-tooltip" shows the game's tooltip of an item the player crafted, the
-- other "history" ones the History tab.
--
-- Without any walk: at every logout or reload the text of "/lp diag sales" of the character
-- played is kept in LPShotsDB.sales, so a character without a profession only has to log out.
--
-- When it ends (or is stopped by combat) it puts back what it changed. The
-- saved settings and the choice of tab go first, each written directly and
-- each step on its own, so that one failing step skips no other; then the
-- views: More options, the open step, the scroll offsets, recipe details,
-- the Other recipes panel and the Profit tab's chosen recipe, number, ways,
-- folds and reagents' scroll offset (a price being typed in is lost: its box
-- is closed); the History tab's chosen item, table, search and its panel's scroll offsets;
-- which list the Shopping tab shows.

local ADDON_NAME, NS = ...

local Walk = { running = false }
NS.Walk = Walk

local SETTLE = 0.5     -- seconds between setting a view up and its screenshot
local GAP = 1.2        -- seconds between screenshots (the file name carries seconds)
local TIMEOUT = 5      -- seconds to wait for the screenshot's event
local MAX_OPEN = 3     -- runs opened one at a time
local WAIT_TRIES = 20  -- waits of SETTLE for the Profit tab to judge, and for items' names
local DETAILS_BUTTON = "Recipe details"
local OTHER_BUTTON = "Other recipes"   -- "Other recipes (N)"
local FRAMES = { "LazyProfOtherRecipes", "LazyProfRecipeDetails", "LazyProfMerchantPanel", "LazyProfBrowser", "GameTooltip" }

local function Addon()
    return _G.LazyProf
end

-- The Other recipes panel beside the window, when this build of LazyProf
-- has it (older builds do not).
local function OtherPanel(addon)
    local other = addon and addon.OtherRecipes
    if type(other) == "table" and other.ShownFrom and other.Show and other.Hide and other.IsShownFor then
        return other
    end
    return nil
end

-- Plain text: coin icons back to letters ("65g 49s 63c"), the tick of an
-- owned reagent as "ok", colour codes, other textures and links stripped.
local COIN_LETTERS = { Gold = "g", Silver = "s", Copper = "c" }
local function Plain(s)
    if s == nil then return "" end
    s = tostring(s)
    s = s:gsub("|TInterface\\MoneyFrame\\UI%-(%a+)Icon[^|]*|t", function(kind) return COIN_LETTERS[kind] or "" end)
    s = s:gsub("|TInterface\\RaidFrame\\ReadyCheck%-Ready[^|]*|t", "ok")
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
    s = s:gsub("|H.-|h(.-)|h", "%1"):gsub("|n", " / "):gsub("\r?\n", " / ")
    return s
end

local function Copy(t)
    local out = {}
    for k, v in pairs(t or {}) do out[k] = v end
    return out
end

-- The ways chosen in the Profit tab: a table for each recipe.
local function CopyWays(ways)
    local out = {}
    for id, own in pairs(ways or {}) do out[id] = Copy(own) end
    return out
end

local function Round(x)
    return math.floor(x + 0.5)
end

-- A hidden recipe's row, drawn faded.
local function IsFaded(row) return row.desc.kind == "entry" and (row.desc.alpha or 1) < 1 end

-- Is this row's name the grey of a recipe not learned?
local function IsGrey(row)
    local view = Addon() and Addon().ProfitView
    local grey = view and view.UNLEARNED
    return grey ~= nil and row.desc ~= nil and row.desc.color == grey
end

-- Reading the screen ---------------------------------------------------------

local function ScreenSize()
    local w, h = 0, 0
    if type(GetPhysicalScreenSize) == "function" then
        w, h = GetPhysicalScreenSize()
    end
    return tonumber(w) or 0, tonumber(h) or 0
end

-- A frame's rectangle in screen pixels, origin top-left: x, y, w, h. Nil
-- when the frame is hidden or has no place yet.
local function PixelRect(frame)
    if type(frame) ~= "table" or not frame.IsShown or not frame:IsShown() then return nil end
    if not frame.GetRect or not frame.GetEffectiveScale then return nil end
    local left, bottom, width, height = frame:GetRect()
    local scale = frame:GetEffectiveScale()
    local _, screenH = ScreenSize()
    if not (left and bottom and width and height and scale) or screenH <= 0 then return nil end
    local factor = scale * screenH / 768
    return Round(left * factor), Round(screenH - (bottom + height) * factor), Round(width * factor), Round(height * factor)
end

-- Where a frame's top left corner is, in screen pixels (not rounded): from the
-- screen's left and from its bottom. Nil when that is not known.
local function Corner(frame)
    if type(frame) ~= "table" or not frame.GetLeft or not frame.GetEffectiveScale then return nil end
    local left, top, scale = frame:GetLeft(), frame:GetTop(), frame:GetEffectiveScale()
    local _, screenH = ScreenSize()
    if not (left and top and scale) or screenH <= 0 then return nil end
    local factor = scale * screenH / 768
    return left * factor, top * factor
end

-- The font strings of a frame as drawn, left to right: { text, truncated }.
local function Texts(frame)
    local found = {}
    local regions = frame.GetRegions and { frame:GetRegions() } or {}
    for order, region in ipairs(regions) do
        local isText = type(region) == "table" and region.GetObjectType and region:GetObjectType() == "FontString"
        if isText and region:IsShown() then
            local text = Plain(region:GetText())
            if text ~= "" then
                found[#found + 1] = {
                    text = text, order = order,
                    left = region.GetLeft and region:GetLeft() or nil,
                    truncated = region.IsTruncated and region:IsTruncated() == true,
                }
            end
        end
    end
    table.sort(found, function(a, b)
        if a.left and b.left and a.left ~= b.left then return a.left < b.left end
        return a.order < b.order
    end)
    return found
end

-- The frames a row keeps more of its texts on (a step's tag, chips and
-- their tags, buttons, text buttons, badges), those shown.
local function ChildFrames(row)
    local out = {}
    local function add(frame)
        if type(frame) == "table" and frame.IsShown and frame:IsShown() then out[#out + 1] = frame end
    end
    for _, key in ipairs({ "tag", "toggle", "action", "button", "button2" }) do add(row[key]) end
    for _, key in ipairs({ "chips", "buttons", "badges" }) do
        for _, frame in ipairs(type(row[key]) == "table" and row[key] or {}) do
            add(frame)
            if type(frame) == "table" then add(frame.tag) end
        end
    end
    local switch = row.switch
    if type(switch) == "table" and switch.IsShown and switch:IsShown() then
        add(switch.buy)
        add(switch.make)
    end
    return out
end

-- The counts of a chosen item of the History tab: "<number> <word> (<note>)" each.
local function CountTexts(cells)
    local out = {}
    for i, cell in ipairs(cells or {}) do
        local note = Plain(cell.note)
        if note ~= "" and not note:find("^%(") then note = "(" .. note .. ")" end
        out[i] = Plain(cell.number) .. " " .. Plain(cell.word) .. (note ~= "" and " " .. note or "")
    end
    return out
end

-- A row as text. A step is "step <number> | <title> | <tag> | <sub-line> |
-- <amount>", a chips row "chips | <text> [<tag, or ok>] ; ...", an actions row
-- "actions | [<button>] ...", a frame's head "group | <title> | <total>", a
-- recipe of the Other recipes panel "pick | <name> | <sub-line> | <right> |
-- <right2>" (the empty ones left out), a recipe of the Profit tab "entry |
-- <name>, a star when its tooltip has notes | <x its number in the order> |
-- <money> | ...", a row of a reagent table with a max price "cols | <name>
-- [<tag>] {BUY|Make} | <have> | <buy> | <price> | <max price>" (of an item in the
-- shopping order "<name> | <for 1> | <for n> | <price>", of its total "<name> |
-- <need> | <have> | <buy> | <price> | <max price>"): the switch only
-- where there is one, the part in use in capitals; a value in a box as
-- "[<price>]"; the small line under a value in brackets after it, "(indent
-- <n>)" at the end, a recipe of the shopping order "picked | <name> | <tag> | x<number>
-- | <each> | <what it loses> | <what to learn first> | <sub-line>  [Remove]" ("(grey)" behind the name
-- of a recipe not learned, there as in an entry), a line with badges (a Shopping note)
-- "line | <text> [1][2]<text after them>", from their descriptors (a badge
-- is a frame of its own, not a text of the row), the counts of the History tab
-- "cells | <number> <word> (<note>) | ..."; any other row its texts as
-- drawn, left to right (its descriptor's when the client gives no regions).
-- Cut texts are marked whatever the kind: the row's own and those on its
-- child frames (ChildFrames).
local TABLES = { order = true, item = true, total = true }   -- the layouts of a reagent table
local function RowLine(index, row)
    local desc = row.desc or {}
    local kind = tostring(desc.kind or "line")
    local parts, cut = {}, {}
    for _, t in ipairs(Texts(row)) do
        parts[#parts + 1] = t.text
        if t.truncated then cut[#cut + 1] = t.text end
    end
    for _, child in ipairs(ChildFrames(row)) do
        for _, t in ipairs(Texts(child)) do
            if t.truncated then cut[#cut + 1] = t.text end
        end
    end
    local head = kind
    if kind == "step" then
        head = "step " .. Plain(desc.badge and desc.badge.text)
        parts = { Plain(desc.text), Plain(desc.tag), Plain(desc.sub), Plain(desc.amount) }
    elseif kind == "entry" then
        parts = { Plain(desc.text) .. (IsGrey(row) and " (grey)" or "") .. (IsFaded(row) and " (hidden)" or "")
            .. (desc.mark and " *" or "") }
        if desc.suffix then parts[#parts + 1] = Plain(desc.suffix) end
        for _, cell in ipairs(desc.cells or {}) do
            parts[#parts + 1] = Plain(type(cell) == "table" and cell.text or cell)
        end
    elseif kind == "cols" and TABLES[desc.layout] then
        parts = { Plain(desc.text) .. ((desc.tag and desc.tag ~= "") and (" [" .. Plain(desc.tag) .. "]") or "") }
        if desc.switch then
            parts[1] = parts[1] .. (desc.switch.way == "make" and " {Buy|MAKE}" or " {BUY|Make}")
        end
        for i, col in ipairs(desc.cols or {}) do
            local value = Plain(col)
            if desc.colBoxes and desc.colBoxes[i] then value = "[" .. value .. "]" end
            if desc.colChecks and desc.colChecks[i] then value = value == "" and "ok" or (value .. " ok") end
            local sub = Plain(desc.colSubs and desc.colSubs[i])
            if sub ~= "" then value = value .. " (" .. sub .. ")" end
            parts[#parts + 1] = value
        end
    elseif kind == "picked" then
        parts = { Plain(desc.text) .. (IsGrey(row) and " (grey)" or "") }
        if desc.tag then parts[#parts + 1] = Plain(desc.tag) end
        if row.stepper and row.stepper:IsShown() then parts[#parts + 1] = "x" .. Plain(row.stepper.box:GetText()) end
        if desc.made then parts[#parts + 1] = Plain(desc.made.text) end
        if desc.info then parts[#parts + 1] = Plain(desc.info) end
        if desc.loss then parts[#parts + 1] = Plain(desc.loss.text) end
        for _, line in ipairs(desc.learn or {}) do parts[#parts + 1] = Plain(line.text) end
        if desc.sub then parts[#parts + 1] = Plain(desc.sub) end
    elseif kind == "cells" then
        parts = CountTexts(desc.cells)
    elseif kind == "pick" then
        parts = {}
        for _, key in ipairs({ "text", "sub", "right", "right2" }) do
            local text = Plain(desc[key])
            if text ~= "" then parts[#parts + 1] = text end
        end
    elseif kind == "chips" then
        local chips = {}
        for _, chip in ipairs(desc.chips or {}) do
            chips[#chips + 1] = Plain(chip.text) .. " [" .. (chip.tag and Plain(chip.tag) or "ok") .. "]"
        end
        parts = { table.concat(chips, " ; ") }
    elseif kind == "actions" then
        local buttons = {}
        for _, spec in ipairs(desc.buttons or {}) do buttons[#buttons + 1] = "[" .. Plain(spec.text) .. "]" end
        parts = { table.concat(buttons, " ") }
    elseif kind == "group" then
        parts = { Plain(desc.text) }
        if desc.right and desc.right ~= "" then parts[2] = Plain(desc.right) end
    elseif kind == "line" and type(desc.badges) == "table" and #desc.badges > 0 and not desc.wrap then
        local badges = {}
        for _, badge in ipairs(desc.badges) do
            badges[#badges + 1] = "[" .. Plain(type(badge) == "table" and badge.text or badge) .. "]"
        end
        parts = {}
        if desc.lead then parts[#parts + 1] = Plain(desc.lead) end
        parts[#parts + 1] = Plain(desc.text) .. " " .. table.concat(badges) .. Plain(desc.after)
        if desc.right and desc.right ~= "" then parts[#parts + 1] = Plain(desc.right) end
    elseif #parts == 0 then
        if desc.lead then parts[#parts + 1] = Plain(desc.lead) end
        if desc.text and desc.text ~= "" then parts[#parts + 1] = Plain(desc.text) end
        for _, col in ipairs(desc.cols or {}) do
            if col ~= "" then parts[#parts + 1] = Plain(col) end
        end
        if desc.right and desc.right ~= "" then parts[#parts + 1] = Plain(desc.right) end
    end
    local line = string.format("  [%d] %s h=%s | %s", index, head,
        tostring(row.GetHeight and Round(row:GetHeight() or 0) or "?"), table.concat(parts, " | "))
    for _, key in ipairs({ "button", "button2" }) do
        local button = row[key]
        if type(button) == "table" and button.IsShown and button:IsShown() then
            line = line .. "  [" .. Plain(button:GetText()) .. "]"
        end
    end
    if desc.open or (kind == "group" and desc.toggle == "open") then line = line .. "  (opened)" end
    if kind == "picked" and desc.toggle == "closed" then line = line .. "  (folded)" end
    if kind == "entry" and desc.selected then line = line .. "  (chosen)" end
    if kind == "picked" and desc.action then line = line .. "  [" .. Plain(desc.action.text) .. "]" end
    if kind == "picked" and desc.update then line = line .. "  [" .. Plain(desc.update.text) .. "]" end
    if kind == "cols" and TABLES[desc.layout] and (desc.indent or 0) > 0 then
        line = line .. "  (indent " .. desc.indent .. ")"
    end
    for _, text in ipairs(cut) do
        line = line .. "  TRUNC:\"" .. text .. "\""
    end
    return line
end

local function TooltipLines()
    local out = {}
    local tip = _G.GameTooltip
    if type(tip) ~= "table" or not tip.IsShown or not tip:IsShown() then return out end
    local count = tip.NumLines and tip:NumLines() or 0
    for i = 1, tonumber(count) or 0 do
        local left, right = _G["GameTooltipTextLeft" .. i], _G["GameTooltipTextRight" .. i]
        local text = left and Plain(left:GetText()) or ""
        local other = right and right.IsShown and right:IsShown() and Plain(right:GetText()) or ""
        if text ~= "" or other ~= "" then
            out[#out + 1] = text .. (other ~= "" and ("  ||  " .. other) or "")
        end
    end
    if #out == 0 then out[1] = "(shown; its lines could not be read)" end
    return out
end

-- The run ----------------------------------------------------------------------

local function Rows(window)
    return window.list and window.list.rows or {}
end

-- A run of the Crafts tab: the row of a step (a click opens it).
local function IsRunRow(row)
    local d = row.desc
    return d ~= nil and d.kind == "step" and d.stage ~= nil and d.onClick ~= nil
end

local function RunRows(window)
    local out = {}
    for _, row in ipairs(Rows(window)) do
        if IsRunRow(row) then out[#out + 1] = row end
    end
    return out
end

local function RunScript(frame, script, ...)
    local fn = frame.GetScript and frame:GetScript(script)
    if fn then fn(frame, ...) end
    return fn ~= nil
end

local function Add(self, ...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    self.run.lines[#self.run.lines + 1] = table.concat(parts, " ")
end

local function Status(self, text)
    if self.opts.onStatus then self.opts.onStatus(text) end
end

-- The Profit tab's session states by profession (window.profitUis, and the
-- shown one under window.profitUiKey): the tables themselves.
local function ProfitUiTables(window)
    local out = {}
    for key, ui in pairs(window.profitUis or {}) do out[key] = ui end
    if window.profitUi then out[window.profitUiKey or ""] = window.profitUi end
    return out
end

-- Every one of them as a copy.
local function ProfitUiSnapshot(window)
    local out = {}
    for key, ui in pairs(ProfitUiTables(window)) do
        out[key] = { sel = ui.sel, n = ui.n, last = ui.last, ordered = ui.ordered, search = ui.search,
            ways = CopyWays(ui.ways), folds = Copy(ui.folds) }
    end
    return out
end

-- Every profession's state back as found, in place (a state the walk made
-- is a fresh one again): the chosen recipe and its number, the ways of its
-- reagents, the folds; no price box, and no column widths held for a switch
-- the walk clicked.
local function PutProfitUiBack(self)
    -- (An open price box gives up the keyboard, which closes it with nothing
    -- taken, also while the window is hidden and nothing is drawn.)
    local panel = self.window.profitPanel
    for _, list in pairs(panel and { panel.list, panel.outcomes } or {}) do
        if list.EditingCell and list:EditingCell() then list.editBox:ClearFocus() end
    end
    if panel then panel.held = nil end
    for key, ui in pairs(ProfitUiTables(self.window)) do
        local found = self.before.profitUis[key] or {}
        ui.editing, ui.editingText, ui.priceError = nil, nil, nil
        ui.sel, ui.ordered, ui.search = found.sel, found.ordered, found.search
        ui.n, ui.last = found.n or 1, found.last or 1
        ui.ways, ui.folds = CopyWays(found.ways), Copy(found.folds)
    end
end

-- The player's shopping order back in its place, when the walk had set it
-- aside. (The order's functions never change a saved table in place.)
local function PutOrderBack(self)
    local aside = self.orderAside
    if not aside then return end
    self.orderAside = nil
    self.addon.CharStore:Profession(aside.key).profitOrder = aside.order
end

-- The recipes the player has hidden, and whether they are shown, when the walk had changed that.
-- (Hidden.lua changes no saved table in place.)
local function PutHiddenBack(self)
    local aside = self.hiddenAside
    if not aside then return end
    self.hiddenAside = nil
    self.addon.CharStore:Profession(aside.key).hiddenRecipes = aside.recipes
    self.addon.ProfitHidden:Show(aside.key, aside.shown)
end

-- "Sell to", the least profit, the sort and the button "Unlearned" written back directly (they are saved settings);
-- the judgement is asked for again when the mode changed.
local function PutProfitSettingsBack(self)
    local addon, before = self.addon, self.before
    local profit = addon.db.profile.profit
    if type(profit) ~= "table" or not before.profit then return end
    local changed = profit.mode ~= before.profit.mode
    profit.mode, profit.sort, profit.minLeave = before.profit.mode, before.profit.sort, before.profit.minLeave
    profit.reversed, profit.unlearned = before.profit.reversed, before.profit.unlearned
    if changed and addon.Profit and addon.Profit.Invalidate then addon.Profit:Invalidate() end
end

-- The History tab's session state as found (none when it was never drawn), and its sort.
local function PutHistoryBack(self)
    local found, window = self.before.historyUi, self.window
    if not found then
        window.historyUi = nil
    else
        local ui = window.historyUi or {}
        ui.sel, ui.view, ui.search = found.sel, found.view, found.search
        window.historyUi = ui
    end
    local settings, sort = self.addon.db.profile.history, self.before.historySort
    if type(settings) == "table" and sort then settings.sort, settings.reversed = sort.sort, sort.reversed end
end

local TAB_NAMES = { path = "Crafts", shopping = "Shopping", profit = "Profit", history = "History" }

-- Put the window in a known state: nothing hovered, nothing opened, no
-- Other recipes panel, the Profit tab as found, the tab and More options as
-- asked; the Shopping tab on the leveling list where there are both.
-- (Recipe details is closed when the walk opened it; shown before the
-- walk, it stays.) Says whether that tab is the one shown: the Crafts tab
-- is not there at the profession's cap, the Profit tab only on WoW Forever.
local function Base(self, tab, advanced)
    local addon, window = self.addon, self.window
    if self.hovered then
        RunScript(self.hovered, "OnLeave")
        self.hovered = nil
    end
    if _G.GameTooltip and _G.GameTooltip.Hide then _G.GameTooltip:Hide() end
    if self.detailsOpened and addon.RecipeDetails then
        addon.RecipeDetails:Hide()
        self.detailsOpened = false
    end
    local other = OtherPanel(addon)
    if other and other:ShownFrom() then other:Hide() end
    for key in pairs(window.expanded) do window.expanded[key] = nil end
    PutOrderBack(self)
    PutHiddenBack(self)
    PutProfitSettingsBack(self)
    PutProfitUiBack(self)
    for _, ui in pairs(ProfitUiTables(window)) do ui.search = nil end   -- (the whole list)
    if (addon.db.profile.showAdvanced and true or false) ~= (advanced and true or false) then
        window:OnMoreOptions()
    end
    window.shoppingView = "leveling"   -- (the order has its own scene)
    window.orderFolds = {}
    window:SelectTab(tab)
    -- (The window has not every tab in every state: said when the scene is skipped.)
    self.noTab = window.tab ~= tab and "no " .. (TAB_NAMES[tab] or tab) .. " tab here" or nil
    return window.tab == tab
end

local function ScrollToEnd(window)
    local frame = window.list and window.list.frame
    local range = frame and frame.GetVerticalScrollRange and frame:GetVerticalScrollRange() or 0
    if not range or range <= 1 then return false end
    frame:SetVerticalScroll(range)
    return true
end

local function OpenRun(self, index)
    local row = RunRows(self.window)[index]
    if not row then return false end
    RunScript(row, "OnClick", "LeftButton")
    return true
end

-- The button of an opened step's actions row whose label starts with
-- `label`, or nil.
local function ActionButton(window, label)
    for _, row in ipairs(Rows(window)) do
        local d = row.desc
        if d and d.kind == "actions" and type(row.buttons) == "table" then
            for i, spec in ipairs(d.buttons or {}) do
                local text = tostring(spec.text or "")
                if text:sub(1, #label) == label and type(row.buttons[i]) == "table" then
                    return row.buttons[i]
                end
            end
        end
    end
    return nil
end

local function Hover(self, pick)
    for _, row in ipairs(Rows(self.window)) do
        local d = row.desc or {}
        local hasTip = d.itemId ~= nil or type(d.tooltip) == "function" or (type(d.tooltip) == "table" and #d.tooltip > 0)
        if hasTip and (not pick or pick(row)) and RunScript(row, "OnEnter") then
            self.hovered = row
            return true
        end
    end
    return false
end

-- What a walk runs, set by Checks.lua: names of scenes, exact or the start of one ending in
-- "*". The name a scene is declared with counts, also where its setup gives it another. A
-- scene that is not named is not set up and not mentioned in the report.
Walk.RUN = { "as-found" }
Walk.SMALL = {}      -- the same, once more at the window's smallest size: shot as "<scene>-small"
Walk.FEATURES = {}   -- what is checked (see Checks.lua)

-- What is added to the report after the last scene:
--   times    how long the Profit tab takes to judge: measured 2026-12-24 (37 to 42 ms)
--   profit   the text of "/lp diag profit": most of a report's size
--   disenchant  the text of "/lp diag profit disenchant"
--   sales    the text of "/lp diag sales": what the history has recorded
--   plans    what the leveling planner plans from, every profession (Plans.lua): worked out
--            after the last view, which takes some seconds; kept in LPShotsDB.run.plans
Walk.EXTRAS = { times = false, profit = false, disenchant = false, sales = false, plans = false }
local EXTRAS = { "times", "profit", "disenchant", "sales", "plans" }   -- in the order they are written

-- Each scene sets its view up and says whether there is something to shoot.
-- `late` (optional) runs once the view has settled and may still say no.
-- `setup` returns: something to shoot, another name for it, why not; `late`:
-- something to shoot, why not.
local SCENES = {
    { name = "as-found", setup = function() return true end },
    { name = "crafts", setup = function(self) return Base(self, "path", false) end },
}
for i = 1, MAX_OPEN do
    SCENES[#SCENES + 1] = { name = "crafts-open-" .. i, setup = function(self)
        if not Base(self, "path", false) then return false end
        return OpenRun(self, i)
    end }
end
SCENES[#SCENES + 1] = { name = "crafts-hover", setup = function(self)
    if not Base(self, "path", false) then return false end
    return Hover(self, IsRunRow)
end }
-- "Recipe details" is a button of an opened step's actions row.
SCENES[#SCENES + 1] = { name = "recipe-details", setup = function(self)
    if not Base(self, "path", false) then return false end
    if not OpenRun(self, 1) then return false end
    local button = ActionButton(self.window, DETAILS_BUTTON)
    if not button then return false end
    RunScript(button, "OnClick", "LeftButton")
    self.detailsOpened = not self.before.detailsShown
    return true
end }
-- The Other recipes panel: the first step that has other recipes opened
-- (one after the other until a step shows the button) and its "Other
-- recipes (N)" pressed. Checked again once the view has settled: the panel
-- draws its rows when it shows, and their icons with the items' data.
SCENES[#SCENES + 1] = { name = "other-recipes",
    setup = function(self)
        if not Base(self, "path", false) then return false end
        local other = OtherPanel(self.addon)
        if not other then return false end
        for i = 1, #RunRows(self.window) do
            OpenRun(self, i)
            local button = ActionButton(self.window, OTHER_BUTTON)
            if button then
                RunScript(button, "OnClick", "LeftButton")
                return other:ShownFrom() ~= nil
            end
        end
        return false
    end,
    late = function(self)
        local other = OtherPanel(self.addon)
        return other ~= nil and other:ShownFrom() ~= nil
    end }
-- The end of a list: scrolled only after the view has settled, because the
-- client works out how far a list scrolls a frame after it was drawn.
SCENES[#SCENES + 1] = { name = "crafts-bottom",
    setup = function(self) return Base(self, "path", false) end,
    late = function(self) return ScrollToEnd(self.window) end }
-- The leveling list. At the profession's cap the tab has none: it is the
-- shopping order, which has scenes of its own, or a line saying it is empty.
local function LevelingList(self, advanced)
    return Base(self, "shopping", advanced) and not self.window.orderShown
end
SCENES[#SCENES + 1] = { name = "shopping", setup = function(self) return LevelingList(self, false) end }
SCENES[#SCENES + 1] = { name = "shopping-hover", setup = function(self)
    if not LevelingList(self, false) then return false end
    return Hover(self)
end }
SCENES[#SCENES + 1] = { name = "shopping-bottom",
    setup = function(self) return LevelingList(self, false) end,
    late = function(self) return ScrollToEnd(self.window) end }
SCENES[#SCENES + 1] = { name = "crafts-more", setup = function(self) return Base(self, "path", true) end }
SCENES[#SCENES + 1] = { name = "shopping-more", setup = function(self) return LevelingList(self, true) end }
for i = 2, #SCENES do SCENES[i].leveling = true end   -- (all so far but "as-found")

-- The Profit tab (only where it is shown). Each scene starts from the state
-- the walk found (Base) and changes at most the chosen recipe, the folds, the
-- sort, "Sell to", Min profit, the session's number of crafts and ways of a
-- reagent, or opens a price box; Base and Restore put them back.
local function ProfitBase(self)
    return Base(self, "profit", false) and self.addon.ProfitTab ~= nil
end

-- The recipe rows of the list, in order.
local function EntryRows(window)
    local out = {}
    for _, row in ipairs(Rows(window)) do
        if row.desc and row.desc.kind == "entry" then out[#out + 1] = row end
    end
    return out
end

-- The list's recipes that leave Min profit: those before its fold.
local function OnTop(window)
    local count = 0
    for _, row in ipairs(Rows(window)) do
        local d = row.desc or {}
        if d.fold then break end
        if d.kind == "entry" then count = count + 1 end
    end
    return count
end

-- A scene that needs a recipe: with none that leaves the player's Min profit,
-- the list is drawn without one (Base and Restore put the amount back).
local function WithRecipes(self)
    local profit = self.addon.db.profile.profit
    if OnTop(self.window) == 0 and type(profit) == "table" then
        profit.minLeave = 0
        self.window:RenderTab()
    end
    return true
end
local function RecipeBase(self) return ProfitBase(self) and WithRecipes(self) end

-- Recipes chosen one after the other, by a click on their rows, until `visit()`
-- says yes: the one chosen already, then those drawn from the top. At most
-- `most` recipes. Says whether one was found.
local function FindRecipe(window, most, visit)
    local tried = {}
    local function NextRow()
        for _, row in ipairs(EntryRows(window)) do
            if not tried[row.desc.recipeId] then return row end
        end
    end
    if window.profitPanel.data then
        tried[window.profitUi.sel] = true
        most = most - 1
        if visit() then return true end
    end
    for _ = 1, most do
        local row = NextRow()
        if not row then return false end
        tried[row.desc.recipeId] = true
        RunScript(row, "OnClick", "LeftButton")
        if visit() then return true end
    end
    return false
end

SCENES[#SCENES + 1] = { name = "profit", setup = function(self) return ProfitBase(self) end }
-- The second recipe of the list, chosen (the first when the second is).
SCENES[#SCENES + 1] = { name = "profit-2", setup = function(self)
    if not RecipeBase(self) then return false end
    local rows = EntryRows(self.window)
    if #rows < 2 then return false end
    local row = rows[2].desc.selected and rows[1] or rows[2]
    return RunScript(row, "OnClick", "LeftButton")
end }
-- Every fold of the list open (skipped for a list without folds).
SCENES[#SCENES + 1] = { name = "profit-folds", setup = function(self)
    if not ProfitBase(self) then return false end
    local found = false
    for _ = 1, 8 do
        local closed
        for _, row in ipairs(Rows(self.window)) do
            local d = row.desc or {}
            if d.kind == "group" and d.fold then
                found = true
                if d.toggle ~= "open" then closed = d break end
            end
        end
        if not closed then break end
        closed.onClick()
    end
    return found
end }
-- A click on the title "Cost" (the saved sort, put back).
SCENES[#SCENES + 1] = { name = "profit-cost", setup = function(self)
    if not RecipeBase(self) then return false end
    local head = self.window.profitHead
    if not (head and head:IsShown()) then return false end
    for _, cell in ipairs(head.titles.cells) do
        if cell:IsShown() and cell.column and cell.column.key == "cost" then
            return RunScript(cell, "OnClick", "LeftButton")
        end
    end
    return false
end }
-- The other way of selling than the player's: auction for a player who sells
-- to a vendor, else vendor (then shot as profit-vendor).
SCENES[#SCENES + 1] = { name = "profit-auction", setup = function(self)
    if not ProfitBase(self) then return false end
    local profit = self.addon.db.profile.profit
    if type(profit) ~= "table" then return false end
    local other = (profit.mode == "auction") and "vendor" or "auction"
    self.addon.ProfitTab:OnMode(self.window, other)
    return true, "profit-" .. other
end, late = WithRecipes }
-- What the search box finds for a word of the shown list's first recipe, typed key by key.
SCENES[#SCENES + 1] = { name = "profit-search", setup = function(self)
    if not RecipeBase(self) then return false end
    local window = self.window
    local find = window.profitHead and window.profitHead.find
    local data = window.profitPanel.data
    local word = find and data and tostring(data.name):match("%a+")
    if not word then return false end
    local text = word:lower():sub(1, 5)
    find.frame:SetFocus()
    for i = 1, #text do
        find:SetText(text:sub(1, i))
        self.addon.ProfitTab:OnFind(window, text:sub(1, i))
    end
    local rows = 0
    for _, row in ipairs(Rows(window)) do if row.desc.recipeId then rows = rows + 1 end end
    self.sceneLines = { string.format("search: \"%s\" finds %d recipes, keyboard kept: %s", text, rows,
        find.frame:HasFocus() and "yes" or "NO") }
    find:ClearFocus()
    return true
end }
-- 50 crafts of the chosen recipe: the session's number alone, nothing pressed
-- (the number of a recipe in the order is saved only by the button).
SCENES[#SCENES + 1] = { name = "profit-50", setup = function(self)
    if not RecipeBase(self) then return false end
    local window = self.window
    local panel, ui = window.profitPanel, window.profitUi
    if not (panel and panel.data and ui) then return false end
    ui.n, ui.last = 50, 50
    window:RenderTab()
    return true
end }

-- The rows of the chosen recipe's reagents with a Buy / Make switch.
local function SwitchRows(window)
    local out = {}
    for _, row in ipairs(window.profitPanel.data and window.profitPanel.list.rows or {}) do
        if row.desc.switch and row.switch and row.switch:IsShown() then out[#out + 1] = row end
    end
    return out
end

-- The first recipe that has a switch, is not in the shopping order (whose ways
-- are saved) and passes `also` (optional), chosen: FindRecipe among 15.
local function ChooseSwitch(self, also)
    if not RecipeBase(self) then return false end
    local window, order = self.window, self.addon.ProfitOrder
    local key = window:ProfitProfession()
    if not (key and order) then return false end
    return FindRecipe(window, 15, function()
        return not order:Find(key, window.profitUi.sel) and #SwitchRows(window) > 0 and (not also or also(window))
    end)
end

-- The part of a switch that is not in use, clicked as the player would. The
-- report says how far the switch and the panel moved by it: they should not.
-- Clicked and measured only once the view has settled, or what the client
-- still places after the recipe was chosen would read as the click's doing.
-- (The tab draws a switch's click at once.)
SCENES[#SCENES + 1] = { name = "profit-switch", setup = function(self)
    if not ChooseSwitch(self) then return false, nil, "no recipe with a Buy / Make switch" end
    return true
end, late = function(self)
    local window = self.window
    local row = SwitchRows(window)[1]
    if not row then return false, "the switch is gone" end
    local itemId, to = row.desc.itemId, row.desc.switch.way == "make" and "buy" or "make"
    local line = "switch: " .. Plain(row.desc.text) .. (to == "make" and " Buy -> Make" or " Make -> Buy")
    local left, top = Corner(row.switch)
    local _, panelTop = Corner(window.profitPanel)
    RunScript(row.switch[to], "OnClick", "LeftButton")

    local now
    for _, other in ipairs(SwitchRows(window)) do
        if other.desc.itemId == itemId then now = other end
    end
    if not (now and now.desc.switch.way == to) then line = line .. " (NOT switched)" end
    local moved, panelMoved = "not measured", "not measured"
    local newLeft, newTop = Corner(now and now.switch)
    if left and newLeft then
        local x, y = Round(newLeft - left), Round(top - newTop)
        moved = (x == 0 and y == 0) and "no" or string.format("%d px sideways, %d px down", x, y)
    end
    local _, newPanelTop = Corner(window.profitPanel)
    if panelTop and newPanelTop then
        local y = Round(panelTop - newPanelTop)
        panelMoved = y == 0 and "no" or y .. " px"
    end
    self.sceneLines = { line, "switch moved: " .. moved, "panel top moved: " .. panelMoved }
    return true
end }

-- A dear reagent widens the money columns: the room left to a name with a switch.
local DEAR = 10000   -- copper
SCENES[#SCENES + 1] = { name = "profit-dear", setup = function(self)
    local found = ChooseSwitch(self, function(window)
        local switches = SwitchRows(window)
        for _, row in ipairs(window.profitPanel.list.rows) do
            if (row.desc.price or 0) >= DEAR and (#switches > 1 or row ~= switches[1]) then return true end
        end
        return false
    end)
    if not found then return false, nil, "no recipe with a switch beside a price of 1g or more" end
    local below = false
    for _, row in ipairs(SwitchRows(self.window)) do below = below or row.switchBelow == true end
    self.sceneLines = { "switch below the name: " .. (below and "yes" or "no") }
    return true
end }

-- Copper of a text like "1g 17c".
local function Copper(text)
    local sum = 0
    for n, unit in tostring(text):gmatch("(%d+)([gsc])") do
        sum = sum + tonumber(n) * (unit == "g" and 10000 or unit == "s" and 100 or 1)
    end
    return sum
end

local function MoneyText(copper)
    local Report = Addon() and Addon().ProfitReport
    return Report and Report.Money(copper) or (copper .. "c")
end

-- The Max price cells of the Profit tab's panel, joined; "-" for none.
local function MaxPrices(window)
    local panel, out = window.profitPanel, {}
    if panel and panel.data then
        for _, row in ipairs(panel.list.rows) do
            local text = Plain(row.desc.cols and row.desc.cols[4])
            if text ~= "" then out[#out + 1] = text end
        end
    end
    return #out > 0 and table.concat(out, " / ") or "-"
end

-- An amount typed into the Min profit boxes, key by key as the player's keys
-- arrive, each timed. The tab draws it itself once the typing rests (0.3 s, a
-- timer of its own): ReadMinProfit runs after that and reports.
local function TypeMinProfit(self, gold, silver, copper)
    if not ProfitBase(self) then return false end
    local window, profit = self.window, self.addon.db.profile.profit
    local money = window.profitHead and window.profitHead.minBox
    if not (money and money.gold and type(profit) == "table") then return false end
    local before = MaxPrices(window)
    local clock = _G.debugprofilestop
    local keys, slowest, kept = 0, 0, true
    for _, part in ipairs({ { "gold", gold }, { "silver", silver }, { "copper", copper } }) do
        local box, text = money[part[1]], tostring(part[2])
        box:SetFocus()
        for i = 1, #text do
            local from = clock and clock()
            box:SetText(text:sub(1, i))
            RunScript(box, "OnTextChanged", true)   -- (a text set by code is not the player's)
            if from then slowest = math.max(slowest, clock() - from) end
            keys = keys + 1
            kept = kept and box:HasFocus()
        end
        kept = kept and box:HasFocus()
        box:ClearFocus()
    end
    self.typed = {
        gold = gold, silver = silver, copper = copper, before = before, kept = kept,
        keys = keys, slowest = clock and slowest,
    }
    return true
end

-- The report's lines about the amount typed: whether what is saved is what was
-- typed, how long the slowest key took, whether the box kept the keyboard,
-- whether the tab's timer drew it, the max prices before and after, and whether
-- a craft of the chosen recipe bought at its max prices leaves the amount.
local function ReadMinProfit(self)
    local window, profit, typed = self.window, self.addon.db.profile.profit, self.typed
    local wanted = typed.gold * 10000 + typed.silver * 100 + typed.copper
    local after = MaxPrices(window)
    local lines = {
        string.format("typed: %dg %ds %dc, saved %sc: %s", typed.gold, typed.silver, typed.copper,
            tostring(profit.minLeave), profit.minLeave == wanted and "ok" or "WRONG"),
        "keys: " .. typed.keys .. (typed.slowest and string.format(", slowest %.0f ms", typed.slowest) or ", not timed"),
        "keyboard kept: " .. (typed.kept and "yes" or "NO"),
        "redrawn by the tab's timer: " .. (window.minTyped == nil and "yes" or "NO (still waiting)"),
        "max prices: " .. typed.before .. " -> " .. after .. (typed.before == after and ": same" or ""),
    }
    local panel = window.profitPanel
    if panel and panel.data then
        local sum
        for _, box in ipairs(panel.sums.boxes) do
            for _, note in ipairs(box.frame:IsShown() and box.notes or {}) do
                if note.label:IsShown() and Plain(note.label:GetText()) == "at max prices" then
                    sum = Plain(note.amount:GetText())
                end
            end
        end
        if sum then
            local least = wanted * panel.data.n
            lines[#lines + 1] = string.format("at max prices: leaves %s, Min profit %s: %s", sum, MoneyText(least),
                (sum:sub(1, 1) ~= "-" and Copper(sum) >= least) and "ok" or "WRONG")
        else
            lines[#lines + 1] = "at max prices: no sum (" .. (panel.data.note or "no note") .. ")"
        end
    else
        lines[#lines + 1] = "no recipe shown"
    end
    self.sceneLines = lines
    return true
end

for _, amount in ipairs({ { "10s", 0, 10, 0 }, { "1g-2s-3c", 1, 2, 3 }, { "widest", 9999, 99, 99 } }) do
    SCENES[#SCENES + 1] = { name = "profit-min-" .. amount[1], setup = function(self)
        return TypeMinProfit(self, amount[2], amount[3], amount[4])
    end, late = ReadMinProfit }
end

-- No Min profit, typed the same way: recipes on top of the list, for a player
-- whose own amount nothing reaches.
SCENES[#SCENES + 1] = { name = "profit-reached", setup = function(self)
    return TypeMinProfit(self, 0, 0, 0)
end, late = function(self)
    if OnTop(self.window) == 0 then
        return false, self.window.minTyped and "the tab did not draw what was typed" or "nothing earns"
    end
    return ReadMinProfit(self)
end }

-- The box of a price of the player's own, over the first reagent that offers
-- it, shown with its commit taken away: Enter (the player's, meant for the
-- chat) only closes it. It keeps the keyboard, as a box that loses it closes;
-- the next scene closes it.
SCENES[#SCENES + 1] = { name = "profit-price-box", setup = function(self)
    if not RecipeBase(self) then return false end
    local panel = self.window.profitPanel
    if not (panel and panel:IsShown()) then return false end
    for _, row in ipairs(panel.list.rows) do
        local spec = row.desc.itemId and row.desc.colButtons and row.desc.colButtons[3]
        if spec and spec.onClick and row.colButtons and row.colButtons[3] then
            RunScript(row.colButtons[3], "OnClick", "LeftButton")
            -- What Enter calls, and what a redraw would open the box again by.
            panel.list.editCommit = nil
            self.window.profitUi.editing = nil
            return panel.list:EditingCell() ~= nil
        end
    end
    return false
end }
SCENES[#SCENES + 1] = { name = "profit-bottom",
    setup = function(self) return RecipeBase(self) end,
    late = function(self) return ScrollToEnd(self.window) end }
-- The recipes not learned: the button turned on (Base and Restore put it back), then,
-- once they are judged, the first grey recipe of the list chosen.
local function UnlearnedBase(self)
    if not ProfitBase(self) then return false end
    local window, head = self.window, self.window.profitHead
    if not (head and head.unlearned and self.addon.ProfitTab.OnUnlearned) then
        return false, nil, "no button for recipes not learned"
    end
    if not self.addon.db.profile.profit.unlearned then self.addon.ProfitTab:OnUnlearned(window) end
    return true
end

-- The grey recipes of the list, by id. With none at the player's Min profit, the list is
-- drawn without one.
local function GreyRecipes(self)
    local window = self.window
    local function Find()
        local ids = {}
        for _, row in ipairs(EntryRows(window)) do
            if IsGrey(row) then ids[#ids + 1] = row.desc.recipeId end
        end
        return ids
    end
    local ids, profit = Find(), self.addon.db.profile.profit
    if #ids == 0 and type(profit) == "table" then
        profit.minLeave = 0
        window:RenderTab()
        ids = Find()
    end
    return ids
end

local NO_GREY = "no recipe not learned in the list"

SCENES[#SCENES + 1] = { name = "profit-unlearned", setup = UnlearnedBase, late = function(self)
    local id = GreyRecipes(self)[1]
    for _, row in ipairs(EntryRows(self.window)) do
        if row.desc.recipeId == id then return RunScript(row, "OnClick", "LeftButton") end
    end
    return false, NO_GREY
end }
-- The hidden recipes shown, the first of them chosen. A player who has none hidden gets the
-- chosen one hidden for this view. Those he has not learned need his button "Unlearned" on,
-- those under his Min profit a list without one (Base and Restore put both back).
SCENES[#SCENES + 1] = { name = "profit-hidden", setup = function(self)
    if not ProfitBase(self) then return false end
    local window, addon = self.window, self.addon
    local Hidden, head, panel = addon.ProfitHidden, window.profitHead, window.profitPanel
    if not (Hidden and head and head.hidden and panel.hide) then return false, nil, "no button for hidden recipes" end
    local key = window.profitUiKey
    self.hiddenAside = { key = key, recipes = addon.CharStore:Profession(key).hiddenRecipes, shown = Hidden:Shown(key) }
    if not head.hidden:IsShown() then RunScript(panel.hide, "OnClick", "LeftButton") end
    if not Hidden:Shown(key) then RunScript(head.hidden, "OnClick", "LeftButton") end
    local hidden, profit = window.profitState and window.profitState.hidden, addon.db.profile.profit
    if hidden and hidden.count > 0 and hidden.toLearn == hidden.count and not profit.unlearned
            and addon.ProfitTab.OnUnlearned then
        addon.ProfitTab:OnUnlearned(window)
    end
    return true
end, late = function(self)
    local window, profit = self.window, self.addon.db.profile.profit
    local function Choose()
        for _, row in ipairs(EntryRows(window)) do
            if IsFaded(row) then return RunScript(row, "OnClick", "LeftButton") end
        end
    end
    if Choose() then return true end
    if type(profit) == "table" then
        profit.minLeave = 0
        window:RenderTab()
    end
    if Choose() then return true end
    return false, "no hidden recipe in the list"
end }

-- "Sell to" Disenchant, pressed as the player would (Base and Restore put it back).
local function DisenchantBase(self)
    if not ProfitBase(self) then return false end
    local head = self.window.profitHead
    if not (head and head.sell and head.sell.buttons.disenchant) then return false, nil, "no button Disenchant" end
    self.addon.ProfitTab:OnMode(self.window, "disenchant")
    return true
end

-- The first listed recipe whose panel says what it disenchants into, chosen. With none at
-- the player's Min profit, the list is drawn without one.
SCENES[#SCENES + 1] = { name = "profit-disenchant", setup = DisenchantBase, late = function(self)
    WithRecipes(self)
    local window = self.window
    local found = FindRecipe(window, 15, function()
        local data = window.profitPanel.data
        return data ~= nil and data.outcomes ~= nil
    end)
    return found, not found and "no listed recipe says what it disenchants into" or nil
end }

-- The rows the list leaves out for having nothing to disenchant, those he has hidden and
-- not shown aside, by name.
local function LeftOut(window)
    local state, out = window.profitState, {}
    local hidden = state and state.hidden
    for _, row in ipairs(state and state.result and state.result.rows or {}) do
        local reason = row.reason
        if reason and reason.kind == "noDisenchant" and not row.orderOnly
                and not (hidden and hidden.ids[row.recipe.id] and not hidden.shown) then
            out[#out + 1] = row
        end
    end
    table.sort(out, function(a, b) return tostring(a.recipe.name) < tostring(b.recipe.name) end)
    return out
end

-- A recipe left out, found by its name in the search box and chosen.
SCENES[#SCENES + 1] = { name = "profit-disenchant-out", setup = DisenchantBase, late = function(self)
    local window = self.window
    local find = window.profitHead.find
    local row = LeftOut(window)[1]
    if not row then return false, "nothing is left out of the list" end
    local name = tostring(row.recipe.name)
    find:SetText(name:lower())
    self.addon.ProfitTab:OnFind(window, name:lower())
    for _, drawn in ipairs(EntryRows(window)) do
        if drawn.desc.recipeId == row.recipe.id then
            RunScript(drawn, "OnClick", "LeftButton")
            self.sceneLines = { "left out: " .. name }
            return true
        end
    end
    return false, "the search does not show " .. name
end }

-- Where the Profit tab does not exist (another client) these scenes leave no
-- line in the report.
for _, scene in ipairs(SCENES) do
    if scene.name:sub(1, 7) == "profit-" or scene.name == "profit" then scene.profit = true end
end
-- What the history adds to an item's tooltip: of the items with crafted units left the one
-- crafted last (those without a time after the others, then the lower id). The tooltip
-- stands beside the window; Base and Restore hide it. Its lines are Describe's.
local function LastCrafted(addon)
    local state, Of = addon.History:Costs(), addon.HistoryCosts.Of
    local id, facts
    for itemId in pairs(state or {}) do
        local found = Of(state, itemId)
        if found then
            local at, best = found.last or -1, facts and (facts.last or -1)
            if not facts or at > best or (at == best and itemId < id) then id, facts = itemId, found end
        end
    end
    return id, facts
end
local function ShowItemTooltip(self, itemId)
    local tip, frame = _G.GameTooltip, self.window.frame
    tip:SetOwner(frame, "ANCHOR_NONE")
    tip:SetPoint("TOPLEFT", frame, "TOPRIGHT", 2, 0)
    tip:SetHyperlink("item:" .. itemId)
    tip:Show()
end
SCENES[#SCENES + 1] = { name = "history-tooltip", setup = function(self)
    local addon = self.addon
    if not (addon.History and addon.HistoryCosts) then return false, nil, "no history in this build" end
    local id, facts = LastCrafted(addon)
    if not id then return false, nil, "no crafted item with a recorded cost is left" end
    Base(self, self.before.tab, self.before.advanced)
    ShowItemTooltip(self, id)
    self.historyItem = { id = id, facts = facts }
    return true
end, late = function(self)
    local id, facts = self.historyItem.id, self.historyItem.facts
    ShowItemTooltip(self, id)   -- (again: the item's data may have come only now)
    local function Known(value) return value and tostring(Round(value)) or "not known" end
    local lacks = type(facts.lacks) == "number" and tostring(facts.lacks) or facts.lacks and "yes" or "no"
    self.sceneLines = {
        "item: " .. id .. " " .. Plain(self.addon.Client:GetItemInfo(id) or "(no name yet)"),
        string.format("costs: %d crafted left, low %s, high %s, about %s, lacks %s, last %s", facts.n, Known(facts.low),
            Known(facts.high), facts.about and "yes" or "no", lacks,
            facts.last and tostring(date("%Y-%m-%d %H:%M:%S", facts.last)) or "not known"),
        function()   -- (as it stands when it is shot)
            for _, line in ipairs(TooltipLines()) do
                if line == "LazyProf" then return "block: yes" end
            end
            return "block: no"
        end,
    }
    return true
end }
-- The History tab: what was crafted and put up for sale, the story of one item, its crafts
-- and its materials. Each starts with the first item chosen, its listings and no search;
-- what it needs of the list is there only once the history is read, so it presses late.
local NO_HISTORY_ITEMS = "nothing is crafted and put up for sale yet"
local NO_HOUSE = "the game does not say which auction house is yours"
local function HistoryBase(self)
    local addon = self.addon
    if not (addon.History and addon.HistoryTab) then return false, nil, "no history in this build" end
    if not Base(self, "history", false) then return false, nil, "the History tab is not shown" end
    local ui = self.window.historyUi
    ui.sel, ui.view, ui.search = nil, "listings", ""
    self.window:RenderTab(true)
    return true
end

-- -> true when there is an item to show, else false and why not.
local function HistoryItems(self)
    if not self.addon.Client:AuctionHouseKey(false) then return false, NO_HOUSE end
    local held = self.window.historyLedger
    if not (held and held.ledger) then return false, "the history is still being read" end
    if #held.ledger.ids == 0 then return false, NO_HISTORY_ITEMS end
    return true
end

-- One of the buttons over the chosen item's table.
local function ShowTable(self, view)
    local ok, why = HistoryItems(self)
    if not ok then return false, why end
    local panel = self.window.historyPanel
    if not (panel:IsShown() and RunScript(panel.switch.buttons[view], "OnClick", "LeftButton")) then
        return false, "no item is chosen"
    end
    return true
end

SCENES[#SCENES + 1] = { name = "history", setup = HistoryBase, late = function(self)
    local ok, why = HistoryItems(self)
    -- (Without an auction house the tab is one grey line, and with a history that takes too
    -- long it says so: both are worth a picture.)
    if ok or why == NO_HOUSE or (why ~= NO_HISTORY_ITEMS and self.gaveUp.history) then return true end
    return false, why
end }
-- The second item of the list, so that the click is seen to work.
SCENES[#SCENES + 1] = { name = "history-item", setup = HistoryBase, late = function(self)
    local ok, why = HistoryItems(self)
    if not ok then return false, why end
    local rows = EntryRows(self.window)
    local row = rows[2] or rows[1]
    if not (row and RunScript(row, "OnClick", "LeftButton")) then return false, "no item in the list" end
    return true
end }
SCENES[#SCENES + 1] = { name = "history-crafts", setup = HistoryBase,
    late = function(self) return ShowTable(self, "crafts") end }
SCENES[#SCENES + 1] = { name = "history-materials", setup = HistoryBase,
    late = function(self) return ShowTable(self, "materials") end }

-- The shopping order on the Shopping tab (at the profession's cap that tab is
-- the order anyway). No line in the report while the order is empty.
SCENES[#SCENES + 1] = { name = "order", order = true, setup = function(self)
    if not Base(self, "shopping", false) then return false end
    local window = self.window
    window.shoppingView = "order"
    window:SelectTab("shopping")
    return window.orderShown == true
end }

-- An order of the walk's own, filled from the Profit tab as it shows: the player's is
-- set aside (Base and Restore put it back), then recipes are added with the tab's own
-- button, `counts` crafts of each: the chosen one first, then those of the list
-- (FindRecipe), only those of `wanted` when it is given, at the least profit `minLeave`
-- (nil: the player's, or none when no recipe leaves it). The Shopping tab then shows it.
-- False when fewer can be added. FillOrder starts it from the Profit tab as found.
local function AddToOwnOrder(self, counts, minLeave, wanted)
    local addon, window = self.addon, self.window
    if addon.Client.IsMerchantOpen and addon.Client:IsMerchantOpen() then return false, nil, "a merchant is open" end
    local key, order = window:ProfitProfession(), addon.ProfitOrder
    local panel, ui = window.profitPanel, window.profitUi
    if not (key and order and addon.OrderTab and panel and ui) then return false end
    self.orderAside = { key = key, order = addon.CharStore:Profession(key).profitOrder }
    addon.CharStore:Profession(key).profitOrder = nil
    if minLeave then addon.db.profile.profit.minLeave = minLeave end
    window:RenderTab()   -- (the amount may bring a recipe where none was drawn)
    WithRecipes(self)
    FindRecipe(window, wanted and #EntryRows(window) or 11, function()
        if wanted and not wanted[ui.sel] then return false end
        local n = counts[order:Count(key) + 1]
        ui.n, ui.last, ui.ordered = n, n, nil
        window:RenderTab()
        if panel.data and panel.button:IsEnabled() then RunScript(panel.button, "OnClick", "LeftButton") end
        return order:Count(key) >= #counts
    end)
    if order:Count(key) < #counts then
        return false, nil, string.format("%d of %d recipes can be added", order:Count(key), #counts)
    end
    window.shoppingView = "order"
    window:SelectTab("shopping")
    self.sceneLines = { "order filled by the probe, taken away after" }
    return window.orderShown == true
end
local function FillOrder(self, counts, minLeave)
    if not ProfitBase(self) then return false end
    return AddToOwnOrder(self, counts, minLeave)
end
-- One craft of a recipe to disenchant in the walk's own order.
SCENES[#SCENES + 1] = { name = "order-disenchant", profit = true, setup = DisenchantBase, late = function(self)
    local ok, _, why = AddToOwnOrder(self, { 1 })
    return ok, why
end }
SCENES[#SCENES + 1] = { name = "order-50", profit = true, setup = function(self) return FillOrder(self, { 50 }) end }
-- Two recipes that share reagents, with no least profit so that both can be added.
SCENES[#SCENES + 1] = { name = "order-two", profit = true, setup = function(self) return FillOrder(self, { 50, 20 }, 0) end }
SCENES[#SCENES + 1] = { name = "order-two-bottom", profit = true,
    setup = function(self) return FillOrder(self, { 50, 20 }, 0) end,
    late = function(self) return ScrollToEnd(self.window) end }

-- The same order after some crafts: 12 of 50 made of the first recipe, the other finished.
SCENES[#SCENES + 1] = { name = "order-made", profit = true, setup = function(self)
    local ok, name, why = FillOrder(self, { 50, 1 }, 0)
    if not ok then return ok, name, why end
    local window, order = self.window, self.addon.ProfitOrder
    local picks = order:Get(window:ProfitProfession()).picks
    for _ = 1, 12 do order:CountCraft(picks[1].id) end
    order:CountCraft(picks[2].id)
    window:RenderTab()
    return true
end }

-- What the total of the order lists: "<name> <need>, ...".
local function TotalNeeds(window)
    local out = {}
    for _, row in ipairs(Rows(window)) do
        local d = row.desc
        if d.layout == "total" and not d.header then out[#out + 1] = Plain(d.text) .. " " .. Plain(d.cols[1]) end
    end
    return table.concat(out, ", ")
end

-- The part not in use of the last item's first Buy / Make switch, clicked in the probe's
-- own order: the total must follow and the switch stay where it was.
local function OrderSwitch(window, recipeId, itemId)
    local found
    for _, row in ipairs(Rows(window)) do
        local d = row.desc
        if d.switch and row.switch and (itemId == nil or (d.recipeId == recipeId and d.itemId == itemId)) then
            if not found or found.desc.recipeId ~= d.recipeId then found = row end
        end
    end
    return found
end
SCENES[#SCENES + 1] = { name = "order-switch", profit = true, setup = function(self)
    local ok, name, why = FillOrder(self, { 50, 20 }, 0)
    if not ok then return ok, name, why end
    if not OrderSwitch(self.window) then return false, nil, "no material with a Buy / Make switch" end
    return true
end, late = function(self)
    local window = self.window
    local row = OrderSwitch(window)
    if not row then return false, "the switch is gone" end
    local id, itemId, to = row.desc.recipeId, row.desc.itemId, row.desc.switch.way == "make" and "buy" or "make"
    local line = "switch: " .. Plain(row.desc.text) .. (to == "make" and " Buy -> Make" or " Make -> Buy")
    local left, top = Corner(row.switch)
    local before = TotalNeeds(window)
    RunScript(row.switch[to], "OnClick", "LeftButton")
    local now = OrderSwitch(window, id, itemId)
    if not (now and now.desc.switch.way == to) then line = line .. " (NOT switched)" end
    local moved = "not measured"
    local newLeft, newTop = Corner(now and now.switch)
    if left and newLeft then
        local x, y = Round(newLeft - left), Round(top - newTop)
        moved = (x == 0 and y == 0) and "no" or string.format("%d px sideways, %d px down", x, y)
    end
    local after = TotalNeeds(window)
    self.sceneLines = { "order filled by the probe, taken away after", line, "switch moved: " .. moved,
        "total before: " .. before, "total after: " .. after .. (after == before and " (WRONG: the same)" or "") }
    return true
end }

-- A recipe not learned in the walk's own order.
SCENES[#SCENES + 1] = { name = "order-unlearned", profit = true, setup = UnlearnedBase, late = function(self)
    local wanted, any = {}, false
    for _, id in ipairs(GreyRecipes(self)) do wanted[id], any = true, true end
    if not any then return false, NO_GREY end
    local ok, _, why = AddToOwnOrder(self, { 50 }, nil, wanted)
    return ok, why
end }

-- Whether the profession shown has recipes in the shopping order.
local function HasOrder(self)
    local key = self.addon.OrderTab and self.window:ProfitProfession()
    local order = self.addon.ProfitOrder
    return (key and order and order:Count(key) > 0) and true or false
end

-- A row list as report lines: "frames: <count>" and one line per frame
-- (rows sharing a card) "<n> <style> rows <first>-<last>" with " badge
-- <text>" when it has one on the rail; then "rows: <count>, scrolled <offset>
-- of <range>" and one line per row (RowLine).
local function ListLines(self, list)
    local cards = list and list.cards or {}
    Add(self, "frames: " .. #cards)
    for i, card in ipairs(cards) do
        local badge = card.badge and card.badge.text and card.badge.text.GetText and Plain(card.badge.text:GetText()) or ""
        Add(self, string.format("  %d %s rows %s-%s%s", i, tostring(card.style), tostring(card.first), tostring(card.last),
            badge ~= "" and (" badge " .. badge) or ""))
    end
    local frame = list and list.frame
    local rows = list and list.rows or {}
    Add(self, string.format("rows: %d, scrolled %s of %s", #rows,
        tostring(frame and Round(frame:GetVerticalScroll() or 0) or "?"),
        tostring(frame and frame.GetVerticalScrollRange and Round(frame:GetVerticalScrollRange() or 0) or "?")))
    for i, row in ipairs(rows) do
        Add(self, RowLine(i, row))
    end
    -- The box of a price of the player's own, while it is open.
    if list and list.EditingCell then
        local at, col = list:EditingCell()
        if at then
            local row = rows[at]
            Add(self, string.format("price box: row %d (%s), column %d, text \"%s\"", at,
                Plain(row and row.desc.text), col, Plain(list.editBox:GetText())))
        end
    end
end

-- The Profit tab's list in a few words, from the rows drawn: how many recipes
-- leave Min profit, or that none does. While items are loading nothing is said
-- of Min profit, as in the list itself.
local function ListState(window)
    local count = OnTop(window)
    if count > 0 then return count .. " leave Min profit" end
    local head = window.profitState and window.profitState.head
    if head and (head.loading or 0) > 0 then return "loading, nothing yet" end
    for _, row in ipairs(Rows(window)) do
        if (row.desc or {}).note == "none" then return "nothing leaves Min profit" end
    end
    return "no recipe judged"
end

-- What the view shows, as report lines. Returns the crop rectangle: the
-- union of every LazyProf frame and the tooltip (the cropping script adds a
-- margin).
local function Describe(self)
    local window = self.window
    local screenW, screenH = ScreenSize()
    local x1, y1, x2, y2
    local function rect(name, frame)
        local x, y, w, h = PixelRect(frame)
        if not x then return end
        Add(self, string.format("frame: %s px=%d,%d,%d,%d", name, x, y, w, h))
        x1 = math.min(x1 or x, x)
        y1 = math.min(y1 or y, y)
        x2 = math.max(x2 or (x + w), x + w)
        y2 = math.max(y2 or (y + h), y + h)
    end
    rect("LazyProfGuideWindow", window.frame)
    -- The tabs hang under the window's bottom edge.
    for i, button in ipairs(window.tabs and window.tabs.buttons or {}) do
        rect("tab" .. i, button)
    end
    for _, name in ipairs(FRAMES) do rect(name, _G[name]) end

    local frame = window.frame
    Add(self, "title:", Plain(frame.title and frame.title:GetText()))
    Add(self, "status:", Plain(window.status and window.status:GetText()))
    Add(self, "tab:", tostring(window.tab), " more options:", tostring(self.addon.db.profile.showAdvanced and "on" or "off"))
    -- Green recipes above the plan (Crafts tab): offered, in the plan, or
    -- allowed and not needed.
    local view = window.view
    if window.tab == "path" and view and (view.greenOffer or view.greenTaken) then
        Add(self, "greens:", not view.greenTaken and "offered"
            or self.addon.GuideViews.GreenInPlan(view) and "in the plan" or "allowed, none needed")
    end
    -- With a shopping order: what the Shopping tab is called, and the switch
    -- between its two lists while that shows.
    if (window.orderCount or 0) > 0 and window.shoppingLabel then
        Add(self, "shopping tab:", window.shoppingLabel)
    end
    local switch = window.orderSwitch
    if switch and switch:IsShown() then
        local chosen, parts = switch.group:GetSelected(), {}
        for _, value in ipairs({ "leveling", "order" }) do
            local button = switch.group.buttons[value]
            local cut = false
            for _, t in ipairs(Texts(button)) do cut = cut or t.truncated end
            parts[#parts + 1] = Plain(button:GetText()) .. (value == chosen and " (chosen)" or "")
                .. (cut and " TRUNC" or "")
        end
        Add(self, "switch:", table.concat(parts, " | "))
    end
    -- The cost: "cost: <caption> | <amount> | <note>; <note>" per box, then
    -- "cost note: <text>" per footnote; a cut text marked TRUNC.
    local function shown(region)
        if not (region and region:IsShown()) then return nil end
        local text = Plain(region:GetText())
        if text == "" then return nil end
        return text .. ((region.IsTruncated and region:IsTruncated() == true) and " TRUNC" or "")
    end
    if window.costBlock and window.costBlock:IsShown() then
        for _, box in ipairs(window.costBoxes or {}) do
            if box.frame:IsShown() then
                local parts, notes = {}, {}
                parts[#parts + 1] = shown(box.caption)
                parts[#parts + 1] = shown(box.amount)
                for _, note in ipairs(box.notes or {}) do
                    local label, amount = shown(note.label), shown(note.amount)
                    if label then notes[#notes + 1] = label .. (amount and (" " .. amount) or "") end
                end
                if #notes > 0 then parts[#parts + 1] = table.concat(notes, "; ") end
                Add(self, "cost:", table.concat(parts, " | "))
            end
        end
        for _, foot in ipairs(window.costFoot or {}) do
            local text = shown(foot)
            if text then Add(self, "cost note:", text) end
        end
    end
    -- The line before the list: "next: <kind> | <text>" (only while it shows).
    if window.nextBlock and window.nextBlock:IsShown() and window.nextStep then
        Add(self, "next:", window.nextStep.kind .. " | " .. (shown(window.nextBlock.text) or ""))
    end
    -- The title over the list: "list: <title> | <right>" (only while it shows).
    local title = window.listTitle
    if title and title:IsShown() then
        Add(self, "list:", (shown(title.title) or "") .. " | " .. (shown(title.right) or ""))
    end
    -- A sum in boxes: "<what> sum: <caption> | <amount> | <note> | ..." per
    -- box, "<what> sum note: <text>" per footnote.
    local function sums(what, widget)
        for _, box in ipairs(widget.boxes) do
            if box.frame:IsShown() then
                local parts = { shown(box.caption) or "", shown(box.amount) or "" }
                for _, note in ipairs(box.notes or {}) do
                    local label, amount = shown(note.label), shown(note.amount)
                    if label then parts[#parts + 1] = label .. (amount and (" " .. amount) or "") end
                end
                Add(self, what .. " sum:", table.concat(parts, " | "))
            end
        end
        for _, foot in ipairs(widget.footnotes or {}) do
            local text = shown(foot)
            if text then Add(self, what .. " sum note:", text) end
        end
    end
    -- The Profit tab: its settings and the titles over its list.
    local head, chosen = window.profitHead, window.profitPanel
    local onProfit = window.tab == "profit" and head and head:IsShown()
    local function titles(columnTitles, sorted)
        local parts = {}
        for _, cell in ipairs(columnTitles.cells) do
            if cell:IsShown() then
                local sub = shown(cell.sub)
                parts[#parts + 1] = (shown(cell.text) or "") .. (sub and (" (" .. sub .. ")") or "")
                    .. ((sorted and cell.column.key == sorted) and " [sorted]" or "")
            end
        end
        return table.concat(parts, " | ")
    end
    if onProfit then
        local profit = self.addon.db.profile.profit or {}
        Add(self, "profit head: sell to=" .. tostring(profit.mode) .. " | min profit="
            .. string.format("%sg %ss %sc", head.minBox.gold:GetText(), head.minBox.silver:GetText(),
                head.minBox.copper:GetText()) .. " | order=" .. tostring(profit.sort) .. (profit.reversed and " reversed" or ""))
        local view = self.addon.ProfitView
        local sorted = view and select(2, view.Columns(profit.mode, profit.sort))
        Add(self, "profit titles:", "[" .. (head.find and head.find:GetText() or "") .. "]" .. titles(head.titles, sorted))
        Add(self, "list:", ListState(window))
        local button = head.unlearned
        if button then
            local grey = 0
            for _, row in ipairs(EntryRows(window)) do
                if IsGrey(row) then grey = grey + 1 end
            end
            Add(self, string.format("unlearned: %s, %d grey rows, pending %s", profit.unlearned and "on" or "off",
                grey, (window.profitState and window.profitState.pending) and "yes" or "no"))
            -- (In a narrow window two labels give way to the button.)
            local cut = false
            for _, t in ipairs(Texts(button)) do cut = cut or t.truncated end
            Add(self, "head labels: sell to " .. (head.sellLabel:IsShown() and "shown" or "hidden") .. ", per craft "
                .. (head.perCraft:IsShown() and "shown" or "hidden") .. (cut and ", button TRUNC" or ""))
        end
        if head.hidden and head.hidden:IsShown() then
            local faded, cut = 0, false
            for _, row in ipairs(EntryRows(window)) do if IsFaded(row) then faded = faded + 1 end end
            for _, t in ipairs(Texts(head.hidden)) do cut = cut or t.truncated end
            Add(self, string.format("hidden: %s, %d of the rows, button \"%s\"%s", head.hidden.selected and "shown" or "away",
                faded, Plain(head.hidden:GetText()), cut and " TRUNC" or ""))
            Add(self, "hide button:", Plain(window.profitPanel.hide:GetText()))
        end
    end
    -- The History tab's head over the window's list: how many items and by what they are
    -- sorted, whose history, the titles with the search box before them, the boxes and the
    -- line at the bottom. Without figures, what the list says instead.
    local onHistory = window.tab == "history" and window.historyHead and window.historyHead:IsShown()
    local historySort
    if onHistory then
        local head, held = window.historyHead, window.historyLedger
        local settings = self.addon.db.profile.history
        rect("history sales", head.sales)
        -- (Without figures the items' block is not drawn, though its own shown flag stays.)
        if window.historyFigures then rect("history items", head.items) end
        historySort = select(2, self.addon.HistoryView.Columns(settings.sort, settings.reversed))
        if not window.historyFigures then
            local first = window.list and window.list.rows[1]
            if not self.addon.Client:AuctionHouseKey(false) or (held and held.ledger) then
                Add(self, "history: no figures (" .. Plain(first and first.desc.text) .. ")")
            else
                Add(self, "history: still being read")
            end
        else
            Add(self, string.format("history: %d items, sort %s%s", #held.ledger.ids, historySort,
                settings.reversed and " reversed" or ""))
        end
        Add(self, "history house:", shown(head.house) or "not known")
        if window.historyFigures then
            Add(self, "history titles:", "[" .. (head.find:GetText() or "") .. "]" .. titles(head.titles, historySort))
            sums("history", head.sums)
        end
        local foot = shown(head.foot)
        if foot then Add(self, "history foot:", foot) end
    end
    -- The order's sums stand over the window's list.
    if window.orderShown and window.orderHead and window.orderHead:IsShown() then
        sums("order", window.orderHead.sums)
    end
    ListLines(self, window.list)
    -- The chosen recipe under the list: its name, number, note and button,
    -- a line per box of its sum, its titles, then its reagents as a list.
    if onProfit and chosen and chosen:IsShown() then
        rect("profit panel", chosen)
        local view = self.addon.ProfitView
        local grey = view and view.UNLEARNED and chosen.data and chosen.data.nameColor == view.UNLEARNED
        Add(self, "chosen:", (shown(chosen.name) or "") .. (grey and " (grey)" or "") .. " | x" .. Plain(chosen.stepper.box:GetText())
            .. " | " .. (shown(chosen.note) or "no note") .. " | [" .. Plain(chosen.button:GetText()) .. "]"
            .. (chosen.button:IsEnabled() and "" or " (off)"))
        -- How to get what he has not learned, a line of the report per line of the block.
        if chosen.learn and chosen.learn.frame:IsShown() then
            for _, row in ipairs(chosen.learn.rows) do Add(self, "learn: " .. Plain(row.desc.text)) end
        end
        sums("chosen", chosen.sums)
        -- What the item disenchants into, when "Sell to" is Disenchant.
        if chosen.outcomes and chosen.outcomes.frame:IsShown() then
            Add(self, "chosen outcomes titles:", titles(chosen.outcomeTitles))
            ListLines(self, chosen.outcomes)
        end
        Add(self, "chosen titles:", titles(chosen.titles))
        ListLines(self, chosen.list)
    end
    -- The chosen item under the History tab's list: its name, the counts and the
    -- marks, then the list they stand in with the figures, the reasons the hovers give, the
    -- table's name and titles, the table.
    local item = onHistory and window.historyPanel
    if item and item:IsShown() and item.data then
        rect("history panel", item)
        rect("history table", item.tableBox)
        Add(self, "item panel:", shown(item.name) or "?")
        Add(self, "item counts:", table.concat(CountTexts(item.data.cells), " | "))
        if item.data.marks then Add(self, "item marks:", Plain(item.data.marks)) end
        ListLines(self, item.facts)
        local function Why(label, tooltip)
            local why = {}
            for _, line in ipairs(tooltip or {}) do why[#why + 1] = Plain(line[1]) end
            if #why > 0 then Add(self, "why " .. label .. ":", table.concat(why, " / ")) end
        end
        for _, cell in ipairs(item.data.cells) do Why(cell.word, cell.tooltip) end
        for _, fact in ipairs(item.data.facts) do Why(fact.label, fact.tooltip) end
        Add(self, "item view:", item.data.view)
        if item.titles:IsShown() then Add(self, "item titles:", titles(item.titles)) end
        ListLines(self, item.list)
    end
    -- The Other recipes panel beside the window, while it shows: its title,
    -- then its list the same way.
    local other = OtherPanel(self.addon)
    local panel = other and other.frame
    if panel and panel.IsShown and panel:IsShown() then
        Add(self, "panel:", shown(panel.title) or "?")
        ListLines(self, other.list)
    end
    local tip = TooltipLines()
    if #tip > 0 then
        Add(self, "tooltip:")
        for _, line in ipairs(tip) do Add(self, "    " .. line) end
    end

    if not x1 then return nil, screenW, screenH end
    return { x1, y1, x2 - x1, y2 - y1 }, screenW, screenH
end

local function WindowShown(window)
    return window.frame ~= nil and window.frame:IsShown()
end

-- The profession to plan when no LazyProf window is on screen.
local function PickProfession(addon, window)
    if window.planning and window.planning.profKey then
        return window.planning.profKey
    end
    local options = window:ProfessionOptions()
    for _, option in ipairs(options) do
        local rank = addon.Client and addon.Client.ProfessionRank and addon.Client:ProfessionRank(option.value)
        if type(rank) == "number" and rank > 0 then return option.value end
    end
    return options[1] and options[1].value
end

-- The craft run of the view drawn last that starts at `from` (how the Other
-- recipes panel tells its run), or nil.
local function CraftRun(window, from)
    for _, stage in ipairs(window.view and window.view.stages or {}) do
        if stage.kind == "craft" and stage.from == from then return stage end
    end
    return nil
end

-- One step of the restoring: its own failure is reported and skips no other.
local function Step(self, name, fn)
    local ok, err = pcall(fn)
    if not ok then Add(self, "restore failed:", name, tostring(err)) end
end

-- The window at its smallest size, for the views after this; the player's own size stays the
-- saved one. False when the client does not say how small it can be.
local function MakeSmall(self)
    local window = self.window
    local frame = window.frame
    local width, height
    if frame.GetResizeBounds then width, height = frame:GetResizeBounds() end
    if not (width and height and width > 0 and height > 0) then return false end
    self.small = true
    frame:SetSize(width, height)
    window:Render()
    return true
end

-- The leveling plan ---------------------------------------------------------------

local function HasPlan(window)
    local path = window.path
    if not (path and path.steps and path.steps[1]) then return false end
    for _, key in ipairs(window:ShownTabs()) do
        if key == "path" then return true end
    end
    return false
end

-- The window on the plan of the profession Walk.PLAN names; nothing when it shows that one,
-- or none is named.
local function ShowPlan(self)
    local addon, window, key = self.addon, self.window, Walk.PLAN
    if self.found or not key or not addon.Professions:Get(key) then return end
    if window.profKey == key and HasPlan(window) then return end
    local store = addon.CharStore:Get()
    self.found = {
        mode = window.mode, planning = window.planning, kept = window.kept and Copy(window.kept) or nil,
        returnToPlanning = window.returnToPlanning, dockPending = window.dockPending,
        shoppingPath = window.shoppingPath, key = key,
        saved = store.professions and store.professions[key] and addon.Utils.DeepCopy(store.professions[key]) or nil,
    }
    self.small = false
    window:OpenPlanning(key)
    local path = window.path
    Add(self, "")
    Add(self, string.format("view: planning %s, opened by the probe for the views of a plan: %s", key,
        path and string.format("skill %s to %s, %d steps", tostring(path.currentSkill), tostring(path.targetSkill), #(path.steps or {}))
        or "no plan"))
end

-- The window back on what it showed before ShowPlan.
local function ShowFound(self)
    local found, addon, window = self.found, self.addon, self.window
    if not found then return end
    self.found, self.small = nil, false
    local store = addon.CharStore:Get()
    if store.professions then store.professions[found.key] = found.saved end
    window.planning, window.kept = found.planning, found.kept
    window.returnToPlanning, window.dockPending = found.returnToPlanning, found.dockPending
    if found.mode == "planning" then
        window:DisplayPlanning()
    elseif found.mode == "history" then
        window:Hide()
        window:OpenHistory()
    elseif addon.Client:IsOpen() then
        window:DisplayLive()
    else   -- (the profession window was closed during the walk)
        window:ClosePlanning()
    end
    -- (Last: showing a path makes it the merchant's.)
    window.shoppingPath = found.shoppingPath
    if window.RefreshMerchant then window:RefreshMerchant() end
end

local function Restore(self)
    local addon, window, before = self.addon, self.window, self.before
    -- Saved settings and the choice of tab first, written directly.
    Step(self, "More options", function() addon.db.profile.showAdvanced = before.advanced end)
    Step(self, "shopping order", function() PutOrderBack(self) end)
    Step(self, "hidden recipes", function() PutHiddenBack(self) end)
    Step(self, "Profit settings", function() PutProfitSettingsBack(self) end)
    Step(self, "History state", function() PutHistoryBack(self) end)
    Step(self, "remembered tab", function()
        local store = addon.CharStore and addon.CharStore:Get()
        if store then store.lastTab = before.lastTab end
    end)
    Step(self, "choice of tab", function()
        window.chosenTab, window.shoppingView = before.chosenTab, before.shoppingView
        window.orderFolds = Copy(before.orderFolds)
    end)
    -- Then what is on screen.
    Step(self, "what the window showed", function() ShowFound(self) end)
    Step(self, "hover", function()
        if self.hovered then
            RunScript(self.hovered, "OnLeave")
            self.hovered = nil
        end
        if _G.GameTooltip and _G.GameTooltip.Hide then _G.GameTooltip:Hide() end
    end)
    -- The Other recipes panel: closed, or on the run it showed.
    local other = OtherPanel(addon)
    Step(self, "Other recipes panel", function()
        if not other then return end
        local stage = before.otherFrom and CraftRun(window, before.otherFrom)
        if stage then
            if not other:IsShownFor(stage) then other:Show(stage) end
        elseif other:ShownFrom() then
            other:Hide()
        end
    end)
    -- Recipe details: closed when the walk opened it; shown before the walk,
    -- on the recipe it showed (the colours then at the profession's skill).
    Step(self, "recipe details", function()
        local details = addon.RecipeDetails
        if self.detailsOpened and details then
            details:Hide()
        end
        self.detailsOpened = false
        if before.detailsRecipe and details and details.Show and details.currentRecipe ~= before.detailsRecipe then
            details:Show(before.detailsRecipe)
        end
    end)
    -- The opened runs belong to the profession that was shown: put back
    -- before planning is closed, which switches to another profession's.
    Step(self, "Profit state", function() PutProfitUiBack(self) end)
    Step(self, "opened runs", function()
        local expanded = before.expandedTable
        for key in pairs(expanded) do expanded[key] = nil end
        for key, value in pairs(before.expanded) do expanded[key] = value end
    end)
    Step(self, "planning", function()
        if self.openedPlanning then
            window:ClosePlanning()
            self.openedPlanning = false
        end
    end)
    Step(self, "window size", function()
        if self.small or self.planned then window.frame:SetSize(before.width, before.height) end
        self.small = false
    end)
    Step(self, "view", function()
        if window.frame then
            window:Render()
            if window.list and window.list.frame then
                window.list.frame:SetVerticalScroll(before.scroll or 0)
            end
        else
            window.tab = before.tab
        end
    end)
    -- (Which list the merchant panel buys from: the one shown last before the walk.)
    Step(self, "merchant list", function()
        window.shoppingSource, window.orderProfKey = before.shoppingSource, before.orderProfKey
    end)
    Step(self, "Profit reagents scroll", function()
        if before.reagentScroll and window.tab == "profit" then
            window.profitPanel.list.frame:SetVerticalScroll(before.reagentScroll)
        end
    end)
    Step(self, "History scroll", function()
        local scroll = before.historyScroll
        if scroll and window.tab == "history" then
            window.historyPanel.facts.frame:SetVerticalScroll(scroll.facts)
            window.historyPanel.list.frame:SetVerticalScroll(scroll.list)
        end
    end)
    Step(self, "Other recipes scroll", function()
        if before.otherScroll and other and other:ShownFrom() and other.list and other.list.frame then
            other.list.frame:SetVerticalScroll(before.otherScroll)
        end
    end)
end

-- Is a scene's name one of the patterns?
local function Named(name, patterns)
    for _, pattern in ipairs(patterns) do
        local start = pattern:match("^(.*)%*$")
        if name == pattern or (start and name:sub(1, #start) == start) then return true end
    end
    return false
end

-- The scenes of this walk: those of Walk.RUN, then those of Walk.SMALL (`small`, with "-small"
-- behind the name).
local function Asked()
    local out = {}
    for _, scene in ipairs(SCENES) do
        if Named(scene.name, Walk.RUN) then out[#out + 1] = scene end
    end
    for _, scene in ipairs(SCENES) do
        if Named(scene.name, Walk.SMALL) then
            out[#out + 1] = { name = scene.name .. "-small", declared = scene.name, small = true, setup = scene.setup,
                late = scene.late, profit = scene.profit, order = scene.order, leveling = scene.leveling }
        end
    end
    return out
end

-- The names of all scenes there are, in order.
function Walk:SceneNames()
    local out = {}
    for i, scene in ipairs(SCENES) do out[i] = scene.name end
    return out
end

-- The report's line about what this walk runs.
local function AskedLine(self)
    local extras = {}
    for _, name in ipairs(EXTRAS) do
        if Walk.EXTRAS[name] then extras[#extras + 1] = name end
    end
    local small, normal = 0, 0
    for _, scene in ipairs(self.scenes) do
        if scene.small then small = small + 1 else normal = normal + 1 end
    end
    return string.format("runs: %s (%d of %d scenes)%s; extras: %s", table.concat(Walk.RUN, ", "), normal, #SCENES,
        small > 0 and string.format("; smallest window: %s (%d)", table.concat(Walk.SMALL, ", "), small) or "", #extras > 0 and table.concat(extras, ", ") or "none")
end

-- The text of a "/lp diag" command as lines: run() is the command itself, whose window and
-- chat line stay away meanwhile. An error is a line "failed: ...".
local function DiagLines(addon, run)
    local show, say, text = addon.ShowDiagnosticOutput, addon.Print, nil
    addon.ShowDiagnosticOutput = function(_, output) text = output end
    addon.Print = function(_, line) text = text or tostring(line) end
    local ok, err = pcall(run)
    addon.ShowDiagnosticOutput, addon.Print = show, say
    if not ok then text = "failed: " .. tostring(err) end
    local lines = {}
    for line in (tostring(text or "nothing") .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
    return lines
end

local function AddDiag(self, name, run)
    Add(self, "")
    Add(self, "== diag " .. name .. " ==")
    for _, line in ipairs(DiagLines(self.addon, run)) do Add(self, line) end
    Add(self, "")
end

-- "/lp diag profit" at the player's own settings.
local function ProfitReport(self)
    local profit = self.addon.Profit
    if not (profit and profit.RunDiagnostic and self.window.profitHead) then return end
    AddDiag(self, "profit", function() profit:RunDiagnostic("") end)
end

-- "/lp diag profit disenchant".
local function DisenchantReport(self)
    local profit = self.addon.Profit
    if not (profit and profit.RunDiagnostic and self.window.profitHead) then return end
    AddDiag(self, "profit disenchant", function() profit:RunDiagnostic("disenchant") end)
end

-- "/lp diag sales".
local function SalesReport(self)
    local addon = self.addon
    if not addon.RunSalesDiagnostic then return end
    AddDiag(self, "sales", function() addon:RunSalesDiagnostic() end)
end

local ROUNDS, SLICE_MS, MOST_SLICES = 3, 8, 1000

-- How long the Profit tab takes to judge, a few rounds with the button "Unlearned" off and
-- on: his own recipes in one go, then the others in slices as the window has them. First as
-- he sells, then with "Sell to" Disenchant when that is another way. Nothing is drawn
-- meanwhile; the button and the way of selling are put back.
local function JudgingTimes(self)
    local addon, window = self.addon, self.window
    local profit, settings = addon.Profit, addon.db.profile.profit
    local clock, profKey = _G.debugprofilestop, window.ProfitProfession and window:ProfitProfession()
    if not (clock and profKey and window.profitHead and type(settings) == "table") then return end
    if not (profit and profit.TabState and profit.Continue and profit.Invalidate) then return end
    local before, mode = settings.unlearned, settings.mode
    local rounds = { {}, {} }
    local sell = window.profitHead.sell
    if mode ~= "disenchant" and sell and sell.buttons.disenchant then
        rounds[3], rounds[4] = { mode = "disenchant" }, { mode = "disenchant" }
    end
    Add(self, "")
    Add(self, "== judging times ==")
    for i, round in ipairs(rounds) do
        local on = i % 2 == 0
        local label = (round.mode and "sell to " .. round.mode .. ", " or "") .. "button " .. (on and "on" or "off")
        local first, rest, slices, longest = {}, {}, 0, 0
        local ok, err = pcall(function()
            settings.unlearned = on
            settings.mode = round.mode or mode
            for i = 1, ROUNDS do
                profit:Invalidate()
                local started = clock()
                profit:TabState(profKey)
                local judged = clock()
                first[i], slices = string.format("%.0f", judged - started), 0
                local from, done = judged, not on
                while not done and slices < MOST_SLICES do
                    done = profit:Continue(SLICE_MS)
                    local now = clock()
                    slices, longest, from = slices + 1, math.max(longest, now - from), now
                end
                rest[i] = string.format("%.0f", from - judged)
            end
        end)
        if ok then
            Add(self, label .. ": at once " .. table.concat(first, " ") .. " ms"
                .. (on and string.format("; the others %s ms in %d slices, longest %.0f ms", table.concat(rest, " "),
                    slices, longest) or ""))
        else
            Add(self, "failed: " .. tostring(err))
        end
    end
    settings.unlearned, settings.mode = before, mode
    profit:Invalidate()
    window:Refresh()
end

-- The checks of the views (Walk.FEATURES, see Checks.lua) -------------------------

local NOT_CUT = "no text is cut short"
local NAMED = "every item has its name"

-- The items drawn without their name, as they are written ("item 15415"), each once.
local function Nameless(self)
    local window, found, has = self.window, {}, {}
    local function Look(text)
        local name = Plain(text):match("^[Ii]tem %d+$")
        if name and not has[name] then has[name], found[#found + 1] = true, name end
    end
    local function List(list)
        for _, row in ipairs(list and list.frame:IsVisible() and list.rows or {}) do Look(row.desc and row.desc.text) end
    end
    List(window.list)
    for _, panel in pairs({ profit = window.profitPanel, history = window.historyPanel }) do
        if panel:IsVisible() then
            Look(panel.name:GetText())
            List(panel.list)
            List(panel.outcomes)
        end
    end
    local other = OtherPanel(self.addon)
    if other then List(other.list) end
    return found
end

-- What a check is given. rect(frame) -> { left, top, right, bottom } in screen pixels from the
-- top left, nil for a frame that is hidden or has no place; keep: a table of this walk and size,
-- for a view to be compared with an earlier one.
local function CheckContext(self, scene)
    local size = scene.small and "small" or "normal"
    self.keep[size] = self.keep[size] or {}
    return {
        addon = self.addon, window = self.window, scene = scene.declared or scene.name, small = scene.small or false,
        keep = self.keep[size],
        rect = function(frame)
            local x, y, w, h = PixelRect(frame)
            return x and { left = x, top = y, right = x + w, bottom = y + h } or nil
        end,
    }
end

-- Every check asked of a scene: fn(feature, check). -> the first feature that has the scene.
local function EachCheck(scene, fn)
    local name, first = scene.declared or scene.name, nil
    for _, feature in ipairs(Walk.FEATURES) do
        if Named(name, scene.small and (feature.small or {}) or feature.scenes or {}) then
            first = first or feature
            for _, check in ipairs(feature.checks or {}) do
                if Named(name, check.scenes) then fn(feature, check) end
            end
        end
    end
    return first
end

local function Result(self, feature, scene, check, verdict, why)
    self.results[#self.results + 1] = { feature = feature.name, scene = scene.name, says = check.says,
        verdict = verdict, why = why }
    return "check: " .. verdict .. " | " .. check.says .. (why and " | " .. why or "")
end

-- A scene of this walk by the name it is declared with (its setup can rename it).
local function Key(scene) return (scene.declared or scene.name) .. (scene.small and " small" or "") end

-- The verdict lines of a view as it stands, `from` the report's line it begins at. A text cut
-- short and an item without its name are wrong in every view of a feature.
local function CheckScene(self, scene, from)
    local ctx, lines = CheckContext(self, scene), {}
    local owner = EachCheck(scene, function(feature, check)
        local ran, ok, why = pcall(check.test, ctx)
        local verdict = not ran and "WRONG" or ok and "OK" or ok == nil and "NOT SEEN" or "WRONG"
        if not ran then why = "error: " .. tostring(ok) end
        if verdict ~= "OK" and why == nil then why = "no reason given" end
        lines[#lines + 1] = Result(self, feature, scene, check, verdict, verdict ~= "OK" and Plain(why) or nil)
    end)
    if owner then
        local cut = {}
        for i = from, #self.run.lines do
            local line = self.run.lines[i]
            for text in line:gmatch('TRUNC:"(.-)"') do cut[#cut + 1] = text end
            if line:find("TRUNC", 1, true) and not line:find('TRUNC:"', 1, true) then cut[#cut + 1] = line end
        end
        lines[#lines + 1] = Result(self, owner, scene, { says = NOT_CUT }, #cut == 0 and "OK" or "WRONG",
            #cut > 0 and table.concat(cut, "; ") or nil)
        local nameless = Nameless(self)
        lines[#lines + 1] = Result(self, owner, scene, { says = NAMED }, #nameless == 0 and "OK" or "WRONG",
            #nameless > 0 and table.concat(nameless, ", ") or nil)
    end
    for _, line in ipairs(lines) do Add(self, line) end
end

-- The checks of a view that was not shot.
local function NotSeen(self, scene, why)
    local owner = EachCheck(scene, function(feature, check) Result(self, feature, scene, check, "NOT SEEN", why) end)
    for _, says in ipairs(owner and { NOT_CUT, NAMED } or {}) do Result(self, owner, scene, { says = says }, "NOT SEEN", why) end
end

-- "== checks ==": a line per feature with its counts, then every check that is not OK, then
-- what is left for the eye. -> how many are wrong.
local function Summary(self)
    local all = 0
    if #Walk.FEATURES == 0 then return all end
    Add(self, "")
    Add(self, "== checks ==")
    for _, feature in ipairs(Walk.FEATURES) do
        local count, rest = { OK = 0, WRONG = 0, ["NOT SEEN"] = 0 }, {}
        for _, result in ipairs(self.results) do
            if result.feature == feature.name then
                count[result.verdict] = count[result.verdict] + 1
                if result.verdict ~= "OK" then
                    rest[#rest + 1] = string.format("  %s | %s | %s | %s", result.verdict, result.scene, result.says, tostring(result.why))
                end
            end
        end
        all = all + count.WRONG
        Add(self, string.format("%s: %d OK, %d WRONG, %d NOT SEEN", feature.name, count.OK, count.WRONG, count["NOT SEEN"]))
        for _, line in ipairs(rest) do Add(self, line) end
        for _, look in ipairs(feature.look or {}) do Add(self, "  LOOK | " .. look) end
    end
    Add(self, "")
    return all
end

-- The head of each profession's plan data (the data itself: LPShotsDB.run.plans).
local function PlansReport(self)
    if not NS.Plans then return end
    Add(self, "")
    Add(self, "== plan data ==")
    for _, line in ipairs(NS.Plans.Lines(self.run)) do Add(self, line) end
end

-- The checks of the plan data, of the feature that asked for it: is it enough, and is a
-- skill-up in the profession whose plan was walked planned fast enough? stopped: why there is none.
local function CheckPlans(self, stopped)
    for _, feature in ipairs(Walk.FEATURES) do
        for _, name in ipairs(feature.extras or {}) do
            if name == "plans" then
                local view, enough, fast = { name = "plan data" }, { says = "the plan data is enough" }, { says = NS.Plans.SKILL_UP_SAYS }
                if stopped then
                    Result(self, feature, view, enough, "NOT SEEN", stopped)
                    Result(self, feature, view, fast, "NOT SEEN", stopped)
                    return
                end
                local lacks = NS.Plans.Lacks(self.run)
                Result(self, feature, view, enough, #lacks == 0 and "OK" or "WRONG", #lacks > 0 and table.concat(lacks, "; ") or nil)
                local ok, figure = NS.Plans.SkillUp(self.run, Walk.PLAN or self.window.profKey)
                Result(self, feature, view, fast, ok and "OK" or ok == nil and "NOT SEEN" or "WRONG", figure)
                return
            end
        end
    end
end

local EXTRA_REPORTS = { times = JudgingTimes, profit = ProfitReport, disenchant = DisenchantReport, sales = SalesReport,
    plans = PlansReport }

local function Finish(self, why)
    if not self.running then return end
    self.running = false
    self.waiting, self.shot = nil, nil
    local ok, err = pcall(Restore, self)
    if not ok then Add(self, "restore failed:", tostring(err)) end
    if why then
        Add(self, "stopped: " .. why)
        for i = math.max(self.at, 1), #self.scenes do
            local scene = self.scenes[i]
            if not self.checked[Key(scene)] then NotSeen(self, scene, "the walk was stopped") end
        end
    end
    if Walk.EXTRAS.plans and NS.Plans then pcall(CheckPlans, self, why and "the walk was stopped" or nil) end
    local summed, wrong = pcall(Summary, self)
    if not summed then Add(self, "checks failed:", tostring(wrong)) wrong = 0 end
    for _, name in ipairs(EXTRAS) do
        if not why and Walk.EXTRAS[name] then pcall(EXTRA_REPORTS[name], self) end
    end
    local taken, bad = 0, 0
    for _, shot in ipairs(self.run.shots) do
        taken = taken + 1
        if shot.result ~= "ok" then bad = bad + 1 end
    end
    Add(self, string.format("done: %d screenshots, %d without a file", taken, bad))
    _G.LPShotsDB = _G.LPShotsDB or {}
    _G.LPShotsDB.schema = 1
    _G.LPShotsDB.run = self.run
    -- A walk that ran to its end is worth fetching: said once after the reload.
    _G.LPShotsDB.awaitingGet = (not why and taken > 0) or nil
    local summary = string.format("%d screenshots%s. Now press 2 to save the report.", taken,
        (bad > 0 and (", " .. bad .. " failed") or "") .. (why and (" (stopped: " .. why .. ")") or ""))
    if self.opts.onDone then
        self.opts.onDone(summary, { shots = taken, failed = bad, stopped = why, wrong = wrong })
    end
end

local Next

local function ShotAnswered(self, result)
    local shot = self.shot
    if not shot then return end
    self.shot, self.waiting = nil, nil
    shot.result = result
    shot.clock = date("%m%d%y_%H%M%S")
    shot.time = time()
    Add(self, "shot: " .. result .. " at " .. tostring(shot.clock))
    local run = self.run
    C_Timer.After(GAP, function()
        -- A timer left over from a walk that was stopped does nothing.
        if self.run == run then Next(self) end
    end)
end

local function Shoot(self, scene)
    if not self.running then return end
    if not WindowShown(self.window) then
        Finish(self, "the LazyProf window closed")
        return
    end
    local index = #self.run.shots + 1
    Add(self, "")
    Add(self, string.format("== %02d %s ==", index, scene.name))
    for _, line in ipairs(self.sceneLines or {}) do Add(self, type(line) == "function" and line() or line) end
    self.sceneLines = nil
    local from = #self.run.lines + 1
    local crop, screenW, screenH = Describe(self)
    self.checked[Key(scene)] = true
    CheckScene(self, scene, from)
    local shot = {
        index = index, name = scene.name, result = "pending",
        crop = crop and table.concat(crop, " ") or "",
        screen = screenW .. " " .. screenH,
    }
    self.run.shots[index] = shot
    self.shot = shot
    local token = {}
    self.waiting = token
    Screenshot()
    C_Timer.After(TIMEOUT, function()
        if self.waiting == token then ShotAnswered(self, "no answer") end
    end)
end

local function Skipped(self, scene, ok, err, why)
    self.sceneLines = nil
    self.checked[Key(scene)] = true
    why = why or self.noTab
    NotSeen(self, scene, not ok and "error: " .. tostring(err) or why or "nothing to show")
    Add(self, "")
    Add(self, scene.name .. ": skipped" .. ((not ok) and (" (error: " .. tostring(err) .. ")")
        or why and (" (" .. why .. ")") or ""))
end

-- What the tab shown still waits for and this walk has not given up on: "profit" (recipes to
-- judge), "history" (the history to read), items without their name as they are written; an
-- empty list when nothing.
local function Pending(self)
    local window, out = self.window, {}
    local function Add(what) if not self.gaveUp[what] then out[#out + 1] = what end end
    if window.tab == "profit" and window.profitState ~= nil and window.profitState.pending == true then Add("profit") end
    if window.tab == "history" and self.addon.Client:AuctionHouseKey(false) then
        local held = window.historyLedger
        if held ~= nil and (held.run ~= nil or held.ledger == nil) then Add("history") end
    end
    for _, name in ipairs(Nameless(self)) do Add(name) end
    return out
end

local GAVE_UP = { profit = "gave up waiting for the judgement", history = "gave up waiting for the history to be read" }

local function Waits(self) return #Pending(self) > 0 end

-- fn() once the tab shown has worked out all it shows; at once when nothing is pending, or
-- when a wait of this walk for the same ran out before (said in the report, with `name`,
-- the scene). A walk stopped meanwhile does nothing.
local function WhenReady(self, name, fn, tries)
    if (tries or 0) >= WAIT_TRIES and Waits(self) then
        Add(self, "")
        for _, what in ipairs(Pending(self)) do
            self.gaveUp[what] = true
            Add(self, name .. ": " .. (GAVE_UP[what] or "gave up waiting for the name of " .. what)
                .. ", later views do not wait for it")
        end
    end
    if not Waits(self) then
        fn()
        return
    end
    local run = self.run
    C_Timer.After(SETTLE, function()
        if self.run == run and self.running then WhenReady(self, name, fn, (tries or 0) + 1) end
    end)
end

-- Set a scene up and shoot it. False when it is skipped; true when it goes on by timers.
local function Try(self, scene)
    local ok, show, renamed, why = pcall(scene.setup, self)
    if renamed then
        scene = { name = renamed .. (scene.small and "-small" or ""), late = scene.late, small = scene.small,
            declared = scene.declared or scene.name }
    end
    if not (ok and show) then
        Skipped(self, scene, ok, show, why)
        return false
    end
    Status(self, string.format("%s (%d of %d)", scene.name, self.at, #self.scenes))
    local run = self.run
    local function Settled()
        if not scene.late then
            Shoot(self, scene)
            return
        end
        local lateOk, lateShow, lateWhy = pcall(scene.late, self)
        if lateOk and lateShow then
            C_Timer.After(SETTLE, function()
                if self.run == run and self.running then
                    WhenReady(self, scene.name, function() Shoot(self, scene) end)
                end
            end)
        else
            Skipped(self, scene, lateOk, lateShow, lateWhy)
            Next(self)
        end
    end
    C_Timer.After(SETTLE, function()
        if self.run == run and self.running then WhenReady(self, scene.name, Settled) end
    end)
    return true
end

Next = function(self)
    if not self.running then return end
    while true do
        self.at = self.at + 1
        local scene = self.scenes[self.at]
        if not scene then
            if not (Walk.EXTRAS.plans and NS.Plans) then return Finish(self) end
            local run = self.run
            NS.Plans.Collect(self.addon, run, function() return self.running and self.run == run end,
                function(text) Status(self, text) end, function() Finish(self) end)
            return
        end
        if not WindowShown(self.window) then
            Finish(self, "the LazyProf window closed")
            return
        end
        if scene.leveling then
            ShowPlan(self)
            self.planned = self.planned or self.found ~= nil
        else
            ShowFound(self)
        end
        local absent = false
        if scene.profit then
            absent = true
            for _, key in ipairs(self.window:ShownTabs()) do
                if key == "profit" then absent = false end
            end
        end
        if scene.order then absent = not HasOrder(self) end
        if scene.small and not self.small and not MakeSmall(self) then
            Skipped(self, scene, true, nil, "the client does not say how small the window can be")
        elseif absent then
            self.checked[Key(scene)] = true
            NotSeen(self, scene, scene.order and "the shopping order is empty" or "no Profit tab here")
        else
            -- A view of the Profit tab is set up from a list judged whole: the tab is
            -- shown as found, and the setup waits for what that leaves to be judged.
            if scene.profit then pcall(Base, self, "profit", false) end
            if scene.profit and Waits(self) then
                WhenReady(self, scene.name, function()
                    if not Try(self, scene) then Next(self) end
                end)
                return
            end
            if Try(self, scene) then return end
        end
    end
end

-- Start a walk. opts.onStart(), opts.onStatus(text), opts.onDone(summary,
-- info): info = { shots, failed, stopped (why, or nil), wrong (checks) }.
-- Returns true, or false and why not.
function Walk:Start(opts)
    if self.running then return false, "A walk is under way." end
    if InCombatLockdown() then return false, "Not in combat." end
    local addon = Addon()
    local window = addon and addon.GuideWindow
    if not window or addon.dependencyCheckFailed then return false, "LazyProf is not loaded." end

    self.opts = opts or {}
    self.addon, self.window = addon, window
    self.at = 0
    self.hovered, self.detailsOpened, self.openedPlanning = nil, false, false
    self.waiting, self.shot, self.sceneLines, self.orderAside = nil, nil, nil, nil
    self.hiddenAside, self.found, self.planned = nil, nil, false
    self.noTab = nil
    self.gaveUp, self.keep, self.results, self.checked, self.small = {}, {}, {}, {}, false
    self.scenes = Asked()
    self.run = { lines = {}, shots = {} }

    local version, build, _, toc = "?", "?", nil, "?"
    if type(GetBuildInfo) == "function" then version, build, _, toc = GetBuildInfo() end
    local screenW, screenH = ScreenSize()
    Add(self, "LPShots walk, started " .. tostring(date("%Y-%m-%d %H:%M:%S")))
    Add(self, string.format("client: %s build %s interface %s", tostring(version), tostring(build), tostring(toc)))
    Add(self, string.format("screen: %dx%d, UI scale %s", screenW, screenH,
        tostring(UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or "?")))
    Add(self, AskedLine(self))

    if not WindowShown(window) then
        local profKey = PickProfession(addon, window)
        if not profKey then return false, "No profession to plan." end
        window:OpenPlanning(profKey)
        if not WindowShown(window) then return false, "The LazyProf window did not open." end
        self.openedPlanning = true
        Add(self, "view: planning " .. tostring(profKey) .. ", opened by the probe")
    else
        Add(self, "view: " .. tostring(window.mode) .. " " .. tostring(window.profKey or (window.path and window.path.professionKey)))
    end
    local path = window.path
    if path then
        Add(self, string.format("path: skill %s to %s, %d steps", tostring(path.currentSkill), tostring(path.targetSkill),
            #(path.steps or {})))
    end

    local details = addon.RecipeDetails and addon.RecipeDetails.frame
    local detailsShown = (details and details.IsShown and details:IsShown()) and true or false
    local list = window.list and window.list.frame
    local other = OtherPanel(addon)
    local otherFrom = other and other:ShownFrom() or nil
    local otherList = otherFrom and other.list and other.list.frame
    local reagents = window.tab == "profit" and window.profitPanel and window.profitPanel.list.frame
    local historyPanel = window.tab == "history" and window.historyPanel or nil
    local historySettings = addon.db.profile.history
    self.before = {
        historyUi = window.historyUi and Copy(window.historyUi) or false,
        historySort = type(historySettings) == "table"
            and { sort = historySettings.sort, reversed = historySettings.reversed } or nil,
        historyScroll = historyPanel and { facts = historyPanel.facts.frame:GetVerticalScroll(),
            list = historyPanel.list.frame:GetVerticalScroll() } or nil,
        reagentScroll = reagents and reagents:GetVerticalScroll() or nil,
        width = window.frame:GetWidth(), height = window.frame:GetHeight(),
        tab = window.tab,
        chosenTab = window.chosenTab,
        shoppingView = window.shoppingView,
        orderFolds = Copy(window.orderFolds or {}),
        shoppingSource = window.shoppingSource,
        orderProfKey = window.orderProfKey,
        lastTab = addon.CharStore and addon.CharStore:Get().lastTab or nil,
        profitUis = ProfitUiSnapshot(window),
        profit = type(addon.db.profile.profit) == "table"
            and { mode = addon.db.profile.profit.mode, sort = addon.db.profile.profit.sort,
                reversed = addon.db.profile.profit.reversed,
                unlearned = addon.db.profile.profit.unlearned,
                minLeave = addon.db.profile.profit.minLeave } or nil,
        advanced = addon.db.profile.showAdvanced,
        expanded = Copy(window.expanded),
        expandedTable = window.expanded,
        scroll = list and list:GetVerticalScroll() or 0,
        detailsShown = detailsShown,
        detailsRecipe = detailsShown and addon.RecipeDetails.currentRecipe or nil,
        otherFrom = otherFrom,
        otherScroll = otherList and otherList:GetVerticalScroll() or nil,
    }
    self.running = true
    if self.opts.onStart then self.opts.onStart() end
    Next(self)
    return true
end

-- Events -----------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("SCREENSHOT_SUCCEEDED")
events:RegisterEvent("SCREENSHOT_FAILED")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_LOGOUT")   -- (a reload too: before the settings are saved)
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        if Walk.running then Finish(Walk, "combat") end
    elseif event == "PLAYER_LOGOUT" then
        if Walk.running then Finish(Walk, "logout") end
    elseif Walk.waiting then
        ShotAnswered(Walk, event == "SCREENSHOT_SUCCEEDED" and "ok" or "failed")
    end
end)

-- The sales report of the character played, kept at a logout or a reload:
-- LPShotsDB.sales[name] = { at = "YYYY-MM-DD HH:MM:SS", lines }, the last MAX_SALES characters.
local MAX_SALES = 6
local function KeepSales()
    local addon, name = Addon(), UnitName("player")
    if not (addon and addon.RunSalesDiagnostic and name) or addon.dependencyCheckFailed then return false end
    local lines = DiagLines(addon, function() addon:RunSalesDiagnostic() end)
    _G.LPShotsDB = _G.LPShotsDB or {}
    local sales = type(_G.LPShotsDB.sales) == "table" and _G.LPShotsDB.sales or {}
    _G.LPShotsDB.sales = sales
    sales[name] = { at = date("%Y-%m-%d %H:%M:%S"), lines = lines }
    local function At(key) return type(sales[key]) == "table" and tostring(sales[key].at) or "" end
    while true do
        local count, oldest = 0, nil
        for key in pairs(sales) do
            count = count + 1
            if key ~= name and (not oldest or At(key) < At(oldest)) then oldest = key end
        end
        if count <= MAX_SALES then return true end
        sales[oldest] = nil
    end
end

-- LazyProf's recorder writes what was still waiting at PLAYER_LOGOUT as well. This frame asks
-- for that event only at the login, after LazyProf has, so that it tends to be told later; the
-- client promises no order. What the text may miss then is still in LazyProf's own save.
local keeper = CreateFrame("Frame")
keeper:RegisterEvent("PLAYER_LOGIN")
keeper:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then
        self:RegisterEvent("PLAYER_LOGOUT")
    else
        pcall(KeepSales)
    end
end)
