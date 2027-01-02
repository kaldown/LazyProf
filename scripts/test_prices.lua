-- scripts/test_prices.lua
--
-- Modules/Pricing: where each reagent price comes from. PriceManager records
-- the source of every price (vendor, TSM and which TSM value, Auctionator and
-- how many days ago it last saw the item, or no price at all - never a
-- stand-in such as the vendor sell value or a placeholder copper),
-- summarizes a path's reagents (auction prices too old, reagents still without
-- a price) and dumps everything for /lp diag prices.
--
-- Run from the addon root:  lua5.1 scripts/test_prices.lua
-- Not shipped: scripts/ is excluded from the package via .pkgmeta.

package.path = "./?.lua;" .. package.path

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

string.trim = string.trim or function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

-- ===========================================================================
-- Stubs: TSM_API, Auctionator.API.v1, the client's item info, the clock.
-- ===========================================================================
local now = 1000
_G.time = function() return now end

-- TSM values by price source key, then item string.
local tsmValues
local function resetTsm()
    tsmValues = {
        DBRecent = { ["i:2589"] = 120, ["i:2770"] = 50 },
        DBMarket = { ["i:2589"] = 130, ["i:2592"] = 400 },
        DBMinBuyout = { ["i:5000"] = 1000 },
        vendorbuy = { ["i:2320"] = 10 },
    }
end
resetTsm()
local function installTsm()
    _G.TSM_API = {
        GetCustomPriceValue = function(source, itemString)
            return (tsmValues[source] or {})[itemString]
        end,
    }
end

local auctionatorPrices, auctionatorAges
local function resetAuctionator()
    auctionatorPrices = { [2589] = 125, [2592] = 900, [4306] = 300, [2770] = 45, [2320] = 15, [5000] = 800 }
    auctionatorAges = { [2589] = 1, [2592] = 1, [4306] = 5, [2770] = 0, [2320] = 0, [5000] = 0 }
end
resetAuctionator()
local function installAuctionator(withAge)
    local api = {
        GetAuctionPriceByItemID = function(caller, itemId)
            assert(caller == "LazyProf", "caller id")
            return auctionatorPrices[itemId]
        end,
        GetVendorPriceByItemID = function() return nil end,
    }
    if withAge then
        api.GetAuctionAgeByItemID = function(caller, itemId)
            assert(caller == "LazyProf", "caller id")
            return auctionatorAges[itemId]
        end
    end
    _G.Auctionator = { API = { v1 = api } }
end

local itemNames = { [2589] = "Linen Cloth", [2592] = "Wool Cloth", [2320] = "Coarse Thread",
                    [4306] = "Silk Cloth", [2996] = "Bolt of Linen Cloth", [8888] = "Unsellable Thing",
                    [2770] = "Copper Ore", [5000] = "Pattern: Test" }
local sellPrices = { [2589] = 13, [2592] = 33, [2320] = 2, [4306] = 150, [2996] = 40, [8888] = 0, [2770] = 5,
                     [5000] = 100 }

local function loadPricing(opts)
    opts = opts or {}
    _G.TSM_API = nil
    _G.Auctionator = nil
    if opts.tsm ~= false then installTsm() end
    if opts.auctionator ~= false then installAuctionator(opts.age ~= false) end
    local addon = {}
    function addon:Debug() end
    function addon:Print() end
    addon.db = {
        profile = {
            priceSourcePriority = opts.priority or { "tsm", "auctionator", "scanner" },
            tsmPriceSource = "DBRecent",
        },
        char = {},
    }
    addon.Client = {
        GetItemInfo = function(_self, itemId)
            if opts.uncached and opts.uncached[itemId] then return nil end
            local name = itemNames[itemId]
            if not name then return nil end
            return name, nil, 1, 1, 1, "Trade Goods", "Cloth", 20, "", "icon", sellPrices[itemId]
        end,
    }
    assert(loadfile("Core/Constants.lua"))("LazyProf", addon)
    assert(loadfile("Core/Utils.lua"))("LazyProf", addon)
    for _, f in ipairs({ "TSM", "Auctionator", "Vendor" }) do
        assert(loadfile("Modules/Pricing/Providers/" .. f .. ".lua"))("LazyProf", addon)
    end
    assert(loadfile("Modules/Pricing/PriceManager.lua"))("LazyProf", addon)
    assert(loadfile("Modules/Recipes/Availability.lua"))("LazyProf", addon)
    assert(loadfile("Modules/Recipes/Cooldowns.lua"))("LazyProf", addon)
    addon.PriceManager:Initialize()
    return addon
end

-- ===========================================================================
-- Market-only prices (what a crafted item sells for at auction)
-- ===========================================================================
section("market price", function()
    local p = "market price: "
    local addon = loadPricing()
    local pm = addon.PriceManager
    check(p .. "the first market source in the configured order", pm:MarketPrice(2589) == 120, pm:MarketPrice(2589))
    check(p .. "an item a vendor sells has no market price here (2320: vendor 10, auction 15)",
        pm:MarketPrice(2320) == nil, pm:MarketPrice(2320))
    check(p .. "no market data: nil, not the sell estimate", pm:MarketPrice(2996) == nil, pm:MarketPrice(2996))
    check(p .. "unknown item: nil, not the floor", pm:MarketPrice(424242) == nil)
    check(p .. "nothing is cached by it", pm.cache[2589] == nil and pm.cache[2996] == nil)

    -- Kept for as long as the reagent prices are: the sources are not asked
    -- again for every calculation.
    tsmValues.DBRecent["i:2589"] = 777
    check(p .. "a second lookup does not ask the sources again", pm:MarketPrice(2589) == 120, pm:MarketPrice(2589))
    check(p .. "an item without a market price is remembered as such", pm:MarketPrice(2996) == nil)
    now = now + 301
    check(p .. "after the cache time it is read again", pm:MarketPrice(2589) == 777, pm:MarketPrice(2589))
    now = 1000
    resetTsm()

    -- A fresh Auctionator price (seen today, auction house visited) wins,
    -- and leaving the auction house expires what was kept.
    check(p .. "before the visit: the configured order", pm:MarketPrice(2770) == 50, pm:MarketPrice(2770))
    pm:OnAuctionHouseVisited()
    check(p .. "a fresh scan wins over the configured order", pm:MarketPrice(2770) == 45, pm:MarketPrice(2770))

    -- It also says how old the price is, when its source knows (Auctionator).
    addon = loadPricing({ tsm = false })
    local price, age = addon.PriceManager:MarketPrice(4306)
    check(p .. "an Auctionator price comes with its age", age == 5, tostring(price) .. " " .. tostring(age))
    price, age = addon.PriceManager:MarketPrice(4306)
    check(p .. "and keeps it when cached", age == 5, tostring(age))
    addon = loadPricing()
    price, age = addon.PriceManager:MarketPrice(2589)
    check(p .. "a TSM price has no age", price == 120 and age == nil, tostring(price) .. " " .. tostring(age))

    addon = loadPricing({ tsm = false, auctionator = false })
    check(p .. "no auction addon: nil", addon.PriceManager:MarketPrice(2589) == nil)

    local real = addon.PriceManager.IsRealSource
    check(p .. "a vendor buy price is a real price", real({ source = "Vendor" }) == true)
    check(p .. "so are TSM and Auctionator prices", real({ source = "TSM" }) == true and real({ source = "Auctionator" }) == true)
    check(p .. "no stand-in source counts as real", real({ source = "none" }) == false)
    check(p .. "nor nothing", real(nil) == false)
end)

-- ===========================================================================
-- Where a price came from
-- ===========================================================================
section("provenance", function()
    local p = "provenance: "
    local addon = loadPricing()
    local pm = addon.PriceManager

    local info = pm:GetPriceInfo(2589)
    check(p .. "TSM price with the value that answered", info.price == 120 and info.source == "TSM"
        and info.detail == "DBRecent", info.source .. " " .. tostring(info.detail))
    check(p .. "GetPrice keeps its two returns", select(1, pm:GetPrice(2589)) == 120
        and select(2, pm:GetPrice(2589)) == "TSM")

    info = pm:GetPriceInfo(5000)
    check(p .. "TSM fallback value is named", info.price == 1000 and info.detail == "DBMinBuyout",
        tostring(info.detail))

    info = pm:GetPriceInfo(2320)
    check(p .. "vendor price names who recorded it", info.price == 10 and info.source == "Vendor"
        and info.detail == "TSM", tostring(info.detail))

    info = pm:GetPriceInfo(4306)
    check(p .. "Auctionator price carries its age in days", info.price == 300
        and info.source == "Auctionator" and info.ageDays == 5, tostring(info.ageDays))

    info = pm:GetPriceInfo(2589)
    check(p .. "read time recorded", info.timestamp == now)
    now = now + 10
    check(p .. "cached within the TTL", pm:GetPriceInfo(2589).timestamp == 1000)
    now = now + 400
    check(p .. "re-read after the TTL", pm:GetPriceInfo(2589).timestamp == now)

    info = pm:GetPriceInfo(2996)
    check(p .. "no market price: no price, not the sell value", info.price == nil and info.source == "none",
        tostring(info.price) .. " " .. tostring(info.source))
    check(p .. "no price is cached like a price", pm.cache[2996] ~= nil and pm.cache[2996].source == "none")
    -- A cached "none" is not asked of the sources again within the TTL.
    local asked = 0
    local savedProviders = pm.providers
    pm.providers = { { name = "TSM", GetPrice = function() asked = asked + 1 return nil end } }
    now = now + 10
    pm:GetPriceInfo(2996)
    check(p .. "within the TTL no source is asked again", asked == 0, asked)
    now = now + 400
    pm:GetPriceInfo(2996)
    check(p .. "after the TTL the sources are asked again", asked == 1, asked)
    -- An auction house visit expires it like any other entry.
    pm:GetPriceInfo(2996)
    check(p .. "and then cached again", asked == 1, asked)
    pm:OnAuctionHouseVisited()
    pm:GetPriceInfo(2996)
    check(p .. "an auction house visit expires a cached no-price", asked == 2, asked)
    pm.providers = savedProviders
    pm.auctionHouseVisited = false
    now = 1000
end)

-- ===========================================================================
-- What can be bought now, against what an addon merely remembers: an Auctionator price of
-- PRICE_STALE_DAYS or more, and a TSM average of an item nobody lists.
-- ===========================================================================
section("old prices", function()
    local p = "old prices: "
    local addon = loadPricing()
    local pm = addon.PriceManager
    -- 2592 has no TSM listing, only DBMarket; Auctionator saw it a day ago.
    local info = pm:GetPriceInfo(2592)
    check(p .. "a listing Auctionator saw comes before an average of an unlisted item",
        info.price == 900 and info.source == "Auctionator" and not info.old, tostring(info.price) .. " " .. tostring(info.detail))
    check(p .. "for what a craft sells for as well", pm:MarketPrice(2592) == 900, pm:MarketPrice(2592))
    auctionatorPrices[2592] = nil
    pm.cache, pm.marketCache = {}, {}
    info = pm:GetPriceInfo(2592)
    check(p .. "nothing else known: the average, marked", info.price == 400 and info.detail == "DBMarket" and info.old == true)
    check(p .. "described as what it is", pm.DescribeSource(info) == "TSM DBMarket, not listed now", pm.DescribeSource(info))
    check(p .. "nobody pays an average: no sale price", pm:MarketPrice(2592) == nil, pm:MarketPrice(2592))
    -- An average the player chose as the source, of an item that is listed.
    addon.db.profile.tsmPriceSource = "DBMarket"
    tsmValues.DBMinBuyout["i:2592"] = 380
    pm.cache, pm.marketCache = {}, {}
    info = pm:GetPriceInfo(2592)
    check(p .. "the player's own choice of an average holds for a listed item", info.price == 400 and not info.old)
    check(p .. "and is what it sells for", pm:MarketPrice(2592) == 400)
    resetTsm()
    resetAuctionator()
    addon.db.profile.tsmPriceSource = "DBRecent"

    check(p .. "an Auctionator price of 5 days is old", pm:GetPriceInfo(4306).old == true)
    auctionatorAges[4306] = 2
    pm.cache = {}
    check(p .. "one of 2 days is not", not pm:GetPriceInfo(4306).old)
    auctionatorAges[4306] = 5
    pm.cache = {}
    check(p .. "a vendor's never is", not pm:GetPriceInfo(2320).old)

    -- What the planner is told: the old ones, as long as there is a current one to hold them against.
    local old = pm:OldPrices({ 2589, 2320, 4306, 2996 })
    check(p .. "the planner is told which", old and old[4306] == true and not old[2589] and not old[2320] and not old[2996])
    check(p .. "every auction price old: none stands out", pm:OldPrices({ 2320, 4306, 2996 }) == nil)
    check(p .. "none old: nothing", pm:OldPrices({ 2589, 2320 }) == nil)
    resetAuctionator()
    addon = loadPricing({ tsm = false, age = false })
    check(p .. "an Auctionator that does not tell ages: not called old", not addon.PriceManager:GetPriceInfo(4306).old)
end)

-- A "none" cached before the auction addons had their data (at login) is
-- expired once, at the first full recalculation: the next lookup asks the
-- sources again. Prices stay cached.
section("expire no-price entries", function()
    local p = "expire no-price: "
    local addon = loadPricing()
    local pm = addon.PriceManager
    pm.cache[1] = { price = nil, source = "none", timestamp = now }
    pm.cache[2] = { price = 50, source = "TSM", timestamp = now }
    pm:ExpireUnpriced()
    check(p .. "the no-price entry expires", pm.cache[1].timestamp == 0)
    check(p .. "a price stays", pm.cache[2].timestamp == now)
end)

section("no price yet", function()
    local p = "no price: "
    local addon = loadPricing({ uncached = { [7777] = true } })
    local pm = addon.PriceManager
    local info = pm:GetPriceInfo(7777)
    check(p .. "uncached item: no price, not the floor", info.price == nil and info.source == "none",
        tostring(info.price) .. " " .. tostring(info.source))
    check(p .. "cached as no price", pm.cache[7777] and pm.cache[7777].source == "none")
    check(p .. "no list of floored items", pm.flooredItems == nil)

    info = pm:GetPriceInfo(8888)
    check(p .. "loaded item without a sell value: no price", info.price == nil and info.source == "none")
    pm:GetPriceInfo(2589)
    pm:GetPriceInfo(2996)
    check(p .. "still no list of floored items", pm.flooredItems == nil)
    check(p .. "no setting for a sell-value estimate", addon.db.profile.useVendorSellFallback == nil)
end)

section("auctionator without the age call", function()
    local addon = loadPricing({ tsm = false, age = false })
    local info = addon.PriceManager:GetPriceInfo(4306)
    check("age: missing age call leaves the age unknown", info.source == "Auctionator"
        and info.price == 300 and info.ageDays == nil)
    addon = loadPricing({ tsm = false })
    auctionatorAges[4306] = nil
    info = addon.PriceManager:GetPriceInfo(4306)
    resetAuctionator()
    check("age: age call without data leaves the age unknown", info.source == "Auctionator"
        and info.price == 300 and info.ageDays == nil)
    check("age: undated price is not stale", addon.PriceManager:PathSummary(
        { steps = { { recipe = { reagents = { { itemId = 4306 } } } } } }).stale == 0)
end)

-- ===========================================================================
-- A price from an auction scan made today beats the configured order
-- ===========================================================================
section("fresh scan", function()
    local p = "fresh: "
    local addon = loadPricing()
    local pm = addon.PriceManager
    check(p .. "fresh age is 0 days", addon.Constants.AUCTION_FRESH_DAYS == 0,
        tostring(addon.Constants.AUCTION_FRESH_DAYS))

    local info = pm:GetPriceInfo(2770)
    check(p .. "no auction house visit this session: TSM first", info.source == "TSM" and info.price == 50,
        info.source .. " " .. tostring(info.price))
    pm:OnAuctionHouseVisited()
    info = pm:GetPriceInfo(2770)
    check(p .. "Auctionator seen today beats TSM", info.source == "Auctionator" and info.price == 45
        and info.ageDays == 0, info.source .. " " .. tostring(info.price))
    info = pm:GetPriceInfo(2589)
    check(p .. "Auctionator seen yesterday does not", info.source == "TSM" and info.price == 120,
        info.source .. " " .. tostring(info.price))
    info = pm:GetPriceInfo(2320)
    check(p .. "vendor price still comes first", info.source == "Vendor" and info.price == 10,
        info.source .. " " .. tostring(info.price))

    addon = loadPricing({ age = false })
    addon.PriceManager:OnAuctionHouseVisited()
    info = addon.PriceManager:GetPriceInfo(2770)
    check(p .. "without the age call the order holds", info.source == "TSM" and info.price == 50,
        info.source .. " " .. tostring(info.price))

    addon = loadPricing()
    addon.PriceManager:OnAuctionHouseVisited()
    auctionatorPrices[2770] = nil
    info = addon.PriceManager:GetPriceInfo(2770)
    resetAuctionator()
    check(p .. "an age without a price falls through to TSM", info.source == "TSM" and info.price == 50,
        info.source .. " " .. tostring(info.price))

    addon = loadPricing({ priority = { "auctionator", "tsm" } })
    info = addon.PriceManager:GetPriceInfo(2589)
    check(p .. "Auctionator first in the order: any age", info.source == "Auctionator" and info.price == 125,
        info.source .. " " .. tostring(info.price))

    -- Recipe items bought from the auction house follow the same rule.
    addon = loadPricing()
    local Av = addon.RecipeAvailability
    local price, source = Av:GetAHPrice(5000)
    check(p .. "recipe item: no visit this session: TSM first", price == 1000 and source == "TSM",
        tostring(price) .. " " .. tostring(source))
    addon.PriceManager:OnAuctionHouseVisited()
    price, source = Av:GetAHPrice(5000)
    check(p .. "recipe item: Auctionator today beats TSM min buyout", price == 800 and source == "Auctionator",
        tostring(price) .. " " .. tostring(source))
    auctionatorAges[5000] = 2
    price, source = Av:GetAHPrice(5000)
    check(p .. "recipe item: older Auctionator price does not", price == 1000 and source == "TSM",
        tostring(price) .. " " .. tostring(source))
    resetAuctionator()
    addon = loadPricing({ age = false })
    addon.PriceManager:OnAuctionHouseVisited()
    price, source = addon.RecipeAvailability:GetAHPrice(5000)
    check(p .. "recipe item: without the age call TSM first", price == 1000 and source == "TSM",
        tostring(price) .. " " .. tostring(source))

    -- Without TSM the last fallback is Auctionator, and only a recent price
    -- counts: a pattern seen weeks ago is not buyable now.
    local ageDays
    addon = loadPricing({ tsm = false })
    auctionatorAges[5000] = 2
    price, source, ageDays = addon.RecipeAvailability:GetAHPrice(5000)
    check(p .. "recipe item, no TSM: a 2-day-old Auctionator price counts, with its age",
        price == 800 and source == "Auctionator" and ageDays == 2,
        tostring(price) .. " " .. tostring(source) .. " " .. tostring(ageDays))
    auctionatorAges[5000] = 3
    price, source = addon.RecipeAvailability:GetAHPrice(5000)
    check(p .. "recipe item, no TSM: a 3-day-old Auctionator price does not", price == nil and source == nil,
        tostring(price) .. " " .. tostring(source))
    resetAuctionator()
    addon = loadPricing({ tsm = false, age = false })
    price, source = addon.RecipeAvailability:GetAHPrice(5000)
    check(p .. "recipe item, no TSM: without the age call nothing (age unknown)", price == nil and source == nil,
        tostring(price) .. " " .. tostring(source))
    addon = loadPricing()
    price, source, ageDays = addon.RecipeAvailability:GetAHPrice(5000)
    check(p .. "recipe item: TSM unchanged", price == 1000 and source == "TSM" and ageDays == nil,
        tostring(price) .. " " .. tostring(source) .. " " .. tostring(ageDays))
    addon.PriceManager:OnAuctionHouseVisited()
    price, source, ageDays = addon.RecipeAvailability:GetAHPrice(5000)
    check(p .. "recipe item: a fresh Auctionator price carries its age", price == 800 and ageDays == 0,
        tostring(price) .. " " .. tostring(ageDays))

    -- The source info of an auction-bought recipe carries the age.
    addon = loadPricing({ tsm = false })
    addon.Inventory = { ScanAll = function() return {}, {} end }
    addon.db.profile.selfFoundMode = nil
    auctionatorAges[5000] = 2
    local okAv, info = pcall(function()
        local _, si = addon.RecipeAvailability:IsRecipeAvailableUncached({ id = 1, learned = false,
            source = { type = "drop", itemId = 5000 } })
        return si
    end)
    resetAuctionator()
    check(p .. "recipe source info of type ah has ageDays",
        okAv and info and info.type == "ah" and info.ageDays == 2 and info.source == "Auctionator",
        okAv and info and (tostring(info.type) .. " " .. tostring(info.ageDays)) or tostring(info))
end)

section("auction house visit", function()
    local p = "visit: "
    local addon = loadPricing({ uncached = { [7777] = true } })
    local printed = 0
    function addon:Print() printed = printed + 1 end
    local pm = addon.PriceManager
    pm:GetPriceInfo(2589)
    pm:GetPriceInfo(7777)
    pm:OnAuctionHouseVisited()
    check(p .. "cached prices kept for readers of the last calculation", pm.cache[2589]
        and pm.cache[2589].price == 120, pm.cache[2589] and pm.cache[2589].price)
    check(p .. "no floored items to track", pm.flooredItems == nil)
    check(p .. "nothing printed", printed == 0, printed)
    tsmValues.DBRecent["i:2589"] = 999
    local info = pm:GetPriceInfo(2589)
    resetTsm()
    check(p .. "next lookup re-reads the sources", info.price == 999, info.price)
end)

-- ===========================================================================
-- Text for one price
-- ===========================================================================
section("describe", function()
    local p = "describe: "
    local addon = loadPricing()
    local D = addon.PriceManager.DescribeSource
    check(p .. "TSM", D({ source = "TSM", detail = "DBRecent" }) == "TSM DBRecent")
    check(p .. "vendor", D({ source = "Vendor", detail = "Auctionator" }) == "vendor price (recorded by Auctionator)")
    check(p .. "Auctionator today", D({ source = "Auctionator", ageDays = 0 }) == "Auctionator, seen today")
    check(p .. "Auctionator 1 day", D({ source = "Auctionator", ageDays = 1 }) == "Auctionator, seen 1 day ago")
    check(p .. "Auctionator 4 days", D({ source = "Auctionator", ageDays = 4 }) == "Auctionator, seen 4 days ago")
    check(p .. "Auctionator undated", D({ source = "Auctionator" }) == "Auctionator")
    check(p .. "none", D({ source = "none" }) == "no price (no auction price)", D({ source = "none" }))

    local L = addon.PriceManager.PriceLine
    check(p .. "price line", L({ price = 120, source = "TSM", detail = "DBRecent" }) == "Price: 1s 20c each, TSM DBRecent",
        L({ price = 120, source = "TSM", detail = "DBRecent" }))
    check(p .. "price line, none", L({ source = "none" }) == "Price: no price (no auction price)", L({ source = "none" }))
end)

-- ===========================================================================
-- A path's reagents: counts by source, too-old auction prices, missing prices
-- ===========================================================================
-- Step 1 uses the first two reagents, step 2 all of them (so ids repeat).
local function pathWith(...)
    local reagents = {}
    for _, id in ipairs({ ... }) do reagents[#reagents + 1] = { itemId = id, count = 1 } end
    return { steps = {
        { recipe = { id = 1, reagents = { reagents[1], reagents[2] } } },
        { recipe = { id = 2, reagents = reagents } },
    } }
end

section("summary", function()
    local p = "summary: "
    local addon = loadPricing({ uncached = { [7777] = true } })
    local pm = addon.PriceManager
    local path = pathWith(2589, 2592, 2320, 4306, 2996, 7777, 8888)
    local ids = pm:PathReagentIds(path)
    check(p .. "unique reagent ids", #ids == 7, #ids)
    local s = pm:PathSummary(path)
    check(p .. "counts", s.total == 7 and s.tsm == 1 and s.vendor == 1 and s.auctionator == 2
        and s.unpriced == 3,
        string.format("%d %d %d %d %d", s.total, s.tsm, s.vendor, s.auctionator, s.unpriced))
    check(p .. "no estimate or loading counts", s.estimate == nil and s.loading == nil)
    check(p .. "5-day-old Auctionator price is stale", s.stale == 1 and s.oldestAuctionatorDays == 5)

    -- A reagent without a buy price that the plan makes (path.madePrices) is
    -- not one with "no auction price": it is counted as made.
    path.madePrices = { [2996] = 80 }
    s = pm:PathSummary(path)
    check(p .. "made reagent counted as made", s.made == 1 and s.unpriced == 2, tostring(s.made) .. " " .. s.unpriced)
    local made = pm.SummaryLines(s)
    check(p .. "breakdown names it", made[1].text:find("made 1", 1, true) ~= nil, made[1].text)
    check(p .. "and the problem line counts the rest", made[2].text:find("2 reagents have", 1, true) == 1, made[2].text)
    path.madePrices = nil

    -- Reports read the prices the calculation used, even past the cache TTL.
    local readAt = pm.cache[2589].timestamp
    tsmValues.DBRecent["i:2589"] = 999
    now = now + 10000
    s = pm:PathSummary(path)
    check(p .. "past the TTL the cached price is reported, not re-read",
        pm.cache[2589].timestamp == readAt and pm.cache[2589].price == 120)
    resetTsm()

    auctionatorAges[4306] = addon.Constants.PRICE_STALE_DAYS - 1
    pm.cache = {}
    s = pm:PathSummary(path)
    check(p .. "younger than the threshold is fresh", s.stale == 0)
    auctionatorAges[4306] = addon.Constants.PRICE_STALE_DAYS
    pm.cache = {}
    s = pm:PathSummary(path)
    check(p .. "at the threshold is stale", s.stale == 1)
    resetAuctionator()

    auctionatorPrices[2592] = nil
    pm.cache = {}
    s = pm:PathSummary(path)
    check(p .. "a TSM average of an unlisted item is counted", s.average == 1 and s.tsm == 2, tostring(s.average))
    local said = pm.SummaryLines(s)
    local line
    for _, l in ipairs(said) do if l.kind == "average" then line = l end end
    check(p .. "and said", line and line.problem and line.text
        == "1 reagent is not listed now: counted at TSM's average - scan the auction house.", line and line.text)
    resetAuctionator()
    pm.cache = {}

    check(p .. "empty path", pm:PathSummary({ steps = {} }).total == 0 and pm:PathSummary(nil).total == 0)
end)

section("warnings", function()
    local p = "warnings: "
    local addon = loadPricing()
    local W = addon.PriceManager.SummaryLines
    local function texts(s)
        local out = {}
        for _, l in ipairs(W(s)) do out[#out + 1] = l.text end
        return table.concat(out, " | ")
    end
    local clean = { total = 5, tsm = 3, auctionator = 1, vendor = 1, unpriced = 0, stale = 0 }
    local t = texts(clean)
    check(p .. "breakdown line", t == "Prices: TSM 3, Auctionator 1, vendor 1", t)
    check(p .. "breakdown line kind", W(clean)[1].kind == "breakdown" and #W(clean) == 1)

    -- Reagents without a vendor or auction price: no price, a problem.
    local unpriced = { total = 3, tsm = 1, auctionator = 0, vendor = 0, unpriced = 2, stale = 0 }
    local lines = W(unpriced)
    check(p .. "unpriced: three lines", #lines == 3, #lines)
    check(p .. "unpriced: breakdown", lines[1] and lines[1].text == "Prices: TSM 1, none 2"
        and lines[1].kind == "breakdown", lines[1] and lines[1].text)
    check(p .. "unpriced: the problem line", lines[2] and lines[2].text
        == "2 reagents have no auction price - scan the auction house."
        and lines[2].kind == "unpriced" and lines[2].problem == true, lines[2] and lines[2].text)
    check(p .. "unpriced: the diagnostic hint", lines[3] and lines[3].kind == "hint"
        and lines[3].text == "/lp diag prices lists every price and its source.", lines[3] and lines[3].text)
    t = texts({ total = 1, tsm = 0, auctionator = 0, vendor = 0, unpriced = 1, stale = 0 })
    check(p .. "one reagent", t:find("1 reagent has no auction price - scan the auction house.", 1, true) ~= nil, t)

    local bad = { total = 10, tsm = 3, auctionator = 2, vendor = 1, unpriced = 2, stale = 2,
                  oldestAuctionatorDays = 6 }
    t = texts(bad)
    check(p .. "breakdown counts none", t:find("vendor 1, none 2", 1, true) ~= nil, t)
    check(p .. "no estimate or loading lines", t:find("estimate", 1, true) == nil and t:find("loading", 1, true) == nil
        and t:find("vendor sell value", 1, true) == nil, t)
    check(p .. "stale auction prices", t:find("Auctionator prices up to 6 days old - rescan the auction house", 1, true) ~= nil, t)
    check(p .. "points at the diagnostic", t:find("/lp diag prices", 1, true) ~= nil, t)
    check(p .. "plain ASCII", not t:find("[\128-\255]"))
    check(p .. "nothing for no reagents", #W({ total = 0, tsm = 0, auctionator = 0, vendor = 0,
        unpriced = 0, stale = 0 }) == 0)

    -- The lines that say something is wrong are marked, so the window can
    -- pick the first of them (the breakdown and the diagnostic hint are not
    -- problems). Every line says what it is.
    local function problems(s)
        local out = {}
        for _, l in ipairs(W(s)) do
            if l.problem then out[#out + 1] = l.text:match("^%d* ?%a+ %a+ %a+") or l.text end
        end
        return table.concat(out, " | ")
    end
    t = problems(bad)
    check(p .. "problem lines are marked, in order",
        t == "2 reagents have no | Auctionator prices up", t)
    local marked, kinds = 0, {}
    for _, l in ipairs(W(bad)) do
        kinds[#kinds + 1] = tostring(l.kind)
        if l.problem then
            marked = marked + 1
            check(p .. "a marked line is orange", l.r == 1 and l.g == 0.5 and l.b == 0, l.text)
        end
    end
    check(p .. "two problem lines of four", marked == 2 and #W(bad) == 4, marked)
    check(p .. "kinds in order", table.concat(kinds, ",") == "breakdown,unpriced,stale,hint", table.concat(kinds, ","))
    check(p .. "no problem when all prices are real", problems(clean) == "")
end)

-- ===========================================================================
-- /lp diag prices
-- ===========================================================================
section("reset", function()
    local addon = loadPricing()
    local pm = addon.PriceManager
    pm:GetPriceInfo(2589); pm:MarketPrice(2589)
    local had = next(pm.cache) ~= nil and next(pm.marketCache) ~= nil
    pm:Reset()
    check("reset: every looked-up price is forgotten", had and next(pm.cache) == nil and next(pm.marketCache) == nil)
end)

section("diagnostic", function()
    local p = "diag: "
    local addon = loadPricing({ uncached = { [7777] = true } })
    addon.Pathfinder = { currentPath = pathWith(2589, 2592, 2320, 4306, 2996, 7777) }
    local pm = addon.PriceManager
    local lines = {}
    local ok, err = pcall(pm.RunDiagnostic, pm, lines)
    check(p .. "no Lua error", ok, err)
    local text = table.concat(lines, "\n")
    print(text)
    check(p .. "providers line", text:find("tsm=true auctionator=true auctionatorAge=true", 1, true) ~= nil, text)
    check(p .. "TSM sync note", text:find("TSM does not tell other addons when its data was synced", 1, true) ~= nil)
    check(p .. "summary line",
        text:find("summary: reagents=6 tsm=1 auctionator=2 vendor=1 noPrice=2 stale=1 notListed=0 oldestAuctionatorDays=5", 1, true) ~= nil, text)
    check(p .. "no sell-fallback setting in the sources line", text:find("sellFallback=", 1, true) == nil, text)
    check(p .. "no estimate or loading counts", text:find("estimate=", 1, true) == nil
        and text:find("summary:[^\n]*loading=") == nil, text)
    check(p .. "item line names item, price and source",
        text:find("2589 Linen Cloth: 1s 20c TSM DBRecent", 1, true) ~= nil, text)
    check(p .. "item line shows every source's value",
        text:find("tsm=1s 20c (DBRecent) auctionator=1s 25c (1d) vendor=- sell=13c", 1, true) ~= nil, text)
    check(p .. "sources that disagree are flagged",
        text:find("2592 Wool Cloth:[^\n]*DISAGREE") ~= nil, text)
    check(p .. "agreeing sources are not flagged", text:find("2589 Linen Cloth:[^\n]*DISAGREE") == nil, text)
    check("disagree rule", pm.DISAGREE_RATIO == 1.5 and pm.Disagree(100, 151) and not pm.Disagree(100, 150)
        and not pm.Disagree(nil, 5) and not pm.Disagree(5, nil))
    do
        tsmValues.vendorbuy["i:3001"], tsmValues.DBRecent["i:3001"] = 10, 16
        tsmValues.vendorbuy["i:3002"], tsmValues.DBRecent["i:3002"] = 10, 15
        local a2 = loadPricing()
        a2.Pathfinder = { currentPath = pathWith(3001, 3002) }
        local l2 = {}
        a2.PriceManager:RunDiagnostic(l2)
        local t2 = table.concat(l2, "\n")
        check(p .. "an auction price above 1.5 x the vendor price is flagged",
            t2:find("3001 [^\n]*AH ABOVE VENDOR") ~= nil, t2)
        check(p .. "exactly 1.5 x is not flagged", t2:find("3002 [^\n]*AH ABOVE VENDOR") == nil, t2)
        check(p .. "the vendor price is still the one used",
            a2.PriceManager:GetPriceInfo(3001).source == "Vendor", tostring(a2.PriceManager:GetPriceInfo(3001).source))
        tsmValues.vendorbuy["i:3001"], tsmValues.DBRecent["i:3001"] = nil, nil
        tsmValues.vendorbuy["i:3002"], tsmValues.DBRecent["i:3002"] = nil, nil
    end
    check(p .. "stale price flagged", text:find("4306 Silk Cloth:[^\n]*STALE") ~= nil, text)
    check(p .. "uncached item named by id", text:find("7777 item:7777: ", 1, true) ~= nil, text)
    check(p .. "plain ASCII", not text:find("[\128-\255]"))
    check(p .. "a path without route data prints no route line", text:find("route:", 1, true) == nil, text)

    -- Which candidate route was kept, each candidate's amounts, the time it
    -- took, and how the sale values stand.
    local routed = pathWith(2589, 2592)
    routed.route = { kept = "stock", ms = 12.4, keepMargin = 6500, candidates = {
        { key = "market", net = 123456, spend = 130000, sale = 6544, gapLength = 0, eligible = true },
        { key = "sale", net = 150000, spend = 160000, sale = 10000, gapLength = 6, eligible = false },
        { key = "stock", net = -250, spend = 9750, sale = 10000, gapLength = 0, eligible = true },
    } }
    routed.sale = { mode = "vendor", values = { [1] = 5, [2] = 6, [3] = 7 }, rank = { [1] = 5 }, loading = 2,
                    loadingItems = { 901, 902 } }
    addon.SaleValue = { LoadingCount = function(_, sale) return #sale.loadingItems - 1 end }
    addon.Pathfinder.currentPath = routed
    lines = {}
    ok, err = pcall(pm.RunDiagnostic, pm, lines)
    text = table.concat(lines, "\n")
    check(p .. "route: no Lua error", ok, err)
    check(p .. "route: which candidate was kept and how long planning took",
        text:find("route: kept=stock candidates=3 planned in 12 ms", 1, true) ~= nil, text)
    check(p .. "route: the margin the plan in hand is given", text:find("keep margin=65s", 1, true) ~= nil, text)
    check(p .. "route: nothing searched, nothing said of it", text:find("search=", 1, true) == nil, text)
    for _, searched in ipairs({ "new", "carried" }) do
        routed.route.searched = searched
        local again = {}
        pcall(pm.RunDiagnostic, pm, again)
        check(p .. "route: the searched route is " .. searched,
            table.concat(again, "\n"):find("route: kept=stock[^\n]* search=" .. searched .. "\n") ~= nil)
    end
    routed.route.searched = nil
    check(p .. "route: a candidate's amounts",
        text:find("candidate market: net=12g 34s 56c spend=13g sale=65s 44c", 1, true) ~= nil, text)
    check(p .. "route: a candidate that covers less says so",
        text:find("candidate sale: net=15g spend=16g sale=1g (covers less: leaves 6 more skill points uncovered)", 1, true) ~= nil, text)
    check(p .. "route: a net gain is printed as a gain",
        text:find("candidate stock: net=gain 2s 50c spend=97s 50c sale=1g", 1, true) ~= nil, text)
    check(p .. "sale values: mode and counts",
        text:find("sale values: mode=vendor counted=3 ranked=1 loading=1", 1, true) ~= nil, text)
    check(p .. "route: plain ASCII", not text:find("[\128-\255]"))
    addon.SaleValue = nil

    addon.Pathfinder.currentPath = nil
    lines = {}
    ok, err = pcall(pm.RunDiagnostic, pm, lines)
    text = table.concat(lines, "\n")
    check(p .. "no path: says so", ok and text:find("no path yet", 1, true) ~= nil, text)
    check(p .. "no notice: planning on", text:find("requirement: tsm=true auctionator=true planning=on", 1, true) ~= nil, text)

    -- Why the planner refused, printed before "no path yet".
    addon.Pathfinder = { lastNotice = "noData" }
    lines = {}
    ok, err = pcall(pm.RunDiagnostic, pm, lines)
    text = table.concat(lines, "\n")
    local reqAt = text:find("requirement: tsm=true auctionator=true planning=off (noData)", 1, true)
    local noPathAt = text:find("path: no path yet", 1, true)
    check(p .. "requirement line before the no-path line", ok and reqAt and noPathAt and reqAt < noPathAt, text)
    local noteAt = text:find("note: ", 1, true)
    check(p .. "requirement line after the note", noteAt and reqAt and noteAt < reqAt, text)

    -- Stretches the plan does not cover, with what blocks them and the
    -- recipes that could cover them.
    local gapped = pathWith(2589, 2592)
    gapped.gaps = {
        { from = 245, to = 250, reason = "no price", items = { { itemId = 13756, name = "Raw Summer Bass" } },
          candidates = { { recipe = { id = 18242, name = "Hot Smoked Bass" } } } },
        { from = 1, to = 10, reason = "no recipe" },
    }
    gapped.steps[2].recipe = { id = 3001, name = "Pattern Recipe", learned = false, reagents = gapped.steps[2].recipe.reagents,
        _sourceInfo = { type = "ah", price = 42015, source = "Auctionator", ageDays = 2 } }
    gapped.steps[3] = { recipe = gapped.steps[2].recipe }
    addon.Pathfinder = { currentPath = gapped }
    lines = {}
    ok, err = pcall(pm.RunDiagnostic, pm, lines)
    text = table.concat(lines, "\n")
    check(p .. "gaps: no Lua error", ok, err)
    local found = {}
    for _, line in ipairs(lines) do found[line] = (found[line] or 0) + 1 end
    check(p .. "gap line with items and candidates",
        found["gap 245-250 no price: 13756 Raw Summer Bass | candidates: 18242 Hot Smoked Bass"] == 1, text)
    check(p .. "gap line without items", found["gap 1-10 no recipe"] == 1, text)
    check(p .. "auction-bought recipe line, once per recipe",
        found["recipe 3001 Pattern Recipe: 4g 20s 15c Auctionator, seen 2 days ago"] == 1, text)
    check(p .. "a trainer recipe gets no recipe line", text:find("\nrecipe 1 ", 1, true) == nil, text)

    check(p .. "no cooldown data: said once", found["cooldowns: data no, 0 recipes left out in range"] == 1, text)

    -- What long cooldowns keep out of the plan.
    local moon = { id = 18560, name = "Mooncloth", itemId = 14342, skillRequired = 250, skillRange = { gray = 290 }, reagents = {} }
    local robe = { id = 18414, name = "Robe", itemId = 1, skillRequired = 250, skillRange = { gray = 290 }, reagents = {} }
    local late = { id = 18560, name = "Later", itemId = 14342, skillRequired = 280, skillRange = { gray = 300 }, reagents = {} }
    local lib = _G.CraftLib
    _G.CraftLib = {
        GetRecipeCooldown = function(_, id) return id == 18560 and 342000 or nil end,
        GetCooldownItem = function() return nil end,
    }
    assert(loadfile("Modules/Recipes/Cooldowns.lua"))("LazyProf", addon)
    gapped.currentSkill, gapped.targetSkill = 245, 280
    gapped.planArgs = { recipes = { moon, late, { id = 5, name = "Plain", skillRequired = 1, skillRange = { gray = 300 }, reagents = {} } } }
    gapped.gaps = { { from = 245, to = 250, reason = "cooldown", items = { { itemId = 14342, name = "Mooncloth", seconds = 342000 } },
        leftOut = { { recipe = moon, seconds = 342000, name = "Mooncloth" },
            { recipe = robe, seconds = 342000, itemId = 14342, name = "Mooncloth" },
            { recipe = late, seconds = 342000, itemId = 14342, name = "Mooncloth" } } } }
    lines, found = {}, {}
    ok, err = pcall(pm.RunDiagnostic, pm, lines)
    for _, line in ipairs(lines) do found[line] = (found[line] or 0) + 1 end
    text = table.concat(lines, "\n")
    check(p .. "cooldowns: how many are left out", ok and found["cooldowns: data yes, 1 recipe left out in range"] == 1, text)
    check(p .. "cooldowns: the gap's materials, each once",
        found["gap 245-250 cooldown | left out: recipe 18560 Mooncloth, 14342 Mooncloth"] == 1, text)
    _G.CraftLib = lib

    addon = loadPricing({ tsm = false, auctionator = false })
    addon.Pathfinder = { currentPath = pathWith(2589, 2592, 2320, 4306, 2996, 7777) }
    lines = {}
    ok, err = pcall(addon.PriceManager.RunDiagnostic, addon.PriceManager, lines)
    text = table.concat(lines, "\n")
    check(p .. "no auction addons: no error", ok, err)
    check(p .. "no auction addons: providers false", text:find("tsm=false auctionator=false", 1, true) ~= nil, text)
    check(p .. "no auction addons: values n/a", text:find("tsm=n/a auctionator=n/a", 1, true) ~= nil, text)

    -- A price source that errors: that item's line fails, the rest still prints.
    addon = loadPricing()
    addon.Pathfinder = { currentPath = pathWith(2589, 2592) }
    _G.TSM_API.GetCustomPriceValue = function(_source, itemString)
        if itemString == "i:2592" then error("boom") end
        return 120
    end
    lines = {}
    ok, err = pcall(addon.PriceManager.RunDiagnostic, addon.PriceManager, lines)
    text = table.concat(lines, "\n")
    check(p .. "erroring source: no Lua error", ok, err)
    check(p .. "erroring source: section error and the other item",
        text:find("SECTION ERROR", 1, true) ~= nil and text:find("2589 Linen Cloth:", 1, true) ~= nil, text)
end)

print(string.format("\n%d/%d checks passed", total - failures, total))
os.exit(failures == 0 and 0 or 1)
