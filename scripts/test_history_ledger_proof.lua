-- scripts/test_history_ledger_proof.lua
--
-- The ledger's ties without an auction number, held against brute force: small random worlds
-- whose truth is known, of which only some facts are recorded; every way of giving each end an
-- auction of its own that the records allow is tried by code of this file alone. The ledger may
-- show only what is true, and only what is the same in every such way; and what is lost in all of
-- them alike it must show. What was lost it must show to the copper, unless it says `about`; and
-- it may not say that where all that was paid and all that came back is on record.
--
-- What is NOT looked at apart from the ledger, as it is taken from what the ledger built:
--   - the ends themselves: which records are one end (e.records), its `sure` = "id" and `either`;
--   - what follows from those two is a rule written here a second time, not a finding: an end with
--     `either` is judged by its word alone, or by every mail of such an end; so is a sale whose
--     money tells no moment or fits an auction the word does not, by its word; and a post can be missing by the rules in CanMiss.
-- An end put together wrongly shows only where a figure told of it is not true. About half of the
-- worlds have no constants for the mails, as the addon has none until they are seen in game.
--
-- Run from the addon root:  lua5.1 scripts/test_history_ledger_proof.lua [seed] [worlds] [only this world]

package.path = "./?.lua;" .. package.path
local T = require("scripts.lib.check").new()

local addon = {}
assert(loadfile("Modules/History/Ledger.lua"))("LazyProf", addon)
assert(loadfile("Modules/History/LedgerTies.lua"))("LazyProf", addon)
local L = addon.HistoryLedger

local SEED, WORLDS = tonumber(arg and arg[1]) or 20261225, tonumber(arg and arg[2]) or 3000
local HOUR, DAY = 3600, 24 * 3600
local T0, NOW = 100 * DAY, 110 * DAY
local LIFE, DELAY, SLACK = 30 * DAY, HOUR, 900
local LASTS = { 2 * HOUR, 8 * HOUR, 24 * HOUR }
local random = math.random
local function Chance(percent) return random(100) <= percent end
local function Pick(list) return list[random(#list)] end

---------------------------------------------------------------------------
-- Worlds
---------------------------------------------------------------------------
-- An auction as it was = { char, item, at, units, price, bid, deposit (its true share), over, group }.
-- Records carry `truth`, the auction they are of (a field the ledger does not know).
local nextId
local function World()
    local world = { records = {}, auctions = {}, opts = { house = "h", now = NOW, slack = SLACK, steps = 20000 } }
    local opts = world.opts
    if Chance(12) then opts.steps = random(60) end   -- (too few: what is told then must be true as well)
    if Chance(50) then opts.mailLife, opts.moneyDelay = LIFE, DELAY end
    opts.since = {}
    local function Add(record, auction)
        record.house, record.truth = "h", auction
        world.records[#world.records + 1] = record
    end
    local loose = Chance(55)            -- numbers are rare in it
    local hides = Chance(25)            -- posts are lost in it
    local chars, items = random(10) > 8 and 3 or random(10) > 7 and 2 or 1, Chance(20) and 2 or 1
    for c = 1, chars do
        local char = "P" .. c
        if Chance(94) then opts.since[char] = Chance(90) and T0 - 20 * DAY or T0 + random(20) * HOUR end
        for item = 1, items do
            local stacks = item == 2 or chars == 1 and items == 1 and Chance(12)
            local id = stacks and 200 or 100
            local prices, left = {}, random(6)
            for i = 1, random(3) do prices[i] = 1000 * (10 + 2 * i) end
            local spread = Pick({ 1, 6, 40 })
            if Chance(12) then
                -- One of before recording, whose mail lay there until now.
                nextId = nextId + 1
                local n, price = stacks and 10 * random(4) or 1, Pick(prices)
                if stacks then price = price / 1000 end
                local deposit, how = stacks and Pick({ 20, 60 }) or Pick({ 60, 100, 61, 33, 34 }), Pick({ "sold", "sold", "expired" })
                local auction = { char = char, item = id, at = T0 - 21 * DAY, units = n, price = price, duration = 3, deposit = deposit,
                    over = T0 - 20 * DAY, id = nextId, ended = {} }
                auction.ended[1] = { how = how, at = T0 - 20 * DAY, units = n, auction = auction }
                world.auctions[#world.auctions + 1] = auction
                local taken = T0 + random(60) * HOUR
                local sold = how == "sold"
                Add({ kind = how, char = char, time = taken, item = id, units = n, price = sold and n * price or nil, cut = sold and 0 or nil,
                    deposit = sold and deposit or nil, received = sold and n * price or nil,
                    daysLeft = (LIFE - (taken - T0 + 20 * DAY - (sold and DELAY or 0))) / DAY }, auction)
            end
            while left > 0 do
                local n = stacks and 1 or Chance(35) and math.min(left, random(4)) or 1
                left = left - n
                local units = stacks and 20 * random(3) or 1
                local price = Pick(prices)
                if stacks then price = price / 1000 end
                local bid = Chance(20) and price - (stacks and 2 or 3000) or nil
                local at, duration = T0 + random(0, 2 * spread) * HOUR / 2, random(3)
                local total = n * Pick({ 60, 60, 100 }) + (n > 1 and Chance(25) and random(n - 1) or 0)
                local record = { kind = "list", time = at, char = char, item = id, units = stacks and units or n, posted = stacks and units or n,
                    several = not stacks, price = price, bid = bid, duration = duration, deposit = total }
                local hidden = hides and Chance(35)
                local numbered, ids = not (loose and Chance(80) or Chance(15)), {}
                local extra = total % n
                for i = 1, n do
                    nextId = nextId + 1
                    ids[#ids + 1] = nextId
                    local auction = { char = char, item = id, at = at, units = units, price = price, bid = bid, duration = duration,
                        deposit = math.floor(total / n), over = at + LASTS[duration], id = nextId, record = not hidden and record or nil, ended = {} }
                    -- (Which auctions of a row carry what does not divide is not known.)
                    if random(n - i + 1) <= extra then auction.deposit, extra = auction.deposit + 1, extra - 1 end
                    world.auctions[#world.auctions + 1] = auction

                    ---- how it ended, in parts if it is a stack
                    local open, from = units, at
                    local function Moment() return from + (auction.over - from) * random(0, 8) / 8 end
                    local function End(how, moment, count, sum, deposit)
                        local part = { how = how, at = moment, units = count, auction = auction }
                        auction.ended[#auction.ended + 1] = part
                        local word = Chance(how == "cancelled" and 90 or numbered and 65 or 35)
                        if word then
                            local ended = { kind = "ended", char = char, time = moment, item = id }
                            if how == "sold" then ended.via, ended.notice = "notice", 4 end
                            if how == "expired" then ended.via, ended.notice = "notice", 5 end
                            if how == "cancelled" then ended.via, ended.fee = "cancel", Chance(80) and Pick({ 0, 0, 35 }) or nil end
                            if numbered and Chance(85) or Chance(5) then ended.auction = auction.id end
                            Add(ended, auction)
                        end
                        if Chance(word and 80 or 97) then
                            local sent = moment + (how == "sold" and DELAY or 0) + random(-300, 300)
                            local taken = math.max(moment, sent) + Pick({ 60, HOUR, 5 * HOUR, 30 * HOUR })
                            Add({ kind = how, char = char, time = taken, item = id, units = count, daysLeft = (LIFE - (taken - sent)) / DAY,
                                price = sum, cut = sum and 0, deposit = deposit, received = sum }, auction)
                        end
                    end
                    local fate = random(10)
                    while fate <= 5 and open > 0 do
                        local count = stacks and Chance(60) and math.min(open, 10 * random(4)) or open
                        local each = bid and Chance(40) and bid or price
                        from = Moment()
                        End("sold", from, count, each * count, stacks and math.floor(auction.deposit * count / units) or auction.deposit)
                        open = open - count
                        if Chance(50) then fate = random(10) end
                    end
                    if open > 0 and fate >= 6 and fate <= 9 then
                        if fate <= 7 then
                            End("cancelled", Moment(), open)
                        else
                            End("expired", Chance(20) and Moment() or auction.over, open)
                        end
                    end
                end
                if hidden then
                    -- A post no record tells of: said, or from before all was recorded.
                    if Chance(60) or not opts.since[char] then
                        Add({ kind = "unlisted", char = char, time = at + random(0, 60), item = Chance(50) and id or nil, why = "answer" })
                    elseif Chance(70) then
                        opts.since[char] = math.max(opts.since[char], at + 1)
                    else
                        opts.oldest = math.max(opts.oldest or 0, at + 1)
                    end
                else
                    if numbered then record.auction, record.auctions = ids[1], ids end
                    Add(record)
                end
            end
        end
    end
    ---- lists of his own auctions, of those with a number and of some lost ones
    for _ = 1, Chance(25) and random(2) or 0 do
        local char, time = "P" .. random(chars), T0 + random(60) * HOUR
        local owned = { kind = "owned", char = char, time = time, up = {}, sold = {}, other = {}, unread = 1 }
        for _, auction in ipairs(world.auctions) do
            local last = auction.ended[#auction.ended]
            local gone = last and (last.how ~= "sold" or auction.units == 1) and last.at or auction.over
            local known = auction.record and auction.record.auction
            if auction.char == char and auction.units == 1 and auction.at <= time and gone > time and (known or not auction.record and Chance(50)) then
                owned.up[auction.id] = auction.over - time
                auction.active = math.max(auction.active or 0, time)
                if not known then
                    owned.other[#owned.other + 1] = { auction = auction.id, item = auction.item, units = 1, buyout = auction.price,
                        bid = auction.bid, status = "active" }
                    auction.shown = true
                end
            end
        end
        Add(owned)
    end
    Add({ kind = "craft", char = "P1", time = T0 - 30 * DAY, item = 100, units = 1 })
    Add({ kind = "craft", char = "P1", time = T0 - 30 * DAY, item = 200, units = 20 })
    for i = #world.records, 2, -1 do
        local j = random(i)
        world.records[i], world.records[j] = world.records[j], world.records[i]
    end
    return world
end

---------------------------------------------------------------------------
-- Every way the records allow
---------------------------------------------------------------------------
-- What the records of an end say; word, mail: only what one of them says.
local function FactsOf(e, opts)
    local facts = { how = e.how }
    for _, record in ipairs(e.records) do
        if record.kind == "ended" then
            facts.word, facts.id = record.time, record.auction or facts.id
            facts.fee, facts.truth = record.fee, record.truth
        else
            facts.mail, facts.taken, facts.units, facts.sum, facts.back = record, record.time, record.units, record.price, record.deposit
            facts.mailTruth = record.truth
            if opts.mailLife and opts.moneyDelay and record.kind ~= "cancelled" then
                facts.moment = record.time - (LIFE - record.daysLeft * DAY) - (record.kind == "sold" and DELAY or 0)
            end
        end
    end
    facts.truth = facts.truth or facts.mailTruth
    return facts
end

-- Whether a post can be missing that this end was of (design: when nothing says the records are whole).
-- (Of one with `either`: by its word alone, without one by every mail that can be its own.)
local function CanMiss(facts, world, char, item)
    local opts = world.opts
    local early, late
    for _, moment in pairs({ facts.word, facts.moment }) do
        early, late = math.min(early or moment, moment), math.max(late or moment, moment)
    end
    local start = early and early - DAY - SLACK
    if not (opts.since[char] and start) or start < opts.since[char] or opts.oldest and start < opts.oldest then return true end
    for _, record in ipairs(world.records) do
        if record.kind == "unlisted" and record.char == char and (record.item == nil or record.item == item)
            and record.time >= start and record.time <= late + SLACK then
            return true
        end
    end
    return false
end

local function Can(facts, auction)
    local shown = auction.record == nil        -- only an own list tells of it: not when it was put up
    local start, over = not shown and auction.at, not shown and auction.over + SLACK
    if start then
        if facts.word and (facts.word < start or facts.word > over) then return false end
        if facts.moment and (facts.moment < start - SLACK or facts.moment > over) then return false end
        if facts.taken and facts.taken < start then return false end
    end
    if facts.id and (shown or auction.record.auction) and facts.id ~= auction.id then return false end
    if auction.active and (auction.units == 1 or facts.how ~= "sold") then
        if facts.word and facts.word < auction.active - SLACK or facts.moment and facts.moment < auction.active - SLACK then return false end
        if facts.taken and facts.taken <= auction.active then return false end
    end
    if auction.units == 1 and facts.units and facts.units ~= 1 then return false end
    if facts.how == "sold" and facts.sum then
        local each = facts.sum / facts.units
        if each ~= auction.price and not (auction.bid and each >= auction.bid and each <= auction.price) then return false end
        if not shown and facts.back > auction.deposit + 1 then return false end
        if not shown and facts.units == auction.units and math.abs(facts.back - auction.deposit) > 1 then return false end
    end
    return true
end

-- Whether the mails that can have changed places have a place in this way: each an auction of its
-- own, of an end of their kind that is `either`, or one without an end. (Money that tells no
-- moment needs none: it can be of a time before anything was recorded.)
local function MailsFit(ends, auctions, way)
    local mails, places, of = {}, {}, {}
    for i, one in ipairs(ends) do
        local at = of[way[i]] or {}
        of[way[i]] = at
        if one.e.either then at[one.e.how], at.any = true, true end
    end
    for i, one in ipairs(ends) do
        if one.e.either and one.facts.mail then
            local mail = {}
            for name, value in pairs(one.facts) do mail[name] = value end
            mail.word, mail.id = nil, nil
            mails[#mails + 1] = mail
        end
    end
    local function Place(i)
        local mail = mails[i]
        if not mail then return true end
        for _, auction in ipairs(auctions) do
            local e = of[auction]
            if (auction.units > 1 or not places[auction]) and (not e or e[mail.how] or auction.units > 1 and e.any) and Can(mail, auction) then
                places[auction] = true
                if Place(i + 1) then return true end
                places[auction] = nil
            end
        end
        return false
    end
    return Place(1)
end

-- Whether more came back with the parts of a stack than was paid for it.
local function TooMuch(ends, way)
    local paid = {}
    for i, one in ipairs(ends) do
        local auction = way[i]
        if auction.units > 1 and auction.record and one.facts.back and not one.e.either and not one.alone then
            paid[auction] = (paid[auction] or 0) + one.facts.back - 1
            if paid[auction] > auction.deposit then return true end
        end
    end
end

-- Calls leaf(way) for every way; way[i] = the auction end i has. Gives how many there are.
-- Stops at MOST of them (then: n, true): what differs among those differs, what is the same may not be.
-- whole: whether every auction is among them (else a mail can be of one that is not).
local MOST = 5000
local function Ways(ends, auctions, whole, leaf)
    local open, closed, way, n = {}, {}, {}, 0
    -- (Ends of which only a mail is known that can be another's are alike: one order of them is
    -- enough. What one of them is told holds for all, see `seen` below.)
    local place = {}
    for i, one in ipairs(ends) do
        if one.alike then
            for k = i - 1, 1, -1 do
                if ends[k].alike == one.alike then one.before = k break end
            end
        end
    end
    for _, auction in ipairs(auctions) do open[auction] = auction.units end
    local tries, stop = 0, false
    local function Next(i)
        tries = tries + 1
        stop = stop or n >= MOST or tries > 20 * MOST
        if stop then return end
        local e = ends[i]
        if not e then
            if whole and not MailsFit(ends, auctions, way) or TooMuch(ends, way) then return end
            n = n + 1
            leaf(way)
            return
        end
        for k, auction in ipairs(auctions) do
            -- (Of a row untouched so far one is like the other.)
            local last = auctions[k - 1]
            local like = last and last.record and last.record == auction.record and last.units == 1 and last.deposit == auction.deposit
                and not auction.record.auction and open[last] == 1 and open[auction] == 1 and last.active == auction.active
            -- (With mails that can have changed places: the fewest units of one that fits.)
            local units
            -- (Nor one no record tells of: where such a one can be, only numbers are judged.)
            for _, facts in ipairs((auction.record or e.fixed == auction) and e.can or {}) do
                local n = auction.units == 1 and 1 or not e.foreign and facts.units or 1
                if e.fixed == auction or not e.fixed and Can(facts, auction) and n <= open[auction] then units = math.min(units or n, n) end
            end
            if e.before and k <= place[e.before] then units = nil end
            if units and not like and open[auction] >= units and not (e.back and closed[auction]) then
                open[auction] = open[auction] - units
                local was = closed[auction]
                closed[auction] = was or e.back
                way[i], place[i] = auction, k
                Next(i + 1)
                open[auction], closed[auction] = open[auction] + units, was
            end
        end
    end
    Next(1)
    return n, stop
end

-- What a way tells: the deposits lost (nil: not known), and the prices of what came back.
local function LostOf(ends, way)
    local lost, prices = 0, {}
    for i, e in ipairs(ends) do
        if e.back then
            local auction = way[i]
            prices[#prices + 1] = auction.price
            local left, units = auction.record and auction.deposit, auction.units
            if auction.units > 1 then
                for k, other in ipairs(ends) do
                    if way[k] == auction then
                        if not other.facts.mail or other.alone or other.foreign then left = nil end
                        units = units - (other.facts.units or 0)
                        if left and not other.back then left = left - other.facts.back end
                    end
                end
                if units ~= 0 then left = nil end
            end
            lost = lost and left and lost + left
        end
    end
    table.sort(prices)
    return lost, table.concat(prices, " ")
end

---------------------------------------------------------------------------
-- A world held against its ledger
---------------------------------------------------------------------------
local count = { items = 0, ends = 0, facts = 0, holes = 0, capped = 0, told = 0, known = 0, about = 0, ways = 0, silent = 0, many = 0, taken = 0 }
local wrong = {}
local function Fail(world, what, detail)
    wrong[what] = wrong[what] or { n = 0 }
    wrong[what].n = wrong[what].n + 1
    wrong[what].first = wrong[what].first or "world " .. world.number .. " " .. tostring(detail)
end
local OFF = 1.5     -- a share of a row can be a copper off: between two ways, and where `about` is said

local function PricesOf(item)
    local list = {}
    for _, entry in ipairs(item.backPrices) do
        for _ = 1, entry[2] do list[#list + 1] = entry[1] end
    end
    return table.concat(list, " ")
end

local FIGURES = { "price", "bid", "at", "duration", "deposit" }
local function Of(auction, name)
    if name == "deposit" and auction.units > 1 then return nil end
    if not auction.record and (name == "at" or name == "duration" or name == "deposit") then return nil end
    return auction[name]
end
local function Equal(name, a, b)
    return a == b or name == "deposit" and a and b and math.abs(a - b) <= 1
end

-- What of its deposit was lost with an auction that came back.
local function LeftOf(auction)
    local left = auction.deposit
    for _, part in ipairs(auction.ended) do
        if part.how == "sold" and auction.units > 1 then left = left - math.floor(auction.deposit * part.units / auction.units) end
    end
    return left
end

-- Whether all that was paid for an item and all that came back is on record, and all is over.
-- (Of one character, or of all.)
-- foreign[e] = "stack" | "single": a sale whose mail can be that of an auction no record tells of. Of a
-- stack nothing is known then; of a single item (copper = true: no matter) all but a copper is.
local function SumsKnown(world, item, foreign, char, copper)
    local units = 0
    for _, auction in ipairs(world.auctions) do
        if auction.item == item.id and (not char or auction.char == char) then
            if not auction.record then return false end
            units = units + auction.units
        end
    end
    for _, e in ipairs(item.ends) do
        if not char or e.char == char then
            if not e.taken and (e.how == "sold" or item.id == 200) then return false end
            if foreign[e] == "stack" or foreign[e] and not copper then return false end
            units = units - (e.units or 1)
        end
    end
    return units == 0
end

local function Check(world, item)
    count.items = count.items + 1
    local groups, order = {}, {}
    for _, e in ipairs(item.ends) do
        if not groups[e.char] then
            groups[e.char] = {}
            order[#order + 1] = e.char
        end
        local one = { e = e, facts = FactsOf(e, world.opts), back = e.how ~= "sold" }
        table.insert(groups[e.char], one)
        if e.sure == "facts" then count.facts = count.facts + 1 end
        count.ends = count.ends + 1
    end
    local trueLost, truePrices, tolerance, all, hole, either, stack = 0, {}, 0, true, false, false, false
    local sameLost, samePrices, loose = 0, {}, 0
    local foreigners, parts, backOpen, saleOpen = {}, false, false, false
    -- (What a stack got back in parts can be a copper too little by rounding, sold whole or not.)
    for _, e in ipairs(item.ends) do parts = parts or item.id == 200 and e.how == "sold" end
    local mixed, vague, spread, many, taken, exact = false, false, 0, false, false, true
    for _, char in ipairs(order) do
        local ends, auctions, miss = groups[char], {}, false
        for _, auction in ipairs(world.auctions) do
            if auction.char == char and auction.item == item.id and (auction.record or auction.shown) then auctions[#auctions + 1] = auction end
            stack = stack or auction.item == item.id and auction.units > 1
            -- (The ledger cannot know that the larger share of a row was elsewhere.)
            local record = auction.item == item.id and auction.record
            exact = exact and not (record and record.several and record.deposit % record.units ~= 0)
        end
        local backs = false
        -- (A number proves the word; the mail beside it can be that of an auction no record tells of.)
        local function Foreign(one)
            local mail = {}
            for name, value in pairs(one.facts) do mail[name] = value end
            mail.word = nil
            return one.facts.mail and CanMiss(mail, world, char, item.id)
        end
        for _, one in ipairs(ends) do
            local facts, e = one.facts, one.e
            backs = backs or one.back
            if e.sure == "id" then
                for _, auction in ipairs(auctions) do if auction.id == e.auction then one.fixed = auction end end
                local foreign = Foreign(one)
                one.foreign = foreign and not one.back
                backOpen = backOpen or foreign and one.back
                if one.foreign then foreigners[e] = item.id == 200 and "stack" or "single" end
                if one.fixed ~= facts.truth then Fail(world, "a tie by number is right", "") end
                -- (The number itself can stand at another listing: an own list shows an auction whose
                -- post was lost, and a like row without numbers takes it.)
                if one.fixed and e.listing.record ~= one.fixed.record then taken = true end
            else
                if one.back then loose = loose + 1 else saleOpen = true end
            end
            one.can = { facts }
            if e.either then
                either = true
                if facts.word or facts.id then
                    one.can = { { how = e.how, word = facts.word, id = facts.id } }
                else
                    if not e.listing or e.listing.units == 1 then one.alike = item.id == 100 and e.how or nil end
                    one.can = {}
                    for _, other in ipairs(ends) do
                        if other.e.either and other.e.how == e.how and other.facts.mail then
                            local mail = {}
                            for name, value in pairs(other.facts) do mail[name] = value end
                            mail.word, mail.id = nil, nil
                            one.can[#one.can + 1] = mail
                        end
                    end
                end
            end
            -- (The money tells no moment: it can be that of another sale than the word.)
            one.alone = not e.either and e.sure ~= "id" and e.how == "sold" and facts.word and facts.mail and not facts.moment
            if not e.either and e.sure ~= "id" and e.how == "sold" and facts.word and facts.moment then
                -- (Nor when it fits an auction the word does not.)
                local mail = {}
                for name, value in pairs(facts) do mail[name] = value end
                mail.word, mail.id = nil, nil
                for _, auction in ipairs(auctions) do
                    -- (Less what its ends by number have of it: a unit each at least.)
                    local left = auction.units
                    for _, other in ipairs(ends) do
                        if other.e.sure == "id" and other.e.auction == auction.id then
                            left = left - (not other.e.either and not Foreign(other) and other.facts.units or 1)
                        end
                    end
                    one.alone = one.alone or left >= facts.units and Can(mail, auction) and not Can(facts, auction)
                end
            end
            parts = parts or one.alone     -- (nor is it known then what that sale gave back)
            if one.alone then
                one.can = { { how = e.how, word = facts.word, id = facts.id } }
            end
            for _, can in ipairs(e.sure == "id" and {} or one.can) do miss = miss or CanMiss(can, world, char, item.id) end
            tolerance = tolerance + 1     -- (every share can be a copper off, those of the sales too)
            if one.back then
                trueLost, sameLost = trueLost + (facts.fee or 0), sameLost and sameLost + (facts.fee or 0)
            end
            -- (A word and a mail of two auctions, or of two parts of one stack, in one end.)
            mixed = mixed or facts.mailTruth ~= nil and facts.truth ~= facts.mailTruth and not e.either
                or facts.word ~= nil and facts.moment ~= nil and math.abs(facts.word - facts.moment) > SLACK
        end
        -- What an end is in truth: what its mail is of (`word`: or its word, when these are of two
        -- auctions and nothing told the ledger). One with `either` is what its word is of; with
        -- only a mail it is one of those whose mails can have changed places and that no word is of.
        local pools = {}
        for _, one in ipairs(ends) do
            local how = one.e.how
            one.truths = { one.facts.mailTruth or one.facts.truth }
            if one.fixed or one.e.either and one.facts.word then
                one.truths = { one.facts.truth }
            elseif one.e.either then
                if not pools[how] then
                    local pool, taken = { ends = 0 }, {}
                    pools[how] = pool
                    for _, other in ipairs(ends) do
                        if other.e.how == how and other.facts.word then taken[other.facts.truth] = true end
                    end
                    for _, other in ipairs(ends) do
                        local auction = other.facts.mailTruth
                        if other.e.either and other.e.how == how and auction and not taken[auction] then
                            pool[#pool + 1], taken[auction] = auction, true
                        end
                    end
                end
                one.truths = pools[how]
                pools[how].ends = pools[how].ends + 1
            end
            if one.back and #one.truths == 1 then
                trueLost = trueLost + LeftOf(one.truths[1])
                truePrices[#truePrices + 1] = one.truths[1].price
            end
        end
        -- (There can be more of them than ends: a word and a mail of two auctions make one end. What
        -- is told must then be so whichever they are.)
        for how, pool in pairs(pools) do
            if how ~= "sold" and #pool > 1 then
                local lefts, prices = {}, {}
                for i, auction in ipairs(pool) do lefts[i], prices[i] = LeftOf(auction), auction.price end
                table.sort(lefts)
                table.sort(prices)
                local n = math.min(pool.ends, #pool)
                for i = 1, n do
                    trueLost, truePrices[#truePrices + 1] = trueLost + lefts[i], prices[i]
                    spread = spread + lefts[#lefts - n + i] - lefts[i]
                    if prices[#prices - n + i] ~= prices[i] then vague = true end
                end
            end
        end
        hole = hole or miss
        ---- every way
        -- (Where a post can be missing only what has its number is sure; one without may be of any.)
        local lost, prices, seen, first, judged = nil, nil, {}, true, ends
        local function OnlyNumbers()
            local open = false
            judged = {}
            for _, one in ipairs(ends) do
                if one.fixed then judged[#judged + 1] = one else open = open or one.back end
            end
            if open then judged = {} sameLost, samePrices = nil, nil end
        end
        if miss then OnlyNumbers() end
        local none = false
        local function Leaf(way)
            local sum, list = LostOf(judged, way)
            if first then
                lost, prices = sum, list
            else
                if sum ~= lost then exact = false end
                lost = lost and sum and math.abs(sum - lost) <= #ends * OFF and lost or nil
                prices = prices == list and prices or nil
            end
            for i = 1, (miss or none) and 0 or #ends do
                local told = seen[ends[i].alike or i]
                if not told then
                    told = {}
                    seen[ends[i].alike or i] = told
                    for _, name in ipairs(FIGURES) do told[name] = { Of(way[i], name) } end
                end
                for _, name in ipairs(FIGURES) do
                    if not Equal(name, told[name][1], Of(way[i], name)) then told[name].differs = true end
                end
            end
            first = false
        end
        local n, stopped = Ways(judged, auctions, not miss, Leaf)
        if n == 0 and not miss and not stopped then
            -- (A mail has no place. What rests on the words is sure still; when these have none
            -- either, only what has its number.)
            n, stopped = Ways(judged, auctions, false, Leaf)
            if n == 0 then
                none = true
                OnlyNumbers()
                Ways(judged, auctions, false, Leaf)
            end
        end
        count.ways = count.ways + n
        many = many or stopped
        if not miss and not stopped and n == 0 and not either and not mixed then Fail(world, "what was is among the ways", char) end
        for i, one in ipairs(ends) do
            local e = one.e
            local shown = e.sure == "facts" and e.listing or not e.listing and e.known
            if e.sure == "facts" and e.known then Fail(world, "a tie or single figures, not both", char) end
            if shown and miss then Fail(world, "nothing is told of an end where a post can be missing", char) end
            if shown and none then Fail(world, "what is told has a way", char) end
            local truths = one.truths
            if shown and one.facts.word and not e.either and one.facts.truth ~= one.facts.mailTruth then
                local same = true
                for _, name in ipairs(one.alone and {} or FIGURES) do same = same and (not shown[name] or Equal(name, shown[name], Of(one.facts.truth, name))) end
                if same then truths = { one.facts.truth } end
            end
            for _, name in ipairs(FIGURES) do
                local value = shown and shown[name]
                if name == "deposit" and shown and shown.units and shown.units > 1 then value = nil end
                if value and shown then
                    for _, auction in ipairs(truths) do
                        if not Equal(name, value, Of(auction, name)) then Fail(world, "an end's " .. name .. " is true", char) end
                    end
                    if not miss and n > 0 and seen[one.alike or i][name].differs then Fail(world, "an end's " .. name .. " is the same in every way", char) end
                end
            end
        end
        if not lost and not first and SumsKnown(world, item, foreigners, char, true) then
            exact = false     -- (all paid less all that came back needs no tie)
        elseif not lost and not first then sameLost = nil else sameLost = sameLost and sameLost + (lost or 0) end
        if not prices and not first then
            samePrices = nil
        elseif samePrices then
            for price in (prices or ""):gmatch("%S+") do samePrices[#samePrices + 1] = tonumber(price) end
        end
    end
    table.sort(truePrices)
    if samePrices then table.sort(samePrices) end

    ---- the totals
    local lost = item.lost
    if item.capped then count.capped = count.capped + 1 end
    if taken then count.taken = count.taken + 1 end
    if many then count.many = count.many + 1 end
    if hole then count.holes = count.holes + 1 end
    if hole and loose > 0 and not item.holes and not item.open then Fail(world, "a hole is said", "") end
    if item.lostApart then Fail(world, "both ways to what was lost agree", item.lostApart.ties .. " and " .. item.lostApart.sums) end
    if lost.unknown == 0 then
        count.told = count.told + 1
        local off = lost.about and tolerance * OFF or 0
        if lost.about then count.about = count.about + 1 end
        if not taken and (lost.copper < trueLost - off or lost.copper > trueLost + spread + off or spread > tolerance) then
            Fail(world, "what was lost is true", lost.copper .. ", is " .. trueLost .. " to " .. trueLost + spread)
        end
        -- (A number can stand at another listing: what is lost is that one's then.)
        if not sameLost and not taken then Fail(world, "what was lost is the same in every way", lost.copper) end
    elseif not taken and lost.copper > trueLost + spread + (lost.about and tolerance * OFF or 0) then
        Fail(world, "no more is lost than was", lost.copper .. ", is " .. trueLost)
    end
    if lost.about and SumsKnown(world, item, foreigners) and not parts and not item.capped and not hole and not either and not mixed then
        Fail(world, "about is not said where the sums are known", lost.copper)
    end
    if item.backPrices then
        if vague or not taken and PricesOf(item) ~= table.concat(truePrices, " ") then Fail(world, "the prices are true", PricesOf(item) .. ", are " .. table.concat(truePrices, " ")) end
        if not samePrices and loose > 0 then Fail(world, "the prices are the same in every way", PricesOf(item)) end
    end
    ---- and nothing is held back
    if not hole and not either and not mixed and not many and not item.capped then
        if sameLost and exact then     -- (to the copper: shares of two rows can be one apart)
            count.known = count.known + 1
            if lost.unknown > 0 then
                -- (Of a stack that came back a part can then be another auction's.)
                -- (Or one whose returned mail can be another's, when a sale has no number.)
                local lostPost = backOpen and saleOpen
                for _, char in ipairs(order) do lostPost = lostPost or not world.opts.since[char] end
                -- (Or was made when not all was recorded yet.)
                for _, record in ipairs(world.records) do
                    local since = record.kind == "list" and record.item == item.id and world.opts.since[record.char]
                    lostPost = lostPost or record.kind == "unlisted" or since and record.time < since
                end
                if not (stack and lostPost) then Fail(world, "what was lost is told when every way gives it", sameLost) end
            end
        end
        if samePrices and not item.backPrices then Fail(world, "the prices are told when every way gives them", table.concat(samePrices, " ")) end
    elseif sameLost and lost.unknown > 0 then
        count.silent = count.silent + 1
    end
end

-- All a ledger tells of an item, as text, whatever the order of its records was.
local function Text(item)
    local lines = {}
    for _, e in ipairs(item.ends) do
        local line = { e.how, tostring(e.at), tostring(e.taken), tostring(e.units), tostring(e.price), tostring(e.sure), tostring(e.either) }
        for _, name in ipairs(FIGURES) do line[#line + 1] = tostring((e.listing or e.known or {})[name]) end
        lines[#lines + 1] = table.concat(line, " ")
    end
    table.sort(lines)
    lines[#lines + 1] = table.concat({ item.lost.copper, item.lost.unknown, item.lost.noFee, tostring(item.lost.about), item.backPrices and PricesOf(item) or "nil",
        tostring(item.holes), tostring(item.open), tostring(item.capped) }, " ")
    return table.concat(lines, "\n")
end

math.randomseed(SEED)
local from, slowest = os.clock(), 0
local only = tonumber(arg and arg[3])
for number = 1, WORLDS do
    nextId = 0
    local world = World()
    world.number = number
    local start = os.clock()
    local ledger = L.Build(world.records, world.opts)
    slowest = math.max(slowest, os.clock() - start)
    if not only or only == number then
        for _, id in ipairs(ledger.ids) do Check(world, ledger.items[id]) end
        if only then ONLY, LEDGER = world, ledger end     -- (to look at it by hand)
    end
    local other, n = {}, #world.records
    for i, record in ipairs(world.records) do other[(i * 7919) % n + 1] = record end
    local whole = true
    for i = 1, n do whole = whole and other[i] ~= nil end
    if not whole then for i = 1, n do other[i] = world.records[n + 1 - i] end end
    local again = L.Build(other, world.opts)
    for _, id in ipairs(ledger.ids) do
        if Text(ledger.items[id]) ~= Text(again.items[id]) then Fail(world, "the order of the records changes nothing", id) end
    end
end

local head = "seed " .. SEED .. ", " .. WORLDS .. " worlds: "
print(string.format("%s%d items, %d ends, %d tied by facts, %d ways looked at, %.1f s (slowest ledger %.0f ms)", head, count.items,
    count.ends, count.facts, count.ways, os.clock() - from, 1000 * slowest))
print(string.format("lost told %d times, by every way %d times in worlds without a hole; %d with a hole; %d capped; %d kept silent for `either`; %d about",
    count.told, count.known, count.holes, count.capped, count.silent, count.about))
print(string.format("%d items with more ways than are looked at; %d with a number at a listing that is not its own",
    count.many, count.taken))
for _, what in ipairs({ "a tie by number is right", "what was is among the ways", "a tie or single figures, not both",
    "nothing is told of an end where a post can be missing", "what is told has a way", "a hole is said", "both ways to what was lost agree", "what was lost is true",
    "about is not said where the sums are known", "what was lost is the same in every way", "no more is lost than was", "the prices are true", "the prices are the same in every way",
    "what was lost is told when every way gives it", "the prices are told when every way gives them", "the order of the records changes nothing" }) do
    T.check(head .. what, not wrong[what], wrong[what] and wrong[what].n .. ", first " .. wrong[what].first)
end
for _, name in ipairs(FIGURES) do
    for _, what in ipairs({ "an end's " .. name .. " is true", "an end's " .. name .. " is the same in every way" }) do
        T.check(head .. what, not wrong[what], wrong[what] and wrong[what].n .. ", first " .. wrong[what].first)
    end
end
T.check(head .. "enough was tied and told", count.facts > WORLDS / 4 and count.known > WORLDS / 15 and count.holes > WORLDS / 20
    and count.many < WORLDS / 50 and count.taken < WORLDS / 50)
if not only then T.finish() end
