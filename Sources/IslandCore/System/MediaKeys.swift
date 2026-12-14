import Foundation

/// The volume and brightness keys Island takes when it hides the macOS overlay (NX_KEYTYPE_* codes).
public enum MediaKey: Int, Equatable, Sendable {
    case volumeUp = 0
    case volumeDown = 1
    case brightnessUp = 2
    case brightnessDown = 3
    case mute = 7

    public var isVolume: Bool { self == .volumeUp || self == .volumeDown || self == .mute }
}

/// One media key press or release, decoded from a systemDefined event's subtype and data1.
public struct MediaKeyEvent: Equatable, Sendable {
    public static let auxControlSubtype = 8
    /// NX_KEYTYPE_PLAY. Not one of Island's keys, so the decoder returns nil and Island's tap passes it through.
    public static let playKeyType = 16

    /// data1 for an aux control key event, as the HID system builds it: the key type in the high 16 bits, and
    /// 0x0A (down) or 0x0B (up) in bits 8 to 15.
    public static func auxControlData1(keyType: Int, isDown: Bool) -> Int {
        (keyType << 16) | ((isDown ? 0x0A : 0x0B) << 8)
    }

    public var key: MediaKey
    public var isDown: Bool
    public var isRepeat: Bool

    public init(key: MediaKey, isDown: Bool, isRepeat: Bool) {
        self.key = key
        self.isDown = isDown
        self.isRepeat = isRepeat
    }

    /// Returns nil for anything that is not one of Island's keys (play, next, keyboard backlight, other subtypes).
    public init?(subtype: Int, data1: Int) {
        guard subtype == Self.auxControlSubtype else { return nil }
        let flags = data1 & 0xFFFF
        let state = (flags & 0xFF00) >> 8
        guard let key = MediaKey(rawValue: (data1 & 0xFFFF_0000) >> 16), state == 0x0A || state == 0x0B else { return nil }
        self.init(key: key, isDown: state == 0x0A, isRepeat: flags & 0x1 != 0)
    }

    /// The brightness keys as plain key events: Apple keyboards send codes 144 and 145 or F15 and F14 rather than
    /// media keys (measured 2026-11-06). Nil for everything else, and for a shortcut held with ⌘ or ⌃.
    public init?(keyCode: Int, isDown: Bool, isRepeat: Bool, commandOrControl: Bool) {
        guard !commandOrControl else { return nil }
        switch keyCode {
        case 144, 113: self.init(key: .brightnessUp, isDown: isDown, isRepeat: isRepeat)
        case 145, 107: self.init(key: .brightnessDown, isDown: isDown, isRepeat: isRepeat)
        default: return nil
        }
    }
}

public enum MediaKeyAction: Equatable, Sendable {
    case volume(up: Bool, fine: Bool)
    case toggleMute
    case brightness(up: Bool, fine: Bool)
}

public enum MediaKeyDecision: Equatable, Sendable {
    /// Swallow the event; nil means swallow without changing anything (key up, held mute).
    case consume(MediaKeyAction?)
    case passThrough
}

public struct MediaKeyContext: Equatable, Sendable {
    public var tapActive: Bool
    public var volumeAvailable: Bool
    public var brightnessAvailable: Bool
    /// The display under the pointer shows a top island, where Island's HUD draws. On a rail display the key passes
    /// through and macOS's own overlay shows there instead (stress test 2026-11-11, Isaac 2026-11-11: decided per key
    /// press by the display under the pointer).
    public var pointerOnTopIsland: Bool

    public init(tapActive: Bool, volumeAvailable: Bool, brightnessAvailable: Bool, pointerOnTopIsland: Bool = true) {
        self.tapActive = tapActive
        self.volumeAvailable = volumeAvailable
        self.brightnessAvailable = brightnessAvailable
        self.pointerOnTopIsland = pointerOnTopIsland
    }
}

/// How Island hides the macOS volume and brightness overlay.
public enum OverlayHiding: Equatable, Sendable {
    /// Take the keys with an event tap and set the levels itself (needs Accessibility).
    case keyTap
    /// Pause OSDUIHelper. Only useful before macOS 26, where OSDUIHelper still draws the overlay.
    case pauseHelper
    case none
}

public enum MediaKeyPolicy {
    /// "Hide the macOS overlay" counts only while some display shows a top island: with only the rail there is nowhere
    /// to draw Island's HUD, so the keys pass through and macOS shows its own (controller ruling, final review
    /// 2026-11-10, until step 3's native island policy).
    public static func hidesSystemOverlay(setting: Bool, topIslandShown: Bool) -> Bool {
        setting && topIslandShown
    }

    public static func tapShouldRun(hudEnabled: Bool, hideSystem: Bool, trusted: Bool) -> Bool {
        hudEnabled && hideSystem && trusted
    }

    public static func overlayHiding(hudEnabled: Bool, hideSystem: Bool, trusted: Bool, osMajor: Int) -> OverlayHiding {
        if tapShouldRun(hudEnabled: hudEnabled, hideSystem: hideSystem, trusted: trusted) { return .keyTap }
        guard hudEnabled, hideSystem else { return .none }
        return osMajor < 26 ? .pauseHelper : .none
    }

    /// `fine` is Option+Shift held. Key ups for keys Island takes are consumed too, so apps never see half a press.
    public static func decide(_ event: MediaKeyEvent, fine: Bool, context: MediaKeyContext) -> MediaKeyDecision {
        guard context.tapActive, context.pointerOnTopIsland else { return .passThrough }
        let available = event.key.isVolume ? context.volumeAvailable : context.brightnessAvailable
        guard available else { return .passThrough }
        guard event.isDown else { return .consume(nil) }
        switch event.key {
        case .volumeUp: return .consume(.volume(up: true, fine: fine))
        case .volumeDown: return .consume(.volume(up: false, fine: fine))
        case .mute: return .consume(event.isRepeat ? nil : .toggleMute)
        case .brightnessUp: return .consume(.brightness(up: true, fine: fine))
        case .brightnessDown: return .consume(.brightness(up: false, fine: fine))
        }
    }
}

/// Tracks presses on the tap thread so a press is never split and a key Island failed to act on is never swallowed.
/// A key up is consumed exactly when its key down was; a key down whose action fails passes through.
public struct MediaKeyPresses: Sendable {
    private var consumed: Set<MediaKey> = []

    public init() {}

    /// Returns true to consume the event. `perform` applies the action and returns whether it took effect.
    public mutating func handle(_ event: MediaKeyEvent, fine: Bool, context: MediaKeyContext,
                                perform: (MediaKeyAction) -> Bool) -> Bool {
        guard event.isDown else { return consumed.remove(event.key) != nil }
        switch MediaKeyPolicy.decide(event, fine: fine, context: context) {
        case .passThrough:
            consumed.remove(event.key)
            return false
        case .consume(nil):
            // A held mute: part of the press only if the first down was ours.
            return consumed.contains(event.key)
        case let .consume(.some(action)):
            guard perform(action) else {
                consumed.remove(event.key)
                return false
            }
            consumed.insert(event.key)
            return true
        }
    }
}

public struct VolumeState: Equatable, Sendable {
    public var level: Double
    public var muted: Bool

    public init(level: Double, muted: Bool) {
        self.level = level
        self.muted = muted
    }
}

public enum MediaKeyStep {
    public static let coarse = 1.0 / 16
    public static let fine = 1.0 / 64

    /// Moves to the next grid point in the key's direction, so an off-grid level lands back on the grid. Clamped to 0...1.
    /// Outputs round what they are given (Studio Display Speakers read 0.5625 back as 0.5596), so a level within a
    /// quarter step of a grid point counts as on it; otherwise a key would keep landing on the point it just left.
    public static func next(_ level: Double, up: Bool, fine: Bool) -> Double {
        let step = fine ? Self.fine : coarse
        let position = level / step
        let nearest = position.rounded()
        let base = abs(position - nearest) < 0.25 ? nearest : (up ? position.rounded(.down) : position.rounded(.up))
        return min(1, max(0, (base + (up ? 1 : -1)) * step))
    }

    /// A volume key: unmutes first, then steps.
    public static func volume(up: Bool, fine: Bool, from state: VolumeState) -> VolumeState {
        VolumeState(level: next(state.level, up: up, fine: fine), muted: false)
    }

    public static func toggleMute(_ state: VolumeState) -> VolumeState {
        VolumeState(level: state.level, muted: !state.muted)
    }
}
