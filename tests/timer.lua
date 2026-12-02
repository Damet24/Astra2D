local TimerManager = require("engine.core.timer")
local EventManager = require("engine.core.events")

local function newManager()
	local events = EventManager.new()
	return TimerManager.new(events), events
end

local function assertError(callback, message)
	local ok, err = pcall(callback)
	assert(not ok, message or "expected an error")
	return tostring(err)
end

local function assertQueue(events, expected)
	assert(#events.eventQueue == #expected, "unexpected event count: " .. #events.eventQueue .. " ~= " .. #expected)
	for i, item in ipairs(expected) do
		local event = events.eventQueue[i]
		assert(event.name == item[1], "unexpected event name at " .. i)
		assert(type(event.data) == "table" and event.data.name == item[2], "unexpected event payload at " .. i)
		for key in pairs(event.data) do
			assert(key == "name", "unexpected event payload field")
		end
	end
end

-- A one-shot is queued, not dispatched, and a zero-duration timer waits for update.
do
	local manager, events = newManager()
	local received = {}
	events:on("done", function(data) received[#received + 1] = data.name end)
	local timer = manager:after("once", 2, "done")
	assert(manager:get("once") == timer and timer:remaining() == 2)
	manager:update(0.5)
	assert(timer:remaining() == 1.5)
	manager:update(1.5)
	assertQueue(events, { { "done", "once" } })
	assert(#received == 0 and manager:get("once") == nil and timer:remaining() == 0)
	timer:pause()
	timer:resume()
	timer:cancel()
	manager:update(10)
	assertQueue(events, { { "done", "once" } })
	events:dispatch()
	assert(#received == 1 and received[1] == "once")
	assertQueue(events, {})

	local zero = manager:after("zero", 0, "done")
	assert(zero:remaining() == 0 and manager:get("zero") == zero)
	assertQueue(events, {})
	manager:update(0)
	assert(manager:get("zero") == nil and zero:remaining() == 0)
	assertQueue(events, { { "done", "zero" } })
end

-- Paused timers keep their remaining time and emit nothing, even at zero.
do
	local manager, events = newManager()
	local once = manager:after("once", 3, "once-event")
	local zero = manager:after("zero", 0, "zero-event")
	local repeatTimer = manager:every("repeat", 2, "repeat-event")
	zero:pause()
	manager:update(1)
	once:pause()
	once:pause()
	repeatTimer:pause()
	manager:update(100)
	assert(once:remaining() == 2 and zero:remaining() == 0 and repeatTimer:remaining() == 1)
	assertQueue(events, {})
	once:resume()
	once:resume()
	zero:resume()
	repeatTimer:resume()
	manager:update(1)
	assert(once:remaining() == 1 and repeatTimer:remaining() == 2)
	assertQueue(events, { { "zero-event", "zero" }, { "repeat-event", "repeat" } })
	manager:update(1)
	assertQueue(events, { { "zero-event", "zero" }, { "repeat-event", "repeat" }, { "once-event", "once" } })
end

-- Cancel and clear invalidate old handles, not already queued events or reused names.
do
	local manager, events = newManager()
	local old = manager:every("shared", 1, "tick")
	manager:update(1)
	old:cancel()
	old:cancel()
	assert(manager:get("shared") == nil and old:remaining() == 0)
	local replacement = manager:after("shared", 2, "replacement")
	old:pause()
	old:resume()
	old:cancel()
	assert(manager:get("shared") == replacement and replacement:remaining() == 2)
	manager:update(1)
	assert(replacement:remaining() == 1)
	local other = manager:every("other", 1, "other-event")
	manager:clear()
	manager:clear()
	assert(manager:get("shared") == nil and manager:get("other") == nil)
	assert(replacement:remaining() == 0 and other:remaining() == 0)
	local newer = manager:every("other", 1, "new-event")
	other:cancel()
	replacement:resume()
	manager:update(1)
	assert(manager:get("other") == newer)
	assertQueue(events, { { "tick", "shared" }, { "new-event", "other" } })
end

-- Limits apply independently to each timer; backlog survives pause, new dt,
-- and update(0), including a partial interval after the backlog is drained.
do
	local manager, events = newManager()
	local first = manager:every("first", 1, "tick")
	local second = manager:every("second", 2, "tock")
	manager:update(250.5)
	assert(#events.eventQueue == 200 and first:remaining() == 0 and second:remaining() == 0)
	for i = 1, 100 do
		assert(events.eventQueue[i].data.name == "first")
		assert(events.eventQueue[i + 100].data.name == "second")
	end
	first:pause()
	manager:update(0)
	assert(#events.eventQueue == 225 and first:remaining() == 0 and second:remaining() == 1.5)
	first:resume()
	manager:update(0.25)
	assert(#events.eventQueue == 325 and first:remaining() == 0 and second:remaining() == 1.25)
	manager:update(0)
	assert(#events.eventQueue == 375 and first:remaining() == 0.25)
	manager:update(0.25)
	assert(#events.eventQueue == 376 and first:remaining() == 1 and second:remaining() == 1)
	assert(events.eventQueue[376].data.name == "first")
	assert(events.eventQueue[1].data ~= events.eventQueue[2].data, "each event needs its own payload")
end

-- Events are grouped by timer creation order; removal and name reuse do not
-- disturb the order of the surviving timers.
do
	local manager, events = newManager()
	local first = manager:every("first", 1, "event")
	manager:after("middle", 1, "event")
	manager:every("last", 1, "event")
	manager:update(2)
	assertQueue(events, {
		{ "event", "first" }, { "event", "first" }, { "event", "middle" },
		{ "event", "last" }, { "event", "last" },
	})
	events:dispatch()
	first:cancel()
	manager:after("first", 1, "event")
	manager:update(1)
	assertQueue(events, { { "event", "last" }, { "event", "first" } })
end

-- Names are unique within each manager, including while paused or backlogged.
do
	local manager = newManager()
	local other = newManager()
	local timer = manager:every("same", 1, "event")
	timer:pause()
	assertError(function() manager:after("same", 1, "event") end)
	assertError(function() manager:every("same", 1, "event") end)
	assert(other:after("same", 1, "event"))
	timer:resume()
	manager:update(101)
	assertError(function() manager:every("same", 1, "event") end)
	timer:cancel()
	assert(manager:after("same", 0, "event"))
	manager:update(0)
	assert(manager:every("same", 1, "event"))
end

-- Invalid arguments must fail without advancing or altering existing timers.
do
	assertError(function() TimerManager.new(nil) end)
	assertError(function() TimerManager.new({}) end)
	local manager, events = newManager()
	local timer = manager:after("valid", 1, "valid-event")
	local nan = 0 / 0
	local invalidNumbers = { -1, math.huge, -math.huge, nan, "1", false, {} }
	for _, value in ipairs(invalidNumbers) do
		assertError(function() manager:update(value) end, "invalid dt must fail")
		assertError(function() manager:after("invalid", value, "event") end, "invalid duration must fail")
		assertError(function() manager:every("invalid", value, "event") end, "invalid interval must fail")
		assert(timer:remaining() == 1 and manager:get("valid") == timer)
		assert(manager:get("invalid") == nil)
		assertQueue(events, {})
	end
	assertError(function() manager:update(nil) end)
	assertError(function() manager:after("invalid", nil, "event") end)
	assertError(function() manager:every("invalid", 0, "event") end)
	for _, value in ipairs({ "", 1, false, {} }) do
		assertError(function() manager:after(value, 1, "event") end)
		assertError(function() manager:every(value, 1, "event") end)
		assertError(function() manager:after("invalid", 1, value) end)
		assertError(function() manager:every("invalid", 1, value) end)
		assertError(function() manager:get(value) end)
	end
	assertError(function() manager:after(nil, 1, "event") end)
	assertError(function() manager:after("invalid", 1, nil) end)
	assertError(function() manager:get(nil) end)
	assert(timer:remaining() == 1 and manager:get("valid") == timer)
	assertQueue(events, {})
end

-- Decimal deadlines tolerate small rounding errors without firing well early.
do
	local manager, events = newManager()
	local timer = manager:every("fraction", 0.1, "event")
	manager:update(0.3)
	assert(#events.eventQueue == 3 and timer:remaining() == 0.1)
	manager:update(0)
	assert(#events.eventQueue == 3 and timer:remaining() == 0.1)
	manager:update(0.05)
	assert(math.abs(timer:remaining() - 0.05) < 1e-12)
	manager:update(0.05)
	assert(#events.eventQueue == 4 and timer:remaining() == 0.1)

	manager:clear()
	local once = manager:after("once", 0.3, "once-event")
	manager:update(0.1)
	manager:update(0.2)
	assert(manager:get("once") == nil and once:remaining() == 0)
	assert(#events.eventQueue == 5)

	for _, period in ipairs({ 0.0001, 0.1, 10000 }) do
		manager:clear()
		local before = #events.eventQueue
		local scaled = manager:every("scaled", period, "scaled-event")
		manager:update(period * (1 - 2e-9))
		assert(#events.eventQueue == before and scaled:remaining() > 0)
		manager:update(period * 1.5e-9)
		assert(#events.eventQueue == before + 1 and scaled:remaining() == period)
		manager:update(0)
		assert(#events.eventQueue == before + 1)
	end
end

-- Decimal backlog is capped per update and retains the fractional remainder.
do
	local manager, events = newManager()
	local timer = manager:every("decimal", 0.1, "event")
	manager:update(25.05)
	assert(#events.eventQueue == 100 and timer:remaining() == 0)
	manager:update(0)
	assert(#events.eventQueue == 200 and timer:remaining() == 0)
	manager:update(0)
	assert(#events.eventQueue == 250 and math.abs(timer:remaining() - 0.05) < 1e-11)
	manager:update(0.05)
	assert(#events.eventQueue == 251 and math.abs(timer:remaining() - 0.1) < 1e-11)

	manager:clear()
	local exact = manager:every("exact", 0.1, "event")
	manager:update(30)
	manager:update(0)
	manager:update(0)
	assert(#events.eventQueue == 551 and math.abs(exact:remaining() - 0.1) < 1e-10)
	manager:update(0)
	assert(#events.eventQueue == 551)
end

-- Unrepresentable elapsed time and periods that cannot reduce a backlog fail
-- explicitly, without changing that timer or removing its queued events.
do
	local manager, events = newManager()
	local timer = manager:every("overflow", 1e305, "event")
	manager:update(1e308)
	assert(#events.eventQueue == 100 and timer:remaining() == 0)
	local err = assertError(function() manager:update(1e308) end)
	assert(err:find("accumulated time is not finite", 1, true) and err:find("overflow", 1, true))
	assert(#events.eventQueue == 100 and manager:get("overflow") == timer and timer:remaining() == 0)
	manager:update(0)
	assert(#events.eventQueue == 200 and timer:remaining() == 0)

	manager:clear()
	local once = manager:after("large-once", 1.5e308, "event")
	manager:update(1e308)
	local remaining = once:remaining()
	err = assertError(function() manager:update(1e308) end)
	assert(err:find("accumulated time is not finite", 1, true) and err:find("large-once", 1, true))
	assert(#events.eventQueue == 200 and once:remaining() == remaining)
	manager:update(remaining)
	assert(#events.eventQueue == 201 and manager:get("large-once") == nil)

	manager:clear()
	local tiny = manager:every("tiny-period", 1, "event")
	err = assertError(function() manager:update(1e20) end)
	assert(err:find("period too small to progress backlog", 1, true) and err:find("tiny-period", 1, true))
	assert(#events.eventQueue == 201 and manager:get("tiny-period") == tiny and tiny:remaining() == 1)
	manager:update(2)
	assert(#events.eventQueue == 203 and tiny:remaining() == 1)
end

-- A failure on a later timer does not undo earlier events in the same update.
do
	local manager, events = newManager()
	manager:after("first", 1, "event")
	local bad = manager:every("bad", 1, "event")
	local err = assertError(function() manager:update(1e20) end)
	assert(err:find("period too small to progress backlog", 1, true))
	assert(manager:get("first") == nil and manager:get("bad") == bad and bad:remaining() == 1)
	assertQueue(events, { { "event", "first" } })
end

-- Compare many mixed updates and pauses against an integer eighth-second model.
do
	local manager, events = newManager()
	local periods = { 1, 3, 17 }
	local handles, debt = {}, { 0, 0, 0 }
	for i, period in ipairs(periods) do
		handles[i] = manager:every(tostring(i), period / 8, "event")
	end
	local seed = 12345
	for step = 1, 250 do
		seed = (seed * 48271) % 2147483647
		local dt = seed % 200
		local paused = step % 4 == 0
		if paused then handles[2]:pause() else handles[2]:resume() end
		manager:update(dt / 8)
		local expected = {}
		for i, period in ipairs(periods) do
			if i ~= 2 or not paused then
				debt[i] = debt[i] + dt
				local count = math.min(math.floor(debt[i] / period), 100)
				debt[i] = debt[i] - count * period
				for _ = 1, count do
					expected[#expected + 1] = { "event", tostring(i) }
				end
			end
			assert(handles[i]:remaining() == math.max(0, period - debt[i]) / 8)
		end
		assertQueue(events, expected)
		events:dispatch()
	end
end


-- A custom event sink may alter the manager; newly created timers wait until
-- the next update, and removed timers in the snapshot must be skipped.
do
	local manager
	local emitted = {}
	local events = { emit = function(_, eventName, data)
		emitted[#emitted + 1] = eventName .. ":" .. data.name
		if data.name == "first" then
			manager:get("first"):cancel()
			manager:get("second"):cancel()
			manager:after("new", 0, "event")
		end
	end }
	manager = TimerManager.new(events)
	manager:every("first", 1, "event")
	manager:after("second", 1, "event")
	manager:update(10)
	assert(#emitted == 1 and emitted[1] == "event:first")
	assert(manager:get("new") and manager:get("new"):remaining() == 0)
	manager:update(0)
	assert(#emitted == 2 and emitted[2] == "event:new")
end

print("timer tests passed")
