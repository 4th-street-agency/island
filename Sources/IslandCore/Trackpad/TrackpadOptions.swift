import Foundation

/// A window layout a multi finger double force press lays out: the finger count picks it.
public enum TrackpadWindowLayout: Int, CaseIterable, Sendable {
    case two = 2, three = 3, four = 4

    public var fingers: Int { rawValue }

    public init?(fingers: Int) { self.init(rawValue: fingers) }
}

/// The Trackpad page's settings, clamped into their ranges.
public struct TrackpadOptions: Equatable, Sendable {
    public var volume: Bool
    public var brightness: Bool
    public var tapPlayPause: Bool
    public var tapMute: Bool
    public var sensitivity: Double
    public var edgeWidth: Double
    /// How firm a press arms a gesture.
    public var firmness: TrackpadFirmness
    /// Gestures wait for a press of `firmness`. Always on in the app (no PrefKey); off keeps the ungated recognizer.
    public var forceGate: Bool
    /// Each window layout (two, three or four fingers) behind its own toggle, off by default.
    public var layoutTwo: Bool
    public var layoutThree: Bool
    public var layoutFour: Bool

    public static let sensitivityRange: ClosedRange<Double> = 0.5...2.0
    public static let edgeWidthRange: ClosedRange<Double> = 0.05...0.15

    public static let defaults = TrackpadOptions(volume: true, brightness: true, tapPlayPause: false, tapMute: false,
                                                 sensitivity: 1.0, edgeWidth: 0.08, firmness: .deep, forceGate: true)

    public init(volume: Bool, brightness: Bool, tapPlayPause: Bool, tapMute: Bool, sensitivity: Double, edgeWidth: Double,
                firmness: TrackpadFirmness = .deep, forceGate: Bool = true,
                layoutTwo: Bool = false, layoutThree: Bool = false, layoutFour: Bool = false) {
        self.volume = volume
        self.brightness = brightness
        self.tapPlayPause = tapPlayPause
        self.tapMute = tapMute
        self.sensitivity = Self.clamp(sensitivity, Self.sensitivityRange, fallback: 1.0)
        self.edgeWidth = Self.clamp(edgeWidth, Self.edgeWidthRange, fallback: 0.08)
        self.firmness = firmness
        self.forceGate = forceGate
        self.layoutTwo = layoutTwo
        self.layoutThree = layoutThree
        self.layoutFour = layoutFour
    }

    /// True when any edge, corner or window layout is on.
    public var anyEnabled: Bool { volume || brightness || tapPlayPause || tapMute || layoutTwo || layoutThree || layoutFour }

    public func layoutEnabled(_ layout: TrackpadWindowLayout) -> Bool {
        switch layout {
        case .two: layoutTwo
        case .three: layoutThree
        case .four: layoutFour
        }
    }

    /// The most fingers any enabled layout needs; nil when no layout is on.
    public var largestLayoutFingers: Int? {
        TrackpadWindowLayout.allCases.filter(layoutEnabled).map(\.fingers).max()
    }

    private static func clamp(_ value: Double, _ range: ClosedRange<Double>, fallback: Double) -> Double {
        guard !value.isNaN else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}
