-- Read-only queries over the Lua export of a Tiled map.
local MapQuery = {}
MapQuery.__index = MapQuery

function MapQuery.new(mapData)
    assert(type(mapData) == "table", "MapQuery.new expects a map table")
    return setmetatable({ map = mapData }, MapQuery)
end

function MapQuery:getMap()
    return self.map
end

local function isVisible(target)
    return target.visible ~= false
end

local function valuesEqual(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end

    for key, value in pairs(a) do
        if not valuesEqual(value, b[key]) then return false end
    end
    for key in pairs(b) do
        if a[key] == nil then return false end
    end

    return true
end

local function checkCriteria(criteria)
    if criteria == nil then return {} end
    assert(type(criteria) == "table", "query criteria must be a table")
    return criteria
end

local function classOf(target, kind)
    if kind == "layer" then return target.class end

    local class = target.class
    if type(class) == "string" and class ~= "" then return class end
    return target.type
end

local function matches(criteria, target, kind, layer)
    if criteria.name ~= nil and target.name ~= criteria.name then return false end

    if criteria.nameContains ~= nil then
        local name = tostring(target.name or ""):lower()
        local needle = tostring(criteria.nameContains):lower()
        if not name:find(needle, 1, true) then return false end
    end

    if criteria.id ~= nil and target.id ~= criteria.id then return false end

    if criteria.visible ~= nil and isVisible(target) ~= criteria.visible then return false end

    local class = classOf(target, kind)
    if criteria.type ~= nil and class ~= criteria.type then return false end
    if criteria.class ~= nil and class ~= criteria.class then return false end

    if kind == "layer" then
        if criteria.layerType ~= nil and target.type ~= criteria.layerType then return false end
    else
        if criteria.shape ~= nil and target.shape ~= criteria.shape then return false end
    end

    if criteria.properties then
        for key, expected in pairs(criteria.properties) do
            local properties = target.properties
            if not properties or not valuesEqual(properties[key], expected) then
                return false
            end
        end
    end

    if criteria.match and not criteria.match(target, layer) then return false end

    return true
end

local function eachLayer(layers, visit)
    if not layers then return end

    for _, layer in ipairs(layers) do
        visit(layer)
        if layer.type == "group" then
            eachLayer(layer.layers, visit)
        end
    end
end

local function resolveLayerFilter(filter)
    if filter == nil then return nil end
    if type(filter) == "table" then return filter end

    assert(type(filter) == "string" or type(filter) == "number",
        "layer filter must be a name, an id or a criteria table")

    if type(filter) == "number" then return { id = filter } end
    return { name = filter }
end

function MapQuery:layers(criteria)
    criteria = checkCriteria(criteria)

    local result = {}
    eachLayer(self.map.layers, function(layer)
        if matches(criteria, layer, "layer") then
            result[#result + 1] = layer
        end
    end)
    return result
end

function MapQuery:layer(nameOrId)
    if type(nameOrId) == "table" then
        return self:layers(nameOrId)[1]
    end

    assert(type(nameOrId) == "string" or type(nameOrId) == "number",
        "layer must be a name, an id or a criteria table")

    if type(nameOrId) == "number" then
        return self:layers({ id = nameOrId })[1]
    end
    return self:layers({ name = nameOrId })[1]
end

function MapQuery:objects(criteria, layerFilter)
    criteria = checkCriteria(criteria)

    local layerCriteria = resolveLayerFilter(layerFilter)
    if criteria.layer ~= nil then
        layerCriteria = resolveLayerFilter(criteria.layer)
    end

    local result = {}
    for _, layer in ipairs(self:layers(layerCriteria)) do
        if layer.type == "objectgroup" then
            for _, object in ipairs(layer.objects or {}) do
                if matches(criteria, object, "object", layer) then
                    result[#result + 1] = object
                end
            end
        end
    end
    return result
end

function MapQuery:object(nameOrId, layerFilter)
    if type(nameOrId) == "table" then
        return self:objects(nameOrId, layerFilter)[1]
    end

    assert(type(nameOrId) == "string" or type(nameOrId) == "number",
        "object must be a name, an id or a criteria table")

    local criteria = type(nameOrId) == "number" and { id = nameOrId } or { name = nameOrId }
    return self:objects(criteria, layerFilter)[1]
end

local function objectBounds(object)
    local x, y = object.x or 0, object.y or 0
    if object.shape == "point" then
        return x, y, 0, 0
    end
    return x, y, object.width or 0, object.height or 0
end

local function intersects(ox, oy, ow, oh, x, y, width, height)
    return ox < x + width and ox + ow > x
        and oy < y + height and oy + oh > y
end

function MapQuery:objectsInRect(x, y, width, height, criteria, layerFilter)
    assert(type(x) == "number" and type(y) == "number",
        "objectsInRect expects numeric x and y")
    assert(type(width) == "number" and type(height) == "number",
        "objectsInRect expects numeric width and height")

    local result = {}
    for _, object in ipairs(self:objects(criteria, layerFilter)) do
        local ox, oy, ow, oh = objectBounds(object)
        if intersects(ox, oy, ow, oh, x, y, width, height) then
            result[#result + 1] = object
        end
    end
    return result
end

function MapQuery:objectAt(x, y, criteria, layerFilter)
    assert(type(x) == "number" and type(y) == "number",
        "objectAt expects numeric x and y")

    for _, object in ipairs(self:objects(criteria, layerFilter)) do
        local ox, oy, ow, oh = objectBounds(object)
        if x >= ox and x <= ox + ow and y >= oy and y <= oy + oh then
            return object
        end
    end
end

function MapQuery:property(target, key, default)
    assert(type(target) == "table", "property expects a map, layer or object table")

    local properties = target.properties
    local value = properties and properties[key]
    if value == nil then return default end
    return value
end

return MapQuery
