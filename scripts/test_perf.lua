-- scripts/test_perf.lua
--
-- Standalone Lua 5.1 unit tests for the calc-performance fixes:
--   1. LazyProf:IsDebugEnabled(category)          (Core/Init.lua)
--   2. LazyProf:ScheduleItemInfoRecalc()          (Core/Init.lua) - trailing debounce
--   3. LazyProf:OnItemInfoReceived wiring          (Core/Init.lua)
--   4. RecipeAvailability per-recalc memo          (Modules/Recipes/Availability.lua)
--   5. LazyProf:ScheduleRecalculation() / ScheduleShoppingListRefresh() /
--      ScheduleDebugWindowUpdate() (Core/Init.lua) - first-wins debounces;
--      C_Timer.After returns nothing
--   6. LazyProf:OnBagUpdate (Core/Init.lua) with the scanner loaded
--      (Modules/Inventory/Scanner.lua): a burst of bag updates is a few light
--      refreshes, never a recalculation, and reads no bag itself
--   7. Inventory:ScanAll (Modules/Inventory/Scanner.lua) builds its debug
--      lines only while debugging is on
--
-- Run from the addon root:  lua5.1 scripts/test_perf.lua
-- Not shipped: scripts/ is excluded from the package via .pkgmeta.

-- ---------------------------------------------------------------------------
-- Controllable fake clock + C_Timer
-- ---------------------------------------------------------------------------
local fakeNow = 0
local pending = {}   -- { {due=, fn=}, ... }
_G.GetTime = function() return fakeNow end
-- Like the client's C_Timer.After, returns nothing (no handle to keep).
_G.C_Timer = { After = function(delay, fn)
    if delay < 0 then delay = 0 end
    table.insert(pending, { due = fakeNow + delay, fn = fn })
end }
local function advance(dt)
    fakeNow = fakeNow + dt
    local progressed = true
    while progressed do
        progressed = false
        for i, t in ipairs(pending) do
            if t.due <= fakeNow + 1e-9 then
                table.remove(pending, i)
                t.fn()
                progressed = true
                break
            end
        end
    end
end

-- Other load-time stubs
_G.LibStub = function(_name)
    return { NewAddon = function(_self, addon, ...) return addon end }
end
_G.date = function(_fmt) return "12:00:00" end
_G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

-- ---------------------------------------------------------------------------
-- Load addon files into one shared addon table
-- ---------------------------------------------------------------------------
local addon = {}

-- Utils/Constants stubs the Cheapest strategy captures at load time.
local fmCalls = 0   -- shared with section E to count FormatMoney string-building
local function deepcopy(t)
    if type(t) ~= "table" then return t end
    local r = {}
    for k, v in pairs(t) do r[k] = deepcopy(v) end
    return r
end
addon.Constants = { SALE_LOADING_TIMEOUT = 20 }   -- as in Core/Constants.lua
addon.Utils = {
    DeepCopy = deepcopy,
    GetSkillColor = function(_skill, _range) return "orange" end,
    GetSkillUpChance = function(_eff, _range) return 0.5 end,
    SkillAfterCraft = function(skill, _range) return skill + 0.5 end,
    SnapSkill = function(skill) return skill end,
    FormatMoney = function(c) fmCalls = fmCalls + 1; return tostring(c) end,
    GetItemInfo = function(itemId) return "Item" .. tostring(itemId) end,
}

assert(loadfile("Core/Init.lua"))("LazyProf", addon)
assert(loadfile("Modules/Recipes/Availability.lua"))("LazyProf", addon)
assert(loadfile("Modules/Recipes/Cooldowns.lua"))("LazyProf", addon)
assert(loadfile("Modules/Pathfinder/Pins.lua"))("LazyProf", addon)
assert(loadfile("Modules/Pathfinder/StrategyCore.lua"))("LazyProf", addon)
assert(loadfile("Modules/Pathfinder/Strategies/Cheapest.lua"))("LazyProf", addon)
local LP = _G.LazyProf
assert(LP == addon, "Init.lua did not expose the shared addon table as _G.LazyProf")
local realRecalculate = LP.Recalculate   -- sections below replace it with counters

-- ---------------------------------------------------------------------------
-- Harness
-- ---------------------------------------------------------------------------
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
local function flush()
    advance(10)        -- drain any pending timers to a settled state
    pending = {}
    fakeNow = fakeNow + 10
end

-- ===========================================================================
-- A: IsDebugEnabled
-- ===========================================================================
section("A", function()
    check("A IsDebugEnabled exists", type(LP.IsDebugEnabled) == "function")
    LP.db = { profile = { debug = false, debugCategories = { scoring = true, pathfinder = false } } }
    check("A off when master debug off", LP:IsDebugEnabled("scoring") == false)
    LP.db.profile.debug = true
    check("A on when master + category on", LP:IsDebugEnabled("scoring") == true)
    check("A off when category disabled", LP:IsDebugEnabled("pathfinder") == false)
    check("A nil category follows master", LP:IsDebugEnabled() == true)
    LP.db = nil
    check("A safe when db missing", LP:IsDebugEnabled("scoring") == false)
end)

-- ===========================================================================
-- B: ScheduleItemInfoRecalc trailing-debounce coalescing
-- ===========================================================================
section("B", function()
    check("B ScheduleItemInfoRecalc exists", type(LP.ScheduleItemInfoRecalc) == "function")

    local recalcCount = 0
    LP.Recalculate = function(_self, _reason) recalcCount = recalcCount + 1 end

    -- B1: single arrival -> exactly one recalc after the quiet window
    flush(); recalcCount = 0
    LP:ScheduleItemInfoRecalc()
    advance(0.6)
    check("B1 single arrival -> 1 recalc", recalcCount == 1, recalcCount)

    -- B2: a burst of 20 arrivals over ~2s collapses into ONE recalc
    flush(); recalcCount = 0
    for _ = 1, 20 do LP:ScheduleItemInfoRecalc(); advance(0.1) end
    advance(0.6)  -- let the quiet window elapse after the last arrival
    check("B2 burst of 20 -> 1 recalc (was ~20)", recalcCount == 1, recalcCount)

    -- B3: a never-quiet stream still recalcs by the max-wait cap (no starvation)
    flush(); recalcCount = 0
    for _ = 1, 45 do LP:ScheduleItemInfoRecalc(); advance(0.1) end  -- 4.5s continuous
    check("B3 continuous stream still recalcs (max-wait)", recalcCount >= 1, recalcCount)
end)

-- ===========================================================================
-- C: OnItemInfoReceived drives the coalescing path (not the per-event recalc)
-- ===========================================================================
section("C", function()
    -- Reagent prices never wait for item data (no stand-in price to refine):
    -- an arrival alone schedules nothing.
    LP.PriceManager = { cache = { [123] = { price = 5 } } }
    local schedCount = 0
    local saved = LP.ScheduleItemInfoRecalc
    LP.ScheduleItemInfoRecalc = function(_self) schedCount = schedCount + 1 end

    LP:OnItemInfoReceived("e", 999, true)
    check("C item nothing waits for -> no schedule", schedCount == 0, schedCount)
    LP:OnItemInfoReceived("e", 123, true)
    check("C a priced reagent's data -> no schedule, cache kept", schedCount == 0
        and LP.PriceManager.cache[123] ~= nil, schedCount)
    LP:OnItemInfoReceived("e", 456, false)
    check("C failed item-info -> no schedule", schedCount == 0, schedCount)

    -- A crafted item a sale value is waiting for: its arrival plans again
    -- through the same coalescing path, and so does its failure (the "still
    -- loading" note has to go).
    local waited = { [700] = true, [701] = true }
    local told = {}
    LP.SaleValue = { OnItemInfo = function(_self, itemId, success)
        told[#told + 1] = tostring(itemId) .. ":" .. tostring(success)
        local was = waited[itemId] or false
        waited[itemId] = nil
        return was
    end }
    LP:OnItemInfoReceived("e", 700, true)
    check("C waited sale item -> one coalesced schedule", schedCount == 1, schedCount)
    LP:OnItemInfoReceived("e", 701, false)
    check("C waited sale item that failed -> scheduled too", schedCount == 2, schedCount)
    check("C the sale module is told the outcome", told[1] == "700:true" and told[2] == "701:false", table.concat(told, " "))
    LP:OnItemInfoReceived("e", 999, true)
    check("C unrelated item with sale values present -> no schedule", schedCount == 2, schedCount)
    check("C no list of floored items is created", LP.PriceManager.flooredItems == nil)
    -- A profit item request is not a leveling wait: the sale module does not
    -- know the item, so nothing is planned again.
    LP.SaleValue = { OnItemInfo = function() return false end }
    LP:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 8212, true)
    check("items: a profit item request plans nothing again", schedCount == 2, schedCount)
    LP.SaleValue = nil

    LP.ScheduleItemInfoRecalc = saved
end)

-- ===========================================================================
-- C2: the "still loading" note goes away by itself: one redraw when the wait
-- for crafted-item data is over, never a recalculation
-- ===========================================================================
section("C2", function()
    check("C2 ScheduleSaleLoadingRefresh exists", type(LP.ScheduleSaleLoadingRefresh) == "function")
    advance(10)   -- let timers left by the sections above run out first
    local refreshes, recalcs = 0, 0
    local savedWindow, savedRecalc = LP.GuideWindow, LP.Recalculate
    LP.GuideWindow = { Refresh = function() refreshes = refreshes + 1 end }
    LP.Recalculate = function() recalcs = recalcs + 1 end
    for _ = 1, 5 do LP:ScheduleSaleLoadingRefresh() end
    advance(19)
    check("C2 nothing before the wait is over", refreshes == 0, refreshes)
    advance(3)
    check("C2 one redraw for many requests", refreshes == 1, refreshes)
    check("C2 no recalculation", recalcs == 0, recalcs)
    advance(60)
    check("C2 and no further redraw", refreshes == 1, refreshes)
    LP:ScheduleSaleLoadingRefresh()
    advance(22)
    check("C2 a later request redraws again", refreshes == 2, refreshes)

    -- Items asked for later than the first batch have a later deadline: while
    -- any is still waiting when the redraw runs, another redraw is scheduled.
    local waitingCount = 1
    LP.SaleValue = { WaitingCount = function() return waitingCount end, OnItemInfo = function() return false end }
    LP:ScheduleSaleLoadingRefresh()
    advance(22)
    check("C2 redraw with something still waiting", refreshes == 3, refreshes)
    waitingCount = 0
    advance(22)
    check("C2 it is followed by another one", refreshes == 4, refreshes)
    advance(60)
    check("C2 and that is the last once nothing waits", refreshes == 4, refreshes)
    check("C2 still no recalculation", recalcs == 0, recalcs)
    LP.SaleValue = nil
    LP.GuideWindow, LP.Recalculate = savedWindow, savedRecalc
end)

-- ===========================================================================
-- C3: a crafted item's icon that was a question mark (its data had not
-- arrived) is drawn once the data comes: one batched redraw for the items
-- the window shows a run of, never a recalculation (row C9)
-- ===========================================================================
section("C3", function()
    check("C3 ScheduleIconRedraw exists", type(LP.ScheduleIconRedraw) == "function")
    flush()
    local refreshes, recalcs, scheduledRecalcs = 0, 0, 0
    local waiting = { [9001] = true, [9002] = true }
    local savedWindow, savedRecalc, savedSched = LP.GuideWindow, LP.Recalculate, LP.ScheduleItemInfoRecalc
    LP.GuideWindow = {
        Refresh = function() refreshes = refreshes + 1 end,
        WaitsForIcon = function(_, itemId) return waiting[itemId] == true end,
    }
    LP.Recalculate = function() recalcs = recalcs + 1 end
    LP.PriceManager = { cache = {} }

    -- The wiring: only items the window waits for, and only when loaded.
    local redraws = 0
    local savedRedraw = LP.ScheduleIconRedraw
    LP.ScheduleIconRedraw = function() redraws = redraws + 1 end
    LP.ScheduleItemInfoRecalc = function() scheduledRecalcs = scheduledRecalcs + 1 end
    LP:OnItemInfoReceived("e", 12345, true)
    check("C3 an item no run waits for -> nothing", redraws == 0 and scheduledRecalcs == 0, redraws)
    LP:OnItemInfoReceived("e", 9001, false)
    check("C3 a failed load -> nothing (the icon stays a question mark)", redraws == 0, redraws)
    LP:OnItemInfoReceived("e", 9001, true)
    check("C3 a waited item -> one redraw scheduled", redraws == 1, redraws)
    check("C3 and no recalculation scheduled", scheduledRecalcs == 0, scheduledRecalcs)
    -- An item that plans again anyway (a crafted item a sale value waited
    -- for) needs no redraw of its own: the recalculation draws the window.
    LP.SaleValue = { OnItemInfo = function(_, itemId) return itemId == 9002 end }
    LP:OnItemInfoReceived("e", 9002, true)
    check("C3 an item that plans again -> the recalculation only", scheduledRecalcs == 1 and redraws == 1,
        tostring(scheduledRecalcs) .. "/" .. tostring(redraws))
    LP.SaleValue = nil
    LP.ScheduleIconRedraw = savedRedraw
    LP.ScheduleItemInfoRecalc = savedSched

    -- The batching: a stream of arrivals is one redraw after it goes quiet,
    -- and a stream that never does is still drawn by the cap.
    flush(); refreshes = 0
    LP:ScheduleIconRedraw()
    advance(0.6)
    check("C3 one arrival -> one redraw", refreshes == 1, refreshes)
    flush(); refreshes = 0
    for _ = 1, 20 do LP:ScheduleIconRedraw(); advance(0.1) end
    advance(0.6)
    check("C3 a burst of 20 -> one redraw", refreshes == 1, refreshes)
    flush(); refreshes = 0
    for _ = 1, 45 do LP:ScheduleIconRedraw(); advance(0.1) end
    check("C3 a stream that never goes quiet is still drawn", refreshes >= 1, refreshes)
    flush()
    check("C3 never a recalculation", recalcs == 0, recalcs)
    LP.GuideWindow, LP.Recalculate = savedWindow, savedRecalc
end)

-- ===========================================================================
-- D: RecipeAvailability per-recalc memo
-- ===========================================================================
section("D", function()
    local Av = LP.RecipeAvailability
    check("D BeginRecalc exists", type(Av.BeginRecalc) == "function")
    check("D EndRecalc exists", type(Av.EndRecalc) == "function")
    check("D IsRecipeAvailableUncached exists", type(Av.IsRecipeAvailableUncached) == "function")

    local underlying = 0
    Av.IsRecipeAvailableUncached = function(_self, _recipe)
        underlying = underlying + 1
        return true, { type = "test" }
    end

    local r1 = { id = 111 }
    Av:BeginRecalc()
    local a1 = Av:IsRecipeAvailable(r1)
    local a2 = Av:IsRecipeAvailable(r1)  -- same id -> served from memo
    check("D memo: underlying called once per id", underlying == 1, underlying)
    check("D memo returns correct value", a1 == true and a2 == true)

    Av:EndRecalc()
    Av:IsRecipeAvailable(r1)             -- memo disabled outside a recalc
    check("D uncached outside recalc", underlying == 2, underlying)

    underlying = 0
    Av:BeginRecalc()
    Av:IsRecipeAvailable(r1)
    Av:IsRecipeAvailable({ id = 222 })
    Av:IsRecipeAvailable(r1)
    check("D per-recalc: 2 unique ids -> 2 underlying calls", underlying == 2, underlying)
    Av:EndRecalc()
end)

-- ===========================================================================
-- E: hot debug blocks build NO strings when debug is off (Fix 3b)
-- ===========================================================================
section("E", function()
    local cheapest = LP.PathfinderStrategies and LP.PathfinderStrategies.cheapest
    check("E cheapest strategy loaded", type(cheapest) == "table")

    local recipes = {}
    for i = 1, 3 do
        recipes[i] = {
            id = i, name = "R" .. i, learned = true,
            skillRequired = 1,
            skillRange = { orange = 1, yellow = 20, green = 40, gray = 60 },
            reagents = { { itemId = 1, count = 1, name = "Mat" } },
        }
    end
    local prices = { [1] = 100 }

    LP.db = { profile = { debug = false, strategy = "cheapest",
        includeGreenRecipes = true, suggestUnlearnedRecipes = false,
        debugCategories = { scoring = false, pathfinder = false } } }

    fmCalls = 0
    local pathOff = cheapest:Calculate(1, 5, recipes, {}, prices, 0, {})
    check("E debug OFF: a path is still produced", type(pathOff) == "table" and #pathOff > 0,
        pathOff and #pathOff)
    check("E debug OFF: zero FormatMoney from top-10 logging", fmCalls == 0, fmCalls)

    LP.db.profile.debug = true
    LP.db.profile.debugCategories.scoring = true
    fmCalls = 0
    cheapest:Calculate(1, 5, recipes, {}, prices, 0, {})
    check("E debug ON: top-10 logging builds FormatMoney strings", fmCalls > 0, fmCalls)
end)

-- ===========================================================================
-- F: ScheduleRecalculation coalesces a burst into one recalc
-- ===========================================================================
section("F", function()
    local recalcs = {}
    LP.Recalculate = function(_self, reason) recalcs[#recalcs + 1] = reason end

    flush(); recalcs = {}
    -- A Forever first open: show + data-source change + list updates.
    LP:ScheduleRecalculation("trade skill opened")
    LP:ScheduleRecalculation("skill changed")
    LP:ScheduleRecalculation("skill changed")
    advance(0.6)
    check("F1 three schedules within the delay -> 1 recalc", #recalcs == 1, #recalcs)
    check("F1 the first reason is kept", recalcs[1] == "trade skill opened", recalcs[1])

    LP:ScheduleRecalculation("later")
    advance(0.6)
    check("F2 a schedule after the recalc ran -> one more", #recalcs == 2 and recalcs[2] == "later", #recalcs)
end)

-- ===========================================================================
-- G: ScheduleShoppingListRefresh coalesces a burst into one refresh
-- ===========================================================================
section("G", function()
    local refreshes = 0
    LP.RefreshShoppingList = function(_self) refreshes = refreshes + 1 end

    flush(); refreshes = 0
    for _ = 1, 5 do LP:ScheduleShoppingListRefresh() end   -- BAG_UPDATE burst while crafting
    advance(0.4)
    check("G1 five schedules within the delay -> 1 refresh", refreshes == 1, refreshes)

    LP:ScheduleShoppingListRefresh()
    advance(0.4)
    check("G2 a schedule after the refresh ran -> one more", refreshes == 2, refreshes)
end)

-- ===========================================================================
-- H: ScheduleDebugWindowUpdate coalesces a burst of log lines into one redraw
-- ===========================================================================
section("H", function()
    local redraws = 0
    LP.debugFrame = { IsShown = function() return true end }
    LP.UpdateDebugWindowContent = function(_self) redraws = redraws + 1 end

    flush(); redraws = 0
    for _ = 1, 50 do LP:ScheduleDebugWindowUpdate() end   -- one recalculation's debug lines
    advance(0.3)
    check("H1 fifty schedules within the delay -> 1 redraw", redraws == 1, redraws)

    LP:ScheduleDebugWindowUpdate()
    advance(0.3)
    check("H2 a schedule after the redraw ran -> one more", redraws == 2, redraws)
    LP.debugFrame = nil
end)

-- ===========================================================================
-- I: closing the auction house drops the price cache (a scan just happened)
-- ===========================================================================
section("I", function()
    check("I handler exists", type(LP.OnAuctionHouseClosed) == "function")
    local clears, recalcs, open = {}, {}, true
    local savedPM, savedClient = LP.PriceManager, LP.Client
    LP.PriceManager = { OnAuctionHouseVisited = function() clears[#clears + 1] = true end }
    LP.Client = { IsOpen = function() return open end }
    LP.Recalculate = function(_self, reason) recalcs[#recalcs + 1] = reason end

    flush(); recalcs = {}
    -- The close event may fire twice per close.
    LP:OnAuctionHouseClosed()
    LP:OnAuctionHouseClosed()
    advance(0.6)
    check("I visit noted on each close", #clears == 2, #clears)
    check("I profession window open: one recalc", #recalcs == 1 and recalcs[1] == "auction house closed",
        #recalcs .. " " .. tostring(recalcs[1]))

    flush(); clears, recalcs, open = {}, {}, false
    LP:OnAuctionHouseClosed()
    advance(0.6)
    check("I window closed: visit noted, no recalc", #clears == 1 and #recalcs == 0, #recalcs)
    LP.PriceManager, LP.Client = savedPM, savedClient
end)

-- ===========================================================================
-- J: a burst of bag updates (batch crafting) with the scanner loaded: light
-- refreshes only, no recalculation, no bag read by the update itself
-- ===========================================================================
section("J", function()
    assert(loadfile("Modules/Inventory/Scanner.lua"))("LazyProf", LP)
    local savedClient, savedDb = LP.Client, LP.db
    local bagReads = 0
    LP.db = { profile = { includeBankItems = true, includeAltCharacters = true }, char = {}, global = {} }
    LP.Client = {
        IsOpen = function() return true end,
        BagContents = function() bagReads = bagReads + 1; return { [1] = 1 } end,
        IsSelfFoundCharacter = function() return false end,
    }
    _G.Syndicator = nil
    local recalcs, refreshes = 0, 0
    LP.Recalculate = function() recalcs = recalcs + 1 end
    LP.RefreshShoppingList = function() refreshes = refreshes + 1 end
    LP.MerchantPanel = nil
    LP.GuideWindow = nil

    flush(); recalcs, refreshes, bagReads = 0, 0, 0
    for _ = 1, 40 do                      -- forty crafts' worth of bag updates within a second
        LP:OnBagUpdate("BAG_UPDATE", 0)
        LP:OnBagUpdate("BAG_UPDATE", 1)
        advance(0.02)
    end
    advance(3)
    check("J no bag read by the updates themselves", bagReads == 0, bagReads)
    check("J light refreshes only (debounced)", refreshes >= 1 and refreshes <= 4, refreshes)
    check("J no recalculation", recalcs == 0, recalcs)
    check("J nothing is saved", LP.db.global.stock == nil)
    flush()
    LP.Client, LP.db = savedClient, savedDb
end)

-- ===========================================================================
-- K: a stock scan builds no debug lines while debugging is off. A scan runs
-- for every calculation and up to three times a second while crafting;
-- counting each source's items and formatting a line per source is work for
-- the debug log only.
-- ===========================================================================
section("K", function()
    local Inventory = LP.Inventory                       -- loaded in J
    check("K the scanner is loaded", type(Inventory) == "table" and type(Inventory.ScanAll) == "function")
    local savedClient, savedDb, savedDebug = LP.Client, LP.db, LP.Debug
    LP.db = { profile = { debug = false, debugCategories = { pathfinder = true },
                          includeBankItems = true, includeAltCharacters = true, includeGuildBank = true },
              char = {}, global = {} }
    LP.Client = {
        IsOpen = function() return true end,
        BagContents = function() return { [1] = 1, [2] = 5 } end,
        IsSelfFoundCharacter = function() return false end,
    }
    local function slots(itemId, count) return { { itemID = itemId, itemCount = count } } end
    local syndicator = { API = {
        GetCurrentCharacter = function() return "Perf-Realm" end,
        GetAllCharacters = function() return { "Perf-Realm", "Alt-Realm" } end,
        GetByCharacterFullName = function(name)
            local details = { faction = "Horde", realmNormalized = "Realm" }
            if name == "Alt-Realm" then return { details = details, bags = { slots(1, 7) }, bank = { slots(3, 2) } } end
            return { details = details, bank = { slots(1, 3) }, mail = slots(2, 1), auctions = {} }
        end,
        GetCurrentGuild = function() return "Guild-Realm" end,
        GetByGuildFullName = function() return { bank = { { isViewable = true, slots = slots(1, 50) } } } end,
    } }

    -- Every line handed to the debug log, and every string.format call made on the way.
    local messages, formats = {}, 0
    LP.Debug = function(_self, _category, message) messages[#messages + 1] = tostring(message) end
    local realFormat = string.format
    local function scan()
        messages, formats = {}, 0
        Inventory:InvalidateCache()
        string.format = function(...)
            formats = formats + 1
            return realFormat(...)
        end
        local ok, combined = pcall(Inventory.ScanAll, Inventory)
        string.format = realFormat
        return ok, combined
    end
    local function logged(text)
        for _, message in ipairs(messages) do
            if message == text then return true end
        end
        return false
    end

    _G.Syndicator = nil
    local ok, combined = scan()
    check("K debug OFF, bags only: the scan works", ok and type(combined) == "table" and combined[2] == 5, combined)
    check("K debug OFF, bags only: nothing is formatted", formats == 0, formats)
    check("K debug OFF, bags only: nothing is handed to the debug log", #messages == 0, messages[1])
    _G.Syndicator = syndicator
    ok, combined = scan()
    check("K debug OFF, Syndicator: the scan works", ok and type(combined) == "table" and combined[1] == 1 + 3 + 7 + 50, combined)
    check("K debug OFF, Syndicator: nothing is formatted", formats == 0, formats)
    check("K debug OFF, Syndicator: nothing is handed to the debug log", #messages == 0, messages[1])
    LP.db.profile.includeBankItems, LP.db.profile.includeAltCharacters, LP.db.profile.includeGuildBank = false, false, false
    scan()
    check("K debug OFF, Syndicator, every source switched off: nothing is formatted or logged either",
        formats == 0 and #messages == 0, messages[1])
    LP.db.profile.includeBankItems, LP.db.profile.includeAltCharacters, LP.db.profile.includeGuildBank = true, true, true

    -- Switched on, the lines are there as before.
    LP.db.profile.debug = true
    ok, combined = scan()
    check("K debug ON, Syndicator: the same counts", ok and combined[1] == 1 + 3 + 7 + 50, combined)
    check("K debug ON, Syndicator: the bags line", logged("Inventory scan: 2 unique items in bags"), table.concat(messages, " | "))
    check("K debug ON, Syndicator: a line per source", logged("Inventory scan: 1 unique items in bank")
        and logged("Inventory scan: 1 unique items in mail") and logged("Inventory scan: 0 unique items in auctions"),
        table.concat(messages, " | "))
    check("K debug ON, Syndicator: the alts and the guild bank", logged("Inventory scan: 1 unique items from alts")
        and logged("Inventory scan: 1 unique items in guild bank"), table.concat(messages, " | "))
    check("K debug ON: the lines are formatted", formats >= 5, formats)
    LP.db.profile.includeBankItems, LP.db.profile.includeAltCharacters, LP.db.profile.includeGuildBank = false, false, false
    scan()
    check("K debug ON, Syndicator: what is switched off is said", logged("Inventory scan: bank disabled")
        and logged("Inventory scan: alts not counted") and logged("Inventory scan: guild bank disabled"),
        table.concat(messages, " | "))
    LP.db.profile.includeBankItems, LP.db.profile.includeAltCharacters, LP.db.profile.includeGuildBank = true, true, true
    _G.Syndicator = nil
    scan()
    check("K debug ON, bags only: the bags line", logged("Inventory scan: 2 unique items in bags"), table.concat(messages, " | "))
    check("K debug ON, bags only: says why nothing else counts", logged("Inventory scan: bags only (Syndicator is not installed)"),
        table.concat(messages, " | "))

    -- The category decides too.
    LP.db.profile.debugCategories.pathfinder = false
    _G.Syndicator = syndicator
    scan()
    check("K debug ON but the category off: nothing is formatted or logged", formats == 0 and #messages == 0, formats)

    _G.Syndicator = nil
    Inventory:InvalidateCache()
    LP.Client, LP.db, LP.Debug = savedClient, savedDb, savedDebug
end)

-- ===========================================================================
-- R: a calculation refused for a missing requirement shows its notice, not
-- the "no recipe data" one, and drops the path shown before
-- ===========================================================================
section("R", function()
    assert(loadfile("Modules/Guide/Text.lua"))("LazyProf", LP)
    local savedPF, savedClient, savedWindow, savedArrow = LP.Pathfinder, LP.Client, LP.GuideWindow, LP.ArrowManager
    local savedInventory, savedNoData = LP.Inventory, LP.ShowNoDataNotice
    local shown, noData, hidden = {}, 0, 0
    LP.Inventory = nil
    LP.ArrowManager = nil
    LP.Pathfinder = {
        currentPath = { steps = {} },
        Calculate = function() return nil, "selfFound" end,
    }
    LP.Client = { IsOpen = function() return true end, GetLine = function() return "cooking", 100 end }
    local dropped = 0
    LP.GuideWindow = {
        ShowRequirementNotice = function(_, text) shown[#shown + 1] = text end,
        DropShoppingPath = function() dropped = dropped + 1 end,
        HideLive = function() hidden = hidden + 1 end,
        RefreshPlanning = function() end,
    }
    LP.ShowNoDataNotice = function() noData = noData + 1 end
    local savedPM, expired = LP.PriceManager, 0
    LP.PriceManager = { ExpireUnpriced = function() expired = expired + 1 end }
    LP.unpricedExpired = nil
    LP.Recalculate = realRecalculate
    LP:Recalculate("test")
    check("R the first full recalculation expires cached no-prices", expired == 1, expired)
    LP:Recalculate("test")
    check("R only once", expired == 1, expired)
    LP.PriceManager = savedPM
    shown, hidden = {}, 0
    LP.Pathfinder.currentPath = { steps = {} }
    LP:Recalculate("test")
    check("R the Self-Found notice is passed on", shown[1] == "LazyProf plans with auction house prices, so it does not plan for Self-Found characters.",
        shown[1])
    check("R the old path is dropped", LP.Pathfinder.currentPath == nil)
    check("R the live view was hidden first", hidden == 1, hidden)
    check("R no 'no recipe data' notice", noData == 0, noData)
    -- No notice key: the old behaviour.
    LP.Pathfinder.Calculate = function() return nil end
    LP:Recalculate("test")
    check("R no key: the 'no recipe data' notice", noData == 1 and #shown == 1, noData)
    -- Profession window closed: no notice.
    LP.Pathfinder.Calculate = function() return nil, "noAddon" end
    LP.Client.IsOpen = function() return false end
    LP:Recalculate("test")
    check("R window closed: nothing shown", #shown == 1, #shown)
    check("R window closed: the merchant's path is dropped all the same", dropped == 1, dropped)
    LP.Pathfinder, LP.Client, LP.GuideWindow, LP.ArrowManager = savedPF, savedClient, savedWindow, savedArrow
    LP.Inventory, LP.ShowNoDataNotice = savedInventory, savedNoData
end)

print(string.format("\n%d/%d checks passed", total - failures, total))
os.exit(failures == 0 and 0 or 1)
