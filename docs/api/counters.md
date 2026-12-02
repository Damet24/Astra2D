# Counters API

Module: `require("engine.core.counter")`. A counter stores a finite numeric value and can enqueue an event when it crosses a target upward. Engine exposes a shared manager as `context.counters` using `context.events`; each scene built with `Scene.new()` has independent `scene.counters` using `scene.events`. See [timers](timers.md) for time-based triggers.

## Construction and manager methods

`CounterManager.new(events)` returns a manager. `events` may be `nil` or a table with an `emit` method; an event-enabled counter requires a manager. Counter names must be non-empty strings and unique within the manager. Numeric inputs and results must be finite (not NaN or infinity); invalid inputs and duplicate names raise assertions.

| Method | Effect / return |
| --- | --- |
| `counters:create(name, options)` | Create and return a counter. `options` may be `nil` (defaults to `{}`) or a table. `initial` defaults to `0`; `target` is optional; `event` is an optional non-empty string and requires both `target` and an event manager. |
| `counters:get(name)` | Return the counter or `nil`; validates `name`. |
| `counters:remove(name)` | Remove the counter if present and deactivate its handle; validates `name`. |
| `counters:clear()` | Remove all counters and deactivate their handles. |

`remove` and `clear` return no values and do not remove events already queued.

## Counter handle

| Method | Effect / return |
| --- | --- |
| `counter:value()` | Return the current value. |
| `counter:set(value)` | Set and return a finite value; may enqueue a target event. |
| `counter:add(amount)` | Add a finite amount (including negative or fractional), validate the finite result, and return the new value; may enqueue a target event. Integer overflow is promoted to floating point where supported. |
| `counter:reset(value)` | Set and return `value`, or the original `initial` if omitted or `nil`, and rearm the trigger without emitting. |

When armed and active, `set` or `add` enqueues the configured event **only** when the previous value is strictly below `target` and the new value is at least `target`. Its payload is `{ name = counterName, value = newValue, target = target }`. The trigger disarms after firing; dropping below the target does not rearm it. Call `reset` to rearm, then perform a new upward crossing. Starting or resetting at or above the target does not emit. A target without an event is valid but emits nothing.

A removed or cleared handle can still read, set, add and reset its value, but never emits again; a new counter with the same name is a separate handle. Event delivery is deferred until the associated manager's `dispatch()`, and removing a counter does not retract an event already queued.

## Scope and example

Counters have no automatic per-frame update or pause: their values change only through explicit calls. A covered scene's counters remain available, even though its timers and event dispatch stop when it is not selected for update. SceneManager clears scene services after `onDestroy`; Engine clears global services on successful `quit`. Only scenes built with `Scene.new()` receive automatic scene services. `world.events` is a separate queue; it does not receive counter events unless explicitly wired by game code.

```lua
-- Inside a scene created with Scene.new():
function MyScene:onLoad()
    self.events:on("goal", function(data)
        print(data.name, data.value, data.target)
    end)
    self.score = self.counters:create("score", { initial = 0, target = 10, event = "goal" })
    self.events:on("coin_collected", function()
        self.score:add(1)
    end)
end

-- Call from game logic when a coin is collected:
function MyScene:collectCoin()
    self.events:emit("coin_collected")
end
```

If `coin_collected` causes the counter to cross its target, `goal` is queued during dispatch and is delivered on the next scene dispatch. For a counter shared across scenes, use `context.counters:create(...)` and subscribe with `context.events:on(...)` instead.
