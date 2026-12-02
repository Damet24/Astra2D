local CollisionSystem = {}

function CollisionSystem.init(world)
    world.pendingContacts = {}

    world.physics:setCallbacks(function(first, second, contact)
        local normalX, normalY
        local sensorA, sensorB = first:isSensor(), second:isSensor()

        if not sensorA and not sensorB then
            normalX, normalY = contact:getNormal()
        end

        local velocityAX, velocityAY =
            first:getBody():getLinearVelocity()

        local velocityBX, velocityBY =
            second:getBody():getLinearVelocity()

        table.insert(world.pendingContacts, {
            name = "collision_started",

            entityA = first:getUserData(),
            entityB = second:getUserData(),

            tagA = world.fixtureTags[first],
            tagB = world.fixtureTags[second],

            normalX = normalX,
            normalY = normalY,

            velocityAX = velocityAX,
            velocityAY = velocityAY,

            velocityBX = velocityBX,
            velocityBY = velocityBY,

            sensorA = sensorA,
            sensorB = sensorB,
        })
    end, function(first, second)
        table.insert(world.pendingContacts, {
            name = "collision_ended",
            entityA = first:getUserData(),
            entityB = second:getUserData(),
            tagA = world.fixtureTags[first],
            tagB = world.fixtureTags[second],
            sensorA = first:isSensor(),
            sensorB = second:isSensor(),
        })
    end)
end

function CollisionSystem.update(world)
    local profiler = world.profiler
    local started = profiler and profiler:start()
    local contacts = world.pendingContacts or {}
    world.pendingContacts = {}
    if profiler then profiler:add("collision.contacts", #contacts) end

    for _, contact in ipairs(contacts) do
        world.events:emit(contact.name, contact)
    end
    if profiler then profiler:finish("collision.update_ms", started) end
end

return CollisionSystem
