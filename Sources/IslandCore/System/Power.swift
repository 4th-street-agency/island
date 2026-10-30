import Foundation

public struct PowerSnapshot: Equatable, Sendable {
    public var hasBattery: Bool
    public var onAC: Bool
    public var charging: Bool
    public var percent: Int?
    public var lowPowerMode: Bool

    public init(hasBattery: Bool, onAC: Bool, charging: Bool, percent: Int?, lowPowerMode: Bool) {
        self.hasBattery = hasBattery
        self.onAC = onAC
        self.charging = charging
        self.percent = percent
        self.lowPowerMode = lowPowerMode
    }
}

public enum PowerEvent: Equatable, Sendable {
    case pluggedIn(Int?)
    case unplugged(Int?)
    /// Plugged in but not charging, for example a charge limit holding at 80%.
    case pluggedInNotCharging(Int?)
    case lowBattery(Int)
    /// A last warning at `PowerEventDetector.criticalPercent`.
    case criticalBattery(Int)
    case fullyCharged
    case lowPowerModeOn
}

public enum PowerEventDetector {
    public static let criticalPercent = 10

    public static func events(from old: PowerSnapshot?, to new: PowerSnapshot, lowThreshold: Int) -> [PowerEvent] {
        guard let old else { return [] }
        var events: [PowerEvent] = []
        if new.hasBattery {
            if !old.onAC && new.onAC {
                events.append(new.charging ? .pluggedIn(new.percent) : .pluggedInNotCharging(new.percent))
            }
            if old.onAC && !new.onAC { events.append(.unplugged(new.percent)) }
            if let now = new.percent, let before = old.percent {
                if !new.onAC, before > lowThreshold, now <= lowThreshold { events.append(.lowBattery(now)) }
                if !new.onAC, lowThreshold > criticalPercent, before > criticalPercent, now <= criticalPercent {
                    events.append(.criticalBattery(now))
                }
                if new.onAC, before < 100, now >= 100 { events.append(.fullyCharged) }
            }
        }
        if !old.lowPowerMode && new.lowPowerMode { events.append(.lowPowerModeOn) }
        return events
    }
}
