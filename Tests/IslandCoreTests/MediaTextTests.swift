import Testing
@testable import IslandCore

@Suite struct MediaTextTests {
    @Test func clockText() {
        #expect(ClockText.format(0) == "0:00")
        #expect(ClockText.format(65.9) == "1:05")
        #expect(ClockText.format(3725) == "1:02:05")
        #expect(ClockText.format(-4) == "0:00")
    }

    @Test func tintKeepsHueAndGuaranteesLegibility() {
        let red = TintMath.legibleTint(red: 1, green: 0, blue: 0)
        #expect(red.hue == 0)
        #expect(red.saturation == 0.9)
        #expect(red.brightness == 1)

        let black = TintMath.legibleTint(red: 0, green: 0, blue: 0)
        #expect(black.saturation == 0)
        #expect(black.brightness == 0.75)

        let blue = TintMath.hsb(red: 0, green: 0, blue: 1)
        #expect(abs(blue.hue - 2.0 / 3.0) < 0.0001)
    }

    @Test func waveformStaysInRangeAndMoves() {
        var seen = Set<Int>()
        for step in 0..<200 {
            for bar in 0..<4 {
                let level = WaveformLevels.level(bar: bar, time: Double(step) * 0.05)
                #expect(level >= 0.3 && level <= 1)
                seen.insert(Int(level * 10))
            }
        }
        #expect(seen.count >= 5)
    }
}
