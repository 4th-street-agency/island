import Foundation
import IOKit.ps
import IslandCore

@MainActor
final class PowerFeature: IslandFeature {
    private let hub: ActivityHub
    private var source: CFRunLoopSource?
    private var lowPowerObserver: NSObjectProtocol?
    private var last: PowerSnapshot?

    init(hub: ActivityHub) {
        self.hub = hub
    }

    func syncWithPrefs() {
        let enabled = Prefs.on(.powerAlerts, .power)
        if enabled, source == nil { start() } else if !enabled, source != nil { stop() }
    }

    private func start() {
        last = Self.snapshot()
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let loopSource = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let feature = Unmanaged<PowerFeature>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { feature.check() }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), loopSource, .defaultMode)
        source = loopSource
        lowPowerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
    }

    private func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode) }
        source = nil
        if let lowPowerObserver { NotificationCenter.default.removeObserver(lowPowerObserver) }
        lowPowerObserver = nil
    }

    private func check() {
        let current = Self.snapshot()
        for event in PowerEventDetector.events(from: last, to: current, lowThreshold: Prefs.int(.lowBatteryThreshold)) {
            if case .pluggedInNotCharging(let percent) = event {
                confirmNotCharging(percent)
            } else {
                announce(event)
            }
        }
        last = current
    }

    /// The charging flag can lag the moment the cable goes in, so wait a moment before saying it is not charging.
    private func confirmNotCharging(_ percent: Int?) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.source != nil else { return }
                let now = Self.snapshot()
                guard now.onAC else { return }
                self.announce(now.charging ? .pluggedIn(now.percent ?? percent) : .pluggedInNotCharging(now.percent ?? percent))
            }
        }
    }

    private func announce(_ event: PowerEvent) {
        let content: (title: String, subtitle: String?, symbol: String, tint: String) = switch event {
        case .pluggedIn(let percent): ("Charging", percent.map { "\($0)%" }, "bolt.fill", "#34C759")
        case .unplugged(let percent): ("On battery", percent.map { "\($0)%" }, "battery.75percent", "#FFFFFF")
        case .pluggedInNotCharging(let percent): ("Plugged in, not charging", percent.map { "\($0)%" }, "powerplug.fill", "#FFFFFF")
        case .lowBattery(let percent): ("Low battery", "\(percent)%", "battery.25percent", "#FF453A")
        case .criticalBattery(let percent): ("Battery almost empty", "\(percent)%", "battery.0percent", "#FF453A")
        case .fullyCharged: ("Fully charged", "100%", "battery.100percent.bolt", "#34C759")
        case .lowPowerModeOn: ("Low Power Mode", "On", "leaf.fill", "#FFD60A")
        }
        let now = Date()
        hub.send(.upsert(LiveActivity(id: "power", kind: .charging, presentation: .peek, startedAt: now,
                                      expiresAt: now.addingTimeInterval(3), title: content.title,
                                      subtitle: content.subtitle, symbol: content.symbol, tintHex: content.tint)))
    }

    static func snapshot() -> PowerSnapshot {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return PowerSnapshot(hasBattery: false, onAC: true, charging: false, percent: nil, lowPowerMode: lowPower)
        }
        let providing = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        let onAC = providing == kIOPSACPowerValue
        let sources = (IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]) ?? []
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            let current = description[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maximum = description[kIOPSMaxCapacityKey] as? Int ?? 100
            let charging = description[kIOPSIsChargingKey] as? Bool ?? false
            let percent = maximum > 0 ? Int((Double(current) / Double(maximum) * 100).rounded()) : nil
            return PowerSnapshot(hasBattery: true, onAC: onAC, charging: charging, percent: percent, lowPowerMode: lowPower)
        }
        return PowerSnapshot(hasBattery: false, onAC: onAC, charging: false, percent: nil, lowPowerMode: lowPower)
    }
}
