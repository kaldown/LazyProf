-- Modules/Profit/DisenchantData.lua
-- What weapons and armour disenchant into on WoW Forever, and which crafted ones do not.
-- Data only; Modules/Profit/Disenchant.lua reads it.
--
--   LazyProf.ProfitDisenchantData = {
--       build  = the game build the bands and lists were checked against
--       bands  = { { class, quality, from, to, outcomes, also }, ... }
--       marked = { [itemId] = true }   crafted gear the game marks as not to be disenchanted
--       unread = { [itemId] = true }   crafted gear without a row in the client's item data:
--                                      whether it is marked cannot be read
--   }
--
-- A band: class (2 weapon, 4 armour), quality (2 green, 3 blue, 4 epic), item level from - to.
--   outcomes = { { itemId, chance in whole percent, from, to }, ... }: exactly one of them
--              comes out, every number from - to equally likely; false = not known
--   also     = an item that sometimes comes out besides, with a chance not known; or nil
-- An item in no band cannot be disenchanted.
--
-- The bands are the client's own (table ItemDisenchantLoot), the chances and numbers those of
-- the Classic disenchanting tables. Blue gear of item level 5 to 20 gives something else on
-- Forever than on Classic, so it stands as not known. Two more differ from Classic on purpose:
-- blue gear of 56 and up gives no Nexus Crystal here (Classic's chance of 0.5% is left out), and
-- epic gear of 61 and up can also give one more item, which is named (`also`) and not counted.
-- Both lists hold what profession spells make and are made again at each new build.
local ADDON_NAME, LazyProf = ...

local WEAPON, ARMOUR = 2, 4
local GREEN, BLUE, EPIC = 2, 3, 4

local STRANGE, SOUL, VISION, DREAM, ILLUSION = 10940, 11083, 11137, 11176, 16204
local LESSER_MAGIC, GREATER_MAGIC = 10938, 10939
local LESSER_ASTRAL, GREATER_ASTRAL = 10998, 11082
local LESSER_MYSTIC, GREATER_MYSTIC = 11134, 11135
local LESSER_NETHER, GREATER_NETHER = 11174, 11175
local LESSER_ETERNAL, GREATER_ETERNAL = 16202, 16203
local SMALL_GLIMMERING, LARGE_GLIMMERING = 10978, 11084
local SMALL_GLOWING, LARGE_GLOWING = 11138, 11139
local SMALL_RADIANT, LARGE_RADIANT = 11177, 11178
local SMALL_BRILLIANT, LARGE_BRILLIANT = 14343, 14344
local NEXUS_CRYSTAL = 20725
local MALLEABLE_ESSENCE = 274030  -- Malleable Essence of Nature

local bands = {}

local function Band(class, quality, from, to, outcomes, also)
    bands[#bands + 1] = { class = class, quality = quality, from = from, to = to,
        outcomes = outcomes, also = also }
end

-- Green: dust, essence or one shard. Armour gives mostly dust, a weapon mostly essence: the
-- chances of the two change places (`often` and `seldom`).
local function Green(from, to, dust, essence, shard, often, seldom, rare)
    local function Outcomes(dustChance, essenceChance)
        local list = { { dust[1], dustChance, dust[2], dust[3] },
            { essence[1], essenceChance, essence[2], essence[3] } }
        if shard then list[3] = { shard, rare, 1, 1 } end
        return list
    end
    Band(ARMOUR, GREEN, from, to, Outcomes(often, seldom))
    Band(WEAPON, GREEN, from, to, Outcomes(seldom, often))
end

Green(5, 15, { STRANGE, 1, 2 }, { LESSER_MAGIC, 1, 2 }, nil, 80, 20)
Green(16, 20, { STRANGE, 2, 3 }, { GREATER_MAGIC, 1, 2 }, SMALL_GLIMMERING, 75, 20, 5)
Green(21, 25, { STRANGE, 4, 6 }, { LESSER_ASTRAL, 1, 2 }, SMALL_GLIMMERING, 75, 15, 10)
Green(26, 30, { SOUL, 1, 2 }, { GREATER_ASTRAL, 1, 2 }, LARGE_GLIMMERING, 75, 20, 5)
Green(31, 35, { SOUL, 2, 5 }, { LESSER_MYSTIC, 1, 2 }, SMALL_GLOWING, 75, 20, 5)
Green(36, 40, { VISION, 1, 2 }, { GREATER_MYSTIC, 1, 2 }, LARGE_GLOWING, 75, 20, 5)
Green(41, 45, { VISION, 2, 5 }, { LESSER_NETHER, 1, 2 }, SMALL_RADIANT, 75, 20, 5)
Green(46, 50, { DREAM, 1, 2 }, { GREATER_NETHER, 1, 2 }, LARGE_RADIANT, 75, 20, 5)
Green(51, 55, { DREAM, 2, 5 }, { LESSER_ETERNAL, 1, 2 }, SMALL_BRILLIANT, 75, 22, 3)
Green(56, 60, { ILLUSION, 1, 2 }, { GREATER_ETERNAL, 1, 2 }, LARGE_BRILLIANT, 75, 22, 3)
Green(61, 99, { ILLUSION, 2, 5 }, { GREATER_ETERNAL, 2, 3 }, LARGE_BRILLIANT, 75, 22, 3)

-- Blue and epic: always the same item, for weapons and armour alike.
for _, class in ipairs({ WEAPON, ARMOUR }) do
    Band(class, BLUE, 5, 15, false)
    Band(class, BLUE, 16, 20, false)
    Band(class, BLUE, 21, 25, { { SMALL_GLIMMERING, 100, 1, 1 } })
    Band(class, BLUE, 26, 30, { { LARGE_GLIMMERING, 100, 1, 1 } })
    Band(class, BLUE, 31, 35, { { SMALL_GLOWING, 100, 1, 1 } })
    Band(class, BLUE, 36, 40, { { LARGE_GLOWING, 100, 1, 1 } })
    Band(class, BLUE, 41, 45, { { SMALL_RADIANT, 100, 1, 1 } })
    Band(class, BLUE, 46, 50, { { LARGE_RADIANT, 100, 1, 1 } })
    Band(class, BLUE, 51, 55, { { SMALL_BRILLIANT, 100, 1, 1 } })
    Band(class, BLUE, 56, 99, { { LARGE_BRILLIANT, 100, 1, 1 } })

    Band(class, EPIC, 40, 45, { { SMALL_RADIANT, 100, 2, 4 } })
    Band(class, EPIC, 46, 50, { { LARGE_RADIANT, 100, 2, 4 } })
    Band(class, EPIC, 51, 55, { { SMALL_BRILLIANT, 100, 2, 4 } })
    Band(class, EPIC, 56, 60, { { NEXUS_CRYSTAL, 100, 1, 1 } })
    Band(class, EPIC, 61, 99, { { NEXUS_CRYSTAL, 100, 1, 1 } }, MALLEABLE_ESSENCE)
end

local function Set(ids)
    local set = {}
    for _, id in ipairs(ids) do set[id] = true end
    return set
end

local marked = Set({
    11287, 11288, 11289, 217287, 247789, 249144, 249232, 249234, 249237, 249385,
})

local unread = Set({
    10585, 10723, 11811, 12628, 12779, 22762, 22763, 22764, 210773, 210794, 210795, 211423,
    211502, 213390, 215111, 215114, 215115, 215161, 215166, 215167, 215381, 215382, 217245,
    217246, 217247, 217248, 217250, 217252, 217253, 217255, 217256, 217257, 217259, 217261,
    217263, 217265, 217267, 217268, 217275, 217277, 217279, 217281, 217283, 217285, 220738,
    220739, 220740, 220741, 220742, 220743, 220744, 220745, 220747, 220748, 220749, 220750,
    220751, 221025, 221026, 221027, 227684, 227845, 227847, 227848, 227849, 227850, 227851,
    227852, 227853, 227854, 227857, 227860, 227861, 227863, 227864, 227865, 227866, 227867,
    227868, 227869, 227870, 227871, 227872, 227873, 227874, 227875, 227876, 227877, 227878,
    227879, 227880, 227881, 227882, 227883, 227884, 227885, 227886, 227887, 228125, 228230,
    228476, 233490, 233491, 233492, 233793, 233795, 233796, 233797, 233798, 233801, 233804,
    233808, 233813, 233826, 233833, 233837, 233956, 233958, 233959, 233960, 233988, 233990,
    233991, 233992, 233993, 233994, 234000, 234001, 234002, 234086, 234288, 234290, 234292,
    234294, 234296, 234298, 234300, 234302, 234304, 234306, 234308, 234310, 234312, 234315,
    234317, 234319, 234321, 234324, 234428, 234434, 234459, 234460, 234468, 234469, 234474,
    234475, 234476, 234477, 234478, 234479, 234480, 234482, 234484, 234485, 234487, 235040,
    236690, 236692, 236693, 236694, 236695, 236696, 236697, 236698, 236699, 236700, 236701,
    236702, 236703, 236704, 236705, 236706, 236871, 238264, 238265, 238266, 238267, 238268,
    238269, 238270, 238271, 238272, 238273, 238274, 238275, 238276, 238277, 238278, 238279,
    238280, 238281, 238282, 238283, 238284, 238285, 238286, 238287, 238288, 238289, 238290,
    238291, 238292, 238293, 238294, 238295, 238781, 273884, 273885, 273886, 273887, 273888,
    273889, 273890, 273891, 273892, 273893, 273894, 273895, 273896, 273897, 273898, 273899,
    273900, 273901, 273902, 273903, 273904, 273905, 273906, 273907, 273908, 273909, 273910,
    273911, 273912, 273913, 273914, 273915, 273916, 273917, 273918, 273919, 273920, 273921,
    273922, 273923, 273924, 273925, 273926, 273927, 273928, 273929, 273930, 273931, 273932,
    273933, 273934, 273935, 273936, 273937, 273938, 273939, 273940, 273941, 273942, 273943,
    273944, 273945, 273946, 273947, 273948, 273949, 273950, 273951, 280309,
})

LazyProf.ProfitDisenchantData = {
    build = "1.60.1.71619",
    bands = bands,
    marked = marked,
    unread = unread,
}
