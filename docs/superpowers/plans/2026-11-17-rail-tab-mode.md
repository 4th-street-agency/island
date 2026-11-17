# Rail tab mode Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Settings switch turns the rail's rings off; off, the rail rests as a 5 x 72 tab (the rail's own shape peeking out of the edge) and slides out into today's rail on hover.

**Architecture:** IslandCore's `EdgeRailMetrics` gains a `tabbed` flag that changes only the rest frames (rest rail, hot zone, grab area, rest body, a peek offset); the open rail and the anchor's `top` are unchanged. The app reads a new preference `rail.rings`, feeds no rings and `tabbed: true` when it is off, and the view offsets the drawn shape by the peek, animating it with the body.

**Tech Stack:** Swift 6, SwiftPM, SwiftUI + AppKit, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-11-17-rail-tab-mode-design.md` (builds on `docs/superpowers/specs/2026-11-13-rail-rings-design.md`).

## Global Constraints

- Preference key `rail.rings`, Bool, default `true`; General page, with a control.
- Toggle title "Show live activities on the rail", caption "Off, the rail rests as a slim tab and your live activities show only in the menu bar." Placed in Settings > General > Display. No em or en dashes in any copy.
- Tab: rest body 46, peek 31 (rail 36 less tab 5), visible tab 5 wide x 72 tall from `top + 41` (top shoulder is 5 pt from the edge 41 below its start, bottom shoulder 13 after its start: 13 + 46 + 13).
- Hot zone in tab mode: 6 wide at the screen edge, 120 tall, centered on the tab. Rest grab area in tab mode is the hot zone.
- `top` (and so the open rail) is identical with the switch on or off for the same anchor and visible tools.
- Opening: peek 31 to 0 and body 46 to open body together on `IslandMotion.railOpen`; closing back on `railClose` delayed by `EdgeRailMotion.shrinkDelay`. Reduce Motion: no slide, open copy fades in over the tab.
- Menu bar live activity items are not changed.
- IslandCore stays pure; `swift test` passes (978 today plus new tests). Install with `bash scripts/install.sh`; verify by tight crop screenshots of the rail only, never by moving the pointer. Never use `island://debug?breaks=reset|soon`. Record and restore `island.placements`, `island.edgeAnchors` and `rail.rings` around any test.

## Review Focus

1. Switching the toggle while the rail is open or a card is open: the rail should close or re-lay out without rows jumping under the pointer (the held-layout rule already defers layout changes until rest; switching applies at rest).
2. Left edge: every tab frame and the peek mirror (the peek moves the shape toward x = 0).
3. A drop in tab mode lands the tab where the floating copy was, not 41 pt off (`anchor(forRestTop:)`).
4. Switch off with every feature that has a ring disabled: no crash, tab still shown, Settings row still reachable.
5. Turning the switch back on restores rings in place with no stale tab offset.

---

### Task 1: Core: preference and tab geometry

**Files:**
- Modify: `Sources/IslandCore/Settings/PrefKey.swift` (add `case railRings = "rail.rings"` near `menuBarIcon`)
- Modify: `Sources/IslandCore/Settings/SettingsPage.swift` (`.railRings` in the `.control(.general)` case)
- Modify: `Sources/IslandCore/Geometry/EdgeRailMetrics.swift`
- Test: `Tests/IslandCoreTests/EdgeRailMetricsTests.swift`

**Interfaces:**
- Produces:
  - `PrefKey.railRings`
  - `EdgeRailMetrics.init(height:layout:anchor:side:tabbed: Bool = false)` and `public var tabbed: Bool`
  - `public static let tabWidth: CGFloat = 5`, `tabBody: CGFloat = 46`, `tabRise: CGFloat = 41`, `tabLength: CGFloat = 72`, `tabHotWidth: CGFloat = 6`, `tabHotLength: CGFloat = 120`
  - `public var peek: CGFloat` (31 when tabbed, else 0)
  - `public var shapeOrigin: CGPoint`: the drawn rail shape's top left with no peek (x of the 36 wide rail as placed on `side`, y = `top`)
  - `restBodyHeight` is `tabBody` when tabbed
  - `restRail` when tabbed: right edge `CGRect(x: width - 5, y: top + 41, width: 5, height: 72)`, mirrored on the left
  - `hotZone` when tabbed: right edge `CGRect(x: width - 6, y: restRail.midY - 60, width: 6, height: 120)`, mirrored
  - `grabArea(open: false)` when tabbed is `hotZone`; `grabArea(open: true)` unchanged
  - `restRingIndex(at:)` returns nil when tabbed
  - `public func anchor(forRestTop y: CGFloat) -> CGFloat`: the anchor that puts `restRail.minY` at `y` (equals `anchor(forTop:)` when not tabbed)

- [ ] **Step 1: Write the failing tests** in a new `@Suite("Edge rail tab mode")` in `EdgeRailMetricsTests.swift`. Use a ringless layout `EdgeRailLayout(visible: EdgeRailTool.allCases, rings: [])` and height 900, anchor 0.5:
  - `tabRestFrames`: tabbed right: `restRail == CGRect(x: 375, y: m.top + 41, width: 5, height: 72)`, `restBodyHeight == 46`, `peek == 31`, `hotZone == CGRect(x: 374, y: m.restRail.midY - 60, width: 6, height: 120)`, `grabArea(open: false) == hotZone`.
  - `tabLeftMirrors`: tabbed left: `restRail.minX == 0`, `hotZone.minX == 0`, `shapeOrigin.x == 0`; right `shapeOrigin.x == 344`.
  - `tabKeepsTopAndOpenRail`: tabbed and untabbed metrics with the same layout, anchor and height have equal `top`, `openRail`, `rowFrame(0)` and `openBodyHeight`; untabbed `peek == 0`.
  - `tabTopMatchesRingsForm`: for anchors 0.1, 0.5, 0.95, `top` of tabbed (ringless layout) equals `top` of untabbed with `rings: Set(EdgeRailTool.ringTools)` (same `ringCapacity`).
  - `tabDropRoundTrip`: tabbed, `EdgeRailMetrics(..., anchor: m.anchor(forRestTop: m.restRail.minY), tabbed: true).restRail.minY` is within 0.001 of `m.restRail.minY`; untabbed `anchor(forRestTop: y) == anchor(forTop: y)`.
  - `tabNoRingHit`: tabbed `restRingIndex(at: restRail center) == nil`.
  - `railRingsPrefIsGeneralControl`: `SettingsPage.placement(of: .railRings)` is `.control(.general)` and `PrefKey.railRings.rawValue == "rail.rings"`.

- [ ] **Step 2: Run** `swift test --filter "Edge rail tab mode"`. Expected: build fails (no `tabbed`, no `railRings`).

- [ ] **Step 3: Implement** the Interfaces above. `top`, `openRail`, `rowFrame`, `divider`, `card`, `labelCenter` stay as they are (they read the layout, which is ringless in tab mode).

- [ ] **Step 4: Run** `swift test`. Expected: all pass (978 plus the new ones).

- [ ] **Step 5: Commit** `feat(rail): tab mode geometry and the rail.rings preference`.

### Task 2: App: the switch, the controller and the sliding tab

**Files:**
- Modify: `Sources/Island/App/Prefs.swift` (default `.railRings: true`)
- Modify: `Sources/Island/Settings/SettingsPages.swift` (Display group, after the per-display placement pickers and before "Hide in full screen apps")
- Modify: `Sources/Island/Window/EdgeRailController.swift`
- Modify: `Sources/Island/Views/EdgeRail/EdgeRailView.swift`
- Modify: `Sources/Island/Window/EdgeTabFloat.swift`

**Interfaces:**
- Consumes: everything Task 1 produces.

- [ ] **Step 1: The switch.** `@AppStorage(PrefKey.railRings.rawValue) private var railRings = true` and a `ToggleRow` with the exact title and caption from Global Constraints.

- [ ] **Step 2: The controller.** A private `static var ringsOn: Bool { Prefs.bool(.railRings) }`. When off: `freshRings` is `[]` (the ring timer may keep running but computes nothing), so `currentLayout` is ringless; every `EdgeRailMetrics(...)` the controller builds (`reposition`, `place`, the initial model) passes `tabbed: !Self.ringsOn`; `applyLayout` also carries `tabbed` so a switch change takes effect at rest through the existing held-layout path (`UserDefaults.didChangeNotification` already calls `reposition(on:)`). `drop(center:)` computes the floating copy's top as today (`... - metrics.restRail.height / 2`) and stores `metrics.anchor(forRestTop: top)` instead of `anchor(forTop:)`.

- [ ] **Step 3: The view.** In `EdgeRailView` the rail is offset to `metrics.shapeOrigin` (not `restRail.origin`) plus a drawn peek: `@State drawnPeek` follows `open ? 0 : metrics.peek` in `grow(from:to:)` with the same animation as the body (add `peek` to `Target`). The offset is toward the screen edge: `+peek` on the right, `-peek` on the left. Reduce Motion: the rest copy keeps `metrics.peek`, the open copy has none and fades in as today. The window already clips at the screen edge.

- [ ] **Step 4: The floating copy.** `EdgeTabFloat` is sized to `restRail` (5 x 72 in tab mode). Pass it `peek` and the tab's offset from the shape's top (`restRail.minY - top`, so 41) and have it draw `EdgeRailRestRail(rings: [], restBody: 46, side:)` in a 36 pt wide frame offset by y `-41` and by x `0` on the right edge (the shape's inner 5 pt fill the window) or `-31` on the left edge, and clipped to the window, so the floating tab looks exactly like the resting one. With rings on it draws as today.

- [ ] **Step 5: Build, test, install.** `swift build && swift test` (all pass), then `bash scripts/install.sh`.

- [ ] **Step 6: Verify by crops only.** Record `rail.rings`, `island.placements`, `island.edgeAnchors`. Then `defaults write com.4thstreet.Island rail.rings -bool false` (confirm the app's defaults domain with `defaults domains | tr ',' '\n' | grep -i island` first), and capture tight crops of the right edge: at rest (the 5 x 72 tab), `open -g "island://debug?rail=open"` (the open rail with Now Playing, Calendar, Breaks as plain rows at the top), `rail=close`. Read `island://debug?displays=list` in the log and check `rest=` is 5 x 72. Set it back on and crop the rest rail with rings. Restore every recorded value.

- [ ] **Step 7: Commit** `feat(rail): Show live activities on the rail switch; off, the rail rests as a slim tab`.
