import Foundation

/// What macOS's own volume or brightness bezel shows for a level: the image and how many of its 16 chiclets are lit
/// (OSD.framework's `OSDManager`, investigation of 2026-12-13 on macOS 27.2.1).
public struct NativeOSDBezel: Equatable, Sendable {
    /// OSD.framework image ids, as MonitorControl uses them (not visually verified).
    public enum Image: Int64, Sendable {
        case brightness = 1
        case volume = 3
        case muted = 4
    }

    public static let totalChiclets: UInt32 = 16

    public let image: Image
    public let filledChiclets: UInt32

    public init(image: Image, filledChiclets: UInt32) {
        self.image = image
        self.filledChiclets = filledChiclets
    }

    /// Muted shows the muted image with no chiclets lit.
    public static func volume(level: Double, muted: Bool) -> NativeOSDBezel {
        muted ? NativeOSDBezel(image: .muted, filledChiclets: 0) : NativeOSDBezel(image: .volume, filledChiclets: filled(level))
    }

    public static func brightness(level: Double) -> NativeOSDBezel {
        NativeOSDBezel(image: .brightness, filledChiclets: filled(level))
    }

    /// The level in 16ths, rounded, clamped to 0...16; a level that is not finite lights none.
    private static func filled(_ level: Double) -> UInt32 {
        guard level.isFinite else { return 0 }
        return UInt32((min(max(level, 0), 1) * Double(totalChiclets)).rounded())
    }
}
