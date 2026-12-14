import CoreFoundation
import Foundation
import IOKit
import IslandCore
import os

/// Raw touches from the private MultitouchSupport framework, loaded with dlopen the way `DisplayBrightness` loads
/// DisplayServices. If the framework or a required symbol is missing, `isAvailable` is false and `start()` starts
/// nothing. The touch record layout is community documented, not Apple's: only the identifier, state, normalized
/// position and major axis are read, at explicit byte offsets (`TrackpadTouchRecord`), and positions outside the pad
/// are dropped (`TrackpadTouch`).
/// The frame callback runs on a private MultitouchSupport thread. It copies plain values and hops to the main actor;
/// everything else (merging pads, the recognizer, the pointer) happens on main.
final class MultitouchBridge: @unchecked Sendable {
    typealias MTDeviceRef = UnsafeMutableRawPointer
    typealias MTContactCallback = @convention(c) (MTDeviceRef?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32

    private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias RegisterCallback = @convention(c) (MTDeviceRef, MTContactCallback) -> Void
    /// Returns an OSStatus; anything but 0 means the device did not start.
    private typealias DeviceStart = @convention(c) (MTDeviceRef, Int32) -> Int32
    private typealias DeviceStop = @convention(c) (MTDeviceRef) -> Void
    private typealias GetFamilyID = @convention(c) (MTDeviceRef, UnsafeMutablePointer<Int32>) -> Int32

    private static let handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY)

    private static let createList: CreateList? = {
        guard let handle, let symbol = dlsym(handle, "MTDeviceCreateList") else { return nil }
        return unsafeBitCast(symbol, to: CreateList.self)
    }()

    private static let registerCallback: RegisterCallback? = {
        guard let handle, let symbol = dlsym(handle, "MTRegisterContactFrameCallback") else { return nil }
        return unsafeBitCast(symbol, to: RegisterCallback.self)
    }()

    private static let unregisterCallback: RegisterCallback? = {
        guard let handle, let symbol = dlsym(handle, "MTUnregisterContactFrameCallback") else { return nil }
        return unsafeBitCast(symbol, to: RegisterCallback.self)
    }()

    private static let deviceStart: DeviceStart? = {
        guard let handle, let symbol = dlsym(handle, "MTDeviceStart") else { return nil }
        return unsafeBitCast(symbol, to: DeviceStart.self)
    }()

    private static let deviceStop: DeviceStop? = {
        guard let handle, let symbol = dlsym(handle, "MTDeviceStop") else { return nil }
        return unsafeBitCast(symbol, to: DeviceStop.self)
    }()

    /// Optional: without it every device is kept.
    private static let getFamilyID: GetFamilyID? = {
        guard let handle, let symbol = dlsym(handle, "MTDeviceGetFamilyID") else { return nil }
        return unsafeBitCast(symbol, to: GetFamilyID.self)
    }()

    /// TEMPORARY diagnostics: the sensor's dimensions, only for the diagnostics log.
    private typealias GetSensorDimensions = @convention(c) (MTDeviceRef, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32
    private static let getSensorDimensions: GetSensorDimensions? = {
        guard let handle, let symbol = dlsym(handle, "MTDeviceGetSensorDimensions") else { return nil }
        return unsafeBitCast(symbol, to: GetSensorDimensions.self)
    }()

    /// The framework opened and every required symbol resolved.
    static let isAvailable: Bool = handle != nil && createList != nil && registerCallback != nil
        && unregisterCallback != nil && deviceStart != nil && deviceStop != nil

    /// Magic Mouse family IDs; every other multitouch device counts as a trackpad.
    private static let mouseFamilies: Set<Int32> = [112, 113]
    /// More touches than this in one frame means the record is not what we think it is; the frame is dropped.
    private static let maxTouches: Int32 = 32
    private static let rescanDelay: TimeInterval = 0.5
    /// How long a stopped device list is kept alive, in case a frame callback was still finishing on the MT thread.
    private static let releaseDelay: TimeInterval = 1

    /// The running bridge the C callback routes to, the run it belongs to, and the devices that run registered
    /// (`deviceKey`). Guarded by `lock`. A callback from any other device (one a rescan just stopped) is dropped.
    private static let lock = NSLock()
    nonisolated(unsafe) private static weak var current: MultitouchBridge?
    nonisolated(unsafe) private static var generation = 0
    nonisolated(unsafe) private static var activeDevices: Set<Int> = []

    private static let log = Logger(subsystem: "com.4thstreet.island", category: "trackpad")

    private static let contactCallback: MTContactCallback = { device, touches, count, timestamp, _ in
        MultitouchBridge.receive(device: device, touches: touches, count: count, timestamp: timestamp)
        return 0
    }

    private static let deviceCallback: IOServiceMatchingCallback = { refcon, iterator in
        MultitouchBridge.drain(iterator)
        guard let refcon else { return }
        let bridge = Unmanaged<MultitouchBridge>.fromOpaque(refcon).takeUnretainedValue()
        // The notification port's source is on the main run loop.
        MainActor.assumeIsolated { bridge.devicesChanged() }
    }

    private let onFrame: @MainActor (TrackpadFrame) -> Void
    /// Called on main before every rescan (a device plugged or unplugged, or wake): a lift frame may be lost, so the
    /// owner releases any slide.
    var onRescan: (@MainActor () -> Void)?

    // Main actor only.
    private var running = false
    private var deviceList: CFArray?
    private var devices: [MTDeviceRef] = []
    private var merger = TrackpadFrameMerger()
    private var notifyPort: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []
    private var pendingRescan: DispatchWorkItem?

    init(onFrame: @escaping @MainActor (TrackpadFrame) -> Void) {
        self.onFrame = onFrame
    }

    /// Normally `stop()` has already run. If not, nothing must outlive the bridge: the IOKit callback holds an
    /// unretained pointer to it, and started devices would keep calling back. Nonisolated, so it only touches its own
    /// state and the lock-guarded statics.
    deinit {
        pendingRescan?.cancel()
        let keys = Set(devices.map(Self.deviceKey))
        Self.lock.withLock {
            // A weak reference reads nil once deinit has begun, so if `current` reads nil it was this bridge (or
            // none): clear it and end the run. A different current bridge keeps its run.
            if Self.current == nil {
                Self.current = nil
                Self.generation += 1
            }
            Self.activeDevices.subtract(keys)
        }
        if let unregisterCallback = Self.unregisterCallback, let deviceStop = Self.deviceStop {
            for device in devices {
                unregisterCallback(device, Self.contactCallback)
                deviceStop(device)
            }
        }
        for iterator in iterators { IOObjectRelease(iterator) }
        if let notifyPort { IONotificationPortDestroy(notifyPort) }
        // `deviceList` is released with the bridge. Callbacks were unregistered just above, so none should still read it.
    }

    private static func deviceKey(_ device: MTDeviceRef?) -> Int { Int(bitPattern: device) }

    /// Starts every trackpad and watches for plugging. Returns the number of trackpads that started; 0 when
    /// unavailable.
    @MainActor @discardableResult
    func start() -> Int {
        guard Self.isAvailable, let createList = Self.createList, let registerCallback = Self.registerCallback,
              let unregisterCallback = Self.unregisterCallback, let deviceStart = Self.deviceStart else { return 0 }
        guard !running else { return devices.count }
        running = true
        var picked: [MTDeviceRef] = []
        let list = createList()?.takeRetainedValue()
        if let list {
            for index in 0..<CFArrayGetCount(list) {
                guard let raw = CFArrayGetValueAtIndex(list, index) else { continue }
                let device = UnsafeMutableRawPointer(mutating: raw)
                if let getFamilyID = Self.getFamilyID {
                    var family: Int32 = 0
                    _ = getFamilyID(device, &family)
                    if Self.mouseFamilies.contains(family) { continue }
                }
                picked.append(device)
            }
        }
        // TEMPORARY diagnostics: every listed device, its family and sensor size, and whether it was picked.
        if let list {
            for index in 0..<CFArrayGetCount(list) {
                guard let raw = CFArrayGetValueAtIndex(list, index) else { continue }
                let device = UnsafeMutableRawPointer(mutating: raw)
                var family: Int32 = 0
                let hasFamily = Self.getFamilyID.map { $0(device, &family) } != nil
                var rows: Int32 = 0, cols: Int32 = 0
                let dims = Self.getSensorDimensions.map { _ = $0(device, &rows, &cols); return "\(rows)x\(cols)" } ?? "?x?"
                TrackpadDiagnostics.shared.listed(device: Self.deviceKey(device), index: index, family: hasFamily ? family : nil,
                                                  dims: dims, picked: picked.contains(device))
            }
        }
        // Before any callback is registered, so the first frames are not dropped.
        Self.lock.withLock {
            Self.current = self
            Self.generation += 1
            Self.activeDevices = Set(picked.map(Self.deviceKey))
        }
        deviceList = list
        var started: [MTDeviceRef] = []
        for device in picked {
            registerCallback(device, Self.contactCallback)
            let status = deviceStart(device, 0)
            TrackpadDiagnostics.shared.started(device: Self.deviceKey(device), status: status)
            if status == 0 {
                started.append(device)
            } else {
                unregisterCallback(device, Self.contactCallback)
                Self.log.error("trackpad device did not start, status \(status, privacy: .public)")
            }
        }
        let startedKeys = Set(started.map(Self.deviceKey))
        Self.lock.withLock { if Self.current === self { Self.activeDevices = startedKeys } }
        devices = started
        startWatching()
        Self.log.info("trackpad started \(started.count, privacy: .public) of \(picked.count, privacy: .public) device(s)")
        TrackpadDiagnostics.shared.event("bridge started \(started.count) of \(picked.count) device(s)")
        return started.count
    }

    /// Unregisters, stops and releases every device and stops watching. Safe to call any number of times.
    @MainActor
    func stop() {
        stopWatching()
        Self.lock.withLock {
            if Self.current === self {
                Self.current = nil
                Self.activeDevices = []
            }
            Self.generation += 1
        }
        if let unregisterCallback = Self.unregisterCallback, let deviceStop = Self.deviceStop {
            for device in devices {
                unregisterCallback(device, Self.contactCallback)
                deviceStop(device)
            }
        }
        devices = []
        if let list = deviceList {
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.releaseDelay) { withExtendedLifetime(list) {} }
        }
        deviceList = nil
        merger.reset()
        TrackpadDiagnostics.shared.mergerReset()
        if running { Self.log.info("trackpad stopped") }
        TrackpadDiagnostics.shared.event("bridge stop (was running: \(running))")
        running = false
    }

    /// Stop, then start, after telling the owner.
    @MainActor
    func rescan() {
        TrackpadDiagnostics.shared.event("bridge rescan")
        onRescan?()
        stop()
        start()
    }

    // MARK: Frames (MultitouchSupport thread, then main)

    private static func receive(device: MTDeviceRef?, touches: UnsafeMutableRawPointer?, count: Int32, timestamp: Double) {
        let received = ProcessInfo.processInfo.systemUptime
        let diagnostics = TrackpadDiagnostics.shared
        diagnostics.frame(device: deviceKey(device), records: count)
        guard (0...maxTouches).contains(count) else { diagnostics.dropped(.badCount); return }
        let key = deviceKey(device)
        // One read for all three, so a stop and start between them cannot pair an old device with a new run.
        let (bridge, run, active) = lock.withLock { (current, generation, activeDevices.contains(key)) }
        guard let bridge else { diagnostics.dropped(.noBridge); return }
        guard active else { diagnostics.dropped(.inactiveDevice); return }
        var contacts: [TrackpadContact] = []
        if count > 0, let touches {
            contacts = TrackpadTouchRecord.contacts(at: UnsafeRawPointer(touches), count: Int(count))
        }
        diagnostics.decoded(device: key, contacts: contacts.count)
        let time = TrackpadFrameMerger.frameTime(reported: timestamp, receivedAt: received)
        DispatchQueue.main.async {
            diagnostics.hop(ProcessInfo.processInfo.systemUptime - received)
            MainActor.assumeIsolated { bridge.deliver(device: key, contacts: contacts, time: time, run: run) }
        }
    }

    @MainActor
    private func deliver(device: Int, contacts: [TrackpadContact], time: TimeInterval, run: Int) {
        // A frame still in flight from a run that has since stopped is dropped.
        guard running else { TrackpadDiagnostics.shared.dropped(.bridgeNotRunning); return }
        guard run == Self.lock.withLock({ Self.generation }) else { TrackpadDiagnostics.shared.dropped(.staleRun); return }
        TrackpadDiagnostics.shared.merging(device: device)
        onFrame(merger.merge(device: device, contacts: contacts, time: time))
    }

    // MARK: Plugging

    @MainActor
    private func startWatching() {
        guard notifyPort == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifyPort = port
        if let source = IONotificationPortGetRunLoopSource(port)?.takeUnretainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for type in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            // Each call consumes its matching dictionary, so each gets its own.
            let result = IOServiceAddMatchingNotification(port, type, IOServiceMatching("AppleMultitouchDevice"),
                                                          Self.deviceCallback, refcon, &iterator)
            guard result == KERN_SUCCESS else { continue }
            // The initial drain arms the notification; the devices already there were started above.
            Self.drain(iterator)
            iterators.append(iterator)
        }
    }

    @MainActor
    private func stopWatching() {
        pendingRescan?.cancel()
        pendingRescan = nil
        for iterator in iterators { IOObjectRelease(iterator) }
        iterators = []
        if let notifyPort { IONotificationPortDestroy(notifyPort) }
        notifyPort = nil
    }

    @MainActor
    private func devicesChanged() {
        guard running else { return }
        pendingRescan?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.running else { return }
                Self.log.info("trackpad devices changed, rescanning")
                TrackpadDiagnostics.shared.event("devices changed notification, rescanning")
                self.rescan()
            }
        }
        pendingRescan = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.rescanDelay, execute: work)
    }

    private static func drain(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
    }
}
