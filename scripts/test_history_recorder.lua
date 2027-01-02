-- scripts/test_history_recorder.lua
--
-- The recorder of the history: what a finished craft does to the shopping order and
-- what is kept of it, and what is kept of the auction house: its mail,
-- listings and purchases. The real order, plan, prices, recipe book, costs and save; fakes:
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
-- `missing`: the events the client is said not to know; `endsMissing`: those of how an
-- auction ends, "all" for a client without that method.
local function Setup(missing, endsMissing)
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
        "Modules/History/Crafts.lua", "Modules/History/Takes.lua", "Modules/History/Recorder.lua",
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
        StartMail = function(_, callbacks) env.mailbox = callbacks end,
        StartAuctions = function(_, callbacks) env.house = callbacks return {} end,
        StartAuctionEnds = function(_, callbacks) env.ends = callbacks return endsMissing or {} end,
        Now = function() return START + math.floor(env.clock) end,
        AuctionHouseKey = function(_, atAuctionHouse) return atAuctionHouse and env.ah or "eu-pvp Horde" end,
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
    env.ah = "eu-pvp Neutral"
    if endsMissing == "all" then addon.Client.StartAuctionEnds = nil end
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
    -- The records of one kind; env.kept(): all but those of a listing that was not kept.
    function env.of(kind)
        local list = {}
        for _, record in ipairs(env.H:Records()) do
            if record.kind == kind then list[#list + 1] = record end
        end
        return list
    end
    function env.kept()
        local list = {}
        for _, record in ipairs(env.H:Records()) do
            if record.kind ~= "unlisted" then list[#list + 1] = record end
        end
        return list
    end
    -- The mailbox: env.mails are the mails in it, as the adapter reads them. env.take(index,
    -- slot) asks for something, env.gone(index) gives the mail out and tells of it,
    -- env.inbox() tells of the inbox as it is.
    env.mails = {}
    local function Inbox()
        local mails = env.mails
        return { total = #mails, At = function(index)
            local mail, slots = mails[index], {}
            if not mail then return nil end
            for slot in pairs(mail.items) do slots[slot] = true end
            return mail.key, mail.money > 0, slots
        end }
    end
    function env.inbox() env.mailbox.onUpdate(Inbox()) end
    function env.take(index, slot)
        env.mailbox.onTake({ index = index, slot = slot, inbox = Inbox(), mail = env.mails[index] })
    end
    function env.gone(index)
        table.remove(env.mails, index)
        env.inbox()
    end
    -- One mail, all of it taken and given out; the last record.
    function env.empty(mail)
        env.mails = { mail }
        env.inbox()
        if mail.money > 0 then env.take(1, "money") end
        for slot = 1, 16 do if mail.items[slot] then env.take(1, slot) end end
        env.gone(1)
        local records = env.H:Records()
        return records[#records]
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
    T.eq("the item keeps the time it was crafted at", env.C.Of(env.H:Costs(), LEGGINGS).last, START + 100)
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
    local asked = 0
    env.addon.Client.RecipeCount = function() asked = asked + 1 return 1 end
    env.cast(133)
    env.cast(134)
    T.check("asked for once a session", env.captures == 1 and asked == 0, asked)
    -- /lp reset takes the saved books with it.
    env.addon.db.global = { characters = {} }
    env.cast(777)
    env.cast(133)
    env.advance(3)
    T.check("gone after a reset: read once more, the craft kept", env.captures == 2 and record.crafts == 2, env.captures)
    env.line = "alchemy"
    env.cast(133)
    T.eq("another profession has its own turn", env.captures, 3)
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

local function Mail(fields)
    fields.key = fields.key or fields.type .. (fields.name or "")
    fields.money, fields.items, fields.daysLeft = fields.money or 0, fields.items or {}, 29.5
    return fields
end
local function SoldMail(units, name)
    return Mail({ type = "sold", name = name or "Wild Leather Leggings", units = units or 1, bid = 14450 * (units or 1),
        cut = 722 * (units or 1), deposit = 600, money = 13728 * (units or 1) + 600 })
end
local function WonMail(item, name, stacks, bid, units)
    local items = {}
    for slot, n in ipairs(stacks) do
        items[slot] = { item = item, n = n }
    end
    return Mail({ type = "bought", name = name, units = units, bid = bid, items = items })
end

T.section("sold", function()
    local env = Setup()
    env.craft(LEGGINGS_ID, LEGGINGS)
    env.C.Buy(env.H:Costs(), LEATHER, 16, 3200)
    env.craft(LEGGINGS_ID, LEGGINGS)
    local record = env.empty(SoldMail())
    T.check("what was sold, for how much", record.kind == "sold" and record.name == "Wild Leather Leggings"
        and record.item == LEGGINGS and record.units == 1 and record.price == 14450)
    T.check("cut, deposit, and what came", record.cut == 722 and record.deposit == 600 and record.received == 14328)
    T.check("when, who, where, its days left", record.time == START + math.floor(env.clock) and record.char == "Player-1-TEST0001"
        and record.house == "eu-pvp Horde" and record.daysLeft == 29.5)
    T.check("what the first of them had cost", record.cost == 5600 + 56 + 1980 and record.costAbout == true, record.cost)
    local of = env.C.Of(env.H:Costs(), LEGGINGS)
    T.check("the second is left", of.n == 1 and of.low == 3200 + 56 + 1980)
    env.inbox()
    env.inbox()
    T.eq("seen again and again: one record", #env.H:Records(), 2)

    record = env.empty(SoldMail(3))
    T.check("more sold than recorded: no cost that would read as theirs", record.units == 3 and record.cost == nil
        and record.costAbout == nil and env.C.Of(env.H:Costs(), LEGGINGS) == nil)
    T.check("a note says it", env.noted("cost known for 1 of 3"), env.notes())
    record = env.empty(SoldMail())
    T.check("none recorded: none", record.item == LEGGINGS and record.cost == nil)

    env = Setup()
    env.C.Buy(env.H:Costs(), LEGGINGS, 2, 20000)
    record = env.empty(SoldMail(2))
    T.check("bought and sold again: what was paid, no estimate", record.cost == 20000 and record.costAbout == false, record.cost)
    env.C.Buy(env.H:Costs(), 7777, 1, 500)
    record = env.empty(SoldMail(1, "Blue Hat"))
    T.check("a name nobody knows: no item, no cost", record.item == nil and record.cost == nil and record.name == "Blue Hat")
    env.H:Add({ kind = "list", item = 7777, name = "Blue Hat" })
    record = env.empty(SoldMail(1, "Blue Hat"))
    T.check("once a listing names it: both", record.item == 7777 and record.cost == 500)

    -- A crafted one whose cost is not known: none, and not 0.
    env.C.Craft(env.H:Costs(), LEGGINGS, 1, {})
    record = env.empty(SoldMail())
    T.check("a cost that is not known: none", record.item == LEGGINGS and record.cost == nil and record.costAbout == nil
        and env.C.Of(env.H:Costs(), LEGGINGS) == nil)

    -- Without an invoice.
    env = Setup()
    env.craft(LEGGINGS_ID, LEGGINGS)
    record = env.empty(Mail({ type = "sold", name = "Wild Leather Leggings", money = 14328 }))
    T.check("no invoice: what came alone", record.received == 14328 and record.price == nil and record.cut == nil
        and record.deposit == nil and record.units == nil and record.name == "Wild Leather Leggings")
    T.check("units not known: no lot touched", record.cost == nil and env.C.Of(env.H:Costs(), LEGGINGS).n == 1)
    record = env.empty(Mail({ type = "sold", name = "Wild Leather Leggings", units = 1, money = 14328 }))
    T.check("units of the subject do", record.cost ~= nil and env.C.Of(env.H:Costs(), LEGGINGS) == nil)

    env = Setup()
    env.craft(LEGGINGS_ID, LEGGINGS)
    env.H:Add({ kind = "list", item = 999, name = "Wild Leather Leggings" })
    record = env.empty(SoldMail())
    T.check("two items of that name: the name alone, no lot touched", record.item == nil and record.cost == nil
        and record.name == "Wild Leather Leggings" and env.C.Of(env.H:Costs(), LEGGINGS).n == 1)
end)

T.section("a craft's number", function()
    -- "craft x units, ..." of a `from`; nil without one.
    local function From(from)
        if not from then return nil end
        local out = {}
        for i, part in ipairs(from) do out[i] = part.craft .. "x" .. part.n end
        return table.concat(out, ", ")
    end
    local env = Setup()
    local record = env.craft(LEGGINGS_ID, LEGGINGS)
    T.eq("a craft has one", record.id, 1)
    env.craft(LEGGINGS_ID, LEGGINGS)
    env.craft(LEGGINGS_ID, LEGGINGS)
    local lots = env.H:Costs()[LEGGINGS].lots
    T.check("three in ten minutes: one record, one number, one lot", #env.H:Records() == 1 and record.crafts == 3
        and record.id == 1 and #lots == 1 and lots[1].n == 3 and lots[1].craft == 1)
    T.eq("no number is used up by it", _G.LazyProfHistory.serial, 1)

    env = Setup()
    env.craft(LEGGINGS_ID, LEGGINGS)
    env.advance(660)
    T.eq("eleven minutes later: the next number", env.craft(LEGGINGS_ID, LEGGINGS).id, 2)
    record = env.empty(SoldMail(2))
    T.check("two sold of two sessions: both named, the cost too", From(record.from) == "1x1, 2x1"
        and record.cost == 2 * (5600 + 56 + 1980), From(record.from))
    env.advance(660)
    env.craft(LEGGINGS_ID, LEGGINGS)
    record = env.empty(SoldMail(3))
    T.check("covered in part: those that are, and no cost", From(record.from) == "3x1" and record.units == 3
        and record.cost == nil, From(record.from))
    T.eq("none covered: none named", env.empty(SoldMail()).from, nil)

    -- A hide he made goes into the leggings.
    env = Setup()
    env.craft(HIDE_ID, HIDE)
    env.craft(HIDE_ID, HIDE)
    env.advance(400)
    record = env.craft(LEGGINGS_ID, LEGGINGS)
    local parts = record.spent.parts
    T.check("a made material says its craft", record.id == 2 and parts[3].item == HIDE and From(parts[3].from) == "1x2",
        From(parts[3].from))
    T.eq("a bought one does not", parts[1].from, nil)
    env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("still there after a craft of bought ones", record.crafts == 2 and parts[3].n == 4 and From(parts[3].from) == "1x2")
    env.advance(300)
    env.craft(HIDE_ID, HIDE)
    env.craft(HIDE_ID, HIDE)
    env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("hides of a later session are added", record.crafts == 3 and From(parts[3].from) == "1x2, 3x2", From(parts[3].from))
    env.craft(HIDE_ID, HIDE)
    env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("one more of the same: its units go up", record.crafts == 4 and From(parts[3].from) == "1x2, 3x3", From(parts[3].from))

    -- Bought first, made later.
    env = Setup()
    record = env.craft(LEGGINGS_ID, LEGGINGS)
    env.craft(HIDE_ID, HIDE)
    env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("made ones after bought ones: named", record.crafts == 2 and From(record.spent.parts[3].from) == "2x1",
        From(record.spent.parts[3].from))

    -- A record from before crafts had numbers, which still goes on after the reload.
    env = Setup()
    env.craft(LEGGINGS_ID, LEGGINGS)
    local save, clock = _G.LazyProfHistory, env.clock
    save.serial, save.records[1].id, save.costs["eu-pvp Horde"][LEGGINGS].lots[1].craft = nil, nil, nil
    env = Setup()
    env.clock = clock
    _G.LazyProfHistory = save
    env.H:Open()
    record = env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("one without a number gets it when it goes on", #save.records == 1 and record.crafts == 2 and record.id == 1)
    T.eq("its old unit stays without", From(env.empty(SoldMail(2)).from), "1x1")

    for name, from in pairs({ text = "x", ["no units"] = { { craft = 1 } }, ["no craft"] = { { n = 1 } }, ["no part"] = { 5 } }) do
        env = Setup()
        env.craft(LEGGINGS_ID, LEGGINGS)
        save, clock = _G.LazyProfHistory, env.clock
        save.records[1].spent.parts[3].from = from
        env = Setup()
        env.clock = clock
        _G.LazyProfHistory = save
        env.H:Open()
        env.craft(HIDE_ID, HIDE)
        record = env.craft(LEGGINGS_ID, LEGGINGS)
        T.check("damaged, " .. name .. ": a record of its own", #save.records == 3 and record.crafts == 1
            and not env.noted("failed"), env.notes())
    end
end)

T.section("a record changed in place is told", function()
    local env = Setup()
    local last
    local function Moved()
        local before = last
        last = env.H:Stamp()
        return last ~= before
    end
    env.craft(LEGGINGS_ID, LEGGINGS)
    Moved()
    env.craft(LEGGINGS_ID, LEGGINGS)
    T.check("a craft put to the one before", #env.H:Records() == 1 and Moved())
    env.empty(WonMail(LEATHER, "Thick Leather", { 20 }, 6000, 20))
    Moved()
    env.empty(WonMail(LEATHER, "Thick Leather", { 20 }, 6000, 20))
    T.check("a purchase put to the one before", #env.H:Records() == 2 and Moved())

    local post = { item = LEGGINGS, name = "Wild Leather Leggings", units = 3, price = 14450, duration = 2, several = true }
    env.house.onPost(post)
    env.house.onCreated(1)
    Moved()
    env.house.onRow(2, 3)
    T.check("the units of a row counted", env.H:Records()[3].units == 2 and Moved())
    env.house.onPost(post)
    T.check("a row another one cut short", env.H:Records()[3].units == nil and Moved())

    env = Setup()
    env.house.onPost(post)
    env.house.onCreated(1)
    Moved()
    env.house.onRowStopped()
    T.check("a row that stopped", env.H:Records()[1].units == nil and Moved())
    env.house.onAsked()
    T.check("nothing changed: nothing told", not Moved())
end)

T.section("bought", function()
    local env = Setup()
    env.order(50)
    local order = env.addon.ProfitOrder:Get(LW)
    local max = env.addon.ProfitPlan.Maxes(order.picks)[LEATHER].max
    local record = env.empty(WonMail(LEATHER, "Thick Leather", { 20 }, 6000, 20))
    T.check("what was bought, for how much", record.kind == "buy" and record.item == LEATHER and record.name == "Thick Leather"
        and record.units == 20 and record.paid == 6000)
    T.check("his max price", max and record.max == max, record.max)
    local bought = env.H:Costs()[LEATHER].bought
    T.check("it counts for the crafts", bought.n == 20 and bought.copper == 6000)

    -- Ten stacks at one price, each in a mail of its own.
    env = Setup()
    for i = 1, 10 do env.mails[i] = WonMail(LEATHER, "Thick Leather", { 20 }, 6000, 20) end
    env.inbox()
    for _ = 1, 10 do
        env.take(1, 1)
        env.gone(1)
        env.advance(30)
    end
    local records = env.H:Records()
    T.check("ten stacks: one record", #records == 1 and records[1].units == 200 and records[1].paid == 60000, #records)
    T.check("from the first to the last", records[1].last == records[1].time + 270)
    T.eq("no order: no max", records[1].max, nil)
    T.eq("all of them count", env.H:Costs()[LEATHER].bought.n, 200)

    -- Fifty of fifty prices: the saved records are gone through once, not each time.
    env = Setup()
    local reads, all = 0, env.H.Records
    env.H.Records = function(...) reads = reads + 1 return all(...) end
    for i = 1, 50 do
        env.mails = { WonMail(LEATHER, "Thick Leather", { 20 }, 6000 + i, 20) }
        env.take(1, 1)
        env.gone(1)
    end
    env.H.Records = all
    T.check("fifty prices: fifty records", #env.H:Records() == 50 and reads <= 1, reads)
    -- One that goes on for longer than ten minutes, with other mail in between.
    env = Setup()
    local long = env.empty(WonMail(LEATHER, "Thick Leather", { 20 }, 6000, 20))
    env.empty(Mail({ type = "expired", name = "Thick Leather", items = { [1] = { item = LEATHER, n = 1 } } }))
    for _ = 1, 3 do
        env.advance(500)
        env.empty(WonMail(LEATHER, "Thick Leather", { 20 }, 6000, 20))
    end
    T.check("25 minutes, never ten between two: one", #env.H:Records() == 2 and long.units == 80, long.units)

    -- Ten stacks in one mail, some of it taken later.
    env = Setup()
    env.mails = { WonMail(LEATHER, "Thick Leather", { 20, 20, 5 }, 9000, 45) }
    env.inbox()
    env.take(1, 3)
    env.mails = { WonMail(LEATHER, "Thick Leather", { 20, 20 }, 9000, 45) }
    env.inbox()
    record = env.H:Records()[1]
    T.check("one stack of three: its share of the price", record.units == 5 and record.paid == 1000, record.paid)
    env.take(1, 1)
    env.take(1, 2)
    env.gone(1)
    T.check("the rest: the whole price, once", #env.H:Records() == 1 and record.units == 45
        and math.abs(record.paid - 9000) < 0.001)

    -- What does not belong together.
    local other = env.empty(WonMail(LEATHER, "Thick Leather", { 20 }, 5000, 20))
    T.check("another price: another record", other ~= record and other.units == 20)
    env.empty(WonMail(SALT, "Refined Deeprock Salt", { 1 }, 279, 1))
    T.eq("another item too", #env.H:Records(), 3)
    env.empty(WonMail(LEATHER, "Thick Leather", { 20 }, 5000, 20))
    T.check("which does not part the first", #env.H:Records() == 3 and other.units == 40)
    env.advance(660)
    env.empty(WonMail(LEATHER, "Thick Leather", { 20 }, 5000, 20))
    T.eq("eleven minutes later: another", #env.H:Records(), 4)

    -- After a reload the save is all there is; a damaged one is left alone.
    for _, damaged in ipairs({ false, true }) do
        env = Setup()
        env.empty(WonMail(LEATHER, "Thick Leather", { 20 }, 5000, 20))
        local save, clock = _G.LazyProfHistory, env.clock
        if damaged then save.records[1].units = "many" end
        env = Setup()
        env.clock = clock
        _G.LazyProfHistory = save
        env.H:Open()
        env.empty(WonMail(LEATHER, "Thick Leather", { 20 }, 5000, 20))
        T.check(damaged and "a damaged record: a new one" or "a reload in between: still one",
            #save.records == (damaged and 2 or 1) and save.records[#save.records].units == (damaged and 20 or 40)
            and not env.noted("failed"), env.notes())
    end

    -- A price that is not known.
    for name, mail in pairs({
        ["no invoice"] = WonMail(LEATHER, "Thick Leather", { 20 }),
        ["no number of units"] = WonMail(LEATHER, "Thick Leather", { 20 }, 6000),
        ["fewer units than are there"] = WonMail(LEATHER, "Thick Leather", { 20 }, 6000, 5),
        ["a price of nothing"] = WonMail(LEATHER, "Thick Leather", { 20 }, 0, 20),
    }) do
        env = Setup()
        record = env.empty(mail)
        T.check(name .. ": bought, no price, no cost", record.units == 20 and record.paid == nil
            and env.H:Costs()[LEATHER] == nil)
        env.empty(mail)
        T.eq(name .. ": not put together", #env.H:Records(), 2)
    end
end)

T.section("the max price of a purchase", function()
    local env = Setup()
    env.order(50)
    -- The same leather in an order of another profession, at another max.
    local other = env.addon.ProfitOrder:Get(LW).picks[1]
    other.plan.nodes[1].max = 100
    assert(env.addon.ProfitOrder:Add("tailoring", other))
    T.eq("the lowest of all his orders", env.empty(WonMail(LEATHER, "Thick Leather", { 1 }, 300, 1)).max, 100)
    env.empty(WonMail(LEATHER, "Thick Leather", { 1 }, 300, 1))
    T.eq("the same max: one record", #env.H:Records(), 1)
    env.addon.ProfitOrder:Remove("tailoring", LEGGINGS_ID)
    local later = env.empty(WonMail(LEATHER, "Thick Leather", { 1 }, 300, 1))
    T.check("another max since: a record of its own", #env.H:Records() == 2 and later.max and later.max ~= 100, later.max)
    assert(env.addon.ProfitOrder:Add("tailoring", other))
    for _ = 1, 50 do env.addon.ProfitOrder:CountCraft(LEGGINGS_ID) end
    for _ = 1, 50 do env.addon.ProfitOrder:Remove(LW, LEGGINGS_ID) end
    env.addon.ProfitOrder:SetCount("tailoring", LEGGINGS_ID, 1)
    env.addon.ProfitOrder:CountCraft(LEGGINGS_ID)
    T.eq("a finished recipe has none", env.addon.ProfitOrder:Left("tailoring"), 0)
    T.eq("so the purchase has none", env.empty(WonMail(LEATHER, "Thick Leather", { 1 }, 299, 1)).max, nil)
end)

T.section("expired and cancelled", function()
    local env = Setup()
    env.craft(LEGGINGS_ID, LEGGINGS)
    for i, kind in ipairs({ "expired", "cancelled" }) do
        local record = env.empty(Mail({ type = kind, name = "Thick Leather", units = 20, items = { [1] = { item = LEATHER, n = 20 } } }))
        T.check(kind .. ": item and units", #env.H:Records() == 1 + i and record.kind == kind and record.item == LEATHER
            and record.units == 20 and record.name == "Thick Leather" and record.daysLeft == 29.5 and record.price == nil)
    end
    T.eq("no lot is touched", env.C.Of(env.H:Costs(), LEGGINGS).n, 1)

    env = Setup()
    for i = 1, 10 do env.mails[i] = Mail({ type = "expired", name = "Thick Leather", items = { [1] = { item = LEATHER, n = 1 } } }) end
    env.inbox()
    for _ = 1, 10 do
        env.take(1, 1)
        env.gone(1)
    end
    T.eq("ten equal ones: ten", #env.H:Records(), 10)
end)

T.section("what the mailbox did", function()
    local env = Setup()
    T.eq("nothing asked for", env.R:Mailbox(), nil)
    env.mails = { SoldMail(), SoldMail() }
    env.inbox()
    env.take(1, "money")
    env.gone(1)
    env.mailbox.onSucceeded()
    env.take(1, "money")
    env.take(1, "money")
    T.eq("one done, one asked for twice", env.R:Mailbox(), "mailbox this session: asked for 3 things, 1 of them again; shown as taken 1; "
        .. "the inbox changed 2 times; the game said done 1, refused 0, closed 0; still waiting 1: mail (sold, Wild Leather Leggings, money)")
    env.mailbox.onFailed()
    env.mailbox.onClosed()
    T.check("refused, then closed", env.R:Mailbox():find("refused 1, closed 1; still waiting 0$"), env.R:Mailbox())
end)

-- The game refuses what is asked for while another request is under way, and does not
-- say which it was: what it is just giving out must not be forgotten for that.
T.section("one refused, the others given", function()
    local env = Setup()
    env.mails = { SoldMail(), Mail({ type = "expired", name = "Thick Leather", items = { [1] = { item = LEATHER, n = 20 } } }) }
    env.inbox()
    env.take(1, "money")
    env.take(2, 1)
    env.mailbox.onFailed()
    env.gone(1)
    T.eq("the one that was given is recorded", #env.H:Records(), 1)
    env.take(1, 1)
    env.gone(1)
    T.eq("the refused one too, once it is given", #env.H:Records(), 2)
end)

-- An addon that empties the mailbox can ask for the next mail when the game says "done",
-- before the inbox update is told. An equal mail stands in the place of the one given out.
T.section("equal mails asked for ahead of the inbox update", function()
    for _, count in ipairs({ 2, 3, 6 }) do
        local env = Setup()
        for i = 1, count do
            env.mails[i] = Mail({ type = "expired", name = "Thick Leather", items = { [1] = { item = LEATHER, n = 1 } } })
        end
        env.inbox()
        env.take(1, 1)
        for _ = 2, count do
            table.remove(env.mails, 1)   -- given out, and nothing told yet
            env.take(1, 1)
            env.inbox()
        end
        env.gone(1)
        T.eq(count .. " equal ones: each recorded once", #env.H:Records(), count)
        T.eq(count .. ": none counts as asked for twice", env.R:Mailbox():match("things, (%d+) of them again"), "0")
    end

    local env = Setup()
    env.mails = { SoldMail(), SoldMail() }
    env.inbox()
    env.take(1, "money")
    env.take(1, "money")
    T.eq("asked for twice and nothing given out: none", #env.H:Records(), 0)
    env.gone(1)
    T.eq("one given out: one", #env.H:Records(), 1)
    env.gone(1)
    T.eq("the other went without being asked for: none", #env.H:Records(), 1)
end)

-- As the game's own "Open all" does it (a visit logged on 2 January 2027: 6 of 14 mails lost). A
-- mail stays in its place when it is emptied and goes a moment later; the next one is asked for
-- in between, and moves up by one before it is emptied.
-- The game does not say that the mailbox was closed. A take it refused must not count by the
-- first look at the inbox of the next visit, which can show a mail before it is all there.
T.section("the mailbox opened again", function()
    local env = Setup()
    local sale = SoldMail()
    env.mails = { sale, SoldMail(3) }
    env.take(1, "money")
    env.mailbox.onFailed()
    env.mailbox.onOpened()
    env.mails = {}
    env.inbox()
    T.eq("what waited then does not count", #env.H:Records(), 0)
    env.mails = { sale, SoldMail(3) }
    env.inbox()
    env.take(1, "money")
    env.gone(1)
    env.inbox()
    T.eq("asked for again and given: once", #env.H:Records(), 1)

    env = Setup()
    env.mails = { SoldMail() }
    env.take(1, "money")
    env.gone(1)
    env.inbox()
    env.mailbox.onOpened()
    T.eq("what was given before stays", #env.H:Records(), 1)
end)

T.section("the emptied mail goes after the next one was asked for", function()
    local function Expired(name, item, stacks)
        local items = {}
        for slot, n in ipairs(stacks) do items[slot] = { item = item, n = n } end
        return Mail({ type = "expired", name = name, items = items })
    end
    local function Inbox()
        return { SoldMail(2), SoldMail(), SoldMail(3), SoldMail(), Expired("Scale", 15410, { 8 }), Expired("Worn", 8165, { 20, 4 }),
            Expired("Air", 7082, { 11 }), Expired("Fire", 7078, { 2 }), Expired("Cover", 277044, { 1 }), Expired("Cover", 277044, { 1 }),
            Expired("Cover", 277044, { 1 }), Expired("Spaulders", 277043, { 1 }), Expired("Spaulders", 277043, { 1 }),
            Expired("Spaulders", 277043, { 1 }) }
    end
    -- late(n): whether the emptied mail in front is still there when the n-th thing is asked for.
    local function Visit(late)
        local env = Setup()
        env.mails = Inbox()
        env.inbox()
        local asked = 0
        while env.mails[1] do
            local index = 1
            local function Empty(mail) return mail.money == 0 and next(mail.items) == nil end
            if Empty(env.mails[1]) then
                asked = asked + 1
                if late(asked) and env.mails[2] then index = 2 else env.gone(1) end
            end
            local mail = env.mails[index]
            if mail then
                local emptied = { items = {} }   -- (the recorder keeps the mail as it was when asked for)
                for key, value in pairs(mail) do if key ~= "items" then emptied[key] = value end end
                for slot, value in pairs(mail.items) do emptied.items[slot] = value end
                local slot = mail.money > 0 and "money" or #mail.items
                env.take(index, slot)
                if index == 2 then env.gone(1) index = 1 end
                if slot == "money" then emptied.money = 0 else emptied.items[slot] = nil end
                env.mails[index] = emptied
                env.inbox()
            end
        end
        return env
    end
    for name, late in pairs({ always = function() return true end, never = function() return false end,
                              ["every second"] = function(n) return n % 2 == 0 end, ["every third"] = function(n) return n % 3 == 0 end }) do
        local env = Visit(late)
        T.eq(name .. ": every thing is recorded, once", #env.H:Records(), 15)
        T.check(name .. ": nothing waits any more", env.R:Mailbox():find("still waiting 0$"), env.R:Mailbox())
    end
end)

T.section("a take that is no record", function()
    local env = Setup()
    env.mails = { SoldMail() }
    env.inbox()
    env.take(1, "money")
    T.eq("asked for: nothing yet", #env.H:Records(), 0)
    env.take(1, "money")
    T.check("asked for twice: noted", env.noted("asked for already"), env.notes())
    env.mailbox.onFailed()
    env.inbox()
    T.check("refused: none, and noted", #env.H:Records() == 0 and env.noted("the game refused a take; 1 still waits"), env.notes())
    env.take(1, "money")
    env.gone(1)
    T.eq("again, and given: one", #env.H:Records(), 1)
    T.check("noted with its values", env.noted("14450") and env.noted("recorded"), env.notes())
    T.check("no invoice: no count to note", not env.noted("count "), env.notes())
    local single = SoldMail()
    single.invoice = true
    env.empty(single)
    T.check("the count as the invoice gives it is noted", env.noted("count nil"), env.notes())
    single = SoldMail(3)
    single.invoice, single.count = true, 3
    env.empty(single)
    T.check("also one that is there", env.noted("count 3"), env.notes())
    env = Setup()
    env.mails = { SoldMail() }
    env.take(1, "money")
    env.gone(1)

    env.mails = { SoldMail() }
    env.take(1, "money")
    env.mailbox.onClosed()
    T.check("the mailbox closed before: none", #env.H:Records() == 1 and env.noted("closed"), env.notes())
    env.take(1, "money")
    env.advance(31)
    env.gone(1)
    T.check("thirty seconds without an answer: none", #env.H:Records() == 1 and env.noted("no answer"), env.notes())

    -- An attachment in a sale, money in a purchase: not what these mails are for.
    env = Setup()
    local sold, won = SoldMail(), WonMail(LEATHER, "Thick Leather", { 20 }, 6000, 20)
    sold.items = { [1] = { item = LEATHER, n = 1 } }
    won.money = 5
    env.empty(sold)
    env.empty(won)
    T.check("one record each", #env.H:Records() == 2 and env.noted("not recorded"), env.notes())

    env = Setup()
    env.mailbox.onSkip("no invoice")
    local before = #env.R:Notes()
    env.mailbox.onSkip("no invoice")
    T.check("what is no take is noted, once in a row", env.noted("no invoice") and #env.R:Notes() == before)

    env = Setup()
    _G.LazyProfHistory = { version = 99 }
    env.H:Open()
    env.empty(SoldMail())
    T.check("a history of a newer version: nothing, and a note", _G.LazyProfHistory.records == nil and env.noted("newer version"))

    -- One that fails stops neither the next nor the client.
    env = Setup()
    local leave = env.C.Leave
    env.craft(LEGGINGS_ID, LEGGINGS)
    env.C.Leave = function() error("boom") end
    T.check("a failure raises nothing, and is noted", pcall(env.empty, SoldMail()) and env.noted("boom"), env.notes())
    env.C.Leave = leave
    T.check("the next is kept", env.empty(SoldMail()).kind == "sold")
end)

T.section("no name of another player", function()
    local env = Setup()
    local mail = SoldMail()
    mail.key = "Auction successful\nBuyerella\nseller"
    env.empty(mail)
    local found = env.notes():find("Buyerella") ~= nil
    for _, value in pairs(env.H:Records()[1]) do found = found or tostring(value):find("Buyerella") ~= nil end
    T.check("in no record and no note", not found, env.notes())
end)

---------------------------------------------------------------------------
T.section("listed", function()
    local function Post(fields)
        local post = { item = LEGGINGS, name = "Wild Leather Leggings", units = 1, price = 14450, duration = 2, deposit = 600 }
        for key, value in pairs(fields or {}) do post[key] = value end
        return post
    end
    local env = Setup()
    env.house.onPost(Post({ units = 3, bid = 12000 }))
    T.eq("posted: nothing yet", #env.kept(), 0)
    env.house.onCreated(77)
    local record = env.kept()[1]
    T.check("created: which, how many", #env.kept() == 1 and record.kind == "list" and record.item == LEGGINGS
        and record.name == "Wild Leather Leggings" and record.units == 3)
    T.check("prices, how long, deposit, auction", record.price == 14450 and record.bid == 12000 and record.duration == 2
        and record.deposit == 600 and record.auction == 77)
    T.check("when, who, where", record.time == START + 100 and record.char == "Player-1-TEST0001" and record.house == "eu-pvp Horde")
    T.check("noted", env.noted("price 14450") and env.noted("auction 77"), env.notes())
    env.house.onCreated(78)
    T.check("created without a post: none, and noted", #env.kept() == 1 and env.noted("auction 78 not recorded"), env.notes())
    T.eq("its item is known by its name now", env.H:Id("Wild Leather Leggings"), LEGGINGS)

    env.house.onPost(Post())
    env.advance(40)
    env.house.onPost(Post())
    env.house.onCreated(79)
    T.check("asked back, confirmed late: one", #env.kept() == 2 and env.kept()[2].auction == 79)
    T.check("the first call is not told as a listing that was lost", not env.noted("another was posted"), env.notes())

    env.house.onPost(Post({ price = 100 }))
    env.house.onAsked()
    env.house.onPost(Post({ item = LEATHER, name = "Thick Leather", units = 20, price = 350 }))
    env.house.onCreated(80)
    env.house.onCreated(81)
    record = env.kept()[3]
    T.check("declined, then another: that one alone, at its price", #env.kept() == 3 and record.item == LEATHER
        and record.units == 20 and record.price == 350 and record.auction == 80)
    T.check("the declined one is noted", env.noted("asked back"), env.notes())

    env.house.onPost(Post())
    env.house.onPost(nil, "no item there")
    env.house.onCreated(82)
    T.check("a post that cannot be read counts too: none", #env.kept() == 3 and env.noted("no item there"), env.notes())
    env.advance(31)
    env.house.onPost(Post())
    env.advance(30)
    env.house.onCreated(83)
    T.eq("thirty seconds: still", #env.kept(), 4)
    env.house.onPost(Post())
    env.advance(30.5)
    env.house.onCreated(84)
    T.check("longer: none", #env.kept() == 4 and env.noted("auction 84 not recorded"), env.notes())
    env.house.onCreated(85)
    T.eq("and it is gone", #env.kept(), 4)

    local bid = Post({ bid = 12000 })
    bid.price, bid.deposit, bid.name = nil, nil, nil
    env.house.onPost(bid)
    env.house.onCreated(nil)
    record = env.kept()[5]
    T.check("a bid only: no price; what is not known is absent", record.bid == 12000 and record.price == nil
        and record.deposit == nil and record.auction == nil and record.name == nil)

    env = Setup()
    _G.LazyProfHistory = { version = 99 }
    env.H:Open()
    env.house.onPost(Post())
    env.house.onCreated(86)
    T.check("a history of a newer version: nothing, and a note", _G.LazyProfHistory.records == nil and env.noted("newer version"))
    env = Setup()
    env.H.Add = function() error("boom") end
    env.house.onPost(Post())
    T.check("a failure raises nothing, and is noted", pcall(env.house.onCreated, 87) and env.noted("boom"), env.notes())
end)

T.section("posts and their answers", function()
    local A = { item = LEGGINGS, name = "Wild Leather Leggings", units = 1, price = 14450, duration = 2 }
    local B = { item = LEATHER, name = "Thick Leather", units = 20, price = 350, duration = 2 }
    local C = { item = SALT, name = "Refined Deeprock Salt", units = 3, price = 279, duration = 2 }
    local function Records(env)
        local list = {}
        for _, record in ipairs(env.kept()) do
            list[#list + 1] = record.item .. "x" .. tostring(record.units) .. "@" .. tostring(record.auction)
        end
        return table.concat(list, " ")
    end
    local env, house
    local function New() env = Setup() house = env.house end

    New()
    house.onPost(A)
    house.onPost(B)
    house.onAsked()
    house.onCreated(501)
    T.check("A on its way, B asked and declined: nothing is made up", Records(env) == "" and not env.noted("failed"), Records(env))
    env.advance(1)
    New()
    house.onPost(A)
    env.advance(1)
    house.onPost(B)
    house.onCreated(501)
    T.check("A on its way, B posted: which was it?", Records(env) == "" and env.noted("auction 501 not recorded"), env.notes())
    house.onPost(C)
    house.onCreated(502)
    T.eq("nor is the answer to B taken for C's", Records(env), "")
    house.onCreated(503)
    house.onPost(A)
    house.onCreated(504)
    T.eq("all answered: the next is sure again", Records(env), "8212x1@504")

    New()
    house.onPost(A)
    house.onRefused()
    house.onPost(B)
    house.onCreated(505)
    T.check("A refused, B created: B alone", Records(env) == "4304x20@505" and env.noted("refused"), Records(env))
    New()
    house.onPost(A)
    house.onCreated(506)
    house.onPost(B)
    house.onCreated(507)
    T.eq("A created, B created: both", Records(env), "8212x1@506 4304x20@507")
    New()
    house.onPost(A)
    house.onPost(A)
    house.onCreated(508)
    house.onCreated(509)
    T.eq("the same one twice: two, nothing to mix up", Records(env), "8212x1@508 8212x1@509")
    New()
    house.onPost(A)
    env.advance(31)
    house.onPost(B)
    house.onCreated(510)
    T.check("no answer for thirty seconds: B alone, A noted", Records(env) == "4304x20@510" and env.noted("no answer"), env.notes())

    -- The question can come out of the posting call itself, before the call is told of.
    New()
    house.onAsked()
    house.onPost(A)
    env.advance(1)
    house.onPost(B)
    house.onCreated(511)
    T.eq("asked within the call, declined, then B", Records(env), "4304x20@511")
    New()
    house.onAsked()
    house.onPost(A)
    env.advance(1)
    house.onPost(A)
    house.onCreated(512)
    T.eq("asked within the call, confirmed: one", Records(env), "8212x1@512")
    New()
    house.onPost(A)
    env.advance(1)
    house.onAsked()
    house.onPost(B)
    house.onCreated(513)
    T.eq("the same with A on its way: nothing is made up", Records(env), "")

    -- Several units of an item that does not stack: an auction for each.
    local Row = { item = LEGGINGS, name = "Wild Leather Leggings", units = 3, price = 14450, duration = 2, several = true }
    for name, countFirst in pairs({ ["created, then counted"] = false, ["counted, then created"] = true }) do
        New()
        house.onPost(Row)
        for i = 1, 3 do
            if countFirst then house.onRow(i, 3) end
            house.onCreated(600 + i)
            if not countFirst then house.onRow(i, 3) end
            env.advance(20)
        end
        house.onPost(B)
        house.onCreated(700)
        T.eq(name .. ": one record of all, the next is sure", Records(env), "8212x3@601 4304x20@700")
        New()
        house.onPost(Row)
        if countFirst then house.onRow(1, 3) end
        house.onCreated(601)
        if not countFirst then house.onRow(1, 3) end
        house.onRowStopped()
        T.eq(name .. ", stopped: as many as were created", Records(env), "8212x1@601")
        house.onPost(B)
        house.onCreated(700)
        T.eq(name .. ", stopped: the next is sure", Records(env), "8212x1@601 4304x20@700")
    end
    New()
    house.onPost(Row)
    house.onCreated(601)
    house.onRow(1, 3)
    house.onPost(B)
    house.onCreated(602)
    house.onCreated(603)
    house.onCreated(604)
    T.eq("a post while the row goes on: not recorded", Records(env), "8212x1@601")
    New()
    house.onPost(Row)
    house.onCreated(601)
    house.onRow(1, 3)
    house.onPost({ item = SALT, name = "Refined Deeprock Salt", units = 3, price = 279, duration = 2, several = true })
    house.onRow(2, 3)
    house.onCreated(602)
    house.onRow(3, 3)
    house.onCreated(603)
    house.onCreated(604)
    T.eq("a row within a row: whose count it is is not known", Records(env), "8212xnil@601")
    New()
    house.onPost(Row)
    house.onCreated(601)
    for i = 1, 3 do house.onRow(i, 3) end
    T.eq("created told once for the row: all of it", Records(env), "8212x3@601")
    env.advance(1)
    house.onPost(B)
    house.onCreated(700)
    T.eq("counted to its end: the next is sure", Records(env), "8212x3@601 4304x20@700")
    New()
    house.onPost(Row)
    house.onCreated(601)
    env.advance(5)
    house.onPost(B)
    house.onCreated(700)
    T.eq("a row nobody counts: another could still come", Records(env), "8212x3@601")
    New()
    house.onPost(Row)
    house.onCreated(601)
    house.onRowStopped()
    T.eq("stopped without a count: units not known", Records(env), "8212xnil@601")
    New()
    house.onPost(Row)
    house.onRowStopped()
    house.onPost(B)
    house.onCreated(700)
    T.eq("stopped before the first: B alone", Records(env), "4304x20@700")
    house.onRow(2, 7)
    house.onRowStopped()
    T.check("a row nobody knows of changes nothing", Records(env) == "4304x20@700" and not env.noted("failed"), env.notes())
end)

T.section("one answer that never comes, and posting goes on", function()
    local env, house, start
    local function New() env = Setup() house = env.house start = env.clock end
    -- n different posts, one every `gap` seconds, each created after `lag`. Returns how many
    -- were recorded, how many of them with another's auction, and when the first missing one
    -- after the last loss was posted: seconds from the start.
    local function Go(n, gap, lag)
        local events, base = {}, env.clock
        for i = 1, n do
            events[#events + 1] = { at = base + i * gap, i = i }
            events[#events + 1] = { at = base + i * gap + lag, i = i, created = true }
        end
        table.sort(events, function(a, b)
            if a.at ~= b.at then return a.at < b.at end
            return a.i < b.i
        end)
        for _, event in ipairs(events) do
            env.advance(event.at - env.clock)
            if event.created then house.onCreated(1000 + event.i)
            else house.onPost({ item = LEATHER, name = "Thick Leather", units = 1, price = event.i, duration = 2 }) end
        end
        local got, wrong, lost = {}, 0, 0
        for _, record in ipairs(env.kept()) do
            if record.item == LEATHER then
                got[record.price] = true
                if record.auction ~= 1000 + record.price then wrong = wrong + 1 end
            end
        end
        local count = 0
        for i = 1, n do
            if got[i] then count = count + 1 else lost = base + i * gap - start end
        end
        return count, wrong, lost
    end
    local A = { item = LEGGINGS, name = "Wild Leather Leggings", units = 1, price = 14450, duration = 2 }
    local Row = { item = LEGGINGS, name = "Wild Leather Leggings", units = 3, price = 14450, duration = 2, several = true }

    New()
    house.onPost(A)
    local count, wrong, lost = Go(20, 5, 1)
    T.check("a post without an answer: the rest from thirty seconds on", count >= 15 and wrong == 0 and lost < 30,
        count .. " recorded, " .. wrong .. " wrong, last lost at " .. lost)
    for _, gap in ipairs({ 5, 20 }) do
        New()
        house.onPost(Row)
        house.onCreated(1)
        for i = 1, 3 do house.onRow(i, 3) end
        count, wrong = Go(20, gap, 1)
        T.check("a row counted to its end, created told once, " .. gap .. " s apart: all", count == 20 and wrong == 0, count .. "")
        New()
        house.onPost(Row)
        house.onCreated(1)
        count, wrong, lost = Go(20, gap, 1)
        T.check("a row that is not counted, " .. gap .. " s apart: the rest from thirty seconds on",
            count >= 14 and wrong == 0 and lost < 30, count .. ", " .. lost)
    end
    New()
    house.onPost(nil, "no item there")
    house.onCreated(1)
    count, wrong, lost = Go(20, 5, 1)
    T.check("one that cannot be read, answered: the rest", count >= 19 and wrong == 0, count .. ", " .. lost)
    New()
    house.onPost(nil, "no item there")
    count, wrong, lost = Go(20, 5, 1)
    T.check("and not answered: from thirty seconds on", count >= 15 and wrong == 0 and lost < 30, count .. ", " .. lost)
    New()
    house.onPost(A)
    house.onAsked()
    count, wrong = Go(20, 5, 1)
    T.check("one declined: all", count == 20 and wrong == 0, count .. "")

    -- Every answer comes after the next post: looks alike, but the answers are all others'.
    for _, lag in ipairs({ 1.5, 2.5, 3.5 }) do
        New()
        count, wrong = Go(60, 1, lag)
        T.check("answers " .. lag .. " s late, a post a second: none with another's auction", wrong == 0, wrong .. " of " .. count)
        house.onPost(A)
        house.onCreated(2)
        local records = env.kept()
        T.check("all answered: the next is sure", #records == count + 1 and records[#records].auction == 2, #records .. "")
    end
    -- Two posts made during a row, their answers late: the question to one of them does not
    -- end the waiting for the other's.
    New()
    local function Thick(price) return { item = LEATHER, name = "Thick Leather", units = 1, price = price, duration = 2 } end
    house.onPost(Row)
    house.onPost(A)
    house.onCreated(1)
    house.onRow(1, 3)
    house.onPost(Thick(5))
    for i = 2, 3 do
        house.onCreated(i)
        house.onRow(i, 3)
    end
    env.advance(0.2)
    house.onAsked()
    env.advance(0.2)
    house.onPost(Thick(6))
    house.onCreated(4)
    T.eq("two answers missing, one a question: the other is not taken for the next post's", #env.kept(), 0)
    New()
    house.onPost(Row)
    house.onPost(A)
    house.onCreated(1)
    house.onRowStopped()
    env.advance(1)
    house.onPost(Thick(6))
    house.onCreated(2)
    T.eq("nor does the end of the row", #env.kept(), 0)
    -- The question to a later post does not take away the one on its way.
    New()
    house.onPost(A)
    env.advance(1)
    house.onAsked()
    house.onPost(Row)
    house.onPost({ item = LEATHER, name = "Thick Leather", units = 1, price = 5, duration = 2 })
    house.onCreated(3)
    T.eq("its late answer is not taken for the next post's", #env.kept(), 0)
end)

---------------------------------------------------------------------------
-- What of the auction house is kept beside that.
local ME = "Player-1-TEST0001"
local ROW = { item = LEGGINGS, name = "Wild Leather Leggings", units = 3, price = 14450, duration = 2, deposit = 1800, several = true }
local ONE = { item = LEGGINGS, name = "Wild Leather Leggings", units = 1, price = 14450, duration = 2 }
local OTHER = { item = LEATHER, name = "Thick Leather", units = 20, price = 350, duration = 2 }

-- The value as text, the keys in order: { a = 1 } and { a = 1 } read the same.
local function Text(value)
    if type(value) ~= "table" then return tostring(value) end
    local keys, parts = {}, {}
    for key in pairs(value) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b)
        if type(a) == type(b) then return a < b end
        return type(a) == "number"
    end)
    for _, key in ipairs(keys) do parts[#parts + 1] = tostring(key) .. "=" .. Text(value[key]) end
    return "{" .. table.concat(parts, ",") .. "}"
end
-- The record without when, who and where.
local function Facts(record)
    local facts = Copy(record)
    if facts then facts.time, facts.char, facts.house = nil, nil, nil end
    return Text(facts)
end

-- The same save in a new session.
local function Reload(env)
    local save, clock = _G.LazyProfHistory, env.clock
    env = Setup()
    env.clock, _G.LazyProfHistory = clock, save
    env.H:Open()
    return env
end

T.section("a row keeps every number", function()
    local env = Setup()
    env.house.onPost(ROW)
    env.house.onCreated(501)
    local stamp = env.H:Stamp()
    env.house.onCreated(502)
    T.check("a number added is a change of the records", env.H:Stamp() ~= stamp)
    env.house.onCreated(503)
    local record = env.of("list")[1]
    T.eq("one record", #env.H:Records(), 1)
    T.eq("all three, in order", Text(record.auctions), "{1=501,2=502,3=503}")
    T.eq("the first stands alone too", record.auction, 501)
    T.check("the auctioneer's house beside his own", record.ah == "eu-pvp Neutral" and record.house == "eu-pvp Horde", record.ah)
    T.check("the auction price of then, as a craft has it", record.listing == 14450 and record.listingDays == 0)

    env = Setup()
    env.age[LEGGINGS] = 2
    env.house.onPost(ONE)
    env.ah = "eu-pvp Horde"
    env.house.onCreated(504)
    record = env.of("list")[1]
    T.eq("a single one", Text(record.auctions), "{1=504}")
    T.eq("the house of the moment it was posted", record.ah, "eu-pvp Neutral")
    T.eq("how old the price is", record.listingDays, 2)
    env.auction[LEGGINGS] = nil
    env.addon.ProfitPrices:BeginRun()
    env.house.onPost(ONE)
    env.house.onCreated(505)
    record = env.of("list")[2]
    T.check("no price known: none", record.listing == nil and record.listingDays == nil)

    env = Setup()
    env.house.onPost(ROW)
    env.house.onCreated(nil)
    env.house.onCreated(507)
    env.house.onCreated(nil)
    record = env.of("list")[1]
    T.check("a number that cannot be read is left out", record.auction == nil and Text(record.auctions) == "{1=507}", Text(record.auctions))
    env = Setup()
    env.house.onPost(ONE)
    env.house.onCreated(nil)
    T.eq("none at all: no list of them", env.of("list")[1].auctions, nil)
end)

T.section("a row or one auction, and how many were posted", function()
    local function Post(fields)
        local post = Copy(ROW)
        for key, value in pairs(fields) do post[key] = value end
        return post
    end
    local env = Setup()
    env.house.onPost(ROW)
    for i = 1, 3 do
        env.house.onCreated(500 + i)
        env.house.onRow(i, 3)
    end
    local record = env.of("list")[1]
    T.check("a row of three", record.several == true and record.posted == 3 and record.units == 3, Facts(record))

    env = Setup()
    env.house.onPost(Post({ units = 5, deposit = 3000 }))
    for i = 1, 2 do
        env.house.onCreated(500 + i)
        env.house.onRow(i, 5)
    end
    env.house.onRowStopped()
    record = env.of("list")[1]
    T.check("a row of five that stopped after two: the deposit is of the five", record.several == true and record.posted == 5
        and record.units == 2 and record.deposit == 3000, Facts(record))
    env = Setup()
    env.house.onPost(Post({ units = 5 }))
    env.house.onCreated(501)
    env.house.onRowStopped()
    record = env.of("list")[1]
    T.check("stopped without a count: posted is known all the same", record.units == nil and record.posted == 5, Facts(record))

    env = Setup()
    env.house.onPost({ item = LEATHER, name = "Thick Leather", units = 40, price = 350, duration = 2, deposit = 100 })
    env.house.onCreated(504)
    record = env.of("list")[1]
    T.check("a stack of forty is one auction", record.several == false and record.posted == 40 and record.units == 40, Facts(record))

    env = Setup()
    env.house.onPost(nil, "no item there")
    env.house.onCreated(505)
    local found = #env.of("list") > 0
    for _, lost in ipairs(env.H:Records()) do found = found or lost.several ~= nil or lost.posted ~= nil end
    T.check("a post that cannot be read: neither", #env.H:Records() == 2 and not found)
end)

T.section("what it had cost", function()
    local env = Setup()
    env.C.Craft(env.H:Costs(), LEGGINGS, 1, { { copper = 5000, about = false } })
    env.C.Craft(env.H:Costs(), LEGGINGS, 1, { { copper = 7000, about = true } })
    env.house.onPost(ONE)
    env.house.onCreated(1)
    T.eq("the cheapest and the dearest", Text(env.of("list")[1].cost), "{about=true,high=7000,low=5000}")
    env.C.Craft(env.H:Costs(), LEGGINGS, 1, { { about = false, lacks = SALT } })
    env.house.onPost(ONE)
    env.house.onCreated(2)
    T.eq("one of them without a price: none", env.of("list")[2].cost, nil)
    env.house.onPost(OTHER)
    env.house.onCreated(3)
    T.eq("never crafted: none", env.of("list")[3].cost, nil)
    env.C.Of = function() error("boom") end
    env.house.onPost(OTHER)
    env.house.onCreated(4)
    T.check("a cost that fails: the listing all the same", env.of("list")[4].auction == 4 and env.noted("boom"), env.notes())
end)

T.section("a listing that could not be kept", function()
    local env
    local function Lost()
        local list = {}
        for i, record in ipairs(env.of("unlisted")) do list[i] = Facts(record) end
        return table.concat(list, " ")
    end
    env = Setup()
    env.house.onPost(OTHER)
    env.advance(31)
    env.house.onPost(ONE)
    T.eq("no answer: what was posted", Lost(), "{item=4304,kind=unlisted,units=20,why=answer}")
    local record = env.of("unlisted")[1]
    T.check("at the moment it was posted, by him", record.time == START + 100 and record.char == ME
        and record.house == "eu-pvp Horde", record.time)

    env = Setup()
    env.house.onPost(nil, "no item there")
    T.eq("a post that cannot be read: the moment alone", Lost(), "{kind=unlisted,why=unread}")
    env.house.onCreated(8)
    T.eq("its auction", Lost(), "{kind=unlisted,why=unread} {auction=8,kind=unlisted,why=unreadable}")
    env.advance(31)
    env.house.onPost(ONE)
    T.eq("answered: nothing more when it is over", #env.of("unlisted"), 2)
    env = Setup()
    env.house.onPost(nil, "no item there")
    env.advance(31)
    env.house.onPost(ONE)
    T.eq("and one never answered", Lost(), "{kind=unlisted,why=unread} {kind=unlisted,why=answer}")

    env = Setup()
    env.house.onCreated(9)
    T.eq("an auction without a post", Lost(), "{auction=9,kind=unlisted,why=nopost}")
    env.house.onCreated(nil)
    T.eq("also without its number", Lost(), "{auction=9,kind=unlisted,why=nopost} {kind=unlisted,why=nopost}")

    env = Setup()
    env.house.onPost(ONE)
    env.advance(1)
    env.house.onPost(OTHER)
    env.house.onCreated(10)
    T.eq("not known which", Lost(), "{auction=10,kind=unlisted,why=which}")

    env = Setup()
    env.house.onPost(ONE)
    env.house.onAsked()
    env.house.onPost(ONE)
    env.house.onRefused()
    env.house.onAsked()
    env.house.onPost(ONE)
    env.advance(1)
    env.house.onRefused()
    env.house.onPost(nil, "no item there")
    env.advance(40)
    env.house.onPost(ONE)
    env.house.onCreated(11)
    T.eq("asked back or refused, also within the call: none", Lost(), "")
    T.eq("and the next is a listing", #env.of("list"), 1)

    env = Setup()
    env.house.onPost(ONE)
    env.house.onCreated(12)
    env.house.onPost(OTHER)
    env.advance(2)
    env.logout()
    T.eq("one still without an answer at a logout", Lost(), "{item=4304,kind=unlisted,units=20,why=answer}")

    env = Setup()
    _G.LazyProfHistory = { version = 99 }
    env.H:Open()
    env.house.onCreated(13)
    T.check("a history of a newer version: untouched", _G.LazyProfHistory.records == nil and not env.noted("failed"), env.notes())
    env = Setup()
    local add = env.H.Add
    env.H.Add = function(self, record)
        if record.kind == "unlisted" then error("boom") end
        return add(self, record)
    end
    env.house.onPost(OTHER)
    env.advance(31)
    env.house.onPost(ONE)
    env.house.onCreated(14)
    T.check("one that fails is noted and does not stop the next", env.noted("boom") and #env.of("list") == 1, env.notes())
end)

T.section("cancelled", function()
    local env = Setup()
    env.ends.onCancelAsked(77, 1200, LEGGINGS)
    env.advance(9)
    T.eq("asked: nothing yet", #env.H:Records(), 0)
    env.ends.onCancelled(77)
    T.eq("done: with its fee", Facts(env.H:Records()[1]), "{asked=true,auction=77,fee=1200,item=8212,kind=ended,via=cancel}")
    T.check("when, who", env.H:Records()[1].time == START + 109 and env.H:Records()[1].char == ME)
    env.ends.onCancelled(77)
    env.advance(20)
    T.eq("told twice: one", #env.H:Records(), 1)
    T.check("noted with its values", env.noted("auction 77") and env.noted("fee 1200") and not env.noted("no answer"), env.notes())
    env = Reload(env)
    env.ends.onCancelled(77)
    T.eq("also after a reload", #env.H:Records(), 1)
    env.H:Add({ kind = "list", item = LEGGINGS, units = 1, auction = 78 })
    env.ends.onCancelled(78)
    T.eq("not asked by him here: no fee", Facts(env.H:Records()[3]), "{auction=78,kind=ended,via=cancel}")

    env = Setup()
    env.ends.onCancelAsked(77, 0, nil)
    env.ends.onCancelled(77)
    T.eq("a fee of nothing is a fee", Facts(env.H:Records()[1]), "{asked=true,auction=77,fee=0,kind=ended,via=cancel}")
    env.ends.onCancelAsked(79, nil, LEGGINGS)
    env.ends.onCancelled(79)
    T.eq("a fee not known, the item known", Facts(env.H:Records()[2]), "{asked=true,auction=79,item=8212,kind=ended,via=cancel}")
    env.ends.onCancelAsked(81, nil, nil)
    env.ends.onCancelled(81)
    T.eq("asked, nothing else known", Facts(env.H:Records()[3]), "{asked=true,auction=81,kind=ended,via=cancel}")

    env = Setup()
    env.ends.onCancelAsked(77, 1200, LEGGINGS)
    env.advance(11)
    T.check("no answer: no record, a note", #env.H:Records() == 0 and env.noted("cancel of auction 77"), env.notes())
    env.ends.onCancelled(77)
    T.eq("a fee is not kept longer", Facts(env.H:Records()[1]), "{auction=77,kind=ended,via=cancel}")

    env = Setup()
    env.ends.onCancelAsked(77, 1200, LEGGINGS)
    env.advance(6)
    env.ends.onCancelAsked(77, 1300, LEGGINGS)
    env.advance(6)
    env.ends.onCancelled(77)
    T.eq("asked again: ten seconds from then", env.H:Records()[1].fee, 1300)

    env = Setup()
    env.H:Add({ kind = "list", item = LEGGINGS, units = 1, auction = 77 })
    env.ends.onCancelAsked(77, 1200, LEGGINGS)
    env = Reload(env)
    env.ends.onCancelled(77)
    T.eq("a reload in between: no fee", Facts(env.H:Records()[2]), "{auction=77,kind=ended,via=cancel}")
    env.ends.onCancelled(nil)
    T.eq("a number that cannot be read: that one was cancelled", Facts(env.H:Records()[3]), "{kind=ended,via=cancel}")
    env.ends.onCancelAsked(80, 500, LEGGINGS)
    env.ends.onCancelled(nil)
    T.eq("again: another one, and no fee of one it may not be", Facts(env.H:Records()[4]), "{kind=ended,via=cancel}")
    env.ends.onCancelled(80)
    T.check("whose own answer still finds it", env.H:Records()[5].fee == 500 and not env.noted("failed"), env.notes())
end)

-- The game says "cancelled" of many auctions that are not his (seen 2026-12-27: 477 in two minutes).
T.section("cancelled, of an auction no record names", function()
    local env = Setup()
    local function Tally()
        local found = {}
        for _, note in ipairs(env.R:Notes()) do
            if note:find("no record names", 1, true) then found[#found + 1] = note:sub(10) end
        end
        return table.concat(found, " / ")
    end
    local function At(clock) return os.date("!%H:%M:%S", START + clock) end
    local stubbed = _G.date
    _G.date = function(format, time) return os.date("!" .. format, time or START + math.floor(env.clock)) end

    env.H:Add({ kind = "list", item = LEGGINGS, units = 1, auction = 500 })
    local stamp, before = env.H:Stamp(), #env.R:Notes()
    env.ends.onCancelled(9001)
    T.eq("one: a line", Tally(), "cancelled, not asked for: 1 auction that no record names, not recorded: 9001 at " .. At(100))
    for i = 2, 500 do
        env.advance(0.2)
        env.ends.onCancelled(9000 + i)
        env.ends.onCancelled(9000 + i)
        env.ends.onCancelled(9001)
    end
    T.check("a burst: no record, the history as it was", #env.H:Records() == 1 and env.H:Stamp() == stamp)
    T.eq("one line, each auction once", Tally(), "cancelled, not asked for: 500 auctions that no record names, not recorded: 9001 at "
        .. At(100) .. " to 9500 at " .. At(200))
    T.eq("and no other", #env.R:Notes(), before + 1)
    T.check("ASCII", not env.notes():find("[^%w%p%s]"))

    -- The other notes go on around it; when it is too old to be among them, it comes again.
    env.R:Note("something else")
    env.ends.onCancelled(9501)
    T.check("it stays in its place", env.R:Notes()[#env.R:Notes()]:find("something else") ~= nil and Tally():find(": 501 auctions") ~= nil, Tally())
    for i = 1, 78 do env.R:Note("note " .. i) end
    T.check("pushed on, still one", Tally():find(": 501 auctions") ~= nil and #env.R:Notes() == 80, #env.R:Notes())
    env.ends.onCancelled(9502)
    T.check("counted where it stands now", Tally():find(": 502 auctions") ~= nil and not Tally():find(" / "), Tally())
    for i = 79, 90 do env.R:Note("note " .. i) end
    T.eq("gone with the old ones", Tally(), "")
    env.ends.onCancelled(9503)
    T.check("one more: the line again, with all of them", Tally():find(": 503 auctions") ~= nil and Tally():find(": 9001 at ") ~= nil
        and #env.R:Notes() == 80, Tally())
    T.check("nothing failed", not env.noted("failed"), env.notes())
    _G.date = stubbed

    env = Setup()
    env.ends.onCancelled(0)
    T.eq("0 is the number of no auction", #env.H:Records(), 0)
    env.ends.onNotice(4, "Blue Hat", 0)
    env.ends.onCancelled(0)
    T.eq("whatever a notice says", #env.H:Records(), 1)

    _G.LazyProfHistory = { version = 99 }
    env.H:Open()
    env.ends.onCancelled(12)
    T.check("a history of a newer version: untouched, with the reason", _G.LazyProfHistory.records == nil and not env.noted("failed")
        and env.noted("auction 12 not recorded:"), env.notes())
end)

T.section("cancelled without being asked for, of his own", function()
    local CANCEL = "{auction=%d,kind=ended,via=cancel}"
    local function Kept(env, name, id, count)
        env.ends.onCancelled(id)
        local ended = env.of("ended")
        T.check(name, #ended == (count or 1) and Facts(ended[#ended]) == CANCEL:format(id) and not env.noted("no record names"),
            env.notes())
    end
    local env = Setup()
    env.house.onPost(ROW)
    for i = 1, ROW.units do env.house.onCreated(300 + i) end
    Kept(env, "the first of a row", 301, 1)
    Kept(env, "the last one, added to the record later", 300 + ROW.units, 2)

    env = Setup()
    env.house.onPost(ONE)
    env.house.onCreated(301)
    env = Reload(env)
    Kept(env, "a listing of before a reload", 301)

    env = Setup()
    env.ends.onOwned({ { auction = 700, item = LEGGINGS, status = "active", units = 1, left = 60, buyout = 14450 } }, 0)
    Kept(env, "one only his list tells of", 700)
    env = Setup()
    env.ends.onOwned({ { auction = 700, item = LEGGINGS, status = "sold", units = 1, buyout = 14450 } }, 0)
    env = Reload(env)
    Kept(env, "also one it showed sold, after a reload", 700)

    -- v0.20.0 kept one number for a row; the others are known once a list or a notice names them.
    env = Setup()
    env.H:Add({ kind = "list", item = LEGGINGS, name = "Wild Leather Leggings", units = 3, auction = 40, price = 14450, duration = 2 })
    Kept(env, "an old row, by its number", 40)
    env.ends.onOwned({ { auction = 41, item = LEGGINGS, status = "active", units = 1, left = 60, buyout = 14450 } }, 0)
    Kept(env, "another of the row his list shows", 41, 2)

    env = Setup()
    env.house.onCreated(55)
    T.eq("(created, its post not known)", env.of("unlisted")[1].auction, 55)
    Kept(env, "one of a listing that was not recorded", 55)

    env = Setup()
    env.H:Add({ kind = "list", item = LEGGINGS, units = 1, auction = 9, char = "Player-1-OTHER" })
    Kept(env, "one another character listed", 9)

    env = Setup()
    env.ends.onExpired(60)
    env.ends.onCancelled(60)
    T.eq("one the game said expired", #env.of("ended"), 2)

    env = Setup()
    env.ends.onCancelAsked(77, 1200, LEGGINGS)
    env.advance(11)
    Kept(env, "one he asked for, answered late", 77)
    env = Reload(env)
    T.eq("which stays at the next login, though no other record names it", #env.of("ended"), 1)

    -- The word can come before what names the auction (seen 2026-12-27: before the notice of the sale).
    env = Setup()
    env.ends.onCancelled(61)
    env.ends.onCancelled(62)
    env.advance(2)
    env.ends.onNotice(4, "Wild Leather Leggings", 61)
    local ended = env.of("ended")
    T.check("a notice names it after: recorded, with its own moment", #ended == 2 and ended[2].notice == 4 and ended[2].time == START + 102
        and Facts(ended[1]) == CANCEL:format(61) and ended[1].time == START + 100, env.notes())
    T.check("and no more among those not recorded", env.noted(": 1 auction that no record names, not recorded: 62 at "), env.notes())
    env.ends.onCancelled(61)
    T.eq("once", #env.of("ended"), 2)
    env.ends.onExpired(62)
    T.check("the last one too: the line goes", #env.of("ended") == 4 and not env.noted("no record names"), env.notes())
    env.ends.onCancelled(63)
    T.check("and comes again with the next", env.noted(": 1 auction that no record names, not recorded: 63 at"), env.notes())
    env.ends.onOwned({ { auction = 63, item = LEGGINGS, status = "active", units = 1, left = 60 } }, 0)
    T.eq("his list names it after", Facts(env.of("ended")[5]), CANCEL:format(63))
    env.ends.onCancelled(64)
    env.house.onPost(ONE)
    env.house.onCreated(64)
    T.eq("a listing", Facts(env.of("ended")[6]), CANCEL:format(64))
    env.ends.onCancelled(65)
    env.house.onCreated(65)
    T.eq("a lost one", Facts(env.of("ended")[7]), CANCEL:format(65))
    env.house.onPost(ROW)
    env.house.onCreated(66)
    env.ends.onCancelled(67)
    env.house.onCreated(67)
    T.eq("one more of a row", Facts(env.of("ended")[8]), CANCEL:format(67))
    env.ends.onCancelled(68)
    env.ends.onCancelAsked(68, 5, LEGGINGS)
    T.eq("the question for it told of after its answer", Facts(env.of("ended")[9]), CANCEL:format(68))
    T.check("nothing failed", not env.noted("failed"), env.notes())
end)

T.section("cancelled auctions of others in the save", function()
    local function Again(env)
        env = Reload(env)
        env.R:Start()
        return env
    end
    local env = Setup()
    env.H:Add({ kind = "list", item = LEGGINGS, units = 1, auction = 1 })
    env = Again(env)
    T.check("none: no note", not env.noted("removed"), env.notes())
    LazyProfHistory.cleaned = nil   -- (a save of before)
    for i = 1, 30 do env.H:Add({ kind = "ended", via = "cancel", auction = i }) end
    env = Again(env)
    T.check("removed at the start, and said once", #env.H:Records() == 2 and env.noted(
        "removed from the history: 29 cancelled auctions that no other record names"), env.notes())
    env = Again(env)
    T.check("the next time there is nothing", #env.H:Records() == 2 and not env.noted("removed"), env.notes())
    LazyProfHistory.cleaned = nil
    env.H:Add({ kind = "ended", via = "cancel", auction = 99 })
    env = Again(env)
    T.check("one", env.noted("removed from the history: 1 cancelled auction that no other record names"), env.notes())
end)

T.section("expired and notices", function()
    local env = Setup()
    env.H:Add({ kind = "list", item = LEGGINGS, name = "Wild Leather Leggings", units = 1 })
    local function Last()
        local records = env.H:Records()
        return Facts(records[#records])
    end
    env.ends.onExpired(88)
    T.eq("expired", Last(), "{auction=88,kind=ended,via=expire}")
    env.ends.onExpired(88)
    T.eq("twice: no other", #env.H:Records(), 2)
    env.ends.onNotice(4, "Wild Leather Leggings", 91)
    T.eq("a notice of a sale", Last(), "{auction=91,item=8212,kind=ended,name=Wild Leather Leggings,notice=4,via=notice}")
    env.ends.onNotice(4, "Wild Leather Leggings", 91)
    T.eq("the same again: one", #env.H:Records(), 3)
    env.ends.onNotice(5, "Wild Leather Leggings", 88)
    T.eq("a notice beside the event is a fact of its own", Last(),
        "{auction=88,item=8212,kind=ended,name=Wild Leather Leggings,notice=5,via=notice}")
    env.ends.onNotice(5, "Blue Hat", nil)
    T.eq("without a number, of an item nobody knows", Last(), "{kind=ended,name=Blue Hat,notice=5,via=notice}")
    env.ends.onNotice(5, "Blue Hat", nil)
    T.eq("those cannot be told apart: each is one", #env.H:Records(), 6)
    env.ends.onNotice(1, nil, 92)
    T.eq("without a text", Last(), "{auction=92,kind=ended,notice=1,via=notice}")
    for _, kind in ipairs({ 0, 2, 3, 9 }) do env.ends.onNotice(kind, "Blue Hat", 93) end
    env.ends.onNotice(nil, "Blue Hat", 94)
    T.check("other kinds: no record, a note", #env.H:Records() == 7 and env.noted("auction 94") and not env.noted("failed"), env.notes())
    env = Reload(env)
    env.ends.onExpired(88)
    env.ends.onNotice(4, "Wild Leather Leggings", 91)
    T.eq("after a reload: still once", #env.H:Records(), 7)

    env = Setup()
    env.ends.onExpired(nil)
    env.ends.onExpired(nil)
    T.check("one without a number is recorded, and never a repeat", #env.H:Records() == 2
        and Facts(env.H:Records()[2]) == "{kind=ended,via=expire}" and not env.noted("failed"), env.notes())

    -- A stack that sells in parts, and what is left of it runs out: each is a fact.
    env = Setup()
    env.ends.onNotice(4, "Thick Leather", 91)
    env.advance(5)
    env.ends.onNotice(4, "Thick Leather", 91)
    T.eq("the same notice within five seconds: one", #env.H:Records(), 1)
    env.advance(1)
    env.ends.onNotice(4, "Thick Leather", 91)
    T.eq("six seconds after the one recorded: a second", #env.H:Records(), 2)
    env.ends.onNotice(5, "Thick Leather", 91)
    T.check("another kind at once: a third", #env.H:Records() == 3 and env.H:Records()[3].notice == 5)
    env = Reload(env)
    env.ends.onNotice(5, "Thick Leather", 91)
    T.eq("a repeat right after a reload: none", #env.H:Records(), 3)
    env.advance(6)
    env.ends.onNotice(5, "Thick Leather", 91)
    T.eq("later: one", #env.H:Records(), 4)
    env.ends.onExpired(91)
    env.advance(60)
    env.ends.onExpired(91)
    T.eq("the event itself is recorded once, whenever it comes", #env.H:Records(), 5)
end)

T.section("his list", function()
    local env = Setup()
    for i, post in ipairs({ ONE, ONE, OTHER }) do
        env.house.onPost(post)
        env.house.onCreated(500 + i)
    end
    local function Row(auction, status, left, more)
        local row = { auction = auction, item = LEGGINGS, status = status, units = 1, left = left, bid = 11, buyout = 14450,
                      bidder = "Buyerella" }
        for key, value in pairs(more or {}) do row[key] = value end
        return row
    end
    local function Rows() return { Row(501, "active", 3600), Row(502, "active", 7200), Row(503, "sold", 60), Row(900, "active", 50) } end
    env.ends.onOwnedAsked()
    env.advance(2)
    env.ends.onOwned(Rows(), 0)
    local record = env.of("owned")[1]
    T.eq("one record, as the list has it", Facts(record), "{asked=1000100,kind=owned,other={1={auction=900,bid=11,buyout=14450,"
        .. "item=8212,left=50,status=active,units=1}},sold={503=60},up={501=3600,502=7200,900=50}}")
    T.check("seen when it came, by him", record.time == START + 102 and record.char == ME)
    T.check("noted: rows and how many are recorded", env.noted("4 rows, 3 of them recorded"), env.notes())
    T.check("nobody's name", not (Text(env.H:Records()) .. env.notes()):find("Buyerella"))

    local again = Rows()
    again[1].left = 3000
    env.ends.onOwnedAsked()
    env.ends.onOwned(again, 0)
    T.eq("the same list later: no second", #env.of("owned"), 1)
    again[1].status = "sold"
    env.ends.onOwned(again, 0)
    T.check("one of them sold: a second, not known when asked for", #env.of("owned") == 2 and env.of("owned")[2].asked == nil
        and Text(env.of("owned")[2].sold) == "{501=3000,503=60}", Facts(env.of("owned")[2]))
    env = Reload(env)
    env.ends.onOwned(again, 0)
    T.eq("after a reload: no third", #env.of("owned"), 2)
    env.ends.onOwned(again, 2)
    T.check("rows that cannot be read: another list, and how many", #env.of("owned") == 3 and env.of("owned")[3].unread == 2)
    env.ends.onOwned({}, 0)
    T.eq("an empty one is one too", Facts(env.of("owned")[4]), "{kind=owned,other={},sold={},up={}}")

    env.ends.onOwned({ Row(501, 7, 5), Row(502, "active"), Row(901) }, 0)
    record = env.of("owned")[5]
    T.eq("no seconds told: it is up all the same", Text(record.up), "{502=false}")
    T.check("another status: as it came, whoever listed it", #record.other == 2 and record.other[1].auction == 501
        and record.other[1].status == 7 and record.other[2].auction == 901 and record.other[2].status == nil, Facts(record))

    -- A list nobody was known to ask for, then the same one with its question.
    env = Setup()
    local function Same() env.ends.onOwned({ Row(1, "active", 5) }, 0) end
    Same()
    Same()
    T.eq("the same without a question: one", #env.of("owned"), 1)
    env = Reload(env)
    env.ends.onOwnedAsked()
    Same()
    T.check("the same, asked for: a second that says when", #env.of("owned") == 2 and env.of("owned")[1].asked == nil
        and env.of("owned")[2].asked == START + 100)
    env.advance(5)
    env.ends.onOwnedAsked()
    Same()
    Same()
    env = Reload(env)
    env.ends.onOwnedAsked()
    Same()
    T.eq("from then on: still two", #env.of("owned"), 2)

    -- An auction posted between two looks and gone at the second: the list reads the same, and
    -- is what tells that it is gone.
    for _, reload in ipairs({ false, true }) do
        local name = reload and "after a reload: " or ""
        env = Setup()
        env.house.onPost(ONE)
        env.house.onCreated(1)
        for _ = 1, 10 do
            env.advance(5)
            env.ends.onOwnedAsked()
            Same()
        end
        T.eq(name .. "ten looks, no post in between: one", #env.of("owned"), 1)
        env.house.onPost(ONE)
        env.house.onCreated(2)
        env.advance(5)
        if reload then env = Reload(env) end
        Same()
        T.eq(name .. "a post, and the same list without a question: one", #env.of("owned"), 1)
        -- (The ledger takes a list as telling of a post only from a minute after it.)
        env.ends.onOwnedAsked()
        Same()
        env.advance(56)
        env.ends.onOwnedAsked()
        Same()
        T.eq(name .. "with one, within a minute and a second a unit: one", #env.of("owned"), 1)
        env.advance(1)
        env.ends.onOwnedAsked()
        Same()
        T.check(name .. "and after it: a second", #env.of("owned") == 2 and env.of("owned")[2].asked == START + 212,
            Facts(env.of("owned")[2] or {}))
        env.ends.onOwnedAsked()
        Same()
        T.eq(name .. "once", #env.of("owned"), 2)
    end
    -- The list on its way was asked for before the post, so it does not tell of that auction.
    for _, reload in ipairs({ false, true }) do
        env = Setup()
        env.ends.onOwnedAsked()
        env.advance(5)
        env.house.onPost(ONE)
        env.house.onCreated(2)
        env.advance(1)
        Same()
        T.eq("asked before the post, answered after it: kept", #env.of("owned"), 1)
        if reload then env = Reload(env) end
        env.advance(65)
        env.ends.onOwnedAsked()
        Same()
        T.eq("the same list asked for after the post: a second" .. (reload and ", after a reload" or ""), #env.of("owned"), 2)
        env.ends.onOwnedAsked()
        Same()
        T.eq("once", #env.of("owned"), 2)
    end
    env.H:Add({ kind = "list", item = LEGGINGS, units = 1, auction = 9, char = "Player-1-OTHER" })
    env = Reload(env)
    env.ends.onOwnedAsked()
    Same()
    T.eq("a post of another character changes nothing", #env.of("owned"), 2)
    env = Setup()
    env.house.onPost(ROW)
    env.house.onCreated(1)
    env.ends.onOwnedAsked()
    Same()
    env.house.onCreated(2)
    env.advance(70)
    env.ends.onOwnedAsked()
    Same()
    T.eq("another auction of a row is like a post", #env.of("owned"), 2)
    -- Two posts: each is told of by the first list asked for late enough after it, not after the last one.
    for name, posts in pairs({ ["the smaller one first"] = { ONE, ROW }, ["the larger one first"] = { ROW, ONE } }) do
        env = Setup()
        env.ends.onOwnedAsked()
        Same()
        env.house.onPost(posts[1])
        for i = 1, posts[1].units do env.house.onCreated(10 + i) end
        env.advance(40)
        env.house.onPost(posts[2])
        for i = 1, posts[2].units do env.house.onCreated(20 + i) end
        for _, step in ipairs({ { 18 + posts[1].units, 1 }, { 5, 2 }, { 10, 2 }, { 40, 3 }, { 100, 3 } }) do
            env.advance(step[1])
            env.ends.onOwnedAsked()
            Same()
            T.eq(name .. ", " .. step[1] .. " s on", #env.of("owned"), step[2])
        end
    end
    -- A listing of a time to come (a damaged save, a clock set back) does not make every look one.
    env = Setup()
    env.H:Add({ kind = "list", item = LEGGINGS, units = 1, auction = 9 }).time = START + 100000
    env = Reload(env)
    for _ = 1, 10 do
        env.advance(100)
        env.ends.onOwnedAsked()
        Same()
    end
    T.eq("a listing of a time to come: one", #env.of("owned"), 1)

    -- A question no list answers.
    for wait, asked in pairs({ [59] = START + 100, [60] = START + 100, [61] = false }) do
        env = Setup()
        env.ends.onOwnedAsked()
        env.advance(wait)
        Same()
        T.eq("the list " .. wait .. " seconds after the question", env.of("owned")[1].asked or false, asked)
    end
    env.ends.onOwned({}, 0)
    T.eq("an old question is not kept for a later list", env.of("owned")[2].asked, nil)
    env = Setup()
    env.ends.onOwnedAsked()
    env.advance(100)
    env.ends.onOwnedAsked()
    env.advance(1)
    Same()
    T.eq("nor does it stand in the way of a new one", env.of("owned")[1].asked, START + 200)

    -- Asked for again before the answer: it can be the answer to the first.
    env = Setup()
    env.ends.onOwnedAsked()
    env.advance(5)
    env.ends.onOwnedAsked()
    env.ends.onOwned({ Row(1, "active", 5) }, 0)
    T.eq("two questions, one answer: the first", env.of("owned")[1].asked, START + 100)

    -- What another character listed is not this one's.
    env = Setup()
    env.H:Add({ kind = "list", item = LEGGINGS, units = 1, auction = 1, char = "Player-1-OTHER" })
    env.H:Add({ kind = "list", item = LEGGINGS, units = 1, auction = 2 })
    env.ends.onOwned({ Row(1, "active", 5), Row(2, "active", 5) }, 0)
    record = env.of("owned")[1]
    T.check("only his own records count, also those of before", #record.other == 1 and record.other[1].auction == 1, Facts(record))
end)

T.section("the invoice of a sale", function()
    local env = Setup()
    local mail = SoldMail()
    mail.buyout, mail.delay, mail.buyers, mail.invoice = 14450, 3600, false, true
    local record = env.empty(mail)
    T.check("buyout, delay, more than one buyer", record.buyout == 14450 and record.delay == 3600 and record.buyers == false)
    T.check("noted, with the days left", env.noted("days left 29.5") and env.noted("buyout 14450") and env.noted("delay 3600"), env.notes())
    record = env.empty(SoldMail())
    T.check("not told: absent", record.buyout == nil and record.delay == nil and record.buyers == nil)
    mail = WonMail(LEATHER, "Thick Leather", { 20 }, 7000, 20)
    mail.buyout, mail.delay, mail.buyers = 7000, 0, false
    record = env.empty(mail)
    T.check("a purchase has none of them", record.kind == "buy" and record.buyout == nil and record.delay == nil and record.buyers == nil)
end)

T.section("since when all is recorded", function()
    local env = Setup()
    T.eq("the first start", env.H:Since(ME), START + 100)
    env.advance(50)
    env.R:Start()
    T.eq("not the second", env.H:Since(ME), START + 100)
    env = Setup(nil, { "AUCTION_CANCELED" })
    T.check("an event that is missing: not", env.H:Since(ME) == nil and env.noted("AUCTION_CANCELED"), env.notes())
    env.addon.Client.StartAuctionEnds = function() return {} end
    env.addon.Client.StartAuctions = function() error("no frame") end
    env.R:Start()
    T.eq("a listener that fails: not", env.H:Since(ME), nil)
    -- (As the other clients answer.)
    env.addon.Client.StartAuctions = function() end
    env.R:Start()
    T.eq("a client that listens to nothing: not", env.H:Since(ME), nil)
end)

T.section("the price at the purchase", function()
    local function Paid(units, total) return { item = LEATHER, units = units, total = total } end
    local env = Setup()
    env.house.onPaid(Paid(20, 7000))
    T.check("a purchase alone is no record, no cost", #env.H:Records() == 0 and env.H:Costs()[LEATHER] == nil
        and env.noted("total 7000"), env.notes())
    local record = env.empty(WonMail(LEATHER, "Thick Leather", { 20 }, nil, 20))
    T.check("a mail without an invoice: what was paid", record.units == 20 and record.paid == 7000, record.paid)
    T.check("it counts for the crafts", env.H:Costs()[LEATHER].bought.copper == 7000 and env.H:Costs()[LEATHER].bought.n == 20)
    T.check("a note says where from", env.noted("the price at the purchase"), env.notes())
    record = env.empty(WonMail(LEATHER, "Thick Leather", { 20 }, nil, 20))
    T.check("used once", #env.H:Records() == 2 and record.paid == nil and env.H:Costs()[LEATHER].bought.n == 20)

    env = Setup()
    for _ = 1, 2 do env.house.onPaid(Paid(20, 7000)) end
    for _ = 1, 2 do record = env.empty(WonMail(LEATHER, "Thick Leather", { 20 })) end
    T.check("no units in the subject: those of the attachment; two at one price are one record", #env.H:Records() == 1
        and record.units == 40 and record.paid == 14000)

    -- One purchase in one mail of several stacks.
    for name, units in pairs({ ["the subject's units"] = 45, ["the attachments' units"] = false }) do
        env = Setup()
        env.house.onPaid(Paid(45, 9000))
        record = env.empty(WonMail(LEATHER, "Thick Leather", { 20, 20, 5 }, nil, units or nil))
        T.check(name .. ": each stack its share, the whole price once", #env.H:Records() == 1 and record.units == 45
            and math.abs(record.paid - 9000) < 0.001, record.paid)
        T.eq(name .. ": none left", env.H:TakePaid(LEATHER, 45), nil)
    end

    -- As the client does it: the mail is read again at each take, and holds less each time.
    local function Won(stacks, bid, units) return WonMail(LEATHER, "Thick Leather", stacks, bid, units) end
    local function Shrink(stacks, bid, units)
        local left = Copy(stacks)
        local function Show()
            local mail = Won({}, bid, units)
            for slot, n in pairs(left) do mail.items[slot] = { item = LEATHER, n = n } end
            env.mails = next(left) and { mail } or {}
        end
        Show()
        env.inbox()
        for slot = 1, #stacks do
            env.take(1, slot)
            left[slot] = nil
            Show()
            env.inbox()
            env.advance(1)
        end
        env.advance(700)
    end
    local function Bought()
        local text = {}
        for _, bought in ipairs(env.H:Records()) do text[#text + 1] = bought.units .. " for " .. tostring(bought.paid) end
        return table.concat(text, ", ")
    end
    for _, units in ipairs({ false, 45 }) do
        local name = units and "units in the subject: " or "no units in the subject: "
        env = Setup()
        env.house.onPaid(Paid(45, 9000))
        Shrink({ 20, 20, 5 }, nil, units or nil)
        T.eq(name .. "stack by stack, the whole price", Bought(), "45 for 9000")
        env.house.onPaid(Paid(45, 4500))
        Shrink({ 20, 20, 5 }, nil, units or nil)
        T.eq(name .. "the next at its own", Bought(), "45 for 9000, 45 for 4500")
        T.eq(name .. "none is left", #_G.LazyProfHistory.paid["Player-1-TEST0001"], 0)

        env = Setup()
        env.house.onPaid(Paid(25, 100))
        env.house.onPaid(Paid(45, 9000))
        Shrink({ 20, 20, 5 }, nil, units or nil)
        T.eq(name .. "a purchase as large as the rest is not taken for it", Bought(), "45 for 9000")
        Shrink({ 25 }, nil, units and 25)
        T.eq(name .. "it waits for its own mail", Bought(), "45 for 9000, 25 for 100")
    end
    env = Setup()
    env.house.onPaid(Paid(25, 100))
    Shrink({ 20, 20, 5 })
    T.eq("a purchase nothing is known of: its rest takes no other's price", env.H:TakePaid(LEATHER, 25), 100)
    T.check("and nothing goes into the costs", env.H:Costs()[LEATHER] == nil)
    -- The same, and between its stacks something else happens in the mailbox.
    local function Rest(second)
        local mail = Won({})
        mail.items = { [2] = second and { item = LEATHER, n = second } or nil, [3] = { item = LEATHER, n = 5 } }
        return mail
    end
    for name, between in pairs({
        ["a new mail above it"] = function() env.mails = { Won({ 7 }), Rest(20) } return 2 end,
        ["another mail taken"] = function()
            env.mails = { Won({ 7 }), Rest(20) }
            env.take(1, 1)
            env.mails = { Rest(20) }
            env.inbox()
            return 1
        end,
    }) do
        env = Setup()
        env.house.onPaid(Paid(25, 100))
        env.mails = { Won({ 20, 20, 5 }) }
        env.inbox()
        env.take(1, 1)
        env.mails = { Rest(20) }
        env.inbox()
        local index = between()
        env.inbox()
        env.take(index, 2)
        env.mails[index] = Rest()
        env.inbox()
        T.check(name .. ": the stack is recorded", Bought():find("20 for nil", 1, true)
            and #env.H:Records() > 1, Bought())
        T.check(name .. ": its rest still takes no other's price", env.H:Costs()[LEATHER] == nil
            and env.H:TakePaid(LEATHER, 25) == 100, Bought())
    end
    -- Some of it taken, a reload, and a purchase as large as the rest: not known which.
    env = Setup()
    env.house.onPaid(Paid(45, 9000))
    env.empty(Won({ 20, 20, 5 }))
    env.house.onPaid(Paid(45, 9000))
    Shrink({ 20, 25 })
    T.eq("all of two at one price", Bought(), "90 for 18000")
    env = Setup()
    env.H:NotePaid(Paid(45, 9000))
    env.H:TakePaid(LEATHER, 20, { rest = 45 })
    env.house.onPaid(Paid(25, 100))
    record = env.empty(Won({ 25 }))
    T.check("two that fit, two prices: none, and no cost", record.paid == nil and env.H:Costs()[LEATHER] == nil)
    -- All asked for at once, before the first is given.
    env = Setup()
    env.house.onPaid(Paid(45, 9000))
    env.mails = { Won({ 20, 20, 5 }) }
    env.inbox()
    for slot = 1, 3 do
        env.mails = { Won({ 20, 20, 5 }) }
        env.take(1, slot)
    end
    for slot = 1, 3 do
        env.mails = { Copy(env.mails[1]) }
        env.mails[1].items[slot] = nil
        if slot == 3 then env.mails = {} end
        env.inbox()
    end
    T.eq("asked for at once, given one by one", Bought(), "45 for 9000")

    env = Setup()
    env.house.onPaid(Paid(20, 7000))
    env.house.onPaid(Paid(20, 9000))
    env.empty(Won({ 20 }, 7000, 20))
    env.empty(Won({ 20 }, nil, 20))
    T.eq("an invoice uses up the purchase of its total", Bought(), "20 for 7000, 20 for 9000")
    env = Setup()
    env.house.onPaid(Paid(45, 9000))
    env.house.onPaid(Paid(45, 9500))
    Shrink({ 20, 20, 5 }, 9000, 45)
    T.eq("also in several stacks", env.H:TakePaid(LEATHER, 45), 9500)
    T.eq("and only that", #_G.LazyProfHistory.paid["Player-1-TEST0001"], 0)

    env = Setup()
    env.house.onPaid(Paid(20, 7000))
    record = env.empty(WonMail(LEATHER, "Thick Leather", { 20 }, 6000, 20))
    T.eq("an invoice goes first", record.paid, 6000)
    record = env.empty(WonMail(LEATHER, "Thick Leather", { 20 }, nil, 20))
    T.eq("and uses up what was remembered", record.paid, nil)
    env = Setup()
    env.house.onPaid(Paid(45, 9000))
    env.house.onPaid(Paid(45, 9500))
    env.empty(WonMail(LEATHER, "Thick Leather", { 20, 20, 5 }, 9500, 45))
    T.check("one invoice of three stacks uses up one", env.H:TakePaid(LEATHER, 45) == 9000 and env.H:TakePaid(LEATHER, 45) == nil)

    env = Setup()
    env.house.onPaid(Paid(20, 7000))
    record = env.empty(WonMail(LEATHER, "Thick Leather", { 19 }, nil, 19))
    T.eq("other units: no price", record.paid, nil)
    record = env.empty(Mail({ type = "expired", name = "Thick Leather", items = { [1] = { item = LEATHER, n = 20 } } }))
    T.check("what came back takes none", record.paid == nil and env.H:TakePaid(LEATHER, 20) == 7000)

    env = Setup()
    _G.LazyProfHistory = { version = 99 }
    env.H:Open()
    env.house.onPaid(Paid(20, 7000))
    T.check("a history of a newer version: untouched, noted", _G.LazyProfHistory.paid == nil and env.noted("not remembered"), env.notes())
end)

T.section("what the client does not know", function()
    local env = Setup({ "TRADE_SKILL_ITEM_CRAFTED_RESULT" })
    T.check("an event that is missing is noted", env.noted("TRADE_SKILL_ITEM_CRAFTED_RESULT"), env.notes())
    env.addon.Client.StartCrafts = function() error("no frame") end
    env.logout = nil
    T.check("one listener that fails is noted and stops no other", pcall(env.R.Start, env.R) and env.noted("no frame")
        and env.logout ~= nil, env.notes())

    env = Setup(nil, "all")
    T.check("a client that does not tell how auctions end: noted", env.noted("StartAuctionEnds failed"), env.notes())
    env.craft(LEGGINGS_ID, LEGGINGS)
    env.empty(SoldMail())
    env.house.onPost(ONE)
    env.house.onCreated(5)
    T.check("crafts, mail and listings are recorded", #env.of("craft") == 1 and #env.of("sold") == 1 and #env.of("list") == 1)
    T.eq("but not from when on all is", env.H:Since(ME), nil)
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
    for i = 1, 100 do env.R:Note("event " .. i) end
    local notes = env.R:Notes()
    T.check("the last 80", #notes == 80 and notes[80]:find("event 100", 1, true) and notes[1]:find("event 21", 1, true),
        notes[1])
end)

T.finish()
