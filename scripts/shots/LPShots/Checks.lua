-- LPShots/Checks.lua
--
-- What is built and not seen in the game yet, a feature at a time: which views the walk
-- makes of it and what must be true in each. A feature is not finished until it stands here;
-- it is taken out once its views were looked at (scripts/test_probe_checks.lua fails while a
-- point under [Unreleased] in CHANGELOG.md is named by no feature, and when a feature is
-- left here two releases long). The scenes are Walk.lua's.
--
--   { name,
--     changelog = { "first words of a point", ... }   the changelog's points it covers
--     open = "why" | nil           for one without: why it is still here
--     noView = { ["words of a point"] = "why no view can show it" } | nil
--     scenes = { ... }, small = { ... } | nil     views, and those made once more with the
--                                                 window at its smallest size
--     extras = { "sales" } | nil                  reports added after the walk (Walk.EXTRAS)
--     checks = { { says = "what must be true", scenes = { ... },
--                  test = function(ctx) -> true | false, why | nil, why it cannot be told } }
--     look = { "what only the eye can judge in the pictures" } | nil }
--
-- Names of scenes are exact or the start of one ending in "*". ctx is described at
-- CheckContext in Walk.lua. A check reads, it never presses or changes anything; an error in
-- it counts as wrong. That no text is cut short and that every item has its name is checked in
-- every view of a feature.

local ADDON_NAME, NS = ...

-- For the entries: where frames stand.
local EDGE = 2       -- screen pixels two frames may overlap by rounding
local NO_PLACE = "a frame has no place"

-- Are these frames drawn one under the other, none over the next? names[i] says frames[i].
local function OneUnderTheOther(ctx, names, frames)
    local above
    for i, frame in ipairs(frames) do
        if not frame:IsShown() then return false, names[i] .. " are not drawn" end
        local rect = ctx.rect(frame)
        if not rect then return nil, NO_PLACE end
        if above and rect.top < above.bottom - EDGE then
            return false, string.format("%s: begin %d px above the end of %s", names[i], above.bottom - rect.top, names[i - 1])
        end
        above = rect
    end
    return true
end

local function Inside(inner, outer)
    return inner.left >= outer.left - EDGE and inner.right <= outer.right + EDGE
        and inner.top >= outer.top - EDGE and inner.bottom <= outer.bottom + EDGE
end

local function Same(a, b)
    for _, key in ipairs({ "left", "top", "right", "bottom" }) do
        if math.abs(a[key] - b[key]) > EDGE then return false end
    end
    return true
end

-- A font string's words, its colour codes taken off.
local function Words(region)
    return (tostring(region:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local NO_BLOCK = "no listed recipe says what it disenchants into"

-- The Disenchant view's parts.
local function DisenchantChosen(ctx)
    local sell = ctx.window.profitHead.sell
    if sell:GetSelected() ~= "disenchant" then return false, "chosen: " .. tostring(sell:GetSelected()) end
    return sell.buttons.disenchant:IsShown() and true or false, "the button is not shown"
end

local function TopInside(ctx)
    local head, window = ctx.window.profitHead, ctx.rect(ctx.window.frame)
    if not window then return nil, NO_PLACE end
    local controls = { { "Vendor", head.sell.buttons.vendor }, { "Auction", head.sell.buttons.auction },
        { "Disenchant", head.sell.buttons.disenchant }, { "the Min profit boxes", head.minBox },
        { "Unlearned", head.unlearned } }
    if head.hidden:IsShown() then controls[#controls + 1] = { "Show hidden", head.hidden } end
    for _, control in ipairs(controls) do
        local rect = ctx.rect(control[2])
        if not rect then return nil, NO_PLACE end
        if not Inside(rect, window) then return false, control[1] .. " stands out of the window" end
    end
    return true
end

local function ListTitles(ctx)
    local head, found = ctx.window.profitHead, {}
    for i, cell in ipairs(head.titles.cells) do
        if cell:IsShown() and i > 1 then found[#found + 1] = Words(cell.text) end
    end
    local all = table.concat(found, ", ")
    if not head.find.frame:IsShown() then return false, "no search box" end
    return all == "Cost, Disenchant, Profit, If sold", all
end

local function Block(ctx)
    local list = ctx.window.profitPanel.outcomes
    if not list.frame:IsShown() then return nil, NO_BLOCK end
    local materials, sum = 0, 0
    for _, row in ipairs(list.rows) do
        if row.desc.kind == "cols" then
            materials = materials + 1
            sum = sum + (tonumber(tostring(row.desc.cols[1]):match("(%d+)%%")) or 0)
        end
    end
    return materials >= 1 and materials <= 3 and sum == 100,
        string.format("%d materials, chances add up to %d", materials, sum)
end

local function Stacked(ctx)
    local panel = ctx.window.profitPanel
    if not panel.outcomes.frame:IsShown() then return nil, NO_BLOCK end
    local sums
    -- (The boxes of the sum are one row, all as tall as the tallest.)
    for _, box in ipairs(panel.sums.boxes) do sums = sums or (box.frame:IsShown() and box.frame) end
    if not sums then return false, "no sums" end
    return OneUnderTheOther(ctx, { "the sums", "the block's titles", "the block", "the reagents' titles", "the reagents" },
        { sums, panel.outcomeTitles, panel.outcomes.frame, panel.titles, panel.list.frame })
end

local function SaleBox(ctx)
    local data = ctx.window.profitPanel.data
    if not (data and data.outcomes) then return nil, NO_BLOCK end
    for _, box in ipairs(data.cost.boxes) do
        if box.key == "sale" then
            local note = box.notes[#box.notes]
            return box.caption == "Disenchants for" and note ~= nil and note.text == "on average",
                box.caption .. ", " .. tostring(note and note.text)
        end
    end
    return false, "no sale box"
end

local function LeftOutRow(ctx)
    local panel = ctx.window.profitPanel
    if not panel.data then return false, "no recipe chosen" end
    if panel.button:IsShown() and panel.button:IsEnabled() then return false, "it can be added" end
    for _, row in ipairs(ctx.window.list.rows) do
        if row.desc.kind == "entry" and row.desc.recipeId == panel.data.id then
            for i, cell in ipairs(row.desc.cells) do
                if cell.text ~= "-" then return false, "figure " .. i .. ": " .. tostring(cell.text) end
            end
            return true
        end
    end
    return false, "the chosen recipe is not in the list"
end

local function OrderTag(ctx)
    for _, row in ipairs(ctx.window.list.rows) do
        local d = row.desc
        if d.kind == "picked" then
            if d.tag ~= "Disenchant" then return false, "tag: " .. tostring(d.tag) end
            local says = (d.info and d.info:find("disenchants for", 1, true)) or (d.sub and d.sub ~= "")
            return says and true or false, "line: " .. tostring(d.info)
        end
    end
    return false, "no recipe in the order"
end

NS.Walk.FEATURES = {
    {
        name = "Disenchant on the Profit tab",
        changelog = { "A third way to sell on the Profit tab", "What a craft brings by disenchanting is an average",
            "Recipes that cannot be disenchanted", "Recipes to disenchant go into the shopping order" },
        noView = { ["`/lp diag profit disenchant`"] = "it is the report added after the walk" },
        scenes = { "profit-disenchant", "profit-disenchant-out", "order-disenchant" },
        small = { "profit-disenchant", "order-disenchant" },
        extras = { "disenchant", "times" },
        checks = {
            { says = "Disenchant is the chosen Sell to button", scenes = { "profit-disenchant*" }, test = DisenchantChosen },
            { says = "the top controls stand inside the window", scenes = { "profit-disenchant*" }, test = TopInside },
            { says = "over the list: the search box, Cost, Disenchant, Profit, If sold", scenes = { "profit-disenchant" },
                test = ListTitles },
            { says = "the block shows what the recipe disenchants into: 1 to 3 materials, chances add up to 100",
                scenes = { "profit-disenchant" }, test = Block },
            { says = "sums, the block, the reagents: one under the other", scenes = { "profit-disenchant" }, test = Stacked },
            { says = "the sale box says Disenchants for, on average", scenes = { "profit-disenchant" }, test = SaleBox },
            { says = "a left-out recipe found by name shows no figures and cannot be added",
                scenes = { "profit-disenchant-out" }, test = LeftOutRow },
            { says = "the order's recipe to disenchant has the tag Disenchant and says what it disenchants for, or why not",
                scenes = { "order-disenchant" }, test = OrderTag },
        },
        look = {
            "the top row at the default width stands without the words Sell to: is it clear",
            "the block Disenchants into: column widths, the price boxes, the hover About N from M crafts",
            "two small lines under Profit: if sold and at max prices",
            "the smallest window: the controls on two lines, the list at least five rows",
            "the tag Disenchant in the shopping order",
        },
    },
}

-- What the walk runs is what the features ask for, after the window as it was found.
local function Collect(key, into)
    local has = {}
    for _, name in ipairs(into) do has[name] = true end
    for _, feature in ipairs(NS.Walk.FEATURES) do
        for _, name in ipairs(feature[key] or {}) do
            if not has[name] then has[name], into[#into + 1] = true, name end
        end
    end
    return into
end
NS.Walk.RUN = Collect("scenes", { "as-found" })
NS.Walk.SMALL = Collect("small", {})
for _, name in ipairs(Collect("extras", {})) do NS.Walk.EXTRAS[name] = true end
