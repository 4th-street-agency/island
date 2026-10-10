# Break muffle: music goes underwater during a break

Date: 2026-10-09. Status: draft for Isaac's review.

## Why

Today a break pauses the Now Playing app and plays it again afterwards. Isaac wants the music to carry on through the
break, quieter and muffled as if heard from underwater, then come back up when the break ends.

## What Isaac decided (2026-10-09)

- Everything other apps are playing is muffled, not only the music app (so a video in a browser is covered too).
  Island's own sounds are not.
- Starting strength: about 35% volume and heavy muffling, tuned by ear afterwards with a debug route.
- The permission is Isaac's to grant: Island never changes it for him.
- Built after the break backgrounds (2026-10-09-break-backgrounds-design.md).

## Scope

In: the muffle for the length of a break; the setting with three choices; the fallback to pausing; the permission
prompt and its status row on the Breaks page; a debug route.

Out: muffling for anything other than a break (timers, calls, focus); per-app choices; an equaliser or user-tunable
effect; muffling the break's own start and end sounds.

## How it works

macOS 14.2 and later let an app tap the audio other processes play (`AudioHardwareCreateProcessTap`). For the length
of a break, Island:

1. creates a private tap of the processes playing when the break starts (`CATapDescription`, a stereo mixdown of
   those processes, never Island), with `muteBehavior` set to muted-when-tapped, so the original sound stops reaching
   the speakers while Island holds the tap. (Amended 2026-10-09: a global tap could not reliably exclude Island's
   own output, which would feed back into itself. Audio that starts during a break plays unmuffled.);
2. creates a private aggregate device whose main sub-device is the current default output, with the tap as its input;
3. in that device's IO callback, runs the tapped audio through the effect and writes it to the output;
4. at the end of the break, runs the effect back out, then destroys the device and the tap, which hands the original
   audio straight back.

The tap belongs to Island's process, so if Island quits or crashes mid-break macOS stops muting the original audio by
itself.

### The effect

| Stage | Detail |
|---|---|
| Low-pass | Two cascaded biquad low-pass filters (24 dB per octave), cutoff 500 Hz at full strength, Q 0.9 |
| Wobble | The cutoff drifts ±12% on a 0.25 Hz sine, for the slow sway of water |
| Echo | One feedback comb, 37 ms, feedback 0.3, mixed in at 15% |
| Volume | Gain 0.35 at full strength |

All four are constants in `UnderwaterProfile` (IslandCore), so tuning after Isaac listens is a one-line change.

### Timing

- Going under: when the break screen appears, over 1.5 s. The cutoff moves from 20 kHz to 500 Hz on an exponential
  curve (even to the ear) and the gain from 1 to 0.35 on a linear one.
- Coming up: when the break ends (taken, skipped or snoozed), the same in reverse over 1.5 s, then the tap is
  released. A call that ends the break pauses the Now Playing app first, then comes up, so the music never returns into the call (Isaac 2026-10-10, B).
- Every parameter change is smoothed per sample, so nothing clicks.
- If nothing other than Island is sending audio to an output when the break starts, nothing is tapped.

### Output device changes

If the default output changes during a break (AirPods connect or disconnect), Island rebuilds the aggregate device on
the new output at the current strength. If that fails, it releases the tap so the audio plays normally, and the break
continues.

## The setting

Breaks page: "During a break, music", a picker with "Muffle" (default), "Pause" and "Keep playing" (`breaks.music`).
It replaces the "Pause music during breaks" switch; an existing `breaks.pauseMedia` set to off becomes "Keep playing".

- Muffle: as above. If the permission is missing or the tap fails, that break pauses the Now Playing app instead,
  exactly as today.
- Pause: today's behaviour, unchanged (including not playing again after a call ended the break).
- Keep playing: nothing happens to the audio.

## The permission

- Info.plist gains `NSAudioCaptureUsageDescription`: "Island lowers and muffles what is playing during your screen
  breaks."
- The first break with Muffle chosen asks macOS for the permission, which shows its prompt. Isaac answers it.
- Whether the permission is in place is read by checking that the tap delivers sound: if the tap's first second of
  input is all silence while the Now Playing app reports it is playing, the permission is treated as missing; Island
  releases the tap and pauses instead for that break. Silence with nothing playing in Now Playing is an app holding a
  silent output open (Electron helpers do), so Island just lets go. (Amended 2026-10-09.)
- The Breaks page shows a status row under the picker when Muffle is chosen: "Allowed" or "Not allowed, breaks pause
  music instead" with an "Open Privacy & Security" button that opens the Screen & System Audio Recording pane.

## Debug

`island://debug?breaks=muffle&seconds=10` muffles for that long without a break, going under and coming up as a break
would, for tuning by ear.

## Architecture

| Unit | Where | Responsibility |
|---|---|---|
| `UnderwaterProfile` | IslandCore | The effect's constants and the strength curve: cutoff and gain at a point in a ramp |
| `Biquad` | IslandCore | RBJ low-pass coefficients and a per-channel filter state; pure and tested |
| `UnderwaterDSP` | IslandCore | The low-pass pair, the wobble, the comb and the gain over a buffer, with smoothing |
| `BreakMusicPolicy` | IslandCore | The setting, the permission state and whether anything is playing, to muffle, pause or nothing; the old pref's migration |
| `AudioMuffler` | Island | The process tap, the aggregate device, the IO callback, the ramps, output device changes, the silence check |
| `BreaksFeature` changes | Island | Asks the policy at break start and end and drives `AudioMuffler` or the existing pause |
| Breaks settings changes | Island | The picker and the permission row |

## Errors and edge cases

- Tap or aggregate creation fails: release whatever was made, pause instead, log the OSStatus.
- The permission is revoked during a break: the tap goes silent; Island releases it at the end of the break as usual.
- A break ends while going under: it starts coming up from the current strength, not from full.
- Two breaks never overlap, but a practice break while one is running is refused, as today.
- Island quits during a break: the tap dies with the process and the original audio returns at once.

## Testing and verification

- IslandCore tests first: the biquad's response (100 Hz within 1 dB, 5 kHz at least 30 dB down with two stages at
  500 Hz), its stability at 44.1 and 48 kHz; the strength curve at 0, 0.75 and 1.5 s both ways; reversing mid-ramp;
  the policy's outcomes for every setting, permission state and playing state; the old pref's migration.
- Plan task 2 (after the pure DSP) is a probe on Isaac's Mac before the rest is built: a tap of a playing track through the effect to the
  MacBook speakers, the Studio Display speakers and AirPods, checking that the original is muted while tapped, that
  the extra latency is under 100 ms on wired outputs, and that quitting Island mid-tap returns the audio.
- On the Mac: the debug route with music playing; the CPU use of the IO callback measured with `top` (target under 2%
  of one core); a break taken, skipped and ended by a call.
- Isaac's listening pass sets the final strength.

## Risks

- The tap API is young. Its behaviour on Isaac's macOS (27) is proven in task 1 before anything else is built.
- Bluetooth outputs add latency on the tapped path. A muffled sound hides some of it; task 1 measures it.
- The permission has no direct check, so the silence check is the signal; a silent track at break start reads as
  "not allowed" for that one break, which only means that break pauses instead.
