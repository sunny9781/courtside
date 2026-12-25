#!/bin/bash
# Builds Courtside for the Apple TV or iPhone/iPad, signs it with the free "Personal Team" in Xcode, and installs it.
#   scripts/device-install.sh tv     (Apple TV)
#   scripts/device-install.sh ios    (iPhone or iPad)
# Optional: TEAM_ID (otherwise found automatically), DEVICE_NAME (otherwise the connected device of that kind, newest pairing not needed).
set -euo pipefail
trap 'echo "::error::Stopped at line $LINENO"; [ -f "$LOG" ] && tail -40 "$LOG"' ERR

KIND="${1:-tv}"
if [ "$KIND" = "ios" ]; then
  BUNDLE_ID="ca.sunny9781.courtside.ios"; SCHEME="CourtsideiOS"; PLATFORM="ios"; SDKDIR="Release-iphoneos"
  BUILD_DIR="build-ios"; NICE="iPhone"
else
  BUNDLE_ID="ca.sunny9781.courtside.tv"; SCHEME="CourtsideTV"; PLATFORM="tvos"; SDKDIR="Release-appletvos"
  BUILD_DIR="build-tv"; NICE="Apple TV"
fi
LOG="$BUILD_DIR.log"

# 1. Which team signs it: the free Personal Team of the Apple ID added in Xcode › Settings › Accounts.
if [ -z "${TEAM_ID:-}" ]; then
  TEAM_ID=$(defaults export com.apple.dt.Xcode - 2>/dev/null | /usr/bin/python3 -c '
import plistlib, sys
d = plistlib.loads(sys.stdin.buffer.read())
teams = []
for key in ("IDEProvisioningTeamByIdentifier", "IDEProvisioningTeams"):
    for v in (d.get(key) or {}).values():
        teams += v if isinstance(v, list) else []
free = [t for t in teams if t.get("isFreeProvisioningTeam")]
pick = (free or teams or [{}])[0]
print(pick.get("teamID", ""))
' || true)
fi
if [ -z "$TEAM_ID" ]; then
  TEAM_ID=$(security find-certificate -c "Apple Development" -p 2>/dev/null \
    | openssl x509 -noout -subject 2>/dev/null | sed -n 's/.*OU *= *\([A-Z0-9]\{10\}\).*/\1/p' | head -1 || true)
fi
if [ -z "$TEAM_ID" ]; then
  echo "::error::No Apple account found. In Xcode, open Settings › Accounts and add your Apple ID."
  exit 1
fi
echo "Signing team: $TEAM_ID"

# 2. Which device.
DEVICES=$(mktemp)
xcrun devicectl list devices --json-output "$DEVICES" >/dev/null 2>&1 || true
DEVICE=$(/usr/bin/python3 - "$DEVICES" "${DEVICE_NAME:-${TV_DEVICE:-}}" "$PLATFORM" <<'PY'
import json, sys
try:
    data = json.load(open(sys.argv[1]))
except Exception:
    data = {}
wanted = sys.argv[2].lower()
platform = sys.argv[3].lower()
found = []
for d in data.get("result", {}).get("devices", []):
    hw = d.get("hardwareProperties", {})
    props = d.get("deviceProperties", {})
    conn = d.get("connectionProperties", {})
    if hw.get("platform", "").lower() != platform:
        continue
    if hw.get("reality", "physical") != "physical":   # skip the simulator used for screenshots
        continue
    name = props.get("name", "")
    ident = d.get("identifier", "")
    if wanted and wanted not in (name.lower(), ident.lower(), hw.get("udid", "").lower()):
        continue
    # Several phones can stay paired (an old one you no longer use): prefer the one that is reachable right now.
    state = conn.get("tunnelState", "")
    rank = 0 if state == "connected" else 1 if state != "unavailable" else 2
    found.append((rank, -(d.get("deviceProperties", {}).get("bootState") == "booted"), ident, hw.get("udid", ""), name, state))
found.sort(key=lambda f: f[:2])
for f in found:
    sys.stderr.write("  seen: %s (%s)\n" % (f[4], f[5] or "unknown"))
if found:
    print(found[0][2], found[0][3])
PY
)
if [ -z "$DEVICE" ]; then
  echo "::error::No paired $NICE found. Pair it in Xcode (Shift-Command-2), and make sure it's on, unlocked and on the same Wi-Fi."
  exit 1
fi
read -r DEVICE UDID <<< "$DEVICE"
echo "$NICE: $DEVICE (UDID $UDID)"
# Building for this exact Apple TV is what registers it with the free team the first time.
if [ "$KIND" = "ios" ]; then OSNAME="iOS"; else OSNAME="tvOS"; fi
if [ -n "$UDID" ]; then DEST="platform=$OSNAME,id=$UDID"; else DEST="generic/platform=$OSNAME"; fi

# 3. Skip the work when nothing changed and the signature has more than 3 days left.
APP="$BUILD_DIR/Build/Products/$SDKDIR/$SCHEME.app"
# The marker includes the device, so a new phone/TV always gets the app even if the code has not changed.
COMMIT="$(git rev-parse HEAD 2>/dev/null || echo unknown)-${UDID:-$DEVICE}"
# Days left on one provisioning profile (0 if it can't be read).
expiry_days() {
  security cms -D -i "$1" 2>/dev/null | /usr/bin/python3 -c '
import plistlib, sys, datetime
p = plistlib.loads(sys.stdin.buffer.read())
left = p["ExpirationDate"].replace(tzinfo=datetime.timezone.utc) - datetime.datetime.now(datetime.timezone.utc)
print(max(int(left.total_seconds() // 86400), 0))' 2>/dev/null || echo 0
}
days_left() {
  [ -f "$APP/embedded.mobileprovision" ] || { echo 0; return; }
  expiry_days "$APP/embedded.mobileprovision"
}
PROFILE_DIRS=("$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" "$HOME/Library/MobileDevice/Provisioning Profiles")
# The same for the profiles Xcode has saved for this app (the soonest to expire; 0 if there are none). The automatic
# installer builds from a fresh copy, where there is no earlier app to read the date from.
saved_days_left() {
  local dir f d min=""
  for dir in "${PROFILE_DIRS[@]}"; do
    for f in "$dir"/*.mobileprovision; do
      grep -q "$BUNDLE_ID" "$f" 2>/dev/null || continue
      d=$(expiry_days "$f")
      if [ -z "$min" ] || [ "$d" -lt "$min" ]; then min=$d; fi
    done
  done
  echo "${min:-0}"
}
DAYS=$(days_left)
if [ -f $BUILD_DIR/.installed ] && [ "$(cat $BUILD_DIR/.installed)" = "$COMMIT" ] && [ "$DAYS" -gt 3 ]; then
  echo "Already up to date on the $NICE. Its signature is good for $DAYS more days."
  exit 0
fi

# Renew the 7-day signature only when it's close to running out. Renewing needs Xcode to reach the Apple account,
# which sometimes fails ("No Accounts"), so a profile with more than 3 days left is kept and reused.
if [ "$(saved_days_left)" -le 3 ]; then
  echo "Renewing the signature…"
  for dir in "${PROFILE_DIRS[@]}"; do
    [ -d "$dir" ] || continue
    grep -l "$BUNDLE_ID" "$dir"/*.mobileprovision 2>/dev/null | while read -r f; do rm -f "$f"; done || true
  done
fi

# The build cache remembers where this folder was; if it has moved, start the cache fresh.
if [ -f $BUILD_DIR/.location ] && [ "$(cat $BUILD_DIR/.location)" != "$PWD" ]; then
  echo "This folder moved, so clearing the old build cache (the shared Swift packages are kept)…"
  rm -rf "$BUILD_DIR"
elif [ -d "$BUILD_DIR" ] && [ ! -f $BUILD_DIR/.location ]; then
  echo "Starting the build cache fresh (one time)…"
  rm -rf "$BUILD_DIR"
fi

# Swift packages (VLCKit, FFmpegKit, KSPlayer…, about 6 GB) live in one shared folder, build-packages, used by the
# Apple TV, iPhone and Mac builds, so they are downloaded and stored only once.
PACKAGES_DIR="${PACKAGES_DIR:-$PWD/build-packages}"  # the automatic installer points this at the main folder's copy
# One time: move an older per-build copy into the shared folder instead of downloading it again.
if [ ! -d "$PACKAGES_DIR" ] && [ -d "$BUILD_DIR/SourcePackages" ]; then
  mv "$BUILD_DIR/SourcePackages" "$PACKAGES_DIR"
  # The package list remembers where its downloads were; point it at the new place.
  sed -i '' "s#$PWD/$BUILD_DIR/SourcePackages#$PACKAGES_DIR#g" "$PACKAGES_DIR/workspace-state.json" 2>/dev/null || true
fi

# 4. Build and sign.
# Build number: minutes since 2026 began. It must stay a small number: Google's Cast toolkit reads the app's version
# as a 32-bit number and crashes the app on a bigger one (like the old date-and-time build numbers).
BUILD=$(( ($(date +%s) - 1767225600) / 60 ))
# The version is the newest one in What's new (Shared/Changelog.swift), so they always match, written as
# major.minor.patch (1.37.0), the form the Cast toolkit expects.
VERSION=$(grep -o 'Release(version: "[0-9.]*"' Shared/Changelog.swift | head -1 | grep -o '[0-9][0-9.]*' || true)
VERSION=${VERSION:-1.0}
[ "$(echo "$VERSION" | tr -cd . | wc -c)" -lt 2 ] && VERSION="$VERSION.0"
set -o pipefail
. scripts/build-lock.sh  # wait for any other Apple build; keep 10 GB free
xcodebuild \
  -project Courtside.xcodeproj \
  -scheme "$SCHEME" \
  -configuration Release \
  -destination "$DEST" \
  -derivedDataPath "$BUILD_DIR" \
  -clonedSourcePackagesDirPath "$PACKAGES_DIR" \
  -allowProvisioningUpdates \
  -allowProvisioningDeviceRegistration \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  CODE_SIGN_STYLE=Automatic \
  CURRENT_PROJECT_VERSION="$BUILD" \
  MARKETING_VERSION="$VERSION" \
  build > "$LOG" 2>&1 || { grep -E "error:" "$LOG" | sort -u | head -40; tail -30 "$LOG"; exit 1; }

echo "$PWD" > $BUILD_DIR/.location
test -d "$APP"

# 5. Install over Wi-Fi.
xcrun devicectl device install app --device "$DEVICE" "$APP"
echo "$COMMIT" > $BUILD_DIR/.installed
echo "Installed Courtside $VERSION ($BUILD) on the $NICE (signature good for $(days_left) days)."
