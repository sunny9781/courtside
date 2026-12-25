#!/bin/bash
# Keeps Sunny's devices and Play upload file current by itself. A launchd job on the Mac runs this every 10 minutes:
#   - puts new Apple releases on the Apple TV and iPhone
#   - installs them again, freshly signed, when the 7-day free signature has less than 3 days left
#   - saves the .aab of each new successful Android build on main in shortcuts/ and deletes the older ones
# The job reads this file (and fetch-aab.sh) from origin/main, and builds from a throwaway copy of origin/main in
# build-auto/, so it never checks out, pulls or changes anything you are working on in the main folder.
#   scripts/auto-install.sh --setup   one time: turns the job on
#   scripts/auto-install.sh --off     turns the job off
#   scripts/auto-install.sh           one check
# A device that is off or locked is tried again later. Log: ~/Library/Logs/courtside-auto-install.log
REPO="${COURTSIDE_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
export PATH="$PATH:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin"  # launchd's PATH has no gh
LABEL="ca.sunny9781.courtside.auto-install"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
STATE="$HOME/Library/Application Support/courtside-auto-install"
LOG_FILE="$HOME/Library/Logs/courtside-auto-install.log"
# What goes into the Apple TV and iPhone apps. Android, docs and script changes don't start an install.
APPLE_PATHS=(Shared Courtside CourtsideTV CourtsideiOS CourtsideTopShelf Courtside.xcodeproj '*.plist' '*.entitlements')
RETRY_SECONDS=3600
RENEW_SECONDS=$((3 * 86400))
SRC="$REPO/build-auto"

notify() { osascript -e "display notification \"$1\" with title \"Courtside\"" >/dev/null 2>&1 || true; }

setup() {
  local run
  run="cd '$REPO' || exit 1; git fetch -q origin main; git show origin/main:scripts/auto-install.sh | COURTSIDE_REPO='$REPO' /bin/bash"
  mkdir -p "$STATE" "$(dirname "$PLIST")" "$(dirname "$LOG_FILE")"
  cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>-c</string><string>$run</string></array>
  <key>StartInterval</key><integer>600</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>$LOG_FILE</string>
  <key>StandardErrorPath</key><string>$LOG_FILE</string>
</dict>
</plist>
PLIST
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
  launchctl bootstrap "gui/$(id -u)" "$PLIST" && echo "On. It checks every 10 minutes."
}

# Is a real (not simulated) device of this platform (iOS or tvOS) reachable right now?
reachable() {
  local json ok
  json=$(mktemp)
  xcrun devicectl list devices --json-output "$json" >/dev/null 2>&1
  /usr/bin/python3 - "$json" "$1" <<'PY'
import json, sys
devices = json.load(open(sys.argv[1])).get("result", {}).get("devices", [])
ok = any(d.get("hardwareProperties", {}).get("platform") == sys.argv[2]
         and d.get("hardwareProperties", {}).get("reality", "physical") == "physical"
         and d.get("connectionProperties", {}).get("tunnelState") != "unavailable" for d in devices)
sys.exit(0 if ok else 1)
PY
  ok=$?
  rm -f "$json"
  return $ok
}

# When the first of these provisioning profiles runs out, in seconds since 1970 (empty if none can be read).
soonest_expiry() {
  local f t min=""
  for f in "$@"; do
    t=$(security cms -D -i "$f" 2>/dev/null | /usr/bin/python3 -c '
import calendar, plistlib, sys
print(calendar.timegm(plistlib.loads(sys.stdin.buffer.read())["ExpirationDate"].utctimetuple()))' 2>/dev/null)
    [ -n "$t" ] || continue
    if [ -z "$min" ] || [ "$t" -lt "$min" ]; then min=$t; fi
  done
  echo "$min"
}

# Is the signature of the app installed on this kind of device ("tv" or "ios") close to running out?
renew_due() {
  local expires bundle dir f files=()
  expires=$(cat "$STATE/$1.expires" 2>/dev/null)
  if [ -z "$expires" ]; then  # installed before the date was recorded: go by the profiles Xcode has saved
    bundle="ca.sunny9781.courtside.$1"
    for dir in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" "$HOME/Library/MobileDevice/Provisioning Profiles"; do
      for f in "$dir"/*.mobileprovision; do
        if grep -q "$bundle" "$f" 2>/dev/null; then files+=("$f"); fi
      done
    done
    expires=$(soonest_expiry ${files[@]+"${files[@]}"})
  fi
  [ -z "$expires" ] || [ $((expires - $(date +%s))) -lt $RENEW_SECONDS ]
}

# Notes when the app that was just built and installed runs out (a week from now if it can't be read).
record_expiry() {
  local f expires files=()
  while IFS= read -r f; do files+=("$f"); done < <(find "$SRC/build-$1/Build/Products" -name embedded.mobileprovision 2>/dev/null)
  expires=$(soonest_expiry ${files[@]+"${files[@]}"})
  echo "${expires:-$(($(date +%s) + 7 * 86400))}" > "$STATE/$1.expires"
}

check() {
  cd "$REPO" || exit 1
  git fetch -q origin main || exit 0
  # The newest Android .aab always comes first, before any Apple build (that takes minutes). If main's Android build is
  # still running, wait for it (up to 25 minutes) so the .aab is copied the moment it finishes.
  local out status waited=0
  status() { gh api "repos/sunny9781/courtside/actions/workflows/android.yml/runs?branch=main&per_page=1" --jq '.workflow_runs[0].status' 2>/dev/null; }
  while case "$(status)" in queued|in_progress|waiting|pending|requested) true ;; *) false ;; esac && [ $waited -lt 1500 ]; do
    [ $waited -eq 0 ] && echo "=== $(date '+%Y-%m-%d %H:%M') Android build is running; waiting for it ==="
    sleep 30; waited=$((waited + 30))
  done
  if out=$(git show origin/main:scripts/fetch-aab.sh | COURTSIDE_REPO="$REPO" /bin/bash 2>&1); then
    if grep -q '^Saved' <<< "$out"; then
      echo "=== $(date '+%Y-%m-%d %H:%M') $(grep '^Saved' <<< "$out") ==="; notify "New TipoffTV .aab is in shortcuts."
    fi
  else
    echo "=== $(date '+%Y-%m-%d %H:%M') Android .aab: $out"
  fi
  local head kind platform nice done_sha failed doing did
  head=$(git rev-parse origin/main)
  mkdir -p "$STATE"
  for kind in tv ios; do
    if [ "$kind" = tv ]; then platform=tvOS; nice="Apple TV"; else platform=iOS; nice="iPhone"; fi
    done_sha=$(cat "$STATE/$kind" 2>/dev/null)
    doing="installing"; did="updated"
    if [ -n "$done_sha" ] && git diff --quiet "$done_sha" "$head" -- "${APPLE_PATHS[@]}"; then
      renew_due "$kind" || continue
      doing="renewing the signature with"; did="signature renewed"
    fi
    # After a failure, wait before building the same version again.
    failed="$STATE/$kind.failed"
    if [ "$(cat "$failed" 2>/dev/null)" = "$head" ] && [ $(($(date +%s) - $(stat -f %m "$failed"))) -lt $RETRY_SECONDS ]; then continue; fi
    reachable "$platform" || continue
    # A fresh copy of main's files, so the main folder's branch and local changes are left alone.
    rm -rf "$SRC" && mkdir -p "$SRC" && git archive "$head" | tar -x -C "$SRC" || exit 1
    echo "=== $(date '+%Y-%m-%d %H:%M') $nice: $doing ${head:0:7} ==="
    if (cd "$SRC" && PACKAGES_DIR="$REPO/build-packages" scripts/device-install.sh "$kind"); then
      echo "$head" > "$STATE/$kind"
      record_expiry "$kind"
      rm -f "$failed"
      notify "$nice $did."
    else
      echo "$head" > "$failed"
      notify "$nice update failed. It will try again in an hour."
    fi
    # Keep the build log, then delete the copy and its build output.
    cp "$SRC"/build-"$kind".log "$HOME/Library/Logs/courtside-auto-install-$kind-build.log" 2>/dev/null
    rm -rf "$SRC"
    echo "Cleaned. Free space now: $(df -g . | awk 'NR==2{print $4}') GB"
  done
}

# Everything is read before it runs, so checking out a newer copy of this file mid-run is safe.
main() {
  case "${1:-}" in
    --setup) setup ;;
    --off) launchctl bootout "gui/$(id -u)/$LABEL"; rm -f "$PLIST"; echo "Off." ;;
    "") check ;;
    *) echo "usage: $0 [--setup|--off]"; exit 2 ;;
  esac
}
main "$@"; exit
