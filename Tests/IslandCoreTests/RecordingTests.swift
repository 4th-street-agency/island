import CoreGraphics
import Foundation
import Testing
@testable import IslandCore

/// Island Capture piece 4, screen recording (2026-10-26 spec).
@Suite struct RecordingTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 1_000)

    @Test func aRecordingCountsDownThenRuns() {
        var machine = RecordingMachine()
        #expect(machine.phase == .idle)
        machine.start(now: t0, countdown: 3)
        #expect(machine.phase == .countdown(endsAt: t0.addingTimeInterval(3)))
        #expect(machine.tick(now: t0.addingTimeInterval(2)) == nil)
        #expect(machine.tick(now: t0.addingTimeInterval(3)) == .begin)
        #expect(machine.phase == .recording(startedAt: t0.addingTimeInterval(3)))
        #expect(machine.tick(now: t0.addingTimeInterval(9)) == nil)
        #expect(machine.stop(now: t0.addingTimeInterval(45)) == .end(duration: 42))
        #expect(machine.phase == .finishing)
        machine.finished()
        #expect(machine.phase == .idle)
    }

    @Test func stoppingDuringTheCountdownCancels() {
        var machine = RecordingMachine()
        machine.start(now: t0, countdown: 3)
        #expect(machine.stop(now: t0.addingTimeInterval(1)) == .cancelled)
        #expect(machine.phase == .idle)
    }

    @Test func stoppingWhenNothingRunsDoesNothing() {
        var machine = RecordingMachine()
        #expect(machine.stop(now: t0) == nil)
        machine.start(now: t0, countdown: 0)
        #expect(machine.tick(now: t0) == .begin)
        _ = machine.stop(now: t0.addingTimeInterval(1))
        #expect(machine.stop(now: t0.addingTimeInterval(2)) == nil)
        // A second start while one runs is ignored.
        var busy = RecordingMachine()
        busy.start(now: t0, countdown: 3)
        busy.start(now: t0.addingTimeInterval(1), countdown: 3)
        #expect(busy.phase == .countdown(endsAt: t0.addingTimeInterval(3)))
    }

    @Test func theFileIsThePointSizeInEvenPixels() {
        #expect(RecordingSize.pixels(forPoints: CGSize(width: 2560, height: 1440)) == RecordingSize(width: 2560, height: 1440))
        #expect(RecordingSize.pixels(forPoints: CGSize(width: 1710.5, height: 1107)) == RecordingSize(width: 1710, height: 1108))
        #expect(RecordingSize.pixels(forPoints: CGSize(width: 1, height: 0)) == RecordingSize(width: 2, height: 2))
    }

    @Test func recordingsAreNamedLikeCaptures() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        let date = calendar.date(from: DateComponents(year: 2026, month: 10, day: 26, hour: 10, minute: 3, second: 22))!
        #expect(RecordingNaming.trayName(at: date, calendar: calendar) == "Island Recording 2026-10-26 at 10.03.22.mp4")
    }

    @Test func elapsedTimeReadsLikeAClock() {
        #expect(RecordingText.elapsed(7) == "0:07")
        #expect(RecordingText.elapsed(102) == "1:42")
        #expect(RecordingText.elapsed(3723) == "1:02:03")
        #expect(RecordingText.elapsed(-1) == "0:00")
    }

    @Test func theCardSaysHowLongAndHowBig() {
        #expect(RecordingText.detail(duration: 102, bytes: 24_000_000, copied: true) == "1:42 · 24 MB · Copied")
        #expect(RecordingText.detail(duration: 7, bytes: 400_000, copied: false) == "0:07 · 0.4 MB")
        #expect(RecordingText.detail(duration: 7, bytes: 400_000, copied: false).contains("\u{2014}") == false)
    }

    @Test func theRecordShortcutIsOptionShift7() {
        #expect(CaptureAction.allCases.last == .record)
        #expect(CaptureShortcut.defaultFor(.record).display == "⌥⇧7")
        #expect(PrefKey.captureShortcut(for: .record) == .captureShortcutRecord)
        for key in [PrefKey.captureRecordMicrophone, .captureRecordSystemAudio, .captureRecordCamera, .captureShortcutRecord] {
            #expect(SettingsPage.placement(of: key) == .control(.capture))
        }
        #expect(SettingsPage.placement(of: .captureBubbleOrigin) == .stored(.capture))
    }
}
