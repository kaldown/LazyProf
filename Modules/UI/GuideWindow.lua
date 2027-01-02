-- Modules/UI/GuideWindow.lua
-- The LazyProf window: one framed window with two tabs, Crafts and Shopping,
-- (and Profit and History, see below) under a shared header that answers how far (the target: a number box and a
-- slider from the real skill to the last cap) and what it costs (three boxes
-- that read as one sum: You spend - Back from selling = Net cost).
-- Everything else in the header - spare crafts, what crafts are
-- counted as selling for, where prices come from, the recipe search, "Hide
-- what I have" - is behind the "More options" switch.
--
-- There is one window. It has three modes:
--   live      docked beside the open profession window, showing its path
--   planning  undocked, for any profession picked from the minimap button, the
--             addon compartment or /lp browse; a profession dropdown and, with
--             More options, for a profession the character has, a "plan from
--             skill 1" what-if appear in the header
--   history   undocked, the History tab alone, without a profession or a plan
--             (OpenHistory with the window closed: /lp history, the profession list)
-- A profession window that opens docks the window and shows that profession;
-- when it closes the window goes back to the planning view it had, or hides -
-- or, with the setting "Keep it open when the profession window closes"
-- (profile.stayOpen), stays as it is: the live view becomes a planning view of
-- that profession with the path in hand, at the same place and size (`kept`).
-- Planning opened while a profession window is open stays until it is closed.
-- Escape closes the window in every state, together with the client's own.
--
-- The header is a stack of blocks, placed top down by Layout() from what is
-- shown, so the list starts under whatever is there:
--   optionsFrame  More options: one bordered frame of labelled rows (spare
--               crafts, selling, the what-if, the recipe search, "Hide what I
--               have"), the price line last
--   planRow     planning: the profession dropdown
--   targetRow   "Level to", the number box, the low end, the slider and the
--               high end, on one row
--   costBlock   "What it costs" over the cost's boxes and their footnotes
--               (Views.CostBoxes)
--   nextBlock   Crafts tab: the line that says what to do before crafting
--               (Views.NextStep), in a framed box, with a "Shopping list"
--               button when there is something to fetch or buy
--   profitHead  Profit tab, while the profit state has a list: its controls
--               in the status line's place (the window's status is hidden on
--               that tab) and the titles over the list's columns; the chosen
--               recipe (profitPanel) stands under the list
--               (Modules/UI/ProfitTab.lua)
--   historyHead History tab: two framed blocks, one from the status line's
--               place with the sums of all sales, one round the list with its
--               heading, search box and titles; the chosen item's block
--               (historyPanel) under them (Modules/UI/HistoryTab.lua)
--   orderSwitch Shopping tab below the cap, while the profit order has
--               recipes: "Leveling" / "Profit order", first of all blocks
--   orderHead   Shopping tab showing the profit order: its three sums
--               (Modules/UI/OrderTab.lua)
--   listTitle   the title over the list (Views.ListTitle) with a rule under
--               it; hidden while there is none
-- The list itself sits in a dark box (listBox) a little larger than it; not on
-- the History tab, whose own block stands round it.
--
-- The path is never planned again while the slider's handle is moved: moving
-- only rewrites the number in the box, letting go commits once.
--
-- This file only places widgets and passes clicks on. What each tab shows is
-- built as plain data by Modules/Guide/Views.lua from the stages of the path
-- (Modules/Guide/Stages.lua) and drawn by Widgets/RowList.lua. Position,
-- closed state and combat hide/restore belong to Widgets/PanelShell.lua.
-- The Profit tab (WoW Forever, always; a profession the character has): below the profession's cap the tabs are Crafts,
-- Shopping, Profit; at the cap Profit, Shopping (leveling is over). The cap is
-- read from the character's skill against the profession's last milestone,
-- never from the path (a notice has none). The leveling top - target row,
-- cost, the line before the list, the More options switch and frame - is not
-- shown on Profit, nor on Shopping at the cap. ShownTabs says which tabs show;
-- Render applies it and moves a tab that is not shown to one that is.
-- The History tab (WoW Forever, always, last) belongs to no profession: it is
-- shown without the leveling top, and in the mode of its own it is the only tab.
-- The Shopping tab shows one of two lists (ApplyOrder): the leveling path's,
-- or the shopping order put together on the Profit tab. At the cap always the
-- order; below it the one chosen (shoppingView) while the order has recipes.
-- The tab's label carries the number of recipes with crafts left to do.
-- The Other recipes panel beside the window (Modules/UI/OtherRecipes.lua)
-- is told of every view drawn (it follows its run, or closes) and closes
-- when the window closes or takes another profession's path.
local ADDON_NAME, LazyProf = ...
local Utils = LazyProf.Utils
local SALE_MODE = LazyProf.Constants.SALE_MODE

local GuideWindow = {}
LazyProf.GuideWindow = GuideWindow

-- (The minimum is the default: a size saved smaller by an older build is
-- raised to it, and the layout has one narrowest case to hold.)
local DEFAULT_WIDTH = 560
local MIN_WIDTH, MAX_WIDTH = 460, 640
-- (With every block of the header shown - planning with More options and
-- "Plan from skill 1", the line before the list, the cost's three boxes and
-- a footnote - about 465 of the height is header; the minimum leaves the
-- list room for two closed steps, planning opens with room for three.)
local MIN_HEIGHT, MAX_HEIGHT = 660, 900
local PLANNING_HEIGHT = 740

-- Header geometry. The window's content keeps MARGIN from its left and right
-- edges; the status line sits under the title and the blocks start below it.
local MARGIN = 12
local STATUS_CENTER = 38          -- the status line and the options switch share this centre line
local HEADER_TOP = 52
-- More options: a frame of rows, a label and a control on each.
local OPTIONS_PAD_X, OPTIONS_PAD_Y = 8, 6   -- inside the frame
local OPTIONS_ROW = 26            -- one row
local OPTIONS_LABEL_WIDTH = 118   -- the label column
local OPTIONS_PRICE_LINE = 14     -- the price line under the rows
local OPTIONS_DROPDOWN_WIDTH = 110
local OPTIONS_DROPDOWN_SHIFT = 16 -- the menu button's art reaches this far left of its frame
-- (Shown to the tests, which check a text against its room.)
GuideWindow.OPTIONS_METRICS = { margin = MARGIN, padX = OPTIONS_PAD_X, labelWidth = OPTIONS_LABEL_WIDTH }
local PLAN_ROW_HEIGHT = 30
local LEVEL_HEIGHT = 34           -- "Level to", the box, the low end, the slider, the high end
local LEVEL_LABEL_GAP = 12        -- between "Level to" and the box (the box's art reaches left of it)
local LEVEL_GAP = 8               -- between the box, the two ends and the slider
-- What it costs: the title line, then the boxes on one row, then footnotes.
local COST_ROW_TOP = 26           -- the boxes' top in the block, under the title line
local COST_BOTTOM = 4             -- under the block's last line
-- The line before the list: a framed text (and a button), as tall as its text.
local NEXT_TOP = 4                -- above the box, in the block
local NEXT_BOTTOM = 2             -- under the box
local NEXT_PAD_X, NEXT_PAD_Y = 8, 6   -- inside the box
local NEXT_GAP = 8                -- between the text and the button
local NEXT_LINE = 12              -- one line of the text
local LIST_GAP = 4                -- between the header and the list's box
local LIST_TITLE_HEIGHT = 22      -- the title over the list and its rule
local LIST_TITLE_TOP = 4          -- the title's top in its block
local LIST_TITLE_RULE = 2         -- the rule's height above the block's bottom
local LIST_BOX_INSET = 4          -- the box reaches this far beyond the list on every side
local LIST_TITLE_RULE_COLOR = { 0.36, 0.30, 0.18, 1 }
local LIST_TITLE_RIGHT_COLOR = { 0.7, 0.7, 0.7 }
-- LIST_RIGHT leaves room for the scroll bar; LIST_BOTTOM ends the list above
-- the resize grip in the corner, which would otherwise sit on the bar's
-- scroll-down button.
local LIST_LEFT, LIST_RIGHT, LIST_BOTTOM = 10, 30, 20

local GREY = { 0.7, 0.7, 0.7 }

-- Tabs by index (the order shown is ShownTabs'). key names the tab in saved
-- data. (A tab saved by an older build as "guide" or "steps" is not in the
-- list and opens the first.) Every client family gets a button per tab; the
-- Profit button stays hidden where there is no Profit tab (Classic clients,
-- the option off), the History button on Classic clients, and the two others keep the anchors the tab widget gave.
GuideWindow.TABS = {
    { key = "path", label = "Crafts" },   -- (key kept: stored as lastTab)
    { key = "shopping", label = "Shopping" },
    { key = "profit", label = "Profit" },
    { key = "history", label = "History" },
}

-- What the crafts are counted as selling for, in the order of the dropdown.
local SELLING = {
    { value = SALE_MODE.VENDOR, text = "Vendor" },
    { value = SALE_MODE.AUCTION, text = "Auction house" },
    { value = SALE_MODE.NONE, text = "Do not count" },
}

GuideWindow.frame = nil
GuideWindow.mode = nil        -- "live" | "planning" | "history"
GuideWindow.path = nil        -- the path shown (the live one, or planning's)
GuideWindow.livePath = nil    -- the open profession's path, also while planning is shown
GuideWindow.liveNotice = nil  -- its "no recipe data" text
GuideWindow.planning = nil    -- { profKey, path, notice } while a planning view exists
GuideWindow.shoppingPath = nil   -- the last path shown that is not a what-if, kept after the window closes (merchant panel)
-- The planning view was the docked window, kept when its profession window
-- closed: { left, top, width, height } it had then (the place until the player
-- drags it: then "guideKept" in the saved spots), and live = the profession
-- whose plan from the real skill it showed (a saved "Plan from skill 1" is not
-- used for it until asked for). It goes when the window is docked or closed.
GuideWindow.kept = nil
GuideWindow.liveKey = nil     -- the profession docked last (a notice has no path to name it)
GuideWindow.returnToPlanning = false   -- planning was set aside for a profession window
GuideWindow.dockPending = false        -- a profession window opened over planning; its path has not arrived yet
GuideWindow.profKey = nil
GuideWindow.notice = nil      -- text shown instead of a path (no recipe data)
GuideWindow.tab = "path"       -- the tab shown (ApplyTabs: the choice in the strip shown)
GuideWindow.chosenTab = nil   -- the player's choice: "path" | "shopping" | "profit" (nil: path)
GuideWindow.target = nil      -- Views.Target of the view drawn last (the slider's model)
GuideWindow.cost = { boxes = {}, operators = {}, footnotes = {} }   -- Views.CostBoxes of the view drawn last
-- The cost block's boxes, signs and footnotes: the tables of its sum boxes
-- (Widgets/SumBoxes.lua), as costSums.boxes, .operators, .footnotes.
GuideWindow.costBoxes = {}
GuideWindow.costOperators = {}
GuideWindow.costFoot = {}
-- What the player opened and typed, kept per profession for the session:
--   expanded     [Views.RowKey(stage)] = place: the step shown open, by its
--                place among the runs of its recipe (Views.RunPlaces; a rank
--                step can split a recipe into two runs). One at a time:
--                opening a step closes the one that was open. Absent: closed
--   search       the recipe search text
GuideWindow.states = {}       -- [profKey] = { expanded, search }
GuideWindow.state = { expanded = {}, search = "" }   -- the shown profession's
GuideWindow.expanded = GuideWindow.state.expanded
GuideWindow.search = GuideWindow.state.search
GuideWindow.nextStep = nil    -- Views.NextStep of the view drawn last
GuideWindow.listTitleShown = false   -- the title over the list is shown
GuideWindow.shownTabs = nil   -- the tab keys of the strip as applied last (nil: Crafts, Shopping)
GuideWindow.levelingTop = true   -- the leveling top is shown (see Layout)
GuideWindow.shoppingView = nil   -- below the cap: "order" | "leveling" (nil: leveling), for the session
GuideWindow.shoppingSource = nil -- what the Shopping tab showed last: "order" | "path" (merchant panel)
GuideWindow.orderProfKey = nil   -- the profession of the order shown last (merchant panel)
GuideWindow.orderShown = false   -- the Shopping tab shows the order
GuideWindow.orderSwitchShown = false   -- "Leveling" / "Profit order" is there
GuideWindow.orderCount = 0       -- recipes in the order of the profession shown

function GuideWindow:Initialize()
    -- Frames are built the first time the window is shown.
end

-- State ------------------------------------------------------------------------

-- The Other recipes panel (Modules/UI/OtherRecipes.lua) shows a run of the
-- window's plan: it closes when the window closes or takes a path of another
-- profession. (Not from the frame's OnHide: combat hides the frame too, and
-- the panel comes back with it.)
local function CloseOtherRecipes()
    if LazyProf.OtherRecipes then
        LazyProf.OtherRecipes:Hide()
    end
end

-- So do the recipe details the window opened.
local function ClosePanels()
    CloseOtherRecipes()
    if LazyProf.RecipeDetails then
        LazyProf.RecipeDetails:Hide()
    end
end

-- The recipe as `path` was planned with it: that one says whether the character
-- knows it, the profession's own list does not.
local function PlannedRecipe(path, recipe)
    for _, own in ipairs(path and path.planArgs and path.planArgs.recipes or {}) do
        if own.id == recipe.id then return own end
    end
    return recipe
end

-- The start skill of the run the Other recipes panel shows (nil: closed).
local function OtherRecipesFrom()
    local other = LazyProf.OtherRecipes
    return other and other:ShownFrom() or nil
end

-- Switch to a profession's opened rows and search (a path-less view gets
-- empty ones that are not kept).
local function UseState(self, profKey)
    local state = profKey and self.states[profKey]
    if not state then
        state = { expanded = {}, search = "" }
        if profKey then
            self.states[profKey] = state
        end
    end
    self.state = state
    self.expanded, self.search = state.expanded, state.search
    if self.frame then
        self.searchBox:SetText(self.search)
    end
end

-- Take a new path. Each profession has its own opened rows and search; they
-- are kept while another one is shown.
function GuideWindow:SetPath(path)
    -- A drag of the slider whose release was not heard belongs to the path
    -- shown so far: asking ends it and commits it there, before another
    -- path (maybe another profession's) takes its place.
    local key = path and path.professionKey or nil
    if self.path and self.slider then
        local before = self.path
        self.slider:IsHeld()
        -- The commit planned again: that plan is for the target let go at, `path` for the
        -- one before.
        if self.path ~= before and self.path and self.path.professionKey == key then return end
    end
    if key ~= self.profKey then
        self.profKey = key
        UseState(self, key)
        ClosePanels()
    end
    self.path = path
    local details = LazyProf.RecipeDetails
    if path and details and details.currentRecipe then
        details:Follow(PlannedRecipe(path, details.currentRecipe), path.actualSkill)
    end
    -- The merchant panel shops for the path shown last, but never for the
    -- "Plan from skill 1" what-if: its runs below the real skill are done and
    -- the rest is not the plan the character follows.
    if path and not path.planFromOne then
        self.shoppingPath = path
        self:RefreshMerchant()
    end
end

-- Margin in force (nil when off).
local function MarginPercent()
    local profile = LazyProf.db.profile
    if profile.useMargin then
        return profile.marginPercent or 15
    end
    return nil
end

-- Everything the tabs are drawn from (see Modules/Guide/Views.lua). Works
-- without the frame, so the shopping list can be computed while it is hidden.
function GuideWindow:ComputeView()
    return self:BuildView(self.path, self.mode)
end

-- The view of the open profession's path whatever the window is showing (the
-- arrow tooltip reads it). nil without a live path.
function GuideWindow:LiveView()
    local path = LazyProf.Pathfinder.currentPath
    if not path then return nil end
    return self:BuildView(path, "live", true)
end

-- plain: leave out what belongs to the window's own state (the opened rows).
function GuideWindow:BuildView(path, mode, plain)
    local view = {
        path = path, marginPercent = MarginPercent(),
        expanded = plain and {} or self.expanded,
    }
    if not path then return view end

    -- The cap the character works under: the open profession's as its window
    -- reports it, else the one the client reports for the profession; the
    -- first cap for a profession not learned yet. Unknown: no rank steps.
    local liveCap
    if path.hasProfession == false then
        liveCap = LazyProf.Stages.LiveCap(nil, path.milestones)
    elseif mode == "live" then
        local _, _, cap = LazyProf.Client:GetLine()
        liveCap = cap
    else
        local _, cap = LazyProf.Client:ProfessionRank(path.professionKey)
        liveCap = cap
    end
    view.liveCap = liveCap
    view.cap = (path.hasProfession ~= false) and liveCap or nil
    view.profile = Utils.GetActiveProfile()

    local stages, summary = LazyProf.Stages.Build(path, {
        inventory = path.inventory,
        prices = path.prices,
        marginPercent = view.marginPercent,
        pins = LazyProf.Pathfinder:GetPins(path.professionKey),
        includeLearn = true,
        liveCap = liveCap,
    })
    view.stages, view.summary = stages, summary
    view.skill = path.actualSkill
    view.hideOwned = LazyProf.CharStore:Get().hideOwned and true or false
    view.advanced = LazyProf.db.profile.showAdvanced and true or false
    view.strategy = LazyProf.db.profile.strategy
    -- What the stock scan says of the stock it could count (Inventory:ScanAll)
    view.stockMeta = path.stockMeta

    -- The account of the whole path: its shopping list from the stages'
    -- quantities (so the margin is in it), less what the crafts sell for,
    -- and what the owned stock saves. The cost and the Shopping tab are
    -- both drawn from it. Sale values still waiting for item data are counted
    -- now, not when the path was built.
    local shoppingSteps = LazyProf.Stages.ShoppingSteps(stages)
    view.sale = path.sale
    view.saleLoading = LazyProf.SaleValue and LazyProf.SaleValue:LoadingCount(path.sale) or 0
    view.account = LazyProf.Pathfinder:Account(shoppingSteps, path.inventory, path.sourceBreakdown,
        path.prices, path.sale and path.sale.values)
    view.account.stockSaves = LazyProf.Pathfinder:StockSaving(shoppingSteps, path.prices, view.account.spend)
    view.missing = view.account.missing

    local pm = LazyProf.PriceManager
    if pm and pm.PathSummary then
        view.priceSummary = pm:PathSummary(path)
        view.priceLines = pm.SummaryLines(view.priceSummary)
    end

    -- Green recipes: what they would change here, or that the player took
    -- them (with the option on there is nothing to offer or to take back).
    if not LazyProf.StrategyCore.GreenSetting() then
        local kept = LazyProf.Pathfinder.greenOffers and LazyProf.Pathfinder.greenOffers[path.professionKey]
        view.greenOffer = kept and not path.planFromOne and kept.offer or nil
        view.greenTaken = LazyProf.CharStore:Profession(path.professionKey).green == "yes"
    end

    -- The next recipe is unlearned and the profession window hides unlearned
    -- recipes, so the arrow has no row to point at: its run says so.
    if mode == "live" then
        local step = LazyProf.Pathfinder:GetArrowStep(path)
        local recipe = step and step.recipe
        if recipe and not recipe.learned and LazyProf.Client:UnlearnedHiddenByFilter() then
            view.hiddenRecipeId = recipe.id
        end
    end
    return view
end

-- For the merchant panel: the vendor reagents of the shopping order when the
-- Shopping tab showed that last, else the shopping rows of the path the window
-- showed last (never the "Plan from skill 1" what-if) - the whole path's list -
-- worked out from the stock as it is now.
-- Returns the rows and a name for the list (the profession); nil when no
-- path was shown this session.
function GuideWindow:MerchantRows()
    if self.shoppingSource == "order" then
        return LazyProf.OrderTab:MerchantRows(self.orderProfKey)
    end
    local path = self.shoppingPath
    if not path then return nil end
    path.inventory, path.sourceBreakdown, path.stockMeta = LazyProf.Inventory:ScanAll()
    local view = self:BuildView(path, path.planning and "planning" or "closed", true)
    return view.missing and view.missing.rows or {}, tostring(path.profession)
end

-- Should the window be showing right now? (Asked by the panel shell when
-- combat ends.)
function GuideWindow:WantsShown()
    if self.mode == "live" then
        return LazyProf.Client:IsOpen() and (self.path ~= nil or self.notice ~= nil)
    elseif self.mode == "planning" then
        return self.planning ~= nil
    end
    return self.mode == "history"
end

-- Without a profession window beside it: planning, or the history alone.
local function Undocked(self)
    return self.mode == "planning" or self.mode == "history"
end

-- Planning is on screen, or will be again once combat ends.
function GuideWindow:IsPlanningShown()
    local frame = self.frame
    if not (frame and self.mode == "planning" and self.planning) then return false end
    return frame:IsShown() or frame._wasShownBeforeCombat == true
end

-- The path planning shows (nil when there is no planning view).
function GuideWindow:PlanningPath()
    return self.planning and self.planning.path or nil
end

-- Frames -----------------------------------------------------------------------

local function TabIndex(key)
    for i, tab in ipairs(GuideWindow.TABS) do
        if tab.key == key then return i end
    end
    return 1
end

-- The character's skill in a profession and the cap the client reports: from
-- the open profession window when docked and it shows that profession, else
-- from the character's lines.
local function SkillAndCap(mode, profKey)
    local Client = LazyProf.Client
    if mode == "live" then
        local line, skill, cap = Client:GetLine()
        if line == profKey then return skill, cap end
    end
    return Client:ProfessionRank(profKey)
end

-- The character's skill in a profession, as the window reads it; nil when not known.
function GuideWindow:SkillIn(profKey)
    local skill = SkillAndCap(self.mode, profKey)
    return skill ~= 0 and skill or nil   -- (0: the client lists no such line)
end

local function ProfitOn()
    return LazyProf.ClientFamily == "forever"
end

local function HistoryOn()
    return LazyProf.ClientFamily == "forever"
end

-- The profession the Profit tab is about, or nil when there is none: WoW
-- Forever and a profession the character has. Docked: the
-- open profession window's line (there also while the planner shows only a
-- notice) - but while the path shown is still another profession's (the
-- window switched professions, the new path is on its way) the strip stays
-- that path's. Planning: the planned profession when the character has a
-- rank in it.
function GuideWindow:ProfitProfession()
    if not ProfitOn() then return nil end
    if self.mode == "live" then
        local line = LazyProf.Client:GetLine()
        local shown = self.path and self.path.professionKey
        if line and shown and shown ~= line then return shown end
        return line
    elseif self.mode == "planning" then
        local key = self.planning and self.planning.profKey
        if key and (LazyProf.Client:ProfessionRank(key) or 0) > 0 then return key end
    end
    return nil
end

-- Is the character at the profession's cap in `mode`'s reading of the skill?
local function AtCapIn(mode, profKey)
    local skill, cap = SkillAndCap(mode, profKey)
    local prof = LazyProf.Professions:Get(profKey)
    local milestones = prof and prof.milestones
    local last = (milestones and milestones[#milestones]) or cap
    return (skill and last and skill >= last) and true or false
end

-- Is the character at the profession's cap? Its skill against the last of
-- the profession's milestones (without milestones: the cap the client
-- reports). Never read from the path.
function GuideWindow:AtCap(profKey)
    return AtCapIn(self.mode, profKey)
end

-- Planning a profession the character has, at its cap, on WoW Forever: there
-- "Plan from skill 1" is not offered and a saved what-if is not used (it
-- stays saved; below the cap it is used again).
local function PlanningAtCap(profKey)
    if LazyProf.ClientFamily ~= "forever" then return false end
    if (LazyProf.Client:ProfessionRank(profKey) or 0) <= 0 then return false end
    return AtCapIn("planning", profKey)
end

-- The tab keys the strip shows, left to right.
function GuideWindow:ShownTabs()
    if self.mode == "history" then return { "history" } end
    local key = self:ProfitProfession()
    local shown = { "path", "shopping", "profit" }
    if not key then
        shown = { "path", "shopping" }
    elseif self:AtCap(key) then
        shown = { "profit", "shopping" }
    end
    if HistoryOn() then shown[#shown + 1] = "history" end
    return shown
end

local function Contains(list, value)
    for _, v in ipairs(list) do
        if v == value then return true end
    end
    return false
end

-- The tab shown for the player's choice `key` when the strip is `shown`:
-- itself when shown; Crafts at the cap is Profit, Profit below the cap (or
-- without it) is Crafts.
local function ShownTab(key, shown)
    if Contains(shown, key) then return key end
    if key == "path" and Contains(shown, "profit") then return "profit" end
    if key == "profit" and Contains(shown, "path") then return "path" end
    return shown[1]
end

-- Once per Render: put the strip in line with ShownTabs (the buttons are
-- anchored again only when the strip changes) and show the tab that stands
-- for the player's choice (chosenTab) in it. The choice itself is not
-- changed here. Returns the strip.
function GuideWindow:ApplyTabs()
    local shown = self:ShownTabs()
    local applied = self.shownTabs or { "path", "shopping" }
    if table.concat(shown, ",") ~= table.concat(applied, ",") then
        local order = {}
        for i, key in ipairs(shown) do order[i] = TabIndex(key) end
        self.tabs:Show(order)
    end
    self.shownTabs = shown
    local tab = ShownTab(self.chosenTab or "path", shown)
    self.tab = tab
    if self.tabs:GetSelected() ~= TabIndex(tab) then
        self.tabs:Select(TabIndex(tab))
    end
    self:ApplyOrder()
    -- The leveling top: not on Profit or History, nor on Shopping at the cap or with the order.
    self.levelingTop = not (tab == "profit" or tab == "history" or self.orderShown
        or (tab == "shopping" and not Contains(shown, "path")))
    return shown
end

-- What the Shopping tab shows and what its label says, from the order of the
-- profession shown. Asked at every redraw. Returns true when a part of the
-- window came or went by it.
function GuideWindow:ApplyOrder()
    local key = LazyProf.Profit and LazyProf.OrderTab and self:ProfitProfession() or nil
    local count = key and LazyProf.ProfitOrder:Count(key) or 0
    local onShopping = key ~= nil and self.tab == "shopping"
    local atCap = not Contains(self.shownTabs or { "path" }, "path")
    local shown = onShopping and (atCap or (count > 0 and self.shoppingView == "order"))
    local switch = onShopping and not atCap and count > 0
    local changed = shown ~= self.orderShown or switch ~= self.orderSwitchShown
    self.orderShown, self.orderSwitchShown, self.orderCount = shown, switch, count
    local index = TabIndex("shopping")
    local label = self.TABS[index].label
    local left = count > 0 and LazyProf.ProfitOrder:Left(key) or 0
    if left > 0 then label = string.format("%s (%d)", label, left) end
    if label ~= (self.shoppingLabel or self.TABS[index].label) then
        self.tabs:SetLabel(index, label)
        self.shoppingLabel = label
    end
    return changed
end

-- The Shopping tab was drawn with `source` ("order" of profKey, or "path"):
-- the merchant panel buys from what was shown last.
local function ShoppingShown(self, source, profKey)
    local other = source ~= (self.shoppingSource or "path") or (source == "order" and profKey ~= self.orderProfKey)
    self.shoppingSource = source
    if source == "order" then self.orderProfKey = profKey end
    if other then self:RefreshMerchant() end
end

-- An open merchant panel works its list out again (at its next refresh, so
-- several changes cost one).
function GuideWindow:RefreshMerchant()
    if LazyProf.MerchantPanel and LazyProf.Client:IsMerchantOpen() then
        LazyProf.MerchantPanel:ScheduleRefresh()
    end
end

-- The shopping order was changed by a click.
function GuideWindow:OrderChanged()
    if self.shoppingSource == "order" then self:RefreshMerchant() end
end

local function SellingText(mode)
    for _, option in ipairs(SELLING) do
        if option.value == mode then return option.text end
    end
    return SELLING[1].text
end

-- A block of the header: a frame as wide as the window that Layout() places.
local function Block(body, height)
    local block = CreateFrame("Frame", nil, body)
    block:SetHeight(height)
    block:Hide()
    return block
end

local function SetColor(region, color)
    region:SetTextColor(color[1], color[2], color[3])
end

-- A title line at the top of a block: the title in the title font at the
-- left, a grey text at the right, a thin rule under them. textLeft /
-- textRight and ruleLeft / ruleRight are insets from the block's sides.
-- Sets block.title, block.right and block.rule. (The list's title and the
-- cost's: the same kind of line.)
local function TitleLine(block, textLeft, textRight, ruleLeft, ruleRight)
    local Widgets = LazyProf.Widgets
    block.right = block:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
    block.right:SetPoint("TOPRIGHT", block, "TOPRIGHT", -textRight, -(LIST_TITLE_TOP + 2))
    block.right:SetJustifyH("RIGHT")
    block.right:SetWordWrap(false)
    SetColor(block.right, LIST_TITLE_RIGHT_COLOR)
    block.title = block:CreateFontString(nil, "OVERLAY", Widgets.Fonts.title)
    block.title:SetPoint("TOPLEFT", block, "TOPLEFT", textLeft, -LIST_TITLE_TOP)
    block.title:SetPoint("RIGHT", block.right, "LEFT", -8, 0)
    block.title:SetJustifyH("LEFT")
    block.title:SetWordWrap(false)
    block.rule = block:CreateTexture(nil, "ARTWORK")
    local rule = LIST_TITLE_RULE_COLOR
    block.rule:SetColorTexture(rule[1], rule[2], rule[3], rule[4])
    block.rule:SetHeight(1)
    -- (The rule's bottom is LIST_TITLE_RULE above the line's.)
    local ruleTop = -(LIST_TITLE_HEIGHT - LIST_TITLE_RULE - 1)
    block.rule:SetPoint("TOPLEFT", block, "TOPLEFT", ruleLeft, ruleTop)
    block.rule:SetPoint("TOPRIGHT", block, "TOPRIGHT", -ruleRight, ruleTop)
end

function GuideWindow:Build()
    if self.frame then return end
    local Widgets, PanelShell = LazyProf.Widgets, LazyProf.PanelShell

    local frame = CreateFrame("Frame", "LazyProfGuideWindow", UIParent, "BackdropTemplate")
    self.frame = frame
    frame:SetSize(DEFAULT_WIDTH, MIN_HEIGHT)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("MEDIUM")
    frame:SetFrameLevel(10)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    frame:SetClampedToScreen(true)
    Widgets.SetResizeBounds(frame, MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT)
    frame:Hide()

    -- Title bar strip (Classic chrome; hidden by the native frame on Forever)
    frame.titleBg = frame:CreateTexture(nil, "ARTWORK")
    frame.titleBg:SetTexture("Interface\\Buttons\\WHITE8x8")
    frame.titleBg:SetVertexColor(0.2, 0.2, 0.2, 1)
    frame.titleBg:SetPoint("TOPLEFT", 4, -4)
    frame.titleBg:SetPoint("TOPRIGHT", -4, -4)
    frame.titleBg:SetHeight(22)

    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.title:SetPoint("TOPLEFT", 12, -9)
    frame.title:SetJustifyH("LEFT")
    frame.title:SetText("LazyProf")
    frame.title:SetTextColor(1, 0.82, 0)

    PanelShell:ApplyChrome(frame, { bg = { 0.1, 0.1, 0.1, 0.95 }, border = { 0.6, 0.6, 0.6, 1 } })

    -- Everything else sits on a host frame above the border art (the native
    -- border is a child frame and would otherwise draw over the controls).
    local body = CreateFrame("Frame", nil, frame)
    self.body = body
    body:SetAllPoints(frame)
    PanelShell:RaiseControl(frame, body)

    frame.closeBtn = CreateFrame("Button", nil, body, "UIPanelCloseButton")
    frame.closeBtn:SetPoint("TOPRIGHT", -2, -2)
    frame.closeBtn:SetSize(20, 20)
    -- Docked: stays closed until the profession window is opened again.
    -- Planning, or the history alone: closes that view.
    frame.closeBtn:SetScript("OnClick", function()
        if Undocked(self) then
            self:ClosePlanning()
        else
            PanelShell:Close(frame)
            ClosePanels()
        end
    end)
    frame:HookScript("OnHide", function(f)
        -- A drag of the slider cut short by the window going away (combat,
        -- closing) leaves no trace: the handle and the box go back to the
        -- target the path was planned for.
        self:ShowTarget()
        -- Escape (see SetEscapeCloses) hides the frame directly: the player
        -- closed it. So does the client when it closes all its windows (the
        -- interface hidden, the game menu, death, loss of control): the two
        -- cannot be told apart here. Not when combat, this file or the close
        -- button hid it, and not when only a parent is hidden (the frame is
        -- then still "shown").
        if not self.hidingSelf and not f._wasShownBeforeCombat and not f.userClosed and not f:IsShown() then
            self:OnEscape()
        end
    end)
    -- Shown (again): wrapped lines are measured once more on a frame that is
    -- on screen, and the list follows. The handle and the box show the
    -- planned target, whatever a drag left there when the window went away.
    -- A redraw asked for while it was hidden is done now, in full.
    frame:HookScript("OnShow", function()
        if self.needsRender then
            self.needsRender = nil
            self:Render()
        elseif self.view then
            self:ShowTarget()
            self:Layout()
            self:RenderTab()
        end
    end)

    -- Status line: skill and cap on the left, the options switch (a stock
    -- button as wide as its label) on the right
    self.moreBtn = Widgets.CreateButton(body, "More options", function() self:OnMoreOptions() end)
    self.moreBtn:SetPoint("RIGHT", body, "TOPRIGHT", -MARGIN, -STATUS_CENTER)

    -- (Bounded by the switch, so a long status is cut short, never drawn
    -- over it.)
    self.status = body:CreateFontString(nil, "OVERLAY", Widgets.Fonts.strong)
    self.status:SetPoint("LEFT", body, "TOPLEFT", MARGIN, -STATUS_CENTER)
    self.status:SetPoint("RIGHT", self.moreBtn, "LEFT", -8, 0)
    self.status:SetJustifyH("LEFT")
    self.status:SetWordWrap(false)

    -- More options: one frame of labelled rows, the price line last
    local optionsFrame = Widgets.CreateBox(body, "plain")
    optionsFrame:SetHeight(1)
    optionsFrame:Hide()
    self.optionsFrame = optionsFrame
    self.optionLabels = {}
    local function RowLabel(key, text)
        local label = optionsFrame:CreateFontString(nil, "OVERLAY", Widgets.Fonts.label)
        label:SetJustifyH("LEFT")
        label:SetText(text)
        self.optionLabels[key] = label
    end
    RowLabel("margin", "Spare crafts")
    RowLabel("selling", "Selling crafts to")
    RowLabel("fromOne", "What if")
    RowLabel("search", "Find a recipe")
    RowLabel("hideOwned", "Shopping list")

    self.marginBox = Widgets.CreateCheckbox(optionsFrame, "LazyProfGuideMargin", "Spare crafts", function(checked)
        self:OnMargin(checked)
    end, "Plan extra crafts and reagents for bad luck with skill-ups. The percentage is set in the options.")

    self.sellingDropdown = Widgets.CreateDropdown(optionsFrame, "LazyProfGuideSelling", OPTIONS_DROPDOWN_WIDTH)
    self.sellingDropdown:SetOptions(function()
        local mode = LazyProf.db.profile.saleValueMode
        local options = {}
        for i, option in ipairs(SELLING) do
            options[i] = { text = option.text, value = option.value, checked = (option.value == mode) }
        end
        return options
    end, function(value)
        self:OnSelling(value)
    end)

    -- Planning only: the "from skill 1" what-if
    self.fromOneBox = Widgets.CreateCheckbox(optionsFrame, "LazyProfGuideFromOne", "Plan from skill 1", function(checked)
        self:OnPlanFromOne(checked)
    end, "Show the whole path from skill 1 as a what-if. The target still starts at your real skill.")

    -- Crafts tab: the recipe search
    self.searchBox = Widgets.CreateSearchBox(optionsFrame, "LazyProfGuideSearch", "Search recipes...", function(text)
        self:OnSearch(text)
    end)
    self.searchBox:SetText(self.search)

    -- Shopping tab: "Hide what I have"
    self.hideOwnedBox = Widgets.CreateCheckbox(optionsFrame, "LazyProfGuideHideOwned", "Hide what I have", function(checked)
        LazyProf.CharStore:Get().hideOwned = checked or nil
        self:Render()
    end, "Show only the reagents you still have to buy or craft.")

    self.pricesBtn = CreateFrame("Button", nil, optionsFrame)
    self.pricesBtn:SetHeight(OPTIONS_PRICE_LINE)
    self.prices = self.pricesBtn:CreateFontString(nil, "OVERLAY", Widgets.Fonts.dim)
    self.prices:SetPoint("LEFT", 0, 0)
    self.prices:SetPoint("RIGHT", 0, 0)
    self.prices:SetJustifyH("LEFT")
    self.prices:SetWordWrap(false)
    self.pricesBtn:SetScript("OnEnter", function(btn)
        local lines = self.view and self.view.priceLines or {}
        if #lines == 0 then return end
        GameTooltip:SetOwner(btn, "ANCHOR_BOTTOMLEFT")
        for _, line in ipairs(lines) do
            GameTooltip:AddLine(line.text, line.r, line.g, line.b, true)
        end
        GameTooltip:Show()
    end)
    self.pricesBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Planning only: which profession
    local planRow = Block(body, PLAN_ROW_HEIGHT)
    self.planRow = planRow
    self.professionLabel = planRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    self.professionLabel:SetPoint("LEFT", MARGIN, 0)
    self.professionLabel:SetText("Profession")
    self.professionDropdown = Widgets.CreateDropdown(planRow, "LazyProfGuideProfession", 110)
    self.professionDropdown:SetPoint("LEFT", planRow, "LEFT", 58, 0)
    self.professionDropdown:SetOptions(function()
        return self:ProfessionOptions()
    end, function(profKey)
        self:OpenPlanning(profKey)
    end)

    -- The target on one row: "Level to", a number box, then the slider from
    -- the real skill to the last cap with its two ends named beside it
    local targetRow = Block(body, LEVEL_HEIGHT)
    self.targetRow = targetRow
    self.targetLabel = targetRow:CreateFontString(nil, "OVERLAY", Widgets.Fonts.title)
    self.targetLabel:SetPoint("LEFT", targetRow, "LEFT", MARGIN, 0)
    self.targetLabel:SetText("Level to")

    self.targetInput = Widgets.CreateNumericInput(targetRow, "LazyProfGuideTarget", 40, 3, function(value)
        -- A drag of the slider that ended unnoticed came first: asking ends
        -- it and commits it before the typed target, which then wins.
        self.slider:IsHeld()
        local target = self:OnTargetCommit(value)
        if target then
            self.slider:SetValue(target)
        end
        return target
    end)
    self.targetInput:SetPoint("LEFT", self.targetLabel, "RIGHT", LEVEL_LABEL_GAP, 0)

    self.sliderMin = targetRow:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
    self.sliderMin:SetPoint("LEFT", self.targetInput.frame, "RIGHT", LEVEL_GAP, 0)
    SetColor(self.sliderMin, GREY)
    self.sliderMax = targetRow:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
    self.sliderMax:SetPoint("RIGHT", targetRow, "RIGHT", -MARGIN, 0)
    SetColor(self.sliderMax, GREY)

    self.slider = Widgets.CreateSlider(targetRow, "LazyProfGuideSlider", {
        -- Moving the handle only rewrites the number in the box...
        onChanging = function(value)
            self.targetInput:SetValue(value)
        end,
        -- ...letting it go stores the target and plans again, once.
        onReleased = function(value)
            self:OnSliderReleased(value)
        end,
    })
    -- (The track takes what the label, the box and the two ends leave.)
    self.slider:SetPoint("LEFT", self.sliderMin, "RIGHT", LEVEL_GAP, 0)
    self.slider:SetPoint("RIGHT", self.sliderMax, "LEFT", -LEVEL_GAP, 0)

    -- What it costs: a title line like the list's, then the boxes, their
    -- signs and the footnotes (Widgets/SumBoxes.lua)
    local costBlock = Block(body, COST_ROW_TOP)
    self.costBlock = costBlock
    TitleLine(costBlock, MARGIN, MARGIN, MARGIN, MARGIN)
    self.costSums = Widgets.CreateSumBoxes(costBlock)
    self.costBoxes, self.costOperators, self.costFoot =
        self.costSums.boxes, self.costSums.operators, self.costSums.footnotes

    -- Crafts tab: what to do before crafting, framed, under the cost
    local nextBlock = Block(body, NEXT_TOP + NEXT_LINE + 2 * NEXT_PAD_Y + NEXT_BOTTOM)
    self.nextBlock = nextBlock
    nextBlock.box = Widgets.CreateBox(nextBlock, "learn")
    nextBlock.text = nextBlock.box:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
    nextBlock.text:SetJustifyH("LEFT")
    nextBlock.text:SetJustifyV("TOP")
    nextBlock.text:SetWordWrap(true)
    nextBlock.button = Widgets.CreateButton(nextBlock.box, "Shopping list", function()
        self.shoppingView = "leveling"   -- (what the line before it is about, not the profit order)
        self:SelectTab("shopping", true)
    end)
    nextBlock.button:SetPoint("RIGHT", nextBlock.box, "RIGHT", -NEXT_PAD_X, 0)
    nextBlock.button:Hide()

    -- The title over the list: "Your plan" and "2 recipes, 22 crafts" at the
    -- right, a rule under them
    -- (Its texts and rule line up with the list's box under it.)
    local listTitle = Block(body, LIST_TITLE_HEIGHT)
    self.listTitle = listTitle
    TitleLine(listTitle, LIST_LEFT, LIST_RIGHT - LIST_BOX_INSET, LIST_LEFT - LIST_BOX_INSET, LIST_RIGHT - LIST_BOX_INSET)

    -- The tab's list, in a dark box a little larger than it
    self.listBox = Widgets.CreateBox(body, "well")
    self.list = Widgets.CreateRowList(body, "LazyProfGuideList")
    self.list:SetTooltipAnchor(self.frame)
    self.listBox:SetPoint("TOPLEFT", self.list.frame, "TOPLEFT", -LIST_BOX_INSET, LIST_BOX_INSET)
    self.listBox:SetPoint("BOTTOMRIGHT", self.list.frame, "BOTTOMRIGHT", LIST_BOX_INSET, -LIST_BOX_INSET)
    self.listBox:SetFrameLevel(math.max(0, (self.list.frame:GetFrameLevel() or 1) - 1))

    -- Sizing re-anchors the frame, so its spot is saved with its size; the
    -- header is laid out for the new width, so everything is drawn again.
    self.resizeGrip = Widgets.CreateResizeGrip(frame, function()
        PanelShell:SaveSize(frame)
        PanelShell:SavePosition(frame)
        self:Render()
    end)
    self.resizeGrip:SetParent(body)

    -- Tabs hang under the window
    local labels = {}
    for i, tab in ipairs(self.TABS) do labels[i] = tab.label end
    self.tabs = Widgets.CreateTabs(frame, labels, function(index)
        self:SelectTab(self.TABS[index].key, true)
    end)
    -- Crafts and Shopping as they are anchored by the tab widget; Profit and
    -- History only once ShownTabs asks for them (ApplyTabs).
    self.tabs.buttons[TabIndex("profit")]:Hide()
    self.tabs.buttons[TabIndex("history")]:Hide()
    self.shownTabs = nil
    self.shoppingLabel = nil
    self.chosenTab = nil

    -- Docked, undocked and kept open have a saved spot and size each.
    PanelShell:Attach(frame, function()
        if not Undocked(self) then return "guide" end
        return self.kept and "guideKept" or "guidePlanning"
    end, {
        anchor = function()
            if Undocked(self) then
                local kept = self.kept
                if kept and kept.left and kept.top then
                    return UIParent, "TOPLEFT", "BOTTOMLEFT", kept.left, kept.top
                end
                return UIParent, "CENTER", "CENTER", 0, 0
            end
            local anchor = LazyProf.Client:AnchorFrame()
            if anchor then
                return anchor, "TOPLEFT", "TOPRIGHT", LazyProf.Client:PanelOffsetX(), 0
            end
        end,
        owner = function() return self:WantsShown() end,
        onReset = function()
            self.sized = nil
            if frame:IsShown() then
                self:ApplySize()
                self:Render()
            end
        end,
    })

    self:SetEscapeCloses(true)
    self:WatchLoadingScreens()

    -- Open on the tab this character chose last (the tab shown for it is
    -- worked out at every Render, against the strip of that moment)
    self:SelectTab(LazyProf.CharStore:Get().lastTab or self.tab)
end

-- A loading screen closes everything Escape does (the client's own handler of
-- PLAYER_ENTERING_WORLD calls CloseAllWindows). With "Keep it open ..." the
-- window is not to go with a portal, so it is off the list until that is done.
function GuideWindow:WatchLoadingScreens()
    local frame = self.frame
    frame:RegisterEvent("PLAYER_LEAVING_WORLD")
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:HookScript("OnEvent", function(_, event)
        if event == "PLAYER_LEAVING_WORLD" then
            if LazyProf.db.profile.stayOpen then self:SetEscapeCloses(false) end
        elseif event == "PLAYER_ENTERING_WORLD" then
            C_Timer.After(0, function() self:SetEscapeCloses(true) end)
        end
    end)
end

-- Default size: docked, as tall as the profession window, within sensible
-- limits; undocked, a fixed height; kept open, what it had. The size the
-- player dragged it to wins, raised to the minimum if it was saved when the
-- window could be smaller.
local function SizedAs(self)
    if self.mode == "history" then return "planning" end
    return self.mode == "planning" and self.kept and "kept" or self.mode
end

function GuideWindow:ApplySize()
    local width, height = DEFAULT_WIDTH, PLANNING_HEIGHT
    if SizedAs(self) == "kept" then
        width, height = self.kept.width, self.kept.height
    elseif not Undocked(self) then
        local anchor = LazyProf.Client:AnchorFrame()
        height = anchor and anchor.GetHeight and anchor:GetHeight() or 0
        if not height or height <= 0 then height = MIN_HEIGHT end
        height = math.max(MIN_HEIGHT, math.min(700, height))
    end
    LazyProf.PanelShell:ApplySize(self.frame, width, height, MIN_WIDTH, MIN_HEIGHT)
    self.sized = SizedAs(self)
    self:Layout()
end

-- UISpecialFrames is the client's list of frame names that Escape hides. One
-- press closes the client's own windows first, then every shown frame on it
-- (Blizzard_UIParentPanelManager/Shared/UIParentPanelManager.lua:1134,
-- CloseWindows): a window kept open when the profession window closes is still
-- caught by the same press. The window is on it from the start and stays there;
-- only a loading screen takes it off for a moment (WatchLoadingScreens).
function GuideWindow:SetEscapeCloses(on)
    local name = self.frame:GetName()
    for i = #UISpecialFrames, 1, -1 do
        if UISpecialFrames[i] == name then
            if on then return end
            tremove(UISpecialFrames, i)
        end
    end
    if on then
        tinsert(UISpecialFrames, name)
    end
end

-- Professions that can be planned (those with recipe data), by name.
function GuideWindow:ProfessionOptions()
    local options = {}
    for key, info in pairs(LazyProf.Constants.PROFESSIONS) do
        if LazyProf.Professions:Get(key) then
            options[#options + 1] = { text = info.name, value = key, checked = (key == self.profKey) }
        end
    end
    table.sort(options, function(a, b) return a.text < b.text end)
    return options
end

-- Put a view's cost (Views.CostBoxes) into the cost block: its title line and
-- the boxes under it. LayoutCost places and sizes them.
function GuideWindow:FillCost(cost)
    local Coins = LazyProf.Widgets.Coins
    self.cost = cost
    self.costBlock.title:SetText(Coins(cost.title or ""))
    self.costBlock.right:SetText(Coins(cost.right or ""))
    self.costSums:Fill(cost)
end

-- Place the cost for a window `width` wide, the boxes from margin to margin
-- under the title line, and return the block's height.
function GuideWindow:LayoutCost(width)
    return COST_ROW_TOP + self.costSums:Layout(MARGIN, COST_ROW_TOP, width - 2 * MARGIN) + COST_BOTTOM
end

-- Whether the line before the list shows: the Crafts tab, with a line to say,
-- and no search showing results in its place.
function GuideWindow:NextShown()
    if not (self.nextStep and self.tab == "path") then return false end
    local view = self.view or {}
    return not (view.advanced and self.search ~= "")
end

-- Put the line (Views.NextStep) into its block.
function GuideWindow:FillNext(step)
    self.nextStep = step
    local block = self.nextBlock
    if not step then
        block.text:SetText("")
        block.button:Hide()
        return
    end
    block.box:SetStyle(step.kind == "ready" and "ready" or "learn")
    block.text:SetText(LazyProf.Widgets.Coins(step.text))
    block.text:SetTextColor(1, 1, 1)
    block.button:SetShown(step.button and true or false)
end

-- Size the line for a window `width` wide and return the block's height: the
-- text wraps before the button, the box is as tall as the text needs.
function GuideWindow:LayoutNext(width)
    local block = self.nextBlock
    local boxWidth = width - 2 * MARGIN
    local inner = boxWidth - 2 * NEXT_PAD_X
    local hasButton = self.nextStep and self.nextStep.button
    if hasButton then
        inner = inner - (block.button:GetWidth() or 0) - NEXT_GAP
    end
    block.text:ClearAllPoints()
    block.text:SetWidth(math.max(1, inner))
    block.text:SetPoint("TOPLEFT", block.box, "TOPLEFT", NEXT_PAD_X, -NEXT_PAD_Y)
    local content = math.max(NEXT_LINE, block.text:GetStringHeight() or 0)
    if hasButton then
        content = math.max(content, LazyProf.Widgets.BUTTON_HEIGHT)
    end
    local boxHeight = content + 2 * NEXT_PAD_Y
    block.box:ClearAllPoints()
    block.box:SetPoint("TOPLEFT", block, "TOPLEFT", MARGIN, -NEXT_TOP)
    block.box:SetSize(boxWidth, boxHeight)
    return NEXT_TOP + boxHeight + NEXT_BOTTOM
end

-- Fill the More options frame with the rows this window shows now and return
-- its height. Each row: a label in a column, the control beside it.
function GuideWindow:LayoutOptions()
    local frame, path = self.optionsFrame, self.path
    local controlX = OPTIONS_PAD_X + OPTIONS_LABEL_WIDTH
    local rows = {
        { key = "margin", control = self.marginBox },
        { key = "selling", control = self.sellingDropdown },
    }
    if self.mode == "planning" and path and path.hasProfession ~= false then
        rows[#rows + 1] = { key = "fromOne", control = self.fromOneBox }
    end
    if self.tab == "path" then
        rows[#rows + 1] = { key = "search", control = self.searchBox }
    elseif self.tab == "shopping" then
        rows[#rows + 1] = { key = "hideOwned", control = self.hideOwnedBox }
    end

    local shownKey = {}
    for i, row in ipairs(rows) do
        shownKey[row.key] = true
        local top = OPTIONS_PAD_Y + (i - 1) * OPTIONS_ROW
        local label = self.optionLabels[row.key]
        row.label = label
        label:ClearAllPoints()
        label:SetPoint("LEFT", frame, "TOPLEFT", OPTIONS_PAD_X, -(top + OPTIONS_ROW / 2))
        label:SetWidth(OPTIONS_LABEL_WIDTH)
        label:Show()
        local control = row.control
        if row.key == "selling" then
            control:ClearAllPoints()
            control:SetPoint("LEFT", frame, "TOPLEFT", controlX - OPTIONS_DROPDOWN_SHIFT, -(top + OPTIONS_ROW / 2))
            control:Show()
        elseif row.key == "search" then
            control.frame:ClearAllPoints()
            control.frame:SetPoint("LEFT", frame, "TOPLEFT", controlX + 4, -(top + OPTIONS_ROW / 2))
            control.frame:SetPoint("RIGHT", frame, "TOPRIGHT", -OPTIONS_PAD_X, 0)
            control.frame:Show()
        else
            control.frame:ClearAllPoints()
            control.frame:SetPoint("LEFT", frame, "TOPLEFT", controlX, -(top + OPTIONS_ROW / 2))
            control:SetShown(true)
        end
    end
    -- What this window does not show is out of sight, so out of reach
    for key, label in pairs(self.optionLabels) do
        if not shownKey[key] then label:Hide() end
    end
    if not shownKey.fromOne then self.fromOneBox:SetShown(false) end
    if not shownKey.search then self.searchBox.frame:Hide() end
    if not shownKey.hideOwned then self.hideOwnedBox:SetShown(false) end
    self.optionRows = rows

    local priceTop = OPTIONS_PAD_Y + #rows * OPTIONS_ROW
    self.pricesBtn:ClearAllPoints()
    self.pricesBtn:SetPoint("TOPLEFT", frame, "TOPLEFT", OPTIONS_PAD_X, -priceTop)
    self.pricesBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -OPTIONS_PAD_X, -priceTop)
    return priceTop + OPTIONS_PRICE_LINE + OPTIONS_PAD_Y
end

-- Stack the header's blocks from what is shown and give the list the rest
-- (on the Profit tab: what its rows need, see below).
function GuideWindow:Layout()
    local frame, body = self.frame, self.body
    local width = frame:GetWidth()
    local path = self.path
    local advanced = path ~= nil and LazyProf.db.profile.showAdvanced and true or false
    local y = HEADER_TOP

    local function place(block, shown, height, inset)
        if not shown then
            block:Hide()
            return
        end
        inset = inset or 0
        block:ClearAllPoints()
        block:SetPoint("TOPLEFT", body, "TOPLEFT", inset, -y)
        block:SetPoint("TOPRIGHT", body, "TOPRIGHT", -inset, -y)
        if height then block:SetHeight(height) end
        block:Show()
        y = y + block:GetHeight()
    end

    -- (Not on the Profit tab, nor on Shopping at the cap: ApplyTabs.)
    local top = self.levelingTop
    -- On the Profit tab its controls stand on the status line, on the History tab its words.
    self.status:SetShown(self.tab ~= "profit" and self.tab ~= "history")
    advanced = advanced and top
    self.moreBtn:SetShown(path ~= nil and top)
    -- (First, so that it stays where it is when it is clicked.)
    if LazyProf.OrderTab then y = LazyProf.OrderTab:LayoutSwitch(self, y) end
    place(self.optionsFrame, advanced, advanced and self:LayoutOptions() or nil, MARGIN)
    place(self.planRow, self.mode == "planning")
    place(self.targetRow, path ~= nil and self.target ~= nil and top)
    local hasCost = path ~= nil and #self.cost.boxes > 0 and top
    place(self.costBlock, hasCost, hasCost and self:LayoutCost(width) or nil)
    local hasNext = path ~= nil and self:NextShown()
    place(self.nextBlock, hasNext, hasNext and self:LayoutNext(width) or nil)
    -- The Profit tab, while its state has a list: titles over the list. The
    -- list is as tall as its rows there and the chosen recipe stands right
    -- under it: both are placed once it is drawn (RenderList), until then it
    -- keeps the height it had (Modules/UI/ProfitTab.lua).
    local listHeight
    if self.profitHead then
        if self.tab == "profit" and self.profitHeadShown then
            y, listHeight = LazyProf.ProfitTab:Layout(self, y, STATUS_CENTER)
        else
            LazyProf.ProfitTab:Hide(self)
        end
    end
    -- The History tab the same way.
    if self.historyHead then
        if self.tab == "history" then
            y, listHeight = LazyProf.HistoryTab:Layout(self, y, STATUS_CENTER)
        else
            LazyProf.HistoryTab:Hide(self)
        end
    end
    if LazyProf.OrderTab then y = LazyProf.OrderTab:Layout(self, y) end
    place(self.listTitle, self.listTitleShown)

    -- (The list's box starts LIST_GAP under the header.)
    local listTop = y + LIST_GAP + LIST_BOX_INSET
    self.list.frame:ClearAllPoints()
    self.list.frame:SetPoint("TOPLEFT", body, "TOPLEFT", LIST_LEFT, -listTop)
    if listHeight then
        self.list.frame:SetPoint("TOPRIGHT", body, "TOPRIGHT", -LIST_RIGHT, -listTop)
        self.list.frame:SetHeight(listHeight)
    else
        self.list.frame:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -LIST_RIGHT, LIST_BOTTOM)
    end
    self.list:SetWidth(math.max(100, width - LIST_LEFT - LIST_RIGHT - 4))
end

-- Showing and hiding -------------------------------------------------------------

-- Bring the built window in line with the mode it is in: size, layout.
function GuideWindow:ApplyMode()
    if self.sized ~= SizedAs(self) then
        self:ApplySize()
    end
end

-- Show the open profession's path (or its "no data" notice), docked.
function GuideWindow:DisplayLive()
    self.mode = "live"
    self.liveKey = self.livePath and self.livePath.professionKey or LazyProf.Client:GetLine()
    self:SetPath(self.livePath)
    self.notice = self.liveNotice
    if not LazyProf.db.profile.openWithProfession then
        self:Hide()
        return
    end
    self:Build()
    self.frame.showsNotice = (self.notice ~= nil) or nil
    self:ApplyMode()
    self:Render()
    LazyProf.PanelShell:Show(self.frame)
end

-- Planning (or the history alone) is shown and no profession window has just opened over it: what
-- the open profession has to show is kept, not shown. When one has just
-- opened (dockPending), planning is set aside now that there is something to
-- dock with.
local function PlanningKeepsTheWindow(self)
    if not Undocked(self) then return false end
    if not self.dockPending then return true end
    self.dockPending = false
    if self.mode == "history" then return false end   -- (a tab of the docked window: nothing to go back to)
    if self.kept then
        self.planning, self.kept = nil, nil   -- (only the docked window, kept: not a view to go back to)
    else
        self.returnToPlanning = true
    end
    return false
end

-- A live path arrived (the profession window is open). While planning is
-- shown it is only kept: planning stays until the player closes it.
function GuideWindow:Update(path)
    self.livePath, self.liveNotice = path, nil
    if PlanningKeepsTheWindow(self) then return end
    self:DisplayLive()
end

-- The open profession has no recipe data: say so instead of showing a path.
function GuideWindow:ShowNotice(text)
    self.livePath, self.liveNotice = nil, text
    if PlanningKeepsTheWindow(self) then return end
    self:DisplayLive()
end

-- The planner may not plan (no auction addon, no auction data, a Self-Found
-- character): the notice says why, and the merchant panel has no path to
-- shop for any more.
function GuideWindow:ShowRequirementNotice(text)
    self:DropShoppingPath()
    self:ShowNotice(text)
end

-- No path to shop for any more: an open merchant panel drops its rows now,
-- not at its next refresh.
function GuideWindow:DropShoppingPath()
    self.shoppingPath = nil
    if LazyProf.MerchantPanel and LazyProf.Client:IsMerchantOpen() then
        LazyProf.MerchantPanel:Refresh()
    end
end

-- There is no path for the open profession (and no notice): the live view
-- goes; a planning view is not touched.
function GuideWindow:HideLive()
    self.livePath, self.liveNotice = nil, nil
    if Undocked(self) then return end
    self:SetPath(nil)
    self.notice = nil
    self:Hide()
end

function GuideWindow:Hide()
    if not self.frame then return end
    self.frame.showsNotice = nil
    self.hidingSelf = true
    LazyProf.PanelShell:Hide(self.frame)
    self.hidingSelf = nil
    ClosePanels()
end

function GuideWindow:IsShown()
    return self.frame ~= nil and self.frame:IsShown()
end

-- A profession window opened: the window docks and shows that profession
-- as soon as its path (or its "no data" notice) arrives through Update /
-- ShowNotice. A planning view is set aside then and comes back when the
-- profession window closes. Until then planning stays as it is.
function GuideWindow:OnProfessionOpened()
    if (self.mode == "history" or self.mode == "planning" and self.planning)
            and LazyProf.db.profile.openWithProfession then
        self.dockPending = true
    end
end

-- Does the docked window stay when the profession window closes? The setting,
-- and it is on screen (or combat alone hides it) with a profession to show.
local function StaysOpen(self)
    local frame, profile = self.frame, LazyProf.db.profile
    if not (profile.stayOpen and profile.openWithProfession and frame and self.mode == "live") then return false end
    if frame.userClosed or not self.liveKey then return false end
    return (frame:IsShown() or frame._wasShownBeforeCombat or frame._pendingShow) and true or false
end

-- The docked window becomes a planning view of what it shows: nothing is
-- planned again, and a planning view that was set aside makes room for it.
function GuideWindow:KeepOpen()
    local frame = self.frame
    self.kept = { left = frame:GetLeft(), top = frame:GetTop(), width = frame:GetWidth(), height = frame:GetHeight(),
        live = self.liveKey }
    self.planning = { profKey = self.liveKey, path = self.path, notice = self.notice }
    self.returnToPlanning = false
    self:DisplayPlanning()
end

-- The profession window closed: the window stays (the setting), goes back to
-- the planning view that was set aside, or hides. Planning opened on top of
-- the profession window stays.
function GuideWindow:OnProfessionClosed()
    self.livePath, self.liveNotice = nil, nil
    self.dockPending = false
    if Undocked(self) then return end
    if StaysOpen(self) then
        self:KeepOpen()
        return
    end
    if self.returnToPlanning and self.planning then
        self.returnToPlanning = false
        -- Closing the docked window (its close button) does not close the
        -- planning view that was set aside.
        if self.frame then self.frame.userClosed = nil end
        self:DisplayPlanning()
        return
    end
    self:SetPath(nil)
    self.notice = nil
    self:Hide()
end

-- Planning ---------------------------------------------------------------------

-- Open the window undocked on a profession (minimap button, addon
-- compartment, /lp browse, or the header's profession dropdown).
function GuideWindow:OpenPlanning(profKey)
    if InCombatLockdown() then return end
    self:Build()
    -- Opening planning is a user action: panels closed earlier may show again.
    self.frame.userClosed = nil
    LazyProf.PanelShell:ResetClosedForPlanning()
    self.returnToPlanning = false
    self.dockPending = false
    -- (Another profession chosen in a window kept open: it stays where it is.)
    if self.kept then self.kept.live = nil end
    self.mode = "planning"
    self:LoadPlanning(profKey, "planning opened")
end

-- Calculate the planning path of a profession and show it.
function GuideWindow:LoadPlanning(profKey, reason)
    local planFromOne = LazyProf.CharStore:Get().planFromOne
    local fromOne = planFromOne and planFromOne[profKey] or false
    if fromOne and (PlanningAtCap(profKey) or self.kept and self.kept.live == profKey) then fromOne = false end
    local path, noticeKey = LazyProf.Pathfinder:CalculateForProfession(profKey, {
        planFromOne = fromOne,
        reason = reason,
    })
    local info = LazyProf.Constants.PROFESSIONS[profKey]
    local requirement = noticeKey and LazyProf.GuideText.RequirementNotice(noticeKey)
    if requirement then
        -- No plan for this character at all: nothing to shop for either.
        self:DropShoppingPath()
    end
    self.planning = {
        profKey = profKey,
        path = path,
        notice = requirement
            or ((not path) and ("No recipe data for " .. (info and info.name or tostring(profKey)) .. " yet.") or nil),
    }
    if self.mode == "planning" then
        self:DisplayPlanning()
    end
end

function GuideWindow:DisplayPlanning()
    local planning = self.planning
    if not planning then return end
    self.mode = "planning"
    self:Build()
    self:SetPath(planning.path)
    self.profKey = planning.profKey
    self.notice = planning.notice
    self.frame.showsNotice = (self.notice ~= nil) or nil
    self:ApplyMode()
    self:Render()
    LazyProf.PanelShell:Show(self.frame)
end

-- Plan the shown profession again (a setting changed, a recipe was learned).
function GuideWindow:RefreshPlanning(reason)
    if not self.planning then return end
    self:LoadPlanning(self.planning.profKey, reason)
end

-- Show the History tab (/lp history, the profession list). A window on screen
-- only changes its tab. Else it opens undocked with that tab alone: no
-- profession is chosen, nothing is planned, and the merchant panel keeps the
-- list it has. The tab the player chose last stays the choice (chosenTab).
function GuideWindow:OpenHistory()
    if InCombatLockdown() or not HistoryOn() then return end
    if self:IsShown() then
        self:SelectTab("history")
        return
    end
    self:Build()
    self.frame.userClosed = nil
    self.planning, self.kept = nil, nil
    self.returnToPlanning = false
    self.dockPending = false
    self:SetPath(nil)
    self.notice = nil
    self.frame.showsNotice = nil
    self.mode = "history"
    self:ApplyMode()
    self:Render()
    LazyProf.PanelShell:Show(self.frame)
end

-- Close the planning view, or the history alone (its close button, or Escape). With a profession
-- window open the window goes back to being that window's, closed until it is
-- opened again.
function GuideWindow:ClosePlanning()
    if not self.frame then return end
    self.planning, self.kept = nil, nil
    self.returnToPlanning = false
    self.dockPending = false
    if LazyProf.Client:IsOpen() and (self.livePath or self.liveNotice) then
        self.mode = "live"
        self:SetPath(self.livePath)
        self.notice = self.liveNotice
        self.frame.userClosed = true
    else
        self.mode = nil
        self:SetPath(nil)
        self.notice = nil
    end
    self:Hide()
end

-- Escape hid the window. Docked, that is its close button, and a planning view
-- that was set aside goes too: everything is closed.
function GuideWindow:OnEscape()
    if Undocked(self) then
        self:ClosePlanning()
        return
    end
    self.planning = nil
    self.returnToPlanning = false
    self.dockPending = false
    LazyProf.PanelShell:Close(self.frame)
    ClosePanels()
end

-- "Plan from skill 1": a what-if for a profession the character has.
function GuideWindow:OnPlanFromOne(checked)
    if not self.planning then return end
    local store = LazyProf.CharStore:Get()
    store.planFromOne = store.planFromOne or {}
    store.planFromOne[self.planning.profKey] = checked or nil
    if self.kept then self.kept.live = nil end
    self:LoadPlanning(self.planning.profKey, "plan from skill 1 changed")
end

-- Redraw from the stored path (stock changed, a setting changed). A hidden
-- window (combat hides it) is redrawn when it shows again.
function GuideWindow:Refresh()
    if not self.frame then return end
    if self.frame:IsShown() then
        self.needsRender = nil
        self:Render()
    else
        self.needsRender = true
    end
end

-- Does the Crafts tab show a run whose crafted item is `itemId` with the
-- question mark in place of its icon (the item's data had not arrived when
-- the tab was drawn)? Then that data's arrival is worth a redraw
-- (LazyProf:OnItemInfoReceived). The Shopping tab shows no runs, and the
-- Crafts tab is drawn afresh when it is chosen. (While a recipe search hides
-- the runs it still asks: clearing the search draws the tab from the view
-- in hand, which the redraw has brought up to date.) The same goes for an
-- other recipe the Other recipes panel shows, whichever tab is chosen: the
-- redraw draws the panel too.
function GuideWindow:WaitsForIcon(itemId)
    if self:HistoryShown() and LazyProf.HistoryTab:WaitsFor(self, itemId) then return true end
    local other = LazyProf.OtherRecipes
    if self.frame and other and other:WaitsForIcon(itemId) then return true end
    local view = self.view
    if not (self.frame and view and view.path) or self.tab ~= "path" then return false end
    for _, stage in ipairs(view.stages or {}) do
        if stage.iconMissing and stage.recipe and stage.recipe.itemId == itemId then
            return true
        end
    end
    return false
end

-- Does a window on screen show the History tab?
function GuideWindow:HistoryShown()
    return self.tab == "history" and self:IsShown()
end

-- Does a window on screen show the Profit tab, or the shopping order with a
-- recipe in it: something that follows prices, stock and item data? (A hidden
-- window asks for the state again when it shows.)
function GuideWindow:ProfitShown()
    if not (self.frame and self.frame:IsShown()) then return false end
    if self.tab ~= "profit" and not (self.orderShown and self.orderCount > 0) then return false end
    return self:ProfitProfession() ~= nil
end

-- Does the Profit tab (or the shopping order) show `itemId` without its icon
-- or its price (the item's data had not arrived when it was drawn)? Then its
-- arrival is worth a redraw, never a judgement of its own (LazyProf:ProfitItemInfo).
function GuideWindow:ProfitWaitsForIcon(itemId)
    if not (self.list and self:ProfitShown()) then return false end
    for _, row in ipairs(self.list.rows or {}) do
        local desc = row.desc or {}
        if desc.itemId == itemId and not desc.icon then return true end
    end
    if self.orderShown then return LazyProf.OrderTab:WaitsFor(self, itemId) end
    return LazyProf.ProfitTab:WaitsFor(self, itemId)
end

-- Drawing ------------------------------------------------------------------------

-- Put the target the shown path was planned for on the slider and in the
-- box. Not while the player has the handle (a bag update redraws the window
-- in the middle of a drag); in the box the digits the player is typing stay,
-- and the target is what the box goes back to when it is left. `value`: a
-- target in force that differs from the path's (a commit that needed no new
-- path).
function GuideWindow:ShowTarget(value)
    -- (Asking can end a hold and plan again: the target is read after it.)
    if not self.frame or self.slider:IsHeld() then return end
    local target = self.target
    if not target then return end
    self.slider:SetRange(target.min, target.max, value or target.value)
    self.slider:SetEnabled(target.enabled)
    self.sliderMin:SetText(target.leftLabel)
    self.sliderMax:SetText(target.rightLabel)
    self.targetInput:SetValue(self.slider:GetValue(), true)
end

function GuideWindow:Render()
    if not self.frame then return end
    -- Asked before anything is worked out: a drag of the slider whose release
    -- was not heard ends here and commits like a release, which plans and
    -- draws again. What follows then draws the path that brought, not the
    -- one this redraw started with.
    self.slider:IsHeld()
    local Views = LazyProf.GuideViews
    local profile = LazyProf.db.profile
    self:ApplyTabs()
    local view = self:ComputeView()
    self.view = view
    local path = view.path
    -- The Other recipes panel follows the plan to the run it is about now,
    -- or closes: before the rows are built, which draw that run's button
    -- pressed.
    if LazyProf.OtherRecipes then
        LazyProf.OtherRecipes:Refresh()
    end

    local header = Views.Header(view)
    self.frame.title:SetText(header.title)
    self.status:SetText(header.status)
    LazyProf.Widgets.SetButton(self.moreBtn, (path and view.advanced) and "Fewer options" or "More options")

    if path then
        self.marginBox:SetChecked(profile.useMargin)
        self.marginBox:SetLabel(string.format("Plan %d%% extra crafts for bad luck", profile.marginPercent or 15))
        self.sellingDropdown:SetText(SellingText(profile.saleValueMode))
        self.prices:SetText(header.priceText)
        self.prices:SetTextColor(header.priceColor[1], header.priceColor[2], header.priceColor[3])
        -- (The what-if's row, planning only, is chosen by LayoutOptions.)
        self.fromOneBox:SetChecked(path.planFromOne)
        self.hideOwnedBox:SetChecked(view.hideOwned)
    end
    if self.mode == "planning" then
        local info = LazyProf.Constants.PROFESSIONS[self.profKey or ""]
        self.professionDropdown:SetText(info and info.name or "Profession")
    end

    self.target = path and Views.Target(view) or nil
    self:ShowTarget()
    self:FillCost(Views.CostBoxes(view))
    self:FillNext(path and Views.NextStep(view) or nil)

    -- The list's title is known before the header is laid out: it takes room.
    local rows, title = self:TabRows()
    self:SetListTitle(title)
    self:Layout()
    self:RenderList(rows)
    -- (Once a path and its stock, after a quiet moment; Profit and History show none of it.)
    if self.tab ~= "profit" and self.tab ~= "history" and LazyProf.ScheduleGreenOffer then
        LazyProf:ScheduleGreenOffer(self.path)
    end
end

-- Draw the list. Before it the order's list keeps what is being typed in it,
-- after it goes on; the Profit tab's titles go over the columns drawn, its
-- list gets the height of its rows and the chosen recipe its place under it.
-- The frame about green recipes comes and goes above the plan by itself: in a
-- scrolled list the plan's rows stay where they are on screen. At the top the
-- list stays at its top, so an offer is seen.
function GuideWindow:RenderList(rows, toTop)
    local OrderTab = LazyProf.OrderTab
    if OrderTab then OrderTab:BeforeRender(self) end
    local list, card = self.list, LazyProf.GuideViews.GREEN_CARD
    local scroll, green = list.frame:GetVerticalScroll() or 0, list:CardRoom(card)
    -- (Only between two drawings of the same profession's plan.)
    local drawn = self.tab == "path" and self.path and (tostring(self.mode) .. " " .. self.path.professionKey) or nil
    local same = drawn ~= nil and drawn == self.planDrawn
    self.planDrawn = drawn
    list:Render(rows, toTop)
    local moved = list:CardRoom(card) - green
    if same and not toTop and scroll > 0 and moved ~= 0 then list:ScrollTo(scroll + moved) end
    if OrderTab then OrderTab:AfterRender(self) end
    if self.tab == "profit" and self.profitHeadShown and LazyProf.ProfitTab then
        LazyProf.ProfitTab:PlaceUnder(self)
    elseif self.tab == "history" and LazyProf.HistoryTab then
        LazyProf.HistoryTab:PlaceUnder(self)
    end
end

-- Put a list title (Views.ListTitle) over the list. Returns true when that
-- shows or hides the title (the header is then laid out again).
function GuideWindow:SetListTitle(title)
    local block = self.listTitle
    block.title:SetText(title.title or "")
    block.right:SetText(title.right or "")
    local shown = (title.title or "") ~= ""
    local changed = shown ~= self.listTitleShown
    self.listTitleShown = shown
    return changed
end

-- Callbacks the rows use.
function GuideWindow:Context()
    if self.ctx then return self.ctx end
    local function rowKey(stage)
        return LazyProf.GuideViews.RowKey(stage)
    end
    -- The run's place among the runs of its recipe in the list shown.
    local function placeOf(stage)
        local view = self.view
        return LazyProf.GuideViews.RunPlaces(view and view.stages)[stage] or 1
    end
    self.ctx = {
        -- A click on a step: `open` is the state it asks for. One step is
        -- open at a time: opening one closes the one that was open.
        onToggleExpand = function(stage, open)
            for key in pairs(self.expanded) do self.expanded[key] = nil end
            if open then
                self.expanded[rowKey(stage)] = placeOf(stage)
            end
            self:RenderTab()
        end,
        -- (Without a skill of its own: the skill the plan on screen starts from,
        -- not that of whatever profession window is open.)
        onShowRecipe = function(recipe, skill)
            if LazyProf.RecipeDetails then
                local path = self.path
                LazyProf.RecipeDetails:Show(PlannedRecipe(path, recipe), skill or (path and path.actualSkill))
            end
        end,
        -- "Compare" and "Other recipes": the panel of the run's other
        -- recipes beside the window (when it is there); asking for the run
        -- it shows closes it. The tab is drawn again: the run's button is
        -- pressed while the panel shows it.
        onOtherRecipes = function(stage)
            if LazyProf.OtherRecipes then
                LazyProf.OtherRecipes:Toggle(stage)
                self:RenderTab()
            end
        end,
        -- "Use": pin the recipe over the run's range and plan again at once.
        -- An open run stays open under its new recipe: the open state (its
        -- place) moves to that recipe's key, so one step is still the only
        -- one open. A closed run opens nothing.
        onUseAlternative = function(stage, alt)
            local stored = self.expanded[rowKey(stage)]
            local place = placeOf(stage)
            if stored == place or (stored == true and place == 1) then
                for key in pairs(self.expanded) do self.expanded[key] = nil end
                self.expanded[rowKey({ kind = "craft", recipe = alt.recipe })] = place
            end
            LazyProf.Pathfinder:PinRange(self.path.professionKey, stage.from, stage.to, alt.recipe.id)
            self:Recalculate("recipe pinned")
        end,
        -- "I craft it" / "I buy it": a choice per character and item. It
        -- changes the shopping list (and with it the cost), never the path.
        onCraftChoice = function(row, choice)
            LazyProf.CharStore:Get().craftChoices[row.itemId] = choice
            LazyProf:ReconsiderGreenOffers()
            self:Render()
        end,
        -- The offer of green recipes taken ("yes"), or turned down or taken
        -- back ("no"): kept per character and profession.
        onGreen = function(answer)
            LazyProf.Pathfinder:SetGreen(self.path.professionKey, answer)
            self:Recalculate("green recipes")
        end,
        onResetPin = function(stage)
            for _, skill in ipairs(stage.pinnedAt or { stage.from }) do
                LazyProf.Pathfinder:UnpinAt(self.path.professionKey, skill)
            end
            self:Recalculate("pin removed")
        end,
    }
    return self.ctx
end

-- Rows of the selected tab, and the title over them (Views.ListTitle).
function GuideWindow:TabRows()
    local Views = LazyProf.GuideViews
    local view = self.view or {}
    if self.tab == "profit" then
        return self:ProfitRows()
    end
    if self.tab == "history" then return LazyProf.HistoryTab:Rows(self) end
    if self.orderShown then
        local key = self:ProfitProfession()
        ShoppingShown(self, "order", key)
        return LazyProf.OrderTab:Rows(self, key), {}
    end
    if self.tab == "shopping" then ShoppingShown(self, "path") end   -- (also when there is only a notice)
    if not view.path then
        return { { kind = "line", height = 26, text = self.notice or "", color = { 0.8, 0.8, 0.8 }, wrap = true } },
            Views.ListTitle(view, self.tab)
    end
    view.otherRecipesFrom = OtherRecipesFrom()
    local ctx = self:Context()
    if self.tab == "shopping" then
        return Views.Shopping(view, ctx), Views.ListTitle(view, "shopping")
    end
    -- The search acts only while its box is there (More options).
    if view.advanced and self.search ~= "" then
        local prof = LazyProf.Professions:Get(view.path.professionKey)
        local matches = Views.SearchRecipes(prof and prof.recipes or {}, self.search)
        return Views.SearchResults(matches, ctx), Views.ListTitle(view, "path", #matches)
    end
    return Views.Path(view, ctx), Views.ListTitle(view, "path")
end

-- Rows of the Profit tab and the title over them: the one place they are
-- asked for, only while the Profit tab is shown (Render and RenderTab, never
-- while the window is hidden: Refresh waits for it to show). The state is
-- asked of Profit:TabState here alone; the chosen recipe comes from the same
-- answer (ProfitTab:Rows). The tab has no list title of its own.
function GuideWindow:ProfitRows()
    local key = self:ProfitProfession()
    if not (key and LazyProf.ProfitTab and LazyProf.Profit and LazyProf.ProfitView) then
        -- (Nothing a click reads may stay from an earlier judgement.)
        self.profitHeadShown = false
        self.profitState, self.profitPrefs = nil, nil
        return {}, {}
    end
    return LazyProf.ProfitTab:Rows(self, key)
end

function GuideWindow:RenderTab(toTop)
    if not self.frame then return end
    if self:ApplyOrder() then
        -- (The first recipe came, or the last one went: another list, another top.)
        self:Render()
        return
    end
    local rows, title = self:TabRows()
    -- A title (or the line before the list) that comes or goes moves the list.
    local hadNext = self.nextBlock:IsShown()
    -- (Profit, History and the order follow their state: laid out at every redraw.)
    if self:SetListTitle(title) or hadNext ~= (self:NextShown() and true or false) or self.tab == "profit"
            or self.tab == "history"
            or self.orderShown then
        self:Layout()
    end
    self:RenderList(rows, toTop)
end

-- Select a tab: it becomes the player's choice (chosenTab); the tab shown is
-- the one that stands for it in the strip (ApplyTabs). At the cap Profit
-- stands where Crafts stands below it: a click on Profit there keeps a choice
-- of Profit as it is and makes any other choice Crafts. fromClick: the player
-- chose it (the choice is remembered per character; nothing else saves it).
function GuideWindow:SelectTab(key, fromClick)
    local choice = self.TABS[TabIndex(key)].key
    -- (The strip the player clicked on is the one drawn last.)
    local strip = self.shownTabs
    if choice == "profit" and fromClick and strip and not Contains(strip, "path") then
        choice = (self.chosenTab == "profit") and "profit" or "path"
    end
    self.chosenTab = choice
    if fromClick then
        LazyProf.CharStore:Get().lastTab = choice
    end
    if not self.frame then
        self.tab = ShownTab(choice, self:ShownTabs())
        return
    end
    self:Render()
    self.list.frame:SetVerticalScroll(0)
end

-- Header controls -----------------------------------------------------------------

-- A new path is needed. The live path is the planner's (LazyProf:Recalculate
-- brings it back through Update); planning calculates its own.
function GuideWindow:Recalculate(reason)
    if self.mode == "planning" then
        if not self.planning then return end
        -- The target and the pins are the profession's, whichever view set
        -- them: when the planned profession is the one whose window is open,
        -- its path and the arrow are planned again too (LazyProf:Recalculate
        -- refreshes planning as well).
        if LazyProf.Client:IsOpen() and self.planning.profKey == LazyProf.Professions.active then
            LazyProf:Recalculate(reason)
        else
            self:LoadPlanning(self.planning.profKey, reason)
        end
        return
    end
    LazyProf:Recalculate(reason)
end

-- A setting that is one for every path changed: the shown path is planned
-- again, and so is the open profession's when planning is shown.
local function PlanEverythingAgain(self, reason)
    if self.mode == "planning" and LazyProf.Client:IsOpen() then
        LazyProf:Recalculate(reason)
        return   -- LazyProf:Recalculate refreshes planning too
    end
    self:Recalculate(reason)
end

-- A target was committed (the box, or the slider let go): store the value
-- (clamped) and plan again when it changed. Returns the value in force so the
-- box and the slider show the correction.
function GuideWindow:OnTargetCommit(value)
    local path = self.path
    if not path then return nil end
    local target = LazyProf.Pathfinder:SetTargetSkill(path.professionKey, value, path.actualSkill, path.milestones)
    if target ~= path.targetSkill then
        self:Recalculate("target changed")
    end
    return target
end

-- The slider's handle was let go at a new value. A new path redraws the
-- header; without one (the value was corrected back to the target in force)
-- the handle and the box are put on the target here. The box shows it even
-- if it still has the keyboard: the slider was used last, and moving it
-- already replaced whatever was typed.
function GuideWindow:OnSliderReleased(value)
    local target = self:OnTargetCommit(value)
    if target then
        self:ShowTarget(target)
        self.targetInput:SetValue(self.slider:GetValue())
    end
end

-- "More options" / "Fewer options": remembered in the settings.
function GuideWindow:OnMoreOptions()
    local profile = LazyProf.db.profile
    profile.showAdvanced = not profile.showAdvanced
    self:Render()
end

-- What crafts are counted as selling for changes which recipes are cheapest.
function GuideWindow:OnSelling(value)
    self.sellingDropdown:SetText(SellingText(value))
    if LazyProf.db.profile.saleValueMode == value then return end
    LazyProf.db.profile.saleValueMode = value
    PlanEverythingAgain(self, "sale value change")
end

-- The margin changes counts and costs, never the recipes: no new path needed.
function GuideWindow:OnMargin(checked)
    LazyProf.db.profile.useMargin = checked and true or false
    self:Render()
    self:RefreshMerchant()
end

function GuideWindow:OnSearch(text)
    self.search = text or ""
    self.state.search = self.search
    self:RenderTab(true)
end
