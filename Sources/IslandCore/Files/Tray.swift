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

    public func insert(_ item: TrayItem) {
        items.insert(item, at: 0)
        while items.count > Self.maxItems {
            deleteCopy(of: items.removeLast())
        }
        save()
    }

    public func remove(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        deleteCopy(of: items.remove(at: index))
        save()
    }

    public func fileURL(for item: TrayItem) -> URL? {
        if let stored = item.storedPath { return root.appendingPathComponent(stored) }
        if let reference = item.referencePath { return URL(fileURLWithPath: reference) }
        return nil
    }

    public func item(referencing path: String) -> TrayItem? {
        items.first { $0.referencePath == path }
    }

    private func deleteCopy(of item: TrayItem) {
        guard let stored = item.storedPath else { return }
        try? FileManager.default.removeItem(at: root.appendingPathComponent(stored).deletingLastPathComponent())
    }

    private func save() {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: indexURL, options: .atomic) }
    }
}
