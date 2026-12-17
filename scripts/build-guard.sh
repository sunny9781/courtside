#!/bin/bash
# Disk guard for local Apple builds on the MacBook Air. Run from the repo root.
#   scripts/build-guard.sh before   -> stop if free space is under 25 GB (builds can balloon)
#   scripts/build-guard.sh after    -> delete build-tv / build-mac / build-ios (keeps build-packages/)
#   scripts/build-guard.sh after-all-packages -> same, and also delete build-packages/ (one-time 6 GB re-download)
# Build ONE Apple app at a time, run "after" between apps. Never run Mac, Apple TV and iPhone builds together.
set -u
cd "$(dirname "$0")/.." || exit 1
MIN_GB=25
free_gb() { df -g . | awk 'NR==2{print $4}'; }
case "${1:-}" in
  before)
    f=$(free_gb)
    echo "Free space: ${f} GB"
    if [ "$f" -lt "$MIN_GB" ]; then
      echo "Under ${MIN_GB} GB free. Run: scripts/build-guard.sh after   (and if still low: after-all-packages)"
      exit 1
    fi ;;
  after|after-all-packages)
    rm -rf build-tv build-mac build-ios
    [ "$1" = "after-all-packages" ] && rm -rf build-packages
    echo "Cleaned. Free space now: $(free_gb) GB" ;;
  *) echo "usage: $0 before|after|after-all-packages"; exit 2 ;;
esac
