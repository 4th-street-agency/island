import AppKit
import IOKit.pwr_mgt
import IslandCore

@MainActor
final class UtilitiesFeature: ObservableObject, IslandFeature {
    @Published private(set) var keepAwakeOn = false
    @Published private(set) var keepAwakeUntil: Date?
    @Published private(set) var timer: CountdownTimer?

    private let hub: ActivityHub
    private var assertion: IOPMAssertionID = 0
    private var keepAwakeSince = Date()

    init(hub: ActivityHub) {
        self.hub = hub
        hub.everySecond { [weak self] now in self?.tick(now) }
    }

    func syncWithPrefs() {}

    func keepAwake(_ duration: KeepAwakeDuration) {
        stopKeepAwake()
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "Island keep awake" as CFString, &id)
        guard result == kIOReturnSuccess else { return }
        assertion = id
        keepAwakeOn = true
        keepAwakeSince = Date()
        keepAwakeUntil = duration.seconds.map { Date().addingTimeInterval($0) }
        publish(Date())
    }

    func stopKeepAwake() {
        if keepAwakeOn { IOPMAssertionRelease(assertion) }
        keepAwakeOn = false
        keepAwakeUntil = nil
        hub.send(.remove(id: "keepAwake"))
    }

    func startTimer(minutes: Int) {
        timer = CountdownTimer(startedAt: Date(), duration: TimeInterval(minutes * 60))
        publish(Date())
    }

    func cancelTimer() {
        timer = nil
        hub.send(.remove(id: "timer"))
    }

    private func tick(_ now: Date) {
        if let until = keepAwakeUntil, now >= until { stopKeepAwake() }
        if let timer, timer.isFinished(at: now) {
            let minutes = Int(timer.duration / 60)
            cancelTimer()
            NSSound(named: "Glass")?.play()
            hub.send(.upsert(LiveActivity(id: "timer.done", kind: .timer, presentation: .peek, startedAt: now,
                                          expiresAt: now.addingTimeInterval(5), title: "Time's up",
                                          subtitle: "\(minutes) minute timer", symbol: "timer",
                                          tintHex: "#FF9F0A", priority: 70)))
        }
        publish(now)
    }

    private func publish(_ now: Date) {
        if let timer {
            hub.send(.upsert(LiveActivity(id: "timer", kind: .timer, presentation: .compact, startedAt: timer.startedAt,
                                          subtitle: ClockText.format(timer.remaining(at: now).rounded(.up)),
                                          symbol: "timer", tintHex: "#FF9F0A")))
        }
        if keepAwakeOn {
            hub.send(.upsert(LiveActivity(id: "keepAwake", kind: .keepAwake, presentation: .compact,
                                          startedAt: keepAwakeSince,
                                          subtitle: keepAwakeUntil.map { ClockText.format($0.timeIntervalSince(now)) } ?? "On",
                                          symbol: "cup.and.saucer.fill", tintHex: "#FFD60A")))
        }
    }
}
