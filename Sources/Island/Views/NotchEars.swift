import SwiftUI

extension EnvironmentValues {
    /// The physical notch the island wraps, set by `IslandRootView` from `IslandMetrics.notch`; nil on a floating island.
    @Entry var islandNotch: CGSize? = nil
}

/// The two sides of every compact layout.
///
/// In notch style the capsule's middle is the physical notch, so nothing may draw there: the left content goes in
/// the left ear (leading aligned) and the right content in the right ear (trailing aligned), with a gap of exactly
/// the notch width between the ears, centered on the island. Each ear is clipped to itself, so even content that
/// does not fit (a long title) can never spill behind the notch. Outside notch style it is a plain HStack with a
/// Spacer between the sides, laid out exactly as the floating pill always was.
struct NotchEars<Left: View, Right: View>: View {
    /// Floating pill only: the HStack's spacing and the Spacer's minimum length, as each compact view had them.
    var spacing: CGFloat? = nil
    var minGap: CGFloat? = nil
    /// Floating pill only: true when the left side fills the width itself (the HUD's level bar), so no Spacer.
    var leftFills = false
    /// Padding at the island's outer edges, in both styles unless a notch-style value is given.
    var leading: CGFloat = 0
    var trailing: CGFloat = 0
    /// Notch style only: a tighter outer edge for the right ear, where the bottom corner leaves room for it, so a
    /// value such as "Break in 12" fits whole in a compact ear (80 pt).
    var notchTrailing: CGFloat? = nil
    @ViewBuilder var left: Left
    @ViewBuilder var right: Right
    @Environment(\.islandNotch) private var notch

    /// Notch style: breathing room between each ear's content and the notch's edge.
    static var notchClearance: CGFloat { 3 }

    var body: some View {
        if let notch {
            EarsLayout(gap: notch.width) {
                left
                    .padding(.leading, leading)
                    .padding(.trailing, Self.notchClearance)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .clipped()
                right
                    .padding(.leading, Self.notchClearance)
                    .padding(.trailing, notchTrailing ?? trailing)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .clipped()
            }
        } else {
            HStack(spacing: spacing) {
                left
                if !leftFills { Spacer(minLength: minGap) }
                right
            }
            .padding(.leading, leading)
            .padding(.trailing, trailing)
        }
    }
}

/// Two subviews, each exactly (width - gap) / 2 wide: the first flush left, the second flush right, so the gap is
/// centered on the container (the island, which is centered on the notch).
private struct EarsLayout: Layout {
    let gap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ear = max(0, (bounds.width - gap) / 2)
        let size = ProposedViewSize(width: ear, height: bounds.height)
        if let first = subviews.first {
            first.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: size)
        }
        if subviews.count > 1 {
            subviews[1].place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: size)
        }
    }
}
