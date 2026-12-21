import AppKit
import CoreAudio
import CoreGraphics
import CoreMediaIO
import IslandCore

/// Screen breaks (spec 5.1): senses input, meetings and full screen apps once a second, drives `BreakScheduler`,
/// and shows the pre-break countdown and the break peeks in the island. The break screen (Task 2) and the Breaks
/// page (Task 3) read `scheduler` and `onBreak` and call the actions below.
@MainActor
final class BreaksFeature: ObservableObject, IslandFeature {
    static let countdownID = "break.countdown"
    static let peekID = "break.peek"
    /// The live activity: minutes to the next break while focusing, at a low priority (between keep awake and Now
    /// Playing), so beside anything else ongoing it becomes the island's child circle.
    static let liveID = "break.next"
    static let livePriority = 35
    static let tintHex = "#FF9F0A"

    /// Views are told about a change only when something they show changes (see `Display`), not every tick.
    private(set) var scheduler = BreakScheduler(now: Date()) {
        willSet { if Display(newValue) != Display(scheduler) { objectWillChange.send() } }
        didSet { saveStateIfChanged() }
    }
    /// The break in progress, for the break screen.
    @Published private(set) var onBreak: (kind: BreakKind, endsAt: Date)?
    @Published private(set) var isEnabled = true
    /// Set by `AppModel`: whether the frontmost app fills a screen (from `FullScreenWatcher`).
    var frontmostIsFullScreen: () -> Bool = { false }
    /// Set by `AppModel`: a calendar meeting with a join link in progress (`EventPicker.callInProgress`).
    var calendarCallInProgress: () -> Bool = { false }
    /// Island is counting down to or making a screen recording: breaks hold (2026-10-26).
    var screenRecording: () -> Bool = { false }
    /// Set by `AppModel`: whether real media is playing, and how to pause or play it.
    var mediaIsPlaying: () -> Bool = { false }
    var sendMedia: (MediaCommand) -> Void = { _ in }

    private let hub: ActivityHub
    private let microphone = MicrophoneMonitor()
    private let camera = CameraMonitor()
    /// The microphone and camera side of the call pause, held through a muted call (stress test 2026-10-30).
    private var callHold = CallHold()
    /// What `callHold` said on the last tick.
    private var callHeld = false
    /// The app on the call that holds the count, for "Paused · Zoom" in the island and on the Breaks page. nil when
    /// not known (the camera alone, a calendar meeting).
    @Published private(set) var callApp: String?
    private var callAppCache: (pid: Int32, name: String?)?
    private var mediaPause = BreakMediaPause()
    /// The break muffle (2026-10-09). Wired to breaks in Task 4; the debug route drives it directly.
    let muffler = AudioMuffler()
    /// The seconds to a break beside the pointer during the countdown (`breaks.pointerCountdown`).
    private let pointerCountdown = PointerCountdown()
    private var pauseForMeetings = true
    private var pauseForCalendar = true
    /// Apps that never count as a call (`NotCallApps`), from Settings.
    private var notCallApps: Set<String> = []
    private var pauseForFullScreen = false
    private var shownCountdown: String?
    private var showLive = true
    private var shownLive: LiveSnapshot?
    /// Fixed while the live activity shows, so a tie with another activity never flips on a text change.
    private var liveSince = Date()
    /// Debug only: the live activity is held back until then (`island://debug?breaks=live`).
    private var liveHiddenUntil: Date?
    private var restored = false
    /// Background, photo source and album as last synced: a change prepares the next photo.
    private var photoPrefs: [String]?
    private var sleepObservers: [NSObjectProtocol] = []
    private static let screenLocked = Notification.Name("com.apple.screenIsLocked")
    private static let screenUnlocked = Notification.Name("com.apple.screenIsUnlocked")

    init(hub: ActivityHub) {
        self.hub = hub
        hub.everySecond { [weak self] now in self?.tick(now) }
        muffler.onFailed = { [weak self] in self?.pauseInstead() }
        muffler.nowPlayingIsPlaying = { [weak self] in self?.mediaIsPlaying() ?? false }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            sleepObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.act { $0.sleep(now: $1); return [] } }
            })
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            sleepObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.act { $0.wake(now: $1) } }
            })
        }
        // A locked screen is time away too, like a sleeping one (Isaac 2026-10-02).
        let distributed = DistributedNotificationCenter.default()
        sleepObservers.append(distributed.addObserver(forName: Self.screenLocked, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.act { $0.sleep(now: $1); return [] } }
        })
        sleepObservers.append(distributed.addObserver(forName: Self.screenUnlocked, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.act { $0.wake(now: $1) } }
        })
        // A call app coming forward during a break: offer Answer call (stress test 2026-10-30).
        sleepObservers.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil,
                                                 queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let name = CallApps.knownName(bundleID: app?.bundleIdentifier)
            MainActor.assumeIsolated { if let name { self?.offerAnswer(name) } }
        })
    }

    func syncWithPrefs() {
        pauseForMeetings = Prefs.bool(.breaksSmartPauseMeetings)
        pauseForFullScreen = Prefs.bool(.breaksSmartPauseFullScreen)
        pauseForCalendar = Prefs.bool(.breaksSmartPauseCalendar)
        notCallApps = NotCallApps.parse(Prefs.string(.breaksNotCallApps))
        showLive = Prefs.bool(.breaksLiveActivity)
        syncPhotos()
        let settings = Self.storedSettings()
        let enabled = Prefs.on(.breaksEnabled, .breaks)
        if !restored {
            // The first sync runs after the prefs defaults are registered, so this is where saved state is read.
            restored = true
            isEnabled = enabled
            reset(settings: settings, keepToday: true)
        } else if enabled != isEnabled {
            isEnabled = enabled
            // Off drops any break in progress; on starts counting afresh. Today's counts stay.
            reset(settings: settings, keepToday: true)
        } else if settings != scheduler.settings {
            scheduler.updateSettings(settings)
        }
        if isEnabled && pauseForMeetings {
            microphone.start()
            camera.start()
        } else {
            microphone.stop()
            camera.stop()
            callHold = CallHold()
            callHeld = false
        }
        publishLive(Date())
    }

    // MARK: Actions (break screen and Breaks page)

    var canSkip: Bool { scheduler.canSkip(now: Date()) }
    /// nil is unlimited.
    var snoozesLeft: Int? { scheduler.snoozesLeft }

    /// `duration` overrides the break's length (the debug route's `seconds`).
    func startNow(duration: TimeInterval? = nil, practice: Bool = false) {
        act { $0.startNow(now: $1, duration: duration, practice: practice) }
    }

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
            scheduler.pause(until: BreakScheduler.morningAfter(now, calendar: .autoupdatingCurrent), now: now)
            return []
        }
    }

    func resume() { act { $0.resume(now: $1); return [] } }

    /// A call app ringing during a break (it started playing, or came forward): the break screen's Answer call.
    @Published private(set) var incomingCall: String?
    /// The call apps playing when the break began; one that starts after is a ring.
    private var callAppsAtBreakStart: Set<String> = []

    /// Answer call: ends the break, not as a skip, in any enforcement, holds the call pause as if the microphone had
    /// been used, and brings the call app forward.
    func answerCall() {
        let name = incomingCall
        let now = Date()
        callHold.answered(now: now)
        if pauseForMeetings { callHeld = true }
        act { $0.answerCall(now: $1) }
        NSWorkspace.shared.runningApplications
            .first { $0.activationPolicy == .regular && CallApps.knownName(bundleID: $0.bundleIdentifier) == name }?
            .activate()
    }

    private func offerAnswer(_ name: String) {
        guard scheduler.isOnBreak, incomingCall == nil else { return }
        incomingCall = name
    }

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

    /// Hides the live activity for 1.5 s and shows it again, so it merges into the island and splits back out (the
    /// child split demo while something else ongoing plays). False when it is not showing.
    func debugReplayLive() -> Bool {
        guard shownLive != nil else { return false }
        liveHiddenUntil = Date().addingTimeInterval(1.5)
        publishLive(Date())
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated {
                self?.liveHiddenUntil = nil
                self?.publishLive(Date())
            }
        }
        return true
    }

    /// Acts as if the last input was the idle pause time ago, so the idle pause starts on the next tick. Input
    /// after this call ends it, as real input ends a real idle; `holdFor` ignores input for that long first.
    func debugIdle(holdFor seconds: TimeInterval? = nil) {
        let now = Date()
        debugIdleSince = now.addingTimeInterval(-scheduler.settings.idlePause)
        debugIdleHeldUntil = seconds.map { now.addingTimeInterval($0) }
    }

    /// Acts as if a call is on for `seconds`, through the same smart pause as a real one.
    func debugCall(for seconds: TimeInterval) {
        debugCallUntil = Date().addingTimeInterval(seconds)
    }

    private var debugCallUntil: Date?

    /// Set by `debugIdle`.
    private var debugIdleSince: Date?
    private var debugIdleHeldUntil: Date?

    /// The music choice (`breaks.music`), or what the old pause switch carries over to.
    private var musicSetting: BreakMusic {
        BreakMusic.setting(stored: Prefs.string(.breaksMusic),
                           legacyPauseMedia: UserDefaults.standard.object(forKey: PrefKey.breaksPauseMedia.rawValue) as? Bool)
    }

    /// The muffle could not run: this break pauses the Now Playing app instead, as before.
    private func pauseInstead() {
        if let command = mediaPause.breakStarted(isPlaying: mediaIsPlaying(), enabled: true,
                                                 device: AudioMuffler.defaultOutputDevice()) {
            sendMedia(command)
        }
    }

    /// What the break paused, at its end: played now, held for the next input, or kept paused (`BreakMediaPause`).
    private func resumeMedia(onCall: Bool, now: Date) {
        if let command = mediaPause.breakEnded(onCall: onCall, now: now, secondsSinceInput: InputSensing.secondsSinceInput(),
                                               device: AudioMuffler.defaultOutputDevice()) {
            sendMedia(command)
        }
    }

    /// Muffles for `seconds` without a break, going under and coming up as a break would. False when nothing is
    /// playing to muffle (or the tap could not be made).
    @discardableResult
    func debugMuffle(for seconds: TimeInterval) -> Bool {
        guard muffler.goUnder() else { return false }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            MainActor.assumeIsolated { self?.muffler.comeUp() }
        }
        return true
    }

    /// Settings' Test the muffle (stress test 2026-10-30): the first muffle brings up the macOS prompt for system
    /// audio, which under a break screen could not be answered, so this lets it come up outside one. Muffles what is
    /// playing for 5 s through the debug path; false when nothing is playing. Never during a break.
    func testMuffle() -> Bool {
        guard !scheduler.isOnBreak else { return false }
        if muffler.isActive { return true }
        return debugMuffle(for: BreakMusicPolicy.muffleTestSeconds)
    }

    /// Starts over completely, today's counts included.
    func debugReset() { reset(settings: scheduler.settings, keepToday: false) }

    // MARK: Private

    private func reset(settings: BreakSettings, keepToday: Bool) {
        let now = Date()
        // Breaks turned off mid-break: what the break paused plays again, and a muffle comes up.
        resumeMedia(onCall: false, now: now)
        muffler.comeUp()
        var fresh = BreakScheduler(settings: settings, now: now)
        if keepToday { restoreSavedState(into: &fresh, now: now) }
        scheduler = fresh
        hub.send(.remove(id: Self.countdownID))
        hub.send(.remove(id: Self.peekID))
        shownCountdown = nil
        syncOnBreak()
        publishCountdown(now)
        publishLive(now)
        saveProgress(now: now)
    }

    private func act(_ body: (inout BreakScheduler, Date) -> [BreakEvent]) {
        guard isEnabled else { return }
        let now = Date()
        var next = scheduler
        let events = body(&next, now)
        if next != scheduler { scheduler = next }
        handle(events, now: now)
    }

    private func tick(_ now: Date) {
        guard isEnabled else { return }
        var sinceInput = InputSensing.secondsSinceInput()
        if let since = debugIdleSince {
            // Real input after `debugIdle` (the call itself is input-free) ends the pretend idle.
            let lastInput = now.addingTimeInterval(-sinceInput)
            let held = debugIdleHeldUntil.map { now < $0 } ?? false
            if held {
                sinceInput = now.timeIntervalSince(since)
            } else if lastInput > max(since.addingTimeInterval(scheduler.settings.idlePause), debugIdleHeldUntil ?? .distantPast) {
                debugIdleSince = nil
                debugIdleHeldUntil = nil
            } else {
                sinceInput = max(sinceInput, now.timeIntervalSince(since))
            }
        }
        if pauseForMeetings {
            // A process without its own bundle ID goes by its app's, so the list can match it.
            let processes = microphone.processes.map { process in
                var process = process
                if process.bundleID == nil {
                    process.bundleID = NSRunningApplication(processIdentifier: process.pid)?.bundleIdentifier
                }
                return process
            }
            callHeld = callHold.update(now: now, processes: processes, camera: camera.isInUse,
                                       excluding: ProcessInfo.processInfo.processIdentifier, notCalls: notCallApps)
        }
        let app = callHeld ? recorderName() : nil
        if app != callApp { callApp = app }
        writePauseLog(now)
        // During a break, a call app that starts playing is a ring (read directly: only while a break shows).
        if scheduler.isOnBreak, incomingCall == nil,
           let ringing = CallApps.newlyPlaying(atStart: callAppsAtBreakStart, now: CallApps.playing(AudioProcessWatcher.snapshot())) {
            offerAnswer(ringing)
        }
        let input = BreakInput(secondsSinceInput: sinceInput,
                               secondsSinceTyping: InputSensing.secondsSinceTyping(),
                               pausedReason: smartPause())
        var next = scheduler
        let events = next.tick(now: now, input: input)
        if next != scheduler { scheduler = next }
        handle(events, now: now)
        // A resume held at a break's end plays on the first input on the same output (reads CoreAudio only then).
        if mediaPause.resumeBy != nil,
           let command = mediaPause.tick(now: now, secondsSinceInput: InputSensing.secondsSinceInput(),
                                         device: AudioMuffler.defaultOutputDevice()) {
            sendMedia(command)
        }
        if now.timeIntervalSince(lastProgressSave) >= Self.progressSaveInterval { saveProgress(now: now) }
    }

    /// The name of the app that last recorded (`CallHold.recorder`), looked up once per process.
    private func recorderName() -> String? {
        guard let pid = callHold.recorder else { return nil }
        if let cache = callAppCache, cache.pid == pid { return cache.name }
        let name = CallApps.displayName(bundleID: microphone.processes.first { $0.pid == pid }?.bundleID,
                                        localizedName: NSRunningApplication(processIdentifier: pid)?.localizedName)
        callAppCache = (pid, name)
        return name
    }

    /// Why breaks pause for a call right now, for `call-pause.log` (2026-12-09). Follows `smartPause`'s call checks.
    private func callPauseCause() -> CallPauseCause? {
        if let until = debugCallUntil, Date() < until { return .test }
        guard pauseForMeetings else { return nil }
        if callHeld {
            switch callHold.reason {
            case .recording: return .microphone(app: recorderLabel())
            case .recorderPlaying: return .stillPlaying(app: recorderLabel())
            case .camera: return .camera
            case .afterMicrophone: return .holdAfterMicrophone
            case .afterCamera: return .holdAfterCamera
            case .afterAnswer, nil: return .holdAfterAnswer
            }
        }
        if pauseForCalendar && calendarCallInProgress() { return .calendar }
        return nil
    }

    /// The recorder's app name, else its bundle ID, program or process number.
    private func recorderLabel() -> String {
        if let name = recorderName() { return name }
        guard let pid = callHold.recorder else { return "An app" }
        let process = microphone.processes.first { $0.pid == pid }
        return CallApps.recorderLabel(pid: pid, name: process?.bundleID
            ?? NSRunningApplication(processIdentifier: pid)?.bundleIdentifier, process: process)
    }

    private var pauseLog = CallPauseLog()
    private static let pauseLogQueue = DispatchQueue(label: "island.breaks.call-pause-log", qos: .utility)

    private func writePauseLog(_ now: Date) {
        let lines = pauseLog.update(cause: callPauseCause(), now: now)
        guard !lines.isEmpty else { return }
        let url = IslandPaths.callPauseLog()
        Self.pauseLogQueue.async { CallPauseLog.append(lines, to: url) }
    }

    private func smartPause() -> BreakPauseReason {
        if screenRecording() { return .recording }
        if let until = debugCallUntil, Date() < until { return .meeting }
        // The microphone and camera come through the hold (`callHeld` already counts the camera).
        if pauseForMeetings && CallDetection.isOnCall(microphone: callHeld, camera: camera.isInUse,
                                                      calendarCall: calendarCallInProgress(),
                                                      useCalendar: pauseForCalendar) {
            return .meeting
        }
        if pauseForFullScreen && frontmostIsFullScreen() { return .fullScreen }
        return .none
    }

    private func handle(_ events: [BreakEvent], now: Date) {
        for event in events {
            switch event {
            case .countdownStarted:
                // Usually ready since the last break ended; this catches a photo that was not.
                if PhotoArtProvider.backgroundIsPhotos { PhotoArtProvider.shared.prepare() }
            case .breakStarted:
                callAppsAtBreakStart = CallApps.playing(AudioProcessWatcher.snapshot())
                if Prefs.bool(.breaksSoundStart) { NSSound(named: "Glass")?.play() }
                switch BreakMusicPolicy.atBreakStart(musicSetting, othersPlaying: !AudioMuffler.playingProcesses().isEmpty,
                                                      nowPlayingIsPlaying: mediaIsPlaying()) {
                case .muffle: if !muffler.goUnder() { pauseInstead() }
                case .pause: pauseInstead()
                case .none: break
                }
            case .breakEnded(let taken):
                // Taken, skipped or snoozed, what the break paused plays again; a call that ended it keeps it paused.
                // A muffle comes up; a call that ended it pauses the music first (Isaac 2026-10-10, B).
                let onCall = smartPause() == .meeting
                switch BreakMusicPolicy.atBreakEnd(wasMuffling: muffler.isActive, endedByCall: onCall) {
                case .pauseThenComeUp:
                    sendMedia(.pause)
                    muffler.comeUp()
                case .comeUp: muffler.comeUp()
                case .nothing: break
                }
                resumeMedia(onCall: onCall, now: now)
                preparePhotoAfterBreak()
                guard taken else { break }
                if Prefs.bool(.breaksSoundEnd) { NSSound(named: "Hero")?.play() }
                peek("Break done", for: 2.5, now: now)
            case .overtime(let minutes):
                guard Prefs.bool(.breaksOvertimeNudge) else { break }
                // Short enough for the notch pill's left ear (about 111 pt beside the symbol).
                peek("No break for \(minutes)m", for: 4, now: now)
            case .pausedForIdle:
                peek("Breaks paused, idle", for: 4, now: now, symbol: IslandSymbols.breaksPaused)
            }
        }
        syncOnBreak()
        publishCountdown(now)
        publishLive(now)
    }

    /// The next break's photo, prepared once this break's screen has faded out: with the countdown off
    /// (`countdownStarted` never comes) this is what has it ready. Not sooner, because storing it lets go of the
    /// image the fading screen still draws.
    private func preparePhotoAfterBreak() {
        guard PhotoArtProvider.backgroundIsPhotos else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + BreakWindowController.fade + 1) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.onBreak == nil, PhotoArtProvider.backgroundIsPhotos else { return }
                PhotoArtProvider.shared.prepare()
            }
        }
    }

    /// Your photos chosen at launch, or its background, source or album changed: the next photo is prepared now
    /// rather than at the next countdown, which may never come (countdown off).
    private func syncPhotos() {
        let current = [Prefs.string(.breaksBackground), Prefs.string(.breaksPhotosSource), Prefs.string(.breaksPhotosAlbum)]
        guard current != photoPrefs else { return }
        photoPrefs = current
        if PhotoArtProvider.backgroundIsPhotos { PhotoArtProvider.shared.prepare() }
    }

    private func peek(_ title: String, for seconds: TimeInterval, now: Date, symbol: String = IslandSymbols.screenBreak) {
        hub.send(.upsert(LiveActivity(id: Self.peekID, kind: .screenBreak, presentation: .peek, startedAt: now,
                                      expiresAt: now.addingTimeInterval(seconds), title: title,
                                      symbol: symbol, tintHex: Self.tintHex, priority: 70)))
    }

    private func syncOnBreak() {
        var current: (kind: BreakKind, endsAt: Date)?
        if case .onBreak(let kind, let endsAt) = scheduler.phase { current = (kind, endsAt) }
        if current?.kind != onBreak?.kind || current?.endsAt != onBreak?.endsAt { onBreak = current }
        if current == nil, incomingCall != nil { incomingCall = nil }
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
        // Beside the pointer too, during the countdown only (gone once the break starts or the countdown stops).
        if case .countdown(let until) = scheduler.phase, isEnabled, Prefs.bool(.breaksPointerCountdown) {
            pointerCountdown.show(seconds: PointerCountdownLayout.seconds(until: until, now: now))
        } else {
            pointerCountdown.hide()
        }
        guard text != shownCountdown else { return }
        shownCountdown = text
        guard let text else {
            hub.send(.remove(id: Self.countdownID))
            return
        }
        hub.send(.upsert(LiveActivity(id: Self.countdownID, kind: .screenBreak, presentation: .compact,
                                      startedAt: startedAt, subtitle: text, symbol: IslandSymbols.screenBreak, tintHex: Self.tintHex)))
    }

    /// What the live activity shows; it is sent only when this changes. The ring moves in 0.5% steps, about every
    /// 6 s of focus on a 20 minute interval.
    private struct LiveSnapshot: Equatable {
        var text: String
        var urgent: Bool
        var progress: Double
        var paused: Bool
        /// A smart pause: grey, with the reason as the text.
        var dimmed: Bool
    }

    /// Grey for the live activity while a smart pause holds the count.
    static let dimmedHex = "#8E8E93"

    /// The break live activity (spec 5.1): steaming cup symbol and "12m" ("45s" in the last minute, amber), with a ring of
    /// focus toward the next break for the child circle. Only while breaks are on, the setting is on and focus is
    /// counting, or idle paused (then a pause symbol, never amber), or smart paused (a pause symbol, grey, and why:
    /// "Paused · Zoom", stress test 2026-10-30); a manual pause hides it, and the pre-break countdown and the break
    /// take over from it.
    private func publishLive(_ now: Date) {
        guard isEnabled, showLive, scheduler.showsLiveCountdown, liveHiddenUntil.map({ now >= $0 }) ?? true else {
            if shownLive != nil { hub.send(.remove(id: Self.liveID)) }
            shownLive = nil
            return
        }
        let left = scheduler.focusUntilBreak
        let reason = BreakText.livePaused(scheduler.phase, app: callApp)
        let paused = scheduler.isIdlePaused || reason != nil
        let snapshot = LiveSnapshot(text: reason ?? BreakText.liveCountdown(left),
                                    urgent: !paused && BreakText.liveCountdownIsUrgent(left),
                                    progress: (scheduler.progressToBreak * 200).rounded() / 200, paused: paused,
                                    dimmed: reason != nil)
        guard snapshot != shownLive else { return }
        if shownLive == nil { liveSince = now }
        shownLive = snapshot
        hub.send(.upsert(LiveActivity(id: Self.liveID, kind: .screenBreak, presentation: .compact, startedAt: liveSince,
                                      title: paused ? "Breaks paused" : "Next break", subtitle: snapshot.text,
                                      symbol: paused ? IslandSymbols.breaksPaused : IslandSymbols.screenBreak,
                                      tintHex: snapshot.dimmed ? Self.dimmedHex : (snapshot.urgent ? Self.tintHex : nil),
                                      progress: snapshot.progress,
                                      priority: Self.livePriority, ongoing: true, preferSideCircle: true)))
    }

    // MARK: Saved state (breaks.state.*)

    private struct SavedState: Equatable {
        var day: Date
        var snoozes: Int
        var skipped: Int
        var pausedUntil: Date?

        init(_ scheduler: BreakScheduler) {
            day = scheduler.day
            snoozes = scheduler.snoozesToday
            skipped = scheduler.skippedToday
            pausedUntil = scheduler.manualPauseUntil
        }
    }

    private var savedState: SavedState?
    /// How often the clock's progress is written while running (and on quit); a crash loses at most this much.
    private static let progressSaveInterval: TimeInterval = 15
    private var lastProgressSave = Date.distantPast

    /// Writes the clock's progress (breaks.state.focus and friends). Also called on quit.
    func saveProgress(now: Date = Date()) {
        guard restored, isEnabled else { return }
        let progress = scheduler.progress(now: now)
        Prefs.set(progress.focusSeconds, .breaksStateFocus)
        Prefs.set(progress.breakNumber, .breaksStateNumber)
        Prefs.set(progress.lastTakenAt.timeIntervalSince1970, .breaksStateLastTaken)
        Prefs.set(progress.consecutiveMisses, .breaksStateMisses)
        Prefs.set(progress.savedAt.timeIntervalSince1970, .breaksStateSavedAt)
        lastProgressSave = now
    }

    /// Writes today's counts and a manual pause only when they change (a snooze, a skip, a pause, a new day).
    private func saveStateIfChanged() {
        guard restored else { return }
        let state = SavedState(scheduler)
        guard state != savedState else { return }
        savedState = state
        Prefs.set(state.day.timeIntervalSince1970, .breaksStateDay)
        Prefs.set(state.snoozes, .breaksStateSnoozes)
        Prefs.set(state.skipped, .breaksStateSkipped)
        Prefs.set(state.pausedUntil?.timeIntervalSince1970 ?? 0, .breaksStatePausedUntil)
    }

    private func restoreSavedState(into scheduler: inout BreakScheduler, now: Date) {
        let day = Prefs.double(.breaksStateDay)
        let pausedUntil = Prefs.double(.breaksStatePausedUntil)
        scheduler.restore(day: Date(timeIntervalSince1970: day), snoozes: Prefs.int(.breaksStateSnoozes),
                          skipped: Prefs.int(.breaksStateSkipped),
                          pausedUntil: pausedUntil > 0 ? Date(timeIntervalSince1970: pausedUntil) : nil, now: now)
        // Progress is only ever saved with a save time; defaults read 0 before the first save.
        let savedAt = Prefs.double(.breaksStateSavedAt)
        guard savedAt > 0 else { return }
        scheduler.restore(progress: BreakProgress(
            focusSeconds: Prefs.double(.breaksStateFocus), breakNumber: Prefs.int(.breaksStateNumber),
            lastTakenAt: Date(timeIntervalSince1970: Prefs.double(.breaksStateLastTaken)),
            consecutiveMisses: Prefs.int(.breaksStateMisses), savedAt: Date(timeIntervalSince1970: savedAt)), now: now)
    }

    /// What the Breaks page and break screen show: phase, counts, the countdown to the next break to the second,
    /// focus to the minute, and the settings they read.
    private struct Display: Equatable {
        var phase: BreakPhase
        var breakNumber: Int
        var skipped: Int
        var snoozes: Int
        var secondsUntilBreak: Int
        var focusMinutes: Int
        var pausedUntil: Date?
        var breakStartedAt: Date?
        var settings: BreakSettings

        init(_ scheduler: BreakScheduler) {
            phase = scheduler.phase
            breakNumber = scheduler.breakNumber
            skipped = scheduler.skippedToday
            snoozes = scheduler.snoozesToday
            secondsUntilBreak = Int(scheduler.focusUntilBreak.rounded(.up))
            focusMinutes = Int(scheduler.focusSeconds / 60)
            pausedUntil = scheduler.manualPauseUntil
            breakStartedAt = scheduler.breakStartedAt
            settings = scheduler.settings
        }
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
            smartPauseCooldown: max(0, Prefs.double(.breaksSmartPauseCooldown)),
            awayThreshold: max(60, Prefs.double(.breaksAwayMinutes) * 60),
            idlePause: max(60, Prefs.double(.breaksIdlePauseMinutes) * 60))
    }
}

/// Input timing, without any permission prompt.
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
}

/// The audio processes (each recording, playing, its bundle ID), for the call pause and its hold, kept current by
/// CoreAudio listeners on the process list and on each process's `kAudioProcessPropertyIsRunningInput` and
/// `kAudioProcessPropertyIsRunningOutput` (macOS 14+). The listeners run on a private queue; the tick only reads
/// `processes`, so it makes no CoreAudio calls. Playing audio, even through a headset whose mic is the default
/// input, does not count as recording.
@MainActor
final class MicrophoneMonitor {
    private(set) var processes: [AudioProcessInput] = []
    private var watcher: AudioProcessWatcher?

    func start() {
        guard watcher == nil else { return }
        let watcher = AudioProcessWatcher { [weak self] processes in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.processes = processes } }
        }
        self.watcher = watcher
        watcher.start()
    }

    func stop() {
        watcher?.stop()
        watcher = nil
        processes = []
    }
}

/// Whether any camera is in use by any app (`kCMIODevicePropertyDeviceIsRunningSomewhere`), for the call pause. Read
/// every 2 s on a private queue; the tick only reads `isInUse`.
@MainActor
final class CameraMonitor {
    private(set) var isInUse = false
    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "island.breaks.camera")

    func start() {
        guard timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 2)
        timer.setEventHandler { [weak self] in
            let running = Self.anyCameraRunning()
            DispatchQueue.main.async { MainActor.assumeIsolated { if self?.timer != nil { self?.isInUse = running } } }
        }
        self.timer = timer
        timer.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        isInUse = false
    }

    nonisolated private static func anyCameraRunning() -> Bool {
        var address = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return false }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, size, &used, &devices) == noErr else { return false }
        for device in devices.prefix(Int(used) / MemoryLayout<CMIOObjectID>.size) {
            var running = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard))
            var value: UInt32 = 0
            var got: UInt32 = 0
            if CMIOObjectGetPropertyData(device, &running, 0, nil, UInt32(MemoryLayout<UInt32>.size), &got, &value) == noErr,
               value != 0 {
                return true
            }
        }
        return false
    }
}

/// The CoreAudio side of `MicrophoneMonitor`. Every call and listener runs on `queue`.
final class AudioProcessWatcher: @unchecked Sendable {
    private let queue = DispatchQueue(label: "island.breaks.microphone")
    private let onChange: @Sendable ([AudioProcessInput]) -> Void
    private var listListener: AudioObjectPropertyListenerBlock?
    /// One listener per process, on both its input and its output state.
    private var listeners: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var pids: [AudioObjectID: pid_t] = [:]
    private var bundleIDs: [AudioObjectID: String] = [:]
    private var paths: [AudioObjectID: String] = [:]
    private var last: [AudioProcessInput]?
    /// Re-reads every process now and then, in case a change notice never came (2026-12-21: Ardia stopped recording
    /// at 10:48:50 by coreaudiod's own report, but Island saw it recording until 11:05 and held breaks paused).
    private var recheck: DispatchSourceTimer?
    private static let recheckInterval: TimeInterval = 5

    private static var listAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
    private static let watchedSelectors = [kAudioProcessPropertyIsRunningInput, kAudioProcessPropertyIsRunningOutput]

    init(onChange: @escaping @Sendable ([AudioProcessInput]) -> Void) {
        self.onChange = onChange
    }

    func start() {
        queue.async { [self] in
            let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.refresh() }
            listListener = listener
            var address = Self.listAddress
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, listener)
            refresh()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + Self.recheckInterval, repeating: Self.recheckInterval, leeway: .seconds(1))
            timer.setEventHandler { [weak self] in self?.refresh() }
            recheck = timer
            timer.resume()
        }
    }

    func stop() {
        queue.async { [self] in
            if let listListener {
                var address = Self.listAddress
                AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, listListener)
            }
            listListener = nil
            recheck?.cancel()
            recheck = nil
            // A process that has gone has taken its listeners with it; removing them again only logs an error.
            let alive = Set(Self.processObjects())
            for (process, listener) in listeners where alive.contains(process) { removeListener(listener, from: process) }
            listeners = [:]
            pids = [:]
            bundleIDs = [:]
            paths = [:]
        }
    }

    /// Re-reads the process list, listens to newcomers, drops the gone, and reports when anything changed.
    private func refresh() {
        guard listListener != nil else { return }
        let processes = Set(Self.processObjects())
        // A process no longer in the list has no object to remove listeners from (CoreAudio logs "no object with
        // given ID" for each try): only forget it.
        for gone in Set(listeners.keys).subtracting(processes) {
            listeners[gone] = nil
            pids[gone] = nil
            bundleIDs[gone] = nil
            paths[gone] = nil
        }
        for process in processes where listeners[process] == nil {
            let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.report() }
            var added = false
            for selector in Self.watchedSelectors {
                var address = Self.address(selector)
                if AudioObjectAddPropertyListenerBlock(process, &address, queue, listener) == noErr { added = true }
            }
            if added { listeners[process] = listener }
            pids[process] = Self.read(process, kAudioProcessPropertyPID, as: pid_t.self) ?? 0
            bundleIDs[process] = Self.bundleID(of: process)
            paths[process] = Self.path(of: pids[process] ?? 0)
        }
        report()
    }

    private func removeListener(_ listener: @escaping AudioObjectPropertyListenerBlock, from process: AudioObjectID) {
        for selector in Self.watchedSelectors {
            var address = Self.address(selector)
            AudioObjectRemovePropertyListenerBlock(process, &address, queue, listener)
        }
    }

    private func report() {
        let states = MicrophoneUse.recording(
            pids.keys.sorted().map { Self.state(of: $0, pid: pids[$0] ?? 0, bundleID: bundleIDs[$0], path: paths[$0]) },
            anyInputRunning: Self.anyInputRunning())
        guard states != last else { return }
        last = states
        onChange(states)
    }

    /// Every process with audio now, read directly (the break screen's check for a call app, once a second).
    static func snapshot() -> [AudioProcessInput] {
        processObjects().map { state(of: $0, pid: read($0, kAudioProcessPropertyPID, as: pid_t.self) ?? 0,
                                     bundleID: bundleID(of: $0)) }
    }

    private static func state(of process: AudioObjectID, pid: pid_t, bundleID: String?,
                              path: String? = nil) -> AudioProcessInput {
        AudioProcessInput(pid: pid,
                          isRunningInput: (read(process, kAudioProcessPropertyIsRunningInput, as: UInt32.self) ?? 0) != 0,
                          isRunningOutput: (read(process, kAudioProcessPropertyIsRunningOutput, as: UInt32.self) ?? 0) != 0,
                          bundleID: bundleID, path: path)
    }

    /// Whether any device with an input stream runs for any client. Devices that also play (a headset) count as
    /// running while they play, which only means the process flags are trusted as before.
    static func anyInputRunning() -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return true }
        var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &devices) == noErr else { return true }
        for device in devices {
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                     mScope: kAudioObjectPropertyScopeInput,
                                                     mElement: kAudioObjectPropertyElementMain)
            var streamSize = UInt32(0)
            guard AudioObjectGetPropertyDataSize(device, &streams, 0, nil, &streamSize) == noErr, streamSize > 0 else { continue }
            // Unreadable counts as running: only a clear "nothing runs" overrides the process flags.
            if (read(device, kAudioDevicePropertyDeviceIsRunningSomewhere, as: UInt32.self) ?? 1) != 0 { return true }
        }
        return false
    }

    /// The executable of `pid`, root daemons included.
    private static func path(of pid: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    static func bundleID(of process: AudioObjectID) -> String? {
        var address = address(kAudioProcessPropertyBundleID)
        var id: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &id) == noErr, let id else { return nil }
        let text = id.takeRetainedValue() as String
        return text.isEmpty ? nil : text
    }

    static func processObjects() -> [AudioObjectID] {
        var address = listAddress
        var size = UInt32(0)
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return [] }
        return Array(objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    static func read<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                                 as type: T.Type) -> T? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        let value = UnsafeMutableRawPointer.allocate(byteCount: MemoryLayout<T>.size, alignment: MemoryLayout<T>.alignment)
        defer { value.deallocate() }
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, value) == noErr else { return nil }
        return value.load(as: T.self)
    }
}
