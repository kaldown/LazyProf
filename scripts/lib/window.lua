-- scripts/lib/window.lua
--
-- Loads the LazyProf window and what it is drawn from against the fake UI,
-- with the planner, prices and client adapter stubbed. Shared by the window
-- suites.
--
--   local W = require("scripts.lib.window")
--   local env = W.load("forever")     -- env.addon, env.ui, env.window (the GuideWindow module)
--   env.calls                          -- names of stubbed calls, in order
--   W.recipe(...), W.step(...), W.path(extra)
--   W.rowTexts(window), W.findRow(window, text), W.findButton(window, text) -> row, button
--   W.costTexts(window), W.plain(text)

local fakeui = require("scripts.lib.fakeui")

local M = {}

M.MILESTONES = { 75, 150, 225, 300 }
M.PRICES = { [101] = 100, [102] = 200, [103] = 300 }

function M.recipe(id, name, orange, yellow, green, gray, opts)
    opts = opts or {}
    return {
        id = id, name = name, learned = not opts.unlearned, skillRequired = opts.required or orange,
        skillRange = { orange = orange, yellow = yellow, green = green, gray = gray },
        reagents = opts.reagents or { { itemId = 100 + id, count = 1, name = "Mat" .. name } },
        source = opts.source or { type = "trainer", npcName = "Any Tailoring Trainer" },
        _sourceInfo = opts.sourceInfo,
        _isUnavailable = opts.unavailable,
    }
end

function M.step(r, from, to, quantity, cost, extra)
    local s = { recipe = r, skillStart = from, skillEnd = to, quantity = quantity, totalCost = cost, alternatives = {} }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end

M.GLOVES = M.recipe(1, "Gloves", 100, 150, 160, 170)
M.SHIRT = M.recipe(2, "Shirt", 150, 200, 210, 220)
M.CAPE = M.recipe(3, "Cape", 100, 150, 160, 170)

-- Tailoring at 143: Gloves 143-160, Shirt 160-200, gap 200-300.
function M.path(extra)
    local path = {
        profession = "Tailoring", professionKey = "tailoring", hasProfession = true,
        currentSkill = 143, actualSkill = 143, targetSkill = 300, capSkill = 300, racialBonus = 0,
        milestones = M.MILESTONES, prices = M.PRICES, inventory = {}, sourceBreakdown = {}, complete = false,
        steps = {
            M.step(M.GLOVES, 143, 150, 7, 700), M.step(M.GLOVES, 150, 160, 12, 1200),
            M.step(M.SHIRT, 160, 200, 40, 8000),
        },
        gaps = { { from = 200, to = 300, reason = "no recipe" } },
        totalCost = 9900,
    }
    for k, v in pairs(extra or {}) do path[k] = v end
    return path
end

local FILES = {
    "Core/Constants.lua",
    "Core/Utils.lua",
    "Core/Config.lua",
    "Core/CharStore.lua",
    "Modules/Recipes/Cooldowns.lua",
    "Modules/Pathfinder/Pins.lua",
    "Modules/Pathfinder/StrategyCore.lua",
    "Modules/Pathfinder/RouteSearch.lua",
    "Modules/Guide/Text.lua",
    "Modules/Guide/Stages.lua",
    "Modules/Guide/Views.lua",
    "Modules/UI/Widgets/PanelShell.lua",
    "Modules/UI/Widgets/RowPool.lua",
    "Modules/UI/Widgets/Kit.lua",
    "Modules/UI/Widgets/SumBoxes.lua",
    "Modules/UI/Widgets/Dropdown.lua",
    "Modules/UI/Widgets/Controls.lua",
    "Modules/UI/Widgets/Slider.lua",
    "Modules/UI/Widgets/Tabs.lua",
    "Modules/UI/Widgets/RowList.lua",
    "Modules/Profit/Plan.lua",
    "Modules/Profit/Unlearned.lua",
    "Modules/Profit/Order.lua",
    "Modules/Profit/Hidden.lua",
    "Modules/Profit/View.lua",
    "Modules/Profit/OrderView.lua",
    "Modules/History/Costs.lua",
    "Modules/History/Store.lua",
    "Modules/History/Report.lua",
    "Modules/History/Ledger.lua",
    "Modules/History/LedgerTies.lua",
    "Modules/History/LedgerFigures.lua",
    "Modules/History/View.lua",
    "Modules/UI/GuideWindow.lua",
    "Modules/UI/ProfitTab.lua",
    "Modules/UI/HistoryTab.lua",
    "Modules/UI/OrderTab.lua",
}

-- extraFiles: more files to load after the window (optional).
function M.load(family, extraFiles)
    if not string.trim then
        function string.trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
    end
    local ui = fakeui.install({ family = family })
    local env = { ui = ui, calls = {}, open = true, cap = 300, hidden = false, recalcs = {}, planCalls = {},
        accountCalls = {}, savingCalls = {} }
    local function called(name) env.calls[#env.calls + 1] = name end

    _G.UnitGUID = function() return "Player-1-WINDOW01" end
    _G.UnitFactionGroup = function() return "Alliance" end
    _G.UnitRace = function() return "Human", "Human" end
    _G.CraftLib = nil
    _G.Syndicator = nil
    _G.TSM_API = nil
    _G.Auctionator = nil

    local addon = { ClientFamily = family }
    env.addon = addon
    addon.Debug = function() end
    addon.IsDebugEnabled = function() return false end
    addon.Print = function(_, msg) env.printed = msg end
    addon.db = { profile = {}, char = { learnedRecipes = {} }, global = { characters = {} } }

    env.anchor = ui.newFrame("Frame", "ProfessionWindow")
    env.anchor.height = 500
    addon.Client = {
        IsOpen = function() return env.open end,
        AnchorFrame = function() return env.anchor end,
        PanelOffsetX = function() return family == "forever" and 65 or 10 end,
        GetLine = function() return "tailoring", 143, env.cap end,
        UnlearnedHiddenByFilter = function() return env.hidden end,
        GetItemInfo = function() return nil end,
        PlayerSkill = function() return env.playerSkill or 0 end,
        ProfessionRank = function() return env.playerSkill or 0, env.playerCap end,
        Now = function() return env.now or 1 end,
        -- env.house = false: the client does not say which auction house it is.
        AuctionHouseKey = function()
            if env.house == nil then return "eu-pvp Horde" end
            return env.house or nil
        end,
    }
    addon.Pathfinder = {
        currentPath = nil,
        GetPins = function(_, key) return addon.CharStore:Profession(key).pins end,
        PinnedAt = function(self, key, skill) return addon.Pins.Find(self:GetPins(key), skill) end,
        PinRange = function(self, key, from, to, id) called("pin"); addon.Pins.Add(self:GetPins(key), from, to, id) end,
        UnpinAt = function(self, key, skill) called("unpin"); addon.Pins.RemoveAt(self:GetPins(key), skill) end,
        SetTargetSkill = function(_, key, value, actual, milestones)
            called("target")
            env.targetArgs = { key, value, actual, milestones }
            local cap = milestones[#milestones]
            value = math.max(actual + 1, math.min(cap, value))
            addon.CharStore:Profession(key).target = value < cap and value or nil
            return value
        end,
        GetArrowStep = function(_, path) return path.steps[1] end,
        CalculateMissingMaterials = function() return {} end,
        -- The account of the whole path (the receipt is built from it):
        -- env.account supplies it, else there is nothing to pay. env.stockSaves
        -- is what the owned stock saves.
        Account = function(_, steps, inventory, breakdown, prices, saleValues)
            env.accountCalls[#env.accountCalls + 1] = { steps = steps, inventory = inventory, breakdown = breakdown,
                prices = prices, saleValues = saleValues }
            local account = {}
            for k, v in pairs(env.account or { missing = { rows = {}, recipeRows = {}, buyTotal = 0, recipeCosts = 0 },
                    reagents = 0, recipes = 0, spend = 0, sale = 0, net = 0 }) do
                account[k] = v
            end
            return account
        end,
        StockSaving = function(_, steps, prices, spend)
            env.savingCalls[#env.savingCalls + 1] = { steps = steps, prices = prices, spend = spend }
            return env.stockSaves or 0
        end,
        -- Planning: env.planPath(profKey, opts) may supply the path; nil data for "mining".
        CalculateForProfession = function(_, key, opts)
            called("plan")
            env.planCalls[#env.planCalls + 1] = { key = key, opts = opts }
            if env.planPath then return env.planPath(key, opts) end
            if key == "mining" then return nil end
            local has = (env.playerSkill or 0) > 0
            return M.path({
                planning = true, professionKey = key, profession = addon.Constants.PROFESSIONS[key].name,
                hasProfession = has, planFromOne = (has and opts and opts.planFromOne) or nil,
                actualSkill = has and env.playerSkill or 1,
            })
        end,
    }
    addon.PriceManager = {
        cache = {},
        marketCache = {},
        Forget = function(self, itemId) self.cache[itemId] = nil self.marketCache[itemId] = nil end,
        PathSummary = function() return env.priceSummary or { total = 2, tsm = 2, stale = 0, unpriced = 0 } end,
        SummaryLines = function() return env.priceLines or { { text = "Prices: TSM 2", r = 0.6, g = 0.6, b = 0.6 } } end,
        PeekPriceInfo = function(_, itemId) return (env.priceInfo or {})[itemId] or { price = M.PRICES[itemId], source = "TSM", detail = "DBRecent" } end,
        PriceLine = function(info) return "Price: " .. tostring(info and info.source) end,
    }
    -- Crafted items still waiting for their data, as counted right now.
    addon.SaleValue = { LoadingCount = function() return env.saleLoading or 0 end }
    addon.Professions = {
        active = "tailoring",
        Get = function(_, key)
            if key == "tailoring" then
                return { name = "Tailoring", milestones = M.MILESTONES, recipes = { M.GLOVES, M.SHIRT, M.CAPE } }
            elseif key == "alchemy" then
                return { name = "Alchemy", milestones = M.MILESTONES, recipes = {} }
            end
        end,
    }
    addon.Inventory = {
        ScanAll = function() return env.stock or {}, env.stockSources or {}, env.stockMeta end,
        ScanBags = function() return env.stock or {} end,
    }
    addon.RecipeDetails = {
        Show = function(_, recipe, skill) called("details"); env.details = { recipe = recipe, skill = skill } end,
        Toggle = function(_, recipe, skill) called("details"); env.details = { recipe = recipe, skill = skill } end,
        Hide = function() called("detailsHide") end,
    }
    addon.Recalculate = function(_, reason)
        called("recalc")
        env.recalcs[#env.recalcs + 1] = reason
    end
    addon.UpdateShoppingPanel = function() called("shopping") end
    addon.UpdateDisplay = function() called("display") end

    for _, path in ipairs(FILES) do
        assert(loadfile(path))("LazyProf", addon)
        if path == "Core/Config.lua" then
            for k, v in pairs(addon.defaults.profile) do
                if type(v) == "table" then
                    local copy = {}
                    for kk, vv in pairs(v) do copy[kk] = vv end
                    addon.db.profile[k] = copy
                else
                    addon.db.profile[k] = v
                end
            end
        end
    end
    for _, path in ipairs(extraFiles or {}) do
        assert(loadfile(path))("LazyProf", addon)
    end
    env.window = addon.GuideWindow
    env.shell = addon.PanelShell
    return env
end

-- A line's text with its badges, "[1][2]", and the text after them:
-- "for steps [1][2], to make Bolt".
local function LineText(d)
    local text = d.text or ""
    if d.badges and #d.badges > 0 then
        local badges = {}
        for _, badge in ipairs(d.badges) do
            badges[#badges + 1] = "[" .. tostring(type(badge) == "table" and badge.text or badge) .. "]"
        end
        text = text .. " " .. table.concat(badges)
    end
    return text .. (d.after or "")
end

-- Texts of the list's rows, one per line: a step as "<number> | <title> |
-- <amount>"; a chips row as its chips, "<text> [<tag, or ok>]" joined with
-- " / "; an actions row as its buttons, "[<text>]"; any other row as its lead,
-- text (a line's badges and the text after them included, LineText),
-- columns and right text joined with " | " (a frame's head: "<title> |
-- <total>").
function M.rowTexts(window)
    local out = {}
    for _, row in ipairs(window.list.rows) do
        local d = row.desc
        local parts = {}
        if d.kind == "step" then
            parts = { d.badge and d.badge.text or "", d.text or "", d.amount or "" }
        elseif d.kind == "chips" then
            local chips = {}
            for _, chip in ipairs(d.chips or {}) do chips[#chips + 1] = chip.text .. " [" .. (chip.tag or "ok") .. "]" end
            parts[1] = table.concat(chips, " / ")
        elseif d.kind == "actions" then
            local buttons = {}
            for _, button in ipairs(d.buttons or {}) do buttons[#buttons + 1] = "[" .. button.text .. "]" end
            parts[1] = table.concat(buttons, " ")
        else
            if d.lead then parts[#parts + 1] = d.lead end
            parts[#parts + 1] = LineText(d)
            if d.cols then parts[#parts + 1] = table.concat(d.cols, ",") end
            if d.right and d.right ~= "" then parts[#parts + 1] = d.right end
        end
        out[#out + 1] = table.concat(parts, " | ")
    end
    return out
end

-- A text as the views wrote it: the coin icons the widget layer put in
-- turned back into letters ("65g 49s 63c"), colour codes left out.
local COIN_LETTERS = { Gold = "g", Silver = "s", Copper = "c" }
function M.plain(text)
    if type(text) ~= "string" then return text end
    text = text:gsub("|TInterface\\MoneyFrame\\UI%-(%a+)Icon[^|]*|t", function(kind) return COIN_LETTERS[kind] or "" end)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- What the cost block shows, one line per box: its caption, its amount and
-- its notes (a note's label and amount joined with a space) joined with
-- " | "; then one line per footnote. Nothing while the block is hidden.
function M.costTexts(window)
    local out = {}
    if not (window.costBlock and window.costBlock.shown) then return out end
    local function text(region)
        if region and region.shown ~= false and region.text and region.text ~= "" then
            return M.plain(region.text)
        end
    end
    for _, box in ipairs(window.costBoxes or {}) do
        if box.frame.shown then
            local parts = {}
            parts[#parts + 1] = text(box.caption)
            parts[#parts + 1] = text(box.amount)
            for _, note in ipairs(box.notes) do
                local label, amount = text(note.label), text(note.amount)
                if label then parts[#parts + 1] = label .. (amount and (" " .. amount) or "") end
            end
            out[#out + 1] = table.concat(parts, " | ")
        end
    end
    for _, foot in ipairs(window.costFoot or {}) do
        out[#out + 1] = text(foot)
    end
    return out
end

-- The row that carries a button with this text, and the button's frame: the
-- row's own button (`button`), one of an actions row's buttons, a line's
-- action, or the toggle of a chips or actions row ("Details", "Hide details").
function M.findButton(window, text)
    for _, row in ipairs(window.list.rows) do
        local d = row.desc
        if d.button and d.button.text == text then
            return row, row.button
        end
        for i, spec in ipairs(d.buttons or {}) do
            if spec.text == text then return row, row.buttons[i] end
        end
        if d.action and d.action.text == text then
            return row, row.action
        end
        if d.toggle and d.toggle.text == text then
            return row, row.toggle
        end
    end
end

-- The row whose descriptor text contains `needle` (plain text).
-- (A Shopping note - "for steps [1][2], to make Bolt" - is about the row above
-- it, and a frame's head - "Buy" - is about the rows under it: neither is
-- ever the row looked for.)
function M.findRow(window, needle)
    for _, row in ipairs(window.list.rows) do
        local d = row.desc
        if not d.note and d.kind ~= "group"
            and ((d.text and d.text:find(needle, 1, true)) or (d.lead and d.lead:find(needle, 1, true))) then
            return row
        end
    end
end

-- The head row of the frame with this title ("Collect first", "Buy",
-- "Learn" on the Shopping tab), or nil.
function M.findGroup(window, title)
    for _, row in ipairs(window.list.rows) do
        if row.desc.kind == "group" and row.desc.text == title then return row end
    end
end

return M
