#!/usr/bin/env bash
# Checks the storage part of live TV's pause and rewind (TimeShiftTape.kt) with a made-up channel at live speed. Needs
# kotlinc (KOTLINC=path), java, python3 and the channels from android/live-test/make_streams.py. About a minute.
# Usage: android/tape-test/run.sh <folder with two.ts, captions.ts, plain.ts>
set -eu
cd "$(dirname "$0")/../.."
OUT=$(mktemp -d); PORT=8099
python3 android/live-test/server.py "$1" $PORT > "$OUT/server.txt" & trap 'kill $! 2>/dev/null; rm -rf "$OUT"' EXIT
"${KOTLINC:-kotlinc}" android/app/src/main/java/ca/sunny9781/courtside/TimeShiftTape.kt android/tape-test/TapeTest.kt -include-runtime -d "$OUT/t.jar" 2>&1 | grep -v 'JAVA_TOOL\|^warning' || true
java -cp "$OUT/t.jar" ca.sunny9781.courtside.TapeTestKt "http://127.0.0.1:$PORT" "$OUT/tape"
