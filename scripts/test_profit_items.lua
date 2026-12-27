-- scripts/test_profit_items.lua
--
-- Vendor sell value, bind type, quality, item level and class per item, remembered per
-- game build.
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

    -- All five facts, from the adapter and from the save.
    reset()
    facts[8347] = { sell = 11601, bind = 2, quality = 3, level = 45, class = 4 }
    local function five(f)
        return f and table.concat({ f.sell, f.bind, f.quality, f.level, f.class }, " ")
    end
    T.eq("items: all five facts", five(Items:Facts(8347)), "11601 2 3 45 4")
    T.eq("items: all five from the save", five(Items:Facts(8347)), "11601 2 3 45 4")
    T.eq("items: asked once for them", calls, 1)

    -- An entry saved before quality, level and class were kept.
    reset()
    LazyProf.db.global.profitItems = { build = build, items = { [8347] = { sell = 11601, bind = 2 },
        [5555] = { sell = 7, bind = 0 } } }
    T.eq("items: an entry of before is read again", five(Items:Facts(8347)), "11601 2 3 45 4")
    Items:Facts(8347)
    T.eq("items: and then not any more", calls, 1)
    T.check("items: an entry of before still loading", Items:Facts(5555) == nil and Items:IsLoading(5555))

    -- What the client leaves out is kept as -1: asked once, not forever.
    reset()
    T.eq("items: left out by the client", five(Items:Facts(8170)), "120 0 -1 -1 -1")
    T.eq("items: left out, from the save", five(Items:Facts(8170)), "120 0 -1 -1 -1")
    T.check("items: left out, asked once", calls == 1 and Items:LoadingCount() == 0)

    T.check("items: bound kinds", Items.Bound({ bind = 1 }) and Items.Bound({ bind = 4 })
        and Items.Bound({ bind = 7 }) and Items.Bound({ bind = 8 }) and Items.Bound({ bind = 9 })
        and not Items.Bound({ bind = 0 }) and not Items.Bound({ bind = 2 }) and not Items.Bound({ bind = 3 }))
end)

T.finish()
