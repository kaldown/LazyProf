-- Core/Config.lua
local ADDON_NAME, LazyProf = ...
local Constants = LazyProf.Constants

-- Default saved variables
LazyProf.defaults = {
    profile = {
        -- Craft for profit: a craft must leave at least minLeave copper; sell to vendor | auction | disenchant
        -- sort: the column the list is ordered by, cost | sale | profit | unsold | ifsold;
        -- reversed (true | nil): the other way round than that column starts
        -- unlearned: recipes not learned are judged and listed as well
        profit = { minLeave = 1000, mode = "vendor", sort = "profit", unlearned = true },
        -- The History tab's list: the column it is ordered by (item | sold | price | back |
        -- earned), and whether the other way round than that column starts
        history = { sort = "earned", reversed = false },
        -- Pathfinding
        strategy = Constants.STRATEGY.CHEAPEST,
        materialResolution = Constants.MATERIAL_RESOLUTION.COST_COMPARE,
        suggestUnlearnedRecipes = true,
        includeGreenRecipes = false,
        includeCurrencyRecipes = false,
        -- "Spare crafts": extra crafts for bad luck, as a percentage of each step
        useMargin = false,
        marginPercent = 15,
        -- What crafted items are counted as selling for (Constants.SALE_MODE)
        saleValueMode = Constants.SALE_MODE.VENDOR,

        -- Display
        displayMode = Constants.DISPLAY_MODE.ARROW_TOOLTIP,
        -- Open the LazyProf window beside the profession window
        openWithProfession = true,
        -- Keep it open when the profession window closes
        stayOpen = false,
        -- Show the window's advanced controls and details ("More options")
        showAdvanced = false,
        -- Which owned stock counts (for the route, every total and the
        -- shopping list). The guild bank is shared, so it stays off.
        includeBankItems = true,
        includeAltCharacters = true,
        includeGuildBank = false,
        -- Side-panel positions the user dragged to: [key] = { point, relPoint, x, y }
        panelPositions = {},
        -- Sizes of resizable panels the user changed: [key] = { width, height }
        panelSizes = {},

        -- Minimap button
        minimap = {
            hide = false,
        },

        -- Pricing
        priceSourcePriority = {
            Constants.PRICE_SOURCE.TSM,
            Constants.PRICE_SOURCE.AUCTIONATOR,
            Constants.PRICE_SOURCE.SCANNER,
        },
        tsmPriceSource = Constants.TSM_PRICE_SOURCE.RECENT, -- Default to current AH prices (outliers removed)

        -- Debug
        debug = false,
        debugCategories = {
            scoring = false,      -- Verbose recipe scoring (VERY noisy)
            pathfinder = true,    -- Path calculation summaries
            ui = false,           -- Window/panel state changes
            professions = false,  -- Profession registration
            pricing = false,      -- Price provider info
            arrow = false,        -- Arrow positioning
        },
    },
    -- Account-wide. characters[guid] holds each character's planner data
    -- (targets, pins, craft choices, last tab): see Core/CharStore.lua.
    global = {
        characters = {},
        -- Vendor prices seen at merchants: [itemId] = copper per item
        -- (Modules/Shopping/VendorMemory.lua)
        vendorPrices = {},
        -- Profession trainers visited and the fees they charged, per client
        -- profile (Modules/Guide/TrainerMemory.lua)
        trainers = {},
        trainerFees = {},
        -- Recipe book of each profession as the client described it
        -- (Modules/Profit/Book.lua)
        profitBooks = {},
        -- What a vendor pays for an item and how it binds, for one game build:
        -- { build, items = { [itemId] = { sell, bind } } } (Modules/Profit/Items.lua)
        profitItems = {},
        -- Prices the player typed for the profit view, per auction house:
        -- [houseKey][itemId] = { price = copper, day = days since 1970 (UTC) }
        -- (Modules/Profit/Prices.lua; the leveling planner never reads them)
        profitYourPrices = {},
        -- When auction prices were last updated, per auction house (server time)
        profitScans = {},
    },
    char = {
        -- Per-character price cache
        priceCache = {},
        -- Cached learned recipes per profession (for planning mode)
        learnedRecipes = {},
    },
}

-- What the player is told after a reset ("Reset All Settings" below and
-- /lp reset, LazyProf:ResetSettings in Core/Init.lua): what went with the
-- settings, and what did not: the history is a save of its own.
local RESET_KEEPS = "Not cleared: the history of what you crafted, bought and sold."
LazyProf.RESET_MESSAGE = "Settings reset to defaults. Also cleared: the vendor prices and trainers LazyProf has seen; "
    .. "every character's targets, chosen recipes, remembered routes, green recipe answers, craft-or-buy choices, and shopping orders; "
    .. "your own auction prices; the recipe lists read for the Profit tab and the recipes hidden there; "
    .. "window positions; the known recipes (read again when you open each profession). " .. RESET_KEEPS

-- The stock options say "Requires: Syndicator" and are greyed out while it
-- is missing. Asked when the options are shown: Syndicator may load after
-- LazyProf.
local function NeedsSyndicator()
    return not LazyProf.Inventory:UsesSyndicator()
end
local function SyndicatorNote()
    if NeedsSyndicator() then
        return "Requires: Syndicator addon installed. Without it only the bags of the " ..
               "character you are playing are counted.\n\n"
    end
    return ""
end

-- AceConfig options table
LazyProf.options = {
    name = "LazyProf",
    handler = LazyProf,
    type = "group",
    args = {
        general = {
            name = "General",
            type = "group",
            order = 1,
            args = {
                strategyHeader = {
                    name = "Pathfinding",
                    type = "header",
                    order = 1,
                },
                materialResolution = {
                    name = "Material Resolution",
                    desc = "How to handle craftable intermediate materials (e.g., smelt ore into bars)",
                    type = "select",
                    order = 4,
                    values = {
                        [Constants.MATERIAL_RESOLUTION.NONE] = "None (buy all materials)",
                        [Constants.MATERIAL_RESOLUTION.COST_COMPARE] = "Cost-compare (craft if cheaper)",
                        [Constants.MATERIAL_RESOLUTION.ALWAYS_CRAFT] = "Always craft (use raw materials)",
                    },
                    disabled = function() return LazyProf.db.profile.strategy ~= Constants.STRATEGY.CHEAPEST end,
                    get = function() return LazyProf.db.profile.materialResolution end,
                    set = function(_, v)
                        LazyProf.db.profile.materialResolution = v
                        LazyProf:Recalculate("setting changed")
                    end,
                },
                materialResolutionNote = {
                    name = "|cFF888888Material resolution is only available with Cheapest strategy.|r",
                    type = "description",
                    order = 5,
                    hidden = function() return LazyProf.db.profile.strategy == Constants.STRATEGY.CHEAPEST end,
                },
                suggestUnlearnedRecipes = {
                    name = "Suggest unlearned recipes",
                    desc = "Include recipes you haven't learned yet in the leveling plan. " ..
                           "The Profit tab has its own button for them.",
                    type = "toggle",
                    order = 3,
                    width = "full",
                    get = function() return LazyProf.db.profile.suggestUnlearnedRecipes end,
                    set = function(_, v)
                        LazyProf.db.profile.suggestUnlearnedRecipes = v
                        LazyProf:Recalculate("setting changed")
                    end,
                },
                saleValueMode = {
                    name = "Count what crafts sell for",
                    desc = "The crafted items are worth something when you sell them. The " ..
                           "Cheapest strategy counts that when it compares recipes whose " ..
                           "reagents all have a real price.\n\n" ..
                           "Sold to a vendor: the vendor's price, which you always get.\n" ..
                           "Sold at auction: the auction price after the 5% cut (never less " ..
                           "than the vendor's price). An auction may not sell.\n" ..
                           "Do not count: costs only.",
                    type = "select",
                    order = 3.2,
                    values = {
                        [Constants.SALE_MODE.VENDOR] = "Sold to a vendor",
                        [Constants.SALE_MODE.AUCTION] = "Sold at auction (after the 5% cut)",
                        [Constants.SALE_MODE.NONE] = "Do not count",
                    },
                    sorting = { Constants.SALE_MODE.VENDOR, Constants.SALE_MODE.AUCTION, Constants.SALE_MODE.NONE },
                    get = function() return LazyProf.db.profile.saleValueMode end,
                    set = function(_, v)
                        LazyProf.db.profile.saleValueMode = v
                        LazyProf:Recalculate("setting changed")
                    end,
                },
                includeCurrencyRecipes = {
                    name = "Include recipes bought with currency (e.g. Merchant's Favor)",
                    desc = "When enabled, recipes sold only for a currency (not gold) are " ..
                           "included in path calculations. Their currency price is shown " ..
                           "but not counted in the gold cost. " ..
                           "Counts for the leveling plan and for the Profit tab.",
                    type = "toggle",
                    order = 3.5,
                    width = "full",
                    get = function() return LazyProf.db.profile.includeCurrencyRecipes end,
                    set = function(_, v)
                        LazyProf.db.profile.includeCurrencyRecipes = v
                        LazyProf:Recalculate("setting changed")
                    end,
                },
                includeGreenRecipes = {
                    name = "Include green recipes",
                    desc = "When enabled, recipes with green difficulty (low skillup " ..
                           "chance) are included in path calculations.\n\n" ..
                           "|cFFFF6666Warning:|r Green skillup rates are unreliable. " ..
                           "There is no proven formula for how WoW calculates green " ..
                           "skillup probability. The displayed percentage may be " ..
                           "significantly higher than the actual in-game rate.\n\n" ..
                           "Enable at your own risk. You may waste gold crafting " ..
                           "items that never give a skillup.\n\n" ..
                           "Example: A green recipe showing 50% chance may in " ..
                           "practice give 0 skillups across 10+ crafts.\n\n" ..
                           "When green recipes would help, LazyProf offers them in its window, " ..
                           "so this can stay off. Where nothing else is left it still " ..
                           "crafts one with a chance of at least 10%, except in place of " ..
                           "a recipe on a long cooldown.",
                    type = "toggle",
                    order = 4,
                    width = "full",
                    get = function() return LazyProf.db.profile.includeGreenRecipes end,
                    set = function(_, v)
                        LazyProf.db.profile.includeGreenRecipes = v
                        LazyProf:Recalculate("setting changed")
                    end,
                },
                marginPercent = {
                    name = "Spare crafts (percent)",
                    desc = "Skill-ups are a matter of chance, so the planned number of crafts " ..
                           "is an average. With \"Spare crafts\" ticked in the LazyProf window " ..
                           "(under More options), every step plans this many percent more " ..
                           "crafts and reagents, rounded up once per step.\n\n" ..
                           "The margin never changes which recipes are chosen.",
                    type = "range",
                    order = 5,
                    min = 5,
                    max = 30,
                    step = 5,
                    get = function() return LazyProf.db.profile.marginPercent end,
                    set = function(_, v)
                        LazyProf.db.profile.marginPercent = v
                        LazyProf:UpdateDisplay()
                    end,
                },
            },
        },
        display = {
            name = "Display",
            type = "group",
            order = 2,
            args = {
                minimapButton = {
                    name = "Show minimap button",
                    desc = "Show the LazyProf minimap button",
                    type = "toggle",
                    order = 0,
                    width = "full",
                    hidden = function() return LazyProf.ClientFamily == "forever" end,
                    get = function() return not LazyProf.db.profile.minimap.hide end,
                    set = function(_, v)
                        LazyProf.db.profile.minimap.hide = not v
                        if v then
                            LazyProf.MinimapButton:Show()
                        else
                            LazyProf.MinimapButton:Hide()
                        end
                    end,
                },
                displayMode = {
                    name = "Arrow Style",
                    desc = "How to display the recommended recipe indicator",
                    type = "select",
                    order = 1,
                    values = {
                        [Constants.DISPLAY_MODE.ARROW_TOOLTIP] = "Arrow + Tooltip",
                        [Constants.DISPLAY_MODE.SIMPLE_ARROW] = "Simple Arrow",
                    },
                    get = function() return LazyProf.db.profile.displayMode end,
                    set = function(_, v)
                        LazyProf.db.profile.displayMode = v
                        LazyProf:UpdateDisplay()
                    end,
                },
                openWithProfession = {
                    name = "Open with the profession window",
                    desc = "Show the LazyProf window (Crafts and Shopping) beside the " ..
                           "profession window whenever you open a profession.\n\n" ..
                           "When off, the arrow still points at the next recipe, and the " ..
                           "window can be opened from the minimap button or /lp browse.",
                    type = "toggle",
                    order = 2,
                    width = "full",
                    get = function() return LazyProf.db.profile.openWithProfession end,
                    set = function(_, v)
                        LazyProf.db.profile.openWithProfession = v
                        LazyProf:UpdateDisplay()
                    end,
                },
                stayOpen = {
                    name = "Keep it open when the profession window closes",
                    desc = "The LazyProf window stays where it is when you close the profession " ..
                           "window, so you can take your list to the auction house, the bank or a " ..
                           "vendor.\n\n" ..
                           "Escape or its own close button closes it. Drag it where you like: it " ..
                           "goes there the next time it stays open. When you open a profession " ..
                           "again it goes back beside the profession window.",
                    type = "toggle",
                    order = 3,
                    width = "full",
                    disabled = function() return not LazyProf.db.profile.openWithProfession end,
                    get = function() return LazyProf.db.profile.stayOpen end,
                    set = function(_, v)
                        LazyProf.db.profile.stayOpen = v
                    end,
                },
                resetPanelPositions = {
                    name = "Reset panel positions",
                    desc = "Move the LazyProf window and its side panels back next to the " ..
                           "profession window, at their default size.\n\n" ..
                           "Same as /lp resetpanels",
                    type = "execute",
                    order = 4.5,
                    func = function()
                        LazyProf.PanelShell:ResetPositions()
                    end,
                },
                shoppingListHeader = {
                    name = "Your stock",
                    type = "header",
                    order = 5,
                },
                includeBankItems = {
                    name = "Include bank items",
                    desc = function()
                        return "When enabled, items in your bank count as owned: the shopping " ..
                               "list shows only what you still need to buy, and the Cheapest " ..
                               "strategy plans the path around them when that is cheaper for you.\n\n" ..
                               "The bank is read from the Syndicator addon, as it was when you " ..
                               "last opened it.\n\n" ..
                               SyndicatorNote() ..
                               "Example: You need 20 Thorium Bars but have 8 in your bank. " ..
                               "The shopping list shows 12 to buy from the AH."
                    end,
                    type = "toggle",
                    order = 6,
                    width = "full",
                    disabled = NeedsSyndicator,
                    get = function() return LazyProf.db.profile.includeBankItems end,
                    set = function(_, v)
                        LazyProf.db.profile.includeBankItems = v
                        LazyProf:Recalculate("setting changed")
                    end,
                },
                includeAltCharacters = {
                    name = "Include alt characters",
                    desc = function()
                        return "When enabled, materials on your other characters count as " ..
                               "owned: they are subtracted from the shopping list, and the " ..
                               "Cheapest strategy plans the path around them when that is " ..
                               "cheaper for you.\n\n" ..
                               "Their bags, banks, mail and AH listings are read from the " ..
                               "Syndicator addon, as it last saw them.\n\n" ..
                               SyndicatorNote() ..
                               "Example: Your alt has 200 Silk Cloth. The shopping list " ..
                               "will show 200 fewer Silk Cloth to buy from the AH.\n\n" ..
                               "Note: You'll need to transfer materials to your crafter " ..
                               "before crafting - the addon just helps you plan."
                    end,
                    type = "toggle",
                    order = 7,
                    width = "full",
                    disabled = NeedsSyndicator,
                    get = function() return LazyProf.db.profile.includeAltCharacters end,
                    set = function(_, v)
                        LazyProf.db.profile.includeAltCharacters = v
                        LazyProf:Recalculate("setting changed")
                    end,
                },
                includeGuildBank = {
                    name = "Include guild bank",
                    desc = "When enabled, materials in your guild bank count as owned: " ..
                           "they are subtracted from the shopping list, and the Cheapest " ..
                           "strategy plans the path around them when that is cheaper for you.\n\n" ..
                           "Requires: Syndicator addon installed.\n\n" ..
                           "Guild bank data is cached from your last visit. Only " ..
                           "tabs you have permission to view are included.\n\n" ..
                           "Example: Your guild bank has 50 Thorium Bars. The " ..
                           "shopping list shows 50 fewer to buy from the AH.\n\n" ..
                           "Note: This is a shared resource - other guild members " ..
                           "may also need these materials.",
                    type = "toggle",
                    order = 8,
                    width = "full",
                    disabled = NeedsSyndicator,
                    get = function() return LazyProf.db.profile.includeGuildBank end,
                    set = function(_, v)
                        LazyProf.db.profile.includeGuildBank = v
                        LazyProf:Recalculate("setting changed")
                    end,
                },
            },
        },
        pricing = {
            name = "Pricing",
            type = "group",
            order = 3,
            args = {
                desc = {
                    name = "Vendor prices are always used first when known: what this character saw at a merchant, else the highest of TSM's and Auctionator's merchant data and the built-in vendor list. An Auctionator price from a scan you made this session (since login or /reload) comes next. Otherwise market sources are checked in order (TSM, then Auctionator).",
                    type = "description",
                    order = 1,
                },
                tsmNotInstalled = {
                    name = function()
                        if Auctionator and Auctionator.API and Auctionator.API.v1 then
                            return "|cFFFFCC00Recommendation:|r Install TradeSkillMaster (TSM) for accurate AH prices. Without TSM, prices may be less accurate or unavailable.\n\n|cFF888888Currently using: Auctionator|r"
                        end
                        return "|cFFFFCC00LazyProf needs Auctionator or TradeSkillMaster (TSM) for prices.|r Without one of them it plans nothing."
                    end,
                    type = "description",
                    order = 1.5,
                    hidden = function() return TSM_API ~= nil end,
                },
                tsmHeader = {
                    name = "TSM Settings",
                    type = "header",
                    order = 2,
                    hidden = function() return not TSM_API end,
                },
                tsmPriceSource = {
                    name = "TSM Price Source",
                    desc = "Which TSM price value to use for calculations",
                    type = "select",
                    order = 3,
                    width = "double",
                    hidden = function() return not TSM_API end,
                    values = {
                        [Constants.TSM_PRICE_SOURCE.MIN_BUYOUT] = "Min Buyout (cheapest listing)",
                        [Constants.TSM_PRICE_SOURCE.RECENT] = "Recent Value (current prices, cleaned)",
                        [Constants.TSM_PRICE_SOURCE.MARKET] = "Market Value (14-day average)",
                        [Constants.TSM_PRICE_SOURCE.REGION_AVG] = "Region Average (cross-realm)",
                    },
                    get = function() return LazyProf.db.profile.tsmPriceSource end,
                    set = function(_, v)
                        LazyProf.db.profile.tsmPriceSource = v
                        if LazyProf.PriceManager then
                            LazyProf.PriceManager:ClearCache()
                        end
                        LazyProf:Recalculate("setting changed")
                    end,
                },
                tsmPriceDesc = {
                    name = "|cFF888888Min Buyout = cheapest single listing on AH\nRecent Value = current prices with outliers removed\nMarket Value = 14-day weighted average on your realm\nRegion Average = average across all realms (stable but may differ from local)|r",
                    type = "description",
                    order = 4,
                    hidden = function() return not TSM_API end,
                },
            },
        },
        debug = {
            name = "Debug",
            type = "group",
            order = 99,
            args = {
                debugMode = {
                    name = "Enable debug messages",
                    type = "toggle",
                    order = 1,
                    width = "full",
                    get = function() return LazyProf.db.profile.debug end,
                    set = function(_, v) LazyProf.db.profile.debug = v end,
                },
                showDebugWindow = {
                    name = "Show Debug Window",
                    desc = "Open the debug log window to view captured messages.\n\n" ..
                           "Same as /lp log",
                    type = "execute",
                    order = 2,
                    hidden = function() return not LazyProf.db.profile.debug end,
                    func = function()
                        LazyProf:ShowDebugLog()
                    end,
                },
                categoriesHeader = {
                    name = "Debug Categories",
                    type = "header",
                    order = 10,
                    hidden = function() return not LazyProf.db.profile.debug end,
                },
                categoriesDesc = {
                    name = "Select which categories to capture. Use /lp log to view and filter logs.",
                    type = "description",
                    order = 11,
                    hidden = function() return not LazyProf.db.profile.debug end,
                },
                catScoring = {
                    name = "Pathfinder Scoring",
                    desc = "Detailed recipe scoring at each skill level.\n\n" ..
                           "WARNING: Very verbose - generates 10+ lines per skill level " ..
                           "during path calculation. Only enable when debugging scoring issues.",
                    type = "toggle",
                    order = 12,
                    hidden = function() return not LazyProf.db.profile.debug end,
                    get = function() return LazyProf.db.profile.debugCategories.scoring end,
                    set = function(_, v) LazyProf.db.profile.debugCategories.scoring = v end,
                },
                catPathfinder = {
                    name = "Pathfinder Core",
                    desc = "Path calculation summaries and results.\n\n" ..
                           "Shows when paths are calculated, total steps, and costs. " ..
                           "Recommended to keep enabled for general debugging.",
                    type = "toggle",
                    order = 13,
                    hidden = function() return not LazyProf.db.profile.debug end,
                    get = function() return LazyProf.db.profile.debugCategories.pathfinder end,
                    set = function(_, v) LazyProf.db.profile.debugCategories.pathfinder = v end,
                },
                catUI = {
                    name = "UI Updates",
                    desc = "LazyProf window and panel state changes.\n\n" ..
                           "Shows when panels update, visibility changes, and frame state. " ..
                           "Useful for debugging display issues.",
                    type = "toggle",
                    order = 14,
                    hidden = function() return not LazyProf.db.profile.debug end,
                    get = function() return LazyProf.db.profile.debugCategories.ui end,
                    set = function(_, v) LazyProf.db.profile.debugCategories.ui = v end,
                },
                catProfessions = {
                    name = "Professions",
                    desc = "Profession registration and detection events.\n\n" ..
                           "Shows when professions are registered from CraftLib data.",
                    type = "toggle",
                    order = 15,
                    hidden = function() return not LazyProf.db.profile.debug end,
                    get = function() return LazyProf.db.profile.debugCategories.professions end,
                    set = function(_, v) LazyProf.db.profile.debugCategories.professions = v end,
                },
                catPricing = {
                    name = "Pricing",
                    desc = "Price provider selection and lookups.\n\n" ..
                           "Shows which price sources are being used (TSM, Auctionator, etc).",
                    type = "toggle",
                    order = 16,
                    hidden = function() return not LazyProf.db.profile.debug end,
                    get = function() return LazyProf.db.profile.debugCategories.pricing end,
                    set = function(_, v) LazyProf.db.profile.debugCategories.pricing = v end,
                },
                catArrow = {
                    name = "Arrow",
                    desc = "Arrow positioning and strategy changes.\n\n" ..
                           "Shows arrow placement and display mode changes.",
                    type = "toggle",
                    order = 17,
                    hidden = function() return not LazyProf.db.profile.debug end,
                    get = function() return LazyProf.db.profile.debugCategories.arrow end,
                    set = function(_, v) LazyProf.db.profile.debugCategories.arrow = v end,
                },
                resetHeader = {
                    name = "",
                    type = "header",
                    order = 90,
                },
                resetDB = {
                    name = "Reset All Settings",
                    desc = "Reset all settings to defaults. This also clears the vendor " ..
                           "prices and trainers LazyProf has seen, every character's " ..
                           "targets, chosen recipes, remembered routes, green recipe answers, craft-or-buy " ..
                           "choices and shopping orders, your own auction prices, the recipe lists read for the Profit tab and the recipes hidden there, " ..
                           "window positions and the known recipes " ..
                           "(read again when you open each profession). " .. RESET_KEEPS .. "\n\n" ..
                           "Same as /lp reset",
                    type = "execute",
                    order = 91,
                    confirm = true,
                    confirmText = "Reset all settings to their defaults? This also clears the vendor " ..
                                  "prices and trainers LazyProf has seen, every character's " ..
                                  "targets, chosen recipes, remembered routes, green recipe answers, craft-or-buy " ..
                                  "choices and shopping orders, your own auction prices, the recipe lists read for the Profit tab and the recipes hidden there, " ..
                                  "window positions and the known recipes " ..
                                  "(read again when you open each profession). " .. RESET_KEEPS,
                    func = function()
                        LazyProf:ResetSettings()
                        LazyProf:Print(LazyProf.RESET_MESSAGE)
                    end,
                },
            },
        },
    },
}

-- The orders of the Profit tab's list (profile.profit.sort).
local PROFIT_SORTS = { cost = true, sale = true, profit = true, unsold = true, ifsold = true }
-- ... and of the History tab's (profile.history.sort).
local HISTORY_SORTS = { item = true, sold = true, price = true, back = true, earned = true }

-- Settings an older version saved under names that are gone. `sv` is the raw
-- saved table (LazyProfDB), which holds only values that differ from the
-- defaults of the version that wrote them.
--   Show milestone breakdown / Show missing materials (both on by default)
--     became "Open with the profession window": off only when both were off,
--     so nobody's window appears or vanishes by itself.
--   The saved spots of the two old panels and the retired "calculate from
--     current skill" setting are dropped.
--   The bags and banks an unreleased build remembered itself (global.stock)
--     are dropped: bank and alt stock come from the Syndicator addon.
--   "Estimate from vendor sell value" (useVendorSellFallback) is dropped: a
--     reagent without a vendor or auction price has no price.
--   The "Profit view" switch (profit.view) is dropped: on WoW Forever the
--     Profit tab is always there.
--   An order of the Profit tab's list that is gone (profit.sort) becomes the
--     order by profit; the "Skip crafts that cost over" amount (profit.maxCost)
--     is dropped.
--   An order of the History tab's list that is not known (history.sort) becomes
--     the order by what was earned.
function LazyProf.MigrateSettings(sv)
    if type(sv) ~= "table" then return end
    if type(sv.global) == "table" then
        sv.global.stock = nil
    end
    -- The Self-Found mode setting is gone: LazyProf does not plan for
    -- Self-Found characters at all.
    if type(sv.char) == "table" then
        for _, char in pairs(sv.char) do
            if type(char) == "table" then
                char.selfFoundMode = nil
            end
        end
    end
    if type(sv.profiles) ~= "table" then return end
    for _, profile in pairs(sv.profiles) do
        if type(profile) == "table" then
            if profile.showMilestonePanel == false and profile.showMissingMaterials == false
                    and profile.openWithProfession == nil then
                profile.openWithProfession = false
            end
            if profile.strategy ~= nil and profile.strategy ~= Constants.STRATEGY.CHEAPEST then
                profile.strategy = Constants.STRATEGY.CHEAPEST
            end
            profile.showMilestonePanel = nil
            profile.showMissingMaterials = nil
            profile.calculateFromCurrentSkill = nil
            profile.useVendorSellFallback = nil
            local profit = profile.profit
            if type(profit) == "table" then
                profit.view = nil
                profit.maxCost = nil
                if profit.sort ~= nil and not PROFIT_SORTS[profit.sort] then profit.sort = "profit" end
            end
            local history = profile.history
            if type(history) == "table" and history.sort ~= nil and not HISTORY_SORTS[history.sort] then
                history.sort = "earned"
            end
            if type(profile.panelPositions) == "table" then
                profile.panelPositions.milestone = nil
                profile.panelPositions.shoppingList = nil
            end
        end
    end
end

-- Register config with Ace
function LazyProf:SetupConfig()
    LibStub("AceConfigRegistry-3.0"):RegisterOptionsTable("LazyProf", self.options)
    LibStub("AceConfigDialog-3.0"):AddToBlizOptions("LazyProf", "LazyProf")
    self.configRegistered = true
end
