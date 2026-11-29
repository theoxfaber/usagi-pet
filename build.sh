#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/Usagi.app"
MACOS="$APP/Contents/MacOS"
RES="$APP/Contents/Resources"

rm -rf "$APP"
mkdir -p "$MACOS" "$RES"

cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/"* "$RES/"

swiftc -O \
  -framework AppKit \
  -framework AVFoundation \
  "$ROOT/Sources/main.swift" \
  -o "$MACOS/UsagiPet"

# Ad-hoc sign so macOS Gatekeeper / local launch runs smoothly
codesign --force --deep --sign - "$APP"

rm -f "$ROOT/Usagi.app.zip"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ROOT/Usagi.app.zip"

echo "Built: $APP"
echo "Shareable zip: $ROOT/Usagi.app.zip"
