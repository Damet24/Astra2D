local Scene = require("engine.scene.scene")
local SceneManager = require("engine.scene.sceneManager")

local events = {}
local dependencies = { marker = "injected", nested = {} }
local overriddenManager = {}
local manager
local loader = {}

function loader:load(sceneId, passedDependencies)
	assert(passedDependencies ~= dependencies)
	assert(passedDependencies.marker == dependencies.marker and passedDependencies.nested == dependencies.nested)
	assert(passedDependencies.manager == (sceneId == "override" and overriddenManager or manager))
	local scene = Scene.new()
	for _, callback in ipairs({ "onLoad", "onEnter", "onExit", "onDestroy" }) do
		scene[callback] = function()
			table.insert(events, sceneId .. ":" .. callback)
		end
	end
	return scene
end

local function expect(expected)
	local actual = table.concat(events, ",")
	assert(actual == expected, "expected " .. expected .. ", got " .. actual)
	events = {}
end

manager = SceneManager.new(loader)
manager:push("first", dependencies)
manager:push("second", dependencies)
assert(dependencies.manager == nil and #manager.stack == 0)
manager:draw()
assert(#manager.stack == 0 and #events == 0, "draw must not process queued pushes")
manager:update(0)
assert(#manager.stack == 2 and manager.stack[1].id == "first" and manager.stack[2].id == "second")
expect("first:onLoad,first:onEnter,second:onLoad,first:onExit,second:onEnter")

manager:pop()
assert(#manager.stack == 2 and #events == 0, "pop must be deferred")
manager:processPendingOperations()
assert(#manager.stack == 1 and manager.stack[1].id == "first")
expect("second:onExit,second:onDestroy,first:onEnter")
manager:pop()
manager:pop()
assert(#manager.stack == 1)
manager:processPendingOperations()
assert(#manager.stack == 0)
expect("first:onExit,first:onDestroy")

manager:push("old", dependencies)
manager:processPendingOperations()
expect("old:onLoad,old:onEnter")
manager:replace("replacement", dependencies)
assert(#manager.stack == 1 and manager.stack[1].id == "old" and #events == 0)
manager:update(0)
assert(#manager.stack == 1 and manager.stack[1].id == "replacement")
expect("replacement:onLoad,old:onExit,old:onDestroy,replacement:onEnter")

manager = SceneManager.new(loader)
manager:push("lower", dependencies)
manager:push("upper", dependencies)
manager:processPendingOperations()
expect("lower:onLoad,lower:onEnter,upper:onLoad,lower:onExit,upper:onEnter")
manager:clearAndPush("fresh", dependencies)
assert(#manager.stack == 2 and manager.stack[2].id == "upper" and #events == 0)
manager:processPendingOperations()
assert(#manager.stack == 1 and manager.stack[1].id == "fresh")
expect("fresh:onLoad,upper:onExit,lower:onExit,upper:onDestroy,lower:onDestroy,fresh:onEnter")

manager:push("override", { marker = dependencies.marker, nested = dependencies.nested, manager = overriddenManager })
manager:processPendingOperations()
assert(manager.stack[2].id == "override")
expect("override:onLoad,fresh:onExit,override:onEnter")

manager = SceneManager.new(loader)
manager:push("lower", dependencies)
manager:push("upper", dependencies)
manager:processPendingOperations()
expect("lower:onLoad,lower:onEnter,upper:onLoad,lower:onExit,upper:onEnter")
manager.stack[2].scene.updateBelow = true
manager.stack[1].scene.update = function()
	table.insert(events, "lower:update")
	manager:push("duringUpdate", dependencies)
	assert(#manager.stack == 2)
end
manager.stack[2].scene.update = function()
	table.insert(events, "upper:update")
	assert(#manager.stack == 2)
end
manager:update(0)
assert(#manager.stack == 3 and manager.stack[3].id == "duringUpdate")
expect("lower:update,upper:update,duringUpdate:onLoad,upper:onExit,duringUpdate:onEnter")

manager.stack[3].scene.draw = function()
	table.insert(events, "draw")
	manager:push("duringDraw", dependencies)
	assert(#manager.stack == 3)
end
manager:draw()
assert(#manager.stack == 3 and manager.stack[3].id == "duringUpdate")
expect("draw")
manager:processPendingOperations()
assert(#manager.stack == 4 and manager.stack[4].id == "duringDraw")
expect("duringDraw:onLoad,duringUpdate:onExit,duringDraw:onEnter")

local callbackLoader = {}
function callbackLoader:load(sceneId, passedDependencies)
	local scene = loader:load(sceneId, passedDependencies)
	if sceneId == "parent" then
		scene.onEnter = function()
			table.insert(events, "parent:onEnter")
			manager:push("child", dependencies)
		end
	end
	return scene
end
manager = SceneManager.new(callbackLoader)
manager:push("parent", dependencies)
manager:processPendingOperations()
assert(#manager.stack == 1 and manager.stack[1].id == "parent")
expect("parent:onLoad,parent:onEnter")
manager:draw()
assert(#manager.stack == 1 and #events == 0, "draw must not process operations queued by callbacks")
manager:update(0)
assert(#manager.stack == 2 and manager.stack[2].id == "child")
expect("child:onLoad,parent:onExit,child:onEnter")

print("scene manager tests passed")
