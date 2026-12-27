-- Modules/Profit/Order.lua
-- The shopping order: the recipes taken from the Profit tab to the Shopping tab, how
-- many crafts of each, and the plan each was added with, whose max prices stand still
-- until the player takes new ones. One per character and profession, saved in
-- CharStore:Profession(profKey).profitOrder. Reads the character store and the server's
-- time through the client adapter; no game function of its own.
--
--   O:Get(profKey) -> order                     never nil
--   O:Find(profKey, id) -> pick, index | nil    the pick of a recipe
--   O:Count(profKey) -> number of picks
--   O:Left(profKey) -> number of picks with crafts left (n over 0)
--   O:Add(profKey, { id, name, n, mode, plan }, shownWays) -> bool
--                       at the end, with the time of now, with the entries of shownWays for
--                       its own reagents as its ways, and nothing made yet. False (nothing
--                       changed) when the recipe is there already, there is no craft to do
--                       or the pick could not be read back.
--   O:SetCount(profKey, id, n) -> bool          crafts left: whole, 1 to 9999; the max
--                       prices and what was made stay
--   O:CountCraft(id) -> profKey, pick | nil     one craft of recipe id was finished: one less
--                       to do (never under 0), one more made. Looks through the orders of all
--                       professions of this character; the pick as it is after it. In none
--                       of them: nil, and nothing is written.
--   O:Update(profKey, id, plan, mode) -> bool   new figures, new time; same number and place
--   O:Remove(profKey, id) -> bool
--   O:SetWay(profKey, id, itemId, way) -> bool  "buy" | "make" for an own reagent of recipe id
--
-- order = { version = 1, picks = { pick, ... } }
-- pick  = { id = recipe id, name, n = crafts left, made = crafts counted,
--           mode = "vendor" | "auction" | "disenchant" (how it is sold, when added or updated),
--           at = server time of that (0: not known), plan }
--   made: 0 when none was counted, or the save does not say so in a whole number. n is 0
--   only for a finished pick, one with made over 0; it stays in the order until removed.
--   plan: as LazyProf.ProfitPlan.Build made it (Modules/Profit/Plan.lua). `picks` and
--   go into the functions of that module as they are.
--   ways = { [itemId] = "buy" | "make" }: how this recipe gets its own reagents; another one
--   of the order may get the same item the other way. (A save with one `ways` for the whole
--   order: each pick takes its own reagents' ways from it.)
--
-- What a caller gets is a copy, and what it hands over is copied: it may change either
-- (add a `sale` to a pick for P.Sum) and the save stays as it is. Only the functions here
-- change an order. Every call checks and copies the whole order, so a redraw takes it
-- once with Get and does not ask Find for each row of a list.
--
-- A save is not trusted: an order of another version or shape reads as empty; a pick that
-- is damaged, or whose plan is another recipe's or not one the functions of ProfitPlan
-- can walk (makes nested deeper than the engine goes, an absurd yield), reads as absent,
-- and so does a second pick of one recipe. Entries missing between the picks take no
-- other pick with them. Reading writes nothing; what read as absent is
-- gone from the save after the next change.
local ADDON_NAME, LazyProf = ...

local O = {}
LazyProf.ProfitOrder = O

local VERSION = 1
local MAX_CRAFTS = 9999
local MAX_YIELD = 10000   -- items one craft gives; far above any recipe of the game
local MODES = { vendor = true, auction = true, disenchant = true }
local WAYS = { buy = true, make = true }

---------------------------------------------------------------------------
-- What can be read
---------------------------------------------------------------------------
local function IsWhole(value, highest)
    return type(value) == "number" and value >= 1 and value <= highest and value == math.floor(value)
end

local function IsId(value) return IsWhole(value, 2 ^ 31) end
local function IsUnits(value) return IsWhole(value, 2 ^ 31) end
local function IsCopper(value) return IsWhole(value, 2 ^ 53) end   -- more than the richest hold

-- Whether every entry of `list` passes (`extra` goes to `passes` as well), and nothing
-- but a list is in it.
local function IsListOf(list, passes, extra)
    if type(list) ~= "table" then return false end
    local count = 0
    for _ in pairs(list) do count = count + 1 end
    for i = 1, count do
        if not passes(list[i], extra) then return false end
    end
    return true
end

local function IsText(value) return type(value) == "string" end

local IsNode

-- `depth`: how many makes may still be nested from here down, this one included.
local function IsMake(make, depth)
    return type(make) == "table" and depth >= 1 and IsId(make.id) and IsWhole(make.q, MAX_YIELD)
        and (make.needs == nil or IsListOf(make.needs, IsText)) and IsListOf(make.parts, IsNode, depth - 1)
end

IsNode = function(node, depth)
    if type(node) ~= "table" or not (IsId(node.item) and IsUnits(node.n)) then return false end
    if node.max ~= nil and not IsCopper(node.max) then return false end
    if node.offer ~= nil and type(node.offer) ~= "table" then return false end
    if node.make ~= nil then return IsMake(node.make, depth) end
    return node.way ~= "make" and not (node.offer and node.offer.make)
end

-- Whether this is a plan of recipe `id`.
local function IsPlan(plan, id)
    local engine = LazyProf.ProfitEngine
    return type(plan) == "table" and plan.id == id
        and IsListOf(plan.nodes, IsNode, engine and engine.MAX_DEPTH or 3)
end

-- Crafts counted of a pick; a save of before, or a damaged number, says none.
local function MadeOf(pick)
    return IsUnits(pick.made) and pick.made or 0
end

local function IsPick(pick)
    return type(pick) == "table" and IsId(pick.id)
        and (IsWhole(pick.n, MAX_CRAFTS) or pick.n == 0 and MadeOf(pick) > 0)
        and MODES[pick.mode] ~= nil and IsPlan(pick.plan, pick.id)
end

---------------------------------------------------------------------------
-- Reading and writing
---------------------------------------------------------------------------
local function CopyPick(pick)
    return {
        id = pick.id,
        name = IsText(pick.name) and pick.name or "Recipe " .. pick.id,
        n = pick.n,
        made = MadeOf(pick),
        mode = pick.mode,
        at = type(pick.at) == "number" and pick.at or 0,
        plan = LazyProf.Utils.DeepCopy(pick.plan),
    }
end

-- Of `ways` those of the pick's own reagents.
local function OwnWays(pick, ways)
    local own = {}
    for _, node in ipairs(type(ways) == "table" and pick.plan.nodes or {}) do
        if WAYS[ways[node.item]] then own[node.item] = ways[node.item] end
    end
    return own
end

local function IndexOf(order, id)
    for i, pick in ipairs(order.picks) do
        if pick.id == id then return i end
    end
end

-- The entries under numeric keys, in the order of the keys; missing ones are skipped.
local function Entries(list)
    local keys, entries = {}, {}
    for key in pairs(list) do
        if type(key) == "number" then keys[#keys + 1] = key end
    end
    table.sort(keys)
    for i, key in ipairs(keys) do entries[i] = list[key] end
    return entries
end

function O:Get(profKey)
    local order = { version = VERSION, picks = {} }
    local saved = LazyProf.CharStore:Profession(profKey).profitOrder
    if type(saved) ~= "table" or saved.version ~= VERSION or type(saved.picks) ~= "table" then return order end
    for _, pick in ipairs(Entries(saved.picks)) do
        if IsPick(pick) and not IndexOf(order, pick.id) then
            local copy = CopyPick(pick)
            copy.ways = OwnWays(copy, pick.ways or saved.ways)
            order.picks[#order.picks + 1] = copy
        end
    end
    return order
end

-- `order` comes from Get and is not handed out, so the save can take it as it is.
local function Save(profKey, order)
    LazyProf.CharStore:Profession(profKey).profitOrder = order
    return true
end

function O:Find(profKey, id)
    local order = self:Get(profKey)
    local index = IndexOf(order, id)
    if index then return order.picks[index], index end
end

function O:Count(profKey)
    return #self:Get(profKey).picks
end

function O:Left(profKey)
    local left = 0
    for _, pick in ipairs(self:Get(profKey).picks) do
        if pick.n > 0 then left = left + 1 end
    end
    return left
end

---------------------------------------------------------------------------
-- Changing
---------------------------------------------------------------------------
function O:Add(profKey, pick, shownWays)
    if not IsPick(pick) or pick.n == 0 then return false end
    local order = self:Get(profKey)
    if IndexOf(order, pick.id) then return false end
    local added = CopyPick(pick)
    added.made, added.at, added.ways = 0, LazyProf.Client:Now(), OwnWays(added, shownWays)
    order.picks[#order.picks + 1] = added
    return Save(profKey, order)
end

function O:SetCount(profKey, id, n)
    if not IsWhole(n, MAX_CRAFTS) then return false end
    local order = self:Get(profKey)
    local index = IndexOf(order, id)
    if not index then return false end
    order.picks[index].n = n
    return Save(profKey, order)
end

function O:CountCraft(id)
    for profKey, record in pairs(LazyProf.CharStore:Get().professions) do
        if record.profitOrder then
            local order = self:Get(profKey)
            local index = IndexOf(order, id)
            if index then
                local pick = order.picks[index]
                pick.n, pick.made = math.max(0, pick.n - 1), pick.made + 1
                Save(profKey, order)
                return profKey, LazyProf.Utils.DeepCopy(pick)
            end
        end
    end
end

function O:Update(profKey, id, plan, mode)
    if not (IsPlan(plan, id) and MODES[mode]) then return false end
    local order = self:Get(profKey)
    local index = IndexOf(order, id)
    if not index then return false end
    local pick = order.picks[index]
    local ways = LazyProf.ProfitPlan.KeptWays(pick.plan, plan, pick.ways)
    pick.plan, pick.mode, pick.at = LazyProf.Utils.DeepCopy(plan), mode, LazyProf.Client:Now()
    pick.ways = OwnWays(pick, ways)
    return Save(profKey, order)
end

function O:Remove(profKey, id)
    local order = self:Get(profKey)
    local index = IndexOf(order, id)
    if not index then return false end
    table.remove(order.picks, index)
    return Save(profKey, order)
end

function O:SetWay(profKey, id, itemId, way)
    if not WAYS[way] then return false end
    local order = self:Get(profKey)
    local index = IndexOf(order, id)
    local pick = index and order.picks[index]
    if not (pick and OwnWays(pick, { [itemId] = way })[itemId]) then return false end
    pick.ways[itemId] = way
    return Save(profKey, order)
end
