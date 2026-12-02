local Camera = require("engine.camera.camera")
local Pipeline = require("engine.graphics.RenderPipeline")
local TilemapRender = require("engine.tilemap.tilemaprender")

-- A small affine graphics stub lets the real camera adapter apply its transform.
local matrix = { 1, 0, 0, 1, 0, 0 }
local stack, scissor, shader, canvas, color = {}, nil, nil, nil, { 1, 1, 1, 1 }
local drawn, accesses = {}, 0
local function copy(t)
	if not t then return nil end
	local result = {}
	for k, v in pairs(t) do result[k] = v end
	return result
end
local function multiply(a, b, c, d, x, y)
	local m = matrix
	matrix = {
		m[1] * a + m[3] * b, m[2] * a + m[4] * b,
		m[1] * c + m[3] * d, m[2] * c + m[4] * d,
		m[1] * x + m[3] * y + m[5], m[2] * x + m[4] * y + m[6],
	}
end
local graphics = {}
love = { graphics = graphics }
function graphics.getWidth() return 320 end
function graphics.getHeight() return 240 end
function graphics.getDimensions() return 320, 240 end
function graphics.getCanvas() return canvas end
function graphics.getShader() return shader end
function graphics.getStackDepth() return #stack end
function graphics.push()
	stack[#stack + 1] = { copy(matrix), copy(scissor), copy(color) }
end
function graphics.pop()
	local state = table.remove(stack)
	matrix, scissor, color = state[1], state[2], state[3]
end
function graphics.translate(x, y) multiply(1, 0, 0, 1, x, y) end
function graphics.scale(x, y) multiply(x, 0, 0, y or x, 0, 0) end
function graphics.rotate(r) multiply(math.cos(r), math.sin(r), -math.sin(r), math.cos(r), 0, 0) end
function graphics.transformPoint(x, y)
	return matrix[1] * x + matrix[3] * y + matrix[5], matrix[2] * x + matrix[4] * y + matrix[6]
end
function graphics.inverseTransformPoint(x, y)
	local det = matrix[1] * matrix[4] - matrix[2] * matrix[3]
	x, y = x - matrix[5], y - matrix[6]
	return (matrix[4] * x - matrix[3] * y) / det, (-matrix[2] * x + matrix[1] * y) / det
end
function graphics.getScissor() if scissor then return unpack(scissor) end end
function graphics.setScissor(x, y, w, h)
	scissor = x and { x, y, w, h } or nil
end
function graphics.intersectScissor(x, y, w, h)
	if scissor then
		local right, bottom = math.min(x + w, scissor[1] + scissor[3]), math.min(y + h, scissor[2] + scissor[4])
		x, y = math.max(x, scissor[1]), math.max(y, scissor[2])
		w, h = math.max(0, right - x), math.max(0, bottom - y)
	end
	scissor = { x, y, w, h }
end
function graphics.setColor(...) color = { ... } end
function graphics.draw(image, quad, x, y)
	drawn[#drawn + 1] = { image = image, quad = quad, x = x, y = y, opacity = color[4] }
end

local function quad(id, width, height)
	return { id = id, width = width, height = height, getViewport = function(self)
		return 0, 0, self.width, self.height
	end }
end
local small, wide, tall = quad("small", 12, 9), quad("wide", 37, 13), quad("tall", 8, 30)
local tilesets = {
	a = { image = "a", quads = { small, wide } },
	b = { image = "b", quads = { tall } },
}
local function layer(width, height, x, y, offsetx, offsety, opacity)
	local cells = {}
	for i = 1, width * height do
		cells[i] = i % 11 == 0 and 0 or i % 3 + 1
	end
	return {
		type = "tilelayer", width = width, height = height, x = x, y = y,
		offsetx = offsetx, offsety = offsety, opacity = opacity,
		data = setmetatable({}, { __index = function(_, i) accesses = accesses + 1; return cells[i] end }),
	}
end
local map = {
	width = 45, height = 37, tilewidth = 12, tileheight = 9,
	tilesets = { { name = "a", firstgid = 1 }, { name = "b", firstgid = 3 } },
	layers = { layer(45, 37, -2, 1, 3.5, -4.25, 0.6), layer(29, 22, 4, -3, -2, 5, 0.3) },
}
local renderer = TilemapRender.new(map, tilesets)
local fastBounds = { maxQuadWidth = 37, maxQuadHeight = 30 }
local camera = Camera.new({ x = 170, y = 110, viewport = { x = 20, y = 10, width = 90, height = 70 } })

local function capture(draw)
	drawn, accesses = {}, 0
	draw()
	return drawn, accesses
end
local function key(item)
	return table.concat({ item.image, item.quad.id, item.x, item.y, item.opacity }, ":")
end

-- Clip each transformed quad polygon, independently of the renderer's AABB.
local function visible(item, clip)
	local q, x, y = item.quad, item.x, item.y
	local polygon = {}
	for _, p in ipairs({ { x, y }, { x + q.width, y }, { x + q.width, y + q.height }, { x, y + q.height } }) do
		local px, py = graphics.transformPoint(p[1], p[2])
		polygon[#polygon + 1] = { px, py }
	end
	local function cut(axis, boundary, greater)
		local result = {}
		local previous = polygon[#polygon]
		if not previous then return end
		local function inside(p) return greater and p[axis] >= boundary or not greater and p[axis] <= boundary end
		for _, current in ipairs(polygon) do
			local a, b = inside(previous), inside(current)
			if a ~= b then
				local t = (boundary - previous[axis]) / (current[axis] - previous[axis])
				result[#result + 1] = { previous[1] + t * (current[1] - previous[1]), previous[2] + t * (current[2] - previous[2]) }
			end
			if b then result[#result + 1] = current end
			previous = current
		end
		polygon = result
	end
	cut(1, clip[1], true); cut(1, clip[1] + clip[3], false)
	cut(2, clip[2], true); cut(2, clip[2] + clip[4], false)
	return #polygon > 0
end
local function compare(full, culled, clip)
	local nextItem = 1
	for _, item in ipairs(full) do
		if culled[nextItem] and key(item) == key(culled[nextItem]) then
			nextItem = nextItem + 1
		else
			assert(not visible(item, clip), "culled visible tile " .. key(item))
		end
	end
	assert(nextItem == #culled + 1, "culling changed draw order or added a tile")
end

-- Various viewports, zooms, rotations, layer offsets and outer transforms.
math.randomseed(1473)
for i = 1, 90 do
	matrix, scissor = { 1, 0, 0, 1, 0, 0 }, nil
	graphics.translate(8, 11)
	graphics.scale(1.3, 0.85)
	if i % 3 == 0 then graphics.setScissor(30, 25, 150, 100) end
	local clipped = i % 2 == 0
	camera:setViewport({ x = 20, y = 10, width = 90, height = 70, clip = clipped })
	camera:setPosition(math.random(-100, 650), math.random(-80, 450))
	camera:setZoom(({ 0.4, 1, 2.5 })[i % 3 + 1])
	camera:setRotation((i % 9 - 4) * math.pi / 12)
	camera:draw(function()
		local clip = scissor or { 0, 0, 320, 240 }
		local full, fullAccesses = capture(function() renderer:render() end)
		local culled, culledAccesses = capture(function() renderer:render(true) end)
		local fast, fastAccesses = capture(function() renderer:render(fastBounds) end)
		compare(full, culled, clip)
		compare(full, fast, clip)
		assert(culledAccesses <= fullAccesses and fastAccesses == culledAccesses and #fast == #culled)
		for index, item in ipairs(culled) do assert(key(item) == key(fast[index])) end
	end)
end
assert(#stack == 0)

-- An unclipped, offset camera viewport is not a clip rectangle.
matrix, scissor = { 1, 0, 0, 1, 0, 0 }, nil
camera:setViewport({ x = 10, y = 10, width = 30, height = 30 })
camera:setPosition(170, 110); camera:setZoom(1); camera:setRotation(0)
camera:draw(function()
	local full, fullAccesses = capture(function() renderer:render() end)
	local culled, culledAccesses = capture(function() renderer:render(true) end)
	compare(full, culled, { 0, 0, 320, 240 })
	assert(culledAccesses < fullAccesses, "expected traversal reduction")
	local outsideViewport = false
	for _, item in ipairs(culled) do
		local x, y = graphics.transformPoint(item.x, item.y)
		if x > 50 and x < 280 and y > 50 and y < 200 then outsideViewport = true end
	end
	assert(outsideViewport, "unclipped viewport incorrectly treated as a scissor")
end)
camera:draw(function()
	graphics.setScissor(30, 25, 64, 48)
	local full, fullAccesses = capture(function() renderer:render() end)
	local culled, culledAccesses = capture(function() renderer:render(true) end)
	compare(full, culled, scissor)
	assert(culledAccesses < fullAccesses / 5, "expected substantial traversal reduction")
end)

-- Scissor, camera, quads and graphics state are read at draw time, not submission.
local pipeline = Pipeline.new()
renderer:submit(pipeline, true)
camera:setPosition(360, 200)
wide.width = 75
camera:draw(function()
	graphics.setScissor(50, 30, 90, 75)
	local full, fullAccesses = capture(function() renderer:render() end)
	local culled, culledAccesses = capture(function() pipeline:draw() end)
	compare(full, culled, scissor)
	assert(culledAccesses < fullAccesses / 5)
end)
wide.width = 37

-- No scissor uses the active canvas, not the window dimensions.
canvas = { getDimensions = function() return 65, 50 end }
camera:draw(function()
	local full = capture(function() renderer:render() end)
	local culled = capture(function() renderer:render(true) end)
	compare(full, culled, { 0, 0, 65, 50 })
	assert(#culled < #full)
end)
canvas = nil

-- A quad whose cell is far outside the clip can still cover it.
matrix, scissor = { 1, 0, 0, 1, 0, 0 }, { 50, 50, 10, 10 }
local oversized = quad("oversized", 60, 60)
local edgeRenderer = TilemapRender.new({
	width = 13, height = 1, tilewidth = 10, tileheight = 10,
	tilesets = { { name = "a", firstgid = 1 } },
	layers = { { type = "tilelayer", data = { 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1 } } },
}, { a = { image = "edge", quads = { oversized } } })
local edgeFull = capture(function() edgeRenderer:render() end)
local edgeCulled = capture(function() edgeRenderer:render(true) end)
assert(#edgeFull == 2 and #edgeCulled == 1 and edgeCulled[1].x == 0)
compare(edgeFull, edgeCulled, scissor)
local directEdge = capture(function() edgeRenderer:renderLayer(edgeRenderer.map.layers[1], true) end)
assert(#directEdge == 1 and key(directEdge[1]) == key(edgeCulled[1]))
scissor = { 1000, 1000, 10, 10 }
local empty = capture(function() edgeRenderer:render(true) end)
assert(#empty == 0)
scissor = { 50, 50, 10, 10 }

-- The dynamic path observes quad mutations; fast bounds are caller-managed and
-- read by reference at draw time, including after a pipeline submission.
local inspections = 0
local originalViewport = oversized.getViewport
oversized.getViewport = function(self)
	inspections = inspections + 1
	return originalViewport(self)
end
oversized.width, oversized.height = 5, 5
---@type table<string, any>
local bounds = { maxQuadWidth = 5, maxQuadHeight = 5 }
local mutablePipeline = Pipeline.new()
edgeRenderer:submit(mutablePipeline, bounds)
local smallDynamic = capture(function() edgeRenderer:render(true) end)
assert(#smallDynamic == 0 and inspections > 0)
oversized.width, oversized.height = 60, 60
local largeDynamic = capture(function() edgeRenderer:render(true) end)
assert(#largeDynamic == 1 and largeDynamic[1].x == 0)
-- Explicitly update both maxima before drawing with the fast path.
bounds.maxQuadWidth, bounds.maxQuadHeight = 60, 60
inspections = 0
local largeFast = capture(function() mutablePipeline:draw() end)
assert(inspections == 0 and #largeFast == 1 and key(largeFast[1]) == key(largeDynamic[1]))
compare(edgeFull, largeFast, scissor)

-- Invalidating either bound selects the dynamic path, including after submit.
local invalidValues = { false, 0, -1, math.huge, -math.huge, 0 / 0, "60" }
for _, invalid in ipairs(invalidValues) do
	for _, field in ipairs({ "maxQuadWidth", "maxQuadHeight" }) do
		bounds.maxQuadWidth, bounds.maxQuadHeight = 60, 60
		bounds[field] = invalid
		inspections = 0
		local result = capture(function() mutablePipeline:draw() end)
		assert(inspections > 0 and #result == #largeDynamic and key(result[1]) == key(largeDynamic[1]))
	end
end
for _, field in ipairs({ "maxQuadWidth", "maxQuadHeight" }) do
	bounds.maxQuadWidth, bounds.maxQuadHeight = 60, 60
	bounds[field] = nil
	inspections = 0
	local missing = capture(function() mutablePipeline:draw() end)
	assert(inspections > 0 and #missing == #largeDynamic and key(missing[1]) == key(largeDynamic[1]))
end
-- If the invalidated dynamic path cannot inspect a quad, it traverses fully.
oversized.getViewport = nil
local fallback = capture(function() mutablePipeline:draw() end)
assert(#fallback == #edgeFull)
-- Valid caller bounds do not inspect quads at all.
bounds.maxQuadWidth, bounds.maxQuadHeight = 60, 60
local uninspectableFast = capture(function() mutablePipeline:draw() end)
assert(#uninspectableFast == 1 and key(uninspectableFast[1]) == key(largeDynamic[1]))
oversized.getViewport = originalViewport

-- Replacing a quad is also picked up dynamically; update the fast bounds first.
scissor = { 80, 75, 10, 10 }
local replacement = quad("replacement", 100, 90)
edgeRenderer.tilesets.a.quads[1] = replacement
local replacedFull = capture(function() edgeRenderer:render() end)
local replacedDynamic = capture(function() edgeRenderer:render(true) end)
bounds.maxQuadWidth, bounds.maxQuadHeight = 100, 90
local replacedFast = capture(function() mutablePipeline:draw() end)
assert(#replacedDynamic == 1 and #replacedFast == 1 and replacedFast[1].quad == replacement)
compare(replacedFull, replacedDynamic, scissor)
compare(replacedFull, replacedFast, scissor)
edgeRenderer.tilesets.a.quads[1] = oversized
scissor = { 50, 50, 10, 10 }

-- Pipeline layer sorting, insertion order, visibility and opacity survive culling.
local orderedMap = {
	width = 1, height = 1, tilewidth = 10, tileheight = 10,
	tilesets = { { name = "a", firstgid = 1 } },
	layers = {
		{ type = "tilelayer", data = { 1 }, opacity = 0.4, properties = { layer = 2 } },
		{ type = "tilelayer", data = { 1 }, visible = false, properties = { layer = 1 } },
		{ type = "tilelayer", data = { 1 }, opacity = 0.8, properties = { layer = 1 } },
	},
}
local ordered = TilemapRender.new(orderedMap, { a = { image = "ordered", quads = { oversized } } })
local orderedPipeline = Pipeline.new()
ordered:submit(orderedPipeline, true)
orderedPipeline:add(1, function() graphics.draw("marker", oversized, 0, 0) end)
local order = capture(function() orderedPipeline:draw() end)
assert(#order == 3 and order[1].opacity == 0.8 and order[2].image == "marker" and order[3].opacity == 0.4)
scissor = nil

-- Unsafe or unavailable state falls back to the original traversal.
local function assertFallback(cull)
	local full, fullAccesses = capture(function() renderer:render() end)
	local result, resultAccesses = capture(function() renderer:render(cull or true) end)
	assert(fullAccesses == resultAccesses and #full == #result)
	for i, item in ipairs(full) do assert(key(item) == key(result[i])) end
end
camera:draw(function()
	shader = {}; assertFallback(); assertFallback(fastBounds); shader = nil
	local inverse = graphics.inverseTransformPoint
	graphics.inverseTransformPoint = nil; assertFallback(); assertFallback(fastBounds)
	graphics.inverseTransformPoint = function() return 0 / 0, 0 end; assertFallback()
	graphics.inverseTransformPoint = inverse
	local getViewport = wide.getViewport
	wide.getViewport = nil; assertFallback(); wide.getViewport = getViewport
	canvas = {}; assertFallback(); canvas = nil
end)

-- Legacy direct-layer and pipeline calls keep full traversal without an opt-in.
camera:draw(function()
	local direct, directAccesses = capture(function() renderer:renderLayer(map.layers[1]) end)
	local full, fullAccesses = capture(function() renderer:render() end)
	assert(#direct > 0 and directAccesses == map.layers[1].width * map.layers[1].height)
	local legacy = Pipeline.new(); renderer:submit(legacy)
	local submitted, submittedAccesses = capture(function() legacy:draw() end)
	assert(submittedAccesses == fullAccesses and #submitted == #full)
	for i, item in ipairs(full) do assert(key(item) == key(submitted[i])) end
end)
print("tilemap culling tests passed")
