import Foundation
import IslandCore

@MainActor
final class ScreenshotFeature: IslandFeature {
    private let hub: ActivityHub
    private let tray: TrayFeature
    private var watcher: DirectoryWatcher?
    private var directory: URL?
    private var seen = Set<String>()
    /// The newest screenshot or recording announced, for a click on its menu bar item.
    private var lastSaved: URL?
    /// True while the folder is being opened off main (possibly behind a permission prompt), so repeated
    /// `syncWithPrefs` calls do not start another attempt.
    private var opening = false
    /// Whether the screenshot folder opened last time it was tried (nil before the first try), for the tour.
    private(set) var folderAccess: Bool?

    init(hub: ActivityHub, tray: TrayFeature) {
        self.hub = hub
        self.tray = tray
    }

    func syncWithPrefs() {
        let enabled = Prefs.on(.screenshotsToTray, .tray)
        // Held on a fresh install until the tour's Grant button: opening the folder is what asks macOS.
        if enabled, watcher == nil, !opening, !PermissionGate.holds(.files) {
            let folder = Self.folder()
            opening = true
            DirectoryWatcher.open(url: folder, onChange: { [weak self] in
                MainActor.assumeIsolated { self?.scan() }
            }, completion: { [weak self] watcher, names in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.opening = false
                    self.folderAccess = watcher != nil
                    // Turned off while the folder was opening: let the watcher go.
                    guard Prefs.on(.screenshotsToTray, .tray) else { return }
                    self.directory = folder
                    self.seen = Set(names)
                    self.watcher = watcher
                }
            })
        } else if !enabled {
            watcher = nil
        }
    }

    /// The tour's Grant button: opens the folder the same way, off main, even with screenshots turned off.
    func askForAccess() {
        PermissionGate.release(.files)
        guard !Prefs.bool(.screenshotsToTray), !opening else { return }
        DirectoryWatcher.open(url: Self.folder(), onChange: {}, completion: { [weak self] watcher, _ in
            MainActor.assumeIsolated { self?.folderAccess = watcher != nil }
        })
    }

    private static func folder() -> URL {
        let value = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
        return ScreenshotFiles.directory(fromDefaultsValue: value, home: FileManager.default.homeDirectoryForCurrentUser)
    }

    /// Its tray item, while the tray still has it.
    var lastSavedItem: TrayItem? { lastSaved.flatMap { tray.store.item(referencing: $0.path) } }

    private func scan() {
        guard let directory, let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where !seen.contains(name) {
            seen.insert(name)
            guard ScreenshotFiles.isScreenshot(filename: name) else { continue }
            let url = directory.appendingPathComponent(name)
            tray.addReference(url)
            lastSaved = url
            let now = Date()
            let recording = ScreenshotFiles.kind(of: name) == .file
            hub.send(.upsert(LiveActivity(id: MenuBarMarkup.savedID, kind: .screenshot, presentation: .peek, startedAt: now,
                                          expiresAt: now.addingTimeInterval(3),
                                          title: recording ? "Recording saved" : "Screenshot saved",
                                          subtitle: "In the tray, ready to drag", symbol: "camera.viewfinder",
                                          tintHex: "#64D2FF")))
        }
    }
}
