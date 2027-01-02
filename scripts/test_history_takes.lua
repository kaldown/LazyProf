-- scripts/test_history_takes.lua
--
-- The takes of the mailbox: what was taken out of a mail counts once the inbox shows
-- that it is gone, and never twice. Ends with random mailboxes, where nothing may be
-- confirmed that was not really given out.
--
-- Run from the addon root:  lua5.1 scripts/test_history_takes.lua

package.path = "./?.lua;" .. package.path
local T = require("scripts.lib.check").new()

local addon = {}
assert(loadfile("Modules/History/Takes.lua"))("LazyProf", addon)
local Takes = addon.HistoryTakes

-- A mail: { key, money = bool | nil, slots = { [slot] = units } }.
local function Mail(key, slots, money) return { key = key, slots = slots or {}, money = money } end
local function Sold(key) return Mail(key or "sold", nil, true) end
local function Expired(key) return Mail(key or "expired", { [1] = 1 }) end
local function Many(n, make, key)
    local mails = {}
    for i = 1, n do mails[i] = make(key) end
    return mails
end

-- What the adapter hands over for these mails.
local function Inbox(mails)
    return { total = #mails, At = function(index)
        local mail = mails[index]
        if not mail then return nil end
        local slots = {}
        for slot in pairs(mail.slots) do slots[slot] = true end
        return mail.key, mail.money == true, slots
    end }
end
local function Take(mails, index, slot)
    local mail = mails[index]
    local items = {}
    for at, units in pairs(mail.slots) do items[at] = { item = 8212, n = units } end
    return { index = index, slot = slot, inbox = Inbox(mails), mail = { key = mail.key, items = items } }
end
local function Without(mails, index)
    local left = {}
    for i, mail in ipairs(mails) do if i ~= index then left[#left + 1] = mail end end
    return left
end

-- One mail cannot be read any more while another can again: as many are unread as before,
-- yet the thing may be in the one that is unread now.
T.section("another mail is the unread one now", function()
    local unread = Mail(nil, { [1] = 1 })
    local before = { unread, Sold("s") }
    local log = Takes.New()
    log:Take(Take(before, 2, "money"), 0)
    T.eq("in doubt: not done", #log:Update(Inbox({ Expired("e"), Mail(nil, nil, true) }), 1), 0)
    local back = { Expired("e"), Sold("s") }
    T.eq("there it is", #log:Update(Inbox(back), 2), 0)
    log:Take(Take(back, 2, "money"), 3)
    T.eq("given at last: once", #log:Update(Inbox({ back[1], Mail("s") }), 4), 1)

    log = Takes.New()
    log:Take(Take(before, 2, "money"), 0)
    T.eq("the same one unread all the time is no doubt", #log:Update(Inbox({ unread, Mail("s") }), 1), 1)
    log = Takes.New()
    log:Take(Take(before, 2, "money"), 0)
    T.eq("nor when it went with what was taken", #log:Update(Inbox({ unread }), 1), 1)
end)

---------------------------------------------------------------------------
T.section("one mail", function()
    local log = Takes.New()
    local mails = { Sold("a"), Sold("b") }
    local take = Take(mails, 1, "money")
    T.check("it waits", log:Take(take, 0) == true)
    local done = log:Update(Inbox({ mails[2] }))
    T.check("money taken, the mail is gone: one, as it was handed in", #done == 1 and done[1] == take)
    T.eq("and never again", #log:Update(Inbox({})), 0)

    log = Takes.New()
    log:Take(take, 0)
    T.eq("nothing has changed", #log:Update(Inbox(mails)), 0)
    T.eq("nor the second time", #log:Update(Inbox(mails)), 0)
    T.eq("then it is gone: one", #log:Update(Inbox({ mails[2] })), 1)

    log = Takes.New()
    log:Take(take, 0)
    T.check("taken twice before the update: ignored", log:Take(Take(mails, 1, "money"), 0.1) == false)
    T.eq("one", #log:Update(Inbox({ mails[2] })), 1)
    T.eq("and no second later", #log:Update(Inbox({})), 0)

    log = Takes.New()
    log:Take(take, 0)
    T.eq("the mail stays, emptied: one", #log:Update(Inbox({ Mail("a"), mails[2] })), 1)
    T.eq("closing it afterwards gives none", #log:Update(Inbox({ mails[2] })), 0)
end)

T.section("equal mails", function()
    local log, mails, count = Takes.New(), Many(10, Expired), 0
    for _ = 1, 10 do
        log:Take(Take(mails, 1, 1), 0)
        mails = Without(mails, 1)
        count = count + #log:Update(Inbox(mails))
    end
    T.eq("ten, each at index 1, the inbox shrinking by one: ten", count, 10)

    log, mails = Takes.New(), Many(10, Expired)
    for index = 10, 1, -1 do log:Take(Take(mails, index, 1), 0) end
    T.eq("ten from the last to the first before any update: ten", #log:Update(Inbox({})), 10)

    for name, order in pairs({ ["last to first"] = { 10, 1, -1 }, ["first to last"] = { 1, 10, 1 } }) do
        for _, seen in ipairs({ true, false }) do
            log, mails, count = Takes.New(), Many(10, Expired), 0
            if seen then log:Update(Inbox(mails)) end
            for index = order[1], order[2], order[3] do log:Take(Take(mails, index, 1), 0) end
            for _ = 1, 10 do
                mails = Without(mails, 1)
                local done = #log:Update(Inbox(mails))
                if done ~= 1 then T.eq(name .. ": one mail less", done, 1) end
                count = count + done
            end
            T.eq(name .. " at once, gone one by one: ten", count, 10)
        end
    end

    -- Two of them, one taken: the other moves into its place.
    log, mails = Takes.New(), Many(2, Expired)
    log:Update(Inbox(mails))
    log:Take(Take(mails, 1, 1), 0)
    mails = { mails[2] }
    T.eq("the twin that moved up is not the one taken", #log:Update(Inbox(mails)), 1)
    log:Take(Take(mails, 1, 1), 0)
    T.eq("its own take counts too", #log:Update(Inbox({})), 1)
end)

T.section("a take that fails", function()
    local log, mails = Takes.New(), Many(2, Expired)
    log:Update(Inbox(mails))
    local take = Take(mails, 1, 1)
    log:Take(take, 0)
    T.eq("the thing is still there: none", #log:Update(Inbox(mails), 1), 0)
    log:Take(Take(mails, 1, 1), 5)
    T.eq("taken again and gone: one", #log:Update(Inbox({ mails[2] }), 6), 1)

    log:Take(Take({ mails[2] }, 1, 1), 6)
    T.eq("a closed mailbox gives up what waits", #log:Close(), 1)
    T.eq("none after it", #log:Update(Inbox({})), 0)
    T.eq("nothing waits: nothing given up", #log:Close(), 0)

    -- Asked for again: its time begins anew.
    log, mails = Takes.New(), { Sold("a"), Sold("b") }
    log:Take(Take(mails, 1, "money"), 0)
    log:Take(Take(mails, 1, "money"), 20)
    T.eq("asked again after 20 s, given after 45: one", #log:Update(Inbox({ mails[2] }), 45), 1)
end)

T.section("too old", function()
    local log, mails = Takes.New(), { Sold("a"), Sold("b") }
    local first = Take(mails, 1, "money")
    log:Take(first, 0)
    local waits, old = log:Take(Take(mails, 2, "money"), 31)
    T.check("thirty seconds without an answer: given up, and told", waits and #old == 1 and old[1] == first)
    local done = log:Update(Inbox({}))
    T.check("only the new one counts", #done == 1 and done[1].index == 2)

    log = Takes.New()
    log:Take(first, 0)
    done, old = log:Update(Inbox({ mails[2] }), 31)
    T.check("an update with the time gives up too", #done == 0 and #old == 1)
    log:Take(first, 40)
    done = log:Update(Inbox({ mails[2] }), 69)
    T.eq("one that is not", #done, 1)
end)

T.section("several things in one mail", function()
    local log = Takes.New()
    local mails = { Mail("won", { [1] = 20, [2] = 20, [3] = 5 }), Sold("b") }
    log:Take(Take(mails, 1, 3), 0)
    mails[1].slots[3] = nil
    local done = log:Update(Inbox(mails))
    T.check("one of three stacks, the mail stays: that one", #done == 1 and done[1].slot == 3
        and done[1].mail.items[done[1].slot].n == 5)
    log:Take(Take(mails, 1, 1), 1)
    log:Take(Take(mails, 1, 2), 1)
    log:Take(Take(mails, 2, "money"), 1)
    done = log:Update(Inbox({ mails[2] }))
    T.check("the rest with the mail: both, for one mail gone", #done == 2 and done[1].slot == 1 and done[2].slot == 2, #done)
    T.eq("the mail behind it moved up and still waits", #log:Update(Inbox({ mails[2] })), 0)
    T.eq("until it is gone", #log:Update(Inbox({})), 1)
end)

T.section("the mails behind one that is gone move up", function()
    local log, mails = Takes.New(), { Sold("a"), Mail("b", { [1] = 5 }), Expired("c") }
    log:Update(Inbox(mails))
    log:Take(Take(mails, 1, "money"), 0)
    log:Take(Take(mails, 2, 1), 0)
    local done = log:Update(Inbox({ Mail("b"), mails[3] }))
    T.check("the first gone, the second emptied one place further up: both", #done == 2 and done[2].mail.key == "b", #done)
end)

T.section("other mails come and go", function()
    local log, mails = Takes.New(), { Sold("a"), Sold("b") }
    log:Update(Inbox(mails))
    log:Take(Take(mails, 1, "money"), 0)
    T.eq("one comes as one goes: none", #log:Update(Inbox({ Sold("new"), mails[2] })), 0)

    -- He closes a mail that was emptied before: it goes, the one taken now is still there.
    log, mails = Takes.New(), { Mail("read"), Expired("b"), Expired("c") }
    log:Update(Inbox(mails))
    log:Take(Take(mails, 2, 1), 0)
    mails = Without(mails, 1)
    T.eq("another mail went: not this take", #log:Update(Inbox(mails)), 0)
    T.eq("its own end counts, wherever it stands", #log:Update(Inbox({ mails[2] })), 1)

    log, mails = Takes.New(), { Mail("expired"), Expired(), Expired("c") }
    log:Update(Inbox(mails))
    log:Take(Take(mails, 2, 1), 0)
    T.eq("nor when the one that went is an emptied equal one", #log:Update(Inbox({ mails[2], mails[3] })), 0)

    -- The first of two takes fails without a word.
    log, mails = Takes.New(), { Expired("a"), Expired("b") }
    log:Update(Inbox(mails))
    log:Take(Take(mails, 2, 1), 0)
    log:Take(Take(mails, 1, 1), 0)
    local done = log:Update(Inbox({ mails[2] }))
    T.check("the one that went is the one that counts", #done == 1 and done[1].mail.key == "a")

    -- Asked for in its old place and, after another mail came, in its new one: one thing.
    log, mails = Takes.New(), { Expired("a") }
    log:Update(Inbox(mails))
    log:Take(Take(mails, 1, 1), 0)
    table.insert(mails, 1, Expired("b"))
    log:Update(Inbox(mails))
    log:Take(Take(mails, 2, 1), 0)
    T.eq("asked for in two places: one", #log:Update(Inbox({ mails[1] })), 1)
    T.eq("and no second when another mail goes", #log:Update(Inbox({})), 0)

    -- A mail that cannot be read stands for nothing.
    log, mails = Takes.New(), { Expired("a"), Expired("b") }
    log:Take(Take(mails, 1, 1), 0)
    T.eq("a mail that cannot be read: none", #log:Update({ total = 1, At = function() return nil end }), 0)
end)

T.section("a mail no update has shown yet", function()
    -- It came without an update; both are asked for, the other one is given.
    local log, k1, k2 = Takes.New(), Expired("k1"), Expired("k2")
    log:Update(Inbox({ k2 }))
    log:Take(Take({ k1, k2 }, 1, 1), 0)
    log:Take(Take({ k1, k2 }, 2, 1), 0)
    local done = log:Update(Inbox({ k1 }))
    T.check("the one given counts, not the one still there", #done == 1 and done[1].mail.key == "k2",
        done[1] and done[1].mail.key)
    T.eq("which counts when it is gone", #log:Update(Inbox({})), 1)

    -- It came while another take waits, and is asked for too; both are given.
    log = Takes.New()
    log:Take(Take({ k2 }, 1, 1), 0)
    log:Take(Take({ k2, k1 }, 2, 1), 0)
    T.eq("both given: both", #log:Update(Inbox({})), 2)

    -- The invoice came after the last update; an emptied mail is closed, the take refused.
    log = Takes.New()
    log:Update(Inbox({ Sold("no invoice"), Mail("read") }))
    log:Take(Take({ Sold("invoice"), Mail("read") }, 1, "money"), 0)
    T.eq("an emptied mail closed, the money still there: none", #log:Update(Inbox({ Sold("invoice") })), 0)
    log:Take(Take({ Sold("invoice") }, 1, "money"), 2)
    T.eq("refused, taken again, given: one", #log:Update(Inbox({})), 1)
end)

T.section("a mail whose key changes while its take waits", function()
    local log, count = Takes.New(), 0
    log:Take(Take({ Sold("k1"), Mail("read") }, 1, "money"), 0)
    count = count + #log:Update(Inbox({ Sold("k2") }))
    T.eq("an emptied mail closed, the money still there: none", count, 0)
    log:Take(Take({ Sold("k2") }, 1, "money"), 2)
    T.eq("refused, taken again, given: one", #log:Update(Inbox({})), 1)

    -- Asked for under both keys; it and an emptied mail go in one update.
    log = Takes.New()
    log:Take(Take({ Sold("k1"), Mail("read") }, 1, "money"), 0)
    log:Take(Take({ Sold("k2"), Mail("read") }, 1, "money"), 1)
    T.eq("one thing less in all: one", #log:Update(Inbox({})), 1)
    T.eq("and no second", #log:Update(Inbox({})), 0)
end)

T.section("a key changes while another mail goes", function()
    -- Both sales are asked for, a first; b goes, a gets its late invoice and is still there.
    -- `between`: the invoice was there when b was asked for; else it comes with the update.
    for name, between in pairs({ ["with the update"] = false, ["between the takes"] = true }) do
        local log = Takes.New()
        log:Take(Take({ Sold("a"), Sold("b") }, 1, "money"), 0)
        log:Take(Take({ Sold(between and "a, invoice" or "a"), Sold("b") }, 2, "money"), 0.1)
        local count = 0
        local function Count(done)
            for _, take in ipairs(done) do if take.mail.key:sub(1, 1) == "a" then count = count + 1 end end
        end
        Count(log:Update(Inbox({ Sold("a, invoice") })))
        T.eq(name .. ": a is not counted while it holds its money", count, 0)
        log:Take(Take({ Sold("a, invoice") }, 1, "money"), 1)
        Count(log:Update(Inbox({})))
        T.eq(name .. ": refused, taken again, given: a once", count, 1)
    end
    -- One may have changed when two new ones came; what goes later is not in doubt.
    local log, mails = Takes.New(), { Sold("a"), Sold("a"), Sold("b") }
    log:Take(Take(mails, 1, "money"), 0)
    mails = { Sold("a"), Sold("b"), Sold("new"), Sold("new") }
    log:Take(Take(mails, 2, "money"), 0.1)
    T.eq("one of two in doubt: the other counts", #log:Update(Inbox({ mails[3], mails[4] })), 2)

    -- A change is in doubt once, however often the inbox is looked at after it.
    log, mails = Takes.New(), { Sold("a"), Sold("a"), Sold("b") }
    log:Take(Take(mails, 3, "money"), 0)
    mails = { Sold("a, invoice"), mails[2], mails[3] }
    log:Take(Take(mails, 2, "money"), 0.1)
    log:Take(Take(mails, 1, "money"), 0.2)
    T.eq("one change, three looks: the two that went", #log:Update(Inbox({ mails[1] })), 2)

    -- A key that changes into that of a mail which was seen gone before: in doubt too.
    log = Takes.New()
    log:Take(Take({ Sold("a"), Sold("a, invoice"), Sold("b") }, 1, "money"), 0)
    log:Take(Take({ Sold("a"), Sold("b") }, 2, "money"), 0.1)
    T.eq("changed into the key of one gone before: none", #log:Update(Inbox({ Sold("a, invoice"), Sold("b") })), 0)

    -- Of three equal ones two go and one changes: two.
    log, mails = Takes.New(), Many(3, Sold)
    for index = 1, 3 do log:Take(Take(mails, index, "money"), 0) end
    T.eq("two gone, one changed: two", #log:Update(Inbox({ Sold("changed") })), 2)
end)

T.section("a mail that cannot be read any more", function()
    local log, mails = Takes.New(), { Mail("read"), Sold("a"), Sold("b") }
    log:Take(Take(mails, 2, "money"), 0)
    -- The emptied one is closed; a moved up, still holds its money and cannot be read.
    local shown = Inbox({ mails[2], mails[3] })
    T.eq("may hold the thing: none", #log:Update({ total = 2, At = function(index)
        if index == 2 then return shown.At(2) end
    end }), 0)
    -- One that could not be read before either stands in nobody's way.
    log = Takes.New()
    local function Hidden(list)
        local inbox = Inbox(list)
        local At = inbox.At
        inbox.At = function(index) if list[index] and list[index].key ~= "hidden" then return At(index) end end
        return inbox
    end
    mails = { Sold("hidden"), Sold("a"), Sold("b") }
    log:Take({ index = 2, slot = "money", inbox = Hidden(mails), mail = { key = "a" } }, 0)
    T.eq("one never readable: the others count", #log:Update(Hidden({ mails[1], mails[3] })), 1)
end)

T.section("nothing waits", function()
    local log, read = Takes.New(), 0
    local inbox = { total = 50, At = function() read = read + 1 return "a", true, {} end }
    log:Update(inbox)
    T.eq("no mail is read at an update", read, 0)
    log:Take(Take({ Sold("a") }, 1, "money"), 0)
    log:Update(inbox)
    T.check("they are while a take waits", read >= 50, read)
    log:Close()
    read = 0
    log:Update(inbox)
    T.eq("and not any more after it", read, 0)
    -- All of one mail is asked for with one look at the inbox.
    for slot = 1, 3 do log:Take({ index = 1, slot = slot, inbox = inbox, mail = { key = "a" } }, 1) end
    T.eq("one look for one call", read, 50)
end)

-- changing: the keys change too (once each), and more updates are lost. Which of two mails
-- went can then not always be told, so what counts is held against what left of each slot in
-- all; else against each kind of mail.
for _, changing in ipairs({ false, true }) do T.section("random mailboxes" .. (changing and ", changing keys" or ""), function()
    local seed = 7
    local function Random(n)
        seed = (seed * 16807) % 2147483647
        return seed % n + 1
    end
    local wrong, given, counted = nil, 0, 0
    for run = 1, 4000 do
        local log, mails, asked, truth, seen = Takes.New(), {}, {}, {}, {}
        for i = 1, Random(6) do
            local slots = {}
            for slot = 1, Random(3) do slots[slot] = Random(20) end
            mails[i] = Mail("k" .. Random(3), slots)
        end
        local function Name(key, slot) return (changing and "any" or key) .. "/" .. slot end
        local function Count(done)
            for _, take in ipairs(done) do
                local name = Name(take.mail.key, take.slot)
                seen[name] = (seen[name] or 0) + 1
                counted = counted + 1
            end
        end
        log:Update(Inbox(mails))
        for now = 1, 40 do
            local what, index = Random(10), #mails > 0 and Random(#mails) or nil
            if what <= 4 and index then
                -- He, or an addon, takes something; several may be under way.
                for slot in pairs(mails[index].slots) do
                    log:Take(Take(mails, index, slot), now / 10)
                    asked[#asked + 1] = { mail = mails[index], slot = slot }
                    if Random(2) == 1 then break end
                end
            elseif what <= 8 and asked[1] then
                -- The server answers the oldest: given out, or refused with or without a word.
                local take = table.remove(asked, 1)
                local at
                for i, mail in ipairs(mails) do if mail == take.mail then at = i end end
                local answer = Random(8)
                if answer > 2 and at and take.mail.slots[take.slot] then
                    -- (A new table: the log was told of the old one.)
                    local left = Mail(take.mail.key, {})
                    for slot, units in pairs(take.mail.slots) do
                        if slot ~= take.slot then left.slots[slot] = units end
                    end
                    for _, other in ipairs(asked) do if other.mail == take.mail then other.mail = left end end
                    local name = Name(left.key, take.slot)
                    truth[name] = (truth[name] or 0) + 1
                    given = given + 1
                    if next(left.slots) or Random(4) == 1 then mails[at] = left else table.remove(mails, at) end
                    if Random(8) > (changing and 3 or 1) then Count(log:Update(Inbox(mails))) end
                end
            elseif what == 9 and index and not next(mails[index].slots) then
                table.remove(mails, index)
                Count(log:Update(Inbox(mails)))
            elseif what == 10 and Random(3) == 1 then
                table.insert(mails, Random(2) == 1 and 1 or #mails + 1, Mail("k" .. Random(3), { [1] = 1 }))
                -- (The game need not tell of it at once.)
                if Random(2) == 1 then Count(log:Update(Inbox(mails))) end
            elseif what == 10 and changing and index and #mails[index].key == 2 then
                mails[index].key = mails[index].key .. ", invoice"
                if Random(2) == 1 then Count(log:Update(Inbox(mails))) end
            end
            for name, n in pairs(seen) do
                if n > (truth[name] or 0) then wrong = wrong or "run " .. run .. ": " .. name .. " " .. n end
            end
        end
    end
    T.eq("nothing counted that was not given out", wrong, nil)
    T.check("most of what was given out counts", counted > (changing and 0.4 or 0.6) * given, counted .. " of " .. given)
end) end

T.finish()
