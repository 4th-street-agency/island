import AppKit
import IslandCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var windowController: IslandWindowController?
    private var settings: SettingsWindowController?
    private var statusItem: StatusItemController?
    private var fullScreenWatcher: FullScreenWatcher?
    private var breakScreen: BreakWindowController?
    private var onboarding: OnboardingWindowController?
    /// Decided before any feature starts (`Prefs.prepareOnboarding`).
    private var showsOnboarding = false
    private var onboardingObservers: [NSObjectProtocol] = []
    private var settingsObserver: NSObjectProtocol?
    private var prefsObserver: NSObjectProtocol?
    private var terminateSignal: DispatchSourceSignal?

    /// One Island at a time (`InstancePolicy`): the copy in /Applications ends any other; a copy elsewhere quits when
    /// the installed one is already running. False means this copy is quitting and must not start its features.
    private func ensureSingleInstance() -> Bool {
        let me = NSRunningApplication.current
        guard let bundleID = Bundle.main.bundleIdentifier else { return true }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != me.processIdentifier }
        let instances = others.map { InstancePolicy.Instance(pid: $0.processIdentifier, path: $0.bundleURL?.path ?? "") }
        switch InstancePolicy.decide(selfPath: Bundle.main.bundlePath, others: instances) {
        case .carryOn:
            return true
        case .endOthers:
            for other in others where !other.terminate() { other.forceTerminate() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                for other in others where !other.isTerminated { other.forceTerminate() }
            }
            return true
        case .quitSelf:
            NSApp.terminate(nil)
            return false
        }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        Prefs.registerDefaults()
        showsOnboarding = Prefs.prepareOnboarding()
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleURL(_:withReply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard ensureSingleInstance() else { return }
        windowController = IslandWindowController(model: model)
        settings = SettingsWindowController(model: model)
        statusItem = StatusItemController(model: model) { [weak self] in self?.openSettings() }
        fullScreenWatcher = FullScreenWatcher(model: model) { ScreenLocator.screen(for: Prefs.string(.display)) }
        breakScreen = BreakWindowController(breaks: model.breaks)
        onboarding = OnboardingWindowController(app: model) { [weak self] page in self?.openSettings(page: page) }
        settingsObserver = NotificationCenter.default.addObserver(
            forName: .islandOpenSettings, object: nil, queue: .main
        ) { [weak self] note in
            let page = note.object as? SettingsPage
            MainActor.assumeIsolated { self?.openSettings(page: page) }
        }
        onboardingObservers = [
            NotificationCenter.default.addObserver(forName: .islandShowOnboarding, object: nil, queue: .main) { [weak self] note in
                let activate = (note.object as? Bool) ?? true
                MainActor.assumeIsolated { self?.onboarding?.show(activate: activate) }
            },
            NotificationCenter.default.addObserver(forName: .islandCloseOnboarding, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onboarding?.close() }
            },
            NotificationCenter.default.addObserver(forName: .islandShowSettingsQuietly, object: nil, queue: .main) { [weak self] note in
                let page = note.object as? SettingsPage
                MainActor.assumeIsolated { self?.settings?.show(page: page, activate: false) }
            },
            NotificationCenter.default.addObserver(forName: .islandCloseSettings, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.settings?.close() }
            },
        ]
        prefsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.statusItem?.sync() } }
        model.start()
        model.capture.recoverRecordings()
        // `pkill` (every reinstall) sends SIGTERM, which would otherwise end the process without a goodbye: route it
        // through a normal quit so the break clock's progress is saved first.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        terminateSignal = source
        if showsOnboarding {
            // After the island's own launch settles, so the tour opens over a running island.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                MainActor.assumeIsolated { self?.onboarding?.show() }
            }
        }
    }

    func openSettings(page: SettingsPage? = nil) {
        model.send(.escape)
        settings?.show(page: page)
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

    /// A recording is stopped and kept before Island quits (stress test item 1: quitting left an unfinished MP4 in the
    /// temporary folder). Quit, ⌘Q from Settings and SIGTERM all come through here; a take that never finishes does not
    /// keep Island from quitting for more than 15 s.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let recording = model.capture.recording
        guard recording.isActive else { return .terminateNow }
        final class Reply { var deferred = false, doneEarly = false, sent = false }
        let reply = Reply()
        let answer = {
            guard reply.deferred else { reply.doneEarly = true; return }
            guard !reply.sent else { return }
            reply.sent = true
            sender.reply(toApplicationShouldTerminate: true)
        }
        recording.finishForQuit(answer)
        if reply.doneEarly { return .terminateNow }
        reply.deferred = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { answer() }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.breaks.saveProgress()
        SystemHUDSuppressor.shared.disable()
    }
}
