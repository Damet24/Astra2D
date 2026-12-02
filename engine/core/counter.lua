local CounterManager = {}
CounterManager.__index = CounterManager

local Counter = {}
Counter.__index = Counter

local mathType = rawget(math, "type")
local maxInteger = rawget(math, "maxinteger")
local minInteger = rawget(math, "mininteger")

local function validateName(name, description)
	assert(type(name) == "string" and name ~= "", description .. " must be a non-empty string")
end

local function validateNumber(value, description)
	assert(type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge,
		description .. " must be a finite number")
end

function CounterManager.new(events)
	assert(events == nil or (type(events) == "table" and type(events.emit) == "function"),
		"events must have an emit method")
	return setmetatable({ events = events, counters = {} }, CounterManager)
end

function CounterManager:create(name, options)
	validateName(name, "counter name")
	assert(not self.counters[name], "counter already exists: " .. name)
	if options == nil then options = {} end
	assert(type(options) == "table", "counter options must be a table")

	local initial = options.initial
	if initial == nil then initial = 0 end
	validateNumber(initial, "counter initial")
	if options.target ~= nil then validateNumber(options.target, "counter target") end
	if options.event ~= nil then
		validateName(options.event, "counter event")
		assert(options.target ~= nil, "counter event requires a target")
		assert(self.events ~= nil, "counter event requires an event manager")
	end

	local counter = setmetatable({
		name = name,
		initial = initial,
		current = initial,
		target = options.target,
		event = options.event,
		events = self.events,
		armed = true,
		active = true,
	}, Counter)
	self.counters[name] = counter
	return counter
end

function CounterManager:get(name)
	validateName(name, "counter name")
	return self.counters[name]
end

function CounterManager:remove(name)
	local counter = self:get(name)
	if counter then
		counter.active = false
		self.counters[name] = nil
	end
end

function CounterManager:clear()
	for _, counter in pairs(self.counters) do
		counter.active = false
	end
	self.counters = {}
end

function Counter:value()
	return self.current
end

function Counter:set(value)
	validateNumber(value, "counter value")
	local previous = self.current
	self.current = value
	if self.active and self.armed and self.event and previous < self.target and value >= self.target then
		self.armed = false
		self.events:emit(self.event, { name = self.name, value = value, target = self.target })
	end
	return value
end

function Counter:add(amount)
	validateNumber(amount, "counter amount")
	local value
	if mathType and mathType(self.current) == "integer" and mathType(amount) == "integer"
		and ((amount > 0 and self.current > maxInteger - amount)
			or (amount < 0 and self.current < minInteger - amount)) then
		value = self.current + amount * 1.0
	else
		value = self.current + amount
	end
	validateNumber(value, "counter result")
	return self:set(value)
end

function Counter:reset(value)
	if value == nil then value = self.initial end
	validateNumber(value, "counter reset value")
	self.current = value
	self.armed = true
	return value
end

return CounterManager
