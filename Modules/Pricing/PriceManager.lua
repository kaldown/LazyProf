-- Modules/Pricing/PriceManager.lua
local ADDON_NAME, LazyProf = ...
local Constants = LazyProf.Constants
local Utils = LazyProf.Utils

LazyProf.PriceManager = {}
local PriceManager = LazyProf.PriceManager

PriceManager.providers = {}
-- itemId -> price info (see GetPriceInfo). Other modules read .price.
PriceManager.cache = {}
-- itemId -> { price = copper or false, ageDays, timestamp } (see MarketPrice)
PriceManager.marketCache = {}

-- Two auction sources whose prices for one item differ by more than this
-- factor are flagged in /lp diag prices (and in the profit view).
PriceManager.DISAGREE_RATIO = 1.5
local DISAGREE_RATIO = PriceManager.DISAGREE_RATIO

-- True when two prices differ by more than DISAGREE_RATIO; false when either
-- is missing.
function PriceManager.Disagree(a, b)
    if not (a and b) then return false end
    return math.max(a, b) > DISAGREE_RATIO * math.min(a, b)
end

-- Initialize providers based on config priority
function PriceManager:Initialize()
    self.providers = {}

    -- Load market providers in priority order (vendor handled separately)
    local priority = LazyProf.db.profile.priceSourcePriority
    for _, name in ipairs(priority) do
        if name ~= "vendor" then
            local provider = LazyProf.PriceProviders and LazyProf.PriceProviders[name]
            if provider and provider:IsAvailable() then
                table.insert(self.providers, provider)
                LazyProf:Debug("pricing", "Price provider enabled: " .. name)
            end
        end
    end

    -- Log vendor availability separately
    local vendor = LazyProf.PriceProviders and LazyProf.PriceProviders.vendor
    if vendor and vendor:IsAvailable() then
        LazyProf:Debug("pricing", "Vendor price provider enabled (checked first)")
    end
end

-- Price of an item and where it came from:
--   price     copper, or nil when nothing prices the item
--   source    "Vendor" | "TSM" | "Auctionator" | "none"
--             ("none": no vendor and no auction price; the item has no price -
--             never a stand-in such as its vendor sell value)
--   detail    TSM: the price source key that answered (DBRecent, DBMarket, ...);
--             Vendor: who knows the merchant price - the addon that recorded
--             it, "seen" (this character saw it at a merchant), "list" (the
--             shipped vendor-reagent list) or "other" (only another
--             character of the account saw it)
--   ageDays   Auctionator: days since it last saw a price for the item
--   old       true when nobody may ask that price any more: Auctionator last
--             saw the item PRICE_STALE_DAYS ago or longer, or TSM knows an
--             average of an item nobody lists now (NotNow). A current price
--             of another source comes before it; alone it is used, and named
--             as what it is
--   timestamp when LazyProf read it (time())

-- The TSM values that are averages over days or realms, not of the last scan.
local TSM_AVERAGE = {
    [Constants.TSM_PRICE_SOURCE.MARKET] = true,
    [Constants.TSM_PRICE_SOURCE.REGION_AVG] = true,
}

-- Is this answer of a market provider a price of the past? (An age that is not
-- known - an Auctionator without that call - is not called old.) An average is
-- one only while TSM knows no listing of the item: the player may have chosen
-- an average as the price source, and it then holds for what can be bought.
local function NotNow(provider, itemId, detail, ageDays)
    if ageDays ~= nil and ageDays >= Constants.PRICE_STALE_DAYS then return true end
    return (TSM_AVERAGE[detail] and provider.MinBuyout and not provider:MinBuyout(itemId)) and true or false
end

function PriceManager:GetPriceInfo(itemId)
    -- Check cache first
    local cached = self.cache[itemId]
    if cached and (time() - cached.timestamp) < Constants.PRICE_CACHE_TTL then
        return cached
    end

    local function record(provider, price, detail, ageDays, old)
        local info = {
            price = price,
            source = provider.name,
            detail = detail,
            ageDays = ageDays,
            old = old or nil,
            timestamp = time(),
        }
        self.cache[itemId] = info
        return info
    end

    -- Vendor prices are authoritative: guaranteed supply at fixed price.
    -- Always check before market prices so AH listings don't override them.
    local vendor = LazyProf.PriceProviders and LazyProf.PriceProviders.vendor
    if vendor then
        local price, detail = vendor:GetPrice(itemId)
        if price and price > 0 then
            return record(vendor, price, detail)
        end
    end

    -- Market providers: a fresh price (a provider that reports its age, see
    -- IsFreshAge) wins at once; otherwise the first in the configured order
    -- that is not old, else the first old one.
    local first, firstOld
    for _, provider in ipairs(self.providers) do
        local price, detail, ageDays = provider:GetPrice(itemId)
        if price and price > 0 then
            if self:IsFreshAge(ageDays) then
                return record(provider, price, detail, ageDays)
            end
            local found = { provider = provider, price = price, detail = detail, ageDays = ageDays }
            if NotNow(provider, itemId, detail, ageDays) then
                firstOld = firstOld or found
            else
                first = first or found
            end
        end
    end
    local best = first or firstOld
    if best then
        return record(best.provider, best.price, best.detail, best.ageDays, best == firstOld)
    end

    -- No vendor and no auction price: the item has no price. Cached like a
    -- price (an auction house visit expires it, a merchant price seen for the
    -- item drops it: Forget), so a thin auction house does not make every
    -- calculation ask every source again for every unpriced item.
    local none = { price = nil, source = "none", timestamp = time() }
    self.cache[itemId] = none
    return none
end

-- Drop what is cached for an item (a price became known elsewhere, such as
-- at a merchant): the next lookup reads the sources again.
function PriceManager:Forget(itemId)
    self.cache[itemId] = nil
    self.marketCache[itemId] = nil
end

-- What the auction addons say an item goes for, or nil: market sources only
-- (a fresh price first, else the first in the configured order that is not
-- old, else Auctionator's old one with its age - never a TSM average of an item
-- nobody lists). Never a vendor buy price, and nil for an item
-- a vendor sells (nobody pays more at auction than the vendor asks). Used for
-- what a crafted item sells for. Kept as long as the reagent prices are, in a
-- cache of its own. Second return: the price's age in days when its source
-- says (Auctionator), else nil.
function PriceManager:MarketPrice(itemId)
    local cached = self.marketCache[itemId]
    if cached and (time() - cached.timestamp) < Constants.PRICE_CACHE_TTL then
        return cached.price or nil, cached.ageDays
    end

    local found, foundAge, old, oldAge
    local vendor = LazyProf.PriceProviders and LazyProf.PriceProviders.vendor
    local vendorPrice = vendor and vendor:GetPrice(itemId)
    if not (vendorPrice and vendorPrice > 0) then
        for _, provider in ipairs(self.providers) do
            local price, detail, ageDays = provider:GetPrice(itemId)
            if price and price > 0 then
                if self:IsFreshAge(ageDays) then
                    found, foundAge = price, ageDays
                    break
                end
                if not NotNow(provider, itemId, detail, ageDays) then
                    if not found then found, foundAge = price, ageDays end
                elseif ageDays and not old then
                    old, oldAge = price, ageDays
                end
            end
        end
    end
    if not found then found, foundAge = old, oldAge end
    self.marketCache[itemId] = { price = found or false, ageDays = foundAge, timestamp = time() }
    return found, foundAge
end

-- A price somebody really charges: a vendor's or an auction addon's. These
-- are the only sources GetPriceInfo gives; "none" (no price) is not one.
function PriceManager.IsRealSource(info)
    local source = info and info.source
    return source == "Vendor" or source == "TSM" or source == "Auctionator"
end

-- The price info the last calculation used: the cached entry whatever its
-- age, so reports match the path's totals; looked up only when not cached.
function PriceManager:PeekPriceInfo(itemId)
    return self.cache[itemId] or self:GetPriceInfo(itemId)
end

-- Get price for an item: price, source (see GetPriceInfo).
function PriceManager:GetPrice(itemId)
    local info = self:GetPriceInfo(itemId)
    return info.price, info.source
end

-- Get prices for multiple items
function PriceManager:GetPrices(itemIds)
    local prices = {}
    for _, itemId in ipairs(itemIds) do
        prices[itemId] = self:GetPrice(itemId)
    end
    return prices
end

-- Which of these items have an old price only (info.old): { [itemId] = true }.
-- The planner puts a recipe that needs one after every recipe priced by what is
-- asked now. Nil when there is none - or when no auction price of the list is
-- current: with every price as old as the next, none is worse than another (the
-- summary still says how old they are).
function PriceManager:OldPrices(itemIds)
    local old, current = nil, false
    for _, itemId in ipairs(itemIds or {}) do
        local info = self:PeekPriceInfo(itemId)
        if info.old then
            old = old or {}
            old[itemId] = true
        elseif info.source == "TSM" or info.source == "Auctionator" then
            current = true
        end
    end
    return current and old or nil
end

-- Forget every price looked up, without a word.
function PriceManager:Reset()
    self.cache = {}
    self.marketCache = {}
end

-- Clear price cache
function PriceManager:ClearCache()
    self:Reset()
    LazyProf:Print("Price cache cleared.")
end

-- True once the player has been at the auction house since login or /reload.
-- Runtime only: a reload also reloads TSM's snapshot, which may be newer.
PriceManager.auctionHouseVisited = false

-- An auction price of this age (days) counts as fresh: seen today, and the
-- auction house was visited this session, so the scan is newer than the TSM
-- snapshot loaded at login. Auctionator only reports whole days, so a scan
-- from this morning alone would not prove that.
function PriceManager:IsFreshAge(ageDays)
    return self.auctionHouseVisited and ageDays ~= nil and ageDays <= Constants.AUCTION_FRESH_DAYS
end

-- The player left the auction house: a scan may just have run. Fresh prices
-- now win (IsFreshAge), and every cached price is expired so the next lookup
-- re-reads the sources. Entries stay in the cache until then: the shopping
-- list, Planning and the price reports read the prices of the last
-- calculation from it.
function PriceManager:OnAuctionHouseVisited()
    self.auctionHouseVisited = true
    for _, info in pairs(self.cache) do
        info.timestamp = 0
    end
    for _, entry in pairs(self.marketCache) do
        entry.timestamp = 0
    end
end

-- Expire every cached "no price" entry (prices stay): the next lookup asks
-- the sources again. Called once, at the first full recalculation after
-- login, so a "none" cached before TSM or Auctionator had their data ready
-- does not hold for the whole cache time. (Neither addon gives a ready
-- signal LazyProf could wait for.)
function PriceManager:ExpireUnpriced()
    for _, info in pairs(self.cache) do
        if info.source == "none" then info.timestamp = 0 end
    end
end

local function IsStale(info)
    return info.source == "Auctionator" and info.ageDays ~= nil
        and info.ageDays >= Constants.PRICE_STALE_DAYS
end

local function DaysText(days)
    if days == 0 then return "seen today" end
    if days == 1 then return "seen 1 day ago" end
    return "seen " .. tostring(days) .. " days ago"
end

-- One price's source as text for tooltips: "TSM DBRecent",
-- "Auctionator, seen 2 days ago", "no price (no auction price)", ...
function PriceManager.DescribeSource(info)
    local source = info and info.source
    if source == "TSM" then
        return "TSM " .. (info.detail or "price") .. (info.old and ", not listed now" or "")
    elseif source == "Auctionator" then
        if info.ageDays then return "Auctionator, " .. DaysText(info.ageDays) end
        return "Auctionator"
    elseif source == "Vendor" then
        if info.detail == "seen" then return "vendor price (seen at a vendor)" end
        if info.detail == "other" then return "vendor price (seen by another character)" end
        if info.detail == "list" then return "vendor price (known vendor item)" end
        if info.detail then return "vendor price (recorded by " .. info.detail .. ")" end
        return "vendor price"
    end
    return "no price (no auction price)"
end

-- Shopping-list tooltip line for one item's price.
function PriceManager.PriceLine(info)
    local each = ""
    if info and info.price then
        each = Utils.FormatMoney(info.price) .. " each, "
    end
    return "Price: " .. each .. PriceManager.DescribeSource(info)
end

-- Every distinct reagent item id of the path's steps, in first-seen order.
function PriceManager:PathReagentIds(path)
    local ids, seen = {}, {}
    for _, step in ipairs(path and path.steps or {}) do
        for _, reagent in ipairs(step.recipe and step.recipe.reagents or {}) do
            if reagent.itemId and not seen[reagent.itemId] then
                seen[reagent.itemId] = true
                ids[#ids + 1] = reagent.itemId
            end
        end
    end
    return ids
end

-- Counts the path's reagent prices by source: total, tsm, auctionator,
-- vendor, unpriced (no vendor and no auction price), made (no price to buy,
-- but the plan makes it: path.madePrices), stale (Auctionator
-- prices PRICE_STALE_DAYS or more old), average (TSM averages of items nobody
-- lists now) and oldestAuctionatorDays. Reads the
-- prices the calculation used.
function PriceManager:PathSummary(path)
    local s = { total = 0, tsm = 0, auctionator = 0, vendor = 0, unpriced = 0, made = 0, stale = 0, average = 0 }
    local madePrices = path and path.madePrices or {}
    for _, itemId in ipairs(self:PathReagentIds(path)) do
        local info = self:PeekPriceInfo(itemId)
        s.total = s.total + 1
        if info.source == "TSM" then
            s.tsm = s.tsm + 1
            if info.old then s.average = s.average + 1 end
        elseif info.source == "Auctionator" then
            s.auctionator = s.auctionator + 1
            if info.ageDays and (not s.oldestAuctionatorDays or info.ageDays > s.oldestAuctionatorDays) then
                s.oldestAuctionatorDays = info.ageDays
            end
            if IsStale(info) then s.stale = s.stale + 1 end
        elseif info.source == "Vendor" then
            s.vendor = s.vendor + 1
        elseif info.source == "none" then
            -- No price to buy it; one the plan makes from priced reagents
            -- (Pathfinder's made prices) is not missing a price.
            if madePrices[itemId] ~= nil then
                s.made = s.made + 1
            else
                s.unpriced = s.unpriced + 1
            end
        end
    end
    return s
end

local function Reagents(n, singular, plural)
    return tostring(n) .. " " .. (n == 1 and singular or plural)
end

-- Tooltip lines for a path summary: { text, r, g, b, kind } each. A
-- breakdown of where the prices came from (kind "breakdown"), then a line for
-- each problem - reagents with no vendor or auction price ("unpriced"),
-- Auctionator prices too old ("stale"), TSM averages of items nobody lists
-- ("average") - each marked `problem = true`, then
-- the /lp diag prices hint ("hint") when there is a problem.
function PriceManager.SummaryLines(s)
    local lines = {}
    if not s or s.total == 0 then return lines end

    local parts = {}
    if s.tsm > 0 then parts[#parts + 1] = "TSM " .. tostring(s.tsm) end
    if s.auctionator > 0 then parts[#parts + 1] = "Auctionator " .. tostring(s.auctionator) end
    if s.vendor > 0 then parts[#parts + 1] = "vendor " .. tostring(s.vendor) end
    if (s.made or 0) > 0 then parts[#parts + 1] = "made " .. tostring(s.made) end
    if s.unpriced > 0 then parts[#parts + 1] = "none " .. tostring(s.unpriced) end
    lines[#lines + 1] = { text = "Prices: " .. table.concat(parts, ", "), r = 0.6, g = 0.6, b = 0.6,
                          kind = "breakdown" }

    local problem = false
    if s.unpriced > 0 then
        problem = true
        lines[#lines + 1] = { text = Reagents(s.unpriced, "reagent has", "reagents have")
            .. " no auction price - scan the auction house.", r = 1, g = 0.5, b = 0, problem = true,
            kind = "unpriced" }
    end
    if s.stale > 0 then
        problem = true
        lines[#lines + 1] = { text = "Auctionator prices up to " .. tostring(s.oldestAuctionatorDays)
            .. " days old - rescan the auction house.", r = 1, g = 0.5, b = 0, problem = true, kind = "stale" }
    end
    if (s.average or 0) > 0 then
        problem = true
        lines[#lines + 1] = { text = Reagents(s.average, "reagent is", "reagents are")
            .. " not listed now: counted at TSM's average - scan the auction house.", r = 1, g = 0.5, b = 0,
            problem = true, kind = "average" }
    end
    if problem then
        lines[#lines + 1] = { text = "/lp diag prices lists every price and its source.", r = 0.5, g = 0.5, b = 0.5,
                              kind = "hint" }
    end
    return lines
end

-- One provider's value for the diagnostic's cross-check columns.
local function ProviderValue(name, itemId)
    local provider = LazyProf.PriceProviders and LazyProf.PriceProviders[name]
    if not provider or not provider:IsAvailable() then return "n/a" end
    local price, detail, ageDays = provider:GetPrice(itemId)
    if not price or price <= 0 then return "-", nil end
    local text = Utils.FormatMoney(price)
    if detail and name == "tsm" then text = text .. " (" .. detail .. ")" end
    if ageDays then text = text .. " (" .. tostring(ageDays) .. "d)" end
    return text, price
end

-- /lp diag prices: a read-only dump of every reagent price in the current path,
-- where it came from, what each price source says about the item, and which
-- candidate route the planner kept
-- (documented in docs/development/TROUBLESHOOTING.md).
function PriceManager:RunDiagnostic(lines)
    local function add(text) lines[#lines + 1] = text end
    -- Each part runs under pcall: a failing price source prints
    -- "SECTION ERROR" and the rest still prints.
    local function section(name, fn)
        local ok, err = pcall(fn)
        if not ok then add("SECTION ERROR: " .. name .. ": " .. tostring(err)) end
    end
    local providers = LazyProf.PriceProviders or {}
    local function available(name)
        local p = providers[name]
        return p ~= nil and p:IsAvailable() and true or false
    end
    local profile = LazyProf.db.profile

    section("sources", function()
        local ageCall = Auctionator and Auctionator.API and Auctionator.API.v1
            and Auctionator.API.v1.GetAuctionAgeByItemID ~= nil or false
        add("diag prices: tsm=" .. tostring(available("tsm")) .. " auctionator=" .. tostring(available("auctionator"))
            .. " auctionatorAge=" .. tostring(ageCall) .. " vendor=" .. tostring(available("vendor"))
            .. " order=" .. table.concat(profile.priceSourcePriority or {}, ",")
            .. " tsmSource=" .. tostring(profile.tsmPriceSource)
            .. " staleAfterDays=" .. tostring(Constants.PRICE_STALE_DAYS))
        add("note: TSM does not tell other addons when its data was synced; the TSM desktop app shows its last sync."
            .. " Auctionator ages are days since it last saw the item.")
    end)

    -- What the planner needs: an auction addon and its data. planning=off
    -- names the notice the window shows instead of a path.
    section("requirement", function()
        local notice = LazyProf.Pathfinder and LazyProf.Pathfinder.lastNotice
        add("requirement: tsm=" .. tostring(available("tsm")) .. " auctionator=" .. tostring(available("auctionator"))
            .. " planning=" .. (notice and ("off (" .. tostring(notice) .. ")") or "on"))
    end)

    local path = LazyProf.Pathfinder and LazyProf.Pathfinder.currentPath
    if not path or not path.steps or (#path.steps == 0 and #(path.gaps or {}) == 0) then
        add("path: no path yet - open a profession window first")
        return
    end

    section("summary", function()
        local s = self:PathSummary(path)
        add("summary: reagents=" .. tostring(s.total) .. " tsm=" .. tostring(s.tsm)
            .. " auctionator=" .. tostring(s.auctionator) .. " vendor=" .. tostring(s.vendor)
            .. " noPrice=" .. tostring(s.unpriced) .. " stale=" .. tostring(s.stale)
            .. " notListed=" .. tostring(s.average)
            .. " oldestAuctionatorDays=" .. tostring(s.oldestAuctionatorDays))
    end)

    -- Which candidate route the planner kept, what each would cost the
    -- player, and how the sale values of the crafts stand.
    section("route", function()
        local route = path.route
        if not route then return end
        local function money(copper)
            return Utils.FormatMoney(math.floor((copper or 0) + 0.5))
        end
        add("route: kept=" .. tostring(route.kept) .. " candidates=" .. tostring(#route.candidates)
            .. (route.ms and string.format(" planned in %.0f ms", route.ms) or "")
            .. (route.keepMargin and (" keep margin=" .. money(route.keepMargin)) or "")
            .. (route.searched and (" search=" .. route.searched) or ""))
        local kept = route.candidates[1]
        for _, candidate in ipairs(route.candidates) do
            if candidate.key == route.kept then kept = candidate end
        end
        for _, candidate in ipairs(route.candidates) do
            local net = candidate.net < 0 and ("gain " .. money(-candidate.net)) or money(candidate.net)
            local line = "candidate " .. tostring(candidate.key) .. ": net=" .. net
                .. " spend=" .. money(candidate.spend) .. " sale=" .. money(candidate.sale)
            if not candidate.eligible then
                line = line .. string.format(" (covers less: leaves %.0f more skill points uncovered)",
                    (candidate.gapLength or 0) - (kept.gapLength or 0))
            end
            add(line)
        end
        local sale = path.sale
        if sale then
            local counted, ranked = 0, 0
            for _ in pairs(sale.values or {}) do counted = counted + 1 end
            for _ in pairs(sale.rank or {}) do ranked = ranked + 1 end
            local loading = sale.loading or 0
            if LazyProf.SaleValue and LazyProf.SaleValue.LoadingCount then
                loading = LazyProf.SaleValue:LoadingCount(sale)
            end
            add("sale values: mode=" .. tostring(sale.mode) .. " counted=" .. tostring(counted)
                .. " ranked=" .. tostring(ranked) .. " loading=" .. tostring(loading))
        end
    end)

    -- Is the data on long cooldowns there, and how many recipes of the
    -- skills planned it keeps out of the plan (obtainable or not).
    section("cooldowns", function()
        local Cooldowns = LazyProf.Cooldowns
        local count, bonus = 0, path.racialBonus or 0
        for _, recipe in ipairs(path.planArgs and path.planArgs.recipes or {}) do
            if (recipe.skillRequired or 0) < (path.targetSkill or 0)
                    and recipe.skillRange and recipe.skillRange.gray + bonus > (path.currentSkill or 0)
                    and Cooldowns:Of(recipe) then
                count = count + 1
            end
        end
        add(string.format("cooldowns: data %s, %d recipe%s left out in range",
            Cooldowns:HasData() and "yes" or "no", count, count == 1 and "" or "s"))
    end)

    -- Stretches the plan does not cover: why, which reagents have no price,
    -- the recipes that could cover the stretch, and what was left out for a
    -- long cooldown (the materials, or a recipe with a cooldown of its own).
    section("gaps", function()
        for _, gap in ipairs(path.gaps or {}) do
            local line = string.format("gap %d-%d %s", math.floor(gap.from or 0), math.floor(gap.to or 0),
                tostring(gap.reason or "no recipe"))
            local items = {}
            for _, item in ipairs(gap.reason ~= "cooldown" and gap.items or {}) do
                items[#items + 1] = tostring(item.itemId) .. " " .. tostring(item.name or ("item:" .. tostring(item.itemId)))
            end
            if #items > 0 then line = line .. ": " .. table.concat(items, ", ") end
            local candidates = {}
            for _, candidate in ipairs(gap.candidates or {}) do
                local recipe = candidate.recipe or {}
                candidates[#candidates + 1] = tostring(recipe.id) .. " " .. tostring(recipe.name or "?")
            end
            if #candidates > 0 then line = line .. " | candidates: " .. table.concat(candidates, ", ") end
            local leftOut, seen = {}, {}
            for _, entry in ipairs(gap.leftOut or {}) do
                local what = entry.itemId and (entry.itemId .. " " .. tostring(entry.name))
                    or ("recipe " .. tostring(entry.recipe.id) .. " " .. tostring(entry.name))
                if not seen[what] then
                    seen[what] = true
                    leftOut[#leftOut + 1] = what
                end
            end
            if #leftOut > 0 then line = line .. " | left out: " .. table.concat(leftOut, ", ") end
            add(line)
        end
    end)

    -- Recipes the plan buys at the auction house: the price and how old it is.
    section("auction recipes", function()
        local seen = {}
        for _, step in ipairs(path.steps) do
            local recipe = step.recipe
            local info = recipe and recipe._sourceInfo
            if info and info.type == "ah" and not seen[recipe.id] then
                seen[recipe.id] = true
                add("recipe " .. tostring(recipe.id) .. " " .. tostring(recipe.name or "?") .. ": "
                    .. (info.price and Utils.FormatMoney(math.floor(info.price + 0.5)) or "-") .. " "
                    .. PriceManager.DescribeSource({ source = info.source, ageDays = info.ageDays }))
            end
        end
    end)

    local ids = self:PathReagentIds(path)
    table.sort(ids)
    for _, itemId in ipairs(ids) do
        section("item " .. tostring(itemId), function()
            local info = self:PeekPriceInfo(itemId)
            local name, _, _, _, _, _, _, _, _, _, sell = LazyProf.Client:GetItemInfo(itemId)
            local tsmText, tsmPrice = ProviderValue("tsm", itemId)
            local aucText, aucPrice = ProviderValue("auctionator", itemId)
            local vendorText, vendorPrice = ProviderValue("vendor", itemId)
            local line = tostring(itemId) .. " " .. (name or ("item:" .. tostring(itemId))) .. ": "
                .. (info.price and Utils.FormatMoney(info.price) or "-") .. " " .. PriceManager.DescribeSource(info)
                .. " | tsm=" .. tsmText .. " auctionator=" .. aucText .. " vendor=" .. vendorText
                .. " sell=" .. ((sell and sell > 0) and Utils.FormatMoney(sell) or "-")
            if PriceManager.Disagree(tsmPrice, aucPrice) then
                line = line .. " DISAGREE"
            end
            if vendorPrice and math.max(tsmPrice or 0, aucPrice or 0) > DISAGREE_RATIO * vendorPrice then
                line = line .. " AH ABOVE VENDOR"
            end
            if IsStale(info) then line = line .. " STALE" end
            add(line)
        end)
    end
end
