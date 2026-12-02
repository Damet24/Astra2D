local Scene = require("engine.scene.scene")
local SceneManager = require("engine.scene.sceneManager")

local trace = {}
local scenes = {}
local loader = {}

function loader:load(sceneId)
	local scene = Scene.new()
	scenes[sceneId] = scene
	function scene:update(dt)
		assert(dt == 0.25)
		table.insert(trace, sceneId .. ":update")
	end
	function scene:draw()
		table.insert(trace, sceneId .. ":draw")
	end
	return scene
end

local function expect(expected)
	local actual = table.concat(trace, ",")
	assert(actual == expected, "expected " .. expected .. ", got " .. actual)
	trace = {}
end

local manager = SceneManager.new(loader)
manager:update(0.25)
manager:draw()
expect("")

manager:push("bottom")
manager:push("middle")
manager:push("top")
assert(#manager.stack == 0)
manager:update(0.25)
assert(#manager.stack == 3)
expect("")

manager:update(0.25)
manager:draw()
expect("top:update,top:draw")

scenes.top.updateBelow = true
scenes.top.drawBelow = true
scenes.middle.drawBelow = true
manager:update(0.25)
manager:draw()
expect("middle:update,top:update,bottom:draw,middle:draw,top:draw")

scenes.middle.updateBelow = true
scenes.middle.drawBelow = false
manager:update(0.25)
manager:draw()
expect("bottom:update,middle:update,top:update,middle:draw,top:draw")

scenes.top.drawBelow = false
manager:update(0.25)
manager:draw()
expect("bottom:update,middle:update,top:update,top:draw")

scenes.top.updateBelow = false
scenes.top.drawBelow = true
scenes.middle.drawBelow = true
manager:update(0.25)
manager:draw()
expect("top:update,bottom:draw,middle:draw,top:draw")

print("scene update and draw tests passed")
