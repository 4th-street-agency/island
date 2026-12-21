import Foundation

/// How hard a break is to get out of: Casual shows Skip at once, Balanced after a few seconds, Hardcore never.
public enum BreakEnforcement: String, CaseIterable, Sendable {
    case casual, balanced, hardcore
}

public enum BreakKind: String, Sendable {
    case short, long
}

/// Why the focus count is stopped. Meetings, full screen and screen recordings come from the app each tick; a manual pause is kept
/// by the scheduler itself (`pause(until:now:)`), and so is idle (no input for `BreakSettings.idlePause`).
public enum BreakPauseReason: Equatable, Sendable {
    case none, meeting, fullScreen, idle
    /// Island is recording the screen (2026-10-26).
    case recording
    case manual(until: Date)
}

/// Every length is in seconds. The defaults follow a LookAway setup (spec 5.1).
public struct BreakSettings: Equatable, Sendable {
    public var interval: TimeInterval
    public var shortDuration: TimeInterval
    public var longBreaksEnabled: Bool
    public var longEvery: Int
    public var longDuration: TimeInterval
    public var enforcement: BreakEnforcement
    /// nil is unlimited.
    public var snoozesPerDay: Int?
    public var countdownLead: TimeInterval
    /// No input for this long stops the focus count, or for `idlePause` when that is longer.
    public var idleStop: TimeInterval
    public var waitForTyping: Bool
    /// A due break starts once this long passes with no key or drag input...
    public var typingQuiet: TimeInterval
    /// ...or after waiting this long at most.
    public var typingMaxWait: TimeInterval
    /// How much longer a due break waits after a pause ends.
    public var smartPauseCooldown: TimeInterval
    /// Away (a gap between ticks, sleep, a locked screen, or the app being closed) this long counts as time away:
    /// focus starts over, or counts as a taken break after half the interval. Never less than the upcoming break's
    /// own length. No input with the screen on pauses first (`idlePause`), and is time away after `idleAway`.
    public var awayThreshold: TimeInterval
    /// No input this long, with the screen on, pauses the count until input comes back (Isaac 2026-10-02).
    public var idlePause: TimeInterval
    /// No input this long, with the screen on (Keep awake, display sleep Never), is time away too, through the same
    /// rule; never less than `awayThreshold` (Isaac 2026-10-30).
    public var idleAway: TimeInterval

    public init(interval: TimeInterval = 1200, shortDuration: TimeInterval = 45, longBreaksEnabled: Bool = true,
                longEvery: Int = 4, longDuration: TimeInterval = 180, enforcement: BreakEnforcement = .balanced,
                snoozesPerDay: Int? = nil, countdownLead: TimeInterval = 10, idleStop: TimeInterval = 120,
                waitForTyping: Bool = true, typingQuiet: TimeInterval = 2, typingMaxWait: TimeInterval = 60,
                smartPauseCooldown: TimeInterval = 60, awayThreshold: TimeInterval = 300, idlePause: TimeInterval = 120,
                idleAway: TimeInterval = 600) {
        self.interval = interval
        self.shortDuration = shortDuration
        self.longBreaksEnabled = longBreaksEnabled
        self.longEvery = longEvery
        self.longDuration = longDuration
        self.enforcement = enforcement
        self.snoozesPerDay = snoozesPerDay
        self.countdownLead = countdownLead
        self.idleStop = idleStop
        self.waitForTyping = waitForTyping
        self.typingQuiet = typingQuiet
        self.typingMaxWait = typingMaxWait
        self.smartPauseCooldown = smartPauseCooldown
        self.awayThreshold = awayThreshold
        self.idlePause = idlePause
        self.idleAway = idleAway
    }

    /// Breaks count from 1; break n is long when long breaks are on and n is a multiple of `longEvery`.
    public func kind(ofBreak number: Int) -> BreakKind {
        longBreaksEnabled && longEvery > 0 && number % longEvery == 0 ? .long : .short
    }

    public func duration(of kind: BreakKind) -> TimeInterval {
        kind == .long ? longDuration : shortDuration
    }
}

/// What the app senses once a second.
public struct BreakInput: Equatable, Sendable {
    /// Since any keyboard, mouse or trackpad input.
    public var secondsSinceInput: TimeInterval
    /// Since the last key press or drag.
    public var secondsSinceTyping: TimeInterval
    public var pausedReason: BreakPauseReason

    public init(secondsSinceInput: TimeInterval, secondsSinceTyping: TimeInterval, pausedReason: BreakPauseReason = .none) {
        self.secondsSinceInput = secondsSinceInput
        self.secondsSinceTyping = secondsSinceTyping
        self.pausedReason = pausedReason
    }
}

/// The clock's progress, kept across relaunches so a reinstall or a crash does not send the countdown back to the
/// start. `savedAt` is when it was written: the time since then is applied as time away on restore.
public struct BreakProgress: Equatable, Sendable {
    public var focusSeconds: TimeInterval
    public var breakNumber: Int
    public var lastTakenAt: Date
    public var consecutiveMisses: Int
    public var savedAt: Date

    public init(focusSeconds: TimeInterval, breakNumber: Int, lastTakenAt: Date, consecutiveMisses: Int, savedAt: Date) {
        self.focusSeconds = focusSeconds
        self.breakNumber = breakNumber
        self.lastTakenAt = lastTakenAt
        self.consecutiveMisses = consecutiveMisses
        self.savedAt = savedAt
    }
}

public enum BreakEvent: Equatable, Sendable {
    case countdownStarted(secondsLeft: Int)
    case breakStarted(kind: BreakKind, duration: TimeInterval)
    /// `taken` is false when the break was skipped or postponed.
    case breakEnded(taken: Bool)
    /// Two skipped or postponed breaks in a row; minutes since the last break taken.
    case overtime(minutes: Int)
    /// No input for `idlePause`: the count is paused until input comes back. Once per absence.
    case pausedForIdle
}

public enum BreakPhase: Equatable, Sendable {
    case focusing
    case countdown(until: Date)
    /// The break is due but the user is typing or dragging.
    case waitingForTyping(since: Date)
    case onBreak(kind: BreakKind, endsAt: Date)
    case paused(BreakPauseReason)
}

/// The screen break clock. Pure: the app calls `tick(now:input:)` once a second with what it sensed and acts on
/// the events returned; the actions (start, postpone, skip, pause) return events the same way.
///
/// Focus counts one second per tick while the user is using the Mac. The break is due at `interval` of focus (later
/// when postponed); a countdown runs for `countdownLead` before it. Being away (a gap between ticks, or sleep) for
/// `awayLength` (the away threshold, at least the upcoming break's length) resets focus; it counts as taking the
/// break only after at least half the interval of focus. No input with the screen on stops the count after `idleStop`
/// and pauses it after `idlePause`, until input comes back; after `idleAwayLength` it is time away as well. Break numbers count from 1 and pick
/// short or long (`BreakSettings.kind(ofBreak:)`); a taken, skipped or naturally taken break advances the number, a
/// postponed one does not.
public struct BreakScheduler: Equatable, Sendable {
    /// How long a Balanced break runs before Skip is allowed.
    public static let balancedSkipDelay: TimeInterval = 5
    /// Skipped or postponed breaks in a row before the overtime nudge.
    public static let overtimeMisses = 2
    /// A longer gap between ticks means the Mac slept or stalled: the time counts as away.
    public static let tickGapAway: TimeInterval = 5
    /// Input this recent means someone is using the Mac.
    public static let freshInput: TimeInterval = 2
    /// Counts restored from saved state are clamped to 0...this.
    public static let maxRestoredCount = 10_000
    /// Restored focus is clamped to 0...this (a day).
    public static let maxRestoredFocus: TimeInterval = 86_400
    /// Away this long clears the run of missed breaks.
    public static let missesClearAway: TimeInterval = 30 * 60
    /// Shortening the interval never leaves the next break closer than this.
    public static let minimumLeadAfterSettings: TimeInterval = 60
    /// A full screen app holds the count this long at most, then breaks count again (stress test 2026-10-30, so
    /// full screen work still gets breaks).
    public static let fullScreenCap: TimeInterval = 3600
    /// Out of full screen longer than this (a break aside) ends the stretch, and the next one gets the full hour.
    public static let fullScreenGap: TimeInterval = 60
    /// The Breaks page's Pause runs to this hour, local time.
    public static let morningHour = 5

    /// When the Breaks page's Pause ends: 5:00 tomorrow, or 5:00 today before then (stress test 2026-10-30: it ran
    /// to midnight, so just after midnight it paused a whole day).
    public static func morningAfter(_ now: Date, calendar: Calendar) -> Date {
        let today = calendar.date(bySettingHour: morningHour, minute: 0, second: 0, of: now)
            ?? calendar.startOfDay(for: now).addingTimeInterval(TimeInterval(morningHour) * 3600)
        if now < today { return today }
        return calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
    }

    public private(set) var settings: BreakSettings
    public private(set) var focusSeconds: TimeInterval = 0
    /// The upcoming (or current) break's number, from 1.
    public private(set) var breakNumber = 1
    public private(set) var phase: BreakPhase = .focusing
    public private(set) var skippedToday = 0
    public private(set) var snoozesToday = 0
    public private(set) var consecutiveMisses = 0
    /// A due break waits until this time after a pause ends.
    public private(set) var cooldownUntil: Date?
    /// The last break taken, naturally or not. Starts at creation, so overtime counts from launch.
    public private(set) var lastBreakAt: Date
    public private(set) var manualPauseUntil: Date?
    /// When focus last went back to 0 (a break, or time away). Idle time from before it never counts again.
    private var focusResetAt: Date
    /// The last tick a meeting or full screen app held the count. Idle time from before it never counts as away:
    /// a call with nobody touching the Mac is not a break.
    private var smartPausedAt: Date
    /// When this absence was counted as time away (`idleAwayLength` with no input); cleared by input.
    private var idleAwayAt: Date?
    /// The stretch of full screen that `fullScreenCap` measures: when it began and when it was last seen.
    private var fullScreenSince: Date?
    private var fullScreenSeenAt: Date?
    private var lastTickAt: Date
    /// Set between `sleep(now:)` and `wake(now:)`.
    private var asleepSince: Date?
    /// Focus at which the break is due, when postponed past `settings.interval`.
    private var postponedDue: TimeInterval?
    /// When the current break began; nil outside a break.
    public private(set) var breakStartedAt: Date?
    /// The break on screen was started by hand (`startNow`): a call does not end it.
    private var breakStartedByHand = false
    private var overtimeFired = false
    /// The schedule as it was when a practice (debug) break began; restored however that break ends.
    private var practiceSnapshot: PracticeSnapshot?

    private struct PracticeSnapshot: Equatable, Sendable {
        var focusSeconds: TimeInterval
        var breakNumber: Int
        var skippedToday: Int
        var snoozesToday: Int
        var consecutiveMisses: Int
        var lastBreakAt: Date
        var focusResetAt: Date
        var postponedDue: TimeInterval?
        var overtimeFired: Bool
    }
    /// Today, as its local noon: a time zone change (a flight, a few hours either way) leaves that on the same date,
    /// where midnight would move to the day before or after (stress test 2026-10-30).
    public private(set) var day: Date
    /// Internal so tests can move it to another time zone, as `.autoupdatingCurrent` does when the Mac travels.
    var calendar: Calendar

    public init(settings: BreakSettings = BreakSettings(), now: Date, calendar: Calendar = .autoupdatingCurrent) {
        self.settings = settings
        self.calendar = calendar
        lastBreakAt = now
        focusResetAt = now
        smartPausedAt = now
        lastTickAt = now
        day = Self.noon(of: now, calendar: calendar)
    }

    public var upcomingKind: BreakKind { settings.kind(ofBreak: breakNumber) }
    public var upcomingDuration: TimeInterval { settings.duration(of: upcomingKind) }

    /// How long without input (or ticks, or the app) counts as being away: the threshold, but never less than the
    /// upcoming break, which would otherwise be "taken" by simply reading.
    public var awayLength: TimeInterval { max(settings.awayThreshold, upcomingDuration) }

    /// No input with the screen on this long is time away (Isaac 2026-10-30): `idleAway`, never less than `awayLength`.
    public var idleAwayLength: TimeInterval { max(settings.idleAway, awayLength) }

    private var dueFocus: TimeInterval { postponedDue ?? settings.interval }

    /// Focus time left before the break is due.
    public var focusUntilBreak: TimeInterval { max(0, dueFocus - focusSeconds) }

    /// Whether the island shows the break live activity: while focus counts toward the next break, while idle
    /// paused (with a pause symbol, so it is there on coming back), and while a smart pause holds it (dimmed, saying
    /// why: stress test 2026-10-30). A manual pause hides it (the Breaks page says so); the pre-break countdown and
    /// the break itself take over from it.
    public var showsLiveCountdown: Bool { phase == .focusing || isIdlePaused || isSmartPaused }

    public var isIdlePaused: Bool { phase == .paused(.idle) }

    /// A call, a full screen app or a screen recording holds the count.
    public var isSmartPaused: Bool {
        phase == .paused(.meeting) || phase == .paused(.fullScreen) || phase == .paused(.recording)
    }

    /// How far focus has come toward the next break, 0...1, for the child circle's ring.
    public var progressToBreak: Double {
        guard dueFocus > 0 else { return 1 }
        return min(1, max(0, focusSeconds / dueFocus))
    }

    /// nil is unlimited.
    public var snoozesLeft: Int? { settings.snoozesPerDay.map { max(0, $0 - snoozesToday) } }
    public var canPostpone: Bool { snoozesLeft.map { $0 > 0 } ?? true }

    /// A break is due or on screen (its countdown, a wait for typing, the break): snoozing it uses one of the day's
    /// snoozes. Moving the next break while focusing or paused is planning ahead and uses none (stress test 2026-10-30).
    public var postponeUsesSnooze: Bool {
        switch phase {
        case .countdown, .waitingForTyping, .onBreak: return true
        case .focusing, .paused: return false
        }
    }

    /// Whether `postpone` would go through now.
    public var canPostponeNow: Bool { !postponeUsesSnooze || canPostpone }

    public var isOnBreak: Bool {
        if case .onBreak = phase { return true }
        return false
    }

    public func canSkip(now: Date) -> Bool {
        guard isOnBreak, let started = breakStartedAt else { return false }
        switch settings.enforcement {
        case .casual: return true
        case .balanced: return now.timeIntervalSince(started) >= Self.balancedSkipDelay
        case .hardcore: return false
        }
    }

    // MARK: Tick

    public mutating func tick(now: Date, input sensed: BreakInput) -> [BreakEvent] {
        rollDay(now)
        var input = sensed
        if fullScreenCapped(now: now, reason: input.pausedReason) { input.pausedReason = .none }
        let gap = now.timeIntervalSince(lastTickAt)
        lastTickAt = now
        let smartPaused = input.pausedReason == .meeting || input.pausedReason == .fullScreen
            || input.pausedReason == .recording
        if smartPaused { smartPausedAt = now }
        // A break on screen ends on time whatever else happened; one that ran out during sleep ends as taken.
        // A scheduled break yields to a call; one the user started by hand stays.
        if case .onBreak(_, let endsAt) = phase {
            if now >= endsAt { return finish(now) }
            return input.pausedReason == .meeting && !breakStartedByHand ? interruptForCall() : []
        }
        // Asleep (between `sleep` and `wake`): nothing counts and nothing starts. Fresh input means the user is back
        // whether or not a wake notification came, so breaks can never stay stuck.
        if let since = asleepSince {
            guard input.secondsSinceInput < Self.freshInput else { return [] }
            asleepSince = nil
            cameBack(after: now.timeIntervalSince(since), now: now)
            return []
        }
        // Half an hour with no input, awake or not, ends the run of missed breaks whatever the focus was. Quiet
        // that ran through a call or a full screen app is not being away, so it is measured from where that ended.
        if min(input.secondsSinceInput, now.timeIntervalSince(smartPausedAt)) >= Self.missesClearAway { clearMisses(now) }
        if gap > Self.tickGapAway {
            cameBack(after: gap, now: now)
            return []
        }

        // Quiet with the screen on for `idleAwayLength` is time away too, once per absence (Isaac 2026-10-30). Measured
        // like the idle pause, from the latest of the last input, a break or reset, and the end of a smart pause.
        let wasIdle = isIdlePaused
        let lastInput = now.addingTimeInterval(-input.secondsSinceInput)
        if let counted = idleAwayAt, max(lastInput, smartPausedAt) > counted { idleAwayAt = nil }
        if idleAwayAt == nil, now.timeIntervalSince(max(lastInput, focusResetAt, smartPausedAt)) >= idleAwayLength {
            idleAwayAt = now
            wasAway(now)
        }

        let reason = pauseReason(now: now, input: input)
        if reason != .none {
            // Cancels a countdown or a wait for typing; focus holds where it is.
            phase = .paused(reason)
            return reason == .idle && !wasIdle ? [.pausedForIdle] : []
        }
        if case .paused = phase {
            phase = .focusing
            cooldownUntil = now.addingTimeInterval(settings.smartPauseCooldown)
        }

        // Idle time that ran through a break or a smart pause never stops the count.
        let idleSince = now.addingTimeInterval(-input.secondsSinceInput)
        let freshIdle = idleSince >= max(focusResetAt, smartPausedAt)
        // The count runs until the idle pause when that is longer, so it never stops without the pause sign (Isaac
        // 2026-11-03).
        if freshIdle && input.secondsSinceInput < max(settings.idleStop, settings.idlePause) { focusSeconds += 1 }

        let lead = settings.countdownLead
        switch phase {
        case .focusing:
            guard focusSeconds >= dueFocus - lead else { return [] }
            if let cooldownUntil, now < cooldownUntil.addingTimeInterval(-lead) { return [] }
            cooldownUntil = nil
            guard lead > 0 else { return due(now, input: input) }
            phase = .countdown(until: now.addingTimeInterval(lead))
            return [.countdownStarted(secondsLeft: Int(lead.rounded()))]
        case .countdown(let until):
            return now >= until ? due(now, input: input) : []
        case .waitingForTyping(let since):
            let quiet = input.secondsSinceTyping >= settings.typingQuiet
            return quiet || now.timeIntervalSince(since) >= settings.typingMaxWait ? begin(now) : []
        case .onBreak, .paused:
            return []
        }
    }

    // MARK: Actions

    /// Starts the upcoming break now, from any phase but a break. `duration` overrides its length (debug).
    @discardableResult
    /// `practice` is for debug breaks: the break runs as usual, but however it ends the schedule (focus, break
    /// number, today's counts, misses) goes back to how it was, so testing never moves the real breaks.
    public mutating func startNow(now: Date, duration: TimeInterval? = nil, practice: Bool = false) -> [BreakEvent] {
        guard !isOnBreak else { return [] }
        if practice {
            practiceSnapshot = PracticeSnapshot(
                focusSeconds: focusSeconds, breakNumber: breakNumber, skippedToday: skippedToday,
                snoozesToday: snoozesToday, consecutiveMisses: consecutiveMisses, lastBreakAt: lastBreakAt,
                focusResetAt: focusResetAt, postponedDue: postponedDue, overtimeFired: overtimeFired)
        }
        let events = begin(now, duration: duration)
        breakStartedByHand = true
        return events
    }

    /// Puts a practice break's schedule back; true when there was one.
    private mutating func endPractice() -> Bool {
        guard let snapshot = practiceSnapshot else { return false }
        practiceSnapshot = nil
        focusSeconds = snapshot.focusSeconds
        breakNumber = snapshot.breakNumber
        skippedToday = snapshot.skippedToday
        snoozesToday = snapshot.snoozesToday
        consecutiveMisses = snapshot.consecutiveMisses
        lastBreakAt = snapshot.lastBreakAt
        focusResetAt = snapshot.focusResetAt
        postponedDue = snapshot.postponedDue
        overtimeFired = snapshot.overtimeFired
        phase = .focusing
        breakStartedAt = nil
        breakStartedByHand = false
        cooldownUntil = nil
        return true
    }

    /// Ends the current break as taken (the debug route; the break normally ends on its own).
    @discardableResult
    public mutating func endBreak(now: Date) -> [BreakEvent] {
        isOnBreak ? finish(now) : []
    }

    /// A snooze: ends a break in progress (not taken) and moves the break `seconds` of focus later. Only a break that
    /// is due or on screen (countdown, waiting for typing, on break) uses a snooze and counts as a miss; nil when the
    /// day's snoozes are used up, and then nothing changes. Postponing earlier just moves the next one, free.
    @discardableResult
    public mutating func postpone(_ seconds: TimeInterval, now: Date) -> [BreakEvent]? {
        rollDay(now)
        if isOnBreak, endPractice() { return [.breakEnded(taken: false)] }
        guard canPostponeNow else { return nil }
        if postponeUsesSnooze { snoozesToday += 1 }
        var events: [BreakEvent] = []
        var isMiss = true
        switch phase {
        case .onBreak:
            events.append(.breakEnded(taken: false))
            phase = .focusing
        case .countdown, .waitingForTyping:
            phase = .focusing
        case .focusing, .paused:
            isMiss = false
        }
        breakStartedAt = nil
        breakStartedByHand = false
        // A break that is due or on screen comes back `seconds` of focus from now, even one started early; an
        // earlier postpone adds to what is left.
        postponedDue = (isMiss ? focusSeconds : max(dueFocus, focusSeconds)) + seconds
        return isMiss ? events + missed(now) : events
    }

    /// "Answer call" on the break screen (stress test 2026-10-30): in any enforcement, the break ends at once and waits
    /// in the call pause, as when a call starts mid-break. Not taken, not a skip, not a miss.
    @discardableResult
    public mutating func answerCall(now: Date) -> [BreakEvent] {
        isOnBreak ? interruptForCall() : []
    }

    /// Ends the current break, not taken, when enforcement allows it. The break number advances.
    @discardableResult
    public mutating func skip(now: Date) -> [BreakEvent] {
        guard canSkip(now: now) else { return [] }
        if endPractice() { return [.breakEnded(taken: false)] }
        skippedToday += 1
        resetForNextBreak()
        return [.breakEnded(taken: false)] + missed(now)
    }

    /// Holds the count until `until`. A break in progress carries on.
    public mutating func pause(until: Date, now: Date) {
        manualPauseUntil = until
        if !isOnBreak { phase = .paused(.manual(until: until)) }
    }

    public mutating func resume(now: Date) {
        manualPauseUntil = nil
        if case .paused(.manual) = phase {
            phase = .focusing
            cooldownUntil = now.addingTimeInterval(settings.smartPauseCooldown)
        }
    }

    /// The Mac or its displays went to sleep. Ticks until `wake` count nothing; a break on screen still ends.
    public mutating func sleep(now: Date) {
        if asleepSince == nil { asleepSince = now }
    }

    /// Back from sleep: the time asleep counts as away. A break that ends meanwhile is ended by `tick`.
    @discardableResult
    public mutating func wake(now: Date) -> [BreakEvent] {
        guard let since = asleepSince else { return [] }
        asleepSince = nil
        lastTickAt = now
        if !isOnBreak { cameBack(after: now.timeIntervalSince(since), now: now) }
        return []
    }

    /// After a relaunch: today's counts (dropped when `day` is not today) and a manual pause still to run.
    public mutating func restore(day: Date, snoozes: Int, skipped: Int, pausedUntil: Date?, now: Date) {
        if calendar.isDate(day, inSameDayAs: now) {
            snoozesToday = min(Self.maxRestoredCount, max(0, snoozes))
            skippedToday = min(Self.maxRestoredCount, max(0, skipped))
        }
        if let pausedUntil, pausedUntil > now, !isOnBreak { pause(until: pausedUntil, now: now) }
    }

    /// What to keep across a relaunch.
    public func progress(now: Date) -> BreakProgress {
        BreakProgress(focusSeconds: focusSeconds, breakNumber: breakNumber, lastTakenAt: lastBreakAt,
                      consecutiveMisses: consecutiveMisses, savedAt: now)
    }

    /// After a relaunch: the saved progress when it is from today, or from less than `awayLength` ago across midnight
    /// (stress test 2026-10-30), with the time since it was saved applied as time away through the usual rule (a gap
    /// of `awayLength` or more resets focus or counts as a taken break).
    public mutating func restore(progress: BreakProgress, now: Date) {
        guard !isOnBreak, calendar.isDate(progress.savedAt, inSameDayAs: now)
            || (0..<awayLength).contains(now.timeIntervalSince(progress.savedAt)) else { return }
        let savedAt = min(progress.savedAt, now)
        focusSeconds = min(Self.maxRestoredFocus, max(0, progress.focusSeconds))
        breakNumber = min(Self.maxRestoredCount, max(1, progress.breakNumber))
        consecutiveMisses = min(Self.maxRestoredCount, max(0, progress.consecutiveMisses))
        lastBreakAt = min(progress.lastTakenAt, now)
        // Idle time since the save is part of the gap, not new focus; idle time before it never counted.
        focusResetAt = savedAt
        smartPausedAt = savedAt
        cameBack(after: now.timeIntervalSince(savedAt), now: now)
    }

    /// New settings. Shortening the interval never brings the next break closer than a minute.
    public mutating func updateSettings(_ new: BreakSettings) {
        let shorter = new.interval < settings.interval
        settings = new
        guard shorter, focusUntilBreak < Self.minimumLeadAfterSettings else { return }
        switch phase {
        case .focusing, .paused:
            focusSeconds = max(0, dueFocus - Self.minimumLeadAfterSettings)
        case .countdown, .waitingForTyping, .onBreak:
            break
        }
    }

    /// Debug and tests: jump the focus count (and optionally the break number).
    public mutating func setFocus(_ seconds: TimeInterval, breakNumber: Int? = nil) {
        focusSeconds = seconds
        if let breakNumber { self.breakNumber = max(1, breakNumber) }
    }

    // MARK: Private

    private mutating func pauseReason(now: Date, input: BreakInput) -> BreakPauseReason {
        if let until = manualPauseUntil {
            if now < until { return .manual(until: until) }
            manualPauseUntil = nil
        }
        if input.pausedReason != .none { return input.pausedReason }
        // Counted as time away and still quiet: the idle pause holds until input comes back.
        if idleAwayAt != nil { return .idle }
        // Measured from the latest of the last input, the end of a break or reset, and the end of a smart pause.
        let quietSince = max(now.addingTimeInterval(-input.secondsSinceInput), focusResetAt, smartPausedAt)
        return now.timeIntervalSince(quietSince) >= settings.idlePause ? .idle : .none
    }

    /// Follows the stretch of full screen; true once it has held the count for `fullScreenCap`. A break inside the
    /// stretch (Island in front) does not end it.
    private mutating func fullScreenCapped(now: Date, reason: BreakPauseReason) -> Bool {
        guard reason == .fullScreen || (isOnBreak && fullScreenSince != nil) else { return false }
        if let seen = fullScreenSeenAt, now.timeIntervalSince(seen) > Self.fullScreenGap { fullScreenSince = nil }
        let since = fullScreenSince ?? now
        fullScreenSince = since
        fullScreenSeenAt = now
        return reason == .fullScreen && now.timeIntervalSince(since) >= Self.fullScreenCap
    }

    private mutating func due(_ now: Date, input: BreakInput) -> [BreakEvent] {
        if settings.waitForTyping && input.secondsSinceTyping < settings.typingQuiet {
            phase = .waitingForTyping(since: now)
            return []
        }
        return begin(now)
    }

    private mutating func begin(_ now: Date, duration override: TimeInterval? = nil) -> [BreakEvent] {
        let kind = upcomingKind
        let duration = override ?? settings.duration(of: kind)
        phase = .onBreak(kind: kind, endsAt: now.addingTimeInterval(duration))
        breakStartedAt = now
        breakStartedByHand = false
        cooldownUntil = nil
        return [.breakStarted(kind: kind, duration: duration)]
    }

    /// A call started mid-break: the break ends at once, neither taken nor skipped nor a miss, and waits in the
    /// meeting pause. Focus and the break number stay, so the same break comes back after the call and the cooldown.
    private mutating func interruptForCall() -> [BreakEvent] {
        if endPractice() { return [.breakEnded(taken: false)] }
        phase = .paused(.meeting)
        breakStartedAt = nil
        breakStartedByHand = false
        return [.breakEnded(taken: false)]
    }

    private mutating func finish(_ now: Date) -> [BreakEvent] {
        if endPractice() { return [.breakEnded(taken: true)] }
        taken(now)
        return [.breakEnded(taken: true)]
    }

    private mutating func taken(_ now: Date) {
        resetForNextBreak()
        consecutiveMisses = 0
        overtimeFired = false
        lastBreakAt = now
        focusResetAt = now
    }

    /// Away at least as long as the upcoming break: a natural break once half the interval of focus has built
    /// up (no event), otherwise focus just starts over.
    private mutating func wasAway(_ now: Date) {
        if focusSeconds >= settings.interval / 2 {
            taken(now)
        } else {
            phase = .focusing
            focusSeconds = 0
            postponedDue = nil
            cooldownUntil = nil
            focusResetAt = now
        }
    }

    /// A gap between ticks, or sleep, of `away` seconds.
    private mutating func cameBack(after away: TimeInterval, now: Date) {
        if away >= awayLength {
            wasAway(now)
        } else {
            // Too short to be a break, but a countdown or typing wait has lost its warning: run it again.
            switch phase {
            case .countdown, .waitingForTyping: phase = .focusing
            case .focusing, .onBreak, .paused: break
            }
        }
        if away >= Self.missesClearAway { clearMisses(now) }
    }

    /// Ends the run of skipped or postponed breaks; the overtime clock starts over.
    private mutating func clearMisses(_ now: Date) {
        consecutiveMisses = 0
        overtimeFired = false
        lastBreakAt = now
    }

    private mutating func resetForNextBreak() {
        phase = .focusing
        focusSeconds = 0
        breakNumber += 1
        postponedDue = nil
        breakStartedAt = nil
        breakStartedByHand = false
        cooldownUntil = nil
    }

    /// Counts a miss; the second in a row gives the overtime nudge once, when at least a minute has passed since
    /// the last break (a quick start and skip is not overtime).
    private mutating func missed(_ now: Date) -> [BreakEvent] {
        consecutiveMisses += 1
        let minutes = Int(now.timeIntervalSince(lastBreakAt) / 60)
        guard consecutiveMisses >= Self.overtimeMisses, !overtimeFired, minutes >= 1 else { return [] }
        overtimeFired = true
        return [.overtime(minutes: minutes)]
    }

    private static func noon(of date: Date, calendar: Calendar) -> Date {
        calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? calendar.startOfDay(for: date) + 12 * 3600
    }

    private mutating func rollDay(_ now: Date) {
        // A new local date, not a new time zone, starts a new day.
        guard !calendar.isDate(day, inSameDayAs: now) else { return }
        day = Self.noon(of: now, calendar: calendar)
        skippedToday = 0
        snoozesToday = 0
    }
}

/// Whether the Mac is on a call, for the break pause: another app recording from the microphone, the camera in use,
/// or (with its setting on) a calendar meeting with a join link in progress.
public enum CallDetection {
    public static func isOnCall(microphone: Bool, camera: Bool, calendarCall: Bool, useCalendar: Bool) -> Bool {
        microphone || camera || (useCalendar && calendarCall)
    }
}

/// Media during a break: what was playing when it started is paused, and played again when it ends, unless a call
/// ended it. Only what Island paused is resumed, and only to someone who is there on the same output (stress test
/// 2026-10-30): at the break's end it plays when the default output is the one it was paused on and there was
/// input in the last 5 s; otherwise it plays on the first input within 5 minutes on that output, or not at all.
public struct BreakMediaPause: Equatable, Sendable {
    /// Input this recent at a break's end means someone is there to hear it.
    public static let presentInput: TimeInterval = 5
    /// How long a held resume waits for input.
    public static let resumeWindow: TimeInterval = 300

    public private(set) var pausedForBreak = false
    /// The default output device (`kAudioHardwarePropertyDefaultOutputDevice`) when the music was paused.
    public private(set) var device: UInt32?
    /// A resume held until the next input on the same output, until this time.
    public private(set) var resumeBy: Date?
    private var endedAt: Date?

    public init() {}

    /// A new break drops a resume still held from the last one.
    public mutating func breakStarted(isPlaying: Bool, enabled: Bool, device: UInt32?) -> MediaCommand? {
        dropResume()
        guard enabled, isPlaying else { return nil }
        pausedForBreak = true
        self.device = device
        return .pause
    }

    public mutating func breakEnded(onCall: Bool, now: Date, secondsSinceInput: TimeInterval, device: UInt32?) -> MediaCommand? {
        guard pausedForBreak else { return nil }
        pausedForBreak = false
        if onCall { return nil }
        if device == self.device && secondsSinceInput < Self.presentInput { return .play }
        resumeBy = now.addingTimeInterval(Self.resumeWindow)
        endedAt = now
        return nil
    }

    /// Once a second while a resume is held: play on the first input since the break ended, on the same output.
    public mutating func tick(now: Date, secondsSinceInput: TimeInterval, device: UInt32?) -> MediaCommand? {
        guard let resumeBy, let endedAt else { return nil }
        guard now < resumeBy else {
            dropResume()
            return nil
        }
        guard now.addingTimeInterval(-secondsSinceInput) > endedAt, device == self.device else { return nil }
        dropResume()
        return .play
    }

    private mutating func dropResume() {
        resumeBy = nil
        endedAt = nil
    }
}

/// One CoreAudio process object as the meeting check sees it.
public struct AudioProcessInput: Equatable, Sendable {
    public var pid: Int32
    /// `kAudioProcessPropertyIsRunningInput`: recording from any input device. Playing audio (music on AirPods)
    /// does not set it.
    public var isRunningInput: Bool
    /// `kAudioProcessPropertyIsRunningOutput`: playing to any output device.
    public var isRunningOutput: Bool
    /// `kAudioProcessPropertyBundleID`, when it has one (a helper's own, such as "com.tinyspeck.slackmacgap.helper").
    public var bundleID: String?
    /// Its executable, for macOS daemons with no bundle ID ("/usr/libexec/historicalaudiod").
    public var path: String?

    public init(pid: Int32, isRunningInput: Bool, isRunningOutput: Bool = false, bundleID: String? = nil,
                path: String? = nil) {
        self.pid = pid
        self.isRunningInput = isRunningInput
        self.isRunningOutput = isRunningOutput
        self.bundleID = bundleID
        self.path = path
    }
}

/// Whether the Mac is still on a call by the microphone and camera (stress test 2026-10-30). Muting can make the
/// call app let go of the microphone, so a call is held while the app that last recorded still plays audio, and for
/// three minutes after the last microphone or camera signal.
public struct CallHold: Equatable, Sendable {
    public static let hold: TimeInterval = 180
    /// How long another app must record without a break before it counts as a call (2026-11-17: macOS's
    /// MediaRemoteUIService opens the microphone for 1 to 6 s every minute or two with no mic indicator, and each burst
    /// restarted the 3 minutes, so breaks stayed "Paused · call"). Calls hold the microphone the whole time.
    public static let sustained: TimeInterval = 15
    /// A gap this short in an app's recording (a missed tick) does not start its run again.
    public static let gap: TimeInterval = 3
    /// The last time a call app recorded, the camera was on, or a call was answered from a break.
    public private(set) var lastSignalAt: Date?
    /// The process that last recorded as a call, kept while it plays audio, then forgotten.
    public private(set) var recorder: Int32?
    /// Each recording process: when its current run began and when it was last seen recording.
    private var runs: [Int32: (since: Date, seen: Date)] = [:]
    /// Why the last `update` said the call holds, for the pause log (2026-12-09); nil when it said no.
    public private(set) var reason: Reason?
    /// What gave `lastSignalAt`.
    private var lastSignal: Reason?

    public enum Reason: Equatable, Sendable {
        /// An app records now, and has for `sustained` seconds.
        case recording
        case camera
        /// The app that recorded let go of the microphone but still plays audio.
        case recorderPlaying
        /// The three minutes after the last microphone use, camera use or answered call.
        case afterMicrophone, afterCamera, afterAnswer
    }

    public init() {}

    public static func == (a: CallHold, b: CallHold) -> Bool {
        a.lastSignalAt == b.lastSignalAt && a.recorder == b.recorder && a.reason == b.reason
            && a.lastSignal == b.lastSignal
            && a.runs.mapValues { [$0.since, $0.seen] } == b.runs.mapValues { [$0.since, $0.seen] }
    }

    /// Called once a second with every audio process and whether a camera is on. True while on a call. Apps in
    /// `notCalls` (bundle IDs, `NotCallApps`) are left out, as Island itself is.
    public mutating func update(now: Date, processes: [AudioProcessInput], camera: Bool, excluding ownPID: Int32,
                                notCalls: Set<String> = []) -> Bool {
        let others = processes.filter { $0.pid != ownPID && !NotCallApps.contains($0, in: notCalls) }
        for pid in others.filter(\.isRunningInput).map(\.pid) {
            let since = runs[pid].flatMap { now.timeIntervalSince($0.seen) <= Self.gap ? $0.since : nil } ?? now
            runs[pid] = (since, now)
        }
        runs = runs.filter { now.timeIntervalSince($0.value.seen) <= Self.gap }
        let recorders = runs.filter { $0.value.seen == now && now.timeIntervalSince($0.value.since) >= Self.sustained }
            .keys.sorted()
        if let first = recorders.first {
            if !(recorder.map(recorders.contains) ?? false) { recorder = first }
            lastSignalAt = now
            lastSignal = .afterMicrophone
        }
        if camera {
            lastSignalAt = now
            lastSignal = .afterCamera
        }
        if !recorders.isEmpty || camera {
            reason = recorders.isEmpty ? .camera : .recording
            return true
        }
        if let recorder {
            if others.contains(where: { $0.pid == recorder && $0.isRunningOutput }) {
                reason = .recorderPlaying
                return true
            }
            self.recorder = nil
        }
        let holding = lastSignalAt.map { now.timeIntervalSince($0) < Self.hold } ?? false
        reason = holding ? lastSignal : nil
        return holding
    }

    /// "Answer call" on a break screen: a call is about to start, so it holds as if the microphone had been used.
    public mutating func answered(now: Date) {
        lastSignalAt = now
        lastSignal = .afterAnswer
    }
}

public enum MicrophoneUse {
    /// The processes as the call check should see them: with no input device running anywhere
    /// (`kAudioDevicePropertyDeviceIsRunningSomewhere`), none of them records, whatever its own flag says
    /// (2026-12-21: Ardia's helper read as recording for 16 minutes after its call ended).
    public static func recording(_ processes: [AudioProcessInput], anyInputRunning: Bool) -> [AudioProcessInput] {
        guard !anyInputRunning else { return processes }
        return processes.map { var process = $0; process.isRunningInput = false; return process }
    }

    /// True when any process but `ownPID` records from an input: a call or meeting for the smart pause.
    public static func isRecording(_ processes: [AudioProcessInput], excluding ownPID: Int32) -> Bool {
        processes.contains { $0.isRunningInput && $0.pid != ownPID }
    }
}
