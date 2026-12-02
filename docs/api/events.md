# Events

`require("engine.core.events")` implements a queued event manager. Every [world](world.md) creates one at `world.events`; [Engine](engine.md) creates another and exposes it as `context.events`; each scene built with `Scene.new()` has its own `scene.events`. `EventManager.new()` also returns an independent manager. These queues do not forward events to one another. Methods below return no values and do not explicitly validate argument types.

## API

| Method | Parameters and effect |
| --- | --- |
| `on(eventName, callback)` | Appends a listener; it is called as `callback(data)`. Duplicate registrations are allowed. |
| `emit(eventName, data)` | Queues a named event with arbitrary data (including `nil`); it does not invoke listeners immediately. |
| `dispatch()` | Takes the current queue, delivers events in enqueue order and listeners in registration order, then calls `flush()`. Events emitted by listeners wait for a later dispatch. |
| `off(eventName, callback)` | Queues removal of the first matching callback by identity; missing names or callbacks are ignored when flushed. |
| `flush()` | Applies queued removals immediately, in order, without dispatching events. |
| `clear()` | Immediately removes all registered listeners, queued events and pending operations. |

`clear()` cannot cancel the event batch already detached by `dispatch()`. If called by a listener, the current event's already-referenced listener list continues; later events in that batch look up the now-cleared listener table (or any listeners registered since). Events queued before `clear()` and pending removals are discarded.

`off` does not stop a listener during the current dispatch unless the caller explicitly flushes the pending operation. `on` is immediate. Dispatch iterates the live listener list: adding a listener with `on` during a callback may run it in the same dispatch, and calling `flush` after `off` can shift the list and skip a following listener. For predictable delivery, defer registrations and explicit flushing until dispatch finishes. `World:update(dt)` dispatches after all system updates and before deferred entity destruction. Callback errors propagate and interrupt dispatch; the current queue has already been detached and the final `flush()` is not reached. The generic manager provides no automatic unsubscribe; the World collision helpers described below return one.

## Example

```lua
local Events = require("engine.core.events")
local events = Events.new()
local function listener(data) print(data.score) end
events:on("scored", listener)
events:emit("scored", { score = 10 })
events:dispatch()
events:off("scored", listener)
events:flush()
```

`CollisionSystem` emits `collision_started` and `collision_ended` with `entityA`/`entityB`, optional `tagA`/`tagB`, and `sensorA`/`sensorB`. Started events also carry `normalX`/`normalY` (non-sensor contacts only) and both bodies' `velocityAX`/`velocityAY` and `velocityBX`/`velocityBY`; see [physics](physics.md) for the full payload. `World:onCollisionStarted` and `World:onCollisionEnded` wrap these events with entity-scoped callbacks and an unsubscribe function; see [world](world.md). See also [world architecture](../architecture/modules/world.md) and the [ECS guide](../guides/ecs.md).

Engine advances `context.timers` before dispatching `context.events`. For each selected scene built with `Scene.new()`, SceneManager advances `scene.timers` before `scene:update(dt)` and dispatches `scene.events` after it; it clears scene services after `onDestroy`. An unselected scene does not dispatch its queue. Engine clears global services on successful `quit`. [Timers](timers.md) and [counters](counters.md) enqueue events on their associated manager, not on `world.events`.

`InputManager` emits `gamepad_connected` and `gamepad_disconnected` through the engine's manager when it starts or stops tracking a gamepad. Both carry `{ joystick, name }`, where `name` is `joystick:getName()`. The engine dispatches queued events at the start of the next `Engine:update(dt)`, so subscribe with `context.events:on(...)`.
