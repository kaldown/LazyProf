-- scripts/test_route_search.lua
--
-- The search over the whole route (Modules/Pathfinder/RouteSearch.lua): which
-- recipe to craft at which skill point so that the way to the target costs
-- least, fees included. Small worlds with known answers, then random ones
-- against a brute force written here.
--
-- Run from the addon root:  lua5.1 scripts/test_route_search.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")
local T = require("scripts.lib.check").new()

local FILES = {
    "Core/Constants.lua",
    "Core/Utils.lua",
    "Core/Client/Family.lua",
    "Core/Client/Classic.lua",
    "Core/Config.lua",
    "Core/CharStore.lua",
    "Modules/Recipes/Availability.lua",
    "Modules/Recipes/Cooldowns.lua",
    "Modules/Pathfinder/Pins.lua",
    "Modules/Pathfinder/StrategyCore.lua",
    "Modules/Pathfinder/RouteSearch.lua",
    "Modules/Pathfinder/Strategies/Cheapest.lua",
    "Modules/Pathfinder/Strategies/Fastest.lua",
}

-- cooldowns: { [recipe id] = seconds }; cooldownItems: { [itemId] = { seconds, via } }
local function load(cooldowns, cooldownItems)
    harness.stubWow({ interface = 11508 })
    _G.CraftLib = {
        GetRecipeCooldown = function(_, id) return cooldowns and cooldowns[id] end,
        GetCooldownItem = function(_, id) return cooldownItems and cooldownItems[id] end,
    }
    local LazyProf = harness.loadLazyProf(FILES)
    LazyProf.RecipeAvailability.IsRecipeAvailable = function(_, recipe)
        return recipe._testSource ~= nil, recipe._testSource
    end
    return LazyProf
end

-- One reagent, of its own (item id = recipe id + 1000), one a craft. Orange over
-- 100-130 when nothing else is said.
local function recipe(id, opts)
    opts = opts or {}
    return {
        id = id, name = "Recipe " .. id, learned = not opts.source and not opts.unlearned,
        skillRequired = opts.required or 100,
        skillRange = { orange = opts.orange or opts.required or 100, yellow = opts.yellow or 130,
                       green = opts.green or 140, gray = opts.gray or 150 },
        reagents = { { itemId = 1000 + id, count = opts.count or 1, name = "Reagent " .. id } },
        _testSource = opts.source,
    }
end
local function until_(id, gray, opts)   -- orange up to where it is grey
    opts = opts or {}
    opts.yellow, opts.green, opts.gray = gray - 1, gray, gray
    return recipe(id, opts)
end

-- costs: { [recipe id] = copper of its reagent }
local function args(LazyProf, from, to, recipes, costs, more)
    local prices = {}
    for id, copper in pairs(costs) do prices[1000 + id] = copper end
    local a = { strategy = LazyProf.PathfinderStrategies.cheapest, startSkill = from, targetSkill = to,
                recipes = recipes, prices = prices, racialBonus = 0, allowGreen = false }
    for key, value in pairs(more or {}) do a[key] = value end
    return a
end

local function text(ranges)
    if not ranges then return "nil" end
    local out = {}
    for _, range in ipairs(ranges) do
        out[#out + 1] = range.from .. "-" .. range.to .. ":" .. range.recipeId
    end
    return table.concat(out, " ")
end

local A, B, C, D, G = 1, 2, 3, 4, 5

T.section("a fee that pays off later is taken", function()
    local LazyProf = load()
    local function world() return { recipe(A), recipe(B, { source = { type = "trainer", cost = 500 } }) } end
    local ranges, cost = LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 130, world(), { [A] = 100, [B] = 10 }))
    T.eq("over thirty points it pays", text(ranges), "100-130:2")
    T.eq("its cost: the fee and thirty crafts", cost, 800)
    T.check("the ranges carry no skill they were planned at", ranges.at == nil)
    ranges, cost = LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 105, world(), { [A] = 100, [B] = 10 }))
    T.eq("over five it does not", text(ranges), "100-105:1")
    T.eq("five crafts", cost, 500)

    for _, source in ipairs({ { type = "vendor", cost = 500 }, { type = "ah", price = 500 } }) do
        local _, fee = LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 130,
            { recipe(B, { source = source }) }, { [B] = 10 }))
        T.eq("a fee from: " .. source.type, fee, 800)
    end
    local _, free = LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 130,
        { recipe(B, { source = { type = "inventory", cost = 500 } }) }, { [B] = 10 }))
    T.eq("a pattern in the bags costs nothing", free, 300)
end)

T.section("it changes at any point", function()
    local LazyProf = load()
    local ranges = LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 130,
        { recipe(A), recipe(C, { required = 107 }) }, { [A] = 100, [C] = 50 }))
    T.eq("at 107, where the cheaper one is learned", text(ranges), "100-107:1 107-130:3")
end)

T.section("equal costs", function()
    local LazyProf = load()
    local same = { [A] = 50, [B] = 50 }
    T.eq("the lower recipe id", text((LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 130,
        { recipe(B), recipe(A) }, same)))), "100-130:1")
    T.eq("but the recipe in hand stays", text((LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 130,
        { recipe(A, { required = 107 }), recipe(B) }, same)))), "100-130:2")
end)

T.section("a pin holds and the rest is planned around it", function()
    local LazyProf = load()
    local function pinned(other, costs, pin)
        return text((LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 130, { recipe(A), other }, costs,
            { pins = { pin } }))))
    end
    local pin = { from = 110, to = 113, recipeId = C }
    local around = "100-110:1 110-113:3 113-130:1"
    T.eq("a dearer recipe", pinned(recipe(C), { [A] = 100, [C] = 900 }, pin), around)
    T.eq("one without a price", pinned(recipe(C), { [A] = 100 }, pin), around)
    T.eq("one the character cannot get", pinned(recipe(C, { unlearned = true }), { [A] = 100, [C] = 900 }, pin), around)
    T.eq("a green one while greens are off",
        pinned(recipe(C, { yellow = 90, green = 95, gray = 140 }), { [A] = 100, [C] = 900 }, pin), around)
    T.eq("one that gives no point there changes nothing",
        pinned(until_(C, 105), { [A] = 100, [C] = 900 }, pin), "100-130:1")
    T.eq("nor one learned later",
        pinned(recipe(C, { required = 120 }), { [A] = 100, [C] = 900 }, pin), "100-130:1")
end)

T.section("a stretch without a recipe is crossed", function()
    local LazyProf = load({ [C] = 86400 })
    local costs = { [A] = 100, [D] = 100 }
    local function world(...) return { until_(A, 110), recipe(D, { required = 115 }), ... } end
    local across = "100-110:1 115-130:4"
    local ranges, cost = LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 130, world(), costs))
    T.eq("nothing there", text(ranges), across)
    T.eq("it costs nothing", cost, 2500)
    T.eq("only a recipe without a price", text((LazyProf.RouteSearch.Ranges(
        args(LazyProf, 100, 130, world(until_(B, 115, { required = 105 })), costs)))), across)
    costs[C] = 1
    T.eq("only one on a cooldown", text((LazyProf.RouteSearch.Ranges(
        args(LazyProf, 100, 130, world(until_(C, 115, { required = 105 })), costs)))), across)
    T.eq("no recipe at all: nil", LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 130, {}, {})), nil)
    T.eq("none that can be used: nil", LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 130, { recipe(A) }, {})), nil)
end)

T.section("greens", function()
    local LazyProf = load({ [C] = 86400 }, { [1000 + C] = { seconds = 86400 } })
    local costs = { [A] = 100, [D] = 100, [G] = 1 }
    -- Green from 100: chance (115 - skill) / 50, so 0.10 at 110 and 0.08 at 111.
    local function faint() return recipe(G, { yellow = 65, green = 100, gray = 115 }) end
    local function strong() return recipe(G, { yellow = 90, green = 100, gray = 130 }) end
    local function search(more, ...)
        return text((LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 130,
            { until_(A, 110), recipe(D, { required = 115 }), ... }, costs, more))))
    end
    T.eq("off: one bridges where nothing else is", search(nil, strong()), "100-110:1 110-115:5 115-130:4")
    T.eq("off: as long as its chance is not under the floor", search(nil, faint()),
        "100-110:1 110-111:5 115-130:4")
    T.eq("on: an ordinary recipe", search({ allowGreen = true }, strong()), "100-130:5")
    local function cooldown() return until_(C, 115, { required = 110 }) end
    T.eq("off: none is slipped in for a recipe on a cooldown", search(nil, strong(), cooldown()),
        "100-110:1 115-130:4")
    local lacking = cooldown()
    lacking.reagents[2] = { itemId = 77, count = 1, name = "No price" }
    T.eq("but for one that lacks an ordinary price too", search(nil, strong(), lacking),
        "100-110:1 110-115:5 115-130:4")
    local unknown = until_(C, 115, { required = 110, unlearned = true })
    T.eq("and for one the character cannot get", search(nil, strong(), unknown),
        "100-110:1 110-115:5 115-130:4")

    local a = args(LazyProf, 100, 110, { strong() }, costs)
    a.allowGreen = nil
    a.recipes[2] = recipe(A)
    LazyProf.db.profile.includeGreenRecipes = false
    T.eq("not said: by the setting, off", text((LazyProf.RouteSearch.Ranges(a))), "100-110:1")
    LazyProf.db.profile.includeGreenRecipes = true
    T.eq("not said: by the setting, on", text((LazyProf.RouteSearch.Ranges(a))), "100-110:5")
end)

T.section("what sells for more than it costs", function()
    local LazyProf = load()
    local E, F = 6, 7
    local costs = { [E] = 100, [F] = 100 }
    local ranges, cost = LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 110, { recipe(E), recipe(F) }, costs,
        { sale = { rank = { [E] = 120, [F] = 115 } } }))
    T.eq("the one that leaves more", text(ranges), "100-110:6")
    T.eq("what it leaves comes off", cost, -200)
    local faint = recipe(F, { yellow = 90, green = 130, gray = 130 })
    ranges, cost = LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 110, { recipe(E), faint }, costs,
        { sale = { rank = { [E] = 120, [F] = 130 } } }))
    T.eq("also at a lower chance", text(ranges), "100-110:7")
    T.eq("one craft a point counts, not the extra ones", cost, -300)
end)

T.section("stock", function()
    local LazyProf = load()
    local H = 8
    local a = args(LazyProf, 100, 130, { recipe(A), recipe(H) }, { [A] = 100, [H] = 60 })
    T.eq("nothing known to be owned", text((LazyProf.RouteSearch.Ranges(a))), "100-130:8")
    local stock = { [1000 + A] = 30 }
    local ranges, cost = LazyProf.RouteSearch.Ranges(a, stock)
    T.eq("what is owned is used", text(ranges), "100-130:1")
    T.eq("for nothing", cost, 0)
    T.eq("the stock is left as it was", stock[1000 + A], 30)
    _, cost = LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 130, { recipe(A) }, { [A] = 100 }), { [1000 + A] = 15 })
    T.eq("half of it owned: half the cost", cost, 1500)
    a = args(LazyProf, 100, 130, { recipe(A), recipe(H) }, { [H] = 60 })
    T.eq("no price and all of it owned", text((LazyProf.RouteSearch.Ranges(a, { [1000 + A] = 30 }))), "100-130:1")
    T.eq("no price and one short", text((LazyProf.RouteSearch.Ranges(a, { [1000 + A] = 29 }))), "100-130:8")
end)

T.section("prices", function()
    local LazyProf = load()
    local two = { recipe(A), recipe(B) }
    local old = { oldPrices = { [1000 + B] = true } }
    T.eq("an old price: not where another covers the point",
        text((LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 130, two, { [A] = 100, [B] = 10 }, old)))), "100-130:1")
    T.eq("but where it stands alone", text((LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 130,
        { until_(A, 110), recipe(B) }, { [A] = 100, [B] = 10 }, old)))), "100-110:1 110-130:2")
    T.eq("nor when nothing of it is bought", text((LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 130, two,
        { [A] = 100, [B] = 10 }, old), { [1000 + B] = 30 }))), "100-130:2")
    local _, cost = LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 110, { recipe(A) }, { [A] = 0 },
        { madePrices = { [1000 + A] = 7 } }))
    T.eq("what making it costs stands in for a price", cost, 70)
end)

T.section("a racial bonus moves the colours", function()
    local LazyProf = load()
    T.eq("grey fifteen points later", text((LazyProf.RouteSearch.Ranges(args(LazyProf, 100, 130,
        { until_(A, 110) }, { [A] = 100 }, { racialBonus = 15 })))), "100-125:1")
end)

T.section("the strategy", function()
    local LazyProf = load()
    local a = args(LazyProf, 100, 130, { recipe(A) }, { [A] = 100 }, { strategy = {} })
    T.eq("without GetCandidates: nil", LazyProf.RouteSearch.Ranges(a), nil)

    local cheapest, asked = LazyProf.PathfinderStrategies.cheapest, 0
    a.strategy = setmetatable({ GetCandidates = function(self, ...)
        asked = asked + 1
        return cheapest.GetCandidates(self, ...)
    end }, { __index = cheapest })
    LazyProf.RouteSearch.Ranges(a)
    T.eq("is asked once a recipe, not once a point", asked, 1)

    a.recipes[2] = recipe(B)
    a.prices[1000 + B] = 1
    LazyProf.RecipeAvailability.SpecializationBlocks = function(_, r) return r.id == B end
    T.eq("what it leaves out is out", text((LazyProf.RouteSearch.Ranges(a))), "100-130:1")
end)

-- The rule again, from the other end: the least the way from `skill` to the
-- target costs with `hand` in hand, every recipe tried at every point.
local function bruteForce(Utils, w)
    local function usable(r, skill, green)
        if skill < r.skillRequired or not w.prices[r.reagents[1].itemId] then return false end
        local chance = Utils.GetSkillUpChance(skill, r.skillRange)
        local isGreen = skill >= r.skillRange.green
        if green == "bridge" then return isGreen and chance >= 0.10 end
        return chance > 0 and (green or not isGreen)
    end
    local function at(skill)
        local list = {}
        for pass = 1, w.allowGreen and 1 or 2 do
            for _, r in ipairs(w.recipes) do
                if usable(r, skill, pass == 2 and "bridge" or w.allowGreen) then list[#list + 1] = r end
            end
            if #list > 0 then break end
        end
        return list
    end
    local function point(r, skill)
        local gain = (w.sale.rank[r.id] or 0) - w.prices[r.reagents[1].itemId] * r.reagents[1].count
        if gain >= 0 then return -gain end
        return -gain / Utils.GetSkillUpChance(skill, r.skillRange)
    end
    local function fee(r) return r._testSource and r._testSource.cost or 0 end
    local memo = {}
    local function least(skill, hand)
        if skill >= w.targetSkill then return 0 end
        local key = skill .. "/" .. (hand and hand.id or 0)
        if memo[key] then return memo[key] end
        local list, best = at(skill), math.huge
        for _, r in ipairs(list) do
            best = math.min(best, point(r, skill) + (r == hand and 0 or fee(r)) + least(skill + 1, r))
        end
        if #list == 0 then best = least(skill + 1, hand) end
        memo[key] = best
        return best
    end
    -- What a list of ranges costs by the same rule; nil when one of its points
    -- is not allowed, or an allowed one is left open.
    local function walk(ranges)
        local cost, hand = 0, nil
        for skill = w.startSkill, w.targetSkill - 1 do
            local id
            for _, range in ipairs(ranges or {}) do
                if skill >= range.from and skill < range.to then id = range.recipeId end
            end
            local list, chosen = at(skill), nil
            for _, r in ipairs(list) do if r.id == id then chosen = r end end
            if (id or #list > 0) and not chosen then return nil end
            if chosen then
                cost = cost + point(chosen, skill) + (chosen == hand and 0 or fee(chosen))
                hand = chosen
            end
        end
        return cost
    end
    return least(w.startSkill, nil), walk
end

T.section("the best there is", function()
    local LazyProf = load()
    math.randomseed(20270102)
    local random = math.random
    local wrong, unlike, changes, open, first = 0, 0, 0, 0, nil
    for world = 1, 300 do
        local recipes, costs, rank = {}, {}, {}
        for id = 1, 6 do
            local required = 100 + math.max(0, random(-6, 9))
            local yellow = required + random(-15, 8)
            local green = yellow + random(1, 8)
            recipes[id] = recipe(id, { required = required, yellow = yellow, green = green,
                gray = green + random(1, 12), count = random(1, 3),
                source = random(2) == 1 and { type = "trainer", cost = random(0, 400) } or nil })
            if random(8) > 1 then costs[id] = random(1, 60) end
            if random(3) == 1 then rank[id] = random(1, 120) end
        end
        local a = args(LazyProf, 100, 112, recipes, costs,
            { sale = { rank = rank }, allowGreen = random(2) == 1 })
        local want, walk = bruteForce(LazyProf.Utils, a)
        local ranges, cost = LazyProf.RouteSearch.Ranges(a)
        if math.abs((cost or 0) - want) > 1e-6 then
            wrong = wrong + 1
            first = first or string.format("world %d: %s, the least is %s", world, tostring(cost), tostring(want))
        end
        local walked = walk(ranges)
        if not walked or math.abs(walked - want) > 1e-6 then
            unlike = unlike + 1
            first = first or string.format("world %d: %s walks to %s", world, text(ranges), tostring(walked))
        end
        local covered = 0
        for _, range in ipairs(ranges or {}) do covered = covered + range.to - range.from end
        if ranges and #ranges > 1 then changes = changes + 1 end
        if covered < 12 then open = open + 1 end
    end
    T.check("300 worlds: the cost is the least there is", wrong == 0, first)
    T.check("and the ranges cost just that", unlike == 0, first)
    T.check("many of them change the recipe, some leave a stretch open", changes >= 100 and open >= 10,
        changes .. " and " .. open)
end)

-- Was a found route worked out from the same facts? (RouteSearch.Keep, Same)
T.section("the facts a route was found from", function()
    local LazyProf = load()
    local RS = LazyProf.RouteSearch
    local EARLY = 9   -- grey at 102
    -- The route kept is A, then B (learned for 50); C is on no range.
    local function world()
        return { recipe(A), recipe(B, { source = { type = "trainer", cost = 50 } }),
                 recipe(C, { source = { type = "ah", price = 900 } }), recipe(D, { unlearned = true }),
                 until_(EARLY, 102) }
    end
    local function facts(from, more)
        local a = args(LazyProf, from, 130, world(), { [A] = 30, [B] = 20, [C] = 90, [D] = 1, [EARLY] = 5 },
            { madePrices = { [501] = 7 }, oldPrices = { [1000 + C] = true }, sale = { rank = { [A] = 3, [EARLY] = 1 } },
              pins = { { from = 98, to = 101, recipeId = A }, { from = 120, to = 122, recipeId = A } },
              settings = "vendor|cost", choices = { [501] = "craft" } })
        for key, value in pairs(more or {}) do a[key] = value end
        return a
    end
    local RANGES = { { from = 100, to = 110, recipeId = A }, { from = 110, to = 130, recipeId = B } }
    local first = facts(100)
    local memo = {}
    T.eq("an empty memo is nobody's", RS.Same(memo, first, nil), false)
    RS.Keep(memo, first, { [1000 + A] = 5 }, RANGES, "searchstock")
    T.check("it holds the ranges and their name", memo.ranges == RANGES and memo.key == "searchstock")

    -- change(a) alters the facts of one point further; stock: what is owned then.
    local function same(change, stock, from)
        local a = facts(from or 101)
        if change then change(a) end
        return RS.Same(memo, a, stock or { [1000 + A] = 4 })
    end
    T.eq("a point further: the same", same(), true)
    T.eq("at the same skill too", same(nil, nil, 100), true)
    T.eq("all of an item used up", same(nil, {}), true)
    T.eq("no stock at all left", RS.Same(memo, facts(101), nil), true)
    T.eq("what the table says now does not count, only what it said then", (function()
        first.prices[1000 + A] = 31
        local now = RS.Same(memo, first, nil)
        first.prices[1000 + A] = 30
        return now
    end)(), false)

    T.eq("the planned recipe learned", same(function(a) a.recipes[2].learned = true end), true)
    T.eq("its pattern in the bags", same(function(a) a.recipes[2]._testSource = { type = "inventory" } end), true)
    T.eq("a pin the skill has passed", same(function(a) table.remove(a.pins, 1) end), true)
    T.eq("a recipe grey by now: what it sells for", same(function(a) a.sale.rank[EARLY] = nil end, nil, 102), true)
    T.eq("and whether it is known", same(function(a) a.recipes[5].learned = false end, nil, 102), true)

    local changes = {
        { "a price", function(a) a.prices[1000 + A] = 31 end },
        { "a price gone", function(a) a.prices[1000 + D] = nil end },
        { "a price more", function(a) a.prices[1] = 5 end },
        { "a made price", function(a) a.madePrices[501] = 8 end },
        { "no made prices", function(a) a.madePrices = nil end },
        { "an old price that is current again", function(a) a.oldPrices = nil end },
        { "what a craft sells for", function(a) a.sale.rank[A] = 4 end },
        { "a craft that sells now", function(a) a.sale.rank[B] = 1 end },
        { "no sale values", function(a) a.sale = nil end },
        { "a sale value that may not rank", function(a) a.sale.values = { [B] = 9 } end },
        { "the target", function(a) a.targetSkill = 129 end },
        { "the racial bonus", function(a) a.racialBonus = 15 end },
        { "green recipes allowed", function(a) a.allowGreen = true end },
        { "a new pin", function(a) a.pins[3] = { from = 125, to = 126, recipeId = A } end },
        { "a pin gone", function(a) a.pins[2] = nil end },
        { "a pin on another recipe", function(a) a.pins[2].recipeId = B end },
        { "a setting", function(a) a.settings = "vendor|none" end },
        { "a craft-or-buy choice", function(a) a.choices = { [501] = "buy" } end },
        { "another recipe learned", function(a) a.recipes[3].learned = true end },
        { "a recipe that came on sale", function(a) a.recipes[4]._testSource = { type = "ah", price = 5 } end },
        { "a pattern that is gone", function(a) a.recipes[3]._testSource = nil end },
        { "the planned recipe out of reach", function(a) a.recipes[2]._testSource = nil end },
        { "the planned recipe dearer to learn", function(a) a.recipes[2]._testSource.cost = 51 end },
        { "a recipe unknown until now", function(a) a.recipes[6] = recipe(7) end },
        { "unlearned recipes not wanted", function() LazyProf.db.profile.suggestUnlearnedRecipes = false end },
        { "a specialization", function()
            LazyProf.RecipeAvailability.SpecializationBlocks = function(_, r) return r.id == C end end },
    }
    local blocks = LazyProf.RecipeAvailability.SpecializationBlocks
    for _, change in ipairs(changes) do
        T.eq("not the same: " .. change[1], same(change[2]), false)
        LazyProf.db.profile.suggestUnlearnedRecipes = true
        LazyProf.RecipeAvailability.SpecializationBlocks = blocks
    end
    T.eq("not the same: more of an item", same(nil, { [1000 + A] = 6 }), false)
    T.eq("not the same: an item not owned then", same(nil, { [1000 + B] = 1 }), false)
    T.eq("not the same: a lower start", same(nil, nil, 99), false)

    T.eq("still the same after all that", same(), true)

    -- B's range begins at 110. Its fee is counted there, once.
    local function learned(a) a.recipes[2].learned = true end
    T.eq("at the skill where its range begins: still to be learned there", same(nil, nil, 110), true)
    T.eq("inside its range and not learned: the fee is still ahead", same(nil, nil, 111), false)
    T.eq("inside its range and learned", same(learned, nil, 111), true)
    T.eq("inside its range with the pattern in the bags",
        same(function(a) a.recipes[2]._testSource = { type = "inventory" } end, nil, 111), true)
    T.eq("nothing of the route lies ahead", (function()
        RS.Keep(memo, facts(100), nil, { { from = 100, to = 110, recipeId = A } }, "search")
        return RS.Same(memo, facts(110), nil)
    end)(), false)
    RS.Keep(memo, facts(100), nil, nil, nil)
    T.eq("no route found: nothing to carry on", same(nil, {}), false)

    -- Green recipes by the setting, when nobody says.
    LazyProf.db.profile.includeGreenRecipes = false
    local a = facts(100)
    a.allowGreen = nil
    RS.Keep(memo, a, nil, RANGES, "search")
    T.eq("not said and off is off", RS.Same(memo, facts(100), nil), true)
    LazyProf.db.profile.includeGreenRecipes = true
    T.eq("switched on since", RS.Same(memo, a, nil), false)
end)

T.finish()
