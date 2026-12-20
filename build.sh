#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
OUT_DIR="${OUT_DIR:-$ROOT_DIR}"
mkdir -p "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
cd "$ROOT_DIR"

APP_BUNDLE="$OUT_DIR/RemoteLED.app"
CLI_BIN="$OUT_DIR/remoteled"
MACOS_DIR="$APP_BUNDLE/Contents/MacOS"
RES_DIR="$APP_BUNDLE/Contents/Resources"

ARCHS="${ARCHS:-arm64 x86_64}"
MIN_MACOS="13.0"
BUILD_TMP="$(mktemp -d)"
trap 'rm -rf "$BUILD_TMP"' EXIT

echo "[1/4] Preparing app bundle directories..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RES_DIR"

echo "[2/4] Building RemoteLED menu bar app ($ARCHS, macOS $MIN_MACOS+)..."
APP_ARCH_BINS=()
for arch in $ARCHS; do
    out="$BUILD_TMP/RemoteLED-$arch"
    swiftc -O \
        -target "${arch}-apple-macos${MIN_MACOS}" \
        -framework AppKit \
        -framework SwiftUI \
        -framework CoreBluetooth \
        -framework Combine \
        Sources/Core/LedProtocol.swift \
        Sources/Core/LaunchAtLoginManager.swift \
        Sources/Core/BleLedManager.swift \
        Sources/App/ColorSpectrumView.swift \
        Sources/App/MenuBarIcon.swift \
        Sources/App/AboutView.swift \
        Sources/App/ContentView.swift \
        Sources/App/main.swift \
        -o "$out"
    APP_ARCH_BINS+=("$out")
done
lipo -create "${APP_ARCH_BINS[@]}" -output "$MACOS_DIR/RemoteLED"

cp Resources/Info.plist "$APP_BUNDLE/Contents/Info.plist"
cp Resources/AppIcon.icns "$RES_DIR/AppIcon.icns"
cp Resources/suma_berlin_logo.png "$RES_DIR/suma_berlin_logo.png"

echo "[3/4] Signing RemoteLED.app..."
codesign --force --sign - "$APP_BUNDLE"
touch "$APP_BUNDLE"

echo "[4/4] Building remoteled CLI ($ARCHS, macOS $MIN_MACOS+)..."
CLI_ARCH_BINS=()
for arch in $ARCHS; do
    out="$BUILD_TMP/remoteled-$arch"
    swiftc -O \
        -target "${arch}-apple-macos${MIN_MACOS}" \
        -framework AppKit \
        -framework CoreBluetooth \
        Sources/Core/LedProtocol.swift \
        Sources/Core/LaunchAtLoginManager.swift \
        Sources/CLI/main.swift \
        -o "$out"
    CLI_ARCH_BINS+=("$out")
done
lipo -create "${CLI_ARCH_BINS[@]}" -output "$CLI_BIN"
codesign --force --sign - "$CLI_BIN"

echo "Build complete:"
echo "  • Menu Bar App: $APP_BUNDLE ($(lipo -archs "$MACOS_DIR/RemoteLED"))"
echo "  • CLI Tool    : $CLI_BIN ($(lipo -archs "$CLI_BIN"))"
