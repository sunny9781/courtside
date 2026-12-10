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
- **No catch-up/replay** for now. "Watch replay" on finished games is a later phase of the VOD plan.
- **No built-in VPN or proxy** (removed in 2.60). Reason: Google Play rejects VPN code in non-VPN apps; people use
  their VPN provider's app or a router VPN.
- **Friendly to 1-2 connection plans.** Reason: most people have one provider connection. Streams must start and stop
  cleanly; multiview checks free connections and never exceeds the plan's total (phones use the total, TVs the live count).
- **No server, no AI keys, nothing big on the device** for sorting categories. Reason: the owner rejected user-entered
  AI keys, a ~25 MB on-device model (too big for Chromecast), any Gemini key and server deploys. Instead a
  dictionary Claude writes (`android/sorting_dictionary.py` → `sorting.json`, 19 KB) plus a "Move to folder" menu (3.22).
- **Adult content:** one Settings › Hidden switch hides or shows it everywhere, hidden by default (3.26, 3.38); turning it on asks for a parental PIN, 0000 until changed (3.64).
- **Sports shows Today plus the next six days** as tabs ("Thu 10th"; two days in 3.64, six from 3.65, Sunny); later
  days are start times only. Phones scroll the row sideways.
- **Clutch Alert** (3.64): a small, self-dismissing banner while watching when a favourite-sport game is close near the
  end, with a one-press switch. Favourite sports only (NBA + NFL when none are favourited).
- **Keep it free:** public repo (free GitHub Actions minutes), free Apple ID signing for Apple TV/iPhone, $0 Actions
  budget. The $99/yr Apple developer account is parked.

## Platforms and distribution

- **Mac first, then Apple TV, iPhone/iPad, Android TV, Android phones.** Mac is Apple Silicon only.
- **Mac builds and releases stay on GitHub** (self-updating zip, no DMG). Reason: the owner doesn't want anything
  running in the background on their Mac or to double-click local builds.
- **Apple TV and iPhone are installed from the owner's Mac** with free signing (weekly reinstall) via a shortcut.
- **Android is sideloaded** (Downloader app, `is.gd/courtsidetv`) and updates itself.
- **TipoffTV** is the Google Play build of the Android app (flavor `play`, package `com.sunnysideappsca.tipofftv`,
  studio Sunnyside Apps, one app for TV and phones). Name chosen over GridlineTV/TidyTV/CourtsideTV because those
  were unclear or taken. Plan: launch free to see if Play accepts it, then consider a private repo and a paid tier.
  TipoffTV hides Courtside's changelog and has no updater (Play handles updates).
- **Scores from ESPN** during closed testing; before production move them behind a small server and a licensed API.
- **Demo login** (`demo`/`demo`/`demo`) with invented channels, games and freely licensed test videos, for Play
  reviewers and screenshots. Not needed on the Mac.
- **Android TV updates auto-download only while nothing plays,** then show an orange Install update button (3.13).
- **Windows version** that copies the Mac app was asked for (Nov 2026); not built yet.

## Navigation and layout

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
- **Finished games** go under a "Finished" entry (2.45) on TVs, Mac and Android phone; iPhone/iPad puts them back in
  their league, sorted last (3.3).
- **Corner mini player on TVs,** at the top on the Mac; iPhone/Android phone pin it above the tabs.
- **Full screen when you pick a channel** (toggle, on by default, 3.29); a pick while the mini player plays replaces
  it there. Mac excluded: click = mini player, double-click = full screen.
- **Phones get touch-first designs** (portrait, holds, swipes), modelled on the iPhone app; tablets get a sidebar.
- **Phone sign-in by QR code** only on the TV apps (Mac and phones have keyboards).
- **Look: "Arena Night" colours on every app** (TVs 3.59, phones/tablets 3.60, Mac 3.62) with **layouts unchanged**.
  Reason: the owner liked mockup A's colours but didn't want layouts to change. Panels stay solid (no blur) so slow
  boxes aren't slowed.

## Live TV (EPG)

- **Timeline guide** (option C mock-up): cells coloured by sport, orange now line, live programmes stand out,
  ended/upcoming dimmed (ended in grey on Android) (3.41/3.42). Inspired by the UHF app on Apple TV.
- **No what's-playing panel;** the bottom now-playing bar shows it.
- **Favourites first, hide by hold;** Settings › Hidden lists everything hidden.
- **Folders for any provider:** own countries (USA, UK, Canada, Australia, NZ, Ireland, Caribbean) at the top level,
  others under Country › Foreign; Sports has 4K, PPV, International, leagues. Swift and Android must place every
  category identically (CI-checked).
- **Channels refresh at fixed times** (3/9/15/21 h local) and **even while a stream plays** (2.49).
  Reason: keep the lists fresh for one-connection users; the owner accepted the risk for providers that count API calls.
- **The guide refreshes by need, not by clock** (3.63, GuideRefresh.kt/.swift): a full download when under 3 h is left
  (5 h while nothing plays), none, or a day old; hourly "changed?" checks (ETag / Last-Modified, 304 = nothing
  downloaded); empty channels filled from Xtream's get_short_epg; Android also refreshes in the background
  (WorkManager GuideWorker), Apple on open/resume. The owner picked ideas 1-4 (not a refresh-interval setting).
- **Back from full screen lands on the channel you flipped to** (3.25/3.33).

## Game screen and matching

- **First non-4K stream autoplays.** Streams sorted by measured quality, then fps, HDR, sound (Atmos > Dolby+ >
  5.1 > stereo), then matcher order (2.14/2.15). "No sound" streams go last.
- **Wrong-sport feeds are dropped:** a channel whose guide shows another sport at the game's time (NFL on an NBA game)
  isn't listed (3.45/3.46). Reason: Sky Sports showing NFL appeared on an NBA game.
- **Raptors:** TSN 4K / Sportsnet 4K go in the top 4K section on games those networks show (3.48/3.49); TSN's
  published 4K schedule beats the channel's guide.
- **NFL RedZone** is a slim full-width bar on Home while NFL is live, opening a normal game screen (2.41/2.42).
- **Auto-switching to another stream on failure is off by default** (opt-in). Stalls keep the connection; frozen
  pictures reopen the same stream, never another one.
- **Hide SD streams** lives in Settings › Hidden (3.61).

## Playback

- **Frame-rate badges show the true rate** (59.94, 29.97, 23.98), whole numbers only when exact (3.57; undoes 2.79).
- **Refresh-rate matching:** a black blink only when entering full screen with a different rate is accepted; a fix
  that switched rate in the mini player was dropped. Don't redo it unless asked.
- **Playback stats:** one top-right panel, toggle-only (Android 3.30), shown with the centre-button info on TVs.
- **Apple TV 4K uses the HDR player (KSPlayer),** falling back to VLC if no picture in 7 s; VLC for everything else.
- **Android full screen always uses SurfaceView;** the TV's own Match content setting decides HDR.
- **Multiview:** up to 4 tiles (Android 3.10, Apple 3.36), tiles fill the screen with no header (3.14), the stream with
  sound carries on seamlessly when leaving (2.98). iPhone stacks tiles vertically. "Select" behaviour is a setting.
- **iPhone:** picture in picture yes, sound continuing on the lock screen no. Films get PiP and Chromecast (3.40 Android,
  3.62 iPhone).
- **Lite mode is gone for good** (3.39). Reason: make slow paths faster instead. Don't bring it back.

## Working rules for contributors

- **Every user-visible release gets a `Shared/Changelog.swift` entry** (next version, Eastern time, tagged per app);
  it feeds Settings › Updates › What's new in each app and sets the build's version.
- **Run the build checks, then merge to main without asking** once they pass. Reason: the owner wants releases to go
  out automatically; merging to main is the release.
- **Build features on Android first, then port to Apple apps in one batch.** Reason: saves time and credits.
- **Batch requests into one release;** for big multi-app batches, work on the apps in parallel.
- **Mock up big layout changes first.**
- **Report when a release is actually published** (after the main workflows finish), not just merged.
- **Never log or share stream URLs;** they contain the Xtream login.
