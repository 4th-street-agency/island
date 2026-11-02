import AppKit
import IslandCore

@MainActor
final class ClipboardFeature: ObservableObject, IslandFeature {
    @Published private(set) var entries: [ClipEntry] = []
    @Published private(set) var isEnabled = false
    @Published private(set) var errorText: String?

    private let hub: ActivityHub
    private var store: ClipboardStore?
    private var timer: Timer?
    private var lastChangeCount = NSPasteboard.general.changeCount
    private var ownWriteCount: Int?
    private var images: [UUID: NSImage] = [:]
    private var icons: [String: NSImage] = [:]
    private var names: [String: String] = [:]
    private var lastPrune = Date()
    private var retentionDays: Int?

    init(hub: ActivityHub) {
        self.hub = hub
        hub.everySecond { [weak self] now in
            guard let self, self.isEnabled, now.timeIntervalSince(self.lastPrune) > 3600 else { return }
            self.lastPrune = now
            try? self.store?.prune(retentionDays: Prefs.int(.clipboardRetentionDays), now: now)
            self.entries = self.store?.entries ?? []
        }
    }

    func syncWithPrefs() {
        let enabled = Prefs.on(.clipboardEnabled, .clipboard)
        // A shorter retention applies at once rather than on the next hourly prune.
        let retention = Prefs.int(.clipboardRetentionDays)
        if retention != retentionDays {
            let changed = retentionDays != nil
            retentionDays = retention
            if changed, let store {
                try? store.prune(retentionDays: retention, now: Date())
                entries = store.entries
            }
        }
        if enabled, timer == nil {
            do {
                let store = try ClipboardStore(root: IslandPaths.clipboard())
                try store.prune(retentionDays: Prefs.int(.clipboardRetentionDays), now: Date())
                self.store = store
                entries = store.entries
                errorText = nil
            } catch {
                errorText = "Clipboard history couldn't be opened."
            }
            lastChangeCount = NSPasteboard.general.changeCount
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.poll() }
            }
            isEnabled = true
        } else if !enabled, let timer {
            timer.invalidate()
            self.timer = nil
            isEnabled = false
        }
    }

    private var ignoredApps: Set<String> {
        Set(Prefs.string(.clipboardIgnoredApps).split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    private func poll() {
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount
        guard pasteboard.changeCount != ownWriteCount, let store else { return }
        let types = pasteboard.types?.map(\.rawValue) ?? []
        let source = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard ClipboardFilter.shouldRecord(types: types, sourceApp: source, ignoredApps: ignoredApps) else { return }

        let now = Date()
        var entry: ClipEntry?
        var imageData: Data?
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            entry = ClipEntry(kind: .files, files: urls.map(\.path), sourceApp: source, copiedAt: now)
        } else if let png = pasteboard.data(forType: .png)
                    ?? pasteboard.data(forType: .tiff).flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }),
                  png.count <= 12_000_000 {
            entry = ClipEntry(kind: .image, sourceApp: source, copiedAt: now)
            imageData = png
        } else if let text = pasteboard.string(forType: .string), ClipboardFilter.keepsText(text),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            entry = ClipEntry.textEntry(text, sourceApp: source, at: now)
        }
        guard let entry else { return }
        do {
            try store.add(entry, imageData: imageData)
            entries = store.entries
            errorText = nil
        } catch {
            try? store.load()
            entries = store.entries
            errorText = "Couldn't save your clipboard history."
            NSLog("Island clipboard save failed: %{public}@", String(describing: error))
        }
    }

    func copyBack(_ entry: ClipEntry) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        switch entry.kind {
        case .text, .link:
            pasteboard.setString(entry.text ?? "", forType: .string)
        case .image:
            if let data = store?.imageData(for: entry) { pasteboard.setData(data, forType: .png) }
        case .files:
            pasteboard.writeObjects((entry.files ?? []).map { URL(fileURLWithPath: $0) as NSURL })
        }
        ownWriteCount = pasteboard.changeCount
        let now = Date()
        hub.send(.upsert(LiveActivity(id: "clipboard.copied", kind: .notice, presentation: .peek, startedAt: now,
                                      expiresAt: now.addingTimeInterval(1.8), title: "Copied",
                                      subtitle: String(entry.preview.prefix(40)), symbol: "doc.on.doc.fill",
                                      tintHex: "#FFFFFF")))
    }

    func togglePin(_ entry: ClipEntry) {
        guard let store else { return }
        do {
            try store.togglePin(entry.id)
            entries = store.entries
            errorText = nil
        } catch {
            try? store.load()
            entries = store.entries
            errorText = "Couldn't save your clipboard history."
            NSLog("Island clipboard save failed: %{public}@", String(describing: error))
        }
    }

    func delete(_ entry: ClipEntry) {
        guard let store else { return }
        do {
            try store.delete([entry.id])
            images[entry.id] = nil
            entries = store.entries
            errorText = nil
        } catch {
            try? store.load()
            entries = store.entries
            errorText = "Couldn't save your clipboard history."
            NSLog("Island clipboard save failed: %{public}@", String(describing: error))
        }
    }

    func clearHistory() {
        guard let store else { return }
        do {
            try store.clearUnpinned()
            images.removeAll()
            entries = store.entries
            errorText = nil
        } catch {
            try? store.load()
            entries = store.entries
            errorText = "Couldn't save your clipboard history."
            NSLog("Island clipboard save failed: %{public}@", String(describing: error))
        }
    }

    func image(for entry: ClipEntry) -> NSImage? {
        if let cached = images[entry.id] { return cached }
        guard let data = store?.imageData(for: entry), let image = NSImage(data: data) else { return nil }
        images[entry.id] = image
        return image
    }

    func appIcon(for bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let cached = icons[bundleID] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icons[bundleID] = icon
        return icon
    }

    /// The source app's name for search ("Notes" for com.apple.Notes), cached with its icon's lookup.
    func appName(for bundleID: String) -> String? {
        if let cached = names[bundleID] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path)
        names[bundleID] = name
        return name
    }

    func dragProvider(for entry: ClipEntry) -> NSItemProvider {
        switch entry.kind {
        case .text:
            return NSItemProvider(object: (entry.text ?? "") as NSString)
        case .link:
            if let text = entry.text, let url = URL(string: text) { return NSItemProvider(object: url as NSURL) }
            return NSItemProvider(object: (entry.text ?? "") as NSString)
        case .image:
            if let image = image(for: entry) { return NSItemProvider(object: image) }
            return NSItemProvider()
        case .files:
            if let first = entry.files?.first, let provider = NSItemProvider(contentsOf: URL(fileURLWithPath: first)) { return provider }
            return NSItemProvider()
        }
    }
}
