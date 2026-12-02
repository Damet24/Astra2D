local PhysicsFactory = require("engine.physics.PhysicsFactory")
local Components = require("engine.ecs.component")

-- Record the LÖVE calls and keep the returned objects distinct and inspectable.
local calls = {}
love = { physics = {} }

function love.physics.newRectangleShape(x, y, width, height)
    local shape = { x = x, y = y, width = width, height = height }
    calls[#calls + 1] = { name = "shape", result = shape }
    return shape
end

function love.physics.newBody(physicsWorld, x, y, bodyType)
    local body = { physicsWorld = physicsWorld, x = x, y = y, type = bodyType }
    function body:setAngle(angle)
        self.angle = angle
        self.angleCalls = (self.angleCalls or 0) + 1
    end
    calls[#calls + 1] = { name = "body", result = body }
    return body
end

function love.physics.newFixture(body, shape, density)
    local fixture = { body = body, shape = shape, density = density, categoryCalls = 0, maskCalls = 0 }
    function fixture:setSensor(sensor)
        self.sensor = sensor
        self.sensorCalls = (self.sensorCalls or 0) + 1
    end
    function fixture:setCategory(...)
        self.categories = { ... }
        self.categoryCalls = self.categoryCalls + 1
    end
    function fixture:setMask(...)
        self.mask = { ... }
        self.maskCalls = self.maskCalls + 1
    end
    function fixture:setUserData(data)
        self.userData = data
        self.userDataCalls = (self.userDataCalls or 0) + 1
    end
    calls[#calls + 1] = { name = "fixture", result = fixture }
    return fixture
end

local function newWorld()
    local entity = 42
    local components = {
        [Components.Transform] = { x = 120, y = -30 },
        [Components.RigidBody] = {},
        [Components.Collider] = { shape = "rectangle", width = 32, height = 16 },
    }
    local world = { physics = {} }
    function world:getComponent(id, name)
        assert(id == entity, "factory requested components for the wrong entity")
        return components[name]
    end
    return world, entity, components
end

local function assertList(actual, expected)
    assert(actual and #actual == #expected, "unexpected category count")
    for i, value in ipairs(expected) do
        assert(actual[i] == value, "unexpected category at index " .. i)
    end
end

local function assertError(fn, message)
    local ok, err = pcall(fn)
    assert(not ok and tostring(err):find(message, 1, true), "expected error: " .. message)
end

local function assertCreated(body, fixture)
    assert(#calls == 3 and calls[1].name == "shape" and calls[2].name == "body" and calls[3].name == "fixture")
    assert(calls[2].result == body and calls[3].result == fixture)
    assert(fixture.body == body and fixture.shape == calls[1].result)
end

-- Defaults: dynamic body, zero angle and offset, density 1, non-sensor,
-- category 1, and no explicit Box2D mask or fixture tag.
do
    calls = {}
    local world, entity, components = newWorld()
    local body, fixture = PhysicsFactory.create(world, entity)
    assertCreated(body, fixture)
    assert(body.physicsWorld == world.physics and body.x == 120 and body.y == -30 and body.type == "dynamic")
    assert(body.angle == 0 and body.angleCalls == 1)
    assert(fixture.shape.x == 0 and fixture.shape.y == 0 and fixture.shape.width == 32 and fixture.shape.height == 16)
    assert(fixture.density == 1 and fixture.sensor == false and fixture.sensorCalls == 1)
    assertList(fixture.categories, { 1 })
    assert(fixture.categoryCalls == 1 and fixture.maskCalls == 0)
    assert(fixture.userData == entity and fixture.userDataCalls == 1)
    assert(type(world.fixtureTags) == "table" and next(world.fixtureTags) == nil)
    assert(components[Components.RigidBody].body == body)

    assertError(function() PhysicsFactory.create(world, entity) end, "body already exists")
    assert(#calls == 3 and components[Components.RigidBody].body == body, "duplicate creation must not allocate")
end

-- Custom settings and the real collision filter must reach the LÖVE objects.
do
    calls = {}
    local world, entity, components = newWorld()
    local existingFixture = {}
    world.fixtureTags = { [existingFixture] = "existing" }
    components[Components.Transform].rotation = 1.25
    components[Components.RigidBody].type = "static"
    components[Components.Collider] = {
        shape = "rectangle", width = 24, height = 40, offsetX = -5, offsetY = 7,
        density = 2.5, sensor = true, tag = "trigger", layer = { 4, 2, 4 }, mask = { 1, 4, 16, 4 },
    }
    local body, fixture = PhysicsFactory.create(world, entity)
    assertCreated(body, fixture)
    assert(body.physicsWorld == world.physics and body.x == 120 and body.y == -30 and body.type == "static")
    assert(body.angle == 1.25 and body.angleCalls == 1)
    assert(fixture.shape.x == -5 and fixture.shape.y == 7 and fixture.shape.width == 24 and fixture.shape.height == 40)
    assert(fixture.density == 2.5 and fixture.sensor == true and fixture.sensorCalls == 1)
    assertList(fixture.categories, { 4, 2 })
    assertList(fixture.mask, { 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 })
    assert(fixture.categoryCalls == 1 and fixture.maskCalls == 1)
    assert(fixture.userData == entity and fixture.userDataCalls == 1)
    assert(world.fixtureTags[fixture] == "trigger" and world.fixtureTags[existingFixture] == "existing")
    assert(components[Components.RigidBody].body == body)
    components[Components.Collider].tag = "changed"
    assert(world.fixtureTags[fixture] == "trigger", "tags are captured when the fixture is created")
end

-- Explicit false/zero values and the remaining supported body configuration.
do
    calls = {}
    local world, entity, components = newWorld()
    components[Components.RigidBody].type = "kinematic"
    components[Components.Collider].density = 0
    components[Components.Collider].sensor = false
    components[Components.Collider].mask = {}
    local body, fixture = PhysicsFactory.create(world, entity)
    assertCreated(body, fixture)
    assert(body.type == "kinematic" and fixture.density == 0 and fixture.sensor == false)
    assertList(fixture.mask, { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 })
    assert(fixture.maskCalls == 1 and components[Components.RigidBody].body == body)
end

-- Missing components, duplicate bodies, unsupported shapes and invalid dimensions
-- are rejected before creating any physics objects.
local function assertRejected(change, message)
    calls = {}
    local world, entity, components = newWorld()
    change(components)
    assertError(function() PhysicsFactory.create(world, entity) end, message)
    assert(#calls == 0, "invalid components must not allocate physics objects")
    assert(world.fixtureTags == nil)
end

for _, required in ipairs({
    { Components.Transform, "Transform required" },
    { Components.RigidBody, "RigidBody required" },
    { Components.Collider, "Collider required" },
}) do
    assertRejected(function(components) components[required[1]] = nil end, required[2])
end
assertRejected(function(components) components[Components.RigidBody].body = {} end, "body already exists")
assertRejected(function(components) components[Components.Collider].shape = "circle" end, "only rectangle colliders are supported")
assertRejected(function(components) components[Components.Collider].shape = nil end, "only rectangle colliders are supported")
for _, dimension in ipairs({ "width", "height" }) do
    for _, value in ipairs({ 0, -1, false }) do
        assertRejected(function(components) components[Components.Collider][dimension] = value end, "invalid collider dimensions")
    end
    assertRejected(function(components) components[Components.Collider][dimension] = nil end, "invalid collider dimensions")
end

-- Filter errors propagate through the factory and do not publish a body or tag.
for _, invalid in ipairs({
    { field = "layer", value = {}, message = "layer must contain at least one category" },
    { field = "mask", value = { 17 }, message = "mask categories must be integers between 1 and 16" },
}) do
    calls = {}
    local world, entity, components = newWorld()
    components[Components.Collider][invalid.field] = invalid.value
    assertError(function() PhysicsFactory.create(world, entity) end, invalid.message)
    assert(#calls == 3 and calls[3].result.userDataCalls == nil)
    assert(components[Components.RigidBody].body == nil and world.fixtureTags == nil)
end

print("physics factory tests passed")
