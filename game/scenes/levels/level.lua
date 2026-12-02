local Scene = require("engine.scene.scene")
local utils = require("engine.graphics.utils")
local TilemapRender = require("engine.tilemap.tilemaprender")
local MapQuery = require("engine.tilemap.mapQuery")
local RenderPipeline = require("engine.graphics.RenderPipeline")
local CameraManager = require("engine.camera.cameraManager")
local RenderSystem = require("engine.ecs.systems.renderSystem")
local AnimationSystem = require("engine.ecs.systems.animationSystem")
local World = require("engine.ecs.world")
local Components = require("engine.ecs.component")
local MovementSystem = require("engine.ecs.systems.movementSystem")
local PhysicsMovementSystem = require("engine.ecs.systems.physicsMovementSystem")
local PhysicsSystem = require("engine.ecs.systems.physicsSystem")
local PhysicsSyncSystem = require("engine.ecs.systems.physicsSyncSystem")
local CollisionSystem = require("engine.ecs.systems.collisionSystem")
local PhysicsDebugSystem = require("engine.ecs.systems.physicsDebugSystem")

local PlayerSystem = require("game.ecs.systems.playerSystem")
local EnemySystem = require("game.ecs.systems.enemySystem")
local GraphicsUtils = require("engine.graphics.utils")
local SpriteFont = require("engine.graphics.spriteFont")
local EnemySpawnSystem = require("game.ecs.systems.enemySpawnSystem")
local PlayerFactory = require("game.ecs.factory.playerFactory")
local ItemFactory = require("game.ecs.factory.itemFactory")
local WallFactory = require("game.ecs.factory.wallFactory")

local function levelObjectLayers(query, name)
    -- Level conventions only apply to top-level layers, unlike MapQuery's recursive search.
    local topLevel = {}
    for _, layer in ipairs(query:getMap().layers or {}) do
        topLevel[layer] = true
    end

    return query:layers({
        name = name,
        layerType = "objectgroup",
        match = function(layer) return topLevel[layer] end,
    })
end

local function layerFilter(layer)
    return { match = function(candidate) return candidate == layer end }
end

local function findPlayerSpawn(query)
    for _, layer in ipairs(levelObjectLayers(query, "objects")) do
        local object = query:object({ name = "playerSpawn", shape = "point" }, layerFilter(layer))
        if object then
            return {
                x = object.x + (layer.offsetx or 0),
                y = object.y + (layer.offsety or 0),
            }
        end
    end

    return nil
end

local function limitAxis(position, mapSize, halfView)
    if mapSize <= halfView * 2 then
        return mapSize / 2
    end
    return math.max(halfView, math.min(position, mapSize - halfView))
end

local function followWithinMap(camera, playerX, playerY, map)
    local _, _, width, height = camera:getViewport()
    local zoom = camera:getZoom()
    local halfWidth, halfHeight = width / (2 * zoom), height / (2 * zoom)
    local mapWidth = map.width * map.tilewidth
    local mapHeight = 240
    camera:setPosition(limitAxis(playerX, mapWidth, halfWidth), limitAxis(playerY, mapHeight, halfHeight))
end

local function drawStaticBackground(image, viewport, indexY)
    local screenWidth, screenHeight = viewport.getViewportDimensions()
    local tileW, tileH = 64, 64
    local offsetY = indexY % tileH

    for y = -tileH, screenHeight, tileH do
        for x = 0, screenWidth, tileW do
            love.graphics.draw(image, x, y + offsetY)
        end
    end
end

local Level = {}
Level.__index = Level

setmetatable(Level, {
    __index = Scene,
})

function Level.new(context, config)
    assert(type(config) == "table" and type(config.map) == "table", "level config requires a map")
    local self = Scene.new()

    setmetatable(self, Level)

    self.context = context
    self.map = config.map
    self.mapQuery = MapQuery.new(self.map)
    self.spawn = findPlayerSpawn(self.mapQuery) or { x = 80, y = 32 }
    self.tilesets = config.tilesets or {
        ["Terrain (16x16)"] = { resource = "terrain", tilewidth = 16, tileheight = 16 },
    }
    self.leftWallEntity = nil
    self.leftWallHalfWidth = 0
    self.leftWallMargin = 0
    self.background = config.background

    self.backgroundIndexAnimation = 0

    return self
end

function Level:onLoad()
    local resourceManager = self.context.resourceManager
    self.backgroundImage = resourceManager:get(self, self.background)
    local width, height = self.context.viewport.getViewportDimensions()
    self.cameraManager = CameraManager.new()
    self.cameraManager:add("gameplay", {
        x = width / 2,
        y = height / 2,
        viewport = { width = width, height = height },
    })
    self.cameraManager:setActive("gameplay")
    local tilesets = {}
    local cull = { maxQuadWidth = 0, maxQuadHeight = 0 }
    for name, definition in pairs(self.tilesets) do
        tilesets[name] = utils.loadQuads(resourceManager:get(self, definition.resource), definition.tilewidth,
            definition.tileheight)
        cull.maxQuadWidth = math.max(cull.maxQuadWidth, definition.tilewidth)
        cull.maxQuadHeight = math.max(cull.maxQuadHeight, definition.tileheight)
    end
    self.tilemapCull = os.getenv("ASTRA_TILEMAP_CULL") ~= "0" and cull or false
    self.tilemapRender = TilemapRender.new(self.map, tilesets)
    self.tilemapRender.profiler = self.context.profiler
    self.pipeline = RenderPipeline.new()
    self.world = World.new(0, 640, true)
    local world = self.world
    world.profiler = self.context.profiler
    world:addSystem(AnimationSystem)
    world:addSystem(MovementSystem)
    world:addSystem(PhysicsMovementSystem)
    world:addSystem(PhysicsSystem)
    world:addSystem(PhysicsSyncSystem)
    world:addSystem(CollisionSystem)
    -- world.events:on("collision_started", function(contact)
    -- end)
    -- world.events:on("collision_ended", function(contact)
    -- end)

    local appleImage = resourceManager:get(self, "fruit_apple")
    local appleAnimation = utils.loadAnimation(appleImage, 32, 32, 0.05)

    self.scoreCounter = self.counters:create("lives", {
        target = 100,
         event = "lives_counter"
    })

    self.events:on("lives_counter", function()
        self.scoreCounter:reset()
        self.lives = self.lives + 1
    end)

    local query = self.mapQuery
    for _, layer in ipairs(levelObjectLayers(query)) do
        if layer.name == "walls" then
            local offsetX = (layer.x or 0) * self.map.tilewidth + (layer.offsetx or 0)
            local offsetY = (layer.y or 0) * self.map.tileheight + (layer.offsety or 0)
            for _, object in ipairs(query:objects(nil, layerFilter(layer))) do
                local entity = WallFactory.create(world, object, offsetX, offsetY)
                if object.name == "leftWall" then
                    self.leftWallEntity = entity
                    self.leftWallHalfWidth = object.width / 2
                    self.leftWallMargin = -16
                end
            end
        elseif layer.name == "objects" then
            for _, object in ipairs(query:objects({ shape = "point" }, layerFilter(layer))) do
                if object.name == "apple" then
                    ItemFactory.createCollectible(world, object.x, object.y, appleImage, appleAnimation)
                elseif object.name == "enemySpawn" then
                    world:addComponent(world:createEntity(), "EnemySpawn", {
                        x = object.x,
                        y = object.y,
                        type = query:property(object, "type"),
                    })
                end
            end
        end
    end

    local image = resourceManager:get(self, "player_idle")
    local animations = {
        idle = utils.loadAnimation(image, 32, 32, 0.1),
        run = utils.loadAnimation(resourceManager:get(self, "player_run"), 32, 32, 0.05),
        jump = utils.loadAnimation(resourceManager:get(self, "player_jump"), 32, 32, 0.1),
        fall = utils.loadAnimation(resourceManager:get(self, "player_fall"), 32, 32, 0.1),
    }

    local player, transform = PlayerFactory.create(world, self.spawn, image, animations)
    world:addSystem(PlayerSystem.new(self.context.inputManager, player, self.context.audioManager))
    self.player = player

    local enemyImage = resourceManager:get(self, "mask_dude_run")
    local enemyAnimations = {
        run = utils.loadAnimation(enemyImage, 32, 32, 0.05),
        fall = utils.loadAnimation(resourceManager:get(self, "mask_dude_fall"), 32, 32, 0.1),
    }
    world:addSystem(EnemySpawnSystem.new(player, enemyImage, enemyAnimations))
    world:addSystem(EnemySystem)

    followWithinMap(assert(self.cameraManager:getActive()), transform.x, transform.y, self.map)
    local camX = select(1, assert(self.cameraManager:getActive()):getPosition())
    self.cameraDistanceTraveled = camX

    self.context.audioManager:playMusic("music", { loop = true })

    self.lives = 3

    world:onCollisionStarted(self.player, function(other, collision)
        if not world:hasComponent(other, "Enemy") then
            return
        end

        local normal = collision.normal
        local relativeVelocity = collision.relativeVelocity

        if not normal or not relativeVelocity then
            return
        end

        local fromAbove = normal.y > 0.5
        local descending = relativeVelocity.y < 0

        if fromAbove and descending then
            -- El jugador aterrizó sobre el enemigo.
            world:removeComponent(other, "Enemy")
            world:destroyEntity(other)

            local body = world:getComponent(self.player, Components.RigidBody).body
            local velocity = world:getComponent(self.player, Components.Velocity)
            local velocityX = body:getLinearVelocity()

            body:setLinearVelocity(velocityX, -220)
            velocity.x, velocity.y = velocityX, -220
            self.context.audioManager:playSound("explosion")
            self.scoreCounter:add(5)
        else
            -- Colisión lateral.
            local body = world:getComponent(self.player, Components.RigidBody).body
            local enemyBody = world:getComponent(other, Components.RigidBody).body
            local velocity = world:getComponent(self.player, Components.Velocity)

            local direction = body:getX() < enemyBody:getX() and -1 or 1
            local _, velocityY = body:getLinearVelocity()
            local knockbackX = direction * 200

            world:addComponent(self.player, "Knockback", {
                speedX = knockbackX,
                remaining = 0.2,
            })

            body:setLinearVelocity(knockbackX, velocityY)
            self.lives = self.lives - 1
            velocity.x, velocity.y = knockbackX, velocityY
        end
    end)

    self.unsubscribeCollectibles = world:onCollisionStarted(
        self.player,
        function(other, collision)
            if not world:hasComponent(other, "Collectible") then
                return
            end

            world:removeComponent(other, "Collectible")
            world:destroyEntity(other)

            self.scoreCounter:add(1)
            self.context.audioManager:playSound("coin")
        end
    )

    local spriteFontSrc = GraphicsUtils.loadQuads(self.context.resourceManager:get(self, "menu_text_white"), 8, 10)

    self.spriteFont = SpriteFont.new({
        image = spriteFontSrc.image,
        quads = spriteFontSrc.quads,
        glyphs = GraphicsUtils.createGlyphMap({
            "a", "b", "c", "d", "e", "f", "g", "h", "i", "j",
            "k", "l", "m", "n", "o", "p", "q", "r", "s", "t",
            "u", "v", "w", "x", "y", "z", " ", " ", " ", " ",
            "0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
            ".", ",", ":", "?", "!", "(", ")", "+", "-",
        }),
        glyphWidth = 8,
        glyphHeight = 10,
        spacing = 0,
        lineHeight = 10,
        fallback = "?",
        uppercase = false
    })
end

function Level:update(dt)
    if self.context.inputManager:isJustPressed("exit") then
        self.context.sceneManager:push("pause")
    end
    self.world:update(dt)

    local body = assert(self.world:getComponent(self.player, Components.RigidBody)).body
    local playerX, playerY = body:getPosition()

    local camera = assert(self.cameraManager:getActive())
    local _, _, width, height = camera:getViewport()
    local zoom = camera:getZoom()
    local halfWidth, halfHeight = width / (2 * zoom), height / (2 * zoom)

    local mapWidth = self.map.width * self.map.tilewidth
    local mapHeight = 240

    local targetX = limitAxis(playerX, mapWidth, halfWidth)
    local targetY = limitAxis(playerY, mapHeight, halfHeight)

    self.cameraDistanceTraveled = math.max(self.cameraDistanceTraveled, targetX)

    camera:setPosition(self.cameraDistanceTraveled, targetY)

    if self.leftWallEntity then
        local leftWallTransform = self.world:getComponent(self.leftWallEntity, Components.Transform)
        local leftWallBody = self.world:getComponent(self.leftWallEntity, Components.RigidBody)
        if leftWallTransform and leftWallBody and leftWallBody.body then
            local leftEdgeX = self.cameraDistanceTraveled - halfWidth
            local lockedX = leftEdgeX + self.leftWallHalfWidth + self.leftWallMargin
            leftWallTransform.x = lockedX
            leftWallBody.body:setPosition(lockedX, leftWallTransform.y)
        end
    end

    self.backgroundIndexAnimation = (self.backgroundIndexAnimation + 4 * dt) % 64
end

function Level:onDestroy()
    self.unsubscribeCollectibles()
    self.cameraManager = nil
    self.context.resourceManager:releaseAll(self)
end

function Level:draw()
    if self.backgroundImage then
        drawStaticBackground(self.backgroundImage, self.context.viewport, self.backgroundIndexAnimation)
    end

    self.pipeline:clear()
    self.tilemapRender:submit(self.pipeline, self.tilemapCull)
    RenderSystem.submit(self.world, self.pipeline)
    self.cameraManager:getActive():draw(function()
        self.pipeline:draw()
        -- PhysicsDebugSystem.draw(self.world)
    end)

    self.spriteFont:draw("score: " .. self.scoreCounter:value(), 0, 0)
    self.spriteFont:draw("live: " .. self.lives, 100, 0)
end

return Level
