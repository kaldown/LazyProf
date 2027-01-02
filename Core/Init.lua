-- Core/Init.lua
local ADDON_NAME, LazyProf = ...

LazyProf = LibStub("AceAddon-3.0"):NewAddon(
    LazyProf,
    ADDON_NAME,
    "AceConsole-3.0",
    "AceEvent-3.0",
    "AceHook-3.0"
)

_G.LazyProf = LazyProf

function LazyProf:OnInitialize()
    -- Skip initialization if CraftLib dependency is missing
    if self.dependencyCheckFailed then
        return
    end

    self.db = LibStub("AceDB-3.0"):New("LazyProfDB", self.defaults, true)
    -- Settings an older version saved under names that no longer exist
    if self.MigrateSettings then
        self.MigrateSettings(self.db.sv)
    end
    self:RegisterChatCommand("lazyprof", "SlashCommand")
    self:RegisterChatCommand("lp", "SlashCommand")
    if self.SetupConfig then
        self:SetupConfig()
    end
    local version = (C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata)(ADDON_NAME, "Version") or "?"
    self:Print("v" .. version .. " loaded. Type /lp for options.")
end

function LazyProf:OnEnable()
    -- Skip enabling if CraftLib dependency is missing
    if self.dependencyCheckFailed then
        return
    end

    -- The saved history first: what is recorded from here on goes into it
    if self.History then
        self.History:Open()
    end

    -- Initialize professions from CraftLib (must happen after all addons loaded)
    if self.Professions then
        self.Professions:Initialize()
    end

    -- Initialize modules
    if self.PriceManager then
        self.PriceManager:Initialize()
    end
    if self.ArrowManager then
        self.ArrowManager:Initialize()
    end
    if self.GuideWindow then
        self.GuideWindow:Initialize()
    end
    -- (Before recipe details, which may anchor to it: the panel shell places
    -- panels in the order they are attached.)
    if self.OtherRecipes then
        self.OtherRecipes:Initialize()
    end
    if self.RecipeDetails then
        self.RecipeDetails:Initialize()
    end
    if self.MerchantPanel then
        self.MerchantPanel:Initialize()
    end
    if self.TrainerMemory then
        self.TrainerMemory:Initialize()
    end
    if self.ProfessionBrowser then
        self.ProfessionBrowser:Initialize()
    end
    if self.MinimapButton then
        self.MinimapButton:Initialize()
    end
    -- Profession-window events and hooks belong to the client adapter (the
    -- event names differ between client families).
    self.Client:Start({
        onOpen = function() LazyProf:OnTradeSkillShow() end,
        onClose = function() LazyProf:OnTradeSkillClose() end,
        onUpdate = function() LazyProf:OnTradeSkillUpdate() end,
        onScroll = function()
            if LazyProf.ArrowManager then
                LazyProf.ArrowManager:RefreshPosition()
            end
        end,
    })

    -- Register events
    self:RegisterEvent("BAG_UPDATE", "OnBagUpdate")
    self:RegisterEvent("GET_ITEM_INFO_RECEIVED", "OnItemInfoReceived")
    self:RegisterEvent("AUCTION_HOUSE_SHOW", "OnAuctionHouseShown")
    self:RegisterEvent("AUCTION_HOUSE_CLOSED", "OnAuctionHouseClosed")
    self:WatchAuctionPrices()

    -- Counts finished crafts in the shopping order and keeps the history. Last and
    -- guarded: nothing above may depend on what it listens to.
    if self.Recorder then
        local ok, err = pcall(self.Recorder.Start, self.Recorder)
        if not ok then self:Debug("professions", "history: the recorder did not start: " .. tostring(err)) end
        ok, err = pcall(self.StartItemTooltip, self)
        if not ok then self:Debug("professions", "history: no lines in tooltips: " .. tostring(err)) end
    end
end

-- What an item was crafted for, in its tooltip (HistoryReport.Tooltip). Asked at every
-- hover, so it looks at the costs of that one item and never at the records.
function LazyProf:StartItemTooltip()
    local function nameOf(itemId) return (self.Client:GetItemInfo(itemId)) end
    local failed = false
    local missing = self.Client:StartItemTooltip(function(itemId)
        local ok, lines = pcall(function()
            local facts = self.HistoryCosts.Of(self.History:Costs(), itemId)
            if not facts then return nil end
            local rows = self.HistoryReport.Tooltip(facts, nameOf, self.ProfitItems.Bound(self.Client:ItemFacts(itemId)))
            local Coins = self.Widgets and self.Widgets.Coins
            for _, row in ipairs(rows) do
                if Coins and row.right then row.right = Coins(row.right) end
            end
            return rows
        end)
        if ok then return lines end
        -- (Once: the notes hold 40 lines, and it would fail at every hover.)
        if not failed then self.Recorder:Note("the tooltip of item " .. itemId .. " failed: " .. tostring(lines)) end
        failed = true
    end)
    for _, name in ipairs(missing or {}) do
        self.Recorder:Note("this client does not know " .. name .. ": no lines in item tooltips")
    end
end

-- The Profit tab beside the open auction house follows a scan or a search
-- there: the auction addon says when its prices changed. Only the profit
-- judgement listens; the leveling side takes new prices when the house
-- closes. WoW Forever only, where the tab is.
function LazyProf:WatchAuctionPrices()
    local provider = self.PriceProviders and self.PriceProviders.auctionator
    if self.ClientFamily ~= "forever" or not (provider and provider.Watch) then return end
    provider:Watch(function()
        -- The time first: the redraw that follows shows it.
        local prices = LazyProf.ProfitPrices
        if prices and prices.NoteScan then prices:NoteScan() end
        LazyProf:ProfitInputChanged("new auction prices")
    end)
end

-- At an auction house: note whose house it is (the auctioneer's faction, not
-- the player's), so the profit view reads the player's own prices of that
-- house. Nothing is planned here.
function LazyProf:OnAuctionHouseShown()
    if not (self.Client and self.Client.AuctionHouseKey and self.CharStore) then return end
    local house = self.Client:AuctionHouseKey(true)
    if not house then
        -- Keep the house known before rather than forget it.
        self:Debug("pricing", "auction house shown, but its key is not known; own prices stay with the house noted before")
        return
    end
    self.CharStore:Get().profitHouse = house
    -- The own prices shown may be another house's: judged again, and a Profit
    -- tab on screen drawn again.
    self:ProfitInputChanged("auction house shown")
end

-- Leaving the auction house: a scan may just have run there, so fresh
-- auction prices now win and the cached prices (5-minute cache) are expired
-- for the next calculation. The event can fire twice per close; the
-- recalculation debounce coalesces that. Planning is not recalculated here
-- (that would reset its view while shopping); it uses the new prices the
-- next time a profession is loaded into it.
-- The profit judgement reads the same auction data: it is dropped, and the
-- Profit tab, when it shows, is drawn again (ProfitInputChanged; one redraw
-- for the two events of a close, none of its own when the recalculation
-- above comes, which draws the window itself).
function LazyProf:OnAuctionHouseClosed()
    if self.PriceManager then
        self.PriceManager:OnAuctionHouseVisited()
    end
    self:ProfitInputChanged("auction house closed")
    if self.Client and self.Client:IsOpen() then
        self:ScheduleRecalculation("auction house closed")
    end
end

-- When a crafted item whose sale value was waiting for its data arrives,
-- recalculate; a failed load counts too, because the "still loading" note has
-- to go.
-- A crafted item the Crafts tab shows a question mark for (its icon) only
-- needs the window redrawn (ScheduleIconRedraw).
-- The profit judgement: dropped only for an item it waited for whose data came
-- (LazyProf:ProfitItemInfo); never a recalculation for it.
function LazyProf:OnItemInfoReceived(event, itemId, success)
    local changed = false
    if self.SaleValue and self.SaleValue:OnItemInfo(itemId, success) then
        changed = true
    end
    if changed then
        self:ScheduleItemInfoRecalc()
    elseif success and self.GuideWindow and self.GuideWindow.WaitsForIcon
            and self.GuideWindow:WaitsForIcon(itemId) then
        -- A run on the Crafts tab shows a question mark for this item's icon:
        -- redraw (the recalculation above draws the window anyway).
        self:ScheduleIconRedraw()
    end
    self:ProfitItemInfo(itemId, success)
end

function LazyProf:SlashCommand(input)
    local cmd = strlower(input or ""):match("^%s*(.-)%s*$")

    -- What opens a window of LazyProf's cannot in combat: said once, for all of them.
    local opens = cmd == "browse" or cmd == "log" or cmd:sub(1, 5) == "diag "
        or (cmd == "history" and self.ClientFamily == "forever")
    if opens and InCombatLockdown() then
        self:Print("Not in combat: try again after the fight.")
        return
    end

    if cmd == "browse" then
        if self.ProfessionBrowser then
            self.ProfessionBrowser:Toggle()
        end
    elseif cmd == "scan" then
        self:Print("AH scanning not yet implemented.")
    elseif cmd == "reset" then
        -- The same words as the options' "Reset All Settings": what went
        -- with the settings.
        self:ResetSettings()
        self:Print(self.RESET_MESSAGE)
    elseif cmd == "history" and self.ClientFamily == "forever" then
        self.GuideWindow:OpenHistory()
    elseif cmd == "history" then
        self:Print(cmd .. " is not available on this client")
    elseif cmd == "resetpanels" then
        if self.PanelShell then
            self.PanelShell:ResetPositions()
        end
        self:Print("Panel positions reset.")
    elseif cmd == "log" then
        self:ShowDebugLog()
    elseif cmd == "diag" then
        if self.ClientFamily == "forever" then
            self:Print("Diagnostics: /lp diag forever - dumps client facts and adapter results to a copyable window.")
            self:Print("Diagnostics: /lp diag profit [auction | disenchant] [x<N>] [<amount>] - your learned recipes judged for profit, with the most to pay per reagent.")
            self:Print("Diagnostics: /lp diag sales - what you crafted, listed and sold, as LazyProf recorded it.")
        else
            self:Print("Diagnostics: /lp diag learned - dumps learned-recipe detection state to a copyable window.")
        end
        self:Print("Diagnostics: /lp diag prices - lists every reagent price of the path and where it came from.")
        self:Print("Diagnostics: /lp diag merchant - at a merchant: what it sells as LazyProf reads it, and what would be bought.")
        self:Print("Diagnostics: /lp diag trainer - at a profession trainer: what it lists as LazyProf reads it, and what is remembered.")
        self:Print("Diagnostics: /lp diag stock - where your stock is counted from, your bags as LazyProf reads them, and the characters Syndicator knows.")
        self:Print("Diagnostics: /lp diag spec - the profession specializations you know, the recipes left out for them, and what unknown patterns require.")
    elseif cmd == "diag stock" then
        self:RunStockDiagnostic()
    elseif cmd == "diag spec" then
        self:RunSpecDiagnostic()
    elseif cmd == "diag profit" or cmd:sub(1, 12) == "diag profit " then
        self.Profit:RunDiagnostic(cmd:sub(13))
    elseif cmd == "diag prices" then
        self:RunPriceDiagnostic()
    elseif cmd == "diag merchant" then
        self:RunMerchantDiagnostic()
    elseif cmd == "diag trainer" then
        self:RunTrainerDiagnostic()
    elseif cmd == "diag learned" and self.ClientFamily ~= "forever" then
        self:RunLearnedDiagnostic()
    elseif cmd == "diag forever" and self.ClientFamily == "forever" then
        self:RunLearnedDiagnostic("forever")
    elseif cmd == "diag sales" and self.ClientFamily == "forever" then
        self:RunSalesDiagnostic()
    elseif cmd == "diag learned" or cmd == "diag forever" or cmd == "diag sales" then
        self:Print(cmd .. " is not available on this client")
    elseif self.configRegistered then
        LibStub("AceConfigDialog-3.0"):Open("LazyProf")
    else
        self:Print("Commands: /lp | /lp browse | /lp history | /lp reset | /lp resetpanels | /lp log | /lp diag")
    end
end

-- /lp reset and "Reset All Settings": every setting goes back to its default,
-- and with the settings the rest of what the database holds (vendor prices,
-- trainers, the characters' targets, shopping orders, craft-or-buy choices and answers
-- about green recipes). The history is a save of its own and stays. Then what is
-- shown is planned and drawn again (Recalculate drops the frame's scan, which
-- was made under the old settings).
function LazyProf:ResetSettings()
    self.db:ResetDB(true)   -- (true: the one profile all characters share, as in OnInitialize)
    -- What keeps something of the old settings: the panels their size, the minimap button
    -- its table.
    if self.PanelShell then self.PanelShell:ResetPositions() end
    if self.MinimapButton then self.MinimapButton:Refresh() end
    if self.Pathfinder then
        self.Pathfinder.greenOffers = {}
        self.Pathfinder.searched, self.Pathfinder.searchedGreen = {}, {}
    end
    -- Looked up from the price source of the old settings, or from the merchant
    -- prices that are gone now.
    local prices = self.PriceManager
    if prices and prices.Reset then prices:Reset() end
    self:Recalculate("settings reset")
end

-- Profession window opened (the client adapter also hooks list scrolling).
function LazyProf:OnTradeSkillShow()
    -- Panels the user closed may show again once the window is reopened.
    if self.PanelShell then
        self.PanelShell:ResetClosed()
    end
    -- The LazyProf window docks to the profession window (a planning view is
    -- set aside until it closes).
    if self.GuideWindow then
        self.GuideWindow:OnProfessionOpened()
    end
    self:ScheduleRecalculation("trade skill opened")
end

-- A recipe the shown plan still has to learn is learned now, or what teaches it was
-- got: the plan would go on asking for it, with its price. Each is noticed once, so an
-- answer that stays the same never plans again and again.
local obtained = {}   -- [recipeId] = "learned" | "owned" | nil
local function PlanRecipeObtained(path, live)
    local changed = false
    local Availability = LazyProf.RecipeAvailability
    for _, step in ipairs(path and path.steps or {}) do
        local recipe = step.recipe
        if recipe and not recipe.learned then
            local source = recipe._sourceInfo
            local now
            if live and LazyProf.Client:KnowsRecipe(recipe.id) then
                now = "learned"
            elseif Availability and source and source.type ~= "inventory"
                    and Availability:FindRecipeInInventory(Availability:GetRecipeItemId(recipe)) then
                now = "owned"
            end
            if obtained[recipe.id] ~= now then
                obtained[recipe.id] = now
                changed = changed or now ~= nil
            end
        end
    end
    return changed
end

function LazyProf:OnTradeSkillUpdate()
    -- PERFORMANCE FIX (GitHub Issue #3): Only recalculate when skill actually changes.
    -- The profession-window update event fires for many reasons (scrolling, UI
    -- refresh, etc). Full path recalculation is expensive - only do it when the
    -- path might change.
    -- DO NOT REVERT THIS to unconditional ScheduleRecalculation() - it causes FPS hitches.
    -- A different profession at the same skill (switched while the window
    -- stays open) needs a new path too.
    local profKey, currentSkill = self.Client:GetLine()
    if not currentSkill then return end
    if currentSkill ~= self.lastCalculatedSkill then
        self:ScheduleRecalculation("skill changed")
    elseif profKey ~= self.lastCalculatedProfKey then
        self:ScheduleRecalculation("profession changed")
    elseif self.Pathfinder and PlanRecipeObtained(self.Pathfinder.currentPath, true) then
        self:ScheduleRecalculation("recipe obtained")
    end
end

function LazyProf:OnTradeSkillClose()
    if self.ArrowManager then
        self.ArrowManager:Hide()
    end
    -- Before the window: it may go back to a planning view, which keeps its
    -- own recipe details.
    if self.RecipeDetails then
        self.RecipeDetails:Hide()
    end
    if self.GuideWindow then
        self.GuideWindow:OnProfessionClosed()
    end
end

function LazyProf:OnBagUpdate()
    -- The stock the profit judgement counted may have changed: dropped, with
    -- the price reading (judged only when the Profit tab is drawn).
    self:InvalidateProfit()
    -- PERFORMANCE FIX (GitHub Issue #3): Don't trigger full recalculation on bag changes.
    -- A change of stock never plans again by itself: the shown route stays and only its
    -- counts and the shopping list are redrawn (lightweight RefreshShoppingList()). The
    -- route is planned again on the events that always did: profession window opened,
    -- skill changed, target / strategy / pin / setting changed, item info, auction house.
    -- DO NOT REVERT THIS to ScheduleRecalculation() - it causes severe FPS hitches
    -- during batch crafting as reported by users with both old and high-end hardware.
    if self.Client:IsOpen() or (self.GuideWindow and self.GuideWindow:PlanningPath())
            or self:ProfitTabShown() or self:HistoryTabShown() then
        self:ScheduleShoppingListRefresh()
    end
    -- At a merchant: a purchase may have arrived
    if self.MerchantPanel then
        self.MerchantPanel:OnInventoryChanged()
    end
end

-- Debounced recalculation: the first request in a 0.5s window schedules one
-- recalculation, later ones in that window are dropped. C_Timer.After returns
-- nothing, so a pending flag (not a timer handle) marks the scheduled one.
local recalcPending = false
function LazyProf:ScheduleRecalculation(reason)
    if recalcPending then return end
    recalcPending = true
    C_Timer.After(0.5, function()
        recalcPending = false
        LazyProf:Recalculate(reason)
    end)
end

-- Coalesced recalculation for streaming item-info.
-- On the first open of a profession, hundreds of reagents are not yet in the
-- client item cache, so GetItemInfo returns nil and PriceManager "floors" them.
-- As the data streams back, GET_ITEM_INFO_RECEIVED fires once per item; a plain
-- first-wins debounce re-arms on every arrival and produces a recalc storm
-- (many full Pathfinder:Calculate passes that hitch the game / trip the script
-- execution watchdog). This is a TRAILING debounce: it fires a single recalc
-- only after item-info has been quiet for ITEMINFO_QUIET seconds, with
-- ITEMINFO_MAX_WAIT as a hard cap so a slow stream cannot starve it.
local ITEMINFO_QUIET = 0.5
local ITEMINFO_MAX_WAIT = 3.0

-- A trailing debounce: `fire` runs once requests have been quiet for `quiet`
-- seconds, or `maxWait` seconds after the first request of a stream. Returns
-- the function that makes a request, and one that says whether a fire is due.
local function TrailingDebounce(quiet, maxWait, fire)
    local token = 0
    local deadline = nil
    return function()
        local now = GetTime()
        if not deadline then
            deadline = now + maxWait
        end
        token = token + 1
        local myToken = token
        local delay = math.max(0, math.min(quiet, deadline - now))
        C_Timer.After(delay, function()
            -- Only the most recently scheduled callback fires once the stream
            -- goes quiet; the max-wait deadline forces a fire even mid-stream.
            if myToken ~= token and (deadline == nil or GetTime() < deadline) then
                return
            end
            token = 0
            deadline = nil
            fire()
        end)
    end, function() return deadline ~= nil end
end

local itemInfoRecalc, itemInfoRecalcPending = TrailingDebounce(ITEMINFO_QUIET, ITEMINFO_MAX_WAIT, function()
    LazyProf:Recalculate("item info settled")
end)
function LazyProf:ScheduleItemInfoRecalc()
    itemInfoRecalc()
end

-- A crafted item's icon drawn as a question mark (its data had not arrived)
-- is drawn once the data is there: a redraw, never a recalculation, batched
-- the same way, since the data of many items arrives at once on a first open.
local iconRedraw = TrailingDebounce(ITEMINFO_QUIET, ITEMINFO_MAX_WAIT, function()
    if LazyProf.GuideWindow then
        LazyProf.GuideWindow:Refresh()
    end
end)
function LazyProf:ScheduleIconRedraw()
    iconRedraw()
end

-- What green recipes would change in the plan shown (Pathfinder:GreenOffer)
-- plans the routes once more, so it waits: GREEN_OFFER_QUIET seconds after a
-- new path or a craft-or-buy choice, so never in a calculation and never while
-- skill-ups follow each other more closely; GREEN_OFFER_STOCK_QUIET seconds
-- after the last change when only the stock changed (every craft and every
-- purchase does that), so never between crafts that give no skill-up. A
-- request of the first kind is not put off by the stock: it counts the stock
-- there is when its time comes.
-- The window asks at every redraw; a path is worked out once, so the redraw
-- the result asks for does not ask again - until its stock (TakeStock) or a
-- choice (ReconsiderGreenOffers) changes. On the path:
--   greenOfferAsked   a request is waiting, or was answered
--   greenOfferDone    worked out since the path or the last choice was new:
--                     only its stock can ask again
--   greenOfferStock   the stock when it was asked for or worked out last
-- While crafted items' sale values are loading it waits for them: their data
-- plans again, and the redraw after the timeout asks anew.
-- Dropped when the stock changed after the request and no redraw asked anew
-- (the Profit tab's do not: the Crafts tab's next one does), when the window
-- has gone on to another path, or a recalculation is
-- coming (its path asks for itself); with the window hidden (combat, or the
-- player closed it) the redraw when it shows again asks anew.
local GREEN_OFFER_QUIET = 2.0
local GREEN_OFFER_STOCK_QUIET = 10.0
local greenOfferRequest = nil   -- { path = path }, the one waiting: a new one replaces it
local function WorkOutGreenOffer(path)
    local window = LazyProf.GuideWindow
    if not window or not path.greenOfferAsked then return end
    if window.path ~= path or recalcPending or itemInfoRecalcPending() then
        path.greenOfferAsked = nil
        return
    end
    if not window:IsShown() or InCombatLockdown() then
        path.greenOfferAsked = nil
        if not window:IsShown() then
            window:Refresh()   -- (hidden: only notes that it has to be redrawn)
        end
        return
    end
    if LazyProf.SaleValue:LoadingCount(path.sale) > 0 then
        path.greenOfferAsked = nil
        LazyProf:ScheduleSaleLoadingRefresh()
        return
    end
    local Pathfinder = LazyProf.Pathfinder
    path.greenOfferStock, path.greenOfferDone = path.inventory, true
    if Pathfinder:KeepGreenOffer(path, Pathfinder:GreenOffer(path)) then
        window:Refresh()
    end
end
function LazyProf:ScheduleGreenOffer(path)
    if not path or not path.planArgs or path.planFromOne or path.greenOfferAsked then return end
    if greenOfferRequest then
        greenOfferRequest.path.greenOfferAsked = nil
    end
    path.greenOfferAsked = true
    path.greenOfferStock = path.inventory
    local request = { path = path }
    greenOfferRequest = request
    C_Timer.After(path.greenOfferDone and GREEN_OFFER_STOCK_QUIET or GREEN_OFFER_QUIET, function()
        if greenOfferRequest ~= request then return end
        greenOfferRequest = nil
        WorkOutGreenOffer(path)
    end)
end

-- A craft-or-buy choice changes the costs of every plan there is: the next
-- redraw of each asks again. The offer kept stays until then.
function LazyProf:ReconsiderGreenOffers()
    local live, planning = self.Pathfinder.currentPath, self.GuideWindow and self.GuideWindow:PlanningPath()
    if live then live.greenOfferAsked, live.greenOfferDone = nil, nil end
    if planning then planning.greenOfferAsked, planning.greenOfferDone = nil, nil end
end

-- Do two scans count the same?
local function SameStock(a, b)
    if a == b then return true end
    for itemId, count in pairs(a) do
        if b[itemId] ~= count then return false end
    end
    for itemId in pairs(b) do
        if a[itemId] == nil then return false end
    end
    return true
end

-- New stock for a path already planned. When its offer was worked out with
-- another, the next redraw asks again, and the wait starts again with every
-- change. (Held against the stock its offer counted: the merchant panel puts
-- scans of its own into the path.)
local function TakeStock(path, inventory, sourceBreakdown, stockMeta)
    if path.greenOfferDone and not SameStock(path.greenOfferStock or {}, inventory) then
        path.greenOfferAsked = nil
    end
    path.inventory, path.sourceBreakdown, path.stockMeta = inventory, sourceBreakdown, stockMeta
end

-- The Profit tab (WoW Forever) ---------------------------------------------------
-- Its figures come from one cached judgement (Profit:TabState); what changes
-- an input of it drops the cache and the price reading (Profit:Invalidate) and,
-- when the Profit tab is the tab shown, asks for one redraw, which judges
-- again. Nothing here plans a leveling path, and nothing judges while the
-- Profit tab is not shown (it is judged when it is drawn next).

-- Is the Profit tab the tab the window shows?
function LazyProf:ProfitTabShown()
    local window = self.GuideWindow
    return (window and window.ProfitShown and window:ProfitShown()) and true or false
end

-- Is the History tab the tab the window shows?
function LazyProf:HistoryTabShown()
    local window = self.GuideWindow
    return (window and window.HistoryShown and window:HistoryShown()) and true or false
end

function LazyProf:InvalidateProfit()
    if self.Profit and self.Profit.Invalidate then
        self.Profit:Invalidate()
    end
end

-- Is a recalculation on its way (the debounced one, or the one item data
-- schedules)? It drops the judgement and draws the window itself.
local function RecalcComing()
    return recalcPending or itemInfoRecalcPending()
end

-- An input of the profit judgement that the leveling side does not plan by
-- (the auction house opened or closed, new prices there, a vendor price this character pays):
-- the judgement is dropped and, while the Profit tab shows, the window is
-- drawn once again after 0.3 s (pending flag, first wins). No redraw of its
-- own when a recalculation is on its way: that one drops the judgement and
-- draws the window itself, so the profit is judged once.
local profitRedrawPending = false
function LazyProf:ProfitInputChanged(reason)
    self:InvalidateProfit()
    if profitRedrawPending or not self:ProfitTabShown() then return end
    profitRedrawPending = true
    C_Timer.After(0.3, function()
        profitRedrawPending = false
        if RecalcComing() or not LazyProf:ProfitTabShown() then return end
        LazyProf:Debug("ui", "profit tab: redrawn (" .. tostring(reason) .. ")")
        LazyProf.GuideWindow:Refresh()
    end)
end

-- Item data arrived (OnItemInfoReceived, after the leveling side's part):
-- the judgement is dropped only when it waited for that item and the data came
-- (Profit:ItemArrived); then, or when a reagent icon of the Profit tab waits
-- for it, one batched redraw while the Profit tab shows - left to the
-- recalculation when one is on its way.
function LazyProf:ProfitItemInfo(itemId, success)
    local profit = self.Profit
    local arrived = (profit and profit.ItemArrived and profit:ItemArrived(itemId, success)) and true or false
    if RecalcComing() or not self:ProfitTabShown() then return end
    local window = self.GuideWindow
    if arrived or (success and window.ProfitWaitsForIcon and window:ProfitWaitsForIcon(itemId)) then
        self:ScheduleIconRedraw()
    end
end

-- The History tab was drawn while its ledger is still in work: one slice of it a frame
-- (HistoryTab:Continue), then one redraw. Stops while another tab is shown, the window is
-- hidden and in combat; the next redraw of the tab asks again. Never two at a time.
local historyComing = false
function LazyProf:ScheduleHistorySlices()
    if historyComing then return end
    historyComing = true
    C_Timer.After(0, function()
        historyComing = false
        if not LazyProf:HistoryTabShown() or InCombatLockdown() then return end
        local window = LazyProf.GuideWindow
        if LazyProf.HistoryTab:Continue(window, LazyProf.Constants.PROFIT_SLICE_MS) then
            window:Refresh()
        else
            LazyProf:ScheduleHistorySlices()
        end
    end)
end

-- The Profit tab was drawn while recipes not learned are still to be judged: one slice of
-- them a frame (Profit:Continue), then one redraw with all of them. Stops while another tab
-- is shown, the window is hidden, in combat, and while Min profit is typed (its redraw
-- judges with the new amount); the next redraw of the tab asks again. A run that an input
-- ended draws nothing: what changed the input does. Never two at a time (pending flag).
local slicesComing = false
function LazyProf:ScheduleProfitSlices()
    if slicesComing then return end
    slicesComing = true
    C_Timer.After(0, function()
        slicesComing = false
        local window = LazyProf.GuideWindow
        if not LazyProf:ProfitTabShown() or window.tab ~= "profit" or window.minTyped or InCombatLockdown() then
            return
        end
        local done, finished = LazyProf.Profit:Continue(LazyProf.Constants.PROFIT_SLICE_MS)
        if not done then
            LazyProf:ScheduleProfitSlices()
        elseif finished and not RecalcComing() then
            window:Refresh()
        end
    end)
end

-- A crafted item whose data never arrives stops counting as "still loading"
-- after Constants.SALE_LOADING_TIMEOUT seconds. Nothing else happens at that
-- moment, so one redraw is scheduled for it (pending flag, as above): the
-- note goes away by itself. A redraw only, never a recalculation.
local saleLoadingPending = false
function LazyProf:ScheduleSaleLoadingRefresh()
    if saleLoadingPending then return end
    saleLoadingPending = true
    C_Timer.After(self.Constants.SALE_LOADING_TIMEOUT + 1, function()
        saleLoadingPending = false
        if LazyProf.GuideWindow then
            LazyProf.GuideWindow:Refresh()
        end
        -- Items asked for after the first ones have a later deadline: come
        -- back for them.
        if LazyProf.SaleValue and LazyProf.SaleValue.WaitingCount and LazyProf.SaleValue:WaitingCount() > 0 then
            LazyProf:ScheduleSaleLoadingRefresh()
        end
    end)
end

-- PERFORMANCE FIX (GitHub Issue #3): Debounced lightweight shopping list refresh.
-- This is separate from full recalculation and only updates material quantities.
-- Same pending flag as ScheduleRecalculation (C_Timer.After returns nothing).
local shoppingListPending = false
function LazyProf:ScheduleShoppingListRefresh()
    if shoppingListPending then return end
    shoppingListPending = true
    C_Timer.After(0.3, function()
        shoppingListPending = false
        LazyProf:RefreshShoppingList()
    end)
end

-- PERFORMANCE FIX (GitHub Issue #3): Lightweight refresh for stock changes.
-- This reuses the cached path: the bags are rescanned and the window redraws
-- its counts and shopping list from it. Much cheaper than full Recalculate()
-- which re-runs the entire pathfinding algorithm with recipe scoring.
-- Called on BAG_UPDATE instead of full recalculation.
function LazyProf:RefreshShoppingList()
    -- A refresh queued just before the window closed must not show anything.
    local window = self.GuideWindow
    local live = self.Client:IsOpen() and self.Pathfinder.currentPath or nil
    if live and not (live.steps and #live.steps > 0) then
        live = nil
    end
    local planning = window and window:PlanningPath() or nil
    -- The Profit tab counts the same stock (OnBagUpdate dropped its judgement):
    -- drawn again, also when there is no leveling path to refresh. A
    -- recalculation on its way judges and draws it: this redraw leaves it to that.
    local profit = self:ProfitTabShown()
    if profit and RecalcComing() and self.Profit and self.Profit.Defer then
        self.Profit:Defer()
    end
    if not (live or planning) then
        -- (The History tab says how many of its item there are. With the history alone
        -- a recalculation on its way does not draw the window.)
        local alone = self:HistoryTabShown() and window.mode == "history"
        if alone or (profit or self:HistoryTabShown()) and not RecalcComing() then
            window:Refresh()
        end
        return
    end

    -- Rescan inventory; the stages and the shopping list are drawn from it
    -- (stockMeta: what the scan says of the stock it could count)
    local inventory, sourceBreakdown, stockMeta = self.Inventory:ScanAll()
    if live then
        TakeStock(live, inventory, sourceBreakdown, stockMeta)
    end
    if planning then
        TakeStock(planning, inventory, sourceBreakdown, stockMeta)
    end
    -- (Both are asked: each notices for itself.)
    local forLive = PlanRecipeObtained(live, true)
    if PlanRecipeObtained(planning, false) or forLive then
        self:ScheduleRecalculation("recipe obtained")
    end

    if window then
        window:Refresh()
    end
end

function LazyProf:Recalculate(reason)
    -- A profession opened, a skill-up, a setting: the profit judgement is
    -- dropped too (judged again when the Profit tab is drawn).
    self:InvalidateProfit()
    -- The first full recalculation after login: a "no price" cached before
    -- the auction addons had their data is asked again.
    if not self.unpricedExpired then
        self.unpricedExpired = true
        if self.PriceManager and self.PriceManager.ExpireUnpriced then
            self.PriceManager:ExpireUnpriced()
        end
    end
    -- A setting that decides which stock counts may just have changed: this
    -- frame's earlier scan must not answer for the new plan.
    if self.Inventory then
        self.Inventory:InvalidateCache()
    end

    -- Track skill level and profession for OnTradeSkillUpdate optimization (Issue #3)
    local profKey, currentSkill = self.Client:GetLine()
    self.lastCalculatedSkill = currentSkill
    self.lastCalculatedProfKey = profKey

    -- Invalidate arrow cache before recalculating (recipe may change)
    if self.ArrowManager then
        self.ArrowManager:InvalidateCache()
    end

    local path, noticeKey = self.Pathfinder:Calculate(reason)
    if path then
        self:UpdateDisplay()
    else
        -- No path (no profession data, or a requirement is missing) - drop
        -- the previous profession's path (so nothing redraws it later), hide
        -- panels, then say why
        self.Pathfinder.currentPath = nil
        self:HideDisplay()
        local text = noticeKey and self.GuideText and self.GuideText.RequirementNotice(noticeKey)
        if text then
            if self.GuideWindow and self.Client:IsOpen() then
                self.GuideWindow:ShowRequirementNotice(text)
            elseif self.GuideWindow and self.GuideWindow.DropShoppingPath then
                -- Window closed: nothing to show, but an open merchant
                -- panel has no path to shop for any more.
                self.GuideWindow:DropShoppingPath()
            end
        else
            self:ShowNoDataNotice()
        end
    end

    -- A planning view calculates its own path: plan it again too
    if self.GuideWindow then
        self.GuideWindow:RefreshPlanning(reason)
    end
end

-- The open profession has no recipe data yet (e.g. professions CraftLib holds
-- back on a client): the window says so in one row instead of showing
-- nothing. No path, arrow or shopping list.
function LazyProf:ShowNoDataNotice()
    if not (self.GuideWindow and self.Client:IsOpen()) then return end
    local name = self.Client:NoDataProfessionName()
    if name then
        self.GuideWindow:ShowNotice("No recipe data for " .. name .. " yet.")
    end
end

function LazyProf:HideDisplay()
    if self.ArrowManager then
        self.ArrowManager:Hide()
    end
    if self.GuideWindow then
        self.GuideWindow:HideLive()
    end
end

function LazyProf:UpdateDisplay()
    -- A planning view only needs redrawing (a display setting changed).
    if self.GuideWindow and self.GuideWindow:PlanningPath() then
        self.GuideWindow:Refresh()
    end
    -- The live view belongs to the open profession window; settings changed
    -- with it closed must not bring it back with an old path.
    if not self.Client:IsOpen() then
        return
    end
    local path = self.Pathfinder.currentPath
    if path then
        if self.ArrowManager then
            self.ArrowManager:Update(path)
        end
        if self.GuideWindow then
            self.GuideWindow:Update(path)
        end
    end
end

-- Debug log buffer
-- Bounded in-memory trace. To keep insertion amortized O(1), the buffer is
-- allowed to overshoot debugLogMax by debugLogSlack, then the oldest entries
-- are dropped in a single batch shift -- instead of table.remove(t, 1) on every
-- line, which is O(n) once the buffer is full. The window renders only the last
-- debugRenderMax lines so a large buffer never forces a multi-thousand-line
-- EditBox:SetText layout pass on the UI thread. The buffer is NOT cleared
-- between recalculations and is runtime-only (never saved); use the Clear
-- button to start a fresh capture.
LazyProf.debugLog = {}
LazyProf.debugLogMax = 2000          -- newest entries retained in memory
LazyProf.debugLogSlack = 512         -- overshoot tolerated before one batch trim
LazyProf.debugRenderMax = 400        -- max lines drawn into the window per refresh
LazyProf.debugLogOverflowed = false  -- true once oldest lines have been dropped
LazyProf.debugFilter = nil  -- nil = show all, or category name

-- Category display names for UI
LazyProf.debugCategoryNames = {
    scoring = "Pathfinder Scoring",
    pathfinder = "Pathfinder Core",
    ui = "UI Updates",
    professions = "Professions",
    pricing = "Pricing",
    arrow = "Arrow",
}

LazyProf.debugScoringBracket = nil  -- nil = show all, or bracket index
-- Skill brackets are derived per active profession from its CraftLib milestones,
-- with neutral min-max labels (no TBC rank names) so phased SoD caps (150/225/300)
-- render correctly. Falls back to the profile's cap when no profession is
-- active: Vanilla/SoD/Forever 300, TBC 375, WotLK 450. No profile (unsupported
-- client, stopped by the dependency check) uses the 300 tiers, not a guess of a
-- later expansion.
local FALLBACK_MILESTONES = {
    VANILLA = {75, 150, 225, 300},
    SOD = {75, 150, 225, 300},
    FOREVER = {75, 150, 225, 300},
    TBC = {75, 150, 225, 300, 375},
    WOTLK = {75, 150, 225, 300, 375, 450},
}

function LazyProf:GetSkillBrackets()
    local milestones
    local active = self.Professions and self.Professions.active
    if active and self.Professions.registry[active] then
        milestones = self.Professions.registry[active].milestones
    end

    if not milestones or #milestones == 0 then
        local CraftLib = _G.CraftLib
        local profile = CraftLib and CraftLib.GetActiveProfile and CraftLib:GetActiveProfile() or nil
        milestones = FALLBACK_MILESTONES[profile] or FALLBACK_MILESTONES.VANILLA
    end

    return self.Utils.BuildSkillBrackets(milestones)
end

function LazyProf:Debug(category, msg)
    -- Backwards compatibility: single arg = message with "pathfinder" category
    if msg == nil then
        msg = category
        category = "pathfinder"
    end

    if not self.db or not self.db.profile.debug then
        return
    end

    -- Check if this category is enabled
    if not self.db.profile.debugCategories[category] then
        return
    end

    local timestamp = date("%H:%M:%S")

    -- Store with category for filtering
    local log = self.debugLog
    log[#log + 1] = {
        timestamp = timestamp,
        category = category,
        message = msg,
    }
    -- Amortized O(1) trim: only compact once the buffer overshoots by the slack
    -- margin, then drop the oldest entries in a single batch shift. This avoids
    -- table.remove(log, 1) (an O(n) front shift) running on every line once the
    -- buffer is full. Keeps the newest debugLogMax entries in chronological order.
    if #log > self.debugLogMax + self.debugLogSlack then
        local removeCount = #log - self.debugLogMax
        local n = #log
        for i = 1, n - removeCount do
            log[i] = log[i + removeCount]
        end
        for i = n - removeCount + 1, n do
            log[i] = nil
        end
        self.debugLogOverflowed = true
    end

    -- Auto-update debug window if visible (debounced: a verbose scoring run
    -- emits hundreds of lines, and rebuilding the full EditBox text on every
    -- one is O(n^2). Coalesce rapid updates into one refresh.)
    if self.debugFrame and self.debugFrame:IsShown() then
        self:ScheduleDebugWindowUpdate()
    end
    -- No chat output - use /lp log to view logs
end

-- Cheap predicate mirroring Debug()'s gate so hot code paths can skip building
-- expensive debug strings. Lua evaluates Debug()'s message argument eagerly, so
-- an unguarded LazyProf:Debug(cat, string.format(...)) pays the full format cost
-- even when debug is disabled; wrap such hot sites in this check.
function LazyProf:IsDebugEnabled(category)
    if not self.db or not self.db.profile.debug then
        return false
    end
    if category and not self.db.profile.debugCategories[category] then
        return false
    end
    return true
end

-- Debug pipeline: /lp diag learned. Dumps learned-recipe detection state to a
-- copyable popup so a "known recipe shows [!] Unlearned" report can be diagnosed
-- without game access (chat cannot be copied out of the client). The lines come
-- from the client adapter (Client:RunDiagnostic), which contrasts what each
-- id-resolution path sees. Read-only: no frame Show/Hide. On Classic the only state
-- touched is the same learnedRecipes cache the normal scan already writes; the
-- Forever diagnostic touches no state. Output lines
-- are documented in docs/development/TROUBLESHOOTING.md (Diagnostic Commands).
function LazyProf:RunLearnedDiagnostic(topic)
    topic = topic or "learned"
    if topic == "learned" and not self.Client:IsOpen() then
        self:Print("diag learned: open a profession window first.")
        return
    end

    -- Accumulate lines, then show them in a copyable popup (chat cannot be
    -- copied out of the client).
    local out = {}
    self.Client:RunDiagnostic(out)

    self:Print("diag " .. topic .. ": output ready - copy it from the window that opened.")
    self:ShowDiagnosticOutput(table.concat(out, "\n"))
end

-- /lp diag prices: every reagent price of the current path, where it came from
-- (vendor, TSM and which TSM value, Auctionator and its age in days, or no
-- price) and what each source says. Read-only.
function LazyProf:RunPriceDiagnostic()
    local out = {}
    self.PriceManager:RunDiagnostic(out)
    self:Print("diag prices: output ready - copy it from the window that opened.")
    self:ShowDiagnosticOutput(table.concat(out, "\n"))
end

-- /lp diag merchant: the open merchant's raw values, what the adapter makes
-- of them, the vendor prices remembered so far and what the merchant panel
-- would buy. Read-only; run it with a merchant window open.
function LazyProf:RunMerchantDiagnostic()
    local out = {}
    local function add(text) out[#out + 1] = text end
    local version, build, _, interface = GetBuildInfo()
    add("diag merchant: build=" .. tostring(version) .. " (" .. tostring(build) .. ") interface=" .. tostring(interface)
        .. " family=" .. tostring(self.ClientFamily))
    if not self.Client:IsMerchantOpen() then
        add("NOTE: no merchant window is open - open one for the item lines.")
    end
    local ok, err = pcall(self.Client.RunMerchantDiagnostic, self.Client, out)
    if not ok then add("SECTION ERROR: adapter: " .. tostring(err)) end

    ok, err = pcall(function()
        add("remembered vendor prices: " .. tostring(self.VendorMemory:Count()))
        local panel = self.MerchantPanel
        local runner = panel and panel.runner
        add("purchases: onePerClick=" .. tostring(runner and runner:ClickOnly() or false)
            .. " running=" .. tostring(runner and runner:IsRunning() or false))
        local rows, listName = nil, nil
        if self.GuideWindow then rows, listName = self.GuideWindow:MerchantRows() end
        if not rows then
            add("shopping list: none yet this session (open a profession or the LazyProf window first)")
            return
        end
        local plan = self.PurchaseQueue.Plan(rows, self.Client:MerchantItems())
        add("shopping list: " .. tostring(listName) .. ", rows=" .. tostring(#rows) .. " toBuyHere=" .. tostring(#plan.entries)
            .. " skipped=" .. tostring(#plan.skipped) .. " total=" .. self.Utils.FormatMoney(plan.total))
        for _, entry in ipairs(plan.entries) do
            add("buy: " .. tostring(entry.quantity) .. "x " .. tostring(entry.name) .. " (id " .. tostring(entry.itemId)
                .. ") for " .. self.Utils.FormatMoney(entry.cost))
        end
        for _, skipped in ipairs(plan.skipped) do
            add("skip: " .. tostring(skipped.name) .. " (id " .. tostring(skipped.itemId) .. "): " .. tostring(skipped.reason))
        end
    end)
    if not ok then add("SECTION ERROR: plan: " .. tostring(err)) end

    self:Print("diag merchant: output ready - copy it from the window that opened.")
    self:ShowDiagnosticOutput(table.concat(out, "\n"))
end

-- /lp diag trainer: the open trainer's raw values, what the adapter makes of
-- them, and what is remembered of visited trainers. Read-only; run it with a
-- profession trainer's window open.
function LazyProf:RunTrainerDiagnostic()
    local out = {}
    local function add(text) out[#out + 1] = text end
    local version, build, _, interface = GetBuildInfo()
    add("diag trainer: build=" .. tostring(version) .. " (" .. tostring(build) .. ") interface=" .. tostring(interface)
        .. " family=" .. tostring(self.ClientFamily))
    local ok, err = pcall(self.Client.RunTrainerDiagnostic, self.Client, out)
    if not ok then add("SECTION ERROR: adapter: " .. tostring(err)) end

    ok, err = pcall(function()
        local memory = self.TrainerMemory
        local counts = memory:Counts()
        add("remembered: professions=" .. tostring(counts.professions) .. " trainers=" .. tostring(counts.trainers)
            .. " fees=" .. tostring(counts.fees))
        -- What this visit matched: the profession, and the listed recipes with a fee.
        local info = self.Client:TrainerInfo()
        if info then
            local services = self.Client:TrainerServices()
            local profKey = memory:Record(info, services)
            add("this trainer: profession=" .. tostring(profKey) .. " services=" .. tostring(#services))
            if profKey then
                for _, trainer in ipairs(memory:Trainers(profKey)) do
                    local listed = 0
                    for _ in pairs(trainer.teaches or {}) do listed = listed + 1 end
                    add("known " .. tostring(profKey) .. " trainer: " .. self.GuideText.TrainerLine(trainer)
                        .. " mapId=" .. tostring(trainer.mapId) .. " faction=" .. tostring(trainer.faction)
                        .. " recipesListed=" .. tostring(listed))
                end
            end
        end
    end)
    if not ok then add("SECTION ERROR: memory: " .. tostring(err)) end

    self:Print("diag trainer: output ready - copy it from the window that opened.")
    self:ShowDiagnosticOutput(table.concat(out, "\n"))
end

-- /lp diag stock: the bags as the client reports them and as the adapter
-- reads them, where stock outside the bags comes from, the stock settings
-- and what Syndicator knows of each character. Read-only.
function LazyProf:RunStockDiagnostic()
    local out = {}
    local function add(text) out[#out + 1] = text end
    local version, build, _, interface = GetBuildInfo()
    add("diag stock: build=" .. tostring(version) .. " (" .. tostring(build) .. ") interface=" .. tostring(interface)
        .. " family=" .. tostring(self.ClientFamily))
    local ok, err = pcall(self.Client.RunStockDiagnostic, self.Client, out)
    if not ok then add("SECTION ERROR: adapter: " .. tostring(err)) end
    ok, err = pcall(self.Inventory.RunDiagnostic, self.Inventory, out)
    if not ok then add("SECTION ERROR: stock: " .. tostring(err)) end

    self:Print("diag stock: output ready - copy it from the window that opened.")
    self:ShowDiagnosticOutput(table.concat(out, "\n"))
end

-- /lp diag spec: the profession specializations the character knows, the
-- recipes left out for them, and the tooltips of teaching items whose
-- requirement the data cannot tell (Availability:RunSpecDiagnostic). Read-only.
function LazyProf:RunSpecDiagnostic()
    local out = {}
    local version, build, _, interface = GetBuildInfo()
    out[1] = "diag spec: build=" .. tostring(version) .. " (" .. tostring(build) .. ") interface=" .. tostring(interface)
        .. " family=" .. tostring(self.ClientFamily)
    local ok, err = pcall(self.RecipeAvailability.RunSpecDiagnostic, self.RecipeAvailability, out)
    if not ok then out[#out + 1] = "SECTION ERROR: spec: " .. tostring(err) end

    self:Print("diag spec: output ready - copy it from the window that opened.")
    self:ShowDiagnosticOutput(table.concat(out, "\n"))
end

-- /lp diag sales: the history of crafts, purchases, listings and sales, and what the
-- game said of them this session (Modules/History/Report.lua). Read-only. An error is
-- shown as text to paste.
function LazyProf:RunSalesDiagnostic()
    local ok, lines = pcall(function()
        local H = self.History
        local _, reason = H:Writable()
        return self.HistoryReport.Sales(H:Records(), H:Costs(), self.Recorder:Notes(), {
            now = self.Client:Now(), house = self.Client:AuctionHouseKey(false), reason = reason,
            mailbox = self.Recorder:Mailbox(),
            nameOf = function(itemId) return (self.Client:GetItemInfo(itemId)) end,
        })
    end)
    if not ok then lines = { "diag sales", "SECTION ERROR: sales: " .. tostring(lines) } end

    self:Print("diag sales: output ready - copy it from the window that opened.")
    self:ShowDiagnosticOutput(table.concat(lines, "\n"))
end

-- Debug pipeline primitive (used by /lp diag commands). A copyable popup modeled
-- on the debug-log window: lazily-built, reused, ESC-closable, combat-safe. Holds
-- any text in a selectable multi-line EditBox so a player or dev can Ctrl+C
-- diagnostic output out of the client (chat is not copyable). Reuse this for any
-- future /lp diag <topic> command - build a lines table and hand it the joined text.
function LazyProf:ShowDiagnosticOutput(text)
    if InCombatLockdown() then
        self:Print("diag: cannot open the output window in combat.")
        return
    end

    if not self.diagFrame then
        local frame = CreateFrame("Frame", "LazyProfDiagFrame", UIParent, "BackdropTemplate")
        frame:SetSize(700, 450)
        frame:SetPoint("CENTER")
        frame:SetFrameStrata("DIALOG")
        frame:SetMovable(true)
        frame:SetClampedToScreen(true)
        frame:EnableMouse(true)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", frame.StartMoving)
        frame:SetScript("OnDragStop", frame.StopMovingOrSizing)

        frame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 }
        })
        frame:SetBackdropColor(0.1, 0.1, 0.1, 0.95)
        frame:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)

        frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        frame.title:SetPoint("TOPLEFT", 10, -10)
        frame.title:SetText("LazyProf Diagnostic")
        frame.title:SetTextColor(1, 0.82, 0)

        frame.closeBtn = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        frame.closeBtn:SetPoint("TOPRIGHT", -2, -2)

        frame.hint = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        frame.hint:SetPoint("TOPLEFT", 12, -32)
        frame.hint:SetText("Click Select All (or click in the box and Ctrl+A), then Ctrl+C to copy.")
        frame.hint:SetTextColor(0.7, 0.7, 0.7)

        frame.selectBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        frame.selectBtn:SetSize(90, 22)
        frame.selectBtn:SetPoint("BOTTOMRIGHT", -10, 10)
        frame.selectBtn:SetText("Select All")
        frame.selectBtn:SetScript("OnClick", function()
            frame.editBox:SetFocus()
            frame.editBox:HighlightText()
        end)

        frame.scrollFrame = CreateFrame("ScrollFrame", "LazyProfDiagScrollFrame", frame, "UIPanelScrollFrameTemplate")
        frame.scrollFrame:SetPoint("TOPLEFT", 10, -50)
        frame.scrollFrame:SetPoint("BOTTOMRIGHT", -30, 40)

        -- Selectable, copyable multi-line text (same approach as the debug window).
        frame.editBox = CreateFrame("EditBox", nil, frame.scrollFrame)
        frame.editBox:SetMultiLine(true)
        frame.editBox:SetFontObject(GameFontHighlightSmall)
        frame.editBox:SetWidth(frame.scrollFrame:GetWidth())
        frame.editBox:SetAutoFocus(false)
        frame.editBox:EnableMouse(true)
        frame.editBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        frame.scrollFrame:SetScrollChild(frame.editBox)

        tinsert(UISpecialFrames, "LazyProfDiagFrame")
        self.Utils.AddCombatLockdown(frame)
        self.diagFrame = frame
    end

    self.diagFrame.editBox:SetText(text or "")
    self.diagFrame:Show()
    self.diagFrame.scrollFrame:SetVerticalScroll(0)
    self.diagFrame.editBox:SetCursorPosition(0)
    self.diagFrame.editBox:SetFocus()
    self.diagFrame.editBox:HighlightText()
end

-- Debounced debug-window refresh (see Debug()); a pending flag, as in
-- ScheduleRecalculation (C_Timer.After returns nothing).
local debugWindowPending = false
function LazyProf:ScheduleDebugWindowUpdate()
    if debugWindowPending then return end
    debugWindowPending = true
    C_Timer.After(0.2, function()
        debugWindowPending = false
        if LazyProf.debugFrame and LazyProf.debugFrame:IsShown() then
            LazyProf:UpdateDebugWindowContent()
        end
    end)
end

-- Get filtered debug log entries
function LazyProf:GetFilteredDebugLog()
    local filtered = {}
    local currentSkill = nil
    -- Hoisted out of the loop: the selected bracket is identical for every entry,
    -- so derive it once instead of rebuilding the bracket table per entry.
    local scoringBracket = nil
    if self.debugFilter == "scoring" and self.debugScoringBracket then
        scoringBracket = self:GetSkillBrackets()[self.debugScoringBracket]
    end
    for _, entry in ipairs(self.debugLog) do
        if not self.debugFilter or entry.category == self.debugFilter then
            -- Apply scoring bracket filter if active
            if self.debugFilter == "scoring" and self.debugScoringBracket then
                if scoringBracket then
                    local skill = tonumber(entry.message:match("Scoring candidates at skill (%d+%.?%d*)"))
                        or tonumber(entry.message:match("No candidates at skill (%d+%.?%d*)"))
                    if skill then
                        currentSkill = math.floor(skill)
                    end
                    if currentSkill and currentSkill >= scoringBracket.min and currentSkill <= scoringBracket.max then
                        table.insert(filtered, entry)
                    end
                end
            else
                table.insert(filtered, entry)
            end
        end
    end
    return filtered
end

-- Format debug log entries as text (full set; used by the Copy buttons).
function LazyProf:FormatDebugLog(entries)
    return (self:FormatDebugLogTail(entries, nil))
end

-- Format only the last `maxLines` entries. Returns (text, truncated, total).
-- A huge EditBox:SetText forces a full FontString layout pass on the UI thread,
-- so the live window renders only the tail; the complete trace stays in
-- self.debugLog and is reachable via the category/bracket filters or Copy All.
function LazyProf:FormatDebugLogTail(entries, maxLines)
    local total = #entries
    local startIdx = 1
    if maxLines and total > maxLines then
        startIdx = total - maxLines + 1
    end
    local lines = {}
    for i = startIdx, total do
        local entry = entries[i]
        local catDisplay = self.debugCategoryNames[entry.category] or entry.category
        lines[#lines + 1] = string.format("[%s] [%s] %s", entry.timestamp, catDisplay, entry.message)
    end
    return table.concat(lines, "\n"), (startIdx > 1), total
end

-- Update debug window content (respects filter)
function LazyProf:UpdateDebugWindowContent()
    if not self.debugFrame then return end

    local filtered = self:GetFilteredDebugLog()
    local text, viewTruncated, total = self:FormatDebugLogTail(filtered, self.debugRenderMax)

    if text == "" then
        if self.debugFilter then
            local catName = self.debugCategoryNames[self.debugFilter] or self.debugFilter
            local brackets = self:GetSkillBrackets()
            if self.debugScoringBracket and brackets[self.debugScoringBracket] then
                text = "(No messages in " .. catName .. " for skill " .. brackets[self.debugScoringBracket].name .. ")"
            else
                text = "(No messages in category: " .. catName .. ")"
            end
        else
            text = "(No debug messages yet. Enable debug mode and perform actions.)"
        end
    end

    -- View cap: only the last debugRenderMax lines are drawn, so a large buffer
    -- never forces a multi-thousand-line EditBox layout pass. The full trace is
    -- still in memory - narrow the category/bracket filter to surface an earlier
    -- range, or use Copy All / Copy Filtered to export everything.
    if viewTruncated then
        local note = string.format(
            "|cFF888888[Showing last %d of %d lines. Use the category/bracket filter above to view earlier ranges.]|r",
            self.debugRenderMax, total)
        text = note .. "\n" .. text
    end

    -- Warn when the ring buffer dropped older lines so the start of a long run
    -- (e.g. a full 1-300 scoring pass) is no longer present. To capture an
    -- early range, narrow the scope: filter by category/bracket above, or
    -- calculate a smaller skill range, then re-run.
    if self.debugLogOverflowed then
        local hint = string.format(
            "|cFFFFCC00[Log full: oldest lines dropped - only the last %d are kept.]|r\n"
            .. "|cFFFFCC00[Not all logs are present. To see an earlier range, filter by category/bracket or calculate a smaller skill range, then re-run.]|r",
            self.debugLogMax)
        text = hint .. "\n" .. text
    end

    self.debugFrame.editBox:SetText(text)

    -- Update count display
    if self.debugFrame.countText then
        if self.debugFilter then
            self.debugFrame.countText:SetText(string.format("Showing %d of %d", #filtered, #self.debugLog))
        else
            self.debugFrame.countText:SetText(string.format("%d messages", #self.debugLog))
        end
    end

    -- Scroll to bottom
    C_Timer.After(0.01, function()
        if self.debugFrame and self.debugFrame.scrollFrame then
            self.debugFrame.scrollFrame:SetVerticalScroll(self.debugFrame.scrollFrame:GetVerticalScrollRange())
        end
    end)
end

function LazyProf:ClearDebugLog()
    wipe(self.debugLog)
    self.debugLogOverflowed = false
    if self.debugFrame and self.debugFrame:IsShown() then
        self:UpdateDebugWindowContent()
    end
    self:Print("Debug log cleared.")
end

function LazyProf:ShowDebugLog()
    if InCombatLockdown() then return end

    if not self.debugFrame then
        self:CreateDebugFrame()
    end

    -- Update content
    self:UpdateDebugWindowContent()
    self.debugFrame:Show()
end

function LazyProf:CreateDebugFrame()
    local frame = CreateFrame("Frame", "LazyProfDebugFrame", UIParent, "BackdropTemplate")
    frame:SetSize(700, 450)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)

    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 }
    })
    frame:SetBackdropColor(0.1, 0.1, 0.1, 0.95)
    frame:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)

    -- Title
    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.title:SetPoint("TOPLEFT", 10, -10)
    frame.title:SetText("LazyProf Debug Log")
    frame.title:SetTextColor(1, 0.82, 0)

    -- Close button
    frame.closeBtn = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    frame.closeBtn:SetPoint("TOPRIGHT", -2, -2)

    -- Filter dropdown
    local Widgets = self.Widgets
    frame.filterDropdown = Widgets.CreateDropdown(frame, "LazyProfDebugFilterDropdown", 150)
    frame.filterDropdown:SetPoint("TOPLEFT", 100, -3)

    local categories = {"scoring", "pathfinder", "ui", "professions", "pricing", "arrow"}
    frame.filterDropdown:SetOptions(function()
        -- "All Categories", a separator, then each category
        local options = {
            { text = "All Categories", value = nil, checked = (LazyProf.debugFilter == nil) },
            { separator = true },
        }
        for _, cat in ipairs(categories) do
            table.insert(options, {
                text = LazyProf.debugCategoryNames[cat],
                value = cat,
                checked = (LazyProf.debugFilter == cat),
            })
        end
        return options
    end, function(cat)
        LazyProf.debugFilter = cat
        if cat == nil then
            frame.filterDropdown:SetText("All Categories")
            LazyProf.debugScoringBracket = nil
            if frame.bracketDropdown then
                frame.bracketDropdown:Hide()
                frame.bracketDropdown:SetText("All Skill Levels")
            end
            LazyProf:UpdateDebugWindowContent()
            return
        end

        frame.filterDropdown:SetText(LazyProf.debugCategoryNames[cat])
        if frame.bracketDropdown then
            if cat == "scoring" then
                -- Auto-select bracket matching current skill level
                local autoIndex = nil
                local brackets = LazyProf:GetSkillBrackets()
                local path = LazyProf.Pathfinder and LazyProf.Pathfinder.currentPath
                local pathSkill = path and (path.actualSkill or path.currentSkill)
                if pathSkill then
                    for i, bracket in ipairs(brackets) do
                        if pathSkill >= bracket.min and pathSkill < bracket.max then
                            autoIndex = i
                            break
                        end
                    end
                end
                LazyProf.debugScoringBracket = autoIndex
                if autoIndex then
                    frame.bracketDropdown:SetText(brackets[autoIndex].name)
                else
                    frame.bracketDropdown:SetText("All Skill Levels")
                end
                frame.bracketDropdown:Show()
            else
                frame.bracketDropdown:Hide()
                LazyProf.debugScoringBracket = nil
                frame.bracketDropdown:SetText("All Skill Levels")
            end
        end
        LazyProf:UpdateDebugWindowContent()
    end)
    frame.filterDropdown:SetText("All Categories")

    -- Skill bracket dropdown (visible only when Pathfinder Scoring filter is active)
    frame.bracketDropdown = Widgets.CreateDropdown(frame, "LazyProfDebugBracketDropdown", 150)
    frame.bracketDropdown:SetPoint("LEFT", frame.filterDropdown, "RIGHT", -15, 0)

    frame.bracketDropdown:SetOptions(function()
        local options = {
            { text = "All Skill Levels", value = nil, checked = (LazyProf.debugScoringBracket == nil) },
        }
        for i, bracket in ipairs(LazyProf:GetSkillBrackets()) do
            table.insert(options, {
                text = bracket.name,
                value = i,
                checked = (LazyProf.debugScoringBracket == i),
            })
        end
        return options
    end, function(index, option)
        LazyProf.debugScoringBracket = index
        frame.bracketDropdown:SetText(option.text)
        LazyProf:UpdateDebugWindowContent()
    end)
    frame.bracketDropdown:SetText("All Skill Levels")
    frame.bracketDropdown:Hide()

    -- Message count display
    frame.countText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.countText:SetPoint("TOPRIGHT", frame.closeBtn, "TOPLEFT", -10, -8)
    frame.countText:SetTextColor(0.7, 0.7, 0.7)

    -- Bottom buttons
    -- Clear button
    frame.clearBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.clearBtn:SetSize(60, 22)
    frame.clearBtn:SetPoint("BOTTOMRIGHT", -10, 10)
    frame.clearBtn:SetText("Clear")
    frame.clearBtn:SetScript("OnClick", function()
        LazyProf:ClearDebugLog()
    end)

    -- Copy Filtered button
    frame.copyFilteredBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.copyFilteredBtn:SetSize(100, 22)
    frame.copyFilteredBtn:SetPoint("RIGHT", frame.clearBtn, "LEFT", -5, 0)
    frame.copyFilteredBtn:SetText("Copy Filtered")
    frame.copyFilteredBtn:SetScript("OnClick", function()
        -- Get only filtered content
        local filtered = LazyProf:GetFilteredDebugLog()
        local text = LazyProf:FormatDebugLog(filtered)
        frame.editBox:SetText(text)
        frame.editBox:SetFocus()
        frame.editBox:HighlightText()
        LazyProf:Print("Filtered text selected (" .. #filtered .. " messages) - press Ctrl+C to copy")
    end)

    -- Copy All button
    frame.copyBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.copyBtn:SetSize(80, 22)
    frame.copyBtn:SetPoint("RIGHT", frame.copyFilteredBtn, "LEFT", -5, 0)
    frame.copyBtn:SetText("Copy All")
    frame.copyBtn:SetScript("OnClick", function()
        -- Show all content temporarily for copying
        local text = LazyProf:FormatDebugLog(LazyProf.debugLog)
        frame.editBox:SetText(text)
        frame.editBox:SetFocus()
        frame.editBox:HighlightText()
        LazyProf:Print("All text selected (" .. #LazyProf.debugLog .. " messages) - press Ctrl+C to copy")
        -- Restore filtered view after a moment
        C_Timer.After(0.1, function()
            if not frame.editBox:HasFocus() then
                LazyProf:UpdateDebugWindowContent()
            end
        end)
    end)

    -- Scroll frame
    frame.scrollFrame = CreateFrame("ScrollFrame", "LazyProfDebugScrollFrame", frame, "UIPanelScrollFrameTemplate")
    frame.scrollFrame:SetPoint("TOPLEFT", 10, -35)
    frame.scrollFrame:SetPoint("BOTTOMRIGHT", -30, 40)

    -- EditBox for text (selectable, copyable)
    frame.editBox = CreateFrame("EditBox", nil, frame.scrollFrame)
    frame.editBox:SetMultiLine(true)
    frame.editBox:SetFontObject(GameFontHighlightSmall)
    frame.editBox:SetWidth(frame.scrollFrame:GetWidth())
    frame.editBox:SetAutoFocus(false)
    frame.editBox:EnableMouse(true)
    frame.editBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    frame.scrollFrame:SetScrollChild(frame.editBox)

    tinsert(UISpecialFrames, "LazyProfDebugFrame")

    -- Combat lockdown: auto-hide during combat, restore after
    self.Utils.AddCombatLockdown(frame)

    self.debugFrame = frame
end
