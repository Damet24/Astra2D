love = {
    graphics = { setBackgroundColor = function(r, g, b, a)
        assert(r == 0 and g == 0 and b == 0 and a == 1)
    end },
}

local viewport = { setResolution = function(width, height, options)
    assert(width == 320 and height == 240 and options.fitMethod == "aspect")
end }
package.loaded["engine.lib.shove.shove"] = viewport

local Scene = require("engine.scene.scene")
local trace = {}
local loadedScene
package.preload["engine_test_scenes.level"] = function()
    return {
        new = function(context)
            local scene = Scene.new()
            loadedScene = scene
            scene.context = context
            assert(context.viewport == viewport and context.events and context.timers and context.counters)
            assert(scene.events ~= context.events and scene.timers ~= context.timers)
            function scene:onLoad()
                trace[#trace + 1] = "load"
                self.timers:after("local", 0.5, "local_ready")
                self.events:on("local_ready", function(data)
                    assert(data.name == "local")
                    trace[#trace + 1] = "local_event"
                end)
                context.timers:after("global", 0.5, "global_ready")
                context.events:on("global_ready", function(data)
                    assert(data.name == "global")
                    trace[#trace + 1] = "global_event"
                end)
            end
            function scene:onEnter() trace[#trace + 1] = "enter" end
            function scene:update() trace[#trace + 1] = "update" end
            function scene:onDestroy() trace[#trace + 1] = "destroy" end
            return scene
        end,
    }
end

local Engine = require("engine.engine")
local engine = Engine.new({
    initialScene = "level",
    scenesPath = "engine_test_scenes",
    inputMaps = {},
    rendering = { width = 320, height = 240 },
})
engine:load()
assert(engine.loaded and loadedScene and engine.sceneManager.stack[1].scene == loadedScene)
assert(loadedScene.context == engine.context and type(love.keypressed) == "function")
assert(table.concat(trace, ",") == "load,enter")
engine:update(0.5)
assert(table.concat(trace, ",") == "load,enter,global_event,update,local_event")
engine:quit()
assert(table.concat(trace, ",") == "load,enter,global_event,update,local_event,destroy")
assert(loadedScene.timers:get("local") == nil and engine.timers:get("global") == nil)
assert(next(loadedScene.events.events) == nil and next(engine.events.events) == nil)
print("engine load tests passed")
