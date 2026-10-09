#!/bin/bash
# Builds Island and assembles a signed build/Island.app.
#   scripts/build-app.sh                 this Mac's build (installed by scripts/install.sh)
#   scripts/build-app.sh --distribution  a build to share (scripts/package.sh): checked for anything borrowed, Apple
#                                        Development signature with hardened runtime, verified.
# VERSION and BUILD in the environment set CFBundleShortVersionString and CFBundleVersion in the built Info.plist.
set -euo pipefail
cd "$(dirname "$0")/.."

DISTRIBUTION=0
for arg in "$@"; do
  case "$arg" in
    --distribution) DISTRIBUTION=1 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

CONFIG="${CONFIG:-release}"
# A shared build must not carry this Mac's paths (Swift embeds source paths for its runtime error messages).
SWIFT_FLAGS=()
if [ "$DISTRIBUTION" = 1 ]; then
  SWIFT_FLAGS=(-Xswiftc -file-prefix-map -Xswiftc "$PWD=Island")
fi
swift build -c "$CONFIG" --product Island ${SWIFT_FLAGS[@]+"${SWIFT_FLAGS[@]}"}
if grep -q 'IslandMediaBridge' Package.swift; then
  swift build -c "$CONFIG" --product IslandMediaBridge ${SWIFT_FLAGS[@]+"${SWIFT_FLAGS[@]}"}
fi
BIN="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/Island.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources"
cp "$BIN/Island" "$APP/Contents/MacOS/Island"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ -n "${VERSION:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi
if [ -n "${BUILD:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" "$APP/Contents/Info.plist"
fi
if [ -f "$BIN/libIslandMediaBridge.dylib" ]; then
  cp "$BIN/libIslandMediaBridge.dylib" "$APP/Contents/Frameworks/"
fi
# The app icon (tools/app-icon/render.swift).
cp Resources/Island.icns "$APP/Contents/Resources/"
# Island's own AirPods spin renders (tools/airpods-renders), in every build.
cp -R Resources/AccessoryVideos "$APP/Contents/Resources/"
# Island's own break landscapes (HEIC only: the generation log and spend sheet stay in the repo).
mkdir -p "$APP/Contents/Resources/BreakArt"
find Resources/BreakArt -maxdepth 1 -name '*.heic' -exec cp {} "$APP/Contents/Resources/BreakArt/" \;
# A shared build must hold nothing from Resources/Borrowed (licensed for one Mac only).
if [ "$DISTRIBUTION" = 1 ]; then
  scripts/check-shared-assets.sh "$APP"
fi

if [ "$DISTRIBUTION" = 1 ]; then
  # Shared builds are signed with the Apple Development certificate, never the local self-signed identity.
  SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | grep '"Apple Development:' | head -1 | awk '{print $2}' || true)"
  if [ -z "$SIGN_ID" ]; then
    echo "error: no Apple Development signing identity in the keychain" >&2
    exit 1
  fi
else
  # Prefer the stable local identity, then the Apple Development certificate (keeps permissions across rebuilds); fall back to ad-hoc.
  # `|| true` matters: under pipefail a grep with no match would abort the script.
  # Extract the SHA-1 hash (column 2) from security find-identity output.
  SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | grep '"Island Local Signing"' | head -1 | awk '{print $2}' || true)"
  if [ -z "$SIGN_ID" ]; then
    SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | grep '"Apple Development:' | head -1 | awk '{print $2}' || true)"
  fi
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

# Hardened runtime for shared builds; its calendar entitlement is what lets EventKit ask under the hardened runtime.
SIGN_FLAGS=()
APP_FLAGS=()
if [ "$DISTRIBUTION" = 1 ]; then
  SIGN_FLAGS=(--options runtime)
  APP_FLAGS=(--entitlements Resources/Island.entitlements)
fi
if [ -f "$APP/Contents/Frameworks/libIslandMediaBridge.dylib" ]; then
  codesign --force --sign "$SIGN_ID_HASH" ${SIGN_FLAGS[@]+"${SIGN_FLAGS[@]}"} "$APP/Contents/Frameworks/libIslandMediaBridge.dylib"
fi
codesign --force --sign "$SIGN_ID_HASH" ${SIGN_FLAGS[@]+"${SIGN_FLAGS[@]}"} ${APP_FLAGS[@]+"${APP_FLAGS[@]}"} "$APP"
if [ "$DISTRIBUTION" = 1 ]; then
  codesign --verify --deep --strict --verbose=1 "$APP"
fi
echo "Built $APP (signed with ${SIGN_ID_NAME})"
