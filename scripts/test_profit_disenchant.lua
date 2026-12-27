-- scripts/test_profit_disenchant.lua
--
-- What an item disenchants into and what that is worth: the bands and lists of
-- DisenchantData.lua, the rule and the sums of Disenchant.lua.
--
-- Run from the addon root:  lua5.1 scripts/test_profit_disenchant.lua

package.path = "./?.lua;" .. package.path
local T = require("scripts.lib.check").new()

local LazyProf = {}
for _, file in ipairs({ "Items", "DisenchantData", "Disenchant" }) do
    assert(loadfile("Modules/Profit/" .. file .. ".lua"))("LazyProf", LazyProf)
end
local Data, D = LazyProf.ProfitDisenchantData, LazyProf.ProfitDisenchant

local WEAPON, ARMOUR = 2, 4
local GREEN, BLUE, EPIC = 2, 3, 4
local PLAIN = 1  -- an item id in neither list

local function facts(class, quality, level, bind)
    return { sell = 1, bind = bind or 2, quality = quality, level = level, class = class }
end

-- "10940:80:1-2 10938:20:1-2", or the reason.
local function told(itemId, itemFacts, enchanting)
    local found, why = D.Of(itemId, itemFacts, enchanting)
    if not found then return why end
    local parts = {}
    for i, o in ipairs(found.outcomes) do parts[i] = string.format("%d:%d:%d-%d", o[1], o[2], o[3], o[4]) end
    return table.concat(parts, " ") .. (found.also and (" also " .. found.also) or "")
end

local function count(set)
    local n = 0
    for id, value in pairs(set) do
        if type(id) == "number" and value == true then n = n + 1 end
    end
    return n
end

T.section("data", function()
    T.eq("data: the build", Data.build, "1.60.1.71619")
    T.eq("data: marked items", count(Data.marked), 10)
    T.eq("data: items whose mark cannot be read", count(Data.unread), 285)
    local both = 0
    for id in pairs(Data.marked) do if Data.unread[id] then both = both + 1 end end
    T.eq("data: no item in both lists", both, 0)

    local groups = {}
    for _, band in ipairs(Data.bands) do
        local name = band.class .. "/" .. band.quality .. " " .. band.from .. "-" .. band.to
        if band.outcomes then
            local sum, sane = 0, #band.outcomes > 0
            for _, o in ipairs(band.outcomes) do
                sum = sum + o[2]
                sane = sane and #o == 4 and o[2] > 0 and o[3] >= 1 and o[3] <= o[4]
            end
            T.check("data: " .. name .. " sums to 100", sum == 100 and sane, sum)
        else
            T.check("data: " .. name .. " is not known", band.outcomes == false and band.quality == BLUE
                and band.to <= 20)
        end
        local key = band.class .. "/" .. band.quality
        groups[key] = groups[key] or {}
        table.insert(groups[key], band)
    end
    local first = { [GREEN] = 5, [BLUE] = 5, [EPIC] = 40 }
    for _, class in ipairs({ WEAPON, ARMOUR }) do
        for quality, from in pairs(first) do
            local key = class .. "/" .. quality
            local bands = groups[key] or {}
            groups[key] = nil
            table.sort(bands, function(a, b) return a.from < b.from end)
            local nextFrom, joined = from, true
            for _, band in ipairs(bands) do
                joined = joined and band.from == nextFrom and band.to >= band.from
                nextFrom = band.to + 1
            end
            T.check("data: " .. key .. " runs from " .. from .. " to 99 without hole or overlap",
                joined and nextFrom == 100, nextFrom)
        end
    end
    T.check("data: no other class or quality", next(groups) == nil, next(groups))
end)

T.section("of: every band", function()
    -- level = { armour, weapon }
    local green = {
        [5]  = { "10940:80:1-2 10938:20:1-2", "10940:20:1-2 10938:80:1-2" },
        [16] = { "10940:75:2-3 10939:20:1-2 10978:5:1-1", "10940:20:2-3 10939:75:1-2 10978:5:1-1" },
        [21] = { "10940:75:4-6 10998:15:1-2 10978:10:1-1", "10940:15:4-6 10998:75:1-2 10978:10:1-1" },
        [26] = { "11083:75:1-2 11082:20:1-2 11084:5:1-1", "11083:20:1-2 11082:75:1-2 11084:5:1-1" },
        [31] = { "11083:75:2-5 11134:20:1-2 11138:5:1-1", "11083:20:2-5 11134:75:1-2 11138:5:1-1" },
        [36] = { "11137:75:1-2 11135:20:1-2 11139:5:1-1", "11137:20:1-2 11135:75:1-2 11139:5:1-1" },
        [41] = { "11137:75:2-5 11174:20:1-2 11177:5:1-1", "11137:20:2-5 11174:75:1-2 11177:5:1-1" },
        [46] = { "11176:75:1-2 11175:20:1-2 11178:5:1-1", "11176:20:1-2 11175:75:1-2 11178:5:1-1" },
        [51] = { "11176:75:2-5 16202:22:1-2 14343:3:1-1", "11176:22:2-5 16202:75:1-2 14343:3:1-1" },
        [56] = { "16204:75:1-2 16203:22:1-2 14344:3:1-1", "16204:22:1-2 16203:75:1-2 14344:3:1-1" },
        [61] = { "16204:75:2-5 16203:22:2-3 14344:3:1-1", "16204:22:2-5 16203:75:2-3 14344:3:1-1" },
    }
    local last = { [5] = 15, [61] = 99 }
    for from, want in pairs(green) do
        for _, level in ipairs({ from, last[from] or from + 4 }) do
            T.eq("green armour " .. level, told(PLAIN, facts(ARMOUR, GREEN, level)), want[1])
            T.eq("green weapon " .. level, told(PLAIN, facts(WEAPON, GREEN, level)), want[2])
        end
    end
    local same = {
        { BLUE, 5, 20, "unknown" },
        { BLUE, 21, 25, "10978:100:1-1" }, { BLUE, 26, 30, "11084:100:1-1" },
        { BLUE, 31, 35, "11138:100:1-1" }, { BLUE, 36, 40, "11139:100:1-1" },
        { BLUE, 41, 45, "11177:100:1-1" }, { BLUE, 46, 50, "11178:100:1-1" },
        { BLUE, 51, 55, "14343:100:1-1" }, { BLUE, 56, 99, "14344:100:1-1" },
        { EPIC, 40, 45, "11177:100:2-4" }, { EPIC, 46, 50, "11178:100:2-4" },
        { EPIC, 51, 55, "14343:100:2-4" }, { EPIC, 56, 60, "20725:100:1-1" },
        { EPIC, 61, 99, "20725:100:1-1 also 274030" },
    }
    for _, row in ipairs(same) do
        for _, class in ipairs({ WEAPON, ARMOUR }) do
            for _, level in ipairs({ row[2], row[3] }) do
                T.eq("class " .. class .. " quality " .. row[1] .. " level " .. level,
                    told(PLAIN, facts(class, row[1], level)), row[4])
            end
        end
    end
end)

T.section("of: reasons", function()
    T.eq("of: Dragonscale Gauntlets", told(8347, facts(ARMOUR, BLUE, 45)), "11177:100:1-1")
    T.eq("of: quality 1", told(PLAIN, facts(ARMOUR, 1, 45)), "not")
    T.eq("of: quality 5", told(PLAIN, facts(ARMOUR, 5, 45)), "not")
    T.eq("of: no gear", told(PLAIN, facts(0, GREEN, 45)), "not")
    T.eq("of: under the first band", told(PLAIN, facts(ARMOUR, GREEN, 4)), "not")
    T.eq("of: epic under its first band", told(PLAIN, facts(ARMOUR, EPIC, 39)), "not")
    T.eq("of: the client left out everything", told(PLAIN, facts(-1, -1, -1)), "unknown")
    T.eq("of: the client left out the quality", told(PLAIN, facts(ARMOUR, -1, 45)), "unknown")
    T.eq("of: the client left out the level", told(PLAIN, facts(ARMOUR, BLUE, -1)), "unknown")
    T.eq("of: the client left out the class", told(PLAIN, facts(-1, BLUE, 45)), "unknown")
    T.eq("of: left out and bound", told(PLAIN, facts(ARMOUR, BLUE, -1, 1)), "unknown")
    T.eq("of: left out and marked", told(11287, facts(-1, -1, -1)), "not")
    T.eq("of: marked", told(11287, facts(ARMOUR, GREEN, 30)), "not")
    T.eq("of: mark not readable", told(273901, facts(ARMOUR, GREEN, 30)), "unknown")
    T.eq("of: mark not readable, no gear", told(273901, facts(0, 1, 1)), "unknown")
    T.eq("of: mark not readable, bound", told(273901, facts(ARMOUR, GREEN, 30, 1)), "unknown")

    local shard = "11177:100:1-1"
    T.eq("of: bound without Enchanting", told(PLAIN, facts(ARMOUR, BLUE, 45, 1), false), "bound")
    T.eq("of: bound with Enchanting", told(PLAIN, facts(ARMOUR, BLUE, 45, 1), true), shard)
    T.eq("of: binds when worn, without", told(PLAIN, facts(ARMOUR, BLUE, 45, 2), false), shard)
    T.eq("of: binds when worn, with", told(PLAIN, facts(ARMOUR, BLUE, 45, 2), true), shard)
    T.eq("of: marked and bound", told(11287, facts(ARMOUR, GREEN, 30, 1), false), "not")
    T.eq("of: bound and no gear", told(PLAIN, facts(0, GREEN, 30, 1), false), "not")
    T.eq("of: bound in a band not known", told(PLAIN, facts(ARMOUR, BLUE, 18, 1), false), "unknown")
end)

T.section("worth", function()
    T.eq("each: one shard after the cut", D.Each({ { 11177, 100, 1, 1 } }, { 10587 }, 5), 10057)
    local armour = D.Of(PLAIN, facts(ARMOUR, GREEN, 53)).outcomes
    T.eq("each: green armour 51-55", D.Each(armour, { 1200, 9000, 30000 }, 5),
        math.floor((525 * 1200 + 66 * 9000 + 6 * 30000) * 95 / 20000))
    T.eq("each: no cut", D.Each({ { 11177, 100, 1, 1 } }, { 10587 }, 0), 10587)
    T.eq("each: rounded once, at the end", D.Each({ { 1, 50, 1, 1 }, { 2, 50, 1, 1 } }, { 1, 1 }, 0), 1)
    T.eq("expected: dust from ten", D.Expected({ 11176, 75, 2, 5 }, 10), 26.25)
end)

T.finish()
