-- scripts/test_vendor.lua
--
-- Vendor prices: what LazyProf remembers from merchant windows, and the order
-- in which the vendor price provider asks its sources.
--
-- Run from the addon root:  lua5.1 scripts/test_vendor.lua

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
    "Modules/Pricing/Providers/Vendor.lua",
    "Modules/Pricing/PriceManager.lua",
})
local Memory, Vendor, PM, CharStore = LazyProf.VendorMemory, LazyProf.PriceProviders.vendor, LazyProf.PriceManager, LazyProf.CharStore
LazyProf.db.global = { characters = {} }
LazyProf.db.profile.priceSourcePriority = {}
LazyProf.Client = { GetItemInfo = function() return nil end }
PM:Initialize()

local THREAD, DYE, SALT, INK, SWORD, VIAL, SALT2 = 1, 2, 3, 4, 5, 6, 7
LazyProf.Professions = { GetAllReagentIds = function() return { THREAD, DYE, SALT, INK, VIAL } end }

local function item(itemId, price, extra)
    local i = { index = itemId, itemId = itemId, price = price, bundle = 1, stock = -1, maxStack = 20, extendedCost = false }
    for k, v in pairs(extra or {}) do i[k] = v end
    return i
end

T.section("memory", function()
    T.check("defaults declare the store", type(LazyProf.defaults.global.vendorPrices) == "table")
    T.check("nothing known at first", Memory:Get(THREAD) == nil and Memory:Count() == 0)
    local changed = Memory:Record({
        item(THREAD, 100),
        item(DYE, 350),
        item(SALT, 500, { stock = 3 }),              -- limited stock
        item(INK, 0, { extendedCost = true }),       -- not sold for gold
        item(SWORD, 5000),                           -- not a reagent
        item(VIAL, 100, { bundle = 5 }),             -- sold five at a time
    })
    T.eq("unlimited gold-priced reagents are remembered", Memory:Get(THREAD), 100)
    T.eq("another one", Memory:Get(DYE), 350)
    T.eq("a bundle is remembered per item", Memory:Get(VIAL), 20)
    T.check("limited stock is not remembered", Memory:Get(SALT) == nil)
    T.check("an item not sold for gold is not remembered", Memory:Get(INK) == nil)
    T.check("an item that is no reagent is not remembered", Memory:Get(SWORD) == nil)
    table.sort(changed)
    T.eq("the changed ids are reported", table.concat(changed, ","), "1,2,6")
    T.check("stored account-wide by item id", LazyProf.db.global.vendorPrices[THREAD] == 100)
    T.eq("count", Memory:Count(), 3)

    T.eq("seeing the same price again changes nothing", #Memory:Record({ item(THREAD, 100) }), 0)
    -- A price cached before the merchant was seen is dropped when the
    -- merchant price is new or changed, so the next lookup reads it.
    PM.cache[THREAD] = { price = nil, source = "none", timestamp = 1000 }
    PM.marketCache[THREAD] = { price = 999, timestamp = 1000 }
    PM.cache[DYE] = { price = 350, source = "Vendor", timestamp = 1000 }
    changed = Memory:Record({ item(THREAD, 120), item(DYE, 350) })
    T.check("a changed merchant price drops the cached price", PM.cache[THREAD] == nil and PM.marketCache[THREAD] == nil)
    T.check("an unchanged one keeps it", PM.cache[DYE] ~= nil)
    T.check("a new price replaces the old one", Memory:Get(THREAD) == 120 and changed[1] == THREAD)
    T.eq("a sold-out item (stock 0) is not remembered", #Memory:Record({ item(SALT, 500, { stock = 0 }) }), 0)
    T.eq("an unknown stock value is not remembered", #Memory:Record({ item(SALT, 500, { stock = false }) }), 0)
    T.eq("an empty list is fine", #Memory:Record({}), 0)
    T.eq("no list is fine", #Memory:Record(nil), 0)

    local saved = LazyProf.db.global
    LazyProf.db.global = nil
    T.check("no database yet: nothing breaks", #Memory:Record({ item(THREAD, 100) }) == 0 and Memory:Get(THREAD) == nil)
    LazyProf.db.global = saved
end)

T.section("this character's record", function()
    local function mine() return CharStore:Get().vendorPrices or {} end
    Memory:Record({
        item(THREAD, 120),
        item(DYE, 350),
        item(SALT, 500, { stock = 3 }),              -- limited stock
        item(INK, 0, { extendedCost = true }),       -- not sold for gold
        item(SWORD, 5000),                           -- not a reagent
        item(VIAL, 101, { bundle = 5 }),             -- sold five at a time
    })
    T.eq("merchant record: bundle rounded up", mine()[VIAL], 21)
    T.eq("merchant record: account memory unchanged", Memory:Get(VIAL), 20)
    T.eq("merchant record: a plain price", mine()[THREAD], 120)
    T.check("merchant record: limited stock not recorded", mine()[SALT] == nil)
    T.check("merchant record: not for gold not recorded", mine()[INK] == nil)
    T.check("merchant record: no reagent not recorded", mine()[SWORD] == nil)

    T.check("merchant record: nothing for a reagent only in a profit book while that module is absent",
        #Memory:Record({ item(SALT2, 300) }) == 0 and mine()[SALT2] == nil)
    LazyProf.ProfitBook = { ReagentSet = function() return { [SALT2] = true } end }
    local changed = Memory:Record({ item(SALT2, 300) })
    LazyProf.ProfitBook = nil
    T.eq("merchant record: a reagent of a saved profit book is recorded per character", mine()[SALT2], 300)
    T.check("merchant record: ... but not account-wide", Memory:Get(SALT2) == nil and #changed == 0)

    local savedGuid = _G.UnitGUID
    _G.UnitGUID = function(unit) return unit == "player" and "Player-1-OTHER002" or nil end
    T.check("merchant record: another character does not see it",
        mine()[VIAL] == nil and mine()[THREAD] == nil and mine()[SALT2] == nil)
    _G.UnitGUID = savedGuid
    T.eq("merchant record: the first character still has it", mine()[VIAL], 21)
end)

-- A price this character pays that differs from its record drops the profit
-- judgement (LazyProf:ProfitInputChanged), once per merchant visit; the
-- account-wide memory and the price chain answer the same with or without it.
T.section("this character's record and the profit judgement", function()
    local function copy(t) local c = {} for k, v in pairs(t or {}) do c[k] = v end return c end
    local startAll, startMine = copy(LazyProf.db.global.vendorPrices), copy(CharStore:Get().vendorPrices)
    local inputs = {}
    LazyProf.ProfitInputChanged = function(_, reason) inputs[#inputs + 1] = reason end
    local function visit(items)
        local before = #inputs
        local changed = Memory:Record(items)
        return #inputs - before, changed
    end
    local n = visit({ item(THREAD, 120), item(DYE, 350), item(VIAL, 101, { bundle = 5 }) })
    T.eq("a visit that changes nothing drops nothing", n, 0)
    n = visit({ item(THREAD, 130), item(DYE, 360) })
    T.eq("two changed prices: dropped once", n, 1)
    T.eq("with a reason", inputs[#inputs], "vendor price seen")
    n = visit({ item(VIAL, 106, { bundle = 5 }) })
    T.eq("a bundle whose unit price this character pays changes: dropped", n, 1)
    T.eq("... though the account-wide unit price is the same", Memory:Get(VIAL), 21)
    PM.cache[VIAL] = { price = 22, source = "Vendor", timestamp = 1000 }
    local _, moved = visit({ item(VIAL, 101, { bundle = 5 }) })
    T.eq("a price that changed for this character alone is reported", table.concat(moved, ","), tostring(VIAL))
    T.check("... and its cached price dropped", PM.cache[VIAL] == nil)
    n = visit({ item(SALT, 500, { stock = 3 }), item(SWORD, 5000), item(INK, 0, { extendedCost = true }) })
    T.eq("nothing recorded: nothing dropped", n, 0)

    -- The same visits without the profit view: the same answers.
    local function snapshot()
        local out = {}
        for _, id in ipairs({ THREAD, DYE, SALT, INK, VIAL }) do
            PM.cache[id], PM.marketCache[id] = nil, nil
            local info = PM:GetPriceInfo(id) or {}
            out[#out + 1] = id .. "=" .. tostring(Memory:Get(id)) .. "/" .. tostring(info.price) .. "/" .. tostring(info.source)
        end
        return table.concat(out, " ")
    end
    local visits = { { item(THREAD, 140), item(DYE, 360) }, { item(VIAL, 111, { bundle = 5 }) } }
    local beforeAll, beforeMine = copy(LazyProf.db.global.vendorPrices), copy(CharStore:Get().vendorPrices)
    local withProfit, changedWith = {}, {}
    for i, v in ipairs(visits) do
        local _, changed = visit(v)
        changedWith[i] = table.concat(changed, ",")
    end
    withProfit = snapshot()
    local mineWith = copy(CharStore:Get().vendorPrices)
    LazyProf.db.global.vendorPrices = copy(beforeAll)
    CharStore:Get().vendorPrices = copy(beforeMine)
    LazyProf.ProfitInputChanged = nil
    local changedWithout = {}
    for i, v in ipairs(visits) do changedWithout[i] = table.concat(Memory:Record(v), ",") end
    T.eq("the changed ids, without the profit view", table.concat(changedWithout, ";"), table.concat(changedWith, ";"))
    T.eq("the memory and the price chain, without the profit view", snapshot(), withProfit)
    local same = true
    for k, v in pairs(mineWith) do if CharStore:Get().vendorPrices[k] ~= v then same = false end end
    T.check("this character's record, without the profit view", same)
    LazyProf.db.global.vendorPrices = startAll
    CharStore:Get().vendorPrices = startMine
    for _, id in ipairs({ THREAD, DYE, SALT, INK, VIAL }) do PM.cache[id], PM.marketCache[id] = nil, nil end
end)

T.section("provider order", function()
    T.check("the vendor provider is always available", Vendor:IsAvailable() == true)
    local price, detail = Vendor:GetPrice(THREAD)
    T.check("no price addon: the remembered price", price == 120 and detail == "seen", tostring(price) .. " " .. tostring(detail))
    T.check("nothing known: nil", Vendor:GetPrice(SALT) == nil)

    _G.CraftLib = { GetVendorBuyPrice = function(_, itemId) return itemId == SALT and 480 or (itemId == THREAD and 90 or nil) end }
    price, detail = Vendor:GetPrice(SALT)
    T.check("the shipped list answers when nothing was seen", price == 480 and detail == "list")
    price, detail = Vendor:GetPrice(THREAD)
    T.check("a remembered price comes before the shipped list", price == 120 and detail == "seen")

    _G.Auctionator = { API = { v1 = { GetVendorPriceByItemID = function(_, itemId) return itemId == THREAD and 110 or nil end } } }
    _G.TSM_API = { GetCustomPriceValue = function(source, key) return (source == "vendorbuy" and key == "i:1") and 105 or nil end }
    price, detail = Vendor:GetPrice(THREAD)
    T.check("a price seen at a merchant comes first", price == 120 and detail == "seen", tostring(price) .. " " .. tostring(detail))
    -- Another character's record (its reputation discount) is not this one's price.
    local mine = CharStore:Get().vendorPrices
    local saved = mine[THREAD]
    mine[THREAD] = nil
    price, detail = Vendor:GetPrice(THREAD)
    T.check("then the highest the others say, not the discount of another character",
        price == 110 and detail == "Auctionator", tostring(price) .. " " .. tostring(detail))
    _G.TSM_API = { GetCustomPriceValue = function(source, key) return (source == "vendorbuy" and key == "i:1") and 115 or nil end }
    price, detail = Vendor:GetPrice(THREAD)
    T.check("whichever of them that is", price == 115 and detail == "TSM", tostring(price) .. " " .. tostring(detail))
    _G.TSM_API = nil
    price, detail = Vendor:GetPrice(THREAD)
    T.check("then Auctionator's merchant data", price == 110 and detail == "Auctionator")
    _G.Auctionator = nil
    price, detail = Vendor:GetPrice(THREAD)
    T.check("then only the list", price == 90 and detail == "list")
    _G.CraftLib = nil
    price, detail = Vendor:GetPrice(THREAD)
    T.check("known only from another character: still a vendor item, and named so",
        price == 120 and detail == "other", tostring(price) .. " " .. tostring(detail))
    T.eq("source text: another character", PM.DescribeSource({ source = "Vendor", detail = "other" }),
        "vendor price (seen by another character)")
    _G.CraftLib = { GetVendorBuyPrice = function(_, itemId) return itemId == SALT and 480 or (itemId == THREAD and 90 or nil) end }
    mine[THREAD] = saved
    _G.TSM_API, _G.Auctionator = nil, nil

    -- Through the price manager every one of them is a vendor price.
    local info = PM:GetPriceInfo(THREAD)
    T.check("remembered price is reported as a vendor price", info.source == "Vendor" and info.price == 120 and info.detail == "seen")
    info = PM:GetPriceInfo(SALT)
    T.check("listed price is reported as a vendor price", info.source == "Vendor" and info.detail == "list")
    T.eq("source text: seen", PM.DescribeSource({ source = "Vendor", detail = "seen" }), "vendor price (seen at a vendor)")
    T.eq("source text: list", PM.DescribeSource({ source = "Vendor", detail = "list" }), "vendor price (known vendor item)")
    T.eq("source text: addon", PM.DescribeSource({ source = "Vendor", detail = "TSM" }), "vendor price (recorded by TSM)")
    _G.CraftLib = nil
end)

T.section("sources", function()
    LazyProf.db.global.vendorPrices[THREAD] = 118
    CharStore:Get().vendorPrices[THREAD] = 120
    _G.CraftLib = { GetVendorBuyPrice = function(_, itemId) return itemId == THREAD and 90 or nil end }
    _G.Auctionator = { API = { v1 = { GetVendorPriceByItemID = function(_, itemId) return itemId == THREAD and 110 or nil end } } }
    _G.TSM_API = { GetCustomPriceValue = function(source, key) return (source == "vendorbuy" and key == "i:1") and 105 or nil end }
    PM.cache = {}
    local price, detail = Vendor:GetPrice(THREAD)
    T.check("vendor: GetPrice unchanged", price == 120 and detail == "seen", tostring(price) .. " " .. tostring(detail))
    local s = Vendor:Sources(THREAD)
    T.check("vendor: Sources gives them all",
        s.seen == 120 and s.other == 118 and s.TSM == 105 and s.Auctionator == 110 and s.list == 90,
        tostring(s.seen) .. " " .. tostring(s.TSM) .. " " .. tostring(s.Auctionator) .. " " .. tostring(s.list))
    local none = Vendor:Sources(SWORD)
    T.check("vendor: Sources of an unknown item is empty", next(none) == nil)
    _G.TSM_API, _G.Auctionator, _G.CraftLib = nil, nil, nil
    s = Vendor:Sources(THREAD)
    T.check("vendor: Sources without the addons", s.seen == 120 and s.TSM == nil and s.Auctionator == nil and s.list == nil)
end)

T.finish()
