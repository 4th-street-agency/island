import AppKit
import ApplicationServices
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

    /// False for outputs without software volume (some HDMI and DisplayPort devices); their keys pass through.
    static func canSetVolume(_ device: AudioObjectID) -> Bool { isSettable(volumeAddress, on: device) }
    static func canMute(_ device: AudioObjectID) -> Bool { isSettable(muteAddress, on: device) }

    @discardableResult
    static func setVolume(_ level: Float, on device: AudioObjectID) -> Bool {
        var address = volumeAddress
        var value = Float32(min(1, max(0, level)))
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value) == noErr
    }

    @discardableResult
    static func setMuted(_ muted: Bool, on device: AudioObjectID) -> Bool {
        var address = muteAddress
        var value = UInt32(muted ? 1 : 0)
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }

    private static func isSettable(_ address: AudioObjectPropertyAddress, on device: AudioObjectID) -> Bool {
        var address = address
        guard AudioObjectHasProperty(device, &address) else { return false }
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }
}

/// Display brightness through the private DisplayServices framework, loaded with dlopen.
enum DisplayBrightness {
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias CanChangeBrightness = @convention(c) (CGDirectDisplayID) -> Bool

    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)

    private static let getBrightness: GetBrightness? = {
        guard let handle, let symbol = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(symbol, to: GetBrightness.self)
    }()

    private static let setBrightness: SetBrightness? = {
        guard let handle, let symbol = dlsym(handle, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(symbol, to: SetBrightness.self)
    }()

    private static let canChangeBrightness: CanChangeBrightness? = {
        guard let handle, let symbol = dlsym(handle, "DisplayServicesCanChangeBrightness") else { return nil }
        return unsafeBitCast(symbol, to: CanChangeBrightness.self)
    }()

    static func level(of display: CGDirectDisplayID = CGMainDisplayID()) -> Float? {
        guard let getBrightness else { return nil }
        var value: Float = 0
        return getBrightness(display, &value) == 0 ? value : nil
    }

    /// False when the display has no software brightness (most third party monitors); their keys pass through.
    static func canChange(_ display: CGDirectDisplayID) -> Bool {
        guard let canChangeBrightness, setBrightness != nil, level(of: display) != nil else { return false }
        return canChangeBrightness(display)
    }

    /// The level of every active display whose brightness can be changed.
    static func adjustableLevels() -> [CGDirectDisplayID: Float] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count = UInt32(0)
        guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [:] }
        var levels: [CGDirectDisplayID: Float] = [:]
        for id in ids.prefix(Int(count)) where canChange(id) {
            if let value = level(of: id) { levels[id] = value }
        }
        return levels
    }

    static func set(_ level: Float, on display: CGDirectDisplayID) -> Bool {
        guard let setBrightness else { return false }
        return setBrightness(display, min(1, max(0, level))) == 0
    }
}

@MainActor
final class HUDFeature: IslandFeature {
    private let hub: ActivityHub
    private var running = false
    private var device: AudioObjectID?
    private var lastVolume: Float?
    private var lastMuted: Bool?
    private var lastBrightness: [CGDirectDisplayID: Float] = [:]
    private var brightnessTimer: Timer?
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private var muteListener: AudioObjectPropertyListenerBlock?
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var keyTap: MediaKeyTap?
    /// The last level Island set itself (`noteIslandChange`), with when, so the listeners skip its echo.
    private var lastIslandChange: (change: MediaKeyTap.Change, at: Date)?
    /// The id of the HUD activity last sent: `hudID`, or `EdgeChips.trackpadHUDID` for a slide's.
    private var shownHUDID: String?
    private lazy var focusWatcher = FocusBannerWatcher { [weak self] change in self?.showFocus(change) }
    private var trustTimer: Timer?
    private var revokeTimer: Timer?
    private var launchObserver: NSObjectProtocol?
    private var loggedTapFailure = false

    /// Apps whose own active media key tap would sit ahead of Island's if they launch after it.
    private static let keyRivals: Set<String> = ["pro.betterdisplay.BetterDisplay"]
    private static let focusTintHex = "#7D7AFF"
    private static let focusOffTintHex = "#8E8E93"
    /// How long the CoreAudio listener and the brightness poll ignore the value the tap or a trackpad slide just set.
    private static let echoWindow: TimeInterval = 0.2
    /// The HUD for a key press or a change made outside Island.
    private nonisolated static let hudID = "hud"

    init(hub: ActivityHub) {
        self.hub = hub
        launchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let id = app?.bundleIdentifier else { return }
            MainActor.assumeIsolated {
                guard Self.keyRivals.contains(id) else { return }
                self?.rivalLaunched()
            }
        }
    }

    /// The displays that show a top island, set through `AppModel.topIslandDisplays`. The key tap takes a key only while
    /// the pointer is on one of them; on a rail display the key reaches macOS, whose overlay shows where the user is
    /// looking (stress test 2026-11-11, Isaac 2026-11-11: decided per key press by the display under the pointer).
    /// Nil until the window manager's first sync, when the tap takes every key as before.
    var topIslandDisplays: Set<CGDirectDisplayID>? {
        didSet { if topIslandDisplays != oldValue { keyTap?.setTopIslandDisplays(topIslandDisplays) } }
    }

    /// Whether any display shows a top island, set through `AppModel.topIslandDisplays`. With only the rail there is
    /// nowhere to draw the HUD, so "Hide the macOS overlay" counts as off and the keys pass through to macOS's own
    /// overlay (controller ruling, final review 2026-11-10, until step 3's native island policy).
    var topIslandShown = true {
        didSet { if topIslandShown != oldValue, running { syncWithPrefs() } }
    }

    func syncWithPrefs() {
        let enabled = Prefs.on(.hudEnabled, .hud)
        if enabled, !running { start() } else if !enabled, running { stop() }
        let hideSystem = MediaKeyPolicy.hidesSystemOverlay(setting: Prefs.bool(.hudHideSystem), topIslandShown: topIslandShown)
        let trusted = AXIsProcessTrusted()
        let osMajor = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        var hiding = MediaKeyPolicy.overlayHiding(hudEnabled: running, hideSystem: hideSystem, trusted: trusted, osMajor: osMajor)
        if hiding == .keyTap, !startKeyTap() {
            hiding = MediaKeyPolicy.overlayHiding(hudEnabled: running, hideSystem: hideSystem, trusted: false, osMajor: osMajor)
        }
        if hiding != .keyTap { keyTap?.stop() }
        if hiding == .pauseHelper { SystemHUDSuppressor.shared.enable() } else { SystemHUDSuppressor.shared.disable() }
        let showFocus = running && Prefs.bool(.hudShowFocus)
        if showFocus, trusted { focusWatcher.start() } else { focusWatcher.stop() }
        watchForTrust(running && (hideSystem || showFocus) && !trusted)
        watchForRevocation(hiding == .keyTap || focusWatcher.isRunning)
    }

    private func startKeyTap() -> Bool {
        let tap = keyTap ?? MediaKeyTap(
            onChange: { [weak self] change in self?.keyTapChanged(change) },
            onTrustLost: { [weak self] in self?.syncWithPrefs() })
        keyTap = tap
        tap.setTopIslandDisplays(topIslandDisplays)
        if tap.start() { return true }
        if !loggedTapFailure {
            loggedTapFailure = true
            NSLog("Island could not create the media key tap although Accessibility reports trusted")
        }
        return false
    }

    /// Polls for the Accessibility grant only while it matters, then starts the tap.
    private func watchForTrust(_ needed: Bool) {
        guard needed else {
            trustTimer?.invalidate()
            trustTimer = nil
            return
        }
        guard trustTimer == nil else { return }
        trustTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, AXIsProcessTrusted() else { return }
                self.syncWithPrefs()
            }
        }
    }

    /// While the tap runs, notices Accessibility being switched off; syncWithPrefs then tears the tap down and falls back.
    private func watchForRevocation(_ needed: Bool) {
        guard needed else {
            revokeTimer?.invalidate()
            revokeTimer = nil
            return
        }
        guard revokeTimer == nil else { return }
        revokeTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !AXIsProcessTrusted() else { return }
                self.syncWithPrefs()
            }
        }
    }

    /// Island owns the keys: a tap created later is inserted ahead of Island's, so recreate Island's tap to be first again.
    /// Once at launch and once a little later, in case the app installs its tap after it finishes launching.
    private func rivalLaunched() {
        recreateKeyTap()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.recreateKeyTap() }
    }

    private func recreateKeyTap() {
        guard let keyTap, keyTap.isRunning else { return }
        keyTap.stop()
        syncWithPrefs()
    }

    /// The tap already set the level; show exactly that value and remember it so the listeners do not show it again.
    private func keyTapChanged(_ change: MediaKeyTap.Change) {
        guard running else { return }
        showIslandChange(change, id: Self.hudID)
    }

    /// A trackpad slide or the Mute corner set this level: show exactly that value and remember it so the CoreAudio
    /// listener and the brightness poll do not show it again. Shows even while this feature is off, since it is the
    /// fallback when macOS's overlay cannot show it. Its id, `EdgeChips.trackpadHUDID`, keeps it in the menu bar
    /// beside a native Dynamic Island, which never shows a level set in code (osd REPORT.md, 2026-12-13).
    func showIslandChange(_ change: MediaKeyTap.Change) {
        showIslandChange(change, id: EdgeChips.trackpadHUDID)
    }

    /// Remembers a level Island set itself, exactly as `showIslandChange` does, without showing it: for a level macOS's
    /// own overlay showed, or one no overlay update was due for, so the listeners still skip its echo.
    func noteIslandChange(_ change: MediaKeyTap.Change) {
        lastIslandChange = (change, Date())
        switch change {
        case let .volume(level, muted):
            lastVolume = level
            lastMuted = muted
        case let .brightness(level, display):
            lastBrightness[display] = level
        }
    }

    private func showIslandChange(_ change: MediaKeyTap.Change, id: String) {
        noteIslandChange(change)
        switch change {
        case let .volume(level, muted):
            show(id: id, title: "Volume", level: Double(level), symbol: HUDSymbols.volume(level: Double(level), muted: muted),
                 muted: muted)
        case let .brightness(level, _):
            show(id: id, title: "Brightness", level: Double(level), symbol: HUDSymbols.brightness(level: Double(level)),
                 muted: false)
        }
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
        lastBrightness = DisplayBrightness.adjustableLevels()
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
        for change in recentIslandChanges() {
            if case let .volume(level, echoMuted) = change,
               HUDEcho.isVolumeEcho(read: volume, muted: muted, set: level, setMuted: echoMuted) { return }
        }
        // A key passed to macOS for a rail display: macOS's overlay shows it there, so Island's does not show it again
        // on another display's island (review of feat/rail-polish, 2026-11-11).
        if keyTap?.passedVolumeKeyRecently() == true { return }
        show(title: "Volume", level: Double(volume), symbol: HUDSymbols.volume(level: Double(volume), muted: muted), muted: muted)
    }

    /// Polls every display with adjustable brightness and shows the one that changed, if the change is worth showing.
    private func checkBrightness() {
        let levels = DisplayBrightness.adjustableLevels()
        defer { lastBrightness = levels }
        let sinceKey = keyTap?.secondsSinceBrightnessKey()
        let recent = recentIslandChanges()
        for (display, level) in levels {
            guard let last = lastBrightness[display],
                  BrightnessPoll.shouldShow(from: last, to: level, secondsSinceKeyPress: sinceKey) else { continue }
            let isEcho = recent.contains { change in
                guard case let .brightness(set, setDisplay) = change else { return false }
                return HUDEcho.isBrightnessEcho(read: level, display: display, set: set, setDisplay: setDisplay)
            }
            if isEcho { continue }
            if keyTap?.passedBrightnessKeyRecently(on: display) == true { continue }
            show(title: "Brightness", level: Double(level), symbol: HUDSymbols.brightness(level: Double(level)), muted: false)
            return
        }
    }

    /// The levels Island set within `echoWindow`: the key tap's own record (set on its thread, so it is there even
    /// before its hop to main) and the last change noted through `noteIslandChange` (a trackpad slide, or the tap).
    private func recentIslandChanges() -> [MediaKeyTap.Change] {
        var changes: [MediaKeyTap.Change] = []
        if let change = keyTap?.recentChange(within: Self.echoWindow) { changes.append(change) }
        if let last = lastIslandChange, HUDEcho.isRecent(last.at, now: Date(), window: Self.echoWindow) {
            changes.append(last.change)
        }
        return changes
    }

    /// A Focus turning on or off, a moment in the island (`FocusBannerWatcher`).
    func showFocus(_ change: FocusChange) {
        let now = Date()
        hub.send(.upsert(LiveActivity(
            id: "focus", kind: .notice, presentation: .compactWide, startedAt: now, expiresAt: now.addingTimeInterval(2.5),
            title: change.name, subtitle: change.isOn ? "On" : "Off", symbol: change.symbol ?? FocusBanner.fallbackSymbol,
            tintHex: change.isOn ? Self.focusTintHex : Self.focusOffTintHex)))
    }

    private func show(id: String = hudID, title: String, level: Double, symbol: String, muted: Bool) {
        SystemHUDSuppressor.shared.reassert()
        // One HUD at a time: a slide's HUD replaces the system's and the other way round.
        if let shownHUDID, shownHUDID != id { hub.send(.remove(id: shownHUDID)) }
        shownHUDID = id
        let now = Date()
        hub.send(.upsert(LiveActivity(
            id: id, kind: .hud, presentation: .compactWide, startedAt: now, expiresAt: now.addingTimeInterval(1.5),
            title: title, subtitle: muted ? "Muted" : "\(Int((level * 100).rounded()))%", symbol: symbol,
            progress: muted ? 0 : level)))
    }
}
