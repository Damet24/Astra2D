local Components = require("engine.ecs.component")
local AnimationSystem = require("engine.ecs.systems.animationSystem")

local function world(entities)
	return {
		query = function(_, names, callback)
			assert(#names == 2 and names[1] == Components.Sprite and names[2] == Components.Animation)
			for id, components in ipairs(entities) do
				if components[names[1]] and components[names[2]] then
					callback(id, components)
				end
			end
		end,
	}
end

local frames = { "one", "two", "three" }
local sprite = { animations = { walk = { frames = frames, frameDuration = 0.25 } } }
local looping = { current = "walk", frame = 1, timer = 0, playing = true, loop = true }
local once = { current = "walk", frame = 1, timer = 0, playing = true, loop = false }
local paused = { current = "walk", frame = 2, timer = 0.125, playing = false, loop = true }
local missing = { current = "missing", frame = 1, timer = 0.125, playing = true, loop = true }
local noAnimations = { current = "walk", frame = 1, timer = 0.125, playing = true, loop = true }
local withoutSprite = { current = "walk", frame = 1, timer = 0, playing = true, loop = true }
local testWorld = world({
	{ Sprite = sprite, Animation = looping },
	{ Sprite = sprite, Animation = once },
	{ Sprite = sprite, Animation = paused },
	{ Sprite = sprite, Animation = missing },
	{ Sprite = {}, Animation = noAnimations },
	{ Animation = withoutSprite },
	{ Sprite = sprite },
})

AnimationSystem.update(testWorld, 0.125)
assert(looping.frame == 1 and looping.timer == 0.125 and looping.playing)
assert(once.frame == 1 and once.timer == 0.125 and once.playing)
assert(paused.frame == 2 and paused.timer == 0.125 and not paused.playing)
assert(missing.frame == 1 and missing.timer == 0.125 and missing.playing)
assert(noAnimations.frame == 1 and noAnimations.timer == 0.125 and noAnimations.playing)
assert(withoutSprite.frame == 1 and withoutSprite.timer == 0)

AnimationSystem.update(testWorld, 0.125)
assert(looping.frame == 2 and looping.timer == 0 and looping.playing)
assert(once.frame == 2 and once.timer == 0 and once.playing)
AnimationSystem.update(testWorld, 0.375)
assert(looping.frame == 3 and looping.timer == 0.125 and looping.playing)
assert(once.frame == 3 and once.timer == 0.125 and once.playing)
AnimationSystem.update(testWorld, 0.125)
assert(looping.frame == 1 and looping.timer == 0 and looping.playing)
assert(once.frame == 3 and once.timer == 0 and not once.playing)
AnimationSystem.update(testWorld, 1.125)
assert(looping.frame == 2 and looping.timer == 0.125 and looping.playing)
assert(once.frame == 3 and once.timer == 0 and not once.playing)
assert(frames[1] == "one" and frames[2] == "two" and frames[3] == "three")

local finishing = { current = "walk", frame = 1, timer = 0, playing = true, loop = false }
AnimationSystem.update(world({ { Sprite = sprite, Animation = finishing } }), 1.125)
assert(finishing.frame == 3 and not finishing.playing and finishing.timer == 0.375)
AnimationSystem.update(world({ { Sprite = sprite, Animation = finishing } }), 1)
assert(finishing.frame == 3 and not finishing.playing and finishing.timer == 0.375)

local function invalidDuration(duration)
	local animation = { current = "walk", frame = 1, timer = 0, playing = true, loop = false }
	local invalidSprite = { animations = { walk = { frames = frames, frameDuration = duration } } }
	local ok, message = pcall(AnimationSystem.update, world({ { Sprite = invalidSprite, Animation = animation } }), 0.25)
	assert(not ok and tostring(message):find("frameDuration must be positive", 1, true))
	assert(animation.frame == 1 and animation.timer == 0 and animation.playing)
end
invalidDuration(nil)
invalidDuration(0)
invalidDuration(-1)
invalidDuration("0.25")

print("animation system tests passed")
