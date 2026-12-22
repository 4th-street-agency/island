import CoreGraphics

/// The shapes the island can take. Views never hard-code sizes; they ask `IslandMetrics`.
public enum IslandShapeKind: String, Equatable, Sendable, CaseIterable {
    case idle, compact, compactWide, peek, expanded, dropZone, captureCard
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
    /// The floating peek's content width (symbol, title, subtitle and padding), measured by the app for the peek on
    /// screen; nil before the first one. The floating pill fits it (`floatingPeekWidth`).
    public var peekContentWidth: CGFloat?

    /// The height a card's content needs, measured by the app for a card that can be taller than the capture card (a
    /// permission prompt with a long command); nil for the others. The card grows to fit it, up to `cardMaxHeight`.
    public var cardContentHeight: CGFloat?
    public static let cardMaxHeight: CGFloat = 220

    /// The floating peek never gets narrower than the idle island, nor wider than its old fixed width.
    public static let floatingPeekWidths: ClosedRange<CGFloat> = 84...320

    /// The floating peek pill's width for content this wide, in whole points (Isaac 2026-10-02: no space left over).
    public static func floatingPeekWidth(content: CGFloat) -> CGFloat {
        min(floatingPeekWidths.upperBound, max(floatingPeekWidths.lowerBound, content.rounded(.up)))
    }

    public init(menuBarHeight: CGFloat, notch: CGSize? = nil) {
        self.menuBarHeight = menuBarHeight
        self.notch = notch
    }

    /// The width of the camera housing's gap in a screen's top edge: the screen's width minus the menu bar areas left
    /// and right of it. Nil unless the screen has a top inset, both areas, and a gap above zero, so a screen that
    /// reports odd areas never gets a zero or negative notch (verify follow up to loop/island/2026-12-03).
    public static func cameraGap(screenWidth: CGFloat, topInset: CGFloat, leftWidth: CGFloat?, rightWidth: CGFloat?) -> CGFloat? {
        guard topInset > 0, let leftWidth, let rightWidth else { return nil }
        let gap = screenWidth - leftWidth - rightWidth
        return gap > 0 ? gap : nil
    }

    public var topInset: CGFloat { notch == nil ? 2.5 : 0 }

    /// True on a screen with a physical notch: the island always takes the notch's flush, flared form
    /// there instead of the floating capsule, so this is a fact about the screen, never a setting.
    public var isNotchStyle: Bool { notch != nil }

    public var capsuleHeight: CGFloat {
        if let notch { return notch.height }
        return floatingCapsuleHeight
    }

    /// The capsule height a floating island would have on this menu bar. The drop zone sizes its content area from
    /// it in both styles, so a notch only adds the band above the content, never a bigger drop zone.
    private var floatingCapsuleHeight: CGFloat { max(20, menuBarHeight - 5.5) }

    public func size(for kind: IslandShapeKind) -> CGSize {
        let height = capsuleHeight
        let notchWidth = notch?.width ?? 0
        // Tall shapes are the floating shape's height plus, in notch style, the notch height above their content.
        let inset = contentTopInset(for: kind)
        switch kind {
        case .idle: return CGSize(width: max(84, notchWidth), height: height)
        // Ears either side of the notch: 80 pt for compact, so a value such as "Break in 12" fits whole, and 100 pt
        // for compactWide (symbol and title or level bar on the left, the value on the right).
        case .compact: return CGSize(width: isNotchStyle ? notchWidth + 160 : 136, height: height)
        case .compactWide: return CGSize(width: isNotchStyle ? notchWidth + 200 : 220, height: height)
        // Notifications are one-line extended pills at capsule height (2026-10-01), with 150 pt ears in notch
        // style so a title such as "Claude needs you" fits in the left ear beside the symbol. Floating, the pill fits
        // its content (2026-10-02).
        case .peek:
            if isNotchStyle { return CGSize(width: notchWidth + 300, height: height) }
            let width = peekContentWidth.map(Self.floatingPeekWidth) ?? Self.floatingPeekWidths.upperBound
            return CGSize(width: width, height: height)
        case .expanded: return CGSize(width: 580, height: 204 + inset)
        // The capture card (2026-10-05): 360 by 124 floating, its content below the notch in notch style. A permission
        // prompt may need more (2026-12-22).
        case .captureCard:
            let height = min(Self.cardMaxHeight, max(124, (cardContentHeight ?? 0).rounded(.up)))
            return CGSize(width: max(360, notchWidth + 120), height: height + inset)
        case .dropZone:
            return CGSize(width: max(360, notchWidth + 176), height: (floatingCapsuleHeight * 3.6).rounded() + inset)
        }
    }

    /// The physical notch inside a shape, in island-local coordinates (top-left origin): centered, notch width by
    /// notch height. Nothing may draw there, because it sits behind the camera housing. Nil on a floating island.
    public func notchBand(for kind: IslandShapeKind) -> CGRect? {
        guard let notch else { return nil }
        let size = size(for: kind)
        return CGRect(x: (size.width - notch.width) / 2, y: 0, width: notch.width, height: notch.height)
    }

    /// How far down a shape's content starts. In notch style the panel and the drop zone put their content below
    /// the notch (the shape grows by the same amount); the capsules and the peek pill lay out in two ears beside it
    /// instead (`NotchEars`), so their inset is zero, as it is everywhere on a floating island.
    public func contentTopInset(for kind: IslandShapeKind) -> CGFloat {
        guard let notch else { return 0 }
        switch kind {
        case .expanded, .dropZone, .captureCard: return notch.height
        case .idle, .compact, .compactWide, .peek: return 0
        }
    }

    public func corners(for kind: IslandShapeKind) -> IslandCorners {
        switch kind {
        case .idle, .compact, .compactWide, .peek:
            let radius = size(for: kind).height / 2
            return corners(topWhenFloating: radius, bottom: radius)
        case .expanded:
            return corners(topWhenFloating: 22, bottom: Self.panelBottomRadius)
        case .dropZone:
            return corners(topWhenFloating: 16, bottom: 24)
        case .captureCard:
            return corners(topWhenFloating: 22, bottom: 22)
        }
    }

    /// In notch style the top is always flush (0) with a 6 pt flare; on a floating island the top keeps
    /// its normal rounded radius and there is no flare. The bottom radius is unaffected either way.
    private func corners(topWhenFloating: CGFloat, bottom: CGFloat) -> IslandCorners {
        isNotchStyle ? IslandCorners(top: 0, bottom: bottom, topFlare: 6)
                     : IslandCorners(top: topWhenFloating, bottom: bottom)
    }

    /// The expanded panel's bottom corner radius, in both styles.
    public static let panelBottomRadius: CGFloat = 32

    /// The expanded panel's header strip (tab icons and header controls), measured from the top of its content
    /// (below the notch in notch style).
    public static let panelHeaderHeight: CGFloat = 36

    /// True when a canvas point (top-left origin) lies in the expanded panel's header strip, or above it in the
    /// band under the notch. A swipe up that starts there closes the panel even over a tab whose content scrolls.
    public func isInPanelHeader(_ point: CGPoint) -> Bool {
        let frame = frameInCanvas(for: .expanded)
        let height = contentTopInset(for: .expanded) + Self.panelHeaderHeight
        return CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: height).contains(point)
    }

    /// Where the island sits inside the canvas, in SwiftUI (top-left origin) coordinates.
    public func frameInCanvas(for kind: IslandShapeKind) -> CGRect {
        let size = size(for: kind)
        return CGRect(x: (Self.canvas.width - size.width) / 2, y: topInset, width: size.width, height: size.height)
    }

    // MARK: Child circle (spec 4.4)

    /// Space between the island's right edge and its child circle, in both styles. In notch style the shoulder's
    /// flare reaches exactly this far at the very top, where the circle is only a point, so they never touch.
    public static let childGap: CGFloat = 6

    /// The child circle beside a collapsed shape, in canvas coordinates: capsule height across, top aligned with the
    /// island (flush with the top edge in notch style), `childGap` right of the island. The island itself stays
    /// centered; the child hangs off to the right. In notch style idle has one too, beside the bare notch, for an
    /// activity that prefers the side circle (`LiveActivity.preferSideCircle`). Nil for the shapes that never have a
    /// child.
    public func childFrameInCanvas(for kind: IslandShapeKind) -> CGRect? {
        switch kind {
        case .compact, .compactWide, .peek:
            return childFrame(beside: kind)
        case .idle:
            return isNotchStyle ? childFrame(beside: kind) : nil
        case .expanded, .dropZone, .captureCard:
            return nil
        }
    }

    /// 85% of the capsule height, centred on the island's capsule band, so it never touches the screen's top.
    private func childFrame(beside kind: IslandShapeKind) -> CGRect {
        let island = frameInCanvas(for: kind)
        let diameter = childDiameter
        return CGRect(x: island.maxX + Self.childGap, y: island.minY + (capsuleHeight - diameter) / 2,
                      width: diameter, height: diameter)
    }

    /// The split value where the circle's left edge leaves the island's right edge, the moment it reads as separate:
    /// the island's width over the width plus the gap, about 0.96 floating and 0.98 in notch style.
    public func childSeparation(for kind: IslandShapeKind) -> CGFloat {
        let width = size(for: kind).width
        return width / (width + Self.childGap)
    }

    /// The child circle's diameter as a share of the capsule height (2026-10-01: 15% smaller, with a gap above).
    public static let childScale: CGFloat = 0.85

    /// The child circle's diameter; its contents are laid out at this size, never the full capsule height.
    public var childDiameter: CGFloat { capsuleHeight * Self.childScale }

    /// What is left of the gap while the island is hovered beside its child.
    public static let childHoverClearance: CGFloat = 2

    /// The island's hover scale (round 8). Only the island scales, about its top center, so the child never moves and
    /// its hit rect always matches what is drawn. Beside a child the scale stops where the island's right edge would
    /// come within `childHoverClearance` of the circle: a wide island (the notch capsule, the peek) would otherwise
    /// grow over it.
    public func hoverScale(for kind: IslandShapeKind, besideChild: Bool) -> Double {
        let full = IslandMotion.hoverScale
        guard besideChild, childFrameInCanvas(for: kind) != nil else { return full }
        let width = size(for: kind).width
        let room = 1 + 2 * (Self.childGap - Self.childHoverClearance) / width
        return min(full, Double(room))
    }

    /// The child's frame part way through the split: 0 is the island's own frame (the circle starts hidden under it),
    /// 1 the circle's place, the two edges and the top moving linearly between. Past 1 (a spring overshooting) the
    /// circle keeps its size and only travels further out; below 0 it never grows past the island.
    public func childFrame(for kind: IslandShapeKind, split t: CGFloat) -> CGRect {
        let start = frameInCanvas(for: kind)
        guard let end = childFrameInCanvas(for: kind) else { return start }
        if t == 0 { return start }
        if t == 1 { return end }
        let sizeT = min(1, max(0, t))
        // Size and vertical position follow the clamped value, so spring overshoot only moves the circle sideways.
        let width = sizeT == 1 ? end.width : start.width + (end.width - start.width) * sizeT
        let height = sizeT == 1 ? end.height : start.height + (end.height - start.height) * sizeT
        let maxX = start.maxX + (end.maxX - start.maxX) * t
        let minY = sizeT == 1 ? end.minY : start.minY + (end.minY - start.minY) * sizeT
        return CGRect(x: maxX - width, y: minY, width: width, height: height)
    }
}
