# Trackpad Window Layouts Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A double force press with 2, 3 or 4 fingers lays out the frontmost windows on the screen under the pointer (halves, half plus right quarters, quadrants), behind the same force gate, haptic, pointer hold and click suppression as the edge gestures, each layout behind its own Trackpad page toggle (default off).

**Architecture:** IslandCore gets `TrackpadLayoutRecognizer` (a second recognizer fed the same merged frames, composed in `TrackpadInputCore` with one combined hold phase), right button rules in `TrackpadEventHold`, and pure window code (`WindowLayoutGeometry`, `WindowLayoutPicker`). The app gets `WindowLayoutMover` (CG window list plus AX moves on a serial background queue), a right button mask on `TrackpadClickTap`, and `.layout` applied in `TrackpadFeature`.

**Tech Stack:** Swift 6, SwiftPM (IslandCore library, Island executable), SwiftUI and AppKit, ApplicationServices (AXUIElement), CoreGraphics window list and event taps, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-13-trackpad-window-layouts-design.md`. Builds on PR #3 (69b58ea).

## Global Constraints

- Fingers 2, 3, 4 only. Land window 0.10 s; earliest arm at first landing + 0.10 s. Arm: lowest contact pressure at or over `options.firmness.armThreshold` (150, 300, 500). Travel before arming 0.04 blocks; movement while armed under 0.03; press length 1.0 s from arm to last lift; double tap gap 0.5 s from last lift to next first landing. Palm size 16. Watchdogs 0.3 s (candidate) and 1.5 s (armed).
- Actions: each press arms with `.arm` and ends with `.disarm`; the second counting press ends `[.layout(n), .disarm]`.
- Slots (AppKit space, split with `floor(size / 2)` to the left or bottom part, no gaps): Two = left, right. Three = left half, top right, bottom right. Four = top left, top right, bottom left, bottom right. Fewer windows fill the first slots; 0 or 1 window moves nothing.
- Windows: on screen, layer 0, alpha over 0, both sides at least 80 pt, not Island, largest overlap on the target screen. AX match: standard subrole, not minimized or full screen, position and size settable, frame within 2 pt; title breaks ties, then AX order; unmatched candidates are skipped. Move size, position, size. AX messaging timeout 0.25 s.
- Settings: PrefKeys `trackpad.layoutTwo`, `trackpad.layoutThree`, `trackpad.layoutFour`, default false, on the Trackpad page. Labels exactly "Two windows", "Three windows", "Four windows". No other new text. Demo unchanged.
- No em or en dashes anywhere, code comments and commit messages included.
- Workflow, all lanes:
  - Only `/Users/isaacwinters/island-layouts`, branch `feat/trackpad-window-layouts`. `cd` there in every command. No new branches or worktrees. All lanes share this one worktree and one `.build`.
  - Builds and tests go through `bash ~/.claude/skills/orchestrating-subagents/scripts/heavy.sh swift test --filter <TypeName>`. `--filter` matches type and test function names (for example `TrackpadLayoutRecognizerTests`), not `@Suite` display names.
  - Touch only the files your task lists. If the build fails in a file outside your list, another lane is mid edit: wait a minute and retry, never fix it.
  - Commit only your paths: `git commit -m "<msg>" -- <path> <path>` (never `git add -A` or `git commit -a`). End messages with a blank line and `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
  - No push, PR, install, app launch, pkill or killall.

## Review Focus

1. **A plain two finger right click with a layout on.** Held only until its up, then replayed at once; a scroll that starts from two resting fingers replays a held right click. Pinned by `twoFingerClickWithoutArmingReplaysAtItsUp` and `twoFingerScrollReplaysAHeldRightClick` (Task 6).
2. **Fingers landing a little apart.** A third finger 60 ms late makes three, not two; one landing after 0.10 s blocks the press. Pinned by `staggeredLandingCountsEveryFinger` and `fingerAfterTheLandWindowBlocks` (Task 2).
3. **A deep press in an edge, then more fingers.** Never two arms, never a layout. Pinned by `edgeArmedPressNeverArmsALayout` (Task 6).
4. **A slow two finger deep press past 250 ms.** The right down is replayed, its up is delivered, the press still arms. Pinned by `aRightDownReplayedByTheDeadlineKeepsItsUp` (Task 3).
5. **Screens left of or above the main one, and too few windows.** Slots convert to negative AX coordinates correctly; one window moves nothing; an unmatched window is skipped and the next fills its slot. Pinned by `slotsOnAScreenAboveTheMainOne`, `slotsOnAScreenLeftOfTheMainOne` (Task 4), `oneWindowMovesNothing` and `unmatchedWindowIsSkipped` (Task 4).

---

## Lanes

| Lane | Tasks | Files (disjoint across concurrent lanes) | Depends on | Tier |
| --- | --- | --- | --- | --- |
| 0 | T1 | see T1 | none | Sonnet medium |
| A | T2, then T6 | see T2, T6 | T1 (T6 also T3) | Opus high |
| C | T3 | see T3 | none | Opus high |
| G | T4 | see T4 | T1 | Sonnet medium |
| D | T5, then T8 | see T5, T8 | T1 (T8 all) | Sonnet medium |
| W | T7 | see T7 | T4, T6 | Opus high |

Run T1 and T3 at once. When T1 lands, start T2, T4 and T5. T6 waits for T2 and T3. T7 waits for T4 and T6. T8 is last. T1 makes the one line change in `TrackpadFeature.swift` and `TrackpadGestureRecognizer.swift` before anyone else touches them.

### Task 1: Options, layout enum and action (Lane 0)

**Files:**
- Modify: `Sources/IslandCore/Trackpad/TrackpadOptions.swift`, `Sources/IslandCore/Trackpad/TrackpadGestureRecognizer.swift` (only the `TrackpadAction` enum), `Sources/Island/Features/Trackpad/TrackpadFeature.swift` (only `apply`: add `case .layout: break`, replaced in T7)
- Test: `Tests/IslandCoreTests/TrackpadOptionsTests.swift`

**Interfaces:**
- Produces:
  - `public enum TrackpadWindowLayout: Int, CaseIterable, Sendable { case two = 2, three = 3, four = 4 }` (in `TrackpadOptions.swift`), `var fingers: Int { rawValue }`, `init?(fingers: Int)`.
  - `TrackpadOptions.layoutTwo`, `layoutThree`, `layoutFour: Bool`; init gains `layoutTwo: Bool = false, layoutThree: Bool = false, layoutFour: Bool = false` after `forceGate`; `defaults` has all three false.
  - `func layoutEnabled(_: TrackpadWindowLayout) -> Bool`; `var largestLayoutFingers: Int?` (nil when none on); `anyEnabled` also true when any layout is on.
  - `TrackpadAction.layout(TrackpadWindowLayout)`.
- [ ] **Step 1: Write the failing tests:** `layoutsAreOffByDefault`; `layoutEnabledFollowsEachFlag`; `largestLayoutFingers` (none nil, two and three on gives 3); `anyEnabledCountsLayouts` (every edge and corner off, `layoutFour` on gives true); `windowLayoutFingers` (`init(fingers: 1)` and `5` nil, `3` is `.three`).
- [ ] **Step 2: Run** `heavy.sh swift test --filter TrackpadOptionsTests`. Expected: build fails on missing members.
- [ ] **Step 3: Implement** the Interfaces and the no-op case.
- [ ] **Step 4: Run** `heavy.sh swift test --filter Trackpad` and `heavy.sh swift build`. Expected: pass, clean.
- [ ] **Step 5: Commit** `feat(trackpad): window layout options and action`.

### Task 2: Layout recognizer (Lane A)

**Files:**
- Create: `Sources/IslandCore/Trackpad/TrackpadLayoutRecognizer.swift`, `Tests/IslandCoreTests/TrackpadLayoutRecognizerTests.swift`

**Interfaces:**
- Consumes: T1; `TrackpadFrame`, `TrackpadContact`, `TrackpadHoldPhase`, `TrackpadGestureRecognizer.slideTravel`, `.palmSize`, `.forceTapMaxHold`, `.candidateWatchdog`, `.slideWatchdog`.
- Produces `public struct TrackpadLayoutRecognizer: Sendable`:
  - `static let landWindow: TimeInterval = 0.10`, `doubleTapGap: TimeInterval = 0.5`, `maxArmedMovement = 0.03`.
  - `init(options:)`, `mutating func handle(_ frame: TrackpadFrame, mayArm: Bool) -> [TrackpadAction]`, `tick(now:)`, `update(options:)`, `reset()`, each `-> [TrackpadAction]`.
  - `var holdPhase: TrackpadHoldPhase`, `var isArmed: Bool`.
- Rules the tests do not fully fix: per press keep the first landing time, each contact's landing and arm points, and the count at arm. `mayArm` false on any frame blocks the press. Ignores `options.forceGate` (layouts always need the press). Phase is `.candidate` only with 2 or more contacts, count at most `largestLayoutFingers`, not blocked and not armed; `.armed` from `.arm` to `.disarm`; else `.idle`. Between presses the recognizer remembers `(count, lastLift)` of a counting first press.
- [ ] **Step 1: Write the failing tests** in `struct TrackpadLayoutRecognizerTests` (all layouts on, Deep, contacts size 8; `press(n, p, t)` puts n contacts 0.1 apart at y 0.5):
  - `twoFingerDoubleDeepPressLaysOutTwo`: land p80 at t0, p600 at t0+0.12 gives `[.arm]`, lift at t0+0.3 gives `[.disarm]`, land at t0+0.5, p600 at t0+0.62 gives `[.arm]`, lift gives `[.layout(.two), .disarm]`.
  - `threeAndFourFingersLayOutTheirs` (arguments 3 and 4).
  - `singleDeepPressDoesNothing`: one counting press, then nothing for 1 s: no `.layout`.
  - `secondPressAfterTheGapStartsOver`: second press lands 0.6 s after the lift: its lift gives `[.disarm]`.
  - `lightPressesNeverArm`: p450 with Deep: `[]` throughout; the same with Firm arms.
  - `armNeedsEveryFinger`: p600 and p300 with Deep never arms; both p600 arms.
  - `armWaitsForTheLandWindow`: p600 from the first frame: `[]` at t0+0.05, `[.arm]` at t0+0.10.
  - `staggeredLandingCountsEveryFinger`: two at t0, a third at t0+0.06, p600 at t0+0.12: with only `layoutThree` on, arms and the double press gives `.layout(.three)`; with only `layoutTwo` on, never arms.
  - `fingerAfterTheLandWindowBlocks`: a third finger at t0+0.15: no arm until every finger lifts.
  - `fingerAddedWhileArmedSpoilsThePress`: lift gives `[.disarm]`, and the next valid press is a first press.
  - `movementBeforeArmingBlocks`: one contact moves 0.04, then p600: no arm.
  - `movementWhileArmedSpoilsThePress`: 0.03 from the arm point: no layout from that pair.
  - `longPressDoesNotCount`: lift 1.1 s after arming.
  - `differentCountOnTheSecondPressStartsOver`: 2 then 3 gives no layout; another 3 gives `.layout(.three)`.
  - `liftOrderDoesNotMatter`: fingers lift one per frame; the layout comes on the last lift.
  - `disabledCountsNeverArm`: defaults: nothing, `holdPhase` always `.idle`.
  - `palmAndFiveFingersBlock`.
  - `oneFingerIsLeftAlone`: one contact at p600: `[]`, `.idle`.
  - `mayArmFalseBlocksThePress`.
  - `holdPhaseFollowsThePress`: 1 contact `.idle`, 2 contacts `.candidate`, armed `.armed`, between presses `.idle`, blocked `.idle`, 4 contacts with only `layoutTwo` on `.idle`.
  - `watchdogs`: candidate silent 0.31 s is dropped; armed silent 1.6 s gives `[.disarm]`.
  - `resetDisarms`; `turningTheLayoutOffWhileArmedNeverLaysOut` (`update` gives `[]`, lift gives `[.disarm]`).
- [ ] **Step 2: Run** `heavy.sh swift test --filter TrackpadLayoutRecognizerTests`. Expected: build fails.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the same filter. Expected: pass.
- [ ] **Step 5: Commit** `feat(trackpad): multi finger force double tap recognizer`.

### Task 3: Right button in the event hold (Lane C)

**Files:**
- Modify: `Sources/IslandCore/Trackpad/TrackpadEventHold.swift`, `Tests/IslandCoreTests/TrackpadEventHoldTests.swift`

**Interfaces:**
- Produces: `TrackpadPointerEvent` gains `.rightDown`, `.rightUp`, `.rightDragged`.
- Rules: the right button has its own fate (`none`, `held`, `delivered`, `swallowed`) and follows exactly the left button's rules for down, up and dragged, including holding behind a pending replay. `.pressure` holds when either fate is `held`. Arming turns every held fate into swallowed; a replay turns every held fate into delivered. Every existing test stays as is.
- [ ] **Step 1: Write the failing tests** in `TrackpadEventHoldTests`: `rightEventsPassWhenIdle`; `rightClickInACandidateReplaysAtItsUp` (down `.hold(1)`, up `(.hold(2), .replay(through: 2))`); `armingDropsAHeldRightClickAndSwallowsItsUp`; `aRightDownReplayedByTheDeadlineKeepsItsUp`; `rightDraggedFollowsItsDown`; `leftAndRightKeepSeparateFates` (left down delivered while idle, candidate, right down held, armed drops it, left up passes, right up swallows); `rightButtonEventsWaitBehindAPendingReplay`.
- [ ] **Step 2: Run** `heavy.sh swift test --filter TrackpadEventHoldTests`. Expected: build fails on the new cases.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `heavy.sh swift test --filter Trackpad`. Expected: pass.
- [ ] **Step 5: Commit** `feat(trackpad): hold and swallow right clicks too`.

### Task 4: Window layout geometry and picking (Lane G)

**Files:**
- Create: `Sources/IslandCore/Windows/WindowLayoutGeometry.swift`, `Sources/IslandCore/Windows/WindowLayoutPicker.swift`, `Tests/IslandCoreTests/WindowLayoutTests.swift`

**Interfaces:**
- Consumes: T1 (`TrackpadWindowLayout`), `CaptureGeometry.cgRect(fromAppKit:primaryHeight:)`.
- Produces:
  - `public enum WindowLayoutGeometry`: `static func slots(_: TrackpadWindowLayout, in visible: CGRect) -> [CGRect]` (AppKit space, slot order from Global Constraints); `static func axFrames(_: TrackpadWindowLayout, windowCount: Int, visibleFrame: CGRect, primaryHeight: CGFloat) -> [CGRect]` (empty under 2 windows, else the first `min(windowCount, slots)` slots in AX space); `static func screenIndex(containing: CGPoint, frames: [CGRect]) -> Int?` (half open match first, then inclusive edges, else nil).
  - `public struct LayoutWindow: Equatable, Sendable { id: UInt32; pid: Int32; frame: CGRect; layer: Int; alpha: Double; title: String? }` with `init?(info: [String: Any])` reading the `kCGWindow*` keys (title nil when missing or empty).
  - `public struct AXWindowSnapshot: Equatable, Sendable { frame: CGRect; title: String?; standard: Bool; settable: Bool; minimized: Bool; fullScreen: Bool }`.
  - `public enum WindowLayoutPicker`: `static let minSide: CGFloat = 80`, `static let matchTolerance: CGFloat = 2`; `static func candidates(_: [LayoutWindow], ownPID: Int32, screen: CGRect, screens: [CGRect]) -> [LayoutWindow]` (CG space, order kept); `static func assign(_ candidates: [LayoutWindow], ax: [Int32: [AXWindowSnapshot]], limit: Int) -> [(window: LayoutWindow, axIndex: Int)]`.
- [ ] **Step 1: Write the failing tests** in `struct WindowLayoutTests`, primary height 982, visible `(0, 70, 1512, 874)`:
  - `twoWindowsSplitTheVisibleFrame`: AX `(0, 38, 756, 874)` and `(756, 38, 756, 874)`.
  - `threeWindowsHalfAndRightQuarters`: `(0, 38, 756, 874)`, `(756, 38, 756, 437)`, `(756, 475, 756, 437)`.
  - `fourWindowsQuadrants`: `(0, 38)`, `(756, 38)`, `(0, 475)`, `(756, 475)`, each `756 x 437`.
  - `oddSizesRoundDownToTheLeftAndBottom`: width 1511 gives 755 and 756 at x 755; slots never overlap and their union is the visible frame.
  - `slotsOnAScreenAboveTheMainOne`: visible `(0, 982, 2560, 1415)` gives left half `(0, -1415, 1280, 1415)`.
  - `slotsOnAScreenLeftOfTheMainOne`: visible `(-1920, 0, 1920, 1055)` gives left half `(-1920, -73, 960, 1055)`.
  - `oneWindowMovesNothing` (0 and 1 give `[]`); `fewerWindowsFillTheFirstSlots` (Four with 3 gives TL, TR, BL).
  - `screenUnderThePointer`: `(100, 982)` with main and the screen above picks the one above; `(1512, 500)` with only main picks main; far away is nil.
  - `parsesAWindowDictionary`, `rejectsAWindowWithoutBounds`.
  - `candidatesKeepOrderAndFilter`: drops layer 8, alpha 0, a 60 pt wide window, Island's pid, and a window mostly on the other screen.
  - `assignMatchesByFrame`; `titleBreaksATie`; `aMismatchedTitleFallsBackToAXOrder`; `unmatchedWindowIsSkipped` (the next candidate fills the slot); `nonStandardMinimizedFullScreenAndFixedWindowsNeverMatch`; `anAXWindowIsUsedOnce`; `assignStopsAtTheLimit`.
- [ ] **Step 2: Run** `heavy.sh swift test --filter WindowLayoutTests`. Expected: build fails.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the same filter. Expected: pass.
- [ ] **Step 5: Commit** `feat(windows): layout geometry and window picking`.

### Task 5: Settings toggles (Lane D)

**Files:**
- Modify: `Sources/IslandCore/Settings/PrefKey.swift`, `Sources/IslandCore/Settings/SettingsPage.swift`, `Sources/Island/App/Prefs.swift`, `Sources/Island/Settings/SettingsPages.swift`, `Tests/IslandCoreTests/SettingsPagesTests.swift`

**Interfaces:**
- Consumes: T1.
- Produces: `PrefKey.trackpadLayoutTwo = "trackpad.layoutTwo"`, `.trackpadLayoutThree = "trackpad.layoutThree"`, `.trackpadLayoutFour = "trackpad.layoutFour"`, placed `.control(.trackpad)`, registered false; `Prefs.trackpadOptions()` passes them.
- [ ] **Step 1: Write the failing tests:** `trackpadKeysUseTheirPrefix` expects 10 keys; `eachControlIsOnThePageThatOwnsItsFeature` adds the three keys to `.trackpad`.
- [ ] **Step 2: Run** `heavy.sh swift test --filter SettingsPageTests`. Expected: fail.
- [ ] **Step 3: Implement** keys, placement, defaults and Prefs.
- [ ] **Step 4: Implement** the page: in `TrackpadSettings`, three `@AppStorage` Bools (default false) and a new untitled `SettingsGroup` after the first group and before the Accessibility group, with `ToggleRow(title: "Two windows")`, `"Three windows"`, `"Four windows"`.
- [ ] **Step 5: Run** `heavy.sh swift test --filter SettingsPageTests` and `heavy.sh swift build`. Expected: pass, clean.
- [ ] **Step 6: Commit** `feat(trackpad): window layout toggles on the Trackpad page`.

### Task 6: Input core composition (Lane A)

**Files:**
- Modify: `Sources/IslandCore/Trackpad/TrackpadInputCore.swift`, `Tests/IslandCoreTests/TrackpadInputCoreTests.swift`

**Interfaces:**
- Consumes: T2, T3.
- Produces (signatures unchanged): `frame` feeds the edge recognizer, then `layouts.handle(merged, mayArm: !recognizer.isArmed)`, appending edge actions first. `tick`, `update(options:)` and `reset` feed both in the same order. `buttonDown` stays edge only. `holdPhase` is armed if either is armed, else candidate if either is, else idle. `holdsPointer` adds `layouts.isArmed`.
- [ ] **Step 1: Write the failing tests** in `TrackpadInputCoreTests` (options with `layoutTwo` on):
  - `twoFingerDoubleDeepPressQueuesTheLayout`: `takeActions()` gives `[.arm, .disarm, .arm, .layout(.two), .disarm]`.
  - `twoFingerClickIsHeldThenDroppedOnArm`: two contacts at p80, `pointer(.rightDown)` is `.hold(1)`, a p600 frame after 0.10 s returns `.drop(through: 1)`, `.rightUp` swallows.
  - `twoFingerClickWithoutArmingReplaysAtItsUp`.
  - `twoFingerScrollReplaysAHeldRightClick`: held, then both contacts move 0.05: `.replay(through: 1)`.
  - `edgeArmedPressNeverArmsALayout`: one finger in the right edge at p600 gives `[.arm]`; a second finger at p600 after 0.10 s adds nothing; lifting gives `[.disarm]` once.
  - `oneFingerClickOnThePadBodyPasses`: one contact mid pad, layouts on: `.leftDown` passes.
  - `holdsPointerWhileALayoutPressIsArmed`; `resetDisarmsALayoutPress`.
  - `layoutsWorkWithEveryEdgeOff`.
- [ ] **Step 2: Run** `heavy.sh swift test --filter TrackpadInputCoreTests`. Expected: fail.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `heavy.sh swift test --filter Trackpad`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(trackpad): compose layout taps with the edge gestures`.

### Task 7: App wiring: mover, right button mask, feature (Lane W)

**Files:**
- Create: `Sources/Island/Features/Trackpad/WindowLayoutMover.swift`
- Modify: `Sources/Island/Features/Trackpad/TrackpadClickTap.swift`, `Sources/Island/Features/Trackpad/TrackpadFeature.swift`

**Interfaces:**
- Consumes: T4, T6.
- Produces: `@MainActor final class WindowLayoutMover` with `func apply(_: TrackpadWindowLayout)`.
- Rules:
  - `apply` on main: `AXIsProcessTrusted()` or log once ("window layouts need Accessibility") and return. Read `NSEvent.mouseLocation`, `NSScreen.screens` frames and visible frames, primary height `NSScreen.screens.first?.frame.height`; pick the screen with `screenIndex`, falling back to `NSScreen.main`. Then hop to one serial queue ("Island window layouts", `.userInitiated`).
  - On the queue: window list, `LayoutWindow(info:)`, `candidates` (screens converted to CG with `CaptureGeometry.cgRect`), AX snapshots per pid on demand (`AXUIElementSetMessagingTimeout(app, 0.25)`, `kAXWindowsAttribute`, subrole, `kAXMinimizedAttribute`, `"AXFullScreen"`, `AXUIElementIsAttributeSettable` for position and size), `assign` with the slot count; under 2 assigned, stop. Then for each: size, position, size via `AXValueCreate`.
  - `TrackpadClickTap`: mask adds `rightMouseDown`, `rightMouseUp`, `rightMouseDragged`; `kind(of:)` maps them to `.rightDown`, `.rightUp`, `.rightDragged`.
  - `TrackpadFeature.apply`: `.layout(let layout)` calls `layouts.apply(layout)`. Nothing else changes: `.arm` and `.disarm` already hold and restore the pointer.
- [ ] **Step 1: Implement** the above. There is no app test target; the logic is pinned in T2 to T6.
- [ ] **Step 2: Run** `heavy.sh swift build`. Expected: clean, no new warnings in these files.
- [ ] **Step 3: Run** `heavy.sh swift test --filter Trackpad`. Expected: pass.
- [ ] **Step 4: Commit** `feat(trackpad): move windows on a layout tap`.

### Task 8: Changelog and final gate (Lane D)

**Files:**
- Modify: `CHANGELOG.md`

- [ ] **Step 1:** Under `## Unreleased`, after the trackpad entries, add: "- Trackpad window layouts. Rest two, three or four fingers and press deep twice to arrange the frontmost windows on the screen under the pointer: two side by side, three with one on the left half and two stacked on the right, or four in quadrants. Turn each on in Settings, Trackpad. Moving windows needs Accessibility."
- [ ] **Step 2: Final gate.** `heavy.sh swift build`, `heavy.sh swift test`, `heavy.sh bash scripts/build-app.sh`. Expected: clean, all pass, ends with `Built build/Island.app`.
- [ ] **Step 3:** `grep -rn $'—\|–' Sources Tests CHANGELOG.md docs/superpowers`. Expected: no output.
- [ ] **Step 4: Commit** `docs: changelog for trackpad window layouts`.
- [ ] **Step 5: PR text (when Isaac asks for the PR):** include the spec's "Clashes with macOS gestures" note (Smart zoom, Look up, Force Click off) and the right click hold cost.
- [ ] **Step 6: Manual check (Isaac only, unverified until then):** the spec's hardware calibration list.

## Open decisions (defaults taken)

1. **Arm on the lowest pressure** (every finger past the threshold), not the sum or the highest. Fallback if 3 or 4 fingers cannot reach Deep: the mean.
2. **The layout fires on the second press's last lift**, not on its arm, so a second press that turns into a swipe never moves windows.
3. **Land window 0.10 s, and no arm before it closes.** Gap 0.5 s, press length 1.0 s, movement 0.04 before and 0.03 after arming.
4. **One window moves nothing**; fewer windows fill the first slots in order.
5. **Only windows on the screen under the pointer** (largest overlap); other screens untouched. No gaps, no raise or focus, no undo.
6. **Clicks with 2 or more resting fingers are held** while a layout could still match, so the two finger right click never opens a menu on a layout tap. Cost: ordinary two finger right clicks wait for their up while any layout is on.
7. **AX matching by pid, frame (2 pt) and title**, then AX order; unmatched windows are skipped. No private `_AXUIElementGetWindow`.
8. **Moves run on a background serial queue** with a 0.25 s AX timeout.
9. **A second press with a different count starts over** as a first press.
10. **Toggles in their own untitled group** above the Accessibility row; **the demo is unchanged**.
11. **Scroll and Smart zoom events are not swallowed** while armed; revisit only if hardware shows a leak.
