-- Run from the project root: lua tests/scene_timers.lua
local originalScene = package.loaded["engine.scene.scene"]
local originalTimers = package.loaded["engine.core.timer"]
local originalCounters = package.loaded["engine.core.counter"]
local trace = {}

local TimerManager = {}
TimerManager.__index = TimerManager
function TimerManager.new(events)
	return setmetatable({ events = events, items = {}, clears = 0 }, TimerManager)
end
function TimerManager:after(name, seconds, eventName)
	self.items[name] = { remaining = seconds, eventName = eventName }
end
function TimerManager:every(name, seconds, eventName)
	self.items[name] = { remaining = seconds, interval = seconds, eventName = eventName }
end
function TimerManager:get(name)
	return self.items[name]
end
function TimerManager:update(dt)
	table.insert(trace, self.id .. ":timers")
	for name, timer in pairs(self.items) do
		timer.remaining = timer.remaining - dt
		if timer.remaining <= 0 then
			self.events:emit(timer.eventName)
			if timer.interval then
				timer.remaining = timer.remaining + timer.interval
			else
				self.items[name] = nil
			end
		end
	end
end
function TimerManager:clear()
	self.clears = self.clears + 1
	self.items = {}
end

local CounterManager = {}
CounterManager.__index = CounterManager
function CounterManager.new(events)
	return setmetatable({ events = events, items = {}, clears = 0 }, CounterManager)
end
function CounterManager:create(name)
	self.items[name] = {}
	return self.items[name]
end
function CounterManager:get(name)
	return self.items[name]
end
function CounterManager:clear()
	self.clears = self.clears + 1
	self.items = {}
end

package.loaded["engine.core.timer"] = TimerManager
package.loaded["engine.core.counter"] = CounterManager
package.loaded["engine.scene.scene"] = nil
local Scene = require("engine.scene.scene")
local SceneManager = require("engine.scene.sceneManager")
local EventManager = require("engine.core.events")

local globalEvents = EventManager.new()
local globalCalls = 0
globalEvents:on("global", function() globalCalls = globalCalls + 1 end)
local removedGlobalListener = function() end
globalEvents:on("unused", removedGlobalListener)
globalEvents:off("unused", removedGlobalListener)
globalEvents:emit("global")
local scenes = {}
local manager
local requestPop = false
local TestScene = {}
TestScene.__index = TestScene
setmetatable(TestScene, { __index = Scene })
function TestScene.new(id)
	local scene = setmetatable(Scene.new(), TestScene)
	scenes[id] = scene
	scene.id = id
	scene.timers.id = id
	assert(scene.events ~= globalEvents)
	assert(scene.timers.events == scene.events and scene.counters.events == scene.events)
	scene.timers:after("constructor", 1, "tick")
	scene.counters:create("constructor")
	scene.events:on("tick", function()
		table.insert(trace, id .. ":tick")
		if requestPop and id == "lower" then
			assert(#manager.stack == 2)
			manager:pop()
			assert(#manager.stack == 2)
		end
	end)
	scene.events:on("update", function() table.insert(trace, id .. ":event") end)
	scene.events:on("queued", function() table.insert(trace, id .. ":queued") end)
	return scene
end
function TestScene:onLoad()
	assert(self.timers:get("constructor") and self.counters:get("constructor"))
	self.timers:every("load", 2, "repeat")
	self.counters:create("load")
	table.insert(trace, self.id .. ":load")
end
function TestScene:update()
	table.insert(trace, self.id .. ":update")
	self.events:emit("update")
end
function TestScene:onDestroy()
	assert(self.timers:get("load") and self.counters:get("load"))
	assert(self.timers.clears == 0 and self.counters.clears == 0)
	self.timers:after("destroy", 1, "destroy")
	self.counters:create("destroy")
	local listener = function() error("destroyed scene received an event") end
	self.events:on("destroy", listener)
	self.events:off("destroy", listener)
	self.events:emit("destroy")
	table.insert(trace, self.id .. ":destroy")
end
local loader = {}
function loader:load(id)
	return TestScene.new(id)
end

local function assertTrace(expected)
	assert(table.concat(trace, ",") == expected, table.concat(trace, ","))
	trace = {}
end
local function assertClean(scene)
	assert(scene.timers.clears == 1 and scene.counters.clears == 1)
	for _, name in ipairs({ "constructor", "load", "destroy" }) do
		assert(scene.timers:get(name) == nil and scene.counters:get(name) == nil)
	end
	assert(next(scene.events.events) == nil)
	assert(next(scene.events.eventQueue) == nil)
	assert(next(scene.events.pendingOperations) == nil)
	scene.events:emit("destroy")
	scene.events:dispatch()
end

manager = SceneManager.new(loader)
manager:push("lower")
manager:update(0)
assertTrace("lower:load")
local lower = scenes.lower
manager:push("upper")
manager:update(0)
assertTrace("lower:timers,lower:update,lower:event,upper:load")
local upper = scenes.upper
assert(lower.events ~= upper.events and lower.timers ~= upper.timers and lower.counters ~= upper.counters)
lower.events:emit("queued")
manager:update(0.5)
assertTrace("upper:timers,upper:update,upper:event")
assert(lower.timers:get("constructor").remaining == 1)
assert(#lower.events.eventQueue == 1)
upper.updateBelow = true
manager:update(0.5)
assertTrace("lower:timers,lower:update,lower:queued,lower:event,upper:timers,upper:update,upper:tick,upper:event")
requestPop = true
manager:update(0.5)
assertTrace("lower:timers,lower:update,lower:tick,lower:event,upper:timers,upper:update,upper:event,upper:destroy")
assert(#manager.stack == 1 and manager.stack[1].scene == lower)
assertClean(upper)
requestPop = false

manager:replace("replacement")
manager:update(0)
assertTrace("lower:timers,lower:update,lower:event,replacement:load,lower:destroy")
assertClean(lower)
local replacement = scenes.replacement
assert(replacement.timers:get("load") and replacement.counters:get("load"))
manager:push("clearUpper")
manager:update(0)
trace = {}
local clearUpper = scenes.clearUpper
manager:clear()
manager:update(0)
assertTrace("clearUpper:timers,clearUpper:update,clearUpper:event,clearUpper:destroy,replacement:destroy")
assertClean(clearUpper)
assertClean(replacement)
assert(#manager.stack == 0)

manager:push("oldLower")
manager:push("oldUpper")
manager:update(0)
trace = {}
local oldLower, oldUpper = scenes.oldLower, scenes.oldUpper
manager:clearAndPush("fresh")
manager:update(0)
assertTrace("oldUpper:timers,oldUpper:update,oldUpper:event,fresh:load,oldUpper:destroy,oldLower:destroy")
assertClean(oldUpper)
assertClean(oldLower)
assert(#manager.stack == 1 and manager.stack[1].scene == scenes.fresh)
assert(scenes.fresh.timers:get("constructor") and scenes.fresh.counters:get("constructor"))
assert(#globalEvents.eventQueue == 1 and #globalEvents.pendingOperations == 1)
globalEvents:dispatch()
assert(globalCalls == 1 and #globalEvents.events.unused == 0)

-- Plain tables may have unrelated fields with these names; never touch them.
local plain = {
	timers = { update = function() error("plain timers updated") end, clear = function() error("plain timers cleared") end },
	counters = { clear = function() error("plain counters cleared") end },
	events = { dispatch = function() error("plain events dispatched") end },
	onLoad = function() end, onEnter = function() end, onExit = function() end,
	onDestroy = function() table.insert(trace, "plain:destroy") end,
	update = function() table.insert(trace, "plain:update") end,
}
local plainManager = SceneManager.new({ load = function() return plain end })
plainManager:push("plain")
plainManager:update(0)
plainManager:pop()
plainManager:update(0)
assertTrace("plain:update,plain:destroy")
assert(plain.events.dispatch and plain.timers.clear and plain.counters.clear)

package.loaded["engine.scene.scene"] = originalScene
package.loaded["engine.core.timer"] = originalTimers
package.loaded["engine.core.counter"] = originalCounters

-- Exercise the same integration with the real managers, not just the spies above.
local RealScene = require("engine.scene.scene")
local realTrace = {}
local realCounter
local realLower
local RealLower = {}
RealLower.__index = RealLower
setmetatable(RealLower, { __index = RealScene })
function RealLower:onLoad()
	assert(self.timers:get("once") and self.counters:get("counter") == realCounter)
	self.timers:every("periodic", 2, "repeat")
end
function RealLower:update()
	table.insert(realTrace, "update")
	self.events:emit("update")
end
function RealLower:onDestroy()
	assert(self.timers:get("periodic") and self.counters:get("counter") == realCounter)
	self.events:emit("destroy")
end
local realLoader = {}
function realLoader:load(id)
	local scene = RealScene.new()
	if id == "lower" then
		setmetatable(scene, RealLower)
		realLower = scene
		scene.timers:after("once", 1, "tick")
		realCounter = scene.counters:create("counter")
		scene.events:on("tick", function() table.insert(realTrace, "tick") end)
		scene.events:on("repeat", function() table.insert(realTrace, "repeat") end)
		scene.events:on("update", function() table.insert(realTrace, "event") end)
		scene.events:on("destroy", function() error("destroyed real scene received an event") end)
	end
	return scene
end
local realManager = SceneManager.new(realLoader)
realManager:push("lower")
realManager:update(0)
realManager:push("pause")
realManager:update(0.5)
assert(table.concat(realTrace, ",") == "update,event")
realTrace = {}
realManager:update(2)
assert(#realTrace == 0 and realLower.timers:get("once"))
realManager:pop()
realManager:update(0)
realManager:update(0.5)
assert(table.concat(realTrace, ",") == "update,tick,event")
realTrace = {}
realManager:update(1)
assert(table.concat(realTrace, ",") == "update,repeat,event")
realManager:pop()
realManager:update(0)
assert(#realManager.stack == 0 and realLower.timers:get("periodic") == nil)
local counterExists, counter = pcall(function() return realLower.counters:get("counter") end)
assert(not counterExists or counter == nil)
assert(next(realLower.events.events) == nil and next(realLower.events.eventQueue) == nil)
realLower.events:dispatch()

print("scene timers tests passed")
