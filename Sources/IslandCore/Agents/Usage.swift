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

    /// One transcript line, as raw bytes: skipped without parsing unless it mentions usage. Counts exactly what
    /// `tally(lines:day:seen:)` counts for the same line.
    public static func tally(line: Data, day: DateInterval, seen: inout Set<String>,
                             formatter: ISO8601DateFormatter) -> TokenTally {
        guard line.range(of: usageNeedle) != nil,
              let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              object["type"] as? String == "assistant",
              let stamp = object["timestamp"] as? String, let date = formatter.date(from: stamp), day.contains(date),
              let message = object["message"] as? [String: Any],
              let usage = message["usage"] as? [String: Any] else { return TokenTally() }
        let key = (message["id"] as? String) ?? (object["uuid"] as? String) ?? stamp
        guard seen.insert(key).inserted else { return TokenTally() }
        return TokenTally(input: int(usage["input_tokens"]), output: int(usage["output_tokens"]),
                          cacheWrite: int(usage["cache_creation_input_tokens"]),
                          cacheRead: int(usage["cache_read_input_tokens"]))
    }

    static let usageNeedle = Data("\"usage\"".utf8)

    public static func transcriptFormatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }

    private static func int(_ value: Any?) -> Int { (value as? NSNumber)?.intValue ?? 0 }
}

/// Splits bytes fed in chunks into lines (without "\n", and without a trailing "\r"), carrying a line that is cut
/// by a chunk boundary over to the next chunk. Empty lines are skipped. `consumed` counts the bytes up to and including
/// the last newline, so a reader resumes there and an unfinished last line is read again once it is complete.
public struct LineSplitter {
    private var pending = Data()
    private var fed: UInt64 = 0

    public init() {}

    public var consumed: UInt64 { fed - UInt64(pending.count) }
    public var pendingCount: Int { pending.count }

    public mutating func feed(_ chunk: Data, _ line: (Data) -> Void) {
        fed += UInt64(chunk.count)
        var start = chunk.startIndex
        while start < chunk.endIndex, let newline = chunk[start...].firstIndex(of: 0x0A) {
            var piece: Data
            if pending.isEmpty {
                piece = chunk[start..<newline]
            } else {
                pending.append(chunk[start..<newline])
                piece = pending
                pending = Data()
            }
            if piece.last == 0x0D { piece = piece.dropLast() }
            if !piece.isEmpty { line(piece) }
            start = newline + 1
        }
        if start < chunk.endIndex { pending.append(chunk[start...]) }
    }
}

/// Today's token totals from one transcript read in chunks (`ClaudeUsageTracker`); the same totals as tallying the
/// whole file at once.
public struct ClaudeUsageStream {
    public private(set) var tally = TokenTally()
    private var splitter = LineSplitter()
    private let day: DateInterval
    private let formatter: ISO8601DateFormatter

    public init(day: DateInterval, formatter: ISO8601DateFormatter = ClaudeUsageLedger.transcriptFormatter()) {
        self.day = day
        self.formatter = formatter
    }

    public var consumed: UInt64 { splitter.consumed }

    public mutating func feed(_ chunk: Data, seen: inout Set<String>) {
        var added = TokenTally()
        let day = day, formatter = formatter
        splitter.feed(chunk) { line in
            added.add(ClaudeUsageLedger.tally(line: line, day: day, seen: &seen, formatter: formatter))
        }
        tally.add(added)
    }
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
