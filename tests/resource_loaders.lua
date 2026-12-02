local loaders = require("engine.resources.loaders.loaders")
local ResourceManager = require("engine.resources.resourceManager")

assert(loaders.image == require("engine.resources.loaders.imageLoader"))
assert(loaders.sound == require("engine.resources.loaders.audioLoader"))
assert(loaders.font == require("engine.resources.loaders.fontLoader"))

local created = {}
local function newResource(kind, value, soundType)
	if value == "backend-error" or value == 999 then
		error("mock " .. kind .. " load failed")
	end
	local resource = { kind = kind, value = value, soundType = soundType, releases = 0 }
	function resource:release()
		self.releases = self.releases + 1
	end
	created[#created + 1] = resource
	return resource
end

love = {
	graphics = {
		newImage = function(path) return newResource("image", path) end,
		newFont = function(size) return newResource("font", size) end,
	},
	audio = {
		newSource = function(path, soundType) return newResource("sound", path, soundType) end,
	},
}

local function expectError(action, expected)
	local before = #created
	local ok, message = pcall(action)
	assert(not ok and tostring(message):find(expected, 1, true), tostring(message))
	assert(#created == before, "failed loads must not create resources")
end

-- Exercise each registered loader directly, including both audio modes.
local image = loaders.image.load({ path = "fixtures/image.png" })
local font = loaders.font.load({ size = 18 })
local sound = loaders.sound.load({ path = "fixtures/sound.wav", soundType = "static" })
local music = loaders.sound.load({ path = "fixtures/music.ogg", soundType = "stream" })
assert(image.kind == "image" and image.value == "fixtures/image.png")
assert(font.kind == "font" and font.value == 18)
assert(sound.kind == "sound" and sound.value == "fixtures/sound.wav" and sound.soundType == "static")
assert(music.kind == "sound" and music.value == "fixtures/music.ogg" and music.soundType == "stream")
loaders.image.release(image)
loaders.font.release(font)
loaders.sound.release(sound)
loaders.sound.release(music)
assert(image.releases == 1 and font.releases == 1 and sound.releases == 1 and music.releases == 1)

for _, definition in ipairs({ {}, { path = false }, { path = 123 } }) do
	expectError(function() loaders.image.load(definition) end, "image path is required")
	expectError(function() loaders.sound.load(definition) end, "audio path is required")
end
for _, definition in ipairs({ {}, { size = false }, { size = "18" } }) do
	expectError(function() loaders.font.load(definition) end, "font size is required")
end
for _, definition in ipairs({ { path = "sound.wav" }, { path = "sound.wav", soundType = "invalid" },
	{ path = "sound.wav", soundType = false } }) do
	expectError(function() loaders.sound.load(definition) end, "soundType must be 'static' or 'stream'")
end
expectError(function() loaders.image.load({ path = "backend-error" }) end, "mock image load failed")
expectError(function() loaders.sound.load({ path = "backend-error", soundType = "static" }) end, "mock sound load failed")
expectError(function() loaders.font.load({ size = 999 }) end, "mock font load failed")

-- The real manager must reuse loaded objects and release each after its last consumer.
local definitions = {
	image = { type = "image", path = "fixtures/shared.png" },
	font = { type = "font", size = 12 },
	sound = { type = "sound", path = "fixtures/effect.wav", soundType = "static" },
	music = { type = "sound", path = "fixtures/track.ogg", soundType = "stream" },
	bad = { type = "image", path = "backend-error" },
	unknown = { type = "missing" },
}
local manager = ResourceManager.new(definitions, loaders)
local first, second = {}, {}
local before = #created
local shared = manager:get(first, "image")
assert(manager:get(first, "image") == shared and manager:get(second, "image") == shared)
local managedFont = manager:get(first, "font")
local managedSound = manager:get(first, "sound")
local managedMusic = manager:get(second, "music")
assert(#created == before + 4)
assert(shared.value == "fixtures/shared.png" and managedFont.value == 12)
assert(managedSound.soundType == "static" and managedMusic.soundType == "stream")
manager:releaseAll(first)
assert(shared.releases == 0 and manager.resources.image.resource == shared)
assert(managedFont.releases == 1 and managedSound.releases == 1 and managedMusic.releases == 0)
manager:release(second, "image")
assert(shared.releases == 1 and manager.resources.image == nil)
manager:releaseAllResources()
assert(managedMusic.releases == 1 and next(manager.resources) == nil)

expectError(function() manager:get(first, "bad") end, "mock image load failed")
assert(manager.resources.bad == nil)
expectError(function() manager:get(first, "unknown") end, "No loader registered")
assert(manager.resources.unknown == nil)
expectError(function() manager:get(first, "absent") end, "Resource 'absent' is not defined")
assert(next(manager.resources) == nil)

print("resource loader tests passed")
