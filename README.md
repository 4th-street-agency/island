# Island

A Dynamic Island for the Mac menu bar. Internal tool, built from source, with test builds for friends.

## Install (for testers)

Island needs macOS 15 or later.

1. Open `Island-<version>.dmg` and drag Island onto the Applications folder.
2. Open Island from Applications.
3. macOS says it cannot check Island for malicious software, because a test build is signed for development and not notarized. Click Done, then open System Settings, Privacy and Security, scroll down to Security, and click Open Anyway next to Island. Confirm with your password. On some macOS versions, right-clicking Island and choosing Open, then Open again, does the same.
4. A short welcome tour opens. It asks for each permission only when you click Grant (all optional), lets you turn features on, and shows where things live. Run it again any time from Settings, General, Show the welcome tour again.

If you opened Island straight from the disk image or from Downloads, the tour offers to move it to Applications, so its permissions, hooks and login item stick. Each new test build needs Open Anyway once more.

Island has no Dock icon. Open it again from Spotlight or Applications to reach Settings; quit from Settings, General, Quit Island.

## Build from source

Needs Xcode 16 or later (Swift 6 tools) on macOS 15.

    git clone https://github.com/4th-street-agency/island.git && cd island
    swift test                  # IslandCore unit tests
    scripts/install.sh          # build, sign, install to /Applications, relaunch

To make a tester build:

    scripts/package.sh          # dist/Island-<latest tag>.dmg
    scripts/package.sh 0.4.0    # or an explicit version

`package.sh` builds with `scripts/build-app.sh --distribution`: signed with your Apple Development certificate with the hardened runtime, version and build number set from the tag and commit count, verified with `codesign --verify --deep --strict`, and never with anything from `Resources/Borrowed`: `scripts/check-shared-assets.sh` fails the build if a Borrowed path, a file identical to a borrowed one, or any video other than the committed renders ends up in the bundle, the staging folder or the mounted image. The disk image holds Island.app, an Applications link and a "Read me first.txt" with the steps above.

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
12. Accessories: AirPods and other Bluetooth audio battery per bud and case on connect, with macOS's own spinning banner animation for AirPods and Beats (read at runtime from BluetoothUIService on your Mac, never copied into the app), and Island's own AirPods renders (Pro, regular, and Max in every colour) from `tools/airpods-renders` where macOS has none.
13. Keep awake (15 min, 1 h, 2 h, until stopped) and a Timer tab with a 1 to 60 minute dial, pause, resume and +5m.
14. Welcome peek on launch and unlock, and a first-run welcome tour (permissions one by one, features, where things live).
15. Settings window, menu bar item, launch at login, hide in full screen, hide from screen capture, glass mode, contrast outline.
16. Notch style on screens with a physical notch: the island takes the notch's own shape instead of floating, with concave shoulder corners flush to the top edge. External displays keep the floating island.

## Build and run

    scripts/install.sh          # build, install to /Applications, relaunch
    swift test                  # IslandCore unit tests
    scripts/snap.sh <name>      # capture the island to build/snaps/<name>.png
    build/Island.app/Contents/MacOS/Island --render-onboarding build/snaps/onboarding   # tour pages to PNGs

## AirPods renders

    swift -O tools/airpods-renders/render.swift Resources/AccessoryVideos            # all 15 files (about 1.4 MB)
    swift -O tools/airpods-renders/render.swift --sheet build/snaps/better-airpods Resources/AccessoryVideos   # contact sheet at 4x
    swift -O tools/airpods-renders/render.swift --stills build/snaps/better-airpods      # one 512 px still per model

These are the fallback: where macOS has a banner loop for the device (`/System/Library/CoreServices/BluetoothUIService.app/Contents/Resources/Banner-PID-<product ID>-mov`), Island plays that instead, read at runtime and never bundled (`scripts/check-shared-assets.sh` fails a build that contains one). `open -g "island://debug?demo=airpods&pid=0x201F"` shows a device's banner; add `&banner=off` for our render.

Our own models, built as distance fields from real AirPods proportions (an asymmetric teardrop head, a silicone tip about 30 degrees off the body, a long flattened stem; the open ear bud with its grille; the Max cups, cushions, arms and canopy), meshed smoothly with ambient occlusion baked in, lit by a procedural studio on pure black. One turn in 6 s at 30 fps, 96 x 96 px H.264 drawn at 2x. `-O` matters: meshing takes about 50 s for all 15 files with it.

## Force a state (for checking layouts)

    open "island://debug?demo=meeting"      # also: agent, download, hud, peek, timer, clear
    open "island://debug?shape=expanded&tab=agents"
    open "island://debug?shape=collapsed"
    open "island://debug?timer=25"          # a real timer; also: pause, resume, extend, cancel
    open -g "island://debug?onboarding=show" # the welcome tour without activating Island; also: close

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
