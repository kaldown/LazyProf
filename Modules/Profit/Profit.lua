-- Modules/Profit/Profit.lua
-- /lp diag profit (WoW Forever): puts the saved recipe books, the current prices,
-- the item facts and the owned stock into the profit engine and shows its
-- report as text in the copyable window.
--
--   Profit.ParseAmount(text)       copper | nil, why (an amount as typed)
--   Profit.ParseArgs(s)            { mode, minLeave, crafts } | nil, what to say
--   Profit:RunDiagnostic(args)     the command
--   Profit.Judgement(...)          the judgement as data (report and window)
--   Profit.PriceNow(itemId)        what one of an item costs right now
--   Profit.SavedRecipes(profKey)   the usable recipes of the saved books | nil
--   Profit.NameReader(met)         names(itemId), nameless list, waiting set
--   Profit:Invalidate(), Profit:TabState(profKey, opts)   the Profit tab's
--                                  state, judged once per changed input
--   Profit:ItemArrived(itemId, success), Profit:Defer()   (see the tab's state)
--
-- Recipes not learned: those ProfitUnlearned lets take part are judged as if they were
-- known. Such a recipe is handed on with `learned` = true and
--   toLearn = { proof = why it counts (ProfitUnlearned), Facts = function() -> how to get it }
-- Facts is worked out once, when first asked. Only this file sets `toLearn`; every reader
-- that wants to know whether he has the recipe asks for that field, never for `learned`.
-- The shown profession's get rows of their own; those of his other professions only make
-- reagents. What the shown profession's shopping order needs always takes part; a recipe
-- that does so for no other reason has `orderOnly` = true on its row: it is there for the
-- order and is no row of the list. With profile.profit.unlearned off that is all of them.
--
-- The arguments hold for one run. A run changes no setting and nothing of the
-- planner's; it saves only what the profit view keeps for itself: the recipe
-- book of the open profession and which one this character read last
-- (ProfitBook; `profitLast` under CharStore), and item facts (ProfitItems).
local ADDON_NAME, LazyProf = ...

local Profit = {}
LazyProf.Profit = Profit

local MAX_CRAFTS = 10000

-- Spells the owner checks in game (the "Book facts" of the report).
local THICK_HIDE_RECIPE, LEGGINGS_RECIPE = 10482, 10572

-- One word as copper: "150" (copper), "20s", "1g50s"; nil for anything else. Then
-- the value of its largest and its smallest coin: a word goes on with the amount
-- before it when its largest coin is below that one's smallest ("1g 50s"). A plain
-- number goes on with nothing and nothing goes on with it.
local function Amount(word)
    if word:find("^%d+$") then return tonumber(word), math.huge, 0 end
    local copper, rest = 0, word
    local largest, smallest
    for _, coin in ipairs({ { "g", 10000 }, { "s", 100 }, { "c", 1 } }) do
        local number, after = rest:match("^(%d+)" .. coin[1] .. "(.*)$")
        if number then
            copper, rest = copper + tonumber(number) * coin[2], after
            largest, smallest = largest or coin[2], coin[2]
        end
    end
    if rest ~= "" or word == "" then return nil end
    return copper, largest, smallest
end

-- One more word of an amount: the total so far and the smallest coin it used
-- (nil before the first word) in, the new pair out; nil when the word is not an
-- amount or does not follow the coins before it. A word that starts a new amount
-- (nothing before it) replaces the total.
local function AddWord(total, lastCoin, word)
    local amount, largest, smallest = Amount(word)
    if amount and (lastCoin == nil or largest < lastCoin) then
        return (lastCoin and total or 0) + amount, smallest
    end
end

-- An amount of money as typed: "150", "20s", "1g 50s", "1g50s" -> copper. Nil and
-- why ("empty", or "did not understand '<word>'" for the first word that broke
-- the rule) otherwise.
function Profit.ParseAmount(text)
    local total, lastCoin
    for word in (text or ""):gmatch("%S+") do
        total, lastCoin = AddWord(total, lastCoin, word)
        if not total then return nil, "did not understand '" .. word .. "'" end
    end
    if not total then return nil, "empty" end
    return total
end

function Profit.ParseArgs(s)
    local defaults = LazyProf.db.profile.profit
    local opts = { mode = defaults.mode, minLeave = defaults.minLeave }
    local lastCoin   -- the smallest coin of the amount given so far
    for word in (s or ""):gmatch("%S+") do
        local crafts = tonumber(word:match("^x(%d+)$"))
        if word == "auction" or word == "vendor" then
            opts.mode = word
        elseif crafts and crafts >= 1 and crafts <= MAX_CRAFTS then
            opts.crafts = crafts
        elseif AddWord(opts.minLeave, lastCoin, word) then
            opts.minLeave, lastCoin = AddWord(opts.minLeave, lastCoin, word)   -- same word, same answer
        else
            return nil, "diag profit: did not understand '" .. word ..
                "'. Use: /lp diag profit [auction] [x<N>] [<amount> such as 20s or 1g50s]"
        end
    end
    return opts
end

-- The profession to report on, its saved book and how it was come by. With the
-- window closed, or on a list that is not the player's own (then the client
-- names no profession), it is the profession this character read last - none
-- when the character has dropped it since.
local function ShownBook()
    local Client, Book = LazyProf.Client, LazyProf.ProfitBook
    local profKey = Client:IsOpen() and Client:GetLine() or nil
    if profKey then return profKey, Book:Capture(profKey) end
    profKey = Book:Last()
    if not (profKey and Book:Has(profKey)) then return nil end
    return profKey, Book:All()[profKey], nil
end

-- The saved books, for a `for`: profession key, recipes by id, and which of them this
-- character knows ([id] = true) - nil for a book of another game build or reader. No
-- figure of such a book counts: a changed recipe would make a reagent at a cost that is
-- not true. It only tells whose book a recipe is in (UnreadReader).
local function EachBook()
    local Book = LazyProf.ProfitBook
    local all, profKey, book = Book:All(), nil, nil
    return function()
        profKey, book = next(all, profKey)
        if profKey == nil then return nil end
        return profKey, book.recipes or {}, Book:Current(book) and Book:Learned(profKey) or nil
    end
end

-- The bundled recipes of a profession by id, built once per table of the registry.
local bundled = setmetatable({}, { __mode = "k" })
local function BundledById(profKey)
    local prof = LazyProf.Professions and LazyProf.Professions:Get(profKey)
    local list = prof and prof.recipes
    if not list then return {} end
    if not bundled[list] then
        local index = {}
        for _, recipe in ipairs(list) do index[recipe.id] = recipe end
        bundled[list] = index
    end
    return bundled[list]
end

-- The recipes a profession's shopping order needs: its picks and every maker of their plans.
local function OrderIds(profKey)
    local ids = {}
    for _, pick in ipairs(LazyProf.ProfitOrder:Get(profKey).picks) do
        ids[pick.id] = true
        for id in pairs(LazyProf.ProfitPlan.MakerIds(pick.plan)) do ids[id] = true end
    end
    return ids
end

-- The recipes of a book that share their name with another one of it, by id.
local function SharedNames(recipes)
    local first, shared = {}, {}
    for id, recipe in pairs(recipes) do
        local name = recipe.name
        if name and first[name] then
            shared[first[name]], shared[id] = true, true
        elseif name then
            first[name] = id
        end
    end
    return shared
end

-- What ProfitUnlearned asks about a profession's recipes: `rule` for U.Resolve and `ask`
-- for U.Facts. saved: all recipes of the book; order: OrderIds of the shown profession; stock() -> the
-- units owned, by item. nil for a profession this character does not have. One whose
-- learned recipes were never read on this character counts as switched off: it cannot be
-- said of any of them that he has not learned it.
local function Rule(profKey, saved, learned, order, stock)
    local Book, Prices = LazyProf.ProfitBook, LazyProf.ProfitPrices
    if not Book:Has(profKey) then return nil end
    local profile = LazyProf.db.profile

    local function InStock(itemId) return (stock()[itemId] or 0) > 0 end
    -- The auction side as the tab reads it everywhere, never a price of the player's own.
    local function Record(itemId)
        local info = Prices:Market(itemId)
        return info.kind == "market" and info or nil
    end
    -- Trainers name what they teach and no more. The memory knows the names of the bundled
    -- recipes; the game's list can hold a second recipe of the name that those lack, and
    -- then the offer may be for that one.
    local shared
    local function Offered(id)
        if not LazyProf.TrainerMemory:Offers(profKey, id) then return false end
        shared = shared or SharedNames(saved)
        return not shared[id]
    end

    local rule = {
        recipes = saved,
        on = (profile.profit.unlearned and Book:KnowsLearned(profKey)) and true or false,
        learned = learned,
        data = BundledById(profKey),
        order = order,
        currency = profile.includeCurrencyRecipes and true or false,
        blocked = function(recipe) return LazyProf.RecipeAvailability:SpecializationBlocks(recipe) ~= nil end,
        offered = Offered,
        inStock = InStock,
        buyable = function(itemId)
            local info = Record(itemId)
            return info ~= nil and not info.tooOld
        end,
        seenAtAuction = function(itemId) return Record(itemId) ~= nil end,
    }
    local ask = {
        location = function(itemId)
            if not InStock(itemId) then return nil end
            -- It names no place for the guild bank and his own auctions.
            return LazyProf.RecipeAvailability:FindRecipeInInventory(itemId) or { type = "other" }
        end,
        auction = function(itemId)
            local info = Record(itemId)
            if not info then return nil end
            if info.tooOld then return nil, nil, nil, info.ageDays end
            return math.ceil(info.price), info.source:match("^[^,]+"), info.ageDays   -- "TSM, age not known"
        end,
        -- A fee is kept by name too: where two recipes share one it may be the other's.
        fee = function(id) return Offered(id) and LazyProf.TrainerMemory:Fee(id) or nil end,
        offered = Offered,
    }
    return rule, ask
end

-- A saved recipe as the engine takes it: a copy, so the saved book never learns who knows what.
local function Usable(id, saved, learned)
    local recipe = {}
    for k, v in pairs(saved) do recipe[k] = v end
    recipe.name = recipe.name or ("recipe " .. id)
    recipe.learned = learned
    return recipe
end

-- The same for a recipe not learned that takes part. rule, ask: Rule's. The game is asked
-- for cooldowns again only of learned recipes (ProfitBook:Capture), so here the bundled data
-- counts as well: a reagent he could make once in four days is not to be counted as made.
local function UsableToLearn(id, saved, proof, rule, ask)
    local recipe, facts = Usable(id, saved, true), nil
    if not recipe.cooldown and LazyProf.Cooldowns:Own(id) then
        recipe.cooldown, recipe.cooldownBy = true, "data"
    end
    recipe.toLearn = { proof = proof, Facts = function()
        facts = facts or LazyProf.ProfitUnlearned.Facts(rule.data[id] or recipe, ask)
        return facts
    end }
    return recipe
end

-- Every recipe of the books that can be read, with this character's own `learned`, or
-- `toLearn` for one that takes part without. New tables on every run: the engine keeps its
-- index of makers per table. Then the counts of ProfitUnlearned.Resolve for the shown
-- profession; nil when recipes not learned are switched off.
local function AllRecipes(shown, stock)
    local recipes, counts, order = {}, nil, OrderIds(shown)
    for profKey, saved, learned in EachBook() do
        if learned then
            local rule, ask = Rule(profKey, saved, learned, order, function() return stock end)
            local take, left = {}, nil
            if rule then
                take, left = LazyProf.ProfitUnlearned.Resolve(rule)
                if profKey == shown and rule.on then counts = left end
            end
            for id, from in pairs(saved) do
                recipes[id] = take[id] and UsableToLearn(id, from, take[id], rule, ask)
                    or Usable(id, from, learned[id] and true or false)
            end
        end
    end
    return recipes, counts
end

-- A function (recipe id) -> the name of the profession whose book holds the recipe and
-- cannot be read until its window was opened again; nil for any other recipe. (Not a
-- profession the character has dropped: that window cannot be opened.)
local function UnreadReader()
    local unread = {}
    for profKey, recipes, learned in EachBook() do
        if not learned and LazyProf.ProfitBook:Has(profKey) then
            local info = LazyProf.Constants.PROFESSIONS[profKey]
            unread[#unread + 1] = { name = info and info.name or profKey, recipes = recipes }
        end
    end
    return function(id)
        for _, book in ipairs(unread) do
            if book.recipes[id] then return book.name end
        end
    end
end

-- The recipes this character can use as the saved books have them, without a judgement: a
-- function that answers like V.RecipeReader's (the saved recipe is read only). One not
-- learned that takes part comes as a copy with `toLearn`; whether it does is asked when the
-- recipe is. nil when profKey's own book is missing or cannot be read: then nothing can be
-- said about its recipes.
function Profit.SavedRecipes(profKey)
    local Book = LazyProf.ProfitBook
    local own = Book:All()[profKey]
    if not (own and Book:Current(own)) then return nil end
    local known, unread, order, stock = {}, UnreadReader(), OrderIds(profKey), nil
    local function Stock()
        stock = stock or LazyProf.Inventory:ScanAll()
        return stock
    end
    for key, recipes, learned in EachBook() do
        if learned then
            local rule, ask = Rule(key, recipes, learned, order, Stock)
            known[#known + 1] = { recipes = recipes, learned = learned, rule = rule, ask = ask }
        end
    end
    local met = {}   -- [id] = the recipe with `toLearn`, or false when it takes no part
    local function NotLearned(id)
        for _, book in ipairs(known) do
            local rule, saved = book.rule, book.recipes[id]
            if rule and saved then
                rule.recipes = { [id] = saved }
                local ok, take = pcall(LazyProf.ProfitUnlearned.Resolve, rule)
                if not ok then
                    LazyProf:Debug("pricing", "profit: recipes not learned could not be looked at: " .. tostring(take))
                    -- This answers while a window is drawn, also when a price addon raises
                    -- errors: switched off the rule asks nobody, and the order keeps its recipes.
                    rule.on = false
                    take = LazyProf.ProfitUnlearned.Resolve(rule)
                end
                if take[id] then return UsableToLearn(id, saved, take[id], rule, book.ask) end
            end
        end
        return false
    end
    return function(id)
        for _, book in ipairs(known) do
            if book.learned[id] and book.recipes[id] then return book.recipes[id] end
        end
        if met[id] == nil then met[id] = NotLearned(id) end
        if met[id] then return met[id] end
        local name = unread(id)
        if name then return false, name end
        return nil
    end
end

-- The recipes of a book to judge, by id, those of them he has learned, and the set of
-- those that are there for the shopping order alone.
local function JudgedIds(book, recipes)
    local ids, learned, orderOnly = {}, {}, {}
    for id in pairs(book.recipes) do
        if recipes[id].learned then ids[#ids + 1] = id end
    end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local toLearn = recipes[id].toLearn
        if not toLearn then
            learned[#learned + 1] = id
        elseif toLearn.proof == "order" then
            orderOnly[id] = true
        end
    end
    return ids, learned, orderOnly
end

-- Facts of an item, asked once a run: the answer cannot change halfway.
local function FactsReader()
    local met = {}   -- [itemId] = facts, or false while its data is loading
    return function(itemId)
        if met[itemId] == nil then met[itemId] = LazyProf.ProfitItems:Facts(itemId) or false end
        return met[itemId] or nil
    end, met
end

-- The reagents of the recipes with these ids, each once, by id.
local function ReagentIds(recipeIds, recipes)
    local seen, ids = {}, {}
    for _, id in ipairs(recipeIds) do
        for _, reagent in ipairs(recipes[id].reagents) do
            if not seen[reagent.itemId] then
                seen[reagent.itemId] = true
                ids[#ids + 1] = reagent.itemId
            end
        end
    end
    table.sort(ids)
    return ids
end

-- How many of the items have an auction-side price to buy at (own prices
-- included), and how many of those are Auctionator's of today (no other source
-- tells the age). Then how fresh the others'
-- prices are: the lowest age in days among Auctionator's (nil when none tells
-- it), and whether there are prices but none of them is Auctionator's.
local function CountPrices(itemIds)
    local today, market = 0, 0
    local age, auctionator, others = nil, false, false
    for _, itemId in ipairs(itemIds) do
        local info = LazyProf.ProfitPrices:BuyMarket(itemId)
        if info.kind == "market" then
            market = market + 1
            if not info.yours then
                if info.ageDays == 0 then today = today + 1 end
                if info.source:find("^Auctionator") then
                    auctionator = true
                    if info.ageDays and (not age or info.ageDays < age) then age = info.ageDays end
                else
                    others = true
                end
            end
        end
    end
    return today, market, age, others and not auctionator
end

local function BookFacts(book, recipes, reagentIds, met)
    local facts = { withOutput = 0, several = 0, range = 0, cooldown = 0, cooldowns = {}, notItem = 0, boundMet = {},
                    has10482 = book.recipes[THICK_HIDE_RECIPE] ~= nil,
                    row10572 = book.recipes[LEGGINGS_RECIPE] and recipes[LEGGINGS_RECIPE] }
    local function Count(field, holds)
        if holds then facts[field] = facts[field] + 1 end
    end
    for id, recipe in pairs(book.recipes) do
        local qmin, qmax = recipe.qmin or 0, recipe.qmax or 0
        Count("withOutput", recipe.output)
        Count("several", qmin > 1)
        Count("range", qmin > 0 and qmax > qmin)
        Count("cooldown", recipe.cooldown)
        if recipe.cooldown then
            facts.cooldowns[#facts.cooldowns + 1] = { id = id, name = recipes[id].name, by = recipe.cooldownBy }
        end
        Count("notItem", recipe.odd == "not an item")
    end
    table.sort(facts.cooldowns, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    for _, itemId in ipairs(reagentIds) do
        local item = met[itemId]
        if item and LazyProf.ProfitItems.Bound(item) then
            facts.boundMet[#facts.boundMet + 1] = { itemId = itemId, bind = item.bind }
        end
    end
    return facts
end

-- The professions with a saved book, and those of them this character has whose
-- book is of another game build or reader (only their windows can be opened).
local function SavedBooks()
    local Book = LazyProf.ProfitBook
    local keys, old = {}, {}
    for profKey, book in pairs(Book:All()) do
        keys[#keys + 1] = profKey
        if not Book:Current(book) and Book:Has(profKey) then old[#old + 1] = profKey end
    end
    table.sort(keys)
    table.sort(old)
    return keys, old
end

-- Item names. A name found is kept; a missing one is asked again at every call
-- (the window's redraw then shows it once its data is there) and stands as
-- "item N" meanwhile. `nameless` takes the items without a name yet that the
-- facts do not already wait for, each once; their data is asked for once.
-- `waiting` holds the same items as a set (head.namelessSet): Profit:ItemArrived
-- takes an item out of it when its data comes.
local function NameReader(met)
    local names, nameless, waiting, asked = {}, {}, {}, {}
    return function(itemId)
        if names[itemId] then return names[itemId] end
        local name = LazyProf.Client:GetItemInfo(itemId)
        if name then
            names[itemId] = name
            return name
        end
        if met[itemId] ~= false and not asked[itemId] then
            asked[itemId] = true
            nameless[#nameless + 1] = itemId
            waiting[itemId] = true
            LazyProf.Client:ItemFacts(itemId)
        end
        return "item " .. itemId
    end, nameless, waiting
end
Profit.NameReader = NameReader

-- The judgement of a profession's recipes, learned or taking part, as data: the engine's result,
-- the head the report and the window read, the stock it counted with (the
-- table given to the engine as ctx.stock) and where that stock is
-- (Inventory:ScanAll's breakdown). opts = { mode, minLeave, crafts }
-- (crafts only for the report; the window works its totals out per row).
-- head.names is read lazily: an item without a name yet that the facts do not
-- already wait for is added to head.nameless when its name is asked for.
-- head.scan = { time = ProfitPrices:ScanTime(), now = server time, age, tsm }
-- (age and tsm: see CountPrices).
-- head.unlearned: ProfitUnlearned.Resolve's counts; nil when switched off.
-- head.book.learned, scan.age, scan.tsm, todayCount, marketCount and facts are of the
-- learned recipes alone: what he has not learned changes no mark on what he has.
-- head.yours: the items the judgement asked a price for and got the player's own,
-- also deep in what another profession makes (each can hide a recipe).
-- result.counts, head.yours, yoursCount and loading speak of the list, so they leave out
-- what only `orderOnly` rows asked for. Its item data is waited for all the same (the
-- tab's state takes every loading item), and an own price counts in the order's sums.
function Profit.Judgement(profKey, book, how, opts)
    local Prices, Items, Constants = LazyProf.ProfitPrices, LazyProf.ProfitItems, LazyProf.Constants
    Prices:BeginRun()
    Items:BeginRun()

    local stock, breakdown, stockMeta = LazyProf.Inventory:ScanAll()
    local recipes, unlearned = AllRecipes(profKey, stock)
    local judge, learned, orderOnly = JudgedIds(book, recipes)
    local facts, met = FactsReader()
    local yours, isYours = {}, {}
    local loading, isLoading = 0, {}
    local ctx
    local function ForList() return not orderOnly[ctx.judging] end
    ctx = {
        mode = opts.mode,
        minLeave = opts.minLeave,
        crafts = opts.crafts,
        cutPercent = math.floor(Constants.AUCTION_CUT * 100 + 0.5),
        staleDays = Constants.PRICE_STALE_DAYS,
        recipes = recipes,
        judge = judge,
        price = function(itemId)
            local info = Prices:Lookup(itemId)
            if info.yours and not isYours[itemId] and ForList() then
                isYours[itemId] = true
                yours[#yours + 1] = itemId
            end
            return info
        end,
        market = function(itemId) return Prices:Market(itemId) end,
        facts = function(itemId)
            local item = facts(itemId)
            if not item and not isLoading[itemId] and ForList() then
                isLoading[itemId] = true
                loading = loading + 1
            end
            return item
        end,
        bound = Items.Bound,
        stock = stock,
        orderOnly = orderOnly,
    }
    local result = LazyProf.ProfitEngine.Judge(ctx)

    table.sort(yours)
    local reagentIds = ReagentIds(learned, recipes)
    local today, market, age, tsm = CountPrices(reagentIds)
    local books, oldBooks = SavedBooks()
    local names, nameless, waiting = NameReader(met)
    local head = {
        profession = profKey,
        mode = opts.mode,
        minLeave = opts.minLeave,
        crafts = opts.crafts,
        book = {
            build = book.build,
            count = book.count,
            learned = #learned,
            ms = how and how.ms and math.floor(how.ms + 0.5),
            savedAt = book.savedAt and date("%Y-%m-%d %H:%M", book.savedAt) or "an unknown date",
        },
        unlearned = unlearned,
        books = books,
        oldBooks = oldBooks,
        sources = Prices:Sources(),
        todayCount = today,
        marketCount = market,
        yoursCount = #yours,
        yours = yours,
        scan = { time = Prices:ScanTime(), age = age, now = LazyProf.Client:Now(), tsm = tsm },
        bagsOnly = (stockMeta or {}).bagsOnly,
        loading = loading,
        cooldownCalls = book.cooldownCalls,
        names = names,
        nameless = nameless,
        namelessSet = waiting,
        facts = BookFacts(book, recipes, reagentIds, met),
    }
    return result, head, stock, breakdown
end

-- What BUYING one of an item costs right now, by the rules the engine buys by, from
-- the same price reading and item facts as the judgement; it judges nothing. Ask it
-- for items that are bought only: it says nothing of what a crafted item sells for.
--   { price = whole copper | nil, kind = "fixed" | "market" | "bound" | "none",
--     info = PriceInfo | nil, old = bool }
-- A market price too old to use has old = true and no price (info.price holds
-- it). An item that cannot be bought: what a vendor pays for it. An item whose
-- data is loading: "none".
function Profit.PriceNow(itemId)
    local Items = LazyProf.ProfitItems
    local facts = Items:Facts(itemId)
    if not facts then return { kind = "none", old = false } end
    local info = LazyProf.ProfitPrices:Lookup(itemId)
    if Items.Bound(facts) then
        return { kind = "bound", price = facts.sell or 0, info = info, old = false }
    end
    if not info.price then return { kind = "none", info = info, old = false } end
    local old = info.kind == "market"
        and LazyProf.ProfitEngine.TooOld(info, { staleDays = LazyProf.Constants.PRICE_STALE_DAYS })
    if old then return { kind = info.kind, info = info, old = true } end
    return { kind = info.kind, price = math.ceil(info.price), info = info, old = false }
end

-- The report as lines of text.
local function Report(profKey, book, how, opts)
    local result, head = Profit.Judgement(profKey, book, how, opts)
    local lines = LazyProf.ProfitReport.Lines(result, head)
    if #head.nameless > 0 then
        -- Only the written lines tell which names were missing; the count stands above them.
        head.loading = head.loading + #head.nameless
        lines = LazyProf.ProfitReport.Lines(result, head)
    end
    return lines
end

-- The Profit tab's state ------------------------------------------------------
--
--   Profit:Invalidate()             something that changes a figure happened
--   Profit:TabState(profKey, opts)  state (opts = { mode, minLeave }, each
--                                   defaulting to profile.profit)
--
-- States:
--   { kind = "ok", result, head, stock, breakdown, profKey, ms, unread }
--       breakdown: where the stock is; ms: time of the judgement (nil without a clock)
--       unread(recipe id) -> name of the profession to open once, for a recipe in a
--       saved book of another game build or reader; else nil
--   { kind = "notice", key = "selfFound" | "noAddon" }   Pathfinder:Requirement's
--                                                       checks; text: Text.RequirementNotice
--   { kind = "noBook", profKey }    no saved book: its window was never opened
--   { kind = "oldBook", profKey }   a book of another game build or reader
--   { kind = "error", message }     anything that went wrong inside, as text
-- An "ok" state is kept while its key holds (see InputsKey) and no Invalidate
-- came. Callers: ProfitPrices:SetYours, ProfitBook's cooldown notes, the
-- merchant record of this character's vendor prices (VendorMemory:Record, through
-- LazyProf:ProfitInputChanged), a trainer visit that told something new
-- (TrainerMemory:Capture, the same way) and the Profit tab block of Core/Init.lua
-- (auction house shown and closed, bag changes, Recalculate; item data through
-- Profit:ItemArrived below).
--
--   Profit:ItemArrived(itemId, success)  item data came: true (and the state
--       dropped) when the kept judgement waited for that item - its facts were
--       loading in that run or its name was missing - and the data arrived.
--       The item is no longer waited for either way, so an item the game does
--       not serve (success false) drops nothing, and one arrival drops at most once.
--   Profit:Defer()   a redraw before a recalculation that is on its way (which
--       drops the state again and draws the window itself) answers with the
--       kept state, if its key holds, instead of judging twice. Any Invalidate
--       after it ends that.
local generation = 0
local deferred = nil   -- the generation Defer let the kept state answer for
local kept   -- { key, generation, state }; state.waits: items the judgement waited for

function Profit:Invalidate()
    generation = generation + 1
    -- The last run's price reading is dropped too, so PriceNow answers with the
    -- new prices also when nothing is judged again.
    if LazyProf.ProfitPrices and LazyProf.ProfitPrices.BeginRun then LazyProf.ProfitPrices:BeginRun() end
end

function Profit:Defer()
    deferred = generation
end

function Profit:ItemArrived(itemId, success)
    local state = kept and kept.state
    if not (state and state.kind == "ok") then return false end
    local waits, names = state.waits or {}, state.head and state.head.namelessSet or {}
    if not (waits[itemId] or names[itemId]) then return false end
    waits[itemId], names[itemId] = nil, nil
    if not success then return false end
    self:Invalidate()
    return true
end

-- The book of profKey: read from the window when it shows this character's own
-- list of that profession, else the saved one.
local function TabBook(profKey)
    local Client, Book = LazyProf.Client, LazyProf.ProfitBook
    if Client:IsOpen() and Client:GetLine() == profKey then
        return Book:Capture(profKey)
    end
    return Book:All()[profKey], nil
end

-- What the judgement reads besides prices, stock and item facts: every saved
-- book (which ones, their time, count, whether they are of this build and, if not,
-- whether the character still has the profession) with the learned recipes of each that
-- AllRecipes would mark, how the shown book was come by (the head's "read in N ms"), the
-- day the prices count as today, the two settings that say which recipes not learned
-- count, and those the shopping order needs. (Only those: a learned recipe added to the
-- order or taken from it judges nothing again.)
local function InputsKey(profKey, opts, book, how)
    local Book, Client, profile = LazyProf.ProfitBook, LazyProf.Client, LazyProf.db.profile
    local parts = { profKey, opts.mode, tostring(opts.minLeave),
                    tostring(profile.profit.unlearned), tostring(profile.includeCurrencyRecipes),
                    tostring(book.savedAt), tostring(book.count), tostring(how and how.ms),
                    tostring(Client.Now and math.floor(Client:Now() / 86400)) }
    local all, keys = Book:All(), {}
    for key in pairs(all) do keys[#keys + 1] = key end
    table.sort(keys)
    local order, needed = OrderIds(profKey), {}
    for _, key in ipairs(keys) do
        local saved = all[key]
        local current = Book:Current(saved)
        parts[#parts + 1] = key .. "@" .. tostring(saved.savedAt) .. "/" .. tostring(saved.count) ..
            (current and "+" or Book:Has(key) and "-" or "dropped")
        if current then
            local learned, ids = Book:Learned(key), {}
            for id in pairs(saved.recipes or {}) do
                if learned[id] then
                    ids[#ids + 1] = id
                elseif order[id] then
                    needed[#needed + 1] = id
                end
            end
            table.sort(ids)
            parts[#parts + 1] = table.concat(ids, ",")
        end
    end
    table.sort(needed)
    parts[#parts + 1] = "order " .. table.concat(needed, ",")
    return table.concat(parts, "\031")
end

local function Clock()
    local clock = _G.debugprofilestop
    return clock and clock() or nil
end

local function State(profKey, opts)
    local notice = LazyProf.Pathfinder:Requirement({}, 0, 0)
    if notice == "selfFound" or notice == "noAddon" then
        return { kind = "notice", key = notice }
    end
    local book, how = TabBook(profKey)
    if not book then return { kind = "noBook", profKey = profKey } end
    if not LazyProf.ProfitBook:Current(book) then return { kind = "oldBook", profKey = profKey } end

    local key = InputsKey(profKey, opts, book, how)
    if kept and kept.key == key and (kept.generation == generation or deferred == generation) then
        return kept.state
    end

    local started = Clock()
    local result, head, stock, breakdown = Profit.Judgement(profKey, book, how,
        { mode = opts.mode, minLeave = opts.minLeave })
    local stopped = Clock()
    local ms = started and stopped and stopped - started or nil
    local waits = {}
    local Items = LazyProf.ProfitItems
    for _, itemId in ipairs((Items and Items.LoadingIds) and Items:LoadingIds() or {}) do waits[itemId] = true end
    local state = { kind = "ok", result = result, head = head, stock = stock, breakdown = breakdown,
                    profKey = profKey, ms = ms, waits = waits, unread = UnreadReader() }
    kept = { key = key, generation = generation, state = state }
    LazyProf:Debug("ui", string.format("profit tab: judged %d recipes in %s ms",
        #result.rows, ms and string.format("%.0f", ms) or "?"))
    return state
end

function Profit:TabState(profKey, opts)
    local defaults = LazyProf.db.profile.profit
    opts = { mode = (opts and opts.mode) or defaults.mode,
             minLeave = (opts and opts.minLeave) or defaults.minLeave }
    local ok, state = pcall(State, profKey, opts)
    if not ok then
        kept = nil
        return { kind = "error", message = tostring(state) }
    end
    return state
end

function Profit:RunDiagnostic(args)
    if LazyProf.ClientFamily ~= "forever" then
        LazyProf:Print("diag profit: this report is for WoW Forever.")
        return
    end
    local opts, problem = Profit.ParseArgs(args)
    if not opts then
        LazyProf:Print(problem)
        return
    end
    -- An error is shown as text to paste, never as a window that stays away.
    local ok, lines, message = pcall(function()
        local profKey, book, how = ShownBook()
        if not book then
            return nil, "diag profit: open a profession window once, then run it again."
        end
        if not LazyProf.ProfitBook:Current(book) then
            return nil, "diag profit: the recipes of " .. profKey ..
                " were read by another game or addon version - open its window, then run it again."
        end
        return Report(profKey, book, how, opts)
    end)
    if not ok then
        lines = { "diag profit: " .. (args or ""), "SECTION ERROR: profit: " .. tostring(lines) }
    elseif not lines then
        LazyProf:Print(message)
        return
    end
    LazyProf:Print("diag profit: output ready - copy it from the window that opened.")
    LazyProf:ShowDiagnosticOutput(table.concat(lines, "\n"))
end
