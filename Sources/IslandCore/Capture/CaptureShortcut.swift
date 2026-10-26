import Foundation

/// The capture shortcuts (spec "Shortcuts"); `record` starts or stops a screen recording (2026-10-26).
public enum CaptureAction: String, CaseIterable, Sendable {
    case fullscreen, area, menu, retake, record
}

/// A global shortcut as Carbon's `RegisterEventHotKey` takes it: a virtual key code and Carbon modifier flags.
public struct CaptureShortcut: Equatable, Hashable, Sendable {
    public static let command: UInt32 = 0x0100
    public static let shift: UInt32 = 0x0200
    public static let option: UInt32 = 0x0800
    public static let control: UInt32 = 0x1000

    public var keyCode: UInt32
    public var modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// ⌥⇧3, ⌥⇧4, ⌥⇧5, ⌥⇧6 (Isaac 2026-10-05: never ⌘⇧, which macOS keeps).
    public static func defaultFor(_ action: CaptureAction) -> CaptureShortcut {
        let optionShift = option | shift
        switch action {
        case .fullscreen: return CaptureShortcut(keyCode: 0x14, modifiers: optionShift)
        case .area: return CaptureShortcut(keyCode: 0x15, modifiers: optionShift)
        case .menu: return CaptureShortcut(keyCode: 0x17, modifiers: optionShift)
        case .retake: return CaptureShortcut(keyCode: 0x16, modifiers: optionShift)
        case .record: return CaptureShortcut(keyCode: 0x1A, modifiers: optionShift)
        }
    }

    public static func modifiers(command: Bool, shift: Bool, option: Bool, control: Bool) -> UInt32 {
        (command ? Self.command : 0) | (shift ? Self.shift : 0) | (option ? Self.option : 0) | (control ? Self.control : 0)
    }

    /// "⌥⇧4", in the order macOS menus use: ⌃⌥⇧⌘.
    public var display: String {
        var text = ""
        if modifiers & Self.control != 0 { text += "⌃" }
        if modifiers & Self.option != 0 { text += "⌥" }
        if modifiers & Self.shift != 0 { text += "⇧" }
        if modifiers & Self.command != 0 { text += "⌘" }
        return text + Self.keyName(keyCode)
    }

    /// "21:2560"; an empty pref is "off".
    public var stored: String { "\(keyCode):\(modifiers)" }

    public init?(stored: String) {
        let parts = stored.split(separator: ":")
        guard parts.count == 2, let code = UInt32(parts[0]), let flags = UInt32(parts[1]) else { return nil }
        self.init(keyCode: code, modifiers: flags)
    }

    /// The ANSI key a code stands for; other keys read as "Key <code>".
    public static func keyName(_ code: UInt32) -> String {
        let names: [UInt32: String] = [
            0x12: "1", 0x13: "2", 0x14: "3", 0x15: "4", 0x17: "5", 0x16: "6", 0x1A: "7", 0x1C: "8", 0x19: "9",
            0x1D: "0", 0x00: "A", 0x0B: "B", 0x08: "C", 0x02: "D", 0x0E: "E", 0x03: "F", 0x05: "G", 0x04: "H",
            0x22: "I", 0x26: "J", 0x28: "K", 0x25: "L", 0x2E: "M", 0x2D: "N", 0x1F: "O", 0x23: "P", 0x0C: "Q",
            0x0F: "R", 0x01: "S", 0x11: "T", 0x20: "U", 0x09: "V", 0x0D: "W", 0x07: "X", 0x10: "Y", 0x06: "Z",
        ]
        return names[code] ?? "Key \(code)"
    }
}
