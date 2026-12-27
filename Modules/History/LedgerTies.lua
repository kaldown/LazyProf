-- Modules/History/LedgerTies.lua
-- The ledger, second part: ends no auction number ties to a listing. Such an end is tied, and
-- what follows from it is told, only when every way the records allow gives the same answer.
-- Pure, as Ledger.lua is: listing, end, `sure`, `either` are described there.
--
--   L.TieByFacts(item, of, opts)   judges one character's listings and ends of an item, after
--       the ends are put together and before a listing's state is judged.
--       of = { key, char = what is known of the character (L.Open), lists = { `list` record },
--              listings, ends, closes }
--       opts = L.Open's: since, oldest, mailLife, moneyDelay, slack (900 without it), steps
--       (20000 without it). mailLife, moneyDelay: seconds; with either nil no moment is taken
--       from a mail. oldest: where records older than it may have been dropped, else nil.
--
-- What it adds:
-- end.listing with sure = "facts": every way gives the end this listing, or one equal to it in
--     all but its number (of a row of equal auctions it is one of them, not known which).
-- end.known = { price, bid, deposit, at, duration }: of an end without `listing`: what is the
--     same in every way, as the listing would have it; the rest nil. nil when nothing is. The
--     deposit can be a copper less than the auction's own (the shares of a row).
-- item.lost = { copper, unknown, noFee, about }, always there: deposits of the auctions that came back,
--     and the fees of cancels. copper: what is known. unknown: how many came back whose deposit
--     is not known and not in it. noFee: how many were cancelled whose fee no record tells.
--     about = true: `copper` can be some coppers off, nil: it is exact. It is set when
--     - only shares are known of a row whose deposit does not divide and of which only some came
--       back (no record says which auctions have the larger shares), or
--     - it is the sum of all paid less all that came with the sales, and in it is the money of a
--       sale by number that can be of an auction no record tells of, a copper apart; or a stack
--       that may have sold in parts, each rounded; or a row not all of which was created.
-- item.backPrices = { { price, n }, ... }, the lowest first: at what price of one unit (the bid,
--     without a buyout) the auctions that came back were listed. {} when none did, nil when it
--     is not known for all of them.
-- item.holes = true: an end without a number can be of an auction no record tells of (Missing), or
--     two auctions stand in one end (Unseen; one that came back is in lost.unknown then).
-- item.open = true: a returned mail of a stack can be read as one auction or several.
-- item.capped = true: there were too many ways to look at. What every listing that fits an end
--     has in common is told all the same.
--     With any of the three the ends concerned stay as they are; ties by number hold.
-- item.lostApart = { ties, sums }: the deposits lost by the auctions that came back, and as all
--     deposits less those that came with the sales, when these differ. nil when they agree or
--     one of them is not known. It means that a rule here does not hold in the game.
--
-- A WAY gives every end without a listing one that fits (Fits), each listing used once, a stack
-- no further than its units. When an end is `either`, the mail it has can be another's: one with a
-- word of the game is judged by that word alone, one with only a mail by all mails that can have
-- changed places. A sale is judged by its word alone too when its money tells no moment, or
-- fits a listing the word does not: word and money can be of two sales. The totals are judged as totals: of two auctions at two prices that
-- both came back both deposits are lost, though which mail is whose is not known.
-- Ends and listings that no way brings together are judged apart from each other.
-- Of a stack that came back lost is its deposit less what came with the parts sold, known only
-- when its ends hold all its units and each mail of a part sold can be of no other auction: a
-- number proves the word of the game, not the mail that was put beside it. One that came back
-- whole is taken as that, unless a sale without a listing can be a part of it (PartGone).
-- Once all of a character's auctions have ended, what was lost is all that was paid less what
-- the mails of the sales gave back, to the copper; until then it is counted by the shares.
local ADDON_NAME, LazyProf = ...

local L = LazyProf.HistoryLedger

local DAY = 24 * 3600
local SLACK = 900      -- seconds, without opts.slack
local STEPS = 20000    -- without opts.steps
local FITS = 200000    -- how often an end is held against a listing at most, for one character
local WAITS = 3600    -- how long a mailbox stands open at most before a mail of it is taken
local DEEP = 3000      -- how many choices one way may have at most (each is a call inside a call)
local HUGE = math.huge
local NONE = { single = true, left = HUGE }   -- no listing: the mail of an end that is there already

local function Num(value)
    if type(value) == "number" and value >= 0 and value < HUGE then return value end
end
local function IsBack(e) return e.how ~= "sold" end
local function PriceOf(listing) return listing.price or listing.bid end

---------------------------------------------------------------------------
-- What an end is known by
---------------------------------------------------------------------------
-- When the auction of a mail ended, at the latest; nil when that cannot be told. The days left are
-- those of when the inbox was asked for, so it can have been up to WAITS before. The mail of a cancelled one can
-- come any time after the cancel, so it tells no moment. Nor does one with all its days left: that of
-- goods that stack has them whenever it is looked at (seen in game 2026-12-26).
local function MailMoment(e, opts, slack)
    local life, delay, days = Num(opts.mailLife), Num(opts.moneyDelay), Num(e.daysLeft)
    if not (life and delay and days and e.taken) or e.how == "cancelled" or days * DAY >= life then return nil end
    local sent = e.taken - (life - days * DAY)
    if sent > e.taken + slack then return nil end
    return e.how == "sold" and sent - delay or sent
end

-- facts = { how, at = by a word of the game, early, moment = by the mail: between these two, taken,
--           units, price, deposit, id }
local function WordFacts(e)
    return { how = e.how, at = e.at, id = e.auction }
end
local function MailFacts(e, opts, slack)
    local moment = MailMoment(e, opts, slack)
    return { how = e.how, early = moment and moment - WAITS, moment = moment, taken = e.taken, units = e.units,
             price = Num(e.price), deposit = Num(e.deposit) }
end
local function AllFacts(e, opts, slack)
    local facts = MailFacts(e, opts, slack)
    facts.at, facts.id = e.at, e.auction
    return facts
end

---------------------------------------------------------------------------
-- Whether a listing can be missing among the records
---------------------------------------------------------------------------
-- Gives Missing(facts): whether the auction of an end can be one no record tells of: when it is not
-- known when it was put up, or that was before all was recorded, or near a post that was lost.
-- And Lost(time, put): whether a post was lost before that moment at all, or can have been when
-- the one of `put` was made, as not all was recorded then.
local function Holes(item, of, opts, slack)
    local since, oldest = type(opts.since) == "table" and Num(opts.since[of.key]), Num(opts.oldest)
    local times, always = {}, not since
    local function Add(record)
        local time = Num(record.time)
        if time then times[#times + 1] = time else always = true end
    end
    for _, record in ipairs(of.char.unlisted) do
        local other = record.item or record.auction and of.char.auctions[record.auction]
        if other == nil or other == item.id then Add(record) end
    end
    -- A row that does not say how many were created: some can be missing.
    local have = {}
    for _, listing in ipairs(of.listings) do
        if listing.record then have[listing.record] = (have[listing.record] or 0) + 1 end
    end
    for _, record in ipairs(of.lists) do
        if not Num(record.units) and record.several ~= false and have[record] ~= record.posted then Add(record) end
    end
    table.sort(times)
    local function Missing(facts)
        local first = math.min(facts.at or HUGE, facts.early or HUGE)
        if always or first == HUGE then return true end
        local from, to = first - DAY - slack, math.max(facts.at or 0, facts.moment or 0) + slack
        if from < since or oldest and from < oldest then return true end
        local low, high = 1, #times + 1   -- the first not before `from`
        while low < high do
            local mid = math.floor((low + high) / 2)
            if times[mid] < from then low = mid + 1 else high = mid end
        end
        return times[low] ~= nil and times[low] <= to
    end
    local function Lost(time, put) return always or put ~= nil and put < since or times[1] ~= nil and times[1] <= time end
    return Missing, Lost
end

---------------------------------------------------------------------------
-- Classes of listings
---------------------------------------------------------------------------
-- What the ends it has leave of a stack: units, and what is known of those that are gone.
-- Own(e, listing): whether the mail of a part that sold can be of no other auction.
-- odd = true: a part sold, yet no mail of a sale is there while the others hold all units.
local function Rest(listing, Own)
    local rest = { units = listing.units or HUGE, known = listing.units ~= nil, deposit = 0, closed = false }
    local covered, paid, foreign, closed = false, false, false, nil
    for _, e in ipairs(listing.ends or {}) do
        covered, paid = covered or e.covered, paid or not IsBack(e) and e.taken
        if not e.covered then
            local sure
            if IsBack(e) then sure = e.taken and e.units and not e.either else sure = e.taken and e.units and Own(e, listing) end
            rest.units = rest.units - (sure and e.units or 1)
            -- (With `either` the mail of what closed it can be another than the one it has.)
            if IsBack(e) and not e.either then closed = closed or e end
            foreign = foreign or not IsBack(e) and e.taken and not sure
            if not sure or not IsBack(e) and not Num(e.deposit) then
                rest.known = false
            elseif not IsBack(e) then
                rest.deposit = rest.deposit + e.deposit
            end
        end
    end
    -- (And without one a returned mail can be its own that the units of a foreign sale kept away.)
    rest.closed = closed ~= nil and (closed.taken ~= nil or not foreign)
    if covered and not paid then rest.known, rest.odd = false, true end
    return rest
end

-- Of a `list` record of a row: over how many auctions its deposit was shared (as Ledger.lua does),
-- and whether that left some with a copper more.
local function Shared(record, listings)
    local shares = math.max(Num(record.posted) or 0, Num(record.units) or 0, listings)
    return shares, math.floor(Num(record.deposit) or 0) % shares ~= 0
end

-- The listings that can still have an end, equal ones together, the first put up first.
-- class = { listing = one of them, list = all, left = how many, single, low = the lowest deposit,
--           shares = { [k] = the deposits of the first k }, active = when an own list last had it up,
--           units, known, deposit, closed (of a stack: Rest) }
-- Of one row the auction with a number is equal to those without, unless an end of `untied` has a
-- number: then it is not that one's (Fits).
local function Classes(of, Own, untied)
    local classes, byKey, number = {}, {}, {}
    local byId = false
    for _, e in ipairs(untied) do byId = byId or e.auction ~= nil end
    for i, record in ipairs(of.lists) do number[record] = i end
    for _, listing in ipairs(of.listings) do
        local single = listing.units == 1
        local rest = not single and Rest(listing, Own)
        if single and not listing.ends or rest and rest.units > 0 then
            local shown = listing.auction and not listing.either and of.char.shown[listing.auction]
            local active = shown and shown.status == "active" and shown.last or nil
            local key = single and listing.record and table.concat({ number[listing.record], tostring(active),
                tostring(byId and listing.auction ~= nil), tostring(byId and listing.either) }, " ")
            local class = key and byKey[key]
            if not class then
                class = rest or {}
                class.listing, class.list, class.left, class.single, class.active = listing, {}, 0, single, active
                classes[#classes + 1] = class
                if key then byKey[key] = class end
            end
            class.left = class.left + 1
            class.list[class.left] = listing
        end
    end
    for _, class in ipairs(classes) do
        -- (The larger shares of a row are at its first auctions.)
        class.low = class.list[class.left].deposit
        class.shares = { [0] = 0 }
        for k, listing in ipairs(class.list) do class.shares[k] = class.shares[k - 1] + (listing.deposit or 0) end
    end
    local function Key(class)
        local l = class.listing
        return { l.at or -1, PriceOf(l) or -1, l.bid or -1, l.duration or -1, l.units or -1, class.low or -1, l.auction or -1 }
    end
    local keys = {}
    for i, class in ipairs(classes) do
        keys[class] = Key(class)
        keys[class][8] = i
    end
    table.sort(classes, function(a, b)
        a, b = keys[a], keys[b]
        for k = 1, 8 do
            if a[k] ~= b[k] then return a[k] < b[k] end
        end
        return false
    end)
    for i, class in ipairs(classes) do class.i = i end
    return classes
end

-- Whether nothing recorded speaks against an end being of the listings of a class.
local function Fits(facts, class, slack)
    local listing, back = class.listing, facts.how ~= "sold"
    local put = listing.at
    if put then
        local over = put + (L.SECONDS[listing.duration] or DAY) + slack
        if facts.taken and facts.taken < put then return false end
        if facts.at and (facts.at < put or facts.at > over) then return false end
        if facts.moment and (facts.moment < put - slack or facts.early > over) then return false end
    end
    -- (A listing with a number is not the one of another number.)
    if facts.id and listing.auction and not listing.either then return false end
    if class.active and (class.single or back) then
        if facts.taken and facts.taken <= class.active then return false end
        if math.min(facts.at or HUGE, facts.moment or HUGE) < class.active - slack then return false end
    end
    local units = facts.units or class.single and 1 or nil
    if class.single then
        if units ~= 1 then return false end
    elseif back and class.closed or (units or 1) > class.units then
        return false
    end
    if back then return true end
    if facts.price and units and PriceOf(listing) then
        local exact = listing.price and facts.price == listing.price * units
        local bid = listing.bid and facts.price >= listing.bid * units
            and not (listing.price and facts.price > listing.price * units)
        if not (exact or bid) then return false end
    end
    -- (What comes back with a part of a stack is not held against its share, only against the whole.)
    if facts.deposit and class.low and facts.deposit > class.low + 1 then return false end
    return not (facts.deposit and class.low and units == listing.units and math.abs(facts.deposit - class.low) > 1)
end

---------------------------------------------------------------------------
-- All ways
---------------------------------------------------------------------------
-- What an end is told of its listing.
local FIGURES = { "price", "bid", "deposit", "at", "duration" }
local function Figure(class, name)
    if name == "deposit" then return class.single and class.low or nil end
    return class.listing and class.listing[name] or nil
end

-- Goes through the ways of one component = { kinds = { kind }, classes }, a kind = { ends, n, back,
-- units, deposit, fits = { class } }. Gives { ways = whether there is one, capped, steps, lost
-- (copper | nil), backs ({ [class] = how many of it came back | false when ways differ }), prices
-- ({ [price] = n } | nil) }, and in each kind `class` (the one it always
-- has | nil) and `known` = { figure = value }. nil: not the same in all ways, or not known.
local function Search(component, limit)
    local kinds = component.kinds
    local result, steps = { steps = 0 }, 0
    local used = {}     -- [i][p] = how many of kind i the class kinds[i].fits[p] has
    local deep = 0
    for i, kind in ipairs(kinds) do
        used[i] = {}
        deep = deep + #kind.fits + 1
    end
    if deep > DEEP then
        result.capped = true
        return result
    end

    -- lost: { low = the sum by the lowest shares, copper = the highest of the sums } | false
    -- prices: { key, count } | false; told[i] = { class, figures } , false where ways differ.
    local lost, prices, told = nil, nil, {}
    local backs

    -- Whether more came back with the parts of a stack than was paid for it: no way at all.
    local function TooMuch()
        local paid
        for i, kind in ipairs(kinds) do
            for p, class in ipairs(kind.fits) do
                local n = used[i][p] or 0
                if n > 0 and not class.single and kind.deposit and class.low then
                    paid = paid or {}
                    paid[class] = (paid[class] or class.deposit) + n * (kind.deposit - 1)
                    if paid[class] > class.low then return true end
                end
            end
        end
    end

    local function Leaf()
        steps = steps + #kinds
        if TooMuch() then return false end
        local back, sums, asked = {}, {}, {}
        local alive = false
        for i, kind in ipairs(kinds) do
            for p, class in ipairs(kind.fits) do
                local n = used[i][p] or 0
                if n > 0 then
                    local figures = told[i]
                    if not figures then
                        figures = { class = class }
                        for _, name in ipairs(FIGURES) do figures[name] = Figure(class, name) or false end
                        told[i] = figures
                    elseif figures.class ~= class then
                        figures.class = false
                        for _, name in ipairs(FIGURES) do
                            if figures[name] ~= Figure(class, name) then figures[name] = false end
                        end
                    end
                    if kind.back then
                        if not back[class] then asked[#asked + 1] = class end
                        back[class] = (back[class] or 0) + n
                    end
                    if not class.single then
                        local sum = sums[class] or { deposit = 0, known = true }
                        sums[class] = sum
                        sum.known = sum.known and kind.units ~= nil and (kind.back or kind.deposit ~= nil)
                        sum.deposit = sum.deposit + n * (not kind.back and kind.deposit or 0)
                    end
                end
            end
            local figures = told[i]
            alive = alive or figures.class or figures.price or figures.bid or figures.deposit or figures.at or figures.duration
        end
        if component.back then
            local before = backs
            backs = backs or back
            for class, n in pairs(back) do if backs[class] ~= n then backs[class] = false end end
            for class in pairs(before or {}) do if not back[class] then backs[class] = false end end
            local low, copper, count, list = 0, 0, {}, {}
            for _, class in ipairs(asked) do
                local n, sum, price = back[class], sums[class], PriceOf(class.listing)
                if class.single then
                    low, copper = low and class.low and low + n * class.low, copper + class.shares[n]
                elseif class.known and sum.known and class.units == 0 and class.low then   -- (units: what this way leaves)
                    local left = class.low - class.deposit - sum.deposit
                    low, copper = low and low + left, copper + left
                else
                    low = nil
                end
                if not price then
                    count = nil
                elseif count then
                    if not count[price] then list[#list + 1] = price end
                    count[price] = (count[price] or 0) + n
                end
            end
            if not low or lost == false or lost and lost.low ~= low then
                lost = false
            else
                lost = { low = low, copper = math.max(copper, lost and lost.copper or copper) }
            end
            table.sort(list)
            for i, price in ipairs(list) do list[i] = price .. "x" .. (count and count[price] or 0) end
            local key = count and table.concat(list, " ")
            if not key or prices == false or prices and prices.key ~= key then
                prices = false
            else
                prices = { key = key, count = count }
            end
            alive = alive or lost or prices
        end
        result.ways = true
        return not alive   -- (Nothing is left that further ways could change.)
    end

    local function Next(i, p, n)
        steps = steps + 1
        if steps > limit then
            result.capped = true
            return true
        end
        if n == 0 then
            if not kinds[i + 1] then return Leaf() end
            return Next(i + 1, 1, kinds[i + 1].n)
        end
        local kind = kinds[i]
        local class = kind.fits[p]
        if not class then return false end
        local units, most = kind.units or 1, nil
        if class.single then
            most = math.min(n, class.left)
        elseif kind.back then
            most = not class.closed and units <= class.units and 1 or 0
        else
            most = math.min(n, math.floor(class.units / units))
        end
        for k = most, 0, -1 do
            local closed = class.closed
            used[i][p] = k
            if class.single then
                class.left = class.left - k
            else
                class.units, class.closed = class.units - k * units, closed or kind.back and k > 0
            end
            local stop = Next(i, p + 1, n - k)
            if class.single then
                class.left = class.left + k
            else
                class.units, class.closed = class.units + k * units, closed
            end
            used[i][p] = 0
            if stop then return true end
        end
        return false
    end
    Next(1, 1, kinds[1].n)

    result.steps = steps
    if result.ways and result.capped then
        -- (Whatever the other ways are, each end has a listing that fits it.)
        local count = {}
        for _, kind in ipairs(kinds) do
            local first = kind.fits[1].listing
            local price = first and PriceOf(first)
            for _, name in ipairs(FIGURES) do
                local value = Figure(kind.fits[1], name)
                for _, class in ipairs(kind.fits) do value = Figure(class, name) == value and value or nil end
                if value then
                    kind.known = kind.known or {}
                    kind.known[name] = value
                end
            end
            for _, class in ipairs(kind.fits) do price = class.listing and PriceOf(class.listing) == price and price or nil end
            if kind.back then
                if price and count then count[price] = (count[price] or 0) + kind.n else count = nil end
            end
        end
        result.prices = count
    elseif result.ways then
        result.backs = backs
        result.lost, result.prices = lost and lost.copper or nil, prices and prices.count or nil
        for i, kind in ipairs(kinds) do
            kind.class = told[i].class or nil
            for _, name in ipairs(FIGURES) do
                if told[i][name] then
                    kind.known = kind.known or {}
                    kind.known[name] = told[i][name]
                end
            end
        end
    end
    return result
end

-- How many auctions stand in the end of another one: an `ended` record and a mail from two
-- moments are two auctions, though they were put together as one. As many as there are at least,
-- for those that came back and those that sold.
local function Unseen(ends, opts, slack)
    local unseen = {}
    for _, how in ipairs({ "expired", "sold" }) do
        local words, moments, n = {}, {}, 0
        for _, e in ipairs(ends) do
            local moment = e.how == how and e.taken and MailMoment(e, opts, slack)
            if e.how == how and e.at then words[#words + 1] = e.at end
            if moment then moments[#moments + 1] = moment end
            if e.how == how and (e.at or moment) then n = n + 1 end
        end
        table.sort(words)
        table.sort(moments)
        local i, k, pairs = 1, 1, 0
        while words[i] and moments[k] do
            if words[i] <= moments[k] + slack and words[i] >= moments[k] - WAITS - slack then
                i, k, pairs = i + 1, k + 1, pairs + 1
            elseif words[i] < moments[k] then
                i = i + 1
            else
                k = k + 1
            end
        end
        unseen[how] = #words + #moments - pairs - n
    end
    return unseen.expired, unseen.sold
end

---------------------------------------------------------------------------
-- The ends without a listing
---------------------------------------------------------------------------
-- The kinds of ends and what fits them, in components of what can change places, the smallest first.
-- nil, "holes" | "capped" when that cannot be told.
local function Components(ends, all, classes, Missing, opts, slack)
    local looked = 0
    local function Find(facts, has)
        local first, last = math.min(facts.at or HUGE, facts.early or HUGE), math.max(facts.at or 0, facts.moment or 0)
        local low, high = 1, #classes + 1   -- (the first ones are those without a moment)
        while low < high do
            local mid = math.floor((low + high) / 2)
            if (classes[mid].listing.at or -1) < first - DAY - slack then low = mid + 1 else high = mid end
        end
        local function Try(class)
            looked = looked + 1
            if not has[class] and Fits(facts, class, slack) then has[class] = true end
        end
        for i = 1, #classes do
            if classes[i].listing.at or looked > FITS then break end
            Try(classes[i])
        end
        for i = low, #classes do
            local put = classes[i].listing.at
            if put and put > last + slack or looked > FITS then break end
            if put then Try(classes[i]) end
        end
    end
    -- The mails that can have changed places.
    local pools = {}
    local function Pool(how)
        local pool = pools[how]
        if not pool then
            pool = { has = {}, missing = false }
            pools[how] = pool
            for _, e in ipairs(all) do
                if e.how == how and e.either and e.taken then
                    local facts = MailFacts(e, opts, slack)
                    pool.missing = pool.missing or Missing(facts)
                    if not pool.missing then Find(facts, pool.has) end
                end
            end
        end
        return pool
    end
    -- (A sale can be the one another end tells of, kept apart only by what is assumed of the own list.)
    local apart = false
    for _, e in ipairs(all) do
        apart = apart or e.how == "sold" and e.either and not e.taken and not e.covered
    end

    local kinds, byKey = {}, {}
    for _, e in ipairs(ends) do
        local has = {}
        -- (A word and the money can be of two sales as long as the money tells no moment.)
        local alone = e.either or e.how == "sold" and e.at and e.taken and not MailMoment(e, opts, slack)
        if e.either and not (e.at or e.auction) then
            local pool = Pool(e.how)
            if pool.missing then return nil, "holes" end
            has = pool.has
        else
            local facts = alone and WordFacts(e) or AllFacts(e, opts, slack)
            if Missing(facts) then return nil, "holes" end
            Find(facts, has)
            if e.how == "sold" and e.at and e.taken and not alone then
                -- (Nor when the money fits a listing the word does not: that one can have sold unheard.)
                local paid = {}
                Find(MailFacts(e, opts, slack), paid)
                for class in pairs(paid) do alone = alone or not has[class] end
                if alone then
                    has, facts = {}, WordFacts(e)
                    if Missing(facts) then return nil, "holes" end
                    Find(facts, has)
                end
            end
        end
        if looked > FITS then return nil, "capped" end
        local fits, names, stack = {}, {}, false
        for class in pairs(has) do fits[#fits + 1] = class end
        table.sort(fits, function(a, b) return a.i < b.i end)
        for i, class in ipairs(fits) do names[i], stack = class.i, stack or not class.single end
        if #fits == 0 then return nil, "holes" end
        local units, deposit = nil, nil
        if stack and not alone then units, deposit = e.units, Num(e.deposit) end
        local loose = apart and e.either and e.how == "sold"
        if loose then fits[#fits + 1] = NONE end
        local key = table.concat({ IsBack(e) and "back" or "sold", tostring(units), tostring(deposit), tostring(loose),
            table.concat(names, " ") }, "|")
        local kind = byKey[key]
        if not kind then
            kind = { ends = {}, n = 0, back = IsBack(e), units = units, deposit = deposit, fits = fits, key = key }
            byKey[key], kinds[#kinds + 1] = kind, kind
        end
        kind.n = kind.n + 1
        kind.ends[kind.n] = e
    end

    -- Components: classes some kind fits both of are in one.
    local root = {}
    local function Root(class)
        while root[class] do class = root[class] end
        return class
    end
    for _, kind in ipairs(kinds) do
        for _, class in ipairs(kind.fits) do
            local a, b = Root(kind.fits[1]), Root(class)
            if class ~= NONE and a ~= b then root[b] = a end
        end
    end
    local components, of = {}, {}
    for _, kind in ipairs(kinds) do
        local at = Root(kind.fits[1])
        local component = of[at]
        if not component then
            component = { kinds = {}, size = 0, first = HUGE, back = false }
            of[at], components[#components + 1] = component, component
        end
        table.insert(component.kinds, kind)
        component.size, component.back = component.size + #kind.fits, component.back or kind.back
        component.first = math.min(component.first, kind.fits[1].i)
    end
    for _, component in ipairs(components) do
        table.sort(component.kinds, function(a, b)
            if #a.fits ~= #b.fits then return #a.fits < #b.fits end
            return a.key < b.key
        end)
    end
    table.sort(components, function(a, b)
        if a.size ~= b.size then return a.size < b.size end
        return a.first < b.first
    end)
    return components
end

local function TieTo(e, listing, closes)
    e.listing, e.sure = listing, "facts"
    listing.ends = listing.ends or {}
    listing.ends[#listing.ends + 1] = e
    if listing.units == 1 then e.units = 1 else L.Cover(listing) end
    if listing.units == 1 or IsBack(e) then closes[listing] = e end
end

---------------------------------------------------------------------------
-- One character's part of an item
---------------------------------------------------------------------------
-- The deposits lost without any tie, once every listing has ended: all of them less those that came
-- back with sales. nil when not all ended or one is not known.
local function BySums(listings, ends)
    local units, copper, single = 0, 0, true
    for _, listing in ipairs(listings) do
        single = single and listing.units == 1
        if not (listing.units and listing.deposit) then return nil end
        units, copper = units + listing.units, copper + listing.deposit
    end
    for _, e in ipairs(ends) do
        if not e.covered then
            local sold = not IsBack(e)
            if not e.units and not single and not (e.listing and e.listing.units == 1) then return nil end
            if sold and not (e.taken and Num(e.deposit)) or e.either and e.units ~= 1 then return nil end
            units, copper = units - (e.units or 1), copper - (sold and e.deposit or 0)
        end
    end
    return units == 0 and copper or nil
end

-- Whether a stack that sold can have done so in parts.
local function InParts(ends, closes)
    for _, e in ipairs(ends) do
        local listing = not IsBack(e) and e.units ~= 1 and (e.listing or NONE)
        if listing and listing.units ~= 1 and e.units ~= listing.units and not (closes[listing] and IsBack(closes[listing])) then
            return true
        end
    end
    return false
end

function L.TieByFacts(item, of, opts)
    local slack, limit = Num(opts.slack) or SLACK, Num(opts.steps) or STEPS
    local first = item.lost == nil
    local lost = item.lost or { copper = 0, unknown = 0, noFee = 0 }
    item.lost = lost
    local Missing, Lost = Holes(item, of, opts, slack)
    local looked = 0
    local function Alone(e) return not e.either and not Missing(MailFacts(e, opts, slack)) end
    -- (The mail of one with `either` is this stack's too when no other listing fits it: then it is
    -- only open which of its parts it is of.)
    local function Own(e, listing)
        local facts = MailFacts(e, opts, slack)
        if Missing(facts) then return false end
        for _, other in ipairs(e.either and of.listings or {}) do
            looked = looked + 1
            if looked > FITS then return false end
            if other ~= listing and Fits(facts, { listing = other, single = other.units == 1, units = other.units or HUGE,
                    low = other.deposit }, slack) then
                return false
            end
        end
        return true
    end
    -- Whether a sale without a listing can be a part of a stack whose returned mail can be another
    -- auction's: then not all of it need have come back.
    local function PartGone(listing)
        local open = false
        for _, e in ipairs(listing.ends) do
            open = open or IsBack(e) and (e.either or not e.taken or Missing(MailFacts(e, opts, slack)))
        end
        if not open then return false end
        local class = { listing = listing, units = listing.units or HUGE, low = listing.deposit }
        for _, e in ipairs(of.ends) do
            if not e.listing and not IsBack(e) then
                looked = looked + 1
                -- (By its word and by its mail, as these can be of two sales.)
                if looked > FITS or e.taken and Fits(MailFacts(e, opts, slack), class, slack)
                    or not e.taken and Fits(WordFacts(e), class, slack) then
                    return true
                end
            end
        end
        return false
    end

    local untied, back, count, priced = {}, 0, {}, true
    local deposits, unknown, about = 0, 0, false
    local listed, returned = {}, {}   -- of each `list` record: its listings, and how many came back | false
    for _, listing in ipairs(of.listings) do
        local record = listing.units == 1 and listing.record
        if record then listed[record] = (listed[record] or 0) + 1 end
    end
    local function Uneven(listing)
        local record = listing and listing.units == 1 and listing.record
        if not record then return false end
        local shares, uneven = Shared(record, listed[record])
        return uneven, shares ~= listed[record]
    end
    local function CameBack(listing, n)
        local record = listing.units == 1 and listing.record
        if record then returned[record] = n and returned[record] ~= false and (returned[record] or 0) + n end
    end
    local function Prices(price, n)
        if price then count[price] = (count[price] or 0) + n else priced = false end
    end

    ---- the fees, and at what price came back what has its number
    local hasStack = false
    for _, listing in ipairs(of.listings) do hasStack = hasStack or listing.units ~= 1 end
    local open, numbered = false, {}
    for _, e in ipairs(of.ends) do
        if IsBack(e) then
            back = back + 1
            lost.copper = lost.copper + (Num(e.fee) or 0)
            if e.how == "cancelled" and not Num(e.fee) then lost.noFee = lost.noFee + 1 end
        end
        local listing = e.listing
        if not listing then
            untied[#untied + 1] = e
            open = open or IsBack(e) and e.either and hasStack
        elseif IsBack(e) then
            Prices(PriceOf(listing), 1)
            numbered[#numbered + 1] = listing
        end
    end

    ---- the others
    local components, why, whole = {}, nil, true
    local backs, sales = Unseen(of.ends, opts, slack)
    if backs + sales > 0 then
        item.holes, components, why, whole = true, nil, "holes", false
        if backs > 0 then unknown, priced = unknown + backs, false end
    elseif #untied > 0 then
        if open then
            components, why = nil, "open"
        else
            components, why = Components(untied, of.ends, Classes(of, Alone, untied), Missing, opts, slack)
        end
        for _, component in ipairs(components or {}) do
            component.result = Search(component, limit)
            limit = math.max(limit - component.result.steps, 0)
            if component.result.capped then
                item.capped = true
                whole = whole and component.result.ways
            elseif not component.result.ways then
                -- (They cannot all have a listing: one is missing.)
                components, why = nil, "holes"
                break
            end
        end
    end
    if not components then
        item[why], whole = true, false
        for _, e in ipairs(untied) do
            if IsBack(e) then unknown, priced = unknown + 1, false end
        end
    end
    for _, component in ipairs(components or {}) do
        local result = component.result
        if result.lost then
            deposits = deposits + result.lost
            for class, n in pairs(result.backs) do CameBack(class.listing, n) end
        end
        if component.back then
            if result.prices then
                for price, n in pairs(result.prices) do Prices(price, n) end
            else
                priced = false
            end
        end
        -- (Those that came back first: `lost` counts the first shares of a row for them.)
        for _, isBack in ipairs({ true, false }) do
            for _, kind in ipairs(component.kinds) do
                if kind.back == isBack then
                    if isBack and not result.lost then
                        local deposit = kind.known and kind.known.deposit
                        if deposit then
                            deposits = deposits + kind.n * deposit
                            for _, class in ipairs(kind.fits) do about = about or Uneven(class.listing) end
                        else
                            unknown = unknown + kind.n
                        end
                    end
                    for _, e in ipairs(kind.ends) do
                        local class = kind.class
                        if class and class ~= NONE then
                            TieTo(e, class.single and table.remove(class.list, 1) or class.listing, of.closes)
                        elseif kind.known then
                            e.known = {}
                            for name, value in pairs(kind.known) do e.known[name] = value end
                        end
                    end
                end
            end
        end
    end

    ---- the deposits of what came back by its number (last: a part that sold can be tied by facts)
    for _, listing in ipairs(numbered) do
        local copper = listing.deposit
        if listing.units ~= 1 and copper then
            local rest = Rest(listing, Own)
            local known = rest.known and rest.units == 0
            if rest.odd or PartGone(listing) then known, whole = false, false end
            for _, other in ipairs(listing.ends) do
                -- (Its mail can be that of an auction no record tells of: neither way knows then.)
                if Lost(other.taken or HUGE, listing.at) then known, whole = false, false end
            end
            copper = known and copper - rest.deposit or nil
        end
        if copper then deposits = deposits + copper else unknown = unknown + 1 end
        if copper then CameBack(listing, 1) end
    end
    for record, n in pairs(returned) do
        local shares, uneven = Shared(record, listed[record])
        about = about or uneven and n ~= 0 and n ~= shares
    end

    ---- the two ways to know what was lost
    -- (Not when the money of a sale can be that of an auction no record tells of, or is not that of
    -- the listing it is tied to. Of a single item sold by its number only its equal fits.)
    local foreign = false   -- whether the sum can be a copper off for such a one
    for _, e in ipairs(of.ends) do
        if whole and e.how == "sold" and e.taken then
            local listing, deposit = e.listing, Num(e.deposit)
            local other = listing and listing.units == 1 and listing.deposit and deposit and math.abs(deposit - listing.deposit) > 1
            local missing = Missing(MailFacts(e, opts, slack))
            whole = not (other or (e.either or e.sure ~= "id" or listing.units ~= 1) and missing)
            foreign = foreign or missing and whole and (Uneven(listing) or deposit ~= listing.deposit)
        end
    end
    local sums = whole and BySums(of.listings, of.ends)
    -- (The shares are a copper off at most for each auction. Where they are exact they stay: the
    -- sum also has what a stack that sold in parts got back too little by rounding.)
    if sums and (unknown > 0 or math.abs(sums - deposits) <= #of.ends) then
        if back > 0 and (unknown > 0 or about) then
            deposits, unknown, about = sums, 0, foreign or InParts(of.ends, of.closes)
            for _, listing in ipairs(of.listings) do
                local uneven, partly = Uneven(listing)
                about = about or uneven and partly
            end
        end
    elseif sums then
        local apart = item.lostApart or { ties = 0, sums = 0 }
        apart.ties, apart.sums = apart.ties + deposits, apart.sums + sums
        item.lostApart = apart
    end
    lost.about = lost.about or about or nil
    lost.copper, lost.unknown = lost.copper + deposits, lost.unknown + unknown

    ---- the prices of all characters
    if not priced or not first and not item.backPrices then
        item.backPrices = nil
        return
    end
    for _, entry in ipairs(item.backPrices or {}) do Prices(entry[1], entry[2]) end
    item.backPrices = {}
    for price, n in pairs(count) do table.insert(item.backPrices, { price, n }) end
    table.sort(item.backPrices, function(a, b) return a[1] < b[1] end)
end
