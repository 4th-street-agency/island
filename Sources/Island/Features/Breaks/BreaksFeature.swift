import AppKit
import CoreAudio
import CoreGraphics
import IslandCore

/// Screen breaks (spec 5.1): senses input, meetings and full screen apps once a second, drives `BreakScheduler`,
/// and shows the pre-break countdown and the break peeks in the island. The break screen (Task 2) and the Breaks
/// page (Task 3) read `scheduler` and `onBreak` and call the actions below.
@MainActor
final class BreaksFeature: ObservableObject, IslandFeature {
    static let countdownID = "break.countdown"
    static let peekID = "break.peek"
    static let tintHex = "#FF9F0A"

    @Published private(set) var scheduler = BreakScheduler(now: Date())
    /// The break in progress, for the break screen.
    @Published private(set) var onBreak: (kind: BreakKind, endsAt: Date)?
    @Published private(set) var isEnabled = true
    /// Set by `AppModel`: whether the frontmost app fills a screen (from `FullScreenWatcher`).
    var frontmostIsFullScreen: () -> Bool = { false }

    private let hub: ActivityHub
    private var pauseForMeetings = true
    private var pauseForFullScreen = true
    private var shownCountdown: String?

    init(hub: ActivityHub) {
        self.hub = hub
        hub.everySecond { [weak self] now in self?.tick(now) }
    }

    func syncWithPrefs() {
        pauseForMeetings = Prefs.bool(.breaksSmartPauseMeetings)
        pauseForFullScreen = Prefs.bool(.breaksSmartPauseFullScreen)
        let settings = Self.storedSettings()
        let enabled = Prefs.bool(.breaksEnabled)
        if enabled != isEnabled {
            isEnabled = enabled
            // Off drops any break in progress; on starts counting afresh.
            reset(settings: settings)
        } else if settings != scheduler.settings {
            scheduler.settings = settings
        }
    }

    // MARK: Actions (break screen and Breaks page)

    var canSkip: Bool { scheduler.canSkip(now: Date()) }
    /// nil is unlimited.
    var snoozesLeft: Int? { scheduler.snoozesLeft }

    /// `duration` overrides the break's length (the debug route's `seconds`).
    func startNow(duration: TimeInterval? = nil) { act { $0.startNow(now: $1, duration: duration) } }

    func skip() { act { $0.skip(now: $1) } }

    /// A snooze of `seconds`. False when today's snoozes are used up.
    @discardableResult
    func postpone(_ seconds: TimeInterval) -> Bool {
        var refused = false
        act { scheduler, now in
            guard let events = scheduler.postpone(seconds, now: now) else { refused = true; return [] }
            return events
        }
        return !refused
    }

    func pause(for seconds: TimeInterval) {
        act { $0.pause(until: $1.addingTimeInterval(seconds), now: $1); return [] }
    }

    func pauseUntilTomorrow() {
        act { scheduler, now in
            let calendar = Calendar.current
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
                ?? now.addingTimeInterval(86_400)
            scheduler.pause(until: tomorrow, now: now)
            return []
        }
    }

    func resume() { act { $0.resume(now: $1); return [] } }

    // MARK: Debug (`island://debug?breaks=...`)

    /// Sets focus so the countdown starts in about 3 s. Focus only counts while someone uses the Mac, so it is
    /// topped up after the 3 s as well: the demo works with nobody at the keyboard.
    func debugSoon() {
        let countdownFocus = scheduler.focusSeconds + scheduler.focusUntilBreak - scheduler.settings.countdownLead
        scheduler.setFocus(max(0, countdownFocus - 3))
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.scheduler.phase == .focusing else { return }
                self.scheduler.setFocus(max(self.scheduler.focusSeconds, countdownFocus))
            }
        }
    }

    func debugEnd() { act { $0.endBreak(now: $1) } }

    func debugReset() { reset(settings: scheduler.settings) }

    // MARK: Private

    private func reset(settings: BreakSettings) {
        scheduler = BreakScheduler(settings: settings, now: Date())
        hub.send(.remove(id: Self.countdownID))
        hub.send(.remove(id: Self.peekID))
        shownCountdown = nil
        syncOnBreak()
    }

    private func act(_ body: (inout BreakScheduler, Date) -> [BreakEvent]) {
        let now = Date()
        var next = scheduler
        let events = body(&next, now)
        scheduler = next
        handle(events, now: now)
    }

    private func tick(_ now: Date) {
        guard isEnabled else { return }
        let input = BreakInput(secondsSinceInput: InputSensing.secondsSinceInput(),
                               secondsSinceTyping: InputSensing.secondsSinceTyping(),
                               pausedReason: smartPause())
        var next = scheduler
        let events = next.tick(now: now, input: input)
        if next != scheduler { scheduler = next }
        handle(events, now: now)
    }

    private func smartPause() -> BreakPauseReason {
        if pauseForMeetings && InputSensing.microphoneInUse() { return .meeting }
        if pauseForFullScreen && frontmostIsFullScreen() { return .fullScreen }
        return .none
    }

    private func handle(_ events: [BreakEvent], now: Date) {
        for event in events {
            switch event {
            case .countdownStarted:
                break
            case .breakStarted:
                if Prefs.bool(.breaksSoundStart) { NSSound(named: "Glass")?.play() }
            case .breakEnded(let taken):
                guard taken else { break }
                if Prefs.bool(.breaksSoundEnd) { NSSound(named: "Hero")?.play() }
                peek("Break done", for: 2.5, now: now)
            case .overtime(let minutes):
                guard Prefs.bool(.breaksOvertimeNudge) else { break }
                peek("\(minutes) \(minutes == 1 ? "minute" : "minutes") without a break", for: 4, now: now)
            }
        }
        syncOnBreak()
        publishCountdown(now)
    }

    private func peek(_ title: String, for seconds: TimeInterval, now: Date) {
        hub.send(.upsert(LiveActivity(id: Self.peekID, kind: .screenBreak, presentation: .peek, startedAt: now,
                                      expiresAt: now.addingTimeInterval(seconds), title: title,
                                      symbol: "eye", tintHex: Self.tintHex, priority: 70)))
    }

    private func syncOnBreak() {
        var current: (kind: BreakKind, endsAt: Date)?
        if case .onBreak(let kind, let endsAt) = scheduler.phase { current = (kind, endsAt) }
        if current?.kind != onBreak?.kind || current?.endsAt != onBreak?.endsAt { onBreak = current }
    }

    /// The compact "Break in N" capsule while the countdown runs (and "Break soon" while a due break waits for
    /// typing to stop). Sent only when its text changes.
    private func publishCountdown(_ now: Date) {
        let text: String?
        let startedAt: Date
        switch scheduler.phase {
        case .countdown(let until):
            text = "Break in \(max(0, Int(until.timeIntervalSince(now).rounded(.up))))"
            startedAt = until.addingTimeInterval(-scheduler.settings.countdownLead)
        case .waitingForTyping(let since):
            text = "Break soon"
            startedAt = since
        default:
            text = nil
            startedAt = now
        }
        guard text != shownCountdown else { return }
        shownCountdown = text
        guard let text else {
            hub.send(.remove(id: Self.countdownID))
            return
        }
        hub.send(.upsert(LiveActivity(id: Self.countdownID, kind: .screenBreak, presentation: .compact,
                                      startedAt: startedAt, subtitle: text, symbol: "eye", tintHex: Self.tintHex)))
    }

    private static func storedSettings() -> BreakSettings {
        let snoozes = Prefs.int(.breaksSnoozesPerDay)
        return BreakSettings(
            interval: max(60, Prefs.double(.breaksInterval)),
            shortDuration: max(5, Prefs.double(.breaksShortDuration)),
            longBreaksEnabled: Prefs.bool(.breaksLongEnabled),
            longEvery: max(2, Prefs.int(.breaksLongEvery)),
            longDuration: max(5, Prefs.double(.breaksLongDuration)),
            enforcement: BreakEnforcement(rawValue: Prefs.string(.breaksEnforcement)) ?? .balanced,
            snoozesPerDay: snoozes > 0 ? snoozes : nil,
            countdownLead: max(0, Prefs.double(.breaksCountdownLead)),
            idleStop: max(10, Prefs.double(.breaksIdleStop)),
            waitForTyping: Prefs.bool(.breaksWaitForTyping),
            typingQuiet: max(0, Prefs.double(.breaksTypingQuiet)),
            typingMaxWait: max(0, Prefs.double(.breaksTypingMaxWait)),
            smartPauseCooldown: max(0, Prefs.double(.breaksSmartPauseCooldown)))
    }
}

/// What the Mac knows about the person at it, without any permission prompt.
enum InputSensing {
    /// `kCGAnyInputEventType`.
    private static let anyInput = CGEventType(rawValue: ~0) ?? .mouseMoved

    static func secondsSinceInput() -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    /// Since the last key press or drag.
    static func secondsSinceTyping() -> TimeInterval {
        min(CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown),
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDragged))
    }

    /// True while any app records from the default input device: calls and meetings.
    static func microphoneInUse() -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != 0 else { return false }
        address.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        var running = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running) == noErr && running != 0
    }
}
