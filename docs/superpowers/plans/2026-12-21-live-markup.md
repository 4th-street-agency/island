# Live Markup While Recording Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** While Island records the screen, ⌥D opens a ring of tools at the pointer (Pen, Highlighter, Arrow, Rectangle, Ellipse, Spotlight, four colours, Keep, Clear). The pointer then draws marks on the recorded display. The marks land in the MP4 and fade 3 s after they are finished (0.6 s fade), unless Keep is on.

**Architecture:** IslandCore gets four pure, tested pieces: `MarkDrag` (the editor's drag-to-shape code, extracted so both use it), `LiveMarks` (marks, finish times, Keep, opacity), `MarkupRing` (items, keys, layout, clamping) and `LiveMarkupSession` (ring and drawing modes, including focus loss). The app gets a recorded marks window (tagged `ScreenRecorder.includedWindowIdentifier`), an unrecorded ring window, and `LiveMarkupController`, created when `RecordingFlow` goes live and closed when it stops by any path. Both windows are non-activating panels; Island is never activated. ⌥D is a Carbon hotkey registered only while recording, and Esc is one registered only while the ring is open or drawing.

**Tech Stack:** Swift 6 (language mode 5), SwiftPM (IslandCore library, Island executable), AppKit, SwiftUI, ScreenCaptureKit, Carbon hotkeys, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-21-live-markup-design.md` (on branch `feat/live-markup`).

## Global Constraints

- Shortcut: `CaptureAction.markup`, title "Live markup", tour text "Draw on the screen while recording", default ⌥D = `CaptureShortcut(keyCode: 0x02, modifiers: CaptureShortcut.option)` (stored "2:2048"). Registered with Carbon only while `RecordingFlow.isRecording` (the existing property, CaptureRecording.swift:47, true only in `.recording`, not the countdown). Pressed any other time it does nothing.
- Esc: registered as a Carbon hotkey (keyCode 53, no modifiers) only while the ring is open or drawing, so it ends drawing whichever window is key. Unregistered as soon as the mode is idle or markup stops.
- Ring items, clockwise from the top: Pencil (P), Highlighter (H), Arrow (A), Rectangle (R), Ellipse (O), Spotlight (S), Red (1), Yellow (2), Green (3), Blue (4), Keep (K), Clear (C). Colours are `MarkColor.palette[0]`, `[2]`, `[3]`, `[4]`. Esc and ⌥D close the ring without choosing.
- Keys: live markup never acts on a key with ⌘, ⌃ or ⌥ (⌘C never clears), except ⌘Z (no ⇧, ⌃ or ⌥), which removes the newest mark. While the ring is open or drawing, Island has the keyboard, so those keys reach only Island's own menu, never the app in front: ⌘C copies nothing there, and ⌘Q quits Island if its menu is installed. Unmodified keys that pick nothing are swallowed with no side effect (no beep, nothing changes). Tool, colour, Keep and Clear keys act while the ring is open and while drawing (Isaac 2026-12-28); a stroke under way keeps its tool and colour, and Clear and Keep act on the finished marks only.
- Ring geometry: 44 pt buttons, 6 pt gaps, one ring, radius `max(70, ceil(50 / (2 sin(π / 12))))` = 97 pt; centre clamped so the whole ring sits inside the recorded screen's `visibleFrame`.
- Fade: a finished mark is at opacity 1 until 3 s after it was finished, then linear to 0 at 3.6 s, then removed. The mark being drawn is always 1. With Keep on, every mark is 1 until Clear or the recording stops.
- Marks: width `.medium`; arrows `.straight`; drawn with `MarkRenderer.drawMark`; spotlight is the editor's (spec, revised): a black dim of `MarkGeometry.spotlightDim` (0.55) over the display with the dragged rectangle left clear.
- Remembered across recordings: tool (`capture.markup.tool`, a `MarkTool` raw value, default "arrow"), colour (`capture.markup.color`, 0 to 3, default 0), Keep (`capture.markup.keep`, default false). All three are `.stored(.capture)`; `capture.shortcut.markup` is `.control(.capture)`.
- Windows: both are borderless `NSPanel`s with `.nonactivatingPanel`, `canBecomeKey` true, `hidesOnDeactivate = false`, `isOpaque = false`, `backgroundColor = .clear`, `hasShadow = false`, `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`. Never call `NSApp.activate()`: full screen Spaces and the app in front stay put, and Island's own layer 0 windows (Settings, the editor), which the recording includes, never jump forward.
  - Marks window: level `NSWindow.Level.mainMenu.rawValue - 1` (above the Dock, below the menu bar and the island, so the menu bar stop control and the island stay clickable while drawing), identifier `ScreenRecorder.includedWindowIdentifier`. `ScreenRecorder.filter` (ScreenRecorder.swift:151-152) builds a `Set` of every visible window with that identifier, so the marks window and the face bubble are both recorded.
  - Ring window: level `.popUpMenu`, no identifier, `sharingType = .none`.
- While drawing: the marks window takes the mouse and the keyboard, `NSCursor.crosshair`. The crosshair is in the MP4. Live markup never changes the stream's configuration: a real change through `updateConfiguration` ends the recording file at once, with no error (Apple says so in `SCStream.h`; measured on macOS 27.3, 2026-12-28; the first build hid the pointer that way and lost the rest of the video). `updateContentFilter` does not end it: a real recording with six filter updates and two rounds of drawing kept its full 12.99 s (2026-12-28, sound off). O11 repeats it with sound on.
- Every `Logger` interpolation a live check reads is `privacy: .public`.
- Comments cite the owner and date in the house style, for example `/// Live markup (Isaac 2026-12-21: "live annotation", "fading marks").` No em or en dashes anywhere: code, comments, user strings, commit messages, CHANGELOG.
- Workflow:
  - Work only in the `feat/live-markup` worktree the lead names; `cd` there in every command. No new branches or worktrees.
  - Before the first commit: `git config user.email` is `Isaac@4thstreetagency.com` and `git config user.name` is `Isaac Winters`.
  - Builds and tests only through `bash ~/.claude/skills/orchestrating-subagents/scripts/heavy.sh swift test --filter <TypeName>` and `... heavy.sh swift build`. `--filter` matches type and function names, not `@Suite` display names.
  - Commit only your paths: `git commit -m "<msg>" -- <paths>`. End messages with a blank line and `Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>`.
  - No push, PR, `scripts/install.sh`, app launch, `pkill` or `killall`. The lead installs and runs the live checks.

## Review Focus

1. **Stuck in drawing mode.** Focus moves away (a click on the island or the menu bar, a notification, another display) and Esc no longer reaches the marks window. Esc is a Carbon hotkey while not idle, and losing key or Island deactivating ends drawing. Pinned by `escapeIsHeldOnlyOutsideIdle`, `losingKeyEndsDrawing`, `theReopenedRingLosingKeyElsewhereEndsDrawing` and `openingTheRingFromDrawingIsNotLosingFocus` (Task 5), checked in O7 and O10.
2. **Ghost marks.** A mark that faded out, was undone or was cleared must be erased on screen and in the MP4. Any removal redraws the whole view. Pinned by `pruneSaysWhenItRemovedAMark` (Task 3) and `removalsAreReported` (Task 5), checked in L3, L4 and O5.
3. **Modified keys in the ring or while drawing.** ⌘C must not Clear, ⌥K must not toggle Keep; both go to Island's own menu, not to the app in front; C alone is Clear, not the editor's Crop. Pinned by `modifiedKeysPassThroughExceptUndo` and `ringKeysAreTheEditorsForItsToolsOnly` (Task 4).
4. **⌥D outside a recording.** It must type ∂ as always. Pinned by `markupIsOnlyBoundWhileRecording` (Task 2) and the re-registration on every live change (Task 9, log line checked in L2).
5. **Keep switched mid-fade, and ⌘Z after marks faded.** Keep off gives each mark a fresh 3 s hold; Keep on brings a fading mark back to full; ⌘Z never removes an invisible mark. Pinned by `turningKeepOffStartsEveryHoldAgain`, `turningKeepOnHoldsFadingMarks` and `undoRemovesTheNewestVisibleMarkOnly` (Task 3).

---

## Lanes

| Lane | Tasks | Depends on |
| --- | --- | --- |
| Core | T1, T3, T4, then T5 | T3 uses T1's `MarkGeometry.spotlightDim`; T5 needs T3 and T4 |
| Shortcut | T2, then T6 | none |
| Windows | T7, T8, then T9 | T7 needs T1, T5; T8 needs T4, T5; T9 needs all |

Subagent-driven execution runs T1 to T9 in order. Lanes may run at once: their files are disjoint.

### Task 1: Shared drag-to-shape (`MarkDrag`)

**Files:**
- Create: `Sources/IslandCore/Annotate/MarkDrag.swift`, `Tests/IslandCoreTests/MarkDragTests.swift`
- Modify: `Sources/Island/Features/Annotate/AnnotateCanvasView.swift` (`makeMark` at 336-362 and the size guard in `mouseUp` at 322-323), `Sources/Island/Features/Annotate/MarkRenderer.swift:112` (the 0.55 literal)

**Interfaces:**
- Produces:
  - `public enum MarkDrag { static func shape(tool: MarkTool, start: CGPoint, points: [CGPoint], end: CGPoint, shift: Bool, finished: Bool, arrowStyle: ArrowStyle) -> MarkShape?; static func keeps(tool: MarkTool, start: CGPoint, end: CGPoint) -> Bool }`
  - `extension MarkGeometry { public static let spotlightDim: CGFloat = 0.55 }` (in `MarkDrag.swift`).

- [ ] **Step 1: Write the failing tests** in `MarkDragTests` (`@Suite struct MarkDragTests`):
  - `aBoxDragDrawsTheToolsShape`: from (10,10) to (50,30), not shifted: `.rectangle` gives `.rectangle(CGRect(x: 10, y: 10, width: 40, height: 20), filled: false)`; `.filledRectangle` filled true; `.ellipse`, `.spotlight`, `.blur`, `.pixelate` the same rect; dragged from (50,30) to (10,10) gives the same rect.
  - `shiftSquaresBoxesAndSnapsLines`: `.rectangle` from (0,0) to (40,10) with shift is `CGRect(x: 0, y: 0, width: 40, height: 40)` (`MarkGeometry.squared`); `.arrow` with shift ends at `MarkGeometry.snapped45(from:to:)`; `.line` likewise.
  - `arrowsTakeTheirStyle`: `.straight` has `bend == nil`; `.curved` has `bend == MarkGeometry.defaultBend(start:end:)`.
  - `strokesSmoothOnlyWhenFinished`: `.pencil` with three points, finished false, is `.pencil(points)`; finished true is `.pencil(MarkGeometry.smoothed(points))`; with shift it is `.pencil([start, end])`; `.highlighter` likewise.
  - `toolsThatDoNotDragDrawNothing`: `.pointer`, `.text`, `.counter`, `.crop` give nil.
  - `aTinyDragIsDroppedExceptStrokes`: `keeps(.rectangle, (0,0), (1,1))` false, `(0,0), (2,0)` true; `keeps(.pencil, p, p)` and `keeps(.highlighter, p, p)` true.
  - `theSpotlightDimIsTheEditors`: `MarkGeometry.spotlightDim == 0.55`.
- [ ] **Step 2: Run** `heavy.sh swift test --filter MarkDragTests`. Expected: build fails, `MarkDrag` missing.
- [ ] **Step 3: Implement** `MarkDrag` by moving the body of the canvas's `makeMark` switch (and its `box` and `tip` helpers) into `shape`, with `arrowStyle` replacing `style.arrow`; `keeps` is the canvas's `hypot(...) >= 2 || pencil || highlighter`. In the canvas, `makeMark` becomes `MarkDrag.shape(...)` wrapped in `Mark(id:shape:color:width:)` from `model.style(for: tool)`, and `mouseUp` uses `MarkDrag.keeps`. `MarkRenderer` line 112 uses `MarkGeometry.spotlightDim`. No behaviour change in the editor.
- [ ] **Step 4: Run** `heavy.sh swift test --filter MarkDragTests`, then `--filter MarkGeometryTests` and `--filter MarkModelTests`, then `heavy.sh swift build`. Expected: all pass, clean build.
- [ ] **Step 5: Commit** `refactor(annotate): share the drag-to-shape code`.

### Task 2: The ⌥D shortcut and its preferences

**Files:**
- Modify: `Sources/IslandCore/Capture/CaptureShortcut.swift`, `Sources/IslandCore/Settings/PrefKey.swift`, `Sources/IslandCore/Settings/SettingsPage.swift` (placement switch, lines 146-152), `Sources/Island/App/Prefs.swift` (defaults), `Sources/Island/Features/Capture/CaptureFeature.swift` (`applyShortcuts` at 272-277 and `perform` at 279-288 only)
- Test: `Tests/IslandCoreTests/CaptureTests.swift`, `Tests/IslandCoreTests/SettingsPagesTests.swift`, `Tests/IslandCoreTests/RecordingTests.swift:101-111`

**Every `CaptureAction` site** (grep of `Sources`, 2026-12-21). Exhaustive switches the compiler will flag, each needing a `.markup` case: `CaptureShortcut.swift:9` (`title`), `CaptureShortcut.swift:20` (`tourText`), `CaptureShortcut.swift:85` (`defaultFor`), `PrefKey.swift:174` (`captureShortcut(for:)`), `CaptureFeature.swift:281` (`perform`). Sites that iterate `allCases` and pick `.markup` up with no edit: `CaptureShortcut.swift` (`CaptureShortcutGuide.rows`, `CaptureShortcutNotice.announce`), `CaptureSettings.swift:44` (the Shortcuts rows), `HotkeyCenter.swift:45` and `:48` (registration, ids are index + 1), `CaptureFeature.swift:78` (bindings from prefs) and `:253` (initial defaults), `OnboardingView.swift:322` (the tour card).

**Interfaces:**
- Produces:
  - `CaptureAction.markup`, appended after `.record` (so existing Carbon hotkey ids do not move).
  - `CaptureAction.isRecordingOnly: Bool` (true for `.markup` only).
  - `CaptureShortcut.active(_ bindings: [CaptureAction: CaptureShortcut], recording: Bool) -> [CaptureAction: CaptureShortcut]` (static): drops recording-only actions when `recording` is false.
  - `PrefKey.captureShortcutMarkup = "capture.shortcut.markup"`, `.captureMarkupTool = "capture.markup.tool"`, `.captureMarkupColor = "capture.markup.color"`, `.captureMarkupKeep = "capture.markup.keep"`; `PrefKey.captureShortcut(for: .markup) == .captureShortcutMarkup`.

- [ ] **Step 1: Write the failing tests.**
  - `CaptureShortcutTests.theDefaultsAreOptionShiftThreeToSix`: the display list becomes `["⌥⇧3", "⌥⇧4", "⌥⇧5", "⌥⇧6", "⌥⇧7", "⌥D"]`.
  - New `CaptureShortcutTests.liveMarkupIsOptionD`: `defaultFor(.markup) == CaptureShortcut(keyCode: 0x02, modifiers: CaptureShortcut.option)`, `.stored == "2:2048"`, `.display == "⌥D"`, `CaptureAction.markup.title == "Live markup"`, `.tourText == "Draw on the screen while recording"`.
  - New `CaptureShortcutTests.markupIsOnlyBoundWhileRecording`: with every action at its default, `active(bindings, recording: false)` has no `.markup` and equals `bindings` without it; `recording: true` equals `bindings`; `CaptureAction.allCases.filter(\.isRecordingOnly) == [.markup]`; a `.markup` bound to `CaptureShortcut.bothCommand` is dropped the same way.
  - `CaptureStressTests.theTourListsTheCurrentShortcuts`: keys become `["⌥⇧3", "⌃⇧4", "⌥⇧5", "Off", "⌥⇧7", "⌥D"]`, actions gain `.markup`.
  - `RecordingTests.theRecordShortcutIsOptionShift7`: `#expect(CaptureAction.allCases.last == .record)` becomes `#expect(Array(CaptureAction.allCases.suffix(2)) == [.record, .markup])`.
  - `SettingsPagesTests`: `eachCaptureActionHasItsShortcutKey` gains `.captureShortcutMarkup`; the `.capture` control set gains `.captureShortcutMarkup`; `storedStateHasNoControl` gains `.captureMarkupTool, .captureMarkupColor, .captureMarkupKeep`.
- [ ] **Step 2: Run** `heavy.sh swift test --filter CaptureShortcutTests`. Expected: build fails on `.markup`.
- [ ] **Step 3: Implement** the Interfaces and the five switch cases. Comment `.markup` citing the spec ("Isaac 2026-12-21"). `Prefs.registerDefaults` adds `.captureShortcutMarkup: CaptureShortcut.defaultFor(.markup).stored, .captureMarkupTool: "arrow", .captureMarkupColor: 0, .captureMarkupKeep: false`. In `CaptureFeature`: `applyShortcuts` registers and announces `CaptureShortcut.active(shortcuts, recording: recording.isRecording)` and logs `Logger(subsystem: "com.4thstreet.island", category: "capture").info("capture.shortcuts markup=\(active[.markup] != nil, privacy: .public)")`; `perform` gains `case .markup: break` (Task 9 replaces it).
- [ ] **Step 4: Run** `heavy.sh swift test --filter CaptureShortcutTests`, `--filter CaptureStressTests`, `--filter RecordingTests`, `--filter SettingsPagesTests`, then `heavy.sh swift build`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(capture): live markup shortcut, bound only while recording`.

### Task 3: `LiveMarks`, the fading marks

**Files:**
- Create: `Sources/IslandCore/Capture/LiveMarks.swift`, `Tests/IslandCoreTests/LiveMarksTests.swift`

**Interfaces:**
- Produces `public struct LiveMarks: Equatable, Sendable`:
  - `static let hold: TimeInterval = 3`, `static let fade: TimeInterval = 0.6`.
  - `struct Entry: Equatable, Sendable { var mark: Mark; var finishedAt: Date }`; `struct Visible: Equatable, Sendable { var mark: Mark; var opacity: Double }`; `struct SpotlightDim: Equatable, Sendable { var opacity: Double; var holes: [CGRect] }`.
  - `init(keep: Bool = false)`; `private(set) var keep: Bool`; `private(set) var entries: [Entry]`.
  - `mutating func add(_ mark: Mark, finishedAt: Date)`, `mutating func setKeep(_ keep: Bool, now: Date)`, `@discardableResult mutating func clear() -> Bool`, `@discardableResult mutating func prune(at now: Date) -> Bool`, `@discardableResult mutating func undo(at now: Date) -> Bool` (each removal returns whether anything was removed).
  - `func visible(at now: Date, drawing: Mark? = nil) -> [Visible]` (creation order, the drawing mark last at 1), `func isFading(at now: Date) -> Bool`, `func nextFadeStart(after now: Date) -> Date?`.
  - `static func spotlightDim(_ visible: [Visible]) -> SpotlightDim`.

- [ ] **Step 1: Write the failing tests** (`@Suite struct LiveMarksTests`, `t0 = Date(timeIntervalSinceReferenceDate: 1_000)`, marks made with `Mark(shape: .rectangle(...), color: .red, width: .medium)`; every opacity compared within 1e-9):
  - `aMarkHoldsThreeSecondsThenFadesOverPointSix`: added at t0; opacity at t0, t0+2.99, t0+3 is 1; at t0+3.3 is 0.5; at t0+3.6 and t0+10 it is absent from `visible`.
  - `theMarkBeingDrawnIsAlwaysFull`: `visible(at: t0+100, drawing: m).last == Visible(mark: m, opacity: 1)`.
  - `keptMarksStayFull`: `LiveMarks(keep: true)`, added at t0; opacity 1 at t0+100; `isFading` false; `nextFadeStart` nil.
  - `turningKeepOffStartsEveryHoldAgain`: keep on, added at t0, `setKeep(false, now: t0+50)`; opacity 1 at t0+52, 0.5 at t0+53.3.
  - `turningKeepOnHoldsFadingMarks`: added at t0, `setKeep(true, now: t0+3.3)`; opacity 1 at t0+3.3 and t0+60.
  - `undoRemovesTheNewestVisibleMarkOnly`: A at t0, B at t0+1; `undo(at: t0+2)` true and only A remains; A and B at t0, `undo(at: t0+5)` false and `entries` unchanged.
  - `clearRemovesEverything`: two marks, `clear()` true, `visible(at: t0)` empty, `clear()` again false.
  - `pruneSaysWhenItRemovedAMark`: added at t0, `prune(at: t0+3.59)` false and the entry stays; `prune(at: t0+3.6)` true and `entries` is empty; `prune(at: t0+4)` false.
  - `fadingIsOnlyThePointSixSeconds`: `isFading` false at t0+2.9, true at t0+3 and t0+3.5, false at t0+3.6.
  - `theNextFadeStartIsTheEarliestHoldEnd`: A at t0, B at t0+1; `nextFadeStart(after: t0+0.5) == t0+3`; after t0+3.2 it is t0+4; after t0+5 nil.
  - `spotlightsFadeAsOneLayer`: two spotlights at opacity 1 and 0.5 plus a rectangle give `opacity == 1` and both rects as holes; only the 0.5 spotlight gives `opacity == 0.5` and its rect; no spotlight gives `opacity == 0` and no holes.
- [ ] **Step 2: Run** `heavy.sh swift test --filter LiveMarksTests`. Expected: build fails.
- [ ] **Step 3: Implement.** Opacity of an entry at `now`: 1 when `keep`; else with `age = now - finishedAt`, 1 below `hold`, `1 - (age - hold) / fade` below `hold + fade`, else 0 (not visible). `setKeep(false, now:)` sets every `finishedAt` to `now`; `setKeep(true, now:)` first prunes at `now`. `undo` removes the last entry whose opacity at `now` is over 0. `spotlightDim`: opacity is the largest visible spotlight opacity, holes are every visible spotlight's rect (all spotlights share one dim layer, as in the editor).
- [ ] **Step 4: Run** `heavy.sh swift test --filter LiveMarksTests`. Expected: pass.
- [ ] **Step 5: Commit** `feat(capture): fading live marks`.

### Task 4: `MarkupRing`, items, keys and layout

**Files:**
- Create: `Sources/IslandCore/Capture/MarkupRing.swift`, `Tests/IslandCoreTests/MarkupRingTests.swift`

**Interfaces:**
- Produces:
  - `public enum MarkupRingItem: Hashable, Sendable { case tool(MarkTool), color(Int), keep, clear }` with `var key: Character` and `var title: String` (tools use `MarkTool.title`; colours "Red", "Yellow", "Green", "Blue"; "Keep"; "Clear").
  - `public enum LiveMarkupKey: Equatable, Sendable { case choose(MarkupRingItem), escape, undo, ignore, passThrough }`.
  - `public enum MarkupRing` with `static let tools: [MarkTool] = [.pencil, .highlighter, .arrow, .rectangle, .ellipse, .spotlight]`, `static let colors: [MarkColor]`, `static let items: [MarkupRingItem]` (the 12, in Global Constraints order), `static let buttonSize: CGFloat = 44`, `static let gap: CGFloat = 6`, `static let minimumRadius: CGFloat = 70`, `static var radius: CGFloat`, `static var extent: CGFloat` (`radius + buttonSize / 2`), `static func offset(of index: Int) -> CGVector` (AppKit, y up, clockwise from the top), `static func center(pointer: CGPoint, visibleFrame: CGRect) -> CGPoint`, `static func item(forKey: Character) -> MarkupRingItem?`, `static func keyAction(characters: String, isEscape: Bool, command: Bool, control: Bool, option: Bool, shift: Bool, ringOpen: Bool) -> LiveMarkupKey` (`characters` is `charactersIgnoringModifiers`).

- [ ] **Step 1: Write the failing tests** (`@Suite struct MarkupRingTests`):
  - `theRingHoldsTheSpecsTwelveItems`: `items == [.tool(.pencil), .tool(.highlighter), .tool(.arrow), .tool(.rectangle), .tool(.ellipse), .tool(.spotlight), .color(0), .color(1), .color(2), .color(3), .keep, .clear]`; `colors == [MarkColor.palette[0], MarkColor.palette[2], MarkColor.palette[3], MarkColor.palette[4]]`; titles `["Pencil", "Highlighter", "Arrow", "Rectangle", "Ellipse", "Spotlight", "Red", "Yellow", "Green", "Blue", "Keep", "Clear"]`, none containing U+2014 or U+2013.
  - `ringKeysAreTheEditorsForItsToolsOnly`: "p", "h", "a", "r", "o", "s" (and "P") map to the six tools; "1" to "4" to `.color(0)` to `.color(3)`; "k" `.keep`; "c" `.clear`; "b", "t", "n", "x", "v", "f", "l", "5", "0" nil; every item's `key` maps back to itself.
  - `modifiedKeysPassThroughExceptUndo`: ring open, "c" with command is `.passThrough` (⌘C), "q" with command `.passThrough` (⌘Q), "k" with option `.passThrough`, "c" with control `.passThrough`; "z" with command is `.undo` (ring open and closed); "z" with command and shift `.passThrough` (redo); "z" with command and option `.passThrough`; Esc with no modifier `.escape`, Esc with command `.passThrough`.
  - `unmodifiedKeysChooseOnlyWhileTheRingIsOpen`: ring open, "c" is `.choose(.clear)`, "2" `.choose(.color(1))`, "b" `.ignore`; ring closed (drawing), "p" `.ignore`, "c" `.ignore`.
  - `twelveButtonsFitWithTheirGaps`: `radius == 97`; `extent == 119`; neighbouring `offset`s are at least 50 apart (including 11 to 0).
  - `theFirstButtonIsAtTheTopAndTheyRunClockwise`: `offset(of: 0)` is (0, 97), `offset(of: 3)` is (97, 0), `offset(of: 6)` is (0, -97), `offset(of: 9)` is (-97, 0), each within 1e-9.
  - `theRingOpensAtThePointer`: visible (0, 0, 1440, 875), pointer (700, 400) gives (700, 400).
  - `theRingShiftsInwardNearAnEdge`: pointer (10, 870) gives (119, 756); pointer (1435, 5) gives (1321, 119).
  - `theRingOpensAtTheNearestPointOfTheRecordedDisplay`: pointer (-500, 400) (another display) gives (119, 400); visible frame (2560, -200, 1920, 1055), pointer (100, 100) gives (2679, 100).
  - `aFrameTooSmallCentresTheRing`: visible (0, 0, 200, 900), pointer (10, 10) gives (100, 119).
- [ ] **Step 2: Run** `heavy.sh swift test --filter MarkupRingTests`. Expected: build fails.
- [ ] **Step 3: Implement.** `radius = max(minimumRadius, ceil((buttonSize + gap) / (2 * sin(.pi / CGFloat(items.count)))))`. `offset(of: i)` uses angle `π/2 - 2π i / count`. `center` clamps each axis to `[min + extent, max - extent]`, using the frame's mid on an axis shorter than `2 * extent`. `item(forKey:)` lowercases, checks digits and k, c first, then only `tools` by `MarkTool.key` (never `MarkTool.forKey`, which maps c to Crop). `keyAction` order: Esc (`.escape` unmodified, else `.passThrough`); "z" with command alone `.undo`; any command, control or option `.passThrough`; ring open and `item(forKey:)` found `.choose`; else `.ignore`.
- [ ] **Step 4: Run** `heavy.sh swift test --filter MarkupRingTests`. Expected: pass.
- [ ] **Step 5: Commit** `feat(capture): markup ring layout and keys`.

### Task 5: `LiveMarkupSession`, the modes

**Files:**
- Create: `Sources/IslandCore/Capture/LiveMarkup.swift`, `Tests/IslandCoreTests/LiveMarkupSessionTests.swift`

**Interfaces:**
- Consumes: `LiveMarks` (T3), `MarkupRing`, `MarkupRingItem` (T4).
- Produces:
  - `public enum LiveMarkupMode: Equatable, Sendable { case idle, ring(returnsToDrawing: Bool), drawing }` with `var capturesPointer: Bool` (`.drawing` and `.ring(returnsToDrawing: true)`), `var ringIsOpen: Bool`, `var holdsEscape: Bool` (every mode but `.idle`).
  - `public struct LiveMarkupSession: Equatable, Sendable`: `private(set) var mode: LiveMarkupMode`, `tool: MarkTool`, `colorIndex: Int`, `marks: LiveMarks`; `var color: MarkColor`; `var keep: Bool`.
  - `init(storedTool: String, colorIndex: Int, keep: Bool)`; `mutating func shortcut()`, `closeRing()`, `escape()`, `marksLostKey()`, `ringLostKey(toMarks: Bool)`, `choose(_ item: MarkupRingItem, now: Date)`, `@discardableResult finishMark(_ shape: MarkShape, id: UUID, now: Date) -> Bool`, `add(_ mark: Mark, now: Date)`, `@discardableResult undo(now: Date) -> Bool`, `@discardableResult prune(at now: Date) -> Bool`. `choose(.clear)`, `undo` and `prune` report removals so the view can erase.

- [ ] **Step 1: Write the failing tests** (`@Suite struct LiveMarkupSessionTests`):
  - `itRemembersTheLastToolColourAndKeep`: `init(storedTool: "ellipse", colorIndex: 2, keep: true)` has tool `.ellipse`, colour `MarkupRing.colors[2]`, `keep` true, mode `.idle`; `storedTool: "crop"`, `""` or `"text"` gives `.arrow`; `colorIndex: 7` or `-1` gives 0.
  - `theShortcutOpensAndClosesTheRing`: idle, `shortcut()` gives `.ring(returnsToDrawing: false)`, `shortcut()` gives `.idle`.
  - `escapeClosesTheRingWithoutChoosing`: ring from idle, `escape()` gives `.idle`, tool unchanged.
  - `choosingAToolStartsDrawing`: ring open, `choose(.tool(.rectangle))` gives `.drawing` and tool `.rectangle`.
  - `coloursAndKeepLeaveTheRingOpen`: ring open, `choose(.color(3))` keeps `.ring(returnsToDrawing: false)` and `colorIndex == 3`; `choose(.keep)` toggles `keep`, ring still open.
  - `clearEmptiesTheMarksAndClosesTheRing`: drawing with one mark, `shortcut()`, `choose(.clear)` gives `.drawing` and no visible marks; from idle it gives `.idle`.
  - `theShortcutWhileDrawingReopensTheRingWithoutEndingDrawing`: drawing, `shortcut()` gives `.ring(returnsToDrawing: true)` with `capturesPointer` true; `shortcut()` again gives `.drawing`; `closeRing()` likewise.
  - `escapeFromTheReopenedRingEndsDrawing`: drawing, `shortcut()`, `escape()` gives `.idle` ("the shortcut then Esc").
  - `escapeEndsDrawing`: drawing, `escape()` gives `.idle`, `capturesPointer` false.
  - `closingTheRingWhenItIsNotOpenDoesNothing`: drawing, `closeRing()` stays `.drawing`; idle stays `.idle`.
  - `escapeIsHeldOnlyOutsideIdle`: `holdsEscape` false for `.idle`, true for `.ring(returnsToDrawing: false)`, `.ring(returnsToDrawing: true)` and `.drawing`.
  - `losingKeyEndsDrawing`: drawing, `marksLostKey()` gives `.idle`.
  - `openingTheRingFromDrawingIsNotLosingFocus`: drawing, `shortcut()`, then `marksLostKey()` (the ring took key) stays `.ring(returnsToDrawing: true)`.
  - `theReopenedRingLosingKeyToTheMarksReturnsToDrawing`: drawing, `shortcut()`, `ringLostKey(toMarks: true)` gives `.drawing`.
  - `theReopenedRingLosingKeyElsewhereEndsDrawing`: drawing, `shortcut()`, `ringLostKey(toMarks: false)` gives `.idle`; ring from idle, `ringLostKey(toMarks: false)` gives `.idle`.
  - `lateKeyLossDoesNothing`: drawing, `ringLostKey(toMarks: false)` stays `.drawing` (the ring already closed); idle, `marksLostKey()` stays `.idle`.
  - `aFinishedMarkUsesTheToolsColourAtMediumWidth`: drawing with colour 1, `finishMark(.ellipse(r), id: id, now: t0)` returns true and the visible mark is `Mark(id: id, shape: .ellipse(r), color: MarkupRing.colors[1], width: .medium)`.
  - `aMarkFinishedAfterDrawingEndedIsDropped`: idle, `finishMark` returns false and adds nothing; `.ring(returnsToDrawing: true)` also returns false; `add(_:now:)` adds regardless of mode.
  - `undoWorksFromTheRingAndWhileDrawing`: two marks, ring open, `undo(now:)` true, one left, mode unchanged.
  - `removalsAreReported`: `prune(at:)` true only when a mark faded out; `undo` false with nothing visible.
- [ ] **Step 2: Run** `heavy.sh swift test --filter LiveMarkupSessionTests`. Expected: build fails.
- [ ] **Step 3: Implement** the transitions the tests fix. `choose(.tool)` sets `.drawing` from any mode; `.color` and `.keep` never change the mode (`.keep` calls `marks.setKeep(!keep, now:)`); `.clear` clears and, when the ring is open, closes it to what it returns to. `shortcut()` and `closeRing()` on `.ring(r)` go to `r ? .drawing : .idle`. `marksLostKey()` acts only on `.drawing`; `ringLostKey(toMarks:)` only on `.ring(r)`: `r && toMarks ? .drawing : .idle`. `finishMark` accepts only in `.drawing`.
- [ ] **Step 4: Run** `heavy.sh swift test --filter LiveMarkupSessionTests`, then `--filter LiveMarksTests` and `--filter MarkupRingTests`. Expected: pass.
- [ ] **Step 5: Commit** `feat(capture): live markup modes`.

### Task 6: Recording hooks (live, filter refresh)

**Files:**
- Modify: `Sources/Island/Features/Capture/CaptureRecording.swift`, `Sources/Island/Features/Capture/ScreenRecorder.swift` (filter refreshes run one after another)

**Interfaces:**
- Produces:
  - `RecordingFlow.onLiveChanged: ((display: CaptureDisplay, rect: CGRect?)?) -> Void`: the recorded display and area when the phase enters `.recording`, nil when it leaves it, by any path.
  - `RecordingFlow.marksShown()`: calls `recorder.refreshFilter()` now and once more 0.5 s later (in case `SCShareableContent` has not seen the new window yet).

- [ ] **Step 1: Implement.** No new IslandCore property: the existing `RecordingFlow.isRecording` (CaptureRecording.swift:47) is the live test. Give `machine` a `didSet` that compares `if case .recording = oldValue.phase` with `isRecording` and, when they differ, calls `onLiveChanged(isRecording ? target : nil)`. This one hook covers stop, discard, a stream failure (the menu bar stop control, a display going away) and quit. Comment it with the spec's anti-goal ("never leave Isaac stuck in drawing mode", 2026-12-21). The second `refreshFilter` is a `DispatchQueue.main.asyncAfter(deadline: .now() + 0.5)` that `refreshFilter`'s own `isRecording` guard makes harmless after a stop.
- [ ] **Step 2: Run** `heavy.sh swift build`, then `heavy.sh swift test --filter RecordingTests`. Expected: clean, pass. (The hook is checked live in L2 and L5.)
- [ ] **Step 3: Commit** `feat(capture): recording tells when it goes live`.

### Task 7: The marks window (recorded)

**Files:**
- Create: `Sources/Island/Features/Capture/LiveMarksView.swift`

**Interfaces:**
- Consumes: `MarkDrag` (T1), `LiveMarkupSession`, `LiveMarks`, `MarkupRing.keyAction` (T3 to T5), `MarkRenderer.drawMark`, `MarkGeometry.redrawBounds`, `.redrawsEverything`, `.spotlightDim`.
- Produces:
  - `@MainActor protocol LiveMarksSource: AnyObject { var session: LiveMarkupSession { get }; func finishMark(_ shape: MarkShape, id: UUID); func pruneMarks(at now: Date) -> Bool; func closeRing(); func escape(); func undo(); func marksLostKey() }`.
  - `final class LiveMarksWindow: NSPanel` with `init(screen: NSScreen)` (frame `screen.frame`; level, identifier, style and behaviour as in Global Constraints; `ignoresMouseEvents = true`) and `let marksView: LiveMarksView`. `resignKey()` calls `source.marksLostKey()`.
  - `final class LiveMarksView: NSView` (flipped, so points are the display's local points, y down, as `Mark` expects) with `weak var source: LiveMarksSource?`, `var capturesPointer: Bool`, `func refresh(removed: Bool)`, `func tearDown()`.

- [ ] **Step 1: Implement drawing.** `draw(_:)` asks `source.session.marks.visible(at: Date(), drawing: inProgress)`. The spotlight dim first, as one layer at full strength whose opacity is applied to the whole layer, so the hole stays clear while it fades; then every other mark in order, each in its own transparency layer so `drawMark`'s own alpha (the highlighter's 0.4) cannot override the fade. Every layer sits inside `saveGState` and `restoreGState`, so the `destinationOut` blend never reaches a later mark:
  ```swift
  let dim = LiveMarks.spotlightDim(visible)
  if dim.opacity > 0 {
      context.saveGState(); context.setAlpha(dim.opacity)
      context.beginTransparencyLayer(auxiliaryInfo: nil)
      context.setFillColor(CGColor(gray: 0, alpha: MarkGeometry.spotlightDim)); context.fill(bounds)
      context.setBlendMode(.destinationOut); context.setFillColor(CGColor(gray: 0, alpha: 1))
      for hole in dim.holes { context.fill(hole) }
      context.endTransparencyLayer(); context.restoreGState()
  }
  for item in visible where !item.mark.shape.drawsUnderMarks {
      context.saveGState(); context.setAlpha(item.opacity)
      context.beginTransparencyLayer(auxiliaryInfo: nil)
      MarkRenderer.drawMark(item.mark, in: context)
      context.endTransparencyLayer(); context.restoreGState()
  }
  ```
- [ ] **Step 2: Implement the pointer.** While `capturesPointer`: the window takes the mouse (`ignoresMouseEvents = false`), a cursor rect for the bounds sets `NSCursor.crosshair`, `acceptsFirstMouse` is true. `mouseDown` while `source.session.mode.ringIsOpen` calls `source.closeRing()` and returns: the click that closes a reopened ring never starts a mark. Otherwise `mouseDown` starts a drag (new `UUID`, start point, points); `mouseDragged` rebuilds the in-progress `Mark` with `MarkDrag.shape(tool: session.tool, ..., finished: false, arrowStyle: .straight)` in `session.color` at `.medium`; `mouseUp` calls `source.finishMark(shape, id:)` when `MarkDrag.keeps` (shape built with `finished: true`). Each drag event redraws the old and new mark's `redrawBounds` grown by 8 pt (`insetBy(dx: -8, dy: -8)`), or everything for a spotlight. When `capturesPointer` turns false mid-drag, the drag is dropped and the view redraws everything.
- [ ] **Step 3: Implement keys** through `MarkupRing.keyAction(..., mode: session.mode)` (it took `ringOpen:` until 2026-12-28): `.choose` calls `source.choose`, so the ring's keys work while drawing, `.escape` calls `source.escape()`, `.undo` calls `source.undo()`, `.passThrough` goes to `super` (in `keyDown`) or returns false (in `performKeyEquivalent`), `.ignore` returns with nothing done. Esc normally arrives as the Carbon hotkey (Task 9); this path covers a failed registration.
- [ ] **Step 4: Implement the frame clock and erasing.** A display link from `displayLink(target:selector:)` (macOS 14+) added to `.main` in `.common`, paused unless marks are fading. Each frame and each `refresh(removed:)`: call `source.pruneMarks(at: now)`; if it removed anything, or `removed` is true (undo, Clear), or any visible mark is a spotlight, set `needsDisplay = true` for the whole view; else redraw the union of the visible marks' `redrawBounds` grown by 8 pt. Then if `session.marks.isFading(at: now)` keep the link running, else pause it and schedule a one shot `Timer` at `nextFadeStart(after: now)` that calls `refresh(removed: false)`. Idle with no marks or with Keep on: no link, no timer. `tearDown()` invalidates both.
- [ ] **Step 5: Run** `heavy.sh swift build`. Expected: clean (nothing uses the window yet).
- [ ] **Step 6: Commit** `feat(capture): recorded live marks window`.

### Task 8: The ring window (not recorded)

**Files:**
- Create: `Sources/Island/Features/Capture/MarkupRingView.swift`

**Interfaces:**
- Consumes: `MarkupRing`, `MarkupRingItem`, `MarkupRing.keyAction` (T4), `LiveMarkupSession` (T5), `IslandMotion.peekOpen`, `.peekClose`, `SpringSpec.animation`.
- Produces `final class MarkupRingWindow: NSPanel`:
  - `init()`: square side `2 * MarkupRing.extent + 16`; level `.popUpMenu`, `sharingType = .none`, no identifier, style and behaviour as in Global Constraints.
  - `func show(center: CGPoint, session: LiveMarkupSession)` (AppKit global point from `MarkupRing.center`), `func update(_ session: LiveMarkupSession)`, `func dismiss()`.
  - `var onChoose: (MarkupRingItem) -> Void`, `var onEscape: () -> Void`, `var onUndo: () -> Void`, `var onLostKey: () -> Void`.

- [ ] **Step 1: Implement the view** as SwiftUI in an `NSHostingView`: one round 44 pt button per `MarkupRing.items[i]` at `MarkupRing.offset(of: i)` from the centre (flip y for SwiftUI). Tools show `MarkTool.symbol`; colours a filled circle of the colour; Keep `pin.fill` when on and `pin` when off; Clear `trash`. The current tool and colour carry a selection ring. `.help("\(title) (\(key uppercased))")` and an accessibility label of the title. Opening scales from 0.6 with opacity under `IslandMotion.peekOpen.animation`; closing under `peekClose`, then `orderOut` (Reduce Motion comes through `SpringSpec.animation`).
- [ ] **Step 2: Guard the close.** A `generation` counter goes up on every `show` and `dismiss`; the close animation's completion calls `orderOut` only if the counter still has the value `dismiss` set. A ring reopened during the close animation stays on screen.
- [ ] **Step 3: Implement input.** `show` makes the panel key with `makeKeyAndOrderFront` (a non-activating panel takes the keyboard without activating Island). A button click calls `onChoose`. While shown, a local key monitor for events whose `window === self` goes through `MarkupRing.keyAction(..., mode: .ring(returnsToDrawing: false))`: `.choose` calls `onChoose`, `.escape` `onEscape`, `.undo` `onUndo`, `.ignore` returns nil, `.passThrough` returns the event untouched. `resignKey()` calls `onLostKey`. `dismiss()` removes the monitor.
- [ ] **Step 4: Run** `heavy.sh swift build`. Expected: clean.
- [ ] **Step 5: Commit** `feat(capture): markup ring window`.

### Task 9: `LiveMarkupController`, Esc hotkey, wiring, debug route, changelog

**Files:**
- Create: `Sources/Island/Features/Capture/LiveMarkup.swift`
- Modify: `Sources/Island/Features/Capture/HotkeyCenter.swift` (an Esc registration beside the action ones), `Sources/Island/Features/Capture/CaptureFeature.swift` (init wiring, `perform`), `Sources/Island/App/DebugRouter.swift` (a `markup` query beside `record`), `CHANGELOG.md`

**Interfaces:**
- Consumes: everything above; `CaptureFeature.screen(for:)`, `CaptureOverlayController.frontmostOtherApp()`, `CaptureGeometry.localRect(_:on:)`.
- Produces:
  - `HotkeyCenter.setEscape(_ handler: (() -> Void)?) -> Bool`: registers keyCode 53 with no modifiers under its own `EventHotKeyID` (id `0xE5C0`, outside the action range) and a separate `EventHotKeyRef` that `register(_:)` never touches; nil unregisters. `fire` sends that id to the handler. Returns false if Carbon refuses.
  - `@MainActor final class LiveMarkupController: LiveMarksSource` with `var onMarksShown: () -> Void`, `var holdEscape: ((() -> Void)?) -> Void`, `func start(on display: CaptureDisplay, area: CGRect?)`, `func stop()`, `func shortcut()`, `func debug(_ command: String)`.

- [ ] **Step 1: Implement `HotkeyCenter.setEscape`** as above, with a comment citing the stuck-drawing anti-goal (2026-12-21).
- [ ] **Step 2: Implement the controller.** `start`: look up the screen with `CaptureFeature.screen(for: display.id)`; if it is nil (the display was unplugged), log `markup.noScreen` and stay off (`shortcut()` does nothing). Else: session from `Prefs.string(.captureMarkupTool)`, `Prefs.int(.captureMarkupColor)`, `Prefs.bool(.captureMarkupKeep)`; a `LiveMarksWindow` on that screen, `orderFrontRegardless()`, then `onMarksShown()`. Keep the area (`CaptureGeometry.localRect(area, on: display)`, or the whole display) for `debug`. Every session change goes through one `apply(from old: LiveMarkupSession, removed: Bool)`:
  - `capturesPointer` changed: set `marksView.capturesPointer`.
  - `holdsEscape` changed: `holdEscape(holds ? { [weak self] in self?.escape() } : nil)`.
  - ring opened: `MarkupRingWindow.show(center: MarkupRing.center(pointer: NSEvent.mouseLocation, visibleFrame: screen.visibleFrame), ...)`; closed: `dismiss()`; still open: `update`. Drawing (ring closed): `marksWindow.makeKeyAndOrderFront(nil)`.
  - focus: never `NSApp.activate()`. Leaving `.idle`, remember `previousApp = CaptureOverlayController.frontmostOtherApp()`. Back to `.idle`: if Island took focus (`NSApp.isActive`, or `NSApp.keyWindow` is the marks or ring window), `previousApp?.activate()`; then clear `previousApp`.
  - tool, colour or Keep changed: write the three prefs.
  - `marksView.refresh(removed:)`; log `markup.mode \(name, privacy: .public)` (category "record").
  
  Focus loss: the ring's `onLostKey` runs on the next main loop turn (`DispatchQueue.main.async`, so a click on the marks view has been handled) and calls `session.ringLostKey(toMarks: marksWindow.isKeyWindow)`; the marks window's `resignKey` calls `session.marksLostKey()`; `NSApplication.didResignActiveNotification` calls `session.escape()`. A screen parameters change while started: `session.escape()` and reframe the marks window to the screen's frame, or `stop()` if the screen is gone.

  `stop()`: tear down both windows (even mid-stroke or with the ring open), `holdEscape(nil)`, `NSCursor.arrow.set()`, give focus back as above. `debug`: `ring` is `shortcut()`, `keep` is `choose(.keep)`, `clear` is `choose(.clear)`, `close` is `escape()`, `sample` adds with `session.add(_:now:)` one mark per ring tool at fixed fractions of the recorded area (not the screen), in the ring colours, logged `markup.sample`.
- [ ] **Step 3: Wire `CaptureFeature`.** Own `let markup = LiveMarkupController()`. In `init`: `recording.onLiveChanged = { [weak self] live in if let live { self?.markup.start(on: live.display, area: live.rect) } else { self?.markup.stop() }; self?.applyShortcuts() }`, `markup.onMarksShown = { [weak self] in self?.recording.marksShown() }`, `markup.holdEscape = { [weak self] handler in _ = self?.hotkeys.setEscape(handler) }`. `perform`: `case .markup: if recording.isRecording { markup.shortcut() }`.
- [ ] **Step 4: Debug route.** In `DebugRouter`, beside `record`: `markup=ring|keep|clear|close|sample` calls `capture.markup.debug(_:)` (does nothing unless recording). Comment it like the neighbouring routes.
- [ ] **Step 5: Changelog.** Under `## Unreleased` in `CHANGELOG.md` (create the heading above `## 0.10.15 (2026-12-21)`), add: "- Live markup while recording. Press ⌥D during a screen recording to open a ring of tools at the pointer: pen, highlighter, arrow, rectangle, ellipse and spotlight, four colours, Keep and Clear. Marks show in the video and fade 3 seconds after you draw them, unless Keep is on. Esc stops drawing and ⌘Z removes the last mark. Change the shortcut in Settings, Capture."
- [ ] **Step 6: Run the full gate:** `heavy.sh swift test` and `heavy.sh swift build`. Expected: every test passes (report the count), clean build, and a search for U+2014 and U+2013 over the files this plan touched finds nothing.
- [ ] **Step 7: Commit** `feat(capture): live markup while recording`.

---

## Live checks (lead runs after `bash scripts/install.sh`)

The owner's pointer is never moved and no synthetic input is sent. **[Lead, owner idle]** checks use only `open -g "island://debug?..."` URLs, logs, files and window lists, and run only while the owner is away from the Mac. **[Owner's hands]** checks are for the owner. Logs: `/usr/bin/log show --last 5m --predicate 'subsystem == "com.4thstreet.island"'` (the zsh `log` builtin shadows it). MP4 frames: AVAssetImageGenerator in a scratch `swift` script, or ffmpeg if installed; the file name is in the `record.finished` line.

- [ ] L1 [Lead, owner idle] `Island --render-onboarding build/snaps/onboarding`: the shortcuts card lists six rows ending "⌥D Draw on the screen while recording" and still fits its page.
- [ ] L2 [Lead, owner idle] Not recording: the last `capture.shortcuts` line says `markup=false`. `record=toggle&x=200&y=200&w=1200&h=700` (area), after the countdown a `markup=true` line and two `record.filterUpdated` lines about 0.5 s apart; after the stop `markup=false` again.
- [ ] L3 [Lead, owner idle] Area recording: `markup=sample` about 2 s in (the marks land inside the recorded area), stop about 8 s in. Frames at sample + 1 s show all six marks; at sample + 3.3 s they are about half strength with the spotlight's rectangle still clear; at sample + 4 s none, and no trace is left where they were. A full screen recording (`record=toggle` with no rect) shows the same.
- [ ] L4 [Lead, owner idle] `markup=keep`, `markup=sample`: marks still full at sample + 8 s; `markup=clear`: gone in the next frames, fully erased. `defaults read com.4thstreet.island capture.markup.keep` is 1; a new recording with `markup=sample` keeps its marks. `markup=keep` again to turn it off.
- [ ] L5 [Lead, owner idle] During a recording `markup=ring`: a CGWindowList query shows the ring's window on screen at level 101 (it is hidden from all screen capture, so no screenshot can show it); MP4 frames at that time do not show it. The app in front is still frontmost (`lsappinfo front`), and Island is not active. Then `record=toggle` with the ring open: a CGWindowList query for Island's windows shows none at level 23 or 101, and a `markup.mode idle` line follows.
- [ ] O1 [Owner's hands] Not recording, ⌥D in a text field types ∂.
- [ ] O2 [Owner's hands] Recording (area, then full screen): ⌥D opens the ring at the pointer; near a screen corner it shifts inward; with the pointer on another display it opens at the nearest point of the recorded one. A full screen app in front stays in its Space.
- [ ] O3 [Owner's hands] Ring keys: P, H, A, R, O, S start drawing with that tool; 1 to 4 move the colour highlight and keep the ring open; K toggles Keep; C clears; ⌘C does not clear; Esc and ⌥D close it. The same keys while drawing with the ring closed switch at once and drawing goes on; pressed mid stroke they leave that stroke alone. Each shows a label beside the pointer for about a second ("Rectangle", "Green", "Keep on", "Cleared"), which is not in the video and goes at once on Esc.
- [ ] O4 [Owner's hands] Draw with each of the six tools: crosshair while drawing, clicks do not reach the app underneath, each mark fades 3 s after it is drawn. The highlighter is translucent and fades; the spotlight's rectangle stays clear as it fades.
- [ ] O5 [Owner's hands] ⌘Z removes the newest mark and it is erased at once; Esc ends drawing, clicks reach apps again, and typing goes to the app that was in front.
- [ ] O6 [Owner's hands] While drawing, ⌥D reopens the ring; ⌥D again goes back to drawing; ⌥D then Esc ends drawing. With the ring reopened, a click outside it closes the ring and draws nothing.
- [ ] O7 [Owner's hands] Stop while drawing, mid-stroke, three ways (⌥⇧7, the island's Stop, the menu bar stop control): both windows go, the pointer is normal, nothing is stuck.
- [ ] O8 [Owner's hands] A full screen app in its own Space: the ring and marks show over it.
- [ ] O9 [Owner's hands] Watch the MP4: it is as long as the recording was; marks and the crosshair are in it; the ring and the label are not; no faded, undone or cleared mark lingers.
- [ ] O10 [Owner's hands] While drawing, click the island, then a notification banner, then another display: drawing ends each time, or Esc still ends it.
- [ ] O11 [Owner's hands, then Lead] The length check, first of all: in a real recording of 10 s or more, draw within the first seconds, Esc, draw again, then stop. The MP4's length matches the time from `record.started` to the stop within half a second, and the last seconds are in it. This also covers the filter refreshes when drawing ends.
- [ ] **Rollback.** After the checks, if `feat/live-markup` is not merged, reinstall from `main` with `bash scripts/install.sh` run in the main checkout.
