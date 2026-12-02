local CounterManager = require("engine.core.counter")
local EventManager = require("engine.core.events")

local function rejects(action, message)
	local ok, err = pcall(action)
	assert(not ok and type(err) == "string", message or "expected an error")
end

-- A threshold is crossed only from below, and only once between resets.
do
	local events = EventManager.new()
	local received = {}
	events:on("reached", function(data) received[#received + 1] = data end)
	local manager = CounterManager.new(events)
	local counter = manager:create("score", { initial = -2, target = 3, event = "reached" })
	assert(manager:get("score") == counter and counter:value() == -2)
	counter:add(4)
	counter:set(2)
	counter:add(0)
	events:dispatch()
	assert(#received == 0)
	counter:add(1)
	assert(counter:value() == 3 and #received == 0, "delivery must be queued")
	counter:set(8)
	events:dispatch()
	assert(#received == 1 and received[1].name == "score")
	assert(received[1].value == 3 and received[1].target == 3)
	counter:set(2)
	counter:set(10)
	counter:add(-20)
	counter:add(50)
	events:dispatch()
	assert(#received == 1, "falling below the target must not rearm")

	counter:reset()
	assert(counter:value() == -2)
	counter:set(7)
	events:dispatch()
	assert(#received == 2 and received[2].value == 7 and received[2].target == 3)

	counter:reset(3)
	counter:add(1)
	events:dispatch()
	assert(#received == 2, "reset and starting at target must not emit")
	counter:set(2)
	counter:set(3)
	events:dispatch()
	assert(#received == 3 and received[3].value == 3)

	counter:reset(100)
	events:dispatch()
	assert(#received == 3, "reset above target must not emit")
	counter:set(-1)
	counter:set(4)
	events:dispatch()
	assert(#received == 4 and received[4].value == 4)
end

-- Defaults, zero and negative thresholds, and counters without events.
do
	local events = EventManager.new()
	local received = {}
	events:on("zero", function(data) received[#received + 1] = data end)
	local manager = CounterManager.new(events)
	local default = manager:create("default")
	assert(default:value() == 0)
	default:add(-5)
	default:reset()
	assert(default:value() == 0)
	local plain = manager:create("plain", { initial = 2, target = 0 })
	plain:set(-1)
	plain:add(1)
	assert(plain:value() == 0)
	local zero = manager:create("zero", { initial = -1, target = 0, event = "zero" })
	zero:add(1)
	events:dispatch()
	assert(#received == 1 and received[1].value == 0 and received[1].target == 0)
	local negative = manager:create("negative", { initial = -4, target = -3, event = "zero" })
	negative:add(1)
	events:dispatch()
	assert(#received == 2 and received[2].name == "negative" and received[2].target == -3)
	local above = manager:create("above", { initial = 10, target = 3, event = "zero" })
	above:set(11)
	events:dispatch()
	assert(#received == 2)
	above:set(2)
	above:set(3)
	events:dispatch()
	assert(#received == 3 and received[3].name == "above")
	assert(CounterManager.new():create("no events"):value() == 0)
end

-- Removed and cleared handles cannot emit, including after reuse of the name.
do
	local events = EventManager.new()
	local received = {}
	events:on("done", function(data) received[#received + 1] = data end)
	local manager = CounterManager.new(events)
	local old = manager:create("same", { target = 1, event = "done" })
	old:add(1)
	manager:remove("same")
	assert(manager:get("same") == nil)
	manager:remove("same")
	assert(manager:get("same") == nil)
	local replacement = manager:create("same", { target = 1, event = "done" })
	old:reset()
	old:add(1)
	assert(old:value() == 1 and replacement:value() == 0)
	events:dispatch()
	assert(#received == 1, "events queued before removal remain queued")
	replacement:add(1)
	local other = manager:create("other", { initial = -1, target = 0, event = "done" })
	manager:clear()
	manager:clear()
	assert(manager:get("same") == nil and manager:get("other") == nil)
	manager:remove("same")
	manager:remove("other")
	replacement:reset()
	replacement:set(1)
	other:reset()
	other:add(1)
	events:dispatch()
	assert(#received == 2 and received[2].name == "same", "clear must not cancel queued events")
	local fresh = manager:create("other", { initial = -1, target = 0, event = "done" })
	fresh:add(1)
	events:dispatch()
	assert(#received == 3 and received[3].name == "other")
end

-- Managers and their handles are independent even when names or events are shared.
do
	local events = EventManager.new()
	local received = {}
	events:on("done", function(data) received[#received + 1] = data end)
	local first = CounterManager.new(events)
	local second = CounterManager.new(events)
	local a = first:create("shared", { target = 1, event = "done" })
	local b = second:create("shared", { target = 2, event = "done" })
	a:add(1)
	first:clear()
	b:add(1)
	assert(a:value() == 1 and b:value() == 1)
	b:add(1)
	events:dispatch()
	assert(#received == 2 and received[1].target == 1 and received[2].target == 2)
	assert(second:get("shared") == b)
end

-- A listener can enqueue another crossing; dispatch delivers it in the next batch.
do
	local events = EventManager.new()
	local manager = CounterManager.new(events)
	local counter = manager:create("batch", { target = 1, event = "done" })
	local calls = 0
	events:on("done", function(data)
		calls = calls + 1
		assert(data.name == "batch" and data.value == 1 and data.target == 1)
		if calls == 1 then
			counter:reset()
			counter:add(1)
		end
	end)
	counter:add(1)
	assert(calls == 0)
	events:dispatch()
	assert(calls == 1)
	events:dispatch()
	assert(calls == 2)
end

-- Invalid inputs and arithmetic overflow must not corrupt existing counters.
do
	local events = EventManager.new()
	local manager = CounterManager.new(events)
	local counter = manager:create("valid", { initial = 7, target = 8, event = "done" })
	rejects(function() CounterManager.new(false) end)
	rejects(function() CounterManager.new({ emit = true }) end)
	rejects(function() CounterManager.new():create("event", { target = 1, event = "done" }) end)
	rejects(function() manager:create("valid") end)
	rejects(function() manager:create("bad", false) end)
	rejects(function() manager:create("bad", { event = "done" }) end)
	rejects(function() manager:create("bad", { target = 1, event = "" }) end)
	rejects(function() manager:create("bad", { target = 1, event = 42 }) end)
	for _, name in ipairs({ "", 42, false, {} }) do
		local invalid = name
		rejects(function() manager:create(invalid) end)
		rejects(function() manager:get(invalid) end)
		rejects(function() manager:remove(invalid) end)
	end
	rejects(function() manager:create(nil) end)
	rejects(function() manager:get(nil) end)
	rejects(function() manager:remove(nil) end)
	assert(manager:get("missing") == nil)
	manager:remove("missing")
	manager:remove("missing")
	assert(manager:get("missing") == nil and manager:get("valid") == counter)
	for _, number in ipairs({ false, "1", {}, 0 / 0, math.huge, -math.huge }) do
		local invalid = number
		rejects(function() manager:create("bad", { initial = invalid }) end)
		rejects(function() manager:create("bad", { target = invalid }) end)
		rejects(function() counter:add(invalid) end)
		rejects(function() counter:set(invalid) end)
		rejects(function() counter:reset(invalid) end)
		assert(counter:value() == 7 and #events.eventQueue == 0)
	end
	rejects(function() counter:add(nil) end)
	rejects(function() counter:set(nil) end)
	local large = manager:create("large", { initial = 1e308, target = 1.5e308, event = "done" })
	rejects(function() large:add(1e308) end)
	assert(large:value() == 1e308 and #events.eventQueue == 0)
	large:set(-1e308)
	rejects(function() large:add(-1e308) end)
	assert(large:value() == -1e308 and #events.eventQueue == 0)
	counter:add(1)
	assert(#events.eventQueue == 1, "invalid operations must not consume the crossing")

	local mathType = rawget(math, "type")
	local maxInteger = rawget(math, "maxinteger")
	local minInteger = rawget(math, "mininteger")
	if mathType and maxInteger and minInteger then
		local max = manager:create("max", { initial = maxInteger })
		local min = manager:create("min", { initial = minInteger })
		max:add(1)
		min:add(-1)
		assert(mathType(max:value()) == "float" and max:value() > maxInteger)
		assert(mathType(min:value()) == "float" and min:value() <= minInteger,
			"integer overflow must not wrap; floating-point rounding is allowed")
		local boundary = manager:create("boundary", {
			initial = maxInteger, target = maxInteger * 1.0, event = "done",
		})
		boundary:add(1)
		assert(#events.eventQueue == 2 and events.eventQueue[2].data.name == "boundary")
	end
end

print("counter tests passed")
