#!/bin/bash
# Downloads the newest TipoffTV .aab (built by android.yml on main) into shortcuts/, replacing the old one.
#   scripts/fetch-aab.sh
# Needs the GitHub CLI signed in (gh auth login). The .aab is a 30-day workflow artifact, never on public releases.
set -euo pipefail
cd "${COURTSIDE_REPO:-$(dirname "$0")/..}"
REPO=sunny9781/courtside
RUN=$(gh api "repos/$REPO/actions/workflows/android.yml/runs?branch=main&status=success&per_page=1" --jq '.workflow_runs[0].id')
[ -n "$RUN" ] || { echo "No successful Android build found."; exit 1; }
NAME=$(gh api "repos/$REPO/actions/runs/$RUN/artifacts" --jq '.artifacts[]|select(.name|startswith("TipoffTV-"))|.name' | head -1)
[ -n "$NAME" ] || { echo "Run $RUN has no TipoffTV artifact (expired?)."; exit 1; }
# Already have it, and nothing else: done.
if [ "$(find shortcuts -name '*.aab')" = "shortcuts/$NAME.aab" ]; then echo "Already have $NAME.aab"; exit 0; fi
TMP=$(mktemp -d)
gh run download "$RUN" -R "$REPO" -n "$NAME" -D "$TMP"
AAB=$(ls "$TMP"/*.aab | head -1)
find shortcuts -name '*.aab' -delete  # only the newest is kept
mv "$AAB" shortcuts/
rm -rf "$TMP"
echo "Saved shortcuts/$(basename "$AAB")"
