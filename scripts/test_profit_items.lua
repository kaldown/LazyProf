-- scripts/test_profit_items.lua
--
-- Vendor sell value and bind type per item, remembered per game build.
--
-- Run from the addon root:  lua5.1 scripts/test_profit_items.lua

package.path = "./?.lua;" .. package.path
local harness = require("scripts.lib.harness")
local T = require("scripts.lib.check").new()

harness.stubWow({ interface = 16001, camelot = true })
local LazyProf = harness.loadLazyProf({ "Core/Constants.lua", "Core/Utils.lua", "Core/Config.lua",
    "Modules/Profit/Items.lua" })
local Items = LazyProf.ProfitItems

local build, calls, facts = "1.60.1.71037", 0, { [8170] = { sell = 120, bind = 0 } }
LazyProf.Client = {
    BuildString = function() return build end,
    ItemFacts = function(_, id) calls = calls + 1; return facts[id] end,
}
local function reset()
    LazyProf.db.global.profitItems = {}
    calls = 0
    Items:BeginRun()
end

T.section("items", function()
    reset()
    local f = Items:Facts(8170)
    T.check("items: facts from the adapter are remembered", f and f.sell == 120 and f.bind == 0 and calls == 1)
    local again = Items:Facts(8170)
    T.check("items: second call does not ask the adapter", again and again.sell == 120 and calls == 1)

    build = "1.60.1.99999"
    Items:Facts(8170)
    T.check("items: another build forgets them", calls == 2
        and LazyProf.db.global.profitItems.build == "1.60.1.99999")
    build = "1.60.1.71037"

    reset()
    T.check("items: not cached is nil", Items:Facts(5555) == nil)
    T.check("items: not cached is loading and counted", Items:LoadingCount() == 1)
    Items:Facts(5555)
    T.check("items: the same id counts once", Items:LoadingCount() == 1)
    Items:BeginRun()
    T.check("items: BeginRun resets the count", Items:LoadingCount() == 0)

    -- The adapter gives nothing for an item whose data has no sell value.
    reset()
    Items:Facts(6666)
    T.check("items: without a known sell value nothing is saved", LazyProf.db.global.profitItems.items[6666] == nil
        and Items:LoadingCount() == 1)
    facts[6666] = { sell = 40, bind = 0 }
    local late = Items:Facts(6666)
    T.check("items: and it is asked again", late and late.sell == 40 and calls == 2)

    T.check("items: bound kinds", Items.Bound({ bind = 1 }) and Items.Bound({ bind = 4 })
        and Items.Bound({ bind = 7 }) and Items.Bound({ bind = 8 }) and Items.Bound({ bind = 9 })
        and not Items.Bound({ bind = 0 }) and not Items.Bound({ bind = 2 }) and not Items.Bound({ bind = 3 }))
end)

T.finish()
