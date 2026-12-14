import AppKit
import CoreGraphics
import IslandCore
import os

/// Posts the system Play/Pause media key the way the keyboard sends it: a systemDefined aux control event,
/// NX_KEYTYPE_PLAY, key down then key up, at the HID level. For the trackpad's corner tap while Now Playing is off.
/// Never asks for a permission: it posts only when Island may already post events, and otherwise logs and does
/// nothing. Island's own media key tap passes the key through, since play is not one of its keys.
enum SystemMediaKey {
    private static let log = Logger(subsystem: "com.4thstreet.island", category: "trackpad")

    @discardableResult
    static func postPlayPause() -> Bool {
        guard CGPreflightPostEventAccess() else {
            log.info("play/pause key not posted: Island may not post events")
            return false
        }
        for isDown in [true, false] {
            guard let event = NSEvent.otherEvent(
                with: .systemDefined, location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: isDown ? 0xA00 : 0xB00),
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
                subtype: Int16(MediaKeyEvent.auxControlSubtype),
                data1: MediaKeyEvent.auxControlData1(keyType: MediaKeyEvent.playKeyType, isDown: isDown),
                data2: -1),
                let cgEvent = event.cgEvent
            else {
                log.error("play/pause key not posted: could not make the event")
                return false
            }
            cgEvent.post(tap: .cghidEventTap)
        }
        return true
    }
}
