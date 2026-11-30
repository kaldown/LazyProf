-- LPShots/Walk.lua
--
-- Development tool, not part of the LazyProf package. Walks the LazyProf
-- window the way a player would look at it - each tab, a few opened runs, a
-- tooltip, More options - takes one screenshot per view with the game's own
-- Screenshot(), and keeps a text report of what every view showed in
-- LPShotsDB (written to disk at the next reload).
--
-- What it may touch (and nothing else): the window's tab, More options, the
-- click of a Crafts run, the "Recipe details" button, a row's hover, the
-- list's scroll offset, and planning when it opened planning itself. It
-- never presses Use, Reset, a craft / buy choice or Buy, and never changes
-- the target, the strategy, selling, the search or a size. When it ends
-- (or is stopped by combat) it puts back what it changed.

local ADDON_NAME, NS = ...

local Walk = { running = false }
NS.Walk = Walk

local SETTLE = 0.5     -- seconds between setting a view up and its screenshot
local GAP = 1.2        -- seconds between screenshots (the file name carries seconds)
local TIMEOUT = 5      -- seconds to wait for the screenshot's event
local MAX_OPEN = 3     -- runs opened one at a time
local DETAILS_BUTTON = "Recipe details"
local FRAMES = { "LazyProfRecipeDetails", "LazyProfMerchantPanel", "LazyProfBrowser", "GameTooltip" }

local function Addon()
    return _G.LazyProf
end

-- Plain text: coin icons back to letters ("65g 49s 63c"), colour codes,
-- other textures and links stripped.
local COIN_LETTERS = { Gold = "g", Silver = "s", Copper = "c" }
local function Plain(s)
    if s == nil then return "" end
    s = tostring(s)
    s = s:gsub("|TInterface\\MoneyFrame\\UI%-(%a+)Icon[^|]*|t", function(kind) return COIN_LETTERS[kind] or "" end)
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

-- A row as text. A step is "step <number> | <title> | <tag> | <sub-line> |
-- <amount>", a chips row "chips | <text> [<tag, or ok>] ; ...", an actions row
-- "actions | [<button>] ...", a frame's head "group | <title> | <total>", a
-- line with badges (a Shopping note) "line | <text> [1][2]<text after them>",
-- from their descriptors (a badge is a frame of its own, not a text of the
-- row); any other row its texts as drawn, left to right (its descriptor's
-- when the client gives no regions). Cut texts of the row are marked
-- whatever its kind.
local function RowLine(index, row)
    local desc = row.desc or {}
    local kind = tostring(desc.kind or "line")
    local parts, cut = {}, {}
    for _, t in ipairs(Texts(row)) do
        parts[#parts + 1] = t.text
        if t.truncated then cut[#cut + 1] = t.text end
    end
    local head = kind
    if kind == "step" then
        head = "step " .. Plain(desc.badge and desc.badge.text)
        parts = { Plain(desc.text), Plain(desc.tag), Plain(desc.sub), Plain(desc.amount) }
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
    if desc.open then line = line .. "  (opened)" end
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

-- Put the window in a known state: nothing hovered, nothing opened, the tab
-- and More options as asked.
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
    for key in pairs(window.expanded) do window.expanded[key] = nil end
    if (addon.db.profile.showAdvanced and true or false) ~= (advanced and true or false) then
        window:OnMoreOptions()
    end
    window:SelectTab(tab)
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
    { name = "crafts", setup = function(self) Base(self, "path", false) return true end },
}
for i = 1, MAX_OPEN do
    SCENES[#SCENES + 1] = { name = "crafts-open-" .. i, setup = function(self)
        Base(self, "path", false)
        return OpenRun(self, i)
    end }
end
SCENES[#SCENES + 1] = { name = "crafts-hover", setup = function(self)
    Base(self, "path", false)
    return Hover(self, IsRunRow)
end }
-- "Recipe details" is the first button of an opened step's actions row.
SCENES[#SCENES + 1] = { name = "recipe-details", setup = function(self)
    Base(self, "path", false)
    if not OpenRun(self, 1) then return false end
    for _, row in ipairs(Rows(self.window)) do
        local d = row.desc
        local spec = d and d.kind == "actions" and d.buttons and d.buttons[1]
        local button = type(row.buttons) == "table" and row.buttons[1]
        if spec and spec.text == DETAILS_BUTTON and type(button) == "table" then
            RunScript(button, "OnClick", "LeftButton")
            self.detailsOpened = not self.before.detailsShown
            return true
        end
    end
    return false
end }
-- The end of a list: scrolled only after the view has settled, because the
-- client works out how far a list scrolls a frame after it was drawn.
SCENES[#SCENES + 1] = { name = "crafts-bottom",
    setup = function(self) Base(self, "path", false) return true end,
    late = function(self) return ScrollToEnd(self.window) end }
SCENES[#SCENES + 1] = { name = "shopping", setup = function(self) Base(self, "shopping", false) return true end }
SCENES[#SCENES + 1] = { name = "shopping-hover", setup = function(self)
    Base(self, "shopping", false)
    return Hover(self)
end }
SCENES[#SCENES + 1] = { name = "shopping-bottom",
    setup = function(self) Base(self, "shopping", false) return true end,
    late = function(self) return ScrollToEnd(self.window) end }
SCENES[#SCENES + 1] = { name = "crafts-more", setup = function(self) Base(self, "path", true) return true end }
SCENES[#SCENES + 1] = { name = "shopping-more", setup = function(self) Base(self, "shopping", true) return true end }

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
    local list = window.list and window.list.frame
    local rows = Rows(window)
    Add(self, string.format("rows: %d, scrolled %s of %s", #rows,
        tostring(list and Round(list:GetVerticalScroll() or 0) or "?"),
        tostring(list and list.GetVerticalScrollRange and Round(list:GetVerticalScrollRange() or 0) or "?")))
    for i, row in ipairs(rows) do
        Add(self, RowLine(i, row))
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

local function Restore(self)
    local addon, window, before = self.addon, self.window, self.before
    if self.hovered then
        RunScript(self.hovered, "OnLeave")
        self.hovered = nil
    end
    if _G.GameTooltip and _G.GameTooltip.Hide then _G.GameTooltip:Hide() end
    if self.detailsOpened and addon.RecipeDetails then
        addon.RecipeDetails:Hide()
    end
    self.detailsOpened = false
    -- The opened runs belong to the profession that was shown: put back
    -- before planning is closed, which switches to another profession's.
    local expanded = before.expandedTable
    for key in pairs(expanded) do expanded[key] = nil end
    for key, value in pairs(before.expanded) do expanded[key] = value end
    if self.openedPlanning then
        window:ClosePlanning()
        self.openedPlanning = false
    end
    addon.db.profile.showAdvanced = before.advanced
    if window.frame then
        window:SelectTab(before.tab)
        if window.list and window.list.frame and before.scroll then
            window.list.frame:SetVerticalScroll(before.scroll)
        end
    else
        window.tab = before.tab
    end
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
        local ok, show = pcall(scene.setup, self)
        if ok and show then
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
        end
        Skipped(self, scene, ok, show)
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
    local list = window.list and window.list.frame
    self.before = {
        tab = window.tab,
        advanced = addon.db.profile.showAdvanced,
        expanded = Copy(window.expanded),
        expandedTable = window.expanded,
        scroll = list and list:GetVerticalScroll() or 0,
        detailsShown = (details and details.IsShown and details:IsShown()) and true or false,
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
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        if Walk.running then Finish(Walk, "combat") end
    elseif Walk.waiting then
        ShotAnswered(Walk, event == "SCREENSHOT_SUCCEEDED" and "ok" or "failed")
    end
end)
