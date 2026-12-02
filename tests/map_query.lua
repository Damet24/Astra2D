local MapQuery = require("engine.tilemap.mapQuery")

local function assertList(actual, expected, message)
	assert(#actual == #expected, (message or "result") .. ": unexpected count")
	for index, value in ipairs(expected) do
		assert(actual[index] == value, (message or "result") .. ": unexpected item at " .. index)
	end
end

local function assertError(fn, message)
	local ok, err = pcall(fn)
	assert(not ok and type(err) == "string" and err:find(message, 1, true),
		"expected error containing: " .. message)
end

local hero = {
	id = 101, name = "Player.Spawn", class = "Player", type = "Legacy",
	shape = "rectangle", x = 10, y = 20, width = 10, height = 10, rotation = 45,
	properties = { team = "blue", enabled = false, meta = { difficulty = 2, nested = { active = true } } },
}
local point = {
	id = 102, name = "Point", class = "", type = "Player", shape = "point",
	x = 15, y = 25, width = 100, height = 100, visible = false,
}
local edge = { id = 103, name = "Edge", type = "Wall", shape = "rectangle", x = 20, y = 20, width = 5, height = 5 }
local zone = { id = 104, name = "Zone", class = "Zone", type = "Legacy", x = 30, y = 30, width = 10, height = 10 }
local origin = { id = 105, name = "Origin", shape = "rectangle" }
local duplicate = { id = 106, name = "Player.Spawn", type = "Player", x = 10, y = 20, width = 1, height = 1 }

local tiles = { id = 1, name = "Terrain", type = "tilelayer", class = "Background" }
local spawns = {
	id = 3, name = "Spawns", type = "objectgroup", class = "Gameplay", visible = true,
	offsetx = 100, offsety = 200, properties = { category = "actors" }, objects = { hero, point, edge },
}
local zones = { id = 5, name = "Zones", type = "objectgroup", objects = { zone, origin } }
local nested = { id = 4, name = "Nested", type = "group", visible = false, layers = { zones } }
local emptyGroup = { id = 8, name = "Empty", type = "group" }
local group = { id = 2, name = "Group", type = "group", visible = false, layers = { spawns, nested, emptyGroup } }
local other = { id = 6, name = "Other", type = "objectgroup", objects = { duplicate } }
local image = { id = 7, name = "Image", type = "imagelayer", objects = { { id = 999 } } }
local map = { properties = { enabled = false, count = 0 }, layers = { tiles, group, other, image } }
local query = MapQuery.new(map)

-- Construction, empty maps and original table identity.
assertError(function() MapQuery.new(nil) end, "MapQuery.new expects a map table")
assertError(function() MapQuery.new("map") end, "MapQuery.new expects a map table")
assert(query:getMap() == map)
local empty = MapQuery.new({})
assertList(empty:layers(), {}, "empty layers")
assertList(empty:objects(), {}, "empty objects")
assert(empty:layer("missing") == nil and empty:object("missing") == nil)

-- Groups themselves and all descendants are visited in depth-first order.
assertList(query:layers(), { tiles, group, spawns, nested, zones, emptyGroup, other, image }, "layer order")
assertList(query:objects(), { hero, point, edge, zone, origin, duplicate }, "object order")
assert(query:layer("Spawns") == spawns and query:layer(5) == zones)
assert(query:layer({ layerType = "group" }) == group)
assert(query:layer("missing") == nil and query:layer(999) == nil)
assert(query:object("Player.Spawn") == hero and query:object(104) == zone)
assert(query:object({ type = "Player" }) == hero)
assert(query:object("missing") == nil and query:object(999) == nil)

-- Criteria are combined, substring matching is case-insensitive and literal,
-- and visibility is evaluated on each target rather than inherited from groups.
assertList(query:layers({ name = "Spawns", id = 3, visible = true, type = "Gameplay", class = "Gameplay",
	layerType = "objectgroup", properties = { category = "actors" } }), { spawns }, "combined layer criteria")
assertList(query:layers({ name = "Spawns", id = 5 }), {}, "layer criteria use AND")
assertList(query:layers({ nameContains = "AWN" }), { spawns }, "layer substring")
assertList(query:layers({ visible = false }), { group, nested }, "hidden layers")
assertList(query:layers({ visible = true, layerType = "objectgroup" }), { spawns, zones, other }, "visible layers")
assertList(query:layers({ type = "objectgroup" }), {}, "layer type means class")
assertList(query:layers({ class = "Gameplay" }), { spawns }, "layer class")
assertList(query:objects({ nameContains = ".sPa" }), { hero, duplicate }, "literal object substring")
assertList(query:objects({ nameContains = "player%" }), {}, "substring is not a pattern")
assertList(query:objects({ visible = false }), { point }, "hidden objects")
assertList(query:objects({ visible = true }), { hero, edge, zone, origin, duplicate }, "visible objects")
assertList(query:objects({ type = "Player" }), { hero, point, duplicate }, "object class and type fallback")
assertList(query:objects({ class = "Legacy" }), {}, "nonempty class overrides object type")
assertList(query:objects({ class = "Wall", shape = "rectangle" }), { edge }, "fallback class and shape")
assertList(query:objects({ id = 101, name = "Player.Spawn", class = "Player", shape = "rectangle",
	properties = { team = "blue", enabled = false, meta = { difficulty = 2, nested = { active = true } } } }),
	{ hero }, "combined object criteria")
assertList(query:objects({ id = 101, shape = "point" }), {}, "object criteria use AND")
assertList(query:objects({ properties = { meta = { difficulty = "2", nested = { active = true } } } }), {}, "property types differ")
assertList(query:objects({ properties = { meta = { difficulty = 2 } } }), {}, "nested property comparison is exact")
assertList(query:objects({ properties = { meta = { difficulty = 2, nested = { active = true }, extra = 1 } } }), {}, "extra nested property")
assertList(query:objects({ properties = { enabled = true } }), {}, "missing and unequal properties")

local layerMatches = 0
assertList(query:layers({ match = function(layer, owner)
	assert(owner == nil)
	layerMatches = layerMatches + 1
	return layer == zones
end }), { zones }, "layer predicate")
assert(layerMatches == 8)
local objectMatches = 0
local owners = { [hero] = spawns, [point] = spawns, [edge] = spawns, [zone] = zones, [origin] = zones, [duplicate] = other }
assertList(query:objects({ match = function(object, owner)
	assert(owner == owners[object])
	objectMatches = objectMatches + 1
	return owner == spawns and object.id == 103
end }), { edge }, "object predicate")
assert(objectMatches == 6)

-- Layer filters accept names, IDs and criteria, and criteria.layer takes precedence.
assertList(query:objects(nil, "Spawns"), { hero, point, edge }, "layer name filter")
assertList(query:objects(nil, 5), { zone, origin }, "layer ID filter")
assertList(query:objects(nil, { class = "Gameplay" }), { hero, point, edge }, "layer criteria filter")
assertList(query:objects({ layer = "Zones" }, "Spawns"), { zone, origin }, "criteria layer overrides filter")
assertList(query:objects({ layer = 6 }), { duplicate }, "criteria layer ID")
assertList(query:objects({ layer = { id = 3 }, shape = "point" }), { point }, "criteria layer table")
assertList(query:objects(nil, "Group"), {}, "group filter does not include descendants")
assert(query:object("Player.Spawn", "Other") == duplicate)
assert(query:object({ name = "Player.Spawn", layer = "Other" }, "Spawns") == duplicate)

-- Bounds use raw coordinates, ignore rotation and offsets, and treat point sizes as zero.
assertList(query:objectsInRect(10, 20, 10, 10, nil, "Spawns"), { hero, point }, "strict rectangle overlap")
assertList(query:objectsInRect(15, 25, 5, 5, nil, "Spawns"), { hero }, "point on rectangle boundary")
assertList(query:objectsInRect(20, 20, 5, 5, nil, "Spawns"), { edge }, "touching rectangle edges")
assertList(query:objectsInRect(15, 25, 0, 0, nil, "Spawns"), { hero }, "zero-sized query is not rejected")
assertList(query:objectsInRect(16, 26, -1, -1, nil, "Spawns"), { hero }, "negative dimensions are not rejected")
assertList(query:objectsInRect(-1, -1, 2, 2, nil, "Zones"), { origin }, "missing bounds default to zero")
assertList(query:objectsInRect(10, 20, 10, 10, { shape = "point" }, "Spawns"), { point }, "spatial criteria")
assertList(query:objectsInRect(110, 220, 10, 10, nil, "Spawns"), {}, "layer offsets ignored")
assertList(query:objectsInRect(10, 20, 10, 10, { layer = "Other" }, "Spawns"), { duplicate }, "spatial layer override")
assert(query:objectAt(10, 20, nil, "Spawns") == hero)
assert(query:objectAt(20, 30, nil, "Spawns") == hero, "point lookup includes edges")
assert(query:objectAt(15, 25, { shape = "point" }) == point)
assert(query:objectAt(16, 25, { shape = "point" }) == nil, "point dimensions are ignored")
assert(query:objectAt(0, 0, nil, "Zones") == origin)
assert(query:objectAt(110, 220, nil, "Spawns") == nil)
assert(query:objectAt(10, 20, { layer = "Other" }, "Spawns") == duplicate)
assert(query:objectAt(500, 500) == nil)

-- Property defaults distinguish missing values from false and zero.
assert(query:property(map, "enabled", true) == false)
assert(query:property(map, "count", 9) == 0)
assert(query:property(spawns, "category", "missing") == "actors")
assert(query:property(hero, "enabled", true) == false)
assert(query:property(point, "missing", "default") == "default")
assert(query:property(point, "missing") == nil)
assert(map.layers[2] == group and spawns.objects[1] == hero and hero.x == 10)

-- Invalid public arguments fail with actionable messages.
assertError(function() query:layers(false) end, "query criteria must be a table")
assertError(function() query:objects("Player") end, "query criteria must be a table")
assertError(function() query:layer(nil) end, "layer must be a name, an id or a criteria table")
assertError(function() query:object(false) end, "object must be a name, an id or a criteria table")
assertError(function() query:objects(nil, false) end, "layer filter must be a name, an id or a criteria table")
assertError(function() query:objects({ layer = false }) end, "layer filter must be a name, an id or a criteria table")
assertError(function() query:objectsInRect("0", 0, 1, 1) end, "objectsInRect expects numeric x and y")
assertError(function() query:objectsInRect(0, nil, 1, 1) end, "objectsInRect expects numeric x and y")
assertError(function() query:objectsInRect(0, 0, false, 1) end, "objectsInRect expects numeric width and height")
assertError(function() query:objectsInRect(0, 0, 1, nil) end, "objectsInRect expects numeric width and height")
assertError(function() query:objectAt(nil, 0) end, "objectAt expects numeric x and y")
assertError(function() query:objectAt(0, false) end, "objectAt expects numeric x and y")
assertError(function() query:property(nil, "key") end, "property expects a map, layer or object table")

print("map query tests passed")
