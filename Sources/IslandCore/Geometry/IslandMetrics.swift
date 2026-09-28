import CoreGraphics

/// The shapes the island can take. Views never hard-code sizes; they ask `IslandMetrics`.
public enum IslandShapeKind: String, Equatable, Sendable, CaseIterable {
    case idle, compact, compactWide, peek, expanded, dropZone
}

public struct IslandCorners: Equatable, Sendable {
    public var top: CGFloat
    public var bottom: CGFloat

    public init(top: CGFloat, bottom: CGFloat) {
        self.top = top
        self.bottom = bottom
    }
}

/// Every size the island can take, in points.
///
/// Tuned against Alcove on a 30 pt menu bar (compact capsule measured at 136 x 24.5 pt,
/// 2.5 pt below the top edge) and scaled from Alcove's web demo where no measurement exists.
public struct IslandMetrics: Equatable, Sendable {
    /// Fixed transparent canvas the island animates inside. The window never resizes.
    public static let canvas = CGSize(width: 640, height: 360)

    public var menuBarHeight: CGFloat
    /// Size of the physical notch when the screen has one; nil on external displays.
    public var notch: CGSize?

    public init(menuBarHeight: CGFloat, notch: CGSize? = nil) {
        self.menuBarHeight = menuBarHeight
        self.notch = notch
    }

    public var topInset: CGFloat { notch == nil ? 2.5 : 0 }

    public var capsuleHeight: CGFloat {
        if let notch { return notch.height }
        return max(20, menuBarHeight - 5.5)
    }

    public func size(for kind: IslandShapeKind) -> CGSize {
        let height = capsuleHeight
        let notchWidth = notch?.width ?? 0
        switch kind {
        case .idle: return CGSize(width: max(84, notchWidth), height: height)
        case .compact: return CGSize(width: max(136, notchWidth + 88), height: height)
        case .compactWide: return CGSize(width: max(220, notchWidth + 140), height: height)
        case .peek: return CGSize(width: max(240, notchWidth + 120), height: (height * 1.8).rounded())
        case .expanded: return CGSize(width: 420, height: 224)
        case .dropZone: return CGSize(width: max(360, notchWidth + 176), height: (height * 3.6).rounded())
        }
    }

    public func corners(for kind: IslandShapeKind) -> IslandCorners {
        let flushTop: CGFloat = 4
        switch kind {
        case .idle, .compact, .compactWide:
            let radius = size(for: kind).height / 2
            return IslandCorners(top: notch == nil ? radius : flushTop, bottom: radius)
        case .peek:
            return IslandCorners(top: notch == nil ? 12 : flushTop, bottom: 18)
        case .expanded:
            return IslandCorners(top: notch == nil ? 22 : flushTop, bottom: 32)
        case .dropZone:
            return IslandCorners(top: notch == nil ? 16 : flushTop, bottom: 24)
        }
    }

    /// Where the island sits inside the canvas, in SwiftUI (top-left origin) coordinates.
    public func frameInCanvas(for kind: IslandShapeKind) -> CGRect {
        let size = size(for: kind)
        return CGRect(x: (Self.canvas.width - size.width) / 2, y: topInset, width: size.width, height: size.height)
    }
}
