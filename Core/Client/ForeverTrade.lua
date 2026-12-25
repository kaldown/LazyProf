-- Core/Client/ForeverTrade.lua
-- What the WoW Forever client says of the player's trade, for the history
-- (Modules/History/Recorder.lua): methods added to the LazyProf.Client that
-- Forever.lua made. It only listens: nothing is sent, bought, posted or
-- changed here.
--
--   Client:StartCrafts({ onCast = function(spellId) end,
--                        onResult = function(itemId, units, operationId) end })
--   Client:StartLogout(onLogout)   onLogout() at a logout or reload, while the
--                                  saved variables can still be changed
--
--   Client:StartMail({ onTake = function(take) end, onUpdate = function(inbox) end,
--                      onFailed = function() end, onClosed = function() end,
--                      onSkip = function(why) end | nil })
--                                  what is taken out of mail of the auction house
--
-- Every Start... answers the list of the events and functions it asked for and this
-- client does not know ({}: none): what they would tell is not told, the rest works.
--
-- What is handed over are plain numbers: a value the client keeps secret, or
-- one that is not what its documentation says, is not read further, and the
-- callback it is needed for is not called.
--
-- Facts cite Blizzard's UI source for this client as in Forever.lua (paths
-- under Interface/AddOns/).
local ADDON_NAME, LazyProf = ...

if LazyProf.ClientFamily ~= "forever" then return end

local Client = LazyProf.Client

-- The value when it is a number that may be read, else nil. A secret value is
-- asked about before anything else is done with it.
local function Number(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return type(value) == "number" and value or nil
end

-- A frame that listens to `events`, and those of them the client does not know:
-- registering such a one raises an error. events = { { name, unit | nil }, ... };
-- with a unit the event is asked for that unit alone.
local function Listen(events, onEvent)
    local frame, missing = CreateFrame("Frame"), {}
    for _, event in ipairs(events) do
        local name, unit = event[1], event[2]
        local ok
        if unit then
            ok = pcall(frame.RegisterUnitEvent, frame, name, unit)
        else
            ok = pcall(frame.RegisterEvent, frame, name)
        end
        if not ok then missing[#missing + 1] = name end
    end
    frame:SetScript("OnEvent", onEvent)
    return missing
end

-- Calls hooks[name] after each call of the client's function of that name, whoever
-- makes it, with the same arguments; a function the client does not have goes into
-- `missing`.
local function Hook(hooks, missing)
    for name, fn in pairs(hooks) do
        if not pcall(hooksecurefunc, name, fn) then missing[#missing + 1] = name end
    end
end

-- Logout ------------------------------------------------------------------------

-- PLAYER_LOGOUT (SystemDocumentation.lua:156-161 in
-- Blizzard_APIDocumentationGenerated) comes at a logout and at a reload, before
-- the saved variables are written: Blizzard's own windows change theirs in it
-- (Blizzard_BattlefieldMap/Mainline/Blizzard_BattlefieldMap.lua:27). AceDB uses
-- it too and may be first: LazyProf's settings can be without their defaults.
function Client:StartLogout(onLogout)
    return Listen({ { "PLAYER_LOGOUT" } }, function() onLogout() end)
end

-- Crafts ------------------------------------------------------------------------

-- The item, units and operation id of a craft result; raises when the table
-- cannot be read (the caller asks under pcall).
local function ReadResult(data)
    if issecretvalue and issecretvalue(data) then return nil end
    return Number(data.itemID), Number(data.quantity), Number(data.operationID)
end

-- The player's finished casts and what his crafts gave.
--   onCast: UNIT_SPELLCAST_SUCCEEDED (unitTarget, castGUID, spellID, castBarID;
--     Blizzard_APIDocumentationGenerated/UnitDocumentation.lua:4845-4857), asked
--     for "player" alone, so another unit token of the same character brings
--     no second one. Every spell he finishes, crafts among them: a recipe's id
--     is the id of its spell. The event is SecretWhenUnitSpellCastRestricted.
--   onResult: TRADE_SKILL_ITEM_CRAFTED_RESULT (one CraftingItemResultData;
--     TradeSkillUIDocumentation.lua:1367-1376, fields
--     TradeSkillUITypesDocumentation.lua:123-147). It names the item, not the
--     recipe. One craft can have several; Blizzard pairs them by operationID,
--     where 0 is none (Blizzard_Professions/
--     Blizzard_ProfessionsCraftingOutputLog.lua:304-329).
-- Verify in game: that the result comes for a craft on this client at all, how
-- long after the cast, and that every craft has an operation id of its own.
function Client:StartCrafts(callbacks)
    return Listen({ { "UNIT_SPELLCAST_SUCCEEDED", "player" }, { "TRADE_SKILL_ITEM_CRAFTED_RESULT" } },
    function(_, event, ...)
        if event == "UNIT_SPELLCAST_SUCCEEDED" then
            local spellId = Number((select(3, ...)))
            if spellId then callbacks.onCast(spellId) end
        else
            local ok, itemId, units, operationId = pcall(ReadResult, (...))
            if ok and itemId and itemId > 0 and units and units > 0 then
                callbacks.onResult(itemId, units, operationId or 0)
            end
        end
    end)
end

-- The mailbox -------------------------------------------------------------------

-- take  = { index = place in the inbox, slot = attachment index | "money",
--           inbox = the inbox at this moment, the same table for all takes of one call,
--           mail = mail }: something was asked for. Whether it is really given shows in a
--           later inbox (Modules/History/Takes.lua).
-- mail  = { key = text that is the same for equal mails: subject, sender, invoice type,
--                 bid and count. For comparing only: it can hold a player's name,
--           type = "sold" | "bought" | "expired" | "cancelled",
--           name = the item's, units | nil = of the whole mail as the invoice or the
--                 subject says it, bid | nil = the price of all units together,
--           cut | nil, deposit | nil (of an invoice), money = in the mail now,
--           invoice = true | nil: it has one that can be read; count | nil = the number of
--                 units as that invoice gives it, for a note,
--           daysLeft | nil, items = { [slot] = { item = id, n = units } } = in it now }
-- units: an invoice without a count is of ONE unit (the client's own mail frame reads it
-- so: "count and count > 1", MailFrame.lua:797); not known when the count is no whole number
-- from 1 up, or when it is missing though the subject names several.
-- inbox = { total = mails, At = function(index) -> key, hasMoney, { [slot] = true } };
--           key nil: that mail cannot be read. To be asked at once, not kept.
-- onSkip(why): something was taken that is no take; why, without any name.
-- Mail that is not the auction house's, or whose values cannot be read, is no take, and
-- neither is money or an attachment that is not there. Limit: without an invoice the subject
-- alone decides, so a letter of a player with the subject "Auction successful: X" and money
-- in it counts as a sale. No value of the header is known to tell the two apart.

-- The value when it is of this type, nil for nil; raises for a secret one or another
-- type (the callers read whole mails under pcall: one bad value, no mail).
local function Want(value, kind)
    if issecretvalue and issecretvalue(value) then error("a value is secret", 0) end
    if value ~= nil and type(value) ~= kind then error("a value is no " .. kind, 0) end
    return value
end

-- A number of things, whole and at least 1, or nil.
local function Units(value)
    value = Want(value, "number")
    return value and value >= 1 and value == math.floor(value) and value or nil
end

-- What stands in the place of "%s" when `text` was made with a format; nil when it was not.
local function Filled(text, format)
    if type(format) ~= "string" then return nil end
    local before, after = format:match("^(.-)%%1?%$?s(.*)$")
    if not before or #text <= #before + #after then return nil end
    if text:sub(1, #before) ~= before or text:sub(#text - #after + 1) ~= after then return nil end
    return text:sub(#before + 1, #text - #after)
end

-- Name and units of "Thick Leather (20)"; without a number the text and nil. The client
-- writes a stack with AUCTION_MAIL_ITEM_STACK (MailFrame.lua:799), "%s (%d)" but in one
-- language.
local function Stack(text)
    local name, units = text:match("^(.+) %((%d+)%)$")
    if not name and type(AUCTION_MAIL_ITEM_STACK) == "string" then
        local between, after = AUCTION_MAIL_ITEM_STACK:match("^%%s(.-)%%d(.*)$")
        if between and #between > 0 then
            local function Plain(part) return (part:gsub("%p", "%%%0")) end
            name, units = text:match("^(.+)" .. Plain(between) .. "(%d+)" .. Plain(after) .. "$")
        end
    end
    return name or text, name and Units(tonumber(units))
end

-- Type and item text by the subject; nil when it is none of the auction house's. Where a
-- language has one text for a sale and a purchase (Korean), what is in the mail decides.
local function OfSubject(subject, hasMoney, hasItems)
    local sold, won = Filled(subject, AUCTION_SOLD_MAIL_SUBJECT), Filled(subject, AUCTION_WON_MAIL_SUBJECT)
    if sold and won then
        if hasMoney == hasItems then return nil end
        if hasMoney then won = nil else sold = nil end
    end
    if sold then return "sold", sold end
    if won then return "bought", won end
    local expired = Filled(subject, AUCTION_EXPIRED_MAIL_SUBJECT)
    if expired then return "expired", expired end
    local removed = Filled(subject, AUCTION_REMOVED_MAIL_SUBJECT)
    if removed then return "cancelled", removed end
end

local OF_INVOICE = { seller = "sold", buyer = "bought" }
local SLOTS = 16   -- ATTACHMENTS_MAX_RECEIVE (Blizzard_MailFrame/MailFrame.lua:7)

-- Header and invoice, with the key. Raises when a value cannot be read; nil without a mail.
--   GetInboxHeaderInfo: packageIcon, stationeryIcon, sender, subject, money, CODAmount,
--     daysLeft, itemCount, ... (MailFrame.lua:766).
--   GetInboxInvoiceInfo: invoiceType, itemName, playerName, bid, buyout, deposit,
--     consignment, moneyDelay, etaHour, etaMin, count, commerceAuction (MailFrame.lua:790;
--     nothing for mail without an invoice). bid is the price of all units together, and a
--     sale brings bid + deposit - consignment (:832-836). The player's name is not read.
-- GetInboxText is never asked: it may mark the mail as read.
local function ReadHead(index)
    local _, _, sender, subject, money, cod, daysLeft, itemCount = GetInboxHeaderInfo(index)
    if not Want(subject, "string") then return nil end
    local kind, name, _, bid, _, deposit, cut, _, _, _, count = GetInboxInvoiceInfo(index)
    local head = {
        subject = subject, money = Want(money, "number") or 0, cod = Want(cod, "number") or 0,
        daysLeft = Want(daysLeft, "number"), hasItems = (Want(itemCount, "number") or 0) > 0,
        invoice = Want(kind, "string"), name = Want(name, "string"), bid = Want(bid, "number"),
        deposit = Want(deposit, "number"), cut = Want(cut, "number"), count = Want(count, "number"),
    }
    head.key = table.concat({ subject, Want(sender, "string") or "", head.invoice or "", head.bid or "",
        head.count or "" }, "\n")
    return head
end

-- The mail as described above; nil and why when it is not of the auction house. Raises
-- when a value cannot be read.
--   GetInboxItem: name, id, texture, count, quality, canUse, isCurrency (MailFrame.lua:712).
local function ReadMail(index)
    local head = ReadHead(index)
    if not head then return nil, "there is no mail" end
    if head.cod > 0 then return nil, "it is paid on delivery" end
    local kind, text = OfSubject(head.subject, head.money > 0, head.hasItems)
    if head.invoice then
        kind = OF_INVOICE[head.invoice]
        if not kind then
            return nil, head.invoice == "seller_temp_invoice" and "the money of this sale is still to come"
                or "an invoice of an unknown type"
        end
    elseif not kind then
        return nil, "no invoice and no subject of the auction house"
    end
    local name, units
    if text then name, units = Stack(text) end
    local mail = { key = head.key, type = kind, name = head.name or name, units = units,
                   money = head.money, daysLeft = head.daysLeft, items = {} }
    if head.invoice then
        mail.bid, mail.cut, mail.deposit = head.bid, head.cut, head.deposit
        mail.invoice, mail.count = true, head.count
        if head.count then mail.units = Units(head.count) else mail.units = not units and 1 or nil end
    end
    for slot = 1, SLOTS do
        if HasInboxItem(index, slot) then
            local _, id, _, count, _, _, isCurrency = GetInboxItem(index, slot)
            id, count = Units(id), Units(count)
            if id and count and not Want(isCurrency, "boolean") then mail.items[slot] = { item = id, n = count } end
        end
    end
    return mail
end

local function ReadPlace(index)
    local head = ReadHead(index)
    if not head then return nil end
    local slots = {}
    for slot = 1, head.hasItems and SLOTS or 0 do
        if HasInboxItem(index, slot) then slots[slot] = true end
    end
    return head.key, head.money > 0, slots
end

-- What can be reached of the inbox: the first value, as Blizzard's "Open all" counts
-- (MailFrame.lua:1536, :1664); the second counts mails that are not sent to the client yet.
local function ReadTotal()
    return Want((GetInboxNumItems()), "number")
end

-- The inbox as described above, or nil when the number of mails cannot be read.
local function Inbox()
    local ok, total = pcall(ReadTotal)
    if not (ok and total) then return nil end
    return { total = total, At = function(index)
        if index > total then return nil end
        local read, key, hasMoney, slots = pcall(ReadPlace, index)
        if read then return key, hasMoney, slots end
    end }
end

-- The three functions something is taken with (TakeInboxMoney(index), TakeInboxItem(index,
-- slot), AutoLootMailItem(index) for all of it: MailFrame.lua:1648, :1651, :478) are called
-- by the player's clicks, "Open all" and other addons alike. They only ask the server:
-- "Open all" waits for the answer (C_Mail.IsCommandPending, :1683), so right after the call
-- the mail still holds everything. Were it gone already there would be no take.
--   MAIL_INBOX_UPDATE: the inbox changed. MAIL_FAILED (itemID | nil): a take was refused,
--   as with full bags (:1668), but a letter that could not be sent has it too (:151).
--   MAIL_CLOSED. (MailInfoDocumentation.lua:94-118)
function Client:StartMail(callbacks)
    local function Skip(why)
        if callbacks.onSkip then callbacks.onSkip(why) end
    end
    -- wanted: "money", an attachment index, or nil for all of it.
    local function Took(index, wanted, all)
        local ok, mail, why = pcall(ReadMail, Number(index))
        if not ok or not mail then return Skip(ok and why or "it cannot be read: " .. tostring(mail)) end
        local inbox = Inbox()
        if not inbox then return Skip("the number of mails cannot be read") end
        local slots = {}
        if (all or wanted == "money") and mail.money > 0 then slots[1] = "money" end
        for slot = 1, SLOTS do
            if (all or wanted == slot) and mail.items[slot] then slots[#slots + 1] = slot end
        end
        if not slots[1] then return Skip("nothing was there to take") end
        for _, slot in ipairs(slots) do
            callbacks.onTake({ index = index, slot = slot, inbox = inbox, mail = mail })
        end
    end

    local missing = Listen({ { "MAIL_INBOX_UPDATE" }, { "MAIL_FAILED" }, { "MAIL_CLOSED" } }, function(_, event)
        if event == "MAIL_FAILED" then return callbacks.onFailed() end
        if event == "MAIL_CLOSED" then return callbacks.onClosed() end
        local inbox = Inbox()
        if inbox then callbacks.onUpdate(inbox) end
    end)
    Hook({
        TakeInboxMoney = function(index) Took(index, "money") end,
        TakeInboxItem = function(index, slot) Took(index, Number(slot)) end,
        AutoLootMailItem = function(index) Took(index, nil, true) end,
    }, missing)
    return missing
end
