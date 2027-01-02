-- Modules/Guide/Views.lua
-- What the LazyProf window shows, as plain data. Each function turns the
-- window's state (the path, its stages, what is opened) into text and row
-- descriptors for Widgets/RowList.lua. Nothing here touches a frame, so the
-- content of every tab is tested headlessly; the frame code only places
-- widgets and passes clicks back through `ctx` callbacks.
--
-- `view` is built by the window (GuideWindow:BuildView):
--   path, stages, summary        the path, all its stages, Stages.Totals of them
--   account                      Pathfinder:Account of the whole path's stages (the
--                                shopping list, what is spent, what the crafts sell
--                                for, the net) plus stockSaves, what the owned
--                                stock takes off the amount spent
--   missing                      the account's shopping list (account.missing)
--   sale, saleLoading            the path's sale values (mode, sources) and how
--                                many crafted items still wait for their data now
--   advanced                     "More options" is on
--   hideOwned                    "Hide what I have" is ticked
--   skill, cap                   the real skill and the live cap (nil when unknown)
--   priceSummary, priceLines     PriceManager:PathSummary / SummaryLines of the path
--   marginPercent                nil when the margin is off
--   expanded                     { [Views.RowKey(stage)] = place } the run the player
--                                opened: its place among the runs of its recipe
--                                (Views.RunPlaces; a stored true counts as 1). The
--                                window keeps one open.
--   otherRecipesFrom             the start skill (stage.from) of the run the Other
--                                recipes panel shows, or nil
--   profile, liveCap             the client profile ("VANILLA", ...) and the cap the
--                                character works under
--   greenOffer                   what green recipes would change in the plan
--                                (Pathfinder:GreenOffer), or nil
--   greenTaken                   true when green recipes are allowed because the
--                                player took that offer (not by the option);
--                                Views.GreenInPlan says whether the plan uses any
--   hiddenRecipeId               the next recipe when the profession window hides it
local ADDON_NAME, LazyProf = ...
local Utils = LazyProf.Utils
local Text = LazyProf.GuideText
local SALE_MODE = LazyProf.Constants.SALE_MODE

local Views = {}
LazyProf.GuideViews = Views

local DIFFICULTY_COLOR = {
    orange = { 1, 0.5, 0.25 },
    yellow = { 1, 1, 0 },
    green = { 0.25, 0.75, 0.25 },
    gray = { 0.5, 0.5, 0.5 },
}
Views.DIFFICULTY_COLOR = DIFFICULTY_COLOR

local WHITE = { 1, 1, 1 }
local GOLD = { 1, 0.82, 0 }
local GREY = { 0.7, 0.7, 0.7 }
local DIM = { 0.5, 0.5, 0.5 }
local GREEN = { 0.4, 1, 0.4 }
local ORANGE = { 1, 0.5, 0 }
local GAP_RED = { 1, 0.5, 0.4 }

local BG_ROW_HOVER = { 0.25, 0.25, 0.25, 0.6 }
local BG_SUB = { 0.12, 0.12, 0.12, 0.5 }

-- An amount to the copper (whole copper only: a price per item of a bundle
-- can be a fraction). Every amount that is added to another, or is the sum
-- of amounts shown, is written with this.
local function Money(copper)
    return Text.Money(copper)
end

-- The pattern (scroll, book) that teaches a recipe, for a shift-click on what
-- is to be learned; nil for a trainer's recipe.
local function PatternId(learn)
    local info, source = learn.sourceInfo, learn.recipe and learn.recipe.source
    return info and info.itemId or source and source.itemId or nil
end

local function Green(text)
    return "|cFF66FF66" .. text .. "|r"
end

local function Grey(text)
    return "|cFF888888" .. text .. "|r"
end

-- "1", "1 and 4", "1, 3 and 4".
function Views.JoinAnd(list)
    local n = #list
    if n == 0 then return "" end
    if n == 1 then return tostring(list[1]) end
    local head = {}
    for i = 1, n - 1 do head[i] = tostring(list[i]) end
    return table.concat(head, ", ") .. " and " .. tostring(list[n])
end

function Views.DifficultyColor(color)
    return DIFFICULTY_COLOR[color] or DIFFICULTY_COLOR.gray
end

-- Header ---------------------------------------------------------------------

-- Title, status line and price line of the shared header.
--   title        "LazyProf - Tailoring"
--   status       "Skill 143 / 150 (+15 racial)" | "Not learned yet - planned from skill 1"
--   priceText    "Prices: TSM 12, vendor 3" ("" when the path has no reagents)
--   priceColor   orange when a price is missing, still loading or too old
--   priceTooltip the full price-source lines
function Views.Header(view)
    local path = view.path
    local header = { title = "LazyProf" }
    if not path then
        header.status, header.priceText, header.priceColor, header.priceTooltip = "", "", GREY, {}
        return header
    end
    header.title = "LazyProf - " .. tostring(path.profession)

    if path.hasProfession == false then
        header.status = "Not learned yet - planned from skill 1"
    else
        local status = "Skill " .. tostring(view.skill or path.actualSkill or "?")
        if view.cap then
            status = status .. " / " .. tostring(view.cap)
        end
        if (path.racialBonus or 0) > 0 then
            status = status .. string.format(" (+%d racial)", path.racialBonus)
        end
        if path.planFromOne then
            status = status .. " - planned from skill 1"
        end
        header.status = status
    end
    -- The window has no control for the strategy (the settings put a stored
    -- Fastest back to Cheapest when they load); a path planned with Fastest
    -- all the same says so here.
    if view.strategy == "fastest" then
        header.status = header.status .. " - fastest path"
    end

    local lines = view.priceLines or {}
    header.priceTooltip = lines
    header.priceText = lines[1] and lines[1].text or ""
    local s = view.priceSummary
    local problem = s and ((s.stale or 0) > 0 or (s.unpriced or 0) > 0 or (s.average or 0) > 0)
    header.priceColor = problem and ORANGE or GREY
    return header
end

-- Receipt ----------------------------------------------------------------------

-- The two largest units only ("12g 34s"): for comparisons - an alternative's
-- difference, a cost per craft - never for an amount that is added up.
local function Short(copper)
    return Utils.FormatMoneyShort(copper)
end

local function Round(copper)
    return math.floor((copper or 0) + 0.5)
end

-- How the runs that sell were counted: "vendor", "auction" or "both". It goes
-- by where each value came from (view.sale.sources), not by the setting: in
-- auction mode a craft without an auction price is counted at the vendor's
-- price. With nothing sold yet (values still loading) it is the setting.
local function SoldAs(view, mode)
    local sources = view.sale and view.sale.sources or {}
    local vendor, auction = false, false
    for _, stage in ipairs(view.stages or {}) do
        if stage.kind == "craft" and (stage.sale or 0) > 0 then
            local source = sources[stage.recipe.id] or mode
            if source == SALE_MODE.AUCTION then auction = true else vendor = true end
        end
    end
    if vendor and auction then return "both" end
    if vendor then return SALE_MODE.VENDOR end
    if auction then return SALE_MODE.AUCTION end
    return mode
end

local GAPS_NOTE = "excluding gaps"
local STOCK_SAVES = "your own stock saves"

-- What the path costs, as the lines of a receipt. Built from the account of
-- the whole path (view.account: the shopping list of the stages' quantities,
-- less what the crafts sell for), so "You spend" is the Shopping tab added up.
-- Returns { { key, label, amount, note, amountColor, color }, ... }:
--   key          "spend" | "back" | "net" | "stock" | "making" | "margin" | "problem"
--   label        "You spend", ...; nil on a line that is only a note
--   amount       money text for the right-aligned column; nil: a note-only line
--   note         the text after the amount (may be nil), or the whole of a
--                note-only line
--   amountColor  { r, g, b } of the amount (green: money that comes back)
--   color        { r, g, b } of the note
--   gaps         on the spend line: true when the path has gaps, which the
--                amounts leave out (the note says so; for a caller that
--                shows no notes)
-- Lines, in order:
--   spend    reagents still to buy plus recipes to buy or learn; its note
--            gives the two parts when a recipe costs something, and ends
--            with "excluding gaps" on a path that has gaps
--   back     what the crafts sell for (not when sale values are not counted,
--            or nothing sells and nothing is still loading); its note says
--            how the runs that sell were counted
--   net      spend less back, a gain when the crafts sell for more (only with back)
--   stock    what the owned stock saves, when there is no net line to say it on
--   making   the list makes reagents instead of buying them, so the path's
--            cost column (each run's direct reagents at buy prices) adds up
--            to more or less than the reagents amount: by how much (not said
--            while something that has to be bought has no price, or a
--            reagent made has no price to buy it)
--   margin   the amounts include spare crafts
--   notcounted, feeunknown   what the amounts leave out: reagents without a
--            price that the player gets himself, trainers' fees not known
--   problem  a price is missing, still loading or too old: the price
--            summary's first problem line, else how many rows of the list
--            have something to buy and no price
-- Every amount is written to the copper, so the lines add up as shown.
-- A shopping row the player gets himself: something left to buy, no auction
-- price, and not made by the list (a reagent of a recipe chosen with Use, such
-- as fish he catches). The amounts leave it out, and the window says so.
local function GetsItself(row)
    return (row.toBuy or 0) > 0 and row.unpriced and not row.crafted and true or false
end

-- A shopping row with something to buy at a price: the Buy frame's rows (one
-- the player gets himself is not among them).
local function ToBuy(row)
    return (row.toBuy or 0) > 0 and not GetsItself(row)
end

-- How many reagents there are to buy: the rule the Buy frame, the list's
-- title and "Before you craft" share.
local function CountToBuy(rows)
    local n = 0
    for _, row in ipairs(rows or {}) do
        if ToBuy(row) then n = n + 1 end
    end
    return n
end

-- "Not counted: 20 Raw Summer Bass (no auction price)": the rows the player
-- gets himself, in the list's order (Text.ItemList's rule beyond two). Nil
-- without such a row.
local function NotCountedNote(rows)
    local parts = {}
    for _, row in ipairs(rows or {}) do
        if GetsItself(row) then
            parts[#parts + 1] = tostring(row.toBuy) .. " " .. tostring(row.name or "Unknown")
        end
    end
    if #parts == 0 then return nil end
    return "Not counted: " .. Text.ItemList(parts) .. " (no auction price)"
end

-- "Not counted: what learning Boots costs (fee not known)": the recipes of the
-- list whose trainer's fee is not known, which the amounts leave out. Nil without one.
local FEE_NOT_KNOWN = "fee not known"
local function FeeUnknownNote(recipeRows)
    local names = {}
    for _, row in ipairs(recipeRows or {}) do
        if row.feeUnknown then names[#names + 1] = tostring(row.name) end
    end
    if #names == 0 then return nil end
    return "Not counted: what learning " .. Text.ItemList(names) .. " costs ("
        .. (#names == 1 and FEE_NOT_KNOWN or "fees not known") .. ")"
end

function Views.Receipt(view)
    local lines = {}
    local path, account = view.path, view.account
    if not path or not account or path.nothingLeft then return lines end
    local function add(line)
        line.color = line.color or GREY
        lines[#lines + 1] = line
    end

    -- The label stays "You spend" (a longer one takes the note column's
    -- room): that a path with gaps leaves them out is said in the note.
    local spent = Round(account.spend)
    local spend = { key = "spend", label = "You spend", amount = Money(spent), amountColor = WHITE }
    if (account.recipes or 0) > 0 then
        spend.note = "reagents " .. Money(account.reagents) .. " + recipes " .. Money(account.recipes)
    end
    if path.complete == false then
        spend.gaps = true
        spend.note = spend.note and (spend.note .. " (" .. GAPS_NOTE .. ")") or GAPS_NOTE
    end
    add(spend)

    local saves = Round(account.stockSaves)
    local saved = saves > 0 and Money(saves) or nil
    local mode = view.sale and view.sale.mode or SALE_MODE.NONE
    local loading = (view.saleLoading or 0) > 0
    local back = Round(account.sale)
    if mode ~= SALE_MODE.NONE and (back > 0 or loading) then
        add({ key = "back", label = "Back from selling", amount = back > 0 and ("-" .. Money(back)) or Money(0),
              amountColor = GREEN, note = Text.SoldNote(SoldAs(view, mode)) .. (loading and ", still loading" or "") })
        local net = spent - back
        add({ key = "net", label = net < 0 and "Net gain" or "Net cost", amount = Money(math.abs(net)),
              amountColor = net < 0 and GREEN or WHITE, note = saved and (STOCK_SAVES .. " " .. saved) or nil })
    elseif saved then
        add({ key = "stock", note = "Your own stock saves " .. saved })
    end

    -- Rows with something to buy and no price: the amounts leave them out.
    -- `unpriced` counts every such row; `unpricedMade` those the list makes
    -- (the rest the player gets himself: the "not counted" line names them).
    local crafted, unpriced, unpricedMade, noBuyPrice = {}, 0, 0, 0
    for _, row in ipairs(account.missing and account.missing.rows or {}) do
        if row.crafted then
            crafted[#crafted + 1] = row
            if row.unitPrice == nil then noBuyPrice = noBuyPrice + 1 end
        end
        if (row.toBuy or 0) > 0 and row.unpriced then
            unpriced = unpriced + 1
            if row.crafted then unpricedMade = unpricedMade + 1 end
        end
    end
    -- What making reagents saves is only known when everything bought for
    -- them has a price, and every reagent made has a price to buy it (there
    -- is nothing to compare making with otherwise; ruling P129).
    local columnPay = view.summary and view.summary.columnPay
    if #crafted > 0 and columnPay and unpriced == 0 and noBuyPrice == 0 then
        local saving = Round(columnPay - account.reagents)
        if saving ~= 0 then
            local what = string.format("%d reagents", #crafted)
            if #crafted == 1 then
                what = string.format("%d %s", crafted[1].craftQuantity or 0, crafted[1].name or "Unknown")
            end
            if saving > 0 then
                add({ key = "making", note = "Making " .. what .. " yourself saves " .. Money(saving) })
            else
                add({ key = "making", note = "Making " .. what .. " yourself costs " .. Money(-saving) .. " more than buying" })
            end
        end
    end

    if view.marginPercent then
        add({ key = "margin", note = string.format("Includes %d%% spare crafts", view.marginPercent) })
    end

    -- What the player gets himself, named: the amounts leave it out.
    local notCounted = NotCountedNote(account.missing and account.missing.rows)
    if notCounted then
        add({ key = "notcounted", note = notCounted, color = ORANGE })
    end
    local feeUnknown = FeeUnknownNote(account.missing and account.missing.recipeRows)
    if feeUnknown then
        add({ key = "feeunknown", note = feeUnknown, color = ORANGE })
    end

    -- The price summary looks at the path's own reagents (its "no auction
    -- price" line says what the line above names already); what the list
    -- buys to make reagents can lack a price as well.
    local problem
    for _, line in ipairs(view.priceLines or {}) do
        if line.problem and not (notCounted and line.kind == "unpriced") then
            problem = line.text
            break
        end
    end
    if not problem and unpricedMade > 0 then
        problem = unpricedMade == 1 and "1 reagent on the list has no price - the amounts leave it out."
            or (tostring(unpricedMade) .. " reagents on the list have no price - the amounts leave them out.")
    end
    if problem then
        add({ key = "problem", note = problem, color = ORANGE })
    end
    return lines
end

-- The receipt drawn as boxes that read as one sum: "You spend - Back from
-- selling = Net cost". The receipt's lines reshaped, never an amount worked
-- out a second way (the two parts under the spend are the account fields the
-- receipt's own note is written from). Returns
--   title, right   "What it costs", "to reach <target>"
--   boxes          one per receipt line with an amount, in order:
--                  { key, caption, amount, amountColor, strong, notes }
--                  caption  the line's label; amount its amount (what comes
--                           back without its minus: the sign between the boxes
--                           says it is taken off)
--                  strong   the result: the net, or the spend when it is the
--                           only box
--                  notes    { label, amount } (label left, amount right) or
--                           { text } (wraps):
--                           spend: "reagents" and "recipes" when a recipe
--                                  costs something, then "excluding gaps"
--                           back:  how the crafts were sold (", still loading")
--                           net:   what the owned stock saves, when it does
--                                  ("your own stock saves" and the amount)
--   operators      the signs between the boxes: "-" and "=" for three, none for one
--   footnotes      the receipt's lines without an amount, in order: { text, color }
-- No path, no account, or nothing left: no boxes (and no title).
function Views.CostBoxes(view)
    local empty = { boxes = {}, operators = {}, footnotes = {} }
    local lines = Views.Receipt(view)
    if #lines == 0 then return empty end
    local account = view.account
    local cost = {
        title = "What it costs", right = "to reach " .. tostring(view.path.targetSkill),
        boxes = {}, operators = {}, footnotes = {},
    }
    for _, line in ipairs(lines) do
        if line.amount then
            local box = { key = line.key, caption = line.label, amount = line.amount,
                          amountColor = line.amountColor or WHITE, notes = {} }
            if line.key == "spend" then
                if (account.recipes or 0) > 0 then
                    box.notes[#box.notes + 1] = { label = "reagents", amount = Money(account.reagents) }
                    box.notes[#box.notes + 1] = { label = "recipes", amount = Money(account.recipes) }
                end
                if line.gaps then
                    box.notes[#box.notes + 1] = { text = GAPS_NOTE }
                end
            elseif line.key == "back" then
                box.amount = (line.amount:gsub("^%-", ""))
                box.amountColor = GREEN
                box.notes[1] = { text = line.note }
            elseif line.key == "net" then
                box.strong = true
                box.amountColor = line.label == "Net gain" and GREEN or GOLD
                -- (The receipt's note, label and amount apart: the amount
                -- moves whole to a line of its own when the box is narrow.)
                if line.note then
                    box.notes[1] = { label = STOCK_SAVES, amount = Money(Round(account.stockSaves)) }
                end
            end
            cost.boxes[#cost.boxes + 1] = box
        else
            cost.footnotes[#cost.footnotes + 1] = { text = line.note, color = line.color }
        end
    end
    if #cost.boxes == 1 then
        -- The spend alone is the result.
        cost.boxes[1].strong = true
        cost.boxes[1].amountColor = GOLD
    elseif #cost.boxes == 3 then
        cost.operators = { "-", "=" }
    end
    return cost
end

-- Target ------------------------------------------------------------------------

-- The target slider's model, or nil without a path (or a cap):
--   min, max     the real skill (1 for a profession the character does not
--                have) and the last cap; never inverted
--   value        the path's target, clamped into that range
--   enabled      there is something to choose: the target can be no lower
--                than the real skill + 1, so one point of room is none
--   leftLabel, rightLabel   the two ends as text
function Views.Target(view)
    local path = view.path
    if not path then return nil end
    local milestones = path.milestones or {}
    local max = path.capSkill or milestones[#milestones]
    if not max then return nil end
    local min = 1
    if path.hasProfession ~= false then
        min = view.skill or path.actualSkill or 1
    end
    min = math.max(1, math.min(min, max))
    local value = math.max(min, math.min(max, path.targetSkill or max))
    return {
        min = min, max = max, value = value,
        enabled = (max - min) > 1,
        leftLabel = tostring(min), rightLabel = tostring(max),
    }
end

-- Messages instead of a list ---------------------------------------------------

-- Rows to show instead of the tab's content, or nil: nothing is left to plan
-- (the cap is reached, or the target).
function Views.Notice(view)
    local path = view.path
    if not path then return nil end
    local function message(text, more)
        local rows = { { kind = "line", height = 26, text = text, color = { 0.8, 0.8, 0.8 }, wrap = true } }
        if more then
            rows[#rows + 1] = { kind = "line", height = 22, text = more, color = DIM, wrap = true }
        end
        return rows
    end
    if path.nothingLeft then
        local skill = view.skill or path.actualSkill or 0
        if path.capSkill and skill >= path.capSkill then
            return message(string.format("Nothing left: %s is at its cap of %d.", tostring(path.profession), path.capSkill))
        end
        return message(string.format("Target reached: skill %d, target %d.", skill, path.targetSkill or 0),
            "Raise the target to keep planning.")
    end
    return nil
end

-- Reagent table ----------------------------------------------------------------

local COLUMN_TITLES = { "Need", "Have", "Buy", "Cost" }

function Views.ReagentHeader()
    return { kind = "cols", header = true, text = "Reagent", cols = COLUMN_TITLES }
end

-- One reagent of a craft stage: need / have / buy / cost. A reagent with no
-- price shows "?" instead of a made-up cost.
function Views.ReagentRow(mat)
    local buy = mat.missing > 0 and tostring(mat.missing) or "-"
    local cost
    if mat.missing <= 0 then
        cost = "-"
    elseif not mat.price then
        cost = "?"
    else
        cost = Money(mat.estimatedCost)
    end
    local tooltip = {}
    local pm = LazyProf.PriceManager
    if pm and pm.PeekPriceInfo then
        tooltip[#tooltip + 1] = { text = pm.PriceLine(pm:PeekPriceInfo(mat.itemId)), r = 0.7, g = 0.7, b = 0.7 }
    elseif not mat.price then
        tooltip[#tooltip + 1] = { text = "No price known for this item", r = 0.7, g = 0.7, b = 0.7 }
    end
    return {
        kind = "cols", icon = mat.icon, text = mat.name,
        cols = { tostring(mat.need), tostring(mat.have), buy, cost },
        colColors = {
            [2] = mat.have >= mat.need and GREEN or WHITE,
            [3] = mat.missing > 0 and WHITE or DIM,
            [4] = (mat.missing > 0 and not mat.price) and ORANGE or WHITE,
        },
        bg = BG_SUB, hoverBg = BG_ROW_HOVER,
        itemId = mat.itemId, link = mat.link, tooltip = tooltip,
    }
end

-- Tooltips and wording of the path's rows ------------------------------------------

local BRIDGE_TEXT = "No orange or yellow recipe is available here, so this green recipe keeps you leveling."
-- The end of a bridge step's skill line on the Crafts tab (its title is the
-- plain recipe; the skill line, which wraps, says why it is there).
local BRIDGE_SUB = " (no better recipe)"

-- Tooltip of a craft run. unpriced: a reagent the run still has to get has
-- no price to buy it, so no cost is stated; made: every such reagent is made
-- by the shopping list (which lists what it is made from).
local function CraftTooltip(stage, unpriced, made)
    local lines = {
        { text = Text.StageTitle(stage), r = 1, g = 1, b = 1 },
        { text = string.format("Skill %d to %d", stage.fromDisplay, stage.toDisplay), r = 0.7, g = 0.7, b = 0.7 },
        { text = Text.ColorChanges(stage), r = 0.7, g = 0.7, b = 0.7 },
    }
    if stage.bridge then
        lines[#lines + 1] = { text = BRIDGE_TEXT, r = 0.25, g = 0.75, b = 0.25 }
    end
    local pay, cost = stage.outOfPocketCost, stage.cost
    if unpriced and made then
        lines[#lines + 1] = { text = "A reagent you make has no price to buy it, so the run's cost is not known."
            .. " The Shopping tab lists what you make it from.", r = 1, g = 0.5, b = 0 }
    elseif unpriced then
        lines[#lines + 1] = { text = "A reagent has no auction price - get it yourself. The cost leaves it out.",
            r = 1, g = 0.5, b = 0 }
    else
        if stage.quantity > 0 then
            local perCraft = math.floor(pay / stage.quantity + 0.5)
            lines[#lines + 1] = { text = "Per craft: " .. Money(perCraft), r = 1, g = 1, b = 1 }
        end
        if pay < cost then
            lines[#lines + 1] = { text = string.format("You pay: %s (market price %s)", Money(pay), Money(cost)), r = 0.4, g = 1, b = 0.4 }
        else
            lines[#lines + 1] = { text = "Cost: " .. Money(cost), r = 1, g = 1, b = 1 }
        end
        local gained = stage.to - stage.from
        if gained > 0 then
            lines[#lines + 1] = { text = "Cost per skill-up: " .. Money(math.floor(pay / gained + 0.5)), r = 1, g = 0.82, b = 0 }
        end
    end
    if stage.margin and stage.quantity ~= stage.baseQuantity then
        lines[#lines + 1] = { text = string.format("%d crafts expected, %d with spare crafts", stage.baseQuantity,
            stage.quantity), r = 0.7, g = 0.7, b = 0.7 }
    end
    return lines
end

Views.GAP_TOOLTIP = {
    "No available recipe gives skill-ups in this range.",
    "Level these points another way, or the recipe data is missing.",
    "The path continues after the gap; totals exclude it.",
}

local function GapTooltip(stage)
    local lines = { { text = Text.GapText(stage), r = 1, g = 0.5, b = 0.4 } }
    local hint = Text.GapHint(stage)
    if hint then
        lines[#lines + 1] = { text = hint, r = 0.7, g = 0.7, b = 0.7 }
        lines[#lines + 1] = { text = Views.GAP_TOOLTIP[3], r = 0.7, g = 0.7, b = 0.7 }
        return lines
    end
    for _, text in ipairs(Views.GAP_TOOLTIP) do
        lines[#lines + 1] = { text = text, r = 0.7, g = 0.7, b = 0.7 }
    end
    return lines
end

local LEARN_COLOR = { 1, 0.75, 0.3 }
-- Colours of a learn step's lines (Text.LearnLines)
local LEARN_LINE_COLOR = { plain = WHITE, good = GREEN, warn = { 1, 0.3, 0.3 }, cost = GOLD }
local HIDDEN_TEXT = "The profession window hides unlearned recipes, so the arrow cannot point at this one until you learn it."

-- Recipe search ----------------------------------------------------------------

-- Recipes whose name contains the query (plain text, any case), by required skill.
function Views.SearchRecipes(recipes, query)
    local matches = {}
    local needle = (query or ""):lower()
    if needle == "" then return matches end
    for _, recipe in ipairs(recipes or {}) do
        if recipe.name and recipe.name:lower():find(needle, 1, true) then
            matches[#matches + 1] = recipe
        end
    end
    table.sort(matches, function(a, b)
        local ra, rb = a.skillRequired or 0, b.skillRequired or 0
        if ra ~= rb then return ra < rb end
        return (a.name or "") < (b.name or "")
    end)
    return matches
end

-- Search results replace the list. ctx: onShowRecipe(recipe).
function Views.SearchResults(matches, ctx)
    if #matches == 0 then
        return { { kind = "line", height = 26, text = "No recipes found", color = DIM } }
    end
    local rows = {}
    for _, recipe in ipairs(matches) do
        rows[#rows + 1] = {
            kind = "line", recipe = recipe, text = recipe.name,
            right = "Requires " .. tostring(recipe.skillRequired or "?"), rightColor = GREY,
            hoverBg = BG_ROW_HOVER,
            linkId = recipe.itemId,
            tooltip = { { text = recipe.name, r = 1, g = 1, b = 1 }, { text = "Click for recipe details", r = 0.5, g = 0.5, b = 0.5 } },
            onClick = function() ctx.onShowRecipe(recipe) end,
        }
    end
    rows[#rows + 1] = { kind = "line", text = #matches .. " result" .. (#matches ~= 1 and "s" or ""), color = DIM }
    return rows
end

-- Alternatives and trainers ----------------------------------------------------------

-- An alternative that cannot bring the skill to the end of the stage
-- (alt.covers == false): how far it gets, in place of differences that would
-- compare a part of the run with the whole.
local function ReachText(stage, alt)
    if alt.coversTo <= stage.fromDisplay then
        return "no skill-ups here"
    end
    return "only up to " .. tostring(alt.coversTo)
end

-- Tooltip of an alternative of `stage`: what it is, whether it can be had,
-- what it costs over the run and what its crafts sell for. On the VANILLA
-- profile, whose recipe data types every recipe as trainer-taught, an
-- unlearned recipe's source and fee are not named.
local function AlternativeTooltip(alt, stage, profile)
    local recipe = alt.recipe
    local sourceKnown = profile ~= "VANILLA"
    local c = Views.DifficultyColor(alt.color)
    local lines = { { text = recipe.name or "Unknown", r = c[1], g = c[2], b = c[3] } }
    if not recipe.learned then
        lines[#lines + 1] = { text = sourceKnown and ("[!] Unlearned: " .. Utils.GetSourceDescription(recipe.source))
            or "[!] Unlearned", r = 1, g = 0.53, b = 0 }
        if alt.unavailable then
            lines[#lines + 1] = { text = "Not currently obtainable", r = 1, g = 0.3, b = 0.3 }
        end
    end
    lines[#lines + 1] = { text = string.format("Difficulty: %s (%d%% skillup chance)", tostring(alt.color),
        math.floor((alt.chance or 0) * 100 + 0.5)), r = 0.7, g = 0.7, b = 0.7 }
    if alt.covers == false then
        local text = "Gives no skill-ups in this range, so it cannot cover this run."
        if alt.coversTo > stage.fromDisplay then
            text = string.format("Gives skill-ups only up to %d, so it cannot cover this run.", alt.coversTo)
        end
        lines[#lines + 1] = { text = text, r = 1, g = 0.5, b = 0 }
    elseif alt.priced then
        -- The same figures the row's difference is made of: what it costs
        -- over the run, what its crafts sell for, and the net of the two.
        local cost, sale = Round(alt.projectedCost), Round(alt.projectedSale)
        local text = string.format("About %d crafts for this run: %s", alt.projectedCrafts, Money(cost))
        if sale > 0 then
            text = text .. ", sells for " .. Money(sale)
        end
        lines[#lines + 1] = { text = text, r = 1, g = 1, b = 1 }
        if sale > 0 then
            local net = cost - sale
            lines[#lines + 1] = { text = (net < 0 and "Net gain: " or "Net cost: ") .. Money(math.abs(net)), r = 1, g = 1, b = 1 }
        end
        if alt.old then
            lines[#lines + 1] = { text = "N" .. Text.OldPriceFor(alt.old):sub(2) .. ": an older one is used", r = 1, g = 0.5, b = 0 }
        end
        if alt.fee > 0 and sourceKnown then
            lines[#lines + 1] = { text = "Includes " .. Money(alt.fee) .. " to learn the recipe", r = 0.7, g = 0.7, b = 0.7 }
        elseif sourceKnown and Utils.FeeUnknown(recipe) then
            lines[#lines + 1] = { text = "Without what learning it costs (" .. FEE_NOT_KNOWN .. ")", r = 1, g = 0.5, b = 0 }
        end
    elseif alt.unpricedNames and #alt.unpricedNames > 0 then
        lines[#lines + 1] = { text = "No auction price for " .. Text.ItemList(alt.unpricedNames), r = 1, g = 0.4, b = 0.4 }
    else
        lines[#lines + 1] = { text = "Missing price data", r = 1, g = 0.4, b = 0.4 }
    end
    lines[#lines + 1] = { text = "Materials:", r = 1, g = 0.82, b = 0 }
    for _, reagent in ipairs(recipe.reagents or {}) do
        lines[#lines + 1] = { text = string.format("  %dx %s", reagent.count, reagent.name or "Unknown"), r = 0.8, g = 0.8, b = 0.8 }
    end
    lines[#lines + 1] = { text = "Click for recipe details", r = 0.5, g = 0.5, b = 0.5 }
    return lines
end

-- Tooltip of an alternative's Use button.
local function UseTooltip(alt)
    local lines = { { text = "Use this recipe instead", r = 1, g = 1, b = 1 },
        { text = "The path is planned again at once. Reset puts the planner's choice back.", r = 0.7, g = 0.7, b = 0.7 } }
    if alt.unavailable then
        lines[#lines + 1] = { text = "You will need to obtain this recipe yourself.", r = 1, g = 0.53, b = 0 }
    end
    return lines
end

-- Rows naming the trainers the player has visited for a path's profession
-- (recipeId: only those that listed that recipe), under `label`. Empty when
-- none is remembered: nothing is ever named that the game did not show.
function Views.TrainerRows(path, recipeId, label)
    local memory = LazyProf.TrainerMemory
    if not (memory and path and path.professionKey) then return {} end
    local faction = UnitFactionGroup and UnitFactionGroup("player") or nil
    local trainers = memory:Trainers(path.professionKey, recipeId, faction)
    if #trainers == 0 then return {} end
    local rows = { { kind = "line", height = 16, color = GREY, text = label } }
    for i, trainer in ipairs(trainers) do
        if i > 6 then
            rows[#rows + 1] = { kind = "line", height = 16, indent = 8, color = DIM,
                text = string.format("... and %d more", #trainers - 6) }
            break
        end
        rows[#rows + 1] = {
            kind = "line", height = 16, indent = 8, color = WHITE, text = Text.TrainerLine(trainer),
            tooltip = {
                { text = trainer.name or "Unknown", r = 1, g = 1, b = 1 },
                { text = "You visited this trainer. The position is where you stood.", r = 0.7, g = 0.7, b = 0.7 },
            },
        }
    end
    return rows
end

-- Crafts tab -------------------------------------------------------------------

-- An alternative is close when it costs the player at most this share of the
-- run's own net cost more (a cheaper one always is): it is then offered right
-- under the run's row.
Views.CLOSE_ALTERNATIVE = 0.10

-- The key under which a row's state (opened or closed, every alternative
-- listed) is kept. A craft run is keyed by its recipe: its own key carries
-- the skill it starts at, which moves at every skill-up for the run the
-- player is on, and the state has to survive that. (Two separate runs of one
-- recipe share their state.) Any other row keeps its stage's key.
function Views.RowKey(stage)
    if stage.kind == "craft" and stage.recipe then
        return "craft:" .. tostring(stage.recipe.id)
    end
    return stage.key
end

local DETAILS_HINT = "Details shows a step's costs and its other recipes."
local STEP_CAPTION = "reagents to buy"

-- The icon of a step's "Learn first" strip.
Views.ICON_LEARN = "Interface\\Icons\\INV_Scroll_03"

-- Each colour word of a text in its own colour ("yellow until 290, then
-- green": the step's sub-line). Colours are Views.DIFFICULTY_COLOR's.
local function ColorWords(text)
    return (text:gsub("%a+", function(word)
        local c = DIFFICULTY_COLOR[word]
        if not c then return nil end
        return string.format("|cff%02x%02x%02x%s|r", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5),
            math.floor(c[3] * 255 + 0.5), word)
    end))
end

-- The craft runs of a stage list, numbered in order (the numbers the Crafts
-- tab shows and the Shopping tab refers to):
--   numberOf  { [stage] = n } for every craft stage
--   recipes   how many different recipes the runs use
--   crafts    the runs' shown quantities added up
--   usedBy    { [itemId] = { { number, stage, need }, ... } }: the runs that
--             use each reagent, with how many they use
function Views.CraftIndex(stages)
    local index = { numberOf = {}, recipes = 0, crafts = 0, usedBy = {} }
    local seen, n = {}, 0
    for _, stage in ipairs(stages or {}) do
        if stage.kind == "craft" then
            n = n + 1
            index.numberOf[stage] = n
            local id = stage.recipe and stage.recipe.id
            if id ~= nil and not seen[id] then
                seen[id] = true
                index.recipes = index.recipes + 1
            end
            index.crafts = index.crafts + (stage.quantity or 0)
            for _, mat in ipairs(stage.materials or {}) do
                local list = index.usedBy[mat.itemId]
                if not list then
                    list = {}
                    index.usedBy[mat.itemId] = list
                end
                list[#list + 1] = { number = n, stage = stage, need = mat.need }
            end
        end
    end
    return index
end

-- Each craft run's place among the runs of its recipe (its Views.RowKey) in
-- a stage list, counted from 1: a rank step can split one recipe into two
-- runs, and only the run the player opened is drawn open.
-- Returns { [stage] = place }.
function Views.RunPlaces(stages)
    local places, seen = {}, {}
    for _, stage in ipairs(stages or {}) do
        if stage.kind == "craft" then
            local key = Views.RowKey(stage)
            seen[key] = (seen[key] or 0) + 1
            places[stage] = seen[key]
        end
    end
    return places
end

-- What a run uses, one chip per reagent in recipe order: "<need> <name>",
-- and in its tag what is still to do - the earlier runs that make some of it
-- ("from 1"), what is still to get ("buy 14", or "make 14" when the shopping
-- list makes it, with "no buy price" when it has none; "get 14" when it has
-- no auction price: the player gets it himself) - joined with ", "; no tag
-- when there is nothing to say. Green with a tick: owned stock and earlier
-- runs cover it; white: some of it is to get; orange: to get, and no price to
-- buy it. `crafted` = { [itemId] = true } for the shopping list's crafted rows.
local function ReagentChips(stage, numberOf, crafted)
    local chips = {}
    for _, mat in ipairs(stage.materials or {}) do
        local notes = {}
        if mat.made and mat.madeBy then
            local from, seen = {}, {}
            for _, maker in ipairs(mat.madeBy) do
                local n = numberOf[maker]
                if n and not seen[n] then
                    seen[n] = true
                    from[#from + 1] = tostring(n)
                end
            end
            if #from > 0 then notes[#notes + 1] = "from " .. Views.JoinAnd(from) end
        end
        local unpriced = false
        if mat.missing > 0 then
            if crafted[mat.itemId] then
                notes[#notes + 1] = "make " .. tostring(mat.missing)
                -- Made, but with no price to buy it: the run's cost (its
                -- reagents at what they cost to buy) is not known (P129).
                if not mat.price then
                    notes[#notes + 1] = "no buy price"
                    unpriced = true
                end
            elseif not mat.price then
                -- No auction price: the player gets it himself.
                notes[#notes + 1] = "get " .. tostring(mat.missing)
                unpriced = true
            else
                notes[#notes + 1] = "buy " .. tostring(mat.missing)
            end
        end
        local chip = {
            text = tostring(mat.need) .. " " .. tostring(mat.name or "Unknown"),
            tag = #notes > 0 and table.concat(notes, ", ") or nil,
            icon = mat.icon, itemId = mat.itemId,
        }
        if mat.missing <= 0 then
            chip.check, chip.color = true, GREEN
        elseif unpriced then
            chip.color = ORANGE
        else
            chip.color = WHITE
        end
        chips[#chips + 1] = chip
    end
    return chips
end

-- Where the player is in the list: the current stage, or the run (or gap)
-- right after the learn and rank steps that come before it.
local function CurrentRow(view)
    local stages = view.stages or {}
    local index = view.summary and view.summary.currentIndex
    while index and stages[index] and (stages[index].kind == "learn" or stages[index].kind == "rank") do
        index = index + 1
    end
    return index and stages[index] or nil
end

-- A reagent the run still has to get (to buy, or made by the shopping list)
-- has no price to buy it: the run's cost, its reagents at what they cost to
-- buy, is not known.
local function UnpricedToBuy(stage)
    for _, mat in ipairs(stage.materials or {}) do
        if mat.missing > 0 and not mat.price then return true end
    end
    return false
end

-- One orange line per reagent of the run the player gets himself (still to
-- get, no price, not made by the list): "Raw Summer Bass: no auction price -
-- get it yourself"; and per reagent still to get at an old price
-- (PriceManager:OldPrices). `crafted` as in ReagentChips.
local function PriceLines(rows, stage, view, crafted, card, alpha, onClick)
    local args = view.path and view.path.planArgs
    local old = args and args.oldPrices or {}
    for _, mat in ipairs(stage.materials or {}) do
        local text
        if mat.missing > 0 and not mat.price and not crafted[mat.itemId] then
            text = ": no auction price - get it yourself"
        elseif mat.missing > 0 and old[mat.itemId] then
            text = crafted[mat.itemId] and ": made of materials without a current price, older ones are counted"
                or ": no current price, an older one is counted"
        end
        if text then
            rows[#rows + 1] = { kind = "line", card = card, stage = stage, wrap = true, color = ORANGE,
                                text = tostring(mat.name or "Unknown") .. text, alpha = alpha, onClick = onClick }
        end
    end
end

-- One orange line on a run whose recipe LazyProf never picks by itself (it is
-- in the plan because the player chose it): how long its own cooldown makes
-- the run, or how many of the material on a cooldown it needs.
local function CooldownLine(rows, stage, card, alpha, onClick)
    local why = LazyProf.Cooldowns:Of(stage.recipe)
    if not why then return end
    local need = 0
    for _, mat in ipairs(stage.materials or {}) do
        if mat.itemId == why.itemId then need = need + mat.need end
    end
    rows[#rows + 1] = { kind = "line", card = card, stage = stage, wrap = true, color = ORANGE, alpha = alpha,
                        text = Text.CooldownRun(why, stage.quantity, need), onClick = onClick }
end

-- Every reagent of the run without a price to buy it is one the shopping
-- list makes (`crafted` as in ReagentChips).
local function UnpricedAllMade(stage, crafted)
    local any = false
    for _, mat in ipairs(stage.materials or {}) do
        if mat.missing > 0 and not mat.price then
            if not crafted[mat.itemId] then return false end
            any = true
        end
    end
    return any
end

-- An alternative's cost against the run's, for the player: "+3g 35s" in
-- white, a green "-40s", a grey "same cost". Returns the text and its colour.
local function CostDifference(copper)
    local amount = Round(math.abs(copper))
    if amount == 0 then return "same cost", GREY end
    if copper < 0 then return "-" .. Short(amount), GREEN end
    return "+" .. Short(amount), WHITE
end

-- An alternative's crafts against the run's: a green "3 crafts fewer" or
-- "1 craft fewer", a white "4 crafts more" or "1 craft more", a grey "same
-- crafts". Returns the text and its colour.
local function CraftsDifference(n)
    if n == 0 then return "same crafts", GREY end
    local count = math.abs(n)
    local text = string.format("%d %s %s", count, count == 1 and "craft" or "crafts", n < 0 and "fewer" or "more")
    return text, n < 0 and GREEN or WHITE
end

-- An alternative's name. One whose recipe is still to learn says so, with the
-- fee when one is known (not on the VANILLA profile, where the recipe data
-- types every recipe as trainer-taught and the fee comes from that typing).
local function AlternativeName(alt, profile)
    local name = alt.recipe.name or "Unknown"
    if alt.recipe.learned then return name end
    if alt.fee > 0 and profile ~= "VANILLA" then
        return name .. " (learn " .. Money(alt.fee) .. ")"
    end
    if profile ~= "VANILLA" and Utils.FeeUnknown(alt.recipe) then
        return name .. " (to learn, " .. FEE_NOT_KNOWN .. ")"
    end
    return name .. " (to learn)"
end

-- The alternative to offer under a run's row: the best usable one, when it is
-- cheaper for the player or close - at most Views.CLOSE_ALTERNATIVE of what
-- the run costs the player dearer. That cost is the run's net cost: its
-- reagents still to buy and the recipe's fee, less what its crafts sell for.
-- A run that pays for itself (no net cost, or a gain) gets none: with nothing
-- left to save, the "cheaper" recipe is the one whose crafts sell for more,
-- and chasing that is not what the list is for.
-- Only the first of the stage's alternatives is considered. They are sorted
-- usable, covering the run and priced first, so when that one cannot be
-- obtained, is left out for a long cooldown, cannot cover the run or has no
-- price (or an old one), there is none to offer.
-- None either on a run the player pinned or has finished, or whose own cost
-- is not known.
local function CloseAlternative(stage)
    if stage.pinned or stage.done or UnpricedToBuy(stage) then return nil end
    local alt = stage.alternatives and stage.alternatives[1]
    if not alt or alt.unavailable or alt.leftOut or alt.covers == false or not alt.priced or alt.old then return nil end
    local net = stage.outOfPocketCost + (stage.feeIncluded and 0 or (stage.fee or 0)) - (stage.sale or 0)
    if net > 0 and alt.costDelta <= Views.CLOSE_ALTERNATIVE * net then
        return alt
    end
    return nil
end

-- What an opened step shows in its frame, in place of its reagents: with More
-- options the cost per craft and what the run costs at market prices when
-- owned stock lowers it (no row while a price is missing); "Your choice" and
-- Reset on a pinned run; why a green recipe is there; the reagent table;
-- what a craft sells for; how to learn the recipe while that is still to do
-- (`learn` is the run's learn step, nil once learned); both craft counts when
-- spare crafts changed the count; and the actions: Recipe details, the other
-- recipes for the run's range (not on a finished run: nothing can be changed
-- there), and "Hide details". A finished run's rows are dimmed with it.
local function AddOpenedRun(rows, stage, learn, view, ctx, card, toggle)
    local path, recipe = view.path, stage.recipe
    local function add(row)
        row.card = card
        if stage.done then row.alpha = 0.5 end
        rows[#rows + 1] = row
    end

    if view.advanced and not UnpricedToBuy(stage) then
        local parts = {}
        if stage.quantity > 0 then
            parts[#parts + 1] = Short(stage.outOfPocketCost / stage.quantity) .. " per craft"
        end
        if stage.outOfPocketCost < stage.cost then
            parts[#parts + 1] = Money(stage.cost) .. " at market prices for the run"
        end
        if #parts > 0 then
            add({ kind = "line", height = 16, wrap = true, color = GREY, text = table.concat(parts, "; ") })
        end
    end
    if stage.pinned then
        add({
            kind = "line", text = "Your choice", color = { 0.4, 0.7, 1 },
            -- (Full size, as the same action in the Other recipes panel.)
            button = { text = "Reset", full = true, onClick = function() ctx.onResetPin(stage) end,
                tooltip = { { text = "Let the planner choose again", r = 1, g = 1, b = 1 } } },
        })
    end
    if stage.bridge then
        add({ kind = "line", wrap = true, color = DIFFICULTY_COLOR.green, text = BRIDGE_TEXT })
    end

    -- (No row of this table carries a mark or a button, so it is drawn
    -- without the mark column: the reagents' names get that room.)
    local function addReagent(row)
        row.layout = "nomark"
        add(row)
    end
    addReagent(Views.ReagentHeader())
    for _, mat in ipairs(stage.materials or {}) do
        addReagent(Views.ReagentRow(mat))
    end
    if (stage.saleEach or 0) > 0 then
        local sources = view.sale and view.sale.sources
        add({ kind = "line", height = 16, color = GREY, text = Text.SellsFor(stage.saleEach, sources and sources[recipe.id]) })
        if (stage.usedLater or 0) > 0 then
            add({ kind = "line", height = 16, color = GREY, text = Text.UsedLater(stage.usedLater, stage.quantity) })
        end
    end

    if learn then
        for _, line in ipairs(Text.LearnLines(learn, view.profile, path.profession)) do
            add({ kind = "line", wrap = true, height = 16, text = line.text, color = LEARN_LINE_COLOR[line.color] or WHITE })
        end
        -- Trainers the player has visited that listed this recipe (never on
        -- the VANILLA profile, where "trainer-taught" is not trusted).
        if learn.sourceInfo and learn.sourceInfo.type == "trainer" and view.profile ~= "VANILLA" then
            for _, row in ipairs(Views.TrainerRows(path, recipe.id, "Trainers you visited that teach it:")) do
                add(row)
            end
        end
        if view.hiddenRecipeId and view.hiddenRecipeId == recipe.id then
            add({ kind = "line", wrap = true, color = ORANGE, text = HIDDEN_TEXT })
        end
    end

    if stage.margin and stage.quantity ~= stage.baseQuantity then
        add({ kind = "line", height = 16, color = GREY,
              text = string.format("%d crafts expected, %d with spare crafts", stage.baseQuantity, stage.quantity) })
    end

    local buttons = {
        { text = "Recipe details", onClick = function() ctx.onShowRecipe(recipe, stage.fromDisplay) end },
    }
    local alts = stage.alternatives or {}
    if #alts > 0 and not stage.done then
        buttons[2] = {
            text = "Other recipes (" .. #alts .. ")", pressed = (view.otherRecipesFrom == stage.from),
            onClick = function() ctx.onOtherRecipes(stage) end,
        }
    end
    add({ kind = "actions", stage = stage, buttons = buttons, toggle = { text = "Hide details", up = true, onClick = toggle } })
end

-- What a step costs, at its right: the reagents still to buy, "nothing to
-- buy" when there are none, "?" when one of them has no price to buy it.
-- Returns the amount, its colour (nil: white) and the caption under it.
local function StepAmount(stage, unpriced)
    if unpriced then
        return "?", ORANGE, STEP_CAPTION
    end
    if Round(stage.outOfPocketCost) <= 0 then
        return "nothing to buy", GREEN, nil
    end
    return Money(stage.outOfPocketCost), nil, STEP_CAPTION
end

-- A craft run as a framed step: its header row, the "Learn first" strip
-- while its recipe is still to learn, then - closed - its reagents as chips
-- (with the line of a long cooldown (CooldownLine), the hint when the
-- profession window hides the recipe, and the close alternative), or - opened -
-- what AddOpenedRun shows. Every row carries the card "step:<number>".
-- `number` is the run's number in the list; `index` is Views.CraftIndex of the
-- stages and `crafted` the shopping list's crafted items (ReagentChips);
-- `place` the run's place among its recipe's runs (Views.RunPlaces).
local function AddRun(rows, stage, learn, isCurrent, number, place, index, crafted, view, ctx)
    local recipe = stage.recipe
    local card = "step:" .. number
    local style = isCurrent and "current" or "plain"
    local unpriced = UnpricedToBuy(stage)
    -- A finished run (the what-if from skill 1 has them) keeps its cost: the
    -- account still counts it. It is dimmed instead, frame and rows.
    local amount, amountColor, caption = StepAmount(stage, unpriced)
    local alpha = stage.done and 0.5 or 1
    local tooltip = CraftTooltip(stage, unpriced, unpriced and UnpricedAllMade(stage, crafted))
    tooltip[#tooltip + 1] = { text = "Click to open or close", r = 0.5, g = 0.5, b = 0.5 }
    -- Closed until the player opens it. A click asks for the other state.
    local stored = view.expanded and view.expanded[Views.RowKey(stage)]
    if stored == true then stored = 1 end
    local open = stored == place
    local function toggle() ctx.onToggleExpand(stage, not open) end
    rows[#rows + 1] = {
        kind = "step", card = card, cardStyle = style, badge = { text = tostring(number), style = style },
        stage = stage, open = open, icon = stage.icon, linkId = recipe.itemId,
        text = Text.RecipeCount(stage), color = Views.DifficultyColor(stage.color),
        tag = isCurrent and "NOW" or nil,
        sub = string.format("Skill %d to %d - ", stage.fromDisplay, stage.toDisplay) .. ColorWords(Text.ColorChanges(stage))
            .. (stage.bridge and BRIDGE_SUB or ""),
        amount = amount, amountColor = amountColor, caption = caption,
        alpha = alpha, cardAlpha = stage.done and 0.5 or nil, tooltip = tooltip, onClick = toggle,
    }

    if learn then
        local learnTip = { { text = "Learn " .. (recipe.name or "the recipe"), r = 1, g = 1, b = 1 } }
        for _, line in ipairs(Text.LearnLines(learn, view.profile, view.path.profession)) do
            learnTip[#learnTip + 1] = { text = line.text, r = 0.7, g = 0.7, b = 0.7 }
        end
        -- The fee only where the source may be named (Text.LearnShort says
        -- nothing where it may not: the VANILLA profile).
        local fee
        if Text.LearnShort(learn, view.profile) then
            fee = (learn.fee or 0) > 0 and Money(learn.fee) or (Utils.FeeUnknown(recipe) and FEE_NOT_KNOWN) or nil
        end
        rows[#rows + 1] = {
            kind = "line", card = card, box = "learn", icon = Views.ICON_LEARN, stage = learn, linkId = PatternId(learn),
            text = Text.LearnWhere(learn, view.profile), right = fee, color = LEARN_COLOR, rightColor = LEARN_COLOR,
            alpha = learn.done and 0.5 or 1, tooltip = learnTip, onClick = toggle,
        }
    end

    if open then
        CooldownLine(rows, stage, card, alpha, toggle)
        PriceLines(rows, stage, view, crafted, card, alpha, toggle)
        AddOpenedRun(rows, stage, (learn and not learn.done) and learn or nil, view, ctx, card, toggle)
        return
    end
    rows[#rows + 1] = {
        kind = "chips", card = card, stage = stage, chips = ReagentChips(stage, index.numberOf, crafted),
        toggle = { text = "Details", onClick = toggle }, onClick = toggle, alpha = alpha,
    }
    CooldownLine(rows, stage, card, alpha, toggle)
    PriceLines(rows, stage, view, crafted, card, alpha, toggle)
    -- Said once, in the run with the "Learn first" strip (a rank step can
    -- split a recipe into several runs); inside an opened run the same text
    -- is part of its learn lines.
    if learn and view.hiddenRecipeId and view.hiddenRecipeId == recipe.id then
        rows[#rows + 1] = { kind = "line", card = card, wrap = true, stage = stage, color = ORANGE, text = HIDDEN_TEXT,
                            alpha = alpha, onClick = toggle }
    end
    local alt = CloseAlternative(stage)
    if alt then
        -- (Inside the grey line only a saving has a colour of its own.)
        local difference, differenceColor = CostDifference(alt.costDelta)
        if differenceColor == GREEN then difference = Green(difference) end
        -- (It wraps rather than cut the difference at its end.)
        rows[#rows + 1] = {
            kind = "line", card = card, stage = stage, alt = alt, color = GREY, wrap = true, linkId = alt.recipe.itemId,
            text = "Close alternative: " .. AlternativeName(alt, view.profile) .. ", " .. difference,
            tooltip = AlternativeTooltip(alt, stage, view.profile),
            action = { text = "Compare", onClick = function() ctx.onOtherRecipes(stage) end },
        }
    end
end

-- "Train the next rank before 150": a frame of its own. Its tooltip is the
-- rank sentence and the trainers of the profession the player has visited.
local function RankRow(stage, view)
    local path = view.path
    local tooltip = { { text = Text.RankLine(stage, view.liveCap, path.profession, path.hasProfession), r = 1, g = 1, b = 1 } }
    local label = string.format("%s trainers you have visited (not every trainer teaches every rank):", tostring(path.profession))
    for i, row in ipairs(Views.TrainerRows(path, nil, label)) do
        tooltip[#tooltip + 1] = { text = (i > 1 and "  " or "") .. row.text, r = 0.7, g = 0.7, b = 0.7 }
    end
    return { kind = "line", card = "rank:" .. stage.key, stage = stage, height = 18, text = Text.RankShort(stage),
             color = GOLD, alpha = stage.done and 0.5 or 1, tooltip = tooltip }
end

-- Is a run of the plan made with a recipe that is green somewhere in it?
function Views.GreenInPlan(view)
    for _, stage in ipairs(view.stages or {}) do
        if stage.kind == "craft" then
            if stage.color == "green" then return true end
            for _, change in ipairs(stage.colorChanges or {}) do
                if change.color == "green" then return true end
            end
        end
    end
    return false
end

Views.GREEN_CARD = "green"   -- its frame's key in the list

-- Green recipes, above the plan: the offer (what they would change, how sure
-- that is, and the two answers), or - once taken - that they are in the plan,
-- or allowed and not needed, with the way back. Nothing after a no or with
-- the option on.
local function AddGreen(rows, view, ctx)
    local card = Views.GREEN_CARD
    if view.greenTaken then
        rows[#rows + 1] = {
            kind = "line", card = card, cardStyle = "ready", wrap = true, color = GREY,
            text = Views.GreenInPlan(view) and Text.GREEN_TAKEN or Text.GREEN_UNUSED,
            button = { text = "Leave them out", full = true, onClick = function() ctx.onGreen("no") end },
        }
    elseif view.greenOffer then
        rows[#rows + 1] = { kind = "line", card = card, cardStyle = "ready", wrap = true, color = WHITE,
                            text = Text.GreenOffer(view.greenOffer) }
        rows[#rows + 1] = { kind = "line", card = card, wrap = true, color = DIM, text = Text.GREEN_OFFER_NOTE }
        rows[#rows + 1] = { kind = "actions", card = card, buttons = {
            { text = "Use green recipes", onClick = function() ctx.onGreen("yes") end },
            { text = "No thanks", onClick = function() ctx.onGreen("no") end },
        } }
    end
end

-- A range no recipe covers: a red-tinted frame of its own, "NOW" at its right
-- while the player is in it. Under it, each only when there is something to
-- say: a dim line (Text.GapHint: what to do about missing prices, or why
-- recipes on a long cooldown are not chosen), the patterns that would help
-- (Text.PatternHelp), and the button for what could cover the stretch, in the
-- Other recipes panel.
local function AddGap(rows, stage, isCurrent, view, ctx)
    local card = "gap:" .. stage.key
    local alpha = stage.done and 0.5 or 1
    rows[#rows + 1] = {
        kind = "line", card = card, cardStyle = "gap", stage = stage,
        text = Text.GapText(stage), color = GAP_RED, wrap = true,
        right = isCurrent and "NOW" or nil, rightColor = isCurrent and GOLD or nil,
        alpha = alpha, tooltip = GapTooltip(stage),
    }
    local hint, help = Text.GapHint(stage), Text.PatternHelp(stage.patterns)
    if hint then
        rows[#rows + 1] = { kind = "line", card = card, stage = stage, wrap = true, color = DIM, alpha = alpha, text = hint }
    end
    if help then
        rows[#rows + 1] = { kind = "line", card = card, stage = stage, wrap = true, color = GREY, alpha = alpha, text = help }
    end
    local alts = stage.alternatives or {}
    if #alts > 0 then
        rows[#rows + 1] = { kind = "actions", card = card, stage = stage, buttons = {
            { text = "Other recipes (" .. #alts .. ")", pressed = (view.otherRecipesFrom == stage.from),
              onClick = function() ctx.onOtherRecipes(stage) end },
        } }
    end
end

-- The Crafts tab: the path in skill order, each craft run a framed, numbered
-- step (AddRun) - the run the player is on singled out ("current" frame and
-- badge, "NOW") - with rank steps and gaps as frames of their own without a
-- number. Above them, in a frame of its own, the offer of green recipes or
-- that they are in the plan or allowed (AddGreen). A last dim line says what
-- Details shows. (The title above the list, "2 recipes, 8 crafts", is
-- Views.ListTitle.)
-- Rows carry `stage` for the caller (and `alt` on the close alternative); a
-- step's row also `open` (true | false): whether it is shown opened.
-- State is kept under Views.RowKey(stage), which does not change when the
-- path is planned again from another skill:
--   view.expanded[key]       the place (Views.RunPlaces) of the recipe's run
--                            that is open (true: the first); nil = closed
--   view.otherRecipesFrom    the start skill (stage.from) of the run the
--                            Other recipes panel shows: its button is pressed
-- ctx: onToggleExpand(stage, open) - `open` is the state the click asks for -
-- onShowRecipe(recipe, skill), onOtherRecipes(stage), onResetPin(stage),
-- onGreen("yes" | "no").
function Views.Path(view, ctx)
    local path = view.path
    if not path then return {} end
    if path.nothingLeft then
        return Views.Notice(view)
    end
    local stages = view.stages or {}
    if #stages == 0 then
        return { { kind = "line", height = 26, text = "No steps to show.", color = DIM } }
    end

    local index = Views.CraftIndex(stages)
    local crafted = {}
    for _, row in ipairs(view.missing and view.missing.rows or {}) do
        if row.crafted then crafted[row.itemId] = true end
    end
    local rows = {}
    local current = CurrentRow(view)
    local places = Views.RunPlaces(stages)
    AddGreen(rows, view, ctx)
    local learn = nil   -- the learn step waiting for its run's row
    for _, stage in ipairs(stages) do
        if stage.kind == "learn" then
            learn = stage
        elseif stage.kind == "craft" then
            local itsLearn = (learn and learn.recipe.id == stage.recipe.id) and learn or nil
            learn = nil
            AddRun(rows, stage, itsLearn, stage == current, index.numberOf[stage], places[stage], index, crafted, view, ctx)
        elseif stage.kind == "rank" then
            rows[#rows + 1] = RankRow(stage, view)
        elseif stage.kind == "gap" then
            AddGap(rows, stage, stage == current, view, ctx)
        end
    end
    if next(index.numberOf) then
        rows[#rows + 1] = { kind = "line", height = 18, color = DIM, text = DETAILS_HINT }
    end
    return rows
end

-- The title above the list, { title, right }:
--   found given     "Recipes found" and how many (a recipe search shows them)
--   "path"          "Your plan", "2 recipes, 22 crafts" ("" without a craft run)
--   "shopping"      "Your shopping list", what is left to buy: "2 reagents and
--                   1 recipe to buy", "nothing to buy" (reagents: shopping rows
--                   with something to buy; recipes: the list's recipe rows)
-- No path, or nothing left: both empty (the window shows no title then).
function Views.ListTitle(view, tab, found)
    if found then
        return { title = "Recipes found", right = tostring(found) }
    end
    local path = view and view.path
    if not path or path.nothingLeft then
        return { title = "", right = "" }
    end
    if tab == "shopping" then
        local missing = view.missing or {}
        local reagents = CountToBuy(missing.rows)
        local recipes = #(missing.recipeRows or {})
        local parts = {}
        if reagents > 0 then
            parts[#parts + 1] = string.format("%d %s", reagents, reagents == 1 and "reagent" or "reagents")
        end
        if recipes > 0 then
            parts[#parts + 1] = string.format("%d %s", recipes, recipes == 1 and "recipe" or "recipes")
        end
        return { title = "Your shopping list",
                 right = #parts > 0 and (table.concat(parts, " and ") .. " to buy") or "nothing to buy" }
    end
    local index = Views.CraftIndex(view.stages)
    local right = ""
    if next(index.numberOf) then
        right = string.format("%d %s, %d %s", index.recipes, index.recipes == 1 and "recipe" or "recipes",
            index.crafts, index.crafts == 1 and "craft" or "crafts")
    end
    return { title = "Your plan", right = right }
end

-- Other recipes panel ------------------------------------------------------------

-- Whether an alternative's recipe is known, and what learning it costs: "you
-- know it", "to learn: 55s 90c" when a fee is known, else "to learn" (no fee
-- on the VANILLA profile: AlternativeName's rule).
local function LearnNote(alt, profile)
    if alt.recipe.learned then return "you know it" end
    if alt.fee > 0 and profile ~= "VANILLA" then
        return "to learn: " .. Money(alt.fee)
    end
    if profile ~= "VANILLA" and Utils.FeeUnknown(alt.recipe) then
        return "to learn, " .. FEE_NOT_KNOWN
    end
    return "to learn"
end

-- The Other recipes panel for a gap: what could cover the stretch.
--   a section title, "Gap" with "skill 245 to 250" at the right
--   the gap's hint (Text.GapHint), when it has one
--   the column titles, "Recipe" and "Cost a point"
--   one row per alternative (Stages' order), each with Use but the patterns:
--     unpriced - known or to learn, and which reagents have no auction price
--     pattern  - where it comes from and its cost a point; no Use: the
--                player cannot get it yet
--     green    - known or to learn; its cost a point (the fee not in it) and
--                its chance
--     leftOut  - known or to learn, and what is on a long cooldown
--   a last line saying what Use does, when a row has it
local function GapRecipes(view, stage, ctx)
    local range = string.format("%d to %d", stage.fromDisplay, stage.toDisplay)
    local metrics = LazyProf.Widgets and LazyProf.Widgets.RowListMetrics
    local rows = {
        { kind = "group", stage = stage, text = "Gap", right = "skill " .. range, rightColor = GREY },
    }
    local hint = Text.GapHint(stage)
    if hint then
        rows[#rows + 1] = { kind = "line", stage = stage, wrap = true, color = GREY, text = hint }
    end
    local buttonRoom = metrics and metrics.PICK_BUTTON_ROOM
    rows[#rows + 1] = { kind = "line", font = "GameFontNormalSmall", color = GOLD, text = "Recipe",
                        right = "Cost a point", rightColor = GOLD, rightInset = buttonRoom }
    local usable = false
    for _, alt in ipairs(stage.alternatives or {}) do
        local icon, iconMissing = LazyProf.Stages.RunIcon(alt.recipe)
        local row = {
            kind = "pick", stage = stage, alt = alt, icon = icon, iconMissing = iconMissing, linkId = alt.recipe.itemId,
            text = alt.recipe.name or "Unknown", color = Views.DifficultyColor(alt.color),
            sub = LearnNote(alt, view.profile),
            onClick = function() ctx.onShowRecipe(alt.recipe, stage.fromDisplay) end,
            button = { text = "Use", tooltip = UseTooltip(alt), onClick = function() ctx.onUseAlternative(stage, alt) end },
        }
        if alt.kind == "pattern" then
            -- (Its cost stands over the others', which have a button.)
            row.button, row.rightInset = nil, buttonRoom
            row.sub = "pattern: " .. Text.PatternSource(alt.source)
            row.tooltip = { { text = alt.recipe.name or "Unknown", r = 1, g = 1, b = 1 },
                { text = "Not currently obtainable", r = 1, g = 0.3, b = 0.3 },
                { text = "Click for recipe details", r = 0.5, g = 0.5, b = 0.5 } }
        else
            usable = true
        end
        if alt.kind == "leftOut" then
            row.sub = row.sub .. ", " .. Text.LeftOutNote(alt)
        elseif alt.costPerPoint then
            row.right, row.rightColor = Short(Round(alt.costPerPoint)) .. " a point", WHITE
        end
        if alt.kind == "green" then
            row.right2, row.right2Color = string.format("%d%% chance", math.floor(alt.chance * 100 + 0.5)), GREY
        elseif alt.unpricedNames and #alt.unpricedNames > 0 then
            row.sub = row.sub .. ", " .. Text.NoPriceFor(alt.unpricedNames)
        end
        rows[#rows + 1] = row
    end
    if usable then
        rows[#rows + 1] = { kind = "line", wrap = true, color = GREY,
                            text = "Use puts the recipe into the plan for skill " .. range .. " and plans again." }
    end
    return rows
end

-- The rows of the Other recipes panel beside the window: what else could
-- cover the craft run `stage` of `view`, against what the plan does there.
--   a section title, "Step 1" with "skill 282 to 290" at the right
--   the plan's own run in a gold frame (card "plan"): its icon, "12x Blue
--     Suede Shoulders" in its colour, "In your plan" ("Your choice" and Reset
--     on a pinned run) and its cost as its step shows it
--   the column titles, "Recipe" and "Cost against the plan"
--   one row per alternative, every one of them in the stage's order (usable,
--     covering the run and cheapest first): the crafted item's icon
--     (Stages.RunIcon, `iconMissing` while it is the question mark), the name
--     in its difficulty colour, whether it is known or to learn, and at the
--     right what it changes for the player - the cost over the run over the
--     crafts (CostDifference, CraftsDifference; the crafts only when the
--     run's own cost leaves out a reagent without a price), or how far it gets
--     when it cannot cover the run; one without a price says under its name
--     which reagents have none ("no auction price for ..."), one LazyProf never
--     picks by itself what is on a long cooldown (Text.LeftOutNote), one that
--     needs a reagent nobody is known to sell now which (Text.OldPriceFor); half
--     strength when it cannot be obtained; a click shows its recipe details,
--     Use puts it into the plan
--   a last line saying what Use does
-- Rows carry `stage`, and `alt` on an alternative's row.
-- ctx: onShowRecipe(recipe, skill), onUseAlternative(stage, alt), onResetPin(stage).
function Views.OtherRecipes(view, stage, ctx)
    if stage.kind == "gap" then
        return GapRecipes(view, stage, ctx)
    end
    local number = Views.CraftIndex(view.stages).numberOf[stage]
    local range = string.format("%d to %d", stage.fromDisplay, stage.toDisplay)
    local rows = {
        { kind = "group", stage = stage, text = "Step " .. tostring(number or ""), right = "skill " .. range, rightColor = GREY },
    }
    local runUnpriced = UnpricedToBuy(stage)
    local amount, amountColor = StepAmount(stage, runUnpriced)
    rows[#rows + 1] = {
        kind = "pick", card = "plan", cardStyle = "current", stage = stage, icon = stage.icon,
        linkId = stage.recipe and stage.recipe.itemId,
        text = Text.StepRecipeText(stage), color = Views.DifficultyColor(stage.color),
        sub = stage.pinned and "Your choice" or "In your plan",
        right = amount, rightColor = amountColor,
        button = stage.pinned and {
            text = "Reset", onClick = function() ctx.onResetPin(stage) end,
            tooltip = { { text = "Let the planner choose again", r = 1, g = 1, b = 1 } },
        } or nil,
    }
    -- (The cost's title stands over the differences, not over the Use
    -- buttons: it keeps the room the pick rows keep for theirs.)
    local metrics = LazyProf.Widgets and LazyProf.Widgets.RowListMetrics
    rows[#rows + 1] = { kind = "line", font = "GameFontNormalSmall", color = GOLD, text = "Recipe",
                        right = "Cost against the plan", rightColor = GOLD,
                        rightInset = metrics and metrics.PICK_BUTTON_ROOM }
    for _, alt in ipairs(stage.alternatives or {}) do
        local icon, iconMissing = LazyProf.Stages.RunIcon(alt.recipe)
        local row = {
            kind = "pick", stage = stage, alt = alt, icon = icon, iconMissing = iconMissing, linkId = alt.recipe.itemId,
            text = alt.recipe.name or "Unknown", color = Views.DifficultyColor(alt.color),
            sub = LearnNote(alt, view.profile),
            alpha = alt.unavailable and 0.5 or nil,
            tooltip = AlternativeTooltip(alt, stage, view.profile),
            onClick = function() ctx.onShowRecipe(alt.recipe, stage.fromDisplay) end,
            button = { text = "Use", tooltip = UseTooltip(alt), onClick = function() ctx.onUseAlternative(stage, alt) end },
        }
        if alt.leftOut then
            row.sub = row.sub .. ", " .. Text.LeftOutNote(alt.leftOut)
        end
        if alt.old then
            row.sub = row.sub .. ", " .. Text.OldPriceFor(alt.old)
        end
        if alt.covers == false then
            row.right, row.rightColor = ReachText(stage, alt), GREY
        elseif alt.priced and runUnpriced then
            -- The run's own cost leaves out a reagent without a price to buy
            -- it: a cost difference against it would compare unlike
            -- amounts (as CloseAlternative), so only the crafts are said.
            row.right, row.rightColor = CraftsDifference(alt.craftsDelta)
        elseif alt.priced then
            row.right, row.rightColor = CostDifference(alt.costDelta)
            row.right2, row.right2Color = CraftsDifference(alt.craftsDelta)
        elseif alt.unpricedNames and #alt.unpricedNames > 0 then
            -- (Said under the name: which reagents, not just that one is missing.)
            row.sub = row.sub .. ", " .. Text.NoPriceFor(alt.unpricedNames)
        end
        rows[#rows + 1] = row
    end
    rows[#rows + 1] = { kind = "line", wrap = true, color = GREY,
                        text = "Use puts the recipe into the plan for skill " .. range .. " and plans again." }
    return rows
end

-- Shopping tab -------------------------------------------------------------------

-- Owned stock that is not in the bags: where to fetch it first. Same sections
-- and colours the shopping list has always had.
local COLLECT = {
    { list = "fromBank", label = "From bank", color = { 0.4, 1, 0.4 },
      tip = function(mat) return string.format("In bank: %d | Grab: %d", mat.have, mat.missing) end },
    { list = "fromMail", label = "Check mail", color = { 0.4, 0.8, 1 },
      tip = function(mat) return string.format("In mail: %d | Grab: %d", mat.have, mat.missing) end },
    { list = "fromAuctions", label = "Cancel from AH", color = { 1, 0.6, 0.2 },
      tip = function(mat) return string.format("Listed on AH: %d | Cancel: %d", mat.have, mat.missing) end,
      warning = "Requires cancelling your auction" },
    { list = "fromGuildBank", label = "From guild bank", color = { 0.2, 0.8, 0.8 },
      tip = function(mat) return string.format("In guild bank: %d | Withdraw: %d", mat.have, mat.missing) end,
      warning = "Shared resource - others may need these" },
    { list = "fromAlts", label = "From alts", color = { 0.8, 0.6, 1 } },
}

-- The line over the list on the Crafts tab: what to do before crafting.
-- Returns { kind, text, button } or nil (no path, nothing left, or the player
-- is on a gap). First that applies:
--   shop    anything to fetch, buy, get yourself or make: "Before you
--           craft: take 64 Blue Dye from the bank, then buy 2 reagents and 1
--           recipe." (button = true: it points at the Shopping tab); a
--           reagent with no auction price is not bought: "get 20 Raw Summer
--           Bass yourself" (one) or "get 3 reagents yourself" (several)
--   learn   the step the player is on is a recipe to learn
--   rank    the step the player is on is a rank to train
--   ready   the player is on a craft run: "Ready: craft 12x Gloves."
local FETCH_PLACES = {
    { list = "fromBank", place = "the bank" },
    { list = "fromMail", place = "the mail" },
    { list = "fromAuctions", place = "your auctions" },
    { list = "fromGuildBank", place = "the guild bank" },
    { list = "fromAlts", place = "your alts" },
}

local function Plural(n, one, many)
    return string.format("%d %s", n, n == 1 and one or many)
end

function Views.NextStep(view)
    local path = view and view.path
    if not path or path.nothingLeft then return nil end
    local missing = view.missing or {}

    local parts = {}
    local fetched, only, place = 0, nil, nil
    for _, section in ipairs(FETCH_PLACES) do
        for _, mat in ipairs(missing[section.list] or {}) do
            fetched = fetched + 1
            only, place = mat, section.place
        end
    end
    if fetched == 1 then
        parts[#parts + 1] = string.format("take %d %s from %s", only.missing or 0, only.name or "Unknown", place)
    elseif fetched > 1 then
        parts[#parts + 1] = string.format("collect %d items", fetched)
    end

    local reagents = CountToBuy(missing.rows)
    local made, madeRow, own, ownRow = 0, nil, 0, nil
    for _, row in ipairs(missing.rows or {}) do
        if row.crafted then
            made = made + 1
            madeRow = row
        end
        if GetsItself(row) then
            own = own + 1
            ownRow = row
        end
    end
    local recipes = #(missing.recipeRows or {})
    if reagents > 0 and recipes > 0 then
        parts[#parts + 1] = string.format("buy %s and %s", Plural(reagents, "reagent", "reagents"),
            Plural(recipes, "recipe", "recipes"))
    elseif reagents > 0 then
        parts[#parts + 1] = "buy " .. Plural(reagents, "reagent", "reagents")
    elseif recipes > 0 then
        parts[#parts + 1] = "buy " .. Plural(recipes, "recipe", "recipes")
    end
    if own == 1 then
        parts[#parts + 1] = string.format("get %d %s yourself", ownRow.toBuy, ownRow.name or "Unknown")
    elseif own > 1 then
        parts[#parts + 1] = "get " .. Plural(own, "reagent", "reagents") .. " yourself"
    end
    if made == 1 then
        parts[#parts + 1] = string.format("make %d %s", madeRow.craftQuantity or 0, madeRow.name or "Unknown")
    elseif made > 1 then
        parts[#parts + 1] = "make " .. Plural(made, "reagent", "reagents")
    end
    if #parts > 0 then
        return { kind = "shop", button = true,
                 text = "Before you craft: " .. table.concat(parts, ", then ") .. "." }
    end

    local stages = view.stages or {}
    local index = view.summary and view.summary.currentIndex
    local stage = index and stages[index]
    if not stage then return nil end
    if stage.kind == "learn" then
        return { kind = "learn", text = "Before you craft: learn " .. tostring(stage.recipe and stage.recipe.name) .. "." }
    elseif stage.kind == "rank" then
        local short = Text.RankShort(stage)
        return { kind = "rank", text = "Before you craft: " .. short:sub(1, 1):lower() .. short:sub(2) .. "." }
    end
    local run = CurrentRow(view)
    if run and run.kind == "craft" then
        return { kind = "ready", text = string.format("Ready: craft %dx %s.", run.quantity or 0,
            tostring(run.recipe and run.recipe.name)) }
    end
    return nil
end

local function CollectRow(section, mat)
    local text = string.format("%dx %s", mat.missing, mat.name or "Unknown")
    local tooltip = {}
    if section.list == "fromAlts" then
        local names = {}
        tooltip[#tooltip + 1] = { text = "On your alts:", r = 0.8, g = 0.6, b = 1 }
        for _, char in ipairs(mat.characters or {}) do
            -- Character name without the realm part
            names[#names + 1] = (char.name:match("^([^-]+)") or char.name) .. ":" .. tostring(char.count)
            tooltip[#tooltip + 1] = { text = string.format("  %s: %d", char.name, char.count), r = 1, g = 1, b = 1 }
        end
        text = text .. " " .. Grey("(" .. table.concat(names, ", ") .. ")")
        tooltip[#tooltip + 1] = { text = "Transfer to this character before crafting", r = 0.6, g = 0.6, b = 0.6 }
    else
        if mat.purpose then
            text = text .. " " .. Grey("(" .. mat.purpose .. ")")
        end
        local c = section.color
        tooltip[#tooltip + 1] = { text = section.tip(mat), r = c[1], g = c[2], b = c[3] }
        if section.warning then
            tooltip[#tooltip + 1] = { text = section.warning, r = 0.6, g = 0.6, b = 0.6 }
        end
    end
    return {
        kind = "line", icon = mat.icon, lead = section.label, leadWidth = 96, leadColor = section.color,
        text = text, bg = BG_SUB, hoverBg = BG_ROW_HOVER,
        itemId = mat.itemId, link = mat.link, tooltip = tooltip,
    }
end

-- The craft / buy button of a craftable reagent. Its text is the state in
-- force; a click switches it, a right-click goes back to automatic.
local function ChoiceButton(row, ctx)
    -- The choice in force: the player's when one was made (also while the
    -- stock covers the need and nothing is crafted), else what the list does.
    local craft
    if row.choice then
        craft = (row.choice == "craft")
    else
        craft = row.crafted and true or false
    end
    local lines = {}
    if row.choice then
        lines[#lines + 1] = { text = craft and "You chose to craft this yourself." or "You chose to buy this.", r = 1, g = 1, b = 1 }
        if craft and not row.crafted then
            lines[#lines + 1] = { text = "Your stock covers it, so nothing has to be crafted now.", r = 0.7, g = 0.7, b = 0.7 }
        end
    else
        lines[#lines + 1] = { text = craft and row.alwaysCraft and "Chosen automatically: your settings craft what can be crafted."
            or craft and "Chosen automatically: crafting is cheaper."
            or "Chosen automatically: buying is cheaper, or automatic crafting is off.", r = 1, g = 1, b = 1 }
    end
    if row.craftRecipeName then
        lines[#lines + 1] = { text = "Recipe: " .. row.craftRecipeName, r = 0.7, g = 0.7, b = 0.7 }
    end
    lines[#lines + 1] = { text = "Click to switch. Right-click for automatic.", r = 0.5, g = 0.5, b = 0.5 }
    lines[#lines + 1] = { text = "This changes the shopping list only, not the path.", r = 0.5, g = 0.5, b = 0.5 }
    return {
        text = craft and "I craft it" or "I buy it",
        tooltip = lines,
        rightClick = true,
        onClick = function(mouseButton)
            if mouseButton == "RightButton" then
                ctx.onCraftChoice(row, nil)
            else
                ctx.onCraftChoice(row, craft and "buy" or "craft")
            end
        end,
    }
end

-- What a reagent of the shopping list is for, by the Crafts tab's numbers
-- (drawn as small badges after the text): { text = "for steps", badges =
-- { "1", "3" } } ("for step" for one), with after = ", to make Bolt of Linen
-- Cloth" when it is also made into a reagent the list crafts; { text = "to
-- make Bolt of Linen Cloth" } when it is needed only for that. nil when
-- nothing uses it. `index` is Views.CraftIndex of the stages, `parents`
-- { [itemId] = { name, ... } } the crafted rows each item is made into.
local function ShoppingNote(itemId, index, parents)
    local numbers, seen = {}, {}
    for _, use in ipairs(index.usedBy[itemId] or {}) do
        if not seen[use.number] then
            seen[use.number] = true
            numbers[#numbers + 1] = tostring(use.number)
        end
    end
    local makes = parents[itemId]
    local made = (makes and #makes > 0) and ("to make " .. Views.JoinAnd(makes)) or nil
    if #numbers > 0 then
        return { text = #numbers == 1 and "for step" or "for steps", badges = numbers, after = made and (", " .. made) or nil }
    elseif made then
        return { text = made }
    end
    return nil
end

-- `uses` (optional): the craft runs that use the item (CraftIndex.usedBy).
local function ShoppingTooltip(row, uses)
    local lines = {}
    local parts = {}
    if (row.inBags or 0) > 0 then parts[#parts + 1] = "bags " .. row.inBags end
    for _, source in ipairs({ { "bank", "bank" }, { "mail", "mail" }, { "auctions", "your auctions" },
                              { "guildBank", "guild bank" }, { "alts", "alts" } }) do
        local n = row.sources and row.sources[source[1]] or 0
        if n > 0 then parts[#parts + 1] = source[2] .. " " .. n end
    end
    lines[#lines + 1] = { text = string.format("Need: %d | Have: %d | Buy: %d", row.need or 0, row.have or 0, row.toBuy or 0), r = 1, g = 1, b = 1 }
    if #parts > 0 then
        lines[#lines + 1] = { text = "Using: " .. table.concat(parts, ", "), r = 0.7, g = 0.7, b = 0.7 }
    end
    if row.crafted then
        lines[#lines + 1] = { text = string.format("Craft %d with %s", row.craftQuantity or 0, tostring(row.craftRecipeName)), r = 0.4, g = 0.8, b = 1 }
    else
        local pm = LazyProf.PriceManager
        if pm and pm.PeekPriceInfo then
            lines[#lines + 1] = { text = pm.PriceLine(pm:PeekPriceInfo(row.itemId)), r = 0.7, g = 0.7, b = 0.7 }
        end
    end
    if uses and #uses > 0 then
        lines[#lines + 1] = { text = "Used by:", r = 1, g = 0.82, b = 0 }
        for _, use in ipairs(uses) do
            lines[#lines + 1] = { text = string.format("  %d. %s: %s", use.number, tostring(use.stage.recipe.name),
                tostring(use.need)), r = 0.7, g = 0.7, b = 0.7 }
        end
    end
    return lines
end

-- Rows to buy: priced ones first, the dearest first; then by name.
local function DearestFirst(a, b)
    local unpricedA, unpricedB = a.unpriced and true or false, b.unpriced and true or false
    if unpricedA ~= unpricedB then return unpricedB end
    local costA, costB = a.cost or 0, b.cost or 0
    if costA ~= costB then return costA > costB end
    if (a.name or "") ~= (b.name or "") then return (a.name or "") < (b.name or "") end
    return (a.itemId or 0) < (b.itemId or 0)
end

local function ByName(a, b)
    if (a.name or "") ~= (b.name or "") then return (a.name or "") < (b.name or "") end
    return (a.itemId or 0) < (b.itemId or 0)
end

-- The heads of the Shopping tab's frames (the Learn frame has the scroll of
-- the Crafts tab's "Learn first" strip, Views.ICON_LEARN), and the Buy cell
-- of a reagent already owned: a tick, drawn by the client from a texture.
Views.ICON_COLLECT = "Interface\\Icons\\INV_Misc_Bag_08"
Views.ICON_BUY = "Interface\\Icons\\INV_Misc_Coin_01"
Views.TICK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t"

-- Said on top of the Shopping tab when only the carried bags could count
-- although bank or alt stock was asked for: the stock scan's
-- view.stockMeta.bagsOnly (Inventory:ScanAll), set when the Syndicator addon,
-- which supplies bank and alt stock, is not installed.
Views.BAGS_ONLY_LINE = "Only the bags of this character are counted. Install Syndicator to count your bank and alts too."

-- A group head's total ends where the Cost column of the table under it
-- ends: the mark column's width, less the 4 the head keeps anyway.
local GROUP_EDGE = 4
local function TotalInset()
    local metrics = LazyProf.Widgets and LazyProf.Widgets.RowListMetrics
    return metrics and metrics.COL_MARK_WIDTH and (metrics.COL_MARK_WIDTH - GROUP_EDGE) or nil
end

-- The shopping list. view.missing is the shopping list of the whole path
-- (the account's, Pathfinder:CalculateMissingMaterials of every run). In
-- order:
--   a grey line when only the bags count though bank or alt stock was asked
--     for (Views.BAGS_ONLY_LINE above), in no frame
-- then up to four frames (rows sharing a `card`), in the order the player
-- acts, each under a "group" head row:
--   "Collect first" (card "collect", no total), when there is anything to
--     fetch: owned stock that is not in the bags, one row per item and place
--   "Buy" (card "buy"), always: its total is missing.buyTotal, the sum of
--     the Cost column, or "nothing to buy" in green when no row has anything
--     left to buy. In it: "No reagents needed in this path." when the path
--     needs none; else "No reagents left to buy." (green) when nothing is
--     left to buy, then the table (need / have / buy / cost, a "vendor"
--     mark): reagents with something left to buy, the dearest first (one
--     without an auction price is in "Get yourself" below); then the
--     reagents the character makes,
--     each with what it is made from beneath it; then, under the dim title
--     "You already have", the reagents already owned, dimmed, by name, their
--     Buy cell a tick (Views.TICK). Under each reagent a grey note says what
--     it is for (ShoppingNote: "for steps" and the Crafts tab's numbers of
--     the runs that use it, from view.stages, as badges; or the crafted
--     reagent it is made into)
--   "Get yourself (no auction price)" (card "getself", no total), when a
--     reagent left to buy has no auction price and the list does not make it
--     (a recipe chosen with Use): those rows, by name, out of "Buy" and its
--     count, their Cost cell empty, each with its note; the column titles
--     head them when the Buy frame drew no table
--   "Learn" (card "learn"), when a recipe costs something: its total is
--     missing.recipeCosts (gold only). A row per recipe with its price in
--     gold (empty for a currency alone), and under it a note: where it comes
--     from (Text.LearnShort, never on the VANILLA profile; else the
--     currency) and "for step" with the number of the recipe's first run
-- The two totals are the two parts of the receipt's "You spend".
-- With More options (view.advanced) a reagent the character can make has its
-- craft / buy button, and view.hideOwned hides the owned rows and their
-- title; without it the filter does not act, because the checkbox that
-- would undo it is hidden, and only a reagent with a choice the player made
-- keeps its button.
-- Row fields beyond the list widget's: `item` (the shopping row), `recipe`
-- (on recipe rows), `note = true` (on every note line).
-- ctx (optional; without it the rows have nothing to click):
-- onCraftChoice(row, "craft" | "buy" | nil), onShowRecipe(recipe).
function Views.Shopping(view, ctx)
    ctx = ctx or {}
    local path = view.path
    if path and path.nothingLeft then
        return Views.Notice(view)
    end
    local missing = view.missing or {}
    local rows = {}
    local function add(row, card)
        row.card = card
        rows[#rows + 1] = row
    end

    if view.stockMeta and view.stockMeta.bagsOnly then
        rows[#rows + 1] = { kind = "line", wrap = true, color = GREY, text = Views.BAGS_ONLY_LINE }
    end

    local collect = {}
    for _, section in ipairs(COLLECT) do
        for _, mat in ipairs(missing[section.list] or {}) do
            collect[#collect + 1] = CollectRow(section, mat)
        end
    end
    if #collect > 0 then
        add({ kind = "group", icon = Views.ICON_COLLECT, text = "Collect first" }, "collect")
        for _, row in ipairs(collect) do add(row, "collect") end
    end

    local index = Views.CraftIndex(view.stages)
    local items = missing.rows or {}
    local toBuyRows = CountToBuy(items)
    local head = { kind = "group", icon = Views.ICON_BUY, text = "Buy", rightInset = TotalInset() }
    if toBuyRows > 0 then
        head.right = Money(missing.buyTotal)
    else
        head.right, head.rightColor = "nothing to buy", GREEN
    end
    add(head, "buy")

    if #items == 0 then
        add({ kind = "line", height = 26, color = DIM, text = "No reagents needed in this path." }, "buy")
    else
        local toBuy, crafted, owned, own = {}, {}, {}, {}
        for _, row in ipairs(items) do
            if row.crafted then
                crafted[#crafted + 1] = row
            elseif GetsItself(row) then
                own[#own + 1] = row
            elseif ToBuy(row) then
                toBuy[#toBuy + 1] = row
            else
                owned[#owned + 1] = row
            end
        end
        table.sort(toBuy, DearestFirst)
        table.sort(crafted, DearestFirst)
        table.sort(owned, ByName)
        table.sort(own, ByName)
        if view.advanced and view.hideOwned then
            owned = {}
        end

        -- What each reagent is made into (ShoppingNote).
        local parents = {}
        for _, row in ipairs(items) do
            for _, child in ipairs(row.crafted and row.children or {}) do
                local list = parents[child.itemId]
                if not list then
                    list = {}
                    parents[child.itemId] = list
                end
                list[#list + 1] = tostring(row.name)
            end
        end

        local table_ = {}
        local function addItem(row, isOwned, into)
            into = into or table_
            local alpha = isOwned and 0.55 or nil
            local buy = row.toBuy > 0 and tostring(row.toBuy) or "-"
            local cost
            if row.toBuy <= 0 then
                cost = row.crafted and "" or "-"
            elseif GetsItself(row) then
                cost = ""
            elseif row.unpriced then
                cost = "?"
            else
                cost = Money(row.cost)
            end
            if isOwned then buy = Views.TICK end
            local desc = {
                kind = "cols", item = row, icon = row.icon, text = row.name,
                cols = { tostring(row.need), tostring(row.have), buy, cost },
                colColors = {
                    [2] = row.have >= row.need and GREEN or WHITE,
                    [3] = row.toBuy > 0 and WHITE or DIM,
                    [4] = row.unpriced and ORANGE or WHITE,
                },
                mark = row.isVendor and "vendor" or nil,
                bg = BG_SUB, hoverBg = BG_ROW_HOVER, alpha = alpha,
                itemId = row.itemId, link = row.link, tooltip = ShoppingTooltip(row, index.usedBy[row.itemId]),
            }
            -- (A choice the player made acts without More options too, so
            -- its button stays to show it and undo it.)
            if row.craftable and (view.advanced or row.choice) and ctx.onCraftChoice then
                desc.button = ChoiceButton(row, ctx)
            end
            into[#into + 1] = desc
            local note = ShoppingNote(row.itemId, index, parents)
            if note then
                into[#into + 1] = {
                    kind = "line", sub = true, note = true, indent = 16, height = 14,
                    text = note.text, badges = note.badges, after = note.after,
                    bg = BG_SUB, hoverBg = BG_ROW_HOVER, alpha = alpha,
                    itemId = row.itemId, link = row.link, tooltip = desc.tooltip,
                }
            end
            for _, child in ipairs(row.crafted and row.children or {}) do
                into[#into + 1] = {
                    kind = "cols", indent = 14, text = child.name, color = GREY,
                    cols = { tostring(child.need), "", "", "" }, colColors = { [1] = GREY },
                    mark = "in list", itemId = child.itemId,
                    tooltip = { { text = string.format("Needed to craft %s. It is counted in this reagent's own row.", tostring(row.name)),
                        r = 0.7, g = 0.7, b = 0.7 } },
                }
            end
        end
        for _, row in ipairs(toBuy) do addItem(row) end
        for _, row in ipairs(crafted) do addItem(row) end
        if #owned > 0 then
            table_[#table_ + 1] = { kind = "line", color = DIM, text = "You already have" }
            for _, row in ipairs(owned) do addItem(row, true) end
        end

        if toBuyRows == 0 then
            -- (Of reagents: a recipe may still have to be bought.)
            add({ kind = "line", color = GREEN, text = "No reagents left to buy." }, "buy")
        end
        if #table_ > 0 then
            add(Views.ReagentHeader(), "buy")
            for _, desc in ipairs(table_) do add(desc, "buy") end
        end

        -- What has no auction price stands apart: the player gets it
        -- himself, and no total counts it.
        if #own > 0 then
            add({ kind = "group", icon = Views.ICON_BUY, text = "Get yourself (no auction price)" }, "getself")
            -- (The columns' titles, when the Buy frame drew no table.)
            if #table_ == 0 then add(Views.ReagentHeader(), "getself") end
            local ownRows = {}
            for _, row in ipairs(own) do addItem(row, false, ownRows) end
            for _, desc in ipairs(ownRows) do add(desc, "getself") end
        end
    end

    local recipeRows = missing.recipeRows or {}
    if #recipeRows > 0 then
        -- (With nothing known to add up, "0c" would be a price nobody asks.)
        local feeUnknown = false
        for _, entry in ipairs(recipeRows) do feeUnknown = feeUnknown or entry.feeUnknown end
        local total = (feeUnknown and (missing.recipeCosts or 0) == 0) and "not known" or Money(missing.recipeCosts)
        add({ kind = "group", icon = Views.ICON_LEARN, text = "Learn", right = total,
                rightInset = TotalInset() }, "learn")
        -- The step a recipe is for: the first run of it in the list.
        local firstRun = {}
        for _, stage in ipairs(view.stages or {}) do
            local id = stage.kind == "craft" and stage.recipe and stage.recipe.id
            if id ~= nil and firstRun[id] == nil then
                firstRun[id] = index.numberOf[stage]
            end
        end
        for _, entry in ipairs(recipeRows) do
            local learn = { recipe = entry.recipe, sourceInfo = entry.sourceInfo }
            -- The cost column is gold only: a currency amount does not fit
            -- there and is no part of the total above it. It is named with
            -- where the recipe comes from ("vendor, 12 Merchant's Favor"),
            -- or alone where the source may not be named.
            local price = (entry.cost or 0) > 0 and Money(entry.cost) or (entry.feeUnknown and "not known") or ""
            local where = Text.LearnShort(learn, view.profile) or Utils.FormatCurrency(entry.currency)
            local tooltip = { { text = "Learn " .. tostring(entry.name), r = 1, g = 1, b = 1 } }
            for _, line in ipairs(Text.LearnLines(learn, view.profile, path and path.profession)) do
                tooltip[#tooltip + 1] = { text = line.text, r = 0.7, g = 0.7, b = 0.7 }
            end
            local onClick = ctx.onShowRecipe and function() ctx.onShowRecipe(entry.recipe) end or nil
            add({
                kind = "cols", recipe = entry.recipe, text = tostring(entry.name), linkId = PatternId(learn),
                cols = { "", "", "", price },
                bg = BG_SUB, hoverBg = BG_ROW_HOVER, tooltip = tooltip, onClick = onClick,
            }, "learn")
            local number = entry.recipe and firstRun[entry.recipe.id]
            local text, badges = where, nil
            if number then
                text = where and (where .. ", for step") or "for step"
                badges = { tostring(number) }
            end
            if text then
                add({
                    kind = "line", sub = true, note = true, indent = 16, height = 14, text = text, badges = badges,
                    bg = BG_SUB, hoverBg = BG_ROW_HOVER, tooltip = tooltip, onClick = onClick, linkId = PatternId(learn),
                }, "learn")
            end
        end
    end
    return rows
end

-- Arrow tooltip ------------------------------------------------------------------

-- What the arrow's tooltip says: the current step, the next two, the
-- receipt's amounts (what is spent, what comes back from selling, the net)
-- with its notes, and where the prices came from. (The whole path is on the
-- Crafts tab.)
-- Returns { { text, right, r, g, b, rr, rg, rb, wrap }, ... }; a line with
-- `right` is a two-column line.
function Views.ArrowTooltip(view)
    local lines = {}
    local function add(text, r, g, b, wrap)
        lines[#lines + 1] = { text = text, r = r or 1, g = g or 1, b = b or 1, wrap = wrap }
    end
    local function addDouble(text, right, r, g, b, rr, rg, rb)
        lines[#lines + 1] = { text = text, right = right, r = r or 1, g = g or 1, b = b or 1,
                              rr = rr or 1, rg = rg or 0.82, rb = rb or 0 }
    end
    add("LazyProf - Optimal Path", 1, 0.82, 0)
    local path = view and view.path
    if not path then return lines end
    add(" ")

    local stages = view.stages or {}
    local summary = view.summary or {}
    local current = summary.currentIndex and stages[summary.currentIndex]
    local profile, profession = view.profile, path.profession

    -- One stage as "<what>" and its cost (nil when it has none).
    local function describe(stage)
        if stage.kind == "craft" then
            return Text.StageTitle(stage), UnpricedToBuy(stage) and "?" or Money(stage.outOfPocketCost)
        elseif stage.kind == "learn" then
            -- (No fee on the VANILLA profile: it comes from recipe data that
            -- types every recipe as trainer-taught.)
            local fee
            if profile ~= "VANILLA" then
                fee = stage.fee > 0 and Money(stage.fee) or (Utils.FeeUnknown(stage.recipe) and FEE_NOT_KNOWN) or nil
            end
            return "Learn " .. (stage.recipe.name or "the recipe"), fee
        elseif stage.kind == "rank" then
            return Text.RankShort(stage), nil
        end
        return Text.GapText(stage), nil
    end

    if not current then
        for _, row in ipairs(Views.Notice(view) or {}) do
            add(row.text, 0.8, 0.8, 0.8, true)
        end
    else
        local what, cost = describe(current)
        if cost then addDouble("Now: " .. what, cost) else add("Now: " .. what) end
        if current.kind == "craft" then
            add(string.format("   Skill %d to %d", current.fromDisplay, current.toDisplay), 0.5, 0.5, 0.5)
        elseif current.kind == "learn" then
            for _, line in ipairs(Text.LearnLines(current, profile, profession)) do
                add("   " .. line.text, 0.7, 0.7, 0.7, true)
            end
        elseif current.kind == "rank" then
            add("   " .. Text.RankLine(current, view.liveCap, profession, path.hasProfession), 0.7, 0.7, 0.7, true)
        end
        for i = current.index + 1, math.min(current.index + 2, #stages) do
            local nextWhat, nextCost = describe(stages[i])
            local text = "Then: " .. nextWhat
            if nextCost then
                addDouble(text, nextCost, 0.7, 0.7, 0.7, 0.7, 0.6, 0.2)
            else
                add(text, 0.7, 0.7, 0.7)
            end
        end
        local more = #stages - math.min(current.index + 2, #stages)
        if more > 0 then
            add(string.format("... and %d more step%s (see the Crafts tab)", more, more == 1 and "" or "s"), 0.5, 0.5, 0.5)
        end
    end

    -- The receipt's amounts, label left and amount right (with gaps they
    -- cover only the path's steps, and the label says so), then its notes in
    -- grey: what the owned stock saves when no net line says it, what making
    -- reagents saves (the steps above are priced at buy prices, so without
    -- it they would not add up to what is spent), and that the amounts
    -- include spare crafts.
    local blank = false
    for _, line in ipairs(Views.Receipt(view)) do
        local amounts = (line.key == "spend" or line.key == "back" or line.key == "net")
        if amounts or line.key == "stock" or line.key == "making" or line.key == "margin"
                or line.key == "notcounted" or line.key == "feeunknown" then
            if not blank then
                add(" ")
                blank = true
            end
            if amounts then
                local c = line.amountColor or WHITE
                -- (No notes here, so the label says that gaps are left out.)
                local label = line.label .. (line.gaps and (" (" .. GAPS_NOTE .. ")") or "")
                addDouble(label .. ": ", line.amount, 1, 1, 1, c[1], c[2], c[3])
            elseif line.key == "notcounted" or line.key == "feeunknown" then
                -- (What the total leaves out: never a total without it.)
                local c = line.color or ORANGE
                add(line.note, c[1], c[2], c[3], true)
            else
                add(line.note, 0.7, 0.7, 0.7)
            end
        end
    end

    -- Where the reagent prices came from, and what to do when some are
    -- missing or too old.
    if view.priceLines and #view.priceLines > 0 then
        add(" ")
        for _, line in ipairs(view.priceLines) do
            add(line.text, line.r, line.g, line.b, true)
        end
    end
    return lines
end

-- Merchant panel -----------------------------------------------------------------

-- Rows of the panel beside the merchant window: what this merchant sells of
-- the shopping list, with a Buy button each; what it sells but is not bought
-- automatically, with the reason; and the last purchase's report.
-- plan: PurchaseQueue.Plan; state: { busy = bool, report = text or nil };
-- ctx: onBuy(entry).
function Views.Merchant(plan, state, ctx)
    local rows = {}
    state = state or {}
    for _, entry in ipairs(plan and plan.entries or {}) do
        rows[#rows + 1] = {
            kind = "line", entry = entry, text = entry.name, itemId = entry.itemId,
            right = string.format("%d   %s", entry.quantity, Money(entry.cost)),
            bg = BG_SUB, hoverBg = BG_ROW_HOVER,
            tooltip = { { text = string.format("%d to buy at %s each", entry.quantity, Money(entry.unitPrice)), r = 0.7, g = 0.7, b = 0.7 } },
            button = { text = "Buy", width = 44, enabled = not state.busy, onClick = function() ctx.onBuy(entry) end },
        }
    end
    for _, skipped in ipairs(plan and plan.skipped or {}) do
        rows[#rows + 1] = {
            kind = "line", text = skipped.name, right = skipped.reason, color = DIM, rightColor = DIM,
            itemId = skipped.itemId,
            tooltip = { { text = "Not bought automatically: " .. skipped.reason .. ".", r = 0.7, g = 0.7, b = 0.7 } },
        }
    end
    if state.report then
        rows[#rows + 1] = { kind = "line", wrap = true, color = GREY, text = state.report }
    end
    return rows
end

-- Text of the "Buy all" button.
function Views.MerchantBuyAll(plan, state)
    if state and state.busy then return "Buying..." end
    return "Buy all - " .. Money(plan and plan.total or 0)
end
