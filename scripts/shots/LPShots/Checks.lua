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

-- The History tab ----------------------------------------------------------------------

local TABLES = { ["history-crafts"] = "crafts", ["history-materials"] = "materials" }
local TAB_OVER = 3            -- units the tabs reach over the table's edge (HistoryTab.lua)
local LEAST_TABLE = 4 * 22    -- units: four rows of the table

local function Panel(ctx) return ctx.window.historyPanel end

local history = {
    name = "History tab",
    changelog = { "A History tab:", "Two marks in an item's story" },
    noView = {
        ["More is recorded from now on"] = "it is in the sales report added after the walk",
        ["A figure the record cannot settle"] = "the lines \"why ...\" of the report have the reasons",
        ["`/lp diag sales` has new lines"] = "the sales report is added after the walk",
        ["Going back to an older version"] = "nothing to see",
    },
    scenes = { "history", "history-item", "history-crafts", "history-materials" },
    small = { "history", "history-item", "history-crafts", "history-materials" },
    extras = { "sales" },
    checks = {
        { says = "three blocks, one under the other", scenes = { "history*" }, test = function(ctx)
            local head = ctx.window.historyHead
            return OneUnderTheOther(ctx, { "the sums", "the items", "the item's counts and table" }, { head.sales, head.items, Panel(ctx) })
        end },
        { says = "the blocks stand inside the window", scenes = { "history*" }, test = function(ctx)
            local head, window = ctx.window.historyHead, ctx.rect(ctx.window.frame)
            if not window then return nil, NO_PLACE end
            for name, frame in pairs({ ["the sums"] = head.sales, ["the items"] = head.items,
                ["the item's counts and table"] = Panel(ctx) }) do
                local rect = ctx.rect(frame)
                if not rect then return nil, NO_PLACE end
                if not Inside(rect, window) then return false, name .. " reach out of the window" end
            end
            return true
        end },
        { says = "the search box stands in the items' block", scenes = { "history" }, test = function(ctx)
            local head = ctx.window.historyHead
            local box, items = ctx.rect(head.find.frame), ctx.rect(head.items)
            if not (box and items) then return nil, NO_PLACE end
            return Inside(box, items), "it reaches out of the block"
        end },
        { says = "three sums are drawn", scenes = { "history" }, test = function(ctx)
            local shown = 0
            for _, box in ipairs(ctx.window.historyHead.sums.boxes) do
                if box.frame:IsShown() then shown = shown + 1 end
            end
            return shown == 3, shown .. " are"
        end },
        { says = "the item shown is the row marked in the list", scenes = { "history*" }, test = function(ctx)
            local marked
            for _, row in ipairs(ctx.window.list.rows) do
                if row.desc.kind == "entry" and row.desc.selected then marked = row.desc.itemId end
            end
            local shown = Panel(ctx).data and Panel(ctx).data.itemId
            return marked ~= nil and marked == shown, "marked " .. tostring(marked) .. ", shown " .. tostring(shown)
        end },
        { says = "a click on another row shows that item", scenes = { "history-item" }, test = function(ctx)
            local first, shown = ctx.keep.item, Panel(ctx).data and Panel(ctx).data.itemId
            if not first then return nil, "the first item was not seen" end
            if #ctx.window.historyLedger.ledger.ids < 2 then return nil, "there is only one item" end
            return shown ~= nil and shown ~= first, "still " .. tostring(shown)
        end },
        { says = "the counts stand in one row of cells", scenes = { "history*" }, test = function(ctx)
            local rows, cells = 0, 0
            for _, row in ipairs(Panel(ctx).facts.rows) do
                if row.desc.kind == "cells" then rows, cells = rows + 1, #row.desc.cells end
            end
            return rows == 1 and cells >= 5, rows .. " rows, " .. cells .. " cells"
        end },
        { says = "Earned stands first of the figures", scenes = { "history*" }, test = function(ctx)
            local first = Panel(ctx).data and Panel(ctx).data.facts[1]
            return first ~= nil and first.label == "Earned", "first is " .. tostring(first and first.label)
        end },
        { says = "the tabs stand on the table's top edge", scenes = { "history*" }, test = function(ctx)
            local tabs, box = ctx.rect(Panel(ctx).switch.frame), ctx.rect(Panel(ctx).tableBox)
            if not (tabs and box) then return nil, NO_PLACE end
            -- (Units to pixels: at most two pixels a unit on a large screen.)
            local over = tabs.bottom - box.top
            return over >= 0 and over <= 2 * TAB_OVER + EDGE, over .. " px over it"
        end },
        { says = "the tab asked for is the one shown", scenes = { "history*" }, test = function(ctx)
            local panel, wanted = Panel(ctx), TABLES[ctx.scene] or "listings"
            local got = tostring(panel.data and panel.data.view) .. ", tab " .. tostring(panel.switch:GetSelected())
            return got == wanted .. ", tab " .. wanted, got
        end },
        { says = "the table has room for four rows, or for all it has", scenes = { "history*" }, test = function(ctx)
            local list = Panel(ctx).list
            local room, needed = list.frame:GetHeight(), 0
            for _, row in ipairs(list.rows) do needed = needed + row:GetHeight() end
            return room >= math.min(LEAST_TABLE, needed) - 1, string.format("room %d, needed %d", room, needed)
        end },
        -- (`history` comes first, with the same item as the two others.)
        { says = "another table moves nothing above it", scenes = { "history", "history-crafts", "history-materials" },
          test = function(ctx)
            local now = { ctx.rect(ctx.window.historyHead.items), ctx.rect(Panel(ctx)), ctx.rect(Panel(ctx).tableBox) }
            if #now < 3 then return nil, NO_PLACE end
            if ctx.scene == "history" then
                ctx.keep.places, ctx.keep.item = now, Panel(ctx).data and Panel(ctx).data.itemId
                return true
            end
            if not ctx.keep.places then return nil, "the first table was not seen" end
            for i, name in ipairs({ "the items", "the item's block", "the table" }) do
                if not Same(now[i], ctx.keep.places[i]) then return false, name .. " moved" end
            end
            return true
        end },
        { says = "the texts begin clear of the frames, under each other", scenes = { "history*" }, test = function(ctx)
            local head, panel = ctx.window.historyHead, Panel(ctx)
            local function Left(text, frame)
                local at, edge = text:GetLeft(), frame:GetLeft()
                return at and edge and at - edge
            end
            local band, title = Left(head.title, head.sales), Left(head.titles.cells[1].text, head.items)
            local when = Left(panel.titles.cells[1].text, panel.tableBox)
            if not (band and title and when) then return nil, NO_PLACE end
            local foot = head.sums.footnotes[1]
            local note = foot and foot:IsShown() and Left(foot, head.sales) or band
            return math.abs(title - band) < 1 and math.abs(note - band) < 1 and when >= band - 1 and band >= 5,
                string.format("units inside: band %.1f, footnote %.1f, Item %.1f, table's title %.1f", band, note, title, when)
        end },
    },
    look = {
        "the three blocks read as three: window stone between them, a gold edge round the item",
        "the heading bands sit inside the frames' edges; the first block is clear of the title bar",
        "the gold bar marks the chosen row; the chosen tab joins the table, the tabs' art is not torn",
        "Earned is the largest figure and its coins sit on its line; no note runs into the next cell",
    },
}

-- (Without an auction house, or while a long history is still read, there is nothing to judge.)
for _, check in ipairs(history.checks) do
    local test, own = check.test, check.scenes[1]:sub(1, 7) == "history"
    check.test = own and function(ctx)
        if not ctx.window.historyFigures then return nil, "the tab shows no figures" end
        return test(ctx)
    end or test
end

-- The other tabs in the smallest window ---------------------------------------------------

local NAME_MOST = 30          -- units: two lines of a name

local smallest = {
    name = "Other tabs in the smallest window",
    changelog = { "In the smallest window every name" },
    scenes = {},
    small = { "profit", "order" },
    checks = {
        -- (The first view after History's: the small ones follow all others.)
        { says = "leaving History gives the list its dark box back", scenes = { "profit" }, test = function(ctx)
            if ctx.window.historyHead and ctx.window.historyHead:IsShown() then return false, "History is still drawn" end
            return ctx.window.listBox:IsShown() and true or false, "it is hidden"
        end },
        { says = "a name takes a line or two, no more", scenes = { "profit", "order" }, test = function(ctx)
            for _, row in ipairs(ctx.window.list.rows) do
                local kind = row.desc.kind
                if (kind == "entry" or kind == "cols" or kind == "picked") and row.text:GetStringHeight() > NAME_MOST then
                    return false, string.format("%s: %d high", tostring(row.desc.text), row.text:GetStringHeight())
                end
            end
            return true
        end },
        { says = "the chosen recipe stands under the list, inside the window", scenes = { "profit" }, test = function(ctx)
            local window = ctx.window
            if not (window.profitPanel and window.profitPanel:IsShown()) then return nil, "no recipe is listed" end
            local outer, list, panel = ctx.rect(window.frame), ctx.rect(window.list.frame), ctx.rect(window.profitPanel)
            if not (outer and list and panel) then return nil, NO_PLACE end
            if not Inside(panel, outer) then return false, "it reaches out of the window" end
            return panel.top >= list.bottom - EDGE, "it begins " .. (list.bottom - panel.top) .. " px above the list's end"
        end },
    },
    look = { "Profit and the shopping order: nothing overlaps, a name without room stands over its numbers" },
}

NS.Walk.FEATURES = { history, smallest }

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
