-- scripts/lib/shown.lua
-- Reads what the window SHOWS back into numbers, so a suite can check that
-- the amounts a player sees add up (and not only the numbers behind them).
--   local Shown = require("scripts.lib.shown")
--   Shown.copper(text)            "1g 2s 3c" -> 10203
--   Shown.amounts(Views, view)    the cost boxes, the Shopping tab and the Path tab of a view
local M = {}

-- "1g 2s 3c", "45s" or "-5s 70c" as copper; nil when the text is not an
-- amount ("?", "-", "", "done").
function M.copper(text)
    if type(text) ~= "string" then return nil end
    local sign, rest = text:match("^(%-?)(.*)$")
    local leftover = rest:gsub("%d+[gsc]", "")
    if not rest:find("%d+[gsc]") or leftover:gsub("%s", "") ~= "" then return nil end
    local worth = { g = 10000, s = 100, c = 1 }
    local total = 0
    for amount, unit in rest:gmatch("(%d+)([gsc])") do
        total = total + tonumber(amount) * worth[unit]
    end
    return sign == "-" and -total or total
end

-- The amounts a view shows, as copper:
--   spend, noteReagents, noteRecipes   "You spend" and the two parts under it
--   back (negative: the sign before its box takes it off), net (negative for a gain), stock
--   making            what the making footnote says is saved (negative: costs more); 0 without it
--   cells, reagentsTotal               the Shopping table's Cost cells added up, and the total at the
--                                      head of its "Buy" frame ("nothing to buy" is none)
--   recipeRows, recipesTotal           the recipe rows added up, and the total at the head of the
--                                      "Learn" frame (nil without that frame)
--   column, fees      the Crafts tab's step costs added up ("nothing to buy" is none), and the fees of
--                     its "Learn first" strips
--   unknown           how many step costs of the Crafts tab are not amounts ("?")
function M.amounts(Views, view)
    local copper = M.copper
    local out = { cells = 0, recipeRows = 0, column = 0, fees = 0, making = 0, unknown = 0 }
    local cost = Views.CostBoxes(view)
    for _, box in ipairs(cost.boxes) do
        if box.key == "spend" then
            out.spend = copper(box.amount)
            for _, note in ipairs(box.notes) do
                if note.label == "reagents" then out.noteReagents = copper(note.amount) end
                if note.label == "recipes" then out.noteRecipes = copper(note.amount) end
            end
        elseif box.key == "back" then
            out.back = -copper(box.amount)
        elseif box.key == "net" then
            out.net = copper(box.amount) * (box.caption == "Net gain" and -1 or 1)
            -- (What the stock saves: a label and its amount.)
            local note = box.notes[1]
            out.stock = note and note.amount and copper(note.amount)
        end
    end
    for _, foot in ipairs(cost.footnotes) do
        local text = foot.text
        if text:find("^Your own stock saves ") then
            out.stock = copper(text:match("saves (.+)$"))
        elseif text:find("^Making ") then
            local saves, costs = text:match("saves (.+)$"), text:match("costs (.+) more than buying$")
            out.making = saves and copper(saves) or -copper(costs)
        end
    end
    for _, row in ipairs(Views.Shopping(view, {})) do
        if row.item then
            out.cells = out.cells + (copper(row.cols[4]) or 0)
        elseif row.recipe then
            out.recipeRows = out.recipeRows + (copper(row.cols[4]) or 0)
        elseif row.kind == "group" and row.text == "Buy" then
            out.reagentsTotal = row.right == "nothing to buy" and 0 or copper(row.right)
        elseif row.kind == "group" and row.text == "Learn" then
            out.recipesTotal = copper(row.right)
        end
    end
    for _, row in ipairs(Views.Path(view, {})) do
        if row.kind == "step" then
            local cost = row.amount == "nothing to buy" and 0 or copper(row.amount)
            if cost then out.column = out.column + cost else out.unknown = out.unknown + 1 end
        elseif row.box == "learn" then
            out.fees = out.fees + (copper(row.right) or 0)
        end
    end
    return out
end

return M
