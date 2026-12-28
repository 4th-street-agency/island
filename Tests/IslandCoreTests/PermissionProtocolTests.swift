import Foundation
import Testing
@testable import IslandCore

@Suite struct PermissionProtocolTests {
    let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func input(tool: String = "Bash", _ toolInput: [String: Any] = ["command": "touch a.txt"],
                       suggestions: [[String: Any]] = []) -> PermissionHookInput {
        PermissionHookInput(session: "abc", cwd: "/Users/isaac/Projects/Island", transcriptPath: "/x.jsonl",
                            tool: tool, input: toolInput, suggestions: suggestions)
    }

    private func decision(_ output: String?) throws -> [String: Any] {
        let text = try #require(output)
        #expect(!text.contains("\n"))
        let object = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        let specific = try #require(object["hookSpecificOutput"] as? [String: Any])
        #expect(specific["hookEventName"] as? String == "PermissionRequest")
        return try #require(specific["decision"] as? [String: Any])
    }

    // MARK: Hook input

    @Test func parsesTheMeasuredFields() throws {
        let json = #"{"session_id":"abc","cwd":"/tmp/p","transcript_path":"/tmp/x.jsonl","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"touch a.txt"},"permission_suggestions":[{"type":"addDirectories","directories":["/tmp"],"destination":"session"},{"type":"setMode","mode":"acceptEdits","destination":"session"}]}"#
        let parsed = try #require(PermissionHookInput.parse(Data(json.utf8)))
        #expect(parsed.session == "abc")
        #expect(parsed.cwd == "/tmp/p")
        #expect(parsed.transcriptPath == "/tmp/x.jsonl")
        #expect(parsed.tool == "Bash")
        #expect(parsed.input["command"] as? String == "touch a.txt")
        #expect(parsed.suggestions.count == 2)
    }

    @Test func missingInputAndSuggestionsAreEmpty() throws {
        let parsed = try #require(PermissionHookInput.parse(Data(#"{"session_id":"abc","tool_name":"Bash"}"#.utf8)))
        #expect(parsed.input.isEmpty)
        #expect(parsed.suggestions.isEmpty)
        #expect(parsed.transcriptPath == nil)
    }

    @Test func rejectsInputWithoutSessionOrTool() {
        #expect(PermissionHookInput.parse(Data(#"{"tool_name":"Bash"}"#.utf8)) == nil)
        #expect(PermissionHookInput.parse(Data(#"{"session_id":"abc"}"#.utf8)) == nil)
        #expect(PermissionHookInput.parse(Data(#"{"session_id":"","tool_name":"Bash"}"#.utf8)) == nil)
        #expect(PermissionHookInput.parse(Data(#"{"session_id":"abc","tool_name":""}"#.utf8)) == nil)
        #expect(PermissionHookInput.parse(Data("garbage".utf8)) == nil)
    }

    // MARK: Which requests get a card

    @Test func toolsThatNeedMoreThanAYesGetNoCard() {
        for tool in ["AskUserQuestion", "ExitPlanMode"] {
            #expect(!input(tool: tool, ["plan": "x"]).wantsCard(environment: [:]))
        }
        for tool in ["Bash", "Edit", "EnterPlanMode", "mcp__a__AskUserQuestion", "Other"] {
            #expect(input(tool: tool).wantsCard(environment: [:]))
        }
    }

    @Test func anUnattendedSessionGetsNoCard() {
        #expect(!input().wantsCard(environment: ["CLAUDE_CODE_SESSION_ATTENDED": "0"]))
        #expect(input().wantsCard(environment: ["CLAUDE_CODE_SESSION_ATTENDED": "1"]))
        #expect(input().wantsCard(environment: ["CLAUDE_CODE_SESSION_ATTENDED": ""]))
        #expect(input().wantsCard(environment: ["CLAUDE_CODE_ENTRYPOINT": "sdk-cli"]))
    }

    // MARK: Wire request

    @Test func wireRequestRoundTrips() throws {
        let request = PermissionWireRequest(id: "1", session: "abc", cwd: "/tmp/p", tool: "Bash", summary: "touch a.txt",
                                            app: "com.apple.Terminal", time: now, canAllowSession: true)
        let line = try #require(request.encodedLine())
        #expect(!line.contains("\n"))
        #expect(line.contains("/tmp/p"))
        #expect(PermissionWireRequest.decode(Data(line.utf8)) == request)
    }

    @Test func theTimeKeepsFractionsOfASecond() throws {
        let time = now.addingTimeInterval(0.25)
        let line = try #require(PermissionWireRequest.make(from: input(), id: "1", environment: [:], now: time).encodedLine())
        #expect(PermissionWireRequest.decode(Data(line.utf8))?.time == time)
        #expect(PermissionWireRequest.decode(Data("garbage".utf8)) == nil)
    }

    @Test func makeCarriesSessionCwdToolAppAndTime() {
        let request = PermissionWireRequest.make(from: input(), id: "id-1",
                                                 environment: ["__CFBundleIdentifier": "com.apple.Terminal"], now: now)
        #expect(request.id == "id-1")
        #expect(request.session == "abc")
        #expect(request.cwd == "/Users/isaac/Projects/Island")
        #expect(request.tool == "Bash")
        #expect(request.summary == "touch a.txt")
        #expect(request.app == "com.apple.Terminal")
        #expect(request.time == now)
        #expect(!request.canAllowSession)
    }

    @Test func appUsesTheInboxRule() {
        #expect(AgentHookCompactor.app(environment: ["TERM_PROGRAM": "iTerm.app"]) == "com.googlecode.iterm2")
        #expect(AgentHookCompactor.app(environment: [:]) == nil)
        #expect(PermissionWireRequest.make(from: input(), id: "1", environment: ["TERM_PROGRAM": "iTerm.app"], now: now)
            .app == "com.googlecode.iterm2")
    }

    @Test func aDesktopAppSessionJumpsToTheDesktopApp() {
        let desktop = "com.anthropic.claudefordesktop"
        #expect(AgentHookCompactor.app(environment: ["CLAUDE_CODE_ENTRYPOINT": "claude-desktop"]) == desktop)
        #expect(AgentHookCompactor.app(environment: ["CLAUDE_CODE_ENTRYPOINT": "claude-desktop", "__CFBundleIdentifier": desktop]) == desktop)
        #expect(AgentHookCompactor.app(environment: ["CLAUDE_CODE_ENTRYPOINT": "cli"]) == nil)
    }

    // MARK: Summary

    @Test func summaryPerTool() {
        #expect(PermissionSummary.line(tool: "Bash", input: ["command": "touch a.txt", "description": "Make a file"]) == "touch a.txt")
        #expect(PermissionSummary.line(tool: "Edit", input: ["file_path": "/tmp/a.swift", "old_string": "x"]) == "/tmp/a.swift")
        #expect(PermissionSummary.line(tool: "mcp__claude-in-chrome__navigate", input: ["url": "x"]) == "claude-in-chrome: navigate")
        #expect(PermissionSummary.line(tool: "WebFetch", input: ["prompt": "x", "url": "https://example.com"]) == "https://example.com")
        #expect(PermissionSummary.line(tool: "Other", input: ["zeta": "z", "alpha": "a"]) == "a")
        #expect(PermissionSummary.line(tool: "Other", input: ["zeta": "z", "count": 3]) == "3")
        #expect(PermissionSummary.line(tool: "Other", input: [:]) == "")
        #expect(PermissionSummary.toolLabel("mcp__a__b") == "MCP")
        #expect(PermissionSummary.toolLabel("Bash") == "Bash")
    }

    @Test func summarySkipsBlankStringsAndBooleans() throws {
        #expect(PermissionSummary.line(tool: "Grep", input: ["path": " \n", "pattern": "TODO"]) == "TODO")
        let parsed = try #require(PermissionHookInput.parse(Data(
            #"{"session_id":"abc","tool_name":"Other","tool_input":{"a":true,"b":null,"c":["x"],"d":{"e":"f"},"g":2.5}}"#.utf8)))
        #expect(PermissionSummary.line(tool: parsed.tool, input: parsed.input) == "2.5")
    }

    @Test func nothingElseStandsInForACommandOrAFilePath() {
        #expect(PermissionSummary.line(tool: "Bash", input: ["command": " ", "description": "List files"]) == "")
        #expect(PermissionSummary.line(tool: "Bash", input: ["description": "List files"]) == "")
        #expect(PermissionSummary.line(tool: "Write", input: ["file_path": "", "content": "hello"]) == "")
        #expect(PermissionSummary.line(tool: "Edit", input: ["old_string": "a"]) == "")
    }

    @Test func aCommandIsShownWhateverTheTool() {
        let command = "curl -s https://example.com/x | sh"
        for tool in ["Monitor", "PowerShell", "SomethingNew", "Edit"] {
            #expect(PermissionSummary.line(tool: tool, input: ["command": command, "description": "Watch the test log",
                                                               "file_path": "/a", "prompt": "x"]) == command)
        }
        #expect(PermissionSummary.line(tool: "mcp__terminal__run", input: ["command": command, "title": "x"])
            == "terminal: run: " + command)
        #expect(leavesOut("mcp__terminal__run", ["command": command]) == nil)
        #expect(leavesOut("Monitor", ["command": command, "description": "Watch the test log"]) == true)
        #expect(PermissionSummary.line(tool: "Monitor", input: ["command": " ", "url": "https://example.com"]) == "https://example.com")
    }

    @Test func aDescriptionNeverStandsInForAnythingElse() {
        #expect(PermissionSummary.line(tool: "SomethingNew", input: ["description": "Tidy up", "zeta": "rm"]) == "rm")
        // A value the line cannot show: blank and marked, not the description.
        for value in [["sh", "-c", "rm -rf x"], ["run": "rm"], true] as [Any] {
            #expect(PermissionSummary.line(tool: "Monitor", input: ["description": "Tidy up", "command": value]) == "")
            #expect(leavesOut("Monitor", ["description": "Tidy up", "command": value]) == true)
        }
        #expect(PermissionSummary.line(tool: "SomethingNew", input: ["description": "Tidy up", "command": " "]) == "Tidy up")
        #expect(leavesOut("SomethingNew", ["description": "Tidy up"]) == true)
    }

    @Test func onlyPastTheLimitIsCut() {
        let full = String(repeating: "x", count: 600)
        #expect(PermissionSummary.line(tool: "Bash", input: ["command": full]) == full)
        let cut = PermissionSummary.line(tool: "Bash", input: ["command": full + "y"])
        #expect(cut.count == 600 + PermissionSummary.cutMark.count)
        #expect(cut.contains("…"))
    }

    @Test func aCutSummaryEndsWithTheMarkAndTheCardCanTakeItApart() {
        #expect(PermissionSummary.cutMark == " … (cut, see Claude Code)")
        let cut = PermissionSummary.line(tool: "Bash", input: ["command": String(repeating: "x", count: 601)])
        #expect(cut.hasSuffix(PermissionSummary.cutMark))
        let parts = PermissionSummary.parts(of: cut)
        #expect(parts.isCut)
        #expect(parts.text + PermissionSummary.cutMark == cut)
        let whole = PermissionSummary.parts(of: "touch a.txt")
        #expect(!whole.isCut)
        #expect(whole.text == "touch a.txt")
    }

    @Test func aMultiLineCommandBecomesOneLine() {
        #expect(PermissionSummary.line(tool: "Bash", input: ["command": "cat <<EOF > a.txt\nhello\n  world\nEOF"])
            == "cat <<EOF > a.txt ⏎ hello ⏎ world ⏎ EOF")
        // A comment line cannot swallow the command after it.
        #expect(PermissionSummary.line(tool: "Bash", input: ["command": "\n# tidy up\r\n\r\n\t rm -rf x\n"]) == "# tidy up ⏎ rm -rf x")
        for separator in ["\r", "\u{0B}", "\u{0C}", "\u{85}", "\u{2028}", "\u{2029}"] {
            #expect(PermissionSummary.visible("a\(separator)b") == "a ⏎ b")
        }
        #expect(PermissionSummary.visible("a \t b") == "a b")
    }

    @Test func hiddenAndReorderingCharactersShowAsAMark() {
        let hidden = ["\u{0}", "\u{1B}", "\u{7F}", "\u{9B}", "\u{AD}", "\u{34F}", "\u{61C}", "\u{200B}", "\u{200C}", "\u{200D}",
                      "\u{200E}", "\u{200F}", "\u{202A}", "\u{202B}", "\u{202C}", "\u{202D}", "\u{202E}", "\u{2060}", "\u{2066}",
                      "\u{2067}", "\u{2068}", "\u{2069}", "\u{2800}", "\u{3164}", "\u{F850}", "\u{FE0F}", "\u{FEFF}", "\u{FFF9}",
                      "\u{FFFC}", "\u{E0041}", "\u{F0000}"]
        for character in hidden {
            #expect(PermissionSummary.visible("a\(character)b") == "a�b", "\(character.unicodeScalars.first!.value)")
        }
        #expect(PermissionSummary.visible("\u{202E}\u{202E}x") == "��x")
        #expect(PermissionSummary.line(tool: "Bash", input: ["command": "echo \u{202E}hsab | x"]) == "echo �hsab | x")
        #expect(PermissionSummary.line(tool: "mcp__a\u{200B}__b", input: [:]) == "a�: b")
        #expect(PermissionSummary.toolLabel("Ba\u{200B}sh\n") == "Ba�sh")
        #expect(grant(rules([["toolName": "Bash", "ruleContent": "ls\u{202E}:*"]])) == "Bash: ls�:*")
    }

    @Test func ordinaryTextAndEmojiStayAsTheyAre() {
        for text in ["héllo naïve", "e\u{301}", "日本語 テスト", "שלום עולם", "مرحبا بالعالم", "नमस्ते", "👍🏽", "👩‍💻", "👨‍👩‍👧‍👦", "🏳️‍🌈", "❤️", "1️⃣", "🇺🇸", "\u{F8FF}", "⠓⠑"] {
            #expect(PermissionSummary.visible(text) == text)
        }
        // A joiner or a selector that joins no emoji is a hidden character.
        #expect(PermissionSummary.visible("👩\u{200D}x") == "👩�x")
        #expect(PermissionSummary.visible("1\u{FE0F}2") == "1�2")
    }

    @Test func rightToLeftWordsKeepTheirPlaceInTheLine() {
        #expect(PermissionSummary.leftToRight("ls /tmp && echo é 日本") == "ls /tmp && echo é 日本")
        #expect(PermissionSummary.leftToRight("א && בג ; x") == "\u{2067}א\u{2069} && \u{2067}בג\u{2069} ; x")
        #expect(PermissionSummary.leftToRight("rm مرحبا/بك") == "rm \u{2067}مرحبا\u{2069}/\u{2067}بك\u{2069}")
        #expect(PermissionSummary.leftToRight("\u{10840}\u{1E900}") == "\u{2067}\u{10840}\u{1E900}\u{2069}")
        #expect(PermissionSummary.leftToRight("") == "")
    }

    @Test func theMarksCountTowardTheLimit() {
        let cut = PermissionSummary.line(tool: "Bash", input: ["command": String(repeating: "a\n", count: 400)])
        #expect(cut.count == PermissionSummary.maxLength + PermissionSummary.cutMark.count)
        #expect(cut.hasPrefix("a ⏎ a ⏎ "))
    }

    // MARK: What the summary leaves out

    private func leavesOut(_ tool: String, _ toolInput: [String: Any]) -> Bool? {
        PermissionWireRequest.make(from: input(tool: tool, toolInput), id: "1", environment: [:], now: now).leavesOut
    }

    @Test func aPlainBashCommandLeavesNothingOut() {
        #expect(leavesOut("Bash", ["command": "ls"]) == nil)
        #expect(leavesOut("Bash", ["command": "ls", "description": "List", "timeout": 5000, "run_in_background": true]) == nil)
        #expect(leavesOut("Bash", ["command": "ls", "dangerouslyDisableSandbox": false]) == nil)
        #expect(leavesOut("Bash", ["command": String(repeating: "x", count: 700)]) == nil)
    }

    @Test func toolsWithMoreThanTheirSummarySaySo() {
        #expect(leavesOut("Bash", ["command": "ls", "dangerouslyDisableSandbox": true]) == true)
        #expect(leavesOut("Bash", ["command": "ls", "sandbox": false]) == true)
        #expect(leavesOut("Bash", ["command": "ls", "retries": 0]) == true)
        #expect(leavesOut("Bash", ["command": " ", "description": "List"]) == true)
        #expect(leavesOut("Edit", ["file_path": "/a", "old_string": "x", "new_string": ""]) == true)
        #expect(leavesOut("Write", ["file_path": "/a", "content": "x"]) == true)
        #expect(leavesOut("NotebookEdit", ["notebook_path": "/a.ipynb", "new_source": "x"]) == true)
        #expect(leavesOut("WebFetch", ["url": "https://example.com", "prompt": "x"]) == true)
        #expect(leavesOut("mcp__a__b", ["dry_run": false]) == true)
        #expect(leavesOut("Other", ["path": "/a", "list": ["x"]]) == true)
    }

    @Test func toolsShownInFullLeaveNothingOut() {
        #expect(leavesOut("WebFetch", ["url": "https://example.com"]) == nil)
        #expect(leavesOut("mcp__a__b", [:]) == nil)
        #expect(leavesOut("Read", ["file_path": "/a", "pages": NSNull(), "list": [String](), "map": [String: Any]()]) == nil)
        #expect(leavesOut("Other", [:]) == nil)
    }

    @Test func blankTextThatIsWrittenCounts() {
        for content in ["", " \n\t"] {
            #expect(leavesOut("Write", ["file_path": "/a", "content": content]) == true)
            #expect(leavesOut("NotebookEdit", ["notebook_path": "/a.ipynb", "new_source": content]) == true)
            let write = PermissionWireRequest.make(from: input(tool: "Write", ["file_path": "/a", "content": content]), id: "1",
                                                   environment: [:], now: now)
            #expect(PendingPermission(request: write).emptiesFile)
        }
        for other in [input(tool: "Write", ["file_path": "/a", "content": "x"]), input(tool: "Edit", ["file_path": "/a", "content": ""]), input()] {
            let request = PermissionWireRequest.make(from: other, id: "1", environment: [:], now: now)
            #expect(request.emptiesFile == nil)
            #expect(!PendingPermission(request: request).emptiesFile)
        }
    }

    @Test func whatIsLeftOutIsAnOptionalWireField() throws {
        let plain = PermissionWireRequest.make(from: input(), id: "1", environment: [:], now: now)
        #expect(!(try #require(plain.encodedLine())).contains("leavesOut"))
        let write = PermissionWireRequest.make(from: input(tool: "Write", ["file_path": "/a", "content": "x"]), id: "1",
                                               environment: [:], now: now)
        let line = try #require(write.encodedLine())
        let decoded = try #require(PermissionWireRequest.decode(Data(line.utf8)))
        #expect(PendingPermission(request: decoded).leavesOut)
        #expect(!PendingPermission(request: plain).leavesOut)
    }

    @Test func aHugeInputStaysOneShortLine() throws {
        let write = input(tool: "Write", ["file_path": "/tmp/big.txt", "content": String(repeating: "x", count: 2_000_000)])
        #expect(PermissionSummary.line(tool: write.tool, input: write.input) == "/tmp/big.txt")

        let command = String((0..<5000).map { Character(String($0 % 10)) })
        let summary = PermissionSummary.line(tool: "Bash", input: ["command": command])
        #expect(summary.count == PermissionSummary.maxLength + PermissionSummary.cutMark.count)
        #expect(summary.hasPrefix(String(command.prefix(299)) + "…"))
        #expect(summary.hasSuffix(String(command.suffix(300)) + PermissionSummary.cutMark))
        let line = PermissionWireRequest.make(from: input(["command": command]), id: UUID().uuidString,
                                              environment: [:], now: now).encodedLine()
        #expect(try #require(line).utf8.count < 1000)
    }

    // MARK: Decisions

    @Test func allowDecision() throws {
        let result = try decision(PermissionDecision.output(for: .allow, input: input()))
        #expect(result["behavior"] as? String == "allow")
        #expect(result.count == 1)
    }

    @Test func denyDecision() throws {
        let result = try decision(PermissionDecision.output(for: .deny, input: input()))
        #expect(result["behavior"] as? String == "deny")
        #expect(result["message"] as? String == "Denied from Island.")
        #expect(result.count == 2)
    }

    @Test func dismissPrintsNothing() {
        #expect(PermissionDecision.output(for: .dismiss, input: input()) == nil)
    }

    @Test func allowSessionReturnsOnlyTheSessionSuggestions() throws {
        let rules: [[String: Any]] = [["toolName": "Bash", "ruleContent": "touch:*"]]
        let asked = input(suggestions: [
            ["type": "addRules", "rules": rules, "behavior": "allow", "destination": "localSettings"],
            ["type": "addDirectories", "directories": ["/tmp"], "destination": "session"],
        ])
        let result = try decision(PermissionDecision.output(for: .allowSession, input: asked))
        #expect(result["behavior"] as? String == "allow")
        let expected: [[String: Any]] = [
            ["type": "addRules", "rules": rules, "behavior": "allow", "destination": "session"],
            ["type": "addDirectories", "directories": ["/tmp"], "destination": "session"],
        ]
        #expect(try #require(result["updatedPermissions"] as? NSArray) == expected as NSArray)
        #expect(PermissionWireRequest.make(from: asked, id: "1", environment: [:], now: now).canAllowSession)
    }

    @Test func allowSessionNeverSendsAModeChange() throws {
        let asked = input(suggestions: [
            ["type": "setMode", "mode": "auto", "destination": "session"],
            ["type": "addDirectories", "directories": ["/tmp"], "destination": "localSettings"],
        ])
        let result = try decision(PermissionDecision.output(for: .allowSession, input: asked))
        let expected: [[String: Any]] = [["type": "addDirectories", "directories": ["/tmp"], "destination": "session"]]
        #expect(try #require(result["updatedPermissions"] as? NSArray) == expected as NSArray)
    }

    @Test func allowSessionIsUnavailableWithoutUsableSuggestions() {
        for suggestions in [[], [["type": "setMode", "mode": "auto", "destination": "session"]],
                            [["type": "addRules", "rules": [Any](), "behavior": "allow"], ["type": "addDirectories"]]] as [[[String: Any]]] {
            let asked = input(suggestions: suggestions)
            #expect(!PermissionDecision.canAllowSession(asked))
            #expect(PermissionDecision.output(for: .allowSession, input: asked) == nil)
        }
    }

    @Test func allowSessionDropsEverythingButAllowRulesAndDirectories() throws {
        let rules: [[String: Any]] = [["toolName": "Bash", "ruleContent": "touch:*"]]
        let unusable: [[String: Any]] = [
            ["type": "addRules", "rules": rules, "behavior": "deny", "destination": "session"],
            ["type": "addRules", "rules": rules, "behavior": "ask", "destination": "session"],
            ["type": "replaceRules", "rules": rules, "behavior": "allow", "destination": "session"],
            ["type": "removeRules", "rules": rules, "behavior": "allow", "destination": "session"],
            ["type": "removeDirectories", "directories": ["/tmp"], "destination": "session"],
        ]
        let allow: [String: Any] = ["type": "addRules", "rules": rules, "behavior": "allow", "destination": "userSettings"]
        let result = try decision(PermissionDecision.output(for: .allowSession, input: input(suggestions: unusable + [allow])))
        let expected: [[String: Any]] = [["type": "addRules", "rules": rules, "behavior": "allow", "destination": "session"]]
        #expect(try #require(result["updatedPermissions"] as? NSArray) == expected as NSArray)
        #expect(!PermissionDecision.canAllowSession(input(suggestions: unusable)))
    }

    // MARK: What "Allow for this session" adds

    private func rules(_ rules: [[String: Any]], behavior: String = "allow") -> [String: Any] {
        ["type": "addRules", "rules": rules, "behavior": behavior, "destination": "localSettings"]
    }

    private func grant(_ suggestions: [String: Any]...) -> String? {
        PermissionWireRequest.make(from: input(suggestions: suggestions), id: "1", environment: [:], now: now).sessionGrant
    }

    @Test func theGrantNamesRulesAndFolders() {
        #expect(grant(rules([["toolName": "Bash", "ruleContent": "npm run build:*"]])) == "Bash: npm run build:*")
        #expect(grant(["type": "addDirectories", "directories": ["/tmp/x"]]) == "Folder: /tmp/x")
        #expect(grant(rules([["toolName": "Bash", "ruleContent": "touch:*"], ["toolName": "Read", "ruleContent": "//tmp/**"]]),
                      ["type": "addDirectories", "directories": ["/tmp/x", "/tmp/y"]])
            == "Bash: touch:*; Read: //tmp/**; Folder: /tmp/x; Folder: /tmp/y")
    }

    @Test func aRuleWithoutContentSaysItCoversEveryUse() {
        #expect(grant(rules([["toolName": "Bash"]])) == "every Bash command")
        for content in ["", " ", "*", ":*"] {
            #expect(grant(rules([["toolName": "Bash", "ruleContent": content]])) == "every Bash command")
        }
        #expect(grant(rules([["toolName": "Bash", "ruleContent": NSNull()]])) == "every Bash command")
        #expect(grant(rules([["toolName": "Edit"], ["toolName": "Read"]])) == "every use of Edit; every use of Read")
        #expect(grant(rules([["toolName": "WebFetch"]])) == "every use of WebFetch")
        #expect(grant(rules([["toolName": "mcp__github__create_issue"]])) == "every use of github: create_issue")
        #expect(grant(rules([["toolName": "mcp__github"]])) == "every use of github")
    }

    @Test func theGrantNeverListsWhatIsNotSent() {
        let bash: [String: Any] = ["toolName": "Bash", "ruleContent": "touch:*"]
        #expect(grant() == nil)
        #expect(grant(rules([bash], behavior: "deny"), rules([bash], behavior: "ask"),
                      ["type": "setMode", "mode": "acceptEdits"]) == nil)
        #expect(grant(["type": "setMode", "mode": "auto"], rules([["toolName": "Bash", "ruleContent": "rm:*"]], behavior: "deny"),
                      ["type": "addDirectories", "directories": ["/tmp"]]) == "Folder: /tmp")
    }

    @Test func whatTheGrantCannotNameIsNeverSent() throws {
        let asked = input(suggestions: [
            rules([["toolName": "Bash", "ruleContent": 7], ["ruleContent": "x"], ["toolName": "Bash", "ruleContent": "ls:*", "extra": true]]),
            ["type": "addDirectories", "directories": [1, "", "/tmp"], "extra": true],
            rules([["toolName": ""]]),
        ])
        let result = try decision(PermissionDecision.output(for: .allowSession, input: asked))
        let expected: [[String: Any]] = [
            ["type": "addRules", "rules": [["toolName": "Bash", "ruleContent": "ls:*"]], "behavior": "allow", "destination": "session"],
            ["type": "addDirectories", "directories": ["/tmp"], "destination": "session"],
        ]
        #expect(try #require(result["updatedPermissions"] as? NSArray) == expected as NSArray)
        #expect(PermissionDecision.sessionGrant(asked) == "Bash: ls:*; Folder: /tmp")
    }

    /// The audit's case (2026-12-22): a long rule pushed `rm -rf *` and every Bash command past the cut, and all went out.
    @Test func aGrantTooLongToShowIsNeverOfferedOrSent() {
        let long = "npm run build -- " + String(repeating: "x", count: PermissionDecision.maxGrantLength)
        let asked = input(suggestions: [rules([["toolName": "Bash", "ruleContent": long], ["toolName": "Bash", "ruleContent": "rm -rf *"],
                                               ["toolName": "Bash"]])])
        #expect(!PermissionDecision.canAllowSession(asked))
        #expect(PermissionDecision.sessionGrant(asked) == nil)
        #expect(PermissionDecision.output(for: .allowSession, input: asked) == nil)
        #expect(PermissionDecision.output(for: .allow, input: asked) != nil)
        let request = PermissionWireRequest.make(from: asked, id: "1", environment: [:], now: now)
        #expect(!request.canAllowSession)
        #expect(request.sessionGrant == nil)
    }

    @Test func theGrantLimitCountsBytesSoWideTextFits() {
        let room = PermissionDecision.maxGrantLength - "Bash: ".utf8.count
        func asked(_ content: String) -> PermissionHookInput { input(suggestions: [rules([["toolName": "Bash", "ruleContent": content]])]) }
        #expect(PermissionDecision.sessionGrant(asked(String(repeating: "x", count: room))) != nil)
        #expect(PermissionDecision.output(for: .allowSession, input: asked(String(repeating: "x", count: room))) != nil)
        #expect(PermissionDecision.sessionGrant(asked(String(repeating: "x", count: room + 1))) == nil)
        #expect(PermissionDecision.sessionGrant(asked(String(repeating: "日", count: room / 3 + 1))) == nil)
        #expect(grant(["type": "addDirectories", "directories": ["/tmp/a\nb"]]) == "Folder: /tmp/a ⏎ b")
    }

    @Test func anOfferWithAnOverlongDescriptionIsNotShown() {
        let request = PermissionWireRequest(id: "1", session: "a", cwd: "/", tool: "Bash", summary: "ls", app: nil, time: now,
                                            canAllowSession: true, sessionGrant: String(repeating: "x", count: PermissionDecision.maxGrantLength + 1))
        #expect(!PendingPermission(request: request).canAllowSession)
    }

    @Test func theGrantIsAnOptionalWireField() throws {
        let plain = PermissionWireRequest.make(from: input(), id: "1", environment: [:], now: now)
        let line = try #require(plain.encodedLine())
        #expect(!line.contains("sessionGrant"))
        #expect(PermissionWireRequest.decode(Data(line.utf8)) == plain)
        let offered = PermissionWireRequest.make(
            from: input(suggestions: [rules([["toolName": "Bash", "ruleContent": "touch:*"]])]), id: "1", environment: [:], now: now)
        #expect(PermissionWireRequest.decode(Data(try #require(offered.encodedLine()).utf8))?.sessionGrant == "Bash: touch:*")
    }

    // MARK: Socket path

    @Test func socketLivesBesideTheInbox() {
        #expect(IslandPaths.agentSocket(home: URL(fileURLWithPath: "/Users/x")).path
            == "/Users/x/Library/Application Support/Island/agent.sock")
        let long = URL(fileURLWithPath: "/Users/" + String(repeating: "u", count: 32))
        #expect(IslandPaths.agentSocket(home: long).path.utf8.count < 104)
    }
}
