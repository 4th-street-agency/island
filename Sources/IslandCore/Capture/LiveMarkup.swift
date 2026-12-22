import CoreGraphics
import Foundation

public enum LiveMarkupMode: Equatable, Sendable {
    case idle, ring(returnsToDrawing: Bool), drawing

    /// The marks window takes the mouse.
    public var capturesPointer: Bool { self == .drawing || self == .ring(returnsToDrawing: true) }

    public var ringIsOpen: Bool {
        if case .ring = self { return true }
        return false
    }

    /// Esc is a hotkey whenever there is something for it to end.
    public var holdsEscape: Bool { self != .idle }
}

/// Live markup's state during one recording (Isaac 2026-12-21: "live annotation"): the ring and drawing modes, the
/// chosen tool and colour, and the marks. The anti-goal is never leaving Isaac stuck in drawing mode, so losing the
/// keyboard ends it.
public struct LiveMarkupSession: Equatable, Sendable {
    public private(set) var mode: LiveMarkupMode = .idle
    public private(set) var tool: MarkTool
    public private(set) var colorIndex: Int
    public private(set) var marks: LiveMarks

    public var color: MarkColor { MarkupRing.colors[colorIndex] }
    public var keep: Bool { marks.keep }

    public init(storedTool: String, colorIndex: Int, keep: Bool) {
        let stored = MarkTool(rawValue: storedTool)
        self.tool = stored.flatMap { MarkupRing.tools.contains($0) ? $0 : nil } ?? .arrow
        self.colorIndex = MarkupRing.colors.indices.contains(colorIndex) ? colorIndex : 0
        self.marks = LiveMarks(keep: keep)
    }

    public mutating func shortcut() {
        if mode.ringIsOpen {
            closeRing()
        } else {
            mode = .ring(returnsToDrawing: mode == .drawing)
        }
    }

    /// Back to where the ring was opened from.
    public mutating func closeRing() {
        guard case .ring(let returns) = mode else { return }
        mode = returns ? .drawing : .idle
    }

    public mutating func escape() {
        mode = .idle
    }

    /// Ignored while the ring is open: the ring took the keyboard.
    public mutating func marksLostKey() {
        if mode == .drawing { mode = .idle }
    }

    public mutating func ringLostKey(toMarks: Bool) {
        guard case .ring(let returns) = mode else { return }
        mode = returns && toMarks ? .drawing : .idle
    }

    /// True when it removed marks (Clear, or Keep on finding one just faded out), so the view knows to erase them. A
    /// tool or colour the ring does not hold is ignored.
    @discardableResult public mutating func choose(_ item: MarkupRingItem, now: Date) -> Bool {
        switch item {
        case .tool(let tool):
            guard MarkupRing.tools.contains(tool) else { return false }
            self.tool = tool
            mode = .drawing
            return false
        case .color(let index):
            if MarkupRing.colors.indices.contains(index) { colorIndex = index }
            return false
        case .keep:
            return marks.setKeep(!keep, now: now)
        case .clear:
            closeRing()
            return marks.clear()
        }
    }

    /// A drag's mark, in the chosen colour; dropped if drawing has ended meanwhile.
    @discardableResult public mutating func finishMark(_ shape: MarkShape, id: UUID, now: Date) -> Bool {
        guard mode == .drawing else { return false }
        add(Mark(id: id, shape: shape, color: color, width: .medium), now: now)
        return true
    }

    public mutating func add(_ mark: Mark, now: Date) {
        marks.add(mark, finishedAt: now)
    }

    @discardableResult public mutating func undo(now: Date) -> Bool {
        marks.undo(at: now)
    }

    @discardableResult public mutating func prune(at now: Date) -> Bool {
        marks.prune(at: now)
    }
}
