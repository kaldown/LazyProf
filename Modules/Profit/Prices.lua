-- Modules/Profit/Prices.lua
-- Prices of the profit view. A price counts here only when somebody charges
-- it today: a vendor's fixed price, or a current auction price. Never an
-- average (TSM DBMarket, region values) and never a stand-in.
--
--   ProfitPrices:BeginRun()        forget what the last run read
--   ProfitPrices:Lookup(itemId)    PriceInfo of a reagent: fixed first, else market
--   ProfitPrices:Market(itemId)    PriceInfo from the auction readers only
--                                  (what a crafted item sells for at auction)
--   ProfitPrices:Sources()         { auctionator = bool, tsm = bool }
--
-- PriceInfo = { kind = "fixed" | "market" | "none", price = copper | nil,
--               source = text, ageDays = n | nil, tooOld = bool, disagree = bool,
--               dearer = copper | nil }
--
-- Fixed: this character's own merchant record (VendorMemory keeps it under
-- CharStore), else the highest of TSM's, Auctionator's and the shipped list's
-- vendor price. The account-wide merchant memory is never read here.
-- Market: the first reader of MARKET_ORDER that answers. An Auctionator price
-- whose age is not known is not today's: it comes after TSM and is too old.
-- `disagree`: Auctionator's price and TSM's minimum buyout both exist and
-- differ by more than PriceManager.DISAGREE_RATIO; `dearer` is then the higher.
local ADDON_NAME, LazyProf = ...

local ProfitPrices = {}
LazyProf.ProfitPrices = ProfitPrices

local memo = {}         -- [itemId] = PriceInfo from Lookup, for one run
local marketMemo = {}   -- [itemId] = PriceInfo from Market, for one run

local function Provider(name)
    local providers = LazyProf.PriceProviders
    local provider = providers and providers[name]
    if provider and provider:IsAvailable() then return provider end
end

-- Auctionator's price and its age in days (nil when not known).
local function Auctionator(itemId)
    local provider = Provider("auctionator")
    if not provider then return nil end
    local price, _, ageDays = provider:GetPrice(itemId)
    if not (price and price > 0) then return nil end
    return price, ageDays
end

local function TsmMinBuyout(itemId)
    local provider = Provider("tsm")
    return provider and provider.MinBuyout and provider:MinBuyout(itemId) or nil
end

local function StaleDays()
    return LazyProf.Constants and LazyProf.Constants.PRICE_STALE_DAYS or 3
end

ProfitPrices.MARKET_ORDER = { "auctionatorToday", "tsmMinBuyout", "auctionatorOlder" }

-- name -> function(itemId) -> price, ageDays | nil, label (nil price: no answer)
ProfitPrices.READERS = {
    auctionatorToday = function(itemId)
        local price, ageDays = Auctionator(itemId)
        if price and ageDays == 0 then return price, 0, "Auctionator, today" end
        return nil
    end,
    tsmMinBuyout = function(itemId)
        local price = TsmMinBuyout(itemId)
        if price then return price, nil, "TSM, age not known" end
        return nil
    end,
    auctionatorOlder = function(itemId)
        local price, ageDays = Auctionator(itemId)
        if not price then return nil end
        if ageDays == nil then return price, nil, "Auctionator, age not known" end
        if ageDays > 0 then
            return price, ageDays, "Auctionator, " .. ageDays .. (ageDays == 1 and " day old" or " days old")
        end
        return nil
    end,
}

function ProfitPrices:BeginRun()
    memo = {}
    marketMemo = {}
end

local function Info(kind, price, source, ageDays, tooOld, disagree)
    return { kind = kind, price = price, source = source, ageDays = ageDays,
             tooOld = tooOld and true or false, disagree = disagree and true or false }
end

local function ReadMarket(itemId)
    local disagree, dearer = false, nil
    local pm = LazyProf.PriceManager
    if pm and pm.Disagree then
        local auctionator, tsm = Auctionator(itemId), TsmMinBuyout(itemId)
        disagree = pm.Disagree(auctionator, tsm)
        if disagree then dearer = math.max(auctionator, tsm) end
    end
    for _, name in ipairs(ProfitPrices.MARKET_ORDER) do
        local reader = ProfitPrices.READERS[name]
        if reader then
            local price, ageDays, label = reader(itemId)
            if price and price > 0 then
                -- An Auctionator price nobody knows the age of is not today's.
                local tooOld = (ageDays ~= nil and ageDays >= StaleDays())
                    or (name == "auctionatorOlder" and ageDays == nil)
                local info = Info("market", price, label, ageDays, tooOld, disagree)
                info.dearer = dearer
                return info
            end
        end
    end
    return Info("none", nil, "none", nil, false, false)
end

local function ReadFixed(itemId)
    local charStore = LazyProf.CharStore
    local mine = charStore and charStore:Get().vendorPrices
    local own = mine and mine[itemId]
    if own and own > 0 then
        return Info("fixed", own, "your merchant")
    end
    local vendor = LazyProf.PriceProviders and LazyProf.PriceProviders.vendor
    if vendor and vendor.Sources then
        local sources = vendor:Sources(itemId)
        -- Not "seen": that is the account-wide merchant memory (another
        -- character's discount may sit in it, and it is rounded).
        local best, which
        for _, key in ipairs({ "TSM", "Auctionator", "list" }) do
            local price = sources[key]
            if price and price > 0 and (not best or price > best) then
                best, which = price, key
            end
        end
        if best then return Info("fixed", best, "vendor (" .. which .. ")") end
    end
    return nil
end

function ProfitPrices:Market(itemId)
    local info = marketMemo[itemId]
    if not info then
        info = ReadMarket(itemId)
        marketMemo[itemId] = info
    end
    return info
end

function ProfitPrices:Lookup(itemId)
    local info = memo[itemId]
    if not info then
        info = ReadFixed(itemId) or self:Market(itemId)
        memo[itemId] = info
    end
    return info
end

function ProfitPrices:Sources()
    return { auctionator = Provider("auctionator") ~= nil, tsm = Provider("tsm") ~= nil }
end
