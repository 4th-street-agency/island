import CoreAudio
import CoreBluetooth
import Foundation
import IOBluetooth
import IslandCore

@MainActor
final class AccessoryFeature: NSObject, IslandFeature, CBCentralManagerDelegate {
    private let hub: ActivityHub
    private var notification: IOBluetoothUserNotification?
    private var startedAt = Date()
    /// Held only while Bluetooth access is undetermined: asks for permission without ever blocking the main thread.
    private var pendingAuthorization: CBCentralManager?
    /// Addresses system_profiler last listed as connected. A device not in it is new.
    private var connected: Set<String> = []
    private var checkPending = false
    private var recentlyAnnounced: [String: Date] = [:]
    private var bluetoothOutputs: Set<String> = []
    /// The last system_profiler listing, so an arrival can show at once with the battery levels last seen.
    private var lastProfiler = Data()
    private var lastAnnouncedAt: Date?
    /// Set by AppModel: the capsule's art height in points.
    var artHeight: () -> CGFloat = { 24 }
    private var audioListener: AudioObjectPropertyListenerBlock?

    init(hub: ActivityHub) {
        self.hub = hub
        super.init()
    }

    func syncWithPrefs() {
        let enabled = Prefs.on(.accessoriesEnabled, .power)
        guard enabled else {
            if let notification {
                notification.unregister()
                self.notification = nil
            }
            stopWatchingAudioOutputs()
            pendingAuthorization = nil
            return
        }
        guard notification == nil, pendingAuthorization == nil else { return }
        switch CBManager.authorization {
        case .allowedAlways:
            registerForConnectNotifications()
        case .notDetermined:
            // Held on a fresh install until the tour's Grant button.
            guard !PermissionGate.holds(.bluetooth) else { return }
            // Calling IOBluetoothDevice.register(forConnectNotifications:) while access is undetermined
            // shows a synchronous system alert that blocks the main thread until answered. Asking through
            // CBCentralManager instead is asynchronous: it never blocks, and the answer arrives in the
            // delegate callback below.
            pendingAuthorization = CBCentralManager(delegate: self, queue: nil,
                                                    options: [CBCentralManagerOptionShowPowerAlertKey: false])
        case .denied, .restricted:
            break
        @unknown default:
            break
        }
    }

    /// The tour's Grant button: asks macOS now (through the same non-blocking CBCentralManager), even with
    /// accessories turned off.
    func askForAccess() {
        PermissionGate.release(.bluetooth)
        guard CBManager.authorization == .notDetermined, pendingAuthorization == nil else { return }
        pendingAuthorization = CBCentralManager(delegate: self, queue: nil,
                                                options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            guard pendingAuthorization != nil, CBManager.authorization != .notDetermined else { return }
            pendingAuthorization = nil
            guard Prefs.on(.accessoriesEnabled, .power), CBManager.authorization == .allowedAlways, notification == nil else { return }
            registerForConnectNotifications()
        }
    }

    /// Known log noise (checked 2026-10-30): every Bluetooth connect or disconnect on the Mac makes IOBluetooth's own
    /// coordinator log "No name or address" and "handlePeerDisconnectionCompleted: <private> not found" in
    /// Island's process (about 50 a day). Island never scans, connects or retrieves peripherals; its only
    /// CBCentralManager is the short-lived permission prompt above. The lines come from this registration and
    /// cannot be silenced without dropping it, so they are left as they are.
    private func registerForConnectNotifications() {
        // Registering replays every device already connected; resetting startedAt keeps that replay silent.
        startedAt = Date()
        notification = IOBluetoothDevice.register(forConnectNotifications: self,
                                                  selector: #selector(deviceConnected(_:device:)))
        DispatchQueue.global(qos: .utility).async {
            let data = AccessoryFeature.profilerJSON()
            let addresses = AccessoryArrivals.connectedAddresses(profilerJSON: data)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.connected = addresses
                    self.lastProfiler = data
                    self.preloadHeadphonesAnimation(profilerJSON: data)
                }
            }
        }
        startWatchingAudioOutputs()
    }

    /// A Bluetooth audio output appearing is the quickest sign of AirPods connecting (it comes before IOBluetooth's
    /// notification), and one disappearing keeps the connected list honest.
    private func startWatchingAudioOutputs() {
        guard audioListener == nil else { return }
        bluetoothOutputs = Self.bluetoothAudioDevices()
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = Self.bluetoothAudioDevices()
                guard now != self.bluetoothOutputs else { return }
                let arrived = AccessoryArrivals.newNames(now, previous: self.bluetoothOutputs)
                self.bluetoothOutputs = now
                if let name = arrived.first { self.announceAudioArrival(name) }
            }
        }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener) == noErr {
            audioListener = listener
        }
    }

    private func stopWatchingAudioOutputs() {
        guard let audioListener else { return }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, audioListener)
        self.audioListener = nil
    }

    /// Decodes the animation of the headphones most likely to connect (connected ones first, then the first paired
    /// pair with an animation), so the capsule shows the moving model from its first frame, never a placeholder.
    private func preloadHeadphonesAnimation(profilerJSON: Data) {
        let headphones = BluetoothProfilerParser.pairedAccessories(fromJSON: profilerJSON)
            .filter { ["headphones", "headset"].contains($0.minorType?.lowercased() ?? "") }
        for device in headphones {
            if let video = AccessoryVideoFrames.video(productID: device.productID, name: device.name,
                                                      maxColor: Prefs.string(.airPodsMaxColor)) {
                AccessoryVideoFrames.shared.load(video, pixelHeight: AccessoryVideoFrames.pixelHeight(for: artHeight()))
                return
            }
        }
    }

    /// AirPods and other Bluetooth headphones: their output appearing is the connection. The capsule shows at once
    /// with the battery levels last read, then system_profiler is read again and the ring updates in place (it
    /// keeps AirPods listed as connected even in their case, so it cannot tell when they arrive).
    private func announceAudioArrival(_ name: String) {
        let now = Date()
        let key = name.lowercased()
        // A device's input and output appear together; one announcement per arrival.
        guard now.timeIntervalSince(recentlyAnnounced[key] ?? .distantPast) > 3 else { return }
        recentlyAnnounced[key] = now
        if let peek = AccessoryArrivals.announcement(forAudioDevice: name, profilerJSON: lastProfiler) {
            announce(peek, asCapsule: true)
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let data = AccessoryFeature.profilerJSON()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.lastProfiler = data
                    guard let peek = AccessoryArrivals.announcement(forAudioDevice: name, profilerJSON: data) else { return }
                    self.announce(peek, refreshOnly: true, asCapsule: true)
                }
            }
        }
    }

    /// Names of the Bluetooth audio devices CoreAudio lists (input and output share a name).
    private static func bluetoothAudioDevices() -> Set<String> {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return [] }
        return Set(ids.compactMap { id -> String? in
            var transport = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                                       mScope: kAudioObjectPropertyScopeGlobal,
                                                       mElement: kAudioObjectPropertyElementMain)
            var value: UInt32 = 0
            var valueSize = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(id, &transport, 0, nil, &valueSize, &value) == noErr,
                  value == kAudioDeviceTransportTypeBluetooth || value == kAudioDeviceTransportTypeBluetoothLE else { return nil }
            var nameAddress = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                                         mScope: kAudioObjectPropertyScopeGlobal,
                                                         mElement: kAudioObjectPropertyElementMain)
            var name: Unmanaged<CFString>?
            var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &nameAddress, 0, nil, &nameSize, &name) == noErr,
                  let text = name?.takeRetainedValue() as String? else { return nil }
            return text
        })
    }

    @objc private func deviceConnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        // Registering replays every device already connected; only connections made afterwards count. The
        // notification often carries no name or address (macOS 27 with AirPods), so it only triggers a check.
        guard Date().timeIntervalSince(startedAt) > 3 else { return }
        scheduleCheck()
    }

    /// Battery levels and the connected listing reach system_profiler a moment after the connection: look after
    /// 2.5 s, and once more after 4 s more if nothing new is listed yet.
    private func scheduleCheck(attempt: Int = 1) {
        if attempt == 1 {
            guard !checkPending else { return }
            checkPending = true
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + (attempt == 1 ? 2.5 : 4)) {
            let data = AccessoryFeature.profilerJSON()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let arrivals = AccessoryArrivals.newlyConnected(profilerJSON: data, previouslyConnected: self.connected)
                    let now = Date()
                    let fresh = arrivals.filter { peek in
                        guard let address = peek.address else { return true }
                        return now.timeIntervalSince(self.recentlyAnnounced[address] ?? .distantPast) > 10
                    }
                    if fresh.isEmpty && attempt == 1 && data.count > 0 {
                        self.scheduleCheck(attempt: 2)
                        return
                    }
                    self.checkPending = false
                    if data.count > 0 { self.connected = AccessoryArrivals.connectedAddresses(profilerJSON: data) }
                    if let peek = fresh.first {
                        if let address = peek.address { self.recentlyAnnounced[address] = now }
                        self.announce(peek)
                    }
                }
            }
        }
    }

    nonisolated static func profilerJSON() -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return Data() }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return data
    }

    /// `refreshOnly` updates an accessory capsule that is still showing (fresh battery levels) and never brings it back
    /// once it has gone.
    /// `asCapsule` is for headphones arriving through their audio output: always the art and ring capsule (Isaac
    /// 2026-10-01: icon only, no title), with the ring left out until the battery level is known.
    private func announce(_ peek: AccessoryAnnouncement, refreshOnly: Bool = false, asCapsule: Bool = false) {
        let now = Date()
        if refreshOnly {
            guard let shownAt = lastAnnouncedAt, now.timeIntervalSince(shownAt) < 4.5 else { return }
        } else {
            lastAnnouncedAt = now
        }
        // A refresh keeps the first showing's timing, so the capsule neither restarts nor lingers.
        let shownAt = refreshOnly ? (lastAnnouncedAt ?? now) : now
        if peek.ringLevel != nil || asCapsule {
            let level = peek.ringLevel
            // Like Alcove: the accessory on the left and one battery ring on the right, no text.
            hub.send(.upsert(LiveActivity(
                id: "accessory", kind: .accessory, presentation: .compact, startedAt: shownAt, expiresAt: shownAt.addingTimeInterval(5),
                title: peek.title, subtitle: peek.subtitle, symbol: peek.symbol,
                tintHex: level.map(AccessoryAnnouncement.ringTintHex(level:)), progress: level.map { Double($0) / 100 },
                videoName: AccessoryVideoFrames.video(productID: peek.productID, name: peek.title,
                                                      maxColor: Prefs.string(.airPodsMaxColor)))))
        } else {
            hub.send(.upsert(LiveActivity(
                id: "accessory", kind: .accessory, presentation: .peek, startedAt: shownAt, expiresAt: shownAt.addingTimeInterval(4),
                title: peek.title, subtitle: peek.subtitle, symbol: peek.symbol, tintHex: "#FFFFFF")))
        }
    }
}
