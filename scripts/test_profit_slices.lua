-- scripts/test_profit_slices.lua
--
-- Recipes not learned, judged in slices over the frames after the learned ones: the same
-- result as in one go, what stands in the list meanwhile, what ends a run, what follows a
-- click on one of them, the shopping order with some of them, and item data arriving
-- while it goes on. The real judgement, item
-- facts, prices, Core/Init.lua and window on the fake UI; the clock, the timers, the client
-- and the auction addon are the suite's.
--
-- Run from the addon root:  lua5.1 scripts/test_profit_slices.lua

package.path = "./?.lua;" .. package.path
local W = require("scripts.lib.window")
local T = require("scripts.lib.check").new()
date = date or os.date   -- a global of the game

local FILES = { "Modules/Profit/Report.lua", "Modules/Profit/Engine.lua", "Modules/Profit/Items.lua",
    "Modules/Profit/DisenchantData.lua", "Modules/Profit/Disenchant.lua",
    "Modules/Profit/Book.lua", "Modules/Profit/Prices.lua", "Modules/Profit/Profit.lua" }
local FRAME = 1 / 60

-- Own recipes are 1001 and up, others 2001 and up. Recipe `id` makes item 10000 + id from
-- reagents of its own choosing; item ids of reagents are 100 to 199.
local function Recipe(id, learned, reagents, extra)
    local recipe = { id = id, name = "Recipe " .. id, learned = learned, output = 10000 + id, qmin = 1, qmax = 1,
                     reagents = {} }
    for i, pair in ipairs(reagents) do recipe.reagents[i] = { itemId = pair[1], count = pair[2] } end
    for k, v in pairs(extra or {}) do recipe[k] = v end
    return recipe
end

local function Copy(v)
    if type(v) ~= "table" then return v end
    local copy = {}
    for k, x in pairs(v) do copy[k] = Copy(x) end
    return copy
end

-- The window on the Profit tab at the cap of Tailoring.
--   env.list      the profession's recipes, by id; env.put(recipe, certainty) adds one
--   env.price     [itemId] = copper at auction; env.sell [itemId] = what a vendor pays
--   env.unknown   [itemId] = true: its data is not there; env.requests counts asking for it
--   env.cost      ms one recipe takes to judge; env.judged the ids, in order
--   env.pass(seconds)   lets time go by, frame after frame, with the timers that fall due
--   env.redraws, env.scans (of the recipe list), env.resolves   counted
local function load(own, others, opts)
    opts = opts or {}
    local env = W.load("forever", FILES)
    local addon = env.addon
    env.now, env.clock, env.cost, env.timers = 100, 0, 0, {}
    _G.GetTime = function() return env.now end
    _G.debugprofilestop = function() return env.clock end
    _G.C_Timer = { After = function(delay, fn)
        env.timers[#env.timers + 1] = { at = env.now + delay, fn = fn }
    end }
    function env.frame()
        env.now = env.now + FRAME
        local due, later = {}, {}
        for _, timer in ipairs(env.timers) do
            table.insert(timer.at <= env.now + 1e-9 and due or later, timer)
        end
        env.timers = later
        for _, timer in ipairs(due) do timer.fn() end
    end
    function env.pass(seconds) for _ = 1, math.ceil(seconds / FRAME) do env.frame() end end

    env.line, env.list, env.data, env.price, env.sell, env.unknown = "tailoring", {}, {}, {}, {}, {}
    env.requests, env.scans, env.age, env.bound, env.gear = 0, 0, {}, {}, {}   -- gear: { quality, level } of armour
    local Client = addon.Client
    Client.GetLine = function() return env.line, 300, 300 end
    Client.IsMerchantOpen = function() return false end
    Client.Now = function() return 1700000000 end
    Client.BuildString = function() return "1.60.1.1" end
    Client.AuctionHouseKey = function() return "EU-PvP-Alliance" end
    local function Count() local n = 0; for _ in pairs(env.list) do n = n + 1 end; return n end
    Client.RecipeCount = function() return env.line == "tailoring" and Count() or 1 end
    Client.RecipeBook = function()
        if env.line ~= "tailoring" then
            return { key = env.line, count = 1, ms = 1, recipes = { [1] = Recipe(1, true, { { 100, 1 } }) } }
        end
        return { key = env.line, count = Count(), ms = 1, recipes = Copy(env.list) }
    end
    Client.RecipeCooldown = function() return nil end
    local rank = Client.ProfessionRank
    Client.ProfessionRank = function(self, key)
        if key == "enchanting" then return env.enchanting or 0, 300 end
        return rank(self, key)
    end
    Client.KnownRecipeIds = function()
        env.scans = env.scans + 1
        local known = {}
        if env.line ~= "tailoring" then return { [1] = true } end
        for id, recipe in pairs(env.list) do if recipe.learned then known[id] = true end end
        return known
    end
    Client.ItemFacts = function(_, id)
        if env.unknown[id] then
            env.requests = env.requests + 1
            return nil
        end
        local gear = env.gear[id] or {}
        return { sell = env.sell[id] or 0, bind = env.bound[id] and 1 or 0,
                 quality = gear.quality, level = gear.level, class = gear.quality and 4 }
    end
    Client.GetItemInfo = function(_, id)
        if env.unknown[id] then return nil end
        return "Item " .. id, nil, nil, nil, nil, nil, nil, nil, nil, "icon" .. id
    end
    addon.Professions.Get = function(_, key)
        local recipes = {}
        for id, certainty in pairs(key == "tailoring" and env.data or {}) do
            recipes[#recipes + 1] = { id = id, name = "Recipe " .. id, source = { type = "drop", certainty = certainty } }
        end
        return { name = "Tailoring", milestones = W.MILESTONES, recipes = recipes }
    end
    addon.Pathfinder.Requirement = function() return nil end
    addon.PriceProviders = { auctionator = {
        IsAvailable = function() return true end,
        GetPrice = function(_, id) if env.price[id] then return env.price[id], nil, env.age[id] or 0 end end,
    } }
    addon.TrainerMemory = { Offers = function() return false end, Fee = function() return nil end }
    addon.RecipeAvailability = { SpecializationBlocks = function() return nil end,
        FindRecipeInInventory = function() return nil end }
    addon.Inventory.InvalidateCache = function() end
    env.debugs = {}
    addon.Debug = function(_, _, msg) env.debugs[#env.debugs + 1] = msg end

    _G.LibStub = function() return { NewAddon = function(_, a) return a end } end
    _G.GetBuildInfo = function() return "1.60.1", "1", "", 16001 end
    _G.strlower = string.lower
    local debug, enabled = addon.Debug, addon.IsDebugEnabled
    assert(loadfile("Core/Init.lua"))("LazyProf", addon)
    addon.Debug, addon.IsDebugEnabled = debug, enabled
    addon.SaleValue.OnItemInfo = function() return false end

    env.judged, env.resolves = {}, 0
    local judgeOne, resolve = addon.ProfitEngine.JudgeOne, addon.ProfitUnlearned.Resolve
    addon.ProfitEngine.JudgeOne = function(id, ctx)
        env.judged[#env.judged + 1] = id
        env.clock = env.clock + env.cost
        if env.broken == id then error("broken recipe") end
        return judgeOne(id, ctx)
    end
    addon.ProfitUnlearned.Resolve = function(...)
        env.resolves = env.resolves + 1
        return resolve(...)
    end

    function env.put(recipe, certainty) env.list[recipe.id], env.data[recipe.id] = recipe, certainty end
    for i = 1, own or 0 do
        env.put(Recipe(1000 + i, true, { { 100 + i, 2 } }))
        env.price[100 + i], env.sell[11000 + i] = 500, 4000 + 10 * i
    end
    -- What one of these leaves falls with its number: 6000 - 10 i, less 2000.
    for i = 1, others or 0 do
        env.put(Recipe(2000 + i, false, { { 130 + i % 40, 4 } }), "INGAME")
        env.price[130 + i % 40], env.sell[12000 + i] = 500, 6000 - 10 * i
    end
    addon.db.profile.profit = { minLeave = 1000, mode = "vendor", sort = "profit", unlearned = true }

    function env.state(o) return addon.Profit:TabState(env.line, o) end
    -- The book is read at the first look; what is judged after it counts.
    env.state()
    env.state()
    addon.Profit:Invalidate()
    function env.forget() env.judged, env.redraws, env.scans, env.resolves, env.requests = {}, 0, 0, 0, 0 end
    function env.finish(ms) while not addon.Profit:Continue(ms or 1000) do end end

    if opts.window then
        env.window.chosenTab = "profit"
        local render = env.window.Render
        env.window.Render = function(...)
            env.redraws = env.redraws + 1
            return render(...)
        end
        env.forget()
        env.window:Update(W.path({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true,
            actualSkill = 300, currentSkill = 300 }))
        assert(env.window.tab == "profit" and env.window:ProfitShown(), "the Profit tab is not shown")
    end
    env.forget()
    return env
end

local function RowsById(result)
    local rows = {}
    for _, row in ipairs(result.rows) do rows[row.recipe.id] = row end
    return rows
end

local function Ids(result, from)
    local ids = {}
    for _, row in ipairs(result.rows) do if row.recipe.id >= (from or 0) then ids[#ids + 1] = row.recipe.id end end
    table.sort(ids)
    return table.concat(ids, ",")
end

local function Numbers(from, to)
    local ids = {}
    for id = from, to do ids[#ids + 1] = id end
    return table.concat(ids, ",")
end

-- A result with its head as text: every group in its order, every figure of every row.
local SKIP = { tree = true, choices = true, ways = true, recipes = true, rows = true, names = true, facts = true }
local function Dump(v, depth)
    if type(v) == "function" then return "f" end
    if type(v) ~= "table" then return tostring(v) end
    if type(v.reagents) == "table" then return "recipe " .. v.id .. (v.toLearn and " to learn: " .. v.toLearn.proof or "") end
    assert((depth or 0) < 16, "too deep")
    local keys, out = {}, {}
    for k in pairs(v) do if not SKIP[k] then keys[#keys + 1] = k end end
    table.sort(keys, function(a, b)
        if type(a) ~= type(b) then return type(a) < type(b) end
        return a < b
    end)
    for i, k in ipairs(keys) do out[i] = tostring(k) .. "=" .. Dump(v[k], (depth or 0) + 1) end
    return "{" .. table.concat(out, ",") .. "}"
end
local function Whole(result, head)
    local rows = {}
    for i, row in ipairs(result.rows) do rows[i] = row.recipe.id end
    return table.concat(rows, ",") .. "\n" .. Dump(result) .. "\n" .. Dump(head)
end

-- The same inputs judged in one go, as /lp diag profit does.
local function OneGo(env, o)
    local profit = env.addon.db.profile.profit
    local book, how = env.addon.ProfitBook:Capture(env.line)
    local result, head = env.addon.Profit.Judgement(env.line, book, how,
        { mode = o and o.mode or profit.mode, minLeave = o and o.minLeave or profit.minLeave })
    return Whole(result, head)
end

T.section("slices of any size give the result of one go", function()
    local env = load()
    local addon, Profit = env.addon, env.addon.Profit
    local order = { picks = {} }
    addon.ProfitOrder.Get = function() return order end
    math.randomseed(20261224)
    local R = math.random
    local wrong, first, slices, clicked, stood, own, waiting = 0, nil, 0, 0, 0, 0, 0
    local judged, materials = {}, 0
    for world = 1, 2000 do
        -- Now and then another book; else the same recipes in a changed world, so rows of
        -- the run before stand while this one goes on.
        if world == 1 or R(3) == 1 then
            env.list, env.data = {}, {}
            for i = 1, R(4, 12) do
                local learned = i == 1 or R(3) == 1
                local reagents = {}
                for r = 1, R(1, 3) do
                    -- a crafted item now and then
                    reagents[r] = { R(4) == 1 and 12000 + R(12) or 100 + R(8), R(1, 5) }
                end
                env.put(Recipe(2000 + i, learned, reagents, { qmin = R(4) == 1 and 2 or 1, qmax = 2,
                    odd = R(15) == 1 and "not an item" or nil, cooldown = R(12) == 1 or nil }),
                    R(6) > 1 and "INGAME" or nil)
            end
            addon.db.global.profitBooks = {}
            env.state()   -- (reads the book)
        end
        env.price, env.age, env.unknown, env.bound = {}, {}, {}, {}
        for id = 100, 108 do
            env.price[id] = R(6) > 1 and R(20, 900) or nil
            env.age[id] = R(8) == 1 and 5 or 0
            env.unknown[id] = R(25) == 1 or nil
            env.bound[id] = R(20) == 1 or nil
        end
        for id = 12001, 12012 do
            env.price[id] = R(3) == 1 and R(100, 5000) or nil
            env.sell[id] = R(8) > 1 and R(0, 4000) or 0
            env.unknown[id] = R(25) == 1 or nil
            env.gear[id] = R(5) > 1 and { quality = 3, level = R(2) == 1 and 45 or 48 } or { quality = 1, level = 1 }
        end
        for id = 11177, 11178 do
            env.price[id] = R(5) > 1 and R(100, 5000) or nil
        end
        addon.db.global.profitItems = nil
        addon.db.global.profitYourPrices = {}
        if R(4) == 1 then addon.ProfitPrices:SetYours(11176 + R(2), R(100, 5000)) end
        for _ = 1, R(0, 2) do addon.ProfitPrices:SetYours(100 + R(8), R(20, 900)) end
        order = { picks = {} }
        for _ = 1, R(0, 2) do
            order.picks[#order.picks + 1] = { id = 2000 + R(12), n = 1, plan = { nodes = {
                { item = 1, make = { id = 2000 + R(12), parts = {} } } } } }
        end
        env.stock = { [100 + R(8)] = R(1, 40) }
        local profit = addon.db.profile.profit
        profit.minLeave = R(0, 5) * 400
        profit.mode = R(12) == 1 and ({ "vendor", "auction", "disenchant" })[R(3)] or profit.mode
        env.enchanting = R(2) == 1 and 100 or 0
        Profit:Invalidate()

        local sel = R(2) == 1 and 2000 + R(12) or nil
        local state = env.state({ sel = sel })
        assert(state.kind == "ok", state.message or state.kind)
        if state.grey == "old" then stood = stood + 1 end
        env.cost = R(1, 4)
        local done = not state.pending
        while not done do
            done = Profit:Continue(R(0, 12))
            slices = slices + 1
            if not done and R(6) == 1 then
                clicked = clicked + 1
                env.state({ sel = 2000 + R(12) })
                done = not state.pending
            end
        end
        env.cost = 0
        if state.head.yoursCount > 0 then own = own + 1 end
        if state.head.loading > 0 then waiting = waiting + 1 end
        -- Besides what is loading in one go it may wait for an item only a row of before asked for.
        local waits, waitsRight = Dump(state.waits), true
        for id in pairs(state.waits) do waitsRight = waitsRight and env.unknown[id] == true end
        local sliced = Whole(state.result, state.head)
        local again = env.state({ sel = sel }) == state
        local want = OneGo(env)
        local loading = {}
        for _, id in ipairs(addon.ProfitItems:LoadingIds()) do
            loading[id] = true
            waitsRight = waitsRight and state.waits[id] == true
        end
        local mode = state.head.mode
        judged[mode] = (judged[mode] or 0) + 1
        if mode == "disenchant" and (state.head.yoursCount > 0) then materials = materials + 1 end
        if sliced ~= want or not waitsRight or state.pending or state.grey ~= "now" or not again then
            wrong = wrong + 1
            first = first or ("world " .. world .. "\n" .. sliced .. "\n" .. waits .. "\n" .. want .. "\n" .. Dump(loading))
        end
    end
    T.check("2000 random worlds", wrong == 0, wrong .. " differ; the first: " .. tostring(first))
    T.check("fixture: slices, clicks, old rows, own prices, items loading", slices > 3000 and clicked > 200
        and stood > 300 and own > 200 and waiting > 200,
        table.concat({ slices, clicked, stood, own, waiting }, " "))
    T.check("fixture: every way of selling, own prices in the last", judged.vendor > 200 and judged.auction > 200
        and judged.disenchant > 200 and materials > 50, Dump(judged) .. " " .. materials)
end)

T.section("his own price of a material, while the rows of before stand", function()
    local env = load(2, 6)
    local Prices, Profit = env.addon.ProfitPrices, env.addon.Profit
    env.addon.db.global.profitItems, env.addon.db.global.profitYourPrices = nil, {}
    for i = 1, 6 do env.gear[12000 + i] = { quality = 3, level = 45 } end
    Prices:SetYours(11177, 6000)
    local function Yours(mode)
        local state = env.state({ mode = mode })
        local pending, old = state.pending, state.grey
        local during = table.concat(state.head.yours, ",")
        env.finish()
        return pending, old, during, table.concat(env.state({ mode = mode }).head.yours, ",")
    end
    local _, _, _, after = Yours("disenchant")
    T.eq("named when all are judged", after, "11177")
    -- a vendor sells it as well: that is a price of a reagent, not of what comes out
    env.addon.CharStore:Get().vendorPrices = { [11177] = 50 }
    Profit:Invalidate()
    local pending, old, during
    pending, old, during, after = Yours("disenchant")
    T.check("fixture: old rows stand", pending and old == "old", tostring(pending) .. " " .. tostring(old))
    T.eq("named while they stand", during, "11177")
    T.eq("and after", after, "11177")
    pending, old, during, after = Yours("vendor")
    T.check("sold to a vendor: never", during == "" and after == "", during .. "/" .. after)
end)

T.section("a row put where another Min profit has it", function()
    local env = load()
    local E, P = env.addon.ProfitEngine, env.addon.ProfitPlan
    math.randomseed(7)
    local R = math.random
    local wrong, groups = nil, {}
    for _ = 1, 4000 do
        local recipe = Recipe(1, true, { { 101, R(1, 4) }, { 102, R(1, 4) }, { 103, 1 } })
        local maker = Recipe(2, true, { { 104, R(1, 3) } }, { output = 102, qmin = R(1, 3) })
        local prices = {}
        for id = 101, 104 do
            local kind = R(3) == 1 and "fixed" or R(12) == 1 and "none" or "market"
            prices[id] = { kind = kind, price = kind ~= "none" and R(5, 600) or nil, ageDays = 0 }
        end
        local sell = R(0, 4000)
        local function Judged(minLeave)
            return E.JudgeOne(1, { mode = "vendor", minLeave = minLeave, cutPercent = 5, staleDays = 3,
                recipes = { recipe, maker }, stock = {}, price = function(id) return prices[id] end,
                market = function() end, bound = function() return false end,
                facts = function(id) return { sell = id == 10001 and sell or 0 } end })
        end
        local before, minLeave = Judged(R(0, 8) * 250), R(0, 8) * 250
        local was = Dump(before)
        local moved, want = E.Regroup(before, minLeave), Judged(minLeave)
        groups[want.group] = (groups[want.group] or 0) + 1
        for _, field in ipairs({ "group", "room", "Z_b", "leaves", "C" }) do
            if moved[field] ~= want[field] then wrong = field .. ": " .. tostring(moved[field]) .. ", want " .. tostring(want[field]) end
        end
        if Dump(P.Build(moved, {}) or {}) ~= Dump(P.Build(want, {}) or {}) then wrong = "another plan" end
        if moved == before or Dump(before) ~= was then wrong = "the row itself was changed" end
        -- (Hundreds of them at every new price: copied only when they stand elsewhere.)
        if before.Z_b == want.Z_b and next(moved) ~= nil then wrong = "copied for nothing" end
    end
    T.eq("group, room, figures and plan as judged", wrong, nil)
    T.check("fixture: every group", groups.earns and groups.falls and groups.never and groups.unjudged)
end)

T.section("the first answer: his own, the order's and the chosen one", function()
    local env = load(3, 30)
    local Profit = env.addon.Profit
    env.addon.ProfitOrder.Get = function()
        return { picks = { { id = 2007, plan = { nodes = { { item = 1, make = { id = 2009, parts = {} } } } } } } }
    end
    Profit:Invalidate()
    env.forget()
    local state = env.state({ sel = 2012 })
    T.eq("judged at once", Ids(state.result), "1001,1002,1003,2007,2009,2012")
    T.eq("nothing else", #env.judged, 6)
    T.eq("more is to come", state.pending, true)
    T.eq("no rows of recipes not learned otherwise", state.grey, "none")
    T.eq("the head counts his own", state.head.book.learned, 3)
    T.check("a second look starts nothing", env.state({ sel = 2012 }) == state and #env.judged == 6)
    T.check("nor does one that names no recipe", env.state() == state and #env.judged == 6)
    env.state({ sel = 2020 })
    T.eq("another one chosen: that one alone is judged", table.concat(env.judged, ",", 7), "2020")
    T.eq("and stands there", Ids(state.result), "1001,1002,1003,2007,2009,2012,2020")
    env.finish()
    T.eq("in the end all, each judged once", #env.judged .. " " .. Ids(state.result),
        "33 1001,1002,1003," .. Numbers(2001, 2030))
    T.check("in the same state", env.state() == state and not state.pending and state.grey == "now")
    env.state({ sel = 2003 })
    T.eq("a look at any of them after it judges nothing", #env.judged, 33)
    T.eq("an id nobody has is no matter", env.state({ sel = 77 }) == state and #env.judged, 33)
end)

T.section("a slice ends with its time", function()
    local env = load(2, 30)
    local Profit = env.addon.Profit
    env.state()
    env.cost, env.judged = 3, {}
    T.eq("not done", Profit:Continue(8), false)
    T.eq("3 + 3 + 3 ms: the third began before the 8 were over", #env.judged, 3)
    Profit:Continue(8)
    T.eq("goes on where it was", table.concat(env.judged, ","), Numbers(2001, 2006))
    Profit:Continue(0)
    T.eq("no time at all: one", #env.judged, 7)
    _G.debugprofilestop = nil
    Profit:Continue(8)
    T.eq("no clock: one", #env.judged, 8)
    -- another addon starts the client's clock again
    _G.debugprofilestop = function() env.clock = env.clock - 50 return env.clock end
    Profit:Continue(8)
    T.eq("a clock that runs backwards: one", #env.judged, 9)
    _G.debugprofilestop = function() return env.clock end
    env.cost = 0
    T.eq("all the rest", Profit:Continue(8), true)
    T.eq("each once", #env.judged, 30)
    T.eq("done stays done", tostring(Profit:Continue(8)) .. " " .. #env.judged, "true 30")

    env.addon.Profit:Invalidate()
    env.cost, env.debugs = 3, {}
    env.state()
    T.eq("said at once", env.debugs[#env.debugs], "profit tab: judged 2 recipes in 6 ms")
    local group = env.addon.ProfitEngine.Group
    env.addon.ProfitEngine.Group = function(...)   -- (4 ms from here on)
        env.clock = env.clock + 4
        return group(...)
    end
    env.finish(8)
    T.eq("and when all are done", env.debugs[#env.debugs],
        "profit tab: judged 2 recipes in 6 ms, 30 more in 10 slices, longest 9 ms, put together in 4 ms")
    env.addon.ProfitEngine.Group = group
end)

T.section("a click that judges the last one says so too", function()
    local env = load(2, 7)
    env.cost = 3
    local state = env.state()
    env.addon.Profit:Continue(8)
    env.addon.Profit:Continue(8)
    T.eq("fixture: one is left", #env.judged .. " " .. tostring(state.pending), "8 true")
    env.debugs = {}
    env.state({ sel = 2007 })
    T.check("all are judged", not state.pending)
    T.eq("one line", table.concat(env.debugs, " / "),
        "profit tab: judged 2 recipes in 6 ms, 7 more in 2 slices, longest 9 ms, put together in 0 ms")
    T.eq("nothing goes on", tostring(env.addon.Profit:Continue(8)) .. " " .. #env.judged .. " " .. #env.debugs, "true 9 1")
end)

T.section("what ends a run", function()
    for _, case in ipairs({
        { "something changed", function(env) env.addon.Profit:Invalidate() end },
        { "the button switched off", function(env) env.addon.db.profile.profit.unlearned = false end },
        { "another profession", function(env) env.line = "alchemy"; env.state(); env.judged = {}; env.state() end },
        { "a profession without a book", function(env) env.addon.Profit:TabState("cooking") end, "noBook" },
        { "a profession with an old book", function(env)
            env.addon.db.global.profitBooks.cooking = { version = 0, build = "1", recipes = {} }
            env.addon.Profit:TabState("cooking")
        end, "oldBook" },
        { "a notice", function(env)
            env.addon.Pathfinder.Requirement = function() return "noAddon" end
            env.state()
            env.addon.Pathfinder.Requirement = function() return nil end
        end },
        { "an item it waited for", function(env) env.addon.Profit:ItemArrived(131, true) end },
    }) do
        local env = load(2, 30)
        env.unknown[131] = true
        env.addon.Profit:Invalidate()
        env.state()
        env.cost = 3
        env.addon.Profit:Continue(8)
        env.unknown[131], env.price[132] = nil, 900
        case[2](env)
        env.judged = {}
        local done, finished = env.addon.Profit:Continue(8)
        T.check(case[1] .. ": done, and nothing to draw", done == true and not finished)
        T.eq(case[1] .. ": nothing judged", #env.judged, 0)
        if case[3] then
            T.eq(case[1] .. ": fixture", env.addon.Profit:TabState("cooking").kind, case[3])
        end
        env.line, env.cost = "tailoring", 0
        env.addon.Profit:Invalidate()
        local state = env.state()
        if state.pending then env.finish() end
        T.check(case[1] .. ": the next result is of now", Whole(state.result, state.head) == OneGo(env))
        T.check(case[1] .. ": no row of before in it", (function()
            for _, row in ipairs(state.result.rows) do if row.old then return false end end
            return true
        end)())
    end
end)

T.section("back after a profession without a book: the run starts anew", function()
    local env = load(2, 30)
    env.state()
    env.addon.Profit:Continue(0)
    env.addon.Profit:TabState("cooking")
    local state = env.state()
    T.check("fixture: still to be judged", state.pending)
    env.finish()
    T.check("all of them, once it is done", not state.pending and Whole(state.result, state.head) == OneGo(env))
end)

T.section("switched off", function()
    local env = load(2, 30)
    env.state()
    env.finish()
    env.addon.db.profile.profit.unlearned = false
    env.judged = {}
    local state = env.state()
    T.eq("his own alone, at once", Ids(state.result) .. " " .. #env.judged, "1001,1002 2")
    T.check("nothing to come", not state.pending and state.grey == "none")
    T.eq("nothing goes on", tostring(env.addon.Profit:Continue(8)) .. " " .. #env.judged, "true 2")
    env.addon.db.profile.profit.unlearned = true
    state = env.state()
    T.eq("on again: the rows of before are gone", state.grey .. " " .. Ids(state.result), "none 1001,1002")
end)

T.section("rows of the result before stand until the new ones are there", function()
    local env = load(2, 30)
    local addon, Profit = env.addon, env.addon.Profit
    local settings = addon.db.profile.profit
    env.state()
    env.finish()
    env.price[133], env.price[101] = 900, 600   -- 2003 and 1001 cost more
    Profit:Invalidate()
    local state = env.state()
    local rows = RowsById(state.result)
    T.eq("all of them", state.grey .. " " .. tostring(state.pending) .. " " .. Ids(state.result),
        "old true 1001,1002," .. Numbers(2001, 2030))
    T.eq("with the figures they had", rows[2003].leaves .. " " .. tostring(rows[2003].old), "3970 true")
    T.eq("his own are of now", rows[1001].leaves .. " " .. tostring(rows[1001].old), "2810 nil")
    T.check("the recipe is the one of now", rows[2003].recipe == state.result.recipes[2003])
    env.cost = 3
    Profit:Continue(8)
    T.check("a slice changes nothing of what stands", state.result.rows[1] ~= nil and RowsById(state.result)[2003] == rows[2003])

    -- Half done, then Min profit: what leaves enough stands, the figures are the same.
    settings.minLeave = 3850
    state = env.state()
    local earns = {}
    for _, row in ipairs(state.result.groups.earns) do earns[#earns + 1] = row.recipe.id end
    T.eq("put where the new amount has them", table.concat(earns, ","), Numbers(2001, 2015))
    T.eq("counted as they stand", state.head.minLeave .. " " .. state.grey, "3850 old")
    settings.minLeave = 1000
    state = env.state()
    T.eq("and back", #state.result.groups.earns, 32)

    -- A click on one of them.
    env.judged = {}
    env.state({ sel = 2003 })
    rows = RowsById(state.result)
    T.eq("the chosen one is of now, alone", rows[2003].leaves .. " " .. tostring(rows[2003].old) .. " "
        .. table.concat(env.judged, ",") .. " " .. state.grey, "2370 nil 2003 old")
    T.eq("once in the list", #state.result.rows, 32)
    env.cost = 0
    env.finish()
    T.eq("all of now", state.grey .. " " .. RowsById(state.result)[2004].leaves, "now 3960")

    -- Learned meanwhile, gone from the list, no longer proven.
    env.list[2005].learned = true
    env.data[2006] = nil
    state = env.state()
    rows = RowsById(state.result)
    T.check("one learned meanwhile is his own now", rows[2005] and not rows[2005].old and not rows[2005].recipe.toLearn)
    T.eq("one that no longer takes part is gone", rows[2006], nil)
    env.data[2006] = "INGAME"
    env.finish()

    settings.mode = "auction"
    state = env.state()
    T.eq("sold the other way: none stands", state.grey .. " " .. Ids(state.result, 2000), "none 2005")
    env.finish()
    env.line = "alchemy"
    env.state()
    env.line = "tailoring"
    state = env.state()
    T.eq("back from another profession: none stands", state.grey, "none")
end)

T.section("the lines about prices of his own and items loading do not come and go", function()
    local env = load(2, 30)
    local Profit = env.addon.Profit
    env.addon.ProfitPrices:SetYours(131, 450)
    env.unknown[132] = true
    local function Said(state)
        return state.head.yoursCount .. " " .. table.concat(state.head.yours, ",") .. " " .. state.head.loading
    end
    local state = env.state()
    T.eq("at first those of his own recipes", Said(state), "0  0")
    env.finish()
    T.eq("then all", Said(state), "1 131 1")
    Profit:Invalidate()
    state = env.state()
    T.eq("while the old rows stand, still", state.grey .. " " .. Said(state), "old 1 131 1")
    env.finish()
    env.unknown[132] = nil
    env.addon.ProfitPrices:SetYours(131, nil)
    state = env.state()
    T.eq("one cleared and one arrived: gone at once", state.grey .. " " .. Said(state), "old 0  0")
end)

T.section("a recipe not learned goes into the order", function()
    local env = load(2, 30)
    local order = { picks = {} }
    env.addon.ProfitOrder.Get = function() return order end
    env.addon.Profit:Invalidate()
    local state = env.state()
    env.finish()
    env.judged = {}
    order = { picks = { { id = 2004, plan = { nodes = {} } } } }
    T.check("nothing is judged for it", env.state() == state and #env.judged == 0)
    order = { picks = {} }
    T.check("nor when it goes", env.state() == state and #env.judged == 0)
    env.addon.Profit:Invalidate()
    state = env.state()
    env.judged = {}
    order = { picks = { { id = 2004, plan = { nodes = {} } } } }
    env.state()
    T.eq("one still to be judged is, alone", table.concat(env.judged, ",") .. " "
        .. tostring(RowsById(state.result)[2004].old), "2004 nil")
    env.finish()
    -- One that nothing proves takes part for the order alone: that changes who makes what.
    env.data[2008] = nil
    env.addon.Profit:Invalidate()
    state = env.state()
    env.finish()
    order = { picks = { { id = 2008, plan = { nodes = {} } } } }
    local other = env.state()
    T.check("one not proven: judged anew", other ~= state and RowsById(other.result)[2008].orderOnly == true)
    T.eq("and the others stand meanwhile", other.grey, "old")
end)

T.section("no more is asked of the client than with the button off", function()
    local env = load(3, 60)
    env.state()
    env.finish()
    local function Asked(on)
        env.addon.db.profile.profit.unlearned = on
        env.state()
        env.addon.Profit:Invalidate()
        env.forget()
        env.state()
        return env.scans
    end
    local off, on = Asked(false), Asked(true)
    T.eq("the recipe list is read as often", on, off)
    T.eq("the rule goes over the recipes once", env.resolves, 1)
    env.forget()
    env.finish(0)
    T.eq("and not again in the slices", env.resolves .. " " .. env.scans, "0 0")
    env.addon.db.profile.profit.unlearned = false
    env.forget()
    env.addon.Profit.SavedRecipes("tailoring")
    off = env.scans
    env.addon.db.profile.profit.unlearned = true
    env.forget()
    env.addon.Profit.SavedRecipes("tailoring")
    T.eq("the same for the saved recipes", env.scans, off)
end)

T.section("an error in a slice is said, once", function()
    local env = load(2, 30, { window = true })
    env.pass(1)
    env.broken = 2010
    env.addon:ProfitInputChanged("test")
    env.pass(1)
    local state = env.window.profitState
    T.check("as an error of the whole judgement is", state.kind == "error" and state.message:find("broken recipe", 1, true),
        state.message or state.kind)
    env.forget()
    env.pass(3)
    T.eq("nothing goes on by itself", env.redraws .. " " .. #env.judged, "0 0")
    env.broken = nil
    env.addon:ProfitInputChanged("test")
    env.pass(1)
    T.eq("the next input judges again", env.window.profitState.grey, "now")
end)

-- The tab ------------------------------------------------------------------------------

local function Entry(env, id)
    for i, row in ipairs(env.window.list.rows) do if row.desc.recipeId == id then return row, i end end
end
local function Entries(env, from)
    local n = 0
    for _, row in ipairs(env.window.list.rows) do
        if row.desc.recipeId and row.desc.recipeId >= (from or 0) then n = n + 1 end
    end
    return n
end
local function Click(env, id) env.ui.fire(assert(Entry(env, id), "no row of " .. id), "OnClick", "LeftButton") end

T.section("the tab: his own at once, the others with one redraw", function()
    local env = load(3, 40, { window = true })
    T.eq("his own", Entries(env) .. " " .. Entries(env, 2000), "3 0")
    T.check("the first of them is chosen", env.window.profitPanel.data.id == 1003)
    env.cost = 3
    env.pass(5 * FRAME)
    T.eq("five frames, three a frame", #env.judged, 15)
    T.eq("nothing drawn meanwhile", env.redraws, 0)
    env.pass(1)
    T.eq("all, in one redraw", Entries(env, 2000) .. " " .. env.redraws .. " " .. #env.judged, "40 1 40")
    T.eq("the chosen one stays", env.window.profitPanel.data.id, 1003)
    env.window:Refresh()
    env.pass(1)
    T.eq("a redraw with nothing new judges nothing", env.redraws .. " " .. #env.judged, "2 40")

    env.forget()
    env.price[133] = 700
    env.addon:ProfitInputChanged("test")
    env.pass(0.32)
    T.eq("new prices: drawn with the rows of before", env.redraws .. " " .. Entries(env, 2000), "1 40")
    env.pass(1)
    T.eq("and once more when all are of now", env.redraws .. " " .. Entries(env, 2000) .. " " .. #env.judged, "2 40 43")
end)

T.section("the tab: hidden, in combat, left for another, while Min profit is typed", function()
    local function Half()
        local env = load(3, 40, { window = true })
        env.cost = 3
        env.pass(4 * FRAME)
        assert(#env.judged == 12)
        return env
    end
    local env = Half()
    local state = env.window.profitState
    env.addon.ProfitOrder:Add("tailoring", { id = 1001, name = "Recipe 1001", n = 1, mode = "vendor",
        plan = env.addon.ProfitPlan.Build(RowsById(state.result)[1001], state.stock) })
    env.ui.fire(env.window.tabs.buttons[2], "OnClick")
    T.check("fixture: the shopping order is shown", env.window.tab == "shopping" and env.window.orderShown
        and env.window:ProfitShown())
    env.pass(1)
    T.eq("another tab, which reads the same state: nothing goes on", #env.judged, 12)
    env.ui.fire(env.window.tabs.buttons[3], "OnClick")
    T.eq("fixture: back on Profit", env.window.tab, "profit")
    env.pass(1)
    T.eq("back on it: the rest, none twice", #env.judged .. " " .. Entries(env, 2000), "40 40")

    env = Half()
    env.window.frame:Hide()
    env.pass(1)
    T.eq("the window closed: nothing goes on", #env.judged, 12)
    env.window.frame:Show()
    env.pass(1)
    T.eq("shown again: the rest", #env.judged .. " " .. Entries(env, 2000), "40 40")

    env = Half()
    env.ui.combat = true
    env.pass(1)
    T.eq("in combat: nothing goes on", #env.judged, 12)
    env.ui.combat = false
    env.window:Refresh()
    env.pass(1)
    T.eq("after it, with the next redraw: the rest", #env.judged .. " " .. Entries(env, 2000), "40 40")

    env = Half()
    env.addon.ProfitTab:OnMinLeave(env.window, 1200)
    env.pass(0.2)
    env.addon.ProfitTab:OnMinLeave(env.window, 1250)
    env.pass(0.2)
    T.eq("typing: neither judged nor drawn", #env.judged .. " " .. env.redraws, "12 0")
    env.pass(2)
    T.eq("at rest: all with the amount typed", env.window.profitState.head.minLeave .. " " .. env.window.profitState.grey
        .. " " .. env.redraws, "1250 now 1")   -- (what rests is drawn as a click is, not counted here)
end)

T.section("the tab: a click on a row of before", function()
    local env = load(3, 40, { window = true })
    env.pass(1)
    env.price[133], env.price[135] = 900, 1300   -- 2003 leaves 2370 now, 2005 750: under Min profit
    env.cost = 100
    env.addon:ProfitInputChanged("test")
    env.pass(0.32)
    T.eq("fixture: the rows of before", env.window.profitState.grey, "old")
    local other = Entry(env, 2004).desc.cells[1].text
    Click(env, 2003)
    local data = env.window.profitPanel.data
    T.eq("chosen, with what it costs now", data.id .. " " .. data.sum.cost, "2003 3600")
    T.eq("its row too", Entry(env, 2003).desc.cells[1].text .. " " .. tostring(Entry(env, 2003).desc.selected), "36s true")
    T.eq("the others as they were", Entry(env, 2004).desc.cells[1].text, other)
    env.ui.fire(env.window.profitPanel.button, "OnClick")
    local pick = env.addon.ProfitOrder:Find("tailoring", 2003)
    -- 5970 a craft, 1000 stay, four of the item: 4970 / 4
    T.eq("added with the max price of now", pick and pick.plan.nodes[1].max, 1242)
    T.eq("still chosen", env.window.profitPanel.data.id, 2003)

    Click(env, 2005)
    data = env.window.profitPanel.data
    T.eq("one that leaves too little now stays chosen", data.id .. " " .. data.sum.cost, "2005 5200")
    T.eq("and cannot be added", data.button.enabled, false)
    env.pass(6)
    T.eq("until all are of now: then it gives way", env.window.profitState.grey .. " "
        .. tostring((Entry(env, 2005))) .. " " .. tostring(env.window.profitPanel.data.id ~= 2005), "now nil true")
end)

T.section("the tab: no recipe is chosen by an old figure", function()
    local env = load(1, 40, { window = true })
    env.pass(1)
    env.addon.ProfitTab:OnRow(env.window, 1001)
    -- His own falls under Min profit, and so does the first of the others.
    env.price[101], env.price[131] = 1900, 1400
    env.cost = 100
    env.addon:ProfitInputChanged("test")
    env.pass(0.32)
    T.eq("fixture: the rows of before", env.window.profitState.grey, "old")
    local data = env.window.profitPanel.data
    local chosen = RowsById(env.window.profitState.result)[data.id]
    T.eq("the one that took its place is of now", data.id .. " " .. tostring(chosen.old) .. " " .. data.sum.cost,
        "2001 nil 5600")
end)

-- Top of the panel under the body's, as it is anchored.
local function PanelTop(env) return -env.window.profitPanel.points[1][5] end

T.section("the tab: the list held still while the slices run", function()
    local env = load(3, 40, { window = true })
    local window, list = env.window, env.window.list
    local place = window.profitPlace
    T.check("fixture: slices to come, few rows", window.profitState.pending and #list.rows < 6)
    T.eq("the first opening: the most it may have", place.height .. " " .. list.frame.height, place.cap .. " " .. place.cap)
    local top = PanelTop(env)
    env.pass(1)
    T.eq("all there: a long list, nothing moved", list.frame.height .. " " .. PanelTop(env), place.cap .. " " .. top)

    -- New prices: the rows of before, a click on one of them, then all of now.
    local Tab = env.addon.ProfitTab
    Tab:OnRow(window, 2020)
    Tab:OnCount(window, 7)
    window.profitHead.minBox.silver:SetFocus()
    window.profitHead.minBox.silver:SetText("4")
    env.price[133] = 700
    env.cost = 3
    env.addon:ProfitInputChanged("test")
    env.pass(0.32)
    T.eq("fixture: the rows of before", window.profitState.grey, "old")
    list.frame:SetVerticalScroll(110)
    env.forget()
    env.pass(1)
    T.eq("one redraw", env.redraws .. " " .. window.profitState.grey, "1 now")
    T.eq("the same recipe, seven of it", window.profitPanel.data.id .. " " .. window.profitPanel.stepper:Get(), "2020 7")
    T.eq("scrolled as far", list.frame:GetVerticalScroll(), 110)
    T.eq("what is being typed stays", window.profitHead.minBox.silver:GetText(), "4")
    T.eq("the panel where it was", PanelTop(env), top)

    -- A search, and a way chosen, over the same.
    Tab:OnFind(window, "recipe 202")
    window.profitUi.ways[2020] = { [150] = "buy" }
    env.addon:ProfitInputChanged("test")
    env.pass(0.32)
    T.check("fixture: slices again", window.profitState.pending)
    local height = list.frame.height
    env.pass(1)
    T.eq("the search stays, and finds", window.profitHead.find:GetText() .. " " .. Entries(env), "recipe 202 10")
    T.eq("the way", window.profitUi.ways[2020][150], "buy")
    T.eq("the height it had", list.frame.height, height)
end)

T.section("the tab: a short list grows only when all are there", function()
    local env = load(1, 3, { window = true })
    local window, list = env.window, env.window.list
    env.pass(1)
    T.eq("fixture: four recipes", Entries(env), 4)
    T.eq("as tall as its rows", list.frame.height, list.content.height)
    env.ui.fire(window.profitHead.unlearned, "OnClick", "LeftButton")
    T.eq("off: his own at once, no slices", Entries(env) .. " " .. tostring(window.profitState.pending), "1 false")
    local small, top = list.frame.height, PanelTop(env)
    T.eq("as tall as that", small, list.content.height)
    env.ui.fire(window.profitHead.unlearned, "OnClick", "LeftButton")
    T.check("on: slices to come", window.profitState.pending)
    T.eq("the height it had", list.frame.height .. " " .. PanelTop(env), small .. " " .. top)
    env.pass(1)
    T.eq("then all, and room for them", Entries(env) .. " " .. list.frame.height, "4 " .. list.content.height)
end)

T.section("the tab: no row to draw while the slices run", function()
    local env = load(1, 3, { window = true })
    local window, list = env.window, env.window.list
    env.pass(1)
    Click(env, 1001)
    env.ui.fire(window.profitPanel.button, "OnClick")   -- (in the order: shown whatever it leaves)
    env.addon.ProfitTab:OnMinLeave(window, 50000)
    env.pass(2)
    T.eq("fixture: a line alone", #list.rows .. " " .. tostring(list.rows[1].desc.note), "1 none")
    local height, top = list.frame.height, PanelTop(env)
    env.cost = 100
    env.price[133] = 700
    env.addon:ProfitInputChanged("test")
    env.pass(0.32)
    T.eq("fixture: nothing to draw", #list.rows .. " " .. window.profitState.grey, "0 old")
    T.eq("the height it had, the panel in its place", list.frame.height .. " " .. PanelTop(env), height .. " " .. top)
    env.pass(2)
    T.eq("the line again, nothing moved", #list.rows .. " " .. list.frame.height .. " " .. PanelTop(env),
        "1 " .. height .. " " .. top)
end)

T.section("the tab: switched off while the slices run", function()
    local env = load(3, 40, { window = true })
    local window = env.window
    env.cost = 3
    Click(env, 1001)
    env.pass(4 * FRAME)
    env.ui.fire(window.profitHead.unlearned, "OnClick", "LeftButton")
    env.forget()
    env.pass(1)
    T.eq("nothing more is judged or drawn", #env.judged .. " " .. env.redraws, "0 0")
    T.eq("his own only, the chosen one stays", Entries(env) .. " " .. window.profitPanel.data.id, "3 1001")

    -- One in the order is judged for the order, but shown on the Shopping tab alone.
    env.ui.fire(window.profitHead.unlearned, "OnClick", "LeftButton")
    env.pass(2)
    Click(env, 2003)
    env.ui.fire(window.profitPanel.button, "OnClick")
    T.check("fixture: in the order, chosen", env.addon.ProfitOrder:Find("tailoring", 2003)
        and window.profitPanel.data.id == 2003)
    env.ui.fire(window.profitHead.unlearned, "OnClick", "LeftButton")
    T.check("fixture: it still has figures", RowsById(window.profitState.result)[2003])
    T.eq("off: it gives way to the first", window.profitPanel.data.id .. " " .. Entries(env, 2000), "1003 0")
end)

T.section("the tab: a chosen recipe is learned", function()
    local env = load(3, 40, { window = true })
    local window = env.window
    env.pass(1)
    Click(env, 2003)
    env.addon.ProfitTab:OnCount(window, 9)
    T.check("fixture: how to get it", window.profitPanel.learn.frame.shown)
    env.list[2003].learned = true
    env.addon:ProfitInputChanged("test")
    env.pass(2)
    T.eq("still chosen, nine", window.profitPanel.data.id .. " " .. window.profitPanel.stepper:Get(), "2003 9")
    T.check("nothing says how to get it", not window.profitPanel.learn.frame.shown and window.profitPanel.data.nameColor == nil)
end)

-- The shopping order with a recipe not learned (2101) and one of his own (1050), both made
-- with what a maker he has not learned (2100) gives; seven of the first.
local MAKER, GREY, OWN = 2100, 2101, 1050
-- nameless: an item whose data is not there yet.
local function WithOrder(source, nameless)
    local env = load(3, 5, { window = true })
    if nameless then env.unknown[nameless] = true end
    env.put(Recipe(MAKER, false, { { 101, 2 } }), "INGAME")
    env.put(Recipe(GREY, false, { { 10000 + MAKER, 1 }, { 102, 1 } }), "INGAME")
    env.put(Recipe(OWN, true, { { 10000 + MAKER, 2 } }))
    env.price[10000 + MAKER], env.sell[10000 + GREY], env.sell[10000 + OWN] = 3000, 8000, 9000
    local get = env.addon.Professions.Get
    env.addon.Professions.Get = function(...)
        local prof = get(...)
        for _, recipe in ipairs(prof.recipes) do
            if recipe.id == MAKER then recipe.source = { type = "trainer", trainingCost = 1800, certainty = "INGAME" } end
            if recipe.id == GREY and source then recipe.source = source end
        end
        return prof
    end
    env.addon.db.profile.includeCurrencyRecipes = true
    local window = env.window
    function env.changed()
        env.addon:ProfitInputChanged("test")
        env.pass(2)
    end
    env.changed()
    for _, id in ipairs({ GREY, OWN }) do
        Click(env, id)
        env.addon.ProfitTab:OnCount(window, id == GREY and 7 or 2)
        env.ui.fire(window.profitPanel.button, "OnClick")
    end
    env.ui.fire(window.tabs.buttons[2], "OnClick")
    assert(window.orderShown, "the order is not shown")
    -- The sums, and what stands under each recipe's row.
    function env.sums()
        local out = {}
        for i, box in ipairs(window.orderHead.sums.boxes) do out[i] = W.plain(box.amount.text) end
        return table.concat(out, " ")
    end
    function env.learning()
        local notes = window.orderHead.sums.boxes[2].notes
        if not (notes[2] and notes[2].label.shown) then return "none" end
        return W.plain(notes[2].label.text .. (notes[2].amount.shown and " " .. notes[2].amount.text or ""))
    end
    function env.picks()
        local out = {}
        for _, row in ipairs(window.list.rows) do
            local desc = row.desc
            if desc.kind == "picked" then
                local lines = {}
                for i, line in ipairs(desc.learn or {}) do lines[i] = line.text end
                out[#out + 1] = desc.recipeId .. " x" .. row.stepper:Get()
                    .. (desc.color == env.addon.ProfitView.UNLEARNED and " grey" or "")
                    .. (desc.sub and " !" .. desc.sub or "") .. " " .. table.concat(lines, " + ")
            end
        end
        return table.concat(out, "\n")
    end
    return env
end
local MAKER_TEXT = "Learn first: Recipe 2100, Taught by any Tailoring trainer, 18s."

T.section("the order: the button, the data and the currency setting change no sum", function()
    local env = WithOrder({ type = "vendor", itemId = 7449, certainty = "INGAME",
        currency = { name = "Merchant's Favor", amount = 30 } })
    local profile = env.addon.db.profile
    local sums = env.sums()
    local texts = "2101 x7 grey Learn first: Item 7449, 30 Merchant's Favor at a vendor. + " .. MAKER_TEXT
        .. "\n1050 x2 " .. MAKER_TEXT
    T.check("fixture: there are sums", not sums:find("-", 1, true) and #sums > 5, sums)
    T.eq("what to learn", env.picks(), texts)
    T.eq("a currency has no sum", env.learning(), "plus learning")

    env.addon.ProfitTab:OnUnlearned(env.window)
    env.changed()
    T.check("fixture: off", profile.profit.unlearned == false)
    T.eq("off: the sums", env.sums(), sums)
    T.eq("off: the same is said", env.picks() .. env.learning(), texts .. "plus learning")
    profile.includeCurrencyRecipes = false
    env.changed()
    T.eq("off, no currency", env.sums() .. env.picks(), sums .. texts)
    env.addon.ProfitTab:OnUnlearned(env.window)
    env.changed()
    T.eq("on, no currency", env.sums() .. env.picks(), sums .. texts)

    for _, how in ipairs({ "on", "off" }) do
        env.data[MAKER], env.data[GREY] = nil, nil
        env.changed()
        T.eq(how .. ", not in the data any more: the sums", env.sums(), sums)
        T.eq(how .. ", not in the data any more: what is known", env.picks(),
            "2101 x7 grey Learn first: Where it comes from is not known yet. + "
            .. "Learn first: Recipe 2100, Where it comes from is not known yet.\n"
            .. "1050 x2 Learn first: Recipe 2100, Where it comes from is not known yet.")
        env.addon.ProfitTab:OnUnlearned(env.window)
    end
end)

T.section("the order: recipes are learned while it is shown", function()
    local env = WithOrder({ type = "vendor", itemId = 7449, cost = 12000, certainty = "INGAME" })
    env.addon.OrderTab:OnWay(env.window, 10000 + MAKER, "buy", OWN)
    local sums = env.sums()
    T.eq("fixture", env.picks(), "2101 x7 grey Learn first: Item 7449, 1g 20s at a vendor. + " .. MAKER_TEXT .. "\n1050 x2 ")
    T.eq("fixture: the cost", env.learning(), "plus learning 1g 38s")
    env.list[GREY].learned = true
    env.changed()
    T.eq("the recipe: its grey and its line go", env.picks(), "2101 x7 " .. MAKER_TEXT .. "\n1050 x2 ")
    T.eq("... the note with it", env.learning(), "plus learning 18s")
    env.list[MAKER].learned = true
    env.changed()
    T.eq("the maker too: nothing left", env.picks() .. env.learning(), "2101 x7 \n1050 x2 none")
    T.eq("numbers, ways and sums as they were", env.sums(), sums)
end)

T.section("the order: a pattern's name on its way", function()
    local env = WithOrder({ type = "vendor", itemId = 7449, cost = 12000, certainty = "INGAME" }, 7449)
    T.check("without it", env.picks():find("Learn first: The pattern, 1g 20s", 1, true), env.picks())
    env.unknown[7449] = nil
    env.forget()
    env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 7449, true)
    env.pass(1)
    T.check("its arrival draws the order again, judging nothing", env.picks():find("Item 7449, 1g 20s", 1, true)
        and #env.judged == 0, env.picks() .. " " .. #env.judged)
end)

T.section("item data arrives while the slices run", function()
    local env = load(3, 300)
    for i = 1, 300 do
        env.list[2000 + i].reagents = { { itemId = 20000 + i, count = 4 } }
        env.price[20000 + i], env.unknown[20000 + i] = 500, true
    end
    env.addon.db.global.profitBooks = {}
    env.state()
    env.addon.Profit:Invalidate()
    env.window.chosenTab = "profit"
    local render = env.window.Render
    env.window.Render = function(...) env.redraws = env.redraws + 1 return render(...) end
    env.cost = 1
    env.forget()
    env.window:Update(W.path({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true,
        actualSkill = 300, currentSkill = 300 }))
    env.frame()
    T.check("all of it is asked for with the first slice", env.requests >= 300, env.requests)
    T.check("which is no longer for that", #env.judged <= 3 + 9, #env.judged)
    env.frame()
    env.forget()
    -- Ten bursts of 30, a second apart.
    local most, before = 0, 0
    for burst = 0, 9 do
        for i = 1, 30 do
            local id = 20000 + burst * 30 + i
            env.unknown[id] = nil
            env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", id, true)
        end
        env.pass(1)
        most, before = math.max(most, env.redraws - before), env.redraws
    end
    -- (The redraw that judges his own again; the run it starts has the time to finish once
    -- nothing more arrives.)
    T.check("at most one redraw a burst, and one for a run that got through", most <= 2, most)
    env.pass(3)
    T.eq("in the end all are there", env.window.profitState.grey .. " " .. Entries(env, 2000), "now 300")
    T.eq("and nothing waits", env.window.profitState.head.loading, 0)

    -- Without a pause between them.
    for i = 1, 300 do env.unknown[20000 + i] = true end
    env.addon.db.global.profitItems = nil
    env.addon:ProfitInputChanged("test")
    env.pass(0.4)
    env.forget()
    local least = 300
    for i = 1, 300 do
        env.unknown[20000 + i] = nil
        env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 20000 + i, true)
        env.frame()
        least = math.min(least, Entries(env, 2000))
    end
    T.check("a stream of five seconds: a redraw every three at most", env.redraws <= 2, env.redraws)
    T.eq("the rows of before never go", least, 300)
    env.pass(3)
    T.eq("and all are of now", env.window.profitState.grey .. " " .. env.window.profitState.head.loading, "now 0")

    -- An item the game does not serve ends nothing.
    env.unknown[20007] = true
    env.addon.db.global.profitItems = nil
    env.addon:ProfitInputChanged("test")
    env.pass(0.32)
    env.forget()
    for _ = 1, 20 do
        env.addon:OnItemInfoReceived("GET_ITEM_INFO_RECEIVED", 20007, false)
        env.frame()
    end
    env.pass(3)
    T.eq("one never served: the run goes through, one redraw", env.window.profitState.grey .. " " .. env.redraws, "now 1")
end)

-- Hidden recipes ------------------------------------------------------------------

-- Every item a price or a fact is asked of, from now on: [itemId] = true.
local function WatchItems(env)
    local seen = {}
    local Prices, Items = env.addon.ProfitPrices, env.addon.ProfitItems
    for owner, names in pairs({ [Prices] = { "Lookup", "Market", "BuyMarket" }, [Items] = { "Facts" } }) do
        for _, name in ipairs(names) do
            local real = owner[name]
            owner[name] = function(self, id, ...)
                seen[id] = true
                return real(self, id, ...)
            end
        end
    end
    return seen
end
local function Judged(env)
    table.sort(env.judged)
    local text = table.concat(env.judged, ",")
    env.judged = {}
    return text
end
local function Hide(env, ...)
    for _, id in ipairs({ ... }) do env.addon.ProfitHidden:Set("tailoring", id, true) end
end
local function RowText(row) return row and Dump(row) or "none" end

T.section("a hidden recipe costs nothing until it is shown", function()
    local plain = load(4, 3)
    plain.state()
    plain.finish()
    local whole = RowsById(plain.state().result)

    local env = load(4, 3)
    local Hidden = env.addon.ProfitHidden
    Hide(env, 1002, 2003)
    local seen = WatchItems(env)
    local state = env.state()
    env.finish()
    T.eq("the others are judged", Judged(env), "1001,1003,1004,2001,2002")
    T.eq("nothing asked of its reagent or what it makes", tostring(seen[102]) .. tostring(seen[11002])
        .. tostring(seen[133]) .. tostring(seen[12003]), "nilnilnilnil")
    T.check("fixture: those of another are asked", seen[101] and seen[11001] and seen[131])
    state = env.state()
    T.eq("no row", Ids(state.result), "1001,1003,1004,2001,2002")
    T.eq("the state tells of them", state.hidden.count .. " " .. state.hidden.away .. " " .. tostring(state.hidden.shown),
        "2 2 false")

    Hidden:Show("tailoring", true)
    T.eq("fixture: nothing judged so far", Judged(env), "")
    T.eq("shown: the same state", env.state() == state, true)
    T.eq("only the hidden ones are judged", Judged(env), "1002,2003")
    T.eq("all are there", Ids(state.result), "1001,1002,1003,1004,2001,2002,2003")
    T.eq("none away", state.hidden.away .. " " .. tostring(state.hidden.shown), "0 true")
    local rows = RowsById(state.result)
    for id, row in pairs(whole) do T.eq("the figures of one never hidden: " .. id, RowText(rows[id]), RowText(row)) end

    Hidden:Show("tailoring", false)
    env.state()
    T.eq("away again: nothing judged", Judged(env) .. state.hidden.away, "2")
    Hidden:Show("tailoring", true)
    env.state()
    T.eq("shown again with the same prices: nothing judged", Judged(env), "")
    Hidden:Set("tailoring", 1003, true)
    env.state()
    Hidden:Set("tailoring", 1002, false)
    env.state()
    T.eq("Hide and Unhide judge nothing", Judged(env) .. state.hidden.count, "2")

    env.addon.Profit:Invalidate()
    env.state()
    env.finish()
    T.eq("new prices while shown: all are judged", Judged(env), "1001,1002,1003,1004,2001,2002,2003")
    Hidden:Show("tailoring", false)
    env.addon.Profit:Invalidate()
    env.state()
    env.finish()
    T.eq("new prices while away: without them", Judged(env), "1001,1002,1004,2001,2002")
end)

T.section("hidden ones and a run going on", function()
    local env = load(2, 6)
    local Hidden = env.addon.ProfitHidden
    env.cost = 5
    Hidden:Show("tailoring", true)
    Hide(env, 2005, 2006)
    local state = env.state()
    env.addon.Profit:Continue(1)
    T.eq("fixture: the run goes on", tostring(state.pending) .. " " .. Judged(env), "true 1001,1002,2001")
    Hidden:Show("tailoring", false)
    env.state()
    env.finish(1)
    T.eq("switched off in the middle: they are not judged", Judged(env), "2002,2003,2004")
    T.eq("the run ends", tostring(state.pending) .. " " .. state.grey, "false now")
    T.eq("no rows of them", Ids(state.result), "1001,1002,2001,2002,2003,2004")

    env.addon.Profit:Invalidate()
    state = env.state()
    env.addon.Profit:Continue(1)
    Judged(env)
    Hidden:Show("tailoring", true)
    env.state()
    T.eq("switched on in the middle: judged at once", Judged(env) .. " " .. tostring(state.pending), "2005,2006 true")
    T.check("and there", Ids(state.result, 2005) == "2005,2006", Ids(state.result))
    env.finish(1)
    T.eq("the rest follows", Judged(env), "2002,2003,2004")
    T.eq("each once", Ids(state.result), "1001,1002,2001,2002,2003,2004,2005,2006")

    env.addon.Profit:Invalidate()
    state = env.state()
    T.eq("new prices: their old rows stand like the others'", Ids(state.result), "1001,1002,2001,2002,2003,2004,2005,2006")

    local last = load(1, 1)
    last.state()
    Hide(last, 2001)
    state = last.state()
    T.eq("the only one left is hidden: the run is over", tostring(state.pending) .. " " .. Ids(state.result), "false 1001")
    T.eq("nothing more to do", tostring(last.addon.Profit:Continue(100)), "true")
end)

T.section("hiding one changes no figure of another", function()
    local env = load(2, 0)
    -- 1001 can be made with what 1002 makes.
    env.put(Recipe(1001, true, { { 11002, 1 }, { 101, 1 } }), "INGAME")
    env.price[11002] = 3000
    env.addon.db.global.profitBooks = {}
    env.state()
    local before = RowText(RowsById(env.state().result)[1001])
    T.check("fixture: its maker counts", RowsById(env.state().result)[1001].C < 3000, before)
    Hide(env, 1002)
    env.addon.Profit:Invalidate()
    env.forget()
    local state = env.state()
    T.eq("a hidden maker still counts", RowText(RowsById(state.result)[1001]), before)
    T.eq("and has no row of its own", Judged(env), "1001")
end)

T.section("a hidden recipe of the shopping order", function()
    local env = load(3, 2)
    local order = { picks = {} }
    env.addon.ProfitOrder.Get = function() return order end
    Hide(env, 1002, 2001)
    order.picks = { { id = 1002, n = 1, plan = { nodes = {} } }, { id = 2001, n = 1, plan = { nodes = {} } } }
    local state = env.state()
    env.finish()
    T.eq("judged, for its sums there", Judged(env), "1001,1002,1003,2001,2002")
    T.eq("away from the list all the same", state.hidden.away, 2)
    env.addon.Profit:Invalidate()
    order.picks = {}
    state = env.state()
    env.finish()
    T.eq("out of the order: not judged", Judged(env), "1001,1003,2002")
    order.picks = { { id = 1002, n = 1, plan = { nodes = {} } } }
    env.state()
    T.eq("into it: judged alone", Judged(env), "1002")
end)

T.section("own prices and loading items of hidden recipes", function()
    local env = load(3, 1)
    local Hidden = env.addon.ProfitHidden
    env.addon.ProfitPrices:SetYours(102, 400)
    env.unknown[103], env.addon.db.global.profitItems = true, nil
    local state = env.state()
    env.finish()
    T.eq("fixture: both count", state.head.yoursCount .. " " .. state.head.loading, "1 1")
    Hide(env, 1002, 1003)
    env.state()
    T.eq("hidden: neither counts", state.head.yoursCount .. " " .. state.head.loading, "0 0")
    Hidden:Show("tailoring", true)
    env.state()
    T.eq("shown: both again", state.head.yoursCount .. " " .. state.head.loading .. " " .. state.head.yours[1], "1 1 102")
end)

T.section("the count of today's prices follows what is hidden", function()
    local env = load(3, 1)
    Hide(env, 1002)
    local state = env.state()
    env.finish()
    T.eq("away: its reagent is not counted", state.head.marketCount .. " " .. state.head.todayCount, "2 2")
    env.addon.ProfitHidden:Show("tailoring", true)
    env.state()
    T.eq("shown: it is", state.head.marketCount .. " " .. state.head.todayCount, "3 3")
    env.addon.ProfitHidden:Show("tailoring", false)
    env.state()
    T.eq("away again", state.head.marketCount .. " " .. state.head.todayCount, "2 2")
end)

T.section("hidden ones not learned while Unlearned is off", function()
    local env = load(2, 3)
    Hide(env, 1002, 2001, 2002)
    env.addon.ProfitHidden:Show("tailoring", true)
    env.addon.db.profile.profit.unlearned = false
    local state = env.state()
    T.eq("they stay away", Judged(env), "1001,1002")
    T.eq("and are counted", state.hidden.count .. " " .. state.hidden.toLearn .. " " .. state.hidden.away, "3 2 0")
    env.addon.db.profile.profit.unlearned = true
    state = env.state()
    T.eq("with it on there is nothing to say", state.hidden.toLearn, 0)
end)

T.section("the report follows the tab", function()
    local env = load(3, 2)
    local function Head()
        local book, how = env.addon.ProfitBook:Capture("tailoring")
        local result, head = env.addon.Profit.Judgement("tailoring", book, how, { mode = "vendor", minLeave = 1000 })
        return result, head
    end
    local _, head = Head()
    T.eq("none hidden: nothing said", head.hidden, nil)
    Hide(env, 1002, 2001)
    local result
    result, head = Head()
    T.eq("left out", Ids(result) .. " " .. head.hidden, "1001,1003,2002 2")
    T.eq("he still knows three", head.book.learned, 3)
    env.addon.ProfitHidden:Show("tailoring", true)
    result, head = Head()
    T.eq("shown: all of them", Ids(result) .. " " .. tostring(head.hidden), "1001,1002,1003,2001,2002 nil")
end)

T.section("any order of hiding and showing gives the figures of a list without it", function()
    local env = load()
    local addon, Hidden = env.addon, env.addon.ProfitHidden
    math.randomseed(20261225)
    local R = math.random
    local wrong, strays, shows, first = 0, 0, 0, nil
    for world = 1, 400 do
        env.list, env.data = {}, {}
        for i = 1, R(4, 10) do
            local reagents = {}
            for r = 1, R(1, 3) do reagents[r] = { R(4) == 1 and 12000 + R(10) or 100 + R(8), R(1, 5) } end
            env.put(Recipe(2000 + i, i == 1 or R(3) == 1, reagents), "INGAME")
        end
        for id = 100, 108 do env.price[id], env.unknown[id] = R(6) > 1 and R(20, 900) or nil, R(25) == 1 or nil end
        for id = 12001, 12010 do env.price[id], env.sell[id] = R(3) == 1 and R(100, 5000) or nil, R(0, 4000) end
        addon.db.global.profitBooks, addon.db.global.profitItems = {}, nil
        for id in pairs(Hidden:Ids("tailoring")) do Hidden:Set("tailoring", id, false) end
        Hidden:Show("tailoring", false)
        addon.Profit:Invalidate()
        env.cost = R(1, 4)
        for _ = 1, 12 do
            local what = R(5)
            if what <= 2 then
                Hidden:Set("tailoring", 2000 + R(10), R(3) > 1)
            elseif what == 3 then
                Hidden:Show("tailoring", not Hidden:Shown("tailoring"))
                shows = shows + 1
            elseif what == 4 then
                addon.Profit:Continue(R(0, 6))
            else
                addon.Profit:Invalidate()
            end
            local away = Hidden:Shown("tailoring") and {} or Hidden:Ids("tailoring")
            env.judged = {}
            env.state()
            for _, id in ipairs(env.judged) do if away[id] then strays = strays + 1 end end
        end
        env.cost = 0
        env.finish()
        Hidden:Show("tailoring", true)
        local state = env.state()
        env.finish()
        local want = OneGo(env)
        if Whole(state.result, state.head):gsub("\n[^\n]*$", "") ~= want:gsub("\n[^\n]*$", "") or state.pending then
            wrong = wrong + 1
            first = first or ("world " .. world .. "\n" .. Whole(state.result, state.head) .. "\n" .. want)
        end
    end
    T.check("400 random worlds", wrong == 0, wrong .. " differ; the first: " .. tostring(first))
    T.eq("no hidden one was judged while away", strays, 0)
    T.check("fixture: shown and put away", shows > 500, shows)
end)

T.finish()
