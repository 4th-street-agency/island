#!/bin/bash
# Publishes a tagged version as a GitHub release on the private repo, with its tester disk image and its notes.
#   scripts/release.sh 0.10.0
# Needs: the tag v<version> pushed, a "## <version>" section in CHANGELOG.md, and gh signed in. Builds
# dist/Island-<version>.dmg with scripts/package.sh when it is missing, and re-runs the shared assets check on the
# image before uploading, so nothing borrowed ever leaves this Mac.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?usage: scripts/release.sh <version>}"
VERSION="${VERSION#v}"
TAG="v$VERSION"
DMG="dist/Island-$VERSION.dmg"

git rev-parse -q --verify "refs/tags/$TAG" >/dev/null || { echo "error: no tag $TAG" >&2; exit 1; }
git ls-remote --exit-code --tags origin "$TAG" >/dev/null || { echo "error: $TAG is not pushed" >&2; exit 1; }

# The notes are the CHANGELOG section for this version, up to the next "## " heading.
NOTES="$(awk -v v="$VERSION" '
  $0 ~ "^## " v "( |$)" { on = 1; next }
  on && /^## / { exit }
  on { print }
' CHANGELOG.md)"
[ -n "$(tr -d '[:space:]' <<<"$NOTES")" ] || { echo "error: no \"## $VERSION\" section in CHANGELOG.md" >&2; exit 1; }

if [ ! -f "$DMG" ]; then
  [ "$(git describe --tags --exact-match HEAD 2>/dev/null)" = "$TAG" ] || {
    echo "error: $DMG is missing and HEAD is not $TAG; check out $TAG to build it" >&2; exit 1; }
  scripts/package.sh "$VERSION"
fi

MOUNT="$(mktemp -d)"
trap 'hdiutil detach "$MOUNT" -quiet >/dev/null 2>&1 || true; rmdir "$MOUNT" 2>/dev/null || true' EXIT
hdiutil attach "$DMG" -readonly -nobrowse -mountpoint "$MOUNT" -quiet
scripts/check-shared-assets.sh "$MOUNT"
BUNDLED="$(defaults read "$MOUNT/Island.app/Contents/Info" CFBundleShortVersionString)"
[ "$BUNDLED" = "$VERSION" ] || { echo "error: $DMG holds Island $BUNDLED, not $VERSION" >&2; exit 1; }
hdiutil detach "$MOUNT" -quiet

TITLE="Island $VERSION"
if gh release view "$TAG" >/dev/null 2>&1; then
  gh release edit "$TAG" --title "$TITLE" --notes "$NOTES"
  gh release upload "$TAG" "$DMG" --clobber
else
  gh release create "$TAG" "$DMG" --title "$TITLE" --notes "$NOTES" --verify-tag
fi
echo "Released $TITLE: $(gh release view "$TAG" --json url -q .url)"
