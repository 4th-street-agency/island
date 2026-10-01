import AppKit
import SwiftUI

extension Notification.Name {
    /// `object` may be a `SettingsTab` to open on.
    static let islandOpenSettings = Notification.Name("IslandOpenSettings")
    /// The welcome tour. `object` false shows it without activating Island (debug captures).
    static let islandShowOnboarding = Notification.Name("IslandShowOnboarding")
    static let islandCloseOnboarding = Notification.Name("IslandCloseOnboarding")
}

@MainActor
final class SettingsWindowController {
    private let model: AppModel
    private var window: NSWindow?
    private let selection = SettingsSelection()

    init(model: AppModel) {
        self.model = model
    }

    func show(tab: SettingsTab? = nil) {
        if let tab { selection.tab = tab }
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView(model: model, selection: selection))
            let window = NSWindow(contentViewController: hosting)
            window.title = "Island Settings"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 580, height: 480))
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
