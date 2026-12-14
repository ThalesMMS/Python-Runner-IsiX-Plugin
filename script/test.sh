#!/bin/bash
# Compiles the plugin's sources that run without IsiX together with tests/main.swift,
# and runs the checks. Exits non-zero if one fails.
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCES="$PROJECT_DIR/PythonRunner/Sources"
mkdir -p "$PROJECT_DIR/build/tests"
xcrun swiftc -swift-version 6 -target "$(uname -m)-apple-macos15.0" \
    "$SOURCES/ProcessRunner.swift" "$SOURCES/VenvManager.swift" "$SOURCES/PythonLocator.swift" \
    "$PROJECT_DIR/tests/main.swift" -o "$PROJECT_DIR/build/tests/checks"
# The processes' output is also logged with NSLog; keep it out of the results.
"$PROJECT_DIR/build/tests/checks" 2> "$PROJECT_DIR/build/tests/log.txt"

SDK_DIR="${ISIX_SDK_DIR:-$PROJECT_DIR/SDK}"
xcrun swiftc -swift-version 6 -target "$(uname -m)-apple-macos15.0" \
    -F "$SDK_DIR" -framework IsiXPluginKit -Xlinker -rpath -Xlinker "$SDK_DIR" \
    "$SOURCES/ProcessRunner.swift" "$SOURCES/PythonLocator.swift" "$SOURCES/ViewerResults.swift" \
    "$PROJECT_DIR/tests/ViewerChecks.swift" -o "$PROJECT_DIR/build/tests/viewer-checks"
"$PROJECT_DIR/build/tests/viewer-checks"
