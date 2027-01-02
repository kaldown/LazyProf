-- scripts/test_utils.lua
--
-- Pins today's behaviour of the pure helpers in Core/Utils.lua.
-- Run from the addon root:  lua5.1 scripts/test_utils.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")

-- WoW adds string:trim(); stock Lua 5.1 does not.
if not string.trim then
    function string.trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
end

harness.stubWow({ interface = 20505 })
local LazyProf = harness.loadLazyProf({ "Core/Constants.lua", "Core/Utils.lua" })
local Utils = LazyProf.Utils

local failures, total = 0, 0
local function check(name, got, want)
    total = total + 1
    if got == want then
        print("PASS: " .. name)
    else
        failures = failures + 1
        print(string.format("FAIL: %s  -> got %s, want %s", name, tostring(got), tostring(want)))
    end
end

local range = { orange = 100, yellow = 150, green = 175, gray = 200 }

-- GetSkillUpChance: orange 1.0, yellow-to-gray linear, gray 0; a real skill is a
-- whole number, so a fraction of a point has the chance of the point it is in
check("chance orange (50)", Utils.GetSkillUpChance(50, range), 1.0)
check("chance at yellow (150)", Utils.GetSkillUpChance(150, range), 1.0)
check("chance at green (175)", Utils.GetSkillUpChance(175, range), 0.5)
check("chance inside a point (162.5): that of 162", Utils.GetSkillUpChance(162.5, range), 0.76)
check("chance a rounding error under a point: that of the point", Utils.GetSkillUpChance(174.9999999, range), 0.5)
check("chance a rounding error under gray: none", Utils.GetSkillUpChance(199.9999999, range), 0)
check("chance two points before gray (198)", Utils.GetSkillUpChance(198, range), 0.04)
check("chance one point before gray (199)", Utils.GetSkillUpChance(199, range), 0.02)
check("chance inside the last point (199.9)", Utils.GetSkillUpChance(199.9, range), 0.02)
check("chance at gray (200)", Utils.GetSkillUpChance(200, range), 0)
check("chance above gray (250)", Utils.GetSkillUpChance(250, range), 0)
local narrow = { orange = 10, yellow = 20, green = 20, gray = 21 }       -- yellow for one point only
check("chance never over 1 when yellow lasts one point", Utils.GetSkillUpChance(20.5, narrow), 1)
check("chance of that recipe at gray", Utils.GetSkillUpChance(21, narrow), 0)
check("chance degenerate range", Utils.GetSkillUpChance(10, { orange = 1, yellow = 50, green = 60, gray = 50 }), 0)

-- SkillAfterCraft: where one craft brings the skill on average. The part of a craft that is
-- left over when a point is full counts at the next point's chance.
check("a craft while orange", Utils.SkillAfterCraft(120, range), 121)
check("a craft while orange, with a fraction", Utils.SkillAfterCraft(120.5, range), 121.5)
check("a craft at green", Utils.SkillAfterCraft(175, range), 175.5)
check("a craft over a full point", string.format("%.6f", Utils.SkillAfterCraft(175.75, range)), "176.240000")
check("a craft with a racial bonus", Utils.SkillAfterCraft(190, range, 15), 190.5)
check("a craft never passes gray", Utils.SkillAfterCraft(199.99, range), 200)
check("a craft at gray", Utils.SkillAfterCraft(200, range), 200)
do  -- 1 / chance crafts a point: 50/1 + 50/2 + ... for the last points
    local crafts, skill = 0, 198
    while skill < 200 and crafts < 1000 do skill = Utils.SkillAfterCraft(skill, range); crafts = crafts + 1 end
    check("the last two points take 25 + 50 crafts", crafts, 75)
end

-- GetSkillColor
check("color below orange", Utils.GetSkillColor(50, range), "orange")
check("color orange band", Utils.GetSkillColor(120, range), "orange")
check("color yellow", Utils.GetSkillColor(150, range), "yellow")
check("color green", Utils.GetSkillColor(175, range), "green")
check("color gray", Utils.GetSkillColor(200, range), "gray")

-- A recipe learned after its yellow threshold (CraftLib ships such recipes on WoW Forever:
-- the learn skill is orange, and orange may exceed yellow). It is yellow, or already
-- green, from the moment it is learned; the chance still runs from yellow to gray.
local cables = { orange = 165, yellow = 160, green = 180, gray = 200 }   -- learned while yellow
check("learned above yellow: yellow at the learn skill", Utils.GetSkillColor(165, cables), "yellow")
check("learned above yellow: green", Utils.GetSkillColor(180, cables), "green")
check("learned above yellow: gray", Utils.GetSkillColor(200, cables), "gray")
check("learned above yellow: chance at the learn skill", Utils.GetSkillUpChance(165, cables), 0.875)
local tin = { orange = 65, yellow = 50, green = 62, gray = 75 }          -- learned while green
check("learned above green: green at the learn skill", Utils.GetSkillColor(65, tin), "green")
check("learned above green: chance at the learn skill", Utils.GetSkillUpChance(65, tin), 0.4)
check("learned above green: gray", Utils.GetSkillColor(75, tin), "gray")

-- BuildSkillBrackets
local brackets = Utils.BuildSkillBrackets({ 75, 150, 225, 300 })
check("brackets count", #brackets, 4)
check("bracket 1 name", brackets[1].name, "1-75")
check("bracket 2 name", brackets[2].name, "75-150")
check("bracket 3 name", brackets[3].name, "150-225")
check("bracket 4 name", brackets[4].name, "225-300")
check("bracket 2 min/max", brackets[2].min .. "/" .. brackets[2].max, "75/150")

-- FormatMoney
check("money 123456", Utils.FormatMoney(123456), "12g 34s 56c")
check("money 0", Utils.FormatMoney(0), "0c")
check("money gold only", Utils.FormatMoney(30000), "3g")

-- FormatMoneyShort: the two largest units, for narrow columns
check("short money gold and silver", Utils.FormatMoneyShort(123456), "12g 34s")
check("short money silver and copper", Utils.FormatMoneyShort(3405), "34s 5c")
check("short money copper", Utils.FormatMoneyShort(42), "42c")
check("short money round gold", Utils.FormatMoneyShort(30000), "3g")
check("short money round silver", Utils.FormatMoneyShort(8200), "82s")
check("short money large", Utils.FormatMoneyShort(1234567), "123g")
check("short money zero", Utils.FormatMoneyShort(0), "0c")
check("short money nil", Utils.FormatMoneyShort(nil), "0c")
check("short money fraction rounds", Utils.FormatMoneyShort(149.6), "1s 50c")

print(string.format("\n%d/%d checks passed", total - failures, total))
os.exit(failures == 0 and 0 or 1)
