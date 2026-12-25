-- Modules/History/Ledger.lua
-- Which auctions the player had and how each ended, put together from the records of
-- the history (their kinds and fields: Modules/History/Recorder.lua). Pure: no game call
-- and no setting is read. Nothing worked out here is saved, and no record is changed:
-- what a listing or an end holds of a record (cost, from) is the record's own table and
-- only to be read.
--
--   L.Open(records, opts) -> run   sorts the records by item and character
--   L.Step(run) -> done            judges one item; true when none is left
--   L.Close(run) -> ledger
--   L.Build(records, opts) -> ledger   the three in one go
--     opts = { house = the auction house key the ledger is of, now = server time,
--              since = { [char] = moment }, oldest, mailLife, moneyDelay, slack, steps }
--     Of the last six only `oldest` and `steps` are used so far; run.opts keeps them all.
--
-- ledger = { items = { [itemId] = item }, ids = { itemId, ... },
--            unplaced = { noHouse, noItem, noDate, noUnits },
--            records = how many there are, oldest = opts.oldest or the first moment of any }
--     Only items with a `craft` record that were put up at least once: with a listing or an
--     end. ids: in the order the records first name them.
--     unplaced: records without an auction house; without an item, by id or by name; and
--     without a moment, or a mail without `daysLeft`. Those of noHouse and noItem are in no
--     item, those of noDate are.
--     noUnits: `list` records of the items here that do not say how many auctions were
--     created, so that some of them can be missing among the listings.
-- item = { id, name | nil, since = moment of its first record | nil, crafts = { record, ... },
--          buys = {}, listings = { listing, ... }, ends = { end, ... } }   the oldest first
--
-- A LISTING is one auction. A `list` record of n units of an item that does not stack is n
-- listings with one price and moment; a post of a stack is one listing of n units that can
-- sell in parts. An auction an `owned` list shows and no `list` record names is a listing of
-- its own with what that list gives; but a row with fewer ids than units takes such auctions
-- of the same item and price first (older records have one id for a row of n).
-- listing = { char, at, units, price, bid, deposit, duration, auction, cost, market,
--             marketDays, record, state, ["end"], ends, seen, gone, either }
--     at: when it was put up; nil when only an `owned` list tells of it. seen: when such a
--     list first showed it, nil when none did. units: nil when not known.
--     price, bid: of one unit. Of a stack only an `owned` list tells of, neither: it is not
--     known whether the list means one unit or all.
--     deposit: of a stack all that was paid. Of a row its share, in whole copper: what was
--     paid is for all units posted, also those that were never created. What does not divide
--     goes, a copper each, to the first auctions of the row, so the shares of a row that was
--     created whole add up to it, and those of one row can differ by one copper. nil when
--     it is not known for how many it was paid.
--     duration: 1 | 2 | 3 (L.SECONDS). cost, market, marketDays: the record's cost, listing
--     and listingDays. record: its `list` record, nil without one.
--     state: "ended"  what ended it is tied to it: ["end"]
--            "up"     younger than its duration, or up in the newest `owned` list and the time
--                     that list gave it is not over
--            "over"   neither: ended, but how was not read yet
--     gone = true: over whatever its age, as a complete list asked for after it was put up does
--     not have it any more, or as an end has its id that is not tied to it (either).
--     ends: every end tied to it, nil without one. A stack can have several, the parts sold;
--     ["end"] is then the one that closed it: the rest that came back, or the last part when
--     all is sold. As long as neither is so ["end"] is nil.
--     either = true: more than one row could have taken its auction id. The number of
--     listings is right, but no end is tied by that id (the end has it as `auction`).
--
-- A `list` record says whether it is a row (`several`). When a row does not say how many were
-- created, its listings are those with an id (one at least, as the record was made for one)
-- and the auctions of an `owned` list that fit it, never more than were posted.
-- Records of before `several` was do not say whether the item stacks. It does when a mail or
-- a list had several units of it in one, or another post says so; else it does not when a
-- post says so or got several ids, or an unrecorded auction of one unit fits a row. When
-- nothing tells, a post with its ids kept got them all, so one id is one stack; an older one
-- is a row, if it can be one (ROW_MOST).
--
-- An END is an auction that sold, ran out or was cancelled, or a part of a stack that sold.
-- The same one is seen up to three times: an `ended` record (the moment, the id), an `owned`
-- list with it sold, a mail (the money or the item, the price, the deposit). They are one
-- end: by id where both have one; an `ended` record without an id is that of the same
-- character, item and outcome at most SAME_MOMENT seconds away, or a sale the list shows; a
-- mail is that of an end of the same character, item and outcome without one, when it was
-- taken after it (without its moment: not before the last list that showed it sold) and its
-- price and units fit. The attachments of one returned mail (same character, item, moment
-- taken and `daysLeft`) are one auction, unless no stack that ended or was put up is left for
-- as many: all returned mails share the stacks there are, each of which came back once
-- (JoinReturns). So counts are auctions, not records.
-- The order of the records of one moment changes nothing in a listing or an end.
-- end = { how = "sold" | "expired" | "cancelled", char, units, taken, at, price, cut, deposit,
--         received, cost, costAbout, from, fee, auction, buyers, daysLeft, listing, sure,
--         either, covered, records }
--     at: the moment it ended by an `ended` record, the first when several tell of it; else nil.
--     taken: when its mail was taken; nil while there is none, and with it all a mail tells:
--     price (of ALL its units, before the cut), cut, deposit (what came back), received, cost,
--     costAbout, from, buyers, daysLeft. units: 1 for a single item, else the mail's.
--     fee: of a cancel, nil when not known. auction: its id, also when no listing has it.
--     listing, sure: the auction it is the end of, and how that is known: "id" = by its number.
--     Both are nil when it is not known. What comes from the listing (price, deposit, how long it
--     was up) is then proven, whatever `either` says.
--     either = true: says nothing of the listing, but that the mail is not proven to be this
--     end's, of a sale or a return: its mail (price, cut, deposit, received, cost, from, units,
--     taken ...) can be that of another auction, or another mail its own; or the attachments of a
--     returned mail can be one auction or several. (Without a bid on the listing the price of a
--     sale is proven all the same, as only that one fits.) An end without a mail has it when a
--     mail that is elsewhere could be its own.
--     Counts and sums hold, but for two cases: attachments that can be read in more than one way
--     (they are taken for one auction when they can be); and when only an assumption about the own
--     list keeps a mail and an end apart (TooEarly): both have `either`, and can be one sale.
--     covered = true: a part of a stack that sold, without units or price, while the mails of
--     the stack's other ends hold all its units: parts that share one mail give a sold end each,
--     and only one of them has the mail. It is no sale of its own to count, nor one not read yet.
--     records: those it was put together from.
--
-- A record without an item id is that of its name when all records know exactly one item of
-- that name; an `ended` one also that of its auction id.
local ADDON_NAME, LazyProf = ...

local L = {}
LazyProf.HistoryLedger = L

L.SECONDS = { 2 * 3600, 8 * 3600, 24 * 3600 }   -- how long an auction is up, by its duration

local SAME_MOMENT = 5     -- seconds between two words of the game about one end
local TOLERANCE = 900     -- seconds the times of an `owned` list and of a post may differ
local POST_TAKES = 60     -- seconds a post may take until the list has it, and one more a unit
local STEPS = 20000       -- how far the ways to read the returned mails are followed, without opts.steps
local ROW_MOST = 200      -- more units than this are no row of single auctions

local MAILS = { sold = true, expired = true, cancelled = true }
local NOTICES = { [1] = "cancelled", [4] = "sold", [5] = "expired" }
local VIAS = { cancel = "cancelled", expire = "expired" }
-- What of a mail an end takes over as it is.
local OF_MAIL = { "price", "cut", "deposit", "received", "cost", "costAbout", "from", "buyers", "daysLeft" }

---------------------------------------------------------------------------
-- Reading values a save can hold in any state
---------------------------------------------------------------------------
-- A number from 0 up; not NaN, not infinite.
local function Num(value)
    if type(value) == "number" and value >= 0 and value < math.huge then return value end
end
-- A whole number from 1 up: units, an item, an auction.
local function Whole(value)
    if Num(value) and value >= 1 and value == math.floor(value) then return value end
end
-- A price: above 0.
local function Price(value)
    if Num(value) and value > 0 then return value end
end
local function Str(value)
    if type(value) == "string" and value ~= "" then return value end
end
local function Tab(value)
    return type(value) == "table" and value or {}
end
local function Char(record)
    return Str(record.char) or ""
end

-- Sorts by the first key, equal ones by the next. A key is a function giving a number; nil is
-- last. What is equal in all of them stays in its order.
local function SortBy(list, ...)
    local keys, values = { ... }, {}
    for i, entry in ipairs(list) do
        local value = { [0] = i }
        for k, key in ipairs(keys) do value[k] = key(entry) or math.huge end
        values[entry] = value
    end
    table.sort(list, function(a, b)
        a, b = values[a], values[b]
        for k = 1, #keys do
            if a[k] ~= b[k] then return a[k] < b[k] end
        end
        return a[0] < b[0]
    end)
end
-- A key of records: a field with a number.
local function Field(name)
    return function(record) return Num(record[name]) end
end
-- A key of mails, ends and groups: how the auction ended.
local HOW = { cancelled = 1, expired = 2, sold = 3 }
local function How(of) return HOW[of.how or of.kind] end

-- How the auction of an `ended` record ended; nil for a word that is not known.
local function HowEnded(record)
    if record.via == "notice" then return NOTICES[record.notice] end
    return VIAS[record.via]
end
-- Which of the game's words it was: each tells of one auction once.
local function Word(record)
    return record.via .. tostring(record.notice)
end

---------------------------------------------------------------------------
-- Opening: the records by item and character
---------------------------------------------------------------------------
-- The ids of a `list` record, each once, in their order; and whether it kept all it got.
local function Ids(record)
    local ids, has = {}, {}
    local function Add(id)
        id = Whole(id)
        if id and not has[id] then
            has[id] = true
            ids[#ids + 1] = id
        end
    end
    Add(record.auction)
    for _, id in ipairs(Tab(record.auctions)) do Add(id) end
    return ids, type(record.auctions) == "table"
end

local function Member(map, key, make)
    local value = map[key]
    if value == nil then
        value = make and make() or {}
        map[key] = value
    end
    return value
end

-- What is known of one character: auctions = { [id] = item } where a record says it,
-- listed = { [id] = true } of `list` records, shown = { [id] = what the own lists say of it }.
local function NewChar()
    return { auctions = {}, listed = {}, shown = {}, unlisted = {} }
end

-- One `owned` record: what it says of each auction.
local function ReadOwned(char, record)
    local time = Num(record.time)
    local shown = char.shown
    local function Show(id, status, left)
        id = Whole(id)
        if not (id and time) then return end
        local seen = Member(shown, id)
        seen.first = math.min(seen.first or time, time)
        if time >= (seen.last or 0) then
            seen.last, seen.status, seen.left = time, status, Num(left)
        end
        if status == "sold" then
            seen.sold, seen.soldLast = seen.sold or record, math.max(seen.soldLast or time, time)
        end
    end
    for _, row in ipairs(Tab(record.other)) do
        row = Tab(row)
        Show(row.auction, row.status, row.left)
    end
    for id, left in pairs(Tab(record.up)) do Show(id, "active", left) end
    for id, left in pairs(Tab(record.sold)) do Show(id, "sold", left) end
    if not time then return end
    char.newest = math.max(char.newest or time, time)
    -- Only a list whose question is known, with every row read, proves that one is not in it.
    local asked = Num(record.asked)
    if asked and record.unread == nil and type(record.up) == "table" and type(record.sold) == "table"
        and type(record.other) == "table" and time >= (char.cleanAt or 0) then
        char.cleanAt, char.cleanAsked = time, asked
    end
end

-- An `ended` record that names no item is often the second word about an end another record
-- names: it is that one's when the same character's, with the same outcome, is at most
-- SAME_MOMENT away and has no such word yet. Gives the records nothing is known of.
local function Nameless(nameless, named)
    if #nameless == 0 then return 0 end
    local at, heard, left = {}, {}, 0
    local function Key(record, time) return Char(record) .. "\n" .. HowEnded(record) .. "\n" .. time end
    for _, record in ipairs(named) do
        local time = Num(record.time)
        if time then table.insert(Member(at, Key(record, math.floor(time))), record) end
    end
    for _, record in ipairs(nameless) do
        local time, found = Num(record.time), nil
        for off = 0, time and SAME_MOMENT or -1 do
            for _, moment in ipairs({ math.floor(time) - off, math.floor(time) + off }) do
                for _, other in ipairs(at[Key(record, moment)] or {}) do
                    if not found and Word(other) ~= Word(record) and not (heard[other] or {})[Word(record)] then
                        found = other
                    end
                end
            end
        end
        if found then Member(heard, found)[Word(record)] = true else left = left + 1 end
    end
    return left
end

function L.Open(records, opts)
    opts = opts or {}
    local run = { opts = opts, next = 1, order = {}, groups = {}, chars = {}, judged = {},
                  records = #records, unplaced = { noHouse = 0, noItem = 0, noDate = 0, noUnits = 0 } }
    -- By name, among all records of every house.
    local byName, oldest, newest = {}, nil, nil
    for _, record in ipairs(records) do
        if type(record) == "table" then
            local name, item, time = Str(record.name), Whole(record.item), Num(record.time)
            if name and item then
                if byName[name] == nil then byName[name] = item elseif byName[name] ~= item then byName[name] = false end
            end
            if time then
                oldest, newest = math.min(oldest or time, time), math.max(newest or time, time)
            end
        end
    end
    run.oldest, run.now = Num(opts.oldest) or oldest, Num(opts.now) or newest or 0

    local unplaced = run.unplaced
    local function Group(item, record)
        local group = run.groups[item]
        if not group then
            group = { id = item, crafts = {}, chars = {}, order = {} }
            run.groups[item] = group
            run.order[#run.order + 1] = item
        end
        local time = Num(record.time)
        if time then group.since = math.min(group.since or time, time) end
        group.name = Str(record.name) or group.name
        return group
    end
    -- What a group has of a character.
    local function Part(group, record)
        local key = Char(record)
        local part = group.chars[key]
        if not part then
            part = { key = key, char = Str(record.char), lists = {}, shown = {}, ended = {}, mails = {} }
            group.chars[key] = part
            group.order[#group.order + 1] = part
        end
        return part
    end

    local endings = {}
    for _, record in ipairs(records) do
        local kind = type(record) == "table" and Str(record.kind)
        if kind and not Str(record.house) then
            unplaced.noHouse = unplaced.noHouse + 1
        elseif kind and record.house == opts.house then
            local char = Member(run.chars, Char(record), NewChar)
            local item = Whole(record.item) or Str(record.name) and byName[record.name] or nil
            local dated = Num(record.time)
            if kind == "craft" then
                -- (An enchant makes no item: nothing is missing.)
                if item then table.insert(Group(item, record).crafts, record) end
                if item and not dated then unplaced.noDate = unplaced.noDate + 1 end
            elseif kind == "list" or MAILS[kind] then
                if not item then
                    unplaced.noItem = unplaced.noItem + 1
                    dated = true
                elseif kind == "list" then
                    table.insert(Part(Group(item, record), record).lists, record)
                    for _, id in ipairs((Ids(record))) do char.auctions[id], char.listed[id] = item, true end
                else
                    dated = dated and Num(record.daysLeft)
                    table.insert(Part(Group(item, record), record).mails, record)
                end
                if not dated then unplaced.noDate = unplaced.noDate + 1 end
            elseif kind == "ended" and HowEnded(record) then
                endings[#endings + 1] = record
                local id = Whole(record.auction)
                if id and item then char.auctions[id] = char.auctions[id] or item end
            elseif kind == "owned" then
                ReadOwned(char, record)
                for _, row in ipairs(Tab(record.other)) do
                    local id, of = Whole(Tab(row).auction), Whole(Tab(row).item)
                    if id and of and dated then
                        char.auctions[id] = char.auctions[id] or of
                        -- (Whether a `list` record names it is known only after the last record.)
                        table.insert(Member(char, "rows"), { id = id, item = of, row = row, record = record })
                    end
                end
            elseif kind == "unlisted" then
                char.unlisted[#char.unlisted + 1] = record
            elseif kind == "buy" and not item then
                unplaced.noItem = unplaced.noItem + 1
            end
        end
    end

    -- Auctions only the own lists tell of, each once.
    for _, char in pairs(run.chars) do
        local has = {}
        for _, shown in ipairs(char.rows or {}) do
            if not char.listed[shown.id] and not has[shown.id] then
                has[shown.id] = true
                shown.time = Num(shown.record.time)
                local group = Group(shown.item, { time = shown.time })
                table.insert(Part(group, shown.record).shown, shown)
            end
        end
    end

    local nameless, named = {}, {}
    for _, record in ipairs(endings) do
        local id = Whole(record.auction)
        local item = id and run.chars[Char(record)].auctions[id]
            or Whole(record.item) or Str(record.name) and byName[record.name] or nil
        if item then
            named[#named + 1] = record
            table.insert(Part(Group(item, { time = record.time }), record).ended, record)
            if not Num(record.time) then unplaced.noDate = unplaced.noDate + 1 end
        else
            nameless[#nameless + 1] = record
        end
    end
    unplaced.noItem = unplaced.noItem + Nameless(nameless, named)
    return run
end

---------------------------------------------------------------------------
-- Listings
---------------------------------------------------------------------------
-- Whether an auction only an own list tells of can be one of the row of a `list` record.
local function OfRow(shown, record)
    local row, at, time = shown.row, Num(record.time), shown.time
    if Whole(row.units) ~= 1 or Price(row.buyout) ~= Price(record.price) then return false end
    if not Price(record.price) and Price(row.bid) ~= Price(record.bid) then return false end
    if not at then return true end
    local over = at + (L.SECONDS[record.duration] or L.SECONDS[3]) + TOLERANCE
    if time < at or time > over then return false end
    return not (row.status == "active" and Num(row.left) and time + row.left > over)
end

-- "stack" | "single" | nil: whether the item stacks, as far as the group tells.
local function Stacks(group)
    local single = false
    for _, part in ipairs(group.order) do
        for _, mail in ipairs(part.mails) do
            if (Whole(mail.units) or 1) > 1 then return "stack" end
        end
        for _, shown in ipairs(part.shown) do
            if (Whole(shown.row.units) or 1) > 1 then return "stack" end
        end
        for _, record in ipairs(part.lists) do
            local units = Whole(record.posted) or Whole(record.units) or 1
            if type(record.several) == "boolean" then
                if units > 1 and not record.several then return "stack" end
                single = single or record.several
            elseif #Ids(record) > 1 then
                single = true
            elseif not single and (Whole(record.units) or 1) > 1 then
                for _, shown in ipairs(part.shown) do single = single or OfRow(shown, record) end
            end
        end
    end
    return single and "single" or nil
end

-- What a `list` record is of: { n = how many listings are sure, units = of each | nil, ids,
-- shares = how many auctions its deposit was paid for | nil when not known, room = how many
-- more there can be, unsure = true when it is not known how many were created }.
local function Shape(record, stacks)
    local ids, keptAll = Ids(record)
    local units, posted = Whole(record.units), Whole(record.posted)
    local row = record.several
    if type(row) ~= "boolean" then
        row = #ids > 1 or units ~= nil and units > 1 and units <= ROW_MOST
            and (stacks == "single" or stacks == nil and not keptAll)
        if not row then
            return { n = 1, units = units or stacks == "single" and 1 or nil, ids = ids, room = 0,
                     shares = (units or posted) and 1 or nil, unsure = not units }
        end
    elseif not row then
        -- (One auction is created whole.)
        return { n = 1, units = units or posted, ids = ids, room = 0, shares = 1 }
    end
    if units and units > ROW_MOST then units = nil end
    -- (Without any id one is sure: the record was made when it was created.)
    local n = math.max(1, #ids, units or 0)
    return { n = n, units = 1, ids = ids, room = not units and posted and math.max(posted - n, 0) or 0,
             shares = (posted or units) and math.max(posted or 0, n) or nil, unsure = not units and n ~= posted }
end

-- The listing of the i-th auction of a record.
local function FromRecord(record, shape, i, char)
    local deposit = shape.shares and Num(record.deposit)
    if deposit and shape.shares > 1 then
        local rest = math.floor(deposit) % shape.shares
        deposit = math.floor(deposit / shape.shares) + (i <= rest and 1 or 0)
    end
    return { char = char, at = Num(record.time), units = shape.units, price = Price(record.price), bid = Price(record.bid),
             deposit = deposit or nil, duration = L.SECONDS[record.duration] and record.duration or nil,
             auction = shape.ids[i], cost = type(record.cost) == "table" and record.cost or nil,
             market = Price(record.listing), marketDays = Num(record.listingDays), record = record }
end

-- All listings of a character's part; byId: the one with each auction id; and of how many
-- records it stays unknown how many auctions they are; and of an `either` one the lowest bid of
-- the rows its id can be of.
local function Listings(part, stacks)
    local all, byId, open, shapes, unsure, lowest = {}, {}, {}, {}, 0, {}
    for _, record in ipairs(part.lists) do
        local shape = Shape(record, stacks)
        shapes[record] = shape
        if shape.room > 0 then open[record] = {} end
        for i = 1, shape.n do
            local listing = FromRecord(record, shape, i, part.char)
            local id = listing.auction
            if id and byId[id] then
                -- (Two records with one id: the auction is there already.)
                listing.auction = nil
            else
                all[#all + 1] = listing
                if id then
                    byId[id] = listing
                elseif listing.units == 1 then
                    local free = Member(open, record)
                    free[#free + 1] = listing
                end
            end
        end
    end
    for _, shown in ipairs(part.shown) do
        local rows, found, bid = 0, nil, nil
        for _, record in ipairs(part.lists) do
            if open[record] and OfRow(shown, record) then
                rows = rows + 1
                bid = math.min(bid or math.huge, Price(record.bid) or math.huge)
                -- The newest that has room.
                if open[record][1] or shapes[record].room > 0 then found = record end
            end
        end
        local listing
        if found then
            local shape = shapes[found]
            listing = table.remove(open[found], 1)
            if not listing then
                -- One more of its row than was known.
                shape.n, shape.room = shape.n + 1, shape.room - 1
                shape.unsure = shape.room > 0
                listing = FromRecord(found, shape, shape.n, part.char)
                all[#all + 1] = listing
            end
            listing.either = rows > 1 or nil
            lowest[listing] = bid < math.huge and bid or nil
        else
            local units = Whole(shown.row.units)
            listing = { char = part.char, units = units, price = units == 1 and Price(shown.row.buyout) or nil,
                        bid = units == 1 and Price(shown.row.bid) or nil }
            all[#all + 1] = listing
        end
        listing.auction = shown.id
        byId[shown.id] = listing
    end
    for _, record in ipairs(part.lists) do
        if shapes[record].unsure then unsure = unsure + 1 end
    end
    return all, byId, unsure, lowest
end

---------------------------------------------------------------------------
-- Ends
---------------------------------------------------------------------------
-- Beside the ends, while they are put together: words = { [end] = { [word] = true } }, the
-- game's words heard of it; seenSold = { [end] = when an own list first showed it
-- sold }; soldLast = { [end] = when one last did }; like = { [end] = { units, price, bid } }, what
-- the rows have in common that its id can be of, for one that is not tied for that: bid = the
-- lowest of theirs.
local function NewEnd(part, how, fields)
    local e = { how = how, char = part.char, records = {} }
    for key, value in pairs(fields or {}) do e[key] = value end
    return e
end

local function Tie(e, listing)
    if not listing or listing.either then return end
    e.listing, e.sure = listing, "id"
    listing.ends = listing.ends or {}
    listing.ends[#listing.ends + 1] = e
    if listing.units == 1 then e.units = 1 end
end

-- Adds an `ended` record to an end.
local function Hear(e, words, record)
    e.records[#e.records + 1] = record
    Member(words, e)[Word(record)] = true
    e.fee = e.fee or record.via == "cancel" and Num(record.fee) or nil
end

local function First(records)
    local first
    for _, record in ipairs(records) do
        local time = Num(record.time)
        if time then first = math.min(first or time, time) end
    end
    return first
end

-- The ends with an auction id. closes = { [listing] = the end after which nothing is left }.
local function EndsById(part, char, stacks, byId, lowest, ends, words, seenSold, soldLast, closes, like)
    local order, heard = {}, {}
    local function Of(id)
        if not heard[id] then
            heard[id] = { sold = {}, back = {} }
            order[#order + 1] = id
        end
        return heard[id]
    end
    for _, record in ipairs(part.ended) do
        local id = Whole(record.auction)
        if id then
            local of = Of(id)
            table.insert(HowEnded(record) == "sold" and of.sold or of.back, record)
        end
    end
    local shownSold = {}
    for id in pairs(byId) do
        if char.shown[id] and char.shown[id].sold then shownSold[#shownSold + 1] = id end
    end
    table.sort(shownSold)
    for _, id in ipairs(shownSold) do Of(id).list = char.shown[id].sold end

    for _, id in ipairs(order) do
        local of, listing = heard[id], byId[id]
        if listing and listing.either then listing.gone = true end
        local parts
        if listing then parts = listing.units ~= 1 else parts = stacks == "stack" end
        local function Add(how, records)
            local e = NewEnd(part, how, { auction = id, at = First(records) })
            for _, record in ipairs(records) do Hear(e, words, record) end
            Tie(e, listing)
            if listing and not e.listing then
                like[e] = { units = listing.units, price = listing.price, bid = lowest[listing] }
            end
            ends[#ends + 1] = e
            return e
        end
        local last
        if parts then
            for _, record in ipairs(of.sold) do last = Add("sold", { record }) end
        elseif #of.sold > 0 then
            last = Add("sold", of.sold)
        end
        if of.list then
            last = last or Add("sold", {})
            last.records[#last.records + 1] = of.list
            seenSold[last], soldLast[last] = Num(of.list.time), char.shown[id].soldLast
        end
        -- (What sold did not come back: only the rest of a stack can.)
        if #of.back > 0 and (parts or not last) then
            local how = "expired"
            for _, record in ipairs(of.back) do
                if HowEnded(record) == "cancelled" then how = "cancelled" end
            end
            last = Add(how, of.back)
            if last.listing then closes[listing] = last end
        elseif last and last.listing and (not parts or of.list) then
            closes[listing] = last
        end
    end
end

-- The `ended` records without an id: another word about an end that is there, or one more.
local function EndsWithoutId(part, ends, words, seenSold)
    for _, record in ipairs(part.ended) do
        if not Whole(record.auction) then
            local how, time, word = HowEnded(record), Num(record.time), Word(record)
            local found, away
            for _, e in ipairs(ends) do
                if e.how == how and time and not (words[e] or {})[word] then
                    local listing, off = e.listing, nil
                    if e.at then
                        off = math.abs(e.at - time)
                        if off > SAME_MOMENT then off = nil end
                    elseif seenSold[e] and time <= seenSold[e] and not (listing and listing.at and time < listing.at) then
                        off = SAME_MOMENT + 1
                    end
                    if off and (not away or off < away) then found, away = e, off end
                end
            end
            if found then
                -- (Its moment is not taken over: that of another sale would fit as well.)
                Hear(found, words, record)
            else
                local e = NewEnd(part, how, { at = time })
                Hear(e, words, record)
                ends[#ends + 1] = e
            end
        end
    end
end

-- The mail records of a part, those together that are the attachments of one mail or of mails
-- that cannot be told apart.
local function Bundles(part, stacks)
    local bundles, byKey = {}, {}
    for _, record in ipairs(part.mails) do
        local time, days = Num(record.time), Num(record.daysLeft)
        local key = record.kind ~= "sold" and stacks ~= "single" and time and days
            and record.kind .. "\n" .. time .. "\n" .. days
        local same = key and byKey[key]
        if same then
            same[#same + 1] = record
        else
            same = { record }
            bundles[#bundles + 1] = same
            if key then byKey[key] = same end
        end
    end
    return bundles
end

-- Whether nothing recorded speaks against a mail being of this listing.
local function FitsListing(mail, listing)
    if listing.at and mail.time and mail.time < listing.at then return false end
    local units = mail.units
    if units and listing.units and units > listing.units then return false end
    local paid = mail.how == "sold" and Price(mail.records[1].price)
    units = units or listing.units == 1 and 1 or nil
    if not (paid and units and (listing.price or listing.bid)) then return true end
    if listing.price and paid == listing.price * units then return true end
    return listing.bid ~= nil and paid >= listing.bid * units and not (listing.price and paid > listing.price * units)
end

-- Puts a mail = { time, units, records = one for each attachment } on an end.
local function Take(e, mail)
    local record = mail.records[1]
    for _, key in ipairs(OF_MAIL) do e[key] = record[key] end
    e.taken, e.units = mail.time, mail.units or e.units
    for _, one in ipairs(mail.records) do e.records[#e.records + 1] = one end
end

-- Sales: gives as many mails as can be an end of their own; the others are ends themselves.
local function JoinSales(part, records, all, ends, soldLast, like)
    local known, mails, mailOf, endOf = {}, {}, {}, {}
    for _, e in ipairs(ends) do
        if e.how == "sold" then known[#known + 1] = e end
    end
    SortBy(known, Field("at"), Field("auction"))
    for i, record in ipairs(records) do
        mails[i] = { how = "sold", time = Num(record.time), units = Whole(record.units), records = { record } }
    end

    -- Whether a mail can be that of an end, whatever the own lists showed when.
    local function CanBe(mail, e)
        if e.at and mail.time and mail.time < e.at then return false end
        local listing = e.listing or like[e]
        return not listing or FitsListing(mail, listing)
    end
    -- ASSUMED, until it is seen in game: a sold auction stays in the list only until its money is
    -- there. So a mail taken before a list still showed it sold is not its mail. That decides
    -- which mail joins which end, but what rests on it is not given out as proven (`either`).
    local function TooEarly(mail, e)
        return not e.at and soldLast[e] ~= nil and mail.time ~= nil and mail.time < soldLast[e]
    end
    local function Fits(mail, e)
        return CanBe(mail, e) and not TooEarly(mail, e)
    end
    -- Whether the listing of an end has room for the mail beside its other parts.
    local function Room(mail, e)
        local listing = e.listing
        if not (listing and listing.units and mail.units) or #listing.ends == 1 then return true end
        local taken = mail.units
        for _, other in ipairs(listing.ends) do
            if other ~= e and mailOf[other] then taken = taken + (mailOf[other].units or 0) end
        end
        return taken <= listing.units
    end
    -- Finds an end for the mail: a free one, else one whose mail finds another.
    local function Place(mail, tried)
        for _, e in ipairs(known) do
            if not mailOf[e] and Fits(mail, e) and Room(mail, e) then
                mailOf[e] = mail
                return true
            end
        end
        for _, e in ipairs(known) do
            if mailOf[e] and not tried[e] and Fits(mail, e) then
                tried[e] = true
                local before = mailOf[e]
                if Place(before, tried) then
                    mailOf[e] = nil
                    if Room(mail, e) then
                        mailOf[e] = mail
                        return true
                    end
                end
            end
        end
        return false
    end
    for _, mail in ipairs(mails) do
        if #known > 0 then Place(mail, {}) end
    end
    for e, mail in pairs(mailOf) do endOf[mail] = e end

    -- Whether the mail of an end is not the only one it can have, or not only its own.
    local function Either(mail, e)
        for _, other in ipairs(known) do
            if other ~= e and CanBe(mail, other) then return true end
        end
        if not e then return nil end
        for _, other in ipairs(mails) do
            if other ~= mail and CanBe(other, e) then return true end
        end
        for _, listing in ipairs(e.listing and all or {}) do
            if listing ~= e.listing and not listing.ends and FitsListing(mail, listing) then return true end
        end
    end
    -- (An end without a mail, or one only the assumption kept a mail from, is open too when that
    -- could be its own.)
    for _, e in ipairs(known) do
        for _, mail in ipairs((not mailOf[e] or soldLast[e] and not e.at) and mails or {}) do
            if (not mailOf[e] or TooEarly(mail, e)) and CanBe(mail, e) then
                e.either = true
                break
            end
        end
    end
    for _, mail in ipairs(mails) do
        local e, either = endOf[mail], Either(mail, endOf[mail])
        if not e then
            e = NewEnd(part, "sold")
            ends[#ends + 1] = e
        end
        e.either = e.either or either
        Take(e, mail)
    end
end

-- Calls fn(groups) for every way to part the pieces, all together first; groups = lists of
-- pieces. Ways that differ only by which of two equal pieces is where are one. Ends when fn
-- gives true. pieces: sorted, equal ones side by side; size(piece) = its units.
local function EachWay(pieces, size, fn)
    local groups, place = {}, {}
    local function Next(i)
        if i > #pieces then return fn(groups) end
        local from = i > 1 and size(pieces[i]) == size(pieces[i - 1]) and place[i - 1] or 1
        for g = from, #groups + 1 do
            local fresh = not groups[g]
            if fresh then groups[g] = {} end
            table.insert(groups[g], pieces[i])
            place[i] = g
            if Next(i + 1) then return true end
            table.remove(groups[g])
            if fresh then groups[g] = nil end
        end
    end
    return Next(1)
end

-- Returned mails: which attachments are one auction, and which end each auction is. Decided for
-- all mails of the part together, as every auction came back only once:
--   slot = { e | listing, how, cap, from, upTo }: an end that says something came back, or a
--       listing nothing is known to have ended; cap = the most units that can come back of it.
--   group = { how, time, need, units, records, bundle }: attachments read as one auction.
--   A group fits a slot of its outcome with room for it that was put up, and ended, before it
--   was taken; a slot holds one group. A group without a slot is of an auction no record tells of.
-- The reading taken is the one that leaves the fewest attachments without a slot; of those the
-- one with the fewest auctions (so the attachments of one mail are one whenever they can be);
-- of those the one that gives the most known ends their mail. Another reading as good in the
-- first of these makes `either`.
-- Limit: whether a mail can be read in another way is asked with the others read as they are.
local function JoinReturns(part, char, bundles, all, ends, closes, like, stacks, limit)
    local slots, groups = {}, {}
    local steps, isEnd = 0, {}

    ---- what there is
    for _, e in ipairs(ends) do
        if e.how ~= "sold" then
            local listing = e.listing or like[e] or {}
            local cap = listing.units or math.huge
            for _, other in ipairs(listing.ends or {}) do
                if other.how == "sold" and other.taken and not other.either then cap = cap - (other.units or 0) end
            end
            local from = math.max(e.at or 0, listing.at or 0)
            slots[#slots + 1] = { e = e, how = e.how, cap = cap, from = from, id = e.auction }
        end
    end
    SortBy(slots, Field("cap"), Field("from"), Field("id"))
    for _, slot in ipairs(slots) do isEnd[slot] = true end
    -- (Of an item that does not stack every mail is one auction: which listing does not matter.)
    if stacks ~= "single" then
        local open = {}
        for _, listing in ipairs(all) do
            local back, cap = closes[listing] ~= nil or listing.either and listing.gone, listing.units or math.huge
            for _, e in ipairs(listing.ends or {}) do
                back = back or e.how ~= "sold"
                if e.taken and not e.either then cap = cap - (e.units or 0) end
            end
            if not back and cap > 0 then
                local shown = listing.auction and char.shown[listing.auction]
                open[#open + 1] = { listing = listing, cap = cap, from = listing.at or 0, id = listing.auction,
                                    upTo = shown and shown.status == "active" and shown.last or nil }
            end
        end
        SortBy(open, Field("cap"), Field("from"), Field("id"))
        for _, slot in ipairs(open) do slots[#slots + 1] = slot end
    end

    local function Size(record) return Whole(record.units) or 1 end
    local function Group(records, bundle)
        local group = { how = records[1].kind, time = Num(records[1].time), need = 0, units = 0, records = {}, bundle = bundle }
        for i, record in ipairs(records) do
            group.need, group.records[i] = group.need + Size(record), record
            group.units = group.units and Whole(record.units) and group.units + record.units or nil
        end
        return group
    end
    local function Fits(group, slot)
        steps = steps + 1
        return group.need <= slot.cap and (not slot.how or slot.how == group.how)
            and (not group.time or group.time >= slot.from and not (slot.upTo and slot.upTo >= group.time))
    end

    ---- which group is in which slot: state = { slotOf = { [group] = slot }, groupOf = { [slot] = group } }
    local function Put(state, group, slot)
        state.slotOf[group], state.groupOf[slot] = slot, group
    end
    -- Finds a slot for a group; the others may move, but none loses its own.
    local function Place(state, group, tried)
        for _, slot in ipairs(slots) do
            if not state.groupOf[slot] and Fits(group, slot) then
                Put(state, group, slot)
                return true
            end
        end
        for _, slot in ipairs(slots) do
            if state.groupOf[slot] and not tried[slot] and Fits(group, slot) then
                tried[slot] = true
                if Place(state, state.groupOf[slot], tried) then
                    Put(state, group, slot)
                    return true
                end
            end
        end
        return false
    end
    -- Gives a known end a group that is in a listing now, over other ends if need be.
    local function Cover(state, slot, tried)
        for _, group in ipairs(groups) do
            local now = state.slotOf[group]
            if now and not tried[group] and Fits(group, slot) then
                tried[group] = true
                if not isEnd[now] or Cover(state, now, tried) then
                    if not isEnd[now] then state.groupOf[now] = nil end
                    Put(state, group, slot)
                    return true
                end
            end
        end
        return false
    end
    -- How many attachments have no slot.
    local function Without(state, list)
        local n = 0
        for _, group in ipairs(list) do
            if not state.slotOf[group] then n = n + #group.records end
        end
        return n
    end
    local function SortGroups(list)
        SortBy(list, function(group) return -#group.records end, function(group) return -group.need end, Field("time"),
            How, function(group) return Num(group.records[1].daysLeft) end)
    end

    ---- every mail one auction
    local several = false
    for _, records in ipairs(bundles) do
        SortBy(records, function(record) return -Size(record) end)
        local bundle = { records = records }
        bundle.groups = { Group(records, bundle) }
        groups[#groups + 1] = bundle.groups[1]
        several = several or #records > 1
    end
    SortGroups(groups)
    local state = { slotOf = {}, groupOf = {} }
    if #slots > 0 then
        for _, group in ipairs(groups) do Place(state, group, {}) end
    end

    -- The state with the groups of some bundles taken out and others put in: ways = { [bundle] =
    -- its new groups }. Gives it, all groups, and how many attachments have no slot.
    local function Read(ways)
        local new, list, fresh = { slotOf = {}, groupOf = {} }, {}, {}
        for _, group in ipairs(groups) do
            if not ways[group.bundle] then
                list[#list + 1] = group
                if state.slotOf[group] then Put(new, group, state.slotOf[group]) else fresh[#fresh + 1] = group end
            end
        end
        for _, way in pairs(ways) do
            for _, group in ipairs(way) do list[#list + 1], fresh[#fresh + 1] = group, group end
        end
        SortGroups(fresh)
        for _, group in ipairs(fresh) do Place(new, group, {}) end
        return new, list, Without(new, list)
    end
    local function Groups(bundle, way)
        local list = {}
        for i, records in ipairs(way) do list[i] = Group(records, bundle) end
        return list
    end
    local function HasFree()
        for _, slot in ipairs(slots) do
            if not state.groupOf[slot] then return true end
        end
        return false
    end

    ---- mails that must be several: only when some have no slot and a slot is left
    steps = 0
    local without = Without(state, groups)
    if several and without > 0 and HasFree() then
        -- Those without one, and those in a slot they could have.
        local near, seen, queue = {}, {}, {}
        local function Near(group)
            if seen[group] then return end
            seen[group] = true
            queue[#queue + 1] = group
            if #group.records > 1 then near[#near + 1] = group.bundle end
        end
        for _, group in ipairs(groups) do
            if not state.slotOf[group] then Near(group) end
        end
        local at = 1
        while queue[at] do
            for _, slot in ipairs(slots) do
                if state.groupOf[slot] and Fits(queue[at], slot) then Near(state.groupOf[slot]) end
            end
            at = at + 1
        end
        steps = 0
        local best, ways = nil, {}
        local function Try(i)
            if steps > limit then return true end
            if i > #near then
                steps = steps + 1
                local new, list, n = Read(ways)
                if n < (best and best.without or without) or best and n == best.without and #list < #best.groups then
                    best = { state = new, groups = list, without = n, ways = {} }
                    for bundle, way in pairs(ways) do best.ways[bundle] = way end
                end
                return steps > limit
            end
            local bundle = near[i]
            local over = EachWay(bundle.records, Size, function(way)
                ways[bundle] = Groups(bundle, way)
                return Try(i + 1)
            end)
            ways[bundle] = nil
            return over
        end
        if #near > 0 and Try(1) then
            -- Too many ways: each stays one auction.
            for _, bundle in ipairs(near) do bundle.either, bundle.undecided = true, true end
        elseif best then
            state, groups, without = best.state, best.groups, best.without
            for bundle, way in pairs(best.ways) do bundle.groups = way end
            SortGroups(groups)
        end
    end

    ---- mails that can be read in another way as well
    if several and HasFree() then
        steps = 0
        local asked = {}
        for _, group in ipairs(groups) do
            local bundle = group.bundle
            if #bundle.records > 1 and not asked[bundle] and not bundle.either then
                asked[bundle] = true
                local function Key(way)
                    local sizes = {}
                    for i, records in ipairs(way) do
                        local inside = {}
                        for k, record in ipairs(records) do inside[k] = Size(record) end
                        table.sort(inside)
                        sizes[i] = table.concat(inside, "+")
                    end
                    table.sort(sizes)
                    return table.concat(sizes, " ")
                end
                local now = {}
                for i, own in ipairs(bundle.groups) do now[i] = own.records end
                now = Key(now)
                bundle.either = EachWay(bundle.records, Size, function(way)
                    if steps > limit then return true end
                    steps = steps + 1
                    if Key(way) == now then return false end
                    local _, _, n = Read({ [bundle] = Groups(bundle, way) })
                    return n <= without
                end)
            end
        end
    end

    ---- as many known ends as can be get a mail
    local inListing = false
    for _, slot in pairs(state.slotOf) do inListing = inListing or not isEnd[slot] end
    for _, slot in ipairs(inListing and slots or {}) do
        if isEnd[slot] and not state.groupOf[slot] then Cover(state, slot, {}) end
    end

    ---- groups that could change places, so that a known end would have another mail
    local open = {}
    if #groups * #slots > limit then
        -- Too many to follow: whatever could be so when each is looked at alone.
        for _, group in ipairs(groups) do
            for _, slot in ipairs(slots) do
                if not isEnd[slot] then break end
                if slot ~= state.slotOf[group] and Fits(group, slot) then
                    open[group] = true
                    break
                end
            end
        end
        for _, slot in ipairs(slots) do
            local own = isEnd[slot] and state.groupOf[slot]
            for _, group in ipairs(own and not open[own] and groups or {}) do
                if group ~= own and Fits(group, slot) then
                    open[own] = true
                    break
                end
            end
        end
    else
        -- to[a][b]: what is in a (a slot, or a group without one) could be in slot b.
        local nodes, to, into = {}, {}, {}
        for _, slot in ipairs(slots) do nodes[#nodes + 1], to[slot], into[slot] = slot, {}, {} end
        for _, group in ipairs(groups) do
            local node = state.slotOf[group] or group
            if node == group then nodes[#nodes + 1], to[node], into[node] = node, {}, {} end
            for _, slot in ipairs(slots) do
                if slot ~= node and Fits(group, slot) then
                    table.insert(to[node], slot)
                    table.insert(into[slot], node)
                end
            end
        end
        -- All nodes that `starts` picks, and what is reached from them over `links`.
        local function Reach(starts, links)
            local has, queue, at = {}, {}, 1
            for _, node in ipairs(nodes) do
                if starts(node) then has[node], queue[#queue + 1] = true, node end
            end
            while queue[at] do
                for _, other in ipairs(links[queue[at]]) do
                    if not has[other] then has[other], queue[#queue + 1] = true, other end
                end
                at = at + 1
            end
            return has
        end
        local function Free(node) return node.cap ~= nil and not state.groupOf[node] end
        local toFreeEnd = Reach(function(node) return Free(node) and isEnd[node] end, into)
        local toFreeListing = Reach(function(node) return Free(node) and not isEnd[node] end, into)
        local fromListing = Reach(function(node) return state.groupOf[node] and not isEnd[node] end, to)
        local fromNone = Reach(function(node) return node.cap == nil end, to)
        local toEnd = Reach(function(node) return isEnd[node] and state.groupOf[node] end, into)
        local overEnd = Reach(function(node) return isEnd[node] and state.groupOf[node] and toFreeListing[node] end, into)
        -- Rings of slots whose groups can all move on by one.
        local ring, ringHasEnd = {}, {}
        do
            local order, done = {}, {}
            for _, first in ipairs(nodes) do
                local stack = not done[first] and { { first, 1 } } or {}
                done[first] = true
                while #stack > 0 do
                    local top = stack[#stack]
                    local other = to[top[1]][top[2]]
                    top[2] = top[2] + 1
                    if not other then
                        order[#order + 1] = top[1]
                        stack[#stack] = nil
                    elseif not done[other] then
                        done[other] = true
                        stack[#stack + 1] = { other, 1 }
                    end
                end
            end
            for i = #order, 1, -1 do
                if not ring[order[i]] then
                    local of, queue, at = { size = 0 }, { order[i] }, 1
                    ring[order[i]] = of
                    while queue[at] do
                        of.size = of.size + 1
                        if isEnd[queue[at]] then ringHasEnd[of] = true end
                        for _, other in ipairs(into[queue[at]]) do
                            if not ring[other] then ring[other], queue[#queue + 1] = of, other end
                        end
                        at = at + 1
                    end
                end
            end
        end
        for _, group in ipairs(groups) do
            local slot = state.slotOf[group]
            if not slot then
                open[group] = toEnd[group]
            elseif isEnd[slot] then
                open[group] = ring[slot].size > 1 or toFreeEnd[slot] or fromNone[slot] or fromListing[slot] and toFreeListing[slot]
            else
                open[group] = ring[slot].size > 1 and ringHasEnd[ring[slot]] or overEnd[slot] or fromNone[slot] and toEnd[slot]
            end
        end
    end

    ---- the ends
    for _, group in ipairs(groups) do
        local slot, bundle = state.slotOf[group], group.bundle
        if not slot and #bundle.records > 1 then bundle.either = true end
    end
    -- (An end without a mail is open too when one that is elsewhere could be its own.)
    for _, slot in ipairs(slots) do
        for _, group in ipairs(isEnd[slot] and not state.groupOf[slot] and groups or {}) do
            local records = group.bundle.either and group.bundle.records
            if Fits(group, slot) or records and Fits(Group({ records[#records] }, group.bundle), slot) then
                slot.e.either = true
                break
            end
        end
    end
    for _, group in ipairs(groups) do
        local slot, bundle = state.slotOf[group], group.bundle
        local parts = { group }
        if not slot and #group.records > 1 and not bundle.undecided then
            -- No stack of that many is known: each attachment by itself.
            for i, record in ipairs(group.records) do parts[i] = Group({ record }, bundle) end
        end
        for _, one in ipairs(parts) do
            local e = slot and slot.e
            if not e then
                e = NewEnd(part, one.how)
                ends[#ends + 1] = e
            end
            Take(e, one)
            e.either = (bundle.either or open[group]) and true or nil
        end
    end
end

---------------------------------------------------------------------------
-- An item
---------------------------------------------------------------------------
-- Whether a listing is up, over, or ended.
local function Judge(listing, char, closing, now)
    if listing.ends and #listing.ends > 1 and listing.units then
        local units = 0
        for _, e in ipairs(listing.ends) do units = units + (e.taken and e.units or 0) end
        for _, e in ipairs(listing.ends) do
            if units >= listing.units and e.how == "sold" and not e.taken then e.covered = true end
        end
    end
    if listing.ends and not closing and listing.units then
        local sold, last = 0, nil
        for _, e in ipairs(listing.ends) do
            sold, last = sold + (e.units or 0), e
        end
        if sold >= listing.units then closing = last end
    end
    local shown = listing.auction and char.shown[listing.auction]
    listing.seen = shown and shown.first or nil
    if closing then
        listing["end"], listing.state = closing, "ended"
        return
    end
    local posted = listing.at and listing.at + POST_TAKES
        + (listing.record and (Whole(listing.record.posted) or Whole(listing.record.units)) or 1) or listing.seen
    if listing.auction and posted and char.cleanAsked and char.cleanAsked > posted
        and not (shown and shown.last >= char.cleanAt) then
        listing.gone = true
    end
    local longest = L.SECONDS[listing.duration] or L.SECONDS[3]
    local up = listing.at and now < listing.at + longest
    if shown and shown.last == char.newest and shown.status ~= "sold" then
        up = up or now < shown.last + (shown.left or longest)
    end
    listing.state = up and not listing.gone and "up" or "over"
end

local function JudgeItem(run, group)
    local item = { id = group.id, name = group.name, since = group.since, crafts = group.crafts, buys = {}, listings = {}, ends = {} }
    local stacks = Stacks(group)
    for _, part in ipairs(group.order) do
        local char = run.chars[part.key]
        -- (Records of one moment can stand in any order.)
        SortBy(part.lists, Field("time"), Field("auction"), Field("price"), Field("units"), Field("bid"), Field("deposit"))
        SortBy(part.shown, Field("time"), Field("id"))
        SortBy(part.ended, Field("time"), Field("auction"), Field("notice"), function(record) return record.via == "cancel" and 1 or nil end)
        SortBy(part.mails, Field("time"), How, Field("price"), Field("units"), Field("daysLeft"), Field("cost"), Field("deposit"))
        local all, byId, unsure, lowest = Listings(part, stacks)
        run.unplaced.noUnits = run.unplaced.noUnits + unsure
        local ends, words, seenSold, soldLast, closes, like = {}, {}, {}, {}, {}, {}
        EndsById(part, char, stacks, byId, lowest, ends, words, seenSold, soldLast, closes, like)
        EndsWithoutId(part, ends, words, seenSold)
        local sales, returns = {}, {}
        for _, records in ipairs(Bundles(part, stacks)) do
            if records[1].kind == "sold" then sales[#sales + 1] = records[1] else returns[#returns + 1] = records end
        end
        JoinSales(part, sales, all, ends, soldLast, like)
        JoinReturns(part, char, returns, all, ends, closes, like, stacks, Num(run.opts.steps) or STEPS)
        for _, listing in ipairs(all) do
            Judge(listing, char, closes[listing], run.now)
            item.listings[#item.listings + 1] = listing
        end
        for _, e in ipairs(ends) do item.ends[#item.ends + 1] = e end
    end
    SortBy(item.listings, function(listing) return listing.at or listing.seen end, Field("auction"))
    SortBy(item.ends, function(e) return e.at or e.taken end, Field("auction"), Field("taken"), How, Field("price"), Field("units"),
        Field("daysLeft"))
    return item
end

function L.Step(run)
    while run.order[run.next] do
        local group = run.groups[run.order[run.next]]
        run.next = run.next + 1
        if #group.crafts > 0 and #group.order > 0 then
            local item = JudgeItem(run, group)
            if #item.listings + #item.ends > 0 then run.judged[#run.judged + 1] = item end
            break
        end
    end
    -- (Done at once when only items are left that are in no list.)
    while run.order[run.next] do
        local group = run.groups[run.order[run.next]]
        if #group.crafts > 0 and #group.order > 0 then return false end
        run.next = run.next + 1
    end
    return true
end

function L.Close(run)
    local ledger = { items = {}, ids = {}, unplaced = run.unplaced, records = run.records, oldest = run.oldest }
    for i, item in ipairs(run.judged) do
        ledger.items[item.id], ledger.ids[i] = item, item.id
    end
    return ledger
end

function L.Build(records, opts)
    local run = L.Open(records, opts)
    while not L.Step(run) do end
    return L.Close(run)
end
