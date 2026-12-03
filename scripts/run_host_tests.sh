#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
HOST_PREFIX="$PROJECT_DIR/build/deps/host"
mkdir -p "$PROJECT_DIR/build"

xcrun clang \
  -fobjc-arc \
  -fblocks \
  -O2 -g \
  -Wall -Wextra \
  -Wno-unused-parameter \
  -DLCMH_USE_LIBARCHIVE=1 \
  -DLCMH_USE_ZSTD=1 \
  -I"$HOST_PREFIX/include" \
  -framework Foundation \
  -framework Security \
  "$PROJECT_DIR/Sources/LCMHCommon.m" \
  "$PROJECT_DIR/Sources/LCMHZipArchive.m" \
  "$PROJECT_DIR/Sources/LCMHREEngineConverter.m" \
  "$PROJECT_DIR/Sources/LCMHGameAutoProbe.m" \
  "$PROJECT_DIR/Sources/LCMHEventQuestUnlocker.m" \
  "$PROJECT_DIR/Sources/LCMHHostBridge.m" \
  "$PROJECT_DIR/Sources/LCMHModManager.m" \
  "$PROJECT_DIR/Sources/LCMHDownloader.m" \
  "$PROJECT_DIR/Sources/LCMHNexusClient.m" \
  "$PROJECT_DIR/Sources/LCMHSteamWorkshopClient.m" \
  "$PROJECT_DIR/Tests/LCModHubTests.m" \
  "$HOST_PREFIX/lib/libarchive.a" \
  "$HOST_PREFIX/lib/liblzma.a" \
  "$HOST_PREFIX/lib/libzstd.a" \
  -lz \
  -o "$PROJECT_DIR/build/lcmh_host_tests"

"$PROJECT_DIR/build/lcmh_host_tests"
