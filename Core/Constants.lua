-- Core/Constants.lua
local ADDON_NAME, LazyProf = ...

LazyProf.Constants = {
    -- Recipe source types
    SOURCE_TYPE = {
        TRAINER = "trainer",
        VENDOR = "vendor",
        DROP = "drop",
        REPUTATION = "reputation",
        QUEST = "quest",
    },

    -- Price source names
    PRICE_SOURCE = {
        TSM = "tsm",
        AUCTIONATOR = "auctionator",
        SCANNER = "scanner",
        VENDOR = "vendor",
    },

    -- Lowest skill-up chance at which a green recipe may bridge a skill range
    -- where no orange/yellow recipe can be chosen (green recipes excluded by
    -- the setting). Below it the remaining range is reported as a gap.
    BRIDGE_MIN_CHANCE = 0.10,

    -- TSM price source options
    TSM_PRICE_SOURCE = {
        MIN_BUYOUT = "DBMinBuyout",       -- Current minimum buyout (what you can buy NOW)
        RECENT = "DBRecent",              -- Latest snapshot value (current prices, outliers removed)
        MARKET = "DBMarket",              -- Realm market value (14-day weighted average)
        REGION_AVG = "DBRegionMarketAvg", -- Regional average (manipulation resistant, but may differ from local)
    },

    -- Display modes
    DISPLAY_MODE = {
        ARROW_TOOLTIP = "arrowWithTooltip",
        SIMPLE_ARROW = "simpleArrow",
    },

    -- Pathfinding strategies
    STRATEGY = {
        CHEAPEST = "cheapest",
        FASTEST = "fastest",
    },

    -- Material resolution modes (for Cheapest strategy)
    MATERIAL_RESOLUTION = {
        NONE = "none",           -- Buy all materials from AH
        COST_COMPARE = "cost",   -- Craft intermediates if cheaper
        ALWAYS_CRAFT = "craft",  -- Always use raw materials
    },

    -- What a crafted item is counted as selling for
    SALE_MODE = {
        VENDOR = "vendor",    -- sold to a vendor (always possible)
        AUCTION = "auction",  -- sold at auction, after the cut; never below the vendor value
        NONE = "none",        -- not counted
    },
    -- The auction house keeps this share of a sale
    AUCTION_CUT = 0.05,
    -- A crafted item whose data has not arrived counts as "still loading"
    -- for this many seconds after it was first asked for, then as worth nothing
    SALE_LOADING_TIMEOUT = 20,

    -- Cache TTL in seconds
    PRICE_CACHE_TTL = 300,        -- 5 minutes
    -- An Auctionator price last seen this many days ago or more counts as stale
    -- (Auctionator reports whole days). TSM does not report the age of its data.
    PRICE_STALE_DAYS = 3,
    -- An auction price seen this many days ago or less (0 = a scan made today)
    -- is used before the configured price-source order: it is newer than the
    -- TSM snapshot, which only reaches the game at login or /reload.
    AUCTION_FRESH_DAYS = 0,

    -- What a recipe source's `certainty` proves: true = the recipe can be had on
    -- WoW Forever; "notClassic" = only when the source is not also marked
    -- `classic` (then it may be the old Classic record carried over). Any other
    -- certainty, or none, proves nothing.
    PROFIT_PROOF = {
        INGAME = true,
        GUIDE = true,
        MANUAL = true,
        WIKI = "notClassic",
    },
    -- Milliseconds of a frame the Profit tab takes for judging recipes that are not learned
    PROFIT_SLICE_MS = 8,

    -- Profession IDs (spell IDs for TBC)
    PROFESSION_IDS = {
        FIRST_AID = 3273,
    },

    -- Profession skill-line ids -> profession keys (CraftLib's profession table
    -- carries spell ids, not skill lines). Used by the WoW Forever client
    -- adapter, which identifies the open profession by its skill line.
    SKILL_LINE_PROFESSION = {
        [129] = "firstAid",
        [164] = "blacksmithing",
        [165] = "leatherworking",
        [171] = "alchemy",
        [185] = "cooking",
        [186] = "mining",
        [197] = "tailoring",
        [202] = "engineering",
        [333] = "enchanting",
    },

    -- Profession display info for browser
    PROFESSIONS = {
        alchemy = {
            name = "Alchemy",
            icon = "Interface\\Icons\\Trade_Alchemy",
        },
        blacksmithing = {
            name = "Blacksmithing",
            icon = "Interface\\Icons\\Trade_BlackSmithing",
        },
        cooking = {
            name = "Cooking",
            icon = "Interface\\Icons\\INV_Misc_Food_15",
        },
        enchanting = {
            name = "Enchanting",
            icon = "Interface\\Icons\\Trade_Engraving",
        },
        engineering = {
            name = "Engineering",
            icon = "Interface\\Icons\\Trade_Engineering",
        },
        firstAid = {
            name = "First Aid",
            icon = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
        },
        jewelcrafting = {
            name = "Jewelcrafting",
            icon = "Interface\\Icons\\INV_Misc_Gem_01",
        },
        leatherworking = {
            name = "Leatherworking",
            icon = "Interface\\Icons\\Trade_LeatherWorking",
        },
        mining = {
            name = "Mining",
            icon = "Interface\\Icons\\Trade_Mining",
        },
        tailoring = {
            name = "Tailoring",
            icon = "Interface\\Icons\\Trade_Tailoring",
        },
    },

    -- The history. How long a mail of the auction house lies in the mailbox, and how long after a
    -- sale its mail is dated, in seconds; while either is nil no moment is worked out from a mail.
    -- Seen in game 2026-12-26: 38 mails of expired auctions, dated 3 to 20 seconds after the time
    -- was over; a sale's mail is dated at the sale (listed 13:57:19, dated 13:58:05), though its
    -- money can be taken only an hour later.
    HISTORY_MAIL_LIFE = 30 * 24 * 3600,
    HISTORY_MONEY_DELAY = 0,
    -- How far, in seconds, a moment may be off when an end is held against an auction.
    HISTORY_RETURN_SLACK = 900,
    -- How many steps the searches for all ways to tie ends to auctions may take, all those of one
    -- character's auctions of an item together.
    HISTORY_JOINT_STEPS = 20000,
}
