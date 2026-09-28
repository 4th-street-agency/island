#!/bin/bash
# Builds, replaces /Applications/Island.app and relaunches it.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build-app.sh
pkill -x Island || true
sleep 0.5
rm -rf /Applications/Island.app
cp -R build/Island.app /Applications/Island.app
open /Applications/Island.app
echo "Installed /Applications/Island.app"
