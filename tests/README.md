# Engine tests

Run all engine and CLI tests from the repository root with:

```sh
sh tests/run-all.sh
```

This runs the LuaJIT engine tests and all four LÖVE integration tests through
`tests/run.sh --love`, then runs `npm test` in `cli/`, even if the engine tests
fail. It exits unsuccessfully if either runner fails or a required dependency is
missing. Demo/game smoke tests such as `examples/smoke.sh` are not included.

The full run requires LuaJIT, LÖVE 11.5, `timeout` (or `gtimeout`), Node.js 20
or newer, npm, and the CLI's installed dependencies (`cd cli && npm ci`). The
LÖVE integrations need graphics and audio backends; see the headless example
below. All runner overrides described below also apply to `run-all.sh`.

To run only the engine suite independently of the demo in `game/`, use the
commands below. Each Lua script runs in a separate process because some tests
replace LÖVE globals or module caches. LuaJIT is the default, matching LÖVE's
Lua runtime:

```sh
sh tests/run.sh
```

To also run the Box2D, camera, resolution and resource integration tests, install
LÖVE 11.5 and `timeout` (or `gtimeout`) and run:

```sh
sh tests/run.sh --love
```

The integration tests need a graphics backend; the resource test also needs an
audio backend and a writable LÖVE save directory. In headless Linux environments,
an offscreen video driver and null OpenAL backend may work:

```sh
SDL_VIDEODRIVER=offscreen ALSOFT_DRIVERS=null sh tests/run.sh --love
```

The same environment variables work with `sh tests/run-all.sh`. If the usual
save directory is not writable in a Linux sandbox, set `XDG_DATA_HOME` to a
writable directory, for example `XDG_DATA_HOME=/tmp`.

Set `LOVE_BIN` to use a specific LÖVE executable, `LUA_BIN` to override LuaJIT,
and `LOVE_TIMEOUT` to change the per-integration-test timeout (default: 30
seconds). Some AppImages also require `APPIMAGE_EXTRACT_AND_RUN=1`. The runner
passes `ENGINE_TEST_ROOT` to the integration projects and reports a failure if a
test exits unsuccessfully or times out. If LuaJIT is missing, the engine runner
reports the missing dependency and exits before starting LÖVE integrations;
`run-all.sh` still runs the CLI. Lua versions other than LuaJIT are not
currently guaranteed to run every test. GitHub Actions runs the LuaJIT suite in
an isolated copy of `engine/` and `tests/`; LÖVE integration tests must also be
run separately with `--love`.

The CLI tests under `cli/test/` can also be run separately with `npm test` from
`cli/`; they are not part of `tests/run.sh`.
