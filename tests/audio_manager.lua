local AudioManager = require("engine.audio.audioManager")

local function source()
	local result = {
		playing = false,
		plays = 0,
		pauses = 0,
		stops = 0,
		releases = 0,
		clones = {},
	}
	function result:setLooping(value) self.looping = value end
	function result:setVolume(value) self.volume = value end
	function result:play() self.plays = self.plays + 1; self.playing = true end
	function result:pause() self.pauses = self.pauses + 1; self.playing = false end
	function result:stop() self.stops = self.stops + 1; self.playing = false end
	function result:isPlaying() return self.playing end
	function result:release() self.releases = self.releases + 1 end
	function result:clone()
		local instance = source()
		table.insert(self.clones, instance)
		return instance
	end
	return result
end

local music = source()
local otherMusic = source()
local effect = source()
local resources = {
	items = { music = music, other = otherMusic, effect = effect },
	gets = {},
	releases = {},
}
function resources:get(consumer, id)
	table.insert(self.gets, { consumer = consumer, id = id })
	assert(self.items[id], "missing resource: " .. id)
	return self.items[id]
end
function resources:releaseAll(consumer)
	table.insert(self.releases, consumer)
end

local ok, message = pcall(AudioManager.new)
assert(not ok and tostring(message):find("resourceManager is required", 1, true))
local manager = AudioManager.new({
	resourceManager = resources,
	masterVolume = 0.5,
	musicVolume = 0.4,
	sfxVolume = 0.6,
})
assert(manager:getCurrentMusic() == nil and not manager:isMusicPlaying() and not manager:isMusicPaused())
manager:pauseMusic()
manager:resumeMusic()
manager:stopMusic()
manager:stopSound(999)
assert(not manager:isSoundPlaying(999))

manager:playMusic("music", { loop = true })
assert(resources.gets[1].consumer == manager and resources.gets[1].id == "music")
assert(manager:getCurrentMusic() == "music" and manager:isMusicPlaying() and not manager:isMusicPaused())
assert(music.looping == true and music.volume == 0.5 * 0.4 and music.plays == 1)
manager:playMusic("music", { loop = false })
assert(music.plays == 1 and music.stops == 0 and music.looping == true)
manager:pauseMusic()
manager:pauseMusic()
assert(music.pauses == 1 and manager:isMusicPaused() and not manager:isMusicPlaying())
manager:playMusic("music")
assert(music.plays == 2 and not manager:isMusicPaused() and manager:isMusicPlaying())
manager:resumeMusic()
assert(music.plays == 2)
manager:pauseMusic()
manager:resumeMusic()
assert(music.pauses == 2 and music.plays == 3 and manager:isMusicPlaying())

music.playing = false
assert(not manager:isMusicPlaying() and not manager:isMusicPaused() and manager:getCurrentMusic() == "music")
manager:playMusic("music")
assert(music.plays == 3) -- The same track is not restarted unless it is paused.
ok, message = pcall(function() manager:playMusic("missing") end)
assert(not ok and tostring(message):find("missing resource: missing", 1, true))
assert(manager:getCurrentMusic() == "music" and music.stops == 0)
manager:playMusic("other")
assert(music.stops == 1 and music.releases == 0)
assert(manager:getCurrentMusic() == "other" and manager:isMusicPlaying())
assert(otherMusic.looping == false and otherMusic.volume == 0.5 * 0.4 and otherMusic.plays == 1)
manager:stopMusic()
manager:stopMusic()
assert(otherMusic.stops == 1 and otherMusic.releases == 0 and manager:getCurrentMusic() == nil)
assert(not manager:isMusicPlaying() and not manager:isMusicPaused())

local first = manager:playSound("effect")
local second = manager:playSound("effect")
local firstSource, secondSource = effect.clones[1], effect.clones[2]
assert(first == 1 and second == 2 and firstSource ~= secondSource and firstSource ~= effect)
assert(firstSource.volume == 0.5 * 0.6 and secondSource.volume == 0.5 * 0.6)
assert(firstSource.plays == 1 and secondSource.plays == 1 and effect.plays == 0)
assert(manager:isSoundPlaying(first) and manager:isSoundPlaying(second))
manager:stopSound(first)
manager:stopSound(first)
assert(firstSource.stops == 1 and firstSource.releases == 1 and not manager:isSoundPlaying(first))
assert(manager:isSoundPlaying(second) and effect.releases == 0)
secondSource.playing = false
assert(not manager:isSoundPlaying(second))
manager:update(0.1)
manager:update(0.1)
assert(secondSource.stops == 0 and secondSource.releases == 1 and manager.activeSounds[second] == nil)

local paused = manager:playSound("effect")
local pausedSource = effect.clones[3]
-- There is no public sound-pause method; exercise the stored paused state used by update.
pausedSource:pause()
manager.activeSounds[paused].paused = true
manager:update(1)
assert(not manager:isSoundPlaying(paused) and manager.activeSounds[paused] ~= nil and pausedSource.releases == 0)
local active = manager:playSound("effect")
local activeSource = effect.clones[4]
assert(active > paused and manager:isSoundPlaying(active))
manager:playMusic("music", { loop = true })
manager:shutdown()
assert(manager:getCurrentMusic() == nil and music.stops == 2 and music.releases == 0)
assert(pausedSource.stops == 1 and pausedSource.releases == 1)
assert(activeSource.stops == 1 and activeSource.releases == 1)
assert(next(manager.activeSounds) == nil and not manager:isSoundPlaying(active))
assert(#resources.releases == 1 and resources.releases[1] == manager)
for _, call in ipairs(resources.gets) do
	assert(call.consumer == manager)
end
assert(effect.releases == 0 and otherMusic.releases == 0)

print("audio manager tests passed")
