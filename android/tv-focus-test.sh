#!/usr/bin/env bash
# 3.140: checks the Android TV remote behaviour that kept breaking, on a real Android TV emulator with real remote key
# presses (called by .github/workflows/tv-focus.yml). Debug build, demo login with 30 sports channels.
#  1. Live TV: Right from a category lands on its top channel.
#  2. Live TV: Up on the first channel goes to the last, Down on the last back to the first.
#  3. Closed on a Live TV channel and opened again: straight back on that channel, no side menu, no "Loading channels".
#  4. Closed on the Sports games and opened again: straight back on the games, side menu closed.
# Each step writes PASS/FAIL to $OUT/result.txt and a screenshot; focus is read from the app's TVTEST log lines.
set -u
OUT="$1"
APP=com.sunnysideappsca.tipofftv
ACTIVITY=ca.sunny9781.courtside.MainActivity
mkdir -p "$OUT"
: > "$OUT/result.txt"
FAILS=0

adb install -r android/app/build/outputs/apk/play/debug/app-play-debug.apk
adb root >/dev/null 2>&1; sleep 3
adb shell setprop persist.sys.timezone America/Toronto || true

adb logcat -G 16M || true
log() { adb logcat -d -v time -s TVTEST:D ; }
mark() { adb shell log -t TVTEST "mark $1"; }
since() { adb logcat -d -v time -s TVTEST:D | sed -n "/mark $1\$/,\$p"; }
focus() { adb logcat -d -s TVTEST:D | grep -o 'focus [A-Za-z]*:.*' | tail -1 | sed 's/^focus [A-Za-z]*://'; }
clearlog() { :; }
key() { adb shell input keyevent "$1"; sleep "${2:-0.8}"; }
shot() { adb exec-out screencap -p > "$OUT/$1.png"; }
check() {   # check <name> <want regex> <got>
  if echo "$3" | grep -Eq "^($2)$"; then echo "PASS $1 (focus $3)" | tee -a "$OUT/result.txt"
  else echo "FAIL $1: wanted $2, focus is '$3'" | tee -a "$OUT/result.txt"; FAILS=$((FAILS+1)); fi
}

# Sign in to the demo with the long channel list and open Live TV on the sports channels.
adb shell am start -S -W -n "$APP/$ACTIVITY" --es shot epg-sports --ez many true >/dev/null
sleep 40
clearlog
# Opened this way the side menu has focus, on Live TV: Right goes into the page (categories), Right again into the channels.
echo "start focus: $(focus)" | tee -a "$OUT/result.txt"
key DPAD_RIGHT 2
echo "after right: $(focus)" | tee -a "$OUT/result.txt"
for i in 1 2 3; do
  f=$(focus)
  case "$f" in
    c:*) break ;;
    cat:*) key DPAD_RIGHT 1.5 ;;
    *) key DPAD_RIGHT 1.5 ;;
  esac
done
echo "in channels: $(focus)" | tee -a "$OUT/result.txt"
shot 00-start

# 1. Right from a category goes to the top channel (from far down the list, so "nearest row" would be wrong).
for i in $(seq 1 15); do key DPAD_DOWN 0.5; done
sleep 1; echo "scrolled to: $(focus)" | tee -a "$OUT/result.txt"
shot 01-scrolled
key DPAD_LEFT 1.5
check "left-to-categories" "cat:1" "$(focus)"
key DPAD_RIGHT 1.5
check "right-from-category-goes-to-top" "c:101" "$(focus)"
shot 02-right-from-category
# Another category, then Right: its top channel (category n's channels are n01, n02… in the demo).
key DPAD_LEFT 1.2
key DPAD_UP 2
f=$(focus); echo "$f" | grep -Eq '^cat:[2-4]$' || { key DPAD_DOWN 1; key DPAD_DOWN 2; f=$(focus); }
echo "category: $f" | tee -a "$OUT/result.txt"
key DPAD_RIGHT 1.5
check "right-from-other-category-goes-to-top" "c:${f#cat:}01" "$(focus)"
shot 03-right-from-other-category
# Back to sports.
key DPAD_LEFT 1.2
for i in 1 2 3 4 5 6; do key DPAD_UP 0.8; done
for i in 1 2 3 4 5 6 7 8; do [ "$(focus)" = "cat:1" ] && break; key DPAD_DOWN 1.5; done
key DPAD_RIGHT 1.5
check "back-to-sports-top" "c:101" "$(focus)"

# 2. Wrap: Up on the first channel → the last; Down on the last → the first. Several times, then quick presses.
mark wraps
for round in 1 2 3; do
  key DPAD_UP 1.5
  check "wrap-up-$round" "c:130" "$(focus)"
  shot "04-wrap-up-$round"
  key DPAD_DOWN 1.5
  check "wrap-down-$round" "c:101" "$(focus)"
  shot "05-wrap-down-$round"
done
# From the last channel reached by walking down (not by wrapping).
for i in $(seq 1 29); do key DPAD_DOWN 0.35; done
sleep 1.5
check "walked-to-last" "c:130" "$(focus)"
key DPAD_DOWN 1.5
check "wrap-down-after-walk" "c:101" "$(focus)"
shot 06-wrap-down-after-walk
# Quick presses around the wrap.
key DPAD_UP 0.15; key DPAD_UP 0.15; key DPAD_UP 1.5
check "quick-up-up-up" "c:128" "$(focus)"
key DPAD_DOWN 0.15; key DPAD_DOWN 0.15; key DPAD_DOWN 0.15; key DPAD_DOWN 1.5
check "quick-down-x4" "c:102" "$(focus)"
shot 07-quick

# 3. Close on a Live TV channel, open again.
for i in $(seq 1 9); do key DPAD_DOWN 0.5; done
sleep 1
check "on-channel-before-close" "c:111" "$(focus)"
key HOME 2
adb shell am force-stop $APP; sleep 2
mark reopen-epg
adb shell "screenrecord --time-limit 8 --size 960x540 /sdcard/reopen-epg.mp4" & REC=$!
sleep 0.5
adb shell am start -n "$APP/$ACTIVITY" >/dev/null
sleep 9; wait $REC 2>/dev/null
adb pull /sdcard/reopen-epg.mp4 "$OUT/reopen-epg.mp4" >/dev/null 2>&1 || true
shot 08-reopened-epg
since reopen-epg > "$OUT/reopen-epg-log.txt"
if grep -q "rail hasFocus=true" "$OUT/reopen-epg-log.txt"; then echo "FAIL reopen-epg: side menu opened" | tee -a "$OUT/result.txt"; FAILS=$((FAILS+1)); else echo "PASS reopen-epg: side menu stayed shut" | tee -a "$OUT/result.txt"; fi
if grep -q "loading-channels" "$OUT/reopen-epg-log.txt"; then echo "FAIL reopen-epg: Loading channels showed" | tee -a "$OUT/result.txt"; FAILS=$((FAILS+1)); else echo "PASS reopen-epg: no Loading channels" | tee -a "$OUT/result.txt"; fi
check "reopen-epg-focus" "c:111" "$(focus)"
# The remote works straight away there.
key DPAD_DOWN 1.2
check "reopen-epg-down" "c:112" "$(focus)"

# 4. Sports with the games focused: close, open again.
for i in 1 2 3 4; do key DPAD_LEFT 1; f=$(log | tail -3); echo "$f" | grep -q "rail hasFocus=true" && break; done
key DPAD_UP 1; key DPAD_UP 1; key DPAD_UP 1
echo "rail: $(focus)" | tee -a "$OUT/result.txt"
key DPAD_RIGHT 2.5
echo "sports list: $(focus)" | tee -a "$OUT/result.txt"
key DPAD_RIGHT 2
check "on-games-before-close" "game:.*" "$(focus)"
shot 09-sports-games
# 3.144: Right from the side list lands on the top card, and Up from the first row's right card reaches the heading.
check "right-from-side-lands-on-top-card" "game:demo-1" "$(focus)"
key DPAD_RIGHT 0.8; key DPAD_RIGHT 0.8
key DPAD_UP 0.8
check "up-from-right-card-reaches-heading" "head:.*" "$(focus)"
key DPAD_DOWN 0.8
check "down-from-heading-goes-to-first-card" "game:demo-1" "$(focus)"
# 3.143: Up from the games reaches the league heading; OK folds its cards (Down no longer lands on a game), OK again unfolds.
for i in 1 2 3 4; do key DPAD_UP 0.8; case "$(focus)" in head:*) break ;; esac; done
check "up-reaches-league-heading" "head:.*" "$(focus)"
shot 09a-heading
key DPAD_CENTER 1; shot 09b-folded
key DPAD_DOWN 0.8
echo "after fold + down: $(focus)" | tee -a "$OUT/result.txt"
key DPAD_UP 0.8
key DPAD_CENTER 1; shot 09c-unfolded
key DPAD_DOWN 0.8
check "unfolded-down-reaches-games" "game:.*" "$(focus)"
key HOME 2
adb shell am force-stop $APP; sleep 2
mark reopen-sports
adb shell "screenrecord --time-limit 8 --size 960x540 /sdcard/reopen-sports.mp4" & REC=$!
sleep 0.5
adb shell am start -n "$APP/$ACTIVITY" >/dev/null
sleep 9; wait $REC 2>/dev/null
adb pull /sdcard/reopen-sports.mp4 "$OUT/reopen-sports.mp4" >/dev/null 2>&1 || true
shot 10-reopened-sports
since reopen-sports > "$OUT/reopen-sports-log.txt"
if grep -q "rail hasFocus=true" "$OUT/reopen-sports-log.txt"; then echo "FAIL reopen-sports: side menu opened" | tee -a "$OUT/result.txt"; FAILS=$((FAILS+1)); else echo "PASS reopen-sports: side menu stayed shut" | tee -a "$OUT/result.txt"; fi
check "reopen-sports-focus" "game:.*" "$(focus)"

# 5. (3.141) Settings: down through the pages of toggles, a picture after each press, to see the selector walk and the page scroll.
for i in 1 2 3 4; do key DPAD_LEFT 1; done
for i in 1 2 3 4 5 6; do key DPAD_DOWN 0.6; done
echo "rail (settings?): $(log | tail -1)" | tee -a "$OUT/result.txt"
key DPAD_RIGHT 1.5; key DPAD_RIGHT 1.5
shot 11-settings-0
for i in 1 2 3 4 5 6 7 8; do key DPAD_DOWN 0.8; shot "11-settings-$i"; done
echo "settings walked down 8 rows: see 11-settings-*.png (read by eye)" | tee -a "$OUT/result.txt"

# 6. (3.156) Without Premium: hiding a channel opens the Premium panel and hides nothing; Sports has no scores and says why;
#    getting Premium (the `free` option off, app still running) brings the scores back. Pictures, plus a check on the hide.
free() { adb shell am start "$@" -n "$APP/$ACTIVITY" >/dev/null; }
free -S -W --es shot epg-sports --ez free true; sleep 12
for i in 1 2 3 4; do case "$(focus)" in c:*) break ;; *) key DPAD_RIGHT 1.5 ;; esac; done
echo "free, on: $(focus)" | tee -a "$OUT/result.txt"
adb shell input keyevent --longpress DPAD_CENTER; sleep 1.5; shot 12-free-hold
for i in 1 2 3; do key DPAD_DOWN 0.6; done; key DPAD_UP 0.8; shot 12-free-hold-hide
key DPAD_CENTER 2; shot 12-free-hide-panel
key BACK 1.5
# What the app has saved, read as the app itself (this emulator has no root).
prefs() { adb shell run-as $APP cat shared_prefs/courtside.xml | tr '\r\n' '  '; }
saved() { prefs | grep -o "name=\"$1\">[^<]*"; }
if ! prefs | grep -q '<map>'; then echo "FAIL prefs: can't read what the app saved" | tee -a "$OUT/result.txt"; FAILS=$((FAILS+1)); fi
if saved hiddenChannels | grep -q '>.*[0-9]'; then echo "FAIL free-hide: a channel was hidden" | tee -a "$OUT/result.txt"; FAILS=$((FAILS+1)); else echo "PASS free-hide: nothing hidden" | tee -a "$OUT/result.txt"; fi
free -S -W --es shot home --ez free true; sleep 14
key DPAD_LEFT 1; for i in 1 2; do key DPAD_LEFT 1; done; key DPAD_RIGHT 1; key DPAD_DOWN 2; shot 13-free-basketball
key DPAD_RIGHT 1; key DPAD_UP 1; key DPAD_UP 1; shot 13-free-up-to-tabs
free --es shot home; sleep 4; shot 14-premium-at-once
sleep 62; shot 14-premium-minute-later

# 7. (3.157) Parental PIN: lock a channel from its hold menu, opening it asks for the PIN, a wrong PIN is refused, 0000 plays it;
#    after leaving the app it's asked for again.
free -S -W --es shot epg-sports --ez pin true; sleep 12
for i in 1 2 3 4; do case "$(focus)" in c:*) break ;; *) key DPAD_RIGHT 1.5 ;; esac; done
echo "pin, on: $(focus)" | tee -a "$OUT/result.txt"
adb shell input keyevent --longpress DPAD_CENTER; sleep 1.5; shot 15-pin-hold
for i in 1 2 3 4 5; do key DPAD_DOWN 0.6; done; key DPAD_UP 0.8; key DPAD_UP 0.8; shot 15-pin-hold-lock
key DPAD_CENTER 2; shot 15-pin-locked
if saved pinLocked | grep -q 'ch:'; then echo "PASS pin-lock: $(saved pinLocked)" | tee -a "$OUT/result.txt"; else echo "FAIL pin-lock: nothing locked ($(saved pinLocked))" | tee -a "$OUT/result.txt"; FAILS=$((FAILS+1)); fi
key DPAD_CENTER 2; shot 16-pin-asks
for i in 1 2 3 4; do key "KEYCODE_$i" 0.4; done; sleep 1; shot 16-pin-wrong
for i in 1 2 3 4; do key KEYCODE_0 0.4; done; sleep 6; shot 16-pin-right-plays
key BACK 2; key HOME 3
adb shell am start -n "$APP/$ACTIVITY" >/dev/null; sleep 6; shot 17-pin-came-back
key DPAD_CENTER 2; shot 17-pin-asks-again; key BACK 1.5
free --es shot settings --es section HIDDEN; sleep 5; shot 18-pin-settings
key DPAD_RIGHT 1.5; key DPAD_RIGHT 1.5; key DPAD_CENTER 1.5; shot 18-pin-turn-off
key BACK 1

# 8. (3.161) Sports: without Premium, hiding or favouriting one opens the Premium panel and saves nothing; with it, Settings › Sports
#    switches one off and on again. The Premium panel says how to manage it from a phone or computer (no button on TVs).
none() { if saved "$2" | grep -q '>[A-Za-z]'; then echo "FAIL $1: $(saved "$2")" | tee -a "$OUT/result.txt"; FAILS=$((FAILS+1)); else echo "PASS $1: nothing saved" | tee -a "$OUT/result.txt"; fi; }
some() { if saved "$2" | grep -q '>[A-Za-z]'; then echo "PASS $1: $(saved "$2")" | tee -a "$OUT/result.txt"; else echo "FAIL $1: nothing saved" | tee -a "$OUT/result.txt"; FAILS=$((FAILS+1)); fi; }
hold_sport() { free -S -W --es shot home "$@"; sleep 14; for i in 1 2 3; do key DPAD_LEFT 1; done; key DPAD_RIGHT 1; key DPAD_LEFT 1; key DPAD_DOWN 2; adb shell input keyevent --longpress DPAD_CENTER; sleep 1.5; }   # Right lands on the games, Left on the sports
hold_sport --ez free true; shot 19-free-sport-hold
key DPAD_CENTER 2; shot 19-free-sport-favourite-panel; none free-sport-favourite favoriteSports
hold_sport --ez free true; key DPAD_DOWN 0.8; key DPAD_CENTER 2; shot 19-free-sport-hide-panel; none free-sport-hide hiddenSports
hold_sport --ez free false; key DPAD_CENTER 2; some premium-sport-favourite favoriteSports
hold_sport --ez free false; shot 19-premium-sport-hold; key DPAD_DOWN 0.8; key DPAD_CENTER 2; shot 19-premium-sport-hidden; some premium-sport-hide hiddenSports
free -S -W --es shot settings --es section SPORTS --ez free true; sleep 9; key DPAD_RIGHT 1.5; key DPAD_RIGHT 1.5; for i in 1 2 3 4; do key DPAD_DOWN 0.8; done; shot 19-free-sports-settings-hidden
key DPAD_CENTER 2; none free-sport-show-again hiddenSports; key BACK 1
free -S -W --es shot settings --es section SPORTS; sleep 9; key DPAD_RIGHT 1.5; key DPAD_RIGHT 1.5; shot 20-sports-settings-top
# 3.164: the long lists start folded; the heading opens and closes them.
for i in 1 2 3; do key DPAD_DOWN 0.8; done; shot 20-sports-settings-folded; key DPAD_CENTER 1.5; shot 20-sports-settings-unfolded; none sport-heading-only-folds hiddenSports
key DPAD_DOWN 0.8; key DPAD_CENTER 1.5; shot 20-sports-settings-one-off; some sport-off hiddenSports
key DPAD_CENTER 1.5; shot 20-sports-settings-on-again; none sport-on-again hiddenSports
key DPAD_UP 0.8; key DPAD_CENTER 1.5; shot 20-sports-settings-folded-again
key DPAD_DOWN 0.8; key DPAD_CENTER 1.5; key DPAD_DOWN 0.8; key DPAD_CENTER 1.5; shot 20-sports-settings-leagues
free -S -W --es shot settings --es section PREMIUM --ez owned true; sleep 9; key DPAD_RIGHT 1.5; key DPAD_RIGHT 1.5; key DPAD_CENTER 2; shot 21-premium-owned-panel; key BACK 1
free -S -W --es shot settings --es section PREMIUM --ez free true --es missing "\"Lifetime isn't available right now: Google Play doesn't offer it to this account or country (code 4).\""; sleep 9
key DPAD_RIGHT 1.5; key DPAD_RIGHT 1.5; key DPAD_CENTER 2; shot 22-plan-missing; for i in 1 2; do key DPAD_DOWN 0.6; done; shot 22-plan-missing-lifetime; key BACK 1

# 9. (3.165) A sport with too many games for one screen: league chips. Right from the sports lands on the first game, Up on the
#    chip that's on, stopping on a chip shows that league, Down goes to its first game; nothing folds there. Future days off = no day tabs.
free -S -W --es shot home --ez busy true; sleep 14
for i in 1 2 3; do key DPAD_LEFT 1; done; key DPAD_RIGHT 1; key DPAD_LEFT 1; shot 23-busy-live-now
key DPAD_DOWN 1.5; echo "busy, on: $(focus)" | tee -a "$OUT/result.txt"
key DPAD_RIGHT 1.5; shot 23-busy-nba
check "busy-right-lands-on-first-league" "game:(demo|busy-nba)-.*" "$(focus)"
key DPAD_RIGHT 0.8; key DPAD_RIGHT 0.8; key DPAD_UP 1
check "busy-up-lands-on-chosen-chip" "chip:nba" "$(focus)"
key DPAD_RIGHT 1.5; shot 24-busy-men-chip
check "busy-next-chip" "chip:ncaam" "$(focus)"
key DPAD_DOWN 1
check "busy-down-to-its-first-game" "game:busy-ncaam-.*" "$(focus)"
key DPAD_DOWN 0.8; key DPAD_DOWN 0.8; shot 24-busy-men-live-selected
key DPAD_UP 0.8; key DPAD_UP 0.8; key DPAD_RIGHT 0.8; key DPAD_UP 1
check "busy-back-up-to-its-chip" "chip:ncaam" "$(focus)"
key DPAD_RIGHT 0.1; key DPAD_DOWN 1.2
check "busy-quick-right-down" "game:busy-ncaaw-.*" "$(focus)"
key DPAD_UP 1; key DPAD_UP 1; shot 24-busy-day-tabs; key DPAD_DOWN 1
check "busy-down-from-day-tabs" "chip:ncaaw" "$(focus)"
key DPAD_RIGHT 1.5; shot 24-busy-all
check "busy-all-chip" "chip:all" "$(focus)"
key DPAD_LEFT 1.5; adb shell input keyevent --longpress DPAD_CENTER; sleep 1.5; shot 24-busy-hold-chip
key DPAD_CENTER 2; shot 24-busy-chip-hidden; some busy-chip-hides-league hiddenLeagues
check "busy-focus-after-hiding" "game:.*" "$(focus)"
free -S -W --es shot settings --es section SPORTS --ez busy true
# The emulator's launcher can pop up over the app here too (seen 3.167): wait until the app is in front before pressing.
for i in $(seq 8); do sleep 5; adb shell dumpsys window | grep mCurrentFocus | grep -q "$APP" && break; free --es shot settings --es section SPORTS --ez busy true; done
sleep 5; key DPAD_RIGHT 1.5; key DPAD_RIGHT 1.5; key DPAD_CENTER 1.5; shot 25-future-days-off
if prefs | grep -q 'name="futureDays" value="false"'; then echo "PASS future-days-off" | tee -a "$OUT/result.txt"; else echo "FAIL future-days-off: not saved" | tee -a "$OUT/result.txt"; FAILS=$((FAILS+1)); fi
free -S -W --es shot home
# The emulator's own launcher can put a "Buy and rent movies" pop-up over the app here: ask for the app again until it's in front.
for i in $(seq 8); do sleep 5; adb shell dumpsys window | grep mCurrentFocus | grep -q "$APP" && break; free --es shot home; done
sleep 8; for i in 1 2 3; do key DPAD_LEFT 1; done; key DPAD_RIGHT 1; key DPAD_LEFT 1; key DPAD_DOWN 1.5; key DPAD_RIGHT 1.5; shot 25-no-day-tabs
free --es shot home --ez busy false; sleep 2

# 10. (3.167) Settings: the panel beside the list, read by eye: each section from its menu and on a row, a setting with choices
#     (pressed once: the panel follows), a locked one, and Settings with the corner player under the section list.
opens() { free -S -W --es shot settings --es section "$1" "${@:2}"; sleep 8; key DPAD_RIGHT 1.5; shot "30-$1-menu"; key DPAD_RIGHT 1.5; shot "30-$1-row"; }
opens PLAYBACK; key DPAD_DOWN 1; shot 31-pause; key DPAD_CENTER 1; shot 31-pause-changed; key DPAD_CENTER 0.8; key DPAD_CENTER 0.8
for i in 1 2 3 4 5 6 7; do key DPAD_DOWN 0.6; done; shot 31-playback-bottom
opens SPORTS; key DPAD_DOWN 1; shot 32-live-scores
opens PREMIUM; key DPAD_DOWN 1; key DPAD_DOWN 1.5; shot 33-premium-picture
opens ACCOUNT; key DPAD_DOWN 1; shot 34-sign-out
opens HIDDEN; opens TIPS; opens ABOUT
opens PLAYBACK --ez free true; shot 35-locked
free --es shot settings --es section PLAYBACK
# Frames from the reopen videos, to look for a flash of the side menu or "Loading channels".
for v in reopen-epg reopen-sports; do
  [ -s "$OUT/$v.mp4" ] && ffmpeg -loglevel error -i "$OUT/$v.mp4" -vf fps=4 "$OUT/$v-%02d.png" || true
done
adb logcat -d -v time > "$OUT/logcat.txt"
log > "$OUT/tvtest-log.txt"
# 3.170: opens on the channel watched last. Live TV, a channel full screen, closed, opened again.
adb shell am start -S -W -n "$APP/$ACTIVITY" --es shot epg-sports >/dev/null
sleep 30
key DPAD_RIGHT 2
for i in 1 2 3; do case "$(focus)" in c:*) break ;; *) key DPAD_RIGHT 1.5 ;; esac; done
echo "picking: $(focus)" | tee -a "$OUT/result.txt"
key DPAD_CENTER 8
shot 20-watching
key HOME 4
adb shell am force-stop "$APP"
mark lastchannel
adb shell am start -S -W -n "$APP/$ACTIVITY" >/dev/null
sleep 25
shot 21-reopened
if since lastchannel | grep -q "open last channel"; then echo "PASS opens-on-last-channel" | tee -a "$OUT/result.txt"
else echo "FAIL opens-on-last-channel" | tee -a "$OUT/result.txt"; FAILS=$((FAILS+1)); fi
key BACK 3
shot 22-back-from-full-screen
# Home while watching, then back to the app: the channel again.
key DPAD_CENTER 3
key HOME 4
mark cameback
adb shell am start -W -n "$APP/$ACTIVITY" >/dev/null
sleep 12
shot 23-came-back
if since cameback | grep -q "open last channel"; then echo "PASS reopens-after-home" | tee -a "$OUT/result.txt"
else echo "FAIL reopens-after-home" | tee -a "$OUT/result.txt"; FAILS=$((FAILS+1)); fi

# The switch itself, in Settings › Playback (a picture to look at).
adb shell am start -S -W -n "$APP/$ACTIVITY" --es shot settings --es section PLAYBACK >/dev/null
sleep 25
shot 24-settings-playback

echo "FAILS=$FAILS" | tee -a "$OUT/result.txt"
exit 0
