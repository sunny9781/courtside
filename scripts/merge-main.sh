#!/bin/bash
# Bring the latest main into your branch and fix the version number if another release took it. Run from the repo root
# on your branch (everything committed), right before you merge to main:
#   scripts/merge-main.sh
# Why: every release adds an entry at the top of Shared/Changelog.swift, and the newest entry IS the version of every
# app. Two branches adding an entry at the same spot always conflict. This script merges main, and if the only conflict
# is Changelog.swift it keeps main's entries and puts yours back on top with the next free version number.
# Nothing is pushed. Other conflicts are left for you to fix (the script says so).
set -eu
cd "$(dirname "$0")/.."
F=Shared/Changelog.swift

[ -z "$(git status --porcelain --untracked-files=no)" ] || { echo "Commit or stash your changes first."; exit 1; }
git fetch -q origin main

fix_changelog() {
python3 -I - "$F" <<'PY'
import re, subprocess, sys
path = sys.argv[1]
def show(ref):
    return subprocess.check_output(["git", "show", f"{ref}:{path}"], text=True)
base = subprocess.check_output(["git", "merge-base", "HEAD", "origin/main"], text=True).strip()
mine, main, old = show("HEAD"), show("origin/main"), show(base)
START = re.compile(r'^        Release\(version: "([0-9.]+)"', re.M)
def blocks(src):
    ms = list(START.finditer(src))
    out = []
    for i, m in enumerate(ms):
        end = ms[i + 1].start() if i + 1 < len(ms) else None
        out.append((m.group(1), m.start(), end))
    return out
old_versions = {v for v, _, _ in blocks(old)}
# My new entries: the ones above the first entry that already existed when I branched off.
new = []
for v, s, e in blocks(mine):
    if v in old_versions:
        break
    new.append(mine[s:e])
if not new:
    print("No new Changelog entry on this branch (nothing to renumber).")
    open(path, "w").write(main)
    sys.exit(0)
top = blocks(main)[0]
major, minor = top[0].split(".")
text = main
first = START.search(text).start()
add = ""
# oldest of my entries gets the lowest number
for i, b in enumerate(reversed(new)):
    n = f"{major}.{int(minor) + 1 + i}"
    b = START.sub(f'        Release(version: "{n}"', b, count=1)
    if not b.endswith("\n"):
        b += "\n"
    add = b + add
    print(f"Your entry is now version {n}")
open(path, "w").write(text[:first] + add + text[first:])
PY
}

echo "Merging origin/main into $(git branch --show-current) ..."
if git merge --no-ff --no-edit origin/main >/tmp/merge-main.log 2>&1; then
  echo "Merged cleanly."
else
  conflicts=$(git diff --name-only --diff-filter=U)
  if [ "$conflicts" = "$F" ]; then
    echo "Only $F conflicted. Fixing the version number."
    fix_changelog
    git add "$F"
    git commit -q --no-edit
  else
    echo "These files conflict and need you: $conflicts"
    echo "(Fix them, commit, then run this script again.)"
    exit 1
  fi
fi

# After a clean merge the top entry could still clash with main's (same number, different place). Check and fix.
mytop=$(grep -o 'Release(version: "[0-9.]*"' "$F" | head -1 | grep -o '[0-9][0-9.]*')
# (A few old numbers were used twice long ago; only the newest number matters.)
if [ "$(grep -c "Release(version: \"$mytop\"" "$F")" -gt 1 ]; then echo "Version $mytop is used twice. Renumber yours by hand."; exit 1; fi

# Same check CI runs: the file must still parse.
python3 -I android/changelog.py "$F" > /dev/null && echo "Changelog.swift reads fine. Newest version: $mytop"
echo "Done. Now run the build checks if main changed code you touch, then merge. (Nothing was pushed.)"
