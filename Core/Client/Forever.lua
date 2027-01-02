-- Core/Client/Forever.lua
-- WoW Forever implementation of LazyProf.Client: the one place that talks to
-- that client's profession window (ProfessionsFrame + C_TradeSkillUI), its
-- spell-book profession list and C_Item. Forever plays like Classic but runs
-- the retail engine, so none of the Classic trade-skill globals exist there.
--
-- Facts below cite Blizzard's UI source for this client (Gethe/wow-ui-source,
-- forever branch, 1.60.1 build 70938; paths under Interface/AddOns/) or the
-- dump of the running client's globals (Ketho BlizzardInterfaceResources,
-- forever branch: Resources/GlobalAPI.lua / Events.lua / LuaEnum.lua /
-- AtlasInfo.lua). Ones that could not be settled from source are listed for
-- an in-game check where they are used.
local ADDON_NAME, LazyProf = ...

if LazyProf.ClientFamily ~= "forever" then return end

local Client = {}
LazyProf.Client = Client

-- Enum.TradeskillRelativeDifficulty (LuaEnum.lua:7883-7888) -> the names the
-- arrow colours use. Same mapping Blizzard's recipe list draws with
-- (Blizzard_ProfessionsTemplates/Blizzard_ProfessionsRecipeList.lua:1-5, 292-297).
local DIFFICULTY = {
    [Enum.TradeskillRelativeDifficulty.Optimal] = "optimal",
    [Enum.TradeskillRelativeDifficulty.Medium] = "medium",
    [Enum.TradeskillRelativeDifficulty.Easy] = "easy",
    [Enum.TradeskillRelativeDifficulty.Trivial] = "trivial",
}

-- The recipe list ScrollBox: ProfessionsFrame
-- (Blizzard_Professions/Camelot/Blizzard_ProfessionsFrame.xml:10) > CraftingPage
-- (same file :68) > RecipeList (Blizzard_Professions/Blizzard_ProfessionsCrafting.xml:135)
-- > ScrollBox (Blizzard_ProfessionsTemplates/Blizzard_ProfessionsRecipeList.xml:76),
-- a WowScrollBoxList, i.e. ScrollBoxListMixin
-- (Blizzard_SharedXML/Shared/Scroll/ScrollTemplates.xml:4).
local function RecipeScrollBox()
    return ProfessionsFrame.CraftingPage.RecipeList.ScrollBox
end

-- Is the profession window open on its recipe list? On Forever the frame also
-- hosts a profession-book page and stays shown with it after the trade skill
-- closes (Blizzard_Professions/Camelot/Blizzard_ProfessionsFrame.lua:110-113,
-- 127-134), so the recipe list (CraftingPage) must be the page shown.
function Client:IsOpen()
    return (ProfessionsFrame ~= nil and ProfessionsFrame:IsShown()
        and ProfessionsFrame.CraftingPage:IsShown()) and true or false
end

-- Frame the side panels anchor to.
function Client:AnchorFrame()
    return ProfessionsFrame
end

-- How far right of the anchor frame's right edge the side panels sit by
-- default: 10 px past the profession side tabs, which hang outside the
-- window's right edge from 60 px down
-- (Blizzard_Professions/Camelot/Blizzard_ProfessionsFrame.xml:13-21). A tab is
-- as wide as the "common-sidetab" atlas (SidePanelTabButtonMixin,
-- Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.lua:311-330; wider on
-- this client, SharedUIPanelTemplates.xml:1013), 55 px here (Ketho
-- BlizzardInterfaceResources, forever branch, Resources/AtlasInfo.lua:3758).
local SIDE_TAB_WIDTH = 55
local PANEL_GAP = 10

function Client:PanelOffsetX()
    return SIDE_TAB_WIDTH + PANEL_GAP
end

-- The open profession, the way Blizzard reads it (Professions.GetProfessionInfo,
-- Blizzard_ProfessionsTemplates/Blizzard_Professions.lua:1665-1676): the child
-- line, or the base line when the child's professionID is 0.
-- Verify in game: recipes and skill-ups follow the child line's skillLevel.
local function ProfessionInfo()
    local info = C_TradeSkillUI.GetChildProfessionInfo()
    if info.professionID == 0 then
        info = C_TradeSkillUI.GetBaseProfessionInfo()
    end
    return info
end

-- Registered profession key of a skill line (nil when none matches).
local function ProfKeyForSkillLine(skillLine)
    local key = LazyProf.Constants.SKILL_LINE_PROFESSION[skillLine]
    local registry = LazyProf.Professions and LazyProf.Professions.registry
    if key and registry and registry[key] then
        return key
    end
    return nil
end

-- Is the window showing the player's own list? Not when it shows a linked
-- player's, a guild member's or the guild's list, or NPC crafting - the same
-- test as Professions.InLocalCraftingMode
-- (Blizzard_ProfessionsTemplates/Blizzard_Professions.lua:377-383; the calls
-- are in the client dump, GlobalAPI.lua:4409, 4425-4427).
local function ShowsOwnList()
    return not (C_TradeSkillUI.IsNPCCrafting() or C_TradeSkillUI.IsTradeSkillGuild()
        or C_TradeSkillUI.IsTradeSkillGuildMember() or C_TradeSkillUI.IsTradeSkillLinked())
end

-- Current profession line: profession key (nil when no registered profession
-- matches, or when the list is someone else's - so no path is built and their
-- recipes never reach the player's learned cache), skill level and max skill
-- level. The line is the parent when there is one
-- (Professions.GetEffectiveSkillLineID,
-- Blizzard_ProfessionsTemplates/Blizzard_Professions.lua:1678-1681).
function Client:GetLine()
    local info = ProfessionInfo()
    local skillLine = info.parentProfessionID or info.professionID
    local key = ShowsOwnList() and ProfKeyForSkillLine(skillLine) or nil
    return key, info.skillLevel, info.maxSkillLevel
end

-- Name of the open profession when the window shows the player's own list
-- and no registered profession (no recipe data) matches its line, for the
-- "no recipe data" notice; nil otherwise. The name is the one Blizzard shows:
-- the parent line's name when there is one (displayName in
-- Professions.GetProfessionInfo, Blizzard_ProfessionsTemplates/Blizzard_Professions.lua:1673;
-- fields in Blizzard_APIDocumentationGenerated/TradeSkillUITypesDocumentation.lua:361-376).
function Client:NoDataProfessionName()
    if not ShowsOwnList() then return nil end
    local info = ProfessionInfo()
    if ProfKeyForSkillLine(info.parentProfessionID or info.professionID) then return nil end
    local name = info.parentProfessionName or info.professionName
    if not name or name == "" then return nil end
    return name
end

-- Known recipe spell ids of the open profession: { [spellId] = true }. Every
-- learned id, whatever the list's filters show: Blizzard builds the visible
-- list from GetFilteredRecipeIDs
-- (Blizzard_ProfessionsTemplates/Blizzard_Professions.lua:847), this reads the
-- unfiltered GetAllRecipeIDs (GlobalAPI.lua:4327; not in the API docs).
-- GetRecipeInfo may return nil (Blizzard_APIDocumentationGenerated/
-- TradeSkillUIDocumentation.lua:639-652).
-- Verify in game: GetAllRecipeIDs returns an array of recipe spell ids.
function Client:KnownRecipeIds(profKey)
    local known = {}
    for _, recipeID in ipairs(C_TradeSkillUI.GetAllRecipeIDs()) do
        local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
        if info and info.learned then
            known[recipeID] = true
        end
    end
    return known
end

-- Whether the character has learned one recipe; nil when the client does not say (the
-- profession window is closed). One call: cheap enough to ask at every list update.
function Client:KnowsRecipe(recipeId)
    if not self:IsOpen() then return nil end
    local info = C_TradeSkillUI.GetRecipeInfo(recipeId)
    return info and info.learned or nil
end

-- The player's rank in a profession from the spell-book professions (works
-- with the window closed). GetProfessions returns up to seven indices with
-- nil for empty slots (Blizzard_Professions/Camelot/Blizzard_ProfessionsFrame.lua:4);
-- GetProfessionInfo's 7th return is the parent skill line (the same file
-- compares it with the effective line, :28-30, :48-51). 0 when not trained.
-- Verify in game: this rank equals the open window's skillLevel.
local function ProfessionIndices(...)
    return select("#", ...), { ... }
end

-- Rank and cap (maxRank, the 4th return: Blizzard_Professions/Camelot/
-- Blizzard_ProfessionsFrame.lua:48 names every return) of a profession, with
-- its window closed. 0 and nil when not trained.
-- Verify in game: this cap equals the open window's maxSkillLevel.
function Client:ProfessionRank(profKey)
    local skillLine
    for line, key in pairs(LazyProf.Constants.SKILL_LINE_PROFESSION) do
        if key == profKey then skillLine = line end
    end
    if not skillLine then return 0, nil end

    local count, indices = ProfessionIndices(GetProfessions())
    for i = 1, count do
        local index = indices[i]
        if index then
            local _, _, rank, maxRank, _, _, line = GetProfessionInfo(index)
            if line == skillLine then
                rank = rank or 0
                if type(maxRank) ~= "number" or maxRank < rank or maxRank <= 0 then
                    maxRank = nil
                end
                return rank, maxRank
            end
        end
    end
    return 0, nil
end

function Client:PlayerSkill(profKey)
    return (self:ProfessionRank(profKey))
end

-- Every return of the client's item-info call (11th = vendor sell price);
-- nothing until the item is cached
-- (Blizzard_APIDocumentationGenerated/ItemDocumentation.lua:626-629).
function Client:GetItemInfo(itemId)
    return C_Item.GetItemInfo(itemId)
end

-- The item reagents of a recipe schematic, in slot order:
-- { { itemId, count }, ... }, plus "not an item" when a reagent slot holds no
-- item (a currency slot, or no itemID on its first reagent), or "no count"
-- when it does not say how many (a count of 0 would make the reagent free), or
-- "a reagent to choose" when the craft requires a slot that is not basic: the
-- player picks what goes in, so its cost is not known (Blizzard has the case as
-- ProfessionsUtil.IsReagentSlotModifyingRequired,
-- Blizzard_FrameXMLUtil/ProfessionsUtil.lua:136). The first of them met. Slots of
-- another type the craft does not require do not count
-- (CraftingReagentSlotSchematic: Blizzard_APIDocumentationGenerated/
-- TradeSkillUITypesDocumentation.lua:243-259; `required` is never nil there). A
-- basic slot always counts, whatever `required` says: left out, it would be free.
-- The recipe book and the /lp diag forever reagent check both read slots here.
local function ReagentSlots(schematic)
    local list, odd = {}, nil
    local slotTypes = Enum.TradeskillSlotDataType
    local currency = slotTypes and slotTypes.Currency
    for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
        if slot.reagentType ~= Enum.CraftingReagentType.Basic then
            if slot.required ~= false then odd = odd or "a reagent to choose" end
        else
            local first = slot.reagents and slot.reagents[1]
            if (currency ~= nil and slot.dataSlotType == currency) or not (first and first.itemID) then
                odd = odd or "not an item"
            else
                local count = slot.quantityRequired
                if type(count) ~= "number" or count < 1 then odd = odd or "no count" end
                list[#list + 1] = { itemId = first.itemID, count = count }
            end
        end
    end
    return list, odd
end

-- Whether a recipe has a cooldown, and which call said so: the recipe's
-- cooldown now or its charges (C_TradeSkillUI.GetRecipeCooldown, read as
-- Blizzard does in Professions.IsRecipeOnCooldown,
-- Blizzard_ProfessionsTemplates/Blizzard_Professions.lua:1570-1580; in the
-- client dump, Ketho GlobalAPI.lua:4373, not in the API docs), else the
-- spell's base cooldown in milliseconds (GetSpellBaseCooldown, GlobalAPI.lua:5894).
-- GetRecipeCooldown answers only while the recipe is cooling down; the base
-- cooldown also covers a recipe that is ready now.
-- Verify in game: GetSpellBaseCooldown of a transmute or Mooncloth is above 0.
local function ReadCooldown(recipeId, recipeCall, spellCall)
    if recipeCall then
        local ok, cooldown, _, _, maxCharges = pcall(recipeCall, recipeId)
        if ok then
            if type(cooldown) == "number" and cooldown > 0 then return "recipe" end
            if type(maxCharges) == "number" and maxCharges > 0 then return "charges" end
        end
    end
    if spellCall then
        local ok, base = pcall(spellCall, recipeId)
        if ok and type(base) == "number" and base > 0 then return "spell" end
    end
    return nil
end

-- Names of the tools and places a recipe needs (an anvil, a forge, a
-- campfire): C_TradeSkillUI.GetRecipeRequirements gives { name, met, type }
-- records (TradeSkillUIDocumentation.lua:738-751,
-- TradeSkillUITypesDocumentation.lua:271-279). nil when it needs none.
local function RecipeNeeds(recipeId)
    local call = C_TradeSkillUI.GetRecipeRequirements
    if not call then return nil end
    local ok, requirements = pcall(call, recipeId)
    if not (ok and type(requirements) == "table") then return nil end
    local names = {}
    for _, req in ipairs(requirements) do
        if req.name then names[#names + 1] = req.name end
    end
    return #names > 0 and names or nil
end

-- One recipe of the book from its schematic (GetRecipeSchematic,
-- TradeSkillUIDocumentation.lua:753-767; CraftingRecipeSchematic,
-- TradeSkillUITypesDocumentation.lua:283-298). `odd` names the first thing
-- that keeps the recipe from being judged; `fixed` = true stands beside it when the
-- reagents are nevertheless told in full, none of them to choose (what an enchant
-- uses up is known, though it makes no item).
local function BookRecipe(recipeId, recipeCall, spellCall)
    local info = C_TradeSkillUI.GetRecipeInfo(recipeId)
    local entry = { id = recipeId, name = info and info.name, learned = (info and info.learned) and true or false,
                    reagents = {} }
    local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeId, false)
    if ok and schematic then
        entry.name = entry.name or schematic.name
        entry.output = schematic.outputItemID
        entry.qmin, entry.qmax = schematic.quantityMin, schematic.quantityMax
        local reagents, slotOdd = ReagentSlots(schematic)
        entry.reagents = reagents
        if not entry.output then
            entry.odd = "no item"
        elseif type(entry.qmin) ~= "number" or entry.qmin < 1 then
            entry.odd = "no count"
        elseif slotOdd then
            entry.odd = slotOdd
        elseif #reagents == 0 then
            -- A craft without reagents would be shown as costing nothing.
            entry.odd = "no reagents"
        end
        if entry.odd and not slotOdd and #reagents > 0 then entry.fixed = true end
    else
        entry.odd = "no schematic"
    end
    entry.cooldownBy = ReadCooldown(recipeId, recipeCall, spellCall)
    entry.cooldown = entry.cooldownBy ~= nil
    entry.needs = RecipeNeeds(recipeId)
    return entry
end

-- Every recipe of the open profession, learned or not, as the client itself
-- describes it: { key, count, ms, cooldownCalls = { recipe, spell },
-- recipes = { [recipeId] = BookRecipe } }. nil when the window is closed,
-- shows no registered profession of the player's own, or lists no recipe.
-- The ids are GetAllRecipeIDs (see KnownRecipeIds).
function Client:RecipeBook()
    if not self:IsOpen() then return nil end
    local key = self:GetLine()
    if not key then return nil end
    local ids = C_TradeSkillUI.GetAllRecipeIDs()
    if not ids or #ids == 0 then return nil end

    local clock = _G.debugprofilestop
    local started = clock and clock()
    local recipeCall = C_TradeSkillUI.GetRecipeCooldown
    local spellCall = _G.GetSpellBaseCooldown
    local book = { key = key, count = #ids, recipes = {},
                   cooldownCalls = { recipe = recipeCall ~= nil, spell = spellCall ~= nil } }
    for _, recipeId in ipairs(ids) do
        book.recipes[recipeId] = BookRecipe(recipeId, recipeCall, spellCall)
    end
    if started then book.ms = clock() - started end
    return book
end

-- How many recipes the open profession lists (learned or not); nil closed.
function Client:RecipeCount()
    if not self:IsOpen() then return nil end
    return #(C_TradeSkillUI.GetAllRecipeIDs() or {})
end

-- Which call tells of a cooldown of this recipe now ("recipe", "charges" or
-- "spell"); nil when none does, which is no proof that it has none.
function Client:RecipeCooldown(recipeId)
    return ReadCooldown(recipeId, C_TradeSkillUI.GetRecipeCooldown, _G.GetSpellBaseCooldown)
end

-- An item's vendor sell value in copper (11th return of C_Item.GetItemInfo),
-- bind type (14th; Enum.ItemBind), quality (3rd), item level (4th) and class
-- id (12th) once the client has its data (ItemDocumentation.lua:626-655). nil while it is not cached; the data is
-- then asked for, so a later call reads it.
function Client:ItemFacts(itemId)
    if not C_Item.IsItemDataCachedByID(itemId) then
        C_Item.RequestLoadItemDataByID(itemId)
        return nil
    end
    local _, _, quality, level, _, _, _, _, _, _, sell, class, _, bind = C_Item.GetItemInfo(itemId)
    if sell == nil then return nil end
    return { sell = sell, bind = bind, quality = quality, level = level, class = class }
end

-- The client's version and build, as "1.60.1.71037".
function Client:BuildString()
    local version, build = GetBuildInfo()
    return tostring(version) .. "." .. tostring(build)
end

-- Rows are found among the ScrollBox's live frames on every call; there is
-- no cache to drop.
function Client:InvalidateRowCache()
end

-- Row frame showing `recipe` right now, plus its difficulty ("optimal",
-- "medium", "easy", "trivial"). nil when the window is closed or the recipe
-- has no row in view (scrolled away, filtered out, or an unlearned recipe
-- while the list hides unlearned ones). The ScrollBox only holds frames for
-- the visible range (EnumerateFrames = ipairs over them,
-- Blizzard_SharedXML/Shared/Scroll/ScrollBoxListView.lua:169-171); each
-- frame's element data is a tree node whose .data carries recipeInfo
-- (Blizzard_ProfessionsTemplates/Blizzard_Professions.lua:970; read the same
-- way at Blizzard_ProfessionsTemplates/Blizzard_ProfessionsRecipeList.lua:359-360).
-- Category and divider rows have no recipeInfo.
-- Verify in game: the element-data shape on the live client.
function Client:FindRecipeRow(recipe)
    if not self:IsOpen() or not recipe then return nil end
    for _, frame in RecipeScrollBox():EnumerateFrames() do
        local node = frame:GetElementData()
        local info = node and node.data and node.data.recipeInfo
        if info and info.recipeID == recipe.id then
            return frame, DIFFICULTY[info.relativeDifficulty]
        end
    end
    return nil
end

-- True when the recipe list could show unlearned recipes but its "show
-- unlearned" filter is off (Blizzard_APIDocumentationGenerated/
-- TradeSkillUIDocumentation.lua:849-856): the arrow cannot point at an
-- unlearned next recipe, so the window's learn step says so instead.
function Client:UnlearnedHiddenByFilter()
    return not C_TradeSkillUI.GetShowUnlearned()
end

-- Open / close reports. TRADE_SKILL_SHOW always reports an open (a new or a
-- switched trade skill). The recipe page also hides without the trade skill
-- closing: the Overview tab switches the frame to its profession-book page
-- (ProfessionsBookRightTabMixin:OnClick,
-- Blizzard_ProfessionsTemplates/Blizzard_ProfessionsTemplates.lua:975-979 ->
-- SelectBookPage, Blizzard_Professions/Camelot/Blizzard_ProfessionsFrame.lua:110-112),
-- and a profession tab switches back (same templates file :983-990). The
-- page hiding reports a close, its showing again an open. A close is reported
-- once (page hide and TRADE_SKILL_CLOSE both come when the window closes).
local reportedOpen = false   -- an open was reported and no close since
local openSerial = 0         -- number of opens reported
local lastHidden = nil       -- UnlearnedHiddenByFilter() at this open's last list update

local function ReportOpen(callbacks)
    reportedOpen = true
    openSerial = openSerial + 1
    lastHidden = nil
    callbacks.onOpen()
end

local function ReportClose(callbacks)
    if not reportedOpen then return end
    reportedOpen = false
    lastHidden = nil
    callbacks.onClose()
end

-- The recipe page showed. When the whole window opens it shows in the same
-- frame as TRADE_SKILL_SHOW, before or after it; wait one frame so that event
-- reports the open alone. Shown without that event (back from the book page):
-- report it here.
local function OnRecipePageShown(callbacks)
    if reportedOpen then return end
    local serial = openSerial
    C_Timer.After(0, function()
        if openSerial == serial and not reportedOpen and Client:IsOpen() then
            ReportOpen(callbacks)
        end
    end)
end

-- Re-point the arrow after the list scrolls or its visible range changes.
-- OnScroll fires on scrolling (Blizzard_SharedXML/Shared/Scroll/ScrollBox.lua:277);
-- OnDataRangeChanged when the visible range or the data changes - rebuilt,
-- sorted, resized or replaced data invalidates the range (ScrollBox.lua:789-793;
-- ScrollBoxListView.lua:697-699, same folder). Callbacks get (owner, ...)
-- (Blizzard_SharedXMLBase/CallbackRegistry.lua:112-139, 206-213).
-- Also hooks the recipe page's show/hide for the reports above.
-- The professions UI loads on demand on the first TRADE_SKILL_SHOW
-- (Blizzard_Game/Mainline/EventImplementation.lua:475-477,
-- Blizzard_Professions/Blizzard_Professions_Bootstrap.lua:3-11), so this runs
-- from the event handlers until the frame exists, then once.
local frameHooked = false
local scrollToken = 0
local function HookFrame(callbacks)
    if frameHooked or not ProfessionsFrame then return end

    local function OnListMoved()
        -- Debounce: only the latest change's callback refreshes.
        scrollToken = scrollToken + 1
        local token = scrollToken
        C_Timer.After(0.05, function()
            if token == scrollToken then
                callbacks.onScroll()
            end
        end)
    end

    local scrollBox = RecipeScrollBox()
    scrollBox:RegisterCallback(BaseScrollBoxEvents.OnScroll, OnListMoved, Client)
    scrollBox:RegisterCallback(ScrollBoxListMixin.Event.OnDataRangeChanged, OnListMoved, Client)

    local page = ProfessionsFrame.CraftingPage
    page:HookScript("OnShow", function() OnRecipePageShown(callbacks) end)
    page:HookScript("OnHide", function() ReportClose(callbacks) end)
    frameHooked = true
end

-- The "show unlearned" filter changed during this open: re-render the
-- current path (the learn step's hint depends on it; nothing to
-- recalculate). The first list update of an open only records the value, so
-- a previous profession's path is never redrawn for the one just opened.
local function CheckUnlearnedFilter()
    local hidden = Client:UnlearnedHiddenByFilter()
    local changed = lastHidden ~= nil and hidden ~= lastHidden
    lastHidden = hidden
    if changed then
        LazyProf:UpdateDisplay()
    end
end

-- Register the profession-window events (Events.lua:1890-1902) and the list
-- callbacks. callbacks: onOpen(), onClose(), onUpdate(), onScroll().
-- A list update that arrives while the data source is still changing is
-- skipped and the next one is used, as Blizzard's own frame does
-- (Blizzard_Professions/Blizzard_ProfessionsFrame.lua:148-154).
-- Verify in game: TRADE_SKILL_LIST_UPDATE fires after a skill-up.
function Client:Start(callbacks)
    LazyProf:RegisterEvent("TRADE_SKILL_SHOW", function()
        HookFrame(callbacks)
        ReportOpen(callbacks)
    end)
    LazyProf:RegisterEvent("TRADE_SKILL_LIST_UPDATE", function()
        HookFrame(callbacks)
        if C_TradeSkillUI.IsDataSourceChanging() then return end
        callbacks.onUpdate()
        CheckUnlearnedFilter()
    end)
    LazyProf:RegisterEvent("TRADE_SKILL_DATA_SOURCE_CHANGED", function()
        HookFrame(callbacks)
        callbacks.onUpdate()
    end)
    LazyProf:RegisterEvent("TRADE_SKILL_CLOSE", function()
        ReportClose(callbacks)
    end)
end

-- Merchant ------------------------------------------------------------------
-- Events: MERCHANT_SHOW / MERCHANT_CLOSED / MERCHANT_UPDATE and, when the
-- merchant's filter changes its list, MERCHANT_FILTER_ITEM_UPDATE
-- (Events.lua:1331-1334; Blizzard's frame handles the same ones,
-- Blizzard_UIPanels_Game/Mainline/MerchantFrame.lua:8, 97).

local merchantOpen = false

-- callbacks: onShow(), onUpdate(), onClose().
function Client:StartMerchant(callbacks)
    LazyProf:RegisterEvent("MERCHANT_SHOW", function()
        merchantOpen = true
        callbacks.onShow()
    end)
    LazyProf:RegisterEvent("MERCHANT_UPDATE", function()
        if merchantOpen then callbacks.onUpdate() end
    end)
    LazyProf:RegisterEvent("MERCHANT_FILTER_ITEM_UPDATE", function()
        if merchantOpen then callbacks.onUpdate() end
    end)
    LazyProf:RegisterEvent("MERCHANT_CLOSED", function()
        if not merchantOpen then return end   -- the event can fire twice per close
        merchantOpen = false
        callbacks.onClose()
    end)
end

function Client:IsMerchantOpen()
    return merchantOpen
end

-- The merchant window, for a panel to sit beside (a global frame that always
-- exists: Blizzard_UIPanels_Game/Mainline/MerchantFrame.xml:94).
function Client:MerchantAnchorFrame()
    return MerchantFrame
end

-- What the open merchant sells, one entry per list index:
--   index, itemId, name
--   price        copper for one purchase unit (a bundle of `bundle` items)
--   bundle       items per purchase unit
--   stock        the merchant's numAvailable as reported: above zero a limited
--                supply and zero sold out (the merchant UI shows both:
--                Blizzard_ItemButton/Mainline/ItemButtonTemplate.lua:40-55,
--                MerchantFrame.lua:373); below zero is taken as unlimited
--   maxStack     most items one purchase call may ask for
--   extendedCost priced in something other than gold alone
--   purchasable
-- The item table is C_MerchantFrame.GetItemInfo's (fields:
-- Blizzard_APIDocumentationGenerated/MerchantFrameDocumentation.lua:126-141);
-- it may return nothing. Blizzard reads the same calls at MerchantFrame.lua:
-- 253-300 (list), :359 (item id), :714 (max stack).
-- Verify in game: numAvailable of an unlimited item (/lp diag merchant).
function Client:MerchantItems()
    local items = {}
    for index = 1, GetMerchantNumItems() do
        local info = C_MerchantFrame.GetItemInfo(index)
        local itemId = GetMerchantItemID(index)
        if info and itemId then
            local bundle = (info.stackCount and info.stackCount > 0) and info.stackCount or 1
            items[#items + 1] = {
                index = index,
                itemId = itemId,
                name = info.name,
                price = info.price or 0,
                bundle = bundle,
                stock = info.numAvailable,
                maxStack = GetMerchantItemMaxStack(index) or bundle,
                extendedCost = (info.hasExtendedCost or info.currencyID ~= nil) and true or false,
                purchasable = info.isPurchasable and true or false,
            }
        end
    end
    return items
end

-- Buy `quantity` items of a list index: the count is in items, a multiple of
-- the bundle, at most the item's max stack - as Blizzard's own split-stack
-- purchase calls it (MerchantFrame.lua:656-666, 713-737).
-- Verify in game: whether purchases made outside a click are accepted
-- (/lp diag merchant; the purchase queue copes either way).
function Client:BuyFromMerchant(index, quantity)
    BuyMerchantItem(index, quantity)
end

-- Free general-purpose bag slots (backpack and the four bags; a bag that
-- only takes certain items reports a non-zero family and is left out).
-- C_Container.GetContainerNumFreeSlots returns numFreeSlots, bagFamily
-- (Blizzard_APIDocumentationGenerated/ContainerDocumentation.lua:297-309).
function Client:FreeBagSlots()
    local free = 0
    for bag = 0, 4 do
        local slots, family = C_Container.GetContainerNumFreeSlots(bag)
        if slots and (family == nil or family == 0) then
            free = free + slots
        end
    end
    return free
end

-- The character's money in copper.
function Client:Money()
    return GetMoney()
end

-- /lp diag merchant: the raw merchant values and what MerchantItems makes of
-- them. Read-only.
function Client:RunMerchantDiagnostic(lines)
    local function add(text) lines[#lines + 1] = text end
    local function section(name, fn)
        local ok, err = pcall(fn)
        if not ok then add("SECTION ERROR: " .. name .. ": " .. tostring(err)) end
    end
    section("state", function()
        add("merchant: open=" .. tostring(merchantOpen) .. " frameShown="
            .. tostring(MerchantFrame ~= nil and MerchantFrame:IsShown())
            .. " numItems=" .. tostring(GetMerchantNumItems())
            .. " money=" .. tostring(GetMoney()) .. " freeSlots=" .. tostring(self:FreeBagSlots()))
    end)
    section("raw", function()
        for index = 1, math.min(GetMerchantNumItems() or 0, 12) do
            local info = C_MerchantFrame.GetItemInfo(index)
            if info then
                add("raw[" .. tostring(index) .. "] id=" .. tostring(GetMerchantItemID(index))
                    .. " name=" .. tostring(info.name) .. " price=" .. tostring(info.price)
                    .. " stackCount=" .. tostring(info.stackCount) .. " numAvailable=" .. tostring(info.numAvailable)
                    .. " isPurchasable=" .. tostring(info.isPurchasable) .. " hasExtendedCost=" .. tostring(info.hasExtendedCost)
                    .. " currencyID=" .. tostring(info.currencyID) .. " maxStack=" .. tostring(GetMerchantItemMaxStack(index)))
            else
                add("raw[" .. tostring(index) .. "] no info")
            end
        end
    end)
    section("items", function()
        local items = self:MerchantItems()
        add("adapter items=" .. tostring(#items))
        for i = 1, math.min(#items, 12) do
            local item = items[i]
            add("item[" .. tostring(item.index) .. "] id=" .. tostring(item.itemId) .. " price=" .. tostring(item.price)
                .. " bundle=" .. tostring(item.bundle) .. " stock=" .. tostring(item.stock)
                .. " maxStack=" .. tostring(item.maxStack) .. " extendedCost=" .. tostring(item.extendedCost)
                .. " purchasable=" .. tostring(item.purchasable))
        end
    end)
end

-- Trainer ---------------------------------------------------------------------
-- Events: TRAINER_SHOW / TRAINER_UPDATE / TRAINER_CLOSED (Events.lua:1906-1910).
-- The trainer UI itself loads on demand; only the calls below are used, never
-- its frames. Nothing here trains anything.

local trainerOpen = false

-- callbacks: onShow(), onUpdate(), onClose().
function Client:StartTrainer(callbacks)
    LazyProf:RegisterEvent("TRAINER_SHOW", function()
        trainerOpen = true
        callbacks.onShow()
    end)
    LazyProf:RegisterEvent("TRAINER_UPDATE", function()
        if trainerOpen then callbacks.onUpdate() end
    end)
    LazyProf:RegisterEvent("TRAINER_CLOSED", function()
        if not trainerOpen then return end
        trainerOpen = false
        callbacks.onClose()
    end)
end

-- A value the client marks as secret must not be read or stored (unit names
-- can be, in some situations).
local function Readable(value)
    if value == nil then return nil end
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

-- The open trainer, when it is a profession trainer: who and where.
--   name      the trainer's name (the window's title is UnitName("npc"):
--             Blizzard_TrainerUI/Mainline/Blizzard_TrainerUI.lua:440-449);
--             nil when the client keeps it secret
--   npcId     from the trainer's GUID (nil when unreadable)
--   zone, subZone, mapId
--   x, y      where the player stands, 0-1 on that map (nil where the client
--             gives no position, e.g. indoors on some maps)
--   faction   the player's
-- nil when no trainer is open or it is not a profession trainer
-- (IsTradeskillTrainer, used the same way at Blizzard_TrainerUI.lua:871).
function Client:TrainerInfo()
    if not trainerOpen or not IsTradeskillTrainer() then return nil end
    local info = { faction = UnitFactionGroup("player") }
    info.name = Readable(UnitName("npc"))
    local guid = Readable(UnitGUID("npc"))
    if type(guid) == "string" then
        -- Creature-0-<server>-<instance>-<zone>-<npc id>-<spawn>
        info.npcId = tonumber((select(6, strsplit("-", guid))))
    end
    info.zone = Readable(GetRealZoneText())
    info.subZone = Readable(GetSubZoneText())
    local mapId = C_Map.GetBestMapForUnit("player")
    info.mapId = mapId
    if mapId then
        local position = C_Map.GetPlayerMapPosition(mapId, "player")
        if position then
            local x, y = position:GetXY()
            if Readable(x) and Readable(y) then
                info.x, info.y = x, y
            end
        end
    end
    return info
end

-- What the open trainer lists (as its window's filters show it):
--   index, name, state ("available" | "unavailable" | "used"), cost (copper),
--   reqLevel
-- GetTrainerServiceInfo returns name, type, texture, reqLevel, subText,
-- category on this client and GetTrainerServiceCost returns moneyCost,
-- isProfession (Blizzard_TrainerUI.lua:469, 618, 692).
function Client:TrainerServices()
    local services = {}
    if not trainerOpen then return services end
    for index = 1, GetNumTrainerServices() or 0 do
        local name, state, _, reqLevel = GetTrainerServiceInfo(index)
        if Readable(name) and state ~= "header" then
            services[#services + 1] = {
                index = index,
                name = name,
                state = state,
                cost = (GetTrainerServiceCost(index)),
                reqLevel = reqLevel,
            }
        end
    end
    return services
end

-- /lp diag trainer: the raw trainer values and what the adapter makes of
-- them. Read-only.
function Client:RunTrainerDiagnostic(lines)
    local function add(text) lines[#lines + 1] = text end
    local function section(name, fn)
        local ok, err = pcall(fn)
        if not ok then add("SECTION ERROR: " .. name .. ": " .. tostring(err)) end
    end
    section("state", function()
        add("trainer: open=" .. tostring(trainerOpen) .. " IsTradeskillTrainer=" .. tostring(IsTradeskillTrainer())
            .. " services=" .. tostring(GetNumTrainerServices()))
        local name = UnitName("npc")
        local secret = issecretvalue ~= nil and name ~= nil and issecretvalue(name) or false
        add("npc: nameSecret=" .. tostring(secret) .. " name=" .. (secret and "(secret)" or tostring(name)))
        local rank, maxRank, modifier = GetTrainerTradeskillRankValues()
        add("trainer rank values: rank=" .. tostring(rank) .. " maxRank=" .. tostring(maxRank)
            .. " modifier=" .. tostring(modifier))
    end)
    section("raw", function()
        for index = 1, math.min(GetNumTrainerServices() or 0, 10) do
            local name, state, _, reqLevel, subText, category = GetTrainerServiceInfo(index)
            local cost, isProfession = GetTrainerServiceCost(index)
            local skill, rank, hasReq = GetTrainerServiceSkillReq(index)
            add("raw[" .. tostring(index) .. "] name=" .. tostring(name) .. " type=" .. tostring(state)
                .. " reqLevel=" .. tostring(reqLevel) .. " subText=" .. tostring(subText) .. " category=" .. tostring(category)
                .. " cost=" .. tostring(cost) .. " isProfession=" .. tostring(isProfession)
                .. " skillReq=" .. tostring(skill) .. "/" .. tostring(rank) .. "/" .. tostring(hasReq)
                .. " skillLine=" .. tostring(GetTrainerServiceSkillLine(index)))
        end
    end)
    section("adapter", function()
        local info = self:TrainerInfo()
        if not info then
            add("adapter info: none (no profession trainer open)")
        else
            add("adapter info: name=" .. tostring(info.name) .. " npcId=" .. tostring(info.npcId)
                .. " zone=" .. tostring(info.zone) .. " subZone=" .. tostring(info.subZone)
                .. " mapId=" .. tostring(info.mapId) .. " x=" .. tostring(info.x) .. " y=" .. tostring(info.y)
                .. " faction=" .. tostring(info.faction))
        end
        add("adapter services=" .. tostring(#self:TrainerServices()))
    end)
end

-- Stock: the bags, the game's Self-Found flag, the clock --------------------------
-- Paths below are under Blizzard_APIDocumentationGenerated/ unless they name
-- another folder. The bank, mail, alts and guild bank are read from the
-- Syndicator addon (Modules/Inventory/Scanner.lua), never here.

-- What the character carries: { [itemId] = count }.
-- Carried bags are Enum.BagIndex.Backpack (0) to ReagentBag (5): four bag
-- slots and the reagent-bag slot (BagIndexConstantsDocumentation.lua:18-52;
-- the client's counts are in the dump, LuaEnum.lua:9729-9735). Blizzard's
-- own bag searches run over the same range
-- (Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua:400-427 with
-- Blizzard_FrameXMLBase/Constants.lua:165-170). The keyring (-1) is not stock.
-- C_Container.GetContainerNumSlots(containerIndex) returns a number
-- (ContainerDocumentation.lua:313-326); GetContainerItemInfo(containerIndex,
-- slotIndex) returns a table with itemID and stackCount, or nothing for an
-- empty slot (ContainerDocumentation.lua:192-207, 766-783).
function Client:BagContents()
    local items = {}
    for bag = Enum.BagIndex.Backpack, Enum.BagIndex.ReagentBag do
        local slots = C_Container.GetContainerNumSlots(bag)
        for slot = 1, slots do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID and info.stackCount then
                items[info.itemID] = (items[info.itemID] or 0) + info.stackCount
            end
        end
    end
    return items
end

-- Whether the game itself marks the character Self-Found: such a character
-- cannot be sent anything, so no stock of other characters counts for it.
-- C_PlayerInfo.IsSelfFoundActive() returns a boolean
-- (PlayerInfoDocumentation.lua:322-329; in the client's function list, dump,
-- GlobalAPI.lua:3359). It is asked at every call: whether the flag can change
-- during a session is not known. Anything but true is false.
-- Verify in game: the gameSelfFound value of /lp diag stock on a character
-- that is Self-Found and on one that is not.
function Client:IsSelfFoundCharacter()
    return C_PlayerInfo.IsSelfFoundActive() == true
end

-- Server time in seconds (SystemTimeDocumentation.lua:30-36): the same on
-- every character and computer, which the computer's own clock is not.
function Client:Now()
    return GetServerTime()
end

-- Spells and item tooltips: which profession specialization the character
-- knows, and what a teaching item's tooltip says it requires (P121).

-- Whether the character knows the spell (e.g. 10656 Dragonscale
-- Leatherworking). C_SpellBook.IsSpellKnown is in the running client's globals
-- (Ketho GlobalAPI.lua:4045); the global IsSpellKnown / IsPlayerSpell exist
-- only in the deprecated spell-book file. It answers for a profession
-- specialization passive: checked in game 2026-11-27 on a Dragonscale
-- leatherworker (10656 true, 10660 and 10658 false). Anything but true is
-- false.
function Client:KnowsSpell(spellId)
    return C_SpellBook.IsSpellKnown(spellId) == true
end

-- Whether the game's colour-blind mode is on (C_CVar.GetCVarBool, as
-- Blizzard's own UI asks for its flags; the "colorblindMode" name is read with
-- GetCVar in Blizzard_WowTokenUI.lua:340). False where the call is missing.
-- Asked at every call. The call answers a boolean that may be nil
-- (Blizzard_APIDocumentationGenerated/CVarDocumentation.lua, GetCVarBool);
-- any true value counts.
function Client:ColorblindMode()
    if not (C_CVar and C_CVar.GetCVarBool) then return false end
    return C_CVar.GetCVarBool("colorblindMode") and true or false
end

-- The auction house a price belongs to, as "<region>-<ruleset> <faction>",
-- e.g. "eu-pvp Alliance": region from GetCurrentRegionName()
-- (ExpansionDocumentation.lua), ruleset from C_GameRules.IsGameRuleActive
-- (GameRulesDocumentation.lua) with Enum.GameRule.HardcoreRuleset /
-- PvPRuleset / RPRuleset (KBIR LuaEnum.lua), faction from UnitFactionGroup of
-- the player, or of the auction house's npc when atAuctionHouse is true (nil
-- or "Neutral" -> "Neutral"). The ruleset is "rp", "pvp" or "rppvp" ("normal"
-- when neither), with "hc-" before it under hardcore rules: no two rulesets
-- share a key. A build missing any of the three enum names gives nil.
-- Never the realm name (Forever shards). Every call under pcall; any failure,
-- no region or no Enum.GameRule -> nil. Not tried in game.
function Client:AuctionHouseKey(atAuctionHouse)
    local ok, key = pcall(function()
        local region = GetCurrentRegionName and GetCurrentRegionName()
        if type(region) ~= "string" or region == "" then return nil end
        local rules = Enum and Enum.GameRule
        if not (rules and C_GameRules and C_GameRules.IsGameRuleActive) then return nil end
        local hardcore, rp, pvp = rules.HardcoreRuleset, rules.RPRuleset, rules.PvPRuleset
        if hardcore == nil or rp == nil or pvp == nil then return nil end
        local on = C_GameRules.IsGameRuleActive
        local ruleset = (on(rp) and "rp" or "") .. (on(pvp) and "pvp" or "")
        if ruleset == "" then ruleset = "normal" end
        if on(hardcore) then ruleset = "hc-" .. ruleset end
        local faction = UnitFactionGroup(atAuctionHouse and "npc" or "player") or "Neutral"
        return region:lower() .. "-" .. ruleset .. " " .. faction
    end)
    if ok then return key end
    return nil
end

-- The left text of each line of an item's tooltip, in order (empty lines
-- left out), for /lp diag spec. The tooltip data is C_TooltipInfo.GetItemByID
-- (GlobalAPI.lua:4212), whose `lines[i].leftText` Blizzard reads the same way
-- (Blizzard_SharedXMLGame/Tooltip/TooltipUtil.lua:44-58,
-- Blizzard_PerksProgram/Blizzard_PerksProgramElements.lua:911-923). An item
-- the client has no data for yet is asked for (C_Item.RequestLoadItemDataByID)
-- and reported as nil, "not loaded": asking again after it arrives reads it.
-- The third return then says whether the client knows such an item at all
-- (C_Item.DoesItemExistByID, ItemDocumentation.lua:146-158): an item that
-- never loads because the client has none is itself the answer.
-- No tooltip data: nil, "no tooltip".
function Client:ItemTooltipText(itemId)
    if not C_Item.IsItemDataCachedByID(itemId) then
        C_Item.RequestLoadItemDataByID(itemId)
        return nil, "not loaded", C_Item.DoesItemExistByID(itemId) == true
    end
    local data = C_TooltipInfo.GetItemByID(itemId)
    if not (data and data.lines) then
        return nil, "no tooltip"
    end
    local out = {}
    for _, line in ipairs(data.lines) do
        if type(line.leftText) == "string" and line.leftText ~= "" then
            out[#out + 1] = line.leftText
        end
    end
    return out
end

-- /lp diag stock: the raw bag values and what the adapter makes of them.
-- Read-only.
function Client:RunStockDiagnostic(lines)
    local function add(text) lines[#lines + 1] = text end
    local ok, err = pcall(function()
        local total = 0
        for bag = Enum.BagIndex.Backpack, Enum.BagIndex.ReagentBag do
            local slots = C_Container.GetContainerNumSlots(bag)
            local used = 0
            for slot = 1, slots do
                if C_Container.GetContainerItemInfo(bag, slot) then used = used + 1 end
            end
            add("bag[" .. tostring(bag) .. "] slots=" .. tostring(slots) .. " used=" .. tostring(used))
        end
        for _ in pairs(self:BagContents()) do total = total + 1 end
        add("adapter bags: items=" .. tostring(total))
    end)
    if not ok then add("SECTION ERROR: bags: " .. tostring(err)) end
end

-- /lp diag forever: a read-only dump of the client facts and of what this
-- adapter makes of them (documented in docs/development/TROUBLESHOOTING.md).
-- Each section runs under pcall so one failure prints "SECTION ERROR" and the
-- rest still prints. Numbers go through tostring (Forever's %d is 32-bit).
local function SortedSample(set, limit)
    local ids = {}
    for id in pairs(set) do ids[#ids + 1] = id end
    table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for i = 1, math.min(limit, #ids) do out[i] = tostring(ids[i]) end
    return #ids, table.concat(out, ",")
end

local function SortedKeys(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    return table.concat(keys, ",")
end

-- The difficulty name the client would show for a recipe at this skill, from
-- CraftLib's thresholds (same bands as Utils.GetSkillColor; below yellow is
-- orange).
local function ExpectedDifficulty(skill, range)
    if skill < range.yellow then return "optimal" end
    if skill < range.green then return "medium" end
    if skill < range.gray then return "easy" end
    return "trivial"
end

-- "itemId x count" pairs, sorted, for comparing two reagent lists.
local function ReagentKey(pairsList)
    table.sort(pairsList)
    return table.concat(pairsList, ",")
end

-- Item reagents of a client recipe schematic, read the way the recipe book
-- reads them (ReagentSlots). Slots without an item (currency) are left out.
local function ClientReagents(schematic)
    local list = {}
    for _, r in ipairs((ReagentSlots(schematic))) do
        list[#list + 1] = tostring(r.itemId) .. "x" .. tostring(r.count)
    end
    return ReagentKey(list)
end

local function LibReagents(recipe)
    local list = {}
    for _, r in ipairs(recipe.reagents or {}) do
        if r.itemId then list[#list + 1] = tostring(r.itemId) .. "x" .. tostring(r.count) end
    end
    return ReagentKey(list)
end

-- /lp diag forever "check" lines: CraftLib's data for the open profession
-- against what the client itself says about each recipe both know:
--   difficulty  the client's difficulty at the current skill (learned recipes)
--               vs CraftLib's thresholds; a learned recipe below CraftLib's
--               orange level means that orange level is too high
--   gray        the client's maxTrivialLevel (TradeSkillRecipeInfo) vs gray
--   reagents    the schematic's basic reagents vs CraftLib's reagents
--   product     the schematic's output item vs CraftLib's itemId
-- Each line counts agreements and differences and samples the differences.
local function CheckAgainstCraftLib(profKey, prof, add)
    local byId = {}
    for _, r in ipairs(prof.recipes or {}) do byId[r.id] = r end
    local line = ProfessionInfo() or {}
    local modifier = line.skillModifier or 0
    local skill = (line.skillLevel or 0) + modifier

    local function tally() return { agree = 0, differ = {}, nDiffer = 0 } end
    local difficulty, gray, reagents, product = tally(), tally(), tally(), tally()
    local function count(t, same, sample)
        if same then t.agree = t.agree + 1 else t.nDiffer = t.nDiffer + 1; t.differ[sample] = true end
    end
    local compared, noClientGray, schematicErrors = 0, 0, 0

    for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
        local recipe = byId[id]
        local info = recipe and C_TradeSkillUI.GetRecipeInfo(id)
        if info then
            compared = compared + 1
            local range = recipe.skillRange
            local clientDifficulty = DIFFICULTY[info.relativeDifficulty]
            if range and info.learned and clientDifficulty then
                local mine = skill < range.orange and "belowOrange" or ExpectedDifficulty(skill, range)
                count(difficulty, mine == clientDifficulty, tostring(id) .. ":" .. clientDifficulty .. "/" .. mine)
            end
            if range then
                if info.maxTrivialLevel and info.maxTrivialLevel > 0 then
                    count(gray, info.maxTrivialLevel == range.gray,
                        tostring(id) .. ":" .. tostring(info.maxTrivialLevel) .. "/" .. tostring(range.gray))
                else
                    noClientGray = noClientGray + 1
                end
            end
            local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, id, false)
            if ok and schematic then
                count(reagents, ClientReagents(schematic) == LibReagents(recipe), tostring(id))
                if recipe.itemId and schematic.outputItemID and schematic.outputItemID > 0 then
                    count(product, schematic.outputItemID == recipe.itemId,
                        tostring(id) .. ":" .. tostring(schematic.outputItemID) .. "/" .. tostring(recipe.itemId))
                end
            else
                schematicErrors = schematicErrors + 1
            end
        end
    end

    local function sample(t) return select(2, SortedSample(t.differ, 10)) end
    add("check: " .. tostring(profKey) .. ", " .. tostring(compared)
        .. " recipes in both the client and CraftLib")
    add("check difficulty at skill " .. tostring(skill) .. " (+" .. tostring(modifier) .. "): agree="
        .. tostring(difficulty.agree) .. " differ=" .. tostring(difficulty.nDiffer)
        .. " sample(id:client/craftlib)=[" .. sample(difficulty) .. "]")
    add("check gray (client maxTrivialLevel): agree=" .. tostring(gray.agree) .. " differ="
        .. tostring(gray.nDiffer) .. " noClientValue=" .. tostring(noClientGray)
        .. " sample(id:client/craftlib)=[" .. sample(gray) .. "]")
    add("check reagents: agree=" .. tostring(reagents.agree) .. " differ=" .. tostring(reagents.nDiffer)
        .. " errors=" .. tostring(schematicErrors) .. " sample(id)=[" .. sample(reagents) .. "]")
    add("check product: agree=" .. tostring(product.agree) .. " differ=" .. tostring(product.nDiffer)
        .. " sample(id:client/craftlib)=[" .. sample(product) .. "]")
end

function Client:RunDiagnostic(lines)
    local function add(text) lines[#lines + 1] = text end
    local function section(name, fn)
        local ok, err = pcall(fn)
        if not ok then add("SECTION ERROR: " .. name .. ": " .. tostring(err)) end
    end

    section("build", function()
        local version, build, _, interface = GetBuildInfo()
        add("diag forever: build=" .. tostring(version) .. " (" .. tostring(build) .. ") interface="
            .. tostring(interface) .. " WOW_PROJECT_ID=" .. tostring(WOW_PROJECT_ID)
            .. " WOW_PROJECT_CAMELOT=" .. tostring(WOW_PROJECT_CAMELOT)
            .. " family=" .. tostring(LazyProf.ClientFamily))
    end)

    if not self:IsOpen() then
        add("NOTE: the profession window is closed - open a profession for the profession, recipes and check lines.")
    end

    section("craftlib", function()
        local cl = _G.CraftLib
        if not cl then add("craftlib: absent"); return end
        add("craftlib: version=" .. tostring(C_AddOns.GetAddOnMetadata("CraftLib", "Version")) .. " profile="
            .. tostring(cl.GetActiveProfile and cl:GetActiveProfile())
            .. " ready=" .. tostring(cl.IsReady and cl:IsReady()))
        local count, recipeTotal, parts = 0, 0, {}
        for key, data in pairs(cl:GetProfessions() or {}) do
            count = count + 1
            local n = data.recipes and #data.recipes or 0
            recipeTotal = recipeTotal + n
            parts[#parts + 1] = tostring(key) .. "=" .. tostring(n)
        end
        table.sort(parts)
        add("craftlib: professions=" .. tostring(count) .. " recipes=" .. tostring(recipeTotal)
            .. " [" .. table.concat(parts, " ") .. "]")
    end)

    section("window", function()
        add("window: IsOpen=" .. tostring(self:IsOpen())
            .. " ProfessionsFrame=" .. tostring(ProfessionsFrame ~= nil)
            .. " CraftingPageShown=" .. tostring(ProfessionsFrame ~= nil
                and ProfessionsFrame.CraftingPage ~= nil and ProfessionsFrame.CraftingPage:IsShown()))
        add("local crafting: linked=" .. tostring((C_TradeSkillUI.IsTradeSkillLinked()))
            .. " guild=" .. tostring(C_TradeSkillUI.IsTradeSkillGuild())
            .. " guildMember=" .. tostring(C_TradeSkillUI.IsTradeSkillGuildMember())
            .. " npc=" .. tostring(C_TradeSkillUI.IsNPCCrafting())
            .. " showsOwnList=" .. tostring(ShowsOwnList()))
    end)

    local profKey
    section("profession", function()
        local child = C_TradeSkillUI.GetChildProfessionInfo() or {}
        local base = C_TradeSkillUI.GetBaseProfessionInfo() or {}
        add("child: professionID=" .. tostring(child.professionID) .. " parentProfessionID="
            .. tostring(child.parentProfessionID) .. " skillLevel=" .. tostring(child.skillLevel)
            .. " maxSkillLevel=" .. tostring(child.maxSkillLevel)
            .. " skillModifier=" .. tostring(child.skillModifier))
        add("base: professionID=" .. tostring(base.professionID) .. " parentProfessionID="
            .. tostring(base.parentProfessionID) .. " skillLevel=" .. tostring(base.skillLevel)
            .. " maxSkillLevel=" .. tostring(base.maxSkillLevel)
            .. " skillModifier=" .. tostring(base.skillModifier))
        local key, skill, max = self:GetLine()
        profKey = key
        add("adapter GetLine: key=" .. tostring(key) .. " skill=" .. tostring(skill) .. "/" .. tostring(max))
        local registry = LazyProf.Professions and LazyProf.Professions.registry
        local prof = key and registry and registry[key]
        if prof then
            local ms = {}
            for i, m in ipairs(prof.milestones or {}) do ms[i] = tostring(m) end
            add("craftlib milestones: " .. table.concat(ms, ",") .. " (last = cap "
                .. tostring((prof.milestones or {})[#(prof.milestones or {})]) .. ")")
        else
            add("craftlib milestones: no registered profession for this line")
        end
    end)

    section("recipes", function()
        local ids = C_TradeSkillUI.GetAllRecipeIDs()
        if not ids then add("recipes: GetAllRecipeIDs returned nil"); return end
        local inClient, learned, matched = {}, 0, 0
        local registry = LazyProf.Professions and LazyProf.Professions.registry
        local prof = profKey and registry and registry[profKey]
        local inLib = {}
        if prof then
            for _, r in ipairs(prof.recipes) do inLib[r.id] = true end
        end
        for _, id in ipairs(ids) do
            inClient[id] = true
            local info = C_TradeSkillUI.GetRecipeInfo(id)
            if info and info.learned then learned = learned + 1 end
            if inLib[id] then matched = matched + 1 end
        end
        local missingLib, missingClient = {}, {}
        for id in pairs(inClient) do if not inLib[id] then missingLib[id] = true end end
        for id in pairs(inLib) do if not inClient[id] then missingClient[id] = true end end
        if not prof then
            add("recipes=" .. tostring(#ids) .. " learned=" .. tostring(learned)
                .. " (no open profession to compare with CraftLib)")
            return
        end
        add("recipes=" .. tostring(#ids) .. " learned=" .. tostring(learned)
            .. " craftlibMatched=" .. tostring(matched) .. " craftlibRecipes=" .. tostring(#prof.recipes))
        local n, sample = SortedSample(missingLib, 10)
        add("notInCraftLib=" .. tostring(n) .. " sample=[" .. sample .. "]")
        n, sample = SortedSample(missingClient, 10)
        add("notInClient=" .. tostring(n) .. " sample=[" .. sample .. "]")
    end)

    section("check", function()
        local registry = LazyProf.Professions and LazyProf.Professions.registry
        local prof = profKey and registry and registry[profKey]
        if not self:IsOpen() then return end   -- the NOTE line above says why
        if not prof then
            add("check: skipped - no profession of yours with recipe data is shown (another player's, guild or NPC list, or no data)")
            return
        end
        CheckAgainstCraftLib(profKey, prof, add)
    end)

    section("filters", function()
        add("filters: GetShowLearned=" .. tostring(C_TradeSkillUI.GetShowLearned())
            .. " GetShowUnlearned=" .. tostring(C_TradeSkillUI.GetShowUnlearned())
            .. " UnlearnedHiddenByFilter=" .. tostring(self:UnlearnedHiddenByFilter()))
    end)

    section("scrollbox", function()
        local box = ProfessionsFrame and ProfessionsFrame.CraftingPage
            and ProfessionsFrame.CraftingPage.RecipeList and ProfessionsFrame.CraftingPage.RecipeList.ScrollBox
        if not box then add("scrollbox: absent"); return end
        local count, firstKeys = 0, nil
        for _, frame in box:EnumerateFrames() do
            count = count + 1
            if not firstKeys then
                local node = frame:GetElementData()
                firstKeys = node and node.data and SortedKeys(node.data) or "no data"
            end
        end
        add("scrollbox: present visibleFrames=" .. tostring(count)
            .. " firstFrameDataKeys=" .. tostring(firstKeys))
    end)

    section("path", function()
        local path = LazyProf.Pathfinder and LazyProf.Pathfinder.currentPath
        if not path then add("path: none"); return end
        add("path: steps=" .. tostring(#(path.steps or {})) .. " complete=" .. tostring(path.complete)
            .. " gaps=" .. tostring(#(path.gaps or {})))
    end)
end
