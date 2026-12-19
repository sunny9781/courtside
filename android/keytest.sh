#!/usr/bin/env bash
# Temporary (branch only): drives the Live TV screen with remote keys on a TV emulator and screenshots each step.
set -u
OUT="$1"
APP=com.sunnysideappsca.tipofftv
ACTIVITY=ca.sunny9781.courtside.MainActivity
mkdir -p "$OUT"
adb install -r android/app/build/outputs/apk/play/debug/app-play-debug.apk
adb root >/dev/null 2>&1; sleep 3
adb shell setprop persist.sys.timezone America/Toronto || true

snap() { sleep "${2:-1.5}"; adb exec-out screencap -p > "$OUT/$1.png"; echo "$1"; }
key() { local k="$1" n="${2:-1}"; for _ in $(seq "$n"); do adb shell input keyevent "$k"; sleep 0.6; done; }

adb shell am start -W -n "$APP/$ACTIVITY" >/dev/null; sleep 10
adb shell am start -S -W -n "$APP/$ACTIVITY" --es shot epg-sports >/dev/null
snap 00-epg 30
# The first key only takes the emulator out of touch mode.
key DPAD_CENTER; snap 00b-wake
key DPAD_RIGHT; snap 01-right-into-channels
key DPAD_DOWN 2; snap 02-down2
key DPAD_UP 2; snap 03-back-on-first
key DPAD_UP; snap 04-up-wraps-to-last
key DPAD_DOWN; snap 05-down-wraps-to-first
key DPAD_DOWN; snap 06-second
key DPAD_UP; key DPAD_UP; snap 07-last-again
key DPAD_DOWN; snap 08-first-again
# Walk down to the end one press at a time, then down once more.
key DPAD_DOWN 33; snap 09-walked-to-last
key DPAD_DOWN; snap 10-one-more
key DPAD_DOWN; snap 11-one-more
# Programmes by Right / Left.
key DPAD_RIGHT; snap 20-right1
key DPAD_RIGHT; snap 21-right2
key DPAD_RIGHT; snap 22-right3
key DPAD_DOWN; snap 23-down-keeps-time
key DPAD_LEFT; snap 24-left1
key DPAD_LEFT 4; snap 25-left-to-now
key DPAD_DOWN 3; snap 26-down3
# Close (Home, then the app is killed) and reopen.
key HOME; sleep 2
adb shell am force-stop "$APP"
adb shell am start -W -n "$APP/$ACTIVITY" >/dev/null
snap 30-reopen-1s 1
snap 31-reopen-4s 3
snap 32-reopen-10s 6
key DPAD_DOWN; snap 33-reopen-down
# Close with Home only (the app stays in memory) and reopen.
key HOME; sleep 2
adb shell am start -W -n "$APP/$ACTIVITY" >/dev/null
snap 34-resume 3
ls -l "$OUT"
