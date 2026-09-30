import Foundation
import Testing
@testable import IslandCore

@Suite struct MeetingTests {
    let now = Date(timeIntervalSince1970: 1_790_000_000)

    func item(_ id: String, start: TimeInterval, length: TimeInterval = 1800, allDay: Bool = false) -> CalendarItem {
        CalendarItem(id: id, title: id, start: now + start, end: now + start + length, isAllDay: allDay,
                     colorHex: nil, meetingLink: nil, location: nil)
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

    @Test func countdownRunsFromLeadTimeUntilFiveMinutesIn() {
        let items = [item("standup", start: 240)]
        #expect(EventPicker.countdownTarget(items, now: now, lead: 300)?.id == "standup")
        #expect(EventPicker.countdownTarget(items, now: now - 120, lead: 300) == nil)
        #expect(EventPicker.countdownTarget(items, now: now + 240 + 200, lead: 300)?.id == "standup")
        #expect(EventPicker.countdownTarget(items, now: now + 240 + 301, lead: 300) == nil)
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
