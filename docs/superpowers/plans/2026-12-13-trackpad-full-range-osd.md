# Trackpad Full Range and Native OSD Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An engaged edge slide maps the finger's absolute position to the full 0 to 1 level (easing in over 150 ms), the Sensitivity setting goes, and macOS's own volume or brightness overlay shows while sliding, with Island's HUD (now fixed) as the fallback.

**Architecture:** IslandCore gains the pure pieces: absolute mapping and easing (`TrackpadLevel`, `TrackpadSlideLevel`), an overlay throttle (`TrackpadOSDThrottle`) and the native or Island route (`TrackpadOSDRoute`); the recognizer's `.slide` carries the finger's y instead of travel. The app gains a `VolumeBrightnessOSD` protocol with a runtime loaded native implementation and an `OSDPresenter` that falls back to `HUDFeature`. `TrackpadFeature` drives the eased level from slide actions plus a 60 Hz main run loop timer while engaged.

**Tech Stack:** Swift 6, SwiftPM (IslandCore library, Island executable), AppKit, CoreAudio, private DisplayServices and the native OSD via `dlopen` and the Objective-C runtime, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-13-trackpad-full-range-osd-design.md`. Native call and HUD root cause: `/Users/isaacwinters/Projects/_artifacts/island-trackpad-ref/osd/REPORT.md` (written by a parallel investigation; Lane C waits for it).

## Global Constraints

- Mapping: `level = (y - 0.04) / (0.96 - 0.04)`, clamped to 0...1. Not finite y is ignored (no level change).
- Ease: 150 ms, smoothstep (`3p^2 - 2p^3`), from the system level read at engage to the finger's current mapped level; the clock starts at the first `.slide` after `.engage`. A release keeps the level reached; never jump to the target.
- Overlay: at most one update per 1/30 s; the last pending level is always shown when the slide ends. Every applied level is noted with `HUDFeature.noteIslandChange` whether or not an overlay is shown.
- Route: native only when loaded, `SystemHUDSuppressor.shared.isEnabled` is false, and fewer than 3 consecutive native failures; else Island's HUD.
- Native OSD: no force unwraps, no `perform(_:)` with guessed types; check `NSClassFromString` and `responds(to:)` first, call through `method(for:)` cast to the exact `@convention(c)` signature from the report. Missing anything means `make()` returns nil.
- Sensitivity: remove the row, `PrefKey.trackpadSensitivity`, its registered default, and finally `TrackpadOptions.sensitivity`, `sensitivityRange` and `TrackpadLevel.level(start:travel:sensitivity:)`. Do not delete the stored UserDefaults value.
- No new UI text. No em or en dashes anywhere, code comments included.
- Workflow, all lanes:
  - Only `/Users/isaacwinters/island-fullrange`, branch `feat/trackpad-full-range-osd`. No new branches or worktrees. Never touch `island-layouts`, `island-trackpad` or `~/Projects/Island`.
  - Builds and tests go through `bash ~/.claude/skills/orchestrating-subagents/scripts/heavy.sh swift test --filter <Suite>` (one shared `.build`), written `heavy.sh` below.
  - Touch only the files your task lists. If the build fails in a file outside your list, another lane is mid edit: wait a minute and retry, never fix it.
  - Commit only your paths: `git commit -m "<msg>" -- <path> <path>` (never `git add -A` or `git commit -a`). End messages with a blank line and `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
  - No push, PR, install, app launch, pkill or killall.

## Review Focus

1. **Landing far from the current level.** Volume at 80%, the finger engages near the bottom: the level must ramp over 150 ms, not jump. Pinned by `easeStartsAtTheSystemLevelAndFinishesAtTheFinger` and `easeIsMonotonic` (A2).
2. **The very ends of the pad.** y 0.00 to 0.04 must give exactly 0 and 0.96 to 1.00 exactly 1, including y reported slightly outside 0...1, and NaN must change nothing. Pinned by `endsHitExactlyZeroAndOne`, `deadBandsClamp` and `nonFiniteIsIgnored` (A2).
3. **Native overlay missing or failing.** No crash; Island's HUD shows instead, and after 3 failures native stops being tried. Pinned by `TrackpadOSDRouteTests` (C1); `make()` returning nil is C3's rule.
4. **Double feedback.** The CoreAudio listener or brightness poll must not show Island's HUD for a level the slide set while the native overlay shows it. Pinned by D1's rule (note every applied level), checked manually; the app target has no unit tests.
5. **Overlay flood.** Frames at 120 Hz or more must produce at most 30 overlay calls per second, and the last level must still show. Pinned by `neverMoreThanThirtyPerSecond` and `finishShowsThePendingLevel` (A3).

---

## Lanes

| Lane | Tasks | Files (disjoint across concurrent lanes) | Depends on | Tier |
| --- | --- | --- | --- | --- |
| A | A1, A2, A3 | IslandCore trackpad sources and their tests (see tasks) | none | Sonnet high |
| B | B1 | settings, prefs, PrefKey, SettingsPage, SettingsPagesTests | A1 | Sonnet medium |
| C | C1, C2, C3 | `TrackpadOSDRoute` (core + test), `HUDFeature.swift`, the file REPORT.md names for the HUD gate, new OSD files | REPORT.md (C2, C3) | Opus high |
| D | D1, D2 | `TrackpadFeature.swift`, `DebugRouter.swift` comment, `CHANGELOG.md`, then the A1 leftovers | A, B, C | Opus high |

Start A1 and C1 at once. B1 starts when A1 commits. C2 and C3 start when REPORT.md exists. D1 waits for A3, B1 and C3. D2 is last; it edits `TrackpadOptions.swift` and `TrackpadLevel.swift` only after Lane A has finished, so no two running tasks share a file. If REPORT.md names `TrackpadFeature.swift` as the HUD gate, that fix moves into D1.

### Task A1: Options transition and `.slide` carries y (Lane A)

**Files:**
- Modify: `Sources/IslandCore/Trackpad/TrackpadOptions.swift`, `Sources/IslandCore/Trackpad/TrackpadGestureRecognizer.swift`
- Test: `Tests/IslandCoreTests/TrackpadOptionsTests.swift`, `TrackpadRecognizerTests.swift`, `TrackpadForceGateTests.swift`, `TrackpadInputCoreTests.swift`, `TrackpadDemoTests.swift`

**Interfaces:**
- Produces:
  - `TrackpadOptions.init(volume:brightness:tapPlayPause:tapMute:sensitivity: Double = 1.0, edgeWidth:firmness:forceGate:)`: the parameter is defaulted so callers can drop it. Keep the stored property with a doc comment "Transitional: unused, removed in D2." (no `@available`, to avoid warnings).
  - `case slide(TrackpadEdge, y: Double)` replaces `slide(TrackpadEdge, travel: Double)`; `y` is the slide finger's `y` in that frame. `.engage` is unchanged and still comes alone. Update the doc comments that mention travel.
- [ ] **Step 1: Update the tests.** Drop every `sensitivity:` argument; delete the sensitivity assertions in `defaultsMatchTheSpec`, `numbersAreClampedIntoTheirRanges` and `nanFallsBackToTheDefault` (keep their edge width parts). Every `case .slide(<edge>, let travel)` becomes `let y` and asserts the frame's `y` (for example engaged at 0.44, next frame at 0.50: `y == 0.50`).
- [ ] **Step 2: Run** `heavy.sh swift test --filter "Trackpad recognizer|Trackpad force gate|Trackpad input core"`. Expected: y assertions fail.
- [ ] **Step 3: Implement** the Interfaces. In `.sliding`, return `[.slide(edge, y: c.y)]`; `engageY` stays only if still used, else remove it from the state.
- [ ] **Step 4: Run** `heavy.sh swift test --filter Trackpad`. Expected: all pass. `heavy.sh swift build` stays clean (`TrackpadFeature`'s `case .slide(_, let travel)` still compiles; it reads y until D1, which is expected on this branch).
- [ ] **Step 5: Commit** `feat(trackpad): slide actions carry the finger position`.

### Task A2: Absolute mapping and easing (Lane A)

**Files:**
- Modify: `Sources/IslandCore/Trackpad/TrackpadLevel.swift` (add only; the old `level(start:travel:sensitivity:)` stays until D2)
- Create: `Sources/IslandCore/Trackpad/TrackpadSlideLevel.swift`, `Tests/IslandCoreTests/TrackpadLevelTests.swift`
- Modify test: `Tests/IslandCoreTests/TrackpadZonesTests.swift` (delete `levelFollowsTravel`)

**Interfaces:**
- Produces:
  - `TrackpadLevel.deadBand = 0.04`; `static func mapped(y: Double) -> Double?` (nil when not finite); `static func shouldUnmute(from previous: Double, to next: Double) -> Bool` (`next > 0 && next > previous`).
  - `public struct TrackpadSlideLevel: Equatable, Sendable` with `static let easeDuration: TimeInterval = 0.15`, `init(start: Double)` (clamped to 0...1; not finite reads as 0), `let start: Double`, `private(set) var target: Double?`, `mutating func follow(y: Double, at time: TimeInterval)` (maps y; not finite y or time is ignored; the first accepted call starts the ease clock), `func level(at time: TimeInterval) -> Double?` (nil before the first follow; `start + (target - start) * smoothstep(p)`, `p = clamp((time - easeStart) / easeDuration, 0, 1)`, not finite time gives the target), `func isSettled(at time: TimeInterval) -> Bool`.
- [ ] **Step 1: Write the failing tests** in `@Suite("Trackpad level")`:
  - `endsHitExactlyZeroAndOne`: `mapped(y: 0.04) == 0`, `mapped(y: 0.96) == 1`, `mapped(y: 0) == 0`, `mapped(y: 1) == 1`.
  - `midpointIsHalf`: `mapped(y: 0.5) == 0.5` (within 1e-12).
  - `deadBandsClamp`: 0.02 and -0.1 give 0; 0.98 and 1.2 give 1.
  - `mappingIsMonotonic`: over y from -0.1 to 1.1 in steps of 0.001, each value is >= the previous.
  - `nonFiniteIsIgnored`: `mapped(y: .nan)`, `.infinity`, `-.infinity` are nil; `follow(y: .nan, at: 1)` leaves `level(at: 2) == nil`.
  - `easeStartsAtTheSystemLevelAndFinishesAtTheFinger`: start 0.8, follow y 0.04 at t 10: `level(at: 10) == 0.8`, `level(at: 10.075) == 0.4` (within 1e-9), `level(at: 10.15) == 0`, `level(at: 11) == 0`, `isSettled(at: 10.15)`.
  - `easeIsMonotonic`: start 0.2, target y 0.96, levels sampled every 5 ms over 0 to 200 ms never decrease and never exceed 1.
  - `targetFollowsTheFingerDuringTheEase`: start 0, follow 0.96 at t 0 then 0.5 at t 0.05: `level(at: 0.15) == 0.5`.
  - `noLevelBeforeTheFirstFollow`; `badStartReadsAsZero` (`init(start: .nan).start == 0`, `init(start: 3).start == 1`).
  - `unmuteOnlyWhenRising`: (0, 0.1) true; (0.5, 0.4) false; (0.2, 0) false.
- [ ] **Step 2: Run** `heavy.sh swift test --filter "Trackpad level"`. Expected: build fails on missing members.
- [ ] **Step 3: Implement** the Interfaces.
- [ ] **Step 4: Run** `heavy.sh swift test --filter Trackpad`. Expected: pass.
- [ ] **Step 5: Commit** `feat(trackpad): absolute level mapping with a 150 ms ease`.

### Task A3: Overlay throttle (Lane A)

**Files:**
- Create: `Sources/IslandCore/Trackpad/TrackpadOSDThrottle.swift`, `Tests/IslandCoreTests/TrackpadOSDThrottleTests.swift`

**Interfaces:**
- Produces: `public struct TrackpadOSDThrottle: Equatable, Sendable` with `static let interval: TimeInterval = 1.0 / 30`, `init()`, `mutating func offer(_ level: Double, at time: TimeInterval) -> Double?` (returns the level when nothing was shown yet or `interval` has passed since the last shown, else keeps it pending and returns nil; not finite level is ignored, not finite time shows now), `mutating func due(at time: TimeInterval) -> Double?` (the pending level once `interval` passed, else nil), `mutating func finish() -> Double?` (the pending level regardless of time, then forgets everything).
- [ ] **Step 1: Write the failing tests** in `@Suite("Trackpad OSD throttle")`: `firstOfferShows`; `offerWithinTheIntervalIsHeld`; `latestPendingWins` (0.1, 0.2, 0.3 inside one interval, `due` after it gives 0.3); `dueIsNilBeforeTheInterval`; `neverMoreThanThirtyPerSecond` (offers every 1 ms for 1 s plus `due` each ms: at most 31 shown); `finishShowsThePendingLevel` and `finishWithNothingPendingIsNil`; `nanLevelIsIgnored`.
- [ ] **Step 2: Run** `heavy.sh swift test --filter "Trackpad OSD throttle"`. Expected: build fails.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the same filter. Expected: pass.
- [ ] **Step 5: Commit** `feat(trackpad): throttle overlay updates to 30 per second`.

### Task B1: Remove the Sensitivity setting (Lane B)

**Files:**
- Modify: `Sources/IslandCore/Settings/PrefKey.swift`, `Sources/IslandCore/Settings/SettingsPage.swift`, `Sources/Island/App/Prefs.swift`, `Sources/Island/Settings/SettingsPages.swift`
- Test: `Tests/IslandCoreTests/SettingsPagesTests.swift`

**Interfaces:**
- Consumes: A1 (the defaulted `sensitivity:` parameter).
- Produces: no `PrefKey.trackpadSensitivity`; `SettingsPage.trackpad.controlKeys` has 6 keys.
- [ ] **Step 1: Write the failing tests:** `trackpadKeysUseTheirPrefix` expects 6; the expected `.trackpad` list in `eachControlIsOnThePageThatOwnsItsFeature` drops `.trackpadSensitivity`; new `oldSensitivityKeyIsGone`: `PrefKey(rawValue: "trackpad.sensitivity") == nil`.
- [ ] **Step 2: Run** `heavy.sh swift test --filter SettingsPagesTests`. Expected: fail.
- [ ] **Step 3: Implement.** Remove the case and its placement; in `Prefs` remove `.trackpadSensitivity: 1.0` from `registerDefaults` and the `sensitivity:` argument in `trackpadOptions()` (fix its doc comment to "six"); in `TrackpadSettings` remove the `@AppStorage` sensitivity, the `sensitivity:` argument to the demo's options and the `SliderRow(title: "Sensitivity", ...)`. `TrackpadDemoView.swift` needs no change.
- [ ] **Step 4: Run** `heavy.sh swift test --filter SettingsPagesTests` and `heavy.sh swift build`. Expected: pass and clean.
- [ ] **Step 5: Commit** `feat(trackpad): remove the Sensitivity setting`.

### Task C1: Overlay route (Lane C)

**Files:**
- Create: `Sources/IslandCore/Trackpad/TrackpadOSDRoute.swift`, `Tests/IslandCoreTests/TrackpadOSDRouteTests.swift`

**Interfaces:**
- Produces: `public enum TrackpadOSDRoute: Equatable, Sendable { case native, island }` with `static let maxNativeFailures = 3` and `static func choose(nativeLoaded: Bool, consecutiveFailures: Int, systemOverlayPaused: Bool) -> TrackpadOSDRoute`.
- [ ] **Step 1: Write the failing tests** in `@Suite("Trackpad OSD route")`: `nativeWhenLoadedAndHealthy`; `islandWhenNotLoaded`; `islandWhileTheSystemOverlayIsPaused`; `islandAfterThreeFailuresInARow` (2 gives native, 3 gives island); `negativeFailuresCountAsZero`.
- [ ] **Step 2: Run** `heavy.sh swift test --filter "Trackpad OSD route"`. Expected: build fails.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the same filter. Expected: pass.
- [ ] **Step 5: Commit** `feat(trackpad): choose the native overlay or Island's HUD`.

### Task C2: Island's HUD shows during slides (Lane C)

**Files:**
- Modify: `Sources/Island/Features/HUD/HUDFeature.swift`, plus the one file REPORT.md names as the gate (its section on why the HUD showed nothing). If that file is `TrackpadFeature.swift`, do only the `HUDFeature` part here and hand the gate line to D1.
- Test: if the gate is in IslandCore, the matching existing test file there (one regression test named `trackpadSlideHUDIsShown` that fails before the fix).

**Interfaces:**
- Produces: `HUDFeature.noteIslandChange(_ change: MediaKeyTap.Change)`: records `lastIslandChange` and `lastVolume`/`lastMuted` or `lastBrightness[display]` exactly as `showIslandChange` does, without showing. `showIslandChange` calls it, then shows.
- [ ] **Step 1:** Read REPORT.md's HUD root cause and the exact gating line. If it is pure IslandCore logic, write `trackpadSlideHUDIsShown` and run it to see it fail.
- [ ] **Step 2: Implement** the fix at that line (smallest change that lets a `showIslandChange` from a slide reach the island while the HUD feature or its key tap is off) and `noteIslandChange`.
- [ ] **Step 3: Run** `heavy.sh swift build` and `heavy.sh swift test --filter "HUD|Trackpad"`. Expected: clean and pass.
- [ ] **Step 4: Commit** `fix(hud): show Island's HUD for trackpad slides`. Put the report's one line root cause in the commit body.

### Task C3: Native overlay and presenter (Lane C)

**Files:**
- Create: `Sources/Island/Features/HUD/VolumeBrightnessOSD.swift` (protocol, `IslandHUDOSD`, `OSDPresenter`), `Sources/Island/Features/HUD/NativeVolumeBrightnessOSD.swift`

**Interfaces:**
- Consumes: C1, C2 (`noteIslandChange`).
- Produces:
  - `@MainActor protocol VolumeBrightnessOSD: AnyObject { func show(_ change: MediaKeyTap.Change) -> Bool }` (true when it was shown).
  - `@MainActor final class NativeVolumeBrightnessOSD: VolumeBrightnessOSD` with `static func make() -> NativeVolumeBrightnessOSD?`. Uses the framework path, class, selector and argument list from REPORT.md's native call section for macOS 27.2.1 (volume with mute state, brightness on the given `CGDirectDisplayID`). If the report says no working native call exists, `make()` returns nil and a comment cites the report.
  - `@MainActor final class IslandHUDOSD: VolumeBrightnessOSD` (`init(hud: HUDFeature)`, calls `hud.showIslandChange`, returns true).
  - `@MainActor final class OSDPresenter` with `init(hud: HUDFeature, native: VolumeBrightnessOSD? = NativeVolumeBrightnessOSD.make())` and `func show(_ change: MediaKeyTap.Change)`: route with `TrackpadOSDRoute.choose(nativeLoaded: native != nil, consecutiveFailures:, systemOverlayPaused: SystemHUDSuppressor.shared.isEnabled)`; native success resets the failure count and calls `hud.noteIslandChange(change)`; native failure counts and falls back to `IslandHUDOSD` for that update. Logs once (`Logger`, category `osd`) when native is unavailable and once when it gives up.
- [ ] **Step 1: Implement.** There is no app unit test target; the route is pinned by C1.
- [ ] **Step 2: Run** `heavy.sh swift build`. Expected: clean, no new warnings.
- [ ] **Step 3: Commit** `feat(hud): show the native volume and brightness overlay`.

### Task D1: Wire the slide (Lane D)

**Files:**
- Modify: `Sources/Island/Features/Trackpad/TrackpadFeature.swift`, `Sources/Island/App/DebugRouter.swift` (comment only)

**Interfaces:**
- Consumes: A1 to A3, B1, C3 (`OSDPresenter`), C2 (`noteIslandChange`).
- Rules:
  - `SlideTarget` keeps the device or display; add `slideLevel: TrackpadSlideLevel?`, `throttle: TrackpadOSDThrottle`, `slideTimer: Timer?` and a lazy `osd = OSDPresenter(hud: hud)`.
  - `.engage`: as today, then `slideLevel = TrackpadSlideLevel(start: <level read in begin>)`, reset the throttle, start a 1/60 s timer in `.common` modes calling `step(now:)`.
  - `.slide(_, let y)`: `slideLevel?.follow(y: y, at: now)`, then `step(now:)`. `now` is `ProcessInfo.processInfo.systemUptime`.
  - `step(now:)`: `level = slideLevel?.level(at: now)`; if `TrackpadLevel.shouldApply(previous: lastApplied, next: level)` set it as today. Volume unmutes when `TrackpadLevel.shouldUnmute(from: lastApplied ?? start, to: level)`. Then `hud.noteIslandChange(change)` with the level the system reports, and if `throttle.offer(level, at: now)` returns a value, `osd.show(change)`. Every tick also shows `throttle.due(at: now)` if any.
  - `.release`, `endSlide()` and `stop()`: invalidate the timer, show `throttle.finish()` if any, clear `slideLevel`. No jump to the target.
  - `toggleMute()` shows through `osd.show` instead of `hud.showIslandChange`.
  - If C2 handed over a gate line in this file, fix it here.
  - `debugSlide` doc comment and the DebugRouter comment: `from` and `to` are now pad positions (0 bottom, 1 top), so `from=0.3&to=0.04` drives the level to 0.
- [ ] **Step 1: Implement.**
- [ ] **Step 2: Run** `heavy.sh swift build` and `heavy.sh swift test --filter Trackpad`. Expected: clean and pass.
- [ ] **Step 3: Commit** `feat(trackpad): full range slides with the native overlay`.

### Task D2: Leftovers, changelog and final gate (Lane D)

**Files:**
- Modify: `Sources/IslandCore/Trackpad/TrackpadOptions.swift`, `Sources/IslandCore/Trackpad/TrackpadLevel.swift`, `CHANGELOG.md`

- [ ] **Step 1:** Delete `TrackpadOptions.sensitivity`, `sensitivityRange`, the `sensitivity:` init parameter and the `defaults` argument, and `TrackpadLevel.level(start:travel:sensitivity:)`. Run `grep -rn "sensitivity" Sources Tests`. Expected: no output.
- [ ] **Step 2:** Under `## Unreleased`, after the trackpad entries, add: "- Trackpad slides now cover the whole range. The level follows where your finger is on the edge, from the bottom of the trackpad for 0 to the top for 100, and eases in when a slide starts so it never jumps. While you slide, macOS shows its own volume or brightness overlay. The Sensitivity setting is gone."
- [ ] **Step 3: Final gate.** Run `heavy.sh swift build`, `heavy.sh swift test` and `heavy.sh bash scripts/build-app.sh`. Expected: clean, all pass, and the build ends with `Built build/Island.app`.
- [ ] **Step 4:** Run `grep -rn $'—\|–' Sources Tests CHANGELOG.md docs/superpowers`. Expected: no output.
- [ ] **Step 5: Commit** `feat(trackpad): remove sensitivity leftovers and add the changelog entry`.
- [ ] **Step 6: Manual check (Isaac only, unverified until then):** bottom of the edge gives 0 and top gives 100 for volume and brightness; no jump when a slide starts far from the current level; the macOS overlay shows and follows smoothly; no Island HUD at the same time; with native unavailable Island's HUD shows; Mute tap shows the same overlay; the Sensitivity row is gone. Record findings in the spec's unverified list.

## Open decisions (defaults taken)

1. **Native overlay only, not native plus Island HUD.** Isaac asked for the macOS modal; showing both would be double feedback. Island's HUD is the fallback only.
2. **Native is used even when "Hide the macOS overlay" is on**, except when `SystemHUDSuppressor` has OSDUIHelper paused (macOS 15 to 25 without Accessibility), where it could not draw. Isaac's ask is specific to slides.
3. **Smoothstep ease over 150 ms**, clock starting at the first slide position. Ease out would move fastest at the start, which is the hearing risk the ease exists to avoid.
4. **A lift during the ease keeps the level reached.** It never completes the jump after the finger is gone.
5. **The Mute corner tap uses the same presenter** so its feedback matches a slide.
6. **Give up on native after 3 failures in a row** until relaunch, logged once.
7. **The demo is unchanged** (it still slides 0.3 to 0.7); only its sensitivity argument goes.
8. **The stored `trackpad.sensitivity` value is not deleted**; nothing reads it.
9. **`TrackpadOptions.sensitivity` survives until D2** with a defaulted parameter, so lanes B and D never edit Lane A's files while A runs.
