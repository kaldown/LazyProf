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
--     Of the last six only `oldest` is used so far; run.opts keeps them all.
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
-- taken and `daysLeft`) are one auction when a stack of that many or more ended or was put
-- up and is not back yet, unless each of them can be a stack of its own. So counts are auctions, not records.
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
--     end's: its mail (price, cut, deposit, received, cost, from, taken ...) can be that of another
--     auction, or another mail its own. (Without a bid on the listing the price is proven all the
--     same, as only that one fits.) Counts and sums hold, but for one case: when only an
--     assumption about the own list keeps a mail and an end apart (TooEarly), both have `either`,
--     and they can be one sale. So an end that stands alone can have it: a sale by mail without a
--     listing, that can be the money of an auction a list showed sold; or that auction, without a
--     mail, whose money can be here already.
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

-- Sorts by key(entry); equal ones, and those without a key at the end, stay in their order.
local function SortBy(list, key)
    local place, value = {}, {}
    for i, entry in ipairs(list) do place[entry], value[entry] = i, key(entry) or math.huge end
    table.sort(list, function(a, b)
        if value[a] ~= value[b] then return value[a] < value[b] end
        return place[a] < place[b]
    end)
end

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
-- that cannot be told apart, the first taken first.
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
    SortBy(bundles, function(records) return Num(records[1].time) end)
    return bundles
end

-- Whether each attachment is as much as a stack of its own; sizes = { [units] = how many stacks
-- there are of it }, each for one attachment.
local function EachItsOwn(pieces, sizes)
    for _, record in ipairs(pieces) do
        local n = Whole(record.units)
        if not n or (sizes[n] or 0) == 0 then return false end
        sizes[n] = sizes[n] - 1
    end
    return true
end

-- Whether a listing can be what comes back in a mail taken then: not one that is back already.
-- mailOf, back: see JoinMails.
local function CanComeBack(listing, how, time, mailOf, back)
    if back[listing] or listing.at and time and listing.at > time then return false end
    for _, e in ipairs(listing.ends or {}) do
        if e.how ~= "sold" and (mailOf[e] or e.how ~= how) then return false end
    end
    return true
end

-- Whether several attachments are one auction, and its units when all say theirs: what is known
-- by id to have ended so decides, else what was put up.
local function OneAuction(pieces, all, ends, mailOf, back)
    local units, whole, time, how = 0, true, pieces[1].time, pieces[1].kind
    for _, record in ipairs(pieces) do
        units = units + (Whole(record.units) or 1)
        whole = whole and Whole(record.units) ~= nil
    end
    whole = whole and units or nil
    local ended, larger = {}, false
    for _, e in ipairs(ends) do
        local n = e.listing and e.listing.units
        if n and n > 1 and e.how == how and not mailOf[e] and not (e.at and e.at > time) then
            ended[n] = (ended[n] or 0) + 1
            larger = larger or n >= units
        end
    end
    if EachItsOwn(pieces, ended) then
        return false
    elseif larger then
        return true, whole
    end
    local listed, fits = {}, false
    for _, listing in ipairs(all) do
        local n = listing.units
        if n and n > 1 and CanComeBack(listing, how, time, mailOf, back) then
            if n == units then return true, whole end
            listed[n] = (listed[n] or 0) + 1
            fits = fits or n > units
        end
    end
    return fits and not EachItsOwn(pieces, listed), whole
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

-- Gives as many mails as can be an end of their own; the others are ends themselves.
-- mail = { how, time, units, records = one for each attachment }; mailOf = { [end] = its mail };
-- back = { [listing] = true }: as much came back in a mail that is of no known end, so that it
-- does not count for a later one. (It is not tied by that.)
local function JoinMails(part, bundles, all, ends, soldLast, like)
    local known = {}
    for i, e in ipairs(ends) do known[i] = e end
    SortBy(known, function(e) return e.at end)
    local mailOf, back, mails = {}, {}, {}

    -- Whether a mail can be that of an end, whatever the own lists showed when.
    local function CanBe(mail, e)
        if mail.how ~= e.how then return false end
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
    local function Take(e, mail)
        local record = mail.records[1]
        for _, key in ipairs(OF_MAIL) do e[key] = record[key] end
        e.taken, e.units = mail.time, mail.units or e.units
        for _, one in ipairs(mail.records) do e.records[#e.records + 1] = one end
    end

    local function Read(records, units)
        local mail = { how = records[1].kind, time = Num(records[1].time), units = units, records = records }
        mails[#mails + 1] = mail
        if #known > 0 and Place(mail, {}) or mail.how == "sold" or (units or 1) == 1 then return end
        for _, listing in ipairs(all) do
            if listing.units == units and CanComeBack(listing, mail.how, mail.time, mailOf, back) then
                back[listing] = true
                return
            end
        end
    end
    for _, records in ipairs(bundles) do
        local one, units = #records == 1, Whole(records[1].units)
        if not one then one, units = OneAuction(records, all, ends, mailOf, back) end
        if one then
            Read(records, units)
        else
            for _, record in ipairs(records) do Read({ record }, Whole(record.units)) end
        end
    end

    -- A sale whose mail is not the only one it can have, or not only its own.
    local function Either(mail, e)
        for _, other in ipairs(known) do
            if other ~= e and CanBe(mail, other) then return true end
        end
        for _, other in ipairs(mails) do
            if other ~= mail and CanBe(other, e) then return true end
        end
        for _, listing in ipairs(all) do
            if listing ~= e.listing and not listing.ends and FitsListing(mail, listing) then return true end
        end
    end
    local endOf = {}
    for e, mail in pairs(mailOf) do endOf[mail] = e end
    for _, mail in ipairs(mails) do
        local e = endOf[mail]
        if e then
            if e.listing and e.how == "sold" then e.either = Either(mail, e) end
        else
            e = NewEnd(part, mail.how)
            endOf[mail] = e
            ends[#ends + 1] = e
        end
        Take(e, mail)
    end
    -- What only the assumption kept apart can be together.
    for _, e in ipairs(known) do
        if soldLast[e] and not e.at then
            for _, mail in ipairs(mails) do
                if TooEarly(mail, e) and CanBe(mail, e) then
                    local own = endOf[mail]
                    e.either, own.either = true, true
                end
            end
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
        local all, byId, unsure, lowest = Listings(part, stacks)
        run.unplaced.noUnits = run.unplaced.noUnits + unsure
        local ends, words, seenSold, soldLast, closes, like = {}, {}, {}, {}, {}, {}
        EndsById(part, char, stacks, byId, lowest, ends, words, seenSold, soldLast, closes, like)
        EndsWithoutId(part, ends, words, seenSold)
        JoinMails(part, Bundles(part, stacks), all, ends, soldLast, like)
        for _, listing in ipairs(all) do
            Judge(listing, char, closes[listing], run.now)
            item.listings[#item.listings + 1] = listing
        end
        for _, e in ipairs(ends) do item.ends[#item.ends + 1] = e end
    end
    SortBy(item.listings, function(listing) return listing.at or listing.seen end)
    SortBy(item.ends, function(e) return e.at or e.taken end)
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
