import AppKit
import SwiftUI
import IslandCore

extension Notification.Name {
    /// `object` may be a `SettingsPage` to open on.
    static let islandOpenSettings = Notification.Name("IslandOpenSettings")
    /// The welcome tour. `object` false shows it without activating Island (debug captures).
    static let islandShowOnboarding = Notification.Name("IslandShowOnboarding")
    static let islandCloseOnboarding = Notification.Name("IslandCloseOnboarding")
    /// Debug captures: shows Settings without activating Island (`object` may be a `SettingsPage`), or closes it.
    static let islandShowSettingsQuietly = Notification.Name("IslandShowSettingsQuietly")
    static let islandCloseSettings = Notification.Name("IslandCloseSettings")
}

@MainActor
final class SettingsWindowController {
    private let model: AppModel
    private var window: NSWindow?
    private let navigation = SettingsNavigation()
    private var occlusionObserver: NSObjectProtocol?

    init(model: AppModel) {
        self.model = model
    }

    /// `activate` false orders the window in without making Island active (debug captures, so nothing takes focus).
    func show(page: SettingsPage? = nil, activate: Bool = true) {
        if let page { navigation.page = page }
        let window = self.window ?? makeWindow()
        if activate {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderFrontRegardless()
        }
    }

    /// Closes the window as its own close button does.
    func close() {
        window?.performClose(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = Self.makeWindow(SettingsView(model: model, navigation: navigation))
        // The previews animate only while the window can be seen: closed, minimized or covered, they hold still.
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self, weak window] _ in
            MainActor.assumeIsolated {
                guard let self, let window else { return }
                let visible = window.occlusionState.contains(.visible) && window.isVisible
                if self.navigation.isVisible != visible { self.navigation.isVisible = visible }
            }
        }
        window.center()
        self.window = window
        return window
    }

    /// The window as Island shows it, also used for the offscreen renders (`SettingsSnapshots`).
    static func makeWindow(_ view: SettingsView) -> NSWindow {
        let hosting = NSHostingController(rootView: view)
        // The window keeps the size it is given (and the user's resizing) instead of following SwiftUI's ideal size.
        hosting.sizingOptions = []
        let window = NSWindow(contentViewController: hosting)
        window.title = "Island Settings"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.contentMinSize = SettingsLayout.minWindow
        window.setContentSize(SettingsLayout.window)
        return window
    }
}
