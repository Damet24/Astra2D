-- Only the LÖVE physics functions needed by World.new are required here.
love = {
    physics = {
        setMeter = function(value) love.physics.meter = value end,
        newWorld = function(x, y, sleeping)
            return { gravityX = x, gravityY = y, sleeping = sleeping }
        end,
    },
}

local World = require("engine.ecs.world")
local Components = require("engine.ecs.component")

local function assertError(fn, message)
    local ok, err = pcall(fn)
    assert(not ok and tostring(err):find(message, 1, true), "expected error: " .. message)
end

local function body(fixtures, destroyed)
    local result = { fixtures = fixtures, destroyed = destroyed or false, destroyCalls = 0 }
    function result:isDestroyed() return self.destroyed end
    function result:getFixtures() return self.fixtures end
    function result:destroy()
        assert(not self.destroyed, "body destroyed twice")
        self.destroyCalls = self.destroyCalls + 1
        self.destroyed = true
    end
    return result
end

local function assertVector(vector, x, y)
    assert(vector and vector.x == x and vector.y == y, "unexpected vector")
end

-- Entity and component management, including both query variants.
do
    local world = World.new(3, 9, true)
    assert(love.physics.meter == 64)
    assert(world.physics.gravityX == 3 and world.physics.gravityY == 9 and world.physics.sleeping == true)
    local defaults = World.new()
    assert(defaults.physics.gravityX == 0 and defaults.physics.gravityY == 0 and defaults.physics.sleeping == false)
    assert(world.events ~= defaults.events and world.entities ~= defaults.entities)

    local a, b, c = world:createEntity(), world:createEntity(), world:createEntity()
    assert(a == 1 and b == 2 and c == 3)
    local transformA, transformB, velocityA = { x = 1 }, { x = 2 }, { x = 5 }
    world:addComponent(a, Components.Transform, transformA)
    world:addComponent(a, Components.Velocity, velocityA)
    world:addComponent(b, Components.Transform, transformB)
    world:addComponent(c, Components.Health)
    assert(type(world:getComponent(c, Components.Health)) == "table")
    assert(world:hasComponent(a, Components.Transform) and not world:hasComponent(b, Components.Velocity))
    assert(world:getComponent(a, "missing") == nil)
    assertError(function() world:addComponent(999, Components.Health) end, "Invalid entity")

    local found = {}
    world:query({ Components.Transform }, function(entity, components)
        found[entity] = components[Components.Transform]
    end)
    assert(found[a] == transformA and found[b] == transformB and found[c] == nil)
    found = {}
    world:query({ Components.Transform, Components.Velocity }, function(entity, components)
        assert(components[Components.Transform] == transformA and components[Components.Velocity] == velocityA)
        found[entity] = true
    end)
    assert(found[a] and not found[b] and not found[c])
    local count = 0
    world:query({}, function() count = count + 1 end)
    assert(count == 3)
    world:query({ "missing" }, function() error("missing component matched") end)

    found = {}
    world:query2(Components.Transform, Components.Velocity, function(entity, transform, velocity)
        assert(transform == transformA and velocity == velocityA)
        found[entity] = true
    end)
    assert(found[a] and not found[b] and not found[c])
    world:query2("missing", Components.Velocity, function() error("missing component matched") end)
    world:query2(Components.Transform, "missing", function() error("missing component matched") end)
    world:removeComponent(a, Components.Velocity)
    world:removeComponent(a, "missing")
    assert(not world:hasComponent(a, Components.Velocity))
    world:query2(Components.Transform, Components.Velocity, function() error("removed component matched") end)
end

-- Query results are independent snapshots of component references, including empty queries.
do
    local world = World.new()
    local a, b, partial = world:createEntity(), world:createEntity(), world:createEntity()
    local aA, aB, bA, bB = {}, {}, {}, {}
    world:addComponent(a, "A", aA)
    world:addComponent(a, "B", aB)
    world:addComponent(b, "A", bA)
    world:addComponent(b, "B", bB)
    world:addComponent(partial, "A", {})

    local retained = {}
    world:query({ "A", "B", "A" }, function(entity, components)
        retained[entity] = components
    end)
    assert(retained[a] and retained[b] and not retained[partial])
    assert(retained[a] ~= retained[b])
    assert(retained[a].A == aA and retained[a].B == aB)
    assert(retained[b].A == bA and retained[b].B == bB)
    local count = 0
    for _ in pairs(retained[a]) do count = count + 1 end
    assert(count == 2)
    retained[a].A = "changed"
    assert(retained[b].A == bA and world:getComponent(a, "A") == aA)
    world:removeComponent(b, "B")
    assert(retained[b].B == bB)

    local empty = {}
    world:query({}, function(entity, components) empty[entity] = components end)
    assert(empty[a] and empty[b] and empty[partial])
    assert(empty[a] ~= empty[b] and empty[b] ~= empty[partial] and empty[a] ~= empty[partial])
    assert(next(empty[a]) == nil and next(empty[b]) == nil and next(empty[partial]) == nil)
    empty[a].value = true
    assert(empty[b].value == nil and retained[a].value == nil)

    world.components.A[partial] = false
    local holeSeen = {}
    world:query({ "A", nil, "missing" }, function(entity, components)
        holeSeen[entity] = true
        assert(components.A and components.missing == nil)
    end)
    assert(holeSeen[a] and holeSeen[b] and not holeSeen[partial])
end

-- Component lookups happen once, in order, and capture values before later lookups mutate them.
do
    local world = World.new()
    local entity, partial = world:createEntity(), world:createEntity()
    local first, replacement, last, b = {}, {}, {}, {}
    world:addComponent(entity, "A", first)
    world:addComponent(entity, "B", b)
    world:addComponent(partial, "A", {})
    local getComponent = world.getComponent
    local calls = {}
    world.getComponent = function(self, id, name)
        calls[id] = (calls[id] or "") .. name
        local result = getComponent(self, id, name)
        if id == entity and name == "B" then
            self.components.A[id] = replacement
        elseif id == entity and name == "A" and result == replacement then
            result = last
        end
        return result
    end
    local retained
    world:query({ "A", "B", "A" }, function(id, components)
        assert(id == entity)
        retained = components
    end)
    assert(calls[entity] == "ABA" and calls[partial] == "AB")
    assert(retained.A == last and retained.B == b)

    world.components.A[entity] = first
    world:query({ "A", "B" }, function(id, components)
        assert(id == entity and components.A == first and components.B == b)
    end)

    local lookups = 0
    world.getComponent = function()
        lookups = lookups + 1
        return {}
    end
    local ok = pcall(function() world:query({ 0 / 0, "B" }, function() end) end)
    assert(not ok and lookups == 1, "invalid keys must fail before later lookups")
end

-- Callbacks can change later candidates, pending destruction, and even the query itself.
do
    local world = World.new()
    for _ = 1, 4 do world:createEntity() end
    local order = {}
    for entity in pairs(world.entities) do order[#order + 1] = entity end
    local first, added, removed, pending = order[1], order[2], order[3], order[4]
    for _, entity in ipairs({ first, removed, pending }) do
        world:addComponent(entity, "A", {})
        world:addComponent(entity, "B", {})
    end
    local seen = {}
    world:query({ "A", "B" }, function(entity, components)
        seen[entity] = components
        if entity == first then
            world:addComponent(added, "A", {})
            world:addComponent(added, "B", {})
            world:removeComponent(removed, "B")
            world:destroyEntity(pending)
        end
    end)
    assert(seen[first] and seen[added] and not seen[removed] and seen[pending])
    assert(world.pendingDestroy[pending])
    local query2Seen = {}
    world:query2("A", "B", function(entity) query2Seen[entity] = true end)
    assert(query2Seen[first] and query2Seen[added] and not query2Seen[removed] and query2Seen[pending])
    world:flushDestroy()
    world:query2("A", "B", function(entity) assert(entity ~= pending) end)

    local names, visits = {}, {}
    world:query(names, function(entity, components)
        visits[#visits + 1] = entity
        if #visits == 1 then
            assert(next(components) == nil)
            names[1] = "only-later"
            world:addComponent(added, "only-later", {})
            world:addComponent(removed, "only-later", {})
        else
            assert(components["only-later"])
        end
    end)
    assert(visits[1] == first and visits[2] == added and visits[3] == removed)
end

-- Nested queries and flushing during a callback must not disturb retained results.
do
    local world = World.new()
    for _ = 1, 3 do
        local entity = world:createEntity()
        world:addComponent(entity, "A", { entity = entity })
    end
    local order = {}
    for entity in pairs(world.entities) do order[#order + 1] = entity end
    local seen = {}
    world:query({ "A" }, function(entity, components)
        seen[entity] = components
        if entity == order[1] then
            local nested = {}
            world:query({ "A" }, function(id, inner) nested[id] = inner end)
            assert(nested[entity] ~= components and nested[entity].A == components.A)
            world:destroyEntity(order[2])
            world:flushDestroy()
        end
    end)
    assert(seen[order[1]] and not seen[order[2]] and seen[order[3]])
    assert(seen[order[1]] ~= seen[order[3]])
    assert(seen[order[1]].A.entity == order[1] and seen[order[3]].A.entity == order[3])
end

-- Deferred cleanup removes components and fixture tags without destroying bodies twice.
do
    local world = World.new()
    local a, b, c, survivor = world:createEntity(), world:createEntity(), world:createEntity(), world:createEntity()
    local fixtureA, fixtureB, survivorFixture = {}, {}, {}
    local liveBody, deadBody = body({ fixtureA, fixtureB }), body({}, true)
    world.fixtureTags[fixtureA], world.fixtureTags[fixtureB], world.fixtureTags[survivorFixture] = "a", "b", "survivor"
    world:addComponent(a, Components.RigidBody, { body = liveBody })
    world:addComponent(a, Components.Transform, { x = 1 })
    world:addComponent(b, Components.RigidBody, { body = deadBody })
    world:addComponent(c, Components.RigidBody, {})
    world:addComponent(survivor, Components.Transform, { x = 2 })
    world:destroyEntity(a)
    world:destroyEntity(a)
    world:destroyEntity(b)
    world:destroyEntity(c)
    world:destroyEntity(999)
    assert(world.entities[a] and world:getComponent(a, Components.Transform) and not liveBody.destroyed)
    local seen = false
    world:query({ Components.Transform }, function(entity) if entity == a then seen = true end end)
    assert(seen, "pending entities remain queryable until flush")
    world:flushDestroy()
    assert(not world.entities[a] and not world.entities[b] and not world.entities[c] and world.entities[survivor])
    assert(not world:getComponent(a, Components.Transform) and not world:getComponent(a, Components.RigidBody))
    assert(not world:getComponent(b, Components.RigidBody) and not world:getComponent(c, Components.RigidBody))
    assert(world:getComponent(survivor, Components.Transform))
    assert(liveBody.destroyCalls == 1 and deadBody.destroyCalls == 0)
    assert(world.fixtureTags[fixtureA] == nil and world.fixtureTags[fixtureB] == nil)
    assert(world.fixtureTags[survivorFixture] == "survivor" and next(world.pendingDestroy) == nil)
    world:flushDestroy()
    assert(liveBody.destroyCalls == 1)
    assert(world:createEntity() == survivor + 1, "entity IDs must not be reused")
end

-- Collision data is relative to each subscriber; end events can omit vectors.
do
    local world = World.new()
    local a, b, unrelated = world:createEntity(), world:createEntity(), world:createEntity()
    assertError(function() world:onCollisionStarted(999, function() end) end, "Invalid entity")
    assertError(function() world:onCollisionEnded(a, false) end, "callback must be a function")
    local startedA, startedB, endedA, endedB = {}, {}, {}, {}
    local function record(target)
        return function(other, info) target[#target + 1] = { other = other, info = info } end
    end
    local unsubscribeA = world:onCollisionStarted(a, record(startedA))
    world:onCollisionStarted(b, record(startedB))
    world:onCollisionEnded(a, record(endedA))
    world:onCollisionEnded(b, record(endedB))
    world:onCollisionStarted(unrelated, function() error("unrelated entity notified") end)

    world.events:emit("collision_started", {
        entityA = a, entityB = b, normalX = 0, normalY = 1,
        velocityAX = 3, velocityAY = -2, velocityBX = -4, velocityBY = 6,
        tagA = "player", tagB = "trigger", sensorA = false, sensorB = true,
    })
    assert(#startedA == 0 and #startedB == 0, "events must be deferred")
    world.events:dispatch()
    assert(#startedA == 1 and #startedB == 1 and startedA[1].other == b and startedB[1].other == a)
    local infoA, infoB = startedA[1].info, startedB[1].info
    assertVector(infoA.normal, 0, 1)
    assertVector(infoB.normal, 0, -1)
    assertVector(infoA.selfVelocity, 3, -2)
    assertVector(infoA.otherVelocity, -4, 6)
    assertVector(infoA.relativeVelocity, -7, 8)
    assertVector(infoB.selfVelocity, -4, 6)
    assertVector(infoB.otherVelocity, 3, -2)
    assertVector(infoB.relativeVelocity, 7, -8)
    for _, info in ipairs({ infoA, infoB }) do
        assert(info.tagA == "player" and info.tagB == "trigger")
        assert(info.sensorA == false and info.sensorB == true)
    end
    assert(infoA.selfTag == "player" and infoA.otherTag == "trigger")
    assert(infoB.selfTag == "trigger" and infoB.otherTag == "player")
    assert(infoA.selfSensor == false and infoA.otherSensor == true)
    assert(infoB.selfSensor == true and infoB.otherSensor == false)

    world.events:emit("collision_ended", { entityA = a, entityB = b, tagA = "player", tagB = "trigger", sensorA = false, sensorB = true })
    world.events:dispatch()
    assert(#endedA == 1 and #endedB == 1 and endedA[1].other == b and endedB[1].other == a)
    for _, entry in ipairs({ endedA[1], endedB[1] }) do
        assert(entry.info.normal == nil and entry.info.selfVelocity == nil and entry.info.otherVelocity == nil and entry.info.relativeVelocity == nil)
    end
    assert(endedB[1].info.selfTag == "trigger" and endedB[1].info.selfSensor == true)

    -- Unsubscribing is immediate even before the event manager flushes removals.
    world.events:emit("collision_started", { entityA = a, entityB = b })
    unsubscribeA()
    unsubscribeA()
    world.events:dispatch()
    assert(#startedA == 1 and #startedB == 2)
    assert(startedB[2].info.normal == nil and startedB[2].info.relativeVelocity == nil)
    world.events:emit("collision_started", { entityA = a, entityB = b })
    world.events:dispatch()
    assert(#startedA == 1 and #startedB == 3)

    -- A listener may unsubscribe itself while multiple events are being dispatched.
    local endCalls = 0
    local unsubscribeEnd
    unsubscribeEnd = world:onCollisionEnded(b, function()
        endCalls = endCalls + 1
        unsubscribeEnd()
    end)
    world.events:emit("collision_ended", { entityA = a, entityB = b })
    world.events:emit("collision_ended", { entityA = a, entityB = b })
    world.events:dispatch()
    assert(endCalls == 1 and #endedA == 3 and #endedB == 3)
    world.events:emit("collision_ended", { entityA = a, entityB = b })
    world.events:dispatch()
    assert(endCalls == 1 and #endedA == 4 and #endedB == 4)

    -- Ignore missing, unrelated, pending and already destroyed participants.
    world.events:emit("collision_started", { entityA = b, entityB = 999 })
    world.events:emit("collision_started", { entityA = b })
    world.events:emit("collision_started", { entityA = a, entityB = unrelated })
    world:destroyEntity(a)
    world.events:emit("collision_started", { entityA = a, entityB = b })
    world.events:emit("collision_ended", { entityA = a, entityB = b })
    world.events:dispatch()
    assert(#startedB == 3 and #endedA == 4 and #endedB == 4)
    world:flushDestroy()
    world.events:emit("collision_started", { entityA = a, entityB = b })
    world.events:emit("collision_ended", { entityA = a, entityB = b })
    world.events:dispatch()
    assert(#startedB == 3 and #endedA == 4 and #endedB == 4)
    world:destroyEntity(b)
    world.events:emit("collision_ended", { entityA = b, entityB = unrelated })
    world.events:dispatch()
    assert(#endedB == 4)
end

-- System initialization, update, event dispatch, destruction, and draw order.
do
    local world = World.new()
    local entity = world:createEntity()
    local fixture = {}
    local rigidBody = body({ fixture })
    world:addComponent(entity, Components.RigidBody, { body = rigidBody })
    world.fixtureTags[fixture] = "test"
    local trace = {}
    local function mark(value) trace[#trace + 1] = value end
    world.events:on("step", function()
        assert(world.entities[entity] and not rigidBody.destroyed)
        mark("event")
    end)
    world:addSystem({
        init = function(w) assert(w == world); mark("init1") end,
        update = function(w, dt)
            assert(w == world and dt == 0.25)
            mark("update1")
            w:destroyEntity(entity)
            w.events:emit("step")
        end,
        draw = function(w) assert(w == world); mark("draw1") end,
    })
    world:addSystem({
        init = function(w) assert(w == world); mark("init2") end,
        update = function(w, dt)
            assert(w == world and dt == 0.25 and w.entities[entity] and not rigidBody.destroyed)
            mark("update2")
        end,
        draw = function(w) assert(w == world); mark("draw2") end,
    })
    world:addSystem({})
    assert(table.concat(trace, ",") == "init1,init2")
    world:update(0.25)
    assert(table.concat(trace, ",") == "init1,init2,update1,update2,event")
    assert(not world.entities[entity] and rigidBody.destroyCalls == 1 and world.fixtureTags[fixture] == nil)
    world:draw()
    assert(table.concat(trace, ",") == "init1,init2,update1,update2,event,draw1,draw2")
end

print("world tests passed")
