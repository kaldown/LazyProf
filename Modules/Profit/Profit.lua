-- Modules/Profit/Profit.lua
-- /lp diag profit (WoW Forever): puts the saved recipe books, the current prices,
-- the item facts and the owned stock into the profit engine and shows its
-- report as text in the copyable window.
--
--   Profit.ParseAmount(text)       copper | nil, why (an amount as typed)
--   Profit.ParseArgs(s)            { mode, minLeave, crafts } | nil, what to say
--   Profit:RunDiagnostic(args)     the command
--   Profit.Judgement(...)          the judgement as data (report and window)
--   Profit:Invalidate(), Profit:TabState(profKey, opts)   the Profit tab's
--                                  state, judged once per changed input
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

-- Every recipe of the saved books with this character's own `learned`. A book of
-- another game build or reader is left out: a changed recipe would make a reagent
-- at a cost that is not true. New tables on every run: the engine keeps its index of makers
-- per table, and the saved book must not learn who knows what.
local function AllRecipes()
    local recipes = {}
    for profKey, book in pairs(LazyProf.ProfitBook:All()) do
        local current = LazyProf.ProfitBook:Current(book)
        local learned = current and LazyProf.ProfitBook:Learned(profKey)
        for id, saved in pairs(current and book.recipes or {}) do
            local recipe = {}
            for k, v in pairs(saved) do recipe[k] = v end
            recipe.name = recipe.name or ("recipe " .. id)
            recipe.learned = learned[id] and true or false
            recipes[id] = recipe
        end
    end
    return recipes
end

-- The learned recipes of a book, by id.
local function LearnedIds(book, recipes)
    local ids = {}
    for id in pairs(book.recipes) do
        if recipes[id].learned then ids[#ids + 1] = id end
    end
    table.sort(ids)
    return ids
end

-- Facts of an item, asked once a run: the answer cannot change halfway.
local function FactsReader()
    local met = {}   -- [itemId] = facts, or false while its data is loading
    return function(itemId)
        if met[itemId] == nil then met[itemId] = LazyProf.ProfitItems:Facts(itemId) or false end
        return met[itemId] or nil
    end, met
end

-- The reagents of the judged recipes, each once, by id.
local function ReagentIds(judge, recipes)
    local seen, ids = {}, {}
    for _, id in ipairs(judge) do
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
-- included), how many of those are Auctionator's of today (no other source
-- tells the age), and how many are the player's own.
local function CountPrices(itemIds)
    local today, market, yours = 0, 0, 0
    for _, itemId in ipairs(itemIds) do
        local info = LazyProf.ProfitPrices:BuyMarket(itemId)
        if info.kind == "market" then
            market = market + 1
            if info.yours then yours = yours + 1
            elseif info.ageDays == 0 then today = today + 1 end
        end
    end
    return today, market, yours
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

-- Item names, each asked once a run. `nameless` takes the items without a name
-- yet that the facts do not already wait for; their data is asked for.
local function NameReader(met)
    local names, nameless = {}, {}
    return function(itemId)
        if not names[itemId] then
            local name = LazyProf.Client:GetItemInfo(itemId)
            if not name and met[itemId] ~= false then
                nameless[#nameless + 1] = itemId
                LazyProf.Client:ItemFacts(itemId)
            end
            names[itemId] = name or ("item " .. itemId)
        end
        return names[itemId]
    end, nameless
end

-- The judgement of a profession's learned recipes as data: the engine's result,
-- the head the report and the window read, and the stock it counted with (the
-- table given to the engine as ctx.stock). opts = { mode, minLeave, crafts }
-- (crafts only for the report; the window works its totals out per row).
-- head.names is read lazily: an item without a name yet that the facts do not
-- already wait for is added to head.nameless when its name is asked for.
function Profit.Judgement(profKey, book, how, opts)
    local Prices, Items, Constants = LazyProf.ProfitPrices, LazyProf.ProfitItems, LazyProf.Constants
    Prices:BeginRun()
    Items:BeginRun()

    local recipes = AllRecipes()
    local judge = LearnedIds(book, recipes)
    local facts, met = FactsReader()
    local stock, _, stockMeta = LazyProf.Inventory:ScanAll()
    local result = LazyProf.ProfitEngine.Judge({
        mode = opts.mode,
        minLeave = opts.minLeave,
        crafts = opts.crafts,
        cutPercent = math.floor(Constants.AUCTION_CUT * 100 + 0.5),
        staleDays = Constants.PRICE_STALE_DAYS,
        recipes = recipes,
        judge = judge,
        price = function(itemId) return Prices:Lookup(itemId) end,
        market = function(itemId) return Prices:Market(itemId) end,
        facts = facts,
        bound = Items.Bound,
        stock = stock,
    })

    local reagentIds = ReagentIds(judge, recipes)
    local today, market, yours = CountPrices(reagentIds)
    local books, oldBooks = SavedBooks()
    local names, nameless = NameReader(met)
    local head = {
        profession = profKey,
        mode = opts.mode,
        minLeave = opts.minLeave,
        crafts = opts.crafts,
        book = {
            build = book.build,
            count = book.count,
            learned = #judge,
            ms = how and how.ms and math.floor(how.ms + 0.5),
            savedAt = book.savedAt and date("%Y-%m-%d %H:%M", book.savedAt) or "an unknown date",
        },
        books = books,
        oldBooks = oldBooks,
        sources = Prices:Sources(),
        todayCount = today,
        marketCount = market,
        yoursCount = yours,
        bagsOnly = (stockMeta or {}).bagsOnly,
        loading = Items:LoadingCount(),
        cooldownCalls = book.cooldownCalls,
        names = names,
        nameless = nameless,
        facts = BookFacts(book, recipes, reagentIds, met),
    }
    return result, head, stock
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
--   { kind = "ok", result, head, stock, profKey, ms }   ms: time of the judgement
--                                                       (nil without a clock)
--   { kind = "notice", key = "selfFound" | "noAddon" }   Pathfinder:Requirement's
--                                                       checks; text: Text.RequirementNotice
--   { kind = "noBook", profKey }    no saved book: its window was never opened
--   { kind = "oldBook", profKey }   a book of another game build or reader
--   { kind = "error", message }     anything that went wrong inside, as text
-- An "ok" state is kept while its key holds (see InputsKey) and no Invalidate
-- came: callers are ProfitPrices:SetYours, ProfitBook's cooldown notes and
-- LazyProf:OnAuctionHouseShown.
local generation = 0
local kept   -- { key, state }

function Profit:Invalidate()
    generation = generation + 1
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
-- book (which ones, their time, count and whether they are of this build) with
-- the learned recipes of each that AllRecipes would mark, how the shown book was
-- come by (the head's "read in N ms"), and the day the prices count as today.
local function InputsKey(profKey, opts, book, how)
    local Book, Client = LazyProf.ProfitBook, LazyProf.Client
    local parts = { profKey, opts.mode, tostring(opts.minLeave), generation,
                    tostring(book.savedAt), tostring(book.count), tostring(how and how.ms),
                    tostring(Client.Now and math.floor(Client:Now() / 86400)) }
    local all, keys = Book:All(), {}
    for key in pairs(all) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local saved = all[key]
        local current = Book:Current(saved)
        parts[#parts + 1] = key .. "@" .. tostring(saved.savedAt) .. "/" .. tostring(saved.count) ..
            (current and "+" or "-")
        if current then
            local learned, ids = Book:Learned(key), {}
            for id in pairs(saved.recipes or {}) do
                if learned[id] then ids[#ids + 1] = id end
            end
            table.sort(ids)
            parts[#parts + 1] = table.concat(ids, ",")
        end
    end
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
    if kept and kept.key == key then return kept.state end

    local started = Clock()
    local result, head, stock = Profit.Judgement(profKey, book, how, { mode = opts.mode, minLeave = opts.minLeave })
    local stopped = Clock()
    local ms = started and stopped and stopped - started or nil
    local state = { kind = "ok", result = result, head = head, stock = stock, profKey = profKey, ms = ms }
    kept = { key = key, state = state }
    LazyProf:Debug("ui", string.format("profit tab: judged %d recipes in %s ms",
        head.book.learned, ms and string.format("%.0f", ms) or "?"))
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
