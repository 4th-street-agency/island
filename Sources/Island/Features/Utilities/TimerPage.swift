import SwiftUI
import AppKit
import IslandCore

/// The Timer tab: one card with a minute ruler. Idle it picks a length; running it shows the time left.
struct TimerPage: View {
    @ObservedObject var utilities: UtilitiesFeature

    static let amber = Color(hex: "#FF9F0A") ?? .orange

    var body: some View {
        Group {
            if let timer = utilities.timer {
                // Ticks on the timer's own seconds, so the readout changes exactly when a second is used up.
                TimelineView(.periodic(from: timer.startedAt, by: 1)) { context in
                    TimerCard(utilities: utilities, now: context.date)
                }
            } else {
                TimerCard(utilities: utilities, now: Date())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(CardBackground())
    }
}

private struct TimerCard: View {
    @ObservedObject var utilities: UtilitiesFeature
    let now: Date
    @State private var scrollRemainder = 0.0
    @StateObject private var focus = DialFocus()

    private static let presets: [(label: String, minutes: Int)] = [("15m", 15), ("25m", 25), ("45m", 45), ("1h", 60)]
    private static let scrollPointsPerMinute = 6.0
    private var amber: Color { TimerPage.amber }

    var body: some View {
        VStack(spacing: 0) {
            topRow
            ruler
            bottomRow
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .onAppear { focus.sync(to: utilities.defaultMinutes) }
        .onChange(of: utilities.defaultMinutes) { _, minutes in focus.sync(to: minutes) }
    }

    // MARK: Rows

    private var topRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "timer")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(amber)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(amber.opacity(0.2)))
            if utilities.timer == nil {
                // The edge rail's 300 wide card cannot hold the title and the presets: the presets came out as empty
                // pills there, so the title gives way, then the pills tighten (final review 2026-11-10).
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) {
                        titleText
                        Spacer(minLength: 8)
                        presetRow(padding: 12)
                    }
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        presetRow(padding: 12)
                    }
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        presetRow(padding: 8)
                    }
                }
            } else {
                titleText
                Spacer(minLength: 8)
            }
        }
        .frame(height: 28)
    }

    private var titleText: some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
    }

    private func presetRow(padding: CGFloat) -> some View {
        HStack(spacing: 6) {
            ForEach(Self.presets, id: \.minutes) { preset in
                let selected = utilities.defaultMinutes == preset.minutes
                Button(preset.label) { select(preset.minutes, bump: false) }
                    .buttonStyle(TimerPillStyle(fill: selected ? amber : .white.opacity(0.12),
                                                foreground: selected ? .black.opacity(0.85) : .white.opacity(0.85),
                                                height: 24, font: 12, padding: padding))
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var ruler: some View {
        let remaining = utilities.timer?.remaining(at: now)
        let lit = remaining.map(TimerDial.litMinutes(remaining:)) ?? utilities.defaultMinutes
        // The last lit tick fades with the minute it is spending, so the drain is smooth rather than one step a minute.
        let partial = remaining.map { min(1, max(0, $0 / 60 - Double(lit - 1))) } ?? 1
        return MinuteRuler(lit: lit, partial: partial, bumpAmount: focus.amount, bumpCenter: focus.center,
                           interactive: utilities.timer == nil, onPick: { select($0) }, onScroll: scroll)
            .frame(maxHeight: .infinity)
    }

    /// The buttons keep their labels whole and the readout scales down instead. In the edge rail's 300 wide card
    /// "Start Timer" truncated and the running readout came out as "2...", so the running row's pills tighten until
    /// the row fits beside the readout (final review 2026-11-10). Paused at 10 minutes or more, or with an hour or more
    /// left, even the tightest pills left the readout "1:0...", so the last row draws Pause, Resume and Cancel as icons
    /// (stress test 2026-11-11). The panel keeps the first, widest row.
    private var bottomRow: some View {
        ViewThatFits(in: .horizontal) {
            bottomRow(padding: 12)
            bottomRow(padding: 8)
            bottomRow(padding: 5)
            bottomRow(padding: 5, icons: true)
        }
        .frame(height: 40)
    }

    private func bottomRow(padding: CGFloat, icons: Bool = false) -> some View {
        HStack(alignment: .center, spacing: 8) {
            if let timer = utilities.timer {
                if icons { runningIcons(timer) } else { runningButtons(timer, padding: padding) }
            } else {
                Button("Start Timer") { utilities.startTimer(minutes: utilities.defaultMinutes) }
                    .buttonStyle(TimerPillStyle(fill: amber.opacity(0.28), foreground: amber, height: 34, font: 15, padding: 18))
                    .fixedSize()
            }
            Spacer(minLength: 8)
            Text(readout)
                .font(.system(size: 32, weight: .bold).monospacedDigit())
                .foregroundStyle(amber)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func runningButtons(_ timer: CountdownTimer, padding: CGFloat) -> some View {
        HStack(spacing: padding < 8 ? 6 : 8) {
            Button(timer.isPaused ? "Resume" : "Pause") {
                if timer.isPaused { utilities.resumeTimer() } else { utilities.pauseTimer() }
            }
            .buttonStyle(TimerPillStyle(fill: amber.opacity(0.28), foreground: amber, height: 30, font: 13, padding: padding))
            Button("+5m") { utilities.extendTimer(minutes: 5) }
                .buttonStyle(TimerPillStyle(fill: .white.opacity(0.12), foreground: .white.opacity(0.85), height: 30, font: 13,
                                            padding: padding))
            Button("Cancel") { utilities.cancelTimer() }
                .buttonStyle(TimerPillStyle(fill: .white.opacity(0.12), foreground: .white.opacity(0.85), height: 30, font: 13,
                                            padding: padding))
        }
        .fixedSize()
    }

    /// The running row's buttons at their narrowest: the same pills and colours, Pause, Resume and Cancel as symbols
    /// (named for VoiceOver), +5m kept as text.
    private func runningIcons(_ timer: CountdownTimer) -> some View {
        HStack(spacing: 6) {
            Button {
                if timer.isPaused { utilities.resumeTimer() } else { utilities.pauseTimer() }
            } label: {
                Image(systemName: timer.isPaused ? "play.fill" : "pause.fill")
            }
            .buttonStyle(TimerPillStyle(fill: amber.opacity(0.28), foreground: amber, height: 30, font: 13, padding: 10))
            .accessibilityLabel(timer.isPaused ? "Resume" : "Pause")
            Button("+5m") { utilities.extendTimer(minutes: 5) }
                .buttonStyle(TimerPillStyle(fill: .white.opacity(0.12), foreground: .white.opacity(0.85), height: 30, font: 13,
                                            padding: 5))
            Button { utilities.cancelTimer() } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(TimerPillStyle(fill: .white.opacity(0.12), foreground: .white.opacity(0.85), height: 30, font: 13,
                                        padding: 10))
            .accessibilityLabel("Cancel")
        }
        .fixedSize()
    }

    // MARK: Text

    private var title: String {
        guard let timer = utilities.timer else { return "Pick a length" }
        guard let endsAt = timer.endsAt else { return "Paused" }
        return "Ends at " + endsAt.formatted(date: .omitted, time: .shortened)
    }

    private var readout: String {
        let seconds = utilities.timer?.remaining(at: now).rounded(.up) ?? Double(utilities.defaultMinutes * 60)
        return ClockText.format(seconds)
    }

    // MARK: Picking

    /// Moves the selection, with one light tap on the trackpad for every minute passed. `bump` lets the dial grow
    /// its focus bump: on for drag and scroll, off for the preset buttons.
    private func select(_ minute: Int, bump: Bool = true) {
        let from = utilities.defaultMinutes
        let to = min(TimerDial.minutes.upperBound, max(TimerDial.minutes.lowerBound, minute))
        if bump { focus.moved(to: to) }
        guard to != from else { return }
        // One light tap per move, and no more than one per frame however fast the drag; none for the presets.
        if bump { Self.tap() }
        utilities.setDefaultMinutes(to)
    }

    private static var lastTap: TimeInterval = 0

    private static func tap() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastTap >= 1.0 / 60 else { return }
        lastTap = now
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    private func scroll(_ event: NSEvent) {
        guard utilities.timer == nil, event.momentumPhase == [] else { return }
        if event.phase == .began { scrollRemainder = 0 }
        // A trackpad scrolls sideways along the ruler; a wheel has only the vertical axis.
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaX : event.scrollingDeltaY
        guard delta != 0 else { return }
        let step = TimerDial.scrollStep(accumulated: scrollRemainder, delta: Double(delta), pointsPerMinute: Self.scrollPointsPerMinute)
        scrollRemainder = step.remainder
        select(utilities.defaultMinutes + step.minutes)
    }
}

/// 60 ticks, one per minute, labelled every 5. Ticks up to `lit` glow amber with a gradient, the rest are dim,
/// and a small triangle marks the last lit one.
///
/// While the dial is moved, the tick under the marker grows and its neighbours taper (`TimerBump`). `bumpAmount`
/// and `bumpCenter` are the animatable part: `DialFocus` springs them, and the ruler redraws once per frame only
/// while a spring runs.
struct MinuteRuler: View, Animatable {
    let lit: Int
    let partial: Double
    var bumpAmount: Double
    var bumpCenter: Double
    let interactive: Bool
    let onPick: (Int) -> Void
    let onScroll: (NSEvent) -> Void

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(bumpAmount, bumpCenter) }
        set { (bumpAmount, bumpCenter) = (newValue.first, newValue.second) }
    }

    private static let inset: CGFloat = 8
    private static let labelHeight: CGFloat = 13
    private static let triangleHeight: CGFloat = 6
    /// The resting tick height, as a share of the room between the labels and the marker.
    private static let baseFraction: CGFloat = 0.55

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width - 2 * Self.inset
            Canvas { context, size in draw(context, size) }
                .contentShape(Rectangle())
                .overlay { if interactive { ScrollCatcher(onScroll: onScroll) } }
                // On the whole, after the overlay, so a press anywhere on the ruler reaches it.
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    guard interactive else { return }
                    onPick(TimerDial.minute(atX: Double(value.location.x - Self.inset), width: Double(width)))
                })
        }
        .accessibilityElement()
        .accessibilityLabel("Timer length")
        .accessibilityValue("\(lit) minutes")
        .accessibilityAdjustableAction { direction in
            guard interactive else { return }
            switch direction {
            case .increment: onPick(lit + 1)
            case .decrement: onPick(lit - 1)
            @unknown default: break
            }
        }
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let amber = TimerPage.amber
        let width = Double(size.width - 2 * Self.inset)
        let tickTop = Self.labelHeight + 3
        let tickBottom = size.height - Self.triangleHeight - 3
        let tickSpace = max(8, tickBottom - tickTop)
        for minute in TimerDial.minutes {
            let x = Self.inset + CGFloat(TimerDial.centerX(ofMinute: minute, width: width))
            let major = minute % 5 == 0
            let isLast = minute == lit
            // Every tick is the same short height at rest; the bump grows them up from the shared baseline.
            let height = TimerBump.height(base: tickSpace * Self.baseFraction, full: tickSpace, amount: bumpAmount,
                                          tick: minute, center: bumpCenter)
            let rect = CGRect(x: x - 1, y: tickBottom - height, width: 2, height: height)
            let path = Path(roundedRect: rect, cornerRadius: 1)
            context.fill(path, with: .color(.white.opacity(0.2)))
            if minute <= lit {
                // Brighter toward the selection.
                let ramp = lit > 1 ? Double(minute - 1) / Double(lit - 1) : 1
                let strength = (0.45 + 0.55 * ramp) * (isLast ? partial : 1)
                context.fill(path, with: .color(amber.opacity(strength)))
            }
            if major {
                let label = Text("\(minute)").font(.system(size: 11, weight: .semibold)).foregroundStyle(minute <= lit ? amber : .white.opacity(0.35))
                context.draw(label, at: CGPoint(x: x, y: Self.labelHeight / 2), anchor: .center)
            }
        }
        if lit >= 1 {
            let x = Self.inset + CGFloat(TimerDial.centerX(ofMinute: lit, width: width))
            var triangle = Path()
            triangle.move(to: CGPoint(x: x - 4, y: size.height))
            triangle.addLine(to: CGPoint(x: x + 4, y: size.height))
            triangle.addLine(to: CGPoint(x: x, y: size.height - Self.triangleHeight))
            triangle.closeSubpath()
            context.fill(triangle, with: .color(amber.opacity(max(0.4, partial))))
        }
    }
}

/// Drives the dial's focus bump. While the dial is being dragged or scrolled `amount` springs up to 1 and
/// `center` glides to the selected minute; 0.35 s after the last movement `amount` springs back to 0.
@MainActor
final class DialFocus: ObservableObject {
    @Published private(set) var amount = 0.0
    @Published private(set) var center = 0.0
    /// True from the first movement until the bump has been told to settle.
    private var active = false
    private var settle: DispatchWorkItem?

    /// While nothing is moving the centre just follows the selection (no animation), so the next bump always
    /// starts on the marker and never slides in from an old spot. Call on appear and when the selection changes.
    func sync(to minute: Int) {
        guard !active, center != Double(minute) else { return }
        setWithoutAnimation { center = Double(minute) }
    }

    /// The selection is at `minute` and something is moving it.
    func moved(to minute: Int) {
        let target = Double(minute)
        if !active {
            active = true
            // Put the centre on the marker and let that render land on its own; only then grow the bump. In one
            // transaction the centre would be animated along with the amount, from wherever it was last drawn.
            setWithoutAnimation { center = target }
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.active else { return }
                    withAnimation(IslandMotion.hoverIn.animation) { self.amount = 1 }
                }
            }
        } else if center != target {
            withAnimation(IslandMotion.hoverOut.animation) { center = target }
        }
        settle?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.rest() } }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func rest() {
        settle = nil
        active = false
        guard amount != 0 else { return }
        withAnimation(IslandMotion.hoverOut.animation) { amount = 0 }
    }

    private func setWithoutAnimation(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }
}

/// Catches the scroll wheel over the ruler so it picks minutes. It is also what tells the island's swipe
/// handling that a swipe up starting here scrolls something and must not close the panel (see
/// `IslandWindowController.swipeUpMayClose`).
struct ScrollCatcher: NSViewRepresentable {
    let onScroll: (NSEvent) -> Void

    func makeNSView(context: Context) -> ScrollCapturingView {
        let view = ScrollCapturingView()
        view.onScroll = onScroll
        return view
    }

    func updateNSView(_ view: ScrollCapturingView, context: Context) {
        view.onScroll = onScroll
    }
}

final class ScrollCapturingView: NSView {
    var onScroll: ((NSEvent) -> Void)?

    /// Takes part in hit testing for scroll events only, so clicks and drags still reach the ruler's gesture.
    override func hitTest(_ point: NSPoint) -> NSView? {
        NSApp.currentEvent?.type == .scrollWheel ? super.hitTest(point) : nil
    }

    override func scrollWheel(with event: NSEvent) {
        onScroll?(event)
    }
}

/// A capsule button: amber or grey fill with its own text colour, dimming a little while pressed.
struct TimerPillStyle: ButtonStyle {
    let fill: Color
    let foreground: Color
    let height: CGFloat
    let font: CGFloat
    var padding: CGFloat = 12

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: font, weight: .semibold))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, padding)
            .frame(height: height)
            .background(Capsule().fill(fill))
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(IslandMotion.pressRelease.animation, value: configuration.isPressed)
    }
}
