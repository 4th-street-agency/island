import Foundation

/// Watches a Claude Code transcript for the answer given in the terminal. No hook fires after a No or Esc, but the
/// transcript gets a `tool_result` line for every answer (measured on Claude Code 2.1.354, 2026-12-21).
public final class TranscriptTail {
    /// Nil when the transcript could not be read at the start: then it never answers, and the hook still waits on
    /// Island and its own time limit.
    private let url: URL?
    private var offset: UInt64 = 0
    private var partial = Data()

    /// Starts at the file's end, so a `tool_result` already in it (an earlier tool's) never counts.
    public init(path: String?) {
        guard let path, let handle = FileHandle(forReadingAtPath: path) else {
            url = nil
            return
        }
        defer { try? handle.close() }
        guard let end = try? handle.seekToEnd() else {
            url = nil
            return
        }
        url = URL(fileURLWithPath: path)
        offset = end
    }

    /// True when a whole `tool_result` line was appended since the last call.
    public func sawToolResult() -> Bool {
        guard let url, let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return false }
        if size < offset {
            // Rewritten: go on from its new end, never from 0, so an old tool_result is not replayed as an answer.
            offset = size
            partial.removeAll()
            return false
        }
        guard (try? handle.seek(toOffset: offset)) != nil, let data = try? handle.readToEnd() else { return false }
        offset += UInt64(data.count)
        partial.append(data)

        var saw = false
        while let newline = partial.firstIndex(of: 0x0A) {
            let line = Data(partial[partial.startIndex..<newline])
            partial.removeSubrange(partial.startIndex...newline)
            if Self.isToolResult(line) { saw = true }
        }
        return saw
    }

    static func isToolResult(_ line: Data) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let message = object["message"] as? [String: Any],
              let content = message["content"] as? [Any] else { return false }
        return content.contains { ($0 as? [String: Any])?["type"] as? String == "tool_result" }
    }
}

/// When a waiting `Island --permission` stops, and what it prints. Only an answer clicked or keyed in Island prints
/// anything: a timeout, a dismissal, a closed connection or an unknown line leaves the terminal prompt as it is.
///
/// Known limit: after a Yes in the terminal the hook, and so the card, waits until the tool finishes, because the
/// transcript's `tool_result` and `PostToolUse` both arrive only then. An answer from the card in that window is one
/// Claude Code is expected to ignore (not measured).
public struct PermissionHookWait {
    /// Ten seconds inside the installed entry's own 600 s limit, so the hook always ends by itself.
    public static let giveUpAfter: TimeInterval = 590

    public enum Event {
        /// One line from Island.
        case reply(String)
        case closed
        case transcriptAnswered
        case parentGone
        case tick(Date)

        fileprivate var order: Int {
            switch self {
            case .transcriptAnswered: 0
            case .parentGone: 1
            case .reply: 2
            case .closed: 3
            case .tick: 4
            }
        }
    }

    public enum End: String, Sendable {
        case island, terminal, timeout, gone
    }

    public struct Outcome: Equatable, Sendable {
        /// What to print on stdout. Nil prints nothing.
        public var output: String?
        public var end: End
        /// The answer given in Island. Nil when there was none.
        public var reply: PermissionReply?
    }

    private let start: Date
    private let input: PermissionHookInput

    public init(start: Date, input: PermissionHookInput) {
        self.start = start
        self.input = input
    }

    /// The outcome of everything one poll saw. An answer already given in the terminal, or Claude Code gone, wins over a
    /// reply that arrived in the same poll, and a reply over the hangup or the time limit (audit of 2026-12-22).
    public func handle(_ events: [Event]) -> Outcome? {
        events.sorted { $0.order < $1.order }.lazy.compactMap { handle($0) }.first
    }

    /// Nil keeps waiting.
    public func handle(_ event: Event) -> Outcome? {
        switch event {
        case .reply(let line):
            return outcome(for: PermissionReply(rawValue: line.trimmingCharacters(in: .whitespacesAndNewlines)))
        case .transcriptAnswered:
            return Outcome(output: nil, end: .terminal, reply: nil)
        case .closed, .parentGone:
            return Outcome(output: nil, end: .gone, reply: nil)
        case .tick(let now):
            guard now.timeIntervalSince(start) >= Self.giveUpAfter else { return nil }
            return Outcome(output: nil, end: .timeout, reply: nil)
        }
    }

    private func outcome(for reply: PermissionReply?) -> Outcome {
        if reply == .dismiss { return Outcome(output: nil, end: .terminal, reply: nil) }
        guard let reply, let output = PermissionDecision.output(for: reply, input: input) else {
            return Outcome(output: nil, end: .gone, reply: nil)
        }
        return Outcome(output: output, end: .island, reply: reply)
    }
}
