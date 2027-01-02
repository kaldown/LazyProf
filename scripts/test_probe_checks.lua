-- scripts/test_probe_checks.lua
--
-- A finished feature brings its checks: every point under [Unreleased] in CHANGELOG.md
-- must be named by a feature in scripts/shots/LPShots/Checks.lua, with the views and checks
-- that show it in the game, or with the reason why no view can. And what was released and
-- looked at must leave that file: a feature none of whose points stands under [Unreleased]
-- or in the newest release fails here.
--
-- Run from the repo root:  lua5.1 scripts/test_probe_checks.lua
package.path = "./?.lua;" .. package.path
local T = require("scripts.lib.check").new()

-- The points of a changelog's first two parts: { { [Unreleased]'s ... }, { newest release's ... } }.
local function points(text)
    local parts, part = {}, nil
    for line in (text .. "\n"):gmatch("(.-)\n") do
        if line:find("^## %[") then
            if #parts == 2 then break end
            part = {}
            parts[#parts + 1] = part
        elseif part and line:find("^%- ") then
            part[#part + 1] = line:sub(3)
        end
    end
    return parts[1] or {}, parts[2] or {}
end

local function begins(point, words) return point:sub(1, #words) == words end

-- What is missing and what is left over, as lines.
local function problems(text, features)
    local unreleased, released = points(text)
    local out = {}
    for _, point in ipairs(unreleased) do
        local named = false
        for _, feature in ipairs(features) do
            for _, words in ipairs(feature.changelog or {}) do named = named or begins(point, words) end
            for words, why in pairs(feature.noView or {}) do named = named or (begins(point, words) and why ~= "") end
        end
        if not named then out[#out + 1] = "no check for: " .. point:sub(1, 80) end
    end
    for _, feature in ipairs(features) do
        for _, words in ipairs(feature.changelog or {}) do
            local found = false
            for _, list in ipairs({ unreleased, released }) do
                for _, point in ipairs(list) do found = found or begins(point, words) end
            end
            if not found then out[#out + 1] = "take out of Checks.lua, or correct its words: " .. feature.name .. ": " .. words end
        end
        if not feature.changelog and not feature.open then out[#out + 1] = "says neither its points nor why it is here: " .. feature.name end
    end
    return table.concat(out, "\n")
end

T.section("the rule itself", function()
    local log = "# Changelog\n\n## [Unreleased]\n\n### Added\n\n- A door.\n- A window: with glass.\n\n## [2.0.0] - x\n\n- A roof.\n\n## [1.0.0] - x\n\n- A cellar.\n"
    local function feature(changelog, noView) return { name = "House", changelog = changelog, noView = noView } end
    T.eq("all named", problems(log, { feature({ "A door", "A window:" }) }), "")
    T.eq("one with a reason", problems(log, { feature({ "A door" }, { ["A window"] = "too dark" }) }), "")
    T.eq("one forgotten", problems(log, { feature({ "A door" }) }), "no check for: A window: with glass.")
    T.eq("a reason must be given", problems(log, { feature({ "A door" }, { ["A window"] = "" }) }), "no check for: A window: with glass.")
    T.eq("the newest release may still stand", problems(log, { feature({ "A door", "A window", "A roof" }) }), "")
    T.eq("an older one may not", problems(log, { feature({ "A door", "A window", "A cellar" }) }),
        "take out of Checks.lua, or correct its words: House: A cellar")
    T.eq("nothing unreleased, nothing asked", problems("## [Unreleased]\n\n## [2.0.0]\n\n- A roof.\n", {}), "")
end)

-- (The walk makes a frame to listen with when it is loaded; nothing of it runs here.)
_G.CreateFrame = function() return setmetatable({}, { __index = function() return function() end end }) end
local NS = {}
assert(loadfile("scripts/shots/LPShots/Walk.lua"))("LPShots", NS)
assert(loadfile("scripts/shots/LPShots/Checks.lua"))("LPShots", NS)

T.section("this changelog and this list", function()
    local file = assert(io.open("CHANGELOG.md"))
    local text = file:read("*a")
    file:close()
    T.eq("every point has its checks, none is left over", problems(text, NS.Walk.FEATURES), "")
end)

T.section("every feature can be walked", function()
    local scenes = {}
    for _, name in ipairs(NS.Walk:SceneNames()) do scenes[name] = true end
    local function known(name)
        local start = name:match("^(.*)%*$")
        if not start then return scenes[name] == true end
        for scene in pairs(scenes) do if scene:sub(1, #start) == start then return true end end
        return false
    end
    local names = {}
    for _, feature in ipairs(NS.Walk.FEATURES) do
        T.check(feature.name .. ": its name once", not names[feature.name])
        names[feature.name] = true
        local asked = {}
        for _, key in ipairs({ "scenes", "small" }) do
            for _, name in ipairs(feature[key] or {}) do
                T.check(feature.name .. ": there is a scene " .. name, known(name))
                asked[name] = true
            end
        end
        -- (One that says why it is here can ask for data alone.)
        T.check(feature.name .. ": has views", next(asked) ~= nil or (feature.open ~= nil and next(feature.extras or {}) ~= nil))
        for _, check in ipairs(feature.checks or {}) do
            T.check(feature.name .. ": a check is said and can be run", type(check.says) == "string" and type(check.test) == "function")
            for _, name in ipairs(check.scenes) do
                local start, found = name:match("^(.*)%*$"), false
                for view in pairs(asked) do found = found or view == name or (start ~= nil and view:sub(1, #start) == start) end
                T.check(feature.name .. ": \"" .. check.says .. "\" is asked in a view it has: " .. name, found)
            end
        end
    end
end)

T.finish()
