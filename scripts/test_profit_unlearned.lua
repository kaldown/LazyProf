-- scripts/test_profit_unlearned.lua
--
-- Recipes not learned yet: which of them count (each proof alone, each reason to stay
-- out, the recipes of a shopping order, the counts), what is known about getting one,
-- what that costs in gold, and the exact lines that say it.
--
-- Run from the addon root:  lua5.1 scripts/test_profit_unlearned.lua

package.path = "./?.lua;" .. package.path
local T = require("scripts.lib.check").new()

local LazyProf = {}
assert(loadfile("Core/Constants.lua"))("LazyProf", LazyProf)
assert(loadfile("Modules/Profit/Unlearned.lua"))("LazyProf", LazyProf)
assert(loadfile("Modules/Profit/Report.lua"))("LazyProf", LazyProf)   -- after it, as the addon loads them
local U = LazyProf.ProfitUnlearned

local ID, PATTERN = 100, 9000
local CURRENCY = { name = "Merchant's Favor", amount = 30 }

---------------------------------------------------------------------------
-- Which recipes count
---------------------------------------------------------------------------
local COUNTS = { "listed", "taken", "specialization", "currency", "unproven", "notInData" }

-- One recipe, not learned, with this source. `o`: what else holds (`noData`, `learned`,
-- `on`, `order`, `currency`; and the answers `blocked`, `offered`, `inStock`, `buyable`,
-- `seenAtAuction`). Returns its proof, the counts that are not 0 as text, the
-- questions asked as text.
local function Judge(source, o)
    o = o or {}
    local asked = {}
    -- `id`: what the question is about, the recipe's id or its pattern's; any other gets no.
    local function Answer(name, id)
        return function(about) asked[#asked + 1] = name; return about == id and o[name] or false end
    end
    local take, counts = U.Resolve({
        on = o.on ~= false,
        recipes = { [ID] = { id = ID, name = "A recipe" } },
        learned = o.learned and { [ID] = true } or {},
        data = o.noData and {} or { [ID] = { id = ID, name = "A recipe", source = source } },
        order = o.order and { [ID] = true } or {},
        currency = o.currency or false,
        blocked = function(recipe) return Answer("blocked", ID)(recipe.id) end,
        offered = Answer("offered", ID), inStock = Answer("inStock", PATTERN),
        buyable = Answer("buyable", PATTERN), seenAtAuction = Answer("seenAtAuction", PATTERN),
    })
    local text = {}
    for _, key in ipairs(COUNTS) do
        if counts[key] ~= 0 then text[#text + 1] = key .. "=" .. tostring(counts[key]) end
    end
    return take[ID], table.concat(text, " "), table.concat(asked, " ")
end

local function Expect(name, source, o, proof, counts, asked)
    local gotProof, gotCounts, gotAsked = Judge(source, o)
    T.eq(name .. ": proof", gotProof, proof)
    T.eq(name .. ": counts", gotCounts, counts)
    if asked then T.eq(name .. ": questions", gotAsked, asked) end
end

local function Drop(certainty, classic)
    return { type = "drop", itemId = PATTERN, certainty = certainty, classic = classic }
end
local OUT, IN = "listed=1 unproven=1", "listed=1 taken=1"

T.section("proof by the data", function()
    for _, certainty in ipairs({ "INGAME", "GUIDE", "MANUAL", "WIKI" }) do
        Expect(certainty, Drop(certainty), nil, "data", IN, "blocked")
    end
    Expect("INGAME marked classic", Drop("INGAME", true), nil, "data", IN)
    Expect("WIKI marked classic", Drop("WIKI", true), nil, nil, OUT)
    Expect("CROSS", Drop("CROSS"), nil, nil, OUT)
    Expect("DB2", Drop("DB2"), nil, nil, OUT)
    Expect("no certainty", Drop(nil), nil, nil, OUT, "blocked offered inStock seenAtAuction")
    Expect("no source at all", nil, nil, nil, OUT, "blocked offered")
end)

T.section("proof by what was seen", function()
    Expect("offered", Drop("DB2"), { offered = true }, "trainer", IN, "blocked offered")
    Expect("in stock", Drop("DB2"), { inStock = true }, "stock", IN, "blocked offered inStock")
    Expect("seen at auction", Drop("DB2"), { seenAtAuction = true }, "auction", IN)
    Expect("no pattern", { type = "trainer", certainty = "CROSS" }, { inStock = true, seenAtAuction = true },
        nil, OUT, "blocked offered")
end)

T.section("reasons to stay out", function()
    Expect("blocked", Drop("INGAME"), { blocked = true, inStock = true, offered = true }, nil,
        "listed=1 specialization=1", "blocked")
    Expect("not in the data", nil, { noData = true, offered = true }, nil, "listed=1 notInData=1", "")
    Expect("learned", Drop("INGAME"), { learned = true, order = true }, nil, "", "")
end)

T.section("sold for a currency", function()
    local source = { type = "vendor", itemId = PATTERN, currency = CURRENCY, certainty = "GUIDE" }
    Expect("setting off", source, nil, nil, "listed=1 currency=1")
    Expect("off, old auction record", source, { seenAtAuction = true }, nil, "listed=1 currency=1")
    Expect("off, in stock", source, { inStock = true }, "data", IN)
    Expect("off, buyable", source, { buyable = true }, "data", IN)
    Expect("setting on", source, { currency = true }, "data", IN)
    local unproven = { type = "vendor", itemId = PATTERN, currency = CURRENCY, certainty = "DB2" }
    Expect("unproven, off, buyable", unproven, { buyable = true, seenAtAuction = true }, "auction", IN)
    Expect("unproven, off, in stock", unproven, { inStock = true }, "stock", IN)
    Expect("unproven, on", unproven, { currency = true }, nil, OUT)
    Expect("reputation for a currency", { type = "reputation", itemId = PATTERN, currency = CURRENCY,
        certainty = "WIKI" }, nil, nil, "listed=1 currency=1")
    Expect("payable in gold too", { type = "vendor", itemId = PATTERN, currency = CURRENCY, cost = 500,
        certainty = "WIKI" }, nil, "data", IN)
end)

T.section("the shopping order", function()
    -- switched off: taken at once, nothing asked
    Expect("off, not in the data", nil, { on = false, order = true, noData = true }, "order", IN, "")
    Expect("off, proven", Drop("INGAME"), { on = false, order = true, blocked = true }, "order", IN, "")
    Expect("off, no order", Drop("INGAME"), { on = false, offered = true }, nil, "listed=1", "")
    -- switched on: its real proof when it has one, "order" when only the order keeps it
    Expect("on, data", Drop("INGAME"), { order = true }, "data", IN)
    Expect("on, trainer", Drop("DB2"), { order = true, offered = true }, "trainer", IN)
    Expect("on, stock", Drop("DB2"), { order = true, inStock = true }, "stock", IN)
    Expect("on, auction", Drop("DB2"), { order = true, seenAtAuction = true }, "auction", IN)
    Expect("on, not in the data", nil, { order = true, noData = true }, "order", IN)
    Expect("on, blocked", Drop("INGAME"), { order = true, blocked = true }, "order", IN)
    Expect("on, currency off", { type = "vendor", itemId = PATTERN, currency = CURRENCY, certainty = "GUIDE" },
        { order = true }, "order", IN)
    Expect("on, unproven", Drop("DB2"), { order = true }, "order", IN)
end)

T.section("several recipes: every one is counted once", function()
    local function No() return false end
    local take, counts = U.Resolve({
        on = true, currency = false,
        recipes = { [1] = {}, [2] = {}, [3] = {}, [4] = {}, [5] = {}, [6] = {}, [7] = {} },
        learned = { [1] = true },
        order = { [6] = true, [99] = true },   -- 99: a recipe the book does not hold
        data = { [1] = { source = Drop("INGAME") }, [2] = { source = Drop("GUIDE") },
                 [3] = { source = Drop("DB2") }, [4] = { spec = true, source = Drop("GUIDE") },
                 [5] = { source = { type = "vendor", itemId = 1, currency = CURRENCY, certainty = "GUIDE" } },
                 [6] = { source = Drop("DB2") } },
        blocked = function(recipe) return recipe.spec or false end,
        offered = No, inStock = No, buyable = No, seenAtAuction = No,
    })
    T.eq("learned one is not taken", take[1], nil)
    T.eq("proven one", take[2], "data")
    T.eq("the order's", take[6], "order")
    T.eq("one the book does not hold", take[99], nil)
    T.eq("listed", counts.listed, 6)
    T.eq("the parts are the whole", counts.taken + counts.specialization + counts.currency + counts.unproven
        + counts.notInData, counts.listed)
    T.eq("taken", counts.taken, 2)
end)

---------------------------------------------------------------------------
-- How to get one
---------------------------------------------------------------------------
-- `o`: `location`, `auction` = { price, source, ageDays, lastSeenDays }, `fee`, `offered`, `skill`.
local function Facts(source, o)
    o = o or {}
    return U.Facts({ id = ID, name = "Frostsaber Boots", skillRequired = o.skill, source = source }, {
        location = function(itemId)
            assert(itemId, "asked without an item")
            return itemId == PATTERN and o.location or nil
        end,
        auction = function(itemId)
            assert(itemId, "asked without an item")
            local a = itemId == PATTERN and o.auction or {}
            return a[1], a[2], a[3], a[4]
        end,
        fee = function(id) return id == ID and o.fee or nil end,
        offered = o.offered ~= nil and function(id) return id == ID and o.offered end or nil,
    })
end
local function Kinds(facts)
    local kinds = {}
    for i, way in ipairs(facts.ways) do kinds[i] = way.kind end
    return table.concat(kinds, " ")
end

local NAME = "Pattern: Frostsaber Boots"
local function Lines(source, o)
    o = o or {}
    local lines = U.Lines(Facts(source, o), {
        nameOf = function() if not o.noName then return o.name or NAME end end,
        profession = "Leatherworking", skill = o.have, leaves = o.leaves })
    local texts = {}
    for i, line in ipairs(lines) do texts[i] = line.text end
    return table.concat(texts, " | "), lines
end
local function Says(name, source, o, want) T.eq(name, (Lines(source, o)), want) end

local function Vendor(cost) return { type = "vendor", itemId = PATTERN, cost = cost } end
local function Reputation(cost)
    return { type = "reputation", itemId = PATTERN, cost = cost, factionName = "Nightclaw Druids", level = "Friendly" }
end
local TRAINER = { type = "trainer", npcName = "Any Leatherworking Trainer" }
local AUCTION = { 32000, "Auctionator", 0 }

T.section("facts", function()
    local facts = Facts(Reputation(950), { location = { type = "bags" }, auction = AUCTION, skill = 290 })
    T.eq("order of the ways", Kinds(facts), "stock auction reputation")
    T.eq("id", facts.id, ID)
    T.eq("name", facts.name, "Frostsaber Boots")
    T.eq("skill", facts.skill, 290)
    T.eq("stock place", facts.ways[1].location.type, "bags")
    T.eq("auction price", facts.ways[2].cost, 32000)
    T.eq("auction source", facts.ways[2].source, "Auctionator")
    T.eq("auction age", facts.ways[2].ageDays, 0)
    T.eq("faction", facts.ways[3].faction, "Nightclaw Druids")
    T.eq("level", facts.ways[3].level, "Friendly")
    T.eq("pattern", facts.ways[3].itemId, PATTERN)
    T.eq("no old record beside a price", facts.lastSeenDays, nil)
    T.eq("only an old record", Facts(Drop(), { auction = { nil, nil, nil, 12 } }).lastSeenDays, 12)
    T.eq("only an old record is no way", Kinds(Facts(Drop(), { auction = { nil, nil, nil, 12 } })), "drop")
    T.eq("currency", Kinds(Facts({ type = "vendor", itemId = PATTERN, currency = CURRENCY })), "currency")
    T.eq("world drop", Kinds(Facts({ type = "world_drop", itemId = PATTERN })), "drop")
    T.eq("a type without words", Kinds(Facts({ type = "discovery", itemId = PATTERN })), "unknown")
    T.eq("no source", Kinds(Facts(nil)), "unknown")
    local starter = Facts({ type = "starter", cost = 500 }).ways
    T.eq("comes with the profession: no pattern, no cost", #starter .. " " .. starter[1].kind .. " "
        .. tostring(starter[1].itemId) .. " " .. tostring(starter[1].cost), "1 starter nil nil")
    T.eq("a trainer was seen offering a drop", Kinds(Facts(Drop(), { fee = 500 })), "trainer drop")
    T.eq("the same without a fee", Kinds(Facts(Drop(), { offered = true })), "trainer drop")
    T.eq("a trainer recipe offered is one way", Kinds(Facts(TRAINER, { offered = true, fee = 5 })), "trainer")
end)

T.section("gold", function()
    local function Gold(source, o) return U.Gold(Facts(source, o)) end
    T.eq("stock is free", Gold(Vendor(550), { location = { type = "bank" } }), 0)
    T.eq("the cheaper way", Gold(Vendor(550), { auction = AUCTION }), 550)
    T.eq("auction alone", Gold(Drop(), { auction = AUCTION }), 32000)
    T.eq("trainer's recorded fee", Gold(TRAINER, { fee = 18000 }), 18000)
    T.eq("the data's fee first", Gold({ type = "trainer", trainingCost = 700 }, { fee = 18000 }), 700)
    T.eq("fee not known", Gold(TRAINER), nil)
    T.eq("vendor price 0 is not known", Gold(Vendor(0)), nil)
    T.eq("a currency has none", Gold({ type = "vendor", itemId = PATTERN, currency = CURRENCY }), nil)
    T.eq("a drop has none", Gold(Drop()), nil)
    T.eq("one that comes with the profession has none", Gold({ type = "starter" }), nil)
end)

T.section("lines: one way", function()
    local USE = ": use it to learn the recipe."
    Says("bags", Drop(), { location = { type = "bags" } }, "The pattern is in your bags" .. USE .. " | Or: " .. NAME .. " is a drop.")
    local function Place(name, location, want)
        T.eq(name, U.Short(Facts(Drop(), { location = location }), { nameOf = function() end,
            profession = "Leatherworking" }), want .. USE)
    end
    Place("bank", { type = "bank" }, "The pattern is in your bank")
    Place("mail", { type = "mail" }, "The pattern is in your mail")
    Place("alt", { type = "alt", character = "Kaldown" }, "The pattern is on your alt Kaldown")
    Place("elsewhere", { type = "guildBank" }, "You already own the pattern")

    local quest = { type = "quest", itemId = PATTERN }
    Says("auction", { type = "unknown", itemId = PATTERN }, { auction = AUCTION, leaves = 12600 },
        "Pattern: Frostsaber Boots, 3g 20s at the auction house (Auctionator, today). Paid back after 3 crafts.")
    local function Auction(name, auction, want)
        Says(name, { type = "unknown", itemId = PATTERN }, { auction = auction }, NAME .. ", 3g 20s at the auction house (" .. want .. ").")
    end
    Auction("auction, a day old", { 32000, "Auctionator", 1 }, "Auctionator, 1 day ago")
    Auction("auction, two days old", { 32000, "Auctionator", 2 }, "Auctionator, 2 days ago")
    Auction("auction, age not told", { 32000, "TSM" }, "TSM")
    Says("trainer", TRAINER, { fee = 18000 }, "Taught by any Leatherworking trainer, 1g 80s.")
    Says("trainer, no fee", TRAINER, nil, "Taught by any Leatherworking trainer, fee not known.")
    Says("trainer, fee 0", { type = "trainer", cost = 0 }, { fee = 0 }, "Taught by any Leatherworking trainer, fee not known.")
    Says("special trainer", { type = "trainer", npcName = "Special trainer" }, nil, "Taught by a special trainer, fee not known.")
    Says("vendor", Vendor(550), nil, NAME .. ", 5s 50c at a vendor.")
    Says("vendor, no price", Vendor(nil), nil, NAME .. " at a vendor, price not known.")
    Says("vendor, price 0", Vendor(0), nil, NAME .. " at a vendor, price not known.")
    Says("currency", { type = "vendor", itemId = PATTERN, currency = CURRENCY }, nil, NAME .. ", 30 Merchant's Favor at a vendor.")
    Says("currency, no amount", { type = "vendor", itemId = PATTERN, currency = { name = "Merchant's Favor" } }, nil,
        NAME .. " at a vendor for Merchant's Favor, price not known.")
    Says("reputation", Reputation(950), nil, NAME .. ", 9s 50c from Nightclaw Druids at Friendly.")
    Says("reputation, no price", Reputation(0), nil, NAME .. " from Nightclaw Druids at Friendly, price not known.")
    Says("quest", quest, nil, NAME .. " is a quest reward.")
    Says("quest without a pattern", { type = "quest" }, nil, "The recipe is a quest reward.")
    Says("drop", Drop(), nil, NAME .. " is a drop.")
    Says("unknown", { type = "unknown", itemId = PATTERN }, nil, NAME .. ". Where it comes from is not known yet.")
    Says("unknown, seen", { type = "unknown", itemId = PATTERN }, { auction = { nil, nil, nil, 12 } },
        NAME .. ". Where it comes from is not known yet. Last seen at the auction house 12 days ago.")
    Says("drop, seen", Drop(), { auction = { nil, nil, nil, 12 } }, NAME .. " is a drop. Last seen at the auction house 12 days ago.")
    Says("comes with the profession", { type = "starter" }, { leaves = 100 }, "Comes with the profession.")
    Says("no source at all", nil, nil, "Where it comes from is not known yet.")
    Says("other kinds of pattern", Vendor(550), { name = "Plans: Sword" }, "Plans: Sword, 5s 50c at a vendor.")
    Says("name still loading", Vendor(550), { noName = true }, "The pattern, 5s 50c at a vendor.")
end)

T.section("lines: several ways, skill, payback", function()
    Says("two ways", Vendor(550), { auction = AUCTION },
        NAME .. ", 3g 20s at the auction house (Auctionator, today). | Or: " .. NAME .. ", 5s 50c at a vendor.")
    Says("at most two", Vendor(550), { auction = AUCTION, location = { type = "bags" } },
        "The pattern is in your bags: use it to learn the recipe. | Or: " .. NAME .. ", 3g 20s at the auction house (Auctionator, today).")
    Says("payback stands with the cheapest way", Vendor(550), { auction = AUCTION, leaves = 100 },
        NAME .. ", 3g 20s at the auction house (Auctionator, today). | Or: " .. NAME .. ", 5s 50c at a vendor. Paid back after 6 crafts.")
    Says("skill too low", Vendor(550), { skill = 290, have = 275 },
        NAME .. ", 5s 50c at a vendor. | Needs Leatherworking 290 (you have 275).")
    Says("skill reached", Vendor(550), { skill = 290, have = 290 }, NAME .. ", 5s 50c at a vendor.")
    Says("own skill not known", Vendor(550), { skill = 290 }, NAME .. ", 5s 50c at a vendor.")
    Says("recipe's skill not known", Vendor(550), { have = 1 }, NAME .. ", 5s 50c at a vendor.")
    Says("one craft", Vendor(550), { leaves = 550 }, NAME .. ", 5s 50c at a vendor. Paid back after 1 craft.")
    Says("a copper less", Vendor(550), { leaves = 549 }, NAME .. ", 5s 50c at a vendor. Paid back after 2 crafts.")
    Says("leaves nothing", Vendor(550), { leaves = 0 }, NAME .. ", 5s 50c at a vendor.")
    Says("loses", Vendor(550), { leaves = -5 }, NAME .. ", 5s 50c at a vendor.")
    Says("no payback in stock", Vendor(550), { leaves = 100, location = { type = "bags" } },
        "The pattern is in your bags: use it to learn the recipe. | Or: " .. NAME .. ", 5s 50c at a vendor.")
    Says("no payback without a fee", TRAINER, { leaves = 100 }, "Taught by any Leatherworking trainer, fee not known.")
    Says("no payback for a currency", { type = "vendor", itemId = PATTERN, currency = CURRENCY }, { leaves = 100 },
        NAME .. ", 30 Merchant's Favor at a vendor.")

    local _, lines = Lines(Vendor(550), { skill = 290, have = 275 })
    T.eq("a pattern's line carries its item", lines[1].itemId, PATTERN)
    T.eq("the skill line carries none", lines[2].itemId, nil)
    _, lines = Lines(TRAINER)
    T.eq("a trainer's line carries none", lines[1].itemId, nil)

    local function Cheapest(name, source, o, want)
        T.eq("the cheapest way alone: " .. name, U.Short(Facts(source, o), { cheapest = true, nameOf = function() return NAME end,
            profession = "Leatherworking" }), want)
    end
    Cheapest("the second", Vendor(550), { auction = AUCTION }, NAME .. ", 5s 50c at a vendor.")
    Cheapest("the first", Vendor(55000), { auction = AUCTION }, NAME .. ", 3g 20s at the auction house (Auctionator, today).")
    Cheapest("owned", Vendor(550), { auction = AUCTION, location = { type = "bags" } },
        "The pattern is in your bags: use it to learn the recipe.")
    Cheapest("a price before one that is not known", Vendor(550), { offered = true }, NAME .. ", 5s 50c at a vendor.")
    Cheapest("none known: the first", Drop(), { offered = true }, "Taught by any Leatherworking trainer, fee not known.")

    local facts = Facts(Vendor(550), { auction = AUCTION })
    T.eq("Short is the first line", U.Short(facts, { nameOf = function() return NAME end, profession = "Leatherworking" }),
        NAME .. ", 3g 20s at the auction house (Auctionator, today).")
end)

T.finish()
