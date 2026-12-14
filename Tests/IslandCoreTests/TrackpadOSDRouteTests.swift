import Foundation
import Testing
@testable import IslandCore

@Suite("Trackpad OSD route") struct TrackpadOSDRouteTests {
    @Test func nativeWhenLoadedAndHealthy() {
        #expect(TrackpadOSDRoute.choose(nativeLoaded: true, consecutiveFailures: 0, systemOverlayPaused: false) == .native)
    }

    @Test func islandWhenNotLoaded() {
        #expect(TrackpadOSDRoute.choose(nativeLoaded: false, consecutiveFailures: 0, systemOverlayPaused: false) == .island)
    }

    @Test func islandWhileTheSystemOverlayIsPaused() {
        #expect(TrackpadOSDRoute.choose(nativeLoaded: true, consecutiveFailures: 0, systemOverlayPaused: true) == .island)
    }

    @Test func islandAfterThreeFailuresInARow() {
        #expect(TrackpadOSDRoute.maxNativeFailures == 3)
        #expect(TrackpadOSDRoute.choose(nativeLoaded: true, consecutiveFailures: 2, systemOverlayPaused: false) == .native)
        #expect(TrackpadOSDRoute.choose(nativeLoaded: true, consecutiveFailures: 3, systemOverlayPaused: false) == .island)
        #expect(TrackpadOSDRoute.choose(nativeLoaded: true, consecutiveFailures: 40, systemOverlayPaused: false) == .island)
    }

    @Test func negativeFailuresCountAsZero() {
        #expect(TrackpadOSDRoute.choose(nativeLoaded: true, consecutiveFailures: -5, systemOverlayPaused: false) == .native)
    }
}
