import AppKit
import SwiftUI
import IslandCore

@MainActor
final class MediaFeature: ObservableObject, IslandFeature {
    @Published private(set) var nowPlaying: NowPlaying?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var tint: Color = .white
    @Published private(set) var sourceApp: NSRunningApplication?

    private let hub: ActivityHub
    private var bridge: MediaBridgeProcess?
    private var trackKey: String?
    private var pausedSince: Date?
    private var shownSince = Date()

    init(hub: ActivityHub) {
        self.hub = hub
        hub.everySecond { [weak self] now in self?.publish(now: now) }
    }

    func syncWithPrefs() {
        let enabled = Prefs.on(.mediaEnabled, .nowPlaying)
        if enabled, bridge == nil {
            let bridge = MediaBridgeProcess { [weak self] message in self?.receive(message) }
            self.bridge = bridge
            bridge.start()
        } else if !enabled, let bridge {
            bridge.stop()
            self.bridge = nil
            clear()
        }
    }

    /// False when Now Playing is off (no bridge) or its bridge could not take the command.
    @discardableResult
    func send(_ command: MediaCommand) -> Bool {
        bridge?.send(command) ?? false
    }

    func bringSourceAppForward() {
        guard let app = sourceApp, app.activate() else { return }
        KeyboardHandBack.now()
    }

    /// The artwork for the capsule and the child circle: the real track's, else the demo's.
    var capsuleArtwork: NSImage? { nowPlaying == nil ? (demo?.artwork ?? artwork) : artwork }
    var capsuleIsPlaying: Bool { nowPlaying?.isPlaying ?? (demo != nil) }

    /// Debug only (`island://debug?demo=media`): a made-up track for checking the playing layout without
    /// starting real playback. It lives in its own field, is shown only while nothing real is playing, never
    /// reaches the bridge, and expires after 20 s like the other demos. The debug route also adds a "demo.media"
    /// capsule activity, which draws this artwork while nothing real plays (`capsuleArtwork`).
    struct Demo {
        let nowPlaying: NowPlaying
        let artwork: NSImage
    }

    @Published private(set) var demo: Demo?
    private var demoExpiry: DispatchWorkItem?

    func showDemo() {
        let side: CGFloat = 144
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSGradient(colors: [NSColor(red: 0.98, green: 0.62, blue: 0.35, alpha: 1),
                                NSColor(red: 0.55, green: 0.2, blue: 0.7, alpha: 1)])?.draw(in: rect, angle: 270)
            return true
        }
        demo = Demo(nowPlaying: NowPlaying(title: "Afterglow", artist: "Sunset Grid", album: "Night Drive", duration: 214,
                                           elapsed: 71, timestamp: Date(), playbackRate: 1, isPlaying: true,
                                           processID: nil, artwork: nil),
                    artwork: image)
        demoExpiry?.cancel()
        let expiry = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.clearDemo() } }
        demoExpiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: expiry)
    }

    func clearDemo() {
        demoExpiry?.cancel()
        demoExpiry = nil
        demo = nil
    }

    private func receive(_ message: NowPlayingMessage) {
        guard case .state(let state) = message, state.hasContent else {
            clear()
            return
        }
        let key = "\(state.title)|\(state.artist)"
        let isNewTrack = key != trackKey
        let hadTrack = trackKey != nil
        if isNewTrack {
            if nowPlaying == nil { shownSince = Date() }
            artwork = nil
            tint = .white
        }
        if let data = state.artwork, isNewTrack || artwork == nil, let image = NSImage(data: data) {
            artwork = image
            tint = ArtworkTint.color(for: image)
        }
        if let pid = state.processID, pid > 0 {
            sourceApp = NSRunningApplication(processIdentifier: pid)
        }
        pausedSince = state.isPlaying ? nil : (pausedSince ?? Date())
        trackKey = key
        nowPlaying = state
        publish(now: Date())

        if isNewTrack, hadTrack, state.isPlaying, Prefs.bool(.mediaPeekOnChange) {
            let now = Date()
            hub.send(.upsert(LiveActivity(
                id: "media.peek", kind: .nowPlaying, presentation: .peek, startedAt: now,
                expiresAt: now.addingTimeInterval(2.5), title: state.title,
                subtitle: state.artist.isEmpty ? state.album : state.artist, priority: 70)))
        }
    }

    /// Compact while playing, and for 30 s after a pause.
    private func publish(now: Date) {
        guard nowPlaying != nil else { return }
        if let pausedSince, now.timeIntervalSince(pausedSince) > 30 {
            hub.send(.remove(id: "media"))
            return
        }
        hub.send(.upsert(LiveActivity(id: "media", kind: .nowPlaying, presentation: .compact, startedAt: shownSince)))
    }

    private func clear() {
        nowPlaying = nil
        artwork = nil
        tint = .white
        trackKey = nil
        pausedSince = nil
        sourceApp = nil
        hub.send(.remove(id: "media"))
        hub.send(.remove(id: "media.peek"))
    }
}

/// Average color of the artwork, adjusted so it reads on black.
enum ArtworkTint {
    static func color(for image: NSImage) -> Color {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return .white }
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return .white }
        var red = 0.0, green = 0.0, blue = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            red += Double(pixels[index])
            green += Double(pixels[index + 1])
            blue += Double(pixels[index + 2])
        }
        let scale = Double(side * side) * 255
        let tint = TintMath.legibleTint(red: red / scale, green: green / scale, blue: blue / scale)
        return Color(hue: tint.hue, saturation: tint.saturation, brightness: tint.brightness)
    }
}
