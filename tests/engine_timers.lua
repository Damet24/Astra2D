local Engine = require("engine.engine")
local Scene = require("engine.scene.scene")

local engine = Engine.new({ initialScene = "level", inputMaps = {} })
local context = engine.context
assert(context.events == engine.events and context.timers == engine.timers and context.counters == engine.counters)

local trace = {}
local scenes = {}
function engine.sceneLoader:load(name)
    local scene = Scene.new()
    scenes[name] = scene
    function scene:onLoad()
        if name == "level" then
            self.timers:after("level", 1, "level_ready")
            self.counters:create("level_score", { target = 1, event = "level_goal" })
            self.events:on("level_ready", function() trace[#trace + 1] = "level_ready" end)
            self.events:on("level_goal", function() trace[#trace + 1] = "level_goal" end)
        end
    end
    function scene:update()
        trace[#trace + 1] = name .. "_update"
    end
    return scene
end

local globalTimer = context.timers:every("global", 1, "global_tick")
local score = context.counters:create("score", { target = 2, event = "score_goal" })
context.events:on("global_tick", function(data)
    assert(data.name == "global")
    trace[#trace + 1] = "global_tick"
end)
context.events:on("score_goal", function(data)
    assert(data.name == "score" and data.value == 2 and data.target == 2)
    trace[#trace + 1] = "score_goal"
end)
engine:update(1)
assert(globalTimer:remaining() == 1, "engine must not advance before load")
engine.sceneManager:push("level")
engine.sceneManager:processPendingOperations()
engine.loaded = true
local level = scenes.level
assert(level.events ~= context.events and level.timers ~= context.timers and level.counters ~= context.counters)

score:add(2)
level.counters:get("level_score"):add(1)
engine:update(0.5)
assert(table.concat(trace, ",") == "score_goal,level_update,level_goal", "global events must precede scene update and scene events follow it")
trace = {}
assert(globalTimer:remaining() == 0.5 and level.timers:get("level"):remaining() == 0.5)

engine.sceneManager:push("pause")
engine:update(0)
trace = {}
engine:update(0.5)
assert(table.concat(trace, ",") == "global_tick,pause_update", "global timers must advance while the level is covered")
assert(level.timers:get("level"):remaining() == 0.5, "covered scene timer must be paused")
assert(context.counters:get("score"):value() == 2, "global counters must survive scene transitions")
trace = {}
engine.sceneManager:pop()
engine:update(0)
trace = {}
engine:update(0.5)
assert(table.concat(trace, ",") == "level_update,level_ready", "scene timer must resume when uncovered")
assert(level.timers:get("level") == nil)

local pending = context.timers:after("pending", 30, "never")
local retainedScore = score
context.events:emit("never")
engine:quit()
assert(engine.closed and context.timers:get("global") == nil and context.timers:get("pending") == nil)
assert(context.counters:get("score") == nil and pending:remaining() == 0)
assert(level.counters:get("level_score") == nil and next(level.events.events) == nil)
assert(next(context.events.events) == nil and next(context.events.eventQueue) == nil)
retainedScore:reset(0)
retainedScore:add(2)
assert(next(context.events.eventQueue) == nil, "removed counter handles must not emit")
engine:update(10)
assert(context.timers:get("global") == nil)
print("engine timers tests passed")
