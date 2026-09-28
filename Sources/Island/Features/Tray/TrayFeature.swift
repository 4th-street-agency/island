import AppKit
import UniformTypeIdentifiers
import IslandCore

@MainActor
final class TrayFeature: ObservableObject, IslandFeature {
    @Published private(set) var items: [TrayItem] = []
    let store: TrayStore
    let thumbnails = ThumbnailCache()
    private let hub: ActivityHub

    init(hub: ActivityHub) {
        self.hub = hub
        store = TrayStore(root: IslandPaths.tray())
        items = store.items
    }

    /// The tray is always available; dropping while dragging is gated by `DragWatcher`.
    func syncWithPrefs() {}

    func accept(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async { MainActor.assumeIsolated { self.addFile(url) } }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                accepted = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async { MainActor.assumeIsolated { self.addLink(url) } }
                }
            } else if provider.canLoadObject(ofClass: NSImage.self) {
                accepted = true
                _ = provider.loadObject(ofClass: NSImage.self) { object, _ in
                    guard let image = object as? NSImage, let tiff = image.tiffRepresentation,
                          let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
                    DispatchQueue.main.async { MainActor.assumeIsolated { self.addImageData(png) } }
                }
            } else if provider.canLoadObject(ofClass: String.self) {
                accepted = true
                _ = provider.loadObject(ofClass: String.self) { text, _ in
                    guard let text else { return }
                    DispatchQueue.main.async { MainActor.assumeIsolated { self.addText(text) } }
                }
            }
        }
        return accepted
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

    /// For screenshots: listed in the tray but left where macOS saved them.
    func addReference(_ url: URL) {
        guard store.item(referencing: url.path) == nil else { return }
        insert(TrayItem(kind: .image, name: url.lastPathComponent, referencePath: url.path, addedAt: Date()), announce: false)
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

    func remove(_ item: TrayItem) {
        store.remove(item.id)
        items = store.items
    }

    func open(_ item: TrayItem) {
        if let url = store.fileURL(for: item) { NSWorkspace.shared.open(url) }
        else if let link = item.link, let url = URL(string: link) { NSWorkspace.shared.open(url) }
    }

    func reveal(_ item: TrayItem) {
        if let url = store.fileURL(for: item) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    func airDrop(_ item: TrayItem) {
        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: [shareable(item)])
    }

    func copy(_ item: TrayItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        switch item.kind {
        case .file, .image:
            if let url = store.fileURL(for: item) { pasteboard.writeObjects([url as NSURL]) }
        case .link:
            pasteboard.setString(item.link ?? "", forType: .string)
        case .text:
            pasteboard.setString(item.text ?? "", forType: .string)
        }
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
        store.insert(item)
        items = store.items
        guard announce else { return }
        let now = Date()
        hub.send(.upsert(LiveActivity(id: "tray.saved", kind: .trayDrop, presentation: .peek, startedAt: now,
                                      expiresAt: now.addingTimeInterval(2.5), title: "Saved to the tray",
                                      subtitle: item.name, symbol: "tray.and.arrow.down.fill", tintHex: "#64D2FF")))
    }

    private func reportSaveFailure(name: String, error: Error) {
        NSLog("Island tray save failed: %{public}@", String(describing: error))
        let now = Date()
        hub.send(.upsert(LiveActivity(id: "tray.failed", kind: .notice, presentation: .peek, startedAt: now,
                                      expiresAt: now.addingTimeInterval(2.5), title: "Couldn't save to the tray",
                                      subtitle: name, symbol: "exclamationmark.triangle.fill", tintHex: "#FF9F0A")))
    }
}
