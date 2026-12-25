#!/usr/bin/env bash
# Takes TipoffTV's store screenshots on a running emulator (called by .github/workflows/screenshots.yml).
# Usage: screenshots.sh phone|tv <output folder>
set -u
DEVICE="$1"
OUT="$2"
APP=com.sunnysideappsca.tipofftv
ACTIVITY=ca.sunny9781.courtside.MainActivity
mkdir -p "$OUT"

# The emulator's own "Pixel Launcher isn't responding" stays off the pictures.
adb shell settings put global hide_error_dialogs 1
adb install -r android/app/build/outputs/apk/play/debug/app-play-debug.apk

# Toronto time, so the guide and game times read like an evening in Canada.
adb root >/dev/null 2>&1; sleep 3
adb shell setprop persist.sys.timezone America/Toronto || true
adb shell cmd alarm set-timezone America/Toronto 2>/dev/null || true

# A tidy status bar on the phone: 12:00, full battery and signal, no notifications.
if [ "$DEVICE" = phone ]; then
  adb shell settings put global sysui_demo_allowed 1
  adb shell am broadcast -a com.android.systemui.demo -e command enter
  adb shell am broadcast -a com.android.systemui.demo -e command clock -e hhmm 1200
  adb shell am broadcast -a com.android.systemui.demo -e command battery -e level 100 -e plugged false
  adb shell am broadcast -a com.android.systemui.demo -e command network -e wifi show -e level 4
  adb shell am broadcast -a com.android.systemui.demo -e command notifications -e visible false
fi

shot() {
  local name="$1" screen="$2" wait="$3"; shift 3
  # A fresh start each time (-S), so the screen to open is always read.
  adb shell am start -S -W -n "$APP/$ACTIVITY" --es shot "$screen" "$@" >/dev/null
  sleep "$wait"
  adb exec-out screencap -p > "$OUT/$name.png"
  echo "$OUT/$name.png"
}

# Before signing in: the sign-in screen (on a TV it shows the "set up from your phone" QR code).
adb shell am start -W -n "$APP/$ACTIVITY" >/dev/null
sleep 12
adb exec-out screencap -p > "$OUT/0-signin.png"

# Then sign in to the demo, download its channels and guide, start the corner player.
shot 1-home home 45
shot 2-game game 25
shot 3-epg epg-sports 20
shot 4-settings settings 12 --es section ACCOUNT
mkdir -p "$OUT/check"; adb shell am start -S -W -n "$APP/$ACTIVITY" --es shot settings >/dev/null; sleep 9; adb exec-out screencap -p > "$OUT/check/settings-first-tab.png"

# For checking by eye, not for the store: every Settings tab, then what someone without Premium sees (the locks).
mkdir -p "$OUT/check"
more() {   # more <name> <screen> <wait> [am start extras]
  local name="$1" screen="$2" wait="$3"; shift 3
  adb shell am start -S -W -n "$APP/$ACTIVITY" --es shot "$screen" "$@" >/dev/null
  sleep "$wait"
  adb exec-out screencap -p > "$OUT/check/$name.png"
}
for s in PLAYBACK SPORTS HIDDEN ACCOUNT PREMIUM ABOUT; do
  more "premium-$s" settings 9 --es section "$s"
  more "free-$s" settings 9 --ez free true --es section "$s"
done
more free-home home 15 --ez free true
if [ "$DEVICE" = phone ]; then   # Clutch Alert is below the scores and the sports.
  for who in free premium; do
    [ $who = free ] && how="--ez free true" || how="--ez pin true"
    more "$who-HIDDEN" settings 9 $how --es section HIDDEN
    more "$who-SPORTS" settings 9 $how --es section SPORTS
    for i in 1 2; do adb shell input swipe 540 1700 540 500 300; sleep 1; done
    adb exec-out screencap -p > "$OUT/check/$who-SPORTS-down.png"
    # 3.164: the folded "Sports to show" list, opened by tapping its heading.
    if [ $who = premium ]; then
      more premium-SPORTS-folded settings 9 $how --es section SPORTS
      at=$(adb exec-out uiautomator dump /dev/tty 2>/dev/null | grep -o 'text="Sports to show"[^>]*bounds="[^"]*"' | grep -o '[0-9]*' | tail -4 | tr '\n' ' ')
      set -- $at
      [ $# = 4 ] && adb shell input tap $((($1 + $3) / 2)) $((($2 + $4) / 2)) && sleep 2
      adb exec-out screencap -p > "$OUT/check/premium-SPORTS-unfolded.png"
    fi
  done
fi
# 3.162: the pictures in Settings › Premium, a screenful at a time, then Clutch Alert under the sports on a TV.
for who in free premium; do
  [ $who = free ] && how="--ez free true" || how="--ez pin true"
  more "$who-PREMIUM" settings 9 $how --es section PREMIUM
  [ "$DEVICE" = tv ] && for i in 1 2; do adb shell input keyevent DPAD_RIGHT; sleep 1.5; done
  for i in 1 2 3 4 5 6 7 8; do
    if [ "$DEVICE" = tv ]; then for k in 1 2; do adb shell input keyevent DPAD_DOWN; sleep 0.8; done
    else adb shell input swipe 540 1700 540 500 600; fi
    sleep 1.5
    adb exec-out screencap -p > "$OUT/check/$who-PREMIUM-$i.png"
  done
done
ls -l "$OUT"

# 3.173: French and Spanish, checked by eye; 3.172: the hold menu and the catch-up list.
for lang in fr es; do
  more "$lang-home" home 20 --es lang $lang
  more "$lang-game" game 20
  more "$lang-epg" epg-sports 15
  more "$lang-playback" settings 9 --es section PLAYBACK
  more "$lang-sports" settings 9 --es section SPORTS
  more "$lang-premium" settings 9 --es section PREMIUM
done
more en-again home 15 --es lang en
if [ "$DEVICE" = tv ]; then
  more catchup-0-epg epg-sports 15
  # Into the categories, then across to the channels, and hold.
  adb shell input keyevent DPAD_CENTER; sleep 2; adb shell input keyevent DPAD_RIGHT; sleep 2
  adb shell input keyevent --longpress DPAD_CENTER; sleep 3
  adb exec-out screencap -p > "$OUT/check/catchup-1-menu.png"
  adb shell input keyevent DPAD_CENTER; sleep 4
  adb exec-out screencap -p > "$OUT/check/catchup-2-list.png"
fi
