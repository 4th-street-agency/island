# Edge Rail, Step 3 Implementation Plan

> **Superseded** (Isaac 2026-11-11): the edge chips were removed; live activities are menu bar items, see `docs/superpowers/plans/2026-11-11-menu-bar-activities.md`.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Live activities and notices show on a rail display as small chips on the screen edge above and below the tab, and the rail leaves to the native Dynamic Island what it already shows.

**Architecture:** IslandCore gains a ranked list of live activities from `ActivityArbiter`, a pure `EdgeChips` that turns it into the chips a rail shows (with the native island policy), and chip frames in `EdgeRailMetrics`. `AppModel.refresh` hands each rail its chips; `EdgeRailView` draws them and `EdgeRailController` hit tests them, shows a chip's text in the label on hover and opens its tool's card on click.

**Tech Stack:** Swift 6 SwiftPM (`IslandCore`, `Island`), AppKit, SwiftUI, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-11-10-edge-rail-design.md` (Geometry "Edge chips", "Live activities", "Left to the native island"; build order item 3). Prototype: `docs/prototypes/edge-rail.html` (chips above and below the handle).

## Global Constraints

- Branch `feat/rail-chips` from main e300ac6. Commit after every task; messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`; committer Isaac Winters <Isaac@4thstreetagency.com>. Never merge or push.
- `swift test` passes after every task (915 at the start). Pure logic in IslandCore, tests first.
- Isaac uses the Mac while agents work: never move the pointer, never send synthetic input, never capture the whole screen, never change System Settings or permissions. Verify with `island://debug?demo=<name>` (timer, peek, agentPeek, breakLive, accessory, hud, media, meeting, download), `demo=clear`, `rail=open|card|close|place`, `displays=list`, and tight crops of the MacBook's right edge (the MacBook is at x -1736 to 0 in global points; its rail window is about x -380 to 0, menu bar 45 pt). Restore `island.placements` and `island.edgeAnchors` (both absent) if changed.
- No em or en dashes in code, comments or copy; doc comments match the surrounding density and cite dates and Isaac's rulings.
- Values from the spec: chips 40 wide, 40 tall, a notice 52 tall; left corners rounded 14 and the edge side square (mirrored on the left edge); flush with the edge; 6 apart; notices stack upward from above the handle, live indicators downward from below it; slide in from the screen edge on `IslandMotion.peekOpen`, out on `peekClose`; fade out while the rail is open; hovering a chip shows its full text in the label; clicking opens its tool's card.
- Ruling (Isaac 2026-11-10: "this variant of the bar should drop any activities that conflict with what the native dynamic island already covers"): the rail drops them; a top island on another display keeps them. Dropped from chips on a rail whose display has a native island: `.hud`, `.accessory`, `.charging`, `.nowPlaying`, and the Focus notice (`id == "focus"`). The volume and brightness keys already follow the pointer's display (merged in e300ac6).

## Review Focus

1. **A notice with no top island anywhere** still gets its time on screen: `AppModel.refresh` asks `arbiter.primary` once even when `scenes` is empty, so notices expire on time and are not dropped unseen. Owned by Task 3 (a model test or a code check stated in the report).
2. **More chips than room** on a short screen or with the tab near an end: chips never leave the visible frame; the oldest (lowest ranked) are dropped. Owned by Task 2.
3. **Every activity kind removed** (nothing live): no chips and no hit areas left behind. Owned by Tasks 1 and 3.
4. **The left edge**: chips mirror (square side on the screen edge, slide from the left). Owned by Tasks 2 and 3.
5. **A chip under the pointer when the rail opens or the tab is dragged**: chips fade under the open rail and do not take clicks while hidden; dragging the tab hides them until the drop. Owned by Task 4.

---

### Task 1: Ranked activities and the chip model

**Files:**
- Modify: `Sources/IslandCore/State/ActivityArbiter.swift`
- Create: `Sources/IslandCore/State/EdgeChips.swift`
- Test: `Tests/IslandCoreTests/EdgeChipsTests.swift`
- Modify: the spec's "Left to the native island" section with the per-rail ruling above.

**Interfaces:**
- Produces: `ActivityArbiter.ranked(now: Date) -> [LiveActivity]` (live activities, highest rank first, the same rank and tie rule as `winner`, no notice clock started).
- Produces: `public struct EdgeChip: Equatable, Sendable { id: String; kind: ActivityKind; symbol: String?; tintHex: String?; progress: Double?; value: String?; text: String; isNotice: Bool; tool: EdgeRailTool? }` and `public enum EdgeChips { static func make(primary: LiveActivity?, ranked: [LiveActivity], nativeIsland: Bool, maxBelow: Int = 2) -> (above: [EdgeChip], below: [EdgeChip]) }`.
- Rules: `above` holds the primary when it is a notice or not ongoing (a peek, an agent waiting, the pre-break countdown, a capture card), unless dropped. `below` holds up to `maxBelow` ongoing activities from `ranked`, highest first, one per kind, skipping the one shown above and dropped kinds. Dropped when `nativeIsland`: kinds `.hud`, `.accessory`, `.charging`, `.nowPlaying` and `id == "focus"`. `value` is the activity's subtitle when it is 5 characters or fewer ("12m", "4:12", "30s"), else nil. `text` is title and subtitle joined with " · ", falling back to the kind's title. `tool` is the `EdgeRailTool` whose `tab` equals `kind.clickTab ?? kind.tab`, else nil.

- [ ] **Step 1: Write the failing tests** for: a running timer and a break live activity become two `below` chips, highest rank first; a charging peek above is dropped with `nativeIsland` and kept without; Now Playing never appears below with `nativeIsland`; an agent waiting goes `above` with tool `.agents`; two activities of one kind give one chip; `value` keeps "12m" and drops "Next break in 12 minutes"; `ranked` orders by rank then start time and starts no notice clock (a notice asked through `ranked` and then through `primary` still gets its full time); empty input gives no chips.
- [ ] **Step 2: Run** `swift test --filter EdgeChipsTests` and see them fail.
- [ ] **Step 3: Implement** `ranked(now:)` and `EdgeChips.make`.
- [ ] **Step 4: Run** `swift test` and see all pass.
- [ ] **Step 5: Commit** `feat(rail-chips): ranked activities and the chips a rail shows`.

### Task 2: Chip frames

**Files:**
- Modify: `Sources/IslandCore/Geometry/EdgeRailMetrics.swift`
- Test: `Tests/IslandCoreTests/EdgeRailMetricsTests.swift`

**Interfaces:**
- Consumes: `EdgeChip.isNotice` (Task 1).
- Produces: statics `chipWidth = 40`, `chipHeight = 40`, `noticeChipHeight = 52`, `chipGap = 6`; `func chipFrames(above: [Bool], below: [Bool]) -> (above: [CGRect], below: [CGRect])` where each Bool says whether that chip is a notice (52 tall). Above stacks upward starting 6 pt above `handleBounds.minY`, nearest first; below stacks downward starting 6 pt below `handleBounds.maxY`. Frames are flush with the window's screen edge and mirror on the left edge like every other frame. A chip that would cross 12 pt inside the visible frame is left out, together with every chip after it (the list is highest first, so the lowest ranked go).

- [ ] **Step 1: Write the failing tests**: on the MacBook (height 1088, 9 tools, anchor 0.5, right edge) one notice above and two chips below land at exact rects you compute from `handleBounds`; the left edge gives the mirrored rects; with the anchor at 0.05 the above stack is cut to what fits; empty lists give empty frames.
- [ ] **Step 2: Run** and see them fail. **Step 3: Implement.** **Step 4: Run** `swift test`.
- [ ] **Step 5: Commit** `feat(rail-chips): chip frames above and below the tab`.

### Task 3: Chips on the rail

**Files:**
- Modify: `Sources/Island/App/AppModel.swift` (refresh), `Sources/Island/Views/EdgeRail/EdgeRailModel.swift`, `EdgeRailView.swift`, `Sources/Island/Window/EdgeRailController.swift`, `Sources/Island/Window/IslandWindowManager.swift`
- Possibly create: `Sources/Island/Views/EdgeRail/EdgeChipView.swift`

**Interfaces:**
- Consumes: `ActivityArbiter.ranked(now:)`, `EdgeChips.make` (Task 1), `EdgeRailMetrics.chipFrames` (Task 2).

- [ ] **Step 1: Data.** In `AppModel.refresh`, after `arbiter.primary` is asked (once, as today, even with no scenes), compute `EdgeChips.make(primary: shared, ranked: arbiter.ranked(now:), nativeIsland:)` per rail display (`nativeIsland` is true when that display has a native island: built in with a camera gap under `IslandPlacement.nativeIslandGapLimit`) and hand it to that rail (`EdgeRailModel.chips`); publish only when it changed.
- [ ] **Step 2: Draw.** A chip is black with the tab's hairline outline, left corners rounded 14 (mirrored on the left edge), holding a progress ring (the break and timer rings, as the child circle draws them) or the activity's symbol in its tint, and the short `value` under it in 10.5 pt monospaced digits. Chips slide in from the screen edge on `peekOpen` and out on `peekClose`; with Reduce Motion they fade. While the rail is open, or the tab is lifted for a drag, the chips fade out and take no clicks.
- [ ] **Step 3: Verify** with `demo=timer`, `demo=breakLive`, `demo=peek` (a charging peek: dropped on this Mac), `demo=agentPeek`, `demo=media` (dropped), then `demo=clear`; crop the right edge after each; `rail=place&side=left&anchor=0.5` with a timer running and crop the left edge; put the rail back right at 0.5 and restore prefs.
- [ ] **Step 4: Commit** `feat(rail-chips): live activities and notices as chips on the edge`.

### Task 4: Chip hover, click and accessibility

**Files:**
- Modify: `Sources/Island/Window/EdgeRailController.swift`, `Sources/Island/Views/EdgeRail/EdgeRailView.swift`

- [ ] **Step 1: Hit testing.** The panel takes the mouse over a visible chip at rest (with the tab's existing rules), and is click through everywhere else.
- [ ] **Step 2: Hover.** Resting on a chip shows its `text` in the rail's label (same look and slide, beside the chip, on the screen side away from the edge); leaving it hides the label. Hover on a chip never starts the tab's dwell.
- [ ] **Step 3: Click.** A click on a chip with a `tool` opens that tool's card through the controller's `open(_:)` (the rail then waits for the pointer, per the Task 5 ruling of step 2). A chip for an agent waiting does what clicking it in the island does today (`model.clickChild` path or its equivalent), if that is reachable from the rail; otherwise opens the Agents card.
- [ ] **Step 4: Accessibility.** Each chip is a button element labelled with its `text`, in the rail's "Island tools" group.
- [ ] **Step 5: Verify** by reading for hover and click (no pointer), and with a crop that a chip and its hit area disappear while the rail is open (`rail=open` with `demo=timer`).
- [ ] **Step 6: Commit** `feat(rail-chips): hover a chip for its text, click it for its card`.

---

## After the last task

A whole branch review on the most capable model, then report to Isaac with crops of the chips and ask "merge to main?".
