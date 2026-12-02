local Components = require("engine.ecs.component")
local PhysicsFactory = require("engine.physics.PhysicsFactory")

local WallFactory = {}

function WallFactory.create(world, object, offsetX, offsetY)
    assert(object.shape == "rectangle", "walls must contain only rectangles")
    local rotation = math.rad(object.rotation or 0)
    local cos, sin = math.cos(rotation), math.sin(rotation)
    local entity = world:createEntity()
    local wallX = offsetX + object.x + cos * object.width / 2 - sin * object.height / 2
    local wallY = offsetY + object.y + sin * object.width / 2 + cos * object.height / 2
    world:addComponent(entity, Components.Transform, {
        x = wallX,
        y = wallY,
        rotation = rotation,
    })
    world:addComponent(entity, Components.RigidBody, { type = "static" })
    world:addComponent(entity, Components.Collider, {
        shape = "rectangle",
        width = object.width,
        height = object.height,
    })
    PhysicsFactory.create(world, entity)
    return entity
end

return WallFactory
