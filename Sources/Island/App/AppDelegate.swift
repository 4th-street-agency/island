import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var windowController: IslandWindowController?
    private var settings: SettingsWindowController?
    private var statusItem: StatusItemController?
    private var fullScreenWatcher: FullScreenWatcher?
    private var settingsObserver: NSObjectProtocol?

    func applicationWillFinishLaunching(_ notification: Notification) {
        Prefs.registerDefaults()
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleURL(_:withReply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        windowController = IslandWindowController(model: model)
        settings = SettingsWindowController(model: model)
        statusItem = StatusItemController(model: model) { [weak self] in self?.openSettings() }
        fullScreenWatcher = FullScreenWatcher(model: model) { ScreenLocator.screen(for: Prefs.string(.display)) }
        settingsObserver = NotificationCenter.default.addObserver(
            forName: .islandOpenSettings, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.openSettings() } }
        model.start()
    }

    func openSettings() {
        model.send(.escape)
        settings?.show()
    }

    @objc private func handleURL(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: string) else { return }
        model.handleDebugURL(url)
    }

    func applicationWillTerminate(_ notification: Notification) {
        SystemHUDSuppressor.shared.disable()
    }
}
