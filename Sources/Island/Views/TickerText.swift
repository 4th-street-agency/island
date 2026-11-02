import SwiftUI
import IslandCore

/// A one-line notification title that copes with being too long for its slot (2026-10-01), per the
/// `island.longTitles` setting. A title that fits renders exactly as a plain `Text` does.
///
/// Scroll: static for a moment, then slides left until the end is visible, holds, fades out and back in at the start,
/// and repeats (`TitleTicker` has the timing), or with `cycles` rests at the start once they are done. It is clipped to its own frame, so it can never reach into the notch
/// band, and the edges fade softly where text runs out. A single `TimelineView` exists only while there is something
/// to scroll, so at rest nothing ticks. Icon only (and Reduce Motion): the title is dropped and the symbol beside it
/// stays; with no symbol it is clipped with a soft edge instead of removed.
struct TickerText: View {
    let text: String
    var font: Font = .system(size: 12, weight: .semibold)
    /// False when no symbol stands beside the title, so it must never be removed.
    var canHide = true
    /// Scroll this many cycles per appearance, then rest at the start; nil scrolls for as long as it shows (peeks).
    var cycles: Int? = nil
    @AppStorage(PrefKey.longTitles.rawValue) private var rawMode = LongTitleMode.prefDefault.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var natural: CGFloat = 0
    @State private var slot: CGFloat = 0
    @State private var started = Date()
    @State private var onScreen = false
    /// Its cycles are done: the timeline goes away until the text changes or it appears again.
    @State private var resting = false

    private var behavior: TitleOverflowBehavior {
        LongTitleMode(pref: rawMode).behavior(reduceMotion: reduceMotion, canHide: canHide)
    }
    private var overflows: Bool { TitleTicker.needsScrolling(textWidth: natural, frameWidth: slot) }
    private var wantsToScroll: Bool { behavior == .scroll && overflows }
    private var scrolls: Bool { wantsToScroll && !resting }

    var body: some View {
        Group {
            if scrolls {
                TimelineView(.animation(paused: !onScreen)) { context in
                    strip(elapsed: context.date.timeIntervalSince(started))
                }
            } else {
                strip(elapsed: 0)
            }
        }
        .onPreferenceChange(NaturalWidthKey.self) { natural = $0 }
        .onPreferenceChange(SlotWidthKey.self) { slot = $0 }
        .onAppear { started = Date(); onScreen = true }
        .onDisappear { onScreen = false }
        .onChange(of: text) { started = Date() }
        .onChange(of: wantsToScroll) { started = Date() }
        // Each start runs the cycles again, then rests.
        .task(id: started) {
            resting = false
            guard wantsToScroll,
                  let time = TitleTicker.scrollingTime(cycles: cycles, textWidth: natural, frameWidth: slot) else { return }
            try? await Task.sleep(for: .seconds(time))
            if !Task.isCancelled { resting = true }
        }
        .accessibilityLabel(text)
    }

    private func strip(elapsed: Double) -> some View {
        let frame = TitleTicker.frame(elapsed: elapsed, textWidth: natural, frameWidth: slot, cycles: cycles)
        let overflow = TitleTicker.overflow(textWidth: natural, frameWidth: slot)
        let fade = TitleTicker.edgeFade(offset: frame.offset, overflow: overflow)
        let fades = overflows && behavior != .hide
        return TitleFitLayout(collapses: behavior == .hide) {
            Text(text)
                .font(font)
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()
                .background(GeometryReader { Color.clear.preference(key: NaturalWidthKey.self, value: $0.size.width) })
                .offset(x: -frame.offset)
                .opacity(frame.opacity)
        }
        .clipped()
        .background(GeometryReader { Color.clear.preference(key: SlotWidthKey.self, value: $0.size.width) })
        .mask { edgeMask(leading: fades ? fade.leading : 0, trailing: fades ? fade.trailing : 0) }
    }

    /// Opaque, with a soft edge of `TitleTicker.edgeFadeWidth` on each side that is currently cutting text off.
    private func edgeMask(leading: Double, trailing: Double) -> some View {
        let edge = slot > 0 ? min(0.5, TitleTicker.edgeFadeWidth / slot) : 0
        return LinearGradient(stops: [
            .init(color: .black.opacity(1 - leading), location: 0),
            .init(color: .black, location: edge),
            .init(color: .black, location: 1 - edge),
            .init(color: .black.opacity(1 - trailing), location: 1),
        ], startPoint: .leading, endPoint: .trailing)
    }
}

private struct NaturalWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct SlotWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Sizes its one child like a `Text` would be: its natural width when that fits the proposal, else the proposed
/// width (the child is placed at the leading edge and clipped by the caller). With `collapses` a child that does not
/// fit takes no space at all, which is how icon mode drops the title.
private struct TitleFitLayout: Layout {
    var collapses: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let natural = child.sizeThatFits(.unspecified)
        guard let width = proposal.width, width.isFinite,
              natural.width > width + TitleTicker.tolerance else { return natural }
        return CGSize(width: collapses ? 0 : width, height: natural.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: .unspecified)
    }
}
