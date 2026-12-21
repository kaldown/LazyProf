-- scripts/test_profit_book.lua
--
-- The saved recipe book: what the client says about every recipe of a
-- profession, kept account-wide so the profit view works with the window closed.
--
-- Run from the addon root:  lua5.1 scripts/test_profit_book.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")
local T = require("scripts.lib.check").new()

harness.stubWow({ interface = 16001, camelot = true })
local guid = "Player-1-0000AAAA"
_G.UnitGUID = function(unit) return unit == "player" and guid or nil end

local LazyProf = harness.loadLazyProf({ "Core/Constants.lua", "Core/Utils.lua", "Core/Config.lua",
    "Core/CharStore.lua", "Modules/Profit/Book.lua" })
local Book = LazyProf.ProfitBook

local g = LazyProf.db.global
g.profitBooks = nil

local calls, build, count, line, now, known = 0, "1.60.1.71037", 3, "leatherworking", 1000, { [10572] = true }
local nilBook = false
local cooling, asked = {}, {}   -- what the game says of a recipe's cooldown; the recipes asked for alone
local ranks = { leatherworking = 250, tailoring = 1, alchemy = 1 }
local function bookFor(key)
    return { key = key, count = count, ms = 4, cooldownCalls = { recipe = true, spell = false }, recipes = {
        [10572] = { id = 10572, name = "Wild Leather Leggings", learned = true, output = 15, qmin = 1, qmax = 1,
                    reagents = { { itemId = 8170, count = 16 }, { itemId = 8172, count = 2 } } },
        [10573] = { id = 10573, name = "Other", learned = false, output = 16, qmin = 1, qmax = 1,
                    reagents = { { itemId = 8170, count = 4 } } },
    } }
end
LazyProf.Client = {
    RecipeBook = function() calls = calls + 1; if nilBook then return nil end; return bookFor(line) end,
    RecipeCount = function() return count end,
    RecipeCooldown = function(_, id) asked[#asked + 1] = id; return cooling[id] end,
    BuildString = function() return build end,
    GetLine = function() return line end,
    KnownRecipeIds = function() return known end,
    ProfessionRank = function(_, key) if ranks[key] then return ranks[key], 300 end return 0, nil end,
    Now = function() return now end,
}

local planner = LazyProf.db.char.learnedRecipes
planner.leatherworking = { [111] = true }
local plannerCopy = { [111] = true }

T.section("capture", function()
    local saved, how = Book:Capture("leatherworking")
    T.check("capture: first read saves the book",
        saved and saved.build == build and saved.count == 3 and saved.savedAt == 1000
        and saved.recipes[10572] and saved.recipes[10572].learned == nil
        and saved.recipes[10572].name == "Wild Leather Leggings" and how and how.read == true
        and g.profitBooks.leatherworking == saved)
    T.eq("capture: one game read so far", calls, 1)
    T.check("capture: which cooldown calls the read had is saved", saved and saved.cooldownCalls
        and saved.cooldownCalls.recipe == true and saved.cooldownCalls.spell == false)

    local again, how2 = Book:Capture("leatherworking")
    T.check("capture: same build and count read nothing", calls == 1 and again == saved
        and how2 and how2.saved == true and how2.savedAt == 1000)

    build = "1.60.1.99999"
    Book:Capture("leatherworking")
    T.eq("capture: another build reads again", calls, 2)
    count = 4
    Book:Capture("leatherworking")
    T.eq("capture: another recipe count reads again", calls, 3)

    nilBook = true
    count = 5
    local kept, how3 = Book:Capture("leatherworking")
    T.check("capture: a nil book from the game keeps the saved one",
        kept == g.profitBooks.leatherworking and kept.count == 4 and how3 == nil)
    nilBook = false
    count = 4

    LazyProf.Client.RecipeCount = function() return nil end
    local closed, how4 = Book:Capture("leatherworking")
    T.check("capture: window closed gives the saved book", closed == g.profitBooks.leatherworking and how4 == nil)
    local none, how5 = Book:Capture("tailoring")
    T.check("capture: window closed, nothing saved gives nil", none == nil and how5 == nil)
    LazyProf.Client.RecipeCount = function() return count end
end)

T.section("cooldowns", function()
    local recipes = g.profitBooks.leatherworking.recipes
    local before = calls
    recipes[10572].cooldown, recipes[10573].cooldown = false, false
    cooling = { [10572] = "recipe", [10573] = "spell" }
    asked = {}
    local invalidated = 0
    LazyProf.Profit = { Invalidate = function() invalidated = invalidated + 1 end }
    Book:Capture("leatherworking")
    T.eq("cooldowns: a cooldown noted asks the profit view to judge again", invalidated, 1)
    Book:Capture("leatherworking")
    T.eq("cooldowns: one already known does not", invalidated, 1)
    LazyProf.Profit = nil
    T.check("cooldowns: a saved book asks again and switches it on", calls == before
        and recipes[10572].cooldown == true and recipes[10572].cooldownBy == "recipe")
    T.check("cooldowns: only for the recipes the character knows", #asked == 1 and asked[1] == 10572
        and recipes[10573].cooldown == false)
    cooling = {}
    Book:Capture("leatherworking")
    T.check("cooldowns: never switched off", recipes[10572].cooldown == true and recipes[10572].cooldownBy == "recipe")

    -- Read again because the list grew, while the recipe is ready: still known.
    count = 6
    Book:Capture("leatherworking")
    local again = g.profitBooks.leatherworking.recipes
    T.check("cooldowns: kept when the list is read again", again ~= recipes and again[10572].cooldown == true
        and again[10572].cooldownBy == "recipe" and not again[10573].cooldown)
    -- Another build may have taken the cooldown away: what the game says now counts.
    build = "1.60.1.99998"
    Book:Capture("leatherworking")
    T.check("cooldowns: not carried into another build", not g.profitBooks.leatherworking.recipes[10572].cooldown)

    cooling = { [10572] = "spell" }
    line = "tailoring"
    Book:Capture("leatherworking")
    T.check("cooldowns: not asked while the window shows another profession",
        not g.profitBooks.leatherworking.recipes[10572].cooldown)
    line, cooling = "leatherworking", {}
end)

T.section("reader version", function()
    local saved = Book:Capture("leatherworking")
    T.check("version: a book of this reader is used", saved.version == 1 and Book:Current(saved) == true)
    local before = calls
    for name, version in pairs({ ["without a version"] = false, ["of another version"] = 99 }) do
        g.profitBooks.leatherworking.version = version or nil
        T.check("version: a book " .. name .. " is not used", Book:Current(g.profitBooks.leatherworking) == false)
        local _, how = Book:Capture("leatherworking")
        before = before + 1
        T.check("version: a book " .. name .. " is read again", calls == before and how and how.read == true
            and g.profitBooks.leatherworking.version == 1)
    end
end)

T.section("learned", function()
    T.check("learned: from the window while it shows this profession", Book:Learned("leatherworking") == known)
    line = "tailoring"
    local l = Book:Learned("leatherworking")
    T.check("learned: from the planner's saved map with the window closed", l == planner.leatherworking and l[111])
    line = "leatherworking"
    LazyProf.Client.IsOpen = function() return false end
    T.check("learned: a closed window is not asked, even when it still names the profession",
        Book:Learned("leatherworking") == planner.leatherworking)
    LazyProf.Client.IsOpen = nil
    line = "tailoring"
    ranks.leatherworking = nil
    T.check("learned: a dropped profession has none, whatever the saved map says",
        next(Book:Learned("leatherworking")) == nil and planner.leatherworking[111] == true)
    T.check("has: not a dropped profession", Book:Has("leatherworking") == false)
    line = "leatherworking"
    T.check("has: the profession the window shows", Book:Has("leatherworking") == true)
    line = "tailoring"
    ranks.leatherworking = 250
    T.check("has: a trained profession, its window closed", Book:Has("leatherworking") == true)
    T.check("learned: nothing known gives an empty set", next(Book:Learned("alchemy")) == nil)
    line = "leatherworking"
    Book:Capture("leatherworking")
    Book:Learned("leatherworking")
    local same = LazyProf.db.char.learnedRecipes.leatherworking == planner.leatherworking
        and planner.leatherworking[111] == true
    local n = 0
    for _ in pairs(planner.leatherworking) do n = n + 1 end
    for k in pairs(plannerCopy) do same = same and planner.leatherworking[k] end
    T.check("learned: the planner's map is never written", same and n == 1 and next(planner, "leatherworking") == nil)
end)

T.section("last / all / reagents", function()
    Book:Capture("leatherworking")
    T.eq("last: the profession read last", Book:Last(), "leatherworking")
    guid = "Player-1-0000BBBB"
    T.check("last: per character", Book:Last() == nil)
    line = "tailoring"
    Book:Capture("tailoring")
    T.eq("last: the second character's own", Book:Last(), "tailoring")
    guid = "Player-1-0000AAAA"
    T.eq("last: the first character's is kept", Book:Last(), "leatherworking")
    local all = Book:All()
    T.check("all: every saved book", all.leatherworking and all.tailoring)
    local set = Book:ReagentSet()
    T.check("reagents: the set of every saved book", set[8170] and set[8172] and not set[1])
end)

T.section("defaults", function()
    local p = LazyProf.defaults.profile.profit
    T.check("defaults: profit settings", p and p.minLeave == 1000 and p.mode == "vendor")
    T.check("defaults: saved tables", type(LazyProf.defaults.global.profitBooks) == "table"
        and type(LazyProf.defaults.global.profitItems) == "table")
end)

T.finish()
