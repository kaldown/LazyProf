-- Modules/Pricing/Providers/Vendor.lua
-- Vendor BUY prices: what a reagent costs at a merchant. Looked up before any
-- market price (a vendor is a guaranteed supply at a fixed price). Sources,
-- in order:
--   1. prices LazyProf saw at merchants itself (Modules/Shopping/VendorMemory.lua):
--      what this character pays, reputation discount included;
--   2. TSM, then Auctionator, which record merchant prices as the player
--      visits merchants;
--   3. the vendor-reagent list shipped with the recipe data, where the client
--      has one.
-- GetPrice returns the price and where it came from ("seen", "TSM",
-- "Auctionator", "list"); every one of them is reported as a vendor price.
-- Sources returns what each of them says, keyed by those names.
local ADDON_NAME, LazyProf = ...

LazyProf.PriceProviders = LazyProf.PriceProviders or {}

-- Each source: the price it knows (copper above 0), else nil.
local function Seen(itemId)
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
        -- Seen at a merchant by LazyProf: the price this character pays,
        -- reputation discount included
        local price = Seen(itemId)
        if price then return price, "seen" end

        -- TSM tracks vendor buy prices when players visit merchants
        price = FromTSM(itemId)
        if price then return price, "TSM" end

        -- Auctionator also tracks vendor prices from merchant visits
        price = FromAuctionator(itemId)
        if price then return price, "Auctionator" end

        -- The shipped list of vendor-stocked reagents
        price = FromList(itemId)
        if price then return price, "list" end

        return nil
    end,

    -- What every source says: { seen = n|nil, TSM = n|nil, Auctionator = n|nil, list = n|nil }.
    Sources = function(self, itemId)
        return {
            seen = Seen(itemId),
            TSM = FromTSM(itemId),
            Auctionator = FromAuctionator(itemId),
            list = FromList(itemId),
        }
    end,
}
