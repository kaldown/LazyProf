-- Modules/History/Store.lua
-- The saved history of what the player crafted, bought, listed and sold: a saved
-- variable of its own for the whole account, beside the settings and not touched
-- by their reset.
--
--   _G.LazyProfHistory = { version = 1,
--       records = { record, ... },        -- the oldest first, at most 10000
--       costs = { [house] = state } }     -- what items cost him, per auction house
--                                            (state: Modules/History/Costs.lua)
--   record = { kind = "craft" | "buy" | "list" | "sold" | "expired" | "cancelled",
--              time = server time, char = GUID, house = auction house key | nil,
--              item = itemId | nil, name = the item's name | nil, units, ... }
--     Never the name of another player. What is not known is an absent field.
--     The costs are changed with each record and never worked out again from the
--     records: dropping the oldest records changes no cost.
--
--   H:Open()            at login (OnEnable): reads the save or makes one. Parts of a
--                       wrong type are replaced by empty ones, holes in the records
--                       are closed. A save of a newer version, or with a version that
--                       is no whole number from 1 up, is left as it is: nothing is
--                       read from it or recorded. No version at all counts as 1.
--   H:Writable()        true, or false and the reason as text
--   H:Add(record)       saves the record and returns that same table (a caller may
--                       change it later, in place); time, char and house are filled in
--                       where the caller left them out. nil: not writable, or no
--                       table with a `kind`
--   H:Records()         the readable records, the oldest first; others stay in the save
--   H:Costs(house)      the cost state of that house, or of the player's own when nil;
--                       a table nobody saves while not writable or without a house
--   H:Id(name)          the item of that name, from his `craft` and `list` records, else
--                       from the saved recipe books (the output of the recipe of that
--                       name: a book has no item names); nil when none or two fit
local ADDON_NAME, LazyProf = ...

local H = {}
LazyProf.History = H

local VERSION = 1
local MAX_RECORDS = 10000
local NAMES_ITS_ITEM = { craft = true, list = true }

local saved = nil                               -- the save while it can be written
local reason = "The history is not loaded yet."  -- why it cannot be

-- Moves the records together where an index is missing, in the order of the indexes.
local function CloseHoles(records)
    local keys = {}
    for key in pairs(records) do
        if type(key) == "number" then keys[#keys + 1] = key end
    end
    local unbroken = 0
    for _ in ipairs(records) do unbroken = unbroken + 1 end
    if unbroken == #keys then return end
    table.sort(keys)
    local list = {}
    for i, key in ipairs(keys) do
        list[i] = records[key]
        records[key] = nil
    end
    for i, record in ipairs(list) do records[i] = record end
end

local function Refuse(why)
    saved, reason = nil, why .. " It is left as it is and nothing is recorded."
end

function H:Open()
    local save = _G.LazyProfHistory
    if type(save) ~= "table" then
        save = {}
        _G.LazyProfHistory = save
    end
    local version = save.version
    if version ~= nil and not (type(version) == "number" and version >= 1 and version == math.floor(version)) then
        return Refuse("The saved history has a version that cannot be read.")
    elseif version and version > VERSION then
        return Refuse("The saved history is from a newer version of LazyProf.")
    end
    save.version = VERSION
    if type(save.records) ~= "table" then save.records = {} end
    if type(save.costs) ~= "table" then save.costs = {} end
    CloseHoles(save.records)
    saved, reason = save, nil
end

function H:Writable()
    return saved ~= nil, reason
end

local function House()
    return LazyProf.Client:AuctionHouseKey(false)
end

local function Readable(record)
    return type(record) == "table" and type(record.kind) == "string"
end

function H:Add(record)
    if not (saved and Readable(record)) then return nil end
    record.time = record.time or LazyProf.Client:Now()
    record.char = record.char or LazyProf.CharStore:Guid()
    record.house = record.house or House()
    local records = saved.records
    records[#records + 1] = record
    while #records > MAX_RECORDS do table.remove(records, 1) end
    return record
end

function H:Records()
    local list = {}
    for _, record in ipairs(saved and saved.records or {}) do
        if Readable(record) then list[#list + 1] = record end
    end
    return list
end

function H:Costs(house)
    house = saved and (house or House())
    if not house then return {} end
    if type(saved.costs[house]) ~= "table" then saved.costs[house] = {} end
    return saved.costs[house]
end

local function Table(value) return type(value) == "table" and value or {} end

function H:Id(name)
    if not (saved and name) then return nil end
    local found, two
    local function Fits(id)
        if type(id) ~= "number" then return end
        two = two or (found ~= nil and found ~= id)
        found = id
    end
    for _, record in ipairs(self:Records()) do
        if NAMES_ITS_ITEM[record.kind] and record.name == name then Fits(record.item) end
    end
    if not found then
        for _, book in pairs(LazyProf.ProfitBook:All()) do
            for _, recipe in pairs(Table(Table(book).recipes)) do
                recipe = Table(recipe)
                if recipe.name == name then Fits(recipe.output) end
            end
        end
    end
    if two then return nil end
    return found
end
