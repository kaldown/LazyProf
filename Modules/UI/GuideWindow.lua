-- Modules/UI/GuideWindow.lua
-- The LazyProf window: one framed window with two tabs, Crafts and Shopping,
-- (and Profit, see below) under a shared header that answers how far (the target: a number box and a
-- slider from the real skill to the last cap) and what it costs (three boxes
-- that read as one sum: You spend - Back from selling = Net cost).
-- Everything else in the header - spare crafts, what crafts are
-- counted as selling for, where prices come from, the recipe search, "Hide
-- what I have" - is behind the "More options" switch.
--
-- There is one window. It has two modes:
--   live      docked beside the open profession window, showing its path
--   planning  undocked, for any profession picked from the minimap button, the
--             addon compartment or /lp browse; a profession dropdown and, with
--             More options, for a profession the character has, a "plan from
--             skill 1" what-if appear in the header; Escape closes it
-- A profession window that opens docks the window and shows that profession;
-- when it closes the window goes back to the planning view it had, or hides.
-- Planning opened while a profession window is open stays until it is closed.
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
--   profitHead  Profit tab: its head (Modules/UI/ProfitTab.lua), while the
--               profit state has a list; its status row takes the status
--               line's place (the window's status is hidden on that tab)
--   listTitle   the title over the list (Views.ListTitle) with a rule under
--               it; hidden while there is none
-- The list itself sits in a dark box (listBox) a little larger than it.
--
-- The path is never planned again while the slider's handle is moved: moving
-- only rewrites the number in the box, letting go commits once.
--
-- This file only places widgets and passes clicks on. What each tab shows is
-- built as plain data by Modules/Guide/Views.lua from the stages of the path
-- (Modules/Guide/Stages.lua) and drawn by Widgets/RowList.lua. Position,
-- closed state and combat hide/restore belong to Widgets/PanelShell.lua.
-- The Profit tab (WoW Forever, the option profile.profit.view, a profession
-- the character has): below the profession's cap the tabs are Crafts,
-- Shopping, Profit; at the cap Profit, Shopping (leveling is over). The cap is
-- read from the character's skill against the profession's last milestone,
-- never from the path (a notice has none). The leveling top - target row,
-- cost, the line before the list, the More options switch and frame - is not
-- shown on Profit, nor on Shopping at the cap. ShownTabs says which tabs show;
-- Render applies it and moves a tab that is not shown to one that is.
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
local DEFAULT_WIDTH = 460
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
local COST_OPERATOR_COLOR = { 0.85, 0.85, 0.85 } -- the signs: lighter than the grey notes
local COST_OPERATOR = 16          -- the room of a sign between two boxes
local COST_GAP = 4                -- between a box and a sign
local COST_WEIGHTS = { spend = 1.15, back = 0.95, net = 1.2 }   -- shares of the row
local COST_PAD_X, COST_PAD_Y = 8, 6   -- inside a box
local COST_LINE = 12              -- a caption, note or footnote line (body font)
local COST_AMOUNT_LINE = 16       -- an amount in the strong font
local COST_TOTAL_LINE = 20        -- an amount in the total font
local COST_SPACING = 2            -- between the lines of a box, and between footnotes
local COST_NOTE_GAP = 6           -- between a note's label and its amount on one line
local COST_FOOT_TOP = 4           -- between the boxes and the first footnote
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

local GOLD = { 1, 0.82, 0 }
local WHITE = { 1, 1, 1 }
local GREY = { 0.7, 0.7, 0.7 }

-- Tabs by index (the order shown is ShownTabs'). key names the tab in saved
-- data. (A tab saved by an older build as "guide" or "steps" is not in the
-- list and opens the first.) Every client family gets a button per tab; the
-- Profit button stays hidden where there is no Profit tab (Classic clients,
-- the option off), and the two others keep the anchors the tab widget gave.
GuideWindow.TABS = {
    { key = "path", label = "Crafts" },   -- (key kept: stored as lastTab)
    { key = "shopping", label = "Shopping" },
    { key = "profit", label = "Profit" },
}

-- What the crafts are counted as selling for, in the order of the dropdown.
local SELLING = {
    { value = SALE_MODE.VENDOR, text = "Vendor" },
    { value = SALE_MODE.AUCTION, text = "Auction house" },
    { value = SALE_MODE.NONE, text = "Do not count" },
}

GuideWindow.frame = nil
GuideWindow.mode = nil        -- "live" | "planning"
GuideWindow.path = nil        -- the path shown (the live one, or planning's)
GuideWindow.livePath = nil    -- the open profession's path, also while planning is shown
GuideWindow.liveNotice = nil  -- its "no recipe data" text
GuideWindow.planning = nil    -- { profKey, path, notice } while a planning view exists
GuideWindow.shoppingPath = nil   -- the last path shown that is not a what-if, kept after the window closes (merchant panel)
GuideWindow.returnToPlanning = false   -- planning was set aside for a profession window
GuideWindow.dockPending = false        -- a profession window opened over planning; its path has not arrived yet
GuideWindow.profKey = nil
GuideWindow.notice = nil      -- text shown instead of a path (no recipe data)
GuideWindow.tab = "path"       -- the tab shown (ApplyTabs: the choice in the strip shown)
GuideWindow.chosenTab = nil   -- the player's choice: "path" | "shopping" | "profit" (nil: path)
GuideWindow.target = nil      -- Views.Target of the view drawn last (the slider's model)
GuideWindow.cost = { boxes = {}, operators = {}, footnotes = {} }   -- Views.CostBoxes of the view drawn last
-- The cost block's frames, made as they are needed:
--   costBoxes[i]      { frame, caption, amount, notes = { { label, amount } } }
--                     (a note that is only a text uses its label; its amount is hidden)
--   costOperators[i]  the sign after box i
--   costFoot[i]       footnote i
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
    if self.path and self.slider then
        self.slider:IsHeld()
    end
    local key = path and path.professionKey or nil
    if key ~= self.profKey then
        self.profKey = key
        UseState(self, key)
        CloseOtherRecipes()
    end
    self.path = path
    -- The merchant panel shops for the path shown last, but never for the
    -- "Plan from skill 1" what-if: its runs below the real skill are done and
    -- the rest is not the plan the character follows.
    if path and not path.planFromOne then
        self.shoppingPath = path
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

-- For the merchant panel: the shopping rows of the path the window showed
-- last (never the "Plan from skill 1" what-if) - the whole path's list -
-- worked out from the stock as it is now.
-- Returns the rows and a name for the list (the profession); nil when no
-- path was shown this session.
function GuideWindow:MerchantRows()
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
    return false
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

local function ProfitOn()
    local profit = LazyProf.db.profile.profit
    return (profit and profit.view and LazyProf.ClientFamily == "forever") and true or false
end

-- The profession the Profit tab is about, or nil when there is none: the
-- option on, WoW Forever, and a profession the character has. Docked: the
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
-- the Profit option decides whether a saved "Plan from skill 1" is used.
local function PlanningAtCap(profKey)
    if LazyProf.ClientFamily ~= "forever" then return false end
    if (LazyProf.Client:ProfessionRank(profKey) or 0) <= 0 then return false end
    return AtCapIn("planning", profKey)
end

-- With the Profit view on, "Plan from skill 1" is not offered at the cap and
-- a saved what-if is not used there (it stays saved; switching the option
-- off brings it back).
local function PlanningAtProfitCap(profKey)
    return ProfitOn() and PlanningAtCap(profKey)
end

-- The tab keys the strip shows, left to right.
function GuideWindow:ShownTabs()
    local key = self:ProfitProfession()
    if not key then return { "path", "shopping" } end
    if self:AtCap(key) then return { "profit", "shopping" } end
    return { "path", "shopping", "profit" }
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
    -- The leveling top: not on Profit, nor on Shopping at the cap.
    self.levelingTop = not (tab == "profit" or (tab == "shopping" and not Contains(shown, "path")))
    return shown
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
    -- Planning: closes the planning view.
    frame.closeBtn:SetScript("OnClick", function()
        if self.mode == "planning" then
            self:ClosePlanning()
        else
            PanelShell:Close(frame)
            CloseOtherRecipes()
        end
    end)
    frame:HookScript("OnHide", function(f)
        -- A drag of the slider cut short by the window going away (combat,
        -- closing) leaves no trace: the handle and the box go back to the
        -- target the path was planned for.
        self:ShowTarget()
        -- Escape (planning only, see SetEscapeCloses) hides the frame
        -- directly: treat it as closing planning. Not when combat or this
        -- file hid it, and not when the frame is merely out of sight because
        -- the whole interface is hidden (it is then still "shown").
        if self.mode == "planning" and not self.hidingSelf and not f._wasShownBeforeCombat and not f:IsShown() then
            self:ClosePlanning()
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
    -- signs and the footnotes, made as they are needed (FillCost)
    local costBlock = Block(body, COST_ROW_TOP)
    self.costBlock = costBlock
    TitleLine(costBlock, MARGIN, MARGIN, MARGIN, MARGIN)
    self.costBoxes, self.costOperators, self.costFoot = {}, {}, {}

    -- Crafts tab: what to do before crafting, framed, under the cost
    local nextBlock = Block(body, NEXT_TOP + NEXT_LINE + 2 * NEXT_PAD_Y + NEXT_BOTTOM)
    self.nextBlock = nextBlock
    nextBlock.box = Widgets.CreateBox(nextBlock, "learn")
    nextBlock.text = nextBlock.box:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
    nextBlock.text:SetJustifyH("LEFT")
    nextBlock.text:SetJustifyV("TOP")
    nextBlock.text:SetWordWrap(true)
    nextBlock.button = Widgets.CreateButton(nextBlock.box, "Shopping list", function()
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
    -- Crafts and Shopping as they are anchored by the tab widget; Profit only
    -- once ShownTabs asks for it (ApplyTabs).
    self.tabs.buttons[TabIndex("profit")]:Hide()
    self.shownTabs = nil
    self.chosenTab = nil

    -- Docked and undocked keep a saved spot and size each.
    PanelShell:Attach(frame, function()
        return self.mode == "planning" and "guidePlanning" or "guide"
    end, {
        anchor = function()
            if self.mode == "planning" then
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

    -- Open on the tab this character chose last (the tab shown for it is
    -- worked out at every Render, against the strip of that moment)
    self:SelectTab(LazyProf.CharStore:Get().lastTab or self.tab)
end

-- Default size: docked, as tall as the profession window, within sensible
-- limits; undocked, a fixed height. The size the player dragged it to wins,
-- raised to the minimum if it was saved when the window could be smaller.
function GuideWindow:ApplySize()
    local height = PLANNING_HEIGHT
    if self.mode ~= "planning" then
        local anchor = LazyProf.Client:AnchorFrame()
        height = anchor and anchor.GetHeight and anchor:GetHeight() or 0
        if not height or height <= 0 then height = MIN_HEIGHT end
        height = math.max(MIN_HEIGHT, math.min(700, height))
    end
    LazyProf.PanelShell:ApplySize(self.frame, DEFAULT_WIDTH, height, MIN_WIDTH, MIN_HEIGHT)
    self.sized = self.mode
    self:Layout()
end

-- Escape closes the window only while it is undocked: docked it follows the
-- profession window. (UISpecialFrames is the client's list of frame names
-- that Escape hides.)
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

-- Box `index` of the cost block: its frame (a box of the widget kit), its
-- caption and its amount, made the first time a cost has that many boxes.
local function CostBox(self, index)
    local box = self.costBoxes[index]
    if box then return box end
    local Widgets = LazyProf.Widgets
    local frame = Widgets.CreateBox(self.costBlock, "plain")
    box = { frame = frame, notes = {} }
    box.caption = frame:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
    box.caption:SetJustifyH("LEFT")
    box.caption:SetJustifyV("TOP")
    box.caption:SetWordWrap(true)
    box.amount = frame:CreateFontString(nil, "OVERLAY", Widgets.Fonts.strong)
    box.amount:SetJustifyH("LEFT")
    box.amount:SetWordWrap(false)
    self.costBoxes[index] = box
    return box
end

-- Note `index` of a box: a label and an amount (a note that is only a text
-- uses the label).
local function CostNote(box, index)
    local note = box.notes[index]
    if note then return note end
    local Widgets = LazyProf.Widgets
    note = {
        label = box.frame:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body),
        amount = box.frame:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body),
    }
    note.label:SetJustifyH("LEFT")
    note.label:SetJustifyV("TOP")
    note.amount:SetJustifyH("RIGHT")
    note.amount:SetWordWrap(false)
    box.notes[index] = note
    return note
end

-- A font string of the cost block (a sign between boxes, a footnote), from
-- `list`, made the first time it is needed.
local function CostText(self, list, index, font)
    local text = list[index]
    if text then return text end
    text = self.costBlock:CreateFontString(nil, "OVERLAY", LazyProf.Widgets.Fonts[font])
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    list[index] = text
    return text
end

-- Put a view's cost (Views.CostBoxes) into the cost block's frames; every
-- text goes through the coin icons. LayoutCost places and sizes them.
function GuideWindow:FillCost(cost)
    local Coins = LazyProf.Widgets.Coins
    self.cost = cost
    local block = self.costBlock
    block.title:SetText(Coins(cost.title or ""))
    block.right:SetText(Coins(cost.right or ""))

    for i, data in ipairs(cost.boxes) do
        local box = CostBox(self, i)
        box.frame:SetStyle(data.strong and "current" or "plain")
        box.caption:SetText(Coins(data.caption or ""))
        SetColor(box.caption, data.strong and GOLD or GREY)
        box.amount:SetText(Coins(data.amount or ""))
        for n, item in ipairs(data.notes) do
            local note = CostNote(box, n)
            if item.text then
                note.label:SetText(Coins(item.text))
                note.label:SetWordWrap(true)
                note.amount:SetText("")
                note.amount:Hide()
            else
                note.label:SetText(Coins(item.label))
                note.label:SetWordWrap(false)
                note.amount:SetText(Coins(item.amount))
                note.amount:Show()
            end
            SetColor(note.label, GREY)
            SetColor(note.amount, GREY)
            note.label:Show()
        end
        for n = #data.notes + 1, #box.notes do
            box.notes[n].label:Hide()
            box.notes[n].amount:Hide()
        end
        box.frame:Show()
    end
    for i = #cost.boxes + 1, #self.costBoxes do
        self.costBoxes[i].frame:Hide()
    end

    for i, sign in ipairs(cost.operators) do
        local op = CostText(self, self.costOperators, i, "large")
        op:SetText(Coins(sign))
        SetColor(op, COST_OPERATOR_COLOR)
        op:Show()
    end
    for i = #cost.operators + 1, #self.costOperators do
        self.costOperators[i]:Hide()
    end

    for i, foot in ipairs(cost.footnotes) do
        local line = CostText(self, self.costFoot, i, "body")
        line:SetWordWrap(true)
        line:SetText(Coins(foot.text or ""))
        SetColor(line, foot.color or GREY)
        line:Show()
    end
    for i = #cost.footnotes + 1, #self.costFoot do
        self.costFoot[i]:Hide()
    end
end

-- Lay a box's content out top down for a box `width` wide and return the
-- height it needs: the caption (wraps when it does not fit), the amount, the
-- notes. The result's amount is in the total font when it fits the inside in
-- it, else in the strong font. A note's label is at the left and its amount
-- at the right; when both do not fit the inside, the amount goes on a line
-- of its own, right-aligned. A note that is only a text wraps. Nothing is cut.
-- (Measured with GetUnboundedStringWidth, and with GetStringHeight
-- once a width is set and wrapping is on: WoW Forever,
-- Blizzard_APIDocumentationGenerated/SimpleFontStringAPIDocumentation.lua:398,
-- 325, SetWordWrap :720.)
local function LayoutCostBox(box, data, width)
    local Widgets = LazyProf.Widgets
    local frame = box.frame
    local inner = math.max(1, width - 2 * COST_PAD_X)
    local y = COST_PAD_Y

    box.caption:ClearAllPoints()
    box.caption:SetWidth(inner)
    box.caption:SetPoint("TOPLEFT", frame, "TOPLEFT", COST_PAD_X, -y)
    y = y + math.max(COST_LINE, box.caption:GetStringHeight() or 0) + COST_SPACING

    local amount, font, line = box.amount, "strong", COST_AMOUNT_LINE
    if data.strong then
        amount:SetFontObject(Widgets.Font("total"))
        if Widgets.OneLineWidth(amount) <= inner then
            font, line = "total", COST_TOTAL_LINE
        end
    end
    amount:SetFontObject(Widgets.Font(font))
    -- (After the font: a font object brings a colour of its own.)
    SetColor(amount, data.amountColor or WHITE)
    amount:ClearAllPoints()
    amount:SetWidth(math.max(inner, math.ceil(Widgets.OneLineWidth(amount))))
    amount:SetPoint("TOPLEFT", frame, "TOPLEFT", COST_PAD_X, -y)
    y = y + line + COST_SPACING

    for n, item in ipairs(data.notes) do
        local note = box.notes[n]
        note.label:ClearAllPoints()
        note.amount:ClearAllPoints()
        note.label:SetWidth(inner)
        note.label:SetPoint("TOPLEFT", frame, "TOPLEFT", COST_PAD_X, -y)
        if item.text then
            y = y + math.max(COST_LINE, note.label:GetStringHeight() or 0) + COST_SPACING
        else
            local amountWidth = math.ceil(Widgets.OneLineWidth(note.amount))
            note.amount:SetWidth(amountWidth)
            if math.ceil(Widgets.OneLineWidth(note.label)) + COST_NOTE_GAP + amountWidth > inner then
                y = y + COST_LINE + COST_SPACING
            end
            note.amount:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -COST_PAD_X, -y)
            y = y + COST_LINE + COST_SPACING
        end
    end
    return y - COST_SPACING + COST_PAD_Y
end

-- Place the cost for a window `width` wide and return the block's height.
-- The boxes share one row from margin to margin, with a sign between two
-- (COST_OPERATOR each) and COST_GAP between the parts; what is left goes to
-- the boxes by COST_WEIGHTS (whole widths, the last box takes what rounding
-- leaves). The boxes of the row are as tall as the tallest. The footnotes
-- span the row under them and wrap.
function GuideWindow:LayoutCost(width)
    local cost, block = self.cost, self.costBlock
    local boxes, signs = cost.boxes, #cost.operators
    local rowWidth = width - 2 * MARGIN
    local room = rowWidth - signs * COST_OPERATOR - (#boxes + signs - 1) * COST_GAP
    local total = 0
    for _, data in ipairs(boxes) do
        total = total + (COST_WEIGHTS[data.key] or 1)
    end
    local widths, used = {}, 0
    for i, data in ipairs(boxes) do
        if i < #boxes then
            widths[i] = math.floor(room * (COST_WEIGHTS[data.key] or 1) / total)
            used = used + widths[i]
        else
            widths[i] = room - used
        end
    end

    local rowHeight = 0
    for i, data in ipairs(boxes) do
        rowHeight = math.max(rowHeight, LayoutCostBox(self.costBoxes[i], data, widths[i]))
    end
    local x = MARGIN
    for i = 1, #boxes do
        local frame = self.costBoxes[i].frame
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", block, "TOPLEFT", x, -COST_ROW_TOP)
        frame:SetSize(widths[i], rowHeight)
        x = x + widths[i] + COST_GAP
        if i <= signs then
            local op = self.costOperators[i]
            op:ClearAllPoints()
            op:SetPoint("CENTER", block, "TOPLEFT", x + COST_OPERATOR / 2, -(COST_ROW_TOP + rowHeight / 2))
            x = x + COST_OPERATOR + COST_GAP
        end
    end

    local y = COST_ROW_TOP + rowHeight
    if #cost.footnotes > 0 then
        y = y + COST_FOOT_TOP
        for i = 1, #cost.footnotes do
            local line = self.costFoot[i]
            line:ClearAllPoints()
            line:SetWidth(rowWidth)
            line:SetPoint("TOPLEFT", block, "TOPLEFT", MARGIN, -y)
            y = y + math.max(COST_LINE, line:GetStringHeight() or 0) + COST_SPACING
        end
        y = y - COST_SPACING
    end
    return y + COST_BOTTOM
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

-- Stack the header's blocks from what is shown and give the list the rest.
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
    -- On the Profit tab the head's status row stands on the status line.
    self.status:SetShown(self.tab ~= "profit")
    advanced = advanced and top
    self.moreBtn:SetShown(path ~= nil and top)
    place(self.optionsFrame, advanced, advanced and self:LayoutOptions() or nil, MARGIN)
    place(self.planRow, self.mode == "planning")
    place(self.targetRow, path ~= nil and self.target ~= nil and top)
    local hasCost = path ~= nil and #self.cost.boxes > 0 and top
    place(self.costBlock, hasCost, hasCost and self:LayoutCost(width) or nil)
    local hasNext = path ~= nil and self:NextShown()
    place(self.nextBlock, hasNext, hasNext and self:LayoutNext(width) or nil)
    -- The Profit tab's head (Modules/UI/ProfitTab.lua), while its state has a list.
    if self.profitHead then
        if self.tab == "profit" and self.profitHeadShown then
            y = LazyProf.ProfitTab:Layout(self, y, STATUS_CENTER)
        else
            self.profitHead:Hide()
        end
    end
    place(self.listTitle, self.listTitleShown)

    -- (The list's box starts LIST_GAP under the header.)
    self.list.frame:ClearAllPoints()
    self.list.frame:SetPoint("TOPLEFT", body, "TOPLEFT", LIST_LEFT, -(y + LIST_GAP + LIST_BOX_INSET))
    self.list.frame:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -LIST_RIGHT, LIST_BOTTOM)
    self.list:SetWidth(math.max(100, width - LIST_LEFT - LIST_RIGHT - 4))
end

-- Showing and hiding -------------------------------------------------------------

-- Bring the built window in line with the mode it is in: Escape, size, layout.
function GuideWindow:ApplyMode()
    self:SetEscapeCloses(self.mode == "planning")
    if self.sized ~= self.mode then
        self:ApplySize()
    end
end

-- Show the open profession's path (or its "no data" notice), docked.
function GuideWindow:DisplayLive()
    self.mode = "live"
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

-- Planning is shown and no profession window has just opened over it: what
-- the open profession has to show is kept, not shown. When one has just
-- opened (dockPending), planning is set aside now that there is something to
-- dock with.
local function PlanningKeepsTheWindow(self)
    if self.mode ~= "planning" then return false end
    if not self.dockPending then return true end
    self.dockPending = false
    self.returnToPlanning = true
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
    if self.mode == "planning" then return end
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
    CloseOtherRecipes()
end

function GuideWindow:IsShown()
    return self.frame ~= nil and self.frame:IsShown()
end

-- A profession window opened: the window docks and shows that profession
-- as soon as its path (or its "no data" notice) arrives through Update /
-- ShowNotice. A planning view is set aside then and comes back when the
-- profession window closes. Until then planning stays as it is.
function GuideWindow:OnProfessionOpened()
    if self.mode == "planning" and self.planning and LazyProf.db.profile.openWithProfession then
        self.dockPending = true
    end
end

-- The profession window closed: back to the planning view that was set
-- aside, else hide. Planning opened on top of the profession window stays.
function GuideWindow:OnProfessionClosed()
    self.livePath, self.liveNotice = nil, nil
    self.dockPending = false
    if self.mode == "planning" then return end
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
    self.mode = "planning"
    self:LoadPlanning(profKey, "planning opened")
end

-- Calculate the planning path of a profession and show it.
function GuideWindow:LoadPlanning(profKey, reason)
    local planFromOne = LazyProf.CharStore:Get().planFromOne
    local fromOne = planFromOne and planFromOne[profKey] or false
    if fromOne and PlanningAtProfitCap(profKey) then fromOne = false end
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

-- Close the planning view (its close button, or Escape). With a profession
-- window open the window goes back to being that window's, closed until it is
-- opened again.
function GuideWindow:ClosePlanning()
    if not self.frame then return end
    self.planning = nil
    self.returnToPlanning = false
    self.dockPending = false
    self:SetEscapeCloses(false)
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
    if LazyProf.RecipeDetails then
        LazyProf.RecipeDetails:Hide()
    end
end

-- "Plan from skill 1": a what-if for a profession the character has.
function GuideWindow:OnPlanFromOne(checked)
    if not self.planning then return end
    local store = LazyProf.CharStore:Get()
    store.planFromOne = store.planFromOne or {}
    store.planFromOne[self.planning.profKey] = checked or nil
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

-- Is the Profit tab the tab shown, in a window on screen? (A hidden window
-- asks for the Profit tab's state again when it shows.)
function GuideWindow:ProfitShown()
    if not (self.frame and self.frame:IsShown() and self.tab == "profit") then return false end
    return self:ProfitProfession() ~= nil
end

-- Does the Profit tab show `itemId` (a reagent row or chip) without its icon
-- (the item's data had not arrived when it was drawn)? Then its arrival is
-- worth a redraw, never a judgement of its own (LazyProf:ProfitItemInfo).
function GuideWindow:ProfitWaitsForIcon(itemId)
    if not (self.list and self:ProfitShown()) then return false end
    for _, row in ipairs(self.list.rows or {}) do
        local desc = row.desc or {}
        if desc.itemId == itemId and not desc.icon then return true end
        for _, chip in ipairs(desc.chips or {}) do
            if chip.itemId == itemId and not chip.icon then return true end
        end
    end
    return false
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
    self.list:Render(rows)
    self:AfterListRender()
end

-- After the list is drawn: the Profit tab opens again a price box a redraw closed.
function GuideWindow:AfterListRender()
    if self.tab == "profit" and self.profitHeadShown and LazyProf.ProfitTab then
        LazyProf.ProfitTab:AfterRender(self)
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
        onShowRecipe = function(recipe, skill)
            if LazyProf.RecipeDetails then
                LazyProf.RecipeDetails:Show(recipe, skill)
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
            self:Render()
        end,
        onResetPin = function(stage)
            LazyProf.Pathfinder:UnpinAt(self.path.professionKey, stage.from)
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
-- asked of Profit:TabState once here; the head's texts come from the same
-- answer (ProfitTab:Rows).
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
    local rows, title = self:TabRows()
    -- A title (or the line before the list) that comes or goes moves the list.
    local hadNext = self.nextBlock:IsShown()
    -- (The Profit tab's head follows its state: laid out at every redraw.)
    if self:SetListTitle(title) or hadNext ~= (self:NextShown() and true or false) or self.tab == "profit" then
        self:Layout()
    end
    self.list:Render(rows, toTop)
    self:AfterListRender()
end

-- Select a tab. fromClick: the player chose it (remembered per character).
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

-- The Profit view switched on or off in the options: the strip and the tab
-- are drawn again. A planning view is planned again only when the option
-- changes its path: a "Plan from skill 1" saved for a profession the
-- character has at its cap (PlanningAtProfitCap).
function GuideWindow:OnProfitOption()
    local planning = self.planning
    local saved = LazyProf.CharStore:Get().planFromOne
    if planning and saved and saved[planning.profKey] and PlanningAtCap(planning.profKey) then
        self:LoadPlanning(planning.profKey, "profit view changed")
        if self.mode == "planning" then return end
    end
    self:Refresh()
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
end

function GuideWindow:OnSearch(text)
    self.search = text or ""
    self.state.search = self.search
    self:RenderTab(true)
end
