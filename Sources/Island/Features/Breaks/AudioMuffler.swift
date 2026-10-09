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
    /// Whether the Now Playing app reports it is playing: a silent tap means "not allowed" only then.
    var nowPlayingIsPlaying: () -> Bool = { false }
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
        // The permission has no direct check: a second of nothing but silence while music is playing means the tap
        // is not allowed, and this break pauses instead. Silence with no music is an app holding a silent output open.
        let check = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isActive, let renderer = self.renderer else { return }
                if renderer.dsp.inputPeak == 0 {
                    switch BreakMusicPolicy.afterSilence(nowPlayingIsPlaying: self.nowPlayingIsPlaying()) {
                    case .notAllowed:
                        self.log.info("muffle.silent: music is playing, treating as not allowed")
                        Prefs.set("denied", .breaksMufflePermission)
                        self.release()
                        self.onFailed?()
                    case .nothingAudible:
                        self.log.info("muffle.silent: nothing audible, letting go")
                        self.release()
                    }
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
