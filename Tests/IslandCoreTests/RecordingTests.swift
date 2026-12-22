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
        #expect(machine.phase == .starting)
        #expect(machine.started(now: t0.addingTimeInterval(3.2)) == nil)
        #expect(machine.phase == .recording(startedAt: t0.addingTimeInterval(3.2)))
        #expect(machine.tick(now: t0.addingTimeInterval(9)) == nil)
        #expect(machine.stop(now: t0.addingTimeInterval(45.2)) == .end(duration: 42))
        #expect(machine.phase == .finishing)
        machine.finished()
        #expect(machine.phase == .idle)
    }

    /// Final review C1: a stop while the recorder is still starting waits for it, then stops it at once, so nothing
    /// is left recording with no way to stop it.
    @Test func aStopWhileStartingStopsOnceStarted() {
        var machine = RecordingMachine()
        machine.start(now: t0, countdown: 0)
        #expect(machine.tick(now: t0) == .begin)
        #expect(machine.stop(now: t0.addingTimeInterval(0.1)) == nil)
        #expect(machine.phase == .stopRequested)
        #expect(machine.started(now: t0.addingTimeInterval(0.4)) == .end(duration: 0))
        #expect(machine.phase == .finishing)
    }

    @Test func aFailedStartGoesBackToIdle() {
        var machine = RecordingMachine()
        machine.start(now: t0, countdown: 0)
        _ = machine.tick(now: t0)
        machine.startFailed()
        #expect(machine.phase == .idle)
        // Also after a stop was requested.
        machine.start(now: t0, countdown: 0)
        _ = machine.tick(now: t0)
        _ = machine.stop(now: t0)
        machine.startFailed()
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
        _ = machine.started(now: t0)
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
        #expect(Array(CaptureAction.allCases.suffix(2)) == [.record, .markup])
        #expect(CaptureShortcut.defaultFor(.record).display == "⌥⇧7")
        #expect(PrefKey.captureShortcut(for: .record) == .captureShortcutRecord)
        for key in [PrefKey.captureRecordMicrophone, .captureRecordSystemAudio, .captureRecordCamera, .captureShortcutRecord] {
            #expect(SettingsPage.placement(of: key) == .control(.capture))
        }
        #expect(SettingsPage.placement(of: .captureBubbleOrigin) == .stored(.capture))
    }
}

/// Where the face bubble sits (AppKit coordinates, y up): where it was left if that still fits what is recorded,
/// else the bottom left corner of it.
@Suite struct BubblePlacementTests {
    let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)

    @Test func itStartsBottomLeft() {
        #expect(BubblePlacement.origin(saved: "", area: screen) == CGPoint(x: 32, y: 32))
        let area = CGRect(x: 400, y: 300, width: 800, height: 450)
        #expect(BubblePlacement.origin(saved: "", area: area) == CGPoint(x: 432, y: 332))
    }

    @Test func itStaysWhereItWasLeft() {
        #expect(BubblePlacement.origin(saved: "2000,900", area: screen) == CGPoint(x: 2000, y: 900))
        #expect(BubblePlacement.stored(CGPoint(x: 2000.4, y: 900.6)) == "2000,901")
    }

    @Test func aSpotOutsideTheRecordingFallsBack() {
        // Off the recorded area (another display, or outside an area recording), or garbage.
        #expect(BubblePlacement.origin(saved: "5000,900", area: screen) == CGPoint(x: 32, y: 32))
        #expect(BubblePlacement.origin(saved: "2500,900", area: screen) == CGPoint(x: 32, y: 32))
        #expect(BubblePlacement.origin(saved: "nope", area: screen) == CGPoint(x: 32, y: 32))
        #expect(BubblePlacement.diameter == 180)
    }
}

/// Final review I2: what a recording does about the microphone before it starts.
@Suite struct RecordingMicrophoneTests {
    @Test func aGrantedMicIsUsed() {
        #expect(RecordingInputs.microphone(wanted: true, status: .allowed) == .use)
    }

    @Test func anUnaskedMicIsAskedForFirst() {
        #expect(RecordingInputs.microphone(wanted: true, status: .notAsked) == .ask)
    }

    @Test func aDeniedMicRecordsWithoutItAndSaysSo() {
        #expect(RecordingInputs.microphone(wanted: true, status: .denied) == .skipAndWarn)
    }

    @Test func aMicTurnedOffIsLeftAlone() {
        for status in [RecordingInputs.Permission.allowed, .notAsked, .denied] {
            #expect(RecordingInputs.microphone(wanted: false, status: status) == .skip)
        }
    }
}

/// The stress test's recording fixes.
@Suite struct RecordingStressTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 1_000)

    /// Item 1: quitting while recording finishes the take first; a countdown is simply cancelled.
    @Test func quittingFinishesATakeFirst() {
        var machine = RecordingMachine()
        #expect(machine.quit == .now)
        machine.start(now: t0, countdown: 3)
        #expect(machine.quit == .cancel)
        _ = machine.tick(now: t0.addingTimeInterval(3))
        #expect(machine.quit == .stop)
        _ = machine.started(now: t0.addingTimeInterval(3.2))
        #expect(machine.quit == .stop)
        _ = machine.stop(now: t0.addingTimeInterval(9))
        #expect(machine.quit == .wait)
    }

    /// Item 10: ⌥⇧7 while the last take is still being written says so instead of doing nothing.
    @Test func theShortcutWaitsForATakeStillFinishing() {
        var machine = RecordingMachine()
        #expect(machine.shortcut == .start)
        machine.start(now: t0, countdown: 3)
        #expect(machine.shortcut == .stop)
        _ = machine.tick(now: t0.addingTimeInterval(3))
        #expect(machine.shortcut == .stop)
        _ = machine.stop(now: t0.addingTimeInterval(3.1))
        #expect(machine.phase == .stopRequested)
        #expect(machine.shortcut == .busy)
        _ = machine.started(now: t0.addingTimeInterval(3.3))
        #expect(machine.phase == .finishing)
        #expect(machine.shortcut == .busy)
    }

    /// Item 1: leftovers in the temporary folder are Island's own recordings, once nothing is writing them.
    @Test func leftoverRecordingsAreFoundByName() {
        let now = t0
        let old = t0.addingTimeInterval(-60)
        #expect(RecordingRecovery.isCandidate(name: "Island Recording 2026-10-26 at 10.03.22.mp4", modified: old, now: now))
        #expect(!RecordingRecovery.isCandidate(name: "Island Recording 2026-10-26 at 10.03.22.mp4",
                                               modified: now.addingTimeInterval(-2), now: now))
        #expect(!RecordingRecovery.isCandidate(name: "Screen Recording 2026-10-26 at 10.03.22.mov", modified: old, now: now))
        #expect(!RecordingRecovery.isCandidate(name: "Island Capture 2026-10-26 at 10.03.22.png", modified: old, now: now))
        #expect(!RecordingRecovery.isCandidate(name: "Island Recording notes.txt", modified: old, now: now))
    }

    /// A leftover that never plays is deleted once it is a day old; a newer one waits, in case it plays next time.
    @Test func anUnplayableLeftoverGoesAfterADay() {
        #expect(RecordingRecovery.isStale(modified: t0.addingTimeInterval(-86_400), now: t0))
        #expect(RecordingRecovery.isStale(modified: t0.addingTimeInterval(-90_000), now: t0))
        #expect(!RecordingRecovery.isStale(modified: t0.addingTimeInterval(-86_000), now: t0))
        #expect(!RecordingRecovery.isStale(modified: t0, now: t0))
    }

    /// A debug recording is named apart, so recovery never moves it into the tray.
    @Test func debugRecordingsAreNeverRecovered() {
        let date = Date(timeIntervalSince1970: 1_792_000_000)
        let name = RecordingNaming.debugName(at: date)
        #expect(name.hasPrefix("Island Debug Recording "))
        #expect(name.hasSuffix(".mp4"))
        #expect(!RecordingRecovery.isCandidate(name: name, modified: t0.addingTimeInterval(-60), now: t0))
        #expect(RecordingRecovery.isCandidate(name: RecordingNaming.trayName(at: date), modified: t0.addingTimeInterval(-60),
                                              now: t0))
    }

    /// Item 4 (spec: "kept in the tray if it plays"): a file that merely exists is not enough.
    @Test func aTakeIsKeptOnlyIfItPlays() {
        #expect(RecordingFile.plays(isPlayable: true, seconds: 4.2))
        #expect(!RecordingFile.plays(isPlayable: true, seconds: 0))
        #expect(!RecordingFile.plays(isPlayable: false, seconds: 4.2))
        #expect(!RecordingFile.plays(isPlayable: true, seconds: .nan))
        #expect(!RecordingFile.plays(isPlayable: true, seconds: .infinity))
    }

    /// Item 4: why a take ended, from its errors and whether its display is still there.
    @Test func aStopSaysWhy() {
        let diskFull = [RecordingError(domain: "NSPOSIXErrorDomain", code: 28)]
        #expect(RecordingStopReason.classify(errors: diskFull, displayPresent: false, stoppedBySystem: true) == .diskFull)
        #expect(RecordingStopReason.classify(errors: [RecordingError(domain: "NSCocoaErrorDomain", code: 640)],
                                             displayPresent: true, stoppedBySystem: false) == .diskFull)
        #expect(RecordingStopReason.classify(errors: [RecordingError(domain: "AVFoundationErrorDomain", code: -11807)],
                                             displayPresent: true, stoppedBySystem: false) == .diskFull)
        let other = [RecordingError(domain: "com.apple.ScreenCaptureKit.SCStreamErrorDomain", code: -3815)]
        #expect(RecordingStopReason.classify(errors: other, displayPresent: false, stoppedBySystem: false) == .displayDisconnected)
        #expect(RecordingStopReason.classify(errors: other, displayPresent: true, stoppedBySystem: true) == .stoppedByMacOS)
        #expect(RecordingStopReason.classify(errors: other, displayPresent: true, stoppedBySystem: false) == .failed)
    }

    @Test func aStopsPeekNamesTheReason() {
        #expect(RecordingStopReason.displayDisconnected.peek(kept: true).title == "Display disconnected")
        #expect(RecordingStopReason.diskFull.peek(kept: false).title == "Disk full")
        #expect(RecordingStopReason.stoppedByMacOS.peek(kept: true).title == "Stopped by macOS")
        #expect(RecordingStopReason.failed.peek(kept: false).title == "Recording failed")
        #expect(RecordingStopReason.stopped.peek(kept: false).title == "Recording failed")
        #expect(RecordingStopReason.diskFull.peek(kept: true).subtitle == "Kept what was recorded")
        #expect(RecordingStopReason.diskFull.peek(kept: false).subtitle == "Nothing could be kept")
        // A stop by the user that kept the take needs no peek: the card says it.
        #expect(RecordingStopReason.stopped.needsPeek(kept: true) == false)
        #expect(RecordingStopReason.stopped.needsPeek(kept: false))
        #expect(RecordingStopReason.diskFull.needsPeek(kept: true))
        for text in [RecordingStopReason.stopped, .displayDisconnected, .diskFull, .stoppedByMacOS, .failed]
            .flatMap({ [$0.peek(kept: true).title, $0.peek(kept: false).subtitle] }) {
            #expect(!text.contains("\u{2014}") && !text.contains("\u{2013}"))
        }
    }

    /// Item 4: no countdown under 2 GB free; an unknown amount does not block.
    @Test func aRecordingNeedsTwoGigabytesFree() {
        #expect(RecordingSpace.allowsStart(freeBytes: 2_000_000_000))
        #expect(!RecordingSpace.allowsStart(freeBytes: 1_999_999_999))
        #expect(RecordingSpace.allowsStart(freeBytes: nil))
    }

    /// Item 11: the card shows the file's own length when it has one, the wall clock's otherwise.
    @Test func theCardShowsTheFilesLength() {
        #expect(RecordingLength.shown(fileSeconds: 41.6, wallSeconds: 43) == 41.6)
        #expect(RecordingLength.shown(fileSeconds: nil, wallSeconds: 43) == 43)
        #expect(RecordingLength.shown(fileSeconds: 0, wallSeconds: 43) == 43)
        #expect(RecordingLength.shown(fileSeconds: .nan, wallSeconds: 43) == 43)
    }
}
