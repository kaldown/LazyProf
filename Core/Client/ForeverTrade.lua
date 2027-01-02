-- Core/Client/ForeverTrade.lua
-- What the WoW Forever client says of the player's trade, for the history
-- (Modules/History/Recorder.lua), and where a tooltip shows some of it: methods
-- added to the LazyProf.Client that Forever.lua made. It only listens: nothing
-- is sent, bought, posted or changed here.
--
--   Client:StartCrafts({ onCast = function(spellId) end,
--                        onResult = function(itemId, units, operationId) end })
--   Client:StartLogout(onLogout)   onLogout() at a logout or reload, while the
--                                  saved variables can still be changed
--
--   Client:StartMail({ onTake = function(take) end, onUpdate = function(inbox) end,
--                      onFailed = function() end, onClosed = function() end,
--                      onSucceeded = function() end | nil, onOpened = function() end | nil,
--                      onSkip = function(why) end | nil })
--                                  what is taken out of mail of the auction house
--   Client:StartAuctions({ onPost = function(post, why) end, onCreated = function(auctionId) end,
--                          onAsked = function() end, onRefused = function() end,
--                          onRow = function(count, total) end, onRowStopped = function() end,
--                          onPaid = function(paid) end })
--                                  what is put up at the auction house and what a purchase cost
--   Client:StartAuctionEnds({ onCancelAsked = function(auctionId, fee, itemId) end,
--                             onCancelled = function(auctionId) end, onExpired = function(auctionId) end,
--                             onNotice = function(kind, text, auctionId) end,
--                             onOwnedAsked = function() end, onOwned = function(rows, unread) end })
--                                  how an auction of his ends, and the list of them
--   Client:StartItemTooltip(function(itemId) return { { title, color },
--                           { left, right, color }, ... } | nil end)
--                                  a block of our own at the end of an item's tooltip, asked for
--                                  each time one is shown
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
-- `missing`. where: the name of the table the functions are in, or nil for global ones.
local function Hook(hooks, missing, where)
    for name, fn in pairs(hooks) do
        local ok
        if where then
            ok = pcall(hooksecurefunc, _G[where], name, fn)
        else
            ok = pcall(hooksecurefunc, name, fn)
        end
        if not ok then missing[#missing + 1] = (where and where .. "." or "") .. name end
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
--           buyout | nil, delay | nil = the invoice's buyout and moneyDelay as they come,
--           buyers = false | nil: the invoice names no other player, so there were several
--                 (MailFrame.lua:792-794); a name itself is never handed over,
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
--     sale brings bid + deposit - consignment (:832-836). Of the player's name only
--     whether there is one is looked at. No code of Blizzard's uses buyout and moneyDelay:
--     one that cannot be read is left out, the mail counts all the same.
-- GetInboxText is never asked: it may mark the mail as read.
local function ReadHead(index)
    local _, _, sender, subject, money, cod, daysLeft, itemCount = GetInboxHeaderInfo(index)
    if not Want(subject, "string") then return nil end
    local kind, name, player, bid, buyout, deposit, cut, delay, _, _, count = GetInboxInvoiceInfo(index)
    local named = (issecretvalue and issecretvalue(player)) or player ~= nil
    local head = {
        subject = subject, money = Want(money, "number") or 0, cod = Want(cod, "number") or 0,
        daysLeft = Want(daysLeft, "number"), hasItems = (Want(itemCount, "number") or 0) > 0,
        invoice = Want(kind, "string"), name = Want(name, "string"), bid = Want(bid, "number"),
        deposit = Want(deposit, "number"), cut = Want(cut, "number"), count = Want(count, "number"),
        buyout = Number(buyout), delay = Number(delay), named = named,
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
        mail.buyout, mail.delay = head.buyout, head.delay
        if not head.named then mail.buyers = false end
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
--   MAIL_CLOSED. (MailInfoDocumentation.lua:94-118) MAIL_SUCCESS (itemID | nil, :147-155): a
--   request was done; it does not say which, a letter sent has it too (MailFrame.lua:153).
--   Seen in game: MAIL_CLOSED does not come when the window is closed (ten of ten visits).
--   MAIL_SHOW: the mailbox was opened; the first MAIL_INBOX_UPDATE of the visit comes after it.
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

    local missing = Listen({ { "MAIL_INBOX_UPDATE" }, { "MAIL_FAILED" }, { "MAIL_CLOSED" }, { "MAIL_SUCCESS" },
                             { "MAIL_SHOW" } }, function(_, event)
        if event == "MAIL_FAILED" then return callbacks.onFailed() end
        if event == "MAIL_CLOSED" then return callbacks.onClosed() end
        if event == "MAIL_SUCCESS" then return callbacks.onSucceeded and callbacks.onSucceeded() end
        if event == "MAIL_SHOW" then return callbacks.onOpened and callbacks.onOpened() end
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

-- The auction house -------------------------------------------------------------

-- post = { item, name | nil, units, price | nil = the buyout, bid | nil = both copper for ONE
--          unit, duration = 1 | 2 | 3 | nil, deposit | nil = copper for all units,
--          several = true | nil: more than one of an item that does not stack, so each can
--          become an auction of its own }: he asked to put this up. nil and why: he did, but
--          it cannot be read; an answer to it will come all the same.
-- The answers. None says to which post it belongs: the one who listens brings them together.
-- onCreated(auctionId | nil): an auction of his was created.
-- onAsked(): the game asks whether he is sure; nothing is created until he confirms, which is
--          a post again. onRefused(): it was not accepted.
-- onRow(count, total): of a row of auctions that one post makes so many are created.
--          onRowStopped(): the rest of the row is not.
-- paid = { item, units, total = copper for all units }: a purchase the game has confirmed.
--
-- Everything here is documented in Blizzard_APIDocumentationGenerated/
-- AuctionHouseDocumentation.lua (AHD below).

-- A price in copper; none for 0 (Blizzard's sell frame makes nil of it as well,
-- Blizzard_AuctionHouseUI/Shared/Blizzard_AuctionHouseItemSellFrame.lua:443-456).
local function Price(value)
    value = Want(value, "number")
    return value and value > 0 and value or nil
end

-- What a posting call was made with. Raises when the item is not there or a value cannot
-- be read: a listing without its buyout would read as one with a bid alone.
--   location: an item location; C_Item.GetItemID and GetItemName take it
--   (ItemDocumentation.lua:551, :831).
local function ReadPost(location, duration, quantity, bid, buyout)
    local item, units = Units(C_Item.GetItemID(location)), Units(quantity)
    if not (item and units) then error("no item or no number of units", 0) end
    local post = { item = item, units = units, price = Price(buyout), bid = Price(bid) }
    duration = Units(duration)
    post.duration = duration and duration <= 3 and duration or nil
    -- (The name of this very item, as it can have a suffix; else that of its kind.)
    for _, read in ipairs({ function() return C_Item.GetItemName(location) end,
                            function() return (Client:GetItemInfo(item)) end }) do
        local ok, name = pcall(function() return Want(read(), "string") end)
        if ok and name and name ~= "" then
            post.name = name
            break
        end
    end
    return post
end

-- The buyout and item of an auction, or nil: { itemKey = { itemID }, buyoutAmount | nil }
-- (AHD:132-145, :1580-1591). Raises when it cannot be read.
local function ReadBuyout(auctionId)
    local info = Want(C_AuctionHouse.GetAuctionInfoByID(auctionId), "table")
    if info then return Units(Want(info.itemKey, "table").itemID), Price(info.buyoutAmount) end
end

-- Posting. PostItem(location, duration, quantity, bid | nil, buyout | nil) and
-- PostCommodity(location, duration, quantity, unitPrice) (AHD:864-901), all prices for one
-- unit (the sell frame multiplies them by the quantity, ...ItemSellFrame.lua:437-441).
-- When the game asks back, the same arguments come once more with ConfirmPostItem /
-- ConfirmPostCommodity (AHD:94-121; ...ItemSellFrame.lua:505-511); a question that is
-- declined brings nothing.
--   AUCTION_HOUSE_AUCTION_CREATED (auctionID; AHD:1114): not used by Blizzard's own window
--   but for a line in the chat.
--   AUCTION_HOUSE_POST_WARNING, AUCTION_HOUSE_POST_ERROR (no values; AHD:1207-1217): the
--   question whether he is sure, and "cannot be posted" with nothing but Okay
--   (Blizzard_AuctionHouseFrame.lua:100-131). Whether they come within the posting call
--   (it answers needsConfirmation itself) or after it is not documented.
--   AUCTION_MULTISELL_UPDATE (createdCount, totalToCreate), AUCTION_MULTISELL_FAILURE
--   (AHD:1313-1338): the row of auctions of several units; done when both numbers are equal
--   (...ItemSellFrame.lua:105-116). How often "created" comes for a row is not documented.
-- The deposit is asked for here, the only thing that is: neither call nor event has it.
-- CalculateItemDeposit(location, duration, quantity), CalculateCommodityDeposit(itemID,
-- duration, quantity) (AHD:11-43), for all units.
--
-- Buying. A material: StartCommoditiesPurchase(itemID, quantity) asks for the price,
-- COMMODITY_PRICE_UPDATED (one, all units; AHD:1363) says it, ConfirmCommoditiesPurchase(
-- itemID, quantity) buys at it, COMMODITY_PURCHASE_SUCCEEDED or _FAILED answers without
-- saying what (Blizzard_AuctionHouseBuyDialog.lua:139-166, :263). A dearer price in between
-- is confirmed once more. The last total before the confirming counts, when that is of the
-- item and units the price was asked for. A price does not say what it is for: while one
-- asked for before it is still to come, none counts.
-- A single item: PlaceBid(auctionID, amount) with its buyout (AHD:852;
-- Blizzard_AuctionHouseFrame.lua:10-22), answered by AUCTION_HOUSE_PURCHASE_COMPLETED
-- (auctionID; AHD:1219). A smaller amount is a bid: nothing is bought by it.
function Client:StartAuctions(callbacks)
    -- stacks: whether all units become one auction. calculate(post, location): the deposit.
    local function Posted(stacks, calculate, location, duration, quantity, bid, buyout)
        local ok, post = pcall(ReadPost, location, duration, quantity, bid, buyout)
        if not ok then return callbacks.onPost(nil, "it cannot be read: " .. tostring(post)) end
        post.several = not stacks and post.units > 1 or nil
        if post.duration then
            local asked, deposit = pcall(calculate, post, location)
            post.deposit = asked and Number(deposit) or nil
        end
        callbacks.onPost(post)
    end
    local function Item(...)
        Posted(false, function(post, location)
            return C_AuctionHouse.CalculateItemDeposit(location, post.duration, post.units)
        end, ...)
    end
    local function Commodity(location, duration, quantity, unitPrice)
        Posted(true, function(post)
            return C_AuctionHouse.CalculateCommodityDeposit(post.item, post.duration, post.units)
        end, location, duration, quantity, nil, unitPrice)
    end

    local started      -- what the price was asked for: { item, units }
    local quote        -- the last total the game named, copper
    local unanswered = 0 -- how many times a price was asked for and none came yet
    local confirmed    -- the purchase of a material that waits for its answer (as `paid`)
    local buyouts = {} -- [auction id] = the purchase that waits for its answer (as `paid`)

    local missing = Listen({ { "AUCTION_HOUSE_AUCTION_CREATED" }, { "COMMODITY_PRICE_UPDATED" },
        { "COMMODITY_PRICE_UNAVAILABLE" }, { "COMMODITY_PURCHASE_SUCCEEDED" }, { "COMMODITY_PURCHASE_FAILED" },
        { "AUCTION_HOUSE_PURCHASE_COMPLETED" }, { "AUCTION_HOUSE_POST_WARNING" }, { "AUCTION_HOUSE_POST_ERROR" },
        { "AUCTION_MULTISELL_UPDATE" }, { "AUCTION_MULTISELL_FAILURE" } },
    function(_, event, ...)
        local first, second = ...
        local paid
        if event == "AUCTION_HOUSE_AUCTION_CREATED" then
            return callbacks.onCreated(Number(first))
        elseif event == "AUCTION_HOUSE_POST_WARNING" then
            return callbacks.onAsked()
        elseif event == "AUCTION_HOUSE_POST_ERROR" then
            return callbacks.onRefused()
        elseif event == "AUCTION_MULTISELL_UPDATE" then
            local count, total = Number(first), Number(second)
            return count and total and callbacks.onRow(count, total)
        elseif event == "AUCTION_MULTISELL_FAILURE" then
            return callbacks.onRowStopped()
        elseif event == "COMMODITY_PRICE_UPDATED" then
            quote, unanswered = Number(second), math.max(0, unanswered - 1)
        elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
            unanswered = math.max(0, unanswered - 1)
            quote = nil
        elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
            local id = Number(first)
            if id then paid, buyouts[id] = buyouts[id], nil end
        else
            if event == "COMMODITY_PURCHASE_SUCCEEDED" then paid = confirmed end
            started, quote, confirmed, unanswered = nil, nil, nil, 0
        end
        if paid then callbacks.onPaid(paid) end
    end)
    Hook({
        PostItem = Item,
        ConfirmPostItem = Item,
        PostCommodity = Commodity,
        ConfirmPostCommodity = Commodity,
        -- (Its price is still to come: the last one was for something else.)
        StartCommoditiesPurchase = function(itemId, quantity)
            started, quote = { item = Number(itemId), units = Number(quantity) }, nil
            unanswered = unanswered + 1
        end,
        ConfirmCommoditiesPurchase = function(itemId, quantity)
            local item, units = Number(itemId), Number(quantity)
            local same = unanswered == 0 and started and item == started.item and units == started.units
            confirmed = same and item and units and units > 0 and quote and quote > 0
                and { item = item, units = units, total = quote } or nil
        end,
        PlaceBid = function(auctionId, amount)
            local id, total = Number(auctionId), Number(amount)
            if not id then return end
            local ok, item, buyout = pcall(ReadBuyout, id)
            buyouts[id] = ok and item and buyout and buyout == total and { item = item, units = 1, total = total } or nil
        end,
    }, missing, "C_AuctionHouse")
    return missing
end

-- How an auction ends -----------------------------------------------------------

-- onCancelAsked(auctionId, fee | nil, itemId | nil): he asked to cancel this one. fee = copper
--          on top of the deposit, which is lost as well. It can still be refused.
-- onCancelled(auctionId), onExpired(auctionId): it was cancelled, it ran out.
-- onNotice(kind, text | nil, auctionId | nil): the game's own message about an auction, of every
--          kind (Enum.AuctionHouseNotification: 0 bid placed, 1 removed, 2 won, 3 outbid, 4 sold,
--          5 expired). text = as it came: taken for the name of the item, not seen in game yet.
-- onOwnedAsked(): the list of his own auctions was asked for, by the game's window or another
--          addon; never by LazyProf.
-- onOwned(rows, unread): that list, when all of it is there. rows[i] = { auction = id, item | nil,
--          status = "active" | "sold" | what else came | nil, units | nil, left | nil = seconds,
--          bid | nil, buyout | nil = copper as the list has them }. A row without a readable id
--          is left out; unread = how many those were: with any, an auction that is not in rows
--          can be there all the same. The bidder is not read.
-- A value of an event that cannot be read is nil, the auction's id too: that something ended is
-- told all the same.
--
-- AHD as above:
--   CancelAuction(ownedAuctionID), GetCancelCost(ownedAuctionID) (AHD:60, :225; asked by
--   Blizzard's dialog just before, Blizzard_AuctionHouseFrame.lua:77-98).
--   AUCTION_CANCELED, AUCTION_HOUSE_AUCTIONS_EXPIRED (auctionID; AHD:1104, :1125),
--   AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION (notification, text, auctionID | nil; AHD:1262),
--   which comes with the auction house closed too (Blizzard_ChatFrameUtil.lua:3-20).
--   QueryOwnedAuctions(sorts) asks the server (AHD:914), OWNED_AUCTIONS_UPDATED (no values;
--   AHD:1485) answers, HasFullOwnedAuctionResults() says whether that is all (AHD:761),
--   GetOwnedAuctions() gives the rows (OwnedAuctionInfo; AHD:591, :1687-1701).
-- Verify in game: that the fee is still told right after the cancel was sent, whether a notice
-- of a sale or an expiry has its id, and whether buyoutAmount is for one unit or for all.

-- The item of an auction, or nil. Raises when it cannot be read.
local function ReadAuctionItem(auctionId)
    local info = Want(C_AuctionHouse.GetAuctionInfoByID(auctionId), "table")
    return info and Units(Want(info.itemKey, "table").itemID)
end

local function ReadStatus(status)
    if (issecretvalue and issecretvalue(status)) or status == nil then return nil end
    if status == Enum.AuctionStatus.Sold then return "sold" end
    if status == Enum.AuctionStatus.Active then return "active" end
    return status
end

-- One row as described above; nil without a readable id. Raises when it is no row.
local function ReadOwnedRow(info)
    local auction = Number(Want(info, "table").auctionID)
    if not auction then return nil end
    local ok, item = pcall(function() return Number(Want(info.itemKey, "table").itemID) end)
    return { auction = auction, item = ok and item or nil, status = ReadStatus(info.status),
             units = Number(info.quantity), left = Number(info.timeLeftSeconds),
             bid = Number(info.bidAmount), buyout = Number(info.buyoutAmount) }
end

-- All rows and how many were left out, or nil while the list is not complete. Raises when it
-- cannot be read.
local function ReadOwned()
    if not Want(C_AuctionHouse.HasFullOwnedAuctionResults(), "boolean") then return nil end
    local rows, unread = {}, 0
    for _, info in ipairs(Want(C_AuctionHouse.GetOwnedAuctions(), "table")) do
        local ok, row = pcall(ReadOwnedRow, info)
        if ok and row then rows[#rows + 1] = row else unread = unread + 1 end
    end
    return rows, unread
end

function Client:StartAuctionEnds(callbacks)
    local missing = Listen({ { "AUCTION_CANCELED" }, { "AUCTION_HOUSE_AUCTIONS_EXPIRED" },
        { "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" }, { "OWNED_AUCTIONS_UPDATED" } },
    function(_, event, ...)
        local first, second, third = ...
        if event == "AUCTION_CANCELED" then
            callbacks.onCancelled(Number(first))
        elseif event == "AUCTION_HOUSE_AUCTIONS_EXPIRED" then
            callbacks.onExpired(Number(first))
        elseif event == "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" then
            local ok, text = pcall(Want, second, "string")
            callbacks.onNotice(Number(first), ok and text or nil, Number(third))
        elseif event == "OWNED_AUCTIONS_UPDATED" then
            local ok, rows, unread = pcall(ReadOwned)
            if ok and rows then callbacks.onOwned(rows, unread) end
        end
    end)
    Hook({
        CancelAuction = function(auctionId)
            local id = Number(auctionId)
            if not id then return end
            local ok, fee = pcall(function() return C_AuctionHouse.GetCancelCost(id) end)
            local read, item = pcall(ReadAuctionItem, id)
            callbacks.onCancelAsked(id, ok and Number(fee) or nil, read and item or nil)
        end,
        QueryOwnedAuctions = function() callbacks.onOwnedAsked() end,
    }, missing, "C_AuctionHouse")
    for _, name in ipairs({ "GetCancelCost", "GetAuctionInfoByID", "HasFullOwnedAuctionResults", "GetOwnedAuctions" }) do
        local ok, fn = pcall(function() return C_AuctionHouse[name] end)
        if not (ok and fn) then missing[#missing + 1] = "C_AuctionHouse." .. name end
    end
    return missing
end

-- Item tooltips -----------------------------------------------------------------

-- TooltipDataProcessor.AddTooltipPostCall(type, func): func(tooltip, data) after the client
-- has filled a tooltip of that type, and before it is shown in its new size
-- (Blizzard_SharedXMLGame/Tooltip/TooltipDataHandler.lua:199, :298-300). It is called for
-- every tooltip there is, so also for the comparisons beside one: only the two a player
-- hovers or opens from a link get lines (as in Blizzard_PTRFeedback_Tooltips.lua:87-92).
-- data.id is the item (TooltipUtil.lua:9-37, GetDisplayedItem). Whatever fails,
-- the tooltip stays as it was.
-- The title is a line in the font of a tooltip's first one (GameTooltipHeaderText). The lines
-- are used again for the next item, so its own font goes back when the tooltip is emptied (as
-- Blizzard_AuctionHouseBuyDialog.lua:47 puts one back).
-- Verify in game: that the lines stand at the auction house too, and that no line of another
-- tooltip is bigger afterwards.
local GOLD = { 1, 0.82, 0 }
local bigger = {}   -- [tooltip] = { line = font string, font = what it had } while one is changed
local hooked = {}   -- [tooltip] = true

local function PutFontBack(tooltip)
    local was = bigger[tooltip]
    bigger[tooltip] = nil
    if was then was.line:SetFontObject(was.font) end
end

local function Enlarge(tooltip, color)
    if not hooked[tooltip] then
        tooltip:HookScript("OnTooltipCleared", function() pcall(PutFontBack, tooltip) end)
        hooked[tooltip] = true
    end
    -- A line still changed was not put back by the hook (another addon can replace that
    -- script): it goes back now, before it would stay bigger under another item.
    PutFontBack(tooltip)
    local line = tooltip:GetLeftLine(tooltip:NumLines())
    local font = line:GetFontObject()
    if not (font and GameTooltipHeaderText) then return end
    bigger[tooltip] = { line = line, font = font }
    line:SetFontObject(GameTooltipHeaderText)
    line:SetTextColor(color[1], color[2], color[3])
end

function Client:StartItemTooltip(rowsOf)
    local function Extend(tooltip, data)
        if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
        if issecretvalue and issecretvalue(data) then return end
        local itemId = Number(data.id)
        if not itemId or itemId <= 0 then return end
        for i, row in ipairs(rowsOf(itemId) or {}) do
            if i == 1 then tooltip:AddLine(" ") end
            local color = row.color
            if row.title then
                tooltip:AddLine(row.title, color[1], color[2], color[3])
                pcall(Enlarge, tooltip, color)
            else
                tooltip:AddDoubleLine(row.left, row.right, GOLD[1], GOLD[2], GOLD[3], color[1], color[2], color[3])
            end
        end
    end
    local ok = pcall(function()
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(...) pcall(Extend, ...) end)
    end)
    return ok and {} or { "TooltipDataProcessor.AddTooltipPostCall" }
end
