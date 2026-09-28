import Foundation
import IslandCore

@MainActor
final class ScreenshotFeature: IslandFeature {
    private let hub: ActivityHub
    private let tray: TrayFeature
    private var watcher: DirectoryWatcher?
    private var directory: URL?
    private var seen = Set<String>()

    init(hub: ActivityHub, tray: TrayFeature) {
        self.hub = hub
        self.tray = tray
    }

    func syncWithPrefs() {
        let enabled = Prefs.bool(.screenshotsToTray)
        if enabled, watcher == nil {
            let value = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
            let folder = ScreenshotFiles.directory(fromDefaultsValue: value, home: FileManager.default.homeDirectoryForCurrentUser)
            directory = folder
            seen = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            watcher = DirectoryWatcher(url: folder) { [weak self] in
                MainActor.assumeIsolated { self?.scan() }
            }
        } else if !enabled {
            watcher = nil
        }
    }

    private func scan() {
        guard let directory, let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where !seen.contains(name) {
            seen.insert(name)
            guard ScreenshotFiles.isScreenshot(filename: name) else { continue }
            tray.addReference(directory.appendingPathComponent(name))
            let now = Date()
            hub.send(.upsert(LiveActivity(id: "screenshot", kind: .screenshot, presentation: .peek, startedAt: now,
                                          expiresAt: now.addingTimeInterval(3), title: "Screenshot saved",
                                          subtitle: "In the tray, ready to drag", symbol: "camera.viewfinder",
                                          tintHex: "#64D2FF")))
        }
    }
}
