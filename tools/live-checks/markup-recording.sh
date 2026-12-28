#!/bin/bash
# Records a real clip while live markup draws twice, then compares the video's length with the recording's and looks
# for the label in the frames. Needs a build with markup-debug.patch applied (see README.md) and ffmpeg.
# AUDIO=true records system audio too; the microphone is always off.
# It takes the keyboard and pointer for about 12 s, so it waits until the Mac has been idle for 40 s.
# WAIT=0 starts at once: only when the person at the Mac has agreed to keep their hands off.
set -u
cd "$(dirname "$0")"; D="$(mktemp -d)"; B=com.4thstreet.island
for t in windows flicker; do swiftc -O $t.swift -o "$D/$t" 2>/dev/null || { echo "cannot build $t"; exit 1; }; done
idle(){ echo $(( $(ioreg -c IOHIDSystem | awk '/HIDIdleTime/{print $NF; exit}') / 1000000000 )); }
o(){ open -g "island://debug?$1"; }
logs(){ /usr/bin/log show --last "$1" --info --style compact --predicate 'process == "Island" AND subsystem == "com.4thstreet.island" AND category == "record"'; }
WAIT="${WAIT:-40}"; BACK=$(( WAIT < 8 ? WAIT : 8 ))
for i in $(seq 1 340); do [ "$(idle)" -ge "$WAIT" ] && break; sleep 5; done
[ "$(idle)" -ge "$WAIT" ] || { echo "never idle"; exit 3; }
find "$TMPDIR" -maxdepth 1 -name '*.mp4' -mmin -1 | grep -q . && { echo "a recording is running"; exit 4; }
read -r mx my < <("$D/windows" | sed -n '1s/mouse \([-0-9]*\),\([-0-9]*\).*/\1 \2/p')
# A 900 x 500 area around the pointer, inside a 2560 x 1440 main display. Change the limits for another screen.
x=$((mx-450)); y=$((my-250)); [ $x -lt 0 ] && x=0; [ $y -lt 0 ] && y=0; [ $x -gt 1660 ] && x=1660; [ $y -gt 940 ] && y=940
keys="record.microphone record.systemAudio markup.tool markup.color markup.keep lastArea"
defaults export $B "$D/before.plist"
restore(){ o "markup=close"; for k in $keys; do v=$(/usr/libexec/PlistBuddy -c "Print :capture.$k" "$D/before.plist" 2>/dev/null) || { defaults delete $B "capture.$k" 2>/dev/null; continue; }
  case $k in lastArea|markup.tool) defaults write $B "capture.$k" -string "$v";; markup.color) defaults write $B "capture.$k" -int "$v";; *) defaults write $B "capture.$k" -bool "$v";; esac; done; }
trap restore EXIT
defaults write $B capture.record.microphone -bool false; defaults write $B capture.record.systemAudio -bool "${AUDIO:-false}"
touch "$D/start"; "$D/flicker" $((x+5)) $((y+5)) 26 &
o "record=toggle&x=$x&y=$y&w=900&h=500"
for i in $(seq 1 40); do logs 10s | grep -q "record.started" && break; sleep 0.2; done
sleep 1; [ "$(idle)" -ge "$BACK" ] || { echo "someone is back"; o "record=toggle"; exit 5; }
o "markup=tmp-rect"; sleep 1; o "markup=tmp-rect"; sleep 0.6; echo "label up:"; "$D/windows" | grep "layer 101"
sleep 1.5; o "markup=sample"; sleep 1; o "markup=close"; sleep 0.8; o "markup=ring"; sleep 0.6; o "markup=close"; sleep 0.8
o "markup=tmp-rect"; sleep 1; o "markup=sample"; sleep 0.6; o "markup=close"; sleep 1.2; o "record=toggle"; sleep 3
V=$(find "$HOME/Library/Application Support/Island/Tray" -name "*.mp4" -newer "$D/start" | head -1)
logs 60s | cut -c12-23,60-200
echo "video: $(ffprobe -v error -select_streams v -show_entries stream=duration -of csv=p=0 "$V") s   $V"
echo "sound: $(ffprobe -v error -select_streams a -show_entries stream=duration -of csv=p=0 "$V") s"
echo "It must match the time from record.started to the stop within half a second."
