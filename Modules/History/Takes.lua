-- Modules/History/Takes.lua
-- Tells which things taken out of the mailbox really left it. Asking for something in a
-- mail is not having it: the take can fail (full bags), can be asked for twice, and equal
-- mails cannot be told apart. So a take waits until the inbox shows that it is done. In
-- doubt it is not: a missed one is better than one counted twice. Pure: no game call; the
-- caller hands over the time (seconds with a fraction).
--
--   LazyProf.HistoryTakes.New() -> log
--   log:Take(take, now) -> waits, old, done   something was asked for. waits = false: the
--                                          same thing of the same mail already waits; its time
--                                          begins anew. done: as of Update, by the inbox this
--                                          take was asked with: who asks as soon as the game
--                                          says "done" is ahead of the update, and an equal
--                                          mail then stands in the place of the one given out
--   log:Update(inbox, now) -> done, old    the inbox as it is now; done: the takes it shows
--                                          to be done, in the order taken, each given once.
--                                          `now` may be left out: nothing is given up then
--   log:Close() -> dropped                 the mailbox was closed, or is opened anew: all that
--                                          wait are given up
--   log:Waiting() -> list                  the takes that still wait, in the order taken
--   There is no word for a take the game refused: it does not say which one, and it refuses
--   what is asked for while it is still giving out another. The refused one stays in the
--   inbox and waits here until it is asked for again or its time is over.
--   old, dropped: lists of the takes given up; `old`: for waiting over 30 seconds.
--
--   take  = { index = place of the mail, slot = attachment index | "money",
--             inbox = the inbox when it was asked for, mail = { key = text, ... } }, given
--             back as it is. key: the same for equal mails, and it does not change when
--             something is taken. Takes of one call may share their `inbox`: it is read once
--   inbox = { total = n, At = function(index) -> key, hasMoney, { [slot] = true } }
--           key nil: that mail cannot be read. At is asked within Take and Update only, and
--           by Update only while something waits
--
-- When a take is done. Each look at the inbox is laid beside the one before (`Follow`), which
-- tells where every mail is now and which are gone: the game leaves an emptied mail in its
-- place and takes it away a moment later, often after the next mail was asked for, and all
-- behind it move up. A take is done when
--   its mail is still there and the thing is not in it any more, or its mail is gone, or else
--   (equal mails cannot be told apart) a thing of its kind left the inbox that no other take
--   accounts for.
-- All only while the things of that kind became fewer: the mails that hold something in
-- this slot are counted, those with this key and those of all keys, and no more takes are
-- done than either number fell. So neither a mail that went for another reason (closed when
-- empty) nor an equal one in its place counts for a take still under way.
--   A key can change (an invoice that comes late). From one look at the inbox to the next,
--   what fell under one key while something rose under another may be there still, under
--   the other key: as many are taken off what fell under the first.
--   A mail that cannot be read any more may hold anything.
-- "Became" is against the most seen since the last update: at that update and at each take
-- after it. Every number that fell so is a thing that left the mailbox in this time, and the
-- next update starts from what it shows: no thing is counted in two updates.
-- What this cannot tell: when a key changes into that of another mail, and that mail goes
-- before the next look, the inbox looks as if the first had gone. A take of the first counts
-- then though the thing is still there, and once more when it is asked for again and given;
-- the other mail's take does not count. (In one update never more takes of a slot are done
-- than things left it.)
-- And an inbox told shorter than it is for a moment while the mailbox is open: what waits
-- counts then. When the inbox is back and the same thing is asked for again, it counts a
-- second time once it is given, whether the first asking was refused or is still under way.
-- And a mail that cannot be read for one look while its key changes: a take of it can count
-- though it still holds its thing, and a second time when the take is then refused and
-- repeated. (That needs a mail that could be read before, an invoice that comes late, an
-- update that was lost and a refusal, all at once.)
local ADDON_NAME, LazyProf = ...

local Takes = {}
LazyProf.HistoryTakes = Takes

local MAX_AGE = 30

local Log = {}
Log.__index = Log

function Takes.New()
    return setmetatable({
        waiting = {},   -- { take, at, mail = { index, key }, shared by the takes of one mail }
        seen = nil,     -- the most seen since the last update (as a Look); nil while nothing waits
        last = nil,     -- the last Look
        changed = nil,  -- [key] = { [slot] = things that since the last update may have got
                        -- another key and be there still }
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
-- all = { [slot] = mails that hold something there }, of = { [key] = the same of this key },
-- mails = { { key | nil, holds = { [slot] = true } }, ... } by their place }.
local function Look(inbox)
    local look = { total = inbox.total, unread = 0, all = {}, of = {}, mails = {} }
    for index = 1, inbox.total do
        local key, money, slots = inbox.At(index)
        local holds = {}
        for slot in pairs(slots or {}) do holds[slot] = true end
        if money then holds.money = true end
        look.mails[index] = { key = key, holds = holds }
        if key then
            local of = look.of[key] or {}
            look.of[key] = of
            local function Count(slot)
                of[slot], look.all[slot] = (of[slot] or 0) + 1, (look.all[slot] or 0) + 1
            end
            for slot in pairs(holds) do Count(slot) end
        else
            look.unread = look.unread + 1
        end
    end
    return look
end

-- How well a mail of the look before can be one of this look, nil when it cannot: nothing
-- comes back into a mail. asked = { [slot] = true } | nil: what is asked for of the old one.
-- Of equal mails the one that goes is rather one that was asked for.
local function Alike(old, new, asked)
    if not (old.key and new.key) then return 2 end
    if old.key ~= new.key then return 1 end
    for slot in pairs(new.holds) do
        if not old.holds[slot] then return nil end
    end
    for slot in pairs(asked or {}) do
        if new.holds[slot] then return 10 end
    end
    return 11
end

-- Where the mails of one look are in the next: { [old place] = new place }, without those that
-- are gone. The order never changes; of all ways to lay one beside the other the best is taken
-- (the longest common subsequence, weighed by Alike). asked: { [old place] = { [slot] = true } }.
local function Follow(before, after, asked)
    local old, new, place = before.mails, after.mails, {}
    local first, last, shift = 1, #old, #new - #old
    -- (What is the same at both ends and not asked for needs no weighing.)
    local function Same(i, j)
        if asked[i] or not (old[i] and new[j]) or Alike(old[i], new[j]) ~= 11 then return false end
        for slot in pairs(old[i].holds) do if not new[j].holds[slot] then return false end end
        return next(old[i].holds) ~= nil
    end
    while last >= 1 and last + shift >= 1 and Same(last, last + shift) do
        place[last] = last + shift
        last = last - 1
    end
    local lastNew = last + shift
    local best = {}
    for i = last + 1, first, -1 do
        best[i] = {}
        for j = lastNew + 1, 1, -1 do
            if i > last or j > lastNew then
                best[i][j] = 0
            else
                local alike = Alike(old[i], new[j], asked[i])
                best[i][j] = math.max(best[i + 1][j], best[i][j + 1], alike and alike + best[i + 1][j + 1] or 0)
            end
        end
    end
    local i, j = first, 1
    while i <= last and j <= lastNew do
        local alike = Alike(old[i], new[j], asked[i])
        if alike and best[i][j] == alike + best[i + 1][j + 1] then
            place[i] = j
            i, j = i + 1, j + 1
        elseif best[i][j] == best[i + 1][j] then
            i = i + 1
        else
            j = j + 1
        end
    end
    return place
end

local function Raise(counts, others)
    for slot, n in pairs(others) do counts[slot] = math.max(counts[slot] or 0, n) end
end

local function Of(counts, key, slot) return counts[key] and counts[key][slot] or 0 end

-- Takes one more look into account.
function Log:See(look)
    local seen, last, changed = self.seen, self.last, self.changed
    if not seen then
        self.seen, self.last, self.changed = look, look, {}
        return
    end
    local rose = {}
    for key, of in pairs(look.of) do
        for slot, n in pairs(of) do
            rose[slot] = (rose[slot] or 0) + math.max(0, n - Of(last.of, key, slot))
        end
    end
    for key, of in pairs(last.of) do
        for slot, n in pairs(of) do
            local fell = n - Of(look.of, key, slot)
            if fell > 0 and rose[slot] then
                changed[key] = changed[key] or {}
                changed[key][slot] = (changed[key][slot] or 0) + math.min(fell, rose[slot])
            end
        end
    end
    -- (Raised after the comparing: `seen` and `last` can be one table until here.)
    self.last = look
    seen.total, seen.unread = math.max(seen.total, look.total), math.min(seen.unread, look.unread)
    Raise(seen.all, look.all)
    for key, of in pairs(look.of) do
        seen.of[key] = seen.of[key] or {}
        Raise(seen.of[key], of)
    end
end

function Log:Take(take, now)
    local old, done = self:GiveUp(now), {}
    if self.waiting[1] and self.looked ~= take.inbox then
        local lost
        done, lost = self:Update(take.inbox)
        for _, other in ipairs(lost) do old[#old + 1] = other end
        self.looked = take.inbox
    end
    local mail = { index = take.index, key = take.mail.key }
    for _, wait in ipairs(self.waiting) do
        if wait.mail.index == mail.index and wait.mail.key == mail.key then
            if wait.take.slot == take.slot then
                wait.at = now
                return false, old, done
            end
            mail = wait.mail
        end
    end
    if not self.waiting[1] then self.seen, self.looked = nil, nil end
    if self.looked ~= take.inbox then self:See(Look(take.inbox)) end
    self.looked = take.inbox
    self.waiting[#self.waiting + 1] = { take = take, at = now, mail = mail }
    return true, old, done
end

function Log:Update(inbox, now)
    local old = now and self:GiveUp(now) or {}
    self.looked = nil
    if not self.waiting[1] then
        self.seen = nil
        return {}, old
    end
    local before, look, asked = self.seen, Look(inbox), {}
    for _, wait in ipairs(self.waiting) do
        local index = wait.mail.index
        if index then
            asked[index] = asked[index] or {}
            asked[index][wait.take.slot] = true
        end
    end
    local place = Follow(self.last, look, asked)
    -- Mails that cannot be read now and could before: each may hold what was asked for.
    local hidden = look.unread
    for index, now in pairs(place) do
        if not self.last.mails[index].key and not look.mails[now].key then hidden = hidden - 1 end
    end
    self:See(look)
    local changed = self.changed

    -- Whether the things of this slot became fewer, those of this key and all together;
    -- one of them is then used up.
    local function Fell(key, slot)
        local stay = Of(look.of, key, slot) + Of(changed, key, slot) + hidden
        if Of(before.of, key, slot) <= stay or (before.all[slot] or 0) <= (look.all[slot] or 0) + hidden then
            return false
        end
        before.of[key][slot], before.all[slot] = before.of[key][slot] - 1, before.all[slot] - 1
        return true
    end

    -- Whether the inbox shows this mail without what was in the slot.
    local function Shows(mail, slot)
        local now = mail.index and place[mail.index]
        if not now then return true end
        return look.mails[now].key == mail.key and not look.mails[now].holds[slot]
    end

    local isDone = {}
    for _, sure in ipairs({ true, false }) do
        for i, wait in ipairs(self.waiting) do
            if not isDone[i] and (not sure or Shows(wait.mail, wait.take.slot)) then
                isDone[i] = Fell(wait.mail.key, wait.take.slot)
            end
        end
    end
    local done, waiting, moved = {}, {}, {}
    for i, wait in ipairs(self.waiting) do
        local mail = wait.mail
        if not moved[mail] then
            moved[mail] = true
            mail.index = mail.index and place[mail.index]   -- (nil: it is gone)
        end
        if isDone[i] then
            done[#done + 1] = wait.take
        else   -- (also one whose mail is gone: a key that changed can have left it in doubt)
            waiting[#waiting + 1] = wait
        end
    end
    self.waiting = waiting
    self.seen = nil
    self:See(look)
    return done, old
end

function Log:Waiting()
    local list = {}
    for i, wait in ipairs(self.waiting) do list[i] = wait.take end
    return list
end

function Log:Close()
    return self:GiveUp()
end
