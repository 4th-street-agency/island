import Foundation
import Testing
@testable import IslandCore

@Suite struct ClaudeLimitsTests {
    let now = Date(timeIntervalSince1970: 1_790_600_000)
    let input = #"{"session_id":"s","model":{"id":"claude-opus-5-5","display_name":"Opus 5.5"},"rate_limits":{"five_hour":{"used_percentage":42.4,"resets_at":1790610000},"seven_day":{"used_percentage":18,"resets_at":1791000000}}}"#
    let command = ClaudeStatusLineInstaller.command(executable: "/Applications/Island.app/Contents/MacOS/Island")

    @Test func parsesBothWindows() throws {
        let limits = try #require(ClaudeStatusLine.limits(fromStatusLineInput: Data(input.utf8), now: now))
        #expect(limits.fiveHour == ClaudeRateLimits.Window(usedPercent: 42.4, resetsAt: Date(timeIntervalSince1970: 1_790_610_000)))
        #expect(limits.sevenDay?.usedPercent == 18)
        #expect(limits.observedAt == now)
        #expect(ClaudeStatusLine.model(fromStatusLineInput: Data(input.utf8)) == "Opus 5.5")
    }

    @Test func noRateLimitsMeansNil() {
        let plain = Data(#"{"model":{"display_name":"Sonnet 5"}}"#.utf8)
        #expect(ClaudeStatusLine.limits(fromStatusLineInput: plain, now: now) == nil)
        #expect(ClaudeStatusLine.model(fromStatusLineInput: plain) == "Sonnet 5")
        #expect(ClaudeStatusLine.limits(fromStatusLineInput: Data("junk".utf8), now: now) == nil)
    }

    @Test func expiredWindowsDropOut() throws {
        let limits = try #require(ClaudeStatusLine.limits(fromStatusLineInput: Data(input.utf8), now: now))
        let later = limits.current(at: Date(timeIntervalSince1970: 1_790_620_000))
        #expect(later.fiveHour == nil)
        #expect(later.sevenDay != nil)
        #expect(limits.current(at: Date(timeIntervalSince1970: 1_791_000_001)).isEmpty)
    }

    @Test func statusText() throws {
        let limits = try #require(ClaudeStatusLine.limits(fromStatusLineInput: Data(input.utf8), now: now))
        #expect(ClaudeStatusLine.text(for: limits, model: "Opus 5.5") == "Opus 5.5 · 5h 42% · week 18%")
        #expect(ClaudeStatusLine.text(for: nil, model: "Opus 5.5") == "Opus 5.5")
        #expect(ClaudeStatusLine.text(for: nil, model: nil) == "")
    }

    @Test func limitsRoundTripThroughJSON() throws {
        let limits = try #require(ClaudeStatusLine.limits(fromStatusLineInput: Data(input.utf8), now: now))
        let decoded = try JSONDecoder().decode(ClaudeRateLimits.self, from: JSONEncoder().encode(limits))
        #expect(decoded == limits)
    }

    @Test func commandIsGuardedAndTagged() {
        #expect(command == "[ -x '/Applications/Island.app/Contents/MacOS/Island' ] && '/Applications/Island.app/Contents/MacOS/Island' --statusline || true # island-statusline")
    }

    @Test func installsIntoSettingsWithoutAStatusLine() {
        let result = ClaudeStatusLineInstaller.installing(into: ["tui": "fullscreen"], command: command)
        #expect(ClaudeStatusLineInstaller.state(of: result) == .installed)
        #expect((result["statusLine"] as? [String: Any])?["command"] as? String == command)
        #expect(result["tui"] as? String == "fullscreen")
    }

    @Test func neverReplacesACustomStatusLine() {
        let custom: [String: Any] = ["statusLine": ["type": "command", "command": "~/bin/prompt.sh"]]
        #expect(ClaudeStatusLineInstaller.state(of: custom) == .otherCommand("~/bin/prompt.sh"))
        #expect(NSDictionary(dictionary: ClaudeStatusLineInstaller.installing(into: custom, command: command)).isEqual(to: custom))
        #expect(NSDictionary(dictionary: ClaudeStatusLineInstaller.removing(from: custom)).isEqual(to: custom))
    }

    @Test func removingTakesOnlyOurs() {
        let installed = ClaudeStatusLineInstaller.installing(into: ["tui": "fullscreen"], command: command)
        let removed = ClaudeStatusLineInstaller.removing(from: installed)
        #expect(removed["statusLine"] == nil)
        #expect(ClaudeStatusLineInstaller.state(of: removed) == .notInstalled)
    }
}
