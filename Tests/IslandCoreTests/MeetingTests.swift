import Foundation
import Testing
@testable import IslandCore

@Suite struct MeetingTests {
    let now = Date(timeIntervalSince1970: 1_790_000_000)

    func item(_ id: String, start: TimeInterval, length: TimeInterval = 1800, allDay: Bool = false,
              joinable: Bool = false) -> CalendarItem {
        CalendarItem(id: id, title: id, start: now + start, end: now + start + length, isAllDay: allDay, colorHex: nil,
                     meetingLink: joinable ? MeetingLink(url: URL(string: "https://zoom.us/j/\(id)")!, provider: .zoom) : nil,
                     location: nil)
    }

    @Test func findsZoomInsideHTMLNotes() throws {
        let notes = #"<p>Join: <a href="https://us02web.zoom.us/j/8123456789?pwd=abc">link</a></p>"#
        let link = try #require(MeetingLinkExtractor.firstLink(in: [nil, "Room 4", notes]))
        #expect(link.provider == .zoom)
        #expect(link.url.absoluteString == "https://us02web.zoom.us/j/8123456789?pwd=abc")
        #expect(link.joinLabel == "Join Zoom")
    }

    @Test func findsMeetAndTeams() throws {
        let meet = try #require(MeetingLinkExtractor.firstLink(in: ["https://meet.google.com/abc-defg-hij"]))
        #expect(meet.provider == .meet)
        let teams = try #require(MeetingLinkExtractor.firstLink(in: ["Click https://teams.microsoft.com/l/meetup-join/19%3ameeting_x now"]))
        #expect(teams.provider == .teams)
        #expect(teams.url.absoluteString == "https://teams.microsoft.com/l/meetup-join/19%3ameeting_x")
    }

    @Test func noLinkMeansNil() {
        #expect(MeetingLinkExtractor.firstLink(in: ["Coffee at Spyhouse", nil]) == nil)
    }

    @Test func upcomingSkipsAllDayFinishedAndFarAway() {
        let items = [item("done", start: -3600), item("allday", start: 60, allDay: true),
                     item("soon", start: 600), item("now", start: -300), item("tomorrow", start: 30 * 3600)]
        #expect(EventPicker.upcoming(items, now: now).map(\.id) == ["now", "soon"])
    }

    @Test func nextSkipsTheMeetingAlreadyInProgress() {
        let items = [item("done", start: -3600), item("now", start: -300), item("allday", start: 60, allDay: true),
                     item("later", start: 1800), item("soon", start: 600), item("tomorrow", start: 30 * 3600)]
        #expect(EventPicker.next(items, now: now).map(\.id) == ["soon", "later"])
    }

    /// 2026-10-01: a meeting that has started stays in the Calendar tab (with Join), first; Up next still skips it.
    @Test func calendarTabKeepsTheMeetingInProgressFirstAndUpNextSkipsIt() {
        let items = [item("done", start: -3600), item("later", start: 1800), item("now", start: -300),
                     item("allday", start: 60, allDay: true), item("soon", start: 600), item("evening", start: 4 * 3600),
                     item("tomorrow", start: 30 * 3600)]
        #expect(EventPicker.calendarTab(items, now: now, limit: 3).map(\.id) == ["now", "soon", "later"])
        #expect(EventPicker.next(items, now: now).first?.id == "soon")
        #expect(EventPicker.calendarTab(items, now: now, limit: 5).map(\.id) == ["now", "soon", "later", "evening"])
    }

    @Test func twoMeetingsInProgressBothStayEarliestFirst() {
        let items = [item("b", start: -120), item("a", start: -900), item("c", start: 900)]
        #expect(EventPicker.calendarTab(items, now: now, limit: 3).map(\.id) == ["a", "b", "c"])
    }

    /// Isaac 2026-10-01: among meetings in progress, the ones that can be joined come first, then by start time.
    /// Meetings still to come keep start time order, link or not.
    @Test func joinableMeetingsInProgressComeFirst() {
        let items = [item("early", start: -1500), item("zoom", start: -300, joinable: true),
                     item("meet", start: -900, joinable: true), item("next", start: 600),
                     item("nextZoom", start: 1200, joinable: true)]
        #expect(EventPicker.calendarTab(items, now: now, limit: 5).map(\.id) == ["meet", "zoom", "early", "next", "nextZoom"])
        #expect(EventPicker.calendarTab(items, now: now, limit: 2).map(\.id) == ["meet", "zoom"])
    }

    @Test func aMeetingLeavesTheTabWhenItEnds() {
        let items = [item("now", start: -300, length: 600), item("soon", start: 600)]
        #expect(EventPicker.calendarTab(items, now: now + 299, limit: 3).map(\.id) == ["now", "soon"])
        #expect(EventPicker.calendarTab(items, now: now + 300, limit: 3).map(\.id) == ["soon"])
    }

    @Test func elapsedShareOfAMeetingInProgress() {
        let meeting = item("now", start: -450, length: 1800)
        #expect(EventPicker.elapsed(meeting, now: now) == 0.25)
        #expect(EventPicker.elapsed(item("soon", start: 600), now: now) == nil)
        #expect(EventPicker.elapsed(item("done", start: -3600), now: now) == nil)
    }

    @Test func countdownRunsFromLeadTimeUntilFiveMinutesIn() {
        let items = [item("standup", start: 240)]
        #expect(EventPicker.countdownTarget(items, now: now, lead: 300)?.id == "standup")
        #expect(EventPicker.countdownTarget(items, now: now - 120, lead: 300) == nil)
        #expect(EventPicker.countdownTarget(items, now: now + 240 + 200, lead: 300)?.id == "standup")
        #expect(EventPicker.countdownTarget(items, now: now + 240 + 301, lead: 300) == nil)
    }

    /// Stress test 2026-10-30: the next meeting is what to get ready for, not the one already under way.
    @Test func theCountdownShowsTheMeetingNotYetStartedAheadOfOneUnderWay() {
        let items = [item("running", start: -120), item("next", start: 180)]
        #expect(EventPicker.countdownTarget(items, now: now, lead: 300)?.id == "next")
        // With nothing else coming, the one under way still shows for its first five minutes.
        #expect(EventPicker.countdownTarget([item("running", start: -120)], now: now, lead: 300)?.id == "running")
    }

    @Test func countdownText() {
        #expect(CountdownText.until(now + 240, now: now) == "in 4 min")
        #expect(CountdownText.until(now + 30, now: now) == "in 30s")
        #expect(CountdownText.until(now, now: now) == "now")
        #expect(CountdownText.until(now - 10, now: now) == "now")
        #expect(CountdownText.until(now + 3600, now: now) == "in 1 hr")
        #expect(CountdownText.until(now + 5400, now: now) == "in 1 hr 30 min")
    }
}

@Suite struct CalendarFilterTests {
    @Test func newCalendarsAreShownUntilTurnedOff() {
        let hidden = CalendarFilter.decode("work-id")
        #expect(CalendarFilter.visible(["personal-id", "work-id", "new-id"], hidden: hidden) == ["personal-id", "new-id"])
    }

    @Test func togglingUpdatesTheStoredList() {
        var hidden = CalendarFilter.decode("")
        hidden = CalendarFilter.setting("work-id", shown: false, in: hidden)
        hidden = CalendarFilter.setting("family-id", shown: false, in: hidden)
        hidden = CalendarFilter.setting("work-id", shown: true, in: hidden)
        #expect(CalendarFilter.encode(hidden) == "family-id")
        #expect(CalendarFilter.decode(CalendarFilter.encode(["b", "a"])) == ["a", "b"])
    }

    @Test func hidingEveryCalendarLeavesNothing() {
        #expect(CalendarFilter.visible(["a", "b"], hidden: ["a", "b"]).isEmpty)
    }
}
