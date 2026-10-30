import Foundation

/// Tray items that were removed but whose files are not deleted yet, so Undo can bring them back. Another Remove
/// while some are waiting joins them and restarts the wait; Undo brings back everything that is waiting.
public struct TrayRemovals: Equatable, Sendable {
    /// Seconds between Remove and the files being deleted.
    public static let delay: TimeInterval = 5

    public private(set) var items: [TrayItem] = []
    /// When the waiting items are deleted; nil while nothing waits.
    public private(set) var deadline: Date?

    public init() {}

    public var isEmpty: Bool { items.isEmpty }
    public var count: Int { items.count }

    /// The banner's text: "Removed 6 items".
    public var title: String { count == 1 ? "Removed 1 item" : "Removed \(count) items" }

    public mutating func add(_ removed: [TrayItem], at now: Date) {
        guard !removed.isEmpty else { return }
        items += removed
        deadline = now.addingTimeInterval(Self.delay)
    }

    /// Everything that was waiting, to put back in the tray.
    public mutating func undo() -> [TrayItem] {
        takeAll()
    }

    /// Everything that was waiting once the wait is over, else nothing.
    public mutating func takeDue(at now: Date) -> [TrayItem] {
        guard let deadline, now >= deadline else { return [] }
        return takeAll()
    }

    /// Everything that was waiting, at once (Island is quitting).
    public mutating func takeAll() -> [TrayItem] {
        defer {
            items = []
            deadline = nil
        }
        return items
    }
}
