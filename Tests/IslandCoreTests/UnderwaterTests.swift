import Foundation
import Testing
@testable import IslandCore

@Suite struct UnderwaterTests {
    /// RMS of the second half of a sine through `body`, over the RMS of the sine itself.
    func gainDB(frequency: Double, sampleRate: Double, _ body: (Float) -> Float) -> Double {
        let count = Int(sampleRate)
        var input = 0.0, output = 0.0
        for n in 0..<count {
            let x = Float(sin(2 * .pi * frequency * Double(n) / sampleRate) * 0.5)
            let y = body(x)
            if n >= count / 2 { input += Double(x * x); output += Double(y * y) }
        }
        return 10 * log10(output / input)
    }

    @Test func theCurvesRunFromOpenToFull() {
        #expect(UnderwaterProfile.cutoff(strength: 0) == 20_000)
        #expect(abs(UnderwaterProfile.cutoff(strength: 1) - 500) < 1e-6)
        #expect(abs(UnderwaterProfile.cutoff(strength: 0.5) - (20_000 * 500).squareRoot()) < 1e-6)
        #expect(UnderwaterProfile.gain(strength: 0) == 1)
        #expect(abs(UnderwaterProfile.gain(strength: 1) - 0.35) < 1e-12)
        #expect(abs(UnderwaterProfile.gain(strength: 0.5) - 0.675) < 1e-12)
        #expect(UnderwaterProfile.rampSeconds == 1.5)
    }

    @Test(arguments: [44_100.0, 48_000.0])
    func twoStagesAt500HzKeepTheBassAndCutTheTreble(sampleRate: Double) {
        func pair() -> (Float) -> Float {
            var a = Biquad(), b = Biquad()
            a.setLowPass(cutoff: 500, q: 0.9, sampleRate: sampleRate)
            b.setLowPass(cutoff: 500, q: 0.9, sampleRate: sampleRate)
            return { b.process(a.process($0)) }
        }
        #expect(abs(gainDB(frequency: 100, sampleRate: sampleRate, pair())) <= 1)
        #expect(gainDB(frequency: 5_000, sampleRate: sampleRate, pair()) <= -30)
    }

    @Test func theRampTakesASecondAndAHalf() {
        let dsp = UnderwaterDSP(sampleRate: 48_000, channels: 2)
        var buffer = [Float](repeating: 0, count: 48_000 * 2)
        dsp.target = 1
        buffer.withUnsafeMutableBufferPointer { dsp.process($0.baseAddress!, frames: 36_000) }   // 0.75 s
        #expect(abs(dsp.strength - 0.5) < 0.01)
        buffer.withUnsafeMutableBufferPointer { dsp.process($0.baseAddress!, frames: 36_000) }
        #expect(abs(dsp.strength - 1) < 0.01)
    }

    @Test func reversingMidRampStartsFromTheCurrentStrength() {
        let dsp = UnderwaterDSP(sampleRate: 48_000, channels: 2)
        var buffer = [Float](repeating: 0, count: 48_000 * 2)
        dsp.target = 1
        buffer.withUnsafeMutableBufferPointer { dsp.process($0.baseAddress!, frames: 24_000) }   // 0.5 s, a third
        let reached = dsp.strength
        #expect(abs(reached - 1.0 / 3) < 0.01)
        dsp.target = 0
        buffer.withUnsafeMutableBufferPointer { dsp.process($0.baseAddress!, frames: 12_000) }   // 0.25 s
        #expect(abs(dsp.strength - (reached - 1.0 / 6)) < 0.01)
        buffer.withUnsafeMutableBufferPointer { dsp.process($0.baseAddress!, frames: 24_000) }
        #expect(dsp.strength == 0)
    }

    @Test func atRestItPassesSoundThroughUntouched() {
        let dsp = UnderwaterDSP(sampleRate: 48_000, channels: 2)
        var buffer = (0..<2_000).map { Float(sin(Double($0) * 0.05)) * 0.4 }
        let original = buffer
        buffer.withUnsafeMutableBufferPointer { dsp.process($0.baseAddress!, frames: 1_000) }
        #expect(buffer == original)
        #expect(abs(dsp.inputPeak - original.map(abs).max()!) < 1e-6)
    }

    @Test func atFullStrengthTheBassComesThroughAtAboutAThird() {
        let dsp = UnderwaterDSP(sampleRate: 48_000, channels: 1, strength: 1)
        dsp.target = 1
        var single = [Float](repeating: 0, count: 1)
        let ratio = gainDB(frequency: 100, sampleRate: 48_000) { x in
            single[0] = x
            single.withUnsafeMutableBufferPointer { dsp.process($0.baseAddress!, frames: 1) }
            return single[0]
        }
        // 0.35 is -9.1 dB; the echo adds a little back.
        #expect(ratio > -11 && ratio < -6)
    }

    @Test(arguments: [44_100.0, 48_000.0])
    func itStaysStableOnNoise(sampleRate: Double) {
        let dsp = UnderwaterDSP(sampleRate: sampleRate, channels: 2, strength: 1)
        dsp.target = 1
        var seed: UInt32 = 1
        var buffer = (0..<Int(sampleRate) * 2 * 5).map { _ -> Float in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return Float(seed >> 8) / Float(1 << 24) * 2 - 1
        }
        buffer.withUnsafeMutableBufferPointer { dsp.process($0.baseAddress!, frames: Int(sampleRate) * 5) }
        #expect(buffer.allSatisfy { $0.isFinite && abs($0) < 4 })
    }
}
