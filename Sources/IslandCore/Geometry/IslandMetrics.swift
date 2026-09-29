import CoreGraphics

/// The shapes the island can take. Views never hard-code sizes; they ask `IslandMetrics`.
public enum IslandShapeKind: String, Equatable, Sendable, CaseIterable {
    case idle, compact, compactWide, peek, expanded, dropZone
}

public struct IslandCorners: Equatable, Sendable {
    public var top: CGFloat
    public var bottom: CGFloat
    /// Notch style only: how far the top corners flare outward into the screen edge, like a real notch
    /// meeting the bezel. Zero on a floating island, where the top corners are simply rounded.
    public var topFlare: CGFloat

    public init(top: CGFloat, bottom: CGFloat, topFlare: CGFloat = 0) {
        self.top = top
        self.bottom = bottom
        self.topFlare = topFlare
    }
}

/// Every size the island can take, in points.
///
/// Tuned against Alcove on a 30 pt menu bar (compact capsule measured at 136 x 24.5 pt,
/// 2.5 pt below the top edge) and scaled from Alcove's web demo where no measurement exists.
public struct IslandMetrics: Equatable, Sendable {
    /// Fixed transparent canvas the island animates inside. The window never resizes.
    public static let canvas = CGSize(width: 720, height: 360)

    public var menuBarHeight: CGFloat
    /// Size of the physical notch when the screen has one; nil on external displays.
    public var notch: CGSize?

    public init(menuBarHeight: CGFloat, notch: CGSize? = nil) {
        self.menuBarHeight = menuBarHeight
        self.notch = notch
    }

    public var topInset: CGFloat { notch == nil ? 2.5 : 0 }

    /// True on a screen with a physical notch: the island always takes the notch's flush, flared form
    /// there instead of the floating capsule, so this is a fact about the screen, never a setting.
    public var isNotchStyle: Bool { notch != nil }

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
        case .expanded: return CGSize(width: 580, height: 204)
        case .dropZone: return CGSize(width: max(360, notchWidth + 176), height: (height * 3.6).rounded())
        }
    }

    public func corners(for kind: IslandShapeKind) -> IslandCorners {
        switch kind {
        case .idle, .compact, .compactWide:
            let radius = size(for: kind).height / 2
            return corners(topWhenFloating: radius, bottom: radius)
        case .peek:
            return corners(topWhenFloating: 12, bottom: 18)
        case .expanded:
            return corners(topWhenFloating: 22, bottom: 32)
        case .dropZone:
            return corners(topWhenFloating: 16, bottom: 24)
        }
    }

    /// In notch style the top is always flush (0) with a 6 pt flare; on a floating island the top keeps
    /// its normal rounded radius and there is no flare. The bottom radius is unaffected either way.
    private func corners(topWhenFloating: CGFloat, bottom: CGFloat) -> IslandCorners {
        isNotchStyle ? IslandCorners(top: 0, bottom: bottom, topFlare: 6)
                     : IslandCorners(top: topWhenFloating, bottom: bottom)
    }

    /// The expanded panel's header strip (tab icons and header controls), measured from the panel's top edge.
    public static let panelHeaderHeight: CGFloat = 36

    /// True when a canvas point (top-left origin) lies in the expanded panel's header strip. A swipe up that
    /// starts there closes the panel even over a tab whose content scrolls.
    public func isInPanelHeader(_ point: CGPoint) -> Bool {
        let frame = frameInCanvas(for: .expanded)
        return CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: Self.panelHeaderHeight).contains(point)
    }

    /// Where the island sits inside the canvas, in SwiftUI (top-left origin) coordinates.
    public func frameInCanvas(for kind: IslandShapeKind) -> CGRect {
        let size = size(for: kind)
        return CGRect(x: (Self.canvas.width - size.width) / 2, y: topInset, width: size.width, height: size.height)
    }
}
