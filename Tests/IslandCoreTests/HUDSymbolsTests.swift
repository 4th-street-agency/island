import Testing
@testable import IslandCore

@Suite struct HUDSymbolsTests {
    @Test func volumeGlyphs() {
        #expect(HUDSymbols.volume(level: 0.5, muted: true) == "speaker.slash.fill")
        #expect(HUDSymbols.volume(level: 0, muted: false) == "speaker.slash.fill")
        #expect(HUDSymbols.volume(level: 0.2, muted: false) == "speaker.wave.1.fill")
        #expect(HUDSymbols.volume(level: 0.5, muted: false) == "speaker.wave.2.fill")
        #expect(HUDSymbols.volume(level: 0.9, muted: false) == "speaker.wave.3.fill")
    }

    @Test func brightnessGlyphs() {
        #expect(HUDSymbols.brightness(level: 0.2) == "sun.min.fill")
        #expect(HUDSymbols.brightness(level: 0.8) == "sun.max.fill")
    }
}
