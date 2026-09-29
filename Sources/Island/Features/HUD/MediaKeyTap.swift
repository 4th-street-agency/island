import AppKit
import CoreAudio
import CoreGraphics
import IslandCore

/// Takes the volume, mute and brightness keys and sets the levels itself, so the macOS overlay never appears.
/// On macOS 26+ Control Center draws that overlay, so this is the only way to hide it. Needs Accessibility.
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
    private let lock = NSLock()
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?
    private var active = false

    init(onChange: @escaping @MainActor (Change) -> Void) {
        self.onChange = onChange
    }

    var isRunning: Bool { lock.withLock { tap != nil } }

    /// Creates the tap. Returns false when macOS refuses it (Accessibility not granted).
    @discardableResult
    func start() -> Bool {
        if isRunning { return true }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            return Unmanaged<MediaKeyTap>.fromOpaque(refcon).takeUnretainedValue().handle(type: type, event: event)
        }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(1) << CGEventMask(Self.systemDefinedType),
            callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            CFMachPortInvalidate(port)
            return false
        }
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            let loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(loop, source, .commonModes)
            self?.lock.withLock { self?.runLoop = loop }
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "Island media keys"
        thread.qualityOfService = .userInteractive
        lock.withLock {
            tap = port
            active = true
        }
        thread.start()
        ready.wait()
        return true
    }

    func stop() {
        let (port, loop): (CFMachPort?, CFRunLoop?) = lock.withLock {
            defer { tap = nil; runLoop = nil; active = false }
            return (tap, runLoop)
        }
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        CFMachPortInvalidate(port)
        if let loop { CFRunLoopStop(loop) }
    }

    // MARK: Tap thread

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = lock.withLock({ tap }) { CGEvent.tapEnable(tap: port, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type.rawValue == Self.systemDefinedType,
              let nsEvent = NSEvent(cgEvent: event),
              let key = MediaKeyEvent(subtype: Int(nsEvent.subtype.rawValue), data1: nsEvent.data1)
        else { return Unmanaged.passUnretained(event) }

        let flags = event.flags
        let fine = flags.contains(.maskAlternate) && flags.contains(.maskShift)
        let device = key.key.isVolume ? AudioOutput.defaultDevice() : nil
        let display = key.key.isVolume ? nil : Self.display(at: event.location)
        let context = MediaKeyContext(
            tapActive: lock.withLock { active },
            volumeAvailable: device.map { key.key == .mute ? AudioOutput.canMute($0) : AudioOutput.canSetVolume($0) } ?? false,
            brightnessAvailable: display.map(DisplayBrightness.canChange) ?? false)

        switch MediaKeyPolicy.decide(key, fine: fine, context: context) {
        case .passThrough:
            return Unmanaged.passUnretained(event)
        case .consume(nil):
            return nil
        case let .consume(.some(action)):
            if let change = apply(action, device: device, display: display) {
                let onChange = onChange
                DispatchQueue.main.async { MainActor.assumeIsolated { onChange(change) } }
            }
            return nil
        }
    }

    private func apply(_ action: MediaKeyAction, device: AudioObjectID?, display: CGDirectDisplayID?) -> Change? {
        switch action {
        case let .brightness(up, fine):
            guard let display, let level = DisplayBrightness.level(of: display) else { return nil }
            let target = Float(MediaKeyStep.next(Double(level), up: up, fine: fine))
            guard DisplayBrightness.set(target, on: display) else { return nil }
            return .brightness(target, display: display)
        case .volume, .toggleMute:
            guard let device, let level = AudioOutput.volume(of: device) else { return nil }
            let muted = AudioOutput.isMuted(device)
            let next = MediaKeyStep.apply(action, to: VolumeState(level: Double(level), muted: muted))
            if next.muted != muted, AudioOutput.canMute(device) { AudioOutput.setMuted(next.muted, on: device) }
            if Float(next.level) != level { AudioOutput.setVolume(Float(next.level), on: device) }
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
