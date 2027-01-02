# Island, next phase: feature waves

Written 2027-01-02 from `docs/research/notch-apps.md` (first pass 2026-12-21, re-check 2027-01-02) and from how Isaac
uses Island. Each wave is one installable build. Nothing here is approved to build, merge, install or release.

Isaac's asks (his words, 2027-01-02):

- "please revisit that output and put together an updated plan to implement a new phase of features for Island"
- "group together features that you think would be really beneficial based off of my use cases and how I interact with
  Island. Present them as a priority list in different future waves to install and build."

## 1. How Isaac uses Island

Each line gives the evidence. "Inferred" means no direct statement by Isaac was found.

| # | Use | Evidence |
|-|-|-|
| U1 | Runs many coding agents at once: Claude Code, Codex, Cursor, Antigravity, Grok Bot. His Claude Code default is auto mode. | README items 4 to 6; CHANGELOG 0.10.9; HANDOFF section 1 ("his default is auto mode"); he approved the approve and deny build (HANDOFF section 1). |
| U2 | Records his screen with sound, microphone, camera bubble and live markup. | CHANGELOG 0.8.0 and 0.10.17; Isaac 2026-12-21: "can you add a live markup tool when I'm doing a screen recording?"; Mic fix, Isaac 2026-12-28: "yes, fix the Mic button next". |
| U3 | Takes eye breaks, and calls and dictation must not break them. | 37 `breaks` commits; CHANGELOG 0.10.7 to 0.10.15 (Murmur, Grok Bot, Claude dictation, Siri); photo backgrounds, Isaac 2026-12-10. |
| U4 | Main Mac is a MacBook Pro with Apple's own Dynamic Island (Mac17,10, macOS 27.3), plus an external display with the top island. | `sw_vers` and `hw.model` on 2027-01-02; CLAUDE.md ("The MacBook's own screen has only the edge rail"); edge rail spec (the Studio Display keeps the top island). |
| U5 | Wants live activities in the menu bar, not on the screen edge. | Isaac 2026-11-17: "just have the live activities in the menu bar" (rail tab mode spec); 2026-11-11 ruling in the edge rail spec; PR #7 (Isaac 2026-12-30: "timer contrast in menu bar needs to be fixed"). |
| U6 | Uses the trackpad for volume, brightness and window layouts. | Isaac 2026-12-13 quotes in the trackpad specs; 26 `trackpad` commits. |
| U7 | Takes screenshots, marks them up and drops files in the tray. | 15 `annotate` and 18 `tray` commits; CHANGELOG 0.10.3 and 0.10.4. |
| U8 | Joins meetings from the calendar card. | Calendar rulings, Isaac 2026-10-01, in `specs/2026-09-28-island-design.md`. Inferred that he uses Join daily. |
| U9 | Wants plain, quiet screens: labels only. | `plans/2026-12-13-trackpad-edge-controls.md`: "Linear and Apple Notes simplicity". |
| U10 | Wants a Mac-wide 4SA OS assistant with generative UI inside Island or beside it. | 4SA OS fact c91d9860. Scope and timing not stated. |
| U11 | Shares test builds with friends. | README; CLAUDE.md. How many friends use it now is not known. |

What this rules out: features for people without Island's agents, calls or recordings; anything that needs a paid
account or a server; anything only visible in a top island on the MacBook's own screen (U4).

## 2. Ranked features

Value is for Isaac's own day. Effort: S is up to a day of agent work, M is two to four days, L is a week or more. These are
estimates, not measurements.

| Rank | Feature | Uses | Value | Effort | Risk | macOS limits |
|-|-|-|-|-|-|-|
| 1 | Ship what is in flight: Mic fix (#6), menu bar contrast (#7), approve and deny | U1 U2 U5 | High | S (left to do) | Medium: settings sync trap, recording file joins | ScreenCaptureKit recording outputs on a running stream, not yet tried for real |
| 2 | Native Live Activities (ActivityKit) in the MacBook's Dynamic Island and the menu bar | U4 U5 U1 U2 U3 | Very high | L (spike M) | High | ActivityKit needs macOS 27.3 and a WidgetKit extension; a Swift package build makes no `.appex` today; known issue for apps that post Core Graphics events |
| 3 | Sound per agent event, muted when the session's app is in front | U1 | High | S | Low | None (NSSound) |
| 4 | Privacy: hide prompt and command text on agent cards while Island records or the screen is shared | U1 U2 | High | S to M | Low | Screen share detection is best effort |
| 5 | Answer agent questions (option 1, 2, 3) on the card | U1 | High | M | Medium | Depends on what Claude Code's hooks send for questions; spike first |
| 6 | `island` command: any script shows progress and done in Island (`island run -- swift test`) | U1 | Medium | M | Low | None |
| 7 | Recording menu: Mic, Camera and Discard on a right click of the recording's menu bar item | U2 U4 | Medium | S | Low | None (HANDOFF section 4 question) |
| 8 | Top edge drag check, and shake while dragging to open the tray at the pointer if the check fails | U7 | Medium | S check, M fix | Medium | macOS 27 Mission Control bug FB23018381 |
| 9 | Tray items expire after a day unless pinned, and undo a removal | U7 | Low to medium | S | Low | None |
| 10 | Blur secrets in a screenshot in one click, on device | U2 U7 | Medium | M | Medium: false matches | Vision text recognition |
| 11 | Audio output picker in Now Playing (AirPods, speakers) | U2 U8 | Medium | M | Medium | Core Audio default device; inferred value |
| 12 | 4SA OS assistant in Island | U10 | Unknown until scoped | L | High | Needs its own spec |

Left out on purpose, with the reason:

- Notification mirroring and replies (DynamicLake, Boring Notch): needs Accessibility scraping of banners; low value next to the native island.
- Synced lyrics, weather, lock screen widgets: no use seen.
- Sneak Peek and activities beside the notch: only the external display would show them (U4). Revisit after wave 3.
- Passwords, 2FA, iPhone sync, Dock replacement, Face unlock, file conversion: out of scope for "a Dynamic Island for the Mac".
- Window snapping: Island already has trackpad window layouts.
- Characters and mascots: fun, no use seen. Park.
- Dictation: Isaac uses Murmur.
- Exact terminal tab jump: Isaac runs agents mostly inside T3 Code, not plain terminals (inferred from this project's setup). See decision D3.

## 3. Waves

Each wave ends in one release, after Isaac's live checks and his word to merge and release.

### Wave 1: finish what is in flight (0.10.18)

Why: three finished pieces of work sit unused. The Mic bug loses recordings today (U2). The menu bar timer is hard to
read (U5). Approve and deny is built and audited (U1).

Steps (one PR each):

1. **PR #6, Mic fix.** Install the branch on the MacBook with Isaac's OK. Run L1 to L4 of
   `docs/superpowers/plans/2026-12-28-mic-toggle-parts.md`. Audit cdff739, which was not audited again.
2. **PR #7, menu bar contrast.** Check on the same install.
3. **Approve and deny.** Open a PR from `feat/agent-approve`. Merge main in (expect the `CHANGELOG.md` conflict from
   HANDOFF section 1). Fix the two audit leftovers: give the keyboard back whenever Y, S and N turn off for any reason
   but a press on the card; show the key badges only once the keys work. Tests first in IslandCore
   (`PermissionArming`). Audit. Keep the "option a" key rule as it is.
4. **Release** 0.10.18 after Isaac's word.

Tests: `swift test` in full on each branch and on main after each merge. New tests for the two leftovers.

Live checks on the MacBook (Isaac present):

- Record 30 s, press Mic on and off twice, stop. The file length matches the time recorded (L1 to L4). L2 records the room.
- Break countdown on a light and a dark menu bar; switch the wallpaper.
- Approve and deny: Task 10 of `2026-12-21-agent-approve.md`. Isaac clicks Allow, Allow for this session, Deny; presses
  Y, S and N; uses Jump; types "y" in the terminal while a card shows (must not answer it). Sessions start with
  `claude --permission-mode default`.
- Drag a file to the top edge of each display. Note whether Mission Control opens (decides step 2 of wave 4).
- Optional: on a real call, check that breaks pause (HANDOFF section 4).

Before the approve and deny check: settle the settings sync trap (HANDOFF, "Working from the Mac mini"). See D1.

### Wave 2: agents that need no looking (0.11.0)

Why: agents are the largest daily use (U1), and Isaac also records his screen (U2), so what the agent cards show in a
recording matters.

Steps:

1. **Sounds.** A short system sound for waiting, done and failed. No sound while the session's app is in front. A
   switch per event in Settings, Agents. Logic (`AgentSound.decide(event:frontApp:)`) in IslandCore with tests.
2. **Privacy while recording.** While Island records, or while macOS reports screen sharing, agent cards show the
   session name and state but not the prompt, command or file. One switch, on by default. Logic in IslandCore with
   tests; the renders from `--render-settings` style offscreen drawing as evidence.
3. **Question answers: spike, then build.** Read what Claude Code's hooks send for a question with options. If the
   options arrive, show them as 1, 2, 3 on the card with the same arming rule as Y, S and N. If not, stop and report.
4. **`island` command.** `Island --run -- <command>` shows the command as a session: running, then done or failed with
   the exit code, and a click opens the terminal it came from. Also `island://activity?...` for scripts. Parser and
   state in IslandCore with tests.

Live checks: the sound rules with T3 Code in front and behind; a screen recording while an agent asks for permission
(the prompt text must not be in the video, checked by reading frames); a question card with a real session; a long
`swift test` through `Island --run`.

### Wave 3: Island in Apple's Dynamic Island (0.12.0)

Why: on the MacBook's own screen Island today shows only the rail and menu bar items (U4, U5). macOS 27.3 lets apps put
Live Activities in the native Dynamic Island there and in the menu bar elsewhere (research re-check). Agent waiting,
recording, break countdown, timer and downloads could show where Isaac already looks.

Steps:

1. **Spike (time box two days, no merge).** Build the smallest app that starts one Live Activity on macOS 27.3 from a
   Swift package plus a hand-built WidgetKit extension. Answer: can `scripts/build-app.sh` embed and sign an `.appex`?
   Does the activity show in the native island on the MacBook? Does the Core Graphics event issue hit Island? Write the
   answers into a spec.
2. If the spike works: **one activity end to end** (the break countdown, because it is always there), behind a switch.
3. **The other activities** one PR each: agent waiting, recording, timer, download.
4. **Decide what the rail and Island's own menu bar items still do** on a Mac where the native items work. Isaac
   decides; do not remove anything before that.

Tests: activity state mapping in IslandCore (which activity, what text, when it ends). The presentation itself can only
be checked live.

Live checks: each activity in the MacBook's Dynamic Island and in the external display's menu bar; System Settings,
Menu Bar, turning Island's activities off; a friend's Mac without a notch (U11).

Risk: if the spike fails, wave 3 drops and Island keeps its own menu bar items. Nothing shipped depends on it.

### Wave 4: recording and tray polish (0.12.x)

Steps:

1. Right click on the recording's menu bar item: Mic, Camera, Discard, Stop (HANDOFF section 4 question).
2. If wave 1 showed the Mission Control clash: shake while dragging opens the tray at the pointer.
3. Tray items expire after a day unless pinned; Cmd Z brings back a removed item.
4. Blur secrets in a screenshot: Vision finds text, rules in IslandCore mark keys, tokens, emails and card numbers, one
   click blurs them all in the markup editor. Tests on sample strings and images.

Live checks: right click during a real recording with only the rail; drag to the top edge; a screenshot with a test key
in it (made up, never a real one).

### Later, only with Isaac's word

- Audio output picker (inferred value).
- 4SA OS assistant in Island (U10): needs its own design first. It may change how Island's panels work, so scope it
  before wave 3 ends.

## 4. Decisions Isaac needs to make

- **D1. Approve and deny in wave 1, and the settings sync trap.** Recommend: yes, ship it in wave 1. For the test, pause
  the hourly copy of `~/.claude/settings.json` to the mini, then turn it back on after the switch is off again. The
  other way, the same build on both Macs, needs a second install.
- **D2. Native Live Activities spike.** Recommend: yes, two days, before wave 2 ends. Its answer decides whether the rail
  and the menu bar items stay as they are.
- **D3. Where "Jump" goes for agents.** Recommend: the owning app as now, plus the T3 Code thread if T3 Code offers a
  link to a thread. Skip exact terminal tabs unless Isaac says he works in plain terminals.
- **D4. Merge this docs PR.** It carries the research and this plan, so `docs/notch-apps` can be closed without a merge.
  Recommend: yes.

## 5. Status of this plan

- Isaac's decisions used here: fix the Mic button (2026-12-28), bright menu bar colours (2026-12-30), the approve and
  deny key rule (2026-12-28, "option a"), menu bar live activities (2026-11-17).
- Everything else is a suggestion. No wave is approved.
