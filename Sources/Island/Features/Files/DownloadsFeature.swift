import Foundation
import IslandCore

@MainActor
final class DownloadsFeature: ObservableObject, IslandFeature {
    @Published private(set) var active: [DownloadProgress] = []

    private let hub: ActivityHub
    private let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
    private var watcher: DirectoryWatcher?
    private var tracker = DownloadProgressTracker()
    private var startedAt = Date()
    /// True while the folder is being opened off main (possibly behind a permission prompt).
    private var opening = false
    /// Whether the Downloads folder opened last time it was tried (nil before the first try), for the tour.
    private(set) var folderAccess: Bool?

    init(hub: ActivityHub) {
        self.hub = hub
        hub.everySecond { [weak self] now in
            guard let self, !self.active.isEmpty else { return }
            self.poll(now)
        }
    }

    func syncWithPrefs() {
        let enabled = Prefs.on(.downloadsEnabled, .tray)
        // Held on a fresh install until the tour's Grant button: opening the folder is what asks macOS.
        if enabled, watcher == nil, !opening, !PermissionGate.holds(.files) {
            opening = true
            DirectoryWatcher.open(url: directory, onChange: { [weak self] in
                MainActor.assumeIsolated { self?.poll(Date()) }
            }, completion: { [weak self] watcher, _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.opening = false
                    self.folderAccess = watcher != nil
                    // Turned off while the folder was opening: let the watcher go.
                    guard Prefs.on(.downloadsEnabled, .tray), let watcher else { return }
                    self.watcher = watcher
                    self.poll(Date())
                }
            })
        } else if !enabled, watcher != nil {
            watcher = nil
            active = []
            hub.send(.remove(id: "download"))
        }
    }

    /// The tour's Grant button: opens the folder the same way, off main, even with downloads turned off.
    func askForAccess() {
        PermissionGate.release(.files)
        guard !Prefs.bool(.downloadsEnabled), !opening else { return }
        DirectoryWatcher.open(url: directory, onChange: {}, completion: { [weak self] watcher, _ in
            MainActor.assumeIsolated { self?.folderAccess = watcher != nil }
        })
    }

    private func poll(_ now: Date) {
        guard watcher != nil else { return }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        var current: [DownloadProgress] = []
        for name in names {
            guard let kind = DownloadClassifier.kind(of: name) else { continue }
            let url = directory.appendingPathComponent(name)
            let bytes: (received: Int64, total: Int64?)?
            switch kind {
            case .safari:
                bytes = (try? Data(contentsOf: url.appendingPathComponent("Info.plist")))
                    .flatMap { SafariDownloadInfo.progress(fromInfoPlist: $0) }
            case .chromium, .firefox:
                bytes = ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)
                    .map { ($0.int64Value, nil) }
            }
            guard let bytes else { continue }
            current.append(tracker.update(id: name, name: DownloadClassifier.displayName(of: name),
                                          received: bytes.received, total: bytes.total, at: now))
        }

        let currentIDs = Set(current.map(\.id))
        for finished in active where !currentIDs.contains(finished.id) {
            tracker.forget(id: finished.id)
            announceIfCompleted(tempName: finished.id)
        }
        if active.isEmpty, !current.isEmpty { startedAt = now }
        active = current

        if let top = current.max(by: { $0.received < $1.received }) {
            hub.send(.upsert(LiveActivity(id: "download", kind: .download, presentation: .compact, startedAt: startedAt,
                                          subtitle: top.fraction == nil ? ByteText.rate(top.bytesPerSecond) : nil,
                                          symbol: "arrow.down", tintHex: "#64D2FF", progress: top.fraction)))
        } else {
            hub.send(.remove(id: "download"))
        }
    }

    /// "Downloaded" only for a file that finished: 2 s after its temporary file goes, the final file must be there,
    /// under its final name, with bytes in it. A cancelled or failed download (both files gone, or an empty one
    /// left behind) says nothing.
    private func announceIfCompleted(tempName: String) {
        guard let name = DownloadClassifier.finalName(of: tempName) else { return }
        let url = directory.appendingPathComponent(name)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.watcher != nil else { return }
                let size = ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value
                guard DownloadClassifier.isCompleted(name: name, size: size) else { return }
                let now = Date()
                self.hub.send(.upsert(LiveActivity(id: "download.done", kind: .download, presentation: .peek, startedAt: now,
                                                   expiresAt: now.addingTimeInterval(3), title: "Downloaded",
                                                   subtitle: name, symbol: "checkmark.circle.fill",
                                                   tintHex: "#34C759", priority: 70)))
            }
        }
    }
}
