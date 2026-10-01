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

/// Round 3 (2026-10-01): today's Claude transcripts are read in chunks, never whole, so launch memory stays low.
@Suite struct LineSplitterTests {
    func lines(_ chunks: [String]) -> (lines: [String], consumed: UInt64, splitter: LineSplitter) {
        var splitter = LineSplitter()
        var out: [String] = []
        for chunk in chunks { splitter.feed(Data(chunk.utf8)) { out.append(String(decoding: $0, as: UTF8.self)) } }
        return (out, splitter.consumed, splitter)
    }

    @Test func aLineSplitAcrossChunksArrivesWhole() {
        let result = lines(["{\"a\":1}\n{\"b\"", ":2}\n{\"c", "\":3}\n"])
        #expect(result.lines == ["{\"a\":1}", "{\"b\":2}", "{\"c\":3}"])
        #expect(result.consumed == 24)
    }

    @Test func theNewlineItselfCanStartAChunk() {
        #expect(lines(["one", "\ntwo\n"]).lines == ["one", "two"])
        #expect(lines(["one\n", "", "two", "\n"]).lines == ["one", "two"])
    }

    @Test func crlfAndEmptyLinesAreHandled() {
        let result = lines(["a\r\n\r\n\nb\r", "\nc\n"])
        #expect(result.lines == ["a", "b", "c"])
        #expect(result.consumed == 11)
    }

    @Test func anUnfinishedLastLineWaitsAndIsNotConsumed() {
        // Claude Code may be mid-write: the partial line is read again next time, from `consumed`.
        let result = lines(["done\npart", "ial"])
        #expect(result.lines == ["done"])
        #expect(result.consumed == 5)
        #expect(result.splitter.pendingCount == 7)
    }
}

@Suite struct UsageStreamTests {
    let day = DateInterval(start: ISO8601DateFormatter().date(from: "2026-09-28T00:00:00Z")!, duration: 86_400)

    /// A transcript-like fixture: repeated message ids, other days, user lines that mention usage, blank lines, long
    /// lines and unicode.
    var fixture: String {
        var lines: [String] = []
        for i in 0..<300 {
            let id = "msg_\(i / 3)"   // three content blocks per message, counted once
            let hour = 10 + i % 12
            let stamp = i % 17 == 0 ? "2026-09-27T23:59:59.000Z" : "2026-09-28T\(hour):00:\(String(format: "%02d", i % 60)).000Z"
            let padding = String(repeating: "x", count: (i * 37) % 900)
            lines.append(#"{"type":"assistant","timestamp":"\#(stamp)","message":{"id":"\#(id)","content":"\#(padding) é ✓","usage":{"input_tokens":\#(i),"output_tokens":\#(2 * i),"cache_creation_input_tokens":\#(i % 7),"cache_read_input_tokens":\#(i * 11)}}}"#)
            if i % 10 == 0 { lines.append(#"{"type":"user","timestamp":"2026-09-28T12:00:00.000Z","message":{"content":"what is \"usage\""}}"#) }
            if i % 25 == 0 { lines.append("") }
        }
        // Line feeds only, as Claude Code writes them: the old whole-text split treated "\r\n" as one character and
        // never split there, so CRLF is covered by the splitter's own tests instead.
        return lines.joined(separator: "\n") + "\n"
    }

    @Test func streamedTotalsMatchTheWholeFileTally() {
        let text = fixture
        var seenOld = Set<String>()
        let old = ClaudeUsageLedger.tally(lines: text.split(separator: "\n"), day: day, seen: &seenOld)
        #expect(old.billable > 0)
        let data = Data(text.utf8)
        for chunkSize in [1, 7, 64, 1000, 4096, data.count] {
            var seen = Set<String>()
            var stream = ClaudeUsageStream(day: day)
            var start = 0
            while start < data.count {
                let end = min(data.count, start + chunkSize)
                stream.feed(data.subdata(in: start..<end), seen: &seen)
                start = end
            }
            #expect(stream.tally == old, "chunk size \(chunkSize)")
            #expect(stream.consumed == UInt64(data.count))
            #expect(seen == seenOld)
        }
    }
}
