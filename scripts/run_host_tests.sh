#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$PROJECT_DIR/build"

xcrun clang \
  -fobjc-arc \
  -fblocks \
  -O2 -g \
  -Wall -Wextra \
  -Wno-unused-parameter \
  -framework Foundation \
  -lz \
  "$PROJECT_DIR/Sources/LCMHCommon.m" \
  "$PROJECT_DIR/Sources/LCMHZipArchive.m" \
  "$PROJECT_DIR/Sources/LCMHREEngineConverter.m" \
  "$PROJECT_DIR/Tests/LCModHubTests.m" \
  -o "$PROJECT_DIR/build/lcmh_host_tests"

"$PROJECT_DIR/build/lcmh_host_tests"
