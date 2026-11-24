import Foundation

/// Which screenshot a click on a menu bar activity item opens in the markup editor (Isaac 2026-11-24: "When I click
/// it, I want it to open the markup preview of the screenshot").
public enum MenuBarMarkup {
    /// Island's own capture card.
    public static let cardID = "capture.card"
    /// The peek for a screenshot macOS saved to its folder.
    public static let savedID = "screenshot"

    /// The capture on the card, or the newest screenshot macOS saved; nil for any other activity and for a recording,
    /// whose click opens the Tray card as before.
    public static func target(activity id: String, card: TrayItem?, saved: TrayItem?) -> TrayItem? {
        let item: TrayItem? = switch id {
        case cardID: card
        case savedID: saved
        default: nil
        }
        return item.flatMap { TrayItem.markupTarget([$0]) }
    }
}
