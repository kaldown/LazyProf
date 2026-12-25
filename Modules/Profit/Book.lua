-- Modules/Profit/Book.lua
-- The recipe book of each profession, kept account-wide so the profit view
-- works with the profession window closed.
--
--   ProfitBook:Capture(profKey)   saved, how: reads the game when the window shows
--                                 profKey and the saved book is missing or out of
--                                 date (another build, reader version or recipe
--                                 count); a book that stands is only asked for
--                                 cooldowns it does not know of yet
--   ProfitBook:Has(profKey)       whether this character has the profession now
--   ProfitBook:Learned(profKey)   { [recipeId] = true }; empty for a profession
--                                 this character does not have (any more). Empty also
--                                 while it is not known what he learned (never read on
--                                 this character, or the window's list is not there yet):
--                                 then no recipe can be called not learned. For the open
--                                 profession every call reads the client's whole list.
--   ProfitBook:Current(saved)     whether a saved book is of the running game build
--                                 and of this reader
--   ProfitBook:Last()             the profession read last by this character
--   ProfitBook:All()              { [profKey] = saved }
--   ProfitBook:ReagentSet()       { [itemId] = true } over every saved book
--
-- Saved shape: db.global.profitBooks[profKey] =
--   { version, build, count, savedAt, recipes = { [id] = recipe without `learned` },
--     cooldownCalls = { recipe, spell } (which calls the client had at that read) }.
-- The planner's own map db.char.learnedRecipes is only read, never written.
local ADDON_NAME, LazyProf = ...

local ProfitBook = {}
LazyProf.ProfitBook = ProfitBook

-- The reader's version, saved with each book: a book of another one is read again.
-- Raise it when the reader (Client:RecipeBook, or Capture below) changes what it reads.
-- (Not raised for `fixed`: a book without it is as right as before, the history only does
-- not know what an odd recipe of it cost, until the next build has the book read again.)
local BOOK_VERSION = 1

local function Books()
    local global = LazyProf.db and LazyProf.db.global
    if not global then return {} end
    global.profitBooks = global.profitBooks or {}
    return global.profitBooks
end

local function ShowsProfession(profKey)
    local Client = LazyProf.Client
    if not (Client and Client.GetLine) then return false end
    -- A closed window lists nothing, whatever the client still names.
    if Client.IsOpen and not Client:IsOpen() then return false end
    return Client:GetLine() == profKey
end

local function SetCooldown(recipe, by)
    recipe.cooldown, recipe.cooldownBy = true, by
end

-- The game may tell of a cooldown only while the recipe is cooling down, so the
-- recipes this character knows are asked again. "None" is no news: a cooldown
-- once told stays.
local function LearnCooldowns(saved, profKey)
    local Client = LazyProf.Client
    for id in pairs(Client:KnownRecipeIds(profKey)) do
        local recipe = saved.recipes[id]
        local by = recipe and not recipe.cooldown and Client:RecipeCooldown(id)
        if by then
            SetCooldown(recipe, by)
            -- Written in place (count and savedAt stay): a recipe on a cooldown makes no reagent.
            if LazyProf.Profit and LazyProf.Profit.Invalidate then LazyProf.Profit:Invalidate() end
        end
    end
end

function ProfitBook:Capture(profKey)
    local Client = LazyProf.Client
    local books = Books()
    local saved = books[profKey]
    if not Client or not Client.RecipeCount then return saved, nil end
    local count = Client:RecipeCount()
    if not count or not ShowsProfession(profKey) then return saved, nil end

    local current = saved ~= nil and self:Current(saved)
    if current and saved.count == count then
        LearnCooldowns(saved, profKey)
        LazyProf.CharStore:Get().profitLast = profKey
        return saved, { saved = true, savedAt = saved.savedAt }
    end

    -- A list that is not the player's own (linked, guild) gives no book.
    local book = Client:RecipeBook()
    if not book then return saved, nil end

    local recipes = {}
    for id, recipe in pairs(book.recipes) do
        local copy = {}
        for k, v in pairs(recipe) do
            if k ~= "learned" then copy[k] = v end
        end
        local before = current and saved.recipes[id]
        if before and before.cooldown and not copy.cooldown then SetCooldown(copy, before.cooldownBy) end
        recipes[id] = copy
    end
    saved = { version = BOOK_VERSION, build = Client:BuildString(), count = book.count or count,
              savedAt = Client:Now(), recipes = recipes, cooldownCalls = book.cooldownCalls }
    books[profKey] = saved
    LazyProf.CharStore:Get().profitLast = profKey
    return saved, { read = true, ms = book.ms }
end

function ProfitBook:Has(profKey)
    if ShowsProfession(profKey) then return true end
    local Client = LazyProf.Client
    return Client ~= nil and Client.ProfessionRank ~= nil and (Client:ProfessionRank(profKey) or 0) > 0
end

function ProfitBook:Current(saved)
    return saved.version == BOOK_VERSION and saved.build == LazyProf.Client:BuildString()
end

function ProfitBook:Learned(profKey)
    -- The planner's saved map outlives a dropped profession.
    if not self:Has(profKey) then return {} end
    local Client = LazyProf.Client
    if Client and Client.KnownRecipeIds and ShowsProfession(profKey) then
        return Client:KnownRecipeIds(profKey)
    end
    local map = LazyProf.db and LazyProf.db.char and LazyProf.db.char.learnedRecipes
    return (map and map[profKey]) or {}
end

function ProfitBook:Last()
    return LazyProf.CharStore:Get().profitLast
end

function ProfitBook:All()
    return Books()
end

function ProfitBook:ReagentSet()
    local set = {}
    for _, saved in pairs(Books()) do
        for _, recipe in pairs(saved.recipes or {}) do
            for _, reagent in ipairs(recipe.reagents or {}) do
                set[reagent.itemId] = true
            end
        end
    end
    return set
end
