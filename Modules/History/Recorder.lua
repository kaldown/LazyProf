-- Modules/History/Recorder.lua
-- Turns what the game says of the player's trade into the shopping order's countdown
-- and the records of the history. It counts and records; it warns of nothing and
-- judges nothing. WoW Forever only: on other clients the adapter never calls it.
--
--   R:Start()            once, at login, after History:Open(): listens through the adapter
--   R:OnCast(spellId)    a spell of the player's was finished
--   R:OnResult(itemId, units, operationId)   items a craft of his gave
--   R:Flush(all)         keeps the crafts that are over a second old; runs by itself 1.1 s
--                        after a cast or result, one timer at a time, as long as some wait.
--                        all = true: every craft that waits, as at a logout or reload
--   R:OnTake(take), R:OnInbox(inbox)   something was asked for in the mailbox; the inbox
--                        changed (both as Core/Client/ForeverTrade.lua describes them)
--   R:OnPost(post, why), R:OnCreated(auctionId)   something was put up at the auction house;
--                        an auction of his was created (both as ForeverTrade.lua has them)
--   R:OnPaid(paid)       a purchase there went through: its price waits in the save for the
--                        mail (History:NotePaid)
--   R:Note(text)         adds to the notes of this session, with the time of day
--   R:Notes() -> list    the last 40 notes as text, the oldest first; not to be changed
--
-- A craft, step by step:
--   1. At once, when the spell is a recipe of a saved book: the order counts it by the
--      recipe id (ProfitOrder:CountCraft) before any price is read, and what shows the
--      order is drawn again by the debounced refresh. No recipe is judged for it.
--   2. Over a second later, in the order cast, with the units its result told of
--      (HistoryCrafts): its reagents leave the costs, its items go in (HistoryCosts), and
--      it becomes a record or part of one.
-- Every step is guarded: what fails is noted and stops neither the count nor the rest.
--
-- record = { kind = "craft", recipe = recipe id, crafts = n,
--            item, name, units            what they gave, all crafts together,
--            time, last                   server time of the first and the last craft,
--            order = true, sellTo = "vendor" | "auction", cost
--                                         only when an order counted them: how it sells the
--                                         recipe, and what one craft costs with the order's
--                                         ways at the prices of now, owned materials too,
--            vendor                       what a vendor pays for one item (0: nothing),
--            listing, listingDays         the auction price of one item before the cut, and
--                                         how old it is,
--            spent = { copper, about, lacks, parts = { { item, n, copper }, ... } } }
--                                         what the reagents of all of them cost him, and each
--                                         reagent (copper, about, lacks: HistoryCosts)
--   (and char, house: History:Add.) What is not known is an absent field.
--   Crafts of one recipe with at most 10 minutes between them are one record, also over a
--   reload; crafts an order counted are not put together with others. cost, vendor and
--   listing are those of the first.
--
-- What a reagent cost: what was paid, as far as that is recorded; the rest at the price of
-- now, which is a paid one at a vendor and an estimate ("about") at the auction house,
-- there of any age.
-- A recipe the book calls `odd` adds no item. What is known to be used is taken from the
-- costs; the sum is known only when the book says that this is all of it (`fixed`: an
-- enchant, which makes no item), not when a reagent is his to choose.
-- A recipe whose book is of another game build: the reagents may have changed, so none is
-- taken; the items are added with their cost not known.
--
-- Mail of the auction house, one record for each thing really taken out of it (what was
-- only asked for waits: HistoryTakes). In doubt there is no record.
-- { kind = "sold", name, item, units, price, cut, deposit, received, cost, costAbout, daysLeft }
--     the money of a sale. price: of all units, before the cut. received: what the mail
--     held (price - cut + deposit). An invoice without a count is of one unit. Without an
--     invoice price, cut and deposit are absent, and units too when the subject does not
--     say them.
--     item: only when his records or recipes know exactly one of that name (History:Id).
--     With item and units they leave the costs, the oldest first (HistoryCosts.Leave).
--     cost: what ALL the units had cost him, costAbout (true | false) whether an estimate
--     is in it; both absent when that is not known for every one of them.
-- { kind = "buy", item, name, units, paid, max, last, daysLeft }
--     units of one attachment. paid: their share of the price of the mail; they go into
--     the costs with it. When the invoice does not say price and units, or says fewer units
--     than the mail holds: their share of what the purchase itself cost, matched by item and
--     units (those of the subject, else of all attachments). Neither: absent, and nothing
--     into the costs. A price of the invoice uses up the remembered one, by the same match.
--     max: the max price of one unit in his shopping orders of that moment, the lowest of
--     the recipes with crafts left; absent when one of them has none, or none needs it.
--     Purchases of one item at one price a unit and with one max, at most 10 minutes
--     between them, are one record, also over a reload (time the first, last the last;
--     daysLeft of the first). Those without `paid` are not put together.
-- { kind = "expired" | "cancelled", item, name, units, daysLeft }
--     one attachment that came back. The costs stay as they are: he has it again.
-- A listing, one record for each auction the game says was created, with the values of the
-- last posting call before it:
-- { kind = "list", item, name, units, price, bid, duration = 1 | 2 | 3, deposit, auction }
--     price: the buyout, absent when it has only a bid; both for one unit. deposit: for all
--     units. auction: its id. One post waits at a time and each call takes its place, so one
--     declined when the game asks back is not recorded; it waits 30 seconds at most. An
--     auction created without a post is no record.
--     Limits: the event does not say what was created, so when something is posted before
--     the answer to the post before it came, that answer is taken for the later one's, and the
--     second answer for none. Several units of an item that does not stack can be created one
--     by one: one record with all units, at the first.
--   (and time, char, house: History:Add; time is when it was taken.) daysLeft: of the mail,
--   as the game gives it. Prices are copper and may be a fraction in `paid`.
--   Nobody's name but the item's is in a record or a note.
local ADDON_NAME, LazyProf = ...

local R = {}
LazyProf.Recorder = R

local MAX_NOTES = 40
local SAME_RECORD = 600   -- seconds between two crafts, or two purchases, of one record
local POST_WAITS = 30     -- seconds a post waits for its auction to be created
local FLUSH_AFTER = 1.1   -- a little over the second HistoryCrafts waits for a result

local notes = {}
local log = LazyProf.HistoryCrafts.New()
local takes = LazyProf.HistoryTakes.New()
local flushPending = false
local captured = {}       -- [profKey] = true: its book was looked at for an unknown spell
local purchases = nil     -- his `buy` records of the last 10 minutes, the oldest first; nil
                          -- until the first purchase of the session
local posted = nil        -- the post that waits: { post, at }
local latest = {}         -- [recipe id] = its record that may still grow, or false

---------------------------------------------------------------------------
-- Notes
---------------------------------------------------------------------------
function R:Note(text)
    notes[#notes + 1] = date("%H:%M:%S") .. " " .. text
    if #notes > MAX_NOTES then table.remove(notes, 1) end
end

function R:Notes()
    return notes
end

-- fn(...); an error becomes a note and the answer nil.
local function Guard(what, fn, ...)
    local ok, first, second = pcall(fn, ...)
    if ok then return first, second end
    R:Note(what .. " failed: " .. tostring(first))
    -- (At a logout the settings can be without their debug categories: Debug raises then.)
    pcall(LazyProf.Debug, LazyProf, "professions", "history: " .. what .. " failed: " .. tostring(first))
end

---------------------------------------------------------------------------
-- Which recipe a spell is
---------------------------------------------------------------------------
-- The recipe of a saved book, and whether that book is of the running game build.
local function FindRecipe(id)
    local Book = LazyProf.ProfitBook
    local old
    for _, book in pairs(Book:All()) do
        local recipe = type(book) == "table" and type(book.recipes) == "table" and book.recipes[id]
        if type(recipe) == "table" then
            if Book:Current(book) then return recipe, true end
            old = recipe
        end
    end
    return old, false
end

-- Reads the book of the profession window that is open, once a session: a craft can come
-- before the profit view ever read it. Returns whether there is something new to look at.
local function ReadOpenBook()
    if not LazyProf.Client:IsOpen() then return false end
    local profKey = LazyProf.Client:GetLine()
    if not profKey or captured[profKey] then return false end
    captured[profKey] = true
    local _, how = LazyProf.ProfitBook:Capture(profKey)
    if not how then captured[profKey] = nil end   -- (its list was not there yet)
    return how ~= nil
end

---------------------------------------------------------------------------
-- What is known of a craft
---------------------------------------------------------------------------
-- What one of a reagent counts at when nothing is recorded for it, as HistoryCosts.Use
-- takes it; nil without a price.
local function PriceOfNow(itemId)
    local now = LazyProf.Profit.PriceNow(itemId)
    local price = now.price or now.old and now.info.price
    return price and { price = price, paid = now.kind == "fixed" } or nil
end

-- What one craft costs by the plan and the ways of its order; nil when a price is missing
-- or the recipe takes other reagents by now.
local function ExpectedCost(pick, recipe)
    local P = LazyProf.ProfitPlan
    if not P.Fits(pick.plan, recipe) then return nil end
    local sum = P.Sum({ { plan = pick.plan, n = 1, ways = pick.ways, sale = { S = 0, vendorS = 0 } } }, nil, nil,
        function(itemId)
            local now = LazyProf.Profit.PriceNow(itemId)
            return now.price, now.kind
        end)
    return sum.cost and math.ceil(sum.cost)
end

local function ItemName(itemId)
    return (LazyProf.Client:GetItemInfo(itemId))
end

local function VendorValue(itemId)
    local facts = LazyProf.ProfitItems:Facts(itemId)
    return facts and facts.sell
end

local function Listing(itemId)
    local info = LazyProf.ProfitPrices:Market(itemId)
    if info.price then return info.price, info.ageDays end
end

-- Moves the craft through the costs: its reagents out, its items in.
-- made: what OnCast put into the log.
local function Spend(made, units)
    local C, costs = LazyProf.HistoryCosts, LazyProf.History:Costs()
    local recipe, uses, parts = made.recipe, {}, {}
    for _, reagent in ipairs(made.current and recipe.reagents or {}) do
        local itemId, n = reagent.itemId, reagent.count
        if type(n) == "number" and n >= 1 then
            local use = C.Use(costs, itemId, n, Guard("the price of item " .. itemId, PriceOfNow, itemId))
            uses[#uses + 1] = use
            parts[#parts + 1] = { item = itemId, n = n, copper = use.copper }
        end
    end
    local total
    if recipe.odd and not recipe.fixed then
        total = { about = false, lacks = true }
    else
        local keeps = made.output and not recipe.odd
        total = C.Craft(costs, made.output, keeps and units or nil, uses)
    end
    return { copper = total.copper, about = total.about, lacks = total.lacks, parts = parts }
end

---------------------------------------------------------------------------
-- The record
---------------------------------------------------------------------------
-- Whether a saved record has the numbers that are added to: a damaged one is left as it is.
local function Sound(value) return type(value) == "number" and value >= 0 and value < math.huge end
local function SoundOrNil(value) return value == nil or Sound(value) end

local function CanGrow(record)
    local spent = record.spent
    if not (Sound(record.crafts) and Sound(record.last) and SoundOrNil(record.units)
            and type(spent) == "table" and type(spent.parts) == "table"
            and SoundOrNil(spent.copper) and (spent.copper or spent.lacks)) then
        return false
    end
    for _, part in ipairs(spent.parts) do
        if not (type(part) == "table" and Sound(part.n) and SoundOrNil(part.copper)) then return false end
    end
    return true
end

-- The saved record of this character's last crafts of the recipe that can be added to.
local function LastSaved(id)
    local records, char = LazyProf.History:Records(), LazyProf.CharStore:Guid()
    for i = #records, 1, -1 do
        local record = records[i]
        if record.kind == "craft" and record.recipe == id and record.char == char then
            return CanGrow(record) and record or nil
        end
    end
end

-- The record this craft goes on with, or nil.
local function Running(made)
    if latest[made.id] == nil then latest[made.id] = LastSaved(made.id) or false end
    local record, pick = latest[made.id], made.pick
    if record and made.time - record.last <= SAME_RECORD
            and (record.order == true) == (pick ~= nil) and record.sellTo == (pick and pick.mode) then
        return record
    end
end

-- a + b, not known when one of them is not.
local function Plus(a, b) return a and b and a + b or nil end

local function AddSpent(all, spent)
    all.copper = Plus(all.copper, spent.copper)
    all.lacks = all.lacks or spent.lacks
    all.about = all.copper ~= nil and (all.about or spent.about)
    for _, part in ipairs(spent.parts) do
        local same
        for _, other in ipairs(all.parts) do
            if other.item == part.item then same = other end
        end
        if same then
            same.n, same.copper = same.n + part.n, Plus(same.copper, part.copper)
        else
            all.parts[#all.parts + 1] = part
        end
    end
end

local function Record(craft)
    local H, made, units = LazyProf.History, craft.recipe, craft.units
    local writable, reason = H:Writable()
    if not writable then return R:Note("craft " .. made.id .. " not recorded: " .. reason) end

    local item, pick = made.output, made.pick
    local spent = Spend(made, units)
    local record = Running(made)
    if record then
        record.crafts, record.units, record.last = record.crafts + 1, Plus(record.units, units), made.time
        AddSpent(record.spent, spent)
    else
        record = { kind = "craft", recipe = made.id, crafts = 1, item = item, units = units,
                   time = made.time, last = made.time, spent = spent }
        if pick then
            record.order, record.sellTo = true, pick.mode
            record.cost = made.current and Guard("the expected cost", ExpectedCost, pick, made.recipe) or nil
        end
        if item then
            record.vendor = Guard("the vendor value", VendorValue, item)
            record.listing, record.listingDays = Guard("the auction price", Listing, item)
        end
        latest[made.id] = H:Add(record)
    end
    if item and not record.name then record.name = Guard("the item's name", ItemName, item) end
end

---------------------------------------------------------------------------
-- The mailbox
---------------------------------------------------------------------------
-- The lowest max price of the item in this character's orders, as the header says.
local function MaxPrice(itemId)
    local picks = {}
    for profKey, record in pairs(LazyProf.CharStore:Get().professions) do
        for _, pick in ipairs(record.profitOrder and LazyProf.ProfitOrder:Get(profKey).picks or {}) do
            if pick.n > 0 then picks[#picks + 1] = pick end
        end
    end
    local entry = LazyProf.ProfitPlan.Maxes(picks)[itemId]
    return entry and entry.max
end

-- What was paid for n units of the mail, or nil.
local function PaidFor(mail, n)
    if not (mail.bid and mail.bid > 0 and mail.units) then return nil end
    local there = 0
    for _, attached in pairs(mail.items) do there = there + attached.n end
    return there <= mail.units and mail.bid * n / mail.units or nil
end

-- This character's purchases that can still go on. The save is gone through once a session:
-- it can hold 10000 records, and "Open all" brings many purchases in a row.
local function OpenPurchases(now)
    local open, char = {}, LazyProf.CharStore:Guid()
    for _, record in ipairs(purchases or LazyProf.History:Records()) do
        if record.kind == "buy" and record.char == char and Sound(record.last) and now - record.last <= SAME_RECORD then
            open[#open + 1] = record
        end
    end
    purchases = open
    return open
end

-- The one of them that this purchase goes on with, or nil.
local function SamePurchase(bought, open)
    local house = LazyProf.Client:AuctionHouseKey()
    for i = #open, 1, -1 do
        local record = open[i]
        if record.item == bought.item and record.house == house
                and record.max == bought.max and Sound(record.paid) and Sound(record.units) then
            local one, other = record.paid * bought.units, bought.paid * record.units
            if math.abs(one - other) <= 1e-9 * other then return record end
        end
    end
end

-- What the purchase itself cost for these units, or nil. It is used up by asking.
local function PaidThen(mail, attached)
    local there = 0
    for _, other in pairs(mail.items) do
        if other.item == attached.item then there = there + other.n end
    end
    local units = mail.units and mail.units >= there and mail.units or there
    local total = LazyProf.History:TakePaid(attached.item, units, attached.n)
    return total and total * attached.n / units
end

local function RecordBuy(mail, attached)
    local H, now = LazyProf.History, LazyProf.Client:Now()
    local told, known = PaidFor(mail, attached.n), Guard("the price at the purchase", PaidThen, mail, attached)
    local how = known and not told and "the price at the purchase" or nil
    local bought = { kind = "buy", item = attached.item, name = mail.name, units = attached.n,
                     paid = told or known, max = Guard("the max price", MaxPrice, attached.item),
                     time = now, last = now, daysLeft = mail.daysLeft }
    local open = OpenPurchases(now)
    if bought.paid then
        LazyProf.HistoryCosts.Buy(H:Costs(), bought.item, bought.units, bought.paid)
        local record = SamePurchase(bought, open)
        if record then
            record.units, record.paid, record.last = record.units + bought.units, record.paid + bought.paid, now
            return bought, (how and how .. ", " or "") .. "put to the purchase before"
        end
    end
    open[#open + 1] = H:Add(bought)
    return bought, how
end

local function RecordSale(mail)
    local H = LazyProf.History
    local sold = { kind = "sold", name = mail.name, item = mail.name and H:Id(mail.name), units = mail.units,
                   price = mail.bid, cut = mail.cut, deposit = mail.deposit, received = mail.money,
                   daysLeft = mail.daysLeft }
    local how
    if sold.item and sold.units then
        local left = LazyProf.HistoryCosts.Leave(H:Costs(), sold.item, sold.units)
        if left.n < sold.units then
            how = "cost known for " .. left.n .. " of " .. sold.units
        elseif left.copper then
            sold.cost, sold.costAbout = left.copper, left.about
        end
    elseif not sold.item then
        how = "no item, or more than one, is known by this name"
    end
    return H:Add(sold), how
end

local VALUES = { "price", "cut", "deposit", "received", "paid", "max", "cost" }

-- take: one the inbox shows to be done.
local function RecordTake(take)
    local mail, slot = take.mail, take.slot
    local what = "mail (" .. mail.type .. ", " .. tostring(mail.name) .. ", " .. slot .. ")"
    local writable, reason = LazyProf.History:Writable()
    if not writable then return R:Note(what .. " not recorded: " .. reason) end
    if (mail.type == "sold") ~= (slot == "money") then
        return R:Note(what .. " not recorded: not what such a mail is for")
    end

    local record, how
    if mail.type == "sold" then
        record, how = RecordSale(mail)
    elseif mail.type == "bought" then
        record, how = RecordBuy(mail, mail.items[slot])
    else
        record = LazyProf.History:Add({ kind = mail.type, item = mail.items[slot].item, name = mail.name,
                                        units = mail.items[slot].n, daysLeft = mail.daysLeft })
    end
    local text = { what .. " recorded: item " .. tostring(record.item) .. ", units " .. tostring(record.units) }
    for _, key in ipairs(VALUES) do
        if record[key] then text[#text + 1] = key .. " " .. record[key] end
    end
    if mail.invoice then text[#text + 1] = "count " .. tostring(mail.count) end
    text[#text + 1] = how
    R:Note(table.concat(text, ", "))
end

local function NoteDropped(dropped, why)
    for _, take in ipairs(dropped) do
        R:Note("mail (" .. take.mail.type .. ", " .. tostring(take.mail.name) .. ", " .. take.slot
            .. ") not recorded: " .. why)
    end
end

function R:OnTake(take)
    local waits, old = takes:Take(take, GetTime())
    NoteDropped(old, "no answer came")
    if not waits then NoteDropped({ take }, "asked for already") end
end

function R:OnInbox(inbox)
    local done, old = takes:Update(inbox, GetTime())
    for _, take in ipairs(done) do Guard("keeping the mail", RecordTake, take) end
    NoteDropped(old, "no answer came")
end

-- Something was taken that is not for the history: noted, but not again and again.
local function OnSkip(why)
    local text, last = "mail not looked at: " .. why, notes[#notes]
    if not (last and last:sub(-#text) == text) then R:Note(text) end
end

---------------------------------------------------------------------------
-- The auction house
---------------------------------------------------------------------------
local POST_VALUES = { "item", "name", "units", "price", "bid", "duration", "deposit" }

local function PostText(post)
    local text = {}
    for _, key in ipairs(POST_VALUES) do
        if post[key] ~= nil then text[#text + 1] = key .. " " .. tostring(post[key]) end
    end
    return table.concat(text, ", ")
end

-- Whether the second call is the first one confirmed.
local function SamePost(post, other)
    return post.item == other.item and post.units == other.units and post.price == other.price
        and post.bid == other.bid and post.duration == other.duration
end

function R:OnPost(post, why)
    local before = posted and posted.post
    posted = post and { post = post, at = GetTime() } or nil
    if before and not (post and SamePost(before, post)) then
        self:Note("listing not recorded: " .. PostText(before) .. ": another was posted before it was created")
    end
    self:Note(post and "posted: " .. PostText(post) or "a post is not looked at: " .. tostring(why))
end

function R:OnCreated(auctionId)
    local waiting, what = posted, "auction " .. tostring(auctionId)
    posted = nil
    if not waiting then return self:Note(what .. " not recorded: no post is known for it") end
    if GetTime() - waiting.at > POST_WAITS then
        return self:Note(what .. " not recorded: the last post is too long ago: " .. PostText(waiting.post))
    end
    local writable, reason = LazyProf.History:Writable()
    if not writable then return self:Note(what .. " not recorded: " .. reason) end
    local record = { kind = "list", auction = auctionId }
    for _, key in ipairs(POST_VALUES) do record[key] = waiting.post[key] end
    LazyProf.History:Add(record)
    self:Note(what .. " recorded: " .. PostText(record))
end

function R:OnPaid(paid)
    local kept = LazyProf.History:NotePaid(paid)
    self:Note("purchase: item " .. paid.item .. ", units " .. paid.units .. ", total " .. paid.total
        .. (kept and ", remembered for its mail" or ", not remembered: the history cannot be written"))
end

---------------------------------------------------------------------------
-- What the client says
---------------------------------------------------------------------------
local function Schedule()
    if flushPending then return end
    flushPending = true
    C_Timer.After(FLUSH_AFTER, function()
        flushPending = false
        R:Flush()
    end)
end

-- What shows the order follows: the window by its debounced refresh (one for a row of
-- crafts and the bag changes that come with them), an open merchant's list by its own.
local function Redraw()
    if LazyProf:ProfitTabShown() then LazyProf:ScheduleShoppingListRefresh() end
    LazyProf.GuideWindow:OrderChanged()
end

function R:OnCast(spellId)
    -- (Every spell he casts comes here: one that is in no book costs a look-up each.)
    local recipe, current = FindRecipe(spellId)
    if not current and Guard("reading the recipe book", ReadOpenBook) then
        recipe, current = FindRecipe(spellId)
    end
    if not recipe then return end

    local _, pick = Guard("counting the craft", LazyProf.ProfitOrder.CountCraft, LazyProf.ProfitOrder, spellId)
    if pick then Guard("the redraw", Redraw) end
    log:Cast({ id = spellId, output = recipe.output, qmin = recipe.qmin, recipe = recipe, current = current,
               pick = pick, time = LazyProf.Client:Now() }, GetTime())
    Schedule()
    self:Note("cast " .. spellId .. " (" .. tostring(recipe.name) .. "): "
        .. (pick and "counted, " .. pick.made .. " made and " .. pick.n .. " left in the order" or "in no order"))
end

function R:OnResult(itemId, units, operationId)
    self:Note("result: item " .. itemId .. ", " .. units .. (units == 1 and " unit" or " units")
        .. ", operation " .. operationId)
    log:Result(itemId, units, operationId, GetTime())
    Schedule()
end

function R:Flush(all)
    local crafts, unused = log:Take(all and math.huge or GetTime())
    for _, result in ipairs(unused) do
        self:Note("result: " .. result.units .. " of item " .. result.item .. " not used: " .. (result.late
            and "the rest of its operation was done with before" or "no cast of a recipe that makes it"))
    end
    for _, craft in ipairs(crafts) do
        if not craft.told then
            self:Note("craft " .. craft.recipe.id .. ": no result came, " .. (craft.units
                and "the recipe's lowest yield counts (" .. craft.units .. ")" or "its units are not known"))
        end
        Guard("keeping the craft", Record, craft)
    end
    if log:Waits() then Schedule() end
end

-- Starts one listener of the adapter; one that fails, or an event the client does not know,
-- is noted and leaves the others working.
local function Listen(method, ...)
    local missing = Guard(method, LazyProf.Client[method], LazyProf.Client, ...)
    for _, event in ipairs(missing or {}) do
        R:Note("this client does not know " .. event .. ": nothing of it is recorded")
    end
end

function R:Start()
    Listen("StartCrafts", {
        onCast = function(spellId) R:OnCast(spellId) end,
        onResult = function(itemId, units, operationId) R:OnResult(itemId, units, operationId) end,
    })
    Listen("StartMail", {
        onTake = function(take) Guard("a take of the mailbox", R.OnTake, R, take) end,
        onUpdate = function(inbox) Guard("the inbox", R.OnInbox, R, inbox) end,
        onFailed = function() NoteDropped(takes:Failed(), "the game refused it") end,
        onClosed = function() NoteDropped(takes:Close(), "the mailbox was closed before the inbox showed it") end,
        onSkip = OnSkip,
    })
    Listen("StartAuctions", {
        onPost = function(post, why) Guard("a post", R.OnPost, R, post, why) end,
        onCreated = function(auctionId) Guard("keeping the listing", R.OnCreated, R, auctionId) end,
        onPaid = function(paid) Guard("a purchase", R.OnPaid, R, paid) end,
    })
    -- What waits for its result would be lost with the session: counted in the order, but
    -- its materials still held and its items without a cost.
    Listen("StartLogout", function() R:Flush(true) end)
end
