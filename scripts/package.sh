#!/bin/bash
# Packages Island for testers: dist/Island-<version>.dmg with Island.app, an Applications link and a read me.
#   scripts/package.sh            version from the latest git tag (v0.3.0 -> 0.3.0)
#   scripts/package.sh 0.4.0      an explicit version
# The bundle never includes Resources/Borrowed; the script fails if anything from it ends up inside.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-$(git describe --tags --abbrev=0 2>/dev/null || echo 0.0.0)}"
VERSION="${VERSION#v}"
BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
export VERSION BUILD

scripts/build-app.sh --distribution
APP="build/Island.app"

STAGE="$(mktemp -d)"
MOUNT="$(mktemp -d)"
trap 'hdiutil detach "$MOUNT" -quiet >/dev/null 2>&1 || true; rm -rf "$STAGE" "$MOUNT"' EXIT

ditto "$APP" "$STAGE/Island.app"
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/Read me first.txt" <<EOF
Island $VERSION, a test build

Island needs macOS 15 or later.

1. Drag Island onto the Applications folder in this window.
2. Open Island from Applications.
3. macOS says it cannot check Island for malicious software, because this test build is not notarized by Apple.
   Click Done. Then open System Settings, Privacy and Security, scroll down to Security, and click Open Anyway
   next to Island. Confirm with your password. (On some macOS versions, right-click Island, choose Open, then
   Open again does the same.)
4. Island opens a short welcome tour. It walks you through permissions, features and where things live.
   Every permission is optional.

Island has no Dock icon. It lives in the menu bar, around the camera notch or at the top center of your screen.
To quit: open Island again from Applications, then Settings, General, Quit Island.
EOF

LEAKED="$(find "$STAGE" \( -iname '*AccessoryVideos*' -o -iname '*Borrowed*' -o -iname '*.mp4' \) -print)"
if [ -n "$LEAKED" ]; then
  echo "error: borrowed assets staged for the disk image:" >&2
  echo "$LEAKED" >&2
  exit 1
fi

mkdir -p dist
DMG="dist/Island-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "Island $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null

# Check what the tester gets: mount read only, look for borrowed assets, verify the signature.
hdiutil attach "$DMG" -readonly -nobrowse -mountpoint "$MOUNT" -quiet
LEAKED="$(find "$MOUNT" \( -iname '*AccessoryVideos*' -o -iname '*Borrowed*' -o -iname '*.mp4' \) -print)"
if [ -n "$LEAKED" ]; then
  echo "error: borrowed assets in $DMG:" >&2
  echo "$LEAKED" >&2
  exit 1
fi
codesign --verify --deep --strict "$MOUNT/Island.app"
hdiutil detach "$MOUNT" -quiet

echo "Packaged $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '), Island $VERSION build $BUILD)"
