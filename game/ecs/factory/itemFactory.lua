local Components = require("engine.ecs.component")
local PhysicsFactory = require("engine.physics.PhysicsFactory")

local ItemFactory = {}

function ItemFactory.createCollectible(world, x, y, image, animation)
    local entity = world:createEntity()

    world:addComponent(entity, Components.Transform, { x = x, y = y })
    world:addComponent(entity, Components.RigidBody, { type = "static" })
    world:addComponent(entity, Components.Collider, {
        shape = "rectangle",
        width = 24,
        height = 24,
        sensor = true,
    })
    world:addComponent(entity, "Collectible")
    world:addComponent(entity, Components.Sprite, {
        image = image,
        layer = 40,
        origin = { x = 16, y = 16 },
        animations = { idle = animation },
    })
    world:addComponent(entity, Components.Animation, {
        current = "idle",
        frame = 1,
        timer = 0,
        playing = true,
        loop = true,
    })

    PhysicsFactory.create(world, entity)
    return entity
end

return ItemFactory
