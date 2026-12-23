# AGENTS.md: Courtside / TipoffTV

Handoff guide for AI coding tools (Codex, Gemini, Cursor, Claude and others). Read this first. Look up `NOTES.md`
(long per-feature working notes: search it for what you touch, don't read it all), `docs/DECISIONS.md` (settled product
rules) and `docs/CHANGELOG.md` (history) when needed. `CLAUDE.md` holds the short rules for Claude Code.

## What the app does

Courtside is a **sports-first IPTV player** for Xtream Codes providers (also M3U playlists and Stalker/MAC portals).
Instead of a raw channel list, it pulls live scores and schedules (ESPN's public scoreboard, plus broadcaster
schedules) and shows **one card per game** (e.g. "Raptors vs Celtics"). Opening a game lists every stream in the
user's provider that is likely showing it, matched from channel names and the TV guide (XMLTV), in a steady order (3.164).

Main features: Sports (Home) tab with score cards per sport/league; game screen with matched streams; Live TV tab
(timeline EPG with sport colours, folders by country/language, favourites, hide); Movies and TV Shows (VOD) tabs;
multiview up to 4 tiles; recent streams; "Stats for nerds" (playback stats, plus RES/MBPS/FPS/HDR/AUDIO columns on game-screen feed rows, Android 3.116, Apple 3.119); stream reliability dots; Chromecast/AirPlay on phones;
picture in picture; multiple saved accounts; sign in to a TV from your phone (QR code + PIN on the home network);
in-app updates for the sideloaded builds; a built-in demo login (`demo`/`demo`/`demo`) with invented data.

Apps, all in this one repo:

| App | Platform | Code | Ships via |
|---|---|---|---|
| Courtside for Mac | macOS 14+, Apple Silicon only | `Courtside/` + `Shared/` | GitHub release `mac-<build>`, app updates itself |
| Courtside for Apple TV | tvOS 17+ (+ Top Shelf extension) | `CourtsideTV/`, `CourtsideTopShelf/` + `Shared/` | Built and installed from the owner's Mac (free Apple ID signing) |
| Courtside for iPhone/iPad | iOS 17+ | `CourtsideiOS/` + `Shared/` | Same as Apple TV |
| Courtside for Android TV / Google TV / Fire TV / phones | Android 7.1+ (minSdk 25) | `android/` (flavor `sideload`) | Hidden update folder on tipofftv.ca (see below); app updates itself (older installs still read the GitHub release `android`) |
| TipoffTV | Same Android code, Google Play build | `android/` (flavor `play`) | `.aab` artifact of the Android workflow, uploaded to Play Console by hand |

The repo is **public for now** (Sunny, 2026-12-22: it stays public until Google Play puts TipoffTV live in production, then goes private; older Android installs update from GitHub meanwhile). Check its visibility before writing it down. There is no backend server: everything runs on the device.

## Tech stack

- **Apple apps:** Swift 5, SwiftUI, one Xcode project `Courtside.xcodeproj` with schemes `Courtside` (Mac),
  `CourtsideTV` (Apple TV, embeds `CourtsideTopShelf`), `CourtsideiOS`. Swift packages: VLCKit
  (`koombea/vlckit-spm` 3.6) for most playback, KSPlayer (`kingslay/KSPlayer`, pinned to revision 3df1658 = 5.6.2,
  GPL build) as the Apple TV "HDR player" for 4K, Google Cast iOS SDK. iPhone also uses AVPlayer.
- **Android:** Kotlin 2.0.21, Jetpack Compose + Compose for TV (`androidx.tv:tv-material`), Material3 on phones,
  Media3 ExoPlayer 1.5.1 (+ HLS, + Jellyfin FFmpeg audio decoder), Coil, ZXing, Cast framework. AGP 8.13.0,
  Gradle 8.13 (no wrapper checked in), JDK 17, compileSdk 36, targetSdk 35 (`sideload`) / 36 (`play`).
- **CI:** GitHub Actions (`.github/workflows/`), macOS 26 runners for Apple builds, Ubuntu for Android.
- **Data sources:** Xtream Codes API (`player_api.php`), XMLTV guides, M3U playlists, Stalker portal API, ESPN
  public scoreboard JSON, NBA/other broadcaster lists, TSN's 4K schedule page.

## Folder and file map

```
Courtside/                 Mac app (SwiftUI): MainView, DashboardView (Home), GameDetailView, GuideView (Live TV),
                           MacMoviesView, MacMultiview, PinnedPlayerBar (mini player at the top), AppUpdater (self-update)
CourtsideTV/               Apple TV app: CourtsideTVApp (shell + left rail `TVRail`), TVHomeView, TVGameView,
                           TVLiveView (EPG), TVMoviesView, TVMultiview, TVPlayerView, HDRPlayer (KSPlayer wrapper),
                           ShelfShare (prefs shared with Top Shelf via Keychain)
CourtsideTopShelf/         Apple TV Top Shelf extension (self-contained, fetches ESPN itself; must stay
                           product-type app-extension, CI enforces it)
CourtsideiOS/              iPhone/iPad app: IOSHomeView, IOSGameView, IOSEPGView, IOSGuideTimeline, IOSMultiview
                           (stacked tiles), IOSPlayback (AVPlayer first, VLC fallback), CastManager (Chromecast)
Shared/                    Code used by all three Apple apps:
  AppModel.swift           the app's state and refresh logic (channels, guide, scores, matching, picks)
  XtreamClient.swift       Xtream API + `enum M3U` parser
  Stalker.swift            Stalker/MAC portal login + local relay
  Matcher.swift            matches streams to games (names, guide, broadcasters, 4K rules)
  Categories.swift, CategoryGrouping.swift   Live TV folders (must equal Android, CI-checked)
  VodModels/VodGrouping/VodStore/VodPlayer.swift   Movies & TV Shows
  Multiview.swift          multiview logic (slots 0-3)
  PlaybackController.swift VLC playback, FreezeWatch, reconnects
  Changelog.swift          What's new, one entry per release; ALSO the source of every app's version number
  ClutchBanner.swift       Clutch Alert banner (3.64); the rule is `Clutch.isClose` in Models.swift
  ParentalPin.swift        parental PIN sheet (PIN in Prefs.pin, 0000); ChannelLock.swift: what it locks (3.157)
  ScheduleClient.swift     ESPN scores; also later days for Sports' day tabs (`games(on:for:)`, 3.64)
  Tips.swift, Prefs.swift, Palette.swift (theme colours), BroadcastSources.swift, StreamStats.swift, ...
  sorting.json, vod-world.json   data for category sorting (sorting.json must equal Android's copy)
android/
  app/build.gradle.kts     flavors `sideload` (Courtside) and `play` (TipoffTV), signing from env vars
  app/src/main/java/ca/sunny9781/courtside/   shared Kotlin code. Key files: AppModel.kt (state), Xtream.kt,
                           M3u.kt, Stalker.kt, Espn.kt, Matcher.kt (also holds `Categories`), Guide.kt (EPG folders),
                           Epg.kt (TV guide), Screens.kt (TV shell, NavRail, Home), Phone*.kt (phone/tablet UI),
                           Playback.kt (ExoPlayer), Multiview.kt, Vod*.kt (Movies/Shows), Cast.kt, Demo.kt,
                           Device.kt (TV vs phone, remote keys), Settings*.kt, Tips.kt, Components.kt (Theme),
                           Clutch.kt (Clutch Alert banner; rule `Clutch` in Models.kt), ParentalPin.kt (PIN pad),
                           Espn.kt also fetches later days for the day tabs (`scheduleOn`, 3.64)
  app/src/sideload/        Courtside-only: self Updater, install permission, FileProvider
  app/src/play/            TipoffTV-only: no-op Updater, icon, PlayInfo bits
  app/src/main/assets/sorting.json   built by android/sorting_dictionary.py
  changelog.py             turns Shared/Changelog.swift into the Android app's changelog.json at build time
  screenshots.sh, store_images.py    Play Store screenshots
scripts/
  grouping/                Swift-vs-Android grouping parity test (samples, expected output, make_expected.py)
  device-install.sh        build + sign + install on Apple TV / iPhone from a Mac (tv-*.sh, ios-update.sh wrap it)
  publish-mac.sh           used by mac.yml to publish the Mac release + latest.json
  mac-install.sh, crashlogs.sh, tv-crashlogs.sh   local helpers
shortcuts/                 double-clickable .command files for the owner's Mac (update Apple TV / iPhone, crash logs)
store/                     Play listing text, privacy policy, graphics and mockups
.github/workflows/         check.yml, mac.yml, android.yml, screenshots.yml, ios-screens.yml, tv-focus.yml
NOTES.md                   detailed working notes per feature/version (read the section for what you touch)
CLAUDE.md                  short rules for Claude Code
```

Android and Apple code are **parallel implementations of the same app**: most features exist in both
`Shared/X.swift` and `android/.../X.kt` with the same names and the same maths. When you change behaviour on one
side, check whether the other side needs the same change (see "Parity" below).

## Install and run locally

### Apple apps (needs a Mac with Xcode 26 / macOS 26 SDK)
1. Open `Courtside.xcodeproj`. Swift packages resolve on first open.
2. Pick the scheme `Courtside` (Mac, "My Mac"), `CourtsideTV` (Apple TV simulator or device) or `CourtsideiOS`.
3. Run. Sign in with a real Xtream login, or launch with the argument `-demo` (sample data, no network login;
   `-screen home|sport|game|epg|settings` opens a screen, used by `ios-screens.yml`).
4. Command line compile (what CI does):
   `xcodebuild -project Courtside.xcodeproj -scheme CourtsideTV -destination 'generic/platform=tvOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build`
   (Mac: add `ARCHS=arm64`).
5. To a real Apple TV / iPhone with a free Apple ID: `scripts/device-install.sh tv` or `scripts/device-install.sh ios`
   (free signing expires after 7 days; reinstall to renew).

### Android
1. JDK 17 and Gradle 8.11.1 (no `gradlew` in the repo), Android SDK 36.
2. Generate the changelog asset first (the app reads it, and it's git-ignored):
   `python3 android/changelog.py Shared/Changelog.swift > android/app/src/main/assets/changelog.json`
3. Build: `gradle -p android assembleSideloadDebug` (Courtside) or `gradle -p android bundlePlayRelease` (TipoffTV).
   Release builds without the keystore env vars are signed with a throwaway/debug key.
4. Or open `android/` in Android Studio and run the `sideloadDebug` variant on an Android TV emulator or a phone.
5. Demo login on any build: server, username and password all `demo`. Debug builds also accept
   `adb shell am start ... --es shot home|game|epg|settings` to open a screen (store screenshots).

## How to test

There are **no unit test suites**. Quality gates are:
- **Automatic checks (since 3.124):** every push to a branch other than `main` runs `check.yml` (Apple compiles, skipped for
  Android-only/docs-only pushes, plus `grouping` and a quick `guard` job: GEMINI.md == AGENTS.md, no signing keys committed,
  Changelog parses, newest version above main's) and, when `android/` changed, `android.yml` (builds only, publishes nothing).
  Wait for them to be green before merging. You can still start them by hand:
- **Apple compile check:** `gh workflow run check.yml --ref <branch>` (all three apps in parallel, plus the
  `grouping` job). Use `-f apps=tv|mac|ios` when only that folder changed; use `all` whenever `Shared/` changed.
  Required before merging anything that changes Apple behaviour (see CLAUDE.md).
- **Android build check:** `gh workflow run android.yml --ref <branch> -f publish=false`. check.yml does NOT build
  Android, so any change under `android/` needs this too (a 3.33 change passed check.yml and broke Android on main).
- **Grouping parity test** (`check.yml` job `grouping`): compiles Swift `Categories` + `CategoryGrouping` +
  `VodGrouping` with `scripts/grouping/main.swift` and diffs against Android's own output in
  `scripts/grouping/expected.txt` / `vod-expected.txt`; also `cmp`s the two `sorting.json` copies. If you change
  grouping on either side, rerun `scripts/grouping/make_expected.py` (needs kotlinc + org.json jar).
- **TV remote check** (`tv-focus.yml`, 3.140): on every claude/ branch push touching android/, an Android TV emulator
  presses real D-pad keys (`android/tv-focus-test.sh`): Live TV wrap, Right from a category, reopen on Live TV and
  Sports. PASS/FAIL, screenshots and reopen videos land on branch `tv-focus-results`. Extend it when you change TV focus.
- **Manual:** the demo login, the screenshot workflows (`screenshots.yml` for Android, `ios-screens.yml`), and the
  owner's own devices (Nvidia Shield, Chromecast with Google TV, Sony Google TV, Apple TV, iPhone, Mac). Most recent
  features are marked "not device-tested" in NOTES.md until the owner confirms.

## How it deploys

Merging to `main` is a release. Each app has its own path:
1. Branch from `main`. Make the change. Add an entry at the **top** of `Shared/Changelog.swift` (next version, one up
   from the newest, e.g. 3.62 → 3.63; date and HH:mm in **Eastern time**; short title; each change tagged with the
   apps it applies to: `mac`, `tv`, `ios`, `android`, or a set like `[.tv, .android]`). The newest version in this
   file **is** the version number of every app build.
2. Run the checks above. Merge to `main` (`--no-ff` merge or a PR).
3. **Mac:** `mac.yml` builds on push to main (skips Android-only, Apple TV-only and changelog-only pushes), verifies
   the binary + codesign, and publishes release `mac-<build>` with `Courtside.zip` + `latest.json`. Installed Macs
   update themselves. To republish by hand: `gh workflow run mac.yml --ref main`.
4. **Android:** `android.yml` builds on push to main touching `android/**`: publishes `Courtside.apk` + `android.json`
   on the `android` release (installed apps update; TVs auto-download only while nothing plays), and keeps
   `TipoffTV-<version>-<build>.aab` as a 30-day workflow artifact for manual upload to Google Play. The auto-install
   job on the owner's Mac (`scripts/auto-install.sh`, every 10 min) saves it into `shortcuts/` and deletes older ones.
   Do not report an Android release done until `ls shortcuts/*.aab` shows the new version (by hand:
   `scripts/fetch-aab.sh`, needs `gh` signed in, or double-click `shortcuts/Get Android bundle.command`).
   Cloud sessions can't download the artifact (blocked host), so use Remote Control for this step.
   The owner can also double-click `shortcuts/Get Android bundle.command`.
   It fails if the Play bundle contains `REQUEST_INSTALL_PACKAGES` or a VPN service.
5. **Apple TV / iPhone:** no store. The owner runs the "Update Apple TV and iPhone" shortcut on their Mac
   (`shortcuts/` → `scripts/device-install.sh`), which builds from `main` and installs with free signing. All local builds (tv, ios, mac,
   tv-screens) share one Swift packages folder, `build-packages/` (`-clonedSourcePackagesDirPath`, git-ignored,
   ~6.4 GB), so VLCKit/FFmpegKit are stored once. Clean up local `build-tv`, `build-mac`, and `build-ios` caches after
   any local `xcodebuild` check; keep `build-packages/` (deleting it means a one-time 6 GB re-download).
   **Local Apple builds on the MacBook Air: one app at a time, never in parallel** (2026-12-17: Mac + Apple TV + iPhone
   builds together once pushed the project folder to ~129 GB and froze the Mac). Run `scripts/build-guard.sh before` first
   (stops under 10 GB free; keep at least 10 GB free always) and `scripts/build-guard.sh after` after each app (deletes `build-tv`/`build-mac`/`build-ios`).
   If free space is still low, `scripts/build-guard.sh after-all-packages` also removes `build-packages/` (6 GB re-download).
   Also: only one Apple build at a time across ALL threads; close Xcode and the simulator when idle; clear old
   `~/Library/Developer/Xcode/DerivedData` now and then.
   The install scripts (`device-install.sh`, `mac-install.sh`, `tv-screens.sh`) now queue automatically through
   `scripts/build-lock.sh`: a second build waits for the first to finish, and none start under 10 GB free. Only build the
   app a change touches; Android-only or docs-only changes need no Apple build. The video libraries (VLCKit, KSPlayer) are
   linked into every Apple app, so they cannot be skipped when building one, only avoided by not building.
   Compile checks: simulator or Mac only (no signing, archive or install unless the task needs it), and run ONE quick
   compile check first (`scripts/compile-check.sh mac|tv|ios`, one app, then cleans up) before any full builds.
6. **Handoff docs:** keep `Shared/Changelog.swift`, `docs/CHANGELOG.md`, `docs/DECISIONS.md`, `NOTES.md`, `AGENTS.md`,
   `GEMINI.md` (must stay an exact copy of `AGENTS.md`), and `CLAUDE.md` in sync.
7. Secrets live only in GitHub Actions secrets (Android keystore + password, Play upload keystore + password, a
   legacy releases token). Never commit a keystore (`tipofftv-upload.jks`, etc.) or print a secret.

Many branches merge to main in quick succession: run `scripts/merge-main.sh` on your branch right before merging. It
merges `main` and, if someone else took your version number, renumbers your Changelog entry (nothing is pushed). Merge
one branch at a time. Re-check `Changelog.swift` after resolving any merge
conflict in it (a typo there once broke the Mac build).

## Coding conventions and gotchas

- **Never log or share stream URLs.** They contain the Xtream username and password. Logs (`ConnLog`) name streams
  by channel id; M3U and VOD logs by id only; KSPlayer logging is set to panic for this reason. Never commit logins.
- **Parity:** features are designed once and implemented on both platforms with matching names
  (`AppModel.pick`, `Multiview`, `StreamSections.byQuality`, `Categories.country`...). Shared word lists must stay in
  step: 18+ words (`Adult.kt` / `AppModel.isAdult`), `sorting.json` (both copies), the grouping table, Tips per device
  (`Shared/Tips.swift`, `android/.../Tips.kt`: update them when a shortcut, hold menu or gesture changes).
- Android work usually lands first; Apple ports follow in batches. Android-only on purpose: auto-download updates,
  background-kill handling. Mac has no "full screen when you pick a channel".
- **One codebase, two Android apps:** shared code in `src/main`; use `BuildConfig.APP_NAME` / `BuildConfig.PLAY` for
  differences. No updater, no install permission and no VPN code may reach the `play` flavor.
- **Premium (3.110, Android/TipoffTV only):** `Premium.kt` (master switch `LOCKS_ON`, ON since 3.145 (Play build only); feature list;
  `Premium.gate(feature)` before a paid action opens the panel instead), `PremiumPanel.kt` (the one panel),
  `Billing.kt` per flavor (Play Billing 8 in `src/play`, a do-nothing copy in `src/sideload`). Settings getters
  (`multiview`, `grouped`, `vodGrouped`, `clutchAlert`, `statsOverlay`, `feedStats`, `backdropBrowse`, `pinLock`,
  favourites) already apply the locks, so new code reading them needs nothing extra. Rules in docs/DECISIONS.md.
- **Website and Android updates (3.150):** the tipofftv.ca site lives in `website/` (static files in `website/public/`,
  `wrangler.jsonc`), deployed by Cloudflare Workers Builds (project "tipofftv", root directory `website`). Courtside
  (sideload) checks a hidden folder there for `android.json` and the APK (`Updater.kt`); the Android workflow writes both
  into `website/public/` itself and commits them, so no site token is needed. Don't write the hidden folder name in
  docs or chat. **Never put "skip ci" in square brackets in a commit message**: Cloudflare then skips the deploy.
- Android TV: don't re-add `enableEdgeToEdge` on TV (3.150 removed it, it flickered black on Chromecast).
- **Fire Stick (every change that touches Android):** don't break older Fire Sticks (Fire OS 6 = Android 7.1, API 25,
  no Google Play services). Guard API 26+ calls (including `java.time`) with `Build.VERSION.SDK_INT`, don't depend on
  Play services, keep everything usable with just the D-pad remote and light on memory, and keep the Courtside
  self-update working. Before merging, the `Launch check` (`launch-check.yml`: opens the app on API 25 and 28
  emulators; automatic on `claude/` branches, else start it by hand) must be green. It only proves the app opens.
  The Android build also fails on calls too new for Android 7.1 (lint `NewApi`, both flavors): add a version check,
  don't suppress it.
- Android TV is tested on slow
  boxes (Chromecast): avoid work on the main thread, cache derived lists (`remember`/`derivedStateOf`), don't create
  `Regex` inside functions, don't re-publish unchanged lists. `settings.slowDevice` limits multiview on weak TVs.
- `AppModel` init order on Android matters: 3.13-3.16 closed at launch because a property was used before init.
- Android streams open as TS first (HLS fallback): HLS made providers count extra connections. Respect the provider's
  connection limit everywhere (multiview checks free connections; most users have 1-2).
- Apple TV: the Top Shelf target must stay `com.apple.product-type.app-extension`; the free Apple ID means no App
  Groups (prefs are shared through a Keychain access group instead).
- Code names lag UI names: the "Sports" tab is `Tab.HOME` / `.home`, the "Live TV" tab is `Tab.EPG` / `TVTab.epg`,
  "Group Categories" is the `vodGrouped` / auto-group pref, "Live scores" writes `hideScores`
  inverted. Don't rename code identifiers or prefs just to match labels (it breaks saved settings).
- Scores come from ESPN's public endpoints, polled every minute only while a game is live or starts within 15 min,
  and skipped behind full screen. Channels refresh at fixed slots (3/9/15/21 h local), even while watching; the guide by need (3.63, see
  GuideRefresh.kt / GuideRefresh.swift and docs/DECISIONS.md).
- UI text style: plain, short, friendly English; British-ish spelling in UI ("favourite", "colour").
- Comments explain *why* and often cite the version that introduced a behaviour ("2.98: ..."). Keep that habit; add
  a NOTES.md section for anything non-obvious you build.
- Sports' day tabs (3.64, expanded 3.65): `homeDay` 0 = today, 1-6 = later days. Home's lists (Android `home`, Apple `games(for:)` /
  `games(inLeague:)`) follow the picked day; anything that must stay on today (multiview picks) uses `games` /
  `todayGames(for:)`. Later-day games have no streams and open no game screen.
- Clutch Alert (3.64, updated 3.92 & 3.95) fetches only the leagues configured in Settings › Clutch Alert (`clutchLeagues`,
  default `nba,nfl`, independent of favourite sports) behind full screen (the normal score poll stays off there, 2.67).
  Keep `Clutch.isClose` thresholds identical on Kotlin and Swift. It stays on screen with live score updates until
  watched, dismissed (`✕` / Right + Select on TV full screen), or no longer close, and auto-hides after 10 s on Settings.
  3.98: on TV full screen OK switches to the alert's game and Back opens that game's screen (`takeClutchForBack` /
  `showClutchGame`); the banner also clears the moment you are already watching that game.
- Background player & Settings (3.71–3.98): `Background player` is On by default (Transparent browse
  mode; Off = Corner mini player). The 30s live score delay was removed in 3.98 (no setting, no delay logic; the old
  `scoreDelay` pref is deleted at launch). Settings tabs
  are `Premium → Sports → Account → Playback → Hide & Lock → Tips → About → Score sources → Changelog` (each app shows the ones it has); `Changelog` is capped at the 25 most recent
  updates for the current device.
- Apple TV see-through redraw (3.96): `Theme.backdropActive` is a plain static SwiftUI can't watch, so panels drawn
  before it flipped stayed dark until focus moved. `TVShell` now also sets `.environment(\.backdropActive, …)`; any TV
  view painting `Theme.card`/`raised`/`backdropActive` must read `@Environment(\.backdropActive)` (see `TVCardButtonStyle`).
- Live TV, matching & Apple TV polish (3.89–3.94): `TVGuideHeader` / `GuideHeader` time bar stays pinned at top while
  scrolling (3.93); dense short-clip EPG channels collapse to one Now & Next card (3.89); `Matcher.isRaptorsNetwork`
  only promotes 4K on Raptors **home** games (3.91); `Matcher` filters out broadcaster/4K channels already claimed by
  another overlapping game or sport (3.94); guide-less 4K channels borrow their HD version's guide via `FourKTwin` (3.121); `ScheduleCache` / `Cache.kt` save today + 3 future days on disk with
  official NHL/MLB (3.166: not NBA) and TV-guide fallbacks when ESPN is blocked by a VPN (3.94); Apple TV `scenePhase == .background`
  stops active/pinned live streams and calls `DisplayMatcher.reset()` so waking overnight never leaves a black
  backdrop (3.90).
- Game screen mini guide (3.97): game screens draw their streams with the Live TV timeline rows (Android `GuideRow`
  with `tags`/`isGame`; Apple `TVGuideRow`, `IOSGameGuideRow`, Mac `GameStreamLine`). Window and "is this the game"
  rules are `Guide.gameWindowStart` / `GameGuide.windowStart` and `Matcher.isGame`; keep Kotlin and Swift in step.
- Owner workflow & communication: reply in plain, simple English (no code jargon) with a short time breakdown at the
  end of each completed task; auto-run git commits/merges (`--no-ff`)/pushes and CI checks without prompting.
- Commit messages: start with the version and a plain summary, e.g. `3.62: Arena Night on Mac; ...`.
- Before big layout changes, make a quick mock-up and get the owner's OK; the owner tests on real devices and
  reports by version number.
