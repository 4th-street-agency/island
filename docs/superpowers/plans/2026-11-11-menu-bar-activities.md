# Menu Bar Live Activities Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** While a display uses the edge rail, Island's live activities show as their own menu bar items instead of chips on the screen edge, and the rail goes back to just its tab.

**Architecture:** The ranked activities and the native island policy built in step 3 stay (`ActivityArbiter.ranked`, `EdgeChips.make`). A new pure `EdgeChips.menuBar` orders the kept chips left to right with a cap. A new `MenuBarActivitiesController` in the app owns one `NSStatusItem` per chip and is fed from `AppModel.onChipSourceChange` by the window manager. The chip layer, chip frames, chip hit testing and chip hover label come out of the rail.

**Tech Stack:** Swift 6 SwiftPM (`IslandCore`, `Island`), AppKit (`NSStatusItem`), SwiftUI (`NSHostingView`), Swift Testing.

**Spec:** `docs/superpowers/specs/2026-11-10-edge-rail-design.md` (Live activities, Edge chips). Ruling, Isaac 2026-11-11: "Rather than pushing live activities on the side, lets just add them to the menu bar", "lets try each as their own for now". The magnifying rail prototype (`docs/prototypes/edge-rail-magnify.html`) is tabled.

## Global Constraints

- Branch `feat/menubar-activities` from `feat/rail-chips` 16b8050. Commit after every task; messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`; committer Isaac Winters <Isaac@4thstreetagency.com>. Never merge or push.
- `swift test` passes after every task (946 at the start). Pure logic in IslandCore, tests first.
- Isaac uses the Mac while agents work: never move the pointer, never send synthetic input, never capture the whole screen, never change System Settings or permissions. Verify with `open -g "island://debug?demo=<name>"` (timer, peek, agentPeek, breakLive, accessory, hud, media, meeting, download, clear) and `rail=open|card|close`, and tight crops: the MacBook's menu bar is global y 0 to 45 at x -1736 to 0 (`screencapture -x -R-700,0,700,45 <file>`), its right edge rail about x -380 to 0.
- No em or en dashes in code, comments or copy; doc comments match the surrounding density and cite dates and Isaac's rulings.
- The native island policy is unchanged: with `nativeIsland`, `.hud`, `.accessory`, `.charging`, `.nowPlaying` and the Focus notice are dropped.

## Review Focus

1. **No rail anywhere** (every display Top): no Island live activity items in the menu bar, and none left behind when the last rail goes away. Owned by Task 2.
2. **Hide Island** (`model.isUserHidden`): the items go too, and come back on Show. Owned by Task 2.
3. **A ticking timer** updates its item's text every second without recreating the item, and the item's width does not jitter as digits change (monospaced digits). Owned by Task 2.
4. **An activity ending** removes exactly its item; others keep their place. Owned by Tasks 1 (order) and 2.
5. **The rail after Task 1** has no chip hit areas: the panel is click through everywhere except the tab, as before step 3. Owned by Task 1.

---

### Task 1: The rail goes back to its tab

**Files:**
- Modify: `Sources/Island/Window/EdgeRailController.swift`, `Sources/Island/Views/EdgeRail/EdgeRailView.swift`, `Sources/Island/Views/EdgeRail/EdgeRailModel.swift`, `Sources/Island/Window/IslandWindowManager.swift`
- Delete: `Sources/Island/Views/EdgeRail/EdgeChipView.swift`
- Modify: `Sources/IslandCore/Geometry/EdgeRailMetrics.swift` and `Tests/IslandCoreTests/EdgeRailMetricsTests.swift` (remove `chipFrames`, the chip statics and their tests)
- Modify: the spec's "Edge chips" and "Live activities" sections

- [ ] **Step 1:** Remove the chip layer, `EdgeChipStore`, `refreshChips`, `chip(at:)`, `chipClicked`, the chip hover label and its delay (`railClosedAt`, `chipEntered`, the chip branch of `hoverTimer`), and the window manager's per-rail `refreshChips` calls. Keep `EdgeChips`, `ActivityArbiter.ranked`, `AppModel.chipSource` and `onChipSourceChange` (Task 2 consumes them). Keep the step 3 fixes that are not about chips (`.allowsHitTesting(open)` on the rail, the `toolClicked` guard).
- [ ] **Step 2:** Spec: replace "Edge chips" with a short "Live activities in the menu bar" pointer (Isaac 2026-11-11) and mark the chip geometry as removed.
- [ ] **Step 3:** `swift test` passes; `bash scripts/install.sh`; `demo=timer` and crop the right edge: no chips; `demo=clear`.
- [ ] **Step 4: Commit** `refactor(rail): remove edge chips, live activities move to the menu bar`.

### Task 2: One menu bar item per live activity

**Files:**
- Modify: `Sources/IslandCore/State/EdgeChips.swift`, `Tests/IslandCoreTests/EdgeChipsTests.swift`
- Create: `Sources/Island/Settings/MenuBarActivitiesController.swift` (and its SwiftUI item view in the same file or `Sources/Island/Views/MenuBarActivityView.swift`)
- Modify: `Sources/Island/Window/IslandWindowManager.swift`, `Sources/Island/App/AppDelegate.swift` if ownership lives there

**Interfaces:**
- Produces: `EdgeChips.menuBar(primary: LiveActivity?, ranked: [LiveActivity], nativeIsland: Bool, max: Int = 3) -> [EdgeChip]`: `make(...)`'s above chip (the notice) first, then its below chips highest ranked first, cut to `max`. This is left to right order in the menu bar.
- Consumes: `AppModel.chipSource`, `AppModel.onChipSourceChange`, `model.agents.focus(activityID:)`, `EdgeRailController.open(_:takesKeyboard:)`, `EdgeChip.spokenLabel`, `EdgeChip.text`.

- [ ] **Step 1: Failing tests** for `menuBar`: a waiting agent, a timer and a break give agent, timer, break in that order; `max: 2` drops the break; with `nativeIsland` a Now Playing activity never appears; empty input gives no items; the ids are the activities' ids.
- [ ] **Step 2:** Implement `menuBar`.
- [ ] **Step 3: The controller.** One `NSStatusItem` (variable length) per chip id, kept across refreshes so a ticking timer only updates its content. Items show only while the window manager has at least one rail and `model.isUserHidden` is false; `nativeIsland` is true when any rail's display has a native island. Order: create or reorder so the items read left to right in `menuBar` order. Remove an item when its chip goes; remove all on no rails or hidden.
- [ ] **Step 4: The look.** Each item draws a black capsule like the one macOS uses for Now Playing in the menu bar: 22 pt tall, 8 pt side padding, a 14 pt progress ring (the timer and break rings, as the island draws them) or the activity's symbol in its tint, then the short `value` in 12 pt monospaced digits when there is one. No value means symbol only. `toolTip` is `chip.text`; the button's accessibility label is `chip.spokenLabel`.
- [ ] **Step 5: Click.** An agent waiting chip calls `model.agents.focus(activityID:)`; if that returns false, or for any other chip with a `tool`, open that tool's card on the rail whose display holds the clicked item's button window (else the first rail) with `open(tool)`. A chip with no tool does nothing.
- [ ] **Step 6: Verify:** `swift test`; `bash scripts/install.sh`; `demo=timer`, crop the MacBook menu bar; `demo=agentPeek`, crop; `demo=media` (dropped on this Mac), crop; `demo=clear`, crop (no items left).
- [ ] **Step 7: Commit** `feat(menubar): live activities as their own menu bar items`.

---

## After the last task

A whole branch review (e300ac6 to head, which includes `feat/rail-chips`) on the most capable model, then report to Isaac with menu bar crops and ask "merge to main?".

## Rulings after the build

- Isaac 2026-11-12: no capsule; the items are drawn plain, a ring or symbol and a short value (the black fill did not show).
- Isaac 2026-12-30: "timer contrast in menu bar needs to be fixed". The white value and white untinted ring all but
  vanished on a light menu bar. The value, an untinted ring or symbol, and a white tint now take the menu bar's label
  colour, dark on a light bar and light on a dark one (`MenuBarInk`, fix/menu-bar-timer-contrast).
- Isaac 2026-12-30, after seeing a version that darkened pale tints on a light bar: "use original bright colours".
  Coloured rings and symbols keep their own colour on every bar.
- Live check still open: the break countdown on a light and a dark menu bar, with light and dark wallpapers, and on
  two displays whose menu bars differ.
