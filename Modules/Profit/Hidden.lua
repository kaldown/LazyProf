-- Modules/Profit/Hidden.lua
-- The recipes the player has taken out of the Profit tab's list, by hand and one by one.
-- Kept per character and profession in CharStore:Profession(profKey).hiddenRecipes
-- ({ [recipe id] = true }) until he puts them back; nothing else hides or shows one.
--
--   H:Ids(profKey) -> { [recipe id] = true }     a copy, never nil
--   H:Set(profKey, id, hidden) -> bool           false (nothing changed) for what is no id
--   H:Shown(profKey) -> bool, H:Show(profKey, on)
--       "Show hidden": do they stand in the list for now? Not saved: off after a login
--
-- A save is not trusted: what is no recipe id with `true` reads as absent.
local ADDON_NAME, LazyProf = ...

local H = {}
LazyProf.ProfitHidden = H

local shown = {}

local function IsId(id)
    return type(id) == "number" and id >= 1 and id <= 2 ^ 31 and id == math.floor(id)
end

function H:Ids(profKey)
    local saved, ids = LazyProf.CharStore:Profession(profKey).hiddenRecipes, {}
    for id, hidden in pairs(type(saved) == "table" and saved or {}) do
        if hidden == true and IsId(id) then ids[id] = true end
    end
    return ids
end

function H:Set(profKey, id, hidden)
    if not IsId(id) then return false end
    local ids = self:Ids(profKey)
    ids[id] = hidden and true or nil
    LazyProf.CharStore:Profession(profKey).hiddenRecipes = next(ids) and ids or nil
    return true
end

function H:Shown(profKey) return shown[profKey] or false end

function H:Show(profKey, on) shown[profKey] = on and true or nil end
