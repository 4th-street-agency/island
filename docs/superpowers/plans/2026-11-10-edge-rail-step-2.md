# Edge Rail, Step 2 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A display can be placed at the right edge, where Island draws a hover-to-open rail of tools with cards built from the existing panel pages instead of the top island, ending the clash with the native Dynamic Island.

**Architecture:** Pure placement, geometry and state live in IslandCore with Swift Testing tests. `IslandWindowManager.sync()` gives each island display either today's `IslandWindowController` (Top) or a new `EdgeRailController` (Right edge); the rail controller owns its own panel, mouse monitors, dwell and close timers, and draws `EdgeRailView` from an `EdgeRailModel`. Cards host the existing `PanelPage(model:tab:)`.

**Tech Stack:** Swift 6 SwiftPM (`IslandCore` library, `Island` app), AppKit `NSPanel`, SwiftUI, Swift Testing (`swift test`).

**Spec:** `docs/superpowers/specs/2026-11-10-edge-rail-design.md` (build order item 2). Prototype for look and feel: `docs/prototypes/edge-rail.html`.

## Global Constraints

- Branch `feat/edge-rail`. Commit after every task; end commit messages with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Never merge or push.
- Before committing, `git config user.email` must be `Isaac@4thstreetagency.com` and `user.name` `Isaac Winters`.
- `swift test` passes after every task (842 tests at the start). Pure logic goes in IslandCore with tests first.
- Install with `bash scripts/install.sh`; never reset, toggle or grant macOS permissions; no visible browser windows.
- Screenshots: tight crops of the rail only (`screencapture -x -R<x>,<y>,<w>,<h>`), never the whole screen.
- Copy has no em or en dashes. Doc comments match the surrounding density and cite dates and Isaac's rulings the way existing code does.
- Values from the spec, verbatim: handle 5 x 56; hot zone 6 x 120 (handle height plus 32 above and below); rail 44 wide, 40 per tool, 12 top and bottom padding, 8 in from the edge; label 11 pt semibold, tracking 1.2, uppercase, `#FFD60A`, backing black at 42%, radius 6, padding 3 x 8, 10 left of the rail; card 300 wide, max 420 tall, 12 left of the rail, top aligned with the selected tool minus 8, clamped 12 inside the visible frame; rail clamped 12 inside the visible frame; window 380 wide by the visible frame's height, flush right; hover delay 0.15 s with no mouse button down; close 0.3 s after leaving; springs `IslandMotion.hoverIn` (open), `.expand` (card), `.collapse` (close), `.contentIn` / `.contentOut` (card swap).
- Tools, top to bottom: Now Playing `music.note` (tab `.media`), Timer `timer` (`.timer`), Breaks `IslandSymbols.screenBreak` (`.breaks`), Calendar `calendar` (`.calendar`), Agents `sparkles` (`.agents`), Tray `tray.full` (`.tray`), Clipboard `doc.on.clipboard` (`.clipboard`), Capture `camera.viewfinder` (no tab). A tool whose feature is off in General, Features is left out.
- Default placement: Right edge on a built-in display whose camera gap is under 100 pt (`screen.frame.width - auxiliaryTopLeftArea.width - auxiliaryTopRightArea.width`, 59 pt on Isaac's Mac17,10); Top everywhere else.
- Out of scope here (spec build items 3 and 4): edge chips, `NativeIslandPolicy`, full screen hiding of the rail, scroll selection and haptics, rulers, the drop zone, dragging the handle (the anchor stays at the middle, fraction 0.5).

## Review Focus

1. **The panel is opened while no display has a top island** (menu bar item, `island://debug?shape=expanded`): the rail must open the matching card, never leave the state machine "expanded" with nothing drawn. Owned by Task 6.
2. **A display switches placement, or is unplugged, while its rail is open**: the old window and every monitor and timer must go, with no rail left behind. Owned by Task 4 (`close()`), checked in Task 5.
3. **A short visible frame or few tools**: rail and card stay 12 pt inside the visible frame at every anchor and card height. Owned by Task 2.
4. **Every tool switched off**: the handle still shows, the rail never opens. Owned by Tasks 2 and 3.
5. **A file or window drag crossing the edge**: the rail does not open while a mouse button is down. Owned by Task 3 (state) and Task 5 (controller passes `buttonsDown`).

## File Structure

| File | Responsibility |
|---|---|
| Create `Sources/IslandCore/Settings/IslandPlacement.swift` | `IslandPlacement`, its default, and the stored per display string |
| Create `Sources/IslandCore/Geometry/EdgeRailMetrics.swift` | `EdgeRailTool` list and every rail frame, window local, top left origin |
| Create `Sources/IslandCore/State/EdgeRailState.swift` | Rest, open, card; pure transitions |
| Modify `Sources/IslandCore/Settings/PrefKey.swift`, `SettingsPage.swift`, `Sources/Island/App/Prefs.swift` | `placements` key, its Settings page, its default |
| Modify `Sources/Island/Window/ScreenLocator.swift` | `NSScreen.uuidString`, `cameraGap`, `placement` |
| Modify `Sources/Island/Window/IslandWindowManager.swift` | Split island displays into top windows and rails |
| Create `Sources/Island/Window/EdgeRailController.swift` | The rail's panel, monitors, timers and hit testing |
| Create `Sources/Island/Views/EdgeRail/EdgeRailModel.swift`, `EdgeRailView.swift`, `EdgeRailCard.swift` | What the rail draws |
| Modify `Sources/Island/Features/Media/MediaViews.swift` | One column `MediaPage` below 340 pt |
| Modify `Sources/Island/Settings/SettingsPages.swift` | Placement rows in General |
| Tests in `Tests/IslandCoreTests/IslandPlacementTests.swift`, `EdgeRailMetricsTests.swift`, `EdgeRailStateTests.swift`, `SettingsPagesTests.swift` | |

---

### Task 1: Placement

**Files:**
- Create: `Sources/IslandCore/Settings/IslandPlacement.swift`
- Modify: `Sources/IslandCore/Settings/PrefKey.swift`, `Sources/IslandCore/Settings/SettingsPage.swift`, `Sources/Island/App/Prefs.swift`
- Test: `Tests/IslandCoreTests/IslandPlacementTests.swift`, `Tests/IslandCoreTests/SettingsPagesTests.swift`

**Interfaces:**
- Produces: `public enum IslandPlacement: String, CaseIterable, Sendable { case top, rightEdge = "right" }`; `IslandPlacement.default(isBuiltIn: Bool, cameraGap: CGFloat?) -> IslandPlacement`; `IslandPlacement.nativeIslandGapLimit: CGFloat = 100`; `PlacementStore.decode(_ stored: String) -> [String: IslandPlacement]`, `PlacementStore.encode(_ map: [String: IslandPlacement]) -> String`, `PlacementStore.placement(for uuid: String, stored: String, isBuiltIn: Bool, cameraGap: CGFloat?) -> IslandPlacement`, `PlacementStore.setting(_ placement: IslandPlacement, for uuid: String, in stored: String) -> String`; `PrefKey.placements = "island.placements"`, default `""`, a control on the General page.

- [ ] **Step 1: Write the failing tests** (`IslandPlacementTests`)

```swift
@Test func aBuiltInDisplayWithACameraCutoutStartsAtTheEdge() {
    #expect(IslandPlacement.default(isBuiltIn: true, cameraGap: 59) == .rightEdge)
}
@Test func notchesExternalDisplaysAndPlainScreensStartAtTheTop() {
    #expect(IslandPlacement.default(isBuiltIn: true, cameraGap: 185) == .top)
    #expect(IslandPlacement.default(isBuiltIn: false, cameraGap: 59) == .top)
    #expect(IslandPlacement.default(isBuiltIn: true, cameraGap: nil) == .top)
}
@Test func storedChoicesRoundTripAndWinOverTheDefault() {
    let stored = PlacementStore.setting(.top, for: "A-1", in: PlacementStore.setting(.rightEdge, for: "B-2", in: ""))
    #expect(PlacementStore.decode(stored) == ["A-1": .top, "B-2": .rightEdge])
    #expect(PlacementStore.placement(for: "A-1", stored: stored, isBuiltIn: true, cameraGap: 59) == .top)
    #expect(PlacementStore.placement(for: "C-3", stored: stored, isBuiltIn: true, cameraGap: 59) == .rightEdge)
}
@Test func damagedStoredTextFallsBackToTheDefault() {
    #expect(PlacementStore.decode("garbage,=right,X=sideways") == [:])
}
```

In `SettingsPagesTests`, add `.placements` to the `.general` expected keys.

- [ ] **Step 2: Run** `swift test --filter "IslandPlacementTests|SettingsPagesTests"`. Expected: FAIL (types and key missing).
- [ ] **Step 3: Implement.** Stored form is `UUID=right,UUID=top` (comma separated, `=` between; entries that do not parse are dropped; encode sorts by UUID so the string is stable). Map `.placements` to `.control(.general)` in `SettingsPage.placement(of:)`; add `.placements: ""` to the registered defaults in `Prefs.swift`.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(edge-rail): placement per display, right edge by default beside a native island`.

### Task 2: Rail geometry and tools

**Files:**
- Create: `Sources/IslandCore/Geometry/EdgeRailMetrics.swift`
- Test: `Tests/IslandCoreTests/EdgeRailMetricsTests.swift`

**Interfaces:**
- Produces: `public enum EdgeRailTool: String, CaseIterable, Sendable { case media, timer, breaks, calendar, agents, tray, clipboard, capture }` with `symbol: String`, `title: String` ("Now Playing", "Timer", "Breaks", "Calendar", "Agents", "Tray", "Clipboard", "Capture"), `tab: PanelTab?`; `EdgeRailTool.visible(hiddenTabs: Set<PanelTab>, captureEnabled: Bool) -> [EdgeRailTool]`.
- Produces: `public struct EdgeRailMetrics: Equatable, Sendable` with `init(height: CGFloat, toolCount: Int, anchor: CGFloat = 0.5)`, statics `width = 380`, `hoverDelay: TimeInterval = 0.15`, `closeDelay: TimeInterval = 0.3`, `cardWidth: CGFloat = 300`, `cardMaxHeight: CGFloat = 420`; instance `anchorY`, `handle: CGRect`, `hotZone: CGRect`, `rail: CGRect`, `toolFrame(_ index: Int) -> CGRect`, `toolIndex(at point: CGPoint) -> Int?`, `labelCenter(for index: Int) -> CGPoint` (its x is the label's trailing edge, `rail.minX - 10`), `card(for index: Int, height: CGFloat) -> CGRect`. All frames are window local, top left origin, window `width` x `height`.

- [ ] **Step 1: Write the failing tests** for the MacBook (height 1093, the visible frame below the 40 pt menu bar) and the Studio Display (height 1410), 8 tools:

```swift
@Test func partsSitWhereTheSpecPutsThem() {
    let m = EdgeRailMetrics(height: 1093, toolCount: 8)
    #expect(m.anchorY == 546.5)
    #expect(m.handle == CGRect(x: 375, y: 518.5, width: 5, height: 56))
    #expect(m.hotZone == CGRect(x: 374, y: 486.5, width: 6, height: 120))
    #expect(m.rail == CGRect(x: 328, y: 374.5, width: 44, height: 344))
    #expect(m.toolFrame(2) == CGRect(x: 328, y: 466.5, width: 44, height: 40))
    #expect(m.labelCenter(for: 2) == CGPoint(x: 318, y: 486.5))
    #expect(m.card(for: 2, height: 220) == CGRect(x: 16, y: 458.5, width: 300, height: 220))
}
@Test func railAndCardStayInsideAShortScreen() {
    let m = EdgeRailMetrics(height: 400, toolCount: 8, anchor: 0.95)
    #expect(m.anchorY == 360)
    #expect(m.rail == CGRect(x: 328, y: 44, width: 44, height: 344))
    #expect(m.card(for: 7, height: 420) == CGRect(x: 16, y: 12, width: 300, height: 376))   // shortened to fit
}
@Test func toolUnderThePointer() {
    let m = EdgeRailMetrics(height: 1093, toolCount: 8)
    #expect(m.toolIndex(at: CGPoint(x: 350, y: 466.5 + 20)) == 2)
    #expect(m.toolIndex(at: CGPoint(x: 350, y: m.rail.minY + 2)) == 0)   // the top padding counts as the first tool
    #expect(m.toolIndex(at: CGPoint(x: 200, y: 486.5)) == nil)
}
@Test func switchedOffFeaturesLeaveTheRail() {
    #expect(EdgeRailTool.visible(hiddenTabs: [.calendar, .clipboard], captureEnabled: false)
        == [.media, .timer, .breaks, .agents, .tray])
    #expect(EdgeRailMetrics(height: 1093, toolCount: 0).rail.height == 24)
}
```

- [ ] **Step 2: Run** `swift test --filter EdgeRailMetricsTests`. Expected: FAIL.
- [ ] **Step 3: Implement** from the spec's table. `anchorY` is `height * anchor` clamped to `40 ... height - 40`; the rail and card clamp to `12 ... height - 12` (a card taller than that is shortened to fit); `toolIndex` hits the rail's x range widened by 10 on each side and clamps padding rows to the nearest tool.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(edge-rail): rail geometry and tools`.

### Task 3: Rail state

**Files:**
- Create: `Sources/IslandCore/State/EdgeRailState.swift`
- Test: `Tests/IslandCoreTests/EdgeRailStateTests.swift`

**Interfaces:**
- Consumes: `EdgeRailTool` (Task 2).
- Produces: `public struct EdgeRailState: Equatable, Sendable` with `phase: Phase` (`enum Phase: Equatable, Sendable { case rest, open, card(EdgeRailTool) }`), `selected: EdgeRailTool?`, `tools: [EdgeRailTool]` (settable; setting drops a selection or card no longer in it), and `mutating func handle(_ input: EdgeRailInput)` with `public enum EdgeRailInput: Equatable, Sendable { case dwelled(buttonsDown: Bool), hovered(EdgeRailTool), clicked(EdgeRailTool), left, escape, open(EdgeRailTool) }`. `isOpen: Bool` is true in `.open` and `.card`.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func dwellingOpensTheRailOnTheFirstTool()        // rest -> .open, selected == tools.first
@Test func aDragNeverOpensIt()                          // .dwelled(buttonsDown: true) at rest stays .rest
@Test func noToolsNoRail()                              // tools = [] then .dwelled(false) stays .rest
@Test func hoverSelectsAndClickOpensThatCard()          // .hovered(.tray) -> selected .tray; .clicked(.tray) -> .card(.tray)
@Test func clickingAnotherToolSwapsTheCard()            // .card(.tray) + .clicked(.timer) -> .card(.timer)
@Test func leavingOrEscapeClosesEverything()            // from .card: .left -> .rest, selected kept; .escape -> .rest
@Test func openingFromOutsideGoesStraightToTheCard()    // rest + .open(.breaks) -> .card(.breaks), selected .breaks
@Test func aToolSwitchedOffWhileItsCardIsOpenClosesIt() // .card(.calendar) then tools without .calendar -> .rest
```

Each test asserts `phase` and `selected` exactly as in its comment.

- [ ] **Step 2: Run** `swift test --filter EdgeRailStateTests`. Expected: FAIL.
- [ ] **Step 3: Implement.** `.hovered` and `.clicked` are ignored at rest; `.open(tool)` is ignored for a tool not in `tools`. Hover in `.card` changes `selected` only (the card stays until a click).
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(edge-rail): rail state`.

### Task 4: The rail window at rest

**Files:**
- Modify: `Sources/Island/Window/ScreenLocator.swift`, `Sources/Island/Window/IslandWindowManager.swift`
- Create: `Sources/Island/Window/EdgeRailController.swift`, `Sources/Island/Views/EdgeRail/EdgeRailModel.swift`, `Sources/Island/Views/EdgeRail/EdgeRailView.swift`

**Interfaces:**
- Consumes: `PlacementStore`, `IslandPlacement` (Task 1), `EdgeRailMetrics` (Task 2), `EdgeRailState` (Task 3).
- Produces: `extension NSScreen { var uuidString: String?; var cameraGap: CGFloat?; var placement: IslandPlacement }` (placement reads `Prefs.string(.placements)` through `PlacementStore.placement`). `@MainActor final class EdgeRailModel: ObservableObject` with `@Published var state: EdgeRailState`, `@Published var metrics: EdgeRailMetrics`, `@Published var cardHeight: CGFloat`. `@MainActor final class EdgeRailController` with `init(model: AppModel, displayID: CGDirectDisplayID)`, `let displayID`, `let panel: IslandPanel`, `func reposition(on screen: NSScreen)`, `func open(_ tool: EdgeRailTool)`, `func close()`.

- [ ] **Step 1: ScreenLocator.** `uuidString` from `CGDisplayCreateUUIDFromDisplayID` and `CFUUIDCreateString`, uppercased (the same reading `FullScreenWatcher`'s `DisplaySpaces.uuid(of:)` does); `cameraGap` is nil unless `safeAreaInsets.top > 0` and both auxiliary areas exist.
- [ ] **Step 2: Manager.** In `sync()`, split `ScreenLocator.screens(for:)` by `screen.placement`: Top screens keep today's logic exactly (the single island move included, applied to the top screens only); Right edge screens get an `EdgeRailController`, kept by display ID and closed when their display leaves or changes placement. `model.setScenes` receives the top scenes only. `logWindows()` adds one line per rail: `display=<id> placement=right frame=...`.
- [ ] **Step 3: Controller and view, rest only.** The panel is `IslandPanel` with a `FirstMouseHostingView(rootView: EdgeRailView(...))`, framed `(visibleFrame.maxX - 380, visibleFrame.minY, 380, visibleFrame.height)`; `EdgeRailView` draws the handle (black, 1 pt white 16% outline, left corners rounded 2.5) at `metrics.handle`. `panel.ignoresMouseEvents` stays true at rest. `close()` orders the panel out and removes everything Task 5 adds.
- [ ] **Step 4: Verify.** `swift test` passes; `bash scripts/install.sh`; `open -g "island://debug?displays=list"` then `/usr/bin/log show --last 10s --predicate 'subsystem == "com.4thstreet.island" AND category == "display"'` shows `placement=right` for the built-in display and no top island line for it; a crop of the screen's right edge around the middle shows the handle.
- [ ] **Step 5: Commit** `feat(edge-rail): the rail's window and handle on a right edge display`.

### Task 5: Opening, labels and closing

**Files:**
- Modify: `Sources/Island/Window/EdgeRailController.swift`, `Sources/Island/Views/EdgeRail/EdgeRailView.swift`

**Interfaces:**
- Consumes: Task 4's controller and model; `IslandMotion.hoverIn`, `.collapse` (`SpringSpec.animation`).

- [ ] **Step 1: Monitors.** Global and local `.mouseMoved` / `.leftMouseDragged` monitors drive one `update()`: in the hot zone at rest, start the 0.15 s dwell timer and send `.dwelled(buttonsDown: NSEvent.pressedMouseButtons != 0)` when it fires, cancelling if the pointer leaves first; while open, `.hovered(tool)` from `metrics.toolIndex(at:)`, and a 0.3 s timer sends `.left` once the pointer is outside the hot zone, the rail (widened by 10) and an open card. A global `.leftMouseDown` outside those sends `.escape`; Escape (key code 53) sends `.escape` through a local monitor and, while open, a global one (as `IslandWindowController.watchEscapeWhileOpen` does). `panel.ignoresMouseEvents` is false exactly while the pointer is over the rail, the label or an open card.
- [ ] **Step 2: Drawing.** The rail (black, 22 radius, 1 pt white 12% outline) slides in from the edge with `hoverIn` and out with `collapse`; tool symbols 19 pt, white 86%, the selected one `#FFD60A`; the label with its backing, trailing edge at `labelCenter(for:)`.
- [ ] **Step 3: Verify** by hand on the MacBook: resting on the handle opens the rail after about 0.15 s, moving along it moves the label, leaving closes it, a window drag across the edge does not open it, and switching the display's placement to Top in `defaults write com.4thstreet.island island.placements "<uuid>=top"` removes the rail with no handle left behind. Crop of the open rail for the report.
- [ ] **Step 4: Commit** `feat(edge-rail): open on hover, name the tool, close on leaving`.

### Task 6: Cards

**Files:**
- Create: `Sources/Island/Views/EdgeRail/EdgeRailCard.swift`
- Modify: `Sources/Island/Views/EdgeRail/EdgeRailView.swift`, `Sources/Island/Window/EdgeRailController.swift`, `Sources/Island/Window/IslandWindowManager.swift`, `Sources/Island/Features/Media/MediaViews.swift`

**Interfaces:**
- Consumes: `PanelPage(model:tab:)`, `model.capture.showMenu()`, `model.onExpandedChange`.

- [ ] **Step 1: Card.** `EdgeRailCard(model:tool:)` hosts `PanelPage(model:tab:)` in a black card, 300 wide, the island's expanded corner radius, padded 14; its height is 220, or 380 for Now Playing; the controller reads it into `cardHeight` so `metrics.card(for:height:)` places it. It opens with `expand` and swaps content with `contentIn` / `contentOut`. Clicking Capture closes the rail and calls `model.capture.showMenu()` instead of opening a card.
- [ ] **Step 2: One column Now Playing.** In `MediaPage`, below 340 pt of width, stack the player above the utilities column instead of the 46/54 split.
- [ ] **Step 3: Opening with no top island.** In `IslandWindowManager`, when `onExpandedChange` reports an open and no top island controller exists, call the first rail's `open(_:)` with the tool for `model.machine.selectedTab` (Now Playing when it has none) and send `.escape` to the model, so nothing stays "expanded" without a window.
- [ ] **Step 4: Verify** by hand: every tool's card opens beside its icon and stays inside the screen; Tray, Timer and Breaks buttons work in the card; Capture opens the capture menu; `open -g "island://debug?shape=expanded"` opens a card on the rail. Crops of the Now Playing and Tray cards.
- [ ] **Step 5: Commit** `feat(edge-rail): tool cards from the panel pages`.

### Task 7: Placement in Settings

**Files:**
- Modify: `Sources/Island/Settings/SettingsPages.swift`

- [ ] **Step 1:** In General, under "Show the island on", one `PickerRow` per display that gets an island (`ScreenLocator.screens(for:)`), titled with the display's name, options "Top" and "Right edge", bound through `PlacementStore.setting` to `.placements`. Caption on a display whose default is Right edge: "This Mac has a Dynamic Island, so Island sits at the right edge here." The rows follow screens connecting and disconnecting, as the display picker's rows already do.
- [ ] **Step 2: Verify** with `open -g "island://debug?settings=show&page=general"`: the rows show the MacBook as Right edge and the Studio Display as Top; changing one moves the island at once. Close with `settings=close`.
- [ ] **Step 3: Commit** `feat(edge-rail): choose top or right edge per display in Settings`.

### Task 8: Sloped tab ends

Isaac 2026-11-10: "can you round out the ends of the side tab and slope them?"

**Files:**
- Modify: `Sources/Island/Views/EdgeRail/EdgeRailView.swift`
- Possibly modify: `Sources/IslandCore/Geometry/EdgeRailMetrics.swift` (a `handleFlare` constant and the frame the shape draws in)

**Interfaces:**
- Consumes: `IslandShape(top:bottom:topFlare:)` in `Sources/Island/Views/IslandShape.swift`, whose `topFlare` curves the top corners outward on concave quarter circles into the top edge (the notch style's bezel flare).

- [ ] **Step 1: Shape.** Draw the handle as an `IslandShape` turned so its flared "top" edge lies along the screen's right edge: the tab's left end keeps its full rounding (radius half the handle's width) and its top and bottom ends curve outward into the screen edge on concave quarter circles of radius 8 (`EdgeRailMetrics.handleFlare = 8`). The tab body stays 5 x 56 at `metrics.handle`; the flares extend 8 above and below it along the edge. Same fill and 1 pt white 16% outline; the outline follows the flares and is not drawn along the screen edge itself. The hot zone does not change.
- [ ] **Step 2: Verify.** `swift test` passes; `bash scripts/install.sh`; crop the handle at rest with `screencapture -x -R1660,520,76,140 <scratchpad file>` and look at it: rounded left end, the top and bottom curving into the edge. Then `open -g "island://debug?rail=open&tool=breaks"`, check the rail still draws as before, `rail=close`.
- [ ] **Step 3: Commit** `feat(edge-rail): the side tab's ends slope into the screen edge`.

### Task 9: Label entry animation

Isaac 2026-11-10: "can you polish the entry animation for the tab titles when hovering over the icons?"

**Files:**
- Modify: `Sources/Island/Views/EdgeRail/EdgeRailView.swift`

**Interfaces:**
- Consumes: `IslandMotion.hoverIn` (250, 14), `.peekOpen` (250, 21), `.collapse` (250, 28), `SpringSpec.animation`; the label's place from `metrics.labelCenter(for:)`; the Task 6 rule that no label shows while a card is open.

- [ ] **Step 1: Appear.** When the label first shows (the rail opens, or a card closes with the pointer on a tool), it starts at opacity 0, 10 pt toward the rail and scaled 0.92 from its trailing edge, and springs to rest on `hoverIn`.
- [ ] **Step 2: Move.** Hovering another tool glides the label's backing to the new tool's center on `peekOpen`; the backing's width follows the new name; the old name fades out over 0.08 s while the new one fades in, so two names never sit on top of each other at full opacity.
- [ ] **Step 3: Leave.** When the rail closes, the label fades and slides 10 pt back toward the rail on `collapse`, together with the rail, instead of vanishing at once.
- [ ] **Step 4: Reduced motion.** With Reduce Motion on (`accessibilityReduceMotion`), opacity changes only, no slide, scale or glide.
- [ ] **Step 5: Verify.** `swift test` passes; `bash scripts/install.sh`. Without moving the pointer, record the label region while stepping the selection with the debug route: start `screencapture -v -V 4 -R1540,400,196,380 <scratchpad>/label.mov` in the background, then `open -g "island://debug?rail=open&tool=media"`, and every 0.5 s `rail=open&tool=` timer, breaks, calendar, then `rail=close`. Extract frames with `ffmpeg -i label.mov -vf fps=30 frame_%03d.png` and look at the frames around each change: the slide and scale on appear, the glide and cross-fade between tools, the slide back on close. If the debug route does not animate between tools (it may set state without animation), make it go through the same path hovering uses.
- [ ] **Step 6: Commit** `feat(edge-rail): the tool label slides out, glides between tools and tucks back`.

---

## After the last task

A whole branch review on the most capable model, then report to Isaac with crops of the handle, the open rail and two cards, and ask "merge to main?".
