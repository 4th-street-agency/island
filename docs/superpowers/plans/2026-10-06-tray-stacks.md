# Tray stacks and multi-select Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Screenshots taken within 2 minutes of each other show as one stack in the tray, and any set of tray items can be selected, copied, removed or dragged out together, with the panel staying open while a selection exists.

**Architecture:** Grouping (`TrayStacks`), selection rules (`TraySelection`) and the panel's `holdsOpen` rule live in IslandCore with tests. The app keeps the selection in `TrayFeature`, wires it to the panel and keys, and replaces the tray card's SwiftUI click, drag and menu with one AppKit view that can start a drag carrying many files.

**Tech Stack:** Swift 6.4 toolchain in Swift 5 language mode, SwiftPM, AppKit (`NSDraggingSession`) and SwiftUI, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-10-05-tray-stacks-design.md` (approved by Isaac 2026-10-06).

## Global Constraints

- Repo `~/Projects/Island`, branch `feat/tray-stacks`. `./scripts/install.sh` to build and install; `swift test` to test.
- A screenshot is a tray item of kind image whose name starts with "Island Capture" or that `ScreenshotFiles.isScreenshot(filename:)` accepts.
- Stack gap: 120 seconds between neighbours (newest to oldest); two or more screenshots make a stack. The card reads "N captures".
- Copy puts items on the pasteboard as separate items in display order: files and images as file URLs, links as URLs, text as strings.
- Drags that start in the tray never open the drop zone and are never re-added by the island's own drop targets (AirDrop in the panel still works).
- The panel holds open while the Tray tab has a selection; switching tabs or closing the panel clears the selection.
- No em or en dashes in user-facing text. Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`; `git config user.email` is `Isaac@4thstreetagency.com`. Merging only on Isaac's OK.

## Review Focus

1. A selected item leaves the tray (removed, or pushed out by the 60 item limit): it must leave the selection. Pinned in Task 2 (`itemsThatLeaveTheTrayLeaveTheSelection`).
2. Shift-click before anything was clicked: it must act as a plain click. Pinned in Task 2 (`shiftClickWithNoAnchorIsAPlainClick`).
3. Dragging a card that is only partly selected (a stack with some members selected): it drags that card's own items, not a confusing mix. Pinned in Task 2 (`aPartlySelectedCardDragsItsOwnItems`).
4. Done with the pointer already outside the panel: the panel must close, not stay stuck open. Pinned in Task 4 (verification step).
5. A tray drag dropped back onto the island: nothing is added twice. Pinned in Task 4 (`accept` guard, verification by Isaac's pass).

---

### Task 1: Stacks

**Files:**
- Create: `Sources/IslandCore/Files/TrayStacks.swift`
- Create: `Tests/IslandCoreTests/TrayStacksTests.swift`

**Interfaces:**
- Produces: `public enum TrayEntry: Equatable, Identifiable, Sendable { case single(TrayItem), stack([TrayItem]); var items: [TrayItem]; var id: UUID; var ids: [UUID] }`; `public enum TrayStacks { static let gap: TimeInterval = 120; static func isScreenshot(_: TrayItem) -> Bool; static func entries(_ items: [TrayItem]) -> [TrayEntry] }`.

- [ ] **Step 1: Write the failing tests**

```swift
import Foundation
import Testing
@testable import IslandCore

@Suite struct TrayStacksTests {
    let start = Date(timeIntervalSince1970: 1_791_200_000)

    /// Newest first, as the tray holds them: `ages` are seconds before `start`.
    func shots(_ ages: [TimeInterval], name: String = "Island Capture x.png") -> [TrayItem] {
        ages.map { TrayItem(kind: .image, name: name, storedPath: "a/b.png", addedAt: start - $0) }
    }

    @Test func screenshotsAreIslandCapturesAndMacOSScreenshots() {
        func item(_ name: String, _ kind: TrayItem.Kind = .image) -> TrayItem {
            TrayItem(kind: kind, name: name, addedAt: start)
        }
        #expect(TrayStacks.isScreenshot(item("Island Capture 2026-10-05 at 14.03.22.png")))
        #expect(TrayStacks.isScreenshot(item("Island Capture 2026-10-05 at 14.03.22 edited.png")))
        #expect(TrayStacks.isScreenshot(item("Screenshot 2026-10-05 at 14.03.22.png")))
        #expect(TrayStacks.isScreenshot(item("Screenshot 2026-10-05 at 14.03.22 edited.png")))
        #expect(!TrayStacks.isScreenshot(item("Image.png")))
        #expect(!TrayStacks.isScreenshot(item("Screenshot 2026-10-05 at 14.03.22.png", .file)))
    }

    @Test func screenshotsUpToTwoMinutesApartStack() {
        let items = shots([0, 120, 240])
        let entries = TrayStacks.entries(items)
        #expect(entries == [.stack(items)])
        #expect(entries[0].id == items[0].id)
    }

    @Test func aLongerGapStartsANewGroup() {
        let items = shots([0, 60, 181, 200])
        #expect(TrayStacks.entries(items) == [.stack(Array(items[0...1])), .stack(Array(items[2...3]))])
    }

    @Test func aLoneScreenshotIsASingleCard() {
        let items = shots([0, 500, 1000])
        #expect(TrayStacks.entries(items) == items.map { .single($0) })
    }

    @Test func anyOtherItemBreaksARun() {
        var items = shots([0, 30])
        let pdf = TrayItem(kind: .file, name: "invoice.pdf", storedPath: "c/invoice.pdf", addedAt: start - 40)
        items.append(pdf)
        items += shots([50, 60])
        #expect(TrayStacks.entries(items) == [.stack(Array(items[0...1])), .single(pdf), .stack(Array(items[3...4]))])
    }

    @Test func aLongChainOfCloseScreenshotsIsOneStack() {
        let items = shots((0..<10).map { TimeInterval($0) * 100 })
        #expect(TrayStacks.entries(items).count == 1)
        #expect(TrayStacks.entries(items)[0].items.count == 10)
    }

    @Test func otherImagesNeverStack() {
        let items = shots([0, 10], name: "Image.png")
        #expect(TrayStacks.entries(items) == items.map { .single($0) })
    }
}
```

- [ ] **Step 2: Run them to see them fail**

Run: `swift test --filter TrayStacksTests 2>&1 | grep -E "error" | head -2`
Expected: "cannot find 'TrayStacks' in scope".

- [ ] **Step 3: Write `TrayStacks.swift`**

```swift
import Foundation

/// One card in the tray: an item on its own, or a stack of screenshots (spec "Stacks").
public enum TrayEntry: Equatable, Identifiable, Sendable {
    case single(TrayItem)
    /// Two or more screenshots, newest first.
    case stack([TrayItem])

    public var items: [TrayItem] {
        switch self {
        case .single(let item): return [item]
        case .stack(let items): return items
        }
    }

    /// The newest item's id.
    public var id: UUID { items[0].id }
    public var ids: [UUID] { items.map(\.id) }
}

/// Groups the tray's screenshots into stacks. Nothing is stored: the grouping is worked out from the items each time.
public enum TrayStacks {
    /// Neighbours this close (seconds) belong to the same stack (Isaac 2026-10-05: 2 minutes).
    public static let gap: TimeInterval = 120

    /// Island's captures (and their edited copies) and macOS screenshots (and theirs).
    public static func isScreenshot(_ item: TrayItem) -> Bool {
        item.kind == .image && (item.name.hasPrefix("Island Capture") || ScreenshotFiles.isScreenshot(filename: item.name))
    }

    /// `items` in tray order, newest first. A screenshot joins the run before it when that one is a screenshot added no
    /// more than `gap` apart; any other item, or a longer gap, starts a new group.
    public static func entries(_ items: [TrayItem]) -> [TrayEntry] {
        var result: [TrayEntry] = []
        var run: [TrayItem] = []
        func flush() {
            if run.count >= 2 { result.append(.stack(run)) } else if let one = run.first { result.append(.single(one)) }
            run = []
        }
        for item in items {
            guard isScreenshot(item) else {
                flush()
                result.append(.single(item))
                continue
            }
            if let last = run.last, abs(last.addedAt.timeIntervalSince(item.addedAt)) <= gap {
                run.append(item)
            } else {
                flush()
                run = [item]
            }
        }
        flush()
        return result
    }
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `swift test --filter TrayStacksTests 2>&1 | grep -E "✘|Test run with"`
Expected: "Test run with 7 tests ... passed".

- [ ] **Step 5: Commit**

```bash
git add Sources/IslandCore/Files/TrayStacks.swift Tests/IslandCoreTests/TrayStacksTests.swift
git commit -m "feat(tray): group screenshots taken within 2 minutes into stacks

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

### Task 2: Selection

**Files:**
- Create: `Sources/IslandCore/Files/TraySelection.swift`
- Create: `Tests/IslandCoreTests/TraySelectionTests.swift`

**Interfaces:**
- Produces: `public enum TraySelectionState: Equatable, Sendable { case none, partial, full }`; `public struct TraySelection: Equatable, Sendable` with `selected: Set<UUID>`, `isEmpty`, `count`, `contains(_:)`, `click(_ ids: [UUID])`, `toggle(_ ids: [UUID])`, `extend(to ids: [UUID], order: [UUID])`, `selectAll(_ order: [UUID])`, `clear()`, `keep(only: Set<UUID>)`, `state(of ids: [UUID]) -> TraySelectionState`, `ordered(_ order: [UUID]) -> [UUID]`, `dragSet(for ids: [UUID], order: [UUID]) -> [UUID]`.

- [ ] **Step 1: Write the failing tests**

```swift
import Foundation
import Testing
@testable import IslandCore

@Suite struct TraySelectionTests {
    let order = (0..<6).map { _ in UUID() }

    @Test func aClickSelectsJustThatCard() {
        var selection = TraySelection()
        selection.click([order[1]])
        selection.click([order[3]])
        #expect(selection.selected == [order[3]])
        #expect(selection.count == 1)
    }

    @Test func commandClickAddsAndRemoves() {
        var selection = TraySelection()
        selection.click([order[0]])
        selection.toggle([order[2]])
        #expect(selection.selected == [order[0], order[2]])
        selection.toggle([order[0]])
        #expect(selection.selected == [order[2]])
    }

    @Test func aStackStandsForItsScreenshots() {
        var selection = TraySelection()
        let stack = Array(order[1...3])
        selection.toggle(stack)
        #expect(selection.state(of: stack) == .full)
        #expect(selection.count == 3)
        selection.toggle([order[2]])
        #expect(selection.state(of: stack) == .partial)
        // Command-clicking a partly selected stack selects all of it.
        selection.toggle(stack)
        #expect(selection.state(of: stack) == .full)
        selection.toggle(stack)
        #expect(selection.state(of: stack) == .none)
    }

    @Test func shiftClickSelectsTheRunFromTheLastClick() {
        var selection = TraySelection()
        selection.click([order[1]])
        selection.extend(to: [order[4]], order: order)
        #expect(selection.ordered(order) == Array(order[1...4]))
        // Backwards from the same anchor.
        selection.extend(to: [order[0]], order: order)
        #expect(selection.ordered(order) == Array(order[0...1]))
    }

    @Test func shiftClickWithNoAnchorIsAPlainClick() {
        var selection = TraySelection()
        selection.extend(to: [order[3]], order: order)
        #expect(selection.selected == [order[3]])
    }

    @Test func selectAllAndClear() {
        var selection = TraySelection()
        selection.selectAll(order)
        #expect(selection.count == 6)
        selection.clear()
        #expect(selection.isEmpty)
    }

    @Test func itemsThatLeaveTheTrayLeaveTheSelection() {
        var selection = TraySelection()
        selection.selectAll(order)
        selection.keep(only: Set(order[2...]))
        #expect(selection.ordered(order) == Array(order[2...]))
        // The anchor left too: Shift now acts as a plain click.
        selection.click([order[0]])
        selection.keep(only: Set(order[1...]))
        selection.extend(to: [order[4]], order: order)
        #expect(selection.selected == [order[4]])
    }

    @Test func aSelectedCardDragsTheWholeSelection() {
        var selection = TraySelection()
        selection.click([order[1]])
        selection.toggle([order[4]])
        #expect(selection.dragSet(for: [order[4]], order: order) == [order[1], order[4]])
        // An unselected card drags itself only.
        #expect(selection.dragSet(for: [order[5]], order: order) == [order[5]])
    }

    @Test func aPartlySelectedCardDragsItsOwnItems() {
        var selection = TraySelection()
        selection.click([order[2]])
        let stack = Array(order[1...3])
        #expect(selection.dragSet(for: stack, order: order) == stack)
    }
}
```

- [ ] **Step 2: Run them to see them fail**

Run: `swift test --filter TraySelectionTests 2>&1 | grep -E "error" | head -2`
Expected: "cannot find 'TraySelection' in scope".

- [ ] **Step 3: Write `TraySelection.swift`**

```swift
import Foundation

public enum TraySelectionState: Equatable, Sendable {
    case none, partial, full
}

/// Which tray items are selected (spec "Multi-select"). A card passes its ids: one for a single card, every
/// screenshot's for a stack.
public struct TraySelection: Equatable, Sendable {
    public private(set) var selected: Set<UUID> = []
    /// Where a Shift-click run starts: the last card clicked.
    private var anchor: UUID?

    public init() {}

    public var isEmpty: Bool { selected.isEmpty }
    public var count: Int { selected.count }
    public func contains(_ id: UUID) -> Bool { selected.contains(id) }

    /// A plain click: just this card.
    public mutating func click(_ ids: [UUID]) {
        selected = Set(ids)
        anchor = ids.first
    }

    /// ⌘-click: a fully selected card is removed, otherwise all of it is added.
    public mutating func toggle(_ ids: [UUID]) {
        if state(of: ids) == .full { selected.subtract(ids) } else { selected.formUnion(ids) }
        anchor = ids.first
    }

    /// Shift-click: the run from the anchor to the far end of this card, in `order`. No anchor acts as a click.
    public mutating func extend(to ids: [UUID], order: [UUID]) {
        let indices = ids.compactMap { order.firstIndex(of: $0) }
        guard let anchor, let start = order.firstIndex(of: anchor), let low = indices.min(), let high = indices.max() else {
            click(ids)
            return
        }
        selected = Set(order[min(start, low)...max(start, high)])
    }

    public mutating func selectAll(_ order: [UUID]) {
        selected = Set(order)
        anchor = order.first
    }

    public mutating func clear() {
        selected = []
        anchor = nil
    }

    /// Items that left the tray leave the selection (and stop being the anchor).
    public mutating func keep(only ids: Set<UUID>) {
        selected.formIntersection(ids)
        if let anchor, !ids.contains(anchor) { self.anchor = nil }
    }

    public func state(of ids: [UUID]) -> TraySelectionState {
        let count = ids.filter(selected.contains).count
        if count == 0 { return .none }
        return count == ids.count ? .full : .partial
    }

    public func ordered(_ order: [UUID]) -> [UUID] {
        order.filter(selected.contains)
    }

    /// What a drag from a card carries: the whole selection when the card is fully selected, else the card's own items.
    public func dragSet(for ids: [UUID], order: [UUID]) -> [UUID] {
        state(of: ids) == .full ? ordered(order) : ids
    }
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `swift test --filter TraySelectionTests 2>&1 | grep -E "✘|Test run with"`
Expected: "Test run with 9 tests ... passed".

- [ ] **Step 5: Commit**

```bash
git add Sources/IslandCore/Files/TraySelection.swift Tests/IslandCoreTests/TraySelectionTests.swift
git commit -m "feat(tray): selection rules for click, command click, shift click and stacks

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

### Task 3: The panel holds open

**Files:**
- Modify: `Sources/IslandCore/State/IslandStateMachine.swift`
- Modify: `Tests/IslandCoreTests/IslandStateMachineTests.swift` (append)

**Interfaces:**
- Produces: `IslandStateMachine.holdsOpen: Bool` (public var, default false).

- [ ] **Step 1: Write the failing test** (append)

```swift
/// Tray multi-select (2026-10-06): while the tray has a selection the panel stays open when the pointer leaves.
@Suite struct HoldsOpenTests {
    @Test func aHeldPanelStaysOpenWhenThePointerLeaves() {
        var machine = IslandStateMachine()
        machine.handle(.click, primary: nil)
        machine.holdsOpen = true
        machine.handle(.pointerExited, primary: nil)
        #expect(machine.isExpanded)
        // Escape still closes it.
        machine.handle(.escape, primary: nil)
        #expect(!machine.isExpanded)
    }

    @Test func notHeldItClosesAsBefore() {
        var machine = IslandStateMachine()
        machine.handle(.click, primary: nil)
        machine.handle(.pointerExited, primary: nil)
        #expect(!machine.isExpanded)
    }
}
```

- [ ] **Step 2: Run it to see it fail**

Run: `swift test --filter HoldsOpenTests 2>&1 | grep -E "error" | head -2`
Expected: "value of type 'IslandStateMachine' has no member 'holdsOpen'".

- [ ] **Step 3: Implement**

In `IslandStateMachine`, add after `public var expandOnHover: Bool`:

```swift
    /// Set by the app while the tray has a selection: the pointer leaving does not close the panel.
    public var holdsOpen = false
```

and change the `.pointerExited` case to:

```swift
        case .pointerExited:
            isHovering = false
            if isExpanded && !isDragging && !holdsOpen { isExpanded = false }
```

- [ ] **Step 4: Run all tests**

Run: `swift test 2>&1 | grep -E "✘|Test run with"`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/IslandCore/State/IslandStateMachine.swift Tests/IslandCoreTests/IslandStateMachineTests.swift
git commit -m "feat(tray): the panel can be held open while the tray has a selection

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

### Task 4: Selection in the app

**Files:**
- Modify: `Sources/Island/Features/Tray/TrayFeature.swift`
- Modify: `Sources/Island/App/AppModel.swift`
- Modify: `Sources/Island/Window/IslandWindowController.swift`
- Modify: `Sources/Island/App/DebugRouter.swift`

**Interfaces:**
- Consumes: Tasks 1 to 3.
- Produces on `TrayFeature`: `@Published private(set) var selection: TraySelection`, `@Published var openStacks: Set<UUID>`, `var entries: [TrayEntry]`, `var order: [UUID]`, `var selectedItems: [TrayItem]`, `func click(_ ids: [UUID], modifiers: NSEvent.ModifierFlags)`, `func selectAll()`, `func clearSelection()`, `func copySelection()`, `func copy(items: [TrayItem])`, `func removeSelection()`, `func remove(items: [TrayItem])`, `func items(for ids: [UUID]) -> [TrayItem]`, `func dragItems(for ids: [UUID]) -> [TrayItem]`, `func pasteboardWriter(for: TrayItem) -> NSPasteboardWriting?`, `private(set) var isDraggingOut: Bool`, `func beginDragOut()`, `func endDragOut(dropped: Bool)`, `var onSelectionChange: (() -> Void)?`, `var onDroppedElsewhere: (() -> Void)?`; on `AppModel`: `func syncTrayHold()`.

- [ ] **Step 1: Selection state in `TrayFeature`**

Change `@Published private(set) var items: [TrayItem] = []` to:

```swift
    @Published private(set) var items: [TrayItem] = [] {
        // Items that leave the tray leave the selection and the open stacks.
        didSet { pruneSelection() }
    }
```

and add:

```swift
    // MARK: Stacks and selection (2026-10-06)

    @Published private(set) var selection = TraySelection()
    /// Stacks opened in place, by entry id (the newest screenshot's); closed again when the panel closes.
    @Published var openStacks: Set<UUID> = []
    /// Set by `AppModel`: the selection changed (the panel's hold follows it).
    var onSelectionChange: (() -> Void)?
    /// Set by `AppModel`: a drag from the tray was dropped in another app.
    var onDroppedElsewhere: (() -> Void)?
    /// While a drag that started in the tray is in flight: the drop zone stays down and the tray ignores the drop.
    private(set) var isDraggingOut = false

    var entries: [TrayEntry] { TrayStacks.entries(items) }
    var order: [UUID] { items.map(\.id) }
    var selectedItems: [TrayItem] { items(for: selection.ordered(order)) }

    func items(for ids: [UUID]) -> [TrayItem] {
        ids.compactMap { id in items.first { $0.id == id } }
    }

    /// A click on a card standing for `ids`: ⌘ toggles, Shift extends, otherwise just this card.
    func click(_ ids: [UUID], modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.command) {
            selection.toggle(ids)
        } else if modifiers.contains(.shift) {
            selection.extend(to: ids, order: order)
        } else {
            selection.click(ids)
        }
        onSelectionChange?()
    }

    func selectAll() {
        selection.selectAll(order)
        onSelectionChange?()
    }

    func clearSelection() {
        guard !selection.isEmpty else { return }
        selection.clear()
        onSelectionChange?()
    }

    func dragItems(for ids: [UUID]) -> [TrayItem] {
        items(for: selection.dragSet(for: ids, order: order))
    }

    func copySelection() {
        copy(items: selectedItems)
    }

    /// Every item as its own pasteboard item, in order: files and images as file URLs, links as URLs, text as strings.
    func copy(items: [TrayItem]) {
        let writers = items.compactMap(pasteboardWriter(for:))
        guard !writers.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(writers)
    }

    func pasteboardWriter(for item: TrayItem) -> NSPasteboardWriting? {
        switch item.kind {
        case .file, .image:
            guard let url = store.fileURL(for: item), FileManager.default.fileExists(atPath: url.path) else { return nil }
            return url as NSURL
        case .link:
            return item.link.flatMap(URL.init(string:)).map { $0 as NSURL }
        case .text:
            return (item.text ?? "") as NSString
        }
    }

    func removeSelection() {
        remove(items: selectedItems)
        clearSelection()
    }

    func remove(items: [TrayItem]) {
        for item in items { remove(item) }
    }

    func beginDragOut() {
        isDraggingOut = true
    }

    func endDragOut(dropped: Bool) {
        isDraggingOut = false
        guard dropped else { return }
        clearSelection()
        onDroppedElsewhere?()
    }

    private func pruneSelection() {
        let ids = Set(order)
        var next = selection
        next.keep(only: ids)
        if next != selection {
            selection = next
            onSelectionChange?()
        }
        let open = openStacks.filter(ids.contains)
        if open != openStacks { openStacks = open }
    }
```

At the top of `accept(_ providers:)`, add:

```swift
        // A drag that started in the tray is never added back (spec "Dragging").
        guard !isDraggingOut else { return false }
```

- [ ] **Step 2: Hold the panel, clear on close and tab switch (`AppModel.swift`)**

After `register(capture)` (with the other wiring), add:

```swift
        tray.onSelectionChange = { [weak self] in self?.syncTrayHold() }
        tray.onDroppedElsewhere = { [weak self] in self?.send(.escape) }
```

In `send(_ inputs: [IslandInput])`, right after `machine = next`, add:

```swift
        // The tray's selection and open stacks last only while the Tray tab is open.
        if !machine.isExpanded || machine.selectedTab != .tray {
            tray.clearSelection()
            if !machine.isExpanded, !tray.openStacks.isEmpty { tray.openStacks = [] }
        }
```

and add the method:

```swift
    /// The panel holds open while the Tray tab has a selection. When the hold ends with the pointer already outside
    /// (Done, or the last selected item removed), the panel closes as if the pointer had just left.
    func syncTrayHold() {
        let hold = machine.isExpanded && machine.selectedTab == .tray && !tray.selection.isEmpty
        guard hold != machine.holdsOpen else { return }
        var next = machine
        next.holdsOpen = hold
        machine = next
        if !hold, machine.isExpanded, !machine.isHovering { send(.pointerExited) }
    }
```

- [ ] **Step 3: Keys in the panel (`IslandWindowController.swift`)**

Replace the key monitor block with:

```swift
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let command = event.modifierFlags.contains(.command)
            let character = event.charactersIgnoringModifiers?.lowercased()
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self, event.window === self.panel, self.model.machine.isExpanded else { return false }
                let tray = self.model.tray
                let onTray = self.model.machine.selectedTab == .tray
                if keyCode == 53 {
                    // The first Escape clears a tray selection; the next closes the panel.
                    if onTray, !tray.selection.isEmpty { tray.clearSelection() } else { self.model.send(.escape) }
                    return true
                }
                guard onTray, command else { return false }
                switch character {
                case "a":
                    tray.selectAll()
                    return true
                case "c":
                    guard !tray.selection.isEmpty else { return false }
                    tray.copySelection()
                    return true
                default:
                    return false
                }
            }
            return handled ? nil : event
        }
```

In the `DragWatcher(...)` call, change the `ignores:` closure to:

```swift
            ignores: { [weak model] in (model?.capture.isDraggingCard ?? false) || (model?.tray.isDraggingOut ?? false) })
```

- [ ] **Step 4: Debug routes**

In `DebugRouter.swift`, near the `capture` switch:

```swift
        // `tray=selectall`, `copy` and `clear` drive the tray selection (for checks without a mouse).
        switch query["tray"] {
        case "selectall": tray.selectAll()
        case "copy": tray.copySelection()
        case "clear": tray.clearSelection()
        default: break
        }
```

- [ ] **Step 5: Build, install and verify**

Run `swift test` and `./scripts/install.sh`. Then:

```bash
sleep 4; for i in 1 2 3; do open -g "island://debug?capture=rect&x=$((100*i))&y=100&w=300&h=200"; sleep 2.5; done
open -g "island://debug?shape=expanded&tab=tray"; sleep 1.5
open -g "island://debug?tray=selectall"; sleep 0.5; open -g "island://debug?tray=copy"; sleep 0.5
swift -e 'import AppKit; print(NSPasteboard.general.pasteboardItems?.count ?? 0)'
```

Expected: the count equals the number of tray items with an existing file, link or text. Review Focus 4: with the selection still set, the panel is held; `open -g "island://debug?tray=clear"` with the pointer away from the island closes the panel (crop the island before and after).

- [ ] **Step 6: Commit**

```bash
git add Sources/Island
git commit -m "feat(tray): selection state, multi-item copy and remove, the panel held open while selecting

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

### Task 5: Stack cards, selection look, multi-item drag

**Files:**
- Create: `Sources/Island/Features/Tray/TrayCardInteraction.swift`
- Modify: `Sources/Island/Features/Tray/TrayViews.swift` (`TrayPage`, `TrayCardStrip`, `TrayCard`; new `TrayThumbnail`, `StackCard`, `StackPill`, `SelectionBar`)

**Interfaces:**
- Consumes: Task 4's `TrayFeature` API; `CaptureMenuItem` (in `CaptureFeature.swift`); `TimerPillStyle`.
- Produces: `TrayCardInteraction` (an `NSViewRepresentable` with `onClick: (NSEvent.ModifierFlags, Int) -> Void`, `dragItems: () -> [TrayItem]`, `menu: () -> NSMenu`, `tray: TrayFeature`).

- [ ] **Step 1: Write `TrayCardInteraction.swift`**

```swift
import AppKit
import SwiftUI
import IslandCore

/// A tray card's clicks, right-click menu and drag, in AppKit: SwiftUI's own drag carries one item, and a selection
/// needs one drag carrying every file (spec "Dragging").
struct TrayCardInteraction: NSViewRepresentable {
    let tray: TrayFeature
    let onClick: (NSEvent.ModifierFlags, Int) -> Void
    let dragItems: () -> [TrayItem]
    let menu: () -> NSMenu

    func makeNSView(context: Context) -> TrayCardInteractionView {
        let view = TrayCardInteractionView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: TrayCardInteractionView, context: Context) {
        view.tray = tray
        view.onClick = onClick
        view.dragItems = dragItems
        view.makeMenu = menu
    }
}

final class TrayCardInteractionView: NSView, NSDraggingSource {
    weak var tray: TrayFeature?
    var onClick: (NSEvent.ModifierFlags, Int) -> Void = { _, _ in }
    var dragItems: () -> [TrayItem] = { [] }
    var makeMenu: () -> NSMenu = { NSMenu() }
    private var downEvent: NSEvent?
    private var dragging = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        downEvent = event
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragging, let down = downEvent, let tray else { return }
        let a = down.locationInWindow, b = event.locationInWindow
        guard hypot(b.x - a.x, b.y - a.y) > 3 else { return }
        let items = dragItems()
        let writers = items.compactMap(tray.pasteboardWriter(for:))
        guard !writers.isEmpty else { return }
        dragging = true
        let image = TrayDragImage.make(items: items, tray: tray)
        let start = convert(a, from: nil)
        let frame = CGRect(x: start.x - 40, y: start.y - 40, width: 80, height: 80)
        let draggingItems = writers.enumerated().map { index, writer -> NSDraggingItem in
            let item = NSDraggingItem(pasteboardWriter: writer)
            item.setDraggingFrame(frame, contents: index == 0 ? image : nil)
            return item
        }
        tray.beginDragOut()
        beginDraggingSession(with: draggingItems, event: down, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        defer { downEvent = nil }
        guard !dragging, let down = downEvent else { return }
        onClick(down.modifierFlags, event.clickCount)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        makeMenu()
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragging = false
        tray?.endDragOut(dropped: operation != [])
    }
}

/// Up to three thumbnails stacked, with a count when more than one item moves.
@MainActor
enum TrayDragImage {
    static func make(items: [TrayItem], tray: TrayFeature) -> NSImage {
        let image = NSImage(size: NSSize(width: 80, height: 80))
        image.lockFocus()
        for (index, item) in items.prefix(3).enumerated().reversed() {
            let thumbnail = tray.thumbnails.images[item.id]
                ?? NSWorkspace.shared.icon(forFile: tray.fileURL(for: item)?.path ?? "/")
            let rect = NSRect(x: 6 + CGFloat(index) * 5, y: 14 - CGFloat(index) * 5, width: 60, height: 60)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9).addClip()
            thumbnail.draw(in: rect)
            NSGraphicsContext.restoreGraphicsState()
        }
        if items.count > 1 {
            let text = "\(items.count)" as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .bold),
                                                             .foregroundColor: NSColor.white]
            let size = text.size(withAttributes: attributes)
            let badge = NSRect(x: 80 - size.width - 16, y: 80 - 20, width: size.width + 12, height: 18)
            NSColor.systemRed.setFill()
            NSBezierPath(roundedRect: badge, xRadius: 9, yRadius: 9).fill()
            text.draw(at: NSPoint(x: badge.midX - size.width / 2, y: badge.midY - size.height / 2), withAttributes: attributes)
        }
        image.unlockFocus()
        return image
    }
}
```

- [ ] **Step 2: Rework `TrayViews.swift`**

Replace `TrayCardStrip` with:

```swift
struct TrayCardStrip: View {
    @ObservedObject var tray: TrayFeature

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(tray.entries) { entry in
                    switch entry {
                    case .single(let item):
                        TrayCard(item: item, tray: tray, thumbnails: tray.thumbnails)
                    case .stack(let items):
                        if tray.openStacks.contains(entry.id) {
                            StackPill(count: items.count) { tray.openStacks.remove(entry.id) }
                            ForEach(items) { TrayCard(item: $0, tray: tray, thumbnails: tray.thumbnails) }
                        } else {
                            StackCard(entry: entry, tray: tray, thumbnails: tray.thumbnails)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
            .background(Color.clear.contentShape(Rectangle()).onTapGesture { tray.clearSelection() })
        }
    }
}
```

Add the shared thumbnail and selection look:

```swift
/// A tray item's picture: its thumbnail, or a symbol for links, text and missing files.
struct TrayThumbnail: View {
    let item: TrayItem
    @ObservedObject var tray: TrayFeature
    @ObservedObject var thumbnails: ThumbnailCache

    var body: some View {
        Group {
            switch item.kind {
            case .file, .image:
                if let image = thumbnails.thumbnail(for: item, url: tray.store.fileURL(for: item)) {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    placeholder(item.kind == .image ? "photo" : "doc.fill")
                }
            case .link:
                placeholder("link")
            case .text:
                Text(item.text ?? "")
                    .font(.system(size: 9)).foregroundStyle(.white.opacity(0.8))
                    .padding(6)
                    .frame(width: 76, height: 76, alignment: .topLeading)
                    .background(Color.white.opacity(0.08))
            }
        }
        .frame(width: 76, height: 76)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func placeholder(_ symbol: String) -> some View {
        ZStack {
            Color.white.opacity(0.08)
            Image(systemName: symbol).font(.system(size: 24, weight: .medium)).foregroundStyle(.white.opacity(0.6))
        }
    }
}

/// The selected look (spec "Look"): accent outline, lighter fill, check mark (a dash when a stack is partly selected).
private struct SelectionLook: ViewModifier {
    let state: TraySelectionState
    let hovering: Bool

    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.white.opacity(state == .full ? 0.14 : (hovering ? 0.1 : 0.05))))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.accentColor, lineWidth: state == .none ? 0 : 2))
            .overlay(alignment: .topLeading) {
                if state != .none {
                    Image(systemName: state == .full ? "checkmark.circle.fill" : "minus.circle.fill")
                        .font(.system(size: 15)).foregroundStyle(.white, Color.accentColor)
                        .offset(x: 3, y: 3)
                        .allowsHitTesting(false)
                }
            }
    }
}
```

Replace `TrayCard`'s body (keep its properties) with:

```swift
    var body: some View {
        VStack(spacing: 6) {
            TrayThumbnail(item: item, tray: tray, thumbnails: thumbnails)
            Text(item.name)
                .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                .lineLimit(1).truncationMode(.middle)
                .frame(width: 84)
        }
        .padding(6)
        .modifier(SelectionLook(state: tray.selection.state(of: [item.id]), hovering: hovering))
        .overlay(TrayCardInteraction(
            tray: tray,
            onClick: { modifiers, count in
                if count >= 2 { tray.open(item) } else { tray.click([item.id], modifiers: modifiers) }
            },
            dragItems: { tray.dragItems(for: [item.id]) },
            menu: { cardMenu() }))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { withAnimation(IslandMotion.contentOut.animation) { tray.remove(item) } } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14)).foregroundStyle(.white.opacity(0.8), .black.opacity(0.6))
                }
                .buttonStyle(PressScaleStyle())
                .offset(x: 4, y: -4)
            }
        }
        .scaleEffect(hovering ? 1.03 : 1)
        .animation((hovering ? IslandMotion.hoverIn : IslandMotion.hoverOut).animation, value: hovering)
        .onHover { hovering = $0 }
    }

    /// The card's right-click menu; with a multi-selection that includes it, Copy and Remove act on all of it.
    private func cardMenu() -> NSMenu {
        let menu = NSMenu()
        let many = tray.selection.contains(item.id) && tray.selection.count > 1
        menu.addItem(CaptureMenuItem(title: "Open") { tray.open(item) })
        if item.kind == .image, let edit = tray.onEdit { menu.addItem(CaptureMenuItem(title: "Edit") { edit(item) }) }
        if item.kind == .file || item.kind == .image {
            menu.addItem(CaptureMenuItem(title: "Reveal in Finder") { tray.reveal(item) })
        }
        menu.addItem(CaptureMenuItem(title: "AirDrop") { tray.airDrop(item) })
        menu.addItem(CaptureMenuItem(title: many ? "Copy \(tray.selection.count) Items" : "Copy") {
            many ? tray.copySelection() : tray.copy(item)
        })
        menu.addItem(.separator())
        menu.addItem(CaptureMenuItem(title: many ? "Remove \(tray.selection.count) Items from Tray" : "Remove from Tray") {
            many ? tray.removeSelection() : tray.remove(item)
        })
        return menu
    }
```

(The old `preview` and `placeholder` members of `TrayCard` are now `TrayThumbnail`'s; delete them from `TrayCard`.)

Add the stack card, the pill and the selection bar:

```swift
/// A stack of screenshots (spec "Stacks"): the newest on top, two fanned behind, a count, "N captures".
struct StackCard: View {
    let entry: TrayEntry
    @ObservedObject var tray: TrayFeature
    @ObservedObject var thumbnails: ThumbnailCache
    @State private var hovering = false

    var body: some View {
        let items = entry.items
        VStack(spacing: 6) {
            ZStack {
                if items.count > 2 {
                    TrayThumbnail(item: items[2], tray: tray, thumbnails: thumbnails)
                        .rotationEffect(.degrees(-7)).offset(x: -4, y: 2).opacity(0.85)
                }
                TrayThumbnail(item: items[1], tray: tray, thumbnails: thumbnails)
                    .rotationEffect(.degrees(5)).offset(x: 4, y: 1).opacity(0.9)
                TrayThumbnail(item: items[0], tray: tray, thumbnails: thumbnails)
                Text("\(items.count)")
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(Color.black.opacity(0.75)))
                    .overlay(Capsule().stroke(Color.white.opacity(0.25)))
                    .offset(x: 26, y: -30)
            }
            .frame(width: 76, height: 76)
            Text("\(items.count) captures")
                .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                .lineLimit(1).frame(width: 84)
        }
        .padding(6)
        .modifier(SelectionLook(state: tray.selection.state(of: entry.ids), hovering: hovering))
        .overlay(TrayCardInteraction(
            tray: tray,
            onClick: { modifiers, _ in
                if modifiers.contains(.command) || modifiers.contains(.shift) {
                    tray.click(entry.ids, modifiers: modifiers)
                } else {
                    tray.openStacks.insert(entry.id)
                }
            },
            dragItems: { tray.dragItems(for: entry.ids) },
            menu: {
                let menu = NSMenu()
                menu.addItem(CaptureMenuItem(title: "Copy \(items.count) Captures") { tray.copy(items: items) })
                menu.addItem(CaptureMenuItem(title: "Open Stack") { tray.openStacks.insert(entry.id) })
                menu.addItem(.separator())
                menu.addItem(CaptureMenuItem(title: "Remove \(items.count) from Tray") { tray.remove(items: items) })
                return menu
            }))
        .scaleEffect(hovering ? 1.03 : 1)
        .animation((hovering ? IslandMotion.hoverIn : IslandMotion.hoverOut).animation, value: hovering)
        .onHover { hovering = $0 }
    }
}

/// An open stack's header: "N captures" with a chevron; a click closes the stack.
struct StackPill: View {
    let count: Int
    let close: () -> Void

    var body: some View {
        Button(action: close) {
            HStack(spacing: 4) {
                Text("\(count) captures").font(.system(size: 11, weight: .semibold))
                Image(systemName: "chevron.up").font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(Color.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .frame(maxHeight: .infinity)
    }
}

/// Shown above the cards while anything is selected (spec "Look").
struct SelectionBar: View {
    @ObservedObject var tray: TrayFeature

    var body: some View {
        HStack(spacing: 8) {
            Text("\(tray.selection.count) selected")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
            Spacer()
            Button("Copy") { tray.copySelection() }
                .buttonStyle(TimerPillStyle(fill: .accentColor, foreground: .white, height: 22, font: 11))
            Button("Remove") { tray.removeSelection() }
                .buttonStyle(TimerPillStyle(fill: .white.opacity(0.12), foreground: .white.opacity(0.85), height: 22, font: 11))
            Button("Done") { tray.clearSelection() }
                .buttonStyle(TimerPillStyle(fill: .white.opacity(0.12), foreground: .white.opacity(0.85), height: 22, font: 11))
        }
    }
}
```

In `TrayPage`, inside the non-empty branch's `VStack`, replace

```swift
                        ForEach(downloads.active.prefix(2)) { progress in
                            DownloadRow(progress: progress)
                        }
```

with

```swift
                        // While selecting, the bar takes the download rows' place.
                        if tray.selection.isEmpty {
                            ForEach(downloads.active.prefix(2)) { progress in
                                DownloadRow(progress: progress)
                            }
                        } else {
                            SelectionBar(tray: tray)
                        }
```

- [ ] **Step 3: Build, install and verify**

Run `swift test`, `./scripts/install.sh`, then take three captures in a row (as in Task 4) and open the Tray tab: `open -g "island://debug?shape=expanded&tab=tray"`. Crop the panel. Expected: a stack card "3 captures" with a count of 3 and two fanned thumbnails. Then `tray=selectall`: every card outlined with a check mark and the bar reading "N selected". Then `tray=clear`. Ask Isaac to: click the stack (it opens), ⌘-click two cards, Shift-click a run, drag a selection into Finder or Slack (every file arrives, the panel closes), and right-click Copy on a selection.

- [ ] **Step 4: Commit**

```bash
git add Sources/Island/Features/Tray
git commit -m "feat(tray): stack cards, the selection look and bar, and dragging many items at once

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

### Task 6: Final check

- [ ] **Step 1:** `swift test` (all pass), `./scripts/install.sh`, `./scripts/check-shared-assets.sh build/Island.app` (exit 0).
- [ ] **Step 2:** Isaac's hands-on pass: stack grouping on real captures; open and close a stack; click, ⌘-click, Shift-click, ⌘A, ⌘C, Escape twice; Copy, Remove and Done in the bar; dragging a selection into another app (all files, panel closes); dropping it back on the island (nothing added); the panel staying open while the pointer leaves with a selection.
- [ ] **Step 3:** Report in Isaac's format and ask whether to merge `feat/tray-stacks`.

---

## Execution notes (2026-10-06)

Final review (opus): ready after fixes, 0 Critical, 1 Important, 9 Minor. Fixed in e48a6cf: Shift-click from a stack
now keeps the whole stack (Important 1, test `shiftClickFromAStackKeepsTheWholeStack`), and a fallback poll resets
the drag-out flag if the drag session never reports its end (Minor 1). Re-review: both resolved, nothing new.

Deferred minors:

2. The hold release reads `machine.isHovering`, which lags the pointer by the hover delay, and can re-enter `send()`
   (`AppModel.syncTrayHold`).
3. `holdsOpen` syncs on selection changes only; `tray=selectall` before the panel opens shows a selection without the
   hold (debug path only).
4. A click on empty space clears the selection only within the card strip (`TrayViews.swift` TrayCardStrip).
5. Open stacks are keyed by the newest screenshot's id, so a new capture joining a stack closes it.
6. The drag image's count and icons can differ from what is dragged (links and text show the disk icon).
7. After a double-click opens an item, the panel stays held open while the selection remains.
8. Copy and Remove from the right-click menu act on a stack card differently than on a single card.
9. Remove writes the tray index once per item.

To check by hand: the hover "x" remove button still takes clicks above the interaction overlay; Ctrl-click still shows
the menu.
