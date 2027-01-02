-- scripts/test_shots.lua
--
-- The screenshot probe (scripts/shots/LPShots, a development addon that is
-- not part of the package): its walk through the LazyProf window, run here
-- against the real window on the fake UI. Checks the scenes it shoots, the
-- report it writes, that it leaves the window as it found it and that it
-- never presses anything that changes a plan.
--
-- Run from the addon root:  lua5.1 scripts/test_shots.lua

package.path = "./?.lua;" .. package.path
local W = require("scripts.lib.window")
local T = require("scripts.lib.check").new()

local PROBE = "scripts/shots/LPShots/"

-- A window environment with the probe loaded, and LazyProf's Other recipes
-- panel as in game. opts.panel: load the probe's panel too. opts.details:
-- the real recipe details panel instead of the suite's stand-in.
-- opts.noOtherRecipes: a LazyProf build without the Other recipes panel.
-- The walk runs every scene and every extra here, at the window's own size and
-- without checks; opts.asShipped: what the probe is set to (Checks.lua).
local function setup(opts)
    opts = opts or {}
    local files = {}
    if opts.profit then
        for _, f in ipairs({ "Modules/Profit/Report.lua", "Modules/Profit/Engine.lua", "Modules/Profit/Plan.lua",
            "Modules/Profit/Unlearned.lua",
            "Modules/Profit/DisenchantData.lua", "Modules/Profit/Disenchant.lua",
            "Modules/Profit/Items.lua", "Modules/Profit/Order.lua", "Modules/Profit/Hidden.lua", "Modules/Profit/Profit.lua" }) do
            files[#files + 1] = f
        end
    end
    if not opts.noOtherRecipes then files[#files + 1] = "Modules/UI/OtherRecipes.lua" end
    if opts.details then files[#files + 1] = "Modules/UI/RecipeDetails.lua" end
    local env = W.load("forever", files)
    if not opts.noOtherRecipes then env.addon.OtherRecipes:Initialize() end
    if opts.details then env.addon.RecipeDetails:Initialize() end
    local ui = env.ui
    _G.LazyProf = env.addon
    env.shots = 0          -- Screenshot() calls
    env.pending = false    -- a screenshot was asked for and not answered yet
    _G.Screenshot = function()
        env.shots = env.shots + 1
        env.pending = true
    end
    _G.GetPhysicalScreenSize = function() return 2560, 1440 end
    _G.GetBuildInfo = function() return "1.60.0", "99999", "Nov 1 2026", 16001 end
    _G.date = function() return "113026_181500" end
    _G.time = function() return 1764526500 end
    _G.ReloadUI = function() env.reloaded = true end
    function ui.tooltip:IsShown() return self.shown == true end
    _G.SOUNDKIT.READY_CHECK = 8960
    _G.UIErrorsFrame = { AddMessage = function(_, text) env.screenMessage = text end }
    _G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) env.chatMessage = text end }
    _G.hooksecurefunc = function(t, name, fn)
        local original = t[name]
        t[name] = function(...)
            local results = { original(...) }
            fn(...)
            return unpack(results)
        end
    end
    _G.LPShotsDB = opts.saved
    env.ns = {}
    assert(loadfile(PROBE .. "Walk.lua"))("LPShots", env.ns)
    if opts.asShipped then assert(loadfile(PROBE .. "Checks.lua"))("LPShots", env.ns) end
    if opts.panel then
        assert(loadfile(PROBE .. "Panel.lua"))("LPShots", env.ns)
    end
    env.walk = env.ns.Walk
    if not opts.asShipped then
        env.walk.RUN = { "*" }
        for name in pairs(env.walk.EXTRAS or {}) do env.walk.EXTRAS[name] = true end
    end
    return env
end

-- The live window on the suite's Tailoring path (or `path`), with a list
-- that fits (no scrolling) unless `scrolls` gives a range.
local function live(env, scrolls, path)
    env.window:Update(path or W.path())
    env.window.list.frame.scrollRange = scrolls or 0
end

local HAT = W.recipe(5, "Hat", 100, 150, 160, 170)
HAT.itemId = 9005

-- The suite's Tailoring path with two other recipes for the Gloves' run
-- (step 1, skill 143 to 160): the Cape and the Hat. No other run has any.
local function altPath()
    local p = W.path()
    p.prices = { [101] = 100, [102] = 200, [103] = 300, [105] = 100 }
    p.steps[1].alternatives = {
        { recipe = W.CAPE, score = 1, color = "orange", expectedSkillups = 1, craftCost = 300 },
        { recipe = HAT, score = 2, color = "orange", expectedSkillups = 1, craftCost = 100 },
    }
    return p
end

-- A shopping list with a bit of everything: wool to take from the bank and
-- to buy (sold by a vendor), bolts the character makes from it, dye it
-- already has and a recipe to learn.
local function shoppingAccount()
    local function row(itemId, name, need, have, toBuy, extra)
        local r = { itemId = itemId, name = name, icon = "icon", need = need, have = have, inBags = have, sources = {},
            toBuy = toBuy, unitPrice = 100, cost = toBuy * 100, craftable = false, crafted = false }
        for k, v in pairs(extra or {}) do r[k] = v end
        return r
    end
    local missing = {
        fromBank = { { itemId = 101, name = "Wool", icon = "icon", have = 40, missing = 40 } },
        fromMail = {}, fromAuctions = {}, fromGuildBank = {}, fromAlts = {}, toCraft = {}, fromAH = {},
        recipeCosts = 350, recipeRows = { { recipe = W.CAPE, name = "Cape", cost = 350, sourceInfo = { type = "vendor", cost = 350 } } },
        rows = {
            row(101, "Wool", 260, 100, 160, { isVendor = true }),
            row(102, "Bolt", 55, 0, 0, { craftable = true, crafted = true, craftRecipeName = "Bolt of Wool", craftQuantity = 55,
                children = { { itemId = 101, name = "Wool", need = 165 } } }),
            row(104, "Dye", 12, 12, 0),
        },
        buyTotal = 16000,
    }
    return { missing = missing, reagents = 16000, recipes = 350, spend = 16350, sale = 0, net = 16350 }
end

-- The row of step n on the Crafts tab.
local function stepRow(window, n)
    for _, row in ipairs(window.list.rows) do
        local d = row.desc
        if d.kind == "step" and d.badge and d.badge.text == tostring(n) then return row end
    end
end
-- Step n opened by a click on its row (when it is closed).
local function open(env, n)
    local row = stepRow(env.window, n)
    if not row.desc.open then env.ui.fire(row, "OnClick", "LeftButton") end
end
-- A click on a button of the window's list.
local function press(env, text)
    local _, button = W.findButton(env.window, text)
    assert(button, "no button " .. text)
    env.ui.fire(button, "OnClick", "LeftButton")
end
-- The numbers of the steps drawn open, in order.
local function openSteps(window)
    local out = {}
    for _, row in ipairs(window.list.rows) do
        if row.desc.kind == "step" and row.desc.open then out[#out + 1] = row.desc.badge.text end
    end
    return table.concat(out, ",")
end

-- Run the walk to its end. answer(n): what the n-th screenshot is answered
-- with ("ok" by default, "failed", or "none" for no event at all).
local function drive(env, answer)
    for _ = 1, 400 do
        if not env.walk.running then return true end
        env.ui.runTimers()
        if env.pending then
            env.pending = false
            local a = answer and answer(env.shots) or "ok"
            if a == "ok" then
                env.ui.event("SCREENSHOT_SUCCEEDED")
            elseif a == "failed" then
                env.ui.event("SCREENSHOT_FAILED")
            end
        end
    end
    return false
end

local function names(run)
    local out = {}
    for _, shot in ipairs(run.shots) do out[#out + 1] = shot.name end
    return table.concat(out, ",")
end

local function report(run)
    return table.concat(run.lines, "\n")
end

-- What the report says of one scene: the lines under its "== NN name =="
-- up to the blank line before the next scene (nil when it was not shot).
local function scene(run, name)
    local out
    for _, line in ipairs(run.lines) do
        if out then
            if line == "" then break end
            out[#out + 1] = line
        elseif line:match("^== %d+ (.-) ==$") == name then
            out = {}
        end
    end
    return out and (table.concat(out, "\n") .. "\n") or nil
end

local function shot(run, name)
    for _, s in ipairs(run.shots) do
        if s.name == name then return s end
    end
end

local function has(calls, name)
    for _, call in ipairs(calls) do
        if call == name then return true end
    end
    return false
end

T.section("the walk shoots every view of the live window", function()
    local env = setup()
    env.account = shoppingAccount()
    live(env, nil, altPath())
    local ok, why = env.walk:Start({})
    T.check("the walk starts", ok, why)
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB and _G.LPShotsDB.run
    T.check("the run is kept in the saved table", type(run) == "table")
    T.eq("scenes shot, in order", names(run),
        "as-found,crafts,crafts-open-1,crafts-open-2,crafts-hover,recipe-details,other-recipes,"
        .. "shopping,shopping-hover,crafts-more,shopping-more,profit,profit-auction")
    T.eq("one screenshot per scene", env.shots, #run.shots)
    T.eq("every screenshot answered ok", run.shots[3].result, "ok")
    T.eq("the clock of a screenshot is kept", run.shots[1].clock, "113026_181500")
    local text = report(run)
    T.check("the report names the client build", text:find("1.60.0", 1, true) ~= nil, text)
    T.check("the report has the screen size", text:find("2560x1440", 1, true) ~= nil)
    T.check("the report lists a run of the Crafts tab", text:find("Gloves", 1, true) ~= nil)
    T.check("the report has the opened run's buttons", text:find("[Recipe details] [Other recipes (2)]", 1, true) ~= nil, text)
    T.check("the report has the hover's tooltip", text:find("tooltip:", 1, true) ~= nil)
    T.check("the report says which scenes were skipped", text:find("crafts-bottom: skipped", 1, true) ~= nil)
    T.check("recipe details was asked for", has(env.calls, "details"))

    -- The Other recipes panel: step 1 (the run with other recipes) opened
    -- and its "Other recipes" pressed; the report has the window's header
    -- and list, and then the panel's rows.
    local other = scene(run, "other-recipes")
    T.check("the scene is reported", other ~= nil, text)
    other = other or ""
    T.check("the line before the list", other:find("\nnext: shop | Before you craft: take 40 Wool from the bank, ", 1, true) ~= nil, other)
    T.check("the title over the list", other:find("\nlist: Your plan | 2 recipes, 59 crafts\n", 1, true) ~= nil)
    T.check("the list's frames: how many", other:find("\nframes: 3\n", 1, true) ~= nil)
    T.check("a frame: its number, style, rows and badge", other:find("\n  1 current rows 1-4 badge 1\n  2 plain rows 5-6 badge 2\n"
        .. "  3 gap rows 7-7\nrows: 8, ", 1, true) ~= nil, other)
    T.check("the opened step's buttons", other:find("actions h=28 | [Recipe details] [Other recipes (2)]", 1, true) ~= nil)
    T.check("the panel", other:find("\npanel: Other recipes\n", 1, true) ~= nil)
    local panel = other:match("\npanel: Other recipes\n(.*)$") or ""
    T.check("the panel's frames", panel:find("^frames: 1\n  1 current rows 2%-2\n") ~= nil, panel)
    T.check("the panel's rows: the step first", panel:find("\n  [1] group h=24 | Step 1 | skill 143 to 160\n", 1, true) ~= nil)
    T.check("the panel's rows: the plan's run", panel:find("\n  [2] pick h=40 | 19x Gloves | In your plan | ", 1, true) ~= nil)
    T.check("the panel's rows: an other recipe with its Use button",
        panel:find("\n  [4] pick h=40 | Hat | you know it | +2s | 2 crafts more  [Use]\n", 1, true) ~= nil, panel)
    for _, name in ipairs({ "as-found", "crafts", "recipe-details", "shopping", "crafts-more" }) do
        T.check("no panel in the scene " .. name, (scene(run, name) or "panel:"):find("panel:", 1, true) == nil)
    end
    T.eq("the panel is closed again", env.addon.OtherRecipes.frame.shown, false)
end)

T.section("the other recipes' scene is skipped when there is nothing to show", function()
    local env = setup()
    live(env)    -- no run of the suite's path has other recipes
    T.check("the walk starts", env.walk:Start({}))
    T.check("the walk ends", drive(env))
    local text = report(_G.LPShotsDB.run)
    T.check("no run with other recipes: skipped", text:find("\nother-recipes: skipped\n", 1, true) ~= nil, text)
    T.check("the panel was not opened", not env.addon.OtherRecipes.frame.shown)
    T.eq("the open step is put back (none)", openSteps(env.window), "")

    env = setup({ noOtherRecipes = true })   -- an older LazyProf
    live(env, nil, altPath())
    T.check("without the panel: the walk starts", env.walk:Start({}))
    T.check("without the panel: the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    text = report(run)
    T.check("without the panel: skipped, no error", text:find("\nother-recipes: skipped\n", 1, true) ~= nil, text)
    T.eq("without the panel: the other scenes", names(run),
        "as-found,crafts,crafts-open-1,crafts-open-2,crafts-hover,recipe-details,shopping,crafts-more,shopping-more,profit,profit-auction")
end)

T.section("a list that scrolls is also shot at its end", function()
    local env = setup()
    live(env, 120)
    env.window.list.frame:SetVerticalScroll(30)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    T.check("the Crafts tab's end", names(run):find("crafts-bottom", 1, true) ~= nil, names(run))
    T.check("the Shopping tab's end", names(run):find("shopping-bottom", 1, true) ~= nil)
    T.check("the report says how far it is scrolled", report(run):find("scrolled 120 of 120", 1, true) ~= nil)
    T.eq("the scroll offset is back", env.window.list.frame:GetVerticalScroll(), 30)
end)

T.section("the walk leaves the window as it found it", function()
    local env = setup()
    live(env, nil, altPath())
    env.window:SelectTab("shopping", true)
    env.addon.db.profile.showAdvanced = true
    env.window:Render()
    env.window.expanded["craft:1"] = true
    local lastTab = env.addon.CharStore:Get().lastTab
    env.calls = {}
    for k in pairs(env.calls) do env.calls[k] = nil end
    T.check("the walk starts", env.walk:Start({}))
    T.check("the walk ends", drive(env))
    T.eq("the tab is back", env.window.tab, "shopping")
    T.eq("More options is back", env.addon.db.profile.showAdvanced, true)
    T.eq("the opened run is opened again", env.window.expanded["craft:1"], true)
    local opened = 0
    for _ in pairs(env.window.expanded) do opened = opened + 1 end
    T.eq("no other run is left opened or closed", opened, 1)
    T.eq("the remembered tab is not changed", env.addon.CharStore:Get().lastTab, lastTab)
    T.check("the tooltip is hidden", not env.ui.tooltip.shown)
    T.check("recipe details is closed again", has(env.calls, "detailsHide"))
    T.check("the panel was shot", names(_G.LPShotsDB.run):find("other-recipes", 1, true) ~= nil)
    T.eq("the Other recipes panel is closed again", env.addon.OtherRecipes.frame.shown, false)
    T.check("the window is still shown", env.window.frame:IsShown())
end)

T.section("the open step, both panels and the scroll offsets are put back", function()
    local env = setup({ details = true })
    live(env, 120, altPath())
    local window, other, details = env.window, env.addon.OtherRecipes, env.addon.RecipeDetails
    -- Before the walk: recipe details on the Shirt (step 2's button), then
    -- step 1 opened with its Other recipes panel, both lists scrolled.
    open(env, 2)
    press(env, "Recipe details")
    open(env, 1)
    press(env, "Other recipes (2)")
    T.check("fixture: both panels shown", other.frame.shown and details.frame.shown)
    T.check("fixture: recipe details on the Shirt", details.currentRecipe == W.SHIRT)
    window.list.frame:SetVerticalScroll(30)
    other.list.frame:SetVerticalScroll(12)
    env.calls = {}
    T.check("the walk starts", env.walk:Start({}))
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    T.check("the panel's own scene was shot", shot(run, "other-recipes") ~= nil, names(run))
    T.check("the view as found has the panel", (scene(run, "as-found") or ""):find("\npanel: Other recipes\n", 1, true) ~= nil)
    T.check("the next view has not", (scene(run, "crafts") or "panel:"):find("panel:", 1, true) == nil)
    T.eq("the tab", window.tab, "path")
    T.eq("More options", env.addon.db.profile.showAdvanced, false)
    T.eq("the open step: step 1 again, and only it", openSteps(window), "1")
    T.eq("the panel is shown again", other.frame.shown, true)
    T.eq("on the step it showed", other.from, 143)
    local _, button = W.findButton(window, "Other recipes (2)")
    T.eq("the step's button is held down again", button and button.buttonState, "PUSHED")
    T.eq("recipe details is shown again", details.frame.shown, true)
    T.check("on the recipe it showed", details.currentRecipe == W.SHIRT, details.currentRecipe and details.currentRecipe.name)
    T.eq("the list's scroll offset", window.list.frame:GetVerticalScroll(), 30)
    T.eq("the panel's scroll offset", other.list.frame:GetVerticalScroll(), 12)
    for _, forbidden in ipairs({ "pin", "unpin", "target", "recalc", "plan" }) do
        T.check("no '" .. forbidden .. "' call", not has(env.calls, forbidden))
    end
end)

T.section("the walk presses nothing that changes a plan", function()
    local env = setup()
    live(env, nil, altPath())
    env.walk:Start({})
    drive(env)
    T.check("fixture: the panel with its Use buttons was shot", names(_G.LPShotsDB.run):find("other-recipes", 1, true) ~= nil)
    for _, forbidden in ipairs({ "pin", "unpin", "target", "recalc", "plan" }) do
        T.check("no '" .. forbidden .. "' call", not has(env.calls, forbidden))
    end
    T.eq("no recipe is pinned", #env.addon.CharStore:Profession("tailoring").pins, 0)
    T.eq("no craft-or-buy choice is stored", next(env.addon.CharStore:Get().craftChoices or {}), nil)
end)

T.section("without a window the walk opens planning and closes it again", function()
    local env = setup()
    env.playerSkill = 143
    T.check("no window before", env.window.frame == nil)
    T.check("the walk starts", env.walk:Start({}))
    T.check("planning was opened", env.window.mode == "planning" and env.window.frame:IsShown())
    T.check("the walk ends", drive(env))
    T.check("planning is closed again", env.window.planning == nil and not env.window.frame:IsShown())
    T.check("scenes were shot", #_G.LPShotsDB.run.shots >= 3, names(_G.LPShotsDB.run))
    T.check("the report says the probe opened planning",
        report(_G.LPShotsDB.run):find("opened by the probe", 1, true) ~= nil)
end)

T.section("opened runs go back to the profession they belong to", function()
    local env = setup()
    env.playerSkill = 143
    -- Alchemy (the first trained profession by name) has a run the player
    -- opened earlier this session; no window is on screen now.
    env.window.states.alchemy = { expanded = { ["craft:1"] = true }, search = "" }
    T.check("the walk starts", env.walk:Start({}))
    T.eq("planning opened on the first trained profession", env.window.planning.profKey, "alchemy")
    T.check("the walk ends", drive(env))
    T.eq("its opened run is opened again", env.window.states.alchemy.expanded["craft:1"], true)
    T.eq("the view left behind got none of it", env.window.expanded["craft:1"], nil)
end)

T.section("a failed or unanswered screenshot is recorded and the walk goes on", function()
    local env = setup()
    live(env)
    env.walk:Start({})
    T.check("the walk ends", drive(env, function(n)
        if n == 2 then return "failed" end
        if n == 3 then return "none" end
        return "ok"
    end))
    local run = _G.LPShotsDB.run
    T.eq("the failed one", run.shots[2].result, "failed")
    T.eq("the unanswered one", run.shots[3].result, "no answer")
    T.eq("the next one is fine", run.shots[4].result, "ok")
    T.eq("all scenes were tried (the Profit tab is always there on Forever)", #run.shots, 11)
end)

T.section("combat: no start, and a walk under way stops and tidies up", function()
    local env = setup()
    live(env)
    env.ui.combat = true
    local ok, why = env.walk:Start({})
    T.check("no start in combat", not ok and tostring(why):find("combat") ~= nil, why)
    env.ui.combat = false
    env.walk:Start({})
    env.ui.runTimers()
    env.ui.combat = true
    env.ui.event("PLAYER_REGEN_DISABLED")
    T.check("the walk stopped", not env.walk.running)
    T.check("the report says why", report(_G.LPShotsDB.run):find("stopped: combat", 1, true) ~= nil)
    T.eq("the tab is back", env.window.tab, "path")
    -- A new walk right away: the stopped walk's timer must not drive it.
    env.ui.combat = false
    env.ui.event("PLAYER_REGEN_ENABLED")   -- LazyProf shows its window again
    env.pending = false
    local before = env.shots
    T.check("a new walk starts", env.walk:Start({}))
    env.ui.runTimers()
    T.eq("one screenshot per round of timers, not two", env.shots - before, 1)
    T.check("the new walk ends", drive(env))
    T.eq("with every scene once", #_G.LPShotsDB.run.shots, 11)
end)

T.section("a second start while walking is refused", function()
    local env = setup()
    live(env)
    T.check("first start", env.walk:Start({}))
    local ok = env.walk:Start({})
    T.check("second start refused", not ok)
    drive(env)
end)

T.section("frame rectangles are reported in screen pixels", function()
    local env = setup()
    live(env, nil, altPath())
    local frame = env.window.frame
    function frame:GetRect() return 100, 200, 380, 500 end
    function frame:GetEffectiveScale() return 0.75 end
    -- The Other recipes panel at the window's right (when it is shown).
    local panel = env.addon.OtherRecipes.frame
    function panel:GetRect() return 486, 260, 368, 440 end
    function panel:GetEffectiveScale() return 0.75 end
    env.walk:Start({})
    drive(env)
    local run = _G.LPShotsDB.run
    -- factor = 0.75 * 1440 / 768 = 1.40625
    T.eq("crop of the first scene (x y w h)", run.shots[1].crop, "141 456 534 703")
    T.eq("screen size kept with the shot", run.shots[1].screen, "2560 1440")
    T.check("the rectangle is in the report",
        report(run):find("LazyProfGuideWindow px=141,456,534,703", 1, true) ~= nil, report(run))
    local otherShot = shot(run, "other-recipes")
    T.eq("the panel's scene: its crop takes in the panel", otherShot and otherShot.crop, "141 456 1060 703")
    T.check("the panel's rectangle is in its scene",
        (scene(run, "other-recipes") or ""):find("\nframe: LazyProfOtherRecipes px=683,456,518,619\n", 1, true) ~= nil,
        scene(run, "other-recipes"))
    T.eq("no other scene's crop does", shot(run, "recipe-details").crop, "141 456 534 703")
end)

T.section("rows are reported as drawn, with cut texts marked", function()
    local env = setup()
    live(env)
    local row = W.findRow(env.window, "Gloves")
    for _, region in ipairs(row.regions) do
        if region.kind == "FontString" and region.shown and tostring(region.text):find("Gloves", 1, true) then
            function region:IsTruncated() return true end
        end
    end
    -- A chip is a frame of its own on its row: its cut name is marked too.
    local chips
    for _, r in ipairs(env.window.list.rows) do
        if r.desc.kind == "chips" and not chips then chips = r end
    end
    local chipText = chips.chips[1].text
    function chipText:IsTruncated() return true end
    env.walk:Start({})
    drive(env)
    local text = report(_G.LPShotsDB.run)
    T.check("a step: its number, title, tag, sub-line and amount",
        text:find("step 1 h=44 | 19x Gloves | NOW | Skill 143 to 160 - orange until 150, then yellow | 19s", 1, true) ~= nil, text)
    T.check("a cut text is marked", text:find('TRUNC:"19x Gloves"', 1, true) ~= nil)
    T.check("a cut text on a chip is marked", text:find('[buy 19]  TRUNC:"19 MatGloves"', 1, true) ~= nil)
    T.check("a chips row: each chip with what is to do", text:find("chips h=24 | 19 MatGloves [buy 19] ; ", 1, true) == nil
        and text:find("chips h=24 | 19 MatGloves [buy 19]", 1, true) ~= nil, text)
    T.check("an opened step's actions row: its buttons", text:find("actions h=28 | [Recipe details]", 1, true) ~= nil, text)
    T.check("the opened step says so", text:find("19x Gloves | NOW | Skill 143 to 160 - orange until 150, then yellow | 19s  (opened)", 1, true) ~= nil, text)
    T.check("colour codes are stripped", text:find("|c", 1, true) == nil)
end)

T.section("the cost is reported per box, in plain letters", function()
    local env = setup()
    env.account = { missing = { rows = {}, recipeRows = {}, buyTotal = 612948, recipeCosts = 42015 },
        reagents = 612948, recipes = 42015, spend = 654963, sale = 323426, net = 331537 }
    env.stockSaves = 10216
    env.addon.db.profile.useMargin = true
    env.window:Update(W.path({ sale = { mode = "vendor", values = {}, sources = {} } }))
    env.window.list.frame.scrollRange = 0
    env.walk:Start({})
    drive(env)
    local text = report(_G.LPShotsDB.run)
    T.check("a box: caption, amount and its notes",
        text:find("cost: You spend | 65g 49s 63c | reagents 61g 29s 48c; recipes 4g 20s 15c; excluding gaps", 1, true) ~= nil, text)
    T.check("the box of what comes back", text:find("cost: Back from selling | 32g 34s 26c | crafts sold to a vendor", 1, true) ~= nil)
    T.check("the result", text:find("cost: Net cost | 33g 15s 37c | your own stock saves 1g 2s 16c", 1, true) ~= nil)
    T.check("a footnote", text:find("cost note: Includes 15% spare crafts", 1, true) ~= nil)
    T.check("no coin icons in the report", text:find("|T", 1, true) == nil)
    T.check("no receipt lines any more", text:find("receipt:", 1, true) == nil)
end)

T.section("the line before the list is reported in plain letters", function()
    local env = setup()
    env.account = { missing = { rows = {}, recipeRows = { {}, {} }, buyTotal = 0, recipeCosts = 0 },
        reagents = 0, recipes = 0, spend = 0, sale = 0, net = 0 }
    env.window:Update(W.path({ sale = { mode = "vendor", values = {}, sources = {} } }))
    env.window.list.frame.scrollRange = 0
    env.walk:Start({})
    drive(env)
    local run = _G.LPShotsDB.run
    local text = report(run)
    T.check("the line: kind and text", text:find("next: shop | Before you craft: buy 2 recipes.", 1, true) ~= nil, text)
    T.check("on the Crafts view", (scene(run, "crafts") or ""):find("\nnext: shop | ", 1, true) ~= nil)
    local shopping = 0
    for _, s in ipairs(run.shots) do
        if s.name:find("^shopping") then
            shopping = shopping + 1
            T.check("on the Shopping view there is none: " .. s.name, (scene(run, s.name) or "next:"):find("next:", 1, true) == nil)
        end
    end
    T.check("fixture: Shopping views were shot", shopping >= 2, names(run))
end)

T.section("the Shopping tab is reported frame by frame, notes with their badges", function()
    local env = setup()
    env.account = shoppingAccount()
    live(env)
    -- Where the client draws a table row's texts (GetLeft): the name, the
    -- four columns, the mark last - though the row makes the mark first.
    env.window:SelectTab("shopping")
    for _, r in ipairs(env.window.list.rows) do
        if r.desc.kind == "cols" then
            local lefts = { [r.text] = 22, [r.mark] = 380 }
            for i, col in ipairs(r.cols) do lefts[col] = 170 + 30 * i end
            for region, left in pairs(lefts) do
                function region:GetLeft() return left end
            end
        end
    end
    env.window:SelectTab("path")
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    local text = report(run)
    T.check("a table row: its texts left to right, as drawn",
        text:find("cols h=18 | Wool | 260 | 100 | 160 | 1g 60s | vendor\n", 1, true) ~= nil, text)
    T.check("an owned reagent's tick in its Buy cell", text:find("cols h=18 | Dye | 12 | 12 | ok | -\n", 1, true) ~= nil)
    T.check("the title over the list", text:find("\nlist: Your shopping list | 1 reagent and 1 recipe to buy\n", 1, true) ~= nil)
    T.check("the Shopping tab's frames", (scene(run, "shopping") or ""):find("\nframes: 3\n  1 plain rows 1-", 1, true) ~= nil,
        scene(run, "shopping"))
    T.check("a frame's head: its title and its total", text:find("group h=24 | Buy | 1g 60s\n", 1, true) ~= nil, text)
    T.check("a frame's head without a total", text:find("group h=24 | Collect first\n", 1, true) ~= nil)
    T.check("the Learn frame's head", text:find("group h=24 | Learn | 3s 50c\n", 1, true) ~= nil)
    T.check("a note: its text, its badges and what follows them",
        text:find("line h=14 | for step [1], to make Bolt\n", 1, true) ~= nil)
    T.check("a note with only a badge", text:find("line h=14 | for step [2]\n", 1, true) ~= nil)
    T.check("the owned reagents' title", text:find("line h=20 | You already have\n", 1, true) ~= nil)
    T.check("no sum rows any more", text:find("Reagents to buy", 1, true) == nil and text:find("Recipes to learn", 1, true) == nil)
    T.check("the Shopping tab's hover is still shot", names(run):find("shopping-hover", 1, true) ~= nil, names(run))
end)

T.section("callbacks: start, status and done", function()
    local env = setup()
    live(env)
    local seen = { status = 0 }
    env.walk:Start({
        onStart = function() seen.start = true end,
        onStatus = function(text) seen.status = seen.status + 1; seen.last = text end,
        onDone = function(summary) seen.done = summary end,
    })
    drive(env)
    T.check("onStart ran", seen.start)
    T.check("onStatus ran per scene", seen.status >= 11, seen.status)
    T.check("onDone has the count", tostring(seen.done):find("11 screenshots", 1, true) ~= nil, seen.done)
end)

-- The panel -----------------------------------------------------------------------

-- A window environment with the panel loaded and logged in, as on a machine
-- where LPShots was just enabled in the addon list (`saved`: its saved table).
local function withPanel(saved)
    local env = setup({ panel = true, saved = saved })
    env.ui.event("PLAYER_LOGIN")
    return env, env.ns.Panel
end

T.section("LPShots enabled in the addon list is all the panel needs", function()
    local env, panel = withPanel()
    T.check("fixture: debug messages are off", not env.addon.db.profile.debug)
    T.check("hidden at login: no profession open", not panel.frame:IsShown())
    env.ui.runTimers()
    T.check("the chat says it is loaded and where the panel comes",
        tostring(env.chatMessage):find("open a profession", 1, true) ~= nil, env.chatMessage)
    live(env)
    T.check("shown with a profession open", panel.frame:IsShown())
    env.window:OnProfessionClosed()
    T.check("hidden when the LazyProf window closes", not panel.frame:IsShown())
    live(env)
    T.check("shown again with the next profession window", panel.frame:IsShown())
end)

T.section("the switch in LazyProf's options turns the panel off", function()
    local env, panel = withPanel()
    live(env)
    local option = env.addon.options.args.debug.args.lpshotsPanel
    T.check("the switch is in LazyProf's debug options", type(option) == "table" and option.type == "toggle")
    T.eq("it shows without debug messages", option.hidden, nil)
    T.eq("it starts on", option.get(), true)
    option.set(nil, false)
    T.check("turned off: the panel goes", not panel.frame:IsShown())
    T.eq("kept in the probe's own saved table", _G.LPShotsDB.panelOff, true)

    env, panel = withPanel({ panelOff = true })
    env.ui.runTimers()
    T.check("still off after a reload: the chat says so", tostring(env.chatMessage):find("switched off", 1, true) ~= nil,
        env.chatMessage)
    live(env)
    T.check("and the panel stays away", not panel.frame:IsShown())
    env.addon.options.args.debug.args.lpshotsPanel.set(nil, true)
    T.check("turned on: it is back at once", panel.frame:IsShown())
end)

T.section("the switch of the older panel does not keep this one away", function()
    local env, panel = withPanel({ schema = 1, panel = false })
    live(env)
    T.check("shown", panel.frame:IsShown())
end)

T.section("options that cannot take the switch do not cost the panel", function()
    local env = setup({ panel = true })
    env.addon.options = nil
    env.ui.event("PLAYER_LOGIN")
    live(env)
    T.check("shown", env.ns.Panel.frame:IsShown())
end)

T.section("beside a planning view button 1 walks as well", function()
    local env, panel = withPanel()
    env.playerSkill = 143
    env.open = false
    env.window:OpenPlanning("tailoring")
    T.check("the planning view is shown", env.window.frame:IsShown() and env.window.mode == "planning")
    T.check("the panel is shown", panel.frame:IsShown())
    env.ui.fire(panel.walkButton, "OnClick", "LeftButton")
    T.check("it walks", env.walk.running)
    T.check("the walk ends", drive(env))
    T.check("the planning view is still there", env.window.frame:IsShown() and env.window.mode == "planning")
    T.check("the Crafts tab was shot", names(_G.LPShotsDB.run):find("crafts", 1, true) ~= nil, names(_G.LPShotsDB.run))
    T.check("step 2 is next", panel.next == panel.reloadButton)
end)

T.section("the panel: two numbered buttons, and it says which one is next", function()
    local env, panel = withPanel()
    live(env)
    T.check("the panel is shown", panel.frame:IsShown())
    T.check("button 1 is numbered", tostring(panel.walkButton:GetText()):find("^1 ") ~= nil, panel.walkButton:GetText())
    T.check("button 2 is numbered", tostring(panel.reloadButton:GetText()):find("^2 ") ~= nil)
    T.check("it starts at step 1", tostring(panel.step:GetText()):find("Step 1 of 2: press 1", 1, true) ~= nil, panel.step:GetText())
    T.check("button 1 is the marked one", panel.next == panel.walkButton)
    env.ui.fire(panel.walkButton, "OnClick", "LeftButton")
    T.check("button 1 starts the walk", env.walk.running)
    T.check("the panel hides while walking", not panel.frame:IsShown())
    T.eq("no sound yet", #env.ui.sounds, 0)
    drive(env)
    T.check("the panel is back", panel.frame:IsShown())
    T.check("it says step 2", tostring(panel.step:GetText()):find("Step 2 of 2: press 2 now", 1, true) ~= nil, panel.step:GetText())
    T.check("button 2 is the marked one", panel.next == panel.reloadButton)
    T.check("the mark is shown", panel.mark:IsShown())
    T.check("the status has the count", tostring(panel.status:GetText()):find("11 screenshots", 1, true) ~= nil,
        panel.status:GetText())
    T.eq("a sound says it is done", env.ui.sounds[#env.ui.sounds], 8960)
    T.check("so does a line on the screen", tostring(env.screenMessage):find("press 2", 1, true) ~= nil, env.screenMessage)
    T.check("the report waits to be fetched", _G.LPShotsDB.awaitingGet == true)
    -- Closing the profession before pressing 2: the step is still there after.
    env.window:OnProfessionClosed()
    live(env)
    T.check("step 2 is kept across a closed window", tostring(panel.step:GetText()):find("Step 2 of 2", 1, true) ~= nil)
    env.ui.fire(panel.reloadButton, "OnClick", "LeftButton")
    T.check("button 2 reloads", env.reloaded)
    env.ui.combat = true
    env.ui.event("PLAYER_REGEN_DISABLED")
    T.check("the panel hides in combat", not panel.frame:IsShown())
    env.ui.combat = false
    env.ui.event("PLAYER_REGEN_ENABLED")
    T.check("the panel is back after combat", panel.frame:IsShown())
end)

T.section("after the reload: a line says to fetch the files", function()
    local env, panel = withPanel({ schema = 1, awaitingGet = true, run = { lines = {}, shots = {} } })
    env.ui.runTimers()
    T.check("the screen says the report is saved", tostring(env.screenMessage):find("make get", 1, true) ~= nil, env.screenMessage)
    T.check("so does the chat", tostring(env.chatMessage):find("make get", 1, true) ~= nil, env.chatMessage)
    T.eq("it says so once", _G.LPShotsDB.awaitingGet, nil)
    T.eq("the panel is still on", env.addon.options.args.debug.args.lpshotsPanel.get(), true)
    T.check("the panel stays hidden without a profession window", not panel.frame:IsShown())
    live(env)
    T.check("and starts at step 1 with the next one", tostring(panel.step:GetText()):find("Step 1 of 2", 1, true) ~= nil)
end)

T.section("the panel after a walk that was stopped: press 1 again", function()
    local env, panel = withPanel()
    live(env)
    env.ui.fire(panel.walkButton, "OnClick", "LeftButton")
    env.ui.runTimers()
    env.ui.combat = true
    env.ui.event("PLAYER_REGEN_DISABLED")
    env.ui.combat = false
    env.ui.event("PLAYER_REGEN_ENABLED")
    T.check("the panel is back", panel.frame:IsShown())
    T.check("it says the walk stopped", tostring(panel.step:GetText()):find("Stopped", 1, true) ~= nil, panel.step:GetText())
    T.check("button 1 is the marked one", panel.next == panel.walkButton)
    T.check("nothing waits to be fetched", not _G.LPShotsDB.awaitingGet)
end)

T.section("a start that is refused says why", function()
    local env, panel = withPanel()
    live(env)
    env.ui.combat = true    -- (no combat event: only the walk's own check)
    env.ui.fire(panel.walkButton, "OnClick", "LeftButton")
    T.check("the status says why", tostring(panel.status:GetText()):find("combat", 1, true) ~= nil, panel.status:GetText())
    T.check("still at step 1", panel.next == panel.walkButton)
end)

-- The Profit tab ---------------------------------------------------------------------
-- Recipes and prices as in the owner's reports (as test_profit_tab), judged by the
-- real engine; the book, the requirement and the prices stubbed.

local function PInfo(kind, price, source, age)
    return { kind = kind, price = price, source = source, ageDays = age, tooOld = false, disagree = false }
end
local function Today(p) return PInfo("market", p, "Auctionator, today", 0) end
local function Rec(id, name, output, reagents)
    local r = { id = id, name = name, learned = true, output = output, qmin = 1, qmax = 1, reagents = {} }
    for i, pair in ipairs(reagents) do r.reagents[i] = { itemId = pair[1], count = pair[2] } end
    return r
end
local PRECIPES = {
    [10572] = Rec(10572, "Wild Leather Leggings", 8212, { { 4304, 16 }, { 8153, 2 }, { 8172, 2 } }),
    [10482] = Rec(10482, "Cured Thick Hide", 8172, { { 8171, 1 }, { 8150, 1 } }),
    [10544] = Rec(10544, "Wild Leather Vest", 8211, { { 4304, 12 }, { 8153, 2 }, { 8172, 1 } }),
    [10574] = Rec(10574, "Wild Leather Cloak", 8214, { { 4304, 16 }, { 8153, 2 }, { 8172, 2 } }),
    [9001] = Rec(9001, "Never Cloak", 9201, { { 9101, 1 }, { 9102, 1 } }),
}
local PJUDGE = { 10572, 10544, 10574, 9001 }
local PPRICES = { [4304] = Today(499), [8153] = Today(33), [8171] = Today(691), [8150] = Today(283),
    [9101] = PInfo("fixed", 900, "vendor (list)") }   -- (none for the Never Cloak's dye)
local PSELL = { [8212] = 11585, [8211] = 8100, [8214] = 9017, [9201] = 1500 }
local PSTOCK = { [4304] = 100, [8150] = 18 }

-- A walk environment with the Profit tab on. atCap: Tailoring 300 of 300 (Crafts is
-- not there); else 150 of 300. What the recipes make is green armour of item level 53 (what
-- the Never Cloak makes is white, which nothing comes out of), for "Sell to" Disenchant.
local PMATERIALS = { [11176] = Today(4000), [16202] = Today(5000), [14343] = Today(8000) }
local function PFacts(id)
    return { sell = PSELL[id] or 0, bind = 0, class = 4, level = 53, quality = id == 9201 and 1 or 2 }
end
local function profitEnv(atCap, noWindow)
    local env = setup({ profit = true })
    local addon = env.addon
    addon.Client.GetLine = function() return "tailoring", atCap and 300 or 150, 300 end
    addon.db.profile.profit = { minLeave = 1000, mode = "vendor", sort = "profit" }
    env.yours = {}
    addon.ProfitBook = {
        Capture = function() return { savedAt = 1, count = 5, recipes = {} }, { ms = 1 } end,
        All = function() return {} end, Current = function() return true end, Learned = function() return {} end,
        Has = function() return true end,
    }
    addon.Pathfinder.Requirement = function() return nil end
    addon.ProfitPrices = {
        HouseKey = function() return "EU-PvP-Alliance" end,
        BeginRun = function() end,
        Lookup = function(_, id) return PPRICES[id] or { kind = "none", source = "none" } end,
        SetYours = function(_, itemId, copper) env.yours[#env.yours + 1] = { itemId, copper } return true end,
    }
    addon.Client.ItemFacts = function(_, id) return PFacts(id) end
    local E = addon.ProfitEngine
    addon.Profit.Judgement = function(_, _, _, o)
        local result = E.Judge({
            mode = o.mode, minLeave = o.minLeave, cutPercent = 5, staleDays = 3,
            recipes = PRECIPES, judge = PJUDGE,
            price = function(id) return PPRICES[id] or { kind = "none", source = "none" } end,
            market = function() return { kind = "none", source = "none" } end,
            facts = PFacts,
            disenchant = function(id, facts) return addon.ProfitDisenchant.Of(id, facts, false) end,
            material = function(id) return PMATERIALS[id] or { kind = "none", source = "none" } end,
            bound = function() return false end, stock = PSTOCK,
        })
        local head = { mode = o.mode, minLeave = o.minLeave, book = { learned = #PJUDGE }, loading = 0,
            names = function(id) return "item " .. id end, sources = { auctionator = true },
            todayCount = 4, marketCount = 4, yoursCount = 0 }
        return result, head, PSTOCK
    end
    if noWindow then
        env.window.list = nil
    elseif atCap then
        env.window:Update(W.path({ steps = {}, gaps = {}, totalCost = 0, nothingLeft = true,
            actualSkill = 300, currentSkill = 300 }))
    else
        live(env)
    end
    if env.window.list then env.window.list.frame.scrollRange = 0 end
    return env
end

local MIN_SCENES = "profit-min-10s,profit-min-1g-2s-3c,profit-min-widest,profit-reached,profit-price-box,profit-hidden"
local DISENCHANT_SCENES = ",profit-disenchant,profit-disenchant-out"
local PROFIT_SCENES = "profit,profit-2,profit-folds,profit-cost,profit-auction,profit-search,profit-50," .. MIN_SCENES
    .. DISENCHANT_SCENES
-- The same in a world where a reagent can be bought or made, one of them beside a dear one.
local SWITCH_SCENES = "profit,profit-2,profit-folds,profit-cost,profit-auction,profit-search,profit-50,"
    .. "profit-switch,profit-dear," .. MIN_SCENES .. DISENCHANT_SCENES
-- The probe's own orders, taken away again.
local ADDED_SCENES = "order-disenchant,order-50,order-two,order-made"
local ORDER_SWITCH = ",order-switch"   -- (in the world with a switch)

-- fn() in that world: the hide has a price ready-made too, and the Dear Tunic takes one
-- hide and a reagent of more than 1g.
local function withSwitch(fn)
    PPRICES[8172], PPRICES[9103] = Today(990), Today(15000)
    PRECIPES[9003] = Rec(9003, "Dear Tunic", 9203, { { 8172, 1 }, { 9103, 1 } })
    PSELL[9203] = 17500
    PJUDGE[#PJUDGE + 1] = 9003
    fn()
    PJUDGE[#PJUDGE] = nil
    PPRICES[8172], PPRICES[9103], PRECIPES[9003], PSELL[9203] = nil, nil, nil, nil
end

local function uiState(ui)
    local ways, folds = {}, {}
    for id, own in pairs(ui.ways or {}) do for k, v in pairs(own) do ways[#ways + 1] = id .. ":" .. k .. "=" .. tostring(v) end end
    for k, v in pairs(ui.folds or {}) do folds[#folds + 1] = k .. "=" .. tostring(v) end
    table.sort(ways) table.sort(folds)
    return table.concat({ tostring(ui.sel), tostring(ui.n), tostring(ui.last), tostring(ui.ordered),
        table.concat(ways, ","), table.concat(folds, ","), tostring(ui.editing), tostring(ui.search) }, "|")
end

-- The session's state as shown, the saved choices, and what the shopping order holds.
local function profitState(env)
    local profit, order = env.addon.db.profile.profit, env.addon.ProfitOrder:Get("tailoring")
    return table.concat({ uiState(env.window.profitUi or { n = 1, last = 1 }), profit.mode, profit.sort,
        tostring(profit.minLeave), "picks " .. #order.picks }, "|")
end

T.section("the Profit tab at the cap: its scenes, and the Crafts scenes are skipped", function()
    local env = profitEnv(true)
    T.eq("fixture: the tab shown is Profit", env.window.tab, "profit")
    env.window:SelectTab("path")   -- the choice Crafts, shown as Profit at the cap
    T.eq("fixture: the choice is Crafts, the tab shown Profit", env.window.chosenTab .. "," .. env.window.tab, "path,profit")
    env.addon.CharStore:Get().lastTab = "shopping"
    local found = profitState(env)
    T.check("the walk starts", env.walk:Start({}))
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    T.eq("scenes shot", names(run), "as-found," .. PROFIT_SCENES .. "," .. ADDED_SCENES)
    T.check("no picture of a Shopping tab with nothing on it", report(run):find("\nshopping: skipped\n", 1, true) ~= nil
        and report(run):find("\nshopping-more: skipped\n", 1, true) ~= nil)
    local text = report(run)
    T.check("the Crafts scenes say skipped", text:find("\ncrafts: skipped (no Crafts tab here)\n", 1, true) ~= nil, text)
    T.check("so does the Crafts bottom", text:find("\ncrafts-bottom: skipped (no Crafts tab here)\n", 1, true) ~= nil)
    T.check("no screenshot of Profit under a Crafts name", (scene(run, "crafts") or "") == "")
    local head = scene(run, "profit") or ""
    T.check("the head line, whole", head:find("\nprofit head: sell to=vendor | min profit=0g 10s 0c | order=profit\n", 1, true) ~= nil, head)
    T.check("the titles, whole", head:find("\nprofit titles: [] | Cost | Vendor pays | Profit [sorted]\n", 1, true) ~= nil, head)
    T.check("a recipe row, whole", head:find("\n  [1] entry h=22 | Wild Leather Leggings | 99s 98c | 1g 15s 85c | 15s 87c"
        .. "  (chosen)\n", 1, true) ~= nil, head)
    T.check("the chosen recipe, whole", head:find("\nchosen: Wild Leather Leggings | x1 | no note | [Add 1 to Shopping]\n", 1, true) ~= nil, head)
    T.check("a line per box of its sum", head:find("\nchosen sum: Profit | 15s 87c", 1, true) ~= nil, head)
    T.check("its reagents' titles", head:find("\nchosen titles: Reagent | Have | Buy | Price (no scan) | Max price (each)\n", 1, true) ~= nil, head)
    T.check("its reagents", head:find("cols h=22 | ", 1, true) ~= nil and head:find("item 4304", 1, true) ~= nil, head)
    local other = scene(run, "profit-2") or ""
    T.check("the next scene chose another recipe", other:find("\nchosen: Wild Leather", 1, true) ~= nil
        and other:find("\nchosen: Wild Leather Leggings", 1, true) == nil, other)
    T.check("the folds scene opened one", (scene(run, "profit-folds") or ""):find("(opened)", 1, true) ~= nil)
    T.check("the list in one line", head:find("\nlist: 2 leave Min profit\n", 1, true) ~= nil, head)
    T.check("no recipe with a switch: said", text:find("\nprofit-switch: skipped (no recipe with a Buy / Make switch)\n", 1, true) ~= nil, text)
    T.check("nor one beside a dear reagent",
        text:find("\nprofit-dear: skipped (no recipe with a switch beside a price of 1g or more)\n", 1, true) ~= nil, text)
    T.check("the auction scene says its mode", (scene(run, "profit-auction") or ""):find("sell to=auction", 1, true) ~= nil)
    -- everything as found
    T.eq("the choice of tab is back", env.window.chosenTab, "path")
    T.eq("the tab shown", env.window.tab, "profit")
    T.eq("the remembered tab", env.addon.CharStore:Get().lastTab, "shopping")
    T.eq("chosen recipe, number, ways, folds, mode, sort, amounts, order", profitState(env), found)
    T.eq("no own price was written", #env.yours, 0)
    T.check("no price box is left", env.window.profitPanel.list:EditingCell() == nil)
end)

T.section("a walk at the cap leaves the next leveling profession on Crafts", function()
    local env = profitEnv(true)
    env.window:SelectTab("path")
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    T.eq("the choice is still Crafts", env.window.chosenTab, "path")
    env.addon.Client.GetLine = function() return "tailoring", 150, 300 end
    live(env)
    T.eq("a profession below the cap shows Crafts", env.window.tab, "path")
end)

T.section("the Profit tab below the cap: all scenes, the Crafts ones too", function()
    local env = profitEnv(false)
    T.eq("fixture: Crafts shown", env.window.tab, "path")
    local found, choice = profitState(env), env.window.chosenTab
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local list = names(_G.LPShotsDB.run)
    T.check("Crafts scenes are there", list:find("crafts,crafts-open-1", 1, true) ~= nil, list)
    local ending = PROFIT_SCENES .. "," .. ADDED_SCENES
    T.check("the Profit scenes end the list", list:sub(-#ending) == ending, list)
    T.eq("the tab is back", env.window.tab, "path")
    T.eq("the choice is back", env.window.chosenTab, choice)
    T.eq("the Profit state is back", profitState(env), found)
    T.eq("no own price", #env.yours, 0)
end)

-- Run until the screenshot of scene `name` is asked for (not answered yet).
local function driveTo(env, name)
    for _ = 1, 400 do
        if not env.walk.running then return false end
        env.ui.runTimers()
        if env.pending then
            env.pending = false
            local last = env.walk.run.shots[#env.walk.run.shots]
            if last and last.name == name then return true end
            env.ui.event("SCREENSHOT_SUCCEEDED")
        end
    end
    return false
end

-- Recipes added to the shopping order on the Profit tab, the chosen one first
-- and then the vest; back on `tab` after.
local function addOrder(env, tab)
    local window = env.window
    window:SelectTab("profit")
    env.ui.fire(window.profitPanel.button, "OnClick")
    for _, row in ipairs(window.list.rows) do
        if row.desc.recipeId == 10544 then   -- (the vest: the scenes with a switch need the tunic)
            row.desc.onClick()
            break
        end
    end
    env.ui.fire(window.profitPanel.button, "OnClick")
    T.eq("fixture: two recipes in the order", env.addon.ProfitOrder:Count("tailoring"), 2)
    window.shoppingView = nil
    window:SelectTab(tab or "path")
    env.window.list.frame.scrollRange = 0
end

local function dump(value)
    if type(value) ~= "table" then return type(value) .. ":" .. tostring(value) end
    local keys = {}
    for k in pairs(value) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. dump(value[k]) end
    return "{" .. table.concat(out, ",") .. "}"
end

-- Everything the player keeps, and the session's state, as one text.
local function kept(env)
    local addon, window = env.addon, env.window
    local profile = addon.db.profile
    local sessions = {}
    for key, ui in pairs(window.profitUis or {}) do sessions[key] = uiState(ui) end
    return dump({
        profit = profile.profit, advanced = profile.showAdvanced and true or false,
        order = addon.CharStore:Profession("tailoring").profitOrder,
        hidden = addon.CharStore:Profession("tailoring").hiddenRecipes,
        hiddenShown = addon.ProfitHidden:Shown("tailoring"),
        yours = env.yours, sessions = sessions,
        chosenTab = window.chosenTab, tab = window.tab, shoppingView = window.shoppingView,
        orderFolds = window.orderFolds or {},
        source = window.shoppingSource, orderKey = window.orderProfKey,
        lastTab = addon.CharStore:Get().lastTab,
    })
end

-- A player's own Profit state: not the walk's, not the defaults.
local function playerState(env)
    local ui = env.window.profitUi
    ui.n, ui.last = 7, 7
    ui.folds.unjudged = true
    ui.search = "leather"
    ui.ways[10572] = { [8172] = "make" }
    env.addon.db.profile.profit.sort = "sale"
    env.addon.CharStore:Get().lastTab = "shopping"
    env.window.orderFolds = { [10572] = true }
end

-- Every writer of the order and of a price, counted.
local function spy(env)
    local writes = {}
    local O = env.addon.ProfitOrder
    for _, name in ipairs({ "Add", "SetCount", "CountCraft", "Update", "Remove", "SetWay" }) do
        local original = O[name]
        O[name] = function(...)
            writes[#writes + 1] = name
            return original(...)
        end
    end
    local yours = env.addon.ProfitPrices.SetYours
    env.addon.ProfitPrices.SetYours = function(...)
        writes[#writes + 1] = "SetYours"
        return yours(...)
    end
    return writes
end

local ALL_PROFIT = PROFIT_SCENES .. ",order," .. ADDED_SCENES

T.section("the new Profit scenes: what each one shows", function()
    local env = profitEnv(false)
    addOrder(env)
    env.window:SelectTab("profit")   -- the second recipe stays chosen
    env.window.list.frame.scrollRange = 0
    env.window.profitUi.sel = nil
    env.window:Render()
    env.window:SelectTab("path")
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    local list = names(run)
    T.eq("the Profit and order scenes end the list", list:sub(-#ALL_PROFIT), ALL_PROFIT)
    local function of(name) return scene(run, name) or "" end

    local found = of("profit")
    T.check("the first recipe is chosen", found:find("\n  [1] entry h=22 | Wild Leather Leggings | x1 | 99s 98c"
        .. " | 1g 15s 85c | 15s 87c  (chosen)\n", 1, true) ~= nil, found)
    T.check("the Shopping tab's label", found:find("\nshopping tab: Shopping (2)\n", 1, true) ~= nil, found)
    T.check("no switch on the Profit tab", found:find("switch:", 1, true) == nil)

    local second = of("profit-2")
    T.check("the second recipe is chosen", second:find("\nchosen: Wild Leather Vest | ", 1, true) ~= nil, second)
    T.check("and marked in the list", second:find("Wild Leather Vest | x1 | [^\n]-  %(chosen%)\n") ~= nil, second)

    local cost = of("profit-cost")
    T.check("sorted by Cost", cost:find("order=cost\n", 1, true) ~= nil
        and cost:find("\nprofit titles: [] | Cost [sorted] | Vendor pays | Profit\n", 1, true) ~= nil, cost)

    local search = of("profit-search")
    T.check("a word typed into the search", search:find("\nprofit titles: [wild] | Cost", 1, true) ~= nil
        and search:find('search: "wild" finds %d recipes, keyboard kept: yes\n') ~= nil, search)
    local fifty = of("profit-50")
    T.check("... and gone after it", fifty:find("\nprofit titles: [] | Cost", 1, true) ~= nil, fifty)
    T.check("50 crafts", fifty:find("\nchosen: Wild Leather Leggings | x50 | ", 1, true) ~= nil, fifty)
    T.check("the button offers to set them", fifty:find("| [Set to 50]\n", 1, true) ~= nil, fifty)

    local box = of("profit-price-box")
    T.check("the price box is reported", box:find("\nprice box: row %d+ %(.-%), column 3, text \"") ~= nil, box)
    T.check("no other scene has one", of("profit-50"):find("price box:", 1, true) == nil
        and of("order"):find("price box:", 1, true) == nil)

    local order = of("order")
    T.check("the switch", order:find("\nswitch: Leveling | Profit order (chosen)\n", 1, true) ~= nil, order)
    T.check("its sums, one line a box", order:find("\norder sum: Vendor pays | ", 1, true) ~= nil
        and order:find("\norder sum: Reagents | ", 1, true) ~= nil and order:find("\norder sum: Profit | ", 1, true) ~= nil, order)
    T.check("a recipe of the order", order:find("| Wild Leather Leggings | x1 | Each: cost ", 1, true) ~= nil, order)
    T.check("the table's titles, the scan under Price",
        order:find("| Material | Need | Have | To do | Price (no scan) | Max price (each)\n", 1, true) ~= nil, order)
    T.check("a reagent of the total: six cells",
        order:find("cols h=%d+ | item 4304 | 28 | %d+ | [%w ]+ | %[4s 99c%][^|\n]* | [^|\n]+\n") ~= nil, order)
    T.check("the item's own table", order:find("| Material | for 1 | for 1 | Price\n", 1, true) ~= nil
        and order:find("cols h=%d+ | item 4304 | 16 | 16 | 4s 99c\n") ~= nil, order)
    T.check("the total's head", order:find("group h=24 | Materials in total  for all 2 items\n", 1, true) ~= nil, order)
    T.check("a material under it", order:find("item 8171 |[^\n]*%(indent 1%)") ~= nil, order)
    T.check("the leveling list is not there", order:find("Gloves", 1, true) == nil)
    for _, name in ipairs({ "shopping", "shopping-more" }) do
        T.check("the leveling list in " .. name, of(name):find("\nswitch: Leveling (chosen) | Profit order\n", 1, true) ~= nil
            and of(name):find("order sum:", 1, true) == nil and of(name):find("picked h=", 1, true) == nil, of(name))
    end
end)

T.section("a recipe of the order that loses is reported", function()
    local env = profitEnv(false)
    addOrder(env)
    local leather = PPRICES[4304]
    PPRICES[4304] = Today(800)
    env.addon.Profit:Invalidate()
    env.walk:Start({})
    local ended = drive(env)
    PPRICES[4304] = leather
    T.check("the walk ends", ended)
    local order = scene(_G.LPShotsDB.run, "order") or ""
    T.check("the red line, after what one costs", order:find("| Wild Leather Leggings | x1 | Each: cost [^|]* | "
        .. "Loses [%w ]+ at today's prices%. item 4304 costs 8s, your max price is [%w ]+%.  %[Remove%]\n") ~= nil, order)
    T.check("the note under the profit", order:find("\norder sum: Profit | [^\n]* | 2 recipes lose %d") ~= nil, order)
end)

T.section("a Buy / Make switch is reported", function()
    PPRICES[8172] = Today(990)
    local env = profitEnv(false)
    addOrder(env)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    PPRICES[8172] = nil
    local order = scene(_G.LPShotsDB.run, "order") or ""
    T.check("after the name, the part in use in capitals",
        order:find("| item 8172 {Buy|MAKE} | 2 | 2 | 9s 90c %(make 9s 74c%)\n") ~= nil, order)
    T.check("nothing is dimmed", order:find("(dimmed)", 1, true) == nil, order)
    T.check("no switch where there is no choice", order:find("item 4304 {", 1, true) == nil, order)
end)

-- What was written besides the probe's own orders (which must be gone again; a Buy / Make
-- click in one of them sets its way, and crafts are counted in one).
local function others(writes)
    local out = {}
    for _, name in ipairs(writes) do if name ~= "Add" and name ~= "SetWay" and name ~= "CountCraft" then out[#out + 1] = name end end
    return table.concat(out, ",")
end

T.section("a full walk keeps the settings, the session and the order, and writes nothing", function() withSwitch(function()
    for _, atCap in ipairs({ false, true }) do
        local env = profitEnv(atCap)
        addOrder(env, atCap and "shopping" or "path")
        playerState(env)
        env.window:Render()
        local before, writes = kept(env), spy(env)
        env.walk:Start({})
        T.check("the walk ends", drive(env))
        local label = atCap and " (at the cap)" or " (below the cap)"
        T.eq("everything as before" .. label, kept(env), before)
        T.eq("nothing else was written" .. label, others(writes), "")
        T.check("the order scene" .. label, names(_G.LPShotsDB.run):find(",order", 1, true) ~= nil)
        T.check("the switch scenes" .. label, names(_G.LPShotsDB.run):find("profit-switch,profit-dear", 1, true) ~= nil)
    end
end) end)

T.section("a walk cut short in each new scene keeps them too", function() withSwitch(function()
    local scenes = {}
    for name in (SWITCH_SCENES .. ",order," .. ADDED_SCENES .. ORDER_SWITCH .. ",profit-bottom,order-two-bottom"):gmatch("[^,]+") do scenes[#scenes + 1] = name end
    for _, name in ipairs(scenes) do
        for _, event in ipairs({ "PLAYER_LOGOUT", "PLAYER_REGEN_DISABLED" }) do
            local env = profitEnv(false)
            addOrder(env)
            env.window:SelectTab("profit")
            playerState(env)
            env.window:Render()
            env.window.list.frame.scrollRange = 90
            local before, writes = kept(env), spy(env)
            env.walk:Start({})
            T.check("stopped in " .. name, driveTo(env, name))
            env.ui.event(event)
            local label = name .. ", " .. event
            T.check("the walk stopped: " .. label, not env.walk.running)
            T.eq("everything as before: " .. label, kept(env), before)
            T.eq("nothing else was written: " .. label, others(writes), "")
            T.check("no price box is left: " .. label, env.window.profitPanel.list:EditingCell() == nil)
        end
    end
end) end)

-- Recipes not learned: the vest is one, and so is the maker of the leggings' hide.
local function withGrey(fn)
    local function ToLearn(id, cost)
        PRECIPES[id].toLearn = { proof = "data", profKey = "tailoring", Facts = function()
            return { id = id, name = PRECIPES[id].name, ways = { { kind = "trainer", cost = cost } } }
        end }
    end
    ToLearn(10544, 1800)
    ToLearn(10482, 900)
    fn()
    PRECIPES[10544].toLearn, PRECIPES[10482].toLearn = nil, nil
end

T.section("hidden recipes: the walk hides one of its own, and puts back what was hidden", function()
    for _, his in ipairs({ false, true }) do
        local env = profitEnv(true)
        if his then
            env.addon.ProfitHidden:Set("tailoring", 10544, true)
            env.window:Render()
        end
        local before = kept(env)
        env.walk:Start({})
        T.check("the walk ends", drive(env))
        local run = _G.LPShotsDB.run
        local label = his and " (one of his)" or " (none of his)"
        local shown = scene(run, "profit-hidden") or ""
        T.check("the button, and how many" .. label, shown:find("\nhidden: shown, 1 of the rows, button \"", 1, true) ~= nil, shown)
        T.check("a faded row" .. label, shown:find(his and "Wild Leather Vest (hidden)" or "(hidden)", 1, true) ~= nil, shown)
        T.check("the way back in the panel" .. label, shown:find("\nhide button: Unhide", 1, true) ~= nil, shown)
        local first = scene(run, "profit") or ""
        T.check("away in the other scenes" .. label, his == (first:find("\nhidden: away, 0 of the rows", 1, true) ~= nil), first)
        T.eq("everything as before" .. label, kept(env), before)
    end
    for _, event in ipairs({ "PLAYER_LOGOUT", "PLAYER_REGEN_DISABLED" }) do
        local env = profitEnv(true)
        local before = kept(env)
        env.walk:Start({})
        T.check("stopped in it", driveTo(env, "profit-hidden"))
        env.ui.event(event)
        T.eq("everything as before: " .. event, kept(env), before)
    end
end)

-- The player's button is off: the walk has to press it, and to press it back.
local function greyEnv()
    local env = profitEnv(true)
    env.addon.db.profile.profit.unlearned = false
    env.window:Render()
    return env
end

local GREY_SCENES = "as-found," .. PROFIT_SCENES:gsub(",profit%-price%-box", "%0,profit-unlearned") .. ","
    .. ADDED_SCENES .. ",order-unlearned"

T.section("recipes not learned: a grey one on the Profit tab and in the walk's own order", function() withGrey(function()
    local env = greyEnv()
    local before, writes = kept(env), spy(env)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    T.eq("scenes shot, in order", names(run), GREY_SCENES)
    local shown = scene(run, "profit-unlearned") or ""
    T.check("the button, the grey rows and nothing left to judge",
        shown:find("\nunlearned: on, 1 grey rows, pending no\n", 1, true) ~= nil, shown)
    T.check("the labels beside the button", shown:find("\nhead labels: sell to ", 1, true) ~= nil, shown)
    T.check("a grey name in the list", shown:find("| Wild Leather Vest (grey) * |", 1, true) ~= nil, shown)
    T.check("it is chosen", shown:find("\nchosen: Wild Leather Vest (grey) | ", 1, true) ~= nil, shown)
    T.check("how to get it", shown:find("\nlearn: Taught by any Tailoring trainer, 18s.", 1, true) ~= nil, shown)
    T.check("a known one is not grey", shown:find("Wild Leather Leggings (grey)", 1, true) == nil, shown)
    local first = scene(run, "profit") or ""
    T.check("the button off in the other scenes", first:find("\nunlearned: off, ", 1, true) ~= nil,
        first)

    local order = scene(run, "order-unlearned") or ""
    T.check("the walk's own order", order:find("order filled by the probe, taken away after\n", 1, true) ~= nil, order)
    T.check("the grey recipe in it", order:find("| Wild Leather Vest (grey) | x50 | ", 1, true) ~= nil, order)
    T.check("what to learn first", order:find("| Learn first: Taught by any Tailoring trainer, 18s.", 1, true) ~= nil, order)
    T.check("and what that costs, under the sums", order:find("plus learning 27s", 1, true) ~= nil, order)

    T.eq("the button is off again", env.addon.db.profile.profit.unlearned, false)
    T.eq("everything as before", kept(env), before)
    T.eq("nothing else was written", others(writes), "")
end) end)

T.section("hidden recipes he has not learned, Unlearned off, Min profit above them", function() withGrey(function()
    local env = greyEnv()
    env.addon.ProfitHidden:Set("tailoring", 10544, true)
    env.addon.db.profile.profit.minLeave = 9000000
    env.window:Render()
    local before = kept(env)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local shown = scene(_G.LPShotsDB.run, "profit-hidden") or ""
    T.check("the hidden one is there, faded", shown:find("Wild Leather Vest (grey) (hidden)", 1, true) ~= nil, shown)
    T.check("and chosen", shown:find("\nhide button: Unhide", 1, true) ~= nil, shown)
    T.eq("everything as before", kept(env), before)
end) end)

T.section("cut short in a scene of the recipes not learned", function() withGrey(function()
    for _, name in ipairs({ "profit-unlearned", "order-unlearned" }) do
        for _, event in ipairs({ "PLAYER_LOGOUT", "PLAYER_REGEN_DISABLED" }) do
            local env = greyEnv()
            local before, writes = kept(env), spy(env)
            env.walk:Start({})
            T.check("stopped in " .. name, driveTo(env, name))
            env.ui.event(event)
            T.eq("everything as before: " .. name .. ", " .. event, kept(env), before)
            T.eq("nothing else was written: " .. name .. ", " .. event, others(writes), "")
        end
    end
end) end)

T.section("no recipe not learned: the two scenes say so", function()
    local env = greyEnv()
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local text = report(_G.LPShotsDB.run)
    for _, name in ipairs({ "profit-unlearned", "order-unlearned" }) do
        T.check("skipped: " .. name,
            text:find("\n" .. name .. ": skipped (no recipe not learned in the list)\n", 1, true) ~= nil, text)
    end
    T.eq("the button is off again", env.addon.db.profile.profit.unlearned, false)
end)

-- A tab whose new judgements stay pending for `rounds` frames, as in game while
-- the recipes not learned are judged (nil: for good).
local function slowly(env, rounds)
    local tab, last, left, coming = env.addon.Profit.TabState, nil, 0, false
    env.addon.Profit.TabState = function(...)
        local state = tab(...)
        if state.kind == "ok" and state ~= last then last, left = state, rounds or 1 end
        if left > 0 then state.pending, state.grey = true, "none" end
        return state
    end
    env.addon.ScheduleProfitSlices = function()
        if coming or not rounds then return end
        coming = true
        C_Timer.After(0, function()
            coming = false
            left = left - 1
            if left > 0 then
                env.addon:ScheduleProfitSlices()
            else
                last.pending, last.grey = false, "now"
                env.window:Refresh()
            end
        end)
    end
    env.addon.Profit:Invalidate()
    env.window:Render()
end

T.section("a Profit scene is set up and shot only once all is judged", function() withGrey(function()
    local env = profitEnv(true)
    env.addon.db.profile.profit.unlearned = true
    slowly(env, 5)
    T.check("fixture: pending", env.window.profitState.pending)
    local early, shoot = {}, _G.Screenshot
    _G.Screenshot = function()
        if env.window.tab == "profit" and env.window.profitState.pending then
            early[#early + 1] = env.walk.run.shots[#env.walk.run.shots].name
        end
        shoot()
    end
    -- (The search scene comes right after "Sell to" was put back: judged again.)
    local searched
    local find = env.addon.ProfitTab.OnFind
    env.addon.ProfitTab.OnFind = function(tab, window, text)
        searched = searched or tostring(window.profitState.pending)
        return find(tab, window, text)
    end
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    T.eq("no picture of a list half judged", table.concat(early, ","), "")
    T.eq("a scene is set up from a list judged whole", searched, "false")
    T.eq("every scene is there", names(run), GREY_SCENES)
    T.check("and the report says so", report(run):find("pending yes", 1, true) == nil, report(run))
    T.check("no waiting was given up", report(run):find("gave up waiting for the judgement", 1, true) == nil, report(run))
end) end)

T.section("a judgement that never ends does not hold the walk", function()
    local env = profitEnv(true)
    env.addon.db.profile.profit.unlearned = true
    slowly(env, nil)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local text = scene(_G.LPShotsDB.run, "profit") or ""
    T.check("shot all the same, and said", text:find("pending yes\n", 1, true) ~= nil, text)
    local whole, said = report(_G.LPShotsDB.run), {}
    for line in whole:gmatch("[^\n]*gave up waiting for the judgement[^\n]*") do said[#said + 1] = line end
    T.eq("where the waiting ended, once", table.concat(said, " / "),
        "as-found: gave up waiting for the judgement, later views do not wait for it")
    T.check("before that view", (whole:find("gave up waiting", 1, true) or math.huge)
        < (whole:find("%d+ as%-found ==") or 0), whole)
end)

-- Where the switches and the panel stand, as the client would say it (two screen pixels a
-- unit); moved: how many units right and down the click on a switch puts them, or nil.
-- settles: after a redraw everything stands elsewhere until the next frame.
local function placed(env, moved, panelMoved, settles)
    local window, clicked, settled = env.window, false, true
    local function put(frame, left, top)
        frame.left, frame.top = left, top
        frame.GetEffectiveScale = function() return 2 * 768 / 1440 end
    end
    local function all()
        local by = clicked and moved or { 0, 0 }
        local off = settled and 0 or 7
        for _, row in ipairs(window.profitPanel.list.rows) do
            if row.switch then put(row.switch, 100 + by[1] + off, 300 - by[2] - off) end
        end
        put(window.profitPanel, 10, 400 - (clicked and panelMoved or 0) - off)
    end
    local render, onWay = window.RenderList, env.addon.ProfitTab.OnWay   -- (every redraw ends in it)
    window.RenderList = function(...)
        clicked, settled = false, not settles
        local result = render(...)
        all()
        return result
    end
    local run = env.ui.runTimers
    env.ui.runTimers = function()
        settled = true
        all()
        return run()
    end
    env.addon.ProfitTab.OnWay = function(...)
        onWay(...)
        clicked = true
        all()
    end
end

T.section("the walk clicks a switch and measures what moves", function() withSwitch(function()
    local env = profitEnv(true)
    placed(env)
    local found = profitState(env)
    local writes = spy(env)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    T.eq("scenes shot, in order", names(run), "as-found," .. SWITCH_SCENES .. "," .. ADDED_SCENES .. ORDER_SWITCH)
    local switched = scene(run, "order-switch") or ""
    T.check("the total before and after a switch", switched:find("total before: item 4304 ", 1, true) and switched:find("total after: item 4304 ", 1, true)
        and not switched:find("WRONG", 1, true) and not switched:find("NOT switched", 1, true), switched)
    T.check("the switch stayed", switched:find("switch moved: no\n", 1, true) or switched:find("switch moved: not measured\n", 1, true), switched)
    local text = scene(run, "profit-switch") or ""
    T.check("which part was clicked", text:find("^switch: item 8172 Make %-> Buy\n") ~= nil, text)
    T.check("the switch stood still", text:find("\nswitch moved: no\n", 1, true) ~= nil, text)
    T.check("so did the panel", text:find("\npanel top moved: no\n", 1, true) ~= nil, text)
    T.check("the picture shows the other way", text:find("| item 8172 {BUY|Make} |", 1, true) ~= nil, text)
    T.check("the next scene has the way as found",
        (scene(run, "profit-dear") or ""):find("| item 8172 {Buy|MAKE} |", 1, true) ~= nil, scene(run, "profit-dear"))
    T.eq("everything is back", profitState(env), found)
    T.eq("nothing was written", others(writes), "")

    env = profitEnv(true)
    placed(env, { -3, 11 }, 4)
    env.walk:Start({})
    T.check("moved: the walk ends", drive(env))
    text = scene(_G.LPShotsDB.run, "profit-switch") or ""
    T.check("how far the switch moved", text:find("\nswitch moved: -6 px sideways, 22 px down\n", 1, true) ~= nil, text)
    T.check("how far the panel moved", text:find("\npanel top moved: 8 px\n", 1, true) ~= nil, text)
end) end)

T.section("the switch is measured once the view has settled", function() withSwitch(function()
    local env = profitEnv(true)
    placed(env, nil, nil, true)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local text = scene(_G.LPShotsDB.run, "profit-switch") or ""
    T.check("what settled before the click is not its doing",
        text:find("\nswitch moved: no\npanel top moved: no\n", 1, true) ~= nil, text)
end) end)

T.section("a switch that does nothing, and places that are not known", function() withSwitch(function()
    local env = profitEnv(true)   -- (the fake UI gives no places)
    env.addon.ProfitTab.OnWay = function() end
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local text = scene(_G.LPShotsDB.run, "profit-switch") or ""
    T.check("said", text:find("^switch: item 8172 Make %-> Buy %(NOT switched%)\n") ~= nil, text)
    T.check("not measured", text:find("\nswitch moved: not measured\npanel top moved: not measured\n", 1, true) ~= nil, text)
end) end)

T.section("nothing on top while items are loading", function()
    local env = profitEnv(true)
    env.addon.db.profile.profit.minLeave = 2000
    local judge = env.addon.Profit.Judgement
    env.addon.Profit.Judgement = function(...)
        local result, head, stock = judge(...)
        head.loading = 1
        return result, head, stock
    end
    env.window:Render()
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local text = scene(_G.LPShotsDB.run, "profit") or ""
    T.check("the list says loading", text:find("\nlist: loading, nothing yet\n", 1, true) ~= nil, text)
    T.check("and nothing of Min profit", text:find("nothing leaves", 1, true) == nil, text)
end)

T.section("cut short on the recipe the player has chosen: the switch as it was", function() withSwitch(function()
    local env = profitEnv(true)
    env.window.profitUi.sel = 10572
    env.window:Render()
    local before = kept(env)
    env.walk:Start({})
    T.check("stopped in the scene", driveTo(env, "profit-switch"))
    T.check("fixture: his recipe, its column widths held", env.window.profitUi.sel == 10572
        and env.window.profitPanel.held ~= nil)
    env.ui.event("PLAYER_REGEN_DISABLED")
    T.eq("everything as before", kept(env), before)
    T.eq("no widths held", env.window.profitPanel.held, nil)
end) end)

T.section("the switch scene leaves recipes of the order alone", function() withSwitch(function()
    local env = profitEnv(true)
    addOrder(env, "profit")
    env.window.profitUi.sel = env.addon.ProfitOrder:Get("tailoring").picks[1].id
    env.window:Render()
    local ids = {}
    for _, pick in ipairs(env.addon.ProfitOrder:Get("tailoring").picks) do ids[pick.name] = true end
    local before, writes = kept(env), spy(env)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local text = scene(_G.LPShotsDB.run, "profit-switch") or ""
    local chosen = text:match("\nchosen: ([^|]-) | ")
    T.check("another recipe was used", chosen ~= nil and not ids[chosen], text)
    T.eq("no way of the order was set", others(writes), "")
    T.eq("everything as before", kept(env), before)
end) end)

T.section("a switch beside a dear reagent", function() withSwitch(function()
    local env = profitEnv(true)
    env.window.profitUi.sel = 10572   -- (a switch, but nothing dear)
    env.window:Render()
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local text = scene(_G.LPShotsDB.run, "profit-dear") or ""
    T.check("the recipe that has both", text:find("\nchosen: Dear Tunic | ", 1, true) ~= nil, text)
    T.check("where its switch stands", text:find("switch below the name: no\n", 1, true) ~= nil, text)
    T.eq("the chosen recipe is back", env.window.profitUi.sel, 10572)

    env = profitEnv(true)
    local render = env.window.RenderTab
    env.window.RenderTab = function(...)
        local result = render(...)
        for _, row in ipairs(env.window.profitPanel.list.rows) do
            if row.switch and row.switch:IsShown() then row.switchBelow = true end
        end
        return result
    end
    env.walk:Start({})
    drive(env)
    text = scene(_G.LPShotsDB.run, "profit-dear") or ""
    T.check("under the name: said", text:find("switch below the name: yes\n", 1, true) ~= nil, text)
end) end)

T.section("nothing reaches Min profit: said, and how it looks when something does", function()
    local env = profitEnv(true)
    env.addon.db.profile.profit.minLeave = 2000
    env.window:Render()
    local before = kept(env)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    local text = scene(run, "profit") or ""
    T.check("nothing leaves it: said", text:find("\nlist: nothing leaves Min profit\n", 1, true) ~= nil, text)
    text = scene(run, "profit-reached") or ""
    T.check("no Min profit", text:find("typed: 0g 0s 0c, saved 0c: ok\n", 1, true) ~= nil, text)
    T.check("drawn by the tab", text:find("\nredrawn by the tab's timer: yes\n", 1, true) ~= nil, text)
    T.check("recipes on top", text:find("\nlist: 2 leave Min profit\n", 1, true) ~= nil, text)
    T.eq("everything as before", kept(env), before)
end)

T.section("nothing earns at all: the scene that needs it is skipped", function()
    local sells = {}
    for id, copper in pairs(PSELL) do sells[id] = copper PSELL[id] = 5000 end
    PSELL[9201] = 100
    local env = profitEnv(true)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    for id, copper in pairs(sells) do PSELL[id] = copper end
    local text = report(_G.LPShotsDB.run)
    T.check("skipped, and why",
        text:find("\nprofit-reached: skipped (nothing earns)\n", 1, true) ~= nil, text)
    T.eq("his own amount is back", env.addon.db.profile.profit.minLeave, 1000)
end)

T.section("the order of two does not depend on what stands on top", function()
    local vest, never = PSELL[8211], PSELL[9201]
    PSELL[8211], PSELL[9201] = 7500, 100   -- (at 10s the leggings alone, at no Min profit the vest too)
    for _, case in ipairs({
        { "one on top", 1000 },
        { "nothing drawn, nothing chosen", 50000 },
    }) do
        local env = profitEnv(true)
        env.addon.db.profile.profit.minLeave = case[2]
        env.window.profitUi.sel = nil
        env.window:Render()
        if case[2] == 50000 then T.eq("fixture: no recipe chosen", env.window.profitPanel.data, nil) end
        local before = kept(env)
        env.walk:Start({})
        T.check("the walk ends: " .. case[1], drive(env))
        local run = _G.LPShotsDB.run
        local reached = scene(run, "profit-reached") or ""
        T.check("fixture: two at no Min profit: " .. case[1], reached:find("\nlist: 2 leave Min profit\n", 1, true) ~= nil, reached)
        local two = scene(run, "order-two") or ""
        T.check("two recipes: " .. case[1], two:find("| x50 | Each: cost ", 1, true) ~= nil
            and two:find("| x20 | Each: cost ", 1, true) ~= nil, two)
        T.eq("everything as before: " .. case[1], kept(env), before)
        T.check("one recipe: " .. case[1], (scene(run, "order-50") or ""):find("| x50 | Each: cost ", 1, true) ~= nil,
            scene(run, "order-50"))
    end
    PSELL[8211] = 6500   -- (the leggings alone earn at all)
    local env = profitEnv(true)
    env.walk:Start({})
    drive(env)
    T.check("one that earns: no order of two, and why",
        report(_G.LPShotsDB.run):find("\norder-two: skipped (1 of 2 recipes can be added)\n", 1, true) ~= nil,
        report(_G.LPShotsDB.run))
    PSELL[8211], PSELL[9201] = vest, never
end)

T.section("Enter while the walk holds a price box open writes nothing", function()
    for _, priced in ipairs({ true, false }) do
        for _, typed in ipairs({ false, "1g" }) do
            for _, redraw in ipairs({ false, true }) do
                local leather = PPRICES[4304]
                if not priced then PPRICES[4304] = nil end
                local env = profitEnv(true)
                env.window.profitUi.sel = 10572   -- the leggings: leather first
                env.window:Render()
                local writes = spy(env)
                env.walk:Start({})
                local label = (priced and "a price" or "no price") .. (typed and ", other text typed" or "")
                    .. (redraw and ", a redraw in between" or "")
                T.check("in the scene: " .. label, driveTo(env, "profit-price-box"))
                local list = env.window.profitPanel.list
                T.check("the box is open: " .. label, list:EditingCell() ~= nil)
                local box = list.editBox
                T.eq("what it holds: " .. label, box:GetText() == "", not priced)
                if typed then
                    box:HighlightText()
                    for key in typed:gmatch(".") do box:type(key) end
                end
                if redraw then env.window:Refresh() end
                env.ui.fire(box, "OnEnterPressed")
                T.eq("nothing written: " .. label, table.concat(writes, ",") .. #env.yours, "0")
                T.check("Enter closed the box: " .. label, list:EditingCell() == nil)
                env.window:Refresh()
                T.check("and no redraw brings it back: " .. label, list:EditingCell() == nil)
                env.ui.event("SCREENSHOT_SUCCEEDED")
                T.check("the walk ends: " .. label, drive(env))
                T.eq("still nothing written: " .. label, others(writes) .. #env.yours, "0")
                PPRICES[4304] = leather
            end
        end
    end
end)

T.section("an empty order: no order scene and no line for it", function()
    for _, atCap in ipairs({ false, true }) do
        local env = profitEnv(atCap)
        env.walk:Start({})
        T.check("the walk ends", drive(env))
        local run = _G.LPShotsDB.run
        T.check("no order scene", shot(run, "order") == nil, names(run))
        T.check("no line for it", report(run):find("\norder: skipped", 1, true) == nil)
    end
end)

T.section("the walk types into the Min profit boxes itself and checks what comes of it", function()
    local env = profitEnv(true)
    local clock = 0
    _G.debugprofilestop = function() clock = clock + 7 return clock end
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    _G.debugprofilestop = nil
    local run = _G.LPShotsDB.run
    local ten = scene(run, "profit-min-10s") or ""
    T.check("the boxes show it", ten:find("min profit=0g 10s 0c |", 1, true) ~= nil, ten)
    T.check("what was typed is what is saved", ten:find("typed: 0g 10s 0c, saved 1000c: ok\n", 1, true) ~= nil, ten)
    T.check("the time of the keys", ten:find("\nkeys: 4, slowest %d+ ms\n") ~= nil, ten)
    T.check("the tab's own timer drew it", ten:find("\nredrawn by the tab's timer: yes\n", 1, true) ~= nil, ten)
    T.check("the box kept the keyboard", ten:find("\nkeyboard kept: yes\n", 1, true) ~= nil, ten)
    T.check("a craft at the max prices leaves it", ten:find("\nat max prices: leaves 10s[^\n]*, Min profit 10s: ok\n") ~= nil, ten)
    local mixed = scene(run, "profit-min-1g-2s-3c") or ""
    T.check("three coins", mixed:find("typed: 1g 2s 3c, saved 10203c: ok\n", 1, true) ~= nil, mixed)
    T.check("more than the recipe can leave is said", (scene(run, "profit-min-widest") or "")
        :find("\nno recipe shown\n", 1, true) ~= nil, scene(run, "profit-min-widest"))
    T.eq("his own amount is back", env.addon.db.profile.profit.minLeave, 1000)
    T.eq("in the boxes too", env.window.profitHead.minBox:GetCopper(), 1000)
    for _, key in ipairs({ "gold", "silver", "copper" }) do
        T.check("no box keeps the keyboard: " .. key, not env.window.profitHead.minBox[key]:HasFocus())
    end
end)

T.section("the walk leaves the redraw after typing to the tab", function()
    local env = profitEnv(true)
    local window, renders = env.window, 0
    local render, typedInto, run = window.RenderTab, env.addon.ProfitTab.OnMinLeave, env.ui.runTimers
    window.RenderTab = function(...) renders = renders + 1 return render(...) end
    env.addon.ProfitTab.OnMinLeave = function(...)
        renders = 0
        return typedInto(...)
    end
    -- Redraws since the last key, counted as the timers start to run.
    local seen = {}
    env.ui.runTimers = function()
        if env.walk.running and window.minTyped then seen[#seen + 1] = renders end
        return run()
    end
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    T.eq("no redraw of the walk's own", table.concat(seen, ","), "0,0,0,0")
    local mixed = scene(_G.LPShotsDB.run, "profit-min-1g-2s-3c") or ""
    local before, after = mixed:match("\nmax prices: ([^\n]-) %-> ([^\n]-)\n")
    T.check("max prices before and after", before ~= nil and before ~= after and after:sub(-6) ~= ": same", mixed)
end)

T.section("a redraw that does not come is reported", function()
    local env = profitEnv(true)
    local after = _G.C_Timer.After
    _G.C_Timer.After = function(delay, fn)
        if delay ~= 0.3 then after(delay, fn) end   -- the tab's own timer is lost
    end
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    for _, name in ipairs({ "profit-min-10s", "profit-min-1g-2s-3c", "profit-min-widest" }) do
        local text = scene(_G.LPShotsDB.run, name) or ""
        T.check("still waiting: " .. name,
            text:find("\nredrawn by the tab's timer: NO (still waiting)\n", 1, true) ~= nil, text)
        T.check("the same max prices: " .. name, text:find("\nmax prices: [^\n]+ %-> [^\n]+: same\n") ~= nil, text)
    end
    T.eq("his own amount is back", env.addon.db.profile.profit.minLeave, 1000)
end)

T.section("a wrong amount is reported as wrong", function()
    local env = profitEnv(true)
    local real = env.addon.ProfitTab.OnMinLeave
    env.addon.ProfitTab.OnMinLeave = function(self, window, copper) return real(self, window, copper + 1) end
    env.walk:Start({})
    drive(env)
    T.check("the report says so", (scene(_G.LPShotsDB.run, "profit-min-10s") or "")
        :find("saved 1001c: WRONG\n", 1, true) ~= nil, scene(_G.LPShotsDB.run, "profit-min-10s"))
end)

T.section("the walk fills an order of its own and takes it away again", function()
    for _, own in ipairs({ false, true }) do
        local env = profitEnv(true)
        local label = own and " (the player has an order)" or " (his order is empty)"
        if own then
            addOrder(env, "profit")
            env.window.profitUi.sel = 10572
            env.window:Render()
        end
        local before = kept(env)
        env.walk:Start({})
        T.check("the walk ends" .. label, drive(env))
        local run = _G.LPShotsDB.run
        local fifty, two = scene(run, "order-50") or "", scene(run, "order-two") or ""
        T.check("50 of the chosen recipe alone" .. label, fifty:find("| Wild Leather Leggings | x50 | Each: cost ", 1, true) ~= nil
            and fifty:find("Wild Leather Vest", 1, true) == nil, fifty)
        T.check("its sums" .. label, fifty:find("\norder sum: Vendor pays | 57g 92s 50c", 1, true) ~= nil, fifty)
        T.check("two recipes" .. label, two:find("| x50 | Each: cost ", 1, true) ~= nil
            and two:find("| x20 | Each: cost ", 1, true) ~= nil, two)
        local made = scene(run, "order-made") or ""
        T.check("some made, one finished" .. label, made:find("| x38 | 12 of 50 made | Each: cost ", 1, true) ~= nil
            and made:find("| All 1 made  [Remove]\n", 1, true) ~= nil, made)
        T.check("... whose order that is" .. label, made:find("order filled by the probe, taken away after\n", 1, true) ~= nil, made)
        T.check("the report says whose they are" .. label, fifty:find("order filled by the probe, taken away after\n", 1, true) ~= nil)
        T.eq("everything as before" .. label, kept(env), before)
    end
end)

T.section("no order is filled while a merchant is open", function()
    local env = profitEnv(true)
    env.addon.Client.IsMerchantOpen = function() return true end
    local writes = spy(env)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    T.eq("nothing added", table.concat(writes, ","), "")
    T.check("the report says why", report(_G.LPShotsDB.run):find("\norder-50: skipped (a merchant is open)\n", 1, true) ~= nil,
        report(_G.LPShotsDB.run))
end)

T.section("the profit report is part of the walk's report", function()
    local env = profitEnv(true)
    local shown, printed, asked = 0, 0, nil
    local addon = env.addon
    addon.ShowDiagnosticOutput = function() shown = shown + 1 end
    addon.Print = function() printed = printed + 1 end
    local show, say = addon.ShowDiagnosticOutput, addon.Print
    addon.Profit.RunDiagnostic = function(_, args)
        asked = (asked and (asked .. ",") or "")
            .. args .. "|" .. addon.db.profile.profit.minLeave .. "|" .. addon.db.profile.profit.mode
        addon:Print("ready")
        addon:ShowDiagnosticOutput("LazyProf profit\nline two")
    end
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    T.eq("asked with his own settings, then for disenchanting", asked, "|1000|vendor,disenchant|1000|vendor")
    T.check("its text", report(_G.LPShotsDB.run):find("\n== diag profit ==\nLazyProf profit\nline two\n", 1, true) ~= nil,
        report(_G.LPShotsDB.run))
    T.eq("no window opened, nothing said", shown .. "," .. printed, "0,0")
    T.check("both functions are back", addon.ShowDiagnosticOutput == show and addon.Print == say)

    addon.Profit.RunDiagnostic = function() error("boom") end
    env.walk:Start({})
    T.check("a failing report: the walk ends", drive(env))
    T.check("and says it", report(_G.LPShotsDB.run):find("== diag profit ==\nfailed: ", 1, true) ~= nil)
    T.check("both functions are back after it", addon.ShowDiagnosticOutput == show and addon.Print == say)
end)

T.section("the time a judgement takes, with the button off and on", function()
    local env = profitEnv(true)
    local profit, settings = env.addon.Profit, env.addon.db.profile.profit
    settings.unlearned = true
    local clock, left = 0, 0
    _G.debugprofilestop = function() return clock end
    local tab = profit.TabState
    profit.TabState = function(self, ...)
        local state = tab(self, ...)
        clock = clock + (settings.unlearned and 60 or 50)
        left = settings.unlearned and 2 or 0
        return state
    end
    profit.Continue = function()
        if left == 0 then return true, false end
        clock, left = clock + 9, left - 1
        return left == 0, left == 0
    end
    env.window:Render()
    local before = kept(env)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local text = report(_G.LPShotsDB.run)
    T.check("off", text:find("\n== judging times ==\nbutton off: at once 50 50 50 ms\n", 1, true) ~= nil, text)
    T.check("on, with the slices", text:find("\nbutton on: at once 60 60 60 ms; the others 18 18 18 ms in 2 slices, longest 9 ms\n", 1, true) ~= nil, text)
    T.check("then the same in Disenchant mode", text:find("longest 9 ms\nsell to disenchant, button off: at once "
        .. "50 50 50 ms\nsell to disenchant, button on: at once 60 60 60 ms; the others 18 18 18 ms in 2 slices, longest 9 ms\n",
        1, true) ~= nil, text)
    T.eq("the button as it was", settings.unlearned, true)
    T.eq("the player's way of selling is back", settings.mode, "vendor")
    T.eq("everything as before", kept(env), before)

    settings.mode = "disenchant"
    env.window:Render()
    env.walk:Start({})
    T.check("a player who disenchants: the walk ends", drive(env))
    local own = report(_G.LPShotsDB.run):match("\n== judging times ==\n(.-)\n\n") or ""
    T.check("measured once", own:find("button on:", 1, true) ~= nil and own:find("sell to", 1, true) == nil, own)
    settings.mode = "vendor"
    env.window:Render()

    profit.Continue = function() error("boom") end
    env.walk:Start({})
    T.check("an error: the walk ends", drive(env))
    T.check("and says it", report(_G.LPShotsDB.run):find("== judging times ==\n", 1, true) ~= nil
        and report(_G.LPShotsDB.run):find("\nfailed: ", 1, true) ~= nil)
    T.eq("the button as it was after it", settings.unlearned, true)
    _G.debugprofilestop = nil
end)

T.section("the reagents' scroll offset is put back", function()
    local env = profitEnv(true)
    local frame = env.window.profitPanel.list.frame
    frame:SetVerticalScroll(14)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    T.eq("as before", frame:GetVerticalScroll(), 14)
end)

T.section("a Profit list that scrolls is also shot at its end", function()
    local env = profitEnv(true)
    env.window.list.frame.scrollRange = 90
    env.window.list.frame:SetVerticalScroll(20)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    T.check("the Profit end is shot", names(_G.LPShotsDB.run):find("profit-bottom", 1, true) ~= nil)
    T.eq("the scroll offset is back", env.window.list.frame:GetVerticalScroll(), 20)
end)

T.section("a Profit state the player left is put back", function()
    local env = profitEnv(true)
    local ui = env.window.profitUi
    ui.sel, ui.n, ui.last = 10544, 7, 7
    ui.folds.unjudged = true
    ui.ways[10572] = { [8172] = "buy" }
    env.addon.db.profile.profit.sort = "cost"
    env.window:Render()
    local found = profitState(env)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    T.eq("everything is back", profitState(env), found)
    T.eq("the number is drawn again", env.window.profitPanel.stepper.box:GetText(), "7")
    T.eq("the same table is kept", env.window.profitUis.tailoring, env.window.profitUi)
end)

T.section("a price box open before the walk is closed and not reopened", function()
    local env = profitEnv(true)
    local desc
    for _, row in ipairs(env.window.profitPanel.list.rows) do
        local d = row.desc
        if d.itemId and d.colButtons and d.colButtons[3] then desc = d break end
    end
    T.check("fixture: a price is a button", desc ~= nil)
    env.addon.ProfitTab:OnPrice(env.window, desc.itemId, desc)
    T.check("fixture: the box is open", env.window.profitPanel.list:EditingCell() ~= nil)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    T.check("the box is closed", env.window.profitPanel.list:EditingCell() == nil)
    T.eq("the edit is forgotten", env.window.profitUi.editing, nil)
    T.eq("no price written", #env.yours, 0)
end)

T.section("a walk stopped right after a scene that changed Sell to puts it back", function()
    local env = profitEnv(true)
    env.window:SelectTab("path")
    env.addon.CharStore:Get().lastTab = "shopping"
    env.walk:Start({})
    T.check("fixture: stopped at the auction scene", driveTo(env, "profit-auction"))
    T.eq("fixture: the mode was changed", env.addon.db.profile.profit.mode, "auction")
    env.ui.event("PLAYER_REGEN_DISABLED")
    T.check("the walk stopped", not env.walk.running)
    T.eq("Sell to is back", env.addon.db.profile.profit.mode, "vendor")
    T.check("no judgement of the other mode is kept", env.addon.Profit:TabState("tailoring").head.mode == "vendor")
    T.eq("the choice of tab is back", env.window.chosenTab, "path")
    T.eq("the remembered tab is back", env.addon.CharStore:Get().lastTab, "shopping")
end)

T.section("a reload or a logout in the middle of a walk puts the settings back before they are saved", function()
    local env = profitEnv(true)
    env.walk:Start({})
    T.check("fixture: stopped at the auction scene", driveTo(env, "profit-auction"))
    T.eq("fixture: the mode was changed", env.addon.db.profile.profit.mode, "auction")
    env.ui.event("PLAYER_LOGOUT")
    T.check("the walk stopped", not env.walk.running)
    T.eq("Sell to is back", env.addon.db.profile.profit.mode, "vendor")
    T.check("the report says why", report(_G.LPShotsDB.run):find("stopped: logout", 1, true) ~= nil)
end)

T.section("when a redraw fails the settings are back all the same", function()
    local env = profitEnv(true)
    env.window:SelectTab("path")
    env.addon.CharStore:Get().lastTab = "shopping"
    env.walk:Start({})
    T.check("fixture: stopped at the auction scene", driveTo(env, "profit-auction"))
    env.addon.db.profile.profit.sort = "cost"     -- (both settings changed when it stops)
    env.addon.db.profile.profit.reversed = true
    env.window.Render = function() error("boom") end
    env.window.RenderTab = function() error("boom") end
    env.ui.event("PLAYER_REGEN_DISABLED")
    T.check("the walk stopped", not env.walk.running)
    T.eq("Sell to is back", env.addon.db.profile.profit.mode, "vendor")
    T.eq("the order is back", env.addon.db.profile.profit.sort, "profit")
    T.eq("the way it goes too", env.addon.db.profile.profit.reversed, nil)
    T.eq("the choice of tab is back", env.window.chosenTab, "path")
    T.eq("the remembered tab is back", env.addon.CharStore:Get().lastTab, "shopping")
    T.check("the report says a step failed", report(_G.LPShotsDB.run):find("restore failed", 1, true) ~= nil)
end)

T.section("planning another profession: each profession's Profit state is put back", function()
    local env = profitEnv(true, true)
    env.playerSkill = 143
    local a = { sel = 111, n = 4, last = 4, folds = { unjudged = true }, ways = { [111] = { [8172] = "buy" } } }
    local b = { sel = 222, n = 2, last = 3, folds = {}, ways = {} }
    env.window.profitUis = { tailoring = a, alchemy = b }
    env.window.profitUi, env.window.profitUiKey = a, "tailoring"
    local sa, sb = uiState(a), uiState(b)
    T.check("the walk starts", env.walk:Start({}))
    T.eq("planning is on the other profession", env.window.planning and env.window.planning.profKey, "alchemy")
    T.check("the walk ends", drive(env))
    T.check("the Profit scenes were shot", names(_G.LPShotsDB.run):find("profit-auction", 1, true) ~= nil, names(_G.LPShotsDB.run))
    T.eq("the first profession's state", uiState(env.window.profitUis.tailoring), sa)
    T.eq("the planned profession's state", uiState(env.window.profitUis.alchemy), sb)
end)

-- Walk.PLAN: at the cap there is nothing to level, so the views of a plan are made on the
-- plan of a profession named, and the window goes back to what it showed.
T.section("the views of a plan are made on the profession named, everything put back", function()
    local function state(env)
        local window = env.window
        return table.concat({ tostring(window.mode), tostring(window.profKey), tostring(window.tab), tostring(window.chosenTab),
            tostring(window.planning), tostring(window.kept), tostring(window.returnToPlanning), tostring(window.path),
            tostring(window.shoppingPath), tostring(window.frame:IsShown()), window.frame:GetWidth(), window.frame:GetHeight(),
            tostring(env.addon.CharStore:Get().professions.alchemy ~= nil) }, "|")
    end
    local LEVELING = "crafts,crafts-open-1,shopping,crafts-more"
    local function prepare(env)
        env.walk.RUN, env.walk.PLAN = { "as-found", "crafts", "crafts-open-1", "crafts-more", "shopping", "profit" }, "alchemy"
        for name in pairs(env.walk.EXTRAS) do env.walk.EXTRAS[name] = false end
        local plan = env.addon.Pathfinder.CalculateForProfession
        env.addon.Pathfinder.CalculateForProfession = function(self, key, opts)
            env.addon.CharStore:Profession(key).route = { { from = 1, to = 2, recipeId = 3 } }   -- (as the planner keeps it)
            return plan(self, key, opts)
        end
    end

    local env = profitEnv(true)
    prepare(env)
    local before = state(env)
    T.check("the walk starts", env.walk:Start({}))
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    T.eq("the views", names(run), "as-found," .. LEVELING .. ",profit")
    T.check("said in the report", report(run):find("\nview: planning alchemy, opened by the probe for the views of a plan: skill ", 1, true) ~= nil, report(run))
    T.check("Crafts are of the plan", (scene(run, "crafts") or ""):find("Alchemy", 1, true) ~= nil, scene(run, "crafts"))
    T.check("Profit is the player's own again", (scene(run, "profit") or ""):find("Tailoring", 1, true) ~= nil, scene(run, "profit"))
    T.eq("as found", state(env), before)
    T.check("nothing failed on the way back", report(run):find("restore failed", 1, true) == nil, report(run))

    -- Cut short while the plan is shown.
    for _, name in ipairs({ "crafts", "shopping" }) do
        for _, event in ipairs({ "PLAYER_LOGOUT", "PLAYER_REGEN_DISABLED" }) do
            env = profitEnv(true)
            prepare(env)
            before = state(env)
            env.walk:Start({})
            for _ = 1, 200 do
                local shots = env.walk.run.shots
                if shots[#shots] and shots[#shots].name == name then break end
                env.ui.runTimers()
                if env.pending then env.pending = false env.ui.event("SCREENSHOT_SUCCEEDED") end
            end
            env.ui.combat = event == "PLAYER_REGEN_DISABLED"
            env.ui.event(event)
            if env.ui.combat then   -- (combat hides the window; it comes back after it)
                T.check("hidden in combat", not env.window.frame:IsShown())
                env.ui.combat = false
                env.ui.event("PLAYER_REGEN_ENABLED")
            end
            T.check("stopped in " .. name, not env.walk.running)
            T.eq("as found after " .. event .. " in " .. name, state(env), before)
        end
    end

    -- A planning view of the player's own, and a saved plan of the profession named.
    env = profitEnv(true)
    env.open = false
    env.window:OnProfessionClosed()
    env.window:OpenPlanning("tailoring")
    prepare(env)
    env.addon.CharStore:Profession("alchemy").target = 77
    before = state(env)
    env.walk:Start({})
    T.check("from planning: it ends", drive(env))
    T.eq("from planning: as found", state(env), before)
    T.eq("the saved target", env.addon.CharStore:Profession("alchemy").target, 77)
    T.eq("no route of the probe's is kept", env.addon.CharStore:Profession("alchemy").route, nil)

    -- The profession named is the one shown, with something to level: nothing is opened.
    env = profitEnv(false)
    prepare(env)
    env.walk.PLAN = "tailoring"
    env.walk:Start({})
    T.check("on it already: it ends", drive(env))
    T.check("on it already: no other view opened", report(_G.LPShotsDB.run):find("opened by the probe", 1, true) == nil)
end)

T.section("a player who sells at auction gets the vendor scene, not a skipped one", function()
    local env = profitEnv(true)
    env.addon.db.profile.profit.mode = "auction"
    env.window:Render()
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local list = names(_G.LPShotsDB.run)
    T.check("profit-vendor shot", list:find("profit-vendor", 1, true) ~= nil, list)
    T.check("no profit-auction", list:find("profit-auction", 1, true) == nil, list)
    T.check("the report says vendor", (scene(_G.LPShotsDB.run, "profit-vendor") or ""):find("sell to=vendor", 1, true) ~= nil)
    T.eq("auction is back", env.addon.db.profile.profit.mode, "auction")
end)

-- What a walk runs -------------------------------------------------------------------

-- The scenes a report names, shot or skipped, in order and with commas.
local function named(run)
    local out = {}
    for _, line in ipairs(run.lines) do
        local name = line:match("^== %d+ (.-) ==$") or line:match("^([%w%-]+): skipped")
        if name then out[#out + 1] = name end
    end
    return table.concat(out, ",")
end

-- Profit and the judging times ready to be reported, for a look at the extras.
local function withExtras(env)
    env.addon.Profit.RunDiagnostic = function(_, args)
        env.addon:ShowDiagnosticOutput("the profit text" .. (args ~= "" and (" of " .. tostring(args)) or ""))
    end
    local now = 0
    _G.debugprofilestop = function() now = now + 1 return now end
end

T.section("a walk runs only the scenes asked for", function()
    local env = profitEnv(true)
    env.walk.RUN = { "as-found", "profit-hidden", "order", "order-made", "history*" }
    env.walk.EXTRAS = { times = false, profit = false, sales = true }
    withExtras(env)
    addOrder(env, "profit")
    local before, status = kept(env), {}
    env.walk:Start({ onStatus = function(text) status[#status + 1] = text end })
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    T.eq("the scenes shot", names(run), "as-found,profit-hidden,order,order-made")   -- (no history here)
    T.eq("no line names another scene but the history's", (named(run):gsub(",history[%w%-]*", "")),
        "as-found,profit-hidden,order,order-made")
    local head = run.lines[4] or ""
    T.check("the head says what runs", head:find("^runs: as%-found, profit%-hidden, order, order%-made, history%* %(%d+ of %d+ scenes%); extras: ") ~= nil,
        head)
    local runs, all = head:match("%((%d+) of (%d+) scenes%)")
    T.check("fewer than there are", tonumber(runs) and tonumber(runs) >= 4 and tonumber(runs) < 10 and tonumber(all) > 30, head)
    T.check("the progress counts what runs", status[1] == "as-found (1 of " .. tostring(runs) .. ")", status[1])
    local text = report(run)
    T.check("no profit report", text:find("== diag profit ==", 1, true) == nil)
    T.check("no judging times", text:find("judging times", 1, true) == nil and text:find("button off", 1, true) == nil)
    T.eq("everything as before", kept(env), before)
    _G.debugprofilestop = nil
end)

T.section("scenes by the start of their name, and by the name they are declared with", function()
    local env = setup()
    live(env)
    env.walk.RUN = { "crafts-open-*", "shopping" }
    for name in pairs(env.walk.EXTRAS) do env.walk.EXTRAS[name] = false end
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    T.eq("those that start like it, and the exact one alone", named(_G.LPShotsDB.run),
        "crafts-open-1,crafts-open-2,crafts-open-3,shopping")
    T.check("the head", report(_G.LPShotsDB.run):find("\nruns: crafts-open-*, shopping (4 of ", 1, true) ~= nil, report(_G.LPShotsDB.run))
    T.check("no extras", report(_G.LPShotsDB.run):find(" scenes); extras: none\n", 1, true) ~= nil)

    env = profitEnv(true)
    env.addon.db.profile.profit.mode = "auction"
    env.window:Render()
    env.walk.RUN = { "profit-auction" }
    env.walk:Start({})
    T.check("a renamed scene: the walk ends", drive(env))
    T.eq("shot under its other name", named(_G.LPShotsDB.run), "profit-vendor")

    env.walk.RUN = { "profit-vendor" }
    env.walk:Start({})
    T.check("no scene at all: the walk ends", drive(env))
    T.eq("the other name asks for nothing", named(_G.LPShotsDB.run), "")
end)

T.section("the extras one by one", function()
    for name, head in pairs({ profit = "== diag profit ==", times = "== judging times ==",
        disenchant = "== diag profit disenchant ==" }) do
        local env = profitEnv(true)
        withExtras(env)
        env.walk.RUN = { "as-found" }
        for other in pairs(env.walk.EXTRAS) do env.walk.EXTRAS[other] = other == name end
        env.walk:Start({})
        T.check("the walk ends", drive(env))
        local text = report(_G.LPShotsDB.run)
        T.check(name .. " is there", text:find(head, 1, true) ~= nil, text)
        T.check(name .. " is named in the head", text:find("; extras: " .. name .. "\n", 1, true) ~= nil)
        local _, blocks = text:gsub("\n== %a[%a ]* ==", "")
        T.eq(name .. " alone", blocks, 1)
        if name == "disenchant" then
            T.check("the command's text for disenchanting",
                text:find("\n== diag profit disenchant ==\nthe profit text of disenchant\n", 1, true) ~= nil, text)
        end
        _G.debugprofilestop = nil
    end
end)

-- The collecting itself: scripts/test_shots_plans.lua.
T.section("the plan data is gathered after the last view", function()
    local function start(ends, lacks)
        local env = setup({ panel = true })
        live(env)
        env.walk.RUN = { "as-found" }
        env.lacks = lacks
        env.walk.FEATURES = { { name = "Plans", extras = { "plans" } } }
        for name in pairs(env.walk.EXTRAS) do env.walk.EXTRAS[name] = name == "plans" end
        env.ns.Plans = {
            Collect = function(addon, run, alive, status, done)
                env.atStart = { addon == env.addon, run == env.walk.run, alive(), #run.shots }
                env.alive = alive
                status("plan data: cooking (1 of 9)")
                env.said = env.screenMessage
                run.plans = { "data" }
                if ends then _G.C_Timer.After(1, done) end
            end,
            Lacks = function() return env.lacks or {} end,
            SKILL_UP_SAYS = "fast",
            SkillUp = function(_, key)
                env.asked = key
                if env.slow == nil then return true, "90 ms" end
                if env.slow then return false, "200 ms" end
                return nil, "no figure"
            end,
            Lines = function(run) return { "1 profession", "cooking: " .. run.plans[1] } end,
        }
        env.ui.fire(env.ns.Panel.walkButton, "OnClick")
        return env
    end
    local env = start(true)
    T.check("the walk ends", drive(env))
    T.eq("with the addon, this walk, under way, after the picture", table.concat({ tostring(env.atStart[1]), tostring(env.atStart[2]),
        tostring(env.atStart[3]), env.atStart[4] }, " "), "true true true 1")
    T.check("the screen says to wait", tostring(env.said):find("wait for the sound", 1, true) ~= nil, env.said)
    local run = _G.LPShotsDB.run
    T.eq("the data is saved with the walk", run.plans[1], "data")
    T.check("its lines are in the report", report(run):find("\n== plan data ==\n1 profession\ncooking: data\n", 1, true) ~= nil, report(run))
    T.check("named in the head", report(run):find("; extras: plans\n", 1, true) ~= nil)

    T.check("enough", report(run):find("\nPlans: 2 OK, 0 WRONG, 0 NOT SEEN\n", 1, true) ~= nil, report(run))

    T.check("asked of a profession", env.asked ~= nil and env.asked == (env.walk.PLAN or env.window.profKey), env.asked)

    for slow, line in pairs({ [true] = "WRONG | plan data | fast | 200 ms", [false] = "NOT SEEN | plan data | fast | no figure" }) do
        env = start(true)
        env.slow = slow
        drive(env)
        T.check("a skill-up: " .. line, report(_G.LPShotsDB.run):find("\n  " .. line .. "\n", 1, true) ~= nil, report(_G.LPShotsDB.run))
    end

    env = start(true, { "no scan", "no stock" })
    drive(env)
    T.check("not enough: a wrong check with what is missing", report(_G.LPShotsDB.run):find(
        "\n  WRONG | plan data | the plan data is enough | no scan; no stock\n", 1, true) ~= nil, report(_G.LPShotsDB.run))
    T.check("the panel says so", tostring(env.ns.Panel.status:GetText()):find("1 check wrong", 1, true) ~= nil, env.ns.Panel.status:GetText())

    env = start(false)
    drive(env)
    T.check("it is waited for", env.walk.running and env.alive())
    env.ui.event("PLAYER_REGEN_DISABLED")
    T.check("combat stops it", not env.walk.running and not env.alive())
    T.check("the report says so", report(_G.LPShotsDB.run):find("\nstopped: combat\n", 1, true) ~= nil)
    T.check("its checks were not seen", report(_G.LPShotsDB.run):find("\nPlans: 0 OK, 0 WRONG, 2 NOT SEEN\n", 1, true) ~= nil, report(_G.LPShotsDB.run))
end)

-- The checks of Checks.lua on plans made up for them.
T.section("the whole way was searched, and nothing that covers as much is cheaper", function()
    local checks = {}
    for _, feature in ipairs(setup().walk.FEATURES) do
        for _, check in ipairs(feature.checks or {}) do checks[check.says] = check.test end
    end
    local function of(says, route)
        local ok, why = checks[says]({ window = { path = route and { route = route } } })
        return tostring(ok) .. (why and (": " .. why) or "")
    end
    local function route(kept, margin, ...)
        local out = { kept = kept, keepMargin = margin, candidates = {} }
        for i, c in ipairs({ ... }) do out.candidates[i] = { key = c[1], net = c[2], eligible = c[3] ~= false } end
        return out
    end
    local searched, cheapest = "the whole way was searched", "the plan is not dearer than any other route that covers as much"
    if not (checks[searched] and checks[cheapest]) then return end   -- (looked at and taken out)
    T.eq("no plan", of(searched, nil), "nil: no plan in the window")
    T.eq("searched", of(searched, route("market", nil, { "market", 5 }, { "search", 6 })), "true")
    T.eq("carried on with the stock", of(searched, route("market", nil, { "market", 5 }, { "searchstock", 6 })), "true")
    T.eq("not searched", of(searched, route("market", nil, { "market", 5 }, { "sale", 6 })), "false: only market, sale")
    T.eq("no plan, no costs", of(cheapest, nil), "nil: no plan in the window")
    T.eq("the cheapest", of(cheapest, route("search", nil, { "market", 5 }, { "search", 4 })), "true")
    T.eq("a tie", of(cheapest, route("market", nil, { "market", 5 }, { "search", 5 })), "true")
    T.eq("a dearer one", of(cheapest, route("market", nil, { "market", 5 }, { "search", 4 })), "false: market costs 5 copper, search 4")
    T.eq("a cheaper one that covers less", of(cheapest, route("market", nil, { "market", 5 }, { "search", 1, false })), "true")
    T.eq("the plan in hand, within its margin", of(cheapest, route("previous", 10, { "market", 50 }, { "search", 30 }, { "previous", 40 })), "true")
    T.eq("and beyond it", of(cheapest, route("previous", 10, { "market", 50 }, { "search", 29 }, { "previous", 40 })),
        "false: previous costs 40 copper, search 29")
    T.eq("the margin is the plan in hand's alone", of(cheapest, route("market", 10, { "market", 50 }, { "search", 45 }, { "previous", 60 })),
        "false: market costs 50 copper, search 45")
end)

-- The history ------------------------------------------------------------------------

-- A history whose costs are `state`, and a tooltip whose lines can be read: an item's name,
-- then, as LazyProf adds it in game, a block for an item with crafted units left.
local function withHistory(env, state)
    local addon, tip = env.addon, env.ui.tooltip
    assert(loadfile("Modules/History/Costs.lua"))("LazyProf", addon)
    addon.History = { Costs = function() return state end }
    addon.Client.GetItemInfo = function(_, id) return "Item " .. id end
    env.links = {}
    function tip:SetHyperlink(link)
        env.links[#env.links + 1] = link
        self.lines = {}
        local id = tonumber(link:match("^item:(%d+)$"))
        self:AddLine("Item " .. id)
        if env.loaded == false then return end
        local facts = addon.HistoryCosts.Of(state, id)
        if facts then
            self:AddLine(" ")
            self:AddLine("LazyProf")
            self:AddDoubleLine("Crafted for", facts.low and (facts.low .. "c") or "not known")
        end
    end
    function tip:NumLines()
        for i, line in ipairs(self.lines) do
            _G["GameTooltipTextLeft" .. i] = { GetText = function() return line.text end }
            _G["GameTooltipTextRight" .. i] = { GetText = function() return line.right end,
                IsShown = function() return line.right ~= nil end }
        end
        return #self.lines
    end
end

T.section("the tooltip of an item with crafted units left", function()
    local env = setup()
    env.walk.RUN = { "as-found", "history-tooltip" }
    withHistory(env, { [77] = { lots = { { n = 2, each = 1200.4, at = 500 }, { n = 1, each = 1500, about = true, at = 900 } } } })
    live(env)
    _G.date = function(format, at) return at and "at " .. at or "113026_181500" end
    local tab = env.window.tab
    env.walk:Start({})
    T.check("the walk ends", drive(env, function(n)
        if n == 2 then
            env.tipShown, env.tipOwner, env.tipAnchor = env.ui.tooltip.shown, env.ui.tooltip.owner, env.ui.tooltip.anchor
            env.tipPoint = env.ui.tooltip.points[1]
        end
        return "ok"
    end))
    local run = _G.LPShotsDB.run
    T.eq("the scene is shot", names(run), "as-found,history-tooltip")
    local text = scene(run, "history-tooltip") or ""
    T.check("the item", text:find("item: 77 Item 77\n", 1, true) == 1, text)
    T.check("its costs", text:find("\ncosts: 3 crafted left, low 1200, high 1500, about yes, lacks no, last at 900\nblock: yes\n", 1, true) ~= nil, text)
    T.check("the lines of the tooltip", text:find("\ntooltip:\n    Item 77\n     \n    LazyProf\n    Crafted for  ||  1200.4c\n", 1, true) ~= nil, text)
    local _, times = text:gsub("Crafted for", "")
    T.eq("each line once", times, 1)
    T.check("it is shown for the screenshot", env.tipShown == true)
    T.check("beside the window, not over it", env.tipOwner == env.window.frame and env.tipAnchor == "ANCHOR_NONE"
        and env.tipPoint and env.tipPoint[1] == "TOPLEFT" and env.tipPoint[2] == env.window.frame and env.tipPoint[3] == "TOPRIGHT")
    T.eq("asked for again once its data can be there", table.concat(env.links, ","), "item:77,item:77")
    T.check("hidden after the walk", not env.ui.tooltip.shown)
    T.eq("the tab as it was", env.window.tab, tab)
end)

T.section("which item's tooltip it is, and what is not known of it", function()
    local function walked(state, loaded)
        local env = setup()
        env.walk.RUN = { "history-tooltip" }
        withHistory(env, state)
        env.loaded = loaded
        live(env)
        env.walk:Start({})
        T.check("the walk ends", drive(env))
        return report(_G.LPShotsDB.run)
    end
    local function lot(at, lacks) return { n = 1, each = not lacks and 10 or nil, lacks = lacks, at = at } end
    local text = walked({ [5] = { lots = { lot() } }, [9] = { lots = { lot(20) } }, [8] = { lots = { lot(20) } }, [7] = { lots = { lot(10) } } })
    T.check("the newest, the lower id of two", text:find("\nitem: 8 ", 1, true) ~= nil, text)
    text = walked({ [6] = { lots = { lot(nil, 4234) } }, [5] = { lots = { lot(nil, 4234) } }, [3] = { bought = { n = 1, copper = 5 } } })
    T.check("without a time: the lower id; an item only bought is none", text:find("\nitem: 5 ", 1, true) ~= nil, text)
    T.check("what is not known is said", text:find("low not known, high not known, about no, lacks 4234, last not known\n", 1, true) ~= nil, text)
    text = walked({ [6] = { lots = { lot(nil, true) } } })
    T.check("a material not known", text:find("lacks yes, ", 1, true) ~= nil, text)
    text = walked({ [6] = { lots = { lot(1) } } }, false)
    T.check("no block in the tooltip: said", text:find("\nblock: no\n", 1, true) ~= nil, text)
    text = walked({ [3] = { bought = { n = 1, copper = 5 } } })
    T.check("nothing crafted: skipped, and why",
        text:find("\nhistory-tooltip: skipped (no crafted item with a recorded cost is left)\n", 1, true) ~= nil, text)

    local env = setup()
    env.walk.RUN = { "history-tooltip" }
    live(env)
    env.addon.History, env.addon.HistoryCosts = nil, nil
    env.walk:Start({})
    drive(env)
    text = report(_G.LPShotsDB.run)
    T.check("a build without the history", text:find("\nhistory-tooltip: skipped (no history in this build)\n", 1, true) ~= nil, text)
end)

-- The sales report in the addon: what the command does.
local function withSales(env, fn)
    env.addon.RunSalesDiagnostic = fn or function(self)
        self:Print("diag sales: output ready")
        self:ShowDiagnosticOutput("diag sales\nItem 77: crafted 3")
    end
    env.addon.ShowDiagnosticOutput = function() env.popup = true end
end

T.section("the sales report is part of the walk's report", function()
    local env = setup({ asShipped = true })
    for name in pairs(env.walk.EXTRAS) do env.walk.EXTRAS[name] = name == "sales" end
    withSales(env)
    live(env)
    local show, say = env.addon.ShowDiagnosticOutput, env.addon.Print
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local text = report(_G.LPShotsDB.run)
    T.check("its text", text:find("\n== diag sales ==\ndiag sales\nItem 77: crafted 3\n", 1, true) ~= nil, text)
    T.check("named in the head", text:find("; extras: [%a, ]*sales\n") ~= nil, text)
    T.check("no window opened, nothing said", not env.popup and env.printed == nil)
    T.check("both functions are back", env.addon.ShowDiagnosticOutput == show and env.addon.Print == say)

    env = setup({ asShipped = true })
    live(env)
    env.walk:Start({})
    drive(env)
    T.check("a build without it: no such part", report(_G.LPShotsDB.run):find("diag sales", 1, true) == nil)
end)

T.section("a logout keeps the character's sales report, without a walk", function()
    local function login(env, name, at)
        _G.UnitName = function() return name end
        _G.date = function() return at end
        env.ui.event("PLAYER_LOGIN")
    end
    local env = setup()
    withSales(env)
    env.ui.event("PLAYER_LOGOUT")
    T.check("nothing before the login", _G.LPShotsDB == nil or _G.LPShotsDB.sales == nil)
    login(env, "Seller", "2026-12-25 20:00:00")
    -- (LazyProf's own recorder listens since before: it has written by then.)
    env.ui.event("PLAYER_LOGOUT")
    local kept = _G.LPShotsDB.sales.Seller
    T.eq("when", kept.at, "2026-12-25 20:00:00")
    T.eq("what", table.concat(kept.lines, "/"), "diag sales/Item 77: crafted 3")
    T.check("no window opened, nothing said", not env.popup and env.printed == nil)

    -- Six characters at most: the oldest goes.
    local sales = {}
    for i = 1, 6 do sales["Char" .. i] = { at = "2026-12-0" .. i .. " 10:00:00", lines = {} } end
    sales.Char4.at = "2026-11-01 10:00:00"
    local run = { lines = { "a walk" }, shots = {} }
    env = setup({ saved = { sales = sales, run = run } })
    withSales(env)
    login(env, "Seller", "2026-12-25 21:00:00")
    env.ui.event("PLAYER_LOGOUT")
    local count = 0
    for _ in pairs(_G.LPShotsDB.sales) do count = count + 1 end
    T.eq("six", count, 6)
    T.check("the oldest is gone, the new one there", _G.LPShotsDB.sales.Char4 == nil and _G.LPShotsDB.sales.Seller ~= nil)
    T.check("the last walk is kept", _G.LPShotsDB.run == run)

    env = setup()
    withSales(env, function() error("boom") end)
    login(env, "Seller", "2026-12-25 22:00:00")
    env.ui.event("PLAYER_LOGOUT")
    T.check("a failing report: its error is kept",
        tostring(_G.LPShotsDB.sales.Seller.lines[1]):find("^failed: .*boom") ~= nil, _G.LPShotsDB.sales.Seller.lines[1])

    for label, change in pairs({
        ["no LazyProf"] = function() _G.LazyProf = nil end,
        ["LazyProf did not start"] = function(e) e.addon.dependencyCheckFailed = true end,
        ["an older LazyProf"] = function(e) e.addon.RunSalesDiagnostic = nil end,
        ["no name"] = function() _G.UnitName = function() return nil end end,
    }) do
        env = setup()
        withSales(env)
        login(env, "Seller", "2026-12-25 23:00:00")
        change(env)
        T.check(label .. ": no error", pcall(env.ui.event, "PLAYER_LOGOUT"))
        T.check(label .. ": nothing kept", _G.LPShotsDB == nil or _G.LPShotsDB.sales == nil)
    end

    -- In the middle of a walk: stopped and put back first.
    env = setup()
    withSales(env)
    login(env, "Seller", "2026-12-25 23:30:00")
    live(env)
    env.walk:Start({})
    env.ui.event("PLAYER_LOGOUT")
    T.check("the walk is stopped", report(_G.LPShotsDB.run):find("stopped: logout", 1, true) ~= nil)
    T.check("and the sales are kept", _G.LPShotsDB.sales.Seller ~= nil)
    _G.UnitName = nil
end)

T.section("the panel waits for a pick in the minimap button's list", function()
    local env, panel = withPanel()
    local list = CreateFrame("Frame")
    list:Hide()
    env.addon.ProfessionBrowser = { frame = list, Show = function(self) self.frame:Show() end, Hide = function(self) self.frame:Hide() end }
    env.playerSkill, env.open = 143, false
    env.addon.ProfessionBrowser:Show()
    env.ui.runTimers()
    T.check("the list alone: no panel", not panel.frame:IsShown())
    -- (What a click on a profession does.)
    env.addon.ProfessionBrowser:Hide()
    env.window:OpenPlanning("tailoring")
    T.check("a profession picked: the panel is there", panel.frame:IsShown())
    T.check("at step 1", panel.next == panel.walkButton)
    env.window:ClosePlanning()
    T.check("the view closed: it goes", not panel.frame:IsShown())
end)

T.section("green recipes in the report", function()
    local function walked(green, inPlan)
        local env = setup()
        if inPlan then env.addon.GuideViews.GreenInPlan = function() return true end end
        local answered = false
        env.addon.Pathfinder.SetGreen = function() answered = true end
        env.addon.Pathfinder.greenOffers = { tailoring = not green and { offer = { kind = "cheaper", points = 0, crafts = 170, copper = 230000 } } or nil }
        env.addon.CharStore:Profession("tailoring").green = green
        live(env)
        env.walk:Start()
        drive(env)
        local run = env.walk.run
        return scene(run, "crafts") or "", answered
    end
    local text, answered = walked()
    T.check("the offer", text:find("Green recipes would save about 23g after selling what you make: about 170 more crafts.", 1, true) ~= nil, text)
    T.check("its buttons", text:find("[Use green recipes] [No thanks]", 1, true) ~= nil, text)
    T.check("offered", text:find("\ngreens: offered\n", 1, true) ~= nil, text)
    T.eq("never answered", answered, false)
    text, answered = walked("yes")
    T.check("allowed, none needed", text:find("\ngreens: allowed, none needed\n", 1, true) ~= nil
        and text:find("Green recipes are allowed; this plan needs none.", 1, true) ~= nil, text)
    T.eq("never taken back", answered, false)
    text = walked("yes", true)
    T.check("in the plan", text:find("\ngreens: in the plan\n", 1, true) ~= nil and text:find("Green recipes are in this plan.", 1, true) ~= nil, text)
    T.check("nothing to say, no line", walked("no"):find("greens:", 1, true) == nil)
end)

-- The History tab's scenes ------------------------------------------------------------

local HOUSE, BELT, CAP, LEATHER = "eu-pvp Horde", 1, 2, 4304
local HISTORY_NAMES = { [BELT] = "Belt", [CAP] = "Cap", [LEATHER] = "Thick Leather" }
local HISTORY_SCENES = "history,history-item,history-crafts,history-materials"

-- The Belt earned more than the Cap.
local function records()
    local serial = 0
    local function rec(kind, item, time, fields)
        local record = { kind = kind, item = item, time = time, house = HOUSE, char = "Player-1-WINDOW01" }
        for key, value in pairs(fields) do record[key] = value end
        return record
    end
    local function craft(item, time, units, each)
        serial = serial + 1
        return rec("craft", item, time, { id = serial, units = units, crafts = units, name = HISTORY_NAMES[item],
            spent = { copper = units * each, about = false, parts = { { item = LEATHER, n = 10 * units, copper = units * each } } } })
    end
    local function list(item, time, id, price)
        return rec("list", item, time, { units = 1, price = price, duration = 3, deposit = 720, auction = id,
            auctions = { id }, several = false, posted = 1 })
    end
    local function sold(item, time, price, cost)
        local cut = math.floor(price * 0.05)
        return rec("sold", item, time, { units = 1, price = price, cut = cut, deposit = 720, received = price - cut + 720,
            cost = cost, costAbout = false, daysLeft = 30 })
    end
    local t = 1000000
    return { craft(BELT, t, 2, 5000), list(BELT, t + 3600, 11, 20000), sold(BELT, t + 18000, 20000, 5000),
        craft(CAP, t, 1, 4000), list(CAP, t + 3600, 12, 9000), sold(CAP, t + 21600, 9000, 4000) }
end

local function withRecords(env, rows)
    _G.LazyProfHistory = { version = 1, records = rows or records(), costs = {}, paid = {} }
    env.addon.History:Open()
    env.now = 1000000 + 30 * 86400
    _G.date = function(format, at) return format == "*t" and os.date("*t", at) or "113026_181500" end
    env.addon.Client.GetItemInfo = function(_, id)
        local name = HISTORY_NAMES[id]
        if name then return name, "link" .. id, nil, nil, nil, nil, nil, nil, nil, "icon" .. id end
    end
end

local function historyState(env)
    local window, ui = env.window, env.window.historyUi
    local frame = window.list and window.list.frame
    return dump({ ui = ui and { sel = ui.sel, view = ui.view, search = ui.search } or false,
        settings = env.addon.db.profile.history, tab = window.tab, chosen = window.chosenTab,
        lastTab = env.addon.CharStore:Get().lastTab, scroll = frame and frame:GetVerticalScroll() })
end

-- A walk of the history's scenes over a window with `rows` as its records.
local function historyEnv(rows)
    local env = setup()
    env.walk.RUN = { "history", "history-*" }
    for name in pairs(env.walk.EXTRAS) do env.walk.EXTRAS[name] = false end
    withRecords(env, rows)
    live(env)
    return env
end

-- What was pressed: the tab's handlers by name.
local function pressed(env)
    local calls = {}
    for _, name in ipairs({ "OnRow", "OnView", "OnSort", "OnFind" }) do
        local handler = env.addon.HistoryTab[name]
        env.addon.HistoryTab[name] = function(self, window, value)
            calls[#calls + 1] = name .. ":" .. tostring(value)
            return handler(self, window, value)
        end
    end
    return calls
end

local function has_line(text, line) return text:find("\n" .. line .. "\n", 1, true) ~= nil end

T.section("the History tab: four scenes, what they say, and everything put back", function()
    local env = historyEnv()
    env.addon.db.profile.history.sort, env.addon.db.profile.history.reversed = "item", true
    env.window.historyUi = { sel = CAP, view = "crafts", search = "ca" }
    env.addon.CharStore:Get().lastTab = "shopping"
    local before, calls = historyState(env), pressed(env)
    -- (The fake UI gives no place to a frame: the panel gets one, to be seen in the crop.)
    env.addon.HistoryTab:Build(env.window)
    local head, panel = env.window.historyHead, env.window.historyPanel
    for _, block in ipairs({ head.sales, head.items, panel, panel.tableBox }) do
        block.GetRect = function() return 10, 20, 100, 50 end
        block.GetEffectiveScale = function() return 1 end
    end
    local stamp = env.addon.History:Stamp()
    for walk = 1, 2 do
        T.check("walk " .. walk .. " starts", env.walk:Start({}))
        T.check("walk " .. walk .. " ends", drive(env, function(n)
            -- (A setting that moved meanwhile: the walk's own is what it found.)
            if n == 2 then env.addon.db.profile.history.sort, env.addon.db.profile.history.reversed = "price", false end
            return "ok"
        end))
        T.eq("walk " .. walk .. ": everything as found", historyState(env), before)
    end
    local run = _G.LPShotsDB.run
    T.eq("the scenes shot", names(run), HISTORY_SCENES)
    local first = "\n" .. (scene(run, "history") or "")
    T.check("its items and sort", has_line(first, "history: 2 items, sort item reversed"), first)
    T.check("the house", has_line(first, "history house: eu-pvp Horde, all your characters"), first)
    T.check("the titles, the search cleared",
        has_line(first, "history titles: []Item [sorted] | Sold | Usual price (each) | Came back | Earned"), first)
    T.check("the boxes", first:find("\nhistory sum: Sold for | ", 1, true) ~= nil
        and first:find("\nhistory sum: Spent | ", 1, true) ~= nil and first:find("\nhistory sum: Earned | ", 1, true) ~= nil, first)
    T.check("how many records", first:find("\nhistory foot: 6 of 10,000 records", 1, true) ~= nil, first)
    T.check("the list, by name the other way", first:find("entry h=22 | Cap | ", 1, true) ~= nil
        and first:find("| Cap |", 1, true) < first:find("| Belt |", 1, true), first)
    T.check("the first item's panel", has_line(first, "item panel: Cap"), first)
    T.check("its counts", first:find("\nitem counts: 1 Crafted | 1 Listed (as far as recorded) | 1 Sold (since ", 1, true) ~= nil
        and first:find(") | 0 Came back", 1, true) ~= nil, first)
    T.check("the same as a row", first:find("cells h=%d+ | 1 Crafted | 1 Listed %(as far as recorded%) | 1 Sold ") ~= nil, first)
    T.check("no marks, no line of them", first:find("\nitem marks:", 1, true) == nil, first)
    T.check("its figures", first:find("| Crafted for | ", 1, true) ~= nil, first)
    T.check("its table", has_line(first, "item view: listings")
        and has_line(first, "item titles: When | Units | Price each | What came of it"), first)
    T.check("its frame is cropped with the window", first:find("\nframe: history panel px=", 1, true) ~= nil, first)
    for name in HISTORY_SCENES:gmatch("[^,]+") do
        local text = "\n" .. (scene(run, name) or "")
        for _, frame in ipairs({ "history sales", "history items", "history panel", "history table" }) do
            T.check(name .. ": the frame " .. frame, text:find("\nframe: " .. frame .. " px=", 1, true) ~= nil, text)
        end
    end
    local second = "\n" .. (scene(run, "history-item") or "")
    T.check("the second row clicked", has_line(second, "item panel: Belt"), second)
    T.check("and chosen in the list", second:find("| Belt |[^\n]*%(chosen%)") ~= nil, second)
    local crafts = "\n" .. (scene(run, "history-crafts") or "")
    T.check("the crafts", has_line(crafts, "item view: crafts") and has_line(crafts, "item panel: Cap"), crafts)
    local materials = "\n" .. (scene(run, "history-materials") or "")
    T.check("the materials", has_line(materials, "item view: materials")
        and materials:find("Thick Leather", 1, true) ~= nil, materials)
    T.eq("pressed: a row and two views, a walk",
        table.concat(calls, " "), "OnRow:1 OnView:crafts OnView:materials OnRow:1 OnView:crafts OnView:materials")
    T.eq("nothing was recorded", env.addon.History:Stamp(), stamp)
end)

T.section("the marks of an item and the reason of a count", function()
    local rows = records()
    local late, cheap = {}, {}
    for key, value in pairs(rows[3]) do late[key] = value end
    late.time, late.units = rows[3].time + 3600, nil
    for key, value in pairs(rows[2]) do cheap[key] = value end
    cheap.time, cheap.price, cheap.auction, cheap.auctions = late.time + 60, 5100, 21, { 21 }
    cheap.cost = { low = 5000, high = 5000, about = false }
    rows[#rows + 1], rows[#rows + 2] = late, cheap
    local env = historyEnv(rows)
    env.window.historyUi = { sel = BELT, view = "listings", search = "" }
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local text = "\n" .. report(_G.LPShotsDB.run) .. "\n"
    T.check("the marks", has_line(text, "item marks: 1 listed under cost"), text)
    T.check("why", has_line(text, "why Sold: 1 mail did not say how many were sold."), text)
end)

T.section("a cut text in a count's cell is marked", function()
    local env = historyEnv()
    env.window:SelectTab("history")
    local cells
    for _, row in ipairs(env.window.historyPanel.facts.rows) do
        if row.desc.kind == "cells" then cells = row.cells end
    end
    for _, text in ipairs({ cells[1].word, cells[3].note }) do
        function text:IsTruncated() return true end
    end
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local first = scene(_G.LPShotsDB.run, "history") or ""
    local line = first:match("\n  %[%d+%] cells [^\n]*") or ""
    T.check("the word", line:find('TRUNC:"Crafted"', 1, true) ~= nil, line)
    T.check("the note", line:find('TRUNC:"since ', 1, true) ~= nil, line)
end)

T.section("a History tab never drawn is left so, and one that was shown keeps its scroll", function()
    local env = historyEnv()
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    T.check("no state of the session is left", env.window.historyUi == nil)
    T.eq("the tab as it was", env.window.tab, "path")

    env = historyEnv()
    env.window:SelectTab("history")
    env.addon.HistoryTab:OnRow(env.window, CAP)
    env.addon.HistoryTab:OnView(env.window, "materials")
    env.window.list.frame:SetVerticalScroll(3)
    env.window.historyPanel.list.frame:SetVerticalScroll(2)
    env.window.historyPanel.facts.frame:SetVerticalScroll(1)
    local before = historyState(env)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    T.eq("as found", historyState(env), before)
    T.eq("the panel as found", env.window.historyPanel.name.text .. " " .. env.window.historyPanel.data.view, "Cap materials")
    T.eq("its scroll offsets", env.window.historyPanel.list.frame:GetVerticalScroll() .. ","
        .. env.window.historyPanel.facts.frame:GetVerticalScroll(), "2,1")
end)

T.section("combat on the History tab: stopped and put back", function()
    local env = historyEnv()
    env.window.historyUi = { sel = CAP, view = "crafts", search = "" }
    local before = historyState(env)
    env.walk:Start({})
    driveTo(env, "history-item")
    env.ui.event("PLAYER_REGEN_DISABLED")
    T.check("stopped", not env.walk.running)
    T.eq("as found", historyState(env), before)
end)

T.section("an empty history: the four scenes say why they are skipped", function()
    local env = historyEnv({})
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local text = "\n" .. report(_G.LPShotsDB.run)
    T.eq("no screenshot", env.shots, 0)
    for name in HISTORY_SCENES:gmatch("[^,]+") do
        T.check(name .. ": skipped",
            has_line(text .. "\n", name .. ": skipped (nothing is crafted and put up for sale yet)"), text)
    end
end)

T.section("no auction house: the grey line is shot, the rest skipped", function()
    local env = historyEnv()
    env.house = false
    env.addon.HistoryTab:Build(env.window)
    local head = env.window.historyHead
    for _, block in ipairs({ head.sales, head.items, env.window.historyPanel.tableBox }) do
        block.GetRect = function() return 10, 20, 100, 50 end
        block.GetEffectiveScale = function() return 1 end
    end
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    T.eq("one picture", names(run), "history")
    local text = "\n" .. (scene(run, "history") or "")
    T.check("the line", has_line(text, "history: no figures (The game does not say which auction house is yours here.)"), text)
    -- (Without figures there is the first block only.)
    T.check("the first block", text:find("\nframe: history sales px=", 1, true) ~= nil, text)
    T.check("no frame of what is not drawn", text:find("\nframe: history items ", 1, true) == nil
        and text:find("\nframe: history table ", 1, true) == nil, text)
    for _, name in ipairs({ "history-item", "history-crafts", "history-materials" }) do
        T.check(name .. ": skipped", has_line("\n" .. report(run) .. "\n",
            name .. ": skipped (the game does not say which auction house is yours)"), report(run))
    end
end)

T.section("a build without the History tab: its scenes say so", function()
    local env = historyEnv()
    env.addon.HistoryTab = nil
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local text = report(_G.LPShotsDB.run) .. "\n"
    for name in HISTORY_SCENES:gmatch("[^,]+") do
        T.check(name .. ": skipped", has_line(text, name .. ": skipped (no history in this build)"), text)
    end
end)

-- A ledger that takes `frames` slices (nil: it is never done), as a long history does in game.
local function longHistory(env, frames)
    local left, coming, clock = frames or math.huge, false, 0
    local step = env.addon.HistoryTab.Continue
    env.addon.HistoryTab.Continue = function(self, window, ms)
        if left > 1 then
            left = left - 1
            return false
        end
        return step(self, window, ms)
    end
    env.addon.ScheduleHistorySlices = function()
        if coming or not frames then return end
        coming = true
        C_Timer.After(0, function()
            coming = false
            if env.addon.HistoryTab:Continue(env.window, 8) then
                env.window:Refresh()
            else
                env.addon:ScheduleHistorySlices()
            end
        end)
    end
end

T.section("a long history is waited for; one that never ends is not", function()
    local env = historyEnv()
    longHistory(env, 8)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    T.eq("all four", names(run), HISTORY_SCENES)
    T.check("shot with its figures", has_line("\n" .. scene(run, "history"), "history: 2 items, sort earned"),
        scene(run, "history"))
    T.check("nothing given up", report(run):find("gave up", 1, true) == nil, report(run))

    env = historyEnv()
    longHistory(env, nil)
    env.walk:Start({})
    T.check("never done: the walk ends", drive(env))
    run = _G.LPShotsDB.run
    local text = "\n" .. report(run) .. "\n"
    T.check("said where", has_line(text, "history: gave up waiting for the history to be read, later views do not wait for it"), text)
    local _, times = text:gsub("gave up waiting", "")
    T.eq("said once", times, 1)
    T.check("the first is shot as it is", has_line("\n" .. scene(run, "history"), "history: still being read"), text)
    T.check("the others say why not",
        has_line(text, "history-item: skipped (the history is still being read)"), text)
end)

-- The checks of the views --------------------------------------------------------------

local function verdicts(run, which)
    local out = {}
    for _, line in ipairs(run.lines) do
        if line:find("check: " .. which, 1, true) then out[#out + 1] = line end
    end
    return table.concat(out, "\n")
end
local function summary(run)
    return "\n" .. (report(run):match("\n== checks ==\n(.-)\n\n") or "") .. "\n"
end

T.section("a view's checks: OK, WRONG, NOT SEEN, and one that fails", function()
    local env, panel = withPanel()
    live(env)
    local seen = {}
    local function check(says, scenes, test) return { says = says, scenes = scenes, test = test } end
    env.walk.RUN, env.walk.SMALL = { "crafts", "crafts-bottom" }, {}
    env.walk.FEATURES = { { name = "A thing", scenes = { "crafts", "crafts-bottom" }, look = { "is it pretty" }, checks = {
        check("holds", { "crafts" }, function(ctx) seen[#seen + 1] = ctx.scene .. " " .. tostring(ctx.small) return true, "unused" end),
        check("does not", { "craft*" }, function() return false, "3 of 4" end),
        check("cannot tell", { "crafts" }, function() return nil, "nothing there" end),
        check("breaks", { "crafts" }, function() error("boom") end),
        check("of another view", { "shopping" }, function() error("not asked") end),
    } } }
    env.ui.fire(panel.walkButton, "OnClick", "LeftButton")
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    T.eq("asked once, of its view", table.concat(seen, ","), "crafts false")
    local text = "\n" .. (scene(run, "crafts") or "")
    T.check("OK", has_line(text, "check: OK | holds"), text)
    T.check("WRONG and why", has_line(text, "check: WRONG | does not | 3 of 4"), text)
    T.check("NOT SEEN and why", has_line(text, "check: NOT SEEN | cannot tell | nothing there"), text)
    T.check("an error is wrong", text:find("\ncheck: WRONG | breaks | error: [^\n]*boom") ~= nil, text)
    T.check("cut texts are looked for by themselves", has_line(text, "check: OK | no text is cut short"), text)
    local all = summary(run)
    T.check("the counts", has_line(all, "A thing: 3 OK, 2 WRONG, 4 NOT SEEN"), all)
    T.check("a wrong one again, with its view", has_line(all, "  WRONG | crafts | does not | 3 of 4"), all)
    T.check("the view that was skipped", all:find("\n  NOT SEEN | crafts-bottom | does not | ", 1, true) ~= nil, all)
    T.check("what the eye has to judge", has_line(all, "  LOOK | is it pretty"), all)
    T.check("OK ones are not listed again", all:find("holds", 1, true) == nil, all)
    T.check("the panel says how many", panel.status and tostring(panel.status:GetText()):find("2 checks wrong", 1, true) ~= nil
        or not panel.status, panel.status and panel.status:GetText())
end)

T.section("a cut text is wrong in every view of a feature", function()
    local env = setup()
    live(env)
    env.walk.RUN = { "crafts" }
    env.walk.FEATURES = { { name = "A thing", scenes = { "crafts" }, checks = {} } }
    for _, row in ipairs(env.window.list.rows) do
        if row.title then function row.title:IsTruncated() return true end end
    end
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    T.check("said, with the text", verdicts(_G.LPShotsDB.run, "WRONG"):find("no text is cut short | ", 1, true) ~= nil,
        scene(_G.LPShotsDB.run, "crafts"))
end)

T.section("a name on its way is waited for; one that never comes is wrong", function()
    -- `after`: the timers that run before the game knows the leather (nil: never).
    local function walked(after)
        local env = historyEnv()
        local known, left = env.addon.Client.GetItemInfo, after
        env.addon.Client.GetItemInfo = function(self, id)
            if id ~= LEATHER or left == 0 then return known(self, id) end
        end
        env.walk.RUN = { "history", "history-materials" }
        env.walk.FEATURES = { { name = "A thing", scenes = { "history*" }, checks = {} } }
        local runTimers = env.ui.runTimers
        env.ui.runTimers = function(...)
            -- (Its data comes while the materials show; the window is redrawn, as the addon does.)
            if left and left > 0 and env.window.historyUi and env.window.historyUi.view == "materials" then
                left = left - 1
                if left == 0 then
                    T.check("the tab waits for that item", env.window:WaitsForIcon(LEATHER))
                    env.window:Refresh()
                end
            end
            return runTimers(...)
        end
        env.walk:Start({})
        T.check("the walk ends", drive(env))
        env.ui.runTimers = runTimers
        return _G.LPShotsDB.run
    end
    local run = walked(6)
    local text = scene(run, "history-materials") or ""
    T.check("late: shot with its name", text:find("| Thick Leather |", 1, true) ~= nil and text:find("Item " .. LEATHER, 1, true) == nil, text)
    T.eq("nothing wrong", verdicts(run, "WRONG"), "")
    T.check("nothing given up", report(run):find("gave up", 1, true) == nil, report(run))

    run = walked(nil)
    T.eq("never: both views", names(run), "history,history-materials")
    T.eq("wrong, with the item", verdicts(run, "WRONG"), "check: WRONG | every item has its name | Item 4304")
    T.check("said once", has_line("\n" .. report(run) .. "\n",
        "history-materials: gave up waiting for the name of Item 4304, later views do not wait for it"), report(run))
end)

T.section("views at the smallest size, and the player's size back", function()
    local function small()
        local env = setup()
        live(env)
        env.window.frame:SetSize(600, 811)
        env.window:Render()
        env.walk.RUN, env.walk.SMALL = { "crafts" }, { "crafts", "shopping" }
        env.sizes = {}
        env.walk.FEATURES = { { name = "A thing", scenes = { "crafts" }, small = { "crafts" }, checks = {
            { says = "size", scenes = { "crafts" }, test = function(ctx)
                env.sizes[#env.sizes + 1] = ctx.scene .. " " .. tostring(ctx.small) .. " " .. ctx.window.frame:GetWidth()
                    .. "x" .. ctx.window.frame:GetHeight()
                return true
            end } } } }
        return env
    end
    local env = small()
    local saved = dump(env.addon.db.profile.panelSizes or {})
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    T.eq("the views", names(_G.LPShotsDB.run), "crafts,crafts-small,shopping-small")
    T.eq("first as it is, then as small as it goes", table.concat(env.sizes, ","), "crafts false 600x811,crafts true 460x660")
    T.eq("the size is back", env.window.frame:GetWidth() .. "x" .. env.window.frame:GetHeight(), "600x811")
    T.eq("nothing of it is saved", dump(env.addon.db.profile.panelSizes or {}), saved)
    T.check("the head says so", report(_G.LPShotsDB.run):find("; smallest window: crafts, shopping (2); extras: ", 1, true) ~= nil,
        _G.LPShotsDB.run.lines[4])

    env = small()
    env.walk:Start({})
    T.check("stopped while small", driveTo(env, "shopping-small"))
    env.ui.event("PLAYER_REGEN_DISABLED")
    T.eq("combat: the size is back", env.window.frame:GetWidth() .. "x" .. env.window.frame:GetHeight(), "600x811")

    env = small()
    env.walk:Start({})
    driveTo(env, "crafts")
    env.ui.event("PLAYER_REGEN_DISABLED")
    T.check("stopped before it: said", summary(_G.LPShotsDB.run):find("NOT SEEN | crafts-small | size | the walk was stopped", 1, true) ~= nil,
        summary(_G.LPShotsDB.run))

    env = small()
    env.window.frame.GetResizeBounds = function() end
    env.walk:Start({})
    T.check("a client that does not say how small: it ends", drive(env))
    T.eq("only the first", names(_G.LPShotsDB.run), "crafts")
    T.check("and says why", summary(_G.LPShotsDB.run):find("NOT SEEN | crafts-small | size | the client does not say", 1, true) ~= nil,
        summary(_G.LPShotsDB.run))
end)

-- Disenchant -------------------------------------------------------------------------

local DISENCHANT_VIEWS = { "profit-disenchant", "profit-disenchant-out", "order-disenchant" }

-- A walk of the three views alone, over a player who sells to a vendor.
local function disenchantEnv()
    local env = profitEnv(false)
    env.walk.RUN = DISENCHANT_VIEWS
    for name in pairs(env.walk.EXTRAS) do env.walk.EXTRAS[name] = false end
    return env
end

T.section("the disenchant views: what each one shows, and all put back", function()
    local env = disenchantEnv()
    addOrder(env)
    playerState(env)
    env.window:Render()
    local before, writes = kept(env), spy(env)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    local run = _G.LPShotsDB.run
    T.eq("the views", names(run), "profit-disenchant,profit-disenchant-out,order-disenchant")
    local tab = scene(run, "profit-disenchant") or ""
    T.check("the mode", tab:find("\nprofit head: sell to=disenchant | ", 1, true) ~= nil, tab)
    T.check("the list's titles", tab:find("\nprofit titles: [] | Cost | Disenchant (on average) [sorted] | Profit | If sold\n", 1, true) ~= nil, tab)
    T.check("the block's titles", tab:find("\nchosen outcomes titles: Disenchants into | Chance | Gives | Price\n", 1, true) ~= nil, tab)
    for _, row in ipairs({ "11176 | 75% | 2%-5", "16202 | 22%% | 1%-2", "14343 | 3%% | 1" }) do
        row = row:gsub("75%%", "75%%%%", 1)
        T.check("a material: name, chance, gives, price", tab:find("cols h=%d+ | item " .. row .. " | %[[%dgsc ]+%]") ~= nil, tab)
    end
    T.check("the block stands before the reagents' titles",
        (tab:find("chosen outcomes titles:", 1, true) or 1e9) < (tab:find("chosen titles:", 1, true) or 0), tab)
    local out = scene(run, "profit-disenchant-out") or ""
    T.check("the left-out recipe by name", out:find("\nprofit titles: [never cloak] | ", 1, true) ~= nil, out)
    T.check("says which is left out", out:find("left out: Never Cloak\n", 1, true) ~= nil, out)
    T.check("its line and no figures", out:find("| Never Cloak | - | - | - | -  (chosen)\n", 1, true) ~= nil, out)
    T.check("and cannot be added", out:find("\nchosen: Never Cloak | [^\n]*%(off%)\n") ~= nil, out)
    local order = scene(run, "order-disenchant") or ""
    T.check("the order is the probe's own", order:find("order filled by the probe, taken away after\n", 1, true) ~= nil, order)
    T.check("the tag and what it disenchants for",
        order:find("picked h=%d+ | [^\n]- | Disenchant | [^\n]-disenchants for %d") ~= nil, order)
    T.eq("everything as before", kept(env), before)
    T.eq("nothing else was written", others(writes), "")
    T.eq("no own price", #env.yours, 0)
end)

T.section("nothing left out: the view of it says so", function()
    local env = disenchantEnv()
    local never = table.remove(PJUDGE)
    env.walk:Start({})
    local ended = drive(env)
    PJUDGE[#PJUDGE + 1] = never
    T.check("the walk ends", ended)
    local text = report(_G.LPShotsDB.run)
    T.check("skipped with a reason", text:find("\nprofit-disenchant-out: skipped (nothing is left out of the list)\n", 1, true) ~= nil, text)
end)

T.section("cut short in a disenchant view", function()
    for _, name in ipairs(DISENCHANT_VIEWS) do
        for _, event in ipairs({ "PLAYER_LOGOUT", "PLAYER_REGEN_DISABLED" }) do
            local env = disenchantEnv()
            addOrder(env)   -- (the Profit tab has a session already)
            local before, writes = kept(env), spy(env)
            env.walk:Start({})
            T.check("stopped in " .. name, driveTo(env, name))
            env.ui.event(event)
            T.eq("everything as before: " .. name .. ", " .. event, kept(env), before)
            T.eq("nothing else was written: " .. name .. ", " .. event, others(writes), "")
        end
    end
end)

-- A walk of the probe as Checks.lua sets it, on the History tab, with frames where their anchors put them.
local function shipped()
    local env = setup({ asShipped = true })
    withRecords(env)
    env.ui.places = true
    live(env)
    env.window.frame:ClearAllPoints()
    env.window.frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 100, -50)
    env.window.frame:SetSize(600, 811)
    env.window:Render()
    env.addon.HistoryTab:Build(env.window)
    env.walk:Start({})
    T.check("the walk ends", drive(env))
    return _G.LPShotsDB.run, env
end

T.section("the probe as it is set: its views and checks hold", function()
    local run = shipped()
    T.eq("none is wrong", verdicts(run, "WRONG"), "")
    T.eq("the window as it was found comes first", (names(run):match("^[^,]+")), "as-found")
end)

T.section("a window kept open, without a profession window: the walk makes the same views", function()
    local env = historyEnv()
    env.addon.db.profile.stayOpen = true
    env.open = false
    env.window:OnProfessionClosed()
    T.check("fixture: kept", env.window.frame:IsShown() and env.window.mode ~= "live", env.window.mode)
    local mode, before = env.window.mode, historyState(env)
    env.walk.RUN, env.walk.SMALL = { "as-found", "history", "history-*", "crafts" }, { "history" }
    T.check("it starts", env.walk:Start({}))
    T.check("it ends", drive(env))
    T.eq("the views", names(_G.LPShotsDB.run), "as-found,crafts," .. HISTORY_SCENES .. ",history-small")
    T.eq("as found", historyState(env), before)
    T.check("still kept", env.window.frame:IsShown() and env.window.mode == mode, env.window.mode)
end)

T.section("History alone, without a profession: its views, and why the others are not", function()
    local env = historyEnv()
    env.open = false
    env.window:OnProfessionClosed()
    env.window:OpenHistory()
    T.check("fixture: alone", env.window.frame:IsShown() and env.window.mode == "history", env.window.mode)
    env.walk.RUN = { "as-found", "crafts", "shopping", "profit", "order", "history", "history-*" }
    T.check("it starts", env.walk:Start({}))
    T.check("it ends", drive(env))
    T.eq("the views", names(_G.LPShotsDB.run), "as-found," .. HISTORY_SCENES)
    T.check("the others are named with a reason", report(_G.LPShotsDB.run):find("\ncrafts: skipped (", 1, true) ~= nil, report(_G.LPShotsDB.run))
    T.check("still there, alone", env.window.frame:IsShown() and env.window.mode == "history" and env.window.tab == "history")
end)

T.finish()
