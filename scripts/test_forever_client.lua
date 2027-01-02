-- scripts/test_forever_client.lua
--
-- Core/Client/Forever.lua: the WoW Forever implementation of LazyProf.Client
-- (C_TradeSkillUI profession info and recipes, ProfessionsFrame and its recipe
-- ScrollBox, GetProfessions skill ranks, C_Item item info, events and scroll
-- callbacks), Core/Client/ForeverTrade.lua (finished crafts and their results, what is
-- taken out of the mailbox), the milestone-panel hint for a hidden unlearned next recipe, and
-- the addon-compartment entry that replaces the minimap button on Forever.
--
-- Run from the addon root:  lua5.1 scripts/test_forever_client.lua
-- Not shipped: scripts/ is excluded from the package via .pkgmeta.

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")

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

local function deepcopy(t)
    if type(t) ~= "table" then return t end
    local r = {}
    for k, v in pairs(t) do r[k] = deepcopy(v) end
    return r
end

local function sortedKeys(set)
    local keys = {}
    for k in pairs(set) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for i, k in ipairs(keys) do out[i] = tostring(k) end
    return table.concat(out, ",")
end

local function setBuild(interface, projectId, camelot)
    _G.GetBuildInfo = function() return "1.60.1", "70938", "Nov 1 2026", interface end
    _G.WOW_PROJECT_ID = projectId
    _G.WOW_PROJECT_CAMELOT = camelot
end

-- ===========================================================================
-- Forever stubs: C_TradeSkillUI, ProfessionsFrame + recipe ScrollBox,
-- GetProfessions/GetProfessionInfo, C_Item, timers, scroll-box events.
-- ===========================================================================
_G.Enum = { TradeskillRelativeDifficulty = { Optimal = 0, Medium = 1, Easy = 2, Trivial = 3 },
            CraftingReagentType = { Modifying = 0, Basic = 1, Finishing = 2, Automatic = 3 },
            TradeskillSlotDataType = { Reagent = 1, ModifiedReagent = 2, Currency = 3 },
            -- Containers: carried bags 0-5, the character bank's tabs 6-14, the account bank's 15-23.
            BagIndex = { Accountbanktab = -3, Characterbanktab = -2, Keyring = -1, Backpack = 0,
                         Bag_1 = 1, Bag_2 = 2, Bag_3 = 3, Bag_4 = 4, ReagentBag = 5,
                         CharacterBankTab_1 = 6, CharacterBankTab_9 = 14,
                         AccountBankTab_1 = 15, AccountBankTab_9 = 23 } }
_G.BaseScrollBoxEvents = { OnScroll = "OnScroll" }
_G.ScrollBoxListMixin = { Event = { OnDataRangeChanged = "OnDataRangeChanged" } }

local childInfo, baseInfo
local function resetProfessionInfo()
    childInfo = { professionID = 2937, parentProfessionID = 171, skillLevel = 152, maxSkillLevel = 225 }
    baseInfo = { professionID = 171, skillLevel = 152, maxSkillLevel = 225 }
end
resetProfessionInfo()

local recipeInfos = {
    [2329] = { recipeID = 2329, learned = true, relativeDifficulty = 1 },
    [2330] = { recipeID = 2330, learned = false, relativeDifficulty = 0 },
    [3170] = { recipeID = 3170, learned = true, relativeDifficulty = 0 },
}
local showUnlearned = false
local dataSourceChanging = false
-- Whose list the window shows: nil = the player's own; else "linked",
-- "guildMember", "guild" or "npc".
local externalView = nil
_G.C_TradeSkillUI = {
    IsTradeSkillLinked = function()
        if externalView == "linked" then return true, "Otherplayer" end
        return false
    end,
    IsTradeSkillGuildMember = function() return externalView == "guildMember" end,
    IsTradeSkillGuild = function() return externalView == "guild" end,
    IsNPCCrafting = function() return externalView == "npc" end,
    GetChildProfessionInfo = function() return childInfo end,
    GetBaseProfessionInfo = function() return baseInfo end,
    GetAllRecipeIDs = function() return { 2329, 2330, 3170 } end,
    GetRecipeInfo = function(id) return recipeInfos[id] end,
    GetShowLearned = function() return true end,
    GetShowUnlearned = function() return showUnlearned end,
    IsDataSourceChanging = function() return dataSourceChanging end,
}

-- Recipe-list row frame as the tree view hands it out: GetElementData() is a
-- tree node whose .data holds recipeInfo (or categoryInfo for headers).
local function rowFrame(data)
    return { node = { data = data }, GetElementData = function(self) return self.node end }
end
local categoryRow = rowFrame({ categoryInfo = { name = "Potions" } })
local row2329 = rowFrame({ recipeInfo = { recipeID = 2329, relativeDifficulty = 1 } })
local row3170 = rowFrame({ recipeInfo = { recipeID = 3170, relativeDifficulty = 0 } })

local scrollBox = { frames = { categoryRow, row2329, row3170 }, callbacks = {}, registrations = 0 }
function scrollBox:EnumerateFrames() return ipairs(self.frames) end
function scrollBox:RegisterCallback(event, func, owner)
    self.registrations = self.registrations + 1
    self.callbacks[event] = { func = func, owner = owner }
end
function scrollBox:Trigger(event, ...)
    local cb = self.callbacks[event]
    if cb then cb.func(cb.owner, ...) end
end

local function shown(v) return { visible = v, IsShown = function(self) return self.visible end } end
-- The recipe page keeps its script hooks so a test can show/hide it the way
-- the client does (hooks run after the frame's own handler).
local function makePage()
    local page = shown(true)
    page.hooks = { OnShow = {}, OnHide = {} }
    function page:HookScript(script, fn) table.insert(self.hooks[script], fn) end
    function page:SetShownForTest(v)
        self.visible = v
        for _, fn in ipairs(self.hooks[v and "OnShow" or "OnHide"]) do fn(self) end
    end
    return page
end
local function makeProfessionsFrame()
    local f = shown(true)
    f.CraftingPage = makePage()
    f.CraftingPage.RecipeList = { ScrollBox = scrollBox }
    return f
end
_G.ProfessionsFrame = makeProfessionsFrame()

-- GetProfessions returns spell-book indices (nil for an empty slot).
_G.GetProfessions = function() return 1, nil, nil, 4, nil end
local professionsByIndex = {
    [1] = { "Alchemy", 136240, 152, 225, 2, 10, 171, 0 },
    [4] = { "Cooking", 133971, 40, 75, 1, 20, 185, 0 },
}
_G.GetProfessionInfo = function(index) return unpack(professionsByIndex[index]) end

local itemCalls = {}
_G.C_Item = {
    GetItemInfo = function(itemId)
        itemCalls[#itemCalls + 1] = itemId
        if itemId ~= 2589 then return nil end
        return "Linen Cloth", "|Hitem:2589|h[Linen Cloth]|h", 1, 5, 0, "Trade Goods", "Cloth",
            20, "", "icon-linen", 13
    end,
}
-- A global GetItemInfo must never be reached on Forever.
_G.GetItemInfo = function() error("global GetItemInfo called on Forever") end

local timers = {}
_G.C_Timer = { After = function(delay, fn) timers[#timers + 1] = { delay = delay, fn = fn } end }
local function runTimers()
    local list = timers
    timers = {}
    for _, t in ipairs(list) do t.fn() end
end

local function craftlibRecipe(id, name)
    return { id = id, name = name, itemId = id + 100000, reagents = {},
             skillRange = { orange = 1, yellow = 20, green = 40, gray = 60 },
             source = { type = "trainer", npcName = "Any Alchemy Trainer" } }
end

-- Load Family + Classic + Forever + ForeverTrade (+ the real Constants and Registry) into one
-- addon table, the way the TOC does.
local function loadAdapter(interface, projectId, camelot)
    setBuild(interface, projectId, camelot)
    local addon = {}
    addon.dependencyCheckFailed = true
    addon.db = { char = { learnedRecipes = {} } }
    addon.Utils = { DeepCopy = deepcopy }
    function addon:Debug() end
    addon.events = {}
    function addon:RegisterEvent(event, handler) self.events[event] = handler end
    assert(loadfile("Core/Constants.lua"))("LazyProf", addon)
    assert(loadfile("Core/Client/Family.lua"))("LazyProf", addon)
    assert(loadfile("Core/Client/Classic.lua"))("LazyProf", addon)
    assert(loadfile("Core/Client/Forever.lua"))("LazyProf", addon)
    assert(loadfile("Core/Client/ForeverTrade.lua"))("LazyProf", addon)
    assert(loadfile("Professions/Registry.lua"))("LazyProf", addon)
    addon.Professions.registry.alchemy = {
        id = 2259, name = "Alchemy", milestones = { 75, 150, 225, 300 },
        recipes = { craftlibRecipe(2329, "Elixir of Lion's Strength"),
                    craftlibRecipe(2330, "Minor Healing Potion"),
                    craftlibRecipe(3170, "Weak Troll's Blood Elixir") },
    }
    addon.Professions.registry.cooking = { id = 2550, name = "Cooking", milestones = {}, recipes = {} }
    return addon
end

local SURFACE = { "IsOpen", "AnchorFrame", "PanelOffsetX", "GetLine", "NoDataProfessionName",
                  "KnownRecipeIds", "PlayerSkill", "ProfessionRank", "GetItemInfo", "FindRecipeRow", "InvalidateRowCache",
                  "UnlearnedHiddenByFilter", "Start", "RunDiagnostic",
                  "StartMerchant", "IsMerchantOpen", "MerchantAnchorFrame", "MerchantItems", "BuyFromMerchant",
                  "FreeBagSlots", "Money", "RunMerchantDiagnostic",
                  "StartTrainer", "TrainerInfo", "TrainerServices", "RunTrainerDiagnostic",
                  "BagContents", "IsSelfFoundCharacter", "Now", "RunStockDiagnostic",
                  "KnowsSpell", "ItemTooltipText", "ColorblindMode", "AuctionHouseKey",
                  "RecipeBook", "RecipeCount", "KnowsRecipe", "RecipeCooldown", "ItemFacts", "BuildString",
                  "StartCrafts", "StartLogout", "StartMail", "StartAuctions", "StartAuctionEnds",
                  "StartItemTooltip" }

-- Names of the functions an adapter installs.
local function methodNames(client)
    local names = {}
    for k, v in pairs(client or {}) do
        if type(v) == "function" then names[#names + 1] = k end
    end
    table.sort(names)
    return table.concat(names, ",")
end

-- ===========================================================================
-- 1. Only the Forever adapter installs itself on a Forever client
-- ===========================================================================
section("selection", function()
    local p = "selection: "
    local forever = loadAdapter(16001)
    check(p .. "16001 installs LazyProf.Client", type(forever.Client) == "table")
    for _, m in ipairs(SURFACE) do
        check(p .. "Forever Client:" .. m .. " exists", forever.Client and type(forever.Client[m]) == "function")
    end
    local camelot = loadAdapter(11508, 18, 18)
    check(p .. "camelot project id installs the Forever adapter",
        camelot.Client and camelot.Client.UnlearnedHiddenByFilter and camelot.Client:UnlearnedHiddenByFilter() == true)
    local classic = loadAdapter(11508)
    check(p .. "classic client: Forever.lua does not replace the Classic adapter",
        classic.Client and classic.Client:UnlearnedHiddenByFilter() == false)
    -- Callers never branch on the family: both adapters expose the same methods.
    check(p .. "Classic and Forever adapters expose the same methods",
        methodNames(classic.Client) == methodNames(forever.Client),
        methodNames(classic.Client) .. " vs " .. methodNames(forever.Client))
end)

-- ===========================================================================
-- 2. Window, profession line, known recipes, rows, ranks, items
-- ===========================================================================
section("forever", function()
    local p = "forever: "
    local addon = loadAdapter(16001)
    local Client = addon.Client

    -- Open state: the recipe list (CraftingPage) must be what the window shows.
    _G.ProfessionsFrame = nil
    check(p .. "IsOpen without ProfessionsFrame -> false", Client:IsOpen() == false)
    check(p .. "AnchorFrame without ProfessionsFrame -> nil", Client:AnchorFrame() == nil)
    _G.ProfessionsFrame = makeProfessionsFrame()
    _G.ProfessionsFrame.visible = false
    check(p .. "IsOpen hidden -> false", Client:IsOpen() == false)
    _G.ProfessionsFrame.visible = true
    _G.ProfessionsFrame.CraftingPage.visible = false
    check(p .. "IsOpen on the book page (no recipe list) -> false", Client:IsOpen() == false)
    _G.ProfessionsFrame.CraftingPage.visible = true
    check(p .. "IsOpen with the recipe list -> true", Client:IsOpen() == true)
    check(p .. "AnchorFrame -> ProfessionsFrame", Client:AnchorFrame() == _G.ProfessionsFrame)
    -- The side tabs hang 55 px outside the window's right edge: panels go 10 px past them.
    check(p .. "PanelOffsetX -> 65 (10 px right of the 55 px side tabs)", Client:PanelOffsetX() == 65,
        Client:PanelOffsetX())

    -- Profession line: child info, parent skill line.
    local key, rank, maxRank = Client:GetLine()
    check(p .. "GetLine -> alchemy, 152, 225", key == "alchemy" and rank == 152 and maxRank == 225,
        tostring(key) .. "," .. tostring(rank) .. "," .. tostring(maxRank))
    childInfo = { professionID = 0, skillLevel = 0, maxSkillLevel = 0 }
    baseInfo = { professionID = 185, skillLevel = 40, maxSkillLevel = 75 }
    key, rank, maxRank = Client:GetLine()
    check(p .. "GetLine child id 0 -> base info (cooking, 40, 75)",
        key == "cooking" and rank == 40 and maxRank == 75,
        tostring(key) .. "," .. tostring(rank) .. "," .. tostring(maxRank))
    childInfo = { professionID = 9999, parentProfessionID = 755, skillLevel = 12, maxSkillLevel = 75 }
    key, rank, maxRank = Client:GetLine()
    check(p .. "GetLine unmapped skill line -> nil key, rank kept", key == nil and rank == 12 and maxRank == 75)
    childInfo = { professionID = 2950, parentProfessionID = 197, skillLevel = 5, maxSkillLevel = 75 }
    check(p .. "GetLine mapped line without registered profession -> nil key", Client:GetLine() == nil)

    -- A profession without data: the name the window shows (parent line's name
    -- first, as Blizzard's displayName); nil for one with data or someone else's list.
    childInfo = { professionID = 2950, professionName = "Classic Tailoring", parentProfessionID = 197,
                  parentProfessionName = "Tailoring", skillLevel = 5, maxSkillLevel = 75 }
    check(p .. "NoDataProfessionName without data -> the parent line's name",
        Client:NoDataProfessionName() == "Tailoring", Client:NoDataProfessionName())
    childInfo = { professionID = 9999, professionName = "Runecrafting", skillLevel = 1, maxSkillLevel = 75 }
    check(p .. "NoDataProfessionName unmapped line, no parent -> its own name",
        Client:NoDataProfessionName() == "Runecrafting", Client:NoDataProfessionName())
    externalView = "linked"
    check(p .. "NoDataProfessionName on someone else's list -> nil", Client:NoDataProfessionName() == nil)
    externalView = nil
    childInfo = { professionID = 0, skillLevel = 0, maxSkillLevel = 0 }
    baseInfo = { professionID = 0, professionName = "", skillLevel = 0, maxSkillLevel = 0 }
    check(p .. "NoDataProfessionName without a profession -> nil", Client:NoDataProfessionName() == nil)
    resetProfessionInfo()
    childInfo.professionName, childInfo.parentProfessionName = "Classic Alchemy", "Alchemy"
    check(p .. "NoDataProfessionName for a profession with data -> nil", Client:NoDataProfessionName() == nil)
    resetProfessionInfo()

    -- Someone else's list (linked, guild member, guild, NPC crafting): no
    -- profession key, so no path and nothing written to the learned cache.
    for _, view in ipairs({ "linked", "guildMember", "guild", "npc" }) do
        externalView = view
        key = Client:GetLine()
        check(p .. "GetLine while viewing " .. view .. " -> nil key", key == nil, key)
        addon.db.char.learnedRecipes = {}
        check(p .. view .. ": DetectActive -> nil", addon.Professions:DetectActive() == nil)
        addon.Professions:GetRecipesWithLearnedStatus(addon.Professions.active)
        check(p .. view .. ": learned cache untouched", next(addon.db.char.learnedRecipes) == nil)
    end
    externalView = nil
    check(p .. "own list again -> alchemy", Client:GetLine() == "alchemy")

    -- Known recipes: the full learned set from C_TradeSkillUI, not the rows.
    check(p .. "KnownRecipeIds -> 2329,3170", sortedKeys(Client:KnownRecipeIds("alchemy")) == "2329,3170",
        sortedKeys(Client:KnownRecipeIds("alchemy")))
    local savedFrames = scrollBox.frames
    scrollBox.frames = {}
    check(p .. "KnownRecipeIds independent of visible rows",
        sortedKeys(Client:KnownRecipeIds("alchemy")) == "2329,3170")
    scrollBox.frames = savedFrames

    local merged = {}
    for _, r in ipairs(addon.Professions:GetRecipesWithLearnedStatus("alchemy")) do merged[r.id] = r.learned end
    check(p .. "Registry learned via adapter",
        merged[2329] == true and merged[2330] == false and merged[3170] == true)
    check(p .. "DetectActive -> alchemy", addon.Professions:DetectActive() == "alchemy")

    -- Rows: matched by recipe id through the ScrollBox frames.
    local frame, difficulty = Client:FindRecipeRow({ id = 3170 })
    check(p .. "FindRecipeRow 3170 -> its row, optimal", frame == row3170 and difficulty == "optimal",
        tostring(difficulty))
    frame, difficulty = Client:FindRecipeRow({ id = 2329 })
    check(p .. "FindRecipeRow 2329 -> its row, medium", frame == row2329 and difficulty == "medium",
        tostring(difficulty))
    check(p .. "FindRecipeRow 2330 (unlearned, hidden) -> nil", Client:FindRecipeRow({ id = 2330 }) == nil)
    _G.ProfessionsFrame.CraftingPage.visible = false
    check(p .. "FindRecipeRow with the window closed -> nil", Client:FindRecipeRow({ id = 3170 }) == nil)
    _G.ProfessionsFrame.CraftingPage.visible = true
    Client:InvalidateRowCache()
    check(p .. "InvalidateRowCache keeps lookups working", Client:FindRecipeRow({ id = 3170 }) == row3170)

    showUnlearned = false
    check(p .. "UnlearnedHiddenByFilter with show-unlearned off -> true", Client:UnlearnedHiddenByFilter() == true)
    showUnlearned = true
    check(p .. "UnlearnedHiddenByFilter with show-unlearned on -> false", Client:UnlearnedHiddenByFilter() == false)
    showUnlearned = false

    -- Player ranks from the spell-book professions, matched by skill line.
    check(p .. "PlayerSkill alchemy -> 152", Client:PlayerSkill("alchemy") == 152, Client:PlayerSkill("alchemy"))
    check(p .. "PlayerSkill cooking -> 40", Client:PlayerSkill("cooking") == 40)
    check(p .. "PlayerSkill not trained -> 0", Client:PlayerSkill("tailoring") == 0)
    check(p .. "PlayerSkill unknown key -> 0", Client:PlayerSkill("nope") == 0)

    -- Rank and cap with the profession window closed (3rd and 4th returns).
    local rank, cap = Client:ProfessionRank("alchemy")
    check(p .. "ProfessionRank alchemy -> 152 of 225", rank == 152 and cap == 225, tostring(rank) .. "/" .. tostring(cap))
    rank, cap = Client:ProfessionRank("cooking")
    check(p .. "ProfessionRank cooking -> 40 of 75", rank == 40 and cap == 75)
    rank, cap = Client:ProfessionRank("tailoring")
    check(p .. "ProfessionRank not trained -> 0, no cap", rank == 0 and cap == nil)

    -- Items through C_Item.
    itemCalls = {}
    check(p .. "GetItemInfo returns every value", select("#", Client:GetItemInfo(2589)) == 11)
    check(p .. "GetItemInfo calls C_Item.GetItemInfo", itemCalls[1] == 2589, itemCalls[1])
    check(p .. "GetItemInfo 11th return is the sell price", select(11, Client:GetItemInfo(2589)) == 13)
    check(p .. "GetItemInfo uncached -> nil", Client:GetItemInfo(1) == nil)

    local lines = { "existing" }
    Client:RunDiagnostic(lines)
    check(p .. "RunDiagnostic appends lines", lines[1] == "existing" and type(lines[2]) == "string", #lines)
end)

-- ===========================================================================
-- 3. Start: events and the ScrollBox callbacks
-- ===========================================================================
section("start", function()
    local p = "start: "
    local addon = loadAdapter(16001)
    local counts = { open = 0, close = 0, update = 0, scroll = 0, display = 0 }
    function addon:UpdateDisplay() counts.display = counts.display + 1 end
    scrollBox.callbacks, scrollBox.registrations = {}, 0
    _G.ProfessionsFrame = nil
    addon.Client:Start({
        onOpen = function() counts.open = counts.open + 1 end,
        onClose = function() counts.close = counts.close + 1 end,
        onUpdate = function() counts.update = counts.update + 1 end,
        onScroll = function() counts.scroll = counts.scroll + 1 end,
    })
    check(p .. "registers exactly the four trade-skill events",
        sortedKeys(addon.events) == "TRADE_SKILL_CLOSE,TRADE_SKILL_DATA_SOURCE_CHANGED,TRADE_SKILL_LIST_UPDATE,TRADE_SKILL_SHOW",
        sortedKeys(addon.events))

    -- The professions UI loads on demand: no frame yet at the first show.
    addon.events.TRADE_SKILL_SHOW("TRADE_SKILL_SHOW")
    check(p .. "TRADE_SKILL_SHOW -> onOpen", counts.open == 1)
    check(p .. "no ScrollBox yet -> nothing registered", scrollBox.registrations == 0)

    _G.ProfessionsFrame = makeProfessionsFrame()
    addon.events.TRADE_SKILL_LIST_UPDATE("TRADE_SKILL_LIST_UPDATE")
    check(p .. "TRADE_SKILL_LIST_UPDATE -> onUpdate", counts.update == 1)
    check(p .. "frame exists -> OnScroll registered", scrollBox.callbacks.OnScroll ~= nil)
    check(p .. "frame exists -> OnDataRangeChanged registered", scrollBox.callbacks.OnDataRangeChanged ~= nil)
    local registered = scrollBox.registrations
    addon.events.TRADE_SKILL_SHOW("TRADE_SKILL_SHOW")
    addon.events.TRADE_SKILL_LIST_UPDATE("TRADE_SKILL_LIST_UPDATE")
    check(p .. "callbacks registered once", scrollBox.registrations == registered, scrollBox.registrations)

    timers = {}
    scrollBox:Trigger("OnScroll", 0.5, 0.2, 0.1)
    check(p .. "scroll waits 0.05s", #timers == 1 and timers[1].delay == 0.05)
    scrollBox:Trigger("OnDataRangeChanged", 1, 20)
    runTimers()
    check(p .. "two list changes in a row -> one onScroll", counts.scroll == 1, counts.scroll)

    dataSourceChanging = true
    addon.events.TRADE_SKILL_LIST_UPDATE("TRADE_SKILL_LIST_UPDATE")
    check(p .. "list update while the data source changes -> no onUpdate", counts.update == 2, counts.update)
    dataSourceChanging = false
    addon.events.TRADE_SKILL_DATA_SOURCE_CHANGED("TRADE_SKILL_DATA_SOURCE_CHANGED")
    check(p .. "TRADE_SKILL_DATA_SOURCE_CHANGED -> onUpdate", counts.update == 3, counts.update)

    -- "Show unlearned" toggled: the panels re-render the current path (the
    -- hint depends on it); no recalculation, and nothing on an unchanged value.
    showUnlearned = false
    addon.events.TRADE_SKILL_LIST_UPDATE("TRADE_SKILL_LIST_UPDATE")
    local display = counts.display
    showUnlearned = true
    addon.events.TRADE_SKILL_LIST_UPDATE("TRADE_SKILL_LIST_UPDATE")
    check(p .. "show-unlearned toggled -> UpdateDisplay once", counts.display == display + 1, counts.display - display)
    addon.events.TRADE_SKILL_LIST_UPDATE("TRADE_SKILL_LIST_UPDATE")
    check(p .. "unchanged filter -> no UpdateDisplay", counts.display == display + 1)
    showUnlearned = false
    addon.events.TRADE_SKILL_SHOW("TRADE_SKILL_SHOW")
    display = counts.display
    addon.events.TRADE_SKILL_LIST_UPDATE("TRADE_SKILL_LIST_UPDATE")
    check(p .. "first list update of an open only records the filter", counts.display == display)
    showUnlearned = false

    -- Window closes: the page hides with it, then TRADE_SKILL_CLOSE; one close.
    local page = _G.ProfessionsFrame.CraftingPage
    local closes = counts.close
    page:SetShownForTest(false)
    addon.events.TRADE_SKILL_CLOSE("TRADE_SKILL_CLOSE")
    check(p .. "window close -> onClose once", counts.close == closes + 1, counts.close - closes)

    -- Reopen with the page showing before TRADE_SKILL_SHOW (same frame): one open.
    local opens = counts.open
    timers = {}
    page:SetShownForTest(true)
    addon.events.TRADE_SKILL_SHOW("TRADE_SKILL_SHOW")
    runTimers()
    check(p .. "page shown then TRADE_SKILL_SHOW -> onOpen once", counts.open == opens + 1, counts.open - opens)

    -- Profession-book page: the trade skill stays open, the recipe page hides.
    closes = counts.close
    page:SetShownForTest(false)
    check(p .. "book page -> onClose", counts.close == closes + 1, counts.close - closes)
    check(p .. "book page -> IsOpen false", addon.Client:IsOpen() == false)
    addon.events.TRADE_SKILL_CLOSE("TRADE_SKILL_CLOSE")
    check(p .. "trade skill closing behind the book page -> no second onClose", counts.close == closes + 1)

    -- Back to the recipes (no TRADE_SKILL_SHOW): open after a frame.
    opens = counts.open
    timers = {}
    page:SetShownForTest(true)
    check(p .. "recipe page back -> open waits a frame", counts.open == opens and #timers == 1 and timers[1].delay == 0)
    runTimers()
    check(p .. "recipe page back -> onOpen", counts.open == opens + 1, counts.open - opens)

    -- TRADE_SKILL_SHOW first, then the page shows: one open.
    page:SetShownForTest(false)
    opens = counts.open
    timers = {}
    addon.events.TRADE_SKILL_SHOW("TRADE_SKILL_SHOW")
    page:SetShownForTest(true)
    runTimers()
    check(p .. "TRADE_SKILL_SHOW then page shown -> onOpen once", counts.open == opens + 1, counts.open - opens)

    -- Switching profession while open still reports an open (recalculation).
    opens = counts.open
    addon.events.TRADE_SKILL_SHOW("TRADE_SKILL_SHOW")
    check(p .. "TRADE_SKILL_SHOW while open -> onOpen", counts.open == opens + 1)
    closes = counts.close
    addon.events.TRADE_SKILL_CLOSE("TRADE_SKILL_CLOSE")
    check(p .. "TRADE_SKILL_CLOSE -> onClose", counts.close == closes + 1, counts.close - closes)
end)

-- ===========================================================================
-- 4. Merchant: items, buying, bag slots, money, open / update / close
-- ===========================================================================
section("merchant", function()
    local p = "merchant: "
    local addon = loadAdapter(16001)
    local Client = addon.Client

    -- The merchant as the client reports it.
    local list = {
        { id = 2320, info = { name = "Coarse Thread", price = 10, stackCount = 1, numAvailable = -1, isPurchasable = true,
                              hasExtendedCost = false }, maxStack = 20 },
        { id = 3371, info = { name = "Empty Vial", price = 100, stackCount = 5, numAvailable = -1, isPurchasable = true,
                              hasExtendedCost = false }, maxStack = 20 },
        { id = 4340, info = { name = "Gray Dye", price = 350, stackCount = 1, numAvailable = 3, isPurchasable = true,
                              hasExtendedCost = false }, maxStack = 10 },
        { id = 9999, info = { name = "Token Thing", price = 0, stackCount = 1, numAvailable = -1, isPurchasable = false,
                              hasExtendedCost = true, currencyID = 77 }, maxStack = 1 },
        { id = 5555, info = nil, maxStack = 1 },   -- the client had nothing for this index
    }
    _G.GetMerchantNumItems = function() return #list end
    _G.C_MerchantFrame = { GetItemInfo = function(index)
        local entry = list[index]
        if entry and entry.info then return entry.info end
    end }
    _G.GetMerchantItemID = function(index) return list[index] and list[index].id end
    _G.GetMerchantItemMaxStack = function(index) return list[index] and list[index].maxStack end
    -- The Classic positional call does not exist on this client.
    _G.GetMerchantItemInfo = function() error("GetMerchantItemInfo called on Forever") end
    local bought = {}
    _G.BuyMerchantItem = function(index, quantity) bought[#bought + 1] = index .. "x" .. tostring(quantity) end
    _G.GetMoney = function() return 123456 end
    _G.C_Container = { GetContainerNumFreeSlots = function(bag)
        if bag == 0 then return 4, 0 end
        if bag == 1 then return 6, 0 end
        if bag == 2 then return 10, 8 end     -- a bag for certain items only
        if bag == 3 then return 2 end         -- no family reported
        return 0, 0
    end }
    _G.MerchantFrame = { IsShown = function() return true end }

    local items = Client:MerchantItems()
    check(p .. "one entry per index the client has data for", #items == 4, #items)
    local thread, vial, dye, token = items[1], items[2], items[3], items[4]
    check(p .. "index, item id and name", thread.index == 1 and thread.itemId == 2320 and thread.name == "Coarse Thread")
    check(p .. "price, bundle and max stack", vial.price == 100 and vial.bundle == 5 and vial.maxStack == 20)
    check(p .. "unlimited stock is passed as reported", thread.stock == -1 and dye.stock == 3)
    check(p .. "a gold-priced item has no extended cost", thread.extendedCost == false and thread.purchasable == true)
    check(p .. "a currency-priced item is flagged", token.extendedCost == true and token.purchasable == false)

    Client:BuyFromMerchant(2, 10)
    check(p .. "buy passes index and item count", bought[1] == "2x10", bought[1])
    check(p .. "money", Client:Money() == 123456)
    check(p .. "free slots count general-purpose bags only", Client:FreeBagSlots() == 12, Client:FreeBagSlots())
    check(p .. "anchor frame is the merchant window", Client:MerchantAnchorFrame() == _G.MerchantFrame)

    -- Events
    local seen = {}
    Client:StartMerchant({
        onShow = function() seen[#seen + 1] = "show" end,
        onUpdate = function() seen[#seen + 1] = "update" end,
        onClose = function() seen[#seen + 1] = "close" end,
    })
    check(p .. "not open before the event", Client:IsMerchantOpen() == false)
    addon.events.MERCHANT_UPDATE()
    check(p .. "an update with no merchant open is ignored", #seen == 0)
    addon.events.MERCHANT_SHOW()
    check(p .. "open after MERCHANT_SHOW", Client:IsMerchantOpen() == true and seen[1] == "show")
    addon.events.MERCHANT_UPDATE()
    addon.events.MERCHANT_FILTER_ITEM_UPDATE()
    check(p .. "list and filter updates are passed on", seen[2] == "update" and seen[3] == "update")
    addon.events.MERCHANT_CLOSED()
    addon.events.MERCHANT_CLOSED()
    check(p .. "a close is reported once", #seen == 4 and seen[4] == "close" and Client:IsMerchantOpen() == false)

    -- Diagnostic
    local lines = {}
    local ok, err = pcall(Client.RunMerchantDiagnostic, Client, lines)
    check(p .. "diag: no Lua error", ok, err)
    local text = table.concat(lines, "\n")
    check(p .. "diag: state line", text:find("numItems=5", 1, true) and text:find("money=123456", 1, true)
        and text:find("freeSlots=12", 1, true), text)
    check(p .. "diag: raw stock value shown", text:find("numAvailable=-1", 1, true) ~= nil, text)
    check(p .. "diag: an index without data is reported", text:find("raw[5] no info", 1, true) ~= nil, text)
    check(p .. "diag: adapter view", text:find("adapter items=4", 1, true) ~= nil, text)
    _G.C_MerchantFrame.GetItemInfo = function() error("boom") end
    lines = {}
    ok = pcall(Client.RunMerchantDiagnostic, Client, lines)
    check(p .. "diag: a failing section is reported, the rest still prints",
        ok and table.concat(lines, "\n"):find("SECTION ERROR", 1, true) ~= nil)
end)

-- ===========================================================================
-- 4c. Trainer: who is open, what it lists; names the client keeps secret
-- ===========================================================================
section("trainer", function()
    local p = "trainer: "
    local addon = loadAdapter(16001)
    local Client = addon.Client
    local tradeskill = true
    local secretName = false
    local SECRET = {}
    _G.IsTradeskillTrainer = function() return tradeskill end
    _G.issecretvalue = function(value) return value == SECRET end
    _G.UnitName = function(unit) return unit == "npc" and (secretName and SECRET or "Georgio Bolero") or "Player" end
    _G.UnitGUID = function(unit) return unit == "npc" and "Creature-0-4444-0-12-1346-0000ABCDEF" or "Player-1-X" end
    _G.UnitFactionGroup = function() return "Alliance", "Alliance" end
    _G.GetRealZoneText = function() return "Stormwind City" end
    _G.GetSubZoneText = function() return "Mage Quarter" end
    _G.strsplit = function(sep, text)
        local parts = {}
        for part in (text .. sep):gmatch("(.-)%" .. sep) do parts[#parts + 1] = part end
        return unpack(parts)
    end
    local position = { GetXY = function() return 0.5312, 0.8124 end }
    _G.C_Map = {
        GetBestMapForUnit = function() return 84 end,
        GetPlayerMapPosition = function(mapId) return mapId == 84 and position or nil end,
    }
    -- name, type, texture, reqLevel, subText, category
    local services = {
        { "Tailoring (Journeyman)", "available", 1, 10, "", "", cost = 500 },
        { "Linen Cloak", "available", 2, 0, "", "", cost = 50 },
        { "Woolen Cape", "unavailable", 3, 0, "", "", cost = 300 },
        { "Silk Robe", "used", 4, 0, "", "", cost = 0 },
        { nil, "available", 5, 0, "", "", cost = 1 },   -- name not loaded yet
    }
    _G.GetNumTrainerServices = function() return #services end
    _G.GetTrainerServiceInfo = function(index) return unpack(services[index], 1, 6) end
    _G.GetTrainerServiceCost = function(index) return services[index].cost, true end
    _G.GetTrainerServiceSkillReq = function() return "Tailoring", 50, true end
    _G.GetTrainerServiceSkillLine = function() return "Tailoring" end
    _G.GetTrainerTradeskillRankValues = function() return 60, 75, 0 end

    local seen = {}
    Client:StartTrainer({
        onShow = function() seen[#seen + 1] = "show" end,
        onUpdate = function() seen[#seen + 1] = "update" end,
        onClose = function() seen[#seen + 1] = "close" end,
    })
    check(p .. "no trainer open: no info, no services", Client:TrainerInfo() == nil and #Client:TrainerServices() == 0)
    addon.events.TRAINER_UPDATE()
    check(p .. "an update with no trainer open is ignored", #seen == 0)
    addon.events.TRAINER_SHOW()
    check(p .. "open reported", seen[1] == "show")

    local info = Client:TrainerInfo()
    check(p .. "name of the trainer", info and info.name == "Georgio Bolero", info and info.name)
    check(p .. "npc id from its GUID", info.npcId == 1346, info.npcId)
    check(p .. "zone and sub-zone", info.zone == "Stormwind City" and info.subZone == "Mage Quarter")
    check(p .. "map id and the player's position", info.mapId == 84 and info.x == 0.5312 and info.y == 0.8124)
    check(p .. "the player's faction", info.faction == "Alliance")

    local list = Client:TrainerServices()
    check(p .. "one entry per named service", #list == 4, #list)
    check(p .. "name, state and cost", list[2].name == "Linen Cloak" and list[2].state == "available" and list[2].cost == 50)
    check(p .. "state passed as the client reports it", list[3].state == "unavailable" and list[4].state == "used")
    check(p .. "index kept", list[3].index == 3)

    -- A name the client keeps secret is not read out.
    secretName = true
    info = Client:TrainerInfo()
    check(p .. "a secret name is not returned", info ~= nil and info.name == nil)
    secretName = false

    -- No position on this map.
    _G.C_Map.GetPlayerMapPosition = function() return nil end
    info = Client:TrainerInfo()
    check(p .. "no position: info without coordinates", info.x == nil and info.mapId == 84)
    _G.C_Map.GetBestMapForUnit = function() return nil end
    check(p .. "no map: no error", pcall(Client.TrainerInfo, Client) and Client:TrainerInfo().mapId == nil)
    _G.C_Map.GetBestMapForUnit = function() return 84 end
    _G.C_Map.GetPlayerMapPosition = function() return position end

    -- A class trainer is not a profession trainer.
    tradeskill = false
    check(p .. "not a profession trainer: no info", Client:TrainerInfo() == nil)
    tradeskill = true

    addon.events.TRAINER_UPDATE()
    addon.events.TRAINER_CLOSED()
    addon.events.TRAINER_CLOSED()
    check(p .. "update, then one close", table.concat(seen, ",") == "show,update,close", table.concat(seen, ","))
    check(p .. "closed: no info", Client:TrainerInfo() == nil)

    -- Diagnostic
    addon.events.TRAINER_SHOW()
    local lines = {}
    local ok, err = pcall(Client.RunTrainerDiagnostic, Client, lines)
    check(p .. "diag: no Lua error", ok, err)
    local text = table.concat(lines, "\n")
    check(p .. "diag: state", text:find("IsTradeskillTrainer=true services=5", 1, true) ~= nil, text)
    check(p .. "diag: raw service line", text:find("raw[2] name=Linen Cloak type=available", 1, true) ~= nil, text)
    check(p .. "diag: adapter info", text:find("adapter info: name=Georgio Bolero npcId=1346", 1, true) ~= nil, text)
    secretName = true
    lines = {}
    Client:RunTrainerDiagnostic(lines)
    text = table.concat(lines, "\n")
    check(p .. "diag: a secret name is reported as secret, not printed",
        text:find("nameSecret=true name=(secret)", 1, true) ~= nil, text)
    secretName = false
    _G.GetTrainerServiceInfo = function() error("boom") end
    lines = {}
    ok = pcall(Client.RunTrainerDiagnostic, Client, lines)
    check(p .. "diag: a failing section is reported", ok and table.concat(lines, "\n"):find("SECTION ERROR", 1, true) ~= nil)
    _G.issecretvalue = nil
end)

-- ===========================================================================
-- 4d. Stock: the bags, the game's Self-Found flag, the clock. The bank is
-- never read here: it comes from the Syndicator addon.
-- ===========================================================================
section("stock", function()
    local p = "stock: "

    -- Containers as the client reports them: [bag] = { slots, [slot] = info }.
    local containers = {}
    local slotCalls = {}      -- container ids asked for their slot count, in order
    local function slot(itemId, stack)
        return { itemID = itemId, stackCount = stack, isBound = false }
    end
    _G.C_Container = {
        GetContainerNumSlots = function(bag)
            slotCalls[#slotCalls + 1] = bag
            return containers[bag] and containers[bag].slots or 0
        end,
        GetContainerItemInfo = function(bag, index)
            return containers[bag] and containers[bag][index] or nil
        end,
        GetContainerNumFreeSlots = function() return 0, 0 end,
    }
    -- The Classic container calls do not exist on this client, and the bank
    -- is not this adapter's to read.
    _G.GetContainerNumSlots = function() error("global GetContainerNumSlots called on Forever") end
    _G.GetContainerItemInfo = function() error("global GetContainerItemInfo called on Forever") end
    _G.C_Bank = setmetatable({}, { __index = function(_, name) error("C_Bank." .. tostring(name) .. " asked on Forever") end })

    local function resetContainers()
        containers = {
            [0] = { slots = 16, slot(2589, 20), slot(2589, 5), nil, slot(6948, 1) },
            [1] = { slots = 8, slot(2592, 10), slot(2592, 4) },
            [4] = { slots = 6, slot(4306, 7) },
            [5] = { slots = 32, slot(765, 11), slot(2447, 3) },              -- the reagent bag
            [6] = { slots = 28, slot(2589, 100), slot(2770, 9) },            -- character bank: never read
            [15] = { slots = 98, slot(2589, 60) },                           -- account bank: never read
            [-1] = { slots = 4, slot(5396, 1) },                             -- keyring: not stock
        }
    end
    resetContainers()

    local addon = loadAdapter(16001)
    local Client = addon.Client

    -- Bags -----------------------------------------------------------------
    slotCalls = {}
    local items = Client:BagContents()
    check(p .. "bags: stacks of one item are added up", items[2589] == 25, items[2589])
    check(p .. "bags: the reagent bag (5) is read", items[765] == 11 and items[2447] == 3)
    check(p .. "bags: every carried bag", items[2592] == 14 and items[4306] == 7 and items[6948] == 1)
    check(p .. "bags: nothing from the bank or the keyring", items[2770] == nil and items[5396] == nil)
    check(p .. "bags: exactly containers 0 to 5 are asked", table.concat(slotCalls, ",") == "0,1,2,3,4,5",
        table.concat(slotCalls, ","))
    check(p .. "bags: one return, the items", select("#", Client:BagContents()) == 1)
    containers[0] = nil
    items = Client:BagContents()
    check(p .. "bags: a backpack that reports no slots: the other bags, no error", type(items) == "table" and items[2592] == 14)
    resetContainers()

    -- No stock event: the bank's and logout belong to nothing here any more.
    check(p .. "no stock event is registered", addon.events.BANKFRAME_OPENED == nil and addon.events.BANKFRAME_CLOSED == nil
        and addon.events.BANK_TABS_CHANGED == nil and addon.events.PLAYER_LOGOUT == nil)
    for _, name in ipairs({ "BankContents", "BankUsable", "BankKindOfBag", "MoveInFlight", "ReadsBank", "IsBankOpen",
                            "StartStock", "ClientItemCounts", "CharacterIdentity", "ShowError" }) do
        check(p .. "no " .. name .. " any more", Client[name] == nil)
    end

    -- The game's own Self-Found flag -------------------------------------------
    local flag, flagAsked = true, 0
    _G.C_PlayerInfo = { IsSelfFoundActive = function()
        flagAsked = flagAsked + 1
        return flag
    end }
    check(p .. "Self-Found: the game's flag", Client:IsSelfFoundCharacter() == true)
    flag = false
    check(p .. "Self-Found: asked again at every call, not kept", Client:IsSelfFoundCharacter() == false and flagAsked == 2,
        flagAsked)
    for _, value in ipairs({ 1, "yes", {} }) do
        flag = value
        check(p .. "Self-Found: a value that is not true is false (" .. type(value) .. ")", Client:IsSelfFoundCharacter() == false)
    end
    _G.C_PlayerInfo = nil

    -- Colour-blind mode: C_CVar.GetCVarBool, false without it.
    _G.C_CVar = nil
    check(p .. "colour-blind: no call -> false", Client:ColorblindMode() == false)
    local cvarAsked
    _G.C_CVar = { GetCVarBool = function(name) cvarAsked = name; return true end }
    check(p .. "colour-blind: the call says so -> true", Client:ColorblindMode() == true and cvarAsked == "colorblindMode")
    _G.C_CVar = { GetCVarBool = function() return false end }
    check(p .. "colour-blind: the call says no -> false", Client:ColorblindMode() == false)
    -- (Documented as a boolean that may be nil: CVarDocumentation.lua.)
    _G.C_CVar = { GetCVarBool = function() return nil end }
    check(p .. "colour-blind: nil -> false", Client:ColorblindMode() == false)
    _G.C_CVar = { GetCVarBool = function() return 1 end }
    check(p .. "colour-blind: any true value -> true", Client:ColorblindMode() == true)
    _G.C_CVar = nil

    -- The auction house by region, rules and faction.
    local savedEnum = _G.Enum
    local function world(region, rules, faction, npcFaction)
        _G.Enum = { GameRule = { HardcoreRuleset = 10, PvPRuleset = 213, RPRuleset = 214 } }
        _G.GetCurrentRegionName = function() return region end
        _G.C_GameRules = { IsGameRuleActive = function(rule)
            for _, r in ipairs(rules) do if _G.Enum.GameRule[r] == rule then return true end end
            return false
        end }
        _G.UnitFactionGroup = function(unit) if unit == "npc" then return npcFaction end return faction end
    end
    world("EU", { "PvPRuleset" }, "Alliance")
    check(p .. "AH key: eu-pvp Alliance", Client:AuctionHouseKey() == "eu-pvp Alliance", Client:AuctionHouseKey())
    world("EU", { "HardcoreRuleset", "PvPRuleset" }, "Horde")
    check(p .. "AH key: hardcore and PvP", Client:AuctionHouseKey() == "eu-hc-pvp Horde", Client:AuctionHouseKey())
    world("EU", { "HardcoreRuleset" }, "Horde")
    check(p .. "AH key: hardcore alone", Client:AuctionHouseKey() == "eu-hc-normal Horde", Client:AuctionHouseKey())
    world("EU", { "HardcoreRuleset", "RPRuleset" }, "Alliance")
    check(p .. "AH key: hardcore and roleplay", Client:AuctionHouseKey() == "eu-hc-rp Alliance", Client:AuctionHouseKey())
    world("EU", { "HardcoreRuleset", "RPRuleset", "PvPRuleset" }, "Alliance")
    check(p .. "AH key: all three", Client:AuctionHouseKey() == "eu-hc-rppvp Alliance", Client:AuctionHouseKey())
    world("EU", {}, "Alliance")
    _G.Enum.GameRule = { PvPRuleset = 213 }
    check(p .. "AH key: a missing rule name -> nil", Client:AuctionHouseKey() == nil)
    world("", { "PvPRuleset" }, "Alliance")
    check(p .. "AH key: empty region -> nil", Client:AuctionHouseKey() == nil)
    world("US", {}, "Alliance")
    check(p .. "AH key: us-normal Alliance", Client:AuctionHouseKey() == "us-normal Alliance", Client:AuctionHouseKey())
    world("EU", { "RPRuleset", "PvPRuleset" }, "Alliance")
    check(p .. "AH key: roleplay and PvP", Client:AuctionHouseKey() == "eu-rppvp Alliance", Client:AuctionHouseKey())
    world("EU", { "RPRuleset" }, "Alliance")
    check(p .. "AH key: roleplay alone", Client:AuctionHouseKey() == "eu-rp Alliance", Client:AuctionHouseKey())
    world("EU", { "PvPRuleset" }, "Alliance", nil)
    check(p .. "AH key: the npc's faction asked at the auction house, nil -> Neutral",
        Client:AuctionHouseKey(true) == "eu-pvp Neutral", Client:AuctionHouseKey(true))
    world("EU", { "PvPRuleset" }, "Alliance", "Neutral")
    check(p .. "AH key: Neutral npc", Client:AuctionHouseKey(true) == "eu-pvp Neutral")
    world("EU", { "PvPRuleset" }, "Alliance", "Horde")
    check(p .. "AH key: npc faction used at the auction house", Client:AuctionHouseKey(true) == "eu-pvp Horde")
    world("EU", { "PvPRuleset" }, nil)
    check(p .. "AH key: own faction nil -> Neutral", Client:AuctionHouseKey() == "eu-pvp Neutral")
    world(nil, { "PvPRuleset" }, "Alliance")
    check(p .. "AH key: no region -> nil", Client:AuctionHouseKey() == nil)
    world("EU", {}, "Alliance")
    _G.C_GameRules.IsGameRuleActive = function() error("boom") end
    check(p .. "AH key: a failing rule call -> nil", Client:AuctionHouseKey() == nil)
    world("EU", {}, "Alliance")
    _G.Enum = {}
    check(p .. "AH key: no Enum.GameRule -> nil", Client:AuctionHouseKey() == nil)
    _G.Enum = savedEnum
    _G.GetCurrentRegionName, _G.C_GameRules, _G.UnitFactionGroup = nil, nil, nil

    -- The clock ----------------------------------------------------------------
    _G.GetServerTime = function() return 1763900000 end
    check(p .. "Now is the server time", Client:Now() == 1763900000, Client:Now())

    -- Diagnostic -----------------------------------------------------------------
    local lines = {}
    local ok, err = pcall(Client.RunStockDiagnostic, Client, lines)
    check(p .. "diag: no Lua error", ok, err)
    local text = table.concat(lines, "\n")
    check(p .. "diag: no SECTION ERROR", not text:find("SECTION ERROR", 1, true), text)
    check(p .. "diag: the bags, container by container", text:find("bag[0] slots=16 used=3", 1, true) ~= nil
        and text:find("bag[5] slots=32 used=2", 1, true) ~= nil, text)
    check(p .. "diag: what the adapter reads", text:find("adapter bags: items=6", 1, true) ~= nil, text)
    check(p .. "diag: no bank line", not text:find("bank", 1, true), text)
    check(p .. "diag: plain ASCII", not text:find("[\128-\255]"))
    _G.C_Container.GetContainerNumSlots = function() error("boom") end
    lines = {}
    ok = pcall(Client.RunStockDiagnostic, Client, lines)
    check(p .. "diag: a failing read is reported, not raised",
        ok and table.concat(lines, "\n"):find("SECTION ERROR: bags: ", 1, true) ~= nil, table.concat(lines, "\n"))
    _G.C_Bank = nil
    _G.GetContainerNumSlots, _G.GetContainerItemInfo = nil, nil
end)

-- ===========================================================================
-- Spells the character knows, item tooltips (specializations, P121)
-- ===========================================================================
section("spells and tooltips", function()
    local p = "spells: "
    local addon = loadAdapter(16001, 18, 18)
    local Client = addon.Client
    local asked = {}
    _G.C_SpellBook = { IsSpellKnown = function(id)
        asked[#asked + 1] = id
        if id == 10656 then return true end
        if id == 10658 then return nil end
        return false
    end }
    check(p .. "known spell -> true", Client:KnowsSpell(10656) == true)
    check(p .. "unknown spell -> false", Client:KnowsSpell(10660) == false)
    check(p .. "KnowsSpell nil -> false", Client:KnowsSpell(10658) == false)
    check(p .. "asks C_SpellBook.IsSpellKnown with the id", asked[1] == 10656 and #asked == 3)

    local loads, cached = {}, { [15781] = true, [20382] = false, [99999] = true }
    _G.C_Item.IsItemDataCachedByID = function(id) return cached[id] == true end
    _G.C_Item.RequestLoadItemDataByID = function(id) loads[#loads + 1] = id end
    _G.C_Item.DoesItemExistByID = function(id) return id ~= 30000 end
    _G.C_TooltipInfo = { GetItemByID = function(id)
        if id ~= 15781 then return nil end
        return { lines = { { leftText = "Pattern: Onyxia Scale Breastplate" }, { leftText = "" },
                           { leftText = "Requires Leatherworking (300)" },
                           { leftText = "Requires Dragonscale Leatherworking" } } }
    end }
    local lines, why = Client:ItemTooltipText(15781)
    check(p .. "cached item -> its tooltip lines, empty ones dropped",
        lines and #lines == 3 and lines[3] == "Requires Dragonscale Leatherworking", tostring(why))
    local exists
    lines, why, exists = Client:ItemTooltipText(20382)
    check(p .. "tooltip not loaded -> nil, not loaded, the item exists", lines == nil and why == "not loaded" and exists == true,
        tostring(why))
    check(p .. "tooltip not loaded -> the item data is requested", loads[1] == 20382 and #loads == 1)
    lines, why, exists = Client:ItemTooltipText(30000)
    check(p .. "an item the client does not know -> not loaded, exists false", lines == nil and why == "not loaded"
        and exists == false)
    lines, why = Client:ItemTooltipText(99999)
    check(p .. "no tooltip data -> nil, no tooltip", lines == nil and why == "no tooltip", tostring(why))
    _G.C_SpellBook, _G.C_TooltipInfo = nil, nil
    _G.C_Item.IsItemDataCachedByID, _G.C_Item.RequestLoadItemDataByID, _G.C_Item.DoesItemExistByID = nil, nil, nil
end)

-- ===========================================================================
-- 5. Addon compartment replaces the minimap button on Forever (ruling L8)
-- ===========================================================================
section("compartment", function()
    local p = "compartment: "
    local registered, created = 0, 0
    _G.LibStub = function(name)
        if name == "LibDataBroker-1.1" then
            return { NewDataObject = function(_self, _name, obj) created = created + 1; return obj end }
        end
        return {
            Register = function() registered = registered + 1 end,
            Show = function() error("LibDBIcon:Show on Forever") end,
            Hide = function() error("LibDBIcon:Hide on Forever") end,
        }
    end
    _G.InCombatLockdown = function() return false end
    _G.AddonCompartmentFrame = { name = "compartment" }
    _G.LazyProf_OnAddonCompartmentClick = nil

    local function loadButton(family)
        local addon = { ClientFamily = family, db = { profile = { minimap = { hide = false } } } }
        local toggled = {}
        addon.ProfessionBrowser = { Toggle = function(_self, anchor) toggled[#toggled + 1] = anchor end }
        assert(loadfile("Modules/UI/MinimapButton.lua"))("LazyProf", addon)
        _G.LazyProf = addon
        return addon, toggled
    end

    local addon, toggled = loadButton("forever")
    addon.MinimapButton:Initialize()
    check(p .. "Forever: no LibDBIcon button", registered == 0, registered)
    check(p .. "Forever: Show/Hide do not touch LibDBIcon",
        pcall(function() addon.MinimapButton:Show(); addon.MinimapButton:Hide() end))
    check(p .. "global click handler exists", type(_G.LazyProf_OnAddonCompartmentClick) == "function")
    _G.LazyProf_OnAddonCompartmentClick("LazyProf", "LeftButton")
    check(p .. "left click toggles the profession browser at the compartment",
        #toggled == 1 and toggled[1] == _G.AddonCompartmentFrame)

    addon.dependencyCheckFailed = true
    _G.LazyProf_OnAddonCompartmentClick("LazyProf", "LeftButton")
    check(p .. "click does nothing when the dependency check failed", #toggled == 1)

    local classic = loadButton("classic")
    classic.MinimapButton:Initialize()
    check(p .. "Classic: LibDBIcon button registered", registered == 1, registered)
end)

-- ===========================================================================
-- Diagnostic: /lp diag forever
-- ===========================================================================
section("diagnostic", function()
    local p = "diag: "
    resetProfessionInfo()
    externalView = nil
    _G.ProfessionsFrame = makeProfessionsFrame()
    local addon = loadAdapter(16001, 18, 18)
    _G.C_AddOns = { GetAddOnMetadata = function(name, field) return (name == "CraftLib" and field == "Version") and "0.11.0" or nil end }
    _G.CraftLib = {
        IsReady = function() return true end,
        GetActiveProfile = function() return "FOREVER" end,
        GetProfessions = function() return { alchemy = {} } end,
    }
    addon.Pathfinder = { currentPath = { steps = { 1, 2 }, complete = false, gaps = { { skillStart = 100 } } } }
    local lines = {}
    local ok, err = pcall(addon.Client.RunDiagnostic, addon.Client, lines)
    check(p .. "no Lua error", ok, err)
    local text = table.concat(lines, "\n")
    print(text)
    check(p .. "no SECTION ERROR", not text:find("SECTION ERROR", 1, true), text)
    check(p .. "craftlib version from metadata", text:find("version=0.11.0", 1, true) ~= nil, text)
    check(p .. "profile=FOREVER", text:find("profile=FOREVER", 1, true) ~= nil, text)
    check(p .. "recipes=3 learned=2", text:find("recipes=3 learned=2", 1, true) ~= nil, text)
    check(p .. "notInCraftLib=", text:find("notInCraftLib=", 1, true) ~= nil)
    check(p .. "path line", text:find("steps=2", 1, true) ~= nil and text:find("complete=false", 1, true) ~= nil)
    check(p .. "plain ASCII", not text:find("[\128-\255]"))

    -- One failing section does not stop the rest.
    local saved = C_TradeSkillUI.GetAllRecipeIDs
    C_TradeSkillUI.GetAllRecipeIDs = function() return nil end
    lines = {}
    ok, err = pcall(addon.Client.RunDiagnostic, addon.Client, lines)
    C_TradeSkillUI.GetAllRecipeIDs = saved
    text = table.concat(lines, "\n")
    check(p .. "nil GetAllRecipeIDs does not error", ok, err)
    check(p .. "nil ids reported, later sections still print",
        text:find("nil", 1, true) ~= nil and text:find("steps=2", 1, true) ~= nil, text)
    _G.CraftLib = nil
end)

-- ===========================================================================
-- Diagnostic: the window is closed / CraftLib data checked against the client
-- ===========================================================================
section("diagnostic closed window", function()
    local p = "diag closed: "
    resetProfessionInfo()
    externalView = nil
    _G.ProfessionsFrame = makeProfessionsFrame()
    _G.ProfessionsFrame.visible = false
    local addon = loadAdapter(16001, 18, 18)
    _G.C_AddOns = { GetAddOnMetadata = function() return "0.11.0" end }
    _G.CraftLib = { IsReady = function() return true end, GetActiveProfile = function() return "FOREVER" end,
                    GetProfessions = function() return {} end }
    addon.Pathfinder = {}
    local lines = {}
    local ok, err = pcall(addon.Client.RunDiagnostic, addon.Client, lines)
    local text = table.concat(lines, "\n")
    check(p .. "no Lua error", ok, err)
    check(p .. "says the window is closed", text:find("profession window is closed", 1, true) ~= nil, text)
    check(p .. "no check against CraftLib", text:find("check difficulty", 1, true) == nil, text)

    _G.ProfessionsFrame.visible = true
    childInfo = { professionID = 0, skillLevel = 0, maxSkillLevel = 0 }
    baseInfo = { professionID = 0, skillLevel = 0, maxSkillLevel = 0 }
    lines = {}
    addon.Client:RunDiagnostic(lines)
    text = table.concat(lines, "\n")
    check(p .. "no profession: no misleading notInCraftLib count",
        text:find("notInCraftLib=", 1, true) == nil and text:find("no open profession to compare", 1, true) ~= nil, text)
    _G.CraftLib = nil
end)

section("diagnostic check", function()
    local p = "diag check: "
    resetProfessionInfo()
    externalView = nil
    _G.ProfessionsFrame = makeProfessionsFrame()
    local addon = loadAdapter(16001, 18, 18)
    _G.C_AddOns = { GetAddOnMetadata = function() return "0.11.0" end }
    _G.CraftLib = { IsReady = function() return true end, GetActiveProfile = function() return "FOREVER" end,
                    GetProfessions = function() return {} end }
    addon.Pathfinder = {}
    -- CraftLib: every recipe orange 1 / yellow 20 / green 40 / gray 60, product id + 100000.
    addon.Professions.registry.alchemy.recipes[1].reagents = { { itemId = 2589, count = 2 }, { itemId = 3371, count = 1 } }
    childInfo.skillLevel = 30          -- between yellow and green: medium
    childInfo.skillModifier = 0
    local saved = deepcopy(recipeInfos)
    recipeInfos[2329].maxTrivialLevel = 60   -- agrees
    recipeInfos[2330].maxTrivialLevel = 65   -- differs
    recipeInfos[3170].maxTrivialLevel = 0    -- client gives none
    -- 2329 learned medium (agrees), 3170 learned optimal (differs), 2330 not learned (skipped)
    C_TradeSkillUI.GetRecipeSchematic = function(id, isRecraft)
        assert(isRecraft == false, "isRecraft")
        if id == 2329 then
            return { outputItemID = 102329, reagentSlotSchematics = {
                { reagentType = 1, quantityRequired = 1, reagents = { { itemID = 3371 } } },
                { reagentType = 1, quantityRequired = 2, reagents = { { itemID = 2589 } } },
                { reagentType = 0, quantityRequired = 1, reagents = { { itemID = 5555 } } },
            } }
        end
        if id == 2330 then
            return { outputItemID = 999, reagentSlotSchematics = {
                { reagentType = 1, quantityRequired = 1, reagents = { { itemID = 2447 } } },
            } }
        end
        error("no schematic")
    end
    local lines = {}
    local ok, err = pcall(addon.Client.RunDiagnostic, addon.Client, lines)
    C_TradeSkillUI.GetRecipeSchematic = nil
    recipeInfos = saved
    local text = table.concat(lines, "\n")
    print(text)
    check(p .. "no Lua error", ok, err)
    check(p .. "no SECTION ERROR", not text:find("SECTION ERROR", 1, true), text)
    check(p .. "what was compared", text:find("check: alchemy, 3 recipes in both the client and CraftLib", 1, true) ~= nil, text)
    check(p .. "difficulty at the current skill",
        text:find("check difficulty at skill 30 (+0): agree=1 differ=1 sample(id:client/craftlib)=[3170:optimal/medium]", 1, true) ~= nil, text)
    check(p .. "gray level",
        text:find("check gray (client maxTrivialLevel): agree=1 differ=1 noClientValue=1 sample(id:client/craftlib)=[2330:65/60]", 1, true) ~= nil, text)
    check(p .. "reagents (basic slots only)",
        text:find("check reagents: agree=1 differ=1 errors=1 sample(id)=[2330]", 1, true) ~= nil, text)
    check(p .. "product",
        text:find("check product: agree=1 differ=1 sample(id:client/craftlib)=[2330:999/102330]", 1, true) ~= nil, text)
    check(p .. "plain ASCII", not text:find("[\128-\255]"))

    -- The racial modifier counts toward the skill the colours use.
    resetProfessionInfo()
    childInfo.skillLevel = 15
    childInfo.skillModifier = 15
    C_TradeSkillUI.GetRecipeSchematic = function() return { reagentSlotSchematics = {} } end
    lines = {}
    addon.Client:RunDiagnostic(lines)
    C_TradeSkillUI.GetRecipeSchematic = nil
    text = table.concat(lines, "\n")
    check(p .. "skill includes the modifier", text:find("check difficulty at skill 30 (+15)", 1, true) ~= nil, text)

    -- A learned recipe below CraftLib's orange level: that orange is too high.
    addon.Professions.registry.alchemy.recipes[3].skillRange = { orange = 50, yellow = 60, green = 70, gray = 80 }
    C_TradeSkillUI.GetRecipeSchematic = function() return { reagentSlotSchematics = {} } end
    lines = {}
    addon.Client:RunDiagnostic(lines)
    text = table.concat(lines, "\n")
    check(p .. "learned below orange counts as a difference",
        text:find("[3170:optimal/belowOrange]", 1, true) ~= nil, text)

    -- Someone else's list: the check says why it did not run.
    externalView = "linked"
    lines = {}
    addon.Client:RunDiagnostic(lines)
    C_TradeSkillUI.GetRecipeSchematic = nil
    externalView = nil
    text = table.concat(lines, "\n")
    check(p .. "not your own list: check skipped with a reason",
        text:find("check: skipped", 1, true) ~= nil and text:find("check difficulty", 1, true) == nil, text)
    _G.CraftLib = nil
    resetProfessionInfo()
end)

-- ===========================================================================
-- Recipe book: every recipe of the open profession with its reagents, item
-- counts, cooldown and tools; item facts; the build string
-- ===========================================================================
section("recipe book", function()
    local p = "book: "
    resetProfessionInfo()
    externalView = nil
    _G.ProfessionsFrame = makeProfessionsFrame()
    local addon = loadAdapter(16001, 18, 18)
    local Client = addon.Client
    local Basic, Finishing = Enum.CraftingReagentType.Basic, Enum.CraftingReagentType.Finishing
    local Modifying = Enum.CraftingReagentType.Modifying
    local function slot(itemId, count, extra)
        local s = { reagentType = Basic, required = true, quantityRequired = count, dataSlotType = 1,
                    reagents = { { itemID = itemId } } }
        for k, v in pairs(extra or {}) do s[k] = v end
        return s
    end
    local schematics = {
        [10572] = { outputItemID = 8212, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
            slot(4304, 16), slot(8172, 2), slot(8153, 2),
            slot(7000, 1, { reagentType = Finishing, required = false }) } },
        [10482] = { outputItemID = 8172, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
            slot(8171, 1), slot(8150, 1) } },
        [18560] = { outputItemID = 14342, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
            slot(14256, 2) } },
        [9001] = { outputItemID = 9101, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
            slot(2589, 1), { reagentType = Basic, required = true, quantityRequired = 5, dataSlotType = 3,
                             reagents = { { currencyID = 1792 } } } } },
        [9002] = { outputItemID = nil, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = { slot(2589, 1) } },
        [9003] = { outputItemID = 9103, quantityMin = 2, quantityMax = 4, reagentSlotSchematics = { slot(2589, 1) } },
        [9005] = { outputItemID = 9105, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = { slot(2589, 1) } },
        [9006] = { outputItemID = 9106, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
            slot(2589, 1, { required = false }) } },
        [9007] = { outputItemID = 9107, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
            slot(2589, 1), slot(2592, 0) } },
        [9008] = { outputItemID = 9108, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
            slot(2589, 1), { reagentType = Basic, required = true, dataSlotType = 1,
                             reagents = { { itemID = 2592 } } } } },
        [9009] = { outputItemID = 9109, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
            slot(2589, 1), slot(2592, 0, { required = false }) } },
        -- Slots the player fills with a reagent of their choice: required, then not.
        [9010] = { outputItemID = 9110, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
            slot(7777, 5, { reagentType = Modifying }), slot(2589, 1) } },
        [9011] = { outputItemID = 9111, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
            slot(7777, 5, { reagentType = Modifying, required = false }), slot(2589, 1) } },
        [9012] = { outputItemID = 9112, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
            slot(7777, 5, { reagentType = Finishing }) } },
        -- The recipe does not say how many it makes.
        [9013] = { outputItemID = 9113, quantityMin = 0, quantityMax = 0, reagentSlotSchematics = { slot(2589, 1) } },
        [9014] = { outputItemID = 9114, reagentSlotSchematics = { slot(2589, 1) } },
        [9015] = { outputItemID = 9115, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {} },
        -- No item, and a reagent of the player's choice; no item, and no reagent told of.
        [9016] = { quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
            slot(2589, 1), slot(7777, 5, { reagentType = Modifying }) } },
        [9017] = { quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {} },
    }
    local ids = { 10572, 10482, 18560, 9001, 9002, 9003, 9004, 9005, 9006, 9007, 9008, 9009,
                  9010, 9011, 9012, 9013, 9014, 9015, 9016, 9017 }
    local infos = {}
    for _, id in ipairs(ids) do infos[id] = { recipeID = id, name = "Recipe " .. id, learned = id ~= 10482 } end
    local cooldowns = { [18560] = { 345600, true, 0, 0 } }
    local baseCooldowns = {}
    local savedIds, savedInfo = C_TradeSkillUI.GetAllRecipeIDs, C_TradeSkillUI.GetRecipeInfo
    C_TradeSkillUI.GetAllRecipeIDs = function() return ids end
    C_TradeSkillUI.GetRecipeInfo = function(id) return infos[id] end
    C_TradeSkillUI.GetRecipeSchematic = function(id, isRecraft)
        assert(isRecraft == false, "isRecraft")
        if id == 9004 then error("no schematic") end
        return schematics[id]
    end
    C_TradeSkillUI.GetRecipeCooldown = function(id)
        local cd = cooldowns[id]
        if cd then return unpack(cd) end
        return nil, false, 0, 0
    end
    C_TradeSkillUI.GetRecipeRequirements = function(id)
        if id == 9005 then return { { name = "Anvil", met = false, type = 1 } } end
        return {}
    end
    _G.GetSpellBaseCooldown = function(id) return baseCooldowns[id] or 0, 0 end
    local clock = 0
    _G.debugprofilestop = function() clock = clock + 2.5; return clock end

    local book = Client:RecipeBook()
    check(p .. "a book with the window open", type(book) == "table")
    book = book or { recipes = {} }
    local r = book.recipes
    check(p .. "profession key", book.key == "alchemy", book.key)
    check(p .. "every listed recipe", book.count == #ids, book.count)
    check(p .. "every listed recipe has an entry", r[9004] ~= nil and r[9006] ~= nil)
    check(p .. "time of the read from debugprofilestop", book.ms == 2.5, book.ms)
    check(p .. "which cooldown calls exist", book.cooldownCalls and book.cooldownCalls.recipe == true
        and book.cooldownCalls.spell == true)
    check(p .. "learned flag", r[10572] and r[10572].learned == true and r[10482] and r[10482].learned == false)
    check(p .. "id and name", r[10572] and r[10572].id == 10572 and r[10572].name == "Recipe 10572")
    check(p .. "output", r[10572] and r[10572].output == 8212)
    local rg = r[10572] and r[10572].reagents or {}
    check(p .. "reagents in slot order", rg[1] and rg[1].itemId == 4304 and rg[1].count == 16
        and rg[2] and rg[2].itemId == 8172 and rg[2].count == 2 and rg[3] and rg[3].itemId == 8153 and rg[3].count == 2)
    check(p .. "optional slots ignored", #rg == 3, #rg)
    check(p .. "a plain recipe is not odd and has no cooldown or needs",
        r[10572] and r[10572].odd == nil and r[10572].cooldown == false and r[10572].cooldownBy == nil
        and r[10572].needs == nil and r[10572].qmin == 1 and r[10572].qmax == 1)
    check(p .. "unlearned recipe has its reagents", r[10482] and r[10482].reagents[1].itemId == 8171
        and r[10482].reagents[2].itemId == 8150)
    check(p .. "cooldown from GetRecipeCooldown", r[18560] and r[18560].cooldown == true
        and r[18560].cooldownBy == "recipe")
    check(p .. "currency slot -> not an item", r[9001] and r[9001].odd == "not an item", r[9001] and r[9001].odd)
    check(p .. "no output item -> no item", r[9002] and r[9002].odd == "no item", r[9002] and r[9002].odd)
    check(p .. "no item, its reagents told in full -> fixed", r[9002] and r[9002].fixed == true)
    check(p .. "no item, a reagent to choose -> not fixed", r[9016] and r[9016].odd == "no item" and r[9016].fixed == nil)
    check(p .. "no item, no reagent -> not fixed", r[9017] and r[9017].odd == "no item" and r[9017].fixed == nil)
    check(p .. "only said of a recipe that is odd", r[10572] and r[10572].odd == nil and r[10572].fixed == nil)
    check(p .. "a craft that makes 2 to 4", r[9003] and r[9003].qmin == 2 and r[9003].qmax == 4 and r[9003].odd == nil)
    check(p .. "failing schematic -> no schematic", r[9004] and r[9004].odd == "no schematic",
        r[9004] and r[9004].odd)
    check(p .. "tool requirement names", r[9005] and r[9005].needs and r[9005].needs[1] == "Anvil"
        and #r[9005].needs == 1)
    -- Leaving a basic reagent out would count it as free, so it counts whatever
    -- the client says about it being required.
    check(p .. "a basic slot said not to be required still counts", r[9006] and r[9006].odd == nil
        and #r[9006].reagents == 1 and r[9006].reagents[1].itemId == 2589, r[9006] and r[9006].odd)
    check(p .. "no slot at all -> no reagents", r[9015] and r[9015].odd == "no reagents", r[9015] and r[9015].odd)
    check(p .. "a reagent with a count of 0 -> no count", r[9007] and r[9007].odd == "no count",
        r[9007] and r[9007].odd)
    check(p .. "a reagent without a count -> no count", r[9008] and r[9008].odd == "no count",
        r[9008] and r[9008].odd)
    check(p .. "... also in a basic slot said not to be required", r[9009] and r[9009].odd == "no count",
        r[9009] and r[9009].odd)
    check(p .. "a required slot of another type -> a reagent to choose", r[9010] and r[9010].odd == "a reagent to choose"
        and r[9012] and r[9012].odd == "a reagent to choose", r[9010] and r[9010].odd)
    check(p .. "an optional slot of another type is ignored", r[9011] and r[9011].odd == nil and #r[9011].reagents == 1,
        r[9011] and r[9011].odd)
    check(p .. "a recipe that makes 0 items -> no count", r[9013] and r[9013].odd == "no count", r[9013] and r[9013].odd)
    check(p .. "a recipe without an item count -> no count", r[9014] and r[9014].odd == "no count",
        r[9014] and r[9014].odd)

    -- No recipe cooldown now: the spell's base cooldown says it has one.
    cooldowns[18560] = { 0, false, 0, 0 }
    baseCooldowns[18560] = 345600000
    book = Client:RecipeBook()
    check(p .. "cooldown from GetSpellBaseCooldown", book and book.recipes[18560].cooldown == true
        and book.recipes[18560].cooldownBy == "spell")
    check(p .. "one recipe's cooldown asked alone", Client:RecipeCooldown(18560) == "spell"
        and Client:RecipeCooldown(10572) == nil)
    -- Charges count as a cooldown.
    baseCooldowns[18560] = nil
    cooldowns[18560] = { nil, false, 2, 2 }
    book = Client:RecipeBook()
    check(p .. "cooldown from charges", book and book.recipes[18560].cooldownBy == "charges")
    -- Neither call: no cooldown read, and the book says so.
    local savedCd, savedBase = C_TradeSkillUI.GetRecipeCooldown, _G.GetSpellBaseCooldown
    C_TradeSkillUI.GetRecipeCooldown, _G.GetSpellBaseCooldown = nil, nil
    book = Client:RecipeBook()
    check(p .. "no cooldown calls -> recorded, no cooldown", book and book.cooldownCalls.recipe == false
        and book.cooldownCalls.spell == false and book.recipes[18560].cooldown == false)
    check(p .. "no cooldown calls -> none told for one recipe", Client:RecipeCooldown(18560) == nil)
    C_TradeSkillUI.GetRecipeCooldown, _G.GetSpellBaseCooldown = savedCd, savedBase

    check(p .. "KnowsRecipe: a learned one, one that is not, one that is none", Client:KnowsRecipe(10572) == true
        and Client:KnowsRecipe(10482) == nil and Client:KnowsRecipe(999999) == nil)
    check(p .. "RecipeCount with the window open", Client:RecipeCount() == #ids, Client:RecipeCount())

    -- No book: someone else's list, no recipe ids, the window closed.
    externalView = "linked"
    check(p .. "nil for a list that is not the player's", Client:RecipeBook() == nil)
    externalView = nil
    C_TradeSkillUI.GetAllRecipeIDs = function() return {} end
    check(p .. "nil without recipe ids", Client:RecipeBook() == nil)
    C_TradeSkillUI.GetAllRecipeIDs = function() return ids end
    local closedClient = Client
    _G.ProfessionsFrame.visible = false
    check(p .. "nil with the window closed", closedClient:RecipeBook() == nil and closedClient:RecipeCount() == nil
        and closedClient:KnowsRecipe(10572) == nil)
    _G.ProfessionsFrame.visible = true

    -- Item facts: vendor sell value (11th), bind type (14th), quality (3rd),
    -- item level (4th) and class (12th), once cached.
    local loads, cached = {}, { [8212] = true }
    _G.C_Item.IsItemDataCachedByID = function(id) return cached[id] == true end
    _G.C_Item.RequestLoadItemDataByID = function(id) loads[#loads + 1] = id end
    local savedItemInfo = _G.C_Item.GetItemInfo
    _G.C_Item.GetItemInfo = function(id)
        if id ~= 8212 then return nil end
        return "Wild Leather Leggings", "link", 2, 45, 40, "Armor", "Leather", 1, "INVTYPE_LEGS", 1, 11585,
            4, 2, 2
    end
    local facts = Client:ItemFacts(8212)
    check(p .. "item facts: sell and bind", facts and facts.sell == 11585 and facts.bind == 2,
        facts and (tostring(facts.sell) .. "/" .. tostring(facts.bind)))
    check(p .. "item facts: quality, item level, class", facts and facts.quality == 2 and facts.level == 45
        and facts.class == 4)
    check(p .. "item facts: a cached item asks for nothing", #loads == 0)
    check(p .. "item facts: not cached -> nil", Client:ItemFacts(4304) == nil)
    check(p .. "item facts: not cached -> the data is requested once", #loads == 1 and loads[1] == 4304)
    -- Data that does not say the sell value: not known is not "sells to no vendor".
    cached[4305] = true
    _G.C_Item.GetItemInfo = function() return "Bolt", "link", 1, 1, 1, "Trade Goods", "Cloth", 20, "", 1, nil, 7, 5, 0 end
    check(p .. "item facts: no sell value in the data -> nil", Client:ItemFacts(4305) == nil)
    _G.C_Item.GetItemInfo = savedItemInfo
    _G.C_Item.IsItemDataCachedByID, _G.C_Item.RequestLoadItemDataByID = nil, nil

    local savedBuild = _G.GetBuildInfo
    _G.GetBuildInfo = function() return "1.60.1", "71037", "Dec 1 2026", 16001 end
    check(p .. "build string", Client:BuildString() == "1.60.1.71037", Client:BuildString())
    _G.GetBuildInfo = savedBuild

    C_TradeSkillUI.GetAllRecipeIDs, C_TradeSkillUI.GetRecipeInfo = savedIds, savedInfo
    C_TradeSkillUI.GetRecipeSchematic, C_TradeSkillUI.GetRecipeCooldown = nil, nil
    C_TradeSkillUI.GetRecipeRequirements = nil
    _G.GetSpellBaseCooldown, _G.debugprofilestop = nil, nil
end)

-- ===========================================================================
-- Item tooltips (ForeverTrade.lua): lines of our own at the end
-- ===========================================================================
section("item tooltip", function()
    local p = "item tooltip: "
    local SECRET = {}
    local saved = { _G.issecretvalue, _G.TooltipDataProcessor, _G.Enum, _G.GameTooltip, _G.ItemRefTooltip }
    _G.issecretvalue = function(value) return value == SECRET end
    local function tooltip()
        local tip = { lines = {}, fonts = {}, scripts = {} }
        local function Put(self, text) self.lines[#self.lines + 1] = text end
        function tip:AddLine(text) Put(self, text) end
        function tip:AddDoubleLine(left, right) Put(self, left .. "=" .. right) end
        function tip:NumLines() return #self.lines end
        function tip:GetLeftLine(n)
            return { GetFontObject = function() return self.fonts[n] or "small" end,
                     SetFontObject = function(_, font) self.fonts[n] = font end,
                     SetTextColor = function() end }
        end
        function tip:HookScript(name, fn) self.scripts[name] = fn end
        return tip
    end
    _G.GameTooltip, _G.ItemRefTooltip = tooltip(), tooltip()
    local comparison = tooltip()
    local addon = loadAdapter(16001)
    local calls = {}
    _G.Enum = setmetatable({ TooltipDataType = { Item = 0 } }, { __index = saved[3] })
    _G.TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) calls[#calls + 1] = { kind, fn } end }
    local ROWS = { { title = "LazyProf", color = { 1, 1, 1 } }, { left = "one", right = "1", color = { 1, 1, 1 } } }
    local asked, answer = {}, ROWS
    _G.GameTooltipHeaderText = "big"
    local missing = addon.Client:StartItemTooltip(function(itemId)
        asked[#asked + 1] = itemId
        if answer == "error" then error("broken") end
        return answer
    end)
    check(p .. "one call, for items", #missing == 0 and #calls == 1 and calls[1][1] == 0)
    local show = calls[1][2]
    show(_G.GameTooltip, { id = 8212 })
    check(p .. "set apart, the title, then left and right", table.concat(_G.GameTooltip.lines, ",") == " ,LazyProf,one=1"
        and asked[1] == 8212, table.concat(_G.GameTooltip.lines, ","))
    check(p .. "only the title is bigger", _G.GameTooltip.fonts[2] == "big" and not _G.GameTooltip.fonts[1] and not _G.GameTooltip.fonts[3])
    _G.GameTooltip.scripts.OnTooltipCleared(_G.GameTooltip)
    check(p .. "its font goes back when the tooltip is emptied", _G.GameTooltip.fonts[2] == "small")
    _G.GameTooltip.fonts[2] = nil
    _G.GameTooltip.scripts.OnTooltipCleared(_G.GameTooltip)
    check(p .. "once", _G.GameTooltip.fonts[2] == nil)
    -- Another addon may replace the script that tells of an emptied tooltip: then the
    -- line is put back when the next title is made bigger.
    show(_G.GameTooltip, { id = 8212 })
    _G.GameTooltip.lines = { "another", "item", "with", "four lines" }
    show(_G.GameTooltip, { id = 8212 })
    check(p .. "a title nobody told us was emptied is small again at the next one",
        _G.GameTooltip.fonts[5] == "small" and _G.GameTooltip.fonts[6] == "big", tostring(_G.GameTooltip.fonts[5]))
    _G.GameTooltip.scripts.OnTooltipCleared(_G.GameTooltip)
    _G.GameTooltip.lines, _G.GameTooltip.fonts = {}, {}
    _G.GameTooltip.lines, _G.GameTooltip.GetLeftLine = {}, nil
    show(_G.GameTooltip, { id = 8212 })
    check(p .. "a font that cannot be set costs no line", #_G.GameTooltip.lines == 3)
    asked = { 8212 }
    show(_G.ItemRefTooltip, { id = 8212 })
    check(p .. "in the window of a link too", #_G.ItemRefTooltip.lines == 3)
    show(comparison, { id = 8212 })
    check(p .. "none in another tooltip", #comparison.lines == 0 and #asked == 2)

    _G.GameTooltip.lines, asked = {}, {}
    local noAccess = setmetatable({}, { __index = function() error("no access") end })
    for _, data in ipairs({ { id = SECRET }, {}, { id = "8212" }, { id = 0 }, SECRET, noAccess }) do
        check(p .. "an id that cannot be read: no error", pcall(show, _G.GameTooltip, data))
    end
    check(p .. "no data: no error", pcall(show, _G.GameTooltip, nil))
    check(p .. "nothing asked, no line", #asked == 0 and #_G.GameTooltip.lines == 0)
    answer = nil
    show(_G.GameTooltip, { id = 8212 })
    answer = "error"
    check(p .. "a failure stays out of the tooltip", pcall(show, _G.GameTooltip, { id = 8212 }))
    check(p .. "no line of either", #asked == 2 and #_G.GameTooltip.lines == 0)

    for _, gone in ipairs({ "TooltipDataProcessor", "Enum" }) do
        local kept = _G[gone]
        _G[gone] = nil
        local ok, off = pcall(addon.Client.StartItemTooltip, addon.Client, function() end)
        check(p .. "without " .. gone .. ": named, no error", ok and #off == 1, off)
        _G[gone] = kept
    end
    calls = {}
    loadAdapter(11508).Client:StartItemTooltip(function() end)
    check(p .. "Classic adds nothing", #calls == 0)
    _G.issecretvalue, _G.TooltipDataProcessor, _G.Enum, _G.GameTooltip, _G.ItemRefTooltip = unpack(saved, 1, 5)
end)

-- ===========================================================================
-- 6. Crafts (ForeverTrade.lua): the player's own finished casts and the results
-- ===========================================================================
section("crafts", function()
    local p = "crafts: "
    local SECRET = {}
    local savedSecret, savedFrame = _G.issecretvalue, _G.CreateFrame
    local frames, unknown = {}, nil   -- unknown: an event this client does not have
    _G.issecretvalue = function(value) return value == SECRET end
    _G.CreateFrame = function()
        local frame = { units = {}, events = {} }
        local function known(event) if event == unknown then error("unknown event " .. event) end end
        function frame:RegisterUnitEvent(event, ...) known(event) self.units[event] = { ... } end
        function frame:RegisterEvent(event) known(event) self.events[event] = true end
        function frame:SetScript(name, fn) self[name] = fn end
        frames[#frames + 1] = frame
        return frame
    end
    local seen = {}
    local function callbacks()
        return { onCast = function(...) seen[#seen + 1] = { ... } end, onResult = function(...) seen[#seen + 1] = { ... } end }
    end
    local addon = loadAdapter(16001)
    local missing = addon.Client:StartCrafts(callbacks())
    check(p .. "no event is missing", type(missing) == "table" and #missing == 0)
    local frame = frames[1]
    local units = frame.units.UNIT_SPELLCAST_SUCCEEDED
    check(p .. "one frame of its own", #frames == 1 and next(addon.events) == nil)
    check(p .. "casts of the player alone", units and #units == 1 and units[1] == "player" and not frame.events.UNIT_SPELLCAST_SUCCEEDED)
    check(p .. "the result event, and nothing more", sortedKeys(frame.events) == "TRADE_SKILL_ITEM_CRAFTED_RESULT")

    local function cast(spellId) frame:OnEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-1", spellId, 12) end
    local function result(data) frame:OnEvent("TRADE_SKILL_ITEM_CRAFTED_RESULT", data) end
    cast(10572)
    check(p .. "a cast hands over its spell id alone", #seen == 1 and #seen[1] == 1 and seen[1][1] == 10572)
    cast(SECRET)
    cast(nil)
    check(p .. "a secret spell id calls nothing", #seen == 1)
    result({ itemID = 8212, quantity = 2, operationID = 7, itemGUID = "Item-1", hyperlink = "link", multicraft = 0 })
    check(p .. "a result: item, units, operation", #seen == 2 and #seen[2] == 3 and seen[2][1] == 8212
        and seen[2][2] == 2 and seen[2][3] == 7)
    result({ itemID = 8212, quantity = 1 })
    check(p .. "no operation reads as 0", #seen == 3 and seen[3][3] == 0)
    result({ itemID = 8212, quantity = 1, operationID = SECRET })
    check(p .. "so does a secret one", #seen == 4 and seen[4][3] == 0)
    result({ itemID = SECRET, quantity = 1, operationID = 1 })
    result({ itemID = 8212, quantity = SECRET, operationID = 1 })
    result({ itemID = 0, quantity = 0, operationID = 0 })
    result(SECRET)
    result(nil)
    result(setmetatable({}, { __index = function() error("no access") end }))
    check(p .. "a result that cannot be read calls nothing", #seen == 4, #seen)

    -- An event the client does not know: that one is off and named, the other works.
    for _, event in ipairs({ "UNIT_SPELLCAST_SUCCEEDED", "TRADE_SKILL_ITEM_CRAFTED_RESULT" }) do
        frames, unknown, seen = {}, event, {}
        local ok, off = pcall(addon.Client.StartCrafts, addon.Client, callbacks())
        check(p .. event .. " missing: named, no error", ok and #off == 1 and off[1] == event, off)
        frame = frames[1]
        local casts, results = frame.units.UNIT_SPELLCAST_SUCCEEDED, frame.events.TRADE_SKILL_ITEM_CRAFTED_RESULT
        check(p .. event .. " missing: the other is listened to", (casts or results) and not (casts and results))
    end
    unknown = nil

    frames = {}
    local logouts = 0
    missing = addon.Client:StartLogout(function() logouts = logouts + 1 end)
    check(p .. "logout: the event before the save is written", #missing == 0 and sortedKeys(frames[1].events) == "PLAYER_LOGOUT")
    frames[1]:OnEvent("PLAYER_LOGOUT")
    check(p .. "logout is told", logouts == 1)
    unknown = "PLAYER_LOGOUT"
    missing = addon.Client:StartLogout(function() end)
    check(p .. "logout missing: named, no error", #missing == 1 and missing[1] == "PLAYER_LOGOUT")
    unknown = nil

    frames = {}
    local classic = loadAdapter(11508)
    classic.Client:StartCrafts(callbacks())
    classic.Client:StartLogout(function() end)
    check(p .. "Classic listens to nothing", #frames == 0 and next(classic.events) == nil)
    _G.issecretvalue, _G.CreateFrame = savedSecret, savedFrame
end)

-- ===========================================================================
-- 7. The mailbox (ForeverTrade.lua): what is taken out of auction house mail
-- ===========================================================================
section("mail", function()
    local p = "mail: "
    local SECRET = {}
    local NAMES = { "issecretvalue", "CreateFrame", "hooksecurefunc", "GetInboxNumItems", "GetInboxHeaderInfo",
        "GetInboxInvoiceInfo", "GetInboxItem", "HasInboxItem", "GetInboxText", "TakeInboxMoney", "TakeInboxItem",
        "AutoLootMailItem", "AUCTION_SOLD_MAIL_SUBJECT", "AUCTION_WON_MAIL_SUBJECT", "AUCTION_EXPIRED_MAIL_SUBJECT",
        "AUCTION_REMOVED_MAIL_SUBJECT", "AUCTION_MAIL_ITEM_STACK" }
    local saved = {}
    for _, name in ipairs(NAMES) do saved[name] = _G[name] end

    local frames, hooks, unknown = {}, {}, nil
    _G.issecretvalue = function(value) return value == SECRET end
    _G.CreateFrame = function()
        local frame = { events = {} }
        function frame:RegisterEvent(event)
            if event == unknown then error("unknown event " .. event) end
            self.events[event] = true
        end
        function frame:SetScript(name, fn) self[name] = fn end
        frames[#frames + 1] = frame
        return frame
    end
    _G.hooksecurefunc = function(name, fn)
        if name == unknown then error("no function " .. name) end
        hooks[name] = fn
    end
    local function subjects(sold, won, expired, removed)
        _G.AUCTION_SOLD_MAIL_SUBJECT, _G.AUCTION_WON_MAIL_SUBJECT = sold, won
        _G.AUCTION_EXPIRED_MAIL_SUBJECT, _G.AUCTION_REMOVED_MAIL_SUBJECT = expired, removed
    end
    local function english()
        subjects("Auction successful: %s", "Auction won: %s", "Auction expired: %s", "Auction canceled: %s")
        _G.AUCTION_MAIL_ITEM_STACK = "%s (%d)"
    end
    english()

    -- mail = { subject, sender, money, cod, invoice = { 13 values }, items = { [slot] = { name, id, icon, count, ... } } }
    local mails = {}
    _G.GetInboxNumItems = function() return #mails, #mails + 20 end
    _G.GetInboxHeaderInfo = function(index)
        local mail = mails[index]
        if not mail then return nil end
        if mail.broken then error("no header") end
        return "icon", "stationery", mail.sender or "Horde Auction House", mail.subject, mail.money or 0, mail.cod or 0,
            29.5, mail.items and 1 or nil, false, false, true, false, false
    end
    _G.GetInboxInvoiceInfo = function(index) if mails[index].invoice then return unpack(mails[index].invoice, 1, 13) end end
    _G.HasInboxItem = function(index, slot) return mails[index].items ~= nil and mails[index].items[slot] ~= nil end
    _G.GetInboxItem = function(index, slot)
        local item = mails[index].items and mails[index].items[slot]
        if item then return unpack(item, 1, 7) end
    end
    _G.GetInboxText = function() error("the text of a mail was read") end

    local takes, skips, updates, failed, closed = {}, {}, {}, 0, 0
    local callbacks = {
        onTake = function(take) takes[#takes + 1] = take end,
        onSkip = function(why) skips[#skips + 1] = why end,
        onUpdate = function(inbox) updates[#updates + 1] = inbox end,
        onFailed = function() failed = failed + 1 end,
        onClosed = function() closed = closed + 1 end,
    }
    local addon = loadAdapter(16001)
    local missing = addon.Client:StartMail(callbacks)
    check(p .. "nothing is missing", type(missing) == "table" and #missing == 0)
    local frame = frames[1]
    check(p .. "its events", #frames == 1 and sortedKeys(frame.events) == "MAIL_CLOSED,MAIL_FAILED,MAIL_INBOX_UPDATE,MAIL_SHOW,MAIL_SUCCESS",
        sortedKeys(frame.events))
    check(p .. "the three ways to take", sortedKeys(hooks) == "AutoLootMailItem,TakeInboxItem,TakeInboxMoney", sortedKeys(hooks))

    -- What the first mail gives for one take call; the takes of it.
    local function take(mail, how, ...)
        mails, takes, skips = { mail }, {}, {}
        hooks[how or "TakeInboxItem"](1, ...)
        return takes[1] and takes[1].mail, takes
    end
    local function leggings(count) return { [1] = { "Wild Leather Leggings", 8212, "icon", count or 1, 2, true, false } } end

    -- A sale with its invoice: thirteen values, each at its place.
    local invoice = { "seller", "Wild Leather Leggings", "Buyerella", 14450, 15000, 600, 722, 0, 12, 30, 1, false, "thirteenth" }
    mails = { { subject = "x", money = 1 }, { subject = "Auction successful: Something else", money = 14328, invoice = invoice } }
    hooks.TakeInboxMoney(2)
    local mail = takes[1] and takes[1].mail
    check(p .. "where it was taken", #takes == 1 and takes[1].index == 2 and takes[1].slot == "money" and takes[1].inbox.total == 2)
    check(p .. "with the inbox as it was then", takes[1].inbox.At(2) == takes[1].mail.key and select(2, takes[1].inbox.At(1)) == true)
    check(p .. "a sale: name, units and money of the invoice", mail.type == "sold" and mail.name == "Wild Leather Leggings"
        and mail.units == 1 and mail.bid == 14450 and mail.deposit == 600 and mail.cut == 722 and mail.money == 14328)
    check(p .. "its days left, no items", mail.daysLeft == 29.5 and next(mail.items) == nil)
    local names = false
    for key, value in pairs(mail) do if key ~= "key" and tostring(value):find("Buyerella") then names = true end end
    check(p .. "the buyer's name is nowhere", not names and not mail.key:find("Buyerella"))

    -- What else the invoice says; of the buyer only that it names none.
    local function sale(buyer, buyout, delay)
        return take({ subject = "x", money = 14328,
            invoice = { "seller", "Leggings", buyer, 39500, buyout, 600, 1975, delay, 0, 0, 1, false } }, "TakeInboxMoney")
    end
    mail = sale("Buyerella", 39500, 3600)
    check(p .. "its buyout and the delay of the money", mail.buyout == 39500 and mail.delay == 3600)
    check(p .. "a buyer is named: nothing of it", mail.buyers == nil)
    names = false
    for _, value in pairs(mail) do if tostring(value):find("Buyerella") then names = true end end
    check(p .. "and the name in no field", not names)
    check(p .. "no buyer named", sale(nil, 39500, 3600).buyers == false)
    mail = sale(SECRET, SECRET, SECRET)
    check(p .. "these three secret: a sale all the same, without them", mail and mail.bid == 39500 and mail.buyers == nil
        and mail.buyout == nil and mail.delay == nil)
    mail = take({ subject = "Auction successful: X", money = 5 }, "TakeInboxMoney")
    check(p .. "without an invoice none of them", mail.buyers == nil and mail.buyout == nil and mail.delay == nil)

    -- A purchase, several stacks.
    local stacks = { [1] = { "Thick Leather", 4304, "icon", 20 }, [3] = { "Thick Leather", 4304, "icon", 5 },
                     [4] = { "Honor", 1901, "icon", 7, 1, true, true } }
    local won = { subject = "Auction won: Thick Leather (25)", items = stacks,
        invoice = { "buyer", "Thick Leather", nil, 8750, 8750, 0, 0, 0, 0, 0, 25, false } }
    mail = take(won, "TakeInboxItem", 3)
    check(p .. "a purchase", mail.type == "bought" and mail.name == "Thick Leather" and mail.units == 25 and mail.bid == 8750)
    check(p .. "its slot, and all that is in it but currencies", takes[1].slot == 3 and mail.items[1].item == 4304
        and mail.items[1].n == 20 and mail.items[3].n == 5 and mail.items[4] == nil)
    won.money = 5
    local _, all = take(won, "AutoLootMailItem")
    check(p .. "all at once: the money and each attachment", #all == 3 and all[1].slot == "money" and all[2].slot == 1
        and all[3].slot == 3, #all)
    check(p .. "with one inbox", all[1].inbox == all[2].inbox and all[2].inbox == all[3].inbox)
    won.money = nil
    _, all = take(won, "AutoLootMailItem")
    check(p .. "without money the attachments alone", #all == 2 and all[1].slot == 1)

    -- The game leaves the count of a single item out (its own mail frame: "count and count > 1").
    local function counted(kind, count, subject)
        local single = { subject = subject or "x", invoice = { kind, "Leggings", nil, 14450, 0, 600, 722, 0, 0, 0, count, false } }
        if kind == "seller" then single.money = 14328 else single.items = leggings() end
        return take(single, kind == "seller" and "TakeInboxMoney" or "TakeInboxItem", 1)
    end
    for _, kind in ipairs({ "seller", "buyer" }) do
        mail = counted(kind, nil)
        check(p .. kind .. " without a count: one", mail and mail.units == 1 and mail.invoice == true and mail.count == nil,
            mail and mail.units)
        mail = counted(kind, 20)
        check(p .. kind .. " with one", mail and mail.units == 20 and mail.count == 20)
        for _, count in ipairs({ 0, 2.5, -1 }) do
            mail = counted(kind, count, "Auction won: Leggings (3)")
            check(p .. kind .. " with a count of " .. count .. ": units not known", mail and mail.units == nil and mail.count == count)
        end
        mail = counted(kind, nil, "Auction successful: Leggings (20)")
        check(p .. kind .. " without a count, but units in the subject: not known", mail and mail.units == nil)
    end

    -- A sale whose money is still to come, and an invoice of a kind nobody knows.
    for _, kind in ipairs({ "seller_temp_invoice", "something new" }) do
        _, all = take({ subject = "Auction successful: X", money = 5, invoice = { kind, "X", nil, 5, 5, 0, 0, 0, 0, 0, 1 } },
            "TakeInboxMoney")
        check(p .. kind .. ": no take, and why", #all == 0 and #skips == 1, #all)
    end

    -- The four subjects without an invoice, in two languages.
    local function four(language, texts)
        mail = take({ subject = texts[1], money = 100 }, "TakeInboxMoney")
        check(p .. language .. " sold", mail and mail.type == "sold" and mail.name == "Leggings" and mail.money == 100
            and mail.invoice == nil and mail.bid == nil and mail.cut == nil and mail.deposit == nil and mail.units == nil)
        mail = take({ subject = texts[2], items = leggings() }, nil, 1)
        check(p .. language .. " won", mail and mail.type == "bought" and mail.name == "Leggings" and mail.bid == nil)
        mail = take({ subject = texts[3], items = leggings(20) }, nil, 1)
        check(p .. language .. " expired, units of the subject", mail and mail.type == "expired" and mail.name == "Leggings"
            and mail.units == 20 and mail.items[1].item == 8212 and mail.items[1].n == 20)
        mail = take({ subject = texts[4], items = leggings() }, nil, 1)
        check(p .. language .. " cancelled", mail and mail.type == "cancelled" and mail.name == "Leggings", mail and mail.name)
    end
    four("English", { "Auction successful: Leggings", "Auction won: Leggings", "Auction expired: Leggings (20)",
        "Auction canceled: Leggings" })
    subjects("Auktion erfolgreich: %s", "Auktion gewonnen: %s", "Auktion abgelaufen: %s", "Auktion abgebrochen: %s")
    four("German", { "Auktion erfolgreich: Leggings", "Auktion gewonnen: Leggings", "Auktion abgelaufen: Leggings (20)",
        "Auktion abgebrochen: Leggings" })
    _, all = take({ subject = "Auction expired: Leggings", items = leggings() }, nil, 1)
    check(p .. "the text of another language is none", #all == 0)
    -- French ends the subject of a cancelled one with a period, and may name the place of the text.
    subjects("Vente reussie : %s", "Vente gagnee : %s", "Vente terminee : %1$s", "Vente annulee : %s.")
    four("French", { "Vente reussie : Leggings", "Vente gagnee : Leggings", "Vente terminee : Leggings (20)",
        "Vente annulee : Leggings." })
    mail = take({ subject = "Vente annulee : Leggings (3).", items = leggings(3) }, nil, 1)
    check(p .. "units before the period", mail and mail.name == "Leggings" and mail.units == 3)
    -- One language has one text for sold and won: what is in the mail tells.
    subjects("Sold: %s", "Sold: %s", "Expired: %s", "Removed: %s")
    mail = take({ subject = "Sold: Leggings", money = 5 }, "TakeInboxMoney")
    check(p .. "one text for both: money is a sale", mail and mail.type == "sold")
    mail = take({ subject = "Sold: Leggings", items = leggings() }, nil, 1)
    check(p .. "an item a purchase", mail and mail.type == "bought")
    _, all = take({ subject = "Sold: Leggings", items = leggings(), money = 5 }, nil, 1)
    check(p .. "both: not known", #all == 0)
    english()
    _G.AUCTION_MAIL_ITEM_STACK = "%s<%d>"
    mail = take({ subject = "Auction expired: Leggings<7>", items = leggings(7) }, nil, 1)
    check(p .. "units as this client writes a stack", mail and mail.name == "Leggings" and mail.units == 7)
    english()

    mail = take({ subject = "Auction expired: 50% Off (Red) Hat (20)", items = leggings(20) }, nil, 1)
    check(p .. "a name with ( and %", mail and mail.name == "50% Off (Red) Hat" and mail.units == 20, mail and mail.name)
    mail = take({ subject = "Auction expired: Hat (Red)", items = leggings() }, nil, 1)
    check(p .. "brackets that are no number belong to it", mail and mail.name == "Hat (Red)" and mail.units == nil)

    -- Nothing of the auction house, nothing in it, nothing that can be read: no take.
    local function none(name, mailed, how, ...)
        local ok = pcall(take, mailed, how, ...)
        check(p .. name .. ": no take", ok and #takes == 0, ok and #takes)
    end
    none("a letter of a player", { subject = "RE: Auction expired: Leggings", items = leggings() }, nil, 1)
    none("a subject without a name", { subject = "Auction expired: ", items = leggings() }, nil, 1)
    none("to be paid on delivery", { subject = "Auction won: Leggings", cod = 5, items = leggings() }, nil, 1)
    none("no money", { subject = "Auction successful: X", invoice = invoice }, "TakeInboxMoney")
    none("no money and no item", { subject = "Auction successful: X", invoice = invoice }, "AutoLootMailItem")
    none("an empty slot", { subject = "Auction expired: X", items = leggings() }, nil, 2)
    none("no slot", { subject = "Auction expired: X", items = leggings() }, nil)
    none("no subject", { items = leggings() }, nil, 1)
    none("a header that raises", { broken = true, items = leggings() }, nil, 1)
    none("a secret subject", { subject = SECRET, money = 5 }, "TakeInboxMoney")
    none("a secret sender", { subject = "Auction successful: X", sender = SECRET, money = 5 }, "TakeInboxMoney")
    none("secret money", { subject = "Auction successful: X", money = SECRET }, "TakeInboxMoney")
    none("a secret item", { subject = "Auction won: X", items = { [1] = { "X", SECRET, "icon", 1 } } }, nil, 1)
    none("a secret price", { subject = "x", money = 5, invoice = { "seller", "X", nil, SECRET, 5, 5, 5, 0, 0, 0, 1 } }, "TakeInboxMoney")
    none("a price that is a text", { subject = "x", money = 5, invoice = { "seller", "X", nil, "5", 5, 5, 5, 0, 0, 0, 1 } }, "TakeInboxMoney")
    none("a secret kind", { subject = "Auction successful: X", money = 5, invoice = { SECRET, "X", nil, 5 } }, "TakeInboxMoney")
    check(p .. "and why is told", #skips == 1 and type(skips[1]) == "string")
    mails, takes = { won }, {}
    check(p .. "an index that is none", pcall(hooks.TakeInboxItem, nil, 1) and pcall(hooks.TakeInboxItem, SECRET, 1)
        and pcall(hooks.TakeInboxItem, 9, 1) and #takes == 0)

    -- The inbox as the takes are held against it.
    mails = { { subject = "Auction successful: X", money = 5, invoice = invoice }, won, { subject = "hello" }, { broken = true } }
    frame:OnEvent("MAIL_INBOX_UPDATE")
    local inbox = updates[1]
    check(p .. "an update: the mails that can be reached", #updates == 1 and inbox.total == 4)
    local key, money, slots = inbox.At(1)
    check(p .. "a mail with money", type(key) == "string" and money == true and next(slots) == nil)
    key, money, slots = inbox.At(2)
    check(p .. "one with attachments", money == false and slots[1] == true and slots[2] == nil and slots[3] == true)
    takes = {}
    hooks.TakeInboxItem(2, 1)
    check(p .. "its key is that of the take", key == takes[1].mail.key)
    stacks[1] = nil
    check(p .. "and stays when something is taken", key == (inbox.At(2)))
    check(p .. "a mail without anything", inbox.At(3) ~= nil and select(2, inbox.At(3)) == false)
    check(p .. "one that cannot be read, and none", inbox.At(4) == nil and inbox.At(5) == nil)
    _G.GetInboxNumItems = function() return SECRET end
    frame:OnEvent("MAIL_INBOX_UPDATE")
    check(p .. "a number of mails that cannot be read: no update", #updates == 1)

    frame:OnEvent("MAIL_FAILED", 8212)
    frame:OnEvent("MAIL_CLOSED")
    frame:OnEvent("MAIL_SUCCESS")
    check(p .. "a take that failed, a mailbox closed; nobody asks for the ones done", failed == 1 and closed == 1)
    callbacks.onSucceeded = function() closed = closed + 10 end
    frame:OnEvent("MAIL_SUCCESS", 8212)
    check(p .. "one done", failed == 1 and closed == 11)
    frame:OnEvent("MAIL_SHOW")   -- (nobody asks: no error)
    local shown = 0
    callbacks.onOpened = function() shown = shown + 1 end
    frame:OnEvent("MAIL_SHOW")
    check(p .. "a mailbox opened", shown == 1 and closed == 11 and #updates == 1)

    for _, name in ipairs({ "MAIL_FAILED", "TakeInboxMoney" }) do
        frames, hooks, unknown = {}, {}, name
        local ok, off = pcall(addon.Client.StartMail, addon.Client, callbacks)
        check(p .. name .. " missing: named, the rest works", ok and #off == 1 and off[1] == name
            and hooks.TakeInboxItem ~= nil and frames[1].events.MAIL_CLOSED)
    end
    unknown, frames, hooks = nil, {}, {}
    loadAdapter(11508).Client:StartMail(callbacks)
    check(p .. "Classic listens to nothing", #frames == 0 and next(hooks) == nil)
    for _, name in ipairs(NAMES) do _G[name] = saved[name] end
end)

-- ===========================================================================
-- 8. The auction house (ForeverTrade.lua): what is listed, what a purchase cost
-- ===========================================================================
section("auctions", function()
    local p = "auctions: "
    local SECRET = {}
    local NAMES = { "issecretvalue", "CreateFrame", "hooksecurefunc", "C_AuctionHouse", "C_Item" }
    local saved = {}
    for _, name in ipairs(NAMES) do saved[name] = _G[name] end

    local frames, hooks, unknown = {}, {}, nil
    _G.issecretvalue = function(value) return value == SECRET end
    _G.CreateFrame = function()
        local frame = { events = {} }
        function frame:RegisterEvent(event)
            if event == unknown then error("unknown event " .. event) end
            self.events[event] = true
        end
        function frame:SetScript(name, fn) self[name] = fn end
        frames[#frames + 1] = frame
        return frame
    end
    -- Nothing but the deposit and an auction's facts is ever asked of the auction house.
    local deposits, auctions = {}, {}
    local deposit = function() return 120 end
    local house = {
        CalculateItemDeposit = function(...) deposits[#deposits + 1] = { "item", ... } return deposit() end,
        CalculateCommodityDeposit = function(...) deposits[#deposits + 1] = { "commodity", ... } return deposit() end,
        GetAuctionInfoByID = function(id) return auctions[id] end,
    }
    _G.C_AuctionHouse = setmetatable({}, { __index = function(_, name)
        return house[name] or error("the auction house was asked for " .. name)
    end })
    _G.hooksecurefunc = function(where, name, fn)
        if where ~= _G.C_AuctionHouse then error("hooked somewhere else") end
        if name == unknown then error("no function " .. name) end
        hooks[name] = fn
    end
    -- An item location: { id, name }.
    _G.C_Item = {
        GetItemID = function(location) return location.id or error("no item there") end,
        GetItemName = function(location) return location.name end,
        GetItemInfo = function(id) if id == 4304 then return "Thick Leather" end end,
    }

    local posts, created, paids, told = {}, {}, {}, {}
    local callbacks = {
        onPost = function(post, why) posts[#posts + 1] = { post = post, why = why } end,
        onCreated = function(...) created[#created + 1] = { ... } end,
        onPaid = function(paid) paids[#paids + 1] = paid end,
        onAsked = function() told[#told + 1] = "asked" end,
        onRefused = function() told[#told + 1] = "refused" end,
        onRow = function(count, total) told[#told + 1] = count .. " of " .. total end,
        onRowStopped = function() told[#told + 1] = "stopped" end,
    }
    local addon = loadAdapter(16001)
    local missing = addon.Client:StartAuctions(callbacks)
    check(p .. "nothing is missing", type(missing) == "table" and #missing == 0)
    local frame = frames[1]
    check(p .. "its events", #frames == 1 and sortedKeys(frame.events) == "AUCTION_HOUSE_AUCTION_CREATED,"
        .. "AUCTION_HOUSE_POST_ERROR,AUCTION_HOUSE_POST_WARNING,AUCTION_HOUSE_PURCHASE_COMPLETED,"
        .. "AUCTION_MULTISELL_FAILURE,AUCTION_MULTISELL_UPDATE,COMMODITY_PRICE_UNAVAILABLE,COMMODITY_PRICE_UPDATED,"
        .. "COMMODITY_PURCHASE_FAILED,COMMODITY_PURCHASE_SUCCEEDED", sortedKeys(frame.events))
    check(p .. "its hooks", sortedKeys(hooks) == "ConfirmCommoditiesPurchase,ConfirmPostCommodity,ConfirmPostItem,"
        .. "PlaceBid,PostCommodity,PostItem,StartCommoditiesPurchase", sortedKeys(hooks))

    local LEGGINGS, LEATHER = { id = 8212, name = "Wild Leather Leggings" }, { id = 4304 }
    local function last() return posts[#posts].post end

    hooks.PostItem(LEGGINGS, 2, 3, 12000, 14450)
    local post = last()
    check(p .. "an item: which, how many, for how long", #posts == 1 and post.item == 8212
        and post.name == "Wild Leather Leggings" and post.units == 3 and post.duration == 2)
    check(p .. "each of several can become an auction of its own", post.several == true)
    check(p .. "its prices for one", post.price == 14450 and post.bid == 12000)
    check(p .. "its deposit, asked with the location", post.deposit == 120 and #deposits == 1 and deposits[1][1] == "item"
        and deposits[1][2] == LEGGINGS and deposits[1][3] == 2 and deposits[1][4] == 3)
    hooks.PostItem(LEGGINGS, 1, 1, 12000, nil)
    check(p .. "one is one", last().several == nil)
    check(p .. "a bid alone is no price", last().bid == 12000 and last().price == nil)
    hooks.PostItem(LEGGINGS, 1, 1, 0, 14450)
    check(p .. "a bid of nothing is none", last().bid == nil and last().price == 14450)
    hooks.PostCommodity(LEATHER, 3, 200, 350)
    post = last()
    check(p .. "a material: its price for one, no bid", post.item == 4304 and post.units == 200 and post.price == 350
        and post.bid == nil and post.duration == 3 and post.several == nil)
    check(p .. "its name by its id when the place gives none", post.name == "Thick Leather")
    check(p .. "its deposit, asked with the id", post.deposit == 120 and deposits[#deposits][1] == "commodity"
        and deposits[#deposits][2] == 4304)
    local before = #posts
    hooks.ConfirmPostItem(LEGGINGS, 2, 3, 12000, 14450)
    check(p .. "an item confirmed", #posts == before + 1 and last().item == 8212 and last().price == 14450 and last().bid == 12000)
    hooks.ConfirmPostCommodity(LEATHER, 3, 200, 351)
    check(p .. "a material confirmed", #posts == before + 2 and last().item == 4304 and last().price == 351)

    for name, answer in pairs({
        ["fails"] = function() error("no deposit") end, ["says nothing"] = function() end,
        ["is secret"] = function() return SECRET end, ["is no number"] = function() return "120" end,
    }) do
        deposit = answer
        hooks.PostItem(LEGGINGS, 2, 1, nil, 14450)
        check(p .. "a deposit that " .. name .. ": no field, the rest stands", last().deposit == nil and last().price == 14450)
    end
    deposit = function() return 0 end
    hooks.PostItem(LEGGINGS, 2, 1, nil, 14450)
    check(p .. "a deposit of nothing is one", last().deposit == 0)
    _G.C_Item.GetItemName = function() return SECRET end
    hooks.PostItem({ id = 999 }, 2, 1, nil, 14450)
    check(p .. "no name: none", last().item == 999 and last().name == nil)

    -- Told all the same: it takes the place of the one before.
    for name, args in pairs({
        ["a place without an item"] = { {}, 2, 1, nil, 5 }, ["no place"] = { nil, 2, 1, nil, 5 },
        ["a secret item"] = { { id = SECRET }, 2, 1, nil, 5 }, ["a secret number"] = { LEGGINGS, 2, SECRET, nil, 5 },
        ["no number"] = { LEGGINGS, 2, nil, nil, 5 }, ["a secret price"] = { LEGGINGS, 2, 1, 3, SECRET },
        ["a secret bid"] = { LEGGINGS, 2, 1, SECRET, 5 }, ["a price of another kind"] = { LEGGINGS, 2, 1, nil, "5" },
    }) do
        before = #posts
        local ok = pcall(hooks.PostItem, unpack(args, 1, 5))
        check(p .. name .. ": a post without facts, and why", ok and #posts == before + 1 and last() == nil
            and type(posts[#posts].why) == "string")
    end

    frame:OnEvent("AUCTION_HOUSE_AUCTION_CREATED", 77)
    check(p .. "created", #created == 1 and created[1][1] == 77)
    frame:OnEvent("AUCTION_HOUSE_AUCTION_CREATED", SECRET)
    check(p .. "created, its id not readable", #created == 2 and created[2][1] == nil)

    frame:OnEvent("AUCTION_HOUSE_POST_WARNING")
    frame:OnEvent("AUCTION_HOUSE_POST_ERROR")
    frame:OnEvent("AUCTION_MULTISELL_UPDATE", 2, 5)
    frame:OnEvent("AUCTION_MULTISELL_UPDATE", SECRET, 5)
    frame:OnEvent("AUCTION_MULTISELL_UPDATE", 3, nil)
    frame:OnEvent("AUCTION_MULTISELL_FAILURE")
    check(p .. "asked back, refused, a row and its end", table.concat(told, ",") == "asked,refused,2 of 5,stopped",
        table.concat(told, ","))

    -- Materials.
    local function quote(one, all) frame:OnEvent("COMMODITY_PRICE_UPDATED", one, all) end
    local function succeeded() frame:OnEvent("COMMODITY_PURCHASE_SUCCEEDED") end
    hooks.StartCommoditiesPurchase(4304, 20)
    quote(5000, 100000)
    hooks.ConfirmCommoditiesPurchase(4304, 20)
    check(p .. "confirmed: nothing is paid yet", #paids == 0)
    succeeded()
    check(p .. "succeeded: the quoted total", #paids == 1 and paids[1].item == 4304 and paids[1].units == 20
        and paids[1].total == 100000)
    succeeded()
    check(p .. "once", #paids == 1)
    hooks.StartCommoditiesPurchase(4304, 20)
    quote(5000, 100000)
    hooks.ConfirmCommoditiesPurchase(4304, 20)
    frame:OnEvent("COMMODITY_PURCHASE_FAILED")
    succeeded()
    check(p .. "failed: none", #paids == 1)
    hooks.ConfirmCommoditiesPurchase(4304, 20)
    succeeded()
    check(p .. "no quote since: none", #paids == 1)
    hooks.StartCommoditiesPurchase(4304, 20)
    quote(5000, 100000)
    hooks.StartCommoditiesPurchase(8153, 2)
    hooks.ConfirmCommoditiesPurchase(8153, 2)
    succeeded()
    check(p .. "the quote of the purchase before is not that of this one", #paids == 1)
    hooks.StartCommoditiesPurchase(4304, 20)
    quote(5000, 100000)
    frame:OnEvent("COMMODITY_PRICE_UNAVAILABLE")
    hooks.ConfirmCommoditiesPurchase(4304, 20)
    succeeded()
    check(p .. "a price that is gone: none", #paids == 1)
    hooks.StartCommoditiesPurchase(4304, 20)
    quote(5000, 100000)
    hooks.ConfirmCommoditiesPurchase(4304, 20)
    quote(5500, 110000)
    hooks.ConfirmCommoditiesPurchase(4304, 20)
    succeeded()
    check(p .. "dearer meanwhile and confirmed again: the last total", #paids == 2 and paids[2].total == 110000)
    for _, bad in ipairs({ SECRET, 0, "100000" }) do
        hooks.StartCommoditiesPurchase(4304, 20)
        quote(5000, 100000)
        quote(5000, bad)
        hooks.ConfirmCommoditiesPurchase(4304, 20)
        succeeded()
    end
    hooks.StartCommoditiesPurchase(4304, 20)
    quote(5000, 100000)
    hooks.ConfirmCommoditiesPurchase(4304, SECRET)
    succeeded()
    check(p .. "what cannot be read: none", #paids == 2)

    for name, confirm in pairs({ ["another item"] = { 8153, 20 }, ["another number"] = { 4304, 40 } }) do
        hooks.StartCommoditiesPurchase(4304, 20)
        quote(5000, 100000)
        hooks.ConfirmCommoditiesPurchase(confirm[1], confirm[2])
        succeeded()
        check(p .. name .. " than the price was asked for: none", #paids == 2)
    end
    quote(5000, 100000)
    hooks.ConfirmCommoditiesPurchase(4304, 20)
    succeeded()
    check(p .. "a price nobody asked for: none", #paids == 2)
    hooks.StartCommoditiesPurchase(8153, 2)
    hooks.StartCommoditiesPurchase(4304, 20)
    quote(80, 160)
    hooks.ConfirmCommoditiesPurchase(4304, 20)
    succeeded()
    check(p .. "the late price of the purchase before: none", #paids == 2)

    -- Single items.
    auctions[5] = { itemKey = { itemID = 8212 }, buyoutAmount = 14450, minBid = 10000 }
    auctions[6] = { itemKey = { itemID = 8212 }, minBid = 10000 }
    auctions[7] = { itemKey = { itemID = 8212 }, buyoutAmount = SECRET }
    auctions[8] = SECRET
    local function completed(id) frame:OnEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", id) end
    hooks.PlaceBid(5, 14450)
    completed(6)
    check(p .. "another auction completed: none", #paids == 2)
    completed(5)
    check(p .. "bought out: one, at that price", #paids == 3 and paids[3].item == 8212 and paids[3].units == 1
        and paids[3].total == 14450)
    completed(5)
    check(p .. "once too", #paids == 3)
    hooks.PlaceBid(5, 14449)
    completed(5)
    hooks.PlaceBid(5, 14450)
    hooks.PlaceBid(5, 14000)
    completed(5)
    check(p .. "a bid under the buyout: none", #paids == 3)
    for _, id in ipairs({ 6, 7, 8, 9 }) do
        local ok = pcall(hooks.PlaceBid, id, 14450)
        completed(id)
        check(p .. "auction " .. id .. " does not say its buyout: none, no error", ok and #paids == 3)
    end
    local ok = pcall(hooks.PlaceBid, SECRET, 14450) and pcall(hooks.PlaceBid, 5, SECRET)
        and pcall(completed, SECRET) and pcall(completed, nil)
    check(p .. "nor one that cannot be read", ok and #paids == 3)

    for name, as in pairs({ COMMODITY_PRICE_UPDATED = "COMMODITY_PRICE_UPDATED", PostItem = "C_AuctionHouse.PostItem" }) do
        frames, hooks, unknown = {}, {}, name
        local fine, off = pcall(addon.Client.StartAuctions, addon.Client, callbacks)
        check(p .. name .. " missing: named, the rest works", fine and #off == 1 and off[1] == as
            and hooks.PostCommodity ~= nil and frames[1].events.AUCTION_HOUSE_AUCTION_CREATED)
    end
    unknown, frames, hooks = nil, {}, {}
    loadAdapter(11508).Client:StartAuctions(callbacks)
    check(p .. "Classic listens to nothing", #frames == 0 and next(hooks) == nil)
    for _, name in ipairs(NAMES) do _G[name] = saved[name] end
end)

-- ===========================================================================
-- 9. How an auction ends (ForeverTrade.lua): cancelled, expired, sold, his own list
-- ===========================================================================
section("auction ends", function()
    local p = "auction ends: "
    local SECRET = {}
    local NAMES = { "issecretvalue", "CreateFrame", "hooksecurefunc", "C_AuctionHouse", "Enum" }
    local saved = {}
    for _, name in ipairs(NAMES) do saved[name] = _G[name] end

    local frames, hooks, unknown = {}, {}, nil
    _G.issecretvalue = function(value) return value == SECRET end
    _G.CreateFrame = function()
        local frame = { events = {} }
        function frame:RegisterEvent(event)
            if event == unknown then error("unknown event " .. event) end
            self.events[event] = true
        end
        function frame:SetScript(name, fn) self[name] = fn end
        frames[#frames + 1] = frame
        return frame
    end
    _G.Enum = setmetatable({ AuctionStatus = { Active = 0, Sold = 1 } }, { __index = saved.Enum })

    local BIDDER = "Buyerella"
    local queried, full, owned, infos = 0, true, {}, {}
    local cost = function() return 1200 end
    local house = {
        CancelAuction = function() error("an auction was cancelled") end,
        QueryOwnedAuctions = function() queried = queried + 1 end,
        GetCancelCost = function(id) return cost(id) end,
        GetAuctionInfoByID = function(id) return infos[id] end,
        HasFullOwnedAuctionResults = function() return full end,
        GetOwnedAuctions = function() return owned end,
    }
    _G.C_AuctionHouse = setmetatable({}, { __index = function(_, name)
        return house[name] or error("the auction house was asked for " .. name)
    end })
    _G.hooksecurefunc = function(where, name, fn)
        if where ~= _G.C_AuctionHouse then error("hooked somewhere else") end
        if name == unknown then error("no function " .. name) end
        hooks[name] = fn
    end

    local calls = {}
    local callbacks = {}
    for _, name in ipairs({ "onCancelAsked", "onCancelled", "onExpired", "onNotice", "onOwnedAsked", "onOwned" }) do
        callbacks[name] = function(...) calls[#calls + 1] = { name = name, n = select("#", ...), ... } end
    end
    local addon = loadAdapter(16001)
    local missing = addon.Client:StartAuctionEnds(callbacks)
    check(p .. "nothing is missing", type(missing) == "table" and #missing == 0, table.concat(missing or {}, ","))
    local frame = frames[1]
    check(p .. "its events", #frames == 1 and sortedKeys(frame.events) == "AUCTION_CANCELED,AUCTION_HOUSE_AUCTIONS_EXPIRED,"
        .. "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION,OWNED_AUCTIONS_UPDATED", sortedKeys(frame.events))
    check(p .. "its hooks", sortedKeys(hooks) == "CancelAuction,QueryOwnedAuctions", sortedKeys(hooks))

    -- Runs fn; whether it raised nothing and called this one callback with these values.
    local function tells(name, fn, a, b, c)
        calls = {}
        local ok = pcall(fn)
        local call = calls[1]
        return ok and #calls == 1 and call.name == name and call[1] == a and call[2] == b and call[3] == c
    end
    local function event(...)
        local args, n = { ... }, select("#", ...)
        return function() frame:OnEvent(unpack(args, 1, n)) end
    end

    check(p .. "cancelled", tells("onCancelled", event("AUCTION_CANCELED", 77), 77))
    check(p .. "cancelled, its id secret", tells("onCancelled", event("AUCTION_CANCELED", SECRET), nil))
    check(p .. "expired", tells("onExpired", event("AUCTION_HOUSE_AUCTIONS_EXPIRED", 78), 78))
    check(p .. "expired, its id secret", tells("onExpired", event("AUCTION_HOUSE_AUCTIONS_EXPIRED", SECRET), nil))
    local NOTICE = "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION"
    for kind = 0, 5 do
        check(p .. "a notice of kind " .. kind, tells("onNotice", event(NOTICE, kind, "Leggings", 79), kind, "Leggings", 79))
    end
    check(p .. "a notice without a number", tells("onNotice", event(NOTICE, 4, "Leggings"), 4, "Leggings", nil))
    check(p .. "a notice without a text", tells("onNotice", event(NOTICE, 1, nil, 79), 1, nil, 79))
    check(p .. "a notice with a secret text and number", tells("onNotice", event(NOTICE, 4, SECRET, SECRET), 4, nil, nil))
    check(p .. "a notice of a secret kind", tells("onNotice", event(NOTICE, SECRET, "Leggings", 79), nil, "Leggings", 79))

    -- Cancelling: asked for.
    local function cancel(id) return function() hooks.CancelAuction(id) end end
    infos[77] = { itemKey = { itemID = 8212 }, buyoutAmount = SECRET, bidder = BIDDER }
    check(p .. "a cancel: its fee and item", tells("onCancelAsked", cancel(77), 77, 1200, 8212))
    cost = function() return 0 end
    check(p .. "a fee of nothing is one", tells("onCancelAsked", cancel(77), 77, 0, 8212))
    cost = function() return SECRET end
    check(p .. "a secret fee is none", tells("onCancelAsked", cancel(77), 77, nil, 8212))
    cost = function() error("no such auction") end
    check(p .. "a fee that raises: the item all the same", tells("onCancelAsked", cancel(77), 77, nil, 8212))
    local answers = house.GetAuctionInfoByID
    house.GetAuctionInfoByID = function() error("no such auction") end
    check(p .. "both raise: the number alone", tells("onCancelAsked", cancel(77), 77, nil, nil))
    cost = function() return 1200 end
    check(p .. "an item that raises: the fee all the same", tells("onCancelAsked", cancel(77), 77, 1200, nil))
    house.GetAuctionInfoByID = answers
    check(p .. "no facts of the auction: no item", tells("onCancelAsked", cancel(76), 76, 1200, nil))
    infos[75], infos[74] = SECRET, { itemKey = { itemID = SECRET } }
    check(p .. "secret facts: no item", tells("onCancelAsked", cancel(75), 75, 1200, nil)
        and tells("onCancelAsked", cancel(74), 74, 1200, nil))
    calls = {}
    check(p .. "a cancel of no readable number: nothing", pcall(hooks.CancelAuction, SECRET)
        and pcall(hooks.CancelAuction, nil) and #calls == 0)

    -- The list of his own auctions.
    check(p .. "the list was asked for", tells("onOwnedAsked", function() hooks.QueryOwnedAuctions({}) end))
    local update = event("OWNED_AUCTIONS_UPDATED")
    owned = {
        { auctionID = 77, itemKey = { itemID = 8212 }, status = 0, quantity = 1, timeLeftSeconds = 3600, bidAmount = 12000,
          buyoutAmount = 14450, bidder = BIDDER, itemLink = "link" },
        { auctionID = 78, itemKey = { itemID = 4304 }, status = 1, quantity = 20, bidder = BIDDER },
        { auctionID = SECRET, itemKey = { itemID = 4304 }, status = 0, quantity = 1 },
        SECRET,
        { auctionID = 79, itemKey = SECRET, status = SECRET, quantity = SECRET, buyoutAmount = SECRET },
        { auctionID = 80, itemKey = { itemID = 4304 }, status = 7, quantity = 2 },
    }
    for name, answer in pairs({ ["not complete"] = false, ["not known to be complete"] = SECRET }) do
        full, calls = answer, {}
        check(p .. "a list " .. name .. ": nothing", pcall(update) and #calls == 0)
    end
    full, calls = true, {}
    update()
    local rows = calls[1] and calls[1][1] or {}
    check(p .. "a complete list, without the rows that have no number", #calls == 1 and calls[1].name == "onOwned" and #rows == 4
        and rows[1].auction == 77 and rows[2].auction == 78 and rows[3].auction == 79 and rows[4].auction == 80, #rows)
    check(p .. "and how many those were", calls[1] and calls[1].n == 2 and calls[1][2] == 2, calls[1] and calls[1][2])
    local row = rows[1]
    check(p .. "a row that is up", row.item == 8212 and row.status == "active" and row.units == 1 and row.left == 3600
        and row.bid == 12000 and row.buyout == 14450)
    row = rows[2]
    check(p .. "a sold one", row.item == 4304 and row.status == "sold" and row.units == 20 and row.left == nil
        and row.bid == nil and row.buyout == nil)
    check(p .. "one with nothing but its number", sortedKeys(rows[3]) == "auction", sortedKeys(rows[3]))
    check(p .. "a status nobody knows stays as it came", rows[4].status == 7)
    local named = false
    for _, one in ipairs(rows) do
        for _, value in pairs(one) do if value == BIDDER then named = true end end
    end
    check(p .. "the bidder is nowhere", not named)
    local function up(id) return { auctionID = id, itemKey = { itemID = 8212 }, status = 0, quantity = 1 } end
    for _, id in ipairs({ SECRET, "78" }) do
        owned, calls = { up(77), up(id), up(79) }, {}
        update()
        check(p .. "one of three without a readable number: two rows, one unread", #calls == 1 and #calls[1][1] == 2
            and calls[1][2] == 1)
    end
    owned, calls = { up(77), up(78), up(79) }, {}
    update()
    check(p .. "every number readable: none unread", #calls == 1 and #calls[1][1] == 3 and calls[1][2] == 0)
    owned = {}
    calls = {}
    update()
    check(p .. "a complete list of nothing is one", #calls == 1 and #calls[1][1] == 0 and calls[1][2] == 0)
    owned = SECRET
    calls = {}
    check(p .. "a list that cannot be read: nothing", pcall(update) and #calls == 0)
    house.HasFullOwnedAuctionResults = function() error("not now") end
    check(p .. "a question that raises: nothing", pcall(update) and #calls == 0)
    house.HasFullOwnedAuctionResults = function() return true end
    check(p .. "LazyProf never asks for the list", queried == 0)

    -- What this client does not know.
    owned = {}
    unknown, frames, hooks = "AUCTION_CANCELED", {}, {}
    local ok, off = pcall(addon.Client.StartAuctionEnds, addon.Client, callbacks)
    frame = frames[1]
    check(p .. "an event missing: named, the rest works", ok and #off == 1 and off[1] == "AUCTION_CANCELED"
        and tells("onExpired", event("AUCTION_HOUSE_AUCTIONS_EXPIRED", 78), 78)
        and tells("onCancelAsked", cancel(77), 77, 1200, 8212))
    unknown, frames, hooks = "CancelAuction", {}, {}
    ok, off = pcall(addon.Client.StartAuctionEnds, addon.Client, callbacks)
    check(p .. "a function to hook missing: named, the rest works", ok and #off == 1
        and off[1] == "C_AuctionHouse.CancelAuction" and hooks.QueryOwnedAuctions ~= nil)
    unknown = nil
    for _, name in ipairs({ "GetOwnedAuctions", "HasFullOwnedAuctionResults", "GetCancelCost", "GetAuctionInfoByID" }) do
        local had = house[name]
        house[name], frames, hooks = nil, {}, {}
        ok, off = pcall(addon.Client.StartAuctionEnds, addon.Client, callbacks)
        frame = frames[1]
        calls = {}
        check(p .. name .. " missing: named, the rest works", ok and #off == 1 and off[1] == "C_AuctionHouse." .. name
            and pcall(update) and #calls == (name:find("Owned") and 0 or 1)
            and tells("onCancelled", event("AUCTION_CANCELED", 77), 77))
        house[name] = had
    end

    frames, hooks = {}, {}
    loadAdapter(11508).Client:StartAuctionEnds(callbacks)
    check(p .. "Classic listens to nothing", #frames == 0 and next(hooks) == nil)
    for _, name in ipairs(NAMES) do _G[name] = saved[name] end
end)

print(string.format("\n%d/%d checks passed", total - failures, total))
os.exit(failures == 0 and 0 or 1)
