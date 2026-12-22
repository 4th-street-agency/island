/// Gives the keyboard back to the app in front, after a click that sends the user to another app or answers a permission
/// prompt. The click made the island's panel or the rail key, and when the other app was in front already nothing else
/// takes that away: the next words typed for the terminal, a "y" among them, would answer the next prompt (audit of
/// 2026-12-22). A click on the rest of the permission card keeps the keyboard, for Y, S and N.
@MainActor
enum KeyboardHandBack {
    /// Set by the window manager.
    static var release: (() -> Void)?

    static func now() { release?() }
}
