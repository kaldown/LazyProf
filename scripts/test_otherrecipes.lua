-- scripts/test_otherrecipes.lua
--
-- The Other recipes panel beside the LazyProf window: opened from a step,
-- following the plan when it is planned again, closing with the window, back
-- after combat with it. Driven on both client families with the fake UI and
-- the real window.
--
-- Run from the addon root:  lua5.1 scripts/test_otherrecipes.lua

package.path = "./?.lua;" .. package.path
local W = require("scripts.lib.window")
local T = require("scripts.lib.check").new()

local HAT = W.recipe(5, "Hat", 100, 150, 160, 170)
HAT.itemId = 9005

-- Tailoring at 143 (W.path): the Gloves' run 143-160 has two other recipes,
-- the Cape and the Hat.
local function path(extra)
    local p = W.path(extra)
    p.prices = { [101] = 100, [102] = 200, [103] = 300, [105] = 100 }
    p.steps[1].alternatives = {
        { recipe = W.CAPE, score = 1, color = "orange", expectedSkillups = 1, craftCost = 300 },
        { recipe = HAT, score = 2, color = "orange", expectedSkillups = 1, craftCost = 100 },
    }
    return p
end
-- One skill-up later: the same runs, the first now starting at 144.
local function pathAfterSkillUp()
    return path({ currentSkill = 144, actualSkill = 144, steps = {
        W.step(W.GLOVES, 144, 150, 6, 600), W.step(W.GLOVES, 150, 160, 12, 1200), W.step(W.SHIRT, 160, 200, 40, 8000) } })
end
-- No run covers 144 and none is the Gloves'.
local function pathWithoutThatRecipe()
    return path({ currentSkill = 160, actualSkill = 160, steps = { W.step(W.SHIRT, 160, 200, 40, 8000) } })
end

-- The row of step n on the Crafts tab.
local function stepRow(window, n)
    for _, row in ipairs(window.list.rows) do
        local d = row.desc
        if d.kind == "step" and d.badge and d.badge.text == tostring(n) then return row end
    end
end
local function isOpen(env, n)
    local row = stepRow(env.window, n)
    return row and row.desc.open == true
end
-- Step n opened (a click on its row when it is closed).
local function open(env, n)
    if not isOpen(env, n) then env.ui.fire(stepRow(env.window, n), "OnClick", "LeftButton") end
end
-- A click on a button of the window's list.
local function press(env, text)
    local _, button = W.findButton(env.window, text)
    assert(button, "no button " .. text)
    env.ui.fire(button, "OnClick", "LeftButton")
end
-- An actions row's button as drawn: held down or not.
local function actionButton(env, text)
    local _, button = W.findButton(env.window, text)
    return { pressed = button ~= nil and button.buttonState == "PUSHED" }
end
-- The panel's alternative rows, in order.
local function altRows(other)
    local out = {}
    for _, row in ipairs(other.list.rows) do
        if row.desc.alt then out[#out + 1] = row end
    end
    return out
end
-- A click on Use of the panel's n-th alternative; returns that alternative.
local function pressUse(env, other, n)
    local row = altRows(other)[n]
    env.ui.fire(row.button, "OnClick", "LeftButton")
    return row.desc.alt
end
local function inSpecialFrames(name)
    for _, n in ipairs(UISpecialFrames) do
        if n == name then return true end
    end
    return false
end
-- A path with alternatives, step 1 opened.
local function show(env, p)
    env.window:Update(p or path())
    open(env, 1)
end
local function load(family)
    local env = W.load(family, { "Modules/UI/OtherRecipes.lua" })
    env.addon.OtherRecipes:Initialize()
    return env
end

for _, family in ipairs({ "forever", "classic" }) do
    T.section(family .. ": the panel", function()
        local p = family .. ": "
        local env = load(family)
        local other = env.addon.OtherRecipes
        local frame = other.frame
        T.eq(p .. "its name", frame.name, "LazyProfOtherRecipes")
        T.eq(p .. "its size", frame.width .. "x" .. frame.height, "368x440")
        T.eq(p .. "its strata and level", frame.strata .. " " .. frame.level, "HIGH 20")
        T.eq(p .. "its title", W.plain(frame.title.text), "Other recipes")
        T.check(p .. "hidden until asked for", not frame.shown)
        T.check(p .. "attached to the shell under its own name", frame._shell ~= nil and frame._shell.key == "otherRecipes")
        T.check(p .. "planning shows it too", frame._shell.planning == true)
        if family == "forever" then
            T.check(p .. "the game's panel frame", frame.NineSlice ~= nil)
        else
            T.check(p .. "the tooltip-style backdrop", frame.backdrop ~= nil)
        end
        T.check(p .. "its list leaves room for the scroll bar", other.list.width ~= nil
            and other.list.width < frame.width - 2 * 12 - 16, other.list.width)

        show(env)
        T.eq(p .. "fixture: the step's button counts its other recipes", W.findButton(env.window, "Other recipes (2)") ~= nil, true)
        T.eq(p .. "fixture: not held down while the panel is closed", actionButton(env, "Other recipes (2)").pressed, false)
        press(env, "Other recipes (2)")
        T.eq(p .. "the panel shows", other.frame.shown, true)
        T.eq(p .. "beside the window", other.frame.points[1][2], env.window.frame)
        T.eq(p .. "its top left at the window's top right, 6 apart", table.concat({ other.frame.points[1][1],
            other.frame.points[1][3], other.frame.points[1][4], other.frame.points[1][5] }, " "), "TOPLEFT TOPRIGHT 6 0")
        T.eq(p .. "the step's button is held down", actionButton(env, "Other recipes (2)").pressed, true)
        T.eq(p .. "it remembers the run's start and recipe", other.from .. " " .. other.recipeId, "143 1")
        T.check(p .. "it shows that run", other:IsShownFor(env.window.view.stages[1]))
        local first = other.list.rows[1].desc
        T.eq(p .. "its rows: the step first", first.kind .. " | " .. first.text .. " | " .. first.right, "group | Step 1 | skill 143 to 160")
        T.eq(p .. "its rows: the plan's run", other.list.rows[2].desc.text, "19x Gloves")
        T.eq(p .. "its rows: both other recipes", #altRows(other), 2)
        T.eq(p .. "its rows: each with a full-size Use", altRows(other)[1].button.height, 22)
        -- The column title "Cost against the plan" stands over the
        -- difference column, not over the Use buttons: its right edge is the
        -- right edge of an alternative's difference.
        local titleRow = other.list.rows[3]
        T.eq(p .. "fixture: the column titles", titleRow.desc.right, "Cost against the plan")
        T.eq(p .. "the column title ends where the differences end", titleRow.right.points[1][4],
            altRows(other)[1].right.points[1][4])
        T.check(p .. "both left of the Use buttons", -titleRow.right.points[1][4] >= altRows(other)[1].button.width)

        -- A click on an alternative shows its recipe details.
        env.ui.fire(altRows(other)[1], "OnClick", "LeftButton")
        T.eq(p .. "a click on a recipe opens its details at the run's start",
            env.details and (env.details.recipe.name .. " " .. env.details.skill), altRows(other)[1].desc.alt.recipe.name .. " 143")

        -- Use: pin and plan again, as the opened step did.
        env.calls = {}
        local used = pressUse(env, other, 1)
        T.eq(p .. "Use pins and plans again", table.concat(env.calls, ","):find("pin,recalc", 1, true) ~= nil, true)
        local pins = env.addon.CharStore:Profession("tailoring").pins
        T.check(p .. "Use pins the run's range", #pins == 1 and pins[1].from == 143 and pins[1].to == 160
            and pins[1].recipeId == used.recipe.id)
        env.window:Update(W.path())                 -- the new path arrives
        T.eq(p .. "the panel stays on the run that covers the same skill", other.frame.shown, true)
        T.eq(p .. "on that run", other.from, 143)
        env.addon.Pins.RemoveAt(pins, 143)
        env.window:Update(path())
        -- (Use moved the open state to the recipe it chose: open the run again.)
        open(env, 1)
        T.eq(p .. "fixture: the step's button held down before the skill-up", actionButton(env, "Other recipes (2)").pressed, true)
        env.window:Update(pathAfterSkillUp())       -- the same runs, the first now starting one skill higher
        T.eq(p .. "after a skill-up it follows its recipe's run", other.frame.shown and other.from, pathAfterSkillUp().steps[1].skillStart)
        T.eq(p .. "after a skill-up: its rows say so", other.list.rows[1].desc.right, "skill 144 to 160")
        T.eq(p .. "after a skill-up: the step's button is still held down", actionButton(env, "Other recipes (2)").pressed, true)
        env.window:Update(pathWithoutThatRecipe())
        T.eq(p .. "no run left to show: it closes", other.frame.shown, false)
        T.eq(p .. "Escape is the window's business", inSpecialFrames("LazyProfOtherRecipes"), false)

        show(env)
        press(env, "Other recipes (2)")
        T.eq(p .. "fixture: open again", other.frame.shown, true)
        press(env, "Other recipes (2)")
        T.eq(p .. "asking again closes it", other.frame.shown, false)
        T.eq(p .. "closed: the step's button is let go", actionButton(env, "Other recipes (2)").pressed, false)

        -- Its own close button: a plain hide; the step's button is let go.
        press(env, "Other recipes (2)")
        env.ui.fire(other.frame.closeBtn, "OnClick", "LeftButton")
        T.eq(p .. "its close button closes it", other.frame.shown, false)
        T.eq(p .. "its close button: the step's button is let go", actionButton(env, "Other recipes (2)").pressed, false)
        press(env, "Other recipes (2)")
        T.eq(p .. "its close button: the next click opens it again", other.frame.shown, true)

        -- Combat hides the panel; it comes back with the window when combat
        -- ends, showing the run as the plan has it then.
        env.ui.combat = true; env.ui.event("PLAYER_REGEN_DISABLED")
        T.eq(p .. "combat hides it", other.frame.shown, false)
        env.window:Update(pathAfterSkillUp())       -- a new path during combat
        env.ui.combat = false; env.ui.event("PLAYER_REGEN_ENABLED")
        T.eq(p .. "and it comes back with the window", other.frame.shown, true)
        T.eq(p .. "the window is back too", env.window.frame.shown, true)
        T.eq(p .. "showing the run as the path planned during combat has it", other.from, 144)
        T.eq(p .. "after combat: the step's button is held down", actionButton(env, "Other recipes (2)").pressed, true)
        env.window:Hide()
        T.eq(p .. "the window closing closes it", other.frame.shown, false)

        -- Combat while the profession window closes: it stays closed.
        show(env)
        press(env, "Other recipes (2)")
        env.ui.combat = true; env.ui.event("PLAYER_REGEN_DISABLED")
        env.window:OnProfessionClosed()
        env.ui.combat = false; env.ui.event("PLAYER_REGEN_ENABLED")
        T.eq(p .. "the profession window closed during combat: it stays closed", other.frame.shown, false)

        -- Every other way the window goes closes it.
        show(env)
        press(env, "Other recipes (2)")
        env.window:OnProfessionClosed()
        T.eq(p .. "the profession window closing closes it", other.frame.shown, false)
        show(env)
        press(env, "Other recipes (2)")
        env.ui.fire(env.window.frame.closeBtn, "OnClick")
        T.eq(p .. "the window's close button closes it", other.frame.shown, false)
        env.shell:ResetClosed()
        show(env)
        press(env, "Other recipes (2)")
        env.window:HideLive()
        T.eq(p .. "no live path any more: it closes", other.frame.shown, false)

        -- Planning: it shows there too, and goes with planning or another
        -- profession.
        show(env)
        press(env, "Other recipes (2)")
        env.window:OpenPlanning("alchemy")
        T.eq(p .. "another profession closes it", other.frame.shown, false)
        env.planPath = function(key) return path({ planning = true, professionKey = key, profession = "Tailoring" }) end
        env.window:OpenPlanning("tailoring")
        open(env, 1)
        press(env, "Other recipes (2)")
        T.eq(p .. "planning: it shows", other.frame.shown, true)
        T.eq(p .. "planning: beside the undocked window", other.frame.points[1][2], env.window.frame)
        env.ui.combat = true; env.ui.event("PLAYER_REGEN_DISABLED")
        env.ui.combat = false; env.ui.event("PLAYER_REGEN_ENABLED")
        T.eq(p .. "planning: back after combat with the window", other.frame.shown and env.window.frame.shown, true)
        env.window:ClosePlanning()
        T.eq(p .. "closing planning closes it", other.frame.shown, false)
        env.planPath = nil
    end)

    -- The crafted items' icons of the other recipes: a question mark while the
    -- item's data has not arrived, and that data's arrival is worth a redraw.
    T.section(family .. ": icons", function()
        local p = family .. ": icons: "
        local env = load(family)
        local other, window = env.addon.OtherRecipes, env.window
        show(env)
        T.check(p .. "nothing waits while the panel is closed", window:WaitsForIcon(HAT.itemId) == false)
        press(env, "Other recipes (2)")
        local hat
        for _, row in ipairs(altRows(other)) do
            if row.desc.text == "Hat" then hat = row end
        end
        T.eq(p .. "the question mark without the item's data", hat.desc.icon, "Interface\\Icons\\INV_Misc_QuestionMark")
        T.check(p .. "the window waits for it", window:WaitsForIcon(HAT.itemId))
        T.check(p .. "not for an item no row shows", window:WaitsForIcon(424242) == false)
        env.addon.Client.GetItemInfo = function(_, itemId)
            if itemId == HAT.itemId then return "Hat", "link", nil, nil, nil, nil, nil, nil, nil, "Interface\\Icons\\INV_Hat" end
        end
        window:Refresh()
        for _, row in ipairs(altRows(other)) do
            if row.desc.text == "Hat" then hat = row end
        end
        T.eq(p .. "redrawn: the icon", hat.desc.icon, "Interface\\Icons\\INV_Hat")
        T.check(p .. "nothing waits once it is drawn", window:WaitsForIcon(HAT.itemId) == false)
        other:Hide()
        T.check(p .. "closed: nothing waits", window:WaitsForIcon(HAT.itemId) == false)

        -- The plan's own run in the panel: its crafted item's icon too, on
        -- the Shopping tab as well (where the window's list shows no runs).
        local gloves = W.recipe(1, "Gloves", 100, 150, 160, 170)
        gloves.itemId = 9001
        show(env, path({ steps = { W.step(gloves, 143, 150, 7, 700), W.step(gloves, 150, 160, 12, 1200),
            W.step(W.SHIRT, 160, 200, 40, 8000) } }))
        press(env, "Other recipes (2)")
        T.eq(p .. "the plan's run: the question mark without its data", other.list.rows[2].desc.icon,
            "Interface\\Icons\\INV_Misc_QuestionMark")
        window:SelectTab("shopping")
        T.check(p .. "fixture: the Shopping tab, the panel still shown", window.tab == "shopping" and other.frame.shown)
        T.check(p .. "the plan's run: the window waits for its icon on the Shopping tab", window:WaitsForIcon(9001))
        window:SelectTab("path")
    end)

    -- A long recipe name with its fee line under it: neither is cut. Both
    -- wrap in the room left of the difference and Use, and the row grows.
    T.section(family .. ": long names", function()
        local p = family .. ": long names: "
        local env = load(family)
        local other = env.addon.OtherRecipes
        local LONG = W.recipe(6, "Heavy Scorpid Leggings of the Long Name", 100, 150, 160, 170,
            { unlearned = true, sourceInfo = { type = "trainer", cost = 5590 } })
        local long = path()
        long.prices[106] = 100
        long.steps[1].alternatives = { { recipe = LONG, score = 1, color = "orange", expectedSkillups = 1, craftCost = 100 } }
        show(env, long)
        press(env, "Other recipes (1)")
        local row = altRows(other)[1]
        T.eq(p .. "fixture: its fee line", row.desc.sub, "to learn: 55s 90c")
        T.check(p .. "fixture: the name is longer than its room", row.text:GetUnboundedStringWidth() > row.text.width,
            row.text:GetUnboundedStringWidth() .. " in " .. tostring(row.text.width))
        T.check(p .. "the name wraps", row.text.wordWrap == true)
        T.check(p .. "the fee line wraps", row.sub.wordWrap == true)
        T.eq(p .. "one line each: the row's least height", row.height, 40)
        row.text.stringHeight = 28   -- two lines on screen
        other:Refresh()
        row = altRows(other)[1]
        T.check(p .. "a name on two lines: the row grows", row.height > 40, row.height)
        T.check(p .. "and its fee line moves under it", -row.sub.points[1][5] >= 6 + 28, row.sub.points[1][5])
        row.text.stringHeight = nil
        -- The plan's own run on the panel wraps the same way.
        T.check(p .. "the plan's run wraps too", other.list.rows[2].text.wordWrap == true)
    end)

    -- Escape closes planning (CloseSpecialWindows hides the window's frame):
    -- the panel goes with it.
    T.section(family .. ": escape in planning", function()
        local p = family .. ": escape: "
        local env = load(family)
        local other = env.addon.OtherRecipes
        env.planPath = function(key) return path({ planning = true, professionKey = key, profession = "Tailoring" }) end
        env.window:OpenPlanning("tailoring")
        open(env, 1)
        press(env, "Other recipes (2)")
        T.check(p .. "fixture: planning and the panel shown", env.window.mode == "planning" and other.frame.shown)
        env.window.frame:Hide()
        T.check(p .. "planning closed", env.window.planning == nil)
        T.eq(p .. "the panel closes with it", other.frame.shown, false)
    end)
end

-- Recipe details opens to the right of the Other recipes panel while it is
-- shown, else to the right of the window as before.
T.section("recipe details beside the panel", function()
    local env = W.load("forever", { "Modules/UI/OtherRecipes.lua", "Modules/UI/RecipeDetails.lua" })
    local other, details = env.addon.OtherRecipes, env.addon.RecipeDetails
    other:Initialize()
    details:Initialize()
    show(env)
    local anchor, point, relPoint, x, y = details.frame._shell.anchor()
    T.eq("panel closed: beside the window, as before", (anchor == env.window.frame) and table.concat({ point, relPoint, x, y }, " "),
        "TOPLEFT TOPRIGHT 10 0")
    press(env, "Other recipes (2)")
    anchor, point, relPoint, x, y = details.frame._shell.anchor()
    T.eq("panel shown: beside the panel, 6 apart", (anchor == other.frame) and table.concat({ point, relPoint, x, y }, " "),
        "TOPLEFT TOPRIGHT 6 0")
    T.check("attached after the panel it anchors to", (function()
        local Init = assert(io.open("Core/Init.lua")):read("*a")
        local a, b = Init:find("self.OtherRecipes:Initialize()", 1, true), Init:find("self.RecipeDetails:Initialize()", 1, true)
        return a ~= nil and b ~= nil and a < b
    end)())
    local toc = assert(io.open("LazyProf.toc")):read("*a")
    T.check("the TOC loads it right after recipe details",
        toc:find("Modules\\UI\\RecipeDetails.lua\nModules\\UI\\OtherRecipes.lua", 1, true) ~= nil)
end)

-- Recipe details already open when the panel opens: it moves aside, right of
-- the panel, and back beside the window when the panel closes. A spot the
-- player dragged it to stays where it is.
for _, family in ipairs({ "forever", "classic" }) do
    T.section(family .. ": recipe details moves aside", function()
        local p = family .. ": details: "
        local env = W.load(family, { "Modules/UI/OtherRecipes.lua", "Modules/UI/RecipeDetails.lua" })
        local other, details = env.addon.OtherRecipes, env.addon.RecipeDetails
        other:Initialize()
        details:Initialize()
        local function at()
            local pt = details.frame.points[1] or {}
            return pt[2], table.concat({ tostring(pt[1]), tostring(pt[3]), tostring(pt[4]), tostring(pt[5]) }, " ")
        end
        show(env)
        press(env, "Recipe details")
        T.check(p .. "fixture: recipe details shown", details.frame.shown)
        local anchor, spot = at()
        T.check(p .. "first beside the window", anchor == env.window.frame and spot == "TOPLEFT TOPRIGHT 10 0", spot)
        press(env, "Other recipes (2)")
        T.check(p .. "fixture: the panel shown", other.frame.shown)
        anchor, spot = at()
        T.check(p .. "the panel opens: recipe details moves right of it", anchor == other.frame and spot == "TOPLEFT TOPRIGHT 6 0", spot)
        T.check(p .. "and stays above it", details.frame.level > other.frame.level or details.frame.strata ~= other.frame.strata,
            details.frame.strata .. " " .. details.frame.level)
        press(env, "Other recipes (2)")
        T.check(p .. "fixture: the panel closed", not other.frame.shown)
        anchor, spot = at()
        T.check(p .. "the panel closes: recipe details back beside the window", anchor == env.window.frame
            and spot == "TOPLEFT TOPRIGHT 10 0", spot)
        press(env, "Other recipes (2)")
        env.ui.fire(other.frame.closeBtn, "OnClick", "LeftButton")
        anchor, spot = at()
        T.check(p .. "its close button: recipe details back beside the window too", anchor == env.window.frame, spot)

        -- Dragged by the player: the saved spot wins either way.
        env.addon.db.profile.panelPositions.recipeDetails = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 500, y = 600 }
        press(env, "Recipe details")
        anchor, spot = at()
        T.check(p .. "fixture: at its saved spot", anchor == UIParent and spot == "TOPLEFT BOTTOMLEFT 500 600", spot)
        press(env, "Other recipes (2)")
        anchor, spot = at()
        T.check(p .. "the panel opens: a dragged recipe details stays put", anchor == UIParent and spot == "TOPLEFT BOTTOMLEFT 500 600", spot)
        press(env, "Other recipes (2)")
        anchor, spot = at()
        T.check(p .. "the panel closes: still put", anchor == UIParent and spot == "TOPLEFT BOTTOMLEFT 500 600", spot)
        env.addon.db.profile.panelPositions.recipeDetails = nil

        -- During combat nothing is moved (the shell places panels again when
        -- combat ends).
        press(env, "Other recipes (2)")
        env.ui.combat = true; env.ui.event("PLAYER_REGEN_DISABLED")
        local before = details.frame.points[1]
        other:Hide()
        T.check(p .. "a hide during combat moves nothing", details.frame.points[1] == before)
        env.ui.combat = false; env.ui.event("PLAYER_REGEN_ENABLED")
    end)
end


-- A "no price" gap at 200-300 after the Gloves and the Shirt: the Bass has
-- a reagent without an auction price.
local BASS = W.recipe(6, "Bass", 190, 250, 270, 300)
local function noPriceGap()
    return { from = 200, to = 300, reason = "no price", items = { { itemId = 106, name = "MatBass" } },
        candidates = { { recipe = BASS, color = "orange", expectedSkillups = 1 } }, greens = {} }
end
local function gapStageOf(view)
    for _, stage in ipairs(view.stages) do
        if stage.kind == "gap" then return stage end
    end
end

for _, family in ipairs({ "forever", "classic" }) do
    T.section(family .. ": a no price gap", function()
        local p = family .. ": gap: "
        local env = load(family)
        local other = env.addon.OtherRecipes
        env.window:Update(path({ gaps = { noPriceGap() } }))
        T.check(p .. "fixture: the gap's button on the Crafts tab", W.findButton(env.window, "Other recipes (1)") ~= nil)
        press(env, "Other recipes (1)")
        T.eq(p .. "the panel shows", other.frame.shown, true)
        T.eq(p .. "about the gap", other.from, 200)
        T.eq(p .. "no recipe of its own", other.recipeId, nil)
        T.eq(p .. "its title row", other.list.rows[1].desc.text .. " | " .. other.list.rows[1].desc.right, "Gap | skill 200 to 300")
        T.eq(p .. "one alternative", #altRows(other), 1)
        T.eq(p .. "the button is held down", actionButton(env, "Other recipes (1)").pressed, true)

        env.window:Update(pathAfterSkillUp())   -- gaps of W.path: a no recipe gap at 200
        T.eq(p .. "a no recipe gap at the same skill: it closes", other.frame.shown, false)

        env.window:Update(path({ gaps = { noPriceGap() } }))
        other:Show(gapStageOf(env.window.view))
        T.eq(p .. "Show with the gap stage", other.frame.shown, true)
        local again = path({ currentSkill = 144, actualSkill = 144, gaps = { noPriceGap() }, steps = {
            W.step(W.GLOVES, 144, 150, 6, 600), W.step(W.GLOVES, 150, 160, 12, 1200), W.step(W.SHIRT, 160, 200, 40, 8000) } })
        env.window:Update(again)
        T.eq(p .. "a new view with the gap at the same skill: still open", other.frame.shown and other.from, 200)
        T.eq(p .. "still its rows", other.list.rows[1].desc.text, "Gap")

        env.calls = {}
        pressUse(env, other, 1)
        local pins = env.addon.CharStore:Profession("tailoring").pins
        T.check(p .. "Use pins the gap's range", #pins == 1 and pins[1].from == 200 and pins[1].to == 300
            and pins[1].recipeId == 6)
        env.addon.Pins.RemoveAt(pins, 200)

        env.window:Update(path({ gaps = {} }))
        T.eq(p .. "the gap gone: it closes", other.frame.shown, false)
    end)
end

-- A gap left by a long cooldown: a pattern (no Use), a green and a left-out recipe.
T.section("a cooldown gap", function()
    local env = load("forever")
    local other = env.addon.OtherRecipes
    local moon = W.recipe(7, "Mooncloth", 190, 250, 270, 300)
    env.window:Update(path({ gaps = { { from = 200, to = 300, reason = "cooldown", items = { { itemId = 107, name = "Mooncloth", seconds = 342000 } },
        candidates = {}, patterns = { { recipe = BASS, color = "orange", expectedSkillups = 1, costPerPoint = 700, source = "drop" } },
        greens = { { recipe = W.CAPE, color = "green", expectedSkillups = 0.1, costPerPoint = 900 } },
        leftOut = { { recipe = moon, color = "orange", expectedSkillups = 1, seconds = 342000, name = "Mooncloth" } } } } }))
    press(env, "Other recipes (3)")
    local rows = altRows(other)
    T.eq("three recipes", #rows, 3)
    T.check("the pattern has no button", not (rows[1].button and rows[1].button.shown))
    -- What costs a point stands in one column, button or not.
    local function edge(row) return row.right.points[1][4] end
    T.eq("its cost over the green's", edge(rows[1]), edge(rows[2]))
    for n = 2, 3 do
        env.calls = {}
        local id = pressUse(env, other, n).recipe.id
        local pins = env.addon.CharStore:Profession("tailoring").pins
        T.check("Use pins the gap's range: " .. n, #pins == 1 and pins[1].from == 200 and pins[1].to == 300 and pins[1].recipeId == id)
        env.addon.Pins.RemoveAt(pins, 200)
    end
    -- Patterns alone open the panel too.
    env.window:Update(path({ gaps = { { from = 200, to = 300, reason = "no recipe",
        patterns = { { recipe = BASS, color = "orange", expectedSkillups = 1, costPerPoint = 700, source = "drop" } } } } }))
    T.eq("the gap at the same skill: still open", other.frame.shown, true)
    T.eq("one recipe", #altRows(other), 1)
end)

T.finish()
