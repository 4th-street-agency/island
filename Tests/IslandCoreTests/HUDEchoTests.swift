import Foundation
import Testing
@testable import IslandCore

@Suite("HUD echo") struct HUDEchoTests {
    @Test func recentMeansWithinTheWindow() {
        let set = Date(timeIntervalSinceReferenceDate: 100)
        #expect(HUDEcho.isRecent(set, now: set, window: 0.2))
        #expect(HUDEcho.isRecent(set, now: set.addingTimeInterval(0.19), window: 0.2))
        #expect(!HUDEcho.isRecent(set, now: set.addingTimeInterval(0.21), window: 0.2))
        // A clock that went backwards does not make an old change look recent forever.
        #expect(!HUDEcho.isRecent(set, now: set.addingTimeInterval(-5), window: 0.2))
    }

    @Test func volumeEchoMatchesTheLevelAndMute() {
        #expect(HUDEcho.isVolumeEcho(read: 0.5, muted: false, set: 0.5, setMuted: false))
        #expect(HUDEcho.isVolumeEcho(read: 0.5015, muted: false, set: 0.5, setMuted: false))
        #expect(!HUDEcho.isVolumeEcho(read: 0.503, muted: false, set: 0.5, setMuted: false))
        #expect(!HUDEcho.isVolumeEcho(read: 0.5, muted: true, set: 0.5, setMuted: false))
    }

    @Test func brightnessEchoMatchesTheLevelAndDisplay() {
        #expect(HUDEcho.isBrightnessEcho(read: 0.7, display: 1, set: 0.7, setDisplay: 1))
        #expect(HUDEcho.isBrightnessEcho(read: 0.703, display: 1, set: 0.7, setDisplay: 1))
        #expect(!HUDEcho.isBrightnessEcho(read: 0.705, display: 1, set: 0.7, setDisplay: 1))
        #expect(!HUDEcho.isBrightnessEcho(read: 0.7, display: 2, set: 0.7, setDisplay: 1))
    }

    @Test func tolerancesMatchTheKeyTapChecks() {
        #expect(HUDEcho.volumeTolerance == 0.002)
        #expect(HUDEcho.brightnessTolerance == 0.004)
    }
}
