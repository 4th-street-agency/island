import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var windowController: IslandWindowController?
    private var settings: SettingsWindowController?
    private var statusItem: StatusItemController?
    private var fullScreenWatcher: FullScreenWatcher?
    private var breakScreen: BreakWindowController?
    private var settingsObserver: NSObjectProtocol?
    private var prefsObserver: NSObjectProtocol?
    private var terminateSignal: DispatchSourceSignal?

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
        breakScreen = BreakWindowController(breaks: model.breaks)
        settingsObserver = NotificationCenter.default.addObserver(
            forName: .islandOpenSettings, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.openSettings() } }
        prefsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.statusItem?.sync() } }
        model.start()
        // `pkill` (every reinstall) sends SIGTERM, which would otherwise end the process without a goodbye: route it
        // through a normal quit so the break clock's progress is saved first.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        terminateSignal = source
    }

    func openSettings() {
        model.send(.escape)
        settings?.show()
    }

    /// With no menu bar icon, opening Island again (Spotlight, Finder, Launchpad) is how Settings is reached.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    @objc private func handleURL(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: string) else { return }
        model.handleDebugURL(url)
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.breaks.saveProgress()
        SystemHUDSuppressor.shared.disable()
    }
}
