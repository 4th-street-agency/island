import AppKit
import ApplicationServices
import CoreAudio
import CoreGraphics
import IslandCore

/// Takes the volume, mute and brightness keys and sets the levels itself, so the macOS overlay never appears.
/// On macOS 26+ Control Center draws that overlay, so this is the only way to hide it. Needs Accessibility.
/// Volume and mute arrive as media keys; brightness arrives either way, so the tap sees key events too.
/// The tap lives on its own thread with its own run loop; the callback decides synchronously and only hops to main
/// to show Island's HUD. If Island quits or crashes the tap dies with the process and the keys work as before.
final class MediaKeyTap: @unchecked Sendable {
    enum Change {
        case volume(Float, muted: Bool)
        case brightness(Float, display: CGDirectDisplayID)
    }

    /// NX_SYSDEFINED, the event type media keys arrive as. CGEventType has no case for it.
    private static let systemDefinedType: UInt32 = 14

    private let onChange: @MainActor (Change) -> Void
    private let onTrustLost: @MainActor () -> Void
    private let lock = NSLock()
    /// The current run's port and run loop; nil while stopped.
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?
    private var lastChange: (change: Change, at: Date)?
    private var lastBrightnessKey: Date?
    /// The displays with a top island; nil while unknown, when every key counts as on one (stress test 2026-11-11).
    private var topIslandDisplays: Set<CGDirectDisplayID>?
    /// Keys passed to macOS because the pointer was not on a top island (`MediaKeyPassThroughs`).
    private var passThroughs = MediaKeyPassThroughs()

    func setTopIslandDisplays(_ displays: Set<CGDirectDisplayID>?) {
        lock.withLock { topIslandDisplays = displays }
    }

    /// One tap run. Created on that run's own thread, used only there and only while its run loop runs, so a
    /// stop then start never shares press state with a callback still finishing on the old thread.
    private final class Run {
        let owner: MediaKeyTap
        var port: CFMachPort?
        var presses = MediaKeyPresses()

        init(owner: MediaKeyTap) {
            self.owner = owner
        }
    }

    init(onChange: @escaping @MainActor (Change) -> Void, onTrustLost: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        self.onTrustLost = onTrustLost
    }

    /// The level Island set in the last `interval` seconds, so the CoreAudio listener and the brightness poll can
    /// ignore their echo of it and one press shows the HUD once.
    func recentChange(within interval: TimeInterval) -> Change? {
        lock.withLock {
            guard let lastChange, Date().timeIntervalSince(lastChange.at) <= interval else { return nil }
            return lastChange.change
        }
    }

    /// Seconds since a brightness key Island took went down; nil if none yet.
    func secondsSinceBrightnessKey() -> TimeInterval? {
        lock.withLock { lastBrightnessKey.map { Date().timeIntervalSince($0) } }
    }

    /// A volume key passed to macOS for a rail display in the last second: its change is not Island's to show.
    func passedVolumeKeyRecently() -> Bool {
        lock.withLock { passThroughs.suppressesVolume(at: Date()) }
    }

    /// The same for a brightness key on `display`.
    func passedBrightnessKeyRecently(on display: CGDirectDisplayID) -> Bool {
        lock.withLock { passThroughs.suppressesBrightness(on: display, at: Date()) }
    }

    var isRunning: Bool { lock.withLock { tap != nil } }

    /// Creates the tap on a new thread, or re-enables the current one if macOS disabled it.
    /// Returns false when macOS refuses the tap (Accessibility not granted).
    @discardableResult
    func start() -> Bool {
        if let port = lock.withLock({ tap }) {
            if !CGEvent.tapIsEnabled(tap: port) { CGEvent.tapEnable(tap: port, enable: true) }
            return true
        }
        let ready = DispatchSemaphore(value: 0)
        var created = false
        let thread = Thread { [self] in
            let run = Run(owner: self)
            let callback: CGEventTapCallBack = { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let run = Unmanaged<Run>.fromOpaque(refcon).takeUnretainedValue()
                return run.owner.handle(type: type, event: event, run: run)
            }
            guard let port = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: CGEventMask(1) << CGEventMask(Self.systemDefinedType)
                    | CGEventMask(1) << CGEventMask(CGEventType.keyDown.rawValue)
                    | CGEventMask(1) << CGEventMask(CGEventType.keyUp.rawValue),
                callback: callback, userInfo: Unmanaged.passUnretained(run).toOpaque())
            else { ready.signal(); return }
            guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
                CFMachPortInvalidate(port)
                ready.signal()
                return
            }
            run.port = port
            let loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(loop, source, .commonModes)
            lock.withLock {
                tap = port
                runLoop = loop
            }
            created = true
            ready.signal()
            // Callbacks for this run arrive only inside this call, on this thread; `run` outlives all of them.
            withExtendedLifetime(run) { CFRunLoopRun() }
        }
        thread.name = "Island media keys"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return created
    }

    func stop() {
        let (port, loop): (CFMachPort?, CFRunLoop?) = lock.withLock {
            defer { tap = nil; runLoop = nil }
            return (tap, runLoop)
        }
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        CFMachPortInvalidate(port)
        if let loop { CFRunLoopStop(loop) }
    }

    // MARK: Tap thread

    private func handle(type: CGEventType, event: CGEvent, run: Run) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if AXIsProcessTrusted() {
                if let port = run.port, isCurrent(run) { CGEvent.tapEnable(tap: port, enable: true) }
            } else {
                // Accessibility was revoked: leave the tap off and let HUDFeature tear it down and fall back.
                let onTrustLost = onTrustLost
                DispatchQueue.main.async { MainActor.assumeIsolated { onTrustLost() } }
            }
            return Unmanaged.passUnretained(event)
        }
        let flags = event.flags
        guard let key = Self.mediaKey(type: type, event: event, flags: flags) else {
            return Unmanaged.passUnretained(event)
        }

        let fine = flags.contains(.maskAlternate) && flags.contains(.maskShift)
        let device = key.key.isVolume ? AudioOutput.defaultDevice() : nil
        // Volume is not tied to a display, so it follows the pointer's display too: the HUD has to show where the
        // user is looking (Isaac 2026-11-11).
        let pointerDisplay = Self.display(at: event.location)
        let display = key.key.isVolume ? nil : pointerDisplay
        let onTopIsland = lock.withLock { topIslandDisplays?.contains(pointerDisplay) ?? true }
        let context = MediaKeyContext(
            tapActive: isCurrent(run),
            volumeAvailable: device.map { key.key == .mute ? AudioOutput.canMute($0) : AudioOutput.canSetVolume($0) } ?? false,
            brightnessAvailable: display.map(DisplayBrightness.canChange) ?? false,
            pointerOnTopIsland: onTopIsland)

        let consume = run.presses.handle(key, fine: fine, context: context) { action in
            guard let change = apply(action, device: device, display: display) else { return false }
            lock.withLock { lastChange = (change, Date()) }
            let onChange = onChange
            DispatchQueue.main.async { MainActor.assumeIsolated { onChange(change) } }
            return true
        }
        // Only a key Island took counts as a key press for the brightness poll; one passed to macOS because the
        // pointer is on a rail display quiets Island's HUD for its change instead, since macOS shows its own overlay
        // there (review of feat/rail-polish, 2026-11-11).
        if consume, key.isDown, !key.key.isVolume {
            lock.withLock { lastBrightnessKey = Date() }
        }
        if !consume, !onTopIsland, context.tapActive {
            lock.withLock { passThroughs.record(key, display: pointerDisplay, at: Date()) }
        }
        return consume ? nil : Unmanaged.passUnretained(event)
    }

    /// The key this event is, if it is one Island takes. Every keystroke passes through here, so a key event is
    /// decided from its key code alone and nothing about it is kept.
    private static func mediaKey(type: CGEventType, event: CGEvent, flags: CGEventFlags) -> MediaKeyEvent? {
        if type == .keyDown || type == .keyUp {
            return MediaKeyEvent(keyCode: Int(event.getIntegerValueField(.keyboardEventKeycode)), isDown: type == .keyDown,
                                 isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                                 commandOrControl: flags.contains(.maskCommand) || flags.contains(.maskControl))
        }
        guard type.rawValue == systemDefinedType, let nsEvent = NSEvent(cgEvent: event) else { return nil }
        return MediaKeyEvent(subtype: Int(nsEvent.subtype.rawValue), data1: nsEvent.data1)
    }

    /// False for a run that was stopped (or replaced) while one of its callbacks was still finishing.
    private func isCurrent(_ run: Run) -> Bool {
        lock.withLock { tap != nil && tap === run.port }
    }

    private func apply(_ action: MediaKeyAction, device: AudioObjectID?, display: CGDirectDisplayID?) -> Change? {
        switch action {
        case let .brightness(up, fine):
            guard let display, let level = DisplayBrightness.level(of: display) else { return nil }
            let target = Float(MediaKeyStep.next(Double(level), up: up, fine: fine))
            guard DisplayBrightness.set(target, on: display) else { return nil }
            return .brightness(target, display: display)
        case .toggleMute:
            // Mute needs only a settable mute; the level is for the HUD and may be missing.
            guard let device else { return nil }
            let muted = !AudioOutput.isMuted(device)
            guard AudioOutput.setMuted(muted, on: device) else { return nil }
            return .volume(AudioOutput.volume(of: device) ?? 0, muted: muted)
        case let .volume(up, fine):
            guard let device, let level = AudioOutput.volume(of: device) else { return nil }
            let muted = AudioOutput.isMuted(device)
            let next = MediaKeyStep.volume(up: up, fine: fine, from: VolumeState(level: Double(level), muted: muted))
            if Float(next.level) != level, !AudioOutput.setVolume(Float(next.level), on: device) { return nil }
            if next.muted != muted, AudioOutput.canMute(device) { AudioOutput.setMuted(next.muted, on: device) }
            return .volume(Float(next.level), muted: AudioOutput.isMuted(device))
        }
    }

    /// The display under the pointer, falling back to the main display.
    private static func display(at point: CGPoint) -> CGDirectDisplayID {
        var display = CGDirectDisplayID(0)
        var count = UInt32(0)
        guard CGGetDisplaysWithPoint(point, 1, &display, &count) == .success, count > 0 else { return CGMainDisplayID() }
        return display
    }
}
