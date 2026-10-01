import AppKit
import IslandCore

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private var item: NSStatusItem?
    private let model: AppModel
    private let openSettings: () -> Void
    private var hideItem: NSMenuItem?

    init(model: AppModel, openSettings: @escaping () -> Void) {
        self.model = model
        self.openSettings = openSettings
        super.init()
        sync()
    }

    /// Shows or removes the menu bar icon to match Settings, General (off by default).
    func sync() {
        let wanted = Prefs.bool(.menuBarIcon)
        if wanted, item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Island")
            item.menu = buildMenu()
            self.item = item
        } else if !wanted, let item {
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "Open Island", action: #selector(openIsland), keyEquivalent: "").target = self
        let hide = NSMenuItem(title: "Hide Island", action: #selector(toggleHidden), keyEquivalent: "")
        hide.target = self
        menu.addItem(hide)
        hideItem = hide
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings...", action: #selector(settings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Island", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        hideItem?.title = model.isUserHidden ? "Show Island" : "Hide Island"
    }

    @objc private func openIsland() {
        model.isUserHidden = false
        // A swipe down opens the panel without the click-only shortcut that jumps to a waiting agent's app.
        if !model.machine.isExpanded { model.send(.swipeDown) }
    }

    @objc private func toggleHidden() {
        model.isUserHidden.toggle()
    }

    @objc private func settings() {
        openSettings()
    }
}
