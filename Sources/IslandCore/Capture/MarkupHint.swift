import CoreGraphics
import Foundation

/// The label beside the pointer when a key picks something while drawing with the ring closed (Isaac 2026-12-28: "yes
/// add a onscreen label"): nothing else shows the choice before the next mark. Never recorded, like the ring.
public struct MarkupHint: Equatable, Sendable {
    public enum Icon: Equatable, Sendable {
        /// An SF Symbol, in the colour the next mark gets; nil where colour plays no part.
        case symbol(String, MarkColor?)
        case dot(MarkColor)
    }

    public let text: String
    public let icon: Icon

    /// `session` has made the choice, `mode` is what it was made in. Nil when the ring was open, which shows the choice
    /// itself, when drawing has ended, or for what the ring does not hold.
    public init?(_ item: MarkupRingItem, from mode: LiveMarkupMode, in session: LiveMarkupSession) {
        guard mode == .drawing, session.mode == .drawing, MarkupRing.items.contains(item) else { return nil }
        switch item {
        case .tool(let tool):
            text = item.title
            icon = .symbol(tool.symbol, tool == .spotlight ? nil : session.color)
        case .color:
            text = item.title
            icon = .dot(session.color)
        case .keep:
            text = session.keep ? "Keep on" : "Keep off"
            icon = .symbol(session.keep ? "pin.fill" : "pin", nil)
        case .clear:
            text = "Cleared"
            icon = .symbol("trash", nil)
        }
    }

    /// How long it stays before it fades.
    public static let hold: TimeInterval = 1

    /// 0: it goes without animation.
    public static func fade(reduceMotion: Bool) -> TimeInterval { reduceMotion ? 0 : 0.25 }

    /// From the pointer to the label's nearest corner, clear of the crosshair.
    public static let gap: CGFloat = 16

    /// Below and right of the pointer, on its other side where that does not fit, and always inside `bounds` (the
    /// recorded display's visible frame). Screen points, y up, on whole points so its edge stays sharp.
    public static func frame(size: CGSize, pointer: CGPoint, in bounds: CGRect) -> CGRect {
        let width = ceil(size.width), height = ceil(size.height)
        let pointer = CGPoint(x: pointer.x.rounded(), y: pointer.y.rounded())
        var x = pointer.x + gap
        if x + width > bounds.maxX { x = pointer.x - gap - width }
        var y = pointer.y - gap - height
        if y < bounds.minY { y = pointer.y + gap }
        return CGRect(x: max(min(x, bounds.maxX - width), bounds.minX),
                      y: max(min(y, bounds.maxY - height), bounds.minY), width: width, height: height)
    }
}
