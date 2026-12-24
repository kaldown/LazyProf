-- scripts/test_profit_hidden.lua
--
-- The recipes a player has hidden from the Profit tab's list: kept per character and
-- profession, a damaged save read without an error, and "Show hidden", which is not saved.
--
-- Run from the addon root:  lua5.1 scripts/test_profit_hidden.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")
local T = require("scripts.lib.check").new()

harness.stubWow({ interface = 16001, camelot = true })
local guid = "Player-1-0000AAAA"
_G.UnitGUID = function(unit) return unit == "player" and guid or nil end

local FILES = { "Core/Constants.lua", "Core/Utils.lua", "Core/Config.lua", "Core/CharStore.lua",
    "Modules/Profit/Hidden.lua" }
local LazyProf = harness.loadLazyProf(FILES)
local H, Store = LazyProf.ProfitHidden, LazyProf.CharStore
local LW, TAILOR = "leatherworking", "tailoring"

local function Text(profKey)
    local ids = {}
    for id, on in pairs(H:Ids(profKey)) do ids[#ids + 1] = id .. (on == true and "" or "?") end
    table.sort(ids)
    return table.concat(ids, ",")
end

T.section("hiding and unhiding", function()
    T.eq("nothing at first", Text(LW), "")
    T.eq("hidden", tostring(H:Set(LW, 10, true)) .. tostring(H:Set(LW, 20, true)), "truetrue")
    T.eq("both", Text(LW), "10,20")
    T.eq("another profession has its own", Text(TAILOR), "")
    T.check("hidden again: no harm", H:Set(LW, 10, true))
    T.eq("still both", Text(LW), "10,20")
    H:Set(LW, 10, false)
    T.eq("unhidden", Text(LW), "20")
    H:Ids(LW)[99] = true
    T.eq("what is handed out is a copy", Text(LW), "20")
    guid = "Player-1-0000BBBB"
    T.eq("another character has its own", Text(LW), "")
    guid = "Player-1-0000AAAA"
    T.eq("and this one kept its own", Text(LW), "20")
    H:Set(LW, 20, false)
    T.eq("none left: nothing stays in the save", Store:Profession(LW).hiddenRecipes, nil)
end)

T.section("what is no recipe id is refused", function()
    for _, id in ipairs({ "10", 0, -1, 1.5, 2 ^ 40, false }) do
        T.eq("refused: " .. tostring(id), H:Set(LW, id, true), false)
    end
    T.eq("refused: nil", H:Set(LW, nil, true), false)
    T.eq("nothing hidden by it", Text(LW), "")
end)

T.section("a damaged save", function()
    for _, saved in ipairs({ "x", 5, true }) do
        Store:Profession(LW).hiddenRecipes = saved
        T.eq("reads as nothing hidden: " .. tostring(saved), Text(LW), "")
    end
    Store:Profession(LW).hiddenRecipes = { [10] = true, [11] = 1, [12] = false, x = true, [1.5] = true }
    T.eq("only whole entries count", Text(LW), "10")
    H:Set(LW, 20, true)
    T.eq("the next change keeps them", Text(LW), "10,20")
end)

T.section("Show hidden", function()
    T.eq("off at first", H:Shown(LW), false)
    H:Show(LW, true)
    T.eq("on", H:Shown(LW), true)
    T.eq("for that profession only", H:Shown(TAILOR), false)
    local again = harness.loadLazyProf(FILES)
    again.db = LazyProf.db
    T.eq("off after a reload", again.ProfitHidden:Shown(LW), false)
    H:Show(LW, false)
    T.eq("off", H:Shown(LW), false)
end)

T.section("a reset says it", function()
    local reset = LazyProf.options.args.debug.args.resetDB
    for name, text in pairs({ message = LazyProf.RESET_MESSAGE, question = reset.confirmText, tooltip = reset.desc }) do
        T.check(name, text:find("the recipes hidden there", 1, true), text)
    end
end)

T.finish()
