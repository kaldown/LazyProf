-- scripts/test_shots_plans.lua
--
-- The probe's plan data (scripts/shots/LPShots/Plans.lua): collected here from the real
-- planner on the WoW Forever recipes. What it writes down must be all a plan depends on, and
-- the player's saved plan data must come through untouched.
--
-- Run from the addon root:  lua5.1 scripts/test_shots_plans.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")
local T = require("scripts.lib.check").new()

local FILES = { "Core/Constants.lua", "Core/Utils.lua", "Core/Client/Family.lua", "Core/Client/Classic.lua",
    "Core/Config.lua", "Core/CharStore.lua", "Modules/Recipes/Availability.lua", "Modules/Pathfinder/Pins.lua",
    "Modules/Recipes/Cooldowns.lua", "Modules/Pathfinder/StrategyCore.lua", "Modules/Pathfinder/RouteSearch.lua", "Modules/Pathfinder/Strategies/Cheapest.lua",
    "Modules/Pathfinder/Strategies/Fastest.lua", "Modules/Pricing/SaleValue.lua",
    "Modules/Pathfinder/MaterialResolver.lua", "Modules/Pathfinder/Pathfinder.lua" }

local function price(itemId) return itemId % 7 ~= 0 and 100 + (itemId * 37) % 5000 or nil end

-- The planner on two professions with a stock, prices for six items in seven and a saved
-- target, pin, route and answer. only: the professions there are (default: all nine). env.loading: crafted items whose data is not there yet.
local function load(only)
    local CraftLib = harness.loadCraftLib(16001, { camelot = true })
    local addon = harness.loadLazyProf(FILES)
    local env = { addon = addon, timers = {}, loading = 0, calls = 0 }
    _G.C_Timer = { After = function(seconds, fn) env.timers[#env.timers + 1] = { seconds, fn } end }
    local now = 0
    _G.debugprofilestop = function() now = now + 5 return now end
    addon.Client = { PlayerSkill = function(_, key) return key == "cooking" and 120 or 0 end,
        GetItemInfo = function(_, id) if not (env.nameless and env.nameless[id]) then return "item" .. id, nil, 1, 1, 1, "", "", 1, "", 1, 50 end end,
        Now = function() return 1000000 end }
    addon.ProfitPrices = { ScanTime = function() return env.scan end }
    env.scan = 1000000 - 43200
    addon.PriceProviders.auctionator = { GetPrice = function(_, id) if id % 2 == 0 then return id + 1, nil, env.days or 2 end end }
    addon.db.char.learnedRecipes = { cooking = { [2538] = true } }
    addon.Professions = { registry = {},
        Get = function(self, key) return self.registry[key] end }
    for key, prof in pairs(CraftLib:GetProfessions()) do
        if not only or only[key] then addon.Professions.registry[key] = prof end
    end
    addon.PriceManager = {
        PeekPriceInfo = function(_, id) return { price = price(id), source = price(id) and "TSM" or "none", ageDays = 1 } end,
        IsRealSource = function(info) return info.price ~= nil end, IsFreshAge = function() return false end,
        MarketPrice = function(_, id) return 300 + id % 900, 0 end,
        OldPrices = function() return nil end,
        GetPrices = function(_, ids) local t = {} for _, id in ipairs(ids) do t[id] = price(id) end return t end,
    }
    local count = addon.SaleValue.LoadingCount
    addon.SaleValue.LoadingCount = function(...) return env.loading > 0 and env.loading or count(...) end
    addon.Inventory.ScanAll = function() return { [2672] = 40, [2589] = 25 }, { [2672] = { bags = 40 }, [2589] = { bags = 25 } } end
    addon.db.profile.saleValueMode = "auction"
    addon.Pathfinder.greenOffers = { cooking = { offer = {} } }
    addon.Pathfinder.planningNotice = "kept"
    local store = addon.CharStore:Get()
    store.craftChoices[2996] = "buy"
    store.professions.cooking = { target = 200, pins = { { from = 130, to = 140, recipeId = 1 } }, green = "no",
        route = { { from = 120, to = 200, recipeId = 2 }, at = 120 } }
    env.store = store
    local calculate = addon.Pathfinder.CalculateForProfession
    addon.Pathfinder.CalculateForProfession = function(...)
        env.calls = env.calls + 1
        if env.boom then error("boom") end
        return calculate(...)
    end
    env.ns = {}
    assert(loadfile("scripts/shots/LPShots/Plans.lua"))("LPShots", env.ns)
    return env
end

local TWO = { cooking = true, firstAid = true }

local function collect(env, most)
    env.run, env.status, env.alive = {}, {}, true
    env.ns.Plans.Collect(env.addon, env.run, function() return env.alive end,
        function(text) env.status[#env.status + 1] = text end, function() env.done = true end)
    for _ = 1, most or 1000 do
        local timer = table.remove(env.timers, 1)
        if not timer then break end
        timer[2]()
    end
end

local function dump(v)
    if type(v) ~= "table" then return tostring(v) end
    local keys, out = {}, {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. dump(v[k]) end
    return "{" .. table.concat(out, ",") .. "}"
end

T.section("every profession is written down", function()
    local env = load(TWO)
    local before, professions = dump(env.store), env.store.professions
    env.addon.Pathfinder.searched = { cooking = { mark = 1 } }
    env.addon.Pathfinder.searchedGreen = { cooking = { mark = 2 } }
    local plan, runs = env.addon.Pathfinder.PlanRoutes, {}
    env.addon.Pathfinder.PlanRoutes = function(self, args)
        local steps, meta, route = plan(self, args)
        runs[#runs + 1] = (args.memo and "memo " or "") .. tostring(route.searched)
            .. (args.previous and (" previous at " .. args.startSkill) or "")
        if args.previous and args.memo.ranges then
            for _, recipe in ipairs(args.recipes) do
                for _, range in ipairs(args.memo.ranges) do
                    if range.recipeId == recipe.id and range.from < args.startSkill and not recipe.learned then
                        runs[#runs + 1] = "not learned: " .. recipe.id
                    end
                end
            end
        end
        return steps, meta, route
    end
    collect(env)
    local ups = "memo carried previous at 2, memo carried previous at 75, memo carried previous at 150, memo carried previous at 225"
    T.check("it ends", env.done)
    T.eq("asked for, planned, timed anew, then found and carried on", table.concat(runs, ", "),
        -- (A profession not learned is planned with a memory: an empty one, so searched anew.)
        "new, memo new, new, new, new, memo new, " .. ups .. ", memo new, new, new, memo new, " .. ups)
    T.eq("the planner's own searched routes are left alone",
        dump(env.addon.Pathfinder.searched) .. dump(env.addon.Pathfinder.searchedGreen), "{cooking={mark=1}}{cooking={mark=2}}")
    local plans = env.run.plans
    T.eq("the stock", dump(plans.stock), "{2589=25,2672=40}")
    T.eq("and where it lies", dump(plans.places), "{2589={bags=25},2672={bags=40}}")
    T.eq("the character's own skill", plans.professions.cooking.skill .. " " .. plans.professions.firstAid.skill, "120 0")
    T.eq("how crafts are sold", plans.settings.saleValueMode, "auction")
    T.eq("craft or buy", plans.choices[2996], "buy")
    for _, key in ipairs({ "cooking", "firstAid" }) do
        local data = plans.professions[key] or {}
        T.eq(key .. ": from skill 1, known or not", data.from, 1)
        T.eq(key .. ": to the cap, not to the saved target", data.to, 300)
        T.eq(key .. ": timed three times", #(data.ms or {}), 3)
        T.eq(key .. ": skill-ups timed", dump(data.skillups), "{1={ms=5,skill=2},2={ms=5,skill=75},3={ms=5,skill=150},4={ms=5,skill=225}}")
        T.eq(key .. ": the longest", data.carried, 5)
        T.eq(key .. ": every item has data", #data.nodata, 0)
        local missing = 0
        for _, recipe in ipairs(env.addon.Professions.registry[key].recipes) do
            if not plans.recipes[recipe.id] then missing = missing + 1 end
        end
        T.eq(key .. ": every recipe", missing, 0)
    end
    local cooking = plans.professions.cooking
    T.check("a candidate's cost", type(cooking.candidates.market) == "number")
    local id, known = next(cooking.sources)
    T.eq("where a price comes from", known, "TSM - 1")
    T.eq("the price", cooking.prices[id], price(id))
    T.eq("the saved plan data is as before", dump(env.store), before)
    T.check("the same table", env.store.professions == professions)
    T.check("the offers and the notice too", env.addon.Pathfinder.greenOffers.cooking ~= nil and env.addon.Pathfinder.planningNotice == "kept")
    local lines = env.ns.Plans.Lines(env.run)
    T.eq("the report's first line", lines[1], "2 professions, 2 owned items, crafts sold: auction")
    T.eq("the scan", lines[2], "last auction scan: 0.5 days ago")
    T.eq("it is enough", table.concat(env.ns.Plans.Lacks(env.run), "; "), "")
    T.eq("Auctionator's own answer", plans.auctionator[2672], "2673 2")
    T.eq("the player's own plan", dump(plans.saved.cooking), before:match("cooking=(%b{})"))
    T.eq("known recipes", tostring(cooking.known) .. " " .. tostring(plans.professions.firstAid.known), "1 nil")
    T.check("a line a profession", #lines == 4 and lines[3]:find("^cooking: skill 1 to 300, %d+ prices %(0 old%), %d+ crafts sell, 0 items without data, kept %a+, planned anew in 5 5 5 ms, a skill%-up in ms: 5 at 2, 5 at 75, 5 at 150, 5 at 225$") ~= nil, lines[3])
end)

T.section("is a skill-up fast enough", function()
    local Plans = load(TWO).ns.Plans
    local function of(professions)
        local ok, why = Plans.SkillUp({ plans = { professions = professions } })
        return tostring(ok) .. ": " .. tostring(why)
    end
    local function ups(a, b) return { skillups = { { skill = 2, ms = a }, { skill = 75, ms = b } } } end
    T.eq("what is asked", Plans.SKILL_UP_SAYS, "a skill-up plans in under 150 ms")
    T.eq("fast", of({ cooking = ups(149, 100) }), "true: cooking at skill 2: 149 ms")
    T.eq("slow, at any skill", of({ cooking = ups(100, 150) }), "false: cooking at skill 75: 150 ms")
    T.eq("slow, in any profession", of({ cooking = ups(100, 90), mining = ups(160, 10), alchemy = ups(1, 1) }),
        "false: mining at skill 2: 160 ms")
    T.eq("one without a figure says nothing", of({ cooking = { notice = "noData" }, mining = ups(10, 9) }), "true: mining at skill 2: 10 ms")
    T.eq("not timed", of({ cooking = { skillups = {} }, mining = { notice = "noData" } }), "nil: no searched route was carried on")
    T.eq("no data at all", tostring(Plans.SkillUp({})), "nil")
    local env = load(TWO)
    env.addon.RouteSearch.Ranges = function() end
    collect(env)
    T.eq("nothing searched: no figure", env.run.plans.professions.cooking.carried, nil)
    T.check("and the line says so", env.ns.Plans.Lines(env.run)[3]:find(" ms, not carried on$") ~= nil, env.ns.Plans.Lines(env.run)[3])
end)

-- A plan made again from nothing but what was written down costs the same.
T.section("it is all a plan depends on", function()
    local env = load()
    collect(env)
    local plans = env.run.plans
    for key, data in pairs(plans.professions) do
        local addon = load().addon
        addon.Client.PlayerSkill = function(_, other) return plans.professions[other].skill end
        local recipes = addon.Utils.DeepCopy(addon.Professions.registry[key].recipes)
        for _, recipe in ipairs(recipes) do recipe.learned = plans.recipes[recipe.id] == "learned" end
        addon.RecipeAvailability.IsRecipeAvailable = function(_, recipe)
            local kind, fee = (plans.recipes[recipe.id] or "no"):match("^(.-):(.*)$")
            if not kind then return false end
            return true, { type = kind, cost = tonumber(fee), price = tonumber(fee) }
        end
        local rank = {}
        for id in pairs(data.rank) do rank[id] = data.values[id] end
        local _, _, route = addon.Pathfinder:PlanRoutes({ strategy = addon.PathfinderStrategies.cheapest, strategyName = "cheapest",
            startSkill = data.from, targetSkill = data.to, recipes = recipes, prices = data.prices, madePrices = data.made,
            oldPrices = next(data.old) and data.old or nil, racialBonus = data.bonus, pins = {}, inventory = plans.stock,
            sourceBreakdown = plans.places, sale = { values = data.values, rank = rank }, allowGreen = data.green })
        T.eq(key .. ": the same route", route.kept, data.kept)
        for _, candidate in ipairs(route.candidates) do
            T.eq(key .. " " .. candidate.key .. ": the same cost", candidate.net, data.candidates[candidate.key])
        end
    end
end)

T.section("item data on its way, errors, a stop", function()
    local env = load(TWO)
    env.loading = 3
    collect(env, 10)
    T.check("it waits for what the crafts sell for", next(env.run.plans.professions) == nil and not env.done)
    env.loading = 0
    for _ = 1, 100 do local t = table.remove(env.timers, 1) if t then t[2]() end end
    T.check("then goes on", env.done and env.run.plans.professions.firstAid ~= nil)

    env = load(TWO)
    env.loading = 3
    collect(env)
    T.check("data that never comes: it ends all the same", env.done)

    env = load(TWO)
    local crafted
    for _, recipe in ipairs(env.addon.Professions.registry.cooking.recipes) do crafted = crafted or recipe.itemId end
    env.nameless, env.scan, env.days = { [crafted] = true }, nil, 5
    env.addon.Inventory.ScanAll = function() return {}, {} end
    env.addon.db.char.learnedRecipes = {}
    collect(env)
    T.eq("what is missing is said", table.concat(env.ns.Plans.Lacks(env.run), "; "), "the last auction scan is 5 days old; "
        .. "this character owns nothing; cooking: 1 crafted items without data; cooking: its learned recipes were never read")
    env.run.plans.auctionator = {}
    T.check("no scan at all", env.ns.Plans.Lacks(env.run)[1] == "no auction scan known")
    -- What a plan cannot choose is not missed.
    for _, recipe in ipairs(env.addon.Professions.registry.cooking.recipes) do
        if recipe.itemId == crafted then recipe.learned = false end
    end
    local available = env.addon.RecipeAvailability.IsRecipeAvailable
    env.addon.RecipeAvailability.IsRecipeAvailable = function(self, recipe)
        if recipe.itemId == crafted then return false end
        return available(self, recipe)
    end
    collect(env)
    T.eq("an item without data of a recipe out of reach", #env.run.plans.professions.cooking.nodata, 0)
    T.eq("nothing gathered", env.ns.Plans.Lacks({})[1], "no plan data")

    env = load(TWO)
    env.boom = true
    local before = dump(env.store)
    collect(env)
    T.check("an error: it ends", env.done)
    T.check("and is named", (env.run.plans.professions.cooking.notice or ""):find("boom", 1, true) ~= nil)
    T.eq("the saved plan data is as before", dump(env.store), before)

    env = load(TWO)
    collect(env, 1)
    env.alive = false
    local calls = env.calls
    for _ = 1, 20 do local t = table.remove(env.timers, 1) if t then t[2]() end end
    T.check("stopped: nothing more is planned, done is not said", env.calls == calls and not env.done)
end)

T.finish()
