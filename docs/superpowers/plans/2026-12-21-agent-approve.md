# Approve or Deny Agent Prompts Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When a Claude Code session stops for permission, the island shows a card with Allow, Allow for this session, Deny and Jump, answers the terminal prompt through a `PermissionRequest` hook, and gets out of the way the moment the terminal is answered first.

**Architecture:** A new hook entry, `Island --permission`, connects to a Unix socket Island serves at `~/Library/Application Support/Island/agent.sock`, sends one JSON line and waits for one answer line while it watches the session transcript. Everything with a rule in it is pure and tested in IslandCore: the wire format and one line summary, the decision JSON, the hook's wait state machine, the transcript tail, the pending queue (with its inbox clearing rule), the card's activity and the key mapping, and the installer for the tagged hook entry. The Island target holds only glue: the hook entry's poll loop, a POSIX socket server, a `PermissionPrompts` controller owned by `AgentsFeature`, the card view, the key handling in the island window, and the Settings switch.

**Tech Stack:** Swift 6 toolchain in Swift 5 language mode, SwiftPM (IslandCore library, Island executable), SwiftUI and AppKit, POSIX `AF_UNIX` sockets and `poll`, `os.Logger`, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-21-agent-approve-design.md` (committed on `feat/agent-approve`). Read it in full before any task; its "Measured facts" are binding.

## Global Constraints

- Hook entry: argument `--permission`, dispatched in `Sources/Island/main.swift` before `--hook`. Optional `--socket <path>` overrides the socket path (smoke tests only; the installed command never passes it).
- Socket: `IslandPaths.agentSocket()` = `~/Library/Application Support/Island/agent.sock`, mode 0600, newline delimited JSON, one request line up, one reply line down. A path of 104 UTF-8 bytes or more is refused (macOS `sun_path` limit): the server does not start, the hook exits silently.
- Reply lines: `allow`, `allowSession`, `deny`, `dismiss` (Island cleared it because the terminal answered). Anything else, or a closed connection, means print nothing.
- Hook output, exactly (key order free): allow `{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}`; deny adds `"message":"Denied from Island."` with `"behavior":"deny"`; allowSession is allow plus `"updatedPermissions"`: every `permission_suggestions` entry whose `type` is `"addRules"` (with `"behavior":"allow"`) or `"addDirectories"`, copied with `destination` set to `"session"`. Entries of any other type (`setMode`, `replaceRules`, `removeRules`, `removeDirectories`) are never sent. No broad fallback rule ever (lead ruling 2026-12-21: a bare `{"toolName":"Bash"}` rule would allow every command). When no entry qualifies, the request carries `canAllowSession: false`, the card hides "Allow for this session", the S key does nothing, and a stray `allowSession` reply is treated as an unknown line (silent).
- No socket, refused connection, unparseable stdin, closed connection, `dismiss`, timeout: no stdout, exit 0.
- Timeouts: hook entry installed with `"timeout": 600`; the hook gives up by itself at 590 s.
- Hook entry tag: `# island-agent-permission` (must not contain `# island-agent-inbox`, which `ClaudeHookInstaller.removing` matches by substring). Event `PermissionRequest`.
- `ClaudeHookInstaller.events` gains `PostToolUse`.
- Card activity: id `agentPermission`, kind `.agentWaiting`, presentation `.card`, priority 92, symbol `hand.raised.fill`, tint `#FF5FA2`.
- Keys Y allow, S allow for this session, N deny; only with no Command, Option or Control held, only while the island window is key and the permission card is in front. The island never takes the keyboard on its own for a prompt.
- Copy, exact: buttons "Allow", "Allow for this session", "Deny", "Jump"; counter "1 of 3"; Settings switch "Answer permission prompts in Island", caption "When a Claude Code session asks for permission, answer it from the island. The terminal prompt still works."
- No em dashes or en dashes in user facing strings, CHANGELOG lines or code comments.
- Comments cite the owner and date in the house style, for example `(Isaac 2026-12-21: "approved, go with socket option")`.
- Logging: `Logger(subsystem: "com.4thstreet.island", category: "permission")`. One line per request from the hook: tool name, answer, how it ended (`island`, `terminal`, `timeout`, `gone`). Never the command, the summary, a file path or the socket path. Every interpolated value the live checks read (tool, answer, end, errno) is a `String` or `Int` marked `privacy: .public`; os.Logger redacts unmarked dynamic strings as `<private>`, and an optional must be unwrapped to a `String` first (`reply?.rawValue ?? "none"`).
- Known limit (spec "Terminal answers", noted in a doc comment on `PermissionHookWait` and on `PermissionPrompts`): after a Yes in the terminal, the card stays until the tool finishes, because both the transcript `tool_result` and `PostToolUse` arrive only then. A click on the card in that window sends an answer Claude Code is expected to ignore (unmeasured; live check 4 records it).
- Never answer on a timeout, a dismissal, a close or by default. Only a click or a key answers.
- Workflow, every task:
  - Work only in the `feat/agent-approve` worktree the lead names. No new branches or worktrees.
  - Builds and tests: `bash ~/.claude/skills/orchestrating-subagents/scripts/heavy.sh swift test --filter <Suite>` and `... heavy.sh swift build` (one shared `.build`).
  - Touch only the files your task lists. If the build breaks in a file outside your list, another lane is mid edit: wait a minute and retry, never fix it.
  - Commit only your paths: `git commit -m "<msg>" -- <paths>` (never `git add -A` or `git commit -a`). End the message with a blank line and `Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>`. Check `git config user.email` is `Isaac@4thstreetagency.com` before the first commit.
  - No push, PR, `scripts/install.sh`, app launch, `pkill` or `killall`. Never bind the real `agent.sock` path in a test or smoke run (the installed Island owns it).

- **Rail only displays (Isaac 2026-12-22: "build both with the menu bar change").** With the MacBook alone there is no top island, so the card cannot draw. There the prompt is a menu bar item; one click opens the rail's Agents card with the answer buttons, never the terminal (Jump does that).
  - The item for `agentPermission` already falls through `AppModel.activateActivity` to that card. The trap is the same session's own waiting items (`agent.<session>`, `agentPeek.<session>`): same hand symbol, right beside it, and a click on those jumps to the terminal. While a prompt of a session is pending, its own waiting items are left out of the menu bar row.
  - The rail's card gives a page 272 pt, so the prompt section needs its own narrow layout (`narrowPage`).
  - Y, S and N also answer from the rail's Agents card, only while the rail's panel is key (it becomes key on an explicit open or a click in the card, never on hover).
- **A prompt must be settled before it can be answered:** an answer (click or key) counts only once that prompt has been in front for 0.5 s, so a press meant for the previous prompt, or for what was under the pointer, never answers the next one.

## Review Focus

1. **A stale inbox line clears a fresh prompt.** The inbox is read once a second but the socket is instant, so the `PostToolUse` of the tool before can be read after the next prompt arrived. Only lines newer than the prompt clear it (both times keep fractions of a second, so a line in the same second still compares correctly), and `PostToolUse` only clears prompts for the same tool. Pinned by `anOlderLineNeverClearsANewerPrompt`, `sameSecondLinesCompareByTheirFraction` and `postToolUseClearsOnlyThatSessionsOlderPromptForTheSameTool` (Task 3), and `inboxTimesKeepFractionsOfASecond` (Task 4).
2. **Typing in the terminal while the card shows.** A `y` typed into the terminal must never reach Island. Keys answer only when the island window is key, which happens only after a click on the card or an explicitly opened panel. Pinned by `keysNeedTheIslandToHaveTheKeyboard` and `modifiedKeysNeverAnswer` (Task 3), and live check 8, which needs Isaac's hands.
3. **An install from before this version.** Existing installs lack `PostToolUse`; they must still read as connected, and the switch must not be on without its hook entry. Pinned by `anInstallFromBeforePostToolUseStillCountsAsConnected` (Task 4).
4. **A huge or multi line tool input.** A `Write` carries the whole file and a heredoc spans lines: the wire stays one short line and the card one line with the middle cut. Pinned by `aHugeInputStaysOneShortLine` and `aMultiLineCommandBecomesOneLine` (Task 1).
5. **Transcript lines written before the hook connected.** A `tool_result` from an earlier tool already in the file must not count as a terminal answer. Pinned by `onlyLinesAppendedAfterStartCount` (Task 2).

---

## Lanes

| Lane | Tasks | Depends on | Tier |
| --- | --- | --- | --- |
| A | T1, then T2, then T5 | none (T5 also T1, T2) | Opus high |
| B | T3 | T1 | Sonnet medium |
| C | T4 | none | Sonnet medium |
| D | T6, then T7 | T1 (T7 also T3, T4, T6) | Opus high |
| E | T8 | T7 | Opus high |
| F | T9 | T7 | Sonnet medium |
| Lead | T10 | all | |

Start T1 and T4 together. When T1 lands, start T2, T3 and T6. T5 waits for T2. T7 waits for T3, T4 and T6. T8 and T9 run together after T7. File lists are disjoint across tasks that run at the same time.

---

### Task 1: Wire protocol, summary and decision output

**Files:**
- Create: `Sources/IslandCore/Agents/PermissionProtocol.swift`
- Modify: `Sources/IslandCore/Support/IslandPaths.swift` (add `agentSocket`), `Sources/IslandCore/Agents/AgentHook.swift` (expose the app rule)
- Test: `Tests/IslandCoreTests/PermissionProtocolTests.swift`

**Interfaces:**
- Produces:
  - `IslandPaths.agentSocket(home: URL = ...) -> URL` (`support(home:)/agent.sock`).
  - `AgentHookCompactor.app(environment: [String: String]) -> String?`, the existing `__CFBundleIdentifier` then `TERM_PROGRAM` rule, now public; `line(fromHookInput:...)` calls it.
  - `public enum PermissionReply: String, Sendable { case allow, allowSession, deny, dismiss }`.
  - `public struct PermissionHookInput` (not Sendable): `session: String`, `cwd: String`, `transcriptPath: String?`, `tool: String`, `input: [String: Any]`, `suggestions: [[String: Any]]`; `static func parse(_ data: Data) -> PermissionHookInput?` (nil without `session_id` or `tool_name`; missing `tool_input` is `[:]`, missing suggestions `[]`).
  - `public struct PermissionWireRequest: Codable, Equatable, Sendable`: `id`, `session`, `cwd`, `tool`, `summary: String`, `app: String?`, `time: Date`, `canAllowSession: Bool`; `encodedLine() -> String?` (one line, `secondsSince1970`, sorted keys, no slash escaping, like `AgentHookLine.encoded`); `static func decode(_ data: Data) -> PermissionWireRequest?`; `static func make(from: PermissionHookInput, id: String, environment: [String: String], now: Date) -> PermissionWireRequest`.
  - `public enum PermissionSummary`: `static let maxLength = 600`; `static func line(tool: String, input: [String: Any]) -> String`; `static func toolLabel(_ tool: String) -> String` ("MCP" for `mcp__` tools, else the tool name).
  - `public enum PermissionDecision`: `static let denyMessage = "Denied from Island."`; `static func output(for reply: PermissionReply, input: PermissionHookInput) -> String?` (nil for `.dismiss`, and nil for `.allowSession` when `canAllowSession(input)` is false); `static func canAllowSession(_ input: PermissionHookInput) -> Bool`; `make(from:...)` sets the wire field from it.

Ruling recorded in a doc comment on `PermissionWireRequest`: the wire carries the one line `summary` computed in the hook instead of the raw tool input (a `Write` carries a whole file and Island only draws one line), and no transcript path (only the hook watches it).

Summary rules (doc comment on `line`): Bash is `command`; Edit and Write are `file_path`; `mcp__<server>__<tool>` is `"<server>: <tool>"`; anything else is the first string or number found under `file_path`, `notebook_path`, `path`, `url`, `pattern`, `query`, `prompt`, `description`, `command`, else under the alphabetically first key (Foundation's JSON objects keep no key order, so "first input value" needs a fixed rule), else `""`. Then runs of whitespace and newlines become one space, the ends are trimmed, and past `maxLength` the middle is cut: the first 299 characters, `…`, the last 300.

- [ ] **Step 1: Write the failing tests** in `PermissionProtocolTests` (`@Suite struct`, `now = Date(timeIntervalSince1970: 1_790_000_000)` as in `AgentHookTests`):
  - `parsesTheMeasuredFields`: stdin with `session_id`, `cwd`, `transcript_path`, `hook_event_name: "PermissionRequest"`, `tool_name: "Bash"`, `tool_input: {"command":"touch a.txt"}`, two `permission_suggestions` gives those values and `suggestions.count == 2`.
  - `rejectsInputWithoutSessionOrTool`: no `session_id`, no `tool_name`, and `"garbage"` all give nil.
  - `wireRequestRoundTrips`: `encodedLine()` has no `"\n"` and decodes back equal.
  - `makeCarriesSessionCwdToolAppAndTime`: environment `["__CFBundleIdentifier": "com.apple.Terminal"]` gives `app == "com.apple.Terminal"`, `summary == "touch a.txt"`, `time == now`, `id` as passed.
  - `appUsesTheInboxRule`: `["TERM_PROGRAM": "iTerm.app"]` gives `"com.googlecode.iterm2"`; `[:]` gives nil.
  - `summaryPerTool`: Bash command; Edit `file_path` `"/tmp/a.swift"`; `mcp__claude-in-chrome__navigate` gives `"claude-in-chrome: navigate"`; WebFetch `{"prompt":"x","url":"https://example.com"}` gives `"https://example.com"`; `{"zeta":"z","alpha":"a"}` gives `"a"`; `{}` gives `""`; `toolLabel("mcp__a__b") == "MCP"`, `toolLabel("Bash") == "Bash"`.
  - `aMultiLineCommandBecomesOneLine`: `"cat <<EOF > a.txt\nhello\n  world\nEOF"` gives `"cat <<EOF > a.txt hello world EOF"`.
  - `aHugeInputStaysOneShortLine`: Write with `file_path` and 2,000,000 characters of `content` gives `"/tmp/big.txt"`; a 5,000 character Bash command gives `count == 600`, prefix of its first 299 characters, suffix of its last 300, contains `"…"`; the encoded wire line of that request is under 1,000 bytes.
  - `allowDecision`, `denyDecision`, `dismissPrintsNothing`: decode the output with `JSONSerialization` and check `hookSpecificOutput.hookEventName == "PermissionRequest"`, `decision.behavior`, `decision.message == "Denied from Island."` only on deny, and `output(for: .dismiss, ...) == nil`.
  - `allowSessionReturnsOnlyTheSessionSuggestions`: suggestions `[{"type":"addRules","rules":[{"toolName":"Bash","ruleContent":"touch:*"}],"behavior":"allow","destination":"localSettings"}, {"type":"addDirectories","directories":["/tmp"],"destination":"session"}]` gives `updatedPermissions` equal (as `NSArray`) to both entries with `destination` `"session"` (the first rewritten from `localSettings`).
  - `allowSessionNeverSendsAModeChange`: suggestions `[{"type":"setMode","mode":"auto","destination":"session"}, {"type":"addDirectories","directories":["/tmp"],"destination":"localSettings"}]` gives only the `addDirectories` entry, rewritten to `session`.
  - `allowSessionIsUnavailableWithoutUsableSuggestions`: suggestions with only `setMode`, or none at all, give `canAllowSession == false` and no decision for `allowSession`.
  - `allowSessionDropsEverythingButAllowRulesAndDirectories`: suggestions `addRules` with `"behavior":"deny"`, `addRules` with `"behavior":"ask"`, `replaceRules`, `removeRules`, `removeDirectories` and one `addRules` with `"behavior":"allow"` give `updatedPermissions` holding only that last entry, rewritten to `session`; the same list without the allow entry gives `canAllowSession == false`.
  - `socketLivesBesideTheInbox`: `IslandPaths.agentSocket(home: URL(fileURLWithPath: "/Users/x"))` is `/Users/x/Library/Application Support/Island/agent.sock`; with a 32 character user name the path is under 104 UTF-8 bytes.
- [ ] **Step 2: Run** `heavy.sh swift test --filter PermissionProtocolTests`. Expected: build fails on the missing types.
- [ ] **Step 3: Implement** the Interfaces in `PermissionProtocol.swift`, `IslandPaths.agentSocket`, and `AgentHookCompactor.app(environment:)` (move the existing lookup; `terminalApps` stays private).
- [ ] **Step 4: Run** `heavy.sh swift test --filter "PermissionProtocolTests|AgentHookTests"`. Expected: all pass (the inbox tests prove the app rule did not change).
- [ ] **Step 5: Commit** `feat(agents): permission prompt wire format and decisions` with the four paths.

### Task 2: Transcript tail and the hook's wait

**Files:**
- Create: `Sources/IslandCore/Agents/PermissionHookWait.swift`
- Test: `Tests/IslandCoreTests/PermissionHookWaitTests.swift`

**Interfaces:**
- Consumes: `PermissionReply`, `PermissionHookInput`, `PermissionDecision.output(for:input:)` (Task 1).
- Produces:
  - `public final class TranscriptTail`: `init(path: String?)` records the file's size now; an unreadable or missing file (or nil path) makes the tail inert for good. `func sawToolResult() -> Bool` reads only bytes appended since the last call, counts only complete lines, and is true when one of them `isToolResult`. A file that shrank restarts at its new end (never at 0, so old `tool_result` lines are never replayed as an answer) and drops any buffered partial line. `static func isToolResult(_ line: Data) -> Bool`: a JSON object whose `message.content` is an array holding an object with `type == "tool_result"`.
  - `public struct PermissionHookWait`: `static let giveUpAfter: TimeInterval = 590`; `init(start: Date, input: PermissionHookInput)`; `enum Event { case reply(String), closed, transcriptAnswered, parentGone, tick(Date) }`; `enum End: String { case island, terminal, timeout, gone }`; `struct Outcome: Equatable { var output: String?; var end: End; var reply: PermissionReply? }`; `func handle(_ event: Event) -> Outcome?` (nil keeps waiting).
  - Rules: `reply` with `allow`, `allowSession` or `deny` (whitespace trimmed) prints the decision, end `.island`, but only when `PermissionDecision.output` is non-nil: an `allowSession` with no output (`canAllowSession` false) is silent `.gone`, reply nil, exactly like an unknown line (Global Constraints, Allow for this session); `dismiss` and `transcriptAnswered` are silent `.terminal`; an unknown line, `closed` and `parentGone` are silent `.gone`; `tick` at or past `start + 590` is silent `.timeout`, before it nil.
  - Doc comment carries the known limit from Global Constraints (a slow command answered Yes in the terminal keeps the hook waiting until the tool finishes).

- [ ] **Step 1: Write the failing tests:**
  - `onlyLinesAppendedAfterStartCount`: a temp transcript already holding a `tool_result` line; `TranscriptTail(path:)` then `sawToolResult() == false`; append an assistant `tool_use` line, still false; append `{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_1","content":"The user doesn't want to proceed with this tool use.","is_error":true}]}}` plus newline, true.
  - `aPartialLineWaitsForItsNewline`: append the tool_result line without its newline, false; append `"\n"`, true.
  - `anUnreadableTranscriptNeverAnswers`: nil path is false; a path that does not exist yet, then is created holding a tool_result line, stays false.
  - `aShrunkTranscriptRestartsAtItsNewEnd`: a tail started on a file with three lines; rewrite the file to a shorter one that holds a `tool_result` line; `sawToolResult() == false`; append a new `tool_result` line, true.
  - `isToolResultReadsTheMessageContent`: a user line with `"content":"hello"` is false; garbage is false.
  - `allowPrintsTheDecision`: `.reply("allow\n")` gives `end == .island`, `reply == .allow`, non-nil output equal to `PermissionDecision.output(for: .allow, input:)`.
  - `denyAndAllowSessionPrint`: same for `deny`, and for `allowSession` with an input holding one `addDirectories` suggestion.
  - `allowSessionWithoutUsableSuggestionsIsSilent`: input with no suggestions, `.reply("allowSession")` gives output nil, end `.gone`, reply nil.
  - `aClosedConnectionIsSilent`, `anUnknownLineIsSilent`, `parentGoneIsSilent`: output nil, end `.gone`.
  - `dismissAndTheTranscriptCountAsTerminal`: output nil, end `.terminal`.
  - `givesUpSilentlyAt590Seconds`: `tick(start + 589.9)` is nil; `tick(start + 590)` is output nil, end `.timeout`.
- [ ] **Step 2: Run** `heavy.sh swift test --filter PermissionHookWaitTests`. Expected: build fails.
- [ ] **Step 3: Implement** the Interfaces. The tail reads with `FileHandle` from its offset, as `AgentInboxReader.readNew` does.
- [ ] **Step 4: Run** `heavy.sh swift test --filter PermissionHookWaitTests`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(agents): permission hook wait and transcript tail`.

### Task 3: Pending queue, card activity and keys

**Files:**
- Create: `Sources/IslandCore/Agents/PermissionQueue.swift`
- Modify: `Sources/IslandCore/State/EdgeChips.swift` (`menuBar` gains `covered`)
- Test: `Tests/IslandCoreTests/PermissionQueueTests.swift` (the menu bar tests too)

**Interfaces:**
- Consumes: `PermissionWireRequest`, `PermissionReply`, `PermissionSummary.toolLabel` (Task 1); `AgentHookLine`, `AgentSession`, `AgentTitle`, `LiveActivity`, `ActivityArbiter` (existing).
- Produces:
  - `public struct PendingPermission: Identifiable, Equatable, Sendable`: `id`, `session`, `cwd`, `tool`, `summary`, `app: String?`, `time: Date`, `canAllowSession: Bool`; `init(request: PermissionWireRequest)` (copies every field, `canAllowSession` included) and a memberwise init. Every later task reads `pending.canAllowSession`; there is no `pending.request`.
  - `public struct PermissionQueue: Equatable, Sendable`: `private(set) var items: [PendingPermission]` oldest first by `time` (ties keep arrival order); `var front: PendingPermission?`; `var counter: String?` (`"1 of \(items.count)"` when more than one, else nil); `mutating func add(_:) -> Bool` (false and unchanged for a known id); `mutating func answer(_ id: String) -> PendingPermission?` (removes and returns it; nil when already gone, so the first answer wins); `mutating func remove(id: String) -> PendingPermission?`; `mutating func removeSession(_ session: String) -> [PendingPermission]`; `mutating func apply(_ line: AgentHookLine) -> [PendingPermission]` (what it cleared); `static let clearingEvents: Set<String> = ["PostToolUse", "UserPromptSubmit", "Stop", "SessionEnd"]`.
  - Clearing rule (doc comment, citing Review Focus 1): a line clears a prompt of its session only when `line.time > prompt.time`, strictly; `PostToolUse` only when `line.tool == prompt.tool`; the other three clear every older prompt of the session. Both times come from `Date()` in a hook process and keep their fraction of a second through JSON (`secondsSince1970` encodes a Double, checked 2026-12-21: `1790000000.123456` round trips), so a line in the same second as the prompt still compares correctly. An exact tie does not clear: the safe side, since a card left up never answers anything and the hook's transcript watch still ends it.
  - `public enum PermissionCard`: `static let activityID = "agentPermission"`, `static let priority = 92`; `static func activity(for queue: PermissionQueue) -> LiveActivity?` (nil when empty; else kind `.agentWaiting`, presentation `.card`, `startedAt` the front's time, `title` its tool label, `subtitle` its summary, symbol `hand.raised.fill`, tint `#FF5FA2`); `static func title(for: PendingPermission, sessions: [AgentSession]) -> String` (the session's title as the Agents card shows it, else `AgentTitle.project(fromCWD:)`).
  - `PermissionQueue.coveredActivityIDs: Set<String>`: `"agent.<session>"` and `"agentPeek.<session>"` for every pending prompt's session.
  - `PermissionCard.settle: TimeInterval = 0.5`; `static func mayAnswer(frontSince: Date, now: Date) -> Bool` (true from `settle` on).
  - `EdgeChips.menuBar(primary:ranked:nativeIsland:covered:max:)` gains `covered: Set<String> = []`: activities with those ids are left out of the row (from `ranked`, and a covered `primary` counts as nil). Comment cites Isaac 2026-12-22.
  - `public enum PermissionKeys`: `static func reply(for characters: String?, commandOptionOrControl: Bool, islandHasKeyboard: Bool, cardInFront: Bool, canAllowSession: Bool) -> PermissionReply?` (`y` allow, `s` allowSession only when `canAllowSession`, `n` deny, case insensitive; nil otherwise).
  - Priority 92 ruling in a comment: the spec asks for a waiting agent's priority; 92 keeps the card above that session's own waiting pill (90) and its "needs you" peek (91) so they never cover it, and below the tray drop (95) and the HUD (100).

- [ ] **Step 1: Write the failing tests:**
  - `oldestFirstEvenWhenTheyArriveOutOfOrder`: add t2 then t1, `items.map(\.id) == ["t1", "t2"]`, `counter == "1 of 2"`.
  - `counterShowsOnlyWithMoreThanOne`: one item gives nil.
  - `addingTheSameIDTwiceKeepsOne`.
  - `answeringTwiceAnswersOnce`: first `answer("a")` returns it, second returns nil; `remove(id:)` of a gone id is nil.
  - `removingAnUnknownIDChangesNothing`: `remove(id: "b")` on a queue holding `a` returns nil and leaves the queue equal to before. (A remove can never come before its add: Task 6 delivers each connection's callbacks to main in order, and Task 7 drops callbacks from a stopped server.)
  - `pendingCarriesCanAllowSession`: `PendingPermission(request:)` from a wire request with `canAllowSession: false` has it false, and true for true.
  - `sameSecondLinesCompareByTheirFraction`: prompt at `1_790_000_000.4`; a `Stop` line at `1_790_000_000.2` clears nothing, one at `1_790_000_000.6` clears it, one at exactly `1_790_000_000.4` clears nothing.
  - `twoSessionsAskingAtOnce`: `removeSession("s1")` leaves only s2's prompt.
  - `oneSessionAskingTwiceInARow`: Bash at t1 and Bash at t3 for s1; a `PostToolUse` Bash line at t2 clears only the first.
  - `postToolUseClearsOnlyThatSessionsOlderPromptForTheSameTool`: an Edit prompt survives a newer Bash `PostToolUse`.
  - `promptSubmitStopAndSessionEndClearEveryOlderPromptOfTheSession`.
  - `anOlderLineNeverClearsANewerPrompt`: a `Stop` line at t1 leaves a prompt at t2.
  - `otherSessionsAndOtherEventsAreUntouched`: `Notification` and `PreToolUse` lines clear nothing; another session's `Stop` clears nothing.
  - `cardActivityFollowsTheFront`: empty queue gives nil; one prompt gives id `agentPermission`, kind `.agentWaiting`, presentation `.card`, priority 92, subtitle the summary.
  - `cardWinsOverTheSessionsOwnAlertsButNotTheHUD`: an `ActivityArbiter` holding the card plus a later `.agentWaiting` compact (90) and a later 4 s peek (91) has the card as `primary`; add a `.hud` activity and the HUD wins.
  - `cardTitleUsesTheSessionTitle`: a matching `AgentSession` titled `"Island (main)"` gives that; none gives `"Island"` for cwd `/Users/x/Projects/Island`.
  - `keysMapYSN`: with `canAllowSession: true`, `"y"`, `"Y"`, `"s"`, `"n"` map; `"x"` and nil give nil.
  - `sNeedsAnAllowableSession`: `"s"` with `canAllowSession: false` gives nil; `"y"` and `"n"` still map.
  - `modifiedKeysNeverAnswer`: `commandOptionOrControl: true` gives nil.
  - `keysNeedTheIslandToHaveTheKeyboard`: `islandHasKeyboard: false` or `cardInFront: false` gives nil.
  - `thePromptStandsForItsSessionInTheMenuBar`: ranked holds the card activity for s1, `agent.s1`, `agentPeek.s1` and `agent.s2`; `EdgeChips.menuBar(..., covered: queue.coveredActivityIDs)` ids hold `agentPermission` and `agent.s2` and neither s1 item; with an empty queue and no card, `agent.s1` is back.
  - `thePromptsMenuBarItemOpensTheAgentsCard`: its chip's `tool?.tab == .agents`.
  - `aPromptMustSettleBeforeItCanBeAnswered`: `mayAnswer` is false at 0 and 0.49 s after `frontSince`, true at 0.5 s.
- [ ] **Step 2: Run** `heavy.sh swift test --filter PermissionQueueTests`. Expected: build fails.
- [ ] **Step 3: Implement** the Interfaces.
- [ ] **Step 4: Run** `heavy.sh swift test --filter PermissionQueueTests`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(agents): pending permission queue, card activity and keys`.

### Task 4: Installers

**Files:**
- Modify: `Sources/IslandCore/Agents/ClaudeHookInstaller.swift`
- Create: `Sources/IslandCore/Agents/ClaudePermissionHook.swift`
- Test: `Tests/IslandCoreTests/ClaudeHookInstallerTests.swift` (add tests), `Tests/IslandCoreTests/ClaudePermissionHookTests.swift`, `Tests/IslandCoreTests/AgentHookTests.swift` and `Tests/IslandCoreTests/AgentSessionStoreTests.swift` (add one test each; no source change there)

What adding `PostToolUse` does to existing code, read 2026-12-21 and pinned below: `AgentHookCompactor.line` keeps `tool_name` for every event, so a `PostToolUse` line carries its tool (the clearing rule needs it); `AgentSessionStore.apply` hits `default: return` for it, so it creates no session and changes no state (a session waiting after a terminal Yes still waits until its next `PreToolUse` or `Stop`, as today); `AgentsFeature.scan` passes every Claude line to the store, so nothing else sees it until Task 7 adds `prompts.apply`. The only cost is one more `Island --hook` run per tool call.

**Interfaces:**
- Produces:
  - `ClaudeHookInstaller.events` gains `"PostToolUse"` (appended). `isInstalled` checks `requiredEvents`, the six events from before, so an older install still reads as connected; comment: PostToolUse joined 2026-12-21 so Island can clear a prompt answered in the terminal, and connecting again or turning on the permission switch adds it.
  - `ClaudeHookInstaller.removing(from:marker:)`: today's `removing` body with the marker as a parameter; `removing(from:)` calls it with `marker`.
  - `public enum ClaudePermissionHook`: `marker = "# island-agent-permission"`, `event = "PermissionRequest"`, `timeout = 600`; `command(executable:)` via `HookFile.command(executable:argument: "--permission", marker:)`; `isInstalled(_:) -> Bool`; `installing(into:command:) throws -> [String: Any]` (removes its own entry first, appends one group `["hooks": [["type": "command", "command": command, "timeout": 600]]]`, throws `HookFile.Error.unreadableSettings` through `HookFile.hooks` and `HookFile.entries`); `removing(from:) -> [String: Any]` (`ClaudeHookInstaller.removing(from:marker:)` with its marker); `installingIfReadable(into:command:) -> [String: Any]` (the install, or the settings unchanged when the `PermissionRequest` value cannot be read, so connecting Claude Code never fails because of a hand edited `PermissionRequest` entry; the switch then reads off and turning it on reports the error).

- [ ] **Step 1: Write the failing tests:**
  - In `ClaudeHookInstallerTests`: `postToolUseIsInstalled` (after `installing`, `groups(result, "PostToolUse")` holds the command); `anInstallFromBeforePostToolUseStillCountsAsConnected` (install, then delete the `PostToolUse` key, `isInstalled` is still true).
  - In `AgentHookTests`: `postToolUseKeepsItsTool` (stdin `{"session_id":"abc","cwd":"/tmp","hook_event_name":"PostToolUse","tool_name":"Bash"}` compacts to `event == "PostToolUse"`, `tool == "Bash"`); `inboxTimesKeepFractionsOfASecond` (an `AgentHookLine` at `1_790_000_000.123456` encodes and decodes to the same `time`).
  - In `AgentSessionStoreTests`: `postToolUseLeavesSessionsAlone` (a waiting session stays `.waiting` with the same `updatedAt` after a newer `PostToolUse` line; a `PostToolUse` for an unknown session creates none).
  - In `ClaudePermissionHookTests`: `connectSurvivesAnUnreadablePermissionRequest` (`installingIfReadable` on `["hooks": ["PermissionRequest": "hand edited"]]` returns it unchanged and does not throw).
  - In `ClaudePermissionHookTests`: `commandIsGuardedAndTagged` equals `[ -x '/Applications/Island.app/Contents/MacOS/Island' ] && '/Applications/Island.app/Contents/MacOS/Island' --permission || true # island-agent-permission`; `installAddsOneEntryWithATenMinuteTimeout` (into the `notchView` style fixture: one new `PermissionRequest` group, inner `timeout == 600`, `type == "command"`, everything else kept, `isInstalled` true); `installingTwiceDoesNotDuplicate`; `removingRestoresTheOriginalExactly` (`NSDictionary` equality as the inbox test does); `inboxRemovalLeavesThePermissionHookAlone` (install both, `ClaudeHookInstaller.removing` keeps `ClaudePermissionHook.isInstalled` true); `permissionRemovalLeavesTheInboxHooksAlone`; `installRefusesAPermissionRequestValueItCannotRead` (`"PermissionRequest": "hand edited"` throws `.unreadableSettings`).
- [ ] **Step 2: Run** `heavy.sh swift test --filter "ClaudeHookInstallerTests|ClaudePermissionHookTests|AgentHookTests|AgentSessionStoreTests"`. Expected: build fails on the missing members (the two pinning tests in `AgentHookTests` and `AgentSessionStoreTests` may already pass; they pin today's behavior).
- [ ] **Step 3: Implement** the Interfaces.
- [ ] **Step 4: Run** the same filter. Expected: all pass, the existing installer, hook and store tests included.
- [ ] **Step 5: Commit** `feat(agents): PostToolUse hook and the tagged permission hook entry`.

### Task 5: `Island --permission`

**Files:**
- Create: `Sources/Island/Features/Agents/PermissionHookEntry.swift`
- Modify: `Sources/Island/main.swift` (dispatch first, before `--hook-cursor`)

**Interfaces:**
- Consumes: Task 1 (`PermissionHookInput.parse`, `PermissionWireRequest.make`, `IslandPaths.agentSocket`), Task 2 (`TranscriptTail`, `PermissionHookWait`).
- Produces: `enum PermissionHookEntry { static func run(arguments: [String]) }`; `main.swift` runs it then `exit(0)` when `CommandLine.arguments.contains("--permission")`.

Behavior: `signal(SIGPIPE, SIG_IGN)` first. Read all stdin, parse (nil: return). Socket path from `--socket <path>` or `IslandPaths.agentSocket().path`. Create the `TranscriptTail` and the wait, note `getppid()`, then connect (`AF_UNIX`, `SO_NOSIGPIPE`; a path of 104 bytes or more, or any failure: return with no output). Write the request line plus `"\n"` (blocking), then set the socket `O_NONBLOCK`; a failed write returns silently. Loop: `poll` the socket for `POLLIN` with 500 ms. Whenever `revents` is non-zero (`POLLIN`, `POLLHUP` and `POLLERR` can arrive together when the server writes its reply and closes at once), first drain: `read` in a loop until it returns `-1` with `EAGAIN`, `0` (EOF) or an error, appending to a buffer. Then, in this order: a complete line in the buffer is `.reply(line)`, even if EOF or a hangup came with it; otherwise EOF, an error, `POLLHUP` or `POLLERR` is `.closed` (a partial line with no newline counts as closed). Only then feed `.transcriptAnswered` when `tail.sawToolResult()`, `.parentGone` when `getppid()` changed, and `.tick(Date())`. On the first outcome: close the socket, print `output` when non-nil (then `fflush(stdout)`), log one line, return. The log line, exactly as it must compile and stay readable:
(`notice`, not `info`: info lines are not kept, so `log show` would miss them) `log.notice("\(tool, privacy: .public) \(outcome.reply?.rawValue ?? "none", privacy: .public) \(outcome.end.rawValue, privacy: .public)")`. Doc comment: the terminal prompt is already showing while this waits (measured 2026-12-21), so waiting costs nothing; Island being gone means exit 0 with no output, so the terminal behaves as before.

- [ ] **Step 1: Implement** the entry and the dispatch.
- [ ] **Step 2: Build** with `heavy.sh swift build`. Expected: clean.
- [ ] **Step 3: Smoke, no Island.** With `INPUT='{"session_id":"smoke","cwd":"/tmp","transcript_path":"/tmp/isl-smoke.jsonl","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"touch smoke.txt"},"permission_suggestions":[]}'` and `: > /tmp/isl-smoke.jsonl`, run `time (printf '%s' "$INPUT" | .build/debug/Island --permission --socket /tmp/isl-none.sock); echo "exit $?"`. Expected: no output, `exit 0`, real under 1 s.
- [ ] **Step 4: Smoke, each reply.** Fake server (replace `REPLY` with `allow`, `allowSession`, `deny`, `dismiss`, `close`):
  `python3 -c 'import socket,os,sys;p,r=sys.argv[1:3];os.path.exists(p) and os.unlink(p);s=socket.socket(socket.AF_UNIX);s.bind(p);s.listen(1);c,_=s.accept();print(c.makefile().readline().strip(),file=sys.stderr);r!="close" and c.sendall((r+"\n").encode());c.close()' /tmp/isl-smoke.sock REPLY & sleep 0.5; printf '%s' "$INPUT" | .build/debug/Island --permission --socket /tmp/isl-smoke.sock; echo "exit $?"`.
  For the `allowSession` run use `INPUT` with `"permission_suggestions":[{"type":"addDirectories","directories":["/tmp"],"destination":"localSettings"}]`. Expected: stderr shows one JSON line with `"session":"smoke"`, `"tool":"Bash"`, `"summary":"touch smoke.txt"`; stdout is the allow JSON for `allow`, allow plus the session-scoped `updatedPermissions` for `allowSession` (the smoke input carries one `addDirectories` suggestion), the deny JSON with `"Denied from Island."` for `deny`, and nothing for `dismiss` and `close`; `exit 0` every time. This fake server writes its reply and closes in the same instant, so every run above is also the "reply then immediate close" case: the reply must win over the hangup. One more run with the server sending `allow` with no newline and closing (change `(r+"\n")` to `r`): no output, `exit 0`. And one `allowSession` run with the plain `INPUT` (no suggestions): no output, `exit 0`.
- [ ] **Step 5: Smoke, terminal answered.** A fake server that accepts and then sleeps 30 s without replying; after starting the hook, wait 1 s and append the tool_result line from Task 2 plus a newline to `/tmp/isl-smoke.jsonl`. Expected: the hook exits within about 1 s of the append, no output, `exit 0`. Clean up `/tmp/isl-*`.
- [ ] **Step 5b: Log check.** `/usr/bin/log show --last 5m --predicate 'subsystem == "com.4thstreet.island" AND category == "permission"'` shows lines such as `Bash allow island`, `Bash none gone` and `Bash none terminal` in clear text, with no `<private>`.
- [ ] **Step 6: Commit** `feat(agents): Island --permission hook entry`.

### Task 6: Socket server

**Files:**
- Create: `Sources/Island/Features/Agents/PermissionServer.swift`

**Interfaces:**
- Consumes: `PermissionWireRequest`, `PermissionReply` (Task 1).
- Produces: `final class PermissionServer: @unchecked Sendable` (all state on one private serial queue): `init(path: String, onRequest: @escaping @MainActor (PermissionWireRequest) -> Void, onClose: @escaping @MainActor (String) -> Void)`; `func start() -> Bool`; `func stop()`; `func send(_ reply: PermissionReply, to id: String)`.
- Callback ordering (doc comment): every callback reaches main through `DispatchQueue.main.async`, issued from the server's one serial queue, so for one connection `onRequest` always runs before its `onClose` (the main queue is FIFO and the serial queue issues them in order). Never `DispatchQueue.main.sync`, never a second queue. Each hop captures the server's `generation` (bumped by `stop()` and by every `start()`) and runs only when it still matches and the server is running, so a callback queued before `stop()` is dropped.

Behavior: `start` refuses a path of 104 bytes or more, creates the folder, `unlink`s any stale socket file (a hook waiting on an old Island already saw its connection close), binds, `chmod 0600`, listens (backlog 16), and accepts from a `DispatchSourceRead`. Each accepted connection: `getpeereid`, close at once unless the uid is `getuid()` (log "rejected a connection from another user", no details); non blocking, `SO_NOSIGPIPE`; buffer up to 64 KiB until a newline, else close; decode the request (undecodable or a known id: close); hop to main for `onRequest`. Later bytes are ignored; a 0 byte read or error closes it and hops to main for `onClose(id)`. `send` writes `"\(reply.rawValue)\n"`, closes, and does not call `onClose`; an unknown id (already closed) does nothing. `stop` closes every connection without `onClose` (each hook sees the close and exits silently), closes the listener and unlinks the path. Log a failed start once, without the path: `log.error("permission server did not start, errno \(code, privacy: .public)")` with `code` an `Int32`; the rejected peer line is a fixed string.

- [ ] **Step 1: Implement** the server.
- [ ] **Step 2: Build** with `heavy.sh swift build`. Expected: clean. (It is exercised end to end by Task 7's smoke and the live checks.)
- [ ] **Step 3: Commit** `feat(agents): permission socket server`.

### Task 7: PermissionPrompts and the Agents feature

**Files:**
- Create: `Sources/Island/Features/Agents/PermissionPrompts.swift`
- Modify: `Sources/Island/Features/Agents/AgentsFeature.swift`, `Sources/Island/App/AppDelegate.swift` (`applicationWillTerminate` calls `model.agents.prompts.stop()`)

**Interfaces:**
- Consumes: Tasks 1, 3, 4, 6.
- Produces:
  - `@MainActor final class PermissionPrompts: ObservableObject`: `@Published private(set) var queue = PermissionQueue()`; `init(hub: ActivityHub)`; `var isRunning: Bool`; `func start()` (idempotent; builds a `PermissionServer` at `IslandPaths.agentSocket().path`); `func stop()` (server stop, queue emptied, card removed); `func answer(_ reply: PermissionReply)` (the front); a private `frontSince: Date`, set whenever the front's id changes, and both `answer` calls do nothing unless the id is the front and `PermissionCard.mayAnswer(frontSince:now:)` is true; `func answer(id: String, _ reply: PermissionReply)` (ignores `.dismiss`, and ignores `.allowSession` when that prompt's `canAllowSession` is false; `queue.answer(id)` first, then `server.send`; a second answer does nothing); `func apply(_ line: AgentHookLine)` (`queue.apply`, then `send(.dismiss, to:)` for each cleared one); `var onEmptied: (() -> Void)?` (called when the queue goes from some to none); `func showDemo()` (adds a sample `PendingPermission` with id `demo.permission`, tool `Bash`, summary `touch island-demo.txt`, cwd `/tmp/island-demo`, `canAllowSession: true` so all four buttons draw, no connection; answering it only removes it).
  - Server callbacks: `onRequest` adds to the queue, `onClose` removes by id. Each `start()` builds a new server; `stop()` stops it and sets it to nil, so a late callback from an old server finds its generation stale (Task 6) and is dropped. Doc comment carries the known limit from Global Constraints.
  - Publishing: after every change, `PermissionCard.activity(for: queue)` upserts, or nil removes `PermissionCard.activityID`.
  - `AgentsFeature`: `let prompts: PermissionPrompts` (built in `init` with the hub); `@Published private(set) var permissionHookInstalled = false` set in `refreshHookState` from `ClaudePermissionHook.isInstalled`; `private func syncPrompts()` starts the prompts when `running && Prefs.bool(.claudeEnabled) && permissionHookInstalled`, else stops them (it follows the permission entry alone, so a hand edit that removes the inbox hooks but keeps the permission entry still serves prompts), called at the end of `syncWithPrefs` (both branches) and of `refreshHookState`; in `scan`, each applied Claude line also goes to `prompts.apply(line)`; `connectClaude` also installs the permission hook (on by default once connected, Isaac 2026-12-21) in the same single write, through `ClaudePermissionHook.installingIfReadable` so an unreadable `PermissionRequest` value never makes connecting fail; `disconnectClaude` also removes it; `func setAnswersPrompts(_ on: Bool)` (on: reinstall the inbox hooks, which adds `PostToolUse` to an older install, plus the permission hook with the throwing `installing`, one write; off: remove only the permission hook). Every one of these goes through the existing private `changeSettings`, which calls `ClaudeHookInstaller.update` (`HookFile.update`): backup `settings.json.island-backup-<stamp>` before writing, nothing written when the file or a value cannot be read, `lastError` "Couldn't update ~/.claude/settings.json. Nothing was changed." and `refreshHookState()` either way. No other path writes the file; `func focus(sessionID: String, app: String?) -> Bool` (the session's owning app as `focus(_:)` finds it, else the running app with bundle id `app`); `func cardTitle(for: PendingPermission) -> String` (`PermissionCard.title(for:sessions:)`).
  - Ruling in a comment on `setAnswersPrompts`: the switch is the hook entry in `settings.json`, not a preference, so the file never disagrees with the switch; Island never writes the file without a click.

- [ ] **Step 1: Implement** `PermissionPrompts` and the `AgentsFeature` and `AppDelegate` changes.
- [ ] **Step 2: Run** `heavy.sh swift build` and `heavy.sh swift test`. Expected: clean build, every test passes.
- [ ] **Step 3: Smoke without installing.** Not done here: an end to end run needs the app owning the real socket, which only the lead's install does (Task 10, live checks).
- [ ] **Step 4: Commit** `feat(agents): serve permission prompts from the Agents feature`.

### Task 8: The card, the Agents page and the keys

**Files:**
- Create: `Sources/Island/Features/Agents/PermissionCardView.swift`
- Modify: `Sources/Island/Settings/MenuBarActivitiesController.swift` (passes `covered: model.agents.prompts.queue.coveredActivityIDs`), `Sources/Island/Window/EdgeRailController.swift` (Y, S, N in the Agents card; closing when the last prompt is answered), `Sources/Island/Views/IslandContent.swift` (`.captureCard` case dispatches on `PermissionCard.activityID`), `Sources/Island/Features/Agents/AgentsViews.swift` (prompt section at the top of `AgentsPage`), `Sources/Island/Window/IslandWindowController.swift` (keys, click to take the keyboard, give it back), `Sources/Island/Window/IslandWindowManager.swift` (wire `prompts.onEmptied`), `Sources/Island/App/DebugRouter.swift` (`demo=permission` calls `agents.prompts.showDemo()`)

**Interfaces:**
- Consumes: Task 3 (`PermissionCard`, `PermissionKeys`), Task 7 (`AgentsFeature.prompts`, `focus(sessionID:app:)`, `cardTitle(for:)`).
- Produces:
  - `struct PermissionCardView: View` (`@ObservedObject var prompts: PermissionPrompts`, `let agents: AgentsFeature`) drawing `PermissionCardBody` for `prompts.queue.front`.
  - `struct PermissionCardBody: View` (`pending: PendingPermission`, `title: String`, `counter: String?`, `onReply: (PermissionReply) -> Void`, `onJump: () -> Void`): the session title, the tool label, the summary on one line with `.truncationMode(.middle)` (hidden when empty), the counter, and the buttons "Allow", "Allow for this session" (only when `pending.canAllowSession`), "Deny", "Jump" in the island's existing type and button styles (`CaptureCardBody` and `IslandButtonStyle` for reference), pink accent `Color.islandPink`. It fits the `.captureCard` size (`IslandMetrics`: width `max(360, notchWidth + 120)`, height 124, 14 pt padding, so 332 pt for the button row at the narrowest).
  - Layout ruling: one row of buttons inside `ViewThatFits(in: .horizontal)`. First choice, four text buttons. Fallback, "Allow", "Allow for this session" and "Deny" as text and Jump as an icon button (`arrow.up.forward.app`) whose `.help` and `.accessibilityLabel` are "Jump". Estimated at the island's 11 to 12 pt type, the four labels need about 320 to 340 pt, right at the 332 pt limit, so the fallback is expected on the narrowest card. Never two rows (the 124 pt card has no room) and never a clipped label. Everything else in the layout is the builder's call (spec "Left to the builder").
  - `IslandWindowController`: `private var permissionCardInFront: Bool` (this scene's primary is `PermissionCard.activityID` and not expanded, or the panel is open here on the Agents tab with a prompt pending); in the key monitor, before the expanded guard, `PermissionKeys.reply(for:commandOptionOrControl:islandHasKeyboard: panel.isKeyWindow, cardInFront:, canAllowSession: prompts.queue.front?.canAllowSession ?? false)` answers the front through `prompts.answer(_:)` and swallows the key; the click monitor also makes the panel key for a click on the card (never on hover or on the card appearing, Review Focus 2); `func releaseKeyboardIfCollapsed()` orders the panel out and back in when it is key and not expanded, as `expandedChanged(false, ...)` does.
  - `IslandWindowManager` sets `model.agents.prompts.onEmptied` to call `releaseKeyboardIfCollapsed()` on every controller.
  - `AgentsPage`: when prompts are pending, a `PermissionCardBody` for the front sits above the session list (a nested view observing `agents.prompts`), so the panel and a rail's Agents card can answer too.
  - Narrow layout (`@Environment(\.narrowPage)`, 272 pt): title and tool, the summary on up to three lines (middle truncation, monospaced as elsewhere if the card uses it), then two rows of buttons: "Allow" and "Deny" sharing the first row, "Allow for this session" (when offered) and "Jump" on the second. No clipped label. The whole section stays visible above the session list without scrolling.
  - `EdgeRailController`: in its key monitor, after the Escape check and before the Tray guard, when `phase == .card(.agents)` and `panel.isKeyWindow`, `PermissionKeys.reply(...)` with `cardInFront: true` answers the front and swallows the key, with the same modifier rule as the island. `prompts.onEmptied` also collapses every rail whose Agents card is open and whose panel is key, so the keyboard goes back to the app in front; a rail opened by hover and never clicked stays as it is. The menu bar items refresh when the queue changes (the card's upsert or removal already refreshes the hub; confirm it also runs when only a second session's prompt is added, else call `refresh`).
  - Clicking the prompt's menu bar item when the rail's Agents card already shows closes it, as for every item (`MenuBarClick.closeRail`). `AppModel.activateActivity` must keep returning false for `agentPermission` (add a comment there, Isaac 2026-12-22).

- [ ] **Step 1: Implement** the views, the dispatch, the key and click handling, the wiring and the debug route.
- [ ] **Step 2: Run** `heavy.sh swift build`. Expected: clean.
- [ ] **Step 3: Copy check.** `grep -n "Allow for this session\|\"Allow\"\|\"Deny\"\|\"Jump\"" Sources/Island/Features/Agents/PermissionCardView.swift` shows the four labels; `LC_ALL=C grep -n $'\xe2\x80\x94\\|\xe2\x80\x93' Sources/Island/Features/Agents/*.swift Sources/IslandCore/Agents/Permission*.swift Sources/IslandCore/Agents/ClaudePermissionHook.swift Sources/Island/Window/IslandWindowController.swift` prints nothing (macOS grep has no `-P`).
- [ ] **Step 4: Commit** `feat(agents): permission card, Agents page section and Y, S, N keys`.

### Task 9: Settings switch

**Files:**
- Modify: `Sources/Island/Settings/SettingsPages.swift` (`AgentsSettings`, Claude Code group)

**Interfaces:**
- Consumes: Task 7 (`agents.hookInstalled`, `agents.permissionHookInstalled`, `agents.setAnswersPrompts(_:)`).
- Produces: under the Connect or Disconnect row, shown while `agents.hookInstalled || agents.permissionHookInstalled` (so the switch stays visible, and can turn the entry off, even if the inbox hooks were removed by hand), a `ToggleRow(title: "Answer permission prompts in Island", caption: "When a Claude Code session asks for permission, answer it from the island. The terminal prompt still works.", isOn: Binding(get: { agents.permissionHookInstalled }, set: { agents.setAnswersPrompts($0) }))`. No new `PrefKey` (the switch is the hook entry), so `SettingsPagesTests` stays as is.

- [ ] **Step 1: Implement** the row.
- [ ] **Step 2: Run** `heavy.sh swift build` and `heavy.sh swift test --filter SettingsPagesTests`. Expected: clean, all pass.
- [ ] **Step 3: Render check.** `.build/debug/Island --render-settings /private/tmp/claude-501/s/528946431498/scratchpad/agent-approve-settings` and open the Agents page PNG. Expected: the switch and caption sit under the Claude Code connect row when connected (on this Mac the render reads the real `settings.json`; if Claude Code is not connected there, say so instead of claiming the row was seen).
- [ ] **Step 4: Commit** `feat(settings): Answer permission prompts in Island`.

### Task 10: CHANGELOG, full gate and live checks (lead)

**Files:**
- Modify: `CHANGELOG.md` (under `## Unreleased`; add that heading above `## 0.10.16 (2026-12-22)` if no task has yet, as commit 66483e4 did)

- [ ] **Step 1: CHANGELOG line**, no dashes:

```
- Answer Claude Code permission prompts from the island. When a session asks to run a command or change a file, a
  card shows the project, the tool and what it wants to do, with Allow, Deny and Jump, plus Allow for this session
  when Claude Code offers one. Click the card, then press Y, S or N to answer from the keyboard. The terminal prompt still works, and whichever you answer
  first wins. On a screen with only the edge rail, click the hand in the menu bar to open the same buttons. It is on when you connect Claude Code; if you connected before this version, turn on Answer permission
  prompts in Island in Settings, Agents.
```

- [ ] **Step 2: Full gate**, once: `heavy.sh swift build`, `heavy.sh swift test`, `heavy.sh bash scripts/build-app.sh`. Expected: all pass; report the test count.
- [ ] **Step 3: Commit** `docs: approve or deny agent prompts in the changelog` with `CHANGELOG.md`.
- [ ] **Step 4: Install** with `bash scripts/install.sh` (it ends every Island process, waiting permission hooks included; a killed hook leaves the terminal prompt as it was).
- [ ] **Step 5: Live checks.** Setup: Settings, Agents, connect Claude Code if needed and turn the switch on; confirm `~/.claude/settings.json` has a `PermissionRequest` entry tagged `# island-agent-permission` with `"timeout": 600`, and `PostToolUse` among Island's entries. Scratch folder `mkdir -p /private/tmp/claude-501/s/528946431498/scratchpad/approve-live`. Start the session after the switch is on, in a hidden tmux window: `tmux new-session -d -s approve -c /private/tmp/claude-501/s/528946431498/scratchpad/approve-live 'claude --permission-mode default'` (Isaac's default is auto mode, which never prompts). Drive it with `tmux send-keys -t approve '<prompt>' Enter`, read it with `tmux capture-pane -p -t approve`. Answers on the card are clicks by Isaac or computer use; there is deliberately no URL or script that answers a prompt. Snap the card with `scripts/snap.sh approve-card`. Log: `/usr/bin/log show --last 5m --predicate 'subsystem == "com.4thstreet.island" AND category == "permission"'`.
  1. **Allow.** Ask "Run touch a.txt". Card shows the folder name `approve-live`, Bash, `touch a.txt`. Click Allow: the terminal prompt closes, `a.txt` exists, the card is gone, the log reads `Bash allow island`.
  2. **Allow for this session.** Ask "Run touch b.txt", click Allow for this session: `b.txt` exists. Ask "Run touch c.txt" in the same folder: if the sent rule covers it (the terminal offered a folder-wide option, so it should), no prompt and `c.txt` exists; record either way. If the card showed no "Allow for this session", record that Claude Code offered no usable suggestion. Note which `updatedPermissions` were sent (log or capture) and how broad the rule was. Copies of `~/.claude/settings.json` and `approve-live/.claude/settings.local.json` (if any) taken before this check are unchanged after it (`cmp`), so no allow rule was saved. End the session, start it again, "Run touch d.txt" prompts again.
  3. **Deny.** "Run touch e.txt", click Deny: Claude says it was denied with "Denied from Island.", `e.txt` absent, log `Bash deny island`.
  4. **Answer in the terminal first.** "Run touch f.txt", card shows, answer Yes in tmux: the card is gone within about a second, log `... terminal` or `gone`. Again with Esc (No): the card is gone within a few seconds. Then the unmeasured race: answer No in the terminal and click Allow on the card within a second: the file must not appear. Then the known limit: "Run sleep 20 && touch h.txt", answer Yes in tmux, and record that the card stays for about 20 s; click Allow on it during that time and record what Claude Code does (expected: ignores it, nothing runs twice, no error in the terminal).
  5. **Island quits while pending.** "Run touch g.txt", card shows, quit Island from its menu: the terminal prompt is still there with no hook error, and answering it in the terminal works. `open /Applications/Island.app`: no card for the old prompt, and the next prompt shows a card (the stale socket file was replaced).
  6. **Two sessions.** A second hidden window, `tmux new-window -d -t approve -c <scratch> 'claude --permission-mode default'`; both ask at once: one card, "1 of 2", the older first; answering it leaves the other with no counter.
  7. **Switch off.** Turn the switch off: the `PermissionRequest` entry is gone from `settings.json`, the backup `settings.json.island-backup-<stamp>` exists, a new session's prompt shows no card and appears with no delay. Turn it back on.
  8. **Keys (needs Isaac's hands).** `tmux send-keys` writes to the pty and never passes through NSEvent, so it proves nothing about Island's key handling; this check needs real key presses. Isaac opens a visible Terminal window running `claude --permission-mode default` in the scratch folder, triggers a prompt, and with the card showing and Island never clicked types `y` in that Terminal window: Claude Code gets it, Island answers nothing, the log shows no `island` line for it. Then he clicks the card body and presses N: denied. Next prompt, click the card, press Y: allowed. Next, S: allowed for the session (or nothing, if that card has no "Allow for this session").
  9. **Jump.** With a card showing for the visible Terminal session from check 8 and another app in front, click Jump: that Terminal window comes forward, the card stays, the prompt is not answered. For a tmux session with no owning app found, record what Jump did.
  10. **Layout.** `open 'island://debug?demo=permission'`, then `scripts/snap.sh approve-demo-notch` with `island://debug?forceNotch=on` and `scripts/snap.sh approve-demo-floating` with `forceNotch=off`: all controls visible, none clipped, Jump shown either as the word or as its icon (Task 8 ruling). Answer the demo card to clear it.
  10b. **Rail only (MacBook alone).** `island://debug?demo=permission`: one hand item in the menu bar. `island://debug?menubar=press&id=agentPermission` opens the rail's Agents card with the prompt and all four buttons unclipped (tight crop). Then with a real tmux session waiting: only the prompt's item shows for that session, no second hand; press it: the card opens and no terminal comes forward. Answer it: the file appears, the rail closes, the item goes.
  11. **Cleanup.** `tmux kill-session -t approve`; remove the scratch folder's files; leave the switch as Isaac had it.
  12. **Rollback.** If the branch is not merged after the checks, first turn the switch off while this build is still installed, and confirm no `# island-agent-permission` entry is left in `~/.claude/settings.json`. Only then, from a checkout of `main`, run `bash scripts/install.sh`. The order matters: a build from `main` does not know `--permission`, so `main.swift` would fall through and launch the whole app from the hook, which as the `/Applications` copy ends the running Island (`InstancePolicy`) and never exits, holding Claude Code's prompt for the full 600 s; and its Disconnect removes only `# island-agent-inbox` entries. The `PostToolUse` inbox entry left behind is harmless with the old build (its `--hook` ignores the event).
- [ ] **Step 6: Report** each check as passed or failed with what was seen, the snap path, and anything not checked.

---

## Rulings on spec ambiguities

- 2026-12-22, after 0.10.16: rail only displays, the 0.5 s settle rule and rail keys were added (see Global Constraints). Isaac approved the menu bar change; the settle rule is the lead's safety ruling.
- The wire sends a one line `summary` made in the hook instead of the raw tool input, and no transcript path.
- "First input value" uses a fixed key preference, then the alphabetically first key, because Foundation keeps no JSON key order.
- MCP tools show "MCP" as the tool and `server: tool` as the line.
- The card's priority is 92, not 90, so the session's own waiting pill (90) and peek (91) never cover it.
- The switch is the hook entry in `settings.json`, not a preference. Connecting turns it on; an install from before this version shows it off until clicked, because Island never writes the file without a click.
- `isInstalled` ignores `PostToolUse`, so older installs stay connected.
- Inbox clearing only counts lines newer than the prompt, and `PostToolUse` only for the same tool.
- Keys work only after a click on the card (or an explicitly opened panel on the Agents tab); the island never takes the keyboard for a prompt by itself.
- The prompt also shows at the top of the Agents page, so a rail's Agents card and the open panel can answer it.
- The hook also stops silently when its parent process goes away (logged as `gone`), and Island sends `dismiss` when it clears a prompt from the inbox (logged as `terminal`).
- `--socket <path>` exists only for smoke tests.
- `canAllowSession` lives on `PendingPermission` too, copied from the wire; the card, the S key and `PermissionPrompts.answer` all gate on it, and an `allowSession` that cannot produce a decision ends the hook silently as `gone`.
- Inbox clearing compares full sub-second times, strictly; an exact tie leaves the card up (safe side).
- Connecting Claude Code installs the permission entry only if its `PermissionRequest` value is readable, so a hand edit there never blocks connecting.
- The Settings switch shows while either the inbox hooks or the permission entry is installed.
- The card's buttons stay on one row; when the four labels do not fit, Jump becomes an icon labelled "Jump" for help and VoiceOver.
- The hook logs at `notice` level with every value public, so `log show` reads it.
- Rollback turns the switch off before reinstalling `main`, because an older build launches the whole app when run with `--permission`.
