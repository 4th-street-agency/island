# Island

A Dynamic Island for the Mac menu bar. Internal tool, built from source.

## Build and run

    scripts/install.sh          # build, install to /Applications, relaunch
    swift test                  # IslandCore unit tests
    scripts/snap.sh <name>      # capture the island to build/snaps/<name>.png

## Force a state (for checking layouts)

    open "island://debug?demo=meeting"      # also: agent, download, hud, peek, timer, clear
    open "island://debug?shape=expanded&tab=agents"
    open "island://debug?shape=collapsed"

## Keep permissions across rebuilds

Builds automatically sign with your Apple Development certificate when available, keeping your macOS permissions (like calendar access) across rebuilds. If your Mac doesn't have an Apple Development certificate, run this once to create a local signing identity:

    scripts/make-signing-identity.sh

Design: docs/superpowers/specs/2026-09-28-island-design.md
