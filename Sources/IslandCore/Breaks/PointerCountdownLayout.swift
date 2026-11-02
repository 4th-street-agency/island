import CoreGraphics
import Foundation

/// Where the pointer countdown sits and what it reads (Isaac 2026-10-30: "sometimes I miss the countdown notif in
/// the menu bar"). AppKit screen coordinates, y growing upward.
public enum PointerCountdownLayout {
    /// How far right of and below the pointer the label sits.
    public static let offset: CGFloat = 16

    /// The label's frame for a pointer on `screen`: right of and below it, flipped to the left or above where it
    /// would leave the screen, and never off it.
    public static func frame(pointer: CGPoint, size: CGSize, screen: CGRect) -> CGRect {
        var x = pointer.x + offset
        var y = pointer.y - offset - size.height
        if x + size.width > screen.maxX { x = pointer.x - offset - size.width }
        if y < screen.minY { y = pointer.y + offset }
        x = min(max(x, screen.minX), screen.maxX - size.width)
        y = min(max(y, screen.minY), screen.maxY - size.height)
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    /// Whole seconds left, rounded up as the island's "Break in 9" is.
    public static func seconds(until: Date, now: Date) -> String {
        "\(max(0, Int(until.timeIntervalSince(now).rounded(.up))))"
    }
}
