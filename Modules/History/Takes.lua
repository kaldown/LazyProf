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
--   log:Close() -> dropped                 the mailbox was closed: the same, and what is known
--                                          of the inbox is forgotten
--   old, dropped: lists of the takes given up; `old`: for waiting over 30 seconds, or because
--   their mail went without a sign that they were done.
--
--   take  = { index = place of the mail, slot = attachment index | "money",
--             total = mails in the inbox, mail = { key = text, ... } }, given back as it is.
--           key: the same for equal mails, and it does not change when something is taken
--   inbox = { total = n, At = function(index) -> key, hasMoney, { [slot] = true } }
--           key nil: that mail cannot be read
--
-- When a take is done. `gone` is by how many mails the inbox is shorter than at the last
-- update (when nothing waited: than at the first take after it). For each take in turn:
--   its mail is still in its place and the thing is not in it any more, or
--   the place holds something else, or an equal mail, and one of `gone` is left for this
--   mail (one for all things taken from it); the mails behind it move up by one.
-- Both only while the things of that kind became fewer: of the mails with this key, those
-- that hold something in this slot are counted at each update, and no more takes are done
-- than that number fell. So neither a mail that went for another reason (closed when empty)
-- nor an equal one in its place counts for a take that is still under way. (Not asked for a
-- mail no update since the mailbox was opened has shown.)
local ADDON_NAME, LazyProf = ...

local Takes = {}
LazyProf.HistoryTakes = Takes

local MAX_AGE = 30

local Log = {}
Log.__index = Log

function Takes.New()
    return setmetatable({
        waiting = {},   -- { take, at, mail = { index, key }, shared by the takes of one mail }
        total = nil,    -- mails in the inbox when last looked at
        held = {},      -- [key] = { [slot] = mails with this key that hold something there }
        known = {},     -- [key] = true: an update showed such a mail since the mailbox was opened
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

function Log:Take(take, now)
    local old = self:GiveUp(now)
    local mail = { index = take.index, key = take.mail.key }
    for _, wait in ipairs(self.waiting) do
        if wait.mail.index == mail.index and wait.mail.key == mail.key then
            if wait.take.slot == take.slot then return false, old end
            mail = wait.mail
        end
    end
    if not self.waiting[1] then self.total = take.total end
    self.waiting[#self.waiting + 1] = { take = take, at = now, mail = mail }
    return true, old
end

local function Held(inbox)
    local held = {}
    for index = 1, inbox.total do
        local key, money, slots = inbox.At(index)
        if key then
            local of = held[key] or {}
            held[key] = of
            if money then of.money = (of.money or 0) + 1 end
            for slot in pairs(slots or {}) do of[slot] = (of[slot] or 0) + 1 end
        end
    end
    return held
end

function Log:Update(inbox, now)
    local old = now and self:GiveUp(now) or {}
    local before, held = self.held, Held(inbox)
    local gone = math.max(0, (self.total or 0) - inbox.total)
    self.total, self.held = inbox.total, held

    local done, waiting = {}, self.waiting
    local vanished = {}   -- [mail] = true

    -- Whether the things of this key and slot became fewer; one of them is then used up.
    local function Fell(key, slot)
        local of = before[key]
        if not of then return not self.known[key] end
        local left = held[key] and held[key][slot] or 0
        if (of[slot] or 0) <= left then return false end
        of[slot] = of[slot] - 1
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
    for key in pairs(held) do self.known[key] = true end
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
    self.total, self.held, self.known = nil, {}, {}
    return self:GiveUp()
end
