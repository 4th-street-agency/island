# Edge trigger Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Pushing the pointer against any free left or right edge of a rail display opens the rail right there, growing out of the edge; edges shared with another screen never trigger.

**Architecture:** IslandCore gains a pure `EdgeTrigger` (which spans of which edges trigger, and whether a pointer is on one) and an `EdgePush` accumulator (outward motion while pinned at an edge, with a hold after a close). `EdgeRailMetrics` gains `away` (the rail opened away from its rest place: fully hidden at rest, no grab area) and `anchor(forFirstRowAt:)`. The controller feeds every mouse move's `deltaX` to `EdgePush`, and on a push builds away metrics for the hit side and height, moving its window to that side for this opening only; after the close settles it returns to the rest metrics.

**Tech Stack:** Swift 6, SwiftPM, SwiftUI + AppKit, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-11-17-edge-trigger-design.md` (builds on `2026-11-13-rail-rings-design.md` and `2026-11-17-rail-tab-mode-design.md`).

## Global Constraints

- Only displays placed `left` or `right` take part; both their side edges count.
- A trigger span is the visible frame's vertical extent less every span where another screen touches that edge (overlapping part only). A side whose visible frame is inset from the screen frame (the Dock sits there) never triggers.
- On the edge: within `EdgeTrigger.edgeSlop = 2` pt of the screen's outer column, inside a trigger span.
- Push: outward motion summed while on the edge; opens at `EdgePush.threshold = 16` pt; resets on leaving the edge or `EdgePush.release = 4` pt of inward motion; never with a mouse button down; held after a close until the pointer leaves the edge once.
- A push whose height falls inside the rest hot zone, on the rest side, opens in place (today's path). The tab's 0.15 s dwell keeps working.
- Away opening: on the hit side; the first row's center at the pointer's height, then the existing clamp (12 pt inside the visible frame, `top`). Stored `island.placements` and `island.edgeAnchors` are never written by it.
- Away rail: slides out from fully hidden (peek 36 to 0) while the body grows, on `IslandMotion.railOpen`; closes in reverse on `railClose` after `EdgeRailMotion.shrinkDelay`; Reduce Motion fades. The resting tab or rings rail is not shown while the rail is away and fades back after the close. No grab area while away. A screen change closes it.
- Not while hidden (Hide Island, hidden in a full screen app), while placing after a drop, or during a press.
- Debug route: `island://debug?rail=edge&side=left|right&y=<points from the visible frame's top>` opens the first rail as if that edge were pushed there.
- Measured 2026-11-17 (probe, Isaac pushing the Studio Display's right edge): with the pointer pinned at x = 2560.0 (the frame's maxX itself, sometimes 2559.6) macOS kept reporting `deltaX` of 24 to 48 per `mouseMoved`. The move that brings the pointer onto the edge carries the whole approach (dx 251 seen), so it never counts toward the push: only moves that start on the edge do.
- IslandCore stays pure; `swift test` passes (989 today plus new tests). Install with `bash scripts/install.sh`; verify by tight crops of the edge only, never by moving the pointer. Never use `island://debug?breaks=reset|soon`. Record and restore `island.placements`, `island.edgeAnchors` and `rail.rings` around any test. No em or en dashes in copy or comments.

## Review Focus

1. Pushing on after the rail closed (close delay, Escape, click off) must not reopen it until the pointer leaves the edge: Task 2 `holdAfterClose`.
2. A pointer crossing from the MacBook to a monitor (moving fast, outward motion at the shared edge): never opens. Task 1 `sharedEdgeDoesNotTrigger` and `sideAt` on a shared span.
3. A push near the bottom or top of the screen: the rail is clamped fully on screen, not cut off. Task 3 `firstRowClampsNearBottom`.
4. A push at the tab's height on the rest side opens in place, not as an away rail with the tab fading. Task 4 Step 3 rule, checked by a debug route crop.
5. Unplugging or rearranging screens while the rail is away: it closes and the rest tab comes back on its stored side. Task 4 Step 4.

---

### Task 1: Core: which edges trigger

**Files:**
- Create: `Sources/IslandCore/Geometry/EdgeTrigger.swift`
- Test: `Tests/IslandCoreTests/EdgeTriggerTests.swift`

**Interfaces:**
- Produces (all AppKit screen points, y up):
  - `public enum EdgeTrigger { public static let edgeSlop: CGFloat = 2 }`
  - `public static func spans(frame: CGRect, visible: CGRect, others: [CGRect]) -> [EdgeSide: [ClosedRange<CGFloat>]]`: for each side, the y ranges that trigger, in ascending order; a side with none maps to `[]`. Another screen touches the right edge when `abs(other.minX - frame.maxX) <= 1`, the left when `abs(other.maxX - frame.minX) <= 1`, and the removed range is the y overlap of `other` with the visible range. A side is dropped when the visible frame is inset on it by more than 0.5 (`visible.minX > frame.minX + 0.5` for left, `visible.maxX < frame.maxX - 0.5` for right).
  - `public static func side(at p: CGPoint, frame: CGRect, spans: [EdgeSide: [ClosedRange<CGFloat>]]) -> EdgeSide?`: `.left` when `p.x <= frame.minX + edgeSlop`, `.right` when `p.x >= frame.maxX - edgeSlop`, and `p.y` is inside one of that side's spans; else nil.

- [ ] **Step 1: Write the failing tests** in `@Suite("Edge trigger")`, with the MacBook `frame = CGRect(x: 0, y: 0, width: 1736, height: 1133)`, `visible = CGRect(x: 0, y: 0, width: 1736, height: 1088)`:
  - `aloneBothSidesTrigger`: no others: `spans[.left] == [0...1088]`, `spans[.right] == [0...1088]`.
  - `sharedEdgeDoesNotTrigger`: other `CGRect(x: 1736, y: -200, width: 2560, height: 1440)` (taller, covers the edge): `spans[.right] == []`, `spans[.left] == [0...1088]`.
  - `partialOverlapKeepsTheRest`: other `CGRect(x: 1736, y: 600, width: 1000, height: 800)`: `spans[.right] == [0...600]`.
  - `otherOnTheLeft`: other `CGRect(x: -2560, y: 0, width: 2560, height: 1440)`: `spans[.left] == []`, right full.
  - `dockSideDoesNotTrigger`: `visible = CGRect(x: 80, y: 0, width: 1656, height: 1088)`: `spans[.left] == []`.
  - `notTouchingIsIgnored`: other `CGRect(x: 1800, y: 0, width: 100, height: 100)` (a gap): right full.
  - `sideAt`: with no others, `side(at: CGPoint(x: 0, y: 500))` is `.left`, `(x: 1735, y: 500)` is `.right`, `(x: 3, y: 500)` is nil, `(x: 0, y: 1100)` (in the menu bar) is nil; with the covering other, `(x: 1735, y: 500)` is nil.

- [ ] **Step 2: Run** `swift test --filter "Edge trigger"`. Expected: build fails (no `EdgeTrigger`).
- [ ] **Step 3: Implement** the Interfaces above.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(rail): which screen edges open the rail`.

### Task 2: Core: the push

**Files:**
- Create: `Sources/IslandCore/State/EdgePush.swift`
- Test: `Tests/IslandCoreTests/EdgeTriggerTests.swift` (new `@Suite("Edge push")`)

**Interfaces:**
- Produces:
  - `public struct EdgePush: Equatable, Sendable` with `public static let threshold: CGFloat = 16`, `public static let release: CGFloat = 4`, `public init()`, `public private(set) var held: Bool`.
  - `public mutating func moved(on side: EdgeSide?, deltaX: CGFloat, buttonsDown: Bool) -> Bool`: true exactly once, on the move that brings the outward sum to `threshold` or more. Outward is `deltaX < 0` on `.left`, `deltaX > 0` on `.right`. The first move on a side (the previous move was off it, or on the other side) only arms the push and adds nothing; inward motion adds to an inward sum that resets everything once it reaches `release`. `side == nil` resets the sums and lets go of a hold. `buttonsDown` resets the sums and returns false. While held, returns false.
  - `public mutating func hold()`: holds until the pointer leaves the edge (`side == nil`) or moves `release` inward; also resets the sums.

- [ ] **Step 1: Write the failing tests**. Convention: apart from `arrivalDoesNotCount`, every sequence below starts with an arriving move of -1 on `.left` (+1 on `.right`), and so does every return to the edge after `moved(on: nil, ...)`; the deltas listed come after it.
  - `arrivalDoesNotCount`: the first move on `.left` with -251 returns false; the next -16 returns true.
  - `opensAtThreshold`: on `.left`, after an arriving move of -1, deltas -5, -5, -5 return false; the next -1 returns true; a further -10 returns false (fires once).
  - `rightIsPositive`: on `.right`, +16 in one move returns true; on `.left`, +16 returns false.
  - `leavingResets`: -10 on `.left`, then `moved(on: nil, ...)`, then -10 on `.left` is false.
  - `inwardRelease`: -10 on `.left`, then +4 (inward) then -10 is false; +3 inward does not reset (-10, +3, -6 is true).
  - `buttonsDownNeverOpens`: -20 with `buttonsDown: true` is false and the next -10 without buttons is false.
  - `holdAfterClose`: after `hold()`, -40 on `.left` is false; after `moved(on: nil, ...)` the hold is gone (`held == false`) and -16 is true; after `hold()`, +4 inward also lets go.
- [ ] **Step 2: Run** `swift test --filter "Edge push"`. Expected: build fails.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(rail): the push against a screen edge`.

### Task 3: Core: the away rail's geometry

**Files:**
- Modify: `Sources/IslandCore/Geometry/EdgeRailMetrics.swift`
- Test: `Tests/IslandCoreTests/EdgeRailMetricsTests.swift` (new `@Suite("Edge rail away")`)

**Interfaces:**
- Produces:
  - `public var away: Bool` (default `false`, a new trailing init parameter `away: Bool = false`): the rail opened away from its rest place.
  - `peek` is `railWidth` (36) when `away`, so at rest the shape is fully past the edge.
  - `grabArea(open:)` is `.null` when `away`, open or not; `hotZone` is `.null` when `away`.
  - `public func anchor(forFirstRowAt y: CGFloat) -> CGFloat`: the anchor whose (unclamped) `top` puts `rowFrame(0).midY` at `y` (window local, y down). Built on `anchor(forTop:)` with the first row's offset from `top`.

- [ ] **Step 1: Write the failing tests** (height 1088, the tab mode ringless layout and a rings layout `EdgeRailLayout(visible: EdgeRailTool.allCases, rings: Set(EdgeRailTool.ringTools))`):
  - `firstRowUnderPointer`: for y in 300, 500 and both layouts, `EdgeRailMetrics(height: 1088, layout: l, anchor: m.anchor(forFirstRowAt: y), away: true).rowFrame(0).midY` is within 0.001 of y.
  - `firstRowClampsNearBottom`: y = 1080: the away metrics' `openRail.maxY <= 1088 - 12` and `top >= 12`; y = 5: `top == 12`.
  - `awayHidesAtRest`: `peek == 36`, `grabArea(open: false) == .null`, `grabArea(open: true) == .null`, `hotZone == .null`; `openRail` equals the same metrics with `away: false`.
  - `awayLeftMirrors`: away on `.left`: `shapeOrigin.x == 0` and `openRail.minX == 0`.
- [ ] **Step 2: Run** `swift test --filter "Edge rail away"`. Expected: build fails.
- [ ] **Step 3: Implement.** Every other frame is unchanged by `away`.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(rail): geometry for a rail opened away from its rest place`.

### Task 4: App: open from the edge

**Files:**
- Modify: `Sources/Island/Window/EdgeRailController.swift`
- Modify: `Sources/Island/Views/EdgeRail/EdgeRailView.swift`
- Modify: `Sources/Island/App/DebugRouter.swift`, `Sources/Island/Window/IslandWindowManager.swift` (the `rail=edge` route)

**Interfaces:**
- Consumes: `EdgeTrigger.spans/side(at:)` (Task 1), `EdgePush` (Task 2), `EdgeRailMetrics.away`, `anchor(forFirstRowAt:)` (Task 3).
- Produces: `EdgeRailController.openFromEdge(side: EdgeSide, y: CGFloat)` (y in window local points from the visible frame's top), used by the push and the debug route; `Notification.Name.islandRailEdgeDebug` carrying `RailEdgeRequest(side:y:)`.

- [ ] **Step 1: (settled)** `deltaX` is reported at a pinned edge (see Global Constraints). Nothing to do.
- [ ] **Step 2: Spans.** `reposition(on:)` computes and stores `EdgeTrigger.spans(frame: screen.frame, visible: screen.visibleFrame, others: NSScreen.screens.filter { $0.displayID != displayID }.map(\.frame))`. Only a rail display has a controller, so nothing else is needed for top placed displays. If the rail is away when `reposition` runs, it closes first (`send(.escape)`) and returns to rest metrics and the stored side.
- [ ] **Step 3: The push.** The global and local `mouseMoved` monitors pass the event to `update(_ event: NSEvent?)`; with an event, `push.moved(on: EdgeTrigger.side(at: NSEvent.mouseLocation, frame: screen.frame, spans:), deltaX: event.deltaX, buttonsDown: NSEvent.pressedMouseButtons != 0)` runs first, while the rail is closed, not hidden, not placing, with no press. When it returns true: if the pointer's height (window local) is inside the rest `hotZone`'s y range and the side is the rest side, open as `dwelled()` does; else `openFromEdge(side:y:)`. Every close of the rail (`send(.left)`, `.escape`) calls `push.hold()`.
- [ ] **Step 4: `openFromEdge`.** Moves the panel to `Self.frame(on: screen, side: side)` when the side differs, sets `railModel.metrics` to the rest metrics with `side: side, anchor: metrics.anchor(forFirstRowAt: y), away: true` in one plain transaction (so the view starts fully hidden), then on the next run loop sends `.dwelled` and `openedAtPointer`. When the rail has closed and `EdgeRailMotion.shrinkDelay` plus `IslandMotion.railClose.settleTime` has passed (or at once with Reduce Motion), `reposition(on:)` restores the stored side and metrics, and the rest tab or rings rail fades in (`IslandMotion.hoverIn`).
- [ ] **Step 5: The view.** While `metrics.away`, the shape's rest peek is 36 (from the metrics) so it slides out of the edge as it grows and slides back on the close; nothing else changes in `grow(from:to:)`. The restore in Step 4 brings the rest copy back with an opacity fade, not a slide.
- [ ] **Step 6: The debug route.** `rail=edge&side=left|right&y=<n>` posts `islandRailEdgeDebug`; the manager calls `openFromEdge` on the first rail, and the rail is held open until the pointer has come and gone, as `rail=open` does.
- [ ] **Step 7: Build, test, install.** `swift build && swift test` (all pass), then `bash scripts/install.sh`.
- [ ] **Step 8: Verify by crops only.** Record `island.placements`, `island.edgeAnchors`, `rail.rings`. Then: `open -g "island://debug?rail=edge&side=left&y=300"` and crop the left edge (the rail open on the left, first row at y 300 from the visible top, no tab on the right); `rail=close` and crop both edges after 1 s (left empty, the tab back on the right); `rail=edge&side=right&y=1050` and crop (clamped fully on screen); `rail=edge&side=right&y=<the tab's center>` and crop (opens in place). Repeat the first with `rail.rings` on. Restore every recorded value. Ask Isaac for one real push on each free edge and report what he saw.
- [ ] **Step 9: Commit** `feat(rail): push any free screen edge to open the rail there`.
