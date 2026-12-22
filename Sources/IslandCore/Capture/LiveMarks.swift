import CoreGraphics
import Foundation

/// The marks drawn during a screen recording (Isaac 2026-12-21: "live annotation", "fading marks"): each stays full
/// for `hold` seconds after it is finished, fades over `fade`, then goes, unless Keep is on.
public struct LiveMarks: Equatable, Sendable {
    public static let hold: TimeInterval = 3
    public static let fade: TimeInterval = 0.6

    public struct Entry: Equatable, Sendable {
        public var mark: Mark
        public var finishedAt: Date
    }

    public struct Visible: Equatable, Sendable {
        public var mark: Mark
        public var opacity: Double

        public init(mark: Mark, opacity: Double) {
            self.mark = mark
            self.opacity = opacity
        }
    }

    public struct SpotlightDim: Equatable, Sendable {
        public var opacity: Double
        public var holes: [CGRect]

        public init(opacity: Double, holes: [CGRect]) {
            self.opacity = opacity
            self.holes = holes
        }
    }

    public private(set) var keep: Bool
    public private(set) var entries: [Entry] = []

    public init(keep: Bool = false) {
        self.keep = keep
    }

    public mutating func add(_ mark: Mark, finishedAt: Date) {
        entries.append(Entry(mark: mark, finishedAt: finishedAt))
    }

    /// Keep off gives every mark a fresh hold; Keep on brings a fading mark back to full. Already so, it does nothing:
    /// a fresh hold would bring back marks that have faded out. True when Keep on found one of those to remove.
    @discardableResult public mutating func setKeep(_ keep: Bool, now: Date) -> Bool {
        guard keep != self.keep else { return false }
        var removed = false
        if keep {
            removed = prune(at: now)
        } else {
            for index in entries.indices { entries[index].finishedAt = now }
        }
        self.keep = keep
        return removed
    }

    /// Whether anything was removed, so the view knows to erase it.
    @discardableResult public mutating func clear() -> Bool {
        let had = !entries.isEmpty
        entries.removeAll()
        return had
    }

    /// Drops the marks that have faded out; true when any did.
    @discardableResult public mutating func prune(at now: Date) -> Bool {
        let count = entries.count
        let keep = keep
        entries.removeAll { Self.opacity(of: $0, at: now, keep: keep) <= 0 }
        return entries.count != count
    }

    /// Removes the newest mark still to be seen, never an invisible one.
    @discardableResult public mutating func undo(at now: Date) -> Bool {
        guard let index = entries.lastIndex(where: { Self.opacity(of: $0, at: now, keep: keep) > 0 }) else { return false }
        entries.remove(at: index)
        return true
    }

    /// In creation order, the mark being drawn last and always full.
    public func visible(at now: Date, drawing: Mark? = nil) -> [Visible] {
        var result = entries.compactMap { entry -> Visible? in
            let opacity = Self.opacity(of: entry, at: now, keep: keep)
            return opacity > 0 ? Visible(mark: entry.mark, opacity: opacity) : nil
        }
        if let drawing { result.append(Visible(mark: drawing, opacity: 1)) }
        return result
    }

    public func isFading(at now: Date) -> Bool {
        guard !keep else { return false }
        return entries.contains { entry in
            let age = now.timeIntervalSince(entry.finishedAt)
            return age >= Self.hold && Self.opacity(of: entry, at: now, keep: keep) > 0
        }
    }

    public func nextFadeStart(after now: Date) -> Date? {
        guard !keep else { return nil }
        return entries.map { $0.finishedAt.addingTimeInterval(Self.hold) }.filter { $0 > now }.min()
    }

    /// All spotlights share one dim layer, as in the editor, at the strength of the freshest of them.
    public static func spotlightDim(_ visible: [Visible]) -> SpotlightDim {
        var dim = SpotlightDim(opacity: 0, holes: [])
        for item in visible {
            guard case .spotlight(let rect) = item.mark.shape else { continue }
            dim.opacity = max(dim.opacity, item.opacity)
            dim.holes.append(rect)
        }
        return dim
    }

    private static func opacity(of entry: Entry, at now: Date, keep: Bool) -> Double {
        if keep { return 1 }
        let age = now.timeIntervalSince(entry.finishedAt)
        if age < Self.hold { return 1 }
        // The end is compared directly: 3.6 minus 3 is not exactly 0.6, which would leave a mark at almost nothing.
        guard age < Self.hold + Self.fade else { return 0 }
        return 1 - (age - Self.hold) / Self.fade
    }
}
