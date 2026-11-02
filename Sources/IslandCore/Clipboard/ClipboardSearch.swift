import Foundation

/// The Clipboard tab's kind chips.
public enum ClipKindFilter: String, CaseIterable, Identifiable, Sendable {
    case all, text, links, images, files

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All"
        case .text: return "Text"
        case .links: return "Links"
        case .images: return "Images"
        case .files: return "Files"
        }
    }

    public func matches(_ kind: ClipEntry.Kind) -> Bool {
        switch self {
        case .all: return true
        case .text: return kind == .text
        case .links: return kind == .link
        case .images: return kind == .image
        case .files: return kind == .files
        }
    }
}

/// Search and keyboard movement for clipboard history.
public enum ClipboardSearch {
    /// The entries of `kind` that match every word of `query`, in their order. A word matches an entry's preview
    /// (the first line of text, a link, the file names), its source app's bundle id, or the app's name from
    /// `appName`, ignoring case and accents.
    public static func filter(_ entries: [ClipEntry], query: String, kind: ClipKindFilter,
                              appName: (String) -> String? = { _ in nil }) -> [ClipEntry] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        return entries.filter { entry in
            guard kind.matches(entry.kind) else { return false }
            guard !words.isEmpty else { return true }
            var fields = [entry.preview]
            if let app = entry.sourceApp {
                fields.append(app)
                if let name = appName(app) { fields.append(name) }
            }
            return words.allSatisfy { word in
                fields.contains { $0.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            }
        }
    }

    /// The row `offset` rows from `current` in `ids` (Up is -1, Down is +1), stopping at the ends. With no row
    /// chosen, or one that was filtered away, Down starts at the top and Up at the bottom.
    public static func move(from current: UUID?, by offset: Int, in ids: [UUID]) -> UUID? {
        guard !ids.isEmpty else { return nil }
        guard let current, let index = ids.firstIndex(of: current) else {
            return offset < 0 ? ids.last : ids.first
        }
        return ids[min(max(index + offset, 0), ids.count - 1)]
    }
}
