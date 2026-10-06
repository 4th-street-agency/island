import Foundation

public enum TraySelectionState: Equatable, Sendable {
    case none, partial, full
}

/// Which tray items are selected (spec "Multi-select"). A card passes its ids: one for a single card, every
/// screenshot's for a stack.
public struct TraySelection: Equatable, Sendable {
    public private(set) var selected: Set<UUID> = []
    /// Where a Shift-click run starts: the last card clicked (every id of a stack, so the run keeps the whole stack).
    private var anchor: [UUID] = []

    public init() {}

    public var isEmpty: Bool { selected.isEmpty }
    public var count: Int { selected.count }
    public func contains(_ id: UUID) -> Bool { selected.contains(id) }

    /// A plain click: just this card.
    public mutating func click(_ ids: [UUID]) {
        selected = Set(ids)
        anchor = ids
    }

    /// ⌘-click: a fully selected card is removed, otherwise all of it is added.
    public mutating func toggle(_ ids: [UUID]) {
        if state(of: ids) == .full { selected.subtract(ids) } else { selected.formUnion(ids) }
        anchor = ids
    }

    /// Shift-click: the run from the anchor to the far end of this card, in `order`. No anchor acts as a click.
    public mutating func extend(to ids: [UUID], order: [UUID]) {
        let anchorIndices = anchor.compactMap { order.firstIndex(of: $0) }
        let indices = ids.compactMap { order.firstIndex(of: $0) }
        guard !anchorIndices.isEmpty, !indices.isEmpty else {
            click(ids)
            return
        }
        let all = anchorIndices + indices
        selected = Set(order[all.min()!...all.max()!])
    }

    public mutating func selectAll(_ order: [UUID]) {
        selected = Set(order)
        anchor = Array(order.prefix(1))
    }

    public mutating func clear() {
        selected = []
        anchor = []
    }

    /// Items that left the tray leave the selection (and stop being the anchor).
    public mutating func keep(only ids: Set<UUID>) {
        selected.formIntersection(ids)
        anchor.removeAll { !ids.contains($0) }
    }

    public func state(of ids: [UUID]) -> TraySelectionState {
        let count = ids.filter(selected.contains).count
        if count == 0 { return .none }
        return count == ids.count ? .full : .partial
    }

    public func ordered(_ order: [UUID]) -> [UUID] {
        order.filter(selected.contains)
    }

    /// What a drag from a card carries: the whole selection when the card is fully selected, else the card's own items.
    public func dragSet(for ids: [UUID], order: [UUID]) -> [UUID] {
        state(of: ids) == .full ? ordered(order) : ids
    }
}
