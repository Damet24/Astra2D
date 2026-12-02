local Scene = require("engine.scene.scene")
local ResourceManager = require("engine.resources.resourceManager")
local GameContext = require("engine.core.gameContext")
local SceneLoader = require("engine.scene.sceneLoader")
local SceneManager = require("engine.scene.sceneManager")

local loads, releases = {}, {}
local resourceManager = ResourceManager.new({
	shared = { type = "test", id = "shared" },
	overlay = { type = "test", id = "overlay" },
}, {
	test = {
		load = function(definition)
			loads[definition.id] = (loads[definition.id] or 0) + 1
			return { id = definition.id }
		end,
		release = function(resource)
			releases[resource.id] = (releases[resource.id] or 0) + 1
		end,
	},
})
local context = GameContext.new({ resourceManager = resourceManager, audioManager = {} })
local moduleNames = { "synthetic_scenes.base", "synthetic_scenes.overlay", "synthetic_scenes.detached" }
local originals = {}

for _, moduleName in ipairs(moduleNames) do
	originals[moduleName] = { loaded = package.loaded[moduleName], preload = package.preload[moduleName] }
	local name = moduleName:match("[^.]+$")
	package.loaded[moduleName] = nil
	package.preload[moduleName] = function()
		return {
			new = function(passedContext)
				local scene = Scene.new()
				scene.context = passedContext
				function scene:onLoad()
					self.shared = self.context.resourceManager:get(self, "shared")
					if name == "overlay" then
						self.overlay = self.context.resourceManager:get(self, "overlay")
					end
				end
				function scene:onDestroy()
					self.context.resourceManager:releaseAll(self)
				end
				return scene
			end,
		}
	end
end

local loader = SceneLoader.new({ scenesPath = "synthetic_scenes", context = context })
local manager = SceneManager.new(loader)
context.sceneManager = manager
assert(context.resourceManager == resourceManager)

local detached = loader:load("detached", { context = {} })
assert(detached.context == context, "the built-in loader must inject its configured context")
detached:onLoad()
manager:push("base")
manager:processPendingOperations()
local base = manager.stack[1].scene
assert(base.context == context and base.shared == detached.shared and loads.shared == 1)
assert(resourceManager.resources.shared.consumers[base] and resourceManager.resources.shared.consumers[detached])

manager:push("overlay")
manager:processPendingOperations()
local overlay = manager.stack[2].scene
assert(overlay.context == context and overlay.shared == base.shared and overlay.overlay.id == "overlay")
assert(loads.shared == 1 and loads.overlay == 1)
assert(resourceManager.resources.shared.consumers[overlay])
manager:pop()
assert(#manager.stack == 2 and not releases.overlay, "queued pop must not release resources yet")
manager:processPendingOperations()
assert(#manager.stack == 1 and manager.stack[1].scene == base)
assert(not resourceManager.resources.shared.consumers[overlay] and not releases.shared)
assert(resourceManager.resources.overlay == nil and releases.overlay == 1)

detached:onDestroy()
assert(not resourceManager.resources.shared.consumers[detached] and not releases.shared)
manager:pop()
manager:processPendingOperations()
assert(#manager.stack == 0 and resourceManager.resources.shared == nil and releases.shared == 1)
assert(next(resourceManager.resources) == nil)

for _, moduleName in ipairs(moduleNames) do
	package.loaded[moduleName] = originals[moduleName].loaded
	package.preload[moduleName] = originals[moduleName].preload
end

print("scene context tests passed")
