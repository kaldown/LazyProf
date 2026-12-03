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

-- The second line of a "no price" gap: what the player can do.
Text.GAP_NO_PRICE_HINT = "Scan the auction house, or choose a recipe and get the reagents yourself."

-- Row text for a skill range the path could not cover (a gap, or a gap
-- stage): with reason "no price" it names the reagents without a price.
function Text.GapText(gap)
    if gap.reason == "no price" then
        local names = {}
        for _, item in ipairs(gap.items or {}) do names[#names + 1] = item.name or "?" end
        if #names == 0 then
            return string.format("No priced recipe for %d-%d.", math.floor(gap.from), math.floor(gap.to))
        end
        return string.format("No priced recipe for %d-%d: %s.", math.floor(gap.from), math.floor(gap.to),
            Text.NoPriceFor(names))
    end
    return string.format("No recipe for %d-%d: train elsewhere or missing data",
        math.floor(gap.from), math.floor(gap.to))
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
-- Only what the resolved source says; a fee only when it is known.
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
    elseif info.type == "trainer" then
        local who = info.npcName
        if not who or who:find("^Any ") then
            who = "any " .. tostring(professionName) .. " trainer"
        end
        add("Learn from: " .. who)
        if info.cost and info.cost > 0 then
            add("Cost: " .. Utils.FormatMoney(info.cost)
                .. (info.costSeen and " (as charged at a trainer you visited)" or ""), "cost")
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
