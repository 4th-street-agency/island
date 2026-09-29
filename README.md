# Island

A Dynamic Island for the Mac menu bar. Internal tool, built from source.

## What it does

1. Island window, shapes, motion, hover, press, click, swipes, click through, display choice, follows screen changes.
2. Now Playing via MediaRemote (perl loaded bridge): artwork, title, artist, progress, controls, pseudo waveform tinted from artwork, peek on track change.
3. Calendar via EventKit: next events, meeting countdown, Join links.
4. Claude Code: session list from `~/.claude/sessions`, waiting and done alerts from hooks (`Island --hook`), jump to owning app, 5 hour and weekly plan limits from the status line (`Island --statusline`), today's tokens from transcripts.
5. Codex: sessions and state from rollout files, 5 hour and weekly limits from `rate_limits`.
6. Cursor: agent sessions and notifications from Cursor hooks (`~/.cursor/hooks.json`), installed only when you click Connect Cursor, merge safe with a backup, removed by Disconnect. Approval alerts are inferred from unmatched before and after execution events. Clicking a Cursor alert brings Cursor forward.
7. Tray: drag in from anywhere, drag out, AirDrop, reveal, remove; screenshots land in the tray (referenced, not moved). Dragging anything onto the island splits it into two halves, AirDrop and Keep in tray.
8. Downloads: progress ring, bytes and speed for Safari, Chromium browsers and Firefox, done peek.
9. Clipboard history: text, links, images, files; encrypted; retention 1 day to 1 year (default 30 days); pins; ignored apps.
10. Volume and brightness HUD in the island; optional suppression of the system HUD (off by default).
11. Power: plugged in, unplugged, low battery, full, low power mode.
12. Accessories: AirPods and other Bluetooth audio battery per bud and case on connect.
13. Keep awake (15 min, 1 h, 2 h, until stopped) and a Timer tab with a 1 to 60 minute dial, pause, resume and +5m.
14. Welcome peek on launch and unlock.
15. Settings window, menu bar item, launch at login, hide in full screen, hide from screen capture, glass mode, contrast outline.
16. Notch style on screens with a physical notch: the island takes the notch's own shape instead of floating, with concave shoulder corners flush to the top edge. External displays keep the floating island.

## Build and run

    scripts/install.sh          # build, install to /Applications, relaunch
    swift test                  # IslandCore unit tests
    scripts/snap.sh <name>      # capture the island to build/snaps/<name>.png

## Force a state (for checking layouts)

    open "island://debug?demo=meeting"      # also: agent, download, hud, peek, timer, clear
    open "island://debug?shape=expanded&tab=agents"
    open "island://debug?shape=collapsed"
    open "island://debug?timer=25"          # a real timer; also: pause, resume, extend, cancel

## Keep permissions across rebuilds

Builds automatically sign with your Apple Development certificate when available, keeping your macOS permissions (like calendar access) across rebuilds. If your Mac doesn't have an Apple Development certificate, run this once to create a local signing identity:

    scripts/make-signing-identity.sh

## Troubleshooting

**Permissions did not carry over after a rebuild.** Without a stable signing identity, ad hoc builds get a new signature each time and macOS treats them as a new app, so Calendars, Desktop, Downloads and Bluetooth access get asked again. Run `scripts/make-signing-identity.sh` once to keep a local identity across rebuilds, or just answer the prompts again. To re-grant a permission by hand: System Settings, Privacy and Security, pick the category (Calendars, Bluetooth, and so on), and enable Island.

**Reset all Island data.** Quits nothing by itself, so quit Island first, then:

    pkill -x Island || true
    rm -rf ~/Library/Application\ Support/Island

This removes the clipboard history, tray contents and saved Claude and Codex limits. Next launch starts clean.

**Remove the Claude Code hook.** Open Island Settings (Command-comma from the menu bar icon), go to Activities, and click Disconnect under "Approval alerts and plan limits." This only removes the entries Island tagged in `~/.claude/settings.json` (a backup is kept alongside it); nothing else in that file is touched. The same tab has a matching Disconnect for Cursor's `~/.cursor/hooks.json`.

Design: docs/superpowers/specs/2026-09-28-island-design.md
