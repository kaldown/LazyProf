-- LPShots/Plans.lua
--
-- What the leveling planner plans from in this game, for every profession, so that a change of
-- the planner can be tried outside the game on real prices and real stock. Runs at the end of
-- a walk that asks for the extra "plans" (Checks.lua); nothing is drawn and no view changes.
--
-- Every profession is planned from skill 1 to its cap, the recipes this character knows as
-- known. What the crafts sell for needs the items' data: each profession is asked for once, and
-- written down once the data is there, or after TRIES waits with the number still missing.
-- The saved plan data (target, choices of the player, the remembered route) and the routes the
-- planner carries on between skill-ups are set aside for the moment of each calculation and put
-- back in the same call: nothing of it is read, changed or ever saved without it.
--
-- LPShotsDB.run.plans = { settings = { [name] = value }, choices = { [itemId] = way },
--   stock = { [itemId] = count }, places = where each unit lies (Inventory:ScanAll's second
--     answer; the planner counts only units with a place),
--   recipes = { [id] = "learned" | "blocked" | "no" | "<source type>:<fee or ?>" } (of every
--     profession: a plan asks for the makers of a reagent in the others too),
--   version  LazyProf's own; scan = { time, now } when auction prices were last saved at this
--     character's auction house (time nil: not known), server time; auctionator = { [itemId] =
--     "<price> <days since it was seen>" }, its answer beside the price that was used (TSM
--     tells no age),
--   saved = { [key] = { target, pins, route, green } } the player's own, as they are,
--   professions = { [key] = {
--     notice   why there is no plan (then nothing else), or error
--     skill    this character's own, 0 without the profession
--     known    recipes it is known to have learned (nil: its list was never read)
--     from, to, bonus, green, kept, nodata = { itemId, ... } (crafted items the client gave no data of,
--                                      of the recipes a plan can choose),
--     ms = { ... }                     milliseconds of PlanRoutes searching anew, a few times,
--                                      without a plan in hand
--     skillups = { { skill, ms }, ... }  milliseconds of PlanRoutes at a skill-up to that skill: it
--                                      carries the searched route on and has the plan in hand to
--                                      compare; what the plan crafted before is learned, the stock
--                                      is still whole (none: it carried nothing on)
--     carried                          the longest of them, nil without one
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
local SKILL_UP = 150 -- milliseconds a plan at a skill-up may take
local STOPS = { 2, 75, 150, 225 }   -- skills a skill-up is timed at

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
    local searched, searchedGreen = planner.searched, planner.searchedGreen
    store.professions, planner.greenOffers, planner.searched, planner.searchedGreen = {}, {}, {}, {}
    local ok, path, why = pcall(planner.CalculateForProfession, planner, key, { planFromOne = true, reason = "probe" })
    store.professions, planner.planningNotice, planner.greenOffers = professions, notice, offers
    planner.searched, planner.searchedGreen = searched, searchedGreen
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

-- The crafted items the client has no data of, of the recipes a plan can choose (standings:
-- { [recipe id] = Standing }): what they sell for is missing.
local function NoData(addon, path, standings)
    local out, asked = {}, {}
    for _, recipe in ipairs(path.planArgs.recipes) do
        local id, standing = recipe.itemId, standings[recipe.id]
        if id and not asked[id] and standing ~= "no" and standing ~= "blocked" and recipe.skillRequired < path.targetSkill then
            asked[id] = true
            if addon.Client:GetItemInfo(id) == nil then out[#out + 1] = id end
        end
    end
    return out
end

local function Record(addon, path, all)
    local args, recipes = path.planArgs, all.recipes
    local auctionator = addon.PriceProviders and addon.PriceProviders.auctionator
    local out = { from = path.currentSkill, to = path.targetSkill, bonus = path.racialBonus, green = args.allowGreen,
        kept = path.route.kept, ms = { path.route.ms }, candidates = {},
        prices = Copy(path.prices), sources = {}, made = Copy(path.madePrices), old = Copy(args.oldPrices),
        values = Copy(path.sale.values), rank = {} }
    for id in pairs(path.sale.rank or {}) do out.rank[id] = true end
    for _, candidate in ipairs(path.route.candidates) do out.candidates[candidate.key] = candidate.net end
    for _, recipe in ipairs(args.recipes) do recipes[recipe.id] = Standing(addon, recipe) end
    out.nodata = NoData(addon, path, recipes)
    for itemId in pairs(out.prices) do
        local info = addon.PriceManager:PeekPriceInfo(itemId)
        out.sources[itemId] = table.concat({ tostring(info.source), tostring(info.detail or "-"), tostring(info.ageDays or "-") }, " ")
    end
    for _, recipe in ipairs(args.recipes) do
        for _, reagent in ipairs(recipe.reagents) do
            if auctionator and not all.auctionator[reagent.itemId] then
                local price, _, days = auctionator:GetPrice(reagent.itemId)
                if price then all.auctionator[reagent.itemId] = price .. " " .. tostring(days or "-") end
            end
        end
    end
    return out
end

local function Line(key, data)
    if data.notice then return key .. ": no plan (" .. data.notice .. ")" end
    local function Count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
    local ms = {}
    for i, value in ipairs(data.ms) do ms[i] = string.format("%.0f", value) end
    local ups = {}
    for i, up in ipairs(data.skillups or {}) do ups[i] = string.format("%.0f at %d", up.ms, up.skill) end
    return string.format("%s: skill %s to %s, %d prices (%d old), %d crafts sell, %d items without data, kept %s, planned anew in %s ms, %s",
        key, tostring(data.from), tostring(data.to), Count(data.prices), Count(data.old), Count(data.values), #data.nodata,
        tostring(data.kept), table.concat(ms, " "),
        #ups > 0 and "a skill-up in ms: " .. table.concat(ups, ", ") or "not carried on")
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
    out.version = C_AddOns.GetAddOnMetadata("LazyProf", "Version")
    local prices = addon.ProfitPrices
    out.scan = { time = prices and prices:ScanTime() or nil, now = addon.Client:Now() }
    out.auctionator, out.saved = {}, {}
    for key, own in pairs(addon.CharStore:Get().professions) do
        out.saved[key] = addon.Utils.DeepCopy({ target = own.target, pins = own.pins, route = own.route, green = own.green })
    end
    out.staleDays = addon.Constants.PRICE_STALE_DAYS
    run.plans = out

    local function After(seconds, fn)
        C_Timer.After(seconds, function() if alive() then fn() end end)
    end
    local Write

    -- -> route, steps; nil when it failed.
    local function Routes(args)
        local availability = addon.RecipeAvailability
        availability:BeginRecalc()
        local ok, steps, _, route = pcall(addon.Pathfinder.PlanRoutes, addon.Pathfinder, args)
        availability:EndRecalc()
        if ok then return route, steps end
    end

    -- Skill-ups, timed: the first run finds the route, each other one carries it on at a skill
    -- further up, a skill-up later than the plan in hand. The memory is this function's own
    -- table, never the planner's (Pathfinder.searched).
    local function SkillUps(i, path)
        local data, memo = out.professions[keys[i]], {}
        local first = Copy(path.planArgs)
        first.memo = memo
        local _, steps = Routes(first)
        local previous = steps and addon.Pathfinder:RouteRanges(steps, first.startSkill)
        data.skillups = {}
        local function At(n)
            local skill = STOPS[n]
            if not (skill and previous and memo.ranges) then return After(GAP, function() Write(i + 1, 0) end) end
            if skill > first.startSkill and skill < first.targetSkill then
                local begun, args = {}, Copy(path.planArgs)
                for _, range in ipairs(memo.ranges) do begun[range.recipeId] = begun[range.recipeId] or range.from < skill end
                args.startSkill, args.memo, args.previous, args.recipes = skill, memo, previous, {}
                for k, recipe in ipairs(path.planArgs.recipes) do
                    if begun[recipe.id] then
                        recipe = Copy(recipe)
                        recipe.learned = true
                    end
                    args.recipes[k] = recipe
                end
                local route = Routes(args)
                if route and route.ms and route.searched == "carried" then
                    data.skillups[#data.skillups + 1] = { skill = skill, ms = route.ms }
                    data.carried = math.max(data.carried or 0, route.ms)
                end
            end
            After(GAP, function() At(n + 1) end)
        end
        After(GAP, function() At(1) end)
    end

    local function Time(i, path, times)
        if times >= TIMES then return SkillUps(i, path) end
        local args = Copy(path.planArgs)
        args.memo = nil   -- (else it would carry on what the calculation found)
        local route = Routes(args)
        local list = out.professions[keys[i]].ms
        list[#list + 1] = route and route.ms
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
        if path then ok, data = pcall(Record, addon, path, out) end
        if not ok then path, data = nil, { notice = "error: " .. tostring(data) } end
        data.skill = addon.Client:PlayerSkill(key) or 0
        local learned = (addon.db.char.learnedRecipes or {})[key]
        if learned then
            data.known = 0
            for _ in pairs(learned) do data.known = data.known + 1 end
        end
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

local DAY = 86400

-- Days since the last auction scan as far as this data knows: the time noted at the auction
-- house, else the youngest age Auctionator gave. nil: neither is there.
local function ScanAge(plans)
    local scan = plans.scan or {}
    if scan.time and scan.now then return (scan.now - scan.time) / DAY end
    local youngest
    for _, text in pairs(plans.auctionator or {}) do
        local days = tonumber(text:match(" (%d+)$"))
        if days and (not youngest or days < youngest) then youngest = days end
    end
    return youngest
end

-- What this data lacks to try the planner on, as lines; an empty list: it is enough.
function Plans.Lacks(run)
    local plans, out = run.plans, {}
    if not (plans and next(plans.professions)) then return { "no plan data" } end
    local age = ScanAge(plans)
    if not age then
        out[1] = "no auction scan known"
    elseif age >= plans.staleDays then
        out[1] = string.format("the last auction scan is %.0f days old", age)
    end
    if next(plans.stock) == nil then out[#out + 1] = "this character owns nothing" end
    local keys = {}
    for key in pairs(plans.professions) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local data = plans.professions[key]
        if data.notice then
            out[#out + 1] = key .. ": no plan (" .. data.notice .. ")"
        else
            if #data.nodata > 0 then out[#out + 1] = string.format("%s: %d crafted items without data", key, #data.nodata) end
            if #data.ms < TIMES then out[#out + 1] = key .. ": not timed" end
            if data.skill > 0 and not data.known then out[#out + 1] = key .. ": its learned recipes were never read" end
        end
    end
    return out
end

-- Is a skill-up planned fast enough in every profession? -> true | false | nil (not known), the
-- longest one or why there is none.
Plans.SKILL_UP_SAYS = string.format("a skill-up plans in under %d ms", SKILL_UP)
function Plans.SkillUp(run)
    local longest, where
    for key, data in pairs(run.plans and run.plans.professions or {}) do
        for _, up in ipairs(data.skillups or {}) do
            if not longest or up.ms > longest then
                longest, where = up.ms, string.format("%s at skill %d: %.0f ms", key, up.skill, up.ms)
            end
        end
    end
    if not longest then return nil, "no searched route was carried on" end
    return longest < SKILL_UP, where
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
    local age = ScanAge(plans)
    lines[2] = "last auction scan: " .. (age and string.format("%.1f days ago", age) or "not known")
    for _, key in ipairs(keys) do lines[#lines + 1] = Line(key, plans.professions[key]) end
    return lines
end
