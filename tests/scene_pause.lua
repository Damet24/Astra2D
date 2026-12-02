local Scene = require("engine.scene.scene")
local SceneManager = require("engine.scene.sceneManager")
local InputManager = require("engine.input.inputManager")

local input = InputManager.new({ toggle = { keys = { "escape" } } })
local trace = {}
local updates = { base = 0, pause = 0 }
local manager
local loader = {}

function loader:load(sceneId)
	local scene = Scene.new()
	if sceneId == "pause" then scene.drawBelow = true end
	function scene:update()
		updates[sceneId] = updates[sceneId] + 1
		if input:isJustPressed("toggle") then
			if sceneId == "base" then
				manager:push("pause")
				assert(#manager.stack == 1, "push during update must be deferred")
			else
				manager:pop()
				assert(#manager.stack == 2, "pop during update must be deferred")
			end
		end
	end
	function scene:draw()
		table.insert(trace, sceneId)
	end
	return scene
end

local function frame()
	input:update()
	manager:update(1 / 60)
	input:reset()
end

local function expectDraw(expected)
	trace = {}
	manager:draw()
	local actual = table.concat(trace, ",")
	assert(actual == expected, "expected " .. expected .. ", got " .. actual)
end

manager = SceneManager.new(loader)
manager:push("base")
manager:processPendingOperations()
expectDraw("base")

input:keypressed("escape")
frame()
assert(#manager.stack == 2 and manager.stack[2].id == "pause")
assert(updates.base == 1 and updates.pause == 0)
expectDraw("base,pause")

input:keypressed("escape")
frame()
assert(#manager.stack == 2 and updates.base == 1 and updates.pause == 1,
	"a held key must not resume or update the covered scene")
input:keyreleased("escape")
frame()
assert(#manager.stack == 2 and updates.base == 1 and updates.pause == 2)

input:keypressed("escape")
frame()
assert(#manager.stack == 1 and manager.stack[1].id == "base")
assert(updates.base == 1 and updates.pause == 3, "resuming must not update the base in the same frame")
expectDraw("base")
frame()
assert(updates.base == 2 and #manager.stack == 1, "the base must resume without reusing the held key")

input:keyreleased("escape")
frame()
input:keypressed("escape")
frame()
assert(#manager.stack == 2 and manager.stack[2].id == "pause")
assert(updates.base == 4 and updates.pause == 3)
expectDraw("base,pause")

print("scene pause tests passed")
