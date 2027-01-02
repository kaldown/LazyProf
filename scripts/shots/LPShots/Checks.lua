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

-- For the entries: the routes the shown plan was chosen from (path.route, see
-- Pathfinder:PlanRoutes). -> route | nil, why
local function RouteOf(ctx)
    local route = ctx.window.path and ctx.window.path.route
    if not route then return nil, "no plan in the window" end
    return route
end

-- (A route carried on goes by the name of the better search, which can be "searchstock".)
local function Searched(ctx)
    local route, why = RouteOf(ctx)
    if not route then return nil, why end
    local keys = {}
    for i, candidate in ipairs(route.candidates) do
        if candidate.key == "search" or candidate.key == "searchstock" then return true end
        keys[i] = candidate.key
    end
    return false, "only " .. table.concat(keys, ", ")
end

-- The plan in hand may cost the keep margin more than another route.
local function NotDearer(ctx)
    local route, why = RouteOf(ctx)
    if not route then return nil, why end
    local kept
    for _, candidate in ipairs(route.candidates) do
        if candidate.key == route.kept then kept = candidate end
    end
    if not kept then return false, "the kept route is not among them: " .. tostring(route.kept) end
    local allowed = kept.net - 0.5   -- (half a copper of rounding)
    if kept.key == "previous" then allowed = allowed - (route.keepMargin or 0) end
    for _, candidate in ipairs(route.candidates) do
        if candidate ~= kept and candidate.eligible and candidate.net < allowed then
            return false, string.format("%s costs %.0f copper, %s %.0f", kept.key, kept.net, candidate.key, candidate.net)
        end
    end
    return true
end

NS.Walk.FEATURES = {
    { name = "The plan looks at the whole way",
      changelog = { "The leveling plan looks at the whole way to your target" },
      open = "its views were seen on 2027-01-02; the times of a skill-up were not, since planning got faster",
      plan = "tailoring", scenes = { "crafts", "crafts-open-1", "shopping" }, small = { "crafts" },
      extras = { "plans" },
      checks = {
          { says = "the whole way was searched", scenes = { "crafts" }, test = Searched },
          { says = "the plan is not dearer than any other route that covers as much", scenes = { "crafts" }, test = NotDearer },
      },
      look = { "Do the steps read as a sensible plan, no recipe for a single craft between two runs of another?" } },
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
