# Trackpad full range and native OSD: design

Date: 2026-12-13. Branch `feat/trackpad-full-range-osd` (off main 69b58ea). Builds on `2026-12-13-trackpad-edge-controls-design.md` including its Force gate section; everything there holds unless this changes it.

## Intent

Isaac (2026-12-13 8:43 PM): "The force press build works pretty well. The only thing I would add is that the full range of the trackpad maps directly to the full range of either sound or screen brightness. Right now it covers maybe 80% of the range. Also there's no visual feedback when doing this slide so it should trigger the Mac OS like brightness or sound modals"

Success: once a slide is armed and engaged, the finger at the bottom of the pad gives exactly 0 and at the top exactly 100, and while sliding macOS's own volume or brightness overlay shows the level. If the native overlay cannot be shown, Island's own HUD shows it instead.

## Decisions and why

1. **Absolute position mapping.** Once engaged, level = (y - lo) / (hi - lo), clamped to 0...1, with lo = 0.04 and hi = 0.96 of pad height. The old mapping was relative (start level plus travel times sensitivity), so the reachable range depended on where the finger landed: landing at the bottom with the level at 50% can never reach 0. That is the "covers maybe 80%" complaint, and "maps directly" is what Isaac asked for. A probe showed fingers reach y 0.000 to 1.000 along the edge, so the 0.04 dead bands make 0 and 100 easy to hit without pressing into the frame.
2. **Ease in, then follow.** Jumping straight to the finger's level at engage can change volume abruptly (a hearing risk). The applied level eases from the system level read at engage to the finger's mapped level over 150 ms (smoothstep), and from then on follows the finger directly. The ease target follows the finger during those 150 ms. A lift during the ease keeps the level reached; it never jumps to the target.
3. **Sensitivity is removed.** With absolute mapping it has no meaning. The Sensitivity row, its PrefKey `trackpad.sensitivity` and `TrackpadOptions.sensitivity` go. A value already stored under `trackpad.sensitivity` is left in UserDefaults and never read, which is harmless.
4. **Native overlay first, Island HUD as fallback.** While sliding, Island shows the system's own volume or brightness overlay through a small protocol, `VolumeBrightnessOSD`. The native implementation is loaded at runtime (dlopen and the Objective-C runtime, checked with `responds(to:)` before any call), so missing symbols mean "unavailable", never a crash. When it is unavailable, fails, or the system overlay is paused by `SystemHUDSuppressor`, Island's own HUD (`HUDFeature.showIslandChange`) shows the level. After 3 failures in a row native is not tried again until relaunch.
5. **Fix Island's HUD during slides.** Today `showIslandChange` is called on every slide step yet nothing appears. The root cause is found by a separate investigation (`~/Projects/_artifacts/island-trackpad-ref/osd/REPORT.md`) and fixed here, so the fallback works.

## Values

| Name | Value |
| --- | --- |
| Dead band, bottom (lo) | 0.04 of pad height |
| Dead band, top (hi) | 0.96 of pad height |
| Ease from system level to finger | 150 ms, smoothstep |
| Overlay update rate | at most 30 per second (interval 1/30 s), last level always shown |
| Native failures before giving up for the session | 3 in a row |
| Brightness target | the active built in display, else the main display (unchanged) |

Unchanged: landing band 0.12 to 0.88 (a slide still starts away from the corners), the 0.04 engage travel from the arm point, the force gate, the write step `TrackpadLevel.applyStep` (0.002). Sliding up to a level above 0 still unmutes, now judged by the level rising rather than by travel.

## Settings change

- Trackpad page: the Sensitivity slider is removed. Remaining controls unchanged (four toggles, Edge width, Press firmness, the Accessibility row). The demo is unchanged apart from no longer taking a sensitivity.
- `SettingsPage.trackpad` owns six control keys instead of seven.

## OSD approach and fallback

- Every applied level is recorded with `HUDFeature` as Island's own change (so its CoreAudio listener and brightness poll do not show it a second time), whether or not an overlay is shown for it.
- Overlay updates are throttled to 30 per second and show the eased level that was just applied. When the slide ends, any level not yet shown is shown once.
- Route per update: native when it loaded, the system overlay is not paused, and it has not failed 3 times in a row; otherwise Island's HUD. A native call that reports failure falls back to Island's HUD for that update.
- The Mute corner tap uses the same presenter, so its feedback matches a slide.
- The concrete native class, selector and arguments on macOS 27.2.1 come from the investigation report above.

## Non-goals

- No change to the force gate, the zones, the corner taps' gestures, the media keys or the HUD's own key handling.
- No relative mode or sensitivity option kept alongside absolute mapping.
- No new UI text; not in the welcome tour.

## Unverified on hardware (until Isaac tries it)

- That 0.04 and 0.96 feel right on the built in trackpad and a Magic Trackpad, and the Magic Trackpad also reaches y 0 and 1.
- That 150 ms feels like no jump and not like lag.
- That the native overlay call from the report draws on macOS 27.2.1, on the built in display, at 30 updates per second, with no flicker, and whether it draws while "Hide the macOS overlay" is on.
- That the HUD fix makes Island's HUD appear during slides when native is unavailable.
- That no double feedback appears (native overlay plus Island HUD) for a slide.
