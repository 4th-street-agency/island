# Live checks

Things unit tests cannot see: what macOS really does with a recording. Run them on the Mac that has Island installed,
while nobody is using it.

| File | What it does |
|---|---|
| `markup-recording.sh` | Records a real clip while live markup draws twice, then prints the video's length next to the recorder's log. |
| `markup-debug.patch` | Two debug commands the script needs, to start drawing without a key press. Never commit the change it makes. |
| `mic-recording.sh` | Records a real clip, presses Mic at 3 s and 7 s, then prints the video's and the sound's lengths. Records the room: only with the person at the Mac agreeing. |
| `clip-info.swift` | Reads a clip with AVFoundation: length, the video's edits, whether a picture decodes every half second, loudness per second for each sound track. No ffmpeg needed. |
| `segment-probe.swift` | One stream, two recording output swaps around a configuration change, as the Mic button does. No microphone. |
| `recorder-probe.swift` | Six small recordings at once, each with a different change at 2 s. Shows which changes end the file early. |
| `windows.swift` | Lists Island's windows on screen, with level and sharing, plus the pointer and the app in front. |
| `flicker.swift` | A small colour changing square, so a still screen still produces video frames. |

To run the markup check:

    git apply tools/live-checks/markup-debug.patch
    scripts/install.sh
    tools/live-checks/markup-recording.sh
    git checkout -- Sources && scripts/install.sh

The clip lands in Island's tray. The microphone and system audio are off for it, and your recording settings are put
back afterwards. `AUDIO=true` adds system audio; the microphone is always off. Last run
2026-12-28 with system audio: 11.5 s recorded, 11.6 s of video, 11.5 s of sound.

`recorder-probe.swift` result on macOS 27.3 (26C62), stopped at 6 s: no change 6.03 s, same settings sent again 6.08 s,
pointer hidden 2.04 s, pointer hidden with system audio on 2.16 s, system audio turned off 2.19 s. Any real settings
change ends the file, with no error; Apple's `SCStream.h` says so. Its filter case re-sends the same filter, so it proves nothing about filters; the
real recording on 2026-12-28 (six filter updates, 12.99 s recorded, 12.99 s of video) is the evidence for those.

The Mic button check (2026-12-28) needs a build of the fix, which has the `record=mic` debug route:

    scripts/install.sh
    tools/live-checks/mic-recording.sh

Not run yet. It must give one file, as long as the recording less the logged `switchMs` gaps, with no
`record.endedEarly` in the log.
