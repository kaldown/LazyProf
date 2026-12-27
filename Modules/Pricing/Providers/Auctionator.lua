-- Modules/Pricing/Providers/Auctionator.lua
local ADDON_NAME, LazyProf = ...

LazyProf.PriceProviders = LazyProf.PriceProviders or {}

LazyProf.PriceProviders.auctionator = {
    name = "Auctionator",

    IsAvailable = function(self)
        return Auctionator and Auctionator.API and Auctionator.API.v1
    end,

    -- Returns the price, no detail, and the number of days since Auctionator
    -- last saw a price for the item (its public API's GetAuctionAgeByItemID;
    -- nil when that call is missing or has no data).
    GetPrice = function(self, itemId)
        if not self:IsAvailable() then return nil end

        local api = Auctionator.API.v1
        local price = api.GetAuctionPriceByItemID("LazyProf", itemId)
        if not price then return nil end
        local ageDays
        if api.GetAuctionAgeByItemID then
            ageDays = api.GetAuctionAgeByItemID("LazyProf", itemId)
        end
        return price, nil, ageDays
    end,

    -- Whether its public API can tell what an item brings when disenchanted.
    HasDisenchantPrice = function(self)
        return self:IsAvailable() and Auctionator.API.v1.GetDisenchantPriceByItemID ~= nil or false
    end,

    -- What Auctionator says an item brings when disenchanted, in copper; nil without that
    -- call, without an answer or on an error.
    DisenchantPrice = function(self, itemId)
        if not self:HasDisenchantPrice() then return nil end
        local ok, price = pcall(Auctionator.API.v1.GetDisenchantPriceByItemID, "LazyProf", itemId)
        return ok and type(price) == "number" and price or nil
    end,

    -- Calls callback() each time Auctionator has saved new prices (a scan, a
    -- search), through its public API; nothing where it has no such call.
    Watch = function(self, callback)
        if not self:IsAvailable() then return end
        local api = Auctionator.API.v1
        if api.RegisterForDBUpdate then
            pcall(api.RegisterForDBUpdate, "LazyProf", callback)
        end
    end,
}
