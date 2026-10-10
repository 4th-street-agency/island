import Foundation
import Synchronization

/// The underwater sound of a break (2026-10-09 muffle spec). Every number lives here, so tuning by ear is one line.
public enum UnderwaterProfile {
    public static let rampSeconds = 1.5
    public static let openCutoff = 20_000.0
    public static let fullCutoff = 500.0
    public static let q = 0.9
    public static let wobbleDepth = 0.12
    public static let wobbleHz = 0.25
    public static let echoSeconds = 0.037
    public static let echoFeedback: Float = 0.3
    public static let echoMix: Float = 0.15
    public static let fullGain = 0.35

    /// From 20 kHz at 0 to 500 Hz at 1, even to the ear (exponential).
    public static func cutoff(strength: Double) -> Double {
        openCutoff * pow(fullCutoff / openCutoff, min(1, max(0, strength)))
    }

    public static func gain(strength: Double) -> Double {
        1 - (1 - fullGain) * min(1, max(0, strength))
    }
}

/// An RBJ cookbook low-pass, transposed direct form II.
public struct Biquad: Sendable {
    private var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
    private var z1 = 0.0, z2 = 0.0

    public init() {}

    public mutating func setLowPass(cutoff: Double, q: Double, sampleRate: Double) {
        let frequency = min(cutoff, sampleRate * 0.45)
        let w0 = 2 * Double.pi * frequency / sampleRate
        let alpha = sin(w0) / (2 * q)
        let cosw = cos(w0)
        let a0 = 1 + alpha
        b0 = (1 - cosw) / 2 / a0
        b1 = (1 - cosw) / a0
        b2 = (1 - cosw) / 2 / a0
        a1 = -2 * cosw / a0
        a2 = (1 - alpha) / a0
    }

    public mutating func process(_ x: Float) -> Float {
        let input = Double(x)
        let y = b0 * input + z1
        z1 = b1 * input - a1 * y + z2
        z2 = b2 * input - a2 * y
        return Float(y)
    }
}

/// The effect over interleaved float samples, in place. `target` is set from any thread; the strength walks to it
/// at 1 / 1.5 per second, sample by sample, on the audio thread. Filters run even at rest so going under never
/// starts from cold state; at strength 0 the output is the input, untouched.
public final class UnderwaterDSP: @unchecked Sendable {
    public let sampleRate: Double
    public let channels: Int
    private let targetBits: Atomic<UInt64>
    private let strengthBits: Atomic<UInt64>
    private let peakBits = Atomic<UInt32>(0)
    /// Audio thread only.
    private var current: Double
    private var filters: [Biquad]
    private var echo: [Float]
    private let echoLength: Int
    private var echoIndex = 0
    private var phase = 0.0
    private var untilCoefficients = 0

    public init(sampleRate: Double, channels: Int, strength: Double = 0) {
        self.sampleRate = sampleRate
        self.channels = max(1, channels)
        current = min(1, max(0, strength))
        targetBits = Atomic(current.bitPattern)
        strengthBits = Atomic(current.bitPattern)
        filters = Array(repeating: Biquad(), count: self.channels * 2)
        echoLength = max(1, Int(UnderwaterProfile.echoSeconds * sampleRate))
        echo = Array(repeating: 0, count: echoLength * self.channels)
    }

    public var target: Double {
        get { Double(bitPattern: targetBits.load(ordering: .relaxed)) }
        set { targetBits.store(min(1, max(0, newValue)).bitPattern, ordering: .relaxed) }
    }

    public var strength: Double { Double(bitPattern: strengthBits.load(ordering: .relaxed)) }

    /// The loudest input sample seen so far (the silence check reads it).
    public var inputPeak: Float { Float(bitPattern: peakBits.load(ordering: .relaxed)) }

    public func process(_ samples: UnsafeMutablePointer<Float>, frames: Int) {
        let goal = target
        let step = 1 / (UnderwaterProfile.rampSeconds * sampleRate)
        var peak = inputPeak
        for frame in 0..<frames {
            if current < goal { current = min(goal, current + step) } else if current > goal { current = max(goal, current - step) }
            if untilCoefficients == 0 {
                let wobble = 1 + UnderwaterProfile.wobbleDepth * sin(2 * .pi * phase)
                let cutoff = UnderwaterProfile.cutoff(strength: current) * wobble
                for index in filters.indices {
                    filters[index].setLowPass(cutoff: cutoff, q: UnderwaterProfile.q, sampleRate: sampleRate)
                }
                untilCoefficients = 32
            }
            untilCoefficients -= 1
            phase += UnderwaterProfile.wobbleHz / sampleRate
            if phase >= 1 { phase -= 1 }
            let gain = Float(UnderwaterProfile.gain(strength: current))
            let wet = Float(current)
            for channel in 0..<channels {
                let index = frame * channels + channel
                let x = samples[index]
                peak = max(peak, abs(x))
                var y = filters[channel * 2].process(x)
                y = filters[channel * 2 + 1].process(y)
                let slot = echoIndex * channels + channel
                let delayed = echo[slot]
                echo[slot] = y + delayed * UnderwaterProfile.echoFeedback
                y += delayed * UnderwaterProfile.echoMix * wet
                samples[index] = current == 0 ? x : y * gain
            }
            echoIndex = echoIndex + 1 == echoLength ? 0 : echoIndex + 1
        }
        strengthBits.store(current.bitPattern, ordering: .relaxed)
        peakBits.store(peak.bitPattern, ordering: .relaxed)
    }
}
