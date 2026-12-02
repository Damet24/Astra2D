local ResourceManager = require("engine.resources.resourceManager")
local GameContext = require("engine.core.gameContext")
local SceneLoader = require("engine.scene.sceneLoader")
local SceneManager = require("engine.scene.sceneManager")
local AudioManager = require("engine.audio.audioManager")
local InputManager = require("engine.input.inputManager")
local loaders = require("engine.resources.loaders.loaders")
local EventManager = require("engine.core.events")
local TimerManager = require("engine.core.timer")
local CounterManager = require("engine.core.counter")

local Engine = {}
Engine.__index = Engine

local function normalizeConfig(config)
    assert(type(config) == "table", "config must be a table")

    local normalized = {}
    for key, value in pairs(config) do
        normalized[key] = value
    end

    local function withDefaults(value, defaults, name)
        if value == nil then
            value = {}
        end
        assert(type(value) == "table", name .. " must be a table")
        local result = {}
        for key, item in pairs(value) do
            result[key] = item
        end
        for key, default in pairs(defaults) do
            if result[key] == nil then
                result[key] = default
            end
        end
        return result
    end

    if normalized.scenesPath == nil then
        normalized.scenesPath = "game.scenes"
    end
    if normalized.resourceDefinitions == nil then
        normalized.resourceDefinitions = {}
    end
    if normalized.resourceLoaders == nil then
        normalized.resourceLoaders = loaders
    end
    if normalized.window ~= nil then
        normalized.window = withDefaults(normalized.window, {
            fullscreen = false,
            resizable = true,
            vsync = true,
        }, "window")
    end
    normalized.rendering = withDefaults(normalized.rendering, {
        width = 1280,
        height = 720,
        pixelPerfect = false,
        backgroundColor = { 0, 0, 0, 1 },
    }, "rendering")
    normalized.audio = withDefaults(normalized.audio, {
        masterVolume = 1.0,
        musicVolume = 1.0,
        sfxVolume = 1.0,
    }, "audio")
    return normalized
end

local function validateConfig(config)
    local function nonemptyString(value, name)
        assert(type(value) == "string" and #value > 0, name .. " must be a non-empty string")
    end

    local function dimension(value, name)
        assert(
            type(value) == "number" and value > 0 and value < math.huge and value == math.floor(value),
            name .. " must be a positive integer"
        )
    end

    local function boolean(value, name)
        assert(type(value) == "boolean", name .. " must be a boolean")
    end

    nonemptyString(config.initialScene, "initialScene")
    nonemptyString(config.scenesPath, "scenesPath")
    assert(type(config.resourceDefinitions) == "table", "resourceDefinitions must be a table")
    assert(type(config.resourceLoaders) == "table", "resourceLoaders must be a table")
    if config.window then
        dimension(config.window.width, "window.width")
        dimension(config.window.height, "window.height")
        boolean(config.window.fullscreen, "window.fullscreen")
        boolean(config.window.resizable, "window.resizable")
        boolean(config.window.vsync, "window.vsync")
    end
    dimension(config.rendering.width, "rendering.width")
    dimension(config.rendering.height, "rendering.height")
    boolean(config.rendering.pixelPerfect, "rendering.pixelPerfect")
    local color = config.rendering.backgroundColor
    assert(type(color) == "table", "rendering.backgroundColor must be an RGB or RGBA array")
    local count = 0
    for index, value in pairs(color) do
        assert(type(index) == "number" and index >= 1 and index <= 4 and index == math.floor(index),
            "rendering.backgroundColor must be an RGB or RGBA array")
        assert(type(value) == "number" and value >= 0 and value <= 1,
            "rendering.backgroundColor components must be between 0 and 1")
        count = count + 1
    end
    assert((count == 3 or count == 4) and color[1] ~= nil and color[2] ~= nil and color[3] ~= nil,
        "rendering.backgroundColor must be an RGB or RGBA array")
    config.rendering.backgroundColor = { color[1], color[2], color[3], color[4] == nil and 1 or color[4] }
end

function Engine.new(config)
    if config == nil then
        config = {}
    end
    config = normalizeConfig(config)
    validateConfig(config)

    local self = setmetatable({}, Engine)

    self.config = config
    self.initialScene = config.initialScene

    self.window = config.window
    self.rendering = config.rendering


    self.resourceManager = ResourceManager.new(config.resourceDefinitions, config.resourceLoaders)

    self.audioManager = AudioManager.new({
        resourceManager = self.resourceManager,
        masterVolume = config.audio.masterVolume,
        musicVolume = config.audio.musicVolume,
        sfxVolume = config.audio.sfxVolume,
    })

    self.context = GameContext.new({
        resourceManager = self.resourceManager,
        audioManager = self.audioManager,
    })

    self.events = EventManager.new()
    self.timers = TimerManager.new(self.events)
    self.counters = CounterManager.new(self.events)
    self.context.events = self.events
    self.context.timers = self.timers
    self.context.counters = self.counters
    if config.profiler then
        local options = config.profiler == true and {} or config.profiler
        self.profiler = require("engine.core.profiler").new(options)
        self.context.profiler = self.profiler
    end

    self.sceneLoader = SceneLoader.new({
        scenesPath = config.scenesPath,
        context = self.context,
    })

    self.sceneManager = SceneManager.new(self.sceneLoader)
    self.context.sceneManager = self.sceneManager

    self.inputManager = InputManager.new(config.inputMaps, self.events)
    self.context.inputManager = self.inputManager

    self.loaded = false
    self.closed = false

    return self
end

function Engine:load()
    assert(not self.loaded, "Engine is already loaded")
    assert(not self.closed, "Engine is already closed")

    if self.window then
        local window = self.window
        assert(
            love.window.setMode(window.width, window.height, {
                fullscreen = window.fullscreen,
                resizable = window.resizable,
                vsync = window.vsync,
            }),
            "Failed to set window mode"
        )
    end

    love.graphics.setBackgroundColor(unpack(self.rendering.backgroundColor))
    self.viewport = require("engine.lib.shove.shove")
    self.viewport.setResolution(self.rendering.width, self.rendering.height, {
        fitMethod = self.rendering.pixelPerfect and "pixel" or "aspect",
    })
    self.context.viewport = self.viewport

    self.sceneManager:push(self.initialScene)
    self.sceneManager:processPendingOperations()

    self.loaded = true

    self:_registerInputCallbacks()
end

function Engine:update(dt)
    if not self.loaded or self.closed then
        return
    end

    local profiler = self.profiler
    if profiler then
        profiler:beginFrame(dt)
        local updateStart = profiler:start()
        local started = profiler:start()
        self.timers:update(dt)
        profiler:finish("engine.timers_ms", started)
        started = profiler:start()
        self.events:dispatch()
        profiler:finish("engine.events_ms", started)
        started = profiler:start()
        self.inputManager:update()
        profiler:finish("engine.input_ms", started)
        started = profiler:start()
        self.sceneManager:update(dt)
        profiler:finish("engine.scenes_ms", started)
        started = profiler:start()
        self.audioManager:update(dt)
        profiler:finish("engine.audio_ms", started)
        started = profiler:start()
        self.inputManager:reset()
        profiler:finish("engine.input_ms", started)
        profiler:finish("engine.update_ms", updateStart)
        return
    end

    self.timers:update(dt)
    self.events:dispatch()
    self.inputManager:update()
    self.sceneManager:update(dt)
    self.audioManager:update(dt)
    self.inputManager:reset()
end

function Engine:draw()
    if not self.loaded or self.closed then
        return
    end

    local profiler = self.profiler
    if profiler then
        local started = profiler:start()
        self.viewport.beginDraw()
        self.sceneManager:draw()
        self.viewport.endDraw()
        profiler:finish("engine.draw_ms", started)
        profiler:graphicsStats()
        return
    end

    self.viewport.beginDraw()
    self.sceneManager:draw()
    self.viewport.endDraw()
end

function Engine:quit()
    if self.closed then
        return
    end

    if self.profiler then self.profiler:endFrame() end
    self.sceneManager:clear()
    self.sceneManager:processPendingOperations()
    self.audioManager:shutdown()
    self.resourceManager:releaseAllResources()
    self.timers:clear()
    self.counters:clear()
    self.events:clear()
    self.closed = true
end

function Engine:keypressed(key)
    self.inputManager:keypressed(key)
end

function Engine:keyreleased(key)
    self.inputManager:keyreleased(key)
end

function Engine:mousepressed(x, y, button, istouch, presses)
    self.inputManager:mousepressed(x, y, button, istouch, presses)
end

function Engine:mousereleased(x, y, button, istouch, presses)
    self.inputManager:mousereleased(x, y, button, istouch, presses)
end

function Engine:mousemoved(x, y, dx, dy, istouch)
    self.inputManager:mousemoved(x, y, dx, dy, istouch)
end

function Engine:gamepadpressed(joystick, button)
    self.inputManager:gamepadpressed(joystick, button)
end

function Engine:gamepadreleased(joystick, button)
    self.inputManager:gamepadreleased(joystick, button)
end

function Engine:gamepadaxis(joystick, axis, value)
    self.inputManager:gamepadaxis(joystick, axis, value)
end

function Engine:joystickadded(joystick)
    self.inputManager:joystickadded(joystick)
end

function Engine:joystickremoved(joystick)
    self.inputManager:joystickremoved(joystick)
end

function Engine:_registerInputCallbacks()
    love.keypressed = function(key)
        self:keypressed(key)
    end

    love.keyreleased = function(key)
        self:keyreleased(key)
    end

    love.mousepressed = function(x, y, button, istouch, presses)
        self:mousepressed(x, y, button, istouch, presses)
    end

    love.mousereleased = function(x, y, button, istouch, presses)
        self:mousereleased(x, y, button, istouch, presses)
    end

    love.mousemoved = function(x, y, dx, dy, istouch)
        self:mousemoved(x, y, dx, dy, istouch)
    end

    love.gamepadpressed = function(joystick, button)
        self:gamepadpressed(joystick, button)
    end

    love.gamepadreleased = function(joystick, button)
        self:gamepadreleased(joystick, button)
    end

    love.gamepadaxis = function(joystick, axis, value)
        self:gamepadaxis(joystick, axis, value)
    end

    love.joystickadded = function(joystick)
        self:joystickadded(joystick)
    end

    love.joystickremoved = function(joystick)
        self:joystickremoved(joystick)
    end
end

return Engine
