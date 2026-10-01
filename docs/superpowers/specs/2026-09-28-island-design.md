# Island: design spec

Date: 2026-09-28
Owner: Isaac Winters (single user, internal tool)
Status: draft for review

## 1. What we are building

Island is a native macOS menu bar app that draws a black, Dynamic Island style capsule at the top center of the active display and turns it into a live surface for the things Isaac glances at all day: what is playing, the next meeting, Claude Code and Codex sessions that need him, files in flight, the clipboard, and system moments (volume, brightness, charging, AirPods).

Feature scope follows NotchView (0.6, September 2026). Shape and motion follow Alcove (1.7.9). Both are references only. No code, assets, sounds, videos or palette are copied from either app.

It must feel like part of macOS: SF Pro, SF Symbols, continuous (squircle) corners, spring physics, no chrome, nothing that looks like a web view.

## 2. Hard constraints

| Constraint | Value |
|---|---|
| Machine | MacBook Air M4, macOS 27.0, usually in clamshell on a Studio Display (2560 x 1440 pt, 30 pt menu bar, no notch) |
| Toolchain | Xcode 27 beta, Swift 6.4, SwiftPM, Swift Testing (`import Testing`, verified working) |
| Minimum OS | macOS 15.0 |
| Signing | No Apple certificates. Ad-hoc by default; optional self-made "Island Local Signing" identity keeps permissions across rebuilds |
| Distribution | Built from source on this Mac, installed to `/Applications/Island.app`. No updater, no licensing, no telemetry, no network calls |
| Bundle id | `com.4thstreet.island` |
| Copy rule | No em dashes or en dashes in any user-facing string |

## 3. Reference measurements (what "match Alcove" means)

Measured this session, not guessed.

**From the running Alcove app on the Studio Display** (window list + pixel capture):
- Alcove draws into one fixed, transparent, top-centered panel (624 x 320 pt) at a very high window level. The shape morphs inside it; the window never resizes.
- Compact capsule while music plays: 136 x 24.5 pt, pure black `#000000`, fully rounded continuous ends, 2.5 pt below the top screen edge, inside the 30 pt menu bar. Artwork on the left, waveform on the right.
- Isaac's saved Alcove settings: idle activity = Now Playing, expand on hover = off (click to open), hover delay = 0.1 s.

**From Alcove's public web demo** (tryalcove.com bundle, `routes` and `squircle` chunks):
- Corners are a squircle clip path: 12 px radius with 65% corner smoothing. SwiftUI's `.continuous` corner style is the native equivalent.
- Demo sizes: idle 112 x 40, activity 186 x 40, quick peek grows height to 72 with corners top 13 / bottom 19.
- Springs (mass 1): grow 150/20, shrink 150/16 (live activity end 175/17.5), peek open 250/21 with content delay 0.05 s, peek close 250/25, hover in 250/14 at scale 1.075, hover out 200/20, press scale 0.94 with release 160/18, content enter 150/14 animating scale 0.8 to 1, y offset h/3, opacity, blur h/6 to 0; content exit 250/25 to opacity 0, blur 10, scaleX 0.75.
- Measured one live shrink in the demo: 186 to 112 px, undershoot to 107.4, settled in about 600 ms. Consistent with the 150/16 spring.

**From NotchView** (site, release notes, in-app copy, binary inspection):
- Feature inventory in section 5. Its UI copy is saved at `docs/reference/notchview-ui-copy.txt`.
- It reads Now Playing through a dylib loaded by `/usr/bin/perl`, because macOS 15.4+ only answers MediaRemote queries from Apple-signed processes. Spike on this Mac (`docs/reference/mediaremote-perl-spike.m`): direct call returns `{}`, the perl route returns full track info.

**Local data sources verified on this Mac:**
- `~/.claude/sessions/<pid>.json`: one file per live Claude Code session with `sessionId`, `name` (human title, e.g. "Notch"), `cwd`, `entrypoint` (`claude-desktop` or CLI), `status` (`busy`, `idle` seen).
- `~/.claude/projects/*/*.jsonl`: transcripts with per-message `usage` token counts.
- `~/.claude/settings.json` already contains one `Notification` hook owned by NotchView. Island must merge, never overwrite.
- `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`: Codex desktop sessions (no `codex` CLI installed). `event_msg` payloads include `task_started`, `task_complete`, `token_count`, and `token_count` carries `rate_limits.primary` (300 min window) and `rate_limits.secondary` (10080 min window) with `used_percent`, `resets_at`, plus `plan_type`.
- No local source exists for Claude plan limits (5 hour / weekly). See section 9.

## 4. The island

### 4.1 Shapes (points, 30 pt menu bar, no notch)

| Shape | Size | Corners (top / bottom) | Used for |
|---|---|---|---|
| idle | 84 x 24.5 | 12.25 / 12.25 | nothing happening; tiny green dot when an agent is working |
| compact | 136 x 24.5 | 12.25 / 12.25 | Now Playing, timer, keep awake, download |
| compactWide | 220 x 24.5 | 12.25 / 12.25 | meeting countdown, agent waiting, volume, brightness |
| peek | 320 x 24.5 (was 240 x 44; one-line extended pill since 2026-10-01, Isaac: "the drop down extends too far down") | 12.25 / 12.25 | transient one-line notifications (agent waiting and done, breaks, track change, charging, AirPods, screenshot saved, downloads, timer done, tray, clipboard copied, welcome): tinted symbol, semibold 12 pt title, then the subtitle at 60% white, the subtitle truncating before the title |
| expanded | 580 x 204 (was 420 x 224; widened 2026-09-29 for the two-card Now Playing layout) | 22 / 32 | the panel with tabs |
| dropZone | 360 x 88 | 16 / 24 | while dragging something toward the island: two drop halves, AirDrop and Keep in tray (added 2026-09-28 at Isaac's request) |

Top inset 2.5 pt. Capsule height = menu bar height minus 5.5. All numbers live in one `IslandMetrics` type so tuning is a one-line change.

**Notch style (added 2026-09-28 at Isaac's request).** On a screen with a physical notch (the MacBook's built-in display), the island always takes the notch's form instead of the floating capsule; there is no setting, because a floating capsule there would sit hidden behind the camera housing. Notch style: flush with the top edge (top inset 0); the two top corners become small concave "shoulders" (radius 6) that flare outward into the screen edge, the way a real notch meets the bezel; bottom corners keep each shape's bottom radius; idle is exactly the physical notch's size, so the island is invisible until something happens; every other shape grows down and sideways out of the notch (widths from the table, but never narrower than the notch plus the shape's content margins). Nothing may draw behind the notch (changed 2026-10-01 after Isaac's photos of header icons and the volume bar hidden there): `IslandMetrics.notchBand(for:)` is the notch's rect inside each shape (centered, notch width by notch height, island-local, nil on a floating island), and no content pixel may land in it for any shape or activity. The expanded panel and the drop zone start their content at `contentTopInset(for:)` (the notch height in notch style, else 0), and below it their content area is exactly the floating shape's height for the same menu bar: drop zone round(floating capsule height x 3.6) (88 on a 30 pt menu bar), expanded 204, each plus the notch height (changed 2026-10-01, fix round 1); the panel header row therefore sits fully below the notch. The peek is a capsule-height pill (round 2, 2026-10-01): it never extends below the notch, its inset is 0, and in notch style it is the notch width plus 300 (150 pt ears, widened from 120 in round 4 so titles fit) with the symbol and title in the left ear and the subtitle in the right ear. Fixed titles are kept short enough for that ear (about 111 pt beside the symbol): "Morning, Isaac" (also Afternoon, Evening), "No break for 25m", "Couldn't save that", "AirDrop failed", "Low Power Mode" with subtitle "On". Names that come from elsewhere (a project, a device) can still truncate, so a title that does not fit its slot is handled by the long titles setting (added 2026-10-01, Isaac: "start static, then start cycling through the remaining words, like a stock ticker. Alternatively, we can cut the words and just use icons"). The setting `island.longTitles` has two values. Scroll (default): a `TickerText` clipped to the title's own frame (it can never reach into the notch band) holds still for 1.5 s, slides left at 30 pt/s until the end of the text is visible, holds for 1 s, fades out over 0.2 s and back in over 0.2 s at the start, and repeats while it is on screen; a soft 8 pt edge fade marks each edge where text is cut off (the leading edge once the text has slid, the trailing edge while text remains), and one `TimelineView(.animation)` exists only while there is something to scroll, so at rest nothing ticks. Icon only: the title is dropped and the symbol stays (in notch style the left ear keeps just the symbol, the right ear keeps the subtitle); a title with no symbol beside it is clipped with the soft edge instead, never removed. Reduce Motion behaves like icon only. It applies to the notification pill title (floating and notch) and the compactWide title (meeting countdown and the like), and only when the title's natural width exceeds its slot: a title that fits renders exactly as before. The full title stays the accessibility label. The timing and the choice rules are pure `IslandCore` (`TitleTicker`, `LongTitleMode`). The capsules lay out in two ears beside the notch through one shared `NotchEars(left:right:)` container used by every compact layout: left content in the left ear (leading aligned), right content in the right ear (trailing aligned), a gap of exactly the notch width between them, each ear clipped to itself. compactWide is the notch width plus 200 (100 pt ears); compact is the notch width plus 160 (80 pt ears, changed 2026-10-01, fix round 1, so values such as "Needs you", "Break in 12", "Break soon", "2.4 MB/s" and "1:00:00" fit whole). Volume and brightness: symbol and level bar in the left ear (the bar fills the rest of it), percent in the right. Generic compactWide: symbol and title (truncated) left, subtitle or ring right. Now Playing: artwork left, waveform right. Idle is exactly the notch, so its agents-working dot is not drawn in notch style. On a floating island `NotchEars` is a plain HStack with a Spacer, and every floating layout is unchanged. External displays keep the floating island. A debug switch (`island://debug?forceNotch=on|off`) simulates a 185 x 32 pt notch on any display so notch style can be checked with the lid closed.

**Concentric corners (added 2026-10-01 at Isaac's request, "doesn't nest properly").** A rounded element inside the island uses the corner radius of the island corner it faces minus its inset from that edge, clamped to 0 up to half its shorter side (`IslandMetrics.concentricRadius(outer:inset:size:)`). The compact and pill Now Playing artwork (`capsuleArtwork`): floating, the capsule's end is a semicircle on both corners, so the evenly inset (3.5 pt) artwork is concentric only as a circle; notch style, the top is flush, so the tile sits 6 pt in from the leading and bottom edges and 3 pt below the top (24.5 pt, radius 10.75), concentric with the bottom corner and still a rounded square, with the same radius on all four corners. The panel's padding is 16 pt on the sides and bottom (bottom was 14), so its cards (Now Playing, Timer, Breaks) and the tray's AirDrop tile take 32 minus 16 = 16. The drop zone's tiles at its 8 pt padding take 16 at the bottom (24 minus 8) and 8 at the top floating (16 minus 8); in notch style their top is far below any rounded corner, so it takes the bottom's 16. Elements that are not near a corner keep their radii.

**Child circle (added 2026-10-01, round 7, Isaac: "Use the same UI/UX as Apple for its dynamic island: kick out the adjacent activities as an icon-only child").** Beside a collapsed island (compact, compactWide or peek) a second ongoing activity (section 4.4) shows as a separate black circle, the way the iPhone shows a timer beside music. Its diameter is the capsule height, it sits `IslandMetrics.childGap` (6 pt) right of the island's right edge and top aligned with it: 2.5 pt below the top on a floating island, flush with the top edge in notch style, where it has its own continuous circle outline and no flare (the shoulder's flare reaches exactly to the gap at the very top, where the circle is only a point, so they never touch). The island itself stays centered; the child hangs off to the right (`IslandMetrics.childFrameInCanvas(for:)`, nil for idle, expanded and the drop zone). It holds only an icon: the activity's symbol in its tint, or the artwork as a circle for Now Playing, and when the activity has progress a 2 pt ring around it (the break: focus toward the next break; the timer: time elapsed; a download: received). It has its own hover (1.06) and press (0.94) about its center; the island's hover scale is the island's alone, so the circle never moves and its hit rect always matches what is drawn (round 8). Beside a circle the island's hover stops where its right edge would come within 2 pt of it (`IslandMetrics.hoverScale(for:besideChild:)`): the full 1.06 on the floating compact capsule, about 1.023 on the 345 pt notch capsule, which would otherwise grow over the circle. A click on it opens the panel on that activity's page (break: Breaks, timer: Timer, Now Playing: Media; keep awake keeps the last tab). It is part of the hit area (the mouse tracker reports island, child or neither, and the panel takes events over either), and outside both shapes clicks still pass through. Split and merge: the circle starts as a black capsule exactly the island's frame, hidden behind it, and springs out with `IslandMotion.split` (140/16, ratio 0.68, softened in round 8 at Isaac's request: the circle separates at about 0.25 s, overshoots about 6% and settles by about 0.55 s; the moment of separation is `childSeparation(for:)`, the island's width over the width plus the gap) while shrinking into the circle, so the island's right end appears to stretch and pinch off; the icon fades in over the last 45%. Past 1 the spring only carries the circle further out, never squashing it (`IslandMetrics.childFrame(for:split:)`). Merging back is the reverse on `IslandMotion.merge` (160/18, a touch firmer), toward the shape it sat beside, and a swap (music stops, a timer starts) merges the old child and splits the new one at the same time. The canvas (720 x 360) holds the island, the gap, the circle and 40 pt of shadow room in every style, so it did not need to grow.

Fill is pure black. Expanded panel casts a soft shadow (black 40%, radius 20, y 10). Options: 1 pt white hairline (contrast outline) and glass mode (expanded panel only, `.ultraThinMaterial` in dark appearance).

### 4.2 Motion

Alcove's demo springs are used as-is through `Animation.interpolatingSpring(mass:stiffness:damping:)`. The demo has no expanded panel, so expand uses 200/22 (damping ratio 0.78) and collapse 250/28 (0.89). Hover scale is 1.06 (the demo's 1.075 reads large at menu bar size). Every shape change picks its spring from one function, `IslandMotion.spring(from:to:)`. Content swaps use the enter and exit transitions above. Nothing uses linear or ease curves except the waveform.

### 4.3 Interaction

- Hover (after 0.1 s): capsule scales to 1.06 with the hover spring.
- Press: scales to 0.94; release springs back.
- Click on the collapsed island: opens the panel on the tab that matches what the island is showing.
- Pointer leaves the open panel: closes after 0.35 s grace. Click anywhere outside, Escape, or a swipe up also closes.
- Swipe down on the island opens it; horizontal swipe on it skips tracks (respects natural scrolling).
- Expand on hover: off by default, available in Settings, Island.
- Dragging a file, image, link or text anywhere on screen turns the island into a drop zone split into two halves: AirDrop on the left (dropping opens the AirDrop picker with those items) and Keep in tray on the right (dropping saves to the Tray). If the panel is already open, it stays open and the Tray tab's halves are the targets.
- Outside the island's shape, clicks pass through to whatever is underneath.

### 4.4 What the island shows (priority, highest wins)

| Kind | Priority | Presentation | Lifetime |
|---|---|---|---|
| Volume / brightness | 100 | compactWide with level bar | 1.5 s after last change |
| Drop target while dragging | 95 | dropZone (AirDrop half, Tray half) | while dragging |
| Agent waiting on you | 90 | compactWide, pink glow | until the session moves on |
| Meeting countdown | 80 | compactWide | from lead time (default 5 min) until 5 min after start |
| Charging, AirPods, screenshot, agent done, welcome, track change | 70 | peek | 2.5 to 4 s |
| Timer | 60 | compact | until done |
| Download | 50 | compact with ring | while in progress |
| Screen break countdown | 85 | compact | the last seconds before a break (section 5.1) |
| Screen break live activity | 35 | compact (eye, "12m") | while breaks are on and focusing (section 5.1) |
| Now Playing | 40 | compact | while playing, and 30 s after pause |
| Keep awake | 30 | compact | while on |

Ties go to the most recent. Transient items expire and hand the island back.

**Primary and child (round 7, 2026-10-01).** The arbiter returns the primary (above) plus at most one child for the circle beside the island (section 4.1). Ongoing activities can be children: Now Playing, the timer, keep awake, a download, the meeting countdown and the break live activity ("break.next"). Transient ones never are: peeks and notifications, the volume and brightness HUD, the drop target, agent alerts and the pre-break countdown. The child is the ongoing activity ranked right after the top ongoing one and of a different kind (`ActivityArbiter.child(now:)`): with music and the break live activity, music is the island and the break the circle; while something transient covers the island (a peek, the HUD) the child stays what it was instead of swapping to the covered activity. There is no child while the panel is open or the drop zone is up (`IslandStateMachine.child(_:)`).

### 4.5 The panel (expanded)

Header row: five tab icons (Now Playing, Calendar, Agents, Tray, Clipboard) on the left; keep awake menu (a sun, filled while on), a timer icon that opens the Timer page (the only way in; it has no tab icon), battery and settings gear on the right.

- **Now Playing (approved 2026-09-29, NotchView layout):** two cards side by side. Left, the media card: while playing, rounded artwork, title, artist, round previous / play-pause / next buttons, and a scrubber with elapsed and total time (clicking the artwork brings the source app forward); when nothing plays, "Nothing playing", "Start one, or play anything in a browser." and launch buttons for Music, Podcasts and TV. Right, the glance card, four rows: Keep Awake with a toggle and its state ("Until stopped" or time left); Up next with the next event that has not started yet (a meeting in progress is skipped), its title and "in N min", a Join button when it has a meeting link, otherwise an arrow that opens it in Calendar ("Nothing else today" when empty); CPU with a bar and percent; Memory with a bar and GB used. CPU and memory sample every 2 s only while this tab is visible. The header shows a battery glyph with percent (and a bolt when charging) left of the gear, on Macs with a battery.
- **Timer (approved 2026-09-29, NotchView layout):** one card. Idle: timer icon in an amber well, "Pick a length", preset pills 15m, 25m, 45m, 1h (selected pill amber); a tick ruler from 1 to 60 minutes with a tick per minute, a label every 5, ticks lit amber up to the selection with a gradient and dim after it, a small amber triangle under the selected minute; drag or scroll across the ruler to pick, snapping to whole minutes with a light trackpad tap (NSHapticFeedbackManager, .alignment) on each minute crossed; "Start Timer" amber pill button; big amber monospaced readout of the chosen length ("25:00"). Running: the title becomes "Ends at 10:42" (or "Paused" while paused), the lit part of the ruler drains toward zero as time passes, the readout counts down, and three buttons: Pause or Resume, "+5m", Cancel. Default length 25 min, remembered. Reached from the header timer icon, or by clicking the running timer in the island (no tab icon on the left; changed 2026-09-29). Hover-open and swipe-down keep opening on the last tab. At rest every tick is the same height; while the dial is dragged or scrolled, the tick under the marker grows to full height and its neighbours taper down gradually on both sides like a bell, the bump following the marker and springing back to uniform ticks about 0.35 s after the motion stops.
- **Calendar:** up to three events in 24 h that have not ended, from the calendars left on in Settings, Calendar (grouped by account; new calendars are on until turned off). Meetings in progress come first and stay until they end (2026-10-01, reversing 2026-09-29 for this tab only; Up next still skips them), those with a meeting link (Join) before those without, then by start time (Isaac 2026-10-01; meetings to come keep start time order) (`EventPicker.calendarTab`): "Now, until 3:30 PM" in place of the start time, a thin bar in the calendar color showing how much of the meeting has passed, and Join still there. Each row has calendar color, time, title and a Join button for Zoom, Meet, Teams, Webex and FaceTime links. Access prompt when not allowed.
- **Agents:** live Claude Code, Codex and Cursor sessions, newest first, each with name, source, state (working, waiting, idle, done) and time. Waiting rows show the message; clicking one brings the owning app (Terminal, iTerm, Cursor, VS Code, Claude desktop) forward. Footer: Codex 5 hour and weekly limits with reset times, and today's Claude token count. "Connect Claude Code" and "Connect Cursor" buttons when their hooks are not installed.
- **Tray:** split into two halves. Left: an AirDrop drop target (drop files, images or links, or drag a tray card onto it, to open the AirDrop picker). Right: dropped files, images, links and text plus new screenshots, as draggable cards, with in-progress downloads first (ring and speed). Card context menu: Open, Reveal in Finder, AirDrop, Copy, Remove.
- **Clipboard:** recent copies (text, links, images, files), click a row or its copy button to copy again (the button shows a checkmark for a moment), drag out, pin, delete, clear. Password managers and Keychain Access always ignored, plus a user list. Stored encrypted on disk.

### 4.6 Settings window (redesigned 2026-10-01: sidebar, roomy pages, live previews; replaces the 2026-09-28 tabs)

A standard macOS window titled "Island Settings", 780 x 580 pt (resizable, at least 720 x 520), opened from the gear in the panel header, from **Settings...** (Command-comma) in the Island menu bar icon, and by opening Island again (Spotlight, Finder). Opening it collapses the island. Every control writes its preference immediately; there is no Save button. Defaults are shown in brackets.

**Layout.** A System Settings style sidebar (`NavigationSplitView`, 208 pt: 200 pt plus the few points "Volume and brightness" needs to show whole), one row per page with its SF Symbol in white on a 22 pt rounded square of the page's tint. The detail is a scrolling page with 28 pt side padding and 24 pt between groups: a header (the icon in a 40 pt well, the title at 20 pt semibold, one sentence at 13 pt secondary saying what the feature does), then a live preview card where it helps, then titled groups of rows on one rounded background with hairlines between rows. Rows are at least 36 pt tall, title left and control right, with the caption that explains a row under it in 11 pt secondary (never a row of its own). Binary choices are switches; long lists (the calendar filter, ignored apps) get their own group. The page order, titles, icons, tints and sentences, and which page owns every preference, live in IslandCore (`SettingsPage`, `SettingsPage.placement(of:)`, exhaustive over `PrefKey`, tested).

**Live previews.** A dark card (rounded 12, 140 to 178 pt tall, dark in both appearances) showing a strip of menu bar with the island hanging from it, drawn with Island's real shapes and views (`IslandShape`, `IslandCutout`, `NotchEars`, `GenericCompactView`, `PeekView`, `HUDCompactView`, `AccessoryCompactView`, `DropTargetTile`, `MinuteRuler`, `BreakContent`, `GlowPulse`) and demo data, in the island's current metrics (the notch's flush form on a notched screen), at a reduced or enlarged scale. Previews never take input and never touch the live island. They animate only while their page shows and the window is visible and uncovered (occlusion state); otherwise they hold still on a representative frame. A line at the bottom of most cards says what is showing ("When the track changes").

| Page | Preview | Groups and controls |
|---|---|---|
| General | none | Startup: Open Island at login [off] (with "Approve Island in System Settings, Login Items." and Open Login Items while macOS waits for approval), Say hello at login and unlock [on]. Display: Show the island on: Main display / Built-in display / each connected display by name [Main display], Hide in full screen apps [on], Hide from screenshots and screen sharing [off]. Menu bar: Show Island in the menu bar [off] with its caption. Then Welcome tour (Show the welcome tour again) and Quit Island |
| Island | the island cycling compact (Now Playing), a long notification and the open panel, with the outline and glass as set; changing glass or the outline jumps to the panel, changing long titles to the notification | Opening: Open the panel on hover, not only on click [off], Hover delay slider 0 to 500 ms [100 ms] (dimmed while hover is off). Look: Thin outline around the island [off], Glass panel instead of black [off]. Notifications: Scroll long notification titles [on] ("When a title is too long for the pill, it scrolls. Turn this off to show only the icon."; off is Icon only) |
| Now Playing | the compact media capsule with its waveform; with Peek on, a track change peek now and then | Show what is playing [on], Peek when the track changes [on] |
| Calendar | the meeting countdown capsule, "in N min" following the lead time | Meeting countdown: Count down to meetings [on], Start before a meeting 1 to 30 min [5]. Access: allowed (green), off (Open System Settings), or not asked (Allow calendar access). Then one group per account with a colour dot and a switch per calendar, and the caption on what the filter covers |
| Agents | the "Claude needs you" notification with the pink glow | Sessions: Claude Code sessions [on], Codex sessions and limits [on], Cursor sessions [on]. Claude Code: Approval alerts and plan limits, Connect or Disconnect, with the caption on exactly what it edits; the note when Isaac has his own status line. Cursor: Cursor alerts, Connect or Disconnect, with its caption |
| Breaks | a small break screen (cup, message, countdown, Skip, +1m, +5m, the clock) beside the island's break capsule: the live minutes to the next break, then the countdown from the lead time | Screen breaks [on], then (dimmed while off) Schedule, Long breaks, Skipping, Smart pause, Time away, Before and after a break, Sounds, Break message: every control in section 5.1 |
| Timer and keep awake | the running timer capsule above a small minute dial set to the default length | Timer: Default length 1 to 60 min [25], the same length the Timer page remembers. Keep awake: where to start it (the header button; it has no setting) |
| Tray and clipboard | the drop zone, AirDrop and Keep in tray lighting up in turn | Tray: Offer the tray while dragging [on], New screenshots land in the tray [on], Show download progress [on]. Clipboard history: Keep what I copy [on], Keep history for 1 day / 1 week / 30 days / 90 days / 1 year [30 days]. Never keep copies from: the list with Remove, Add app..., and "Password managers and Keychain Access are always skipped." |
| Volume and brightness | the volume capsule, its level rising and falling | Show volume and brightness in the island [off], Hide the macOS overlay [off, only enabled when the first is on] with its caption. Permission: Accessibility, Allowed (green) or Grant Accessibility (opens System Settings, Privacy and Security, Accessibility) |
| Power and AirPods | AirPods Max in the chosen colour (Island's own render) with a battery ring, then a charging alert | Power: Plugging in, unplugging and low battery [on], Low battery at 5 to 50% by 5 [20%]. Headphones and accessories: when they connect [on], AirPods Max colour [Midnight] |
| About | none | Version, Build, Source (4th-street-agency/island, private), Show the welcome tour, and a credit: the spinning AirPods are Island's own renders (tools/airpods-renders) |

Offscreen check: `Island --render-settings <folder>` draws every page light and dark at 780 x 580, every page whole (light), and four pages in notch style, from the real window ordered in transparent (ImageRenderer cannot draw switches and pop ups). `island://debug?settings=show&page=<page>` orders the window in without activating Island, for a capture; `settings=close` closes it as its close button does.

The menu bar icon (SF Symbol `capsule.fill`) menu: Open Island, Hide Island / Show Island, Settings..., Quit Island.

## 5. Feature list (v1 is all of it)

1. Island window, shapes, motion, hover, press, click, swipes, click-through, display choice, follow screen changes.
2. Now Playing via MediaRemote (perl-loaded bridge): artwork, title, artist, progress, controls, pseudo waveform tinted from artwork, peek on track change.
3. Calendar via EventKit: next events, meeting countdown, Join links.
4. Claude Code: session list from `~/.claude/sessions`, waiting and done alerts from hooks (`Island --hook`), jump to owning app, 5 hour and weekly plan limits from the status line (`Island --statusline`), today's tokens from transcripts.
5. Codex: sessions and state from rollout files, 5 hour and weekly limits from `rate_limits`.
5a. Cursor (added 2026-09-28): agent sessions and notifications from Cursor hooks (`~/.cursor/hooks.json`, `version: 1`), installed only when Isaac clicks Connect Cursor, merge-safe with a backup, tagged `# island-cursor-inbox`, removed by Disconnect. Events used: `sessionStart`, `beforeSubmitPrompt` (working), `beforeShellExecution` and `beforeMCPExecution` (a command is about to run), `afterShellExecution` and `afterMCPExecution` and `postToolUse` (it ran), `stop` (`status` completed, aborted or error: done or failed peek), `sessionEnd` (remove). Cursor has no event for "waiting on your approval", so approval alerts are inferred: when a `before...Execution` event has no matching `after...` within 4 s, the session shows "Cursor may need you" with the pink alert; the matching `after...` event clears it. Island's hook only observes: it prints `{}` and never returns a `permission`, so Cursor's own approval behavior is unchanged. Clicking a Cursor alert brings Cursor forward (bundle id `com.todesktop.230313mzl4w4u92`). Cursor sessions are keyed by `conversation_id`; the project name comes from `cwd` or the first `workspace_roots` entry.
6. Tray: drag-in from anywhere, drag-out, AirDrop, reveal, remove; screenshots land in the tray (referenced, not moved).
7. Downloads: progress ring, bytes and speed for Safari, Chromium browsers (Chrome, Dia, Arc) and Firefox, done peek.
8. Clipboard history: text, links, images, files; encrypted; retention 1 day to 1 year (default 30 days); pins; ignored apps.
9. Volume and brightness HUD in the island; optional suppression of the system HUD (off by default). From 2026-09-29 suppression works by taking the volume, mute and brightness keys (event tap, needs Accessibility) and setting the level itself, because on macOS 26+ Control Center draws the overlay and OSDUIHelper is not involved. Without Accessibility the keys behave normally and the macOS overlay shows.
10. Power: plugged in, unplugged, low battery, full, low power mode.
11. Accessories: AirPods and other Bluetooth audio battery per bud and case on connect.
12. Keep awake (15 min, 1 h, 2 h, until stopped) and a countdown timer from 1 to 60 min with pause, resume and +5 min (Timer tab, section 4.5).
13. Welcome peek on launch and unlock.
14. Settings window (section 4.6), an optional menu bar icon (off by default; Settings, General has the toggle and Quit Island, and opening Island again opens Settings), launch at login, hide in full screen, hide from screen capture, glass mode, contrast outline.
15. Notch style on screens with a physical notch (section 4.1).
16. Screen breaks (approved 2026-09-30; replaces LookAway, section 5.1).

### 5.1 Screen breaks

Isaac's setup, and the defaults: a 45 second break after every 20 minutes of focused screen time, and every 4th break is a long one of 3 minutes.

- **Focused screen time** counts only while Isaac is using the Mac. No input for 2 minutes stops the count, and it simply holds from there: reading or watching is not being away. Being away counts only after the away threshold with no input (Settings, Breaks, Time away, "Count time away as a break after": 2, 3, 5 or 10 minutes, default 5, and never less than the upcoming break's own length, so a 3 minute long break still needs the full 5), or the same gap between ticks, asleep, or with Island closed. Away that long resets the count; once the count had reached at least half the interval, it also counts as having taken the break: the break number advances as if it happened and the run of skipped breaks clears. Away 30 minutes or more always clears that run (changed 2026-10-01, round 6: away used to mean as long as the break, 45 seconds, so reading reset the countdown constantly). The clock's progress (focus seconds, the upcoming break's number, the last break taken, the run of missed breaks, and a saved-at time) is written to the preferences every 15 seconds and on quit (`breaks.state.focus`, `.number`, `.lastTaken`, `.misses`, `.savedAt`, plus the existing day, snooze, skip and pause values); a relaunch or reinstall restores it when it was saved today and applies the time since as time away by the same rule, so the countdown survives restarts. A countdown or typing wait interrupted by a relaunch simply runs again.
- **Icons (round 8, 2026-10-01, Isaac: the eye "feels intense"):** breaks show a steaming cup, `cup.and.heat.waves.fill`, everywhere they appear: the countdown capsule and the live activity, the Break done and overtime pills, the Breaks page icon well and header button, the break screen and the Breaks page in Settings. Keep awake shows a sun instead of its cup, `sun.max` (filled, `sun.max.fill`, while on) in the header menu, the glance card row and its capsule, so the two never look alike. Both live in one place, `IslandSymbols`.
- **Live activity (round 7, 2026-10-01, Isaac: "can we add the timer count down as a live activity in the notch?"):** while breaks are on and focus is counting, the island carries a persistent activity "break.next" (screen break kind, priority 35, between keep awake and Now Playing, ongoing): compact with the steaming cup on the left and the minutes to the next break on the right, rounded up ("12m"; "45s" in the last minute), white, turning amber in the last minute (`BreakText.liveCountdown`, `liveCountdownIsUrgent`). Beside anything else ongoing, such as music, it becomes the child circle: its time left as text inside a ring of focus toward the next break ("12" with a small "m", "45" with a small "s" in the last minute, white, amber in the last minute, monospaced digits; the only child with text instead of its symbol, Isaac 2026-10-01) (`BreakScheduler.progressToBreak`). It is hidden while breaks are paused (meetings, full screen apps, a manual pause), during the pre-break countdown, which takes over, and during the break (`showsLiveCountdown`). It is sent only when its text, tint or ring (0.5% steps) change. Setting: Settings, Breaks, Before and after a break, "Show the countdown in the island" (`breaks.liveActivity`, on). Debug: `island://debug?breaks=live` replays it (merges into the island, splits out again 1.5 s later), or shows a 20 s stand-in when it is not showing.
- **Before a break:** 10 seconds before it, the island shows a compact countdown ("Break in 10", steaming cup symbol, amber) that ticks down; clicking it opens the Breaks page. If Isaac is typing or dragging when the break is due, it waits until 2 seconds pass with no key or drag input (at most 60 seconds).
- **Smart pause:** the count stops and a due break waits while (a) any app is using the microphone (meetings and calls), (b) a full-screen app is frontmost (video and games), or (c) Isaac paused breaks from the Breaks page (for 30 minutes, 1 hour, or until tomorrow). When a smart pause ends, a due break waits 1 more minute.
- **The break:** a full-screen window on every display fades in over 0.6 s above everything, over a dark blurred view of the desktop. Top center of every display (round 8, Isaac: "so I know what time it is"): the current time 40 pt from the top (below a MacBook's notch), 22 pt semibold at 70% white in the locale's short form ("10:42 AM"), and the date under it in 13 pt at 50% ("Thursday, October 1"), redrawn exactly on each minute (`BreakText.clock`, `clockDate`). Center: a steaming cup symbol, the message ("Look at something far away"; "Long break. Stand up and stretch." for long breaks), a large countdown (mm:ss, monospaced), and pill buttons: Skip, +1m, +5m. Skip depends on enforcement: Casual shows it at once; Balanced (default) shows it after 5 seconds, filling in as a ring; Hardcore hides it. +1m and +5m postpone the break (they count as snoozes, limited per day; unlimited by default). Pressing Escape twice within 1 second skips when skipping is allowed. When the countdown ends the window fades out over 0.6 s, the count resets, and a "Break done" peek shows briefly.
- **Overtime nudge:** after 2 skipped or postponed breaks in a row, a peek says "No break for Nm" (shortened 2026-10-01 so it fits the notch pill's left ear).
- **Breaks page** (panel, reached from a steaming cup icon in the header next to the timer icon, no tab icon on the left; clicking the pre-break countdown also opens it). Same card style as the Timer page: steaming cup icon, "Break starts in" (or "Paused: in a meeting", "Paused: full screen app", "Paused for 1 h"), a big countdown to the next break, pill buttons Start break, +1m, +5m, +15m, and three rows: Current focus time ("30 mins"), Upcoming break ("Short · 45 secs" or "Long · 3 mins"), Breaks skipped today. A Pause or Resume pill (Pause offers 30 min, 1 h, until tomorrow).
- **Settings, Breaks page** (grouped as Schedule, Long breaks, Skipping, Smart pause, Time away, Before and after a break, Sounds, Break message; section 4.6): Screen breaks on/off; Show breaks after (5 to 90 min, 20); Break duration (15 s to 5 min, 45 s); Long breaks on/off, every Nth break (2 to 10, 4), long break duration (1 to 15 min, 3); Enforcement Casual / Balanced / Hardcore (Balanced); Snoozes per day (1, 2, 3, 5, 10, Unlimited); Double Escape skips (on); Smart pause: wait for typing to finish (on), meetings and calls (on), full-screen apps (on); Time away: Count time away as a break after 2, 3, 5 or 10 minutes (5); Show the countdown in the island (on); Countdown before a break (0, 5, 10, 15 s; 10); Overtime nudge (on); Sounds on break start and end (off, system sounds); Break message (text, default "Look at something far away").

## 6. Architecture

SwiftPM package with four targets:

- **IslandCore** (library, pure Swift, no AppKit UI): metrics, springs, activity model and arbiter, island state machine, all parsers and stores (Now Playing wire format, meeting links, event picking, hook lines, session files, Codex rollouts, token ledger, hook installer, tray store, download and screenshot classification, clipboard filter and encrypted store, Bluetooth and power parsing, timers, swipe classification, tint math). Everything here is unit tested.
- **IslandMediaBridge** (Objective-C dynamic library): loaded by `/usr/bin/perl`, talks to MediaRemote, streams JSON lines on stdout, takes commands on stdin, exits when stdin closes.
- **Island** (executable): AppKit app shell (`NSApplication`, accessory policy), one borderless non-activating `NSPanel` hosting SwiftUI, feature monitors that turn system events into `ActivityUpdate`s, the panel views, Settings, menu bar item. `Island --hook` is a CLI mode used by the Claude Code hook.
- **IslandCoreTests**: Swift Testing suites.

Data flow: monitors publish `ActivityUpdate` into an `ActivityHub`. `AppModel` applies them to `ActivityArbiter`, asks `IslandStateMachine` for the shape, and changes `shapeKind` inside `withAnimation(IslandMotion.spring(from:to:).animation)`. Views read feature objects directly for panel content.

The window is a fixed 640 x 360 pt transparent canvas at `mainMenu + 3` level, joined to all Spaces, stationary, allowed over full screen apps. It ignores mouse events except while the pointer is over the island's current shape, which a global and local mouse monitor decides.

## 7. Permissions and privacy

| Permission | Why | When asked |
|---|---|---|
| Calendars (full access) | read events | first launch with Calendar on |
| Desktop folder | new screenshots | first launch with Screenshots on |
| Downloads folder | progress | first launch with Downloads on |
| Bluetooth | AirPods battery | first launch with Accessories on |
| Accessibility | take the volume and brightness keys to hide the macOS overlay | only when Isaac turns on Hide the macOS overlay, from a button in Settings, Volume and brightness |

Accessibility only for the key tap above; no Screen Recording, no network. Clipboard and tray data stay under `~/Library/Application Support/Island/`. Clipboard history is AES-GCM encrypted with a key file (0600) in that folder, not the Keychain, because ad-hoc builds would trigger a Keychain prompt on every rebuild. Island only edits `~/.claude/settings.json` when Isaac clicks Connect, backs it up first, touches only entries tagged `# island-agent-inbox`, and removes them on Disconnect.

## 8. Verification approach

- `swift test` covers IslandCore.
- `scripts/build-app.sh` builds and signs `build/Island.app`; `scripts/install.sh` installs and relaunches.
- Debug URLs force any state for inspection without waiting for real events: `island://debug?shape=expanded&tab=agents`, `island://debug?demo=meeting` (and `agent`, `download`, `hud`, `peek`, `timer`, `clear`).
- `scripts/snap.sh <name>` captures the canvas region of the main display to `build/snaps/<name>.png` for visual checks.
- Budget: under 1% CPU at idle with music paused.

## 9. Out of scope for v1, and open decisions

- **Claude plan limits (5 hour and weekly): decided 2026-09-28, use the Claude Code status line.** Claude Code passes `rate_limits.five_hour` and `rate_limits.seven_day` (`used_percentage`, `resets_at`) to status line commands. Island installs `Island --statusline` alongside its hooks (never replacing a custom status line), records the numbers, and prints "model · 5h N% · week N%". Terminal sessions refresh the numbers; the Claude desktop app may not run status lines. When no numbers exist, the footer shows today's token count. No credentials are read.
- **"Which app is draining the battery."** Needs energy sampling; low value in clamshell on AC. Deferred.
- **Live audio waveform.** Needs audio capture permission. v1 uses a playback-driven animated waveform.
- **Lock screen widgets, weather, focus modes, hourly chime.** Alcove extras outside NotchView's feature set. Deferred.
- **Removing NotchView's existing hook** from `~/.claude/settings.json` is Isaac's call; Island leaves it alone.
