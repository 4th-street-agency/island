# Trackpad Edge Controls Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One finger sliding along the right edge of the trackpad sets the output volume, the left edge sets brightness, and optional corner taps toggle Play/Pause and Mute, with the island's existing HUD showing the result. A dedicated Trackpad Settings page configures it.

**Architecture:** IslandCore gets the pure logic, written test first: `TrackpadOptions` (the settings, clamped), `TrackpadEdgeZones` (hit testing), `TrackpadLevel` (travel to level), and `TrackpadGestureRecognizer` (frames in, actions out). The Island target gets `MultitouchBridge`, which reads raw touches from the private MultitouchSupport framework with `dlopen`, the same way `DisplayBrightness` loads DisplayServices. It also gets `TrackpadFeature`, which feeds frames to the recognizer and applies each action through the existing `AudioOutput`, `DisplayBrightness`, `MediaFeature.send(.togglePlayPause)` and a new `HUDFeature.showIslandChange(_:)` built on the HUD's existing "Island set this level" bookkeeping. While a slide owns the finger, the pointer is detached and is reattached on every exit path.

**Tech Stack:** Swift 6, SwiftPM (IslandCore library and Island executable), SwiftUI and AppKit, CoreAudio, IOKit, private MultitouchSupport via `dlopen`/`dlsym`, and Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-13-trackpad-edge-controls-design.md` (builds on the Volume and brightness HUD in `Sources/Island/Features/HUD`).

## Global Constraints

- Coordinates are normalized trackpad space: x 0 (left) to 1 (right), y 0 (bottom, nearest the user) to 1 (top, nearest the keyboard).
- Zones:
  - Right edge: `x >= 1 - edgeWidth` and `0.12 <= y <= 0.88`.
  - Left edge: `x <= edgeWidth` and `0.12 <= y <= 0.88`.
  - Top-left corner: `x <= 0.12` and `y >= 0.88`.
  - Top-right corner: `x >= 0.88` and `y >= 0.88`.
- edgeWidth: default 0.08, range 0.05 to 0.15. Sensitivity: default 1.0, range 0.5 to 2.0.
- Slide engages only when:
  - the finger lands in an enabled edge zone;
  - it is the only contact;
  - vertical travel reaches 0.04 while horizontal travel stays under half the vertical travel.
- Once engaged, the slide owns the finger until lift, even outside the zone. The level is `start + (y - engageY) * sensitivity`, clamped to 0 to 1, continuous with no snapping.
- Tap: one contact lands in an enabled corner, lifts within 250 ms, and moves less than 0.02 in total, with no other contact during it.
- Two or more contacts at any time cancel any candidate or active gesture. A button press also cancels any candidate.
- Pointer: `CGAssociateMouseAndMouseCursorPosition(0)` on engage, and `(1)` on every exit path. The exit paths are lift, cancel, second contact, button down, watchdog, settings change, sleep, device rescan, feature stop and app quit.
- Defaults:
  - FeatureSwitch `trackpad` off.
  - `trackpad.volume` on, `trackpad.brightness` on.
  - `trackpad.tapPlayPause` off, `trackpad.tapMute` off.
  - `trackpad.sensitivity` 1.0, `trackpad.edgeWidth` 0.08.
  - Changes apply live.
- UI copy: labels only. No captions, helper text, eyebrow labels or page summary on the Trackpad page (Isaac's build standard: Linear and Apple Notes simplicity). No em or en dashes anywhere.
- Private API: if the framework or any symbol is missing, the feature does nothing and never crashes. Positions outside 0 to 1 are dropped.
- The MultitouchSupport callback thread does no UI work. It copies plain values and hops to the main actor.
- Not in the welcome tour. No change to the existing HUD look, media keys or system HUD suppression.
- Workflow:
  - Work only in `/Users/isaacwinters/island-trackpad` on `feat/trackpad-edge-controls`.
  - Write tests first in IslandCore.
  - The final gate is `swift build`, `swift test` and `bash scripts/build-app.sh`, all passing.
  - Never use pkill or killall; stop processes only by exact PID.
  - Do not run `scripts/install.sh` or launch the app without Isaac's go-ahead.

## Review Focus

1. **A stuck pointer.** If touch frames stop arriving mid-slide (the Magic Trackpad is unplugged, the MT thread stalls or a lift frame is lost), the slide releases within 1.5 s (`slideWatchdog`) and the pointer moves again. Pinned by `TrackpadRecognizerTests.aSilentSlideReleasesAfterTheSlideWatchdog` (Task 3), plus the feature's 0.1 s tick timer and the reattach in `stop()` (Task 5).
2. **A palm while typing.** A large contact landing in the edge, or a palm plus a finger, never engages and never taps. Pinned by `palmContactIsIgnored` and `palmAndFingerCancel` (Task 3).
3. **A finger already in the edge zone when a second finger joins to scroll.** The gesture cancels, and the remaining finger cannot start a slide until every finger has lifted. Pinned by `secondContactCancelsAndBlocksUntilAllLift` (Task 3).
4. **Settings changed mid-slide.** Turning the edge off, or turning the feature off, while a slide is engaged releases it at once and reattaches the pointer. Pinned by `disablingTheActiveEdgeReleases` (Task 3) and Task 5's `syncWithPrefs` rule.
5. **No software volume or brightness.** An output without software volume (HDMI) or no adjustable display means the slide engages but changes nothing, shows no HUD and never detaches the pointer, so the cursor keeps moving. Task 5 Step 3 states the rule; the reviewer checks that `begin` returns nil, that `detachPointer()` runs only with a target, and that release (which always reattaches) still runs harmlessly.

---

### Task 1: Settings: switch, page, keys, options and the Trackpad page

**Files:**
- Modify:
  - `Sources/IslandCore/Settings/FeatureSwitch.swift`, `Sources/IslandCore/Settings/SettingsPage.swift`, `Sources/IslandCore/Settings/PrefKey.swift`
  - `Sources/Island/App/Prefs.swift`
  - `Sources/Island/Settings/SettingsComponents.swift` (header, `SliderRow`)
  - `Sources/Island/Settings/SettingsPages.swift` (new `TrackpadSettings` view after `HUDSettings`)
  - `Sources/Island/Settings/SettingsView.swift`
- Create: `Sources/IslandCore/Trackpad/TrackpadOptions.swift`
- Test:
  - `Tests/IslandCoreTests/FeatureSwitchTests.swift`, `Tests/IslandCoreTests/SettingsPagesTests.swift`
  - new `Tests/IslandCoreTests/TrackpadOptionsTests.swift`

**Interfaces:**
- Produces:
  - `FeatureSwitch.trackpad`:
    - order `.nowPlaying, .calendar, .agents, .breaks, .timer, .tray, .clipboard, .capture, .hud, .trackpad, .power`;
    - `title` "Trackpad", `prefKey` `.featureTrackpad`, `tabs` `[]`, `page` `.trackpad`.
  - `SettingsPage.trackpad`:
    - order `... .capture, .hud, .trackpad, .power, .about`;
    - `title` "Trackpad", `symbol` "hand.point.up.left.fill", `tintHex` "#A2845E";
    - `summary` "" (the only empty one).
  - `PrefKey` cases:
    - `featureTrackpad = "feature.trackpad"`, placed `.control(.general)`;
    - `trackpadVolume = "trackpad.volume"`, `trackpadBrightness = "trackpad.brightness"`;
    - `trackpadTapPlayPause = "trackpad.tapPlayPause"`, `trackpadTapMute = "trackpad.tapMute"`;
    - `trackpadSensitivity = "trackpad.sensitivity"`, `trackpadEdgeWidth = "trackpad.edgeWidth"`.
    - The six `trackpad.*` keys are all `.control(.trackpad)`.
  - `public struct TrackpadOptions: Equatable, Sendable`:
    - stored properties: `var volume: Bool`, `brightness: Bool`, `tapPlayPause: Bool`, `tapMute: Bool`, `sensitivity: Double`, `edgeWidth: Double`;
    - `static let defaults` (true, true, false, false, 1.0, 0.08);
    - `static let sensitivityRange: ClosedRange<Double> = 0.5...2.0`, `static let edgeWidthRange: ClosedRange<Double> = 0.05...0.15`;
    - `init(volume:brightness:tapPlayPause:tapMute:sensitivity:edgeWidth:)` clamps both numbers into their ranges (NaN becomes the default);
    - `var anyEnabled: Bool` (any of the four toggles).

- [ ] **Step 1: Write the failing tests**
  - `FeatureSwitchTests.theSwitchesRunInTheSettingsOrder`: the new order, and titles `[..., "Volume and brightness", "Trackpad", "Power and AirPods"]`.
  - `FeatureSwitchTests.eachSwitchOwnsItsTabsAndPage`: `.trackpad` has tabs `[]` and page `.trackpad`.
  - `SettingsPagesTests.pagesRunInTheSidebarOrder`: the new order and title "Trackpad".
  - `SettingsPagesTests.everyPageHasAnIconATintAndOneSentence`: change the rule to `page == .trackpad ? page.summary.isEmpty : (one sentence as today)`.
  - `SettingsPagesTests.eachControlIsOnThePageThatOwnsItsFeature`: `.general` gains `.featureTrackpad`, and `.trackpad: [.trackpadVolume, .trackpadBrightness, .trackpadTapPlayPause, .trackpadTapMute, .trackpadSensitivity, .trackpadEdgeWidth]`.
  - New `@Test func trackpadKeysUseTheirPrefix()`: every key on `.trackpad` has `rawValue.hasPrefix("trackpad.")`.
  - `TrackpadOptionsTests`:
    - `defaultsMatchTheSpec`
    - `numbersAreClampedIntoTheirRanges`: 0.1 to 0.5, 3 to 2.0, edge 0.01 to 0.05, edge 0.4 to 0.15
    - `nanFallsBackToTheDefault`
    - `anyEnabledIsFalseOnlyWhenAllFourAreOff`
- [ ] **Step 2: Run** `swift test --filter "FeatureSwitchTests|SettingsPagesTests|TrackpadOptionsTests"`. Expected: the build fails because the new cases do not exist.
- [ ] **Step 3: Implement the core.** Add the Interfaces above. In `Prefs.registerDefaults` add:
  - `.featureTrackpad: false`, `.trackpadVolume: true`, `.trackpadBrightness: true`;
  - `.trackpadTapPlayPause: false`, `.trackpadTapMute: false`;
  - `.trackpadSensitivity: 1.0`, `.trackpadEdgeWidth: 0.08`.

  Add `static func trackpadOptions() -> TrackpadOptions` to `Prefs`, which reads the six keys through the clamping init.
- [ ] **Step 4: Implement the page.**
  - `SettingsPageView.header` shows the summary `Text` only when `!page.summary.isEmpty`.
  - Add `struct SliderRow: View` to `SettingsComponents.swift`: `title`, `@Binding value: Double`, `range: ClosedRange<Double>`. It is a `SettingsRow(title:)` whose accessory is a `Slider` with hidden labels, `.controlSize(.small)`, 180 pt wide, and no value text.
  - Add `struct TrackpadSettings: View` to `SettingsPages.swift`: `SettingsPageView(page: .trackpad)` with one `SettingsGroup` without a title, using `@AppStorage` for the six keys, in this order:
    - `ToggleRow(title: "Volume (right edge)")`
    - `ToggleRow(title: "Brightness (left edge)")`
    - `ToggleRow(title: "Play/Pause (top-left tap)")`
    - `ToggleRow(title: "Mute (top-right tap)")`
    - `SliderRow(title: "Sensitivity", range: TrackpadOptions.sensitivityRange)`
    - `SliderRow(title: "Edge width", range: TrackpadOptions.edgeWidthRange)`
  - No captions, no preview, no group titles.
  - `SettingsView` routes `case .trackpad: TrackpadSettings()`.
- [ ] **Step 5: Run** `swift test` and `swift build`. Expected: all tests pass and the build is clean.
- [ ] **Step 6: Commit** `feat(trackpad): Trackpad settings page, feature switch and options`.

### Task 2: Core: zones and level mapping

**Files:**
- Create: `Sources/IslandCore/Trackpad/TrackpadEdgeZones.swift`, `Sources/IslandCore/Trackpad/TrackpadLevel.swift`
- Test: `Tests/IslandCoreTests/TrackpadZonesTests.swift`

**Interfaces:**
- Consumes: `TrackpadOptions` (Task 1).
- Produces:
  - `public enum TrackpadEdge: Sendable, Equatable { case left, right }`
  - `public enum TrackpadCorner: Sendable, Equatable { case topLeft, topRight }`
  - `public enum TrackpadZone: Sendable, Equatable { case edge(TrackpadEdge), corner(TrackpadCorner) }`
  - `public enum TrackpadEdgeZones`:
    - `static let endDeadZone = 0.12`, `static let cornerSize = 0.12`;
    - `static func zone(x: Double, y: Double, edgeWidth: Double) -> TrackpadZone?` checks corners first, then edges, using the Global Constraints bounds (inclusive);
    - `static func zone(x:y:options:) -> TrackpadZone?` returns nil for a zone whose toggle is off: right needs `volume`, left needs `brightness`, topLeft needs `tapPlayPause`, topRight needs `tapMute`.
  - `public enum TrackpadLevel`:
    - `static func level(start: Double, travel: Double, sensitivity: Double) -> Double`: `start + travel * sensitivity`, clamped to 0 to 1;
    - `static let applyStep = 0.002`;
    - `static func shouldApply(previous: Double?, next: Double) -> Bool`: true when `previous` is nil, when `abs(next - previous) >= applyStep`, or when `next` is exactly 0 or 1 and differs from `previous`.

- [ ] **Step 1: Write the failing tests** in `@Suite("Trackpad zones")`:
  - `rightEdgeBoundaries`: width 0.08:
    - `(0.92, 0.5)` gives right, `(0.919, 0.5)` gives nil;
    - `(1.0, 0.12)` gives right, `(1.0, 0.119)` gives nil, `(1.0, 0.88)` gives right.
  - `leftEdgeBoundaries`: `(0.08, 0.5)` gives left, `(0.081, 0.5)` gives nil.
  - `edgeWidthScales`: at width 0.15, `(0.86, 0.5)` gives right; at 0.05, `(0.94, 0.5)` gives nil.
  - `cornersWinOverEdges`: `(0.0, 0.95)` gives topLeft, `(0.95, 0.95)` gives topRight, `(0.5, 0.95)` gives nil.
  - `bottomEndIsDead`: `(0.0, 0.05)` and `(1.0, 0.05)` give nil, since there is no bottom corner action.
  - `disabledZonesAreNil`: with `TrackpadOptions.defaults`, `(0.95, 0.95)` gives nil (taps off by default) and `(0.95, 0.5)` gives right; with volume off, `(0.95, 0.5)` gives nil.
  - `levelFollowsTravel`: `level(start: 0.5, travel: 0.25, sensitivity: 1)` is 0.75; at sensitivity 2.0 it is 1.0 (clamped); `(0.5, -0.3, 1)` is 0.2; `(0.1, -0.5, 1)` is 0.
  - `applyStepThrottles`: `shouldApply(previous: 0.5, next: 0.501)` is false, `(0.5, 0.503)` is true, `(nil, 0.5)` is true, `(0.999, 1.0)` is true.
- [ ] **Step 2: Run** `swift test --filter "Trackpad zones"`. Expected: the build fails because the types are missing.
- [ ] **Step 3: Implement** the Interfaces above.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(trackpad): edge zones and level mapping in IslandCore`.

### Task 3: Core: gesture recognizer

**Files:**
- Create: `Sources/IslandCore/Trackpad/TrackpadGestureRecognizer.swift`
- Test: `Tests/IslandCoreTests/TrackpadRecognizerTests.swift`

**Interfaces:**
- Consumes: `TrackpadOptions`, `TrackpadEdgeZones.zone(x:y:options:)`, `TrackpadEdge`, `TrackpadCorner` (Tasks 1 and 2).
- Produces:
  - `public struct TrackpadContact: Equatable, Sendable { id: Int32; x: Double; y: Double; size: Double }`. `size` is the raw major axis from the bridge. Only touching contacts are passed.
  - `public struct TrackpadFrame: Equatable, Sendable { contacts: [TrackpadContact]; time: TimeInterval }`, with time in seconds.
  - `public enum TrackpadAction: Equatable, Sendable { case engage(TrackpadEdge), slide(TrackpadEdge, travel: Double), release, tap(TrackpadCorner) }`. `travel` is `y - engageY`.
  - `public struct TrackpadGestureRecognizer: Sendable`, with constants:
    - `static let slideTravel = 0.04`, `horizontalRatio = 0.5`;
    - `tapMaxDuration: TimeInterval = 0.25`, `tapMaxMovement = 0.02`;
    - `palmSize = 16.0`, `watchdog: TimeInterval = 0.3`.

    and these members:
    - `init(options: TrackpadOptions)`
    - `mutating func handle(_ frame: TrackpadFrame) -> [TrackpadAction]`
    - `mutating func buttonDown() -> [TrackpadAction]`
    - `mutating func tick(now: TimeInterval) -> [TrackpadAction]`
    - `mutating func update(options: TrackpadOptions) -> [TrackpadAction]`
    - `mutating func reset() -> [TrackpadAction]`
    - `var isSliding: Bool`
  - Every method that ends an engaged slide returns `[.release]`. A cancelled candidate returns `[]`.
- State machine, which the tests do not fully determine:
  - States: `idle`, `slideCandidate(id, edge, landX, landY)`, `sliding(id, edge, engageY)`, `tapCandidate(id, corner, landX, landY, landTime, maxMove)`, `blocked`.
  - **idle:** on a frame with exactly one contact (`size <= palmSize`), the zone at the landing point decides: an edge gives `slideCandidate`, a corner gives `tapCandidate`, anything else gives `blocked` until the frame is empty. That stops a finger that landed mid pad from sliding into a zone.
  - **Any state:** two or more contacts, or any contact above `palmSize`, ends a slide with `.release` and moves to `blocked`.
  - **blocked:** returns to idle only on a frame with zero contacts.
  - **slideCandidate:** when the contact lifts, go to idle. Once `abs(dy) >= slideTravel` and `abs(dx) < horizontalRatio * abs(dy)`, emit `.engage(edge)` and go to `sliding` with `engageY` set to the current y. Once `abs(dx) >= slideTravel` first, go to `blocked`.
  - **sliding:** each frame with the same id emits `.slide(edge, travel: y - engageY)`. When the contact lifts (absent, or the frame is empty), emit `.release` and go to idle.
  - **tapCandidate:** track the largest movement from the landing point. When the contact lifts with `time - landTime <= tapMaxDuration` and movement `< tapMaxMovement`, emit `.tap(corner)`. Otherwise do nothing. Either way go to idle.
  - **buttonDown:** cancels any candidate (to `blocked`) and releases a slide.
  - **tick:** releases a slide, or drops a candidate, whose last frame is older than `watchdog`.
  - **update(options:):** stores the options. When the active slide's edge or the candidate's zone is now disabled, it releases or cancels.
  - **reset:** releases a slide and goes to idle.

- [ ] **Step 1: Write the failing tests** in `@Suite("Trackpad recognizer")`. Use a helper `f(_ t: Double, _ contacts: (Int32, Double, Double)...)`, with size 8. All options are on unless stated.
  - `slideEngagesAfterVerticalTravel`: land `(1, 0.96, 0.40)`; at y 0.43 the result is `[]`; at y 0.44 it is `[.engage(.right)]`; at y 0.50 it is `[.slide(.right, travel: 0.06)]` (to 1e-9).
  - `horizontalDriftBeforeEngageCancels`: land `(0.96, 0.4)`, then move to `(0.90, 0.42)`: nothing ever engages, even after a later y of 0.6.
  - `slideKeepsTheFingerOutsideTheZone`: engage, move to `(0.5, 0.7)`: the result is `.slide(.right, travel: 0.26)`.
  - `liftReleases`: engage, then an empty frame gives `[.release]` and `isSliding == false`.
  - `landingOutsideNeverEngages`: land at `(0.5, 0.4)` and slide to `(0.96, 0.7)`: no action.
  - `deadZoneNeverEngages`: land at `(0.96, 0.05)` and slide up to 0.5: no action.
  - `secondContactCancelsAndBlocksUntilAllLift`:
    - engage, then a frame with two contacts gives `[.release]`;
    - the frame after it, back to one contact moving 0.1, gives nothing;
    - after an empty frame, a new landing works.
  - `secondContactBeforeEngageCancelsQuietly`: a candidate, then two contacts, gives `[]`.
  - `palmContactIsIgnored`: one contact of size 20 at `(0.96, 0.4)` moving 0.2 gives nothing.
  - `palmAndFingerCancel`: a finger in the zone plus a palm gives nothing.
  - `tapFires`: land `(1, 0.05, 0.95)` at t 0, lift at t 0.2 after moving 0.01: `[.tap(.topLeft)]`.
  - `slowTapIsNoTap`: lift at t 0.26 gives `[]`.
  - `movedTapIsNoTap`: moves 0.03 before lifting gives `[]`.
  - `tapWithSecondContactIsNoTap`.
  - `disabledCornerIgnored`: with `tapMute` off, a tap at `(0.95, 0.95)` gives `[]`.
  - `buttonDownCancelsCandidateAndReleasesSlide`: a candidate, then `buttonDown()` gives `[]` and a later travel never engages; while sliding, `buttonDown()` gives `[.release]`.
  - `aSilentSlideReleasesAfterTheWatchdog`: last frame at t 1.0 while sliding: `tick(now: 1.2)` gives `[]`, then `tick(now: 1.31)` gives `[.release]`.
  - `disablingTheActiveEdgeReleases`: sliding right, then `update(options:)` with volume off gives `[.release]`; with brightness off instead, it gives `[]`.
  - `resetReleasesOnlyWhenSliding`.
- [ ] **Step 2: Run** `swift test --filter "Trackpad recognizer"`. Expected: the build fails.
- [ ] **Step 3: Implement** the state machine above.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(trackpad): gesture recognizer state machine in IslandCore`.

### Task 4: MultitouchSupport bridge

**Files:**
- Create: `Sources/Island/Features/Trackpad/MultitouchBridge.swift`

**Interfaces:**
- Consumes: `TrackpadContact`, `TrackpadFrame` (Task 3).
- Produces: `final class MultitouchBridge: @unchecked Sendable` with:
  - `static let isAvailable: Bool`: the framework opened and all symbols resolved.
  - `init(onFrame: @escaping @MainActor (TrackpadFrame) -> Void)`.
  - `func start() -> Int`: the number of trackpads started; 0 when unavailable.
  - `func stop()`: idempotent.
  - `func rescan()`: stop, then start.
  - Device connect and disconnect watching starts in `start()` and ends in `stop()`.

- [ ] **Step 1: Load the framework** from `/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport` with `dlopen(RTLD_LAZY)`, following `DisplayBrightness` in `HUDFeature.swift`: one private static `let` per symbol, cast with `unsafeBitCast`. Symbols and C signatures (`MTDeviceRef` is `UnsafeMutableRawPointer`):
  - `MTDeviceCreateList() -> Unmanaged<CFArray>?`
  - `MTRegisterContactFrameCallback(MTDeviceRef, MTContactCallback)`, `MTUnregisterContactFrameCallback(MTDeviceRef, MTContactCallback)`
  - `MTDeviceStart(MTDeviceRef, Int32)` (pass 0), `MTDeviceStop(MTDeviceRef)`
  - `MTDeviceGetFamilyID(MTDeviceRef, UnsafeMutablePointer<Int32>) -> Int32`. This one is optional: when it is missing, keep every device.
  - `MTContactCallback = @convention(c) (MTDeviceRef?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32` (device, touches, count, timestamp, frame).
- [ ] **Step 2: Read touches.** Read the touch records from the raw pointer with this layout. It is community documented, not Apple's; read only these fields.

  ```swift
  struct MTPoint { var x: Float; var y: Float }
  struct MTVector { var position: MTPoint; var velocity: MTPoint }
  struct MTTouch {
      var frame: Int32; var timestamp: Double; var identifier: Int32; var state: Int32
      var fingerID: Int32; var handID: Int32; var normalized: MTVector; var size: Float; var zero1: Int32
      var angle: Float; var majorAxis: Float; var minorAxis: Float; var absolute: MTVector
      var zero2: Int32; var zero3: Int32; var density: Float
  }
  ```

  For each touch:
  - Keep `state == 3 || state == 4` (make touch, touching).
  - Drop a touch whose position is non finite or outside 0 to 1.
  - Map it to `TrackpadContact(id: identifier, x: Double(position.x), y: Double(position.y), size: Double(majorAxis))`.

  The timestamp comes from the callback's `Double`. The C callback is a global function. It routes through a lock-guarded static `weak var current: MultitouchBridge?` and calls `DispatchQueue.main.async { MainActor.assumeIsolated { onFrame(frame) } }`. It does no other work on that thread.
- [ ] **Step 3: Choose devices.** Take every device from `MTDeviceCreateList` except family IDs 112 and 113 (Magic Mouse). Register the callback and start each device; keep the refs and the retained array. `stop()` unregisters, stops and releases all of them.
- [ ] **Step 4: Watch for plugging.**
  - Use `IOServiceAddMatchingNotification` on an `IONotificationPortCreate` port, run on the main run loop, with `IOServiceMatching("AppleMultitouchDevice")`.
  - Watch both `kIOFirstMatchNotification` and `kIOTerminatedNotification`, and drain each iterator.
  - On an event after the initial drain, call a debounced (0.5 s) `rescan()` on main.
  - Log the device count with `Logger(subsystem: "com.4thstreet.island", category: "trackpad")`. Never log per frame.
- [ ] **Step 5: Verify** with `swift build`. Expected: clean, with no Swift 6 concurrency errors.
- [ ] **Step 6: Commit** `feat(trackpad): MultitouchSupport bridge loaded with dlopen`.

### Task 5: TrackpadFeature, HUD hook, wiring and the final gate

**Files:**
- Create: `Sources/Island/Features/Trackpad/TrackpadFeature.swift`
- Modify:
  - `Sources/Island/Features/HUD/HUDFeature.swift` (`showIslandChange`)
  - `Sources/Island/App/AppModel.swift` (construct, register, `sendMedia`)
  - `Sources/Island/App/AppDelegate.swift` (`applicationWillTerminate`)
  - `Sources/Island/App/DebugRouter.swift`
  - `CHANGELOG.md`

**Interfaces:**
- Consumes:
  - `MultitouchBridge` (Task 4), `TrackpadGestureRecognizer` and `TrackpadAction` (Task 3), `TrackpadLevel` (Task 2), `Prefs.trackpadOptions()` (Task 1).
  - `AudioOutput.defaultDevice/volume/isMuted/canSetVolume/canMute/setVolume/setMuted`, `DisplayBrightness.level/canChange/set`, `MediaFeature.send(.togglePlayPause)`, `MediaKeyTap.Change`.
- Produces:
  - `HUDFeature.showIslandChange(_ change: MediaKeyTap.Change)`. It always records `lastVolume`/`lastMuted` (volume) or `lastBrightness[display]` (brightness), so the CoreAudio listener and the brightness poll do not show the value again. Then it calls the existing private `show(title:level:symbol:muted:)` with the same title, symbol and subtitle as `keyTapChanged`. `keyTapChanged` keeps its `running` guard and delegates to the same body.
  - `@MainActor final class TrackpadFeature: IslandFeature` with `init(hud: HUDFeature)`, `var sendMedia: ((MediaCommand) -> Void)?`, `func stop()`, and `func debugSlide(edge: TrackpadEdge, from: Double, to: Double)`.

- [ ] **Step 1: The HUD hook.** Add `showIslandChange` as specified. It shows even while the HUD feature is off: the slide's only feedback is the island HUD.
- [ ] **Step 2: Lifecycle in `TrackpadFeature.syncWithPrefs()`.**
  - `want = FeatureSwitch.trackpad.isOn && options.anyEnabled && MultitouchBridge.isAvailable`.
  - Starting does three things:
    - it starts the bridge;
    - it starts an `NSEvent.addGlobalMonitorForEvents` and an `addLocalMonitorForEvents` on `[.leftMouseDown, .rightMouseDown, .otherMouseDown]` that call `recognizer.buttonDown()`;
    - it starts a 0.1 s repeating `Timer` that calls `recognizer.tick(now: ProcessInfo.processInfo.systemUptime)`. MT timestamps share the uptime clock.
  - It also observes `NSWorkspace.willSleepNotification` (reset, release, then stop the bridge) and `didWakeNotification` (rescan).
  - When running, it always calls `recognizer.update(options:)` with fresh options and applies the result.
  - When `want` turns false it calls `stop()`.
  - `stop()` runs `apply(recognizer.reset())`, stops the bridge, removes the monitors, the timer and the observers, and calls `reattachPointer()` even if nothing was engaged. It is idempotent.
- [ ] **Step 3: Apply actions** in a single `apply(_ actions: [TrackpadAction])`.
  - **`.engage(edge)`:**
    - Calls `begin(edge) -> (target, start: Double)?`. It returns nil, and the slide changes nothing, when there is no settable target.
    - Volume target: the default device if `canSetVolume`, starting at `volume(of:)`.
    - Brightness target: the active built-in display (`CGDisplayIsBuiltin`) if `DisplayBrightness.canChange`, else `CGMainDisplayID()` if it can change, starting at its `level(of:)`.
    - Then `detachPointer()`, only when `begin` returned a target. With nothing to change the pointer stays attached, and the release that follows is harmless.
  - **`.slide(edge, travel)`:**
    - Computes `TrackpadLevel.level(start:travel:sensitivity:)` and applies it only if `shouldApply(previous: lastApplied, next:)`.
    - Volume: `setVolume`; if it was muted, the finger is moving up (`travel > 0`), the level is above 0 and `canMute`, `setMuted(false)`. Then `hud.showIslandChange(.volume(level, muted: isMuted))`.
    - Brightness: `DisplayBrightness.set`, then `hud.showIslandChange(.brightness(read back level, display:))`, the level `DisplayBrightness.level(of:)` reports, else the one set.
  - **`.release`:** `reattachPointer()` and clears the slide target and `lastApplied`.
  - **`.tap(.topLeft)`:** `sendMedia?(.togglePlayPause)`, which is false when Now Playing's bridge is not running; then the system Play/Pause media key is posted instead (`SystemMediaKey`), only if `CGPreflightPostEventAccess()` already allows it, never prompting.
  - **`.tap(.topRight)`:** on the default device with `canMute`, toggle mute and show `.volume(volume, muted: newMuted)`.
  - `detachPointer()` and `reattachPointer()` call `CGAssociateMouseAndMouseCursorPosition(0 / 1)` and track a `pointerDetached` flag; `reattachPointer()` always calls `(1)`.
  - Bridge frames go to `apply(recognizer.handle(frame))`.
- [ ] **Step 4: Wire it up.**
  - In `AppModel.init`: `self.trackpad = TrackpadFeature(hud: hud)`, then `register(trackpad)` after `register(hud)`, and `trackpad.sendMedia = { [weak self] in self?.media.send($0) }`.
  - `applicationWillTerminate` calls `model.trackpad.stop()` before `SystemHUDSuppressor.shared.disable()`.
  - Add a `DebugRouter` route: `island://debug?trackpad=slide&edge=left|right&from=<0..1>&to=<0..1>` calls `trackpad.debugSlide`. That feeds synthetic frames (land in the zone at y `from`, step to `to` over 20 frames at 10 ms, then lift) through `handle`, so the HUD and the pointer pairing can be checked without hardware.
- [ ] **Step 5: Changelog.** Under `## Unreleased` in `CHANGELOG.md` (create the heading above `## 0.10.12`), add: "Trackpad controls: slide one finger along the right edge of the trackpad for volume and the left edge for brightness, with optional corner taps for Play/Pause and Mute. Turn it on in Settings, General, Features, then set it up on the new Trackpad page."
- [ ] **Step 6: Final gate**, run once:
  - `swift build`: clean.
  - `swift test`: all pass, which is the 1112 at dc83905 plus the new tests.
  - `bash scripts/build-app.sh`: it prints `Built build/Island.app`.
- [ ] **Step 7: Commit** `feat(trackpad): apply edge slides and corner taps with the island HUD`.
- [ ] **Step 8: Manual check on hardware (Isaac only).** It cannot run headless and is unverified until he tries it. Check:
  - the right edge changes volume with the HUD, and the left edge brightness;
  - the pointer stays still during a slide and is free after;
  - typing with palms on the pad changes nothing;
  - two-finger scroll and the Notification Center swipe are unchanged;
  - corner taps work when turned on;
  - plugging and unplugging a Magic Trackpad;
  - sleep and wake.

  If no frames arrive on the hardened runtime build, see open decision 6.

## Open decisions (defaults taken)

1. **Trackpad page summary:** left empty, and the header hides an empty summary, because labels only means no sentence under the title. Every other page keeps its sentence, and the page test exempts only `.trackpad`.
2. **Toggle labels:** the spec's control names are used verbatim as labels ("Volume (right edge)", "Brightness (left edge)", "Play/Pause (top-left tap)", "Mute (top-right tap)"). The location in brackets replaces a caption. Sliders show no value text.
3. **Page tint:** `#A2845E` (system brown), because every closer system color is already taken by a neighbouring page.
4. **HUD feedback while the Volume and brightness feature is off:** trackpad changes still show the island HUD through `showIslandChange`, since the HUD is the slide's only feedback. The HUD feature's own listeners and key tap stay off.
5. **Brightness target:** the active built-in display, else the main display when its brightness can change (clamshell with a Studio Display), else nothing.
6. **Input Monitoring:** no permission row in v1. Frames are assumed to arrive without TCC. If Step 8 shows none, a follow-up adds Island's existing Grant button pattern, checked with `IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)`.
7. **Palm threshold:** major axis above 16 (raw MT units) counts as a palm. That is an estimate to be tuned on hardware; the bridge logs nothing per frame, so tune it with a temporary log.
8. **Magic Mouse filter:** devices with family ID 112 or 113 are excluded. All other multitouch devices count as trackpads.
9. **Muted output:** sliding volume up above 0 unmutes, like the volume up key. Sliding to 0 does not mute.
10. **Overshoot:** the level is always relative to the engage point, as the spec says. After passing 100% and coming back down, the level drops only once the finger is back below the point where it reached 100%. No rebasing.
11. **Button press while sliding:** releases the slide, so click and drag near the edge behaves as before. The spec only names candidates.
12. **Touch states:** only MT states 3 and 4 count as touching. State 5 (break touch) counts as lifted.
13. **Watchdog:** 1.5 s without frames releases an engaged slide (`slideWatchdog`), as a guard against a lost lift frame or an unplugged device; a candidate is dropped after 0.3 s (`candidateWatchdog`). The slide value was raised from 0.3 s after the audit, because a finger held still mid slide may send no frames. 1.5 s is a default to tune on hardware (built-in and Magic Trackpad stationary report cadence). `TrackpadFrameMerger.staleAfter` follows the slide watchdog.
14. **Apply throttle:** a level change under 0.002 is not applied, which keeps CoreAudio and HUD updates sane at about 100 frames a second while staying continuous to the eye.
