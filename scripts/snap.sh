#!/bin/bash
# Captures the island canvas (640 x 360 pt, top center of the menu bar display) to build/snaps/<name>.png.
set -euo pipefail
cd "$(dirname "$0")/.."
NAME="${1:?usage: scripts/snap.sh <name>}"
mkdir -p build/snaps
X="$(printf 'import AppKit\nprint(Int((NSScreen.screens[0].frame.width - 640) / 2))\n' | swift - 2>/dev/null)"
screencapture -x -R"${X},0,640,360" "build/snaps/${NAME}.png"
echo "build/snaps/${NAME}.png"
