import Foundation
import ServiceManagement
import IslandCore

enum LaunchAtLogin {
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    /// Registered, including while macOS waits for the user to approve it in System Settings, Login Items.
    static var isOn: Bool { status == .enabled || status == .requiresApproval }

    /// Only the copy in /Applications registers (or unregisters) the login item, so it never points at a build
    /// folder or a disk image again.
    static var isAvailable: Bool { InstancePolicy.mayRegisterLoginItem(path: Bundle.main.bundlePath) }

    static func set(_ enabled: Bool) {
        guard isAvailable else { return }
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Island launch at login: \(error.localizedDescription)")
        }
    }

    static func openLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
