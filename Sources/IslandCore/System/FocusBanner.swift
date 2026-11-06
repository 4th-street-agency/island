import Foundation

/// A Focus turning on or off.
public struct FocusChange: Equatable, Sendable {
    public var name: String
    public var isOn: Bool
    /// The Focus's own symbol, when the banner gave one.
    public var symbol: String?

    public init(name: String, isOn: Bool, symbol: String?) {
        self.name = name
        self.isOn = isOn
        self.symbol = symbol
    }
}

/// Reads a Focus change from the macOS Focus banner. macOS gives other apps no Focus name or state: the state service
/// refuses them and its files need Full Disk Access (measured 2026-11-06). The banner's accessibility labels say both.
public enum FocusBanner {
    /// The banner window's accessibility identifier.
    public static let identifier = "focus-system-banner"
    public static let fallbackSymbol = "moon.fill"

    /// `texts` are the banner's labels in order, `symbols` its images' symbol names, `onWord` and `offWord` the system's
    /// own words for the state. Nil until the banner holds both a name and a state.
    public static func read(texts: [String], symbols: [String], onWord: String, offWord: String) -> FocusChange? {
        let labels = texts
            .flatMap { $0.split(whereSeparator: { $0 == "," || $0.isNewline }) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        func matches(_ label: String, _ word: String) -> Bool {
            label.compare(word, options: .caseInsensitive) == .orderedSame
        }
        var isOn: Bool?
        var name: String?
        for label in labels {
            if matches(label, onWord) {
                isOn = isOn ?? true
            } else if matches(label, offWord) {
                isOn = isOn ?? false
            } else if name == nil {
                name = label
            }
        }
        guard let name, let isOn else { return nil }
        return FocusChange(name: name, isOn: isOn, symbol: symbols.first)
    }
}
