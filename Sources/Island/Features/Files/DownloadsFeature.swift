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

    init(hub: ActivityHub) {
        self.hub = hub
        hub.everySecond { [weak self] now in
            guard let self, !self.active.isEmpty else { return }
            self.poll(now)
        }
    }

    func syncWithPrefs() {
        let enabled = Prefs.bool(.downloadsEnabled)
        if enabled, watcher == nil {
            watcher = DirectoryWatcher(url: directory) { [weak self] in
                MainActor.assumeIsolated { self?.poll(Date()) }
            }
            poll(Date())
        } else if !enabled, watcher != nil {
            watcher = nil
            active = []
            hub.send(.remove(id: "download"))
        }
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
            hub.send(.upsert(LiveActivity(id: "download.done", kind: .download, presentation: .peek, startedAt: now,
                                          expiresAt: now.addingTimeInterval(3), title: "Downloaded",
                                          subtitle: finished.name, symbol: "checkmark.circle.fill",
                                          tintHex: "#34C759", priority: 70)))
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
}
