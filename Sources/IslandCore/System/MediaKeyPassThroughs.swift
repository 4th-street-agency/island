import Foundation

/// The volume and brightness keys the tap passed to macOS because the pointer was on a display without a top island
/// (Isaac 2026-11-11: Island shows its HUD only when the display under the pointer has a top island). macOS draws its
/// own overlay for those keys, so for about a second Island's volume listener and brightness poll do not show the
/// change again on another display's island (review of feat/rail-polish, 2026-11-11). Brightness is kept per
/// display: the key acts on the display under the pointer. Changes from Control Center or other apps still show.
public struct MediaKeyPassThroughs: Equatable, Sendable {
    /// How long after a passed key a change still counts as its doing, as `BrightnessPoll.keyWindow`.
    public static let window: TimeInterval = 1

    private var volume: Date?
    private var brightness: [UInt32: Date] = [:]

    public init() {}

    /// A key down (or a held repeat) the tap passed through, with the display under the pointer. Key ups record
    /// nothing: the press is already counted.
    public mutating func record(_ event: MediaKeyEvent, display: UInt32, at time: Date) {
        guard event.isDown else { return }
        if event.key.isVolume { volume = time } else { brightness[display] = time }
    }

    public func suppressesVolume(at now: Date) -> Bool {
        Self.within(volume, now)
    }

    public func suppressesBrightness(on display: UInt32, at now: Date) -> Bool {
        Self.within(brightness[display], now)
    }

    private static func within(_ passed: Date?, _ now: Date) -> Bool {
        guard let passed else { return false }
        let elapsed = now.timeIntervalSince(passed)
        return elapsed >= 0 && elapsed <= window
    }
}
