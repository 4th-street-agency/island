import SwiftUI
import IslandCore

/// The welcome page's live island: a small menu bar with the real island shape, metrics, springs and content views,
/// stepping through idle, Now Playing, a notification and the panel opening, then round again. Drawn floating (no
/// notch) at a fixed scale, inside its own frame, so it never touches the real island.
struct MiniIsland: View {
    enum Demo: CaseIterable {
        case idle, nowPlaying, notification, panel

        var kind: IslandShapeKind {
            switch self {
            case .idle: return .idle
            case .nowPlaying: return .compact
            case .notification: return .peek
            case .panel: return .expanded
            }
        }

        /// How long each state holds before the next.
        var hold: Double {
            switch self {
            case .idle: return 1.4
            case .nowPlaying: return 2.2
            case .notification: return 2.4
            case .panel: return 3.0
            }
        }
    }

    let demo: Demo
    /// False for snapshots: holds `demo` still.
    let animates: Bool

    @State private var shown: Demo

    init(demo: Demo = .idle, animates: Bool = true) {
        self.demo = demo
        self.animates = animates
        _shown = State(initialValue: demo)
    }
    private let metrics = IslandMetrics(menuBarHeight: 30)
    /// The stage is the canvas's top 600 x 240 pt, drawn at this scale.
    static let scale: CGFloat = 0.74
    static let stage = CGSize(width: 600, height: 240)

    var body: some View {
        let size = metrics.size(for: shown.kind)
        let corners = metrics.corners(for: shown.kind)
        let shape = IslandShape(top: corners.top, bottom: corners.bottom, topFlare: corners.topFlare)
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(hex: "#2B2F3A") ?? .gray, Color(hex: "#15171C") ?? .black],
                           startPoint: .top, endPoint: .bottom)
            menuBar
            ZStack(alignment: .top) {
                shape
                    .fill(Color.black)
                    .shadow(color: .black.opacity(shown == .panel ? 0.4 : 0), radius: 20, y: 10)
                    .frame(width: size.width, height: size.height)
                ZStack(alignment: .top) {
                    Color.clear
                    content
                        .frame(width: size.width, height: size.height, alignment: .top)
                        .id(shown)
                        .transition(.islandContent(height: min(size.height, 44)))
                }
                .frame(width: Self.stage.width, height: Self.stage.height - metrics.topInset)
                .clipShape(IslandCutout(size: size, corners: corners))
            }
            .padding(.top, metrics.topInset)
        }
        .frame(width: Self.stage.width, height: Self.stage.height, alignment: .top)
        .environment(\.colorScheme, .dark)
        .scaleEffect(Self.scale, anchor: .topLeading)
        .frame(width: Self.stage.width * Self.scale, height: Self.stage.height * Self.scale, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))
        .task {
            guard animates else { return }
            var current = demo
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(current.hold))
                guard !Task.isCancelled else { return }
                let next = Demo.allCases[(Demo.allCases.firstIndex(of: current)! + 1) % Demo.allCases.count]
                withAnimation(IslandMotion.spring(from: current.kind, to: next.kind).animation) { shown = next }
                current = next
            }
        }
        .accessibilityElement()
        .accessibilityLabel("A small island showing music, a notification and the open panel")
    }

    private var menuBar: some View {
        HStack(spacing: 14) {
            Image(systemName: "apple.logo").font(.system(size: 13, weight: .medium))
            Text("Finder").font(.system(size: 13, weight: .semibold))
            Text("File").font(.system(size: 13))
            Spacer()
            Image(systemName: "wifi").font(.system(size: 12, weight: .medium))
            Text("9:41").font(.system(size: 13, weight: .medium)).monospacedDigit()
        }
        .foregroundStyle(.white.opacity(0.85))
        .padding(.horizontal, 16)
        .frame(height: metrics.menuBarHeight)
        .background(Color.white.opacity(0.07))
    }

    @ViewBuilder
    private var content: some View {
        let height = metrics.capsuleHeight
        switch shown {
        case .idle:
            Color.clear
        case .nowPlaying:
            // The real compact Now Playing pieces: concentric artwork on the left, the waveform on the right.
            NotchEars(leading: metrics.capsuleArtwork.leading) {
                CapsuleArtwork(image: Self.artwork, tile: metrics.capsuleArtwork, height: height)
            } right: {
                Waveform(isPlaying: animates, tint: .islandPink, maxHeight: height * 0.5)
                    .padding(.trailing, 7)
            }
            .frame(height: height)
        case .notification:
            // As PeekView lays out a floating pill: tinted symbol, title, then the subtitle in 60% white.
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: height * 0.5, weight: .semibold))
                    .foregroundStyle(Color.islandPink)
                    .frame(width: height - 7, height: height - 7)
                Text("Claude needs you").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text("Approve a command").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 3.5)
            .padding(.trailing, 10)
            .frame(height: height)
        case .panel:
            MiniPanelContent()
        }
    }

    /// A warm gradient stands in for album art.
    static let artwork: NSImage = {
        let size = NSSize(width: 96, height: 96)
        return NSImage(size: size, flipped: false) { rect in
            let gradient = NSGradient(colors: [NSColor(red: 1.0, green: 0.62, blue: 0.25, alpha: 1),
                                               NSColor(red: 0.93, green: 0.27, blue: 0.47, alpha: 1),
                                               NSColor(red: 0.38, green: 0.2, blue: 0.62, alpha: 1)])
            gradient?.draw(in: rect, angle: -60)
            return true
        }
    }()
}

/// The open panel as the small islands draw it (the tour and the Settings Island preview): the header's tab and
/// control icons, and a Now Playing card with stand-in artwork.
struct MiniPanelContent: View {
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(PanelTab.tabBarCases, id: \.self) { tab in
                    Image(systemName: tab.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(tab == .media ? .white : .white.opacity(0.45))
                        .frame(width: 30, height: 22)
                        .background(Capsule().fill(.white.opacity(tab == .media ? 0.14 : 0)))
                }
                Spacer()
                HeaderIcon(symbol: IslandSymbols.keepAwake(on: false))
                HeaderIcon(symbol: "timer")
                HeaderIcon(symbol: IslandSymbols.screenBreak)
                HeaderIcon(symbol: "gearshape")
            }
            HStack(spacing: 12) {
                ArtworkView(image: MiniIsland.artwork, size: 96, corner: 14)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Golden hour").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    Text("Island Radio").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                    Spacer(minLength: 0)
                    Capsule().fill(.white.opacity(0.2)).frame(height: 4)
                        .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 90, height: 4) }
                    HStack(spacing: 22) {
                        Image(systemName: "backward.fill")
                        Image(systemName: "pause.fill").font(.system(size: 18))
                        Image(systemName: "forward.fill")
                    }
                    .font(.system(size: 14))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: IslandMetrics.panelBottomRadius - IslandMetrics.panelInset,
                                         style: .continuous).fill(.white.opacity(0.07)))
        }
        .padding(.horizontal, IslandMetrics.panelInset)
        .padding(.top, 10)
        .padding(.bottom, IslandMetrics.panelInset)
    }
}
