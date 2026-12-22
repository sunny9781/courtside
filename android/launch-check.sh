#!/bin/bash
# Installs the Courtside release APK, opens it, and records whether it stays up. Usage: launch-check.sh outdir
OUT=${1:-out}; mkdir -p "$OUT"
APK=android/app/build/outputs/apk/sideload/release/app-sideload-release.apk
PKG=ca.sunny9781.courtside
adb logcat -c
adb install -r "$APK" 2>&1 | tee "$OUT/install.txt"
adb shell monkey -p $PKG -c android.intent.category.LEANBACK_LAUNCHER 1 >/dev/null 2>&1 \
  || adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 25
adb exec-out screencap -p > "$OUT/screen.png"
adb logcat -d > "$OUT/logcat.txt"
PID=$(adb shell pidof $PKG | tr -d '\r')
# Only this app's crashes: the emulator's own Live Channels app also crashes at boot.
: > "$OUT/crash.txt"
if grep -q "Process: $PKG" "$OUT/logcat.txt"; then grep -A25 "FATAL EXCEPTION" "$OUT/logcat.txt" | head -80 > "$OUT/crash.txt"; fi
CRASH=0
if [ -z "$PID" ] || [ -s "$OUT/crash.txt" ]; then CRASH=1; fi
echo "CRASH=$CRASH PID=$PID" > "$OUT/result.txt"
cat "$OUT/crash.txt"
exit 0
