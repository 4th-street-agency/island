import Foundation
import Testing
@testable import IslandCore

/// Antigravity CLI quota, from `agy usage --json` (Isaac 2026-12-09: "add support for google antigravity cli usage
/// monitoring"). Each model group has a 5 hour and a weekly window; the CLI reports what is left, Island shows what
/// is used.
@Suite struct AntigravityUsageTests {
    let now = Date(timeIntervalSince1970: 1_796_830_000)

    /// The shape `agy usage --json` printed on 2026-12-09 (descriptions shortened).
    let sample = """
    {"conversation_id":"","status":"SUCCESS","response":"Gemini Models\\tWeekly Limit Remaining\\t88%\\t...",
     "usage":{"input_tokens":0,"output_tokens":0},
     "command":{"name":"usage","data":{"description":"Within each group, models share a weekly limit and a 5-hour limit.",
      "groups":[
       {"name":"Gemini Models","description":"Models within this group: Gemini 4 Neon",
        "buckets":[
         {"id":"gemini-weekly","name":"Weekly Limit Remaining","window":"weekly",
          "remaining_fraction":0.8780519962310791,"reset_time":"2026-12-15T19:12:47Z"},
         {"id":"gemini-5h","name":"Five Hour Limit Remaining","window":"5h",
          "remaining_fraction":0.8047147989273071,"reset_time":"2026-12-09T21:04:29Z"}]},
       {"name":"Claude and GPT models","description":"Models within this group: Claude Opus 5.5",
        "buckets":[
         {"id":"3p-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":1},
         {"id":"3p-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":1}]}]}}}
    """

    @Test func eachGroupBecomesUsedPercentagesWithTheirResets() throws {
        let quota = try #require(AntigravityUsageParser.parse(Data(sample.utf8), now: now))
        #expect(quota.observedAt == now)
        #expect(quota.groups.map(\.name) == ["Gemini Models", "Claude and GPT models"])
        let gemini = quota.groups[0]
        #expect(abs((gemini.fiveHour?.usedPercent ?? 0) - 19.53) < 0.01)
        #expect(abs((gemini.weekly?.usedPercent ?? 0) - 12.19) < 0.01)
        #expect(gemini.fiveHour?.resetsAt == ISO8601DateFormatter().date(from: "2026-12-09T21:04:29Z"))
        #expect(gemini.weekly?.resetsAt == ISO8601DateFormatter().date(from: "2026-12-15T19:12:47Z"))
    }

    @Test func anUntouchedWindowIsZeroWithNoReset() throws {
        let quota = try #require(AntigravityUsageParser.parse(Data(sample.utf8), now: now))
        let thirdParty = quota.groups[1]
        #expect(thirdParty.fiveHour == AntigravityQuota.Window(usedPercent: 0, resetsAt: nil))
        #expect(thirdParty.weekly == AntigravityQuota.Window(usedPercent: 0, resetsAt: nil))
        #expect(!thirdParty.isUsed)
        #expect(quota.groups[0].isUsed)
    }

    @Test func aFailedOrUnfamiliarReplyIsNothing() {
        #expect(AntigravityUsageParser.parse(Data(#"{"status":"ERROR","response":"You are not logged in"}"#.utf8), now: now) == nil)
        #expect(AntigravityUsageParser.parse(Data("not json".utf8), now: now) == nil)
        #expect(AntigravityUsageParser.parse(Data(#"{"status":"SUCCESS","command":{"data":{"groups":[]}}}"#.utf8), now: now) == nil)
    }

    @Test func anUnknownWindowIsLeftOut() throws {
        let raw = """
        {"status":"SUCCESS","command":{"data":{"groups":[{"name":"Gemini Models","buckets":[
          {"window":"daily","remaining_fraction":0.5,"reset_time":"2026-12-10T00:00:00Z"},
          {"window":"5h","remaining_fraction":0.25,"reset_time":"2026-12-09T21:04:29Z"}]}]}}}
        """
        let group = try #require(AntigravityUsageParser.parse(Data(raw.utf8), now: now)?.groups.first)
        #expect(group.fiveHour?.usedPercent == 75)
        #expect(group.weekly == nil)
    }

    @Test func fractionsOutsideZeroToOneAreClamped() throws {
        let raw = """
        {"status":"SUCCESS","command":{"data":{"groups":[{"name":"Gemini Models","buckets":[
          {"window":"5h","remaining_fraction":-0.2,"reset_time":"2026-12-09T21:04:29Z"},
          {"window":"weekly","remaining_fraction":1.4}]}]}}}
        """
        let group = try #require(AntigravityUsageParser.parse(Data(raw.utf8), now: now)?.groups.first)
        #expect(group.fiveHour?.usedPercent == 100)
        #expect(group.weekly?.usedPercent == 0)
    }

    @Test func theShortLabelNamesTheModelFamily() {
        #expect(AntigravityQuota.Group.shortLabel(for: "Gemini Models") == "Gemini")
        #expect(AntigravityQuota.Group.shortLabel(for: "Claude and GPT models") == "Claude/GPT")
        #expect(AntigravityQuota.Group.shortLabel(for: "Something New") == "Something New")
    }
}

/// When Island runs `agy usage` again: it is a network call that takes about 2.5 s, so it runs at most once a minute
/// while Antigravity is in use and every 15 minutes otherwise.
@Suite struct AntigravityRefreshTests {
    let t0 = Date(timeIntervalSince1970: 1_796_830_000)

    @Test func theFirstReadIsAlwaysDue() {
        #expect(AntigravityRefresh.isDue(now: t0, lastFetch: nil, lastActivity: nil))
    }

    @Test func withNoNewActivityItWaitsFifteenMinutes() {
        #expect(!AntigravityRefresh.isDue(now: t0 + 14 * 60, lastFetch: t0, lastActivity: t0 - 100))
        #expect(AntigravityRefresh.isDue(now: t0 + 15 * 60, lastFetch: t0, lastActivity: t0 - 100))
        #expect(AntigravityRefresh.isDue(now: t0 + 15 * 60, lastFetch: t0, lastActivity: nil))
    }

    @Test func newActivityMakesItDueAfterAMinute() {
        #expect(!AntigravityRefresh.isDue(now: t0 + 30, lastFetch: t0, lastActivity: t0 + 10))
        #expect(AntigravityRefresh.isDue(now: t0 + 60, lastFetch: t0, lastActivity: t0 + 10))
    }

    @Test func activityBeforeTheLastReadDoesNotCount() {
        #expect(!AntigravityRefresh.isDue(now: t0 + 120, lastFetch: t0, lastActivity: t0))
    }
}
