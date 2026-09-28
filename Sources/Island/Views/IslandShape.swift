import SwiftUI
import IslandCore

/// The island outline: continuous (squircle) corners, separate top and bottom radii, animatable.
struct IslandShape: Shape {
    var top: CGFloat
    var bottom: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(top, bottom) }
        set { top = newValue.first; bottom = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let limit = min(rect.width, rect.height) / 2
        let t = min(top, limit)
        let b = min(bottom, limit)
        return UnevenRoundedRectangle(topLeadingRadius: t, bottomLeadingRadius: b,
                                      bottomTrailingRadius: b, topTrailingRadius: t,
                                      style: .continuous).path(in: rect)
    }
}

/// The island outline at `size`, top-centered in whatever rect it fills. Size and corners are animatable data,
/// so the clip and hit area follow the island's spring inside a container whose frame never changes.
struct IslandCutout: Shape {
    var size: CGSize
    var corners: IslandCorners

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(size.width, size.height), AnimatablePair(corners.top, corners.bottom)) }
        set {
            size = CGSize(width: newValue.first.first, height: newValue.first.second)
            corners = IslandCorners(top: newValue.second.first, bottom: newValue.second.second)
        }
    }

    func path(in rect: CGRect) -> Path {
        IslandShape(top: corners.top, bottom: corners.bottom)
            .path(in: CGRect(x: rect.midX - size.width / 2, y: rect.minY, width: size.width, height: size.height))
    }
}

