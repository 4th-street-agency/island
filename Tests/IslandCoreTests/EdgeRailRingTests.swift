import Foundation
import Testing
@testable import IslandCore

@Suite struct EdgeRailRingTests {
    static let cal: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    static let now = Date(timeIntervalSince1970: 1_794_564_000) // 2026-11-13 10:00 UTC

    static func at(_ hour: Int, _ minute: Int, day: Int = 13) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    static func track(duration: TimeInterval? = 214, elapsed: TimeInterval = 112, playing: Bool = true,
                      title: String = "Song") -> NowPlaying {
        NowPlaying(title: title, artist: "A", album: "B", duration: duration, elapsed: elapsed, timestamp: now,
                   playbackRate: playing ? 1 : 0, isPlaying: playing, processID: nil, artwork: nil)
    }

    static func event(_ id: String, _ start: Date, _ end: Date, link: Bool = true, declined: Bool = false,
                      allDay: Bool = false, others: Bool = true, accepted: Bool = true) -> CalendarItem {
        CalendarItem(id: id, title: id, start: start, end: end, isAllDay: allDay, colorHex: nil,
                     meetingLink: link ? MeetingLink(url: URL(string: "https://meet.google.com/abc-defg-hij")!, provider: .meet) : nil,
                     location: nil, declined: declined, hasOtherAttendees: others, accepted: accepted)
    }

    @Test func minutesAndHours() {
        let cases: [(TimeInterval, String)] = [
            (0, "now"), (-5, "now"), (.nan, "now"), (1, "1m"), (60, "1m"), (61, "2m"), (720, "12m"),
            (3540, "59m"), (3600, "1h"), (7140, "1h"), (7200, "2h"), (1e7, "99h"),
        ]
        for (seconds, text) in cases { #expect(EdgeRailRing.minutesText(seconds) == text) }
    }

    @Test func trackTimes() {
        let cases: [(TimeInterval, String)] = [
            (0, "0:00"), (0.2, "0:01"), (102, "1:42"), (3599, "59:59"), (3600, "1h"), (1e9, "99h"),
            (.nan, "0:00"), (-3, "0:00"),
        ]
        for (seconds, text) in cases { #expect(EdgeRailRing.trackText(seconds) == text) }
    }

    @Test func theMusicRingShowsTimeLeft() throws {
        let ring = try #require(EdgeRailRing.music(Self.track(), now: Self.now))
        #expect(ring.progress == 112.0 / 214)
        #expect(ring.value == "1:42")
        #expect(ring.spoken == "Now Playing, 1:42 left")
        #expect(ring.kind == .music)
        #expect(ring.kind.symbol == "music.note")
        #expect(ring.kind.colorHex == "#FF375F")
        #expect(ring.kind.tool == .media)
        #expect(EdgeRailRing.music(Self.track(playing: false), now: Self.now) == nil)
        #expect(EdgeRailRing.music(nil, now: Self.now) == nil)
        #expect(EdgeRailRing.music(Self.track(title: ""), now: Self.now) == nil)
    }

    @Test func oddTracksStayInBounds() throws {
        for duration in [nil, 0, -4, .infinity, .nan] as [TimeInterval?] {
            let ring = try #require(EdgeRailRing.music(Self.track(duration: duration), now: Self.now))
            #expect(ring.progress == 1)
            #expect(ring.value == "-")
            #expect(ring.spoken == "Now Playing, live")
        }
        let rings = [
            EdgeRailRing.music(Self.track(elapsed: .nan), now: Self.now),
            EdgeRailRing.music(Self.track(elapsed: 9_999), now: Self.now),
            EdgeRailRing.music(Self.track(elapsed: -50), now: Self.now),
            EdgeRailRing.music(Self.track(duration: 10_800, elapsed: 0), now: Self.now),
            EdgeRailRing.music(Self.track(duration: 1e300, elapsed: 0), now: Self.now),
        ].compactMap { $0 }
        #expect(rings.count == 5)
        for ring in rings {
            #expect(ring.progress.isFinite && (0...1).contains(ring.progress))
            #expect(ring.value.count <= 5)
        }
        #expect(rings[3].value == "3h")
        #expect(rings[3].spoken == "Now Playing, 3 hours left")
        #expect(rings[4].value == "99h")
        #expect(rings[4].spoken == "Now Playing, 99 hours left")
        let hour = try #require(EdgeRailRing.music(Self.track(duration: 3600, elapsed: 0), now: Self.now))
        #expect(hour.spoken == "Now Playing, 1 hour left")
    }

    @Test func theCallRingPicksTheRightEvent() throws {
        let now = Self.now, cal = Self.cal
        let soon = Self.event("soon", Self.at(10, 12), Self.at(10, 42))
        let ring = try #require(EdgeRailRing.call([soon], now: now, calendar: cal))
        #expect(ring.progress == 0.8)
        #expect(ring.value == "12m")
        #expect(ring.spoken == "Calendar, call in 12 minutes")
        #expect(ring.kind.symbol == "video.fill")
        #expect(ring.kind.colorHex == "#30D158")
        #expect(ring.kind.tool == .calendar)
        #expect(EdgeRailRing.nextCall([soon], now: now, calendar: cal) == soon)

        let under = Self.event("under", Self.at(9, 50), Self.at(10, 20))
        let busy = try #require(EdgeRailRing.call([soon, under], now: now, calendar: cal))
        #expect(busy.progress == 1)
        #expect(busy.value == "now")
        #expect(busy.spoken == "Calendar, call now")
        #expect(EdgeRailRing.nextCall([soon, under], now: now, calendar: cal) == under)

        let later = Self.event("later", Self.at(11, 30), Self.at(12, 0))
        let far = try #require(EdgeRailRing.call([later], now: now, calendar: cal))
        #expect(far.progress == 0)
        #expect(far.value == "1h")
        #expect(far.spoken == "Calendar, call in 1 hour")

        let two = Self.event("two", Self.at(12, 0), Self.at(12, 30))
        #expect(EdgeRailRing.call([two], now: now, calendar: cal)?.spoken == "Calendar, call in 2 hours")
        let minute = Self.event("minute", now.addingTimeInterval(45), Self.at(10, 30))
        #expect(EdgeRailRing.call([minute], now: now, calendar: cal)?.spoken == "Calendar, call in 1 minute")

        let plain = Self.event("plain", Self.at(10, 5), Self.at(10, 25), link: false)
        let thirty = Self.event("thirty", Self.at(10, 30), Self.at(11, 0))
        #expect(EdgeRailRing.call([plain, thirty], now: now, calendar: cal)?.value == "30m")

        let declined = Self.event("declined", Self.at(10, 5), Self.at(10, 25), declined: true)
        let forty = Self.event("forty", Self.at(10, 40), Self.at(11, 0))
        #expect(EdgeRailRing.call([declined, forty], now: now, calendar: cal)?.value == "40m")

        let tomorrow = Self.event("tomorrow", Self.at(9, 0, day: 14), Self.at(9, 30, day: 14))
        #expect(EdgeRailRing.call([tomorrow], now: now, calendar: cal) == nil)
        let allDay = Self.event("allDay", Self.at(0, 0), Self.at(0, 0, day: 14), allDay: true)
        #expect(EdgeRailRing.call([allDay], now: now, calendar: cal) == nil)
        let ended = Self.event("ended", Self.at(9, 30), Self.at(9, 59))
        #expect(EdgeRailRing.call([ended], now: now, calendar: cal) == nil)
        #expect(EdgeRailRing.call([], now: now, calendar: cal) == nil)
        #expect(EdgeRailRing.nextCall([], now: now, calendar: cal) == nil)
    }

    /// The call ring counts only to what `EventPicker` calls a call (final review of feat/rail-rings, 2026-11-16):
    /// someone else invited, accepted, not declined, at most `longestCall` long, with a link.
    @Test func theCallRingSkipsWhatIsNotACall() throws {
        let now = Self.now, cal = Self.cal
        let soon = Self.event("soon", Self.at(10, 10), Self.at(10, 40))
        let block = Self.event("block", Self.at(8, 0), Self.at(17, 0))
        #expect(EdgeRailRing.nextCall([block, soon], now: now, calendar: cal) == soon)
        #expect(EdgeRailRing.call([block, soon], now: now, calendar: cal)?.value == "10m")

        let solo = Self.event("solo", Self.at(10, 5), Self.at(10, 25), others: false)
        #expect(EdgeRailRing.nextCall([solo, soon], now: now, calendar: cal) == soon)
        let soloNow = Self.event("soloNow", Self.at(9, 50), Self.at(10, 20), others: false)
        #expect(EdgeRailRing.nextCall([soloNow, soon], now: now, calendar: cal) == soon)

        let invite = Self.event("invite", Self.at(10, 5), Self.at(10, 25), accepted: false)
        #expect(EdgeRailRing.nextCall([invite, soon], now: now, calendar: cal) == soon)
        let inviteNow = Self.event("inviteNow", Self.at(9, 50), Self.at(10, 20), accepted: false)
        #expect(EdgeRailRing.nextCall([inviteNow, soon], now: now, calendar: cal) == soon)

        let declinedNow = Self.event("declinedNow", Self.at(9, 50), Self.at(10, 20), declined: true)
        #expect(EdgeRailRing.nextCall([declinedNow, soon], now: now, calendar: cal) == soon)

        let longLater = Self.event("longLater", Self.at(10, 5), Self.at(14, 6))
        #expect(EdgeRailRing.nextCall([longLater, soon], now: now, calendar: cal) == soon)
        let fourHours = Self.event("fourHours", Self.at(10, 5), Self.at(14, 5))
        #expect(EdgeRailRing.nextCall([fourHours, soon], now: now, calendar: cal) == fourHours)
        #expect(EdgeRailRing.nextCall([block, solo, invite, longLater], now: now, calendar: cal) == nil)
    }

    @Test func theBreakRingCountsDown() throws {
        let now = Self.now, cal = Self.cal
        var scheduler = BreakScheduler(settings: BreakSettings(interval: 1200), now: now, calendar: cal)
        let ring = try #require(EdgeRailRing.breaks(scheduler, enabled: true, now: now, calendar: cal))
        #expect(ring.progress == 0)
        #expect(ring.value == "20m")
        #expect(ring.spoken == "Breaks, next break in 20 minutes")
        #expect(ring.kind.symbol == IslandSymbols.screenBreak)
        #expect(ring.kind.colorHex == "#FFD60A")
        #expect(ring.kind.tool == .breaks)
        #expect(EdgeRailRing.breaks(scheduler, enabled: false, now: now, calendar: cal) == nil)

        var paused = scheduler
        paused.pause(until: now + 600, now: now)
        let kept = try #require(EdgeRailRing.breaks(paused, enabled: true, now: now, calendar: cal))
        #expect(kept.value == "20m")
        var day = scheduler
        day.pause(until: BreakScheduler.morningAfter(now, calendar: cal), now: now)
        #expect(EdgeRailRing.breaks(day, enabled: true, now: now, calendar: cal) == nil)

        var running = scheduler
        running.setFocus(780)
        let part = try #require(EdgeRailRing.breaks(running, enabled: true, now: now, calendar: cal))
        #expect(part.progress == 0.65)
        #expect(part.value == "7m")

        _ = scheduler.startNow(now: now)
        let onBreak = try #require(EdgeRailRing.breaks(scheduler, enabled: true, now: now, calendar: cal))
        #expect(onBreak.progress == 1)
        #expect(onBreak.value == "now")
        #expect(onBreak.spoken == "Breaks, break now")

        var counting = BreakScheduler(settings: BreakSettings(interval: 1200), now: now, calendar: cal)
        var clock = now
        for _ in 0..<1190 {
            clock += 1
            _ = counting.tick(now: clock, input: BreakInput(secondsSinceInput: 0, secondsSinceTyping: 1000))
        }
        guard case .countdown = counting.phase else { Issue.record("not counting down"); return }
        let down = try #require(EdgeRailRing.breaks(counting, enabled: true, now: clock, calendar: cal))
        #expect(down.progress == 1)
        #expect(down.value == "now")
    }

    @Test func currentKeepsRingOrder() {
        let now = Self.now, cal = Self.cal
        let scheduler = BreakScheduler(settings: BreakSettings(interval: 1200), now: now, calendar: cal)
        let call = Self.event("soon", Self.at(10, 12), Self.at(10, 42))
        let all = EdgeRailRing.current(track: Self.track(), events: [call], breaks: scheduler, breaksEnabled: true,
                                       now: now, calendar: cal)
        #expect(all.map(\.kind) == [.music, .call, .breaks])
        let onlyBreaks = EdgeRailRing.current(track: nil, events: [], breaks: scheduler, breaksEnabled: true,
                                              now: now, calendar: cal)
        #expect(onlyBreaks.map(\.kind) == [.breaks])
        let none = EdgeRailRing.current(track: nil, events: [], breaks: scheduler, breaksEnabled: false,
                                        now: now, calendar: cal)
        #expect(none.isEmpty)
    }

    @Test func heldRingsKeepTheirRowsUntilRest() throws {
        let now = Self.now, cal = Self.cal
        let scheduler = BreakScheduler(settings: BreakSettings(interval: 1200), now: now, calendar: cal)
        var later = scheduler
        later.setFocus(600)
        let music = try #require(EdgeRailRing.music(Self.track(), now: now))
        let breaks = try #require(EdgeRailRing.breaks(scheduler, enabled: true, now: now, calendar: cal))
        let breaks2 = try #require(EdgeRailRing.breaks(later, enabled: true, now: now, calendar: cal))
        let call = try #require(EdgeRailRing.call([Self.event("soon", Self.at(10, 12), Self.at(10, 42))],
                                                  now: now, calendar: cal))
        #expect(EdgeRailRing.held([music, breaks], fresh: [breaks2, call]) == [music, breaks2])
        #expect(EdgeRailRing.held([], fresh: [call]).isEmpty)
    }

    /// Two shown kinds going stale at once both keep their last values, in their rows (final review of
    /// feat/rail-rings, 2026-11-16).
    @Test func heldRingsKeepEveryStaleKind() throws {
        let now = Self.now, cal = Self.cal
        let scheduler = BreakScheduler(settings: BreakSettings(interval: 1200), now: now, calendar: cal)
        var later = scheduler
        later.setFocus(600)
        let music = try #require(EdgeRailRing.music(Self.track(), now: now))
        let call = try #require(EdgeRailRing.call([Self.event("soon", Self.at(10, 12), Self.at(10, 42))],
                                                  now: now, calendar: cal))
        let breaks = try #require(EdgeRailRing.breaks(scheduler, enabled: true, now: now, calendar: cal))
        let breaks2 = try #require(EdgeRailRing.breaks(later, enabled: true, now: now, calendar: cal))
        #expect(EdgeRailRing.held([music, call, breaks], fresh: [breaks2]) == [music, call, breaks2])
        #expect(EdgeRailRing.held([music, call, breaks], fresh: []) == [music, call, breaks])
        #expect(EdgeRailRing.held([music, call], fresh: [breaks2]) == [music, call])
    }

    /// The ring rows stay held from the moment the rail opens, is pressed or is placed until a close has settled:
    /// the tools' fade, the wait before the body shrinks and `railClose` (final review of feat/rail-rings,
    /// 2026-11-16, a song paused from the Now Playing card made the rows jump while the body was still open).
    @Test func theLayoutHoldsUntilTheCloseHasSettled() throws {
        let settle = EdgeRailMotion.closeSettled
        #expect(settle == EdgeRailMotion.toolsOut + EdgeRailMotion.shrinkDelay + IslandMotion.railClose.settleTime)
        #expect(settle > 0.45 && settle < 0.55)
        let closed: TimeInterval = 100
        #expect(EdgeRailRing.holdsLayout(open: true, pressed: false, placing: false, closedAt: nil, now: closed))
        #expect(EdgeRailRing.holdsLayout(open: false, pressed: true, placing: false, closedAt: nil, now: closed))
        #expect(EdgeRailRing.holdsLayout(open: false, pressed: false, placing: true, closedAt: nil, now: closed))
        #expect(EdgeRailRing.holdsLayout(open: false, pressed: false, placing: false, closedAt: closed, now: closed))
        #expect(EdgeRailRing.holdsLayout(open: false, pressed: false, placing: false, closedAt: closed,
                                         now: closed + settle - 0.01))
        #expect(!EdgeRailRing.holdsLayout(open: false, pressed: false, placing: false, closedAt: closed,
                                          now: closed + settle))
        #expect(!EdgeRailRing.holdsLayout(open: false, pressed: false, placing: false, closedAt: closed, now: closed + 5))
        #expect(!EdgeRailRing.holdsLayout(open: false, pressed: false, placing: false, closedAt: nil, now: closed))
        // Open again inside the settle, the hold is the open rail's.
        #expect(EdgeRailRing.holdsLayout(open: true, pressed: false, placing: false, closedAt: closed, now: closed + 5))

        let now = Self.now, cal = Self.cal
        let scheduler = BreakScheduler(settings: BreakSettings(interval: 1200), now: now, calendar: cal)
        var later = scheduler
        later.setFocus(600)
        let music = try #require(EdgeRailRing.music(Self.track(), now: now))
        let breaks = try #require(EdgeRailRing.breaks(scheduler, enabled: true, now: now, calendar: cal))
        let breaks2 = try #require(EdgeRailRing.breaks(later, enabled: true, now: now, calendar: cal))
        #expect(EdgeRailRing.shown(current: [music, breaks], fresh: [breaks2], holding: true) == [music, breaks2])
        #expect(EdgeRailRing.shown(current: [music, breaks], fresh: [breaks2], holding: false) == [breaks2])
        #expect(EdgeRailRing.shown(current: [breaks], fresh: [music, breaks2], holding: true) == [breaks2])
        #expect(EdgeRailRing.shown(current: [breaks], fresh: [music, breaks2], holding: false) == [music, breaks2])
    }
}
