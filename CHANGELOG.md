# Changelog

All notable versions of Astra 2D are documented in this file.

## [Unreleased]

### Added

- Optional engine profiler with bounded samples, timings, counters, graphics statistics, and English and Spanish performance guides.
- Optional conservative tilemap culling, including a fast path for caller-supplied maximum quad sizes.

### Changed

- `World:query` avoids allocating a result table for entities that do not match.
- Entity-scoped collision listeners are automatically unsubscribed when their entity is destroyed and flushed.
- The demo level enables tilemap culling and can be profiled with `ASTRA_PROFILE=1`.

## [0.4.0] - 2026-12-02

### Added

- CLI `engine:update` command (alias `e:u`) replaces `engine/` in an existing project with the latest GitHub release/tag, or a requested `--ref`. It keeps `main.lua` and `game/` untouched, attempts to restore the previous engine if installation fails, and falls back to a local engine copy when the download fails (even for an explicit `--ref`).
- `engine.tilemap.mapQuery` queries Tiled Lua layers and objects, including grouped layers, criteria, and simple bounds queries.
- `Collider.tag` is recorded per fixture; collision start and end events expose fixture tags and sensor flags, including entity-relative fields in `World` collision callbacks.
- Engine-wide and `Scene.new()`-owned timer and counter managers enqueue events on their respective event managers; English and Spanish API references document their lifecycle and limits.
- `EventManager:clear()` clears listeners, queued events and pending operations.
- Game-specific factories in `game/ecs/factory/` create players, enemies, collectibles, and walls; the level uses `MapQuery` to locate top-level Tiled objects.
- An engine-only test suite, LÖVE integration tests, and a GitHub Actions workflow. `sh tests/run-all.sh` also runs the CLI tests.

### Changed

- `renderSystem` now uses `World:query2` to collect transforms and sprites.
- Engine advances global timers before event dispatch; SceneManager advances scene timers before each selected scene update, dispatches scene events afterward, and clears scene services after destruction. Engine clears global services on quit.
- **Migration:** `Scene.new()` now reserves `events`, `timers`, and `counters` for scene-owned services. Rename any existing scene fields with those names. Global events, scene events, and `world.events` are separate queues.
- The demo level tracks score with a scene counter: crossing 100 points resets the counter and awards an extra life. The village map contains additional collectibles.
- Tests tied to the demo game were removed from the engine suite; resource and scene integration tests now use synthetic fixtures.

### Known issues

- The demo's score counter resets to zero when awarding an extra life, discarding points above 100 and any additional points added before the queued event is dispatched.

## [0.3.0] - 2026-11-24

### Added

- Collision categories and filters: `Collider.layer` (categories 1-16, default `{ 1 }`) and `Collider.mask` (accepted categories), applied automatically by `PhysicsFactory.create` through the new `engine.physics.collisionFilter` module. Conventional IDs are listed in `game/config/collisionLayer.lua`.
- `World:query2(compA, compB, callback)`, a two-component query that passes both component tables directly to the callback; `physicsSyncSystem` now uses it.
- `rgba` and `hexToRgb` color helpers in `engine.graphics.utils`, and `addImages` / `addSound` definition helpers in `engine.resources.utils`, with English and Spanish API pages.

### Changed

- **Breaking:** engine modules were renamed to PascalCase: `engine.graphics.RenderPipeline`, `engine.physics.PhysicsFactory`, and `engine.physics.PhysicsWorld`. Update all `require` paths.
- **Breaking:** game configuration moved to `game/config/` (`inputMaps.lua`, `resourceDefinitions.lua`, and the new `collisionLayer.lua`). Entry points now require `game.config.inputMaps` and `game.config.resourceDefinitions`.
- The CLI template follows the new configuration layout, creates scenes in `game/scenes/` by default (previously `games/scenes/`), and ships as `astra2d-cli` 1.0.5.
- Installation, first-project, input, scenes, resources, audio, physics, ECS, and reference documentation were updated in English and Spanish.

## [0.2.0] - 2026-11-18

### Added

- Mouse input: buttons with held, pressed, and released state, plus position and per-frame delta (`getMousePosition`, `getMouseDelta`, `isMouseDown`, `isMouseJustPressed`, `isMouseJustReleased`).
- Gamepad input: buttons and axes with a `0.5` threshold; only the first connected gamepad is tracked.
- `gamepad_connected` and `gamepad_disconnected` events with `{ joystick, name }`.
- `context.events` exposes the engine's `EventManager`.
- `astra2d` CLI with the `init` and `scene:create` commands, and a bundled engine copy as an offline fallback.

### Changed

- **Breaking:** input maps are now per-device tables (`keys`, `mouse`, `gamepad`, and `gamepad.axes`) instead of flat key arrays.
- `InputManager.new(inputMaps, events)` takes the event manager and no longer validates maps; unknown actions return `false`.
- `Engine:load()` installs the LÖVE input callbacks; `main.lua` only forwards `load`, `update`, `draw`, and `quit`.
- `Engine:update` order: event dispatch, axis edges, scenes, audio, and final input cleanup.
- The CLI project template and `examples/collect` use the new input format.
- English and Spanish documentation updated for the new input system.

### Fixed

- Documentation deployment on version tags (`on.push.tags`).

### Removed

- Manual forwarding of `love.keypressed` and `love.keyreleased` in templates, examples, and documentation.
