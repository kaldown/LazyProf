-- Modules/UI/OtherRecipes.lua
-- The Other recipes panel: beside the LazyProf window, every other recipe
-- that could cover one step (a craft run) of the plan, each with what it
-- would change against the plan and a Use button that puts it into the plan.
-- What it shows is Views.OtherRecipes, drawn by a row list.
--
-- Opened by an opened step's "Other recipes (N)" and a closed step's
-- "Compare" (the window's ctx.onOtherRecipes, which calls Toggle); asking
-- for the step it already shows closes it.
--
-- It shows a "no price" gap too (the gap's "Other recipes (N)"): the
-- recipes that could cover the stretch, each with Use.
--
-- It remembers the skill its run starts at (`from`) and the run's recipe
-- (`recipeId`; nil for a gap). Whenever the window draws a new view (a Use,
-- a Reset, a skill-up, another target or selling mode) it calls Refresh: the
-- panel then shows the craft run or "no price" gap that covers that skill,
-- else the first run of that recipe, else it closes.
--
-- It belongs to the window: the window closes it when it hides itself or
-- takes a path of another profession (GuideWindow), so it has no Escape
-- handling of its own; its close button is a plain hide. Position, dragging
-- and combat hide / restore are the panel shell's: combat hides it, and it
-- comes back when the window does.
local ADDON_NAME, LazyProf = ...

local OtherRecipes = {}
LazyProf.OtherRecipes = OtherRecipes

-- Sizes (first guesses until a screenshot).
local PANEL_WIDTH, PANEL_HEIGHT = 368, 440
local WINDOW_GAP = 6          -- between the window's right edge and the panel
local TITLE_TOP = 10          -- the title's top
local TITLE_BAR_HEIGHT = 24   -- the title strip (Classic chrome)
local LIST_LEFT = 12
local LIST_TOP = 34           -- under the title
local LIST_RIGHT = 30         -- room for the list's scroll bar
local LIST_BOTTOM = 12

OtherRecipes.frame = nil
OtherRecipes.list = nil
OtherRecipes.from = nil       -- the start skill (stage.from) of the run shown
OtherRecipes.recipeId = nil   -- that run's recipe
OtherRecipes.waiting = {}     -- [itemId] = true: an icon drawn as the question mark

-- Shown, or hidden by combat and to come back when it ends: either way the
-- panel is about a run of the plan.
local function Showing(self)
    local frame = self.frame
    if not frame then return false end
    return frame:IsShown() or frame._wasShownBeforeCombat == true or frame._pendingShow == true
end

-- A stage the panel can show: a craft run, or a gap with recipes left out
-- for a reagent without a price.
local function Shows(stage)
    return stage ~= nil and (stage.kind == "craft" or (stage.kind == "gap" and stage.reason == "no price"))
end

-- The stage of `view` the panel is about: the craft run or "no price" gap
-- that covers `from`, else the first run of the recipe, else nil.
local function FindRun(view, from, recipeId)
    local stages = view and view.stages or {}
    for _, stage in ipairs(stages) do
        if Shows(stage) and stage.from <= from and from < stage.to then return stage end
    end
    if recipeId == nil then return nil end
    for _, stage in ipairs(stages) do
        if stage.kind == "craft" and stage.recipe.id == recipeId then return stage end
    end
    return nil
end

function OtherRecipes:Initialize()
    if self.frame then return end
    local Widgets, PanelShell = LazyProf.Widgets, LazyProf.PanelShell

    local frame = CreateFrame("Frame", "LazyProfOtherRecipes", UIParent, "BackdropTemplate")
    self.frame = frame
    frame:SetSize(PANEL_WIDTH, PANEL_HEIGHT)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetFrameLevel(20)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:Hide()

    -- Title bar strip (Classic chrome; hidden by the native frame on Forever)
    frame.titleBg = frame:CreateTexture(nil, "ARTWORK")
    frame.titleBg:SetTexture("Interface\\Buttons\\WHITE8x8")
    frame.titleBg:SetVertexColor(0.15, 0.15, 0.15, 1)
    frame.titleBg:SetPoint("TOPLEFT", 4, -4)
    frame.titleBg:SetPoint("TOPRIGHT", -4, -4)
    frame.titleBg:SetHeight(TITLE_BAR_HEIGHT)

    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.title:SetPoint("TOP", 0, -TITLE_TOP)
    frame.title:SetText("Other recipes")
    frame.title:SetTextColor(1, 0.82, 0)

    PanelShell:ApplyChrome(frame, { bg = { 0.08, 0.08, 0.08, 0.98 }, border = { 0.5, 0.5, 0.5, 1 } })

    -- Everything else sits on a host frame above the border art (the native
    -- border is a child frame and would otherwise draw over the rows).
    local body = CreateFrame("Frame", nil, frame)
    body:SetAllPoints(frame)
    PanelShell:RaiseControl(frame, body)

    -- A plain hide: the panel opens on a click only, so the next click opens
    -- it again. The step's button is let go.
    frame.closeBtn = CreateFrame("Button", nil, body, "UIPanelCloseButton")
    frame.closeBtn:SetPoint("TOPRIGHT", -2, -2)
    frame.closeBtn:SetSize(20, 20)
    frame.closeBtn:SetScript("OnClick", function()
        self:Hide()
        local window = LazyProf.GuideWindow
        if window and window.frame and window.frame:IsShown() then
            window:RenderTab()
        end
    end)

    -- The rows fill the panel; the scroll bar sits right of them.
    self.list = Widgets.CreateRowList(body, "LazyProfOtherRecipesList")
    self.list.frame:SetPoint("TOPLEFT", body, "TOPLEFT", LIST_LEFT, -LIST_TOP)
    self.list.frame:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -LIST_RIGHT, LIST_BOTTOM)
    self.list:SetWidth(PANEL_WIDTH - LIST_LEFT - LIST_RIGHT)

    -- Shown (again: after combat too): wrapped lines are measured on a frame
    -- that is on screen, and the run is the one the plan has now.
    frame:HookScript("OnShow", function()
        self:Refresh(true)
    end)

    -- Default spot: its top left at the window's top right. It comes back
    -- after combat when the window does.
    PanelShell:Attach(frame, "otherRecipes", {
        planning = true,   -- planning (the window undocked) shows it too
        anchor = function()
            local window = LazyProf.GuideWindow and LazyProf.GuideWindow.frame
            if window and window:IsShown() then
                return window, "TOPLEFT", "TOPRIGHT", WINDOW_GAP, 0
            end
        end,
        owner = function()
            local window = LazyProf.GuideWindow
            return (window and window.frame and not window.frame.userClosed and window:WantsShown()) and true or false
        end,
    })
end

-- Draw the rows of `stage` (toTop: back at the top of the list).
function OtherRecipes:Draw(stage, toTop)
    local window = LazyProf.GuideWindow
    local rows = LazyProf.GuideViews.OtherRecipes(window.view or {}, stage, window:Context())
    -- (The plan's own run is drawn with the run's icon.)
    self.waiting = {}
    if stage.iconMissing and stage.recipe and stage.recipe.itemId then
        self.waiting[stage.recipe.itemId] = true
    end
    for _, row in ipairs(rows) do
        if row.iconMissing and row.alt and row.alt.recipe.itemId then
            self.waiting[row.alt.recipe.itemId] = true
        end
    end
    self.list:Render(rows, toTop)
end

-- Show the other recipes of the craft run or "no price" gap `stage` (a
-- stage of the window's view).
function OtherRecipes:Show(stage)
    if not Shows(stage) then return end
    if not self.frame then self:Initialize() end
    self.from, self.recipeId = stage.from, stage.recipe and stage.recipe.id or nil
    if self.frame:IsShown() then
        self:Draw(stage, true)
    else
        -- (Drawn when it shows: OnShow.)
        local PanelShell = LazyProf.PanelShell
        PanelShell:Show(self.frame)
        -- Recipe details, already open beside the window, moves right of
        -- the panel (its default spot while the panel is shown); a spot the
        -- player dragged it to is kept. (During combat the panel only shows
        -- when combat ends, and the shell places the panels again then.)
        if self.frame:IsShown() then
            PanelShell:PlaceShown()
        end
    end
end

function OtherRecipes:Hide()
    self.from, self.recipeId = nil, nil
    self.waiting = {}
    if not self.frame then return end
    local PanelShell = LazyProf.PanelShell
    local wasShown = self.frame:IsShown()
    PanelShell:Hide(self.frame)
    -- Recipe details goes back beside the window (or stays at a dragged spot).
    -- Nothing is moved during combat.
    if wasShown and not (InCombatLockdown and InCombatLockdown()) then
        PanelShell:PlaceShown()
    end
end

-- Shown for this craft run? (Told by the run's start skill: two runs of one
-- recipe share their recipe.)
function OtherRecipes:IsShownFor(stage)
    return Showing(self) and stage ~= nil and self.from == stage.from
end

-- The start skill of the run shown, or nil while the panel is closed.
function OtherRecipes:ShownFrom()
    return Showing(self) and self.from or nil
end

-- Asking for the run shown closes the panel; any other run is shown.
function OtherRecipes:Toggle(stage)
    if self:IsShownFor(stage) then
        self:Hide()
    else
        self:Show(stage)
    end
end

-- The window drew a new view: show the run the panel is about in it (see
-- the header), or close. Nothing while the panel is closed.
-- (toTop: back at the top; otherwise only when the run's recipe changed.)
function OtherRecipes:Refresh(toTop)
    if not (Showing(self) and self.from) then return end
    local stage = FindRun(LazyProf.GuideWindow.view, self.from, self.recipeId)
    if not stage then
        self:Hide()
        return
    end
    local recipeId = stage.recipe and stage.recipe.id or nil
    toTop = toTop or recipeId ~= self.recipeId
    self.from, self.recipeId = stage.from, recipeId
    self:Draw(stage, toTop)
end

-- Does the panel show a recipe's crafted item with the question mark for
-- this item (its data had not arrived)? Its arrival is then worth a redraw.
function OtherRecipes:WaitsForIcon(itemId)
    return Showing(self) and self.waiting[itemId] == true
end
