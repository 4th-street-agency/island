import Foundation

/// The capture shortcuts (spec "Shortcuts"); `record` starts or stops a screen recording (2026-10-26).
public enum CaptureAction: String, CaseIterable, Sendable {
    case fullscreen, area, menu, retake, record
    /// Live markup while recording (Isaac 2026-12-21: "live annotation", "fading marks"). Last, so the Carbon hotkey
    /// ids of the others do not move.
    case markup

    /// Bound only while the screen is being recorded.
    public var isRecordingOnly: Bool { self == .markup }

    /// Its row in Settings, Capture.
    public var title: String {
        switch self {
        case .fullscreen: return "Capture the screen"
        case .area: return "Capture an area"
        case .menu: return "Capture menu"
        case .retake: return "Retake last area"
        case .record: return "Record the screen"
        case .markup: return "Live markup"
        }
    }

    /// What it does, for the welcome tour (stress test item 2: the tour never named the shortcuts).
    public var tourText: String {
        switch self {
        case .fullscreen: return "Capture the screen"
        case .area: return "Capture an area, or a window with Space"
        case .menu: return "The capture menu, with Record Area and a timer"
        case .retake: return "Capture the last area again"
        case .record: return "Record the screen, and stop recording"
        case .markup: return "Draw on the screen while recording"
        }
    }
}

/// The welcome tour's list of capture shortcuts, as they are bound now.
public enum CaptureShortcutGuide {
    public struct Row: Equatable, Sendable {
        public var action: CaptureAction
        /// "⌥⇧4", or "Off".
        public var keys: String
        public var text: String
    }

    /// `stored` is each action's preference ("21:2560", or empty for off).
    public static func rows(stored: (CaptureAction) -> String) -> [Row] {
        CaptureAction.allCases.map { action in
            Row(action: action, keys: CaptureShortcut(stored: stored(action))?.display ?? "Off", text: action.tourText)
        }
    }
}

/// Names a shortcut macOS would not register, once (stress test item 2): a peek on every settings change would nag.
/// A different shortcut for the same action that fails too is named again.
public struct CaptureShortcutNotice: Equatable, Sendable {
    private var announced: Set<String> = []

    public init() {}

    public mutating func announce(failed: Set<CaptureAction>,
                                  bindings: [CaptureAction: CaptureShortcut]) -> (title: String, subtitle: String)? {
        let fresh = CaptureAction.allCases.filter { action in
            guard failed.contains(action), let shortcut = bindings[action] else { return false }
            return announced.insert("\(action.rawValue)=\(shortcut.stored)").inserted
        }
        let keys = fresh.compactMap { bindings[$0]?.display }
        guard let last = keys.last else { return nil }
        if keys.count == 1 { return ("\(last) is in use", "Pick another in Settings, Capture") }
        return ("\(keys.dropLast().joined(separator: ", ")) and \(last) are in use", "Pick others in Settings, Capture")
    }
}

/// The shortcuts to warn about in Settings, Capture. A recording-only shortcut is let go when the recording stops, and
/// its warning went with it before it could be read (review 2026-12-22): its last failure stays until a later
/// registration works or it is bound to something else.
public struct RecordingShortcutFailures: Equatable, Sendable {
    private var remembered: [CaptureAction: CaptureShortcut] = [:]

    public init() {}

    /// `failed` and `active` are what was just registered; `bindings` every shortcut as it is set.
    public mutating func shown(failed: Set<CaptureAction>, active: [CaptureAction: CaptureShortcut],
                               bindings: [CaptureAction: CaptureShortcut]) -> Set<CaptureAction> {
        for action in CaptureAction.allCases where action.isRecordingOnly {
            if let tried = active[action] {
                remembered[action] = failed.contains(action) ? tried : nil
            } else if remembered[action] != bindings[action] {
                remembered[action] = nil
            }
        }
        return failed.union(remembered.keys)
    }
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

    /// ⌥⇧3, ⌥⇧4, ⌥⇧5, ⌥⇧6 (Isaac 2026-10-05: never ⌘⇧, which macOS keeps); ⌥D for live markup (2026-12-21).
    public static func defaultFor(_ action: CaptureAction) -> CaptureShortcut {
        let optionShift = option | shift
        switch action {
        case .fullscreen: return CaptureShortcut(keyCode: 0x14, modifiers: optionShift)
        case .area: return CaptureShortcut(keyCode: 0x15, modifiers: optionShift)
        case .menu: return CaptureShortcut(keyCode: 0x17, modifiers: optionShift)
        case .retake: return CaptureShortcut(keyCode: 0x16, modifiers: optionShift)
        case .record: return CaptureShortcut(keyCode: 0x1A, modifiers: optionShift)
        case .markup: return CaptureShortcut(keyCode: 0x02, modifiers: option)
        }
    }

    /// Both Command keys together (`BothCommandChord`), stored as a key code no keyboard sends; never registered with
    /// Carbon (Isaac 2026-12-02).
    public static let bothCommand = CaptureShortcut(keyCode: 0xFFFF, modifiers: command)

    public var isBothCommand: Bool { self == Self.bothCommand }

    /// The bindings to register now: a recording-only action is dropped outside a recording, so its keys type as
    /// usual (Isaac 2026-12-21).
    public static func active(_ bindings: [CaptureAction: CaptureShortcut],
                              recording: Bool) -> [CaptureAction: CaptureShortcut] {
        recording ? bindings : bindings.filter { !$0.key.isRecordingOnly }
    }

    public static func modifiers(command: Bool, shift: Bool, option: Bool, control: Bool) -> UInt32 {
        (command ? Self.command : 0) | (shift ? Self.shift : 0) | (option ? Self.option : 0) | (control ? Self.control : 0)
    }

    /// "⌥⇧4", in the order macOS menus use: ⌃⌥⇧⌘.
    public var display: String {
        if isBothCommand { return "Left ⌘ + Right ⌘" }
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
