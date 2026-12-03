import AVFoundation
import IslandCore
import SwiftUI

/// Decodes an accessory spin (macOS's own banner loop, or one of Island's renders) into frames once, off the main
/// thread, so the island can play it as plain SwiftUI images (an AVPlayerLayer would be an embedded AppKit view that
/// re-snaps after springs). Frames are cropped to the art's bounds over the whole loop and sized for the capsule, so
/// the art fills the capsule's height and memory stays small (a 60 fps banner is 360 frames).
@MainActor
final class AccessoryVideoFrames: ObservableObject {
    static let shared = AccessoryVideoFrames()

    struct Loaded {
        let name: String
        let pixelHeight: Int
        let frames: [CGImage]
        let duration: Double
        /// Width over height of the cropped art.
        let aspect: CGFloat
    }

    @Published private(set) var loaded: Loaded?
    private var loading: String?

    /// The best video for a device (`AccessoryVideo.sources`): macOS's banner loop as an absolute path when this Mac
    /// has one, else the first of Island's renders in the app bundle, else nil (then the SF Symbol shows).
    nonisolated static func video(productID: String?, name: String, maxColor: String, banners: Bool = true) -> String? {
        let files = FileManager.default
        let contents: (String) -> [String]? = { folder in
            banners ? try? files.contentsOfDirectory(atPath: "\(SystemBanner.resources)/\(folder)") : nil
        }
        for source in AccessoryVideo.sources(productID: productID, name: name, maxColor: maxColor, bannerContents: contents) {
            switch source {
            case let .systemBanner(path): if files.isReadableFile(atPath: path) { return path }
            case let .render(render): if url(for: render) != nil { return render }
            }
        }
        return nil
    }

    /// The first of a render name's candidates (`AccessoryVideo.candidates`) in the app bundle, else nil.
    nonisolated static func available(_ name: String?) -> String? {
        guard let name else { return nil }
        return AccessoryVideo.candidates(for: name).first { url(for: $0) != nil }
    }

    /// A system banner's absolute path, or a render's file in the bundle.
    nonisolated static func url(for name: String) -> URL? {
        if name.hasPrefix("/") { return FileManager.default.isReadableFile(atPath: name) ? URL(fileURLWithPath: name) : nil }
        return Bundle.main.url(forResource: name, withExtension: "mp4", subdirectory: AccessoryVideo.folder)
    }

    /// Pixels for art shown `height` points tall: Retina, so twice.
    nonisolated static func pixelHeight(for height: CGFloat) -> Int { max(16, Int((height * 2).rounded(.up))) }

    func load(_ name: String, pixelHeight: Int) {
        let key = "\(name)@\(pixelHeight)"
        guard loaded.map({ "\($0.name)@\($0.pixelHeight)" }) != key, loading != key, let url = Self.url(for: name) else { return }
        loading = key
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Self.decode(url, pixelHeight: pixelHeight)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard self.loading == key else { return }
                    self.loading = nil
                    // Keep only the latest video; a banner at capsule size is about 12 MB of frames.
                    if let result {
                        self.loaded = Loaded(name: name, pixelHeight: pixelHeight, frames: result.frames,
                                             duration: result.duration, aspect: result.aspect)
                    }
                }
            }
        }
    }

    /// Two passes: the first finds the art's bounds over the whole loop (non-transparent pixels in a banner, which
    /// is premultiplied HEVC with alpha; non-black ones in a render, which is opaque on black), the second crops
    /// every frame to them and scales it to `pixelHeight`, keeping premultiplied alpha.
    nonisolated private static func decode(_ url: URL, pixelHeight: Int) -> (frames: [CGImage], duration: Double, aspect: CGFloat)? {
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first else { return nil }
        let hasAlpha = (track.formatDescriptions as? [CMFormatDescription] ?? []).contains {
            (CMFormatDescriptionGetExtension($0, extensionKey: "ContainsAlphaChannel" as CFString) as? Bool) == true
        }
        var low = (x: Int.max, y: Int.max), high = (x: -1, y: -1)
        guard readFrames(asset, track, { buffer in
            let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
            let row = CVPixelBufferGetBytesPerRow(buffer)
            let base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
            for y in 0..<height {
                for x in 0..<width {
                    let o = y * row + x * 4
                    let visible = hasAlpha ? base[o + 3] > 8 : max(base[o], base[o + 1], base[o + 2]) > 12
                    guard visible else { continue }
                    low = (min(low.x, x), min(low.y, y)); high = (max(high.x, x), max(high.y, y))
                }
            }
        }), high.x >= low.x, high.y >= low.y else { return nil }
        let crop = CGRect(x: low.x, y: low.y, width: high.x - low.x + 1, height: high.y - low.y + 1)
        let aspect = crop.width / crop.height
        let outHeight = pixelHeight, outWidth = max(1, Int((CGFloat(pixelHeight) * aspect).rounded()))
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        var frames: [CGImage] = []
        _ = readFrames(asset, track) { buffer in
            guard let source = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: CVPixelBufferGetWidth(buffer),
                                         height: CVPixelBufferGetHeight(buffer), bitsPerComponent: 8,
                                         bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space, bitmapInfo: info)?
                    .makeImage()?.cropping(to: crop),
                  let out = CGContext(data: nil, width: outWidth, height: outHeight, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: info) else { return }
            out.interpolationQuality = .high
            out.draw(source, in: CGRect(x: 0, y: 0, width: outWidth, height: outHeight))
            // The codec can leave a colour a touch above its alpha, which would glow as a light fringe on black.
            if let data = out.data {
                let p = data.assumingMemoryBound(to: UInt8.self)
                for y in 0..<outHeight {
                    for x in 0..<outWidth {
                        let o = y * out.bytesPerRow + x * 4
                        let a = p[o + 3]
                        p[o] = min(p[o], a); p[o + 1] = min(p[o + 1], a); p[o + 2] = min(p[o + 2], a)
                    }
                }
            }
            if let image = out.makeImage() { frames.append(image) }
        }
        guard !frames.isEmpty else { return nil }
        return (frames, CMTimeGetSeconds(asset.duration), aspect)
    }

    /// Hands every decoded frame, locked, as 32-bit BGRA (premultiplied when the video has alpha) to `body`.
    nonisolated private static func readFrames(_ asset: AVURLAsset, _ track: AVAssetTrack,
                                               _ body: (CVPixelBuffer) -> Void) -> Bool {
        guard let reader = try? AVAssetReader(asset: asset) else { return false }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(output)
        guard reader.startReading() else { return false }
        while let sample = output.copyNextSampleBuffer() {
            guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            body(buffer)
            CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
        }
        return reader.status == .completed
    }
}

/// Plays the decoded spin on a loop while it is on screen, the art `height` tall and as wide as it needs; shows the
/// symbol until the frames are ready.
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
            if let loaded = frames.loaded, loaded.name == name, loaded.duration > 0, !loaded.frames.isEmpty {
                TimelineView(.animation(paused: paused)) { context in
                    // A paused preview keeps the time it paused at while `start` can move later, so the elapsed time
                    // can be negative; `FrameLoop` keeps the index in range (2026-12-03, it was -3).
                    let index = FrameLoop.index(elapsed: context.date.timeIntervalSince(start),
                                                duration: loaded.duration, count: loaded.frames.count) ?? 0
                    Image(decorative: loaded.frames[index], scale: CGFloat(loaded.pixelHeight) / height)
                        .resizable()
                        .interpolation(.high)
                }
                .frame(width: height * loaded.aspect, height: height)
            } else {
                // Isaac 2026-10-01: never a placeholder symbol; the space waits and the model fades in.
                Color.clear.frame(width: height * 1.4, height: height)
            }
        }
        .animation(.easeOut(duration: 0.2), value: frames.loaded?.name == name)
        // By name, not on appear: the same capsule can switch devices (one activity id), keeping this view.
        .task(id: "\(name)@\(height)") { start = Date(); frames.load(name, pixelHeight: AccessoryVideoFrames.pixelHeight(for: height)) }
    }
}
