local Components = require("engine.ecs.component")
local EnemyFactory = require("game.ecs.factory.enemyFactory")

local EnemySpawnSystem = {}

-- The logical viewport is 256px wide, so 112px is just inside its edge.
local SPAWN_MARGIN = 115

local function isInSpawnRange(spawnX, playerX)
    return spawnX >= playerX - SPAWN_MARGIN and spawnX <= playerX + SPAWN_MARGIN
end

function EnemySpawnSystem.new(player, image, animations)
    return {
        update = function(world)
            local playerPosition = world:getComponent(player, Components.Transform)
            if not playerPosition then
                return
            end

            -- Collect first: adding entities while world:query iterates
            -- world.entities can skip or repeat entries.
            local spawns = {}
            world:query({ "EnemySpawn" }, function(entity, components)
                if world.pendingDestroy and world.pendingDestroy[entity] then
                    return
                end
                local spawn = components.EnemySpawn
                if spawn and isInSpawnRange(spawn.x, playerPosition.x) then
                    table.insert(spawns, { entity = entity, spawn = spawn })
                end
            end)

            for _, entry in ipairs(spawns) do
                EnemyFactory.create(world, entry.spawn, image, animations)
                world:destroyEntity(entry.entity)
            end
        end,
    }
end

return EnemySpawnSystem
