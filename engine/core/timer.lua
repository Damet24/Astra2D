local TimerManager = {}
TimerManager.__index = TimerManager

local Timer = {}
Timer.__index = Timer

local MAX_EVENTS_PER_UPDATE = 100
local RELATIVE_TOLERANCE = 1e-9

local function finiteNumber(value)
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function validName(value)
	return type(value) == "string" and value ~= ""
end

local function isDue(timer)
	return timer.elapsed >= timer.duration or timer.duration - timer.elapsed <= timer.tolerance
end

function TimerManager.new(events)
	assert(events ~= nil and type(events.emit) == "function", "events must provide an emit method")
	return setmetatable({ events = events, timers = {} }, TimerManager)
end

local function removeTimer(timer)
	local manager = timer.manager
	if not manager then
		return
	end

	manager.timers[timer.name] = nil
	if timer.previous then
		timer.previous.next = timer.next
	else
		manager.first = timer.next
	end
	if timer.next then
		timer.next.previous = timer.previous
	else
		manager.last = timer.previous
	end
	timer.manager = nil
	timer.previous = nil
	timer.next = nil
end

function Timer:pause()
	if self.manager then
		self.paused = true
	end
end

function Timer:resume()
	if self.manager then
		self.paused = false
	end
end

function Timer:cancel()
	removeTimer(self)
end

function Timer:remaining()
	if not self.manager or isDue(self) then
		return 0
	end
	return self.duration - self.elapsed
end

local function createTimer(manager, name, seconds, eventName, repeating)
	assert(validName(name), "timer name must be a non-empty string")
	assert(validName(eventName), "event name must be a non-empty string")
	assert(finiteNumber(seconds) and (repeating and seconds > 0 or not repeating and seconds >= 0),
		"timer duration must be finite and " .. (repeating and "positive" or "non-negative"))
	assert(not manager.timers[name], "timer name already exists: " .. name)

	local duration = seconds + 0.0
	local timer = setmetatable({
		manager = manager,
		name = name,
		eventName = eventName,
		duration = duration,
		elapsed = 0.0,
		tolerance = duration * RELATIVE_TOLERANCE,
		repeating = repeating,
		paused = false,
	}, Timer)
	manager.timers[name] = timer
	timer.previous = manager.last
	if manager.last then
		manager.last.next = timer
	else
		manager.first = timer
	end
	manager.last = timer
	return timer
end

function TimerManager:after(name, seconds, eventName)
	return createTimer(self, name, seconds, eventName, false)
end

function TimerManager:every(name, seconds, eventName)
	return createTimer(self, name, seconds, eventName, true)
end

function TimerManager:get(name)
	assert(validName(name), "timer name must be a non-empty string")
	return self.timers[name]
end

function TimerManager:clear()
	local timer = self.first
	while timer do
		local nextTimer = timer.next
		timer.manager = nil
		timer.previous = nil
		timer.next = nil
		timer = nextTimer
	end
	self.timers = {}
	self.first = nil
	self.last = nil
end

function TimerManager:update(dt)
	assert(finiteNumber(dt) and dt >= 0, "dt must be a finite non-negative number")
	dt = dt + 0.0

	-- A snapshot prevents removals from skipping timers and defers new timers.
	local ordered = {}
	local current = self.first
	while current do
		ordered[#ordered + 1] = current
		current = current.next
	end
	for _, timer in ipairs(ordered) do
		if timer.manager == self and not timer.paused then
			local elapsed = timer.elapsed + dt
			assert(finiteNumber(elapsed), "timer accumulated time is not finite: " .. timer.name)
			if timer.repeating and elapsed >= timer.duration then
				assert(elapsed - timer.duration < elapsed, "timer period too small to progress backlog: " .. timer.name)
			end
			timer.elapsed = elapsed
			local emitted = 0
			while timer.manager == self and not timer.paused and emitted < MAX_EVENTS_PER_UPDATE and isDue(timer) do
				if timer.repeating then
					local remaining = timer.elapsed - timer.duration
					-- A negative residue here is within the deadline tolerance.
					timer.elapsed = math.max(0, remaining)
				else
					removeTimer(timer)
				end
				emitted = emitted + 1
				self.events:emit(timer.eventName, { name = timer.name })
			end
		end
	end
end

return TimerManager
