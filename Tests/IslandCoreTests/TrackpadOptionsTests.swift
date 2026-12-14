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

    @Test func firmnessThresholds() {
        #expect(TrackpadFirmness.light.armThreshold == 150)
        #expect(TrackpadFirmness.firm.armThreshold == 300)
        #expect(TrackpadFirmness.deep.armThreshold == 500)
        #expect(TrackpadPressure.light == 150 && TrackpadPressure.firm == 300 && TrackpadPressure.deep == 500)
        #expect(TrackpadFirmness.allCases.map(\.title) == ["Light", "Firm", "Deep"])
    }

    @Test func firmnessReadsItsPref() {
        #expect(TrackpadFirmness(pref: "firm") == .firm)
        #expect(TrackpadFirmness(pref: "light") == .light)
        #expect(TrackpadFirmness(pref: "deep") == .deep)
        #expect(TrackpadFirmness(pref: "") == .deep)
        #expect(TrackpadFirmness(pref: "max") == .deep)
        #expect(TrackpadFirmness.prefDefault == .deep)
        #expect(TrackpadFirmness.allCases.map(\.rawValue) == ["light", "firm", "deep"])
    }

    @Test func defaultsAreDeepAndGated() {
        #expect(TrackpadOptions.defaults.firmness == .deep)
        #expect(TrackpadOptions.defaults.forceGate)
        let o = options()
        #expect(o.firmness == .deep && o.forceGate)
        let custom = TrackpadOptions(volume: true, brightness: true, tapPlayPause: false, tapMute: false,
                                     sensitivity: 1, edgeWidth: 0.08, firmness: .light, forceGate: false)
        #expect(custom.firmness == .light && !custom.forceGate)
    }

    @Test func releaseFloorSitsBelowRestingAndEveryArm() {
        #expect(TrackpadPressure.releaseFloor == 30)
        #expect(TrackpadPressure.releaseFloor < 42)
        for firmness in TrackpadFirmness.allCases {
            #expect(TrackpadPressure.releaseFloor < firmness.armThreshold)
        }
        #expect(TrackpadPressure.releaseFloor < 150)
    }

    private func layoutOptions(two: Bool = false, three: Bool = false, four: Bool = false, edges: Bool = false) -> TrackpadOptions {
        TrackpadOptions(volume: edges, brightness: edges, tapPlayPause: false, tapMute: false, sensitivity: 1, edgeWidth: 0.08,
                        layoutTwo: two, layoutThree: three, layoutFour: four)
    }

    @Test func layoutsAreOffByDefault() {
        let d = TrackpadOptions.defaults
        #expect(!d.layoutTwo && !d.layoutThree && !d.layoutFour)
        let o = options()
        #expect(!o.layoutTwo && !o.layoutThree && !o.layoutFour)
    }

    @Test func layoutEnabledFollowsEachFlag() {
        let o = layoutOptions(two: false, three: true, four: false)
        #expect(!o.layoutEnabled(.two))
        #expect(o.layoutEnabled(.three))
        #expect(!o.layoutEnabled(.four))
        #expect(layoutOptions(two: true).layoutEnabled(.two))
        #expect(layoutOptions(four: true).layoutEnabled(.four))
    }

    @Test func largestLayoutFingers() {
        #expect(layoutOptions().largestLayoutFingers == nil)
        #expect(layoutOptions(two: true, three: true).largestLayoutFingers == 3)
        #expect(layoutOptions(two: true).largestLayoutFingers == 2)
        #expect(layoutOptions(two: true, three: true, four: true).largestLayoutFingers == 4)
    }

    @Test func anyEnabledCountsLayouts() {
        #expect(!layoutOptions().anyEnabled)
        #expect(layoutOptions(four: true).anyEnabled)
        #expect(layoutOptions(two: true).anyEnabled)
    }

    @Test func windowLayoutFingers() {
        #expect(TrackpadWindowLayout(fingers: 1) == nil)
        #expect(TrackpadWindowLayout(fingers: 5) == nil)
        #expect(TrackpadWindowLayout(fingers: 2) == .two)
        #expect(TrackpadWindowLayout(fingers: 3) == .three)
        #expect(TrackpadWindowLayout(fingers: 4) == .four)
        #expect(TrackpadWindowLayout.three.fingers == 3)
        #expect(TrackpadWindowLayout.allCases.map(\.fingers) == [2, 3, 4])
    }
}
