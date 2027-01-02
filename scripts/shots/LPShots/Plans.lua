-- LPShots/Plans.lua
--
-- What the leveling planner plans from in this game, for every profession, so that a change of
-- the planner can be tried outside the game on real prices and real stock. Runs at the end of
-- a walk that asks for the extra "plans" (Checks.lua); nothing is drawn and no view changes.
--
-- Every profession is planned from skill 1 to its cap, the recipes this character knows as
-- known. What the crafts sell for needs the items' data: each profession is asked for once, and
-- written down once the data is there, or after TRIES waits with the number still missing.
-- The saved plan data (target, choices of the player, the remembered route) is set aside for
-- the moment of each calculation and put back in the same call: nothing of it is read, changed
-- or ever saved without it.
--
-- LPShotsDB.run.plans = { settings = { [name] = value }, choices = { [itemId] = way },
--   stock = { [itemId] = count }, places = where each unit lies (Inventory:ScanAll's second
--     answer; the planner counts only units with a place),
--   recipes = { [id] = "learned" | "blocked" | "no" | "<source type>:<fee or ?>" } (of every
--     profession: a plan asks for the makers of a reagent in the others too),
--   professions = { [key] = {
--     notice   why there is no plan (then nothing else), or error
--     skill    this character's own, 0 without the profession
--     from, to, bonus, green, kept, waiting (crafted items still without data),
--     ms = { ... }                     milliseconds of PlanRoutes, a few times
--     candidates = { [key] = net }     what each route costs by the planner's own account
--     prices = { [itemId] = copper }, sources = { [itemId] = "<source> <detail> <days>" },
--     made = { [itemId] = copper }, old = { [itemId] = true },
--     values = { [recipe id] = copper }, rank = { [recipe id] = true } } } }

local ADDON_NAME, NS = ...

local Plans = {}
NS.Plans = Plans

local GAP = 0.1      -- seconds between two calculations
local WAIT = 0.5     -- seconds between two looks for item data
local TRIES = 50     -- looks at one profession
local TIMES = 3      -- PlanRoutes is timed this often

local SETTINGS = { "strategy", "materialResolution", "suggestUnlearnedRecipes", "includeGreenRecipes",
    "includeCurrencyRecipes", "saleValueMode", "includeBankItems", "includeAltCharacters", "includeGuildBank",
    "tsmPriceSource" }

local function Keys(addon)
    local out = {}
    for key in pairs(addon.Professions.registry or {}) do out[#out + 1] = key end
    table.sort(out)
    return out
end

local function Copy(t)
    local out = {}
    for k, v in pairs(t or {}) do out[k] = v end
    return out
end

-- The path of a profession from skill 1, as if nothing of it were saved. -> path | nil, why
local function Plan(addon, key)
    local store, planner = addon.CharStore:Get(), addon.Pathfinder
    local professions, notice, offers = store.professions, planner.planningNotice, planner.greenOffers
    store.professions, planner.greenOffers = {}, {}
    local ok, path, why = pcall(planner.CalculateForProfession, planner, key, { planFromOne = true, reason = "probe" })
    store.professions, planner.planningNotice, planner.greenOffers = professions, notice, offers
    if not ok then return nil, "error: " .. tostring(path) end
    return path, why
end

local function Waiting(addon, path)
    return path and path.sale and addon.SaleValue:LoadingCount(path.sale) or 0
end

-- How a recipe stands for this character (see the header).
local function Standing(addon, recipe)
    local availability = addon.RecipeAvailability
    if recipe.learned then return "learned" end
    if availability:SpecializationBlocks(recipe) then return "blocked" end
    local there, info = availability:IsRecipeAvailable(recipe)
    if not there then return "no" end
    info = info or {}
    return tostring(info.type) .. ":" .. tostring(info.type == "ah" and info.price or info.cost or "?")
end

local function Record(addon, path, recipes)
    local args = path.planArgs
    local out = { from = path.currentSkill, to = path.targetSkill, bonus = path.racialBonus, green = args.allowGreen,
        kept = path.route.kept, waiting = Waiting(addon, path), ms = { path.route.ms }, candidates = {},
        prices = Copy(path.prices), sources = {}, made = Copy(path.madePrices), old = Copy(args.oldPrices),
        values = Copy(path.sale.values), rank = {} }
    for id in pairs(path.sale.rank or {}) do out.rank[id] = true end
    for _, candidate in ipairs(path.route.candidates) do out.candidates[candidate.key] = candidate.net end
    for _, recipe in ipairs(args.recipes) do recipes[recipe.id] = Standing(addon, recipe) end
    for itemId in pairs(out.prices) do
        local info = addon.PriceManager:PeekPriceInfo(itemId)
        out.sources[itemId] = table.concat({ tostring(info.source), tostring(info.detail or "-"), tostring(info.ageDays or "-") }, " ")
    end
    return out
end

local function Line(key, data)
    if data.notice then return key .. ": no plan (" .. data.notice .. ")" end
    local function Count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
    local ms = {}
    for i, value in ipairs(data.ms) do ms[i] = string.format("%.0f", value) end
    return string.format("%s: skill %s to %s, %d prices (%d old), %d crafts sell, %d still without data, kept %s, planned in %s ms",
        key, tostring(data.from), tostring(data.to), Count(data.prices), Count(data.old), Count(data.values), data.waiting,
        tostring(data.kept), table.concat(ms, " "))
end

-- Write the plan data of every profession into `run` (LPShotsDB.run). alive() -> may it go on?;
-- status(text); done() at the end, not called when it was stopped.
function Plans.Collect(addon, run, alive, status, done)
    local keys = Keys(addon)
    local profile, out = addon.db.profile, { settings = {}, recipes = {}, professions = {} }
    for _, name in ipairs(SETTINGS) do out.settings[name] = profile[name] end
    out.choices = Copy(addon.CharStore:Get().craftChoices)
    local stock, places = addon.Inventory:ScanAll()
    out.stock, out.places = Copy(stock), addon.Utils.DeepCopy(places or {})
    run.plans = out

    local function After(seconds, fn)
        C_Timer.After(seconds, function() if alive() then fn() end end)
    end
    local Write

    local function Time(i, path, times)
        if times >= TIMES then return After(GAP, function() Write(i + 1, 0) end) end
        local availability, ms = addon.RecipeAvailability, nil
        availability:BeginRecalc()
        local ok, _, _, route = pcall(addon.Pathfinder.PlanRoutes, addon.Pathfinder, path.planArgs)
        availability:EndRecalc()
        if ok then ms = route.ms end
        local list = out.professions[keys[i]].ms
        list[#list + 1] = ms
        After(GAP, function() Time(i, path, times + 1) end)
    end

    function Write(i, tries)
        local key = keys[i]
        if not key then return done() end
        status(string.format("plan data: %s (%d of %d)", key, i, #keys))
        local path, why = Plan(addon, key)
        if path and Waiting(addon, path) > 0 and tries < TRIES then
            return After(WAIT, function() Write(i, tries + 1) end)
        end
        local ok, data = true, { notice = tostring(why or "no path") }
        if path then ok, data = pcall(Record, addon, path, out.recipes) end
        if not ok then path, data = nil, { notice = "error: " .. tostring(data) } end
        data.skill = addon.Client:PlayerSkill(key) or 0
        out.professions[key] = data
        if not path then return After(GAP, function() Write(i + 1, 0) end) end
        After(GAP, function() Time(i, path, 1) end)
    end

    -- Asked for all at once first, so that the items' data comes meanwhile.
    local function Ask(i)
        if not keys[i] then return Write(1, 0) end
        status(string.format("plan data: asking for %s (%d of %d)", keys[i], i, #keys))
        Plan(addon, keys[i])
        After(GAP, function() Ask(i + 1) end)
    end
    After(GAP, function() Ask(1) end)
end

-- What was written down, a line a profession, for the report.
function Plans.Lines(run)
    local lines, keys = {}, {}
    local plans = run.plans or { professions = {}, stock = {} }
    local owned = 0
    for _ in pairs(plans.stock) do owned = owned + 1 end
    for key in pairs(plans.professions) do keys[#keys + 1] = key end
    table.sort(keys)
    lines[1] = string.format("%d professions, %d owned items, crafts sold: %s", #keys, owned,
        tostring(plans.settings and plans.settings.saleValueMode))
    for _, key in ipairs(keys) do lines[#lines + 1] = Line(key, plans.professions[key]) end
    return lines
end
