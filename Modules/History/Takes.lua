-- Modules/History/Takes.lua
-- Tells which things taken out of the mailbox really left it. Asking for something in a
-- mail is not having it: the take can fail (full bags), can be asked for twice, and equal
-- mails cannot be told apart. So a take waits until the inbox shows that it is done. In
-- doubt it is not: a missed one is better than one counted twice. Pure: no game call; the
-- caller hands over the time (seconds with a fraction).
--
--   LazyProf.HistoryTakes.New() -> log
--   log:Take(take, now) -> waits, old      something was asked for. waits = false: the same
--                                          thing of the same mail already waits; ignored
--   log:Update(inbox, now) -> done, old    the inbox as it is now; done: the takes it shows
--                                          to be done, in the order taken, each given once.
--                                          `now` may be left out: nothing is given up then
--   log:Failed() -> dropped                the game refused a take. It does not say which, so
--                                          all that wait are given up
--   log:Close() -> dropped                 the mailbox was closed: the same
--   old, dropped: lists of the takes given up; `old`: for waiting over 30 seconds, or because
--   their mail went without a sign that they were done.
--
--   take  = { index = place of the mail, slot = attachment index | "money",
--             inbox = the inbox when it was asked for, mail = { key = text, ... } }, given
--             back as it is. key: the same for equal mails, and it does not change when
--             something is taken. Takes of one call may share their `inbox`: it is read once
--   inbox = { total = n, At = function(index) -> key, hasMoney, { [slot] = true } }
--           key nil: that mail cannot be read. At is asked within Take and Update only, and
--           by Update only while something waits
--
-- When a take is done. `gone` is by how many mails the inbox became shorter. For each take
-- in turn:
--   its mail is still in its place and the thing is not in it any more, or
--   the place holds something else, or an equal mail, and one of `gone` is left for this
--   mail (one for all things taken from it); the mails behind it move up by one.
-- Both only while the things of that kind became fewer: the mails that hold something in
-- this slot are counted, those with this key and those of all keys, and no more takes are
-- done than either number fell. So neither a mail that went for another reason (closed when
-- empty) nor an equal one in its place, nor a key that changed (an invoice that came late),
-- counts for a take still under way. A mail that cannot be read any more may hold anything.
-- "Became" is against the most seen since the last update: at that update and at each take
-- after it. Every number that fell so is a thing that left the mailbox in this time, and the
-- next update starts from what it shows: no thing is counted in two updates.
-- What this cannot tell: one thing asked for under two keys (its key changed between), when
-- it and a thing in the same slot of another mail go in one update, may count under both,
-- and the other thing not at all. And were the inbox told shorter than it is for a moment,
-- what waits would count then, and again when it was refused after all and is taken anew.
local ADDON_NAME, LazyProf = ...

local Takes = {}
LazyProf.HistoryTakes = Takes

local MAX_AGE = 30

local Log = {}
Log.__index = Log

function Takes.New()
    return setmetatable({
        waiting = {},   -- { take, at, mail = { index, key }, shared by the takes of one mail }
        seen = nil,     -- the most seen since the last update (Look); nil while nothing waits
        looked = nil,   -- the inbox last looked at for a take
    }, Log)
end

-- Gives up all that waits, or only what waits for too long.
function Log:GiveUp(now)
    local dropped, waiting = {}, {}
    for _, wait in ipairs(self.waiting) do
        if now and now - wait.at <= MAX_AGE then
            waiting[#waiting + 1] = wait
        else
            dropped[#dropped + 1] = wait.take
        end
    end
    self.waiting = waiting
    return dropped
end

-- What the inbox holds: { total = mails, unread = mails that cannot be read,
-- all = { [slot] = mails that hold something there }, of = { [key] = the same of this key } }.
local function Look(inbox)
    local look = { total = inbox.total, unread = 0, all = {}, of = {} }
    for index = 1, inbox.total do
        local key, money, slots = inbox.At(index)
        if key then
            local of = look.of[key] or {}
            look.of[key] = of
            local function Count(slot)
                of[slot], look.all[slot] = (of[slot] or 0) + 1, (look.all[slot] or 0) + 1
            end
            if money then Count("money") end
            for slot in pairs(slots or {}) do Count(slot) end
        else
            look.unread = look.unread + 1
        end
    end
    return look
end

local function Raise(counts, others)
    for slot, n in pairs(others) do counts[slot] = math.max(counts[slot] or 0, n) end
end

function Log:Take(take, now)
    local old = self:GiveUp(now)
    local mail = { index = take.index, key = take.mail.key }
    for _, wait in ipairs(self.waiting) do
        if wait.mail.index == mail.index and wait.mail.key == mail.key then
            if wait.take.slot == take.slot then return false, old end
            mail = wait.mail
        end
    end
    local seen = self.waiting[1] and self.seen
    if not seen then
        self.seen = Look(take.inbox)
    elseif self.looked ~= take.inbox then
        local look = Look(take.inbox)
        seen.total, seen.unread = math.max(seen.total, look.total), math.min(seen.unread, look.unread)
        Raise(seen.all, look.all)
        for key, of in pairs(look.of) do
            seen.of[key] = seen.of[key] or {}
            Raise(seen.of[key], of)
        end
    end
    self.looked = take.inbox
    self.waiting[#self.waiting + 1] = { take = take, at = now, mail = mail }
    return true, old
end

function Log:Update(inbox, now)
    local old = now and self:GiveUp(now) or {}
    self.looked = nil
    if not self.waiting[1] then
        self.seen = nil
        return {}, old
    end
    local before, look = self.seen, Look(inbox)
    local gone = math.max(0, before.total - look.total)
    local hidden = math.max(0, look.unread - before.unread)
    self.seen = look

    local done, waiting = {}, self.waiting
    local vanished = {}   -- [mail] = true

    -- Whether the things of this slot became fewer, those of this key and all together;
    -- one of them is then used up.
    local function Fell(key, slot)
        local of, now = before.of[key] or {}, look.of[key] or {}
        if (of[slot] or 0) <= (now[slot] or 0) + hidden
                or (before.all[slot] or 0) <= (look.all[slot] or 0) + hidden then
            return false
        end
        of[slot], before.all[slot] = of[slot] - 1, before.all[slot] - 1
        return true
    end

    -- Whether the inbox shows this mail without what was in the slot: "emptied", "gone" or nil.
    local function Shows(mail, slot)
        if vanished[mail] then return "emptied" end
        local key, money, slots = nil, nil, nil
        if mail.index <= inbox.total then
            key, money, slots = inbox.At(mail.index)
            if not key then return nil end
        end
        local there = slot == "money" and money or slots and slots[slot]
        if key == mail.key and not there then return "emptied" end
        return gone > 0 and "gone" or nil
    end

    self.waiting = {}
    for _, wait in ipairs(waiting) do
        local mail, slot = wait.mail, wait.take.slot
        local how = Shows(mail, slot)
        if how and Fell(mail.key, slot) then
            done[#done + 1] = wait.take
            if how == "gone" then
                gone = gone - 1
                vanished[mail] = true
                local moved = {}
                for _, other in ipairs(waiting) do
                    if other.mail.index > mail.index and not moved[other.mail] then
                        moved[other.mail] = true
                        other.mail.index = other.mail.index - 1
                    end
                end
            end
        else
            self.waiting[#self.waiting + 1] = wait
        end
    end
    -- (What still waits for a mail that went can never be shown any more.)
    for i = #self.waiting, 1, -1 do
        if vanished[self.waiting[i].mail] then old[#old + 1] = table.remove(self.waiting, i).take end
    end
    return done, old
end

function Log:Failed()
    return self:GiveUp()
end

function Log:Close()
    return self:GiveUp()
end
