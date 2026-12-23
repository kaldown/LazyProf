-- Modules/Recipes/Cooldowns.lua
-- Recipes the planner never chooses by itself: those on a long cooldown (an
-- hour or more; Mooncloth, the transmutes) and those that take a material only
-- such a cooldown makes (Mooncloth, Arcanite Bar, Refined Deeprock Salt and
-- what is made from it). Learned or not, material owned or not: they stay
-- among the other recipes and the player's own choice (a pin, "I craft it")
-- still uses them.
--
-- What has a long cooldown is CraftLib's data, per client (GetRecipeCooldown,
-- GetCooldownItem). A CraftLib without these functions: no rule.
--
--   Cooldowns:Of(recipe)      nil, or why the recipe is left out:
--                             { seconds, itemId, name } - itemId is the
--                             material, nil for a cooldown of its own; name
--                             the material's or the recipe's
--   Cooldowns:Makes(recipe)   does the recipe itself have a long cooldown?
--   Cooldowns:Direct(itemId)  is the item on the list with a maker that has
--                             the cooldown (not made from another listed one)?
local ADDON_NAME, LazyProf = ...

local Cooldowns = {}
LazyProf.Cooldowns = Cooldowns

-- The answers by recipe id (false: not left out), for one CraftLib and
-- profile: the planner asks for every candidate at every step.
local memo, memoLib, memoProfile = {}, nil, nil

local function OwnCooldown(lib, recipe)
    return lib and lib.GetRecipeCooldown and lib:GetRecipeCooldown(recipe.id) or nil
end

local function ItemEntry(lib, itemId)
    return lib and lib.GetCooldownItem and lib:GetCooldownItem(itemId) or nil
end

-- Its own cooldown first; else the listed reagent with the longest one (the
-- first of equals).
local function Work(lib, recipe)
    local own = OwnCooldown(lib, recipe)
    if own then
        return { seconds = own, name = recipe.name }
    end
    local found
    for _, reagent in ipairs(recipe.reagents or {}) do
        local entry = ItemEntry(lib, reagent.itemId)
        if entry and (not found or entry.seconds > found.seconds) then
            found = { seconds = entry.seconds, itemId = reagent.itemId, name = reagent.name }
        end
    end
    return found
end

function Cooldowns:Of(recipe)
    local lib = _G.CraftLib
    if not (lib and lib.GetRecipeCooldown and lib.GetCooldownItem) then return nil end
    local profile = lib.GetActiveProfile and lib:GetActiveProfile() or nil
    if lib ~= memoLib or profile ~= memoProfile then
        memo, memoLib, memoProfile = {}, lib, profile
    end
    local known = memo[recipe.id]
    if known == nil then
        known = Work(lib, recipe) or false
        memo[recipe.id] = known
    end
    return known or nil
end

function Cooldowns:Makes(recipe)
    return OwnCooldown(_G.CraftLib, recipe) ~= nil
end

function Cooldowns:Direct(itemId)
    local entry = ItemEntry(_G.CraftLib, itemId)
    return entry ~= nil and entry.via == nil
end
