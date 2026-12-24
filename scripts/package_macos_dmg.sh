#!/usr/bin/env bash
set -euo pipefail

APP_PATH="build/macos/Build/Products/Release/praxis_cleaner.app"
DMG_NAME="PraxisCleaner.dmg"
OUT_PATH="build/${DMG_NAME}"
STAGE_DIR="$(mktemp -d)"

cleanup() {
  rm -rf "$STAGE_DIR"
}
trap cleanup EXIT

if [ ! -d "$APP_PATH" ]; then
  echo "Release app not found at $APP_PATH. Building first..."
  flutter build macos --release
fi

cp -R "$APP_PATH" "$STAGE_DIR/"
ln -s /Applications "$STAGE_DIR/Applications"

rm -f "$OUT_PATH"
hdiutil create \
  -volname "Praxis Cleaner" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  "$OUT_PATH"

echo "Created $OUT_PATH"
