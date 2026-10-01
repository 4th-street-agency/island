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

    init(hub: ActivityHub) {
        self.hub = hub
        super.init()
    }

    func syncWithPrefs() {
        let enabled = Prefs.bool(.accessoriesEnabled)
        guard enabled else {
            if let notification {
                notification.unregister()
                self.notification = nil
            }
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
            guard Prefs.bool(.accessoriesEnabled), CBManager.authorization == .allowedAlways, notification == nil else { return }
            registerForConnectNotifications()
        }
    }

    private func registerForConnectNotifications() {
        // Registering replays every device already connected; resetting startedAt keeps that replay silent.
        startedAt = Date()
        notification = IOBluetoothDevice.register(forConnectNotifications: self,
                                                  selector: #selector(deviceConnected(_:device:)))
    }

    @objc private func deviceConnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        // Registering replays every device already connected; only announce connections made afterwards.
        guard Date().timeIntervalSince(startedAt) > 3, let address = device.addressString else { return }
        let reportedName = device.name
        lookUp(reportedName: reportedName, address: address, attempt: 1)
    }

    /// Battery levels and the connected listing reach system_profiler a moment after the connection, so look
    /// again once if the device is not listed yet.
    private func lookUp(reportedName: String?, address: String, attempt: Int) {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + (attempt == 1 ? 2.5 : 4)) {
            let data = AccessoryFeature.profilerJSON()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if let peek = AccessoryAnnouncement.make(reportedName: reportedName, address: address, profilerJSON: data) {
                        self.announce(peek)
                    } else if attempt == 1 {
                        self.lookUp(reportedName: reportedName, address: address, attempt: 2)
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

    private func announce(_ peek: AccessoryAnnouncement) {
        let now = Date()
        if let level = peek.ringLevel {
            // Like Alcove: the accessory on the left and one battery ring on the right, no text.
            hub.send(.upsert(LiveActivity(
                id: "accessory", kind: .accessory, presentation: .compact, startedAt: now, expiresAt: now.addingTimeInterval(5),
                title: peek.title, subtitle: peek.subtitle, symbol: peek.symbol,
                tintHex: AccessoryAnnouncement.ringTintHex(level: level), progress: Double(level) / 100,
                videoName: AccessoryVideoFrames.available(AccessoryVideo.name(
                    productID: peek.productID, name: peek.title, maxColor: Prefs.string(.airPodsMaxColor))))))
        } else {
            hub.send(.upsert(LiveActivity(
                id: "accessory", kind: .accessory, presentation: .peek, startedAt: now, expiresAt: now.addingTimeInterval(4),
                title: peek.title, subtitle: peek.subtitle, symbol: peek.symbol, tintHex: "#FFFFFF")))
        }
    }
}
