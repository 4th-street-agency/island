import CoreGraphics

/// Choosing an area by dragging (spec "Selecting an area"). Points are CoreGraphics global; `bounds` is the display
/// the drag started on, which the selection never leaves.
public struct CaptureSelection: Equatable, Sendable {
    public enum Release: Equatable, Sendable {
        case capture(CGRect)
        /// Under `clickTolerance` in both directions: no capture, the overlay stays.
        case click
    }

    public static let clickTolerance: CGFloat = 4

    public let bounds: CGRect
    public private(set) var rect: CGRect = .null
    private var anchor: CGPoint = .zero
    private var pointer: CGPoint = .zero
    private var aspect: CGFloat?
    private var moving = false

    public init(bounds: CGRect) {
        self.bounds = bounds
    }

    public var hasSelection: Bool { !rect.isNull }

    public mutating func begin(at point: CGPoint) {
        let start = clamped(point)
        anchor = start
        pointer = start
        rect = CGRect(origin: start, size: .zero)
        aspect = nil
        moving = false
    }

    public mutating func drag(to point: CGPoint) {
        guard hasSelection else { return }
        let next = clamped(point)
        if moving {
            let moved = inside(rect.offsetBy(dx: next.x - pointer.x, dy: next.y - pointer.y))
            anchor.x += moved.minX - rect.minX
            anchor.y += moved.minY - rect.minY
            rect = moved
        } else {
            rect = resized(to: next)
        }
        pointer = next
    }

    /// Shift down locks the ratio the selection has at that moment; Shift up unlocks it.
    public mutating func setAspectLock(_ on: Bool) {
        aspect = on && rect.width > 0 && rect.height > 0 ? rect.width / rect.height : nil
    }

    /// Space held: the drag moves the selection.
    public mutating func setMoving(_ on: Bool) {
        moving = on
    }

    public mutating func nudge(dx: CGFloat, dy: CGFloat) {
        guard hasSelection else { return }
        let moved = inside(rect.offsetBy(dx: dx, dy: dy))
        anchor.x += moved.minX - rect.minX
        anchor.y += moved.minY - rect.minY
        rect = moved
    }

    public func release() -> Release {
        guard hasSelection, rect.width >= Self.clickTolerance || rect.height >= Self.clickTolerance else { return .click }
        return .capture(rect)
    }

    private func resized(to point: CGPoint) -> CGRect {
        var width = point.x - anchor.x
        var height = point.y - anchor.y
        if let aspect {
            // The longer side, in the locked ratio, decides; then both shrink together to stay on the display.
            if abs(width) / aspect >= abs(height) {
                height = (height < 0 ? -1 : 1) * abs(width) / aspect
            } else {
                width = (width < 0 ? -1 : 1) * abs(height) * aspect
            }
            let roomX = width < 0 ? anchor.x - bounds.minX : bounds.maxX - anchor.x
            let roomY = height < 0 ? anchor.y - bounds.minY : bounds.maxY - anchor.y
            let factor = min(1, width == 0 ? 1 : roomX / abs(width), height == 0 ? 1 : roomY / abs(height))
            width *= factor
            height *= factor
        }
        return CGRect(x: anchor.x, y: anchor.y, width: width, height: height).standardized
    }

    private func clamped(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, bounds.minX), bounds.maxX), y: min(max(point.y, bounds.minY), bounds.maxY))
    }

    private func inside(_ moved: CGRect) -> CGRect {
        CGRect(x: min(max(moved.minX, bounds.minX), bounds.maxX - moved.width),
               y: min(max(moved.minY, bounds.minY), bounds.maxY - moved.height),
               width: moved.width, height: moved.height)
    }
}
