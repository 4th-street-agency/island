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
        guard let device = Self.defaultOutputDevice(), let output = Self.uid(of: device) else { return fail("output uid", -1) }
        // A display or interface with microphones puts its own input buffers before the tap's (final review I1).
        let deviceInputs = Self.inputBufferCount(of: device)
        let stereoPair = Self.stereoPair(of: device)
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
        let renderer = MuffleRenderer(dsp: UnderwaterDSP(sampleRate: rate, channels: 2, strength: strength),
                                      tapIndex: MuffleRouting.tapBufferIndex(outputDeviceInputBuffers: deviceInputs),
                                      stereoPair: stereoPair)
        self.renderer = renderer
        var newProc: AudioDeviceIOProcID?
        status = AudioDeviceCreateIOProcIDWithBlock(&newProc, aggregate, ioQueue) { _, input, _, output, _ in
            renderer.render(input: input, output: output)
        }
        guard status == noErr, let newProc else { return fail("ioproc", status) }
        procID = newProc
        // Keep the device's own microphones off: only the tap's input is read.
        if deviceInputs > 0 { Self.turnOffInputs(deviceInputs, of: aggregate, proc: newProc) }
        status = AudioDeviceStart(aggregate, newProc)
        guard status == noErr else { return fail("start", status) }
        log.info("""
            muffle.built processes=\(self.processes.count, privacy: .public) rate=\(rate, privacy: .public) \
            deviceInputs=\(deviceInputs, privacy: .public) pair=\(stereoPair.0, privacy: .public),\(stereoPair.1, privacy: .public) \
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

    private static func defaultOutputDevice() -> AudioObjectID? {
        read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, as: AudioObjectID.self)
    }

    /// How many input buffers the device has (microphones on a display or interface).
    private static func inputBufferCount(of device: AudioObjectID) -> Int {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration,
                                                 mScope: kAudioObjectPropertyScopeInput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 16)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.count
    }

    /// The device's stereo pair, 0-based (Audio MIDI Setup can move it off channels 1 and 2).
    private static func stereoPair(of device: AudioObjectID) -> (Int, Int) {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyPreferredChannelsForStereo,
                                                 mScope: kAudioObjectPropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var pair: (UInt32, UInt32) = (1, 2)
        var size = UInt32(MemoryLayout<(UInt32, UInt32)>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &pair) == noErr,
              pair.0 >= 1, pair.1 >= 1 else { return (0, 1) }
        return (Int(pair.0) - 1, Int(pair.1) - 1)
    }

    /// Turns the first `count` input streams off for this IOProc, so the device's microphones never open.
    private static func turnOffInputs(_ count: Int, of device: AudioObjectID, proc: AudioDeviceIOProcID) {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyIOProcStreamUsage,
                                                 mScope: kAudioObjectPropertyScopeInput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else { return }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 16)
        defer { raw.deallocate() }
        raw.storeBytes(of: unsafeBitCast(proc, to: UnsafeMutableRawPointer.self), as: UnsafeMutableRawPointer.self)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, raw) == noErr else { return }
        let usage = raw.assumingMemoryBound(to: AudioHardwareIOProcStreamUsage.self)
        let streams = Int(usage.pointee.mNumberStreams)
        let offset = MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mStreamIsOn) ?? 12
        let flags = raw.advanced(by: offset).assumingMemoryBound(to: UInt32.self)
        for index in 0..<min(count, streams) { flags[index] = 0 }
        AudioObjectSetPropertyData(device, &address, 0, nil, size, raw)
    }

    private static func uid(of device: AudioObjectID) -> String? {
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

/// Runs on the IO queue: copies the tap's stereo input into a scratch buffer, runs the DSP, writes left and right
/// to the output's stereo pair (`MuffleRouting`). Nothing here allocates after init.
final class MuffleRenderer: @unchecked Sendable {
    let dsp: UnderwaterDSP
    private let tapIndex: Int
    private let stereoPair: (Int, Int)
    private var scratch = [Float](repeating: 0, count: 8192 * 2)

    init(dsp: UnderwaterDSP, tapIndex: Int, stereoPair: (Int, Int)) {
        self.dsp = dsp
        self.tapIndex = tapIndex
        self.stereoPair = stereoPair
    }

    func render(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>) {
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outputs = UnsafeMutableAudioBufferListPointer(output)
        // The tap's buffer follows the output device's own inputs (final review I1).
        let index = tapIndex < inputs.count ? tapIndex : 0
        guard index < inputs.count, inputs[index].mDataByteSize > 0, inputs[index].mData != nil else {
            for buffer in outputs { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
            return
        }
        // Interleaved stereo from either one two-channel buffer, or two one-channel buffers from the tap's index.
        let first = inputs[index]
        let inChannels = Int(first.mNumberChannels)
        let frames = min(Int(first.mDataByteSize) / MemoryLayout<Float>.size / max(1, inChannels), scratch.count / 2)
        scratch.withUnsafeMutableBufferPointer { s in
            for frame in 0..<frames {
                for channel in 0..<2 {
                    let value: Float
                    if inChannels >= 2 {
                        value = first.mData!.assumingMemoryBound(to: Float.self)[frame * inChannels + channel]
                    } else if index + channel < inputs.count, let data = inputs[index + channel].mData {
                        value = data.assumingMemoryBound(to: Float.self)[frame]
                    } else {
                        value = first.mData!.assumingMemoryBound(to: Float.self)[frame]
                    }
                    s[frame * 2 + channel] = value
                }
            }
            dsp.process(s.baseAddress!, frames: frames)
            MuffleRouting.write(stereo: s.baseAddress!, frames: frames, into: outputs, stereoPair: stereoPair)
        }
    }
}
