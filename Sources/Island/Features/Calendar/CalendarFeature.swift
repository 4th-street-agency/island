import AppKit
import EventKit
import IslandCore

@MainActor
final class CalendarFeature: ObservableObject, IslandFeature {
    enum Access { case unknown, granted, denied }

    @Published private(set) var events: [CalendarItem] = []
    @Published private(set) var access: Access = .unknown
    /// Every event calendar, grouped by account, for the Settings filter.
    @Published private(set) var calendarGroups: [CalendarGroup] = []

    struct CalendarChoice: Identifiable {
        let id: String
        let title: String
        let color: NSColor
        let shown: Bool
    }

    struct CalendarGroup: Identifiable {
        let id: String
        let account: String
        let calendars: [CalendarChoice]
    }

    private let hub: ActivityHub
    private let store = EKEventStore()
    private var running = false
    private var changeObserver: NSObjectProtocol?
    private var lastFetch = Date.distantPast
    private var appliedHidden: String?
    /// A request is waiting on the macOS prompt, so a second one is not started.
    private var asking = false

    init(hub: ActivityHub) {
        self.hub = hub
        hub.everySecond { [weak self] now in self?.tick(now) }
    }

    var upcoming: [CalendarItem] { EventPicker.upcoming(events, now: Date()) }

    /// `island://debug?demo=call` (rail rings, 2026-11-13, debug only like `demo=media`): a stand-in call for the
    /// rail's call ring, so the ring can be checked without a calendar. Only the rail reads it: it never joins
    /// `events`, so the breaks' call pause, the countdown and the Calendar card do not see it.
    @Published private(set) var demoEvents: [CalendarItem] = []
    private var demoExpiry: DispatchWorkItem?

    /// One stand-in call starting `startsIn` seconds from now (0 is under way): "Design review", 30 minutes, a Meet
    /// link, others invited and accepted. Gone after 20 s, like the media demo.
    func showDemoCall(startsIn: TimeInterval) {
        let start = Date().addingTimeInterval(startsIn.isFinite ? max(0, startsIn) : 0)
        let link = URL(string: "https://meet.google.com/abc-defg-hij").map { MeetingLink(url: $0, provider: .meet) }
        demoEvents = [CalendarItem(id: "demo.call", title: "Design review", start: start,
                                   end: start.addingTimeInterval(30 * 60), isAllDay: false, colorHex: nil,
                                   meetingLink: link, location: nil, hasOtherAttendees: true, accepted: true)]
        demoExpiry?.cancel()
        let expiry = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.clearDemoCall() } }
        demoExpiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: expiry)
    }

    func clearDemoCall() {
        demoExpiry?.cancel()
        demoExpiry = nil
        demoEvents = []
    }

    /// Offscreen Settings renders only (`SettingsSnapshots`): demo calendars, as if access were granted.
    func showPreview(_ groups: [CalendarGroup]) {
        access = .granted
        calendarGroups = groups
    }

    func syncWithPrefs() {
        let enabled = Prefs.on(.calendarEnabled, .calendar)
        if enabled, !running {
            running = true
            requestAccess()
        } else if enabled, running, appliedHidden != Prefs.string(.calendarHidden) {
            reload()
        } else if !enabled, running {
            running = false
            events = []
            if let changeObserver { NotificationCenter.default.removeObserver(changeObserver) }
            changeObserver = nil
            hub.send(.remove(id: "meeting"))
        }
    }

    func requestAccess() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            granted()
        case .notDetermined:
            // Held on a fresh install until the tour's Grant button: not running, so the release starts it again.
            guard !PermissionGate.holds(.calendar) else {
                running = false
                return
            }
            ask()
        default:
            access = .denied
        }
    }

    /// The tour's Grant button: asks macOS now, even with the countdown turned off.
    func askForAccess() {
        PermissionGate.release(.calendar)
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined { ask() }
    }

    private func ask() {
        guard !asking else { return }
        asking = true
        store.requestFullAccessToEvents { [weak self] ok, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.asking = false
                    if !ok { self.access = .denied } else if self.running { self.granted() }
                }
            }
        }
    }

    func join(_ item: CalendarItem) {
        guard let url = item.meetingLink?.url else { return }
        NSWorkspace.shared.open(url)
        KeyboardHandBack.now()
    }

    /// Shows or hides one calendar everywhere Island reads events (Up next, Calendar tab, meeting countdown).
    func setShown(_ id: String, _ shown: Bool) {
        let hidden = CalendarFilter.setting(id, shown: shown, in: CalendarFilter.decode(Prefs.string(.calendarHidden)))
        Prefs.set(CalendarFilter.encode(hidden), .calendarHidden)
    }

    func openCalendarApp() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
        KeyboardHandBack.now()
    }

    func openPrivacy() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
        KeyboardHandBack.now()
    }

    private func granted() {
        access = .granted
        if changeObserver == nil {
            changeObserver = NotificationCenter.default.addObserver(
                forName: .EKEventStoreChanged, object: store, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.reload() } }
        }
        reload()
    }

    private func reload() {
        guard running, access == .granted else { return }
        let now = Date()
        let storedHidden = Prefs.string(.calendarHidden)
        let hidden = CalendarFilter.decode(storedHidden)
        let all = store.calendars(for: .event)
        let shownIDs = Set(CalendarFilter.visible(all.map(\.calendarIdentifier), hidden: hidden))
        let shown = all.filter { shownIDs.contains($0.calendarIdentifier) }
        calendarGroups = Dictionary(grouping: all) { $0.source?.title ?? "Other" }
            .map { account, calendars in
                CalendarGroup(id: account, account: account, calendars: calendars
                    .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
                    .map { CalendarChoice(id: $0.calendarIdentifier, title: $0.title, color: $0.color,
                                          shown: !hidden.contains($0.calendarIdentifier)) })
            }
            .sorted { $0.account.localizedCaseInsensitiveCompare($1.account) == .orderedAscending }
        if shown.isEmpty {
            // Passing an empty list to EventKit would mean "every calendar", the opposite of what was asked.
            events = []
        } else {
            let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-3600),
                                                     end: now.addingTimeInterval(36 * 3600), calendars: shown)
            events = store.events(matching: predicate).map(Self.item(from:))
        }
        appliedHidden = storedHidden
        lastFetch = now
        tick(now)
    }

    private func tick(_ now: Date) {
        guard running, access == .granted else { return }
        if now.timeIntervalSince(lastFetch) > 300 { reload(); return }
        let lead = TimeInterval(Prefs.int(.calendarLeadMinutes) * 60)
        if let target = EventPicker.countdownTarget(events, now: now, lead: lead) {
            hub.send(.upsert(LiveActivity(
                id: "meeting", kind: .meeting, presentation: .compactWide,
                startedAt: target.start.addingTimeInterval(-lead), title: target.title,
                subtitle: CountdownText.until(target.start, now: now),
                symbol: target.meetingLink == nil ? "calendar" : "video.fill",
                tintHex: target.colorHex ?? "#FF9F0A")))
        } else {
            hub.send(.remove(id: "meeting"))
        }
    }

    static func item(from event: EKEvent) -> CalendarItem {
        let attendees = event.attendees ?? []
        let me = attendees.first(where: \.isCurrentUser)
        return CalendarItem(
            id: event.eventIdentifier ?? UUID().uuidString,
            title: event.title ?? "Untitled",
            start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
            colorHex: event.calendar.flatMap { legibleHex(for: $0.color) },
            meetingLink: MeetingLinkExtractor.firstLink(in: [event.url?.absoluteString, event.location, event.notes]),
            location: event.location,
            declined: me?.participantStatus == .declined,
            // For the break pause: someone else is in it, and the user accepted it or organized it.
            hasOtherAttendees: attendees.contains { !$0.isCurrentUser },
            accepted: event.organizer?.isCurrentUser == true || me?.participantStatus == .accepted)
    }

    /// Calendar colors can be too dark to read on black; keep the hue, lift the brightness.
    static func legibleHex(for color: NSColor) -> String? {
        guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
        let tint = TintMath.legibleTint(red: Double(rgb.redComponent), green: Double(rgb.greenComponent), blue: Double(rgb.blueComponent))
        guard let out = NSColor(hue: tint.hue, saturation: tint.saturation, brightness: tint.brightness, alpha: 1)
            .usingColorSpace(.sRGB) else { return nil }
        return String(format: "#%02X%02X%02X", Int((out.redComponent * 255).rounded()),
                      Int((out.greenComponent * 255).rounded()), Int((out.blueComponent * 255).rounded()))
    }
}
