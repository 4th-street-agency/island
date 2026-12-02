/// Both Command keys held together, as a shortcut (Isaac 2026-12-02). Carbon's hot keys need a key besides the
/// modifiers, so this one is read from the modifier flags of each event (`NSEvent.modifierFlags.rawValue`), which carry
/// a bit for each physical Command key. It fires the moment the second Command goes down with no other modifier held,
/// then once more only after both are let go. A key pressed while a Command is down (Command-Tab, Command-C) spoils
/// it until both are let go, so ordinary Command shortcuts never fire it.
public struct BothCommandChord: Sendable {
    /// The device bits for the left and right Command keys (IOKit's NX_DEVICELCMDKEYMASK, NX_DEVICERCMDKEYMASK).
    public static let leftCommand: UInt = 0x08
    public static let rightCommand: UInt = 0x10
    /// The device independent Command flag (`NSEvent.ModifierFlags.command`).
    public static let command: UInt = 1 << 20
    /// Shift, Control and Option (`NSEvent.ModifierFlags`); Caps Lock and Fn do not count.
    public static let others: UInt = (1 << 17) | (1 << 18) | (1 << 19)

    private var spent = false

    public init() {}

    /// A modifier change; true when it completes the chord.
    public mutating func flagsChanged(_ flags: UInt) -> Bool {
        let left = flags & Self.leftCommand != 0
        let right = flags & Self.rightCommand != 0
        if !left && !right {
            spent = false
            return false
        }
        guard left && right, !spent else { return false }
        spent = true
        return flags & Self.others == 0
    }

    /// A key went down with these modifiers.
    public mutating func keyDown(_ flags: UInt) {
        if flags & (Self.leftCommand | Self.rightCommand) != 0 { spent = true }
    }
}
