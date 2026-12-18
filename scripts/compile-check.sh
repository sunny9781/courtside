#!/bin/bash
# Quick compile check for ONE Apple app, no signing, no install. Run from the repo root.
#   scripts/compile-check.sh mac|tv|ios
# Compiles for the Mac / iOS simulator / generic Apple TV device (KSPlayer has no tvOS simulator build), unsigned, waits its turn behind any other Apple build, keeps 10 GB free,
# and deletes its build folder afterwards (build-packages/ is kept).
set -u
cd "$(dirname "$0")/.." || exit 1
case "${1:-}" in
  mac) SCHEME=Courtside;      DEST='platform=macOS,arch=arm64';          DIR=build-mac ;;
  tv)  SCHEME=CourtsideTV;    DEST='generic/platform=tvOS';    DIR=build-tv ;;
  ios) SCHEME=CourtsideiOS;   DEST='generic/platform=iOS Simulator';     DIR=build-ios ;;
  *) echo "usage: $0 mac|tv|ios"; exit 2 ;;
esac
. scripts/build-lock.sh
xcodebuild -project Courtside.xcodeproj -scheme "$SCHEME" -configuration Debug -destination "$DEST" \
  -derivedDataPath "$DIR" -clonedSourcePackagesDirPath "$PWD/build-packages" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build > "/tmp/compile-$1.log" 2>&1
rc=$?
if [ $rc -eq 0 ]; then echo "$1: compiles OK"; else echo "$1: FAILED"; grep -E "error:" "/tmp/compile-$1.log" | head -20; fi
rm -rf "$DIR"
exit $rc
