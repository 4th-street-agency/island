import Foundation

/// The Trackpad page's settings, clamped into their ranges.
public struct TrackpadOptions: Equatable, Sendable {
    public var volume: Bool
    public var brightness: Bool
    public var tapPlayPause: Bool
    public var tapMute: Bool
    /// Transitional: unused, removed in D2.
    public var sensitivity: Double
    public var edgeWidth: Double
    /// How firm a press arms a gesture.
    public var firmness: TrackpadFirmness
    /// Gestures wait for a press of `firmness`. Always on in the app (no PrefKey); off keeps the ungated recognizer.
    public var forceGate: Bool

    public static let sensitivityRange: ClosedRange<Double> = 0.5...2.0
    public static let edgeWidthRange: ClosedRange<Double> = 0.05...0.15

    public static let defaults = TrackpadOptions(volume: true, brightness: true, tapPlayPause: false, tapMute: false,
                                                 sensitivity: 1.0, edgeWidth: 0.08, firmness: .deep, forceGate: true)

    public init(volume: Bool, brightness: Bool, tapPlayPause: Bool, tapMute: Bool, sensitivity: Double = 1.0, edgeWidth: Double,
                firmness: TrackpadFirmness = .deep, forceGate: Bool = true) {
        self.volume = volume
        self.brightness = brightness
        self.tapPlayPause = tapPlayPause
        self.tapMute = tapMute
        self.sensitivity = Self.clamp(sensitivity, Self.sensitivityRange, fallback: 1.0)
        self.edgeWidth = Self.clamp(edgeWidth, Self.edgeWidthRange, fallback: 0.08)
        self.firmness = firmness
        self.forceGate = forceGate
    }

    /// True when any edge or corner is on.
    public var anyEnabled: Bool { volume || brightness || tapPlayPause || tapMute }

    private static func clamp(_ value: Double, _ range: ClosedRange<Double>, fallback: Double) -> Double {
        guard !value.isNaN else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}
