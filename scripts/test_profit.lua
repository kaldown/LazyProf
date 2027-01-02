-- scripts/test_profit.lua
--
-- /lp diag profit from the command to the text: the real recipe book, prices,
-- items, engine and report on the owner's leggings. Fakes: the client adapter,
-- the price addons, the stock scan and the output window.
--
-- Run from the addon root:  lua5.1 scripts/test_profit.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")
local T = require("scripts.lib.check").new()

local ME, OTHER = "Player-1-TEST0001", "Player-1-OTHER002"
local LEATHER, HIDE, WILDVINE, RAW_HIDE, SALT, LEGGINGS = 4304, 8172, 8153, 8171, 8150, 8212
local NAMES = { [LEATHER] = "Thick Leather", [HIDE] = "Cured Thick Hide", [WILDVINE] = "Wildvine",
                [RAW_HIDE] = "Thick Hide", [SALT] = "Salt", [LEGGINGS] = "Wild Leather Leggings" }

local function DeepCopy(v)
    if type(v) ~= "table" then return v end
    local copy = {}
    for k, x in pairs(v) do copy[k] = DeepCopy(x) end
    return copy
end

local function Dump(v)
    if type(v) ~= "table" then return type(v) .. ":" .. tostring(v) end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for i, k in ipairs(keys) do out[i] = tostring(k) .. "=" .. Dump(v[k]) end
    return "{" .. table.concat(out, ",") .. "}"
end

local function Recipe(id, name, output, reagents, extra)
    local r = { id = id, name = name, learned = true, output = output, qmin = 1, qmax = 1, reagents = {} }
    for i, pair in ipairs(reagents) do r.reagents[i] = { itemId = pair[1], count = pair[2] } end
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end

-- A fresh addon with the profession window open on Leatherworking: the leggings
-- learned, Cured Thick Hide listed and not learned, at the owner's prices.
local function Setup()
    harness.stubWow({ interface = 16001, camelot = true })
    _G.time = function() return 1000 end
    _G.date = function(format, stamp) return format == "%Y-%m-%d %H:%M" and "day " .. tostring(stamp) or "?" end
    local addon = harness.loadLazyProf({
        "Core/Constants.lua", "Core/Utils.lua", "Core/Config.lua", "Core/CharStore.lua",
        "Modules/Shopping/VendorMemory.lua",
        "Modules/Pricing/Providers/TSM.lua", "Modules/Pricing/Providers/Auctionator.lua",
        "Modules/Pricing/Providers/Vendor.lua", "Modules/Pricing/PriceManager.lua",
        "Modules/Pathfinder/RouteSearch.lua", "Modules/Pathfinder/Pathfinder.lua", "Modules/Recipes/Availability.lua",
        "Modules/Recipes/Cooldowns.lua", "Modules/Guide/TrainerMemory.lua",
        "Modules/Profit/Book.lua", "Modules/Profit/Prices.lua", "Modules/Profit/Items.lua",
        "Modules/Profit/DisenchantData.lua", "Modules/Profit/Disenchant.lua",
        "Modules/Profit/Engine.lua", "Modules/Profit/Plan.lua", "Modules/Profit/Unlearned.lua",
        "Modules/Profit/Order.lua", "Modules/Profit/Hidden.lua", "Modules/Profit/View.lua", "Modules/Profit/Report.lua", "Modules/Profit/Profit.lua",
    })
    addon.ClientFamily = "forever"
    addon.db.global = { characters = {}, vendorPrices = {} }

    local env = { addon = addon, printed = {}, stock = {}, meta = nil, open = true, line = "leatherworking" }
    env.auction = { [LEATHER] = 350, [HIDE] = 1250, [WILDVINE] = 50 }
    env.age = {}
    env.facts = { [LEGGINGS] = { sell = 11585, bind = 2 } }
    env.requests = {}
    env.cooling = {}   -- [recipeId] = the call that tells of a cooldown now
    env.names = DeepCopy(NAMES)
    env.build = "1.60.1.71139"
    env.ranks = { leatherworking = 250, tailoring = 100 }   -- the professions this character has
    env.window = {
        leatherworking = {
            [10572] = Recipe(10572, "Wild Leather Leggings", LEGGINGS, { { LEATHER, 16 }, { HIDE, 2 }, { WILDVINE, 2 } }),
            [10482] = Recipe(10482, "Cured Thick Hide", HIDE, { { RAW_HIDE, 1 }, { SALT, 1 } }, { learned = false }),
        },
    }
    local function Listed() return env.open and env.window[env.line] or nil end
    local function Count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end
    addon.Client = {
        IsOpen = function() return env.open end,
        -- As the game may do: still names the profession shown last when closed.
        GetLine = function() return env.line, 250, 300 end,
        RecipeCount = function() return Listed() and Count(Listed()) or nil end,
        RecipeBook = function()
            if not Listed() then return nil end
            return { key = env.line, count = Count(Listed()), ms = 12.4, recipes = DeepCopy(Listed()),
                     cooldownCalls = { recipe = true, spell = false } }
        end,
        RecipeCooldown = function(_, id) return env.cooling[id] end,
        KnownRecipeIds = function()
            local known = {}
            for id, r in pairs(Listed() or {}) do if r.learned then known[id] = true end end
            return known
        end,
        BuildString = function() return env.build end,
        ProfessionRank = function(_, key) if env.ranks[key] then return env.ranks[key], 300 end return 0, nil end,
        Now = function() return 5000 end,
        GetItemInfo = function(_, id) return env.names[id] end,
        ItemFacts = function(_, id)
            env.requests[id] = (env.requests[id] or 0) + 1
            local f = env.facts[id]
            if f == false then return nil end
            return f or { sell = 0, bind = 0 }
        end,
    }
    _G.Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(_, id) return env.auction[id] end,
        GetAuctionAgeByItemID = function(_, id) return env.auction[id] and (env.age[id] or 0) end,
        GetVendorPriceByItemID = function() return nil end,
    } } }
    _G.CraftLib = nil
    addon.Inventory = { ScanAll = function() return env.stock, {}, env.meta end }
    addon.Print = function(_, msg) env.printed[#env.printed + 1] = msg end
    addon.ShowDiagnosticOutput = function(_, text) env.text = text end
    function env.run(args)
        env.text, env.printed = nil, {}
        addon.Profit:RunDiagnostic(args or "")
        env.lines = {}
        for line in ((env.text or "") .. "\n"):gmatch("(.-)\n") do env.lines[#env.lines + 1] = line end
        return env.text
    end
    function env.has(line)
        for _, l in ipairs(env.lines) do if l == line then return true end end
        return false
    end
    -- The planner's own saved map of known recipes (its window was open once).
    function env.known(profKey, ids)
        local map = {}
        for _, id in ipairs(ids) do map[id] = true end
        addon.db.char.learnedRecipes[profKey] = map
    end
    return env
end

local USAGE = ". Use: /lp diag profit [auction | disenchant] [x<N>] [<amount> such as 20s or 1g50s]"
local LEGGINGS_20S = "Wild Leather Leggings: costs 82s sells for 1g 15s 85c leaves 20s 3c to 33s 85c room +16%"

T.section("amounts", function()
    local env = Setup()
    local Parse = env.addon.Profit.ParseAmount
    local function is(text, want)
        local got, why = Parse(text)
        T.check("amount: '" .. text .. "'", got == want, tostring(got) .. " " .. tostring(why))
    end
    is("150", 150) is("20s", 2000) is("1g 50s", 15000) is("1g50s", 15000)
    is("0c", 0) is("  10s  ", 1000)
    is("50s 1g", nil) is("10 5s", nil) is("1g 2g", nil)
    local got, why = Parse("")
    T.check("amount: empty", got == nil and why == "empty", tostring(why))
    got, why = Parse("   ")
    T.check("amount: blank", got == nil and why == "empty", tostring(why))
    got, why = Parse("abc")
    T.check("amount: not understood", got == nil and why == "did not understand 'abc'", tostring(why))
end)

T.section("args", function()
    local env = Setup()
    local Parse = env.addon.Profit.ParseArgs
    local function shows(name, input, mode, minLeave, crafts)
        local o, err = Parse(input)
        T.check(name, o and o.mode == mode and o.minLeave == minLeave and o.crafts == crafts, o and Dump(o) or err)
    end
    shows("args: defaults from the profile", "", "vendor", 1000, nil)
    shows("args: auction x5 20s", "auction x5 20s", "auction", 2000, 5)
    shows("args: any order, extra spaces", "  1g50s   x10000  vendor ", "vendor", 15000, 10000)
    shows("args: 1g50s", "1g50s", "vendor", 15000, nil)
    shows("args: 2g3s4c", "2g3s4c", "vendor", 20304, nil)
    shows("args: 0", "0", "vendor", 0, nil)
    shows("args: 150 is copper", "150", "vendor", 150, nil)
    shows("args: 1g 50s in two words", "1g 50s", "vendor", 15000, nil)
    shows("args: three coins in three words, others between", "2g auction 3s x5 4c", "auction", 20304, 5)
    shows("args: a smaller coin after two in one word", "1g50s 20c", "vendor", 15020, nil)
    env.addon.db.profile.profit = { minLeave = 700, mode = "auction" }
    shows("args: the profile's own values", "", "auction", 700, nil)
    shows("args: vendor over the profile", "vendor", "vendor", 700, nil)
    shows("args: disenchant", "x3 disenchant 1g", "disenchant", 10000, 3)
    for _, word in ipairs({ "bank", "x0", "x10001", "x", "20s1g", "s", "1.5g", "-5", "20x" }) do
        local o, err = Parse("auction " .. word)
        T.check("args: not understood: " .. word,
            o == nil and err == "diag profit: did not understand '" .. word .. "'" .. USAGE, err)
    end
    for input, word in pairs({ ["20s 30s"] = "30s", ["20s 1g"] = "1g", ["150 20s"] = "20s", ["20s 150"] = "150",
            ["150 200"] = "200", ["0 0"] = "0", ["1g20c 50s"] = "50s", ["1g 50s 20s"] = "20s" }) do
        local o, err = Parse(input)
        T.check("args: two amounts that are not one: " .. input,
            o == nil and err == "diag profit: did not understand '" .. word .. "'" .. USAGE, err or Dump(o))
    end
end)

T.section("run, window open", function()
    local env = Setup()
    env.run("20s")
    local want = {
        "diag profit: leatherworking sell to=vendor a craft must leave at least 20s",
        "book: build 1.60.1.71139 recipes=2 learned=1 read in 12 ms",
        "books saved: leatherworking - reagents are made only through learned recipes of these; open a profession and run the command to add its book",
        "not learned: listed 1, needs a specialization 0, currency setting off 0, not confirmed 0, not in the recipe data 1",
        "prices: Auctionator=yes TSM=no; auction prices of today from Auctionator: 3 of the 3 reagents of these recipes that have an auction price",
        "pay at most: from the prices shown here; the figures of one recipe belong together",
        "  buying all: holds when every auction reagent is bought at or under its figure; if only this one is missing: the rest at the prices shown; never above, buying all: past it the craft loses money",
        "  leaves A to B: A when every reagent costs its buying-all figure, B at the prices shown; room: how much all auction prices together may rise (or must fall, with a minus)",
        "  owned reagents count at the price shown, not as free",
        "recipes that leave at least, at the prices shown: 0c 1, 5s 1, 10s 1, 20s 1, 50s 0",
        "== Earns today (1) ==",
        LEGGINGS_20S,
        "  16 x Thick Leather at 3s 50c (Auctionator, today) market | pay at most buying all 4s 9c | if only this one is missing 4s 36c | never above, buying all, 4s 94c | have 0",
        "  2 x Cured Thick Hide at 12s 50c (Auctionator, today) market | pay at most buying all 14s 61c | if only this one is missing 19s 42c | never above, buying all, 17s 66c | have 0",
        "  2 x Wildvine at 50c (Auctionator, today) market | pay at most buying all 58c | if only this one is missing 7s 42c | never above, buying all, 70c | have 0",
        "== Earns when prices fall (0) ==",
        "== Cannot be judged (0) ==",
        "== Never leaves 20s (0) ==",
        "== Book facts (to confirm in game) ==",
        "recipes with an output item: 2",
        "making several a craft: 0",
        "with a range: 0",
        "with a cooldown: 0 (calls: GetRecipeCooldown=yes GetSpellBaseCooldown=no)",
        "with a non-item reagent: 0",
        "Cured Thick Hide (10482) in the book: yes",
        "Wild Leather Leggings (10572): output=8212 count=1-1 reagents=16 x 4304, 2 x 8172, 2 x 8153 cooldown=no learned=yes",
        "bound reagents met: none",
    }
    T.eq("run: number of lines", #env.lines, #want)
    for i, line in ipairs(want) do T.eq("run: line " .. i, env.lines[i], line) end
    T.check("run: one line says the output is ready", #env.printed == 1
        and env.printed[1] == "diag profit: output ready - copy it from the window that opened.", env.printed[1])
    T.check("run: plain ASCII, never the word limit",
        env.text and not env.text:find("[\128-\255]") and not env.text:lower():find("limit", 1, true))
    if arg and arg[1] == "show" then print(env.text) end

    env.run("")
    T.eq("run: the profile's 10s without arguments", env.lines[1],
        "diag profit: leatherworking sell to=vendor a craft must leave at least 10s")
    T.eq("run: a book read before says when", env.lines[2],
        "book: build 1.60.1.71139 recipes=2 learned=1 saved book of day 5000")
    env.run("bank")
    T.check("run: a word not understood opens no window", env.text == nil and #env.printed == 1
        and env.printed[1] == "diag profit: did not understand 'bank'" .. USAGE, env.printed[1])
end)

T.section("run, window closed", function()
    local env = Setup()
    env.open = false
    env.run("")
    T.check("run: nothing read yet says so", env.text == nil and #env.printed == 1
        and env.printed[1] == "diag profit: open a profession window once, then run it again.", env.printed[1])

    env.open = true
    env.run("20s")
    env.known("leatherworking", { 10572 })
    env.open = false
    env.run("20s")
    T.eq("run: window closed uses the profession read last", env.lines[1],
        "diag profit: leatherworking sell to=vendor a craft must leave at least 20s")
    T.eq("run: window closed names the saved book", env.lines[2],
        "book: build 1.60.1.71139 recipes=2 learned=1 saved book of day 5000")
    T.check("run: window closed gives the same row", env.has(LEGGINGS_20S))
    T.check("run: window closed keeps which cooldown calls there were",
        env.has("with a cooldown: 0 (calls: GetRecipeCooldown=yes GetSpellBaseCooldown=no)"))

    env.addon.db.global.profitBooks.leatherworking.cooldownCalls = nil
    env.run("20s")
    T.check("run: and the head says cooldowns are not known", env.has("cooldowns not known: the game offers no call "
        .. "for them; a recipe with a cooldown may be used to make a reagent"))
    T.check("run: a book that did not note the cooldown calls says ?",
        env.has("with a cooldown: 0 (calls: GetRecipeCooldown=? GetSpellBaseCooldown=?)"))

    -- Read under another game build: not used until its window is open again.
    env.build = "1.60.1.80000"
    env.run("20s")
    T.check("run: a shown book of another build gives one line and no window", env.text == nil and #env.printed == 1
        and env.printed[1] == "diag profit: the recipes of leatherworking were read by another game or addon version"
            .. " - open its window, then run it again.", env.printed[1])
    env.open = true
    local list = env.addon.Client.RecipeBook
    env.addon.Client.RecipeBook = function() return nil end
    env.run("20s")
    T.check("run: nor when the open window gives no list yet", env.text == nil and #env.printed == 1)
    env.addon.Client.RecipeBook = list
    env.run("20s")
    T.check("run: read again with the window open", env.has(LEGGINGS_20S)
        and env.lines[2] == "book: build 1.60.1.80000 recipes=2 learned=1 read in 12 ms", env.lines[2])

    -- Dropped since: the profession read last is no longer this character's.
    env.open, env.ranks.leatherworking = false, nil
    env.run("20s")
    T.check("run: a dropped profession read last is not shown", env.text == nil and #env.printed == 1
        and env.printed[1] == "diag profit: open a profession window once, then run it again.", env.printed[1])
    env.ranks.leatherworking = 250

    -- Nothing known of what is learned (the planner never saw the window).
    env.addon.db.char.learnedRecipes.leatherworking = nil
    env.run("20s")
    T.check("run: no learned recipe known is said", env.has("no learned recipe known: open the profession window and run the command again")
        and not env.text:find("== Earns", 1, true), env.text)
    env.known("leatherworking", { 10572 })

    -- A linked or guild list: no key, so it is treated as a closed window.
    env.open, env.line = true, nil
    env.run("20s")
    T.eq("run: someone else's list uses the profession read last", env.lines[1],
        "diag profit: leatherworking sell to=vendor a craft must leave at least 20s")
    T.check("run: and judges what this character knows", env.has(LEGGINGS_20S))
end)

T.section("run, not Forever", function()
    local env = Setup()
    env.addon.ClientFamily = "classic"
    env.run("auction")
    T.check("run: not Forever prints one line", env.text == nil and #env.printed == 1
        and env.printed[1] == "diag profit: this report is for WoW Forever.", env.printed[1])
    T.check("run: and reads nothing", env.addon.db.global.profitBooks == nil and next(env.requests) == nil)
end)

T.section("loading", function()
    local env = Setup()
    env.facts[WILDVINE] = false
    env.run("20s")
    T.check("run: items loading are counted in the head",
        env.has("items or names loading: 1 - run the command again in a moment"), env.text)
    T.check("run: the recipe waits, without a figure", env.has(
        "Wild Leather Leggings: cannot be judged - data for Wildvine still loading: run the command again")
        and not env.text:find("sells for", 1, true))
    T.eq("run: a loading item is asked for once a run", env.requests[WILDVINE], 1)
    env.facts[WILDVINE] = nil
    env.run("20s")
    T.check("run: judged once the data is there", env.has(LEGGINGS_20S)
        and not env.text:find("names loading", 1, true))
end)

T.section("names", function()
    local env = Setup()
    env.run("20s")
    -- A later login: the facts are saved, the client has no name yet.
    env.requests = {}
    env.names[LEATHER], env.names[HIDE] = nil, nil
    env.run("20s")
    T.check("names: items without a name are counted", env.has("items or names loading: 2 - run the command again in a moment"),
        env.text)
    T.check("names: the id stands in", env.text:find("  16 x item 4304 at 3s 50c", 1, true) ~= nil)
    T.check("names: their data is asked for, once", env.requests[LEATHER] == 1 and env.requests[HIDE] == 1
        and env.requests[WILDVINE] == nil, Dump(env.requests))

    env = Setup()
    env.facts[WILDVINE], env.names[WILDVINE] = false, nil
    env.run("20s")
    T.check("names: an item without data and name counts once", env.has("items or names loading: 1 - run the command again in a moment"),
        env.text)
    T.eq("names: and is asked for once", env.requests[WILDVINE], 1)

    env = Setup()
    env.auction[RAW_HIDE], env.auction[SALT] = 200, 100
    env.window.leatherworking[10572].name = nil
    env.window.leatherworking[10482].name = nil
    env.window.leatherworking[10482].learned = true
    env.run("20s")
    T.check("names: a recipe without a name shows its id", env.text and env.text:find("\nrecipe 10572: costs ", 1, true) ~= nil
        and env.text:find("  makes 2 x Cured Thick Hide with recipe 10482", 1, true) ~= nil, env.text)
end)

T.section("what this character cannot use", function()
    -- Making the hide would cost 3s: used only by a character who learned it.
    local env = Setup()
    env.auction[RAW_HIDE], env.auction[SALT] = 200, 100
    env.run("20s")
    T.check("maker: a recipe not learned makes no reagent", env.has(LEGGINGS_20S)
        and not env.text:find("makes 2 x Cured", 1, true), env.text)
    T.check("maker: a recipe not learned is not judged", not env.text:find("\nCured Thick Hide:", 1, true))
    env.window.leatherworking[10482].learned = true
    env.run("20s")
    T.check("maker: once learned it is used", env.has("  makes 2 x Cured Thick Hide with Cured Thick Hide; or buy it for at most 4s 56c")
        and env.text:find("Wild Leather Leggings: costs 63s ", 1, true) ~= nil, env.text)

    -- The book was read while the recipe was ready; now the game tells its cooldown.
    env.cooling[10482] = "recipe"
    env.run("20s")
    T.check("cooldown: told later, it makes no reagent any more", env.has(LEGGINGS_20S)
        and not env.text:find("  makes ", 1, true), env.text)
    T.check("cooldown: named with the call that told", env.has("  Cured Thick Hide (recipe)")
        and env.has("with a cooldown: 1 (calls: GetRecipeCooldown=yes GetSpellBaseCooldown=no)"))
    env.cooling = {}
    env.known("leatherworking", { 10572, 10482 })
    env.open = false
    env.run("20s")
    T.check("cooldown: kept for the closed window", env.has(LEGGINGS_20S) and env.has("  Cured Thick Hide (recipe)"), env.text)

    -- The names stand in order, whether learned or not.
    env = Setup()
    env.window.leatherworking[10482].cooldown, env.window.leatherworking[10482].cooldownBy = true, "spell"
    env.window.leatherworking[7] = Recipe(7, "Another", 700, { { SALT, 1 } }, { cooldown = true, cooldownBy = "charges" })
    env.run("20s")
    T.check("cooldown: names sorted, not learned ones too", env.has("  Another (charges), Cured Thick Hide (spell)"), env.text)

    -- The recipe stands in the book of another profession, read by another character.
    env = Setup()
    env.auction[RAW_HIDE], env.auction[SALT] = 200, 100
    env.addon.db.global.profitBooks = { tailoring = { version = 1, build = "1.60.1.71139", count = 1, savedAt = 1, recipes = {
        [10482] = Recipe(10482, "Cured Thick Hide", HIDE, { { RAW_HIDE, 1 }, { SALT, 1 } }, { learned = false }) } } }
    env.addon.db.global.profitBooks.tailoring.recipes[10482].learned = nil
    env.window.leatherworking[10482] = nil
    env.run("20s")
    T.check("other profession: a recipe this character does not know makes no reagent", env.has(LEGGINGS_20S)
        and not env.text:find("  makes ", 1, true), env.text)
    T.check("other profession: its book is named", env.has("books saved: leatherworking, tailoring - reagents are made only "
        .. "through learned recipes of these; open a profession and run the command to add its book"))
    env.known("tailoring", { 10482 })
    env.run("20s")
    T.check("other profession: once known it is used",
        env.text:find("  makes 2 x Cured Thick Hide with Cured Thick Hide", 1, true) ~= nil, env.text)

    -- Tailoring dropped: the planner's saved map still says learned.
    env.ranks.tailoring = nil
    env.run("20s")
    T.check("dropped profession: makes no reagent", env.has(LEGGINGS_20S)
        and not env.text:find("  makes ", 1, true), env.text)
    T.check("dropped profession: the planner's map is left alone",
        env.addon.db.char.learnedRecipes.tailoring[10482] == true)

    -- Tailoring's book is of another game build.
    env.ranks.tailoring = 100
    env.run("20s")
    local OLD = "  not used, read by another game or addon version: tailoring - open their windows and run the command again"
    T.check("other build: no line while every book is of this one", not env.text:find("another game or addon version", 1, true))
    env.addon.db.global.profitBooks.tailoring.build = "1.60.1.71037"
    env.run("20s")
    T.check("other build: makes no reagent", env.has(LEGGINGS_20S) and not env.text:find("  makes ", 1, true), env.text)
    T.check("other build: named under the books line", env.lines[3]:find("^books saved: leatherworking, tailoring ") ~= nil
        and env.lines[4] == OLD, env.lines[4])
    env.addon.db.global.profitBooks.tailoring.build = "1.60.1.71139"
    env.addon.db.global.profitBooks.tailoring.version = nil
    env.run("20s")
    T.check("other reader version: treated the same", env.has(LEGGINGS_20S) and env.lines[4] == OLD, env.lines[4])
    env.ranks.tailoring = nil
    env.run("20s")
    T.check("other build: a profession this character lacks has no window to open",
        not env.text:find("another game or addon version", 1, true))

    -- Salt was seen at a merchant by another character only.
    env = Setup()
    env.window.leatherworking[10572].reagents[3] = { itemId = SALT, count = 2 }
    env.addon.db.global.vendorPrices[SALT] = 50
    env.addon.db.global.characters[OTHER] = { professions = {}, craftChoices = {}, vendorPrices = { [SALT] = 50 } }
    env.run("20s")
    T.check("merchant: another character's record is no price", env.has("Wild Leather Leggings: cannot be judged - "
        .. "no price for Salt: scan the auction house, or open the merchant that sells it")
        and not env.text:find("sells for", 1, true), env.text)
    env.addon.db.global.characters[ME].vendorPrices[SALT] = 50
    env.run("20s")
    T.check("merchant: this character's own is", env.has("  2 x Salt at 50c (your merchant) fixed | have 0"), env.text)
end)

T.section("ages, bound reagents, stock", function()
    local env = Setup()
    env.age[LEATHER] = 2
    env.facts[WILDVINE] = { sell = 40, bind = 1 }
    env.stock = { [WILDVINE] = 6, [LEATHER] = 16 }
    env.meta = { bagsOnly = true }
    env.run("20s x4")
    T.check("ages: only prices of today are counted as such", env.has("prices: Auctionator=yes TSM=no; auction prices of today "
        .. "from Auctionator: 2 of the 3 reagents of these recipes that have an auction price"), env.lines[4])
    T.check("ages: an older price shows its age",
        env.text:find("  16 x Thick Leather at 3s 50c (Auctionator, 2 days old) market", 1, true) ~= nil)
    T.check("bound: met and listed", env.has("bound reagents met: 8153=1"))
    T.check("bound: the row says how far the stock goes",
        env.has("  holds for 3 crafts only: Wildvine cannot be bought, only what you have counts"), env.text)
    T.check("stock: bags only is said", env.has("stock: bags only - install Syndicator to count the bank and alts"))
    T.check("crafts: totals of the number asked for",
        env.has("  for 4 crafts: Thick Leather need 64 have 16 to buy 48"), env.text)

    -- A recipe that cannot be judged asks for no item data of its reagents.
    env = Setup()
    env.window.leatherworking[7] = Recipe(7, "Odd", 700, { { 701, 0 } }, { odd = "no count" })
    env.run("20s")
    T.check("odd: listed with its reason", env.has("Odd: cannot be judged - the game does not say how many items it needs or makes"), env.text)
    T.check("odd: its reagents' data is not asked for", env.requests[701] == nil)
    env.window.leatherworking[7] = nil
    env.window.leatherworking[10572].odd = "no count"
    env.window.leatherworking[10572].reagents[3].count = nil
    env.run("20s")
    T.check("odd: a reagent without a count still gives a report", env.text and env.text:find("2 x 8172, ? x 8153", 1, true) ~= nil,
        env.text)
end)

T.section("auction", function()
    local env = Setup()
    env.auction[LEGGINGS] = 15000
    env.run("auction 20s")
    T.check("auction: 5% cut, and what the vendor would leave", env.text:find(
        "Wild Leather Leggings: costs 82s sells for 1g 42s 50c (Auctionator, today) leaves 20s 16c to 60s 50c", 1, true) ~= nil
        and env.text:find("(if it does not sell: a vendor pays 1g 15s 85c, leaves -6s 49c to 33s 85c, "
            .. "and the auction deposit is lost)", 1, true) ~= nil, env.text)
    if arg and arg[1] == "show" then print(env.text) end

    env = Setup()
    env.facts[LEGGINGS] = { sell = 0, bind = 2 }
    env.run("auction 20s")
    T.check("auction: no price for the crafted item", env.has("Wild Leather Leggings: cannot be judged - no auction price "
        .. "for Wild Leather Leggings, and no vendor buys it: scan the auction house"), env.text)
end)

T.section("sources disagree", function()
    local env = Setup()
    env.auction[LEATHER], env.age[LEATHER] = 700, 1
    _G.TSM_API = { GetCustomPriceValue = function(source, item)
        if source == "DBMinBuyout" and item == "i:" .. LEATHER then return 350 end
    end }
    env.run("20s")
    T.check("disagree: the first line says what the dearer price leaves", env.has(LEGGINGS_20S
        .. ", sources disagree on Thick Leather: at the dearer price it leaves -22s 15c"), env.text)
    _G.TSM_API = nil
end)

T.section("nothing is written", function()
    local env = Setup()
    env.run("")
    env.known("leatherworking", { 10572 })
    local db = env.addon.db
    local function Characters()   -- without the profession read last, the one thing a run notes there
        local copy = DeepCopy(db.global.characters)
        for _, record in pairs(copy) do record.profitLast = nil end
        return Dump(copy)
    end
    local book, profile, char = Dump(db.global.profitBooks), Dump(db.profile), Dump(db.char)
    local characters = Characters()
    env.run("auction x3 20s")
    T.eq("args are not saved: the profile is unchanged", Dump(db.profile), profile)
    T.eq("run: the saved book is unchanged", Dump(db.global.profitBooks), book)
    T.eq("run: the character's data is unchanged", Dump(db.char), char)
    T.check("run: learned is not in the saved book", db.global.profitBooks.leatherworking.recipes[10572].learned == nil)
    env.open = false
    env.run("5s")
    T.check("run: nor with the window closed", Dump(db.global.profitBooks) == book and Dump(db.profile) == profile
        and Dump(db.char) == char)
    T.eq("run: the planner's data of the characters is unchanged", Characters(), characters)
    T.eq("run: only the profession read last is noted", db.global.characters[ME].profitLast, "leatherworking")
end)

-- Gauntlets of blue item level 45 (one shard), boots of green 53 (dust, essence, shard), a
-- helm that binds when picked up, and a bag. Every material has a price of today.
local SHARD, DREAM, ESSENCE, BRILLIANT = 11177, 11176, 16202, 14343
local GAUNTLETS, GREEN_BOOTS, HELM, BAG = 8347, 8348, 8349, 8350
local function Disenchanting()
    local env = Setup()
    local list = env.window.leatherworking
    list[1] = Recipe(1, "Dragonscale Gauntlets", GAUNTLETS, { { LEATHER, 24 } })
    list[2] = Recipe(2, "Green Boots", GREEN_BOOTS, { { LEATHER, 2 } })
    list[3] = Recipe(3, "Bound Helm", HELM, { { LEATHER, 1 } })
    list[4] = Recipe(4, "Bag", BAG, { { LEATHER, 1 } })
    local function Gear(quality, level, bind)
        return { sell = 4000, bind = bind or 2, quality = quality, level = level, class = 4 }
    end
    env.facts[GAUNTLETS], env.facts[GREEN_BOOTS], env.facts[HELM] = Gear(3, 45), Gear(2, 53), Gear(3, 45, 1)
    env.facts[BAG] = { sell = 4000, bind = 0, quality = 1, level = 45, class = 1 }
    env.facts[LEGGINGS] = { sell = 11585, bind = 2, quality = 2, level = 50, class = 4 }   -- 46-50: no price
    env.auction[SHARD], env.auction[DREAM], env.auction[ESSENCE], env.auction[BRILLIANT] = 20000, 1200, 9000, 30000
    for id, name in pairs({ [SHARD] = "Small Radiant Shard", [DREAM] = "Dream Dust", [ESSENCE] = "Lesser Eternal Essence",
            [BRILLIANT] = "Small Brilliant Shard", [11175] = "Greater Nether Essence", [11178] = "Large Radiant Shard" }) do
        env.names[id] = name
    end
    for id, r in pairs(list) do env.names[r.output] = r.name end
    env.addon.db.global.profitYourPrices = {}
    env.addon.Client.AuctionHouseKey = function() return "eu-pvp Alliance" end
    return env
end

T.section("disenchant: the report", function()
    local env = Disenchanting()
    env.run("disenchant 20s")
    T.eq("line 1", env.lines[1], "diag profit: leatherworking sell to=disenchant a craft must leave at least 20s")
    T.check("left out", env.has("left out: cannot be disenchanted 1, bind when picked up 1, not known yet 0"), env.text)
    -- 20000 less 5%
    T.check("a row and its material", env.text:find("\nDragonscale Gauntlets: costs 84s disenchants for 1g 90s leaves "
        .. "[^\n]* to 1g 6s room [^\n]*\n  disenchants into: 100%% 1 x Small Radiant Shard at 2g %(Auctionator, today%)\n"), env.text)
    -- floor((525 x 1200 + 66 x 9000 + 6 x 30000) x 95 / 20000) = 6669
    T.check("three materials", env.text:find("\nGreen Boots: costs 7s disenchants for 66s 69c leaves ", 1, true) and env.text:find(
        "\n  disenchants into: 75% 2-5 x Dream Dust at 12s (Auctionator, today)"
        .. "\n  disenchants into: 22% 1-2 x Lesser Eternal Essence at 90s (Auctionator, today)"
        .. "\n  disenchants into: 3% 1 x Small Brilliant Shard at 3g (Auctionator, today)\n", 1, true), env.text)
    T.check("one without a price", env.has("Wild Leather Leggings: cannot be judged - no price for Greater Nether Essence, "
        .. "which it disenchants into: scan the auction house"), env.text)
    T.check("Auctionator without the call", env.has("check against Auctionator: not available"))
    T.check("plain ASCII", not env.text:find("[\128-\255]"))
    if arg and arg[1] == "show" then print(env.text) end

    env.ranks.enchanting = 1
    env.run("disenchant 20s")
    T.check("with Enchanting the bound one counts", env.text:find("\nBound Helm: costs 3s 50c disenchants for 1g 90s ", 1, true)
        and env.has("left out: cannot be disenchanted 1, bind when picked up 0, not known yet 0"), env.text)

    env.age[SHARD] = 4
    env.run("disenchant 20s")
    T.check("a price too old", env.has("Dragonscale Gauntlets: cannot be judged - price of Small Radiant Shard is 4 days old: "
        .. "scan the auction house"), env.text)
    env.names[SHARD], env.age[SHARD] = nil, nil
    env.run("disenchant 20s")
    T.check("a material without a name yet is waited for", env.has("items or names loading: 1 - run the command again in a moment"),
        env.text)
end)

T.section("disenchant: vendor and auction reports know nothing of it", function()
    local texts = {}
    for _, with in ipairs({ false, true }) do
        local env = Disenchanting()
        env.auction[GAUNTLETS] = 30000
        if with then
            env.ranks.enchanting = 300
            for _, id in ipairs({ SHARD, DREAM, ESSENCE, BRILLIANT, 11175, 11178 }) do
                T.check("fixture: his own price", env.addon.ProfitPrices:SetYours(id, 77777))
            end
            _G.Auctionator.API.v1.GetDisenchantPriceByItemID = function() error("nobody asks") end
        else
            for _, id in ipairs({ SHARD, DREAM, ESSENCE, BRILLIANT }) do env.auction[id] = nil end
        end
        for _, mode in ipairs({ "vendor", "auction" }) do
            local text = env.run(mode .. " x2 20s")
            T.check(mode .. ": not a word", text and not text:find("isenchant", 1, true) and not text:find("own prices", 1, true), text)
            if with then T.eq(mode .. ": the same to the byte", text, texts[mode]) else texts[mode] = text end
        end
    end
end)

T.section("disenchant: his own price of a material", function()
    local env = Disenchanting()
    local addon, Profit = env.addon, env.addon.Profit
    local calls = 0
    local judge = addon.ProfitEngine.Judge
    addon.ProfitEngine.Judge = function(ctx) calls = calls + 1; return judge(ctx) end
    local function Look(mode)
        local state = Profit:TabState("leatherworking", { mode = mode })
        assert(state.kind == "ok", state.message or state.kind)
        for _, row in ipairs(state.result.rows) do if row.recipe.id == 1 then return row, state.head end end
    end
    local row, head = Look("disenchant")
    T.check("before", row.S == 19000 and head.yoursCount == 0, row.S)
    T.check("typed", addon.ProfitPrices:SetYours(SHARD, 10000) == true)
    row, head = Look("disenchant")
    T.check("it moves the figure", row.S == 9500 and row.disenchant.outcomes[1].info.yours == true, row.S)
    T.eq("and is named among his prices", table.concat(head.yours, ","), tostring(SHARD))
    for _, mode in ipairs({ "vendor", "auction" }) do
        row, head = Look(mode)
        T.check(mode .. ": the side has it, the head does not", row.disenchant.S == 9500 and head.yoursCount == 0, head.yoursCount)
    end
    env.run("disenchant 20s")
    T.check("the report counts it", env.text:find("; your own prices: 1\n", 1, true)
        and env.has("  disenchants into: 100% 1 x Small Radiant Shard at 1g (your price, typed 1970-01-01)"), env.text)
    addon.ProfitPrices:SetYours(SHARD, nil)
    row, head = Look("disenchant")
    T.check("cleared: as before", row.S == 19000 and head.yoursCount == 0, row.S)

    local before = calls
    Look("disenchant")
    T.eq("kept", calls, before)
    local function Helm(state)
        for _, r in ipairs(state.result.rows) do if r.recipe.id == 3 then return r end end
    end
    T.eq("bound, no Enchanting", Helm(Profit:TabState("leatherworking", { mode = "disenchant" })).reason.why, "bound")
    env.ranks.enchanting = 0
    Look("disenchant")
    T.eq("rank 0 is none", calls, before)
    env.ranks.enchanting = 1
    local state = Profit:TabState("leatherworking", { mode = "disenchant" })
    T.eq("learned: judged anew", calls, before + 1)
    T.eq("and the bound one counts", Helm(state).S, 19000)
end)

T.section("disenchant: each price and each answer is read once a run", function()
    local env = Disenchanting()
    local addon, asked = env.addon, {}
    env.window.leatherworking[5] = Recipe(5, "Gauntlets again", GAUNTLETS, { { LEATHER, 3 } })
    local function Count(module, name, idAt)
        local real = module[name]
        module[name] = function(...)
            local key = name .. " " .. tostring((select(idAt, ...)))
            asked[key] = (asked[key] or 0) + 1
            return real(...)
        end
    end
    Count(addon.ProfitDisenchant, "Of", 1)
    Count(addon.ProfitPrices, "BuyMarket", 2)
    Count(addon.Client, "ProfessionRank", 2)
    for _, mode in ipairs({ "vendor", "auction", "disenchant" }) do
        asked = {}
        env.run(mode)
        T.check(mode, asked["Of " .. GAUNTLETS] == 1 and asked["BuyMarket " .. SHARD] == 1
            and asked["ProfessionRank enchanting"] == 1, Dump(asked))
    end
end)

T.section("disenchant: the check against Auctionator", function()
    local env = Disenchanting()
    local list = env.window.leatherworking
    -- 100 items of one shard each, at 1g: ours is the shard's price
    for i = 1, 100 do
        list[100 + i] = Recipe(100 + i, "Piece " .. i, 9000 + i, { { LEATHER, 1 } })
        env.names[9000 + i] = "Piece " .. i
        env.facts[9000 + i] = { sell = 1, bind = 2, quality = 3, level = 45, class = 4 }
    end
    list[300] = Recipe(300, "Piece 1 again", 9001, { { LEATHER, 2 } })
    env.auction[SHARD] = 10000
    env.age[SHARD] = 9   -- too old to count, but the check compares like with like
    env.addon.ProfitPrices:SetYours(SHARD, 500)
    local theirs = {}
    _G.Auctionator.API.v1.GetDisenchantPriceByItemID = function(_, id) return theirs[id] end
    for i = 1, 100 do theirs[9000 + i] = 9500 end
    -- (75 x 7 x 1200 + 22 x 3 x 9000 + 3 x 2 x 30000) / 200 = 7020, less 5%
    theirs[GREEN_BOOTS] = 6669
    env.run("disenchant 20s")
    T.check("a cut they take shows as the ratio", env.has(
        "check against Auctionator: 101 items compared, 101 alike, usual ratio 0.95"), env.lines[13])
    T.check("and lists none", not env.text:find(": ours ", 1, true))

    theirs[9007] = 4000
    env.run("disenchant 20s")
    T.check("one of another band", env.has("check against Auctionator: 101 items compared, 100 alike, usual ratio 0.95")
        and env.has("  Piece 7: ours 1g, Auctionator 40s"), env.text)

    theirs[9008] = 0
    theirs[9009] = nil
    env.auction[BRILLIANT] = nil
    env.run("disenchant 20s")
    T.check("without a price or a value: not compared", env.has(
        "check against Auctionator: 98 items compared, 97 alike, usual ratio 0.95"), env.text)

    for i = 1, 100 do theirs[9000 + i] = nil end
    env.run("disenchant 20s")
    T.check("nothing to compare", env.has("check against Auctionator: 0 items compared"), env.text)

    -- an even number: the ratio lies between the two in the middle
    theirs[9001], theirs[9002], theirs[9003], theirs[9004] = 9000, 9400, 9600, 20000
    env.run("disenchant 20s")
    T.check("four", env.has("check against Auctionator: 4 items compared, 2 alike, usual ratio 0.95")
        and env.has("  Piece 1: ours 1g, Auctionator 90s") and env.has("  Piece 4: ours 1g, Auctionator 2g"), env.text)
    local far, near = env.text:find("  Piece 4: ours", 1, true), env.text:find("  Piece 1: ours", 1, true)
    T.check("the furthest first", far and near and far < near)

    -- a few copper: a copper lost by rounding is no other figure, two are
    env.auction[SHARD] = 11
    theirs[9001], theirs[9002], theirs[9003], theirs[9004], theirs[9005] = 10, 10, 10, 9, 8
    env.run("disenchant 20s")
    T.check("rounding is not listed", env.has("check against Auctionator: 5 items compared, 4 alike, usual ratio 0.91")
        and env.has("  Piece 5: ours 11c, Auctionator 8c") and not env.text:find("  Piece 4: ours", 1, true), env.text)
end)

T.section("slash", function()
    local env = Setup()
    local addon = env.addon
    _G.LibStub = function() return { NewAddon = function(_, a) return a end } end
    assert(loadfile("Core/Init.lua"))("LazyProf", addon)
    addon.Print = function(_, msg) env.printed[#env.printed + 1] = msg end
    addon.ShowDiagnosticOutput = function(_, text) env.text = text end
    addon:SlashCommand("diag profit 20s")
    T.check("slash: /lp diag profit 20s shows the report", env.text and env.text:find("\n" .. LEGGINGS_20S .. "\n", 1, true) ~= nil)

    local got = {}
    addon.Profit.RunDiagnostic = function(_, args) got[#got + 1] = args end
    addon:SlashCommand("diag profit auction x2")
    addon:SlashCommand("diag profit")
    addon:SlashCommand("Diag Profit AUCTION")
    T.eq("slash: /lp diag profit auction x2 reaches the report", got[1], "auction x2")
    T.eq("slash: without arguments", got[2], "")
    T.eq("slash: capitals", got[3], "auction")

    local HELP = "Diagnostics: /lp diag profit [auction | disenchant] [x<N>] [<amount>] - your learned recipes judged for profit, "
        .. "with the most to pay per reagent."
    local function listed()
        env.printed = {}
        addon:SlashCommand("diag")
        for _, line in ipairs(env.printed) do if line == HELP then return true end end
        return false
    end
    T.check("slash: the diag help names the command on Forever", listed())
    addon.ClientFamily = "classic"
    T.check("slash: and on no other client", not listed())
end)

T.section("an error still gives text to paste", function()
    local env = Setup()
    env.addon.Client.RecipeBook = function() error("no such call") end
    env.run("20s")
    T.check("error: reading the book", env.text ~= nil and env.lines[1] == "diag profit: 20s"
        and env.lines[2]:find("^SECTION ERROR: profit: .*no such call") ~= nil, env.text)
    env = Setup()
    env.addon.ProfitEngine.Judge = function() error("broken") end
    env.run("")
    T.check("error: judging", env.text ~= nil and env.text:find("SECTION ERROR: profit: .*broken") ~= nil, env.text)
end)

T.section("your price", function()
    local env = Setup()
    env.addon.db.global.profitYourPrices = {}
    env.addon.Client.AuctionHouseKey = function(_, atHouse) return atHouse and "eu-pvp Horde" or "eu-pvp Alliance" end
    T.check("yours: set", env.addon.ProfitPrices:SetYours(LEATHER, 360) == true)
    env.run("20s")
    T.check("yours: the report shows the own price with its label", env.text:find(
        "  16 x Thick Leather at 3s 60c (your price, typed 1970-01-01) market |", 1, true) ~= nil, env.text)
    T.check("yours: counted apart from Auctionator", env.has("prices: Auctionator=yes TSM=no; auction prices of today from "
        .. "Auctionator: 2 of the 3 reagents of these recipes that have an auction price; your own prices: 1"), env.text)

    local addon = env.addon
    _G.LibStub = function() return { NewAddon = function(_, a) return a end } end
    assert(loadfile("Core/Init.lua"))("LazyProf", addon)
    addon.Print = function(_, msg) env.printed[#env.printed + 1] = msg end
    addon.ShowDiagnosticOutput = function(_, text) env.text = text end
    T.eq("yours: AUCTION_HOUSE_SHOW is handled", addon.OnAuctionHouseShown ~= nil, true)
    addon:OnAuctionHouseShown()
    T.eq("yours: the auctioneer's house is noted", addon.CharStore:Get().profitHouse, "eu-pvp Horde")
    local debugs = {}
    addon.Debug = function(_, category, msg) debugs[#debugs + 1] = category .. ": " .. msg end
    local key = addon.Client.AuctionHouseKey
    addon.Client.AuctionHouseKey = function() return nil end
    addon:OnAuctionHouseShown()
    T.eq("yours: a house not known keeps the one noted", addon.CharStore:Get().profitHouse, "eu-pvp Horde")
    T.check("yours: and says so in one debug line", #debugs == 1 and debugs[1]:find("^pricing: ") ~= nil, debugs[1])
    addon.Client.AuctionHouseKey = key
    env.run("20s")
    T.check("yours: the Horde house does not see the Alliance price", env.text:find(
        "  16 x Thick Leather at 3s 50c (Auctionator, today) market |", 1, true) ~= nil, env.text)
end)

T.section("your price is a price to buy at, never a sale price", function()
    local env = Setup()
    env.addon.db.global.profitYourPrices = {}
    env.addon.Client.AuctionHouseKey = function() return "eu-pvp Alliance" end
    env.window.leatherworking[10482].learned = true
    env.auction[RAW_HIDE], env.auction[SALT] = 300, 20
    env.facts[HIDE] = { sell = 0, bind = 0 }
    T.check("sale side: set", env.addon.ProfitPrices:SetYours(HIDE, 300) == true)
    env.run("auction 0c")
    if arg and arg[1] == "show" then print(env.text) end
    T.check("sale side: Cured Thick Hide sells at its market price, not the typed one",
        env.text:find("Cured Thick Hide: costs 3s 20c sells for 11s 87c (Auctionator, today)", 1, true) ~= nil, env.text)
    T.check("sale side: as a reagent it costs the typed price",
        env.text:find("  2 x Cured Thick Hide at 3s (your price, typed 1970-01-01)", 1, true) ~= nil, env.text)

    -- Too old and disputed as its market source says.
    env.age[HIDE] = 5
    _G.TSM_API = { GetCustomPriceValue = function(source, item)
        if source == "DBMinBuyout" and item == "i:" .. HIDE then return 5000 end
    end }
    env.run("auction 0c")
    if arg and arg[1] == "show" then print(env.text) end
    local Prices = env.addon.ProfitPrices
    local sale, buy = Prices:Market(HIDE), Prices:Lookup(HIDE)
    T.check("sale side: the market reading keeps its source, age and dispute",
        sale.yours == nil and sale.price == 5000 and sale.disagree == true and sale.dearer == 5000, sale.source)
    T.check("sale side: the cost reading is the typed price, not disputed",
        buy.yours == true and buy.price == 300 and buy.disagree == false and buy.tooOld == false, buy.source)
    T.check("sale side: no sale at the typed price in the report",
        env.text:find("Cured Thick Hide: costs [^\n]* sells for 2s 85c", 1) == nil, env.text)
    _G.TSM_API = nil
end)

-- The window's view of the same judgement: worked out once per changed input.
local function CountJudge(env)
    local E = env.addon.ProfitEngine
    local judge = E.Judge
    local calls = { n = 0 }
    E.Judge = function(ctx) calls.n = calls.n + 1; calls.ctx = ctx; return judge(ctx) end
    return calls
end

T.section("tab state: one judgement until something changes", function()
    local env = Setup()
    local Profit = env.addon.Profit
    local calls = CountJudge(env)
    local debugs = {}
    env.addon.Debug = function(_, category, msg) debugs[#debugs + 1] = category .. ": " .. msg end
    local ticks = 0
    _G.debugprofilestop = function() ticks = ticks + 3.25; return ticks end

    env.known("leatherworking", { 10572 })   -- the same learned set with the window closed
    local s = Profit:TabState("leatherworking")
    T.eq("tab: ok", s.kind, "ok")
    T.eq("tab: profession", s.profKey, "leatherworking")
    T.check("tab: rows and head", type(s.result) == "table" and s.head and s.head.profession == "leatherworking", Dump(s.head and s.head.profession))
    T.check("tab: stock is the one judged with", s.stock == env.stock and calls.ctx.stock == env.stock)
    T.eq("tab: time of the judgement", s.ms, 3.25)
    T.eq("tab: debug line", debugs[#debugs], "ui: profit tab: judged 1 recipes in 3 ms")
    T.eq("tab: defaults from the profile", calls.ctx.mode .. " " .. calls.ctx.minLeave, "vendor 1000")
    T.eq("tab: no crafts", calls.ctx.crafts, nil)
    T.eq("tab: judged once", calls.n, 1)
    T.eq("tab: the book just read from the window", s.head.book.ms, 12)
    -- The book now stands saved: no longer "read in 12 ms".
    s = Profit:TabState("leatherworking")
    T.check("tab: judged again for the head", calls.n == 2 and s.head.book.ms == nil, calls.n)
    T.check("tab: same inputs, same state", Profit:TabState("leatherworking") == s and calls.n == 2, calls.n)
    T.check("tab: same with the window closed", (function() env.open = false; return Profit:TabState("leatherworking") == s end)() and calls.n == 2, calls.n)
    env.open = true

    Profit:TabState("leatherworking", { mode = "auction" })
    T.eq("tab: another mode judges again", calls.n, 3)
    T.eq("tab: with that mode", calls.ctx.mode, "auction")
    Profit:TabState("leatherworking", { mode = "auction" })
    T.eq("tab: and keeps it", calls.n, 3)
    Profit:TabState("leatherworking", { mode = "auction", minLeave = 2000 })
    T.eq("tab: another amount judges again", calls.n, 4)
    T.eq("tab: with that amount", calls.ctx.minLeave, 2000)
    Profit:Invalidate()
    Profit:TabState("leatherworking", { mode = "auction", minLeave = 2000 })
    T.eq("tab: Invalidate judges again", calls.n, 5)

    -- A book read again (a recipe learned, a new build) is never the old judgement.
    Profit:TabState("leatherworking")
    T.eq("tab: back to the defaults", calls.n, 6)
    env.window.leatherworking[10650] = Recipe(10650, "Dragonscale Gauntlets", 8347, { { LEATHER, 24 } })
    s = Profit:TabState("leatherworking")
    T.eq("tab: a book read again judges again", calls.n, 7)
    T.eq("tab: on the new book", s.head.book.count, 3)
    local saved = env.addon.db.global.profitBooks.leatherworking
    env.known("leatherworking", { 10572, 10650 })
    env.open = false
    Profit:TabState("leatherworking")
    T.eq("tab: closed window: no longer read now, judged again", calls.n, 8)
    Profit:TabState("leatherworking")
    T.eq("tab: closed window, same book: kept", calls.n, 8)
    saved.savedAt = saved.savedAt + 1
    Profit:TabState("leatherworking")
    T.eq("tab: a saved book of another time judges again", calls.n, 9)
    _G.debugprofilestop = nil
    s = Profit:TabState("leatherworking", { minLeave = 5 })
    T.check("tab: no clock, still a state", s.kind == "ok" and s.ms == nil, Dump(s.ms))
end)

T.section("tab state: what the judgement reads beside the book", function()
    local env = Setup()
    local Profit = env.addon.Profit
    local calls = CountJudge(env)
    env.window.leatherworking[10650] = Recipe(10650, "Dragonscale Gauntlets", 8347, { { LEATHER, 24 } }, { learned = false })
    local s = Profit:TabState("leatherworking")
    local book = env.addon.db.global.profitBooks.leatherworking
    local count, savedAt = book.count, book.savedAt
    T.eq("tab: one learned", s.head.book.learned, 1)

    -- Learning a recipe changes neither the list's count nor the saved book.
    env.window.leatherworking[10650].learned = true
    s = Profit:TabState("leatherworking")
    T.check("tab: the book stood still", book == env.addon.db.global.profitBooks.leatherworking
        and book.count == count and book.savedAt == savedAt)
    T.eq("tab: a recipe learned judges again", calls.n, 2)
    T.eq("tab: with it", s.head.book.learned, 2)
    -- A recipe learned in another profession whose book can make reagents.
    env.addon.db.global.profitBooks.tailoring = { version = 1, build = env.build, count = 1, savedAt = 1,
        recipes = { [3914] = Recipe(3914, "Brown Linen Pants", 4316, { { 2996, 2 } }) } }
    env.addon.db.global.profitBooks.tailoring.recipes[3914].learned = nil
    Profit:TabState("leatherworking")
    T.eq("tab: another saved book judges again", calls.n, 3)
    env.known("tailoring", { 3914 })
    Profit:TabState("leatherworking")
    T.eq("tab: a recipe learned in another profession judges again", calls.n, 4)
    Profit:TabState("leatherworking")
    T.eq("tab: and keeps it", calls.n, 4)

    -- A cooldown noted at a capture: the book's count and time stay.
    env.cooling[10572] = "recipe"
    Profit:TabState("leatherworking")
    T.check("tab: cooldown written in place", book.recipes[10572].cooldown == true and book.count == count
        and book.savedAt == savedAt)
    T.eq("tab: a cooldown noted judges again", calls.n, 5)
    Profit:TabState("leatherworking")
    T.eq("tab: once", calls.n, 5)

    -- Read from the window or from the saved book: the head says how.
    env.addon.db.global.profitBooks.leatherworking = nil
    s = Profit:TabState("leatherworking")
    T.eq("tab: read from the window", s.head.book.ms, 12)
    T.eq("tab: judged", calls.n, 6)
    s = Profit:TabState("leatherworking")
    T.check("tab: the same book no longer read now: judged again", calls.n == 7 and s.head.book.ms == nil, calls.n)

    -- The day the prices count as "of today".
    env.addon.Client.Now = function() return 5000 + 86400 end
    Profit:TabState("leatherworking")
    T.eq("tab: a new day judges again", calls.n, 8)
    env.addon.Client.Now = function() return 5000 + 86400 + 3600 end
    Profit:TabState("leatherworking")
    T.eq("tab: the same day keeps it", calls.n, 8)
end)

T.section("the recipes of the saved books, and those of books not read", function()
    local env = Setup()
    local Profit, books = env.addon.Profit, nil
    env.addon.Professions = nil
    env.known("leatherworking", { 10572 })
    env.known("tailoring", { 3914 })
    Profit:TabState("leatherworking")
    env.open = false
    books = env.addon.db.global.profitBooks
    books.tailoring = { version = books.leatherworking.version, build = env.build, count = 2, savedAt = 1, recipes = {
        [3914] = { id = 3914, output = 4316, qmin = 1, reagents = {} }, [3915] = { id = 3915, output = 4317, qmin = 1, reagents = {} } } }
    local V = {}
    assert(loadfile("Modules/Profit/View.lua"))("LazyProf", V)
    local function Asked(id)
        local out = {}
        for i, read in ipairs({ Profit.SavedRecipes("leatherworking"),
                V.ProfitView.RecipeReader(Profit:TabState("leatherworking")) }) do
            local recipe, name = read(id)
            out[i] = (recipe and "recipe " .. recipe.id or tostring(recipe)) .. " " .. tostring(name)
        end
        return table.concat(out, ", ")
    end
    T.eq("known, own book", Asked(10572), "recipe 10572 nil, recipe 10572 nil")
    T.eq("known, another book", Asked(3914), "recipe 3914 nil, recipe 3914 nil")
    T.eq("in a book, not known", Asked(3915), "nil nil, nil nil")
    T.eq("in no book", Asked(77), "nil nil, nil nil")
    books.tailoring.build = "older"
    T.eq("a book of another build", Asked(3914), "false Tailoring, false Tailoring")
    T.eq("... and what it never held", Asked(77), "nil nil, nil nil")
    books.tailoring.build, books.tailoring.version = env.build, -1
    T.eq("a book of another reader", Asked(3914), "false Tailoring, false Tailoring")
    env.ranks.tailoring = nil
    T.eq("of a profession the character dropped: not to be opened", Asked(3914), "nil nil, nil nil")
    books.tailoring.recipes = nil
    T.eq("a book without recipes", Asked(3914), "nil nil, nil nil")
    books.leatherworking.recipes = nil
    T.eq("also when it is the own one", Profit.SavedRecipes("leatherworking")(10572), nil)
    books.leatherworking.build = "older"
    T.eq("the own book of another build: no reader", Profit.SavedRecipes("leatherworking"), nil)
end)

T.section("tab state: a price of your own or an auction house visit judges again", function()
    local env = Setup()
    local addon, Profit = env.addon, env.addon.Profit
    addon.db.global.profitYourPrices = {}
    addon.Client.AuctionHouseKey = function() return "eu-pvp Alliance" end
    local calls = CountJudge(env)
    Profit:TabState("leatherworking")
    T.check("yours: set", addon.ProfitPrices:SetYours(LEATHER, 360) == true)
    Profit:TabState("leatherworking")
    T.eq("yours: the next state is a fresh judgement", calls.n, 2)
    T.eq("yours: the state names whose price it is", table.concat(Profit:TabState("leatherworking").head.yours, ","),
        tostring(LEATHER))
    T.check("yours: a refused price changes nothing", addon.ProfitPrices:SetYours(LEATHER, -1) == false)
    Profit:TabState("leatherworking")
    T.eq("yours: kept after a refused price", calls.n, 2)
    T.check("yours: cleared", addon.ProfitPrices:SetYours(LEATHER, nil) == true)
    Profit:TabState("leatherworking")
    T.eq("yours: a cleared price judges again", calls.n, 3)
    _G.LibStub = function() return { NewAddon = function(_, a) return a end } end
    assert(loadfile("Core/Init.lua"))("LazyProf", addon)
    addon:OnAuctionHouseShown()
    Profit:TabState("leatherworking")
    T.eq("yours: at the auction house judged again", calls.n, 4)
end)

T.section("tab state: a price of your own on what another profession's maker uses", function()
    local env = Setup()
    local addon, Profit = env.addon, env.addon.Profit
    addon.db.global.profitYourPrices = {}
    addon.Client.AuctionHouseKey = function() return "eu-pvp Alliance" end
    env.known("leatherworking", { 10572 })
    env.known("tailoring", { 10482 })
    env.auction[RAW_HIDE], env.auction[SALT] = 300, 20
    env.auction[HIDE] = nil                            -- (nobody sells it: it is made)
    Profit:TabState("leatherworking")
    -- the hide's maker stands in the book of another profession
    local books = addon.db.global.profitBooks
    local maker = books.leatherworking.recipes[10482]
    books.leatherworking.recipes[10482] = nil
    books.tailoring = { version = books.leatherworking.version, build = env.build, count = 1, savedAt = 1,
        recipes = { [10482] = maker } }
    env.window.leatherworking[10482] = nil
    books.leatherworking.count = 1
    Profit:Invalidate()
    local state = Profit:TabState("leatherworking")
    T.eq("fixture: it earns", state.result.rows[1].group, "earns")
    T.eq("fixture: no price of his own", #state.head.yours, 0)
    addon.ProfitPrices:SetYours(RAW_HIDE, 90000)
    state = Profit:TabState("leatherworking")
    T.check("his price takes it off the list", state.result.rows[1].group ~= "earns", state.result.rows[1].group)
    T.eq("and is named, so it can be cleared", table.concat(state.head.yours, ",") .. " " .. state.head.yoursCount,
        RAW_HIDE .. " 1")
    addon.db.char.vendorPrices, addon.CharStore:Get().vendorPrices = nil, { [RAW_HIDE] = 40 }
    Profit:Invalidate()
    T.eq("a vendor's price goes before his: it does not count", #Profit:TabState("leatherworking").head.yours, 0)
end)

T.section("tab state: item data the judgement waits for", function()
    local env = Setup()
    local Profit = env.addon.Profit
    local calls = CountJudge(env)
    env.names[LEATHER] = nil
    env.facts[WILDVINE] = false
    Profit:TabState("leatherworking")   -- the book read from the window, then saved:
    local s = Profit:TabState("leatherworking")
    T.eq("waits: judged", calls.n, 2)
    calls.n = 1
    T.eq("waits: the name read lazily stands in", s.head.names(LEATHER), "item " .. LEATHER)
    T.check("waits: the nameless item is waited for", s.head.namelessSet[LEATHER] == true)
    T.check("waits: the loading item is waited for", s.waits[WILDVINE] == true)
    env.names[LEATHER] = "Thick Leather"
    T.eq("waits: a missing name is asked again, no judgement needed", s.head.names(LEATHER), "Thick Leather")
    T.eq("waits: an item nobody waits for drops nothing", Profit:ItemArrived(99999, true), false)
    T.eq("waits: a failed answer drops nothing", Profit:ItemArrived(WILDVINE, false), false)
    T.eq("waits: ... and is no longer waited for", Profit:ItemArrived(WILDVINE, true), false)
    T.check("waits: kept", Profit:TabState("leatherworking") == s and calls.n == 1, calls.n)
    T.eq("waits: the name's data arrived: dropped", Profit:ItemArrived(LEATHER, true), true)
    T.eq("waits: once", Profit:ItemArrived(LEATHER, true), false)
    s = Profit:TabState("leatherworking")
    T.eq("waits: judged again", calls.n, 2)

    Profit:Invalidate()
    Profit:Defer()
    T.check("defer: the kept state answers", Profit:TabState("leatherworking") == s and calls.n == 2, calls.n)
    Profit:Invalidate()
    Profit:TabState("leatherworking")
    T.eq("defer: ends with the next Invalidate", calls.n, 3)
    Profit:Invalidate()
    Profit:Defer()
    Profit:TabState("leatherworking", { mode = "auction" })
    T.eq("defer: another key still judges", calls.n, 4)
end)

T.section("tab state: what the tab shows instead of rows", function()
    local env = Setup()
    local Profit = env.addon.Profit
    local calls = CountJudge(env)
    T.eq("tab: no book of tailoring", Dump(Profit:TabState("tailoring")), Dump({ kind = "noBook", profKey = "tailoring" }))
    Profit:TabState("leatherworking")
    env.build = "1.60.1.71542"
    env.open = false
    T.eq("tab: a book of another build", Dump(Profit:TabState("leatherworking")), Dump({ kind = "oldBook", profKey = "leatherworking" }))
    env.open = true
    T.eq("tab: read again once its window is open", Profit:TabState("leatherworking").kind, "ok")

    local auctionator = _G.Auctionator
    _G.Auctionator = nil
    T.eq("tab: no price addon", Dump(Profit:TabState("leatherworking")), Dump({ kind = "notice", key = "noAddon" }))
    _G.Auctionator = auctionator
    env.addon.Client.IsSelfFoundCharacter = function() return true end
    T.eq("tab: Self-Found", Dump(Profit:TabState("leatherworking")), Dump({ kind = "notice", key = "selfFound" }))
    env.addon.Client.IsSelfFoundCharacter = nil
    T.eq("tab: and back", Profit:TabState("leatherworking").kind, "ok")

    local n = calls.n
    env.addon.ProfitEngine.Judge = function() error("broken engine") end
    Profit:Invalidate()
    local s = Profit:TabState("leatherworking")
    T.check("tab: an error is a state with its message", s.kind == "error" and tostring(s.message):find("broken engine", 1, true) ~= nil, Dump(s))
    T.check("tab: judging cost nothing more", calls.n == n)
end)

T.section("when auction prices were updated", function()
    local env = Setup()
    local addon, Profit = env.addon, env.addon.Profit
    local house = "eu-pvp Alliance"
    addon.db.global.profitYourPrices = {}
    addon.Client.AuctionHouseKey = function() return house end

    local head = Profit:TabState("leatherworking").head
    T.check("scan: nothing noted yet", head.scan.time == nil)
    T.eq("scan: now", head.scan.now, 5000)
    T.eq("scan: age of today's prices", head.scan.age, 0)
    T.eq("scan: Auctionator, not TSM", head.scan.tsm, false)

    -- The auction addon says its prices changed.
    local watched
    _G.Auctionator.API.v1.RegisterForDBUpdate = function(_, fn) watched = fn end
    _G.LibStub = function() return { NewAddon = function(_, a) return a end } end
    assert(loadfile("Core/Init.lua"))("LazyProf", addon)
    addon:WatchAuctionPrices()
    local calls = CountJudge(env)
    local before = Profit:TabState("leatherworking")
    watched()
    T.eq("scan: noted under the house", addon.db.global.profitScans[house], 5000)
    local after = Profit:TabState("leatherworking")
    T.check("scan: the judgement is dropped", after ~= before)
    T.eq("scan: and shows the time", after.head.scan.time, 5000)

    -- The lowest age counts.
    env.age = { [LEATHER] = 2, [HIDE] = 1, [WILDVINE] = 4 }
    Profit:Invalidate()
    T.eq("scan: the youngest price", Profit:TabState("leatherworking").head.scan.age, 1)
    -- An own price counts for neither.
    T.check("scan: own price set", addon.ProfitPrices:SetYours(LEATHER, 360) == true)
    T.check("scan: own price set", addon.ProfitPrices:SetYours(WILDVINE, 60) == true)
    env.age = { [HIDE] = 3 }
    T.eq("scan: own prices give no age", Profit:TabState("leatherworking").head.scan.age, 3)

    -- TSM only.
    env.auction = {}
    _G.TSM_API = { GetCustomPriceValue = function(source) if source == "DBMinBuyout" then return 400 end end }
    Profit:Invalidate()
    head = Profit:TabState("leatherworking").head
    T.check("scan: TSM only", head.scan.tsm == true and head.scan.age == nil, Dump(head.scan))
    _G.TSM_API = nil

    -- No market price at all (the own ones do not count).
    Profit:Invalidate()
    head = Profit:TabState("leatherworking").head
    T.check("scan: no prices", head.scan.tsm == false and head.scan.age == nil, Dump(head.scan))
    T.check("scan: calls", calls.n > 0)
end)

T.section("tab state: the breakdown of the stock", function()
    local env = Setup()
    local breakdown = { [LEATHER] = { bags = 3 } }
    env.addon.Inventory.ScanAll = function() return env.stock, breakdown, env.meta end
    local s = env.addon.Profit:TabState("leatherworking")
    T.check("breakdown: the second answer of the scan", s.breakdown == breakdown)
end)

T.section("a price as of now", function()
    local env = Setup()
    local addon, Profit = env.addon, env.addon.Profit
    local OLD, BOUND, NONE, LOADING, FIXED, OWN = 901, 902, 903, 904, 905, 906
    addon.db.global.profitYourPrices = {}
    addon.Client.AuctionHouseKey = function() return "eu-pvp Alliance" end
    env.window.leatherworking = {
        [1] = Recipe(1, "Old", 801, { { OLD, 2 }, { LEATHER, 1 } }),
        [2] = Recipe(2, "Bound", 802, { { BOUND, 1 }, { FIXED, 3 } }),
        [3] = Recipe(3, "None", 803, { { NONE, 1 }, { OWN, 1 } }),
        [4] = Recipe(4, "Loading", 804, { { LOADING, 1 }, { HIDE, 1 } }),
        [5] = Recipe(5, "Sum", 805, { { LEATHER, 3 }, { FIXED, 2 }, { OWN, 1 }, { BOUND, 1 } }),
    }
    for id = 801, 805 do env.facts[id] = { sell = 100000, bind = 0 } end
    env.facts[BOUND] = { sell = 40, bind = 1 }
    env.facts[LOADING] = false
    env.stock = { [BOUND] = 100 }
    env.auction[LEATHER] = 350.25
    env.auction[OLD], env.age[OLD] = 70.5, 5
    env.auction[BOUND] = 999
    env.auction[OWN] = 500
    addon.db.global.characters[ME] = { professions = {}, craftChoices = {}, vendorPrices = { [FIXED] = 25 } }
    T.check("now: own price set", addon.ProfitPrices:SetYours(OWN, 410) == true)

    local calls = CountJudge(env)
    local function Now(itemId) return Profit.PriceNow(itemId) end
    local function is(name, itemId, kind, price, old)
        local p = Now(itemId)
        T.check("now: " .. name, p.kind == kind and p.price == price and p.old == old, Dump(p))
        return p
    end
    is("a market price rounded up", LEATHER, "market", 351, false)
    is("a vendor's price", FIXED, "fixed", 25, false)
    local own = is("the player's own price", OWN, "market", 410, false)
    T.check("now: ... said to be own", own.info.yours == true)
    local old = is("an old price is none to use", OLD, "market", nil, true)
    T.eq("now: ... but stays readable", old.info.price, 70.5)
    is("bound: what a vendor pays", BOUND, "bound", 40, false)
    is("no price", NONE, "none", nil, false)
    is("data loading", LOADING, "none", nil, false)
    T.eq("now: no judgement started", calls.n, 0)

    local s = Profit:TabState("leatherworking")
    T.eq("now: judged", s.kind, "ok")
    local seen = 0
    for _, row in ipairs(s.result.rows) do
        for _, item in ipairs(row.items) do
            local p = Now(item.itemId)
            local name = "now: as the row holds it: " .. row.recipe.name .. " " .. item.itemId
            seen = seen + 1
            if p.old then
                T.check(name, item.kind == p.kind and item.price == math.ceil(p.info.price) and p.price == nil,
                    tostring(item.kind) .. " " .. tostring(item.price))
            else
                T.check(name, p.price == item.price and p.kind == (item.kind or "none"),
                    tostring(item.kind) .. " " .. tostring(item.price) .. " / " .. Dump({ p.kind, p.price }))
            end
        end
        if row.recipe.id == 5 then
            local sum = 0
            for _, reagent in ipairs(row.recipe.reagents) do
                sum = sum + reagent.count * Now(reagent.itemId).price
            end
            T.eq("now: a sum equals the engine's cost", sum, row.C)
        end
    end
    T.check("now: every reagent compared", seen >= 10, seen)

    -- New prices are seen at once, before any new judgement.
    env.auction[LEATHER] = 600
    Profit:Invalidate()
    is("the price after a change", LEATHER, "market", 600, false)
end)

---------------------------------------------------------------------------
-- Recipes not learned
---------------------------------------------------------------------------
local BOOTS, HOOD, GLOVES = 20001, 20002, 20003
local SILK, DUST, BOOTS_ITEM, HOOD_ITEM, GLOVES_ITEM = 7001, 7002, 5001, 5002, 5003
local BOOTS_PATTERN, HOOD_PATTERN = 7101, 7102

-- Leatherworking with the leggings and the gloves learned. Not learned: the hide the
-- leggings need (any trainer teaches it; making one costs 3s), the boots (made with the
-- hide, their pattern is a vendor's) and the hood, which nothing proves. Silk goes into the
-- boots only, dust into the hood only. env.button(on) sets the tab's button.
local function Unlearned()
    local env = Setup()
    local addon = env.addon
    env.auction[RAW_HIDE], env.auction[SALT], env.auction[SILK], env.auction[DUST] = 200, 100, 500, 600
    env.facts[BOOTS_ITEM], env.facts[HOOD_ITEM] = { sell = 9000, bind = 0 }, { sell = 9000, bind = 0 }
    env.facts[GLOVES_ITEM] = { sell = 4000, bind = 0 }
    env.names[SILK], env.names[BOOTS_ITEM], env.names[GLOVES_ITEM] = "Silk", "Boots", "Gloves"
    local book = env.window.leatherworking
    book[BOOTS] = Recipe(BOOTS, "Boots", BOOTS_ITEM, { { LEATHER, 4 }, { HIDE, 1 }, { SILK, 1 } }, { learned = false })
    book[HOOD] = Recipe(HOOD, "Hood", HOOD_ITEM, { { DUST, 1 } }, { learned = false })
    book[GLOVES] = Recipe(GLOVES, "Gloves", GLOVES_ITEM, { { LEATHER, 5 }, { WILDVINE, 1 } })
    env.data = {
        { id = 10482, name = "Cured Thick Hide", source = { type = "trainer", certainty = "INGAME", npcName = "Any Trainer" } },
        { id = BOOTS, name = "Boots", source = { type = "vendor", certainty = "GUIDE", itemId = BOOTS_PATTERN, cost = 550 } },
        { id = HOOD, name = "Hood", source = { type = "drop", certainty = "CROSS", itemId = HOOD_PATTERN } },
    }
    addon.Professions = { registry = { leatherworking = { recipes = env.data } },
        Get = function(self, key) return self.registry[key] end }
    function env.button(on) addon.db.profile.profit.unlearned = on end
    function env.state()
        addon.Profit:Invalidate()
        env.st = addon.Profit:TabState("leatherworking")
        assert(env.st.kind == "ok", env.st.message or env.st.kind)
        while env.st.pending do addon.Profit:Continue(1000) end   -- (slices: test_profit_slices.lua)
        env.rows = {}
        for _, row in ipairs(env.st.result.rows) do env.rows[row.recipe.id] = row end
        return env.st
    end
    function env.plan(id) return addon.ProfitPlan.Build(env.rows[id], env.st.stock) end
    function env.recipeOf(id)
        local recipe = env.st.result.recipes[id]
        return recipe and recipe.learned and recipe or nil
    end
    function env.order(id)
        local added = addon.ProfitOrder:Add("leatherworking",
            { id = id, name = "", n = 2, mode = "vendor", plan = env.plan(id) })
        T.check("fixture: added to the order", added)
    end
    function env.sum()
        local picks = addon.ProfitOrder:Get("leatherworking").picks
        for _, pick in ipairs(picks) do
            local row = env.rows[pick.id]
            pick.sale = { S = row.S, vendorS = row.vendorS }
        end
        return Dump(addon.ProfitPlan.Sum(picks, nil, env.st.stock, function(itemId)
            local now = addon.Profit.PriceNow(itemId)
            return now.price, now.kind
        end))
    end
    return env
end

local function Ids(set)
    local ids = {}
    for id in pairs(set) do ids[#ids + 1] = id end
    table.sort(ids)
    return table.concat(ids, ",")
end

-- Every figure of a row and of its plan as text (without the address of a function).
local function Figures(env, id)
    local row = env.rows[id]
    if not row then return "no row" end
    return (Dump({ S = row.S, C = row.C, leaves = row.leaves, group = row.group, items = row.items, S_b = row.S_b,
        F_b = row.F_b, M_b = row.M_b, room = row.room, made = row.made, plan = env.plan(id) }):gsub("function: 0x%x+", "function"))
end

T.section("not learned: judged as if known", function()
    T.eq("setting: on at first", Setup().addon.defaults.profile.profit.unlearned, true)

    local env = Unlearned()
    env.state()
    T.eq("rows: the learned ones and those that take part", Ids(env.rows), "10482,10572,20001,20003")
    local boots = Figures(env, BOOTS)
    T.check("marked, with what proves it", env.rows[BOOTS].recipe.learned == true
        and env.rows[BOOTS].recipe.toLearn.proof == "data")
    T.check("a row of the list", env.rows[BOOTS].orderOnly == nil)
    T.check("a learned one is not marked", env.rows[10572].recipe.toLearn == nil)
    T.eq("counted", Dump(env.st.head.unlearned), Dump({ listed = 3, taken = 2, specialization = 0, currency = 0,
        unproven = 1, notInData = 0 }))
    T.eq("the head's learned are the learned", env.st.head.book.learned, 2)
    T.eq("the head's prices are of what the learned need", env.st.head.marketCount, 3)

    env.window.leatherworking[BOOTS].learned = true
    env.state()
    T.eq("learned: the same figures", Figures(env, BOOTS), boots)
    T.check("learned meanwhile: no mark", env.rows[BOOTS].recipe.toLearn == nil)

    -- The youngest price is one only the boots need.
    env = Unlearned()
    env.age = { [LEATHER] = 2, [HIDE] = 2, [WILDVINE] = 2, [SILK] = 0, [RAW_HIDE] = 0, [SALT] = 0 }
    T.eq("the age of the scan is that of the learned recipes' prices", env.state().head.scan.age, 2)

    env.addon.db.global.profitYourPrices = {}
    env.addon.Client.AuctionHouseKey = function() return "eu-pvp Alliance" end
    env.addon.ProfitPrices:SetYours(SILK, 900000)
    T.eq("a price of his own that hides one is named", table.concat(env.state().head.yours, ","), tostring(SILK))

    env = Unlearned()
    env.state()
    for id, recipe in pairs(env.addon.db.global.profitBooks.leatherworking.recipes) do
        T.check("the saved book has no new field: " .. id, recipe.toLearn == nil and recipe.learned == nil)
    end
end)

T.section("not learned: as a maker", function()
    local env = Unlearned()
    local P = env.addon.ProfitPlan
    env.state()
    for _, id in ipairs({ 10572, BOOTS }) do
        local plan = env.plan(id)
        T.eq(id .. ": the hide is made", P.Way(plan.nodes[2]), "make")
        local list = P.ToLearn(plan, nil, env.recipeOf)
        T.check(id .. ": the maker is to learn", #list == 1 and list[1].id == 10482)
        T.eq(id .. ": buying is offered", P.Way(plan.nodes[2], { [HIDE] = "buy" }), "buy")
        T.eq(id .. ": bought there is nothing to learn", #P.ToLearn(plan, { [HIDE] = "buy" }, env.recipeOf), 0)
    end
    local gloves, leggings = Figures(env, GLOVES), Figures(env, 10572)
    env.button(false)
    env.state()
    T.eq("off: only the learned", Ids(env.rows), "10572,20003")
    T.eq("off: a recipe without such a maker has the same row", Figures(env, GLOVES), gloves)
    T.check("off: no such maker is used", env.plan(10572).nodes[2].make == nil and Figures(env, 10572) ~= leggings)
    T.check("off: no counts", env.st.head.unlearned == nil)

    -- Another profession of his: its recipes make reagents and get no row.
    env = Unlearned()
    env.state()
    local addon = env.addon
    local books = addon.db.global.profitBooks
    books.tailoring = { version = 1, build = env.build, count = 1, savedAt = 1,
        recipes = { [10482] = books.leatherworking.recipes[10482] } }
    env.window.leatherworking[10482], books.leatherworking = nil, nil
    addon.Professions.registry.tailoring = { recipes = { env.data[1] } }
    table.remove(env.data, 1)
    env.state()
    T.check("other profession: nothing is said before its recipes were read on this character",
        env.plan(10572).nodes[2].make == nil)
    env.known("tailoring", { 1 })
    env.state()
    T.eq("other profession: used", env.plan(10572).nodes[2].make.id, 10482)
    T.eq("other profession: no row", Ids(env.rows), "10572,20001,20003")
    T.eq("other profession: not counted", env.st.head.unlearned.listed, 2)
    env.ranks.tailoring = nil
    env.state()
    T.check("a dropped profession makes nothing", env.plan(10572).nodes[2].make == nil)
end)

-- The report of this world as it was before recipes not learned were read at all.
local REPORT_OFF = [==[
diag profit: leatherworking sell to=auction a craft must leave at least 20s crafts=2
book: build 1.60.1.71139 recipes=5 learned=2 read in 12 ms
books saved: leatherworking - reagents are made only through learned recipes of these; open a profession and run the command to add its book
prices: Auctionator=yes TSM=no; auction prices of today from Auctionator: 3 of the 3 reagents of these recipes that have an auction price
pay at most: from the prices shown here; the figures of one recipe belong together
  buying all: holds when every auction reagent is bought at or under its figure; if only this one is missing: the rest at the prices shown; never above, buying all: past it the craft loses money
  leaves A to B: A when every reagent costs its buying-all figure, B at the prices shown; room: how much all auction prices together may rise (or must fall, with a minus)
  owned reagents count at the price shown, not as free
recipes that leave at least, at the prices shown: 0c 2, 5s 2, 10s 2, 20s 2, 50s 0
sell to auction: potential - counts the lowest listed price less the cut and says nothing about how many will sell; one stray listing looks the same as a market; a price two sources disagree on sorts last
== Earns today, auction sales are potential (2) ==
Wild Leather Leggings: costs 82s sells for 1g 15s 85c leaves 20s 3c to 33s 85c room +16% (sold to a vendor: no auction price)
  16 x Thick Leather at 3s 50c (Auctionator, today) market | pay at most buying all 4s 9c | if only this one is missing 4s 36c | never above, buying all, 4s 94c | have 0
  2 x Cured Thick Hide at 12s 50c (Auctionator, today) market | pay at most buying all 14s 61c | if only this one is missing 19s 42c | never above, buying all, 17s 66c | have 0
  2 x Wildvine at 50c (Auctionator, today) market | pay at most buying all 58c | if only this one is missing 7s 42c | never above, buying all, 70c | have 0
  for 2 crafts: Thick Leather need 32 have 0 to buy 32
  for 2 crafts: Cured Thick Hide need 4 have 0 to buy 4
  for 2 crafts: Wildvine need 4 have 0 to buy 4
  You spend now: 1g 64s
Gloves: costs 18s sells for 40s leaves 20s 5c to 22s room +11% (sold to a vendor: no auction price)
  5 x Thick Leather at 3s 50c (Auctionator, today) market | pay at most buying all 3s 88c | if only this one is missing 3s 90c | never above, buying all, 7s 77c | have 0
  1 x Wildvine at 50c (Auctionator, today) market | pay at most buying all 55c | if only this one is missing 2s 50c | never above, buying all, 1s 11c | have 0
  for 2 crafts: Thick Leather need 10 have 0 to buy 10
  for 2 crafts: Wildvine need 2 have 0 to buy 2
  You spend now: 36s
== Earns when prices fall, auction sales are potential (0) ==
== Cannot be judged (0) ==
== Never leaves 20s (0) ==
== Book facts (to confirm in game) ==
recipes with an output item: 5
making several a craft: 0
with a range: 0
with a cooldown: 0 (calls: GetRecipeCooldown=yes GetSpellBaseCooldown=no)
with a non-item reagent: 0
Cured Thick Hide (10482) in the book: yes
Wild Leather Leggings (10572): output=8212 count=1-1 reagents=16 x 4304, 2 x 8172, 2 x 8153 cooldown=no learned=yes
bound reagents met: none
]==]

T.section("not learned, button off: nothing is asked and nothing changes", function()
    local env = Unlearned()
    env.button(false)
    local addon, asked = env.addon, {}
    local function Count(module, name, idAt)
        local real = module[name]
        module[name] = function(...)
            local id = select(idAt, ...)
            asked[#asked + 1] = name .. " " .. tostring(type(id) == "table" and id.id or id)
            return real(...)
        end
    end
    Count(addon.RecipeAvailability, "SpecializationBlocks", 2)
    Count(addon.RecipeAvailability, "FindRecipeInInventory", 2)
    Count(addon.TrainerMemory, "Offers", 3)
    Count(addon.TrainerMemory, "Fee", 2)
    Count(addon.ProfitPrices, "Market", 2)
    Count(addon.ProfitPrices, "BuyMarket", 2)
    Count(addon.ProfitPrices, "Lookup", 2)
    local function About(...)
        local found = {}
        for _, line in ipairs(asked) do
            for _, id in ipairs({ ... }) do
                if line:find(" " .. id .. "$") then found[#found + 1] = line end
            end
        end
        return table.concat(found, "; ")
    end
    local GREY = { 10482, BOOTS, HOOD, BOOTS_PATTERN, HOOD_PATTERN, SILK, DUST, RAW_HIDE, SALT, BOOTS_ITEM, HOOD_ITEM }

    T.eq("off: the report as before, to the byte", env.run("auction x2 20s"), (REPORT_OFF:gsub("\n$", "")))
    env.state()
    T.eq("off: no question about them", About(unpack(GREY)), "")
    local loaded = {}
    for _, id in ipairs(GREY) do if env.requests[id] then loaded[#loaded + 1] = id end end
    T.eq("off: no item data asked for", table.concat(loaded, ","), "")

    env.button(true)
    env.state()
    T.check("on: they are asked about (the count works)", About(SILK) ~= "" and About(HOOD) ~= "" and env.requests[SILK] ~= nil)
    T.eq("on: nor is anything of one left out", About(DUST), "")
end)

T.section("the same report where the items can be disenchanted", function()
    local env = Unlearned()
    env.button(false)
    env.ranks.enchanting = 300
    env.facts[LEGGINGS] = { sell = 11585, bind = 2, quality = 2, level = 50, class = 4 }
    env.addon.db.global.profitYourPrices = {}
    env.addon.Client.AuctionHouseKey = function() return "eu-pvp Alliance" end
    for _, id in ipairs({ 11176, 11175, 11178 }) do env.addon.ProfitPrices:SetYours(id, 5000) end
    T.eq("to the byte", env.run("auction x2 20s"), (REPORT_OFF:gsub("\n$", "")))
    local row = env.state().result.rows[1]
    T.check("fixture: his prices made a figure", row.recipe.id == 10572 and row.disenchant.S > 0, row.disenchant and row.disenchant.S)
end)

T.section("not learned: the report", function()
    local env = Unlearned()
    env.run("vendor 20s")
    T.check("the head counts them", env.has("not learned: listed 3, needs a specialization 0, currency setting off 0, "
        .. "not confirmed 1, not in the recipe data 0"), env.text)
    local at
    for i, line in ipairs(env.lines) do if line:find("^Boots %(not learned, data%): costs ") then at = i end end
    T.check("a row says so", at, env.text)
    T.check("and how to get it, its name on its way", at and env.lines[at + 1]:find("^  The pattern, 5s 50c at a vendor%. Paid back after 1 craft%.$"),
        at and env.lines[at + 1])
    T.check("the missing name is waited for", env.text:find("items or names loading: ", 1, true), env.text)
    T.check("the maker of the leggings' hide", env.text:find("\n  makes 2 x Cured Thick Hide with Cured Thick Hide (not learned); or buy it", 1, true), env.text)
    env.data[1].skillRequired = 260
    env.run("vendor 20s")
    T.check("the skill it takes", env.has("  Needs Leatherworking 260 (you have 250)."), env.text)

    -- Off, with some in the order: those have no row.
    env.state()
    env.order(BOOTS)
    env.button(false)
    env.run("auction x2 20s")
    T.check("off: not a word of the order's", not env.text:find("Boots", 1, true)
        and not env.text:find("not learned:", 1, true), env.text)
    T.check("off: nor in its numbers", env.text:find("at the prices shown: 0c 2, 5s 2, 10s 2, 20s 2, ", 1, true), env.text)
end)

T.section("not learned: in the shopping order", function()
    local env = Unlearned()
    local addon = env.addon
    local P = addon.ProfitPlan
    env.state()
    env.order(BOOTS)
    env.order(10572)
    local sum = env.sum()
    T.check("fixture: there are sums", sum:find("profit=number", 1, true) ~= nil, sum)
    T.check("on: a row of the list", env.state() and env.rows[BOOTS].orderOnly == nil)
    env.button(false)
    env.state()
    T.eq("off: the order's rows, its makers' too", Ids(env.rows), "10482,10572,20001,20003")
    T.check("off: they are there for the order only", env.rows[BOOTS].orderOnly == true and env.rows[10482].orderOnly == true
        and env.rows[BOOTS].recipe.toLearn.proof == "order")
    T.check("off: a learned one is not", env.rows[10572].orderOnly == nil)
    T.eq("off: the sums stay", env.sum(), sum)
    T.eq("off: the learned are counted as before", env.st.head.book.learned, 2)
    for _, pick in ipairs(addon.ProfitOrder:Get("leatherworking").picks) do
        T.eq("off: the saved plan fits: " .. pick.id, P.Fits(pick.plan, env.recipeOf(pick.id), env.recipeOf), true)
        local saved = addon.Profit.SavedRecipes("leatherworking")
        T.eq("off: ... and by the saved books", P.Fits(pick.plan, saved(pick.id), saved), true)
    end

    -- On, but nothing proves it any more.
    env.button(true)
    env.data[2].source.certainty = nil
    env.state()
    T.check("not proven any more: there for the order only", env.rows[BOOTS].orderOnly == true
        and env.rows[10482].orderOnly == nil)

    -- The order alone decides; taken out, the rows go without anything else having happened.
    env.button(false)
    env.state()
    local calls = CountJudge(env)
    addon.Profit:TabState("leatherworking")
    T.eq("key: kept", calls.n, 0)
    addon.ProfitOrder:Remove("leatherworking", BOOTS)
    env.st = addon.Profit:TabState("leatherworking")
    T.eq("key: one not learned removed judges again", calls.n, 1)
    env.rows = {}
    for _, row in ipairs(env.st.result.rows) do env.rows[row.recipe.id] = row end
    T.eq("key: its row is gone, the maker of the other stays", Ids(env.rows), "10482,10572,20003")
    env.order(GLOVES)
    addon.Profit:TabState("leatherworking")
    T.eq("key: a learned one added does not judge", calls.n, 1)
    env.button(true)
    addon.Profit:TabState("leatherworking")
    T.eq("key: the button judges", calls.n, 2)
    addon.db.profile.includeCurrencyRecipes = true
    addon.Profit:TabState("leatherworking")
    T.eq("key: the currency setting judges", calls.n, 3)
end)

T.section("not learned: what proves one, and how to get it", function()
    local env = Unlearned()
    local addon = env.addon
    local breakdown = {}
    addon.Inventory.ScanAll = function() return env.stock, breakdown, env.meta end
    local function Hood()
        env.state()
        return env.rows[HOOD] and env.rows[HOOD].recipe.toLearn or nil
    end
    T.check("nothing proves the hood", Hood() == nil)

    -- Its pattern on the auction house: a price is one to buy at while it is recent.
    env.auction[HOOD_PATTERN], env.age[HOOD_PATTERN] = 32000, 2
    local toLearn = Hood()
    T.eq("auction: proof", toLearn.proof, "auction")
    T.eq("the profession whose book has it", toLearn.profKey, "leatherworking")
    local facts = toLearn.Facts()
    T.check("auction: price, source, age", facts.ways[1].kind == "auction" and facts.ways[1].cost == 32000
        and facts.ways[1].source == "Auctionator" and facts.ways[1].ageDays == 2, Dump(facts))
    T.check("facts are worked out once", toLearn.Facts() == facts)
    env.age[HOOD_PATTERN] = 3
    facts = Hood().Facts()
    T.check("auction: an old record proves it and is no price", facts.ways[1].kind == "drop" and facts.lastSeenDays == 3,
        Dump(facts))
    _G.TSM_API = { GetCustomPriceValue = function(source, item)
        if source == "DBMinBuyout" and item == "i:" .. HOOD_PATTERN then return 30000 end
    end }
    facts = Hood().Facts()
    T.check("auction: TSM, age not told", facts.ways[1].cost == 30000 and facts.ways[1].source == "TSM"
        and facts.ways[1].ageDays == nil, Dump(facts))
    _G.TSM_API = nil
    env.auction[HOOD_PATTERN] = nil

    -- In his stock, wherever that is.
    env.stock = { [HOOD_PATTERN] = 1 }
    for _, place in ipairs({ "bags", "bank", "mail" }) do
        breakdown[HOOD_PATTERN] = { [place] = 1 }
        toLearn = Hood()
        T.check("stock: " .. place, toLearn.proof == "stock" and toLearn.Facts().ways[1].location.type == place)
    end
    breakdown[HOOD_PATTERN] = { alts = { Bank = { bags = 1 } } }
    T.eq("stock: an alt by name", Hood().Facts().ways[1].location.character, "Bank")
    breakdown[HOOD_PATTERN] = { guildBank = 1 }
    toLearn = Hood()
    facts = toLearn.Facts()
    T.check("stock: the guild bank has a way too", toLearn.proof == "stock" and facts.ways[1].kind == "stock"
        and facts.ways[1].location.type == "guildBank", Dump(facts))
    env.stock = {}

    -- A trainer who was visited.
    addon.TrainerMemory:Record({ name = "Una", npcId = 1 }, { { name = "Hood", cost = 700 }, { name = "Cured Thick Hide", cost = 900 } })
    toLearn = Hood()
    T.check("trainer: proof and fee", toLearn.proof == "trainer" and toLearn.Facts().ways[1].kind == "trainer"
        and toLearn.Facts().ways[1].cost == 700, Dump(toLearn.Facts()))
    T.eq("trainer: the fee of one the data gives none for", env.rows[10482].recipe.toLearn.Facts().ways[1].cost, 900)

    -- A specialization, a currency.
    env.data[3].specialization = { spellId = 10656, name = "Dragonscale" }
    T.check("specialization he lacks", Hood() == nil and env.st.head.unlearned.specialization == 1)
    addon.Client.KnowsSpell = function(_, id) return id == 10656 end
    T.check("specialization he has", Hood() ~= nil)
    env.data[2].source.cost, env.data[2].source.currency = nil, { name = "Merchant's Favor", amount = 30 }
    env.state()
    T.check("currency: the setting is off", env.rows[BOOTS] == nil and env.st.head.unlearned.currency == 1)
    addon.db.profile.includeCurrencyRecipes = true
    env.state()
    T.check("currency: the setting is on", env.rows[BOOTS] ~= nil)
end)

T.section("not learned: a pattern sold once is not asked for at every judgement", function()
    local env = Unlearned()
    local asked, api = {}, _G.Auctionator.API.v1
    local read = api.GetAuctionPriceByItemID
    api.GetAuctionPriceByItemID = function(caller, id)
        asked[id] = (asked[id] or 0) + 1
        return read(caller, id)
    end
    env.state()
    T.check("nothing proves the hood", env.rows[HOOD] == nil and asked[HOOD_PATTERN] ~= nil)
    asked = {}
    env.auction[HOOD_PATTERN] = 32000
    env.state()
    T.check("listed since: asked again, and there", env.rows[HOOD] ~= nil and asked[HOOD_PATTERN] ~= nil)
    asked = {}
    env.state()
    T.check("from then on it is known", env.rows[HOOD] ~= nil and asked[HOOD_PATTERN] == nil, asked[HOOD_PATTERN])
    env.auction[HOOD_PATTERN] = 33000
    env.state()
    T.eq("how to get it goes by the price of now", env.rows[HOOD].recipe.toLearn.Facts().ways[1].cost, 33000)
end)

T.section("not learned: the saved books without a judgement", function()
    local env = Unlearned()
    local addon = env.addon
    env.state()
    env.known("leatherworking", { 10572, GLOVES })
    env.open = false
    local read = addon.Profit.SavedRecipes("leatherworking")
    local boots = read(BOOTS)
    T.check("one that takes part, marked", boots and boots.toLearn.proof == "data" and boots.toLearn.Facts().name == "Boots")
    T.check("the same answer each time", read(BOOTS) == boots)
    T.check("a copy", addon.db.global.profitBooks.leatherworking.recipes[BOOTS].toLearn == nil)
    T.check("a learned one is the saved one", read(10572) == addon.db.global.profitBooks.leatherworking.recipes[10572])
    T.eq("one that does not", read(HOOD), nil)
    env.button(false)
    T.eq("off: none", addon.Profit.SavedRecipes("leatherworking")(BOOTS), nil)

    -- A price addon that raises errors does not reach the drawing window.
    env.button(true)
    env.st = nil
    env.state()
    env.order(BOOTS)
    env.data[2].source.certainty = nil
    addon.ProfitPrices.Market = function() error("broken") end
    read = addon.Profit.SavedRecipes("leatherworking")
    T.eq("an error: the order keeps its recipe", read(BOOTS).toLearn.proof, "order")
    T.eq("an error: another one is not there", read(HOOD), nil)
end)

T.section("not learned: a trainer's offer and two recipes of one name", function()
    local NAMESAKE = 29999
    local env = Unlearned()
    local addon = env.addon
    -- Hood by its data's source is a drop: only the offer would prove it.
    addon.TrainerMemory:Record({ name = "Una", npcId = 1 }, { { name = "Hood", cost = 700 }, { name = "Cured Thick Hide", cost = 900 } })
    env.state()
    T.eq("fixture: the offer proves it", env.rows[HOOD].recipe.toLearn.proof, "trainer")

    -- The game lists a second Hood, which the bundled data does not have.
    env.window.leatherworking[NAMESAKE] = Recipe(NAMESAKE, "Hood", 5009, { { DUST, 1 } }, { learned = false })
    env.state()
    T.check("a namesake in the book only: it proves neither", env.rows[HOOD] == nil and env.rows[NAMESAKE] == nil)
    T.eq("... and another recipe's offer still counts", env.rows[10482].recipe.toLearn.Facts().ways[1].cost, 900)
    T.eq("the same from the saved books", addon.Profit.SavedRecipes("leatherworking")(HOOD), nil)

    -- Proven otherwise, the fee may still be the namesake's.
    env.data[3].source.certainty = "INGAME"
    env.state()
    local facts = env.rows[HOOD].recipe.toLearn.Facts()
    T.check("no fee, no trainer", #facts.ways == 1 and facts.ways[1].kind == "drop", Dump(facts))
    facts = addon.Profit.SavedRecipes("leatherworking")(HOOD).toLearn.Facts()
    T.check("nor from the saved books", #facts.ways == 1 and facts.ways[1].kind == "drop", Dump(facts))
end)

T.section("not learned: a cooldown the bundled data knows of", function()
    local env = Unlearned()
    local addon = env.addon
    env.state()
    local boots = Figures(env, BOOTS)
    env.order(BOOTS)
    _G.CraftLib = { GetRecipeCooldown = function(_, id) return id == 10482 and 342000 or nil end }
    env.state()
    T.check("it makes nothing, for a grey recipe and for a known one", env.plan(BOOTS).nodes[2].make == nil
        and env.plan(10572).nodes[2].make == nil and Figures(env, BOOTS) ~= boots)
    T.eq("the hide is bought: 4 leather, hide, silk", env.rows[BOOTS].C, 4 * 350 + 1250 + 500)
    T.check("the saved book is left alone",
        addon.db.global.profitBooks.leatherworking.recipes[10482].cooldown == nil)
    local saved = addon.Profit.SavedRecipes("leatherworking")
    T.eq("the same from the saved books", saved(10482).cooldown, true)
    T.eq("a plan that makes it no longer fits", (addon.ProfitPlan.Fits(
        addon.ProfitOrder:Get("leatherworking").picks[1].plan, saved(BOOTS), saved)), false)
    local row, figures = env.rows[10482], Figures(env, 10482)
    T.check("its own row stays, tagged", row ~= nil and row.tags.cooldown == true)

    -- Learned, with the cooldown told by the game: the same row.
    env.window.leatherworking[10482].learned = true
    env.cooling[10482] = "recipe"
    env.state()
    T.check("as a learned cooldown recipe", env.rows[10482].tags.cooldown == true and Figures(env, 10482) == figures)

    env = Unlearned()
    _G.CraftLib = {}
    env.state()
    T.eq("a CraftLib that knows no cooldowns: as before", Figures(env, BOOTS), boots)
    _G.CraftLib = nil
end)

T.section("not learned: what the head says is of the list, not of the order's extra rows", function()
    local env = Unlearned()
    local addon = env.addon
    table.remove(env.data, 1)   -- the hide's maker takes no part
    env.button(false)
    addon.db.global.profitYourPrices = {}
    addon.Client.AuctionHouseKey = function() return "eu-pvp Alliance" end
    local function Head()
        local s = env.state()
        return Dump({ s.result.counts, s.head.yours, s.head.yoursCount, s.head.loading, s.head.todayCount,
            s.head.marketCount, s.head.scan, s.head.book.learned })
    end
    addon.ProfitPrices:SetYours(SILK, 450)
    local before = Head()
    env.button(true)
    env.state()
    env.order(BOOTS)
    T.eq("on: his price on the silk counts", env.st.head.yoursCount, 1)
    env.button(false)
    T.eq("off: the head reads as without the order", Head(), before)
    T.check("off: the order's recipe is judged at his price", env.rows[BOOTS].orderOnly == true
        and env.rows[BOOTS].C == 4 * 350 + 1250 + 450, env.rows[BOOTS].C)

    -- Item data only the order's recipe needs: not said of the list, but waited for.
    addon.db.global.profitItems = nil
    env.facts[SILK] = false
    T.eq("off: loading is not said", Head(), before)
    T.check("off: it is waited for", env.st.waits[SILK] == true and addon.Profit:ItemArrived(SILK, true) == true)
    env.facts[LEATHER] = false
    addon.db.global.profitItems = nil
    env.state()
    T.eq("off: one the list needs as well is said", env.st.head.loading, 1)
end)

T.section("not learned: small things", function()
    local env = Unlearned()
    local addon = env.addon
    for _, recipe in pairs(env.window.leatherworking) do recipe.learned = false end
    env.state()
    T.check("an empty list of learned recipes says nothing of any", next(env.rows) == nil and env.st.head.unlearned == nil)

    env = Unlearned()
    addon = env.addon
    env.state()
    env.data[2].source.certainty = nil
    addon.ProfitPrices.Market = function() error("broken scan") end
    local said = {}
    addon.Debug = function(_, category, msg) said[#said + 1] = category .. ": " .. msg end
    local read = addon.Profit.SavedRecipes("leatherworking")
    read(BOOTS)
    read(HOOD)
    T.check("an error of a price addon is noted, once", #said == 1 and said[1]:find("^pricing: ") ~= nil
        and said[1]:find("broken scan", 1, true) ~= nil, table.concat(said, "; "))
end)

T.finish()
