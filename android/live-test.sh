#!/usr/bin/env bash
# 3.155: checks live playback on an Android TV emulator with real remote key presses and invented channels
# (live-test/make_streams.py, sent at live speed by live-test/server.py). Called by .github/workflows/live-tv.yml.
#  1. Audio and subtitles picker: offered only when the channel has a choice, picking works without reopening the
#     stream, captions inside the picture are found, and the choice is remembered on the next channel.
# PASS/FAIL lines go to $OUT/result.txt; screenshots are for reading by eye. Usage: live-test.sh outdir
set -u
OUT="$1"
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
picker() { key DPAD_CENTER 1; key DPAD_LEFT 0.6; key DPAD_LEFT 0.6; key DPAD_LEFT 0.6; }   # the strip, far left

for how in "--es bare yes" "" "--es bare yes" ""; do
  adb shell am force-stop $APP; sleep 1
  adb shell am start -W -n "$APP/$APP.MainActivity" --es shot play --es urls "$HERE/plain.ts" $how >/dev/null
  sleep 14; say "plain ($how): $(live)"
done
adb shell am force-stop $APP; sleep 1

adb shell am start -W -n "$APP/$APP.MainActivity" --es shot play --es urls "$HERE/two.ts,$HERE/captions.ts,$HERE/plain.ts" >/dev/null
sleep 25
moving "two languages: plays"
T=$(tracks); say "tracks: $T"
has "two languages: both offered, first one on" "English · Stereo*, Spanish · Mono]" "$T"
has "two languages: subtitles offered, off" "text=[Off*, French]" "$T"
picker; shot 01-strip
key DPAD_CENTER 1; shot 02-picker
key DPAD_DOWN 0.6; key DPAD_CENTER 4
has "picked Spanish" "Spanish · Mono*" "$(tracks)"
moving "still playing in Spanish"
has "the sound really changed" "sound=Mono" "$(live)"
same "picking a language kept the one connection" 1 "$(opened two.ts)"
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

adb logcat -d > "$OUT/logcat.txt"
if grep -q "Process: $APP" "$OUT/logcat.txt"; then say "FAIL the app crashed"; FAILS=$((FAILS+1)); fi
curl -s localhost:$PORT/count | tee -a "$OUT/result.txt"; echo | tee -a "$OUT/result.txt"
logs > "$OUT/tvtest-log.txt"
say "FAILS=$FAILS"
exit 0
