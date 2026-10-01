import AppKit
import SwiftUI
import IslandCore

/// The welcome tour's window: a normal titled window, 520 x 600, centered, not resizable, dark like the island.
/// Each showing starts on the first page.
@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private let app: AppModel
    private let openSettings: (SettingsPage) -> Void
    private var window: NSWindow?

    init(app: AppModel, openSettings: @escaping (SettingsPage) -> Void) {
        self.app = app
        self.openSettings = openSettings
    }

    var windowNumber: Int? { window?.windowNumber }

    /// `activate` false brings the window up without taking focus from the app in front (debug captures).
    func show(activate: Bool = true) {
        if window == nil {
            let model = OnboardingModel(app: app)
            model.openSettings = { [weak self] page in self?.openSettings(page) }
            model.onFinish = { [weak self] in self?.close() }
            let window = Self.makeWindow(OnboardingView(model: model))
            window.delegate = self
            self.window = window
        }
        if activate {
            NSApp.activate()
            window?.makeKeyAndOrderFront(nil)
        } else {
            window?.orderFront(nil)
        }
    }

    /// Also used by the snapshots to check the window's size without putting it on screen.
    static func makeWindow(_ view: OnboardingView) -> NSWindow {
        let hosting = NSHostingController(rootView: view)
        // The window keeps the size set here: left to itself the hosting controller adds the title bar's safe area on
        // top of the view's 600 pt, and the window grows to 628.
        hosting.sizingOptions = []
        let window = NSWindow(contentViewController: hosting)
        window.title = "Welcome to Island"
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1)
        window.isReleasedWhenClosed = false
        window.setContentSize(OnboardingView.size)
        window.center()
        return window
    }

    func close() {
        window?.close()
    }

    /// Closing without Finish leaves the tour unfinished, so it shows again next launch. The window is dropped so
    /// the next showing starts fresh on the first page.
    func windowWillClose(_ notification: Notification) {
        window?.delegate = nil
        window = nil
    }
}
