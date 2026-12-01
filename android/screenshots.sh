#!/usr/bin/env bash
# Takes TipoffTV's store screenshots on a running emulator (called by .github/workflows/screenshots.yml).
# Usage: screenshots.sh phone|tv <output folder>
set -u
DEVICE="$1"
OUT="$2"
APP=com.sunnysideappsca.tipofftv
ACTIVITY=ca.sunny9781.courtside.MainActivity
mkdir -p "$OUT"

adb install -r android/app/build/outputs/apk/play/debug/app-play-debug.apk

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
  local name="$1" screen="$2" wait="$3"
  adb shell am start -n "$APP/$ACTIVITY" --es shot "$screen" >/dev/null
  sleep "$wait"
  adb exec-out screencap -p > "$OUT/$name.png"
  echo "$OUT/$name.png"
}

# First start: sign in to the demo, download its channels and guide, start the corner player.
shot 1-home home 45
shot 2-game game 20
shot 3-epg epg 15
shot 4-settings settings 8
shot 5-home-again home 10
ls -l "$OUT"
