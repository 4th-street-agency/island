import AppKit
import SwiftUI
import IslandCore

/// One ring row on the slim rail (rail rings design, 2026-11-13), 36 wide and 36 tall with the ring at its top: a ring
/// 24 across (a 2.5 pt #2C2C2E track and a 2.5 pt progress arc in the ring's color with round caps, from 12 o'clock
/// clockwise), the ring's filled SF Symbol at 10 pt white inside it, and the value underneath, its capitals 5 below
/// the ring, 9.5 pt semibold white with tabular figures (the prototype trims the text box to the cap height). The
/// value runs a few points past the row's 36, into the 12 before the next ring row.
struct EdgeRailRingView: View {
    let ring: EdgeRailRing

    private static let track = Color(hex: "#2C2C2E") ?? .gray
    private static let diameter: CGFloat = 24
    private static let lineWidth: CGFloat = 2.5
    private static let valueGap: CGFloat = 5
    private static let valueSize: CGFloat = 9.5
    /// The value's cap height, to hang its capitals 5 below the ring as the prototype's trimmed text box does.
    private static let capHeight = NSFont.systemFont(ofSize: valueSize, weight: .semibold).capHeight

    var body: some View {
        let progress = ring.progress.isFinite ? min(max(ring.progress, 0), 1) : 0
        // The prototype's r = 10 circle in a 24 box: the stroke is centered on the path, so the ring reaches 23.25.
        let inset = Self.diameter - 2 * 10
        ZStack(alignment: .top) {
            ZStack {
                Circle()
                    .stroke(Self.track, lineWidth: Self.lineWidth)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(Color(hex: ring.kind.colorHex) ?? .white,
                            style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: ring.kind.symbol)
                    .symbolVariant(.fill)
                    .font(.system(size: 10))
                    .foregroundStyle(.white)
            }
            .padding(inset / 2)
            .frame(width: Self.diameter, height: Self.diameter)
            Text(ring.value)
                .font(.system(size: Self.valueSize, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()
                // The baseline sits a cap height under the line 5 below the ring.
                .alignmentGuide(.top) { $0[.firstTextBaseline] - (Self.diameter + Self.valueGap + Self.capHeight) }
        }
        .frame(width: EdgeRailMetrics.railWidth, height: EdgeRailMetrics.railWidth, alignment: .top)
    }
}

/// The rail at rest (rail rings design, 2026-11-13): `EdgeRailShape` with a body of `restBody`, its hairline, and one
/// `EdgeRailRingView` per ring, the first 2 into the body and 48 apart (`EdgeRailMetrics.rowFrame`), in a frame 36 wide
/// and `108 + restBody` tall with the top shoulder at its top. The rail window draws it with its body moving between
/// rest and open, so the rings ride on the one shape and never move; the floating copy draws it while the rail is
/// dragged. On the left edge the shape and the hairline flip about their vertical center, the rings do not.
struct EdgeRailRestRail: View {
    let rings: [EdgeRailRing]
    let restBody: CGFloat
    var side: EdgeSide = .right
    /// The rail window's VoiceOver elements. Nil for the floating copy, which VoiceOver skips.
    var voiceOver: VoiceOver?
    /// How the ring rows move when a ring comes or goes at rest: the body's own animation, so a row pushed down rides
    /// the growth and a row pulled up waits for the shrink. Nil (the floating copy, Reduce Motion): rings come, go and
    /// move at once, as the body does.
    var ringMotion: Animation?
    /// Tab mode (rail tab mode, 2026-11-17): the shape is pushed 31 pt past the screen edge and only its inner 5 by 72
    /// show, so VoiceOver's "Island" is that visible tab, not the whole shape, most of which is off screen.
    var tab = false

    struct VoiceOver {
        /// The rail is at rest and drawn here: "Island" is offered (the only way in without a pointer, stress test
        /// 2026-11-11).
        var railShown: Bool
        var onRail: () -> Void
        var onRing: (EdgeRailTool) -> Void
    }

    @Environment(\.colorSchemeContrast) private var contrast

    /// A ring added at rest fades in once the body has mostly grown under it, at the divider's moment (0.18 s, about
    /// 86% of the way on `railOpen`), so its icon and value never sit over the bottom shoulder as it narrows away; a
    /// ring that goes fades in the tools' 0.12 s before the body shrinks (controller ruling on Task 4, 2026-11-16).
    private static let ringTransition = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.24).delay(EdgeRailMotion.dividerIn)),
        removal: .opacity.animation(.easeIn(duration: EdgeRailMotion.toolsOut)))

    var body: some View {
        let mirror: CGFloat = side == .left ? -1 : 1
        ZStack(alignment: .topLeading) {
            fill
                .scaleEffect(x: mirror, y: 1)
            if tab, let voiceOver {
                // The visible tab in this view's own frame: the inner 5 pt, x 0 on the right edge and 31 on the left.
                Color.clear
                    .frame(width: EdgeRailMetrics.tabWidth, height: EdgeRailMetrics.tabLength)
                    .offset(x: side == .left ? EdgeRailMetrics.railWidth - EdgeRailMetrics.tabWidth : 0,
                            y: EdgeRailMetrics.tabRise)
                    .modifier(RailElement(voiceOver: voiceOver))
            }
            // A hairline so the black rail can be found on a dark wallpaper, along the curves and the inner face only.
            EdgeRailOutline(bodyHeight: restBody)
                .stroke(EdgeRailInk.outline(contrast), lineWidth: 1)
                .scaleEffect(x: mirror, y: 1)
                .accessibilityHidden(true)
            // Ring i at row i of the layout (`EdgeRailModel.restRings` keeps them aligned).
            ZStack(alignment: .topLeading) {
                ForEach(Array(rings.enumerated()), id: \.element.kind) { index, ring in
                    EdgeRailRingView(ring: ring)
                        .offset(y: EdgeRailMetrics.shoulder + EdgeRailMetrics.ringInset
                                 + EdgeRailMetrics.ringPitch * CGFloat(index))
                        .transition(ringMotion == nil ? .identity : Self.ringTransition)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(ring.spoken)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { voiceOver?.onRing(ring.kind.tool) }
                }
            }
            .animation(ringMotion, value: rings.map(\.kind))
        }
        .frame(width: EdgeRailMetrics.railWidth, height: 2 * EdgeRailMetrics.shoulder + max(0, restBody),
               alignment: .topLeading)
        .accessibilityHidden(voiceOver == nil)
    }

    @ViewBuilder
    private var fill: some View {
        let shape = EdgeRailShape(bodyHeight: restBody).fill(Color.black)
        if let voiceOver, !tab {
            shape.modifier(RailElement(voiceOver: voiceOver))
        } else {
            shape.accessibilityHidden(true)
        }
    }

    /// VoiceOver's "Island" button, offered while the rail is at rest.
    private struct RailElement: ViewModifier {
        let voiceOver: VoiceOver

        func body(content: Content) -> some View {
            content
                .accessibilityElement()
                .accessibilityLabel("Island")
                .accessibilityHint("Shows the Island tools")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { voiceOver.onRail() }
                .accessibilityHidden(!voiceOver.railShown)
        }
    }
}
