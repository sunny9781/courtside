import Foundation

/// What changed in each update, shown in Settings › Updates › What's new. Each app only lists the changes that
/// apply to it. Newest first. Add an entry (at the top) with every release.
enum Changelog {
    enum App: Hashable {
        case mac, tv, ios, android

        static var current: App {
            #if os(macOS)
            return .mac
            #elseif os(tvOS)
            return .tv
            #else
            return .ios
            #endif
        }
    }

    struct Change: Hashable {
        let text: String
        let apps: Set<App>
    }

    struct Release: Identifiable, Hashable {
        /// Goes up by one with every release: "1.16".
        let version: String
        let date: String          // yyyy-MM-dd
        let time: String          // HH:mm, Eastern time
        let title: String
        let changes: [Change]
        /// The apps the title is about, when it's about more than the ones every change is for.
        var titleApps: Set<App>? = nil
        var id: String { version }

        /// The title, or "2 changes" when the release's title was about other apps.
        var heading: String {
            if !title.isEmpty { return title }
            return changes.count == 1 ? "1 change" : "\(changes.count) changes"
        }

        /// "v1.16 · Sun, Nov 15 · 12:35 PM"
        var dateLabel: String {
            let parse = DateFormatter()
            parse.dateFormat = "yyyy-MM-dd HH:mm"
            parse.timeZone = TimeZone(identifier: "America/Toronto")
            guard let d = parse.date(from: "\(date) \(time)") else { return "v\(version) · \(date)" }
            let day = d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
            let hour = d.formatted(.dateTime.hour().minute())
            return "v\(version) · \(day) · \(hour)"
        }
    }

    private static let all: Set<App> = [.mac, .tv, .ios]
    private static let mac: Set<App> = [.mac]
    private static let tv: Set<App> = [.tv]
    private static let ios: Set<App> = [.ios]
    private static let macTV: Set<App> = [.mac, .tv]
    private static let macIOS: Set<App> = [.mac, .ios]
    private static let tvIOS: Set<App> = [.tv, .ios]
    private static let android: Set<App> = [.android]
    private static let tvAndroid: Set<App> = [.tv, .android]
    private static let iosAndroid: Set<App> = [.ios, .android]
    private static let everywhere: Set<App> = [.mac, .tv, .ios, .android]

    /// The most recent 25 releases with changes for this app, each holding only this app's changes (3.84).
    static var forThisApp: [Release] {
        let app = App.current
        return Array(releases.compactMap { r in
            let mine = r.changes.filter { $0.apps.contains(app) }
            // A release that also changed other apps: its title may be about them, so it isn't shown here.
            let title = (r.titleApps?.contains(app) ?? (mine.count == r.changes.count)) ? r.title : ""
            return mine.isEmpty ? nil : Release(version: r.version, date: r.date, time: r.time, title: title, changes: mine)
        }.prefix(25))
    }

    static let releases: [Release] = [
        Release(version: "3.179", date: "2026-12-25", time: "15:10", title: "The Mac app file is now TipoffTV", changes: [
            Change(text: "The app in your Applications folder is now TipoffTV.app. After updating it renames itself once and reopens. Your logins and settings stay.", apps: [.mac]),
        ]),
        Release(version: "3.178", date: "2026-12-25", time: "15:25", title: "Cleaner game screen", changes: [
        Change(text: "The score card in the bottom-left corner of the game screen is gone. To set a start alert, hold a game's score card on the Sports page.", apps: [.tv, .android]),
    ]),
        Release(version: "3.177", date: "2026-12-25", time: "15:00", title: "Roomier Sports page on the Mac", changes: [
        Change(text: "Score cards are wider so times, clocks and team names fit, and the day chips, league chips and cards have more room and line up.", apps: [.mac]),
        Change(text: "The game screen no longer has big gaps above and below its time bar, and lines up as one grid with \"All\" level with the first feed.", apps: [.mac]),
    ]),
        Release(version: "3.176", date: "2026-12-25", time: "14:45", title: "Mute on the Mac", changes: [
        Change(text: "The video now has a mute button, in full screen and on the mini player. In full screen you can also press M.", apps: [.mac]),
    ]),
        Release(version: "3.175", date: "2026-12-25", time: "14:40", title: "Feed stats always shown", changes: [
        Change(text: "Game screens always show each feed's stats in columns. Settings › Stats for nerds now only turns the full-screen player's panel on or off.", apps: everywhere),
    ]),
        Release(version: "3.174", date: "2026-12-25", time: "13:50", title: "Neater game screen", changes: [
        Change(text: "On TVs, the game screen lines up as one grid: bigger header, \"All\" level with the first feed, and feed rows the same height as the categories.", apps: [.tv, .android]),
    ]),
        Release(version: "3.173", date: "2026-12-25", time: "02:00", title: "French and Spanish", changes: [
        Change(text: "The app can be used in French or Spanish: Settings › Playback (General on phones) › Language. It follows your device's language to start with. Channel and show names stay as your provider sends them. On Apple devices, close and reopen the app after changing it.", apps: everywhere),
    ]),
    Release(version: "3.172", date: "2026-12-25", time: "01:05", title: "Start over and catch-up", changes: [
        Change(text: "Where your provider saves a channel, press and hold it (on Live TV or a game screen) to start the show over or watch an earlier one. Not for M3U playlist or portal logins.", apps: everywhere),
    ]),
    Release(version: "3.171", date: "2026-12-25", time: "00:55", title: "Game-start alerts", changes: [
        Change(text: "Ask for an alert when a game starts: press and hold its score card, or use the game screen. On Apple TV and Android TV the alert shows while TipoffTV is open.", apps: everywhere),
        Change(text: "The game screen shows the score where the corner player sits, when nothing is playing there.", apps: everywhere),
    ]),
    Release(version: "3.170", date: "2026-12-25", time: "00:30", title: "Opens on your last channel", changes: [
            Change(text: "TVs: opening the app goes straight back to the channel you watched last, in full screen. Not the next day (the day turns over at 5 AM, and watching across midnight still carries on). Switch it off in Settings › Playback.", apps: tvAndroid),
            Change(text: "TipoffTV: favourites (channels, categories and sports) and hiding channels, categories, sports and leagues are now free for everyone.", apps: android),
        ]),
        Release(version: "3.169", date: "2026-12-24", time: "13:40", title: "Icon fits round frames", changes: [
            Change(text: "TipoffTV on Google TV: the whole icon now fits inside the round frame, and the home screen banner is the size Google asks for.", apps: android),
        ]),
        Release(version: "3.168", date: "2026-12-23", time: "14:40", title: "No more false price error", changes: [
            Change(text: "Premium: when Google Play has a hiccup, the app quietly tries again instead of showing an error straight away. You only see the error if Google Play keeps failing.", apps: android),
        ]),
        Release(version: "3.167", date: "2026-12-23", time: "13:45", title: "TV settings you can read from the couch", changes: [
            Change(text: "Settings has a new look: a big page title, orange headings, larger text and brighter rows. Each page is a short list, and a panel on the right explains the setting you're on.", apps: tvAndroid),
            Change(text: "Settings with several choices show them all in that panel, with yours ticked, and switches that are off are easier to see.", apps: tvAndroid),
        ]),
        Release(version: "3.166", date: "2026-12-23", time: "13:30", title: "Calmer Live Now", changes: [
            Change(text: "Live Now: games no longer have an orange outline, since every game there is live. Sport pages keep it.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "The NBA's own site is no longer a backup for NBA games when ESPN can't be reached, because it was blocked too. NBA scores still come from ESPN and its backup address.", apps: [.mac, .tv, .ios, .android]),
        ], titleApps: everywhere),
        Release(version: "3.165", date: "2026-12-23", time: "00:48", title: "League chips on busy days", changes: [
            Change(text: "Sports: when a sport has more games than fit on one screen, its leagues sit across the top, most popular first, and you see one league at a time. All is at the end. When everything fits, nothing changes. Hold a league to hide it.", apps: [.tv, .android]),
            Change(text: "Live games have an orange outline, so they stand out from the rest.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "On TV, the selected game card is a lighter purple instead of white, so you can still tell which games are live and who's ahead.", apps: [.tv, .android]),
            Change(text: "A finished game's winning score is now dark green instead of gold.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "New switch in Settings › Sports: Future days. Turn it off to remove the tabs for the next six days.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "Folding a league's games away is now only on Live Now. A sport's own page always shows them.", apps: [.mac, .tv, .ios, .android]),
        ], titleApps: [.tv, .android]),
        Release(version: "3.164", date: "2026-12-22", time: "23:25", title: "Live scores are free", changes: [
            Change(text: "TipoffTV: live scores and the game clock are free for everyone again. Settings › Sports › Live scores still switches them off for watching later without spoilers.", apps: [.android]),
            Change(text: "TipoffTV: Settings › Premium is simpler, with just what each feature does under its picture.", apps: [.android]),
            Change(text: "Settings › Hidden is now called Hide & Lock: hidden channels and categories, and the parental PIN.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "Stats for nerds is one switch in Settings › Playback, for both the player and game screens.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "Settings › Sports now explains which games Clutch Alert watches: the leagues you choose there.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "On a game screen, feeds keep their place: the surest match first, then your provider's own channel order. A better feed no longer jumps to the top; the coloured dots and stats still show how each one plays.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "Long lists in Settings, such as the sports to show and hidden channels, start folded with a short count. Pick the heading to open or close one.", apps: [.mac, .tv, .ios, .android]),
        ], titleApps: [.android]),
        Release(version: "3.163", date: "2026-12-22", time: "18:25", title: "Settings tabs in a new order", changes: [
            Change(text: "Settings tabs now go Sports, Account, Playback, Hidden, Tips, with Premium first and About last in TipoffTV for Android. Settings opens on the first one.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "TipoffTV: the running game clock (quarter, period, inning and time left) is now part of Premium, together with live scores. Without Premium, games still show their start time and a plain LIVE or Final.", apps: [.android]),
        ], titleApps: everywhere),
        Release(version: "3.162", date: "2026-12-22", time: "17:40", title: "Pictures of every Premium feature, tidier Settings", changes: [
            Change(text: "TipoffTV: Settings › Premium now shows a small picture of what each Premium feature does. The Clutch Alert picture moved there too.", apps: [.android]),
            Change(text: "Settings › Sports: the sports and leagues to show now come before Clutch Alert.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "Hide SD streams moved from Settings › Hidden to Settings › Playback.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "Match frame rate is now off unless you switch it on in Settings › Playback. If you set it yourself before, your choice is kept.", apps: [.tv, .android]),
            Change(text: "The small video in the corner is now called the corner mini player in Tips and Settings.", apps: [.tv, .android]),
        ], titleApps: [.android]),
        Release(version: "3.161", date: "2026-12-22", time: "15:45", title: "A Sports tab in Settings", changes: [
            Change(text: "Settings › Clutch Alert is now Settings › Sports, with everything about sports in one place: live scores and their colours, Clutch Alert, and which sports and leagues to show. Settings › Hidden keeps the parental PIN, SD streams, and hidden channels and categories.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "On TVs, every sport and league now has a switch there to show or hide it.", apps: [.tv, .android]),
            Change(text: "TipoffTV: favouriting and hiding sports and leagues is now part of Premium. Anything already hidden stays hidden and can still be shown again.", apps: [.android]),
            Change(text: "TipoffTV: pausing and rewinding live TV is now part of Premium. Without it nothing is saved on your device. Choosing the audio language and subtitles stays free.", apps: [.android]),
            Change(text: "TipoffTV on TVs: the Premium panel says how to manage or cancel from your phone or computer, instead of a button that opened the wrong app.", apps: [.android]),
            Change(text: "TipoffTV: the Premium panel asks Google Play again when a price doesn't come, and says why when a plan isn't available.", apps: [.android]),
        ], titleApps: everywhere),
        Release(version: "3.160", date: "2026-12-22", time: "14:25", title: "Courtside is now TipoffTV on Apple devices", changes: [
            Change(text: "New name and icon: Courtside on Apple TV, iPhone, iPad and Mac is now TipoffTV. Everything stays unlocked, and your logins and settings carry over. On a Mac the file in Applications is still called Courtside.app.", apps: [.mac, .tv, .ios]),
        ]),
        Release(version: "3.159", date: "2026-12-22", time: "15:00", title: "Pause and rewind live TV", changes: [
            Change(text: "Pause a live channel and carry on where you left off, up to 5 minutes. Press Play/Pause on the remote, or choose Pause in the strip at the bottom. While paused or behind, Left and Right move 10 seconds, and Back to live catches up.", apps: [.android]),
            Change(text: "Careful with storage: Fire Sticks and other small devices, and phones, save video only while you're paused or behind. Bigger TV devices keep the last 5 minutes so you can rewind too. It always leaves space free, turns itself off when space is low, and deletes what it saved when you change channel or leave. Settings › Playback explains it and lets you choose.", apps: [.android]),
        ]),
        Release(version: "3.158", date: "2026-12-22", time: "14:45", title: "Audio language and subtitles on live TV", changes: [
            Change(text: "Live channels that send more than one audio language, or subtitles, now let you pick. In full screen on the TV, press the centre button and go to the first icon on the left. On phones and tablets it's in the full-screen controls. The button only shows when the channel has a choice, and your pick is remembered for other channels.", apps: [.android]),
            Change(text: "Closed captions on US and Canadian channels are found and offered too.", apps: [.android]),
            Change(text: "Live channels that send more than one audio language, or subtitles, now let you pick: click the remote's centre button in full screen and go to the first icon on the left. Subtitles use the standard player, so a channel shows without HDR while they're on.", apps: [.tv]),
            Change(text: "Live channels that send more than one audio language, or subtitles, now let you pick from the captions button in full screen. Your pick is remembered for other channels.", apps: [.mac, .ios]),
        ], titleApps: everywhere),
        Release(version: "3.157", date: "2026-12-22", time: "14:00", title: "Lock channels with a PIN", changes: [
            Change(text: "The parental PIN now locks channels. Switch on Settings › Hidden › Parental PIN, then hold a channel or category in Live TV, Movies or TV Shows (right-click on a Mac) and choose Lock with PIN. Opening it asks for the PIN, once until you leave the app. In TipoffTV it's part of Premium.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "The switch that hid channels by their name is gone. With the PIN on, channels and categories with 18+ in the name start out locked.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "TipoffTV: the connection log is gone from Settings.", apps: [.android]),
        ]),
        Release(version: "3.156", date: "2026-12-22", time: "13:00", title: "Live scores switch, new Settings tabs", changes: [
            Change(text: "Settings › Hidden: Hide scores is now Live scores (on shows them, off drops them). Your earlier choice is kept.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "Settings › Clutch Alert shows a picture of what the banner looks like while you watch.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "TipoffTV: live scores, hiding channels and categories, and Hide SD streams are now part of Premium. Anything already hidden stays hidden and can still be shown again.", apps: [.android]),
            Change(text: "TipoffTV: Premium and About have their own tabs in Settings.", apps: [.android]),
            Change(text: "iPhone and iPad: Settings › Clutch Alert no longer lists everything twice.", apps: [.ios]),
        ]),
        Release(version: "3.155", date: "2026-12-22", time: "12:35", title: "Sports tab no longer gets stuck", changes: [
            Change(text: "The Sports tab no longer gets stuck on a game that has left today's schedule. It goes back to the Sports list by itself, and the message has a Back to Sports button.", apps: [.tv]),
        ]),
        Release(version: "3.154", date: "2026-12-21", time: "21:40", title: "Feeds judged over the whole game", changes: [
            Change(text: "A channel's guide is now compared with the whole game, not one moment. A short Knicks entry before a long NFL game no longer keeps the channel on the Knicks game, and a game running into overtime keeps its channel when the next game only starts late in the window. Finished games are judged the same way.", apps: [.mac, .tv, .ios, .android]),
        ]),
        Release(version: "3.153", date: "2026-12-21", time: "21:10", title: "Wrong 4K feeds on a game", changes: [
            Change(text: "A game's feeds no longer include a channel whose guide has moved on to another game or sport (Sky Sports Main Event showing NFL while the Knicks play). It had stayed because of an earlier guide entry.", apps: [.mac, .tv, .ios, .android]),
        ]),
        Release(version: "3.152", date: "2026-12-21", time: "20:30", title: "Fixes from a full check of the apps", changes: [
            Change(text: "TipoffTV: Premium is on from the first second when the app opens (it could look locked for a moment). Restore purchases now says what it found.", apps: [.android]),
            Change(text: "Android: your login is never copied to Google's backup. On phones, the stream pauses for a call and when another app plays sound.", apps: [.android]),
            Change(text: "Android TV Sports: reopening the app no longer waits a few seconds when the top league is folded. NBA games show for later days when ESPN can't be reached.", apps: [.android]),
            Change(text: "iPhone and iPad: locking the phone or leaving the app from full screen stops the stream (it opened again in the background).", apps: [.ios]),
            Change(text: "A film left paused when the Apple TV, iPhone or Mac goes to sleep no longer uses up one of your streams, and live streams stop when the Mac sleeps. Press play to carry on with the film.", apps: [.mac, .tv, .ios]),
            Change(text: "Clearing Continue watching now also forgets where you were in each film and episode. Adult films no longer show there while adult content is hidden.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "Guide times are right for providers that write their time zone without a space (every show was hours off).", apps: [.mac, .tv, .ios, .android]),
        ]),
        Release(version: "3.151", date: "2026-12-21", time: "01:10", title: "Cleaner guide: a simple now line", changes: [
            Change(text: "The guide no longer shades the part of a live show that has passed or draws a bar along its bottom. A thin line now marks where the current time is.", apps: [.mac, .tv, .ios, .android]),
        ]),
        Release(version: "3.150", date: "2026-12-21", time: "00:40", title: "NFL RedZone moved, smaller app data", changes: [
            Change(text: "NFL RedZone now sits at the top of the NFL games on Sports and Live Now, not above every league.", apps: [.mac, .tv, .ios, .android]),
            Change(text: "Android: uses less storage. Logos are capped at 30 MB, downloaded updates that are already installed are deleted, and the saved guide no longer keeps programmes that have ended.", apps: [.android]),
        ]),
        Release(version: "3.149", date: "2026-12-20", time: "21:30", title: "Courtside opens again on older Fire Sticks", changes: [
            Change(text: "Android: Courtside closed straight away on older Fire Sticks (Fire OS 6) since 3.135. Fixed. Updates now also come from tipofftv.ca.", apps: [.android]),
        ]),
        Release(version: "3.148", date: "2026-12-20", time: "13:20", title: "Smoother Sports during live games", changes: [
            Change(text: "iPhone, iPad and Mac: on Sports, a score update now redraws only the cards whose game changed.", apps: macIOS),
        ]),
        Release(version: "3.147", date: "2026-12-20", time: "13:00", title: "Fold a league's scores on phones, iPad and Mac", changes: [
            Change(text: "Sports on phones, tablets and the Mac: tap (click) a league's heading to fold its score cards away, tap again to show them. It's remembered per league, like on the TVs.", apps: [.mac, .ios, .android]),
        ]),
        Release(version: "3.146", date: "2026-12-20", time: "02:05", title: "Smoother screens during live scores", changes: [
            Change(text: "Apple TV, iPhone, iPad and Mac: a score or guide update now redraws only the parts of the screen that show it, instead of every screen.", apps: all),
        ]),
        Release(version: "3.145", date: "2026-12-20", time: "01:30", title: "TipoffTV Premium is on", changes: [
            Change(text: "TipoffTV (Google Play): Premium is now switched on. Free keeps the guide, live scores, one login, channel playback, and movies and series. Premium ($1 a month, $6 a year or $12 once) adds game feeds, multiview, several logins, country and language folders, Clutch Alert, Stats for nerds, favourites and more. Locked items show a lock and open the Premium panel.", apps: android),
        ]),
        Release(version: "3.144", date: "2026-12-19", time: "18:30", title: "Sports: league headings reachable from any card", changes: [
            Change(text: "Android TV Sports: Up from the left or right card of a league's first row now reaches its heading (before, only the middle card did), and Down from the heading goes to the league's first card.", apps: android),
            Change(text: "Android TV Sports: Right from a sport in the side list goes back to the card you were last on for that sport, or the top card the first time, not a card in the middle.", apps: android),
        ]),
        Release(version: "3.143", date: "2026-12-19", time: "17:00", title: "Minimise or hide a league on Sports", changes: [
            Change(text: "Sports: the league headings (NCAA, NBA, a league under Live Now…) can now be selected. OK folds that league's score cards away, OK again brings them back, and it's remembered per league. Hold OK on a heading to Minimise or Hide the league (Settings › Hidden brings it back).", apps: tvAndroid),
        ]),
        Release(version: "3.142", date: "2026-12-19", time: "16:30", title: "Side menu centred, Install update feedback, Live TV tidy-up", changes: [
            Change(text: "Android TV: the side menu's Sports, Live TV, Movies, TV Shows and Settings are back in the vertical centre of the left rail (Connections and Version stay at the bottom).", apps: android),
            Change(text: "Install update: after you press it, the button shows a spinner and \"Opening installer…\" until Android's installer comes up (TV side menu, phone, and Settings).", apps: android),
            Change(text: "Live TV: the top row is called \"Favourite channels\", favourite groups and categories show their heart at the front, and Group Categories is an on/off switch like Settings (also in Movies and TV Shows).", apps: android),
            Change(text: "Settings: moving down through toggles brings each row into view with some of the rows around it, so the page scrolls along with the selector.", apps: android),
        ]),
        Release(version: "3.141", date: "2026-12-19", time: "15:20", title: "New privacy policy address", changes: [
            Change(text: "The Google Play version's privacy policy link now points to tipofftv.ca/privacy.html. Nothing else changes.", apps: android),
        ]),
        Release(version: "3.140", date: "2026-12-19", time: "15:50", title: "Live TV wrap fixed for good, instant reopen", changes: [
            Change(text: "Live TV: Up on the first channel goes to the last and Down on the last goes to the first, every time, with the selector on that channel. The cause was found: after scrolling, the app was trying to focus a channel row with an out-of-date handle, so the jump silently failed.", apps: android),
            Change(text: "Live TV: Right from a category goes to that category's top channel.", apps: android),
            Change(text: "Reopening the app on Live TV or on the Sports games goes straight back to the channel or game you were on, without the side menu popping open or \"Loading channels\" showing first.", apps: android),
        ]),
        Release(version: "3.139", date: "2026-12-19", time: "15:30", title: "Games on the Android TV home screen", changes: [
            Change(text: "Android TV and Google TV: a \"Live games\" row on the home screen, like the Apple TV Top Shelf. Your favourite sports' games come first (live, then coming up), then each other sport with games live right now. Pick a card to open that game's feed screen. It follows Hide scores and your hidden sports, and still fills in when ESPN is blocked (official NBA, NHL and MLB lists). The TV asks once whether to show the row; it keeps itself fresh even while the app is closed.", apps: android),
        ]),
        Release(version: "3.138", date: "2026-12-19", time: "14:10", title: "Quality badges on film and show pages", changes: [
            Change(text: "Movie and TV show pages now show badges for what the provider says the file is (resolution, HDR, frame rate, codec, sound, speed in Mbps) before you press play. Shows use the first episode's details. A badge only appears when the provider sends it.", apps: android),
        ]),
        Release(version: "3.137", date: "2026-12-19", time: "14:30", title: "Reopens on the game and on Movies or Shows", changes: [
            Change(text: "Reopening the app also brings back the game screen you had open, and Movies or Shows. Only a new sports day (after 5 AM Eastern) starts Sports fresh with Live selected; updates never reset it.", apps: android),
            Change(text: "Live TV says \"Loading channels…\" while the channels load on a fresh start.", apps: android),
        ]),
        Release(version: "3.136", date: "2026-12-19", time: "13:30", title: "Live TV: reopen in place, step by programme", changes: [
            Change(text: "Reopening on Live TV puts the selector back on the channel you were on, in the same folder, not on the category list.", apps: android),
            Change(text: "Live TV: Right now steps to the next programme (the first press selects it instead of scrolling the time), Left steps back, and the guide moves along only when it needs to.", apps: android),
            Change(text: "Live TV: going Down from the last channel to the first is steadier; extra presses during the jump no longer drop the selector.", apps: android),
        ]),
        Release(version: "3.135", date: "2026-12-19", time: "13:00", title: "Remembers where you were, starts on Live", changes: [
            Change(text: "Reopening the app puts you back on the Sports sport, or the Live TV screen, you left. The first open of a new sports day, or after an update, always starts on Sports with the selector on Live.", apps: android),
            Change(text: "While Sports loads, the selector now stays on Live (or the top sport when nothing is live) instead of landing on sports with no games.", apps: android),
            Change(text: "Live TV: a category you open starts at its first channel, and going Down from the last channel always wraps to the first.", apps: android),
            Change(text: "Game screen: the Stats for nerds column names sit level with the times.", apps: android),
        ]),
        Release(version: "3.134", date: "2026-12-19", time: "12:30", title: "Guide wrap, red No feeds, steadier feed stats", changes: [
            Change(text: "Live TV guide: pressing Down on the last channel now always jumps back to the first one.", apps: android),
            Change(text: "Games with no feeds show \"No feeds\" in red.", apps: everywhere),
            Change(text: "Game screen: the Stats for nerds column names line up with their numbers, and MBPS is a 30-second average that updates every 30 seconds instead of flickering.", apps: android),
        ]),
        Release(version: "3.133", date: "2026-12-19", time: "11:00", title: "More college games, fewer small glitches", changes: [
            Change(text: "College basketball and football now list every game ESPN has, not just the featured ones.", apps: everywhere),
            Change(text: "Two channels with the same name in an M3U playlist keep separate favourites; channels that were already unique keep their favourites.", apps: everywhere),
            Change(text: "The saved schedule is only written when something changed, which saves battery and storage wear during live games.", apps: everywhere),
            Change(text: "Android TV focus no longer keeps old buttons in memory, and some unused code was removed.", apps: android),
        ]),
        Release(version: "3.132", date: "2026-12-19", time: "12:00", title: "Smoother while the guide downloads", changes: [
            Change(text: "While the guide downloads, only the progress line and its label update as it comes in; the rest of the screen no longer redraws with every megabyte, so browsing and playback stay smooth.", apps: [.mac, .tv, .ios]),
        ]),
        Release(version: "3.131", date: "2026-12-19", time: "11:30", title: "Quicker stream matching", changes: [
            Change(text: "Matching streams to games is quicker: the channel lookups are built once when the channel list changes, not every time scores or the guide update.", apps: everywhere),
        ]),
        Release(version: "3.130", date: "2026-12-19", time: "11:00", title: "Faster start, and today's games after 5 AM", changes: [
            Change(text: "Left open overnight, the app now switches to the new day's games at 5 AM instead of showing yesterday's until it's restarted.", apps: [.mac, .tv, .ios]),
            Change(text: "Opening the app shows today's saved games sooner, before the saved guide has finished loading.", apps: [.mac, .tv, .ios]),
            Change(text: "Sorting and filtering the channel list happens in the background, so opening the app or hiding a channel no longer stalls the screen.", apps: [.mac, .tv, .ios]),
            Change(text: "Coming back to the app within a minute no longer downloads everything again.", apps: [.tv, .ios]),
        ]),
        Release(version: "3.129", date: "2026-12-19", time: "10:30", title: "Steadier streams and guide, less work in the background", changes: [
            Change(text: "MAC portal accounts: the app no longer signs in to the portal again every minute while you watch, which could cut the stream off on some portals.", apps: android),
            Change(text: "A guide download that breaks off part way (a network blip, or a stream starting) no longer replaces your guide with a half one; the old guide stays and the download is tried again later.", apps: android),
            Change(text: "While you watch, the connection count is asked for every 5 minutes instead of every minute (and still 20 seconds after you switch channels).", apps: everywhere),
            Change(text: "Live score updates no longer match every stream to every game again when only the scores changed, so the app does less work during live games.", apps: [.mac, .tv, .ios]),
            Change(text: "Channels whose guide link the provider sends as a number now get their guide too.", apps: [.mac, .tv, .ios]),
        ]),
        Release(version: "3.128", date: "2026-12-19", time: "09:40", title: "iPhone mini player keeps heavy streams going", changes: [
            Change(text: "On iPhone and iPad, a 4K 50 fps channel no longer stops when you swipe from full screen down to the mini player: the player picks the picture up again in its new place.", apps: ios),
        ]),
        Release(version: "3.127", date: "2026-12-19", time: "09:10", title: "Free test channels", changes: [
            Change(text: "Free test channels for testing: sign in with free / free / free as server, username and password. It loads iptv-org's public sports channel list (about 500 channels) as a normal playlist account. Nothing is hosted by us, and some links may be dead. The demo login is unchanged.", apps: android),
        ]),
        Release(version: "3.126", date: "2026-12-19", time: "09:10", title: "Favourites stay in place", changes: [
            Change(text: "Favouriting a channel in Live TV keeps it in its folder, in the same place, with a heart, and also adds it to Favourites.", apps: everywhere),
        ]),
        Release(version: "3.125", date: "2026-12-19", time: "00:00", title: "Live TV filter box fix", changes: [
            Change(text: "Apple TV: the Filter box on Live TV no longer shows a double white highlight when you scroll to it.", apps: [.tv]),
            Change(text: "Live TV: scrolling through channels now lights only the channel; the current show gets an orange outline instead of turning white too.", apps: tvAndroid),
            Change(text: "Closing the app on a Settings screen and opening it again brings you back to that Settings screen, not Sports with the side menu open.", apps: [.android]),
        ]),
        Release(version: "3.124", date: "2026-12-18", time: "22:55", title: "A cleaner, easier-to-read look", changes: [
            Change(text: "Score cards stay in order of start time; finished games no longer move to the end.", apps: everywhere),
            Change(text: "Finished games are shown in grey, except the winner's logo, name and gold score. \"No feeds\" in grey replaces the red \"None\".", apps: everywhere),
            Change(text: "New Settings switch, Red and green scores (in the Scores settings): turn it off for a white leader and a grey trailing team, easier for colour-blind eyes.", apps: everywhere),
            Change(text: "Guide: the orange \"now\" time no longer covers the next time, times never run together, and the now line no longer cuts through programme titles (the live show has a progress bar along its bottom instead).", apps: everywhere),
            Change(text: "Programmes that have ended are easier to read, and card edges and picked items show up better on bright TVs.", apps: everywhere),
            Change(text: "Bigger, more even text sizes for reading from the couch, and Settings uses real on/off switches, keeps clear of the screen's right edge, and lines its headings up with its rows.", apps: tvAndroid),
            Change(text: "The side menu is solid when it opens, with the page dimmed behind it, instead of the page showing through.", apps: tvAndroid),
            Change(text: "Channel names drop the provider's \"CA |\" or \"4K |\" prefix and trailing \"HD\"; those show as small tags instead.", apps: [.tv, .ios, .android]),
            Change(text: "Phones: a game's feeds are now cards with what's on, a progress bar and the stream's details, instead of a squeezed timeline.", apps: [.ios, .android]),
            Change(text: "Sports list counts all use the same badge (orange when live), Clutch Alert matches the app's colours, and on a game screen only the channel turns white on the row you're on.", apps: tvAndroid),
        ]),
        Release(version: "3.123", date: "2026-12-18", time: "22:10", title: "Back after a Clutch Alert swap", changes: [
            Change(text: "After you switch to another game with a Clutch Alert banner, pressing Back on that feed now opens that game's feed screen (the stream carries on in the corner player).", apps: everywhere),
        ]),
        Release(version: "3.122", date: "2026-12-18", time: "21:45", title: "Game screen times visible again; centred stats", changes: [
            Change(text: "Apple TV: the times above the feeds on a game screen are no longer cut off. Sports and the game screen now start at the same height as Live TV and Settings.", apps: tv),
            Change(text: "Stats for nerds: the values (resolution, speed, frame rate, HDR, audio) are centred under their column names.", apps: [.mac, .tv, .ios, .android]),
        ]),
        Release(version: "3.121", date: "2026-12-18", time: "21:30", title: "Raptors 4K: only the Sportsnet channel showing the game", changes: [
            Change(text: "Game screens: a 4K channel with no guide of its own now reads the guide of its regular version (4K: Sportsnet ONE reads Sportsnet ONE). It shows when that guide has the game and is left out when it shows another game, so on tonight's Raptors game 4K: Sportsnet (NHL hockey on the regional Sportsnet channels) no longer appears next to 4K: Sportsnet ONE.", apps: all),
        ]),
        Release(version: "3.120", date: "2026-12-18", time: "21:10", title: "Game screen: no time scrolling, no gap at the top", changes: [
            Change(text: "TV game screens: left and right no longer scroll the time scale above the feeds. Up and down move through the feed categories and the channels.", apps: tvAndroid),
            Change(text: "Apple TV: Sports and the game screen no longer waste space at the top; they start at the same height as Live TV and Settings.", apps: tv),
        ]),
        Release(version: "3.119", date: "2026-12-18", time: "20:50", title: "Stats for nerds columns on game screens", changes: [
            Change(text: "Game screens: every feed row now ends in plain columns, RES, MBPS, FPS, HDR and AUDIO, lined up under their names in the time bar. They replace the small tags (turn off Stats for nerds on game screens in Settings to get the tags back).", apps: all),
            Change(text: "Only real numbers: the playing feed's Mbps is live (orange). Other feeds show what they really played at the last time you watched them for 30 seconds or more on this device. Feeds never played show only the resolution their name says, in grey, and a dash elsewhere. Nothing is tested in the background.", apps: all),
        ]),
        Release(version: "3.118", date: "2026-12-18", time: "17:50", title: "Hide scores", changes: [
            Change(text: "New Settings › Hidden › Hide scores switch, for watching games later without spoilers. With it on, no scores show anywhere, and the app doesn't keep them: they're thrown away the moment the game list downloads, the saved list on this device is wiped of them, and the minute-by-minute live score checks stop.", apps: everywhere),
            Change(text: "Clutch Alert still works with Hide scores on: the banner says the game is close and shows the time left, but not the score.", apps: everywhere),
            Change(text: "The Top Shelf game cards leave out the scores too while Hide scores is on.", apps: tv),
        ]),
        Release(version: "3.117", date: "2026-12-18", time: "15:00", title: "Game screen starts on the top feed", changes: [
            Change(text: "Opening a game now puts the selector on the top feed in the list, even if it is 4K, instead of a different feed.", apps: tvAndroid),
        ]),
        Release(version: "3.116", date: "2026-12-18", time: "13:20", title: "Stats for nerds as columns on each feed", changes: [
            Change(text: "Game screens: Stats for nerds is now a set of plain columns at the end of every feed row, like the website mockup: RES, MBPS, FPS, HDR and AUDIO, lined up under headings in the time bar. It replaces the separate panel from 3.113 and the small tags (turn Stats for nerds on game screens off in Settings to get the tags back).", apps: [.android]),
            Change(text: "The playing feed's Mbps is live (orange). Other feeds show what they really played at last time on this device. Feeds never played show only the resolution their name says, in grey, and a dash elsewhere.", apps: [.android]),
        ]),
        Release(version: "3.115", date: "2026-12-18", time: "14:30", title: "Apple TV Back closes the side menu", changes: [
            Change(text: "Apple TV: when the side menu is open (you moved left onto it), Back now closes it and returns to what you had selected, instead of leaving the app.", apps: [.tv]),
        ]),
        Release(version: "3.114", date: "2026-12-18", time: "13:10", title: "Apple TV lines up at the top", changes: [
            Change(text: "Apple TV: the side menu icons are back in the middle of the screen, and on Settings and Sports the first list row and the first panel or day tab now start at the same height.", apps: [.tv]),
        ]),
        Release(version: "3.113", date: "2026-12-18", time: "12:40", title: "Stats for nerds on game screens", changes: [
            Change(text: "Game screens now compare a game's feeds side by side: speed (Mbps), dropped frames per minute, resolution and frame rate, the green / amber / red dot, and a Best quality badge. On TV pick Stats for nerds under All on the left; on phones it sits under the score. Turn it off in Settings › Playback.", apps: [.android]),
            Change(text: "Only real numbers: the feed that is playing is measured live; other feeds show their last real play on this device (30 seconds or more) with how long ago; feeds never played show only what their name says. Nothing is tested in the background.", apps: [.android]),
        ]),
        Release(version: "3.112", date: "2026-12-18", time: "12:20", title: "Stats for nerds", changes: [
            Change(text: "The playback stats panel is now called Stats for nerds (Settings › Playback).", apps: everywhere),
        ]),
        Release(version: "3.111", date: "2026-12-17", time: "23:40", title: "Live TV and game screen line up at the top", changes: [
            Change(text: "Android TV: on Live TV the filter box and the time bar now line up with the first side menu icon, and the category name above the channels is gone (it is already highlighted on the left).", apps: [.android]),
            Change(text: "Game screen: the first category lines up with the side menu icon, the time bar looks the same as on Live TV (no coloured bar), and the empty space at the right of each feed is narrower.", apps: [.android]),
        ]),
        Release(version: "3.110", date: "2026-12-17", time: "14:40", title: "Premium groundwork (switched off)", changes: [
            Change(text: "Behind the scenes: the TipoffTV Premium plans and locks are built in but switched off, so nothing changes and every feature stays free.", apps: [.android]),
        ]),
        Release(version: "3.109", date: "2026-12-17", time: "00:15", title: "Quality bar outside the feed row", changes: [
            Change(text: "Game screen feeds: the green / amber / red quality bar now sits just outside the row, to the left of the channel, instead of inside it.", apps: everywhere),
        ], titleApps: everywhere),
        Release(version: "3.108", date: "2026-12-16", time: "23:45", title: "Sports lines up with the side menu", changes: [
            Change(text: "On Sports, the Live Now row and the day chips now line up with the first side menu icon instead of sitting between the first and second.", apps: [.tv, .android]),
        ]),
        Release(version: "3.107", date: "2026-12-16", time: "23:40", title: "Cleaner game feed rows", changes: [
            Change(text: "Game screen feeds: the green / amber / red quality is now a thin bar on the left edge of the row, so the orange now-playing outline no longer hides it.", apps: everywhere),
            Change(text: "The chips (resolution, fps, sound, HDR) stay on the right of the row but are stacked 2 × 2, so four fit and none is cut off. On phones they now sit at the end of the row too.", apps: everywhere),
        ], titleApps: everywhere),
        Release(version: "3.106", date: "2026-12-16", time: "22:45", title: "No more game cards from the TV guide", changes: [
            Change(text: "Sports no longer builds game cards from the TV guide. Guide listings include replays and old games, which showed up as live or upcoming games with no score (for example last week's game on a Wednesday). Only real games from ESPN, the league feeds and the saved schedule are listed. The guide still finds the channels for those games and still fills Live TV. If ESPN can't load, the notice now says there are no games to show.", apps: everywhere),
        ], titleApps: everywhere),
        Release(version: "3.102", date: "2026-12-16", time: "21:45", title: "Tidier Score sources table", changes: [
            Change(text: "Settings › Score sources is now one small table: a row each for ESPN, ESPN backup, NBA, NHL, MLB and the saved schedule, with VPN off and VPN on columns showing only ✓ and the speed, ✗ and a short reason (blocked, timed out, no connection) or a dash if not tested yet.", apps: everywhere),
        ], titleApps: everywhere),
        Release(version: "3.105", date: "2026-12-16", time: "20:15", title: "More accurate Raptors 4K channels", changes: [
            Change(text: "Raptors home games: the TSN 4K or Sportsnet 4K channel is now shown only for the network that really has the game. If the league's own list says TSN has it, Sportsnet 4K is no longer assumed, and the other network's 4K channel is no longer shown beside it. A 4K channel whose guide shows a different game or another sport at that time is dropped.", apps: everywhere),
        ]),
        Release(version: "3.104", date: "2026-12-16", time: "19:50", title: "TV side menu icons at the top", changes: [
            Change(text: "On Apple TV and Android TV, the side menu icons (Sports, Live TV, Movies, TV, Settings) now sit at the top of the menu instead of the middle.", apps: tvAndroid),
        ]),
        Release(version: "3.103", date: "2026-12-16", time: "20:15", title: "Picks go full screen; cleaner game feed rows", changes: [
            Change(text: "Picking a channel or game feed now always opens it full screen. The corner and transparent player only appear when you back out of a full screen stream. Opening a game screen no longer starts a feed by itself, and on the Mac a single click on a stream now opens it full screen. The 3.102 corner-first rule is gone.", apps: everywhere),
            Change(text: "On the game feeds screen, the resolution, frame rate and sound chips now sit at the end of the row instead of over the channel name (on phones they stay under the name, where there is no room at the end).", apps: [.mac, .tv, .android]),
            Change(text: "Feed quality on the game screen is now shown as a green, amber or red outline round the feed instead of a dot.", apps: everywhere),
            Change(text: "Once a game is on, its mini guide starts at the half hour the game began, so shows that ended before it are no longer listed.", apps: everywhere),
        ], titleApps: everywhere),
        Release(version: "3.102", date: "2026-12-16", time: "18:00", title: "Corner player first after opening the app", changes: [
            Change(text: "The first game feed or channel you pick after opening the app now starts in the corner player, even with Transparent browse on. Later picks follow your Background player setting as before.", apps: [.tv, .ios, .android]),
        ], titleApps: [.tv, .ios, .android]),
        Release(version: "3.101", date: "2026-12-16", time: "17:45", title: "Score sources in its own Settings tab", changes: [
            Change(text: "Score sources is now its own tab in Settings on every Courtside app, not in TipoffTV (it was at the bottom of General / Playback). Each row groups related feeds: ESPN with its backup address, then NBA, NHL and MLB official together, then the saved schedule, with the VPN off and VPN on results side by side.", apps: everywhere),
        ], titleApps: everywhere),
        Release(version: "3.100", date: "2026-12-16", time: "17:00", title: "TV guide as an extra game source", changes: [
            Change(text: "Sports now also looks in your TV guide for games, not only when ESPN fails. A guide listing like \"Packers at Bears\" shows up as a game card with its channels, so NFL still appears when ESPN is blocked. A game that ESPN or the league feed already lists is not shown twice, and ESPN still supplies the scores.", apps: everywhere),
        ], titleApps: everywhere),
        Release(version: "3.99", date: "2026-12-16", time: "16:00", title: "Score sources test in Settings", changes: [
            Change(text: "New Score sources panel (Apple TV: Settings › Playback; iPhone/iPad and Android phone: General; Mac and Android TV: General / Video & Diagnostics): press Test with VPN off or Test with VPN on to check ESPN, its backup address, the official NBA, NHL and MLB feeds and the saved schedule, and see which work with the VPN off and on side by side.", apps: everywhere),
        ], titleApps: everywhere),
        Release(version: "3.98", date: "2026-12-15", time: "22:45", title: "Clutch Alert Back button, no more score delay & a matching crash fix", changes: [
            Change(text: "Removed Delay live scores (30s) from Settings › Playback: scores now always show as soon as they arrive, with no setting to flip.", apps: everywhere),
            Change(text: "On Apple TV and Android TV full screen, while a Clutch Alert shows, OK switches to that game and Back opens that game's screen with its streams. The banner now also clears as soon as you are watching that game.", apps: [.tv, .android]),
            Change(text: "Fixed a crash on Apple devices when the same game showed up twice in the schedule while matching streams.", apps: [.mac, .tv, .ios]),
        ], titleApps: everywhere),
        Release(version: "3.97", date: "2026-12-15", time: "21:50", title: "Game screen is now a mini guide", changes: [
            Change(text: "A game's streams now show as a mini Live TV guide: each feed's shows by time from half an hour before tip-off, with the game in its sport colour so you can see which feeds really carry it.", apps: everywhere),
            Change(text: "Shows on a feed that aren't this game (pre-game shows, other programmes) are dimmed and marked \"not this game\", and the time bar is shaded from tip-off on.", apps: everywhere),
            Change(text: "Each stream's quality, frame rate and sound now sit under its name in the guide.", apps: everywhere),
            Change(text: "Press right on a stream to move the game's guide on half an hour, left to move it back (Back returns to the start).", apps: [.tv, .android]),
            Change(text: "Drag sideways over the streams to move the game's guide along.", apps: [.ios, .android]),
            Change(text: "Use the arrows by the time bar to move the game's guide along.", apps: [.mac]),
        ], titleApps: everywhere),
        Release(version: "3.96", date: "2026-12-15", time: "21:45", title: "Score panels turn see-through straight away with the transparent player", changes: [
            Change(text: "Fixed Sports score panels (and Live TV rows and Settings panels) staying dark when the transparent player came on, until you moved over them.", apps: tv),
        ]),
        Release(version: "3.95", date: "2026-12-14", time: "21:35", title: "Clutch Alert Settings tab, 30s live score delay & Top Shelf VPN fallbacks", changes: [
            Change(text: "Added a dedicated Clutch Alert tab in Settings so you can turn each sport (or individual leagues like NBA, NCAA, NFL, NHL, MLB, Premier League) on or off independently of your favourite sports.", apps: everywhere),
            Change(text: "Added Delay live scores (30s) in Settings › Playback (On by default) so live score updates wait about 30 seconds instead of spoiling delayed streams.", apps: everywhere),
            Change(text: "Apple TV Top Shelf now uses VPN-friendly ESPN requests, a backup ESPN address, and official NBA/NHL/MLB fallbacks so game cards still show on the Home screen when a VPN blocks ESPN.", apps: tv),
        ], titleApps: everywhere),
        Release(version: "3.94", date: "2026-12-14", time: "20:20", title: "Game cards first (VPN fallbacks) & smarter 4K stream filtering", changes: [
            Change(text: "Sports game cards are now saved on your device (today plus the next 3 days) so cards and matched streams appear right away even if ESPN is slow or blocked by a VPN.", apps: everywhere),
            Change(text: "Schedule requests now use browser-friendly headers, a backup ESPN address, and gentle batching, and automatically fall back to official NBA/NHL/MLB schedules or your TV guide when ESPN can't be reached (with a quiet notice when live scores are unavailable).", apps: everywhere),
            Change(text: "Fixed 4K and network matching so channels whose name or TV guide shows a different game or sport (like an NFL game during an NBA game) are never listed on the wrong game card.", apps: everywhere),
        ], titleApps: everywhere),
        Release(version: "3.93", date: "2026-12-14", time: "12:28", title: "Fixed time bar on Live TV guide", changes: [
            Change(text: "Pinned the time bar at the top of the Live TV guide so it stays visible while you scroll down through channels.", apps: tvAndroid),
        ], titleApps: tvAndroid),
        Release(version: "3.92", date: "2026-12-13", time: "17:27", title: "Persistent Clutch Alert with X dismiss & Settings auto-hide", changes: [
            Change(text: "Clutch Alert now stays on screen with live score updates until you watch it, dismiss it with the new X button, or the game stops being close (in full screen on TV, press Select to Watch or Right + Select to dismiss).", apps: everywhere),
            Change(text: "When you're in Settings, Clutch Alert only appears temporarily for 10 seconds so it never blocks settings panels.", apps: tvAndroid),
        ], titleApps: everywhere),
        Release(version: "3.91", date: "2026-12-13", time: "17:06", title: "Raptors 4K matching for home games only", changes: [
            Change(text: "Fixed the Raptors 4K rule so TSN 4K and Sportsnet 4K are only automatically promoted for Raptors home games, not away games.", apps: everywhere),
        ], titleApps: everywhere),
        Release(version: "3.90", date: "2026-12-13", time: "10:35", title: "Clean wake-up from sleep on Apple TV", changes: [
            Change(text: "Leaving the app or putting Apple TV to sleep now cleanly stops any live stream and resets HDR, so waking up later never leaves a dead black screen covering the purple gradient background.", apps: tv),
        ], titleApps: tv),
        Release(version: "3.89", date: "2026-12-12", time: "12:58", title: "Readable Live TV guide for short-clip channels", changes: [
            Change(text: "Channels packed with short clips (like 24/7 music videos) now show a single clean full-width Now & Next card in the Live TV guide instead of dozens of tiny unreadable slivers.", apps: tvAndroid),
        ], titleApps: tvAndroid),
        Release(version: "3.88", date: "2026-12-12", time: "12:56", title: "Smooth EPG return focus & rock-solid transparent/corner handoff on Apple TV", changes: [
            Change(text: "Fixed the Live TV selector briefly jumping from the category to the channel when pressing Back from full screen on Apple TV.", apps: tv),
            Change(text: "Fixed the video disappearing (neither transparent nor corner player showing) after switching from corner player back to full screen and pressing Back on Apple TV.", apps: tv),
        ], titleApps: tv),
        Release(version: "3.87", date: "2026-12-12", time: "11:46", title: "Snappier scrolling across Apple TV", changes: [
            Change(text: "Channel logos, team logos, and movie/TV show posters now download, shrink, and decode in the background with memory and disk caching so scrolling stays smooth.", apps: all),
            Change(text: "Isolated focus state in Live TV and Movies/TV Shows, made Sports score cards skip unnecessary redraws, and simplified Live TV guide cells for snappier scrolling on Apple TV.", apps: tv),
        ], titleApps: tv),
        Release(version: "3.86", date: "2026-12-12", time: "11:40", title: "No late display flicker & smooth EPG category focus on Apple TV", changes: [
            Change(text: "Apple TV now matches frame rate and HDR the instant a stream's video format is read during loading (removing the 2-second delay that caused a second black flicker after playback had already started).", apps: tv),
            Change(text: "Fixed the Live TV category selector briefly jumping up to the Filter bar while browsing or opening category folders on Apple TV.", apps: tv),
        ], titleApps: tv),
        Release(version: "3.85", date: "2026-12-12", time: "09:53", title: "Transparent Tips panels & cleaner HDR/frame-rate switching", changes: [
            Change(text: "Made Settings › Tips panels transparent (outline-only) in transparent player mode to match the rest of Settings.", apps: tvAndroid),
            Change(text: "Added a brief settle before SDR frame-rate matching on Apple TV so switching to a 4K HDR channel never triggers a double SDR → HDR display switch.", apps: tv),
        ], titleApps: tvAndroid),
        Release(version: "3.84", date: "2026-12-12", time: "09:20", title: "Transparent player fixes, streamlined Settings & smarter reliability dots", changes: [
            Change(text: "Fixed picking another channel while in transparent player mode on Apple TV so the background stream immediately switches to the new feed.", apps: tv),
            Change(text: "Made the bottom stream info banner completely transparent in transparent player mode.", apps: tvAndroid),
            Change(text: "Kept 3 score cards per row for NCAA and other sports; only Cricket and Fighting expand to 2 wider cards per row.", apps: tvAndroid),
            Change(text: "Reorganized Settings: removed General and Movies & Shows, moved Account after Tips with Channels & Guide refresh, moved Version to the top of Changelog, renamed Background player (On = Transparent, Off = Corner), put Clutch Alert in its own panel, and removed the auto-switch-on-stall option.", apps: tvAndroid),
            Change(text: "Movies and TV Shows tabs now appear automatically when your service includes them, with Clear Continue watching, press-and-hold per-title history reset, and Refresh list right inside each screen.", apps: tvAndroid),
            Change(text: "Capped Changelog to the most recent 25 updates for your device.", apps: everywhere),
            Change(text: "Reliability dots (red/yellow/green) now recover cleanly to green once a stream plays smoothly for 2+ minutes.", apps: everywhere),
        ], titleApps: everywhere),
        Release(version: "3.83", date: "2026-12-12", time: "00:48", title: "No HDR double-flicker & rock-solid Play/Pause hold toggle on Apple TV", changes: [
            Change(text: "Removed the early SDR reset when switching channels in transparent/corner mode on Apple TV: switching HDR10 → HLG now switches directly once instead of flickering twice, and HDR10 → HDR10 doesn't flicker at all.", apps: tv),
            Change(text: "Fixed holding Play/Pause in full screen sometimes failing to toggle into the corner/transparent player, and fixed the video occasionally disappearing (audio-only) after toggling back and forth.", apps: tv),
        ], titleApps: tv),
        Release(version: "3.82", date: "2026-12-12", time: "00:27", title: "Simplified HDR playback setting on Apple TV", changes: [
            Change(text: "Simplified Settings › Playback › Video & Diagnostics on Apple TV by combining the two HDR player options into one plain-English HDR playback toggle (On by default).", apps: tv),
        ], titleApps: tv),
        Release(version: "3.81", date: "2026-12-12", time: "00:15", title: "Full-screen history strip at bottom & metrics under resolution chips", changes: [
            Change(text: "Moved the recently watched channel history strip to the bottom of the full-screen overlay, with the playback stats panel directly underneath the resolution/fps chips on the top-right.", apps: tvAndroid),
        ], titleApps: tvAndroid),
        Release(version: "3.80", date: "2026-12-11", time: "22:25", title: "No HDR flicker on Apple TV & top-right playback stats box", changes: [
            Change(text: "Apple TV now keeps HDR active while an HDR stream stays playing in transparent or corner mode (only switching back to SDR when you stop or change channels), eliminating the black HDMI flicker when moving in and out of full screen.", apps: tv),
            Change(text: "Moved the full-screen playback stats box up to the top-right under the resolution/fps chips and made it larger and easier to read.", apps: tvAndroid),
        ], titleApps: tvAndroid),
        Release(version: "3.79", date: "2026-12-11", time: "21:05", title: "Live TV voice search auto-submit, category browsing & cleaner Sports/side menu", changes: [
            Change(text: "Removed the separate Live Now (4K) section on Sports so Live Now stays clean and uncluttered.", apps: everywhere),
            Change(text: "Apple TV's expanded left side menu in transparent mode now spans full height edge-to-edge to match Android TV.", apps: tv),
            Change(text: "Browsing categories in Live TV while search results are showing now automatically clears the search filter and opens the category.", apps: tvAndroid),
            Change(text: "Using voice dictation in the Live TV search box now automatically submits the search and jumps to the results once you finish speaking.", apps: tvAndroid),
        ], titleApps: everywhere),
        Release(version: "3.78", date: "2026-12-11", time: "20:45", title: "Hide future day tabs on Live Now and Live Now (4K)", changes: [
            Change(text: "The future-day schedule tabs on the Sports screen are now hidden when viewing Live Now or Live Now (4K), since those only show games live right now.", apps: everywhere),
        ], titleApps: everywhere),
        Release(version: "3.77", date: "2026-12-11", time: "20:42", title: "Snappier Apple TV scrolling & quick Sports schedule retry", changes: [
            Change(text: "Eliminated full-screen redraws on every remote swipe across Sports, Live TV, Settings, and Movies & TV Shows so fast Siri Remote scrolling feels instant.", apps: tv),
            Change(text: "Added a quarter-second settle delay to Settings and Movies & TV Shows sidebars (matching Android TV) so scrolling past categories doesn't rebuild the right-hand panel on every step.", apps: tv),
            Change(text: "If today's sports schedule fails to load on launch or wake (such as right after waking Apple TV), the app now retries in 10 seconds instead of waiting 5 minutes.", apps: [.mac, .tv, .ios]),
        ], titleApps: [.mac, .tv, .ios]),
        Release(version: "3.76", date: "2026-12-11", time: "16:28", title: "Live TV Favourites focus fix & readable expanded side menu", changes: [
            Change(text: "Fixed moving down onto the last channel in Live TV (such as the second channel in Favourites) immediately jumping focus back up to the first channel.", apps: tv),
            Change(text: "The expanded left side menu now uses a solid dark background in transparent mode so Sports/Live TV categories underneath don't bleed through and make the menu hard to read.", apps: tvAndroid),
        ], titleApps: tvAndroid),
        Release(version: "3.75", date: "2026-12-11", time: "13:12", title: "Smoother, faster scrolling on Apple TV", changes: [
            Change(text: "Removed the animated 4K blur shadow on focused rows and cards (replaced with a crisp focus border) so sliding fast across the Siri Remote touchpad stays responsive at 60 fps.", apps: tv),
            Change(text: "Live TV guide rows now measure timeline width once per screen instead of per row, cache sport colours, and avoid GPU greyscale filter passes on ended shows.", apps: tv),
            Change(text: "Swiping between score cards on Sports no longer triggers redraws of the sports sidebar.", apps: tv),
        ], titleApps: tv),
        Release(version: "3.74", date: "2026-12-11", time: "12:25", title: "Press Back for transparent player, hold Back for corner player", changes: [
            Change(text: "In full screen, pressing Back opens the transparent full-screen player by default, while holding Back (or holding Play/Pause on Apple TV) shrinks straight to the corner player.", apps: tvAndroid),
            Change(text: "Settings › Playback › Viewing now has Transparent player by default to swap the short press and hold behaviour if you prefer the corner player by default.", apps: tvAndroid),
        ], titleApps: tvAndroid),
        Release(version: "3.73", date: "2026-12-11", time: "01:22", title: "Dynamic score cards, outline Settings panels & transparent browse default", changes: [
            Change(text: "Sports with long team names or long scores (like cricket) now use wider 2-card rows and wrap long team names cleanly so names like South Africa Women aren't cut off.", apps: tvAndroid),
            Change(text: "Browse over full-screen video is now enabled by default on TV.", apps: tvAndroid),
            Change(text: "Settings panels now show a crisp outline without a tinted fill when transparent browse mode is on (keeping filled panels when using the corner mini player), with bolder centered headers and dedicated panels for Hidden categories.", apps: tvAndroid),
        ], titleApps: tvAndroid),
        Release(version: "3.72", date: "2026-12-11", time: "00:45", title: "True transparent browse mode & Settings scroll polish", changes: [
            Change(text: "In Browse over full-screen video mode, Sports score cards, Live TV guide rows, the expanded side rail, Settings panels and the bottom now-playing bar are now all genuinely semi-transparent over the live video.", apps: tvAndroid),
            Change(text: "Page content now stops cleanly above the bottom now-playing bar so scrolling panels, score cards and guide rows never bleed behind it.", apps: tvAndroid),
            Change(text: "Fixed Settings scrolling back up to the top of a section cutting off panel headings like Viewing.", apps: tvAndroid),
        ], titleApps: tvAndroid),
        Release(version: "3.71", date: "2026-12-11", time: "00:10", title: "Transparent browse mode, flipped overlay & grouped settings", changes: [
            Change(text: "New Settings › Playback › Viewing option: Browse over full-screen video — keeps the stream playing full screen behind a semi-transparent overlay while you browse instead of shrinking to the corner player.", apps: tvAndroid),
            Change(text: "Full-screen overlay flipped to the top: channel info now sits at the top with recent streams directly underneath so bottom game scorebugs stay visible.", apps: tvAndroid),
            Change(text: "Playback stats panel is smaller, semi-transparent, and sits cleanly in the bottom-right corner; incoming bitrate now uses a smoother 6-second rolling average instead of flashing 0.0 Mb/s between buffer bursts.", apps: everywhere),
            Change(text: "Settings › Playback and General options are now grouped into clean panels (Viewing, Multiview, Video & Diagnostics).", apps: tvAndroid),
            Change(text: "Picking a channel now always opens in the corner/mini player first, and a second click opens full screen (removed the old Full screen when you pick a channel toggle).", apps: everywhere),
            Change(text: "Renamed the 4K Sports category to Live Now (4K).", apps: everywhere),
        ], titleApps: everywhere),
        Release(version: "3.70", date: "2026-12-10", time: "23:15", title: "Live (4K) label & top-sport startup focus", changes: [
            Change(text: "Renamed the 4K category on Sports to Live (4K).", apps: everywhere),
            Change(text: "Sports now starts and stays on the top sport while schedules load on TV, instead of locking onto an empty sport that happened to focus first.", apps: tvAndroid),
        ], titleApps: everywhere),
        Release(version: "3.69", date: "2026-12-10", time: "14:30", title: "Live Now & 4K on Sports, cricket & game-screen fixes", changes: [
            Change(text: "Sports now has two new categories at the top whenever games are live: Live Now (all live games across every sport, grouped by league) and 4K (all live games with a 4K stream, grouped by league).", apps: everywhere),
            Change(text: "Multi-day cricket matches (and live games running past their usual length) now match live TV guide entries like Sky Sport 4K.", apps: everywhere),
            Change(text: "Game screen feeds without live guide info now use the full row width for the channel name, and long cricket scores sit cleanly under the team name on TV score cards so names aren't cut off.", apps: tvAndroid),
            Change(text: "When a TV box's hardware decoder can't keep up with a 4K H.264 50/60 fps stream (healthy buffer, heavy frame drops), the app now shows a brief notice suggesting an HEVC 4K or 1080p feed.", apps: android),
        ], titleApps: everywhere),
        Release(version: "3.68", date: "2026-12-10", time: "13:15", title: "Lighter schedules, faster matching & polish", changes: [
            Change(text: "Lower memory use and faster stream matching on large playlists: the NBA broadcast schedule streams only today's dates instead of loading the whole season into memory, and matching avoids repeated allocations.", apps: android),
            Change(text: "Faster stream matching and smoother Movies & TV Shows catalog loading; NFL RedZone no longer appears on future day tabs.", apps: all),
            Change(text: "iPhone/iPad: hiding or unhiding a sport in Settings refreshes scores right away, and the iPad mini player stays visible on Movies and TV Shows.", apps: ios),
            Change(text: "Mac: the pop-out player closes cleanly when Multiview starts, background progress timers pause behind full screen, notice banners don't clear early, and switching to a future day leaves Finished cleanly.", apps: mac),
        ], titleApps: everywhere),
        Release(version: "3.67", date: "2026-12-10", time: "12:55", title: "Steadier playback, guide & Top Shelf fixes", changes: [
            Change(text: "Fixed a thread-safety crash risk when loading sports schedules and logging connections, and moved channel-list saving/loading off the main thread so large playlists don't hitch.", apps: all),
            Change(text: "Smarter guide updates no longer loop full downloads every 15 minutes on short-window guides, keep overlapping guide refreshes from clobbering each other, and hash account details in saved preferences.", apps: all),
            Change(text: "Slower movies and episodes now have time to connect before failing, pause cleanly without extra redraws, and resume accurately; Stalker portals no longer block background tasks.", apps: all),
            Change(text: "Sports' future day tabs stay cached between redraws and stay accurate past the 5 AM day rollover; switching accounts now cancels and clears everything from the old account.", apps: all),
            Change(text: "iPhone/iPad: backgrounding or locking the phone while Chromecasting no longer interrupts cast state or starts a duplicate local stream on return, and muted multiview tiles stay muted when falling back to VLC.", apps: ios),
            Change(text: "Apple TV: Top Shelf now decodes logos at thumbnail size in small batches to stay comfortably inside memory limits on busy weekends, and Next episode is reachable even on episodes with one audio track and no subtitles.", apps: tv),
        ], titleApps: all),
        Release(version: "3.66", date: "2026-12-10", time: "12:35", title: "Faster Live TV, steadier playback and guide fixes", changes: [
            Change(text: "Better 1-connection protection: rapid channel flipping keeps the brief close cooldown, unstable stream reconnects back off cleanly instead of fighting the freeze watcher, and opening a movie while already connected to a Chromecast no longer opens a second stream on the phone first.", apps: android),
            Change(text: "Smoother Live TV and Settings on slower TV boxes: guide rows no longer re-measure or re-colour on every D-pad move, What's new loads lazily, and background minute timers pause during multiview.", apps: android),
            Change(text: "Fixed Movies & Shows › Refresh lists not reloading, M3U playlists downloading twice on sign-in, M3U background guide updates, and guide refreshes accidentally skipping scheduled channel-list updates.", apps: android),
            Change(text: "Sports' future day tabs now update right away when hiding or showing sports/leagues and stay accurate past the 5 AM day rollover; background guide checks avoid loading large files when nothing is due.", apps: android),
        ]),
        Release(version: "3.65", date: "2026-12-10", time: "09:40", title: "Full week on Sports, steady side menu", changes: [
            Change(text: "Sports day tabs now show Today plus the next six days (a full week ahead), scrolling cleanly when needed.", apps: everywhere),
            Change(text: "Opening a game from Sports or going back to the scores no longer briefly flashes the side menu open.", apps: tvAndroid),
        ], titleApps: tvAndroid),
        Release(version: "3.64", date: "2026-12-09", time: "20:20", title: "Next days on Sports, parental PIN, Clutch Alert", changes: [
            Change(text: "Sports has day tabs above the scores: Today (as before), then the next two days (like \"Thu 10th\" and \"Fri 11th\") with each game's start time. Their streams show up on the day.", apps: everywhere),
            Change(text: "Parental PIN: turning Adult content on in Settings › Hidden now asks for a PIN. It's 0000 until you change it with Parental PIN › Change.", apps: everywhere),
            Change(text: "Clutch Alert: while you watch, a small banner when another game in one of your favourite sports (NBA and NFL if you have none) is close near the end, like a 5-point game in the last 5 minutes. Press OK in full screen to switch to it. It goes away by itself after 20 seconds; Settings › Playback turns it off.", apps: tv),
            Change(text: "Clutch Alert: while you watch, a small banner when another game in one of your favourite sports (NBA and NFL if you have none) is close near the end, like a 5-point game in the last 5 minutes. Tap Watch to switch to it, or ✕. It goes away by itself after 20 seconds; Settings › Playback turns it off.", apps: ios),
            Change(text: "Clutch Alert: while you watch, a small banner when another game in one of your favourite sports (NBA and NFL if you have none) is close near the end, like a 5-point game in the last 5 minutes. Click Watch to switch to it. It goes away by itself after 20 seconds; Settings › Playback turns it off.", apps: mac),
            Change(text: "Clutch Alert: while you watch, a small banner when another game in one of your favourite sports (NBA and NFL if you have none) is close near the end, like a 5-point game in the last 5 minutes. On a TV, press OK in full screen to switch to it; on a phone, tap Watch. It goes away by itself after 20 seconds; Settings › Playback turns it off.", apps: android),
        ]),
        Release(version: "3.63", date: "2026-12-09", time: "20:15", title: "Smarter guide updates", changes: [
            Change(text: "The guide updates when it's actually running low, instead of at fixed times every 6 hours: when most channels have under 3 hours of listings left, or under 5 hours while nothing is playing, so it usually happens quietly before you need it. It now keeps 12 hours ahead.", apps: everywhere),
            Change(text: "Every hour the app asks your provider whether its guide has changed. If it hasn't, nothing is downloaded, so frequent checks cost almost nothing. Providers that can't answer that question just get the update when the guide runs low.", apps: everywhere),
            Change(text: "Channels that show no information now fill in on their own: the app asks your provider for just that channel's next few programmes. Works with Xtream logins; M3U playlists and Stalker portals don't offer it.", apps: everywhere),
            Change(text: "A guide download that finds nothing new no longer redraws the guide, and only the channels whose programmes changed are updated.", apps: everywhere),
            Change(text: "The guide also stays fresh while the app is closed: Android checks it every couple of hours in the background, so opening the app finds today's listings.", apps: android),
            Change(text: "The guide check runs as soon as you open the app or come back to it (Apple TV and iPhone/iPad don't let apps work in the background).", apps: tvIOS),
        ]),
        Release(version: "3.62", date: "2026-12-08", time: "12:20", title: "Arena Night on Mac, films on Chromecast", changes: [
            Change(text: "The Mac gets the new look too: a deep night background with a purple glow, purple-tinted panels, and an orange-to-pink fill on the sport, league, category or row you've picked. Every screen keeps its layout.", apps: mac),
            Change(text: "Movies and episodes play on a Chromecast: tap the Cast button on the film player. The film moves to the TV where you were and the controls drive it there; disconnect and it carries on here. Episodes continue on the TV.", apps: ios),
            Change(text: "Movies and episodes keep playing in Picture in Picture: the new button on the film player, or swipe up to leave the app while one plays. Works for films in mp4, m4v or mov (most providers' films); mkv and avi films play as before, without it.", apps: ios),
        ]),
        Release(version: "3.61", date: "2026-12-08", time: "11:40", title: "Hide SD streams moved to Hidden", changes: [
            Change(text: "The Hide SD streams switch now lives in Settings › Hidden, next to Adult content, instead of Playback or General.", apps: everywhere),
        ]),
        Release(version: "3.60", date: "2026-12-08", time: "10:45", title: "Arena Night colours on phones and tablets", changes: [
            Change(text: "The TV's new look comes to phones and tablets: a deep night background with a purple glow, purple-tinted panels and settings, and an orange-to-pink fill on the sport, league, category or settings section you've picked. Every screen keeps its layout.", apps: iosAndroid),
        ]),
        Release(version: "3.59", date: "2026-12-08", time: "00:35", title: "Arena Night colours on the TV", changes: [
            Change(text: "A new look on the TV: a deep night background with a purple glow, purple-tinted panels, an orange-to-pink highlight on the tab, sport or category you're on, and a soft glow around whatever has focus. Every screen keeps its layout.", apps: tvAndroid),
        ]),
        Release(version: "3.58", date: "2026-12-08", time: "00:25", title: "Side menu Connections and Version lined up", changes: [
            Change(text: "In the open side menu, Connections and Version now line up with the tabs above them: icons in one column, names in another.", apps: tvAndroid),
        ]),
        Release(version: "3.57", date: "2026-12-08", time: "00:15", title: "True frame rates", changes: [
            Change(text: "Frame rate badges show the true rate again, like 59.94 or 29.97 fps, instead of rounding to 60 or 30, so you can tell those channels apart.", apps: everywhere),
        ]),
        Release(version: "3.56", date: "2026-12-07", time: "23:55", title: "Back closes folders in Movies and TV Shows", changes: [
            Change(text: "Movies and TV Shows: Back closes the folder you're in and lands on it, the same as the Live TV categories. With no folder open, Back works as before.", apps: tvAndroid),
        ]),
        Release(version: "3.55", date: "2026-12-07", time: "23:20", title: "Open side menu names Connections and Version", changes: [
            Change(text: "When the side menu opens, Connections and Version now show their names beside their icons. When an update is out it says so there: Update to (version), then Downloading and Install update.", apps: android),
            Change(text: "When the side menu opens, Connections and Version now show their names beside their icons, and Update to (version) when a newer one is out.", apps: tv),
        ]),
        Release(version: "3.54", date: "2026-12-07", time: "23:10", title: "The EPG tab is now called Live TV", changes: [
            Change(text: "The EPG tab is now called Live TV, in the menu, Tips and Settings.", apps: everywhere),
        ]),
        Release(version: "3.53", date: "2026-12-07", time: "23:05", title: "No black flash leaving full screen", changes: [
            Change(text: "Leaving full screen for the mini player no longer flashes black on some 60 fps channels (ones that are really 59.94). The TV now keeps its refresh rate, as it already did for other channels; only HDR still switches back.", apps: tv),
            Change(text: "Playback stats panel: a new line for the video itself (H.264 or HEVC, bit depth, exact size, interlaced or not, the exact frame rate) and which player is playing it.", apps: tv),
        ]),
        Release(version: "3.52", date: "2026-12-07", time: "22:50", title: "No black flash leaving full screen, more video stats", changes: [
            Change(text: "Leaving full screen for the mini player no longer flashes black on some 60 fps channels (ones that are really 59.94). The TV now stays at its refresh rate, as it already did for other channels.", apps: android),
            Change(text: "Playback stats panel: new lines for the video itself (H.264 or HEVC, its profile, exact size, and the frame rate the stream claims) and the frame rate actually being decoded beside the screen's refresh rate, to two decimals (59.94 vs 60).", apps: android),
        ]),
        Release(version: "3.51", date: "2026-12-07", time: "22:45", title: "More games on the Top Shelf", changes: [
            Change(text: "The Top Shelf now shows several rows: your favourite sports' games first, then a row for each other sport with games live right now, like NFL football.", apps: tv),
        ]),
        Release(version: "3.50", date: "2026-12-07", time: "22:25", title: "Top Shelf games open full screen", changes: [
            Change(text: "Picking a game on the Top Shelf now plays its first stream full screen. Back from it lands on that stream in the game's list.", apps: tv),
        ]),
        Release(version: "3.49", date: "2026-12-07", time: "21:55", title: "TSN 4K at the top for Raptors games", changes: [
            Change(text: "On a Raptors game that TSN or Sportsnet is showing, their 4K channels now sit in the 4K section at the top instead of folded away under local and likely channels, unless the 4K channel's guide shows another sport.", apps: all),
            Change(text: "TSN 4K and Sportsnet 4K channels stay on a game that's on the network's 4K schedule (like Raptors home games), even when the 4K channel's guide shows something else.", apps: all),
        ]),
        Release(version: "3.48", date: "2026-12-07", time: "21:40", title: "Opens on the top sport", changes: [
            Change(text: "Opening the app now lands on the top sport on the Sports page, with its games beside it, instead of the menu on the left.", apps: tv),
        ]),
        Release(version: "3.47", date: "2026-12-07", time: "21:10", title: "Top Shelf opens on the game's streams", changes: [
            Change(text: "Opening a game from its Top Shelf score card now lands on the game's first stream, playing in the corner, instead of the menu on the left.", apps: tv),
        ]),
        Release(version: "3.46", date: "2026-12-07", time: "21:10", title: "Other sports off a game's streams, take two", changes: [
            Change(text: "A game's streams now check what each channel is showing right now (or at the start, for a game later on), so a channel showing another sport is left out even when something else was on before it, like 4K Sky Sports channels showing NFL football during a Heat v Pacers NBA game.", apps: all),
        ]),
        Release(version: "3.45", date: "2026-12-07", time: "20:55", title: "No other sports on a game's streams", changes: [
            Change(text: "A game's streams no longer list channels whose guide shows another sport at that time, like 4K Sky Sports channels showing NFL football on a Heat v Pacers NBA game.", apps: all),
        ]),
        Release(version: "3.44", date: "2026-12-07", time: "18:20", title: "Stalker portal login", changes: [
            Change(text: "Sign in with a Stalker portal (the portal address and MAC address a provider gives for a MAG box): pick Stalker portal on the sign-in or Add account screen, or send it from your phone. Channels and the portal's own guide load as usual; films and series from a portal aren't shown yet. Settings › Account shows part of the MAC and the expiry date.", apps: all),
            Change(text: "In the guide, what's on right now pops out in full colour with a bright title, while shows that are still to come are dimmer and shows that have ended stay as full blocks in grey, so you can see at a glance what's live.", apps: all),
            Change(text: "On the Sports page, a sport with only one league showing now gets the same league logo, name and divider line above its games as sports with several leagues.", apps: tv),
            Change(text: "The MAC portal login is now called Stalker portal, the name providers usually use.", apps: android),
        ], titleApps: all),
        Release(version: "3.43", date: "2026-12-07", time: "14:50", title: "League heading with one league", changes: [
            Change(text: "On the Android TV Sports page, a sport with only one league showing now gets the same league logo, name and divider line above its games as sports with several leagues.", apps: android),
        ]),
        Release(version: "3.42", date: "2026-12-07", time: "14:40", title: "Ended shows in grey", changes: [
            Change(text: "In the TV guide, shows that have already ended now stay as full blocks in grey instead of fading into the background, so the guide no longer looks empty before the current time.", apps: android),
        ]),
        Release(version: "3.41", date: "2026-12-07", time: "12:45", title: "Live shows stand out in the guide", changes: [
            Change(text: "In the TV guide, what's on right now pops out in full colour with a bright title and a light edge, while shows that have ended or are still to come are dimmer, so you can see at a glance what's live.", apps: android),
        ]),
        Release(version: "3.40", date: "2026-12-07", time: "09:10", title: "Multiview on phones, cast films", changes: [
            Change(text: "Multiview on Android phones and tablets: while something plays, hold a game card or a channel and pick Watch alongside. Upright the streams sit one under the other, sideways side by side or 2×2. Tap a stream to hear it, hold it for its other streams, Replace, Add another or Remove; Add stream adds more, up to your plan's number of connections (at most four). Done keeps the one you hear in the player at the top. Settings › Playback can turn it off.", apps: android),
            Change(text: "Movies and episodes play on a Chromecast: tap the Cast button on the film player. The film moves to the TV where you were, the phone shows its controls (pause, skip, seek, next episode), and stopping the cast carries on on the phone from the same spot. Your place is saved as it plays.", apps: android),
            Change(text: "Movies and episodes keep playing in picture in picture: the new button on the film player, or leave the app while one plays (Android 12 and up).", apps: android),
        ]),
        Release(version: "3.39", date: "2026-12-07", time: "02:50", title: "Faster and smoother", changes: [
            Change(text: "Lite mode is gone: the app is now quick enough on Fire TV, Chromecast and Google TV without it. Logos, live scores, the corner player and later games are always on.", apps: android),
            Change(text: "Smoother on slower TVs: the Sports tab, the EPG and channel lists do less work as you move around, the hidden EPG no longer redraws each minute, and adult-content filtering and grouping run in the background.", apps: android),
            Change(text: "Live scores download only the leagues with a game on or about to start each minute (the rest every 5 minutes), and a league that fails to load keeps its last scores.", apps: android),
            Change(text: "Movies & Shows search runs in the background, so typing never stutters.", apps: android),
            Change(text: "The now-playing bar's programme and progress move on each minute.", apps: android),
            Change(text: "Fewer redraws while a stream plays and while the guide downloads; game screens and the Sports tab work out their lists once instead of many times.", apps: all),
            Change(text: "Team and channel logos that failed to load (for example as the device woke up) are tried again after a few minutes instead of staying blank.", apps: all),
        ], titleApps: [.mac, .tv, .ios, .android]),
        Release(version: "3.38", date: "2026-12-07", time: "02:45", title: "Sports tab, side menu names, tidier Tips", changes: [
            Change(text: "The Home tab is now called Sports.", apps: everywhere),
            Change(text: "On TV, the side menu opens while you're on it, showing each tab's name (Sports, EPG, Movies, TV Shows, Settings) next to its icon, and folds back to icons when you move into the page.", apps: tvAndroid),
            Change(text: "On TV, Settings › Tips moves a whole panel at a time instead of line by line.", apps: tvAndroid),
            Change(text: "Settings › Tips only lists buttons your remote has: on a Chromecast or Google TV Streamer (no Play/Pause button) it shows holding select on the video to stop it instead. Press Play/Pause or channel up/down once on another remote and their tips appear.", apps: android),
            Change(text: "On iPad, Tips no longer mention turning the phone sideways.", apps: ios),
            Change(text: "Settings › Hidden › \"Hide adult content\" is now \"Adult content\": off (the default) hides it, on shows it. Your choice carries over.", apps: everywhere),
            Change(text: "Auto-Group in the EPG, Movies and TV Shows is now called Group Categories.", apps: everywhere),
        ], titleApps: tvAndroid),
        Release(version: "3.37", date: "2026-12-07", time: "02:05", title: "Smooth turning on iPhone", changes: [
            Change(text: "Turning the phone sideways or back no longer stretches the picture for a moment: it grows or shrinks evenly with the turn, and full screen is simply there once the phone is sideways instead of sliding up after.", apps: ios),
        ]),
        Release(version: "3.36", date: "2026-12-06", time: "22:44", title: "Multiview: up to 4 streams", changes: [
            Change(text: "Multiview holds up to four streams: two side by side, three or four in a 2×2 grid. Add stream opens recently watched streams, live games, favourite channels and every channel category; your pick joins as a new tile and nothing else closes. Your plan's connection limit still applies.", apps: all),
            Change(text: "Hold select on a tile: another stream of its game, Replace with any game or channel, Add another stream, or Remove tile. With three or four, Remove takes out just that tile and the rest play on.", apps: tv),
            Change(text: "Right-click a tile (press and hold on iPhone and iPad) to replace it with any game or channel, add another, or remove it; with three or four, the rest play on.", apps: macIOS),
            Change(text: "Multiview uses nearly the whole screen: no title or key hints, only a thin gap between streams, each tile's channel and quality on its video, and Add stream a small button at the bottom (with three tiles, the empty fourth spot).", apps: tv),
            Change(text: "Every stream you watch in multiview goes into your recently watched list, so you can flip back to any of them after leaving multiview. Hold one of your recently watched streams (right-click on Mac) to watch it alongside the one playing.", apps: all),
        ]),
        Release(version: "3.35", date: "2026-12-06", time: "22:35", title: "Movies & TV Shows on Apple", changes: [
            Change(text: "New Movies and TV Shows tabs (when your account has them): films and series from your provider in tidy folders (Genres, Countries › country › languages, Streaming services, 4K & 3D, Sports), A–Z, with Search and Continue watching on top. Auto-Group turns the folders off.", apps: all),
            Change(text: "Hold select (right-click on Mac) on a category to add it to Favourites, move it to another folder or hide it; Settings › Hidden brings hidden ones back.", apps: all),
            Change(text: "The film player picks up where you left off, skips back 10 s and forward 30 s, lets you choose the sound and subtitles, and plays the next episode by itself.", apps: all),
            Change(text: "Settings › Movies & Shows: turn the tabs off, clear Continue watching, or refresh the lists.", apps: all),
        ]),
        Release(version: "3.34", date: "2026-12-06", time: "22:14", title: "Apple apps catch up: channel folders, accounts, Home", changes: [
            Change(text: "EPG folders now work out each category's country the same way for any provider, like on Android: two- and three-letter codes (BIH, ARG, GER…), country names, flags and codes without a separator (USA NBA). Countries like Bosnia and Argentina go under Country › Foreign, and USA gets its own Country folder.", apps: all),
            Change(text: "Sports is tidier: PPV has its own folder (and is never under Country), other countries' sports sit together under Sports › International, and sports categories in Spanish, Portuguese and other languages are recognised.", apps: all),
            Change(text: "A category with a flag in its name goes to that flag's country: 🇦🇷 is Argentina, not Arabic.", apps: android),
            Change(text: "The Home tab's icon is now a court instead of a house, so it reads as games and scores.", apps: tvIOS),
            Change(text: "Home no longer has a league menu beside the sports: a sport shows all its leagues one under the other, each set apart by a faint line with its logo and name in the middle. To hide a league, hold select on one of its score cards (Settings › Hidden brings it back).", apps: tv),
            Change(text: "Settings › Account shows each saved account in its own panel: the one that's on with its details, Edit and Sign out, and each other one with Switch to this account and Remove.", apps: all),
        ]),
        Release(version: "3.33", date: "2026-12-06", time: "19:26", title: "EPG remembers the channel you flipped to", changes: [
            Change(text: "EPG: after flipping channels with up/down in full screen, Back now lands on the channel you were just watching, even when it's far down the list, instead of the one you first opened.", apps: tvAndroid),
        ]),
        Release(version: "3.32", date: "2026-12-06", time: "19:22", title: "No EPG status in the side panel", changes: [
            Change(text: "The side panel no longer shows \"EPG…\" while the guide refreshes; only the connections stay at the bottom. The refresh still shows in the now-playing bar and Settings › Updates.", apps: tvAndroid),
        ]),
        Release(version: "3.30", date: "2026-12-06", time: "17:17", title: "Playback stats in one clear panel", changes: [
            Change(text: "Playback stats on screen (Settings › Playback) are bigger and bolder, in their own darker panel at the top right with a thin edge, so the incoming Mb/s is easy to read like on Apple TV.", apps: android),
            Change(text: "The grey decoder and sound line at the bottom left of full screen is gone: the decoder, screen Hz, sound and sound gaps are now in the stats panel, which only shows with Playback stats on screen turned on.", apps: android),
        ]),
        Release(version: "3.29", date: "2026-12-06", time: "17:14", title: "Full screen when you pick a channel", changes: [
            Change(text: "With nothing playing, a channel or stream you pick now opens straight in full screen. Turn it off in Settings › Playback › Full screen when you pick a channel to start in the mini player instead.", apps: [.tv, .ios, .android]),
            Change(text: "While the mini player plays, a new channel or stream you pick replaces it there instead of going full screen. Pick the one that's playing again for full screen.", apps: tvAndroid),
        ], titleApps: [.tv, .ios, .android]),
        Release(version: "3.28", date: "2026-12-06", time: "17:10", title: "No EPG time in the side panel", changes: [
            Change(text: "The side panel no longer shows when the EPG was last refreshed; it only shows \"EPG…\" while it refreshes. Settings › Updates still has the time.", apps: tvAndroid),
            Change(text: "The EPG refresh button at the top is just \"EPG ⟳\" now, without the time. Settings › Updates still has it.", apps: mac),
            Change(text: "Home's refresh button says \"Refresh\" instead of the last update time.", apps: android),
        ]),
        Release(version: "3.27", date: "2026-12-06", time: "16:55", title: "Shorter category names", changes: [
            Change(text: "Movies and TV Shows drop the word the tab already says from category names, with the dashes around it: \"Series-Action\" shows as Action, \"Kurdish Movies\" as Kurdish, \"Movies - Brazil\" as Brazil. Folders still sort by the full names, and the A–Z order follows the shorter ones.", apps: android),
            Change(text: "TV Shows: \"Server 1 NEW\" goes in the Server folder with Server 1, 2 and 3. \"Netherland Series\" goes under Countries › Netherlands, \"Ramadan Series\" under Countries › Arabic, and \"Series-News\" under Genres.", apps: android),
        ]),
        Release(version: "3.26", date: "2026-12-06", time: "16:50", title: "One switch for adult content", changes: [
            Change(text: "Settings › Hidden › Hide adult content: one switch that hides or shows every adult category and channel in the EPG, game streams and search. It's on to start with. Adult categories that had been put in Hidden automatically go back out of that list, since the switch covers them now.", apps: all),
            Change(text: "Settings › Hidden › Hide adult content: one switch that hides or shows every adult category and channel in the EPG, game streams and search, and adult movie and series categories in Movies and TV Shows (it replaces the switch that was in Movies & Shows). Adult categories that had been put in Hidden automatically go back out of that list, since the switch covers them now.", apps: android),
        ]),
        Release(version: "3.25", date: "2026-12-06", time: "16:45", title: "A guide icon for the EPG tab", changes: [
            Change(text: "The EPG tab's icon is now a list, like a TV guide, instead of a television.", apps: everywhere),
        ]),
        Release(version: "3.24", date: "2026-12-06", time: "16:40", title: "Top Shelf follows your sports", changes: [
            Change(text: "Top Shelf: shows your favourite sports' games when one of them is live. If none is, it shows the first sport in your order that has a live game. With nothing live anywhere, it shows a card for each sport (favourites starred) that opens that sport on Home. Hidden sports and leagues stay out. Open Courtside once after updating so the Top Shelf learns your favourites.", apps: tv),
        ]),
        Release(version: "3.23", date: "2026-12-06", time: "16:21", title: "Connection check back for multiview", changes: [
            Change(text: "Watch alongside checks again that a connection is free before opening the second stream, as it did before 3.19. Only the iPhone skips that check, because the provider's count can be wrong there.", apps: macTV),
        ]),
        Release(version: "3.22", date: "2026-12-06", time: "16:14", title: "A sorting dictionary for movie categories", changes: [
            Change(text: "Movies and TV Shows sort their categories with a built-in dictionary (19 KB) of countries, languages and their spellings, film industries (Bollywood, Nollywood…), genres in many languages (Acción, Kung-Fu, Anime…), sports, leagues and fight brands (WWE, UFC, boxing…) and streaming services. Sports now come before countries, so \"Indian Cricket\" is in Sports.", apps: android),
            Change(text: "Hold select on a category › Move to folder: put it in Genres, Sports, Streaming services, 4K & 3D, a country, or no folder. It's remembered for that provider; Sort automatically undoes it.", apps: android),
        ]),
        Release(version: "3.21", date: "2026-12-06", time: "16:10", title: "Sign in with a MAC portal", changes: [
            Change(text: "A third way to sign in, beside Xtream Codes and M3U: MAC portal (the Stalker / Ministra portals that MAG-style boxes use). Enter the portal address and the box's MAC address, on the TV, the phone or the phone setup page. Channels, the portal's own guide and Home work as usual; each channel asks the portal for a fresh stream link as it opens.", apps: android),
            Change(text: "MAC portals don't report connections (most allow one stream at a time), and their films and series aren't read yet. Some portals only accept real MAG boxes.", apps: android),
        ]),
        Release(version: "3.20", date: "2026-12-06", time: "15:37", title: "Movie categories A–Z", changes: [
            Change(text: "Movies and TV Shows: folders and categories are listed together A–Z by the name you see (favourites still first), inside folders too.", apps: android),
            Change(text: "Anime categories go in Genres, not Countries › Japan.", apps: android),
            Change(text: "A Sports folder for wrestling, fights and other sports films and shows (WWE, UFC, boxing…), read the same way as the EPG's sports. Kung-fu categories go in Genres.", apps: android),
        ]),
        Release(version: "3.19", date: "2026-12-06", time: "15:36", title: "Watch alongside opens straight away", changes: [
            Change(text: "While channels or the EPG refresh, only the orange bar shows above the tabs: no more \"Refreshing EPG\" text over the chips or at the top of Home.", apps: ios),
            Change(text: "Watch alongside opens the second stream straight away on any account with 2 or more connections, instead of waiting for the provider's count of connections in use, which can stay at 2 of 2 while only one stream plays.", apps: all),
        ], titleApps: [.mac, .tv, .ios]),
        Release(version: "3.18", date: "2026-12-06", time: "15:35", title: "Score cards on the Top Shelf", changes: [
            Change(text: "Top Shelf: each game is now a tall score card instead of a team logo: the status (live clock, start time or Final) at the top, both teams with their logos, records and scores, and the network at the bottom. Live games come first.", apps: tv),
        ]),
        Release(version: "3.17", date: "2026-12-06", time: "15:25", title: "Opens again on TVs", changes: [
            Change(text: "Fixed: after updating to 3.13–3.16, Courtside closed as soon as it opened on Android TV.", apps: android),
        ]),
        Release(version: "3.16", date: "2026-12-06", time: "15:35", title: "Multiview streams in your history", changes: [
            Change(text: "Every stream you watch in multiview goes into your recently watched list (full screen, centre button), so you can flip back to any of them after leaving multiview.", apps: android),
            Change(text: "Hold the centre button on a recently watched stream to watch it alongside the one playing. In multiview, Add stream and Replace with list your recently watched streams first.", apps: android),
        ]),
        Release(version: "3.15", date: "2026-12-06", time: "15:03", title: "Smarter movie folders, Auto-Group", changes: [
            Change(text: "Movies and TV Shows: a category goes in Countries whenever its name mentions any country or language, anywhere (\"Movies India\", \"Movies Spanish\", \"Jordan Series\", \"South Korea Drama\"). The names come from the device's own list of every country and language, so no provider needs its own rules.", apps: android),
            Change(text: "Countries now always includes a provider's Spanish, Arabic or other non-English categories, even when most of the provider is in that language. Names like \"Disney+ Movies\" now land in Streaming services.", apps: android),
            Change(text: "Categories that share a name get a folder of their own, worked out from the names: \"Server 1\", \"Server 2\", \"Server 3\" → Server; three or more starting with the same word (\"Marvel Heroes\", \"Marvel Collection\"…) → Marvel.", apps: android),
            Change(text: "An Auto-Group switch at the top of Movies and TV Shows, like the EPG's: off lists every category A–Z (favourites still first).", apps: android),
        ]),
        Release(version: "3.14", date: "2026-12-06", time: "15:00", title: "Bigger multiview tiles", changes: [
            Change(text: "Multiview uses nearly the whole screen: no title bar or key hints, and only a thin gap between streams. Each tile shows its channel and quality on the video, and Add stream is a small button at the bottom (with three tiles, the empty fourth spot).", apps: android),
        ]),
        Release(version: "3.13", date: "2026-12-06", time: "14:43", title: "Updates download by themselves", changes: [
            Change(text: "On TV, a new version downloads by itself again, and the update button at the bottom of the side menu turns orange with an install icon once it's ready: one press opens Android's install screen. It never downloads while a stream or film is playing; it waits until you stop watching.", apps: android),
        ]),
        Release(version: "3.12", date: "2026-12-06", time: "14:29", title: "Movie categories by country", changes: [
            Change(text: "Movies and TV Shows: Countries is now a folder of countries, each with its own categories (India › Hindi, Punjabi, Tamil…). Categories are placed by their language or country wherever it is in the name (\"Movies - Kannada\", \"TR - Diziler\", \"Series - KR\", \"Movies - Brazil\"), for movies and shows alike.", apps: android),
            Change(text: "Holding select on a category (press and hold on a phone) opens the same menu as in the EPG: Add to or Remove from Favourites, and Hide. Holding a folder can hide all of it. Hidden categories come back from Settings › Hidden.", apps: android),
        ]),
        Release(version: "3.11", date: "2026-12-06", time: "14:25", title: "Simpler Home", changes: [
            Change(text: "The Home tab's icon is now a court instead of a house, so it reads as games and scores.", apps: android),
            Change(text: "On TV, Home no longer has a league menu beside the sports (NBA, NCAA…): a sport shows all its leagues one under the other, each set apart by a faint line with its logo and name in the middle.", apps: android),
            Change(text: "To hide a league, hold select on one of its score cards (Settings › Hidden brings it back).", apps: android),
            Change(text: "While Home is loading, the highlight starts on the top sport instead of the bottom one.", apps: android),
        ]),
        Release(version: "3.10", date: "2026-12-06", time: "13:45", title: "Multiview: up to 4 streams", changes: [
            Change(text: "Multiview holds up to four streams: two side by side, three or four in a 2×2 grid. Add stream, under the tiles, opens a panel of live games, favourite channels and every channel category; your pick joins as a new tile and nothing else closes. Your plan's connection limit still applies (two at most on Lite devices).", apps: android),
            Change(text: "Hold select on a tile: Replace with another game or channel (the same browser), Add another stream, or Remove tile. With three or four, Remove takes out just that tile and the rest play on.", apps: android),
        ]),
        Release(version: "3.9", date: "2026-12-06", time: "13:25", title: "Instant EPG", changes: [
            Change(text: "Switching to the EPG from Home (or any tab) is now instant: the guide is built once, a few seconds after the channels load, and kept ready instead of being rebuilt every time you open it.", apps: android),
        ]),
        Release(version: "3.8", date: "2026-12-06", time: "13:20", title: "Tidier movie categories", changes: [
            Change(text: "Movies and TV Shows: like categories are grouped into folders (Genres, Countries & languages, Streaming services, 4K & 3D); select a folder to open it. The rest are sorted by name.", apps: android),
            Change(text: "Favourite categories stay at the top: hold select on one (press and hold on a phone) to add or remove it. New releases are favourites to start with.", apps: android),
            Change(text: "A thin line now separates Search from the categories.", apps: android),
        ]),
        Release(version: "3.7", date: "2026-12-06", time: "12:35", title: "Channels sorted for any provider", changes: [
            Change(text: "EPG folders now work out each category's country the same way for any provider: two- and three-letter codes (BIH, ARG, GER…), country names, flags and codes without a separator (USA NBA). Countries like Bosnia and Argentina go under Country › Foreign, and USA gets its own Country folder.", apps: android),
            Change(text: "Sports is tidier: PPV has its own folder (and is never under Country), other countries' sports sit together under Sports › International, and sports categories in Spanish, Portuguese and other languages are recognised.", apps: android),
            Change(text: "Settings › Account shows each saved account in its own panel: the one that's on with its details, Edit and Sign out, and each other one with Switch to this account and Remove.", apps: android),
        ]),
        Release(version: "3.6", date: "2026-12-06", time: "12:30", title: "Faster movies, a TV Shows tab", changes: [
            Change(text: "Movie categories open much faster: only the category you stop on is asked for (not every one you scroll past), and the whole list downloads once in the background, after which every category and search are instant. It's kept for a day.", apps: android),
            Change(text: "TV shows have their own tab (TV Shows) next to Movies, with their own categories, search and Continue watching. Each tab only shows when your provider has them.", apps: android),
            Change(text: "Movies and shows in each category are sorted newest release first (then the most recently added).", apps: android),
            Change(text: "While a film or episode plays, the controls show its picture and sound: resolution, HDR, frame rate, video format and audio (Stereo, 5.1 Dolby, AAC…).", apps: android),
        ]),
        Release(version: "3.5", date: "2026-12-06", time: "11:45", title: "Top Shelf starts", changes: [
            Change(text: "Top Shelf: the add-on that fills it with today's games was being closed by the Apple TV the moment it started, so only the plain Courtside picture ever showed. It's now built the standard way and should start properly.", apps: tv),
        ]),
        Release(version: "3.4", date: "2026-12-06", time: "11:03", title: "Tips in panels", changes: [
            Change(text: "On the TV, Settings › Tips is grouped into a panel for each screen, like the Mac, with what to press on the left and what it does beside it, instead of one long list.", apps: tvAndroid),
        ]),
        Release(version: "3.3", date: "2026-12-05", time: "15:18", title: "Tidier iPhone screens, steadier multiview", changes: [
            Change(text: "Watch alongside no longer gives up when the provider still counts a stream you just left: it asks again every few seconds for up to 45 seconds before saying no connection is free.", apps: all),
            Change(text: "Game screens list the streams straight away, without the score at the top (Home's cards already show it).", apps: ios),
            Change(text: "No more Finished chip: finished games stay in their league, after the live and upcoming ones.", apps: ios),
            Change(text: "Messages like \"No free connection for multiview\" are easier to see: dark text on orange, and they also show over multiview.", apps: ios),
        ], titleApps: [.ios]),
        Release(version: "3.2", date: "2026-12-05", time: "15:15", title: "Top Shelf games", changes: [
            Change(text: "Top Shelf: today's games now replace the plain Courtside picture. The Home screen kept the first thing it was given and treated every later update as the same, so new games, start times and scores never appeared. If you still see the plain picture after updating, restart the Apple TV once (Settings › System › Restart).", apps: tv),
        ]),
        Release(version: "3.1", date: "2026-12-05", time: "14:45", title: "Movies & Shows", changes: [
            Change(text: "A Movies & Shows tab (beside the EPG) with your provider's films and series, when your account has them: categories, posters, each film's or show's page with its plot, cast, seasons and episodes, and search.", apps: android),
            Change(text: "Films and episodes play in their own player: pause, move back and forward (Left/Right on a TV remote, drag on a phone), pick the audio language and subtitles, and the next episode starts by itself. The live stream stops first, so it only uses one connection.", apps: android),
            Change(text: "Continue watching: films and episodes carry on from where you stopped, and a show moves on to its next episode.", apps: android),
            Change(text: "Works with Xtream Codes logins and M3U playlists (playlist films and \"Show S01 E02\" episodes are sorted into shows). Settings › Movies & Shows turns the tab off, hides adult categories (on by default) and clears Continue watching.", apps: android),
        ]),
        Release(version: "3.0", date: "2026-12-05", time: "01:15", title: "Background closes aren't crashes, on every device", changes: [
            Change(text: "Settings › Last crash also leaves out Android closing the app in the background for using too much CPU or memory, the way some TVs and phones free up room. Closes while the app is on screen are still listed.", apps: android),
        ]),
        Release(version: "2.99", date: "2026-12-05", time: "01:05", title: "Background closes aren't crashes", changes: [
            Change(text: "Settings › Last crash no longer lists Android closing the app while it sat in the background (\"signal 9\"): that's the TV freeing memory, not a crash. One already listed from before is cleared.", apps: android),
            Change(text: "Out of sight, the app gives memory back when Android asks: logos held in memory and guide programmes that ended hours ago, so it's less likely to be closed.", apps: android),
        ]),
        Release(version: "2.98", date: "2026-12-04", time: "20:45", title: "Smooth exit from multiview", changes: [
            Change(text: "Leaving multiview with the second tile's sound no longer drops the sound and reconnects: that stream keeps playing full screen while the player opens it underneath, then the player takes over without a gap.", apps: tvAndroid),
            Change(text: "Leaving multiview with the second tile's sound no longer drops the sound and reconnects: that stream keeps playing while the player opens it underneath, then the player takes over without a gap.", apps: [.mac, .ios]),
        ], titleApps: [.mac, .tv, .ios, .android]),
        Release(version: "2.97", date: "2026-12-04", time: "20:30", title: "Multiview on iPhone", changes: [
            Change(text: "Watch two streams at once, one under the other: while something plays, press and hold another stream, a live game or an EPG channel and pick Watch alongside. Tap a tile for its sound, press and hold one to swap its stream, pick another game or remove it, and Done keeps the one with the sound playing at the top. Needs a free connection; Settings › Playback can turn it off.", apps: ios),
        ]),
        Release(version: "2.96", date: "2026-12-04", time: "17:00", title: "Sign in with an M3U playlist", changes: [
            Change(text: "Sign in, Add account and the phone setup page now offer M3U playlist besides Xtream Codes: a playlist address and an optional XMLTV guide address (left empty, the guide the playlist names is used). An M3U account is saved and switched like any other.", apps: tvAndroid),
            Change(text: "Sign in and Add account now offer M3U playlist besides Xtream Codes: a playlist address and an optional XMLTV guide address (left empty, the guide the playlist names is used). An M3U account is saved and switched like any other.", apps: [.mac, .ios]),
            Change(text: "Games, the EPG and favourites work from the playlist's channels and guide. M3U playlists don't report connections or an expiry date, so those aren't shown for them.", apps: everywhere),
        ], titleApps: [.mac, .tv, .ios, .android]),
        Release(version: "2.95", date: "2026-12-04", time: "12:55", title: "Tips in Settings", changes: [
            Change(text: "Settings › Tips lists the shortcuts that aren't obvious, screen by screen: holding Play/Pause for full screen, flipping back with left or right, scrubbing the EPG, holding select for Favourites, Hide and Watch alongside, and more.", apps: tv),
            Change(text: "Settings › Tips lists the shortcuts that aren't obvious, screen by screen: holding Back for full screen, flipping back with left or right, scrubbing the EPG, holding select for Favourites, Hide and Watch alongside, and more.", apps: android),
            Change(text: "Settings › Tips lists the shortcuts that aren't obvious, screen by screen: right-click menus, the arrow keys in full screen and the EPG, dragging to scrub the EPG, reordering sports, and more.", apps: mac),
            Change(text: "Settings › Tips lists the gestures that aren't obvious, screen by screen: tapping a stream again for full screen, turning the phone sideways, dragging the EPG timeline, holding a league to hide it, and more.", apps: ios),
        ], titleApps: [.mac, .tv, .ios, .android]),
        Release(version: "2.94", date: "2026-12-04", time: "11:30", title: "Refresh progress bar", changes: [
            Change(text: "While channels or the guide refresh, an orange bar runs along the bottom of the screen and fills as the guide downloads, with how far along it is.", apps: everywhere),
        ]),
        Release(version: "2.93", date: "2026-12-04", time: "11:05", title: "Scrub the EPG", changes: [
            Change(text: "Right on a channel moves the EPG on half an hour at a time (hold it to keep going); Left moves it back, and Back jumps straight to now.", apps: tvAndroid),
            Change(text: "Drag sideways on the timeline to scrub through the schedule; Now brings it back.", apps: [.ios, .android]),
            Change(text: "Scrub the EPG by dragging the programmes or swiping sideways on the trackpad; the arrows and buttons still step half an hour.", apps: mac),
            Change(text: "When the EPG shows another day, its first time says which day.", apps: everywhere),
        ]),
        Release(version: "2.92", date: "2026-12-04", time: "10:45", title: "More than one account", changes: [
            Change(text: "Settings › Account › Add account saves another Xtream Codes login. Only one account is on at a time: switch one on in the Accounts list and the other goes off, its stream stops and that account's channels and guide download.", apps: everywhere),
            Change(text: "Remove an account that's off: hold it (TVs, Android phones), swipe it (iPhone) or click Remove (Mac). Signing out removes the account that's on and switches on the next saved one.", apps: everywhere),
        ]),
        Release(version: "2.91", date: "2026-12-04", time: "10:15", title: "Clear the filter in one step", changes: [
            Change(text: "While something is typed in the EPG's filter box, an X to its right clears it, and Back on the category list clears the filter before doing anything else.", apps: tvAndroid),
            Change(text: "The filter box in the top bar has an X to clear it while something is typed.", apps: mac),
        ]),
        Release(version: "2.90", date: "2026-12-03", time: "19:55", title: "Right frame rates on iPhone", changes: [
            Change(text: "Fixed fps badges like \"1 fps\" and \"6 fps\" on 30 and 60 fps channels: the frame rate now comes from the stream itself, or is counted only once the picture has played steadily for a few seconds. Wrong ones saved earlier are cleared.", apps: ios),
        ]),
        Release(version: "2.89", date: "2026-12-03", time: "01:25", title: "Smooth movies", changes: [
            Change(text: "A movie or channel that doesn't say its frame rate no longer plays choppy when the TV was left at the previous one's refresh rate (like 23.98 Hz): once frames start dropping, the TV switches to a rate that fits.", apps: android),
            Change(text: "Frame rates are counted from every frame received, not only the ones shown, so they're right even when the TV is at the wrong refresh rate.", apps: android),
        ]),
        Release(version: "2.88", date: "2026-12-03", time: "01:15", title: "Favouriting keeps your place", changes: [
            Change(text: "EPG: adding a channel to Favourites (or taking it off, or hiding it) no longer throws the selector up the list. It stays on that channel if it didn't move, otherwise on the next one (the previous one at the end of the list).", apps: tvAndroid),
            Change(text: "EPG: favouriting or hiding the selected channel keeps the selection in its place, on the next channel, instead of following it to the top.", apps: mac),
        ]),
        Release(version: "2.87", date: "2026-12-03", time: "00:45", title: "Remote crash fixed", changes: [
            Change(text: "Fixed a crash (\"FocusRequester is not initialized\") when pressing the remote just as a menu or panel left the screen, seen on a Chromecast with Google TV.", apps: android),
        ]),
        Release(version: "2.86", date: "2026-12-02", time: "23:59", title: "Choppy playback fixes itself", changes: [
            Change(text: "A channel that turns choppy (lots of dropped frames, mostly 50 and 60 fps games on a Chromecast with Google TV) is quietly reopened the smooth way, no need to close the app.", apps: android),
            Change(text: "A channel that needed a second try to show a picture no longer gets stuck playing choppy after a reconnect or going full screen; every new channel starts the smooth way.", apps: android),
        ]),
        Release(version: "2.85", date: "2026-12-02", time: "21:30", title: "Stats with the information", changes: [
            Change(text: "Playback stats on screen now show only with full screen's information (the centre button), not all the time.", apps: tvAndroid),
            Change(text: "Playback stats on screen now show only with the player's details (click the video), not all the time.", apps: mac),
            Change(text: "Playback stats on screen now show only with the player's controls (tap the video), not all the time.", apps: ios),
            Change(text: "Playback stats: a picture that freezes for over a second counts as a stall too, even when the player doesn't say it's buffering.", apps: everywhere),
        ], titleApps: [.mac, .tv, .ios, .android]),
        Release(version: "2.84", date: "2026-12-02", time: "21:20", title: "Full screen info hides again", changes: [
            Change(text: "The channel information in full screen now hides once the picture starts, even on channels that take a while to open or buffer at first (it used to stay on screen).", apps: tv),
        ]),
        Release(version: "2.83", date: "2026-12-02", time: "21:06", title: "Playback stats on screen", changes: [
            Change(text: "Settings › Playback › Playback stats on screen: full screen shows how fast the stream is arriving (now, and the last minute's average and lowest), how much is buffered, stalls in the last 5 minutes and frames dropped in the last 10 seconds. If the speed falls and the buffer runs out when it stalls, it's the internet connection; if the speed holds, it's the stream or the device.", apps: everywhere),
            Change(text: "Apple TV with VLC (not 4K) and the Mac don't show the buffer: VLC doesn't report it. Stalls and speed still show.", apps: macTV),
            Change(text: "Full screen's information (the centre button) also shows the incoming speed.", apps: android),
        ]),
        Release(version: "2.82", date: "2026-12-01", time: "23:55", title: "Grey finished games", changes: [
            Change(text: "Finished games show their team names in grey; only the winner's score stays gold, so it stands out.", apps: everywhere),
        ]),
        Release(version: "2.81", date: "2026-12-01", time: "22:30", title: "Closest finishes first", changes: [
            Change(text: "Live games are ordered by how close they are to the end: a 4th quarter comes before a 2nd, overtime first. Basketball, football, hockey, baseball and soccer; others keep their start-time order.", apps: everywhere),
        ]),
        Release(version: "2.80", date: "2026-12-01", time: "22:10", title: "Lite mode off by default", changes: [
            Change(text: "Lite mode no longer turns on by itself on TVs other than the Shield: logos, live scores and the player in the corner are on everywhere. It's still in Settings › Lite mode if a TV feels slow.", apps: android),
        ]),
        Release(version: "2.79", date: "2026-12-01", time: "22:00", title: "Simpler frame rates", changes: [
            Change(text: "Frame rates show as whole numbers: 59.94 fps is 60 fps, 29.97 is 30, 23.976 is 24.", apps: everywhere),
        ]),
        Release(version: "2.78", date: "2026-12-01", time: "21:50", title: "Smooth 60 fps sports", changes: [
            Change(text: "Fixed choppy 60 fps channels on the Chromecast with Google TV and other Google TVs (thousands of dropped frames). A stream that then shows no picture within 5 seconds is opened again the old way, by itself.", apps: tvAndroid),
            Change(text: "The test switch from 2.77 (Find frames in the stream) is gone: the app does it by itself.", apps: tvAndroid),
        ]),
        Release(version: "2.77", date: "2026-12-01", time: "21:35", title: "Choppy sports test", changes: [
            Change(text: "Settings › Playback › Find frames in the stream: a test switch. Turn it off if 60 fps sports look choppy (Chromecast with Google TV).", apps: tvAndroid),
        ]),
        Release(version: "2.76", date: "2026-12-01", time: "21:15", title: "Sound details", changes: [
            Change(text: "Full screen's information also shows how the sound is played (the box's decoder, the app's own, or sent to the TV as is) and any gaps in the sound.", apps: tvAndroid),
        ]),
        Release(version: "2.75", date: "2026-12-01", time: "21:00", title: "Playback details", changes: [
            Change(text: "Full screen's information (the centre button) shows the video decoder, frames dropped in the last 10 seconds, how much is buffered and the screen's refresh rate, to track down choppy playback.", apps: tvAndroid),
        ]),
        Release(version: "2.74", date: "2026-12-01", time: "14:00", title: "Full screen on phones, tidier Fighting", changes: [
            Change(text: "Full screen turns sideways on its own, even with auto-rotate off. Full screen you got to by turning the phone still closes when you turn it back.", apps: android),
            Change(text: "Full screen has a Stop button instead of Pause: it's live TV.", apps: android),
            Change(text: "Sports with no schedule (boxing, pickleball) only list a channel while the show is on, so a channel showing MotoGP no longer turns up under Fighting because of a boxing show later on.", apps: everywhere),
            Change(text: "Those shows only count on sports channels: a kids' or Netflix channel with \"boxing\" in an episode title is left out.", apps: everywhere),
        ]),
        Release(version: "2.73", date: "2026-12-01", time: "12:50", title: "Sign-in fixes", changes: [
            Change(text: "Setting up the TV from your phone (the QR code) now accepts a server without http:// in front, such as demo.", apps: android),
            Change(text: "The sign-in screens show the app's own logo.", apps: android),
        ]),
        Release(version: "2.72", date: "2026-12-01", time: "12:20", title: "Phone sign-in", changes: [
            Change(text: "On a phone, tapping Done on the keyboard after the password now signs you in, and the Sign in button moves up above the keyboard instead of hiding behind it.", apps: android),
        ]),
        Release(version: "2.71", date: "2026-11-30", time: "22:35", title: "Simpler Mac sign-in", changes: [
            Change(text: "A new address for the Google Play version's privacy policy. Nothing changes in Courtside itself.", apps: android),
            Change(text: "The sign-in screen no longer shows the \"set up from your phone\" QR code: on a Mac the keyboard is quicker. The TV apps keep it.", apps: mac),
        ]),
        Release(version: "2.70", date: "2026-11-30", time: "22:10", title: "Demo fixes", changes: [
            Change(text: "Demo login: Tipoff Sports 1 plays again (one of the free test videos had gone offline), and leagues get generic names like Pro Basketball.", apps: android),
        ]),
        Release(version: "2.69", date: "2026-11-30", time: "21:40", title: "Demo games", changes: [
            Change(text: "The demo login (demo / demo / demo) now has invented games with live scores on its demo channels, so you can try game screens without a provider.", apps: android),
        ]),
        Release(version: "2.68", date: "2026-11-29", time: "20:55", title: "Picks go full screen", changes: [
            Change(text: "With the corner player already playing, picking another stream (on a game screen, in the EPG or a channel sport) opens it full screen instead of swapping the corner player's stream. With nothing playing, the first pick still starts in the corner.", apps: tvAndroid),
        ]),
        Release(version: "2.67", date: "2026-11-29", time: "20:30", title: "Quieter full screen", changes: [
            Change(text: "Full screen: scores and the connection count stop updating, and the pages behind the player stop redrawing, so the stream gets the device to itself. Everything catches up the moment you leave full screen. Multiview keeps updating as before", apps: everywhere),
        ]),
        Release(version: "2.66", date: "2026-11-29", time: "20:10", title: "Canadian 4K schedules, EPG wraps around", changes: [
            Change(text: "Games TSN airs in 4K (from TSN's 4K schedule: Leafs, Jets, Senators, Raptors, CFL, World Juniors…) list the TSN 4K channel under 4K and get the 4K tag, even when the EPG doesn't name the game", apps: everywhere),
            Change(text: "Raptors home games on Sportsnet and Blue Jays home games list Sportsnet 4K the same way (Sportsnet doesn't publish a 4K schedule, but all of these are in 4K)", apps: everywhere),
            Change(text: "EPG: up on the first channel goes to the last one, and down on the last goes back to the first", apps: tvAndroid),
        ]),
        Release(version: "2.66", date: "2026-11-29", time: "20:25", title: "Up to 10 recent streams", changes: [
            Change(text: "Full screen: the recently watched cards are a bit smaller so 4 fit across, and the row scrolls along with left/right to show up to 10.", apps: tvAndroid),
            Change(text: "Full screen: only a click of left or right flips back to the last stream; a swipe on the remote just shows the info bar again.", apps: tv),
            Change(text: "The update icon at the bottom of the left menu shows the version number when you're up to date, and the update button as before when there's a new version.", apps: tvAndroid),
        ]),
        Release(version: "2.65", date: "2026-11-29", time: "20:10", title: "Bigger recent streams in full screen", changes: [
            Change(text: "Full screen: the recently watched cards (centre button) are bigger and show each stream's resolution, HDR, frame rate and sound. The 3 most recent fit across the screen.", apps: tvAndroid),
            Change(text: "Full screen: with nothing showing, left or right flips straight back to the stream you watched just before. Press again to flip back.", apps: tvAndroid),
        ]),
        Release(version: "2.64", date: "2026-11-29", time: "19:40", title: "Crash fix", changes: [
            Change(text: "Fixes a crash (\"FocusRequester is not initialized\"): pressing up from the corner player on a page without a left panel tried to move to a panel that wasn't there.", apps: android),
        ]),
        Release(version: "2.63", date: "2026-11-29", time: "19:45", title: "Raptors home games in 4K", changes: [
            Change(text: "Raptors home games list TSN 4K and Sportsnet 4K under 4K on the game screen (and show the 4K tag), even when the EPG doesn't name the game", apps: everywhere),
        ]),
        Release(version: "2.62", date: "2026-11-29", time: "19:25", title: "Finished games back with their league", changes: [
            Change(text: "Finished games are back under their own league (NBA, NCAA…), always after the live and upcoming games, instead of a separate Finished entry at the end of the list. Android's Lite mode still folds them into one row if its Finished games option is on.", apps: tvAndroid),
        ]),
        Release(version: "2.61", date: "2026-11-29", time: "16:30", title: "Less flicker", changes: [
            Change(text: "Match frame rate: 59.94 and 60 fps (and 29.97/30, 23.976/24) count as the same, so flipping between channels like those no longer makes the TV go black to switch.", apps: tvAndroid),
            Change(text: "Match frame rate: leaving full screen keeps the TV's refresh rate instead of switching back (one less flicker each time). HDR still switches back on Apple TV.", apps: tvAndroid),
        ]),
        Release(version: "2.60", date: "2026-11-29", time: "14:30", title: "No built-in VPN or proxy", changes: [
            Change(text: "Settings › Proxy is gone. To use a VPN, install your VPN provider's app on this device, or set one up on your router.", apps: all),
            Change(text: "Settings › VPN is gone. To use a VPN, install your VPN provider's Android TV or phone app, or set one up on your router.", apps: android),
        ]),
        Release(version: "2.59", date: "2026-11-29", time: "13:05", title: "Top Shelf checks", changes: [
            Change(text: "Top Shelf: writes each step to the Apple TV's log (\"CourtsideShelf\"), to find out why the Home screen isn't showing the games.", apps: tv),
        ]),
        Release(version: "2.58", date: "2026-11-29", time: "01:00", title: "Behind the scenes", changes: [
            Change(text: "Small changes for the Google Play version of the app. Nothing changes in Courtside itself.", apps: android),
        ]),
        Release(version: "2.57", date: "2026-11-29", time: "00:45", title: "Demo login", changes: [
            Change(text: "Try the app without a provider: sign in with demo as the server, username and password. Invented channels play free test videos.", apps: android),
        ]),
        Release(version: "2.56", date: "2026-11-29", time: "00:15", title: "Behind the scenes", changes: [
            Change(text: "Groundwork for a Google Play version of the app. Nothing changes in Courtside itself.", apps: android),
        ]),
        Release(version: "2.55", date: "2026-11-28", time: "22:05", title: "Top Shelf shows up", changes: [
            Change(text: "Top Shelf: each game is now the home team's logo with the score underneath (\"Celtics 98 · Raptors 102 · Q4 5:12\" or the start time). The drawn score cards never appeared: the Home screen can't read pictures the app makes itself.", apps: tv),
        ]),
        Release(version: "2.54", date: "2026-11-28", time: "21:55", title: "Top Shelf, lighter", changes: [
            Change(text: "Top Shelf: the score cards are drawn in a much lighter way and every download has a short time limit, so the Home screen gets them in time instead of showing only the Courtside picture. If the cards can't be drawn you'll see team logos, and if there are no scores a single \"No scores right now\" card.", apps: tv),
        ]),
        Release(version: "2.53", date: "2026-11-28", time: "21:30", title: "Scores on the Home screen", changes: [
            Change(text: "Top Shelf: put Courtside in the top row of the Apple TV Home screen and select it to see today's games as score cards above the icons: NBA, or NFL when there's no NBA, then soccer, then anything else that's live. Live games first, with the score and network. Select a card to open that game's streams.", apps: tv),
        ]),
        Release(version: "2.52", date: "2026-11-28", time: "10:00", title: "No show channels on game screens", changes: [
            Change(text: "Game screens no longer list channels that loop shows or films just because they carry a broadcaster's name (for example Apple TV+ Series channels under an F1 race, since Apple TV shows F1). Channels named Series, Movies, Films, Cinema, Kids or 24/7 don't count as the broadcaster.", apps: everywhere),
        ]),
        Release(version: "2.51", date: "2026-11-25", time: "23:45", title: "Lighter channel updates", changes: [
            Change(text: "No more \"closed unexpectedly: the TV ran out of memory\" when Android simply closed Courtside in the background to free memory (that's normal on smaller TVs like the Chromecast). It's still reported if it happens while the app is on screen.", apps: android),
            Change(text: "Much less memory while the channel list updates (it's now read a channel at a time). Since 2.49 that update can happen while you watch, and on the Chromecast it could make video choppy or get the app closed.", apps: android),
        ]),
        Release(version: "2.50", date: "2026-11-24", time: "23:30", title: "No more wrong \"No sound\"", changes: [
            Change(text: "Streams with sound no longer get a \"No sound\" tag when the player can't tell what kind of sound it is (no Stereo or 5.1 to show). \"No sound\" now means no audio at all, and a wrong one goes away once sound is heard.", apps: [.mac, .tv]),
        ]),
        Release(version: "2.49", date: "2026-11-24", time: "21:20", title: "Updates at set times", changes: [
            Change(text: "Channels and the EPG now download at set times: 3 PM, 9 PM, 3 AM and 9 AM (and when you press Refresh now)", apps: everywhere),
            Change(text: "Downloads no longer wait for the stream to stop (\"EPG refreshes after this stream\" is gone), so every device stays up to date while you watch", apps: everywhere),
            Change(text: "Settings: the refresh interval choice is gone", apps: everywhere),
        ]),
        Release(version: "2.48", date: "2026-11-24", time: "17:05", title: "Leagues on their own rows", changes: [
            Change(text: "Home: every league is on its own row again on the TVs and the Mac (phones still put leagues with one game side by side)", apps: [.tv, .mac, .android]),
        ]),
        Release(version: "2.47", date: "2026-11-24", time: "00:40", title: "Streams line up, better crash reports", changes: [
            Change(text: "Settings › General › Last crash now also records when Android closes the app (out of memory, not responding, a video decoder crash), with how much memory it was using", apps: android),
            Change(text: "Turning on Lite mode (or turning off Player in the corner) stops the stream before the screen changes", apps: android),
            Change(text: "Lite mode: the Finished games option is gone (finished games have their own entry since 2.45)", apps: android),
            Change(text: "Game screen: channel names and progress bars line up on every stream, whatever tags each one has", apps: [.tv, .mac, .android]),
        ], titleApps: [.android]),
        Release(version: "2.46", date: "2026-11-23", time: "23:30", title: "EPG groups fix", changes: [
            Change(text: "EPG with Auto-Group on: opening a group from far down a list (Sports › NBA) no longer shows a blank category list; it starts at the top on the first row", apps: tv),
        ]),
        Release(version: "2.45", date: "2026-11-23", time: "15:05", title: "Finished games get their own entry", changes: [
            Change(text: "Finished games have their own Finished entry at the end of a sport's league list, instead of folding under the live and upcoming games", apps: tvAndroid),
            Change(text: "Finished games have their own Finished chip after a sport's leagues, instead of folding under each league", apps: [.mac, .ios, .android]),
            Change(text: "League counts on Home leave out finished games", apps: everywhere),
        ]),
        Release(version: "2.44", date: "2026-11-23", time: "00:55", title: "Multiview on the Mac, smarter refreshes", changes: [
            Change(text: "Multiview: while a stream plays in the mini player, right-click a game's stream, a score card or an EPG channel and pick Watch alongside to watch two side by side over the whole window (needs a second free connection). Click a tile for its sound (and to make it big), right-click it to swap its stream, pick another game or remove it; Esc or Done keeps the one with the sound playing in the mini player.", apps: mac),
            Change(text: "Settings › Playback › Multiview: on or off, and whether clicking a tile makes it big or only moves the sound.", apps: mac),
            Change(text: "EPG: the green, amber or red reliability dot now shows on the channels too, like on the TVs.", apps: [.mac, .ios]),
            Change(text: "Opening a game while another stream plays no longer starts one of its streams: click (or tap) a stream to switch to it.", apps: [.mac, .ios]),
            Change(text: "The channel list is checked every hour while the app is open, so event channels added on game day show up and get matched without waiting for the next guide download. When nothing changed, nothing on screen reloads.", apps: all),
            Change(text: "The guide downloads again after the time in Settings, or sooner if your provider's guide is about to run out, and keeps 3 hours more than that, so the EPG never goes blank before the next download.", apps: all),
            Change(text: "Connection log: how long matching took, after each channel or guide download (instead of every 10 minutes).", apps: all),
        ], titleApps: [.mac]),
        Release(version: "2.43", date: "2026-11-22", time: "14:40", title: "Hide leagues, leagues share rows", changes: [
            Change(text: "Hide a league straight from Home: hold select on it in the league list", apps: tvAndroid),
            Change(text: "Hide a league straight from Home: right-click its chip", apps: mac),
            Change(text: "Hide a league straight from Home: press and hold its chip", apps: [.ios, .android]),
            Change(text: "Home: leagues with only a few games sit side by side on one row when they fit, each with its name above its cards", apps: everywhere),
            Change(text: "Settings › VPN: \"Send a WireGuard config from your phone\" is no longer cut off", apps: android),
        ]),
        Release(version: "2.42", date: "2026-11-22", time: "14:05", title: "Slim RedZone bar", changes: [
            Change(text: "NFL RedZone on Home is a slim bar across the whole row (LIVE · NFL RedZone · channels) above the score cards", apps: everywhere),
        ]),
        Release(version: "2.41", date: "2026-11-22", time: "13:45", title: "NFL RedZone gets its own screen", changes: [
            Change(text: "NFL RedZone on Home is now a card (while an NFL game is live) that opens its own screen, with its channels grouped like a game's streams (4K, USA, Canada…), instead of a folder of channels", apps: everywhere),
        ]),
        Release(version: "2.40", date: "2026-11-22", time: "13:30", title: "", changes: [
            Change(text: "The update icon at the bottom of the side menu can't be selected any more (Apple TV updates come from the Mac): it just turns yellow when a new version is out.", apps: tv),
            Change(text: "Home: a sport's leagues open when you click the sport, not by moving (pressing up on the top sport kept opening them for a moment).", apps: tv)
        ]),
        Release(version: "2.39", date: "2026-11-22", time: "13:18", title: "Watch alongside from the EPG", changes: [
            Change(text: "EPG: hold select on a channel and pick Watch alongside to watch it beside the stream that's playing (multiview).", apps: tvAndroid),
        ]),
        Release(version: "2.38", date: "2026-11-22", time: "12:35", title: "Side menu: icons only", changes: [
            Change(text: "The side menu is icons only: the highlighted tab no longer pops out with its name, and pressing down from Home goes to EPG again instead of into the sports", apps: tvAndroid),
        ]),
        Release(version: "2.37", date: "2026-11-22", time: "12:27", title: "Game screen keeps your stream", changes: [
            Change(text: "Opening a game while another stream plays no longer starts one of its streams: press a stream to switch to it, or hold it and pick Watch alongside to watch both.", apps: tvAndroid),
        ]),
        Release(version: "2.36", date: "2026-11-22", time: "12:10", title: "Slimmer side menu", changes: [
            Change(text: "The menu down the left stays icons only, so it no longer covers the player: just the highlighted tab pops out with its name", apps: tvAndroid),
            Change(text: "Home, EPG and Settings sit in the middle of the side menu (no more C at the top)", apps: tvAndroid),
            Change(text: "Moving up and down the menu no longer switches pages as you go: click a tab or press right to open it", apps: tvAndroid),
            Change(text: "More space between the stream categories on a game's screen", apps: [.mac, .tv, .android]),
            Change(text: "Going back from a game's streams to its categories lands on the category you're in", apps: tv),
        ], titleApps: tvAndroid),
        Release(version: "2.35", date: "2026-11-22", time: "01:00", title: "Reliability dot after the tags", changes: [
            Change(text: "Game screen: the reliability dot now comes after a stream's tags (quality, frame rate, sound, HDR) instead of before them.", apps: android),
        ]),
        Release(version: "2.34", date: "2026-11-22", time: "00:32", title: "Lighter multiview on Chromecast", changes: [
            Change(text: "Multiview on Chromecast and other Lite-mode TVs: the second game picks a 720p stream first (then SD, then 1080p), and a 1080p game already playing moves to a 720p stream of the same game when there is one, so two pictures play more smoothly.", apps: android),
        ]),
        Release(version: "2.33", date: "2026-11-22", time: "00:30", title: "VPN and proxy", changes: [
            Change(text: "Settings › VPN: Courtside's own WireGuard VPN. Only Courtside goes through it (the rest of the device stays on its normal connection). It connects when you open the app and disconnects when you leave.", apps: android),
            Change(text: "TVs: send the WireGuard config (.conf file) from your phone with the QR code in Settings › VPN. Phones: choose the .conf file or paste it.", apps: android),
            Change(text: "While the VPN is on, Courtside never contacts your provider without it: if it can't connect, channels and streams wait and Settings › VPN says why.", apps: android),
            Change(text: "Settings › Proxy: send Courtside's provider traffic (sign-in, channels, guide and every stream) through a SOCKS5, HTTPS or HTTP proxy, with a username and password if it needs one. Test checks your provider through it before saving.", apps: all),
            Change(text: "With a proxy set, nothing connects directly if the proxy can't be reached. ESPN scores and logos still load directly.", apps: all),
        ], titleApps: everywhere),
        Release(version: "2.32", date: "2026-11-22", time: "00:25", title: "Install update in one press", changes: [
            Change(text: "Install update opens Android's installer on the first press: straight after Download update it no longer checks GitHub again first, and if the installer doesn't come up it's opened once more by itself.", apps: android),
            Change(text: "Checking for updates: \"You're up to date\" shows on the version button itself for a few seconds, instead of in the middle of the screen.", apps: android)
        ]),
        Release(version: "2.31", date: "2026-11-21", time: "15:00", title: "Back from full screen", changes: [
            Change(text: "Back from full screen always returns to the screen you were on (and the stream you watched), instead of sometimes jumping to the Home / EPG / Settings menu on the left.", apps: tv)
        ]),
        Release(version: "2.30", date: "2026-11-21", time: "14:27", title: "Multiview: two games at once", changes: [
            Change(text: "Multiview: while a stream plays, hold select on a Home score card or a game's stream and pick Watch alongside to watch two games side by side (needs a second free connection).", apps: tvAndroid),
            Change(text: "In multiview, Select gives a tile the sound and makes it big; hold select swaps its stream, picks another game or removes it; Back keeps the game with sound playing on its own.", apps: tvAndroid),
            Change(text: "The app picks the most reliable non-4K stream for each tile and tries the next one once if its first pick never shows a picture.", apps: tvAndroid),
            Change(text: "Settings › Playback: Multiview on or off, and whether Select makes a tile big or only moves the sound.", apps: tvAndroid),
        ]),
        Release(version: "2.29", date: "2026-11-21", time: "13:45", title: "Snappier EPG", changes: [
            Change(text: "EPG: moving through the categories and groups only redraws the list; the guide redraws once you stop on a new category, so big categories (Sports with 100+ channels) no longer slow it down.", apps: tvAndroid),
            Change(text: "EPG: each category's channels and counts are worked out once when the channels or favourites change, not on every press, and the category you're on is saved when you leave the EPG instead of on every stop.", apps: tvAndroid),
            Change(text: "Game screen: moving through the stream categories shows one's streams once you stop on it, like the EPG.", apps: tv),
            Change(text: "EPG guide rows work out their shows once per half hour window instead of on every redraw.", apps: android),
        ]),
        Release(version: "2.28", date: "2026-11-21", time: "13:25", title: "Reliability dots in the EPG", changes: [
            Change(text: "The green, amber or red reliability dot now shows next to channel names in the EPG (list and timeline) too, like on Android.", apps: tv),
        ]),
        Release(version: "2.27", date: "2026-11-21", time: "13:10", title: "Smoother EPG categories", changes: [
            Change(text: "EPG: moving through the categories shows a category's channels once you stop on it (a quarter second), so scrolling the list no longer draws every category on the way; clicking or moving right shows it at once.", apps: tv),
        ]),
        Release(version: "2.26", date: "2026-11-21", time: "12:05", title: "Reliability dots in the EPG", changes: [
            Change(text: "The green, amber or red reliability dot now shows next to channel names in the EPG (list and timeline) too.", apps: android),
            Change(text: "Fixed: on the TVs the dot didn't show on the game screen's streams (only on phones).", apps: android),
        ]),
        Release(version: "2.25", date: "2026-11-21", time: "11:55", title: "Android tablets and small touches", changes: [
            Change(text: "Tablets get their own layout, like the iPad: sports down the left, and on the right the player (under half the width, titles beside it), league chips along the top and as many score cards per row as fit. Games open on the right with the sports still showing. Turning a tablet sideways no longer jumps to full screen.", apps: android),
            Change(text: "Phone and tablet EPG: what's playing has an orange outline around its row, instead of a speaker icon.", apps: android),
            Change(text: "Phone and tablet Home: when channels were last downloaded shows at the top right (Updated 9:41 AM); tap it to refresh.", apps: android)
        ]),
        Release(version: "2.24", date: "2026-11-21", time: "11:30", title: "Navigation from the left", changes: [
            Change(text: "No top bar: Home, EPG and Settings are in a rail down the left edge, like Android TV. Left from a left column (or Back) opens it with names, connections, the EPG time and the version; right or clicking a tab goes back into the page on what's selected.", apps: tv),
            Change(text: "Home: a sport's leagues are a list beside it instead of chips. Right from the sport moves into them and the sports fold to icons; left opens them out again, Back from a league goes to its sport.", apps: tv),
            Change(text: "The left columns and the corner player start right beside the rail, in line with the now-playing bar; the EPG refresh also shows at the bar's right end.", apps: tv),
        ]),
        Release(version: "2.23", date: "2026-11-21", time: "09:40", title: "Smarter refreshes", changes: [
            Change(text: "The channel list is checked every hour while the app is open, so event channels added on game day show up and get matched without waiting for the next guide download. When nothing changed, nothing on screen reloads.", apps: [.android]),
            Change(text: "The guide downloads again after the time in Settings › Updates, or sooner if your provider's guide is about to run out. It now keeps 3 hours more than that, so the EPG never goes blank before the next download.", apps: [.android]),
            Change(text: "Connection log: how long matching took, after each channel or guide download (instead of every 10 minutes).", apps: [.android]),
        ]),
        Release(version: "2.22", date: "2026-11-21", time: "09:05", title: "Faster matching and guide", changes: [
            Change(text: "Matching streams to games does less work: guide titles are split into words once, only programmes in today's game times are checked, and networks are looked up by name instead of checking every channel.", apps: everywhere),
            Change(text: "What's on now, the EPG rows and the EPG filter find programmes with a quick search instead of reading each channel's whole schedule.", apps: everywhere),
            Change(text: "Settings › Connection log shows how long matching took (at most every 10 minutes).", apps: everywhere),
        ]),
        Release(version: "2.21", date: "2026-11-21", time: "02:30", title: "Catching up with Android", changes: [
            Change(text: "Game screen: a green, amber or red dot on streams shows how reliable they've been on this device (buffering, freezes, drops, slow or failed starts). It shows once a stream has been watched for 5 minutes in all (or right away for one that keeps failing).", apps: [.mac, .tv, .ios]),
            Change(text: "Sign-in screen: scan the QR code with your phone, type your Xtream details there and tap Send. Works over your home Wi-Fi only, with a PIN shown on screen. Also in Settings › Account › Edit account.", apps: [.mac, .tv]),
            Change(text: "Streams in HDR get a tag next to their resolution: HDR10, HLG or Dolby Vision, on the game screen and in the player.", apps: ios),
            Change(text: "EPG: what's playing has an orange outline around its channel and the show on now, instead of a speaker icon.", apps: [.mac, .tv, .ios]),
            Change(text: "Game screen: long channel names and shows wrap onto a second line instead of being cut off.", apps: [.mac, .tv]),
            Change(text: "Long names in the EPG scroll once when you stop on them, instead of over and over.", apps: [.mac, .tv]),
            Change(text: "EPG: the guide ends level with the bottom of the player in the corner, instead of running on under the now-playing bar.", apps: tv),
            Change(text: "EPG: the channel column is half as wide again, with a bigger logo and name.", apps: tv),
            Change(text: "Home: while today's games are still loading, it moves to the top sport instead of staying on whichever sport loaded first, until you pick one yourself.", apps: [.mac, .tv, .ios]),
        ], titleApps: [.mac, .tv, .ios]),
        Release(version: "2.20", date: "2026-11-21", time: "01:05", title: "Smoother moving around", changes: [
            Change(text: "Right (or clicking) on Home, EPG or Settings in the rail closes it and lands on the page's left menu on what's selected (the sport, category or section), never straight in the games.", apps: android),
            Change(text: "Home: moving onto the first row of a league scrolls up enough to show its name, so headings aren't cut off at the top.", apps: android),
            Change(text: "The left menus and the corner player start at the left end of the now-playing bar, right beside the rail (less empty space).", apps: android),
            Change(text: "Updates: the button says Download update vX first, then Install update vX once it has downloaded (it no longer downloads by itself on TVs).", apps: android),
        ]),
        Release(version: "2.19", date: "2026-11-21", time: "00:40", title: "Stream reliability dots", changes: [
            Change(text: "Game screen: a green, amber or red dot on streams shows how reliable they've been on this device (buffering, freezes, drops, slow or failed starts). It appears once a stream has been watched for about 5 minutes, or straight away red if it keeps failing to start.", apps: android),
        ]),
        Release(version: "2.18", date: "2026-11-21", time: "00:25", title: "Chromecast on Android phones", changes: [
            Change(text: "Phone app: a Cast button on the player (it shows when a Chromecast or a TV with Chromecast built in is on your Wi-Fi). Once connected, whatever you play goes to the TV instead of the phone, and the phone's own player stops so only one connection is used.", apps: android),
            Change(text: "While casting, the player at the top becomes a remote: what's on, previous/next stream, pause, TV volume (the phone's volume buttons work too), and stop. Leaving the app keeps the TV playing.", apps: android),
            Change(text: "The TV plays the provider's HLS version of the channel (Chromecast can't play plain TS). Settings › Playback › Chromecast shows what's found and can stop casting.", apps: android)
        ]),
        Release(version: "2.17", date: "2026-11-21", time: "00:20", title: "No sound tag", changes: [
            Change(text: "A stream that shows a picture but no sound for 8 seconds (a dead audio feed) gets a No sound tag where the other tags show, and goes to the bottom of its category on the game screen. The tag goes away if the sound comes back on a later play.", apps: everywhere),
        ]),
        Release(version: "2.16", date: "2026-11-20", time: "23:45", title: "Reconnect button", changes: [
            Change(text: "Full screen: a Reconnect button at the left of the recent streams closes the stream and opens it again, for a feed that's stuck or keeps repeating the same few seconds. On a TV: centre button, left to the first button, centre again.", apps: tvAndroid),
            Change(text: "Full screen: a Reconnect button at the left of the recent streams closes the stream and opens it again, for a feed that's stuck or keeps repeating the same few seconds.", apps: [.mac, .ios]),
        ]),
        Release(version: "2.15", date: "2026-11-20", time: "23:25", title: "HDR and sound count too", changes: [
            Change(text: "Game screen: streams with the same resolution and frame rate (59.94 counts as 60) are now ordered by HDR first, then sound (Atmos, Dolby+, 5.1, Stereo), once they've been played.", apps: everywhere),
        ]),
        Release(version: "2.14", date: "2026-11-20", time: "23:05", title: "Best quality first", changes: [
            Change(text: "Game screen: within each category the highest quality streams come first (4K, then 1080p, then 720p, then SD; the real resolution once a stream has been played, else what its name says), then the higher frame rate.", apps: everywhere),
        ]),
        Release(version: "2.13", date: "2026-11-20", time: "22:28", title: "HDR player for every channel", changes: [
            Change(text: "Every channel now plays with the HDR player, not just 4K ones, so a 1080p or 720p stream in HDR shows as HDR (the TV's HDR sign in full screen, and the HDR tag) instead of a darker picture from VLC. If a channel shows nothing within a few seconds, VLC takes over as before.", apps: tv),
            Change(text: "Settings › Playback › HDR player for all channels: on for now while it's being tried; turn it off to play only 4K channels with the HDR player.", apps: tv)
        ]),
        Release(version: "2.12", date: "2026-11-20", time: "21:56", title: "HDR tag", changes: [
            Change(text: "Streams in HDR get a tag next to their resolution: HDR10, HLG or Dolby Vision, in the now-playing bar, full screen and the stream lists. On Apple TV it shows for 4K channels (the HDR player); VLC doesn't say.", apps: tv),
            Change(text: "Streams in HDR get a tag next to their resolution: HDR10, HLG or Dolby Vision, in the now-playing bar, full screen and the stream lists.", apps: android)
        ], titleApps: tvAndroid),
        Release(version: "2.11", date: "2026-11-20", time: "21:52", title: "No information panel in full screen", changes: [
            Change(text: "Full screen: the centre button no longer shows the stream information panel at the top right; the bar along the bottom already shows what's on and the stream's tags. It still shows the recently watched streams.", apps: tv)
        ]),
        Release(version: "2.10", date: "2026-11-20", time: "16:58", title: "Frozen streams restart after 10 seconds", changes: [
            Change(text: "A picture that hasn't moved for 10 seconds (instead of a whole minute) reopens the same stream. Shorter hiccups still carry on with the connection open.", apps: everywhere),
        ]),
        Release(version: "2.9", date: "2026-11-20", time: "17:05", title: "Safer updates", changes: [
            Change(text: "Fixes the 2.5 update that macOS called damaged: it had been published without the app inside after a failed build. Releases now stop if the build fails, and the app checks an update is complete before installing it.", apps: mac),
        ]),
        Release(version: "2.8", date: "2026-11-20", time: "17:00", title: "Clear recent streams", changes: [
            Change(text: "Full screen: the centre button no longer shows the stream information panel at the top right, just the recent streams.", apps: android),
            Change(text: "Recent streams: a bin on the left clears the list (on a TV, press left from the first card, then the centre button).", apps: everywhere),
            Change(text: "Recent streams: the cards are much more see-through.", apps: everywhere),
        ]),
        Release(version: "2.7", date: "2026-11-20", time: "16:45", title: "Navigation from the left", changes: [
            Change(text: "No top bar: Home, EPG and Settings are in a rail down the left edge. Left from a left panel (or Back) opens it with names, connections, the EPG time and the version button; right goes back into the page.", apps: android),
            Change(text: "Home: a sport's leagues are a list beside it instead of chips. Right from the sport moves into them and the sports fold to icons; left (or Back) opens them out again.", apps: android),
            Change(text: "The EPG refresh shows at the right end of the now-playing bar.", apps: android),
        ]),
        Release(version: "2.6", date: "2026-11-20", time: "16:35", title: "Set up from your phone", changes: [
            Change(text: "Sign-in screen: scan the QR code with your phone, type your Xtream details there and tap Send to TV. Works over your home Wi-Fi only, with a PIN shown on the TV. Also on Settings › Account › Edit account.", apps: android),
        ]),
        Release(version: "2.5", date: "2026-11-20", time: "16:26", title: "Streams ride out hiccups", changes: [
            Change(text: "A stream that stalls keeps its connection and carries on when the data comes back, like other IPTV apps, instead of being restarted after 4 seconds. Only a picture that hasn't moved for a whole minute is reopened.", apps: everywhere),
            Change(text: "No more jumping to another stream because one kept freezing (and no \"kept freezing\" message). Switching only happens if Settings › Switch to the next stream when one stalls is on.", apps: everywhere),
            Change(text: "If the provider drops a stream that was playing, it opens the same stream again by itself (for up to 2 minutes) instead of stopping with an error.", apps: everywhere),
        ]),
        Release(version: "2.4", date: "2026-11-20", time: "16:45", title: "Flip back to recent streams", changes: [
            Change(text: "Full screen: the streams you watched before show along the bottom when you press the centre button, most recent on the left. Left and right pick one, the centre button plays it, Back hides them.", apps: tvAndroid),
            Change(text: "Full screen: clicking the video (or I) also shows the streams you watched before, most recent on the left. Click one to go back to it, or use Left/Right and Return.", apps: mac),
            Change(text: "Full screen: tapping shows the streams you watched before along the bottom, most recent on the left. Tap one to go back to it.", apps: [.ios, .android]),
            Change(text: "A stream only joins the recent list once it has played for 5 seconds, so flipping past streams doesn't fill it up.", apps: everywhere),
            Change(text: "EPG: no percentage or progress bar while it refreshes, just Refreshing EPG… (the bar sat at 100% while the guide was being read).", apps: everywhere),
        ]),
        Release(version: "2.3", date: "2026-11-20", time: "14:15", title: "More games per row", changes: [
            Change(text: "Home: score cards fill the width, so another card fits on each row when there's room.", apps: mac),
            Change(text: "Home: with one league on screen, its logo, name and \"9 coming up\" sit at the right end of the league chips instead of on a row of their own. With several leagues, each heading is a smaller, single line.", apps: mac),
        ]),
        Release(version: "2.2", date: "2026-11-20", time: "12:00", title: "Later games on Home", changes: [
            Change(text: "Home: games starting more than 2 hours away show as normal cards, after the ones coming up soon (no Later today fold).", apps: everywhere),
            Change(text: "Lite mode: a new Later games switch. Off folds games starting more than 2 hours away into one Later today row on Home (on when the rest of Lite mode is on).", apps: android),
        ]),
        Release(version: "2.1", date: "2026-11-20", time: "11:30", title: "A tidier EPG", changes: [
            Change(text: "EPG: once the EPG has downloaded, the top bar says Reading EPG… instead of sitting at 100%.", apps: [.mac, .tv, .ios]),
            Change(text: "EPG: no second \"Updating the guide\" note while the top bar already shows the download.", apps: mac),
            Change(text: "EPG: a narrower channel column. Names use up to two lines, and longer ones scroll while you point at or pick them. Channel numbers stay on one line.", apps: mac),
            Change(text: "EPG: the categories and the channel names stand apart more (a darker category panel with a line, and a panel behind each channel).", apps: mac),
            Change(text: "Home: with every game folded away (Later today, Finished), the leagues stay on the left instead of moving to the middle.", apps: mac),
        ]),
        Release(version: "2.0", date: "2026-11-20", time: "02:10", title: "Courtside on Android phones", changes: [
            Change(text: "The same app now runs on Android phones and tablets, laid out like the iPhone app: the player pinned at the top while something plays, Home, EPG and Settings tabs along the bottom, and sports, leagues, favourites and the filter at the bottom in reach of your thumb.", apps: android),
            Change(text: "Phone Home: score cards two to a row under each league, Later today and Finished folds, NFL RedZone, pull down to refresh. Tap a game for its streams in foldable sections; tap a stream to play it at the top, tap it again or turn the phone sideways for full screen.", apps: android),
            Change(text: "Phone EPG: groups, categories and channels one level at a time with hearts for favourites; sideways on a category shows the timeline guide.", apps: android),
            Change(text: "Phone player: tap for the quality tags and buttons (fold to one line, full screen, stop); full screen has previous/next stream, pause, and picture in picture (leaving the app keeps it playing in a small window; closing the window or locking the phone stops it).", apps: android),
            Change(text: "TVs are unchanged (the TV layout is picked automatically on Android TV, Google TV and Fire TV).", apps: android)
        ]),
        Release(version: "1.99", date: "2026-11-20", time: "01:50", title: "Home folds and full screen", changes: [
            Change(text: "Home: \"Finished\" (and \"Later today\") now sit above their games, like the TVs, instead of under them.", apps: mac),
            Change(text: "Full screen: no info button any more. Click the video or press I for stream information.", apps: mac),
        ]),
        Release(version: "1.98", date: "2026-11-20", time: "02:00", title: "Polish", changes: [
            Change(text: "Updates: the button shows the download (Downloading 1.98 · 45%), then opens the install. Android's own screen asks you to confirm it.", apps: android),
            Change(text: "Home: once everything has loaded, the top sport is selected (not whichever sport loaded first), until you pick one yourself.", apps: android),
            Change(text: "Game screen: channel names and shows wrap onto a second line instead of being cut off; a channel with nothing on uses the room for its name.", apps: android),
            Change(text: "EPG: the channel column is half as big again (wider, bigger logo and name).", apps: android),
            Change(text: "EPG: the guide ends exactly level with the bottom of the video in the corner.", apps: android),
            Change(text: "Holding select on the player in the corner stops it without also opening the Favourites menu of whatever is underneath.", apps: android),
            Change(text: "The guide is only kept as far ahead as Settings › General › Download fresh channels and guide after (at least 3 hours), for less memory use.", apps: android)
        ]),
        Release(version: "1.98", date: "2026-11-20", time: "01:40", title: "More like the TV apps", changes: [
            Change(text: "Home: the sports list is split into sports with scores, channel sports and sports with nothing today, with a line between them. Badges show just the number of live games, and channel sports say \"Channels\".", apps: mac),
            Change(text: "Home: right-click a sport to favourite or hide it (Settings › Hidden brings it back).", apps: mac),
            Change(text: "League chips: live games as an orange number on All and each league (otherwise today's games), always in the same order.", apps: mac),
            Change(text: "Score cards show how many streams a game has, or \"None\" in red.", apps: mac),
            Change(text: "Game screen like the TVs: stream categories on the left (All, each section, Foreign, Local and likely) and the streams on the right with their logo, what's on now with its progress, and quality tags. Up/Down flips through the category you're in.", apps: mac),
            Change(text: "Full screen: click the video, press I or use the info button for stream information (channel, now, next, video, sound).", apps: mac),
            Change(text: "Mini player: what's on with its times and progress, and what's next.", apps: mac),
            Change(text: "EPG: right-click a category or channel to hide it.", apps: mac),
        ]),
        Release(version: "1.97", date: "2026-11-20", time: "01:30", title: "EPG tidy-up and a faster app", changes: [
            Change(text: "EPG: what's playing has an orange outline around its channel and the show on now (the colour of the time line), instead of a small icon.", apps: android),
            Change(text: "EPG: the guide ends level with the bottom of the player in the corner, instead of running on under the now-playing bar.", apps: android),
            Change(text: "Faster on low-power TVs like the Chromecast: long names scroll once instead of over and over (that redrew the screen nonstop and made the video in the corner stutter), the app's own code is optimised, logos use half the memory, and the app gets more memory to work with.", apps: android)
        ]),
        Release(version: "1.96", date: "2026-11-20", time: "00:30", title: "Smoother moving around, steady league order", changes: [
            Change(text: "Back goes up one level at a time: from a setting, game or channel to the selected item on the left, then to the tab you're on at the top, then Home.", apps: android),
            Change(text: "Each tab remembers where you were: coming back to Settings lands on the section you left (Lite mode, say), not the first one.", apps: android),
            Change(text: "Left on a left panel (Settings sections, EPG categories, sports, game categories) stays put instead of jumping to another tab; right on the last score card stays put too.", apps: android),
            Change(text: "Hold select on the player in the corner to stop the stream (for remotes without Play/Pause, like the Chromecast's). Play/Pause still stops it too.", apps: android),
            Change(text: "Full screen: no more black flash a few seconds in. Match frame rate now switches the TV only as a channel starts (using the frame rate it played at last time); the first time a channel plays, its frame rate is counted and used from then on.", apps: android),
            Change(text: "Lite mode options say what you get when they're on: Logos, Live scores, Player in the corner, Finished games, Quick page switching.", apps: android),
            Change(text: "EPG: no resolution, frame rate or sound tags on the channel names (the now-playing bar shows them for what's playing).", apps: everywhere),
            Change(text: "League chips are always in the same order: All, then the most popular league first (NBA, WNBA, NCAA...), instead of moving around as games go live.", apps: [.tv, .ios, .android]),
            Change(text: "Game screen: a 4K stream whose name or guide names the race or game always shows at the top under 4K, never under Local and likely.", apps: everywhere),
            Change(text: "Switching to the next stream when one stalls is off by default (Settings › Playback turns it back on).", apps: everywhere),
            Change(text: "Home: no more \"Nothing live or coming up\" or \"Nothing in the next 2 hours\" messages.", apps: tvAndroid),
            Change(text: "Logos are kept once loaded (in memory and on disk), so Home shows them straight away instead of loading them again.", apps: [.mac, .tv, .ios]),
            Change(text: "Scores update every minute only while a game is live or about to start (otherwise every 5 minutes).", apps: [.mac, .tv, .ios]),
            Change(text: "Scores update every minute only while a game is live or about to start (otherwise every 5 minutes), and not at all while the app isn't on screen.", apps: android)
        ], titleApps: [.mac, .tv, .ios, .android]),
        Release(version: "1.95", date: "2026-11-19", time: "13:30", title: "Score cards, and the Mac and iPhone catch up", changes: [
            Change(text: "Home: games are score cards again, as many to a row as fit: the time or live clock, the 4K tag and number of streams on top, then each team with its logo and score.", apps: tvAndroid),
            Change(text: "Home: the Live Now page is gone. Home opens on your favourite sport with something live, or any sport with something live if none of your favourites has.", apps: [.mac, .ios]),
            Change(text: "Home: games starting more than 2 hours from now fold into Later today · 18, and while an NFL game is live the RedZone channels sit in a folder at the top of Football.", apps: [.mac, .ios]),
            Change(text: "Home: finished games show under the cards (Finished · 6 folds them away).", apps: mac),
            Change(text: "Home: channel sports (like pickleball) list their channels under the category each comes from, with resolution, frame rate and sound, like the TVs.", apps: mac),
            Change(text: "Home: two score cards side by side.", apps: ios),
            Change(text: "EPG: every show is coloured by its sport (or the channel's own colour), and what's already been on is a shade darker. Channels show their resolution, frame rate and sound under the name.", apps: mac),
            Change(text: "EPG: each channel has its sport's colour on the left, and its frame rate and sound next to the resolution.", apps: ios),
            Change(text: "EPG: turn the phone sideways on a category for a timeline: two and a half hours of programmes coloured by sport, with a line at the current time.", apps: ios),
            Change(text: "The sound (Stereo, 5.1 Dolby...) shows next to the resolution and frame rate: in the player, full screen and on each stream you've played.", apps: ios),
            Change(text: "Game screen: streams you've played show their sound too.", apps: mac),
            Change(text: "While the EPG downloads: Refreshing EPG with a percentage and a bar; while a stream plays: EPG refreshes after this stream.", apps: [.mac, .ios]),
            Change(text: "Settings has the same sections as the TVs: Account, Playback, General, Hidden (sports, leagues, categories and channels) and Changelog. General has a Connection log: streams opened and closed, downloads, and what the provider said was in use.", apps: [.mac, .ios])
        ], titleApps: [.mac, .tv, .ios, .android]),
        Release(version: "1.94", date: "2026-11-19", time: "00:20", title: "Lite mode, your way", changes: [
            Change(text: "Settings › Lite mode (only on less powerful TVs, not the Shield): one switch for everything, then each option on its own, from the least to the most effect on speed: slower page switching, fold finished games, no logos, no live scores, don't start a stream on the game screen, no player in the corner. Each starts where the old Lite mode switch was.", apps: android),
            Change(text: "When the channels are due to download again, the saved channels and EPG show straight away while the new list comes in (the EPG was empty until then).", apps: android)
        ]),
        Release(version: "1.93", date: "2026-11-18", time: "23:55", title: "Android TV catches up with Apple TV", changes: [
            Change(text: "EPG: a timeline: two and a half hours of programmes laid out by time, every show coloured (by sport, or the channel's own colour), an orange line at the current time and what's already been on a shade darker. The channel column is narrow, with names over up to three lines and the quality, frame rate and sound tags always shown; every row is the same height.", apps: android),
            Change(text: "Home: the Live Now row is gone (each sport already shows its live games); Home opens on your first sport, and pressing down from the tabs lands on the first game (left goes to the sports).", apps: android),
            Change(text: "Home: scores over 99 fit. Finished games are shown by default (Lite mode still folds them).", apps: android),
            Change(text: "Shortcuts at the screen's edges: right on a Home game opens the EPG; left on the EPG's categories goes to Home; left on the game screen's categories goes back to Home.", apps: android),
            Change(text: "Full screen: press the centre button for stream information (channel, which stream of how many, what's on now and next, resolution, frame rate, sound); press it again to hide it.", apps: android),
            Change(text: "Rows no longer zoom in when you're on them, so a logo or the start of a name isn't cut off. The now-playing bar is bigger, with the channel's logo.", apps: android)
        ]),
        Release(version: "1.92", date: "2026-11-18", time: "23:20", title: "Home focus, bigger now-playing bar", changes: [
            Change(text: "Home: pressing down from the tabs lands on the first game instead of the sports list; press left to get to the sports.", apps: tv),
            Change(text: "The now-playing bar along the bottom is bigger (about the height of a game-screen row), with the channel's logo and larger text.", apps: tv),
            Change(text: "Full screen: the centre button now really shows the stream information (it did nothing in 1.90).", apps: tv),
            Change(text: "Holding Play/Pause opens the corner player full screen on Home too (it stopped the video there instead).", apps: tv)
        ]),
        Release(version: "1.91", date: "2026-11-18", time: "23:05", title: "", changes: [
            Change(text: "Game screen: press left on the categories to go back to Home, where you were (same as Back).", apps: tv)
        ]),
        Release(version: "1.90", date: "2026-11-18", time: "22:50", title: "Stream information", changes: [
            Change(text: "Full screen: click the remote's centre button for stream information: the channel (and which stream of how many), what's on now and next, resolution, frame rate and sound. Click again to hide it.", apps: tv),
            Change(text: "Home, game screen and lists: the row you're on no longer zooms in, so a logo or the start of a name isn't cut off on the left.", apps: tv),
            Change(text: "Home: finished games are shown by default instead of folded away.", apps: tv)
        ]),
        Release(version: "1.89", date: "2026-11-18", time: "22:25", title: "Edge shortcuts", changes: [
            Change(text: "Home: press right on a game to jump to the EPG. EPG: press left on the categories to jump back to Home.", apps: tv)
        ]),
        Release(version: "1.88", date: "2026-11-18", time: "22:15", title: "Home without Live Now", changes: [
            Change(text: "Home: the Live Now row is gone (each sport already shows its live games); Home opens on your first sport.", apps: tv),
            Change(text: "Home: scores over 99 fit (no more cut-off basketball scores).", apps: tv),
            Change(text: "EPG: the channel column is a third narrower, with smaller channel names that wrap onto up to three lines; the quality, frame rate and sound tags always show, so nothing moves as you go up and down.", apps: tv)
        ]),
        Release(version: "1.87", date: "2026-11-18", time: "21:25", title: "Real HDR for 4K, one connection", changes: [
            Change(text: "4K channels play with a new HDR player (the same kind of engine UHF uses), so in full screen the TV switches into HDR and shows its HDR sign, and 4K HDR is no longer dark. It reads the same stream VLC does, so the provider still counts one connection. Everything else still plays with VLC.", apps: tv),
            Change(text: "If a 4K channel shows nothing within a few seconds, the HDR player closes it and the channel plays with VLC instead, never both at once.", apps: tv),
            Change(text: "Settings › Playback › 4K with the HDR player: on by default; turn it off to play 4K like everything else.", apps: tv),
            Change(text: "Home: each game shows its number of streams again (with the 4K tag), under a STREAMS heading.", apps: tvAndroid)
        ], titleApps: tv),
        Release(version: "1.86", date: "2026-11-18", time: "21:25", title: "", changes: [
            Change(text: "EPG: the channel you're on no longer grows taller; every row stays the same size.", apps: tv)
        ]),
        Release(version: "1.85", date: "2026-11-18", time: "21:25", title: "EPG ready faster", changes: [
            Change(text: "EPG: after reopening or updating the app, the saved guide shows straight away instead of after today's scores load.", apps: all),
            Change(text: "The guide is saved as a small copy with only the programmes the app shows, so it no longer reads the provider's whole guide file every time it opens (it's also much less for the Apple TV to clear when it needs space).", apps: all)
        ]),
        Release(version: "1.84", date: "2026-11-18", time: "21:10", title: "Every show in colour", changes: [
            Change(text: "EPG: every programme is coloured now. Games keep their sport's colour (brighter than before); everything else takes its channel's own colour, the same each time.", apps: tv),
            Change(text: "EPG: rows are a bit smaller again (between 1.81 and 1.83), still with titles over two lines.", apps: tv)
        ]),
        Release(version: "1.83", date: "2026-11-18", time: "20:55", title: "Bigger EPG rows, more colour", changes: [
            Change(text: "EPG: rows are twice as tall, with programme titles over two lines (three on the row you're on) and bigger channel logos.", apps: tv),
            Change(text: "EPG: more programmes get their sport's colour: games are also recognised by today's team names (\"Bucks at Heat\"), and by the channel's category when the title and channel name don't say.", apps: tv)
        ]),
        Release(version: "1.82", date: "2026-11-18", time: "20:45", title: "4K back to one connection", changes: [
            Change(text: "4K channels play with VLC again, like everything else: Apple's player can't play this provider's 4K HDR streams, so it gave up after 8 seconds and the switch counted as two connections. The 4K with Apple's player setting is gone.", apps: tv)
        ]),
        Release(version: "1.81", date: "2026-11-18", time: "20:45", title: "New EPG: a timeline", changes: [
            Change(text: "EPG: channels now show two and a half hours of programmes laid out by time, coloured by sport (basketball orange, hockey blue, football green, soccer teal, motorsport red...), with an orange line at the current time and what's already been on a shade darker.", apps: tv),
            Change(text: "EPG: the channel you're on opens up to two lines: start and end times, time left, the full title, and the stream's quality, frame rate and sound under the channel's name.", apps: tv)
        ]),
        Release(version: "1.80", date: "2026-11-18", time: "20:30", title: "Real HDR for 4K", changes: [
            Change(text: "4K channels play with Apple's own player, which sends HDR to the TV as HDR (the TV shows its HDR sign, like other apps), so 4K HDR is no longer dark. Everything else still plays with VLC. If a 4K channel won't start this way within 8 seconds, it plays the old way.", apps: tv),
            Change(text: "Settings › Playback › 4K with Apple's player: on by default; turn it off to play 4K like everything else.", apps: tv),
            Change(text: "Game screen and EPG: each stream fits on one row again: channel logos are no longer cut off on the left, and a long channel name scrolls inside its own column instead of running over what's on.", apps: tv)
        ]),
        Release(version: "1.79", date: "2026-11-18", time: "20:15", title: "Live Now by league, NFL RedZone, Apple TV catches up", changes: [
            Change(text: "Live Now: games are under a heading per league (NBA, NCAA, NFL...) instead of the league on every line.", apps: tvAndroid),
            Change(text: "While an NFL game is live, the RedZone channels sit in a folder at the top of Live Now and Football (NFL RedZone · 2); click it to show them.", apps: tvAndroid),
            Change(text: "Home: each score sits between its team's name and logo, lined up around the @, and the GAME heading sits over the @.", apps: tvAndroid),
            Change(text: "Home: upcoming games show just the time they start.", apps: tvAndroid),
            Change(text: "Home: games starting more than 2 hours from now fold into one row (Later today · 18), like finished games.", apps: tv),
            Change(text: "EPG, game screen and channel sports: the same fixed columns everywhere (channel, now, next). Text that doesn't fit scrolls inside its column on the row you're on.", apps: tv),
            Change(text: "The top bar shows when the EPG was downloaded as plain text (no refresh button; it refreshes by itself, or from Settings › General). While it downloads: Refreshing EPG with a percentage and a progress bar.", apps: tv),
            Change(text: "Channels and the guide never download while a stream plays: a refresh waits until the stream stops, and starting a stream pauses a guide download. The channel list downloads one request at a time. All so only one connection is ever in use.", apps: [.tv, .mac, .ios]),
            Change(text: "The gap above the player in the corner matches the gap beside it.", apps: tv)
        ], titleApps: [.tv, .android]),
        Release(version: "1.78", date: "2026-11-18", time: "13:30", title: "Smooth switch to the corner, fixed EPG columns", changes: [
            Change(text: "Full screen and the corner player are now one video that just changes size, so going between them is instant: no black flash, no wait, and no more stopping when you leave full screen. (The corner player has square corners now.)", apps: android),
            Change(text: "EPG, game screen and channel sports: the same fixed columns everywhere (channel, now, next). Text that doesn't fit scrolls inside its column on the row you're on.", apps: android),
            Change(text: "The update button works on the first press, also while the app is already checking for an update by itself. After you switch on Install unknown apps, the update carries on by itself when you come back.", apps: android)
        ]),
        Release(version: "1.77", date: "2026-11-18", time: "13:10", title: "One connection at a time, EPG progress", changes: [
            Change(text: "Channels and the guide never download while a stream plays: a refresh waits until the stream stops (the top bar says so), and starting a stream pauses a download that's under way. The channel list is downloaded in one request at a time. All so only one connection is ever in use.", apps: android),
            Change(text: "Settings › General › Connection log: streams opened and closed, downloads, and what the provider said was in use, so a 2/2 can be traced.", apps: android),
            Change(text: "The top bar shows when the EPG was downloaded as plain text (no refresh button; it refreshes by itself, or from Settings › General). While it downloads: Refreshing EPG with a percentage and a progress bar.", apps: android),
            Change(text: "Home: games starting more than 2 hours from now fold into one row (Later today · 18), like finished games.", apps: android),
            Change(text: "Home: less space between the start time and the teams; upcoming games show just their start time.", apps: android),
            Change(text: "EPG and game screen: channel names line up on the right, right beside what's on, and the name column is only as wide as the longest name needs.", apps: android)
        ]),
        Release(version: "1.76", date: "2026-11-18", time: "01:05", title: "Every app lined up", changes: [
            Change(text: "Home: the teams line up around the @ on every row, with the first team's score before its name.", apps: tvAndroid),
            Change(text: "Settings: Playback has its own section, and every setting reads more clearly (white title, grey detail, the value in orange).", apps: tvAndroid),
            Change(text: "The now-playing bar no longer shows what's next; channel sports (like pickleball) show each stream's resolution, frame rate and sound instead of what's next.", apps: tvAndroid),
            Change(text: "Home: finished games fold into one line (Finished · 6); click it to show them.", apps: [.mac, .tv, .ios]),
            Change(text: "Home: the number of streams per game is gone; 4K games still show a 4K tag.", apps: [.mac, .tv, .ios]),
            Change(text: "Categories with \"adult\" in the name start out in Settings › Hidden, where you can show them again. The Adult categories switch is gone.", apps: [.mac, .tv, .ios]),
            Change(text: "Settings › Hidden: categories and channels you've hidden, to show them again.", apps: [.mac, .ios]),
            Change(text: "Show finished games is gone from Settings (finished games fold on Home instead).", apps: [.mac, .ios]),
            Change(text: "The sound (Stereo, 5.1 Dolby...) shows next to the resolution and frame rate while a stream plays.", apps: [.mac, .tv]),
            Change(text: "Game screen and EPG: streams you've played show their resolution, frame rate and sound; the game screen shows them where what's next used to be.", apps: tv),
            Change(text: "The now-playing bar shows the frame rate and sound too.", apps: tv),
            Change(text: "Home and the tabs: moving through them only shows a page once you stop on it, so passing several is quicker.", apps: tv),
            Change(text: "Team and league logos are downloaded at the size they're shown.", apps: [.mac, .tv, .ios])
        ], titleApps: [.mac, .tv, .ios, .android]),
        Release(version: "1.75", date: "2026-11-18", time: "00:35", title: "Adult categories in Hidden", changes: [
            Change(text: "The Adult categories switch is gone: any category with \"adult\" in its name now starts out in Settings › Hidden, where you can show it again like anything else you've hidden.", apps: android)
        ]),
        Release(version: "1.74", date: "2026-11-18", time: "00:25", title: "Quicker Home, tags on the game screen", changes: [
            Change(text: "Home: finished games fold into one row at the bottom (Finished · 6); click it to show them. Pages draw only what's live or coming up, so moving between sports is quicker.", apps: android),
            Change(text: "Home: the number of streams per game is gone (less to draw); 4K games still show a 4K tag.", apps: android),
            Change(text: "Switching sports, categories or channel lists reuses the rows already on screen instead of building new ones.", apps: android),
            Change(text: "Game screen: each stream shows its resolution, frame rate and sound where the next programme used to be (once you've played it).", apps: android)
        ]),
        Release(version: "1.73", date: "2026-11-17", time: "23:59", title: "Sound on Bluetooth headphones, and the sound shown", changes: [
            Change(text: "Channels with Dolby sound (most 4K ones) play through Bluetooth headphones and speakers: the app decodes it when the TV box can't. Over HDMI it still goes to the TV as before.", apps: android),
            Change(text: "Connecting or disconnecting headphones while a Dolby channel plays reopens it for the new output, so the sound doesn't drop.", apps: android),
            Change(text: "The sound is shown next to the resolution and frame rate (Stereo, 5.1 Dolby, Atmos...): in full screen, in the bar along the bottom, and on each stream you've played on the game screen and in the EPG.", apps: android),
            Change(text: "Game screen and EPG: streams you've played show their real frame rate too, not just the resolution.", apps: android)
        ], titleApps: [.android]),
        Release(version: "1.72", date: "2026-11-17", time: "23:15", title: "Lighter Home and EPG", changes: [
            Change(text: "Team and league logos are downloaded at the size they're shown, not as large images shrunk on the TV.", apps: android),
            Change(text: "When the scores update, only the games that changed are drawn again (not every row on Home).", apps: android),
            Change(text: "EPG: what's on now and next is worked out once per programme, so long categories scroll more smoothly.", apps: android)
        ]),
        Release(version: "1.71", date: "2026-11-17", time: "22:55", title: "Faster moving through lists", changes: [
            Change(text: "Home: moving through the sports only draws a sport's games once you stop on it, so flipping past several is quicker. Clicking, or pressing right into the games, is instant.", apps: android),
            Change(text: "The tabs: going from Home to Settings no longer draws the EPG on the way past. Pressing down into a page is instant.", apps: android),
            Change(text: "EPG and game screen: moving through the categories only draws a category's channels once you stop on it.", apps: android)
        ]),
        Release(version: "1.70", date: "2026-11-17", time: "22:40", title: "Smooth, clear 4K in full screen", changes: [
            Change(text: "Full screen always uses the fast video path, like other IPTV apps: 4K is smooth and HDR shows at the right brightness. Whether the TV switches into HDR is up to its own Match content setting, so the HDR in full screen switch is gone.", apps: android),
            Change(text: "Going from the corner player to full screen starts the video decoder fresh, so the picture no longer turns fuzzy and unwatchable (Chromecast with Google TV).", apps: android),
            Change(text: "A frozen stream is closed before it's reopened, so the restart no longer counts as two connections (2/2).", apps: android),
            Change(text: "Streams that don't say their frame rate (most 4K) get it counted from the picture, so the fps badge shows and the TV can match it.", apps: android)
        ]),
        Release(version: "1.69", date: "2026-11-17", time: "22:20", title: "Installs on older Fire TV Sticks", changes: [
            Change(text: "Courtside now installs on Android 7.1, so older Fire TV Sticks (Fire OS 6) can run it.", apps: android)
        ]),
        Release(version: "1.68", date: "2026-11-17", time: "21:53", title: "More channels for each game", changes: [
            Change(text: "Games also list their Canadian, UK and European channels (Sportsnet, TSN, Sky…) and those channels' 4K feeds, from the official NHL, NBA and MLB schedules and a table of who holds the rights, like on Apple TV. Networks that only usually carry a league are under Local and likely.", apps: android),
            Change(text: "Channel sports (Fighting, pickleball…) show their streams straight away when the app opens, instead of after today's scores load.", apps: android)
        ]),
        Release(version: "1.67", date: "2026-11-17", time: "20:00", title: "Tidier Settings, slimmer now-playing bar, hold Play/Pause for full screen", changes: [
            Change(text: "Settings: the section list and the settings beside it line up the same way as Home and the EPG.", apps: tv),
            Change(text: "The now-playing bar sits at the very bottom of the screen and is slimmer (no big empty strip under it).", apps: tv),
            Change(text: "Hold Play/Pause on the remote: the player in the corner goes full screen (holding Back is kept by the Apple TV for its Home screen). A short press still stops it.", apps: tv)
        ]),
        Release(version: "1.66", date: "2026-11-17", time: "15:20", title: "Steadier EPG focus, no screensaver mid-game", changes: [
            Change(text: "EPG: Back from full screen goes back to the channel you were watching, not the category.", apps: android),
            Change(text: "EPG: opening or leaving a group no longer flashes the EPG time at the top; leaving a group lands on that group.", apps: android),
            Change(text: "The screensaver no longer comes on while something is playing (it stopped the stream on Chromecast).", apps: android)
        ]),
        Release(version: "1.65", date: "2026-11-17", time: "14:55", title: "Apple TV and Android TV lined up", changes: [
            Change(text: "Settings: the sections are in the same order as on Android TV (Account, General, Hidden, Changelog). Mini player and Show finished games are gone: neither did anything on the Apple TV.", apps: tv),
            Change(text: "Settings › Account checks the connection count each time you open it.", apps: tv),
            Change(text: "EPG: what's playing is only in the bar along the bottom (the extra panel under the categories is gone), and the channel that's playing is orange in the list.", apps: tv),
            Change(text: "EPG: Done on the Filter keyboard goes to the first result.", apps: tv),
            Change(text: "Game screen: with no streams found, a Back to the games button.", apps: tv),
            Change(text: "Long messages (like update problems) stay on screen for 12 seconds instead of 5.", apps: tv),
            Change(text: "The connection count is checked 20 seconds after you switch streams (not 5, when the provider still counted the old one), and every minute while something plays.", apps: [.mac, .tv, .ios]),
            Change(text: "Hiding a sport says Settings › Hidden brings it back (it said Settings › Sports). Settings › Hidden explains that a hidden sport is switched off.", apps: android)
        ], titleApps: [.tv, .android]),
        Release(version: "1.64", date: "2026-11-17", time: "14:38", title: "Lighter Lite mode", changes: [
            Change(text: "Lite mode has no player in the corner: a channel or stream opens straight in full screen, and Back stops it (freeing the connection).", apps: android),
            Change(text: "Lite mode has no live scores: today's games load once when the app opens, with no scores or game clocks, and nothing is fetched or re-matched every minute.", apps: android)
        ]),
        Release(version: "1.63", date: "2026-11-17", time: "14:21", title: "Room above the now-playing bar", changes: [
            Change(text: "The now-playing bar has the same gap above it as the player has below, so lists scrolling under it don't look squished.", apps: tvAndroid),
            Change(text: "If the app closes unexpectedly, the next start says why, and Settings › General shows the details (kept on the TV only).", apps: android)
        ]),
        Release(version: "1.62", date: "2026-11-17", time: "14:01", title: "Apple TV catches up", changes: [
            Change(text: "Home: every sport is a list like the EPG, one line per game (status, the teams and scores, the number of streams), under a heading per league. Upcoming games are grey, so live games stand out in white.", apps: tvAndroid),
            Change(text: "What's playing is on one line along the very bottom of the screen, under the player, on every page. Pages scroll under it.", apps: tvAndroid),
            Change(text: "Hold the select button on a sport on Home, or a category or channel in the EPG, to favourite or hide it. A hidden sport is switched off: no scores fetched and nothing matched for it. Settings › Hidden lists everything hidden to show it again, and replaces Settings › Sports.", apps: tv),
            Change(text: "Hidden sports and leagues are switched off: their scores aren't fetched and nothing is matched for them. Showing one again fetches it straight away.", apps: [.mac, .ios]),
            Change(text: "Full screen: no \"Opening…\" message, and flipping shows the channel only in the bar at the bottom.", apps: tv),
            Change(text: "Coming up from the games on Home lands on the selected league chip (All, or the league).", apps: tvAndroid),
            Change(text: "The update button checks and installs in one press.", apps: android),
            Change(text: "Holding the select button opens its menu and leaves it open when you let go, so you can choose.", apps: android)
        ], titleApps: [.tv]),
        Release(version: "1.61", date: "2026-11-17", time: "13:12", title: "Home as a guide, now-playing bar", changes: [
            Change(text: "Home: every sport is a list like the EPG (status, the teams and scores, and the number of streams), with a heading per league, instead of score cards.", apps: android),
            Change(text: "What's playing is in a bar along the bottom beside the player, across to the right edge, on every page. Pages scroll under it, and the row you're on always stays above it.", apps: android),
            Change(text: "Flipping channels uses one connection: streams now open as TS first (closed the moment you switch away) instead of HLS, which the provider kept counting for a while after each flip. Settings › General › Stream format switches back.", apps: android),
            Change(text: "Full screen: no \"Opening…\" message, and flipping shows the channel only in the bar at the bottom.", apps: android),
            Change(text: "Hold the select button on a sport on Home, or a category or channel in the EPG, to favourite or hide it. A hidden sport is switched off: no scores fetched and nothing matched for it.", apps: android),
            Change(text: "Settings › Hidden lists everything hidden (sports, categories and channels) to show it again. It replaces Settings › Sports.", apps: android),
            Change(text: "Pressing up from the player goes to the panel above it, not the top bar.", apps: android),
            Change(text: "Channel names in every guide-style list (EPG, game screens, channel sports on Home) stay on one line, using the width of the screen. Channel sports on Home list their channels under the category they come from.", apps: tvAndroid),
            Change(text: "EPG: the channel column is wide enough for long channel names.", apps: mac)
        ], titleApps: android),
        Release(version: "1.60", date: "2026-11-17", time: "11:49", title: "What's playing above the player", changes: [
            Change(text: "EPG: what's playing (now, its times and progress, and what's next) sits in its own section under the categories, just above the player, so the schedule starts at the top.", apps: tvAndroid),
            Change(text: "The EPG shows straight away after an update or reopening, from the saved guide, instead of a few minutes later once today's scores are in.", apps: android)
        ], titleApps: [.tv, .android]),
        Release(version: "1.59", date: "2026-11-17", time: "11:29", title: "Every stream under All", changes: [
            Change(text: "Game screen: All lists every stream (local and likely channels too), under headings for each group (USA, Local and likely…). Channel names stay on one line, using the space there is.", apps: tvAndroid),
            Change(text: "Home: scrolling through the sports no longer flickers; a sport's games show once you pause on it.", apps: android)
        ], titleApps: [.tv, .android]),
        Release(version: "1.58", date: "2026-11-17", time: "11:00", title: "EPG favourites", changes: [
            Change(text: "EPG favourites: hover a category or channel and click its heart (or right-click it). Favourite channels get their own Favourites list at the top, favourite categories are listed first, and favourite channels come first in their category.", apps: mac),
            Change(text: "EPG favourites: hold the select button on a category or channel and choose Add to Favourites. Favourite channels get their own Favourites list at the top, favourite categories are listed first, and favourite channels come first in their category.", apps: tvAndroid),
            Change(text: "EPG favourites: tap the heart on a category or channel. Your favourites sit along the bottom above the filter (categories, a line, then channels), and favourites come first in every list.", apps: ios),
            Change(text: "EPG: swipe from the left edge to go back, like other iPhone apps; the back button is at the top.", apps: ios),
            Change(text: "Switching streams closes the old one first and waits a moment before opening the next, so it never uses a second connection. Flipping quickly through channels only opens the one you stop on.", apps: everywhere),
            Change(text: "A game screen starts with a stream that isn't 4K, now also when the 4K only shows in the category name or the picture it played before.", apps: everywhere),
            Change(text: "Channels and the guide are downloaded fresh every 6 hours by default (was 12).", apps: everywhere),
            Change(text: "What's new only lists the changes for this app.", apps: everywhere),
            Change(text: "The bar of icons along the bottom of Home and Settings is centred.", apps: ios),
            Change(text: "Game screen: \"Local stations and likely channels\" no longer repeats its name inside when opened.", apps: ios),
            Change(text: "Updating: if the first install doesn't take (common on Chromecast), the app tries again by itself, and frees memory before the installer opens.", apps: android)
        ], titleApps: everywhere),
        Release(version: "1.57", date: "2026-11-17", time: "10:35", title: "Apple TV matches Android TV", changes: [
            Change(text: "The player is in the bottom-left corner on every tab, just the video, with each tab's left panel on top of it and the page to its right from the top.", apps: tv),
            Change(text: "Home: sports are grouped with lines between them (live scores, channel sports like pickleball, nothing today); a channel sport shows its channels as an EPG list.", apps: tv),
            Change(text: "Game screen: a mini EPG for the game, its stream categories on the left (All first) and the channels on the right with now, next and quality.", apps: tv),
            Change(text: "Settings: the section icons in the bottom bar are all centred.", apps: ios)
        ]),
        Release(version: "1.56", date: "2026-11-17", time: "10:17", title: "Live Now in a grid", changes: [
            Change(text: "Home › Live Now: the live games are in one grid of rows, like the TV apps, instead of a sideways-scrolling row per sport. Each card shows its league.", apps: mac),
            Change(text: "Switching streams closes the old one first, and the connection count is checked once you've settled on a stream (20 seconds after the last switch) and every minute while playing, so it no longer shows 2 while only one plays.", apps: android)
        ]),
        Release(version: "1.55", date: "2026-11-17", time: "00:51", title: "Fighting, channel sports, tidier panels", changes: [
            Change(text: "UFC is now Fighting, with boxing added: boxing shows and channels from the guide join UFC's schedule.", apps: everywhere),
            Change(text: "Home's sports are grouped, with a line between each group: sports with live scores, then sports shown as channels (like pickleball), then sports with nothing today.", apps: android),
            Change(text: "A sport with channels but no live scores (like pickleball) shows its channels as an EPG list instead of score cards.", apps: android),
            Change(text: "Channel names can use two lines, so long names aren't cut off. Enter on the keyboard closes it and goes to the first EPG result.", apps: android),
            Change(text: "The side panels stop the same distance above the player as the player is from the bottom of the screen.", apps: android),
            Change(text: "Settings: \"Hide adult categories\" is now \"Adult categories\", off by default. The grouping option left Settings; it's on the EPG page, now called Auto-Group.", apps: everywhere),
            Change(text: "Top bar, left: connections in use (1/2) and \"EPG 9:10 PM\", which downloads the channels and guide again when clicked.", apps: [.mac, .tv, .android])
        ]),
        Release(version: "1.54", date: "2026-11-17", time: "00:12", title: "Lite mode for less powerful TVs", changes: [
            Change(text: "Lite mode (Settings › General), on by default on every TV except an Nvidia Shield: no zoom when moving around, no team logos on Home cards, and the fastest way of drawing video, the small player included, so scrolling stays smooth while it plays.", apps: android)
        ]),
        Release(version: "1.53", date: "2026-11-16", time: "23:48", title: "Game screen as a mini EPG", changes: [
            Change(text: "Game screen: a mini EPG for the game. Its stream categories are on the left (All first, then each section, Foreign, and Local), and the channels on the right with what's on now and next and each stream's quality.", apps: android),
            Change(text: "Reopening the app shows each game's streams straight away (from last time) while today's are worked out again.", apps: android)
        ]),
        Release(version: "1.52", date: "2026-11-16", time: "23:30", title: "Much faster on Chromecast", changes: [
            Change(text: "Faster everywhere, especially on the Chromecast with Google TV: the app is prepared for speed when it's installed, Home works out its lists once instead of on every move, stream matching runs at low priority and only when the schedule actually changes, the guide keeps the next 8 hours, the EPG Filter searches in the background, and logos use less memory.", apps: android),
            Change(text: "On low-memory players (like the Chromecast), full screen uses the faster video path.", apps: android)
        ]),
        Release(version: "1.51", date: "2026-11-16", time: "23:10", title: "Smaller app, steadier picture", changes: [
            Change(text: "Opening a game starts with its first stream that isn't 4K (or the first one, if they're all 4K).", apps: everywhere),
            Change(text: "The app is much smaller, so updates need far less free space on the TV.", apps: android),
            Change(text: "HDR is off by default: full screen shows everything in standard range, so the TV doesn't switch modes. Turn it on in Settings › General › HDR in full screen.", apps: android),
            Change(text: "Game screen: the streams use the whole page, flowing around the player in the corner (the game name above the player is gone).", apps: android),
            Change(text: "EPG: the category list uses the same text size as the other side panels.", apps: android)
        ]),
        Release(version: "1.50", date: "2026-11-16", time: "22:42", title: "Clearer update problems", changes: [
            Change(text: "Before installing an update, Courtside checks there's enough free space and says how much is needed if there isn't.", apps: android),
            Change(text: "If Android's installer says \"App not installed\", Courtside explains the usual fix when you're back (free up storage, or reinstall with Downloader). The downloaded update file is deleted once it's installed.", apps: android)
        ]),
        Release(version: "1.49", date: "2026-11-16", time: "22:32", title: "Player bottom left", changes: [
            Change(text: "The player is in the bottom-left corner on every tab, with each tab's left panel on top of it and the page to its right from the top.", apps: android),
            Change(text: "Game screen: the game's name and status sit above the player; the streams fill the right.", apps: android)
        ]),
        Release(version: "1.48", date: "2026-11-16", time: "22:27", title: "Steadier pickleball cards", changes: [
            Change(text: "Pickleball: only shows on now or later today (nothing from after midnight).", apps: everywhere),
            Change(text: "Pickleball cards no longer disappear and come back every minute when scores update.", apps: everywhere)
        ]),
        Release(version: "1.47", date: "2026-11-16", time: "22:22", title: "Update screen is back", changes: [
            Change(text: "Install update uses Android's installer screen again (confirm, then \"App installed\" with Open) instead of closing the app. If Courtside isn't allowed to install apps yet, the switch for it still opens first.", apps: android)
        ]),
        Release(version: "1.46", date: "2026-11-16", time: "22:17", title: "Player top left, pages beside it", changes: [
            Change(text: "The player is back in the top-left corner on every tab, just the video. Each tab's left panel (sports, EPG categories, Settings sections) sits under it at the same width, and the page starts right beside it at the top.", apps: android),
            Change(text: "Game screen: streams start beside the player and wrap underneath it.", apps: android)
        ]),
        Release(version: "1.45", date: "2026-11-16", time: "21:56", title: "One card per pickleball channel", changes: [
            Change(text: "Pickleball: each pickleball channel is one card (showing what's on now) instead of a card for every show in its schedule. Pickleball shows on other channels still get their own cards.", apps: everywhere)
        ]),
        Release(version: "1.44", date: "2026-11-16", time: "21:53", title: "Install update gets the newest", changes: [
            Change(text: "Install update checks once more first, so it always installs the newest version (not one that's already been replaced).", apps: android)
        ]),
        Release(version: "1.43", date: "2026-11-16", time: "21:44", title: "Player in the corner", changes: [
            Change(text: "The player sits in the top-right corner on every tab, with what's playing to its left. Pages use the space beside and below it.", apps: android),
            Change(text: "Home: the left column is sport icons and live counts, top to bottom.", apps: android),
            Change(text: "EPG: the Filter and categories start at the top; \"Group similar categories\" is now just Group; the category column is narrower.", apps: android),
            Change(text: "Settings: a narrower section list.", apps: android),
            Change(text: "Updates install through Android's package installer, which works on Google TV sets (like Sony) too. If Courtside isn't allowed to install apps yet, the switch for it opens first. A cut-off download is caught before installing.", apps: android)
        ]),
        Release(version: "1.42", date: "2026-11-16", time: "21:16", title: "Back to the smoother player", changes: [
            Change(text: "Going between full screen and the player at the top is seamless again (the stream isn't reopened).", apps: android),
            Change(text: "Home: the sport names are back in the left column, lined up with the player.", apps: android)
        ]),
        Release(version: "1.41", date: "2026-11-16", time: "20:56", title: "Edit your account", changes: [
            Change(text: "Settings › Account › Edit account: change the server, username or password. The new details are checked before they're saved; a different account starts fresh with its own channels.", apps: everywhere),
            Change(text: "The connection count is checked again a few seconds after a stream starts or stops, and each time you open Settings › Account.", apps: android),
            Change(text: "New versions are checked for every 30 minutes while the app is open, so \"Install update\" appears on its own.", apps: android),
            Change(text: "Home: the sport's name shows above its games, beside its leagues when it has more than one.", apps: android)
        ]),
        Release(version: "1.40", date: "2026-11-16", time: "20:38", title: "Pickleball channels, version button", changes: [
            Change(text: "Pickleball: everything on a pickleball channel in the next six hours shows as an event (not only shows with \"pickleball\" in the title), and the pickleball channels themselves follow after the events.", apps: everywhere),
            Change(text: "Top right: the version is now the button. Click it to check for a new version; when there is one it becomes the update button. Channels refresh on their own, or from Settings › General › Refresh now.", apps: [.mac, .tv, .android]),
            Change(text: "Anyone still on the old 6-hour refresh is moved to the new 12-hour default.", apps: everywhere),
            Change(text: "Home: the left column is just icons and live counts, always the same width, and cards are sized for each sport, so more fit on every row (Live Now included).", apps: android),
            Change(text: "Going back from full screen no longer makes the picture flicker green.", apps: android)
        ]),
        Release(version: "1.39", date: "2026-11-16", time: "00:56", title: "Simpler settings", changes: [
            Change(text: "Settings has four sections: Account, Sports, General (playback, games, EPG and updates together) and Changelog (what used to be What's new).", apps: everywhere),
            Change(text: "Channels and the guide are downloaded fresh every 12 hours by default (was 6).", apps: everywhere),
            Change(text: "Home: \"Nothing live right now\" no longer shrinks the page to a narrow strip.", apps: ios)
        ]),
        Release(version: "1.38", date: "2026-11-16", time: "23:59", title: "Home fits more games", changes: [
            Change(text: "Home: the left column stays lined up with the player (it no longer shrinks), so moving to the games is smooth.", apps: tvAndroid),
            Change(text: "Home: score cards are just wide enough for their teams and scores instead of stretching, so more fit on screen.", apps: tvAndroid),
            Change(text: "Live Now: live games from different sports share rows (each card shows its league) instead of one row per sport.", apps: tvAndroid)
        ]),
        Release(version: "1.37", date: "2026-11-15", time: "23:54", title: "Chromecast fixed", changes: [
            Change(text: "Chromecast no longer crashes the app: Google's Cast toolkit couldn't read the app's long build number. Chromecast switches itself back on with this update.", apps: ios)
        ]),
        Release(version: "1.36", date: "2026-11-15", time: "23:22", title: "Tidier settings, smoother filter", changes: [
            Change(text: "Settings: one section at a time, picked from a bar at the bottom like Home's sports. No more Edit button.", apps: ios),
            Change(text: "Game screen: the filter box only shows when there are more than 10 streams.", apps: ios),
            Change(text: "EPG: the filter searches in the background, so typing stays smooth on a big channel list.", apps: mac),
            Change(text: "A bigger home-screen banner, the same width as other apps.", apps: android),
            Change(text: "The player at the top no longer switches the TV into HDR (or another refresh rate) for a 4K stream; full screen still shows HDR.", apps: android),
            Change(text: "Hold Back while something plays at the top to open it full screen.", apps: android),
            Change(text: "Right at the end of a row of streams or games goes on to the next row, and left at the start goes back.", apps: android),
            Change(text: "Home: moving between the sports and the games is smooth; the cards stretch instead of jumping between layouts.", apps: android),
            Change(text: "Game screen: stream cards are all the same height.", apps: mac)
        ]),
        Release(version: "1.35", date: "2026-11-15", time: "22:57", title: "Saved channels, steadier filter, Chromecast fix", changes: [
            Change(text: "Game screen: streams no longer list why they matched (\"channel name has the teams\" and so on).", apps: everywhere),
            Change(text: "Channels and the guide are saved and reused for 6 hours (Settings › Updates), so opening the app or installing an update doesn't download them again.", apps: android),
            Change(text: "The player at the top no longer switches the TV's refresh rate when a stream (like a 4K one) starts; only full screen does.", apps: android),
            Change(text: "Moving right past the last stream (or left past the first) stays put instead of jumping to the top bar.", apps: android),
            Change(text: "EPG: the filter switches to results only once they're ready, so the list no longer jumps around on the second letter.", apps: mac),
            Change(text: "Chromecast now starts after the app has finished opening. If it ever makes the app close while starting, it's switched off so Courtside still opens, and Settings › Playback can turn it back on.", apps: ios)
        ]),
        Release(version: "1.34", date: "2026-11-15", time: "22:45", title: "Streams play on Android TV", changes: [
            Change(text: "Streams open as HLS first, like the iPhone app, and if one shows no picture within 8 seconds the TS version is tried. Settings › Playback › Stream format switches the order.", apps: android),
            Change(text: "Streams that start between keyframes no longer stay black, and the player now follows redirects and identifies itself the way VLC does.", apps: android),
            Change(text: "The Filter box on the EPG only opens the keyboard when you click it, not when you move onto it.", apps: android)
        ]),
        Release(version: "1.33", date: "2026-11-15", time: "22:15", title: "Android TV works like the Apple TV app", changes: [
            Change(text: "Moving left from the games goes back to the sport you were on, and Back from a game, a stream or full screen lands where you came from.", apps: android),
            Change(text: "The EPG: categories grouped like the Apple TV app (Sports, Country, 24/7, Movies…), what's on now and next for every channel, and one Filter box for categories, channels and shows.", apps: android),
            Change(text: "Home: the sports you favourite come first, games are grouped by league, cards show the stream count and 4K, and the left column shrinks while you're on the games.", apps: android),
            Change(text: "Game screen: the score and box score until a stream plays, foreign streams and local stations behind buttons, and each stream's real quality and frame rate once it has played.", apps: android),
            Change(text: "Full screen: a stream that stalls for 10 seconds or stops switches to the next one (USA and Canada first). Play/Pause outside full screen stops the player at the top.", apps: android),
            Change(text: "Settings like the Apple TV app: show, hide and favourite sports and leagues, hide SD streams and adult categories, buffer, and What's new.", apps: android)
        ]),
        Release(version: "1.32", date: "2026-11-15", time: "20:50", title: "Courtside for Android TV", changes: [
            Change(text: "First Android TV version, for the Nvidia Shield and Chromecast with Google TV: sign in, today's games by sport and league, every stream for a game in sections, the player at the top and full screen (up/down to switch streams), refresh-rate matching, and updates that download on their own.", apps: android)
        ]),
        Release(version: "1.31", date: "2026-11-15", time: "20:10", title: "Even more screen", changes: [
            Change(text: "Less space above Home / EPG / Settings: the same small margin as the sides.", apps: tv),
            Change(text: "The hint under the player's title is gone.", apps: tv)
        ]),
        Release(version: "1.30", date: "2026-11-15", time: "19:25", title: "Frozen streams fix themselves", changes: [
            Change(text: "A stream that freezes for 4 seconds restarts on its own, quietly. If it keeps freezing (3 times in 2 minutes), the app says so and moves to the next stream for the game.", apps: all),
            Change(text: "The player at the top is about 12% bigger, the left column on Home matches its width, and the games line up with the text beside the video.", apps: tv)
        ]),
        Release(version: "1.29", date: "2026-11-15", time: "19:10", title: "Controls in thumb reach", changes: [
            Change(text: "Home: sports and leagues are at the bottom, above the tabs, starting from the right edge (Live Now and \"All\" nearest your thumb). Sports with no games today are left out.", apps: ios),
            Change(text: "EPG: the filter box, Group and the way back out of a group are at the bottom too.", apps: ios),
            Change(text: "Settings: Sign out is on the right, and What's new opens with only the latest update expanded.", apps: ios)
        ]),
        Release(version: "1.28", date: "2026-11-15", time: "18:55", title: "No repeated score", changes: [
            Change(text: "The score is no longer shown beside the video or on the game screen while one of the game's streams plays: the broadcast already shows it. The game screen still shows the score when nothing from that game is playing.", apps: all)
        ]),
        Release(version: "1.27", date: "2026-11-15", time: "18:35", title: "Picture in Picture and swiping", changes: [
            Change(text: "Closing the Picture in Picture window no longer ends everything: open the app again and the stream carries on in the player at the top.", apps: ios),
            Change(text: "Full screen: swiping goes back to the player at the top instead of changing stream (the arrows still switch streams).", apps: ios),
            Change(text: "Back after leaving full screen on a game screen goes back to Home instead of leaving the app.", apps: tv),
            Change(text: "After full screen, the highlight goes back to the stream (or EPG channel) you were watching.", apps: tv),
            Change(text: "Player: as you drag it bigger, the title, score and game info beside the video shrink to fit instead of disappearing.", apps: mac)
        ]),
        Release(version: "1.26", date: "2026-11-15", time: "18:30", title: "Apple TV focus fixes", changes: [
            Change(text: "Move up from a page onto the player's video and click it for full screen.", apps: tv),
            Change(text: "Home: the left column is as wide as the player's video above it.", apps: tv),
            Change(text: "Home: going back left from the games lands on the sport you came from.", apps: tv),
            Change(text: "4K channels only go at the top when their name or guide shows this game. A 4K channel that's just the network's 4K feed (often event-only) moves to \"Local stations and likely channels\", or is left out if its guide shows something else.", apps: all)
        ]),
        Release(version: "1.25", date: "2026-11-15", time: "18:15", title: "Tidier player and stream cards", changes: [
            Change(text: "Player: dragging it bigger stops at half the window, and what's beside it adapts (leaving out the venue and times, then the title) so it stays readable. The rest of the page no longer gets pushed off screen.", apps: mac),
            Change(text: "Game screen: each stream card is as wide as its text, so more fit on a row.", apps: mac),
            Change(text: "Game screen: no Back button (the remote's Back button goes back).", apps: tv),
            Change(text: "4K: a stream only counts as 4K (top of the list, and the 4K badge on Home) when its name says 4K or UHD.", apps: all)
        ]),
        Release(version: "1.24", date: "2026-11-15", time: "17:55", title: "More room on the Apple TV", changes: [
            Change(text: "Home and game screens use the full width of the TV, lined up with the player at the top.", apps: tv),
            Change(text: "Home: when you move onto the games, the left column shrinks to icons and live counts, leaving more room for scores.", apps: tv)
        ]),
        Release(version: "1.23", date: "2026-11-15", time: "17:35", title: "Smooth back from full screen", changes: [
            Change(text: "Full screen now opens within the same screen (like the Mac), so going back leaves the stream playing in the player at the top, with no black picture and no reconnect.", apps: tv),
            Change(text: "Home, game screens, EPG and Settings now line up with the player at the top and use the full width of the TV.", apps: tv)
        ]),
        Release(version: "1.22", date: "2026-11-15", time: "17:00", title: "Filter in the top bar", changes: [
            Change(text: "The filter box is in the top bar on the EPG and game screens, and stays put while you type.", apps: mac),
            Change(text: "The version number is in the top bar.", apps: macTV),
            Change(text: "Almost no border on the left and right: everything uses the full width of the TV.", apps: tv)
        ]),
        Release(version: "1.21", date: "2026-11-15", time: "16:35", title: "Apple TV Home tidy-up", changes: [
            Change(text: "Home: moving across the league chips (All, NBA, WNBA…) switches straight away, no click needed.", apps: tv),
            Change(text: "Home: the live count line is gone; live games show as an orange number on the league chips and in the left column.", apps: tv),
            Change(text: "Sports are listed favourites first, then ones with live games, then games still to come, then the rest.", apps: tvIOS)
        ]),
        Release(version: "1.20", date: "2026-11-15", time: "16:30", title: "Filters, tabs and a tidier iPhone", changes: [
            Change(text: "The search boxes are now called Filter.", apps: all),
            Change(text: "Game screen: the filter sits in the middle of the first line, and only appears when there are more streams than fit on screen.", apps: mac),
            Change(text: "Home: sports down the left, and the sport's leagues as chips across the top (like the Apple TV).", apps: mac),
            Change(text: "EPG: the filter works as soon as you press Done on the keyboard, with a \"Results for…\" heading.", apps: tv),
            Change(text: "Closing full screen no longer leaves the player at the top black.", apps: tvIOS),
            Change(text: "Home, EPG and Settings switch as you move across them, no click needed.", apps: tv),
            Change(text: "Home: game cards stretch to fill the width of the screen.", apps: tv),
            Change(text: "The spinning \"buffering\" sign only shows before a stream first appears (it used to flicker on while streams played fine).", apps: tvIOS),
            Change(text: "Home: the \"Updated\" line is gone (it's in Settings; pull down to refresh), and sports show as icons with counts.", apps: ios),
            Change(text: "Game screen: no back button or title bar (swipe from the left edge to go back).", apps: ios),
            Change(text: "Player: the score and channel are on one line, and tapping the video shows the quality and buttons over it.", apps: ios)
        ]),
        Release(version: "1.19", date: "2026-11-15", time: "15:35", title: "Updates from one place", changes: [
            Change(text: "Updates now come from the main Courtside page on GitHub.", apps: mac),
            Change(text: "If an update has downloaded and you just quit, it installs on the way out, so the next launch is the new version.", apps: mac)
        ]),
        Release(version: "1.18", date: "2026-11-15", time: "14:20", title: "More room for what matters", changes: [
            Change(text: "EPG: the panel above the guide is gone; what's on now, what's next and \"All streams for this game\" are in the player strip, and the category's name sits at the left of the time row.", apps: mac),
            Change(text: "Game screen: the search box is at the right end of the first section's line instead of its own row.", apps: mac),
            Change(text: "EPG: the channel you're on is described in two short lines, so the channel list starts higher.", apps: tv),
            Change(text: "Game screen: the score is in the player at the top while one of the game's streams plays, so the streams start higher.", apps: ios),
            Change(text: "iPad: the player sits inside the page (on Home, in the right-hand column) instead of pushing the sidebar down.", apps: ios)
        ]),
        Release(version: "1.17", date: "2026-11-15", time: "13:05", title: "Apple TV player strip and less repeated text", changes: [
            Change(text: "Home: the sport you picked on the left (or in the chips) isn't repeated as a big title above the games.", apps: all),
            Change(text: "One player strip under the top bar on every screen, like the Mac and iPhone: it keeps playing as you move around, shows the score beside the video for games, and never gets in the way of moving with the remote. Click the playing stream again for full screen; Play/Pause stops it.", apps: tv),
            Change(text: "Closing full screen always leaves the stream playing in the player at the top.", apps: all),
            Change(text: "Player: no more dragging to resize; the hide/show button stays.", apps: ios),
            Change(text: "Settings: the section you picked on the left isn't repeated as a title, and the \"Changes save automatically\" line is gone.", apps: macTV)
        ]),
        Release(version: "1.16", date: "2026-11-15", time: "12:35", title: "Score stays with the player", changes: [
            Change(text: "The score stays in the player strip when you move to the EPG or Settings while a game's stream plays.", apps: mac),
            Change(text: "The connection count is gone from the top bar; Settings shows it exactly as your provider reports it.", apps: all),
            Change(text: "What's new shows each update's version number and the time it came out.", apps: all)
        ]),
        Release(version: "1.15", date: "2026-11-15", time: "12:23", title: "French streams", changes: [
            Change(text: "Game screen: French-language channels (\"CA | French\", RDS, TVA) and Spanish ones in US categories go in Foreign streams, grouped by language.", apps: all)
        ]),
        Release(version: "1.14", date: "2026-11-15", time: "12:17", title: "Score in the player", changes: [
            Change(text: "Game screen: the score and game info sit in the player strip, to the right of the video, while one of the game's streams plays.", apps: mac),
            Change(text: "Player: resolution and frame rate are under the channel name instead of on the video.", apps: mac),
            Change(text: "The player strip is the same size on every screen; on game screens the score shrinks to fit (and grows when you drag the player bigger).", apps: mac)
        ]),
        Release(version: "1.13", date: "2026-11-15", time: "11:46", title: "Player strip everywhere and better updates", changes: [
            Change(text: "The player is the strip under the top bar on every screen, game screens included.", apps: mac),
            Change(text: "Drag the handle under the player to resize it again, on every screen (it stays 16:9).", apps: mac),
            Change(text: "\"Foreign languages\" is now \"Foreign streams\"; English-language Canadian channels are never in it.", apps: all),
            Change(text: "Updates: \"Restart to update\" always installs the newest version, even if several came out since you last restarted. The app checks every 15 minutes.", apps: mac)
        ]),
        Release(version: "1.12", date: "2026-11-15", time: "11:38", title: "Tidier game screen and player", changes: [
            Change(text: "Player: the quality and buttons sit over the bottom of the video and only show when you hover over it.", apps: mac),
            Change(text: "Game screen: foreign-language streams (Spain, Latino, Mexico…) are folded into one \"Foreign languages\" group near the bottom; click it to open it.", apps: all),
            Change(text: "Game screen: local stations and likely channels are a group at the very bottom.", apps: all),
            Change(text: "Game screen: the \"streams found\" line is gone.", apps: mac)
        ]),
        Release(version: "1.11", date: "2026-11-15", time: "11:14", title: "Game screen streams and a slimmer player", changes: [
            Change(text: "Game screen: streams are ordered 4K, then the league's own channels (like NFL Sunday Ticket), then the official broadcasters from the league's home country (USA for the NFL and NBA, Canada then USA for the NHL, UK for the Premier League), then other countries.", apps: all),
            Change(text: "Game screen: foreign-language streams (Latino, Spanish, French…) are hidden unless you switch them on.", apps: all),
            Change(text: "Game screen: click a section (4K, USA, Canada…) to fold it shut or open it.", apps: all),
            Change(text: "Game screen: search box to filter the streams.", apps: macIOS),
            Change(text: "Back is now an arrow in the top bar, left of the connection count (or press ⌘[).", apps: mac),
            Change(text: "Player: shrinking it now folds the whole panel, score included, into one slim bar.", apps: mac),
            Change(text: "Player: resizing stops at the smallest size where the quality and buttons fit on one line; drag past it to shrink to the slim bar.", apps: ios),
            Change(text: "Fixed the game screen scrolling on past the last stream.", apps: mac),
            Change(text: "EPG: one search box for categories and channels. \"NFL\" finds every NFL category and channel; \"Lions\" finds just the channels (or games on now) with the Lions, grouped by category. Click a group to fold it.", apps: all),
            Change(text: "Home: live badges show live out of today's games (\"2/5 LIVE\"), and the date is gone.", apps: all),
            Change(text: "Pop-out player: a separate window for the stream, like a second screen. The app's player shrinks to a slim bar, picking a stream in the app plays it in that window, and full screen puts that window full screen.", apps: mac)
        ]),
        Release(version: "1.10", date: "2026-11-15", time: "10:36", title: "What's new and smarter EPG groups", changes: [
            Change(text: "What's new: this list of changes, in Settings › Updates.", apps: all),
            Change(text: "Player bar: the buttons now sit right under the video: hide video (keeps the sound), full screen and stop.", apps: macIOS),
            Change(text: "Player bar: Stop ends the stream, so it frees a connection right away. The up/down arrows and pause are gone.", apps: macIOS),
            Change(text: "Player bar: drag the handle at the bottom to make the player bigger or smaller (it stays 16:9).", apps: macIOS),
            Change(text: "Pop the player out to its own window (resize it, or put it full screen on another display). Closing the window puts it back.", apps: mac),
            Change(text: "Game screen: the player and the score are combined into one panel.", apps: macTV),
            Change(text: "Game screen: streams no longer draw over the player when you scroll. The \"All streams for this game\" heading is gone.", apps: tv),
            Change(text: "Live Now shows only games that are live right now (no upcoming games or final scores).", apps: all),
            Change(text: "EPG: a category can be in more than one group (\"UK | Sports\" is under both Country › UK and Sports).", apps: all),
            Change(text: "EPG: new Movies group for any category with movies, films or cinema in its name.", apps: all),
            Change(text: "EPG: \"Random\" is now \"Other\".", apps: all),
            Change(text: "EPG: moving onto a group shows all of its channels; opening it and picking a category shows just that one.", apps: tv),
            Change(text: "EPG: an open group starts with \"All … channels\" to see every channel in it at once.", apps: ios),
            Change(text: "Streams no longer reshuffle while you tap through them.", apps: all)
        ]),
        Release(version: "1.9", date: "2026-11-15", time: "09:38", title: "Pinned player", changes: [
            Change(text: "The player is pinned at the top of every screen while something plays, and keeps playing as you move between Home, games, EPG and Settings. It's hidden when nothing is playing.", apps: macIOS),
            Change(text: "Closing full screen leaves the stream playing in the pinned player.", apps: macIOS),
            Change(text: "Tapping the video in full screen brings back the resolution, frame rate and controls.", apps: tvIOS),
            Change(text: "Streams that played sound over a black screen (some 4K channels) now switch to the VLC player automatically, and it remembers those channels.", apps: ios),
            Change(text: "One shortcut on the Mac updates both the Apple TV and the iPhone.", apps: tvIOS)
        ]),
        Release(version: "1.8", date: "2026-11-15", time: "09:21", title: "Score cards that fit", changes: [
            Change(text: "Score cards are sized per sport so every team name and score fits.", apps: all),
            Change(text: "Long scores (cricket) get their own line.", apps: all),
            Change(text: "Opening a game plays its first stream; after that, only clicking plays something else.", apps: all)
        ]),
        Release(version: "1.7", date: "2026-11-15", time: "01:17", title: "Cricket, pickleball, Chromecast and AirPlay", changes: [
            Change(text: "New sports: cricket (current matches in major series) and pickleball (events from the TV guide).", apps: all),
            Change(text: "Apple's player first, with automatic Picture in Picture when you swipe home, and AirPlay.", apps: ios),
            Change(text: "Chromecast support.", apps: ios),
            Change(text: "EPG: cleaner layout, with \"Group\" as a filter beside search.", apps: ios),
            Change(text: "Connection count and last-updated time on the Home page.", apps: ios)
        ]),
        Release(version: "1.6", date: "2026-11-15", time: "00:34", title: "iPhone and iPad app", changes: [
            Change(text: "Courtside for iPhone and iPad: Home, game screens, EPG, Settings and a full-screen player (swipe up/down to change stream).", apps: ios),
            Change(text: "Picture in Picture (stops when the phone locks).", apps: ios)
        ]),
        Release(version: "1.5", date: "2026-11-15", time: "00:03", title: "Navigation and filters", changes: [
            Change(text: "Pressing down from the top tabs starts on the left column on every page.", apps: tv),
            Change(text: "Fixed a crash when leaving full screen.", apps: tv),
            Change(text: "Hide adult categories (on by default) in Settings › EPG.", apps: all),
            Change(text: "The connection count shows 1 as soon as a stream starts here, before the provider catches up.", apps: all),
            Change(text: "Home: a sports-only menu, with league filters above the games.", apps: tv),
            Change(text: "EPG: groups open one level at a time.", apps: tv)
        ]),
        Release(version: "1.4", date: "2026-11-14", time: "23:10", title: "Frame rates and Back everywhere", changes: [
            Change(text: "Frame rates on every stream and in full screen.", apps: all),
            Change(text: "Match the TV's refresh rate to the stream (Settings › Player).", apps: tv),
            Change(text: "Click a stream to preview it, click again for full screen; scrolling no longer starts streams.", apps: tv),
            Change(text: "The Back button on the remote works on every page.", apps: tv),
            Change(text: "Game cards no longer slide under the left column.", apps: tv),
            Change(text: "Fight cards: PPV streams come right after 4K.", apps: all),
            Change(text: "No repeated \"Live Now\" heading; no icon on the Home tab.", apps: macTV),
            Change(text: "Group similar categories toggle and a working refresh button.", apps: tv)
        ]),
        Release(version: "1.3", date: "2026-11-14", time: "22:50", title: "Apple TV redesign", changes: [
            Change(text: "Redesigned to match the Mac: sports down the left, back buttons and better alignment.", apps: tv),
            Change(text: "Your login is kept when the app updates.", apps: tv),
            Change(text: "Live connection count at the top left, checked every 30 seconds and after streams start or stop.", apps: macTV)
        ]),
        Release(version: "1.2", date: "2026-11-14", time: "20:23", title: "Streams and tabs", changes: [
            Change(text: "Each stream shows the category it comes from.", apps: macTV),
            Change(text: "Live TV is now called EPG.", apps: macTV),
            Change(text: "Tied scores are both green.", apps: macTV),
            Change(text: "Home cards show a 4K badge when a 4K stream is available, instead of the network.", apps: macTV),
            Change(text: "A game keeps playing while you look around other tabs, and Home goes back to where you were.", apps: macTV)
        ]),
        Release(version: "1.1", date: "2026-11-14", time: "19:55", title: "First Apple TV version", changes: [
            Change(text: "Courtside for Apple TV: Home, game streams, player, Live TV and Settings.", apps: tv)
        ]),
        Release(version: "1.0", date: "2026-11-14", time: "19:37", title: "First Mac version", changes: [
            Change(text: "Courtside for Mac, with updates installed from inside the app.", apps: mac),
            Change(text: "Basketball app icon; built for Apple Silicon Macs.", apps: mac),
            Change(text: "The Courtside tab is now called Home.", apps: mac)
        ])
    ]
}
