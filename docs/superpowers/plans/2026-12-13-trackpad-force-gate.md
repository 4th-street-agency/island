# Trackpad Force Gate Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every trackpad gesture waits for a deep press (raw MT pressure past a Light, Firm or Deep threshold), plays a haptic when it arms, and while armed the pointer stays still and no click reaches apps; the Trackpad page gains Press firmness, an Accessibility row and an animated demo.

**Architecture:** IslandCore gets pressure decoding, the arm thresholds, a gated `TrackpadGestureRecognizer`, a pure `TrackpadEventHold` machine (hold, swallow, replay of pointer events) and `TrackpadInputCore`, which owns merger, recognizer, hold machine and an action outbox as one value. The app wraps that value in one lock fed by three threads: the MultitouchSupport thread (frames, directly, no main hop), a new `TrackpadClickTap` thread (a session `CGEventTap` that asks for a verdict per event and keeps held copies), and main (tick, settings, reset, and draining the outbox in order). The demo is a pure `TrackpadDemoScript` drawn by a SwiftUI view in the page's preview card.

**Tech Stack:** Swift 6, SwiftPM (IslandCore library, Island executable), SwiftUI and AppKit, CoreGraphics event taps, private MultitouchSupport via `dlopen`, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-13-trackpad-edge-controls-design.md`, section "Force gate (2026-12-13)". Builds on the shipped edge controls (74f7a53).

## Global Constraints

- Pressure: Float at byte offset 52 of the 96 byte MT record (`pressureOffset = 52`). Not finite or negative reads as 0.
- Arm thresholds (raw MT units, estimates pending hardware calibration, say so in a comment): Light 150, Firm 300, Deep 500. Default Deep. Release floor 30.
- Armed holds until lift or pressure under the floor. Movement of 0.04 or more before arming makes the candidate pointer motion (blocked until all fingers lift).
- Gated slide: engages after 0.04 vertical travel from the arm point, sideways rule unchanged (0.5). Gated corner tap: on lift, under 0.02 movement since arming, within 1.0 s of arming.
- Event hold: maximum 250 ms from the first held event. Never a down without its up.
- Haptic on arm: `NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)`.
- Tap: `.cgSessionEventTap`, `.headInsertEventTap`, `.defaultTap`, own thread, needs Accessibility (`AXIsProcessTrusted()`). Without it: gestures and pointer detach still work, clicks pass, log once.
- Settings: PrefKey `trackpad.pressFirmness` (`light`, `firm`, `deep`, default `deep`) on the Trackpad page. The only non-label text on the page: "Turn off Force Click in Trackpad settings." Accessibility row: status "Needed", button "Grant", hidden once granted. No force gate toggle in the UI.
- Demo: labels only (Volume, Brightness, Play/Pause, Mute), no captions; Reduce Motion shows a still frame.
- No em or en dashes anywhere, code comments included.
- Workflow, all lanes:
  - Only `/Users/isaacwinters/island-trackpad`, branch `feat/trackpad-force-gate`. No new branches or worktrees.
  - Builds and tests go through `bash ~/.claude/skills/orchestrating-subagents/scripts/heavy.sh swift test --filter <Suite>` (one shared `.build`).
  - Touch only the files your task lists. If the build fails in a file outside your list, another lane is mid edit: wait a minute and retry, never fix it.
  - Commit only your paths: `git commit -m "<msg>" -- <path> <path>` (never `git add -A` or `git commit -a`). End messages with a blank line and `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
  - No push, PR, install, app launch, pkill or killall.

## Review Focus

1. **A slow deep press.** The first level click comes down, 250 ms pass before the press reaches Deep: the down is replayed (one click lands), the press still arms, and its up is delivered, not swallowed. Pinned by `aDownReplayedByTheDeadlineKeepsItsUp` (Task 3).
2. **The lift frame beats the mouse up.** The MT thread reports all fingers lifted before the tap sees the up of a swallowed down: the up is still swallowed. Pinned by `upAfterTheLiftOfASwallowedDownIsSwallowed` (Task 3).
3. **An ordinary click or click and drag that starts in an edge zone.** A quick click is replayed the moment its up arrives; a drag is replayed in order at the deadline and then passes. Pinned by `aQuickClickNearTheEdgeReplaysAtOnce` and `clickAndDragNearTheEdgeIsReplayedInOrder` (Task 3).
4. **A new click while a replay is still being posted.** It joins the end of the replay instead of overtaking it. Pinned by `buttonEventsWaitBehindAPendingReplay` (Task 3).
5. **A pointer left detached.** Watchdog, reset, sleep, rescan, settings change, stop and quit all disarm and reattach. Pinned by `watchdogDisarms` and `resetDisarms` (Task 2), and Task 5's tick safety net on `holdsPointer`.

---

## Lanes

| Lane | Tasks | Files (disjoint across concurrent lanes) | Depends on | Tier |
| --- | --- | --- | --- | --- |
| 0 | T1 | see T1 | none | Opus high |
| B | T2, then T4, then T5 | see T2, T4, T5 | T1 (T4 also T3) | Opus high |
| C | T3 | see T3 | none | Opus high |
| D | T6, then T8 | see T6, T8 | T1 (T8 also T5, T7) | Sonnet medium |
| E | T7 | see T7 | none | Sonnet medium |

Run T1, T3 and T7 at once. When T1 lands, start T2 and T6. T4 waits for T2 and T3. T8 is last. T2 edits `TrackpadGestureRecognizer.swift` after T1 has committed its one change there, so no two running tasks share a file.

### Task 1: Pressure, firmness and options (Lane 0)

**Files:**
- Modify: `Sources/IslandCore/Trackpad/TrackpadTouchRecord.swift`, `Sources/IslandCore/Trackpad/TrackpadFrameMerger.swift` (`TrackpadTouch.contact`), `Sources/IslandCore/Trackpad/TrackpadGestureRecognizer.swift` (only the `TrackpadContact` struct), `Sources/IslandCore/Trackpad/TrackpadOptions.swift`
- Create: `Sources/IslandCore/Trackpad/TrackpadPressure.swift`
- Test: `Tests/IslandCoreTests/TrackpadTouchRecordTests.swift`, `Tests/IslandCoreTests/TrackpadOptionsTests.swift`

**Interfaces:**
- Produces:
  - `TrackpadTouchRecord.pressureOffset = 52`.
  - `TrackpadTouch.contact(identifier:state:x:y:majorAxis:pressure: Float)`.
  - `TrackpadContact.pressure: Double`; init `init(id:x:y:size:pressure: Double = 0)` so existing call sites compile.
  - `public enum TrackpadFirmness: String, CaseIterable, Sendable { case light, firm, deep }` with `static let prefDefault = TrackpadFirmness.deep`, `init(pref: String)` (unknown is `.deep`), `var armThreshold: Double` (150, 300, 500), `var title: String` ("Light", "Firm", "Deep").
  - `public enum TrackpadPressure { static let light = 150.0, firm = 300.0, deep = 500.0, releaseFloor = 30.0 }`, with the calibration comment and the probe numbers from the spec.
  - `TrackpadOptions.firmness: TrackpadFirmness` and `TrackpadOptions.forceGate: Bool`; init gains `firmness: TrackpadFirmness = .deep, forceGate: Bool = true`; `defaults` is `.deep`, `true`.

- [ ] **Step 1: Write the failing tests.**
  - `TrackpadTouchRecordTests`: the `Record` helper stores `pressure` at `base + 52`; `layoutIsTheCommunityDocumentedOne` adds `pressureOffset == 52`; new `pressureIsReadAtOffset52` (487 in, `contact.pressure == 487`); new `badPressureReadsAsZero` (NaN, infinity and -5 give 0).
  - `TrackpadOptionsTests`: `firmnessThresholds` (150, 300, 500); `firmnessReadsItsPref` (`"firm"` gives `.firm`, `""` and `"max"` give `.deep`, raw values `light`, `firm`, `deep`); `defaultsAreDeepAndGated`; `releaseFloorSitsBelowRestingAndEveryArm` (30 < 42 and 30 < 150).
- [ ] **Step 2: Run** `heavy.sh swift test --filter "TrackpadTouchRecordTests|TrackpadOptionsTests"`. Expected: build fails on the missing members.
- [ ] **Step 3: Implement** the Interfaces. `TrackpadTouchRecord.contacts` reads offset 52 and passes it through.
- [ ] **Step 4: Run** `heavy.sh swift test --filter Trackpad`. Expected: all Trackpad suites pass (the recognizer is unchanged).
- [ ] **Step 5: Commit** `feat(trackpad): read touch pressure and add press firmness` with the paths above.

### Task 2: Gated recognizer (Lane B)

**Files:**
- Modify: `Sources/IslandCore/Trackpad/TrackpadGestureRecognizer.swift`, `Tests/IslandCoreTests/TrackpadRecognizerTests.swift` (fixture `allOn` gets `forceGate: false`, so every existing test keeps pinning the ungated path)
- Create: `Tests/IslandCoreTests/TrackpadForceGateTests.swift`

**Interfaces:**
- Consumes: T1 (`pressure`, `firmness.armThreshold`, `forceGate`, `TrackpadPressure.releaseFloor`).
- Produces:
  - `TrackpadAction` gains `case arm` and `case disarm`.
  - `public enum TrackpadHoldPhase: Sendable, Equatable { case idle, candidate, armed }` (declared in this file).
  - `var holdPhase: TrackpadHoldPhase` (always `.idle` when `forceGate` is false), `var isArmed: Bool`, `static let forceTapMaxHold: TimeInterval = 1.0`.
- Gated rules the tests do not fully fix:
  - Candidates (slide and tap) gain `armed: (x, y, time)?`. Before arming, movement (hypot from landing) of `slideTravel` or more goes to `blocked`. Pressure at or over the threshold arms: emit `.arm`.
  - Armed slide: vertical travel and the sideways excursion are measured from the arm point; engage as today. Sideways first leaves it armed and inert.
  - Armed contact leaving by lift or pressure under `releaseFloor`: corner tap check, then `.disarm`. Sliding emits `.release` then `.disarm`.
  - `blocked` carries `armed: Bool`; the frame with zero contacts emits `.disarm` when armed. Cancelling (second contact, palm) from an armed state goes to `blocked(armed: true)`.
  - `buttonDown()` does nothing while gated. `tick` (silent past `slideWatchdog` while armed), `reset` and `update(options:)` turning the zone off emit `.release` when sliding and `.disarm` per the rules above (`update` keeps the press armed until lift).

- [ ] **Step 1: Write the failing tests** in `@Suite("Trackpad force gate")`, frames with explicit pressure, options all on, Deep:
  - `lightTouchInTheEdgeNeverEngages`: land (0.96, 0.40) p80, slide to 0.60 at p80: no actions, `holdPhase` ends `.idle` after lift.
  - `deepPressArmsThenSlides`: land p80, then p520 gives `[.arm]`, then y +0.04 from the arm point at p120 gives `[.engage(.right)]`, lift gives `[.release, .disarm]`.
  - `armedSlideKeepsGoingAtLightPressure`: after engage, frames at p50 keep returning `.slide`.
  - `firmPressDoesNotArmDeep`: p450 never arms with Deep; the same frames arm with Firm.
  - `movementBeforeArmingBlocks`: move 0.05 at p100, then p600: no `.arm`.
  - `smallMovementBeforeArmingStillArms`: move 0.01, then p600 gives `[.arm]`.
  - `deepCornerPressTaps`: (0.05, 0.95) p600 gives `[.arm]`, lift 0.3 s later gives `[.tap(.topLeft), .disarm]`.
  - `lightCornerTapDoesNothing`: p80, lift after 0.1 s: `[]`.
  - `armedCornerThatMovesDoesNotTap`: arm, move 0.03, lift gives `[.disarm]`.
  - `longArmedCornerHoldDoesNotTap`: lift 1.1 s after arming gives `[.disarm]`.
  - `buttonDownIsIgnoredWhileGated`: candidate, `buttonDown()`, then p600 still arms.
  - `secondFingerWhileArmedStaysArmedUntilAllLift`: engaged, second contact gives `[.release]`, one contact frames give `[]`, empty frame gives `[.disarm]`.
  - `holdPhaseFollowsTheGesture`: `.idle`, landing in a zone `.candidate`, arm `.armed`, after lift `.idle`; landing mid pad stays `.idle`; ungated options stay `.idle` throughout.
  - `watchdogDisarms`: armed and silent past 1.5 s gives `[.disarm]`; sliding gives `[.release, .disarm]`.
  - `resetDisarms`: armed gives `[.disarm]`; sliding gives `[.release, .disarm]`.
  - `turningTheEdgeOffWhileArmedReleasesButStaysArmed`: `update` gives `[.release]`, lift gives `[.disarm]`.
- [ ] **Step 2: Run** `heavy.sh swift test --filter "Trackpad force gate|Trackpad recognizer"`. Expected: the new suite fails to build.
- [ ] **Step 3: Implement** the Interfaces and rules.
- [ ] **Step 4: Run** the same filter. Expected: both suites pass.
- [ ] **Step 5: Commit** `feat(trackpad): force gate in the gesture recognizer`.

### Task 3: Event hold machine (Lane C)

**Files:**
- Create: `Sources/IslandCore/Trackpad/TrackpadEventHold.swift`, `Tests/IslandCoreTests/TrackpadEventHoldTests.swift`

**Interfaces:**
- Consumes: nothing. Declares its own phase input as `TrackpadEventHold.Phase { idle, candidate, armed }`; T4 maps `TrackpadHoldPhase` onto it (keeps T2 and T3 independent).
- Produces:
  - `public enum TrackpadPointerEvent: Sendable, Equatable { case leftDown, leftUp, moved, dragged, pressure }`
  - `public enum TrackpadEventVerdict: Sendable, Equatable { case pass, swallow, hold(UInt64) }`
  - `public enum TrackpadHoldRelease: Sendable, Equatable { case replay(through: UInt64), drop(through: UInt64) }`
  - `public struct TrackpadEventHold: Sendable` with `static let maxHold: TimeInterval = 0.25`, `init()`, `var deadline: TimeInterval?` (first held event time plus `maxHold`, nil when nothing held) and:
    - `mutating func event(_: TrackpadPointerEvent, at: TimeInterval) -> (TrackpadEventVerdict, TrackpadHoldRelease?)`
    - `mutating func setPhase(_: Phase, at: TimeInterval) -> TrackpadHoldRelease?`
    - `mutating func expire(now: TimeInterval) -> TrackpadHoldRelease?`
    - `mutating func flush() -> TrackpadHoldRelease?` (replay everything held)
    - `mutating func replayed(through: UInt64)` (the tap finished posting)
- Rules (the last down's fate is `none`, `held`, `delivered` or `swallowed`; sequence numbers start at 1 and only grow):
  - leftDown: idle passes (delivered); candidate holds (held), unless this press already expired, then passes; armed swallows (swallowed).
  - leftUp follows the fate: held holds, and in candidate also returns `.replay` at once; delivered passes; swallowed swallows; none passes. The fate then resets to none.
  - dragged: held holds; swallowed or armed swallows; else passes. moved: armed swallows, else passes. pressure: armed swallows, held holds, else passes.
  - candidate to armed: `.drop` of everything held, held becomes swallowed. Candidate to idle: `.replay`, held becomes delivered. Leaving candidate clears the expired flag.
  - `expire` at or past the deadline in candidate: `.replay`, held becomes delivered, the rest of the press passes.
  - While a replay is not yet acknowledged by `replayed(through:)`, any leftDown, leftUp or dragged that would pass is held instead and returned with `.replay` through its own number.
- [ ] **Step 1: Write the failing tests** in `@Suite("Trackpad event hold")`:
  - `idlePassesEverything`.
  - `armingDropsTheHeldClickAndSwallowsItsUp`: candidate, down `.hold(1)`, armed gives `.drop(through: 1)`, moved, dragged and pressure swallow, up swallows.
  - `upAfterTheLiftOfASwallowedDownIsSwallowed`: as above, phase idle before the up arrives, the up still swallows; the next down passes.
  - `aQuickClickNearTheEdgeReplaysAtOnce`: candidate, down `.hold(1)`, up gives `(.hold(2), .replay(through: 2))`.
  - `clickAndDragNearTheEdgeIsReplayedInOrder`: down, dragged, dragged held as 1, 2, 3; `expire(now: t0 + 0.25)` gives `.replay(through: 3)`; after `replayed(through: 3)` later drags and the up pass.
  - `aDownReplayedByTheDeadlineKeepsItsUp`: expire replays the down, `replayed(through: 1)`, then armed: moved swallows, up passes.
  - `noReplayBeforeTheDeadline`: `expire(now: t0 + 0.24)` is nil; `deadline == t0 + 0.25`.
  - `pointerMotionReplays`: candidate, down held, phase idle gives `.replay(through: 1)`.
  - `buttonEventsWaitBehindAPendingReplay`: after a `.replay(through: 2)` not yet acknowledged, an idle down gives `(.hold(3), .replay(through: 3))`; after `replayed(through: 3)` the next passes.
  - `flushReplaysEverythingHeld`.
  - `movedPassesWhileACandidateHoldsAClick`.
- [ ] **Step 2: Run** `heavy.sh swift test --filter "Trackpad event hold"`. Expected: build fails on missing types.
- [ ] **Step 3: Implement.** Store only kinds and numbers; the tap keeps the event copies.
- [ ] **Step 4: Run** the same filter. Expected: pass.
- [ ] **Step 5: Commit** `feat(trackpad): event hold machine for force gated clicks`.

### Task 4: Input core (Lane B)

**Files:**
- Create: `Sources/IslandCore/Trackpad/TrackpadInputCore.swift`, `Tests/IslandCoreTests/TrackpadInputCoreTests.swift`

**Interfaces:**
- Consumes: T2 (`holdPhase`, actions), T3 (all of it), `TrackpadFrameMerger`.
- Produces `public struct TrackpadInputCore: Sendable`:
  - `init(options: TrackpadOptions)`
  - `mutating func frame(device: Int, contacts: [TrackpadContact], time: TimeInterval) -> TrackpadHoldRelease?` (merge, recognize, append actions to the outbox, then sync the hold phase)
  - `mutating func pointer(_: TrackpadPointerEvent, at: TimeInterval) -> (TrackpadEventVerdict, TrackpadHoldRelease?)`
  - `mutating func replayed(through: UInt64)`, `mutating func expireHold(now: TimeInterval) -> TrackpadHoldRelease?`, `mutating func flushHold() -> TrackpadHoldRelease?`
  - `mutating func tick(now:)`, `update(options:)`, `reset()`, each `-> TrackpadHoldRelease?`; `reset` also resets the merger. `mutating func buttonDown()`.
  - `mutating func takeActions() -> [TrackpadAction]` (FIFO, empties the outbox), `var holdDeadline: TimeInterval?`, `var holdsPointer: Bool` (armed or sliding).
- [ ] **Step 1: Write the failing tests** in `@Suite("Trackpad input core")`:
  - `landingThenClickIsHeld`: frame landing in the right edge at p80, then `pointer(.leftDown)` is `.hold(1)`.
  - `armingDropsTheClickAndQueuesArm`: then a p600 frame returns `.drop(through: 1)` and `takeActions() == [.arm]`, then `takeActions() == []`.
  - `liftDisarmsAndReplaysNothing`: armed, empty frame: `takeActions() == [.disarm]`, `holdsPointer` false.
  - `pointerMotionBeforeArmingReplays`: held down, frame moved 0.05: `.replay(through: 1)`.
  - `twoDevicesStillMerge`: a contact on device 1 and one on device 2 cancel like two fingers.
  - `resetFlushesAndDisarms`: armed with nothing held: `reset()` then `takeActions() == [.disarm]`; candidate with a held down: `reset()` is `.replay(through: 1)`.
- [ ] **Step 2: Run** `heavy.sh swift test --filter "Trackpad input core"`. Expected: build fails.
- [ ] **Step 3: Implement.** Map `TrackpadHoldPhase` onto `TrackpadEventHold.Phase` one to one.
- [ ] **Step 4: Run** `heavy.sh swift test --filter Trackpad`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(trackpad): one input core for frames, gestures and held clicks`.

### Task 5: App wiring: lock, bridge, click tap, feature (Lane B)

**Files:**
- Create: `Sources/Island/Features/Trackpad/TrackpadInput.swift`, `Sources/Island/Features/Trackpad/TrackpadClickTap.swift`
- Modify: `Sources/Island/Features/Trackpad/MultitouchBridge.swift`, `Sources/Island/Features/Trackpad/TrackpadFeature.swift`

**Interfaces:**
- Consumes: T4.
- Produces:
  - `final class TrackpadInput: @unchecked Sendable`: an `NSLock` around one `TrackpadInputCore`, with one method per core method, each doing only the mutation under the lock. `var onActions: (@Sendable () -> Void)?` is called (outside the lock) whenever the outbox became non empty; `var onRelease: (@Sendable (TrackpadHoldRelease) -> Void)?` is called outside the lock for releases that did not come from the tap thread.
  - `MultitouchBridge.init(onContacts: @escaping @Sendable (Int, [TrackpadContact], TimeInterval) -> Void)`, called on the MT thread inside `receive` after the existing active device check. The merger, `deliver` and the main hop leave the bridge.
  - `final class TrackpadClickTap: @unchecked Sendable` with `init(input: TrackpadInput, onTrustLost: @escaping @MainActor () -> Void)`, `func start() -> Bool` (false when macOS refuses), `func stop()`, `func perform(_: TrackpadHoldRelease)`, `var isRunning: Bool`.
- Rules:
  - The tap follows `MediaKeyTap`'s thread and run pattern. Thread name "Island trackpad clicks", QoS `.userInteractive`. Mask: leftMouseDown 1, leftMouseUp 2, mouseMoved 5, leftMouseDragged 6, pressure 34.
  - The callback passes events whose `eventSourceUserData` is `0x49534C44` (the replay marker). Otherwise it maps the type, asks `input.pointer`, and keeps `(seq, event.copy())` for `.hold`.
  - It handles a release in place: replay posts each copy through `seq` with the marker via `post(tap: .cgSessionEventTap)` and then calls `input.replayed(through:)`; drop discards them.
  - A hold that starts a batch schedules a `CFRunLoopTimer` at `holdDeadline` calling `input.expireHold(now: ProcessInfo.processInfo.systemUptime)`.
  - `perform` uses `CFRunLoopPerformBlock` on the tap's loop plus `CFRunLoopWakeUp`.
  - Disabled by timeout or user input: if trusted, re-enable and `flushHold()`; else hop `onTrustLost`. `stop()` enqueues one block that flushes and replays, then disables, invalidates and stops the loop.
  - `TrackpadFeature` owns the input, the tap and the bridge. Frames go bridge to input on the MT thread. `onActions` hops to main and calls `drain()`, which applies `input.takeActions()` in order. tick, `update`, `reset` and `buttonDown` call the input and then `drain()`.
  - Apply: `.arm` sets `armed = true`, records `CGEvent(source: nil)?.location`, detaches the pointer and plays the haptic. `.engage` still detaches only when ungated. `.release` ends the slide but reattaches only when not armed. `.disarm` warps back to the arm location when it moved more than 0.5 pt (`CGWarpMouseCursorPosition`), then reattaches. The tick safety net reattaches when `!input.holdsPointer`.
  - Accessibility: start the tap only when `AXIsProcessTrusted()`. Otherwise log once ("trackpad clicks are not held: Accessibility not granted") and poll every 2 s while running, as `HUDFeature.watchForTrust` does. `onTrustLost` stops the tap and resumes polling. `stop()` stops the tap before the bridge. Quit already calls `stop()`.
  - `debugSlide` feeds frames through `input.frame(device: -1, ...)` with pressure 600 on every frame, so it arms first.
- [ ] **Step 1: Implement** the above. There is no unit test target for the app; the logic it relies on is pinned in T2 to T4.
- [ ] **Step 2: Run** `heavy.sh swift build`. Expected: clean, no new warnings in these files.
- [ ] **Step 3: Run** `heavy.sh swift test --filter Trackpad`. Expected: pass.
- [ ] **Step 4: Commit** `feat(trackpad): click tap, pointer hold and haptic for the force gate`.

### Task 6: Settings: Press firmness and Accessibility (Lane D)

**Files:**
- Modify: `Sources/IslandCore/Settings/PrefKey.swift`, `Sources/IslandCore/Settings/SettingsPage.swift`, `Sources/Island/App/Prefs.swift`, `Sources/Island/Settings/SettingsComponents.swift`, `Sources/Island/Settings/SettingsPages.swift`, `Tests/IslandCoreTests/SettingsPagesTests.swift`

**Interfaces:**
- Consumes: T1 (`TrackpadFirmness`).
- Produces:
  - `PrefKey.trackpadPressFirmness = "trackpad.pressFirmness"`, placed `.control(.trackpad)`. Default `TrackpadFirmness.prefDefault.rawValue` in `registerDefaults`.
  - `Prefs.trackpadOptions()` passes `firmness: TrackpadFirmness(pref: string(.trackpadPressFirmness))`.
  - `struct SegmentedRow<Selection: Hashable, Options: View>: View` (title, optional caption, `@Binding selection`, `@ViewBuilder options`; `.pickerStyle(.segmented)`, `.fixedSize()`, labels hidden, accessibility label = title).
- [ ] **Step 1: Write the failing tests:** `trackpadKeysUseTheirPrefix` expects 7 keys; `eachControlIsOnThePageThatOwnsItsFeature` adds `.trackpadPressFirmness` to `.trackpad`.
- [ ] **Step 2: Run** `heavy.sh swift test --filter SettingsPagesTests`. Expected: fail.
- [ ] **Step 3: Implement** the core key, placement and Prefs.
- [ ] **Step 4: Implement** the page. In `TrackpadSettings`, after the four toggles, add `SegmentedRow(title: "Press firmness", caption: "Turn off Force Click in Trackpad settings.")` over `TrackpadFirmness.allCases` (`@AppStorage` string). Then add a second `SettingsGroup`, shown only while `!trusted`, with `SettingsRow(title: "Accessibility")` holding `Text("Needed")` (secondary) and `Button("Grant")`. The button opens `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`. Poll `trusted` with the same `.task` loop as `HUDSettings`.
- [ ] **Step 5: Run** `heavy.sh swift test --filter SettingsPagesTests` and `heavy.sh swift build`. Expected: pass and clean.
- [ ] **Step 6: Commit** `feat(trackpad): press firmness and Accessibility on the Trackpad page`.

### Task 7: Demo (Lane E)

**Files:**
- Create: `Sources/IslandCore/Trackpad/TrackpadDemo.swift`, `Tests/IslandCoreTests/TrackpadDemoTests.swift`, `Sources/Island/Settings/TrackpadDemoView.swift`

**Interfaces:**
- Consumes: `TrackpadOptions`, `TrackpadEdge`, `TrackpadCorner`, `TrackpadEdgeZones.cornerSize` (all already on main).
- Produces:
  - `public enum TrackpadDemoMove: Equatable, Sendable { case slide(TrackpadEdge), press(TrackpadCorner) }`
  - `public struct TrackpadDemoFrame: Equatable, Sendable { move: TrackpadDemoMove?; x: Double; y: Double; press: Double; armed: Bool; visible: Bool }` (normalized, y up, `press` 0 to 1)
  - `public struct TrackpadDemoScript: Sendable`: constants `pressTime = 0.45`, `slideTime = 0.9`, `holdTime = 0.35`, `liftTime = 0.25`, `gapTime = 0.35`; `init(options:)`; `let moves: [TrackpadDemoMove]` (enabled only, order right, left, topLeft, topRight); `var cycle: TimeInterval`; `func frame(at: TimeInterval) -> TrackpadDemoFrame` (wraps modulo `cycle`); `var staticFrame: TrackpadDemoFrame`; `static func zoneRect(_: TrackpadDemoMove, edgeWidth: Double) -> (x: Double, y: Double, width: Double, height: Double)`.
  - A slide move: press ramps 0 to 1 at the band centre `x`, y 0.3; armed at the end of the press; y 0.3 to 0.7 over `slideTime`; press falls to 0 over `liftTime`; hidden for `gapTime`. A corner move: the same press at the corner square centre, held `holdTime`, then lift and gap. `staticFrame` is the first move at full press, armed, mid slide.
  - `struct TrackpadDemoView: View` (`let options: TrackpadOptions`): a `PreviewCard(label: "Trackpad")`, no caption, holding a 1.6:1 rounded outline; enabled zones as faint fills with their label (Volume, Brightness, Play/Pause, Mute); a finger dot whose ring fills with `press` and takes the accent tint when `armed`. Driven by `TimelineView(.animation)`, or `staticFrame` when `accessibilityReduceMotion` is on.
- [ ] **Step 1: Write the failing tests** in `@Suite("Trackpad demo")`:
  - `movesFollowTheEnabledZonesInOrder`: defaults give `[.slide(.right), .slide(.left)]`; all on gives four; none gives `[]`, `cycle == 0` and `frame(at: 1).visible == false`.
  - `cycleIsTheSumOfItsMoves`: defaults give 3.9.
  - `pressComesBeforeTheSlide`: at t 0.2, x is 0.96, y is 0.3, not armed, press about 0.444; at t 0.9, armed and y is 0.5.
  - `edgeWidthMovesTheFinger`: edge width 0.15 puts x at 0.925.
  - `cornerPressStaysStill`: every frame of a topLeft move sits at (0.06, 0.94).
  - `timeWraps`: `frame(at: t + cycle) == frame(at: t)`.
  - `zoneRects`: right at 0.08 is (0.92, 0, 0.08, 1); topLeft is (0, 0.88, 0.12, 0.12).
  - `staticFrameIsArmed`.
- [ ] **Step 2: Run** `heavy.sh swift test --filter "Trackpad demo"`. Expected: build fails.
- [ ] **Step 3: Implement** the script, then the view.
- [ ] **Step 4: Run** the same filter and `heavy.sh swift build`. Expected: pass and clean.
- [ ] **Step 5: Commit** `feat(trackpad): animated trackpad demo for the settings page`.

### Task 8: Page demo, changelog and final gate (Lane D)

**Files:**
- Modify: `Sources/Island/Settings/SettingsPages.swift`, `CHANGELOG.md`

- [ ] **Step 1:** `TrackpadSettings` uses `SettingsPageView(page: .trackpad) { TrackpadDemoView(options: <TrackpadOptions built from its @AppStorage values>) } content: { ... }` so the demo follows every control live.
- [ ] **Step 2:** Under `## Unreleased`, after the trackpad entry, add: "- Trackpad controls now wait for a deep press. Press firmly in an edge or corner until you feel a click, then slide. Light touches and normal clicks near the edges work as before, and the pointer stays put while a gesture runs. Choose how firm in Settings, Trackpad, Press firmness. Holding back the click needs Accessibility."
- [ ] **Step 3: Final gate.** Run `heavy.sh swift build`, `heavy.sh swift test` and `heavy.sh bash scripts/build-app.sh`. Expected: clean, all pass, and the build ends with `Built build/Island.app`.
- [ ] **Step 4:** Run `grep -rn $'—\|–' Sources Tests CHANGELOG.md docs/superpowers`. Expected: no output.
- [ ] **Step 5: Commit** `feat(trackpad): demo on the Trackpad page and changelog`.
- [ ] **Step 6: Manual check (Isaac only, unverified until then):** light touches and clicks near edges behave normally; a deep press arms with a haptic and slides with the pointer still and no click; a deep corner press fires with no click; each firmness feels distinct; the demo follows the settings; without the grant the Accessibility row shows and gestures still work. Record calibrated thresholds in the spec.

## Open decisions (defaults taken)

1. **No force gate toggle in the UI.** This is the conservative choice: the gate is always on, and fewer controls fits labels only. `TrackpadOptions.forceGate` stays in IslandCore (default true, no PrefKey), so a later toggle is one row, and the old recognizer tests keep the ungated path pinned.
2. **Release floor is a fixed 30 raw units**, below resting (42), not a fraction of the arm threshold. Armed therefore lasts until lift, which is "keeps sliding at lighter pressure" taken literally.
3. **The corner tap fires on lift**, under 0.02 movement since arming and within 1.0 s of it, not at the moment of arming. A corner square that overlaps an edge band cannot know yet whether a slide follows.
4. **Maximum hold is 250 ms.** A slower deep press lets one click through but still arms (Review Focus 1).
5. **Session level tap, not HID level.** This matches `MediaKeyTap` and needs only Accessibility. Replays are posted at the session tap with the marker `0x49534C44`.
6. **Haptic is `.levelChange`.**
7. **Armed but inert stays armed until lift** (moved sideways in an edge, or moved in a corner). The pointer stays frozen and clicks stay swallowed rather than snapping back mid press.
8. **The Force Click line always shows.** The system setting is not detected.
9. **Accessibility row:** status "Needed", button "Grant", hidden when granted.
10. **Press firmness is a segmented control.** It is the row the Force Click line sits under, as its caption.
11. **The demo lives in the existing dark preview card** as the page preview. Its zone labels are Volume, Brightness, Play/Pause and Mute.
12. **A swallowed down still outstanding at stop or quit leaves its up to pass** after the tap is gone. An unmatched up is harmless; an unmatched down is not, and that never happens.
