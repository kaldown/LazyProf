-- scripts/lib/cooldownworld.lua
--
-- WoW Forever professions (Tailoring and Leatherworking above all) planned through
-- Pathfinder:BuildPath on the bundled recipe data, with prices close to real
-- ones (scripts/test_cooldowns.lua, scripts/test_green_offer.lua).
--
-- World.run(o) -> path, LazyProf, CraftLib. o:
--   prof, from, to      the profession and the skills
--   learned             "all"; "trainer": what a trainer teaches up to `from`;
--                       "moon": that and Mooncloth; else nothing
--   prices              { [itemId] = copper }: with it an item in neither list
--                       has no price; without it, vendor value x 3.3
--   values              { [itemId] = copper }: what a vendor pays, in place of the
--                       list below (a profession it does not cover)
--   felcloth, mooncloth copper, or nil: no price
--   patterns            what every pattern costs at the auction house, or
--                       { [pattern's itemId] = copper }, or nil: none is listed
--   own                 { [itemId] = count }, in the bags
--   pins, route         saved for the profession before planning
--   choices             { [itemId] = "craft" | "buy" }
--   profile             settings to change
--   craftLib            function(CraftLib) called before planning
-- World.recipes(path) -> { recipe id, ... }: one per run, in order.
local harness = require("scripts.lib.harness")

local World = {}

World.FELCLOTH, World.MOONCLOTH, World.SALT = 14256, 14342, 15409
World.MOONCLOTH_RECIPE = 18560

local FILES = {
    "Core/Constants.lua",
    "Core/Utils.lua",
    "Core/Client/Family.lua",
    "Core/Client/Classic.lua",
    "Core/Config.lua",
    "Core/CharStore.lua",
    "Modules/Pricing/SaleValue.lua",
    "Modules/Recipes/Availability.lua",
    "Modules/Recipes/Cooldowns.lua",
    "Modules/Pathfinder/Pins.lua",
    "Modules/Pathfinder/StrategyCore.lua",
    "Modules/Pathfinder/RouteSearch.lua",
    "Modules/Pathfinder/Strategies/Cheapest.lua",
    "Modules/Pathfinder/Strategies/Fastest.lua",
    "Modules/Pathfinder/MaterialResolver.lua",
    "Modules/Pathfinder/Pathfinder.lua",
    "Modules/Guide/Text.lua",
    "Modules/Guide/Stages.lua",
}

-- Leatherworking reagents at the auction house and at merchants, one evening
-- of December 2026.
World.LEATHERWORKING_PRICES = {
    [15416]=6483, [15415]=3797, [2320]=9, [8150]=260, [12810]=13977, [248825]=3449, [4243]=1899, [2321]=81,
    [15412]=500, [2605]=81, [4234]=349, [15408]=1087, [8343]=1620, [5500]=891, [15420]=146, [1529]=800,
    [783]=100, [2319]=157, [249429]=23900, [15414]=1500, [15409]=96969, [8171]=500, [8170]=1400, [2934]=25,
    [14341]=4050, [4289]=50, [5784]=95, [4304]=520, [8167]=238,
}

-- What a vendor pays for the items of the recipes that are not grey by 225.
local VENDOR_VALUE = {
    [1529]=700, [2325]=250, [2604]=12, [2605]=25, [2997]=100, [3182]=387, [3577]=600, [3864]=800, [4236]=225,
    [4291]=125, [4304]=300, [4339]=1250, [4589]=530, [4625]=250, [5500]=750, [6037]=1250, [6260]=12, [6261]=250,
    [7067]=400, [7068]=400, [7069]=400, [7070]=400, [7075]=400, [7076]=400, [7077]=400, [7078]=400, [7079]=400,
    [7080]=400, [7082]=400, [7910]=5000, [7971]=1000, [7972]=400, [8151]=250, [8152]=500, [8153]=5, [8154]=250,
    [8167]=100, [8168]=100, [8170]=500, [8171]=500, [8172]=500, [8185]=10952, [8191]=7780, [8193]=8708, [8197]=7158,
    [8200]=7275, [8201]=5350, [8202]=9022, [8203]=8628, [8204]=4676, [8205]=4346, [8206]=12704, [8207]=8978,
    [8208]=10272, [8209]=8375, [8216]=6323, [8217]=1000, [8218]=1000, [8343]=500, [8831]=300, [8949]=200,
    [8951]=200, [9206]=700, [9210]=750, [10011]=2875, [10018]=3275, [10019]=3944, [10021]=7946, [10023]=3334,
    [10024]=5421, [10025]=6790, [10026]=5459, [10027]=5479, [10028]=5938, [10029]=5391, [10030]=6007, [10031]=6030,
    [10033]=6075, [10041]=8593, [10042]=6644, [10044]=6765, [10050]=2500, [10051]=2500, [10285]=1000, [10286]=400,
    [11040]=1, [11137]=1, [11175]=1, [11176]=1, [11178]=1, [12360]=5000, [12361]=7000, [12364]=10000, [12607]=8048,
    [12624]=20642, [12632]=14099, [12636]=24285, [12641]=43836, [12799]=7000, [12800]=10000, [12803]=500,
    [12804]=2000, [12808]=1000, [12809]=10000, [12810]=500, [12811]=20000, [13423]=125, [13444]=1500, [13468]=1000,
    [13856]=5112, [13857]=10878, [13858]=10917, [13860]=8741, [13863]=6617, [13864]=9553, [13865]=13555,
    [13866]=11358, [13867]=12570, [13868]=9665, [13869]=9702, [13870]=5471, [13871]=13436, [13926]=10000,
    [14042]=10561, [14043]=5955, [14044]=9503, [14045]=13480, [14046]=5000, [14047]=400, [14048]=2000,
    [14100]=12089, [14101]=6066, [14103]=9716, [14104]=15484, [14106]=18053, [14107]=13140, [14108]=11112,
    [14111]=10775, [14112]=13509, [14128]=16093, [14130]=12768, [14132]=12441, [14134]=11280, [14136]=17025,
    [14138]=20042, [14139]=15840, [14141]=12859, [14142]=6087, [14143]=5763, [14144]=14374, [14146]=14084,
    [14155]=20000, [14227]=2500, [14256]=2000, [14341]=1250, [14342]=4000, [14343]=1, [14344]=1, [15045]=19938,
    [15046]=22482, [15047]=29836, [15048]=24409, [15049]=20543, [15050]=26071, [15051]=21736, [15052]=31933,
    [15053]=9501, [15054]=8007, [15055]=16019, [15056]=20966, [15058]=17631, [15060]=21277, [15061]=13803,
    [15062]=25709, [15063]=11701, [15064]=19717, [15065]=22233, [15066]=23650, [15067]=12758, [15068]=21835,
    [15069]=17012, [15070]=9504, [15071]=11443, [15072]=16233, [15073]=11530, [15074]=6867, [15075]=18449,
    [15076]=16604, [15077]=7615, [15078]=9649, [15079]=21760, [15080]=18230, [15081]=20261, [15082]=10375,
    [15083]=6872, [15084]=7311, [15085]=22732, [15086]=13154, [15087]=17892, [15088]=9901, [15090]=22002,
    [15091]=7195, [15092]=7656, [15093]=8368, [15094]=14155, [15095]=20885, [15407]=500, [15408]=500, [15409]=1000,
    [15412]=500, [15414]=1500, [15415]=500, [15416]=1000, [15417]=500, [15419]=600, [15420]=100, [15422]=500,
    [15423]=500, [15564]=1000, [16203]=1, [18405]=14744, [18407]=11139, [18408]=11178, [18413]=17070, [18506]=21340,
    [18508]=17194, [18509]=23006, [18510]=20889, [18511]=20971, [18512]=4000, [19043]=13291, [19044]=11116,
    [19047]=9232, [19049]=15576, [19050]=18758, [19052]=17621, [19056]=12941, [19058]=21845, [20295]=31083,
    [20520]=2000, [20538]=23733, [20539]=11908, [21278]=13212, [21340]=5000, [22246]=2500, [22248]=10000,
    [22249]=30000, [248824]=750, [248825]=750, [249409]=75, [249427]=125, [249428]=250, [249429]=375, [249430]=250,
    [249431]=375, [254073]=5359, [254075]=5398, [254077]=5437, [254079]=200, [254093]=9030, [254119]=10205,
    [254121]=15262, [254123]=7688, [254125]=14756, [254127]=12020, [254129]=12714, [254131]=8536, [254133]=200,
    [254135]=13637, [254137]=12426, [275604]=9017, [275607]=9117, [275616]=13126, [275619]=13275,
}

function World.run(o)
    local values = o.values or VENDOR_VALUE
    local CraftLib = harness.loadCraftLib(16001, { camelot = true })
    if o.craftLib then o.craftLib(CraftLib) end
    local LazyProf = harness.loadLazyProf(FILES)
    LazyProf.Client = LazyProf.Client or {}
    LazyProf.Client.PlayerSkill = function() return o.from end
    LazyProf.Client.GetItemInfo = function(_, id)
        if values[id] then
            return "item " .. id, nil, 1, 1, 1, "", "", 1, "", 1, values[id]
        end
    end
    for key, value in pairs(o.profile or {}) do LazyProf.db.profile[key] = value end

    local function priceOf(id)
        if id == World.MOONCLOTH then return o.mooncloth, "TSM" end
        if id == World.FELCLOTH then return o.felcloth, "TSM" end
        if o.prices and o.prices[id] then return o.prices[id], "TSM" end
        local vendor = CraftLib:GetVendorBuyPrice(id)
        if vendor then return vendor, "Vendor" end
        if o.prices or not values[id] then return nil end
        return math.floor(values[id] * 3.3 + 0.5), "TSM"
    end
    LazyProf.PriceManager = {
        PeekPriceInfo = function(_, id)
            local price, source = priceOf(id)
            if price then return { price = price, source = source } end
            return { source = "none" }
        end,
        IsRealSource = function(info) return info ~= nil and info.price ~= nil end,
        IsFreshAge = function() return false end,
        MarketPrice = function() end,
        GetPrices = function(_, ids)
            local prices = {}
            for _, id in ipairs(ids) do prices[id] = (priceOf(id)) end
            return prices
        end,
    }
    _G.TSM_API = { GetCustomPriceValue = function(_, item)
        if type(o.patterns) ~= "table" then return o.patterns end
        return o.patterns[tonumber(item:match("%d+"))]
    end }

    local prof = CraftLib:GetProfession(o.prof)
    local recipes, known = LazyProf.Utils.DeepCopy(prof.recipes), {}
    for _, recipe in ipairs(recipes) do
        local trainer = recipe.source and recipe.source.type == "trainer" and recipe.skillRequired <= o.from
        recipe.learned = o.learned == "all"
            or ((o.learned == "trainer" or o.learned == "moon") and trainer)
            or (o.learned == "moon" and recipe.id == World.MOONCLOTH_RECIPE) or false
        if recipe.learned then known[recipe.id] = true end
    end
    LazyProf.db.char.learnedRecipes[o.prof] = known

    local breakdown = {}
    for id, count in pairs(o.own or {}) do breakdown[id] = { bags = count } end
    LazyProf.Inventory.ScanAll = function() return o.own or {}, breakdown end
    local store = LazyProf.CharStore:Profession(o.prof)
    for _, pin in ipairs(o.pins or {}) do LazyProf.Pins.Add(store.pins, pin.from, pin.to, pin.recipeId) end
    store.route = o.route
    for id, choice in pairs(o.choices or {}) do LazyProf.CharStore:Get().craftChoices[id] = choice end

    local path, notice = LazyProf.Pathfinder:BuildPath({
        profKey = o.prof, profData = { name = o.prof, milestones = { o.to } }, recipes = recipes,
        startSkill = o.from, actualSkill = o.from, hasProfession = true,
    })
    assert(path, "no path: " .. tostring(notice))
    return path, LazyProf, CraftLib
end

function World.recipes(path)
    local ids = {}
    for _, step in ipairs(path.steps) do
        if ids[#ids] ~= step.recipe.id then ids[#ids + 1] = step.recipe.id end
    end
    return ids
end

return World
