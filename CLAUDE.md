# Courtside notes for Claude

- Read `NOTES.md` first: what the app is, the release flow, the layout, and Sunny's working preferences.
  Update it when something there changes.

- Every release that changes what the user sees: add an entry at the top of `Shared/Changelog.swift`
  (next version number — one up from the newest — date and time in Eastern time, short title, and each change
  tagged with the apps it applies to: mac, tv, ios, android). It shows in
  Settings › Updates › What's new, filtered to that app.
- Never log or share stream URLs (they contain the Xtream username and password).
- Check builds with `gh workflow run check.yml --ref <branch>` (and `android.yml -f publish=false` for Android changes)
  before merging to main.
- Sunny's workflow preferences:
  - Reply in plain, simple English (no code jargon) and include a brief time breakdown when a task finishes.
  - Standing permission to run git commits, `--no-ff` merges, pushes, and CI checks automatically without asking.
    Never commit `tipofftv-upload.jks` or touch unrelated local files.
  - Build Apple apps locally one at a time (never parallel): `scripts/build-guard.sh before`, then `scripts/build-guard.sh after`
    between apps (disk spiked to ~129 GB once). This overrides any "build in parallel" advice.
    Keep at least 10 GB free; only one Apple build at a time across all threads; close Xcode/simulator when idle; clear old DerivedData now and then. Install scripts queue via `scripts/build-lock.sh`; skip Apple builds for Android/docs-only changes.
    Compile for simulator/Mac only (no signing/install unless needed); run one quick `scripts/compile-check.sh mac|tv|ios` first.
  - Clean local `build-tv`/`build-mac`/`build-ios` caches after local `xcodebuild` checks, and save the latest
    TipoffTV `.aab` into `shortcuts/` after Android releases: run `scripts/fetch-aab.sh` on the Mac (Remote Control); a release is not done until it is there.
  - Keep `docs/CHANGELOG.md`, `docs/DECISIONS.md`, `NOTES.md`, `AGENTS.md`, and `GEMINI.md` (an exact copy of
    `AGENTS.md`) up to date.
