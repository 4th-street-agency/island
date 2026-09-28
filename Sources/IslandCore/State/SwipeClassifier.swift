import Foundation

/// The direction the fingers moved.
public enum Swipe: Equatable, Sendable {
    case left, right, up, down
}

public enum SwipeClassifier {
    public static let threshold: Double = 30

    /// `dx` and `dy` are the summed `scrollingDelta` values of one trackpad gesture.
    /// With natural scrolling (`directionInverted`) the deltas follow the fingers; otherwise they are reversed.
    public static func classify(dx: Double, dy: Double, directionInverted: Bool) -> Swipe? {
        let fingerX = directionInverted ? dx : -dx
        let fingerY = directionInverted ? dy : -dy
        if abs(fingerX) >= abs(fingerY) {
            guard abs(fingerX) >= threshold else { return nil }
            return fingerX > 0 ? .right : .left
        }
        guard abs(fingerY) >= threshold else { return nil }
        return fingerY > 0 ? .down : .up
    }
}
