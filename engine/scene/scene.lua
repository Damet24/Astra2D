
local EventManager = require("engine.core.events")
local TimerManager = require("engine.core.timer")
local CounterManager = require("engine.core.counter")

local Scene = {}
Scene.__index = Scene

function Scene.new()
    local events = EventManager.new()
    return setmetatable({
        updateBelow = false,
        drawBelow = false,
        _hasSceneServices = true,
        events = events,
        timers = TimerManager.new(events),
        counters = CounterManager.new(events),
    }, Scene)
end

-- Lifecycle
function Scene:onLoad() end
function Scene:onEnter() end
function Scene:onExit() end
function Scene:onDestroy() end

-- Execution
function Scene:update(dt) end
function Scene:draw() end

return Scene
