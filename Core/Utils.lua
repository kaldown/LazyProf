-- Core/Utils.lua
local ADDON_NAME, LazyProf = ...

LazyProf.Utils = {}
local Utils = LazyProf.Utils

-- Deep copy a table
function Utils.DeepCopy(orig)
    local copy
    if type(orig) == "table" then
        copy = {}
        for k, v in pairs(orig) do
            copy[Utils.DeepCopy(k)] = Utils.DeepCopy(v)
        end
        setmetatable(copy, Utils.DeepCopy(getmetatable(orig)))
    else
        copy = orig
    end
    return copy
end

-- Sum values in a table by key
function Utils.Sum(tbl, key)
    local total = 0
    for _, v in ipairs(tbl) do
        total = total + (v[key] or 0)
    end
    return total
end

-- Filter table by predicate
function Utils.Filter(tbl, predicate)
    local result = {}
    for _, v in ipairs(tbl) do
        if predicate(v) then
            table.insert(result, v)
        end
    end
    return result
end

-- Find minimum by scorer function
function Utils.MinBy(tbl, scorer)
    local minItem, minScore = nil, math.huge
    for _, item in ipairs(tbl) do
        local score = scorer(item)
        if score < minScore then
            minItem, minScore = item, score
        end
    end
    return minItem, minScore
end

-- Format copper as gold string
-- What the earlier crafts of a path made, for its later runs to use (one
-- item per craft is assumed). Taken first made, first used.
--   pool.Add(itemId, count, owner)   record crafts; owner is passed back
--   pool.Take(itemId, want, onTake)  take up to `want`; calls onTake(owner, n)
--                                    for each part taken; returns the number
--   pool.Left(itemId)                how many are still there
function Utils.MadePool()
    local parts = {}
    local pool = {}
    function pool.Add(itemId, count, owner)
        if not itemId or not count or count <= 0 then return end
        local list = parts[itemId]
        if not list then
            list = {}
            parts[itemId] = list
        end
        list[#list + 1] = { owner = owner, left = count }
    end
    function pool.Take(itemId, want, onTake)
        local list = parts[itemId]
        local taken = 0
        if not list then return 0 end
        for _, part in ipairs(list) do
            if taken >= want then break end
            local n = math.min(part.left, want - taken)
            if n > 0 then
                part.left = part.left - n
                taken = taken + n
                if onTake then onTake(part.owner, n) end
            end
        end
        return taken
    end
    function pool.Left(itemId)
        local left = 0
        for _, part in ipairs(parts[itemId] or {}) do left = left + part.left end
        return left
    end
    return pool
end

function Utils.FormatMoney(copper)
    if not copper or copper == 0 then
        return "0c"
    end
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local cop = copper % 100

    local str = ""
    if gold > 0 then str = str .. gold .. "g " end
    if silver > 0 then str = str .. silver .. "s " end
    if cop > 0 or str == "" then str = str .. cop .. "c" end
    return str:trim()
end

-- Money for narrow table columns: the two largest units only ("12g 34s",
-- "34s 5c"), gold alone from 100g up. Rounded to whole copper first.
function Utils.FormatMoneyShort(copper)
    if not copper or copper <= 0 then
        return "0c"
    end
    copper = math.floor(copper + 0.5)
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local cop = copper % 100
    if gold >= 100 then
        return gold .. "g"
    elseif gold > 0 then
        return silver > 0 and (gold .. "g " .. silver .. "s") or (gold .. "g")
    elseif silver > 0 then
        return cop > 0 and (silver .. "s " .. cop .. "c") or (silver .. "s")
    end
    return cop .. "c"
end

local floor = math.floor

-- Sums of chances come out this close to a whole skill, not on it.
local SKILL_ROUNDING = 1e-6

-- A planned skill that is a rounding error off a whole skill is that skill.
function Utils.SnapSkill(skill)
    local whole = math.floor(skill + 0.5)
    return math.abs(skill - whole) <= SKILL_ROUNDING and whole or skill
end

-- Skill-up probability: continuous linear interpolation from yellow to gray.
--
-- Formula: chance = (gray - point) / (gray - yellow), at most 1; 0 from gray on
--
-- This replaces the old flat model (orange=100%, yellow=50%, green=25%, gray=0%).
-- The real WoW formula is a smooth linear decline: 100% at the yellow threshold,
-- ~50% at the green threshold, down to gray, where it is 0%. No discrete color-band steps.
--
-- Source: Wowpedia "Profession" article, AzerothCore issue #14518,
--         Wowhead comment #479890 on spell 56462.
--
-- effectiveSkill: player's current skill minus any racial bonus (caller handles this)
-- skillRange: recipe's { orange, yellow, green, gray } threshold table
-- Returns: 0.0 to 1.0 (probability of gaining a skill point per craft)
function Utils.GetSkillUpChance(effectiveSkill, skillRange)
    local gray = skillRange.gray
    local yellow = skillRange.yellow
    -- A real skill is a whole number: a planned one with a fraction has the
    -- chance of the point it is in.
    local point = math.floor(effectiveSkill + SKILL_ROUNDING)

    -- Guard: degenerate recipe where yellow >= gray has no valid skillup range,
    -- and a gray recipe gives nothing
    if yellow >= gray or point >= gray then
        return 0
    end

    -- Over 1.0 in the orange range (point < yellow) -> 100%
    return math.min(1, (gray - point) / (gray - yellow))
end

-- The skill one craft brings `skill` to on average (racialBonus: as above, the
-- colours move up by it). A point takes 1 / chance crafts; where a craft fills
-- a point, what is left of it counts at the next point's chance. So N crafts
-- in a row get exactly as far as N crafts do on average, and never past gray.
-- A plan asks this some ten thousand times: the chance is GetSkillUpChance's,
-- worked out here (scripts/test_crafts.lua holds the two together).
function Utils.SkillAfterCraft(skill, skillRange, racialBonus)
    racialBonus = racialBonus or 0
    local gray, yellow = skillRange.gray, skillRange.yellow
    local craft = yellow < gray and 1 or 0   -- the part of the craft not used yet
    while craft > SKILL_ROUNDING do
        local point = floor(skill - racialBonus + SKILL_ROUNDING)
        if point >= gray then break end
        local chance = point <= yellow and 1 or (gray - point) / (gray - yellow)
        local pointEnd = floor(skill + SKILL_ROUNDING) + 1
        local toFill = (pointEnd - skill) / chance
        if toFill > craft then
            skill = skill + craft * chance
            break
        end
        skill, craft = pointEnd, craft - toFill
    end
    return Utils.SnapSkill(skill)
end

-- The crafts it takes on average from `skill` to `stopAt`, or to gray when that
-- comes first: 1 / chance for every point begun. Worked out as above.
function Utils.CraftsUntil(skill, stopAt, skillRange, racialBonus)
    local gray, yellow = skillRange.gray, skillRange.yellow
    local crafts = 0
    if yellow >= gray then return crafts end
    while skill < stopAt do
        local point = floor(skill - racialBonus + SKILL_ROUNDING)
        if point >= gray then break end
        crafts = crafts + (point <= yellow and 1 or 1 / ((gray - point) / (gray - yellow)))
        skill = skill + 1
    end
    return crafts
end

-- Get skill color based on current skill vs recipe ranges
function Utils.GetSkillColor(currentSkill, skillRange)
    if currentSkill < skillRange.orange then
        return "orange"
    elseif currentSkill < skillRange.yellow then
        return "orange"
    elseif currentSkill < skillRange.green then
        return "yellow"
    elseif currentSkill < skillRange.gray then
        return "green"
    else
        return "gray"
    end
end

-- Check if table contains value
function Utils.Contains(tbl, value)
    for _, v in ipairs(tbl) do
        if v == value then return true end
    end
    return false
end

-- Build neutral min-max skill brackets from a profession's milestones.
-- {75,150,225,300} -> {{min=1,max=75,name="1-75"}, {min=75,max=150,name="75-150"}, ...}
-- Labels are plain "min-max" (no rank names, no Unicode) so phased caps render correctly.
function Utils.BuildSkillBrackets(milestones)
    local brackets = {}
    local prev = 1
    for _, m in ipairs(milestones or {}) do
        if m > prev then
            table.insert(brackets, { min = prev, max = m, name = prev .. "-" .. m })
            prev = m
        end
    end
    return brackets
end

-- Get player faction ("Alliance" or "Horde") from the client, not from a race
-- list: WoW Forever adds a playable race (Skyborne) no list here knows.
function Utils.GetPlayerFaction()
    local faction = UnitFactionGroup("player")
    return faction
end

-- Get vendors filtered by faction (returns array)
function Utils.GetVendorsForFaction(source, faction, showAll)
    if not source or not source.vendors then return {} end
    if showAll then return source.vendors end

    local filtered = {}
    for _, vendor in ipairs(source.vendors) do
        if not vendor.faction or vendor.faction == faction or vendor.faction == "Neutral" then
            table.insert(filtered, vendor)
        end
    end
    return filtered
end

-- Count total vendors for a source
function Utils.GetVendorCount(source)
    if not source or not source.vendors then return 0 end
    return #source.vendors
end

-- Active CraftLib client profile ("VANILLA", "SOD", "TBC", "WOTLK", "FOREVER"),
-- nil when CraftLib has no data for this client. The dependency check stops
-- the addon in that case, so callers below only meet nil in tests.
local function ActiveProfile()
    local CraftLib = _G.CraftLib
    return CraftLib and CraftLib.GetActiveProfile and CraftLib:GetActiveProfile() or nil
end

Utils.GetActiveProfile = ActiveProfile

-- Wowhead site branch per profile: Vanilla/SoD live on /classic, TBC on /tbc,
-- WotLK on /wotlk, WoW Forever on /forever. No profile: /classic (no guess
-- of a later expansion).
local WOWHEAD_BRANCH = {
    VANILLA = "classic",
    SOD = "classic",
    TBC = "tbc",
    WOTLK = "wotlk",
    FOREVER = "forever",
}

local function WowheadBranch()
    return WOWHEAD_BRANCH[ActiveProfile()] or "classic"
end

-- Get the Wowhead URL for a spell, on the flavor-correct site branch.
function Utils.GetWowheadUrl(spellId)
    return "https://www.wowhead.com/" .. WowheadBranch() .. "/spell=" .. tostring(spellId)
end

-- Get the Wowhead URL for an item, on the flavor-correct site branch.
function Utils.GetWowheadItemUrl(itemId)
    return "https://www.wowhead.com/" .. WowheadBranch() .. "/item=" .. tostring(itemId)
end

-- "<amount> <name>" for a currency price table, nil when there is none.
function Utils.FormatCurrency(currency)
    if type(currency) ~= "table" or not currency.name then return nil end
    return tostring(currency.amount or 0) .. " " .. currency.name
end

-- Would the player have to pay a trainer for this recipe, and how much is not known?
-- The WoW Forever recipe data has no trainer fees: one is known only once a trainer who
-- teaches the recipe was visited (TrainerMemory). A cost of 0 is a known one. Whatever adds
-- up or shows what a recipe costs asks this, so an unknown fee is never a silent nothing.
function Utils.FeeUnknown(recipe)
    local info = recipe and not recipe.learned and recipe._sourceInfo
    return (info and info.type == "trainer" and info.cost == nil) and true or false
end

-- Get human-readable description for recipe source (short version for list display)
function Utils.GetSourceDescription(source)
    local base = Utils.GetBaseSourceDescription(source)
    local currencyText = source and Utils.FormatCurrency(source.currency)
    if currencyText and (source.type == "vendor" or source.type == "reputation") then
        return base .. ": " .. currencyText
    end
    return base
end

function Utils.GetBaseSourceDescription(source)
    if not source then return "Unknown" end

    local sourceType = source.type

    if sourceType == "trainer" then
        -- For trainers, show specific NPC if available, otherwise generic
        if source.npcName and source.npcName ~= "Any Cooking Trainer" then
            return source.npcName
        end
        return source.npcName or "Any Trainer"

    elseif sourceType == "vendor" then
        -- For vendors, show count or specific vendor if only one
        if source.vendors then
            local count = #source.vendors
            if count == 1 then
                local v = source.vendors[1]
                return v.npcName .. " (" .. v.location .. ")"
            else
                -- Filter by player faction for display count
                local playerFaction = Utils.GetPlayerFaction()
                local forFaction = Utils.GetVendorsForFaction(source, playerFaction, false)
                local factionCount = #forFaction
                if factionCount > 0 then
                    return factionCount .. " vendor" .. (factionCount > 1 and "s" or "")
                else
                    return count .. " vendor" .. (count > 1 and "s" or "") .. " (other faction)"
                end
            end
        end
        return source.npcName or "Vendor"

    elseif sourceType == "quest" then
        if source.questName then
            return "Quest: " .. source.questName
        end
        return "Quest"

    elseif sourceType == "drop" then
        if source.npcName then
            return "Drop: " .. source.npcName
        end
        return "World Drop"

    elseif sourceType == "world_drop" then
        return "World Drop"

    elseif sourceType == "reputation" then
        if source.factionName and source.level then
            return source.factionName .. " (" .. source.level .. ")"
        end
        return "Reputation"

    elseif sourceType == "discovery" then
        return "Discovery"

    elseif sourceType == "unknown" then
        return "Unknown source"
    end

    return sourceType or "Unknown"
end

-- Get detailed source info for side panel
function Utils.GetSourceDetails(source, showAllFactions)
    if not source then return nil end

    local details = {
        type = source.type,
        vendors = {},
        quest = nil,
        trainer = nil,
    }

    if source.type == "vendor" and source.vendors then
        local playerFaction = Utils.GetPlayerFaction()
        details.vendors = Utils.GetVendorsForFaction(source, playerFaction, showAllFactions)
        details.recipeItemId = source.itemId
        details.cost = source.cost
        details.currency = source.currency

    elseif source.type == "quest" then
        details.quest = {
            id = source.questId,
            name = source.questName,
            location = source.location,
            faction = source.faction,
        }

    elseif source.type == "trainer" then
        details.trainer = {
            npcName = source.npcName,
            cost = source.trainingCost or source.cost,
            note = source.note,
        }
    end

    return details
end

-- Racial profession bonuses by client profile. TBC races (Draenei, Blood Elf) do
-- not exist on Vanilla/SoD, so those profiles get only the Classic-race bonus.
-- WotLK adds no new playable races, so WOTLK == TBC here.
-- FOREVER: no race has a profession bonus there (checked in game on
-- 2026-11-23: a gnome has no +15 Engineering), so its table is empty.
local RACIAL_PROFESSION_BONUSES = {
    VANILLA = { Gnome = { profession = "engineering", bonus = 15 } },
    SOD     = { Gnome = { profession = "engineering", bonus = 15 } },
    TBC = {
        Gnome = { profession = "engineering", bonus = 15 },
        BloodElf = { profession = "enchanting", bonus = 10 },
        Draenei = { profession = "jewelcrafting", bonus = 5 },
    },
    WOTLK = {
        Gnome = { profession = "engineering", bonus = 15 },
        BloodElf = { profession = "enchanting", bonus = 10 },
        Draenei = { profession = "jewelcrafting", bonus = 5 },
    },
    FOREVER = {},
}

-- Get racial profession bonus for current player and profession
-- Returns bonus amount (0 if no racial bonus applies)
function Utils.GetRacialProfessionBonus(professionKey)
    if not professionKey then return 0 end

    -- No profile (unsupported client): no bonus rather than a guessed table.
    local byRace = RACIAL_PROFESSION_BONUSES[ActiveProfile()]
    if not byRace then return 0 end

    local _, race = UnitRace("player")
    local racialData = byRace[race]

    if racialData and racialData.profession == professionKey:lower() then
        return racialData.bonus
    end

    return 0
end

-- Get player race name (for UI display)
function Utils.GetPlayerRace()
    local _, race = UnitRace("player")
    return race
end

-- Add combat lockdown handling to a frame.
-- Registers PLAYER_REGEN_DISABLED/ENABLED to auto-hide during combat and restore after.
-- Call once after the frame is created.
-- restore: optional function(frame) run when combat ends instead of the plain
-- "show again if it was shown before combat" (the panel shell passes its own).
function Utils.AddCombatLockdown(frame, restore)
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:HookScript("OnEvent", function(self, event)
        if event == "PLAYER_REGEN_DISABLED" then
            if self:IsShown() then
                self._wasShownBeforeCombat = true
                self:Hide()
            end
        elseif event == "PLAYER_REGEN_ENABLED" then
            if restore then
                restore(self)
            elseif self._wasShownBeforeCombat then
                self._wasShownBeforeCombat = nil
                self:Show()
            end
        end
    end)
end

-- Get item info with caching
local itemCache = {}
function Utils.GetItemInfo(itemId)
    if itemCache[itemId] then
        return unpack(itemCache[itemId])
    end
    local name, link, _, _, _, _, _, _, _, icon = LazyProf.Client:GetItemInfo(itemId)
    if name then
        itemCache[itemId] = {name, link, icon}
        return name, link, icon
    end
    return nil
end
