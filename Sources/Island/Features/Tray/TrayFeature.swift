import AppKit
import UniformTypeIdentifiers
import IslandCore

@MainActor
final class TrayFeature: ObservableObject, IslandFeature {
    @Published private(set) var items: [TrayItem] = [] {
        // Items that leave the tray leave the selection and the open stacks.
        didSet { pruneSelection() }
    }
    let store: TrayStore
    let thumbnails = ThumbnailCache()
    /// Set by `AppModel`: opens an image in the Annotate editor.
    var onEdit: ((TrayItem) -> Void)?
    private let hub: ActivityHub

    init(hub: ActivityHub) {
        self.hub = hub
        store = TrayStore(root: IslandPaths.tray())
        items = store.items
        // Copy folders a crash or a quit inside the Undo window left behind, found now (before anything is added)
        // and deleted off the main thread. Only folders inside the tray folder named like an item id (`TrayStore`).
        let leftovers = store.leftoverFolders(now: Date())
        if !leftovers.isEmpty {
            Task.detached(priority: .utility) {
                for folder in leftovers { try? FileManager.default.removeItem(at: folder) }
            }
        }
        hub.everySecond { [weak self] now in self?.finishRemovals(at: now) }
        // Quitting inside the Undo window still deletes what was removed.
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.finishRemovals(at: nil) }
        }
    }

    private var terminationObserver: NSObjectProtocol?

    /// The tray is always available; dropping while dragging is gated by `DragWatcher`.
    func syncWithPrefs() {}

    /// Called before the AirDrop picker opens, so the open panel gets out of its way.
    var collapseIsland: (() -> Void)?

    /// Saves dropped files, links, images and text to the tray.
    func accept(_ providers: [NSItemProvider]) -> Bool {
        // A drag that started in the tray is never added back (spec "Dragging").
        guard !isDraggingOut else { return false }
        return DroppedItem.load(providers) { items in
            MainActor.assumeIsolated {
                for item in items { self.add(item) }
            }
        }
    }

    /// Opens the AirDrop picker with whatever was dropped.
    func airDrop(_ providers: [NSItemProvider]) -> Bool {
        DroppedItem.load(providers) { items in
            MainActor.assumeIsolated {
                if items.isEmpty { self.reportAirDropFailure() } else { self.sendViaAirDrop(items.map(\.shareable)) }
            }
        }
    }

    private func add(_ item: DroppedItem) {
        switch item {
        case .file(let url): addFile(url)
        case .link(let url): addLink(url)
        case .image(let image):
            guard let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
            addImageData(png)
        case .text(let text): addText(text)
        }
    }

    func addFile(_ url: URL) {
        let id = UUID()
        let root = store.root
        let name = url.lastPathComponent
        let isImage = UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let path = try TrayStore.copyIntoTray(url, root: root, id: id)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.insert(TrayItem(id: id, kind: isImage ? .image : .file, name: name, storedPath: path, addedAt: Date()))
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self.reportSaveFailure(name: name, error: error) }
                }
            }
        }
    }

    /// For screenshots: listed in the tray but left where macOS saved them. A screen recording is kept as a file.
    func addReference(_ url: URL) {
        guard store.item(referencing: url.path) == nil else { return }
        let name = url.lastPathComponent
        insert(TrayItem(kind: ScreenshotFiles.kind(of: name), name: name, referencePath: url.path, addedAt: Date()),
               announce: false)
    }

    func addLink(_ url: URL) {
        insert(TrayItem(kind: .link, name: url.host ?? url.absoluteString, link: url.absoluteString, addedAt: Date()))
    }

    func addText(_ text: String) {
        let name = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        insert(TrayItem(kind: .text, name: name.isEmpty ? "Text" : name, text: text, addedAt: Date()))
    }

    func addImageData(_ png: Data) {
        let id = UUID()
        do {
            let path = try TrayStore.writeIntoTray(png, name: "Image.png", root: store.root, id: id)
            insert(TrayItem(id: id, kind: .image, name: "Image.png", storedPath: path, addedAt: Date()))
        } catch {
            reportSaveFailure(name: "Image.png", error: error)
        }
    }

    /// A capture, written into the tray under its own name. No "Saved to the tray" peek: the capture card says it.
    @discardableResult
    func addCapture(_ png: Data, name: String) -> TrayItem? {
        let id = UUID()
        do {
            let path = try TrayStore.writeIntoTray(png, name: name, root: store.root, id: id)
            let item = TrayItem(id: id, kind: .image, name: name, storedPath: path, addedAt: Date())
            insert(item, announce: false)
            return item
        } catch {
            reportSaveFailure(name: name, error: error)
            return nil
        }
    }

    /// A finished screen recording, moved into the tray as Island's own copy (2026-10-26).
    func addRecording(_ file: URL, name: String) -> TrayItem? {
        let id = UUID()
        do {
            let folder = store.root.appendingPathComponent(id.uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: file, to: folder.appendingPathComponent(name))
            let item = TrayItem(id: id, kind: .file, name: name, storedPath: "\(id.uuidString)/\(name)", addedAt: Date())
            insert(item, announce: false)
            return item
        } catch {
            reportSaveFailure(name: name, error: error)
            return nil
        }
    }

    func fileURL(for item: TrayItem) -> URL? {
        store.fileURL(for: item)
    }

    /// Takes it out of the tray; its copy is deleted after the Undo window (`TrayRemovals.delay`).
    func remove(_ item: TrayItem) {
        remove(items: [item])
    }

    // MARK: Remove and Undo (2026-10-30)

    /// Removed items whose copies are not deleted yet; the tray shows "Removed N items" with Undo while any wait.
    @Published private(set) var removals = TrayRemovals()

    /// Posted with the folders of Island's own copies once they are deleted for good (`foldersKey`: `[URL]`), so
    /// clipboard history can drop rows that point into them.
    static let copiesDeleted = Notification.Name("IslandTrayCopiesDeleted")
    static let foldersKey = "folders"

    /// Takes every item out of the tray with one index write; their copies wait out the Undo window.
    func remove(items removed: [TrayItem]) {
        let taken = store.take(removed.map(\.id))
        guard !taken.isEmpty else { return }
        items = store.items
        removals.add(taken, at: Date())
    }

    /// Puts back everything removed in the Undo window.
    func undoRemove() {
        let restored = removals.undo()
        guard !restored.isEmpty else { return }
        announceDeleted(store.restore(restored))
        items = store.items
    }

    /// Deletes the copies of removed items once their wait is over; with nil (quitting), at once.
    private func finishRemovals(at now: Date?) {
        let due = now.map { removals.takeDue(at: $0) } ?? removals.takeAll()
        guard !due.isEmpty else { return }
        store.deleteCopies(of: due)
        announceDeleted(due)
    }

    /// Items gone for good (removed, or pushed out by the item limit): drop their thumbnails and tell clipboard
    /// history which of Island's copies no longer exist.
    private func announceDeleted(_ gone: [TrayItem]) {
        guard !gone.isEmpty else { return }
        for item in gone { thumbnails.invalidate(item.id) }
        let folders = gone.compactMap(store.copyFolder(of:))
        guard !folders.isEmpty else { return }
        NotificationCenter.default.post(name: Self.copiesDeleted, object: self, userInfo: [Self.foldersKey: folders])
    }

    /// A double click or the menu's Open: a screenshot opens in the Annotate editor rather than Preview while Capture is
    /// on (Isaac 2026-11-12); anything else, or `inDefaultApp`, opens in its default app.
    func open(_ item: TrayItem, inDefaultApp: Bool = false) {
        // Opening hands the item to another app or the editor: the selection (and the panel's hold on it) ends here.
        clearSelection()
        guard !isMissing(item) else { return reportMissing([item]) }
        if !inDefaultApp, FeatureSwitch.capture.isOn, let edit = onEdit, TrayItem.markupTarget([item]) != nil {
            return edit(item)
        }
        if let url = store.fileURL(for: item) { NSWorkspace.shared.open(url) }
        else if let link = item.link, let url = URL(string: link) { NSWorkspace.shared.open(url) }
        KeyboardHandBack.now()
    }

    /// The name of the app that opens `item` outside Island, for the card menu ("Open in Preview").
    func defaultAppName(for item: TrayItem) -> String? {
        guard let url = store.fileURL(for: item), let app = NSWorkspace.shared.urlForApplication(toOpen: url) else { return nil }
        return FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
    }

    func reveal(_ item: TrayItem) {
        guard !isMissing(item) else { return reportMissing([item]) }
        if let url = store.fileURL(for: item) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        KeyboardHandBack.now()
    }

    // MARK: Missing files (2026-10-30)

    /// A file or image whose file was moved or deleted outside Island (checked each time a card draws).
    func isMissing(_ item: TrayItem) -> Bool {
        guard item.kind == .file || item.kind == .image else { return false }
        guard let url = store.fileURL(for: item) else { return true }
        return !FileManager.default.fileExists(atPath: url.path)
    }

    /// The folder a missing file was in, when that folder is still there (for "Show Original Location").
    func originalLocation(of item: TrayItem) -> URL? {
        guard let folder = store.fileURL(for: item)?.deletingLastPathComponent() else { return nil }
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder) && isFolder.boolValue ? folder : nil
    }

    func showOriginalLocation(of item: TrayItem) {
        guard let folder = originalLocation(of: item) else { return }
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: folder.path)
        KeyboardHandBack.now()
    }

    /// "File is missing" (or "N files are missing") with the first one's name.
    func reportMissing(_ missing: [TrayItem]) {
        guard let first = missing.first else { return }
        showFailure(title: missing.count == 1 ? "File is missing" : "\(missing.count) files are missing", subtitle: first.name)
    }

    func airDrop(_ item: TrayItem) {
        guard !isMissing(item) else { return reportMissing([item]) }
        sendViaAirDrop([shareable(item)])
    }

    private func sendViaAirDrop(_ items: [Any]) {
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: items) else {
            reportAirDropFailure()
            return
        }
        collapseIsland?()
        NSApp.activate()
        service.perform(withItems: items)
    }

    func copy(_ item: TrayItem) {
        copy(items: [item])
    }

    func dragProvider(for item: TrayItem) -> NSItemProvider {
        switch item.kind {
        case .file, .image:
            if let url = store.fileURL(for: item), let provider = NSItemProvider(contentsOf: url) { return provider }
        case .link:
            if let link = item.link, let url = URL(string: link) { return NSItemProvider(object: url as NSURL) }
        case .text:
            return NSItemProvider(object: (item.text ?? "") as NSString)
        }
        return NSItemProvider()
    }

    private func shareable(_ item: TrayItem) -> Any {
        if let url = store.fileURL(for: item) { return url }
        if let link = item.link, let url = URL(string: link) { return url }
        return item.text ?? ""
    }

    private func insert(_ item: TrayItem, announce: Bool = true) {
        announceDeleted(store.insert(item))
        items = store.items
        guard announce else { return }
        let now = Date()
        hub.send(.upsert(LiveActivity(id: "tray.saved", kind: .trayDrop, presentation: .peek, startedAt: now,
                                      expiresAt: now.addingTimeInterval(2.5), title: "Saved to the tray",
                                      subtitle: item.name, symbol: "tray.and.arrow.down.fill", tintHex: "#64D2FF")))
    }

    private func reportSaveFailure(name: String, error: Error) {
        NSLog("Island tray save failed: %{public}@", String(describing: error))
        showFailure(title: "Couldn't save that", subtitle: name)
    }

    private func reportAirDropFailure() {
        showFailure(title: "AirDrop failed", subtitle: nil)
    }

    private func showFailure(title: String, subtitle: String?) {
        let now = Date()
        hub.send(.upsert(LiveActivity(id: "tray.failed", kind: .notice, presentation: .peek, startedAt: now,
                                      expiresAt: now.addingTimeInterval(2.5), title: title,
                                      subtitle: subtitle, symbol: "exclamationmark.triangle.fill", tintHex: "#FF9F0A")))
    }

    // MARK: Stacks and selection (2026-10-06)

    @Published private(set) var selection = TraySelection()
    /// Stacks opened in place: every id of each open stack (a stack is open when any of its ids is here); closed
    /// again when the panel closes.
    @Published var openStacks: Set<UUID> = []
    /// Set by `AppModel`: the selection changed (the panel's hold follows it).
    var onSelectionChange: (() -> Void)?
    /// Set by `AppModel`: a drag from the tray was dropped in another app.
    var onDroppedElsewhere: (() -> Void)?
    /// While a drag that started in the tray is in flight: the drop zone stays down and the tray ignores the drop.
    private(set) var isDraggingOut = false
    private var dragOutPoll: Timer?

    var entries: [TrayEntry] { TrayStacks.entries(items) }
    var order: [UUID] { items.map(\.id) }
    var selectedItems: [TrayItem] { items(for: selection.ordered(order)) }

    func items(for ids: [UUID]) -> [TrayItem] {
        ids.compactMap { id in items.first { $0.id == id } }
    }

    /// A click on a card standing for `ids`: ⌘ toggles, Shift extends, otherwise just this card.
    func click(_ ids: [UUID], modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.command) {
            selection.toggle(ids)
        } else if modifiers.contains(.shift) {
            selection.extend(to: ids, order: order)
        } else {
            selection.click(ids)
        }
        onSelectionChange?()
    }

    func selectAll() {
        selection.selectAll(order)
        onSelectionChange?()
    }

    func clearSelection() {
        guard !selection.isEmpty else { return }
        selection.clear()
        onSelectionChange?()
    }

    /// The one selected screenshot the selection bar's Markup button opens, when Capture is on (Isaac 2026-11-12).
    var markupItem: TrayItem? {
        guard FeatureSwitch.capture.isOn, onEdit != nil else { return nil }
        return TrayItem.markupTarget(selectedItems)
    }

    /// Opens the selected screenshot in the Annotate editor, as the card menu's Edit does, and clears the selection.
    func markupSelection() {
        guard let item = markupItem, let edit = onEdit else { return }
        clearSelection()
        edit(item)
    }

    func isOpen(_ entry: TrayEntry) -> Bool {
        TrayStacks.isOpen(entry, in: openStacks)
    }

    func openStack(_ entry: TrayEntry) {
        openStacks = TrayStacks.opening(entry, in: openStacks)
    }

    func closeStack(_ entry: TrayEntry) {
        openStacks = TrayStacks.closing(entry, in: openStacks)
    }

    func dragItems(for ids: [UUID]) -> [TrayItem] {
        items(for: selection.dragSet(for: ids, order: order))
    }

    func copySelection() {
        copy(items: selectedItems)
    }

    /// Every item as its own pasteboard item, in order: files as file URLs, images as their file URL plus PNG data
    /// (and TIFF when it is the only item, as the capture card copies), links as URLs, text as strings. Web apps
    /// (Slack, Google Docs, claude.ai) paste the picture from the image data; Finder pastes the file. Image files are
    /// read and encoded off the main thread (a 5K shot's TIFF is about 59 MB), then written unless something else was
    /// copied meanwhile, as `CaptureFeature.copy` does.
    func copy(items: [TrayItem]) {
        // A missing file is skipped (spec "Errors and edge cases") and said so; the pasteboard is only cleared once
        // there is something to write.
        reportMissing(items.filter(isMissing))
        let parts: [CopyPart] = items.compactMap { item in
            guard item.isImageFile else { return pasteboardWriter(for: item).map(CopyPart.ready) }
            guard let url = store.fileURL(for: item), FileManager.default.fileExists(atPath: url.path) else { return nil }
            return .image(url)
        }
        guard !parts.isEmpty else { return }
        copyGeneration += 1
        let images = parts.compactMap(\.imageURL)
        guard !images.isEmpty else { return Self.write(parts.compactMap(\.ready)) }
        let generation = copyGeneration, changeCount = NSPasteboard.general.changeCount
        let tiff = items.count == 1
        Task { @MainActor in
            let data = await Task.detached(priority: .userInitiated) {
                images.map { Self.imageData(url: $0, tiff: tiff) }
            }.value
            // A later copy, here or in any app, wins.
            guard generation == self.copyGeneration, NSPasteboard.general.changeCount == changeCount else { return }
            var next = data.makeIterator()
            Self.write(parts.map { part in
                part.ready ?? Self.imagePasteboardItem(url: part.imageURL!, data: next.next() ?? ImageData())
            })
        }
    }

    /// Bumped by every copy, so an image copy still encoding never overwrites a later one.
    private var copyGeneration = 0

    /// What `copy(items:)` writes for one item: a writer made at once, or an image file whose data is made off main.
    private enum CopyPart {
        case ready(NSPasteboardWriting)
        case image(URL)

        var ready: NSPasteboardWriting? { if case .ready(let writer) = self { writer } else { nil } }
        var imageURL: URL? { if case .image(let url) = self { url } else { nil } }
    }

    private static func write(_ writers: [NSPasteboardWriting]) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(writers)
    }

    /// One item's pasteboard writer (images as their file URL only); nil when its file is gone. Drags use it as is:
    /// the file URL is enough there and reading every file would delay the drag's start.
    func pasteboardWriter(for item: TrayItem) -> NSPasteboardWriting? {
        switch item.kind {
        case .file, .image:
            guard let url = store.fileURL(for: item), FileManager.default.fileExists(atPath: url.path) else { return nil }
            return url as NSURL
        case .link:
            return item.link.flatMap(URL.init(string:)).map { $0 as NSURL }
        case .text:
            return (item.text ?? "") as NSString
        }
    }

    /// An image file's PNG (a PNG file as is, anything else converted) and, when asked, its TIFF.
    private struct ImageData: Sendable {
        var png: Data?
        var tiff: Data?
    }

    /// Runs off the main thread.
    nonisolated private static func imageData(url: URL, tiff: Bool) -> ImageData {
        guard let data = try? Data(contentsOf: url) else { return ImageData() }
        let isPNG = data.starts(with: [0x89, 0x50, 0x4E, 0x47])
        let rep = isPNG && !tiff ? nil : NSBitmapImageRep(data: data)
        return ImageData(png: isPNG ? data : rep?.representation(using: .png, properties: [:]),
                         tiff: tiff ? rep?.tiffRepresentation : nil)
    }

    /// One pasteboard item carrying the image's file URL and its PNG, plus TIFF when made. An unreadable file still
    /// gets its file URL.
    private static func imagePasteboardItem(url: URL, data: ImageData) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        if let png = data.png { item.setData(png, forType: .png) }
        if let tiff = data.tiff { item.setData(tiff, forType: .tiff) }
        return item
    }

    func removeSelection() {
        remove(items: selectedItems)
        clearSelection()
    }

    func beginDragOut() {
        isDraggingOut = true
        // A fallback in case the session's end never arrives: without it the tray would refuse every drop until
        // relaunch. It waits for the button to be up on two polls in a row so the session's own end comes first.
        var upPolls = 0
        dragOutPoll?.invalidate()
        dragOutPoll = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                upPolls = NSEvent.pressedMouseButtons & 1 == 0 ? upPolls + 1 : 0
                guard let self, upPolls >= 2 else { return }
                timer.invalidate()
                self.dragOutPoll = nil
                self.isDraggingOut = false
            }
        }
    }

    func endDragOut(dropped: Bool) {
        dragOutPoll?.invalidate()
        dragOutPoll = nil
        isDraggingOut = false
        guard dropped else { return }
        clearSelection()
        onDroppedElsewhere?()
    }

    private func pruneSelection() {
        let ids = Set(order)
        var next = selection
        next.keep(only: ids)
        if next != selection {
            selection = next
            onSelectionChange?()
        }
        let open = TrayStacks.pruned(openStacks, entries: entries)
        if open != openStacks { openStacks = open }
    }
}

/// One dropped thing, loaded from its item provider.
enum DroppedItem: @unchecked Sendable {
    case file(URL), link(URL), image(NSImage), text(String)

    /// What `NSSharingService` is handed for this item.
    var shareable: Any {
        switch self {
        case .file(let url), .link(let url): return url
        case .image(let image): return image
        case .text(let text): return text
        }
    }

    /// Recognizes each provider as a file, a web link, an image or text (checked in that order) and loads it.
    /// `completion` runs once on the main queue with everything that loaded, in drop order. Returns whether at
    /// least one provider was recognized.
    static func load(_ providers: [NSItemProvider], completion: @escaping @Sendable ([DroppedItem]) -> Void) -> Bool {
        let group = DispatchGroup()
        let loaded = LoadedItems()
        var recognized = false
        for (index, provider) in providers.enumerated() {
            let finish: @Sendable (DroppedItem?) -> Void = { item in
                if let item { loaded.set(item, at: index) }
                group.leave()
            }
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                group.enter()
                _ = provider.loadObject(ofClass: URL.self) { url, _ in finish(url.map(DroppedItem.file)) }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                group.enter()
                _ = provider.loadObject(ofClass: URL.self) { url, _ in finish(url.map(DroppedItem.link)) }
            } else if provider.canLoadObject(ofClass: NSImage.self) {
                group.enter()
                _ = provider.loadObject(ofClass: NSImage.self) { object, _ in finish((object as? NSImage).map(DroppedItem.image)) }
            } else if provider.canLoadObject(ofClass: String.self) {
                group.enter()
                _ = provider.loadObject(ofClass: String.self) { text, _ in finish(text.map(DroppedItem.text)) }
            } else {
                continue
            }
            recognized = true
        }
        group.notify(queue: .main) { completion(loaded.inOrder) }
        return recognized
    }
}

/// Collects items as their providers finish loading, from whichever queue each one calls back on.
private final class LoadedItems: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Int: DroppedItem] = [:]

    func set(_ item: DroppedItem, at index: Int) {
        lock.lock()
        items[index] = item
        lock.unlock()
    }

    var inOrder: [DroppedItem] {
        lock.lock()
        defer { lock.unlock() }
        return items.keys.sorted().compactMap { items[$0] }
    }

}
