# Approve or deny agent prompts from the island

Isaac, 2026-12-21: "build the agent approve and deny" (idea 1 in `docs/research/notch-apps.md`), then "approved, go
with socket option". Design approved 2026-12-21.

## Intent

When a Claude Code session stops to ask permission ("Do you want to proceed?"), Isaac has to find the terminal tab to
answer. The island should show the request and let him answer it in place, while the terminal prompt keeps working
exactly as it does today.

## Goals

- A card in the island when a Claude Code session asks for permission: project and session name (as the Agents card
  names them), the tool, and what it wants to do on one line (Bash: the command; Edit/Write: the file path; MCP tools:
  server and tool; anything else: the tool name and the first input value).
- Three answers: **Allow**, **Allow for this session**, **Deny**. Plus **Jump** (focus the session's app, as the Agents
  card already does).
- Keys while the island is open and the card is in front: Y allow, N deny, S allow for this session. No system-wide
  shortcuts (a global ⌘N would take New Window from every app while a prompt shows).
- Several waiting prompts queue in one card, oldest first, with "1 of 3".
- Whichever answers first wins. Answered in the terminal, the card disappears within about a second.
- Island not running, or the switch off: the terminal behaves exactly as today, with no delay.
- A switch in Settings > Agents, "Answer permission prompts in Island", on by default once Claude Code is connected.
  Turning it on or off adds or removes one hook entry in `~/.claude/settings.json`, tagged and backed up the way
  `ClaudeHookInstaller` already does.

## Non-goals

- Cursor, Codex, Antigravity and Grok Bot prompts (later).
- Changing the permission mode, editing the command, or "always allow" rules saved to settings files. Allow for this
  session uses `destination: "session"` only, so nothing is written to disk.
- Answering Claude's questions (elicitation, plan approval) or typing replies.
- Showing the full diff of an Edit.

## Anti-goals

- Never approve anything Isaac did not click or key. No default answer, no answer on timeout, no answer when the card
  is dismissed.
- Never slow down or hide the terminal prompt.

## Measured facts (Claude Code 2.1.354, 2026-12-21, throwaway session in tmux, default permission mode)

- `PermissionRequest` hook stdin carries `session_id`, `cwd`, `transcript_path`, `tool_name`, `tool_input` and
  `permission_suggestions` (2 entries for a Bash touch).
- The terminal prompt shows immediately while the hook runs. Waiting costs nothing.
- Hook stdout `{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}` closes the
  open terminal prompt and the tool runs. `"behavior":"deny"` with `"message"` blocks it and Claude reads the message.
- Answering in the terminal does not stop the hook; it ran on to the end.
- After Yes in the terminal: `PostToolUse` fires. After No or Esc: no hook fires at all (no Stop, no PermissionDenied)
  until the next prompt. But the transcript (`transcript_path`) gets a `tool_result` line ("The user doesn't want to
  proceed...") within a few seconds, and after Yes a `tool_result` with the output.
- Not measured: an Island answer arriving after a terminal answer (expected ignored), subagent prompts.
- Nobody at the session (2.1.356, 2026-12-22): `claude -p` waits for the whole hook before it denies the call. It sets
  `CLAUDE_CODE_SESSION_ATTENDED=0`; the terminal and the desktop app set 1. The hook leaves at once on "0".

## Approaches

1. **Local socket (chosen).** The hook connects to a Unix socket Island serves, sends the request, and waits for one
   answer line. Instant both ways, and Island knows the moment the hook goes away.
2. Request and answer files with polling. Simpler, slower, leaves files to clean up.
3. Decide in `PreToolUse`, before Claude Code asks. Rejected: it skips the terminal prompt.

## Design

- **Hook entry.** `Island --permission` reads stdin, connects to `~/Library/Application Support/Island/agent.sock`.
  No socket or refused: exit 0, no output. Sends one JSON line: request id (new UUID), session, cwd, transcript path,
  tool, tool input, the session's app (same `__CFBundleIdentifier` / `TERM_PROGRAM` rule as `AgentHookCompactor`),
  time. Waits for one line back: `allow`, `allowSession`, `deny`, or nothing (Island closed the connection). Prints the
  matching decision; `deny` carries the message "Denied from Island."; `allowSession` returns the request's
  `permission_suggestions` entries of type `addRules` (allow) or `addDirectories`, each rewritten to destination
  `session`. Never `setMode` or rule removals, and never a broad rule made up by Island (ruling 2026-12-21: a bare
  Bash rule would allow every command). With no usable suggestion the card hides "Allow for this session". Never prints anything for a closed connection.
  Before it connects it leaves silently for `AskUserQuestion` and `ExitPlanMode`, which need more than a yes, and for a
  session nobody is at. The session answer is offered and sent only when its description is at most 100 bytes, so the
  card always shows all of it (audit of 2026-12-22).
- **Terminal answers.** While waiting, the hook watches `transcript_path` for a new `tool_result` line appended after
  it connected. On one, it closes the connection and exits silently, even when a reply from Island came in the same poll. Island also clears a session's pending requests
  on that session's next `PostToolUse`, `UserPromptSubmit`, `Stop` or `SessionEnd` inbox line (add `PostToolUse` to
  `ClaudeHookInstaller.events`).
- **Timeout.** The hook entry is installed with `"timeout": 600`; the hook gives up by itself at 590 s and exits
  silently.
- **Island side.** A small socket server started by the Agents feature when the switch is on. Accepts only peers with
  Island's own uid (`getpeereid`). Each connection is one pending request; a closed connection removes it. The pending
  queue lives in IslandCore as a pure model (add, answer, remove by id, remove by session, order) so it is tested
  there.
- **Card.** Shown through the existing activity system with the priority of a waiting agent, and it expands the island
  the way an alert does. Pink accent, as the waiting state already uses. Text in the island's existing type. A command
  longer than one line is truncated in the middle.
- **Settings.** The switch sits under the existing Claude Code connect controls. Its caption: "When a Claude Code
  session asks for permission, answer it from the island. The prompt in Claude Code still works." (The desktop app shows
  the prompt too, so nothing says "terminal".) An entry that runs another copy of Island reads as off.
- **Logging.** One `os.Logger` line per request with tool name, answer and how it ended (island, terminal, timeout,
  gone). Never the command or file path.

## Edge cases the plan must cover

- Two sessions asking at once; one session asking twice in a row.
- Island quits or crashes with requests pending: the hooks see the connection close and exit silently.
- Island launches while a hook is already waiting on an old socket path: the stale socket file is replaced at start.
- A transcript that cannot be read: the hook still waits on Island and the 590 s limit.
- Recording or screen sharing: the card may show a command. Privacy mode (roadmap) will cover it; no special case now.

## Known limits

- An MCP tool marked as needing user interaction still asks in Claude Code after an Allow here: Claude Code does not let
  a hook answer it, and the hook's input does not say so (read in the 2.1.356 binary's own text, not measured).

## Left to the builder

The card's exact layout inside the existing island styles; socket framing details (newline-delimited JSON is assumed);
how the transcript is watched (a file system event source or a 0.5 s poll are both fine).

## Rail only displays (added 2026-12-22, approved by Isaac: "build both with the menu bar change")

With no top island (the MacBook alone, rail on the right) the card has nowhere to draw. The prompt is a hand in the
menu bar; one click opens the rail's Agents card with Allow, Allow for this session, Deny and Jump. The session's own
waiting item, which jumps to the terminal, is left out of the row while its prompt is pending. Y, S and N work there
too, as below. Answering the last prompt closes the rail and gives the keyboard back.

A prompt can be answered only after it has been in front for half a second, on every surface.

Y, S and N are off until they are turned on for one prompt in one window (Isaac 2026-12-28, "option a"). Two things do
that: a click on the prompt card itself, outside its buttons, and opening the prompt from its own menu bar item. Every
press anywhere in Island turns them off first, so a click on a session row, a tab or a button never leaves them on. So do
another prompt coming to the front (unless a key just answered the one before it, so "1 of 3" takes Y, Y, Y), the last
prompt going, the card leaving the screen, the window losing the keyboard, and Jump. While they are on, the letters show on the buttons.
