# Break Muffle Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** During a break, what other apps are playing goes quieter and muffled, as if heard underwater, and comes back up when the break ends; "Pause" and "Keep playing" remain as choices.

**Architecture:** IslandCore holds the sound (a biquad low-pass pair, a wobble, an echo and a gain in `UnderwaterDSP`, with the strength ramp inside it) and the setting's policy, all pure and tested. The app's `AudioMuffler` makes a private Core Audio process tap of the processes playing at break start, muted while tapped, feeds it through the DSP in a private aggregate device on the default output, and releases it when the break ends. `BreaksFeature` asks the policy at break start and end.

**Tech Stack:** Swift 6.4 toolchain in Swift 5 mode, Core Audio process taps (`CATapDescription`, `AudioHardwareCreateProcessTap`, macOS 14.2+), aggregate devices, `Synchronization.Atomic` (macOS 15), Swift Testing, `os.Logger`.

**Spec:** `docs/superpowers/specs/2026-10-09-break-muffle-design.md`

## Global Constraints

- macOS 15 or later. No new dependencies.
- Copy never uses em dashes or en dashes.
- Island never changes a macOS permission for Isaac; he answers the prompt himself.
- The effect: two cascaded biquad low-pass filters, cutoff 500 Hz at full strength, Q 0.9; the cutoff drifts ±12% on a
  0.25 Hz sine; one feedback comb, 37 ms, feedback 0.3, mixed in at 15%; gain 0.35 at full strength.
- Going under and coming up each take 1.5 s; the cutoff moves from 20 kHz to 500 Hz on an exponential curve, the gain
  from 1 to 0.35 linearly; changes are smoothed per sample; a reversal starts from the current strength.
- Setting: Breaks page, "During a break, music": "Muffle" (default), "Pause", "Keep playing" (`breaks.music`). An
  existing `breaks.pauseMedia` set to off becomes "Keep playing".
- Info.plist `NSAudioCaptureUsageDescription`: "Island lowers and muffles what is playing during your screen breaks."
- Muffle that cannot run (no permission, the tap fails, silence) pauses the Now Playing app instead, for that break.
- Debug: `island://debug?breaks=muffle&seconds=10`.
- Target CPU of the audio callback: under 2% of one core.

## Rulings made while planning (the spec is amended in Task 6)

- **What is tapped:** the spec says a global tap of every process except Island. A global tap's exclusion list can
  only name Island's own audio process object if it already exists, and Island has none until it plays, so Island's
  muffled output could be tapped back into itself. The plan instead taps a mixdown of the processes that are playing
  when the break starts (never Island). Cost: audio that starts during a break plays unmuffled.
- **The probe is Task 2:** the spec asks for a probe before the rest is built. The probe is the real `AudioMuffler`
  driven by the debug route, built right after the pure DSP (which costs nothing if the probe fails). If the probe
  fails, stop and report; nothing in Tasks 3 to 5 is built.

## Review Focus

1. The default output changes during a break (AirPods connect or disconnect): the muffle moves to the new output at
   the current strength, or lets go cleanly. Pinned in Task 2's checkpoint (Isaac connects AirPods while muffled; the
   log shows the rebuild).
2. Island quits or crashes mid-break: the original audio returns at once. Pinned in Task 2's checkpoint
   (`killall Island` while muffled).
3. A break that ends while still going under (skipped in its first second): it comes up from where it got to, with
   no jump. Pinned in Task 1 (`reversingMidRampStartsFromTheCurrentStrength`) and Task 4 (a skip 0.5 s in).
4. The permission is denied or never granted: that break pauses music instead and Settings says why. Pinned in Task 2
   (the silence check's log line and `breaks.muffle.permission`) and Task 5 (the row's two captions).
5. The tap's sample rate or channel layout differs from the output's: no pitch shift and no silence. Pinned in Task 2
   (the log line printing both formats, and Isaac listening on each output).

---

### Task 1: The underwater sound (IslandCore)

**Files:**
- Create: `Sources/IslandCore/Breaks/Underwater.swift`
- Test: `Tests/IslandCoreTests/UnderwaterTests.swift`

**Interfaces:**
- Produces: `UnderwaterProfile` (constants and `cutoff(strength:)`, `gain(strength:)`); `Biquad` (`init()`,
  `setLowPass(cutoff:q:sampleRate:)`, `process(_:) -> Float`); `UnderwaterDSP(sampleRate:channels:strength:)` with
  `var target: Double` (thread safe), `var strength: Double` (read only, thread safe), `var inputPeak: Float` (thread
  safe), `process(_ samples: UnsafeMutablePointer<Float>, frames: Int)` (interleaved, in place).

- [ ] **Step 1: Write the failing tests**

`Tests/IslandCoreTests/UnderwaterTests.swift`:

```swift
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
```

- [ ] **Step 2: Run them to see them fail**

Run: `swift test --filter UnderwaterTests 2>&1 | grep -E "error:" | head -3`
Expected: `cannot find 'UnderwaterProfile' in scope`.

- [ ] **Step 3: Implement**

`Sources/IslandCore/Breaks/Underwater.swift`:

```swift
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
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `swift test 2>&1 | grep -E "error:|✘|Test run with" | tail -3`
Expected: all pass (598 before this task plus 9).

- [ ] **Step 5: Commit**

```bash
git add Sources/IslandCore/Breaks/Underwater.swift Tests/IslandCoreTests/UnderwaterTests.swift
git commit -m "feat(core): the underwater sound: low-pass pair, wobble, echo and gain with a per-sample ramp"
```

---

### Task 2: AudioMuffler and the probe (CHECKPOINT)

**Files:**
- Create: `Sources/Island/Features/Breaks/AudioMuffler.swift`
- Modify: `Sources/Island/Features/Breaks/BreaksFeature.swift` (make `AudioProcessWatcher.processObjects()` and
  `read(_:_:as:)` internal instead of private; own a muffler; `debugMuffle`)
- Modify: `Sources/Island/App/DebugRouter.swift` (`breaks=muffle`), `Resources/Info.plist` (usage description)
- Modify: `Sources/IslandCore/Settings/PrefKey.swift`, `Sources/IslandCore/Settings/SettingsPage.swift`
  (`breaks.muffle.permission`, stored on Breaks), `Tests/IslandCoreTests/SettingsPagesTests.swift`

**Interfaces:**
- Consumes: `UnderwaterDSP`, `UnderwaterProfile` (Task 1).
- Produces: `AudioMuffler` (`@MainActor`): `static func playingProcesses() -> [AudioObjectID]`,
  `func goUnder() -> Bool`, `func comeUp()`, `var onFailed: (() -> Void)?`, `var isActive: Bool`;
  `BreaksFeature.muffler`; `BreaksFeature.debugMuffle(for:)`; `PrefKey.breaksMufflePermission`
  ("breaks.muffle.permission": "", "allowed" or "denied").

- [ ] **Step 1: The permission key (test first)**

In `SettingsPagesTests.storedStateHasNoControl`, add `.breaksMufflePermission` to the expected set. Run
`swift test --filter SettingPageTests 2>&1 | grep error: | head -1` and expect `has no member 'breaksMufflePermission'`.
Then add to `PrefKey` after `case breaksArtZoom`:

```swift
    /// The last muffle attempt's outcome: "", "allowed" or "denied" (2026-10-09).
    case breaksMufflePermission = "breaks.muffle.permission"
```

and add `.breaksMufflePermission` to the `.stored(.breaks)` list in `SettingsPage.placement(of:)`. Run
`swift test 2>&1 | grep -E "✘|Test run with" | tail -1`; expect all pass.

- [ ] **Step 2: Info.plist**

After the `NSBluetoothAlwaysUsageDescription` pair in `Resources/Info.plist`, add:

```xml
    <key>NSAudioCaptureUsageDescription</key><string>Island lowers and muffles what is playing during your screen breaks.</string>
```

- [ ] **Step 3: Open up the process helpers**

In `AudioProcessWatcher` (`BreaksFeature.swift`), change `private static func processObjects()` and
`private static func read<T: BitwiseCopyable>(...)` to `static func` (internal).

- [ ] **Step 4: `AudioMuffler.swift`**

```swift
import AudioToolbox
import CoreAudio
import Foundation
import IslandCore
import os

/// Lowers and muffles what other apps are playing for the length of a break (2026-10-09 muffle spec): a private
/// tap of the processes playing at break start, muted while tapped, through `UnderwaterDSP` into a private aggregate
/// device on the default output. The tap belongs to Island's process, so if Island quits, macOS unmutes at once.
@MainActor
final class AudioMuffler {
    /// Called once when the muffle could not run (an error, or a second of silence): the caller pauses instead.
    var onFailed: (() -> Void)?
    private(set) var isActive = false

    private let log = Logger(subsystem: "com.4thstreet.island", category: "muffle")
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var aggregate = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var renderer: MuffleRenderer?
    private var processes: [AudioObjectID] = []
    private var pending: DispatchWorkItem?
    private var outputListener: AudioObjectPropertyListenerBlock?
    private let ioQueue = DispatchQueue(label: "island.muffle.io", qos: .userInteractive)

    /// Other processes sending audio to an output now; never Island.
    static func playingProcesses() -> [AudioObjectID] {
        let own = getpid()
        return AudioProcessWatcher.processObjects().filter { object in
            (AudioProcessWatcher.read(object, kAudioProcessPropertyIsRunningOutput, as: UInt32.self) ?? 0) != 0
                && (AudioProcessWatcher.read(object, kAudioProcessPropertyPID, as: pid_t.self) ?? own) != own
        }
    }

    /// Goes under over 1.5 s. False when nothing is playing or the tap could not be made (then nothing is held).
    @discardableResult
    func goUnder() -> Bool {
        pending?.cancel()
        pending = nil
        if isActive, let renderer {
            renderer.dsp.target = 1
            return true
        }
        let playing = Self.playingProcesses()
        guard !playing.isEmpty else { return false }
        processes = playing
        guard build(strength: 0) else {
            release()
            return false
        }
        renderer?.dsp.target = 1
        isActive = true
        watchOutput()
        // The permission has no direct check: a second of nothing but silence from processes that are playing means
        // the tap is not allowed (or the track is silent), and this break pauses instead.
        let check = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isActive, let renderer = self.renderer else { return }
                if renderer.dsp.inputPeak == 0 {
                    self.log.info("muffle.silent: treating as not allowed")
                    Prefs.set("denied", .breaksMufflePermission)
                    self.release()
                    self.onFailed?()
                } else {
                    Prefs.set("allowed", .breaksMufflePermission)
                }
            }
        }
        pending = check
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: check)
        return true
    }

    /// Comes up from wherever it got to, then lets go of the tap.
    func comeUp() {
        guard isActive, let renderer else { return }
        pending?.cancel()
        renderer.dsp.target = 0
        let wait = UnderwaterProfile.rampSeconds * renderer.dsp.strength + 0.25
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.release() } }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
        log.info("muffle.comeUp from \(renderer.dsp.strength, privacy: .public)")
    }

    // MARK: Building and releasing

    private func build(strength: Double) -> Bool {
        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.muteBehavior = .mutedWhenTapped
        description.isPrivate = true
        var newTap = AudioObjectID(kAudioObjectUnknown)
        var status = AudioHardwareCreateProcessTap(description, &newTap)
        guard status == noErr else { return fail("tap", status) }
        tap = newTap
        guard let output = Self.defaultOutputUID() else { return fail("output uid", -1) }
        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Island Muffle",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: output,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                              kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        var newAggregate = AudioObjectID(kAudioObjectUnknown)
        status = AudioHardwareCreateAggregateDevice(settings as CFDictionary, &newAggregate)
        guard status == noErr else { return fail("aggregate", status) }
        aggregate = newAggregate
        let rate = Self.read(aggregate, kAudioDevicePropertyNominalSampleRate, as: Float64.self) ?? 48_000
        let renderer = MuffleRenderer(dsp: UnderwaterDSP(sampleRate: rate, channels: 2, strength: strength))
        self.renderer = renderer
        var newProc: AudioDeviceIOProcID?
        status = AudioDeviceCreateIOProcIDWithBlock(&newProc, aggregate, ioQueue) { _, input, _, output, _ in
            renderer.render(input: input, output: output)
        }
        guard status == noErr, let newProc else { return fail("ioproc", status) }
        procID = newProc
        status = AudioDeviceStart(aggregate, newProc)
        guard status == noErr else { return fail("start", status) }
        log.info("""
            muffle.built processes=\(self.processes.count, privacy: .public) rate=\(rate, privacy: .public) \
            tapFormat=\(Self.formatText(tapFormat: self.tap), privacy: .public) \
            latencyMs=\(self.latencyMs(), privacy: .public)
            """)
        return true
    }

    private func fail(_ step: String, _ status: OSStatus) -> Bool {
        log.error("muffle.failed step=\(step, privacy: .public) status=\(status, privacy: .public)")
        return false
    }

    /// Lets go of everything at once (the original audio returns unmuted).
    private func release() {
        if aggregate != kAudioObjectUnknown, let procID {
            AudioDeviceStop(aggregate, procID)
            AudioDeviceDestroyIOProcID(aggregate, procID)
        }
        procID = nil
        if aggregate != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregate) }
        aggregate = AudioObjectID(kAudioObjectUnknown)
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        tap = AudioObjectID(kAudioObjectUnknown)
        renderer = nil
        isActive = false
        unwatchOutput()
        log.info("muffle.released")
    }

    // MARK: Output changes

    private func watchOutput() {
        guard outputListener == nil else { return }
        var address = Self.defaultOutputAddress
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.outputChanged() } }
        }
        outputListener = listener
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
    }

    private func unwatchOutput() {
        guard let listener = outputListener else { return }
        var address = Self.defaultOutputAddress
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        outputListener = nil
    }

    /// Rebuilds on the new output at the current strength and target; lets go if that fails.
    private func outputChanged() {
        guard isActive, let old = renderer else { return }
        let strength = old.dsp.strength, target = old.dsp.target
        let listener = outputListener
        outputListener = nil   // keep the listener through the release below
        release()
        outputListener = listener
        guard build(strength: strength) else {
            log.error("muffle.outputChanged: rebuild failed, letting go")
            release()
            return
        }
        renderer?.dsp.target = target
        isActive = true
        log.info("muffle.outputChanged: rebuilt at \(strength, privacy: .public)")
    }

    // MARK: Core Audio reads

    private static var defaultOutputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    private static func defaultOutputUID() -> String? {
        guard let device = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice,
                                as: AudioObjectID.self) else { return nil }
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
    }

    private static func read<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                                 as type: T.Type, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        let value = UnsafeMutableRawPointer.allocate(byteCount: MemoryLayout<T>.size, alignment: MemoryLayout<T>.alignment)
        defer { value.deallocate() }
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, value) == noErr else { return nil }
        return value.load(as: T.self)
    }

    private static func formatText(tapFormat tap: AudioObjectID) -> String {
        guard let f = read(tap, kAudioTapPropertyFormat, as: AudioStreamBasicDescription.self) else { return "unknown" }
        return "\(f.mSampleRate)Hz ch=\(f.mChannelsPerFrame) bits=\(f.mBitsPerChannel) flags=\(f.mFormatFlags)"
    }

    /// The output side's latency, safety offset and buffer, in milliseconds.
    private func latencyMs() -> Double {
        let rate = Self.read(aggregate, kAudioDevicePropertyNominalSampleRate, as: Float64.self) ?? 48_000
        let latency = Self.read(aggregate, kAudioDevicePropertyLatency, as: UInt32.self, scope: kAudioObjectPropertyScopeOutput) ?? 0
        let safety = Self.read(aggregate, kAudioDevicePropertySafetyOffset, as: UInt32.self, scope: kAudioObjectPropertyScopeOutput) ?? 0
        let buffer = Self.read(aggregate, kAudioDevicePropertyBufferFrameSize, as: UInt32.self) ?? 0
        return Double(latency + safety + buffer) / rate * 1000
    }
}

/// Runs on the IO queue: copies the tap's stereo input into a scratch buffer, runs the DSP, writes every output
/// channel (left to channel 0, right to the rest). Nothing here allocates after init.
final class MuffleRenderer: @unchecked Sendable {
    let dsp: UnderwaterDSP
    private var scratch = [Float](repeating: 0, count: 8192 * 2)

    init(dsp: UnderwaterDSP) {
        self.dsp = dsp
    }

    func render(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>) {
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outputs = UnsafeMutableAudioBufferListPointer(output)
        guard let first = inputs.first, first.mDataByteSize > 0 else {
            for buffer in outputs { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
            return
        }
        // Interleaved stereo from either one two-channel buffer or two one-channel buffers.
        let inChannels = Int(first.mNumberChannels)
        let frames = min(Int(first.mDataByteSize) / MemoryLayout<Float>.size / max(1, inChannels), scratch.count / 2)
        scratch.withUnsafeMutableBufferPointer { s in
            for frame in 0..<frames {
                for channel in 0..<2 {
                    let value: Float
                    if inChannels >= 2 {
                        value = first.mData!.assumingMemoryBound(to: Float.self)[frame * inChannels + channel]
                    } else if inputs.count > channel, let data = inputs[channel].mData {
                        value = data.assumingMemoryBound(to: Float.self)[frame]
                    } else {
                        value = first.mData!.assumingMemoryBound(to: Float.self)[frame]
                    }
                    s[frame * 2 + channel] = value
                }
            }
            dsp.process(s.baseAddress!, frames: frames)
            for buffer in outputs {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let channels = Int(buffer.mNumberChannels)
                let outFrames = min(frames, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / max(1, channels))
                for frame in 0..<outFrames {
                    for channel in 0..<channels {
                        data[frame * channels + channel] = s[frame * 2 + min(channel, 1)]
                    }
                }
            }
        }
    }
}
```

Note for the implementer: a multi-buffer (non-interleaved) output device has one buffer per channel, each with
`mNumberChannels == 1`, so the loop above writes the left channel to every buffer. Task 2's checkpoint listens for
that; if a stereo device plays mono, map buffer index to channel (`min(bufferIndex, 1)`) and ledger it.

- [ ] **Step 5: Own a muffler and the debug route**

In `BreaksFeature`, add the property after `private var mediaPause = BreakMediaPause()`:

```swift
    /// The break muffle (2026-10-09). Wired to breaks in Task 4; the debug route drives it directly.
    let muffler = AudioMuffler()
```

and a method near the other debug methods:

```swift
    /// Muffles for `seconds` without a break, going under and coming up as a break would.
    func debugMuffle(for seconds: TimeInterval) {
        guard muffler.goUnder() else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            MainActor.assumeIsolated { self?.muffler.comeUp() }
        }
    }
```

In `DebugRouter.runBreaksDebug`'s switch, add `case "muffle": breaks.debugMuffle(for: min(60, max(3, seconds ?? 10)))`.

- [ ] **Step 6: Build and install**

Run: `swift build 2>&1 | grep -E "error|Build complete" && swift test 2>&1 | grep -E "✘|Test run with" | tail -1 && ./scripts/install.sh >/dev/null && echo installed`
Expected: `Build complete!`, all pass, `installed`.

- [ ] **Step 7: The probe (CHECKPOINT with Isaac)**

Tell Isaac what will happen and ask him to play music (in any app) on the MacBook speakers. Then:

1. `open -g "island://debug?breaks=muffle&seconds=10"`. The first time, macOS asks whether Island may record system
   audio; Isaac answers. Read the log:
   `/usr/bin/log show --last 1m --info --predicate 'subsystem == "com.4thstreet.island" AND category == "muffle"' --style compact`
   Expected: `muffle.built ... rate=... tapFormat=... latencyMs=...`, then `muffle.comeUp`, then `muffle.released`.
2. Ask Isaac: was the original muted (no doubled sound), did it go muffled and come back, any clicks, any pitch change?
3. Repeat on the Studio Display speakers if connected, and on AirPods. Record each output's `latencyMs` (wired target
   under 100).
4. With AirPods: start a 20 s muffle, then have Isaac connect or disconnect them mid-muffle. Expected log:
   `muffle.outputChanged: rebuilt at ...` (Review Focus 1).
5. Start a 20 s muffle and run `killall Island` 3 s in; Isaac confirms the music came straight back (Review Focus 2).
   Reopen Island with `open -g /Applications/Island.app`.
6. If permission was denied: the log shows `muffle.silent: treating as not allowed` and
   `defaults read com.4thstreet.island breaks.muffle.permission` prints `denied` (Review Focus 4).

STOP if any of these fail in a way a ruling cannot fix (no sound at all, sound doubled, or pitch shifted): report to
Isaac with the log lines and the fallback (volume only, no muffle). Otherwise ledger every measured number.

- [ ] **Step 8: Commit**

```bash
git add Sources Tests Resources/Info.plist
git commit -m "feat(breaks): AudioMuffler: a private tap of what is playing, through the underwater sound"
```

---

### Task 3: The setting and its policy (IslandCore)

**Files:**
- Create: `Sources/IslandCore/Breaks/BreakMusic.swift`
- Modify: `Sources/IslandCore/Settings/PrefKey.swift`, `Sources/IslandCore/Settings/SettingsPage.swift`
- Test: `Tests/IslandCoreTests/BreakMusicTests.swift`, `Tests/IslandCoreTests/SettingsPagesTests.swift`

**Interfaces:**
- Produces: `BreakMusic` (`.muffle`, `.pause`, `.keepPlaying`; `title`; `setting(stored:legacyPauseMedia:)`);
  `BreakMusicAction` (`.muffle`, `.pause`, `.none`); `BreakMusicPolicy.atBreakStart(_:othersPlaying:)`;
  `PrefKey.breaksMusic` ("breaks.music", control on Breaks). `breaks.pauseMedia` becomes stored state on Breaks.

- [ ] **Step 1: Write the failing tests**

`Tests/IslandCoreTests/BreakMusicTests.swift`:

```swift
import Testing
@testable import IslandCore

@Suite struct BreakMusicTests {
    @Test func theChoicesAndTheirNames() {
        #expect(BreakMusic.allCases == [.muffle, .pause, .keepPlaying])
        #expect(BreakMusic.allCases.map(\.title) == ["Muffle", "Pause", "Keep playing"])
    }

    @Test func theOldSwitchCarriesOver() {
        #expect(BreakMusic.setting(stored: "", legacyPauseMedia: nil) == .muffle)
        #expect(BreakMusic.setting(stored: "", legacyPauseMedia: true) == .muffle)
        #expect(BreakMusic.setting(stored: "", legacyPauseMedia: false) == .keepPlaying)
        #expect(BreakMusic.setting(stored: "pause", legacyPauseMedia: false) == .pause)
        #expect(BreakMusic.setting(stored: "garbage", legacyPauseMedia: nil) == .muffle)
    }

    @Test func whatABreakDoesToTheMusic() {
        #expect(BreakMusicPolicy.atBreakStart(.muffle, othersPlaying: true) == .muffle)
        #expect(BreakMusicPolicy.atBreakStart(.muffle, othersPlaying: false) == .none)
        #expect(BreakMusicPolicy.atBreakStart(.pause, othersPlaying: true) == .pause)
        #expect(BreakMusicPolicy.atBreakStart(.pause, othersPlaying: false) == .pause)
        #expect(BreakMusicPolicy.atBreakStart(.keepPlaying, othersPlaying: true) == .none)
    }
}
```

In `SettingsPagesTests`: in `eachControlIsOnThePageThatOwnsItsFeature`'s `.breaks` set, replace `.breaksPauseMedia`
with `.breaksMusic`; in `storedStateHasNoControl`'s set, add `.breaksPauseMedia`.

- [ ] **Step 2: Run them to see them fail**

Run: `swift test --filter "BreakMusicTests|SettingPageTests" 2>&1 | grep error: | head -2`
Expected: `cannot find 'BreakMusic' in scope`.

- [ ] **Step 3: Implement**

`Sources/IslandCore/Breaks/BreakMusic.swift`:

```swift
import Foundation

/// What a break does to the music (`breaks.music`, 2026-10-09 muffle spec).
public enum BreakMusic: String, CaseIterable, Sendable {
    case muffle, pause, keepPlaying

    public var title: String {
        switch self {
        case .muffle: return "Muffle"
        case .pause: return "Pause"
        case .keepPlaying: return "Keep playing"
        }
    }

    /// The stored choice; with none, the old "Pause media during breaks" switch decides: off keeps playing.
    public static func setting(stored: String, legacyPauseMedia: Bool?) -> BreakMusic {
        if let choice = BreakMusic(rawValue: stored) { return choice }
        return legacyPauseMedia == false ? .keepPlaying : .muffle
    }
}

public enum BreakMusicAction: Equatable, Sendable {
    case muffle, pause, none
}

public enum BreakMusicPolicy {
    /// At a break's start. Pause leaves "is anything playing" to the existing Now Playing check.
    public static func atBreakStart(_ setting: BreakMusic, othersPlaying: Bool) -> BreakMusicAction {
        switch setting {
        case .muffle: return othersPlaying ? .muffle : .none
        case .pause: return .pause
        case .keepPlaying: return .none
        }
    }
}
```

In `PrefKey`, after `case breaksMufflePermission`:

```swift
    /// `BreakMusic` raw value; empty until chosen, when `breaks.pauseMedia` decides (2026-10-09).
    case breaksMusic = "breaks.music"
```

In `SettingsPage.placement(of:)`: move `.breaksPauseMedia` from the `.control(.breaks)` list to the `.stored(.breaks)`
list, and add `.breaksMusic` to the `.control(.breaks)` list.

- [ ] **Step 4: Run all tests**

Run: `swift test 2>&1 | grep -E "error:|✘|Test run with" | tail -3`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/IslandCore Tests/IslandCoreTests
git commit -m "feat(core): the break music setting, its policy and the old switch's carry-over"
```

---

### Task 4: Breaks muffle the music

**Files:**
- Modify: `Sources/Island/Features/Breaks/BreaksFeature.swift` (`handle(_:now:)`, `reset(settings:keepToday:)`, init)

**Interfaces:**
- Consumes: `AudioMuffler` (Task 2), `BreakMusic`, `BreakMusicPolicy` (Task 3), the existing `mediaPause`,
  `sendMedia`, `mediaIsPlaying`, `smartPause()`.

- [ ] **Step 1: The setting, read once per break**

Add to `BreaksFeature`:

```swift
    private var musicSetting: BreakMusic {
        BreakMusic.setting(stored: Prefs.string(.breaksMusic),
                           legacyPauseMedia: UserDefaults.standard.object(forKey: PrefKey.breaksPauseMedia.rawValue) as? Bool)
    }

    /// The muffle could not run: this break pauses the Now Playing app instead, as before.
    private func pauseInstead() {
        if let command = mediaPause.breakStarted(isPlaying: mediaIsPlaying(), enabled: true) { sendMedia(command) }
    }
```

and at the end of `init`, `muffler.onFailed = { [weak self] in self?.pauseInstead() }`.

- [ ] **Step 2: Break start and end**

In `handle(_:now:)`, replace the `.breakStarted` case's media lines

```swift
                if let command = mediaPause.breakStarted(isPlaying: mediaIsPlaying(), enabled: Prefs.bool(.breaksPauseMedia)) {
                    sendMedia(command)
                }
```

with

```swift
                switch BreakMusicPolicy.atBreakStart(musicSetting, othersPlaying: !AudioMuffler.playingProcesses().isEmpty) {
                case .muffle: if !muffler.goUnder() { pauseInstead() }
                case .pause: pauseInstead()
                case .none: break
                }
```

and in the `.breakEnded` case, before the existing `mediaPause.breakEnded` line, add `muffler.comeUp()`.

In `reset(settings:keepToday:)`, after the existing "Breaks turned off mid-break" line, add `muffler.comeUp()`.

- [ ] **Step 3: Build, test, install**

Run: `swift build 2>&1 | grep -E "error|Build complete" && swift test 2>&1 | grep -E "✘|Test run with" | tail -1 && ./scripts/install.sh >/dev/null && echo installed`

- [ ] **Step 4: Verify with music playing (Isaac plays music; the log is the evidence)**

Log command: `/usr/bin/log show --last 2m --info --predicate 'subsystem == "com.4thstreet.island" AND category == "muffle"' --style compact`

1. `open -g "island://debug?breaks=now&seconds=8"`: log shows `muffle.built`, then about 8 s later `muffle.comeUp from 1`,
   then `muffle.released`.
2. Skip in the first half second (Review Focus 3): `open -g "island://debug?breaks=now&seconds=8"` then 0.5 s later
   `open -g "island://debug?breaks=end"`: log shows `muffle.comeUp from` a value near 0.33, then `muffle.released`.
3. A call ends the break: `open -g "island://debug?breaks=now&seconds=20"`, then 3 s later
   `open -g "island://debug?breaks=call&seconds=10"`: `muffle.comeUp` follows, and no Play command is sent (the
   existing rule for calls).
4. `defaults write com.4thstreet.island breaks.music -string pause`, a debug break: the music pauses and plays again
   after (no `muffle.built`). Then `keepPlaying`: nothing happens. Then `defaults delete com.4thstreet.island breaks.music`.

- [ ] **Step 5: Commit**

```bash
git add Sources/Island
git commit -m "feat(breaks): breaks muffle the music, pausing instead when the muffle cannot run"
```

---

### Task 5: Settings

**Files:**
- Modify: `Sources/Island/Settings/BreaksSettings.swift`

**Interfaces:**
- Consumes: `BreakMusic` (Task 3), `PrefKey.breaksMusic`, `PrefKey.breaksMufflePermission`.

- [ ] **Step 1: Replace the switch with the picker and the permission row**

Replace `@AppStorage(PrefKey.breaksPauseMedia.rawValue) private var pauseMedia = true` with:

```swift
    @AppStorage(PrefKey.breaksMusic.rawValue) private var music = ""
    @AppStorage(PrefKey.breaksMufflePermission.rawValue) private var mufflePermission = ""
```

Replace the `ToggleRow(title: "Pause media during breaks", ...)` with:

```swift
                    PickerRow(title: "During a break, music", selection: musicChoice) {
                        ForEach(BreakMusic.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    if musicChoice.wrappedValue == .muffle {
                        SettingsRow(title: "System audio", caption: muffleCaption) {
                            Button("Open Privacy & Security") {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                        }
                    }
```

and add to `BreaksSettings`:

```swift
    /// The stored choice, or what the old switch carries over to until one is made.
    private var musicChoice: Binding<BreakMusic> {
        Binding(get: { BreakMusic.setting(stored: music, legacyPauseMedia: UserDefaults.standard.object(forKey: PrefKey.breaksPauseMedia.rawValue) as? Bool) },
                set: { music = $0.rawValue })
    }

    private var muffleCaption: String {
        switch mufflePermission {
        case "allowed": return "Allowed. Music goes quiet and muffled for the break, then comes back."
        case "denied": return "Not allowed, breaks pause music instead."
        default: return "macOS asks the first time a break muffles music."
        }
    }
```

- [ ] **Step 2: Build, install, verify**

Run: `swift build 2>&1 | grep -E "error|Build complete" && ./scripts/install.sh >/dev/null`.
The picker sits below the fold of the Breaks page, and the agent cannot scroll Isaac's window. Ask Isaac to open
Settings > Breaks, scroll to "Before and after a break", and confirm: the picker shows Muffle (or Keep playing if he
had turned the old switch off), and the System audio row's caption matches
`defaults read com.4thstreet.island breaks.muffle.permission` (Review Focus 4). Then have him pick Pause and check
`defaults read com.4thstreet.island breaks.music` prints `pause`, and pick Muffle again.

- [ ] **Step 3: Commit**

```bash
git add Sources/Island/Settings/BreaksSettings.swift
git commit -m "feat(settings): During a break, music: Muffle, Pause or Keep playing, with the permission's status"
```

---

### Task 6: Final check

- [ ] **Step 1:** `swift test` (all pass), `./scripts/install.sh`, `./scripts/check-shared-assets.sh build/Island.app`
  (exit 0).
- [ ] **Step 2:** CPU: start `island://debug?breaks=muffle&seconds=30` with music playing, then
  `top -l 3 -s 2 -pid $(pgrep -x Island) -stats cpu | tail -1`. Expected under 2 (percent of one core) above Island's
  idle reading taken the same way before.
- [ ] **Step 3:** Isaac's listening pass on a real break: strength right? Any change goes in `UnderwaterProfile`
  (one constant), with its test updated.
- [ ] **Step 4:** Amend the spec: the tap is a mixdown of the processes playing at break start (audio started during
  a break is not muffled); the probe was Task 2 after the pure DSP. Commit.
- [ ] **Step 5:** Report in Isaac's format and ask whether to merge.
