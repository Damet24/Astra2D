local Components = require("engine.ecs.component")
local PhysicsFactory = require("engine.physics.PhysicsFactory")

local PlayerFactory = {}

function PlayerFactory.create(world, spawn, image, animations)
    local entity = world:createEntity()
    world:addComponent(entity, Components.Transform, { x = spawn.x, y = spawn.y })
    world:addComponent(entity, Components.Velocity, { x = 0, y = 0 })
    world:addComponent(entity, Components.RigidBody, { type = "dynamic" })
    world:addComponent(entity, Components.Collider, { shape = "rectangle", width = 18, height = 28 })
    world:addComponent(entity, Components.Sprite, {
        image = image,
        layer = 40,
        origin = { x = 16, y = 16 },
        flipH = false,
        animations = animations,
    })
    world:addComponent(
        entity,
        Components.Animation,
        { current = "idle", frame = 1, timer = 0, playing = true, loop = true }
    )
    local body, fixture = PhysicsFactory.create(world, entity)
    fixture:setFriction(0)
    body:setFixedRotation(true)
    local transform = assert(world:getComponent(entity, Components.Transform))

    return entity, transform
end

return PlayerFactory
