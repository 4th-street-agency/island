# Edge Rail with Rings Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The edge rail rests as a slim black rail with up to three progress rings (Now Playing, next call, next break) and grows downward in place into the full tool bar on hover, without its rings moving.

**Architecture:** IslandCore gains the ring values (`EdgeRailRing`), the row layout (`EdgeRailLayout`) and a rewritten `EdgeRailMetrics` (36 pt rail flush with the edge, S curve shoulders, ring and tool rows, the rest position clamp), all tested. The app draws one `EdgeRailShape` whose body height springs between its rest and open heights, with ring rows that never move and tool rows that sharpen in below a divider. `EdgeRailController` feeds the rings once a second from `AppModel`, holds the row layout while the rail is open, and moves the hot zone, the press and the drop from the old tab to the rest rail.

**Tech Stack:** Swift 6 SwiftPM (`IslandCore`, `Island`), AppKit, SwiftUI, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-11-13-rail-rings-design.md` (binding). It supersedes the resting tab and the floating capsule rail of `docs/superpowers/specs/2026-11-10-edge-rail-design.md`; that spec's card, label, drag and placement rules still hold where this plan does not change them. Prototype numbers were read from `.superpowers/brainstorm/52726-1794603483/content/rail-hover-v3.html` in the main checkout (git-ignored).

## Global Constraints

- Branch `feat/rail-rings` (already checked out; base acd9f61). Do not switch branches. Commit after every task, author and committer Isaac Winters <Isaac@4thstreetagency.com>; every message ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. No GitHub Actions. Never merge, never push.
- Gate after every task: `swift build` and `swift test` both pass (962 tests at the start; the count only grows, less any old-frame tests the task replaces). Pure logic in IslandCore, tests first, Swift Testing.
- Isaac uses the Mac while agents work: never move the pointer, never send synthetic input, never capture the whole screen, never change System Settings or permissions. Verify the running app only with `bash scripts/install.sh`, `open -g "island://debug?..."` routes (`rail=open|card|close|place&tool=&side=&anchor=`, `demo=media|call|clear`, `breaks=reset|soon`, `displays=list`) and tight `screencapture -x -R<x>,<y>,<w>,<h>` crops of the rail (read its frame from `displays=list` with `/usr/bin/log show --last 1m --predicate 'subsystem == "com.4thstreet.island" AND category == "display"'`). Save crops under `/private/tmp/claude-501/rail-rings/`.
- Before any `rail=place`, record `defaults read com.4thstreet.island island.placements` and `island.edgeAnchors`; put both back exactly afterwards (`defaults write`, or `defaults delete` if they were absent), then `rail=place` back to the original side and anchor so the running app matches.
- Hover-open timing (the 0.15 s dwell), the close delay, hold-to-lift and dragging cannot be verified this way: they need a real pointer. Each task that touches them lists them under "By hand for Isaac" instead of claiming them.
- Copy: no em dashes or en dashes anywhere, in strings, comments or docs. The live stream "dash" value is the ASCII hyphen-minus `-` (U+002D). Doc comments match the surrounding density and cite dates and Isaac's rulings.
- Spec values, verbatim: width 36, flush with the screen edge; shoulders 36 across and 54 along the edge, top curve from (36, 0), control points (36, 34.5) and (0, 30), to (0, 54); bottom from (0, 0), control points (0, 24) and (36, 19.5), to (36, 54), edge at x = 36. Rest body 136 with three ring rows each 48, ring tops at 2, 50, 98. Ring 24 across, track 2.5 wide #2C2C2E, progress 2.5 wide, round caps, from 12 o'clock clockwise; icon filled SF Symbol 10 pt white; value 5 below the ring, 9.5 pt semibold white, tabular figures. Open body 362: a 1 pt divider 14 wide (#3A3A3C) at 140, one 36 pt row per other tool from 146, icons 16 pt white. Ring colors music #FF375F, call #30D158, break #FFD60A. Order: media, calendar, breaks, timer, agents, tray, clipboard, capture, settings. `hoverDelay` 0.15 s, `closeDelay` 0.3 s. Open: spring with about 3% overshoot settled by 0.52 s, divider and tools sharpen in staggered 0.03 s once the shape is mostly there. Close: tools fade 0.12 s, then the body shrinks with no overshoot in 0.38 s. Rest position clamped so the tallest open rail ends 12 above the visible frame's bottom, and 12 from the top. Outline 12% white, 50% with Increase Contrast, along the curved and outer edges only.
- Settled readings of the spec (recorded so no task re-decides them):
  - The anchor fraction places the vertical center of the rest rail in its full form (every enabled ring tool drawn as a ring). The rail's top therefore stays put while rings come and go; hidden rings shorten it from the bottom.
  - The call ring's event: the first of `EventPicker.upcoming` that has a meeting link, is not declined, and is either under way or starts today. That is the event the Calendar card lists first, so ring and card agree.
  - Breaks "done for the day" is a manual pause that runs to at least `BreakScheduler.morningAfter(now)` (Pause until tomorrow). Any shorter pause, smart pause or idle pause keeps the ring, undimmed.
  - Values: under an hour `m:ss` (music, seconds rounded up) or `Nm` (call and break, minutes rounded up); from 60 minutes whole hours `Nh`, capped at `99h`. Zero or less is `now` for call and break.
  - While the rail is open, being pressed or being placed, the set of ring rows is held: values keep updating, a ring that goes out of use keeps its last value, and a newly live ring waits. The held set is applied when the rail is back at rest.
  - On the open rail, presses on the ring area (top shoulder plus the rest body) go to the hold-to-drag press, so the rail can still be lifted after a hover opened it; a quick click there on a ring opens its card. Tool rows below keep their own buttons.
  - The hot zone and the press area at rest is the rest rail's bounding box (shoulders included).
  - `island://debug?demo=call&minutes=<n>` (beyond the spec, debug only, like `demo=media`) adds a 20 s stand-in call so the call ring can be checked without a calendar.

## Review Focus

1. **A ring goes out of use while the rail or a card is open** (the song is paused from the Now Playing card, a call ends, breaks start a break): rows must not shift under the pointer or the card. Pinned by `EdgeRailRingTests.heldRingsKeepTheirRowsUntilRest` (Task 2) and the controller's held layout (Task 5).
2. **Odd track data** (live stream with no duration, duration 0, NaN elapsed, a three hour mix): no crash, progress stays in 0...1, the value never exceeds five characters. Pinned by `EdgeRailRingTests.oddTracksStayInBounds` (Task 2).
3. **Calendar edge cases** (a call under way next to one about to start, a declined call, an event with no link first, tomorrow's call, an all-day event with a link): the ring shows the right call or hides. Pinned by `EdgeRailRingTests.theCallRingPicksTheRightEvent` (Task 2).
4. **The rail dropped low or a feature switched on later** (a taller open form): the open rail still ends 12 above the bottom, a stored anchor below the limit reads as the limit, a drop lower lands there and stores that. Pinned by `EdgeRailMetricsTests.theRestPositionLeavesRoomToOpen` and `EdgeRailDragTests.aDropKeepsTheRailTopWhereTheCopyWas` (Task 3).
5. **A click on the first tool rows of the open rail**: the rest rail's bottom shoulder overlaps the divider and the first tool rows once open, so a grab area that used the whole rest rail would swallow those clicks. Pinned by `EdgeRailMetricsTests.theOpenGrabAreaNeverCoversAToolRow` (Task 3).

---

### Task 1: Tool order and rail motion constants

Model tier: **mechanical** (cheap model).

**Files:**
- Modify: `Sources/IslandCore/Geometry/EdgeRailMetrics.swift` (the `EdgeRailTool` enum only)
- Modify: `Sources/IslandCore/Motion/IslandMotion.swift`
- Create: `Sources/IslandCore/Motion/EdgeRailMotion.swift`
- Test: `Tests/IslandCoreTests/EdgeRailMetricsTests.swift`, `Tests/IslandCoreTests/IslandMotionTests.swift`

**Interfaces:**
- Produces: `EdgeRailTool` cases in the order `media, calendar, breaks, timer, agents, tray, clipboard, capture, settings`; `public static let ringTools: [EdgeRailTool] = [.media, .calendar, .breaks]` on `EdgeRailTool`.
- Produces: `IslandMotion.railOpen = SpringSpec(stiffness: 196, damping: 20.16)` and `IslandMotion.railClose = SpringSpec(stiffness: 361, damping: 37.24)` (the prototype's zeta 0.72, omega 14 and zeta 0.98, omega 19).
- Produces: `public enum EdgeRailMotion` with `toolsOut: TimeInterval = 0.12`, `shrinkDelay: TimeInterval = 0.12`, `dividerIn: TimeInterval = 0.18`, `toolsIn: TimeInterval = 0.21`, `stagger: TimeInterval = 0.03`, `contentScale: CGFloat = 0.86`, `contentBlur: CGFloat = 6`, and `static func toolDelay(_ index: Int) -> TimeInterval` (`toolsIn + stagger * index`). Delays count from the start of the body's growth.

- [ ] **Step 1: Update the failing tests.** In `EdgeRailMetricsTests`: `toolsCarryTheirSymbolTitleAndTab` expects titles `["Now Playing", "Calendar", "Breaks", "Timer", "Agents", "Tray", "Clipboard", "Capture", "Settings"]`; `switchedOffFeaturesLeaveTheRail` expects `[.media, .breaks, .timer, .agents, .tray, .settings]` for `hiddenTabs: [.calendar, .clipboard]`; `toolsFollowTheFeatureSwitches` expects `[.breaks, .timer, .agents, .tray, .clipboard, .settings]` with Now Playing, Calendar and Capture off; new `#expect(EdgeRailTool.ringTools == [.media, .calendar, .breaks])`. In `IslandMotionTests` add `railSpringsMatchThePrototype`:

```swift
#expect(IslandMotion.railOpen == SpringSpec(stiffness: 196, damping: 20.16))
#expect(IslandMotion.railClose == SpringSpec(stiffness: 361, damping: 37.24))
let times = stride(from: 0.001, through: 2.0, by: 0.001).map { $0 }
let openPeak = times.map { IslandMotion.railOpen.value(at: $0) }.max() ?? 0
#expect(openPeak > 1.03 && openPeak < 1.045)                       // about 3% overshoot
#expect((times.last { abs(IslandMotion.railOpen.value(at: $0) - 1) > 0.01 } ?? 0) <= 0.52)
#expect((times.map { IslandMotion.railClose.value(at: $0) }.max() ?? 0) <= 1.001)   // no overshoot
#expect((times.last { abs(IslandMotion.railClose.value(at: $0) - 1) > 0.01 } ?? 0) <= 0.38)
#expect(IslandMotion.railOpen.value(at: EdgeRailMotion.dividerIn) >= 0.8)          // shape mostly there
#expect(EdgeRailMotion.toolDelay(0) == 0.21)
#expect(abs(EdgeRailMotion.toolDelay(5) - 0.36) < 1e-9)
#expect(EdgeRailMotion.toolsOut == 0.12 && EdgeRailMotion.shrinkDelay == 0.12)
```

- [ ] **Step 2: Run** `swift test --filter "EdgeRailMetricsTests|IslandMotionTests"`. Expected: FAIL (order and missing symbols).
- [ ] **Step 3: Implement.** Reorder the enum cases and update its doc comment (cite the spec date); add `ringTools`; add the two springs with a comment naming the prototype; create `EdgeRailMotion`.
- [ ] **Step 4: Run** `swift build && swift test`. Expected: all pass. `EdgeRailStateTests` should pass unchanged (the first tool is still `.media`); fix any other test that encoded the old order.
- [ ] **Step 5: Commit** `feat(rail-rings): rings first in the tool order, rail springs from the prototype`.

### Task 2: Ring values (`EdgeRailRing`)

Model tier: **integration** (standard model).

**Files:**
- Create: `Sources/IslandCore/State/EdgeRailRing.swift`
- Test: `Tests/IslandCoreTests/EdgeRailRingTests.swift`

**Interfaces:**
- Consumes: `EdgeRailTool.ringTools` (Task 1); `NowPlaying.elapsed(at:)`; `EventPicker.upcoming`; `BreakScheduler` (`phase`, `progressToBreak`, `focusUntilBreak`, `morningAfter(_:calendar:)`).
- Produces:

```swift
public struct EdgeRailRing: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case music, call, breaks
        public var tool: EdgeRailTool        // .media, .calendar, .breaks
        public var symbol: String            // "music.note", "video.fill", IslandSymbols.screenBreak
        public var colorHex: String          // "#FF375F", "#30D158", "#FFD60A"
    }
    public var kind: Kind
    public var progress: Double              // finite, 0...1; fuller always means sooner
    public var value: String                 // at most 5 characters
    public var spoken: String                // the ring's accessibility label
    public static let callLead: TimeInterval = 3600
    public static let liveValue = "-"
    public static func minutesText(_ seconds: TimeInterval) -> String
    public static func trackText(_ secondsLeft: TimeInterval) -> String
    public static func music(_ track: NowPlaying?, now: Date) -> EdgeRailRing?
    public static func nextCall(_ events: [CalendarItem], now: Date, calendar: Calendar) -> CalendarItem?
    public static func call(_ events: [CalendarItem], now: Date, calendar: Calendar) -> EdgeRailRing?
    public static func breaks(_ scheduler: BreakScheduler, enabled: Bool, now: Date, calendar: Calendar) -> EdgeRailRing?
    /// The rings in use, in ring order (music, call, breaks).
    public static func current(track: NowPlaying?, events: [CalendarItem], breaks: BreakScheduler,
                               breaksEnabled: Bool, now: Date, calendar: Calendar) -> [EdgeRailRing]
    /// The rings drawn while the layout is held: `shown`'s kinds in `shown`'s order, each with its fresh value
    /// when it has one and its last value when it has gone out of use. Kinds only in `fresh` are not added.
    public static func held(_ shown: [EdgeRailRing], fresh: [EdgeRailRing]) -> [EdgeRailRing]
}
```

Rules (from the Global Constraints' settled readings): `music` is nil unless the track has content and `isPlaying`; with no usable duration (nil, 0 or less, not finite) progress is 1 and value `-`; a non-finite elapsed counts as 0. `call` is nil when `nextCall` is nil; under way, progress 1 and `now`; else progress `1 - min(secondsLeft, 3600) / 3600`. `breaks` is nil when not enabled or done for the day; `.countdown`, `.waitingForTyping` and `.onBreak` give progress 1 and `now`; every other phase gives `progressToBreak` and `minutesText(focusUntilBreak)`. Spoken labels: `"Now Playing, 1:42 left"`, `"Now Playing, 1 hour left"`, `"Now Playing, live"`, `"Calendar, call in 12 minutes"`, `"Calendar, call in 1 minute"`, `"Calendar, call in 2 hours"`, `"Calendar, call now"`, `"Breaks, next break in 7 minutes"`, `"Breaks, break now"`.

- [ ] **Step 1: Write the failing tests** in a `@Suite struct EdgeRailRingTests`, using a UTC gregorian `Calendar` and `now` = 2026-11-13 10:00 UTC:
  - `minutesAndHours`: `minutesText` gives `0 → "now"`, `-5 → "now"`, `.nan → "now"`, `1 → "1m"`, `60 → "1m"`, `61 → "2m"`, `720 → "12m"`, `3540 → "59m"`, `3600 → "1h"`, `7140 → "1h"`, `7200 → "2h"`, `1e7 → "99h"`.
  - `trackTimes`: `trackText` gives `0 → "0:00"`, `0.2 → "0:01"`, `102 → "1:42"`, `3599 → "59:59"`, `3600 → "1h"`, `1e9 → "99h"`, `.nan → "0:00"`, `-3 → "0:00"`.
  - `theMusicRingShowsTimeLeft`: duration 214, elapsed 112 at `now`, playing: progress `112.0 / 214`, value `"1:42"`, spoken `"Now Playing, 1:42 left"`, kind symbol `"music.note"`, color `"#FF375F"`. Paused, nil, and an empty title give nil.
  - `oddTracksStayInBounds` (Review Focus 2): duration nil gives progress 1, value `"-"`, spoken `"Now Playing, live"`; duration 0 the same; elapsed `.nan` and elapsed beyond the duration both give a finite progress in 0...1; duration 10_800 with elapsed 0 gives `"3h"`; every value in the test has `count <= 5`.
  - `theCallRingPicksTheRightEvent` (Review Focus 3), each with `CalendarItem`s built inline (`meetingLink: MeetingLink(url:..., provider: .meet)`, `accepted: true`, `hasOtherAttendees: true` unless stated): a call at 10:12 gives progress 0.8, value `"12m"`, spoken `"Calendar, call in 12 minutes"`; a call 9:50 to 10:20 beside one at 10:12 gives progress 1, `"now"`, `"Calendar, call now"`; a call at 11:30 gives progress 0 and `"1h"`; no-link event at 10:05 plus call at 10:30 gives `"30m"`; declined call at 10:05 plus call at 10:40 gives `"40m"`; a call tomorrow at 09:00 gives nil; an all-day event with a link gives nil; a call that ended at 9:59 gives nil; no events gives nil. `nextCall` returns the same item the ring used.
  - `theBreakRingCountsDown`: `BreakScheduler(settings: BreakSettings(interval: 1200), now: now, calendar: cal)` (the same UTC calendar passed to `breaks(_:enabled:now:calendar:)`) gives progress 0, `"20m"`, spoken `"Breaks, next break in 20 minutes"`; after `setFocus(780)` progress `0.65`, `"7m"`; not enabled gives nil; `pause(until: now + 600, now:)` keeps the ring with `"20m"` (a pause keeps it where it stopped); `pause(until: BreakScheduler.morningAfter(now, calendar: cal), now:)` gives nil; after `startNow(now:)` progress 1, `"now"`, spoken `"Breaks, break now"`; a countdown (reach it as `BreakTests.countdownStartsTenSecondsBeforeTheBreak` does) gives progress 1 and `"now"`.
  - `currentKeepsRingOrder`: all three in use gives kinds `[.music, .call, .breaks]`; no track and no events gives `[.breaks]`; breaks off as well gives `[]`.
  - `heldRingsKeepTheirRowsUntilRest` (Review Focus 1): `held([music, breaks], fresh: [breaks2, call])` is `[music, breaks2]` (music keeps its last value, breaks updates, the new call waits); `held([], fresh: [call]) == []`.
- [ ] **Step 2: Run** `swift test --filter EdgeRailRingTests`. Expected: FAIL (no `EdgeRailRing`).
- [ ] **Step 3: Implement** `EdgeRailRing` in `Sources/IslandCore/State/EdgeRailRing.swift`, with doc comments citing the spec's ring table and the settled readings. `nextCall` filters `EventPicker.upcoming(events, now:)` (already start ordered, so a call under way comes first) by `meetingLink != nil && !declined && (start <= now || calendar.isDate(start, inSameDayAs: now))`.
- [ ] **Step 4: Run** `swift build && swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(rail-rings): ring values for Now Playing, the next call and the next break`.

### Task 3: Row layout and rail geometry

Model tier: **judgment** (most capable model).

**Files:**
- Create: `Sources/IslandCore/Geometry/EdgeRailLayout.swift`
- Modify: `Sources/IslandCore/Geometry/EdgeRailMetrics.swift` (the `EdgeRailMetrics` struct is rewritten; `EdgeRailTool` stays)
- Modify: `Sources/IslandCore/Geometry/EdgeDrop.swift` (remove `anchor(pointerY:visibleMinY:visibleHeight:)`; `side` and `clamped` stay)
- Modify (compile only, behavior kept as close to today as the new names allow): `Sources/Island/Window/EdgeRailController.swift`, `Sources/Island/Views/EdgeRail/EdgeRailView.swift`, `Sources/Island/Window/EdgeTabFloat.swift`
- Test: `Tests/IslandCoreTests/EdgeRailMetricsTests.swift`, `Tests/IslandCoreTests/EdgeRailDragTests.swift`

**Interfaces:**
- Consumes: `EdgeRailTool.ringTools` (Task 1).
- Produces:

```swift
public struct EdgeRailLayout: Equatable, Sendable {
    public let tools: [EdgeRailTool]     // rows top to bottom: rings first, then the rest in tool order
    public let ringCount: Int            // the leading `tools` drawn as rings
    public let ringCapacity: Int         // visible tools that can be rings: the rail's tallest form
    public init(visible: [EdgeRailTool], rings: Set<EdgeRailTool>)
    public var ringTools: [EdgeRailTool] { Array(tools.prefix(ringCount)) }
}

public struct EdgeRailCurve: Equatable, Sendable {
    public var from, control1, control2, to: CGPoint
}

public struct EdgeRailMetrics: Equatable, Sendable {
    // kept: width 380, hoverDelay 0.15, closeDelay 0.3, cardWidth 300, cardMaxHeight 420
    public static let railWidth: CGFloat = 36
    public static let shoulder: CGFloat = 54
    public static let topShoulder: EdgeRailCurve     // right edge, in a 36 x 54 box, edge at x = 36
    public static let bottomShoulder: EdgeRailCurve
    public static let dividerColorHex = "#3A3A3C"
    public static func restBody(rings: Int) -> CGFloat              // 0 rings: 24; n: 48n - 8
    public static func openBody(rings: Int, tools: Int) -> CGFloat  // 0 rings: max(24, 36 * tools);
                                                                    // else restBody + 10 + 36 * (tools - rings)
    public var height: CGFloat
    public var layout: EdgeRailLayout
    public var anchor: CGFloat
    public var side: EdgeSide
    public init(height: CGFloat, layout: EdgeRailLayout, anchor: CGFloat = 0.5, side: EdgeSide = .right)
    public var top: CGFloat                  // the top shoulder's start, clamped
    public var bodyTop: CGFloat              // top + 54
    public var restBodyHeight: CGFloat
    public var openBodyHeight: CGFloat
    public var restRail: CGRect              // 36 wide, flush with the edge, 108 + restBodyHeight tall
    public var openRail: CGRect              // same top, 108 + openBodyHeight tall
    public var hotZone: CGRect               // == restRail
    public func grabArea(open: Bool) -> CGRect
    public var divider: CGRect?              // nil without rings
    public func rowFrame(_ index: Int) -> CGRect
    public func toolIndex(at point: CGPoint) -> Int?
    public func toolIndex(nearestY y: CGFloat) -> Int?
    public func restRingIndex(at point: CGPoint) -> Int?
    public func labelCenter(for index: Int) -> CGPoint
    public func card(for index: Int, height cardHeight: CGFloat) -> CGRect
    public func anchor(forTop top: CGFloat) -> CGFloat
    public var clampedAnchor: CGFloat        // anchor(forTop: top)
    public func isSamePlace(as other: EdgeRailMetrics) -> Bool
}
```

Rules:
- `EdgeRailLayout`: ring tools are `EdgeRailTool.ringTools` that are both visible and in `rings`, in that order; the rest are the other visible tools in `visible`'s order, so a hidden ring's tool heads the rows below the divider, before Timer; `ringCapacity` counts `ringTools` that are visible.
- `top`: `anchorY - (108 + restBody(rings: ringCapacity)) / 2` with `anchorY = height * anchor` (a non-finite anchor is 0.5, as today), clamped to `12 ... max(12, height - 12 - (108 + openBody(rings: ringCapacity, tools: tools.count)))`.
- `rowFrame(i)`, 36 by 36 at the rail's x: ring row `i < ringCount` at `bodyTop + 2 + 48 * i`; tool row `j = i - ringCount` at `bodyTop + toolsTop + 36 * j`, where `toolsTop` is `restBodyHeight + 10` with rings and 0 without.
- `divider`: 14 by 1, centered in the rail's width, at `bodyTop + restBodyHeight + 4`.
- `toolIndex(at:)`: the row whose center is nearest `point.y` (ties to the lower index), when `point` is inside `openRail` widened by 10 each side in x, edges inclusive; nil outside or with no rows. `toolIndex(nearestY:)` is the same without the bounds check.
- `restRingIndex(at:)`: the nearest ring row when `point` is inside `restRail`'s x range and between `bodyTop` and `bodyTop + restBodyHeight`; nil over the shoulders, outside, or with no rings.
- `grabArea(open: false) == restRail`. `grabArea(open: true)` is the same top and width, `54 + restBodyHeight` tall with rings and 54 without, so it never reaches a tool row.
- `labelCenter` and `card` keep today's rules on the new row frames: label x 10 off the rail toward the screen, y the row's center; card 12 off the rail, top 8 above the row, clamped 12 inside, at most 420.
- `anchor(forTop:)`: `(t + (108 + restBody(rings: ringCapacity)) / 2) / height`, 0.5 when the height is not positive or anything is not finite.
- `isSamePlace`: same side and tops within 0.5.
- Left edge: every frame mirrored about the window's center line, x' = 380 - x - w, as today.

- [ ] **Step 1: Write the failing tests.** Replace every test in `EdgeRailMetricsTests` that encodes the handle, hot zone or capsule rail (keep the tool tests from Task 1 and `timingsMatchTheSpec`). Use `let full = EdgeRailLayout(visible: EdgeRailTool.allCases, rings: Set(EdgeRailTool.ringTools))` and the MacBook's 1088 tall visible frame.
  - `layoutPutsRingsFirst`: `full.tools == EdgeRailTool.allCases`, `ringCount == 3`, `ringCapacity == 3`; `rings: [.breaks]` gives tools `[.breaks, .media, .calendar, .timer, .agents, .tray, .clipboard, .capture, .settings]`, ringCount 1, capacity 3; visible without Calendar and all rings gives ring tools `[.media, .breaks]`, capacity 2; `visible: [.settings]` gives capacity 0.
  - `bodiesMatchThePrototype`: `restBody(rings:)` 0, 1, 2, 3 give 24, 40, 88, 136; `openBody(rings: 3, tools: 9) == 362`; `openBody(rings: 0, tools: 9) == 324`; `openBody(rings: 0, tools: 1) == 36`.
  - `partsSitWhereTheSpecPutsThem` (right, anchor 0.5): `top == 422`, `restRail == CGRect(x: 344, y: 422, width: 36, height: 244)`, `openRail == CGRect(x: 344, y: 422, width: 36, height: 470)`, `rowFrame(0) == CGRect(x: 344, y: 478, width: 36, height: 36)`, `rowFrame(2).minY == 574`, `divider == CGRect(x: 355, y: 616, width: 14, height: 1)`, `rowFrame(3).minY == 622`, `rowFrame(8).maxY == 838`, `labelCenter(for: 0) == CGPoint(x: 334, y: 496)`, `card(for: 0, height: 380) == CGRect(x: 32, y: 470, width: 300, height: 380)`, `hotZone == restRail`.
  - `studioDisplayCentersOnItsOwnHeight`: height 1410 gives `top == 583`.
  - `shouldersAreOneSmoothS`: the two curves equal the spec's points; both have vertical tangents at both ends (`from.x == control1.x`, `control2.x == to.x`); every point lies in 0...36 by 0...54; the top's scoop handle (34.5) is longer than its corner handle (24); `restRail.width == 36` for every layout in the test.
  - `theRestPositionLeavesRoomToOpen` (Review Focus 4): anchor 0.95 gives `top == 606` (so `openRail.maxY == 1076`, 12 above 1088) and `clampedAnchor == 728.0 / 1088`; anchor 0 gives `top == 12`; a layout with fewer rings in use but the same capacity keeps `top == 422`; the same anchor with a smaller capacity (Calendar switched off) is clamped by that layout's own tallest form.
  - `hiddenRingsShortenTheRestRailFromTheBottom`: `rings: []` keeps `top == 422`, `restRail.height == 132`, `divider == nil`, `rowFrame(0).minY == 476`, `openRail.height == 432`; `rings: [.calendar]` gives `restRail.height == 148` and `rowFrame(1).minY == 526`.
  - `toolUnderThePointer`: `(360, 496) → 0`, `(360, 640) → 3`, `(360, 618) → 3`, `(360, 430) → 0`, `(360, 421) → nil`, `(360, 892) → 8`, `(360, 893) → nil`, `(334, 496) → 0`, `(333, 496) → nil`; `toolIndex(nearestY: 10) == 0`, `toolIndex(nearestY: 2000) == 8`.
  - `aClickOnTheRestRailFindsItsRing`: `restRingIndex` gives `(360, 496) → 0`, `(360, 600) → 2`, `(360, 440) → nil` (shoulder), `(360, 640) → nil`, `(340, 496) → nil`; with `rings: []` always nil.
  - `theOpenGrabAreaNeverCoversAToolRow` (Review Focus 5): `grabArea(open: false) == restRail`; `grabArea(open: true) == CGRect(x: 344, y: 422, width: 36, height: 190)`; for layouts with 0 to 3 rings, `grabArea(open: true).maxY <= rowFrame(i).minY` for every tool row `i >= ringCount`.
  - Keep and adapt `everyFrameOnTheLeftMirrorsTheRight` (restRail, openRail, grabArea both ways, divider, every rowFrame, card, labelCenter), `theLeftEdgeHugsZero` (`restRail == CGRect(x: 0, y: 422, width: 36, height: 244)`, `labelCenter(for: 0) == CGPoint(x: 46, y: 496)`, `card(for: 0, height: 380) == CGRect(x: 48, y: 470, width: 300, height: 380)`), `aNonFiniteAnchorIsTheMiddle` (`top == 422`), `toolsAreFoundOnMirroredPoints`.
  - In `EdgeRailDragTests`: delete `theAnchorIsThePointersHeightClampedAsTheMetricsClampIt` and `theDroppedAnchorPutsTheHandleUnderThePointer`; keep the side half of `aNonFiniteDropIsTheMiddle` and add `#expect(m.anchor(forTop: .nan) == 0.5)`; add `aDropKeepsTheRailTopWhereTheCopyWas` (for tops 12, 200, 422, 606 a metrics built with `anchor(forTop:)` has that `top` within 1e-9; top 900 lands at 606 and top -50 at 12); adapt `aDropOntoTheSamePlaceIsTheSamePlace` to the new init: with `here` at anchor 0.5 (top 422), a metrics at `here.anchor(forTop: 422.2)` is the same place, one at `here.anchor(forTop: 423)` is not, the left side at anchor 0.5 is not, and anchors 0 and 0.01 (both clamped to top 12) are.
- [ ] **Step 2: Run** `swift test --filter "EdgeRailMetricsTests|EdgeRailDragTests"`. Expected: FAIL (compile errors on the new API).
- [ ] **Step 3: Implement** `EdgeRailLayout` and the rewritten `EdgeRailMetrics`, and remove `EdgeDrop.anchor` plus `anchorMargin`, `handleSize`, `handleFlare`, `hotZoneWidth`, `hotZoneReach`, `railPadding`, `toolHeight`, `edgeInset`. Doc comments cite the spec and the settled readings (anchor meaning, held layout, grab area).
- [ ] **Step 4: Keep the app compiling** with the smallest renames, no new behavior: the controller builds metrics with `EdgeRailLayout(visible: tools, rings: [])` and sets `state.tools = layout.tools`; `handleBounds` becomes `restRail`, `rail` becomes `openRail`, `toolFrame` becomes `rowFrame`; the drop computes the floating copy's top in window points and calls `place(side:anchor: metrics.anchor(forTop:))`; `place` stores `target.clampedAnchor`. Where the old tab drawing needs a removed constant (`handleFlare`), draw a plain black `Rectangle` in `restRail` instead, in both the rail view and `EdgeTabFloat`; Task 4 replaces all of it.
- [ ] **Step 5: Run** `swift build && swift test`. Expected: all pass.
- [ ] **Step 6: Commit** `feat(rail-rings): rail geometry with rings, S shoulders and a rest position that leaves room to open`.

### Task 4: Drawing the rail

Model tier: **judgment** (most capable model).

**Files:**
- Delete: `Sources/Island/Views/EdgeRail/EdgeRailHandleShape.swift`
- Create: `Sources/Island/Views/EdgeRail/EdgeRailShape.swift` (`EdgeRailShape`, `EdgeRailOutline`)
- Create: `Sources/Island/Views/EdgeRail/EdgeRailRingView.swift` (`EdgeRailRingView`, `EdgeRailRestRail`)
- Modify: `Sources/Island/Views/EdgeRail/EdgeRailView.swift`, `Sources/Island/Views/EdgeRail/EdgeRailModel.swift`, `Sources/Island/Window/EdgeTabFloat.swift`, `Sources/Island/Window/EdgeRailController.swift` (wiring only: `onRingActivate`, the float's arguments)

**Interfaces:**
- Consumes: `EdgeRailMetrics` and `EdgeRailLayout` (Task 3), `EdgeRailRing` (Task 2), `IslandMotion.railOpen` / `railClose` and `EdgeRailMotion` (Task 1).
- Produces:
  - `struct EdgeRailShape: Shape { var bodyHeight: CGFloat }` with `animatableData` on `bodyHeight`; drawn for the right edge in a rect 36 wide and `108 + bodyHeight` tall: `EdgeRailMetrics.topShoulder`, the inner face straight down, `bottomShoulder` offset by `54 + bodyHeight`, closed along the screen edge. `EdgeRailOutline` is the same curve left open along the screen edge. The left edge flips it about its vertical center, as the tab is flipped today.
  - `struct EdgeRailRingView: View { let ring: EdgeRailRing }`: the spec's ring, icon (`.symbolVariant(.fill)`) and value, 36 wide, 36 tall.
  - `struct EdgeRailRestRail: View { let rings: [EdgeRailRing]; let restBody: CGFloat }`: the shape at rest with its ring rows and outline, drawn by both the rail window and the floating copy.
  - `EdgeRailModel.rings: [EdgeRailRing]` (`@Published`, empty until Task 5 feeds it) and `onRingActivate: ((EdgeRailTool) -> Void)?`.
  - `EdgeTabFloat(rail: CGRect, side: EdgeSide, rings: [EdgeRailRing], restBody: CGFloat, sharing: NSWindow.SharingType)`; its panel size is `2 * reach(tab: rail.size)` rounded up, replacing the fixed 64 by 128.

Behavior of `EdgeRailView`:
- One `EdgeRailShape` at `restRail`'s origin. Its `bodyHeight` is `openBodyHeight` while `state.isOpen`, else `restBodyHeight`. Opening animates on `railOpen`; closing on `railClose` delayed `EdgeRailMotion.shrinkDelay`; a change of ring count at rest grows on `railOpen` and shrinks on `railClose` with no delay. The top never moves, so ring rows never move.
- Ring rows at `rowFrame(i)` for `i < ringCount`, from `model.rings` matched by `kind.tool`, always drawn while the rail shows. Each is an accessibility element with `ring.spoken` and an action calling `onRingActivate`.
- Divider (`#3A3A3C`) and tool rows (`tool.symbol`, 16 pt, white; the selected row yellow as today) appear when open: opacity 0 to 1, scale `contentScale` to 1, blur `contentBlur` to 0, the divider delayed `dividerIn` and row `j` delayed `toolDelay(j)`; on close all fade out together in `toolsOut` (ease in). They take no hits while closed, as the capsule rail did.
- Outline: `EdgeRailOutline` stroked 1 pt with `EdgeRailInk.outline(contrast)` (12%, 50% with Increase Contrast). Remove `EdgeRailInk.tabOutline` and `tabOutlineWidth`.
- Reduce Motion: no spring and no growth. The rest rail stays as drawn and the open rail at full size fades in over it in `IslandMotion.reducedMotionDuration`, and out the same way.
- Hidden (Hide Island) fades the whole view as today; `tabHidden` hides the rest rail while the floating copy is out.
- Label and card: unchanged code paths, now positioned by the new `labelCenter` and `card`.
- The rest rail's accessibility element keeps "Island", its hint and `onTabActivate`.

- [ ] **Step 1: Build first.** Write the views; run `swift build`. Expected: compiles with no warnings in the touched files.
- [ ] **Step 2: Run** `swift test`. Expected: all pass (no IslandCore change).
- [ ] **Step 3: Install and look.** `bash scripts/install.sh`; `open -g "island://debug?displays=list"` and read the rail window's frame; `open -g "island://debug?rail=close"`; crop the rest rail (about 60 by 300 around `restRail` in screen points) to `/private/tmp/claude-501/rail-rings/t4-rest.png`. Expected: a 36 pt black rail flush with the edge, both shoulders one smooth S with no corner, a hairline on the curves and the inner face only, an empty 24 pt body (no rings fed yet).
- [ ] **Step 4: Open and card.** `open -g "island://debug?rail=open"`, wait 1 s, crop `t4-open.png` (the open rail plus 120 pt beside it for the label); `open -g "island://debug?rail=card&tool=timer"`, crop `t4-card.png`; `open -g "island://debug?rail=close"`. Expected: the rail grown downward from the same top, the divider absent (no rings), tool rows white with the label beside the selected row; the Timer card 12 pt off the rail, top 8 above the Timer row.
- [ ] **Step 5: Commit** `feat(rail-rings): draw the slim rail, its shoulders, ring rows and the growing tool bar`.

By hand for Isaac: the open spring and the tools sharpening in, the close order (tools first, then the body), Reduce Motion's fade, and the look of the floating copy while dragging.

### Task 5: Feeding the rings and moving the press to the rest rail

Model tier: **judgment** (most capable model).

**Files:**
- Modify: `Sources/Island/Window/EdgeRailController.swift`
- Modify: `Sources/Island/Features/Calendar/CalendarFeature.swift` (debug stand-in call)
- Modify: `Sources/Island/App/DebugRouter.swift` (`demo=call`, `demo=clear`)
- Modify: `Sources/Island/Window/IslandWindowManager.swift` (`displays=list` logs the rest rail's screen frame)

**Interfaces:**
- Consumes: `EdgeRailRing.current` and `held` (Task 2); `EdgeRailLayout`, `grabArea(open:)`, `restRingIndex(at:)`, `anchor(forTop:)`, `clampedAnchor` (Task 3); `EdgeRailModel.rings`, `EdgeTabFloat(rail:side:rings:restBody:sharing:)` (Task 4).
- Produces: `CalendarFeature.demoEvents: [CalendarItem]` (`@Published private(set)`), `showDemoCall(startsIn: TimeInterval)` (one item, id `demo.call`, title "Design review", a Meet link, `hasOtherAttendees: true`, `accepted: true`, 30 minutes long, removed after 20 s like the media demo) and `clearDemoCall()`. The stand-in never joins `events`, so breaks' call pause and the Calendar card do not see it. `EdgeRailController.restRailScreenFrame: CGRect` for the log.

Controller rules:
- A 1 s timer (added to `.common`, invalidated in `close()`) calls `refreshRings()`, which builds `EdgeRailRing.current(track: media.nowPlaying ?? media.demo?.nowPlaying, events: calendar.events + calendar.demoEvents, breaks: breaks.scheduler, breaksEnabled: breaks.isEnabled, now: Date(), calendar: .autoupdatingCurrent)`.
- At rest with no press and not placing: set `rings` to the fresh list and, when it differs, apply `EdgeRailLayout(visible: currentTools, rings: Set(fresh.map(\.kind.tool)))` to the metrics and `state.tools`. Otherwise keep the layout and set `rings = EdgeRailRing.held(rings, fresh: fresh)`. `stateChanged()` calls `refreshRings()` when the rail returns to rest; `reposition(on:)` builds its layout from the current rings.
- The hot zone is `metrics.hotZone` (the rest rail); the dwell is otherwise unchanged.
- The mouse is taken over `grabArea(open: state.isOpen)`, over the open rail widened by 10 with its label and card as today, and for a whole press. `pressBegan` requires the pointer in `grabArea(open: state.isOpen)` and uses `restRail`'s center as the press's tab center.
- A click outcome: when `restRingIndex(at:)` names a ring row, `send(.open(tool))` and mark the pointer as entered; otherwise today's `.tabClicked(nearest:)`.
- The floating copy is made from `restRail`, the current rings and `restBodyHeight`; the drop converts the copy's center to a top in window points (`center - restRail.height / 2`) and places at `anchor(forTop:)`; `place` writes `clampedAnchor`.
- `menuAnchor` uses `rowFrame` and `openRail`; `isOverRail` uses `openRail`.
- `onRingActivate` opens that tool's card with the keyboard (VoiceOver path).

- [ ] **Step 1: Implement** the controller, `CalendarFeature`, `DebugRouter` (`demo=call&minutes=<n>`, default 12, clamp 0 to 1440; `demo=clear` also clears the call) and the log line.
- [ ] **Step 2: Run** `swift build && swift test`. Expected: all pass.
- [ ] **Step 3: Three rings.** `bash scripts/install.sh`; record the two placement defaults; `open -g "island://debug?demo=media"`, `open -g "island://debug?demo=call&minutes=12"`, `open -g "island://debug?breaks=reset"`; wait 2 s; `displays=list`; crop the rest rail to `t5-rest.png`. Expected: three rings in order music (pink, `m:ss` from the demo track, or Isaac's own track if one is playing), call (green, `12m`, ring at 80%), break (yellow, `20m` on the default interval, empty ring); body 136 tall; total 244.
- [ ] **Step 4: Rings stay put.** `open -g "island://debug?rail=open"`, wait 1 s, crop the same rectangle plus the open length to `t5-open.png`. Expected: the ring rows at exactly the same pixel rows as in `t5-rest.png`, the divider 4 pt under the rest body, six tool rows (Timer first). `open -g "island://debug?rail=card&tool=calendar"`, crop `t5-card.png`: the Calendar card top 8 above the call ring row.
- [ ] **Step 5: Now states and hiding.** `rail=close`; `demo=call&minutes=0` and `breaks=soon`; wait 2 s; crop `t5-now.png`: the call and break rings full with `now`. `demo=clear`; wait 22 s for the demos to expire; crop `t5-fewer.png`: the music and call rings gone (unless Isaac's own track or calls are live), the rail shorter from the bottom, its top unchanged.
- [ ] **Step 6: Left edge.** `open -g "island://debug?rail=place&side=left&anchor=0.5"`, wait 1 s, crop the left edge to `t5-left.png` (mirrored shoulders, rings, flush with x = 0). `rail=place&side=right&anchor=0.95`: `displays=list` shows the rail clamped so its open form ends 12 above the visible bottom, and `island.edgeAnchors` holds the clamped value. Put both defaults and the placement back as recorded.
- [ ] **Step 7: Full gate.** `swift build && swift test` (report the count), `git diff --stat acd9f61` shows only the files this plan names, and `git diff acd9f61 --name-only | xargs perl -CSD -ne 'print "$ARGV: $_" if /[\x{2013}\x{2014}]/'` prints nothing.
- [ ] **Step 8: Commit** `feat(rail-rings): feed the rings, hold the layout while open, grab and drop the rest rail`.

By hand for Isaac (not verifiable without a pointer): the rail opens after resting 0.15 s on the rest rail and closes 0.3 s after leaving; a quick click on a ring opens its card and a click on a shoulder opens the rail; holding 0.25 s on the rings lifts the rail even when hover has already opened it, and a drag lands at the dropped height; clicks on the first tool rows under the rings reach their tools; the rail never opens while scrolling or dragging at the edge.

---

## Self-review notes

- Spec coverage: geometry (Task 3), rings and values (Task 2), in-use and hiding (Tasks 2, 3, 5), order (Task 1), open and close motion (Tasks 1, 4), no room below and anchor meaning (Task 3), label and card (Tasks 3, 4), drag from the rest rail and the floating copy (Tasks 4, 5), Reduce Motion, Hide Island and outline (Task 4), accessibility labels (Tasks 2, 4), debug routes (Task 5).
- Not in this plan by design: the spec's non-goals (cards, capture menu, Settings, menu bar items, top island).
