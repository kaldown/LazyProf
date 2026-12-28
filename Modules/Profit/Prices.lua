-- Modules/Profit/Prices.lua
-- Prices of the profit view. A price counts here only when somebody charges
-- it today: a vendor's fixed price, or a current auction price. Never an
-- average (TSM DBMarket, region values) and never a stand-in.
--
--   ProfitPrices:BeginRun()        forget what the last run read
--   ProfitPrices:Lookup(itemId)    PriceInfo of a reagent to buy: fixed first, else BuyMarket
--   ProfitPrices:BuyMarket(itemId) PriceInfo of a reagent, or of a material an item
--                                  disenchants into, from the auction side, the player's
--                                  own price first (never for a crafted item)
--   ProfitPrices:Market(itemId)    PriceInfo from the auction readers only, never the
--                                  player's own price (what a crafted item sells for)
--   ProfitPrices:AuctionatorPrice(itemId)       copper | nil: Auctionator's price alone,
--                                  however old it is
--   ProfitPrices:AuctionatorDisenchant(itemId)  copper | nil: what Auctionator says the item
--                                  brings when disenchanted
--   ProfitPrices:HasAuctionatorDisenchant()     whether it can tell. These three are for
--                                  the check in /lp diag profit disenchant; no figure uses them
--   ProfitPrices:Sources()         { auctionator = bool, tsm = bool }
--   ProfitPrices:HouseKey()        the auction house own prices belong to: the one
--                                  visited last (CharStore profitHouse), else the
--                                  player's (Client:AuctionHouseKey); nil if unknown
--   ProfitPrices:Yours(itemId)     { price, day } the player typed for this house, or nil
--   ProfitPrices:SetYours(itemId, copper | nil)
--                                  true | false, "noHouse" | "notPositive"; nil clears;
--                                  under 1 copper is refused. Drops the run's memo;
--                                  the caller then invalidates what it shows.
--   ProfitPrices:NoteScan()        auction prices were updated now, at this house;
--                                  nothing without a house key
--   ProfitPrices:ScanTime()        when that was last noted for this house
--                                  (server time), or nil
--
-- PriceInfo = { kind = "fixed" | "market" | "none", price = copper | nil,
--               source = text, ageDays = n | nil, tooOld = bool, disagree = bool,
--               dearer = copper | nil, yours = true | nil (the player's own price) }
--
-- Fixed: this character's own merchant record (VendorMemory keeps it under
-- CharStore), else the highest of TSM's, Auctionator's and the shipped list's
-- vendor price. The account-wide merchant memory is never read here.
-- Your price: db.global.profitYourPrices[houseKey][itemId] = { price, day }
-- (day = floor(Client:Now() / 86400), the day it was typed). Read only here:
-- the leveling planner's price chain never sees it. It is a price to BUY a
-- reagent at: the first reader of MARKET_ORDER for Lookup / BuyMarket only,
-- never for Market (what a crafted item sells for is never what the player typed; what the
-- dust, essences and shards are worth can be: one price an item). It counts as
-- of today, is never too old and never disputed; a vendor's fixed price still
-- wins over it.
-- Scan times: db.global.profitScans[houseKey] = server time.
-- Market: the first reader of MARKET_ORDER that answers. An Auctionator price
-- whose age is not known is not today's: it comes after TSM and is too old.
-- `disagree`: Auctionator's price and TSM's minimum buyout both exist and
-- differ by more than PriceManager.DISAGREE_RATIO; `dearer` is then the higher.
local ADDON_NAME, LazyProf = ...

local ProfitPrices = {}
LazyProf.ProfitPrices = ProfitPrices

local memo = {}         -- [itemId] = PriceInfo from Lookup, for one run
local buyMemo = {}      -- [itemId] = PriceInfo from BuyMarket, for one run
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

-- "1970-01-02" from a day number (days since 1970-01-01, UTC), by the civil
-- calendar: no time zone can move it.
local function DayText(day)
    local z = day + 719468
    local era = math.floor(z / 146097)
    local doe = z - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local d = doy - math.floor((153 * mp + 2) / 5) + 1
    local m = mp < 10 and mp + 3 or mp - 9
    local y = yoe + era * 400 + (m <= 2 and 1 or 0)
    return string.format("%04d-%02d-%02d", y, m, d)
end
ProfitPrices.DayText = DayText

-- A whole, finite number of copper, at least 1.
local function Copper(value)
    return type(value) == "number" and value == value and value >= 1 and value < math.huge
        and value == math.floor(value)
end

local function YourPrices()
    local db = LazyProf.db
    local global = db and db.global
    if not global then return nil end
    global.profitYourPrices = global.profitYourPrices or {}
    return global.profitYourPrices
end

function ProfitPrices:HouseKey()
    local charStore = LazyProf.CharStore
    local visited = charStore and charStore:Get().profitHouse
    if visited then return visited end
    local client = LazyProf.Client
    return client and client.AuctionHouseKey and client:AuctionHouseKey(false) or nil
end

function ProfitPrices:Yours(itemId)
    local house = self:HouseKey()
    local all = house and YourPrices()
    local houseTable = all and all[house]
    local entry = type(houseTable) == "table" and houseTable[itemId] or nil
    -- A hand-edited file may hold anything: only a whole number of copper counts.
    if type(entry) == "table" and Copper(entry.price) then
        return { price = entry.price, day = type(entry.day) == "number" and entry.day or nil }
    end
    return nil
end

function ProfitPrices:SetYours(itemId, copper)
    local house = self:HouseKey()
    local all = YourPrices()
    if not (house and all) then return false, "noHouse" end
    if copper ~= nil and not Copper(copper) then
        return false, "notPositive"
    end
    if copper == nil then
        if all[house] then
            all[house][itemId] = nil
            if next(all[house]) == nil then all[house] = nil end
        end
    else
        all[house] = all[house] or {}
        all[house][itemId] = { price = copper, day = math.floor(LazyProf.Client:Now() / 86400) }
    end
    self:BeginRun()
    -- A price of the player's own changes what a craft costs: the Profit tab judges again.
    if LazyProf.Profit and LazyProf.Profit.Invalidate then LazyProf.Profit:Invalidate() end
    return true
end

function ProfitPrices:NoteScan()
    local house = self:HouseKey()
    local global = LazyProf.db and LazyProf.db.global
    if not (house and global) then return end
    global.profitScans = global.profitScans or {}
    global.profitScans[house] = LazyProf.Client:Now()
end

function ProfitPrices:ScanTime()
    local house = self:HouseKey()
    local global = LazyProf.db and LazyProf.db.global
    local time = house and global and global.profitScans and global.profitScans[house]
    return type(time) == "number" and time or nil
end

ProfitPrices.MARKET_ORDER = { "yours", "auctionatorToday", "tsmMinBuyout", "auctionatorOlder" }

-- name -> function(itemId) -> price, ageDays | nil, label (nil price: no answer)
ProfitPrices.READERS = {
    yours = function(itemId)
        local mine = ProfitPrices:Yours(itemId)
        if not mine then return nil end
        return mine.price, 0, "your price, typed " .. (mine.day and DayText(mine.day) or "on a day not known")
    end,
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
    buyMemo = {}
    marketMemo = {}
end

local function Info(kind, price, source, ageDays, tooOld, disagree)
    return { kind = kind, price = price, source = source, ageDays = ageDays,
             tooOld = tooOld and true or false, disagree = disagree and true or false }
end

-- withYours: the player's own price is read (never for a crafted item).
local function ReadMarket(itemId, withYours)
    local disagree, dearer = false, nil
    local pm = LazyProf.PriceManager
    if pm and pm.Disagree then
        local auctionator, tsm = Auctionator(itemId), TsmMinBuyout(itemId)
        disagree = pm.Disagree(auctionator, tsm)
        if disagree then dearer = math.max(auctionator, tsm) end
    end
    for _, name in ipairs(ProfitPrices.MARKET_ORDER) do
        local reader = ProfitPrices.READERS[name]
        if reader and (withYours or name ~= "yours") then
            local price, ageDays, label = reader(itemId)
            if price and price > 0 and name == "yours" then
                -- The player's own price: of today, never disputed.
                local info = Info("market", price, label, 0, false, false)
                info.yours = true
                return info
            elseif price and price > 0 then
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
        -- Not "other": that is the account-wide merchant memory (another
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
        info = ReadMarket(itemId, false)
        marketMemo[itemId] = info
    end
    return info
end

function ProfitPrices:BuyMarket(itemId)
    local info = buyMemo[itemId]
    if not info then
        info = ReadMarket(itemId, true)
        buyMemo[itemId] = info
    end
    return info
end

function ProfitPrices:Lookup(itemId)
    local info = memo[itemId]
    if not info then
        info = ReadFixed(itemId) or self:BuyMarket(itemId)
        memo[itemId] = info
    end
    return info
end

function ProfitPrices:AuctionatorPrice(itemId)
    return (Auctionator(itemId))
end

function ProfitPrices:AuctionatorDisenchant(itemId)
    local provider = Provider("auctionator")
    return provider and provider:DisenchantPrice(itemId) or nil
end

function ProfitPrices:HasAuctionatorDisenchant()
    local provider = Provider("auctionator")
    return provider ~= nil and provider:HasDisenchantPrice()
end

function ProfitPrices:Sources()
    return { auctionator = Provider("auctionator") ~= nil, tsm = Provider("tsm") ~= nil }
end
