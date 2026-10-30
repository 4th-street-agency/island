import Foundation

public struct TrayItem: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case file, image, link, text }

    public var id: UUID
    public var kind: Kind
    public var name: String
    /// Relative to the tray folder, for things Island keeps its own copy of.
    public var storedPath: String?
    /// Absolute, for things left where they are (screenshots).
    public var referencePath: String?
    public var link: String?
    public var text: String?
    public var addedAt: Date

    public init(id: UUID = UUID(), kind: Kind, name: String, storedPath: String? = nil, referencePath: String? = nil,
                link: String? = nil, text: String? = nil, addedAt: Date) {
        self.id = id
        self.kind = kind
        self.name = name
        self.storedPath = storedPath
        self.referencePath = referencePath
        self.link = link
        self.text = text
        self.addedAt = addedAt
    }
}

public extension TrayItem {
    /// A movie by its name. Older trays saved screen recordings as images, so the kind alone is not enough.
    var isMovie: Bool { ScreenshotFiles.isMovie(name) }

    /// An image Island can edit, paste as image data or stack: kind image and not a movie.
    var isImageFile: Bool { kind == .image && !isMovie }
}

/// The tray's index (index.json) and its copied files (one folder per item).
public final class TrayStore {
    public static let maxItems = 60

    public let root: URL
    public private(set) var items: [TrayItem] = []

    private var indexURL: URL { root.appendingPathComponent("index.json") }

    public init(root: URL) {
        self.root = root
        if let data = try? Data(contentsOf: indexURL), let decoded = try? JSONDecoder().decode([TrayItem].self, from: data) {
            items = decoded
        }
    }

    /// Copies `file` into `<root>/<id>/<name>` and returns the relative path.
    public static func copyIntoTray(_ file: URL, root: URL, id: UUID) throws -> String {
        let folder = root.appendingPathComponent(id.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: file, to: folder.appendingPathComponent(file.lastPathComponent))
        return "\(id.uuidString)/\(file.lastPathComponent)"
    }

    public static func writeIntoTray(_ data: Data, name: String, root: URL, id: UUID) throws -> String {
        let folder = root.appendingPathComponent(id.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appendingPathComponent(name), options: .atomic)
        return "\(id.uuidString)/\(name)"
    }

    /// Adds `item` at the top. Returns what the item limit pushed out (their copies are deleted).
    @discardableResult
    public func insert(_ item: TrayItem) -> [TrayItem] {
        items.insert(item, at: 0)
        let trimmed = trim()
        save()
        return trimmed
    }

    /// Removes the item and deletes its copy at once.
    public func remove(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        deleteCopy(of: items.remove(at: index))
        save()
    }

    /// Takes the items out of the list with one save, keeping their files (for Undo). Returns them in tray order.
    @discardableResult
    public func take(_ ids: [UUID]) -> [TrayItem] {
        let wanted = Set(ids)
        let taken = items.filter { wanted.contains($0.id) }
        guard !taken.isEmpty else { return [] }
        items.removeAll { wanted.contains($0.id) }
        save()
        return taken
    }

    /// Puts taken items back where they were (the tray is newest first by `addedAt`), with one save. Returns what
    /// the item limit pushed out.
    @discardableResult
    public func restore(_ restored: [TrayItem]) -> [TrayItem] {
        guard !restored.isEmpty else { return [] }
        for item in restored where !items.contains(where: { $0.id == item.id }) {
            let index = items.firstIndex { $0.addedAt < item.addedAt } ?? items.endIndex
            items.insert(item, at: index)
        }
        let trimmed = trim()
        save()
        return trimmed
    }

    /// Deletes the copies Island kept of `removed` (never a referenced file). Returns the folders deleted.
    @discardableResult
    public func deleteCopies(of removed: [TrayItem]) -> [URL] {
        removed.compactMap(deleteCopy(of:))
    }

    /// The folder holding Island's copy of the item; nil for referenced files, links and text.
    public func copyFolder(of item: TrayItem) -> URL? {
        item.storedPath.map { root.appendingPathComponent($0).deletingLastPathComponent() }
    }

    public func fileURL(for item: TrayItem) -> URL? {
        if let stored = item.storedPath { return root.appendingPathComponent(stored) }
        if let reference = item.referencePath { return URL(fileURLWithPath: reference) }
        return nil
    }

    public func item(referencing path: String) -> TrayItem? {
        items.first { $0.referencePath == path }
    }

    @discardableResult
    private func deleteCopy(of item: TrayItem) -> URL? {
        guard let folder = copyFolder(of: item) else { return nil }
        try? FileManager.default.removeItem(at: folder)
        return folder
    }

    private func trim() -> [TrayItem] {
        var trimmed: [TrayItem] = []
        while items.count > Self.maxItems {
            let item = items.removeLast()
            deleteCopy(of: item)
            trimmed.append(item)
        }
        return trimmed
    }

    /// How many times the index was written (tests check that a batch writes it once).
    private(set) var saveCount = 0

    private func save() {
        saveCount += 1
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: indexURL, options: .atomic) }
    }
}
