import AppKit

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let model: AppModel
    private let openSettings: () -> Void
    private var hideItem: NSMenuItem?

    init(model: AppModel, openSettings: @escaping () -> Void) {
        self.model = model
        self.openSettings = openSettings
        super.init()
        item.button?.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Island")
        item.menu = buildMenu()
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
