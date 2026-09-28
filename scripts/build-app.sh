#!/bin/bash
# Builds Island and assembles a signed build/Island.app.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
swift build -c "$CONFIG" --product Island
if grep -q 'IslandMediaBridge' Package.swift; then
  swift build -c "$CONFIG" --product IslandMediaBridge
fi
BIN="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/Island.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources"
cp "$BIN/Island" "$APP/Contents/MacOS/Island"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ -f "$BIN/libIslandMediaBridge.dylib" ]; then
  cp "$BIN/libIslandMediaBridge.dylib" "$APP/Contents/Frameworks/"
fi

# Prefer the stable local identity (keeps permissions across rebuilds); fall back to ad-hoc.
# `|| true` matters: under pipefail a grep with no match would abort the script.
SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | grep '"Island Local Signing"' | head -1 | awk '{print $2}' || true)"
SIGN_ID="${SIGN_ID:--}"
if [ -f "$APP/Contents/Frameworks/libIslandMediaBridge.dylib" ]; then
  codesign --force --sign "$SIGN_ID" "$APP/Contents/Frameworks/libIslandMediaBridge.dylib"
fi
codesign --force --sign "$SIGN_ID" "$APP"
echo "Built $APP (signed with ${SIGN_ID})"
