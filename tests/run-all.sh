#!/bin/sh
set -u

if [ "$#" -ne 0 ]; then
    printf 'Usage: sh tests/run-all.sh\n' >&2
    exit 2
fi

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P) || exit 1
status=0

printf '\n== Engine and LÖVE integration tests ==\n'
if ! sh "$root/tests/run.sh" --love; then
    printf '\nEngine or LÖVE integration tests failed.\n' >&2
    status=1
fi

printf '\n== CLI tests ==\n'
if ! (cd "$root/cli" && npm test); then
    printf '\nCLI tests failed.\n' >&2
    status=1
fi

exit "$status"
