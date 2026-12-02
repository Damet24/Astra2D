-- Run from the repository root: luajit examples/tilemap_benchmark.lua --benchmark [frames-per-sample]
-- This uses the demo map and mocked graphics, not actual LÖVE rendering.
if arg[1] ~= "--benchmark" then
	print("tilemap benchmark skipped (use --benchmark)")
	return
end

local frames = tonumber(arg[2]) or 4000
assert(frames > 0 and frames == math.floor(frames), "frames must be a positive integer")
local map = require("game.maps.village")
local TilemapRender = require("engine.tilemap.tilemaprender")
local draws = 0
love = { graphics = {
	getShader = function() return nil end,
	getScissor = function() return 0, 0, 320, 240 end,
	inverseTransformPoint = function(x, y) return x + 1200, y end,
	push = function() end,
	pop = function() end,
	setColor = function() end,
	draw = function() draws = draws + 1 end,
} }

local quads = {}
for i = 1, 242 do
	quads[i] = { getViewport = function() return 0, 0, 16, 16 end }
end
local renderer = TilemapRender.new(map, { ["Terrain (16x16)"] = { image = {}, quads = quads } })
local fast = { maxQuadWidth = 16, maxQuadHeight = 16 }
local cases = { { "full", false }, { "dynamic", true }, { "fast", fast } }

local function measureCounts(cull)
	local cells = 0
	renderer.profiler = {
		start = function() return 0 end,
		add = function(_, name, value) if name == "tilemap.cells" then cells = cells + value end end,
		finish = function() end,
	}
	draws = 0
	renderer:render(cull)
	local count = draws
	renderer.profiler = nil
	return cells, count
end

print("village 206x15, mock graphics/scissor 320x240 at world x=1200, 242 16x16 quads")
print("CPU time via os.clock; 1000 warmup frames and 3 samples of " .. frames .. " frames per mode")
for _, case in ipairs(cases) do
	local name, cull = case[1], case[2]
	local cells, count = measureCounts(cull)
	for _ = 1, 1000 do renderer:render(cull) end
	local samples = {}
	for sample = 1, 3 do
		local started = os.clock()
		for _ = 1, frames do renderer:render(cull) end
		samples[sample] = (os.clock() - started) * 1000 / frames
	end
	table.sort(samples)
	print(string.format("%s: median %.4f ms/frame; %d cells, %d Lua draw calls/frame", name, samples[2], cells, count))
end
