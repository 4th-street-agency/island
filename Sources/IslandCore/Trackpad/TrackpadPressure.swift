import Foundation

/// Raw MultitouchSupport pressure levels (the Float at offset 52 of a touch record) for the force gate.
///
/// These are estimates from one probe session on Isaac's built in trackpad (family 111) and need calibration on
/// hardware, including a Magic Trackpad. The probe read a resting or light touch at 42 to 91, ordinary presses
/// (the first level click) at 207 to 487 and a hard press at 714. Deep is meant to sit at the force click layer,
/// above an ordinary first level click and below a hard press.
public enum TrackpadPressure {
    public static let light = 150.0
    public static let firm = 300.0
    public static let deep = 500.0
    /// Under this an armed contact counts as lifting. Fixed and below the resting floor (42), so only a lift disarms.
    public static let releaseFloor = 30.0
}

/// How firm a press arms the gate, the Trackpad page's Press firmness setting.
public enum TrackpadFirmness: String, CaseIterable, Sendable {
    case light, firm, deep

    public static let prefDefault = TrackpadFirmness.deep

    /// The stored pref value, or Deep when it is missing or unknown.
    public init(pref: String) {
        self = TrackpadFirmness(rawValue: pref) ?? .prefDefault
    }

    /// The raw MT pressure a candidate must reach to arm.
    public var armThreshold: Double {
        switch self {
        case .light: TrackpadPressure.light
        case .firm: TrackpadPressure.firm
        case .deep: TrackpadPressure.deep
        }
    }

    public var title: String {
        switch self {
        case .light: "Light"
        case .firm: "Firm"
        case .deep: "Deep"
        }
    }
}
