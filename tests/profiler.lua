local Profiler = require("engine.core.profiler")
local now = 0
local function clock() return now end
local function close(a, b) assert(math.abs(a - b) < 1e-8, tostring(a) .. " ~= " .. tostring(b)) end

-- Nearest-rank percentiles, rolling replacement, empty and isolated instances.
local a = Profiler.new({ capacity = 100, clock = clock })
local b = Profiler.new({ capacity = 2, clock = clock })
assert(a:stats("test_ms") == nil)
for i = 1, 100 do
    a:beginFrame(i / 1000)
    local started = a:start()
    now = now + i / 1000
    a:finish("test_ms", started)
    a:add("physics.steps", 1)
    a:add("physics.steps", 2)
    a:endFrame()
end
local s = assert(a:stats("test_ms"))
assert(s.count == 100); close(s.mean, 50.5); close(s.p95, 95); close(s.p99, 99); close(s.max, 100)
close(a:stats("physics.steps").mean, 3)
assert(b:stats("test_ms") == nil)
a:beginFrame(0.101); a:add("test_ms", 101); a:endFrame()
s = assert(a:stats("test_ms"))
close(s.mean, 51.5); close(s.p95, 96); close(s.p99, 100); close(s.max, 101)
a:endFrame()
assert(a:stats("test_ms").count == 100)
for i = 1, 3 do b:beginFrame(0); b:add("small", i); b:endFrame() end
s = assert(b:stats("small"))
assert(s.count == 2 and s.mean == 2.5 and s.p95 == 3 and s.p99 == 3)
assert(a:stats("small") == nil and b:stats("physics.steps").mean == 0)
assert(a:report():find("test_ms", 1, true))
local limited = Profiler.new({ capacity = 1, maxMetrics = 6, clock = clock })
limited:beginFrame(0); limited:add("ignored", 1); limited:endFrame()
assert(limited.metricCount == 6 and limited:stats("ignored") == nil)
assert(not pcall(Profiler.new, { capacity = 0 }))
assert(not pcall(Profiler.new, { maxMetrics = 3 }))
local originalCollect = collectgarbage
local memory = 100
collectgarbage = function(op) assert(op == "count"); return memory end
local gc = Profiler.new({ clock = clock })
gc:beginFrame(0); gc:endFrame()
memory = 80; gc:beginFrame(0); gc:endFrame()
collectgarbage = originalCollect
assert(gc:stats("lua.memory_kb").mean == 90 and gc:stats("lua.memory_delta_kb").mean == -20)

-- A real World and the actual systems, with deterministic fake physics and graphics.
local accesses = 0
love = {
    physics = {
        setMeter = function() end,
        newWorld = function()
            return {
                setCallbacks = function(self, first, last) self.first, self.last = first, last end,
                update = function(self) self.steps = (self.steps or 0) + 1; now = now + 0.002 end,
            }
        end,
    },
    graphics = {
        push = function() end, pop = function() end, setColor = function() end,
        getShader = function() return nil end,
        getScissor = function() return 0, 0, 10, 10 end,
        inverseTransformPoint = function(x, y) return x, y end,
        getStats = function() return { drawcalls = 7, texturememory = 42, unknown = 100 } end,
    },
}
local World = require("engine.ecs.world")
local PhysicsSystem = require("engine.ecs.systems.physicsSystem")
local CollisionSystem = require("engine.ecs.systems.collisionSystem")
local TilemapRender = require("engine.tilemap.tilemaprender")
local Pipeline = require("engine.graphics.RenderPipeline")
local Engine = require("engine.engine")
local engine = Engine.new({ initialScene = "test", profiler = { capacity = 5, clock = clock } })
local p = engine.context.profiler
assert(p == engine.profiler)
local world = World.new()
world.profiler = p
world:createEntity(); local removed = world:createEntity(); world:destroyEntity(removed)
world:addSystem(PhysicsSystem); world:addSystem(CollisionSystem)
local received = 0
world.events:on("collision_started", function() received = received + 1 end)
local fixture = {
    isSensor = function() return true end,
    getUserData = function() return 1 end,
    getBody = function() return { getLinearVelocity = function() return 0, 0 end } end,
}
world.physics.first(fixture, fixture, {})
world.physics.last(fixture, fixture)
local layer = { type = "tilelayer", data = setmetatable({}, { __index = function() accesses = accesses + 1; return 0 end }) }
local map = { width = 10, height = 10, tilewidth = 10, tileheight = 10, layers = { layer }, tilesets = {} }
local renderer = TilemapRender.new(map, {})
renderer.profiler = p
local pipeline = Pipeline.new()
renderer:submit(pipeline, true)
local trace = {}
engine.loaded = true
engine.timers = { update = function() trace[#trace + 1] = "timers"; now = now + 0.001 end, clear = function() end }
engine.events = { dispatch = function() trace[#trace + 1] = "events" end, clear = function() end }
engine.inputManager = {
    update = function() trace[#trace + 1] = "input" end,
    reset = function() trace[#trace + 1] = "reset" end,
}
engine.sceneManager = {
    update = function(_, dt) trace[#trace + 1] = "scene"; world:update(dt) end,
    draw = function() trace[#trace + 1] = "draw"; pipeline:draw(); now = now + 0.004 end,
    clear = function() end, processPendingOperations = function() end,
}
engine.audioManager = { update = function() trace[#trace + 1] = "audio" end, shutdown = function() end }
engine.viewport = { beginDraw = function() trace[#trace + 1] = "begin" end, endDraw = function() trace[#trace + 1] = "end" end }
engine:update(3 / 60 + 0.00001)
engine:draw()
assert(table.concat(trace, ",") == "timers,events,input,scene,audio,reset,begin,draw,end")
assert(received == 1 and world.physics.steps == 3 and accesses == 4)
assert(p:stats("engine.draw_ms") == nil, "unfinished frame should not be reported")
engine:quit()
close(p:stats("frame.dt_ms").mean, (3 / 60 + 0.00001) * 1000)
close(p:stats("engine.timers_ms").mean, 1)
close(p:stats("physics.update_ms").mean, 6)
close(p:stats("engine.update_ms").mean, 7)
close(p:stats("engine.draw_ms").mean, 4)
assert(p:stats("world.entities").mean == 1)
assert(p:stats("collision.contacts").mean == 2)
assert(p:stats("physics.steps").mean == 3)
assert(p:stats("tilemap.cells").mean == accesses)
assert(p:stats("graphics.drawcalls").mean == 7 and p:stats("graphics.texturememory").mean == 42)
assert(p:stats("graphics.unknown") == nil and p:stats("lua.memory_kb").mean > 0)

-- Frame reset, uncull/fallback, multiple draws and absence/failure of getStats.
p:beginFrame(0)
renderer:render(false); renderer:render(true)
love.graphics.getStats = nil; p:graphicsStats()
love.graphics.getStats = function() error("unavailable") end; p:graphicsStats()
p:endFrame()
assert(p:stats("tilemap.cells").max == 104)
assert(p:stats("physics.steps").mean == 1.5)
assert(p:stats("graphics.drawcalls").count == 1)
p:beginFrame(0)
local world2 = World.new(); world2.profiler = p
world2:createEntity(); world2:createEntity()
world:update(0); world2:update(0)
renderer:render(false)
love.graphics.getShader = function() return {} end
renderer:render(true)
love.graphics.getShader = function() return nil end
p:endFrame()
assert(p:stats("world.entities").max == 3 and p:stats("tilemap.cells").max == 200)
assert(p:stats("collision.contacts").mean == 2 / 3)

-- A separately configured engine and the default do not share state.
local plain = Engine.new({ initialScene = "test" })
local other = Engine.new({ initialScene = "test", profiler = true })
assert(not plain.profiler and not plain.context.profiler and other.profiler ~= p)
assert(other.profiler:stats("physics.steps") == nil)
trace = {}
plain.loaded = true
plain.timers, plain.events, plain.inputManager = engine.timers, engine.events, engine.inputManager
plain.sceneManager, plain.audioManager, plain.viewport = engine.sceneManager, engine.audioManager, engine.viewport
world.profiler, renderer.profiler = nil, nil
plain:update(0); plain:draw()
assert(table.concat(trace, ",") == "timers,events,input,scene,audio,reset,begin,draw,end")
assert(p:stats("frame.dt_ms").count == 3, "unprofiled engine must not change another profiler")
print("profiler tests passed")
