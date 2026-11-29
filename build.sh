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

# Build universal binary (Apple Silicon + Intel) targeting macOS 12.0+
swiftc -O \
  -target arm64-apple-macosx12.0 \
  -framework AppKit \
  -framework AVFoundation \
  "$ROOT/Sources/main.swift" \
  -o "$MACOS/UsagiPet-arm64"

swiftc -O \
  -target x86_64-apple-macosx12.0 \
  -framework AppKit \
  -framework AVFoundation \
  "$ROOT/Sources/main.swift" \
  -o "$MACOS/UsagiPet-x86_64"

lipo -create -output "$MACOS/UsagiPet" "$MACOS/UsagiPet-arm64" "$MACOS/UsagiPet-x86_64"
rm -f "$MACOS/UsagiPet-arm64" "$MACOS/UsagiPet-x86_64"

# Ad-hoc sign so macOS Gatekeeper / local launch runs smoothly
codesign --force --deep --sign - "$APP"

rm -f "$ROOT/Usagi.app.zip"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ROOT/Usagi.app.zip"

echo "Built universal binary:"
file "$MACOS/UsagiPet"
echo "Shareable zip: $ROOT/Usagi.app.zip"
