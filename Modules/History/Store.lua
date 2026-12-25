-- Modules/History/Store.lua
-- The saved history of what the player crafted, bought, listed and sold: a saved
-- variable of its own for the whole account, beside the settings and not touched
-- by their reset.
--
--   _G.LazyProfHistory = { version = 1,
--       records = { record, ... },        -- the oldest first, at most 10000
--       costs = { [house] = state },      -- what items cost him, per auction house
--                                            (state: Modules/History/Costs.lua)
--       paid = { [char] = { { item, units, total = copper for all, time, left | nil }, ... } } }
--                                         -- what was paid at the auction house, the oldest
--                                            first, until the mail with the items is taken.
--                                            left: units not taken yet, once some are. Made
--                                            at the first purchase; at most 50 a character,
--                                            none older than 31 days (a mail lives 30)
--       serial = the last id given to a craft record | nil,
--       since = { [char] = the moment from which on all of his trade is recorded } | nil
--   record = { kind = "craft" | "buy" | "list" | "unlisted" | "ended" | "owned" | "sold" |
--                     "expired" | "cancelled",
--              time = server time, char = GUID, house = auction house key | nil,
--              item = itemId | nil, name = the item's name | nil, units, ... }
--     Never the name of another player. What is not known is an absent field.
--     The costs are changed with each record and never worked out again from the
--     records: dropping the oldest records changes no cost.
--
--   H.MOST_RECORDS      how many records are kept: the oldest go first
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
--   H:Touch()           to be called after changing a saved record in place
--   H:Stamp()           a number that is another one after every Add and Touch, to know
--                       whether the records changed. Of this session, not saved
--   H:NextId()          the next id for a craft record, counted up in the save; nil when not
--                       writable. Without a readable count: above the highest id of the
--                       `craft` records
--   H:MarkSince()       writes the moment of now as this character's `since`, once
--   H:Since(guid)       that moment, or nil
--   H:Records()         the readable records, the oldest first; others stay in the save
--   H:Costs(house)      the cost state of that house, or of the player's own when nil;
--                       a table nobody saves while not writable or without a house
--   H:NotePaid(paid)    remembers a purchase of this character: { item, units, total }.
--                       Returns whether it did
--   H:TakePaid(itemId, n, mail) -> copper, entry | nil
--                       what this character paid for n units out of a mail, and the
--                       remembered purchase they are of. mail (all optional):
--                         rest   units of the item still in the mail, these among them (n)
--                         units  units of the whole purchase as the mail says it
--                         total  what all of them cost, when an invoice says it
--                         of     the purchase the units before these were of
--                       `of` goes before all. Else a purchase fits when as many of its units
--                       are left as are in the mail, and `units` are its own; when two fit
--                       and one unit of them did not cost the same: none. With `total` it is
--                       only to be used up, and units are enough: first the one of that
--                       total, then one with that rest, then the newest. Each unit is given
--                       out once
--   H:Id(name)          the item of that name, from his `craft` and `list` records, else
--                       from the saved recipe books (the output of the recipe of that
--                       name: a book has no item names); nil when none or two fit
local ADDON_NAME, LazyProf = ...

local H = {}
LazyProf.History = H

H.MOST_RECORDS = 10000

local VERSION = 1
local MAX_PAID = 50                 -- remembered purchases of a character
local PAID_AGE = 31 * 86400         -- seconds one is remembered
local NAMES_ITS_ITEM = { craft = true, list = true }

local saved = nil                               -- the save while it can be written
local reason = "The history is not loaded yet."  -- why it cannot be
local stamp = 0                                 -- how often the records changed this session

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
    while #records > H.MOST_RECORDS do table.remove(records, 1) end
    self:Touch()
    return record
end

function H:Touch() stamp = stamp + 1 end
function H:Stamp() return stamp end

function H:Records()
    local list = {}
    for _, record in ipairs(saved and saved.records or {}) do
        if Readable(record) then list[#list + 1] = record end
    end
    return list
end

local function Count(value)
    return type(value) == "number" and value >= 0 and value < math.huge and value == math.floor(value)
end

function H:NextId()
    if not saved then return nil end
    if not Count(saved.serial) then
        saved.serial = 0
        for _, record in ipairs(self:Records()) do
            if record.kind == "craft" and Count(record.id) then saved.serial = math.max(saved.serial, record.id) end
        end
    end
    saved.serial = saved.serial + 1
    return saved.serial
end

function H:Since(guid)
    local since = saved and saved.since
    local moment = guid and type(since) == "table" and since[guid]
    return type(moment) == "number" and moment or nil
end

function H:MarkSince()
    local guid = saved and LazyProf.CharStore:Guid()
    if not guid or self:Since(guid) then return end
    if type(saved.since) ~= "table" then saved.since = {} end
    saved.since[guid] = LazyProf.Client:Now()
end

function H:Costs(house)
    house = saved and (house or House())
    if not house then return {} end
    if type(saved.costs[house]) ~= "table" then saved.costs[house] = {} end
    return saved.costs[house]
end

local function Amount(value) return type(value) == "number" and value > 0 and value < math.huge end

-- The remembered purchases of this character that can be read and are not too old, as a list
-- of its own (the entries are those of the save).
local function Purchases(char)
    local kept, now = {}, LazyProf.Client:Now()
    local list = type(saved.paid) == "table" and saved.paid[char]
    if type(list) ~= "table" then return kept end
    CloseHoles(list)
    for _, paid in ipairs(list) do
        if type(paid) == "table" and Amount(paid.item) and Amount(paid.units) and Amount(paid.total)
                and Amount(paid.time) and now - paid.time <= PAID_AGE and (paid.left == nil or Amount(paid.left)) then
            kept[#kept + 1] = paid
        end
    end
    return kept
end

function H:NotePaid(paid)
    local char = saved and LazyProf.CharStore:Guid()
    if not (char and type(paid) == "table" and Amount(paid.item) and Amount(paid.units) and Amount(paid.total)) then
        return false
    end
    local list = Purchases(char)
    list[#list + 1] = { item = paid.item, units = paid.units, total = paid.total, time = LazyProf.Client:Now() }
    while #list > MAX_PAID do table.remove(list, 1) end
    if type(saved.paid) ~= "table" then saved.paid = {} end
    saved.paid[char] = list
    return true
end

function H:TakePaid(itemId, n, mail)
    local char = saved and LazyProf.CharStore:Guid()
    if not char then return nil end
    mail = mail or {}
    local rest = mail.rest or n
    local list = Purchases(char)
    local found, foundRank
    for i = #list, 1, -1 do
        local paid, rank = list[i], nil
        local left = paid.left or paid.units
        if paid.item == itemId and left >= n then
            if paid == mail.of then
                rank = 4
            elseif mail.units and paid.units ~= mail.units then
                rank = nil
            elseif mail.total then
                rank = (paid.total == mail.total and 2 or 0) + (left == rest and 1 or 0)
            elseif left == rest then
                rank = 0
            end
        end
        if rank and (not found or rank > foundRank) then
            found, foundRank = i, rank
        elseif rank and not mail.total and rank == foundRank
                and paid.total * list[found].units ~= list[found].total * paid.units then
            -- (Two prices: only the one the mail began with could still tell.)
            foundRank = 1
        end
    end
    if not found or foundRank == 1 and not mail.total then return nil end
    local paid = list[found]
    paid.left = (paid.left or paid.units) - n
    if paid.left <= 0 then table.remove(list, found) end
    saved.paid[char] = list
    return paid.total * n / paid.units, paid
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
