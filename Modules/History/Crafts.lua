-- Modules/History/Crafts.lua
-- Brings together what the game tells of one craft at two moments: the finished cast,
-- which names the recipe, and the result, which names the item and how many came. Pure:
-- no game call; the caller hands over the time (seconds with a fraction, one clock).
--
--   LazyProf.HistoryCrafts.New() -> log
--   log:Cast(recipe, now)       one finished craft. recipe = { id, output, qmin, ... }: comes
--                               back from Take as it is
--   log:Result(itemId, units, operationId, now)
--                               items that came; ignored without units over 0
--   log:Take(now) -> { { recipe, units, told }, ... }, { { item, units, late }, ... }
--                               the crafts cast more than a second ago, in the order cast,
--                               each given once (math.huge: all of them); and the results
--                               that were not used, each once: those no cast came for in
--                               that time, and the parts that came too late (late = true)
--   log:Waits() -> bool         whether something is left for a later Take
--
-- One cast is one craft, whatever the results do: a result adds units, never a craft.
--   units, told   the units of its result (told = true); without one the recipe's lowest
--                 yield, nil when it has none (told = false)
-- A result belongs to the oldest craft waiting for that item without a result; without
-- such a craft it waits up to a second for its cast. Results of one item with the same
-- operation id other than 0 are parts of one: their units are added up. A part that comes
-- after the others were given, with their craft or as not used, is late: it is given as not
-- used, never put on another craft.
local ADDON_NAME, LazyProf = ...

local Crafts = {}
LazyProf.HistoryCrafts = Crafts

local WINDOW = 1       -- seconds between a cast and its result, either way round
local REMEMBER = 10    -- seconds an operation is known, for parts that come late

local Log = {}
Log.__index = Log

function Crafts.New()
    return setmetatable({
        crafts = {},       -- { recipe, at, result | nil }, in the order cast
        loose = {},        -- results without a craft: { item, units, at, given = bool }
        late = {},         -- parts that came after their result was given
        operations = {},   -- ["operation:item"] = its result, loose, on a craft or given
    }, Log)
end

function Log:Cast(recipe, now)
    local craft = { recipe = recipe, at = now }
    for i, result in ipairs(self.loose) do
        if result.item == recipe.output and now - result.at <= WINDOW then
            craft.result = table.remove(self.loose, i)
            break
        end
    end
    self.crafts[#self.crafts + 1] = craft
end

function Log:Result(itemId, units, operationId, now)
    if not (units and units > 0) then return end
    local operation = operationId and operationId ~= 0 and operationId .. ":" .. itemId
    local known = operation and self.operations[operation]
    if known and known.given then
        self.late[#self.late + 1] = { item = itemId, units = units, late = true }
        return
    elseif known then
        known.units = known.units + units
        return
    end
    local result = { item = itemId, units = units, at = now }
    if operation then self.operations[operation] = result end
    for _, craft in ipairs(self.crafts) do
        if not craft.result and craft.recipe.output == itemId then
            craft.result = result
            return
        end
    end
    self.loose[#self.loose + 1] = result
end

function Log:Take(now)
    local crafts, unused = {}, self.late
    self.late = {}
    while self.crafts[1] and now - self.crafts[1].at > WINDOW do
        local craft = table.remove(self.crafts, 1)
        local result = craft.result
        if result then result.given = true end
        crafts[#crafts + 1] = { recipe = craft.recipe, told = result ~= nil,
                                units = result and result.units or craft.recipe.qmin }
    end
    while self.loose[1] and now - self.loose[1].at > WINDOW do
        local result = table.remove(self.loose, 1)
        result.given = true
        unused[#unused + 1] = result
    end
    for operation, result in pairs(self.operations) do
        if now - result.at > REMEMBER then self.operations[operation] = nil end
    end
    return crafts, unused
end

function Log:Waits()
    return self.crafts[1] ~= nil or self.loose[1] ~= nil or self.late[1] ~= nil
end
