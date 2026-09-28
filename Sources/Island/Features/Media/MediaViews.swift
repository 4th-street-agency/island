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

struct MediaCompactView: View {
    @ObservedObject var media: MediaFeature
    let height: CGFloat

    var body: some View {
        HStack {
            ArtworkView(image: media.artwork, size: height - 7, corner: 5)
            Spacer()
            Waveform(isPlaying: media.nowPlaying?.isPlaying ?? false, tint: media.tint, maxHeight: height * 0.5)
                .padding(.trailing, 7)
        }
        .padding(.leading, 3.5)
        .frame(maxHeight: .infinity)
    }
}

struct MediaPage: View {
    @ObservedObject var media: MediaFeature

    var body: some View {
        if let state = media.nowPlaying {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    ArtworkView(image: media.artwork, size: 64, corner: 12)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.title)
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        Text(state.artist.isEmpty ? state.album : state.artist)
                            .font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 10) {
                        if let app = media.sourceApp, let icon = app.icon {
                            Button { media.bringSourceAppForward() } label: {
                                Image(nsImage: icon).resizable().frame(width: 18, height: 18)
                            }
                            .buttonStyle(PressScaleStyle())
                            .help("Open \(app.localizedName ?? "app")")
                        }
                        Waveform(isPlaying: state.isPlaying, tint: media.tint, maxHeight: 16)
                    }
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    ScrubBar(nowPlaying: state, now: context.date, tint: media.tint) { media.send(.seek($0)) }
                }
                HStack(spacing: 34) {
                    ControlButton(symbol: "backward.fill", size: 16) { media.send(.previous) }
                    ControlButton(symbol: state.isPlaying ? "pause.fill" : "play.fill", size: 22) { media.send(.togglePlayPause) }
                    ControlButton(symbol: "forward.fill", size: 16) { media.send(.next) }
                }
            }
        } else {
            EmptyPanelState(symbol: "music.note", title: "Nothing playing",
                            detail: "Play something in Music, Spotify or a browser and it shows up here.")
        }
    }
}

struct ScrubBar: View {
    let nowPlaying: NowPlaying
    let now: Date
    let tint: Color
    let onSeek: (TimeInterval) -> Void
    @State private var dragFraction: Double?

    var body: some View {
        let duration = nowPlaying.duration ?? 0
        let fraction = dragFraction ?? (nowPlaying.progress(at: now) ?? 0)
        HStack(spacing: 8) {
            Text(nowPlaying.duration == nil ? "Live" : ClockText.format(duration * fraction))
                .modifier(TimeLabel())
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.18))
                    Capsule().fill(tint).frame(width: max(4, geometry.size.width * fraction))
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
                Text("-" + ClockText.format(duration - duration * fraction)).modifier(TimeLabel())
            }
        }
    }
}

struct TimeLabel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.55))
            .frame(minWidth: 34)
    }
}

struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 28)
                .contentShape(Rectangle())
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
