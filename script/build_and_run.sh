#!/bin/bash
# Use the isolated development host. Leave every other instance of IsiX alone.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD/build/PythonRunnerTestRoot"
mkdir -p "$root"
pidfile="$root/runner.pid"
if [[ -s "$pidfile" ]]; then
    previous="$(cat "$pidfile")"
    if [[ "$previous" =~ ^[0-9]+$ ]] && ps -p "$previous" -o command= | grep -Fq -- "-DATABASELOCATIONURL $root "; then
        kill -TERM "$previous"
        for i in {1..50}; do kill -0 "$previous" 2>/dev/null || break; sleep 0.1; done
        if kill -0 "$previous" 2>/dev/null; then echo "Isolated IsiX is still running." >&2; exit 1; fi
    fi
fi
script/build.sh --configuration Debug
echo "$$" > "$pidfile"
exec script/run-isolated.sh --test-root "$root" "$@"
