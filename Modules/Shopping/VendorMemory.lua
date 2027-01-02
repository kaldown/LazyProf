-- Modules/Shopping/VendorMemory.lua
-- Vendor prices LazyProf has seen itself. When a merchant window is open,
-- every reagent it sells for gold without a stock limit is remembered with
-- its price per item, account-wide (LazyProfDB.global.vendorPrices).
--
-- A vendor price is a fixed fact of the game, not a market price, so this is
-- not an auction scan: market prices still come only from TSM / Auctionator.
-- It matters most where no shipped vendor list exists and no price addon is
-- installed: without it nothing there is ever known to be a vendor item.
--
-- Not remembered: limited-stock items (the price is real but the supply is
-- not), items priced in something other than gold, and items that are not a
-- reagent of any profession of this client.
--
-- Beside that account-wide memory, the same prices are kept for this
-- character alone (CharStore:Get().vendorPrices): what this character pays,
-- its own reputation discount included. Prices are taken from that one; the
-- account-wide one says that an item is sold by vendors, and its price only
-- where nobody else knows it (Modules/Pricing/Providers/Vendor.lua).
-- Its unit price of a bundle is rounded up (a cost is never shown low), and
-- it also takes the reagents of the saved profit books (ProfitBook:ReagentSet).
-- A visit that changes this record drops the profit judgement
-- (LazyProf:ProfitInputChanged).
local ADDON_NAME, LazyProf = ...

local VendorMemory = {}
LazyProf.VendorMemory = VendorMemory

local reagentSet = nil   -- [itemId] = true for every reagent of the registered professions

local function Reagents()
    if reagentSet then return reagentSet end
    local professions = LazyProf.Professions
    if not (professions and professions.GetAllReagentIds) then return {} end
    local ids = professions:GetAllReagentIds()
    if #ids == 0 then return {} end   -- professions not registered yet: try again later
    reagentSet = {}
    for _, itemId in ipairs(ids) do
        reagentSet[itemId] = true
    end
    return reagentSet
end

local function Store()
    local global = LazyProf.db and LazyProf.db.global
    if not global then return nil end
    global.vendorPrices = global.vendorPrices or {}
    return global.vendorPrices
end

-- Remember what a merchant sells (items: Client:MerchantItems()). Returns the
-- item ids whose price is new or changed, for this character or in the
-- account-wide memory; what the price manager
-- cached for those items is dropped, so the next lookup reads the new price.
function VendorMemory:Record(items)
    local changed = {}
    local store = Store()
    if not store then return changed end
    local reagents = Reagents()
    local book = LazyProf.ProfitBook
    local bookReagents = (book and book.ReagentSet) and book:ReagentSet() or {}
    local charStore = LazyProf.CharStore
    local mine = nil
    if charStore then
        local char = charStore:Get()
        char.vendorPrices = char.vendorPrices or {}
        mine = char.vendorPrices
    end
    local mineChanged = false
    for _, item in ipairs(items or {}) do
        local moved = false
        local unlimited = type(item.stock) == "number" and item.stock < 0
        local forGold = not item.extendedCost and type(item.price) == "number" and item.price > 0
        local bundle = (item.bundle and item.bundle > 0) and item.bundle or 1
        if mine and item.itemId and unlimited and forGold
                and (reagents[item.itemId] or bookReagents[item.itemId]) then
            local paid = math.floor((item.price + bundle - 1) / bundle)
            if mine[item.itemId] ~= paid then mineChanged, moved = true, true end
            mine[item.itemId] = paid
        end
        if item.itemId and reagents[item.itemId] and unlimited and forGold then
            local unitPrice = math.max(1, math.floor(item.price / bundle + 0.5))
            if store[item.itemId] ~= unitPrice then
                store[item.itemId] = unitPrice
                moved = true
            end
            if moved then
                changed[#changed + 1] = item.itemId
                local pm = LazyProf.PriceManager
                if pm and pm.Forget then pm:Forget(item.itemId) end
            end
        end
    end
    -- The profit view reads this character's record: a price that differs
    -- from it drops the profit judgement (once per visit).
    if mineChanged and LazyProf.ProfitInputChanged then
        LazyProf:ProfitInputChanged("vendor price seen")
    end
    return changed
end

-- Remembered price per item (copper), nil when the item was never seen.
function VendorMemory:Get(itemId)
    local store = Store()
    return store and store[itemId] or nil
end

function VendorMemory:Count()
    local n = 0
    for _ in pairs(Store() or {}) do n = n + 1 end
    return n
end
