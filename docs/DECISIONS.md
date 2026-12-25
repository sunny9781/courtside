# Decisions

Product and design rules the owner has settled. Each has a one-line reason where one is known, and the version
it shipped in where that helps. Newer decisions override older ones; where a rule was reversed, both are noted.
Details and code pointers are in `NOTES.md`.

## Product scope

- **Sports first, one entry per game.** Home shows one card per game; opening it lists every matching stream.
  Reason: no existing IPTV app (TiviMate, UniPlayer, IPTV Player Zero, TVPRO...) organises streams around games.
- **Basketball matters most;** coverage was expanded to all sports, with simple icons per sport.
- **Clean categorisation is "the whole point of this app".** Channels, movies and series go into nested folders
  (Country › India › Punjabi, Hindi...) that work for any provider, with nothing hand-listed per provider (3.7, 3.12, 3.15).
- **Movies and series (VOD) are in** (3.1 Android, 3.35 Apple). Reverses the original "no VOD" requirement.
- **Logins supported:** Xtream Codes, M3U playlists (2.96), Stalker/MAC portals (3.21 Android, 3.44 Apple; a trial,
  to be removed if it doesn't work with real portals). Several saved accounts, one active at a time (2.92).
- **Start over and catch-up** (3.172, Sunny 2026-12-25; reverses "no catch-up") wherever the provider keeps an archive (Xtream `tv_archive`): hold a channel. It plays in the film player and counts as part of "Pause, rewind and catch-up" (Premium, Claude's choice). Not for M3U or portal logins.
- **No built-in VPN or proxy** (removed in 2.60). Reason: Google Play rejects VPN code in non-VPN apps; people use
  their VPN provider's app or a router VPN.
- **Friendly to 1-2 connection plans.** Reason: most people have one provider connection. Streams must start and stop
  cleanly; multiview checks free connections and never exceeds the plan's total (phones use the total, TVs the live count).
- **No server, no AI keys, nothing big on the device** for sorting categories. Reason: the owner rejected user-entered
  AI keys, a ~25 MB on-device model (too big for Chromecast), any Gemini key and server deploys. Instead a
  dictionary Claude writes (`android/sorting_dictionary.py` → `sorting.json`, 19 KB) plus a "Move to folder" menu (3.22).
- **Parental PIN:** a switch in Settings › Hide & Lock, off by default, that locks the channels and categories you pick with a PIN
  (0000 until changed). It's described only as a way to lock channels: the words "adult content" appear nowhere in the
  apps, and nothing is hidden because of its name (3.157, Sunny 2026-12-22; replaces the Adult content switch of
  3.26/3.38/3.64). With the PIN on, 18+ names start out locked. Asked once until the app is left.
- **Connection log:** Courtside only, not TipoffTV (3.157).
- **Sports shows Today plus the next six days** as tabs ("Thu 10th"…); later days are start times only (3.64, expanded 3.65).
  A switch in Settings › Sports, on by default (3.165, Sunny).
- **Clutch Alert** (3.64, updated 3.92 & 3.95): a small banner while watching when a watched league's game is close
  near the end, with a one-press switch. Stays on screen with live score updates until watched, dismissed (`✕`
  button; Right + Select in TV full screen), or the game stops being close; auto-hides after 10 s when on the Settings
  tab. Configured in Settings › **Sports** (3.161) with whole-sport and individual league toggles (NBA and NFL
  on by default, independent of favourite sports).
- **Live scores** (3.156, Sunny 2026-12-22; it was "Hide scores", 3.118): a Settings › Sports switch (3.161), stored as
  `hideScores` (its opposite). Free in every app since 3.164 (Sunny 2026-12-23): the data
  isn't licensed, so it isn't charged for directly. It was Premium in 3.156–3.163. On unless switched off. Off means no score is
  kept anywhere, not just hidden: scores are dropped the moment a game list is read (ESPN's list always carries them,
  but it's still needed for start times, live/finished and matching), wiped from the saved list, and the minute-by-minute
  live checks stop (list every 5 min). Clutch Alert still fires, keeping only "close or not", and never shows the score.
  The **game clock** is free too, and stays when Live scores is off. Clutch Alert stays Premium (Sunny, 2026-12-23).
- **Keep it free:** free GitHub Actions minutes (the repo stays public until Google Play puts TipoffTV live in production, then goes private; Sunny 2026-12-22), free Apple ID signing for Apple TV/iPhone, $0 Actions
  budget. The $99/yr Apple developer account is parked.

## Platforms and distribution

- **Mac first, then Apple TV, iPhone/iPad, Android TV, Android phones.** Mac is Apple Silicon only.
- **Mac builds and releases stay on GitHub** (self-updating zip, no DMG). Reason: the owner doesn't want anything
  running in the background on their Mac or to double-click local builds.
- **Apple TV and iPhone are installed from the owner's Mac** with free signing (weekly reinstall) via a shortcut.
- **Android is sideloaded** (Downloader app, the private install link) and updates itself from a hidden folder on tipofftv.ca (3.146+, website in `website/`, deployed by Cloudflare).
- **TipoffTV** is the Google Play build of the Android app (flavor `play`, package `com.sunnysideappsca.tipofftv`,
  studio Sunnyside Apps, one app for TV and phones). Name chosen over GridlineTV/TidyTV/CourtsideTV because those
  were unclear or taken. Launched free, then the repo went private and the paid tier (Premium) came in 3.145.
  TipoffTV hides Courtside's changelog and has no updater (Play handles updates).
- **Scores from ESPN** during closed testing; before production move them behind a small server and a licensed API.
- **Demo login** (`demo`/`demo`/`demo`) with invented channels, games and freely licensed test videos, for Play
  reviewers and screenshots. Not needed on the Mac.
- **Android TV updates auto-download only while nothing plays,** then show an orange Install update button (3.13).
- **Windows version** that copies the Mac app was asked for (Nov 2026); not built yet.

- **Fire Stick support is a must** (Sunny, 2026-12-22): no change may break the Android app on Fire Sticks, older ones
  included (Fire OS 6 = Android 7.1, no Google Play services). Why it needs care: the compiler accepts calls too new for
  Android 7.1 (3.135 used `java.time`, so Courtside closed at launch there until 3.149), so the Android build now runs
  lint's `NewApi` rule and stops on them. It doesn't check what's inside libraries or other on-device behaviour. Play services
  features such as Chromecast must stay optional. Fire OS 5 and older are below `minSdk 25` and not supported.
- **Apple apps are called TipoffTV** (3.160, Sunny 2026-12-22): same name and artwork as the Play build, fully unlocked,
  marked "TipoffTV (unlocked)" in Settings. "Courtside" remains the Android sideload app and the internal names.

## Premium (TipoffTV paywall, Sunny 2026-12-17)

- **Free:** Live TV guide, today's games with live scores and the game clock, one login, channel playback, movies and series.
- **Premium:** tapping a game to open its feeds, multiview, several logins, automatic country/language folders
  (Live TV and Movies/Shows "Group Categories"), Clutch Alert, playback stats, green/amber/red feed indicators,
  transparent player, parental PIN (locking channels), favourites, recently watched. Since 3.156 (Sunny
  2026-12-22) also hiding channels / categories / folders and Hide
  SD streams; since 3.161 (Sunny 2026-12-22) also favouriting and hiding sports and leagues,
  and pausing and rewinding live TV (audio language and subtitles stay free). What's already hidden stays hidden without Premium, and showing it again is always free.
- **Manage or cancel (3.161, Sunny):** no button on TVs (no browser or Play page there; Fire TV opened Downloader). The panel says to use
  the Play Store on a phone or play.google.com on a computer instead. Phones keep the button, which opens Google Play.
- Settings has its own **Premium** and **About** tabs in TipoffTV (3.156; they were under Account / General).
- **Prices:** $1/month, $6/year, $12 lifetime, set in Play Console (the app shows Play's prices). A free trial is an
  offer on a base plan in Play Console; the app uses it if present (`Premium.USE_TRIAL`). 7-day free trials are active (3-day until 2026-12-25).
- **Switched on since 3.145** (`Premium.LOCKS_ON = true` in `Premium.kt`): one constant; locks only ever apply to the Play
  flavor. Courtside (sideload) and the Apple apps are never locked.
- Locked features stay visible with a lock and a short reason; switches read Off and open the one Premium panel.
- Without Premium the parental PIN is off, so nothing asks for it (3.157).
- Demo login counts as Premium (Play reviewers). No hidden friend mode: friends use Play license testing or promo codes.

## Navigation and layout

- **UI review rules (3.124, Sunny 2026-12-18; review page https://claude.ai/artifact/NgRix9pjJniPQ6S1VvAE5i):**
  score cards strictly by start time (finished games stay in place); finished cards greyscale except the winner's
  logo, name and score (gold until 3.164, dark green since 3.165); "No feeds" in grey, red only for real problems; live score colours are a Settings
  choice ("Red and green scores", default on; off = white leader, grey trailing); TV text never under 23 pt on Apple
  TV / 11.5 sp on Android TV (scale 23 / 25 / 29 / 34 / 48, Android `tvType` in `Label`); the guide's now line sits
  behind programmes and live shows get a bottom progress bar; the open TV rail is solid with a dark veil over the page;
  TV Settings uses switches, left-aligned headings and a right margin. Phone sports/leagues stay at the bottom of the
  screen for thumb reach (Sunny: don't move them to the top).

- **TVs: navigation from a left rail,** no top bar (Android 2.4, Apple TV 2.24). The rail shows names while focused
  (3.38, undoing the icons-only 2.38); open rail shows "Connections" and "Version x" / "Update to x" (3.55).
- **Moving through rail tabs doesn't switch pages;** click or Right opens the tab. Right lands on the page's left
  menu; going back lands on the selected item. Reason: natural remote navigation.
- **Back order on Android TV** = page → left panel → current tab → Sports tab → exit, like Apple TV (1.96).
- **Tab names:** "Sports" (was Home, 3.38) and "Live TV" (was EPG, 3.54). Code names unchanged.
- **Home uses score cards,** sized to fill the row, running beside the mini player (not one-line rows).
- **TV Home has no league side menu** (Android 3.11, Apple TV 3.34): leagues one under the other with centred
  headings; hide a league by holding its score card. A league heading shows even with one league (3.42/3.43).
- **One league per row** on TVs and Mac (2.48, after trying packed rows). Only phones pack leagues.
- **League chips in a fixed popularity order,** not by favourites (1.96).
- **League chips on TV sport pages only when they're needed** (3.165, Sunny): 2+ leagues with games and more than one screen of
  them. One league at a time, the most popular first, All last. When everything fits, no chips, every league under its heading.
- **Leagues fold on Live Now only** (3.165, Sunny); sport pages always show their games.
- **On sport pages, live game cards have an orange outline that stays orange when selected** (3.165), **but not on Live Now**, where
  everything is live (3.166, Sunny). **The selected card on a TV is lighter purple, not
  white** (3.165, Sunny), so live games and score colours can be told apart while scrolling. Other TV buttons still turn white.
- **Finished games** go under a "Finished" entry (2.45) on TVs, Mac and Android phone; iPhone/iPad puts them back in
  their league, sorted last (3.3).
- **Background player / Transparent browse mode (3.71–3.88):** Enabled by default (`Background player` in Settings ›
  Playback: On = Transparent, Off = Corner). In full screen on TV, press Back → Transparent backdrop; press-hold Back
  (Android) / press-hold Play-Pause (Apple TV) → Corner mini player; press Play/Pause to return to full screen.
  Transparent mode renders outline-only cards and Settings panels (including Tips), a readable side menu, and a fully
  transparent bottom now-playing bar (3.84–3.85). On Apple TV these views must read `@Environment(\.backdropActive)`
  so they turn see-through the moment the transparent player starts (3.96).
- **Corner mini player** (when Background player is Off) on TVs, at the top on the Mac; iPhone/Android phone pin it
  above the tabs.
- **Picking a channel or game feed goes straight to full screen** (3.103, Sunny; reverses 3.70–3.102): the corner /
  transparent player only appears when backing out of full screen. Game screens don't auto-play a feed on open. Mac:
  click on a stream = full screen (guide: click selects, double-click/Return = full screen).
- **Game feed rows (3.103):** tags at the end of the row (TVs, Mac; phones under the name), quality as a green/amber/red
  outline instead of a dot, and once the game is on the mini guide starts at its half hour.
- **Game feed rows, again (3.107, Sunny):** quality (green/amber/red) is a thin bar on the left edge of the row, inside the orange now-playing outline (which stays), not an outline of its own. Chips stay on the right but are stacked 2 x 2 (up to four: quality, fps, sound, HDR) on every app, phones included (phones narrow the channel column to make room). Supersedes the 3.103 outline and "phones keep tags under the name".
- **Quality bar outside the row (3.109, Sunny):** the 3.107 bar moved from inside the channel tile to the gutter just left of it (always reserved on game rows so they line up; the time header is shifted to match). Same colours, all apps.
- **TV Settings look (3.167, Sunny picked it from mockups):** a big page title, orange group headings, short rows (name and value only) and one side
  panel that explains the setting you're on, with its choices. No text under 14 sp (28 px); long explanations never go back under every row.
  Rarely changed Playback settings sit under Advanced at the bottom. Tips stays full width, one panel at a time.
- **Settings structure (3.84, updated 3.163):** tabs ordered `Premium → Sports → Account → Playback → Hide & Lock → Tips → About`
  (Sunny, 3.163; Hide & Lock was "Hidden" until 3.164), then `Score sources → Changelog`; each app shows the ones it has, and phones and the Mac keep General and
  Movies & Shows after Playback. On phones they read left to right. Settings first opens on the first tab. On TVs: Removed `General` and `Movies & Shows` tabs. `Channels & Guide` (including `Refresh now`) lives under
  `Account`; Version sits at the top of `Changelog` (or `Account` on TipoffTV). Movies & Shows tabs always appear when
  the provider has VOD, with in-screen `Refresh list`, `Clear Continue watching`, and press-hold per-title watch
  history reset. `Changelog` shows only the last 25 entries relevant to the current device.
  **Sports** (3.161, Sunny: "put everything sports related in there") holds scores, the sports and leagues to show, then
  Clutch Alert (3.162 order); **Hide & Lock** keeps the parental PIN and hidden channels and categories. Same on every app.
  **Premium** (TipoffTV on Android) shows every Premium feature with a picture drawn in code (`PremiumPictures.kt`), for
  people with and without Premium, with no locks or "Available with Premium" under them (3.164: the plans are at the top); example pictures live only there. A new Premium feature needs a picture too.
- **Names:** the small video in the corner is the "corner mini player" in anything the user reads (3.162, Sunny).
- **Sports & score cards (3.69–3.84):** Removed `Live (4K)` section; `Live` / `Live Now` have no future day tabs.
  Score cards stay 3 per row by default (including NCAA); only Cricket and Fighting widen to 2 cards per row for long
  team/fighter names.
- **Phones get touch-first designs** (portrait, holds, swipes), modelled on the iPhone app; tablets get a sidebar.
- **Phone sign-in by QR code** only on the TV apps (Mac and phones have keyboards).
- **Look: "Arena Night" colours on every app** (TVs 3.59, phones/tablets 3.60, Mac 3.62) with **layouts unchanged**.
  Reason: the owner liked mockup A's colours but didn't want layouts to change. Panels stay solid (no blur) so slow
  boxes aren't slowed.

- **Open on last channel** (3.170, Sunny): TVs only, not "the next day" (5 AM turnover, plus 4 hours either way).
- **The app speaks English, French and Spanish** (3.173, Sunny 2026-12-25). New visible text needs a line in
  `Shared/l10n/translations.tsv`.
- **Game-start alerts are free** (3.171, Sunny asked for alerts 2026-12-25). TVs (Apple TV, Android TV) can only alert while the app is open.
- **Favourites and hiding are free** (3.170, Sunny 2026-12-25): channels, categories, sports, leagues. Hide SD streams and
  recently watched stay Premium. This wins over older Premium lines below.
- **Free trial: 7 days** (Sunny 2026-12-25, was 3). Set in Play Console; change the website's trial FAQ when Play has it.

## Live TV (EPG)

- **Timeline guide** (option C mock-up): cells coloured by sport, orange now line, live programmes stand out,
  ended/upcoming dimmed (ended in grey on Android) (3.41/3.42). Inspired by the UHF app on Apple TV.
- **No what's-playing panel;** the bottom now-playing bar shows it.
- **Favourite channels stay in their folder (with a heart) and are also in Favourites (3.126);** favourite folders still come first. Hide by hold; Settings › Hide & Lock lists everything hidden.
- **Folders for any provider:** own countries (USA, UK, Canada, Australia, NZ, Ireland, Caribbean) at the top level,
  others under Country › Foreign; Sports has 4K, PPV, International, leagues. Swift and Android must place every
  category identically (CI-checked).
- **Channels refresh at fixed times** (3/9/15/21 h local) and **even while a stream plays** (2.49).
  Reason: keep the lists fresh for one-connection users; the owner accepted the risk for providers that count API calls.
- **The guide refreshes by need, not by clock** (3.63, GuideRefresh.kt/.swift): a full download when under 3 h is left
  (5 h while nothing plays), none, or a day old; hourly "changed?" checks (ETag / Last-Modified, 304 = nothing
  downloaded); empty channels filled from Xtream's get_short_epg; Android also refreshes in the background
  (WorkManager GuideWorker), Apple on open/resume. The owner picked ideas 1-4 (not a refresh-interval setting).
- **Back from full screen lands on the channel you flipped to** (3.25/3.33), with immediate channel focus return on
  Apple TV (3.88) and a focus-isolated Filter bar above categories (3.86).
- **Sticky guide time bar** (3.93): Live TV guide time header stays pinned at the top while scrolling channels and search
  results on TVs.
- **Short-clip channels collapse** (3.89): dense channels (8+ clips averaging <20 min in a 3 h window, e.g. 24/7 music
  videos) collapse into one readable full-width Now & Next card.
- **Voice search & category browsing** (3.79): voice dictation auto-submits when speech finishes; browsing category
  folders clears active search results.

## Game screen and matching

- **The game screen is a mini Live TV guide** (3.97, Sunny): the matched streams as timeline rows from the half hour
  before tip-off, the game's own programmes in the sport colour and other shows dulled ("not this game"), quality
  tags under each channel name. Reason: one look across Live TV and games, and the guide shows which feeds really
  carry the game.
- **First non-4K stream autoplays.** (2.14/2.15)
- **Feeds on a game screen keep their place** (3.164, Sunny; replaces sorting by measured quality): within a section, the surest
  match first, then the provider's own channel order. Nothing measured while playing moves a row; dots and stats still show.
- **Long lists in Settings fold** (3.164, Sunny): they start folded with a short count by the heading; short panels stay open.
- **Wrong-sport & wrong-game feeds are dropped:** a channel whose guide shows another sport at the game's time
  (NFL on an NBA game) or whose name/guide is already claimed by another overlapping game isn't listed via
  broadcaster/4K matching (3.45/3.46, strengthened 3.94). Reason: Sky Sports / 4K feeds showing NFL appeared on NBA
  games.
- **Resilient schedules (game cards first, live scores second, 3.94):** ESPN requests use browser headers, gentle
  batching (max 4), and a backup host retry. Today + the next 3 days are saved on disk (`schedule-cache.json` /
  `schedule.json`) so game cards appear instantly even if ESPN is blocked by a VPN; official NHL/MLB schedules
  (not the NBA's since 3.166, Sunny: its site was blocked with the VPN on and off)
  and TV-guide event matching serve as automatic fallbacks, with a quiet non-blocking notice if live scores can't be
  updated.
- **Raptors:** TSN 4K / Sportsnet 4K go in the top 4K section on Raptors **home** games only (`Matcher.isRaptorsNetwork`,
  3.48/3.49, restricted to `game.home` in 3.91); TSN's published 4K schedule beats the channel's guide.
  3.105: only the confirmed network's 4K channel is promoted; a confirmed 4K channel whose guide shows another game/sport at game time is dropped.
  3.121: 4K channels with no guide borrow their HD version's guide (`FourKTwin`, same in Swift/Kotlin, parity-checked by scripts/fourk-twin in check.yml); exact name first, else the network's regional feeds.
- **NFL RedZone** is a slim full-width bar on Home while NFL is live, opening a normal game screen (2.41/2.42).
- **No auto-switch on stall** (removed in 3.84): stalls keep the connection; frozen pictures reopen the same stream,
  never another one.
- **Reliability dots** (`StreamStats`, 3.84): red/yellow dots recover cleanly to green once a stream plays smoothly for
  2+ minutes (including live streams).
- **Hide SD streams** lives in Settings › Playback (3.162, Sunny; it was in Hidden since 3.61).
- **Match frame rate** is off until someone switches it on (3.162, Sunny). Anyone who set it before keeps their choice.

## Playback

- **Frame-rate badges show the true rate** (59.94, 29.97, 23.98), whole numbers only when exact (3.57; undoes 2.79).
- **Refresh-rate matching:** a black blink only when entering full screen with a different rate is accepted; a fix
  that switched rate in the mini player was dropped. Don't redo it unless asked.
- **No game cards from the TV guide for sports with a feed (3.106, Sunny):** the guide lists replays and old games, which appeared as live/upcoming games with no score. Removed both the 3.100 extra source and the 3.94 last-resort fallback. The guide is only for matching channels to real games and Live TV. Sports with no feed at all (pickleball…) still use guide cards. Don't re-add guide games for NFL etc.; the NFL-when-ESPN-blocked gap stays open (needs a real NFL source).
- ~~TV guide as extra game source (3.100)~~ superseded by the entry above: always on, for every sport with a feed except fights/tennis/racing/golf; matchup-shaped titles only, deduped by teams + start time against ESPN/league games; ESPN keeps the scores. Score sources panel is Courtside-only (hidden in TipoffTV).
- **Score sources test (3.99, Sunny):** a manual test panel (VPN off / on buttons), not automatic logging of the real fetches; results are kept in memory only.
- **No live score delay (3.98, Sunny):** the 3.95 `Delay live scores (30s)` setting and its logic were removed on all apps;
  scores always show as soon as they arrive. Don't bring it back as a setting that flips behaviour.
- **Clutch Alert on TV full screen (3.98, Sunny):** OK switches to the alert's game; Back opens that game's screen
  (feed list / mini guide) instead of the old Back. The banner clears once you are watching that game.
- **Stats for nerds on game screens** (3.113, columns since 3.116 Android, 3.119 Apple apps): plain aligned columns at the end of each
  feed row (RES, MBPS, FPS, HDR, AUDIO), not a separate panel (Sunny). Always on (3.175), Premium (STATS).
  Only real numbers: the playing feed's Mbps live, other feeds from their last real play on this device, never-played
  feeds only the name's resolution (grey). No background probing of feeds (one-connection plans). Values and
  headings centred in their columns (3.122, Sunny).
- **Pause and rewind live TV** (3.159, Android): 5 minutes at most, "very cautious of storage" (Sunny): always leaves 750 MB
  free, turns itself off when room is short, deletes what it saved when the channel changes or the app closes. Small devices
  save only while paused. Premium in TipoffTV (3.161, Sunny); locked, nothing is saved. Not on Apple (see NOTES.md).
- **Audio language and subtitles on live TV** (3.158): shown only when the channel really sends a choice, never as an
  empty menu. The choice is remembered for later channels. Free.
- **Stats for nerds switch** (3.175, Sunny, replaces 3.164): only the full-screen player panel. The game screen's columns
  are always on (Premium on Android: locked users see neither columns nor chips); the old row chips are gone.
- **"Stats for nerds" name** (3.112): Sunny chose it as the official user-facing name for the playback stats display.
- **Playback stats & full-screen overlay** (3.80–3.81): channel info, resolution/fps chips, and compact stream metrics sit
  at the top; recent channel history sits along the bottom. Playback stats are toggle-only on Android (3.30), shown with
  the centre-button info on TVs.
- **Apple TV 4K & HDR** (3.82, 3.85–3.86, 3.90): simplified to a single HDR/frame-rate toggle; KSPlayer handles 4K HDR,
  falling back to VLC if no picture in 7 s. `HDROptions.updateVideo` reports HDR and SDR immediately during stream open
  (no 2 s `pollHDR` delay) to avoid double flicker. Leaving/sleeping Apple TV (`scenePhase == .background`) stops any
  active/pinned live stream and calls `DisplayMatcher.reset()` so waking overnight never leaves a black backdrop.
- **Android full screen always uses SurfaceView;** the TV's own Match content setting decides HDR.
- **Multiview:** up to 4 tiles (Android 3.10, Apple 3.36), tiles fill the screen with no header (3.14), the stream with
  sound carries on seamlessly when leaving (2.98). iPhone stacks tiles vertically. "Select" behaviour is a setting.
- **iPhone:** picture in picture yes, sound continuing on the lock screen no. Films get PiP and Chromecast (3.40 Android,
  3.62 iPhone).
- **Lite mode is gone for good** (3.39). Reason: make slow paths faster instead. Don't bring it back.

## Working rules for contributors

- **Every user-visible release gets a `Shared/Changelog.swift` entry** (next version, Eastern time, tagged per app);
  it feeds Settings › Updates › What's new in each app and sets the build's version.
- **Plain, simple English in user replies:** avoid code jargon, symbol names, or file paths unless asked; include a
  brief time breakdown after completing tasks.
- **Run the build checks, then merge (`--no-ff`) and push to `main` without asking** once they pass. Reason: the owner
  wants releases to go out automatically; merging to main is the release.
- **One shared Swift packages folder** (`build-packages/`) for all local Apple builds (2026-12-15). Reason: each build
  folder kept its own ~6.4 GB copy of VLCKit/FFmpegKit/KSPlayer. Keep it when cleaning build caches.
- **Clean local build caches** (`build-tv`, `build-mac`, `build-ios`) after local `xcodebuild` checks, and save the latest
  TipoffTV `.aab` into `shortcuts/` (replacing the previous version) after Android releases, using `scripts/fetch-aab.sh` on the Mac.
- **Checks run by themselves; merge with `scripts/merge-main.sh` (2026-12-19).** Reason: the Apple/Android checks used to
  be started by hand and were skipped (3.33 broke Android on main); parallel threads kept taking the same version number.
  Every non-main push runs `check.yml` (+ `android.yml` for `android/`); `merge-main.sh` merges main and renumbers the
  Changelog entry. Branch protection on main is deliberately NOT on: threads merge `--no-ff` straight to main and it would
  stop them. For visible changes the thread looks at demo-mode screenshots (`.claude/skills/verify`: `ios-screens.yml` /
  `screenshots.yml` on the branch) or the report says "not device-tested". The screenshot runs are not automatic (slow, Mac minutes).
- **Keep handoff docs in sync:** `AGENTS.md`, `GEMINI.md` (identical copy), `CLAUDE.md`, `NOTES.md`, `docs/DECISIONS.md`.
  `docs/CHANGELOG.md` is history only now (no new line per release; `Changelog.swift` is the source).
- **Build features on Android first, then port to Apple apps in one batch.** Reason: saves time and credits.
- **Local Apple builds: one app at a time, never parallel, with `scripts/build-guard.sh`** (2026-12-17). Reason: Mac +
  Apple TV + iPhone built together pushed the project to ~129 GB and froze the MacBook Air. Supersedes the 2026-12-16
  "build in parallel" speed-up rule. `build-packages/` is kept unless space is low. Keep at least 10 GB free; one Apple build at a time across all threads;
  close Xcode/simulator when idle; clear old DerivedData now and then. Enforced by `scripts/build-lock.sh` (builds queue; none start under 10 GB free). Compile checks use the simulator or Mac only (no signing/archive/install unless needed), and one quick
  compile check (`scripts/compile-check.sh`) runs before any full build.
- **Batch requests into one release;** for big multi-app batches, work on the apps in parallel.
- **Mock up big layout changes first.**
- **Report when a release is actually published** (after the main workflows finish), not just merged.
- **Never log or share stream URLs;** they contain the Xtream login.
