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
--     plan = "tailoring" | nil     the profession whose plan the leveling views are made on,
--                                  whatever the window shows (Walk.PLAN; the first named counts)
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

NS.Walk.FEATURES = {
    { name = "Plan data for the search over the whole route",
      open = "its plan is written from the real prices, stock and times of this game; nothing to look at",
      extras = { "plans" } },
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
for _, feature in ipairs(NS.Walk.FEATURES) do NS.Walk.PLAN = NS.Walk.PLAN or feature.plan end
for _, name in ipairs(Collect("extras", {})) do NS.Walk.EXTRAS[name] = true end
