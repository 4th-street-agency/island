import AVFoundation
import IslandCore
import SwiftUI

/// Decodes a bundled accessory spin video into frames once, off the main thread, so the island can play it as
/// plain SwiftUI images (an AVPlayerLayer would be an embedded AppKit view that re-snaps after springs).
@MainActor
final class AccessoryVideoFrames: ObservableObject {
    static let shared = AccessoryVideoFrames()
    @Published private(set) var loaded: (name: String, frames: [CGImage], duration: Double)?
    private var loading: String?

    /// The first of the name's candidates (`AccessoryVideo.candidates`) whose render is in the app bundle, else nil
    /// (then the SF Symbol shows).
    nonisolated static func available(_ name: String?) -> String? {
        guard let name else { return nil }
        return AccessoryVideo.candidates(for: name).first { url(for: $0) != nil }
    }

    nonisolated static func url(for name: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "mp4", subdirectory: AccessoryVideo.folder)
    }

    func load(_ name: String) {
        guard loaded?.name != name, loading != name, let url = Self.url(for: name) else { return }
        loading = name
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Self.decode(url)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard self.loading == name else { return }
                    self.loading = nil
                    // Keep only the latest video; one is about 13 MB of frames.
                    if let result { self.loaded = (name, result.frames, result.duration) }
                }
            }
        }
    }

    nonisolated private static func decode(_ url: URL) -> (frames: [CGImage], duration: Double)? {
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first,
              let reader = try? AVAssetReader(asset: asset) else { return nil }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(output)
        guard reader.startReading() else { return nil }
        var frames: [CGImage] = []
        let context = CIContext()
        while let sample = output.copyNextSampleBuffer() {
            guard let buffer = CMSampleBufferGetImageBuffer(sample),
                  let image = context.createCGImage(CIImage(cvPixelBuffer: buffer),
                                                    from: CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(buffer),
                                                                 height: CVPixelBufferGetHeight(buffer))) else { continue }
            frames.append(image)
        }
        guard !frames.isEmpty else { return nil }
        return (frames, CMTimeGetSeconds(asset.duration))
    }
}

/// Plays the decoded spin on a loop while it is on screen; shows the symbol until the frames are ready.
struct AccessoryVideoView: View {
    let name: String
    let fallbackSymbol: String
    let height: CGFloat
    /// Settings previews hold the spin on its current frame while their page is not on screen.
    var paused = false
    @ObservedObject private var frames = AccessoryVideoFrames.shared
    @State private var start = Date()

    var body: some View {
        Group {
            if let loaded = frames.loaded, loaded.name == name, loaded.duration > 0 {
                TimelineView(.animation(paused: paused)) { context in
                    let elapsed = context.date.timeIntervalSince(start).truncatingRemainder(dividingBy: loaded.duration)
                    let index = min(loaded.frames.count - 1, Int(elapsed / loaded.duration * Double(loaded.frames.count)))
                    Image(decorative: loaded.frames[index], scale: 2)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                }
            } else {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: height * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .onAppear { start = Date(); frames.load(name) }
    }
}
