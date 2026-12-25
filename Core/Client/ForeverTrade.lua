-- Core/Client/ForeverTrade.lua
-- What the WoW Forever client says of the player's trade, for the history
-- (Modules/History/Recorder.lua): methods added to the LazyProf.Client that
-- Forever.lua made. It only listens: nothing is sent, bought, posted or
-- changed here.
--
--   Client:StartCrafts({ onCast = function(spellId) end,
--                        onResult = function(itemId, units, operationId) end })
--   Client:StartLogout(onLogout)   onLogout() at a logout or reload, while the
--                                  saved variables can still be changed
--
-- Every Start... answers the list of the events it asked for and this client does
-- not know ({}: none): what they would tell is not told, the rest works.
--
-- What is handed over are plain numbers: a value the client keeps secret, or
-- one that is not what its documentation says, is not read further, and the
-- callback it is needed for is not called.
--
-- Facts cite Blizzard's UI source for this client as in Forever.lua (paths
-- under Interface/AddOns/).
local ADDON_NAME, LazyProf = ...

if LazyProf.ClientFamily ~= "forever" then return end

local Client = LazyProf.Client

-- The value when it is a number that may be read, else nil. A secret value is
-- asked about before anything else is done with it.
local function Number(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return type(value) == "number" and value or nil
end

-- A frame that listens to `events`, and those of them the client does not know:
-- registering such a one raises an error. events = { { name, unit | nil }, ... };
-- with a unit the event is asked for that unit alone.
local function Listen(events, onEvent)
    local frame, missing = CreateFrame("Frame"), {}
    for _, event in ipairs(events) do
        local name, unit = event[1], event[2]
        local ok
        if unit then
            ok = pcall(frame.RegisterUnitEvent, frame, name, unit)
        else
            ok = pcall(frame.RegisterEvent, frame, name)
        end
        if not ok then missing[#missing + 1] = name end
    end
    frame:SetScript("OnEvent", onEvent)
    return missing
end

-- Logout ------------------------------------------------------------------------

-- PLAYER_LOGOUT (SystemDocumentation.lua:156-161 in
-- Blizzard_APIDocumentationGenerated) comes at a logout and at a reload, before
-- the saved variables are written: Blizzard's own windows change theirs in it
-- (Blizzard_BattlefieldMap/Mainline/Blizzard_BattlefieldMap.lua:27). AceDB uses
-- it too and may be first: LazyProf's settings can be without their defaults.
function Client:StartLogout(onLogout)
    return Listen({ { "PLAYER_LOGOUT" } }, function() onLogout() end)
end

-- Crafts ------------------------------------------------------------------------

-- The item, units and operation id of a craft result; raises when the table
-- cannot be read (the caller asks under pcall).
local function ReadResult(data)
    if issecretvalue and issecretvalue(data) then return nil end
    return Number(data.itemID), Number(data.quantity), Number(data.operationID)
end

-- The player's finished casts and what his crafts gave.
--   onCast: UNIT_SPELLCAST_SUCCEEDED (unitTarget, castGUID, spellID, castBarID;
--     Blizzard_APIDocumentationGenerated/UnitDocumentation.lua:4845-4857), asked
--     for "player" alone, so another unit token of the same character brings
--     no second one. Every spell he finishes, crafts among them: a recipe's id
--     is the id of its spell. The event is SecretWhenUnitSpellCastRestricted.
--   onResult: TRADE_SKILL_ITEM_CRAFTED_RESULT (one CraftingItemResultData;
--     TradeSkillUIDocumentation.lua:1367-1376, fields
--     TradeSkillUITypesDocumentation.lua:123-147). It names the item, not the
--     recipe. One craft can have several; Blizzard pairs them by operationID,
--     where 0 is none (Blizzard_Professions/
--     Blizzard_ProfessionsCraftingOutputLog.lua:304-329).
-- Verify in game: that the result comes for a craft on this client at all, how
-- long after the cast, and that every craft has an operation id of its own.
function Client:StartCrafts(callbacks)
    return Listen({ { "UNIT_SPELLCAST_SUCCEEDED", "player" }, { "TRADE_SKILL_ITEM_CRAFTED_RESULT" } },
    function(_, event, ...)
        if event == "UNIT_SPELLCAST_SUCCEEDED" then
            local spellId = Number((select(3, ...)))
            if spellId then callbacks.onCast(spellId) end
        else
            local ok, itemId, units, operationId = pcall(ReadResult, (...))
            if ok and itemId and itemId > 0 and units and units > 0 then
                callbacks.onResult(itemId, units, operationId or 0)
            end
        end
    end)
end
