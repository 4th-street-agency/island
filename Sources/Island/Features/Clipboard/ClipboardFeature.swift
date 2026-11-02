import AppKit
import ImageIO
import UniformTypeIdentifiers
import IslandCore

@MainActor
final class ClipboardFeature: ObservableObject, IslandFeature {
    @Published private(set) var entries: [ClipEntry] = []
    @Published private(set) var isEnabled = false
    @Published private(set) var errorText: String?

    private let hub: ActivityHub
    /// Owns the store on its own queue; nil until it opens.
    private var worker: ClipboardWorker?
    private var opening = false
    private var timer: Timer?
    private var lastChangeCount = NSPasteboard.general.changeCount
    private var ownWriteCount: Int?
    /// Small row pictures for image entries, the 50 most recently drawn (2026-10-30: the decoded cache had no bound).
    private var thumbnails = RecentCache<UUID, NSImage>(limit: 50)
    private var loadingThumbnails = Set<UUID>()
    private var icons: [String: NSImage] = [:]
    private var names: [String: String] = [:]
    private var lastPrune = Date()
    private var retentionDays: Int?

    init(hub: ActivityHub) {
        self.hub = hub
        hub.everySecond { [weak self] now in
            guard let self, self.isEnabled, now.timeIntervalSince(self.lastPrune) > 3600 else { return }
            self.lastPrune = now
            let days = Prefs.int(.clipboardRetentionDays)
            self.perform { try $0.prune(retentionDays: days, now: now) }
        }
        // Copying a tray file records a row pointing inside the tray folder; once the tray deletes that copy for
        // good, the row would only ever paste a dead file.
        trayObserver = NotificationCenter.default.addObserver(forName: TrayFeature.copiesDeleted, object: nil,
                                                              queue: .main) { [weak self] note in
            let folders = note.userInfo?[TrayFeature.foldersKey] as? [URL] ?? []
            MainActor.assumeIsolated { self?.dropRows(pointingInto: folders) }
        }
    }

    private var trayObserver: NSObjectProtocol?

    private func dropRows(pointingInto folders: [URL]) {
        guard !folders.isEmpty else { return }
        let trayRoot = IslandPaths.tray()
        perform { store in
            try store.dropEntries(pointingInto: folders, trayRoot: trayRoot) { FileManager.default.fileExists(atPath: $0) }
        }
    }

    /// A files row none of whose files are still there (drawn greyed out).
    func isGone(_ entry: ClipEntry) -> Bool {
        entry.filesAreGone { FileManager.default.fileExists(atPath: $0) }
    }

    func syncWithPrefs() {
        let enabled = Prefs.on(.clipboardEnabled, .clipboard)
        // A shorter retention applies at once rather than on the next hourly prune.
        let retention = Prefs.int(.clipboardRetentionDays)
        if retention != retentionDays {
            let changed = retentionDays != nil
            retentionDays = retention
            if changed { perform { try $0.prune(retentionDays: retention, now: Date()) } }
        }
        if enabled, timer == nil {
            startPolling()
            isEnabled = true
            openStoreIfNeeded()
        } else if !enabled, let timer {
            timer.invalidate()
            self.timer = nil
            isEnabled = false
        }
    }

    /// Opening decrypts the whole history and may trim an oversized store, so it runs on the worker's queue.
    private func openStoreIfNeeded() {
        guard worker == nil, !opening else { return }
        opening = true
        ClipboardWorker.open(root: IslandPaths.clipboard(), retentionDays: Prefs.int(.clipboardRetentionDays)) { [weak self] result in
            guard let self else { return }
            self.opening = false
            switch result {
            case .success(let (worker, entries)):
                self.worker = worker
                self.entries = entries
                self.errorText = nil
            case .failure:
                self.errorText = "Clipboard history couldn't be opened."
            }
        }
    }

    private func startPolling() {
        lastChangeCount = NSPasteboard.general.changeCount
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    private var ignoredApps: Set<String> {
        Set(Prefs.string(.clipboardIgnoredApps).split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    /// On main only the cheap checks (has it changed, what types, which app); reading the contents, converting and
    /// scaling an image, encrypting and writing all happen on the worker's queue.
    private func poll() {
        let pasteboard = NSPasteboard.general
        let count = pasteboard.changeCount
        // Not advanced while the store is still opening, so the copy then is recorded once it is open.
        guard count != lastChangeCount, worker != nil else { return }
        lastChangeCount = count
        guard count != ownWriteCount else { return }
        let types = pasteboard.types?.map(\.rawValue) ?? []
        let source = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard ClipboardFilter.shouldRecord(types: types, sourceApp: source, ignoredApps: ignoredApps) else { return }
        let now = Date()
        perform { store in
            guard let copied = ClipboardCapture.read(changeCount: count, sourceApp: source, at: now) else { return }
            try store.add(copied.entry, imageData: copied.imageData)
        }
    }

    /// Runs `work` on the worker's queue, then publishes the entries (or the error) on main.
    private func perform(_ work: @escaping (ClipboardStore) throws -> Void) {
        worker?.perform(work) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let entries):
                self.entries = entries
                self.errorText = nil
            case .failure(let failure):
                self.entries = failure.entries
                self.errorText = "Couldn't save your clipboard history."
                NSLog("Island clipboard save failed: %{public}@", String(describing: failure.error))
            }
        }
    }

    /// Puts the entry back on the pasteboard. Returns false, having said why, when there was nothing to write
    /// (the files are gone, the image could not be read).
    @discardableResult
    func copyBack(_ entry: ClipEntry) -> Bool {
        let pasteboard = NSPasteboard.general
        // Nothing is cleared until there is something to write.
        switch entry.kind {
        case .text, .link:
            pasteboard.clearContents()
            pasteboard.setString(entry.text ?? "", forType: .string)
        case .image:
            guard let data = worker?.imageData(for: entry) else {
                notice(title: "Couldn't copy that", subtitle: "The image could not be read", symbol: "exclamationmark.triangle.fill")
                return false
            }
            pasteboard.clearContents()
            pasteboard.setData(data, forType: .png)
        case .files:
            // Files that are gone are skipped; with none left, nothing is written.
            let files = entry.existingFiles { FileManager.default.fileExists(atPath: $0) }
            guard !files.isEmpty else {
                notice(title: "File is gone", subtitle: String(entry.preview.prefix(40)), symbol: "exclamationmark.triangle.fill")
                return false
            }
            pasteboard.clearContents()
            pasteboard.writeObjects(files.map { URL(fileURLWithPath: $0) as NSURL })
        }
        ownWriteCount = pasteboard.changeCount
        notice(title: "Copied", subtitle: String(entry.preview.prefix(40)), symbol: "doc.on.doc.fill")
        return true
    }

    private func notice(title: String, subtitle: String, symbol: String) {
        let now = Date()
        let failed = title != "Copied"
        hub.send(.upsert(LiveActivity(id: "clipboard.copied", kind: .notice, presentation: .peek, startedAt: now,
                                      expiresAt: now.addingTimeInterval(failed ? 2.5 : 1.8), title: title,
                                      subtitle: subtitle, symbol: symbol, tintHex: failed ? "#FF9F0A" : "#FFFFFF")))
    }

    func togglePin(_ entry: ClipEntry) {
        perform { try $0.togglePin(entry.id) }
    }

    func delete(_ entry: ClipEntry) {
        thumbnails[entry.id] = nil
        perform { try $0.delete([entry.id]) }
    }

    func clearHistory() {
        thumbnails.removeAll()
        perform { try $0.clearUnpinned() }
    }

    /// The row's small picture; nil while it loads off main (the row redraws when it is ready).
    func image(for entry: ClipEntry) -> NSImage? {
        if let cached = thumbnails[entry.id] { return cached }
        guard let worker, entry.kind == .image, !loadingThumbnails.contains(entry.id) else { return nil }
        loadingThumbnails.insert(entry.id)
        DispatchQueue.global(qos: .userInitiated).async {
            let image = worker.imageData(for: entry).flatMap { ClipboardCapture.thumbnail(of: $0, maxPixels: 64) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.loadingThumbnails.remove(entry.id)
                    guard let image else { return }
                    self.objectWillChange.send()
                    self.thumbnails[entry.id] = image
                }
            }
        }
        return nil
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
            // The PNG is decrypted off main, only when the drop asks for it.
            guard let worker else { return NSItemProvider() }
            let provider = NSItemProvider()
            provider.registerDataRepresentation(forTypeIdentifier: UTType.png.identifier, visibility: .all) { completion in
                DispatchQueue.global(qos: .userInitiated).async { completion(worker.imageData(for: entry), nil) }
                return nil
            }
            return provider
        case .files:
            if let first = entry.files?.first, let provider = NSItemProvider(contentsOf: URL(fileURLWithPath: first)) { return provider }
            return NSItemProvider()
        }
    }
}

/// The clipboard store and the serial queue it lives on. Every call that changes the store, or reads the pasteboard
/// for it, runs on `queue`.
final class ClipboardWorker: @unchecked Sendable {
    struct Failure: Error {
        let error: Error
        /// The history as it is on disk after the failure.
        let entries: [ClipEntry]
    }

    private let queue = DispatchQueue(label: "com.island.clipboard", qos: .utility)
    private let store: ClipboardStore

    private init(store: ClipboardStore) {
        self.store = store
    }

    /// Opens (and prunes, which also trims to the size cap) the store on a new worker's queue.
    static func open(root: URL, retentionDays: Int,
                     completion: @escaping @MainActor (Result<(ClipboardWorker, [ClipEntry]), Error>) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let result: Result<(ClipboardWorker, [ClipEntry]), Error>
            do {
                let store = try ClipboardStore(root: root)
                try store.prune(retentionDays: retentionDays, now: Date())
                result = .success((ClipboardWorker(store: store), store.entries))
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { completion(result) } }
        }
    }

    func perform(_ work: @escaping (ClipboardStore) throws -> Void,
                 done: @escaping @MainActor (Result<[ClipEntry], Failure>) -> Void) {
        queue.async { [store] in
            let result: Result<[ClipEntry], Failure>
            do {
                try work(store)
                result = .success(store.entries)
            } catch {
                try? store.load()
                result = .failure(Failure(error: error, entries: store.entries))
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { done(result) } }
        }
    }

    /// Safe from any thread: it reads only the store's folder and key, which never change.
    func imageData(for entry: ClipEntry) -> Data? {
        store.imageData(for: entry)
    }
}

/// Reading one copy off the pasteboard, off main.
enum ClipboardCapture {
    struct Copied {
        let entry: ClipEntry
        let imageData: Data?
    }

    /// The copy as an entry: files, else an image (PNG, or TIFF converted; scaled to a 2560 longest side when its
    /// PNG is over 12 MB, rather than skipped), else text. Nil when there is nothing to keep or the pasteboard
    /// changed again while it was read.
    static func read(changeCount: Int, sourceApp: String?, at now: Date) -> Copied? {
        let pasteboard = NSPasteboard.general
        var copied: Copied?
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            copied = Copied(entry: ClipEntry(kind: .files, files: urls.map(\.path), sourceApp: sourceApp, copiedAt: now),
                            imageData: nil)
        } else if let png = storablePNG(png: pasteboard.data(forType: .png), tiff: { pasteboard.data(forType: .tiff) }) {
            copied = Copied(entry: ClipEntry(kind: .image, sourceApp: sourceApp, copiedAt: now), imageData: png)
        } else if let text = pasteboard.string(forType: .string), ClipboardFilter.keepsText(text),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            copied = Copied(entry: ClipEntry.textEntry(text, sourceApp: sourceApp, at: now), imageData: nil)
        }
        guard pasteboard.changeCount == changeCount else { return nil }
        return copied
    }

    /// The PNG to keep: the copied PNG when it is small enough, else the image re-encoded, scaled down when big.
    static func storablePNG(png: Data?, tiff: () -> Data?) -> Data? {
        if let png, !ClipboardImages.needsScaling(byteCount: png.count) { return png }
        guard let data = png ?? tiff(), let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0 else { return nil }
        if png == nil, let full = CGImageSourceCreateImageAtIndex(source, 0, nil), let encoded = encodePNG(full),
           !ClipboardImages.needsScaling(byteCount: encoded.count) {
            return encoded
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = (properties?[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let height = (properties?[kCGImagePropertyPixelHeight] as? Int) ?? 0
        guard ClipboardImages.scaledSize(width: width, height: height) != nil else {
            // Already within 2560 but still a big PNG: kept as it is (the store's size cap still applies).
            return png ?? CGImageSourceCreateImageAtIndex(source, 0, nil).flatMap(encodePNG)
        }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: ClipboardImages.maxSide]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).flatMap(encodePNG)
    }

    /// A small picture for a row, decoded off main.
    static func thumbnail(of data: Data, maxPixels: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: maxPixels]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    private static func encodePNG(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
