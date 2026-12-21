-- scripts/test_profit_view.lua
--
-- The profit view: judged rows put in the order the player chose, with what
-- loses money, costs over the chosen amount or cannot be judged folded apart.
-- Pure; the rows are built by hand with the fields a judged row has. Named
-- recipes carry the figures of the owner's reports (vendor at 10s, and auction);
-- rows called "Filler N" are made up only to reach the reports' counts and are
-- chosen so they cannot outrank a named row.
--
-- Run from the addon root:  lua5.1 scripts/test_profit_view.lua

package.path = "./?.lua;" .. package.path
local T = require("scripts.lib.check").new()

local LazyProf = {}
loadfile("Modules/Profit/View.lua")("LazyProf", LazyProf)
local V = LazyProf.ProfitView

local Z = 1000
local nextId = 1000

-- A judged row: what a craft leaves, what it costs, what a vendor pays.
local function Row(name, leaves, C, vendorS, extra)
    nextId = nextId + 1
    local row = {
        recipe = { id = nextId, name = name },
        S = C + leaves, vendorS = vendorS or (C + leaves), C = C, leaves = leaves,
        tags = { disagree = false }, saleInfo = {},
        group = leaves >= Z and "earns" or "falls",
    }
    for k, v in pairs(extra or {}) do row[k] = v end
    return row
end

local function Unjudged(name)
    nextId = nextId + 1
    return { recipe = { id = nextId, name = name }, tags = { disagree = false }, group = "unjudged" }
end

local function Names(rows)
    local out = {}
    for i, row in ipairs(rows) do out[i] = row.recipe.name end
    return table.concat(out, ", ")
end

local function Result(rows) return { rows = rows } end

T.section("return", function()
    local cases = {
        { "Wild Leather Leggings", 1587, 9998, 15 }, { "Wild Leather Vest", 974, 7028, 13 },
        { "Wild Leather Helmet", 200, 6030, 3 }, { "Turtle Scale Breastplate", 197, 7370, 2 },
        { "Nightscape Pants", -278, 8986, -4 }, { "Wild Leather Cloak", -981, 9998, -10 },
        { "Wild Leather Boots", -916, 9066, -11 }, { "Wild Leather Shoulders", -460, 5997, -8 },
        { "Red Dragonscale Breastplate", 98768, 100730, 98 }, { "Black Dragonscale Shoulders", 64966, 334034, 19 },
        { "Thick Murloc Armor", 29890, 10960, 272 }, { "Light Leather Reagent Bag", 1168, 732, 159 },
        { "White Leather Jerkin", 774, 597, 129 }, { "Forceful Medium Armor Kit", 1026, 1248, 82 },
    }
    for _, c in ipairs(cases) do
        T.eq("return of " .. c[1], V.Return(Row(c[1], c[2], c[3])), c[4])
    end
    T.eq("no return without a cost", V.Return({ leaves = 5, C = 0 }), nil)
    T.eq("no return with a nil cost", V.Return({ leaves = 5 }), nil)
    T.eq("unsold = vendorS - C", V.Unsold(Row("x", 100, 1000, 300)), -700)
end)

-- Paste 1 (vendor, Z 10s): 4 earn, 91 lose, 4 cannot be judged.
T.section("vendor list by leaves (paste 1)", function()
    local rows = {
        Row("Wild Leather Leggings", 1587, 9998), Row("Wild Leather Vest", 974, 7028),
        Row("Wild Leather Helmet", 200, 6030), Row("Turtle Scale Breastplate", 197, 7370),
        Row("Nightscape Pants", -278, 8986), Row("Wild Leather Cloak", -981, 9998),
        Row("Wild Leather Boots", -916, 9066), Row("Wild Leather Shoulders", -460, 5997),
    }
    for i = 1, 87 do rows[#rows + 1] = Row("Filler " .. i, -1000 - i, 5000, nil, { group = "never" }) end
    for i = 1, 4 do rows[#rows + 1] = Unjudged("Unjudged filler " .. i) end
    -- the input comes shuffled, as from another order
    local input = {}
    for i = #rows, 1, -1 do input[#input + 1] = rows[i] end
    local before = Names(input)

    local out = V.Arrange(Result(input), { sort = "leaves", mode = "vendor" })
    T.eq("shown", Names(out.shown),
        "Wild Leather Leggings, Wild Leather Vest, Wild Leather Helmet, Turtle Scale Breastplate")
    T.eq("lose holds 91", #out.lose, 91)
    T.eq("first loser", out.lose[1].recipe.name, "Nightscape Pants")
    T.eq("first loser leaves", out.lose[1].leaves, -278)
    T.eq("count earn", out.counts.earn, 4)
    T.eq("count lose", out.counts.lose, 91)
    T.eq("count unjudged", out.counts.unjudged, 4)
    T.eq("count over", out.counts.over, 0)
    T.eq("unjudged rows", #out.unjudged, 4)
    T.eq("unjudged by name", out.unjudged[1].recipe.name, "Unjudged filler 1")
    T.eq("input not sorted in place", Names(input), before)
    for _, row in ipairs(out.shown) do T.check("no loser mark on " .. row.recipe.name, not row.losing) end
end)

-- Paste 4 (auction), sorted by return, crafts over 5g folded: 43 earn, 56 lose, 9 over.
T.section("auction list by return, max cost 5g (paste 4)", function()
    local rows = {
        Row("Red Dragonscale Breastplate", 98768, 100730, 29836),
        Row("Black Dragonscale Shoulders", 64966, 334034, 21736),
        Row("Thick Murloc Armor", 29890, 10960, 3211),
        Row("Light Leather Reagent Bag", 1168, 732, 100),
        Row("White Leather Jerkin", 774, 597, 150),
        Row("Forceful Medium Armor Kit", 1026, 1248, 0),
        Row("Green Leather Armor", 2793, 3570, 2366),
        Row("Murloc Scale Breastplate", 1980, 2578, 601),
        Row("Turtle Scale Gloves", 4722, 6578, 3477),
        Row("Green Dragonscale Breastplate", 32868, 47880, 19938),
    }
    -- 33 earning fillers: returns of 1% at most; 4 of them cost over 5g
    for i = 1, 29 do rows[#rows + 1] = Row("Filler " .. i, 100 + i, 10000, 500) end
    for i = 30, 33 do rows[#rows + 1] = Row("Filler " .. i, 100 + i, 60000, 500) end
    -- 56 losing fillers; 3 of them cost over 5g
    for i = 34, 86 do rows[#rows + 1] = Row("Filler " .. i, -i, 10000, 500) end
    for i = 87, 89 do rows[#rows + 1] = Row("Filler " .. i, -i, 60000, 500) end

    local out = V.Arrange(Result(rows), { sort = "return", mode = "auction", maxCost = 50000 })
    local first = {}
    for i = 1, 8 do first[i] = out.shown[i] end
    T.eq("shown begins", Names(first),
        "Thick Murloc Armor, Light Leather Reagent Bag, White Leather Jerkin, Forceful Medium Armor Kit, "
        .. "Green Leather Armor, Murloc Scale Breastplate, Turtle Scale Gloves, Green Dragonscale Breastplate")
    local inOver = false
    for _, row in ipairs(out.over) do
        if row.recipe.name == "Red Dragonscale Breastplate" then inOver = true end
    end
    T.check("Red Dragonscale Breastplate is over", inOver)
    T.eq("count earn", out.counts.earn, 43)
    T.eq("count lose", out.counts.lose, 56)
    T.eq("count unjudged", out.counts.unjudged, 0)
    T.eq("count over", out.counts.over, 9)
    T.eq("over rows", #out.over, 9)
    T.eq("shown rows", #out.shown, 37)
    T.eq("lose rows", #out.lose, 53)
end)

T.section("exactness and ties", function()
    local a = Row("A", 1, 3)
    local b = Row("B", 33333333, 100000000)
    T.check("1/3 before 33333333/100000000", V.Before(a, b, "return", "vendor"))
    T.check("not the other way", not V.Before(b, a, "return", "vendor"))

    local x = Row("X", 10, 100)
    local y = Row("Y", 20, 200)
    T.check("equal return: higher leaves first", V.Before(y, x, "return", "vendor") and not V.Before(x, y, "return", "vendor"))
    local n1 = Row("Alpha", 10, 100)
    local n2 = Row("Beta", 10, 100)
    T.check("then the name", V.Before(n1, n2, "return", "vendor") and not V.Before(n2, n1, "return", "vendor"))
    local i1 = Row("Same", 10, 100)
    local i2 = Row("Same", 10, 100)
    T.check("then the id", V.Before(i1, i2, "return", "vendor") and not V.Before(i2, i1, "return", "vendor"))
    T.check("strict: not before itself", not V.Before(i1, i1, "return", "vendor"))

    local free = Row("Free", 5, 0)
    local big = Row("Big", 1000000, 1)
    T.check("C 0 with leaves first", V.Before(free, big, "return", "vendor") and not V.Before(big, free, "return", "vendor"))
    local nothing = Row("Nothing", 0, 0)
    local tiny = Row("Tiny", 1, 1000000)
    T.check("C 0 leaves 0 after every positive return",
        V.Before(tiny, nothing, "return", "vendor") and not V.Before(nothing, tiny, "return", "vendor"))
    local loser = Row("Loser", -1, 100)
    T.check("C 0 leaves 0 before a negative return", V.Before(nothing, loser, "return", "vendor"))
end)

T.section("disputed sale price", function()
    local d = Row("Disputed", 5000, 1000, 100, { tags = { disagree = true } })
    local p = Row("Plain", 10, 1000, 100)
    T.check("auction: disputed after", V.Before(p, d, "leaves", "auction") and not V.Before(d, p, "leaves", "auction"))
    T.check("vendor: by leaves", V.Before(d, p, "leaves", "vendor"))
    T.check("auction by return: disputed after", V.Before(p, d, "return", "auction"))
end)

T.section("fewer than three that do not lose", function()
    local rows = { Row("Earner", 500, 1000), Row("Lose 1", -10, 1000), Row("Lose 2", -20, 1000),
        Row("Lose 3", -30, 1000), Row("Over", 900, 9000) }
    local result = Result(rows)
    local out = V.Arrange(result, { sort = "leaves", mode = "vendor", maxCost = 5000 })
    T.eq("shown filled to three", Names(out.shown), "Earner, Lose 1, Lose 2")
    T.eq("rest of lose", Names(out.lose), "Lose 3")
    T.check("moved rows marked", out.shown[2].losing and out.shown[3].losing)
    T.check("earner not marked", not out.shown[1].losing)
    T.eq("counts lose whatever moved", out.counts.lose, 3)
    T.eq("counts earn incl. over", out.counts.earn, 2)

    local again = V.Arrange(result, { sort = "leaves", mode = "vendor" })
    -- no maxCost now: Over shows, so two do not lose and one loser moves up
    T.eq("arranged again", Names(again.shown), "Over, Earner, Lose 1")
    T.check("Lose 1 still marked", again.shown[3].losing)
    T.check("Lose 2 no longer marked", not again.lose[1].losing)
end)

T.section("loser mark cleared when arranged another way", function()
    local rows = { Row("Earner", 500, 1000), Row("Lose 1", -10, 500), Row("Lose 2", -20, 500) }
    for i = 1, 3 do rows[#rows + 1] = Row("Earner " .. i, 400 + i, 1000) end
    local result = Result(rows)
    local cut = V.Arrange(result, { sort = "leaves", mode = "vendor", maxCost = 999 })
    -- every earner costs over the amount: only the two losers are left to show
    T.eq("all over", #cut.over, 4)
    T.check("losers marked while moved", cut.shown[1].losing and cut.shown[2].losing)
    local back = V.Arrange(result, { sort = "leaves", mode = "vendor" })
    for _, row in ipairs(rows) do T.check("unmarked: " .. row.recipe.name, not row.losing) end
    T.eq("losers folded again", #back.lose, 2)
    T.eq("result rows untouched", #result.rows, 6)
end)

T.section("properties over random row sets", function()
    math.randomseed(20261221)
    local sorts = { "leaves", "return", "unsold" }
    local modes = { "vendor", "auction" }
    local bad = { place = 0, three = 0, unsold = 0, order = 0 }
    for round = 1, 1000 do
        local rows = {}
        for i = 1, math.random(0, 12) do
            local C = math.random(0, 3) == 0 and 0 or math.random(1, 5000)
            local leaves = math.random(-3000, 3000)
            if math.random(0, 4) == 0 then
                rows[#rows + 1] = Unjudged("U" .. math.random(1, 5))
            else
                rows[#rows + 1] = Row("R" .. math.random(1, 5), leaves, C, math.random(0, 5000),
                    { tags = { disagree = math.random(0, 3) == 0 } })
            end
        end
        local prefs = { sort = sorts[math.random(1, 3)], mode = modes[math.random(1, 2)],
            maxCost = math.random(0, 1) == 0 and math.random(0, 5000) or nil }
        local out = V.Arrange(Result(rows), prefs)
        local seen = {}
        for _, list in ipairs({ out.shown, out.lose, out.over, out.unjudged }) do
            for _, row in ipairs(list) do seen[row] = (seen[row] or 0) + 1 end
        end
        for _, row in ipairs(rows) do if seen[row] ~= 1 then bad.place = bad.place + 1 end end
        local n = 0
        for _ in pairs(seen) do n = n + 1 end
        if n ~= #rows then bad.place = bad.place + 1 end
        -- never fewer than three before the first fold, unless fewer such rows exist
        local available = #out.shown + #out.lose
        if #out.shown < math.min(3, available) then bad.three = bad.three + 1 end
        -- each list in order (the losers moved up into shown are a list of their own)
        local kept, moved = {}, {}
        for _, row in ipairs(out.shown) do
            if row.losing then moved[#moved + 1] = row else kept[#kept + 1] = row end
            if not row.losing and #moved > 0 then bad.order = bad.order + 1 end
        end
        for _, list in ipairs({ kept, moved, out.lose, out.over }) do
            for i = 2, #list do
                if V.Before(list[i], list[i - 1], prefs.sort, prefs.mode) then bad.order = bad.order + 1 end
            end
        end
        -- unsold in vendor mode reads as leaves
        if #rows >= 2 then
            local a, b = rows[1], rows[2]
            if a.group ~= "unjudged" and b.group ~= "unjudged" then
                if V.Before(a, b, "unsold", "vendor") ~= V.Before(a, b, "leaves", "vendor") then
                    bad.unsold = bad.unsold + 1
                end
            end
        end
    end
    T.eq("a recipe in exactly one place", bad.place, 0)
    T.eq("three before the first fold", bad.three, 0)
    T.eq("lists in order", bad.order, 0)
    T.eq("unsold in vendor mode = leaves", bad.unsold, 0)
end)

T.finish()
