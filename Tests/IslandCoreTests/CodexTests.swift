import Foundation
import Testing
@testable import IslandCore

@Suite struct CodexTests {
    let raw = [
        #"{"timestamp":"2026-09-16T00:01:43.334Z","type":"session_meta","payload":{"id":"01a0","cwd":"/Users/isaac/Projects/Island"}}"#,
        #"{"timestamp":"2026-09-16T00:02:00.000Z","type":"event_msg","payload":{"type":"task_started"}}"#,
        #"{"timestamp":"2026-09-16T00:03:00.000Z","type":"event_msg","payload":{"type":"token_count","info":{},"rate_limits":{"primary":{"used_percent":9.0,"window_minutes":300,"resets_at":1788920245},"secondary":{"used_percent":5.0,"window_minutes":10080,"resets_at":1789483534},"plan_type":"plus"}}}"#,
        #"{"timestamp":"2026-09-16T00:04:00.000Z","type":"event_msg","payload":{"type":"task_complete"}}"#,
    ]

    func lines(_ strings: [String]) -> [Substring] { strings.map { $0[...] } }

    @Test func summarizesASession() throws {
        let summary = try #require(CodexRolloutParser.summarize(lines(raw), fallbackID: nil))
        #expect(summary.sessionID == "01a0")
        #expect(summary.cwd == "/Users/isaac/Projects/Island")
        #expect(summary.state == .finished)
        let limits = try #require(summary.limits)
        #expect(limits.primary == CodexRateLimits.Window(usedPercent: 9, windowMinutes: 300,
                                                          resetsAt: Date(timeIntervalSince1970: 1_788_920_245)))
        #expect(limits.secondary?.windowMinutes == 10080)
        #expect(limits.plan == "plus")
    }

    @Test func approvalRequestsMeanWaiting() throws {
        let waiting = raw.prefix(2) + [#"{"timestamp":"2026-09-16T00:05:00.000Z","type":"event_msg","payload":{"type":"exec_approval_request"}}"#]
        let summary = try #require(CodexRolloutParser.summarize(lines(Array(waiting)), fallbackID: nil))
        #expect(summary.state.isWaiting)
    }

    @Test func nullRateLimitsAreIgnored() throws {
        let nullLimits = [raw[0], #"{"timestamp":"2026-09-16T00:03:00.000Z","type":"event_msg","payload":{"type":"token_count","rate_limits":null}}"#]
        #expect(try #require(CodexRolloutParser.summarize(lines(nullLimits), fallbackID: nil)).limits == nil)
    }

    @Test func fallsBackToTheFileIDWithoutSessionMeta() throws {
        let summary = try #require(CodexRolloutParser.summarize(lines(Array(raw.dropFirst())), fallbackID: "from-name"))
        #expect(summary.sessionID == "from-name")
        #expect(summary.cwd == "")
    }
}
