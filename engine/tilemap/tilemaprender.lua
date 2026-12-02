local TilemapRender = {}
TilemapRender.__index = TilemapRender

function TilemapRender.new(map, tilesets)
	local self = setmetatable({}, TilemapRender)
	self.map = map
	self.tilesets = tilesets
	return self
end

local function finite(value)
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

-- The camera viewport is not necessarily clipped. Use the actual target/scissor
-- and current transform instead, when the draw callback runs inside the camera.
local function visibleBounds()
	local graphics = love.graphics
	if not graphics.getShader or not graphics.getScissor or not graphics.inverseTransformPoint
		or graphics.getShader() ~= nil then
		return nil
	end

	local x, y, width, height = graphics.getScissor()
	if x == nil then
		if not graphics.getCanvas or not graphics.getDimensions then return nil end
		local canvas = graphics.getCanvas()
		if canvas then
			local ok
			ok, width, height = pcall(function() return canvas:getDimensions() end)
			if not ok then return nil end
		else
			width, height = graphics.getDimensions()
		end
		x, y = 0, 0
	end
	if not finite(x) or not finite(y) or not finite(width) or not finite(height)
		or width < 0 or height < 0 then return nil end

	-- A pixel of slack also covers rounding at the clip edge.
	local corners = {
		{ x - 1, y - 1 }, { x + width + 1, y - 1 },
		{ x - 1, y + height + 1 }, { x + width + 1, y + height + 1 },
	}
	local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
	for _, corner in ipairs(corners) do
		local ok, worldX, worldY = pcall(graphics.inverseTransformPoint, corner[1], corner[2])
		if not ok or not finite(worldX) or not finite(worldY) then return nil end
		minX, minY = math.min(minX, worldX), math.min(minY, worldY)
		maxX, maxY = math.max(maxX, worldX), math.max(maxY, worldY)
	end
	return minX, minY, maxX, maxY
end

local function maxQuadSize(tilesets)
	if type(tilesets) ~= "table" then return nil end
	local maxWidth, maxHeight = 0, 0
	for _, tileset in pairs(tilesets) do
		if type(tileset) ~= "table" or type(tileset.quads) ~= "table" then return nil end
		for _, quad in pairs(tileset.quads) do
			local ok, _, _, width, height = pcall(function() return quad:getViewport() end)
			if not ok or not finite(width) or not finite(height) or width < 0 or height < 0 then
				return nil
			end
			maxWidth, maxHeight = math.max(maxWidth, width), math.max(maxHeight, height)
		end
	end
	return maxWidth, maxHeight
end

-- A bounds table avoids scanning quads; callers must keep its maxima current.
-- true inspects quads dynamically, while omitted/false traverses the full layer.
---@param cull boolean|{maxQuadWidth: number, maxQuadHeight: number}|nil
function TilemapRender:renderLayer(layer, cull)
	local profiler = self.profiler
	local started = profiler and profiler:start()
	local layerWidth = layer.width or self.map.width
	local layerHeight = layer.height or self.map.height
	local offsetX = (layer.x or 0) * self.map.tilewidth + (layer.offsetx or 0)
	local offsetY = (layer.y or 0) * self.map.tileheight + (layer.offsety or 0)
	local opacity = layer.opacity or 1

	local firstCol, lastCol, firstRow, lastRow = 0, layerWidth - 1, 0, layerHeight - 1
	if cull and finite(offsetX) and finite(offsetY)
		and finite(self.map.tilewidth) and self.map.tilewidth > 0
		and finite(self.map.tileheight) and self.map.tileheight > 0 then
		local minX, minY, maxX, maxY = visibleBounds()
		if minX then
			local quadWidth, quadHeight
			if type(cull) == "table" then
				quadWidth, quadHeight = cull.maxQuadWidth, cull.maxQuadHeight
			end
			if not finite(quadWidth) or quadWidth <= 0 or not finite(quadHeight) or quadHeight <= 0 then
				quadWidth, quadHeight = maxQuadSize(self.tilesets)
			end
			if quadWidth then
				firstCol = math.max(firstCol, math.floor((minX - offsetX - quadWidth) / self.map.tilewidth))
				lastCol = math.min(lastCol, math.floor((maxX - offsetX) / self.map.tilewidth))
				firstRow = math.max(firstRow, math.floor((minY - offsetY - quadHeight) / self.map.tileheight))
				lastRow = math.min(lastRow, math.floor((maxY - offsetY) / self.map.tileheight))
			end
		end
	end

	if profiler then
		profiler:add("tilemap.cells", math.max(0, lastCol - firstCol + 1) * math.max(0, lastRow - firstRow + 1))
	end
	love.graphics.push("all")
	love.graphics.setColor(1, 1, 1, opacity)

	for row = firstRow, lastRow do
		for col = firstCol, lastCol do
			local tileGid = layer.data[row * layerWidth + col + 1] or 0

			if tileGid > 0 then
				for tilesetIndex, tilesetInfo in ipairs(self.map.tilesets) do
					local firstGid = tilesetInfo.firstgid
					local nextTileset = self.map.tilesets[tilesetIndex + 1]
					local isInTileset = tileGid >= firstGid
						and (not nextTileset or tileGid < nextTileset.firstgid)

					if isInTileset then
						local tileset = self.tilesets[tilesetInfo.name]
						local quad = tileset and tileset.quads[tileGid - firstGid + 1]

						if quad then
							local x = offsetX + col * self.map.tilewidth
							local y = offsetY + row * self.map.tileheight
							love.graphics.draw(tileset.image, quad, x, y)
						end

						break
					end
				end
			end
		end
	end

	love.graphics.pop()
	if profiler then profiler:finish("tilemap.render_ms", started) end
end

---@param cull boolean|{maxQuadWidth: number, maxQuadHeight: number}|nil
function TilemapRender:submit(pipeline, cull)
	for index, layer in ipairs(self.map.layers) do
		if layer.type == "tilelayer" and layer.visible ~= false then
			local renderLayer = layer.properties and layer.properties.layer
			pipeline:add(renderLayer or index, function()
				self:renderLayer(layer, cull)
			end)
		end
	end
end

---@param cull boolean|{maxQuadWidth: number, maxQuadHeight: number}|nil
function TilemapRender:render(cull)
	for _, layer in ipairs(self.map.layers) do
		if layer.type == "tilelayer" and layer.visible ~= false then
			self:renderLayer(layer, cull)
		end
	end
end

return TilemapRender
