#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"
mkdir -p build dist logs

VERSION="$(tr -d '[:space:]' < VERSION)"
COMMIT="$(git rev-parse --short HEAD 2>/dev/null || echo 'dev')"
OUTPUT="$PROJECT_DIR/build/LCModHub.dylib"
IOS_PREFIX="$PROJECT_DIR/build/deps/ios"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
if [[ ! -d "$DEVELOPER_DIR" ]]; then
  echo "ERROR: Full Xcode not found at $DEVELOPER_DIR"
  exit 2
fi

echo "=== Toolchain ==="
xcodebuild -version
SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
echo "iPhoneOS SDK: $SDK_PATH"

echo "=== Building static libarchive + liblzma (RAR4/RAR5/7Z/TAR/ZIP) ==="
bash "$PROJECT_DIR/scripts/build_deps.sh"

echo "=== Running host-side unit tests ==="
bash "$PROJECT_DIR/scripts/run_host_tests.sh"

echo "=== Compiling LCModHub.dylib (arm64-apple-ios15.0) ==="
set -x
xcrun --sdk iphoneos clang \
  -target arm64-apple-ios15.0 \
  -isysroot "$SDK_PATH" \
  -dynamiclib \
  -fobjc-arc \
  -fblocks \
  -O2 -g \
  -Wall -Wextra \
  -Wno-unused-parameter \
  -Wno-deprecated-declarations \
  -DLCMH_USE_LIBARCHIVE=1 \
  -DLCMH_USE_ZSTD=1 \
  -DLCMH_BUILD_COMMIT="@\"${COMMIT}\"" \
  -I"$IOS_PREFIX/include" \
  -framework Foundation \
  -framework Security \
  -framework UIKit \
  -framework QuartzCore \
  -framework CoreGraphics \
  -framework CoreImage \
  -framework UniformTypeIdentifiers \
  -framework WebKit \
  Sources/LCMHCommon.m \
  Sources/LCMHZipArchive.m \
  Sources/LCMHREEngineConverter.m \
  Sources/LCMHGameAutoProbe.m \
  Sources/LCMHEventQuestUnlocker.m \
  Sources/LCMHHostBridge.m \
  Sources/LCMHModManager.m \
  Sources/LCMHDownloader.m \
  Sources/LCMHDownloadSheetVC.m \
  Sources/LCMHNexusClient.m \
  Sources/LCMHSteamWorkshopClient.m \
  Sources/LCMHSteamAuthVC.m \
  Sources/LCMHNexusWebDownloadVC.m \
  Sources/LCMHNexusModDetailVC.m \
  Sources/LCMHHubViewController.m \
  Sources/LCMHEntry.m \
  "$IOS_PREFIX/lib/libarchive.a" \
  "$IOS_PREFIX/lib/liblzma.a" \
  "$IOS_PREFIX/lib/libzstd.a" \
  -lz \
  -install_name @rpath/LCModHub.dylib \
  -o "$OUTPUT"
set +x

echo "=== Code signing & Mach-O verification ==="
codesign --force --sign "${LCMH_SIGN_IDENTITY:--}" --timestamp=none "$OUTPUT"
codesign --verify --strict --verbose=2 "$OUTPUT"
file "$OUTPUT"
xcrun lipo -archs "$OUTPUT"
xcrun otool -L "$OUTPUT"
python3 scripts/verify_macho.py "$OUTPUT"

cp "$OUTPUT" "$PROJECT_DIR/dist/LCModHub.dylib"

echo "=== Checksums ==="
(cd "$PROJECT_DIR/dist" && shasum -a 256 LCModHub.dylib | tee SHA256SUMS.txt)
echo "BUILD VERIFIED SUCCESSFULLY -> dist/LCModHub.dylib"
