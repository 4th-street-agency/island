#!/bin/bash
# The Mic button check (2026-12-28): records a real clip, presses Mic at 3 s and 7 s, stops at 12 s, then prints the
# video's and the sound's lengths next to the recorder's log. IT RECORDS THE ROOM: run it only with the person at the
# Mac there and agreeing. Needs a build of fix/mic-toggle-segments (the `record=mic` debug route). Reads the clip with
# clip-info.swift (AVFoundation), so ffmpeg is not needed.
# The microphone starts off; AUDIO=true adds system audio; FLICKER=0 leaves the screen still (no frames between changes). Your recording settings are put back afterwards.
# It waits until the Mac has been idle for 40 s; WAIT=0 starts at once.
set -u
cd "$(dirname "$0")"; D="$(mktemp -d)"; B=com.4thstreet.island
for t in flicker clip-info; do swiftc -O $t.swift -o "$D/$t" 2>/dev/null || { echo "cannot build $t"; exit 1; }; done
idle(){ echo $(( $(ioreg -c IOHIDSystem | awk '/HIDIdleTime/{print $NF; exit}') / 1000000000 )); }
o(){ open -g "island://debug?$1"; }
logs(){ /usr/bin/log show --last "$1" --info --style compact --predicate 'process == "Island" AND subsystem == "com.4thstreet.island" AND category == "record"'; }
WAIT="${WAIT:-40}"
for i in $(seq 1 340); do [ "$(idle)" -ge "$WAIT" ] && break; sleep 5; done
[ "$(idle)" -ge "$WAIT" ] || { echo "never idle"; exit 3; }
find "$TMPDIR" -maxdepth 1 -name '*.mp4' -mmin -1 | grep -q . && { echo "a recording is running"; exit 4; }
keys="record.microphone record.systemAudio"
defaults export $B "$D/before.plist"
restore(){ for k in $keys; do v=$(/usr/libexec/PlistBuddy -c "Print :capture.$k" "$D/before.plist" 2>/dev/null) || { defaults delete $B "capture.$k" 2>/dev/null; continue; }
  defaults write $B "capture.$k" -bool "$v"; done; }
trap restore EXIT
defaults write $B capture.record.microphone -bool false; defaults write $B capture.record.systemAudio -bool "${AUDIO:-false}"
touch "$D/start"; [ "${FLICKER:-1}" = 0 ] || "$D/flicker" 105 105 20 &
o "record=toggle&x=100&y=100&w=640&h=400"
for i in $(seq 1 40); do logs 10s | grep -q "record.started" && break; sleep 0.2; done
logs 15s | grep -q "record.started" || { echo "FAIL: no record.started. Island may lack Screen Recording permission (System Settings, Privacy and Security)."; o "record=toggle"; exit 6; }
sleep 3; o "record=mic"; sleep 4
logs 6s | grep -q "record.microphone" || echo "WARN: no record.microphone after the first press. Microphone access may be missing, or a macOS prompt is waiting."
o "record=mic"; sleep 5; o "record=toggle"; sleep 8
logs 60s | grep -E "record\.|recording" | cut -c12-23,60-260
FILES=$(find "$HOME/Library/Application Support/Island/Tray" -name "*.mp4" -newer "$D/start")
echo "files: $(printf '%s' "$FILES" | grep -c . | tr -d ' ') (expected 1)"
[ -n "$FILES" ] || { echo "FAIL: no clip reached the tray"; exit 7; }
printf '%s\n' "$FILES" | while read -r V; do "$D/clip-info" "$V"; done
echo "Expected: one file; its length within 0.5 s of record.started to the stop, less the switchMs values; no"
echo "record.endedEarly; pictures decode every half second; microphone sound from about 3 s to 7 s, quiet outside it."
