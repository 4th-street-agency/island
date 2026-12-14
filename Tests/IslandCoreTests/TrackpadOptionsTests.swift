import Foundation
import Testing
@testable import IslandCore

@Suite("Trackpad options") struct TrackpadOptionsTests {
    private func options(sensitivity: Double = 1, edgeWidth: Double = 0.08, volume: Bool = true, brightness: Bool = true,
                         playPause: Bool = false, mute: Bool = false) -> TrackpadOptions {
        TrackpadOptions(volume: volume, brightness: brightness, tapPlayPause: playPause, tapMute: mute,
                        sensitivity: sensitivity, edgeWidth: edgeWidth)
    }

    @Test func defaultsMatchTheSpec() {
        let d = TrackpadOptions.defaults
        #expect(d.volume && d.brightness && !d.tapPlayPause && !d.tapMute)
        #expect(d.sensitivity == 1.0 && d.edgeWidth == 0.08)
        #expect(TrackpadOptions.sensitivityRange == 0.5...2.0)
        #expect(TrackpadOptions.edgeWidthRange == 0.05...0.15)
    }

    @Test func numbersAreClampedIntoTheirRanges() {
        #expect(options(sensitivity: 0.1).sensitivity == 0.5)
        #expect(options(sensitivity: 3).sensitivity == 2.0)
        #expect(options(edgeWidth: 0.01).edgeWidth == 0.05)
        #expect(options(edgeWidth: 0.4).edgeWidth == 0.15)
        #expect(options(sensitivity: 1.5, edgeWidth: 0.1).sensitivity == 1.5)
    }

    @Test func nanFallsBackToTheDefault() {
        let o = options(sensitivity: .nan, edgeWidth: .nan)
        #expect(o.sensitivity == 1.0 && o.edgeWidth == 0.08)
    }

    @Test func anyEnabledIsFalseOnlyWhenAllFourAreOff() {
        #expect(!options(volume: false, brightness: false).anyEnabled)
        #expect(options(volume: true, brightness: false).anyEnabled)
        #expect(options(volume: false, brightness: true).anyEnabled)
        #expect(options(volume: false, brightness: false, playPause: true).anyEnabled)
        #expect(options(volume: false, brightness: false, mute: true).anyEnabled)
    }
}
