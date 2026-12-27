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
--     since, mailLife, moneyDelay and slack are for the ties without a number (LedgerTies.lua).
--     steps: how far mails are moved about and read in other ways until all have their place, a
--     character's sales and each question about the returned mails by themselves (20000 without
--     it). Beside it LOOKS bounds what one item costs. What is not decided inside both has `either`.
--
-- ledger = { items = { [itemId] = item }, ids = { itemId, ... },
--            unplaced = { noHouse, noItem, noDate, noUnits, unlisted },
--            records = how many there are, oldest = opts.oldest or the first moment of any,
--            now = opts.now or the last moment of any, slack = opts.slack or 900,
--            turns = the first moment at which a listing that is `up` is so no more, nil when none
--            is: until then every state holds, from then on the ledger is to be built again }
--     Only items with a `craft` record that were put up at least once: with a listing or an
--     end. ids: in the order the records first name them.
--     unplaced: records without an auction house; without an item, by id or by name; and
--     without a moment, or a mail without `daysLeft`. Those of noHouse and noItem are in no
--     item, those of noDate are.
--     noUnits: `list` records of the items here that do not say how many auctions were
--     created, so that some of them can be missing among the listings.
--     unlisted: `unlisted` records that name no item, neither by its id nor by an auction that
--     another record knows. One lost listing can leave two of them.
-- item = { id, name | nil, since = moment of its first record | nil, crafts = { record, ... },
--          listings = { listing, ... }, ends = { end, ... },   the oldest first
--          buys = { { record, item, units, each, max, time }, ... }: the `buy` records of the materials its
--              crafts name (record.spent.parts), the oldest first; each: paid for one unit,
--          got = { [material] = true }: of these the ones a purchase or a craft is recorded of; all
--              when a record of one can be missing (opts.oldest, or records that could not be placed),
--          unlisted = true: an `unlisted` record of any character names it, whose auction is in no listing,
--          apart = true: one that came back has `apart`,
--          lost, backPrices, holes, open, capped, lostApart: LedgerTies.lua }
--
-- A LISTING is one auction. A `list` record of n units of an item that does not stack is n
-- listings with one price and moment; a post of a stack is one listing of n units that can
-- sell in parts. An auction an `owned` list shows and no `list` record names is a listing of
-- its own with what that list gives; but a row with fewer ids than units takes such auctions
-- of the same item and price first (older records have one id for a row of n).
-- listing = { char, at, units, price, bid, deposit, duration, auction, cost, market,
--             marketDays, record, state, ["end"], ends, seen, gone, either, maybe }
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
--     upAt: when a list last showed it up, nil when none did or its id is not sure.
--     maybe = true: it has no end, but a mail that was put to another auction can be its own.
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
--         either, apart, unsized, covered, records }
--     at: the moment it ended by an `ended` record, the first when several tell of it; else nil.
--     taken: when its mail was taken; nil while there is none, and with it all a mail tells:
--     price (of ALL its units, before the cut), cut, deposit (what came back), received, cost,
--     costAbout, from, buyers, daysLeft. units: 1 for a single item, else the mail's.
--     fee: of a cancel, nil when not known. auction: its id, also when no listing has it.
--     listing, sure: the auction it is the end of, and how that is known: "id" = by its number,
--     "facts" = without one, as no other fits (LedgerTies.lua; also `known` of an end). Both
--     are nil when it is not known. What comes from the listing (price, deposit, how long it was
--     up) is then proven, whatever `either` says.
--     either = true: says nothing of the listing, but that the mail is not proven to be this
--     end's, of a sale or a return: its mail (price, cut, deposit, received, cost, from, units,
--     taken ...) can be that of another auction, or another mail its own; or the attachments of a
--     returned mail can be one auction or several. The other auction can also be a listing without
--     an end: one that ran out while the player was away has no word of the game, only its mail.
--     (Without a bid on the listing the price of a sale is proven all the same, as only that one
--     fits.) An end without a mail has it when a
--     mail that is elsewhere could be its own.
--     Counts and sums hold, but for two cases: attachments that can be read in more than one way
--     (they are taken for one auction when they can be); and when only an assumption about the own
--     list keeps a mail and an end apart (TooEarly): both have `either`, and can be one sale.
--     Of what came back also when an end has `apart`.
--     apart = true: of an end with a word of the game (or a list that showed it sold) and a mail:
--     these can be two auctions, as the mail fits another listing that no end is left for, or a
--     post that was lost. More can have come back then than there are ends, and the money
--     of a sale is not proven to be this one's. (That the mail is of an auction put up before
--     anything was recorded is not asked: nothing could ever be told then.)
--     unsized = true: of a sale with `either`: the mail that can be its own instead is of another
--     number of units, so whether all of a stack sold is not known.
--     swapped = true: of a sale whose word has no number: the word can be that of another sale, one
--     an own list showed, so how long this one took is not known.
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
local SLACK = 900         -- seconds the word of an end may be off, without opts.slack
local TOLERANCE = 900     -- seconds the times of an `owned` list and of a post may differ
local STAYS = 31 * 86400  -- seconds after its time in which an own list can still show one that sold
local POST_TAKES = 60     -- seconds a post may take until the list has it, and one more a unit
local STEPS = 20000       -- how far the ways to give mails a place are followed, without opts.steps
local LOOKS = 2000000     -- how much finding what fits may cost for one item, whatever opts.steps is
local PROVED = 200000     -- how often an end is held against a listing without one, for one character (Prove)
local ONE_MAIL = 64       -- more attachments than this that nothing tells apart are not read in other ways
local ROW_MOST = 200      -- more units than this are no row of single auctions

local HUGE = math.huge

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
-- Finding what fits without looking at everything
---------------------------------------------------------------------------
-- A finder holds a list, each entry with up to five numbers (its keys), and finds the first entry
-- that is switched on and has every key at least as high as asked. Above the entries is a tree
-- whose nodes know the highest keys below them, so that whole stretches are passed over.
-- keys(entry) -> k1, ... , k5 (nil: always high enough). on: whether they are on at first.
-- byKeys: entries of like keys stand together in the tree (which is first stays by the list).
-- looks = { n = nodes looked at so far, most, over }: shared by the finders of one question;
-- past `most` nothing is found any more and `over` is set.
local function Finder(list, keys, looks, on, byKeys)
    local places, order, size = {}, {}, 1
    for i, entry in ipairs(list) do order[i], places[entry] = entry, i end
    if byKeys then
        local by = {}
        for _, entry in ipairs(list) do by[entry] = { keys(entry) } end
        SortBy(order, function(entry) return by[entry][4] end, function(entry) return -(by[entry][3] or 0) end)
    end
    while size < #order do size = size * 2 end
    local first, a1, a2, a3, a4, a5, own, leaf = {}, {}, {}, {}, {}, {}, {}, {}
    local function Leaf(node, entry, is)
        local k = is and own[entry]
        first[node] = k and places[entry] or HUGE
        a1[node], a2[node], a3[node], a4[node], a5[node] = k and k[1] or -HUGE, k and k[2] or -HUGE, k and k[3] or -HUGE,
            k and k[4] or -HUGE, k and k[5] or -HUGE
    end
    local function Join(node)
        local l, r = 2 * node, 2 * node + 1
        first[node] = first[l] < first[r] and first[l] or first[r]
        a1[node] = a1[l] > a1[r] and a1[l] or a1[r]
        a2[node] = a2[l] > a2[r] and a2[l] or a2[r]
        a3[node] = a3[l] > a3[r] and a3[l] or a3[r]
        a4[node] = a4[l] > a4[r] and a4[l] or a4[r]
        a5[node] = a5[l] > a5[r] and a5[l] or a5[r]
    end
    for i, entry in ipairs(order) do
        local k1, k2, k3, k4, k5 = keys(entry)
        own[entry], leaf[entry] = { k1 or HUGE, k2 or HUGE, k3 or HUGE, k4 or HUGE, k5 or HUGE }, size - 1 + i
    end

    local finder = {}
    -- Switches all on or off.
    function finder.All(is)
        for i = 1, size do Leaf(size - 1 + i, order[i], is and order[i] ~= nil) end
        for node = size - 1, 1, -1 do Join(node) end
    end
    function finder.Set(entry, is)
        local node = leaf[entry]
        if (first[node] < HUGE) == (is and true or false) then return end
        Leaf(node, entry, is)
        node = math.floor(node / 2)
        while node >= 1 do
            Join(node)
            node = math.floor(node / 2)
        end
    end
    -- The first entry on with keys of at least q1, ... (nil: any), and for which test(entry) holds.
    function finder.First(test, q1, q2, q3, q4, q5)
        if looks.n > looks.most then
            looks.over = true
            return nil
        end
        q1, q2, q3, q4, q5 = q1 or -HUGE, q2 or -HUGE, q3 or -HUGE, q4 or -HUGE, q5 or -HUGE
        local best, found, stack, top, n = HUGE, nil, { 1 }, 1, 0
        while top > 0 do
            local node = stack[top]
            top, n = top - 1, n + 1
            if first[node] < best and a1[node] >= q1 and a2[node] >= q2 and a3[node] >= q3 and a4[node] >= q4 and a5[node] >= q5 then
                if node < size then
                    stack[top + 1], stack[top + 2] = 2 * node + 1, 2 * node
                    top = top + 2
                else
                    local entry = order[node - size + 1]
                    if test(entry) then best, found = first[node], entry end
                end
            end
        end
        looks.n = looks.n + n
        return found
    end
    finder.All(on)
    return finder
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
            if not seen.sold or time < seen.sold.time then seen.sold = record end
            seen.soldLast = math.max(seen.soldLast or time, time)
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
-- SAME_MOMENT away and has no such word yet. ("Cancelled" is said of one that ran out, too.) Gives the records nothing is known of.
local function Nameless(nameless, named)
    if #nameless == 0 then return 0 end
    local at, heard, left = {}, {}, 0
    local function Key(record, time, how) return Char(record) .. "\n" .. (how or HowEnded(record)) .. "\n" .. time end
    for _, record in ipairs(named) do
        local time = Num(record.time)
        if time then table.insert(Member(at, Key(record, math.floor(time))), record) end
    end
    for _, record in ipairs(nameless) do
        local time, found = Num(record.time), nil
        local function Find(how)
            for off = 0, time and SAME_MOMENT or -1 do
                for _, moment in ipairs({ math.floor(time) - off, math.floor(time) + off }) do
                    for _, other in ipairs(at[Key(record, moment, how)] or {}) do
                        if not found and Word(other) ~= Word(record) and not (heard[other] or {})[Word(record)] then
                            found = other
                        end
                    end
                end
            end
        end
        Find()
        if not found and record.via == "cancel" and not record.asked then Find("expired") end
        if found then Member(heard, found)[Word(record)] = true else left = left + 1 end
    end
    return left
end

function L.Open(records, opts)
    opts = opts or {}
    local run = { opts = opts, next = 1, order = {}, groups = {}, chars = {}, judged = {},
                  records = #records, unplaced = { noHouse = 0, noItem = 0, noDate = 0, noUnits = 0, unlisted = 0 } }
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
    run.buys = {}   -- [item] = its `buy` records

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
            elseif kind == "buy" then
                if item then table.insert(Member(run.buys, item), record) else unplaced.noItem = unplaced.noItem + 1 end
            end
        end
    end

    -- Auctions only the own lists tell of, each once.
    for _, char in pairs(run.chars) do
        local has, rows = {}, char.rows or {}
        -- (By what an auction was when a list first had it, whatever the order of the records.)
        SortBy(rows, function(shown) return Num(shown.record.time) end, Field("id"), Field("item"),
            function(shown) return Price(shown.row.buyout) end, function(shown) return Price(shown.row.bid) end,
            function(shown) return Whole(shown.row.units) end, function(shown) return Num(shown.row.left) end)
        for _, shown in ipairs(rows) do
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

    -- The listings that were lost, by item.
    run.unlisted = {}
    for key, char in pairs(run.chars) do
        for _, record in ipairs(char.unlisted) do
            local id = Whole(record.auction)
            local item = Whole(record.item) or id and char.auctions[id]
            if item then
                table.insert(Member(run.unlisted, item), { char = key, auction = id })
            else
                unplaced.unlisted = unplaced.unlisted + 1
            end
        end
    end
    return run
end

---------------------------------------------------------------------------
-- Listings
---------------------------------------------------------------------------
-- Whether an auction only an own list tells of can be one of the row of a `list` record. late =
-- true: one that sold can still be in the list after its time (until its money is there, or
-- until that is taken: see STAYS), as long as a mail lives.
local function OfRow(shown, record, late)
    local row, at, time = shown.row, Num(record.time), shown.time
    if Whole(row.units) ~= 1 or Price(row.buyout) ~= Price(record.price) then return false end
    if not Price(record.price) and Price(row.bid) ~= Price(record.bid) then return false end
    if not at then return true end
    local over = at + (L.SECONDS[record.duration] or L.SECONDS[3]) + TOLERANCE
    if time < at or time > over + (late and STAYS or 0) then return false end
    return not (row.status == "active" and Num(row.left) and time + row.left > over)
end

-- A finder of `list` records, and the first in it whose row the auction can be of (and that passes
-- test, if there is one).
local function RowFinder(records, on)
    return Finder(records, function(record)
        local at, price = Num(record.time), Price(record.price) or 0
        return at and -at, at and at + (L.SECONDS[record.duration] or L.SECONDS[3]) + TOLERANCE, -price, price
    end, { n = 0, most = HUGE }, on, true)
end
local function RowOf(finder, shown, test, late)
    local price = Price(shown.row.buyout) or 0
    late = late and shown.row.status == "sold"
    return finder.First(function(record) return OfRow(shown, record, late) and (not test or test(record)) end,
        -shown.time, late and shown.time - STAYS or shown.time, -price, price)
end

-- "stack" | "single" | nil: whether the item stacks, as far as the group tells.
local function Stacks(group)
    local single = false
    for _, part in ipairs(group.order) do
        local rows = {}   -- older records that are a row if an auction of one unit fits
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
            elseif (Whole(record.units) or 1) > 1 then
                rows[#rows + 1] = record
            end
        end
        rows = RowFinder(rows, true)
        for _, shown in ipairs(part.shown) do single = single or RowOf(rows, shown) ~= nil end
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
    -- The rows that had auctions without an id: the newest first, and by their bids.
    local newest, byBid = {}, {}
    for i = #part.lists, 1, -1 do
        local record = part.lists[i]
        if open[record] then newest[#newest + 1], byBid[#byBid + 1] = record, record end
    end
    SortBy(byBid, function(record) return Price(record.bid) end)
    newest, byBid = RowFinder(newest, true), RowFinder(byBid, true)
    for _, shown in ipairs(part.shown) do
        local found = RowOf(newest, shown)   -- the newest that has room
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
            newest.Set(found, open[found][1] or shape.room > 0)
            listing.either = RowOf(byBid, shown, function(record) return record ~= found end, true) and true or nil
            lowest[listing] = Price(RowOf(byBid, shown, nil, true).bid)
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

-- How the auction of these words ended, all of them saying that it came back. The game says
-- "cancelled" also of one that ran out, in the second of the notice of its expiry (seen in game
-- 2026-12-26). So that word holds when he asked for it (then the record says so, or has the fee or the
-- item), or when no other word and not its time says that it ran out. When both the notice and its
-- time say so, he asked too late and the game refused. shown = what the own lists say of it.
local function CameBack(records, listing, shown)
    local over = listing and listing.at and L.SECONDS[listing.duration] and listing.at + L.SECONDS[listing.duration]
    if not over and shown and shown.status == "active" and shown.left then over = shown.last + shown.left end
    local cancelled, asked, ranOut, late = false, false, false, false
    for _, record in ipairs(records) do
        if HowEnded(record) == "cancelled" then
            local time = Num(record.time)
            cancelled = true
            asked = asked or record.via == "cancel" and (record.asked == true or Num(record.fee) or Whole(record.item)) and true or false
            ranOut = ranOut or over and time and time >= over - SAME_MOMENT or false
        else
            local time = Num(record.time)
            ranOut, late = true, late or over and time and time >= over - SAME_MOMENT or false
        end
    end
    return cancelled and not late and (asked or not ranOut) and "cancelled" or "expired"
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
            last = Add(CameBack(of.back, listing, char.shown[id]), of.back)
            if last.how == "expired" then last.fee = nil end   -- (nothing is paid for one that ran out)
            if last.listing then closes[listing] = last end
        elseif last and last.listing and (not parts or of.list) then
            closes[listing] = last
        end
    end
end

-- The `ended` records without an id: another word about an end that is there, or one more.
local function EndsWithoutId(part, ends, words, seenSold, looks)
    -- Those with a moment by the second, each with its place; those only a list shows sold.
    local at, shown, place = {}, {}, {}
    local function Note(e)
        if e.at then table.insert(Member(at, math.floor(e.at)), e) elseif seenSold[e] then shown[#shown + 1] = e end
    end
    for i, e in ipairs(ends) do
        place[e] = i
        Note(e)
    end
    local function Keys(e) return seenSold[e], -(e.listing and e.listing.at or 0) end
    shown = Finder(shown, Keys, looks, true)
    local given, new = {}, {}
    for _, record in ipairs(part.ended) do
        if not Whole(record.auction) then
            local how, time, word = HowEnded(record), Num(record.time), Word(record)
            local found, away
            for second = time and -SAME_MOMENT - 1 or HUGE, SAME_MOMENT + 1 do
                for _, e in ipairs(at[math.floor(time) + second] or {}) do
                    local off = math.abs(e.at - time)
                    if e.how == how and off <= SAME_MOMENT and not (words[e] or {})[word]
                        and (not away or off < away or off == away and place[e] < place[found]) then
                        found, away = e, off
                    end
                end
            end
            if not found and time and how == "sold" then
                found = shown.First(function(e)
                    return time <= seenSold[e] and not (words[e] or {})[word] and not (e.listing and e.listing.at and time < e.listing.at)
                end, time, -time)
                -- (One sale has this word once.)
                if found then
                    shown.Set(found, false)
                    given[#given + 1] = found
                end
            end
            if found then
                -- (Its moment is not taken over: that of another sale would fit as well.)
                Hear(found, words, record)
            else
                local e = NewEnd(part, how, { at = time })
                Hear(e, words, record)
                ends[#ends + 1] = e
                place[e] = #ends
                Note(e)
                if time and how == "sold" then new[#new + 1] = e end
            end
        end
    end
    if not given[1] then return end
    -- (Which word is that of the sale a list showed is not known: these can have changed places.)
    given = Finder(given, Keys, looks, true, true)
    for _, e in ipairs(new) do
        e.swapped = given.First(function() return true end, e.at, -e.at) ~= nil or looks.over or nil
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

-- Between which prices of one unit the listing sells, a hair wider (FitsListing says it exactly).
local function Span(listing)
    local low, high = listing.bid or listing.price, listing.price
    if low and high then low = math.min(low, high) end
    return low and low * (1 - 1e-9), high and high * (1 + 1e-9)
end

-- Puts a mail = { time, units, records = one for each attachment } on an end.
local function Take(e, mail)
    local record = mail.records[1]
    for _, key in ipairs(OF_MAIL) do e[key] = record[key] end
    e.taken, e.units = mail.time, mail.units or e.units
    for _, one in ipairs(mail.records) do e.records[#e.records + 1] = one end
end

-- Sales: gives as many mails as can be an end of their own; the others are ends themselves.
-- Past `limit` ends tried in vain, or the looks of the item, no mail moves on for another any
-- more, and every sale is `either`.
local function JoinSales(part, records, all, ends, soldLast, like, limit, looks)
    if #records == 0 and not looks.over then return end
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
    -- ASSUMED: a sold auction stays in the list only until its money is there, an hour after the
    -- sale (seen in game 2026-12-26 of two auctions, too few to call it proven). So a mail taken before a list still showed it sold is not its mail. That decides
    -- which mail joins which end, but what rests on it is not given out as proven (`either`).
    local function TooEarly(mail, e)
        return not e.at and soldLast[e] ~= nil and mail.time ~= nil and mail.time < soldLast[e]
    end
    local function Fits(mail, e)
        return CanBe(mail, e) and not TooEarly(mail, e)
    end

    -- The keys of an end or a listing, and of a mail: what the finders pass over never fits.
    local function KeysOf(listing, from)
        local low, high = Span(listing)
        return listing.units, -math.max(from or 0, listing.at or 0), low and -low, high
    end
    local function EndKeys(e) return KeysOf(e.listing or like[e] or {}, e.at) end
    local function FitKeys(e) return KeysOf(e.listing or like[e] or {}, e.at or soldLast[e]) end
    local function Paid(mail)
        local paid = Price(mail.records[1].price)
        return paid and mail.units and paid / mail.units
    end
    local function Ask(finder, mail, test)
        local paid = Paid(mail)
        return finder.First(test, mail.units, mail.time and -mail.time, paid and -paid, paid)
    end
    local free, busy = Finder(known, FitKeys, looks, true, true), Finder(known, FitKeys, looks, false, true)

    -- Whether the listing of an end has room for the mail beside its other parts.
    local units, tried = {}, {}   -- units: [listing] = of the mails on its ends
    local function Room(mail, e)
        local listing = e.listing
        if not (listing and listing.units and mail.units) or #listing.ends == 1 then return true end
        return (units[listing] or 0) - (mailOf[e] and mailOf[e].units or 0) + mail.units <= listing.units
    end
    local function Give(e, mail)
        local listing, before = e.listing, mailOf[e]
        if listing then units[listing] = (units[listing] or 0) - (before and before.units or 0) + (mail and mail.units or 0) end
        mailOf[e] = mail
        free.Set(e, not mail)
        busy.Set(e, mail and not tried[e])
    end
    local steps, over = 0, false
    -- Finds an end for the mail: a free one, else one whose mail finds another.
    local function Place(new)
        -- line[i + 1] is the mail that has to leave at[i] for line[i].
        local line, at, looked, cramped, placed = { new }, {}, {}, false, false
        tried = {}
        while #line > 0 and not placed do
            local i = #line
            local mail = line[i]
            local e = not looked[i] and Ask(free, mail, function(e)
                if not Fits(mail, e) then return false end
                if Room(mail, e) then return true end
                cramped = true
                return false
            end)
            looked[i] = true
            if e then
                Give(e, mail)
                repeat
                    line[i], i = nil, i - 1
                    placed = i == 0
                    if not placed then
                        Give(at[i], nil)
                        if not Room(line[i], at[i]) then
                            cramped = true
                            break
                        end
                        Give(at[i], line[i])
                    end
                until placed
            else
                over = over or steps >= limit
                e = not over and Ask(busy, mail, function(e) return Fits(mail, e) end)
                if e then
                    steps = steps + 1
                    tried[e] = true
                    busy.Set(e, false)
                    at[i], line[i + 1], looked[i + 1] = e, mailOf[e], nil
                else
                    line[i] = nil
                end
            end
        end
        -- (All that was tried in vain leads nowhere, for later mails as well: their mails fit nothing
        -- but each other's ends. Not so when it was for want of room, which can change.)
        for e in pairs(tried) do busy.Set(e, mailOf[e] and (placed or cramped)) end
        return placed
    end
    local placed = true
    for _, mail in ipairs(mails) do placed = Place(mail) and placed end
    for e, mail in pairs(mailOf) do endOf[mail] = e end

    -- Whether the mail of an end is not the only one it can have, or not only its own.
    local unended = {}
    for _, listing in ipairs(all) do
        if not listing.ends then unended[#unended + 1] = listing end
    end
    local anyEnd, anyListing = Finder(known, EndKeys, looks, true, true), Finder(unended, KeysOf, looks, true, true)
    local anyMail = Finder(mails, function(mail)
        local paid = Paid(mail)
        return mail.units and -mail.units, mail.time, paid, paid and -paid, mail.time and -mail.time
    end, looks, true, true)
    local function MailFor(e, test, before)
        local units, from, low, high = EndKeys(e)
        return anyMail.First(test, units and -units, -from, low and -low, high and -high, before and -before)
    end
    local function Either(mail, e)
        if Ask(anyEnd, mail, function(other) return other ~= e and CanBe(mail, other) end) then return true end
        if not e then return nil end
        local elsewhere = Ask(anyListing, mail, function(listing) return FitsListing(mail, listing) end)
        -- (Every mail has an end, and this one fills the only auction it can be of: no other is its.)
        if placed and not elsewhere and not looks.over and e.listing and mail.units == e.listing.units then return nil end
        if MailFor(e, function(other) return other ~= mail and CanBe(other, e) end) then return true end
        return e.listing and elsewhere and true or nil
    end
    -- (An end without a mail, or one only the assumption kept a mail from, is open too when that
    -- could be its own.)
    for _, e in ipairs(known) do
        if not mailOf[e] then
            e.either = MailFor(e, function(mail) return CanBe(mail, e) end) and true or nil
        elseif soldLast[e] and not e.at then
            e.either = MailFor(e, function(mail) return TooEarly(mail, e) and CanBe(mail, e) end, soldLast[e]) and true or nil
        end
    end
    for _, mail in ipairs(mails) do
        local e, either = endOf[mail], Either(mail, endOf[mail])
        if not e then
            e = NewEnd(part, "sold")
            ends[#ends + 1] = e
        end
        e.either = e.either or either
        -- (Of a stack: whether as many units sold is only as sure as the mail.)
        e.unsized = either and mail.units and (looks.over or MailFor(e, function(other)
            -- (Those of one stack can change places, and as many of it sold.)
            local its = e.listing and endOf[other]
            return other ~= mail and other.units ~= mail.units and not (its and its.listing == e.listing) and CanBe(other, e)
        end) ~= nil) or nil
        Take(e, mail)
    end
    for _, e in ipairs((over or looks.over) and ends or {}) do
        if e.how == "sold" then e.either = true end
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
-- first of these makes `either`. That a known end gets the mail is only the likelier reading: a
-- listing without an end that could have sent it makes `either` too (toFree).
-- Limits: whether a mail can be read in another way is asked with the others read as they are.
-- Each question costs at most `limit` steps (a slot tried in vain, an attachment read in another
-- way), all together the looks of the item. What was not decided inside them is `either`.
local function JoinReturns(part, char, bundles, all, ends, closes, like, stacks, limit, looks)
    if #bundles == 0 then return end
    local slots, groups = {}, {}
    local isEnd, single = {}, stacks == "single"
    local steps, over = 0, false   -- over: not even one reading was followed to its end

    ---- what there is
    for _, e in ipairs(ends) do
        if e.how ~= "sold" then
            local listing = e.listing or like[e] or {}
            local cap = listing.units or HUGE
            for _, other in ipairs(listing.ends or {}) do
                if other.how == "sold" and other.taken and not other.either then cap = cap - (other.units or 0) end
            end
            local from = math.max(e.at or 0, listing.at or 0)
            slots[#slots + 1] = { e = e, how = e.how, cap = cap, from = from, id = e.auction }
        end
    end
    SortBy(slots, Field("cap"), Field("from"), Field("id"))
    for _, slot in ipairs(slots) do isEnd[slot] = true end
    local without = {}
    for _, listing in ipairs(all) do
        local back, cap = closes[listing] ~= nil or listing.either and listing.gone, listing.units or HUGE
        for _, e in ipairs(listing.ends or {}) do
            back = back or e.how ~= "sold"
            if e.taken and not e.either then cap = cap - (e.units or 0) end
        end
        if not back and cap > 0 then
            local shown = listing.auction and char.shown[listing.auction]
            without[#without + 1] = { listing = listing, cap = cap, from = listing.at or 0, id = listing.auction,
                                      upTo = shown and shown.status == "active" and shown.last or nil }
        end
    end
    SortBy(without, Field("cap"), Field("from"), Field("id"))
    for _, slot in ipairs(without) do slots[#slots + 1] = slot end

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
        return group.need <= slot.cap and (not slot.how or slot.how == group.how)
            and (not group.time or group.time >= slot.from and not (slot.upTo and slot.upTo >= group.time))
    end
    local function SortGroups(list)
        SortBy(list, function(group) return -#group.records end, function(group) return -group.need end, Field("time"),
            How, function(group) return Num(group.records[1].daysLeft) end)
    end
    -- The first slot of a finder that the group fits, the first group of one that fits the slot.
    local function SlotKeys(slot)
        local from = -math.max(slot.from, slot.upTo or 0)
        return slot.cap, slot.how ~= "expired" and from or -HUGE, slot.how ~= "cancelled" and from or -HUGE
    end
    local function SlotFor(finder, group)
        local time, cancelled = group.time and -group.time, group.how == "cancelled"
        return finder.First(function(slot) return Fits(group, slot) end, group.need, cancelled and time or nil,
            not cancelled and time or nil)
    end
    local function GroupKeys(group)
        local time, cancelled = group.time or HUGE, group.how == "cancelled"
        return -group.need, cancelled and time or -HUGE, not cancelled and time or -HUGE, time
    end
    local function GroupFor(finder, slot)
        local from = math.max(slot.from, slot.upTo or 0)
        return finder.First(function(group) return Fits(group, slot) end, -slot.cap, slot.how == "cancelled" and from or nil,
            slot.how == "expired" and from or nil, from)
    end

    ---- which group is in which slot
    local slotOf, groupOf = {}, {}
    -- closed: slots nothing can leave: their groups fit only each other's. A group that found no
    -- slot closes all it tried, so none is tried in vain twice.
    local closed = {}
    local free, busy = Finder(slots, SlotKeys, looks, true), Finder(slots, SlotKeys, looks, false)
    local log   -- what was changed, to be undone: { table, key, value before, ... }
    local function Write(of, key, value)
        if log then log[#log + 1], log[#log + 2], log[#log + 3] = of, key, of[key] or false end
        of[key] = value
    end
    local function Switch(slot)
        free.Set(slot, not groupOf[slot])
        busy.Set(slot, groupOf[slot] and not closed[slot])
    end
    local function Put(group, slot)
        Write(slotOf, group, slot)
        Write(groupOf, slot, group)
        Switch(slot)
    end
    -- Finds a slot for a group; the others may move, but none loses its own.
    local function Place(new)
        -- line[i + 1] is the group that has to leave at[i] for line[i].
        local line, at, tried = { new }, {}, {}
        while #line > 0 do
            local i = #line
            local slot = SlotFor(free, line[i])
            if slot then
                Put(line[i], slot)
                for k = i - 1, 1, -1 do Put(line[k], at[k]) end
                for _, one in ipairs(tried) do Switch(one) end
                return true
            end
            slot = steps < limit and SlotFor(busy, line[i])
            over = over or steps >= limit
            if slot then
                steps = steps + 1
                tried[#tried + 1] = slot
                busy.Set(slot, false)
                at[i], line[i + 1] = slot, groupOf[slot]
            else
                line[i] = nil
            end
        end
        for _, slot in ipairs(tried) do Write(closed, slot, true) end
        return false
    end
    local function Open()
        local all = {}
        for slot in pairs(closed) do all[#all + 1] = slot end
        steps = steps + #all
        for _, slot in ipairs(all) do
            Write(closed, slot, nil)
            Switch(slot)
        end
    end
    local function HasFree() return free.First(function() return true end) ~= nil end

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
    for _, group in ipairs(groups) do Place(group) end
    if looks.over then over = true end

    -- Reads some mails in another way: ways = { [bundle] = its new groups }. Gives how many attachments
    -- have no slot then, and how many auctions there are; with `keep` it stays so, else it is undone.
    local unplaced, homeless = 0, {}
    local function Homeless()
        homeless = {}
        for _, group in ipairs(groups) do
            if not slotOf[group] then homeless[#homeless + 1] = group end
        end
    end
    Homeless()
    for _, group in ipairs(homeless) do unplaced = unplaced + #group.records end
    local function Read(ways, keep)
        log = {}
        local fresh, left, count, opened = {}, unplaced, #groups, false
        for bundle, way in pairs(ways) do
            for _, group in ipairs(bundle.groups) do
                local slot = slotOf[group]
                if slot then
                    opened = opened or closed[slot]
                    Write(slotOf, group, nil)
                    Write(groupOf, slot, nil)
                    Switch(slot)
                else
                    left = left - #group.records
                end
            end
            for _, group in ipairs(way) do
                fresh[#fresh + 1], left = group, left + #group.records
            end
            count = count + #way - #bundle.groups
        end
        if opened then
            -- (Only then can one that had no slot find one.)
            Open()
            for _, group in ipairs(homeless) do
                if not ways[group.bundle] then fresh[#fresh + 1] = group end
            end
        end
        steps = steps + #fresh
        SortGroups(fresh)
        for _, group in ipairs(fresh) do
            if Place(group) then left = left - #group.records end
        end
        local changes = log
        log = nil
        if keep then
            unplaced = left
        else
            for i = #changes - 2, 1, -3 do changes[i][changes[i + 1]] = changes[i + 2] or nil end
            for i = 1, #changes, 3 do
                if changes[i] ~= slotOf then Switch(changes[i + 1]) end
            end
        end
        return left, count
    end
    local function Groups(bundle, way)
        local list = {}
        for i, records in ipairs(way) do list[i] = Group(records, bundle) end
        return list
    end

    ---- mails that must be several: only when some have no slot and a slot is left
    if over then
        for _, group in ipairs(groups) do group.bundle.undecided = true end
    elseif several and unplaced > 0 and HasFree() then
        -- Those without one, and those in a slot they could have.
        local near, queue, at, ways = {}, {}, 1, 0
        local function Near(group)
            queue[#queue + 1] = group
            if #group.records > 1 then
                near[#near + 1] = group.bundle
                ways = ways + #group.records - 1
            end
        end
        for _, group in ipairs(homeless) do Near(group) end
        for slot in pairs(closed) do busy.Set(slot, true) end
        while queue[at] do
            local slot = SlotFor(busy, queue[at])
            if slot then
                busy.Set(slot, false)
                Near(groupOf[slot])
            else
                at = at + 1
            end
        end
        for slot in pairs(closed) do Switch(slot) end
        local best, undecided = nil, false
        local now = {}
        local function Try(i)
            if steps > limit or looks.over then return true end
            if i > #near then
                steps = steps + 1
                local n, count = Read(now)
                if n < (best and best.without or unplaced) or best and n == best.without and count < best.count then
                    best = { without = n, count = count, ways = {} }
                    for bundle, way in pairs(now) do best.ways[bundle] = way end
                end
                return steps > limit or looks.over
            end
            local bundle = near[i]
            local stop = EachWay(bundle.records, Size, function(way)
                now[bundle] = Groups(bundle, way)
                return Try(i + 1)
            end)
            now[bundle] = nil
            return stop
        end
        steps = 0
        -- (n attachments can be parted in 2 ^ (n - 1) ways at least: often it is clear at once.)
        if #near > 0 then undecided = 2 ^ ways > limit or Try(1) end
        over = false
        if undecided then
            -- Too many ways: each stays one auction.
            for _, bundle in ipairs(near) do bundle.either, bundle.undecided = true, true end
        elseif best then
            steps = 0
            Read(best.ways, true)
            local list = {}
            for _, group in ipairs(groups) do
                if not best.ways[group.bundle] then list[#list + 1] = group end
            end
            for bundle, way in pairs(best.ways) do
                bundle.groups = way
                for _, group in ipairs(way) do list[#list + 1] = group end
            end
            groups = list
            SortGroups(groups)
            Homeless()
        end
    end

    ---- mails that can be read in another way as well
    if several and not over and HasFree() then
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
                bundle.either = #bundle.records > ONE_MAIL or EachWay(bundle.records, Size, function(way)
                    if steps > limit or looks.over then return true end
                    steps = steps + #bundle.records
                    if Key(way) == now then return false end
                    return Read({ [bundle] = Groups(bundle, way) }) <= unplaced or steps > limit or looks.over
                end)
            end
        end
        over = false
    end

    ---- as many known ends as can be get a mail
    local mails = Finder(groups, GroupKeys, looks, true)
    -- Gives a known end a group that is in a listing now, over other ends if need be.
    local function Cover(new)
        -- line[i + 1] is the slot whose group taken[i] goes to line[i].
        local line, taken, tried = { new }, {}, {}
        while #line > 0 do
            local i = #line
            local group = steps < limit and GroupFor(mails, line[i])
            over = over or steps >= limit
            if group then
                steps = steps + 1
                tried[#tried + 1] = group
                mails.Set(group, false)
                local now = slotOf[group]
                taken[i], line[i + 1] = group, now
                if not isEnd[now] then
                    groupOf[now] = nil
                    for k = i, 1, -1 do Put(taken[k], line[k]) end
                    for _, one in ipairs(tried) do mails.Set(one, true) end
                    return
                end
            else
                line[i] = nil
            end
        end
        -- (All it tried stay off: no way leads from them to a listing.)
    end
    local inListing = false
    for _, group in ipairs(groups) do
        inListing = inListing or slotOf[group] and not isEnd[slotOf[group]]
        if not slotOf[group] then mails.Set(group, false) end
    end
    steps = 0
    for _, slot in ipairs(inListing and slots or {}) do
        if isEnd[slot] and not groupOf[slot] then Cover(slot) end
    end

    ---- groups that could change places, so that a known end would have another mail, or none
    local open = {}
    do
        -- A node is a slot or a group without one; from a node to a slot when what is in the one
        -- could be in the other.
        local nodes = {}
        for _, slot in ipairs(slots) do nodes[#nodes + 1] = slot end
        Homeless()
        for _, group in ipairs(homeless) do nodes[#nodes + 1] = group end
        local places = Finder(slots, SlotKeys, looks, true)
        -- The next node not yet found that a node leads to, or that leads to it.
        local function To(node)
            local group = not node.cap and node or groupOf[node]
            local slot = group and SlotFor(places, group)
            if slot then places.Set(slot, false) end
            return slot
        end
        local function Into(node)
            local group = node.cap and GroupFor(mails, node)
            if group then mails.Set(group, false) end
            return group and (slotOf[group] or group)
        end
        -- All nodes that `starts` picks, and what is reached from them.
        local function Reach(starts, Next)
            local has, queue, at = {}, {}, 1
            places.All(true)
            mails.All(true)
            for _, node in ipairs(nodes) do
                if starts(node) then has[node], queue[#queue + 1] = true, node end
            end
            while queue[at] do
                local other = Next(queue[at])
                if not other then
                    at = at + 1
                elseif not has[other] then
                    has[other], queue[#queue + 1] = true, other
                end
            end
            return has
        end
        local toFree = Reach(function(node) return node.cap and not groupOf[node] end, Into)
        -- (A single item that came back can also be of a listing no record tells of.)
        local fromNone = Reach(function(node) return not node.cap or single and not isEnd[node] and groupOf[node] end, To)
        local toEnd = Reach(function(node) return isEnd[node] and groupOf[node] end, Into)
        local overEnd = Reach(function(node) return isEnd[node] and groupOf[node] and toFree[node] end, Into)
        -- Rings of slots whose groups can all move on by one.
        local ring, order, done = {}, {}, {}
        places.All(true)
        for _, first in ipairs(nodes) do
            local stack = not done[first] and { first } or {}
            done[first] = true
            while #stack > 0 do
                local other = To(stack[#stack])
                if not other then
                    order[#order + 1] = stack[#stack]
                    stack[#stack] = nil
                elseif not done[other] then
                    done[other] = true
                    stack[#stack + 1] = other
                end
            end
        end
        mails.All(true)
        for i = #order, 1, -1 do
            if not ring[order[i]] then
                local of, queue, at = { size = 0 }, { order[i] }, 1
                ring[order[i]] = of
                while queue[at] do
                    local other = Into(queue[at])
                    if not other then
                        of.size, of.hasEnd = of.size + 1, of.hasEnd or isEnd[queue[at]]
                        at = at + 1
                    elseif not ring[other] then
                        ring[other], queue[#queue + 1] = of, other
                    end
                end
            end
        end
        for _, group in ipairs(groups) do
            local slot = slotOf[group]
            if not slot then
                open[group] = toEnd[group]
            elseif isEnd[slot] then
                open[group] = ring[slot].size > 1 or toFree[slot] or fromNone[slot]
            else
                open[group] = ring[slot].size > 1 and ring[slot].hasEnd or overEnd[slot] or (single or fromNone[slot]) and toEnd[slot]
            end
        end
    end

    ---- the ends
    over = over or looks.over
    for _, group in ipairs(groups) do
        local bundle = group.bundle
        if #group.records < #bundle.records then part.parted = math.max(part.parted or 0, group.time or HUGE) end
        if over or not slotOf[group] and #bundle.records > 1 then bundle.either = true end
        part.grouped = part.grouped or bundle.either and #bundle.records > 1
    end
    -- (An end without a mail is open too when one that is elsewhere could be its own.)
    local least = {}
    for _, group in ipairs(groups) do
        local records = group.bundle.either and group.bundle.records
        if records then least[#least + 1] = Group({ records[#records] }, group.bundle) end
    end
    least = Finder(least, GroupKeys, looks, true)
    mails.All(true)
    for _, slot in ipairs(slots) do
        if isEnd[slot] and not groupOf[slot] and (GroupFor(mails, slot) or GroupFor(least, slot) or looks.over) then
            slot.e.either = true
        end
    end
    for _, group in ipairs(groups) do
        local slot, bundle = slotOf[group], group.bundle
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
            e.either = (looks.over or bundle.either or open[group]) and true or nil
        end
    end
end

---------------------------------------------------------------------------
-- An item
---------------------------------------------------------------------------
-- Says which parts of a stack share the mail of another part.
function L.Cover(listing)
    if listing.ends and #listing.ends > 1 and listing.units then
        local units = 0
        for _, e in ipairs(listing.ends) do units = units + (e.taken and e.units or 0) end
        for _, e in ipairs(listing.ends) do
            if units >= listing.units and e.how == "sold" and not e.taken then e.covered = true end
        end
    end
end

-- Whether a listing is up, over, or ended. -> up: the moment at which it is so no more
local function Judge(listing, char, closing, now)
    if listing.ends and not closing and listing.units then
        local sold, last = 0, nil
        for _, e in ipairs(listing.ends) do
            sold, last = sold + (not e.unsized and e.units or 0), e
        end
        if sold >= listing.units then closing = last end
    end
    local shown = listing.auction and char.shown[listing.auction]
    listing.seen = shown and shown.first or nil
    listing.upAt = shown and shown.status == "active" and not listing.either and shown.last or nil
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
    local over = listing.at and listing.at + longest
    if shown and shown.last == char.newest and shown.status ~= "sold" then
        over = math.max(over or 0, shown.last + (shown.left or longest))
    end
    local up = over and now < over and not listing.gone
    listing.state = up and "up" or "over"
    return up and over or nil
end

-- How many units of a listing are in no end that is known: of a stack also when it came back, as
-- parts can have sold unseen. HUGE when that cannot be told.
local function Unknown(listing)
    if not listing.units then return HUGE end
    local units = listing.units
    for _, e in ipairs(listing.ends or {}) do
        units = units - (not e.unsized and e.units or 0)
    end
    return units
end

-- A word of the game and the mail put beside it are one auction only as long as the mail can be of
-- no other. Asked last, when all that can be tied is: every end without a listing gets a place
-- that fits it, a listing without an end or a post that was not recorded, as many as can. When
-- the mail fits a place that is left then, or one whose end can move on to one that is left, the
-- word and it can be two auctions: e.apart, and `maybe` of the listings it can be of. How many
-- units of a stack sold is then not known either (unsized); gives the listings that is so of.
-- stacks: as Stacks says. looks.n: counted up, for all calls together.
local function Prove(item, listings, ends, char, byId, slack, stacks, looks)
    local asked = false
    for _, e in ipairs(ends) do asked = asked or e.taken and not e.covered and (e.at or e.auction) end
    if not asked then return {} end

    ---- the places
    local places = {}
    for _, listing in ipairs(listings) do
        -- (A stack that came back or is known to be sold whole: parts of it whose mail was not read.)
        local single, closed = listing.units == 1, listing["end"]
        local room = single and 1 or Unknown(listing)
        if not closed or not single and room > 0 then
            places[#places + 1] = { listing = listing, at = listing.at, last = L.SECONDS[listing.duration], cap = 1, room = room,
                                    id = not listing.either and listing.auction or nil, parts = not single, closed = closed, active = listing.upAt or 0 }
        end
    end
    for _, record in ipairs(char.unlisted) do
        local id = Whole(record.auction)
        local of = record.item or id and char.auctions[id]
        if (of == nil or of == item.id) and not (id and byId[id]) then
            -- (With a number it is one auction; so is a post of a stack.)
            places[#places + 1] = { listing = {}, id = id, at = (Num(record.time) or 0) - slack, room = Whole(record.units) or HUGE, active = 0,
                                    cap = (id or stacks == "stack") and 1 or Whole(record.units) or HUGE, parts = stacks == "stack" }
        end
    end
    if #places == 0 then return {} end
    local function MailFits(e, place)
        looks.n = looks.n + 1
        local back = e.how ~= "sold"
        if back and place.closed or (e.units or 1) > place.room or place.at and place.at > e.taken then return false end
        -- (One that is still up has sent no item back; a single one has not sold either.)
        if back and place.listing.state == "up" or place.active >= e.taken and (back or not place.parts) then return false end
        return FitsListing({ how = e.how, time = e.taken, units = e.units, records = { { price = e.price } } }, place.listing)
    end
    local function Fits(e, place)
        if e.auction and place.id and e.auction ~= place.id then return false end
        if not e.at and e.taken then return MailFits(e, place) end
        looks.n = looks.n + 1
        if place.closed and e.how ~= "sold" or (e.units or 1) > place.room then return false end
        return not e.at or not place.at or e.at >= place.at and e.at <= place.at + (place.last or L.SECONDS[3]) + 2 * slack
    end

    ---- a place for each end without a listing: one that is free, else over ends that can move on
    -- (A stack has room for parts that sold as long as units of it are left. A word without a number
    -- takes none: it can be another auction's than the mail beside it, whatever their units.)
    local function Free(place)
        if not place.parts then return place.cap - #place end
        local units = place.room
        for _, e in ipairs(place) do units = units - (not e.at and e.units or 0) end
        return units
    end
    local function Room(place, e)
        if place.parts and e.how == "sold" then return Free(place) >= (e.units or 1) end
        return #place < place.cap
    end
    for _, e in ipairs(ends) do
        if not e.listing and not e.covered and looks.n <= PROVED then
            local queue, from, at, found = { e }, {}, 1, nil
            local seen = {}
            while queue[at] and not found and looks.n <= PROVED do
                looks.n = looks.n + #queue
                for _, place in ipairs(places) do
                    if not seen[place] and Fits(queue[at], place) then
                        seen[place], from[place] = true, queue[at]
                        if Room(place, queue[at]) then
                            found = place
                            break
                        end
                        for _, other in ipairs(place) do
                            if not place.parts or (other.units or 0) >= (queue[at].units or 1) then
                                queue[#queue + 1], from[other] = other, place
                            end
                        end
                    end
                end
                at = at + 1
            end
            while found do
                local mover = from[found]
                table.insert(found, mover)
                found = from[mover]
                for i, other in ipairs(found or {}) do
                    if other == mover then
                        table.remove(found, i)
                        break
                    end
                end
            end
        end
    end

    ---- the places that are left, and those whose end can move on
    local left, held = {}, {}
    for _, place in ipairs(places) do
        if Free(place) > 0 then left[#left + 1] = place else held[#held + 1] = place end
    end
    local at = 1
    while left[at] and held[1] and looks.n <= PROVED do
        local rest = {}
        for _, place in ipairs(held) do
            local moves = false
            for _, e in ipairs(place) do moves = moves or Fits(e, left[at]) end
            if moves then left[#left + 1] = place else rest[#rest + 1] = place end
        end
        held, at = rest, at + 1
    end

    ---- the mails beside a word
    local unsized = {}
    for _, e in ipairs(ends) do
        if e.taken and not e.covered and (e.at or e.auction) then
            local open = looks.n > PROVED
            for _, place in ipairs(open and {} or left) do
                if place.listing ~= e.listing and MailFits(e, place) then
                    open, place.listing.maybe = true, true
                end
            end
            if open then
                e.apart = true
                if e.how ~= "sold" then
                    item.apart = true
                elseif e.listing and e.listing.units ~= 1 and e.units and not e.unsized then
                    e.unsized, unsized[#unsized + 1] = true, e.listing
                end
            end
        end
    end
    return unsized
end

-- The purchases of the materials the crafts name, and of which of them the records tell where they came from.
local function Bought(run, crafts)
    local buys, got, seen = {}, {}, {}
    local gone = Num(run.opts.oldest) or run.unplaced.noItem + run.unplaced.noHouse > 0
    for _, craft in ipairs(crafts) do
        for _, part in ipairs(Tab(Tab(craft.spent).parts)) do
            local id = Whole(Tab(part).item)
            if id and not seen[id] then
                seen[id] = true
                local made = run.groups[id] and #run.groups[id].crafts > 0
                if made or gone or run.buys[id] then got[id] = true end
                for _, record in ipairs(run.buys[id] or {}) do
                    local units, paid = Whole(record.units), Num(record.paid)
                    buys[#buys + 1] = { record = record, item = id, units = units, each = units and paid and paid / units or nil,
                                        max = Num(record.max), time = Num(record.time) }
                end
            end
        end
    end
    SortBy(buys, Field("time"), Field("item"))
    return buys, got
end

-- Whether a post of this item, of several units or not known how many, was lost before that moment.
local function PostLost(item, char, byId, time)
    for _, record in ipairs(char.unlisted) do
        local id = Whole(record.auction)
        local of = record.item or id and char.auctions[id]
        if (of == nil or of == item.id) and not (id and byId[id]) and (Whole(record.units) or 2) > 1 and (Num(record.time) or 0) <= time then return true end
    end
    return false
end

local function JudgeItem(run, group)
    local item = { id = group.id, name = group.name, since = group.since, crafts = group.crafts, listings = {}, ends = {} }
    item.buys, item.got = Bought(run, group.crafts)
    for _, part in ipairs(group.order) do
        -- (Records of one moment can stand in any order.)
        SortBy(part.lists, Field("time"), Field("auction"), Field("price"), Field("units"), Field("bid"), Field("deposit"))
        SortBy(part.shown, Field("time"), Field("id"))
        SortBy(part.ended, Field("time"), Field("auction"), Field("notice"), function(record) return record.via == "cancel" and 1 or nil end)
        SortBy(part.mails, Field("time"), How, Field("price"), Field("units"), Field("daysLeft"), Field("cost"), Field("deposit"))
    end
    local stacks, numbers = Stacks(group), {}
    -- Each character has the same share of the looks, so their order changes nothing.
    local limit, most = Num(run.opts.steps) or STEPS, LOOKS / (2 * math.max(1, #group.order))
    for _, part in ipairs(group.order) do
        local char = run.chars[part.key]
        local all, byId, unsure, lowest = Listings(part, stacks)
        run.unplaced.noUnits = run.unplaced.noUnits + unsure
        local ends, words, seenSold, soldLast, closes, like = {}, {}, {}, {}, {}, {}
        EndsById(part, char, stacks, byId, lowest, ends, words, seenSold, soldLast, closes, like)
        local looks = { n = 0, most = most }
        EndsWithoutId(part, ends, words, seenSold, looks)
        local sales, returns = {}, {}
        for _, records in ipairs(Bundles(part, stacks)) do
            if records[1].kind == "sold" then sales[#sales + 1] = records[1] else returns[#returns + 1] = records end
        end
        JoinSales(part, sales, all, ends, soldLast, like, limit, looks)
        JoinReturns(part, char, returns, all, ends, closes, like, stacks, limit, { n = 0, most = most })
        for _, listing in ipairs(all) do L.Cover(listing) end
        L.TieByFacts(item, { key = part.key, char = char, lists = part.lists, listings = all, ends = ends, closes = closes }, run.opts)
        if part.grouped or part.parted and PostLost(item, char, byId, part.parted) then item.open = true end
        numbers[part.key] = byId
        local function State(listing)
            local over = Judge(listing, char, closes[listing], run.now)
            if over and not (run.turns and run.turns <= over) then run.turns = over end
        end
        for _, listing in ipairs(all) do
            State(listing)
            item.listings[#item.listings + 1] = listing
        end
        -- (A stack of which it is not known any more that all sold is a place for another mail.)
        local proofs, unsized = { n = 0 }, nil
        repeat
            unsized = Prove(item, all, ends, char, byId, Num(run.opts.slack) or SLACK, stacks, proofs)
            for _, listing in ipairs(unsized) do
                listing["end"] = nil
                State(listing)
            end
        until not unsized[1]
        for _, e in ipairs(ends) do item.ends[#item.ends + 1] = e end
    end
    for _, lost in ipairs(run.unlisted[item.id] or {}) do
        if not (lost.auction and numbers[lost.char] and numbers[lost.char][lost.auction]) then item.unlisted = true end
    end
    SortBy(item.listings, function(listing) return listing.at or listing.seen end, Field("auction"))
    SortBy(item.ends, function(e) return e.at or e.taken end, Field("auction"), Field("taken"), How, Field("price"), Field("units"),
        Field("daysLeft"))
    return item
end

-- One item, whole: an item is not cut in two, so one with thousands of records is one long
-- step (all 10,000 of them: 0.3 to 1 s headless).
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
    local ledger = { items = {}, ids = {}, unplaced = run.unplaced, records = run.records,
                     oldest = run.oldest, now = run.now, slack = Num(run.opts.slack) or SLACK, turns = run.turns }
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
