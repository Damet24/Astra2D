# Measuring performance

Astra2D's profiler is optional, disabled by default, and has no dependencies. In the game in this repository, enable it from the terminal without editing source files:

```sh
ASTRA_PROFILE=1 love .
# To save the reports:
ASTRA_PROFILE=1 love . > profile.txt 2>&1
```

Play the level normally. A report is printed to stdout approximately every 10 seconds of accumulated `dt`, and another on normal exit. The periodic report contains completed frames: the current frame closes when the next `update` begins; the final frame is included on exit. An abrupt termination will not produce a final report. The profiler is disabled when the variable is absent or has any value other than `1`.

## Interpretation

Each row gives the sample count, mean, p95, p99, and maximum. Percentiles use the nearest-rank method (`ceil(n * percentile)`), without interpolation. By default, up to 600 recent samples are retained **per metric**, overwriting the oldest. Metrics without activity can retain old samples, while the four counters are recorded as zero each frame. With few samples, high percentiles are not very representative.

- `frame.dt_ms`: `dt` passed to `Engine:update`, in milliseconds. It includes waiting between frames (for example, VSync), not just CPU work.
- `engine.update_ms`, `engine.draw_ms`: elapsed time inside those calls. In LÖVE, `love.timer.getTime` is used (elapsed clock, not process CPU time); without LÖVE, `os.clock` is used. These times can include scheduling, waits, and GC pauses. `draw` measures CPU-side preparation/submission, **not** GPU execution time or subsequent presentation.
- `engine.timers_ms`, `engine.events_ms`, `engine.input_ms` (update + reset), `engine.scenes_ms`, and `engine.audio_ms`: costs measured during update. `world.update_ms`, `world.systems_ms`, `world.events_ms`, `world.flush_ms`, `physics.update_ms`, `collision.update_ms`, and `tilemap.render_ms` detail connected worlds and renderers. Timings are nested and should not be added as if they were independent. Multiple calls in one frame are summed; if a subsystem is not called, no timing sample is created for it.
- `world.entities`: sum of live entities after `flushDestroy` for each `World:update` call; multiple updates of the same world are counted multiple times. `physics.steps`: fixed steps executed; `collision.contacts`: start and end events taken from the queue (not active contacts or unique pairs). `tilemap.cells`: cells traversed, including empty ones, summed per layer and call, after culling or its fallback. The counter is calculated per rectangle, without per-cell instrumentation.
- `lua.memory_kb`: Lua-managed memory according to `collectgarbage("count")` at the start of update; `lua.memory_delta_kb` is the difference from the previous sample. A drop may coincide with collection, but the delta also includes allocations and does not identify cycles or measure GC time. No collection is forced; this excludes some native and GPU memory.
- `graphics.*`: numeric fields available from `love.graphics.getStats` at the end of the engine's draw: `drawcalls`, `drawcallsbatched`, `canvasswitches`, `texturememory` (bytes), `images`, `canvases`, `fonts`, and `shaders`. Their availability and meaning depend on the LÖVE version and its per-frame state/reset; missing fields or a failed call are omitted, not zeroed. These are not GPU timing measurements.

Instrumentation adds clock calls, accounting, memory reads, `getStats`, and, when reporting, sorting and console output; it can affect results and cause pauses. Entities are traversed only when profiling is enabled. If there are multiple `draw` calls before the next `update`, times and cells are summed and the latest graphics statistics are retained; without `draw` there is no draw sample. Multiple updates without drawing record frames without draw samples.

## Other games, worlds, and renderers

To enable it in another engine configuration:

```lua
local engine = Engine.new({
    initialScene = "mainMenu",
    profiler = { capacity = 600, maxMetrics = 64 }, -- or profiler = true
})
-- In a scene, after creating each object:
world.profiler = context.profiler
renderer.profiler = context.profiler -- TilemapRender
-- At any time, for example from a debugging console:
if context.profiler then print(context.profiler:report()) end
```

The `game/scenes/levels/level.lua` scene already connects both objects. A programmatic report includes only completed frames; `Engine:quit()` closes the pending frame. To use the profiler without `Engine`, create one with `require("engine.core.profiler").new()` and call `beginFrame(dt)` before update/draw and `endFrame()` afterward. `beginFrame` also automatically closes the previous frame. `stats(name)` returns `{ count, mean, p95, p99, max }`, or `nil` without samples, and `report()` returns text. For custom instrumentation, within those boundaries use `start()`/`finish(name, start)` to sum milliseconds, `add(name, value)` to accumulate, and `set(name, value)` to replace a value. Use stable, unique names: `maxMetrics` also limits the number of registered names (64 by default; the four counters reserve their names); new names are ignored once the limit is reached. Do not reuse built-in names with different units. You can inject a `clock = function() ... end` returning seconds for tests.

## Compare before and after

1. On the same machine, LÖVE version, resolution, VSync, and configuration, capture a report from the previous code. Keep the scenario reproducible: same level, position, actions, and duration; allow initial loading and warmup to finish.
2. Save the report, apply the change, and repeat under the same conditions with the profiler enabled in both cases. Compare `n`, mean, p95/p99, and maximum for `frame.dt_ms`, `engine.update_ms`, and `engine.draw_ms`, along with relevant subsystems and counters (for example, `tilemap.cells` when comparing culling). A 600-sample window corresponds to about 10 s only at 60 FPS; for longer sessions, configure a larger capacity or collect multiple reports.
3. Repeat several times and also verify with the profiler disabled. Do not attribute a high `draw_ms` to the GPU or mistake a Vync limit for CPU cost; use external tools for GPU, native memory, and precise GC measurements. Compare only reports with similar workloads and sample sizes.

In this repository's game, compare culling in the same version by running `ASTRA_PROFILE=1 ASTRA_TILEMAP_CULL=0 love .` to disable it and `ASTRA_PROFILE=1 love .` to enable it. Repeat the same route and compare `tilemap.cells` and `tilemap.render_ms`.

To compare culling variants without LÖVE, run `luajit examples/tilemap_benchmark.lua --benchmark` from the repository root. This uses the demo map and mocked graphics, so it does not measure real rendering or GPU performance. Dynamic culling inspects all quads for each layer and may cost more than traversing the whole map; when maximum quad dimensions are known and stable, try the [fast path](../api/tilemap.md#optional-culling).
