love = {
    physics = {
        setMeter = function() end,
        newWorld = function()
            return {
                setCallbacks = function(self, beginContact, endContact)
                    self.beginContact, self.endContact = beginContact, endContact
                end,
            }
        end,
    },
}

local World = require("engine.ecs.world")
local CollisionSystem = require("engine.ecs.systems.collisionSystem")

local function contact(a, b)
    return { entityA = a, entityB = b }
end

local function listenerCount(world, name)
    return #(world.events.events[name] or {})
end

-- Destruction is deferred, but pending participants are ignored immediately.
-- Cleanup removes only the destroyed entity's subscriptions, including ones
-- added after destroyEntity, without affecting raw listeners or survivors.
do
    local world = World.new()
    local a, b, c = world:createEntity(), world:createEntity(), world:createEntity()
    local trace = {}
    local function mark(value) trace[#trace + 1] = value end
    local raw = function() mark("raw") end
    world.events:on("collision_started", raw)
    local offA1 = world:onCollisionStarted(a, function() mark("a1") end)
    local offA2 = world:onCollisionStarted(a, function() mark("a2") end)
    local offAEnd = world:onCollisionEnded(a, function() mark("a-end") end)
    world:onCollisionStarted(b, function() mark("b") end)
    world:onCollisionEnded(b, function() mark("b-end") end)
    local offC = world:onCollisionStarted(c, function() mark("c") end)

    offA1()
    offA1()
    offC()
    offC()
    assert(world.collisionListeners[c] == nil, "manual unsubscribe must release the entity registry")
    world.events:dispatch()
    assert(listenerCount(world, "collision_started") == 3)

    world.events:emit("collision_started", contact(a, b))
    world.events:emit("collision_ended", contact(a, b))
    world:destroyEntity(a)
    local offPending = world:onCollisionEnded(a, function() mark("pending") end)
    world.events:dispatch()
    assert(table.concat(trace, ",") == "raw", "pending entities must suppress both participants")
    assert(listenerCount(world, "collision_started") == 3, "cleanup must wait for flushDestroy")
    assert(listenerCount(world, "collision_ended") == 3)

    world:flushDestroy()
    assert(not world.entities[a] and world.entities[b] and world.entities[c])
    assert(world.collisionListeners[a] == nil and world.collisionListeners[b])
    -- off is deferred in the event manager; repeated handles must be harmless.
    assert(listenerCount(world, "collision_started") == 3)
    world.events:dispatch()
    assert(listenerCount(world, "collision_started") == 2)
    assert(listenerCount(world, "collision_ended") == 1)
    offA1(); offA2(); offAEnd(); offPending(); offC()
    assert(next(world.events.pendingOperations) == nil)

    trace = {}
    world.events:emit("collision_started", contact(b, c))
    world.events:emit("collision_ended", contact(b, c))
    world.events:dispatch()
    assert(table.concat(trace, ",") == "raw,b,b-end", "survivor and raw listener order changed")
end

-- An unsubscribe during dispatch takes effect immediately without shifting the
-- listener array. Events emitted by callbacks are dispatched on the next pass.
do
    local world = World.new()
    local a, b = world:createEntity(), world:createEntity()
    local trace = {}
    local offSecond = function() error("listener not initialized") end
    local function mark(value) trace[#trace + 1] = value end
    world:onCollisionStarted(a, function()
        mark("first")
        offSecond()
        offSecond()
        assert(listenerCount(world, "collision_started") == 3)
        world.events:emit("collision_ended", contact(a, b))
    end)
    offSecond = world:onCollisionStarted(a, function() mark("second") end)
    world:onCollisionStarted(b, function() mark("third") end)
    world:onCollisionEnded(b, function() mark("end") end)

    world.events:emit("collision_started", contact(a, b))
    world.events:emit("collision_started", contact(a, b))
    world.events:dispatch()
    assert(table.concat(trace, ",") == "first,third,first,third")
    assert(listenerCount(world, "collision_started") == 2)
    world.events:dispatch()
    assert(table.concat(trace, ",") == "first,third,first,third,end,end")
end

-- flushDestroy is also safe inside a callback: removals remain deferred and a
-- later listener cannot receive the collision involving the destroyed entity.
do
    local world = World.new()
    local a, b, c, d = world:createEntity(), world:createEntity(), world:createEntity(), world:createEntity()
    local trace = {}
    local function mark(value) trace[#trace + 1] = value end
    world:onCollisionStarted(a, function()
        mark("a")
        world:destroyEntity(b)
        world:flushDestroy()
        assert(listenerCount(world, "collision_started") == 4)
        world.events:emit("collision_started", contact(c, d))
    end)
    local offB = world:onCollisionStarted(b, function() mark("b") end)
    world:onCollisionStarted(c, function() mark("c") end)
    world.events:on("collision_started", function() mark("raw") end)
    world.events:emit("collision_started", contact(a, b))
    world.events:emit("collision_started", contact(c, d))
    world.events:dispatch()
    assert(table.concat(trace, ",") == "a,raw,c,raw")
    assert(listenerCount(world, "collision_started") == 3)
    offB()
    assert(next(world.events.pendingOperations) == nil)
    world.events:dispatch()
    assert(table.concat(trace, ",") == "a,raw,c,raw,c,raw")
end

-- Exercise the physics contact queue and World:update ordering as well as the
-- event manager queue: a contact created during dispatch waits for the next update.
do
    local world = World.new()
    local a, b = world:createEntity(), world:createEntity()
    local function fixture(entity)
        local body = { getLinearVelocity = function() return 0, 0 end }
        return {
            getUserData = function() return entity end,
            getBody = function() return body end,
            isSensor = function() return true end,
        }
    end
    local first, second = fixture(a), fixture(b)
    ---@type any
    local physics = world.physics
    local trace = {}
    local function mark(value) trace[#trace + 1] = value end
    world:addSystem(CollisionSystem)
    world:onCollisionStarted(a, function()
        mark("a-start")
        world:destroyEntity(b)
        physics.endContact(first, second)
    end)
    world:onCollisionStarted(b, function() mark("b-start") end)
    world:onCollisionEnded(a, function() mark("a-end") end)
    world:onCollisionEnded(b, function() mark("b-end") end)
    world.events:on("collision_ended", function() mark("raw-end") end)

    physics.beginContact(first, second, {})
    assert(#trace == 0)
    world:update(0)
    assert(table.concat(trace, ",") == "a-start" and not world.entities[b])
    assert(listenerCount(world, "collision_started") == 2, "removal is deferred past update dispatch")
    world:update(0)
    assert(table.concat(trace, ",") == "a-start,raw-end")
    assert(listenerCount(world, "collision_started") == 1)
    assert(listenerCount(world, "collision_ended") == 2)
end

-- Retaining an unsubscribe handle must not retain the user callback once the
-- deferred removal has been flushed, whether removal is manual or automatic.
do
    local world = World.new()
    local a, b = world:createEntity(), world:createEntity()
    local weak = setmetatable({}, { __mode = "v" })
    local function subscribe(entity, index)
        local captured = {}
        weak[index] = captured
        return world:onCollisionStarted(entity, function() return captured end)
    end
    local offA, offB = subscribe(a, 1), subscribe(b, 2)
    offA()
    world:destroyEntity(b)
    world:flushDestroy()
    world.events:dispatch()
    collectgarbage("collect")
    assert(weak[1] == nil and weak[2] == nil, "removed listeners retain callbacks")
    offA(); offB()
end

print("collision listener tests passed")
