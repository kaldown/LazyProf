-- scripts/test_history_recorder.lua
--
-- The recorder of the history: what a finished craft does to the shopping order and
-- what is kept of it. The real order, plan, prices, recipe book, costs and save; fakes:
-- the client adapter, the auction addon, the clock and the window.
--
-- Run from the addon root:  lua5.1 scripts/test_history_recorder.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")
local T = require("scripts.lib.check").new()
local World = require("scripts.lib.profitworld")

local LW = "leatherworking"
local LEATHER, WILDVINE, HIDE, RAW_HIDE, SALT, LEGGINGS = 4304, 8153, 8172, 8171, 8150, 8212
local LEGGINGS_ID, HIDE_ID = World.LEGGINGS.id, World.HIDE.id
local BUILD, START = "1.60.1.71619", 1000000

-- What one craft of the leggings costs at the prices of now, the hides made: 16 leather
-- at 350, 2 wildvine at 28, 2 hides of 568 + 279.
local LEGGINGS_COST = 16 * 350 + 2 * 28 + 2 * (568 + 279)

local function Copy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for k, v in pairs(value) do copy[k] = Copy(v) end
    return copy
end

-- A started recorder with a saved Leatherworking book and an open history; nothing
-- ordered. env.cast(id) and env.result(item, units, operation) are what the client says,
-- env.advance(seconds) lets time pass, env.logout() is the client leaving.
-- `missing`: the events the client is said not to know.
local function Setup(missing)
    harness.stubWow({ interface = 16001, camelot = true })
    local addon = harness.loadLazyProf({
        "Core/Constants.lua", "Core/Utils.lua", "Core/Config.lua", "Core/CharStore.lua",
        "Modules/Shopping/VendorMemory.lua",
        "Modules/Pricing/Providers/TSM.lua", "Modules/Pricing/Providers/Auctionator.lua",
        "Modules/Pricing/Providers/Vendor.lua", "Modules/Pricing/PriceManager.lua",
        "Modules/Profit/Book.lua", "Modules/Profit/Prices.lua", "Modules/Profit/Items.lua",
        "Modules/Profit/Engine.lua", "Modules/Profit/Plan.lua", "Modules/Profit/Order.lua",
        "Modules/Profit/Profit.lua",
        "Modules/History/Costs.lua", "Modules/History/Store.lua",
        "Modules/History/Crafts.lua", "Modules/History/Recorder.lua",
    })
    addon.ClientFamily = "forever"
    local env = { addon = addon, R = addon.Recorder, H = addon.History, C = addon.HistoryCosts,
                  open = false, captures = 0, clock = 100.25, timers = {}, refreshes = 0, orderChanges = 0,
                  shown = true, missing = missing, names = Copy(World.NAMES) }
    env.auction = { [LEATHER] = 350, [WILDVINE] = 28, [HIDE] = 990, [RAW_HIDE] = 568, [SALT] = 279, [LEGGINGS] = 14450 }
    env.age = {}
    env.facts = { [LEGGINGS] = { sell = 11585, bind = 2 } }
    env.recipes = { [LEGGINGS_ID] = Copy(World.LEGGINGS), [HIDE_ID] = Copy(World.HIDE) }
    addon.db.global = { characters = {}, profitBooks = {
        [LW] = { version = 1, build = BUILD, count = 2, savedAt = 1, recipes = env.recipes },
    } }

    addon.Client = {
        StartCrafts = function(_, callbacks)
            env.cast, env.result = callbacks.onCast, callbacks.onResult
            return env.missing
        end,
        StartLogout = function(_, onLogout) env.logout = onLogout end,
        Now = function() return START + math.floor(env.clock) end,
        AuctionHouseKey = function() return "eu-pvp Horde" end,
        BuildString = function() return BUILD end,
        GetItemInfo = function(_, id) return env.names[id] end,
        ItemFacts = function(_, id) return env.facts[id] or { sell = 0, bind = 0 } end,
        IsOpen = function() return env.open end,
        GetLine = function() return env.line, 300, 300 end,
        RecipeCount = function() return 1 end,
        RecipeCooldown = function() end,
        KnownRecipeIds = function() return {} end,
        RecipeBook = function()
            env.captures = env.captures + 1
            return { key = env.line, count = 1, recipes = Copy(env.window), cooldownCalls = {} }
        end,
    }
    _G.Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(_, id)
            if env.broken then error("the price addon is broken") end
            return env.auction[id]
        end,
        GetAuctionAgeByItemID = function(_, id) return env.auction[id] and (env.age[id] or 0) end,
        GetVendorPriceByItemID = function() return nil end,
    } } }
    _G.CraftLib = nil
    _G.GetTime = function() return env.clock end
    _G.C_Timer = { After = function(delay, fn)
        env.timers[#env.timers + 1] = { due = env.clock + delay, fn = fn }
    end }
    function env.advance(seconds)
        local stop = env.clock + seconds
        while true do
            local at
            for i, timer in ipairs(env.timers) do
                if timer.due <= stop and (not at or timer.due < env.timers[at].due) then at = i end
            end
            if not at then break end
            local timer = table.remove(env.timers, at)
            env.clock = timer.due
            timer.fn()
        end
        env.clock = stop
    end
    addon.ProfitTabShown = function() return env.shown end
    addon.ScheduleShoppingListRefresh = function() env.refreshes = env.refreshes + 1 end
    addon.GuideWindow = { OrderChanged = function() env.orderChanges = env.orderChanges + 1 end }
    addon.Profit.Judgement = function() error("the countdown judged the recipes") end
    addon.Profit.TabState = addon.Profit.Judgement

    _G.LazyProfHistory = nil
    addon.History:Open()
    addon.Recorder:Start()

    function env.order(n, mode)
        local _, rows = World.judge()
        local plan = addon.ProfitPlan.Build(rows[LEGGINGS_ID], World.STOCK)
        assert(addon.ProfitOrder:Add(LW, { id = LEGGINGS_ID, name = "Wild Leather Leggings", n = n,
            mode = mode or "vendor", plan = plan }))
    end
    function env.pick() return addon.ProfitOrder:Find(LW, LEGGINGS_ID) end
    -- One craft with its result, and what is kept of it.
    function env.craft(id, item, units)
        env.cast(id)
        env.result(item, units or 1, 0)
        env.advance(2.5)
        local records = env.H:Records()
        return records[#records]
    end
    function env.noted(text)
        for _, note in ipairs(env.R:Notes()) do
            if note:find(text, 1, true) then return true end
        end
        return false
    end
    function env.notes() return table.concat(env.R:Notes(), "\n") end
    return env
end

---------------------------------------------------------------------------
T.section("the order", function()
    local env = Setup()
    env.order(3)
    env.cast(LEGGINGS_ID)
    T.check("counted at once, exactly one", env.pick().n == 2 and env.pick().made == 1, env.pick().n)
    T.check("before anything is kept", #env.H:Records() == 0)
    T.check("the redraw is asked for, the merchant panel told", env.refreshes == 1 and env.orderChanges == 1)
    env.result(LEGGINGS, 1, 5)
    env.advance(5)
    T.check("the result counts no craft", env.pick().n == 2 and env.pick().made == 1)
    T.eq("one record", #env.H:Records(), 1)

    env.shown = false
    env.cast(LEGGINGS_ID)
    T.check("no window: counted, no redraw asked for", env.pick().n == 1 and env.refreshes == 1 and env.orderChanges == 2)

    env = Setup()
    env.order(3)
    local before = #env.R:Notes()
    env.cast(133)
    env.advance(5)
    T.check("a spell that is no recipe does nothing", env.pick().n == 3 and #env.H:Records() == 0
        and #env.R:Notes() == before and env.refreshes == 0 and #env.timers == 0)
end)

T.section("fifty in a row", function()
    local env = Setup()
    env.order(50)
    for i = 1, 50 do
        env.cast(LEGGINGS_ID)
        env.advance(0.1)
        env.result(LEGGINGS, 1, i)
        env.advance(0.1)
        if env.pick().made ~= i then T.eq("made after craft " .. i, env.pick().made, i) end
    end
    T.check("never more than one timer", #env.timers == 1, #env.timers)
    env.advance(3)
    T.check("the order is finished", env.pick().n == 0 and env.pick().made == 50)
    local record = env.H:Records()[1]
    T.check("one record of fifty", #env.H:Records() == 1 and record.crafts == 50 and record.units == 50, record.crafts)
    T.eq("what they cost together", record.spent.copper, 50 * (16 * 350 + 2 * 28 + 2 * 990))
    T.eq("fifty to hold", env.C.Of(env.H:Costs(), LEGGINGS).n, 50)
    T.eq("no timer is left", #env.timers, 0)
end)

T.section("the record", function()
    local env = Setup()
    env.order(3, "auction")
    env.age[LEGGINGS] = 1
    local record = env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("which craft", record.kind == "craft" and record.recipe == LEGGINGS_ID and record.crafts == 1)
    T.check("what it gave", record.item == LEGGINGS and record.name == "Wild Leather Leggings" and record.units == 1)
    T.check("when, who, where", record.time == START + 100 and record.last == START + 100
        and record.char == "Player-1-TEST0001" and record.house == "eu-pvp Horde", record.time)
    T.check("for the order, sold as it says", record.order == true and record.sellTo == "auction")
    T.eq("expected cost by the order's ways", record.cost, LEGGINGS_COST)
    T.check("what it may bring", record.vendor == 11585 and record.listing == 14450 and record.listingDays == 1)
    T.check("spent: every reagent, all of it an estimate", record.spent.about == true and record.spent.lacks == nil
        and record.spent.copper == 16 * 350 + 2 * 28 + 2 * 990, record.spent.copper)
    local parts = record.spent.parts
    T.check("in the order of the recipe", #parts == 3 and parts[1].item == LEATHER and parts[1].n == 16
        and parts[1].copper == 5600 and parts[2].item == WILDVINE and parts[3].item == HIDE and parts[3].copper == 1980)

    -- The reference: what the order itself works with.
    local pick = env.pick()
    local sum = env.addon.ProfitPlan.Sum({ { plan = pick.plan, n = 1, ways = pick.ways, sale = { S = 0, vendorS = 0 } } },
        nil, nil, function(itemId)
            local now = env.addon.Profit.PriceNow(itemId)
            return now.price, now.kind
        end)
    T.eq("the cost is the sum of the order for one craft", record.cost, math.ceil(sum.cost))
    env.addon.ProfitOrder:SetWay(LW, LEGGINGS_ID, HIDE, "buy")
    env.advance(700)
    T.eq("and follows his Buy", env.craft(LEGGINGS_ID, LEGGINGS).cost, 16 * 350 + 2 * 28 + 2 * 990)

    env = Setup()
    record = env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("in no order: nothing of one", record.order == nil and record.sellTo == nil and record.cost == nil)
    T.check("but what is known of the item", record.vendor == 11585 and record.listing == 14450 and record.listingDays == 0)
    env = Setup()
    env.auction[LEGGINGS], env.names[LEGGINGS] = nil, nil
    record = env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("what is not known is left out", record.listing == nil and record.listingDays == nil and record.name == nil)

    env = Setup()
    env.cast(LEGGINGS_ID)
    env.advance(3)
    T.eq("no result: the recipe's lowest yield", env.H:Records()[1].units, 1)
    T.check("and a note says so", env.noted("no result"), env.notes())
end)

T.section("several crafts of one recipe", function()
    local env = Setup()
    env.order(10)
    env.craft(LEGGINGS_ID, LEGGINGS)
    env.addon.ProfitPrices:BeginRun()
    env.auction[LEATHER] = 400
    env.advance(300)
    env.craft(LEGGINGS_ID, LEGGINGS, 2)
    env.advance(300)
    local record = env.craft(LEGGINGS_ID, LEGGINGS)
    T.eq("five minutes apart: one record", #env.H:Records(), 1)
    T.check("its numbers went up", record.crafts == 3 and record.units == 4, record.units)
    T.eq("the cost is of the first", record.cost, LEGGINGS_COST)
    T.eq("spent is of all", record.spent.copper, 3 * (2 * 28 + 2 * 990) + 16 * 350 + 2 * 16 * 400)
    T.check("part by part", #record.spent.parts == 3 and record.spent.parts[1].n == 48
        and record.spent.parts[1].copper == 16 * 350 + 2 * 16 * 400)
    T.check("from the first to the last", record.time == START + 100 and record.last > record.time + 600, record.last)

    env.advance(660)
    record = env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("eleven minutes apart: two", #env.H:Records() == 2 and record.crafts == 1)
    env.craft(HIDE_ID, HIDE)
    env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("another recipe in between has its own", #env.H:Records() == 3 and record.crafts == 2, #env.H:Records())
    env.addon.ProfitOrder:Remove(LW, LEGGINGS_ID)
    record = env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("one no order counted is not added to those of an order", #env.H:Records() == 4 and record.order == nil)

    -- After a reload the save is all there is.
    local save, clock = _G.LazyProfHistory, env.clock
    env = Setup()
    env.clock = clock
    _G.LazyProfHistory = save
    env.H:Open()
    record = env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("a reload in between: still one record", #env.H:Records() == 4 and record.crafts == 2, #env.H:Records())
end)

T.section("what the materials cost him", function()
    local env = Setup()
    local costs = env.H:Costs()
    env.C.Buy(costs, LEATHER, 20, 20 * 300)
    env.C.Buy(costs, WILDVINE, 2, 40)
    env.C.Buy(costs, HIDE, 2, 1500)
    local record = env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("all bought: what was paid, no estimate", record.spent.copper == 4800 + 40 + 1500 and record.spent.about == false,
        record.spent.copper)
    T.check("the rest is still there", costs[LEATHER].bought.n == 4 and costs[HIDE] == nil)
    record = env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("one estimate makes the sum one", record.crafts == 2 and record.spent.about == true)

    env = Setup()
    env.craft(HIDE_ID, HIDE)
    env.craft(HIDE_ID, HIDE)
    T.eq("two hides made", env.C.Of(env.H:Costs(), HIDE).n, 2)
    record = env.craft(LEGGINGS_ID, LEGGINGS)
    T.eq("their cost is in the leggings", record.spent.parts[3].copper, 2 * (568 + 279))
    T.eq("and no hide is held", env.C.Of(env.H:Costs(), HIDE), nil)
    local of = env.C.Of(env.H:Costs(), LEGGINGS)
    T.check("the leggings are, at their cost", of.n == 1 and of.low == record.spent.copper and of.about == true)

    -- Hide and leggings within a second: in the order they were cast.
    env = Setup()
    env.cast(HIDE_ID)
    env.advance(0.4)
    env.cast(LEGGINGS_ID)
    env.advance(4)
    T.eq("one made just before counts too", env.H:Records()[2].spent.parts[3].copper, 847 + 990)

    env = Setup()
    env.addon.CharStore:Get().vendorPrices[SALT] = 100
    env.C.Buy(env.H:Costs(), RAW_HIDE, 1, 500)
    record = env.craft(HIDE_ID, HIDE)
    T.check("a vendor's price is a paid one", record.spent.copper == 600 and record.spent.about == false, record.spent.copper)

    env = Setup()
    env.order(5)
    env.age[LEATHER] = 9
    record = env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("an old auction price counts as an estimate", record.spent.parts[1].copper == 5600 and record.spent.about == true)
    T.eq("but gives the order no cost", record.cost, nil)

    env = Setup()
    env.auction[WILDVINE] = nil
    record = env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("no price: not known, and why", record.spent.copper == nil and record.spent.lacks == WILDVINE
        and record.spent.about == false and record.spent.parts[2].copper == nil and record.spent.parts[1].copper == 5600)
    T.eq("the lot says it too", env.C.Of(env.H:Costs(), LEGGINGS).lacks, WILDVINE)
    env.auction[WILDVINE] = 28
    env.addon.ProfitPrices:BeginRun()
    record = env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("one not known makes the record's sum not known", record.crafts == 2 and record.spent.copper == nil
        and record.spent.lacks == WILDVINE and record.spent.parts[2].copper == nil)
end)

T.section("a logout or reload right after a craft", function()
    local env = Setup()
    env.order(3)
    env.C.Buy(env.H:Costs(), LEATHER, 16, 3200)
    env.cast(LEGGINGS_ID)
    env.result(LEGGINGS, 1, 5)
    env.cast(HIDE_ID)
    -- (AceDB has taken its defaults out of the settings by then: it hears of it first.)
    env.addon.db.profile = {}
    T.check("no error", pcall(env.logout))
    local records = env.H:Records()
    T.check("both are kept", #records == 2 and records[1].recipe == LEGGINGS_ID and records[2].recipe == HIDE_ID, #records)
    T.eq("with all they cost", records[1].spent.copper, 3200 + 2 * 28 + 2 * 990)
    T.check("the materials have left, the item is held", env.H:Costs()[LEATHER] == nil
        and env.C.Of(env.H:Costs(), LEGGINGS).n == 1)
    env.advance(5)
    T.check("nothing is kept twice", #env.H:Records() == 2 and env.H:Records()[1].crafts == 1)
end)

T.section("a logout with debug messages on, their categories gone and the prices failing", function()
    local env = Setup()
    env.cast(LEGGINGS_ID)
    env.cast(HIDE_ID)
    env.addon.db.profile = { debug = true }
    -- (What Core/Init.lua does with them.)
    env.addon.Debug = function(self, category)
        if self.db.profile.debug and self.db.profile.debugCategories[category] then error("not reached") end
    end
    env.addon.Profit.PriceNow = function() error("no prices any more") end
    T.check("no error", pcall(env.logout))
    T.eq("both crafts are kept", #env.H:Records(), 2)
    T.check("and why their cost is not known is noted", env.noted("no prices any more"), env.notes())
end)

T.section("a damaged record", function()
    local damages = {
        units = function(record) record.units = "two" end,
        crafts = function(record) record.crafts = {} end,
        last = function(record) record.last = false end,
        copper = function(record) record.spent.copper = "much" end,
        ["neither copper nor why"] = function(record) record.spent.copper, record.spent.lacks = nil, nil end,
        ["no parts"] = function(record) record.spent.parts = nil end,
        ["a part that is no table"] = function(record) record.spent.parts[2] = 5 end,
        ["the number of a part"] = function(record) record.spent.parts[1].n = nil end,
        ["the copper of a part"] = function(record) record.spent.parts[1].copper = "x" end,
        ["no sum"] = function(record) record.spent.copper = 0 / 0 end,
    }
    for name, damage in pairs(damages) do
        local env = Setup()
        env.craft(LEGGINGS_ID, LEGGINGS)
        local save, clock = _G.LazyProfHistory, env.clock
        damage(save.records[1])
        env = Setup()
        env.clock = clock
        _G.LazyProfHistory = save
        env.H:Open()
        env.craft(LEGGINGS_ID, LEGGINGS)
        local record = env.craft(LEGGINGS_ID, LEGGINGS)
        T.check(name .. ": a new record, which goes on", #save.records == 2 and record.crafts == 2 and record.units == 2
            and record.spent.copper == 2 * (16 * 350 + 2 * 28 + 2 * 990) and not env.noted("failed"), env.notes())
    end
end)

T.section("a recipe that makes no item", function()
    local env = Setup()
    local recipe = env.recipes[LEGGINGS_ID]
    recipe.odd, recipe.output, recipe.qmin, recipe.fixed = "no item", nil, nil, true
    env.C.Buy(env.H:Costs(), LEATHER, 16, 3200)
    env.cast(LEGGINGS_ID)
    env.advance(3)
    local record = env.H:Records()[1]
    T.check("its reagents are known: so is what they cost", record.spent.copper == 3200 + 2 * 28 + 2 * 990
        and record.spent.about == true and record.spent.lacks == nil, record.spent.copper)
    T.check("nothing to hold", record.item == nil and record.units == nil and next(env.H:Costs()) == nil)
    env.auction[WILDVINE] = nil
    env.addon.ProfitPrices:BeginRun()
    env.cast(LEGGINGS_ID)
    env.advance(3)
    T.check("one without a price: not known, and why", record.crafts == 2 and record.spent.copper == nil
        and record.spent.lacks == WILDVINE)
end)

T.section("recipes that say too little", function()
    -- ("no item" without `fixed`: one of its reagents may be his to choose.)
    for _, odd in ipairs({ "a reagent to choose", "no count", "no item" }) do
        local env = Setup()
        env.recipes[LEGGINGS_ID].odd = odd
        if odd == "no item" then env.recipes[LEGGINGS_ID].output = nil end
        env.order(3)
        env.C.Buy(env.H:Costs(), LEATHER, 20, 2000)
        env.cast(LEGGINGS_ID)
        env.advance(3)
        local record = env.H:Records()[1]
        T.check(odd .. ": counted", env.pick().n == 2 and record.crafts == 1)
        T.check(odd .. ": no lot, no cost", env.C.Of(env.H:Costs(), LEGGINGS) == nil and record.spent.copper == nil)
        T.eq(odd .. ": what is known to be used is used", env.H:Costs()[LEATHER].bought.n, 4)
        T.eq(odd .. ": the item only when there is one", record.item, odd ~= "no item" and LEGGINGS or nil)
    end

    local env = Setup()
    env.order(3)
    env.addon.db.global.profitBooks[LW].build = "1.60.1.70000"
    env.C.Buy(env.H:Costs(), LEATHER, 20, 2000)
    local record = env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("the book of another build: counted", env.pick().n == 2 and record.order == true)
    T.check("cost not known, no material touched", record.spent.copper == nil and record.cost == nil
        and #record.spent.parts == 0 and env.H:Costs()[LEATHER].bought.n == 20)
    local of = env.C.Of(env.H:Costs(), LEGGINGS)
    T.check("the item is held, its cost not known", of.n == 1 and of.lacks == true)

    -- The order was made before the recipe changed.
    env = Setup()
    env.order(3)
    env.recipes[LEGGINGS_ID].reagents[1].count = 10
    record = env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("a plan the recipe no longer fits gives no expected cost", record.cost == nil and record.order == true
        and record.spent.parts[1].n == 10)
end)

T.section("a recipe no book has", function()
    local env = Setup()
    env.window = { [777] = { id = 777, name = "Bolt", learned = true, output = 2996, qmin = 2, qmax = 2,
        reagents = { { itemId = 2589, count = 2 } } } }
    env.line = "tailoring"
    env.cast(777)
    T.check("window closed: nothing", env.captures == 0 and #env.R:Notes() == 0)
    env.open = true
    env.cast(777)
    env.advance(3)
    local record = env.H:Records()[1]
    T.check("window open: its book is read, the craft kept", env.captures == 1 and record and record.recipe == 777
        and record.units == 2)
    env.addon.db.global.profitBooks.tailoring = nil
    env.cast(133)
    env.cast(134)
    T.eq("read once a session", env.captures, 1)
    env.line = "alchemy"
    env.cast(133)
    T.eq("another profession has its own turn", env.captures, 2)
    env.addon.Client.RecipeBook = function() error("boom") end
    env.line = "cooking"
    T.check("a read that fails raises nothing, and is noted", pcall(env.cast, 133) and env.noted("boom"), env.notes())
end)

T.section("when something fails", function()
    local env = Setup()
    env.order(3)
    env.broken = true
    T.check("a broken price addon: no error", pcall(env.cast, LEGGINGS_ID))
    env.result(LEGGINGS, 1, 0)
    T.check("nor later", pcall(env.advance, 3))
    T.eq("the order is counted", env.pick().n, 2)
    T.check("a note says so", env.noted("the price addon is broken"), env.notes())
    local record = env.H:Records()[1]
    T.check("the craft is kept, its cost not known", record and record.crafts == 1 and record.spent.copper == nil
        and record.cost == nil and record.listing == nil and record.vendor == 11585)

    env = Setup()
    env.order(3)
    env.addon.GuideWindow.OrderChanged = function() error("no window") end
    T.check("a redraw that fails: counted, no error", pcall(env.cast, LEGGINGS_ID) and env.pick().n == 2 and env.noted("no window"))
    env.advance(3)
    T.eq("and kept", #env.H:Records(), 1)

    env = Setup()
    env.addon.ProfitOrder.CountCraft = function() error("no order") end
    T.check("an order that fails: no error", pcall(env.cast, LEGGINGS_ID) and env.noted("no order"))
    env.advance(3)
    T.check("the craft is kept without one", #env.H:Records() == 1 and env.H:Records()[1].order == nil)

    env = Setup()
    env.order(3)
    _G.LazyProfHistory = { version = 99 }
    env.H:Open()
    env.cast(LEGGINGS_ID)
    env.advance(3)
    T.check("a history of a newer version: the order still counts", env.pick().n == 2 and _G.LazyProfHistory.records == nil)
    T.check("and a note says why nothing is kept", env.noted("newer version"), env.notes())
end)

T.section("what the client does not know", function()
    local env = Setup({ "TRADE_SKILL_ITEM_CRAFTED_RESULT" })
    T.check("an event that is missing is noted", env.noted("TRADE_SKILL_ITEM_CRAFTED_RESULT"), env.notes())
    env.addon.Client.StartCrafts = function() error("no frame") end
    env.logout = nil
    T.check("one listener that fails is noted and stops no other", pcall(env.R.Start, env.R) and env.noted("no frame")
        and env.logout ~= nil, env.notes())
end)

T.section("the notes", function()
    local env = Setup()
    env.cast(LEGGINGS_ID)
    env.result(2996, 3, 8)
    env.advance(3)
    T.check("a cast with its recipe", env.noted("Wild Leather Leggings"), env.notes())
    T.check("a result as it came", env.noted("item 2996") and env.noted("operation 8"), env.notes())
    T.check("and that it was not used", env.noted("not used"), env.notes())
    env.cast(LEGGINGS_ID)
    env.result(LEGGINGS, 1, 9)
    env.advance(3)
    env.result(LEGGINGS, 4, 9)
    env.advance(3)
    T.check("a part that came too late", env.noted("4 of item 8212 not used"), env.notes())
    for i = 1, 60 do env.R:Note("event " .. i) end
    local notes = env.R:Notes()
    T.check("the last 40", #notes == 40 and notes[40]:find("event 60", 1, true) and notes[1]:find("event 21", 1, true),
        notes[1])
end)

T.finish()
