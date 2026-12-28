# Island versions

Each tagged version, newest first. Tester disk images are attached to the matching GitHub release
(github.com/4th-street-agency/island/releases), built with `scripts/package.sh` and published with
`scripts/release.sh`. Island needs macOS 15 or later. Test builds are not notarized: testers use Open Anyway in
System Settings, Privacy and Security.

## Unreleased

- Answer Claude Code permission prompts from the island. When a session asks to run a command or change a file, a card
  shows the project, the tool and what it wants to do, with Allow, Deny and Jump, plus Allow for this session when
  Claude Code offers one, with a line that says all of what that would allow (when it is too long to show, the button
  is left out). The card grows for a long command, the pointer shows all of it, and one too long to send says it was
  cut. When there is more to see, such as the text of an edit, the card says the details are in Claude Code. Click the
  card outside its buttons, or open it from its menu bar icon, then press Y, S or N to answer from the keyboard. The
  letters show on the buttons while the keys work, and a click anywhere else turns them off. The prompt in Claude Code still works, and whichever you
  answer first wins. Claude's own questions and plans are still answered in Claude Code. Runs nobody is watching, such
  as `claude -p`, are never held up.
- The same buttons lead the Agents page. With only the edge rail (a MacBook on its own), a prompt shows as a hand in
  the menu bar, and one click opens the rail's Agents card with the buttons.
- Tooltips in the island and the edge rail now show while another app is in front.
- Answering from the island is on when you connect Claude Code. If you connected before this version, turn on Answer
  permission prompts in Island in Settings, Agents.

## 0.10.16 (2026-12-22)

- Clicking the recording item in the menu bar now stops the recording and keeps it. Before, it opened controls that
  only the island at the top can show, so with just the edge rail (a MacBook on its own) nothing happened.

## 0.10.15 (2026-12-21)

- Dictating to Claude, in the desktop app or Claude Code, no longer pauses breaks as a call. If you have changed the
  Never count as a call list in Settings, Breaks, add Claude there.
- A call pause no longer outlasts the call when an app still claims the microphone after hanging up. If no
  microphone is running at all, Island counts nobody as recording, and it checks again every 5 seconds.

## 0.10.14 (2026-12-17)

- Pause on the Breaks page now pauses for the rest of the day in one click, until 5:00 the next morning. Right-click
  it to pause for 30 minutes or 1 hour instead. Resume brings breaks back at any time.

## 0.10.13 (2026-12-17)

- Siri listening for "Hey Siri" no longer counts as a call. It records in the background with no microphone
  indicator, and breaks stayed paused while it did. The call pause log now names a macOS service by its program
  instead of a process number.
- Trackpad controls: slide one finger along the right edge of the trackpad for volume and the left edge for
  brightness, with optional corner taps for Play/Pause and Mute. Turn it on in Settings, General, Features, then set
  it up on the new Trackpad page.
- Trackpad controls now wait for a deep press. Press firmly in an edge or corner until you feel a click, then slide.
  Light touches and normal clicks near the edges work as before, and the pointer stays put while a gesture runs.
  Choose how firm in Settings, Trackpad, Press firmness. Holding back the click needs Accessibility. The Trackpad
  page also shows a demo that follows your settings.
- Trackpad slides now cover the whole range. The level follows where your finger is on the edge, from the bottom of
  the trackpad for 0 to the top for 100, and eases in when a slide starts so it never jumps. While you slide, macOS
  shows its own volume or brightness overlay. The Sensitivity setting is gone.
- Trackpad window layouts. Rest two, three or four fingers and press deep twice to arrange the frontmost windows on
  the screen under the pointer: two side by side, three with one on the left half and two stacked on the right, or
  four in quadrants. Turn each on in Settings, Trackpad. Moving windows needs Accessibility.

## 0.10.12 (2026-12-10)

- Breaks can show your own photos. In Settings, Breaks, Break background, choose Your photos, then Favorites, an
  album or all photos. Island uses landscape photos only, skips screenshots, and never copies or changes them.

## 0.10.11 (2026-12-10)

- macOS's Now Playing service no longer counts as a call. It reads audio to draw the music waveform, which looks like
  recording, and held breaks paused for almost an hour while music played.
- An app whose name is only invisible characters is named by its bundle ID in the call pause log.

## 0.10.10 (2026-12-09)

- When breaks pause for a call, Island writes down why in `~/Library/Application Support/Island/call-pause.log`: the
  app using the microphone, the camera, a calendar meeting (never its title) or the 3 minute hold after one, then
  when the pause ends and how long it lasted.

## 0.10.9 (2026-12-09)

- The Agents usage footer now shows Antigravity's Gemini limits (5 hour and weekly) and Grok Bot's weekly plan
  usage. Antigravity's Claude and GPT allowance shows once it has been used. Island reads Antigravity with
  `agy usage` every 15 minutes, and once a minute while Antigravity is working, and reads Grok Bot's usage from what
  the app saved on this Mac. Each has its own switch in Settings > Agents.
- A screen that reports unusual menu bar areas no longer gets a notch of zero or negative width.

## 0.10.8 (2026-12-03)

- The headphones preview in Settings no longer crashes Island when its page was paused and shown again: the
  spin's frame stays in range even when the time it holds is before its start.

## 0.10.7 (2026-12-03)

- Dictation and voice assistant apps no longer pause breaks as a call. Settings > Breaks has a new list, Never
  count as a call, that starts with Murmur and Grok Bot; add or remove apps there.

## 0.10.6 (2026-12-02)

- Escape closes the capture overlay again when it was opened with both ⌘ keys. macOS kept the app in front, so
  Escape went to that app; the overlay now takes the keyboard without needing Island in front.

## 0.10.5 (2026-12-02)

- Capturing an area shows only the crosshair pointer: no guide lines across the screen and no magnifier.

## 0.10.4 (2026-12-02)

- A click on a screenshot's menu bar icon now reaches it: pressing the icon used to close the capture card and take
  the icon away before the click landed.
- Both Command keys pressed together can be a capture shortcut: press them while recording a shortcut in Settings,
  Capture. Outside Island it needs Accessibility, as the volume and brightness keys do.

## 0.10.3 (2026-11-25)

- Clicking a screenshot's menu bar icon opens that screenshot in the markup editor.

## 0.10.2 (2026-11-18)

- Any free side edge opens the rail, on every display Island shows on. A display that keeps its top island (an
  external monitor set to Top) gets a rail that opens only from a push on a side no other screen touches; nothing
  rests on its edge. Opening the rail there closes that display's island panel, and the other way round.

## 0.10.1 (2026-11-18)

- With live activities off, the resting tab is hidden whenever a free side edge can be pushed to open the rail. On a
  display with no free edge (screens on both sides, or the Dock on the only free side) the tab still shows.

## 0.10.0 (2026-11-18)

- **Edge rail for Macs with a native Dynamic Island.** macOS gives other apps no way into the native island, so on
  that display Island moves to a hover rail on the side of the screen. Its tab can be dragged to either side at any
  height.
- **Push the edge to open the rail.** Pushing the pointer against any free left or right edge opens the rail right
  there, with its first row under the pointer. Edges shared with another screen, and the Dock's side, never trigger.
- **Rings on the rail.** At rest the rail shows rings for music, a call and the next break, and hides when none is
  in use. A switch in Settings (Show live activities on the rail) turns them off, and the rail then rests as a slim
  tab.
- **Live activities in the menu bar.** On a rail display each live activity gets its own menu bar item (at most
  three, the most urgent rightmost). Ones the native island already shows are left to it.
- **Mark up a tray screenshot.** A screenshot from the tray opens in Island's markup editor instead of Preview.
- **Fixes.** Island's Settings and editor windows now show in captures. Short bursts of microphone use (macOS
  services do this) no longer pause breaks as a call. Settings menu pickers fit their content.

## 0.9.1 (2026-11-06)

- Focus changes show in the island.
- Brightness keys that arrive as key events are handled too.
- Breaks: full screen apps no longer pause them by default, and only the app in front counts. A paused break circle
  shows the pause sign. The count keeps running until a longer idle pause.
- Shared builds may use the microphone and camera.

## 0.9.0 (2026-11-03)

- **The island on every display.** Settings, Show the island on, has All displays; each display gets its own island
  sharing one state.
- **Clipboard search,** kind chips and keyboard picking in the Clipboard tab. Pinned images no longer count against
  the size cap, and rows whose files are gone grey out.
- **Breaks:** answer a call from the break screen, a countdown next to the pointer before a break, test the muffle
  from Settings, idle pause at 2 minutes, progress kept across midnight and time zones.
- A capture button in the panel header, and the capture menu drops from the island under the pointer.
- A display counts as full screen when its current Space is a full screen app's.
- Many stress test fixes: image and clipboard work moved off the main thread, recording recovery after a quit,
  VoiceOver can open the island, no Downloaded peek for a cancelled download.

## 0.8.0 (2026-10-27)

- **Screen recording.** Record the whole screen or an area from the capture menu or Option Shift 7, with a countdown,
  system audio, the microphone and a round camera bubble. While recording the island is a small pill with Mic,
  Camera, Discard and Stop. The finished recording lands in the tray and on the clipboard, with a card that plays it.
- A Screen recording group on the Capture settings page.

## 0.7.0 (2026-10-10)

- **Engraved break landscapes.** Twelve engraved landscapes behind the break screen, ink on light frosted glass,
  rotating per break. Choose the background in Settings; the slow zoom can be turned off.
- **The underwater muffle.** During a break the music is muffled (or paused, or left playing; your choice). A call
  that ends a muffled break pauses the music first.
- The break progress bar glides instead of stepping.
- Markup: each tool remembers its colour, width and style, the editor opens on the last tool, and there is a Select
  button with larger handles.

## 0.6.0 (2026-10-06)

- **Capture.** Screenshots of an area, a window or the screen, with a crosshair, magnifier and size label; a capture
  card in the island with Copy, Save, Open, Delete and drag out; pin a capture above other windows; Retake; a
  self-timer; shortcuts you can change in a new Capture settings page.
- **Annotate.** A markup editor for captures: arrows, shapes, text, pencil, pixelate and crop, with undo.
- **Tray stacks.** Screenshots taken within 2 minutes group into stacks; select several items to copy, remove or drag
  them together.
- **Feature switches.** Settings, General, Features turns off a feature and hides its tab, icons and settings page.

## 0.5.4 (2026-10-02)

- Every child circle's ring sits on its edge. The break circle shows 45s in the last minute.

## 0.5.3 (2026-10-02)

- A warm gradient app icon.
- Hovering over or swiping down on a live activity opens its tab.
- Breaks pause when you are idle instead of resetting, detect calls better and pause media during a break.
- Notification pills fit their content.
- Only one Island runs at a time, and only the installed copy registers the login item.

## 0.5.2 (2026-10-01)

- Headphones show their animated model from the first frame, never a placeholder symbol.

## 0.5.1 (2026-10-01)

- Headphones always show as the art and ring capsule, with the battery percentage inside the ring.
- AirPods art fits inside the capsule with a 15% inset, as on iOS.

## 0.5.0 (2026-10-01)

- **Settings redesign** with a sidebar, roomy pages and live previews.
- AirPods and Beats use macOS's own banner animations, with Island's own renders as the fallback; properly modelled
  renders.
- Headphones are announced the moment their audio output appears.
- The Calendar tab puts joinable meetings in progress first. Keep awake uses a bolt.

## 0.4.1 (2026-10-01)

- Island's own AirPods renders replace the borrowed ones everywhere.
- Meetings in progress stay in the Calendar tab with Join.
- Lower memory at launch.

## 0.4.0 (2026-10-01)

- First tester build: a disk image and a first run welcome tour.
- **Screen breaks:** 20 minutes of focus, 45 second breaks, a long break every fourth; a full screen break screen with
  Skip and snooze; a Breaks tab and settings.
- Notifications show as one line pills; long titles scroll or collapse to an icon.
- Choose which calendars Island reads.
- The menu bar icon is off by default; reopening Island opens Settings.
- No disk image is attached to this release: its AirPods videos were not Island's own.

## 0.3.0 (2026-09-29)

- Headphones with a battery connect as a compact capsule with one battery ring and a spinning AirPods render.
- The accessory peek names the device and its kind, and skips phones and watches.

## 0.2.0 (2026-09-29)

- The volume and brightness keys show Island's HUD instead of the macOS overlay on macOS 26 and later.
- Now Playing and Timer tabs in NotchView's style, with a glance card and a minute dial.
- A quick copy button on clipboard history rows.

## 0.1.0 (2026-09-28)

- The first version: a floating island at the top of the screen (a notch style on screens with a camera notch) with
  Now Playing, Calendar and a meeting countdown, a volume and brightness HUD, keep awake and a timer, the tray with
  drag in and drag out, AirDrop, clipboard history, power and AirPods battery peeks, and Claude Code, Codex and
  Cursor sessions with their approval alerts and usage.
