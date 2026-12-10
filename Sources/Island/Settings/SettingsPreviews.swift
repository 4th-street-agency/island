import SwiftUI
import IslandCore

// Live previews for the Settings pages (redesign 2026-10-01): Island's real views and shapes with demo data, at a
// reduced scale inside a `PreviewCard`. They never touch the live island, and animate only while their page is on
// screen and the window is visible (`settingsAnimates`); otherwise they hold still on a representative frame.

/// A strip of menu bar across the whole width offered, with the island hanging from its middle, in the island's
/// own metrics (notch style on a notched screen). Drawn at 1x, `height` tall, then scaled.
struct IslandStage<Content: View>: View {
    let metrics: IslandMetrics
    let kind: IslandShapeKind
    var outline = false
    var glass = false
    var glow: Color? = nil
    var height: CGFloat = 70
    /// The largest scale; it shrinks so `fits`, the widest shape the preview shows, takes at most 86% of the width
    /// (a notch-style island is the notch plus both ears, far wider than the floating capsule).
    var scale: CGFloat = 1
    var fits: IslandShapeKind = .compactWide
    /// Points of menu bar kept clear at each end of `fits`, so a narrow stage still shows the menu bar's items (the
    /// clock) beside the island, at the island's real size relative to them, as on screen.
    var menuRoom: CGFloat = 0
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            let widest = metrics.size(for: fits).width
            let scale = min(scale, 0.86 * proxy.size.width / widest, proxy.size.width / (widest + 2 * menuRoom))
            IslandStageCanvas(metrics: metrics, kind: kind, outline: outline, glass: glass, glow: glow,
                              width: proxy.size.width / scale, height: height, content: content)
                .scaleEffect(scale, anchor: .topLeading)
        }
        .frame(height: height * scale)
    }
}

private struct IslandStageCanvas<Content: View>: View {
    let metrics: IslandMetrics
    let kind: IslandShapeKind
    let outline: Bool
    let glass: Bool
    let glow: Color?
    let width: CGFloat
    let height: CGFloat
    let content: Content
    @Environment(\.settingsAnimates) private var animates

    var body: some View {
        let size = metrics.size(for: kind)
        let corners = metrics.corners(for: kind)
        let shape = IslandShape(top: corners.top, bottom: corners.bottom, topFlare: corners.topFlare)
        ZStack(alignment: .top) {
            PreviewMenuBar(height: metrics.menuBarHeight)
            ZStack(alignment: .top) {
                if let glow {
                    GlowPulse(shape: shape, color: glow, paused: !animates).frame(width: size.width, height: size.height)
                }
                shape
                    .fill(glass && kind == .expanded ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color.black))
                    .shadow(color: .black.opacity(kind == .expanded ? 0.4 : 0), radius: 20, y: 10)
                    .frame(width: size.width, height: size.height)
                if outline {
                    shape.stroke(Color.white.opacity(0.14), lineWidth: 1).frame(width: size.width, height: size.height)
                }
                ZStack(alignment: .top) {
                    Color.clear
                    content
                        .padding(.top, metrics.contentTopInset(for: kind))
                        .frame(width: size.width, height: size.height, alignment: .top)
                        .id(kind)
                        .transition(.islandContent(height: min(size.height, 44)))
                }
                .frame(width: width, height: max(0, height - metrics.topInset))
                .clipShape(IslandCutout(size: size, corners: corners))
            }
            .padding(.top, metrics.topInset)
        }
        .frame(width: width, height: height, alignment: .top)
        .clipped()
        .environment(\.islandNotch, metrics.notch)
    }
}

/// A plain menu bar: Apple menu and app name on the left, Wi-Fi and the time on the right.
private struct PreviewMenuBar: View {
    let height: CGFloat

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "apple.logo").font(.system(size: 13, weight: .medium))
            Text("Finder").font(.system(size: 13, weight: .semibold)).fixedSize()
            Text("File").font(.system(size: 13)).fixedSize()
            Spacer(minLength: 0)
            Image(systemName: "wifi").font(.system(size: 12, weight: .medium))
            // Never "..." on a narrow stage: the island simply covers what does not fit.
            Text("9:41").font(.system(size: 13, weight: .medium)).monospacedDigit().fixedSize()
        }
        .foregroundStyle(.white.opacity(0.85))
        .padding(.horizontal, 16)
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(0.07))
    }
}

/// Runs `step` every `interval` seconds while the previews animate; nothing at all otherwise.
private struct PreviewClock: ViewModifier {
    let interval: Double
    let step: () -> Void
    @Environment(\.settingsAnimates) private var animates

    func body(content: Content) -> some View {
        content.task(id: animates) {
            guard animates else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled else { return }
                step()
            }
        }
    }
}

extension View {
    fileprivate func previewClock(every interval: Double, _ step: @escaping () -> Void) -> some View {
        modifier(PreviewClock(interval: interval, step: step))
    }
}

private enum Demo {
    static let start = Date(timeIntervalSinceReferenceDate: 0)

    static func activity(_ kind: ActivityKind, _ presentation: LiveActivity.Presentation, title: String? = nil,
                         subtitle: String? = nil, symbol: String? = nil, tint: String? = nil, progress: Double? = nil,
                         video: String? = nil) -> LiveActivity {
        LiveActivity(id: "settings.preview.\(kind.rawValue)", kind: kind, presentation: presentation, startedAt: start,
                     title: title, subtitle: subtitle, symbol: symbol, tintHex: tint, progress: progress,
                     videoName: video)
    }

    /// Compact Now Playing as `MediaCompactView` draws it, with stand-in artwork.
    static func media(metrics: IslandMetrics, playing: Bool) -> some View {
        NotchEars(leading: metrics.capsuleArtwork.leading) {
            CapsuleArtwork(image: MiniIsland.artwork, tile: metrics.capsuleArtwork, height: metrics.capsuleHeight)
        } right: {
            Waveform(isPlaying: playing, tint: .islandPink, maxHeight: metrics.capsuleHeight * 0.5)
                .padding(.trailing, 7)
        }
        .frame(maxHeight: .infinity)
    }
}

// MARK: Island

/// The island cycling through compact, a notification and the open panel, with the outline and glass settings as
/// they are now. Changing glass or the outline jumps to the panel; changing long titles jumps to the notification.
struct IslandSettingsPreview: View {
    let model: AppModel
    @Environment(\.settingsMetrics) private var metrics
    let outline: Bool
    let glass: Bool
    let longTitles: String
    @State private var step: Step = .panel

    enum Step: CaseIterable {
        case compact, notification, panel

        var kind: IslandShapeKind {
            switch self {
            case .compact: return .compact
            case .notification: return .peek
            case .panel: return .expanded
            }
        }
    }

    var body: some View {
        PreviewCard(height: 178, label: "The island as compact, a notification and the open panel") {
            IslandStage(metrics: metrics, kind: step.kind, outline: outline, glass: glass,
                        height: 240 + metrics.contentTopInset(for: .expanded), scale: 0.7, fits: .expanded) {
                switch step {
                case .compact: Demo.media(metrics: metrics, playing: true)
                case .notification: PeekView(activity: Self.notification, model: model)
                case .panel: MiniPanelContent()
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .previewClock(every: 2.6) { advance() }
        .onChange(of: glass) { show(.panel) }
        .onChange(of: outline) { show(.panel) }
        .onChange(of: longTitles) { show(.notification) }
    }

    /// Long on purpose, so Scroll and Icon only both show.
    private static let notification = Demo.activity(.agentWaiting, .peek, title: "Island needs you to approve a command",
                                                     subtitle: "Bash", symbol: "hand.raised.fill", tint: "#FF5FA2")

    private func advance() {
        let all = Step.allCases
        show(all[(all.firstIndex(of: step)! + 1) % all.count])
    }

    private func show(_ next: Step) {
        guard next != step else { return }
        withAnimation(IslandMotion.spring(from: step.kind, to: next.kind).animation) { step = next }
    }
}

// MARK: Now Playing

/// The compact media capsule; with "Peek when the track changes" on, a peek with the new track now and then.
struct NowPlayingSettingsPreview: View {
    let model: AppModel
    @Environment(\.settingsMetrics) private var metrics
    let enabled: Bool
    let peeks: Bool
    @State private var peeking = false
    @Environment(\.settingsAnimates) private var animates

    var body: some View {
        let kind: IslandShapeKind = !enabled ? .idle : (peeking && peeks ? .peek : .compact)
        PreviewCard(height: 140, label: "The compact Now Playing capsule",
                    caption: !enabled ? "Now Playing is off"
                        : (kind == .peek ? "When the track changes" : "While something plays")) {
            IslandStage(metrics: metrics, kind: kind, height: 76, scale: 1.4, fits: .peek) {
                switch kind {
                case .compact: Demo.media(metrics: metrics, playing: animates)
                case .peek: PeekView(activity: Self.trackChange, model: model)
                default: Color.clear
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .previewClock(every: 2.4) {
            guard enabled, peeks else { return }
            withAnimation(IslandMotion.spring(from: peeking ? .peek : .compact, to: peeking ? .compact : .peek).animation) {
                peeking.toggle()
            }
        }
    }

    private static let trackChange = Demo.activity(.nowPlaying, .peek, title: "Golden hour", subtitle: "Island Radio")
}

// MARK: Calendar

/// The meeting countdown capsule, counting from the lead time set below it.
struct CalendarSettingsPreview: View {
    let model: AppModel
    @Environment(\.settingsMetrics) private var metrics
    let enabled: Bool
    let leadMinutes: Int

    var body: some View {
        let activity = Demo.activity(.meeting, .compactWide, title: "Design review", subtitle: "in \(leadMinutes) min",
                                     symbol: "video.fill", tint: "#FF9F0A")
        PreviewCard(height: 140, label: "The meeting countdown capsule",
                    caption: enabled ? "\(leadMinutes) minutes before a meeting, with Join one click away"
                        : "The countdown is off") {
            IslandStage(metrics: metrics, kind: enabled ? .compactWide : .idle, height: 76, scale: 1.4) {
                if enabled { GenericCompactView(activity: activity, height: metrics.capsuleHeight) }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

// MARK: Agents

/// The "needs you" notification with its pink glow.
struct AgentsSettingsPreview: View {
    let model: AppModel
    @Environment(\.settingsMetrics) private var metrics
    let enabled: Bool

    var body: some View {
        PreviewCard(height: 140, label: "An agent asking for you, with the pink glow",
                    caption: enabled ? "When a session needs you, the island glows" : "Agent sessions are off") {
            IslandStage(metrics: metrics, kind: enabled ? .peek : .idle, glow: enabled ? .islandPink : nil,
                        height: 76, scale: 1.25, fits: .peek) {
                if enabled { PeekView(activity: Self.waiting, model: model) }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private static let waiting = Demo.activity(.agentWaiting, .peek, title: "Claude needs you", subtitle: "Approve a command",
                                               symbol: "hand.raised.fill", tint: "#FF5FA2")
}

// MARK: Breaks

/// A small break screen beside the island's break capsule: the live countdown to the next break, then the
/// countdown just before it, as set on this page.
struct BreaksSettingsPreview: View {
    let model: AppModel
    @Environment(\.settingsMetrics) private var metrics
    @ObservedObject var breaks: BreaksFeature
    let enabled: Bool
    let interval: Double
    let shortDuration: Double
    let live: Bool
    let lead: Double
    let message: String
    /// `BreakBackground` raw value: the landscapes and Your photos draw the next break's image under glass, as the
    /// break will.
    let background: String
    @State private var countdown: Int? = nil
    /// Seconds since the preview started ticking: the break screen's readout and the capsule's cycle follow it.
    @State private var second = 0
    private static let started = Date(timeIntervalSinceReferenceDate: 0)

    var body: some View {
        PreviewCard(height: 176, label: "The break screen and the break countdown in the island") {
            HStack(alignment: .top, spacing: 16) {
                screen
                    .frame(width: 256, height: 160)
                VStack(alignment: .leading, spacing: 8) {
                    // Half a card wide: a notch-style capsule would otherwise cover the menu bar's app name and clock.
                    IslandStage(metrics: metrics, kind: capsule == nil ? .idle : .compact, height: 60, scale: 1.2,
                                fits: .compact, menuRoom: 90) {
                        if let capsule { GenericCompactView(activity: capsule, height: metrics.capsuleHeight) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Text(caption)
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(8)
        }
        .previewClock(every: 1) { tick() }
    }

    /// A 16:10 break screen, scaled to fit, over a dark stand-in for the blurred desktop. A small screen, so the
    /// thumbnail's text stays readable.
    private var screen: some View {
        let stage = CGSize(width: 1100, height: 687.5)
        let scale = 256 / stage.width
        let duration = max(15, Int(shortDuration))
        let session = BreakScreenModel.Session(kind: .short, startedAt: Self.started,
                                               endsAt: Self.started.addingTimeInterval(Double(duration)))
        // Your photos shows the prepared photo, else (not ready, no access, an empty source) a landscape, as the
        // break will.
        let choice = BreakBackground(rawValue: background) ?? .prefDefault
        let photo = choice == .photos
            ? PhotoArtProvider.shared.peekKey().flatMap { BreakArtLibrary.image($0) != nil ? $0 : nil }
            : nil
        let peeked = BreakArtChoice.key(background: choice, photo: photo, landscape: { BreakArtPicker.shared.peek() })
        let art = peeked.flatMap { BreakArtLibrary.image($0) != nil ? $0 : nil }
        return BreakArtStage(slug: art, startedAt: Self.started, duration: 3600) {
            ZStack {
                if art == nil {
                    LinearGradient(colors: [Color(hex: "#20252F") ?? .black, Color(hex: "#0D0F13") ?? .black],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                BreakContent(session: session, now: Self.started.addingTimeInterval(Double(3 + second % (duration - 3))),
                             breaks: breaks, showsControls: true, preview: true)
                    .id(message)
                BreakClock().padding(.top, BreakClock.topInset).frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(width: stage.width, height: stage.height)
        .scaleEffect(scale)
        .frame(width: stage.width * scale, height: stage.height * scale)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 1))
        .opacity(enabled ? 1 : 0.4)
    }

    /// The capsule showing now: "Break in N" during the countdown, else the live minutes to the next break.
    private var capsule: LiveActivity? {
        guard enabled else { return nil }
        if let countdown {
            return Demo.activity(.screenBreak, .compact, subtitle: "Break in \(countdown)", symbol: IslandSymbols.screenBreak,
                                 tint: BreaksFeature.tintHex)
        }
        guard live else { return nil }
        return Demo.activity(.screenBreak, .compact, title: "Next break", subtitle: BreakText.liveCountdown(interval),
                             symbol: IslandSymbols.screenBreak)
    }

    private var caption: String {
        guard enabled else { return "Screen breaks are off." }
        if countdown != nil { return "The last seconds before a break." }
        return live ? "Time to your next break, while you focus." : "The island counts down only just before a break."
    }

    /// Every 8 s the countdown runs from the lead time, a second a step, then the live minutes come back.
    private func tick() {
        second += 1
        if let current = countdown {
            countdown = current > 1 ? current - 1 : nil
        } else if lead > 0, second % 8 == 0 {
            countdown = Int(lead)
        }
    }
}

// MARK: Timer

/// The running timer's capsule above a small dial set to the default length.
struct TimerSettingsPreview: View {
    let model: AppModel
    @Environment(\.settingsMetrics) private var metrics
    let minutes: Int
    @State private var elapsed = 0

    var body: some View {
        let left = max(0, minutes * 60 - elapsed)
        let activity = Demo.activity(.timer, .compact, subtitle: ClockText.format(Double(left)), symbol: "timer",
                                     tint: "#FF9F0A")
        PreviewCard(height: 170, label: "The timer capsule and the minute dial") {
            VStack(spacing: 12) {
                IslandStage(metrics: metrics, kind: .compact, height: 60, scale: 1.4, fits: .compact) {
                    GenericCompactView(activity: activity, height: metrics.capsuleHeight)
                }
                MinuteRuler(lit: minutes, partial: 1, bumpAmount: 0, bumpCenter: Double(minutes), interactive: false,
                            onPick: { _ in }, onScroll: { _ in })
                    .frame(width: 380, height: 46)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.55)))
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .previewClock(every: 1) { elapsed += 1 }
        .onChange(of: minutes) { elapsed = 0 }
    }
}

// MARK: Tray

/// The drop zone the island turns into while something is dragged: AirDrop and Keep in tray, each lighting up in turn.
struct TraySettingsPreview: View {
    let model: AppModel
    @Environment(\.settingsMetrics) private var metrics
    let enabled: Bool
    @State private var lit = 0

    var body: some View {
        let radii = metrics.dropZoneTileRadii
        PreviewCard(label: "The drop zone, with AirDrop and Keep in tray",
                    caption: enabled ? "While you drag a file, an image or a link"
                        : "The tray is not offered while dragging") {
            IslandStage(metrics: metrics, kind: enabled ? .dropZone : .idle,
                        height: metrics.size(for: .dropZone).height + metrics.topInset + 6, scale: 1.05,
                        fits: .dropZone) {
                if enabled {
                    HStack(spacing: 8) {
                        DropTargetTile(symbol: AirDropDropTarget.symbol, title: "AirDrop", detail: "Drop to send",
                                       tint: AirDropDropTarget.tint, isTargeted: lit == 1, compact: true, radii: radii)
                        DropTargetTile(symbol: "tray.and.arrow.down.fill", title: "Keep in tray", detail: "Drop to save",
                                       tint: .white, isTargeted: lit == 2, compact: true, radii: radii)
                    }
                    .padding(IslandMetrics.dropZoneInset)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .previewClock(every: 1.3) { lit = (lit + 1) % 3 }
    }
}

// MARK: Volume and brightness

/// The volume capsule, its level rising and falling.
struct HUDSettingsPreview: View {
    let model: AppModel
    @Environment(\.settingsMetrics) private var metrics
    let enabled: Bool
    @State private var level = 0.62
    @State private var rising = true

    var body: some View {
        let activity = Demo.activity(.hud, .compactWide, title: "Volume", subtitle: "\(Int((level * 100).rounded()))%",
                                     symbol: HUDSymbols.volume(level: level, muted: false), progress: level)
        PreviewCard(height: 140, label: "The volume level in the island",
                    caption: enabled ? "As you change the volume or brightness" : "The macOS overlay shows instead") {
            IslandStage(metrics: metrics, kind: enabled ? .compactWide : .idle, height: 76, scale: 1.4) {
                if enabled { HUDCompactView(activity: activity, height: metrics.capsuleHeight) }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .previewClock(every: 0.45) {
            let next = level + (rising ? 0.0625 : -0.0625)
            if next >= 1 || next <= 0.25 { rising.toggle() }
            level = min(1, max(0.25, next))
        }
    }
}

// MARK: Power and AirPods

/// AirPods connecting, in the colour chosen for AirPods Max, with a battery ring; then a charging alert.
struct PowerSettingsPreview: View {
    let model: AppModel
    @Environment(\.settingsMetrics) private var metrics
    let powerAlerts: Bool
    let accessories: Bool
    let maxColor: String
    @State private var showsCharging = false
    @Environment(\.settingsAnimates) private var animates

    var body: some View {
        let charging = powerAlerts && (showsCharging || !accessories)
        let kind: IslandShapeKind = charging ? .peek : (accessories ? .compact : .idle)
        PreviewCard(height: 140, label: "AirPods connecting with their battery, and a charging alert",
                    caption: kind == .peek ? "When you plug in"
                        : (kind == .compact ? "When AirPods connect" : "Power and accessory alerts are off")) {
            IslandStage(metrics: metrics, kind: kind, height: 76, scale: 1.3, fits: .peek) {
                switch kind {
                case .compact: AccessoryCompactView(activity: airPods, height: metrics.capsuleHeight, paused: !animates)
                case .peek: PeekView(activity: Self.charging, model: model)
                default: Color.clear
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .previewClock(every: 3) {
            guard powerAlerts, accessories else { return }
            withAnimation(IslandMotion.spring(from: showsCharging ? .peek : .compact,
                                              to: showsCharging ? .compact : .peek).animation) { showsCharging.toggle() }
        }
        .onChange(of: maxColor) {
            withAnimation(IslandMotion.contentIn.animation) { showsCharging = false }
        }
    }

    private var airPods: LiveActivity {
        Demo.activity(.accessory, .compact, title: "AirPods Max", subtitle: "80%", symbol: "headphones",
                      tint: AccessoryAnnouncement.ringTintHex(level: 80), progress: 0.8,
                      video: AccessoryVideoFrames.video(productID: "0x201F", name: "AirPods Max", maxColor: maxColor))
    }

    private static let charging = Demo.activity(.charging, .peek, title: "Charging", subtitle: "80%", symbol: "bolt.fill",
                                                tint: "#34C759")
}
