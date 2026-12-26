-- Modules/UI/Widgets/Kit.lua
-- What the window's widgets share: font roles, coin amounts, tinted boxes,
-- round badges, full-size stock buttons, quiet small buttons and text buttons
-- with an arrow.
--
--   Widgets.Fonts / Widgets.Font(role)        font names by role
--   Widgets.OneLineWidth(fontString)          width of its text on one line
--   Widgets.Coins(text)                       "65g 49s" -> text with coin icons
--   Widgets.Coin(unit)                        "g" | "s" | "c" -> that coin's icon
--   Widgets.BOX_STYLES, Widgets.CreateBox(parent, style)
--                                             styles current, plain, gap, learn,
--                                             ready, well, potential, warn, and for framed
--                                             blocks block, blockGold, table, sum, sumGold
--   Widgets.CreateBlock(parent, style)        a box (style "block" when none is named) with
--                                             box:SetBand(height, color): a heading band inside
--                                             its top edge, down to `height` below the box's top,
--                                             and a thin line under it (box.band, box.bandLine);
--                                             box:SetBand(nil) hides both
--   Widgets.CreateBadge(parent, size)         badge:Set(text, "current" | "plain")
--   Widgets.CreateButton(parent, text, onClick), Widgets.SetButton(button, text, pressed)
--   Widgets.CreateQuietButton(parent, text, width, height), Widgets.SetQuietSelected(button, selected)
--                                             button.selected says which
--   Widgets.CreateTextButton(parent)          button:Set(text, "down" | "up" | nil)
--
-- Only templates and textures every supported client has. Views produce money
-- as plain "65g 49s 63c" text; the icons are put in here, when a text is set.
local ADDON_NAME, LazyProf = ...

LazyProf.Widgets = LazyProf.Widgets or {}
local Widgets = LazyProf.Widgets

-- Fonts ----------------------------------------------------------------------

Widgets.Fonts = {
    title = "GameFontNormal",
    strong = "GameFontHighlight",
    large = "GameFontHighlightLarge",
    total = "GameFontNormalLarge",
    body = "GameFontHighlightSmall",
    label = "GameFontNormalSmall",
    dim = "GameFontDisableSmall",
}

-- The font object of a role (or of a font name); the name itself where the
-- object does not exist (the headless suites).
function Widgets.Font(role)
    local name = Widgets.Fonts[role] or role
    return _G[name] or name
end

-- The width a font string's text takes on one line, whatever width the
-- string was given (WoW Forever: GetUnboundedStringWidth,
-- SimpleFontStringAPIDocumentation.lua:398; a client without it gives
-- GetStringWidth).
function Widgets.OneLineWidth(fontString)
    if fontString.GetUnboundedStringWidth then
        return fontString:GetUnboundedStringWidth() or 0
    end
    return fontString:GetStringWidth() or 0
end

-- Sizes (first guesses until a screenshot) --------------------------------------

Widgets.BUTTON_HEIGHT = 22
Widgets.BUTTON_MIN_WIDTH = 58
Widgets.BUTTON_PAD = 24
local BADGE_SIZE = 20
local BADGE_INNER_INSET = 2
local ARROW_SIZE = 14
local ARROW_GAP = 2
local TEXT_BUTTON_HEIGHT = 16
local TEXT_BUTTON_COLOR = { 0.66, 0.75, 0.93 }
local TEXT_BUTTON_HOVER = { 0.85, 0.90, 1.00 }
local GOLD = { 1, 0.82, 0 }
local DARK = { 0.10, 0.08, 0.03 }
local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- Coin amounts ---------------------------------------------------------------------

local COIN_ICONS = {
    g = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t",
    s = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t",
    c = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t",
}

-- The sign of one coin ("g", "s" or "c"): its icon; the letter in colour-blind mode.
function Widgets.Coin(unit)
    local client = LazyProf.Client
    if client and client.ColorblindMode and client:ColorblindMode() then return unit end
    return COIN_ICONS[unit]
end

-- "65g 49s 63c" in a text becomes "65<gold icon> 49<silver icon> 63<copper icon>".
-- A money token is digits and one of g, s, c standing as a word; "12x" and
-- "120 Rugged Leather" are not. Colour codes are set aside during the search
-- (their digits never convert, a token right after one does). Anything that is
-- not a string is returned as it is; in colour-blind mode the letters stay.
-- A text with no digit right before g, s or c holds no money and comes back
-- at once, the client not asked (every text a row sets passes through here).
function Widgets.Coins(text)
    if type(text) ~= "string" then return text end
    if not text:find("%d[gsc]") then return text end
    local client = LazyProf.Client
    if client and client.ColorblindMode and client:ColorblindMode() then return text end
    local codes = {}
    local plain = text:gsub("|c%x%x%x%x%x%x%x%x", function(code)
        codes[#codes + 1] = code
        return "\1"
    end)
    plain = plain:gsub("%f[%w](%d+)([gsc])%f[%W]", function(n, unit) return n .. COIN_ICONS[unit] end)
    local i = 0
    return (plain:gsub("\1", function()
        i = i + 1
        return codes[i]
    end))
end

-- Tinted boxes ---------------------------------------------------------------------

Widgets.BOX_STYLES = {
    current = { fill = { 0.35, 0.28, 0.05, 0.30 }, edge = { 1, 0.82, 0, 1 } },
    plain   = { fill = { 1, 1, 1, 0.04 },          edge = { 0.45, 0.40, 0.33, 1 } },
    gap     = { fill = { 0.35, 0.10, 0.10, 0.30 }, edge = { 0.70, 0.30, 0.25, 1 } },
    learn   = { fill = { 1, 0.75, 0.30, 0.10 },    edge = { 1, 0.75, 0.30, 0.60 } },
    ready   = { fill = { 0.40, 1, 0.40, 0.08 },    edge = { 0.40, 1, 0.40, 0.50 } },
    well    = { fill = { 0, 0, 0, 0.28 },          edge = { 0.30, 0.27, 0.20, 1 } },
    -- An outcome that holds only if the auction sale happens.
    potential = { fill = { 0.10, 0.25, 0.45, 0.30 }, edge = { 0.40, 0.70, 1, 1 } },
    warn    = { fill = { 0.40, 0.22, 0.02, 0.30 }, edge = { 1, 0.55, 0.10, 1 } },
    -- Dark blocks on the window's stone, a table's frame and the sums in them.
    block     = { fill = { 0.05, 0.043, 0.035, 0.82 },  edge = { 0.45, 0.40, 0.33, 1 } },
    blockGold = { fill = { 0.05, 0.043, 0.035, 0.82 },  edge = { 0.80, 0.66, 0.20, 1 } },
    table     = { fill = { 0.03, 0.027, 0.024, 1 },     edge = { 0.80, 0.66, 0.20, 1 } },
    sum       = { fill = { 0.04, 0.035, 0.027, 0.90 },  edge = { 0.36, 0.32, 0.25, 1 } },
    sumGold   = { fill = { 0.067, 0.055, 0.027, 0.90 }, edge = { 0.80, 0.66, 0.20, 1 } },
}

local BOX_INSET = 3
local BOX_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8x8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = BOX_INSET, right = BOX_INSET, top = BOX_INSET, bottom = BOX_INSET },
}
local BAND_LINE = { 0.36, 0.30, 0.18, 1 }

local function setBoxStyle(box, style)
    if not Widgets.BOX_STYLES[style] then style = "plain" end
    local s = Widgets.BOX_STYLES[style]
    box.style = style
    box:SetBackdropColor(s.fill[1], s.fill[2], s.fill[3], s.fill[4])
    box:SetBackdropBorderColor(s.edge[1], s.edge[2], s.edge[3], s.edge[4])
end

function Widgets.CreateBox(parent, style)
    local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    box:SetBackdrop(BOX_BACKDROP)
    box.SetStyle = setBoxStyle
    box:SetStyle(style)
    return box
end

-- (One above the backdrop's ground, which is in the BACKGROUND layer too:
-- WoW Forever, Blizzard_SharedXML/Backdrop.lua:326.)
local function setBand(box, height, color)
    if not height then
        if box.band then
            box.band:Hide()
            box.bandLine:Hide()
        end
        return
    end
    if not box.band then
        box.band = box:CreateTexture(nil, "BACKGROUND", nil, 1)
        box.bandLine = box:CreateTexture(nil, "BACKGROUND", nil, 1)
        box.bandLine:SetColorTexture(BAND_LINE[1], BAND_LINE[2], BAND_LINE[3], BAND_LINE[4])
    end
    local function place(region, top)
        region:ClearAllPoints()
        region:SetPoint("TOPLEFT", box, "TOPLEFT", BOX_INSET, -top)
        region:SetPoint("TOPRIGHT", box, "TOPRIGHT", -BOX_INSET, -top)
        region:Show()
    end
    place(box.band, BOX_INSET)
    box.band:SetHeight(height - BOX_INSET)
    box.band:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    place(box.bandLine, height)
    -- (One pixel at every UI scale, as the lines between a table's columns.)
    if PixelUtil and PixelUtil.SetHeight then PixelUtil.SetHeight(box.bandLine, 1, 1) else box.bandLine:SetHeight(1) end
end

function Widgets.CreateBlock(parent, style)
    local box = Widgets.CreateBox(parent, style or "block")
    box.SetBand = setBand
    return box
end

-- Round badges ---------------------------------------------------------------------

local function setBadge(badge, text, style)
    if style ~= "current" then style = "plain" end
    badge.style = style
    badge.text:SetText(text)
    if style == "current" then
        badge.disc:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 1)
        badge.inner:Hide()
        badge.text:SetTextColor(DARK[1], DARK[2], DARK[3])
    else
        badge.disc:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 1)
        badge.inner:Show()
        badge.text:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    end
end

function Widgets.CreateBadge(parent, size)
    size = size or BADGE_SIZE
    local badge = CreateFrame("Frame", nil, parent)
    badge:SetSize(size, size)
    badge.disc = badge:CreateTexture(nil, "BACKGROUND")
    badge.disc:SetTexture(DISC)
    badge.disc:SetAllPoints(badge)
    badge.inner = badge:CreateTexture(nil, "BORDER")
    badge.inner:SetTexture(DISC)
    badge.inner:SetVertexColor(DARK[1], DARK[2], DARK[3], 1)
    badge.inner:SetPoint("TOPLEFT", badge, "TOPLEFT", BADGE_INNER_INSET, -BADGE_INNER_INSET)
    badge.inner:SetPoint("BOTTOMRIGHT", badge, "BOTTOMRIGHT", -BADGE_INNER_INSET, BADGE_INNER_INSET)
    badge.text = badge:CreateFontString(nil, "OVERLAY", Widgets.Fonts.label)
    badge.text:SetPoint("CENTER", badge, "CENTER", 0, 0)
    badge.Set = setBadge
    setBadge(badge, "", "plain")
    return badge
end

-- Full-size stock buttons --------------------------------------------------------------

function Widgets.SetButton(button, text, pressed)
    button:SetText(text)
    -- The same font measures the label as draws it.
    button.measure:SetText(text)
    local width = Widgets.OneLineWidth(button.measure) + Widgets.BUTTON_PAD
    button:SetSize(math.max(Widgets.BUTTON_MIN_WIDTH, math.ceil(width)), Widgets.BUTTON_HEIGHT)
    if pressed then
        button:SetButtonState("PUSHED", true)
        button:LockHighlight()
    else
        -- (A disabled button would be enabled by it without its OnEnable, in which the
        -- template puts the art of an enabled button back.)
        if button:IsEnabled() then button:SetButtonState("NORMAL") end
        button:UnlockHighlight()
    end
end

function Widgets.CreateButton(parent, text, onClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetNormalFontObject(Widgets.Font("title"))
    button:SetHighlightFontObject(Widgets.Font("strong"))
    button:SetDisabledFontObject(_G.GameFontDisable or "GameFontDisable")
    button.measure = button:CreateFontString(nil, "ARTWORK", Widgets.Fonts.title)
    button.measure:Hide()
    button:SetScript("OnClick", function(self, ...)
        if onClick then onClick(self, ...) end
    end)
    Widgets.SetButton(button, text or "", false)
    return button
end

-- Quiet small buttons ---------------------------------------------------------------------

-- A dark plate with a thin border and grey text, for the small controls (the
-- parts of a switch, [-] and [+]). Selected: a lighter plate and white text.
-- Drawn, because no stock template fits: UIPanelButtonGrayTemplate (WoW
-- Forever, Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml:922) looks
-- like a disabled button and has no selected state, SelectableButtonTemplate
-- (Blizzard_SharedXML/SelectableButton.xml:3) has no art.
-- (Colours and sizes are first guesses until a screenshot.)
local QUIET_STYLES = {
    normal   = { fill = { 0.10, 0.09, 0.08, 0.90 }, edge = { 0.45, 0.40, 0.33, 1 } },
    selected = { fill = { 0.36, 0.30, 0.22, 1 },    edge = { 0.66, 0.58, 0.44, 1 } },
}
local QUIET_GLOW = 0.10            -- how much the mouse lightens the plate
local QUIET_DISABLED_ALPHA = 0.5
local QUIET_SMALL_BELOW = 20       -- a button lower than this has the small font
local QUIET_INSET = 2
local QUIET_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8x8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 8,
    insets = { left = QUIET_INSET, right = QUIET_INSET, top = QUIET_INSET, bottom = QUIET_INSET },
}

function Widgets.SetQuietSelected(button, selected)
    button.selected = selected and true or false
    local style = button.selected and QUIET_STYLES.selected or QUIET_STYLES.normal
    local fill, edge = style.fill, style.edge
    button:SetBackdropColor(fill[1], fill[2], fill[3], fill[4])
    button:SetBackdropBorderColor(edge[1], edge[2], edge[3], edge[4])
    button:SetNormalFontObject(button.selected and button.lightFont or button.greyFont)
end

local function showQuietEnabled(button)
    local enabled = button:IsEnabled()
    button:SetAlpha(enabled and 1 or QUIET_DISABLED_ALPHA)
    button.glow:SetShown(enabled and true or false)
end

-- OnEnter, OnLeave and OnClick are the caller's: the light under the mouse is
-- a texture of the HIGHLIGHT layer, which the client shows by itself.
function Widgets.CreateQuietButton(parent, text, width, height)
    local button = CreateFrame("Button", nil, parent, "BackdropTemplate")
    button:SetSize(width, height)
    button:SetBackdrop(QUIET_BACKDROP)
    local small = height < QUIET_SMALL_BELOW
    button.greyFont = Widgets.Font(small and "dim" or "GameFontDisable")
    button.lightFont = Widgets.Font(small and "body" or "strong")
    button:SetHighlightFontObject(button.lightFont)
    button:SetDisabledFontObject(button.greyFont)
    button.glow = button:CreateTexture(nil, "HIGHLIGHT")
    button.glow:SetColorTexture(1, 1, 1, QUIET_GLOW)
    button.glow:SetPoint("TOPLEFT", button, "TOPLEFT", QUIET_INSET, -QUIET_INSET)
    button.glow:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -QUIET_INSET, QUIET_INSET)
    Widgets.SetQuietSelected(button, false)
    button:SetText(text)   -- (after the fonts: a button without one draws no text)
    button:SetScript("OnEnable", showQuietEnabled)
    button:SetScript("OnDisable", showQuietEnabled)
    return button
end

-- Text buttons with an arrow -------------------------------------------------------------

local ARROWS = {
    down = "Interface\\Buttons\\Arrow-Down-Up",
    up = "Interface\\Buttons\\Arrow-Up-Up",
}

local function setTextButton(button, text, arrow)
    button.label:SetText(text)
    local width = math.ceil(Widgets.OneLineWidth(button.label))
    if ARROWS[arrow] then
        button.arrow:SetTexture(ARROWS[arrow])
        button.arrow:Show()
        width = width + ARROW_SIZE + ARROW_GAP
    else
        button.arrow:Hide()
    end
    button:SetSize(math.max(width, 1), TEXT_BUTTON_HEIGHT)
end

function Widgets.CreateTextButton(parent)
    local button = CreateFrame("Button", nil, parent)
    button.label = button:CreateFontString(nil, "OVERLAY", Widgets.Fonts.body)
    button.label:SetPoint("LEFT", button, "LEFT", 0, 0)
    button.label:SetTextColor(TEXT_BUTTON_COLOR[1], TEXT_BUTTON_COLOR[2], TEXT_BUTTON_COLOR[3])
    button.arrow = button:CreateTexture(nil, "OVERLAY")
    button.arrow:SetSize(ARROW_SIZE, ARROW_SIZE)
    button.arrow:SetPoint("LEFT", button.label, "RIGHT", ARROW_GAP, 0)
    button.arrow:Hide()
    button:SetScript("OnEnter", function(self)
        self.label:SetTextColor(TEXT_BUTTON_HOVER[1], TEXT_BUTTON_HOVER[2], TEXT_BUTTON_HOVER[3])
    end)
    button:SetScript("OnLeave", function(self)
        self.label:SetTextColor(TEXT_BUTTON_COLOR[1], TEXT_BUTTON_COLOR[2], TEXT_BUTTON_COLOR[3])
    end)
    button.Set = setTextButton
    return button
end
