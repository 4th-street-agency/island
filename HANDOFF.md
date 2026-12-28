# Handoff, 2026-12-28

For whoever picks up Island next. How to work in this repo is in [CLAUDE.md](CLAUDE.md). Delete this file once the items
below are done.

## Where things stand

- **0.10.17 is released** (c7b84b3, tag v0.10.17) and installed on Isaac's MacBook Pro. It adds live markup: ⌥D during a recording,
  a ring of tools, shortcut keys and a label. 1452 tests pass on main.
- Two real recordings with drawing kept their full length: 12.99 s recorded and 12.99 s of video with sound off, 11.5 s
  recorded, 11.6 s of video and 11.5 s of sound with system audio on. The microphone was off in both.
- Approve and deny agent prompts is built and waiting (section 1). No agent or test is running.

## Working from the Mac mini

This handoff was written on the MacBook Pro. Isaac moved the work to the mini the same day (checked over SSH,
2026-12-28).

- `~/Projects/Island` on the mini is a fresh clone. The older one is `~/Projects/_old-Island-2026-12-28`, and the
  nightly Improvement Loop, which is paused, points at that one.
- For approve and deny: `git worktree add ../Island-approve feat/agent-approve`.
- The mini runs Island 0.7.0, not 0.10.17. Its Apple Development certificate is there, so builds can be signed.
- Git and `gh` need the login keychain, which plain SSH cannot read. Over SSH, run them in the `hs` tmux server.
- Code and tests are fine on the mini. Live checks belong on the Mac where Isaac is sitting, which is normally the
  MacBook. Ask him before installing anywhere.

**Settings trap.** The MacBook copies `~/.claude/settings.json` to the mini every hour, one way
(`bin/sync-sources` in home-server). For approve and deny that means:

- Turning the switch on at the mini is undone within the hour.
- Turning it on at the MacBook also adds the hook on the mini. Any Island there without approve and deny, 0.10.17
  included, does not know the hook, and permission prompts on the mini would hang for up to 10 minutes. Before the test,
  agree with Isaac how to handle this: pause that sync, or install the same build on both Macs.

## 1. Approve and deny agent prompts: built, not tried for real

Branch `feat/agent-approve` (da35d35), checked out on the MacBook at `~/Projects/Island-approve`. Isaac approved the build. He has
**not** approved the merge.

When a Claude Code session asks for permission, a card in Island shows the request with Allow, Allow for this session,
Deny and Jump. On a screen with only the edge rail, the hand in the menu bar opens it.

- **Checked:** 1495 tests pass and the last audit passed with no serious findings.
- **Not checked:** the real app with a real Claude Code session. Nothing has touched `~/.claude/settings.json` yet.

What to do:

1. Merge main into the branch. Expect a conflict in `CHANGELOG.md`: keep main's 0.10.17 section and put this feature under
   a new `## Unreleased` above it. Run all the tests.
2. Back up `~/.claude/settings.json`, install from the branch, and ask Isaac to turn on **Answer permission prompts in
   Island** in Settings, Agents.
3. Run the live checks in Task 10 of `docs/superpowers/plans/2026-12-21-agent-approve.md` (on the branch). Start test
   sessions with `claude --permission-mode default`: his default is auto mode, which never asks.
4. Isaac has to do these himself: click Allow, Allow for this session and Deny; press Y, S and N; use Jump; type "y" in
   the terminal while a card shows, which must not answer it.
5. Fix the two small leftovers below, have the change audited, then ask him to merge.

**Taking it off again: turn the switch off first**, check that `~/.claude/settings.json` has no
`# island-agent-permission` line, and only then install main. An older Island does not know that hook, so every
permission prompt would hang for up to 10 minutes.

**The key rule (Isaac, 2026-12-28, "option a").** Y, S and N answer only after a click on the card itself or on its menu
bar item. Any other click in Island turns them off, and so does a new prompt in front, unless a key just answered the
last one. Three earlier versions let a stray "y" approve something. Do not loosen it. The rule is `PermissionArming`.

Small leftovers from the audit:

- Island can keep the keyboard after the keys turn off: click the collapsed card, then answer in the terminal while
  another prompt waits, or press Allow and slide off it. Nothing is approved, but typing is lost until Escape or a click
  elsewhere. Suggested fix: hand the keyboard back whenever the keys turn off for any reason but a new press on the card.
- The Y, S and N badges show half a second before the keys work.

Known limits: "Allow for this session" is hidden when its description is over 100 bytes. After a Yes in the terminal on
a slow command, the card stays until the command ends.

## 2. The Mic button probably cuts recordings short (already released)

Turning the microphone on or off during a recording changes the stream's configuration, which ends the video file while
Island goes on as if recording. Live markup had the same fault, now fixed. The Mic button is in 0.10.16 and earlier. It
has not been tested directly, because that records sound from the room.

- **Being fixed (Isaac, 2026-12-28: "yes, fix the Mic button next")** on `fix/mic-toggle-segments`: parts joined at the
  stop, and a file that ends by itself now ends the recording with a peek. Plan:
  `docs/superpowers/plans/2026-12-28-mic-toggle-parts.md`. Waiting for the live check on the MacBook and his merge.
  Until it ships he should set the microphone before he starts.
- Suggested fix: save the video in parts and join them at the end.
- Do this with it: when the file finishes while Island is still recording, `recordingOutputDidFinishRecording` in
  `ScreenRecorder.swift` says nothing. It should end the recording and tell him.

## 3. Live markup: what only Isaac can check

Test recordings used debug commands, not a hand on the mouse. The full list is O1 to O11 in
`docs/superpowers/plans/2026-12-21-live-markup.md`. Most useful first:

- Draw by hand during a full screen recording, then check the video's length and that the crosshair shows in it. The
  test clips did not show a pointer at all, probably because the mouse had not moved.
- Press Esc, then type: the letters must reach the app in front.
- Stop in the middle of a stroke. Turn the face bubble on while drawing. Try it on the MacBook alone.
- ⌘Q while drawing: it may quit Island, because the menu has Quit on ⌘Q. Not tested.
- His clip from 2026-12-28 at 11:24 is 4.6 s long. If he recorded for longer, the old fault cut it.

Accepted for now: on French, Russian and Greek keyboards some of the ring's keys do not work.

## 4. Questions waiting for Isaac

- Fix the Mic button next? (section 2)
- Put Mic, Camera and Discard in a right click menu on the recording's menu bar item?
- Merge `docs/notch-apps` (the list of other notch apps), and add the feature ranking and roadmap to it? Those two were
  only given in chat.
- Does dragging to the top edge clash with Mission Control on macOS 27? Offered as a test, not answered.
- Does a real call still pause his breaks since the 0.10.15 change? Never confirmed on a real call.

## Branches

| Branch | State |
|---|---|
| `feat/agent-approve` | Section 1. Pushed. |
| `docs/notch-apps` | One document, not merged. Pushed. |
| `feat/improvement-loop` | Another project's work, only on the MacBook at `~/Projects/Island-loop`. Not pushed. Leave it alone. |
| `feat/trackpad-*`, `fix/trackpad-gestures-live` | Trackpad work that went into main as pull requests and shipped in 0.10.13. Check before deleting. |
| Other local `feat/` and `fix/` branches | Already merged. |

## Test tools

- `tools/live-checks/`: records a real clip while drawing and compares lengths. Has its own README.
- `~/Projects/Island-handoff-2026-12-28/`: on the MacBook only, not in git. Offscreen test drivers for the permission card and
  live markup, plus pictures of both. The scripts point at a temporary folder that may be gone, so treat them as examples.
- Review output, on the MacBook: `~/.cache/verify/runs/20261228-*`.

## Prompt for the next session

    Read CLAUDE.md and HANDOFF.md in ~/Projects/Island, then check that git, the installed version and the branches match
    what HANDOFF.md says. Tell me what you would do first. Do not merge, release or change my Claude Code settings until
    I say so.
