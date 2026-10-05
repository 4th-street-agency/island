/// Undo and redo of whole states (spec "Editing": each finished change is one step, up to 200).
public struct MarkHistory<State: Equatable & Sendable>: Equatable, Sendable {
    public static var limit: Int { 200 }

    public private(set) var current: State
    private var past: [State] = []
    private var future: [State] = []

    public init(_ state: State) {
        current = state
    }

    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }

    /// A finished change. No step when nothing changed; a new change clears what could be redone.
    public mutating func commit(_ state: State) {
        guard state != current else { return }
        past.append(current)
        if past.count > Self.limit { past.removeFirst(past.count - Self.limit) }
        current = state
        future = []
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let previous = past.popLast() else { return false }
        future.append(current)
        current = previous
        return true
    }

    @discardableResult
    public mutating func redo() -> Bool {
        guard let next = future.popLast() else { return false }
        past.append(current)
        current = next
        return true
    }
}
