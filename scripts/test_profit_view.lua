-- scripts/test_profit_view.lua
--
-- The profit view: judged rows put in the order the player chose, with what
-- loses money, costs over the chosen amount or cannot be judged folded apart.
-- Pure; the rows are built by hand with the fields a judged row has. Named
-- recipes carry the figures of the owner's reports (vendor at 10s, and auction);
-- rows called "Filler N" are made up only to reach the reports' counts and are
-- chosen so they cannot outrank a named row. The list with the chosen recipe under it
-- is held against the leggings and vests of scripts/lib/profitworld.lua, and its
-- reagent table against random worlds.
--
-- Run from the addon root:  lua5.1 scripts/test_profit_view.lua

package.path = "./?.lua;" .. package.path
local T = require("scripts.lib.check").new()

local LazyProf = {}
loadfile("Core/Constants.lua")("LazyProf", LazyProf)
loadfile("Modules/Guide/Text.lua")("LazyProf", LazyProf)
loadfile("Modules/Profit/Report.lua")("LazyProf", LazyProf)
loadfile("Modules/Profit/Engine.lua")("LazyProf", LazyProf)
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
    local bad = { place = 0, three = 0, unsold = 0, order = 0, movedFirst = 0, over = 0, sign = 0 }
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
        -- the rows moved up are the first of the losing rows: moved, then lose, in order
        local losers = {}
        for _, row in ipairs(moved) do losers[#losers + 1] = row end
        for _, row in ipairs(out.lose) do losers[#losers + 1] = row end
        for i = 2, #losers do
            if V.Before(losers[i], losers[i - 1], prefs.sort, prefs.mode) then bad.movedFirst = bad.movedFirst + 1 end
        end
        -- over holds exactly the rows that cost more than the amount
        for _, row in ipairs(out.over) do
            if not (prefs.maxCost and row.C > prefs.maxCost) then bad.over = bad.over + 1 end
        end
        for _, list in ipairs({ out.shown, out.lose }) do
            for _, row in ipairs(list) do
                if prefs.maxCost and row.C > prefs.maxCost then bad.over = bad.over + 1 end
            end
        end
        -- shown rows that are not marked do not lose; every row of lose loses
        for _, row in ipairs(kept) do if row.leaves < 0 then bad.sign = bad.sign + 1 end end
        for _, row in ipairs(out.lose) do if row.leaves >= 0 then bad.sign = bad.sign + 1 end end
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
    T.eq("moved rows are the first losers", bad.movedFirst, 0)
    T.eq("over exactly the rows above the amount", bad.over, 0)
    T.eq("shown do not lose, lose loses", bad.sign, 0)
end)

-- The head --------------------------------------------------------------------

local function Color(c) return c and table.concat(c, ",") or "nil" end

-- An "ok" state: rows, and the head fields the judgement sets.
local function OkState(rows, h)
    local head = { mode = h.mode or "vendor", book = { learned = h.learned or #rows },
        sources = h.sources or { auctionator = true, tsm = false },
        todayCount = h.today or 0, marketCount = h.market or 0, yoursCount = h.yours or 0,
        loading = h.loading or 0 }
    return { kind = "ok", result = Result(rows), head = head, profKey = "leatherworking" }
end

local function Paste1Rows()
    local rows = { Row("Wild Leather Leggings", 1587, 9998), Row("Wild Leather Vest", 974, 7028),
        Row("Wild Leather Helmet", 200, 6030), Row("Turtle Scale Breastplate", 197, 7370) }
    for i = 1, 91 do rows[#rows + 1] = Row("Filler " .. i, -1000 - i, 5000) end
    for i = 1, 4 do rows[#rows + 1] = Unjudged("Unjudged filler " .. i) end
    return rows
end

local function Paste4Rows()
    local rows = {}
    for i = 1, 34 do rows[#rows + 1] = Row("Earn " .. i, 100 + i, 10000, 500) end
    for i = 35, 43 do rows[#rows + 1] = Row("Earn " .. i, 100 + i, 60000, 500) end
    for i = 1, 56 do rows[#rows + 1] = Row("Lose " .. i, -i, 10000, 500) end
    return rows
end

local CUT_NOTICE = "Potential, not sure. Counts the lowest listing less the 5% cut; one not of today says so. It cannot tell "
    .. "one stray listing from a market, nor whether yours will sell. Unsold, the deposit is lost."

T.section("head of paste 1 (vendor)", function()
    local state = OkState(Paste1Rows(), { today = 12, market = 12 })
    local h = V.Head(state, { sort = "leaves", mode = "vendor" })
    T.eq("known", h.known, "99 recipes you know")
    T.eq("prices", h.prices.text, "Prices: Auctionator, today")
    T.eq("prices green", Color(h.prices.color), "0.4,1,0.4")
    T.eq("prices tick", h.prices.tick, true)
    T.eq("counts", h.counts, "4 earn - 91 lose - 4 cannot be judged")
    T.eq("title", h.title, "Your recipes - most profitable first")
    T.eq("no notice", h.notice, nil)
end)

T.section("head of paste 4 (auction)", function()
    local state = OkState(Paste4Rows(), { mode = "auction", today = 20, market = 20 })
    local h = V.Head(state, { sort = "leaves", mode = "auction" })
    T.eq("counts", h.counts, "43 earn - 56 lose")
    T.eq("notice", h.notice, CUT_NOTICE)
    local r = V.Head(state, { sort = "return", mode = "auction", maxCost = 50000 })
    T.eq("counts with max cost", r.counts, "43 earn - 56 lose - 9 over 5g")
    T.eq("title by return", r.title, "Your recipes - best return first")
    local u = V.Head(state, { sort = "unsold", mode = "auction" })
    T.eq("title least lost", u.title, "Your recipes - least lost unsold first")
    local nothingOver = V.Head(state, { sort = "leaves", mode = "auction", maxCost = 1000000 })
    T.eq("no over part when none is over", nothingOver.counts, "43 earn - 56 lose")
    local vendorUnsold = V.Head(OkState(Paste1Rows(), {}), { sort = "unsold", mode = "vendor" })
    T.eq("unsold in vendor mode reads as most profitable", vendorUnsold.title, "Your recipes - most profitable first")
end)

T.section("over counts rows that also count in earn and lose", function()
    local rows = { Row("Cheap earner", 500, 1000), Row("Dear earner", 900, 90000),
        Row("Cheap loser", -10, 1000), Row("Dear loser", -20, 90000) }
    local state = OkState(rows, {})
    local out = V.Arrange(state.result, { sort = "leaves", mode = "vendor", maxCost = 50000 })
    local dearLoserOver = false
    for _, row in ipairs(out.over) do if row.recipe.name == "Dear loser" then dearLoserOver = true end end
    T.check("the dear loser sits in over", dearLoserOver)
    T.eq("lose counts it", out.counts.lose, 2)
    T.eq("over counts it", out.counts.over, 2)
    T.eq("counts line", V.Head(state, { sort = "leaves", mode = "vendor", maxCost = 50000 }).counts,
        "2 earn - 2 lose - 2 over 5g")
end)

T.section("no notice without a list", function()
    local h = V.Head({ kind = "noBook" }, { sort = "leaves", mode = "auction" })
    T.eq("no notice", h.notice, nil)
    T.eq("title still", h.title, "Your recipes - most profitable first")
end)

T.section("head counts keep earn and lose at zero", function()
    local h = V.Head(OkState({ Unjudged("A") }, {}), { sort = "leaves", mode = "vendor" })
    T.eq("zeros kept", h.counts, "0 earn - 0 lose - 1 cannot be judged")
    T.eq("one recipe", h.known, "1 recipe you know")
end)

T.section("prices state", function()
    local function P(h) return V.Head(OkState({}, h), { mode = "vendor" }).prices end
    local p = P({ today = 5, market = 5 })
    T.eq("all of today", p.text, "Prices: Auctionator, today")
    T.eq("green", Color(p.color), "0.4,1,0.4")
    T.eq("tick", p.tick, true)

    p = P({ today = 3, market = 5 })
    T.eq("some not of today", p.text, "3 of 5 auction prices are of today")
    T.eq("orange", Color(p.color), "1,0.5,0")
    T.check("no tick", not p.tick)

    p = P({ today = 0, market = 5, sources = { auctionator = true, tsm = true } })
    T.eq("none of today, both addons", p.text, "0 of 5 auction prices are of today")

    p = P({ today = 0, market = 5, sources = { auctionator = false, tsm = true } })
    T.eq("TSM only", p.text, "Prices: TSM, age not known")
    T.eq("grey", Color(p.color), "0.7,0.7,0.7")
    T.check("no tick", not p.tick)

    p = P({ today = 4, market = 6, yours = 2 })
    T.eq("own prices left out of the auction part", p.text, "Prices: Auctionator, today; 2 your own")
    T.eq("green stays", Color(p.color), "0.4,1,0.4")
    T.eq("tick stays", p.tick, true)

    p = P({ today = 1, market = 6, yours = 2 })
    T.eq("some of today with own", p.text, "1 of 4 auction prices are of today; 2 your own")
    T.eq("orange stays", Color(p.color), "1,0.5,0")

    p = P({ today = 0, market = 6, yours = 1, sources = { auctionator = false, tsm = true } })
    T.eq("TSM with own", p.text, "Prices: TSM, age not known; 1 your own")

    p = P({ today = 0, market = 3, yours = 3 })
    T.eq("own only", p.text, "Prices: your own")
    T.eq("own only grey", Color(p.color), "0.7,0.7,0.7")
    T.check("own only no tick", not p.tick)

    p = P({ today = 7, market = 3 })
    T.eq("today above N counts as all", p.text, "Prices: Auctionator, today")
    p = P({ today = 4, market = 5, yours = 2 })
    T.eq("today above N with own", p.text, "Prices: Auctionator, today; 2 your own")

    p = P({ today = 0, market = 4, yours = 1, sources = { auctionator = false, tsm = false } })
    T.eq("neither addon, N > 0", p.text, "0 of 3 auction prices are of today; 1 your own")
    T.eq("neither addon orange", Color(p.color), "1,0.5,0")
    T.check("neither addon no tick", not p.tick)

    p = P({ today = 0, market = 0, yours = 0 })
    T.eq("none", p.text, "No auction prices")
    T.eq("none orange", Color(p.color), "1,0.5,0")
    T.check("none no tick", not p.tick)
end)

T.section("sort options", function()
    local v = V.SortOptions("vendor")
    T.eq("vendor: two", #v, 2)
    T.eq("vendor 1", v[1].value .. "=" .. v[1].text, "leaves=Leaves most")
    T.eq("vendor 2", v[2].value .. "=" .. v[2].text, "return=Best return")
    local a = V.SortOptions("auction")
    T.eq("auction: three", #a, 3)
    T.eq("auction 3", a[3].value .. "=" .. a[3].text, "unsold=Least lost unsold")
end)

T.section("the first row shown", function()
    -- judged at auction, asked with vendor preferences: the mode of the judgement holds
    local state = OkState(Paste4Rows(), { mode = "auction", today = 20, market = 20 })
    local prefs = { sort = "unsold", mode = "vendor" }
    local first = V.FirstShown(state, prefs)
    local rows = V.Rows(state, prefs, {})
    T.eq("the first row V.Rows draws", first, rows[1].recipeId)
    T.eq("least lost unsold first, as at auction", rows[1].text, "Earn 34")
    T.eq("vendor-judged, the same order reads as leaves",
        V.FirstShown(OkState(Paste4Rows(), { mode = "vendor" }), prefs) ~= nil, true)
    T.eq("an empty list", V.FirstShown(OkState({}, {}), prefs), nil)
    T.eq("a state without a list", V.FirstShown({ kind = "noBook" }, prefs), nil)
end)

T.section("state rows", function()
    local function Texts(rows)
        local out = {}
        for i, row in ipairs(rows) do out[i] = row.text end
        return table.concat(out, " | ")
    end
    local rows = V.StateRows({ kind = "noBook", profKey = "leatherworking" }, "Leatherworking")
    T.eq("no book", Texts(rows), "Open Leatherworking once so its recipes can be read.")
    T.eq("a line row", rows[1].kind, "line")
    rows = V.StateRows({ kind = "oldBook", profKey = "leatherworking" }, "Leatherworking")
    T.eq("old book", Texts(rows), "Open Leatherworking once so its recipes can be read.")
    rows = V.StateRows({ kind = "notice", key = "noAddon" }, "Leatherworking")
    T.eq("notice", Texts(rows), LazyProf.GuideText.RequirementNotice("noAddon"))
    rows = V.StateRows({ kind = "notice", key = "selfFound" }, "Leatherworking")
    T.eq("notice self-found", Texts(rows), LazyProf.GuideText.RequirementNotice("selfFound"))
    rows = V.StateRows({ kind = "error", message = "boom" }, "Leatherworking")
    T.eq("error", Texts(rows),
        "The profit list could not be worked out: boom. Run /lp diag profit and paste what it shows.")

    local follows
    rows, follows = V.StateRows(OkState(Paste1Rows(), {}), "Leatherworking")
    T.eq("a list: nothing in its place", rows, nil)
    T.eq("a list follows", follows, true)

    rows, follows = V.StateRows(OkState({ Unjudged("A"), Unjudged("B") }, {}), "Leatherworking")
    T.eq("nothing judged", Texts(rows), "No recipe can be judged.")
    T.eq("the unjudged fold follows", follows, true)

    rows, follows = V.StateRows(OkState(Paste1Rows(), { loading = 7 }), "Leatherworking")
    T.eq("loading line", Texts(rows), "7 items are still loading; their recipes follow.")
    T.eq("loading grey", Color(rows[1].color), "0.7,0.7,0.7")
    T.eq("list follows the loading line", follows, true)
    rows, follows = V.StateRows(OkState({ Unjudged("A") }, { loading = 1 }), "Leatherworking")
    T.eq("loading one, nothing judged: only the loading line", Texts(rows),
        "1 item is still loading; its recipes follow.")
    T.eq("the unjudged fold follows while loading", follows, true)

    rows = V.StateRows({ kind = "notice", key = "somethingNew" }, "Leatherworking")
    T.eq("notice without a text", Texts(rows), "The profit list cannot be shown.")
    rows = V.StateRows({ kind = "noBook" }, nil)
    T.eq("no book, no profession name", Texts(rows), "Open the profession once so its recipes can be read.")
    rows = V.StateRows({ kind = "error", message = "bad data." }, "Leatherworking")
    T.eq("error ending in a full stop", Texts(rows),
        "The profit list could not be worked out: bad data. Run /lp diag profit and paste what it shows.")

    for _, kind in ipairs({ "noBook", "notice", "error" }) do
        local _, f = V.StateRows({ kind = kind, key = "noAddon", message = "x" }, "Leatherworking")
        T.check("no list after " .. kind, not f)
    end
end)

---------------------------------------------------------------------------
-- The rows of the list and the open card (V.Rows)
---------------------------------------------------------------------------
-- Rows judged by the real engine from a hand-made context with the prices and
-- the stock of the owner's reports 1 and 3 (vendor, a craft must leave 10s).
-- Item and recipe ids of the leggings and the hide are the game's, reagents in the
-- order the report lists them; the vest's
-- and the cloak's output ids are made up (their sale values are the reports').
local E = LazyProf.ProfitEngine
local function PInfo(kind, price, source, age, extra)
    local info = { kind = kind, price = price, source = source, ageDays = age, tooOld = false, disagree = false }
    for k, v in pairs(extra or {}) do info[k] = v end
    return info
end
local function Today(p) return PInfo("market", p, "Auctionator, today", 0) end
local function Vendor(p) return PInfo("fixed", p, "vendor (list)", nil) end
local NAMES = { [4304] = "Thick Leather", [8172] = "Cured Thick Hide", [8153] = "Wildvine", [8171] = "Thick Hide",
    [8150] = "Deeprock Salt", [9101] = "Fixed Thread", [9102] = "Auction Dye", [9103] = "Bound Rune",
    [9104] = "Sold Dye", [9401] = "Glim Shard", [9701] = "Deep Dye", [9702] = "Deep Leather",
    [9703] = "Item A", [9704] = "Item B", [9705] = "Item C" }
local function NameOf(id) return NAMES[id] or ("item " .. id) end
local function Rec(id, name, output, reagents, extra)
    local r = { id = id, name = name, learned = true, output = output, qmin = 1, qmax = 1, reagents = {} }
    for i, pair in ipairs(reagents) do r.reagents[i] = { itemId = pair[1], count = pair[2] } end
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end
local RECIPES = {
    [10572] = Rec(10572, "Wild Leather Leggings", 8212, { { 4304, 16 }, { 8153, 2 }, { 8172, 2 } }),
    [10482] = Rec(10482, "Cured Thick Hide", 8172, { { 8171, 1 }, { 8150, 1 } }),
    [10544] = Rec(10544, "Wild Leather Vest", 8211, { { 4304, 12 }, { 8153, 2 }, { 8172, 1 } }),
    [10574] = Rec(10574, "Wild Leather Cloak", 8214, { { 4304, 16 }, { 8153, 2 }, { 8172, 2 } }),
    -- made up: a fixed part too dear for 10s at any auction price, and a row of fixed prices only
    [9001] = Rec(9001, "Never Cloak", 9201, { { 9101, 1 }, { 9102, 1 } }),
    [9002] = Rec(9002, "Fixed Belt", 9202, { { 9101, 1 } }),
}
local PRICES = { [4304] = Today(499), [8153] = Today(33), [8171] = Today(691), [8150] = Today(283),
    [9101] = Vendor(900), [9102] = Today(50) }
local SELL = { [8212] = 11585, [8211] = 8002, [8214] = 9017, [9201] = 1500, [9202] = 2000 }
local PASTE_STOCK = { [4304] = 100, [8150] = 18 }

-- opts.bound = { [itemId] = true } (cannot be bought), opts.loading = { [itemId] = true }
local function JudgedState(judge, opts)
    opts = opts or {}
    local stock = opts.stock or PASTE_STOCK
    local prices = opts.prices or PRICES
    local boundIds, loading = opts.bound or {}, opts.loading or {}
    local result = E.Judge({
        mode = "vendor", minLeave = 1000, cutPercent = 5, staleDays = 3,
        recipes = RECIPES, judge = judge,
        price = function(id) return prices[id] or { kind = "none", source = "none" } end,
        market = function() return { kind = "none", source = "none" } end,
        facts = function(id)
            if loading[id] then return nil end
            return { sell = SELL[id] or 0, bind = boundIds[id] and 1 or 0 }
        end,
        bound = function(f) return f ~= nil and f.bind == 1 end,
        stock = stock,
    })
    local head = { mode = "vendor", minLeave = 1000, book = { learned = #judge }, loading = 0, names = NameOf,
        sources = { auctionator = true }, todayCount = 0, marketCount = 0, yoursCount = 0 }
    return { kind = "ok", result = result, head = head, profKey = "leatherworking", stock = stock }
end

local function UI(extra)
    local ui = { folds = {}, crafts = {}, names = NameOf }
    for k, v in pairs(extra or {}) do ui[k] = v end
    return ui
end
local function Find(rows, kind, text)
    for i, row in ipairs(rows) do
        if row.kind == kind and row.text == text then return row, i end
    end
end
local function FindText(rows, pattern)
    for i, row in ipairs(rows) do
        if type(row.text) == "string" and row.text:find(pattern, 1, true) then return row, i end
    end
end
local function Cells(row) return row and table.concat(row.cols, " | ") or "none" end
local function Outcome(o) return o and (tostring(o.caption) .. " " .. tostring(o.text) .. " / " .. tostring(o.under)) or "none" end
local PALE, RED, BLUE = "1,0.85,0.45", "1,0.3,0.3", "0.45,0.75,1"
local GREENC = "0.4,1,0.4"

T.section("closed rows, vendor (paste 1)", function()
    local state = JudgedState({ 10572, 10544, 10574 })
    local rows = V.Rows(state, { sort = "leaves", mode = "vendor" }, UI())
    local legs = Find(rows, "recipe", "Wild Leather Leggings")
    T.eq("leggings line 2", legs and legs.sub, "costs 99s 98c - returns 15% - a vendor pays 1g 15s 85c")
    T.eq("leggings one outcome", legs and #legs.outcomes, 1)
    T.eq("leggings outcome", Outcome(legs.outcomes[1]), "leaves 15s 87c / a craft, sure")
    T.eq("leggings green", Color(legs.outcomes[1].color), GREENC)
    T.eq("leggings icon is its item", legs.icon, 8212)
    T.eq("leggings closed", legs.toggle, "closed")
    local vest = Find(rows, "recipe", "Wild Leather Vest")
    T.eq("vest outcome", Outcome(vest.outcomes[1]), "leaves 9s 74c / under 10s")
    T.eq("vest pale yellow", Color(vest.outcomes[1].color), PALE)
    -- only two rows do not lose: the cloak moves up, red, with no sign
    local cloak = Find(rows, "recipe", "Wild Leather Cloak")
    T.eq("cloak moved up loses", Outcome(cloak and cloak.outcomes[1]), "loses 9s 81c / nil")
    T.eq("cloak red", Color(cloak.outcomes[1].color), RED)
    T.eq("cloak tag", cloak.tags and table.concat(cloak.tags, ", "), "reagents sell for more")
    local clicked
    rows = V.Rows(state, { sort = "leaves", mode = "vendor" }, UI({ onRow = function(id) clicked = id end }))
    Find(rows, "recipe", "Wild Leather Vest").onClick("LeftButton")
    T.eq("a row's click names its recipe", clicked, 10544)
    T.check("cards apart", Find(rows, "recipe", "Wild Leather Vest").card ~= Find(rows, "recipe", "Wild Leather Leggings").card)
end)

T.section("the open card of the leggings (paste 3, ten crafts)", function()
    local state = JudgedState({ 10572, 10544, 10574 })
    local typed
    local rows = V.Rows(state, { sort = "leaves", mode = "vendor" },
        UI({ open = 10572, crafts = { [10572] = 10 }, onCrafts = function(id, text) typed = id .. "=" .. text; return true end }))
    local legs, at = Find(rows, "recipe", "Wild Leather Leggings")
    T.eq("open", legs.toggle, "open")
    T.eq("head line", legs.sub, "costs 99s 98c today - returns 15% - a vendor pays 1g 15s 85c")
    T.eq("open card framed", legs.cardStyle, "current")
    T.eq("room line", rows[at + 1].text, "Auction prices may rise 5% together and a craft still leaves 10s 9c.")
    local card = {}
    for i = at, #rows do if rows[i].card == legs.card then card[#card + 1] = rows[i] end end
    T.eq("the card ends before the next row", rows[at + #card].card ~= legs.card, true)
    local head = Find(card, "head", "Reagent")
    T.eq("table head", head and table.concat(head.cols, " | "), "Have | Today | buying all | only this one missing")
    T.eq("table caption", head and head.caption, "Pay at most, each")

    local tl = Find(card, "cols", "16 Thick Leather")
    T.eq("Thick Leather", Cells(tl), "100 | 4s 99c | 5s 28c | 5s 35c")
    T.eq("Thick Leather ticked", tl.colChecks and tl.colChecks[1], true)
    T.eq("Thick Leather have green", Color(tl.colColors and tl.colColors[1]), GREENC)
    T.eq("profit layout", tl.layout, "profit")
    T.eq("top level", tl.indent, 0)
    local vine = Find(card, "cols", "2 Wildvine")
    T.eq("Wildvine", Cells(vine), "0 | 33c | 34c | 3s 26c")
    T.check("Wildvine not ticked", not (vine.colChecks and vine.colChecks[1]))
    local hide = Find(card, "cols", "2 Cured Thick Hide")
    T.eq("made hide", Cells(hide), "0 | 9s 74c | 10s 31c | ")
    T.eq("make tag", hide.tag, "make")
    T.eq("made sub", hide.colSubs and hide.colSubs[2], "made")
    T.eq("if bought sub", hide.colSubs and hide.colSubs[3], "if bought")
    local from = Find(card, "line", "you make it from:")
    T.check("you make it from", from ~= nil)
    local th = Find(card, "cols", "2 Thick Hide")
    T.eq("Thick Hide", Cells(th), "0 | 6s 91c | 7s 31c | 9s 84c")
    T.eq("Thick Hide one level in", th.indent, 1)
    local salt = Find(card, "cols", "2 Deeprock Salt")
    T.eq("Deeprock Salt", Cells(salt), "18 | 2s 83c | 2s 99c | 5s 76c")
    T.eq("Deeprock Salt ticked", salt.colChecks and salt.colChecks[1], true)
    T.check("two grey lines", FindText(card, "Buying all: holds when you buy every auction reagent at or under its figure.")
        and FindText(card, "Only this one missing: for a single reagent, the rest at today's prices. Do not use two of them at once."))

    local crafts = Find(card, "line", "Crafts")
    T.eq("crafts box holds 10", crafts and crafts.input and crafts.input.text, "10")
    T.eq("you buy", crafts and crafts.after, "you buy:")
    crafts.input.onCommit("12")
    T.eq("crafts typed reach the window", typed, "10572=12")
    local chips
    for _, row in ipairs(card) do if row.kind == "chips" then chips = row end end
    local list = {}
    for i, c in ipairs(chips and chips.chips or {}) do list[i] = c.text .. " [" .. tostring(c.tag) .. "]" end
    T.eq("chips", table.concat(list, ", "),
        "160 Thick Leather [buy 60], 20 Wildvine [buy 20], 20 Thick Hide [buy 20], 20 Deeprock Salt [buy 2]")
    T.check("then make", Find(card, "line", "then make 20 Cured Thick Hide") ~= nil)
    local leave = FindText(card, "crafts leave")
    T.eq("ten crafts leave", leave and leave.text, "10 crafts leave 1g 58s 70c")
    T.eq("you spend now", leave and leave.right, "You spend now 4g 49s 86c")
    T.eq("never above", (FindText(card, "Never above") or {}).text,
        "Never above (past these the craft loses money, buying all): Thick Leather 5s 78c, Wildvine 38c, Thick Hide 8s, Deeprock Salt 3s 27c")
    T.check("no sell-instead line", FindText(card, "Reagents worth more") == nil)
    T.check("no collection button", FindText(card, "collection") == nil)

    -- one craft: no "crafts leave"; a tick on a chip the stock covers
    rows = V.Rows(state, { sort = "leaves", mode = "vendor" }, UI({ open = 10572 }))
    T.check("one craft leaves nothing said", FindText(rows, "crafts leave") == nil)
    T.eq("one craft box", Find(rows, "line", "Crafts").input.text, "1")
    for _, row in ipairs(rows) do if row.kind == "chips" then chips = row end end
    T.eq("a covered chip has a tick", chips.chips[1].text .. " " .. tostring(chips.chips[1].check) .. " " .. tostring(chips.chips[1].tag),
        "16 Thick Leather true nil")
end)

T.section("the open card of the vest and the cloak", function()
    local state = JudgedState({ 10572, 10544, 10574 })
    local rows = V.Rows(state, { sort = "leaves", mode = "vendor" }, UI({ open = 10544 }))
    local _, at = Find(rows, "recipe", "Wild Leather Vest")
    T.eq("vest room", rows[at + 1].text,
        "Auction reagents must get 1% cheaper. Buy when they are at or under these figures:")
    local tl = Find(rows, "cols", "12 Thick Leather")
    T.eq("Today orange above buying all", Color(tl.colColors[2]), "1,0.5,0")

    rows = V.Rows(state, { sort = "leaves", mode = "vendor" }, UI({ open = 10574 }))
    T.eq("cloak sell instead", (FindText(rows, "Reagents worth more") or {}).text,
        "Reagents worth more than the craft: the auction reagents of one craft would sell for about 94s 98c after the cut, if they sell (the crafted item brings 90s 17c).")
end)

T.section("a row that can never leave Z, and one of fixed prices only", function()
    local state = JudgedState({ 9001, 9002 })
    local rows = V.Rows(state, { sort = "leaves", mode = "vendor" }, UI({ open = 9001 }))
    local _, at = Find(rows, "recipe", "Never Cloak")
    T.eq("never line", rows[at + 1].text,
        "Cannot leave 10s at any auction price: the reagents with a fixed price alone cost 9s.")
    local head = Find(rows, "head", "Reagent")
    T.eq("no pay columns", head and table.concat(head.cols, " | "), "Have | Today |  | ")
    T.eq("no caption", head and head.caption, nil)
    T.check("no grey pay lines", FindText(rows, "Buying all: holds") == nil)
    local fixed = Find(rows, "cols", "1 Fixed Thread")
    T.eq("fixed reagent", Cells(fixed), "0 | 9s |  | ")
    T.eq("vendor mark", fixed.colSubs[2], "vendor")

    rows = V.Rows(state, { sort = "leaves", mode = "vendor" }, UI({ open = 9002 }))
    _, at = Find(rows, "recipe", "Fixed Belt")
    T.eq("all fixed", rows[at + 1].text, "Every reagent has a vendor's price: a craft leaves 11s whatever the auction house does.")
    T.check("no grey pay lines", FindText(rows, "Buying all: holds") == nil)

    -- with pay columns a fixed reagent says so
    local s2 = JudgedState({ 9001 }, { prices = { [9101] = Vendor(100), [9102] = Today(50) } })
    rows = V.Rows(s2, { sort = "leaves", mode = "vendor" }, UI({ open = 9001 }))
    T.eq("fixed price cells", Cells(Find(rows, "cols", "1 Fixed Thread")), "0 | 1s | fixed price | fixed price")
end)

T.section("Today: age, TSM, your own price, the cell button", function()
    local prices = {}
    for k, v in pairs(PRICES) do prices[k] = v end
    prices[4304] = PInfo("market", 499, "Auctionator, 2 days old", 2)
    prices[8153] = PInfo("market", 33, "TSM, age not known", nil)
    prices[8171] = PInfo("market", 691, "your price, typed 2026-12-21", 0, { yours = true })
    local state = JudgedState({ 10572 }, { prices = prices })
    local clicked
    local rows = V.Rows(state, { sort = "leaves", mode = "vendor" },
        UI({ open = 10572, houseKey = "eu-pvp Horde", onPrice = function(id) clicked = id end }))
    local tl = Find(rows, "cols", "16 Thick Leather")
    T.eq("two days old", tl.colSubs[2], "|cffff80002d|r")
    T.eq("TSM", Find(rows, "cols", "2 Wildvine").colSubs[2], "TSM")
    local th = Find(rows, "cols", "2 Thick Hide")
    T.eq("yours", th.colSubs[2], "|cffffd100yours|r")
    local button = th.colButtons and th.colButtons[2]
    T.check("a Today button", button ~= nil)
    local lines = {}
    for i, l in ipairs(button and button.tooltip or {}) do lines[i] = l[1] end
    T.eq("its tooltip", table.concat(lines, " / "), "your price, typed 2026-12-21 / Click to type your own price")
    button.onClick("LeftButton")
    T.eq("click names the item", clicked, 8171)
    T.check("no button on a made reagent", not (Find(rows, "cols", "2 Cured Thick Hide").colButtons or {})[2])
    rows = V.Rows(state, { sort = "leaves", mode = "vendor" }, UI({ open = 10572 }))
    T.check("no button without a house", not (Find(rows, "cols", "16 Thick Leather").colButtons or {})[2])
end)

T.section("a made reagent's stock shown once", function()
    -- the hide made at two places: directly, and inside the made Sold Dye (made up)
    local recipes = {}
    for k, v in pairs(RECIPES) do recipes[k] = v end
    local saved = RECIPES
    RECIPES = recipes
    recipes[9003] = Rec(9003, "Sold Dye", 9104, { { 8172, 1 } })
    recipes[9004] = Rec(9004, "Double Belt", 9203, { { 8172, 1 }, { 9104, 1 } })
    SELL[9203] = 9000
    local ok, err = pcall(function()
        local state = JudgedState({ 9004 }, { stock = { [8172] = 3 } })
        local rows = V.Rows(state, { sort = "leaves", mode = "vendor" }, UI({ open = 9004 }))
        local hides = {}
        for _, row in ipairs(rows) do
            if row.kind == "cols" and row.text == "1 Cured Thick Hide" then hides[#hides + 1] = row.cols[1] end
        end
        T.eq("have at the first place only", table.concat(hides, ","), "3,")
    end)
    RECIPES = saved
    if not ok then error(err) end
end)

T.section("closed rows, auction (paste 4)", function()
    local red = Row("Red Dragonscale Breastplate", 98768, 100730, 29836,
        { tags = { disagree = false, needs = { "Sewing Machine" } } })
    local black = Row("Black Dragonscale Shoulders", 64966, 334034, 21736,
        { tags = { disagree = false, needs = { "Sewing Machine" }, batch = 2 } })
    local legs = Row("Wild Leather Leggings", 1587, 9998, 11585)
    legs.saleInfo = nil
    local cheap = Row("Made-up Jerkin", 774, 597, 650)   -- made up: an unsold gain
    local state = OkState({ red, black, legs, cheap }, { mode = "auction" })
    state.head.minLeave = 1000
    local rows = V.Rows(state, { sort = "leaves", mode = "auction" }, UI())
    local r = Find(rows, "recipe", "Red Dragonscale Breastplate")
    T.eq("red line 2", r.sub, "costs 10g 7s 30c - returns 98% if it sells - lowest listing less the cut 19g 94s 98c")
    T.eq("if it sells", Outcome(r.outcomes[1]), "if it sells 9g 87s 68c / nil")
    T.eq("blue", Color(r.outcomes[1].color), BLUE)
    T.eq("if not", Outcome(r.outcomes[2]), "if not -7g 8s 94c / nil")
    T.eq("if not red", Color(r.outcomes[2].color), RED)
    T.eq("red tags", table.concat(r.tags, ", "), "needs Sewing Machine")
    local b = Find(rows, "recipe", "Black Dragonscale Shoulders")
    T.eq("black tags", table.concat(b.tags, ", "), "in multiples of 2, needs Sewing Machine")
    local l = Find(rows, "recipe", "Wild Leather Leggings")
    T.eq("vendor-sold row in auction mode", #l.outcomes .. " " .. Outcome(l.outcomes[1]), "1 leaves 15s 87c / a craft, sure")
    T.eq("vendor-sold row line 2", l.sub, "costs 99s 98c - returns 15% - a vendor pays 1g 15s 85c")
    local w = Find(rows, "recipe", "Made-up Jerkin")
    T.eq("under Z if it sells", Outcome(w.outcomes[1]), "if it sells 7s 74c / under 10s")
    T.eq("if not, a gain", Outcome(w.outcomes[2]), "if not +53c / nil")
    T.eq("if not green", Color(w.outcomes[2].color), GREENC)
    -- the mode is how the state was judged, whatever prefs say
    rows = V.Rows(state, { sort = "leaves", mode = "vendor" }, UI())
    r = Find(rows, "recipe", "Red Dragonscale Breastplate")
    T.eq("auction-judged rows stay auction", #r.outcomes .. " " .. r.outcomes[1].caption, "2 if it sells")
end)

T.section("tags", function()
    local row = Row("Tagged", 2000, 1000, nil, { tags = { disagree = true, cooldown = true, range = { 1, 3 } },
        sellInstead = { reagents = 1, craft = 1 } })
    local rows = V.Rows(OkState({ row }, {}), { sort = "leaves", mode = "vendor" }, UI())
    T.eq("all tags", table.concat(Find(rows, "recipe", "Tagged").tags, ", "),
        "makes 1 to 3, counted 1, reagents sell for more, prices disagree, cooldown")
    local d = Row("Disputed", 2000, 1000, nil, { disputed = { 4304 } })
    rows = V.Rows(OkState({ d }, {}), { sort = "leaves", mode = "vendor" }, UI())
    T.eq("disputed reagent", table.concat(Find(rows, "recipe", "Disputed").tags, ", "), "prices disagree")
end)

T.section("fold heads (paste 1)", function()
    local rows = { Row("Wild Leather Leggings", 1587, 9998), Row("Wild Leather Vest", 974, 7028),
        Row("Wild Leather Helmet", 200, 6030), Row("Turtle Scale Breastplate", 197, 7370),
        Row("Nightscape Pants", -278, 8986) }
    for i = 1, 90 do rows[#rows + 1] = Row("Filler " .. i, -1000 - i, 5000) end
    for _, name in ipairs({ "Camp Tent", "Forceful Medium Armor Kit", "Mystic Medium Armor Kit", "Tanning Rack" }) do
        local u = Unjudged(name)
        u.reason = { kind = "noVendor", itemId = 1 }
        rows[#rows + 1] = u
    end
    local folded
    local state = OkState(rows, {})
    state.head.minLeave = 1000
    local out = V.Rows(state, { sort = "leaves", mode = "vendor" }, UI({ onFold = function(name) folded = name end }))
    local lose = Find(out, "group", "91 lose money at today's prices (nearest: Nightscape Pants, loses 2s 78c)")
    T.check("lose fold head", lose ~= nil and lose.toggle == "closed")
    local un = Find(out, "group", "4 cannot be judged: they sell to no vendor")
    T.check("unjudged fold head", un ~= nil)
    T.check("folded rows not drawn", Find(out, "recipe", "Nightscape Pants") == nil and Find(out, "recipe", "Camp Tent") == nil)
    lose.onClick("LeftButton")
    T.eq("fold click", folded, "lose")
    out = V.Rows(state, { sort = "leaves", mode = "vendor" }, UI({ folds = { lose = true, unjudged = true } }))
    local _, at = Find(out, "group", "91 lose money at today's prices (nearest: Nightscape Pants, loses 2s 78c)")
    T.eq("opened fold", out[at].toggle, "open")
    T.eq("its first row below", out[at + 1].text, "Nightscape Pants")
    T.eq("closed form", out[at + 1].toggle, "closed")
    local camp = Find(out, "recipe", "Camp Tent")
    T.eq("an unjudged row says why", camp and camp.sub, "sells to no vendor")
    T.eq("no outcome", camp and #(camp.outcomes or {}), 0)

    -- mixed reasons; a cost amount
    rows[#rows].reason = { kind = "loading", itemId = 1 }
    out = V.Rows(state, { sort = "leaves", mode = "vendor", maxCost = 7000 }, UI())
    T.check("mixed reasons", Find(out, "group", "4 cannot be judged: open to see why") ~= nil)
    -- over 70s: leggings, vest, breastplate, pants; the helmet alone is shown, two losers move up
    T.check("over fold", Find(out, "group", "4 cost over 70s a craft") ~= nil)
    T.eq("lose fold counts its own rows", (FindText(out, "lose money") or {}).text,
        "88 lose money at today's prices (nearest: Filler 3, loses 10s 3c)")

    -- nothing judged: only the unjudged fold
    out = V.Rows(OkState({ Unjudged("A") }, {}), { sort = "leaves", mode = "vendor" }, UI())
    T.eq("only the fold", #out .. " " .. out[1].kind .. " " .. out[1].text, "1 group 1 cannot be judged: open to see why")
end)

T.section("an unjudged row opened", function()
    local state = JudgedState({ 10572 }, { prices = { [4304] = Today(499), [8153] = Today(33), [8171] = Today(691) } })
    local rows = V.Rows(state, { sort = "leaves", mode = "vendor" }, UI({ open = 10572, folds = { unjudged = true } }))
    local _, at = Find(rows, "recipe", "Wild Leather Leggings")
    T.eq("reason line", rows[at + 1] and rows[at + 1].text,
        "No price for Cured Thick Hide: scan the auction house, or open the merchant that sells it.")
    T.eq("no price in Today", Find(rows, "cols", "2 Cured Thick Hide").cols[2], "no price")
    T.check("no crafts box", Find(rows, "line", "Crafts") == nil)
end)

T.section("a batch of two: crafts leave only for whole batches", function()
    local recipes = {}
    for k, v in pairs(RECIPES) do recipes[k] = v end
    local saved = RECIPES
    RECIPES = recipes
    recipes[9005] = Rec(9005, "Half Hide", 9105, { { 9102, 1 } }, { qmin = 2, qmax = 2, needs = { "Tanning Rack" } })
    recipes[9006] = Rec(9006, "Pair Belt", 9206, { { 9105, 1 } })
    SELL[9206] = 2000
    NAMES[9105] = "Half Hide"
    local ok, err = pcall(function()
        local state = JudgedState({ 9006 }, { stock = {} })
        local rows = V.Rows(state, { sort = "leaves", mode = "vendor" }, UI({ open = 9006, crafts = { [9006] = 3 } }))
        T.check("three crafts: nothing said", FindText(rows, "crafts leave") == nil)
        T.check("station named", Find(rows, "line", "you make it at a Tanning Rack, from:") ~= nil)
        T.check("then make with crafts and station",
            Find(rows, "line", "then make 4 Half Hide (2 crafts, at a Tanning Rack)") ~= nil)
        rows = V.Rows(state, { sort = "leaves", mode = "vendor" }, UI({ open = 9006, crafts = { [9006] = 4 } }))
        T.check("four crafts said", FindText(rows, "4 crafts leave") ~= nil)
    end)
    RECIPES = saved
    if not ok then error(err) end
end)

-- The sum over the buy chips of units to buy times the price the engine used.
local function ChipSpend(rows, row)
    local price = {}
    for _, item in ipairs(row.items) do price[item.itemId] = item.price end
    local sum, n = 0, 0
    for _, r in ipairs(rows) do
        if r.kind == "chips" then
            for _, chip in ipairs(r.chips) do
                local buy = chip.tag and tonumber(chip.tag:match("^buy (%d+)$"))
                if buy then sum, n = sum + buy * price[chip.itemId], n + 1 end
            end
        end
    end
    return sum, n
end
local function RowOf(state, id)
    for _, row in ipairs(state.result.rows) do if row.recipe.id == id then return row end end
end
local function WithRecipes(more, fn)
    local recipes = {}
    for k, v in pairs(RECIPES) do recipes[k] = v end
    for k, v in pairs(more) do recipes[k] = v end
    local saved = RECIPES
    RECIPES = recipes
    local ok, err = pcall(fn)
    RECIPES = saved
    if not ok then error(err) end
end
local function Spend(rows)
    local r = FindText(rows, "You spend now")
    if r then return r.right end
    for _, row in ipairs(rows) do
        if row.right and tostring(row.right):find("You spend now", 1, true) then return row.right end
    end
end

T.section("the chips add up to what is spent now", function()
    local state = JudgedState({ 10572 })
    local rows = V.Rows(state, {}, UI({ open = 10572, crafts = { [10572] = 10 } }))
    local row = RowOf(state, 10572)
    local sum, n = ChipSpend(rows, row)
    T.eq("leggings, report 3: chips sum to spend now", sum, E.RowTotals(row, 10, PASTE_STOCK).spendNow)
    T.eq("four buy chips", n, 4)

    -- Deep Dye made at the top and bought four levels down (inside Item C, made
    -- three levels deep); all made up.
    WithRecipes({
        [9510] = Rec(9510, "Deep Dye", 9701, { { 9702, 1 } }),
        [9511] = Rec(9511, "Item A", 9703, { { 9704, 1 } }),
        [9512] = Rec(9512, "Item B", 9704, { { 9705, 1 } }),
        [9513] = Rec(9513, "Item C", 9705, { { 9701, 1 } }),
        [9514] = Rec(9514, "Deep Coat", 9601, { { 9701, 1 }, { 9703, 1 } }),
    }, function()
        SELL[9601] = 100000
        local prices = { [9701] = Today(5000), [9702] = Today(100) }
        local s = JudgedState({ 9514 }, { prices = prices, stock = {} })
        local coat = RowOf(s, 9514)
        T.eq("the coat is judged", coat.group, "earns")
        local out = V.Rows(s, {}, UI({ open = 9514 }))
        local chips
        for _, r in ipairs(out) do if r.kind == "chips" then chips = r end end
        local list = {}
        for i, c in ipairs(chips.chips) do list[i] = c.text .. " [" .. tostring(c.tag) .. "]" end
        T.eq("mixed: the bought dye has its chip", table.concat(list, ", "), "2 Deep Dye [buy 1], 1 Deep Leather [buy 1]")
        T.check("mixed: the made dye has its line", Find(out, "line", "then make 1 Deep Dye") ~= nil)
        T.check("three levels deep: Item C made", Find(out, "line", "then make 1 Item C") ~= nil
            and Find(out, "line", "then make 1 Item A") ~= nil and Find(out, "line", "then make 1 Item B") ~= nil)
        T.eq("Item C sits three levels deep", Find(out, "cols", "1 Item C").indent, 2)
        local sum2 = ChipSpend(out, coat)
        T.eq("mixed: chips sum to spend now", sum2, E.RowTotals(coat, 1, {}).spendNow)
        T.eq("mixed: spend shown", Spend(out), "You spend now 51s")
    end)
end)

T.section("a bound reagent the stock does not cover", function()
    WithRecipes({
        [9520] = Rec(9520, "Shard Belt", 9620, { { 9401, 1 }, { 4304, 2 } }),
        [9521] = Rec(9521, "Rune Belt", 9621, { { 9401, 1 }, { 9103, 2 }, { 4304, 2 } }),
    }, function()
        SELL[9620], SELL[9621], SELL[9401], SELL[9103] = 5000, 5000, 10, 10
        local boundIds = { [9401] = true, [9103] = true }
        local s = JudgedState({ 9520 }, { bound = boundIds, stock = { [9401] = 2, [4304] = 0 } })
        local rows = V.Rows(s, {}, UI({ open = 9520, crafts = { [9520] = 10 } }))
        T.check("the only line", Find(rows, "line", "only 2 crafts: Glim Shard cannot be bought (you have 2)") ~= nil)
        T.check("no chips", (function() for _, r in ipairs(rows) do if r.kind == "chips" then return false end end return true end)())
        T.check("no crafts leave, no spend", FindText(rows, "crafts leave") == nil and Spend(rows) == nil)
        T.check("the Crafts box stays", Find(rows, "line", "Crafts") ~= nil)

        rows = V.Rows(s, {}, UI({ open = 9520, crafts = { [9520] = 2 } }))
        T.check("two crafts: no only line", FindText(rows, "only ") == nil)
        T.eq("two crafts: leave", (FindText(rows, "crafts leave") or {}).text, "2 crafts leave 79s 84c")
        T.eq("two crafts: spend", Spend(rows), "You spend now 19s 96c")
        local sum = ChipSpend(rows, RowOf(s, 9520))
        T.eq("two crafts: chips sum to spend", sum, 1996)

        local none = JudgedState({ 9520 }, { bound = boundIds, stock = { [9401] = 0 } })
        rows = V.Rows(none, {}, UI({ open = 9520, folds = { unjudged = true } }))
        T.check("no stock: only 0 crafts", Find(rows, "line", "only 0 crafts: Glim Shard cannot be bought (you have 0)") ~= nil)

        local two = JudgedState({ 9521 }, { bound = boundIds, stock = { [9401] = 2, [9103] = 6 } })
        rows = V.Rows(two, {}, UI({ open = 9521, crafts = { [9521] = 5 } }))
        T.eq("two bound reagents short, in reagent order", (FindText(rows, "only ") or {}).text,
            "only 2 crafts: Glim Shard cannot be bought (you have 2), nor Bound Rune (you have 6)")

        local plenty = JudgedState({ 9521 }, { bound = boundIds, stock = { [9401] = 2, [9103] = 100 } })
        rows = V.Rows(plenty, {}, UI({ open = 9521, crafts = { [9521] = 3 } }))
        T.eq("only the reagent that falls short is named", (FindText(rows, "only ") or {}).text,
            "only 2 crafts: Glim Shard cannot be bought (you have 2)")

        -- short at or under the crafts the stock covers: the engine can say so where one
        -- maker serves two places; not built here with real recipes, so the totals are
        -- hand-made for this one call
        local realTotals = E.RowTotals
        E.RowTotals = function(row, n, stock)
            local t = realTotals(row, n, stock)
            t.short = { 9401 }
            return t
        end
        local ok, err = pcall(function()
            rows = V.Rows(s, {}, UI({ open = 9520, crafts = { [9520] = 2 } }))
        end)
        E.RowTotals = realTotals
        if not ok then error(err) end
        T.check("short without a number of crafts",
            Find(rows, "line", "Glim Shard cannot be bought and your stock is short (you have 2)") ~= nil)
        T.check("no number of crafts said", FindText(rows, "only ") == nil)
        T.check("nothing added up", Spend(rows) == nil and FindText(rows, "crafts leave") == nil)
    end)
end)

T.section("old prices, loading data", function()
    local prices = {}
    for k, v in pairs(PRICES) do prices[k] = v end
    prices[4304] = PInfo("market", 499, "Auctionator, 3 days old", 3)
    local s = JudgedState({ 10572 }, { prices = prices })
    T.eq("a three-day price is not judged", RowOf(s, 10572).group, "unjudged")
    local rows = V.Rows(s, {}, UI({ open = 10572, folds = { unjudged = true } }))
    T.eq("an old price shows its age", Find(rows, "cols", "16 Thick Leather").colSubs[2], "|cffff80003d|r")
    prices[4304] = PRICES[4304]
    prices[8150] = PInfo("market", 283, "Auctionator, 1 day old", 1)
    rows = V.Rows(JudgedState({ 10572 }, { prices = prices }), {}, UI({ open = 10572 }))
    T.eq("one day", Find(rows, "cols", "2 Deeprock Salt").colSubs[2], "|cffff80001d|r")

    local l = JudgedState({ 10572 }, { loading = { [8212] = true } })
    rows = V.Rows(l, {}, UI({ open = 10572, folds = { unjudged = true } }))
    local legs, at = Find(rows, "recipe", "Wild Leather Leggings")
    T.eq("loading row", legs.sub, "its data is still loading")
    T.eq("loading card", rows[at + 1].text, "Its data is still loading; the list follows by itself.")
    T.check("no command named", FindText(rows, "command") == nil)
end)

T.section("an auction sale in words: what loses, how old the listing is, what is not sure", function()
    local prefs = { sort = "leaves", mode = "auction" }
    local function Listing(source, ageDays) return { price = 1, source = source, ageDays = ageDays } end
    local function Sub(info)
        local row = Row("Sold Cap", 2800, 1000, 500, { saleInfo = info })
        return Find(V.Rows(OkState({ row }, { mode = "auction" }), prefs, UI()), "recipe", "Sold Cap").sub
    end
    local base = "costs 10s - returns 280% if it sells - lowest listing less the cut 38s"
    T.eq("a listing of today says nothing more", Sub(Listing("Auctionator, today", 0)), base)
    T.eq("an older one says its age", Sub(Listing("Auctionator, 2 days old", 2)),
        base .. " |cffff8000(Auctionator, 2 days old)|r")
    T.eq("one of no known age says so", Sub(Listing("TSM, age not known")), base .. " (TSM, age not known)")

    -- a sale that loses
    local loser = Row("Lost Cap", -1200, 5000, 500)
    local state = OkState({ loser }, { mode = "auction" })
    state.head.minLeave = 1000
    local first = Find(V.Rows(state, prefs, UI()), "recipe", "Lost Cap").outcomes[1]
    T.eq("a loss carries no 'under'", Outcome(first), "if it sells -12s / nil")
    T.eq("and is red", Color(first.color), RED)

    -- the open card: a sale is never said as sure
    local function Card(row, crafts)
        local s = OkState({ row }, { mode = "auction" })
        s.head.minLeave, s.stock = 1000, {}
        return V.Rows(s, prefs, UI({ open = row.recipe.id, crafts = { [row.recipe.id] = crafts } }))
    end
    local judged = JudgedState({ 10572 }).result.rows[1]
    judged.saleInfo = Listing("Auctionator, today", 0)
    local rows = Card(judged, 10)
    T.check("the room line speaks of a sale", FindText(rows, "together and a sale still leaves 10s 9c.") ~= nil)
    local leave = FindText(rows, "10 crafts leave")
    T.eq("ten crafts, if they sell", leave and leave.text, "10 crafts leave 1g 58s 70c if they sell")
    T.eq("blue", leave and Color(leave.color), BLUE)

    local fixed = JudgedState({ 9002 }).result.rows[1]
    fixed.saleInfo = Listing("Auctionator, today", 0)
    rows = Card(fixed)
    T.check("fixed prices only: the sale is still the auction house's", FindText(rows,
        "Every reagent has a vendor's price: a sale at this listing leaves 11s.") ~= nil)
    local never = JudgedState({ 9001 }).result.rows[1]
    never.saleInfo = Listing("Auctionator, today", 0)
    T.check("a sale that can never leave Z", FindText(Card(never),
        "A sale at this listing cannot leave 10s: the reagents with a fixed price alone cost 9s.") ~= nil)
    local poor = JudgedState({ 9001 }).result.rows[1]
    poor.saleInfo, poor.S = Listing("Auctionator, today", 0), 900
    T.check("a listing under Z: that is the reason", FindText(Card(poor),
        "A sale at this listing cannot leave 10s: it brings only 9s.") ~= nil)
    local more = JudgedState({ 10572 }).result.rows[1]
    more.saleInfo, more.sellInstead = Listing("Auctionator, today", 0), { reagents = 9498, craft = 9017 }
    T.check("what the craft brings is no sure thing", FindText(Card(more),
        "if they sell (the crafted item brings 90s 17c if it sells).") ~= nil)
    local dearer = JudgedState({ 10572 }).result.rows[1]
    dearer.saleInfo, dearer.disputed, dearer.leavesDearer = Listing("Auctionator, today", 0), { 4304 }, 5
    T.check("the dearer price speaks of a sale", FindText(Card(dearer),
        "At the dearer price of Thick Leather a sale leaves 5c.") ~= nil)
end)

T.section("a vendor's price under what a craft must leave, and a loss of many crafts", function()
    local state = JudgedState({ 9001 })
    state.result.rows[1].S = 900
    T.check("the reason is the vendor's price", FindText(V.Rows(state, {}, UI({ open = 9001 })),
        "Cannot leave 10s at any auction price: a vendor pays only 9s.") ~= nil)
    local cloak = JudgedState({ 10574 })
    local leave = FindText(V.Rows(cloak, {}, UI({ open = 10574, crafts = { [10574] = 10 } })), "10 crafts leave")
    T.eq("a loss is red", leave and (leave.text .. " " .. Color(leave.color)), "10 crafts leave -98s 10c " .. RED)
end)

T.section("at auction, a row sold to a vendor says why", function()
    local why = { bound = "this item cannot be sold at auction.", ["no auction price"] = "this item has no auction price.",
        ["too old"] = "this item's auction price is too old, or of no known age.",
        ["below vendor"] = "the auction house pays no more than a vendor." }
    for note, text in pairs(why) do
        local row = JudgedState({ 10572 }).result.rows[1]
        row.saleNote = note
        local state = OkState({ row }, { mode = "auction" })
        state.head.minLeave, state.stock = 1000, {}
        local rows = V.Rows(state, { mode = "auction" }, UI({ open = 10572 }))
        T.check("why: " .. note, FindText(rows, "Counted as sold to a vendor: " .. text) ~= nil)
        rows = V.Rows(state, { mode = "auction" }, UI())
        T.check("not on a closed row: " .. note, FindText(rows, "Counted as sold") == nil)
        state.head.mode = "vendor"
        rows = V.Rows(state, { mode = "vendor" }, UI({ open = 10572 }))
        T.check("not in vendor mode: " .. note, FindText(rows, "Counted as sold") == nil)
    end
end)

T.section("a reagent from the stock only: how many crafts, and no vendor's price claimed", function()
    local recipes, saved = {}, RECIPES
    for k, v in pairs(RECIPES) do recipes[k] = v end
    RECIPES = recipes
    recipes[9010] = Rec(9010, "Rune Belt", 9210, { { 9101, 1 }, { 9103, 3 } })
    recipes[9011] = Rec(9011, "Rune Cloak", 9211, { { 9101, 1 }, { 9102, 1 }, { 9103, 3 } })
    SELL[9210], SELL[9211] = 4000, 1500
    local ok, err = pcall(function()
        local function Rows(id, held, ui)
            return V.Rows(JudgedState({ id }, { stock = { [9103] = held }, bound = { [9103] = true } }),
                { mode = "vendor" }, UI(ui))
        end
        T.eq("two crafts", table.concat(Find(Rows(9010, 6), "recipe", "Rune Belt").tags, ", "), "only 2 crafts")
        T.eq("one craft", table.concat(Find(Rows(9010, 5), "recipe", "Rune Belt").tags, ", "), "only 1 craft")
        local rows = Rows(9010, 6, { open = 9010 })
        T.check("no reagent of the auction house", FindText(rows,
            "No reagent comes from the auction house: a craft leaves 30s 70c whatever it does.") ~= nil)
        rows = Rows(9011, 6, { open = 9011 })
        T.check("never, with one from the stock", FindText(rows,
            "Cannot leave 10s at any auction price: the reagents not from the auction house alone cost 9s 30c.") ~= nil)
    end)
    RECIPES = saved
    if not ok then error(err) end
end)

T.section("the loss fold names the smallest loss, whatever the order", function()
    local rows = { Row("Good A", 2000, 1000), Row("Good B", 2000, 1000), Row("Good C", 2000, 1000),
        Row("Dear", -500, 10000), Row("Cheap", -200, 500) }
    for _, sort in ipairs({ "leaves", "return" }) do
        local out = V.Rows(OkState(rows, {}), { sort = sort, mode = "vendor" }, UI())
        T.eq("by " .. sort, (FindText(out, "lose money") or {}).text,
            "2 lose money at today's prices (nearest: Cheap, loses 2s)")
    end
end)

---------------------------------------------------------------------------
-- The list with the chosen recipe under it
---------------------------------------------------------------------------
assert(loadfile("Modules/Profit/Plan.lua"))("LazyProf", LazyProf)
local World = require("scripts.lib.profitworld")
local Shown = require("scripts.lib.shown")
local P = LazyProf.ProfitPlan
date = date or os.date   -- a global of the game

local LEGGINGS, VEST, HIDE = 10572, 10544, 8172
local GREEN, PALE, RED, BLUE = "0.4 1 0.4", "1 0.85 0.45", "1 0.3 0.3", "0.45 0.75 1"
local GREY, WHITE, GOLD = "0.7 0.7 0.7", "1 1 1", "1 0.82 0"
local function Color(c) return c and table.concat(c, " ", 1, 3) or "none" end

-- What the panel is given besides the recipe, with the order as the order module hands it out.
local function PanelUi(ctx, over)
    local ui = { n = 50, ways = {}, order = { version = 1, picks = {}, ways = {} }, priceOf = World.priceNow(ctx),
        icon = function(itemId) return "icon" .. itemId end, clicks = {} }
    ui.onWay = function(itemId, way) ui.clicks[#ui.clicks + 1] = itemId .. " " .. way end
    ui.onPrice = function(itemId) ui.clicks[#ui.clicks + 1] = "price " .. itemId end
    for key, value in pairs(over or {}) do ui[key] = value end
    return ui
end
local function OrderOf(ways, ...)
    local order = { version = 1, picks = {}, ways = ways }
    for i, entry in ipairs({ ... }) do
        local row, n, mode, plan = entry[1], entry[2], entry[3], entry[4]
        order.picks[i] = { id = row.recipe.id, name = row.recipe.name, n = n, mode = mode or "vendor", at = 0,
            plan = plan or P.Build(row, World.STOCK) }
    end
    return order
end

-- A list row or a table row as one line.
local function EntryText(row)
    if row.kind ~= "entry" then return "[" .. row.text .. "]" end
    local cells = {}
    for i, cell in ipairs(row.cells) do cells[i] = cell.text end
    return row.text .. ": " .. table.concat(cells, " / ") .. (row.suffix and " " .. row.suffix or "")
        .. (row.mark and " !" or "")
end
local function ListText(rows)
    local out = {}
    for i, row in ipairs(rows) do out[i] = EntryText(row) end
    return table.concat(out, "\n")
end
local function RowText(row)
    local cells = {}
    for i = 1, 4 do
        cells[i] = row.cols[i] .. (row.colChecks[i] and "OK" or "") ..
            (row.colButtons[i] and row.colButtons[i].plate and "*" or "") ..
            (row.colSubs[i] and "(" .. row.colSubs[i] .. ")" or "")
    end
    return ("  "):rep(row.indent) .. row.text .. ": " .. table.concat(cells, " | ") .. (row.dimmed and " dim" or "")
end
local function TableText(rows)
    local out = {}
    for i, row in ipairs(rows) do out[i] = RowText(row) end
    return table.concat(out, "\n")
end
local function RowOf(rows, name)
    for _, row in ipairs(rows) do if row.text == name then return row end end
end
local function BoxText(cost)
    local out = {}
    for i, box in ipairs(cost.boxes) do
        out[i] = box.caption .. " " .. box.amount
        for _, note in ipairs(box.notes) do out[i] = out[i] .. " (" .. note.label .. " " .. note.amount .. ")" end
    end
    return table.concat(out, "; ")
end
local function TipText(lines)
    local out = {}
    for i, line in ipairs(lines or {}) do out[i] = line[1] end
    return table.concat(out, "; ")
end
local function ButtonText(panel)
    local b = panel.button
    return b.text .. " " .. (b.enabled and "on" or "off") .. " " .. tostring(b.action)
end
local function PanelOf(overrides, id, over)
    local state, rows, ctx = World.state(overrides)
    local ui = PanelUi(ctx, over)
    return V.Panel(state, rows[id], ui), ui, rows, ctx, state
end

T.section("columns", function()
    local function Text(mode, sort)
        local columns, shown = V.Columns(mode, sort)
        local out = {}
        for i, c in ipairs(columns) do out[i] = c.key .. "=" .. c.text .. (c.sortable and "*" or "") end
        return table.concat(out, " ") .. " by " .. shown, columns
    end
    local text, columns = Text("vendor", "sale")
    T.eq("columns: vendor", text, "name=Recipe cost=Cost* sale=Vendor pays* profit=Profit* by sale")
    T.eq("columns: per craft", columns[1].sub, "per craft")
    T.eq("columns: auction", Text("auction", "unsold"), "name=Recipe cost=Cost* profit=If sold* unsold=If unsold* by unsold")
    for _, c in ipairs({ { "vendor", "unsold" }, { "auction", "sale" }, { "vendor", nil }, { "vendor", "name" } }) do
        local _, shown = V.Columns(c[1], c[2])
        T.eq("columns: " .. c[1] .. " has no " .. tostring(c[2]), shown, "profit")
    end
end)

T.section("list: vendor", function()
    local state, rows = World.state()
    local clicked
    local list, first = V.List(state, {}, { sel = VEST, order = OrderOf({}, { rows[LEGGINGS], 50 }),
        icon = function(itemId) return "icon" .. itemId end, onRow = function(id) clicked = id end })
    T.eq("list: names and money", ListText(list),
        "Wild Leather Leggings: 73s 50c / 1g 15s 85c / 42s 35c x50\nWild Leather Vest: 51s 3c / 80s 2c / 28s 99c")
    T.eq("list: the first row", first, LEGGINGS)
    T.check("list: selection, icon, no tooltip of its own", list[2].selected and not list[1].selected
        and list[1].icon == "icon8212" and list[1].tooltip == nil)
    list[2].onClick()
    T.eq("list: a click names the recipe", clicked, VEST)
    T.eq("list: the profit is green", Color(list[1].cells[3].color), GREEN)
    list = V.List(World.state({ minLeave = 3000 }), {}, {})
    T.eq("list: under Min profit pale", Color(list[2].cells[3].color), PALE)
    T.eq("list: nothing without a judgement", #V.List({ kind = "noBook" }, {}, {}), 0)
end)

-- Rows made by hand: { name, leaves, cost, vendorS, extra }.
local function HandState(mode, list)
    local rows = {}
    for i, r in ipairs(list) do
        rows[i] = r[2] and Row(r[1], r[2], r[3], r[4], r[5]) or Unjudged(r[1])
        for key, value in pairs(not r[2] and r[5] or {}) do rows[i][key] = value end
        if r[2] and mode == "vendor" then rows[i].saleInfo = nil end
    end
    return { kind = "ok", result = { rows = rows }, stock = {},
        head = { mode = mode, minLeave = Z, names = function(id) return "Item " .. id end, scan = { age = 0 } } }
end
local function Order(list)
    local out = {}
    for i, row in ipairs(list) do out[i] = row.text end
    return table.concat(out, " ")
end

T.section("list: sorted", function()
    local state = HandState("vendor", { { "B", 2000, 5000 }, { "A", 2000, 5000 }, { "C", 3000, 9000 }, { "D", 1500, 100 } })
    T.eq("sort: profit, then name", Order(V.List(state, { sort = "profit" }, {})), "C A B D")
    T.eq("sort: cost, lowest first", Order(V.List(state, { sort = "cost" }, {})), "D A B C")
    T.eq("sort: what the vendor pays", Order(V.List(state, { sort = "sale" }, {})), "C A B D")
    T.eq("sort: one the mode has no column for", Order(V.List(state, { sort = "unsold" }, {})), "C A B D")

    state = HandState("auction", {
        { "Disputed", 90000, 10, 100, { tags = { disagree = true } } }, { "A", 2000, 5000, 4000 }, { "B", 3000, 5000, 1000 },
        { "Sure", 1200, 800, 2000 }, { "Same", 1200, 900, 2100 } })
    state.result.rows[4].saleInfo = nil
    T.eq("sort: disputed last by profit", Order(V.List(state, { sort = "profit" }, {})), "B A Same Sure Disputed")
    T.eq("sort: disputed last by cost", Order(V.List(state, { sort = "cost" }, {})), "Sure Same B A Disputed")
    local list = V.List(state, { sort = "unsold" }, {})
    T.eq("sort: unsold", Order(list), "Same Sure A B Disputed")
    T.eq("auction: cells", EntryText(list[3]), "A: 50s / 20s / -10s")
    T.eq("auction: a sale is blue, unsold a loss is red", Color(list[3].cells[2].color) .. ", " .. Color(list[3].cells[3].color),
        BLUE .. ", " .. RED)
    T.eq("auction: sold to a vendor is sure", Color(list[2].cells[2].color) .. ", " .. Color(list[2].cells[3].color),
        GREEN .. ", " .. GREEN)
    T.check("auction: disputed is marked", list[5].mark and TipText(list[5].tooltip) == "prices disagree")
    list = V.List(HandState("auction", { { "A", -5, 5000, 4000 } }), {}, {})
    T.eq("auction: a losing sale is red", Color(list[1].cells[2].color), RED)
end)

T.section("list: folds", function()
    local many = { { "E1", 2000, 10 }, { "E2", 1500, 20 }, { "E3", 1200, 30 } }
    for i = 1, 90 do many[#many + 1] = { "L" .. i, -i, 5000 - i } end
    for i, kind in ipairs({ "noPrice", "loading", "noVendor", "old" }) do
        many[#many + 1] = { "U" .. i, nil, nil, nil, { reason = { kind = kind, itemId = 7, days = 5 } } }
    end
    local state, folded = HandState("vendor", many), {}
    state.head.scan.now = os.time({ year = 2026, month = 12, day = 21, hour = 12 })
    local list = V.List(state, {}, { onFold = function(name) folded[#folded + 1] = name end })
    T.eq("folds: closed", ListText({ list[4], list[5] }) .. " " .. #list, "[90 lose money]\n[4 without a price] 5")
    list[4].onClick(); list[5].onClick()
    T.eq("folds: a click names them", table.concat(folded, " "), "lose unjudged")
    T.check("folds: heads", list[4].kind == "group" and list[4].toggle == "closed")
    list = V.List(state, {}, { folds = { lose = true, unjudged = true } })
    T.check("folds: open", #list == 99 and list[4].toggle == "open" and list[5].text == "L1" and list[94].text == "L90")
    T.eq("folds: no figure, never a 0", ListText({ list[96], list[97] }), "U1: - / - / - !\nU2: - / - / - !")
    T.eq("folds: the reason", TipText(list[96].tooltip),
        "no price for Item 7: scan the auction house, or open the merchant that sells it")
    T.eq("folds: loading is not a missing price", TipText(list[97].tooltip), "loading")
    T.eq("folds: sells to nobody", TipText(list[98].tooltip), "sells to no vendor")
    T.eq("folds: an old price", TipText(list[99].tooltip), "price of Item 7 is 5 days old: scan the auction house")

    state = HandState("vendor", { { "Good", 2000, 9000 }, { "Far", -900, 10 }, { "Near", -5, 5000 }, { "Next", -50, 4000 } })
    list = V.List(state, { sort = "cost" }, {})
    T.eq("folds: the nearest losing ones fill up to three", ListText(list),
        "Good: 90s / 1g 10s / 20s\nNext: 40s / 39s 50c / -50c\nNear: 50s / 49s 95c / -5c\n[1 loses money]")
    T.eq("folds: a loss is red", Color(list[2].cells[3].color), RED)
    list, state = V.List(HandState("vendor", { { "U" } }), {}, {})
    T.check("folds: nothing drawn, nothing first", #list == 1 and state == nil)
end)

T.section("scan time", function()
    local now = os.time({ year = 2026, month = 12, day = 22, hour = 1, min = 30 })
    local scan = os.time({ year = 2026, month = 12, day = 21, hour = 23, min = 50 })
    local cases = {
        { "noted", { time = scan, now = now, age = 0 }, "21 Dec 23:50" },
        { "noted, no age told", { time = scan, now = now }, "21 Dec 23:50" },
        { "noted before the prices' day", { time = scan - 5 * 86400, now = now, age = 2 }, "20 Dec" },
        { "never noted", { now = now, age = 1 }, "21 Dec" },
        { "TSM alone", { now = now, tsm = true }, "TSM" },
        { "TSM alone, an older scan noted", { time = scan, now = now, tsm = true }, "TSM" },
        { "no prices", { now = now }, "no scan" },
        { "nothing", nil, "no scan" },
        { "over New Year", { now = os.time({ year = 2027, month = 1, day = 1, hour = 12 }), age = 1 }, "31 Dec" },
    }
    for _, c in ipairs(cases) do T.eq("scan: " .. c[1], V.ScanText(c[2]), c[3]) end
    T.eq("day: today", V.DayText(now, 0), "22 Dec")
end)

local MADE_TABLE = table.concat({
    "Thick Leather: 103 | 697 | 3s 50c | 5s 4c",
    "Wildvine: 0 | 100 | 28c | 40c",
    "Cured Thick Hide: 0 | make 100* | 9s 90c | 12s 19c",
    "  Thick Hide: 0 | 100 | 5s 68c | 8s 17c",
    "  Deeprock Salt: 18 | 82 | 2s 79c | 4s 1c" }, "\n")

T.section("panel: 50 leggings", function()
    local panel, ui = PanelOf(nil, LEGGINGS)
    T.eq("panel: the sums", BoxText(panel.cost), "Vendor pays 57g 92s 50c; Reagents 36g 75s (still to buy 32g 64s 28c); "
        .. "Profit 21g 17s 50c (at max prices 5g 2s 50c)")
    T.eq("panel: the reagents", TableText(panel.rows), MADE_TABLE)
    T.eq("panel: the button", ButtonText(panel), "Add 50 to Shopping on add")
    T.check("panel: name, icon, number, step, nothing to know", panel.name == "Wild Leather Leggings"
        and panel.icon == "icon8212" and panel.n == 50 and panel.step == 1 and panel.note == nil and #panel.tooltip == 1)
    local boxes = panel.cost.boxes
    T.eq("panel: colours of the sums", Color(boxes[1].amountColor) .. ", " .. Color(boxes[2].amountColor) .. ", "
        .. Color(boxes[3].amountColor), GREEN .. ", " .. WHITE .. ", " .. GREEN)
    T.check("panel: boxes for the widget", boxes[1].key == "sale" and boxes[2].key == "cost" and boxes[3].key == "profit"
        and boxes[3].strong and table.concat(panel.cost.operators) == "-=" and #panel.cost.footnotes == 0)
    local titles = {}
    for i, title in ipairs(panel.titles) do titles[i] = title.text .. (title.sub and "/" .. title.sub or "") end
    T.eq("panel: titles", table.concat(titles, " ") .. " " .. panel.titlesSorted,
        "Reagent Have Buy Price/no scan Max price/each max")
    T.check("panel: gold max, white price, icons", Color(panel.rows[1].colColors[4]) == GOLD and panel.rows[1].goldCol == 4
        and Color(panel.rows[1].colColors[3]) == WHITE and panel.rows[1].icon == "icon4304")
    panel.rows[3].colButtons[2].onClick()
    T.eq("panel: the way button", ui.clicks[1], "8172 buy")
    T.check("panel: what adding takes", panel.plan.id == LEGGINGS and panel.ways[HIDE] == "make" and panel.mode == "vendor")
    T.eq("panel: no own price without an auction house", panel.rows[1].colButtons[3].onClick, nil)

    panel = PanelOf({ minLeave = 5000 }, LEGGINGS)
    T.eq("panel: under Min profit pale", Color(panel.cost.boxes[3].amountColor), PALE)
    panel = PanelOf({ facts = { [8212] = { sell = 5000, bind = 0 } } }, LEGGINGS)
    T.eq("panel: a loss red", panel.cost.boxes[3].amount .. " " .. Color(panel.cost.boxes[3].amountColor), "-11g 75s " .. RED)
end)

T.section("panel: hides bought", function()
    local panel, ui = PanelOf(nil, LEGGINGS, { ways = { [HIDE] = "buy" } })
    T.eq("bought: the reagents", TableText(panel.rows), table.concat({
        "Thick Leather: 103 | 697 | 3s 50c | 5s 4c",
        "Wildvine: 0 | 100 | 28c | 40c",
        "Cured Thick Hide: 0 | buy 100* | 9s 90c | 12s 19c",
        "  Thick Hide: 0 |  | 5s 68c | 8s 17c dim",
        "  Deeprock Salt: 18 |  | 2s 79c | 4s 1c dim" }, "\n"))
    T.eq("bought: the sums", BoxText(panel.cost), "Vendor pays 57g 92s 50c; Reagents 38g 18s (still to buy 34g 57s 50c); "
        .. "Profit 19g 74s 50c (at max prices 5g 1s 50c)")
    T.check("bought: dimmed rows", panel.rows[4].alpha and panel.rows[4].alpha < 1 and not panel.rows[3].alpha)
    panel.rows[3].colButtons[2].onClick()
    T.eq("bought: the button switches back", ui.clicks[1], "8172 make")
end)

T.section("panel: the order's max prices", function()
    local _, rows = World.state()
    local both = { [HIDE] = "make" }
    -- leggings in the order, vest chosen: the vest's own figures are the lower ones
    local panel = PanelOf(nil, VEST, { n = 20, order = OrderOf(both, { rows[LEGGINGS], 50 }) })
    local leather = RowOf(panel.rows, "Thick Leather")
    T.check("order: the vest's max is its own", leather.cols[4] == "4s 80c" and leather.colButtons[4] == nil, leather.cols[4])
    -- vest in the order, leggings chosen
    panel = PanelOf(nil, LEGGINGS, { order = OrderOf(both, { rows[VEST], 20 }) })
    leather = RowOf(panel.rows, "Thick Leather")
    T.eq("order: the lower max of the vest", leather.cols[4] .. ", " .. TipText(leather.colButtons[4].tooltip),
        "4s 80c, Set by Wild Leather Vest")
    T.eq("order: also of the hide and its materials", RowOf(panel.rows, "Cured Thick Hide").cols[4] .. " "
        .. RowOf(panel.rows, "Thick Hide").cols[4] .. " " .. RowOf(panel.rows, "Deeprock Salt").cols[4], "11s 62c 7s 79c 3s 82c")
    T.eq("order: the sums are this recipe's, at the max prices of the table", BoxText(panel.cost),
        "Vendor pays 57g 92s 50c; Reagents 36g 75s (still to buy 32g 64s 28c); Profit 21g 17s 50c (at max prices 7g 53s 50c)")
    -- the order's way, and a click that holds until the recipe is added
    panel = PanelOf(nil, LEGGINGS, { order = OrderOf({ [HIDE] = "buy" }, { rows[VEST], 20 }) })
    T.eq("order: its way", RowOf(panel.rows, "Cured Thick Hide").cols[2] .. " " .. panel.ways[HIDE], "buy 100 buy")
    panel = PanelOf(nil, LEGGINGS, { ways = { [HIDE] = "make" }, order = OrderOf({ [HIDE] = "buy" }, { rows[VEST], 20 }) })
    T.eq("order: the way chosen here first", RowOf(panel.rows, "Cured Thick Hide").cols[2] .. " " .. panel.ways[HIDE], "make 100 make")
    -- in the order, only the order's ways count
    panel = PanelOf(nil, LEGGINGS, { ways = { [HIDE] = "make" }, order = OrderOf({ [HIDE] = "buy" }, { rows[LEGGINGS], 50 }) })
    T.eq("order: a recipe in it follows it", RowOf(panel.rows, "Cured Thick Hide").cols[2], "buy 100")
    -- a way chosen for an item this recipe does not use is not handed on
    panel = PanelOf(nil, LEGGINGS, { ways = { [999] = "make" } })
    T.eq("order: no foreign way", panel.ways[999], nil)
    panel = PanelOf(nil, LEGGINGS, { ways = { [4304] = "make" } })
    T.eq("order: no way that is not offered", panel.ways[4304], nil)
end)

T.section("panel: the button", function()
    local _, rows = World.state()
    local both = { [HIDE] = "make" }
    local function Order50(mode, plan) return OrderOf(both, { rows[LEGGINGS], 50, mode, plan }) end
    T.eq("button: in the order", ButtonText(PanelOf(nil, LEGGINGS, { order = Order50() })), "In Shopping off nil")
    T.eq("button: another number", ButtonText(PanelOf(nil, LEGGINGS, { n = 30, order = Order50() })), "Set to 30 on count")
    T.eq("button: sold elsewhere when added", ButtonText(PanelOf(nil, LEGGINGS, { order = Order50("auction") })),
        "Update max prices on update")
    local dearer = { prices = { [4304] = World.market(400) } }
    local panel = PanelOf(dearer, LEGGINGS, { order = Order50() })
    T.eq("button: new prices", ButtonText(panel), "Update max prices on update")
    T.check("button: the order's max stands still, the plan of now goes along", panel.rows[1].cols[4] == "5s 4c"
        and panel.rows[1].cols[3] == "4s" and panel.plan.nodes[1].max ~= 504, panel.rows[1].cols[4])
    T.eq("button: the number goes first", ButtonText(PanelOf(dearer, LEGGINGS, { n = 30, order = Order50() })), "Set to 30 on count")
    panel = PanelOf({ minLeave = 12000 }, LEGGINGS, { order = Order50() })
    T.eq("button: no new figures to take", ButtonText(panel), "In Shopping off nil")
    T.eq("button: cannot leave it", ButtonText(PanelOf({ minLeave = 12000 }, LEGGINGS)), "Add 50 to Shopping off add")
    T.eq("button: a losing recipe can be added", ButtonText(PanelOf({ prices = { [4304] = World.market(900) } }, LEGGINGS)),
        "Add 50 to Shopping on add")
    T.eq("button: a price missing", ButtonText(PanelOf({ prices = { [8153] = false } }, LEGGINGS)), "Add 50 to Shopping off add")

    -- the game's recipe is another one now
    local old = P.Build(rows[LEGGINGS], World.STOCK)
    old.nodes[1].n, old.nodes[1].max = 18, 111
    panel = PanelOf(nil, LEGGINGS, { order = Order50(nil, old) })
    T.eq("button: a changed recipe", ButtonText(panel) .. ", " .. tostring(panel.note),
        "Update max prices on update, recipe changed: update max prices")
    T.eq("button: a changed recipe shows the plan of now", TableText(panel.rows), MADE_TABLE)
    panel = PanelOf({ prices = { [8153] = false } }, LEGGINGS, { order = Order50(nil, old) })
    T.eq("button: that it changed goes before everything else", panel.note .. "; " .. panel.tooltip[3][1],
        "recipe changed: update max prices; no price for Wildvine: scan the auction house, or open the merchant that sells it")
end)

T.section("prices above the max, own and old ones", function()
    local _, rows = World.state()
    local order = OrderOf({ [HIDE] = "make" }, { rows[LEGGINGS], 50 })
    local dear = { prices = { [4304] = World.market(540) } }
    local row = PanelOf(dear, LEGGINGS, { order = order }).rows[1]
    T.eq("price: above the max red", row.cols[3] .. " " .. Color(row.colColors[3]), "5s 40c " .. RED)
    dear.stock = { [4304] = 1000 }
    row = PanelOf(dear, LEGGINGS, { order = order }).rows[1]
    T.check("price: nothing to buy: a tick, no red", row.colChecks[2] and row.cols[2] == "" and row.colButtons[2] == nil
        and Color(row.colColors[3]) == WHITE and row.toBuy == 0)
    row = PanelOf({ stock = { [HIDE] = 100 } }, LEGGINGS).rows[3]
    T.check("made reagent owned: a tick, no button", row.colChecks[2] and row.colButtons[2] == nil and row.cols[1] == "100")

    local now = os.time({ year = 2026, month = 12, day = 21, hour = 12 })
    local yours = World.market(300)
    yours.yours, yours.source = true, "your price, typed 2026-12-21"
    local tsm = { kind = "market", price = 30, source = "TSM, age not known", tooOld = false, disagree = false }
    local panel, ui = PanelOf({ scan = { now = now, age = 0 }, prices = { [4304] = yours, [8153] = tsm,
        [8171] = World.market(568, 2) } }, LEGGINGS, { houseKey = "eu-pvp Horde" })
    T.eq("price: yours", panel.rows[1].cols[3] .. " " .. panel.rows[1].colSubs[3], "3s |cffffd100yours|r")
    T.eq("price: of TSM under a scan time", panel.rows[2].colSubs[3], "TSM")
    T.eq("price: of an earlier day", panel.rows[4].cols[3] .. " " .. panel.rows[4].colSubs[3], "5s 68c |cffff800019 Dec|r")
    T.eq("price: the note says so", panel.note, "price of Thick Hide is from 19 Dec")
    T.eq("price: the header's day", panel.titles[4].sub, "21 Dec")
    panel.rows[1].colButtons[3].onClick()
    T.eq("price: a click types his own", ui.clicks[1], "price 4304")
    panel = PanelOf({ scan = { now = now, age = 2 }, prices = { [8171] = World.market(568, 2) } }, LEGGINGS)
    T.check("price: of the header's day says nothing", panel.rows[4].colSubs[3] == nil and panel.note == nil)

    panel = PanelOf({ scan = { now = now, age = 0 }, prices = { [4304] = World.market(350, 4) } }, LEGGINGS)
    T.eq("price: too old is seen, not used", panel.rows[1].cols[3] .. " " .. panel.rows[1].colSubs[3] .. " "
        .. Color(panel.rows[1].colColors[3]) .. "; " .. BoxText(panel.cost),
        "3s 50c |cffff800017 Dec|r " .. GREY .. "; Vendor pays -; Reagents -; Profit -")
    T.eq("price: too old, the note", panel.note, "price of Thick Leather is from 17 Dec")
end)

T.section("no price, loading, a vendor's price", function()
    local panel, ui = PanelOf({ prices = { [8153] = false } }, LEGGINGS, { houseKey = "eu-pvp Horde" })
    T.eq("no price: the table", TableText({ panel.rows[1], panel.rows[2] }),
        "Thick Leather: 103 | 697 | 3s 50c | -\nWildvine: 0 | 100 | no price | -")
    T.eq("no price: no sum, no notes", BoxText(panel.cost), "Vendor pays -; Reagents -; Profit -")
    T.eq("no price: the note", panel.note, "no price for Wildvine")
    panel.rows[2].colButtons[3].onClick()
    T.eq("no price: he can type one", ui.clicks[1], "price 8153")
    local list = V.List(World.state({ prices = { [8153] = false } }), {}, { folds = { unjudged = true } })
    T.eq("no price: in the list", ListText(list),
        "[2 without a price]\nWild Leather Leggings: - / - / - !\nWild Leather Vest: - / - / - !")

    panel = PanelOf({ facts = { [8153] = false } }, LEGGINGS)
    T.eq("loading: not a missing price", panel.rows[2].cols[3] .. ", " .. panel.note .. ", " .. #panel.tooltip, "loading, loading, 2")

    panel = PanelOf({ prices = { [4304] = World.fixed(350) } }, LEGGINGS)
    T.eq("vendor: after the auction reagents, the word for a max", RowText(panel.rows[5]), "Thick Leather: 103 | 697 | 3s 50c | vendor")
    T.eq("vendor: its price is white", Color(panel.rows[5].colColors[3]), WHITE)

    -- made cheaper than the vendor sells it: a max while it is made, the word once it is bought
    local vendors = { prices = { [HIDE] = World.fixed(990) } }
    T.eq("vendor sells what he makes: made", PanelOf(vendors, LEGGINGS).rows[3].cols[4], "12s 19c")
    local bought = PanelOf(vendors, LEGGINGS, { ways = { [HIDE] = "buy" } }).rows
    T.eq("vendor sells what he makes: bought, at its place", bought[3].text .. " " .. bought[3].cols[4], "Cured Thick Hide vendor")
    vendors.prices[HIDE] = World.fixed(1300)
    local row = PanelOf(vendors, LEGGINGS).rows[3]
    T.eq("vendor above the max: no button, no max", RowText(row), "Cured Thick Hide: 0 | make 100 | 13s | -")
end)

T.section("notes", function()
    local function Special(extra, reagents, over)
        local o = { recipes = { World.recipe(1, 90, 1, reagents or { { 51, 1 } }, extra) }, judge = { 1 }, stock = {},
            prices = { [51] = World.market(1000) }, facts = { [90] = { sell = 5000, bind = 0 }, [60] = { sell = 40, bind = 1 } },
            names = { [51] = "Hide", [60] = "Soul", [50] = "Strap" } }
        for key, value in pairs(over or {}) do o[key] = value end
        return o
    end
    local function Note(o, over) return PanelOf(o, 1, over) end
    local function Notes(panel)
        local out = {}
        for i = 2, #panel.tooltip do out[#out + 1] = panel.tooltip[i][1] end
        return table.concat(out, "; ")
    end
    T.eq("note: none", Notes(Note(Special())), "")
    T.eq("note: cooldown", Notes(Note(Special({ cooldown = true }))), "cooldown")
    T.eq("note: a tool", Notes(Note(Special({ needs = { "Sewing Machine" } }))), "needs Sewing Machine")
    local disputed = World.market(1000)
    disputed.disagree, disputed.dearer = true, 2000
    T.eq("note: prices disagree", Notes(Note(Special(nil, nil, { prices = { [51] = disputed } }))), "prices disagree")
    T.eq("note: reagents sell for more", Notes(Note(Special(nil, nil, { prices = { [51] = World.market(9000) } }))),
        "reagents sell for more than the craft")
    T.eq("note: under Min profit at any price", Notes(Note(Special(nil, nil, { minLeave = 6000 }))), "under Min profit at any price")

    local soul = Special({ cooldown = true }, { { 51, 1 }, { 60, 2 } }, { stock = { [60] = 7 } })
    local panel = Note(soul, { n = 3 })
    T.eq("note: only so many crafts, then the cooldown", Notes(panel), "only 3 crafts: Soul cannot be bought; cooldown")
    T.eq("note: enough for them", RowText(panel.rows[2]) .. ", " .. ButtonText(panel), "Soul: 7 | OK | - | -, Add 3 to Shopping on add")
    panel = Note(soul, { n = 4 })
    T.eq("note: one craft more", panel.note .. ", " .. ButtonText(panel) .. ", " .. panel.rows[2].cols[2] .. ", "
        .. panel.cost.boxes[1].amount, "only 3 crafts: Soul cannot be bought, Add 4 to Shopping off add, -, -")
    local list = V.List(World.state(soul), {}, {})
    T.eq("note: the same in the list", TipText(list[1].tooltip), "only 3 crafts: Soul cannot be bought; cooldown")
    soul.stock = {}
    T.eq("note: none owned", Note(soul, { n = 1 }).note, "only 0 crafts: Soul cannot be bought")

    local straps = Special({ cooldown = true }, { { 50, 1 } }, { prices = { [51] = World.market(1000) } })
    straps.recipes[2] = World.recipe(2, 50, 2, { { 51, 1 } }, { needs = { "Tanning Rack" } })
    panel = Note(straps, { n = 3 })
    T.eq("note: units left over", Notes(panel) .. ", step " .. panel.step, "1 Strap left over; cooldown, step 2")
    T.eq("made: units of whole crafts, only making possible", RowText(panel.rows[1]), "Strap: 0 | make 4 | no price | -")
    T.eq("made: the maker's station", TipText(panel.rows[1].tooltip), "needs Tanning Rack")

    panel = Note({ recipes = { World.recipe(1, 90, 1, { { 51, 1 } }, { odd = "no item", output = nil }) }, judge = { 1 } })
    T.eq("note: read wrong", panel.note .. ", " .. #panel.rows .. ", " .. panel.cost.boxes[1].amount .. ", " .. ButtonText(panel),
        "makes no item, so there is nothing to sell, 0, -, Add 50 to Shopping off add")
end)

T.section("the number of crafts", function()
    local soul = { recipes = { World.recipe(1, 90, 1, { { 51, 1 }, { 60, 2 } }) }, judge = { 1 }, stock = { [60] = 7 },
        prices = { [51] = World.market(1000) }, facts = { [90] = { sell = 5000, bind = 0 }, [60] = { sell = 40, bind = 1 } },
        names = { [51] = "Hide", [60] = "Soul" } }
    local state, rows, ctx = World.state(soul)
    -- (an endless search ends the section here instead of hanging the run)
    local function Of(n)
        local ui = PanelUi(ctx)
        ui.n = n
        debug.sethook(function() error("still searching") end, "", 5000000)
        local ok, panel = pcall(V.Panel, state, rows[1], ui)
        debug.sethook()
        return ok and panel.n .. " " .. panel.button.text .. ", " .. panel.note or panel
    end
    local only = "only 3 crafts: Soul cannot be bought"
    for _, c in ipairs({ { 0, 1 }, { -3, 1 }, { 2.5, 2 }, { 10000, 9999 }, { "abc", 1 }, { "12", 12 }, { 0 / 0, 1 },
        { math.huge, 9999 }, { nil, 1 } }) do
        local n = c[2] or 1
        T.eq("number: " .. tostring(c[1]), Of(c[1]), n .. " Add " .. n .. " to Shopping, " .. only)
    end
    debug.sethook(function() error("still searching") end, "", 5000000)
    local ok, notes = pcall(V.Notes, rows[1], nil, P.Build(rows[1], state.stock), 0,
        { nameOf = state.head.names, stock = state.stock, ways = {} })
    debug.sethook()
    T.eq("number: the notes of 0 crafts", ok and notes[1] or notes, only)
end)

T.section("auction", function()
    local auction = { mode = "auction", sales = { [8212] = World.market(20000) } }
    local panel = PanelOf(auction, LEGGINGS)
    T.eq("auction: the boxes", BoxText(panel.cost), "If sold 95g; Reagents 36g 75s (still to buy 32g 64s 28c); "
        .. "Profit 58g 25s (unsold 21g 17s 50c)")
    T.eq("auction: blue", Color(panel.cost.boxes[1].amountColor) .. ", " .. Color(panel.cost.boxes[3].amountColor), BLUE .. ", " .. BLUE)
    panel = PanelOf(auction, VEST, { n = 1 })
    T.eq("auction: a vendor pays more, a sure sum", BoxText(panel.cost) .. " " .. Color(panel.cost.boxes[3].amountColor),
        "Vendor pays 80s 2c; Reagents 51s 3c (still to buy 6s 24c); Profit 28s 99c (at max prices 10s 5c) " .. GREEN)
    local sum = { sale = 100, cost = 300, profit = -200, unsoldProfit = -250, stillToBuy = 0, short = {} }
    local cost = V.Boxes(sum, "auction", "Sells for")
    T.eq("auction: a loss red, the order's word", BoxText(cost) .. " " .. Color(cost.boxes[3].amountColor),
        "Sells for 1s; Reagents 3s (still to buy 0c); Profit -2s (unsold -2s 50c) " .. RED)
    T.eq("boxes: nothing at max prices is left out", BoxText(V.Boxes({ sale = 300, cost = 100, profit = 200, stillToBuy = 5,
        short = {} }, "vendor")), "Vendor pays 3s; Reagents 1s (still to buy 5c); Profit 2s")
    T.eq("boxes: no sum", BoxText(V.Boxes(nil, "auction")), "If sold -; Reagents -; Profit -")
    panel = PanelOf({ mode = "auction", scan = { now = os.time({ year = 2026, month = 12, day = 21, hour = 12 }), age = 0 },
        sales = { [8212] = World.market(20000, 1) } }, LEGGINGS)
    T.eq("auction: a listing of an earlier day", panel.note, "price of Wild Leather Leggings is from 20 Dec")
end)

T.section("where the stock is", function()
    local panel = PanelOf({ breakdown = { [4304] = { bags = 90, bank = 3, mail = 0, guildBank = 2,
        alts = { Zed = { bank = 4 }, Bob = { bags = 1, auctions = 3 } } } } }, LEGGINGS)
    T.eq("have: where they are", TipText(panel.rows[1].colButtons[1].tooltip),
        "Bags 90; Bank 3; Guild bank 2; Bob: bags 1, auctions 3; Zed: bank 4")
    T.eq("have: none, nothing to say", panel.rows[2].colButtons[1], nil)
end)

-- Units of a table to buy, times their prices, read from the numbers and from the text.
local function Bought(rows)
    local total, texts, seen, twice = 0, 0, {}, false
    for _, row in ipairs(rows) do
        if row.toBuy and row.toBuy > 0 then
            total = total + row.toBuy * (row.price or 0)
            local text = row.cols[2]:match("^b?u?y? ?(%d+)$") or (row.colSubs[2] or ""):match("^buy (%d+)$")
            texts = texts + (tonumber(text) or 0) * (Shown.copper(row.cols[3]) or 0)
        end
        if row.cols[1] ~= "" then
            twice = twice or seen[row.itemId]
            seen[row.itemId] = true
        end
    end
    return total, texts, twice
end

T.section("an item at several places", function()
    -- leggings of 16 Thick Leather and 1 Rugged Leather, which 5 Thick Leather make
    local o = { recipes = { World.recipe(1, 90, 1, { { 4304, 16 }, { 8170, 1 } }), World.recipe(2, 8170, 1, { { 4304, 5 } }) },
        judge = { 1 }, prices = { [8170] = World.market(2000) }, facts = { [90] = { sell = 12000, bind = 0 } },
        names = { [8170] = "Rugged Leather" } }
    local panel = PanelOf(o, 1, { n = 10 })
    T.eq("two places: counted once, one max", TableText(panel.rows), table.concat({
        "Thick Leather: 103 | 107 | 3s 50c | 5s 23c",
        "Rugged Leather: 0 | make 10* | 20s | 26s 19c",
        "  Thick Leather:  |  | 3s 50c | 5s 23c" }, "\n"))
    T.eq("two places: Buy x Price is still to buy", Bought(panel.rows), panel.sum.stillToBuy)
    panel = PanelOf(o, 1, { n = 10, ways = { [8170] = "buy" } })
    T.eq("two places: the dimmed one has no counts", RowText(panel.rows[3]), "  Thick Leather:  |  | 3s 50c | 5s 23c dim")
end)

T.section("a material of a way not taken", function()
    -- 10 Rugged Leather, bought ready at 8s; making it could pay only 2s 20c for Thick Leather
    local o = { recipes = { World.recipe(1, 90, 1, { { 8170, 10 } }), World.recipe(2, 8170, 1, { { 4304, 5 } }) },
        judge = { LEGGINGS, 1 }, prices = { [8170] = World.market(800) }, facts = { [90] = { sell = 12000, bind = 0 } },
        names = { [8170] = "Rugged Leather" } }
    local _, rows = World.state(o)
    local order = OrderOf({}, { rows[LEGGINGS], 50 })
    local panel = PanelOf(o, 1, { n = 1, order = order })
    T.eq("not taken: its max if he took it", TableText(panel.rows),
        "Rugged Leather: 0 | buy 10* | 8s | 11s\n  Thick Leather: 103 |  | 3s 50c | 2s 20c dim")
    order = OrderOf({ [8170] = "buy" }, { rows[1], 1 })
    T.eq("not taken: lowers nothing", PanelOf(o, LEGGINGS, { order = order }).rows[1].cols[4], "5s 4c")
    order.ways[8170] = "make"
    T.eq("taken: the lower one counts", PanelOf(o, LEGGINGS, { order = order }).rows[1].cols[4], "2s 20c")
end)

T.section("an order's table", function()
    local state, rows, ctx = World.state()
    local names = { [LEGGINGS] = "Wild Leather Leggings", [VEST] = "Wild Leather Vest" }
    local function TableOf(order, prices)
        local priceOf = prices or World.priceNow(ctx)
        local sum = P.Sum(order.picks, order.ways, state.stock, priceOf)
        return V.Reagents(order.picks, order.ways, sum, { priceOf = priceOf, stock = state.stock, scan = state.head.scan,
            nameOf = state.head.names, recipeName = function(id) return names[id] end }), sum
    end
    local order = OrderOf({ [HIDE] = "make" }, { rows[LEGGINGS], 50 }, { rows[VEST], 20 })
    for _, pick in ipairs(order.picks) do pick.sale = { S = rows[pick.id].S, vendorS = rows[pick.id].vendorS } end
    local list, sum = TableOf(order)
    T.eq("order table: one row an item", TableText(list), table.concat({
        "Thick Leather: 103 | 937 | 3s 50c | 4s 80c",
        "Wildvine: 0 | 140 | 28c | 38c",
        "Cured Thick Hide: 0 | make 120* | 9s 90c | 11s 62c",
        "  Thick Hide: 0 | 120 | 5s 68c | 7s 79c",
        "  Deeprock Salt: 18 | 102 | 2s 79c | 3s 82c" }, "\n"))
    T.eq("order table: who sets the max", TipText(list[1].colButtons[4].tooltip), "Set by Wild Leather Vest")
    -- the vest may not make its hides: it keeps buying them
    order.picks[2].plan.nodes[3].offer.make = false
    list, sum = TableOf(order)
    T.eq("order table: a recipe that keeps its own way", RowText(list[3]), "Cured Thick Hide: 0 | make 100*(buy 20) | 9s 90c | 11s 62c")
    T.eq("order table: still adds up", Bought(list), sum.stillToBuy)
end)

T.section("random worlds: the table is the sum", function()
    local seed = 7
    local function Random(from, to)
        seed = seed * 16807 % 2147483647
        return from + seed % (to - from + 1)
    end
    local bad, seen = { sum = 0, text = 0, twice = 0, max = 0, red = 0, vendor = 0, atMax = 0 },
        { tables = 0, several = 0, orders = 0, behind = 0, lower = 0, none = 0 }
    -- What is left with every needed unit at the max its row shows (a vendor's price, what an
    -- unbuyable one is counted at); nil when one shows none.
    local function LeftAtShown(panel, row, plan, priceOf)
        local cost, walk = 0, P.Walk({ { plan = plan, n = panel.n } }, panel.ways, nil)
        for itemId, item in pairs(walk.items) do
            local units, shown = item.buy + (walk.lack[itemId] or 0), nil
            local price, kind = priceOf(itemId)
            for _, line in ipairs(panel.rows) do
                if line.itemId == itemId and not line.dimmed then shown = line.max end
            end
            if kind ~= "market" then shown = price end
            if units > 0 and not shown then return nil end
            cost = cost + units * (shown or 0)
        end
        return panel.n * row.S - cost
    end
    -- One recipe chosen, the other in the order (added at other prices).
    local function Behind(state, rows, ctx, chosen, other, ways)
        local row, priceOf = rows[chosen], World.priceNow(ctx)
        local plan = P.Build(rows[other], state.stock)
        if row.group == "unjudged" or not plan then return end
        for _, node in ipairs(plan.nodes) do
            if node.max then node.max = math.max(1, math.floor(node.max * Random(50, 150) / 100)) end
        end
        local order = OrderOf(ways, { rows[other], Random(1, 20), nil, plan })
        local panel = V.Panel(state, row, PanelUi(ctx, { n = Random(1, 40), order = order }))
        local alone = V.Panel(state, row, PanelUi(ctx, { n = panel.n, ways = panel.ways }))
        if not panel.sum.profit then return end
        seen.behind = seen.behind + 1
        if panel.sum.atMax ~= alone.sum.atMax then seen.lower = seen.lower + 1 end
        if not panel.sum.atMax then seen.none = seen.none + 1 end
        if (panel.sum.atMax or nil) ~= LeftAtShown(panel, row, panel.plan, priceOf) then bad.atMax = bad.atMax + 1 end
    end
    for _ = 1, 1500 do
        local prices, facts, recipes, stock, id = {}, {}, {}, {}, 0
        for item = 1, 9 do
            local kind = Random(1, 20)
            prices[item] = kind <= 13 and World.market(Random(1, 900)) or kind <= 18 and World.fixed(Random(1, 900)) or false
            facts[item] = { sell = Random(0, 20), bind = kind == 20 and 1 or 0 }
            if Random(1, 3) == 1 then stock[item] = Random(1, 60) end
        end
        local function Add(output, from, yield)
            local reagents, had = {}, {}
            for _ = 1, Random(1, 4) do
                local item = Random(from, 9)
                if not had[item] then had[item] = true; reagents[#reagents + 1] = { item, Random(1, 6) } end
            end
            id = id + 1
            recipes[id] = World.recipe(id, output, yield, reagents)
            return id
        end
        for item = 1, 5 do if Random(1, 3) > 1 then Add(item, item + 1, Random(1, 3)) end end
        local judge = {}
        for item = 21, 22 do
            facts[item] = { sell = Random(200, 9000), bind = 0 }
            judge[#judge + 1] = Add(item, 1, 1)
        end
        local state, rows, ctx = World.state({ recipes = recipes, prices = prices, facts = facts, stock = stock, judge = judge,
            minLeave = Random(0, 500), mode = Random(1, 2) == 1 and "auction" or "vendor",
            sales = { [21] = World.market(Random(200, 12000)) } })
        local ways, priceOf = {}, World.priceNow(ctx)
        for item = 1, 5 do ways[item] = Random(1, 2) == 1 and "make" or "buy" end
        local function Check(list, sum, maxes)
            seen.tables = seen.tables + 1
            local total, texts, twice = Bought(list)
            if sum.stillToBuy and total ~= sum.stillToBuy then bad.sum = bad.sum + 1 end
            if sum.stillToBuy and texts ~= sum.stillToBuy then bad.text = bad.text + 1 end
            if twice then bad.twice = bad.twice + 1 end
            local places = {}
            for _, row in ipairs(list) do
                if places[row.itemId] then seen.several = seen.several + 1 end
                places[row.itemId] = true
                local entry = maxes[row.itemId]
                if not row.dimmed and entry and row.max ~= entry.max then bad.max = bad.max + 1 end
                local red = Color(row.colColors[3]) == RED
                if red and not (row.price > row.max and sum.items[row.itemId].buy > 0) then bad.red = bad.red + 1 end
                if row.cols[4] == "vendor" and select(2, priceOf(row.itemId)) ~= "fixed" then bad.vendor = bad.vendor + 1 end
            end
        end
        Behind(state, rows, ctx, judge[1], judge[2], ways)
        Behind(state, rows, ctx, judge[2], judge[1], ways)
        local picks = {}
        for _, recipeId in ipairs(judge) do
            local row = rows[recipeId]
            local ok = row.group ~= "unjudged"
            local panel = V.Panel(state, row, PanelUi(ctx, { n = Random(1, 40), ways = ways }))
            if panel.plan then
                Check(panel.rows, panel.sum, P.Maxes({ { plan = panel.plan, n = 1 } }, panel.ways))
                if ok then
                    picks[#picks + 1] = { id = recipeId, plan = panel.plan, n = panel.n, sale = { S = row.S, vendorS = row.vendorS } }
                end
            end
        end
        if #picks == 2 then
            seen.orders = seen.orders + 1
            local sum = P.Sum(picks, ways, stock, priceOf)
            Check(V.Reagents(picks, ways, sum, { priceOf = priceOf, stock = stock, nameOf = state.head.names,
                recipeName = tostring }), sum, P.Maxes(picks, ways))
        end
    end
    T.eq("random: Buy x Price over the rows is still to buy", bad.sum, 0)
    T.eq("random: also as written", bad.text, 0)
    T.eq("random: no item counted twice", bad.twice, 0)
    T.eq("random: every row in use shows the one max", bad.max, 0)
    T.eq("random: red only above the max with units to buy", bad.red, 0)
    T.eq("random: the word vendor only at a vendor's price", bad.vendor, 0)
    T.eq("random: at max prices is every needed unit at the max shown, an order behind the panel", bad.atMax, 0)
    T.check("random: enough was tried", seen.tables > 2500 and seen.several > 500 and seen.orders > 800
        and seen.behind > 1500 and seen.lower > 300 and seen.none > 20, seen.tables .. " " .. seen.several .. " "
        .. seen.orders .. " " .. seen.behind .. " " .. seen.lower .. " " .. seen.none)
end)

T.finish()
