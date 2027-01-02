-- scripts/test_recipedetails.lua
--
-- The Recipe details panel's layout: the threshold lines below the difficulty
-- bar, parts stacked by what they hold with 12 between them, no "Learn from"
-- for a recipe the player knows, a full-size Copy button, money as coins.
-- The real panel on the fake UI, both client families.
--
-- Run from the addon root:  lua5.1 scripts/test_recipedetails.lua

package.path = "./?.lua;" .. package.path
local W = require("scripts.lib.window")
local T = require("scripts.lib.check").new()

-- The y offset below the content's top a region's first anchor sets (positive).
local function top(region) return -region.points[1][3] end
local function bottomOf(region, height) return top(region) + height end

local function recipe(extra)
    local r = {
        id = 9100, name = "Gloves", itemId = 9101, skillRequired = 250,
        skillRange = { orange = 250, yellow = 260, green = 270, gray = 280 },
        reagents = { { itemId = 1, count = 2, name = "Thread" }, { itemId = 2, count = 1, name = "Leather" },
                     { itemId = 3, count = 3, name = "Dye" } },
        source = { type = "trainer", npcName = "Any Trainer", trainingCost = 12345 },
    }
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end

for _, family in ipairs({ "forever", "classic" }) do
    T.section(family .. ": recipe details layout", function()
        local p = family .. ": details: "
        local env = W.load(family, { "Modules/UI/RecipeDetails.lua" })
        local details = env.addon.RecipeDetails
        details:Initialize()
        local content = details.frame.content
        local ROW, GAP = 18, 12

        details:Show(recipe({ learned = true }), 282)
        T.eq(p .. "a known recipe has no Learn from", content.sourceHeader.shown, false)
        T.eq(p .. "nor its rows", content.sourceRows[1].shown, false)
        T.eq(p .. "nor the faction switch", content.factionToggle.shown, false)
        T.check(p .. "the first threshold line is below the bar",
            top(content.thresholdRows[1]) >= bottomOf(content.diffBg, 8) + 6, top(content.thresholdRows[1]))
        T.eq(p .. "the reagents follow the threshold lines, 12 apart",
            top(content.reagentsHeader), top(content.thresholdRows[4]) + 13 + GAP)
        T.eq(p .. "the link follows the reagents", top(content.wowheadHeader), bottomOf(content.reagentRows[3], ROW) + GAP)
        local knownHeight = details.frame.height

        details:Show(recipe(), 282)
        T.eq(p .. "an unlearned one says where to learn it", content.sourceHeader.shown, true)
        T.eq(p .. "that part follows the reagents, 12 apart", top(content.sourceHeader), bottomOf(content.reagentRows[3], ROW) + GAP)
        T.eq(p .. "the link follows the source row", top(content.wowheadHeader), top(content.sourceRows[1]) + ROW + GAP)
        T.check(p .. "the panel is taller with it", details.frame.height > knownHeight, details.frame.height)

        details:Show(recipe({ reagents = { { itemId = 1, count = 2, name = "Thread" } }, learned = true }), 282)
        T.eq(p .. "one reagent: the part is one row tall", top(content.wowheadHeader), bottomOf(content.reagentRows[1], ROW) + GAP)

        -- The thresholds that are not the current one: their difficulty
        -- colour at 70 percent, the current one in full.
        details:Show(recipe({ learned = true }), 265)
        local function near(a, b) return math.abs(a - b) < 1e-6 end
        local yellow, orange, green = content.thresholdRows[2], content.thresholdRows[1], content.thresholdRows[3]
        T.check(p .. "the current threshold is marked and in full colour",
            yellow.text:sub(1, 1) == ">" and near(yellow.color[1], 1) and near(yellow.color[2], 1) and near(yellow.color[3], 0),
            table.concat(yellow.color, ","))
        T.check(p .. "orange when it is not the current one: 70 percent",
            near(orange.color[1], 0.7) and near(orange.color[2], 0.35) and near(orange.color[3], 0),
            table.concat(orange.color, ","))
        T.check(p .. "green when it is not the current one: 70 percent",
            near(green.color[1], 0) and near(green.color[2], 0.7) and near(green.color[3], 0), table.concat(green.color, ","))
        T.check(p .. "gray when it is not the current one: 70 percent", near(content.thresholdRows[4].color[1], 0.35),
            tostring(content.thresholdRows[4].color[1]))

        -- A bar that is not there (cannot learn yet) leaves no threshold lines
        details:Show(recipe({ learned = true }), 100)
        local empty = true
        for i = 1, 4 do
            if (content.thresholdRows[i].text or "") ~= "" then empty = false end
        end
        T.check(p .. "no thresholds: the four threshold lines are empty", empty)
        T.eq(p .. "no thresholds: the reagents follow the bar's place, 12 below it",
            top(content.reagentsHeader), bottomOf(content.diffBg, 8) + GAP)

        -- Copy
        local copy = content.copyBtn
        T.eq(p .. "Copy is a stock-size button", copy.height, env.addon.Widgets.BUTTON_HEIGHT)
        T.check(p .. "the address box leaves it room", content.urlBox.width + 4 + copy.width <= 256, content.urlBox.width .. " " .. tostring(copy.width))

        -- Money as coins
        details:Show(recipe(), 282)
        local text = content.sourceRows[1].text.text
        T.check(p .. "the training fee is coins", text:find("MoneyFrame", 1, true) ~= nil, text)

        -- No fee in the recipe data: the one a visited trainer asked, else it is not known.
        local noFee = recipe({ source = { type = "trainer", npcName = "Any Trainer" } })
        env.addon.TrainerMemory = { Fee = function() return nil end }
        details:Show(noFee, 282)
        T.eq(p .. "a fee not known is said", content.sourceRows[1].text.text, "Any Trainer (fee not known)")
        env.addon.TrainerMemory = { Fee = function(_, id) return id == 9100 and 300 or nil end }
        details:Show(noFee, 282)
        text = content.sourceRows[1].text.text
        T.check(p .. "the fee of a trainer you visited", text:find("MoneyFrame", 1, true) ~= nil, text)
    end)
end

-- The window's recipe details say what its plan says: the recipe as the plan has it (known or
-- not), at the skill of the profession shown, and only while that plan is on screen.
T.section("details follow the plan", function()
    local env = W.load("forever", { "Modules/UI/RecipeDetails.lua" })
    local details, window, ui = env.addon.RecipeDetails, env.window, env.ui
    details:Initialize()
    local content = details.frame.content
    -- The profession's own list does not know what the character has learned.
    local plain = recipe({ skillRequired = 140, skillRange = { orange = 140, yellow = 150, green = 160, gray = 170 } })
    local function withKnown(known, skill, extra)
        local own = {}
        for k, v in pairs(plain) do own[k] = v end
        own.learned = known
        local path = W.path({ planArgs = { recipes = { own } }, currentSkill = skill, actualSkill = skill })
        for k, v in pairs(extra or {}) do path[k] = v end
        return path
    end
    local function open() window:Context().onShowRecipe(plain) end
    local function known() return content.sourceHeader.shown == false end

    window:Update(withKnown(true, 155))
    env.skill = 300   -- the profession window's own skill: another profession's while planning
    open()
    T.check("a recipe the character knows has nothing to learn", known())
    T.eq("coloured at the plan's skill", content.diffLabel.text, "Yellow")

    window:Update(withKnown(false, 155))
    T.check("not known in the new plan: says where to learn it", not known())
    window:Update(withKnown(true, 162))
    T.check("learned: the open panel follows", known())
    T.eq("and so does its colour", content.diffLabel.text, "Green")
    window:Context().onShowRecipe(plain, 168)
    window:Update(withKnown(true, 163))
    T.check("opened from a later step: stays at that step's skill", content.diffLabel.text == "Green"
        and details.atSkill == 168, tostring(details.atSkill))

    window:Update(withKnown(true, 155, { profession = "Alchemy", professionKey = "alchemy" }))
    T.check("another profession's plan: closed", not details.frame.shown)
    window:Update(withKnown(true, 156, { profession = "Alchemy", professionKey = "alchemy" }))
    T.check("and not opened again by itself", not details.frame.shown)

    open()
    T.check("fixture: open", details.frame.shown)
    ui.fire(window.frame.closeBtn, "OnClick")
    T.check("the window closed: closed with it", not details.frame.shown)
end)

-- The bar a too low skill took away comes back with the word beside it.
T.section("no skill to read", function()
    local env = W.load("forever", { "Modules/UI/RecipeDetails.lua" })
    local details = env.addon.RecipeDetails
    details:Initialize()
    local content = details.frame.content
    env.addon.Client.GetLine = function() return nil end
    details:Show(recipe(), 100)
    T.eq("fixture: no bar for a recipe that cannot be learned yet", content.diffBg.shown, false)
    details:Show(recipe())
    T.eq("unknown", content.diffLabel.text, "Unknown")
    T.check("with its bar", content.diffBg.shown and content.diffBar.shown)
    details:Show(recipe(), 100)
    local noRange = recipe(); noRange.skillRange = nil
    details:Show(noRange, 260)
    T.check("no thresholds in the data: the same", content.diffLabel.text == "Unknown" and content.diffBg.shown and content.diffBar.shown)
end)

T.finish()
