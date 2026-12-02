function love.run()
	local fixtureDirectory
	local resources
	local ok, message = xpcall(function()
		local root = assert(os.getenv("ENGINE_TEST_ROOT"), "ENGINE_TEST_ROOT is required")
		package.path = root .. "/?.lua;" .. package.path

		local ResourceManager = require("engine.resources.resourceManager")
		local loaders = require("engine.resources.loaders.loaders")
		local GameContext = require("engine.core.gameContext")
		local Scene = require("engine.scene.scene")
		local SceneLoader = require("engine.scene.sceneLoader")
		local SceneManager = require("engine.scene.sceneManager")

		local directory = ("resource-fixtures-%d-%d"):format(os.time(), love.math.random(1, 1000000000))
		assert(not love.filesystem.getInfo(directory), "fixture directory already exists")
		assert(love.filesystem.createDirectory(directory))
		fixtureDirectory = directory
		local imagePath = fixtureDirectory .. "/image.png"
		local soundPath = fixtureDirectory .. "/sound.wav"

		local imageData = love.image.newImageData(2, 2)
		imageData:setPixel(0, 0, 1, 0, 0, 1)
		local png = imageData:encode("png")
		assert(love.filesystem.write(imagePath, png))
		png:release()
		imageData:release()

		local function littleEndian(value, bytes)
			local result = {}
			for index = 1, bytes do
				result[index] = string.char(value % 256)
				value = math.floor(value / 256)
			end
			return table.concat(result)
		end
		local samples = string.rep("\0", 1600)
		local wav = "RIFF" .. littleEndian(36 + #samples, 4) .. "WAVEfmt "
			.. littleEndian(16, 4) .. littleEndian(1, 2) .. littleEndian(1, 2)
			.. littleEndian(8000, 4) .. littleEndian(16000, 4) .. littleEndian(2, 2)
			.. littleEndian(16, 2) .. "data" .. littleEndian(#samples, 4) .. samples
		assert(love.filesystem.write(soundPath, wav))

		local counts = { image = { load = 0, release = 0 }, font = { load = 0, release = 0 }, sound = { load = 0, release = 0 } }
		local trackedLoaders = {}
		for _, kind in ipairs({ "image", "font", "sound" }) do
			local loader = loaders[kind]
			trackedLoaders[kind] = {
				load = function(definition)
					counts[kind].load = counts[kind].load + 1
					return loader.load(definition)
				end,
				release = function(resource)
					counts[kind].release = counts[kind].release + 1
					loader.release(resource)
				end,
			}
		end

		resources = ResourceManager.new({
			shared = { type = "image", path = imagePath },
			overlayFont = { type = "font", size = 14 },
			effect = { type = "sound", path = soundPath, soundType = "static" },
		}, trackedLoaders)
		local context = GameContext.new({ resourceManager = resources, audioManager = {} })

		for _, name in ipairs({ "base", "overlay" }) do
			package.preload["resource_test_scenes." .. name] = function()
				return {
					new = function(passedContext)
						local scene = Scene.new()
						scene.context = passedContext
						scene.drawBelow = name == "overlay"
						scene.drawCount = 0
						function scene:onLoad()
							self.image = self.context.resourceManager:get(self, "shared")
							if name == "base" then
								self.sound = self.context.resourceManager:get(self, "effect")
							else
								self.font = self.context.resourceManager:get(self, "overlayFont")
							end
						end
						function scene:onDestroy()
							self.context.resourceManager:releaseAll(self)
						end
						function scene:draw()
							self.drawCount = self.drawCount + 1
							love.graphics.draw(self.image, 0, 0)
							if self.font then love.graphics.print("test", self.font, 4, 4) end
						end
						return scene
					end,
				}
			end
		end

		local manager = SceneManager.new(SceneLoader.new({ scenesPath = "resource_test_scenes", context = context }))
		context.sceneManager = manager
		manager:push("base")
		manager:update(0)
		local base = manager.stack[1].scene
		assert(base.context == context and base.image:typeOf("Image"))
		assert(base.image:getWidth() == 2 and base.image:getHeight() == 2)
		assert(base.sound:typeOf("Source") and math.abs(base.sound:getDuration() - 0.1) < 0.001)
		assert(resources:get(base, "shared") == base.image and counts.image.load == 1)
		assert(resources.resources.shared.consumers[base] and resources.resources.effect.consumers[base])
		manager:draw()
		assert(base.drawCount == 1)

		manager:push("overlay")
		manager:update(0)
		local overlay = manager.stack[2].scene
		assert(overlay.context == context and overlay.image == base.image)
		assert(overlay.font:typeOf("Font") and overlay.font:getHeight() > 0)
		assert(counts.image.load == 1 and counts.font.load == 1 and counts.sound.load == 1)
		assert(resources.resources.shared.consumers[base] and resources.resources.shared.consumers[overlay])
		assert(resources.resources.overlayFont.consumers[overlay])
		manager:draw()
		assert(base.drawCount == 2 and overlay.drawCount == 1)
		love.graphics.present()

		manager:pop()
		assert(#manager.stack == 2 and counts.font.release == 0, "pop must be deferred")
		manager:update(0)
		assert(#manager.stack == 1 and manager.stack[1].scene == base)
		assert(resources.resources.overlayFont == nil and counts.font.release == 1)
		assert(not pcall(function() return overlay.font:getHeight() end), "released font is still usable")
		assert(resources.resources.shared.resource == base.image and resources.resources.shared.consumers[base])
		assert(not resources.resources.shared.consumers[overlay] and counts.image.release == 0)
		assert(resources.resources.effect.resource == base.sound and counts.sound.release == 0)
		manager:draw()
		assert(base.drawCount == 3)

		manager:pop()
		manager:update(0)
		assert(#manager.stack == 0 and next(resources.resources) == nil)
		assert(counts.image.release == 1 and counts.font.release == 1 and counts.sound.release == 1)
		assert(not pcall(function() return base.image:getWidth() end), "released image is still usable")
		assert(not pcall(function() return base.sound:getDuration() end), "released sound is still usable")

		local consumer = {}
		local reloaded = resources:get(consumer, "shared")
		assert(reloaded:typeOf("Image") and reloaded ~= base.image and counts.image.load == 2)
		resources:releaseAllResources()
		assert(next(resources.resources) == nil and counts.image.release == 2)
		assert(not pcall(function() return reloaded:getWidth() end), "reloaded image was not released")
	end, debug.traceback)

	local released, releaseMessage = xpcall(function()
		if resources then resources:releaseAllResources() end
	end, debug.traceback)
	local cleaned, cleanupMessage = xpcall(function()
		if fixtureDirectory then
			for _, path in ipairs({ fixtureDirectory .. "/image.png", fixtureDirectory .. "/sound.wav", fixtureDirectory }) do
				if love.filesystem.getInfo(path) then assert(love.filesystem.remove(path), "failed to remove " .. path) end
			end
		end
	end, debug.traceback)
	if not ok then io.stderr:write(message .. "\n") end
	if not released then io.stderr:write(releaseMessage .. "\n") end
	if not cleaned then io.stderr:write(cleanupMessage .. "\n") end
	if ok and released and cleaned then print("LÖVE resource scene integration tests passed") end
	return function() return ok and released and cleaned and 0 or 1 end
end
