# Courtside notes for Claude

Look things up when you need them; don't read whole files up front. `NOTES.md` is a long per-feature log (look up the
section for what you touch with grep); `AGENTS.md` has the layout, how to build and how releases go; `docs/DECISIONS.md`
has settled product rules. The checks below are enforced by CI where possible, so a failing check means fix it, not skip it.

## Fire Stick (every change that touches Android)
- Don't break older Fire Sticks (Fire OS 6 = Android 7.1, API 25, no Google Play services). Guard newer calls
  (including `java.time`) with `Build.VERSION.SDK_INT`, don't depend on Play services, keep everything usable with
  just the D-pad remote and light on memory, and keep the Courtside self-update working.
- Before merging, the `Launch check` (opens the app on API 25 and 28 emulators) must be green too. It only proves the
  app opens. It runs by itself on `claude/` branches; elsewhere start `launch-check.yml` by hand.
- The Android build also fails on calls too new for Android 7.1 (lint `NewApi`). Add a version check; don't suppress it.

## Releases
- A release that changes what the user sees needs an entry at the top of `Shared/Changelog.swift` (next version, Eastern
  time, short title, each change tagged mac/tv/ios/android). The newest entry is the version number of every app, so two
  branches taking the same number clash. Before merging to main run `scripts/merge-main.sh`: it merges main and renumbers
  your entry if another release took the number. Don't hand-edit that file during a merge.
- Merge one branch at a time, and don't run threads on the same code together (they conflict in Changelog.swift and Shared/).
- Checks run by themselves on every branch push (Apple compile + a quick house-rules job; Android build if `android/` changed).
  Wait for them to be green, then merge to main (`--no-ff`) and push without asking. Android changes are not covered by
  `check.yml`'s Apple jobs, but the Android build runs on push; confirm both before merging.
- A green compile is not proof the screen works. For a visible change, say plainly in the report whether you looked at it
  or it is "not device-tested". The `verify` skill (`.claude/skills/verify`) has the steps: demo-mode screenshots from CI, read as pictures.
- After an Android release, the Mac's auto-install job puts the latest TipoffTV `.aab` in `shortcuts/` within about
  10 minutes; the release is not done until it is there (`scripts/fetch-aab.sh` does the same by hand).
- Keep `docs/DECISIONS.md` and `NOTES.md` current when a rule changes. `GEMINI.md` must stay an exact copy of `AGENTS.md`
  (CI checks it). `docs/CHANGELOG.md` no longer needs a line per release; `Changelog.swift` is the source.

## Apple builds on Sunny's MacBook Air
- Installs on the Apple TV and iPhone are automatic: a launchd job runs `scripts/auto-install.sh` every 10 minutes and
  installs when `main` has Apple changes, so don't run an install by hand after a merge. Its log is
  `~/Library/Logs/courtside-auto-install.log`; `--off` turns it off. It builds from a throwaway copy of `origin/main` in
  `build-auto/` and never touches your branch or local changes.
- One Apple build at a time across all threads (parallel builds once grew the folder to ~129 GB and froze the Mac).
  Use `scripts/build-guard.sh before` / `after` around each app; keep at least 10 GB free.
- Start with one quick `scripts/compile-check.sh mac|tv|ios` (simulator/Mac, unsigned). Skip Apple builds for Android-only or
  docs-only changes. Delete `build-tv`/`build-mac`/`build-ios` afterwards; keep `build-packages/`.

## Safety
- Never log or share stream URLs: they contain the Xtream username and password.
- Never commit `tipofftv-upload.jks` or any signing key (CI fails if one is committed), and don't touch unrelated local files.

## How Sunny likes replies
- Plain, simple English without code jargon, plus a brief time breakdown when a task finishes.
- Standing permission for git commits, `--no-ff` merges, pushes and CI runs.
