#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
cd "$root"

run_love=false
case "${1:-}" in
    "") ;;
    --love) run_love=true ;;
    *) printf 'Usage: sh tests/run.sh [--love]\n' >&2; exit 2 ;;
esac
if [ "$#" -gt 1 ]; then
    printf 'Usage: sh tests/run.sh [--love]\n' >&2
    exit 2
fi

lua_bin=${LUA_BIN:-luajit}
if ! command -v "$lua_bin" >/dev/null 2>&1; then
    printf 'LuaJIT not found: %s (set LUA_BIN to override)\n' "$lua_bin" >&2
    exit 1
fi

status=0
count=0
for test_file in tests/*.lua; do
    [ -f "$test_file" ] || continue
    count=$((count + 1))
    printf '\n== %s ==\n' "$test_file"
    if ! "$lua_bin" "$test_file"; then status=1; fi
done
if [ "$count" -eq 0 ]; then
    printf 'No engine tests found.\n' >&2
    exit 1
fi

if [ "$run_love" = true ]; then
    love_bin=${LOVE_BIN:-love}
    if ! command -v "$love_bin" >/dev/null 2>&1; then
        printf 'LÖVE not found: %s (set LOVE_BIN to override)\n' "$love_bin" >&2
        exit 1
    fi
    if command -v timeout >/dev/null 2>&1; then
        timeout_bin=timeout
    elif command -v gtimeout >/dev/null 2>&1; then
        timeout_bin=gtimeout
    else
        printf 'Integration tests require timeout or gtimeout.\n' >&2
        exit 1
    fi
    for suite in love_physics love_camera love_resolution love_resources; do
        printf '\n== tests/%s ==\n' "$suite"
        if ! ENGINE_TEST_ROOT="$root" "$timeout_bin" "${LOVE_TIMEOUT:-30}" "$love_bin" "$root/tests/$suite"; then
            status=1
        fi
    done
fi

exit "$status"
