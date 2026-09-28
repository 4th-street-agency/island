import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var windowController: IslandWindowController?

    func applicationWillFinishLaunching(_ notification: Notification) {
        Prefs.registerDefaults()
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleURL(_:withReply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        windowController = IslandWindowController(model: model)
        model.start()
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
