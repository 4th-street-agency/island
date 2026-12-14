import Foundation
import Testing
@testable import IslandCore

@Suite("Native OSD bezel") struct NativeOSDBezelTests {
    @Test func volumeFillsSixteenths() {
        #expect(NativeOSDBezel.totalChiclets == 16)
        #expect(NativeOSDBezel.volume(level: 0.5, muted: false) == NativeOSDBezel(image: .volume, filledChiclets: 8))
        #expect(NativeOSDBezel.volume(level: 1, muted: false).filledChiclets == 16)
        #expect(NativeOSDBezel.volume(level: 0, muted: false).filledChiclets == 0)
        #expect(NativeOSDBezel.volume(level: 0.03, muted: false).filledChiclets == 0)
        #expect(NativeOSDBezel.volume(level: 0.04, muted: false).filledChiclets == 1)
    }

    @Test func mutedShowsTheMutedImageEmpty() {
        #expect(NativeOSDBezel.volume(level: 0.7, muted: true) == NativeOSDBezel(image: .muted, filledChiclets: 0))
    }

    @Test func brightnessUsesItsImage() {
        #expect(NativeOSDBezel.brightness(level: 0.25) == NativeOSDBezel(image: .brightness, filledChiclets: 4))
    }

    @Test func imageIdsMatchTheReport() {
        #expect(NativeOSDBezel.Image.brightness.rawValue == 1)
        #expect(NativeOSDBezel.Image.volume.rawValue == 3)
        #expect(NativeOSDBezel.Image.muted.rawValue == 4)
    }

    @Test func outOfRangeAndNonFiniteClamp() {
        #expect(NativeOSDBezel.volume(level: 1.4, muted: false).filledChiclets == 16)
        #expect(NativeOSDBezel.volume(level: -0.2, muted: false).filledChiclets == 0)
        #expect(NativeOSDBezel.brightness(level: .nan).filledChiclets == 0)
        #expect(NativeOSDBezel.brightness(level: .infinity).filledChiclets == 0)
    }
}
