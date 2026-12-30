import Foundation

/// The colour a menu bar item draws its ring or symbol in, so it sits with the other items on a light bar and a dark
/// one (Isaac 2026-12-30: the timer's white ring and "6m" all but vanished on a light menu bar over a light
/// wallpaper). No tint, and a white or near-white one, take the menu bar's own label colour (nil here). Any other tint
/// keeps its original bright shade on every bar (Isaac 2026-12-30: "use original bright colours").
public enum MenuBarInk {
    /// The tint to draw for `tintHex` as "#RRGGBB", or nil for the menu bar's label colour (no tint, an unreadable
    /// hex, or white and near-white neutrals, which mean "plain": Copied, Power, accessories).
    public static func tintHex(_ tintHex: String?) -> String? {
        guard let tintHex, let (r, g, b) = channels(tintHex) else { return nil }
        if max(r, g, b) - min(r, g, b) <= 0x20, luminance(r, g, b) >= 0.7 { return nil }
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    /// WCAG relative luminance.
    static func luminance(_ r: Int, _ g: Int, _ b: Int) -> Double {
        func linear(_ v: Int) -> Double {
            let c = Double(v) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// The red, green and blue of "#RRGGBB" or "RRGGBB".
    static func channels(_ hex: String) -> (Int, Int, Int)? {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        return (Int((value >> 16) & 0xFF), Int((value >> 8) & 0xFF), Int(value & 0xFF))
    }
}
