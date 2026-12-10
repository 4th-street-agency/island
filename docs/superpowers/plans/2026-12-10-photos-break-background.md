# Your Photos Break Background Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A third break background, "Your photos", that rotates landscape photos from Favorites, a chosen album or the whole Photos library.

**Architecture:** Pure logic (background choice, rotation through a source, which art a break shows) lives in IslandCore with tests. The Island target reads Photos with PhotoKit, prepares the next photo ahead of the break, and hands it to the existing `BreakArtLibrary` under a "photo:" key so `BreakArtStage` and the glass need no change.

**Tech Stack:** Swift 6, SwiftUI, PhotoKit (`Photos`), Swift Testing, SwiftPM (`swift test`), `scripts/install.sh`.

**Spec:** `docs/superpowers/specs/2026-12-10-photos-break-background-design.md`

## Global Constraints

- Background options, in this order: "Landscapes", "Your photos", "Dimmed desktop".
- Photo sources: Favorites (default), an album (user albums only, picked by title), the whole library.
- Candidates: images only, width greater than height, no screenshot subtype, hidden excluded.
- The break screen never asks for Photos access and never waits on Photos. No access, an empty source or a photo not ready: that break shows a landscape.
- Photos access is asked only from Settings, when Your photos is chosen.
- Photos are never copied or written anywhere. Only the current image and its blurred copy stay in memory.
- No date, place or caption on the photo.
- Preferences stay small: the rotation is stored as one short string, never a list of identifiers.
- Copy in Settings and the changelog: no em or en dashes.
- Island workflow: TDD in IslandCore, `swift test` green, install with `bash scripts/install.sh`, record and restore `island.placements`, `island.edgeAnchors` and `rail.rings` around installs, never `island://debug?breaks=reset` or `breaks=soon`.

## Review Focus

1. Photos access denied or never asked, with Your photos chosen: breaks show landscapes and nothing prompts at break time. Pinned by `BreakArtChoiceTests.photosWithoutAPreparedPhotoFallBackToALandscape` (Task 1) and Task 2's rule that only Settings calls `requestAccess()`.
2. The chosen album was deleted, or the source has no landscape photos: landscape breaks, and Settings says "No landscape photos in <source>". Pinned by `PhotoRotationTests.anEmptySourceHasNothing` (Task 1) and Task 4's status line.
3. A library of tens of thousands of photos: fetching and filtering run off the main thread, so the break screen and Settings never stall. Task 2 Step 3 states it; the reviewer checks no PhotoKit fetch runs on the main actor.
4. Countdown turned off (`breaks.countdownLead` 0), so `countdownStarted` never fires: the next photo is still prepared, at the end of each break and when the source changes (Task 3).
5. A slow or failed iCloud download: the prepared key stays nil and that break shows a landscape. A prepared photo is taken once, so the same photo is not shown twice in a row. Pinned by `PhotoArtProvider.take()` clearing the key (Task 2) and `BreakArtChoiceTests`.

---

### Task 1: Core types: background, source, rotation, art choice

**Files:**
- Modify: `Sources/IslandCore/Breaks/BreakArt.swift` (`BreakBackground`)
- Create: `Sources/IslandCore/Breaks/PhotoArt.swift`
- Modify: `Sources/IslandCore/Settings/PrefKey.swift`, `Sources/IslandCore/Settings/SettingsPage.swift`, `Sources/Island/App/Prefs.swift`
- Test: `Tests/IslandCoreTests/PhotoArtTests.swift`; update any existing test that lists `BreakBackground.allCases` or Settings keys.

**Interfaces:**
- Produces:
  - `BreakBackground.photos` (raw value `"photos"`, title `"Your photos"`), `allCases` order landscapes, photos, dimmedDesktop.
  - `public enum PhotoSource: String, CaseIterable, Sendable { case favorites, album, library }`, `prefDefault = .favorites`, `title`: "Favorites", "An album", "All photos".
  - `PrefKey.breaksPhotosSource = "breaks.photos.source"` (control, breaks, default "favorites"), `PrefKey.breaksPhotosAlbum = "breaks.photos.album"` (control, breaks, default ""), `PrefKey.breaksPhotosRotation = "breaks.photos.rotation"` (stored, breaks, default "").
  - `public struct PhotoRotation: Equatable, Sendable` with `init(stored: String)`, `var stored: String`, `mutating func next<G: RandomNumberGenerator>(count: Int, source: String, using: inout G) -> Int?`, `mutating func peek<G: RandomNumberGenerator>(count: Int, source: String, using: inout G) -> Int?`. `source` is a key such as "favorites" or "album:<id>".
  - `public enum BreakArtChoice { static func key(background: BreakBackground, photo: String?, landscape: () -> String?) -> String? }`.
  - `public enum PhotoArt { static let keyPrefix = "photo:"; static func key(localIdentifier: String) -> String; static func localIdentifier(fromKey: String) -> String? }`.

- [ ] **Step 1: Write the failing tests** in `PhotoArtTests.swift`:

```swift
@Suite struct PhotoRotationTests {
    @Test func aPassShowsEveryPhotoOnce()            // count 10: ten nexts are a permutation of 0..<10
    @Test func peekDoesNotTake()                      // peek == the following next
    @Test func theSameStoredValueGivesTheSameOrder()  // two rotations from one stored string agree for 10 nexts
    @Test func aNewCountStartsANewPass()              // 3 nexts at count 10, then count 11: a full pass of 0..<11 follows
    @Test func aNewSourceStartsANewPass()             // "favorites" then "album:A": a full pass for album:A
    @Test func aNewPassNeverStartsWithTheLastPhoto()  // 200 seeds, count 5: the 6th next != the 5th
    @Test func anEmptySourceHasNothing()              // next(count: 0) == nil, peek(count: 0) == nil
    @Test func oneCandidateIsAlwaysIt()               // count 1: next == 0 three times
    @Test func garbageStoredStartsFresh()             // PhotoRotation(stored: "x|y") then next(count: 3) in 0..<3
    @Test func theStoredValueStaysShort()             // after nexts at count 50_000, stored.count < 80
}
@Suite struct BreakArtChoiceTests {
    @Test func landscapesTakeALandscape()             // .landscapes, photo "photo:X" -> the landscape
    @Test func photosShowThePreparedPhoto()           // .photos, photo "photo:X" -> "photo:X"
    @Test func photosWithoutAPreparedPhotoFallBackToALandscape() // .photos, nil -> the landscape
    @Test func theDimmedDesktopHasNoArt()             // .dimmedDesktop -> nil, landscape closure not called
}
@Suite struct PhotoArtKeyTests {
    @Test func keysRoundTrip()                        // key(localIdentifier: "ABC/L0/001") round trips; "alps-lake" -> nil
}
```

Use a seeded test generator (a small SplitMix64 in the test file) for every `using:`.

- [ ] **Step 2: Run** `swift test --filter "PhotoRotationTests|BreakArtChoiceTests|PhotoArtKeyTests"`. Expected: build fails, the types do not exist.

- [ ] **Step 3: Implement.** `PhotoRotation.stored` is `"source|seed|position|count|last"`. The order is a Fisher-Yates shuffle of `0..<count` driven by a SplitMix64 seeded with `seed`, recomputed on each call (no queue stored). A new pass (position reaches count, or the count or source differs from the stored one) draws a new seed from the passed generator, and if the new order starts with `last` it swaps that first element with a later one. Add the three PrefKeys to `SettingsPage` (`breaksPhotosSource`, `breaksPhotosAlbum` with the breaks controls; `breaksPhotosRotation` with the stored breaks keys) and their defaults in `Prefs.swift`.

- [ ] **Step 4: Run** `swift test`. Expected: all pass, existing settings and background tests updated for the new cases.

- [ ] **Step 5: Commit** `feat(breaks): photo rotation and the Your photos background in IslandCore`.

### Task 2: Reading Photos: library access, candidates, preparing a photo

**Files:**
- Create: `Sources/Island/Features/Breaks/PhotoArtProvider.swift`
- Modify: `Sources/Island/Features/Breaks/BreakArtView.swift` (`BreakArtLibrary`)
- Modify: `Resources/Info.plist`, `Resources/Island.entitlements`

**Interfaces:**
- Consumes: `PhotoSource`, `PhotoRotation`, `PhotoArt`, the PrefKeys from Task 1.
- Produces (`@MainActor final class PhotoArtProvider`, `static let shared`):
  - `enum Access { case allowed, notAsked, denied }`, `var access: Access`.
  - `func requestAccess() async -> Access` (Settings only).
  - `func albums() async -> [(id: String, title: String)]` (user albums, sorted by title).
  - `func prepare()`: loads the next photo for the current source in the background; does nothing unless access is allowed.
  - `func take() -> String?`: the prepared "photo:<id>" key, cleared on return, so it is shown once.
  - `func peekKey() -> String?`: the prepared key without taking it (Settings preview).
  - `@Published var status: Status` with `enum Status { case ready, empty(PhotoSource), noAccess, loading }` for Settings.
  - `BreakArtLibrary.store(_ image: NSImage, key: String)`, and `load` resolving "photo:" keys from what was stored (no bundle lookup).

- [ ] **Step 1: Add** `NSPhotoLibraryUsageDescription` = "Island shows photos from your library on the break screen. It never changes or copies them." to `Info.plist`, and `com.apple.security.personal-information.photos-library` to `Island.entitlements` with a comment like its neighbours.

- [ ] **Step 2: Implement candidates** with `PHFetchOptions` (images, `creationDate` ascending, `includeHiddenAssets = false`). Favorites: `.smartAlbumFavorites`. Album: the stored local identifier; missing album means no candidates. Library: `PHAsset.fetchAssets(with: .image, options:)`. Filter width greater than height and no `.photoScreenshot` subtype, by predicate if PhotoKit accepts it, else by enumeration.

- [ ] **Step 3: Implement `prepare()`.** Fetching, filtering and the rotation step run off the main actor; save the new `breaks.photos.rotation` on the main actor. Request the image with `PHImageManager.default().requestImage` at the largest `NSScreen` frame times its backing scale, `.aspectFill`, `deliveryMode = .highQualityFormat`, `isNetworkAccessAllowed = true`. On success, `BreakArtLibrary.store` it and set the prepared key; on failure leave it nil. A newer `prepare()` replaces an older one still loading (generation counter).

- [ ] **Step 4: Verify** `swift build` and `bash scripts/install.sh` (prefs recorded and restored). Island launches; no Photos prompt appears at launch.

- [ ] **Step 5: Commit** `feat(breaks): read and prepare photos from the Photos library`.

### Task 3: Breaks use the prepared photo

**Files:**
- Modify: `Sources/Island/Features/Breaks/BreakScreen.swift` (`show()`)
- Modify: `Sources/Island/Features/Breaks/BreaksFeature.swift` (`handle(_:now:)`)

**Interfaces:**
- Consumes: `BreakArtChoice.key`, `PhotoArtProvider.shared.take()` and `prepare()`.

- [ ] **Step 1: In `show()`**, replace the slug choice with `BreakArtChoice.key(background:photo:landscape:)`, passing `PhotoArtProvider.shared.take()` only when the background is `.photos`, and `BreakArtPicker.shared.next()` as the landscape. Keep the existing `BreakArtLibrary.image(...) != nil` guard.

- [ ] **Step 2: In `handle`**, call `PhotoArtProvider.shared.prepare()` on `.countdownStarted` and when a break ends, only while the background is `.photos`. Also call it when `breaks.background`, `breaks.photos.source` or `breaks.photos.album` changes (where the feature already syncs prefs).

- [ ] **Step 3: Verify** `swift test` green, `bash scripts/install.sh`. With background Landscapes, a practice break (`island://debug?breaks=now&seconds=5`, only while Isaac is idle) still shows a landscape.

- [ ] **Step 4: Commit** `feat(breaks): show the prepared photo on the break screen`.

### Task 4: Settings

**Files:**
- Modify: `Sources/Island/Settings/BreaksSettings.swift`, `Sources/Island/Settings/SettingsPreviews.swift`

**Interfaces:**
- Consumes: `PhotoArtProvider` (`access`, `requestAccess()`, `albums()`, `status`, `peekKey()`, `prepare()`), `PhotoSource`.

- [ ] **Step 1: Break screen group.** Under "Break background", when it is Your photos: a "Photos from" picker (`PhotoSource` titles); when the source is An album, an "Album" picker from `albums()`; a status row: no access shows "Island can't see your photos." with an "Open Privacy & Security" button (`x-apple.systempreferences:com.apple.preference.security?Privacy_Photos`); `.empty(source)` shows "No landscape photos in <source title>. Breaks show landscapes until there are some." Choosing Your photos with access not asked calls `requestAccess()`. "Slowly zoom the landscape" becomes "Slowly zoom the image" and is enabled for Landscapes and Your photos.

- [ ] **Step 2: Preview.** In `SettingsPreviews`, with Your photos, show `peekKey()` when there is one, else a peeked landscape.

- [ ] **Step 3: Verify** `swift build`, then the offscreen render (`/Applications/Island.app/Contents/MacOS/Island --render-settings`, as used for earlier pages) shows the three background options. Update `SettingsPagesTests` if it lists the breaks keys.

- [ ] **Step 4: Commit** `feat(settings): Your photos background, its source and album`.

### Task 5: Changelog and end-to-end check

**Files:**
- Modify: `CHANGELOG.md` (`## Unreleased`)

- [ ] **Step 1:** Add: "Breaks can show your own photos. In Settings, Breaks, Break background, choose Your photos, then Favorites, an album or all photos. Island uses landscape photos only, skips screenshots, and never copies or changes them."
- [ ] **Step 2:** `swift test` green; `bash scripts/install.sh`; prefs restored.
- [ ] **Step 3:** Isaac chooses Your photos in Settings himself (the Photos prompt is his to answer). Then, while he is idle, one practice break per source shows a photo; with access declined, a landscape.
- [ ] **Step 4: Commit** `docs: Your photos in the changelog`.
