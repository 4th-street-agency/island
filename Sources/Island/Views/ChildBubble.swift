import SwiftUI
import IslandCore

/// The island's child circle (spec 4.4): a second ongoing activity as a black circle `IslandMetrics.childGap` right
/// of the island, icon only, the way the iPhone's Dynamic Island splits two activities.
///
/// It splits out of the island and merges back through `split` (0 is the island's own frame, 1 the circle's place,
/// `IslandMetrics.childFrame(for:split:)`): one black capsule that starts hidden under the island, stretches out of
/// its right end and pinches off into the circle while the icon fades in, and the reverse on the way back. The split
/// is driven from `IslandScene.childSlots`, not a transition, so a circle that is merging back keeps the frame of the
/// shape it merges into while the island itself changes.
struct ChildBubble: View {
    let slot: IslandScene.ChildSlot
    let kind: IslandShapeKind
    @ObservedObject var model: AppModel
    @ObservedObject var scene: IslandScene

    var body: some View {
        let leaving = slot.leavingInto != nil
        ChildGlyph(activity: slot.activity, model: model, diameter: scene.metrics.childDiameter, displayID: scene.displayID)
            .modifier(SplitPlacement(split: slot.split, metrics: scene.metrics, kind: kind,
                                     outline: model.showsOutline, scale: leaving ? 1 : scene.childScale))
            .allowsHitTesting(!leaving)
    }
}

/// Places the circle (or the stretching capsule) at `split` in the canvas, below the island's top inset. `split` is
/// animatable, so a spring on it moves both edges and the icon's fade together.
private struct SplitPlacement: ViewModifier, Animatable {
    var split: CGFloat
    let metrics: IslandMetrics
    let kind: IslandShapeKind
    let outline: Bool
    let scale: CGFloat

    var animatableData: CGFloat {
        get { split }
        set { split = newValue }
    }

    func body(content: Content) -> some View {
        let frame = metrics.childFrame(for: kind, split: split)
        let diameter = metrics.childDiameter
        // The icon shows only once the circle is mostly out, so nothing pokes out of the stretching capsule.
        let iconOpacity = Double(min(1, max(0, (split - 0.55) / 0.45)))
        ZStack {
            Capsule(style: .continuous).fill(Color.black)
            if outline {
                Capsule(style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1)
            }
            content
                .frame(width: diameter, height: diameter)
                .opacity(iconOpacity)
        }
        .frame(width: frame.width, height: frame.height)
        .scaleEffect(scale)
        .position(x: frame.midX, y: frame.midY - metrics.topInset)
    }
}

/// What the circle holds: the activity's symbol (or the artwork for Now Playing) and, when it has progress, a thin
/// ring on the circle's outer edge (break: focus toward the next break, timer: time elapsed, download: received;
/// Isaac 2026-10-02: on the edge, not inset, so the middle reads). The break live activity is the one with text
/// instead of a symbol (2026-10-01): its minutes left as a bare number, "12", then "45s" in the last minute, amber.
struct ChildGlyph: View {
    let activity: LiveActivity
    @ObservedObject var model: AppModel
    let diameter: CGFloat
    /// The display of the island it hangs from: a press or VoiceOver action there makes that display the active one.
    let displayID: CGDirectDisplayID

    var body: some View {
        ZStack {
            if activity.kind == .nowPlaying {
                MediaGlyph(media: model.media, size: diameter - 7)
            } else {
                if let progress = activity.progress {
                    // On the edge: the stroke's outside flush with the circle, leaving the middle to the content.
                    ProgressRing(progress: progress, tint: tint, lineWidth: Self.ringWidth)
                        .frame(width: diameter - Self.ringWidth, height: diameter - Self.ringWidth)
                }
                if activity.kind == .screenBreak, let text = activity.subtitle {
                    BreakValue(value: BreakText.childValue(text), tint: tint, diameter: diameter)
                } else if let symbol = activity.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: diameter * (activity.progress == nil ? 0.46 : 0.42), weight: .semibold))
                        .foregroundStyle(tint)
                }
            }
        }
        .frame(width: diameter, height: diameter)
        .contentShape(Circle())
        .gesture(press)
        // The press gesture is invisible to VoiceOver: it gets a button that opens the same page.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(activity.spokenLabel(title: spokenTitle))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            model.pointerReached(displayID)
            model.clickChild()
        }
        .help([activity.title, activity.subtitle].compactMap { $0 }.joined(separator: ", "))
    }

    private var tint: Color { activity.tintHex.flatMap { Color(hex: $0) } ?? .white }
    /// Now Playing's track title lives on the media feature, not the activity.
    private var spokenTitle: String? { activity.kind == .nowPlaying ? model.media.nowPlaying?.title : nil }

    static let ringWidth: CGFloat = 2

    private var press: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                model.pointerReached(displayID)
                model.setChildPressed(true)
            }
            .onEnded { value in
                model.setChildPressed(false)
                if hypot(value.translation.width, value.translation.height) < 6 { model.clickChild() }
            }
    }
}

/// The break's time left inside its ring: the minutes as a bare number, and in the last minute the seconds with a
/// small "s" on the same baseline (Isaac 2026-10-02).
private struct BreakValue: View {
    let value: BreakText.ChildValue
    let tint: Color
    let diameter: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(value.number)
                .font(.system(size: diameter * 0.44, weight: .bold).monospacedDigit())
            if value.unit == "s" {
                Text("s").font(.system(size: diameter * 0.28, weight: .bold))
            }
        }
        .foregroundStyle(tint)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(width: diameter - 2 * ChildGlyph.ringWidth - 2)
    }
}

/// Now Playing's artwork as a circle, the way the iPhone shows music beside another activity.
private struct MediaGlyph: View {
    @ObservedObject var media: MediaFeature
    let size: CGFloat

    var body: some View {
        ArtworkView(image: media.capsuleArtwork, size: size, corner: size / 2)
    }
}
