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
-- the folds and "Sell to" (through the tab's own handlers).
--
-- It never presses Use, Reset, a craft / buy choice, Buy or "Shopping list"
-- (it sets the tab itself), and never changes the target, the strategy,
-- selling, the search or a size, nor on the Profit tab the
-- least profit, the number of crafts, how a reagent is got, a price of the
-- player's own or the shopping order.
--
-- When it ends (or is stopped by combat) it puts back what it changed. The
-- saved settings and the choice of tab go first, each written directly and
-- each step on its own, so that one failing step skips no other; then the
-- views: More options, the open step, the scroll offsets, recipe details,
-- the Other recipes panel and the Profit tab's chosen recipe, number and
-- folds (a price being typed in is lost: its box is closed).

local ADDON_NAME, NS = ...

local Walk = { running = false }
NS.Walk = Walk

local SETTLE = 0.5     -- seconds between setting a view up and its screenshot
local GAP = 1.2        -- seconds between screenshots (the file name carries seconds)
local TIMEOUT = 5      -- seconds to wait for the screenshot's event
local MAX_OPEN = 3     -- runs opened one at a time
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

local function Round(x)
    return math.floor(x + 0.5)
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
    return out
end

-- A row as text. A step is "step <number> | <title> | <tag> | <sub-line> |
-- <amount>", a chips row "chips | <text> [<tag, or ok>] ; ...", an actions row
-- "actions | [<button>] ...", a frame's head "group | <title> | <total>", a
-- recipe of the Other recipes panel "pick | <name> | <sub-line> | <right> |
-- <right2>" (the empty ones left out), a recipe of the Profit tab "entry |
-- <name>, a star when its tooltip has notes | <x its number in the order> |
-- <money> | ...", a line with badges (a Shopping note)
-- "line | <text> [1][2]<text after them>", from their descriptors (a badge
-- is a frame of its own, not a text of the row); any other row its texts as
-- drawn, left to right (its descriptor's when the client gives no regions).
-- Cut texts are marked whatever the kind: the row's own and those on its
-- child frames (ChildFrames).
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
        parts = { Plain(desc.text) .. (desc.mark and " *" or "") }
        if desc.suffix then parts[#parts + 1] = Plain(desc.suffix) end
        for _, cell in ipairs(desc.cells or {}) do
            parts[#parts + 1] = Plain(type(cell) == "table" and cell.text or cell)
        end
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
    if kind == "entry" and desc.selected then line = line .. "  (chosen)" end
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
        out[key] = { sel = ui.sel, n = ui.n, last = ui.last, ordered = ui.ordered,
            ways = Copy(ui.ways), folds = Copy(ui.folds) }
    end
    return out
end

-- Every profession's state back as found, in place (a state the walk made
-- is a fresh one again): the chosen recipe and its number, the ways of its
-- reagents, the folds; no price box.
local function PutProfitUiBack(self)
    for key, ui in pairs(ProfitUiTables(self.window)) do
        local found = self.before.profitUis[key] or {}
        ui.editing, ui.editingText, ui.priceError = nil, nil, nil
        ui.sel, ui.ordered = found.sel, found.ordered
        ui.n, ui.last = found.n or 1, found.last or 1
        ui.ways, ui.folds = Copy(found.ways), Copy(found.folds)
    end
end

-- "Sell to" and the order written back directly (they are saved settings);
-- the judgement is asked for again when the mode changed.
local function PutProfitSettingsBack(self)
    local addon, before = self.addon, self.before
    local profit = addon.db.profile.profit
    if type(profit) ~= "table" or not before.profit then return end
    local changed = profit.mode ~= before.profit.mode
    profit.mode, profit.sort = before.profit.mode, before.profit.sort
    if changed and addon.Profit and addon.Profit.Invalidate then addon.Profit:Invalidate() end
end

-- Put the window in a known state: nothing hovered, nothing opened, no
-- Other recipes panel, the Profit tab as found, the tab and More options as
-- asked. (Recipe details is closed when the walk opened it; shown before the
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
    PutProfitSettingsBack(self)
    PutProfitUiBack(self)
    if (addon.db.profile.showAdvanced and true or false) ~= (advanced and true or false) then
        window:OnMoreOptions()
    end
    window.shoppingView = "leveling"   -- (not a profit order the character may have)
    window:SelectTab(tab)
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
        local hasTip = d.itemId ~= nil or (type(d.tooltip) == "table" and #d.tooltip > 0)
        if hasTip and (not pick or pick(row)) and RunScript(row, "OnEnter") then
            self.hovered = row
            return true
        end
    end
    return false
end

-- Each scene sets its view up and says whether there is something to shoot.
-- `late` (optional) runs once the view has settled and may still say no.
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
SCENES[#SCENES + 1] = { name = "shopping", setup = function(self) return Base(self, "shopping", false) end }
SCENES[#SCENES + 1] = { name = "shopping-hover", setup = function(self)
    if not Base(self, "shopping", false) then return false end
    return Hover(self)
end }
SCENES[#SCENES + 1] = { name = "shopping-bottom",
    setup = function(self) return Base(self, "shopping", false) end,
    late = function(self) return ScrollToEnd(self.window) end }
SCENES[#SCENES + 1] = { name = "crafts-more", setup = function(self) return Base(self, "path", true) end }
SCENES[#SCENES + 1] = { name = "shopping-more", setup = function(self) return Base(self, "shopping", true) end }

-- The Profit tab (only where it is shown). Each scene starts from the state
-- the walk found (Base) and changes at most the chosen recipe, the folds or
-- "Sell to", through the tab's own handlers; Base and Restore put them back.
local function ProfitBase(self)
    return Base(self, "profit", false) and self.addon.ProfitTab ~= nil
end

SCENES[#SCENES + 1] = { name = "profit", setup = function(self) return ProfitBase(self) end }
-- The first recipe of the list that is not the chosen one, chosen.
SCENES[#SCENES + 1] = { name = "profit-other-recipe", setup = function(self)
    if not ProfitBase(self) then return false end
    for _, row in ipairs(Rows(self.window)) do
        local d = row.desc or {}
        if d.kind == "entry" and not d.selected then
            d.onClick()
            return true
        end
    end
    return false
end }
SCENES[#SCENES + 1] = { name = "profit-folds", setup = function(self)
    if not ProfitBase(self) then return false end
    local found = false
    for _ = 1, 8 do
        local closed
        for _, row in ipairs(Rows(self.window)) do
            local d = row.desc or {}
            if d.kind == "group" and d.fold and d.toggle ~= "open" then closed = d break end
        end
        if not closed then break end
        found = true
        closed.onClick()
    end
    return found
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
end }
SCENES[#SCENES + 1] = { name = "profit-bottom",
    setup = function(self) return ProfitBase(self) end,
    late = function(self) return ScrollToEnd(self.window) end }
-- Where the Profit tab does not exist (another client) these scenes leave no
-- line in the report.
for _, scene in ipairs(SCENES) do
    if scene.name:sub(1, 7) == "profit-" or scene.name == "profit" then scene.profit = true end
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
    -- The Profit tab: its settings and the titles over its list.
    local head, chosen = window.profitHead, window.profitPanel
    local onProfit = window.tab == "profit" and head and head:IsShown()
    local function titles(columnTitles)
        local parts = {}
        for _, cell in ipairs(columnTitles.cells) do
            if cell:IsShown() then
                local sub = shown(cell.sub)
                parts[#parts + 1] = (shown(cell.text) or "") .. (sub and (" (" .. sub .. ")") or "")
            end
        end
        return table.concat(parts, " | ")
    end
    if onProfit then
        local profit = self.addon.db.profile.profit or {}
        Add(self, "profit head: sell to=" .. tostring(profit.mode) .. " | min profit="
            .. Plain(head.minBox:GetText()) .. " | order=" .. tostring(profit.sort))
        Add(self, "profit titles:", titles(head.titles))
    end
    ListLines(self, window.list)
    -- The chosen recipe under the list: its name, number, note and button,
    -- a line per box of its sum, its titles, then its reagents as a list.
    if onProfit and chosen and chosen:IsShown() then
        rect("profit panel", chosen)
        Add(self, "chosen:", (shown(chosen.name) or "") .. " | x" .. Plain(chosen.stepper.box:GetText())
            .. " | " .. (shown(chosen.note) or "no note") .. " | [" .. Plain(chosen.button:GetText()) .. "]"
            .. (chosen.button:IsEnabled() and "" or " (off)"))
        for _, box in ipairs(chosen.sums.boxes) do
            if box.frame:IsShown() then
                local parts = { shown(box.caption) or "", shown(box.amount) or "" }
                for _, note in ipairs(box.notes or {}) do
                    local label, amount = shown(note.label), shown(note.amount)
                    if label then parts[#parts + 1] = label .. (amount and (" " .. amount) or "") end
                end
                Add(self, "chosen sum:", table.concat(parts, " | "))
            end
        end
        Add(self, "chosen titles:", titles(chosen.titles))
        ListLines(self, chosen.list)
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

local function Restore(self)
    local addon, window, before = self.addon, self.window, self.before
    -- Saved settings and the choice of tab first, written directly.
    Step(self, "More options", function() addon.db.profile.showAdvanced = before.advanced end)
    Step(self, "Profit settings", function() PutProfitSettingsBack(self) end)
    Step(self, "remembered tab", function()
        local store = addon.CharStore and addon.CharStore:Get()
        if store then store.lastTab = before.lastTab end
    end)
    Step(self, "choice of tab", function()
        window.chosenTab, window.shoppingView = before.chosenTab, before.shoppingView
    end)
    -- Then what is on screen.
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
    Step(self, "Other recipes scroll", function()
        if before.otherScroll and other and other:ShownFrom() and other.list and other.list.frame then
            other.list.frame:SetVerticalScroll(before.otherScroll)
        end
    end)
end

local function Finish(self, why)
    if not self.running then return end
    self.running = false
    self.waiting, self.shot = nil, nil
    local ok, err = pcall(Restore, self)
    if not ok then Add(self, "restore failed:", tostring(err)) end
    if why then Add(self, "stopped: " .. why) end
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
        self.opts.onDone(summary, { shots = taken, failed = bad, stopped = why })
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
    local crop, screenW, screenH = Describe(self)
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

local function Skipped(self, scene, ok, err)
    Add(self, "")
    Add(self, scene.name .. ": skipped" .. ((not ok) and (" (error: " .. tostring(err) .. ")") or ""))
end

Next = function(self)
    if not self.running then return end
    while true do
        self.at = self.at + 1
        local scene = SCENES[self.at]
        if not scene then
            Finish(self)
            return
        end
        if not WindowShown(self.window) then
            Finish(self, "the LazyProf window closed")
            return
        end
        local absent = false
        if scene.profit then
            absent = true
            for _, key in ipairs(self.window:ShownTabs()) do
                if key == "profit" then absent = false end
            end
        end
        local ok, show, renamed = true, false, nil
        if not absent then ok, show, renamed = pcall(scene.setup, self) end
        if renamed then scene = { name = renamed, late = scene.late } end
        if absent then
            -- nothing: no line either
        elseif ok and show then
            Status(self, string.format("%s (%d of %d)", scene.name, self.at, #SCENES))
            local run = self.run
            C_Timer.After(SETTLE, function()
                if self.run ~= run or not self.running then return end
                if not scene.late then
                    Shoot(self, scene)
                    return
                end
                local lateOk, lateShow = pcall(scene.late, self)
                if lateOk and lateShow then
                    C_Timer.After(SETTLE, function()
                        if self.run == run then Shoot(self, scene) end
                    end)
                else
                    Skipped(self, scene, lateOk, lateShow)
                    Next(self)
                end
            end)
            return
        else
            Skipped(self, scene, ok, show)
        end
    end
end

-- One more screenshot after a walk has ended, added to its run: `frame` is
-- what it is cut to (the probe's own panel, to see how it looks).
function Walk:Snap(name, frame)
    if self.running or self.waiting or not self.run then return false end
    local index = #self.run.shots + 1
    Add(self, "")
    Add(self, string.format("== %02d %s ==", index, name))
    local x, y, w, h = PixelRect(frame)
    local screenW, screenH = ScreenSize()
    if x then Add(self, string.format("frame: %s px=%d,%d,%d,%d", name, x, y, w, h)) end
    for _, t in ipairs(Texts(frame)) do
        Add(self, "  text: " .. t.text .. (t.truncated and " TRUNC" or ""))
    end
    local shot = {
        index = index, name = name, result = "pending",
        crop = x and table.concat({ x, y, w, h }, " ") or "",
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
    return true
end

-- Start a walk. opts.onStart(), opts.onStatus(text), opts.onDone(summary,
-- info): info = { shots, failed, stopped (why, or nil) }.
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
    self.waiting, self.shot = nil, nil
    self.run = { lines = {}, shots = {} }

    local version, build, _, toc = "?", "?", nil, "?"
    if type(GetBuildInfo) == "function" then version, build, _, toc = GetBuildInfo() end
    local screenW, screenH = ScreenSize()
    Add(self, "LPShots walk, started " .. tostring(date("%Y-%m-%d %H:%M:%S")))
    Add(self, string.format("client: %s build %s interface %s", tostring(version), tostring(build), tostring(toc)))
    Add(self, string.format("screen: %dx%d, UI scale %s", screenW, screenH,
        tostring(UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or "?")))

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
    self.before = {
        tab = window.tab,
        chosenTab = window.chosenTab,
        shoppingView = window.shoppingView,
        shoppingSource = window.shoppingSource,
        orderProfKey = window.orderProfKey,
        lastTab = addon.CharStore and addon.CharStore:Get().lastTab or nil,
        profitUis = ProfitUiSnapshot(window),
        profit = type(addon.db.profile.profit) == "table"
            and { mode = addon.db.profile.profit.mode, sort = addon.db.profile.profit.sort } or nil,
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
