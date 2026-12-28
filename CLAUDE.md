# Island

A Dynamic Island for the Mac, for Isaac's own use plus test builds for friends. Swift package: `Sources/IslandCore` is
logic with tests, `Sources/Island` is the app (AppKit and SwiftUI) with no test target. What it does and how to build it
is in [README.md](README.md). Work in progress is in [HANDOFF.md](HANDOFF.md): read it first.

## How work goes

- One branch per change. Logic goes in IslandCore, test first. Install with `scripts/install.sh`, check it live, then
  ask Isaac before merging. Releases also need his word.
- Commit as `Isaac Winters <Isaac@4thstreetagency.com>`. Never force push. No GitHub Actions.
- Run `swift test` in full before a merge and again on main after it.
- Specs and plans are in `docs/superpowers/specs` and `docs/superpowers/plans`, one pair per feature. Rulings and live
  checks are in the plan.
- No em or en dashes in anything a user reads: Settings, the changelog, docs.
- Never commit or ship assets taken from other apps. `Resources/Borrowed/` stays local, and
  `dist/Island-0.4.0.dmg` must never be shared.

## Cutting a release

1. On main, rename `## Unreleased` in `CHANGELOG.md` to `## <version> (<date>)` and commit `chore: version notes for <version>`.
2. Tag it `v<version>` (annotated, "Island <version>"), push main and the tag.
3. `scripts/release.sh <version>` builds the disk image, checks it for borrowed assets and publishes it on GitHub.
4. Install that version: quit Island, copy the app out of `dist/Island-<version>.dmg` to /Applications, open it. Only
   release builds carry a real version number; `scripts/install.sh` always says 0.1.0.

## Checking on Isaac's Mac

- Do not move the pointer, send key presses or take the keyboard while he is using it. Overlays, test recordings and
  anything that takes focus wait until the Mac is idle (`ioreg -c IOHIDSystem`, `HIDIdleTime`).
- `island://debug?...` opens states without input. `Sources/Island/App/DebugRouter.swift` lists them. Never use
  `breaks=reset` or `breaks=soon`: they move his real break clock.
- Logs: `/usr/bin/log show --last 5m --info --predicate 'subsystem == "com.4thstreet.island"'`. The full path matters in
  zsh. Info lines are gone within minutes, so read them straight away.
- Crop screenshots tightly and do not repeat what is on his screen.
- Compare `island.placements`, `island.edgeAnchors` and `rail.rings` (`defaults read com.4thstreet.island`) before and
  after an install.
- The MacBook's own screen has only the edge rail, no top island. Anything that shows only in the top island is
  invisible there, so check both.
- The markup ring and its label are hidden from all screen capture. Check them with `tools/live-checks/windows.swift`.

## Learned the hard way

- Any change through `SCStream.updateConfiguration` ends the recording's file with no error (`SCStream.h` says so), while
  the app goes on recording. Filter updates are fine. See `tools/live-checks/README.md`.
- For anything about recording, make a real clip and compare its length. Two audits read that code and missed the cut.
- "Paused for a call" with no call: read `~/Library/Application Support/Island/call-pause.log` first.
