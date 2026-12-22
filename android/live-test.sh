#!/usr/bin/env bash
# 3.158: checks live playback on an Android TV emulator with real remote key presses and invented channels
# (live-test/make_streams.py, sent at live speed by live-test/server.py). Called by .github/workflows/live-tv.yml.
#  1. Audio and subtitles picker: offered only when the channel has a choice, picking works without reopening the
#     stream, captions inside the picture are found, and the choice is remembered on the next channel.
#  2. Pause and rewind (3.159): nothing saved until paused, carrying on, jumps, back to live, one connection, clean-up
#     after a crash or leaving, nearly full storage, and switched off.
# PASS/FAIL lines go to $OUT/result.txt; screenshots are for reading by eye. Usage: live-test.sh outdir [tracks|pause]
set -u
OUT="$1"
WHAT="${2:-tracks}"   # tracks, or pause
APP=ca.sunny9781.courtside
PORT=8090
HERE=http://10.0.2.2:$PORT
mkdir -p "$OUT"; : > "$OUT/result.txt"
FAILS=0

python3 android/live-test/server.py live-streams $PORT > "$OUT/server.txt" & SERVER=$!
trap 'kill $SERVER 2>/dev/null' EXIT
adb logcat -G 16M || true
adb install -r android/app/build/outputs/apk/sideload/debug/app-sideload-debug.apk

say() { echo "$1" | tee -a "$OUT/result.txt"; }
key() { adb shell input keyevent "$1"; sleep "${2:-1}"; }
shot() { adb exec-out screencap -p > "$OUT/$1.png"; }
logs() { adb logcat -d -s TVTEST:D; }
tracks() { logs | grep -o 'tracks audio=.*' | tail -1 | tr -d '\r'; }
live() { logs | grep -o ' live [A-Z].*' | tail -1 | tr -d '\r'; }
opened() { curl -s localhost:$PORT/count | python3 -c "import json,sys; print(json.load(sys.stdin)['opened'].get('$1',0))"; }
has() {   # has <name> <text that must be there> <got>
  if echo "$3" | grep -qF -- "$2"; then say "PASS $1"; else say "FAIL $1: wanted '$2' in '$3'"; FAILS=$((FAILS+1)); fi; }
hasnt() { if echo "$3" | grep -qF -- "$2"; then say "FAIL $1: '$2' in '$3'"; FAILS=$((FAILS+1)); else say "PASS $1"; fi; }
same() { if [ "$2" = "$3" ]; then say "PASS $1 ($3)"; else say "FAIL $1: wanted $2, got $3"; FAILS=$((FAILS+1)); fi; }
moving() {   # moving <name>: the picture is moving on
  local a b; a=$(live | grep -o 'at=[0-9]*'); sleep 3; b=$(live)
  if echo "$b" | grep -q PLAYING && [ "$a" != "$(echo "$b" | grep -o 'at=[0-9]*')" ]; then say "PASS $1"; else say "FAIL $1: $a then $b"; FAILS=$((FAILS+1)); fi; }
picker() { key DPAD_CENTER 1; for n in 1 2 3 4 5; do key DPAD_LEFT 0.5; done; }   # the strip, far left

if [ "$WHAT" = tracks ]; then
adb shell am start -W -n "$APP/$APP.MainActivity" --es shot play --es urls "$HERE/two.ts,$HERE/captions.ts,$HERE/plain.ts" --ei keep ${KEEP:-0} >/dev/null
sleep 25
moving "two languages: plays"
T=$(tracks); say "tracks: $T"
has "two languages: both offered, first one on" "English · Stereo*, Spanish · Mono]" "$T"
has "two languages: subtitles offered, off" "text=[Off*, French]" "$T"
BEFORE=$(opened two.ts)   # a slow emulator can freeze while the app starts, and the app then reconnects once
say "connections used while starting: $BEFORE"
picker; shot 01-strip
key DPAD_CENTER 1; shot 02-picker
key DPAD_DOWN 0.6; key DPAD_CENTER 4
has "picked Spanish" "Spanish · Mono*" "$(tracks)"
moving "still playing in Spanish"
has "the sound really changed" "sound=Mono" "$(live)"
same "picking a language kept the one connection" "$BEFORE" "$(opened two.ts)"
picker; key DPAD_CENTER 1; for i in 1 2 3; do key DPAD_DOWN 0.5; done; shot 03-picker-subtitles; key DPAD_CENTER 1
sleep 2
has "picked French subtitles" "French*" "$(tracks)"
for i in $(seq 1 12); do shot "04-subtitles-$i"; sleep 1.2; done
moving "still playing with subtitles"
say "connections used by two.ts after turning subtitles on: $(opened two.ts)"

key DPAD_DOWN 14
moving "captions channel: plays"
T=$(tracks); say "tracks: $T"
has "captions inside the picture are found, and on (remembered)" "Closed captions*" "$T"
hasnt "one language: no audio choice" "English" "$T"
shot 05-captions
picker; key DPAD_CENTER 1; shot 06-picker-captions
key DPAD_UP 0.6; key DPAD_CENTER 3
has "captions off" "Off*" "$(tracks)"
shot 07-captions-off

key DPAD_DOWN 14
moving "plain channel: plays"
same "nothing to choose: nothing offered" "tracks audio=[] text=[]" "$(tracks)"
picker; shot 08-plain-strip
key BACK 1

key DPAD_UP 10; key DPAD_UP 14
T=$(tracks); say "tracks: $T"
has "Spanish remembered" "Spanish · Mono*" "$T"
has "subtitles stay off" "Off*" "$T"

else
shift_() { logs | grep -o 'shift available.*' | tail -1 | tr -d '\r'; }
num() { echo "$2" | grep -o "$1=[0-9]*" | cut -d= -f2; }
within() { if [ -n "$2" ] && [ "$2" -ge "$3" ] && [ "$2" -le "$4" ]; then say "PASS $1 ($2)"; else say "FAIL $1: wanted $3 to $4, got '$2'"; FAILS=$((FAILS+1)); fi; }
saved() { adb shell "run-as $APP du -sk cache/live-pause 2>/dev/null" | awk '{print $1+0} END {if (!NR) print 0}' | tail -1; }
RUN=0
start() { adb logcat -d > "$OUT/logcat-$((RUN++)).txt"; adb shell am force-stop $APP; sleep 1; adb logcat -c; adb shell am start -W -n "$APP/$APP.MainActivity" --es shot play --es urls "$1" "${@:2}" >/dev/null; sleep 14; }

# Pause only: nothing on storage until paused, 5-minute limit elsewhere (android/tape-test), one connection throughout.
start "$HERE/two.ts,$HERE/plain.ts" --ei keep 1
moving "pause only: plays"
S=$(shift_); say "$S"
has "pause is offered" "available=true" "$S"
within "nothing saved while watching live, KB" "$(saved)" 0 40
shot 10-live
key MEDIA_PLAY_PAUSE 20
has "paused" "live PAUSED" " $(live)"
within "seconds behind while paused" "$(num behind "$(shift_)")" 15 26
within "saved while paused, KB" "$(saved)" 500 20000
shot 11-paused
key DPAD_CENTER 3
moving "OK plays on from there"
within "still behind" "$(num behind "$(shift_)")" 15 27
shot 12-behind
sleep 16
key DPAD_LEFT 4
within "left: 10 seconds further back" "$(num behind "$(shift_)")" 24 42
moving "plays after going back"
shot 13-back
key DPAD_RIGHT 4
within "right: 10 seconds forward" "$(num behind "$(shift_)")" 10 32
moving "plays after going forward"
key DPAD_CENTER 1; shot 14-strip; key DPAD_LEFT 0.6; key DPAD_LEFT 0.6; key DPAD_LEFT 0.6; key DPAD_LEFT 0.6; shot 15-strip-left
key DPAD_RIGHT 0.6; key DPAD_RIGHT 0.6; shot 16-strip-live; key DPAD_CENTER 8
S=$(shift_); say "$S"
has "back to live from the strip" "live=true behind=0" "$S"
moving "plays at live"
sleep 6
has "at live the saving stops" "saving=false" "$(shift_)"
within "at live the storage is empty again, KB" "$(saved)" 0 40
same "one connection for all of that" 1 "$(opened two.ts)"
shot 17-live-again

# The provider hangs up while paused.
key MEDIA_PLAY_PAUSE 5; curl -s localhost:$PORT/drop >/dev/null; sleep 8; key MEDIA_PLAY_PAUSE 4
moving "hung up while paused: plays on"
within "hung up while paused: still behind" "$(num behind "$(shift_)")" 8 24
same "hung up while paused: opened once more" 2 "$(opened two.ts)"

# Another channel: what was saved goes, and the new one is live.
key DPAD_DOWN 14
moving "next channel plays"
has "next channel is live" "live=true behind=0" "$(shift_)"
within "next channel: storage empty, KB" "$(saved)" 0 40

# Crash while paused, and what it left behind.
key MEDIA_PLAY_PAUSE 12; K=$(saved); say "saved before the crash: $K KB"
adb shell am force-stop $APP; sleep 1
within "left behind by the crash, KB" "$(saved)" 200 20000
start "$HERE/plain.ts" --ei keep 1
within "cleaned up at the next start, KB" "$(saved)" 0 40

# Leaving the app.
key MEDIA_PLAY_PAUSE 6; key HOME 4
within "left the app while paused: storage empty, KB" "$(saved)" 0 40
sleep 2; say "open after leaving: $(curl -s localhost:$PORT/count)"

# Pause and rewind: going back without having paused.
start "$HERE/captions.ts" --ei keep 2
sleep 14; S=$(shift_); say "$S"
within "rewind: seconds that can be gone back" "$(num back "$S")" 12 45
key MEDIA_REWIND 0.3; key MEDIA_REWIND 5
within "rewind key twice: behind" "$(num behind "$(shift_)")" 14 34
moving "plays after rewinding"
shot 18-rewound
key MEDIA_FAST_FORWARD 0.3; key MEDIA_FAST_FORWARD 0.3; key MEDIA_FAST_FORWARD 0.3; key MEDIA_FAST_FORWARD 6
has "forward to the end is live" "live=true behind=0" "$(shift_)"
moving "plays at live again"
same "rewind: one connection" 1 "$(opened captions.ts)"

# Nearly full storage: off, and Play/Pause still works the old way.
start "$HERE/plain.ts?full" --ei keep 2 --ei free 780
moving "nearly full: plays"
S=$(shift_); say "$S"; has "nearly full: not offered" "available=false" "$S"
within "nearly full: nothing saved, KB" "$(saved)" 0 40
key MEDIA_PLAY_PAUSE 3; has "nearly full: pauses" "live PAUSED" " $(live)"; shot 19-full-paused
key MEDIA_PLAY_PAUSE 6; moving "nearly full: plays on"

# Without Premium (3.161): never saved, a lock on the pause icon, and Play/Pause pauses the old way.
start "$HERE/plain.ts?locked" --ei keep 2 --ez locked true
moving "locked: plays"
has "locked: it knows" "shift locked" "$(logs)"
hasnt "locked: not offered" "available=true" "$(logs)"
sleep 6; within "locked: nothing saved, KB" "$(saved)" 0 40
key MEDIA_PLAY_PAUSE 8; has "locked: pauses" "live PAUSED" " $(live)"; within "locked and paused: nothing saved, KB" "$(saved)" 0 40
key MEDIA_PLAY_PAUSE 6; moving "locked: plays on"
key DPAD_CENTER 1; for i in 1 2 3 4; do key DPAD_LEFT 0.6; done; shot 20-locked-strip
key DPAD_RIGHT 0.6; key DPAD_LEFT 0.6; key DPAD_CENTER 2; shot 21-locked-panel; key BACK 2
moving "locked: still playing after the panel"

# Off: as before.
start "$HERE/plain.ts?off" --ei keep 0
moving "off: plays"
hasnt "off: not offered" "available=true" "$(logs | tail -20)"
fi

adb logcat -d > "$OUT/logcat.txt"
if grep -q "Process: $APP" "$OUT/logcat.txt"; then say "FAIL the app crashed"; FAILS=$((FAILS+1)); fi
curl -s localhost:$PORT/count | tee -a "$OUT/result.txt"; echo | tee -a "$OUT/result.txt"
logs > "$OUT/tvtest-log.txt"
say "FAILS=$FAILS"
exit 0
