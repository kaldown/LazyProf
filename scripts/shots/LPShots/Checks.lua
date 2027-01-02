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

-- A plan that misleads less ------------------------------------------------------------

local LEVELING = { "crafts", "crafts-open-1", "crafts-more", "shopping" }

local function Stages(ctx) return ctx.window.view and ctx.window.view.stages or {} end

-- All that is written in the list, a text a row.
local function RowTexts(ctx)
    local out = {}
    for _, row in ipairs(ctx.window.list.rows) do
        local desc, text = row.desc, {}
        for _, key in ipairs({ "text", "sub", "right", "right2", "fee", "after" }) do
            if type(desc[key]) == "string" then text[#text + 1] = desc[key] end
        end
        for _, col in ipairs(desc.cols or {}) do
            text[#text + 1] = type(col) == "table" and tostring(col.text) or tostring(col)
        end
        out[#out + 1] = table.concat(text, " ")
    end
    return out
end

local plan = {
    name = "A plan that misleads less",
    changelog = { "An auction price of 3 days or older", "A trainer's fee LazyProf does not know",
        "The number of crafts is counted", "Green recipes are offered whenever" },
    noView = {
        ["Your reputation discount at a vendor"] = "it takes two characters at one vendor",
        ["A sale, a purchase or a returned auction"] = "the mailbox log tells it (Mail.lua; mail.txt)",
        ["A profession you have not learned yet"] = "the walk plans no other profession than the one open",
        ["A pattern in your own auctions"] = "it takes such a pattern",
        ["A recipe you just learned"] = "it takes learning one",
        ["After \"Use\" on the recipe"] = "the walk presses nothing that changes the plan",
        ["With a merchant open, \"Buy all\""] = "it takes a merchant",
        ["Recipe details no longer say"] = "it takes a search, a recipe learned and the window closed",
        ["A target set with the slider"] = "the walk presses nothing that changes the plan",
        ["At a merchant that answers slowly"] = "it takes a slow server",
        ["\"Reset All Settings\" and"] = "the walk resets nothing",
        ["`/lp browse` shows"] = "the walk types nothing",
        ["The arrow's tooltip shows"] = "the walk does not hover the arrow",
        ["`/lp diag sales` shows what happened"] = "it is in the sales report added after the walk",
    },
    scenes = LEVELING,
    -- (Nobody here has learned it: every recipe has to be, and most trainer's fees are not known.)
    plan = "tailoring",
    extras = { "sales" },
    checks = {
        { says = "no step asks for more crafts than its skill points take", scenes = { "crafts" }, test = function(ctx)
            local Utils, bonus, seen = ctx.addon.Utils, ctx.window.view.path.racialBonus or 0, 0
            for _, stage in ipairs(Stages(ctx)) do
                if stage.kind == "craft" then
                    seen = seen + 1
                    local most = 1
                    for point = math.floor(stage.from), math.ceil(stage.to) - 1 do
                        local chance = Utils.GetSkillUpChance(point - bonus, stage.recipe.skillRange)
                        if chance > 0 then most = most + 1 / chance end
                    end
                    if stage.baseQuantity > most + 1 then
                        return false, string.format("%s: %d crafts, %.1f are enough", tostring(stage.recipe.name), stage.baseQuantity, most)
                    end
                end
            end
            if seen == 0 then return nil, "the plan has no craft" end
            return true
        end },
        { says = "a trainer's fee that is not known is said to be", scenes = { "crafts", "shopping" }, test = function(ctx)
            local unknown
            for _, stage in ipairs(Stages(ctx)) do
                if stage.kind == "learn" and ctx.addon.Utils.FeeUnknown(stage.recipe) then unknown = stage.recipe.name end
            end
            if not unknown then return nil, "every fee of this plan is known" end
            for _, text in ipairs(RowTexts(ctx)) do
                if text:find("not known", 1, true) then return true end   -- (Shopping has it under "Learn")
            end
            return false, tostring(unknown) .. " has no such words"
        end },
    },
    look = {
        "crafts: a step resting on an old price names it in orange; the note under \"You spend\" names fees not known",
        "crafts, shopping: nothing that costs something stands there as free",
    },
}

NS.Walk.FEATURES = { plan }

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
