#!/bin/bash
# Puts new Apple releases on Sunny's Apple TV and iPhone by itself. A launchd job on the Mac runs this every
# 10 minutes from its own copy of the repo (../courtside-tv-install), so it never touches the folder you work in.
#   scripts/auto-install.sh --setup   one time, from the main folder: makes that copy and turns the job on
#   scripts/auto-install.sh --off     turns the job off
#   scripts/auto-install.sh           one check: install if main has Apple changes a device doesn't have yet
# A device that is off or locked is tried again later. Log: ~/Library/Logs/courtside-auto-install.log
LABEL="ca.sunny9781.courtside.auto-install"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
STATE="$HOME/Library/Application Support/courtside-auto-install"
LOG_FILE="$HOME/Library/Logs/courtside-auto-install.log"
# What goes into the Apple TV and iPhone apps. Android, docs and script changes don't start an install.
APPLE_PATHS=(Shared Courtside CourtsideTV CourtsideiOS CourtsideTopShelf Courtside.xcodeproj '*.plist' '*.entitlements')
RETRY_SECONDS=3600

notify() { osascript -e "display notification \"$1\" with title \"Courtside\"" >/dev/null 2>&1 || true; }

setup() {
  local main copy
  main=$(cd "$(dirname "$0")/.." && pwd)
  copy="$main-install"
  git -C "$main" fetch -q origin main || exit 1
  [ -d "$copy" ] || git -C "$main" worktree add -q --detach "$copy" origin/main || exit 1
  mkdir -p "$STATE" "$(dirname "$PLIST")" "$(dirname "$LOG_FILE")"
  cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>$copy/scripts/auto-install.sh</string></array>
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

check() {
  cd "$(dirname "$0")/.." || exit 1
  # Only ever move the dedicated copy; never check out over someone's working folder.
  case "$PWD" in *-install) ;; *) echo "Run this with --setup first."; exit 1 ;; esac
  git fetch -q origin main || exit 0
  local head kind platform nice done_sha failed
  head=$(git rev-parse origin/main)
  mkdir -p "$STATE"
  for kind in tv ios; do
    if [ "$kind" = tv ]; then platform=tvOS; nice="Apple TV"; else platform=iOS; nice="iPhone"; fi
    done_sha=$(cat "$STATE/$kind" 2>/dev/null)
    if [ -n "$done_sha" ] && git diff --quiet "$done_sha" "$head" -- "${APPLE_PATHS[@]}"; then continue; fi
    # After a failure, wait before building the same version again.
    failed="$STATE/$kind.failed"
    if [ "$(cat "$failed" 2>/dev/null)" = "$head" ] && [ $(($(date +%s) - $(stat -f %m "$failed"))) -lt $RETRY_SECONDS ]; then continue; fi
    reachable "$platform" || continue
    git checkout -q --detach "$head" || exit 1
    echo "=== $(date '+%Y-%m-%d %H:%M') $nice: installing ${head:0:7} ==="
    if PACKAGES_DIR="${PWD%-install}/build-packages" scripts/device-install.sh "$kind"; then
      echo "$head" > "$STATE/$kind"
      rm -f "$failed"
      notify "$nice updated."
    else
      echo "$head" > "$failed"
      notify "$nice update failed. It will try again in an hour."
    fi
    scripts/build-guard.sh after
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
