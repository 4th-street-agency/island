import Foundation

public struct TokenTally: Equatable, Sendable {
    public var input = 0
    public var output = 0
    public var cacheWrite = 0
    public var cacheRead = 0

    public init(input: Int = 0, output: Int = 0, cacheWrite: Int = 0, cacheRead: Int = 0) {
        self.input = input
        self.output = output
        self.cacheWrite = cacheWrite
        self.cacheRead = cacheRead
    }

    /// Tokens that count against usage (cache reads are cheap and excluded).
    public var billable: Int { input + output + cacheWrite }

    public mutating func add(_ other: TokenTally) {
        input += other.input
        output += other.output
        cacheWrite += other.cacheWrite
        cacheRead += other.cacheRead
    }
}

public enum ClaudeUsageLedger {
    /// Sums assistant usage from Claude Code transcript lines stamped within `day`.
    /// Claude Code writes one line per content block with the same message id; `seen` makes each count once.
    public static func tally(lines: [Substring], day: DateInterval, seen: inout Set<String>) -> TokenTally {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var tally = TokenTally()
        for line in lines where line.contains("\"usage\"") {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  object["type"] as? String == "assistant",
                  let stamp = object["timestamp"] as? String, let date = formatter.date(from: stamp), day.contains(date),
                  let message = object["message"] as? [String: Any],
                  let usage = message["usage"] as? [String: Any] else { continue }
            let key = (message["id"] as? String) ?? (object["uuid"] as? String) ?? stamp
            guard seen.insert(key).inserted else { continue }
            tally.add(TokenTally(input: int(usage["input_tokens"]), output: int(usage["output_tokens"]),
                                 cacheWrite: int(usage["cache_creation_input_tokens"]),
                                 cacheRead: int(usage["cache_read_input_tokens"])))
        }
        return tally
    }

    private static func int(_ value: Any?) -> Int { (value as? NSNumber)?.intValue ?? 0 }
}

public enum TokenText {
    /// 1_234 -> "1.2K", 12_000 -> "12K", 1_260_000 -> "1.3M".
    public static func short(_ count: Int) -> String {
        func format(_ value: Double, _ unit: String) -> String {
            var text = value < 10 ? String(format: "%.1f", value) : String(format: "%.0f", value)
            if text.hasSuffix(".0") { text.removeLast(2) }
            return text + unit
        }
        if count < 1_000 { return "\(count)" }
        if count < 1_000_000 { return format(Double(count) / 1_000, "K") }
        return format(Double(count) / 1_000_000, "M")
    }
}
