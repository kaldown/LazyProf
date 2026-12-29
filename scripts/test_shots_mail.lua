-- scripts/test_shots_mail.lua
--
-- The probe's log of the mailbox (scripts/shots/LPShots/Mail.lua): what it writes down, its
-- verdict of what left the mailbox against what the history recorded, and that it keeps
-- nothing of letters that are not the auction house's.
--
-- Run from the addon root:  lua5.1 scripts/test_shots_mail.lua

package.path = "./?.lua;" .. package.path
local T = require("scripts.lib.check").new()

_G.AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s"
_G.AUCTION_WON_MAIL_SUBJECT = "Auction won: %s"
_G.AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
_G.AUCTION_REMOVED_MAIL_SUBJECT = "Auction cancelled: %s"

-- A mailbox. env.inbox = { { subject, money, item = { id, n } | nil, invoice, name } }.
local function setup(saved)
    local env = { now = 0, timers = {}, events = {}, inbox = {}, chat = {}, who = "Seller", guid = "P-1" }
    _G.LPShotsDB = saved
    _G.CreateFrame = function()
        local frame = {}
        function frame:RegisterEvent(name) env.events[name] = true end
        function frame:SetScript(_, fn) env.handler = function(...) fn(frame, ...) end end
        return frame
    end
    _G.GetTime = function() return env.now end
    _G.date = function() return "2026-12-29 22:00:00" end
    _G.C_Timer = { After = function(delay, fn) env.timers[#env.timers + 1] = { at = env.now + delay, fn = fn } end }
    _G.UnitName = function() return env.who end
    _G.UnitGUID = function() return env.guid end
    _G.debugstack = function() return env.stack end
    env.stack = "[string \"@Interface/AddOns/LPShots/Mail.lua\"]:9: in function\n[string \"@Interface/AddOns/Postal/OpenAll.lua\"]:5: in function"
    _G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) env.chat[#env.chat + 1] = text end }
    _G.GetInboxNumItems = function() return #env.inbox, #env.inbox end
    _G.GetInboxHeaderInfo = function(i)
        local m = env.inbox[i]
        if m then return nil, nil, "Somebody", m.subject, m.money or 0, 0, 29.5, m.item and 1 or 0 end
    end
    _G.GetInboxInvoiceInfo = function(i)
        local m = env.inbox[i]
        if m and m.invoice then return m.invoice, m.name end
    end
    _G.HasInboxItem = function(i, slot) return slot == 1 and env.inbox[i].item ~= nil end
    _G.GetInboxItem = function(i) return "x", env.inbox[i].item[1], nil, env.inbox[i].item[2] end
    _G.GetInboxText = function() error("a mail's text must not be asked for") end
    for _, name in ipairs({ "TakeInboxMoney", "TakeInboxItem", "AutoLootMailItem", "DeleteInboxItem", "ReturnInboxItem" }) do
        _G[name] = function() end
    end
    _G.hooksecurefunc = function(t, name, fn)
        if fn == nil then t, name, fn = _G, t, name end
        local original = t[name]
        t[name] = function(...) original(...) fn(...) end
    end
    env.history = { Add = function() end }
    _G.LazyProf = { History = env.history, Recorder = { Mailbox = function() return "mailbox this session: asked" end } }
    assert(loadfile("scripts/shots/LPShots/Mail.lua"))("LPShots", {})
    env.handler("PLAYER_LOGIN")

    function env.pass(seconds)
        local till = env.now + seconds
        while true do
            local first
            for i, t in ipairs(env.timers) do if t.at <= till and (not first or t.at < env.timers[first].at) then first = i end end
            if not first then break end
            local timer = table.remove(env.timers, first)
            env.now = timer.at
            timer.fn()
        end
        env.now = till
    end
    function env.show() env.handler("MAIL_SHOW") env.handler("MAIL_INBOX_UPDATE") end
    -- One mail emptied: asked for, given out, told; recorded unless `lost`.
    function env.empty(i, lost, silent)
        local mail = env.inbox[i]
        if mail.item then _G.TakeInboxItem(i, 1) else _G.TakeInboxMoney(i) end
        table.remove(env.inbox, i)
        if not silent then env.handler("MAIL_SUCCESS") env.handler("MAIL_INBOX_UPDATE") end
        if not lost then env.history:Add({ kind = mail.kind, name = mail.plain or mail.name, units = 1 }) end
    end
    function env.visits() return _G.LPShotsDB and _G.LPShotsDB.mail or {} end
    function env.last() local v = env.visits() return v[#v] end
    function env.text() return table.concat(env.last().lines, "\n") end
    function env.verdict() return table.concat(env.last().verdict or { "none yet" }, " / ") end
    return env
end

local function Expired(name) return { subject = "Auction expired: " .. name, item = { 277044, 1 }, kind = "expired", name = name } end
local function Sold(name) return { subject = "Auction successful: " .. name, money = 9000, invoice = "seller", name = name, kind = "sold" } end
local function Bought(name) return { subject = "Auction won: " .. name, item = { 4304, 20 }, invoice = "buyer", name = name, kind = "buy" } end

T.section("everything recorded", function()
    local env = setup()
    env.inbox = { Expired("Cover"), Expired("Cover"), Sold("Helm"), Bought("Leather") }
    T.eq("nothing before the mailbox opens", #env.visits(), 0)
    env.handler("MAIL_INBOX_UPDATE")
    T.eq("an inbox told of at the login is no visit", #env.visits(), 0)
    env.show()
    for _ = 1, 4 do env.empty(1) env.pass(0.3) end
    env.handler("MAIL_CLOSED")
    T.eq("no verdict at once", env.verdict(), "none yet")
    env.handler("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 17)
    env.pass(2)
    T.eq("the verdict", env.verdict(), "OK: 4 auction mails emptied, 4 recorded, 4 requests")
    T.check("who emptied it", env.text():find("TakeInboxItem(1, 1) by Postal: ", 1, true) ~= nil, env.text())
    T.check("the first inbox has the days left", env.text():find("(told, 4): 1 expired Cover 1x277044 (29.5000 days left); 2 ", 1, true) ~= nil, env.text())
    T.check("what LazyProf says of it", env.text():find("LazyProf: mailbox this session", 1, true) ~= nil)
    T.eq("one visit", #env.visits(), 1)
    T.check("said in the chat", tostring(env.chat[1]):find("LPShots, mailbox: OK", 1, true) ~= nil)
end)

T.section("mails that were not recorded are named", function()
    local env = setup()
    env.inbox = { Expired("Cover"), Expired("Cover"), Sold("Helm") }
    env.show()
    env.empty(1) env.pass(0.3)
    env.empty(1, true) env.pass(0.3)
    env.empty(1, true) env.pass(0.3)
    env.handler("MAIL_CLOSED")
    env.pass(2)
    T.eq("the verdict", env.verdict(), "WRONG: 3 auction mails emptied, 1 recorded, 3 requests; not recorded: 1 expired Cover, 1 sold Helm")
end)

T.section("the inbox changes and the game does not say so", function()
    local env = setup()
    env.inbox = { Expired("Cover"), Expired("Hood") }
    env.show()
    env.empty(1, true, true)
    env.pass(0.3)
    T.check("seen all the same", env.text():find("inbox (seen, not told, 1): 1 expired Hood", 1, true) ~= nil, env.text())
    env.handler("MAIL_CLOSED")
    env.pass(2)
    T.check("and judged", env.verdict():find("not recorded: 1 expired Cover", 1, true) ~= nil, env.verdict())
end)

T.section("the last mail goes as the mailbox closes: said at the next visit, after a reload too", function()
    local env = setup()
    env.inbox = { Expired("Cover"), Sold("Helm") }
    env.show()
    env.empty(1)
    _G.TakeInboxMoney(1)
    env.handler("MAIL_CLOSED")
    env.inbox = {}
    env.handler("PLAYER_LOGOUT")
    T.eq("this visit", env.verdict(), "OK: 1 auction mails emptied, 1 recorded, 2 requests")
    T.check("what was still there", env.text():find("still in the mailbox: 1 sold Helm", 1, true) ~= nil, env.text())
    local saved = _G.LPShotsDB

    env = setup(saved)
    env.who, env.guid = "Main", "P-2"
    env.show()
    env.handler("MAIL_CLOSED") env.pass(2)
    T.eq("another character: nothing of it", env.verdict(), "NOT SEEN: no auction mail was emptied")
    env = setup(saved)
    env.show()
    env.handler("MAIL_CLOSED") env.pass(2)
    T.check("the same one", env.verdict():find("WRONG: in the mailbox at the end of the last visit, not there now and never recorded: 1 sold Helm", 1, true) ~= nil, env.verdict())

    -- Recorded, but only after the last look: nothing to say.
    env = setup()
    env.inbox = { Sold("Helm") }
    env.show()
    _G.TakeInboxMoney(1)
    env.handler("MAIL_CLOSED")
    env.history:Add({ kind = "sold", name = "Helm" })
    env.pass(2)
    T.eq("nothing left over", next(env.last().left) == nil or env.last().left["sold Helm"], 0)
end)

T.section("an inbox told short for a moment is no loss", function()
    local env = setup()
    env.inbox = { Expired("Cover"), Sold("Helm") }
    env.show()
    local full = env.inbox
    env.inbox = {}
    env.handler("MAIL_INBOX_UPDATE")
    env.inbox = full
    env.handler("MAIL_INBOX_UPDATE")
    env.handler("MAIL_CLOSED") env.pass(2)
    T.eq("the verdict", env.verdict(), "NOT SEEN: no auction mail was emptied")
end)

T.section("letters, sales still to come, stacks", function()
    local env = setup()
    env.inbox = { { subject = "My secret words", money = 5, item = { 1, 1 } },
        { subject = "Auction successful: Vest", invoice = "seller_temp_invoice", name = "Vest" },
        { subject = "Auction expired: Leather (20)", item = { 4304, 20 }, kind = "expired", plain = "Leather" } }
    env.show()
    T.check("no word of a letter", env.text():find("secret", 1, true) == nil and env.text():find("1 a letter", 1, true) ~= nil, env.text())
    T.check("no sender either", env.text():find("Somebody", 1, true) == nil)
    env.empty(3)
    table.remove(env.inbox, 1)
    env.handler("MAIL_INBOX_UPDATE")
    env.handler("MAIL_CLOSED") env.pass(2)
    T.eq("only the stack counts, by its name", env.verdict(), "OK: 1 auction mails emptied, 1 recorded, 1 requests")
end)

T.section("what is kept", function()
    local env = setup()
    for _ = 1, 15 do
        env.show()
        env.handler("MAIL_CLOSED") env.pass(2)
    end
    T.eq("twelve visits", #env.visits(), 12)
    env.show()
    for i = 1, 900 do env.handler("MAIL_FAILED", i) end
    T.eq("six hundred lines and a word", #env.last().lines, 601)
    env.pass(60)
    local before = #env.timers
    env.pass(60)
    T.eq("one look at a time", #env.timers, before)
    env.handler("MAIL_CLOSED") env.pass(2)
    T.eq("none after the mailbox closed", #env.timers, 0)
    -- Values that cannot be read, and a game without the functions: no error.
    env = setup({ mail = "damaged" })
    _G.issecretvalue = function(value) return type(value) == "string" end
    env.inbox = { Expired("Cover") }
    T.check("secret values", pcall(env.show) and env.text():find("cannot be read", 1, true) ~= nil, env.text())
    _G.issecretvalue = nil
    _G.GetInboxNumItems = function() error("no") end
    T.check("an inbox that fails", pcall(env.handler, "MAIL_INBOX_UPDATE"))
end)

T.finish()
