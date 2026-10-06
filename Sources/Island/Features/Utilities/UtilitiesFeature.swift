import AppKit
import IOKit.pwr_mgt
import IslandCore

@MainActor
final class UtilitiesFeature: ObservableObject, IslandFeature {
    @Published private(set) var keepAwakeOn = false
    @Published private(set) var keepAwakeUntil: Date?
    @Published private(set) var timer: CountdownTimer?
    /// The length the Timer tab has selected, remembered across launches (`timer.defaultMinutes`).
    @Published private(set) var defaultMinutes = 25

    private let hub: ActivityHub
    private var assertion: IOPMAssertionID = 0
    private var keepAwakeSince = Date()
    private var pendingSave: DispatchWorkItem?

    init(hub: ActivityHub) {
        self.hub = hub
        hub.everySecond { [weak self] now in self?.tick(now) }
    }

    /// Also runs on every prefs change, so this is where the remembered length is read (the prefs defaults are
    /// registered after the model is built).
    func syncWithPrefs() {
        // Switched off in Settings > General > Features: no timer and no keep awake.
        if !FeatureSwitch.timer.isOn {
            if timer != nil { cancelTimer() }
            if keepAwakeOn { stopKeepAwake() }
        }
        // A pick still waiting to be saved is newer than what the prefs hold.
        guard pendingSave == nil else { return }
        let stored = Self.storedDefaultMinutes()
        if stored != defaultMinutes { defaultMinutes = stored }
    }

    func keepAwake(_ duration: KeepAwakeDuration) {
        stopKeepAwake()
        guard FeatureSwitch.timer.isOn else { return }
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

    var isTimerPaused: Bool { timer?.isPaused ?? false }

    /// The pick on the Timer tab's ruler and presets. Clamped to 1...60. It shows at once but is written to the
    /// prefs 0.35 s after the last change (or by `startTimer`), not on every minute crossed.
    func setDefaultMinutes(_ minutes: Int) {
        let clamped = min(TimerDial.minutes.upperBound, max(TimerDial.minutes.lowerBound, minutes))
        guard clamped != defaultMinutes else { return }
        defaultMinutes = clamped
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.saveDefaultMinutes() } }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func saveDefaultMinutes() {
        pendingSave?.cancel()
        pendingSave = nil
        Prefs.set(defaultMinutes, .timerDefaultMinutes)
    }

    func startTimer(minutes: Int) {
        if pendingSave != nil { saveDefaultMinutes() }
        guard FeatureSwitch.timer.isOn else { return }
        timer = CountdownTimer(startedAt: Date(), duration: TimeInterval(minutes * 60))
        publish(Date())
    }

    func pauseTimer() {
        guard timer != nil else { return }
        timer?.pause(at: Date())
        publish(Date())
    }

    func resumeTimer() {
        guard timer != nil else { return }
        timer?.resume(at: Date())
        publish(Date())
    }

    func extendTimer(minutes: Int) {
        guard timer != nil else { return }
        timer?.extend(by: TimeInterval(minutes * 60))
        publish(Date())
    }

    func cancelTimer() {
        timer = nil
        hub.send(.remove(id: "timer"))
    }

    private static func storedDefaultMinutes() -> Int {
        min(TimerDial.minutes.upperBound, max(TimerDial.minutes.lowerBound, Prefs.int(.timerDefaultMinutes)))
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
                                          symbol: "timer", tintHex: "#FF9F0A",
                                          // Time elapsed, for the ring when the timer is the island's child circle.
                                          progress: timer.progress(at: now))))
        }
        if keepAwakeOn {
            hub.send(.upsert(LiveActivity(id: "keepAwake", kind: .keepAwake, presentation: .compact,
                                          startedAt: keepAwakeSince,
                                          subtitle: keepAwakeUntil.map { ClockText.format($0.timeIntervalSince(now)) } ?? "On",
                                          symbol: IslandSymbols.keepAwake(on: true), tintHex: "#FFD60A")))
        }
    }
}
