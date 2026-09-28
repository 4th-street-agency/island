import AudioToolbox
import CoreAudio
import CoreGraphics
import Foundation
import IslandCore

enum AudioOutput {
    static let defaultDeviceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
    static let volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)
    static let muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    static func defaultDevice() -> AudioObjectID? {
        var address = defaultDeviceAddress
        var device = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != 0 ? device : nil
    }

    static func volume(of device: AudioObjectID) -> Float? {
        var address = volumeAddress
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    static func isMuted(_ device: AudioObjectID) -> Bool {
        var address = muteAddress
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr && value != 0
    }
}

/// Display brightness through the private DisplayServices framework (read only).
enum DisplayBrightness {
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32

    private static let getBrightness: GetBrightness? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let symbol = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(symbol, to: GetBrightness.self)
    }()

    static func level(of display: CGDirectDisplayID = CGMainDisplayID()) -> Float? {
        guard let getBrightness else { return nil }
        var value: Float = 0
        return getBrightness(display, &value) == 0 ? value : nil
    }
}

@MainActor
final class HUDFeature: IslandFeature {
    private let hub: ActivityHub
    private var running = false
    private var device: AudioObjectID?
    private var lastVolume: Float?
    private var lastMuted: Bool?
    private var lastBrightness: Float?
    private var brightnessTimer: Timer?
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private var muteListener: AudioObjectPropertyListenerBlock?
    private var deviceListener: AudioObjectPropertyListenerBlock?

    init(hub: ActivityHub) {
        self.hub = hub
    }

    func syncWithPrefs() {
        let enabled = Prefs.bool(.hudEnabled)
        if enabled, !running { start() } else if !enabled, running { stop() }
        if running && Prefs.bool(.hudHideSystem) { SystemHUDSuppressor.shared.enable() }
        else { SystemHUDSuppressor.shared.disable() }
    }

    private func start() {
        running = true
        bindDefaultDevice()
        var address = AudioOutput.defaultDeviceAddress
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.bindDefaultDevice() }
        }
        deviceListener = listener
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        lastBrightness = DisplayBrightness.level()
        brightnessTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkBrightness() }
        }
    }

    private func stop() {
        running = false
        unbindDevice()
        if let deviceListener {
            var address = AudioOutput.defaultDeviceAddress
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, deviceListener)
        }
        deviceListener = nil
        brightnessTimer?.invalidate()
        brightnessTimer = nil
    }

    private func bindDefaultDevice() {
        unbindDevice()
        guard let id = AudioOutput.defaultDevice() else { return }
        device = id
        lastVolume = AudioOutput.volume(of: id)
        lastMuted = AudioOutput.isMuted(id)
        let volume: AudioObjectPropertyListenerBlock = { [weak self] _, _ in MainActor.assumeIsolated { self?.volumeChanged() } }
        let mute: AudioObjectPropertyListenerBlock = { [weak self] _, _ in MainActor.assumeIsolated { self?.volumeChanged() } }
        volumeListener = volume
        muteListener = mute
        var volumeAddress = AudioOutput.volumeAddress
        var muteAddress = AudioOutput.muteAddress
        AudioObjectAddPropertyListenerBlock(id, &volumeAddress, .main, volume)
        AudioObjectAddPropertyListenerBlock(id, &muteAddress, .main, mute)
    }

    private func unbindDevice() {
        guard let id = device else { return }
        var volumeAddress = AudioOutput.volumeAddress
        var muteAddress = AudioOutput.muteAddress
        if let volumeListener { AudioObjectRemovePropertyListenerBlock(id, &volumeAddress, .main, volumeListener) }
        if let muteListener { AudioObjectRemovePropertyListenerBlock(id, &muteAddress, .main, muteListener) }
        volumeListener = nil
        muteListener = nil
        device = nil
    }

    private func volumeChanged() {
        guard let id = device, let volume = AudioOutput.volume(of: id) else { return }
        let muted = AudioOutput.isMuted(id)
        defer { lastVolume = volume; lastMuted = muted }
        guard volume != lastVolume || muted != lastMuted else { return }
        show(title: "Volume", level: Double(volume), symbol: HUDSymbols.volume(level: Double(volume), muted: muted), muted: muted)
    }

    private func checkBrightness() {
        guard let level = DisplayBrightness.level() else { return }
        defer { lastBrightness = level }
        guard let last = lastBrightness, abs(level - last) > 0.004 else { return }
        show(title: "Brightness", level: Double(level), symbol: HUDSymbols.brightness(level: Double(level)), muted: false)
    }

    private func show(title: String, level: Double, symbol: String, muted: Bool) {
        SystemHUDSuppressor.shared.reassert()
        let now = Date()
        hub.send(.upsert(LiveActivity(
            id: "hud", kind: .hud, presentation: .compactWide, startedAt: now, expiresAt: now.addingTimeInterval(1.5),
            title: title, subtitle: muted ? "Muted" : "\(Int((level * 100).rounded()))%", symbol: symbol,
            progress: muted ? 0 : level)))
    }
}
