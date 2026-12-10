# Your photos as the break background

Isaac, 2026-12-10: "for island, lets add the option to rotate images from my photos library instead of the generated
set we currently use", then "all 3 should be options" (Favorites, an album, the whole library). Design approved
2026-12-10.

## Intent

The break screen shows one of 12 bundled landscapes. Isaac wants his own photos there, a different one each break,
from the Photos library on this Mac.

## Goals

- Settings > Breaks > Break background: Landscapes, Your photos, Dimmed desktop.
- With Your photos, a source: Favorites (default), an album he picks, or the whole library.
- Only landscape-shaped images. No screenshots, videos or hidden photos.
- A different photo each break, with no repeats until the source has been shown through.
- A break never waits on Photos: the next photo is loaded when the countdown before a break starts (downloaded from
  iCloud if needed). Not ready, no access, or an empty source: that break shows a landscape.
- Photos access is asked when Your photos is chosen. Without it, Settings says so and offers Open Privacy & Security.
- The Settings break preview shows the next photo.
- The slow zoom applies to photos as it does to landscapes.

## Non-goals

- No date, place or caption on the photo. No editing or cropping choices.
- No copying photos anywhere. Island keeps only the current image (and its blurred copy) in memory.
- No shared albums or smart albums other than Favorites in the album list (user albums only).

## Constraints

- Readability needs no per-photo check: the glass (cream at 0.62 over the blurred image) keeps the ink at 4.5:1 or
  better over any image (`BreakArtTests`, behind 0 to 1).
- The hardened runtime (distribution builds) needs `com.apple.security.personal-information.photos-library`, and
  Info.plist needs `NSPhotoLibraryUsageDescription`.
- Preferences stay small: a rotation through thousands of photos cannot store its queue of identifiers.

## Approaches

1. **PhotoKit, read in place (chosen).** Island asks for Photos access and fetches Favorites, an album or the library
   when it needs the next photo. The only approach that serves all three sources and follows the library as it
   changes.
2. PHPicker, picked once and copied into Island. No permission, but a fixed set: cannot follow Favorites or the
   library.
3. A watched folder. Needs exporting from Photos, so it is not the library.

## Design

- `BreakBackground.photos` ("Your photos"), between landscapes and dimmed desktop. `PhotoSource`: favorites, album,
  library (`breaks.photos.source`), and the album's local identifier (`breaks.photos.album`).
- Rotation (`PhotoRotation`, IslandCore): a seeded shuffle of the source's candidate indices, stored as
  "seed|position|count" (`breaks.photos.rotation`). A different count (photos added or removed) or a different source
  starts a new pass with a new seed. A new pass never starts with the photo just shown.
- Candidates: images, sorted by creation date, width greater than height, without the screenshot subtype, hidden
  excluded.
- Loading: `PhotoArtProvider` (Island) prepares the next photo at `countdownStarted`, and for the Settings preview,
  with `PHImageManager` at the largest screen's pixel size, aspect fill, high quality, network allowed. The prepared
  image goes into `BreakArtLibrary` under the key "photo:<local identifier>", so `BreakArtStage` and the glass work
  unchanged.
- The break screen asks the provider for the prepared key; nil means a landscape for that break.
- Settings: the source picker, the album picker (user albums by title) when the source is album, and a status line:
  access missing (with the button), or "No landscape photos in <source>".

## Left to the builder

- Whether `PHFetchOptions` predicates can filter width, height and subtype, or the candidates are filtered by
  enumeration (off the main thread either way).
- The wording of Settings captions, within the house style (no dashes).
