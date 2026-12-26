-- scripts/test_widgets.lua
--
-- Widget layer: the row pool (Modules/UI/Widgets/RowPool.lua) and the
-- client-aware dropdown (Modules/UI/Widgets/Dropdown.lua), plus a call site:
-- the debug-window dropdowns build a UIDropDownMenu on Classic and a
-- DropdownButton menu on Forever. Driven with a fake CreateFrame that counts
-- every frame it makes. (The window's own lists and controls are covered by
-- scripts/test_controls.lua and scripts/test_window.lua.)
--
-- Run from the addon root:  lua5.1 scripts/test_widgets.lua
-- Not shipped: scripts/ is excluded from the package via .pkgmeta.

local failures, total = 0, 0
local function check(name, cond, detail)
    total = total + 1
    if cond then
        print("PASS: " .. name)
    else
        failures = failures + 1
        print("FAIL: " .. name .. (detail ~= nil and ("  -> " .. tostring(detail)) or ""))
    end
end
local function section(name, fn)
    local ok, err = pcall(fn)
    if not ok then check(name .. " executed without error", false, err) end
end

if not string.trim then
    function string.trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
end

-- ===========================================================================
-- Fake UI
-- ===========================================================================
local function noop() end
-- Unknown CamelCase methods are no-ops; unknown lowercase fields stay nil so
-- `if frame.someChild then` checks behave as in game.
local function methodFallback(_, k)
    if type(k) == "string" and k:match("^%u") then return noop end
end

local env

local function newRegion(kind, parent)
    local r = setmetatable({ kind = kind, parent = parent, points = {}, alpha = 1, shown = true },
        { __index = methodFallback })
    function r:SetText(t) self.text = t end
    function r:GetText() return self.text end
    function r:SetTextColor(cr, cg, cb) self.color = { cr, cg, cb } end
    function r:SetTexture(t) self.texture = t end
    function r:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function r:ClearAllPoints() self.points = {} end
    function r:SetAlpha(a) self.alpha = a end
    function r:GetAlpha() return self.alpha end
    function r:Show() self.shown = true end
    function r:Hide() self.shown = false end
    return r
end

local function newFrame(ftype, name, parent, template)
    local f = setmetatable({
        ftype = ftype, name = name, parent = parent, template = template,
        shown = true, points = {}, scripts = {}, width = 0, height = 0,
        strata = "MEDIUM", level = 1, alpha = 1,
    }, { __index = methodFallback })
    function f:Show() self.shown = true end
    function f:Hide()
        local was = self.shown
        self.shown = false
        if was and self.scripts.OnHide then self.scripts.OnHide(self) end
    end
    function f:IsShown() return self.shown end
    function f:IsVisible() return self.shown end
    function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function f:ClearAllPoints() self.points = {} end
    function f:GetNumPoints() return #self.points end
    function f:SetScript(n, fn) self.scripts[n] = fn end
    function f:GetScript(n) return self.scripts[n] end
    function f:HookScript(n, fn)
        local prev = self.scripts[n]
        self.scripts[n] = function(...)
            if prev then prev(...) end
            fn(...)
        end
    end
    function f:SetSize(w, h) self.width, self.height = w, h end
    function f:SetWidth(w) self.width = w end
    function f:SetHeight(h) self.height = h end
    function f:GetWidth() return self.width end
    function f:GetHeight() return self.height end
    function f:GetName() return self.name end
    function f:GetParent() return self.parent end
    function f:SetFrameStrata(s) self.strata = s end
    function f:GetFrameStrata() return self.strata end
    function f:SetFrameLevel(l) self.level = l end
    function f:GetFrameLevel() return self.level end
    function f:SetAlpha(a) self.alpha = a end
    function f:GetAlpha() return self.alpha end
    function f:SetBackdropColor(cr, cg, cb, ca) self.backdropColor = { cr, cg, cb, ca } end
    function f:CreateFontString() return newRegion("FontString", self) end
    function f:CreateTexture() return newRegion("Texture", self) end
    function f:GetNormalTexture()
        self.normalTexture = self.normalTexture or newRegion("Texture", self)
        return self.normalTexture
    end
    function f:SetText(t) self.text = t end
    function f:GetText() return self.text end
    if ftype == "DropdownButton" then
        function f:SetupMenu(generator) self.generator = generator; self.setupCalls = (self.setupCalls or 0) + 1 end
        function f:OverrideText(t) self.overrideText = t end
    end
    return f
end

-- Menu root stub for a Forever generator: records radios and dividers.
local function openMenu(button)
    local root = { radios = {}, items = {}, dividers = 0 }
    function root:CreateRadio(text, isSelected, setSelected, data)
        local r = { text = text, isSelected = isSelected, setSelected = setSelected, data = data }
        self.radios[#self.radios + 1] = r
        self.items[#self.items + 1] = r
        return r
    end
    function root:CreateDivider()
        self.dividers = self.dividers + 1
        self.items[#self.items + 1] = { divider = true }
    end
    assert(button and button.generator, "dropdown has no menu generator")
    button.generator(button, root)
    return root
end

local function radioTexts(root)
    local t = {}
    for _, r in ipairs(root.radios) do t[#t + 1] = r.text end
    return table.concat(t, "|")
end
local function selectedTexts(root)
    local t = {}
    for _, r in ipairs(root.radios) do
        if r.isSelected(r.data) then t[#t + 1] = r.text end
    end
    return table.concat(t, "|")
end
local function radioNamed(root, text)
    for _, r in ipairs(root.radios) do
        if r.text == text then return r end
    end
end

local DROPDOWN_API = {
    "UIDropDownMenu_SetWidth", "UIDropDownMenu_Initialize", "UIDropDownMenu_SetText",
    "UIDropDownMenu_CreateInfo", "UIDropDownMenu_AddButton",
}

-- Classic UIDropDownMenu stubs: record width, init function, text, buttons.
local function installClassicMenu()
    env.dd = { widths = {}, init = {}, texts = {}, buttons = nil }
    _G.UIDropDownMenu_SetWidth = function(frame, w) env.dd.widths[frame] = w end
    _G.UIDropDownMenu_Initialize = function(frame, fn) env.dd.init[frame] = fn end
    _G.UIDropDownMenu_SetText = function(frame, t) env.dd.texts[frame] = t end
    _G.UIDropDownMenu_CreateInfo = function() return {} end
    _G.UIDropDownMenu_AddButton = function(info) table.insert(env.dd.buttons, info) end
end
local function classicButtons(frame)
    env.dd.buttons = {}
    assert(env.dd.init[frame], "dropdown was not initialized")
    env.dd.init[frame](frame, 1)
    return env.dd.buttons
end
local function buttonTexts(buttons)
    local t = {}
    for _, b in ipairs(buttons) do t[#t + 1] = tostring(b.text) end
    return table.concat(t, "|")
end

-- Forever: the legacy dropdown API must never be called.
local function installForeverMenu()
    for _, n in ipairs(DROPDOWN_API) do
        _G[n] = function() error(n .. " called on Forever") end
    end
    _G.EasyMenu = function() error("EasyMenu called on Forever") end
end

local BRACKETS = {
    { min = 1, max = 75, name = "1-75" },
    { min = 75, max = 150, name = "75-150" },
}

-- Fresh addon table for `family` ("classic" | "forever"); opts.init loads Core/Init.lua.
local function load(family, opts)
    opts = opts or {}
    env = { frames = {}, missing = {}, updates = 0 }
    _G.CreateFrame = function(ftype, name, parent, template)
        local f = newFrame(ftype, name, parent, template)
        env.frames[#env.frames + 1] = f
        if name then _G[name] = f end
        return f
    end
    _G.UIParent = newFrame("Frame", "UIParent")
    _G.GameTooltip = setmetatable({}, { __index = methodFallback })
    _G.InCombatLockdown = function() return false end
    _G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    _G.UISpecialFrames = {}
    _G.tinsert = table.insert
    _G.GameFontHighlightSmall = {}
    _G.C_Timer = { After = function() end }
    _G.IsShiftKeyDown = function() return false end
    _G.date = function() return "00:00:00" end
    _G.LibStub = function() return { NewAddon = function(_, addon) return addon end } end
    if family == "forever" then
        _G.WOW_PROJECT_ID, _G.WOW_PROJECT_CAMELOT = 99, 99
        _G.GetBuildInfo = function() return "1.60.1", "1", "Jan 1 2026", 16001 end
        installForeverMenu()
    else
        _G.WOW_PROJECT_ID, _G.WOW_PROJECT_CAMELOT = nil, nil
        _G.GetBuildInfo = function() return "1.15.8", "1", "Jan 1 2026", 11508 end
        installClassicMenu()
    end

    local addon = {}
    addon.Debug = noop
    addon.IsDebugEnabled = function() return false end
    addon.db = {
        profile = {
            strategy = "cheapest", panelPositions = {}, debug = false,
            debugCategories = {},
        },
        char = {},
    }
    addon.Client = {
        AnchorFrame = function() return nil end,
        PanelOffsetX = function() return 10 end,
        IsOpen = function() return true end,
    }
    addon.Pathfinder = {}

    local files = {
        "Core/Utils.lua",
        "Core/Client/Family.lua",
        "Modules/UI/Widgets/PanelShell.lua",
        "Modules/UI/Widgets/RowPool.lua",
        "Modules/UI/Widgets/Dropdown.lua",
        "Modules/UI/Widgets/Controls.lua",
    }
    if opts.init then files[#files + 1] = "Core/Init.lua" end
    for _, path in ipairs(files) do
        assert(loadfile(path))("LazyProf", addon)
    end
    addon.GetSkillBrackets = function() return BRACKETS end
    if opts.init then
        addon.UpdateDebugWindowContent = function() env.updates = env.updates + 1 end
    end
    env.addon = addon
    return addon
end

-- ===========================================================================
-- 1. RowPool unit
-- ===========================================================================
section("rowpool", function()
    local p = "rowpool: "
    local addon = load("classic")
    local RowPool = addon.Widgets and addon.Widgets.RowPool
    check(p .. "LazyProf.Widgets.RowPool exists", RowPool and RowPool.New)
    local made = 0
    local pool = RowPool.New(function()
        made = made + 1
        return CreateFrame("Frame", nil, UIParent)
    end)
    local first = {}
    for i = 1, 10 do first[i] = pool:Acquire() end
    check(p .. "first pass creates 10 rows", made == 10, made)
    first[1]:SetPoint("TOPLEFT", 0, 0)
    pool:ReleaseAll()
    local hidden, cleared = true, true
    for i = 1, 10 do
        if first[i].shown then hidden = false end
        if #first[i].points > 0 then cleared = false end
    end
    check(p .. "ReleaseAll hides every row", hidden)
    check(p .. "ReleaseAll clears every row's points", cleared)
    local same = true
    for i = 1, 10 do
        if pool:Acquire() ~= first[i] then same = false end
    end
    check(p .. "second pass creates nothing", made == 10, made)
    check(p .. "rows come back in the same order", same)
    pool:Acquire()
    check(p .. "an 11th row is created only when the pool is empty", made == 11, made)
end)

-- ===========================================================================
-- 4. Dropdown wrapper
-- ===========================================================================
local function optionsABC(state)
    return function()
        return {
            { text = "Alpha", value = "a", checked = state.sel == "a" },
            { separator = true },
            { text = "Beta", value = 2, checked = state.sel == 2 },
            { text = "Gamma", value = "g", checked = state.sel == "g" },
        }
    end
end

section("dropdown forever", function()
    local p = "dropdown forever: "
    local addon = load("forever")
    check(p .. "client family is forever", addon.ClientFamily == "forever", addon.ClientFamily)
    local holder = CreateFrame("Frame", "Holder", UIParent)
    local dd = addon.Widgets.CreateDropdown(holder, "TestDropdown", 160)
    local button = _G.TestDropdown
    check(p .. "creates a DropdownButton", button and button.ftype == "DropdownButton", button and button.ftype)
    check(p .. "uses WowStyle1DropdownTemplate", button and button.template == "WowStyle1DropdownTemplate")
    local state, picked = { sel = 2 }, {}
    dd:SetOptions(optionsABC(state), function(value, option) picked[#picked + 1] = { value, option } end)
    check(p .. "SetOptions calls SetupMenu", button.setupCalls == 1, button.setupCalls)
    local root = openMenu(button)
    check(p .. "one radio per option", radioTexts(root) == "Alpha|Beta|Gamma", radioTexts(root))
    check(p .. "separator becomes a divider", root.dividers == 1 and root.items[2].divider)
    check(p .. "only the checked option is selected", selectedTexts(root) == "Beta", selectedTexts(root))
    radioNamed(root, "Gamma").setSelected(radioNamed(root, "Gamma").data)
    check(p .. "picking a radio calls onSelect with its value", picked[1] and picked[1][1] == "g")
    check(p .. "onSelect gets the option", picked[1] and picked[1][2].text == "Gamma")
    state.sel = "g"
    root = openMenu(button)
    check(p .. "the menu is rebuilt from fresh options", selectedTexts(root) == "Gamma", selectedTexts(root))
    dd:SetText("Shown text")
    check(p .. "SetText overrides the button text", button.overrideText == "Shown text", button.overrideText)
    dd:SetPoint("TOPLEFT", -8, -26)
    check(p .. "SetPoint positions the dropdown's frame", #dd.frame.points == 1)
    dd:Hide()
    check(p .. "Hide hides it", not dd:IsShown())
    dd:Show()
    check(p .. "Show shows it", dd:IsShown())
    local other = addon.Widgets.CreateDropdown(holder, "TestDropdown2", 150)
    other:SetPoint("LEFT", dd, "RIGHT", -15, 0)
    check(p .. "anchoring to a dropdown uses its frame", other.frame.points[1][2] == dd.frame,
        tostring(other.frame.points[1][2]))
end)

section("dropdown classic", function()
    local p = "dropdown classic: "
    local addon = load("classic")
    check(p .. "client family is classic", addon.ClientFamily == "classic", addon.ClientFamily)
    local holder = CreateFrame("Frame", "Holder", UIParent)
    local dd = addon.Widgets.CreateDropdown(holder, "TestDropdown", 160)
    local frame = _G.TestDropdown
    check(p .. "creates a UIDropDownMenuTemplate frame",
        frame and frame.ftype == "Frame" and frame.template == "UIDropDownMenuTemplate")
    check(p .. "the frame is the dropdown's frame", dd.frame == frame)
    check(p .. "width set through UIDropDownMenu_SetWidth", env.dd.widths[frame] == 160, env.dd.widths[frame])
    local state, picked = { sel = "a" }, {}
    dd:SetOptions(optionsABC(state), function(value) picked[#picked + 1] = value end)
    local buttons = classicButtons(frame)
    check(p .. "one button per option, separator included", #buttons == 4, #buttons)
    check(p .. "button texts", buttonTexts(buttons) == "Alpha|nil|Beta|Gamma", buttonTexts(buttons))
    check(p .. "separator is disabled and not checkable",
        buttons[2].disabled == true and buttons[2].notCheckable == true)
    check(p .. "checked state", buttons[1].checked == true and buttons[3].checked == false)
    check(p .. "values kept", buttons[1].value == "a" and buttons[3].value == 2)
    buttons[3].func()
    check(p .. "func calls onSelect with the value", picked[1] == 2, picked[1])
    dd:SetText("Hello")
    check(p .. "SetText uses UIDropDownMenu_SetText", env.dd.texts[frame] == "Hello", env.dd.texts[frame])
end)

-- ===========================================================================
-- 5. Call site: debug window dropdowns
-- ===========================================================================
section("debug dropdowns forever", function()
    local p = "debug dropdowns forever: "
    local addon = load("forever", { init = true })
    addon:CreateDebugFrame()
    local frame = addon.debugFrame
    local filter = _G.LazyProfDebugFilterDropdown
    local bracket = _G.LazyProfDebugBracketDropdown
    check(p .. "filter is a DropdownButton", filter and filter.ftype == "DropdownButton")
    check(p .. "bracket is a DropdownButton", bracket and bracket.ftype == "DropdownButton")
    check(p .. "filter text", filter.overrideText == "All Categories", filter.overrideText)
    check(p .. "bracket dropdown starts hidden", not frame.bracketDropdown:IsShown())
    local root = openMenu(filter)
    check(p .. "filter options", radioTexts(root) ==
        "All Categories|Pathfinder Scoring|Pathfinder Core|UI Updates|Professions|Pricing|Arrow", radioTexts(root))
    check(p .. "filter divider after All Categories", root.items[2] and root.items[2].divider)
    check(p .. "All Categories selected", selectedTexts(root) == "All Categories", selectedTexts(root))
    addon.Pathfinder.currentPath = { currentSkill = 80 }
    radioNamed(root, "Pathfinder Scoring").setSelected(radioNamed(root, "Pathfinder Scoring").data)
    check(p .. "scoring filter set", addon.debugFilter == "scoring", addon.debugFilter)
    check(p .. "filter text follows", filter.overrideText == "Pathfinder Scoring", filter.overrideText)
    check(p .. "bracket dropdown shown for scoring", frame.bracketDropdown:IsShown())
    check(p .. "bracket auto-selected from skill", addon.debugScoringBracket == 2
        and bracket.overrideText == "75-150", bracket.overrideText)
    local broot = openMenu(bracket)
    check(p .. "bracket options", radioTexts(broot) == "All Skill Levels|1-75|75-150", radioTexts(broot))
    check(p .. "bracket selected", selectedTexts(broot) == "75-150", selectedTexts(broot))
    radioNamed(broot, "All Skill Levels").setSelected(radioNamed(broot, "All Skill Levels").data)
    check(p .. "all skill levels", addon.debugScoringBracket == nil and bracket.overrideText == "All Skill Levels")
    root = openMenu(filter)
    radioNamed(root, "All Categories").setSelected(radioNamed(root, "All Categories").data)
    check(p .. "all categories", addon.debugFilter == nil and not frame.bracketDropdown:IsShown())
    check(p .. "window refreshed on each pick", env.updates == 3, env.updates)
end)

section("debug dropdowns classic", function()
    local p = "debug dropdowns classic: "
    local addon = load("classic", { init = true })
    addon:CreateDebugFrame()
    local frame = addon.debugFrame
    local filter = _G.LazyProfDebugFilterDropdown
    local bracket = _G.LazyProfDebugBracketDropdown
    check(p .. "filter is a UIDropDownMenuTemplate frame", filter and filter.template == "UIDropDownMenuTemplate")
    check(p .. "filter at TOPLEFT 100, -3", filter.points[1][1] == "TOPLEFT" and filter.points[1][2] == 100
        and filter.points[1][3] == -3)
    check(p .. "bracket right of filter", bracket.points[1][1] == "LEFT" and bracket.points[1][2] == filter
        and bracket.points[1][3] == "RIGHT" and bracket.points[1][4] == -15)
    check(p .. "widths 150", env.dd.widths[filter] == 150 and env.dd.widths[bracket] == 150)
    check(p .. "texts", env.dd.texts[filter] == "All Categories" and env.dd.texts[bracket] == "All Skill Levels")
    check(p .. "bracket hidden", not bracket.shown)
    local buttons = classicButtons(filter)
    check(p .. "filter has 8 buttons", #buttons == 8, #buttons)
    check(p .. "separator", buttons[2].disabled == true and buttons[2].notCheckable == true)
    check(p .. "All Categories checked", buttons[1].checked == true and buttons[3].checked == false)
    buttons[3].func()  -- scoring
    check(p .. "scoring picked", addon.debugFilter == "scoring" and env.dd.texts[filter] == "Pathfinder Scoring")
    check(p .. "bracket shown", bracket.shown)
    local bb = classicButtons(bracket)
    check(p .. "bracket buttons", buttonTexts(bb) == "All Skill Levels|1-75|75-150", buttonTexts(bb))
    bb[2].func()
    check(p .. "bracket picked", addon.debugScoringBracket == 1 and env.dd.texts[bracket] == "1-75")
    buttons = classicButtons(filter)
    buttons[1].func()
    check(p .. "all categories hides bracket", addon.debugFilter == nil and not bracket.shown
        and env.dd.texts[bracket] == "All Skill Levels")
end)

-- ===========================================================================
-- 8. TOC wiring
-- ===========================================================================
section("toc", function()
    local fh = assert(io.open("LazyProf.toc", "r"))
    local toc = fh:read("*a")
    fh:close()
    local panelAt = toc:find("Modules\\UI\\GuideWindow.lua", 1, true)
    for _, name in ipairs({ "RowPool", "Kit", "SumBoxes", "Dropdown", "Controls", "Slider", "Tabs", "RowList" }) do
        local at = toc:find("Modules\\UI\\Widgets\\" .. name .. ".lua", 1, true)
        check("toc: " .. name .. " loads before the window", at and panelAt and at < panelAt)
    end
end)

-- ===========================================================================
-- 9. The kit: fonts, coin amounts, boxes, badges, buttons (on the shared fake UI)
-- ===========================================================================
section("kit", function()
    local T = {
        eq = function(name, got, want)
            check("kit: " .. name, got == want, "got " .. tostring(got) .. ", want " .. tostring(want))
        end,
    }
    local ui = require("scripts.lib.fakeui").install({ family = "forever" })
    local addon = { ClientFamily = "forever", Widgets = {} }
    for _, path in ipairs({ "Modules/UI/Widgets/RowPool.lua", "Modules/UI/Widgets/Kit.lua" }) do
        assert(loadfile(path))("LazyProf", addon)
    end
    local W = addon.Widgets
    local parent = CreateFrame("Frame", nil, UIParent)

    local G = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
    local S = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
    local C = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"
    T.eq("coins: three units", W.Coins("65g 49s 63c"), "65" .. G .. " 49" .. S .. " 63" .. C)
    T.eq("coins: a sign stays", W.Coins("+3g 35s"), "+3" .. G .. " 35" .. S)
    T.eq("coins: in a sentence", W.Coins("Sells for 1g 39s 78c each (vendor)"),
        "Sells for 1" .. G .. " 39" .. S .. " 78" .. C .. " each (vendor)")
    T.eq("coins: a craft count is not money", W.Coins("12x Blue Suede Shoulders"), "12x Blue Suede Shoulders")
    T.eq("coins: a reagent count is not money", W.Coins("120 Rugged Leather (buy 116)"), "120 Rugged Leather (buy 116)")
    T.eq("coins: a percent sign is harmless", W.Coins("Plan 15% extra crafts"), "Plan 15% extra crafts")
    T.eq("coins: right after a colour code", W.Coins("|cff66ff6640s|r"), "|cff66ff6640" .. S .. "|r")
    T.eq("coins: a colour code's own digits stay", W.Coins("|cff12345cDye|r"), "|cff12345cDye|r")
    T.eq("coins: not a string", W.Coins(nil), nil)
    addon.Client = { ColorblindMode = function() return true end }
    T.eq("coins: letters stay in colour-blind mode", W.Coins("5g 2s"), "5g 2s")
    -- Every text a row sets goes through here: one without money (no digit
    -- right before g, s or c) comes back at once, the client not asked.
    local asked = 0
    addon.Client = { ColorblindMode = function() asked = asked + 1; return false end }
    T.eq("coins: a text without money comes back as it is", W.Coins("12x Blue Suede Shoulders (buy 116)"),
        "12x Blue Suede Shoulders (buy 116)")
    T.eq("coins: and the client is not asked", asked, 0)
    T.eq("coins: a text with money still converts", W.Coins("5g 2s"), "5" .. G .. " 2" .. S)
    T.eq("coins: then the client is asked once", asked, 1)
    addon.Client = nil

    T.eq("fonts: a role", W.Font("title"), "GameFontNormal")
    T.eq("fonts: a font name passes through", W.Font("GameFontRed"), "GameFontRed")

    local box = W.CreateBox(parent, "current")
    T.eq("box: the tooltip border", box.backdrop.edgeFile, "Interface\\Tooltips\\UI-Tooltip-Border")
    T.eq("box: gold edge when current", table.concat(box.backdropBorderColor, ","), "1,0.82,0,1")
    box:SetStyle("nonsense")
    T.eq("box: an unknown style is plain", box.style, "plain")
    -- The profit view's two notices: an auction outcome (potential) and a warning.
    box:SetStyle("potential")
    T.eq("box: the potential style exists", box.style, "potential")
    T.eq("box: potential is a blue fill", table.concat(box.backdropColor, ","), "0.1,0.25,0.45,0.3")
    T.eq("box: with a blue edge", table.concat(box.backdropBorderColor, ","), "0.4,0.7,1,1")
    box:SetStyle("warn")
    T.eq("box: the warn style exists", box.style, "warn")
    T.eq("box: warn is an amber fill", table.concat(box.backdropColor, ","), "0.4,0.22,0.02,0.3")
    T.eq("box: with an orange edge", table.concat(box.backdropBorderColor, ","), "1,0.55,0.1,1")

    local badge = W.CreateBadge(parent)
    badge:Set("2", "current")
    T.eq("badge: its number", badge.text.text, "2")
    T.eq("badge: 20 across", badge.width, 20)
    T.eq("badge: its style", badge.style, "current")

    local clicked = 0
    local b = W.CreateButton(parent, "Use", function() clicked = clicked + 1 end)
    T.eq("button: 22 high", b.height, 22)
    T.eq("button: never narrower than 58", b.width, 58)
    T.eq("button: the normal font", b.normalFont, "GameFontNormal")
    ui.fire(b, "OnClick")
    T.eq("button: a click calls back", clicked, 1)
    W.SetButton(b, "Other recipes (42)", true)
    T.eq("button: as wide as its label + 24", b.width, 18 * 6 + 24)
    T.eq("button: held down when pressed", b.buttonState, "PUSHED")
    -- The stock template swaps its art in OnEnable and OnDisable.
    b = W.CreateButton(parent, "Add 1 to Shopping")
    local art = "up"
    b:SetScript("OnEnable", function() art = "up" end)
    b:SetScript("OnDisable", function() art = "disabled" end)
    b:SetEnabled(false)
    W.SetButton(b, "Add 2 to Shopping")
    T.eq("button: a new label leaves it disabled", b:IsEnabled(), false)
    b:SetEnabled(true)
    T.eq("button: enabled again, it has the art of an enabled one", art, "up")

    local link = W.CreateTextButton(parent)
    link:Set("Details", "down")
    T.eq("text button: its label", link.label.text, "Details")
    T.eq("text button: the down arrow", link.arrow.texture, "Interface\\Buttons\\Arrow-Down-Up")
    link:Set("Compare")
    T.eq("text button: no arrow asked, none shown", link.arrow.shown, false)

    local r = ui.newRegion("FontString")
    r:SetText("5" .. G .. " |cff66ff66ab|r")
    T.eq("fake ui: a texture counts as two characters, a colour code as none", r:GetStringWidth(), (1 + 2 + 1 + 2) * 6)
end)

-- ===========================================================================
-- 10. Row list: cards, rail, coins, tooltip anchor
-- ===========================================================================
section("rowlist cards", function()
    local T = {
        eq = function(name, got, want)
            check(name, got == want, "got " .. tostring(got) .. ", want " .. tostring(want))
        end,
        check = check,
    }
    local ui = require("scripts.lib.fakeui").install({ family = "forever" })
    local addon = { ClientFamily = "forever", Widgets = {} }
    for _, path in ipairs({ "Modules/UI/Widgets/RowPool.lua", "Modules/UI/Widgets/Kit.lua",
        "Modules/UI/Widgets/Controls.lua", "Modules/UI/Widgets/RowList.lua" }) do
        assert(loadfile(path))("LazyProf", addon)
    end
    local W = addon.Widgets
    local parent = CreateFrame("Frame", nil, UIParent)
    local list = W.CreateRowList(parent, "KitCards")
    list:SetWidth(400)
    local rows = {
        { kind = "line", text = "a", card = "one", cardStyle = "current", badge = { text = "1", style = "current" } },
        { kind = "line", text = "b", card = "one" },
        { kind = "line", text = "c", card = "two", badge = { text = "2", style = "plain" } },
        { kind = "line", text = "hint" },
    }
    list:Render(rows)
    T.eq("cards: one frame per group", #list.cards, 2)
    T.eq("cards: the first holds rows 1 and 2", list.cards[1].first .. "-" .. list.cards[1].last, "1-2")
    T.eq("cards: its style", list.cards[1].frame.style, "current")
    T.eq("cards: no style given is plain", list.cards[2].frame.style, "plain")
    T.eq("cards: as tall as its rows and padding", list.cards[1].height, 20 + 20 + 2 * 6)
    T.eq("cards: 8 between frames", list.cards[2].top - (list.cards[1].top + list.cards[1].height), 8)
    T.eq("cards: rows start inside the frame", list.rows[1].points[1][4], 26 + 8)
    T.eq("cards: and are narrower by rail and padding", list.rows[1].width, 400 - 26 - 16)
    T.eq("cards: a row outside starts at the rail", list.rows[4].points[1][4], 26)
    T.eq("cards: a row after a card has the gap above", -list.rows[4].points[1][5],
        list.cards[2].top + list.cards[2].height + 8)
    T.check("cards: the frame is under its rows", list.cards[1].frame.level < list.rows[1].level)
    T.eq("rail: shown", list.railShown, true)
    T.eq("rail: the second badge", list.cards[2].badge.text.text, "2")
    T.eq("rail: its style", list.cards[2].badge.style, "plain")
    T.eq("rail: the line is drawn with two badges", list.rail.shown, true)

    list:Render({ { kind = "line", text = "a", card = "x" } })
    T.eq("rail: none without badges", list.railShown, false)
    T.eq("rail: no line either", list.rail.shown, false)
    T.eq("cards: rows start at the padding then", list.rows[1].points[1][4], 8)

    local many = {}
    for i = 1, 30 do many[i] = { kind = "line", text = "s" .. i, card = "c" .. i, badge = { text = tostring(i) } } end
    list:Render(many)
    local old = list.cards[30].frame
    list:Render({ { kind = "line", text = "plain" } })
    T.eq("cards: none left after a plain render", #list.cards, 0)
    T.eq("cards: an earlier frame is hidden", old.shown, false)
    T.eq("rail: gone too", list.railShown, false)

    -- A card's frame dimmed from its first row (cardAlpha); a frame reused
    -- without it is at full strength again.
    list:Render({ { kind = "line", text = "done", card = "d", cardAlpha = 0.5 }, { kind = "line", text = "x", card = "d" } })
    T.eq("cards: dimmed by cardAlpha", list.cards[1].frame.alpha, 0.5)
    local dimmedFrame = list.cards[1].frame
    list:Render({ { kind = "line", text = "next", card = "n" } })
    T.check("fixture: the same frame", list.cards[1].frame == dimmedFrame)
    T.eq("cards: full strength without cardAlpha", list.cards[1].frame.alpha, 1)

    -- A line with a box inside a card (the "Learn first" strip of a step):
    -- the card's frame under the box, the box under the row, badges on top.
    list:Render({
        { kind = "line", text = "step", card = "s", badge = { text = "1" } },
        { kind = "line", text = "Learn first: trainer", card = "s", box = "learn" },
    })
    local strip = list.rows[2]
    T.check("levels: the card's frame under the strip's box", list.cards[1].frame.level < strip.box.level,
        list.cards[1].frame.level .. " / " .. strip.box.level)
    T.check("levels: the box under its row", strip.box.level < strip.level, strip.box.level .. " / " .. strip.level)
    T.check("levels: the rail's badge above the rows", list.cards[1].badge.level > list.rows[1].level)
    -- The box is a child of the list's content, not of its row: it takes the
    -- row's alpha itself (a finished step's "Learn first" strip is dimmed
    -- with the step), and full strength again on a row without one.
    list:Render({
        { kind = "line", text = "step", card = "s", cardAlpha = 0.5, alpha = 0.5 },
        { kind = "line", text = "Learn first: trainer", card = "s", box = "learn", alpha = 0.5 },
    })
    strip = list.rows[2]
    T.eq("box: dimmed with its row", strip.box.alpha, 0.5)
    list:Render({
        { kind = "line", text = "step", card = "s" },
        { kind = "line", text = "Learn first: trainer", card = "s", box = "learn" },
    })
    T.check("fixture: the same box", list.rows[2].box == strip.box)
    T.eq("box: full strength on a row without an alpha", list.rows[2].box.alpha, 1)

    local desc = { kind = "line", text = "Sells for 1g each", right = "5s", tooltip = { { text = "Cost 2c" } } }
    list:Render({ desc })
    T.check("coins: in a row's text", list.rows[1].text.text:find("UI-GoldIcon", 1, true) ~= nil)
    T.check("coins: in its right text", list.rows[1].right.text:find("UI-SilverIcon", 1, true) ~= nil)
    T.eq("coins: the descriptor keeps the plain text", desc.text, "Sells for 1g each")
    ui.fire(list.rows[1], "OnEnter")
    T.eq("tooltip: stock anchor without one set", ui.tooltip.anchor, "ANCHOR_RIGHT")
    list:SetTooltipAnchor(parent)
    ui.fire(list.rows[1], "OnEnter")
    T.eq("tooltip: no stock anchor", ui.tooltip.anchor, "ANCHOR_NONE")
    T.eq("tooltip: top at the row's top", ui.tooltip.points[1][1] .. ui.tooltip.points[1][3], "TOPTOP")
    T.eq("tooltip: beside the anchor frame", ui.tooltip.points[2][2], parent)
    T.check("coins: in tooltip lines", ui.tooltip.lines[1].text:find("UI-CopperIcon", 1, true) ~= nil)
end)

-- ===========================================================================
-- 11. Row list: step, chips, actions, group and pick rows, line extras
-- ===========================================================================
section("rowlist kinds", function()
    local T = {
        eq = function(name, got, want)
            check(name, got == want, "got " .. tostring(got) .. ", want " .. tostring(want))
        end,
        check = check,
    }
    local ui = require("scripts.lib.fakeui").install({ family = "forever" })
    local addon = { ClientFamily = "forever", Widgets = {} }
    for _, path in ipairs({ "Modules/UI/Widgets/RowPool.lua", "Modules/UI/Widgets/Kit.lua",
        "Modules/UI/Widgets/Controls.lua", "Modules/UI/Widgets/RowList.lua" }) do
        assert(loadfile(path))("LazyProf", addon)
    end
    local W = addon.Widgets
    local parent = CreateFrame("Frame", nil, UIParent)
    local list = W.CreateRowList(parent, "KitKinds")
list:SetWidth(300)
local toggled, clicked = 0, 0
list:Render({ { kind = "step", icon = "icon1", text = "12x Blue Suede Shoulders", color = { 1, 1, 0 }, tag = "NOW",
    sub = "Skill 282 to 290", amount = "26g 87s 68c", caption = "reagents to buy",
    onClick = function() clicked = clicked + 1 end } })
local row = list.rows[1]
T.eq("step: 44 high", row.height, 44)
T.eq("step: its title", row.title.text, "12x Blue Suede Shoulders")
T.eq("step: the tag", row.tag.text.text, "NOW")
T.check("step: the amount as coins", row.amount.text:find("UI-GoldIcon", 1, true) ~= nil)
T.eq("step: the caption", row.caption.text, "reagents to buy")
ui.fire(row, "OnClick", "LeftButton")
T.eq("step: a click reaches the row", clicked, 1)
list:Render({ { kind = "step", text = "10x Blue Suede Hat" } })
T.eq("step: no tag asked, none shown", list.rows[1].tag.shown, false)

-- A step's skill line wraps in the room left of the amount / caption column;
-- the row grows with it, 44 the least.
local longSub = { kind = "step", text = "73x Boots", amount = "73s", caption = "reagents to buy",
    sub = "Skill 152 to 225 - orange until 175, yellow until 200, then green" }
list:Render({ longSub })
row = list.rows[1]
T.check("step: the skill line wraps", row.sub.wordWrap == true)
-- (on the fake UI the caption is 15 characters, 90 wide)
T.eq("step: in the room left of the amount and caption", row.sub.width, 300 - 40 - (90 + 12))
T.check("fixture: longer than its room", row.sub:GetUnboundedStringWidth() > row.sub.width)
row.sub.stringHeight = 36   -- three lines on screen
list:Render({ longSub })
T.eq("step: the row grows with its skill line", list.rows[1].height, 24 + 36 + 8)
row.sub.stringHeight = 12   -- one line
list:Render({ { kind = "step", text = "12x Shoulders", amount = "27g", caption = "reagents to buy", sub = "Skill 282 to 290" } })
T.eq("step: a one-line skill line keeps 44", list.rows[1].height, 44)
row.sub.stringHeight = nil

-- A step's title wraps in the same room (left of the amount / caption
-- column) instead of being cut; its tag stays after it, level with its last
-- line, never over the amount; the skill line moves down under a title on
-- two lines and the row grows. A short title keeps its line and the row 44.
local longTitle = { kind = "step", text = "15x Enchant Bracer - Greater Intellect", tag = "NOW",
    amount = "1g 2s 3c", caption = "reagents to buy", sub = "Skill 1 to 2" }
list:Render({ longTitle })
row = list.rows[1]
T.check("step: the title wraps", row.title.wordWrap == true)
-- (room 300 - 40 - (90 + 12) = 158, the tag's plate 18 + 10 and 6 before it)
T.eq("step: the title's room is left of the column, less the tag", row.title.width, 158 - 34)
T.check("fixture: the title is longer than its room", row.title:GetUnboundedStringWidth() > row.title.width)
T.eq("step: the tag after the title", row.tag.points[1][4], 40 + 124 + 6)
T.check("step: the tag never over the amount", row.tag.points[1][4] + row.tag.width <= 300 - 4 - row.amount.width)
T.eq("step: a title on one line keeps 44", row.height, 44)
row.title.stringHeight = 28   -- two lines on screen
list:Render({ longTitle })
T.eq("step: the row grows with its title", list.rows[1].height, (6 + 28 + 4) + 0 + 8)
T.eq("step: the skill line under the title's last line", list.rows[1].sub.points[1][5], -(6 + 28 + 4))
T.eq("step: the tag level with the title's last line", list.rows[1].tag.points[1][5], -(6 + 28 - 7))
row.title.stringHeight = nil
list:Render({ { kind = "step", text = "7x Hat", tag = "NOW", amount = "27g", caption = "reagents to buy", sub = "Skill 1 to 2" } })
row = list.rows[1]
T.eq("step: a short title is as wide as its text", row.title.width, 36)
T.eq("step: its tag right after it", row.tag.points[1][4], 40 + 36 + 6)
T.eq("step: a short title keeps 44", row.height, 44)

-- Chips wrap as wholes (one that does not fit starts the next line, never
-- breaks inside its name), and a chip without an icon shows none.
list:SetWidth(340)
list:Render({ { kind = "chips", onClick = function() clicked = clicked + 1 end,
    chips = { { icon = "i1", text = "120 Rugged Leather", tag = "buy 116", itemId = 8170 },
              { text = "12 Rune Thread", tag = "buy 12" },
              { icon = "i3", text = "24 Blue Dye", check = true, color = { 0.4, 1, 0.4 } } },
    toggle = { text = "Details", onClick = function() toggled = toggled + 1 end } } })
row = list.rows[1]
-- widths on the fake UI: 184, 154 and 102; room 340 - (42 + 16) - 8 = 274
T.eq("chips: the second starts a new line", row.chips[2].points[1][5], -20)
T.eq("chips: at the left edge", row.chips[2].points[1][4], 0)
T.eq("chips: the third joins it", row.chips[3].points[1][4], 154 + 14)
T.eq("chips: the row grows", row.height, 2 * 20 + 4)
T.eq("chips: no icon, none shown", row.chips[2].icon.shown, false)
T.eq("chips: the tag", row.chips[1].tag.text.text, "buy 116")
T.eq("chips: a tick when covered", row.chips[3].check.shown, true)
ui.fire(row.chips[1], "OnEnter")
T.eq("chips: the item's tooltip", ui.tooltip.itemId, 8170)
ui.fire(row.toggle, "OnClick")
T.eq("chips: the toggle calls back", toggled, 1)

list:Render({ { kind = "actions", buttons = { { text = "Recipe details", onClick = function() clicked = 10 end },
    { text = "Other recipes (42)", pressed = true } }, toggle = { text = "Hide details", up = true } } })
row = list.rows[1]
T.eq("actions: 22 high buttons", row.buttons[1].height, 22)
T.eq("actions: the second is held down", row.buttons[2].buttonState, "PUSHED")
T.eq("actions: the up arrow", row.toggle.arrow.texture, "Interface\\Buttons\\Arrow-Up-Up")
ui.fire(row.buttons[1], "OnClick")
T.eq("actions: a button calls back", clicked, 10)

list:Render({ { kind = "group", icon = "bag", text = "Buy", right = "61g 29s 48c" } })
T.eq("group: its title", list.rows[1].text.text, "Buy")
T.check("group: the total as coins", list.rows[1].right.text:find("UI-GoldIcon", 1, true) ~= nil)

local used = 0
list:Render({ { kind = "pick", icon = "i", text = "Heavy Scorpid Leggings", sub = "to learn: 55s 90c",
    right = "+3g 35s", right2 = "same crafts", button = { text = "Use", onClick = function() used = used + 1 end } } })
row = list.rows[1]
T.eq("pick: 40 high", row.height, 40)
T.eq("pick: a full-size button", row.button.height, 22)
T.eq("pick: second right line", row.right2.text, "same crafts")
ui.fire(row.button, "OnClick")
T.eq("pick: Use calls back", used, 1)

-- A pick row's name and its line under it wrap left of the right texts and
-- the button instead of being cut; the row grows with them, 40 the least.
local longPick = { kind = "pick", icon = "i", text = "Heavy Scorpid Leggings of the Long Name", sub = "to learn: 55s 90c",
    right = "+3g 35s", right2 = "same crafts", button = { text = "Use" } }
list:Render({ longPick })
row = list.rows[1]
-- (room 340 - 36 - (4 + 58 + 8) - (66 + 8) = 160: the button and the wider right text)
T.check("pick: the name wraps", row.text.wordWrap == true)
T.eq("pick: in the room left of the right texts and the button", row.text.width, 160)
T.check("fixture: the name is longer than its room", row.text:GetUnboundedStringWidth() > row.text.width)
T.check("pick: its line under it wraps too", row.sub.wordWrap == true and row.sub.width == 160)
T.eq("pick: one line each keeps 40", row.height, 40)
row.text.stringHeight = 28   -- two lines on screen
list:Render({ longPick })
T.eq("pick: the row grows with its name", list.rows[1].height, (6 + 28 + 3) + 0 + 6)
T.eq("pick: the line under it moves down", list.rows[1].sub.points[1][5], -(6 + 28 + 3))
row.text.stringHeight = nil
row.sub.stringHeight = 24     -- the line under it on two lines
list:Render({ longPick })
T.eq("pick: the row grows with the line under the name", list.rows[1].height, 23 + 24 + 6)
row.sub.stringHeight = nil

-- A wrapped line with an action: its text ends before the action.
list:SetWidth(300)
list:Render({ { kind = "line", wrap = true, text = "Close alternative: Heavy Scorpid Leggings (learn 9c), +9c",
    action = { text = "Compare" } } })
row = list.rows[1]
T.eq("line: a wrapped text ends before its action", row.text.width, 300 - 4 - (4 + row.action.width + 6))
T.check("line: and wraps", row.text.wordWrap == true)

local compared = 0
list:Render({ { kind = "line", box = "learn", text = "for steps", badges = { "1", "2" }, after = ", to make Bolt",
    action = { text = "Compare", onClick = function() compared = compared + 1 end } } })
row = list.rows[1]
T.eq("line: a box of that style", row.box.style, "learn")
T.eq("line: two badges", row.badges[2].text.text, "2")
T.eq("line: badges are 14", row.badges[1].width, 14)
T.eq("line: the text after them", row.after.text, ", to make Bolt")
ui.fire(row.action, "OnClick")
T.eq("line: the action calls back", compared, 1)
list:Render({ { kind = "line", text = "item", link = "|Hitem:8170|h[Rugged Leather]|h",
    action = { text = "Compare", onClick = function() compared = compared + 1 end } } })
ui.shift = true
ui.fire(list.rows[1], "OnClick", "LeftButton")
ui.shift = false
T.eq("line: shift-click still links the item", ui.linked, "|Hitem:8170|h[Rugged Leather]|h")
ui.fire(list.rows[1].action, "OnClick")
T.eq("line: and the action still fires", compared, 2)
list:Render({ { kind = "line", text = "plain" } })
T.eq("line: a reused row drops its box", list.rows[1].box.shown, false)

-- A line's button with full = true is the kit's full-size stock button (22
-- high, the normal font, as wide as its label needs) on a row of 26 at
-- least; without it, the small button as before (the same row serves both).
local resets = 0
list:Render({ { kind = "line", text = "Your choice", button = { text = "Reset", full = true, onClick = function() resets = resets + 1 end } } })
row = list.rows[1]
local fullButton = row.button
T.eq("line: a full button is 22 high", fullButton.height, 22)
T.eq("line: in the normal font", fullButton.normalFont, "GameFontNormal")
T.eq("line: as wide as its label needs (the least width)", fullButton.width, 58)
T.eq("line: the row is 26 at least", row.height, 26)
T.check("line: right-aligned at the row's edge", fullButton.points[1][1] == "RIGHT" and fullButton.points[1][4] == -4)
ui.fire(fullButton, "OnClick", "LeftButton")
T.eq("line: the full button calls back", resets, 1)
list:Render({ { kind = "line", text = "Bolt", button = { text = "Use", width = 40 } } })
row = list.rows[1]
T.check("line: the same row gets its small button back", row.button ~= fullButton and row.button.height == 20
    and row.button.width == 40 and row.button.shown)
T.eq("line: the full one hidden", fullButton.shown, false)
T.eq("line: and the row 20 again", row.height, 20)
list:Render({ { kind = "line", text = "Your choice", button = { text = "Reset", full = true } } })
T.check("line: and the full one again after it", list.rows[1].button == fullButton and fullButton.shown == true)
list:Render({ { kind = "line", text = "plain" } })
T.check("line: a reused row hides a full button", fullButton.shown == false)

-- rightInset keeps that many pixels free at a line's right end, before its
-- right text (the panel's column title over a pick row's difference column).
list:Render({ { kind = "line", text = "Recipe", right = "Cost against the plan", rightInset = 66 } })
T.eq("line: rightInset keeps its room free", list.rows[1].right.points[1][4], -(4 + 66))
list:Render({ { kind = "line", text = "Recipe", right = "Cost" } })
T.eq("line: none without it", list.rows[1].right.points[1][4], -4)
-- A group head's total ends where the Cost column of the table under it ends.
list:Render({
    { kind = "group", text = "Buy", right = "1g", rightInset = W.RowListMetrics.COL_MARK_WIDTH - 4 },
    { kind = "cols", text = "Wool", cols = { "1", "0", "1", "1g" }, mark = "vendor" },
    { kind = "group", text = "Learn", right = "2g" },
})
T.eq("group: the total ends where the Cost column ends",
    list.rows[1].right.points[1][4], list.rows[2].cols[4].points[1][4])
T.eq("group: none without rightInset", list.rows[3].right.points[1][4], -4)
T.eq("metrics: the mark column's width", W.RowListMetrics.COL_MARK_WIDTH, 56)
T.eq("metrics: the number columns hold the titles apart", W.RowListMetrics.COL_NUMBER_WIDTH, 36)
T.eq("metrics: the room a pick row keeps for its button", W.RowListMetrics.PICK_BUTTON_ROOM,
    W.BUTTON_MIN_WIDTH + 8)
list:Render({ { kind = "pick", text = "Hat", right = "+1s", button = { text = "Use" } } })
T.eq("pick: its right texts end that room before the row's edge", list.rows[1].right.points[1][4],
    -(4 + W.RowListMetrics.PICK_BUTTON_ROOM))

    -- a pooled row carries nothing over to the next kind it serves
    list:Render({ { kind = "chips", chips = { { text = "a", check = true } }, toggle = { text = "T" } } })
    list:Render({ { kind = "chips", chips = {} } })
    T.eq("chips: a reused row hides the old chip", list.rows[1].chips[1].shown, false)
    T.eq("chips: and its toggle", list.rows[1].toggle.shown, false)
    list:Render({ { kind = "actions", buttons = { { text = "A" } } } })
    list:Render({ { kind = "actions", buttons = {} } })
    T.eq("actions: a reused row hides the old button", list.rows[1].buttons[1].shown, false)
    list:Render({ { kind = "line", text = "x", badges = { "1" }, after = "y", action = { text = "L" } } })
    list:Render({ { kind = "line", text = "x" } })
    T.eq("line: badges gone", list.rows[1].badges[1].shown, false)
    T.eq("line: after gone", list.rows[1].after.shown, false)
    T.eq("line: action gone", list.rows[1].action.shown, false)
end)

-- ===========================================================================
-- 11b. Row list: fold heads, a line's amount box, an editable cell, and
-- fields that must not stay on a reused row
-- ===========================================================================
section("rowlist folds, inputs, cells", function()
    local T = {
        eq = function(name, got, want)
            check(name, got == want, "got " .. tostring(got) .. ", want " .. tostring(want))
        end,
        check = check,
    }
    local ui = require("scripts.lib.fakeui").install({ family = "forever" })
    local addon = { ClientFamily = "forever", Widgets = {} }
    for _, path in ipairs({ "Modules/UI/Widgets/RowPool.lua", "Modules/UI/Widgets/Kit.lua",
        "Modules/UI/Widgets/Controls.lua", "Modules/UI/Widgets/RowList.lua" }) do
        assert(loadfile(path))("LazyProf", addon)
    end
    local W = addon.Widgets
    local list = W.CreateRowList(CreateFrame("Frame", nil, UIParent), "ProfitRows")
    list:SetWidth(416)
    local clicks = 0
    local function click() clicks = clicks + 1 end

    -- A fold head: a click on it or its chevron opens / closes.
    list:Render({ { kind = "group", text = "91 lose money", toggle = "closed", onClick = click } })
    local row = list.rows[1]
    T.eq("group: a chevron at the left", row.chevron.points[1][4], 4)
    T.eq("group: the text after it", row.text.points[1][4], 4 + 16 + 4)
    T.eq("group: closed points down", row.chevron.arrow.texture, "Interface\\Buttons\\Arrow-Down-Up")
    ui.fire(row, "OnClick", "LeftButton")
    ui.fire(row.chevron, "OnClick", "LeftButton")
    T.eq("group: both call onClick", clicks, 2)
    list:Render({ { kind = "group", text = "Buy", toggle = "open" } })
    T.eq("group: open points up", list.rows[1].chevron.arrow.texture, "Interface\\Buttons\\Arrow-Up-Up")
    list:Render({ { kind = "group", icon = "bag", text = "Buy" } })
    T.check("group: no toggle, no chevron", list.rows[1].chevron.shown == false)
    T.eq("group: the icon back at the edge", list.rows[1].icon.points[1][4], 2)
    T.eq("group: the text after the icon", list.rows[1].text.points[1][4], 22)

    -- A line's amount box, right after its text (the Crafts number).
    local committed = {}
    list:Render({ { kind = "line", text = "Crafts", after = "you buy:",
        input = { width = 40, text = "10", onCommit = function(t) committed[#committed + 1] = t; return true end } } })
    row = list.rows[1]
    local box = row.input
    T.eq("input: an edit box", box.ftype, "EditBox")
    T.eq("input: its text", box.text, "10")
    T.eq("input: its width", box.width, 40)
    -- ("Crafts" is 36 wide on the fake UI)
    T.eq("input: right after the text", box.points[1][4], 4 + 36 + 6)
    T.eq("input: the text after it", row.after.points[1][4], 4 + 36 + 6 + 40 + 6)
    T.eq("input: the row holds the box", row.height, 24)
    box:SetFocus()
    box.text = "25"
    ui.fire(box, "OnEnterPressed")
    T.eq("input: Enter commits the typed text", committed[1], "25")
    T.eq("input: and keeps it", box.text, "25")
    list:Render({ { kind = "line", text = "Crafts" } })
    T.check("input: a line without one hides it", list.rows[1].input.shown == false)
    T.eq("input: and is 20 high", list.rows[1].height, 20)

    -- An editable cell: an amount box over a reagent table cell.
    local typed = {}
    local function rows()
        return {
            { kind = "line", text = "a price must be more than 0c" },
            { kind = "cols", layout = "order", text = "Thick Leather", cols = { "100", "16", "4s 99c", "5s 28c" },
              colButtons = { [3] = { onClick = function() end } } },
        }
    end
    list:Render(rows())
    T.eq("edit: nothing edited", list:EditingCell(), nil)
    list:EditCell(2, 3, "4s 99c", function(t) typed[#typed + 1] = t; return true end)
    local edit = list.editBox
    T.check("edit: a box shown", edit ~= nil and edit.shown == true)
    T.check("edit: focused", edit:HasFocus() == true)
    T.eq("edit: with the text", edit.text, "4s 99c")
    T.eq("edit: as wide as the cell", edit.width, list.columnWidths.order[3])
    T.check("edit: over the cell", edit.points[1][1] == "RIGHT" and edit.points[1][2] == list.rows[2]
        and edit.points[1][4] == -(4 + list.columnWidths.order[4]))
    T.check("edit: above the rows", edit.level > list.rows[2].level)
    local r, c = list:EditingCell()
    T.eq("edit: which cell", tostring(r) .. "," .. tostring(c), "2,3")
    edit.text = "4s 50c"
    ui.fire(edit, "OnEnterPressed")
    T.eq("edit: Enter commits", typed[1], "4s 50c")
    T.check("edit: and closes", edit.shown == false and list:EditingCell() == nil)
    list:EditCell(2, 3, "4s 99c", function(t) typed[#typed + 1] = t; return true end)
    edit.text = "9g"
    ui.fire(edit, "OnEscapePressed")
    T.eq("edit: Escape drops it", #typed, 1)
    T.check("edit: and closes", edit.shown == false and list:EditingCell() == nil)
    list:EditCell(2, 3, "4s 99c", function(t) typed[#typed + 1] = t; return true end)
    list:Render(rows())
    T.check("edit: a render hides it", edit.shown == false and list:EditingCell() == nil)
    T.eq("edit: without committing", #typed, 1)
    list:EditCell(2, 9, "x", function() end)
    T.eq("edit: no such cell, no box", list:EditingCell(), nil)

    -- An open edit stays open when asked for a cell that is not there.
    list:Render(rows())
    list:EditCell(2, 3, "4s 99c", function() end)
    list:EditCell(2, 9, "x", function() end)
    r, c = list:EditingCell()
    T.eq("edit: a missing cell leaves the open edit alone", tostring(r) .. "," .. tostring(c), "2,3")
    T.check("edit: still shown", edit.shown == true)
    list:Render(rows())

    -- A long label: the amount box and the right text stay inside the row,
    -- apart.
    list:Render({ { kind = "line", text = "Crafts of the very long label that never ends in a narrow window", right = "1g 2s 3c",
        input = { width = 40, text = "10" } } })
    row = list.rows[1]
    local boxEnd = row.input.points[1][4] + row.input.width
    local rightLeft = 416 + row.right.points[1][4] - W.OneLineWidth(row.right)
    T.check("long label: the box ends before the right text", boxEnd + 6 <= rightLeft, boxEnd .. " vs " .. rightLeft)
    T.check("long label: the label ends before the box", row.text.points[1][4] + row.text.width + 6 <= row.input.points[1][4])

    -- The chevron's click area: 24 wide, as tall as the row.
    list:Render({ { kind = "group", text = "A", toggle = "closed" } })
    local fold = list.rows[1]
    function fold.chevron:SetHitRectInsets(...) self.hit = { ... } end
    list:Render({ { kind = "group", text = "A", toggle = "closed" } })
    T.eq("chevron reach: 24 wide", fold.chevron.width - fold.chevron.hit[1] - fold.chevron.hit[2], 24)
    T.eq("chevron reach: a fold head's whole height", fold.chevron.height - fold.chevron.hit[3] - fold.chevron.hit[4], 24)

    -- Every new field: drawn with it, then the same kind without it, shows
    -- nothing of it; drawn with it again, shows it again.
    local function nothing() end
    local cases = {
        { "group toggle", { kind = "group", text = "A", toggle = "open" }, function(x) return x.chevron.shown end },
        { "group icon", { kind = "group", text = "A", icon = "i" }, function(x) return x.icon.shown end },
        { "cols tag", { kind = "cols", layout = "order", text = "A", tag = "make" }, function(x) return x.tag.shown end },
        { "cols colSubs", { kind = "cols", layout = "order", text = "A", cols = { "1", "2" }, colSubs = { [2] = "made" } },
          function(x) return x.colSubs[2].shown or x.height == 30 or x.cols[2].points[1][5] ~= 0 end },
        { "cols colChecks", { kind = "cols", layout = "order", text = "A", cols = { "1" }, colChecks = { [1] = true } },
          function(x) return x.colTicks[1].shown or x.cols[1].width ~= 36 end },
        { "cols colButtons", { kind = "cols", layout = "order", text = "A", cols = { "1", "2" },
            colButtons = { [2] = { onClick = nothing } } }, function(x) return x.colButtons[2].shown end },
        { "cols colFonts", { kind = "cols", layout = "order", text = "A", cols = { "1", "2", "3" },
            colFonts = { [3] = "GameFontNormalSmall" } },
          function(x) return x.cols[3].font == "GameFontNormalSmall" or x.cols[3].font == _G.GameFontNormalSmall end },
        { "cols colColors", { kind = "cols", layout = "order", text = "A", cols = { "1", "2" },
            colColors = { [2] = { 1, 0.5, 0 } } }, function(x) return x.cols[2].color[2] ~= 1 end },
        { "line input", { kind = "line", text = "Crafts", input = { text = "10" } },
          function(x) return x.input.shown or x.height ~= 20 end },
    }
    for _, case in ipairs(cases) do
        local label, with, shows = case[1], case[2], case[3]
        local without = { kind = with.kind, text = with.text, layout = with.layout, cols = with.cols }
        list:Render({ with })
        local frame = list.rows[1]
        T.check("field " .. label .. ": shown when given", shows(frame) and true or false)
        list:Render({ without })
        T.check("field " .. label .. ": the same frame", list.rows[1] == frame)
        T.check("field " .. label .. ": nothing of it once gone", not shows(frame))
        list:Render({ with })
        T.check("field " .. label .. ": back when given again", shows(frame) and true or false)
    end

    -- A plate after a reagent's name ("make"); the name gives way to it.
    list:Render({ { kind = "cols", layout = "order", icon = "i", text = "2 Thick Hide", tag = "make",
        cols = { "0", "2", "9s 74c", "10s 31c" } } })
    row = list.rows[1]
    -- ("2 Thick Hide" is 72 wide on the fake UI, the plate 4 * 6 + 10)
    T.eq("cols tag: its text", row.tag.text.text, "make")
    T.eq("cols tag: right after the name", row.tag.points[1][4], 20 + 72 + 6)
    T.eq("cols tag: the name as wide as its text", row.text.width, 72)
    list:Render({ { kind = "cols", layout = "order", icon = "i", text = "2 Cured Thick Hide of a Very Long Name Indeed",
        tag = "make", cols = { "0", "2", "9s 74c", "10s 31c" } } })
    -- (columns at their floors: room 416 - 20 - (4 + 67 + 61 + 56 + 36) - 2 = 170, less the plate and its gap)
    T.eq("cols tag: a long name gives way to it", row.text.width, 170 - 34 - 6)
    list:Render({ { kind = "cols", layout = "order", text = "Wildvine", cols = { "0", "33c", "34c", "3s 26c" } } })
    T.check("cols tag: a reused row hides it", row.tag.shown == false)
end)

-- ===========================================================================
-- 12. One-line measure, and rows reused with a longer text
-- ===========================================================================
section("one-line measure", function()
    local ui = require("scripts.lib.fakeui").install({ family = "forever" })
    local addon = { ClientFamily = "forever", Widgets = {} }
    for _, path in ipairs({ "Modules/UI/Widgets/RowPool.lua", "Modules/UI/Widgets/Kit.lua",
        "Modules/UI/Widgets/Controls.lua", "Modules/UI/Widgets/RowList.lua" }) do
        assert(loadfile(path))("LazyProf", addon)
    end
    local W = addon.Widgets
    local parent = CreateFrame("Frame", nil, UIParent)

    -- As the client does when it wraps: the measure is bounded by the width
    -- the string was given earlier.
    local function bounded(fs)
        function fs:GetStringWidth()
            local w = self:GetUnboundedStringWidth()
            if self.width and self.width > 0 then return math.min(w, self.width) end
            return w
        end
    end

    local fs = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    bounded(fs)
    fs:SetText("Heavy Scorpid Leggings")
    fs:SetWidth(30)
    check("one-line: the bounded measure answers less", fs:GetStringWidth() == 30, tostring(fs:GetStringWidth()))
    check("one-line: Widgets.OneLineWidth gives the whole text",
        W.OneLineWidth(fs) == fs:GetUnboundedStringWidth() and W.OneLineWidth(fs) > 30, tostring(W.OneLineWidth(fs)))

    local list = W.CreateRowList(parent, "KitReuse")
    list:SetWidth(300)
    list:Render({ { kind = "step", text = "15x Enchant Bracer - Greater Intellect", amount = "1g", caption = "reagents to buy", sub = "Skill 1 to 2" } })
    local row = list.rows[1]
    bounded(row.amount); bounded(row.caption)
    list:Render({ { kind = "step", text = "15x Enchant Bracer - Greater Intellect", amount = "1g", caption = "reagents to buy", sub = "Skill 1 to 2" } })
    local firstTitle = row.title.width
    list:Render({ { kind = "step", text = "15x Enchant Bracer - Greater Intellect", amount = "1234g 56s 78c", caption = "reagents to buy", sub = "Skill 1 to 2" } })
    row = list.rows[1]
    check("step: a longer amount on a reused row is measured whole",
        row.amount.width == math.ceil(row.amount:GetUnboundedStringWidth()), tostring(row.amount.width))
    check("step: the title's room shrinks with it", row.title.width < firstTitle,
        tostring(row.title.width) .. " vs " .. tostring(firstTitle))

    list:Render({ { kind = "pick", text = "A long hat name for the pick row here", sub = "x", right = "+1s", right2 = "same", button = { text = "Use" } } })
    row = list.rows[1]
    bounded(row.right); bounded(row.right2)
    list:Render({ { kind = "pick", text = "A long hat name for the pick row here", sub = "x", right = "+1s", right2 = "same", button = { text = "Use" } } })
    local firstRoom = row.text.width
    list:Render({ { kind = "pick", text = "A long hat name for the pick row here", sub = "x",
        right = "+1234g 56s 78c", right2 = "same", button = { text = "Use" } } })
    row = list.rows[1]
    check("pick: a longer right text on a reused row is measured whole",
        row.right.width == math.ceil(row.right:GetUnboundedStringWidth()), tostring(row.right.width))
    check("pick: the name's room shrinks with it", row.text.width < firstRoom,
        tostring(row.text.width) .. " vs " .. tostring(firstRoom))
end)

-- ===========================================================================
-- 12. Sum boxes: three amounts that read as one sum
-- ===========================================================================
local function loadKit()
    local ui = require("scripts.lib.fakeui").install({ family = "forever" })
    local addon = { ClientFamily = "forever", Widgets = {} }
    for _, path in ipairs({ "Modules/UI/Widgets/Kit.lua", "Modules/UI/Widgets/SumBoxes.lua", "Modules/UI/Widgets/Controls.lua" }) do
        assert(loadfile(path))("LazyProf", addon)
    end
    return ui, addon.Widgets, CreateFrame("Frame", nil, UIParent)
end

section("sum boxes", function()
    local _, W, parent = loadKit()
    local GREEN, BLUE = { 0.4, 1, 0.4 }, { 0.4, 0.7, 1 }
    local BIG = "8888g 88s 88c"
    local sums = W.CreateSumBoxes(parent)
    check("sums: nothing filled in is no height", sums:Layout(12, 0, 436) == 0)
    local function cost(sale, spend, profit)
        return {
            boxes = {
                { key = "sale", caption = "Vendor pays", amount = sale, amountColor = GREEN, notes = {} },
                { key = "cost", caption = "Reagents", amount = spend, notes = { { label = "still to buy", amount = BIG } } },
                { key = "profit", caption = "Profit", amount = profit, amountColor = BLUE, strong = true,
                  notes = { { label = "at max prices", amount = BIG } } },
            },
            operators = { "-", "=" }, footnotes = {},
        }
    end
    sums:Fill(cost(BIG, BIG, BIG))
    local height = sums:Layout(12, 30, 436)
    local widths = {}
    for i, box in ipairs(sums.boxes) do
        widths[i] = box.frame.width
        local inner = box.frame.width - 16
        local regions = { box.caption, box.amount }
        for _, note in ipairs(box.notes) do
            regions[#regions + 1] = note.label
            regions[#regions + 1] = note.amount
        end
        for _, region in ipairs(regions) do
            local need = region:GetUnboundedStringWidth()
            check("sums: box " .. i .. ": '" .. region.text:gsub("|T.-|t", "$") .. "' has its room",
                region.width >= need and region.width <= inner, need .. " in " .. region.width .. " of " .. inner)
        end
        check("sums: box " .. i .. " as tall as the row", box.frame.height == height, tostring(box.frame.height))
    end
    -- (436 less two signs of 16 and four gaps of 4, in shares 1 : 1.15 : 1.15.)
    check("sums: the shares of the row", table.concat(widths, ",") == "117,135,136", table.concat(widths, ","))
    local first, last = sums.boxes[1].frame.points[1], sums.boxes[3].frame.points[1]
    check("sums: from the left given", first[2] == parent and first[4] == 12 and first[5] == -30)
    check("sums: to the end of the width", last[4] + widths[3] == 12 + 436, tostring(last[4]))
    check("sums: the height is without the top", height == sums:Layout(12, 0, 436))
    check("sums: the caller's colours", sums.boxes[1].amount.color[2] == 1 and sums.boxes[3].amount.color[3] == 1)
    check("sums: signs between the boxes", sums.operators[1].text .. sums.operators[2].text == "-=")

    sums:Fill(cost("57g 92s 50c", "-", "-"))
    sums:Layout(12, 0, 436)
    check("sums: an unknown sum is a dash", sums.boxes[2].amount.text == "-" and sums.boxes[3].amount.text == "-")
    sums:Fill({ boxes = {}, operators = {}, footnotes = {} })
    check("sums: emptied: all hidden", not sums.boxes[1].frame.shown and not sums.boxes[3].frame.shown
        and not sums.operators[1].shown)
end)

section("sum boxes: a plain result, notes with a colour and a tooltip", function()
    local ui, W, parent = loadKit()
    local sums = W.CreateSumBoxes(parent)
    local GOLD = { 1, 0.82, 0 }
    local function fill(plain, note)
        sums:Fill({
            boxes = { { key = "profit", caption = "Profit", amount = "1g", strong = true, plain = plain, notes = { note } } },
            operators = {}, footnotes = {},
        })
        sums:Layout(0, 0, 300)
        return sums.boxes[1], sums.boxes[1].notes[1]
    end
    local function rgb(color) return table.concat({ color[1], color[2], color[3] }, ",") end

    local box, note = fill(nil, { label = "at max prices", amount = "5g" })
    check("strong: the gold box", box.frame.style == "current", box.frame.style)
    check("strong: its caption gold", rgb(box.caption.color) == "1,0.82,0", rgb(box.caption.color))
    check("strong: the large amount", box.amount.font == "GameFontNormalLarge", box.amount.font)
    check("note: grey without a colour of its own", rgb(note.amount.color) == "0.7,0.7,0.7", rgb(note.amount.color))
    check("note: no mouse area without a tooltip", not (note.hover and note.hover.shown))

    box, note = fill(true, { label = "at max prices", amount = "5g", amountColor = GOLD, tooltip = "Pay at most 5g." })
    check("strong, plain: the plain frame", box.frame.style == "plain", box.frame.style)
    check("strong, plain: the grey caption", rgb(box.caption.color) == "0.7,0.7,0.7", rgb(box.caption.color))
    check("strong, plain: the large amount stays", box.amount.font == "GameFontNormalLarge", box.amount.font)
    check("note: the amount in its colour, the label grey",
        rgb(note.amount.color) == "1,0.82,0" and rgb(note.label.color) == "0.7,0.7,0.7", rgb(note.amount.color))
    local hover = note.hover
    check("note: a mouse area with a tooltip", hover and hover.shown and hover.mouse == true)
    check("note: over its line, the inside of the box wide", hover.width == box.frame.width - 16 and hover.height == 12
        and hover.points[1][5] == note.label.points[1][5], hover.width .. " x " .. hover.height)
    ui.fire(hover, "OnEnter")
    local line = ui.tooltip.lines[1]
    check("note: one line on enter, its money as coins", ui.tooltip.shown and #ui.tooltip.lines == 1
        and ui.tooltip:Text() == W.Coins("Pay at most 5g."), ui.tooltip:Text())
    check("note: white and wrapped", line.r == 1 and line.g == 1 and line.b == 1 and line.wrap == true)
    check("note: beside the note by default", ui.tooltip.owner == hover and ui.tooltip.anchor == "ANCHOR_RIGHT")
    ui.fire(hover, "OnLeave")
    check("note: gone on leave", ui.tooltip.shown == false)

    local window = CreateFrame("Frame", nil, UIParent)
    sums:SetTooltipAnchor(window)
    ui.fire(hover, "OnEnter")
    local beside
    for _, point in ipairs(ui.tooltip.points) do
        if point[1] == "LEFT" and point[2] == window and point[3] == "RIGHT" then beside = true end
    end
    check("note: right of the frame given", ui.tooltip.anchor == "ANCHOR_NONE" and beside)
    ui.fire(hover, "OnLeave")

    -- Label and amount too wide for one line: the area covers both lines.
    box, note = fill(true, { label = string.rep("long ", 8), amount = "8888g 88s 88c", tooltip = "x" })
    check("note: the area covers an amount on a line of its own", note.hover.height == 26, tostring(note.hover.height))

    box, note = fill(nil, { label = "unsold", amount = "1s" })
    check("note: used again without a tooltip: no mouse area, no colour", note.hover.shown == false
        and rgb(note.amount.color) == "0.7,0.7,0.7")
    check("strong again after plain: the gold box and caption", box.frame.style == "current" and rgb(box.caption.color) == "1,0.82,0")
    fill(nil, { label = "to buy", amount = "1s", tooltip = "y" })
    fill(nil, nil)
    check("note: a note no longer there leaves no mouse area", note.hover.shown == false)
end)

section("sum boxes: a look of their own", function()
    local _, W, parent = loadKit()
    local SAND, GOLD, WHITE = { 0.78, 0.73, 0.63 }, { 1, 0.82, 0 }, { 1, 1, 1 }
    local function rgb(region) return table.concat({ region.color[1], region.color[2], region.color[3] }, ",") end
    local cost = {
        boxes = {
            { key = "sale", caption = "Sold for", amount = "5g", notes = { { text = "11 sales" } } },
            { key = "cost", caption = "Spent", amount = "3g", notes = { { label = "crafting", amount = "2g" },
                { label = "fees", amount = "1g", amountColor = { 1, 0, 0 } } } },
            { key = "profit", caption = "Earned", amount = "2g", strong = true, notes = {} },
            { key = "profit", caption = "Beside", amount = "2g", strong = true, plain = true, notes = {} },
        },
        operators = { "-", "=", "=" }, footnotes = { { text = "a", color = { 0, 0, 1 } }, { text = "b" } },
    }
    local function draw(sums)
        sums:Fill(cost)
        return sums:Layout(0, 0, 560)
    end
    local function styles(sums)
        local out = {}
        for i, box in ipairs(sums.boxes) do out[i] = box.frame.style end
        return table.concat(out, ",")
    end

    local sums = W.CreateSumBoxes(parent)
    local plain = draw(sums)
    local plainRow, plainTop = sums.boxes[1].frame.height, sums.boxes[1].caption.points[1][5]
    local function today(name)
        check(name .. ": the usual frames", styles(sums) == "plain,plain,current,plain", styles(sums))
        check(name .. ": a grey caption, the result's gold", rgb(sums.boxes[1].caption) == "0.7,0.7,0.7"
            and rgb(sums.boxes[3].caption) == "1,0.82,0" and rgb(sums.boxes[4].caption) == "0.7,0.7,0.7")
        check(name .. ": grey notes", rgb(sums.boxes[1].notes[1].label) == "0.7,0.7,0.7"
            and rgb(sums.boxes[2].notes[1].amount) == "0.7,0.7,0.7")
        check(name .. ": the usual room", sums.boxes[1].frame.height == plainRow
            and sums.boxes[1].caption.points[1][5] == plainTop and plainTop == -6, tostring(plainTop))
    end
    today("no look")

    sums:SetLook({ box = "sum", strong = "sumGold", caption = GOLD, note = SAND, noteAmount = WHITE, padY = 4 })
    local low = draw(sums)
    check("look: the frames given", styles(sums) == "sum,sum,sumGold,sum", styles(sums))
    check("look: every caption in its colour", rgb(sums.boxes[1].caption) == "1,0.82,0" and rgb(sums.boxes[3].caption) == "1,0.82,0"
        and rgb(sums.boxes[4].caption) == "1,0.82,0")
    check("look: notes", rgb(sums.boxes[1].notes[1].label) == "0.78,0.73,0.63" and rgb(sums.boxes[2].notes[1].label) == "0.78,0.73,0.63")
    check("look: a note's amount", rgb(sums.boxes[2].notes[1].amount) == "1,1,1", rgb(sums.boxes[2].notes[1].amount))
    check("look: an amount's own colour wins", rgb(sums.boxes[2].notes[2].amount) == "1,0,0")
    check("look: the row 4 lower", sums.boxes[1].frame.height == plainRow - 4 and low == plain - 4, low .. " vs " .. plain)
    check("look: 4 of room above", sums.boxes[1].caption.points[1][5] == -4)
    check("look: the footnotes keep the caller's colour", rgb(sums.footnotes[1]) == "0,0,1" and rgb(sums.footnotes[2]) == "0.7,0.7,0.7")

    sums:SetLook({ box = "well" })
    draw(sums)
    check("look: what it does not name is as without", styles(sums) == "well,well,current,well"
        and rgb(sums.boxes[1].caption) == "0.7,0.7,0.7" and sums.boxes[1].frame.height == plainRow, styles(sums))
    sums:SetLook(nil)
    draw(sums)
    today("look taken back")
end)

section("blocks", function()
    local _, W, parent = loadKit()
    local function style(name)
        local s = W.BOX_STYLES[name]
        return s and table.concat(s.fill, ",") .. " / " .. table.concat(s.edge, ",") or "none"
    end
    for name, want in pairs({
        current = "0.35,0.28,0.05,0.3 / 1,0.82,0,1",
        plain = "1,1,1,0.04 / 0.45,0.4,0.33,1",
        well = "0,0,0,0.28 / 0.3,0.27,0.2,1",
        block = "0.05,0.043,0.035,0.82 / 0.45,0.4,0.33,1",
        blockGold = "0.05,0.043,0.035,0.82 / 0.8,0.66,0.2,1",
        table = "0.03,0.027,0.024,1 / 0.8,0.66,0.2,1",
        sum = "0.04,0.035,0.027,0.9 / 0.36,0.32,0.25,1",
        sumGold = "0.067,0.055,0.027,0.9 / 0.8,0.66,0.2,1",
    }) do
        check("box style " .. name, style(name) == want, style(name))
    end

    local box = W.CreateBlock(parent, "blockGold")
    check("block: a box of the style", box.parent == parent and box.style == "blockGold" and box.backdrop ~= nil)
    check("block: `block` when none is named", W.CreateBlock(parent).style == "block")
    box:SetBand(nil)
    check("block: no band to hide is no error", not (box.band and box.band.shown))
    local function at(region, i)
        local p = region.points[i]
        return p[1] .. " " .. tostring(p[2] == box) .. " " .. p[3] .. " " .. p[4] .. " " .. p[5]
    end
    box:SetBand(26, { 0.23, 0.17, 0.067 })
    check("band: 3 inside the left, top and right edge", at(box.band, 1) == "TOPLEFT true TOPLEFT 3 -3"
        and at(box.band, 2) == "TOPRIGHT true TOPRIGHT -3 -3", at(box.band, 1))
    check("band: down to its height below the top", box.band.height == 23, tostring(box.band.height))
    check("band: its colour", table.concat(box.band.colorTexture, ",") == "0.23,0.17,0.067,1")
    check("band: a line 1 high under it", at(box.bandLine, 1) == "TOPLEFT true TOPLEFT 3 -26"
        and at(box.bandLine, 2) == "TOPRIGHT true TOPRIGHT -3 -26" and box.bandLine.height == 1, at(box.bandLine, 1))
    check("band: the line's colour", table.concat(box.bandLine.colorTexture, ",") == "0.36,0.3,0.18,1")
    check("band: both over the ground, which is in that layer too", box.band.layer == "BACKGROUND" and box.band.subLevel == 1
        and box.bandLine.layer == "BACKGROUND" and box.bandLine.subLevel == 1)
    local band = box.band
    box:SetBand(20, { 0.15, 0.12, 0.075 })
    check("band: set again: the same one, placed anew", box.band == band and band.height == 17 and #band.points == 2
        and at(box.bandLine, 1) == "TOPLEFT true TOPLEFT 3 -20" and #box.bandLine.points == 2)
    box:SetBand(nil)
    check("band: nil hides both", band.shown == false and box.bandLine.shown == false)
    box:SetBand(20, { 0.15, 0.12, 0.075 })
    check("band: and back", band.shown and box.bandLine.shown)
end)

section("quiet button", function()
    local ui, W, parent = loadKit()
    local button = W.CreateQuietButton(parent, "Buy", 34, 16)
    check("quiet: text and size as asked", button.text == "Buy" and button.width == 34 and button.height == 16
        and button.parent == parent)
    check("quiet: drawn, no red stock art", button.template == "BackdropTemplate")
    check("quiet: not selected at first", button.selected == false)
    check("quiet: a low one in the small font", button.normalFont == "GameFontDisableSmall", tostring(button.normalFont))
    check("quiet: a full-size one in the normal font",
        W.CreateQuietButton(parent, "Vendor", 70, 22).normalFont == "GameFontDisable")
    local dark, edge = button.backdropColor, button.backdropBorderColor
    W.SetQuietSelected(button, true)
    check("quiet: selected: lighter plate and border, white text", button.selected == true
        and button.backdropColor[1] > dark[1] and button.backdropBorderColor[1] > edge[1]
        and button.normalFont == W.Font("body"))
    W.SetQuietSelected(button, nil)
    check("quiet: and back", button.selected == false and button.backdropColor[1] == dark[1]
        and button.normalFont == "GameFontDisableSmall")
    check("quiet: lit under the mouse by the client", button.glow.layer == "HIGHLIGHT" and button.glow.shown)
    button:Disable()
    check("quiet: disabled: dimmer, not lit", button.alpha < 1 and button.glow.shown == false)
    W.SetQuietSelected(button, true)
    check("quiet: still dim when selected", button.alpha < 1 and button.selected == true)
    button:Enable()
    check("quiet: enabled again", button.alpha == 1 and button.glow.shown == true)
end)

-- ===========================================================================
-- 13. Column titles over a table
-- ===========================================================================
section("column titles", function()
    local ui, W, parent = loadKit()
    local clicked = {}
    local titles = W.CreateColumnTitles(parent, function(key) clicked[#clicked + 1] = key end)
    local function set(sorted)
        titles:Set({
            { key = "name", text = "Recipe", sub = "per craft" },
            { key = "cost", text = "Cost", width = 80, sortable = true },
            { key = "sale", text = "Vendor pays", width = 90, sortable = true, tooltip = { "Vendor pays", "What a vendor gives." } },
            { key = "profit", text = "Profit", width = 70, sortable = true },
        }, sorted)
        return titles:Layout(10, 40, 400)
    end
    local two = set("profit")
    local cells = titles.cells
    local function gold(cell) return table.concat(cell.text.color, ",") == "1,0.82,0" end
    check("titles: placed as asked", titles.points[1][4] == 10 and titles.points[1][5] == -40
        and titles.width == 400 and titles.height == two)
    check("titles: texts", cells[1].text.text .. "|" .. cells[2].text.text .. "|" .. cells[3].text.text == "Recipe|Cost|Vendor pays")
    check("titles: the first takes the rest", cells[1].width == 160, tostring(cells[1].width))
    check("titles: from the left edge", cells[1].points[1][4] == 0 and cells[2].points[1][4] == 160
        and cells[3].points[1][4] == 240 and cells[4].points[1][4] == 330)
    check("titles: the first left, the others right", cells[1].text.justifyH == "LEFT" and cells[2].text.justifyH == "RIGHT"
        and cells[4].text.justifyH == "RIGHT")
    check("titles: only the sorted one gold", gold(cells[4]) and not gold(cells[1]) and not gold(cells[2]) and not gold(cells[3]))
    check("titles: the small line under it, grey", cells[1].sub.text == "per craft" and cells[1].sub.shown
        and cells[1].sub.color[1] == cells[1].sub.color[3] and not cells[2].sub.shown)
    check("titles: a title with a line under it stands higher", cells[1].text.points[1][5] > cells[2].text.points[1][5])

    ui.fire(cells[2], "OnClick")
    ui.fire(cells[1], "OnClick")
    check("titles: a click on a sortable one gives its key, on another nothing", table.concat(clicked, ",") == "cost",
        table.concat(clicked, ","))
    ui.fire(cells[2], "OnEnter")
    check("titles: lit under the mouse", cells[2].hover.shown == true)
    check("titles: no tooltip without lines", not ui.tooltip.shown)
    ui.fire(cells[2], "OnLeave")
    check("titles: and not after", cells[2].hover.shown == false)
    ui.fire(cells[1], "OnEnter")
    check("titles: one that cannot be clicked is not lit", cells[1].hover.shown == false)
    ui.fire(cells[3], "OnEnter")
    check("titles: its tooltip", ui.tooltip.shown and ui.tooltip:Text() == "Vendor pays\nWhat a vendor gives.", ui.tooltip:Text())
    ui.fire(cells[3], "OnLeave")
    check("titles: gone after", ui.tooltip.shown == false)

    set("cost")
    check("titles: the gold moves", gold(cells[2]) and not gold(cells[4]))
    titles:Set({ { key = "name", text = "Reagent" }, { key = "have", text = "Have", width = 40 } })
    local one = titles:Layout(10, 40, 400)
    check("titles: without small lines one line high", one < two, one .. " < " .. two)
    check("titles: cells not needed are hidden", cells[2].shown and not cells[3].shown and not cells[4].shown)
    ui.fire(cells[2], "OnClick")
    check("titles: a cell used again keeps no click of its old title", #clicked == 1)
    check("titles: nor its small line", not cells[1].sub.shown)
end)

print(string.format("\n%d/%d checks passed", total - failures, total))
os.exit(failures == 0 and 0 or 1)
