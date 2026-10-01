#!/bin/bash
# Fails if anything under the given folder (an app bundle, the disk image staging or the mounted image) came from
# Resources/Borrowed: a Borrowed path, a file byte-identical to a borrowed one, or any video that is not one of
# Island's own committed renders in Resources/AccessoryVideos.
set -euo pipefail
cd "$(dirname "$0")/.."
DIR="${1:?usage: scripts/check-shared-assets.sh <folder>}"
FAIL=0

LEAKED="$(find "$DIR" -ipath '*borrowed*' -print)"
if [ -n "$LEAKED" ]; then
  echo "error: Borrowed paths in $DIR:" >&2; echo "$LEAKED" >&2; FAIL=1
fi

# Hashes of the borrowed files (only on the Mac that has them) and of our committed renders.
BORROWED_HASHES=""
if [ -d Resources/Borrowed ]; then
  BORROWED_HASHES="$(find Resources/Borrowed -type f -exec shasum -a 256 {} + | awk '{print $1}')"
fi
OWN_HASHES="$(git ls-files -z Resources/AccessoryVideos | xargs -0 shasum -a 256 | awk '{print $1}')"

while IFS= read -r -d '' file; do
  hash="$(shasum -a 256 "$file" | awk '{print $1}')"
  if [ -n "$BORROWED_HASHES" ] && grep -qx "$hash" <<<"$BORROWED_HASHES"; then
    echo "error: borrowed file in $DIR: $file" >&2; FAIL=1
  fi
  case "$file" in
    *.mp4|*.mov|*.m4v)
      if ! grep -qx "$hash" <<<"$OWN_HASHES"; then
        echo "error: video that is not one of Island's committed renders: $file" >&2; FAIL=1
      fi ;;
  esac
done < <(find "$DIR" -type f -print0)

exit "$FAIL"
