#!/bin/bash
# Fails if anything under the given folder (an app bundle, the disk image staging or the mounted image) came from
# Resources/Borrowed or from macOS's BluetoothUIService (whose banner loops Island only reads at runtime): a
# Borrowed, BluetoothUIService or Banner-PID path, a file byte-identical to a borrowed or BluetoothUIService one,
# any video that is not one of Island's own committed renders in Resources/AccessoryVideos, or any image that is not
# one of Island's committed break landscapes in Resources/BreakArt.
set -euo pipefail
cd "$(dirname "$0")/.."
DIR="${1:?usage: scripts/check-shared-assets.sh <folder>}"
FAIL=0

LEAKED="$(find "$DIR" \( -ipath '*borrowed*' -o -ipath '*bluetoothuiservice*' -o -iname 'banner-pid-*' \) -print)"
if [ -n "$LEAKED" ]; then
  echo "error: Borrowed or BluetoothUIService paths in $DIR:" >&2; echo "$LEAKED" >&2; FAIL=1
fi

# Hashes of the borrowed files (only on the Mac that has them) and of our committed renders.
BORROWED_HASHES=""
if [ -d Resources/Borrowed ]; then
  BORROWED_HASHES="$(find Resources/Borrowed -type f -exec shasum -a 256 {} + | awk '{print $1}')"
fi
SYSTEM=/System/Library/CoreServices/BluetoothUIService.app
if [ -d "$SYSTEM" ]; then
  BORROWED_HASHES="$BORROWED_HASHES
$(find "$SYSTEM" -type f -exec shasum -a 256 {} + | awk '{print $1}')"
fi
OWN_HASHES="$(git ls-files -z Resources/AccessoryVideos | xargs -0 shasum -a 256 | awk '{print $1}')"
OWN_IMAGE_HASHES="$(git ls-files -z Resources/BreakArt | xargs -0 shasum -a 256 | awk '{print $1}')"

while IFS= read -r -d '' file; do
  hash="$(shasum -a 256 "$file" | awk '{print $1}')"
  if [ -n "$BORROWED_HASHES" ] && grep -qx "$hash" <<<"$BORROWED_HASHES"; then
    echo "error: borrowed or BluetoothUIService file in $DIR: $file" >&2; FAIL=1
  fi
  case "$file" in
    *.mp4|*.mov|*.m4v)
      if ! grep -qx "$hash" <<<"$OWN_HASHES"; then
        echo "error: video that is not one of Island's committed renders: $file" >&2; FAIL=1
      fi ;;
    *.heic|*.png|*.jpg|*.jpeg|*.webp|*.tiff)
      if ! grep -qx "$hash" <<<"$OWN_IMAGE_HASHES"; then
        echo "error: image that is not one of Island's committed break landscapes: $file" >&2; FAIL=1
      fi ;;
  esac
done < <(find "$DIR" -type f -print0)

exit "$FAIL"
