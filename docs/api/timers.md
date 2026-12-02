# Timers API

Module: `require("engine.core.timer")`. A timer schedules named events on an [EventManager](events.md); it does not call a callback itself. Engine exposes a shared manager as `context.timers`, paired with `context.events`. Each scene constructed with `Scene.new()` has its own `scene.timers` and `scene.events`. See [counters](counters.md) for value-based triggers.

## Construction and manager methods

`TimerManager.new(events)` returns a manager; `events` must provide an `emit` method. Timers have unique, non-empty string names **within their manager**; event names must also be non-empty strings. Invalid arguments and duplicate names raise assertions. Seconds and `dt` must be finite numbers (not NaN or infinity).

| Method | Effect / return |
| --- | --- |
| `timers:after(name, seconds, eventName)` | Create and return a one-shot timer; `seconds >= 0`. A zero duration fires on the next `update`, even with `dt = 0`, not at creation. |
| `timers:every(name, seconds, eventName)` | Create and return a repeating timer; `seconds > 0`. |
| `timers:get(name)` | Return the active timer or `nil`; validates `name`. |
| `timers:update(dt)` | Advance unpaused timers by finite `dt >= 0` seconds and enqueue due events. Returns no values. |
| `timers:clear()` | Cancel all timers and detach their handles. Returns no values; already queued events remain. |

## Timer handle

`timer:pause()` and `timer:resume()` stop and resume accumulation without resetting elapsed time; `timer:cancel()` removes the timer, freeing its name. These methods return no values and do nothing after removal. `timer:remaining()` returns seconds until the next deadline, or `0` when due, cancelled, cleared, or already fired. A one-shot is removed before its event is enqueued. Cancellation or pausing does not retract an event already queued.

Each firing enqueues `eventName` with payload `{ name = timerName }`. Subscribe on the **same** event manager: delivery happens at its next `dispatch()`, not in `update`. Events emitted by listeners wait for a later dispatch.

## Time, limits and lifecycle

- Timers are visited in creation order using a snapshot; timers created during `update` wait until the next update, and removed timers in the snapshot are skipped.
- Repeating timers retain excess elapsed time and can enqueue multiple events in one update. At most **100 events per timer per update** are enqueued; overdue time remains as backlog for later updates, including `update(0)`. `remaining()` is `0` while due. Paused timers retain their elapsed time and backlog.
- Deadlines use a relative tolerance of `duration * 1e-9` for floating-point rounding; a firing just within tolerance may happen slightly early. A non-finite accumulated time, or a repeating period too small to reduce the accumulated backlog at the current precision, raises an assertion.
- Engine updates global timers before dispatching `context.events`, then updates input and scenes. Global timers continue while a scene is covered. Events sent to `context.events` after its dispatch, including from scene updates, wait for the next engine update.
- For each selected `Scene.new()` scene, SceneManager updates its timers, calls `scene:update(dt)`, then dispatches its events, before processing queued transitions. A scene not selected for update (e.g. covered by an overlay with `updateBelow = false`) neither advances its timers nor dispatches its events; its counters can still be changed explicitly. `onExit` alone does not clear them. After `onDestroy` returns, SceneManager clears the scene's timers, counters and events. Engine clears global timers, counters and events on successful `quit`.
- These services are automatic only for scenes using `Scene.new()`; custom scene tables are not automatically equipped or managed. `world.events` is separate and dispatches during `World:update`, not through these timer managers.

## Example

```lua
-- Inside a scene created with Scene.new():
function MyScene:onLoad()
    self.events:on("wave", function(data)
        print("timer fired:", data.name)
    end)
    self.timers:every("waves", 2, "wave")
end

function MyScene:update(dt)
    local timer = self.timers:get("waves")
    if timer then print(timer:remaining()) end
end
```

A timer created in `scene:update` is first advanced on the next selected update. A timer created in `onLoad` is first advanced when that scene is selected for update.
