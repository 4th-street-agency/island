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
        let enabled = Prefs.bool(.mediaEnabled)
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

    func send(_ command: MediaCommand) {
        bridge?.send(command)
    }

    func bringSourceAppForward() {
        sourceApp?.activate()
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
