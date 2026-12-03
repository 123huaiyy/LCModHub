#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DEPS_DIR="$PROJECT_DIR/build/deps"
SRC_DIR="$DEPS_DIR/src"
HOST_PREFIX="$DEPS_DIR/host"
IOS_PREFIX="$DEPS_DIR/ios"

XZ_VER="5.6.4"
ZSTD_VER="1.5.6"
LA_VER="3.7.7"

if [[ -f "$HOST_PREFIX/lib/libarchive.a" && -f "$HOST_PREFIX/lib/libzstd.a" && -f "$IOS_PREFIX/lib/libarchive.a" && -f "$IOS_PREFIX/lib/libzstd.a" ]]; then
  echo "Static libarchive + liblzma + libzstd already built."
  exit 0
fi

mkdir -p "$SRC_DIR" "$HOST_PREFIX" "$IOS_PREFIX"

if ! command -v cmake >/dev/null 2>&1; then
  brew install cmake
fi

echo "=== Downloading xz-${XZ_VER}, zstd-${ZSTD_VER} & libarchive-${LA_VER} ==="
if [[ ! -d "$SRC_DIR/xz-${XZ_VER}" ]]; then
  curl -fsSL --retry 4 --retry-delay 2 \
    "https://github.com/tukaani-project/xz/releases/download/v${XZ_VER}/xz-${XZ_VER}.tar.gz" \
    -o "$SRC_DIR/xz.tar.gz"
  tar -xzf "$SRC_DIR/xz.tar.gz" -C "$SRC_DIR"
fi

if [[ ! -d "$SRC_DIR/zstd-${ZSTD_VER}" ]]; then
  curl -fsSL --retry 4 --retry-delay 2 \
    "https://github.com/facebook/zstd/releases/download/v${ZSTD_VER}/zstd-${ZSTD_VER}.tar.gz" \
    -o "$SRC_DIR/zstd.tar.gz"
  tar -xzf "$SRC_DIR/zstd.tar.gz" -C "$SRC_DIR"
fi

if [[ ! -d "$SRC_DIR/libarchive-${LA_VER}" ]]; then
  curl -fsSL --retry 4 --retry-delay 2 \
    "https://github.com/libarchive/libarchive/releases/download/v${LA_VER}/libarchive-${LA_VER}.tar.gz" \
    -o "$SRC_DIR/libarchive.tar.gz"
  tar -xzf "$SRC_DIR/libarchive.tar.gz" -C "$SRC_DIR"
fi

JOBS="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"
IOS_SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
MAC_SDK="$(xcrun --sdk macosx --show-sdk-path)"
IOS_CC="$(xcrun --sdk iphoneos --find clang)"
MAC_CC="$(xcrun --sdk macosx --find clang)"

build_xz() {
  local target="$1"
  local prefix="$2"
  shift 2
  local bdir="$DEPS_DIR/build-xz-${target}"
  rm -rf "$bdir"
  cmake -S "$SRC_DIR/xz-${XZ_VER}" -B "$bdir" \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$prefix" \
    -DBUILD_SHARED_LIBS=OFF \
    -DBUILD_TESTING=OFF \
    -DXZ_TOOL_XZ=OFF \
    -DXZ_TOOL_XZDEC=OFF \
    -DXZ_TOOL_LZMADEC=OFF \
    -DXZ_TOOL_LZMAINFO=OFF \
    -DXZ_TOOL_SCRIPTS=OFF \
    -DXZ_DOC=OFF \
    -DXZ_NLS=OFF \
    "$@"
  cmake --build "$bdir" --parallel "$JOBS"
  cmake --install "$bdir"
}

build_zstd() {
  local target="$1"
  local prefix="$2"
  shift 2
  local bdir="$DEPS_DIR/build-zstd-${target}"
  rm -rf "$bdir"
  cmake -S "$SRC_DIR/zstd-${ZSTD_VER}/build/cmake" -B "$bdir" \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$prefix" \
    -DZSTD_BUILD_STATIC=ON \
    -DZSTD_BUILD_SHARED=OFF \
    -DZSTD_BUILD_PROGRAMS=OFF \
    -DZSTD_BUILD_TESTS=OFF \
    -DZSTD_BUILD_CONTRIB=OFF \
    -DZSTD_LEGACY_SUPPORT=OFF \
    "$@"
  cmake --build "$bdir" --parallel "$JOBS" --target libzstd_static
  mkdir -p "$prefix/lib" "$prefix/include"
  local zlib_a
  zlib_a="$(find "$bdir" -name 'libzstd.a' | head -n 1)"
  cp "$zlib_a" "$prefix/lib/libzstd.a"
  cp "$SRC_DIR/zstd-${ZSTD_VER}/lib/zstd.h" "$prefix/include/"
  cp "$SRC_DIR/zstd-${ZSTD_VER}/lib/zstd_errors.h" "$prefix/include/"
}

build_libarchive() {
  local target="$1"
  local prefix="$2"
  local sdk="$3"
  shift 3
  local bdir="$DEPS_DIR/build-la-${target}"
  rm -rf "$bdir"
  cmake -S "$SRC_DIR/libarchive-${LA_VER}" -B "$bdir" \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$prefix" \
    -DBUILD_SHARED_LIBS=OFF \
    -DENABLE_TEST=OFF \
    -DENABLE_TAR=OFF \
    -DENABLE_CPIO=OFF \
    -DENABLE_CAT=OFF \
    -DENABLE_UNZIP=OFF \
    -DENABLE_INSTALL=ON \
    -DENABLE_ZLIB=ON \
    -DZLIB_INCLUDE_DIR="$sdk/usr/include" \
    -DZLIB_LIBRARY="$sdk/usr/lib/libz.tbd" \
    -DENABLE_LZMA=ON \
    -DLIBLZMA_INCLUDE_DIR="$prefix/include" \
    -DLIBLZMA_LIBRARY="$prefix/lib/liblzma.a" \
    -DENABLE_BZip2=OFF \
    -DENABLE_ICONV=OFF \
    -DENABLE_LIBXML2=OFF \
    -DENABLE_EXPAT=OFF \
    -DENABLE_OPENSSL=OFF \
    -DENABLE_NETTLE=OFF \
    -DENABLE_MBEDTLS=OFF \
    -DENABLE_CNG=OFF \
    -DENABLE_LZ4=OFF \
    -DENABLE_LZO=OFF \
    -DENABLE_ZSTD=ON \
    -DZSTD_INCLUDE_DIR="$prefix/include" \
    -DZSTD_LIBRARY="$prefix/lib/libzstd.a" \
    -DENABLE_LIBB2=OFF \
    -DENABLE_PCREPOSIX=OFF \
    -DENABLE_PCRE2POSIX=OFF \
    -DENABLE_ACL=OFF \
    -DENABLE_XATTR=OFF \
    -DENABLE_WERROR=OFF \
    "$@"
  cmake --build "$bdir" --parallel "$JOBS" --target archive_static
  mkdir -p "$prefix/lib" "$prefix/include"
  cp "$bdir/libarchive/libarchive.a" "$prefix/lib/libarchive.a"
  cp "$SRC_DIR/libarchive-${LA_VER}/libarchive/archive.h" "$prefix/include/"
  cp "$SRC_DIR/libarchive-${LA_VER}/libarchive/archive_entry.h" "$prefix/include/"
}

echo "=== Building static liblzma + libzstd + libarchive for macOS host tests ==="
build_xz host "$HOST_PREFIX" \
  -DCMAKE_C_COMPILER="$MAC_CC" \
  -DCMAKE_OSX_SYSROOT="$MAC_SDK"
build_zstd host "$HOST_PREFIX" \
  -DCMAKE_C_COMPILER="$MAC_CC" \
  -DCMAKE_OSX_SYSROOT="$MAC_SDK"
build_libarchive host "$HOST_PREFIX" "$MAC_SDK" \
  -DCMAKE_C_COMPILER="$MAC_CC" \
  -DCMAKE_OSX_SYSROOT="$MAC_SDK"

echo "=== Building static liblzma + libzstd + libarchive for iOS arm64 (iOS 15.0+) ==="
build_xz ios "$IOS_PREFIX" \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_C_COMPILER="$IOS_CC" \
  -DCMAKE_OSX_SYSROOT="$IOS_SDK" \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0
build_zstd ios "$IOS_PREFIX" \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_C_COMPILER="$IOS_CC" \
  -DCMAKE_OSX_SYSROOT="$IOS_SDK" \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0
build_libarchive ios "$IOS_PREFIX" "$IOS_SDK" \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_C_COMPILER="$IOS_CC" \
  -DCMAKE_OSX_SYSROOT="$IOS_SDK" \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0

echo "=== Static archive dependencies ready ==="
ls -lh "$HOST_PREFIX/lib/" "$IOS_PREFIX/lib/"
