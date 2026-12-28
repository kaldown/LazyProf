-- scripts/test_profit_prices.lua
--
-- Prices of the profit view: a fixed price (a vendor's) first, this
-- character's own merchant record before any other; else today's auction
-- price in a fixed order of readers. Never an average.
--
-- Run from the addon root:  lua5.1 scripts/test_profit_prices.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")
local T = require("scripts.lib.check").new()

harness.stubWow({ interface = 16001, camelot = true })
_G.time = function() return 1000 end
local LazyProf = harness.loadLazyProf({
    "Core/Constants.lua",
    "Core/Utils.lua",
    "Core/Config.lua",
    "Core/CharStore.lua",
    "Modules/Shopping/VendorMemory.lua",
    "Modules/Pricing/Providers/TSM.lua",
    "Modules/Pricing/Providers/Auctionator.lua",
    "Modules/Pricing/Providers/Vendor.lua",
    "Modules/Pricing/PriceManager.lua",
    "Modules/Profit/Prices.lua",
})
local Prices = LazyProf.ProfitPrices
LazyProf.db.global = { characters = {}, vendorPrices = {} }
LazyProf.db.profile.priceSourcePriority = {}
LazyProf.Client = { GetItemInfo = function() return nil end }

local ME, OTHER = "Player-1-TEST0001", "Player-1-OTHER002"

-- Stubbed sources, all keyed by item id; reset before every case.
local tsm, aucPrice, aucAge, aucVendor, list
local aucHasAge = true

local function install()
    _G.TSM_API = { GetCustomPriceValue = function(source, itemString)
        local id = tonumber(itemString:match("^i:(%d+)$"))
        return tsm[source] and tsm[source][id] or nil
    end }
    local v1 = {
        GetAuctionPriceByItemID = function(_, id) return aucPrice[id] end,
        GetVendorPriceByItemID = function(_, id) return aucVendor[id] end,
    }
    if aucHasAge then v1.GetAuctionAgeByItemID = function(_, id) return aucAge[id] end end
    _G.Auctionator = { API = { v1 = v1 } }
    _G.CraftLib = { GetVendorBuyPrice = function(_, id) return list[id] end }
end

local function reset()
    tsm = { vendorbuy = {}, DBMinBuyout = {}, DBMarket = {}, DBRegionMarketAvg = {}, DBRecent = {} }
    aucPrice, aucAge, aucVendor, list = {}, {}, {}, {}
    aucHasAge = true
    LazyProf.db.global = { characters = {}, vendorPrices = {} }
    install()
    Prices:BeginRun()
end

local function record(guid, itemId, price)
    local chars = LazyProf.db.global.characters
    chars[guid] = chars[guid] or { professions = {}, craftChoices = {} }
    chars[guid].vendorPrices = chars[guid].vendorPrices or {}
    chars[guid].vendorPrices[itemId] = price
end

local function show(info)
    return tostring(info.kind) .. " " .. tostring(info.price) .. " [" .. tostring(info.source) .. "] age="
        .. tostring(info.ageDays) .. " tooOld=" .. tostring(info.tooOld) .. " disagree=" .. tostring(info.disagree)
end

local ITEM = 100

T.section("fixed", function()
    reset()
    record(ME, ITEM, 80)
    list[ITEM] = 100
    local info = Prices:Lookup(ITEM)
    T.check("fixed: your merchant record first",
        info.kind == "fixed" and info.price == 80 and info.source == "your merchant" and info.tooOld == false
            and info.disagree == false, show(info))

    reset()
    LazyProf.db.global.vendorPrices[ITEM] = 80
    list[ITEM] = 100
    tsm.vendorbuy[ITEM] = 90
    info = Prices:Lookup(ITEM)
    T.check("fixed: else the highest vendor source",
        info.kind == "fixed" and info.price == 100 and info.source == "vendor (list)", show(info))

    reset()
    record(OTHER, ITEM, 50)
    list[ITEM] = 100
    info = Prices:Lookup(ITEM)
    T.check("fixed: another character's record is not used",
        info.kind == "fixed" and info.price == 100 and info.source == "vendor (list)", show(info))

    reset()
    list[ITEM] = 100
    aucPrice[ITEM], aucAge[ITEM] = 60, 0
    info = Prices:Lookup(ITEM)
    T.check("fixed: a vendor price wins over a cheaper auction price",
        info.kind == "fixed" and info.price == 100, show(info))

    reset()
    LazyProf.db.global.vendorPrices[ITEM] = 120
    list[ITEM] = 100
    info = Prices:Lookup(ITEM)
    T.check("fixed: the account-wide merchant memory is not used",
        info.kind == "fixed" and info.price == 100 and info.source == "vendor (list)", show(info))

    reset()
    LazyProf.db.global.vendorPrices[ITEM] = 80
    info = Prices:Lookup(ITEM)
    T.check("fixed: account memory alone is no fixed price (none)", info.kind == "none", show(info))

    reset()
    LazyProf.db.global.vendorPrices[ITEM] = 80
    aucPrice[ITEM], aucAge[ITEM] = 60, 0
    info = Prices:Lookup(ITEM)
    T.check("fixed: account memory alone is no fixed price (market)",
        info.kind == "market" and info.price == 60, show(info))
end)

T.section("market", function()
    reset()
    aucPrice[ITEM], aucAge[ITEM] = 70, 0
    tsm.DBMinBuyout[ITEM] = 75
    local info = Prices:Lookup(ITEM)
    T.check("market: Auctionator of today",
        info.kind == "market" and info.price == 70 and info.source == "Auctionator, today" and info.ageDays == 0
            and info.tooOld == false, show(info))

    reset()
    aucPrice[ITEM], aucAge[ITEM] = 70, 1
    tsm.DBMinBuyout[ITEM] = 75
    info = Prices:Lookup(ITEM)
    T.check("market: then TSM DBMinBuyout, age not known",
        info.kind == "market" and info.price == 75 and info.source == "TSM, age not known" and info.ageDays == nil
            and info.tooOld == false, show(info))

    reset()
    aucPrice[ITEM], aucAge[ITEM] = 70, 1
    info = Prices:Lookup(ITEM)
    T.check("market: then an older Auctionator price with its age",
        info.kind == "market" and info.price == 70 and info.source == "Auctionator, 1 day old" and info.ageDays == 1,
        show(info))

    reset()
    aucPrice[ITEM], aucAge[ITEM] = 70, 2
    info = Prices:Lookup(ITEM)
    T.check("market: 2 days old shows its age, not too old",
        info.source == "Auctionator, 2 days old" and info.ageDays == 2 and info.tooOld == false, show(info))

    reset()
    aucPrice[ITEM], aucAge[ITEM] = 70, 3
    info = Prices:Lookup(ITEM)
    T.check("market: 3 days old is too old",
        info.kind == "market" and info.ageDays == 3 and info.tooOld == true, show(info))

    reset()
    tsm.DBMarket[ITEM] = 90
    tsm.DBRegionMarketAvg[ITEM] = 95
    tsm.DBRecent[ITEM] = 85
    info = Prices:Lookup(ITEM)
    T.check("market: TSM DBMarket alone is no price",
        info.kind == "none" and info.price == nil and info.tooOld == false, show(info))

    reset()
    aucHasAge = false
    install()
    aucPrice[ITEM] = 70
    tsm.DBMinBuyout[ITEM] = 75
    info = Prices:Lookup(ITEM)
    T.check("market: Auctionator without an age comes after TSM",
        info.price == 75 and info.source == "TSM, age not known", show(info))
    tsm.DBMinBuyout[ITEM] = nil
    Prices:BeginRun()
    info = Prices:Lookup(ITEM)
    T.check("market: Auctionator without an age counts as too old",
        info.kind == "market" and info.price == 70 and info.source == "Auctionator, age not known"
            and info.ageDays == nil and info.tooOld == true, show(info))

    reset()
    aucPrice[ITEM] = 70   -- the age call answers nil
    info = Prices:Lookup(ITEM)
    T.check("market: an age call that answers nil is too old too",
        info.source == "Auctionator, age not known" and info.tooOld == true, show(info))

    reset()
    aucPrice[ITEM], aucAge[ITEM] = 100, 0
    tsm.DBMinBuyout[ITEM] = 200
    info = Prices:Lookup(ITEM)
    T.check("market: sources disagree", info.price == 100 and info.disagree == true, show(info))
    T.eq("market: the dearer of the two is kept", info.dearer, 200)
    reset()
    aucPrice[ITEM], aucAge[ITEM] = 700, 1
    tsm.DBMinBuyout[ITEM] = 350
    info = Prices:Lookup(ITEM)
    T.check("market: also when the dearer one is Auctionator's of yesterday", info.price == 350 and info.dearer == 700,
        tostring(info.dearer))
    reset()
    aucPrice[ITEM], aucAge[ITEM] = 100, 0
    tsm.DBMinBuyout[ITEM] = 150
    info = Prices:Lookup(ITEM)
    T.check("market: sources within 1.5x agree", info.price == 100 and info.disagree == false, show(info))
    T.check("market: then no dearer price", info.dearer == nil, tostring(info.dearer))
end)

T.section("market of a crafted item", function()
    reset()
    list[ITEM] = 100
    aucPrice[ITEM], aucAge[ITEM] = 60, 0
    local info = Prices:Market(ITEM)
    T.check("Market: auction readers only, a vendor price is not asked",
        info.kind == "market" and info.price == 60 and info.source == "Auctionator, today", show(info))
    reset()
    record(ME, ITEM, 80)
    info = Prices:Market(ITEM)
    T.check("Market: nothing at auction is no price", info.kind == "none" and info.price == nil, show(info))
end)

T.section("market order", function()
    reset()
    aucPrice[ITEM], aucAge[ITEM] = 70, 0
    Prices.READERS.test = function(itemId) return itemId == ITEM and 33 or nil, nil, "test reader" end
    table.insert(Prices.MARKET_ORDER, 1, "test")
    local info = Prices:Lookup(ITEM)
    table.remove(Prices.MARKET_ORDER, 1)
    Prices.READERS.test = nil
    T.check("market order: a reader put first answers first",
        info.kind == "market" and info.price == 33 and info.source == "test reader", show(info))
    T.eq("market order: restored", table.concat(Prices.MARKET_ORDER, ","), "yours,auctionatorToday,tsmMinBuyout,auctionatorOlder")
end)

T.section("memo", function()
    reset()
    aucPrice[ITEM], aucAge[ITEM] = 70, 0
    T.eq("memo: first read", Prices:Lookup(ITEM).price, 70)
    aucPrice[ITEM] = 65
    T.eq("memo: kept within a run", Prices:Lookup(ITEM).price, 70)
    Prices:BeginRun()
    T.eq("memo: BeginRun forgets", Prices:Lookup(ITEM).price, 65)
end)

T.section("sources", function()
    reset()
    local s = Prices:Sources()
    T.check("sources: both installed", s.auctionator == true and s.tsm == true)
    _G.TSM_API, _G.Auctionator = nil, nil
    s = Prices:Sources()
    T.check("sources: none installed", s.auctionator == false and s.tsm == false)
    Prices:BeginRun()
    local info = Prices:Lookup(ITEM)
    T.check("sources: no addon, no price", info.kind == "none", show(info))
    _G.CraftLib = nil
end)

T.section("your price", function()
    local HOUSE, NOW = "eu-pvp Alliance", 86400 + 5
    local houseKey = HOUSE
    LazyProf.Client = { GetItemInfo = function() return nil end, Now = function() return NOW end,
                        AuctionHouseKey = function() return houseKey end }
    local LEATHER = 4304
    local function prices() return LazyProf.db.global.profitYourPrices end

    reset()
    LazyProf.db.global.profitYourPrices = {}
    aucPrice[LEATHER], aucAge[LEATHER] = 300, 0
    T.eq("yours: the house key from the player when no house was visited", Prices:HouseKey(), HOUSE)
    T.check("yours: set", Prices:SetYours(LEATHER, 350) == true)
    T.check("yours: saved per house with its day", prices()[HOUSE] and prices()[HOUSE][LEATHER]
        and prices()[HOUSE][LEATHER].price == 350 and prices()[HOUSE][LEATHER].day == 1)
    local mine = Prices:Yours(LEATHER)
    T.check("yours: read back", mine and mine.price == 350 and mine.day == 1)
    local info = Prices:Lookup(LEATHER)
    T.check("yours: first among auction prices (350 over Auctionator 300)",
        info.kind == "market" and info.price == 350 and info.source == "your price, typed 1970-01-02"
            and info.ageDays == 0 and info.yours == true and info.tooOld == false, show(info))
    T.check("yours: Market (a sale price) does not read it", Prices:Market(LEATHER).price == 300)

    T.eq("yours: day text of a leap day", Prices.DayText(11016), "2000-02-29")
    T.eq("yours: day text of today", Prices.DayText(20808), "2026-12-21")

    -- Typed long ago: still never too old, still of today.
    prices()[HOUSE][LEATHER].day = 0
    Prices:BeginRun()
    info = Prices:Lookup(LEATHER)
    T.check("yours: never too old", info.price == 350 and info.ageDays == 0 and info.tooOld == false
        and info.source == "your price, typed 1970-01-01", show(info))

    -- TSM far off: no dispute.
    tsm.DBMinBuyout[LEATHER] = 5000
    Prices:BeginRun()
    info = Prices:Lookup(LEATHER)
    T.check("yours: never disputed", info.price == 350 and info.disagree == false and info.dearer == nil, show(info))

    -- A vendor price still wins.
    list[LEATHER] = 200
    Prices:BeginRun()
    info = Prices:Lookup(LEATHER)
    T.check("yours: a vendor price still first", info.kind == "fixed" and info.price == 200, show(info))
    list[LEATHER] = nil
    tsm.DBMinBuyout[LEATHER] = nil

    -- Kept per house.
    houseKey = "eu-pvp Horde"
    Prices:BeginRun()
    T.check("yours: another house does not see it", Prices:Yours(LEATHER) == nil)
    T.eq("yours: another house reads Auctionator", Prices:Lookup(LEATHER).price, 300)
    local CharStore = LazyProf.CharStore
    CharStore:Get().profitHouse = HOUSE
    Prices:BeginRun()
    T.eq("yours: the house visited last wins over the player's", Prices:HouseKey(), HOUSE)
    T.eq("yours: so it is seen there", Prices:Lookup(LEATHER).price, 350)

    -- SetYours drops the memo.
    T.check("yours: change", Prices:SetYours(LEATHER, 400) == true)
    T.eq("yours: a change is seen at once", Prices:Lookup(LEATHER).price, 400)

    -- Cost side only: Market (the sale price) never reads it.
    Prices:BeginRun()
    T.eq("yours: Market is the auction price", Prices:Market(LEATHER).price, 300)
    T.check("yours: Market is not yours", Prices:Market(LEATHER).yours == nil)
    T.eq("yours: BuyMarket is yours", Prices:BuyMarket(LEATHER).price, 400)
    T.eq("yours: Lookup is yours", Prices:Lookup(LEATHER).price, 400)

    -- Refused.
    local ok, why = Prices:SetYours(LEATHER, 0)
    T.check("yours: 0 refused", ok == false and why == "notPositive", tostring(why))
    ok, why = Prices:SetYours(LEATHER, -5)
    T.check("yours: -5 refused", ok == false and why == "notPositive", tostring(why))
    ok, why = Prices:SetYours(LEATHER, 0.5)
    T.check("yours: under a copper refused", ok == false and why == "notPositive", tostring(why))
    for _, bad in ipairs({ { "huge", math.huge }, { "NaN", 0 / 0 }, { "1.5", 1.5 }, { "text", "350" } }) do
        ok, why = Prices:SetYours(LEATHER, bad[2])
        T.check("yours: " .. bad[1] .. " refused", ok == false and why == "notPositive", tostring(why))
    end
    T.eq("yours: unchanged after a refusal", Prices:Yours(LEATHER).price, 400)
    -- A hand-edited file.
    local saved = prices()[HOUSE][LEATHER]
    for _, bad in ipairs({ { "text price", { price = "350", day = 1 } }, { "not a table", 350 },
                           { "NaN price", { price = 0 / 0, day = 1 } }, { "day as text", { price = 350, day = "x" } } }) do
        prices()[HOUSE][LEATHER] = bad[2]
        Prices:BeginRun()
        local okRead, mineRead = pcall(Prices.Yours, Prices, LEATHER)
        local okLookup, infoRead = pcall(Prices.Lookup, Prices, LEATHER)
        T.check("yours: hand-edited " .. bad[1] .. " gives no error", okRead and okLookup, tostring(mineRead))
        if bad[1] == "day as text" then
            T.check("yours: hand-edited day as text keeps the price", mineRead and mineRead.price == 350
                and infoRead.source == "your price, typed on a day not known", infoRead and infoRead.source)
        else
            T.check("yours: hand-edited " .. bad[1] .. " is no price", mineRead == nil and infoRead.price == 300,
                tostring(infoRead and infoRead.price))
        end
    end
    prices()[HOUSE][LEATHER] = saved
    Prices:BeginRun()

    -- Cleared.
    T.check("yours: clear", Prices:SetYours(LEATHER, nil) == true)
    T.check("yours: gone", Prices:Yours(LEATHER) == nil)
    T.eq("yours: Auctionator again", Prices:Lookup(LEATHER).price, 300)

    -- No house key.
    CharStore:Get().profitHouse = nil
    houseKey = nil
    T.check("yours: no house key", Prices:HouseKey() == nil)
    ok, why = Prices:SetYours(LEATHER, 350)
    T.check("yours: no house -> noHouse", ok == false and why == "noHouse", tostring(why))
    prices()[HOUSE] = { [LEATHER] = { price = 350, day = 1 } }
    Prices:BeginRun()
    T.check("yours: no house -> no reader result", Prices:Yours(LEATHER) == nil
        and Prices.READERS.yours(LEATHER) == nil)
    T.eq("yours: no house -> Auctionator", Prices:Lookup(LEATHER).price, 300)

    -- The leveling chain never sees it.
    houseKey = HOUSE
    LazyProf.db.profile.priceSourcePriority = { "auctionator" }
    LazyProf.PriceManager.cache = {}
    LazyProf.PriceManager:Initialize()
    T.eq("yours: the leveling chain reads Auctionator", LazyProf.PriceManager:GetPriceInfo(LEATHER).price, 300)
    LazyProf.db.profile.priceSourcePriority = {}
    LazyProf.PriceManager:Initialize()
    LazyProf.Client = { GetItemInfo = function() return nil end }
end)

T.section("Auctionator alone, for the check of what an item disenchants into", function()
    reset()
    T.eq("no such call: said", Prices:HasAuctionatorDisenchant(), false)
    T.eq("no such call: no value", Prices:AuctionatorDisenchant(ITEM), nil)
    local askedBy
    _G.Auctionator.API.v1.GetDisenchantPriceByItemID = function(caller, id)
        askedBy = caller
        if id == 7 then error("no data") end
        return id == ITEM and 10587 or nil
    end
    T.eq("the call is there", Prices:HasAuctionatorDisenchant(), true)
    T.eq("its value", Prices:AuctionatorDisenchant(ITEM), 10587)
    T.eq("asked under the addon's name", askedBy, "LazyProf")
    T.eq("an item without one", Prices:AuctionatorDisenchant(101), nil)
    T.eq("an error is no value", Prices:AuctionatorDisenchant(7), nil)

    aucPrice[ITEM], aucAge[ITEM], tsm.DBMinBuyout[ITEM] = 500, 9, 300
    LazyProf.db.global.profitYourPrices = { house = { [ITEM] = { price = 42, day = 1 } } }
    LazyProf.CharStore:Get().profitHouse = "house"
    T.eq("fixture: the player's own price counts", Prices:BuyMarket(ITEM).price, 42)
    T.eq("Auctionator's price whatever its age, before TSM and the player's", Prices:AuctionatorPrice(ITEM), 500)
    T.eq("none", Prices:AuctionatorPrice(101), nil)
    _G.Auctionator = nil
    T.check("without Auctionator: nothing", Prices:AuctionatorPrice(ITEM) == nil
        and Prices:AuctionatorDisenchant(ITEM) == nil and Prices:HasAuctionatorDisenchant() == false)
end)

T.section("scan time", function()
    local houseKey = "eu-pvp Alliance"
    local now = 5000
    reset()
    LazyProf.Client = { GetItemInfo = function() return nil end, Now = function() return now end,
                        AuctionHouseKey = function() return houseKey end }
    LazyProf.CharStore:Get().profitHouse = nil
    local function scans() return LazyProf.db.global.profitScans end

    T.check("scan: none yet", Prices:ScanTime() == nil)
    Prices:NoteScan()
    T.check("scan: noted under the house", scans() and scans()["eu-pvp Alliance"] == 5000)
    T.eq("scan: read back", Prices:ScanTime(), 5000)

    LazyProf.CharStore:Get().profitHouse = "eu-pvp Horde"
    T.check("scan: another house has its own time", Prices:ScanTime() == nil)
    now = 6000
    Prices:NoteScan()
    T.eq("scan: under the house visited last", Prices:ScanTime(), 6000)
    T.eq("scan: the first house keeps its time", scans()["eu-pvp Alliance"], 5000)
    LazyProf.CharStore:Get().profitHouse = nil
    T.eq("scan: and reads it again", Prices:ScanTime(), 5000)

    -- A hand-edited file.
    scans()["eu-pvp Alliance"] = "yesterday"
    T.check("scan: a text is no time", Prices:ScanTime() == nil)

    houseKey = nil
    LazyProf.db.global.profitScans = nil
    T.check("scan: no house key: no error", pcall(Prices.NoteScan, Prices) and Prices:ScanTime() == nil)
    T.check("scan: no house key: nothing saved", scans() == nil)
    LazyProf.Client = { GetItemInfo = function() return nil end }
end)

T.finish()
