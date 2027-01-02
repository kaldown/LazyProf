-- Modules/Pricing/Providers/Vendor.lua
-- Vendor BUY prices: what a reagent costs at a merchant. Looked up before any
-- market price (a vendor is a guaranteed supply at a fixed price). Sources,
-- in order:
--   1. what this character paid itself, reputation discount included
--      (CharStore:Get().vendorPrices, kept by Modules/Shopping/VendorMemory.lua);
--   2. the highest of what TSM and Auctionator recorded at merchants and the
--      vendor-reagent list shipped with the recipe data: a discount one of
--      them recorded with another character is not this one's price;
--   3. what another character of the account saw (VendorMemory:Get), when
--      nobody else knows the item: it is a vendor item all the same.
-- The Profit tab goes by 1 and 2 as well (Modules/Profit/Prices.lua).
-- GetPrice returns the price and where it came from ("seen", "TSM",
-- "Auctionator", "list", "other"); every one of them is reported as a vendor
-- price. Sources returns what each of them says, keyed by those names.
local ADDON_NAME, LazyProf = ...

LazyProf.PriceProviders = LazyProf.PriceProviders or {}

-- Each source: the price it knows (copper above 0), else nil.
local function Seen(itemId)
    local store = LazyProf.CharStore
    local mine = store and store:Get().vendorPrices
    local price = mine and mine[itemId]
    if price and price > 0 then return price end
end

local function FromOther(itemId)
    local memory = LazyProf.VendorMemory
    local price = memory and memory:Get(itemId)
    if price and price > 0 then return price end
end

local function FromTSM(itemId)
    if not TSM_API then return nil end
    local price = TSM_API.GetCustomPriceValue("vendorbuy", "i:" .. itemId)
    if price and price > 0 then return price end
end

local function FromAuctionator(itemId)
    if not (Auctionator and Auctionator.API and Auctionator.API.v1
            and Auctionator.API.v1.GetVendorPriceByItemID) then
        return nil
    end
    local price = Auctionator.API.v1.GetVendorPriceByItemID("LazyProf", itemId)
    if price and price > 0 then return price end
end

local function FromList(itemId)
    local CraftLib = _G.CraftLib
    local price = CraftLib and CraftLib.GetVendorBuyPrice and CraftLib:GetVendorBuyPrice(itemId)
    if price and price > 0 then return price end
end

LazyProf.PriceProviders.vendor = {
    name = "Vendor",

    IsAvailable = function(self)
        return true
    end,

    GetPrice = function(self, itemId)
        local sources = self:Sources(itemId)
        if sources.seen then return sources.seen, "seen" end
        local best, which
        for _, key in ipairs({ "TSM", "Auctionator", "list" }) do
            local price = sources[key]
            if price and (not best or price > best) then best, which = price, key end
        end
        if best then return best, which end
        if sources.other then return sources.other, "other" end
        return nil
    end,

    -- What every source says: { seen = n|nil, TSM = n|nil, Auctionator = n|nil, list = n|nil,
    -- other = n|nil }.
    Sources = function(self, itemId)
        return {
            seen = Seen(itemId),
            TSM = FromTSM(itemId),
            Auctionator = FromAuctionator(itemId),
            list = FromList(itemId),
            other = FromOther(itemId),
        }
    end,
}
