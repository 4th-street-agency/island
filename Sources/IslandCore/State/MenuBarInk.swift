import Foundation

/// The colours a menu bar item draws in, so it reads like the other items on a light bar and a dark one (Isaac
/// 2026-12-30: the timer's white ring and "6m" all but vanished on a light menu bar over a light wallpaper). Text, an
/// untinted glyph and a white or near-white tint take the menu bar's own label colour (nil here). Any other tint is
/// kept where it reads against the bar; on a light bar a pale one (the break orange, the capture cyan) is deepened,
/// keeping its hue, just until it does.
public enum MenuBarInk {
    public enum Bar: Sendable { case light, dark }

    /// WCAG's minimum for a glyph against what is behind it (1.4.11, non-text contrast).
    public static let minimumContrast = 3.0

    /// What each bar is taken to be behind the item. Light: a light bar measured near #EDEAEA in Isaac's screenshot
    /// (2026-12-30), taken darker, as over a mid-tone wallpaper, because a darker bar is the harder case for dark ink.
    /// Dark: a dark bar, taken lighter than the usual #1E1E1E for the same reason with light ink.
    static func backgroundHex(_ bar: Bar) -> String { bar == .light ? "#E0E0E0" : "#262626" }

    /// The tint to draw for `tintHex` on `bar`, or nil for the menu bar's label colour (no tint, an unreadable hex, or
    /// a tint that cannot be made to read).
    public static func tintHex(_ tintHex: String?, bar: Bar) -> String? {
        guard let tintHex, let (r, g, b) = channels(tintHex) else { return nil }
        // White and near-white neutrals mean "plain" (Copied, Power, accessories): the label colour, like the system
        // items, rather than a faded grey on a light bar (audit 2026-12-30).
        if max(r, g, b) - min(r, g, b) <= 0x20, luminance(self.hex(r, g, b)) >= 0.7 { return nil }
        let hex = self.hex(r, g, b)
        if contrast(hex, on: bar) >= minimumContrast { return hex }
        guard bar == .light else { return nil }
        // Darker in small steps, every channel by the same factor so the hue stays.
        var factor = 1.0
        while factor > 0.2 {
            factor -= 0.02
            let deeper = self.hex(scale(r, factor), scale(g, factor), scale(b, factor))
            if contrast(deeper, on: bar) >= minimumContrast { return deeper }
        }
        return nil
    }

    /// The contrast ratio of `hex` against `bar`'s background.
    public static func contrast(_ hex: String, on bar: Bar) -> Double {
        let a = luminance(hex), b = luminance(backgroundHex(bar))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// WCAG relative luminance of a "#RRGGBB" colour; 0 for one that does not parse.
    static func luminance(_ hex: String) -> Double {
        guard let (r, g, b) = channels(hex) else { return 0 }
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

    private static func scale(_ v: Int, _ factor: Double) -> Int { Int((Double(v) * factor).rounded()) }

    private static func hex(_ r: Int, _ g: Int, _ b: Int) -> String { String(format: "#%02X%02X%02X", r, g, b) }
}
