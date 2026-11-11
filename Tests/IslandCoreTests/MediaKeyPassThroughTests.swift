import Foundation
import Testing
@testable import IslandCore

/// A key passed to macOS because the pointer is on a rail display shows macOS's overlay there; Island's HUD stays
/// quiet for the change it causes (review of feat/rail-polish, 2026-11-11).
@Suite struct MediaKeyPassThroughTests {
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    let builtIn: UInt32 = 1
    let studio: UInt32 = 2

    func down(_ key: MediaKey) -> MediaKeyEvent { MediaKeyEvent(key: key, isDown: true, isRepeat: false) }

    @Test func nothingPassedSuppressesNothing() {
        let passed = MediaKeyPassThroughs()
        #expect(!passed.suppressesVolume(at: start))
        #expect(!passed.suppressesBrightness(on: builtIn, at: start))
    }

    @Test func aVolumeKeyQuietsTheVolumeHUDForAbout1s() {
        var passed = MediaKeyPassThroughs()
        passed.record(down(.volumeUp), display: builtIn, at: start)
        #expect(passed.suppressesVolume(at: start.addingTimeInterval(0.3)))
        #expect(passed.suppressesVolume(at: start.addingTimeInterval(MediaKeyPassThroughs.window)))
        #expect(!passed.suppressesVolume(at: start.addingTimeInterval(MediaKeyPassThroughs.window + 0.1)))
        // Volume says nothing about brightness.
        #expect(!passed.suppressesBrightness(on: builtIn, at: start.addingTimeInterval(0.3)))
    }

    @Test func muteCountsAsVolume() {
        var passed = MediaKeyPassThroughs()
        passed.record(down(.mute), display: builtIn, at: start)
        #expect(passed.suppressesVolume(at: start.addingTimeInterval(0.2)))
    }

    @Test func aBrightnessKeyQuietsOnlyItsDisplay() {
        var passed = MediaKeyPassThroughs()
        passed.record(down(.brightnessDown), display: builtIn, at: start)
        #expect(passed.suppressesBrightness(on: builtIn, at: start.addingTimeInterval(0.5)))
        #expect(!passed.suppressesBrightness(on: studio, at: start.addingTimeInterval(0.5)))
        #expect(!passed.suppressesVolume(at: start.addingTimeInterval(0.5)))
        #expect(!passed.suppressesBrightness(on: builtIn, at: start.addingTimeInterval(2)))
    }

    @Test func aHeldKeyKeepsTheWindowOpen() {
        var passed = MediaKeyPassThroughs()
        passed.record(down(.brightnessUp), display: builtIn, at: start)
        passed.record(MediaKeyEvent(key: .brightnessUp, isDown: true, isRepeat: true), display: builtIn,
                      at: start.addingTimeInterval(0.9))
        #expect(passed.suppressesBrightness(on: builtIn, at: start.addingTimeInterval(1.5)))
    }

    @Test func keyUpsRecordNothing() {
        var passed = MediaKeyPassThroughs()
        passed.record(MediaKeyEvent(key: .volumeUp, isDown: false, isRepeat: false), display: builtIn, at: start)
        #expect(!passed.suppressesVolume(at: start))
    }

    @Test func aChangeBeforeThePassThroughIsNotSuppressed() {
        var passed = MediaKeyPassThroughs()
        passed.record(down(.volumeUp), display: builtIn, at: start)
        #expect(!passed.suppressesVolume(at: start.addingTimeInterval(-0.5)))
    }
}
