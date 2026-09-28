import SwiftUI

extension Color {
    /// Accepts "#RRGGBB" or "RRGGBB".
    init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }

    static let islandPink = Color(red: 1.0, green: 0.37, blue: 0.64)
    static let islandGreen = Color(red: 0.2, green: 0.78, blue: 0.35)
}
