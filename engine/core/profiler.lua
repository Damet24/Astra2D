local Profiler = {}
Profiler.__index = Profiler

local counterNames = { "world.entities", "tilemap.cells", "physics.steps", "collision.contacts" }
local graphicsNames = {
    "drawcalls", "drawcallsbatched", "canvasswitches", "texturememory",
    "images", "canvases", "fonts", "shaders",
}

local function defaultClock()
    if love and love.timer and love.timer.getTime then
        return love.timer.getTime()
    end
    return os.clock()
end

function Profiler.new(options)
    options = options or {}
    local capacity = options.capacity or 600
    local maxMetrics = options.maxMetrics or 64
    assert(type(capacity) == "number" and capacity >= 1 and capacity < math.huge and capacity == math.floor(capacity),
        "profiler capacity must be a positive integer")
    assert(type(maxMetrics) == "number" and maxMetrics >= #counterNames and maxMetrics < math.huge
        and maxMetrics == math.floor(maxMetrics), "profiler maxMetrics is too small or invalid")
    assert(options.clock == nil or type(options.clock) == "function", "profiler clock must be a function")
    local self = setmetatable({
        capacity = capacity, maxMetrics = maxMetrics, clock = options.clock or defaultClock,
        metrics = {}, metricCount = 0, frame = nil,
    }, Profiler)
    for _, name in ipairs(counterNames) do
        self:_register(name)
    end
    return self
end

function Profiler:_register(name)
    local metric = self.metrics[name]
    if not metric and self.metricCount < self.maxMetrics then
        metric = { values = {}, count = 0, next = 1 }
        self.metrics[name] = metric
        self.metricCount = self.metricCount + 1
    end
    return metric
end

-- All values recorded during a frame are combined by name; new names are capped.
function Profiler:add(name, value)
    if self.frame and self:_register(name) then
        self.frame[name] = (self.frame[name] or 0) + value
    end
end

function Profiler:set(name, value)
    if self.frame and self:_register(name) then
        self.frame[name] = value
    end
end

function Profiler:start()
    return self.clock()
end

function Profiler:finish(name, started)
    self:add(name, (self.clock() - started) * 1000)
end

function Profiler:beginFrame(dt)
    self:endFrame()
    self.frame = {}
    for _, name in ipairs(counterNames) do self.frame[name] = 0 end
    self:set("frame.dt_ms", dt * 1000)
    local memory = collectgarbage("count")
    self:set("lua.memory_kb", memory)
    if self.lastMemory then self:set("lua.memory_delta_kb", memory - self.lastMemory) end
    self.lastMemory = memory
end

function Profiler:graphicsStats()
    if not self.frame or not love or not love.graphics or not love.graphics.getStats then return end
    local ok, stats = pcall(love.graphics.getStats)
    if not ok or type(stats) ~= "table" then return end
    for _, name in ipairs(graphicsNames) do
        if type(stats[name]) == "number" then self:set("graphics." .. name, stats[name]) end
    end
end

function Profiler:endFrame()
    if not self.frame then return end
    for name, value in pairs(self.frame) do
        local metric = self.metrics[name]
        metric.values[metric.next] = value
        metric.next = metric.next % self.capacity + 1
        metric.count = math.min(metric.count + 1, self.capacity)
    end
    self.frame = nil
end

function Profiler:stats(name)
    local metric = self.metrics[name]
    if not metric or metric.count == 0 then return nil end
    local values, sum = {}, 0
    for i = 1, metric.count do
        local value = metric.values[i]
        values[i] = value
        sum = sum + value
    end
    table.sort(values)
    return {
        count = metric.count, mean = sum / metric.count,
        p95 = values[math.ceil(metric.count * 0.95)],
        p99 = values[math.ceil(metric.count * 0.99)], max = values[metric.count],
    }
end

function Profiler:report()
    local names = {}
    for name, metric in pairs(self.metrics) do
        if metric.count > 0 then names[#names + 1] = name end
    end
    table.sort(names)
    local lines = { "Astra2D profiler (completed frames; times in ms)", "metric | n | mean | p95 | p99 | max" }
    for _, name in ipairs(names) do
        local s = assert(self:stats(name))
        lines[#lines + 1] = string.format("%s | %d | %.3f | %.3f | %.3f | %.3f",
            name, s.count, s.mean, s.p95, s.p99, s.max)
    end
    return table.concat(lines, "\n")
end

return Profiler
