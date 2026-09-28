import Foundation
import Testing
@testable import IslandCore

@Suite struct UsageTests {
    let raw = [
        #"{"type":"assistant","timestamp":"2026-09-28T15:00:00.000Z","message":{"id":"msg_1","usage":{"input_tokens":10,"output_tokens":20,"cache_creation_input_tokens":30,"cache_read_input_tokens":400}}}"#,
        #"{"type":"assistant","timestamp":"2026-09-28T15:00:01.000Z","message":{"id":"msg_1","usage":{"input_tokens":10,"output_tokens":20,"cache_creation_input_tokens":30,"cache_read_input_tokens":400}}}"#,
        #"{"type":"assistant","timestamp":"2026-09-27T15:00:00.000Z","message":{"id":"msg_0","usage":{"input_tokens":99,"output_tokens":99}}}"#,
        #"{"type":"user","timestamp":"2026-09-28T15:00:00.000Z","message":{"role":"user","content":"usage"}}"#,
    ]

    var day: DateInterval {
        DateInterval(start: ISO8601DateFormatter().date(from: "2026-09-28T00:00:00Z")!, duration: 86_400)
    }

    @Test func countsEachMessageOnceAndOnlyToday() {
        var seen = Set<String>()
        let tally = ClaudeUsageLedger.tally(lines: raw.map { $0[...] }, day: day, seen: &seen)
        #expect(tally == TokenTally(input: 10, output: 20, cacheWrite: 30, cacheRead: 400))
        #expect(tally.billable == 60)
        #expect(ClaudeUsageLedger.tally(lines: raw.map { $0[...] }, day: day, seen: &seen) == TokenTally())
    }

    @Test func shortTokenText() {
        #expect(TokenText.short(999) == "999")
        #expect(TokenText.short(1_000) == "1K")
        #expect(TokenText.short(1_234) == "1.2K")
        #expect(TokenText.short(12_000) == "12K")
        #expect(TokenText.short(1_260_000) == "1.3M")
    }
}
