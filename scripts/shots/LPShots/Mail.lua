-- LPShots/Mail.lua
--
-- What happens at the mailbox, written down while it is open, on every character and without
-- a button: LazyProf's history lives on the mails of the auction house, and what goes wrong
-- there is gone by the time anybody asks. It only listens. It takes, opens and deletes
-- nothing, and never asks for a mail's text (that may mark it as read).
--
-- LPShotsDB.mail = { visit, ... }, the last MOST_VISITS of all characters, the newest last.
-- It is part of the saved table from the first moment, so a reload or a logout loses nothing.
--   visit = { who, guid, at = "YYYY-MM-DD HH:MM:SS",
--             lines = { "<seconds since the visit began> <what happened>", ... },
--             verdict = { "OK: ..." | "WRONG: ..." | "NOT SEEN: ...", ... } | nil while open,
--             left = { [kind .. " " .. name] = mails that still hold something } }
-- The lines: every request for a mail and who made it (the game's own window or an addon),
-- every answer of the game, the inbox each time it changed, seen at the game's word
-- ("told") or by looking every LOOK seconds ("seen, not told"), and every record LazyProf's
-- history made of it. A mail that is not the auction house's is only "a letter".
--
-- The verdict compares what left the inbox with what was recorded. What still lay there at
-- the end and is gone at the character's next visit without a record is said at that visit.

local ADDON_NAME, NS = ...

local Mail = {}
NS.Mail = Mail

local MOST_VISITS, MOST_LINES = 12, 600
local LOOK = 0.2        -- seconds
local SETTLE = 1        -- seconds after the mailbox closed until the verdict
local SLOTS = 16        -- ATTACHMENTS_MAX_RECEIVE
local MAILBOX = 17      -- Enum.PlayerInteractionType.MailInfo

local visit             -- the visit under way, or the one that closed and has no verdict yet
local open = false
local began, shown      -- GetTime() at its begin; the inbox last looked at, as text
local count, gone, recorded   -- [key] = mails with something in them now, that left, records made
local asked             -- requests made

local function Clean(value, kind)
    if issecretvalue and issecretvalue(value) then return nil end
    if type(value) == kind then return value end
end

local function Line(text)
    if not visit then return end
    local lines = visit.lines
    if #lines == MOST_LINES then lines[#lines + 1] = "(no more lines are kept)" end
    if #lines > MOST_LINES then return end
    lines[#lines + 1] = string.format("%.2f %s", GetTime() - began, text)
end

-- The inbox ---------------------------------------------------------------------

local SUBJECTS = { sold = "AUCTION_SOLD_MAIL_SUBJECT", bought = "AUCTION_WON_MAIL_SUBJECT",
    expired = "AUCTION_EXPIRED_MAIL_SUBJECT", cancelled = "AUCTION_REMOVED_MAIL_SUBJECT" }
local INVOICES = { seller = "sold", buyer = "bought", seller_temp_invoice = "to come" }

-- What a subject's text is filled with, or nil when the subject is another.
local function Filled(subject, text)
    if type(text) ~= "string" then return nil end
    local pattern = text:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1"):gsub("%%%%s", "(.+)")
    return subject:match("^" .. pattern .. "$")
end

-- One mail: { key, holds = has it something the history records?, text }, nil when it
-- cannot be read.
local function Read(index)
    local _, _, _, subject, money, _, daysLeft, items = GetInboxHeaderInfo(index)
    subject, money, items = Clean(subject, "string"), Clean(money, "number") or 0, Clean(items, "number") or 0
    if not subject then return nil end
    local invoice, name = GetInboxInvoiceInfo(index)
    local kind = INVOICES[Clean(invoice, "string") or ""]
    for key, global in pairs(SUBJECTS) do
        local filled = Filled(subject, _G[global])
        if filled and (kind == nil or kind == key) then kind, name = kind or key, Clean(name, "string") or filled end
    end
    if not kind then return { text = "a letter" } end
    local goods = {}
    for slot = 1, items > 0 and SLOTS or 0 do
        if HasInboxItem(index, slot) then
            local _, id, _, n = GetInboxItem(index, slot)
            goods[#goods + 1] = tostring(Clean(n, "number")) .. "x" .. tostring(Clean(id, "number"))
        end
    end
    local holds
    if kind == "sold" then holds = money > 0 elseif kind ~= "to come" then holds = #goods > 0 end
    -- (The name of a stack has its units behind it in the subject, not in the invoice.)
    local key = kind .. " " .. tostring(name):gsub(" %(%d+%)$", "")
    return { key = key, holds = holds, text = key .. (money > 0 and " " .. money .. "c" or "")
        .. (goods[1] and " " .. table.concat(goods, "+") or "") .. (holds and "" or " (empty)"),
        days = Clean(daysLeft, "number") }
end

-- The inbox as a list of texts and [key] = mails that hold something; nil when it cannot be
-- read.
local function Look()
    local ok, total = pcall(GetInboxNumItems)
    total = ok and Clean(total, "number")
    if not total then return nil end
    local texts, holds, days = {}, {}, {}
    for index = 1, total do
        local read, mail = pcall(Read, index)
        mail = read and mail or { text = "cannot be read" }
        texts[index] = index .. " " .. mail.text
        days[index] = texts[index] .. (mail.days and string.format(" (%.4f days left)", mail.days) or "")
        if mail.holds then holds[mail.key] = (holds[mail.key] or 0) + 1 end
    end
    return table.concat(texts, "; "), holds, total, table.concat(days, "; ")
end

local function Sorted(counts)
    local out = {}
    for key, n in pairs(counts) do if n > 0 then out[#out + 1] = n .. " " .. key end end
    table.sort(out)
    return out
end

-- What still lay in the inbox when this character left the mailbox last.
local function LeftBefore()
    for i = #_G.LPShotsDB.mail, 1, -1 do
        local other = _G.LPShotsDB.mail[i]
        if other ~= visit and other.guid == visit.guid then return other.left or {} end
    end
    return {}
end

-- how: "told" by the game, or "seen, not told".
local function See(how)
    local text, holds, total, days = Look()
    if not text or text == shown then return end
    Line("inbox (" .. how .. ", " .. total .. "): " .. (shown and text or days))
    if shown then
        local keys = {}
        for key in pairs(count) do keys[key] = true end
        for key in pairs(holds) do keys[key] = true end
        for key in pairs(keys) do
            -- (What rises first undoes what fell: an inbox told short for a moment.)
            gone[key] = math.max(0, (gone[key] or 0) + (count[key] or 0) - (holds[key] or 0))
        end
    else
        local lost = {}
        for key, n in pairs(LeftBefore()) do lost[key] = n - (holds[key] or 0) end
        lost = Sorted(lost)
        if lost[1] then
            visit.before = "WRONG: in the mailbox at the end of the last visit, not there now and never recorded: "
                .. table.concat(lost, ", ")
            Line(visit.before)
        end
    end
    shown, count = text, holds
end

-- The visit ---------------------------------------------------------------------

local function Addon() return _G.LazyProf end

local function Verdict()
    if not visit or visit.verdict then return end
    local taken, kept, missing = 0, 0, {}
    for key, n in pairs(gone) do
        taken = taken + n
        missing[key] = n - (recorded[key] or 0)
    end
    for _, n in pairs(recorded) do kept = kept + n end
    missing = Sorted(missing)
    local text = string.format("%d auction mails emptied, %d recorded, %d requests", taken, kept, asked)
    visit.verdict = { visit.before }
    if not shown then
        text = "NOT SEEN: the inbox was never shown"
    elseif missing[1] then
        text = "WRONG: " .. text .. "; not recorded: " .. table.concat(missing, ", ")
    elseif taken == 0 and kept == 0 then
        text = "NOT SEEN: no auction mail was emptied"
    else
        text = "OK: " .. text
    end
    visit.verdict[#visit.verdict + 1] = text
    -- (Recorded, but after the last look at the inbox: not there any more either.)
    for key, n in pairs(recorded) do
        if count[key] then count[key] = math.max(0, count[key] - math.max(0, n - (gone[key] or 0))) end
    end
    visit.left = count
    local left = Sorted(count)
    if left[1] then Line("still in the mailbox: " .. table.concat(left, ", ")) end
    local recorder = Addon() and Addon().Recorder
    local ok, told = pcall(function() return recorder:Mailbox() end)
    if ok and told then Line("LazyProf: " .. told) end
    if DEFAULT_CHAT_FRAME and text:sub(1, 8) ~= "NOT SEEN" then
        DEFAULT_CHAT_FRAME:AddMessage("LPShots, mailbox: " .. text, 0.2, 1, 0.2)
    end
    visit, open = nil, false
end

local function Tick()
    local mine = visit
    C_Timer.After(LOOK, function()
        if not (open and visit == mine) then return end
        -- (Before the game first told of the inbox it can be that of the last visit.)
        if shown then See("seen, not told") end
        Tick()
    end)
end

local function Begin()
    if open then return end
    Verdict()   -- (of the one before, when it still waits)
    _G.LPShotsDB = _G.LPShotsDB or {}
    if type(_G.LPShotsDB.mail) ~= "table" then _G.LPShotsDB.mail = {} end
    local visits = _G.LPShotsDB.mail
    visit = { who = tostring(UnitName("player")), guid = tostring(UnitGUID("player")), at = date("%Y-%m-%d %H:%M:%S"), lines = {} }
    visits[#visits + 1] = visit
    while #visits > MOST_VISITS do table.remove(visits, 1) end
    open, began, shown, asked = true, GetTime(), nil, 0
    count, gone, recorded = {}, {}, {}
    Tick()
end

local function Close(why)
    if not open then return end
    open = false
    Line(why)
    local mine = visit
    C_Timer.After(SETTLE, function() if visit == mine then Verdict() end end)
end

-- Who made the call: the first addon in the stack that is not one of ours.
local function Caller()
    local ok, stack = pcall(debugstack, 2)
    for name in (ok and type(stack) == "string" and stack or ""):gmatch("AddOns[/\\]([^/\\%]\"]+)") do
        if name ~= ADDON_NAME and name ~= "LazyProf" then return name end
    end
    return "unknown"
end

local function Asked(name)
    return function(index, slot)
        Begin()
        if not shown then See("seen, not told") end
        asked = asked + 1
        local ok, mail = pcall(Read, index)
        Line(string.format("%s(%s%s) by %s: %s", name, tostring(index), slot and ", " .. tostring(slot) or "", Caller(),
            ok and mail and mail.text or "cannot be read"))
    end
end

local EVENTS = { "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_SUCCESS", "MAIL_FAILED", "MAIL_CLOSED",
    "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" }
local KINDS = { sold = "sold", buy = "bought", expired = "expired", cancelled = "cancelled" }

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self, event, value)
    if event == "PLAYER_LOGIN" then
        for _, name in ipairs({ "TakeInboxMoney", "TakeInboxItem", "AutoLootMailItem", "DeleteInboxItem", "ReturnInboxItem" }) do
            if type(_G[name]) == "function" then hooksecurefunc(name, Asked(name)) end
        end
        local history = Addon() and Addon().History
        if history and history.Add then
            hooksecurefunc(history, "Add", function(_, record)
                local kind = visit and type(record) == "table" and KINDS[record.kind]
                if not kind then return end
                local key = kind .. " " .. tostring(record.name)
                recorded[key] = (recorded[key] or 0) + 1
                Line("recorded: " .. key .. ", units " .. tostring(record.units))
            end)
        end
        for _, name in ipairs(EVENTS) do pcall(self.RegisterEvent, self, name) end
        self:RegisterEvent("PLAYER_LOGOUT")
    elseif event == "PLAYER_LOGOUT" then
        Line("logout or reload")
        Verdict()
    elseif event == "MAIL_SHOW" then
        Begin()
    elseif event == "MAIL_CLOSED" then
        Close("the mailbox closed (MAIL_CLOSED)")
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        if value == MAILBOX then Close("the mailbox closed (its window)") end
    elseif open then
        -- (An inbox told of while no mailbox is open: at the login.)
        if event == "MAIL_INBOX_UPDATE" then
            See("told")
        else
            Line(event .. (Clean(value, "number") and " item " .. value or ""))
        end
    end
end)
