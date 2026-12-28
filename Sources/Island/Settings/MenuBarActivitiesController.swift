import AppKit
import OSLog
import SwiftUI
import IslandCore

/// The live activities as their own menu bar items (Isaac 2026-11-11: they move from chips on the screen edge to the
/// menu bar, one item each). One variable length `NSStatusItem` per `EdgeChips.menuBar` chip, in its order (most
/// urgent rightmost, final review 2026-11-11), kept by the chip's id across refreshes so a ticking timer only updates
/// its content, and changed by the smallest step (`MenuBarPlan`). They show only while there is at least one edge
/// rail and Island is not hidden. A click does what a click on the island does for that activity
/// (`AppModel.activateActivity`); otherwise it opens the item's card as "Open Island" would (`MenuBarClick`). Owned by
/// `IslandWindowManager`, which refreshes it on every `chipSource` change, rail change and hide or show. Separate from
/// `StatusItemController`, Island's own optional capsule icon.
@MainActor
final class MenuBarActivitiesController: NSObject {
    private static let log = Logger(subsystem: "com.4thstreet.island", category: "menubar")
    private let model: AppModel
    private let rails: () -> [EdgeRailController]
    /// The displays with a top island, for `PanelRoute`.
    private let islands: () -> [CGDirectDisplayID]
    /// Set by the window manager: a click on the permission prompt's own item has opened it, which turns on Y, S and N there
    /// (Isaac 2026-12-28, "option a"). No other item, menu or hotkey does.
    var onPromptOpened: (() -> Void)?
    /// In menu bar order, left to right.
    private var items: [Entry] = []

    private final class Entry {
        let item: NSStatusItem
        let content: MenuBarActivityContent
        let host: PassThroughHostingView<MenuBarActivityView>

        init(item: NSStatusItem, content: MenuBarActivityContent, host: PassThroughHostingView<MenuBarActivityView>) {
            self.item = item
            self.content = content
            self.host = host
        }
    }

    init(model: AppModel, rails: @escaping () -> [EdgeRailController], islands: @escaping () -> [CGDirectDisplayID]) {
        self.model = model
        self.rails = rails
        self.islands = islands
        super.init()
    }

    /// Makes the items match the activities by the smallest step (`MenuBarPlan`): the ones that stay only update,
    /// departed ones are removed, new ones on the left are added in front, and anything else rebuilds the row.
    /// Everything goes with no rail or while hidden.
    func refresh() {
        let rails = rails()
        let chips: [EdgeChip]
        if rails.isEmpty || model.isUserHidden {
            chips = []
        } else {
            let source = model.chipSource
            chips = EdgeChips.menuBar(primary: source.primary, ranked: source.ranked,
                                      nativeIsland: rails.contains { Self.hasNativeIsland($0.displayID) },
                                      covered: model.agents.prompts.queue.coveredActivityIDs)
        }
        // The smallest change (fix round 1): an item that stays keeps its status item, so a click or VoiceOver focus
        // on it survives a peek leaving or an activity ending.
        switch MenuBarPlan.make(old: items.map(\.content.chip.id), new: chips.map(\.id)) {
        case .update:
            break
        case .remove(let gone):
            let gone = Set(gone)
            for entry in items where gone.contains(entry.content.chip.id) { NSStatusBar.system.removeStatusItem(entry.item) }
            items.removeAll { gone.contains($0.content.chip.id) }
        case .prepend(let ids):
            // A new status item lands left of the ones already there: create the new ones from the right.
            let added = chips.prefix(ids.count)
            items = Array(added.reversed().map(makeEntry).reversed()) + items
        case .rebuild:
            removeAll()
            items = chips.reversed().map(makeEntry).reversed()
        }
        for (entry, chip) in zip(items, chips) where entry.content.chip != chip { update(entry, to: chip) }
    }

    func removeAll() {
        for entry in items { NSStatusBar.system.removeStatusItem(entry.item) }
        items = []
    }

    /// Whether a display has a native Dynamic Island (`IslandPlacement.hasNativeIsland`). The menu bar drops what that
    /// island already shows (Isaac 2026-11-10).
    private static func hasNativeIsland(_ displayID: CGDirectDisplayID) -> Bool {
        guard let screen = NSScreen.screens.first(where: { $0.displayID == displayID }) else { return false }
        return IslandPlacement.hasNativeIsland(isBuiltIn: screen.isBuiltIn, cameraGap: screen.cameraGap)
    }

    private func makeEntry(_ chip: EdgeChip) -> Entry {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let content = MenuBarActivityContent(chip: chip)
        let host = PassThroughHostingView(rootView: MenuBarActivityView(content: content))
        let entry = Entry(item: item, content: content, host: host)
        if let button = item.button {
            host.translatesAutoresizingMaskIntoConstraints = true
            host.autoresizingMask = [.width, .height]
            host.frame = button.bounds
            button.addSubview(host)
            button.target = self
            button.action = #selector(clicked(_:))
            button.identifier = NSUserInterfaceItemIdentifier(chip.id)
        }
        update(entry, to: chip)
        return entry
    }

    private func update(_ entry: Entry, to chip: EdgeChip) {
        entry.content.chip = chip
        let length = MenuBarActivityView.width(of: chip) + 2 * MenuBarActivityView.outerInset
        if entry.item.length != length { entry.item.length = length }
        entry.item.button?.toolTip = chip.text
        entry.item.button?.setAccessibilityLabel(chip.spokenLabel)
        entry.item.button?.setAccessibilityHelp(Self.help(for: chip, model: model))
    }

    /// What a click does, for VoiceOver (final review 2026-11-11): the island's own click for the activity ("Switches
    /// to Terminal", "Cancels the capture countdown"), else "Opens the Timer card"; nil for a chip with no card.
    private static func help(for chip: EdgeChip, model: AppModel) -> String? {
        if model.menuBarMarkup(chip.id) != nil { return "Opens the screenshot in the markup editor" }
        return model.activityHelp(chip.id) ?? chip.tool.map { "Opens the \($0.title) card" }
    }

    /// `island://debug?menubar=press&id=<activity>`: the item's own button, pressed in process (no pointer moves).
    func debugPress(_ id: String) {
        guard let button = items.first(where: { $0.content.chip.id == id })?.item.button else {
            Self.log.notice("press id=\(id, privacy: .public): no such item")
            return
        }
        // While a permission prompt waits, a check never takes the keyboard from someone typing: a "y" would answer it.
        clickTakesKeyboard = model.agents.prompts.queue.front == nil
        defer { clickTakesKeyboard = true }
        button.performClick(nil)
    }

    private var clickTakesKeyboard = true

    /// A screenshot opens in the markup editor (`AppModel.activateFromMenuBar`, Isaac 2026-11-24). Otherwise the
    /// island's click for the activity (`AppModel.activateActivity`: an agent's app, a countdown cancelled, the
    /// recording stopped, Privacy), else the item's card by the "Open Island" path, or closed when it already shows
    /// (`MenuBarClick`, final review 2026-11-11). A chip with no card does nothing more.
    @objc private func clicked(_ sender: NSStatusBarButton) {
        Self.log.notice("click id=\(sender.identifier?.rawValue ?? "nil", privacy: .public) items=\(self.items.map(\.content.chip.id).joined(separator: ","), privacy: .public) event=\(NSApp.currentEvent.map { String($0.type.rawValue) } ?? "none", privacy: .public)")
        guard let id = sender.identifier?.rawValue, let chip = items.first(where: { $0.content.chip.id == id })?.content.chip else { return }
        if model.activateFromMenuBar(chip.id) { return }
        guard let tab = chip.tool?.tab else { return }
        let rails = rails()
        let click = MenuBarClick.make(
            underPointer: ScreenLocator.displayUnderPointer(), rails: rails.map(\.displayID), islands: islands(),
            railsShowingTab: Set(rails.filter { $0.showsCard(for: tab) }.map(\.displayID)),
            panelOpen: model.machine.isExpanded, panelDisplay: model.activeDisplayID,
            panelShowsTab: model.machine.selectedTab == tab)
        switch click {
        case .open:
            model.send([.swipeDown, .selectTab(tab)], takesKeyboard: clickTakesKeyboard)
        case .closeRail(let display):
            rails.first { $0.displayID == display }?.collapse()
            return
        case .closePanel:
            model.send(.escape)
            return
        case .selectTab:
            model.send(.selectTab(tab))
        case .reopen:
            model.send(.escape)
            model.send([.swipeDown, .selectTab(tab)], takesKeyboard: clickTakesKeyboard)
        }
        if chip.id == PermissionCard.activityID, clickTakesKeyboard { onPromptOpened?() }
    }
}

/// The chip one item draws; published so a ticking value redraws without rebuilding the item.
@MainActor
final class MenuBarActivityContent: ObservableObject {
    @Published var chip: EdgeChip

    init(chip: EdgeChip) { self.chip = chip }
}

/// A hosting view that draws but never takes the mouse, so a click lands on the status bar button around it.
final class PassThroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// One item's look: plain, like the other menu bar items (Isaac 2026-11-12, after a black capsule like the one macOS
/// draws for Now Playing did not show: the menu bar composites status items additively, measured 2026-11-11). A 14 pt
/// progress ring (the child circle's own `ProgressRing`, at `ChildGlyph.ringWidth`) or else the activity's symbol in
/// its tint, then the short value in 12 pt monospaced digits when there is one, 8 pt clear each side. The button around
/// it carries the tooltip and the spoken label.
struct MenuBarActivityView: View {
    @ObservedObject var content: MenuBarActivityContent

    static let height: CGFloat = 22
    static let padding: CGFloat = 8
    static let glyph: CGFloat = 14
    static let spacing: CGFloat = 5
    static let valueSize: CGFloat = 12
    /// Clear space left and right of the content inside its item, so neighbouring items never touch.
    static let outerInset: CGFloat = 2

    /// The content's width for a chip: the padding, the glyph and, with a value, the gap and the value's width.
    static func width(of chip: EdgeChip) -> CGFloat {
        guard let value = chip.value else { return 2 * padding + glyph }
        let font = NSFont.monospacedDigitSystemFont(ofSize: valueSize, weight: .semibold)
        let text = (value as NSString).size(withAttributes: [.font: font]).width
        return 2 * padding + glyph + spacing + ceil(text)
    }

    private var tint: Color { content.chip.tintHex.flatMap { Color(hex: $0) } ?? .white }

    var body: some View {
        let chip = content.chip
        HStack(spacing: Self.spacing) {
            glyph(chip)
                .frame(width: Self.glyph, height: Self.glyph)
            if let value = chip.value {
                Text(value)
                    .font(.system(size: Self.valueSize, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .padding(.horizontal, Self.padding)
        .frame(width: Self.width(of: chip), height: Self.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func glyph(_ chip: EdgeChip) -> some View {
        if let progress = chip.progress {
            ProgressRing(progress: progress, tint: tint, lineWidth: ChildGlyph.ringWidth)
                .padding(ChildGlyph.ringWidth / 2)
        } else if let symbol = chip.symbol {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
        }
    }
}
