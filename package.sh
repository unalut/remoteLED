#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT_DIR"

INFO_PLIST="$ROOT_DIR/Resources/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST")"

DIST_DIR="$ROOT_DIR/dist"
DMG_NAME="RemoteLED-${VERSION}-universal.dmg"
ZIP_NAME="RemoteLED-${VERSION}-universal.zip"
DMG_PATH="$DIST_DIR/$DMG_NAME"
ZIP_PATH="$DIST_DIR/$ZIP_NAME"

STAGE_TMP="$(mktemp -d)"
trap 'rm -rf "$STAGE_TMP"' EXIT

echo "Packaging RemoteLED v${VERSION} (Universal: arm64 + x86_64)..."

BUILD_OUT="$STAGE_TMP/build"
mkdir -p "$BUILD_OUT" "$DIST_DIR"
OUT_DIR="$BUILD_OUT" "$ROOT_DIR/build.sh"

echo "Staging DMG payload..."
DMG_STAGE="$STAGE_TMP/dmg"
mkdir -p "$DMG_STAGE"
ditto "$BUILD_OUT/RemoteLED.app" "$DMG_STAGE/RemoteLED.app"
ln -s /Applications "$DMG_STAGE/Applications"

cat > "$DMG_STAGE/README.txt" <<EOF
RemoteLED ${VERSION} — Bluetooth RGB LED Controller for macOS
===============================================================

Installation:
  1. Drag "RemoteLED.app" onto the "Applications" shortcut.
  2. Launch RemoteLED from Applications (it lives in your macOS menu bar).

First-Launch Gatekeeper Note:
  This release is ad-hoc signed without an Apple Developer notarization ticket.
  If macOS blocks the first launch, either:
    • Right-click (or Control-click) RemoteLED.app -> Open -> Open, OR
    • Run in Terminal: xattr -cr /Applications/RemoteLED.app

Bluetooth Permission:
  When prompted on first launch, click Allow so RemoteLED can discover and
  control your MELK-OA21 / LotusLantern / ELK-BLEDOM RGB LED strip.

Companion CLI Tool:
  The "remoteled" CLI binary and one-command "./install.sh" installer are
  included in RemoteLED-${VERSION}-universal.zip and in the source repository.

© 2026 Utku Ünal · SUMA Berlin (https://www.sumaberlin.de)
Licensed under GPL-3.0.
EOF

rm -f "$DMG_PATH"
echo "Creating $DMG_NAME..."
hdiutil create \
    -volname "RemoteLED ${VERSION}" \
    -srcfolder "$DMG_STAGE" \
    -ov \
    -format UDZO \
    "$DMG_PATH" >/dev/null

echo "Staging ZIP archive..."
ZIP_STAGE_ROOT="$STAGE_TMP/zip/RemoteLED-${VERSION}"
mkdir -p "$ZIP_STAGE_ROOT"
ditto "$BUILD_OUT/RemoteLED.app" "$ZIP_STAGE_ROOT/RemoteLED.app"
install -m 755 "$BUILD_OUT/remoteled" "$ZIP_STAGE_ROOT/remoteled"
install -m 755 "$ROOT_DIR/install.sh" "$ZIP_STAGE_ROOT/install.sh"
cp "$ROOT_DIR/LICENSE" "$ZIP_STAGE_ROOT/LICENSE"
cp "$ROOT_DIR/README.md" "$ZIP_STAGE_ROOT/README.md"

rm -f "$ZIP_PATH"
echo "Creating $ZIP_NAME..."
ditto -c -k --sequesterRsrc --keepParent "$ZIP_STAGE_ROOT" "$ZIP_PATH"

echo "Generating SHA256SUMS.txt..."
(cd "$DIST_DIR" && shasum -a 256 "$DMG_NAME" "$ZIP_NAME" > SHA256SUMS.txt)

echo ""
echo "Release packages ready in $DIST_DIR:"
ls -lh "$DMG_PATH" "$ZIP_PATH" "$DIST_DIR/SHA256SUMS.txt"
echo ""
cat "$DIST_DIR/SHA256SUMS.txt"
