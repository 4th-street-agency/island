# SDD ledger — plan: docs/superpowers/plans/2026-11-10-edge-rail-step-2.md

Spec: docs/superpowers/specs/2026-11-10-edge-rail-design.md (reachable). Branch feat/edge-rail, main checkout, start d5856d0.

## Pre-flight scan

| Pair / task | Produces vs consumes | Finding |
|---|---|---|
| T1 -> T4, T7 | PlacementStore.placement / .setting, IslandPlacement | consistent |
| T2 -> T3 | EdgeRailTool cases, visible() | consistent |
| T2 -> T4, T5, T6 | EdgeRailMetrics frames, hoverDelay, closeDelay, card(for:height:) | consistent |
| T3 -> T4, T5, T6 | EdgeRailState, EdgeRailInput | consistent |
| T4 -> T5 | close() must also remove T5's monitors and timers | sequencing note: T5 extends close() |
| T4 -> T6 | EdgeRailModel.cardHeight | consistent |
| T6 -> manager | onExpandedChange already loops top controllers | T6 adds the no-top-island route; consistent |
| T1 self | SettingsPage.placement(of:) is an exhaustive switch; SettingsPagesTests general list | consistent |
| T2 self | toolIndex: brief says padding rows clamp to nearest tool; silent on y outside the rail | Ruling below |
| T3 self | test bodies given as named assertions in comments | acceptable: each names exact phase and selected |
| T4 self | verification uses log + crop | consistent |
| T5 self | verification writes island.placements with defaults | Ruling below |
| T6 self | card heights 220 / 380, Capture opens the menu | consistent with spec Cards section |
| T7 self | rows per island display | consistent |

Ruling: implementers and reviewers are general-purpose agents on sonnet, medium effort, working in the main checkout on feat/edge-rail — the builder tier's frontmatter forces a separate worktree and SDD tasks are sequential on one branch — costs if wrong: none beyond losing worktree isolation, which sequential dispatch does not need.
Ruling: EdgeRailMetrics.toolIndex returns nil for a y above rail.minY or below rail.maxY; only the 12 pt padding rows inside the rail clamp to the first or last tool — the spec's hot zone is the rail itself — costs if wrong: a pointer just outside the rail ends would not select, which only affects the label.
Ruling: Task 5's verification may write island.placements with defaults but must put back the value it found — it is Isaac's own setting on his Mac — costs if wrong: none.

## Progress
Environment: this Mac (Mac17,10, set up 2026-11-10) has Command Line Tools only, no Xcode. The Island app target cannot compile (SwiftUIMacros plugin missing), so scripts/install.sh cannot run. IslandCore tests run with: swift build --target IslandCoreTests -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing && swift test --skip-build
Ruling: continue Tasks 1-3 (IslandCore only) and stop before Task 4 until Isaac installs Xcode — installing Xcode is his App Store download — costs if wrong: none, Tasks 1-3 do not depend on it.
Task 1: implementer reported DONE_WITH_CONCERNS (759a15c); concerns: CLT build workaround, Prefs.swift line not compiled, no Settings control until Task 7 (planned).
Task 1: minor (deferred): no test of a valid entry surviving beside a damaged one (e.g. "A=top,garbage,B=right", "a=b=c")
Task 1: minor (deferred): force unwrap map[$0]! in PlacementStore.encode
Task 1: minor (deferred): a built-in display with cameraGap <= 0 would default to the edge; guard gap > 0
Task 1: done by improvement loop: loop/island/2026-12-03 (hasNativeIsland now needs a gap above zero, so such a display starts at the top and keeps its menu bar items)
Task 1: complete (commits d5856d0..759a15c, review clean)
Task 2: implementer DONE (5d8ba44)
Task 2: minor (deferred): hot zone reaches 20 pt outside the window at anchor extremes; clip at the call site (Task 4/5 window)
Task 2: minor (deferred): toolFrame/labelCenter/card accept out-of-range indexes; document or precondition
Task 2: minor (deferred): EdgeRailMetrics.toolCount is public var, clamped only in init
Task 2: minor (deferred): no tests for anchor extremes, a top-clamped card, or a tiny height
Task 2: complete (commits 759a15c..5d8ba44, review clean)
Task 3: implementer DONE (342e241)
Task 3: minor (deferred): rail can be open with selected nil after the selected tool is switched off; reselect tools.first or test it
Task 3: done by improvement loop: loop/island/2026-12-02 (open rail reselects the first tool left, an open card falls back to its own tool; also covers the pruned-while-open and empty-while-open test gaps)
Task 3: minor (deferred): untested paths: selection pruned while open, empty tools while open, dwell while open, click at rest, init with []
Task 3: minor (deferred): dwelled doc comment wording
Task 3: complete (commits 5d8ba44..342e241, review clean)
Environment: Xcode 27.2 installed and selected 2026-11-10; swift build of the app target passes; plain swift test and scripts/install.sh usable from Task 4 on.
Task 4: implementer DONE (7f87fcc); visible frame on this Mac is 1088 tall (45 pt menu bar), handle crop checked by controller
Task 4: minor (deferred): NSScreen.uuidString duplicates FullScreenWatcher DisplaySpaces.uuid(of:); share one helper
Task 4: minor (deferred): EdgeRailController orders the panel front before its first reposition
Task 4: minor (deferred): EdgeRailView handle shape written twice (fill and stroke)
Task 4: minor (deferred): rail tools refresh only on sync() (defaults, screens); a hiddenTabs change outside those waits for the next sync
Task 4: complete (commits 342e241..7f87fcc, review clean)
Ruling: Task 5 verification must not move Isaac's pointer (CGWarpMouseCursorPosition or synthetic mouse events); it adds a debug route island://debug?rail=open[&tool=<EdgeRailTool raw>]|close for crops, and the hover feel is left for Isaac to judge — he uses the Mac while agents run — costs if wrong: the hover path is verified by tests and code review only until Isaac tries it.
Task 5: implementer DONE (574fa72); open crop checked by controller (8 tools, Breaks yellow, label backing)
Task 5: review Approved with 2 Important: (1) open card hit area follows state.selected instead of the .card(tool) phase; (2) close timer only starts from pointer moves, rail opened via open(_:) has no defined close.
Ruling: a rail opened by open(_:) (no pointer near) stays open until the pointer has entered the rail, label or card and then left it, or Escape, or a click elsewhere; the 0.3 s leave timer arms only after that first entry — closing at once would defeat opening from the menu bar item — costs if wrong: a menu-opened rail lingers until Escape or a click when the pointer never visits it.
Task 5: minor (deferred): .hovered sent on every move even when unchanged (re-render churn)
Task 5: minor (deferred): label hit width estimated (count * 9 + 16) instead of measured
Task 5: minor (deferred): debug pin set even when .dwelled no-ops with no tools
Task 5: minor (deferred): label vanishes instantly on close; animation keyed on selected only
Task 5: minor (deferred): local Escape monitor swallows Escape whenever the rail is open
Task 5: minor (deferred): drag released inside the hot zone does not open until the next move; jitter reopens after Escape
Task 5: minor (deferred): Capsule fill and RoundedRectangle(22) stroke; use one shape
Task 5: fix round 1/5 (2 addressed, 0 open; commits 574fa72..16471e7)
Task 5: minor (deferred): no test covers enteredSinceOpen (controller logic, pointer driven)
Task 5: complete (commits 7f87fcc..16471e7, review clean after 1 fix round)
Task 6: implementer DONE_WITH_CONCERNS (4b50d03); controller viewed media and tray crops: card left of the rail beside its icon, on screen; yellow label overlaps the card's top right corner; Tray card's tile strip scrolls sideways at 300 pt.
Ruling: no label while a card is open (the card heads with its tool's name and the icon is yellow) — the spec puts the label 10 pt and the card 12 pt left of the rail, so they collide by construction; spec and prototype get the same correction — costs if wrong: hovering another tool with a card open shows only its yellow icon, not its name.
Task 6: minor (deferred): Tray card shows the AirDrop tile and one capture stack; the rest scrolls sideways at 300 pt
Task 6: review Needs fixes, 1 Important: Tray keyboard (Command-A, Command-C, two step Escape) dead in a rail card; plus the controller's label ruling.
Task 6: minor (deferred): EdgeRailView observes AppModel, re-rendering the rail on every publish; make it a plain let
Task 6: minor (deferred): card to card swap moves the frame on the expand spring; scaleEffect anchors at the screen edge
Task 6: minor (deferred): MediaPage doc comment still says two cards side by side
Task 6: minor (deferred): Capture menu drops from the top island's anchor when one exists, not beside the rail
Task 6: minor (deferred): Tray, Calendar, Agents, Breaks pages at 272 x 192 content not each checked for clipping
Isaac 2026-11-10 (mid-run): "can you round out the ends of the side tab and slope them?"
Ruling: added as Task 8 after Task 7 — the handle keeps its rounded left end and gains concave flares where it meets the screen edge, top and bottom, the way the notch style's top corners flare into the bezel (IslandShape topFlare); the hit zone does not change — costs if wrong: Isaac may have meant a different slope; one crop shows him before merge.
Task 6: fix round 1/5 (2 addressed, 0 open; commits 4b50d03..7df6f8e)
Task 6: complete (commits 16471e7..7df6f8e, review clean after 1 fix round)
Isaac 2026-11-10 (mid-run): "can you polish the entry animation for the tab titles when hovering over the icons?"
Ruling: added as Task 9 after Task 8 (both touch EdgeRailView, sequential) — appear slides out from the icon toward the screen and scales in on IslandMotion.hoverIn; moving between tools glides the backing to the new icon on IslandMotion.peekOpen, its width following the text, the names cross-fading; closing slides it back into the rail on IslandMotion.collapse (fixes the Task 5 minor "label vanishes instantly on close"); reduced motion keeps opacity only — costs if wrong: Isaac tunes the feel after trying it.
Task 7: implementer DONE (7164e19); settings crop checked by controller
Task 7: minor (deferred): duplicate display names not numbered in placement rows
Task 7: minor (deferred): `_ = screens` dependency read could be removed by a cleanup
Task 7: minor (deferred): caption follows the default, not the current choice (reads oddly if the MacBook is set to Top)
Task 7: complete (commits 833bc92..7164e19, review clean)
Task 8: implementer DONE_WITH_CONCERNS (828926f): new EdgeRailHandleShape (IslandShape clamps its flare to half the depth), slopes are quarter ellipses 8 along by 2.5 across; controller viewed the zoom crop: rounded end, ends curve into the edge, subtle at 5 pt
Ruling: Task 8's own EdgeRailHandleShape with quarter-ellipse slopes (8 along, 2.5 across) stands instead of reusing IslandShape — IslandShape clamps its circular flare to half the body depth (confirmed by the reviewer), so an 8 pt slope cannot fit a 5 pt tab — costs if wrong: a second flared shape to keep in step with the notch's look.
Task 8: minor (deferred): EdgeRailHandleShape doc comment garbled about IslandShape; magic k = 0.5523 uncommented; outline assumes rect.width is the depth
Task 8: minor (deferred): centered stroke bleeds 0.5 pt outward where strokeBorder was inset
Task 8: minor (deferred): test checks only the top flare tip inside the hot zone; EdgeRailView doc comment wrapping ragged
Task 8: complete (commits 7164e19..828926f, review clean)
Task 9: implementer DONE (1db79f6); controller viewed the contact sheet: fade and spring in, glide with width following, cross-fade; a frame with both names overlapping mid-glide; on close the label lingers about 2 frames after the rail is gone
Task 9: review Needs fixes, 2 Important: (1) label leave lags the rail (visible flipped in onChange, a render late); (2) Reduce Motion still glides via contentIn on drawn.
Task 9: minor (deferred): visible @State starts false; a label created while open stays hidden until the next toggle (fixed if visible is derived)
Task 9: minor (deferred): opening with selected nil shows the previous tool's name
Task 9: minor (deferred): a selection change during the close fade swaps the name while fading
Task 9: fix round 1/5 (3 addressed, 0 open; commits 1db79f6..b3e9e85)
Task 9: minor (deferred): first frame after open can hold the previous tool before sync (near zero opacity)
Task 9: minor (deferred): Reduce Motion path verified by reading only; label is faintly visible a frame before the rail finishes sliding in
Task 9: complete (commits 828926f..b3e9e85, review clean after 1 fix round)
Final review (9c3f7d9..b3e9e85): With fixes; 7 Important (wrong tool on dwell open, CPU/memory frozen in rail card, open/Capture to the other display in a mixed setup, Hide does not hide the rail, no Settings access on a rail-only Mac, stale tools after a feature toggle, cards not all cropped); fix wave brief at final-fix-brief.md.
Ruling: Settings becomes the last rail tool (gearshape, posts .islandOpenSettings like the panel header gear) — the menu bar icon is off by default and cards carry no header — costs if wrong: one more icon on the rail.
Ruling: while no display has a top island, the volume and brightness keys pass through to macOS (HUDFeature treats hideSystem as off) — a rail-only screen has nowhere to show Island's HUD; pulls a slice of step 3's NativeIslandPolicy forward — costs if wrong: none; with a top island anywhere behaviour is unchanged.
Ruling: merge after the fix wave and its re-review despite no live notices on a rail-only screen until step 3 — Isaac said "merge when the review passes"; the gap is reported to him — costs if wrong: timer done, break and agent peeks are not seen on the MacBook until step 3.
Final fix wave: DONE_WITH_CONCERNS (b3e9e85..f08b7d4, 8 commits, 871 tests); deviation: PanelRoute decides before publishing an opening instead of escaping afterwards; concern: Option-Shift-5 shortcut with the pointer on a rail display in a mixed setup still drops the menu from the other island (out of brief).
Final: minor (deferred): Option-Shift-5 capture shortcut in a mixed setup drops the menu from the top island's display
Final fix wave re-review: all 8 items and 2 minors ADDRESSED, no new Critical/Important (b3e9e85..f08b7d4).
Final: minor (deferred): opensOnRail swallows the panel open in a mixed setup when the rail under the pointer is hidden or has no page tools
Final: minor (deferred): debug rail=card&tool=settings shows an empty card
Final: minor (deferred): Settings > Volume and brightness shows "Hide the macOS overlay" on while it is inactive on a rail-only Mac
Final: minor (deferred): onWantsKeyboard prefers the top island's controller in a mixed setup
Branch complete: merging to main per Isaac ("merge when the review passes").

Rail polish (feat/rail-polish, 2026-11-11), minors closed on the way:
Task 5: minor CLOSED: the rail's fill and outline are one Capsule
Task 6: minor CLOSED: EdgeRailView holds AppModel as a plain let; the card observes it
Task 8: minor CLOSED: the Bezier constant k in EdgeRailHandleShape is commented
Task 9: minor CLOSED: with Reduce Motion the rail fades in place as the label does, so the label no longer shows ahead of a sliding rail
Final: minor CLOSED: onWantsKeyboard serves the panel only; a rail's Tray card takes the keyboard itself (onTraySelectionChange)
Ruling (Isaac 2026-11-11, through the lead): volume and brightness keys are decided per key press by the display under the pointer; a rail display passes them to macOS
