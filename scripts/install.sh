#!/bin/bash
# Builds, replaces /Applications/Island.app and relaunches it.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build-app.sh
# Every running copy must be gone (a stale build copy once survived and ran alongside the installed one).
pkill -x Island || true
for _ in 1 2 3 4 5 6; do pgrep -x Island >/dev/null || break; sleep 0.5; done
if pgrep -x Island >/dev/null; then pkill -9 -x Island || true; sleep 0.5; fi
if pgrep -x Island >/dev/null; then echo "error: an Island process is still running: $(pgrep -lx Island)" >&2; exit 1; fi
rm -rf /Applications/Island.app
cp -R build/Island.app /Applications/Island.app
open /Applications/Island.app
echo "Installed /Applications/Island.app"
