-- Modules/Profit/Items.lua
-- What the profit view needs to know of an item besides its price: what a
-- vendor pays for it and how it binds. The client answers only once the
-- item's data has arrived, so answers are kept per game build.
--
--   ProfitItems:BeginRun()       empty the set of items still loading
--   ProfitItems:Facts(itemId)    { sell = copper, bind = n } | nil (loading)
--   ProfitItems:LoadingCount()   how many items of this run are still loading
--   ProfitItems:IsLoading(itemId) whether this run found that item loading
--   ProfitItems:LoadingIds()     those items, as a list (sorted)
--   ProfitItems.Bound(facts)     true when the item cannot be bought at auction
--
-- Saved shape: db.global.profitItems = { build = s, items = { [itemId] = { sell, bind } } }
local ADDON_NAME, LazyProf = ...

local ProfitItems = {}
LazyProf.ProfitItems = ProfitItems

local loading = {}  -- [itemId] = true, for one run

-- bind: 1 on pickup, 4 quest, 7 / 8 / 9 account-bound kinds.
local BOUND = { [1] = true, [4] = true, [7] = true, [8] = true, [9] = true }

-- The saved table, emptied when the game build is not the one it was made for.
local function Store()
    local global = LazyProf.db and LazyProf.db.global
    if not global then return nil end
    local Client = LazyProf.Client
    local build = Client and Client.BuildString and Client:BuildString() or nil
    local saved = global.profitItems
    if type(saved) ~= "table" or saved.build ~= build or type(saved.items) ~= "table" then
        saved = { build = build, items = {} }
        global.profitItems = saved
    end
    return saved
end

function ProfitItems:BeginRun()
    loading = {}
end

function ProfitItems:Facts(itemId)
    local store = Store()
    local kept = store and store.items[itemId]
    if kept then return { sell = kept.sell, bind = kept.bind } end
    local Client = LazyProf.Client
    local facts = Client and Client.ItemFacts and Client:ItemFacts(itemId) or nil
    if not facts then
        loading[itemId] = true
        return nil
    end
    if store then store.items[itemId] = { sell = facts.sell, bind = facts.bind } end
    return { sell = facts.sell, bind = facts.bind }
end

function ProfitItems:LoadingCount()
    local n = 0
    for _ in pairs(loading) do n = n + 1 end
    return n
end

function ProfitItems:IsLoading(itemId)
    return loading[itemId] == true
end

function ProfitItems:LoadingIds()
    local ids = {}
    for itemId in pairs(loading) do ids[#ids + 1] = itemId end
    table.sort(ids)
    return ids
end

function ProfitItems.Bound(facts)
    return facts ~= nil and BOUND[facts.bind] == true
end
