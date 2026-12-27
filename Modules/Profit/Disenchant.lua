-- Modules/Profit/Disenchant.lua
-- What an item disenchants into, and what that is worth. Pure: item facts and prices are
-- arguments, the bands and lists come from Modules/Profit/DisenchantData.lua.
--
--   D.Of(itemId, facts, enchanting) -> { outcomes = { outcome, ... }, also } | nil, why
--       facts: as ProfitItems:Facts gives them (never nil: an item still loading is the
--       caller's to leave alone); enchanting: does this character have Enchanting?
--       outcome = { itemId, chance in whole percent, from, to }; also = an item that sometimes
--       comes out besides, never counted. The outcomes are the data's own tables: read only.
--       why, the first that holds:
--         "not"      the game marks it as not to be disenchanted
--         "unknown"  whether it is marked cannot be read
--         "unknown"  the client left out its quality, item level or class (-1)
--         "not"      no weapon or armour of quality 2 to 4, or in no band
--         "unknown"  what its band gives is not known
--         "bound"    it binds when picked up and this character has no Enchanting
--   D.Each(outcomes, prices, cutPercent) -> copper
--       what one item brings on average after the auction house's cut, rounded down once;
--       prices[i] = copper for one of outcomes[i], every one of them known
--   D.Expected(outcome, items) -> number
--       how many of this material come from that many items on average (a fraction)
local ADDON_NAME, LazyProf = ...

local D = {}
LazyProf.ProfitDisenchant = D

local function BandOf(facts)
    for _, band in ipairs(LazyProf.ProfitDisenchantData.bands) do
        if band.class == facts.class and band.quality == facts.quality
            and facts.level >= band.from and facts.level <= band.to then
            return band
        end
    end
    return nil
end

function D.Of(itemId, facts, enchanting)
    local data = LazyProf.ProfitDisenchantData
    if data.marked[itemId] then return nil, "not" end
    if data.unread[itemId] then return nil, "unknown" end
    if facts.quality == -1 or facts.level == -1 or facts.class == -1 then return nil, "unknown" end
    local band = BandOf(facts)
    if not band then return nil, "not" end
    if not band.outcomes then return nil, "unknown" end
    if LazyProf.ProfitItems.Bound(facts) and not enchanting then return nil, "bound" end
    return { outcomes = band.outcomes, also = band.also }
end

-- chance / 100 x (from + to) / 2 x price x (100 - cut) / 100, in whole numbers to the end.
function D.Each(outcomes, prices, cutPercent)
    local sum = 0
    for i, outcome in ipairs(outcomes) do
        sum = sum + outcome[2] * (outcome[3] + outcome[4]) * prices[i]
    end
    return math.floor(sum * (100 - cutPercent) / 20000)
end

function D.Expected(outcome, items)
    return items * outcome[2] * (outcome[3] + outcome[4]) / 200
end
