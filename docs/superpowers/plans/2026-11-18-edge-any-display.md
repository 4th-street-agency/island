# Any free edge opens the rail Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every chosen display with a free side edge opens the rail from a push on that edge, including displays that keep their top island.

**Architecture:** IslandCore gains the pure rules (which displays get a rail, when the rest rail is hidden). The window manager creates a rail for Top displays with a free edge as well as for edge displays, and keeps everything that routes to "the rail" (panel route, menu bar items, most debug routes) on the edge displays' rails only. A rail on a Top display is always hidden at rest and opens only from a push, as an away rail.

**Tech Stack:** Swift 6, SwiftPM, AppKit + SwiftUI (Island), Swift Testing (IslandCore).

**Spec:** `docs/superpowers/specs/2026-11-18-edge-any-display-design.md`

## Global Constraints

- IslandCore stays pure (no AppKit) and every new rule there has Swift Testing tests; the full suite (1024 today) passes.
- Run tests with `swift test`; filter by suite type name (`swift test --filter EdgeTriggerTests`), not the @Suite title.
- Edge displays (placement Left or Right) behave exactly as today.
- A Top display's top island is unchanged at rest.
- Comments and doc comments follow the file's existing voice; no em dashes or en dashes anywhere.
- Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Do not run `scripts/install.sh`, open `island://` URLs, take screenshots or move the pointer; the lead verifies on screen.

## Review Focus

1. Unplugging the monitor (or rearranging so the Studio's right edge is shared): the Studio rail must go away or go inert, and an open one closes, with no stranded window.
2. Studio rail open while the top island panel opens from a hover or click on the same display: exactly one stays open.
3. A setup with no edge display (only Top displays): the menu bar live activity items must stay hidden, and the panel route must still open the top island's panel.
4. Live activities on (`rail.rings` true) on a Top display: no rings rail ever shows at rest on its edge.
5. `rail=edge` debug route with no `display=`: still picks the MacBook's (edge display's) rail, so earlier checks keep working.

---

### Task 1: The rules in IslandCore

**Files:**
- Modify: `Sources/IslandCore/Geometry/EdgeTrigger.swift`
- Modify: `Sources/Island/Window/EdgeRailController.swift` (only the two existing `concealsTab` call sites, renamed)
- Test: `Tests/IslandCoreTests/EdgeTriggerTests.swift`

**Interfaces:**
- Produces:
  - `EdgeTrigger.hasFreeEdge(_ spans: [EdgeSide: [ClosedRange<CGFloat>]]) -> Bool`: any side has a non-empty span list.
  - `EdgeTrigger.wantsRail(islandOnTop: Bool, spans: [EdgeSide: [ClosedRange<CGFloat>]]) -> Bool`: `!islandOnTop || hasFreeEdge(spans)`.
  - `EdgeTrigger.hidesRest(islandOnTop: Bool, tabbed: Bool, spans: [EdgeSide: [ClosedRange<CGFloat>]]) -> Bool`: `islandOnTop || (tabbed && hasFreeEdge(spans))`. Replaces `concealsTab(tabbed:spans:)`, which is removed.

- [ ] **Step 1: Write the failing tests** in `EdgeTriggerTests.swift`. Replace the suite `EdgeTriggerConcealTests` with one named `EdgeTriggerRestTests` (same `free` and `none` fixtures) holding:
  - `hasFreeEdge`: true for `free`, false for `none` and for `[:]`.
  - `wantsRail`: `islandOnTop: false` is true for `free`, `none` and `[:]`; `islandOnTop: true` is true for `free`, false for `none` and `[:]`.
  - `hidesRest`: `(islandOnTop: true, tabbed: false, spans: none)` true; `(true, true, free)` true; `(false, true, free)` true; `(false, true, none)` false; `(false, false, free)` false.
- [ ] **Step 2: Run** `swift test --filter EdgeTriggerRestTests`. Expected: build fails, the three functions are missing.
- [ ] **Step 3: Implement** the three functions in `EdgeTrigger` with doc comments (the rest rail is hidden on a Top display because its top island already shows the live activities, and in tab mode while a free edge can be pushed; a Top display gets a rail only for a free edge to push). Remove `concealsTab` and update its two call sites in `EdgeRailController` (`applyLayout` and `reposition`) to `hidesRest(islandOnTop: false, tabbed:, spans:)` for now, so behavior is unchanged until Task 2.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(core): which displays get a rail and when its rest rail hides`.

### Task 2: Rails on Top displays

**Files:**
- Modify: `Sources/Island/Window/EdgeRailController.swift`
- Modify: `Sources/Island/Window/IslandWindowManager.swift`
- Modify: `Sources/Island/App/DebugRouter.swift`

**Interfaces:**
- Consumes: `EdgeTrigger.wantsRail`, `EdgeTrigger.hidesRest`, `EdgeTrigger.spans` (Task 1 and existing).
- Produces:
  - `EdgeRailController.islandOnTop: Bool` (read only): the rail's display shows the top island (its placement has no edge side).
  - `EdgeRailController.onOpened: (() -> Void)?`: called once each time the rail goes from closed to open, however it opened.
  - `IslandWindowManager.edgeRails: [EdgeRailController]`: `rails` whose display is an edge display (`!islandOnTop`).
  - `RailEdgeRequest.display: CGDirectDisplayID?`, parsed from the `rail=edge` route's optional `display=` query item.

- [ ] **Step 1: EdgeRailController.** In `reposition(on:)`, `islandOnTop = screen.placement.edgeSide == nil`; carry it in `RestPlace` (so a placement change counts as a real change for an away rail) and pass it to both `hidesRest` call sites (`applyLayout` reads it from `restPlace`, false when nil). The rest side for a Top display stays `.right` as today's fallback. Call `onOpened` on the closed to open transition in `stateChanged()`.
- [ ] **Step 2: IslandWindowManager.sync.** Rails go to `chosen.filter { screen in placement has an edge side || EdgeTrigger.wantsRail(islandOnTop: true, spans: EdgeTrigger.spans(frame: screen.frame, visible: screen.visibleFrame, others: other screens' frames)) }`. Top screens still get their island controllers as today.
- [ ] **Step 3: Keep routing on edge rails.** Use `edgeRails` instead of `rails` for: `model.opensOnRail` (`PanelRoute.rail(... rails: edgeRails ...)`), the `MenuBarActivitiesController` `rails:` closure, the `rail=open` (`islandRailDebug`), `rail=card` and `rail=place` routes, and the `rails.map(\.displayID) != railsBefore` check that refreshes the menu bar items (compare edge rail ids for that one; the full screen watcher check keeps all rails). Everything else (`collapse`, tray hold, hidden changes, `logWindows`, the full screen watcher's screens) keeps all rails.
- [ ] **Step 4: One thing open per display.** In `syncRails`, set `rail.onOpened` to send `.escape` to the model when `model.machine.isExpanded` and `model.activeDisplayID == rail.displayID`. In `model.onExpandedChange`, when `expanded` is true, `collapse()` the rail whose `displayID == model.activeDisplayID`, if it is open.
- [ ] **Step 5: Debug route.** `rail=edge` reads optional `display=` (a decimal `CGDirectDisplayID`) into `RailEdgeRequest.display`; the manager picks `rails.first { $0.displayID == display }` when given, else `edgeRails.first ?? rails.first`. Update the route's doc comment.
- [ ] **Step 6: Run** `swift build` and `swift test`. Expected: build clean, all tests pass.
- [ ] **Step 7: Commit** `feat(rail): any free edge of a top island display opens the rail too`.
