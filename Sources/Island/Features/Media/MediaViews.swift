import SwiftUI
import IslandCore

struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let corner: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.45, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

struct Waveform: View {
    let isPlaying: Bool
    let tint: Color
    let maxHeight: CGFloat
    var bars = 4

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: !isPlaying)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<bars, id: \.self) { bar in
                    Capsule()
                        .fill(tint)
                        .frame(width: 2.5, height: isPlaying ? maxHeight * WaveformLevels.level(bar: bar, time: time) : 3)
                }
            }
            .frame(height: maxHeight)
        }
    }
}

/// The Now Playing artwork at a capsule's leading end, placed and rounded by `IslandMetrics.capsuleArtwork`.
struct CapsuleArtwork: View {
    let image: NSImage?
    let tile: IslandMetrics.ArtworkTile
    let height: CGFloat

    var body: some View {
        ArtworkView(image: image, size: tile.size, corner: tile.radius)
            .padding(.top, tile.top)
            .frame(height: height, alignment: .top)
    }
}

struct MediaCompactView: View {
    @ObservedObject var media: MediaFeature
    let height: CGFloat
    let tile: IslandMetrics.ArtworkTile

    var body: some View {
        // Artwork in the left ear, waveform in the right one in notch style. The artwork nests concentrically in the
        // island's leading corner (IslandMetrics.capsuleArtwork).
        NotchEars(leading: tile.leading) {
            CapsuleArtwork(image: media.capsuleArtwork, tile: tile, height: height)
        } right: {
            Waveform(isPlaying: media.capsuleIsPlaying, tint: media.tint, maxHeight: height * 0.5)
                .padding(.trailing, 7)
        }
        .frame(maxHeight: .infinity)
    }
}

/// Two cards side by side: the media card on the left (about 46%), the glance card on the right.
struct MediaPage: View {
    @ObservedObject var media: MediaFeature
    @ObservedObject var utilities: UtilitiesFeature
    @ObservedObject var calendar: CalendarFeature
    @ObservedObject var stats: SystemStatsSampler

    var body: some View {
        GeometryReader { proxy in
            let player = Group {
                if let state = media.nowPlaying {
                    PlayingCard(media: media, state: state, artwork: media.artwork, isLive: true)
                } else if let demo = media.demo {
                    PlayingCard(media: media, state: demo.nowPlaying, artwork: demo.artwork, isLive: false)
                } else {
                    EmptyMediaCard()
                }
            }
            if proxy.size.width < Self.singleColumnBelow {
                // The edge rail's card is 300 wide (2026-11-10): the player above the utilities, not 46/54 side by side.
                let usable = proxy.size.height - 10
                VStack(spacing: 10) {
                    player
                        .frame(width: proxy.size.width, height: usable * 0.5)
                        .modifier(CardBackground())
                    GlanceCard(utilities: utilities, calendar: calendar, stats: stats)
                        .frame(width: proxy.size.width, height: usable * 0.5)
                        .modifier(CardBackground())
                }
            } else {
                let usable = proxy.size.width - 10
                HStack(spacing: 10) {
                    player
                        .frame(width: usable * 0.46, height: proxy.size.height)
                        .modifier(CardBackground())
                    GlanceCard(utilities: utilities, calendar: calendar, stats: stats)
                        .frame(width: usable * 0.54, height: proxy.size.height)
                        .modifier(CardBackground())
                }
            }
        }
    }

    /// Narrower than this the page stacks into one column.
    static let singleColumnBelow: CGFloat = 340
}

struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        // Concentric with the panel's 32 pt bottom corners at its 16 pt inset.
        content.background(RoundedRectangle(cornerRadius: IslandMetrics.panelCardRadius, style: .continuous)
            .fill(.white.opacity(0.06)))
    }
}

struct PlayingCard: View {
    @ObservedObject var media: MediaFeature
    let state: NowPlaying
    let artwork: NSImage?
    /// False for the debug demo track: its controls do nothing, so they never reach real playback.
    let isLive: Bool

    private func send(_ command: MediaCommand) {
        if isLive { media.send(command) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                Button { if isLive { media.bringSourceAppForward() } } label: {
                    ArtworkView(image: artwork, size: 72, corner: 12)
                }
                .buttonStyle(PressScaleStyle())
                .help(media.sourceApp?.localizedName.map { "Open \($0)" } ?? "Open the app")
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.title)
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text(state.artist.isEmpty ? state.album : state.artist)
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                    HStack(spacing: 8) {
                        RoundButton(symbol: "backward.fill", diameter: 30, glyph: 12) { send(.previous) }
                        RoundButton(symbol: state.isPlaying ? "pause.fill" : "play.fill", diameter: 36, glyph: 15) {
                            send(.togglePlayPause)
                        }
                        RoundButton(symbol: "forward.fill", diameter: 30, glyph: 12) { send(.next) }
                    }
                    .padding(.top, 4)
                }
                Spacer(minLength: 0)
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                ScrubBar(nowPlaying: state, now: context.date) { send(.seek($0)) }
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity)
    }
}

/// Nothing playing: a short prompt and launchers for the Apple media apps that are installed.
struct EmptyMediaCard: View {
    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 2) {
                Text("Nothing playing")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                Text("Start one, or play anything in a browser.")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            HStack(spacing: 22) {
                ForEach(MediaLauncher.installed) { launcher in
                    Button { launcher.open() } label: {
                        VStack(spacing: 4) {
                            Image(nsImage: launcher.icon).resizable().frame(width: 40, height: 40)
                            Text(launcher.name)
                                .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    .buttonStyle(PressScaleStyle())
                    .help("Open \(launcher.name)")
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct MediaLauncher: Identifiable {
    let name: String
    let url: URL
    let icon: NSImage
    var id: String { name }

    /// Music, Podcasts and TV, minus any that is not installed. Looked up once per launch.
    static let installed: [MediaLauncher] = [
        ("Music", "com.apple.Music"), ("Podcasts", "com.apple.podcasts"), ("TV", "com.apple.TV"),
    ].compactMap { name, bundleID in
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return MediaLauncher(name: name, url: url, icon: NSWorkspace.shared.icon(forFile: url.path))
    }

    @MainActor func open() {
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        KeyboardHandBack.now()
    }
}

struct ScrubBar: View {
    let nowPlaying: NowPlaying
    let now: Date
    let onSeek: (TimeInterval) -> Void
    @State private var dragFraction: Double?

    var body: some View {
        let duration = nowPlaying.duration ?? 0
        let fraction = dragFraction ?? (nowPlaying.progress(at: now) ?? 0)
        HStack(spacing: 8) {
            TimeLabel(text: nowPlaying.duration == nil ? "Live" : ClockText.format(duration * fraction),
                      widest: ClockText.widestSample(for: duration), alignment: .leading)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.18))
                    Capsule().fill(.white).frame(width: max(4, geometry.size.width * fraction))
                }
                .frame(height: dragFraction == nil ? 4 : 6)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard duration > 0, geometry.size.width > 0 else { return }
                        dragFraction = min(1, max(0, value.location.x / geometry.size.width))
                    }
                    .onEnded { _ in
                        if let dragFraction { onSeek(dragFraction * duration) }
                        dragFraction = nil
                    })
            }
            .frame(height: 12)
            .animation(IslandMotion.hoverOut.animation, value: dragFraction == nil)
            if nowPlaying.duration != nil {
                TimeLabel(text: ClockText.format(duration), widest: ClockText.widestSample(for: duration), alignment: .trailing)
            }
        }
    }
}

/// A time readout sized to the widest string this track can show, so the scrubber never shifts as digits change.
struct TimeLabel: View {
    let text: String
    let widest: String
    var alignment: Alignment = .leading

    var body: some View {
        ZStack(alignment: alignment) {
            Text(widest).hidden()
            Text(text)
        }
        .font(.system(size: 10, weight: .medium).monospacedDigit())
        .foregroundStyle(.white.opacity(0.55))
        .lineLimit(1)
        .fixedSize()
    }
}

/// A round transport button: white 10% fill, a glyph, the shared press style.
struct RoundButton: View {
    let symbol: String
    let diameter: CGFloat
    let glyph: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: glyph, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: diameter, height: diameter)
                .background(Circle().fill(.white.opacity(0.1)))
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(IslandMotion.pressRelease.animation, value: configuration.isPressed)
    }
}
