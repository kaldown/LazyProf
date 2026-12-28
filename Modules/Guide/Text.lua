-- Modules/Guide/Text.lua
-- Wording shared by the window's tabs, the arrow tooltip and the tests. Pure:
-- no frames, plain ASCII only (no arrows or symbols in UI strings).
local ADDON_NAME, LazyProf = ...

local Text = {}
LazyProf.GuideText = Text

-- What the window says instead of a path when the planner may not plan
-- (Pathfinder:Requirement's keys).
local REQUIREMENT_NOTICES = {
    noAddon = "LazyProf needs Auctionator or TSM for prices. Install one, visit the auction house and scan it, then reopen the profession.",
    noData = "Auctionator / TSM has no prices yet: visit the auction house and scan it.",
    selfFound = "LazyProf plans with auction house prices, so it does not plan for Self-Found characters.",
}
function Text.RequirementNotice(key)
    return REQUIREMENT_NOTICES[key]
end

-- Names as one phrase: "A", "A and B", "A, B and 3 more".
function Text.ItemList(names)
    local n = #names
    if n == 0 then return "" end
    if n == 1 then return names[1] end
    if n == 2 then return names[1] .. " and " .. names[2] end
    return string.format("%s, %s and %d more", names[1], names[2], n - 2)
end

-- "no auction price for <items>".
function Text.NoPriceFor(names)
    return "no auction price for " .. Text.ItemList(names)
end

-- What a recipe that rests on old prices (alt.old) lacks.
function Text.OldPriceFor(items)
    local names = {}
    for i, item in ipairs(items) do names[i] = item.name or "?" end
    return "no current price for " .. Text.ItemList(names)
end

-- The second line of a "no price" gap: what the player can do.
Text.GAP_NO_PRICE_HINT = "Scan the auction house, or choose a recipe and get the reagents yourself."

-- Names of a list of { name = ... }.
local function Names(list)
    local names = {}
    for _, entry in ipairs(list or {}) do names[#names + 1] = entry.name or "?" end
    return names
end

-- The materials a "cooldown" gap is about: its items, or none when a recipe
-- left out has a cooldown of its own and makes none of them (a transmute
-- beside a recipe that takes Arcanite Bar): "without <material>" would be
-- untrue of it.
local function CooldownItems(gap)
    local items = gap.items or {}
    local named = {}
    for _, item in ipairs(items) do named[item.itemId] = true end
    for _, entry in ipairs(gap.leftOut or {}) do
        if not entry.itemId and not named[entry.recipe.itemId or 0] then return {} end
    end
    return items
end

-- Row text for a skill range the path could not cover (a gap, or a gap
-- stage): with reason "no price" it names the reagents without a price, with
-- reason "cooldown" the materials only a long cooldown makes (CooldownItems;
-- without any: "a long cooldown").
function Text.GapText(gap)
    if gap.reason == "cooldown" then
        local names = Names(CooldownItems(gap))
        return string.format("No recipe without %s for %d-%d.",
            #names > 0 and Text.ItemList(names) or "a long cooldown", math.floor(gap.from), math.floor(gap.to))
    end
    if gap.reason == "no price" then
        local names = Names(gap.items)
        if #names == 0 then
            return string.format("No priced recipe for %d-%d.", math.floor(gap.from), math.floor(gap.to))
        end
        return string.format("No priced recipe for %d-%d: %s.", math.floor(gap.from), math.floor(gap.to),
            Text.NoPriceFor(names))
    end
    return string.format("No recipe for %d-%d: train elsewhere or missing data",
        math.floor(gap.from), math.floor(gap.to))
end

-- The line under GapText: what the player can do, or why nothing was chosen;
-- nil when there is nothing to say ("no recipe").
function Text.GapHint(gap)
    if gap.reason == "no price" then return Text.GAP_NO_PRICE_HINT end
    if gap.reason ~= "cooldown" then return nil end
    local items = CooldownItems(gap)
    if #items == 0 then return "LazyProf never picks those by itself." end
    local every = Text.Every(items[1].seconds)
    if #items == 1 then return "It is made " .. every .. ", so LazyProf never picks it itself." end
    for _, item in ipairs(items) do
        if Text.Every(item.seconds) ~= every then
            return "They have long cooldowns, so LazyProf never picks them itself."
        end
    end
    return "They are made " .. every .. ", so LazyProf never picks them itself."
end

-- Long cooldowns -------------------------------------------------------------

local HOUR, DAY = 3600, 86400
local DAYS_FROM = 20 * HOUR   -- a wait this long is said in days

-- How often a cooldown lets a craft happen: "once an hour", "once every 5
-- hours", "once a day", "once every 4 days" (rounded up).
function Text.Every(seconds)
    if seconds >= DAYS_FROM then
        local days = math.ceil(seconds / DAY)
        return days == 1 and "once a day" or string.format("once every %d days", days)
    end
    local hours = math.ceil(seconds / HOUR)
    return hours <= 1 and "once an hour" or string.format("once every %d hours", hours)
end

-- "every 4 days", "a day": Text.Every after a word of its own.
local function Per(seconds)
    return (Text.Every(seconds):gsub("^once ", ""))
end

-- Why a recipe is left out (Cooldowns:Of), as a note under its name.
function Text.LeftOutNote(why)
    if why.itemId then
        return "needs " .. (why.name or "?") .. ", " .. Text.Every(why.seconds)
    end
    return "one craft " .. Per(why.seconds)
end

-- The line under a run the player chose though its recipe is left out: how
-- many of the material it needs (`need`), or how long its `crafts` take with
-- the wait between them (none after the last; a single craft has none).
function Text.CooldownRun(why, crafts, need)
    if why.itemId then
        return string.format("Needs %d %s, made %s.", need, why.name or "?", Text.Every(why.seconds))
    end
    local text = "One craft " .. Per(why.seconds)
    local wait = (crafts - 1) * why.seconds
    if wait <= 0 then return text .. "." end
    local n, unit = math.floor(wait / HOUR + 0.5), "hour"
    if wait >= DAYS_FROM then n, unit = math.floor(wait / DAY + 0.5), "day" end
    n = math.max(1, n)
    return string.format("%s: about %d %s%s.", text, n, unit, n == 1 and "" or "s")
end

-- Patterns that would help ------------------------------------------------------

-- Where a pattern comes from, in a word or two (a gap pattern's `source`).
function Text.PatternSource(source)
    if source == nil or source == "unknown" then return "source not known" end
    return source
end

-- "A pattern would help: X (drop), Y (quest) and 9 more."; nil without any.
function Text.PatternHelp(patterns)
    local names = {}
    for i, entry in ipairs(patterns or {}) do
        names[i] = (entry.recipe.name or "?") .. " (" .. Text.PatternSource(entry.source) .. ")"
    end
    if #names == 0 then return nil end
    return "A pattern would help: " .. Text.ItemList(names) .. "."
end

-- Green recipes ------------------------------------------------------------------

Text.GREEN_OFFER_NOTE = "Green crafts give a point only now and then, so the real number can differ."
-- After a yes: whether a run of the plan is made with one (Views.GreenInPlan).
Text.GREEN_TAKEN = "Green recipes are in this plan."
Text.GREEN_UNUSED = "Green recipes are allowed; this plan needs none."

-- An amount that is only about right: whole gold from 10g up, else to the
-- copper; nil when it rounds to nothing.
local function About(copper)
    local amount = math.floor(math.abs(copper) + 0.5)
    if amount == 0 then return nil end
    if amount >= 100000 then return "about " .. math.floor(amount / 10000 + 0.5) .. "g" end
    return "about " .. LazyProf.Utils.FormatMoney(amount)
end

-- "about 110 more crafts", "about 3 fewer crafts"; nil for as many. More than
-- 20 are rounded to the nearest ten: the count is a guess at that size.
local function CraftsMore(n)
    if n == 0 then return nil end
    local count = math.abs(n)
    if count > 20 then count = math.floor(count / 10 + 0.5) * 10 end
    return string.format("about %d %s craft%s", count, n < 0 and "fewer" or "more", count == 1 and "" or "s")
end

-- What green recipes would change (Pathfinder:GreenOffer), as a sentence.
function Text.GreenOffer(offer)
    local crafts, amount = CraftsMore(offer.crafts), About(offer.copper)
    local details = {}
    if crafts then details[1] = crafts end
    local text
    if offer.kind == "cheaper" then
        text = "Green recipes would save " .. amount .. " after selling what you make"
    else
        if offer.reaches then
            text = string.format("Green recipes would take this plan to %d", offer.reaches)
        else
            local points = math.max(1, math.floor(offer.points + 0.5))
            text = string.format("Green recipes would cover %d more point%s", points, points == 1 and "" or "s")
        end
        if amount then
            details[#details + 1] = amount .. (offer.copper < 0 and " less" or " more") .. " after selling what you make"
        end
    end
    if #details > 0 then text = text .. ": " .. table.concat(details, ", ") end
    return text .. "."
end

-- "<qty>x <recipe>". Works for a path step and for a craft stage.
function Text.RecipeCount(step)
    local name = step.recipe and step.recipe.name or "Unknown"
    return string.format("%dx %s", step.quantity, name)
end

-- "<qty>x <recipe>", with a suffix when a green recipe bridges a gap (the
-- arrow's tooltip, the Other recipes panel; a step on the Crafts tab says it
-- at the end of its skill line instead). Works for a path step and for a
-- craft stage.
function Text.StepRecipeText(step)
    local text = Text.RecipeCount(step)
    if step.bridge then
        text = text .. " (green: no better recipe)"
    end
    return text
end
Text.StageTitle = Text.StepRecipeText

-- Where a craft stage changes colour: "orange until 150, yellow until 162,
-- then green", or "orange all the way".
function Text.ColorChanges(stage)
    local changes = stage.colorChanges or {}
    if #changes == 0 then
        return (stage.color or "gray") .. " all the way"
    end
    local parts = {}
    local color = stage.color
    for _, change in ipairs(changes) do
        parts[#parts + 1] = string.format("%s until %d", color, change.skill)
        color = change.color
    end
    return table.concat(parts, ", ") .. ", then " .. color
end

-- An amount to the copper ("1g 2s 3c"). Every amount that is added to
-- another, or is the sum of amounts shown, is written this way: the short
-- format drops the smallest unit, and then what is shown does not add up.
function Text.Money(copper)
    return LazyProf.Utils.FormatMoney(math.floor((copper or 0) + 0.5))
end

-- Sale value ----------------------------------------------------------------------

local function CutPercent()
    return math.floor(LazyProf.Constants.AUCTION_CUT * 100 + 0.5)
end

-- How the crafts that sell were counted, for the receipt's note: "vendor",
-- "auction", or "both" when some values are auction prices and others fell
-- back to the vendor's price.
function Text.SoldNote(how)
    if how == "both" then
        return string.format("crafts sold at auction (after the %d%% cut) or to a vendor, whichever pays more", CutPercent())
    elseif how == LazyProf.Constants.SALE_MODE.AUCTION then
        return string.format("crafts sold at auction, after the %d%% cut", CutPercent())
    end
    return "crafts sold to a vendor"
end

-- One craft's sale value, to the copper: "Sells for 45s each (vendor)".
-- `source` is where the value comes from ("vendor" | "auction"); unknown: no
-- bracket.
function Text.SellsFor(saleEach, source)
    local text = "Sells for " .. Text.Money(saleEach) .. " each"
    if source == "auction" then
        return text .. string.format(" (auction, after the %d%% cut)", CutPercent())
    elseif source == "vendor" then
        return text .. " (vendor)"
    end
    return text
end

-- A run whose crafts later runs of the path use as reagents: those are not
-- sold (n of the run's crafts).
function Text.UsedLater(n, crafts)
    if n >= crafts then
        return "All of these go into later runs and are not sold."
    end
    return string.format("%d of these go into later runs and are not sold.", n)
end

-- Learn and rank steps -----------------------------------------------------------

-- On the VANILLA profile the recipe data types every recipe as trainer-taught,
-- so a learn step there never names where the recipe comes from.
local function SourceKnown(profile)
    return profile ~= "VANILLA"
end

local function InventoryPlace(location)
    if not location then return "you already own the recipe" end
    if location.type == "bags" then return "in your bags" end
    if location.type == "bank" then return "in your bank" end
    if location.type == "mail" then return "in your mail" end
    if location.type == "auctions" then return "in your own auctions" end
    if location.type == "guildBank" then return "in the guild bank" end
    if location.type == "alt" then return "on your alt " .. tostring(location.character) end
    return "you already own the recipe"
end

-- A few words on where an unlearned recipe comes from, for list rows; nil
-- when nothing may be said (VANILLA profile).
function Text.LearnShort(stage, profile)
    if not SourceKnown(profile) then return nil end
    local info = stage.sourceInfo
    if not info then return "not currently obtainable" end
    if info.type == "inventory" then return InventoryPlace(info.location) end
    if info.type == "starter" then return "comes with the profession" end
    if info.type == "trainer" then return "trainer" end
    if info.type == "vendor" then
        local currency = LazyProf.Utils.FormatCurrency(info.currency)
        return currency and ("vendor, " .. currency) or "vendor"
    end
    if info.type == "ah" then return "auction house" end
    return nil
end

-- The "Learn first" strip of a step on the Crafts tab: where the recipe comes
-- from, without the fee (the strip shows that at its right, to the copper, and
-- only where the source may be named). Where nothing may be said about the
-- source (the VANILLA profile, or a source kind there are no words for) it
-- says only to learn it.
function Text.LearnWhere(stage, profile)
    local short = Text.LearnShort(stage, profile)
    if not short then
        return "Learn the recipe first"
    end
    return "Learn first: " .. short
end

-- The body of a learn step's card: { { text, color = "plain" | "good" | "warn" | "cost" }, ... }.
-- Only what the resolved source says; a trainer's fee that is not known is said to be that.
function Text.LearnLines(stage, profile, professionName)
    local Utils = LazyProf.Utils
    local lines = {}
    local function add(text, color) lines[#lines + 1] = { text = text, color = color or "plain" } end
    local info = stage.sourceInfo
    if not SourceKnown(profile) then
        add("Learn the recipe. The recipe details show what is known about it.")
    elseif not info then
        add("Not currently obtainable from a trainer, a vendor or the auction house.", "warn")
        add("You chose this recipe yourself; you will need to obtain it.")
    elseif info.type == "inventory" then
        add("The recipe is " .. InventoryPlace(info.location) .. ". Use it to learn the recipe.", "good")
    elseif info.type == "starter" then
        add("Comes with the profession.", "good")
    elseif info.type == "trainer" then
        local who = info.npcName
        if not who or who:find("^Any ") then
            who = "any " .. tostring(professionName) .. " trainer"
        end
        add("Learn from: " .. who)
        if info.cost and info.cost > 0 then
            add("Cost: " .. Utils.FormatMoney(info.cost)
                .. (info.costSeen and " (as charged at a trainer you visited)" or ""), "cost")
        elseif not info.cost then
            add("Cost: not known", "cost")
        end
    elseif info.type == "vendor" then
        local vendor = info.vendors and info.vendors[1]
        if vendor and vendor.npcName then
            add("Buy from: " .. vendor.npcName .. (vendor.location and (" (" .. vendor.location .. ")") or ""))
        else
            add("Sold by a vendor.")
        end
        if info.cost and info.cost > 0 then
            add("Cost: " .. Utils.FormatMoney(info.cost), "cost")
        end
        local currency = Utils.FormatCurrency(info.currency)
        if currency then
            add("Price: " .. currency, "cost")
        end
    elseif info.type == "ah" then
        add("Listed on the auction house.", "good")
        add("Price: " .. Utils.FormatMoney(info.price or 0) .. " (" .. tostring(info.source) .. ")", "cost")
    end
    local required = stage.recipe and stage.recipe.skillRequired
    if required then
        add("Requires skill " .. tostring(required))
    end
    return lines
end

-- The sentence of a rank step's card. "Your cap" is only said of the cap the
-- client reports for this character; later caps come from the profession data.
function Text.RankLine(stage, liveCap, professionName, hasProfession)
    local cap = stage.cap
    local trainer = "a " .. tostring(professionName) .. " trainer"
    if hasProfession ~= false and liveCap == cap then
        return string.format("Your cap is %d. Train the next rank at %s before you reach %d.", cap, trainer, cap)
    end
    return string.format("Skill cap %d: train the next rank at %s before you reach %d.", cap, trainer, cap)
end

-- One visited trainer: "Name - Zone (53, 81)". The coordinates are where the
-- player stood while talking to the trainer.
function Text.TrainerLine(trainer)
    local text = trainer.name or "Unknown"
    if trainer.zone and trainer.zone ~= "" then
        text = text .. " - " .. trainer.zone
    end
    if type(trainer.x) == "number" and type(trainer.y) == "number" then
        text = text .. string.format(" (%d, %d)", math.floor(trainer.x * 100 + 0.5), math.floor(trainer.y * 100 + 0.5))
    end
    return text
end

function Text.RankShort(stage)
    return string.format("Train the next rank before %d", stage.cap)
end
