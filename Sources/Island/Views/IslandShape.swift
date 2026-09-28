import SwiftUI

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
