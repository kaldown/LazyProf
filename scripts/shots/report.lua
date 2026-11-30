-- scripts/shots/report.lua
--
-- Turns the probe's saved file (LPShots.lua, as copied by `make get`) into
-- report.txt (what every view showed) and shots.tsv (one line per
-- screenshot: index, scene, result, clock, crop x y w h, screen w h).
--
--   lua5.1 scripts/shots/report.lua <folder with LPShots.lua>

local dir = arg and arg[1]
if not dir then
    io.stderr:write("usage: lua5.1 scripts/shots/report.lua <folder>\n")
    os.exit(2)
end

-- The saved file is data: run it with nothing in reach.
local chunk, err = loadfile(dir .. "/LPShots.lua")
if not chunk then
    io.stderr:write("report: " .. tostring(err) .. "\n")
    os.exit(1)
end
local env = {}
setfenv(chunk, env)
local ok, runErr = pcall(chunk)
if not ok then
    io.stderr:write("report: " .. tostring(runErr) .. "\n")
    os.exit(1)
end
local run = type(env.LPShotsDB) == "table" and env.LPShotsDB.run
if type(run) ~= "table" then
    io.stderr:write("report: no run in LPShots.lua (press 1, then 2, in game)\n")
    os.exit(1)
end

local function write(path, text)
    local f = assert(io.open(path, "w"))
    f:write(text)
    f:close()
end

local lines = {}
for _, line in ipairs(run.lines or {}) do lines[#lines + 1] = tostring(line) end
write(dir .. "/report.txt", table.concat(lines, "\n") .. "\n")

local rows = { "index\tscene\tresult\tclock\tx\ty\tw\th\tscreen_w\tscreen_h" }
for _, shot in ipairs(run.shots or {}) do
    local x, y, w, h = tostring(shot.crop or ""):match("^(%-?%d+) (%-?%d+) (%d+) (%d+)$")
    local sw, sh = tostring(shot.screen or ""):match("^(%d+) (%d+)$")
    rows[#rows + 1] = table.concat({
        tostring(shot.index), tostring(shot.name), tostring(shot.result), tostring(shot.clock or ""),
        x or "", y or "", w or "", h or "", sw or "", sh or "",
    }, "\t")
end
write(dir .. "/shots.tsv", table.concat(rows, "\n") .. "\n")

print(string.format("report: %d lines, %d screenshots listed", #lines, #(run.shots or {})))
