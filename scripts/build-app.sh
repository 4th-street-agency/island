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
# Spinning accessory videos, only on Isaac's Mac (git-ignored). Without them Island uses SF Symbols.
if [ -d Resources/Borrowed/AccessoryVideos ]; then
  cp -R Resources/Borrowed/AccessoryVideos "$APP/Contents/Resources/"
fi

# Prefer the stable local identity, then the Apple Development certificate (keeps permissions across rebuilds); fall back to ad-hoc.
# `|| true` matters: under pipefail a grep with no match would abort the script.
# Extract the SHA-1 hash (column 2) from security find-identity output.
SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | grep '"Island Local Signing"' | head -1 | awk '{print $2}' || true)"
if [ -z "$SIGN_ID" ]; then
  SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | grep '"Apple Development:' | head -1 | awk '{print $2}' || true)"
fi
SIGN_ID_HASH="${SIGN_ID:--}"

# Extract the identity name for printing (everything between quotes, or "ad-hoc").
if [ "$SIGN_ID_HASH" = "-" ]; then
  SIGN_ID_NAME="ad-hoc"
else
  SIGN_ID_NAME="$(security find-identity -v -p codesigning 2>/dev/null | grep "$SIGN_ID_HASH" | sed 's/.*"\(.*\)".*/\1/' || true)"
  if [ -z "$SIGN_ID_NAME" ]; then
    SIGN_ID_NAME="$SIGN_ID_HASH"
  fi
fi

if [ -f "$APP/Contents/Frameworks/libIslandMediaBridge.dylib" ]; then
  codesign --force --sign "$SIGN_ID_HASH" "$APP/Contents/Frameworks/libIslandMediaBridge.dylib"
fi
codesign --force --sign "$SIGN_ID_HASH" "$APP"
echo "Built $APP (signed with ${SIGN_ID_NAME})"
