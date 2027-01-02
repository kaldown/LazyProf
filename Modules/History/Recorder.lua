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
--   R:OnPost(post, why)  something was put up at the auction house. Its answers:
--                        R:OnCreated(auctionId), R:OnAnswer(what) (asked back, refused),
--                        R:OnRow(count, total), R:OnRowStopped() (as ForeverTrade.lua has them)
--   R:OnCancelAsked(auctionId, fee, itemId), R:OnCancelled(auctionId), R:OnExpired(auctionId),
--   R:OnNotice(kind, text, auctionId)   how an auction of his ended (as ForeverTrade.lua has them)
--   R:OnOwnedAsked(), R:OnOwned(rows, unread)   the list of his own auctions
--   R:OnPaid(paid)       a purchase there went through: its price waits in the save for the
--                        mail (History:NotePaid)
--   R:Start also notes how many cancels the save lost at its opening (History:Removed)
--   R:Note(text)         adds to the notes of this session, with the time of day
--   R:Mailbox() -> text | nil   what was asked for in the mailbox this session, what the game
--                        answered and what still waits; nil when nothing was asked for
--   R:Notes() -> list    the last 80 notes as text, the oldest first; not to be changed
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
-- record = { kind = "craft", id, recipe = recipe id, crafts = n,
--                                         id: its own number (History:NextId); the lots of its
--                                         items carry it. Absent in records of before it was,
--            item, name, units            what they gave, all crafts together,
--            time, last                   server time of the first and the last craft,
--            order = true, sellTo = "vendor" | "auction" | "disenchant", cost
--                                         only when an order counted them: how it sells the
--                                         recipe, and what one craft costs with the order's
--                                         ways at the prices of now, owned materials too,
--            vendor                       what a vendor pays for one item (0: nothing),
--            listing, listingDays         the auction price of one item before the cut, and
--                                         how old it is,
--            spent = { copper, about, lacks, parts = { { item, n, copper, from }, ... } } }
--                                         what the reagents of all of them cost him, and each
--                                         reagent (copper, about, lacks, and from = the crafts
--                                         made ones came from: HistoryCosts)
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
-- { kind = "sold", name, item, units, price, cut, deposit, received, cost, costAbout, from,
--   daysLeft, buyout, delay, buyers }
--     the money of a sale. price: of all units, before the cut. received: what the mail
--     held (price - cut + deposit). An invoice without a count is of one unit. Without an
--     invoice price, cut and deposit are absent, and units too when the subject does not
--     say them.
--     item: only when his records or recipes know exactly one of that name (History:Id).
--     With item and units they leave the costs, the oldest first (HistoryCosts.Leave).
--     cost: what ALL the units had cost him, costAbout (true | false) whether an estimate
--     is in it; both absent when that is not known for every one of them.
--     from = { { craft = id of a craft record, n = units }, ... }: the crafts they came from, as
--     far as that is known, so it can name fewer units than were sold; absent without any.
--     buyout, delay: the invoice's, as they come. buyers = false: it names no buyer, so there
--     were several; absent else.
-- { kind = "buy", item, name, units, paid, max, last, daysLeft }
--     units of one attachment. paid: their share of the price of the mail; they go into
--     the costs with it. When the invoice does not say price and units, or says fewer units
--     than the mail holds: what the purchase itself cost, matched by item, units (when the
--     subject says them) and how many of it are still to be taken (History:TakePaid).
--     Neither, or two purchases at two prices fit: absent, and nothing into the costs.
--     A price of the invoice uses up the remembered purchase, that of the same total first.
--     Limit: a single item won by a bid, in a mail without a readable invoice, can take the
--     price of an earlier buyout of the same item whose mail was not taken yet. So can the
--     rest of a purchase nothing is known of, when its first stacks were taken before a
--     reload, the subject does not say the units and the earlier one was of just as many.
--     max: the max price of one unit in his shopping orders of that moment, the lowest of
--     the recipes with crafts left; absent when one of them has none, or none needs it.
--     Purchases of one item at one price a unit and with one max, at most 10 minutes
--     between them, are one record, also over a reload (time the first, last the last;
--     daysLeft of the first). Those without `paid` are not put together.
-- { kind = "expired" | "cancelled", item, name, units, daysLeft }
--     one attachment that came back. The costs stay as they are: he has it again.
-- A listing, one record for each post the game says an auction was created of:
-- { kind = "list", item, name, units, price, bid, duration = 1 | 2 | 3, deposit, auction,
--   several, posted, auctions = { id, ... }, ah, listing, listingDays, cost = { low, high, about } }
--     price: the buyout, absent when it has only a bid; both for one unit. deposit: for all
--     units that were posted. auction: its id, the first one of a row.
--     several: true for a row (an auction for each unit), false for one auction of all units.
--     posted: the units he asked to put up, never changed after: a row that stopped has fewer
--     `units`, while `deposit` is of the posted ones. Both absent in records of before they were.
--     auctions: the ids of all of a row in the order they came, those that could be read;
--     absent in records of before it was. ah: the auctioneer's house when it was posted
--     (`house` is his own). listing, listingDays: as in `craft`, at that moment. cost: what one
--     of his crafted units of the item had cost him then, the cheapest and the dearest (about:
--     an estimate is in it); absent without one, or when the cost of any is not known.
--     units: of several units of an item that does not stack, as many as the game says were
--     created (all that were posted while it does not count them), each an auction of its
--     own; absent when the row stopped, or another row was posted, before that was known.
--     An answer of the game does not say which post it is to. So a post waits until it was
--     created, asked back ("are you sure"; confirming is a post again) or refused, and an
--     auction is recorded only while all that waits is the same. An auction created without
--     a post is no record.
--     What is lost by that: when an answer never comes, or comes after the next post, no
--     listing is recorded until every answer has come, or else until 30 seconds after the
--     post it is missing for and 4 seconds after the last post it could be for instead. (So
--     while less than 4 seconds are between his posts, it goes on.) A row waits for one
--     answer a unit, until the game has counted it to its end or stopped it; without a
--     count, 30 seconds from its last sure answer. A post that could not be read: until 4
--     seconds after its last answer.
--     Limit: when answers come more than 4 seconds after their posts and later posts are
--     made in between, one can be taken for that of a later post: a listing with another
--     one's auction id, or one that was not created. That is so only after the 30 seconds.
--     Another limit, which needs no slow answer: when "created" for a unit of a row comes
--     after the row was counted to its end, and something was posted in between, it is taken
--     for the answer to that post.
-- { kind = "unlisted", why, item, units, auction }
--     something was put up, or an auction created, that no `list` record tells of. item, units,
--     auction: where known. One lost auction can leave two of them. why =
--       "answer"      no answer came for sure: time is when it was posted
--       "unread"      a post that cannot be read
--       "nopost"      created, and no post is known for it
--       "which"       created, and more than one post waited
--       "unreadable"  created, and its post cannot be read
--     A post the game asked back or refused leaves none, but for one that cannot be read.
-- What the game said of an auction that was there, as it said it. What follows from it is not
-- worked out here, and nothing is brought together with a listing or a mail:
-- { kind = "ended", via = "cancel" | "expire" | "notice", auction, item, name, fee, notice, asked }
--     cancel: the game's word for it, which it also says of an auction that ran out, in the
--     second of the notice of its expiry (seen in game 2026-12-26). asked = true: he asked for it in
--     this session at most 10 seconds before; only then fee = copper on top of the deposit, and
--     item, when the game told them.
--     The game also says it of many auctions that are not his (hundreds in two minutes, seen
--     2026-12-27). So one he did not ask for is recorded only when a record of any character names
--     the auction (History:Names), or as soon as one does in this session, then with the moment it
--     was said at: nothing can be made of it before that. The others are counted in one note, among
--     them one with the number 0. One whose number cannot be read is always recorded.
--     expire: it ran out. notice: the game's message, notice = its kind (1 removed, 4 sold,
--     5 expired; no others are kept), name = its text as it came, item by that name as for a
--     sale. auction is absent when the game told none that can be read.
--     A cancel or an expire of one auction is recorded once. Of notices each is, as a stack can
--     sell in parts and the rest of it expire: only one of the same kind and auction at most 5
--     seconds after the last recorded one is taken for the same. One without auction is always
--     recorded.
-- { kind = "owned", asked, up = { [id] = left }, sold = { [id] = left }, unread,
--   other = { { auction, item, units, bid, buyout, left, status }, ... } }
--     the complete list of his auctions when the game showed it. up: all that are active, sold:
--     all that are sold, whoever has a record of them; left = seconds as the list has them,
--     false when it does not say. other: those among them no `list` record of this character
--     names, with what the list says; also any with another status (as it came), which are in
--     neither up nor sold, even when a record names them.
--     asked: when the game was asked for it. Of questions without an answer the first one counts,
--     as the list may be the answer to that, and only for 60 seconds: a question after them is a
--     first one again. Absent when none counts.
--     unread: rows that could not be read, absent for none; an auction that is not in the list
--     may be one of them.
--     Written when ids, status or unread differ from the last one of this character, or when
--     this one has `asked` and that one has none, or it lacks an auction of a `list` record of
--     this character and was asked for over a minute (and a second a unit) after that post, as no
--     list before: then the same list shows that the new auction is gone.
--     (Not known after a reload: that a listing from before the last list got another auction.)
--   (and time, char, house: History:Add; time is when it was taken.) daysLeft: of the mail,
--   as the game gives it. Prices are copper and may be a fraction in `paid`.
--   Nobody's name but the item's is in a record or a note.
local ADDON_NAME, LazyProf = ...

local R = {}
LazyProf.Recorder = R

local MAX_NOTES = 80
local SAME_RECORD = 600   -- seconds between two crafts, or two purchases, of one record
local POST_WAITS = 30     -- seconds a post waits for its auction to be created
local ANSWER_TIME = 4     -- seconds after which a post is taken for answered, when it is only
                          -- not known whether the answer that came was its own
local CANCEL_WAITS = 10   -- seconds a cancel he asked for waits until the game says it is done
local NOTICE_REPEAT = 5   -- seconds in which the same notice again is the one before, told twice
local ASKED_WAITS = 60    -- seconds a question for his list can be the one a list answers
local NOTICES = { [1] = true, [4] = true, [5] = true }   -- the kinds that are an auction's end
local FLUSH_AFTER = 1.1   -- a little over the second HistoryCrafts waits for a result

local notes = {}
local log = LazyProf.HistoryCrafts.New()
local takes = LazyProf.HistoryTakes.New()
local mailbox = { asked = 0, again = 0, recorded = 0, looks = 0, done = 0, refused = 0, closed = 0 }   -- of this session
local flushPending = false
local captured = {}       -- [profKey] = true: its book was looked at for an unknown spell
local purchases = nil     -- his `buy` records of the last 10 minutes, the oldest first; nil
                          -- until the first purchase of the session
local waiting = {}        -- the posts without an answer, the oldest first (see OnPost)
local row = nil           -- the last post of several units, as in `waiting`
local answered = nil      -- the last question or refusal without a post: { at, what }
local opened = {}         -- the purchase mails he took a part of, the last one last:
                          -- { { index, key, there, of }, ... } (see Opened)
local latest = {}         -- [recipe id] = its record that may still grow, or false
local asks = {}           -- [auction id] = { fee, item }: a cancel he asked for
local ownedAsked = nil    -- when his list was asked for, while no answer came
local index = nil         -- what this character's records hold (see Index)
local foreign = {}        -- the cancels of auctions no record names: [auction id] = { id, time = when
                          -- the game said it, at = the time of day, nth }
local tally = { n = 0, said = 0 }   -- of those: how many there are and were, place = that of their
                          -- note among the notes | nil without one

---------------------------------------------------------------------------
-- Notes
---------------------------------------------------------------------------
function R:Note(text)
    notes[#notes + 1] = date("%H:%M:%S") .. " " .. text
    if #notes > MAX_NOTES then
        table.remove(notes, 1)
        if tally.place then tally.place = tally.place > 1 and tally.place - 1 or nil end
    end
end

function R:Notes()
    return notes
end

-- Notes what can come again and again, but not twice in a row.
local function NoteOnce(text)
    local last = notes[#notes]
    if not (last and last:sub(-#text) == text) then R:Note(text) end
end

-- The one note of all cancels in `foreign`, kept where it stands. Without one left it goes.
local function NoteForeign()
    if tally.n == 0 then
        if tally.place then table.remove(notes, tally.place) end
        tally.place = nil
        return
    end
    local first, last = tally.first, tally.last
    if not (first and last) then
        for _, one in pairs(foreign) do
            if not first or one.nth < first.nth then first = one end
            if not last or one.nth > last.nth then last = one end
        end
        tally.first, tally.last = first, last
    end
    local text = "cancelled, not asked for: " .. tally.n .. (tally.n == 1 and " auction" or " auctions")
        .. " that no record names, not recorded: " .. first.id .. " at " .. first.at
        .. (last ~= first and " to " .. last.id .. " at " .. last.at or "")
    if tally.place then
        notes[tally.place] = notes[tally.place]:sub(1, 9) .. text   -- (the time of day stays)
    else
        R:Note(text)
        tally.place = #notes
    end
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

-- Reads the book of the profession window that is open, once a session, and again when a
-- reset of the settings took the saved books: a craft can come before the profit view ever
-- read it. Returns whether there is something new to look at.
local function ReadOpenBook()
    if not LazyProf.Client:IsOpen() then return false end
    local profKey = LazyProf.Client:GetLine()
    if not profKey or captured[profKey] and LazyProf.ProfitBook:All()[profKey] then return false end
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
-- made: what OnCast put into the log; id: of the record the craft is kept in.
local function Spend(made, units, id)
    local C, costs = LazyProf.HistoryCosts, LazyProf.History:Costs()
    local recipe, uses, parts = made.recipe, {}, {}
    for _, reagent in ipairs(made.current and recipe.reagents or {}) do
        local itemId, n = reagent.itemId, reagent.count
        if type(n) == "number" and n >= 1 then
            local use = C.Use(costs, itemId, n, Guard("the price of item " .. itemId, PriceOfNow, itemId))
            uses[#uses + 1] = use
            parts[#parts + 1] = { item = itemId, n = n, copper = use.copper, from = use.from }
        end
    end
    local total
    if recipe.odd and not recipe.fixed then
        total = { about = false, lacks = true }
    else
        local keeps = made.output and not recipe.odd
        total = C.Craft(costs, made.output, keeps and units or nil, uses, made.time, id)
    end
    return { copper = total.copper, about = total.about, lacks = total.lacks, parts = parts }
end

---------------------------------------------------------------------------
-- The record
---------------------------------------------------------------------------
-- Whether a saved record has the numbers that are added to: a damaged one is left as it is.
local function Sound(value) return type(value) == "number" and value >= 0 and value < math.huge end
local function SoundOrNil(value) return value == nil or Sound(value) end

local function SoundFrom(from)
    if from == nil then return true end
    if type(from) ~= "table" then return false end
    for _, craft in ipairs(from) do
        if not (type(craft) == "table" and Sound(craft.craft) and Sound(craft.n)) then return false end
    end
    return true
end

local function CanGrow(record)
    local spent = record.spent
    if not (Sound(record.crafts) and Sound(record.last) and SoundOrNil(record.units)
            and type(spent) == "table" and type(spent.parts) == "table"
            and SoundOrNil(spent.copper) and (spent.copper or spent.lacks)) then
        return false
    end
    for _, part in ipairs(spent.parts) do
        if not (type(part) == "table" and Sound(part.n) and SoundOrNil(part.copper) and SoundFrom(part.from)) then
            return false
        end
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

-- The crafts of both lists, each once with all its units; either can be nil.
local function AddFrom(all, from)
    if not all then return from end
    for _, craft in ipairs(from or {}) do
        local same
        for _, other in ipairs(all) do
            if other.craft == craft.craft then same = other end
        end
        if same then same.n = same.n + craft.n else all[#all + 1] = craft end
    end
    return all
end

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
            same.from = AddFrom(same.from, part.from)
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
    -- (The id first: the lot the costs get carries it.)
    local record = Running(made)
    local id = record and Sound(record.id) and record.id or H:NextId()
    local spent = Spend(made, units, id)
    if record then
        record.id = id
        record.crafts, record.units, record.last = record.crafts + 1, Plus(record.units, units), made.time
        AddSpent(record.spent, spent)
        H:Touch()
    else
        record = { kind = "craft", id = id, recipe = made.id, crafts = 1, item = item, units = units,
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
    if item and not record.name then
        record.name = Guard("the item's name", ItemName, item)
        if record.name then H:Touch() end
    end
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

-- Whether both tables hold the same values.
local function Equal(one, other)
    for key, value in pairs(one) do if other[key] ~= value then return false end end
    for key in pairs(other) do if one[key] == nil then return false end end
    return true
end

-- Units of each item in the mail.
local function There(mail)
    local there = {}
    for _, attached in pairs(mail.items) do there[attached.item] = (there[attached.item] or 0) + attached.n end
    return there
end

-- The mail this take is out of, across all takes of it: every take reads it again, and it
-- holds less each time. It is the same mail when it is in the same place, looks the same and
-- holds just what the recorded takes left of it. In another place it may be the same or not:
-- then it only keeps that nothing was found for its first units (in doubt no price).
--   there = { [item] = units not recorded yet }
--   of = { [item] = its remembered purchase, false when none was found for its first units }
local function Opened(take)
    local there, of = There(take.mail), {}
    for i = #opened, 1, -1 do
        local mail = opened[i]
        if not next(mail.there) then
            table.remove(opened, i)
        elseif mail.key == take.mail.key and Equal(mail.there, there) then
            if mail.index == take.index then return mail end
            for item, paid in pairs(mail.of) do if paid == false then of[item] = false end end
        end
    end
    local mail = { index = take.index, key = take.mail.key, there = there, of = of }
    opened[#opened + 1] = mail
    return mail
end

-- What the purchase itself cost for these units, or nil. They are used up by asking.
-- told: whether the invoice says the price.
local function PaidThen(mail, attached, from, rest, told)
    -- (What is left of a purchase nothing is known of can be as many units as another one.)
    if from.of[attached.item] == false and not told then return nil end
    local units = mail.units and (told or mail.units >= rest) and mail.units or nil
    local copper, of = LazyProf.History:TakePaid(attached.item, attached.n,
        { rest = rest, units = units, total = told and mail.bid or nil, of = from.of[attached.item] or nil })
    from.of[attached.item] = of or false
    return copper
end

-- from: the mail as Opened gives it.
local function RecordBuy(mail, attached, from)
    local H, now, item = LazyProf.History, LazyProf.Client:Now(), attached.item
    local rest = from.there[item]
    from.there[item] = rest > attached.n and rest - attached.n or nil
    local told = PaidFor(mail, attached.n)
    local known = Guard("the price at the purchase", PaidThen, mail, attached, from, rest, told ~= nil)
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
            H:Touch()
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
                   daysLeft = mail.daysLeft, buyout = mail.buyout, delay = mail.delay, buyers = mail.buyers }
    local how
    if sold.item and sold.units then
        local left = LazyProf.HistoryCosts.Leave(H:Costs(), sold.item, sold.units)
        sold.from = left.from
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
        record, how = RecordBuy(mail, mail.items[slot], take.opened)
    else
        record = LazyProf.History:Add({ kind = mail.type, item = mail.items[slot].item, name = mail.name,
                                        units = mail.items[slot].n, daysLeft = mail.daysLeft })
    end
    local text = { what .. " recorded: item " .. tostring(record.item) .. ", units " .. tostring(record.units) }
    for _, key in ipairs(VALUES) do
        if record[key] then text[#text + 1] = key .. " " .. record[key] end
    end
    if mail.daysLeft then text[#text + 1] = "days left " .. mail.daysLeft end
    if mail.buyout then text[#text + 1] = "buyout " .. mail.buyout end
    if mail.delay then text[#text + 1] = "delay " .. mail.delay end
    if record.buyers == false then text[#text + 1] = "several buyers" end
    if mail.invoice then text[#text + 1] = "count " .. tostring(mail.count) end
    text[#text + 1] = how
    R:Note(table.concat(text, ", "))
end

local function TakeText(take)
    return "mail (" .. take.mail.type .. ", " .. tostring(take.mail.name) .. ", " .. take.slot .. ")"
end

local function NoteDropped(dropped, why)
    for _, take in ipairs(dropped) do R:Note(TakeText(take) .. " not recorded: " .. why) end
end

function R:Mailbox()
    if mailbox.asked == 0 then return nil end
    local text = "mailbox this session: asked for " .. mailbox.asked .. " things, " .. mailbox.again .. " of them again; shown as taken "
        .. mailbox.recorded .. "; the inbox changed " .. mailbox.looks .. " times; the game said done " .. mailbox.done .. ", refused "
        .. mailbox.refused .. ", closed " .. mailbox.closed
    local waiting = {}
    for i, take in ipairs(takes:Waiting()) do waiting[i] = TakeText(take) end
    return text .. "; still waiting " .. #waiting .. (waiting[1] and ": " .. table.concat(waiting, ", ") or "")
end

local function KeepDone(done)
    mailbox.recorded = mailbox.recorded + #done
    for _, take in ipairs(done) do Guard("keeping the mail", RecordTake, take) end
end

function R:OnTake(take)
    if take.mail.type == "bought" then take.opened = Opened(take) end
    local waits, old, done = takes:Take(take, GetTime())
    mailbox.asked, mailbox.again = mailbox.asked + 1, mailbox.again + (waits and 0 or 1)
    KeepDone(done)
    NoteDropped(old, "no answer came")
    if not waits then NoteDropped({ take }, "asked for already") end
end

function R:OnInbox(inbox)
    local done, old = takes:Update(inbox, GetTime())
    mailbox.looks = mailbox.looks + 1
    KeepDone(done)
    NoteDropped(old, "no answer came")
end

-- Something was taken that is not for the history: noted, but not again and again.
local function OnSkip(why)
    NoteOnce("mail not looked at: " .. why)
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

local function SamePost(post, other)
    return post and other and post.item == other.item and post.units == other.units and post.price == other.price
        and post.bid == other.bid and post.duration == other.duration
end

-- What this character's records say of auctions, read from the save once a session and kept
-- up from then on: { listed = { [auction id] = true } of the `list` records, ended = { [EndKey] =
-- time of the last such record }, holds = what the last `owned` record holds (Holds) | nil,
-- asked = whether that one says when it was asked for, tells = { [moment] = { [auction id |
-- "not known"] = true } }: a list has to be asked for after that moment to tell that these auctions
-- are gone; only what no kept list was asked for late enough to tell }.
local function Table(value) return type(value) == "table" and value or {} end

-- { [auction id] = status, unread = n }: two lists that hold the same are the same list.
local function Holds(owned)
    local holds = { unread = Sound(owned.unread) and owned.unread or 0 }
    for id in pairs(Table(owned.up)) do holds[id] = "active" end
    for id in pairs(Table(owned.sold)) do holds[id] = "sold" end
    for _, other in ipairs(Table(owned.other)) do
        local id = Table(other).auction
        if Sound(id) then holds[id] = other.status or "not known" end
    end
    return holds
end

-- What makes two `ended` records the same: via and auction, of a notice its kind too. nil
-- without an auction.
local function EndKey(record)
    if not record.auction then return nil end
    return tostring(record.via) .. " " .. (record.via == "notice" and tostring(record.notice) .. " " or "")
        .. tostring(record.auction)
end

-- The ledger takes a list that lacks an auction as telling that it is gone only when it was asked
-- for this much later than the post (Ledger.lua, POST_TAKES).
local POST_TAKES = 60
local function TellsAfter(record)
    return Sound(record.time) and record.time + POST_TAKES
        + (Sound(record.posted) and record.posted or Sound(record.units) and record.units or 1) or nil
end

-- An auction of this record (nil: its id is not known) was put up.
local function Await(of, record, auctionId)
    local moment = TellsAfter(record)
    if not moment then return end
    of.tells[moment] = of.tells[moment] or {}
    of.tells[moment][auctionId or "not known"] = true
end

-- Whether a list asked for then that holds this tells that an auction is gone of which no kept
-- list tells it.
local function Tells(of, asked, holds)
    for moment, ids in pairs(of.tells) do
        if asked > moment then
            for id in pairs(ids) do
                if not holds[id] then return true end
            end
        end
    end
    return false
end

-- A list asked for then was kept.
local function Told(of, asked)
    for moment in pairs(of.tells) do
        if asked > moment then of.tells[moment] = nil end
    end
end

local function Index()
    if index then return index end
    local found, char = { listed = {}, ended = {}, tells = {} }, LazyProf.CharStore:Guid()
    for _, record in ipairs(LazyProf.History:Records()) do
        if record.char ~= char then
            -- (Another character's.)
        elseif record.kind == "list" then
            Await(found, record, Sound(record.auction) and record.auction or nil)
            if Sound(record.auction) then found.listed[record.auction] = true end
            for _, id in ipairs(Table(record.auctions)) do
                if Sound(id) then
                    found.listed[id] = true
                    Await(found, record, id)
                end
            end
        elseif record.kind == "ended" and record.auction then
            found.ended[EndKey(record)] = Sound(record.time) and record.time or 0
        elseif record.kind == "owned" then
            found.holds, found.asked = Holds(record), Sound(record.asked)
            if found.asked then Told(found, record.asked) end
        end
    end
    index = found
    return index
end

-- Keeps that an auction ended, but not a second time; what: it in words, with its values.
local function Ended(record, what)
    record.kind = "ended"
    local writable, reason = LazyProf.History:Writable()
    if not writable then return R:Note(what .. " not recorded: " .. reason) end
    local key, ended, now = EndKey(record), Index().ended, LazyProf.Client:Now()
    local last = key and ended[key]
    if last and (record.via ~= "notice" or now - last <= NOTICE_REPEAT) then
        return R:Note(what .. " not recorded: it is already")
    end
    LazyProf.History:Add(record)
    if key then ended[key] = now end
    R:Note(what .. " recorded")
end

local NOT_ASKED = "cancelled, not asked for: auction "

-- The game said "cancelled" of an auction no record names.
local function Foreign(auctionId)
    if foreign[auctionId] then return end
    tally.n, tally.said = tally.n + 1, tally.said + 1
    local one = { id = auctionId, time = LazyProf.Client:Now(), at = date("%H:%M:%S"), nth = tally.said }
    foreign[auctionId] = one
    tally.first, tally.last = tally.n > 1 and tally.first or one, one
    NoteForeign()
end

-- To be called when a record may have come to name this auction (nil: none): what the game said of it
-- before is recorded then.
local function Named(auctionId)
    local one = auctionId and foreign[auctionId]
    if not (one and LazyProf.History:Names(auctionId)) then return end
    foreign[auctionId], tally.n = nil, tally.n - 1
    if tally.first == one then tally.first = nil end
    if tally.last == one then tally.last = nil end
    NoteForeign()
    Ended({ via = "cancel", auction = auctionId, time = one.time }, NOT_ASKED .. auctionId)
end

-- This `list` record was added, or got this auction (nil: its id cannot be read).
local function Listed(record, auctionId)
    local known = Index()
    Await(known, record, auctionId)
    if not auctionId then return end
    known.listed[auctionId] = true
    LazyProf.History:Name(auctionId)
    Named(auctionId)
end

-- Keeps that a listing was lost. facts = { item, units, auction, time }, what is known.
local function Unlisted(why, facts)
    facts.kind, facts.why = "unlisted", why
    Guard("keeping that a listing was lost", LazyProf.History.Add, LazyProf.History, facts)
    Guard("a cancel of before", Named, facts.auction)
end

-- What one of his crafted units of the item cost him, as the header says.
local function CostOfNow(itemId)
    local of = LazyProf.HistoryCosts.Of(LazyProf.History:Costs(), itemId)
    if of and of.low and not of.lacks then return { low = of.low, high = of.high, about = of.about } end
end

-- waiting = { { post | nil when it cannot be read, posted = when,
--               time = the same as server time, ah = the auctioneer's house then,
--               at = when it was posted, surely answered or counted last,
--               latest = when the last post was made whose answer may be the missing one,
--               left = how many times "created" may still come for it, seen = how many times
--               it surely came, count = units created as the game counts a row, record,
--               done = when no answer had to come any more (a row at its end, an answered
--               post that cannot be read), doubt = true: an answer may have been its }, ... }
-- There are as many as answers are missing. Which ones they are is not always known: then
-- the oldest stay, and `latest` says how new the missing one can be.

local function Over(wait)
    local now = GetTime()
    if wait.done and (wait.seen > 0 or wait.doubt) then
        -- (The last answer of a row can come with its last count.)
        if wait.post and not wait.doubt then return now > wait.done end
        return now > wait.latest + ANSWER_TIME
    end
    return now > wait.at + POST_WAITS and now > wait.latest + ANSWER_TIME
end

-- Gives up the posts nothing was heard of for too long; all = true: every one that waits.
local function DropOld(all)
    for i = #waiting, 1, -1 do
        local wait = waiting[i]
        if all or Over(wait) then
            table.remove(waiting, i)
            if not wait.post and wait.seen == 0 then
                Unlisted("answer", { time = wait.time })
            elseif wait.post and not wait.record then
                Unlisted("answer", { item = wait.post.item, units = wait.post.units, time = wait.time })
                R:Note("listing not recorded: " .. (wait.doubt and "its answer is not known for sure: " or "no answer came: ")
                    .. PostText(wait.post))
            end
        end
    end
end

-- Whether it makes no difference which of the waiting posts an answer is to.
local function Certain()
    for _, wait in ipairs(waiting) do
        if wait.doubt or #waiting > 1 and not SamePost(wait.post, waiting[1].post) then return false end
    end
    return true
end

-- An answer was taken for this post's, but may have been that of any other one that waits.
local function Doubt(answeredPost)
    for _, wait in ipairs(waiting) do
        wait.doubt = true
        wait.latest = math.max(wait.latest, answeredPost and answeredPost.latest or 0)
    end
end

function R:OnPost(post, why)
    DropOld()
    self:Note(post and "posted: " .. PostText(post) or "a post is not looked at: " .. tostring(why))
    local asked = answered
    answered = nil
    if asked and asked.at == GetTime() then
        -- The question came out of the posting call itself, before the call was told of. The
        -- one it was taken for still waits.
        if asked.wait then
            if asked.wait.left <= 0 then table.insert(waiting, asked.place, asked.wait) end
            asked.wait.left, asked.wait.doubt = asked.left, true
        end
        return self:Note("listing not recorded: " .. asked.what)
    end
    if not post then Unlisted("unread", {}) end
    local now = GetTime()
    local wait = { post = post, time = LazyProf.Client:Now(), ah = LazyProf.Client:AuctionHouseKey(true), posted = now,
                   at = now, latest = now, seen = 0,
                   left = not post and math.huge or post.several and post.units or 1 }
    waiting[#waiting + 1] = wait
    if not post or post.several then
        -- While a row goes on it is not known whose the next counts are.
        for _, other in ipairs(waiting) do
            if other == row and (row.count or 0) < row.post.units then
                if row.record then
                    row.record.units = nil
                    LazyProf.History:Touch()
                end
                row, wait.doubt = nil, true
                return
            end
        end
        row = post and wait or nil
    end
end

-- The game asked back or refused: what waits is not created by this post.
function R:OnAnswer(what)
    DropOld()
    local certain, now, found = Certain(), GetTime(), nil
    for i, wait in ipairs(waiting) do
        -- The one posted in this very frame; else the last when all are the same, or the one
        -- the least is expected of (then more is expected than can come, never less), the
        -- last of those.
        if not wait.record then
            local best = waiting[found]
            if not best or wait.posted == now or best.posted ~= now and (certain or wait.left <= best.left) then found = i end
        end
    end
    local left = found and waiting[found].left
    local inCall = not found or waiting[found].posted ~= now
    local wait = waiting[found]
    if wait then
        -- (A row can stand for the answers of several posts.)
        wait.left = certain and 0 or wait.left - 1
        if wait.left <= 0 then table.remove(waiting, found) end
    end
    if inCall then answered = { at = now, what = what, wait = wait, place = found, left = left } end
    if not certain or inCall then Doubt(wait) end
    self:Note(what .. (wait and wait.post and certain and ": " .. PostText(wait.post) or ""))
end

-- As many units as were created, as far as the game counts them.
local function CountRow(wait)
    if not (wait.count and wait.record) then return end
    wait.record.units = math.max(wait.count, wait.seen)
    LazyProf.History:Touch()
end

function R:OnRow(count, total)
    if not (row and row.post.units == total) then return end
    row.count, row.at = count, GetTime()
    if count >= total then row.done = GetTime() end
    CountRow(row)
end

function R:OnRowStopped()
    local wait = row
    row = nil
    if not wait then return end
    if wait.record then
        if not wait.count then
            wait.record.units = nil
            LazyProf.History:Touch()
        end
        CountRow(wait)
    end
    wait.done = GetTime()
    -- (In doubt it can stand for the answers of other posts.)
    if not wait.doubt then wait.left = (wait.count or wait.seen) - wait.seen end
    for i = #waiting, 1, -1 do
        if waiting[i] == wait and wait.left <= 0 then table.remove(waiting, i) end
    end
    self:Note("the row stopped: " .. (wait.count or "an unknown number") .. " of " .. wait.post.units .. " created")
end

function R:OnCreated(auctionId)
    DropOld()
    local what, wait = "auction " .. tostring(auctionId), waiting[1]
    if not wait then
        Unlisted("nopost", { auction = auctionId })
        return self:Note(what .. " not recorded: no post is known for it")
    end
    local certain = Certain()
    -- Not sure: the last one goes. When the answer of the oldest never comes, that is right,
    -- and the oldest is over in its time; else its `latest` keeps the last one in mind.
    local place = certain and 1 or #waiting
    wait = waiting[place]
    wait.left = wait.left - 1
    if not wait.post then wait.done, wait.latest = GetTime(), GetTime() end
    if wait.left <= 0 then table.remove(waiting, place) end
    if certain then
        wait.seen, wait.at = wait.seen + 1, GetTime()
    else
        Doubt(wait)
        Unlisted("which", { auction = auctionId })
        return self:Note(what .. " not recorded: more than one post waited, it is not known which it is")
    end
    if not wait.post then
        Unlisted("unreadable", { auction = auctionId })
        return self:Note(what .. " not recorded: its post cannot be read")
    end
    if wait.record then
        if auctionId then
            wait.record.auctions = wait.record.auctions or {}
            table.insert(wait.record.auctions, auctionId)
            LazyProf.History:Touch()
            Listed(wait.record, auctionId)
        end
        CountRow(wait)
        return self:Note(what .. " belongs to the listing before")
    end
    local writable, reason = LazyProf.History:Writable()
    if not writable then return self:Note(what .. " not recorded: " .. reason) end
    local record = { kind = "list", auction = auctionId, auctions = auctionId and { auctionId }, ah = wait.ah,
                     several = wait.post.several == true, posted = wait.post.units }
    for _, key in ipairs(POST_VALUES) do record[key] = wait.post[key] end
    record.listing, record.listingDays = Guard("the auction price", Listing, record.item)
    record.cost = Guard("what it had cost", CostOfNow, record.item)
    wait.record = LazyProf.History:Add(record)
    CountRow(wait)
    Listed(record, auctionId)
    self:Note(what .. " recorded: " .. PostText(record))
end

-- ", <word> <value>" when there is one.
local function With(word, value) return value ~= nil and ", " .. word .. " " .. tostring(value) or "" end

function R:OnCancelAsked(auctionId, fee, itemId)
    local ask = { fee = fee, item = itemId }
    asks[auctionId] = ask
    self:Note("cancel of auction " .. auctionId .. " asked for" .. With("fee", fee) .. With("item", itemId))
    LazyProf.History:Name(auctionId)   -- (so an answer that comes too late to be this one's is kept)
    Named(auctionId)
    C_Timer.After(CANCEL_WAITS, function()
        -- (Another one can have taken its place.)
        if asks[auctionId] ~= ask then return end
        asks[auctionId] = nil
        R:Note("cancel of auction " .. auctionId .. ": no answer came")
    end)
end

function R:OnCancelled(auctionId)
    local asked = auctionId and asks[auctionId]
    local ask = asked or {}
    if auctionId then asks[auctionId] = nil end
    if auctionId and not asked and LazyProf.History:Writable() and not LazyProf.History:Names(auctionId) then
        return Foreign(auctionId)
    end
    Ended({ via = "cancel", auction = auctionId, asked = asked and true or nil, fee = ask.fee, item = ask.item },
        (asked and "cancelled: auction " or NOT_ASKED) .. tostring(auctionId) .. With("fee", ask.fee) .. With("item", ask.item))
end

function R:OnExpired(auctionId)
    Ended({ via = "expire", auction = auctionId }, "expired: auction " .. tostring(auctionId))
    Named(auctionId)
end

function R:OnNotice(kind, text, auctionId)
    local what = "notice " .. tostring(kind) .. ": " .. tostring(text) .. ", auction " .. tostring(auctionId)
    if not (kind and NOTICES[kind]) then return self:Note(what .. " not recorded: not an auction's end") end
    Ended({ via = "notice", notice = kind, auction = auctionId, name = text,
            item = text and LazyProf.History:Id(text) }, what)
    Named(auctionId)
end

-- When his list was asked for, nil when that is too long ago.
local function OwnedAsked()
    return ownedAsked and LazyProf.Client:Now() - ownedAsked <= ASKED_WAITS and ownedAsked or nil
end

function R:OnOwnedAsked()
    ownedAsked = OwnedAsked() or LazyProf.Client:Now()
end

function R:OnOwned(rows, unread)
    local record = { kind = "owned", asked = OwnedAsked(), up = {}, sold = {}, other = {},
                     unread = unread and unread > 0 and unread or nil }
    ownedAsked = nil
    local known, recorded = Index().listed, 0
    for _, shown in ipairs(rows) do
        local id = shown.auction
        local list = shown.status == "active" and record.up or shown.status == "sold" and record.sold or nil
        if list then list[id] = shown.left or false end
        if known[id] then recorded = recorded + 1 end
        if not (list and known[id]) then
            record.other[#record.other + 1] = { auction = id, item = shown.item, units = shown.units, bid = shown.bid,
                                                buyout = shown.buyout, left = shown.left, status = shown.status }
        end
    end
    local what = "own auctions: " .. #rows .. " rows, " .. recorded .. " of them recorded"
        .. With("not read", record.unread) .. With("asked for at", record.asked and date("%H:%M:%S", record.asked))
    local writable, reason = LazyProf.History:Writable()
    if not writable then return NoteOnce(what .. ", not kept: " .. reason) end
    local holds, last = Holds(record), Index()
    if last.holds and Equal(holds, last.holds) and not (record.asked and (Tells(last, record.asked, holds) or not last.asked)) then
        return NoteOnce(what .. ", the same as before")
    end
    LazyProf.History:Add(record)
    last.holds, last.asked = holds, record.asked ~= nil
    if record.asked then Told(last, record.asked) end
    self:Note(what .. ", kept")
    for _, shown in ipairs(rows) do Named(shown.auction) end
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
-- is noted and leaves the others working. Returns whether it listens to all it should (a client
-- that listens to nothing answers no list).
local function Listen(method, ...)
    local missing = Guard(method, LazyProf.Client[method], LazyProf.Client, ...)
    for _, event in ipairs(missing or {}) do
        R:Note("this client does not know " .. event .. ": nothing of it is recorded")
    end
    return missing ~= nil and #missing == 0
end

function R:Start()
    local removed = LazyProf.History:Removed()
    if removed > 0 then
        self:Note("removed from the history: " .. removed .. " cancelled " .. (removed == 1 and "auction" or "auctions")
            .. " that no other record names")
    end
    Listen("StartCrafts", {
        onCast = function(spellId) R:OnCast(spellId) end,
        onResult = function(itemId, units, operationId) R:OnResult(itemId, units, operationId) end,
    })
    Listen("StartMail", {
        onTake = function(take) Guard("a take of the mailbox", R.OnTake, R, take) end,
        onUpdate = function(inbox) Guard("the inbox", R.OnInbox, R, inbox) end,
        onFailed = function()
            mailbox.refused = mailbox.refused + 1
            local waiting = #takes:Waiting()
            if waiting > 0 then
                R:Note("the game refused a take; " .. waiting .. (waiting == 1 and " still waits" or " still wait"))
            end
        end,
        onClosed = function()
            mailbox.closed = mailbox.closed + 1
            NoteDropped(takes:Close(), "the mailbox was closed before the inbox showed it")
        end,
        -- (The game does not say that it was closed. Until it is opened again what was asked
        -- for last can still be answered.)
        onOpened = function()
            NoteDropped(takes:Close(), "the mailbox was opened again before the inbox showed it")
        end,
        onSucceeded = function() mailbox.done = mailbox.done + 1 end,
        onSkip = OnSkip,
    })
    local auctions = Listen("StartAuctions", {
        onPost = function(post, why) Guard("a post", R.OnPost, R, post, why) end,
        onCreated = function(auctionId) Guard("keeping the listing", R.OnCreated, R, auctionId) end,
        onAsked = function() Guard("a question", R.OnAnswer, R, "the game asked back") end,
        onRefused = function() Guard("a refusal", R.OnAnswer, R, "the game refused the post") end,
        onRow = function(count, total) Guard("a row", R.OnRow, R, count, total) end,
        onRowStopped = function() Guard("a row's end", R.OnRowStopped, R) end,
        onPaid = function(paid) Guard("a purchase", R.OnPaid, R, paid) end,
    })
    local ends = Listen("StartAuctionEnds", {
        onCancelAsked = function(...) Guard("a cancel", R.OnCancelAsked, R, ...) end,
        onCancelled = function(auctionId) Guard("a cancelled auction", R.OnCancelled, R, auctionId) end,
        onExpired = function(auctionId) Guard("an expired auction", R.OnExpired, R, auctionId) end,
        onNotice = function(...) Guard("a notice", R.OnNotice, R, ...) end,
        onOwnedAsked = function() Guard("the question for his auctions", R.OnOwnedAsked, R) end,
        onOwned = function(rows, unread) Guard("his auctions", R.OnOwned, R, rows, unread) end,
    })
    if auctions and ends then Guard("since when all is recorded", LazyProf.History.MarkSince, LazyProf.History) end
    -- What waits for its result would be lost with the session: counted in the order, but
    -- its materials still held and its items without a cost. And no answer comes any more for a
    -- post that waits.
    Listen("StartLogout", function()
        R:Flush(true)
        Guard("the posts that wait", DropOld, true)
    end)
end
