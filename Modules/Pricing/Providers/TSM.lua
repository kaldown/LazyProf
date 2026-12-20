-- Modules/Pricing/Providers/TSM.lua
local ADDON_NAME, LazyProf = ...
local Constants = LazyProf.Constants

LazyProf.PriceProviders = LazyProf.PriceProviders or {}

LazyProf.PriceProviders.tsm = {
    name = "TSM",

    IsAvailable = function(self)
        return TSM_API ~= nil
    end,

    -- Returns the price and the TSM price source key that gave it (the
    -- selected one or the fallback that answered). TSM does not tell other
    -- addons when its data was synced, so there is no age.
    GetPrice = function(self, itemId)
        if not self:IsAvailable() then return nil end

        local itemString = "i:" .. itemId

        -- Use the user-selected price source
        local selectedSource = LazyProf.db and LazyProf.db.profile.tsmPriceSource
            or Constants.TSM_PRICE_SOURCE.MIN_BUYOUT

        local price = TSM_API.GetCustomPriceValue(selectedSource, itemString)
        local usedSource = selectedSource

        -- Fallback chain if primary source returns nothing
        -- Note: TSM returns 0 when there's no data (can't list items for 0 copper)
        if not price or price == 0 then
            -- Try other sources as fallback
            local fallbacks = {
                Constants.TSM_PRICE_SOURCE.RECENT,
                Constants.TSM_PRICE_SOURCE.MIN_BUYOUT,
                Constants.TSM_PRICE_SOURCE.MARKET,
                Constants.TSM_PRICE_SOURCE.REGION_AVG,
            }
            for _, source in ipairs(fallbacks) do
                if source ~= selectedSource then
                    price = TSM_API.GetCustomPriceValue(source, itemString)
                    if price and price > 0 then
                        usedSource = source
                        break
                    end
                end
            end
        end

        -- Return nil if no valid price found (0 means no data in TSM)
        if not price or price == 0 then
            return nil
        end

        return price, usedSource
    end,

    -- The current minimum buyout only (what can be bought now), or nil. No
    -- fallback: an average is not a price anybody charges today.
    MinBuyout = function(self, itemId)
        if not self:IsAvailable() then return nil end
        local price = TSM_API.GetCustomPriceValue("DBMinBuyout", "i:" .. itemId)
        if not price or price <= 0 then return nil end
        return price
    end,
}
