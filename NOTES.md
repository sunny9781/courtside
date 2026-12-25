# Courtside: project notes

Look things up here by searching for the feature you touch (it is long; don't read it all). Keep sections current.
Workflow since 2026-12-19: checks run on every branch push; merge with `scripts/merge-main.sh` (see docs/DECISIONS.md).

## 3.177 Mac Sports spacing (Sunny)
- Score cards at least 300 pt (were about 224, which cut off "STARTS…"/"LIVE…"); day chips, league chips and cards share
  a 32 pt left edge. Not device-tested.

- Game screen: the header's width-only `Color.clear` spacer stretched vertically (the big gaps). Now one grid like the
  TVs (`GameDetailView.gridHeight` 48), no category sidebar or forced scroll bar.

## 3.176 Mac mute button (Sunny)
- Speaker button in the Mac full-screen bar and mini player buttons (and M in full screen), using
  `PlaybackController.setMuted`. MainView unmutes once nothing is playing. Pop-out window and movies unchanged.

## 3.175 Feed stats always on (Sunny, all apps)
- Settings › Stats for nerds now only switches the full-screen player panel. Game screens always show the RES / MBPS /
  FPS / HDR / AUDIO columns; the old row chips are removed. Android keeps them Premium (locked = nothing at the row end).
  Phone feed cards already showed their stats as chips and are unchanged.

## 3.174 Game screen grid (Apple TV + Android TV, Sunny 2026-12-25)
- The TV game screen is one grid: header, categories and feed rows are all one height (Apple `TVGuide.gridHeight` 72pt,
  Android `Guide.gridHeight` 40dp) with the same gap. "All" starts one row down, level with the first feed. The header
  and stats type is bigger (`large` on `TVGuideHeader`/`GuideHeader`, `FeedColumns.tvGrid` on Android; tablets unchanged).
- In "All" the first group has no heading; later headings take a whole grid row so feeds stay level with categories.
- Game rows have one title line (no "Next" on short-clip channels). Live TV rows are unchanged.

## 3.173 French and Spanish (Sunny, all apps)
- Code stays in English. `Shared/l10n/translations.tsv` is the one word list (`English|Français|Español`, `{}` = changing part).
- Android: `Tr.kt` translates at display time (inside `Label` and the few direct `Text` calls). Switches at once.
- Apple: literals in views use `fr.lproj`/`es.lproj` (run `scripts/l10n-apple.py` after editing the list); text built in
  code goes through `tr()` (`Shared/Tr.swift`). Switches after reopening (Apple's per-app language).
- **New or changed visible text needs a line in the list**, or it shows in English.

## 3.172 Start over and catch-up (Sunny, all apps)
- Channels with Xtream `tv_archive` = 1 (`Channel.archiveDays`); hold a channel. List from `get_simple_data_table`, played
  as `/timeshift/user/pass/minutes/yyyy-MM-dd:HH-mm/id.ts` in the film player, written in the server's `server_info.timezone`.
- Keeps no place and stays out of Continue watching. Android: under Premium `PAUSE` ("Pause, rewind and catch-up").
- `Catchup.kt`, `Shared/Catchup.swift`. Never tried against a real provider's archive yet.

## 3.171 Game-start alerts and the score card on the game screen (Sunny, all apps)
- Alerts are free. Hold a not-started score card (click-and-hold / right-click / long press) or use the game screen.
- Android: `GameAlerts.kt` (phones also get a system notification via AlarmManager; Android TV only alerts while open).
  Apple: `GameAlert` in `Shared/AppModel.swift` (iPhone/iPad/Mac notifications; Apple TV only while open).
- An alert more than 30 minutes late is dropped. It shares the Clutch Alert banner.
- Game screen: the TV score card under the feed categories was removed in 3.178 (Sunny: cluttered). TVs set alerts by
  holding the score card on Sports (iOS still shows its card at the top).

## 3.170 Open on last channel (Android TV / Fire TV + Apple TV, Sunny 2026-12-25)
- TVs only (a phone or Mac opening by itself would take the provider connection from the TV). Settings › Playback, on by default, free.
- Opens full screen at app start, and on return if something was playing when you left. Not from a home screen / Top Shelf card.
- "Not the next day": anything watched in the last 4 hours, or since the day turned over at 5 AM (device clock). The time is
  refreshed every minute while playing. A film started afterwards cancels it; per account; PIN-locked and hidden channels never open.
- `openingLast` is set for the first 15 s; still set at the next start means the app closed on that channel, so it's skipped once.
- Android: `LastChannel.kt`, `AppModel.openLastChannel`, checked by the last steps of `android/tv-focus-test.sh`.

## 3.169 TV icon and banner (TipoffTV, Google Play rejection of 3.168, 2026-12-24)
- "No full-size app banner and/or icon": the round TV mask cut the icon's top corners. `src/play/res/mipmap-anydpi-v26/ic_launcher.xml`
  insets the drawing 9% (outer corners now ~30 of the 36 units of mask radius; keep any new art within 33). `ic_ball.xml` itself is
  unchanged (also used on the sign-in screens). Android 7.1 uses the square `mipmap/ic_launcher`.
- `src/play/res/drawable-xhdpi/banner.png` is exactly 320x180 (Google's stated size; was 640x360). Keep the app name on it.
- `store/graphics/icon-512.png` already fits a circle; no change to the store listing.

## 3.168 Premium prices: quiet retries (TipoffTV, Sunny 2026-12-23)
- `Billing.answered` / `loadPlans`: an error from Play is asked again after 1, 4, 10 and 30 s, and the panel only shows it once
  three quiet tries have failed (about 15 s); until then it says "Loading prices from Google Play…". It used to show on the first
  error, beside the built-in US prices (`Premium.fallbackPlans`), so it looked like prices were there and the error was wrong.
- A plan Play says it doesn't have is still shown at once (not an error, so no retry). Prices already loaded never show an error.
- One retry for both products together, and a new check (return to the app, panel opened) replaces a waiting one.

## 3.167 TV Settings: short list, explained beside it (Android TV / Fire TV + Apple TV, Sunny 2026-12-23)
- Sunny picked mockup B (https://claude.ai/artifact/59b8h8Mk1mGngUZRYsu41W). Section list, short rows (name + value only), and one side panel
  about the focused row. `HelpBoard` / `Help` / `HelpPanel` in `SettingsScreen.kt`; `TVHelpBoard` / `TVHelp` / `TVHelpPanel` in `TVSettingsView.swift`.
- `Action` (Android) / `TVSettingRow` (Apple) write their help into the board while focused, and again when it changes. Only the panel reads the
  board, so moving never redraws the list. A new line in a detail text starts a new paragraph. `choices` = what the button steps through.
- A section whose `about` is null (Tips, About, Score sources, Changelog) has no side panel: it uses the whole width and shows details under the name.
- Premium pictures show in the side panel, one at a time. Colours: `Theme.settingRow`, `settingEdge`, `heading`. Phones and the Mac are unchanged.
- The section list is as wide as the corner player only while that is under it. Checks: `tv-focus-test.sh` step 10.

## 3.166 No orange outlines on Live Now, NBA score source removed (all apps, Sunny 2026-12-23)
- Live Now cards and its RedZone bar have no orange outline (`outlined` / `live:`); selected on a TV they get the white one.
- `BroadcastSources.fallbackGames` is NHL and MLB only; NBA behaves like the NFL when ESPN's two addresses fail (saved schedule on the device).
  Score sources has no NBA row. The NBA's season schedule (same site) is still read for who broadcasts a game (`nbaBroadcasts`), not for scores.

## 3.165 League chips on busy sport pages, live outline, Future days switch (all apps, Sunny 2026-12-23)
- TVs only: `needsLeagueChips` (Android `Screens.kt`, Apple TV `TVHomeView.swift`) = 2+ leagues with games AND the games don't fit one screen. It is
  worked out from fixed card and heading heights, not measured, so update those numbers if a card's height changes. Chips = leagues with
  games that day in `Sport.leagues` order, then All (`HomeSelection.AllLeagues` / `.allLeagues`). A plain sport selection opens the first league.
- Remote: Right from the sports list lands on the first card, Up from the first row on the chip that's on, Down from a chip on its first card.
  Apple TV does this with `defaultFocus(.userInitiated)` on the pane, the chips and the cards; `openedGame` keeps Back from a game on its card.
- Phones, tablets and the Mac keep their always-there chips (All first).
- `collapsedLeagues` only applies on Live Now, in every app. Sport pages ignore it and their headings aren't pressable.
- `futureDays` (Settings › Sports › Games, on by default): off hides the day tabs and calls `showDay(0)`.
- Score cards: live = orange outline, selected or not. TV selected = `Theme.cardFocused` fill, slightly bigger, thicker outline and glow; every
  colour stays (no `focused ? Theme.bg`). Other TV buttons keep the white highlight. Finished winner = `Theme.finalWin`, white with Red and green scores off.
- Checks: Android `--ez demo true --ez busy true` and `tv-focus-test.sh` step 9; Apple `-demo -screen busy`.

## 3.164 Free live scores, Hide & Lock, one Stats for nerds switch (all apps, Sunny 2026-12-23)
- `Premium.Feature.SCORES`, `ScoreGate.noClock`, `Game.withoutClock` and the "Live scores: Premium" pill are gone: scores and clock are free. The
  reason is that the data isn't licensed. `Settings.hideScores` is a plain saved switch; people who had no Premium get scores without doing anything.
- `statsForNerds` replaces `statsOverlay` + `feedStats`. First value: on unless both old ones were off (`Settings.kt`, `Prefs.register`).
- Settings › Hidden is titled "Hide & Lock" (enum names unchanged). The Premium tab's rows have no locks; pressing one still opens the plans.
- Clutch Alert watches `clutchLeagues` (NBA and NFL to start), NOT favourite sports; the texts say so now.
- Game-screen feeds have a steady order (Sunny): `StreamSections.steady` = match score, provider channel number, name. Measured quality, fps, HDR,
  sound and "watched recently" no longer move a row; `byQuality` and `soundRank` are gone. Multiview's own pick (`multiviewCandidates` /
  `candidates`) still goes by dots and quality, and puts a feed without sound last. Opening a game from a card still picks from `mainStreams`.
- Foldable lists in Settings (Sunny): `SettingsPanel(folded=)` / `Group(folded=)` on Android, `settingsPanel(folded:)`, `panel(folded:)`,
  `foldSection` on Apple. Sports and leagues always fold; locked and hidden lists fold over 5 rows (`foldLabel`, `SettingsFold`). Not saved: folded at each visit.

## 3.163 Game clock locked with live scores, Settings tab order (all apps, Sunny 2026-12-22)
- (Undone in 3.164.) `ScoreGate.noClock` = live scores locked. `Game.withoutClock` empties a live game's `statusText` and turns a finished one's into "Final" ("FT",
  "Final/OT"…; Postponed, Canceled and the like stay) where scores are dropped, so cards, game screens, player, multiview and the TV
  home row all follow. Show a live game with `Game.liveText`, never "LIVE · " + statusText. `AppModel.applyScores` handles Premium coming or going.
- Live scores switched off by someone with Premium: the clock stays, as before (not decided by Sunny).
- Settings tabs, all apps: the order of the `Section` enums (see docs/DECISIONS.md). Phones and iPhones read left to right (`LeadingRow`), no longer
  from the thumb's side. `AppModel.settingsSection` starts on Premium (Sports without the paywall).

## 3.162 Premium pictures, Settings order (all apps, Sunny 2026-12-22)
- Settings › Premium (Android, TipoffTV) shows a picture for each `Premium.Feature`, with and without Premium. `PremiumPictures.kt` holds the
  drawings (320 x 180 units, made-up teams), `PremiumPen.kt` the Android drawing and the `PremiumPicture` composable. No image files. Each
  picture is one Canvas and they appear one per screen refresh (`after`), so an older Fire Stick isn't asked for all 16 at once. A new
  feature must be added to the `when` in `PremiumPictures.draw` (it won't compile otherwise).
- `ClutchPreview` is gone from every app (the Apple apps have no Premium tab, so no picture there).
- Settings › Sports: scores, sports and leagues, then Clutch Alert. Hide SD streams is in Settings › Playback on every app.
- `matchFrameRate` starts off (Android `Settings.kt`/`Prefs.kt`, Apple `Prefs.swift` and the three `@AppStorage` defaults). HDR switching on the
  Apple TV doesn't depend on it. A choice made before is kept, because only a real press ever saved it.
- "Player in the corner"/"Corner player" reads "corner mini player" in Tips, Settings and the Premium text.

## 3.161 Settings › Sports, sports hiding in Premium (all apps, Sunny 2026-12-22)
- The Clutch Alert tab is now **Sports**: Scores (Live scores, Red and green), Clutch Alert with its picture and a folded "Leagues
  Clutch Alert watches" list, then sports and leagues to show. Android `SportsSection` in SettingsScreen.kt / PhoneSettings.kt (enum
  `SPORTS`; `SCORES` is Score sources); Apple `case sports` in the three settings views. TVs got a switch per sport and league.
- `Premium.Feature.SPORTS`: gates are in `AppModel.toggleFavoriteSport / setSportHidden / setLeagueHidden` (only adding or hiding; undoing
  is free) and in the hold menus before they move the selection. Without Premium the tab lists only what's hidden (or favourited) to undo.
- Premium panel: no "Manage or cancel" button on TVs, words instead; the "Free always includes" line is gone.
- Lifetime was missing from the panel on Sunny's TV, then came by itself on 3.157 (so the lookup works; Play was slow or failed once).
  `Billing.kt` asks again after an error and at every opening of the panel, uses `oneTimePurchaseOfferDetailsList` only if the old field is empty, and
  `Billing.missing` shows Play's own code (3 = not found, 4 = no eligible offer for the account or country).
- `Premium.Feature.PAUSE`: checked once, in `TimeShift.begin`; locked = no session, so nothing is written, and `needsPremium` puts a lock on
  the pause icon. Play/Pause on the remote is the plain pause from before 3.159. A new purchase counts from the next channel opened.

## 3.160 Apple apps renamed TipoffTV (Apple, Sunny 2026-12-22)
- Name, icons, Top Shelf art, sign-in screens and on-screen text say TipoffTV; still the unlocked build (no paywall).
  Settings shows "TipoffTV (unlocked)" by the version number. Android (Courtside on Fire Stick) unchanged.
- Kept on purpose: bundle ids, keychain groups, `courtside://`, data folders, scheme/product names.
- Mac (3.175): the release zip and executable are still `Courtside.app` / `Courtside` (older copies' updater looks for
  them). On launch the app renames its own file to `TipoffTV.app` and reopens (`AppUpdater.renameAppFile`). The menu bar
  name comes from `Courtside/*.lproj/InfoPlist.strings` (a plain Info.plist `CFBundleName` is overridden by Xcode).

## 3.159 Pause and rewind live TV (Android, Sunny 2026-12-22)
- Up to 5 minutes, TS channels, main player only. Settings › Playback: Off / Pause only / Pause and rewind. Default: Pause
  only on phones and small TV devices (under 3 GB memory or 12 GB storage: Fire Sticks, Chromecast), Pause and rewind on
  the rest. Premium since 3.161.
- **Storage rules** (`TapeRoom`): always leaves 750 MB free, uses at most 300 MB on small devices and 700 MB on others, off
  under 60 MB of room. Asked again with every 4–8 MB file. Pause only writes nothing until you pause (flash wear). Files
  are in cacheDir/live-pause, deleted on channel change, leaving the app, back at live, and at the next start after a crash.
- **`TimeShiftTape.kt`** (no Android classes; `android/tape-test/run.sh` checks it on any computer): `LiveLine` owns the ONE
  connection. At live the player reads straight from it; `hold()` moves it to a thread that writes `TapeFiles`, and the
  player reads those; `release()` hands it back once the player catches up. `TapeIndex` finds whole pictures by time.
  Storage trouble stops the saving, never the watching. Dropped while paused: reopened (old one closed first) and joined on.
- **`TimeShift.kt`**: the ExoPlayer side. A `DataSource` over `LiveLine`, and a `TsExtractor` whose `SeekMap` can jump, sharing
  one `TimestampAdjuster` (player time = channel time + its offset). `Playback.clearPlayer()` ends the session everywhere a
  stream closes. Paused over 5 minutes: the latest 5 are kept. Over 15: the connection is given back, Play goes to live.
- HLS channels, multiview and Chromecast: plain, as before. Off = the pre-3.159 path exactly.
- Remote: Play/Pause, or the pause icon in the strip; paused or behind, Left/Right move 10 s and OK plays; rewind and
  fast-forward keys; "Back to live" in the strip.
- **Apple: not done.** VLC gives no control over how much storage live pause uses, the Apple TV's HDR player is a closed
  library with nothing to hook into, and Apple's own player only goes back as far as the provider's playlist. It would need
  our own storage layer under each player.

## 3.158 Audio language and subtitles on live TV (all apps, Sunny 2026-12-22)
- The button is there only when the channel sends a choice: two or more sound languages, or subtitles/captions. The pick
  (language, captions on/off) is remembered per device and used on the next channel that has it. Free, not Premium.
- **Android** (`LiveTracks.kt`): the button is left of Reconnect in the full-screen strip. TS channels often carry captions
  without saying so, so the TS reader always listens for them but the choice appears only once real caption text has gone
  by (`CaptionWatch`). HLS captions only when the playlist names them. European teletext isn't supported.
- **Apple TV**: the HDR player can't list undeclared captions. Another sound language reopens the stream with that
  language; subtitles on hand that one channel to VLC (so no HDR on it while they're on).
- **iPhone/iPad**: Apple's player lists what the playlist names; channels on VLC list everything. **Mac**: VLC.
- `.github/workflows/live-tv.yml` + `android/live-test.sh`: invented channels (two languages, subtitles, captions) played
  on Android 7.1 and a new Android with real remote keys. Results on `live-tv-results-<what>-<api>` branches.

## 3.157 Parental PIN locks channels (all apps, Sunny 2026-12-22)
- Sunny: "remove the toggle in settings and leave the parental pin as a premium toggle. Get rid of the wording adult content
  and just explain it as a way to lock channels". `hideAdultContent` and all filtering by name are gone.
- `ChannelLock` (ChannelLock.kt / Shared/ChannelLock.swift, `model.lock`): prefs `pinLock` (on/off), `pinLocked` (key → name),
  `pinUnlocked`. Keys `ch:ID`, `cat:ID`, `MOVIE:ID`, `SERIES:ID`. A channel's own choice wins over its category's; with none,
  `Adult.matches` / `AppModel.isAdult` names start out locked. Locking a category forgets its channels' own unlocks; locking a
  folder locks each category in it. Ids are shared by all saved logins, like the Hidden list.
- `lock.asks(...)` guards `play` and films/episodes (`VodStore.asksPin` + `isLocked`); `stepLineup` passes over locked
  channels; multiview refuses them (`lockedTile`) and never picks them. The question is `PinQuestion` / `.pinQuestion()`, once
  at each app's root. Entered = open until the app is left (Android `onStop`, Apple background, Mac hidden); locking anything
  closes it again.
- On to begin with only for someone who had chosen a PIN or (Android) had switched the old setting to hidden themselves.
- Android debug: `--ez pin true` with `--es shot`.

## 3.156 Live scores switch, more in Premium, Premium/About tabs (all apps, Sunny 2026-12-22)

- `Settings.hideScores` (Android) = saved choice OR `Premium.locked(SCORES)`; the UI shows the opposite as "Live scores".
  `ScoreGate.hidden` follows it: set in `AppModel.demoChanged()` (demo counts as Premium) and by a `snapshotFlow` that calls
  `applyScores()` when Premium is bought or lost. `HomeChannelWorker` reads the saved Premium state first (cold process).
- New `Premium.Feature`s: SCORES, HIDE (gate in the hold menus and in `setChannelHidden`/`setCategoryHidden`, only when
  hiding), SD. The Sports page shows a "Live scores: Premium" pill after the day tabs (TV) or a row above the games (phone).
- `ClutchPreview` (Clutch.kt, ClutchBanner.swift) is drawn, with made-up teams; it takes no focus.
- Look at the locks: debug builds take `--ez free true` (demo login without Premium) and `--es section HIDDEN`;
  `screenshots.yml` saves every Settings tab both ways in `check/`.

## 3.140 Live TV wrap root cause, Right-to-top, instant reopen (Android TV, Sunny 2026-12-19)
- Wrap (3.134-3.137 retries never worked): `FocusTargets` (Components.kt) kept a key→FocusRequester map. A row that
  left the screen and came back was rebuilt with a new requester, but the map still returned the old one, which had no
  node: `requestFocus()` threw (swallowed by runCatching), focus stayed on the pinned off-screen last row, and the next
  Up/Down jumped to a mid-list row. Now each item registers the requester its modifier really uses (`WhileAttached` is
  keyed on the requester too) and a leaving item only removes its own registration. `wrapTo` is one scroll + one focus.
- Right from a category: the rows list's `enter` returned the last row (gone) → Compose's nearest pick. Now `enterTop()`
  (top channel; scrolls up first if needed). Only for remote moves: `requestFocus()` also runs a parent's `enter` with
  direction Enter, which is let through so reopen/back-from-full-screen/filter can still focus a given channel.
- Reopen: at start Android focuses the first focusable thing; with the page still loading that was the rail (side menu
  popped open; Sports stayed that way). Now `AppModel.startCover` (at most `COVER_MS` 4 s): a plain background cover over
  the screen, rail unfocusable, keys held, until Live TV's channel (`restoreEpg`) or the Sports game / sports list
  (`restoreHome`, saved as `lastHomeFocus`) has focus. A fresh start (new sports day) lands on the sports list, Live.
- Checked on an Android TV emulator: `.github/workflows/tv-focus.yml` runs `android/tv-focus-test.sh` on every claude/
  branch push touching android/ (real D-pad key events, 30 demo sports channels via the debug `--ez many true` extra,
  focus read from the debug-only `TVTEST` log, screenshots and reopen videos on branch `tv-focus-results`).

## 3.132 Guide download progress apart from the model (Apple, Sunny 2026-12-19)
- `GuideLoad` (Shared/RefreshBar.swift) holds the download's fraction and megabytes; `AppModel.guideProgress` /
  `guideMegabytes` forward to it without publishing on the model. Views that show the label or bar wrap it in
  `GuideLoadWatcher(load: model.guideLoad)` (RefreshStrip, Mac EPGProgress, Apple TV pinned strip). `AppModel` is now
  `@Observable` (3.146): views take it with `@Environment(AppModel.self)`; caches filled while a view draws are
  `@ObservationIgnored` and must still read their source; rows with time-based progress need their own `TimelineView`.

## 3.131 Matcher lookup tables built once (all apps, Sunny 2026-12-19)
- `Matcher.tables(_:)` / `Matcher.tables()` build the never-live filter, word, call-sign, id and guide-id lookups once per
  channel list (in `applyFilters`, kept as `matchTables`) and `matchAll` takes them (`tables:` Swift, `prepared` Kotlin).
  Without them it builds its own, as before. The 4K-twin list still builds per run (it depends on the guide).

## 3.130 Back-end fixes, batch 2 (Apple, Sunny 2026-12-19)
- `updateScores` tracks `scoresDay`: on a new sports day it asks every league and drops the old day's games (before, leagues
  whose games had all finished were never asked again; mostly seen on the Mac, which doesn't refresh on coming back).
- `refresh()` reads today's ScheduleCache alongside channels.json, before the saved guide, so the first match has games.
- `applyFilters` does the filtering, category tree and lookup tables in a detached task (`isAdult` is nonisolated).
- Apple TV / iPhone call `model.cameBack()` on becoming active: a full refresh only if the last is over 60 s old.

## 3.129 Back-end fixes, batch 1 (from the 3.128 back-end review, Sunny 2026-12-19)
- Android `refreshAccount` skips Stalker portals (as Apple's `noConnectionCount`): `Stalker.login` starts a fresh session,
  and a new handshake token can end the one the playing stream uses.
- Android `parseGuide` rethrows `IOException` (network break, provider cut-off, the "paused" cancel), so a half guide is
  no longer saved with its ETag. Bad XML part way through still keeps what read (same file every time).
- Connection count while playing: every 5 minutes (`lastAccountCheck`), not every minute; the 20 s after-switch check stays.
- Apple `updateScores` only re-matches when game ids/states/start times or failed leagues change (`scheduleSignature`),
  like Android. Apple reads `epg_channel_id` with `Flex.string` (numbers too).

## 3.124 UI polish from the UI review (all apps, Sunny 2026-12-18)
- Review page: https://claude.ai/artifact/NgRix9pjJniPQ6S1VvAE5i. Sunny OK'd findings 1–8 and 10 (5 as a setting), plus
  cards by start time and greyscale finished games; NOT 9 (phone filters stay at the bottom for thumb reach).
- Colours: `Theme.border` 0x4A4270, picked fill 50%/40%, `Theme.trailing` 0x9CA2BA; ended guide blocks = grey mixed 45%
  into the card (`GuideColour.Timing.strength`, Android `lerp(card, grey, 0.45)`), title soft / detail muted; faded
  text (0.55/0.6 opacity) raised to 0.8.
- Ordering: `sortedGames` (Swift) / `GameProgress.order` (Kotlin) = start time, then live progress.
- Finished cards: `Game.won/greyed/nameColor(side)` (Palette.swift) and `won/greyed/nameColor` (Components.kt); logos
  greyscale via `.grayscale(1)` / Android `Logo(grey=)` saturation blend. 4K badge grey on finished cards.
- Setting `redGreenScores` (default true): Apple `Prefs.redGreenScores` read in `scoreColor`; Android
  `Settings.redGreenScores` mirrored into `Theme.redGreenScores`. In the Scores group / TV Filters panel.
- Guide: now line drawn behind programmes (TV `TVGuideRow`, Android `GuideRow`, iOS `IOSGuideStrip`, Mac `GuideView`
  `.background` + `GameDetailView`); live cell gets a 3–5 pt accent bar at its bottom. Ruler hides labels the now pill
  touches and labels only every other half hour when narrow (`TVGuideHeader`, Android `GuideHeader`, iOS game header).
- TV type: Apple TV `.system(size:)` remapped in CourtsideTV (≤21→23, 22–23→25, 24–28→29, 29–32→34); Android TV
  `tvType()` inside `Label` (phones unaffected); `Guide.rowHeight` 58 dp on TV. Corners in CourtsideTV: 10–13→12,
  14–24→20.
- TV rail: solid when open + 60% black veil (Apple `TVRail` background, Android box in Screens.kt). Closed rail says
  "1 of 2" and "Update".
- TV Settings: `TVSwitch` / `TvSwitch` for on/off rows, headings left-aligned grey, right padding 80 pt / 40 dp.
- Phones: game feeds are `PhoneFeedCard` / `IOSFeedCard` (iPad/tablets keep the timeline). `ChannelName.split`
  (display only) strips "CA |" / "4K |" prefixes and trailing HD/UHD/FHD into tags (TV tiles, Android guide rows, phone cards).
- Game screen rows: only the channel turns white on the focused row; its show keeps colour with an orange ring.
- Clutch banner: raised panel colour + orange-to-pink edge, TV text ≥ 24 pt, iPhone close 44 pt. Apple TV Filter
  field is dark until focused. Times use a plain space before AM/PM.
- Not device-tested.

## 3.123 Back after a Clutch Alert swap (all apps, Sunny 2026-12-18)
`watchClutch` remembers the game (`swapGame`); `closePlayer` then opens that game's feed screen (Apple: `.clutchBackToGame` notification handled in MainView / CourtsideTVApp / CourtsideiOSApp; Android: `openSwapGameOnBack`). Cleared if you play a different game first. The older 3.98 rule (Back while the banner is still showing) is unchanged. Not device-tested.

## 3.118 Hide scores (all apps, Sunny 2026-12-18)
- Sunny: "hide scores option in settings, and if enabled make sure no scores are actually fetched and not just hidden;
  for clutch alerts don't show score". Setting `hideScores` (default off, not Premium), Settings › Hidden on every app
  (TV "Filters & Parental Controls" panel; phone/iPhone/Mac a "Scores" group above SD streams).
- ESPN has no schedule-without-scores feed, so the game list is still downloaded; `ScoreGate.clean` (Models.kt /
  Models.swift) drops scores, linescores, golf "Leader" lines and cricket status text where each list is parsed
  (`Espn.leagueSchedule` / `ScheduleClient.leagueSchedule`, official fallbacks, schedule cache load + save). Turning it
  on wipes memory and the saved schedule (`AppModel.setHideScores` / `hideScoresChanged`); off refetches.
- Polling with it on: list every 5 min only; Clutch Alert (on, while watching) still fetches its leagues each minute.
  `Game.close` (never saved) carries "close near the end" so `Clutch.isClose` works without a score; the banner reads
  "AWY at HOM · Close game" + clock. Views with "a – b" lines check `Game.hasScore` (Apple) / empty score (Android).
- Apple TV Top Shelf: `ShelfShare` passes `hideScores`; the extension strips scores and winner after reading ESPN.
- Not device-tested.

## 3.117 Game screen focus starts on the top feed (Android TV + Apple TV, Sunny 2026-12-18)
Opening a game puts focus on the first feed row (4K fine). Android used the corner stream; Apple TV used `firstToPlay` (first non-4K), which still drives the Top Shelf auto-play only. Not device-tested.

## 3.115 Apple TV Back closes the side menu (Sunny 2026-12-18)
- `TVNav.railUserOpened` (rail opened by moving left, not by Back stepping out) -> Back posts `closeRailRequest`; `TVRail` drops focus
  (page gets its selected item back via the existing `sideRequest`). If the rail was reached by Back from the page, Back still
  leaves the app at Home's root. Not device-tested.

## 3.114 Apple TV top alignment, rail icons centred (Sunny 2026-12-18, from photos of the TV)
- Apple TV only: `TVRail` tabs `.center` again (3.104 had put them at the top; undone). Settings right pane top padding 28 -> 20 and
  Sports day chips lose the 3.105 `top 7` nudge, so first row / first panel / first chip / (Live Now) first heading all start at the
  same y as the left list's first row. Not device-tested. Android TV's rail is STILL at the top (3.104) and its 3.111 header
  alignment is built around that icon; not changed, ask Sunny before moving it.

## 3.122 Game screen times visible again; centred stats (Sunny 2026-12-18)
- 3.120's `.ignoresSafeArea(.container, edges: [.horizontal, .top])` on the Home NavigationStack lifted Sports to the very
  top (y 20) and pushed the game screen's time bar above the page edge (times cut off). Kept the `.top`, and added
  `.padding(.top, TVLayout.margin)` to the Home HStack and to the `TVGameView` destination. Checked in the tvOS 27.3
  simulator (1080p): game time bar now at the same y as Live TV's (both ~41 pt), Sports' first row and day chips at 40 pt
  like Settings. Screenshots: `~/projects/courtside-screens/{before,after}`.
- How to look at Apple TV screens: KSPlayer has no tvOS simulator slice, so `scripts/tv-screens.sh` fails to build. Build a
  temporary copy with the two `KSPlayerUI` lines removed from project.pbxproj (HDRPlayer uses `#if canImport(KSPlayer)`),
  then `simctl launch … -demo -screen home|sport|game|epg|settings` and `simctl io … screenshot`.
- Stats for nerds columns: values and headings centred in their columns (`Shared/FeedColumns.swift` `.center`; Android
  `FeedStats.kt` `TextAlign.Center`).

## 3.120 TV game screen: no time scrubbing, no top gap (Sunny 2026-12-18)
- Reverses the TV part of 3.97: Apple TV `TVGameView` and Android TV game screen no longer move the mini guide's time on
  left/right (no `shift`); only up/down through categories and feeds. Phones/Mac unchanged.
- Apple TV: the Home NavigationStack and the game destination now ignore the top safe area too (`[.horizontal, .top]`),
  fixing the gap above Sports and the game screen. Not device-tested. Android already lined up (3.105).

## 3.119 Stats for nerds columns on Apple apps (Sunny 2026-12-18)
- Port of Android 3.116. `Shared/FeedColumns.swift`: `FeedColumnsHeader` (in the time bar) + `FeedColumnsRow` (end of each
  game-screen feed row), specs `FeedColumns.tv / mac / tablet / phone`. Setting `Prefs.feedStats` (default ON); toggles
  in Settings › Playback on all three apps. Off = the old 2 × 2 chips. Rows: Apple TV `TVGuideRow(columns:nameQuality:)`,
  iPhone/iPad `IOSGameGuideRow(columns:)` (tablet spec on regular width), Mac `GameStreamLine(columns:)`.
- Last real play: `StreamStats.measured` (`Summary.last`, saved in UserDefaults with the reliability data), filled by
  `StreamStats.note(bytes:…)` from each player's half-second poll (PlaybackController, iPhone AVEngine); kept only from
  viewings with 30 s+ of picture. Mbps = bytes since first picture / (watch + buffer time).
- Live Mbps only on the playing row (`LiveMbpsCell` observes that player's `LiveStats`), not in multiview.
- Phone widths: 158 pt of columns; on a 390 pt phone the timeline is ~60 pt (same as Android). Not device-tested.

## 3.113 → 3.116 Stats for nerds on game screens (Android only so far, Sunny 2026-12-18)
- 3.113 shipped a separate panel (TV category under All, phone card). Sunny then clarified (3.116), wanting
  "invisible columns on the right of each channel for resolution, bitrate, fps, hdr, audio like in the mock up".
  3.116 removed the panel; each game-screen feed row (`GuideRow(columns = true)`) now ends in plain aligned columns
  RES · MBPS · FPS · HDR · AUDIO (`FeedColumnsRow` in FeedStats.kt), with their names in the time bar
  (`GuideHeader(columns = true)` → `FeedColumnsHeader`). They replace the 2 × 2 chips; setting off = chips again.
- Setting `feedStats` (default ON, Premium STATS like `statsOverlay`): Settings › Video & Diagnostics (TV) and
  Settings › Playback (phone), "Stats for nerds on game screens".
- Widths: TV 234dp (`FeedColumns.tv`, 11sp; the 2.5 h timeline gets narrower), phones 156dp (`FeedColumns.phone`,
  10sp, fps rounded, "HDR"/"DV", sound as 5.1/2.0/Atmos); tablets use the TV widths. On a ~390dp phone the
  timeline is only ~60dp wide with columns on.
## 3.113 Stats for nerds on game screens (Android only so far, Sunny 2026-12-18)
- Sunny liked the website's "Stats for nerds" mockup (feeds side by side: bitrate bar, dropped, video, dot, Best quality,
  codec/audio/buffer footer) and wanted it on the game screen, on by default, with a Settings toggle.
- Code: `FeedStats.kt` (`FeedStats.rows/best`, `FeedStatsPanel`). Setting `feedStats` (default ON, Premium STATS like
  `statsOverlay`), toggles in Settings › Video & Diagnostics (TV) and Settings › Playback (phone), under Stats for nerds.
- Where: TV game screen = a "Stats for nerds" category under All on the left (`FEED_STATS`); it shows the panel in place
  of the mini guide (keeps the guide's height on TV, nothing extra composed unless picked). Phone/tablet = a card under
  the score card (4 feeds; narrow columns on phones).
- Honest numbers (no invented values, no background probes: 1-connection plans, a probe would cut the playing stream):
  - Playing feed (corner player, not multiview): MBPS live (`LiveStats.avgMbps`, 1-min average) in orange.
  - Played before: this session's readings (`AppModel.measured*`), else its LAST real play on this device
    (`StreamStats.measured`, `last` object in stream-stats.json: avg Mbps first picture → end, dropped/min,
    resolution, fps, codec, sound, HDR; only from viewings with 30 s+ of picture). Played with no HDR = "SDR".
  - Never played: RES = what the name/category says (`StreamMatch.quality`) in grey; other columns "–".
- The reliability bar on the left of each row (green/amber/red) is unchanged. No "Best quality" badge or dropped-frames
  column in 3.116 (Sunny's list didn't include them; the data for dropped/min is still saved).
- Light: only the playing row reads the half-second live speed.
- Apple apps: ported in 3.119 (see below).

## 3.112 "Stats for nerds" (Sunny 2026-12-18)
- Sunny: "Stats for nerds" is the official name for the playback stats display (settings toggle, Premium list, website). Code names
  (`statsOverlay`, `LiveStats`, `Premium.Feature.STATS`) unchanged. The website (sunnysideappsca/tipofftv) uses the same name.

## 3.111 Android TV header alignment (Sunny 2026-12-17, from a Chromecast check of 3.110)
- Live TV: filter box (`Field(outerPad=1.5dp)`, list top padding 0) and the time bar (top padding 11dp) centre on the first rail icon (~20dp
  below the page top). Header title removed on Live TV (category is already selected on the left); "◀ Now" stays.
- Game screen: category list top padding 4dp, time bar top 11dp; header no longer shades from tip-off (looked like a yellow bar). Chips column 120 -> 88dp
  (`Guide.chipsWidth`): read "space on the right is too wide" as that column. Not device-tested; offsets are estimates.

## 3.110 TipoffTV Premium paywall, switched off (Android only, Sunny 2026-12-17)
- Built per Sunny's free/premium list (see docs/DECISIONS.md "Premium"); `Premium.LOCKS_ON = false`, so nothing
  changes for anyone. To test: set it true, build the play flavor, install from a Play testing track (billing only
  works for an app installed by Play), sign in with a license-tester Google account.
- Play Console ids: subscription `premium` with base plans `monthly` + `yearly` (trial = an offer on a base plan),
  one-time product `premium_lifetime`. Ownership is checked on the device at each start/resume and cached in pref
  `premiumOwned`; no server check yet.
- Where the locks sit: `AppModel.openGame` (game feeds), `watchAlongside`/`alongsideFromHistory` (multiview; the
  hold option stays visible via `settings.multiviewChosen`), Settings Add/Switch account, `closePlayer`
  (transparent), `recentStreams`, `toggleFavorite*`, `ReliabilityDot` + game-row quality bar, Settings getters.
- Not device-tested; the Billing code has only been compiled.
- Every locked row reads "Available with Premium. <reason>" with a lock; Settings › Account › Premium also lists all
  features locked (feed indicators and recently watched have no switch of their own). Favourite *sports* stay free.
- Across devices: Premium follows the Google Play account (Play returns the purchase on any device signed in to it);
  no device limit of our own. Checked automatically at start/resume; Restore asks Play again.

## Device update script (2026-12-17)
- **iPhone/Apple TV update script picks the device itself (2026-12-17):** `scripts/device-install.sh` has no fixed phone. It lists paired devices and takes the one that is connected now (an old paired phone is only a last resort); the "already up to date" marker also includes the device, so a new phone always gets the app. New phone: trust the Mac, turn on Developer Mode (Settings › Privacy & Security), connect once in Xcode (Shift-Command-2); `-allowProvisioningDeviceRegistration` registers it on the first build. No edits needed.

## Handoff docs for other AI tools (2026-12-09)
- `AGENTS.md` (overview, stack, map, run/test/deploy, gotchas) and `GEMINI.md` (an exact copy: keep them identical),
  `docs/DECISIONS.md` (settled product rules), `docs/CHANGELOG.md` (one line per release + merged PRs, newest first).
  When you add a Changelog.swift release, add its line to docs/CHANGELOG.md; when a rule changes, update DECISIONS.md.

## 3.97 Game screen as a mini guide (all apps, Sunny 2026-12-16)
- Sunny asked to "standardize" the game feed screen with the Live TV guide; picked "full timeline, all apps" from a
  mockup (canvas https://claude.ai/artifact/D7cNmZ4FKPae2PKtvKKyZt). Categories (All, 4K, Canada, USA…, Foreign,
  Local and likely) stay on TVs/Mac; phones keep folding sections. Not device-tested.
- Rows reuse the Live TV timeline: Android `GuideRow` (Epg.kt) gained `tags` (quality badges under the name via
  `StreamTags`) and `isGame` (other shows dulled, never "live", labelled "not this game"); Apple TV `TVGuideRow`
  gained `tags` / `gameKey`; iPhone `IOSGameGuideRow` + `IOSGameGuideHeader` (IOSGuideTimeline.swift, reuse
  `IOSGuideStrip`); Mac `GameStreamLine` is now a timeline row + `GameGuideHeader` (GameDetailView.swift).
- Window: `Guide.gameWindowStart` (Kotlin) = `GameGuide.windowStart` (Swift, in GuideColour.swift): half hour before
  tip-off; once now is past start + 2 h, an hour before now. Time bar shaded (matchBG) from tip-off.
- Which shows are the game: `Matcher.isGame(title, key)` on both sides (= `matches`: both teams, the event name, or
  league word + both cities). If no stream's guide names the game in the window (RedZone, bare "NBA Basketball"
  guides), nothing is dulled (`rememberGameMarks` / `GameGuide.key` return nil).
- Moving it: TVs right/left half an hour (Back resets on Apple TV; categories disabled while scrubbed so left
  scrubs back); phones drag sideways (half-hour steps); Mac arrows by the time bar. Max 12 steps, to the last guide entry.

## 3.70–3.95 Transparent browse, Settings reorg, Apple TV speed/HDR, EPG, Clutch & Resilient Schedules (2026-12-10 to 2026-12-14)
## 3.70–3.96 Transparent browse, Settings reorg, Apple TV speed/HDR, EPG, Clutch & Resilient Schedules (2026-12-10 to 2026-12-15)
- **3.103 (Sunny 2026-12-16):** picking goes straight to full screen, everywhere: `AppModel.pick` = `play` (Swift + Kotlin);
  `pin` is now only for stepping/backing out (`closePlayer` sets corner vs transparent). Removed: the 3.102 `firstPinDone`
  rule, the unused `fullScreenOnPick` setting, game screens auto-playing the first feed on open, Mac guide arrow-key
  pinning, Mac click-to-mini (click = full screen on game/home lines; guide: click selects, double-click/Return full).
  Clutch "Watch" is full screen. Game feed rows: tags (quality/hdr/fps/sound) at the end of the row on Apple TV, Android TV and
  Mac (`TVGuide.chipsWidth`, `Guide.chipsWidth`, `GameStreamLine.chipsWidth`); phones keep them under the name. Green/amber/red
  dot replaced by an outline on the channel tile (`tags != nil` rows only; Live TV keeps its dot). Mini guide window
  (`GameGuide.windowStart` / `Guide.gameWindowStart`): once the game is on it starts at tip-off's half hour. Not device-tested.
  Assumed (could be read two ways): "back out of full screen" = the existing `closePlayer` paths; auto-preview on opening a game removed.
- **3.109 (Sunny 2026-12-17):** the 3.107 quality bar now sits OUTSIDE the channel, in a gutter just left of it (Android 4dp+4dp, Apple TV `TVGuideRow.barWidth`, iPhone `IOSGameGuideRow.barWidth`, Mac `GameStreamLine.gutter`); headers got a matching `leading` space. Phone Android header also now leaves room for the chips column.
- **3.107 (Sunny 2026-12-17):** game feed rows: quality = thin left-edge bar (not an outline; orange now-playing outline stays), chips
  stacked 2 x 2 at the row end on all apps (phones too: Android `PHONE_FEED_CHANNEL`/`PHONE_FEED_CHIPS` in PhoneHome.kt,
  `IOSGameGuideRow.chipsWidth`). Not device-tested.
- **3.102 (superseded by 3.103):** the first `pin' since app launch always starts in the corner player (`firstPinDone`);
  later pins follow `backdropBrowse` as before. Not device-tested.
- **3.102 (Sunny 2026-12-16/17, "way too messy"):** Score sources is one small table: rows `SourceCheck.rows` (ESPN, ESPN backup,
  NBA, NHL, MLB, Saved), columns VPN off / VPN on, cells `✓ 0.4 s` / `✗ blocked` / `–`. Replaces the grouped rows of 3.101.
- **3.101 (Sunny 2026-12-16):** Score sources moved to its own Settings tab on every app (after Tips); rows grouped
  (ESPN main+backup / NBA+NHL+MLB official / saved schedule) with VPN off and on side by side (`SourceCheck.groups`).
- **3.106 (Sunny 2026-12-16/17):** REMOVED all TV-guide game cards for sports that have a feed: the 3.100 permanent source AND the
  3.94 last-resort "games from TV guide" fallback (`rematch` now calls `Matcher.guideEvents` only for `league.path.isEmpty`).
  Why: guide listings include replays/old games, so "Chiefs at Bengals" showed live with no score on a Wednesday. Don't bring back.
  Still guide-built (no other source exists): sports with no feed (pickleball, boxing…), same as before 3.94. Notice text is now
  "Live scores unavailable — no games to show right now". Score sources panel still hidden in TipoffTV.
- ~~3.100~~ (superseded by 3.106, history only): the TV guide is a permanent extra game source on Sports, all apps (`Matcher.guideEvents` with
  `scheduled:`; Swift `AppModel.rematch`, Kotlin `AppModel.rematch`). For sports with a schedule feed (not fights/tennis/racing/golf)
  only guide titles that name two sides ("A at B", "A vs B", "@") become cards, and only if the title has the league name
  (NFL etc.; not the loose keywords like "college"). A card is dropped if a scheduled game already has both teams in the
  title, or one team and a start within an hour. Sport channel cards are not added for these. Not device-tested.
  Score sources panel is hidden in TipoffTV (Android `play` flavor); Courtside only. (Apple apps are all Courtside.)
- **3.99 (Sunny 2026-12-16):** Settings › Score sources panel on every app (`Shared/SourceCheck.swift`, android `SourceCheck.kt`):
  Test with VPN off / on probes ESPN, ESPN backup host, NBA/NHL/MLB official feeds and the saved schedule, results kept
  side by side in memory (not saved across restarts). (Since 3.101 it is its own tab; hidden in the TipoffTV Play flavor via `BuildConfig.PLAY`, like Changelog.)
  Keep its URLs in step with `ScheduleClient`/`BroadcastSources` if the fallback sources change.
- **3.98 (Sunny 2026-12-15):** Removed the 30s live score delay completely (setting, `recordAndDelay`/`refreshScoreDelay`
  and score history on Apple and Android; saved `scoreDelay` pref deleted at launch). Clutch Alert on TV full screen:
  OK switches to the game (as before); Back now closes full screen (old stream keeps playing in the mini player) and opens
  that game's screen (Apple `AppModel.takeClutchForBack` + `TVPlayerView` sets `nav.homePath`; Android
  `AppModel.showClutchGame` from the Screens.kt BackHandler). Banner clears when you're already on that game
  (`clearClutchIfWatching`, also on stream change). Apple `Matcher` no longer crashes when the same game is listed twice
  (`Dictionary(uniquingKeysWith:)`, last wins like Android `associateBy`). Not device-tested yet.
- **Apple TV see-through redraw (3.96):** `Theme.backdropActive` is a plain static SwiftUI can't watch, so panels drawn
  before it flipped stayed dark until focus moved. `TVShell` now also sets `.environment(\.backdropActive, …)`; any TV
  view painting `Theme.card`/`raised`/`backdropActive` must read `@Environment(\.backdropActive)` (see `TVCardButtonStyle`).
- **Clutch Alert tab, 30s live score delay & Top Shelf VPN fallbacks (3.95):** Added dedicated `Clutch Alert` Settings
  tab (`Playback → Clutch Alert → Hidden → Tips → Account → Changelog` on TV) backed by `Prefs.clutchLeagues` /
  `Settings.clutchLeagues` (default `"nba,nfl"`), with whole-sport (`All <Sport>`) and per-league toggles independent
  of `favoriteSports`. (The 30s score delay added here was removed in 3.98.) Updated
  `CourtsideTopShelf/Scores.swift` with browser headers, bounded concurrency (max 6, favourites first), ESPN backup
  host retry, and official NBA/NHL/MLB fallbacks.
- **Resilient schedules & 4K wrong-game fix (3.94):** `ScheduleClient.swift` / `Espn.kt` use browser `User-Agent`/`Accept`
  headers, retry `site.api.espn.com` → `site.web.api.espn.com`, cap concurrency to 4 in-flight requests ordered by user
  sport preference, and fall back to `BroadcastSources.fallbackGames` (official NBA/NHL/MLB schedules) or
  `Matcher.guideEvents` when ESPN is blocked (e.g. VPN). `ScheduleCache` (`schedule-cache.json`) / `Cache.kt`
  (`schedule.json`) persist today + 3 prefetched future days per league, promoting scheduled games within
  `[now - 3.5h, now]` to `.live` `"Live (scheduled)"`, and showing a non-blocking notice (`"Live scores unavailable —
  showing scheduled games"` / `"showing games from TV guide"`). `Matcher.swift` / `Matcher.kt` also add
  `claimedByOtherGame` + `otherSportWords` in `aboutOtherSport` + `mnf`/`tnf`/`snf` so broadcaster/4K matches never
  attach a channel already claimed by another overlapping game or another sport.
- **Transparent browse mode & Background player (3.71–3.88):** Enabled by default (`Background player`: On = Transparent,
  Off = Corner). Press Back in full screen → Transparent backdrop; press-hold Back (Android) / Play-Pause (Apple TV) →
  Corner mini player; Play/Pause → full screen. Fixed Apple TV channel switching in transparent mode
  (`TVPinnedStreamSync`), made bottom stream info banner (`TVNowPlayingBar` / `NowPlayingBar`) fully transparent,
  made Settings › Tips panels outline-only in transparent mode (3.85), and guarded `TVPinnedStrip` video surface on
  `!model.backdropSession` + `TVVideoSurface.HostView.didMoveToWindow()` so Corner → Full Screen → Back never loses video (3.88).
- **Settings & VOD reorganization (3.84):** Tabs ordered `Playback → Hidden → Tips → Account → Changelog` (removed
  `General` and `Movies & Shows`). `Channels & Guide` (`Refresh now`) moved under `Account`; Version moved to top of
  `Changelog` (or `Account` on TipoffTV); removed stall auto-switch; `Changelog` capped to last 25 entries per device.
  Movies & Shows tabs always show when available with in-screen `Refresh list`, `Clear Continue watching`, and
  press-hold per-title watch history reset.
- **Apple TV scrolling & rendering speed (3.75–3.87):** `LogoCache` and `VodPoster` decode/downsample off main thread
  via `ImageIO` (`CGImageSourceCreateThumbnailAtIndex`) with 60 MB memory/disk cache; isolated `TVVodPosterGrid` focus
  state; `TVScoreCard` made `Equatable` without `@EnvironmentObject`; pre-blended `GuideColour.shadedHex`; non-`@State`
  `FocusClock` in `TVGuideChannels`.
- **Apple TV HDR, overlay & wake-up (3.80–3.86, 3.90):** Full-screen overlay puts channel info + resolution/fps chips +
  compact stream metrics at top and recent channel history along bottom. Simplified Apple TV video settings to one
  HDR/frame-rate toggle; `HDROptions.updateVideo` reports HDR & SDR immediately on open (`onVideoFormat`) and removed
  the 2 s `playingPolls >= 4` delay in `pollHDR()` to eliminate late second black flicker. On `scenePhase == .background`
  (sleep/exit), Apple TV stops any active/pinned live stream and calls `DisplayMatcher.reset()` so waking overnight never
  leaves a dead black backdrop over the purple gradient (3.90).
- **Live TV / EPG polish (3.79, 3.86, 3.88–3.89, 3.93):** Pinned `TVGuideHeader` / `GuideHeader` time bar fixed at top
  while scrolling channels and search results (3.93). Dense short-clip channels (8+ clips averaging <20 min in 3 h,
  e.g. 24/7 music videos) collapse into one readable Now & Next card (3.89). Isolated Filter bar in its own
  `.focusSection()` above categories (3.86); immediate channel focus return on Back from full screen (3.88); voice
  search auto-submits when speech finishes and category browsing clears active search results (3.79).
- **Sports, Matching, Clutch & Reliability (3.78–3.84, 3.91–3.92):** Removed `Live (4K)` section and hid future day tabs
  on `Live Now`; kept 3 score cards per row for NCAA/most sports (only Cricket & Fighting widen to 2). Restricted
  `Matcher.isRaptorsNetwork` 4K matching to Raptors **home** games only (`game.home`, 3.91). `StreamStats` recovers
  red/yellow dots to green after 2+ min of clean playback (3.84). Clutch Alert stays on screen with live score updates
  until watched, dismissed (`✕` button; Right + Select in TV full screen), or game stops being close, and auto-hides
  after 10 s on Settings (3.92).
- **Owner workflow preferences:** Plain, simple English in replies (no code jargon) + concise time breakdown; auto-run
  git/CI without asking; clean local `build-tv`/`build-mac`/`build-ios` caches (keep the shared `build-packages/`
  Swift packages folder, 2026-12-15); build Apple apps locally ONE AT A TIME, never in parallel, using
  `scripts/build-guard.sh before|after` (2026-12-17: parallel builds spiked the folder to ~129 GB); save latest TipoffTV `.aab` to
  `shortcuts/` replacing the previous one: the Mac's auto-install job (`scripts/auto-install.sh`, 2026-12-20) does this after every successful Android build on main.

## 3.69 Live Now & 4K categories on Sports + Android 4K H.264 decode-limit notice (all apps, Sunny 2026-12-10)
- Sports categories: added **Live Now** (`HomeSelection.LiveNow` / `.liveNow`) and **4K** (`HomeSelection.Live4K` /
  `.live4K`) at the top of the sports list across Android TV, Android phone/tablet, Apple TV, iPhone/iPad, and Mac.
  Shown on Today (`homeDay == 0`) only when there are live games / live games with a matched 4K stream; grouped by
  league just like each sport. Automatically fall back to the top sport when switching to future days or when no
  matching live games remain.
- Cricket & game-screen polish: `Matcher` (Kotlin & Swift) uses a live `[now - 3h, now + 12h]` window for live
  cricket matches (covering multi-day Tests) and extends `to` to `now + 2h` for any live game running past its normal
  length; TV `ChannelRow` / `TVChannelRow` expand the channel name across the full row when `now == nil`; TV `GameCard`
  / `TVScoreCard` stack long scores (`team.hasLongScore`) under the team name like Mac and phones already do.
- Android hardware decode-limit notice: `Playback.checkDecodeLimit()` watches for sustained heavy frame drops
  (≥ 100 frames/10 s for 5 s) with a healthy buffer (≥ 2 s) and zero audio underruns on 4K H.264 ≥ 45 fps streams
  (which exceed Amlogic Chromecast's 4K@30 H.264 decoder ceiling), showing a one-time plain-English notice via
  `Playback.onNotice` instead of pointlessly reopening the stream via `fixChoppy`.

## 3.68 Heavy-playlist performance & cross-platform polish (all apps, Sunny 2026-12-10)
- Broadcast & matching efficiency: Android `BroadcastSources.nbaSchedule` streams the download directly to disk and
  uses `JsonReader` to keep only today's `gameDates` (avoiding a 50–80 MB DOM spike on 2 GB TVs) and hoists HTML tag
  regex; `Matcher.kt` hoists quality token sets out of per-channel hot loops; `PhoneGame` reuses `listing` instead of
  running `StreamSections.build` twice. Apple `Matcher.has` uses `elementsEqual` (zero slice allocation),
  `BroadcastSources.date` uses `Date.ISO8601FormatStyle`, and `VodStore.loadEverything` batches `lists` into one
  `@Published` update.
- Parity & polish: Apple `HomeFolds.redZone` and `TVHomeView.redZone` guard `model.homeDay == 0` (and Apple TV locks
  the rail on RedZone open); iOS `IOSSettingsView.setHidden` calls `model.sportsChanged()`; iPad `IOSMoviesView` tabs
  carry `.pinnedPlayerSlot`; Mac `PopOutPlayer` dismisses on Multiview start, `PinnedInfo` uses `QuietSchedule`,
  notice `.task(id: notice)` guards clearing, and `DashboardView` clears `finishedLeagueID` on future day tabs.

## 3.67 Apple stability, playback, Top Shelf & privacy pass (Mac, Apple TV, iOS, Sunny 2026-12-10)
- Crash/concurrency fixes: `ScheduleClient.parseDate` uses thread-safe `Date.ISO8601FormatStyle` instead of shared
  `DateFormatter` across concurrent task groups; `ConnLog.add` formats timestamps on the main queue; `M3U.gunzip`
  uses throwing `output.write(contentsOf:)`; `Stalker.Relay` runs blocking BSD socket I/O on a GCD thread instead of
  Swift's cooperative pool and tolerates transient `EMFILE`/`ENFILE`.
- Guide & main-thread performance: `GuideRefresh.owner` hashes credentials (no plaintext M3U URLs / Stalker MACs in
  UserDefaults) and throttles short-window/empty re-downloads to 1 h; `AppModel.loadGuide` guards overlapping tasks
  with `guideGen` + `Task.isCancelled`; `saveChannels` and cold-start `channels.json` decode run off `@MainActor`;
  `dayTabs` caches labels per sports day; `dayGames` keyed by `"yyyyMMdd"`; `clearAccountData()` cancels/clears all
  per-account tasks and caches; `updateScores()` only marks `fetchedLeagues` after success.
- Playback & platform fixes: `VodPlayerController` gives VLC 5 s before treating `.stopped && !started` as failure,
  only publishes changed playback state, defers AVPlayer resume seek until `.readyToPlay`, and clears Cast callbacks
  on `close()`. iOS guards `.background` / `.active` / lock-screen handlers against `CastManager.shared.isCasting`,
  applies `muted` in `IOSPlayback.startVLC`, and clears `rangeLookup`/`fpsLookup`/`dynamicRange` in `AVEngine.stop()`.
  Apple TV allows Down to open the menu whenever `next` episodes exist, and Top Shelf decodes 160 px thumbnails via
  `ImageIO` (max 6 concurrent) to avoid Jetsam kills on busy weekends.

## 3.66 Android reliability, playback & slow-TV speed pass (Android, Sunny 2026-12-10)
- Playback & Cast: `Playback.open` keeps the 400 ms single-connection cooldown when a previous switch was still pending;
  `Playback.poll` returns early while `pendingOpen != null` so FreezeWatch can't cancel reconnect backoff; `stop()`,
  `outputChanged()`, and freeze restarts reset `firstFrame` / stats cleanly. `VodPlayerScreen` skips `player.prepare()`
  when already Chromecasting and detaches `PlayerView` on release; `Cast.filmLoaded` clears on `load()` and `detach()`.
- TV speed: `GuideRow` takes a parent-measured `timelineWidth` (no per-row `BoxWithConstraints` SubcomposeLayout) and
  caches `Guide.fill` colours outside the focus lambda; `SettingsScreen` uses `Settle` and a `LazyColumn` for Changelog;
  `NowPlayingBar` and EPG timers pause on `pageCovered` (full screen or multiview); `Multiview` fixes snapshot-state
  writes in composition/layout; `VodStore.favourites()` and `AppModel.hiddenChannelNames()` / `multiviewFavouriteChannels()`
  avoid per-frame O(N²)/O(N) rebuilds.
- Data & guide: `VodStore.clearCache()` resets in-memory state and reloads; `Vod.kt` never logs raw Java exception URLs;
  `GuideWorker` initialises `M3U`, checks stored `guideEnd` in `Meta` before touching `live.json`/`guide.json`;
  `GuideRefresh` hashes `owner`, throttles short-window re-downloads to 1 h, and deduplicates concurrent downloads;
  `loadGuide()` no longer overwrites `updatedAt`; `XtreamClient` reuses a fresh M3U download across `login()`→`live()`
  and uses `ThreadLocal` XMLTV date parsers; `Stalker` detects HTTP 200 auth failures and backs off relay `accept()`
  errors; `dayGames` keyed by `"yyyyMMdd"` and invalidated on sport/league hide with guarded `dayLoading`.

## 3.65 Full week on Sports, steady side menu (all apps, Sunny 2026-12-10)
- Day tabs expanded from 2 future days to 6 (`1..6` / `1...6`, 7 tabs total: Today + next 6 days). All day-tab bars
  scroll horizontally when needed (Android TV `DayTabs` tightened to 12 dp / 6 dp spacing so 7 fit comfortably on 1080p
  with `horizontalScroll`; Android phone `PhoneDayTabs`, Apple TV `dayTabs` with `.scrollClipDisabled()`, iOS
  `IOSDayTabs`, Mac `dayTabs` all horizontally scrollable). Switching back to Today cancels any in-flight day fetch.
- TV side-rail flicker fix: clicking a score card to open the game screen (or going Back to Sports) disposed the
  focused card/stream before the new screen took focus, causing Compose / tvOS to drop focus onto `NavRail` / `TVRail`
  for a frame and flash the expanded rail open. Now `AppModel.openGame` / `closeGame` lock the rail (`railLocked`,
  blocking `canFocus` and `enterAt` on `NavRail`, unlocked as soon as `GameScreen` / `HomeScreen` takes focus or after
  350 ms) and Apple TV `TVNav.lockRail()` disables `TVRail` for 500 ms across `nav.homePath` push/pop. Not device-tested.

## 3.64 Day tabs on Sports, parental PIN, Clutch Alert (all apps, Sunny 2026-12-09)
- Day tabs: `homeDay` (0 = today, 1-2 = next sports days) + `dayGames` on both AppModels; `showDay(i)` fetches
  `Espn.scheduleOn` / `ScheduleClient.games(on:for:)` (ESPN scoreboard `?dates=`, cached 30 min per league+day, no
  cricket). Android's `home` index and Apple's `games(for:)` / `games(inLeague:)` read the day's list, so the whole
  Sports page (sport counts, sections) follows; Apple multiview uses `todayGames(for:)`. Later-day cards show no
  stream count and only post `laterNotice` ("…starts Thu 10th at 7:30 PM"), no game screen. Labels from
  `Espn.dayLabel` / `ScheduleClient.dayLabel` ("Thu 10th"). Not persisted: the app opens on Today.
- Parental PIN: prefs `parentalPin` (empty = "0000"). Turning Adult content ON asks for it (Android `PinDialog` number
  pad, works with remote digits and touch; Apple `ParentalPinSheet` SecureField). Change = current PIN then new one.
  Turning it off needs no PIN. Forgotten PIN: clearing the app's data resets it.
- Clutch Alert: `Clutch.isClose` (Models.kt / Models.swift, same numbers): basketball progress ≥ 0.9 & ≤ 5 pts,
  football ≥ 0.9 & ≤ 8, hockey ≥ 0.85 & ≤ 1, baseball ≥ 0.77 & ≤ 2, soccer ≥ 0.83 & ≤ 1. Leagues = favourite sports'
  (NBA + NFL when none). Only while one stream plays (not multiview, not demo), once per game per launch, needs main
  streams, never the game you're watching; banner clears after 20 s. Behind full screen the normal score poll is off
  (2.67), so `clutchScores()` fetches only those leagues each minute. TV full screen: centre/OK switches
  (`watchClutch`: best main stream, full screen if in full screen else mini player). Pref `clutchAlert`, default on.
  Not device-tested.
## 3.63 Guide refreshes by need (all apps, Sunny 2026-12-10: ideas 1-4, not a refresh-interval setting)
- Rules in `GuideRefresh.kt` / `Shared/GuideRefresh.swift` (keep in step): full download when the median channel has
  < 3 h left (< 5 h while idle = nothing playing), no guide, or a day old; else an hourly conditional GET
  (If-None-Match / If-Modified-Since; 304 = "Guide unchanged" in the connection log, no progress bar). Providers that
  send neither ETag nor Last-Modified are never "checked", only the 3 h/5 h/24 h rules. Window now 12 h ahead
  (Apple: max(guideHours, 12 h)). Meta (owner, savedAt, checkedAt, validators): Android prefs "guide-refresh", Apple
  UserDefaults "guideRefreshMeta". The 3/9/15/21 h slots now only drive the channel list.
- Gap fill: `fillGuideGaps` asks Xtream `get_short_epg` (base64 titles, Unix-second times) for up to 24 channels on
  screen with nothing on now, two at a time, each channel at most every 30 min; called from the EPG lists (Android
  Epg.kt / PhoneEpg.kt, Apple TV TVLiveView, iOS IOSEPGView list, Mac GuideView) after 600 ms. Not M3U/portal/demo.
- Only changed rows: Android `GuideRefresh.merged` keeps old lists for unchanged channels and GuideRow's cut is keyed
  on the channel's own list; Apple `publishGuide` skips publishing/rematching an identical guide.
- Android background: `GuideWorker` (WorkManager 2.10, every ~2 h, network + battery not low) runs the same rules
  while the app isn't on screen (`GuideRefresh.appInFront`), shares `GuideRefresh.lock`; `cameBack` reloads guide.json
  when its file time is newer (`guideFileSeen`). Apple TV/iPhone: on open/resume only (didBecomeActive → refreshIfDue);
  the Mac's minute timer keeps running in the background.

## TipoffTV: the Google Play build (2026-11-29)
- Android has two product flavors (`android/app/build.gradle.kts`): `sideload` = Courtside (GitHub APK, own updater,
  targetSdk 35) and `play` = TipoffTV (targetSdk 36 as Play requires,
  no updater). Shared code stays in `src/main`; `BuildConfig.APP_NAME` / `BuildConfig.PLAY` for the few
  differences in screens.
- Courtside-only files: `src/sideload/` (Updater.kt, the install permission + FileProvider, banner).
  TipoffTV's do-nothing Updater and its banner: `src/play/`. Prefs moved to `src/main/Prefs.kt`.
- 2.60: the built-in VPN (Android) and proxy (Apple) are removed from every app; people use their VPN provider's
  own app or a router VPN instead. Don't add them back (Play rejects VPN code in non-VPN apps).
- CI (android.yml): `assembleSideloadRelease` (published as before) + `bundlePlayRelease`, kept as the run's
  artifact `TipoffTV-<version>-<build>.aab` (30 days; never on the public releases) and uploaded to Play Console by
  hand. It fails if the bundle has REQUEST_INSTALL_PACKAGES or a VPN service, and warns on native libraries not
  aligned to 16 KB pages. Upload key: secrets PLAY_UPLOAD_KEYSTORE (base64) + PLAY_UPLOAD_KEYSTORE_PASSWORD,
  alias `upload`; without them the bundle is signed with a throwaway key.
- Package ID `com.sunnysideappsca.tipofftv` (studio Sunnyside Apps). Store text, Play Console answers and the
  privacy policy: `store/listing.md`, `store/privacy.html`. The live site (home + privacy page) is the public repo
  `sunnysideappsca/tipofftv` (GitHub organization, separate from the personal account) on GitHub Pages: https://sunnysideappsca.github.io/tipofftv/privacy.html. Support:
  sunnysideappsca@gmail.com (`PlayInfo.kt`, shown in TipoffTV's Settings). TipoffTV hides the Changelog section
  (it's Courtside's history).
- Demo login (2.57, both flavors): server/username/password `demo` → `Demo.kt`, no network: invented channels,
  generated guide, freely licensed HLS test videos. For Play's reviewers (App access) and screenshots.
- 2.69: the demo login also gets invented games (`Demo.schedule`, no ESPN, no broadcast lookups) whose names appear in
  the demo guide, so they match the demo channels. TipoffTV's icon is logo option F ("Stadium", `src/play/res`).
- Store screenshots: Actions › "TipoffTV screenshots" (screenshots.yml + android/screenshots.sh): phone (Pixel 7) and
  TV (1080p) emulators, debug build opened with `--es shot home|game|epg|settings` (MainActivity.shot, debug only,
  Lite mode off). Results on the `tipofftv-screenshots` branch: raw shots in phone/ tv/, Play-ready captioned
  images in store/phone store/tv (android/store_images.py + mockups in store/graphics/mockups for auto-group and
  multiview). 2.70: the demo shows generic league names (`League.label`, `Demo.active`); Sintel's test link died,
  so demo channels use Big Buck Bunny / Tears of Steel / Apple's test pattern (`Demo.streams`).
- Scores still come from ESPN directly during closed testing; plan: move them behind our own small server and switch
  that to a licensed API before production. Full plan: claude.ai project doc `claude/gridlinetv-plan.md`.

## 3.55 Open TV rail names Connections and Version (Android TV + Apple TV, Sunny 2026-12-08)
- Open rail only: `RailStatus(model, open)` / Apple `status` show icon + "Connections" + "1/2"; the update button
  (Android) shows icon + "Version x" / "Update to x" / "Downloading 40%" / "Install update" / "Checking…"; Apple TV's
  version sign shows "Version x" or "Update to x" (not a button: Apple TV updates from the Mac). Closed rail unchanged.

## 3.54 EPG tab renamed Live TV (all apps, Sunny 2026-12-08)
- Tab label "Live TV" everywhere (Android `Tab.EPG` title, `TVTab.epg` raw value, Mac TopTab, iOS tabItem, Tips group
  titles, Mac Settings panel, settings texts that name the tab). Code names unchanged. The guide download status
  ("Refreshing EPG…", "EPG refreshes after this stream", Mac's "EPG ⟳" button) still says EPG: that's the guide data.

## 3.44 Stalker portal login on Apple + the day's combined Apple release (Sunny 2026-12-07)
- Shared/Stalker.swift = Android Stalker.kt: `XtreamCredentials.stalker(portal:mac:)` (kind "stalker"), `isStalker`,
  `noConnectionCount` (M3U or portal; Multiview and refreshAccount use it), `LoginKind` drives the three-way pickers.
  `Channel.url` = "stalker:<escaped cmd>". Guide: `AppModel.loadGuide` calls `Stalker.guide` (get_epg_info) instead of
  XMLTV. Players get http://127.0.0.1:<port>/stalker/<id>.ts (.m3u8 for the iPhone's AVPlayer; the relay swaps a
  .ts / extension=ts link to HLS) from `Stalker.Relay` (BSD socket, 302 to a fresh create_link). iPhone Chromecast:
  `AppModel.castURL` asks the portal directly. VodStore skips portals. Label "Stalker portal" everywhere (Android's
  "MAC portal" renamed); kindName "Stalker portal (MAC)". Not tested against a real portal on any app.
- Same release: Apple guide live highlight (Android 3.41/3.42) and Apple TV league heading with one league (3.43).
  Branches claude/apple-live-guide and claude/apple-league-heading merged.

## 3.40 Android phone multiview, film casting and PiP (Sunny 2026-12-07)
- Phone/tablet multiview: `PhoneMultiview` (Multiview.kt) drawn by PhoneShell over a black cover; slot 0 = the shell's
  PlayerVideo at `tileBounds`, other slots `TileVideo` like the TV. Upright stacked, sideways `tileFrames`. Tap =
  `tileSound` (no big tile), hold = `TilePanel(phone = true)` full screen. Entry: hold `PhoneGameCard` / `PhoneChannelRow`
  → Watch alongside (`canWatchAlongside` no longer TV-only). Sunny: tiles capped by the plan's total connections
  (`tileCapacity`); phones skip the in-use count in `connectionFree` (TVs still check it). Leaving on phones keeps the
  sound tile pinned (`leaveMultiview`/`handOver` only go full screen on TVs). No PiP while multiview (leaving ends it).
- Films on Chromecast: `Cast.loadFilm` (BUFFERED, content type by extension, start time), `Cast.position/duration/
  seekTo/onFilmFinished`. VodPlayerScreen: `castIndex` != null = on the TV (ExoPlayer stopped); connect moves it there
  at the current spot, disconnect resumes here. Episodes continue on the TV. Cast button opens `CastPicker` (now public).
- Film PiP: button on the film player (API 26+), auto-enter on 12+ (`updatePip` counts `vod.playing`); overlays hidden
  while `PhoneUi.inPip`.

## 3.39 Deep dive: speed on slow TVs (all apps, Sunny 2026-12-07)
- Android: favourites checked against sets cached by the saved text (`isFavoriteChannel/Category`); `updateGames`
  doesn't republish an unchanged list (Guide.team cache and HomeIndex survive score polls); Home sections and
  channel-sport lists are `remember(key){ derivedStateOf{} }`; hidden EPG stops its minute clock (`shown`);
  `applyFilters` runs on Default; VOD search debounced on Default; `Espn.recent` reuses a quiet league (nothing live
  or within 15 min) for 290 s and keeps a failed league's last result for the sports day; guide sends User-Agent;
  NowPlayingBar ticks each minute; TvButton scale layer only when focusedScale != 1.
- Apple: PlaybackController / AVEngine status, resolution, fps, audio, HDR, aspect publish only on change (willSet +
  objectWillChange); DownloadWatcher reports per 256 KB and the model only on a new MB/percent; `StreamSections.Memo`
  in the game screens; `AppModel.games(inLeague:)` (gamesByLeague kept in games' didSet); `rematchGeneration` drops
  stale overlapping rematch results; `View.everySecond` replaces `onReceive(Timer.publish…)` in bodies; LogoCache
  retries failures after 5 min.

## 3.38 Sports tab, rail names, Tips, renames (all apps, Sunny 2026-12-07)
- Home tab is called Sports everywhere (Android `Tab.HOME` title, `TVTab.home` raw value, Mac TopTab, iOS tabItem,
  Tips group titles and settings texts). Code names (`Tab.HOME`, `.home`, HomeView) unchanged.
- TV rails open while focused (undoes 2.36/2.38 icons-only, Sunny asked): Android `NavRail` 56 → 190 dp when
  `model.tabsFocused`, Apple TV `TVRail` 108 → 340 pt while `focused != nil`; drawn over the page (page padding stays
  the closed width), every tab row the same width (so Down stays in the rail), no animation, 1-2 px border on the right.
  Status + version keep the closed width.
- Settings › Tips on the TVs: one focusable panel per group (Apple `TVTipPanelStyle`, Android `TipsSection` TvButton
  with orange border), not one row per tip. Android `Tips.tv(RemoteKeys.of(context))`: `RemoteKeys` (Device.kt) —
  Google-made boxes (Build.MANUFACTURER "Google": Chromecast with Google TV, Google TV Streamer) have no Play/Pause;
  a Play/Pause or channel key press (MainActivity.dispatchKeyEvent → `RemoteKeys.saw`, prefs "remote") turns those
  tips on. iPad: `Tips.ios(pad:)` drops the "turn sideways" tips (verticalSizeClass is never compact on iPad).
- Settings › Hidden › "Adult content" switch: on = shown. The pref is still `hideAdultContent` (Swift and Kotlin),
  the switches just invert it.
- "Auto-Group" is called "Group Categories" in every app (EPG and Movies/TV Shows); prefs unchanged.

## 3.34+ Apple apps catch up with Android (Sunny 2026-12-06: "bring all the other apple devices up to speed")
- 3.34: Swift `Categories` (Shared/Categories.swift) = Android `Categories` (Matcher.kt top, same TABLE), and
  `CategoryGrouping.build` = Android Guide.kt (PPV, International, own countries). check.yml job `grouping` compiles
  them with a tiny main (scripts/grouping/main.swift) and diffs against Android's own output for the samples
  (scripts/grouping/make_expected.py runs the Kotlin with kotlinc; rerun it after changing either side).
  Flags are ISO codes: 🇦🇷 → Argentina (fixed on Android too; "AR |" text stays Arabic).
- 3.34: Settings › Account panels on all Apple apps (`XtreamCredentials.title/kindName`); Apple TV Home without
  TVLeagueList (still in the file, unused; `folded` never set), centred league headings, "Hide <league>" on score
  cards; Home icon `sportscourt.fill` (TV, iPhone).
- Already equal, nothing to port: instant EPG (SwiftUI keeps the TV tabs), stats panel (Apple had one panel).
- Android only on purpose: auto-download updates, background-kill handling. (Stalker portal came to Apple in 3.44.)
- 3.35 Movies & TV Shows on Apple: Shared/VodModels.swift, VodGrouping.swift (+ SortingDictionary reading
  Shared/sorting.json = Android assets/sorting.json, CI cmp's them; Shared/vod-world.json = Java Locale names from
  make_expected.py), VodStore.swift (VodStore.shared: Xtream + M3U, day cache Caches/vod/<owner>, prefs
  `vod.<name>.<owner>`), VodPlayer.swift (VLC film player, saves every 10 s). Screens: TVMoviesView, IOSMoviesView,
  MacMoviesView. `AppModel.stopForFilm()` stops live/multiview before a film. Prefs.vodTab / vodGrouped.
- 3.36 multiview up to 4 tiles on Apple = the saved patch (Shared/Multiview.swift slots 0–3, TVMultiviewPanel,
  MultiviewBrowseMenu on Mac/iOS) + Android 3.14 on Apple TV (no header/hints, 10 pt edges and gaps, caption on the
  video, floating Add stream pill or empty 4th cell) + 3.16: `Multiview.open` calls `AppModel.noteInHistory`
  (historySize 12), `recentForMultiview` heads the browsers, `alongsideFromHistory` = hold select in the TV full
  screen strip (TVPlayPauseHold .select), right-click on Mac, press and hold on iOS.

## 3.26 Adult content switch (all apps, Sunny 2026-12-06)
- Settings › Hidden › Hide adult content (default on): `applyFilters` drops live categories and channels whose name
  matches `Adult.matches` (Android Adult.kt) / `AppModel.isAdult` (Swift); same word list (adult, xxx, 18+, porn,
  erotic; "adult swim" excepted), keep them in step. Android's Movies & Shows uses the same switch
  (`settings.hideAdultContent`, replaces `vodHideAdult`; `AppModel.setAdultHidden`). Apple: `Prefs.hideAdultContent`,
  views write it via @AppStorage + `model.adultContentChanged()`.
- The old auto-hide (adult categories put in Hidden once, `adultHandled`) is gone; those ids leave Hidden once.

## 3.29 Full screen on pick (SUPERSEDED by 3.103: every pick is full screen) (Apple TV, iPhone/iPad, Android; Sunny 2026-12-06)
- Every channel/stream pick in a list goes through `AppModel.pick` (Swift + Kotlin): the one already in the mini player →
  full screen; another one while the mini player plays → replaces it there (undoes 2.68's "pick goes full screen" on
  the TVs); nothing playing → full screen if `fullScreenOnPick` (default on; Settings › Playback), else mini player.
  Lite "no corner" still always goes full screen. Mac left alone: click = mini player, double-click = full screen,
  and the guide pins as the selection moves with the arrow keys.

## 3.21 MAC portal login (Android; Apple since 3.44, renamed Stalker portal; Sunny 2026-12-06: "try it, remove it if it doesn't work")
- Stalker / Ministra portals (MAG boxes): portal address + MAC. All in `Stalker.kt`; account = `Credentials` kind
  "stalker", server = portal, username = MAC (normalised 00:1A:79:…), password "". `noConnectionCount` = M3U or portal.
- Pretends to be a MAG250 (UA, X-User-Agent, mac cookie, sn/device_id from hashes of the MAC). Endpoint guessed from
  the address: …/stalker_portal/server/load.php, else portal.php, server/load.php, stalker_portal/server/load.php.
  Session = handshake + get_profile, reused 50 min, redone once on "Authorization failed". Channels: get_genres +
  get_all_channels (streamed), else paged get_ordered_list. `Channel.url` = the portal's cmd; epgId "s<id>"; guide
  from get_epg_info (portal's own, not XMLTV).
- Streams: players get http://127.0.0.1:<port>/stalker/<id>.ts; `Stalker.Relay` calls create_link on every open and
  302-redirects (links are one-shot/short-lived, so reconnects get a fresh one). Chromecast gets `Stalker.link` directly.
  Assumes TS links (an HLS link would fail through the TS extractor). No VOD for portals.
- To remove: delete Stalker.kt and the `isStalker` branches (Models, Xtream, AppModel, Vod, login screens, PhoneSetup,
  settings). Not yet confirmed with a real portal.

## 3.11 Simpler Home (Android only, Sunny 2026-12-06; Apple skipped for now)
- Home tab icon: a court (`CourtIcon.kt`; for Apple use SF `sportscourt.fill`) instead of a house.
- Android TV: the league side menu is gone (`LeagueList`/`LeagueRow`, the folded sports strip). A sport shows every
  league one under the other; headings are centred (logo + name) with a faint line each side. Hide a league: hold a
  score card ("Hide NBA"). Android phone keeps its league chips. Apple TV still has `TVLeagueList` (a port was built
  and dropped: remove the folded list, centre `sectionHeading`, Hide on the card's contextMenu).
- Loading: Android TV Home's focus key for Live Now is the top sport (`sideKey`), so focus no longer starts on the
  bottom sport.

## 3.10 Multiview up to 4 tiles (Android TV; Apple in 3.36)
- `AppModel.Tile(item, gameId, slot)`: slot 0 = Playback (the app's player), 1–3 = `tilePlayers` (was `tile2`). A tile
  keeps its slot while others come and go; a new tile takes the lowest free slot (so slot 0 again after its tile was
  removed; until then `tileBounds` is null and `pinned` still names the removed stream). `MAX_TILES` 4,
  `tileCapacity` = min(4, provider max; 2 on slowDevice), `addTileBlocked` says why not.
- `addTile` (checks one more free connection via `connectionFree(ours)`), `placeTile(target, gameId, channel)`
  (null target = add), `removeTile` (3–4 tiles: only that one; 2: leave keeping the other), `leaveMultiview`
  hands over any slot ≠ 0 (2.98). Layout `tileFrames` in Multiview.kt: 2 side by side, 3–4 in 2×2 (empty 4th cell
  says "Add stream below"), big = one big + column. Add stream pill under the tiles; `TilePanel` = tile options or
  browser (live games, favourite channels, categories → channels); Back goes up a level.
- 3.14 (Sunny: maximize space): no header/hints, 4 dp padding and gaps, caption on the video (bottom-left chip),
  focus outline drawn over the video; Add stream = floating pill at the bottom, or the empty 4th cell with 3 tiles.
- 3.16: every tile's stream goes into `watched` (`noteInHistory`, cap `HISTORY_SIZE` 12) as it opens. Full screen
  strip: OK on a recent acts on key up; held (repeat) = `alongsideFromHistory` (watch alongside, or add a tile).
  Multiview browser lists `historyForMultiview()` first.
- Apple version: merged in 3.36 (see 3.34+ section).

## 3.7 Categories for any provider, account panels (Sunny, 2026-12-06)
- A second provider (BIH/ARG 3-letter prefixes, PPV, USA without its own folder) broke the grouping. Now one
  reading of a category's country (Android only so far; Sunny: skip Apple for now): Android `Categories.country` → (name, own, rest)
  from a prefix before any separator (| ｜ ┃ : » • ★…), "[US] x", a leading capital code with no separator ("USA NBA",
  3-letter codes only, minus `bareExceptions`), a flag emoji, or a leading country name. One TABLE
  (`Display(*=own)=codes,names`) holds ISO 2/3-letter codes, sports codes (GER, NED, SUI) and names. Port to Swift
  CategoryGrouping when Apple gets it.
- Tree: own countries (USA, UK, Canada, Australia, NZ, Ireland, Caribbean) → Country › X (2+ categories); others →
  Country › Foreign › X. Sports: 4K, PPV (never a country), International › X for foreign sports, then league, then
  own country, then provider prefix, then Streaming services. Folder ids changed for Sports › US → Sports › USA.
- Android TV Settings › Account: one panel per saved account (`AccountPanel`); phone: one group per account.
  Apple apps still have the old grouping and the 2.92 account list.

## 3.1 Movies & Shows (Android only so far, Sunny 2026-12-05)
- Plan doc: https://claude.ai/artifact/U7swiM2AyXEtr2ETNuAtdA (Apple port = phase 3, sports replays = phase 4, not built).
- `Vod.kt`: models (`VodCategory`, `VodItem`, `VodDetails`, `VodEpisode`, `VodPlay`), `VodStore` (one per AppModel as
  `model.vod`, follows `credentials` via snapshotFlow), `VodProgress` (prefs "vod": `spots.<owner>` positions,
  `recent.<owner>` Continue watching; finished at 92% or <3 min left). Xtream calls go through
  `XtreamClient.vodDownload` to cacheDir/vod/<owner>/<name>.json, reused for a day, one request at a time (Mutex);
  lists parsed with JsonReader. Categories when the tab opens, a category's list when it's shown, details on a page,
  `get_vod_streams`/`get_series` with no category only for search. `check()` after each channel load decides
  `available` (pref `has.<owner>`, so the tab shows at once next launch). M3U: `M3U.parse` keeps non-live entries as
  `VodEntry` (max 120k, memory only, `M3U.lastVod`); `m3uReady` sorts them (`Show S01 E02` regex or /series/ = episode).
  Demo login: `DemoVod` (3 open films + a 3-episode show).
- `VodScreens.kt`: TV `MoviesScreen` (left panel: Continue watching, Search, MOVIES, SERIES categories; posters
  right; page replaces the grid; Back: page → poster → left panel), phone/tablet `PhoneMovies` (category list →
  grid → page). `Tab.MOVIES` shows only while `model.vodTab` (available && Settings › Movies & Shows › Show).
- `VodPlayer.kt`: its own ExoPlayer per film (PlayerView without its controller, our Compose controls), released on
  close. `VodStore.beforePlay` stops multiview, full screen and the pinned stream first. Episodes = playlist (next
  plays by itself). Error: one reopen at the same spot, then a message. No casting, no PiP for films yet.
  MainActivity.onStop → `VodNow.pauseAndSave`. Logs name films/episodes by id only.
- Not yet confirmed on devices. Possible next: hide single categories (hold), cast mp4 films, Apple apps, replays.
- 3.6 (Sunny, testing a second provider): two tabs, `Tab.MOVIES` / `Tab.SHOWS` (`Tab.vodKind`, `model.showsTab`,
  prefs `kinds.<owner>` = "m"/"s"); `vod.show(kind)` resets selected/detail/query when switching. Speed: `load(cat)`
  sets `wanted`, and a queued category request is dropped when its turn comes if you've moved on (`fetch(skip)`).
  `loadEverything(kind)` starts when a tab opens (after categories) in its own lane (`bigLane`, so at most 2 API
  requests at once), fills every category's list and search. Lists sorted by `vodByRelease` (releaseDate/year,
  else year at the end of the name, then `added`). Movie player: chips under the title from `mediaInfo` (resolution
  by width or height, HDR, fps, codec, `Playback.soundLabel` + plain audio codec).
- 3.8: `VodGrouping.build` (VodGrouping.kt) lays out each tab's categories: New releases on top, folders Genres /
  Countries & languages (`Categories.country`; the country on >half the categories is the provider's main one and
  isn't foldered) / Streaming services / 4K & 3D (2+ members), then the rest by `NaturalOrder`. `vod.openFolders`.
  Favourites on top (hold select / long press; prefs `fav.<owner>` set of category keys; unset = the New releases
  categories, `VodGrouping.isNewReleases`).
- 3.12: `VodGrouping.place` finds the country anywhere in the name: language words → country first ("Movies -
  Kannada" → India; table in VodGrouping), then `Categories.country` (prefix), "XX - …" / "… - XX" codes, a country
  after a dash. Countries › country (2+ categories) › categories (`Row.Folder` nests; `foldersOf`). Hold menu
  (`holdPrompt`, the EPG's `HoldMenu`): Favourites / Hide; folder: hide all. Hidden per account: prefs
  `hidden.<owner>` (key → name), filtered in `categoriesOf`, listed in Settings › Hidden.
- 3.15: `VodGrouping.world`: every country/language name from `java.util.Locale` (English), language → home country
  from the locale data, matched as 1–3 word phrases anywhere in the name. Only English-speaking "main" places stay
  out of Countries. Test harness idea: compile Categories (Matcher.kt top) + VodGrouping with kotlinc and dump.
  Then leftover categories get name-based folders: same name but a number (`numberStem`, 2+) and same first word
  (`firstWord`, 3+, not generic words). `settings.vodGrouped` = Auto-Group switch (off: `VodGrouping.flat`).
- 3.22: `assets/sorting.json` (~19 KB), built by `python3 android/sorting_dictionary.py` from lists Claude wrote (Sunny: no
  outside AI, no keys, no server, nothing big on the device). `SortingDictionary` (1–3 word phrases, accents removed):
  places → country folder, genres, sports, services, quality, generic. Checked first, old rules stay as the backup.
  Order: Sports, Countries, 4K & 3D, Services, Genres. Hold menu › Move to folder (`vod.moved`, prefs `moved.<owner>`).
  To fix a wrong folder: add the word to the script, rerun it, ship. EPG grouping doesn't use it (yet).
- 3.27: `VodCategory.label` (`vodLabel`) drops Movies/Series words and leftover dashes for display and A–Z; folders
  still read the full name. `numberStem` uses the words before the first number ("Server 1 NEW" → server).

## 2.98 Smooth exit from multiview (all apps, Sunny)
- Leaving with tile 2 (its sound, or Remove tile on tile 1) used to close tile 2 and reopen its stream on the main
  player (sound gap + reconnect). Now `Multiview.handOver` / Android `AppModel.handOver`: close tile 1, wait 1 s, open
  tile 2's stream on the main player muted, while tile 2 plays on with sound over the whole multiview screen
  (`handingOver`: Apple views show main video under `second.view`; Android places the main video full screen and tile
  2's single `TileVideo` (now positioned from `tile2Bounds`, SurfaceView `setZOrderMediaOverlay`) over it). Main shows a
  picture (+0.5 s, max 12 s) → tile 2 closes, main unmutes, full screen / mini player carries on with no reopen.
  Provider never sees more than the two multiview had. Leaving with tile 1 was already seamless.

## 3.3 (Sunny)
- iPhone/iPad: no Finished chip (finished games back in their league sections, sorted last); no score card on the game
  screen. TVs/Mac/Android keep the 2.45 Finished entry.
- Watch alongside: 3.19 ignored the in-use count on all Apple apps; 3.23 keeps that on iPhone only (it said 2 of 2 with one
  stream on iPhone); only max >= 2 is required, the count is just logged. iPhone: refresh bar only, no text (3.19).

## 2.97 iPhone multiview (Sunny)
- Stacked: two tiles one under the other (`CourtsideiOS/IOSMultiview.swift`, fullScreenCover from IOSShell; the pinned
  player is hidden while `Multiview.shared.active`). Tap = sound only (iOS ignores `big`), hold = swap/another game/
  remove, Done = keep the sound tile in the pinned player (`resume` only goes full screen on tvOS now).
- Shared Multiview drives tiles through `MultiviewPlayer`; iOS sets `mainPlayer = IOSPlayback.shared` (AVPlayer first,
  VLC fallback, `setMuted`), tile 2 = `second` (VLC). Entry: hold menus on stream rows, live game cards, EPG channels
  (`IOSWatchAlongsideButton`, hidden while casting). Leaving the app ends multiview (tile 1 carries on / PiP).

## 2.96 M3U playlist login (all apps, Sunny)
- An M3U account is an `XtreamCredentials` / Android `Credentials` with `kind = "m3u"`, server = playlist URL,
  username "m3u", password "", `guide` = optional XMLTV URL; saved/switched like any 2.92 account.
- Parser: Swift `enum M3U` in Shared/XtreamClient.swift, Android `M3u.kt`. Live entries only (skips /movie/, /series/,
  .mp4/.mkv…). Categories = group-title ("Other"), epgID = tvg-id, channel id = FNV-1a of group|title|tvg-id (same on
  both platforms, stable for favourites). `Channel.url` holds the entry's stream address. Header url-tvg/x-tvg-url is
  remembered per account (`m3uGuide.<hash>`) and used when no guide address is set; .gz guides are unpacked.
- `XtreamClient` branches on `creds.isM3U`: login = download playlist; no account info (`AccountInfo.m3u`), so the
  connection count/expiry are hidden and multiview doesn't check free connections. iPhone (AVPlayer) tries a ".ts"
  address as ".m3u8". Logs name M3U streams by channel id (`M3U.note/channelID`), never by address.
- Phone setup page (TV/Mac QR) has Xtream / M3U tabs (kind=m3u, playlist, guide).
- No catch-up anywhere in the app; M3U can't give connection counts or expiry. (3.1: its films and episodes now feed Movies & Shows on Android.)

## 2.95 Settings › Tips (all apps, Sunny)
- A Tips section (before Changelog) lists the shortcuts that aren't obvious, per device: `Shared/Tips.swift`
  (`Tips.forThisApp`: tv / mac / ios lists) and android `Tips.kt` (`Tips.tv`, `Tips.phone(tablet)`).
  Hand-written from the code, so when a shortcut, hold menu or gesture changes, update the tip too.

## 2.94 Refresh progress bar (all apps, Sunny)
- While channels or the guide download, a bar runs along the bottom: `RefreshStrip` / `RefreshBar` (Shared/RefreshBar.swift,
  android RefreshBar.kt), state from `refreshState` (label + fraction; nil fraction = sliding piece). Fills from
  `guideProgress`. TVs: very bottom of the screen right of the rail; its label only with nothing playing (the
  now-playing bar's right end says it otherwise). Mac: bottom of the window. Phones: just above the tab bar.
  Android got `downloadingChannels` (true only around `client.live()`).

## 2.53 (2026-11-28, Apple TV Top Shelf)
- New target `CourtsideTopShelf` (tv-app-extension, bundle ca.sunny9781.courtside.tv.topshelf, `CourtsideTopShelf/`,
  `CourtsideTopShelf-Info.plist`), embedded in CourtsideTV ("Embed Foundation Extensions" + target dependency, ids C0A6…).
  Self-contained (no Shared/): `Scores.swift` fetches ESPN scoreboards itself (NBA → NFL → soccer leagues → other team
  leagues live only), `ContentProvider` draws `ShelfCard` (308 pt square, ImageRenderer ×2) to Caches/topshelf/<id>-<time>.png
  and returns one TVTopShelfSectionedContent section. Fallback image: a team logo URL.
- Cards link to `courtside://game/<leagueID>-<espnID>` (CFBundleURLTypes in CourtsideTV-Info.plist); TVRootView
  `.onOpenURL` → Home, `.league(id)`, `homePath = [gameID]`. TVRootView calls `topShelfContentDidChange()` when
  `model.games` changes (at most once a minute).
- Only shows when Courtside is in the top row of the Home screen.
- 2.53 showed only the static Courtside picture on Sunny's TV (installed, top row). 2.54: UIKit drawing
  (`ShelfCard.draw`, UIGraphicsImageRenderer) instead of SwiftUI ImageRenderer, completion-handler entry point,
  ephemeral URLSession with 4–5 s limits, PNGs in the temp folder, max 10 cards; fallbacks: logos if drawing fails,
  one "No scores right now" card (NBA league logo) if nothing comes back. What shows tells which step fails.
- 2.54 still only the static picture. Console (search "topshelf"): the extension runs, HeadBoard fetches, then
  "Skipping content update for [ca.sunny9781.courtside.tv] because it is unchanged": HeadBoard can't use image files
  the extension writes (tmp/Caches; forums agree: bundle files and https URLs work, generated files don't; App Groups
  would need a paid account). 2.55: no drawing; image = home team logo via ESPN combiner (https, 400×400), score/time
  in the item title. Drawn cards would need images served over https (e.g. a small image service).
- 3.2 (Sunny: still no games, 2026-12-05): item identifiers were the bare game id, and HeadBoard skips content it
  thinks is unchanged, so the shelf stayed on old/broken content. Identifiers are now `<gameID>|<caption>|b<build>`
  (plain text, never hashValue). NSExtensionPrincipalClass moved first in the NSExtension dict (forum report: otherwise
  the extension can end at once). If it still shows the plain picture: restart the Apple TV once (clears HeadBoard's
  cache), then check Console for "CourtsideShelf".
- 3.5 real cause (Console, 2026-12-06): the add-on process started and exited with code 3 ("termination reported by
  launchd (0, 0, 768)") ~6 ms later, before any CourtsideShelf log; HeadBoard: "Failed to acquire assertion…must have
  pid", then "unchanged". The target was `com.apple.product-type.tv-app-extension`, linked with `-e _TVExtensionMain`.
  Now `com.apple.product-type.app-extension` (`-e _NSExtensionMain`); check.yml fails if tv-app-extension comes back.
- 3.5 confirmed on Sunny's TV (logos showed). 3.18: tall poster cards (`ShelfCard.swift`, 400×600 pt @2x JPEG) handed
  over as `data:image/jpeg;base64,…` URLs (no App Groups on a free account; files in the add-on's own folder aren't
  readable by HeadBoard per forums, untested). Falls back to the logo URL only if drawing fails. If cards show blank,
  data: URLs aren't accepted: next try a file in tmp, else back to logos.
- 3.24 (Sunny): favourite sports live → their games; else first sport in your order with a live game; else sport
  cards (`courtside://sport/<Sport raw>` → Home on that sport). The app shares favoriteSports / sportOrder /
  hiddenSports / hiddenLeagues through a Keychain item (`ShelfShare` in CourtsideTV, `ShelfPrefs` in the add-on) in
  access group `<prefix>ca.sunny9781.courtside.shared` (CourtsideTV.entitlements lists the app's own group first so
  the login stays where it was; `AppIdentifierPrefix` key in both Info.plists). The add-on's league list must match
  League.all ids. Keychain sharing on the free team is untested: if signing fails, drop the entitlements.

## 2.9 (2026-11-20, broken Mac 2.5)
- Mac 2.5 (mac-115) was published without Contents/MacOS/Courtside: a Changelog.swift typo failed the build, and
  `xcodebuild | tail` hid it (no pipefail), so `test -d` passed on the half-built app → "damaged or incomplete".
  mac.yml now has `set -o pipefail` and checks the program + `codesign --verify --deep`; AppUpdater refuses a
  download without its program or a valid signature. A Changelog-only fix doesn't republish the Mac app (paths-ignore):
  after fixing a broken Mac release, run `gh workflow run mac.yml --ref main`.

## 2.33 (2026-11-22, VPN on Android, proxy on Apple) — removed in 2.60
- Android: built-in WireGuard VPN (`Vpn.kt`, lib com.wireguard.android:tunnel GoBackend). The config gets
  `IncludedApplications = ca.sunny9781.courtside` (any app list in the file is replaced), so only Courtside uses it.
  Up in MainActivity.onStart, down in onStop (no background VPN). Prefs `vpnOn` / `vpnConfig` (Vpn reads the prefs
  itself, attached first thing in AppModel). Strict: while on, `Vpn.require()` in XtreamClient.get/guide and
  `Vpn.blocked` in startStream / watchAlongside stop provider traffic until the tunnel is up. TV: Settings › VPN
  shows the phone page (PhoneSetupServer `onVpn`, POST /vpn, textarea + .conf file picker). Phone: pick file / paste.
- Apple: Settings › Proxy (SOCKS5 / HTTPS / HTTP CONNECT, optional login) in `Shared/Proxy.swift`. Provider API +
  guide use `ProxyNet.session` (Network ProxyConfiguration, allowFailover false). Players can't use a proxy, so
  `ProxyRelay.shared.wrap(url)` (PlaybackController.open, AVEngine, Mac IINA/VLC) gives a 127.0.0.1 relay address
  (random code per launch); HLS playlists are rewritten through it. iPhone: AirPlay external playback off while a
  proxy is set (the Apple TV can't reach 127.0.0.1); Chromecast still fetches directly. ESPN/logos go direct.
- Unconfirmed on real devices: VPN permission dialog on Google TV / Shield, relay with VLC/KSPlayer/AVPlayer.

## What it is
Sports IPTV app for Xtream Codes providers. Repo `sunny9781/courtside` (public).
- **Apple** (Swift/SwiftUI): `Courtside/` (Mac), `CourtsideTV/` (Apple TV), `CourtsideiOS/` (iPhone/iPad), shared code in `Shared/`.
- **Android TV / Google TV** (Kotlin, Compose for TV, Media3): `android/app/src/main/java/ca/sunny9781/courtside/`.
  Runs on Android 7.1+ (minSdk 25) so older Fire TV Sticks (Fire OS 6) work; keep API 26+ calls behind SDK_INT checks.
- Scores from ESPN's public scoreboard; streams matched to games from channel names and the guide (`Matcher`).

## Rules
- Never log or share stream URLs (they contain the Xtream login). The user enters the login in the app only.
- Secrets live only in GitHub secrets (RELEASES_TOKEN, ANDROID_KEYSTORE, ANDROID_KEYSTORE_PASSWORD). Never commit a keystore.
- Commit messages end with the Co-Authored-By / Claude-Session lines.

## Release flow
1. Branch from main, change code, add an entry at the top of `Shared/Changelog.swift`:
   next version, Eastern date/time, title, each change tagged with apps (`mac`, `tv`, `ios`, `android`, or inline
   `[.tv, .android]`). Optional `titleApps:` after `changes: [...]` says which apps see the title (otherwise the title
   shows only where every change applies). `android/changelog.py` turns the Android entries into the app's What's new.
2. Apple build check: `gh workflow run check.yml -R sunny9781/courtside --ref <branch>` (all apps, ~7 min cold), or
   `-f apps=tv` / `mac` / `ios` when only that app's folder changed (Apple TV alone ~2 min with the package cache).
   Use all when Shared/ changed. Batch mid-work requests into the release in progress: one check per release.
   (gh only works once the repo is attached to the session.) (macOS runner; sometimes
   queues ~15 min and gets cancelled: just re-run).
3. Android build without publishing: `gh workflow run android.yml -R sunny9781/courtside --ref <branch> -f publish=false`.
4. Merge to main with `--no-ff` and push. Each app publishes from its own workflow; the Mac one skips pushes that only
   touch android/**, Apple TV files and the changelog. Main publishes the Mac app (latest.json) and the Android APK
   (release "android", Courtside.apk + android.json). Apple TV and iPhone: the user runs the
   "Update Apple TV and iPhone" shortcut.

## Layout (Android TV and Apple TV match)
- Top bar: connections pill, EPG refresh, version/update button (one press checks and installs). Apple TV has it too since
  2.24 (`TVRail` in CourtsideTVApp.swift, 108/400 pt; Home league side menu `TVLeagueList` + folded `TVSportList`,
  opened by a focusable strip at the sports' right edge; `nav.sportRequest` for Back from a league). Android since
  2.4: Android TV has no top bar but a rail down the left edge (`NavRail` in Screens.kt, 56 dp closed / 214 dp open,
  drawn after the video so it covers the corner player when open): Home / EPG / Settings icons, connections (3.28/3.32: no
  EPG time or "EPG…" on either TV rail, Sunny) + an update dot at the bottom; open = names, full status, version button. Left off a page's left edge opens
  it, Right goes to `model.leftPanel`, Back from a left panel focuses it ("tabs"). Pages start at the top (Column has
  start padding RAIL_WIDTH). EPG download status also at the right end of the now-playing bar.
- 2.36 (both TVs, Sunny): the rail never opens (no 400 pt / 214 dp width, no shade). Only the focused tab (and the
  version/update button at the bottom) pops out as a pill with its name, past the rail edge over the page
  (Android `wrapContentWidth(unbounded)`, Apple TV `fixedSize` inside a fixed `inner` frame). Moving through the tabs
  doesn't switch pages any more (no 250 ms settle): click, or Right/leaving the rail, opens the focused tab.
  2.38: the pop-out names are gone (Sunny: icons only; the wide pill made Down from Home jump into the sports).
  The update button is an icon too (download / hourglass / check / refresh); no version text on the rail.
  Game screen categories spaced out (Android TV 8 dp, Apple TV 14 pt, Mac 8 pt; "All" headings get more top room);
  phones keep their old spacing (Sunny). No "C" logo; the tabs are at the top of the rail (3.104; centred before) (Box/ZStack,
  status + version pinned to the bottom). Apple TV: no animation on the rail (it stuttered); game categories use
  defaultFocus .userInitiated + a redirect in onChange so coming back from the streams lands on the selected one.
- Android Home 2.20: Sunny kept the 2.7 league side menu (folding sports + `LeagueList`; chips were tried and dropped
  in the same request). Focusing a section's first card row scrolls its heading
  into view (`showHeading`). Rail Right/click emits focusMoves "side" (page focuses its selected left-menu item), with
  `model.leftPanel` as fallback. Left menus and the corner player have no start margin: they line up with the
  now-playing bar's divider. TV updates (2.20): background check only finds (`Updater.availableVersion`, phones still
  auto-download); rail button: Download update vX → Downloading → Install update vX. 3.13 (Sunny): TVs auto-download
  again, but only while nothing plays (`AppModel.quietForUpdate`: no stream, multiview or film; found while watching →
  waits, then downloads); ready = orange rail button with SystemUpdateAlt icon, one press → Android's installer.
- Player in the bottom-left corner; left panels (sports, EPG categories, game stream categories, settings sections)
  sit on top of it; a one-line now-playing bar runs along the very bottom; pages on the right scroll under the bar.
- Home: sports sidebar (groups: live scores / channel sports / nothing today) + score cards (1.95, both TVs; replaced
  the one-line game rows): status + 4K + stream count on top, then each team (logo, name, score). As many per row as
  fit (Apple TV `TVScoreCard.minWidth` 400 pt, Android `CARD_MIN_WIDTH` 200 dp); right on the last card of a row jumps
  to the EPG. Channel-only sports (pickleball) show channels grouped by category (`channelSportGroups` in Shared).
- Game screen: mini EPG, categories left ("All" first, with group headings), streams right; first non-4K stream autoplays.
- EPG (Apple TV, 1.81): timeline guide (option C mock-up): 2.5 h from the last half hour, cells coloured by sport
  (`TVGuide.sport` guesses from title, then channel name), orange now line, past part darker; the focused row opens to
  two lines (times, time left, title; tags under the channel). Android has it too since 1.93 (`Guide`/`GuideRow` in Epg.kt: channel 110 dp, rows 46 dp).
- EPG: no what's-playing panel (the bottom bar shows it); Done/Enter in Filter jumps to the first result.
- Settings sections (both TVs): Account, General, Hidden, Changelog.
- Apple TV (1.88/1.89): Home has no Live Now row (opens on the first sport; Android too since 1.93); score column
  66 pt (3-digit scores). EPG channel column 220 pt, names wrap (3 lines), tags always shown, rows 92 pt, no expanding.
  Edge shortcuts: right on a Home game → EPG, left on EPG categories → Home, left on game-screen categories → back
  (`tvEdgeJump`; Android `onEdgeKey`, 1.93). Full screen centre button: stream info panel (both TVs). Rows don't zoom on
  focus (Android TvButton default focusedScale 1f; tabs 1.04). Finished games open (Android Lite folds them).
- Corner player to full screen: click it; Android also hold Back, Apple TV hold Play/Pause (tvOS keeps hold-Back).
- Apple TV shell ignores all safe areas (own 20pt margin); the now-playing bar sits on the screen's bottom edge.
- EPG: favourites (hold select / heart) listed first; Hide via hold; Settings › Hidden lists hidden sports, leagues,
  categories, channels. Hidden sports/leagues are switched off (not fetched, not matched).
- Apple TV playback (1.87): VLCKit 3.6 for everything except 4K channels, which play with KSPlayer
  (kingslay/KSPlayer, pinned by revision 3df1658 = tag 5.6.2, product KSPlayerUI so FFmpegKit comes along; GPL build:
  KSPlayer itself is a closed binary framework, fine for this public repo; the paid LGPL build is the alternative).
  `CourtsideTV/HDRPlayer.swift` wraps KSPlayerLayer with KSMEPlayer only (no AVPlayer second try = no second
  connection), on the same TS URL VLC uses. `HDROptions.updateVideo` hands AVDisplayCriteria (HDR + fps) to
  PlaybackController.displayCriteria; TVPlayerView applies it in full screen only. No picture within 7 s (or an
  error before one): close it, wait 1 s, open the same URL on VLC; that URL then skips the HDR player for the session.
  Settings › Playback › "4K with the HDR player" (`hdrPlayerFor4K`, default on). `wantsHDRPlayer` in AppModel picks
  4K by name/category/measured quality. The 1.80 AVPlayer/HLS path is gone. KSPlayer logs are set to panic (URLs).
- Mac + iPhone (1.95): no Live Now (`startingSport`: favourite with something live, else any live), folds via
  `HomeFolds` (RedZone; no Later today since 2.2), EPG colours from `Shared/GuideColour.swift` (moved out of TVGuide), sound tags
  (iPhone AVPlayer: `AVEngine.soundLabel` from the audio format), EPG download status in the top bar / top of Home,
  Settings sections Account/Playback/General/Hidden/Changelog, Connection log (`Shared/ConnLog.swift`, shared by the
  Apple apps; Android has its own ConnLog.kt). iPhone: two cards per row; sideways on an EPG category =
  `IOSGuideTimeline`. Mac: finished games open by default; channel sports as `MacSportChannels`.
- Stalls (all apps, 2.5): the connection stays open through hiccups; FreezeWatch only reopens a picture that hasn't
  moved for 10 s (2.10; 60 s in 2.5) and never skips to another stream (`onRepeatedFreezing` no longer fires). A stream that had shown a
  picture and then errors/ends is reopened (same URL, every 3 s, up to 2 min, shown as buffering); one that never
  showed a picture fails as before. Switching streams only with the opt-in auto-switch setting.
- Android Lite mode (1.94) was removed in 3.39 (Sunny: "we can safely get rid of lite mode"): no Settings section, no
  `Perf`, no lite* flags (old prefs just sit unused). `settings.slowDevice` (TV, not NVIDIA) stays: multiview max 2
  tiles, 720p-first tile picks, multiview default off. Don't bring Lite back; make slow paths faster instead.
- Android streams open TS first (HLS fallback): HLS made the provider count extra connections while flipping.
- Android full screen always uses SurfaceView (no HDR switch; the TV's Match content setting decides HDR). The video
  renderer forces a fresh decoder on every surface change (handover garbled 4K on Chromecast).

- Apple guide (1.85): parsed guide saved as Caches/Courtside/guide.json (wanted channels, up to guide hours + refresh
  interval ahead); the raw guide.xml is deleted after parsing. `refresh()` loads it right after saved channels, while
  ESPN downloads (Android does the same via Cache.kt). tvOS can still purge Caches (no persistent storage there).

## NFL RedZone (2.41, all apps)
- Not a folder any more: while an NFL game is live, Home (Football / NFL) shows a RedZone event card first that opens
  the normal game screen. The game isn't in `games`: `model.redZoneGame` / `redZoneGame()` builds it (id
  `Game.redZoneID` / `REDZONE_ID` = "redzone", league NFL, live, "N channels") and `model.game(id)` finds it; every
  game screen and multiview looks games up with `game(id)`. Streams: Swift puts them in `matches["redzone"]` in
  `rematch()`; Android `streams()`/`mainStreams()` return `redZoneMatches()` for that id. StreamSections groups them.
- 2.42 (Sunny): on Home it's a slim full-width bar, not a score card (Android `RedZoneBar`, Apple TV `TVRedZoneBar`,
  inline bars on Mac / iPhone / Android phone).

## 2.43 (all apps)
- Hide a league from Home: TVs hold on the league list (Android `LeagueRow onHold`, Apple TV `TVLeagueList`
  contextMenu), Mac right-click chip, iPhone/Android phone hold chip. Apple apps share `hideLeague()` (GameOrdering).
- Home league sections share a row when they fit: `packRows` (Screens.kt and GameOrdering.swift) packs consecutive
  sections with fewer games than a row (phones/Mac: sections with finished games stay alone). iPad not packed.
  2.48 (Sunny): back to one league per row on both TVs and the Mac; only the phones still pack.
- Android `PhoneSetupPanel` is as wide as its title (300–520 dp).

## 2.45 Finished entry (all apps, Sunny)
- Finished games are out of the sport/league pages: a "Finished" item ends the league list (TVs) / chips (Mac,
  iPhone, Android phone), showing that sport's finished games under league headings. Android `HomeSelection.Finished`,
  Apple TV / iOS `.finished(Sport)` (TVNav.HomeSelection has `.sport` helper), Mac `selectedLeague = finishedLeagueID`.
  A one-league sport gets the league list / chips too when it has finished games (`hasLeagueList`, `hasChips`).
  The old Finished folds are gone (Android Lite "Finished games" option no longer does anything).

## 2.46 Apple TV EPG groups
- Opening/leaving a group swapped the category rows but the ScrollView kept its offset (blank list after Sports › NBA).
  TVLiveView `categoryList` now has a ScrollViewReader: on `nav.guidePath` change it scrolls to "catTop" and focuses
  the first row (or the group you backed out of). Rows carry `.id`. Android already refocuses (`pathMoves`); iPhone
  pushes a screen per group and the Mac expands in place, so they never had it.

## 2.47 Android exit reasons
- 2.99: SIGNALED status 9 while not on screen is skipped too (Shield's lmkd reports background kills that way, not as
  LOW_MEMORY); an old one in crash-last.txt is deleted. `onTrimMemory` (UI_HIDDEN+, off screen) clears Coil's memory
  cache and `AppModel.trimGuide()` (programmes ended 3 h+ ago, each channel keeps its last). Apple apps have no crash report.
- 3.0: EXCESSIVE_RESOURCE_USAGE off screen skipped too. Exit reasons need Android 11+, so older devices (Fire OS 6/7,
  Android 7-10) never listed background closes. Same code in both flavors (src/main), so TipoffTV is covered.
- MainActivity also writes crash.txt from `ApplicationExitInfo` (Android 11+, newest unseen, pref `lastExitSeen`;
  first run only sets the baseline) for LOW_MEMORY / ANR (with trace) / CRASH_NATIVE / SIGNALED / EXCESSIVE_RESOURCE,
  with pss/rss MB. Sunny's Chromecast choppiness → crash (2026-11-24, Lite off) left no Java crash: one of these.
  Lite switch and "Player in the corner" now stop the stream before flipping the flags.
- Game screen `ChannelRow(showNext = false)`: tags in a fixed `TAGS_WIDTH` (176 dp, right-aligned) and the 0.42/0.58
  columns kept even with nothing on, so names and progress bars line up (Sunny, Chromecast). Apple TV `TVChannelRow`
  tags in a 330 pt slot on the game screen; Mac stream rows' what's-on column fixed at 300 pt (bar 260).

## 2.49 Fixed update times (all apps, Sunny) — guide part replaced by 3.63
- Channels + guide download when the last download is older than the latest slot of 3/9/15/21 h local
  (`AppModel.lastUpdateSlot` Swift static / Kotlin private), checked by the minute timer; the guide also when it's about
  to run out. Settings' refresh-hours choice is gone (pref still stored, unused).
- No more waiting for streams: refreshIfDue/checkChannels/refresh/loadGuide download while a stream plays, and a
  starting stream no longer pauses a guide download (Swift `streamsChanged`, Android `waitForNoStream`/`pauseDownloads`
  are no-ops). `refreshWaiting` is never set, so the "after this stream" labels never show. Sunny accepted the risk
  for one-connection providers that count API downloads as a connection.

## 2.66 Canadian 4K schedules
- BroadcastSources (both platforms) reads TSN's 4K schedule page (tsn.ca/other-sports/article/tsn-4k-broadcast-
  schedule/, an HTML table League | Date "Sunday, November 29, 2026" | Time | Visitor city | Home city | Notes),
  cached 12 h as tsn-4k.html, and adds Broadcast "TSN 4K" (confirmed) to matching games (same ET date + cities).
- Sportsnet publishes no 4K schedule: rule = Raptors home games not on TSN's list → "Sportsnet 4K" (both if TSN's
  page couldn't be read), every Blue Jays home game → "Sportsnet 4K".
- Matcher: a broadcaster named "… 4K" hits that network's 4K/UHD channels only (`is4KBroadcaster`), is applied
  before plain networks, and its channels (`fourKFeed`) skip the 4K demotion and guideAllows (score 2). Replaces
  the 2.63 hard-coded Raptors rule.
- EPG wraps (TVs): Android LazyListState + onPreviewKeyEvent on the channel list; Apple TV onMoveCommand +
  ScrollViewReader in TVGuideChannels.

## 2.67 Quiet full screen (all apps, Sunny)
- `behindFullScreen` = nowPlaying != nil && not multiview (Android `model.multiview`, Apple `Multiview.shared.active`).
  Then the minute loops skip score downloads and the connection count (`missedWhileFull`); leaving full screen
  catches up at once (Android snapshotFlow in `watchFullScreen`, Apple `fullScreenChanged` from nowPlaying didSet;
  Apple scores moved into `updateScores()`). The channel/EPG set-time downloads still run.
- Guide clocks pause behind the player: Android EPG/phone timeline LaunchedEffect keyed on behindFullScreen;
  Apple TimelineViews use `QuietSchedule(paused:)` (Shared/QuietSchedule.swift).

## Android phone app (2.0, 2026-11-20)
- Same APK as the TVs. `Device.tv` (Device.kt: UI mode television, leanback, Fire TV, or no touchscreen) picks the
  layout in `CourtsideApp`: TVs keep `Shell`, phones/tablets get `PhoneApp` (Phone.kt, PhoneHome.kt, PhoneEpg.kt,
  PhoneSettings.kt), modelled on the iPhone app. Lite mode defaults are off on phones (`slowDevice` needs a TV).
- Phone: edge to edge, any orientation (TVs set landscape in code; the manifest no longer forces it), pinned player
  above the tabs (same single SurfaceView placed at `cornerBounds`, overlay for controls), bottom tabs, chips at the
  bottom starting from the right (`TrailingRow`). Sideways on a game = full screen (back upright closes it);
  sideways on an EPG category = timeline (reuses `GuideRow`). Picture in picture: auto-enter on Android 12+,
  onUserLeaveHint on 8-11, PiP button in full screen; closing PiP or locking the phone stops the stream (onStop).
- Tablets (2.25, `isTablet()` = smallestScreenWidthDp >= 600, like iPad's regular size class): `TabletHome`
  (sports sidebar, `PinnedSlot` at the top of the right column, league chips on top, cards per row = width / 210 dp);
  EPG and Settings keep the phone layout with `PinnedSlot` above them. No sideways-to-full-screen on tablets.
  EPG rows: orange outline for what's playing (no speaker icon). Home: "Updated 9:41 AM" top right, tap = refresh.
- Chromecast on the phone app (2.17, Cast.kt): play-services-cast-framework + the Default Media Receiver, own Compose
  picker (MediaRouter routes; no MediaRouteButton, which needs AppCompat/FragmentActivity). `AppModel.startStream`
  loads the HLS URL on the Chromecast instead of Playback while connected; `castChanged` moves the current stream
  there or back. `streamOpen` counts `Cast.hasMedia`, so downloads wait while the TV plays. Leaving the app keeps
  casting (onStop). Volume keys → TV volume. Crash guard like iOS (prefs "cast": starting/disabled). Unconfirmed:
  the provider's HLS may lack CORS headers, which the web receiver needs; then casting fails ("couldn't play").
  No AirPlay on Android. material3 added for Switch,
  pull to refresh, spinner, dialog.

## EPG speed (2.29)
- Apple TV: the guide is its own `TVGuideChannels` view (Equatable on title, channel ids, playing id), shown with
  `.equatable()`, so focus moves in the category list don't redraw it; `guideChannels` is cached in TVLiveView and
  rebuilt only when `channelsKey` changes (category, `model.channelsVersion` which bumps on every `channelsByCategory`
  change, favourites, grouping). Selected category is @State, saved to `Prefs.guideCategory` on leave/background.
  Search still uses the old in-view `channelList`. Game screen categories wait 250 ms like the EPG.
- Android (Epg.kt): per-category count map and favourites list cached per channel/favourites change, programmes per
  row cached per window start + guide, selected category in memory until you leave the EPG.

## Working preferences (Sunny)
- Auto-merge (2026-11-21): once the build check passes, merge to main and release without asking, in every Courtside chat.
- Small changes (a number, text, a changelog line) merge straight away without check.yml; the Mac release build
  refuses to publish a broken build (2.9). Anything that changes behaviour or Apple TV/iPhone code still gets check.yml
  first. Always re-check Changelog.swift after resolving a merge conflict in it (2.10 broke the Mac build that way).
- Report how long each request took.
- Always tell Sunny when a release is actually published (after the main runs finish), not just merged.
- To save credits: build and settle features on Android first, then port to Apple TV/Mac/iPhone in one batch.
  Batch requests into one release. Use quick mock-ups before coding big layout changes. Start fresh sessions
  instead of one very long one.
- Speed (agreed 2026-11-21, after a 75-minute Apple batch): for big batches across apps, work on the apps in
  parallel (one helper agent per app: Apple TV, Mac, iPhone, Android), then merge their changes into one release.
- Compiling: when the request comes from Sunny's Mac (the Claude desktop app, with the device tools present),
  compile the Apple apps there with xcodebuild in ~/projects/courtside (ask for that folder with
  device_request_folder_access the first time), instead of the GitHub check.yml. When it comes from another device
  (iPhone etc.), use check.yml as before. Release builds stay on GitHub either way.
  Use `scripts/compile-check.sh mac|tv|ios` (simulator/Mac only, no signing, one app at a time, cleans up after);
  run one quick check before any full build (2026-12-17).

## Open items
- Native debug symbols: added in 2.75 (`ndk { debugSymbolLevel = "SYMBOL_TABLE" }`). Still to confirm the Play upload
  of build 278+ no longer warns; if it does, the libraries' .so files arrive stripped and there's nothing to add.
- Choppy 59.94 sports on Chromecast with Google TV / Sony Google TV: fixed in 2.78. Cause: TS FLAG_DETECT_ACCESS_UNITS
  (~3000 dropped frames in 10 s on c2.amlogic.avc.decoder; Shield/Apple TV fine). Now off at first; a stream with no
  picture after 5 s reopens with it on. Watch for channels that start slower (the 5 s retry). Full screen's
  centre-button panel shows decoder, dropped frames, buffer, screen Hz, sound decoder and sound gaps (2.75/2.76).
- Frame rates show as whole numbers everywhere (2.79, Sunny).
- Playback stats on screen (2.83, all apps; Settings › Playback, `statsOverlay`, default off): `LiveStats` (Shared/LiveStats.swift,
  android LiveStats.kt, same maths) shows incoming Mb/s (2 s, 1-min average/lowest), buffer, stalls in 5 min, dropped
  frames in 10 s. Sources: Android a TransferListener on the main player's own http factory (`countedHttp`; multiview
  tile not counted) + totalBufferedDuration; Apple VLC `numberOfReadBytesOnInput` (32-bit, wraps; `LiveCounter`) +
  `numberOfLostPictures`, no buffer; HDR player KSPlayer `dynamicInfo.bytesRead`/`droppedVideoFrameCount` +
  playableTime − currentPlaybackTime; iPhone AVPlayer access log + loadedTimeRanges. Asked for to tell ISP throttling
  (Sunny's 4K feed buffers, fine for a friend on another ISP) from other causes.
  2.85 (Sunny): the box shows only with the centre-button info (TVs; Mac details panel; iPhone/Android phone
  controls). Stalls also count a picture frozen >1.2 s while the player says playing (HDR player did that).
- 1.87 Apple TV HDR player (KSPlayer): HDR badge confirmed on the TV in full screen. Still to confirm: 1/2 connections,
  4K <-> normal switching, fps/sound tags. First build after 1.87 downloads KSPlayer + FFmpegKit git history (~2.5 GB,
  one time; later builds reuse the shared build-packages/ folder).
- 1.83 Apple TV EPG: rows 124/176 pt, wrapped titles, sport colour also from today's team names and the channel's
  category. Builds (check.yml passed); look on the TV not yet confirmed. Note: gh only works once the repo is attached
  to the session (add_repo, push).
- iPhone Home "Live Now" blue bar: unexplained; ask for a screenshot if it's still there.
- Chromecast crashes: Android now saves crash details (shown once on next start, and in Settings › General).
- Apple TV hasn't got a Lite mode (not needed so far).

## 2.3 (2026-11-20, Mac Home width + local Mac builds)
- Home cards: `GridItem(.adaptive(minimum: cardWidth × 0.86))` with no maximum, so cards stretch and an extra one fits.
- `LeagueSummary` (logo 24 + name + "2 live · 9 coming up"): at the right end of the chip row when one league is on
  screen (DashboardView `leagueChips`), otherwise a compact heading per league (SportView `showHeading`).
- Local Mac build: `shortcuts/Update Mac app.command` → `scripts/mac-install.sh` (xcodebuild Release arm64 into
  build-mac, reuses the shared build-packages/ folder, build number = newest mac-N release so GitHub releases still update it,
  replaces the installed copy and opens it, prints the time). Kept, but NOT the normal flow: Sunny doesn't want to
  double-click for Mac builds (2026-11-20). Keep the GitHub check + GitHub Mac release; don't merge Mac changes with
  `[skip ci]` expecting a local build (2.3 was, then published with `gh workflow run mac.yml --ref main`).

## 2.1 (2026-11-20, Mac EPG)
- `guideReading` (Shared): after the guide download, while the file is parsed: "Reading EPG…" (Mac/TV/iPhone); a stream
  starting then no longer cancels it. Mac EPG banner hidden while downloading (the top bar shows it).
- Mac EPG channel column: `ChannelCell` number 44 pt (one line), logo 52, name on up to 2 lines, `MacScrollingText` when
  it needs more (hovered/selected); column = longest/2 clamped 110–180 + fixed, min 290. Category panel 0x0B0E12 + edge line.
- Mac Home: the sections VStack is full width/leading (all-folded leagues used to centre).

## 1.98 (2026-11-20, Mac follows the TVs)
- Home sports list: TV groups with a line between (scores | channel sports | nothing today, `orderedSports`), badge = live
  count only, "Channels" detail, right-click Favourite/Hide. League chips in `Sport.leagues` order with live badge.
- Score cards: stream count (or "None" in red). Game screen: categories left (All, sections, Foreign, Local and likely),
  `GameStreamLine` rows (logo, name, now + progress, tags); lineup = current category; old StreamRow/FlowLayout unused.
- Full screen: click / I = stream information panel (1.99: no info button). 1.99: Home folds (Finished; Later today gone in 2.2)
  sit above their own cards. Mini player: now times + progress, next.
- EPG: right-click Hide on categories and channels. The Mac mini player stays at the top (not the TVs' corner).

## 1.96 (2026-11-20)
- Android navigation like Apple TV's: Back = page → left panel (selected item) → current tab → Home tab → exit
  (`model.sideFocused`, `model.focusMoves` "side"/"tabs"); Settings section kept in `model.settingsSection`. No edge
  shortcuts any more (left on a left panel, right on the last card: nothing). Apple TV already worked this way (TVNav zone).
- League chips: fixed order (All, then `Sport.leagues` order = popularity); Sunny chose this over favourite leagues.
- Matcher (both): a match confirmed by channel name or guide is never `local`; event sports list every 4K match under 4K.
- autoSwitch default off everywhere, turned off once for existing installs (`autoSwitchOff196`).
- Apple logos: `LogoCache` in Palette.swift (NSCache + 30 MB URLCache, one download per URL); Mac channel icons use it.
- Scores poll every minute only while a game is live or starts within 15 min, else every 5 min; Android skips polling
  while the app isn't on screen (`onScreen`, `cameBack()`).
- Lite mode options are named positively (Logos, Live scores, Player in the corner...); stored flags unchanged.
- Stopping a stream on Android: Play/Pause on the remote stops the corner player; in Lite (no corner) Back from full
  screen stops it.

## 2.2 (2026-11-20)
- "Later today · N" fold on Home is now an Android Lite mode option only (Settings › Lite mode › Later games,
  `liteFoldLater`, `Perf.foldLater` = slowDevice && liteFoldLater). Shield, Android phones, Apple TV, Mac and iPhone
  show later games as ordinary cards after the ones coming up soon (`HomeFolds.isLater` removed).

## 2.4 (2026-11-20)
- Recent streams in full screen (all apps): `watched` in both AppModels (most recent first, max 8; a stream counts
  after 5 s on it, so flipping past doesn't add it; `recentStreams(besides/item, limit)` leaves out the current one).
  Apple: tracked from nowPlaying/pinned didSet, checked on the next main-actor turn (closePlayer sets two values).
  Android: `noteWatching` in pin()/play().
  TVs: centre shows the stream information + a strip of up to 5 cards above the info bar; left/right picks (orange
  outline), centre plays it, Back hides (Android `BackHandler(enabled = showDetails)`, Apple TV onExitCommand).
  Mac: click / I shows it, cards clickable, Left/Right + Return. Phones (iPhone, Android): shown with the controls on
  tap, as many cards as fit (up to 4), tap plays. Android shared card: `RecentCard` in Screens.kt.
- EPG refresh shows "Refreshing EPG…" only (no % or bar) everywhere; Apple keeps "Reading EPG…" after the download.
  The % sat at 100%: the file arrives in a burst and the reading/sorting/saving after it isn't measured.

## 2.6 (2026-11-20, set up from your phone, Android TV)
- TV sign-in screen (and Edit account) has a right-hand panel: QR code + address + 4-digit PIN (`PhoneSetup.kt`).
  While it's on screen, `PhoneSetupServer` (plain ServerSocket, port 8642 or any free one) serves a sign-in page on
  the home network; POST /login checks the PIN (5 wrong = new PIN), then runs signIn/updateAccount on the main thread
  and answers with the result. Details never logged (ConnLog only says "details received"). QR via zxing core.
- Not on the Android phone layout. Apple TV/Mac/iPhone not ported yet (Apple TV would use NWListener).

## 2.8 (2026-11-20)
- Android full screen: no stream information panel (StreamDetails removed); the centre button only shows the recent
  strip. Recent strip (all apps): a bin at the left clears it (`clearWatched()`); on the TVs it's index -1 (left from
  the first card). Cards and bin at black 0.18 (picked 0.35), border white 0.08 (picked: orange).

## 2.14 (2026-11-20)
- Game screen: `StreamSections.byQuality` sorts every section (and foreign groups, local and likely) by
  `qualityRank(m, measured)` (measured label 4K/1080p/720p/SD, else the name's `qualityRank`; unknown = 2 like HD),
  then measured fps, then the matcher's order. Callers pass `measuredQuality` / `measuredFrameRate`. Android builds it
  inside `remember(all, league)`, so rows don't move while you're on the screen; the Apple views recompute live.
- 2.15: ties on resolution and rounded fps go to HDR (`measuredHDR`/`measuredHdr`, any label), then `soundRank`
  (Atmos 4, Dolby+ 3, 5.1/Dolby 2, Stereo 1, unknown 0), then the matcher's order.

## 2.16 (2026-11-20)
- Reconnect in full screen (all apps): first tile of the recent strip (strip now shows even with no recents). TVs:
  strip index -2 = Reconnect, -1 = bin (only with recents), 0… = recents; opens on the first recent, else Reconnect.
  Android `Playback.reconnect()` (stop, clear, 600 ms, open same URL; ConnLog "Reconnect pressed"). Apple views:
  `controller.stop()` / `playback.stop()`, 600 ms, `start()`. Apple TV strip shows 4 recents (room for 2 icons).
- A stream "looping the last ~15 s": likely the provider's restream server replaying its buffer each time the app
  reconnects to a stalled source (auto-reconnect after a drop since 2.5). If it recurs, the Connection log should
  show repeated "Stream dropped: opening … again". Possible follow-up: stop auto-reconnecting after a few quick drops.

## 2.17 (2026-11-21)
- "No sound" (`StreamSections.noSound` / `Playback.NO_SOUND`) becomes the sound label when a stream has shown a
  picture for 8 s with no sound label: Android `Playback.poll` (firstFrame, PLAYING, 8 s after open), VLC
  `playingPolls == 16` (asks VLC for the sound every 2 s until then), KSPlayer the same, iPhone AVPlayer
  `playingSince` + 8 s. A real label replaces it later. Recorded in measuredAudio like any sound, so it shows as a tag
  everywhere tags show. `byQuality` puts "No sound" streams last in each section, before any other key.
  Can't spot a sound track that's present but silent (no level metering).

## 2.19 (2026-11-21, stream reliability dots, Android only)
- `StreamStats.kt`: per stream ID (never the URL) running averages (weight 0.3) of rebuffer ratio, events/hour
  (buffers + freezes + drops), startup ms, fail rate; last 15 sessions; files/stream-stats.json; dropped after 60 days.
  Hooks in Playback.kt: begin (play), firstPicture, tick (poll, 500 ms), froze (FreezeWatch restart), dropped
  (reconnectAfterDrop), end (stop / next play). Sessions under 10 s watched (or failed under 8 s) are ignored.
- `ReliabilityDot` (Components.kt; `bare` = dot only) in `ChannelRow` (TV game screen + list EPG), `GuideRow`, `PhoneChannelRow`, phone `StreamRow` (2.26; TV `StreamCell` is unused). Apple TV (2.21 stats + game screen; 2.28 EPG): `ReliabilityDot(bare: true)` in `TVChannelRow` (EPG list) and `TVGuideRow` tile: shows after 5 min
  watched; red at rebuffer >5% / >20 events/h / fail >40% (or 2+ opens failing >50%), amber at >1% / >6 /h / >15% /
  startup >8 s. `StreamStats.reset()` exists but no Settings button yet. Not on Apple apps yet.


## 2.21 (2026-11-21, Apple catch-up)
- Reliability dots on Apple: `Shared/StreamStats.swift` (same maths as Android's StreamStats.kt; summaries only, in
  UserDefaults key "streamStats", since tvOS has no lasting files). Hooks: PlaybackController + iPhone AVEngine
  play() → begin (after the same-URL guard), stop() → end, timer tick (picture/playing/buffering), reconnect after a
  drop → dropped, FreezeWatch restart → froze. `Shared/ReliabilityDot.swift` on Apple TV `TVChannelRow` (game screen
  / channel sports, !showNext), Mac `GameStreamLine`, iPhone `IOSStreamRow`.
- Phone sign-in on Apple TV + Mac: `Shared/PhoneSetup.swift` (`PhoneSetupServer` on NWListener port 8642 or any,
  same pages/PIN rules as Android; `PhoneSetupPanel` beside TVLoginView / LoginView, also Edit account).
  NSLocalNetworkUsageDescription added to Info.plist and CourtsideTV-Info.plist. Not on iPhone (phone apps skipped).
- HDR tag on iPhone: AVEngine `dynamicRange` from the video format (PQ → HDR10, HLG, dvh1/dva1/dvav → Dolby
  Vision), recorded via recordHDR; shown on game-screen rows and in the players. Mac: shows measuredHDR on rows but
  VLCKit 3 gives no transfer info, so the Mac can't detect HDR itself.
- EPG playing = orange outline (channel tile + show on now; no speaker): Apple TV `TVGuideRow`, Mac `ChannelCell` /
  `ProgrammeBlock` (selected = previewing), iPhone `IOSChannelRow` and `IOSGuideTimeline`.
- Apple TV: `TVScrollingText` and Mac `MacScrollingText` scroll once. Game-screen rows wrap to 2 lines (Apple TV
  `TVChannelRow` when !showNext, Mac `GameStreamLine`). Apple TV EPG ends above the now-playing bar (padding, not
  contentMargins); `TVGuide.channelWidth` 330 (was 220), logo 56, name 22 pt.
- Home while loading (all Apple): `autoSport` + `openedAt`; for 30 s, while the selection is still the one Home
  picked, it follows the top sport (TV `followTopSport` on games.count, Mac/iPhone `pickStartingSport`).

## 2.22 (2026-11-21, performance)
- Guide lookups: `overlapping(from, to)` / `on(at)` / `firstStartingAtOrAfter` (Models.kt, Models.swift) binary-search a
  channel's sorted programmes; use them instead of `filter`/`firstOrNull` scans. Assumes a channel's programmes don't
  overlap each other (true for XMLTV guides in practice).
- `Programme.words`: title tokens worked out once (Kotlin lazy; Swift stored, not encoded in guide.json).
- matchAll: only programmes inside the games' combined window; broadcasters via a word -> channels index;
  timing line "Matched streams to N games in X ms" in the Connection log at most every 10 min.
- Android: `NonWord` regex compiled once (Models.kt); don't write `Regex(...)` inside functions. `Channel.lowerName` for the EPG filter.

## 2.23 (2026-11-21, smarter refreshes, Android only so far)
- Channel list checked hourly (`channelsEvery`) while the app is on screen and nothing plays (`refreshIfDue`, run from
  the minute loop and `cameBack`); unchanged list = nothing rebuilt; changed list = `rematch(timed = true)` straight away.
- Guide due (`guideDue`): empty, older than Settings › Updates (`refreshHours`, file time via `Cache.guideSavedAt`), or
  within 1 h of `guideEnd` (median of channels' last programme end). Guide kept to refreshHours (min 3) + 3 h ahead.
- Failed auto downloads retry after 15 min (`lastAutoRefresh`). The scores loop starts once (refresh no longer restarts it).
- Timing line: "Matched streams to N games in X ms" after each channel/guide download.
- Apple apps since 2.44 (`refreshIfDue` in Shared/AppModel.swift, from the minute loop and didBecomeActive;
  `checkChannels`, `guideDue`, `guideEnd`, `lastAutoRefresh`; `rematch(timed:)` logs the timing; Matcher no longer does).

## 2.44 (2026-11-23, Mac multiview, Apple catch-up)
- Multiview logic moved to `Shared/Multiview.swift` (class `Multiview`; `typealias TVMultiview = Multiview` keeps the
  Apple TV code). `resume()` on leaving: Apple TV goes full screen, the Mac goes back to the mini player.
- Mac: `MacMultiview.swift` (over the whole window from ShellView, zIndex 2). Click tile = `select`, right-click =
  streams / Pick another game / Remove tile, Esc or Done = leave, 1/2 keys. `MacWatchAlongsideButton` in right-click
  menus of `GameStreamLine`, `LiveGameCard` and EPG `ChannelCell`. PinnedPlayerBar treats `multiview.active` like
  hidden (the video can only be in one place); tiles record quality/fps/sound. Settings › Playback › Multiview.
- Mac + iPhone: reliability dots in the EPG (Mac on the logo's corner, iPhone list + timeline); game screens don't
  autoplay while another stream plays (TVs' 2.37).

## 2.30 (2026-11-21, multiview, both TVs)
- Two tiles max (Sunny's plan has 2 connections). "Watch alongside" on hold menus of game-screen streams (that stream)
  and Home score cards (auto-pick), only while a stream plays; refreshes the account and needs max >= 2, one free.
- Tile 1 = the main player (no reopen). Tile 2: Android `TilePlayer` (Multiview.kt, own ExoPlayer, TS only);
  Apple TV a second `PlaybackController(measuresStats: false)`, VLC only (`TVMultiview.swift`). Own FreezeWatch and
  reconnect per tile. Mute = volume 0 (risk: Dolby passthrough on Android may ignore it).
- Select = sound to that tile (+ make big unless Settings › Playback "Select in multiview" = move sound only). Hold =
  left panel (streams, another game, remove). Back = sound tile continues alone (tile 2 is reopened on the main player).
- Auto-pick: no 4K, reliability, FHD > HD > SD, favourites, English; session memory of manual swaps; one fallback if
  an auto-pick shows no picture in 7 s. Tile 2 records no reliability stats yet.
- Works on the Shield. 2.34: Chromecast struggled with two tiles; on `slowDevice` the auto-pick ranks 720p > SD > 1080p
  and a 1080p tile 1 moves to a 720p stream of its game (closed first). Lite devices keep multiview off by default.

## EPG scrubbing (2.93)
- TVs: Right on a guide row = +30 min (`shift`, half hours), Left = back while shifted (at 0 Left leaves as before),
  Back = now. Max shift: window end reaches the last programme of the shown channels (`Guide.latestStart`, Android).
  Apple TV: `@State shift` inside TVGuideChannels (still `.equatable()`); `TVNav.guideScrubbed` disables the rail,
  pinned strip and categories so Left reaches `onMoveCommand`; Back posts `.tvGuideNow`.
- Focused row lights the programme on at max(now, window start); "in 2h 10m" when it's later.
- Phones (iPhone `IOSGuideTimeline`, Android `PhoneTimeline`) and Mac (`GuideView`: drag, trackpad sideways,
  shift+wheel via `ScrubWheel`): continuous. Rows lay out base half hour .. +3.5 h once and only translate
  (graphicsLayer / .offset) until the scrub crosses a half hour. Now button returns. Header shows the day if not today.

## 3.104 TV rail tabs at the top (Sunny 2026-12-16)
- Android `NavRail` and Apple TV `TVRail`: the tabs sit at the top of the rail (was vertically centred since 2.36); status + version stay at the bottom. Only the TVs have a rail (Mac/iPhone/iPad don't). Not device-tested.

## 3.105 Raptors 4K accuracy (Sunny 2026-12-16)
- Data we have: TSN's published 4K list (tsn.ca), NBA/ESPN broadcaster lists, the channel guide. Not available: a Sportsnet 4K schedule (Sportsnet only confirms days ahead), so "Sportsnet 4K" stays an inference.
- Sportsnet 4K is assumed for a Raptors home game only when it's not on TSN's 4K list AND the NBA/ESPN lists don't name TSN without Sportsnet (`sportsnet4K(known:)`).
- `Matcher`: the 3.48 Raptors-network promotion only applies to a network in the game's confirmed 4K set (`confirmed4K`); a confirmed 4K channel is dropped when its guide at game time (now if live) shows another sport or a different matchup (`guideShowsDifferentGame`). Silence/generic titles keep it. Same in Matcher.kt. Not device-tested.

## 3.121 Raptors 4K: HD version's guide (Sunny 2026-12-18)
- Live check (Warriors at Raptors): the provider's "4K: Sportsnet", "4K: Sportsnet ONE", "4K: TSN East/West" have NO epg id. Their HD versions do: Sportsnet ONE had the Raptors; there's no plain "Sportsnet", only Ontario/East/West/Pacific (NHL that night). ESPN listed only Prime Video; TSN's 4K list didn't have the game.
- `FourKTwin` (Shared/FourKTwin.swift + FourKTwin.kt): name key without quality tags/leading country tag, "one" = "1"; exact key match, else key + region word. `Matcher.matchAll`: a guide-less 4K channel whose HD version is named/in the guide for the game is added (score 2, top 4K); one whose HD versions all show a different game/sport now (`guideShowsDifferentGame`) is dropped; once one 4K channel of a network (first name word) is confirmed that way, the network's other unconfirmed 4K channels are dropped.
- Not handled: "4K: TSN East/West" have no name match (HD TSNs are numbered 1-5); "Event Only" 4K channels never match an HD version on purpose. scripts/fourk-twin/make_expected.py regenerates expected.txt from the Kotlin (needs kotlinc). Not device-tested.

## 3.108 Sports lines up with the TV rail (Sunny 2026-12-16)
- Rail icon 1 spans 20-92pt (Apple TV, 72 tall) / margin..+40dp (Android). Apple TV: day chips (58 tall) get +7 top padding so their middle matches; the sport list already started at 20. Android: sport list top padding 8 to 3dp so its 34dp first row is centred on the 40dp icon (chips already were). Not device-tested.

## 3.138 Quality badges on film/show pages (Android)
`VodDetails.badges` (Vod.kt `streamBadges`) reads `info.video` / `info.audio` / `info.bitrate` from get_vod_info (and the first episode's `info` for shows) and `VodDetail` (VodScreens.kt) draws them with `Badge` under the genre line. Only what the server sends; empty when it sends nothing (many providers do). The player's own chips (3.6, `mediaInfo`) still show what is really playing. Apple apps not done yet. Not device-tested.

## 3.139 Android TV home screen row (Sunny 2026-12-19)
- `HomeChannel.kt` (Android): androidx.tvprovider preview channel "Live games" on Android TV / Google TV (not phones). Same
  picking rules as the Apple TV Top Shelf (3.51): favourite sports' games first (live then upcoming, max 10), then each other
  sport with live games (max 6 each, 4 sports in all), two-team leagues only, hidden sports/leagues out; nothing live: one card
  per sport. One flat row (Android has no sections). Card = home team logo (ESPN combiner, 400 px), else league logo, else banner.
- Hide scores: scores are already dropped by `ScoreGate` as ESPN is read (the background worker sets `ScoreGate.hidden` first).
  ESPN blocked: `Espn.scheduleDetailed` falls back to NBA/NHL/MLB official lists; a league that failed outright shows nothing.
- Tapping a card: `courtside://game/<id>` or `courtside://sport/<SPORT>` -> `MainActivity.openLink` -> `AppModel.openLink`
  (opens the game screen; Premium GAME_FEEDS gate still applies). MainActivity is now `singleTask` so a card reuses the running app.
- Refresh: after each score download in the app (at most every 2 min, only if the cards changed) and `HomeChannelWorker`
  every 30 min while closed. A brand-new row makes the TV ask once to show it (`requestChannelBrowsable`, app only, never background).
- No WatchNext entry (that row is for things partway watched). Not device-tested: launchers differ (Google TV vs Android TV).

## 3.141 Android TV side menu icons back to the centre (Sunny 2026-12-19)
- Undoes 3.104 (icons at the top): the rail's tab column in Screens.kt is `align(Alignment.CenterStart)` again. Connections/Version stay at the bottom.
- 3.141 also: Install update shows `Updater.opening` (spinner + "Opening installer…", reset when the app leaves the front, on a message, or after 20 s; Play flavor has a stub). Live TV top row is "Favourite channels"; `CategoryRow` puts the favourite heart first and takes `switchOn` (TvSwitch) for Group Categories. Settings `Action` rows bring themselves into view with 80dp of context around them when focused (guess at Sunny's "selector scrolls the toggles"; emulator pictures 11-settings-* in tv-focus.yml show it). Android only; Apple not mirrored.

## 3.145–3.150 recap for the docs (2026-12-22)
- 3.145 Premium ON in the Play build (3-day trials; prices $1/mo, $6/yr, $12 lifetime). 3.146 Apple AppModel is @Observable.
- 3.146+ Courtside updates come from a hidden tipofftv.ca folder; 3.150 moved the website into `website/` (Cloudflare Workers,
  root `website`) and the Android build writes the APK there, so no site token. Bracketed skip-ci in a commit message makes
  Cloudflare skip the deploy: never write it. Repo stays public until Google Play puts TipoffTV live in production (Sunny 2026-12-22), then private.
- 3.149 Fire OS 6 launch crash fixed (java.time). 3.150 TV edge-to-edge removed (Chromecast flicker; don't re-add).
- Guide (3.151): progress bars and grey shading are gone; a single thin now line marks the time (all apps).
- 3.152 (all apps, from Gemini's 3.148 audit, Sunny 2026-12-21; not device-tested): `Premium.loadSaved` runs before the model is
  made; Billing's Play callbacks land on the main thread, Restore always says how it went. Android backup is off
  (`allowBackup`, `res/xml/no_backup.xml`), so a reinstall asks for the login again. Phones only: live audio takes audio
  focus. `VodPlayerController.release()` closes a paused film's connection in the background (Play reopens it at the same
  spot). `VodStore`/`Vod.kt` progress keys are `m:` / `s:` / `e:`; category keys are `MOVIE:` / `SERIES:`; don't mix them.
  Left on purpose: Apple reads big movie lists whole into memory (needs a streaming reader), Top Shelf keeps the same card
  for 1x and 2x (which one tvOS asks for is untested), Regex/redraw polish.

## 3.153 / 3.154 Guide judged over the whole game (Sunny 2026-12-22)
- Knicks at Cavaliers: Sky Sports Main Event 4K channels stayed because an earlier guide entry (Knicks 6:30-8:00) made them
  "in the guide", while the NFL filled the game's time. 3.153: `inGuide` drops channels whose guide shows a different game/sport.
- 3.154: `GameKey.winStart/winEnd` = start .. start + the sport's usual length. `guideMostlyDifferent` (Matcher.swift /
  Matcher.kt) says a channel is wrong when programmes of another sport or another matchup fill MORE THAN HALF of that window
  (naming either team, news, filler, or no guide never count). Replaces the old "what's on at checkAt" test, so overtime and
  finished games are judged on the scheduled game window. Multi-day events (tennis, golf, live Tests) keep the old moment test.
- No guide = never dropped (Raptors TSN/Sportsnet 4K keep working). Not device-tested; no unit test for it (Matcher can't build alone).

## 3.155 Apple TV Sports tab stuck on an old game (Sunny 2026-12-22)
- `nav.homePath` still held a game that had left the schedule (new sports day with the app open, or an old Top Shelf card).
  `TVGameView` then showed only text: nothing took focus, so the remote couldn't leave the rail, and Back on a rail you
  opened yourself only tries to close it. Every page state on Apple TV needs something focusable.
- Now `AppModel.gameIsGone` (schedule in, game not on it) makes the screen return to the list, picking Sports in the rail
  clears it too, and the message has a button. Not found within 20 s (scores never arrive): also back to the list.
