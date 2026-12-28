-- Core/CharStore.lua
-- Planner data that belongs to one character: target skill and pinned recipes
-- per profession, craft-or-buy choices, the last tab used.
--
-- It is stored account-wide under the character's GUID
-- (LazyProfDB.global.characters[guid]) instead of in the per-character part of
-- the saved variables, because that part is keyed by character and realm name
-- and a realm name is not a stable key on every client (WoW Forever reports a
-- shard name there). A GUID is stable on all of them.
--
--   CharStore:Guid()              this character's GUID; nil very early in loading
--   CharStore:Get()               this character's table
--   CharStore:Profession(key)     { target = number|nil, pins = { {from, to, recipeId}, ... },
--                                   route = the route kept last (ranges like pins, plus `at`,
--                                   the skill it was planned from), or nil,
--                                   green = "yes" | "no" | nil, the player's answer to
--                                   the offer of green recipes (Pathfinder:SetGreen),
--                                   profitOrder = the shopping order of the profit view, or nil;
--                                   read and changed only through Modules/Profit/Order.lua,
--                                   hiddenRecipes = { [recipe id] = true } he took out of the
--                                   Profit tab's list, or nil (Modules/Profit/Hidden.lua) }
--   Field profitHouse: the auction house visited last, as Client:AuctionHouseKey(true)
--   names it at AUCTION_HOUSE_SHOW (Core/Init.lua), or nil; the profit view's own
--   prices are read for it (Modules/Profit/Prices.lua).
--
-- Before the GUID or the database exists (very early in loading) both return
-- a working table that is simply not saved.
local ADDON_NAME, LazyProf = ...

local CharStore = {}
LazyProf.CharStore = CharStore

local function NewCharacter()
    return {
        professions = {},     -- [profKey] = { target, pins, route (the route kept last, Pathfinder:RouteRanges), green }
        craftChoices = {},    -- [itemId] = "craft" | "buy" (absent: automatic)
        vendorPrices = {},    -- [itemId] = copper per item this character pays at a merchant (VendorMemory)
    }
end

-- Used while nothing can be saved yet; dropped as soon as a real table exists.
local unsaved = nil

function CharStore:Guid()
    return UnitGUID and UnitGUID("player") or nil
end

function CharStore:Get()
    local global = LazyProf.db and LazyProf.db.global
    local guid = self:Guid()
    if not (global and guid) then
        unsaved = unsaved or NewCharacter()
        return unsaved
    end
    global.characters = global.characters or {}
    local record = global.characters[guid]
    if not record then
        record = NewCharacter()
        global.characters[guid] = record
    end
    -- Saved tables written by an older build may miss a field.
    record.professions = record.professions or {}
    record.craftChoices = record.craftChoices or {}
    record.vendorPrices = record.vendorPrices or {}
    record.trainerFees = record.trainerFees or {}
    return record
end

function CharStore:Profession(profKey)
    local professions = self:Get().professions
    local record = professions[profKey]
    if not record then
        record = { pins = {} }
        professions[profKey] = record
    end
    record.pins = record.pins or {}
    return record
end
