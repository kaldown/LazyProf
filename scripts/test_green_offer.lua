-- scripts/test_green_offer.lua
--
-- What green recipes would change in the plan shown (Pathfinder:GreenOffer),
-- the player's answer (SetGreen, GreensAllowed), and when it is worked out
-- (LazyProf:ScheduleGreenOffer, Core/Init.lua; asked for by the window).
-- On the bundled WoW Forever data (scripts/lib/cooldownworld.lua).
--
-- Run from the addon root:  lua5.1 scripts/test_green_offer.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")
local World = require("scripts.lib.cooldownworld")
local T = require("scripts.lib.check").new()

local CUFFS = 1257487   -- Runecloth Cuffs, green from 275 to 295
local HIDE, OIL = 15407, 13423

-- What a vendor pays for what the two Blacksmithing plans use.
local BLACKSMITHING_VALUES = {
    [1206]=400, [2320]=2, [2835]=2, [2838]=60, [2840]=10, [2841]=50, [2842]=100, [2852]=67, [2857]=198, [2868]=507,
    [2871]=40, [3466]=500, [3470]=5, [3473]=299, [3478]=10, [3482]=918, [3483]=965, [3486]=100, [3859]=60, [3860]=400,
    [4234]=150, [6040]=1315, [7067]=400, [7076]=400, [7077]=400, [7922]=1944, [7963]=5615, [7966]=200, [7969]=250,
    [10423]=2366, [11371]=600, [12259]=8072, [12359]=600, [12365]=250, [12416]=7595, [12419]=16421, [12420]=25330,
    [12643]=75, [12644]=200, [12645]=500,
}

local function tailoring(o)
    o.prof, o.to, o.learned, o.felcloth, o.mooncloth = "tailoring", 300, "moon", 4700, 210000
    return World.run(o)
end
local function blacksmithing(o)
    o.prof, o.from, o.to, o.learned, o.patterns, o.values = "blacksmithing", 1, 300, "trainer", 50000, BLACKSMITHING_VALUES
    return World.run(o)
end
local function leatherworking(from, also)
    local prices = {}
    for id, price in pairs(World.LEATHERWORKING_PRICES) do prices[id] = price end
    for id, price in pairs(also or {}) do prices[id] = price end
    return World.run({ prof = "leatherworking", from = from, to = 300, learned = "trainer", prices = prices })
end
-- The profession of `path` planned again at `skill` (its recipes, a new path).
local function replan(LazyProf, path, skill, extra)
    local run = {
        profKey = path.professionKey, profData = { name = path.profession, milestones = path.milestones },
        recipes = path.planArgs.recipes, startSkill = skill, actualSkill = skill, hasProfession = true,
    }
    for key, value in pairs(extra or {}) do run[key] = value end
    return LazyProf.Pathfinder:BuildPath(run)
end
local function planText(path) return harness.formatSteps(path.steps, path) end
local function uses(path, recipeId)
    for _, step in ipairs(path.steps) do
        if step.recipe.id == recipeId then return true end
    end
    return false
end
local function net(LazyProf, path)
    return LazyProf.Pathfinder:Account(path.steps, path.inventory, path.sourceBreakdown, path.prices, path.sale.values).net
end
-- A table and all it holds as text (keys sorted), to compare before and after.
local function dump(value, seen)
    if type(value) ~= "table" then return tostring(value) end
    seen = seen or {}
    if seen[value] then return "<seen>" end
    seen[value] = true
    local parts = {}
    for key, entry in pairs(value) do parts[#parts + 1] = { tostring(key), entry } end
    table.sort(parts, function(a, b) return a[1] < b[1] end)
    for i, part in ipairs(parts) do parts[i] = part[1] .. "=" .. dump(part[2], seen) end
    return "{" .. table.concat(parts, ",") .. "}"
end

T.section("further: tailoring from 280", function()
    local path, LazyProf = tailoring({ from = 280 })
    local offer = LazyProf.Pathfinder:GreenOffer(path)
    T.check("an offer", offer ~= nil)
    T.eq("further", offer.kind, "further")
    T.eq("to 295", offer.reaches, 295)
    T.check("about 15 points", math.abs(offer.points - 15) < 0.1, offer.points)
    T.check("90 to 130 crafts more", offer.crafts >= 90 and offer.crafts <= 130, offer.crafts)

    -- Taken: the plan is the one the offer described.
    LazyProf.Pathfinder:SetGreen("tailoring", "yes")
    local taken = replan(LazyProf, path, 280)
    T.check("yes: Runecloth Cuffs are in the plan", uses(taken, CUFFS), planText(taken))
    T.eq("yes: the setting is not changed", LazyProf.db.profile.includeGreenRecipes, false)
    T.eq("yes: no offer any more", LazyProf.Pathfinder:GreenOffer(taken), nil)
    T.eq("the copper offered is what the net cost moves by", offer.copper, net(LazyProf, taken) - net(LazyProf, path))
    local crafts = 0
    for _, step in ipairs(taken.steps) do crafts = crafts + step.quantity end
    T.eq("and the crafts", offer.crafts, crafts)
    T.eq("another profession is not answered", LazyProf.Pathfinder:GreensAllowed("alchemy"), false)
end)

T.section("further: leatherworking once the hide and the oil have a price", function()
    local path, LazyProf = leatherworking(260, { [HIDE] = 60000, [OIL] = 3000 })
    T.eq("one gap", #path.gaps, 1)
    T.check("265 to 270", path.gaps[1] and math.floor(path.gaps[1].from) == 265 and path.gaps[1].to == 270)
    local offer = LazyProf.Pathfinder:GreenOffer(path)
    T.check("offered", offer and offer.kind == "further" and offer.reaches == 300, offer and offer.kind)
    LazyProf.Pathfinder:SetGreen("leatherworking", "yes")
    local taken = replan(LazyProf, path, 260)
    T.eq("yes: no gap", #taken.gaps, 0)
    T.eq("its copper", offer.copper, net(LazyProf, taken) - net(LazyProf, path))
    T.eq("its points: the gap", offer.points, path.gaps[1].to - path.gaps[1].from)
end)

T.section("cheaper: blacksmithing 1-300", function()
    local path, LazyProf = blacksmithing({})
    local offer = LazyProf.Pathfinder:GreenOffer(path)
    T.check("cheaper", offer and offer.kind == "cheaper", offer and offer.kind)
    T.check("by 1g or more", offer.copper >= 10000, offer.copper)
    T.eq("no skill to reach", offer.reaches, nil)
    T.check("more crafts", offer.crafts > 100, offer.crafts)
    LazyProf.Pathfinder:SetGreen("blacksmithing", "yes")
    T.eq("what the net cost falls by", offer.copper, net(LazyProf, path) - net(LazyProf, replan(LazyProf, path, 1)))
end)

-- The limits, with the accounts of the two plans set by hand.
T.section("the limits of an offer", function()
    local path, LazyProf = tailoring({ from = 280 })
    local Pathfinder = LazyProf.Pathfinder
    local green, plan = {}, { steps = { { quantity = 10 } }, gaps = {}, targetSkill = 300, actualSkill = 280,
        professionKey = "tailoring", planArgs = path.planArgs }
    local nowSpend, nowNet, greenNet = 0, 0, 0
    Pathfinder.PlanRoutes = function() return green, { gaps = green.gaps } end
    Pathfinder.Account = function(_, steps)
        if steps == green then return { net = greenNet, spend = 10 * nowSpend } end
        return { net = nowNet, spend = nowSpend }
    end
    local function offer(o)
        plan.gaps, green.gaps = o.gaps or {}, o.greenGaps or {}
        nowSpend, nowNet, greenNet = o.spend or 0, o.net or 0, (o.net or 0) - (o.saves or 0)
        local result = Pathfinder:GreenOffer(plan)
        return result and result.kind, result
    end
    T.eq("a tenth of what is spent", offer({ spend = 200000, net = 150000, saves = 20000 }), "cheaper")
    T.eq("a copper less", offer({ spend = 200000, net = 150000, saves = 19999 }), nil)
    T.eq("1g", offer({ spend = 30000, net = 25000, saves = 10000 }), "cheaper")
    T.eq("under 1g, half of it", offer({ spend = 19998, net = 19998, saves = 9999 }), nil)
    T.eq("10g of a dear plan, under a tenth", offer({ spend = 2230000, net = 1400000, saves = 100000 }), "cheaper")
    T.eq("a copper less than 10g of it", offer({ spend = 2230000, net = 1400000, saves = 99999 }), nil)
    T.eq("dearer", offer({ spend = 200000, net = 150000, saves = -50000 }), nil)
    local stop = { { from = 290, to = 300 } }
    T.eq("1 point further is none", offer({ gaps = stop, greenGaps = { { from = 291, to = 300 } } }), nil)
    T.eq("saving by covering less is none",
        offer({ spend = 200000, net = 150000, saves = 90000, greenGaps = { { from = 299.5, to = 300 } } }), nil)
    local kind, both = offer({ gaps = stop, spend = 200000, net = 150000, saves = 60000 })
    T.eq("further and cheaper: further", kind, "further")
    T.eq("its copper is below zero", both.copper, -60000)
    T.eq("no gap left: the target", both.reaches, 300)
end)

T.section("greens that only shrink a later gap", function()
    -- 100-110 the first recipe, 110-120 nothing at all, from 120 the second:
    -- from 146 on its chance is under the 10% a bridge takes.
    local function recipe(id, orange, yellow, green, gray)
        return { id = id, name = "R" .. id, itemId = 900000 + id, skillRequired = orange, learned = true,
            skillRange = { orange = orange, yellow = yellow, green = green, gray = gray },
            reagents = { { itemId = 2320, count = 1, name = "Coarse Thread" } } }
    end
    local recipes = { recipe(1, 90, 105, 108, 110), recipe(2, 120, 121, 130, 150) }
    local first, LazyProf = tailoring({ from = 280 })
    local path = replan(LazyProf, first, 100, { recipes = recipes,
        profData = { name = "tailoring", milestones = { 150 } } })
    T.eq("fixture: two gaps", #path.gaps, 2)
    local offer = LazyProf.Pathfinder:GreenOffer(path)
    T.check("further", offer and offer.kind == "further", offer and offer.kind)
    T.eq("where the plan first stops does not move", offer.reaches, nil)
    T.eq("the points are the second gap", offer.points, path.gaps[2].to - path.gaps[2].from)
end)

T.section("no offer", function()
    local path, LazyProf = leatherworking(250)
    T.eq("leatherworking 250 at real prices", LazyProf.Pathfinder:GreenOffer(path), nil)
    path, LazyProf = tailoring({ from = 280, profile = { includeGreenRecipes = true } })
    T.eq("the setting is on", LazyProf.Pathfinder:GreenOffer(path), nil)
    T.check("and the cuffs are planned", uses(path, CUFFS))
    path, LazyProf = tailoring({ from = 280 })
    LazyProf.Pathfinder:SetGreen("tailoring", "no")
    T.eq("no: none", LazyProf.Pathfinder:GreenOffer(path), nil)
    T.eq("no: greens stay out", planText(replan(LazyProf, path, 280)), planText(path))
    path, LazyProf = tailoring({ from = 280 })
    T.eq("from skill 1", LazyProf.Pathfinder:GreenOffer(replan(LazyProf, path, 1, { actualSkill = 280, planFromOne = true })), nil)
    T.eq("at the target", LazyProf.Pathfinder:GreenOffer(replan(LazyProf, path, 300)), nil)
    T.eq("no path", LazyProf.Pathfinder:GreenOffer(nil), nil)
end)

T.section("working it out changes nothing", function()
    -- Owned stock and a remembered route: every candidate route is planned.
    local route = { { from = 230, to = 300, recipeId = CUFFS }, at = 230 }
    local path, LazyProf = tailoring({ from = 230, own = { [14048] = 20 }, route = route,
        pins = { { from = 232, to = 235, recipeId = CUFFS } } })
    -- What the shown path says of a recipe stays, also when the world has
    -- moved on since: every pattern is listed now.
    local store = LazyProf.CharStore:Get()
    local pathBefore, storeBefore = dump(path), dump(store)
    _G.TSM_API = { GetCustomPriceValue = function() return 1 end }
    local PlanRoutes, asked = LazyProf.Pathfinder.PlanRoutes, nil
    LazyProf.Pathfinder.PlanRoutes = function(self, args) asked = args return PlanRoutes(self, args) end
    T.check("an offer", LazyProf.Pathfinder:GreenOffer(path) ~= nil)
    T.check("the remembered route is no candidate for it", path.planArgs.previous ~= nil and asked.previous == nil)
    T.check("the path, its recipes included", dump(path) == pathBefore)
    T.check("the route, the pins, the answer", dump(store) == storeBefore)
    T.check("no memo is left behind", LazyProf.RecipeAvailability._memo == nil)
end)

T.section("its searched route is a memory of its own", function()
    local path, LazyProf = tailoring({ from = 230, own = { [14048] = 20 } })
    local Pathfinder = LazyProf.Pathfinder
    local memo = Pathfinder.searched.tailoring
    T.check("fixture: the plan has one", memo ~= nil and memo.ranges ~= nil)
    local before = dump(memo)
    local PlanRoutes, route = Pathfinder.PlanRoutes, nil
    Pathfinder.PlanRoutes = function(...)
        local steps, meta
        steps, meta, route = PlanRoutes(...)
        return steps, meta, route
    end
    Pathfinder:GreenOffer(path)
    T.eq("the offer is searched", route.searched, "new")
    T.eq("the plan's memory is as it was", dump(memo), before)
    local nextPath = replan(LazyProf, path, 231)
    T.eq("the next plan is carried on", nextPath.route.searched, "carried")
    Pathfinder:GreenOffer(nextPath)
    T.eq("and so is its offer", route.searched, "carried")
end)

T.section("the answer", function()
    local path, LazyProf = tailoring({ from = 230 })
    local Pathfinder, store = LazyProf.Pathfinder, LazyProf.CharStore:Profession("tailoring")
    T.check("fixture: a route is remembered", store.route ~= nil)
    Pathfinder:SetGreen("tailoring", "no")
    T.check("no keeps the route", store.route ~= nil and store.green == "no")
    Pathfinder:SetGreen("tailoring", "yes")
    T.check("yes forgets it", store.route == nil and store.green == "yes")
    replan(LazyProf, path, 230)
    T.check("a new one is remembered", store.route ~= nil)
    Pathfinder:SetGreen("tailoring", "no")
    T.check("leaving them out forgets it again", store.route == nil and store.green == "no")
    Pathfinder:SetGreen("tailoring", "yes")
    LazyProf.db.profile.saleValueMode = "none"
    Pathfinder:SetTargetSkill("tailoring", 290, 230, { 300 })
    T.check("another setting and target: still yes", uses(replan(LazyProf, path, 230), CUFFS) and store.green == "yes")
end)

-- When it is worked out ------------------------------------------------------------

-- Core/Init.lua over the planner, a clock, and a window that shows what it is
-- given and asks at every redraw, as the real one does.
-- Every item's data has come (o.waits: until env.arrived is set, that item's has not).
local function live(o, world)
    o = o or { from = 280 }
    local path, LazyProf = (world or tailoring)(o)
    local clock, timers = 0, {}
    _G.GetTime = function() return clock end
    _G.C_Timer = { After = function(delay, fn) timers[#timers + 1] = { due = clock + delay, fn = fn } end }
    local env = { path = path, LazyProf = LazyProf, offers = 0, plans = 0, redraws = 0, skill = path.actualSkill }
    local GetItemInfo = LazyProf.Client.GetItemInfo
    LazyProf.Client.GetItemInfo = function(self, id)
        if id == o.waits and not env.arrived then return nil end
        if not GetItemInfo(self, id) then return "item " .. id, nil, 1, 1, 1, "", "", 1, "", 1, 0 end
        return GetItemInfo(self, id)
    end
    LazyProf.SaleValue.waiting = {}
    function env.advance(seconds)
        local stop = clock + seconds
        while true do
            local at
            for i, timer in ipairs(timers) do
                if timer.due <= stop + 1e-9 and (not at or timer.due < timers[at].due) then at = i end
            end
            if not at then break end
            local timer = table.remove(timers, at)
            clock = math.max(clock, timer.due)
            timer.fn()
        end
        clock = stop
    end
    assert(loadfile("Core/Init.lua"))("LazyProf", LazyProf)
    LazyProf.Debug = function() end
    LazyProf.IsDebugEnabled = function() return false end
    LazyProf.Inventory.InvalidateCache = function() end
    LazyProf.GuideWindow = {
        shown = true,
        IsShown = function(self) return self.shown end,
        Refresh = function(self)
            if not self.shown then self.needsRender = true return end
            env.redraws = env.redraws + 1
            if self.tab ~= "profit" then LazyProf:ScheduleGreenOffer(self.path) end
        end,
        Update = function(self, newPath) self.path = newPath; LazyProf:ScheduleGreenOffer(newPath) end,
        HideLive = function(self) self.path = nil end,
        PlanningPath = function(self) return self.planned end,
        RefreshPlanning = function() end,
    }
    env.window = LazyProf.GuideWindow
    LazyProf.Client.IsOpen = function() return true end
    LazyProf.Client.KnowsRecipe = function() return nil end
    LazyProf.Client.GetLine = function() return path.professionKey, env.skill, 300 end
    LazyProf.Pathfinder.Calculate = function(self)
        self.currentPath = replan(LazyProf, path, env.skill)
        return self.currentPath
    end
    local PlanRoutes, GreenOffer = LazyProf.Pathfinder.PlanRoutes, LazyProf.Pathfinder.GreenOffer
    LazyProf.Pathfinder.PlanRoutes = function(...) env.plans = env.plans + 1 return PlanRoutes(...) end
    LazyProf.Pathfinder.GreenOffer = function(...) env.offers = env.offers + 1 return GreenOffer(...) end
    function env.kept() return LazyProf.Pathfinder.greenOffers[path.professionKey] end
    return env
end

T.section("worked out after a quiet moment", function()
    local env = live()
    env.LazyProf:Recalculate("test")
    T.eq("a calculation plans once", env.plans, 1)
    env.advance(1.9)
    T.check("not before 2 seconds", env.plans == 1 and env.kept() == nil)
    env.advance(0.2)
    T.check("then the offer is there", env.kept() and env.kept().offer.reaches == 295 and env.kept().target == 300)
    T.eq("one redraw", env.redraws, 1)
    env.advance(60)
    T.eq("its redraw does not ask again", env.offers, 1)

    -- The same plan once more: nothing to draw, never gone.
    local before, redraws = env.kept().offer, env.redraws
    env.LazyProf:Recalculate("item info settled")
    T.check("the same plan again: it stays meanwhile", env.kept().offer == before)
    env.advance(10)
    T.eq("worked out once for it", env.offers, 2)
    T.check("the same offer: no redraw", env.kept() ~= nil and env.redraws == redraws, env.redraws - redraws)
end)

T.section("another path before that", function()
    local env = live()
    local first = env.path
    env.window:Update(first)
    env.advance(1)
    local second = replan(env.LazyProf, first, 281)
    env.window:Update(second)
    local asked = {}
    local GreenOffer = env.LazyProf.Pathfinder.GreenOffer
    env.LazyProf.Pathfinder.GreenOffer = function(self, path) asked[#asked + 1] = path return GreenOffer(self, path) end
    env.advance(1.5)
    T.eq("the wait starts again", #asked, 0)
    env.advance(10)
    T.check("only the second is worked out", #asked == 1 and asked[1] == second)
    env.window:Update(first)
    env.advance(3)
    T.check("the first, shown again, gets its turn", #asked == 2 and asked[2] == first)

    env = live()
    env.window:Update(env.path)
    env.window.path = nil
    env.advance(5)
    T.check("the profession closed: dropped", env.offers == 0 and env.kept() == nil)
    env.window:Update(env.path)
    env.advance(1.8)
    env.LazyProf:ScheduleRecalculation("skill changed")
    env.advance(0.3)
    T.eq("a recalculation is coming: left to its path", env.offers, 0)
    env.advance(5)
    T.eq("which gets it", env.offers, 1)
end)

T.section("the window is hidden", function()
    local env = live()
    env.window:Update(env.path)
    env.window.shown = false   -- combat
    env.advance(30)
    T.check("nothing is worked out", env.offers == 0 and env.redraws == 0)
    T.check("a redraw is noted", env.window.needsRender)
    env.window.shown = true
    env.window:Refresh()
    env.advance(3)
    T.check("shown again: worked out", env.offers == 1 and env.kept() ~= nil)
    env = live()
    env.window:Update(env.path)
    _G.InCombatLockdown = function() return true end
    env.advance(3)
    T.check("in combat nothing runs, shown or not", env.offers == 0 and env.redraws == 0)
    _G.InCombatLockdown = function() return false end
    env.window:Refresh()
    env.advance(3)
    T.eq("the next redraw after it asks again", env.offers, 1)
    env.LazyProf.GuideWindow = nil
    env.path.greenOfferAsked = nil
    env.LazyProf:ScheduleGreenOffer(env.path)
    env.LazyProf:ScheduleGreenOffer(nil)
    env.advance(3)
    T.eq("no window: nothing, and no error", env.offers, 1)
end)

T.section("how long an offer stays", function()
    local function offered()
        local env = live()
        env.LazyProf:Recalculate("test")
        env.advance(3)
        assert(env.kept(), "fixture: no offer")
        return env, env.kept().offer
    end
    local env, old = offered()
    env.skill = 281
    env.LazyProf:Recalculate("skill changed")
    T.check("a skill-up keeps it", env.kept() and env.kept().offer == old)
    env.advance(3)
    T.check("until the new one is there", env.kept().offer ~= old and env.kept().offer.crafts < old.crafts)
    env.skill = 295
    env.LazyProf:Recalculate("skill changed")
    T.eq("gone at the skill it promised", env.kept(), nil)
    env.advance(3)
    T.eq("and nothing more to offer there", env.kept(), nil)

    env = offered()
    env.LazyProf.CharStore:Profession("tailoring").target = 290
    env.LazyProf:Recalculate("target changed")
    T.eq("another target: gone at once", env.kept(), nil)
    env.advance(3)
    T.eq("the next one is for that target", env.kept() and env.kept().offer.reaches, 290)

    for _, setting in ipairs({ { "saleValueMode", "none" }, { "includeGreenRecipes", true }, { "strategy", "fastest" } }) do
        env = offered()
        env.LazyProf.db.profile[setting[1]] = setting[2]
        env.LazyProf:Recalculate("setting changed")
        T.eq(setting[1] .. ": gone at once", env.kept(), nil)
    end
    for _, answer in ipairs({ "yes", "no" }) do
        env = offered()
        env.LazyProf.Pathfinder:SetGreen("tailoring", answer)
        T.eq(answer .. ": gone at once", env.kept(), nil)
        env.LazyProf:Recalculate("test")
        env.advance(5)
        T.eq(answer .. ": and it does not come back", env.kept(), nil)
    end
end)

-- The whole shopping list of `path` bought: what a scan gives then.
local function buyAll(LazyProf, path)
    local list = LazyProf.Pathfinder:Account(path.steps, path.inventory, path.sourceBreakdown, path.prices, path.sale.values).missing
    local owned, breakdown = {}, {}
    for id, count in pairs(path.inventory) do owned[id] = count end
    for _, row in ipairs(list.rows) do owned[row.itemId] = (owned[row.itemId] or 0) + row.toBuy end
    for id, count in pairs(owned) do breakdown[id] = { bags = count } end
    LazyProf.Inventory.ScanAll = function()
        local copy = {}
        for id, count in pairs(owned) do copy[id] = count end
        return copy, breakdown
    end
    return owned
end

T.section("the stock changes under the plan shown", function()
    for _, view in ipairs({ "live", "planning" }) do
        local p = view .. ": "
        local env = live({}, blacksmithing)
        local LazyProf, path = env.LazyProf, env.path
        if view == "planning" then
            env.window.planned = path
            LazyProf.Client.IsOpen = function() return false end
        else
            LazyProf.Pathfinder.currentPath = path
        end
        env.window:Update(path)
        env.advance(3)
        local old = env.kept().offer
        T.eq(p .. "offered", env.offers, 1)

        -- (A scan of the same stock is a new table with the same counts.)
        LazyProf.Inventory.ScanAll = function() return {}, {} end
        LazyProf:RefreshShoppingList()
        env.advance(10)
        T.eq(p .. "the same stock: nothing is asked", env.offers, 1)

        buyAll(LazyProf, path)
        LazyProf:RefreshShoppingList()
        env.advance(9.9)
        T.check(p .. "bought: the old one stays for the 10 s wait", env.offers == 1 and env.kept().offer == old)
        env.advance(0.2)
        T.eq(p .. "then it is worked out again, once", env.offers, 2)
        local fresh = LazyProf.Pathfinder:GreenOffer(path)
        T.eq(p .. "as a new one says", dump(env.kept() and env.kept().offer), dump(fresh))
        T.check(p .. "and less than before", fresh == nil or fresh.copper < old.copper, fresh and fresh.copper)
        local offers = env.offers
        LazyProf:RefreshShoppingList()
        env.advance(60)
        T.eq(p .. "the same stock again: nothing", env.offers, offers)
    end

    -- The merchant panel puts a scan of its own into the path first.
    local env = live({}, blacksmithing)
    local LazyProf, path = env.LazyProf, env.path
    LazyProf.Pathfinder.currentPath = path
    env.window:Update(path)
    env.advance(3)
    buyAll(LazyProf, path)
    path.inventory, path.sourceBreakdown = LazyProf.Inventory:ScanAll()
    LazyProf:RefreshShoppingList()
    env.advance(10.1)
    T.eq("counted by the merchant panel before: asked all the same", env.offers, 2)

    -- Nothing left to offer: it goes.
    LazyProf.Pathfinder.GreenOffer = function() return nil end
    LazyProf.Inventory.ScanAll = function() return {}, {} end
    LazyProf:RefreshShoppingList()
    env.advance(10.1)
    T.eq("no offer any more: gone", env.kept(), nil)
end)

T.section("crafting without a skill-up", function()
    -- An offer worked out, then `crafts` crafts, one every `seconds`.
    local count = 0
    local function begun()
        local env = live({}, blacksmithing)
        env.LazyProf.Pathfinder.currentPath = env.path
        env.LazyProf.Inventory.ScanAll = function() count = count + 1 return { [2840] = count }, {} end
        env.window:Update(env.path)
        return env
    end
    local function craft(env, crafts, seconds)
        for i = 1, crafts do
            if i > 1 then env.advance(seconds) end
            env.LazyProf:RefreshShoppingList()
        end
    end
    for _, seconds in ipairs({ 1.5, 3, 5, 9.5 }) do
        local p = seconds .. " s apart: "
        local env = begun()
        env.advance(3)
        local plans = env.plans
        craft(env, 20, seconds)
        env.advance(9.9)
        T.check(p .. "no routes are planned", env.offers == 1 and env.plans == plans, env.offers)
        env.advance(0.2)
        T.eq(p .. "10 s after the last, once", env.offers, 2)
        env.advance(60)
        T.eq(p .. "and no more", env.offers, 2)
    end

    -- A new path's own request is not held up by the crafts, and runs once.
    local env = begun()
    env.advance(0.5)
    craft(env, 2, 1)
    env.advance(0.6)
    T.eq("a new path: after its 2 s", env.offers, 1)
    env.advance(0.9)
    craft(env, 10, 3)
    T.eq("then the crafts wait", env.offers, 1)

    -- Nor is a craft-or-buy choice; the stock's request goes with it.
    env.LazyProf:ReconsiderGreenOffers()
    env.window:Refresh()
    env.advance(1)
    craft(env, 1)
    env.advance(1.1)
    T.eq("a choice: after its 2 s", env.offers, 2)
    env.advance(1.4)
    craft(env, 1)
    env.advance(9.9)
    T.eq("the wait dropped does not cut the next one short", env.offers, 2)
    env.advance(0.2)
    T.eq("which ends in its time", env.offers, 3)

    -- Hidden when its time comes: shown again, it still waits as the stock does.
    craft(env, 1)
    env.window.shown = false
    env.advance(11)
    env.window.shown = true
    env.window:Refresh()
    env.advance(9.9)
    T.eq("hidden meanwhile: the wait of the stock again", env.offers, 3)
    env.advance(0.2)
    T.eq("then worked out", env.offers, 4)

    -- The Profit tab, whose redraws ask for nothing: a wait begun before it
    -- must not end between two crafts there.
    craft(env, 1)
    env.window.tab = "profit"
    env.advance(4)
    craft(env, 5, 3)
    T.eq("on the Profit tab: not between crafts", env.offers, 4)
    env.window.tab = "path"
    env.window:Refresh()
    env.advance(10.1)
    T.eq("back on Crafts: once", env.offers, 5)
end)

T.section("craft or buy is chosen", function()
    local env = live({}, blacksmithing)
    local LazyProf, path = env.LazyProf, env.path
    LazyProf.Pathfinder.currentPath = path
    env.window:Update(path)
    env.advance(3)
    env.window.planned = replan(LazyProf, path, 1)
    env.window.planned.greenOfferAsked = true
    LazyProf:ReconsiderGreenOffers()
    T.check("the live and the planning path may ask again", not path.greenOfferAsked and not env.window.planned.greenOfferAsked)
    env.window:Refresh()
    env.advance(3)
    T.eq("worked out again", env.offers, 2)
end)

T.section("a plan from skill 1 beside it", function()
    local env = live()
    local LazyProf, Pathfinder = env.LazyProf, env.LazyProf.Pathfinder
    LazyProf:Recalculate("test")
    env.advance(3)
    local kept = env.kept()
    T.check("fixture: an offer", kept ~= nil)
    local whatIf = replan(LazyProf, env.path, 1, { planFromOne = true, actualSkill = 280 })
    T.check("fixture: a what-if", whatIf.planFromOne)
    T.check("planned: the live offer stays", env.kept() == kept)
    T.check("nothing kept for it", not Pathfinder:KeepGreenOffer(whatIf, nil) and env.kept() == kept)
    local offers = env.offers
    env.window:Update(whatIf)
    env.advance(5)
    T.check("shown: nothing is worked out", env.offers == offers and env.kept() == kept)
end)

T.section("sale values still loading", function()
    local waits = 14342   -- Mooncloth: every plan here has its value
    local env = live({ from = 280, waits = waits })
    local LazyProf = env.LazyProf
    LazyProf:Recalculate("test")
    local path = env.window.path
    T.check("fixture: waiting", LazyProf.SaleValue:LoadingCount(path.sale) > 0)
    env.advance(19)
    T.check("not while it waits", env.offers == 0 and env.kept() == nil)
    T.check("without a loop", env.redraws <= 1, env.redraws)
    env.advance(6)
    T.check("after the timeout it is worked out", env.offers == 1 and env.kept() ~= nil, env.offers)
    env.advance(120)
    T.eq("once", env.offers, 1)

    -- A redraw meanwhile asks again and waits again.
    env = live({ from = 280, waits = waits })
    LazyProf = env.LazyProf
    LazyProf:Recalculate("test")
    env.advance(5)
    env.window:Refresh()
    env.advance(5)
    T.eq("a redraw does not get it through", env.offers, 0)
    env.arrived = true
    LazyProf:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", waits, true)
    env.advance(4)
    T.check("the data comes: its new plan gets it", env.offers == 1 and env.kept() ~= nil, env.offers)

    -- Nobody else has a redraw coming: it is asked for.
    env = live({ from = 280, waits = waits })
    LazyProf = env.LazyProf
    path = replan(LazyProf, env.path, 280)
    env.advance(1)
    path.sale.loadingItems = { waits }
    LazyProf.SaleValue.waiting[waits] = 0
    env.window:Update(path)
    env.advance(30)
    T.eq("it comes to an end by itself", env.offers, 1)
end)

T.section("a reset", function()
    local env = live()
    local LazyProf = env.LazyProf
    LazyProf:Recalculate("test")
    env.advance(3)
    LazyProf.Pathfinder:SetGreen("tailoring", "yes")
    LazyProf.Pathfinder.greenOffers.alchemy = { offer = {} }
    T.check("fixture: searched routes are kept", next(LazyProf.Pathfinder.searched) ~= nil)
    LazyProf.Pathfinder.searched.alchemy, LazyProf.Pathfinder.searchedGreen.alchemy = {}, {}
    LazyProf.db.ResetDB = function(db) db.global = { characters = {} } end
    local order, plan = {}, LazyProf.Recalculate
    LazyProf.PriceManager.Reset = function() order[#order + 1] = "prices" end
    LazyProf.Recalculate = function(...) order[#order + 1] = "plan"; return plan(...) end
    LazyProf:ResetSettings()
    LazyProf.Recalculate = plan
    T.eq("forgets the prices looked up under the old settings before it plans", table.concat(order, ","), "prices,plan")
    T.eq("clears the answer", LazyProf.CharStore:Profession("tailoring").green, nil)
    T.eq("and every offer", next(LazyProf.Pathfinder.greenOffers), nil)
    T.check("and the searched routes", LazyProf.Pathfinder.searched.alchemy == nil
        and LazyProf.Pathfinder.searchedGreen.alchemy == nil)
    T.check("the plan is without greens again", not uses(LazyProf.Pathfinder.currentPath, CUFFS))
end)

T.section("the real window asks", function()
    local W = require("scripts.lib.window")
    local env = W.load("forever")
    local asked = {}
    env.addon.ScheduleGreenOffer = function(_, path) asked[#asked + 1] = path end
    local path = W.path()
    env.window:Update(path)
    T.check("when it draws a path", #asked > 0 and asked[#asked] == path, #asked)
    local before = #asked
    env.window.frame:Hide()
    env.window:Refresh()
    T.eq("not while it is hidden", #asked, before)
    env.window.frame:Show()
    T.eq("when it shows again after a missed redraw", #asked, before + 1)
    env.window:SelectTab("shopping")
    T.check("on the Shopping tab too", #asked > before + 1)
end)

T.finish()
