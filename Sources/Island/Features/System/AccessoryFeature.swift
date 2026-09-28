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

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            guard pendingAuthorization != nil else { return }
            guard Prefs.bool(.accessoriesEnabled), CBManager.authorization == .allowedAlways else { return }
            pendingAuthorization = nil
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
        guard Date().timeIntervalSince(startedAt) > 3 else { return }
        let name = device.name ?? "Accessory"
        // Battery levels appear in system_profiler a moment after the connection.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.5) {
            let data = AccessoryFeature.profilerJSON()
            DispatchQueue.main.async { MainActor.assumeIsolated { self.announce(name: name, profiler: data) } }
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

    private func announce(name: String, profiler: Data) {
        let accessory = BluetoothProfilerParser.connectedAccessories(fromJSON: profiler).first { $0.name == name }
        let now = Date()
        hub.send(.upsert(LiveActivity(
            id: "accessory", kind: .accessory, presentation: .peek, startedAt: now, expiresAt: now.addingTimeInterval(4),
            title: name, subtitle: accessory?.summary ?? "Connected",
            symbol: AccessorySymbol.symbol(name: name, minorType: accessory?.minorType), tintHex: "#FFFFFF")))
    }
}
