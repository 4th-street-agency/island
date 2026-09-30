import Foundation

/// How hard a break is to get out of: Casual shows Skip at once, Balanced after a few seconds, Hardcore never.
public enum BreakEnforcement: String, CaseIterable, Sendable {
    case casual, balanced, hardcore
}

public enum BreakKind: String, Sendable {
    case short, long
}

/// Why the focus count is stopped. Meetings and full screen come from the app each tick; a manual pause is kept
/// by the scheduler itself (`pause(until:now:)`).
public enum BreakPauseReason: Equatable, Sendable {
    case none, meeting, fullScreen
    case manual(until: Date)
}

/// Every length is in seconds. The defaults are Isaac's LookAway setup (spec 5.1).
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
    /// No input for this long stops the focus count.
    public var idleStop: TimeInterval
    public var waitForTyping: Bool
    /// A due break starts once this long passes with no key or drag input...
    public var typingQuiet: TimeInterval
    /// ...or after waiting this long at most.
    public var typingMaxWait: TimeInterval
    /// How much longer a due break waits after a pause ends.
    public var smartPauseCooldown: TimeInterval

    public init(interval: TimeInterval = 1200, shortDuration: TimeInterval = 45, longBreaksEnabled: Bool = true,
                longEvery: Int = 4, longDuration: TimeInterval = 180, enforcement: BreakEnforcement = .balanced,
                snoozesPerDay: Int? = nil, countdownLead: TimeInterval = 10, idleStop: TimeInterval = 120,
                waitForTyping: Bool = true, typingQuiet: TimeInterval = 2, typingMaxWait: TimeInterval = 60,
                smartPauseCooldown: TimeInterval = 60) {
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

public enum BreakEvent: Equatable, Sendable {
    case countdownStarted(secondsLeft: Int)
    case breakStarted(kind: BreakKind, duration: TimeInterval)
    /// `taken` is false when the break was skipped or postponed.
    case breakEnded(taken: Bool)
    /// Two skipped or postponed breaks in a row; minutes since the last break taken.
    case overtime(minutes: Int)
}

public enum BreakPhase: Equatable, Sendable {
    case focusing
    case countdown(until: Date)
    /// The break is due but Isaac is typing or dragging.
    case waitingForTyping(since: Date)
    case onBreak(kind: BreakKind, endsAt: Date)
    case paused(BreakPauseReason)
}

/// The screen break clock. Pure: the app calls `tick(now:input:)` once a second with what it sensed and acts on
/// the events returned; the actions (start, postpone, skip, pause) return events the same way.
///
/// Focus counts one second per tick while Isaac is using the Mac. The break is due at `interval` of focus (later
/// when postponed); a countdown runs for `countdownLead` before it. Being away at least as long as the upcoming
/// break counts as taking it. Break numbers count from 1 and pick short or long (`BreakSettings.kind(ofBreak:)`);
/// a taken, skipped or naturally taken break advances the number, a postponed one does not.
public struct BreakScheduler: Equatable, Sendable {
    /// How long a Balanced break runs before Skip is allowed.
    public static let balancedSkipDelay: TimeInterval = 5
    /// Skipped or postponed breaks in a row before the overtime nudge.
    public static let overtimeMisses = 2

    public var settings: BreakSettings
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
    /// Focus at which the break is due, when postponed past `settings.interval`.
    private var postponedDue: TimeInterval?
    /// When the current break began; nil outside a break.
    public private(set) var breakStartedAt: Date?
    private var overtimeFired = false
    private var day: Date
    private let calendar: Calendar

    public init(settings: BreakSettings = BreakSettings(), now: Date, calendar: Calendar = .current) {
        self.settings = settings
        self.calendar = calendar
        lastBreakAt = now
        day = calendar.startOfDay(for: now)
    }

    public var upcomingKind: BreakKind { settings.kind(ofBreak: breakNumber) }
    public var upcomingDuration: TimeInterval { settings.duration(of: upcomingKind) }

    private var dueFocus: TimeInterval { postponedDue ?? settings.interval }

    /// Focus time left before the break is due.
    public var focusUntilBreak: TimeInterval { max(0, dueFocus - focusSeconds) }

    /// nil is unlimited.
    public var snoozesLeft: Int? { settings.snoozesPerDay.map { max(0, $0 - snoozesToday) } }
    public var canPostpone: Bool { snoozesLeft.map { $0 > 0 } ?? true }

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

    public mutating func tick(now: Date, input: BreakInput) -> [BreakEvent] {
        rollDay(now)
        if case .onBreak(_, let endsAt) = phase {
            return now >= endsAt ? finish(now) : []
        }

        let reason = pauseReason(now: now, input: input)
        if reason != .none {
            // Cancels a countdown or a wait for typing; focus holds where it is.
            phase = .paused(reason)
            return []
        }
        if case .paused = phase {
            phase = .focusing
            cooldownUntil = now.addingTimeInterval(settings.smartPauseCooldown)
        }

        // Away time only counts once per absence, and never the idle time that ran through a break.
        let idleSince = now.addingTimeInterval(-input.secondsSinceInput)
        let freshIdle = idleSince >= lastBreakAt
        if freshIdle && input.secondsSinceInput >= upcomingDuration {
            // Away long enough: as if the break happened, without an event.
            taken(now)
            return []
        }
        if freshIdle && input.secondsSinceInput < settings.idleStop { focusSeconds += 1 }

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
    public mutating func startNow(now: Date, duration: TimeInterval? = nil) -> [BreakEvent] {
        isOnBreak ? [] : begin(now, duration: duration)
    }

    /// Ends the current break as taken (the debug route; the break normally ends on its own).
    @discardableResult
    public mutating func endBreak(now: Date) -> [BreakEvent] {
        isOnBreak ? finish(now) : []
    }

    /// A snooze: ends a break in progress (not taken) and moves the break `seconds` of focus later. nil when the
    /// day's snoozes are used up, and then nothing changes. Only a break that is due or on screen (countdown,
    /// waiting for typing, on break) counts as a miss; postponing earlier just moves the next one.
    @discardableResult
    public mutating func postpone(_ seconds: TimeInterval, now: Date) -> [BreakEvent]? {
        rollDay(now)
        guard canPostpone else { return nil }
        snoozesToday += 1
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
        postponedDue = max(dueFocus, focusSeconds) + seconds
        return isMiss ? events + missed(now) : events
    }

    /// Ends the current break, not taken, when enforcement allows it. The break number advances.
    @discardableResult
    public mutating func skip(now: Date) -> [BreakEvent] {
        guard canSkip(now: now) else { return [] }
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
        return input.pausedReason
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
        cooldownUntil = nil
        return [.breakStarted(kind: kind, duration: duration)]
    }

    private mutating func finish(_ now: Date) -> [BreakEvent] {
        taken(now)
        return [.breakEnded(taken: true)]
    }

    private mutating func taken(_ now: Date) {
        resetForNextBreak()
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
        cooldownUntil = nil
    }

    private mutating func missed(_ now: Date) -> [BreakEvent] {
        consecutiveMisses += 1
        guard consecutiveMisses >= Self.overtimeMisses, !overtimeFired else { return [] }
        overtimeFired = true
        return [.overtime(minutes: Int(now.timeIntervalSince(lastBreakAt) / 60))]
    }

    private mutating func rollDay(_ now: Date) {
        let today = calendar.startOfDay(for: now)
        guard today != day else { return }
        day = today
        skippedToday = 0
        snoozesToday = 0
    }
}
