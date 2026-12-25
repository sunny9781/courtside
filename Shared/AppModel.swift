import Foundation
import CryptoKit
#if !os(tvOS)
import UserNotifications
#endif
import Combine
import Observation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

@MainActor
@Observable
final class AppModel {
    /// 3.157: channels and categories locked with the parental PIN.
    let lock = ChannelLock()

    var credentials: XtreamCredentials? {
        // 3.35: Movies & Shows follows the account that's on.
        didSet { if credentials != oldValue { VodStore.shared.setAccount(credentials) } }
    }
    /// Saved logins (2.91), the one switched on (`credentials`) included. Only one is on at a time.
    private(set) var accounts: [XtreamCredentials] = []
    /// An account is being switched on (Settings shows it until its channels start downloading).
    private(set) var switchingAccount = false
    var account: AccountInfo?
    var categories: [ChannelCategory] = []
    var categoryTree: [CategoryGrouping.Node] = []
    var channels: [Channel] = [] { didSet { redZoneCache = nil } }
    @ObservationIgnored private var redZoneCache: [Channel]?

    /// NFL RedZone channels (their name says RedZone or Red Zone), worked out once per channel list.
    func redZoneChannels() -> [Channel] {
        let channels = self.channels   // read even on a cache hit, so the view redraws when the list changes
        if let redZoneCache { return redZoneCache }
        let list = channels.filter { let n = $0.name.lowercased(); return n.contains("redzone") || n.contains("red zone") }
        redZoneCache = list
        return list
    }
    var channelsByCategory: [String: [Channel]] = [:] { didSet { channelsVersion &+= 1 } }
    /// Goes up whenever `channelsByCategory` changes, so screens can keep their own lists until then (2.28).
    private(set) var channelsVersion = 0
    var channelByID: [Int: Channel] = [:]
    var games: [Game] = [] { didSet { gamesByLeague = Dictionary(grouping: games, by: \.league.id); moveAlerts() } }
    /// 3.37: `games` by league, kept with it, so Home's sections don't filter every game once per league per redraw.
    private(set) var gamesByLeague: [String: [Game]] = [:]
    /// Home's games for a league: today's, or a later day's when a day tab is picked (3.64).
    func games(inLeague id: String) -> [Game] {
        homeDay == 0 ? gamesByLeague[id] ?? [] : (dayGames[ScheduleClient.dayAfter(homeDay)] ?? []).filter { $0.league.id == id }
    }

    /// 3.69: live score games right now (Today only), for the Live Now category.
    var liveGameCount: Int {
        homeDay == 0 ? games.filter { $0.state == .live && !$0.id.hasPrefix("guide-") }.count : 0
    }

    /// 3.69: live games in a league, for the Live Now category.
    func liveGames(inLeague id: String, only4K: Bool = false) -> [Game] {
        guard homeDay == 0 else { return [] }
        return (gamesByLeague[id] ?? []).filter { g in
            g.state == .live && !g.id.hasPrefix("guide-") && (!only4K || mainStreams(g.id).contains(where: \.is4K))
        }
    }

    // MARK: Day tabs (3.64, Sunny)

    /// Sports' day tabs (3.64, expanded to 6 future days in 3.65): 0 = today (the live list), 1...6 = the next six
    /// sports days (start times only, no streams). Keyed by "yyyyMMdd" (3.67) so crossing 5 AM never shows stale days.
    private(set) var homeDay = 0
    private(set) var dayGames: [String: [Game]] = [:]
    private(set) var dayLoading = false
    private var dayTask: Task<Void, Never>?
    @ObservationIgnored private var cachedDayTabsKey = ""
    @ObservationIgnored private var cachedDayTabs: [String] = []

    /// Today, then the next six days ("Thu 10th"…), cached per sports day so Home redraws don't rebuild DateFormatters.
    var dayTabs: [String] {
        let today = ScheduleClient.dayAfter(0)
        if cachedDayTabsKey != today {
            cachedDayTabsKey = today
            cachedDayTabs = ["Today"] + (1...6).map { ScheduleClient.dayLabel(ScheduleClient.dayAfter($0)) }
        }
        return cachedDayTabs
    }

    func showDay(_ day: Int) {
        guard day != homeDay else { return }
        homeDay = day
        guard day > 0 else { dayTask?.cancel(); dayLoading = false; return }
        let key = ScheduleClient.dayAfter(day)
        if DemoData.isOn { dayGames[key] = []; return }   // the demo only has today's invented games
        dayTask?.cancel()
        dayLoading = true
        dayTask = Task { [weak self] in
            let list = await ScheduleClient().games(on: key, for: League.active)
            guard let self, !Task.isCancelled else { return }
            self.dayGames[key] = Self.visible(list)
            self.dayLoading = false
        }
    }

    /// A card on a later day: when it starts.
    func laterNotice(_ game: Game) -> String {
        let time = game.start.map { $0.formatted(date: .omitted, time: .shortened) } ?? game.statusText
        return "\(game.title) starts \(dayTabs[homeDay]) at \(time). Its streams show up on the day."
    }

    // MARK: Game-start alerts (3.171, Sunny)

    private(set) var alerts: [GameAlert] = GameAlert.load()
    /// The alerted game that is starting now: shown until watched or dismissed.
    private(set) var startAlert: GameAlert?

    func hasAlert(_ gameID: String) -> Bool { alerts.contains { $0.id == gameID } }

    func canAlert(_ game: Game) -> Bool {
        game.state == .upcoming && !game.isChannel && (game.start ?? .distantPast) > Date()
    }

    func toggleAlert(_ game: Game) {
        if let old = alerts.first(where: { $0.id == game.id }) {
            old.cancel()
            alerts.removeAll { $0.id == game.id }
            notice = "Alert off for \(game.title)"
        } else {
            guard let start = game.start else { return }
            let alert = GameAlert(id: game.id, start: start, title: game.title, league: game.league.name)
            alerts.append(alert)
            alert.schedule()
            #if os(tvOS)
            notice = "You'll get an alert when \(game.title) starts, if TipoffTV is open"
            #else
            notice = "You'll get an alert when \(game.title) starts"
            #endif
        }
        GameAlert.save(alerts)
    }

    /// A game moved: its alert moves with it.
    private func moveAlerts() {
        guard !alerts.isEmpty else { return }
        var changed = false
        for i in alerts.indices {
            guard let start = games.first(where: { $0.id == alerts[i].id })?.start, start != alerts[i].start else { continue }
            alerts[i].start = start
            alerts[i].schedule()
            changed = true
        }
        if changed { GameAlert.save(alerts) }
    }

    /// Called every few seconds while the app is up.
    func checkAlerts() {
        let now = Date()
        if let shown = startAlert, now.timeIntervalSince(shown.start) >= 30 * 60 { startAlert = nil }
        let due = alerts.filter { $0.start <= now }
        guard !due.isEmpty else { return }
        // Over half an hour late (the app was closed): not "starting" any more.
        if let fresh = due.last(where: { now.timeIntervalSince($0.start) < 30 * 60 }) { startAlert = fresh }
        alerts.removeAll { a in due.contains { $0.id == a.id } }
        GameAlert.save(alerts)
    }

    /// A banner is up (game start or Clutch Alert), so full screen's Select, Left, Right and Back go to it.
    var bannerID: String? { startAlert?.id ?? clutch?.id }

    func dismissBanner() {
        if startAlert != nil { startAlert = nil } else { dismissClutch() }
    }

    func watchBanner() {
        guard let alert = startAlert else { watchClutch(); return }
        startAlert = nil
        let main = mainStreams(alert.id)
        guard let first = main.first else {
            if let g = game(alert.id) { NotificationCenter.default.post(name: .clutchBackToGame, object: g) }
            return
        }
        play(first.channel, gameTitle: game(alert.id)?.title ?? alert.title, lineup: main.map(\.channel))
    }

    /// Back with a banner showing: the game whose screen to open (the banner is cleared).
    func takeBannerForBack() -> Game? {
        guard let alert = startAlert else { return takeClutchForBack() }
        startAlert = nil
        return game(alert.id)
    }

    // MARK: Clutch Alert (3.64, Sunny)

    /// A close game near its end, shown as a small banner while you watch another stream; nil = no banner.
    private(set) var clutch: Game?
    private var clutchShown: Set<String> = []
    private var clutchClear: Task<Void, Never>?

    /// 3.95: The leagues Clutch Alert watches, configured in Settings › Sports (no longer tied to favourite sports).
    private var clutchLeagues: [League] {
        let ids = Clutch.selectedLeagues(from: UserDefaults.standard.string(forKey: Prefs.clutchLeagues))
        return League.active.filter { ids.contains($0.id) }
    }

    /// Watching one stream (full screen or the mini player), not multiview, with Clutch Alert on.
    private var clutchWanted: Bool {
        UserDefaults.standard.bool(forKey: Prefs.clutchAlert) && !Multiview.shared.active &&
            (nowPlaying != nil || pinned != nil) && !DemoData.isOn
    }

    /// Looks for a close game among `list` and shows the banner for the first one found.
    /// 3.92: stays on screen (updating its live score/clock) until dismissed, watched, or no longer close/live.
    private func checkClutch(_ list: [Game]) {
        guard clutchWanted, let watching = nowPlaying ?? pinned else {
            if clutch != nil { dismissClutch() }
            return
        }
        // Keep an already-shown banner's score/clock fresh, or clear it once the game ends / stops being close.
        if let current = clutch {
            if isWatching(current, watching) { dismissClutch(); return }
            if let updated = list.first(where: { $0.id == current.id }) {
                if Clutch.isClose(updated) { clutch = updated } else { dismissClutch() }
            }
            return
        }
        let ids = Set(clutchLeagues.map(\.id))
        let watchingID = watching.channel.id
        let found = list.filter { g in
            ids.contains(g.league.id) && !clutchShown.contains(g.id) && g.title != watching.gameTitle &&
                !(matches[g.id] ?? []).contains { $0.channel.id == watchingID } &&
                Clutch.isClose(g) && !mainStreams(g.id).isEmpty
        }.max { $0.progress < $1.progress }
        guard let found else { return }
        clutchShown.insert(found.id)
        ConnLog.add("Clutch Alert: \(found.title) (\(found.statusText))")
        clutch = found
    }

    /// 3.98: true when `watching` is already a stream of game `g` (so its Clutch Alert has nothing left to offer).
    private func isWatching(_ g: Game, _ watching: NowPlaying) -> Bool {
        watching.gameTitle == g.title || (matches[g.id] ?? []).contains { $0.channel.id == watching.channel.id }
    }

    /// 3.98: the banner clears as soon as you're on that game, however you got there (not only on the next score update).
    private func clearClutchIfWatching() {
        guard let g = clutch, let watching = nowPlaying ?? pinned, isWatching(g, watching) else { return }
        dismissClutch()
    }

    /// 3.98 (Sunny): Back on Apple TV full screen with the banner showing leaves full screen and hands back that game,
    /// so the screen can open its feed (game screen). nil = no banner.
    func takeClutchForBack() -> Game? {
        guard let g = clutch else { return nil }
        dismissClutch()
        return g
    }

    /// Behind full screen the scores aren't fetched (2.67): only the watched leagues are, for Clutch Alert.
    private func clutchScores() async {
        guard clutchWanted else { return }
        let leagues = clutchLeagues
        guard !leagues.isEmpty, let list = try? await ScheduleClient().games(for: leagues) else { return }
        checkClutch(list)
    }

    func dismissClutch() {
        clutch = nil
        clutchClear?.cancel()
    }

    /// The banner's Watch: that game's best stream, full screen if you're in full screen, else in the mini player.
    func watchClutch() {
        guard let g = clutch else { return }
        dismissClutch()
        let main = mainStreams(g.id)
        guard let first = main.first else { notice = "No streams found for \(g.title)"; return }
        let lineup = main.map(\.channel)
        play(first.channel, gameTitle: g.title, lineup: lineup)
        swapGame = g   // 3.121: Back from this feed goes to that game's feed screen
    }

    /// 3.121 (Sunny): the game you swapped to through a Clutch Alert; Back on its feed opens that game's feed screen.
    var swapGame: Game?

    /// Called when full screen closes: if you got here through a Clutch Alert swap, tell the app to open that game.
    private func openSwapGameOnBack(closing: NowPlaying?) {
        guard let g = swapGame else { return }
        swapGame = nil
        guard let closing, isWatching(g, closing) else { return }
        NotificationCenter.default.post(name: .clutchBackToGame, object: g)
    }
    /// Every game fetched, including leagues switched off in Settings.
    private var allGames: [Game] = []
    var leagueLogos: [String: URL] = [:]
    var matches: [String: [StreamMatch]] = [:]
    var guide: [String: [Programme]] = [:]
    var guideLinks: [String: String] = [:]
    var extraBroadcasts: [String: [Broadcast]] = [:]
    var guideStatus: String?
    var guideUpdated: Date?
    var isLoading = false
    var errorMessage: String?
    var lastRefresh: Date?
    var nowPlaying: NowPlaying? { didSet { streamsChanged(); noteWatching(); fullScreenChanged(); clearClutchIfWatching() } }

    /// Full screen on one stream (not multiview): the app stays quiet behind the player (2.67, Sunny): no scores,
    /// no connection count, guide clocks paused, so the pages behind it don't redraw.
    var behindFullScreen: Bool { nowPlaying != nil && !Multiview.shared.active }
    private var missedWhileFull = false

    /// Leaving full screen: scores and the connection count catch up straight away.
    private func fullScreenChanged() {
        guard nowPlaying == nil, missedWhileFull else { return }
        missedWhileFull = false
        Task { [weak self] in
            await self?.updateScores()
            if let self, self.pinned != nil { await self.refreshAccount() }
        }
    }
    /// What the pinned player at the top is playing (iPhone/iPad and Mac). Nil hides it.
    var pinned: NowPlaying? { didSet { if pinned == nil { backdropSession = false }; streamsChanged(); noteWatching(); clearClutchIfWatching() } }
    /// 3.74: true when the current pinned stream is in transparent full-screen browse mode (rather than the corner player).
    var backdropSession = false
    /// Streams watched before the current one, most recent first (2.4): the full-screen info shows them along the
    /// bottom so you can flip back. A stream only counts once it has played for 5 seconds (flipping past doesn't).
    private(set) var watched: [NowPlaying] = []
    private var watching: NowPlaying?
    private var watchingSince = Date()
    private var watchCheckQueued = false
    /// Mac: the pinned player is showing in its own window.
    var poppedOut = false

    /// The game the pinned player's stream was started from, if any (its score shows beside the video).
    var pinnedGame: Game? {
        guard let item = pinned, let title = item.gameTitle else { return nil }
        return games.first { $0.title == title && pinnedIsFrom(gameID: $0.id) }
    }

    /// Whether the pinned player is playing one of this game's streams.
    func pinnedIsFrom(gameID: String) -> Bool {
        guard let id = pinned?.channel.id else { return false }
        return (matches[gameID] ?? []).contains { $0.channel.id == id }
    }
    var notice: String?
    /// The channel that was playing when full screen closed, so the mini player can pick it up.
    var lastPlayedChannelID: Int?
    /// How many mini players are on screen (game screen, guide).
    var miniPlayers = 0
    /// The channel the mini player is showing right now.
    var previewChannel: Channel?
    /// Set when you switch tabs while a mini player is playing: it keeps playing (sound in the background),
    /// and the next screen with a mini player picks it up instead of starting something else.
    var backgroundChannel: Channel?
    /// Real resolutions seen while playing, by channel id, so stream lists show "720p" instead of a guess.
    var measuredQuality: [Int: String] = [:]
    /// Frame rates seen while playing, by channel id ("60 fps" on stream lists once a stream has been watched).
    var measuredFrameRate: [Int: Double] = [:]
    /// EPG favourites, in the order they were added: channels by id, categories by id (a provider category, or a
    /// "__node:" group). Favourites are listed first.
    private(set) var favoriteChannels: [Int] =
        (UserDefaults.standard.string(forKey: Prefs.favoriteChannels) ?? "").split(separator: ",").compactMap { Int($0) }
    /// Hidden categories, groups and channels (Settings › Hide & Lock shows them again).
    private(set) var hiddenChannelIDs: [Int] =
        (UserDefaults.standard.string(forKey: Prefs.hiddenChannels) ?? "").split(separator: ",").compactMap { Int($0) }
    private(set) var hiddenCategoryIDs: [String] =
        (UserDefaults.standard.string(forKey: Prefs.hiddenCategories) ?? "").split(separator: "\n").map(String.init)
    /// Leagues whose games have been fetched today (a sport shown again is fetched on the next minute's update).
    private var fetchedLeagues: Set<String> = []
    /// 3.94: Leagues that failed both ESPN and official fallbacks on the latest fetch, so rematch can build TV guide cards.
    private var failedScheduleLeagues: Set<String> = []
    private var prefetchedFutureDay = ""
    private static let scoresNotice = "Live scores unavailable — showing scheduled games"
    private static let guideNotice = "Live scores unavailable — no games to show right now"
    private(set) var favoriteCategories: [String] =
        (UserDefaults.standard.string(forKey: Prefs.favoriteCategories) ?? "").split(separator: "\n").map(String.init)

    private var indexed: [Matcher.IndexedChannel] = []
    /// 3.131: the matcher's channel lookups, built with `indexed` (once per channel list, not on every match).
    private var matchTables: Matcher.Tables?
    private var scoreTask: Task<Void, Never>?
    private var accountTask: Task<Void, Never>?
    private var accountCheck: Task<Void, Never>?
    private var guideTask: Task<Void, Never>?
    private var guideGen = 0
    /// Back in front: whatever download is due starts (2.44).
    private var activeObserver: NSObjectProtocol?

    init() {
        credentials = CredentialStore.load()
        accounts = CredentialStore.loadAccounts().filter { $0.server != "demo" }
        #if os(macOS)
        let becameActive = NSApplication.didBecomeActiveNotification
        #else
        let becameActive = UIApplication.didBecomeActiveNotification
        #endif
        activeObserver = NotificationCenter.default.addObserver(forName: becameActive, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshIfDue() }
        }
        VodStore.shared.setAccount(credentials)
        // A film or episode only plays once the live stream has stopped (one connection to the provider).
        VodStore.shared.beforePlay = { [weak self] in self?.stopForFilm() }
        VodStore.shared.asksPin = { [weak self] locked, then in self?.lock.asks(locked, then: then) ?? false }
        VodStore.shared.isLocked = { [weak self] item, category in self?.lock.locked(item, category: category) ?? false }
        PlaybackController.shared.onChange = { [weak self] in self?.checkConnectionsSoon() }
        PlaybackController.shared.onRepeatedFreezing = { [weak self] in self?.skipFrozenStream() }
        if DemoData.isOn { loadDemo() }
        let saved = UserDefaults.standard.dictionary(forKey: Prefs.measuredQuality) as? [String: String] ?? [:]
        measuredQuality = Dictionary(uniqueKeysWithValues: saved.compactMap { k, v in Int(k).map { ($0, v) } })
        let fps = UserDefaults.standard.dictionary(forKey: Prefs.measuredFrameRate) as? [String: Double] ?? [:]
        // Under 10 fps was a count taken as an iPhone stream opened ("1 fps", fixed in 2.90): forgotten.
        measuredFrameRate = Dictionary(uniqueKeysWithValues: fps.compactMap { k, v in v >= 10 ? Int(k).map { ($0, v) } : nil })
    }

    /// Sample data for screenshots (`-demo`), with no network and no real login.
    private func loadDemo() {
        let d = DemoData.build()
        credentials = XtreamCredentials(server: "demo", username: "demo", password: "")
        account = AccountInfo(status: "Active", expires: Date().addingTimeInterval(86400 * 120), maxConnections: 2, activeConnections: 1)
        categories = d.categories
        categoryTree = CategoryGrouping.build(d.categories)
        channels = d.channels
        channelsByCategory = Dictionary(grouping: d.channels, by: \.categoryID)
        channelByID = Dictionary(uniqueKeysWithValues: d.channels.map { ($0.id, $0) })
        allGames = ScoreGate.clean(d.games)
        games = ScoreGate.clean(d.games)
        leagueLogos = d.logos
        matches = d.matches
        guide = d.guide
        savedAt = Date()
        lastRefresh = Date()
    }

    // MARK: Favourites

    func isFavorite(channel id: Int) -> Bool { favoriteChannels.contains(id) }
    func isFavorite(category id: String) -> Bool { favoriteCategories.contains(id) }

    func toggleFavorite(channel id: Int) {
        if let i = favoriteChannels.firstIndex(of: id) { favoriteChannels.remove(at: i) } else { favoriteChannels.append(id) }
        UserDefaults.standard.set(favoriteChannels.map(String.init).joined(separator: ","), forKey: Prefs.favoriteChannels)
    }

    func toggleFavorite(category id: String) {
        if let i = favoriteCategories.firstIndex(of: id) { favoriteCategories.remove(at: i) } else { favoriteCategories.append(id) }
        UserDefaults.standard.set(favoriteCategories.joined(separator: "\n"), forKey: Prefs.favoriteCategories)
    }

    /// Favourite channels that still exist, in the order added.
    var favoriteChannelList: [Channel] { favoriteChannels.compactMap { channelByID[$0] } }

    /// Favourite categories and groups that still exist, in the order added.
    var favoriteCategoryNodes: [CategoryGrouping.Node] {
        favoriteCategories.compactMap { id in
            if let node = CategoryGrouping.find(id, in: categoryTree) { return node }
            return categories.first { $0.id == id }.map { CategoryGrouping.Node(id: $0.id, name: $0.name, children: [], categories: [$0]) }
        }
    }

    /// The same channels with favourites first (otherwise in their order).
    func favoritesFirst(_ channels: [Channel]) -> [Channel] {
        guard !favoriteChannels.isEmpty else { return channels }
        return channels.filter { isFavorite(channel: $0.id) } + channels.filter { !isFavorite(channel: $0.id) }
    }

    /// After a channel's place in a list changed (favourited, unfavourited, hidden), the channel the selector stays
    /// on (2.88): the same one if it's still in the same place, otherwise the one after it in the old list, or the one
    /// before it at the end. Android has the same (`stayOn` in Epg.kt).
    nonisolated static func stayOn(_ id: Int, before: [Int], after: [Int]) -> Int? {
        guard let i = before.firstIndex(of: id) else { return nil }
        if i < after.count, after[i] == id { return id }
        let now = Set(after)
        return before[(i + 1)...].first { now.contains($0) } ?? before[..<i].last { now.contains($0) }
    }

    /// The same categories or groups with favourites first.
    func favoritesFirst(_ nodes: [CategoryGrouping.Node]) -> [CategoryGrouping.Node] {
        guard !favoriteCategories.isEmpty else { return nodes }
        return nodes.filter { isFavorite(category: $0.id) } + nodes.filter { !isFavorite(category: $0.id) }
    }

    /// The sound each channel played with ("Stereo", "5.1 Dolby"), shown with its quality and frame rate.
    var measuredAudio: [Int: String] = [:]

    /// Each channel's HDR kind ("HDR10", "HLG", "Dolby Vision"), once it has played; shown with its other tags.
    var measuredHDR: [Int: String] = [:]

    func recordHDR(_ channelID: Int, _ label: String) {
        guard !label.isEmpty, measuredHDR[channelID] != label else { return }
        measuredHDR[channelID] = label
    }

    /// Sound turned up on a channel that VLC can't name: drop an earlier "No sound" for it (2.50).
    func soundHeard(_ channelID: Int) {
        if measuredAudio[channelID] == StreamSections.noSound { measuredAudio[channelID] = nil }
    }

    func recordAudio(_ channelID: Int, _ label: String) {
        guard !label.isEmpty, measuredAudio[channelID] != label else { return }
        measuredAudio[channelID] = label
    }

    func recordFrameRate(_ channelID: Int, _ fps: Double) {
        guard fps >= 10, measuredFrameRate[channelID] != fps else { return }
        measuredFrameRate[channelID] = fps
        let saved = Dictionary(uniqueKeysWithValues: measuredFrameRate.map { (String($0.key), $0.value) })
        UserDefaults.standard.set(saved, forKey: Prefs.measuredFrameRate)
    }

    func recordQuality(_ channelID: Int, _ label: String) {
        guard measuredQuality[channelID] != label else { return }
        measuredQuality[channelID] = label
        let saved = Dictionary(uniqueKeysWithValues: measuredQuality.map { (String($0.key), $0.value) })
        UserDefaults.standard.set(saved, forKey: Prefs.measuredQuality)
        Task { await rematch() }
    }

    // MARK: Account

    /// Returns nil on success, or a message to show on the login screen.
    func signIn(server: String, username: String, password: String) async -> String? {
        await signIn(XtreamCredentials(server: server, username: username, password: password))
    }

    /// Any login: Xtream Codes or an M3U playlist (2.96, `XtreamCredentials.m3u`).
    func signIn(_ creds: XtreamCredentials) async -> String? {
        do {
            account = try await XtreamClient(creds: creds).login()
        } catch {
            return error.localizedDescription
        }
        CredentialStore.save(creds)
        credentials = creds
        keepAccount(creds)
        return nil
    }

    /// Settings › Account › Edit account. The new details are checked first (nothing changes if they don't work);
    /// a different server or username starts fresh with that account's channels.
    func updateAccount(server: String, username: String, password: String) async -> String? {
        await updateAccount(XtreamCredentials(server: server, username: username, password: password))
    }

    func updateAccount(_ creds: XtreamCredentials) async -> String? {
        let fresh: AccountInfo
        do {
            fresh = try await XtreamClient(creds: creds).login()
        } catch {
            return error.localizedDescription
        }
        let old = credentials
        // An M3U account whose guide address changed keeps its channels but downloads the new guide.
        let sameAccount = creds.sameAccount(as: old)
        let guideChanged = sameAccount && creds.isM3U && creds.guide != old?.guide
        if !sameAccount { clearAccountData() }
        CredentialStore.save(creds)
        credentials = creds
        account = fresh
        keepAccount(creds, replacing: old)
        if !sameAccount { await refresh(force: true) } else if guideChanged { await loadGuide() }
        return nil
    }

    /// Settings › Account › Add account (2.91): checks the login and saves it switched off (the current one stays on).
    func addAccount(server: String, username: String, password: String) async -> String? {
        await addAccount(XtreamCredentials(server: server, username: username, password: password))
    }

    func addAccount(_ creds: XtreamCredentials) async -> String? {
        do {
            _ = try await XtreamClient(creds: creds).login()
        } catch {
            return error.localizedDescription
        }
        if creds.sameAccount(as: credentials) {
            CredentialStore.save(creds)
            credentials = creds
        }
        keepAccount(creds)
        return nil
    }

    /// Switches a saved account on (2.91). Only one is on at a time, so the current one goes off: its stream stops
    /// and the other account's channels and guide download fresh.
    func switchAccount(to creds: XtreamCredentials) async {
        guard !creds.sameAccount(as: credentials), !switchingAccount else { return }
        switchingAccount = true
        defer { switchingAccount = false }
        Multiview.shared.end(model: self)
        nowPlaying = nil
        pinned = nil
        PlaybackController.shared.stop()
        // A download already under way for the old account finishes first, so none of its channels land in the new one.
        guideTask?.cancel()
        _ = await guideTask?.value
        var waited = 0
        while (isLoading || checkingChannels) && waited < 1200 {
            try? await Task.sleep(for: .milliseconds(100))
            waited += 1
        }
        clearAccountData()
        CredentialStore.save(creds)
        credentials = creds
        await refresh(force: true)
    }

    /// Removes a saved account that isn't on.
    func removeAccount(_ creds: XtreamCredentials) {
        guard !creds.sameAccount(as: credentials) else { return }
        accounts.removeAll { $0.sameAccount(as: creds) }
        CredentialStore.saveAccounts(accounts)
    }

    /// Adds or updates a saved login, keeping its place in the list.
    private func keepAccount(_ creds: XtreamCredentials, replacing old: XtreamCredentials? = nil) {
        guard creds.server != "demo" else { return }
        if let i = accounts.firstIndex(where: { $0.sameAccount(as: old) || $0.sameAccount(as: creds) }) {
            accounts[i] = creds
        } else {
            accounts.append(creds)
        }
        var seen = Set<String>()
        accounts = accounts.filter { seen.insert($0.server + "|" + $0.username).inserted }
        CredentialStore.saveAccounts(accounts)
    }

    /// Signs out of the account that's on and forgets it; the next saved account (if any) switches on.
    func signOut() {
        let old = credentials
        clearAccountData()
        CredentialStore.delete()
        credentials = nil
        accounts.removeAll { $0.sameAccount(as: old) }
        CredentialStore.saveAccounts(accounts)
        if let next = accounts.first {
            Task { await switchAccount(to: next) }
        }
    }

    /// Everything downloaded for the account that's on: channels, guide, games and the stream.
    private func clearAccountData() {
        scoreTask?.cancel()
        guideTask?.cancel()
        accountTask?.cancel()
        gapTask?.cancel()
        dayTask?.cancel()
        clutchClear?.cancel()
        guideGen += 1
        try? FileManager.default.removeItem(at: Self.guideFile)
        try? FileManager.default.removeItem(at: Self.savedGuideFile)
        try? FileManager.default.removeItem(at: Self.channelsFile)
        GuideRefresh.clear()
        savedAt = nil
        account = nil
        categories = []
        categoryTree = []
        channels = []
        channelsByCategory = [:]
        channelByID = [:]
        games = []
        allGames = []
        matches = [:]
        guide = [:]
        guideLinks = [:]
        extraBroadcasts = [:]
        indexed = []
        matchTables = nil
        rawCategories = []
        rawChannels = []
        Multiview.shared.end(model: self)
        nowPlaying = nil
        pinned = nil
        PlaybackController.shared.stop()
        errorMessage = nil
        lastRefresh = nil
        guideUpdated = nil
        homeDay = 0
        dayGames = [:]
        dayLoading = false
        gapTried = [:]
        watched = []
        fetchedLeagues = []
        clutch = nil
        clutchShown = []
        measuredAudio = [:]
        measuredHDR = [:]
    }

    // MARK: Refresh

    /// Runs every time the app opens, and from the refresh buttons.
    /// Saved copy of the channel list, reused until it's older than the refresh interval.
    private struct SavedChannels: Codable {
        let savedAt: Date
        let account: AccountInfo?
        let categories: [ChannelCategory]
        let channels: [Channel]
    }

    static var channelsFile: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("Courtside", isDirectory: true).appendingPathComponent("channels.json")
    }

    /// Channels and guide download at fixed times (2.49, Sunny): every 6 hours from 3 PM (3 PM, 9 PM, 3 AM, 9 AM,
    /// local time), so game-day event channels and tonight's listings are in before the evening games. Never while a
    /// stream plays (one connection): then right after it stops.
    private var refreshInterval: TimeInterval { 6 * 3600 }
    static let updateHours = [3, 9, 15, 21]

    /// The most recent update time at or before `now`.
    static func lastUpdateSlot(before now: Date = Date()) -> Date {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        for day in [today, cal.date(byAdding: .day, value: -1, to: today)!] {
            for hour in updateHours.reversed() {
                if let slot = cal.date(byAdding: .hour, value: hour, to: day), slot <= now { return slot }
            }
        }
        return now.addingTimeInterval(-6 * 3600)
    }

    /// Downloaded before the latest update time (or never).
    private func dueSince(_ date: Date?, _ now: Date = Date()) -> Bool {
        (date ?? .distantPast) < Self.lastUpdateSlot(before: now)
    }

    /// When most channels' guide runs out (GuideRefresh.end), worked out once per guide rather than every minute.
    @ObservationIgnored private var guideEndCache: (count: Int, updated: Date?, end: Date?)?
    private var guideEnd: Date? {
        if let c = guideEndCache, c.count == guide.count, c.updated == guideUpdated { return c.end }
        let end = GuideRefresh.end(of: guide)
        guideEndCache = (guide.count, guideUpdated, end)
        return end
    }

    /// Nothing plays (3.63): a guide download that's coming up soon can happen now, quietly.
    private var idle: Bool { !streamOpen && !Multiview.shared.active && VodStore.shared.playing == nil }

    /// 3.63: what the guide needs now (see GuideRefresh): nothing, a "has it changed?" check, or a download.
    private func guideAction(_ now: Date = Date()) -> GuideRefresh.Action {
        guard let creds = credentials else { return .none }
        return GuideRefresh.action(creds: creds, guideEnd: guideEnd, empty: guide.isEmpty, savedAt: guideUpdated,
                                   idle: idle, now: now)
    }

    /// The last download the minute check started, so one that fails is tried again in 15 minutes, not every minute.
    private var lastAutoRefresh = Date.distantPast

    /// Checked every minute (and when the app comes back to the front) while nothing plays: downloads what's due
    /// (channels first, then the guide on the next check).
    /// 3.129: Apple TV and iPhone back in front. A full refresh (every league's scores, a login, broadcasters, matching)
    /// only when the last one is over a minute old; otherwise just whatever download is due.
    func cameBack() async {
        if let last = lastRefresh, Date().timeIntervalSince(last) < 60 { refreshIfDue(); return }
        await refresh()
    }

    func refreshIfDue() {
        // 2.49 (Sunny): also while a stream plays (no more "after this stream").
        guard !DemoData.isOn, credentials != nil, !isLoading, !checkingChannels, !guideDownloading,
              !channelsPending, !guidePending, !channels.isEmpty else { return }
        let now = Date()
        guard now.timeIntervalSince(lastAutoRefresh) >= 15 * 60 else { return }
        if dueSince(savedAt, now) {
            lastAutoRefresh = now
            Task { await self.checkChannels() }
        } else {
            let action = guideAction(now)
            guard action != .none else { return }
            lastAutoRefresh = now
            guideTask?.cancel()
            guideTask = Task { await self.loadGuide(download: true, onlyIfChanged: action == .check) }
        }
    }

    private var checkingChannels = false

    /// The hourly check: downloads the channel list again. An unchanged list rebuilds nothing on screen; a changed one
    /// (an event channel added today) is matched straight away, without waiting for the guide.
    private func checkChannels() async {
        guard let creds = credentials, !isLoading, !checkingChannels else { return }
        checkingChannels = true
        downloadingChannels = true
        defer { checkingChannels = false; downloadingChannels = false }
        let client = XtreamClient(creds: creds)
        do {
            if !creds.isM3U, let fresh = try? await client.login() { account = fresh }
            let (cats, list) = try await client.live()
            let changed = cats != rawCategories || list != rawChannels
            saveChannels(categories: cats, channels: list)
            if changed {
                ConnLog.add("Channel list changed: \(list.count) channels")
                await apply(categories: cats, channels: list)
            } else {
                ConnLog.add("Channel list unchanged")
            }
            let action = guideAction()
            if action != .none {
                guideTask?.cancel()
                guideTask = Task { await self.loadGuide(download: true, onlyIfChanged: action == .check) }
            } else if changed {
                await rematch(timed: true)
            }
        } catch {
            ConnLog.add("Couldn't check the channel list: \(error.localizedDescription)")
        }
    }

    /// Saves the channel list (and when) for the next start, off the main thread (3.67).
    private func saveChannels(categories cats: [ChannelCategory], channels list: [Channel]) {
        let now = Date()
        savedAt = now
        let saved = SavedChannels(savedAt: now, account: account, categories: cats, channels: list)
        let file = Self.channelsFile
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(saved) {
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                         withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
            }
        }
    }

    /// When the saved channels and guide were last downloaded.
    var savedAt: Date?
    /// True only while channels are actually being downloaded from the provider (not for score updates).
    var downloadingChannels = false
    /// The guide is downloading: how far along (0...1, nil when the provider doesn't say the size) and megabytes so far.
    var guideDownloading = false
    /// 3.132: how far a guide download has got lives in its own small object (`guideLoad`), so each new megabyte only
    /// redraws the progress line and label (they watch it), not every view that watches the model.
    let guideLoad = GuideLoad()
    var guideProgress: Double? {
        get { guideLoad.fraction }
        set { guideLoad.fraction = newValue }
    }
    var guideMegabytes: Int {
        get { guideLoad.megabytes }
        set { guideLoad.megabytes = newValue }
    }
    /// The download is done and the file is being read (no provider connection in use): "Reading EPG…", not 100%.
    var guideReading = false
    /// A refresh waits for the stream to stop, so only one connection to the provider is ever in use.
    var refreshWaiting = false
    private var channelsPending = false
    /// The waiting channel download was asked for (download the guide again too).
    private var channelsPendingForce = false
    private var guidePending = false

    /// A stream is open (in the corner or full screen): downloads wait until it's closed.
    var streamOpen: Bool { pinned != nil || nowPlaying != nil }

    /// A stream started or stopped: a guide download under way pauses for it, and anything waiting starts once
    /// nothing plays.
    /// Called on every change to the stream; checked once the change is done (closing full screen sets two values).
    private func noteWatching() {
        guard !watchCheckQueued else { return }
        watchCheckQueued = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.watchCheckQueued = false
            let current = self.nowPlaying ?? self.pinned
            guard current?.channel.id != self.watching?.channel.id else {
                if let current { self.watching = current }
                return
            }
            if let previous = self.watching, Date().timeIntervalSince(self.watchingSince) >= 5 {
                self.watched = Array(([previous] + self.watched.filter { $0.channel.id != previous.channel.id }).prefix(Self.historySize))
            }
            self.watching = current
            self.watchingSince = Date()
        }
    }

    func clearWatched() { watched = [] }

    /// 3.16 (as on Android): a multiview tile's stream goes into the recently watched list as it opens, so you can
    /// flip back to it after leaving multiview.
    func noteInHistory(_ item: NowPlaying) {
        watched = Array(([item] + watched.filter { $0.channel.id != item.channel.id }).prefix(Self.historySize))
    }

    /// How many recently watched streams are kept.
    static let historySize = 12

    /// The streams to offer while watching `item`: the ones watched before it, most recent first.
    func recentStreams(besides item: NowPlaying, limit: Int = 6) -> [NowPlaying] {
        Array(watched.filter { $0.channel.id != item.channel.id }.prefix(limit))
    }

    private func streamsChanged() {
        // 2.49: downloads carry on while a stream plays (they used to pause and wait for it to stop).
        if streamOpen { return }
        guard channelsPending || guidePending else { return }
        Task { @MainActor in
            // A moment for the provider to see the stream closed.
            try? await Task.sleep(for: .seconds(2))
            guard !self.streamOpen else { return }
            if self.channelsPending {
                self.channelsPending = false
                self.guidePending = false
                self.refreshWaiting = false
                let force = self.channelsPendingForce
                self.channelsPendingForce = false
                await self.refresh(force: force, channels: true)
            } else if self.guidePending {
                self.guidePending = false
                self.refreshWaiting = false
                self.guideTask?.cancel()
                self.guideTask = Task { await self.loadGuide(download: true) }
            }
        }
    }

    /// Everything from the provider, before Settings › Hide & Lock is applied.
    private var rawCategories: [ChannelCategory] = []
    private var rawChannels: [Channel] = []

    private func apply(categories cats: [ChannelCategory], channels list: [Channel]) async {
        rawCategories = cats
        rawChannels = list
        await applyFilters()
        // 3.35: does this account have films or series? (Cached for a day; an M3U playlist's come with its channels.)
        VodStore.shared.check()
    }

    /// 3.35: a film or episode is about to play: multiview, full screen and the corner player stop first, so the
    /// provider only sees one connection.
    func stopForFilm() {
        // 3.170: the last thing watched is now a film, not a channel.
        UserDefaults.standard.removeObject(forKey: "lastLiveChannel")
        Multiview.shared.end(model: self)
        nowPlaying = nil
        pinned = nil
        PlaybackController.shared.stop()
        onStopForFilm?()
    }

    /// The iPhone app's own player stops here too (it doesn't use PlaybackController.shared).
    var onStopForFilm: (() -> Void)?

    /// 3.26: a name that marks a category or channel as 18+. Since 3.157 it only decides what starts out locked once the
    /// parental PIN is on (`ChannelLock`); nothing is hidden by it. Keep the words in step with Android's Adult.kt.
    nonisolated static func isAdult(_ name: String) -> Bool {
        // "Adult Swim" is cartoons.
        let n = name.lowercased().replacingOccurrences(of: "adult swim", with: "")
        return ["adult", "xxx", "18+", "porn", "erotic"].contains { n.contains($0) }
    }

    /// Before 3.26, adult categories were put in Settings › Hide & Lock the first time they were seen. That
    /// stopped, so those go back out of Hidden once (ones you hid yourself stay).
    private func releaseAutoHiddenAdult() {
        let d = UserDefaults.standard
        let auto = Set((d.string(forKey: Prefs.adultHandled) ?? "").split(separator: "\n").map(String.init))
        guard !auto.isEmpty else { return }
        hiddenCategoryIDs.removeAll { auto.contains($0) }
        d.set(hiddenCategoryIDs.joined(separator: "\n"), forKey: Prefs.hiddenCategories)
        d.removeObject(forKey: Prefs.adultHandled)
    }

    /// 3.118 Hide scores (Sunny), written by the views through @AppStorage. On: the scores already in memory and on
    /// disk are wiped now; new lists drop them on arrival (ScoreGate) and the minute-by-minute live checks stop.
    /// Off: everything is downloaded again straight away, with scores.
    func hideScoresChanged() {
        ScheduleClient.forgetLater()
        if ScoreGate.hidden {
            allGames = ScoreGate.clean(allGames)
            games = ScoreGate.clean(games)
            dayGames = dayGames.mapValues { ScoreGate.clean($0) }
            clutch = clutch?.withoutScores()
            let todayKey = ScheduleClient.dayAfter(0)
            Task.detached(priority: .utility) { ScheduleCache.save(day: todayKey, games: [], logos: [:]) }
        } else {
            dayGames = [:]
            guard !DemoData.isOn else { return }
            fetchedLeagues = []
            Task { await updateScores() }
        }
    }

    // MARK: Parental PIN (3.157): see ChannelLock

    /// Multiview tiles don't ask for the PIN: true (and a notice) when this channel has to be opened on its own first.
    func lockedTile(_ channel: Channel?) -> Bool {
        guard let channel, lock.blocks(channel) else { return false }
        notice = "Open \(channel.name) on its own first: it asks for the parental PIN"
        return true
    }
    /// Up/down and "next stream" pass over locked channels until the PIN has been entered.
    private func stepLineup(_ item: NowPlaying) -> [Channel] {
        item.lineup.filter { $0.id == item.channel.id || !lock.blocks($0) }
    }

    /// The menu on a channel; unlocking asks for the PIN.
    func setLocked(_ channel: Channel, _ on: Bool) {
        setLocked(channel.name, [ChannelLock.key(channel): channel.name], on)
    }
    /// The live categories behind a row of the category list: one, or every one in a folder.
    func categories(at id: String) -> [ChannelCategory] {
        CategoryGrouping.find(id, in: categoryTree)?.categories ?? categories.filter { $0.id == id }
    }
    func isLocked(category id: String) -> Bool {
        guard lock.on else { return false }
        let cats = categories(at: id)
        return !cats.isEmpty && cats.allSatisfy { lock.locked($0) }
    }
    func setLocked(category id: String, name: String, _ on: Bool) {
        let cats = categories(at: id), ids = Set(cats.map(\.id))
        setLocked(name, Dictionary(cats.map { (ChannelLock.key($0), $0.name) }, uniquingKeysWith: { a, _ in a }), on,
                  also: on ? Set(rawChannels.filter { ids.contains($0.categoryID) }.map(ChannelLock.key)) : [])
    }
    func setLocked(_ name: String, vod cats: [VodCategory], _ on: Bool) {
        setLocked(name, Dictionary(cats.map { ($0.key, $0.label) }, uniquingKeysWith: { a, _ in a }), on)
    }
    private func setLocked(_ name: String, _ items: [String: String], _ on: Bool, also: Set<String> = []) {
        if on {
            lock.lock(items, also: also)
            notice = "\(name) is locked. Opening it asks for the PIN."
        } else {
            lock.withPin { [weak self] in
                self?.lock.unlock(Set(items.keys))
                self?.notice = "\(name) is unlocked"
            }
        }
    }
    /// Everything locked, for Settings › Hide & Lock: what you locked, and the categories that start out locked.
    var lockedList: [(key: String, name: String)] {
        guard lock.on else { return [] }
        var all: [String: String] = [:]
        for c in rawCategories where lock.locked(c) { all[ChannelLock.key(c)] = c.name }
        for c in VodStore.shared.movieCategories + VodStore.shared.seriesCategories where lock.locked(c) { all[c.key] = c.label }
        all.merge(lock.chosen) { _, mine in mine }
        return all.map { (key: $0.key, name: $0.value) }.sorted { NaturalOrder.less($0.name.lowercased(), $1.name.lowercased()) }
    }
    func unlockFromList(_ key: String, _ name: String) { setLocked(name, [key: name], false) }

    /// Hides what's in Settings › Hide & Lock everywhere (EPG, game streams). Called again when that changes.
    func applyFilters() async {
        releaseAutoHiddenAdult()
        let hiddenCats = Set(hiddenCategoryIDs)
        let hiddenChans = Set(hiddenChannelIDs)
        let rawCats = rawCategories
        let rawChans = rawChannels
        // 3.129 (as on Android): all of it off the main thread (tens of thousands of channels on a big provider), so
        // opening the app or hiding something doesn't stall the screen; only the results are handed over.
        let f = await Task.detached(priority: .userInitiated) { () -> Filtered in
            let cats = rawCats.filter { !hiddenCats.contains($0.id) }
            let kept = Set(cats.map(\.id))
            let list = rawChans.filter {
                kept.contains($0.categoryID) && !hiddenChans.contains($0.id)
            }
            // Hidden groups ("__node:" ids) leave the tree; their categories stay wherever else they're listed.
            func prune(_ nodes: [CategoryGrouping.Node]) -> [CategoryGrouping.Node] {
                nodes.filter { !hiddenCats.contains($0.id) }.map {
                    $0.isGroup ? CategoryGrouping.Node(id: $0.id, name: $0.name, children: prune($0.children), categories: $0.categories) : $0
                }
            }
            let indexed = Matcher.index(list)
            return Filtered(cats: cats, tree: prune(CategoryGrouping.build(cats)), list: list,
                            byCategory: Dictionary(grouping: list, by: \.categoryID),
                            byID: Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }),
                            indexed: indexed, tables: Matcher.tables(indexed))
        }.value
        categories = f.cats
        categoryTree = f.tree
        channels = f.list
        channelsByCategory = f.byCategory
        channelByID = f.byID
        indexed = f.indexed
        matchTables = f.tables
    }

    private struct Filtered {
        let cats: [ChannelCategory]
        let tree: [CategoryGrouping.Node]
        let list: [Channel]
        let byCategory: [String: [Channel]]
        let byID: [Int: Channel]
        let indexed: [Matcher.IndexedChannel]
        let tables: Matcher.Tables
    }

    /// Opening the app: the channels come from the saved copy when it's under an hour old, the guide when it isn't
    /// due (see guideDue); scores are always fetched. `force` downloads everything now; `channels` downloads the
    /// channel list (a download that waited for a stream to stop).
    func refresh(force: Bool = false, channels downloadChannels: Bool = false) async {
        if DemoData.isOn { return }
        guard let creds = credentials, !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        // Today's scores start downloading straight away; nothing below waits for them until step 3.
        let fetching = League.active
        async let gamesTask = ScheduleClient().scheduleDetailed(for: fetching)

        // 3.129: today's saved schedule is read alongside the saved channels (it used to wait for the saved guide), so
        // the first match, run when the saved guide is in, already has today's games.
        let todayKey = ScheduleClient.dayAfter(0)
        let cachedTask: Task<(games: [Game], logos: [String: URL]), Never>? = allGames.isEmpty
            ? Task.detached(priority: .userInitiated) { ScheduleCache.load(day: todayKey) } : nil

        // 1. Saved channels, decoded off the main thread (3.67).
        var stale = true
        if channels.isEmpty {
            let file = Self.channelsFile
            if let saved = await Task.detached(priority: .userInitiated, operation: { () -> SavedChannels? in
                guard let data = try? Data(contentsOf: file) else { return nil }
                return try? JSONDecoder().decode(SavedChannels.self, from: data)
            }).value {
                await apply(categories: saved.categories, channels: saved.channels)
                account = saved.account ?? account
                savedAt = saved.savedAt
            }
        }
        if !force, !downloadChannels, !channels.isEmpty, !dueSince(savedAt) {
            stale = false
        }

        // 3.94: today's cached schedule straight away, so game cards appear even if ESPN is slow or VPN-blocked.
        if let cachedTask {
            let cached = await cachedTask.value
            if allGames.isEmpty, !cached.games.isEmpty {
                allGames = cached.games
                games = Self.visible(allGames) + games.filter { $0.id.hasPrefix("guide-") }
                leagueLogos.merge(cached.logos) { _, new in new }
            }
        }

        // The saved guide right after, so the EPG fills in without waiting for today's scores.
        if guide.isEmpty, !channels.isEmpty { await loadSavedGuide() }

        // 2. Channels from the provider when the saved copy is from before the last update time (or you asked), also
        // while a stream plays (2.49).
        if stale {
            ConnLog.add("Downloading the channels")
            downloadingChannels = true
            defer { downloadingChannels = false; ConnLog.add("Finished the channels") }
            let client = XtreamClient(creds: creds)
            do {
                // M3U (2.96): downloading the playlist is the check, so it isn't fetched twice.
                account = creds.isM3U ? .m3u : try await client.login()
                let (cats, list) = try await client.live()
                // Usually the same list as the saved one: then nothing on screen is rebuilt.
                if cats != rawCategories || list != rawChannels {
                    await apply(categories: cats, channels: list)
                    ConnLog.add("Channel list: \(list.count) channels")
                } else {
                    ConnLog.add("Channel list unchanged")
                }
                saveChannels(categories: cats, channels: list)
            } catch {
                if channels.isEmpty {
                    errorMessage = error.localizedDescription
                    return
                }
                errorMessage = "Couldn't reach your provider, so this is the saved channel list. \(error.localizedDescription)"
            }
        }

        // 3. Scores, always — keeping cached cards if a league fails (3.94).
        let result = await gamesTask
        // 3.129: a new sports day since the last scores: nothing from the old day is kept.
        let dayChanged = !scoresDay.isEmpty && scoresDay != todayKey
        if scoresDay != todayKey { scoresDay = todayKey; fetchedLeagues = [] }
        let succeeded = Set(fetching.map(\.id)).subtracting(result.failedLeagues)
        let keptCached = dayChanged ? [] : allGames.filter { result.failedLeagues.contains($0.league.id) && !$0.id.hasPrefix("guide-") }
        let merged = (result.games + keptCached).sorted { ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture) }
        allGames = merged
        fetchedLeagues.formUnion(succeeded)
        failedScheduleLeagues = result.failedLeagues
        // Guide-built events (pickleball or guide-fallback sports) stay put until rematch rebuilds them.
        games = Self.visible(allGames) + games.filter { $0.id.hasPrefix("guide-") }
        leagueLogos.merge(result.logos) { _, new in new }
        let saveGames = allGames
        let saveLogos = result.logos
        Task.detached(priority: .utility) { ScheduleCache.save(day: todayKey, games: saveGames, logos: saveLogos) }

        if result.failedLeagues.isEmpty {
            if errorMessage == Self.scoresNotice || errorMessage == Self.guideNotice ||
                errorMessage == "Couldn't load today's schedule. Channels and the guide still work." {
                errorMessage = nil
            }
            // Prefetch the next 3 sports days once per day so a 4-day cushion is cached on disk if VPN blocks ESPN later.
            if prefetchedFutureDay != todayKey {
                prefetchedFutureDay = todayKey
                let prefetchLeagues = fetching
                Task.detached(priority: .utility) {
                    for offset in 1...3 {
                        let key = ScheduleClient.dayAfter(offset)
                        _ = await ScheduleClient().games(on: key, for: prefetchLeagues)
                    }
                }
            }
        } else {
            errorMessage = allGames.isEmpty ? Self.guideNotice : Self.scoresNotice
        }

        await rematch(timed: stale)
        lastRefresh = Date()

        // Canadian and international broadcasters from the second source, then match again.
        let todays = games
        Task {
            extraBroadcasts = await BroadcastSources.fetch(for: todays)
            await rematch()
        }

        // The guide downloads when it's due (old, about to run out, or none), or when you asked.
        if guideDownloading || guidePending {
            // One is already under way or waiting for the stream to stop.
        } else {
            guideTask?.cancel()
            // 3.63: checked on every open: a download when the guide runs low, else an hourly "changed?" check.
            let action: GuideRefresh.Action = force ? .download : guideAction()
            guideTask = Task { await loadGuide(download: action != .none, onlyIfChanged: action == .check) }
        }
        startScoreUpdates()
        startAccountUpdates()
    }

    /// Live scores every minute while a game is live or starts within 15 minutes; otherwise every 5 minutes (nothing
    /// changes then but the odd start time). Only leagues that still have games to play today.
    private func startScoreUpdates() {
        scoreTask?.cancel()
        scoreTask = Task { [weak self] in
            var last = Date()
            while !Task.isCancelled {
                // 3.77: if the initial schedule fetch failed (e.g. Apple TV waking before network is ready),
                // retry after 10 seconds instead of waiting 5 minutes with an empty Sports screen.
                let retryEmpty = self?.fetchedLeagues.isEmpty == true
                try? await Task.sleep(for: .seconds(retryEmpty ? 10 : 60))
                guard !Task.isCancelled, let self else { return }
                self.refreshIfDue()
                // 2.67: nothing behind the full-screen player; caught up when it closes (fullScreenChanged).
                if self.behindFullScreen { self.missedWhileFull = true; await self.clutchScores(); continue }
                let busy = self.fetchedLeagues.isEmpty || self.allGames.contains { g in
                    g.state == .live || (g.state == .upcoming && (g.start ?? .distantFuture) < Date().addingTimeInterval(15 * 60))
                }
                // 3.118 Hide scores: no minute-by-minute live checks, the list only every 5 minutes. Clutch Alert (if
                // on, while you watch) still checks its own leagues each minute, keeping only "close or not".
                if UserDefaults.standard.bool(forKey: Prefs.hideScores) && !self.fetchedLeagues.isEmpty
                    && Date().timeIntervalSince(last) < 290 { await self.clutchScores(); continue }
                if !busy && Date().timeIntervalSince(last) < 290 { continue }
                last = Date()
                await self.updateScores()
            }
        }
    }

    /// The games, their states and start times when matching last ran from the minute-by-minute update (3.129).
    private var scheduleSignature = ""
    /// The sports day ("yyyyMMdd", Eastern, ends 5 AM) that `allGames` is for (3.129).
    private var scoresDay = ""

    /// Today's scores for the leagues with games still to play, and any switched back on since.
    private func updateScores() async {
        let on = League.active
        // 3.129: the sports day changed (5 AM Eastern) while the app stayed open (mostly the Mac, which doesn't refresh on
        // coming back): every league is asked for the new day, and the old day's games go. Before, leagues whose games
        // had all finished were never asked again, so yesterday's games stayed until the app was restarted.
        let today = ScheduleClient.dayAfter(0)
        let newDay = !scoresDay.isEmpty && scoresDay != today
        if newDay { fetchedLeagues = []; scheduleSignature = "" }
        let missing = on.filter { !fetchedLeagues.contains($0.id) }
        let active = newDay ? Set(on) : Set(allGames.filter { $0.state != .finished }.map(\.league)).union(missing)
            .filter { on.contains($0) }
        guard !active.isEmpty else { return }
        let result = await ScheduleClient().scheduleDetailed(for: Array(active))
        scoresDay = today
        let succeeded = Set(active.map(\.id)).subtracting(result.failedLeagues)
        fetchedLeagues.formUnion(succeeded)
        failedScheduleLeagues.subtract(succeeded)
        failedScheduleLeagues.formUnion(result.failedLeagues)

        if !result.games.isEmpty || newDay {
            let freshIDs = Set(result.games.map(\.id))
            let kept = newDay ? [] : allGames.filter { (!succeeded.contains($0.league.id) || result.failedLeagues.contains($0.league.id)) && !freshIDs.contains($0.id) }
            allGames = (kept + result.games).sorted { ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture) }
            games = Self.visible(allGames) + games.filter { $0.id.hasPrefix("guide-") }
            let todayKey = ScheduleClient.dayAfter(0)
            let toSave = result.games
            let logos = result.logos
            Task.detached(priority: .utility) { ScheduleCache.save(day: todayKey, games: toSave, logos: logos) }
        }
        if result.failedLeagues.isEmpty,
           errorMessage == Self.scoresNotice || errorMessage == Self.guideNotice ||
           errorMessage == "Couldn't load today's schedule. Channels and the guide still work." {
            errorMessage = nil
        }
        if !result.games.isEmpty || !result.failedLeagues.isEmpty || newDay {
            // 3.129 (as on Android): when the same games are in the same state at the same times as last minute, only
            // the scores moved, and those don't change which channels match: the cards update without matching again.
            let signature = allGames.map { "\($0.id)\($0.state)\($0.start?.timeIntervalSince1970 ?? 0)" }.joined(separator: "|")
                + "#" + failedScheduleLeagues.sorted().joined(separator: ",")
            if signature != scheduleSignature || matches.isEmpty {
                scheduleSignature = signature
                await rematch()
            }
            if !result.games.isEmpty { checkClutch(result.games) }
        }
    }

    /// Connections in use change whenever any device on the account starts or stops a stream: the count is
    /// checked when the app opens and then every minute while something plays (like the Android TV app).
    private func startAccountUpdates() {
        accountTask?.cancel()
        accountTask = Task { [weak self] in
            await self?.refreshAccount()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard let self, !Task.isCancelled else { return }
                if self.behindFullScreen { self.missedWhileFull = true; continue }   // 2.67
                // 3.129: every 5 minutes while something plays (was every minute, a full login each time); 20 seconds
                // after each switch it's checked anyway (checkConnectionsSoon).
                if self.pinned != nil || self.nowPlaying != nil, Date().timeIntervalSince(self.lastAccountCheck) > 290 {
                    await self.refreshAccount()
                }
            }
        }
    }

    /// When the connection count was last asked for (3.129).
    private var lastAccountCheck = Date.distantPast

    func refreshAccount() async {
        // M3U playlists (2.96) have no account details or connection count to ask for.
        // 3.44: nor do Stalker portals.
        guard !DemoData.isOn, let creds = credentials, !creds.noConnectionCount else { return }
        lastAccountCheck = Date()
        // The provider's own count, as it reports it (shown in Settings).
        if let fresh = try? await XtreamClient(creds: creds).login() {
            account = fresh
            ConnLog.add("Provider says \(fresh.activeConnections.map(String.init) ?? "?")/\(fresh.maxConnections.map(String.init) ?? "?") in use")
        }
    }

    /// Re-checks the count a few seconds after a stream starts or stops, once the provider has noticed.
    func checkConnectionsSoon() {
        accountCheck?.cancel()
        // Providers take a while to notice a closed stream, so checking right after flipping counts the old one
        // too (2/2 while only one plays). Each switch restarts the 20-second wait.
        accountCheck = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled else { return }
            await self?.refreshAccount()
        }
    }

    /// `timed`: after a channel or guide download, how long it took goes in the connection log.
    private var rematchGeneration = 0
    func rematch(timed: Bool = false) async {
        guard !DemoData.isOn else { return }   // sample data comes with its own matches
        // 3.37: several runs can overlap (scores, guide, broadcasts); only the newest one's result is kept, so a slow
        // older run can't overwrite newer matches or games.
        rematchGeneration += 1
        let generation = rematchGeneration
        let started = Date()
        let idx = indexed
        let tables = matchTables
        // Guide-built events (pickleball) are rebuilt below, so they're left out of the normal matching.
        let gs = games.filter { !$0.id.hasPrefix("guide-") }
        let gd = guide
        let extras = extraBroadcasts
        let measured = measuredQuality
        let recent = Set(recentChannelIDs)
        let now = Date()
        let result = await Task.detached(priority: .userInitiated) {
            Matcher.matchAll(games: gs, channels: idx, guide: gd, extras: extras, measured: measured, recent: recent, now: now, tables: tables)
        }.value
        var allMatches = result.matches

        // Only sports with no schedule feed at all (pickleball…) get cards from the TV guide. Sports with a feed (NFL, NBA…)
        // never do, even when ESPN fails (3.106): replays and old games in the guide showed up as live games with no score.
        var guideGames: [Game] = []
        for league in League.active where league.path.isEmpty {
            let found = await Task.detached(priority: .utility) {
                Matcher.guideEvents(league: league, words: [league.name.lowercased()] + Array(league.keywords), channels: idx, guide: gd,
                                    measured: measured, now: now)
            }.value
            guideGames += found.games
            allMatches.merge(found.matches) { _, new in new }
        }
        guard generation == rematchGeneration else { return }
        if !guideGames.isEmpty || games.contains(where: { $0.id.hasPrefix("guide-") }) {
            // The current schedule games (scores may have ticked over while matching), plus the guide's events.
            let current = games.filter { !$0.id.hasPrefix("guide-") }
            games = (current + guideGames).sorted { ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture) }
        }
        // NFL RedZone's channels, as the streams of its own game screen (2.41).
        allMatches[Game.redZoneID] = redZoneMatches(measured: measured)
        matches = allMatches
        guideLinks = result.links
        if timed {
            ConnLog.add("Matched streams to \(gs.count) games in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        }
    }

    /// The RedZone channels as streams, best quality first (from the name, or as measured).
    private func redZoneMatches(measured: [Int: String]) -> [StreamMatch] {
        redZoneChannels().map { ch in
            let t = Matcher.tokens(ch.name)
            var q = Matcher.quality(Set(t))
            if let real = measured[ch.id] { q = (real, real == "4K" ? 4 : (real == "1080p" ? 3 : (real == "720p" ? 2 : 1))) }
            return StreamMatch(channel: ch, reason: "RedZone channel", score: 3, quality: q.label, qualityRank: q.rank,
                               recent: false, local: false, likelyOnly: false, country: Matcher.country(of: ch))
        }.sorted { $0.qualityRank > $1.qualityRank }
    }

    /// NFL RedZone as a game (2.41): while an NFL game is live, Home shows it as a card that opens a game screen with
    /// its channels grouped like any game's streams. It isn't in `games`; `game(_:)` finds it.
    var redZoneGame: Game? {
        let n = redZoneChannels().count
        guard n > 0, let nfl = League.all.first(where: { $0.id == "nfl" }) else { return nil }
        var game = Game(id: Game.redZoneID, league: nfl, start: nil, state: .live, statusText: "Live",
                        away: .none, home: .none, broadcasters: [])
        game.isEvent = true
        game.eventTitle = "NFL RedZone"
        game.eventDetail = n == 1 ? "1 channel" : "\(n) channels"
        return game
    }

    /// A game by id: today's games, or RedZone.
    func game(_ id: String) -> Game? {
        games.first { $0.id == id } ?? (id == Game.redZoneID ? redZoneGame : nil)
    }

    /// 3.155: today's schedule is in and this game isn't on it (a new sports day, or an old Top Shelf card). False while
    /// it may still turn up: scores not in yet, or an event built from the channels while those are loading.
    func gameIsGone(_ id: String) -> Bool {
        guard game(id) == nil, scoresDay == ScheduleClient.dayAfter(0) else { return false }
        let fromChannels = id.hasPrefix("guide-") || id == Game.redZoneID
        return !fromChannels || !isLoading
    }

    /// Streams shown by default for a game: everything except local stations, unless locals are all there is.
    func mainStreams(_ gameID: String) -> [StreamMatch] {
        let all = matches[gameID] ?? []
        let main = all.filter { !$0.hidden }
        return main.isEmpty ? all : main
    }

    func streamCount(_ gameID: String) -> Int {
        mainStreams(gameID).count
    }

    private static func visible(_ list: [Game]) -> [Game] {
        let on = Set(League.active.map(\.id))
        return list.filter { on.contains($0.league.id) }
    }

    /// A sport or league was hidden or shown: hidden ones are switched off (not fetched, not matched); one shown
    /// again is fetched straight away.
    func sportsChanged() {
        dayGames = [:]
        if homeDay > 0 { let d = homeDay; homeDay = 0; showDay(d) }
        games = Self.visible(allGames) + games.filter { $0.id.hasPrefix("guide-") && League.active.contains($0.league) }
        let missing = League.active.filter { !fetchedLeagues.contains($0.id) && !$0.path.isEmpty }
        Task {
            if !missing.isEmpty, let fresh = try? await ScheduleClient().games(for: missing) {
                fetchedLeagues.formUnion(missing.map(\.id))
                let ids = Set(fresh.map(\.id))
                allGames = (allGames.filter { !ids.contains($0.id) } + fresh).sorted { ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture) }
                games = Self.visible(allGames) + games.filter { $0.id.hasPrefix("guide-") }
            }
            await rematch()
        }
    }

    // MARK: Hidden categories and channels

    func setChannelHidden(_ id: Int, _ hidden: Bool) {
        hiddenChannelIDs.removeAll { $0 == id }
        if hidden { hiddenChannelIDs.append(id) }
        UserDefaults.standard.set(hiddenChannelIDs.map(String.init).joined(separator: ","), forKey: Prefs.hiddenChannels)
        Task { await applyFilters(); await rematch() }
    }

    func setCategoryHidden(_ id: String, _ hidden: Bool) {
        hiddenCategoryIDs.removeAll { $0 == id }
        if hidden { hiddenCategoryIDs.append(id) }
        UserDefaults.standard.set(hiddenCategoryIDs.joined(separator: "\n"), forKey: Prefs.hiddenCategories)
        Task { await applyFilters(); await rematch() }
    }

    /// Hidden channels with their names, in the order hidden.
    var hiddenChannelNames: [(id: Int, name: String)] {
        let byID = Dictionary(rawChannels.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        return hiddenChannelIDs.map { ($0, byID[$0] ?? "Channel \($0)") }
    }

    /// Hidden categories and groups with their names ("Sports › 4K" for a group).
    var hiddenCategoryNames: [(id: String, name: String)] {
        let byID = Dictionary(rawCategories.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        return hiddenCategoryIDs.map { id in
            (id, byID[id] ?? String(id.dropFirst(CategoryGrouping.nodePrefix.count)).replacingOccurrences(of: "/", with: " › "))
        }
    }

    /// Called when a league is switched on or off in Settings.
    func applyLeagueFilter() {
        dayGames = [:]
        if homeDay > 0 { let d = homeDay; homeDay = 0; showDay(d) }
        games = Self.visible(allGames)
        Task { await rematch() }
    }

    /// A sport's leagues that are switched on.
    func leagues(for sport: Sport) -> [League] {
        let hidden = League.hiddenSaved
        return sport.leagues.filter { !hidden.contains($0.id) }
    }

    /// Home's games for a sport: today's, or a later day's when a day tab is picked (3.64).
    func games(for sport: Sport) -> [Game] {
        (homeDay == 0 ? games : dayGames[ScheduleClient.dayAfter(homeDay)] ?? []).filter { $0.league.sport == sport }
    }

    /// Today's games for a sport, whatever day Home shows (multiview's picks).
    func todayGames(for sport: Sport) -> [Game] {
        games.filter { $0.league.sport == sport }
    }

    // MARK: Guide

    static var guideFile: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("Courtside", isDirectory: true).appendingPathComponent("guide.xml")
    }

    func currentProgramme(_ channel: Channel, at date: Date = Date()) -> Programme? {
        guide[channel.epgID]?.on(date)
    }

    /// The small saved guide: only the programmes the app shows, already read, so opening the app doesn't have to
    /// read the provider's whole XMLTV file again. Kept next to channels.json.
    nonisolated static var savedGuideFile: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("Courtside", isDirectory: true).appendingPathComponent("guide.json")
    }

    private struct SavedGuide: Codable {
        let savedAt: Date
        let programmes: [String: [Programme]]
    }

    /// From an hour ago to what Settings shows ahead, and at least 12 hours (3.63, GuideRefresh.ahead): a new guide
    /// downloads when under 3 hours are left, so the EPG never goes blank before it.
    private var guideWindow: (from: Date, to: Date) {
        let hours = Double(max(UserDefaults.standard.integer(forKey: Prefs.guideHours), 2))
        let ahead = max(hours * 3600, GuideRefresh.ahead)
        return (Date().addingTimeInterval(-3600), Date().addingTimeInterval(ahead))
    }

    /// The saved copy keeps the same window.
    private var savedGuideEnd: Date { guideWindow.to }

    nonisolated private static func trimmed(_ all: [String: [Programme]], wanted: Set<String>,
                                            from: Date, to: Date) -> [String: [Programme]] {
        var out: [String: [Programme]] = [:]
        for (id, list) in all where wanted.contains(id) {
            let kept = list.filter { $0.start < to && $0.end > from }
            if !kept.isEmpty { out[id] = kept }
        }
        return out
    }

    nonisolated private static func writeSavedGuide(_ programmes: [String: [Programme]], savedAt: Date) -> Bool {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(SavedGuide(savedAt: savedAt, programmes: programmes)) else { return false }
        try? FileManager.default.createDirectory(at: savedGuideFile.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        return (try? data.write(to: savedGuideFile, options: .atomic)) != nil
    }

    /// Shows the saved guide (no download). Returns false when there's none to show.
    @discardableResult
    private func loadSavedGuide() async -> Bool {
        let wanted = Set(channels.map(\.epgID).filter { !$0.isEmpty })
        guard !wanted.isEmpty else { return false }
        let (from, to) = guideWindow
        let end = savedGuideEnd
        let json = Self.savedGuideFile
        let xml = Self.guideFile
        let loaded: (guide: [String: [Programme]], savedAt: Date?)? = await Task.detached(priority: .userInitiated) {
            if let data = try? Data(contentsOf: json) {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .secondsSince1970
                if let saved = try? decoder.decode(SavedGuide.self, from: data) {
                    return (Self.trimmed(saved.programmes, wanted: wanted, from: from, to: to), saved.savedAt)
                }
            }
            // Older versions kept only the provider's whole file: read it this once and save the small copy.
            guard FileManager.default.fileExists(atPath: xml.path),
                  let all = try? XtreamClient.parseGuide(file: xml, wanted: wanted, from: from, to: end) else { return nil }
            let date = (try? xml.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if Self.writeSavedGuide(all, savedAt: date ?? Date()) { try? FileManager.default.removeItem(at: xml) }
            return (Self.trimmed(all, wanted: wanted, from: from, to: to), date)
        }.value
        // A download that finished in the meantime is newer: keep it.
        guard let loaded, !loaded.guide.isEmpty, guide.isEmpty else { return false }
        guide = loaded.guide
        guideUpdated = loaded.savedAt
        await rematch()
        return true
    }

    /// Shows the saved guide instantly, and downloads a fresh one when asked or when there's no saved guide.
    /// `onlyIfChanged` (3.63): asks the provider first and downloads nothing when its guide file hasn't changed.
    func loadGuide(download: Bool = true, onlyIfChanged: Bool = false) async {
        guard let creds = credentials else { return }
        let wanted = Set(channels.map(\.epgID).filter { !$0.isEmpty })
        guard !wanted.isEmpty else {
            guideStatus = creds.isM3U ? "This playlist doesn't link its channels to a guide (no tvg-id)."
                                      : "Your provider doesn't link its channels to a guide."
            return
        }
        if guide.isEmpty { await loadSavedGuide() }
        if !download && !guide.isEmpty { return }   // the saved guide is recent enough

        let (from, to) = guideWindow
        let end = savedGuideEnd
        let file = Self.guideFile
        // A check that finds nothing new shows nothing (it's one small request).
        let meta = GuideRefresh.meta(for: creds)
        let conditional = onlyIfChanged && (meta?.canCheck ?? false)
        if !conditional { guideStatus = "Updating the guide…" }
        ConnLog.add(conditional ? "Checking whether the guide changed" : "Downloading the guide")
        guideGen += 1
        let gen = guideGen
        guideDownloading = !conditional
        guideFetching = true
        guideProgress = nil
        guideMegabytes = 0
        guideReading = false
        defer { if guideGen == gen { guideFetching = false; guideDownloading = false; guideReading = false } }
        do {
            // 3.44: a Stalker portal's guide is its own (get_epg_info), not an XMLTV file.
            if creds.isStalker {
                guideReading = true
                let all = try await Stalker.guide(creds, wanted: wanted, from: from, to: end)
                guard !Task.isCancelled, guideGen == gen else { return }
                let fresh = await Task.detached(priority: .utility) { () -> [String: [Programme]] in
                    _ = Self.writeSavedGuide(all, savedAt: Date())
                    return Self.trimmed(all, wanted: wanted, from: from, to: to)
                }.value
                guard !Task.isCancelled, guideGen == gen else { return }
                ConnLog.add("Finished the guide")
                GuideRefresh.downloaded(creds, etag: nil, lastModified: nil)
                guideUpdated = Date()
                guideStatus = fresh.isEmpty ? "The portal didn't send a guide for these channels." : nil
                await publishGuide(fresh)
                return
            }
            let validators = try await XtreamClient(creds: creds).downloadGuide(
                to: file, etag: conditional ? meta?.etag : nil, lastModified: conditional ? meta?.lastModified : nil
            ) { read, total in
                Task { @MainActor [weak self] in
                    guard let self, self.guideGen == gen else { return }
                    if read > 0, self.guideFetching, !self.guideDownloading { self.guideDownloading = true; self.guideStatus = "Updating the guide…" }
                    // Every chunk reports here: only a new whole MB or percent redraws (was every chunk, every view).
                    let mb = Int(read / 1_048_576)
                    let p: Double? = total > 0 ? (min(1, Double(read) / Double(total)) * 100).rounded(.down) / 100 : nil
                    if mb != self.guideMegabytes { self.guideMegabytes = mb }
                    if p != self.guideProgress { self.guideProgress = p }
                }
            }
            guard !Task.isCancelled, guideGen == gen else { return }
            guard let validators else {
                // 304: the provider's guide hasn't changed since the last download.
                ConnLog.add("Guide unchanged on the provider: nothing downloaded")
                GuideRefresh.checked(creds, savedAt: guideUpdated)
                guideStatus = nil
                return
            }
            guideDownloading = true
            guideReading = true
            ConnLog.add("Downloaded the guide; reading it")
            let fresh = try await Task.detached(priority: .utility) { () throws -> [String: [Programme]] in
                let all = try XtreamClient.parseGuide(file: file, wanted: wanted, from: from, to: end)
                // Keep only the small copy: the provider's file is large and only needed once.
                if Self.writeSavedGuide(all, savedAt: Date()) { try? FileManager.default.removeItem(at: file) }
                return Self.trimmed(all, wanted: wanted, from: from, to: to)
            }.value
            guard !Task.isCancelled, guideGen == gen else { return }
            ConnLog.add("Finished the guide")
            GuideRefresh.downloaded(creds, etag: validators.etag, lastModified: validators.lastModified)
            guideUpdated = Date()
            guideStatus = nil
            await publishGuide(fresh)
        } catch {
            if !Task.isCancelled, guideGen == gen {
                guideStatus = "Couldn't update the guide. \(error.localizedDescription)"
            }
        }
    }

    /// 3.63: a new guide only goes on screen when it differs from the one there (an unchanged one redraws and rematches
    /// nothing). Channels filled in from the provider (fillGuideGaps) are asked again later.
    private func publishGuide(_ fresh: [String: [Programme]]) async {
        guard fresh != guide else {
            ConnLog.add("Guide downloaded: no changes")
            return
        }
        guide = fresh
        gapTried = [:]
        await rematch(timed: true)
    }

    /// 3.63: channels already asked about (epg id → when), so one the provider has nothing for isn't asked again for
    /// half an hour.
    private var gapTried: [String: Date] = [:]
    /// A guide request is under way (a "changed?" check shows no progress until data actually arrives).
    private var guideFetching = false
    private var gapTask: Task<Void, Never>?

    /// 3.63: channels on screen with nothing on now in the guide file get their next few programmes straight from the
    /// provider (Xtream's short EPG), two at a time. Not for M3U playlists or portals (no such call).
    func fillGuideGaps(_ list: [Channel]) {
        guard let creds = credentials, !creds.isM3U, !creds.isStalker, !DemoData.isOn,
              gapTask == nil, !guideDownloading else { return }
        let now = Date()
        var seen = Set<String>()
        var todo: [Channel] = []
        for c in list where !c.epgID.isEmpty && !seen.contains(c.epgID) {
            seen.insert(c.epgID)
            if guide[c.epgID]?.on(now) != nil { continue }
            if let t = gapTried[c.epgID], now.timeIntervalSince(t) < 30 * 60 { continue }
            todo.append(c)
            if todo.count == 24 { break }
        }
        guard !todo.isEmpty else { return }
        for c in todo { gapTried[c.epgID] = now }
        gapTask = Task { [weak self] in
            let client = XtreamClient(creds: creds)
            var found: [String: [Programme]] = [:]
            var i = 0
            while i < todo.count {
                let pair = Array(todo[i..<min(i + 2, todo.count)])
                i += 2
                await withTaskGroup(of: (String, [Programme]).self) { group in
                    for c in pair {
                        group.addTask { (c.epgID, (try? await client.shortGuide(streamID: c.id)) ?? []) }
                    }
                    for await (id, progs) in group {
                        let upcoming = progs.filter { $0.end > now }
                        if !upcoming.isEmpty { found[id] = upcoming }
                    }
                }
            }
            guard let self else { return }
            self.gapTask = nil
            guard !found.isEmpty, self.credentials == creds else { return }
            var g = self.guide
            for (id, fresh) in found {
                var seenStart = Set<Date>()
                g[id] = ((g[id] ?? []) + fresh).filter { seenStart.insert($0.start).inserted }.sorted { $0.start < $1.start }
            }
            self.guide = g
            ConnLog.add("Filled in the guide for \(found.count) of \(todo.count) channels from the provider")
            await self.rematch()
        }
    }

    /// What a list's gap filling is keyed on: its channels and the guide download it's measured against.
    func gapKey(_ list: [Channel]) -> String {
        "\(list.count)-\(list.first?.id ?? 0)-\(list.last?.id ?? 0)-\(guideUpdated?.timeIntervalSince1970 ?? 0)"
    }

    /// Fills the gaps in `list` once the view has settled on it (moving through categories doesn't ask for each).
    func fillGuideGapsSoon(_ list: [Channel]) async {
        try? await Task.sleep(for: .milliseconds(600))
        guard !Task.isCancelled else { return }
        fillGuideGaps(list)
    }

    // MARK: Playback

    var recentChannelIDs: [Int] {
        get { (UserDefaults.standard.array(forKey: Prefs.recentChannels) as? [Int]) ?? [] }
        set { UserDefaults.standard.set(Array(newValue.prefix(50)), forKey: Prefs.recentChannels) }
    }

    /// Recently watched channels rank higher next time the streams are matched. The list isn't re-sorted
    /// straight away, so streams don't jump around while you tap through them.
    private func remember(_ id: Int) {
        saveLastChannel(id)
        recentChannelIDs = [id] + recentChannelIDs.filter { $0 != id }
    }

    // MARK: Open on last channel (3.170, Apple TV)

    private static let lastLiveAccount = "lastLiveAccount", lastLiveChannel = "lastLiveChannel"
    private static let lastLiveAt = "lastLiveAt", openingLast = "openingLast"

    /// A fingerprint, not the address itself: an M3U address holds the login.
    private var accountKey: String? {
        credentials.map { SHA256.hash(data: Data(($0.server + "|" + $0.username).utf8)).map { String(format: "%02x", $0) }.joined() }
    }

    private func saveLastChannel(_ id: Int) {
        let d = UserDefaults.standard
        // Only Apple TV opens on the last channel; elsewhere nothing is kept (and what 3.170 kept is removed).
        #if !os(tvOS)
        d.removeObject(forKey: Self.lastLiveAccount)
        return
        #endif
        d.set(accountKey, forKey: Self.lastLiveAccount)
        d.set(id, forKey: Self.lastLiveChannel)
        d.set(Date().timeIntervalSince1970, forKey: Self.lastLiveAt)
    }

    /// Called every minute while the app is up, so a TV switched off mid-game still has the right time.
    func keepLastChannelFresh() {
        if let id = (nowPlaying ?? pinned)?.channel.id { saveLastChannel(id) }
    }

    /// The channel to open, unless it was watched on an earlier day. The day turns over at 5 AM, and anything from
    /// the last 4 hours counts too, so watching across midnight (or 5 AM) still carries on.
    private var lastChannelDue: Int? {
        let d = UserDefaults.standard
        guard d.string(forKey: Self.lastLiveAccount) == accountKey,
              let id = d.object(forKey: Self.lastLiveChannel) as? Int else { return nil }
        let then = Date(timeIntervalSince1970: d.double(forKey: Self.lastLiveAt)), now = Date()
        let shift: TimeInterval = -5 * 3600
        guard now.timeIntervalSince(then) < 4 * 3600
                || Calendar.current.isDate(then.addingTimeInterval(shift), inSameDayAs: now.addingTimeInterval(shift))
        else { return nil }
        return id
    }

    /// Full screen on the channel watched last. `stillWanted` is asked again once the channels have loaded.
    func openLastChannel(stillWanted: @escaping () -> Bool) async {
        let d = UserDefaults.standard
        guard d.bool(forKey: Prefs.openLastChannel) else { return }
        // The last try never got as far as playing for a while (the app closed on it): skip this once.
        if d.bool(forKey: Self.openingLast) { d.set(false, forKey: Self.openingLast); return }
        guard let id = lastChannelDue else { return }
        // A moment for a Top Shelf card to arrive, then up to 15 seconds for the channels.
        for _ in 0..<30 {
            try? await Task.sleep(for: .milliseconds(500))
            if channelByID[id] != nil { break }
        }
        guard let channel = channelByID[id], nowPlaying == nil, pinned == nil, stillWanted(),
              !lock.locked(channel), !hiddenChannelIDs.contains(id) else { return }
        d.set(true, forKey: Self.openingLast)
        play(channel, lineup: channels.filter { $0.categoryID == channel.categoryID })
        try? await Task.sleep(for: .seconds(15))
        d.set(false, forKey: Self.openingLast)
    }

    // MARK: Start over and catch-up (3.172)

    var catchup: CatchupState?

    func canCatchUp(_ channel: Channel) -> Bool {
        guard (channel.archiveDays ?? 0) > 0, let creds = credentials else { return false }
        return !creds.isM3U && !creds.isStalker
    }

    func openCatchup(_ channel: Channel) {
        if lock.asks(lock.locked(channel), then: { [weak self] in self?.openCatchup(channel) }) { return }
        guard let creds = credentials else { return }
        catchup = CatchupState(channel: channel)
        Task { @MainActor in
            var state = CatchupState(channel: channel)
            do {
                let found = try await XtreamClient(creds: creds).archive(of: channel)
                state.shows = found.shows
                state.zone = found.zone
            } catch {
                state.error = "Couldn't get the list from the provider. Try again."
            }
            if catchup?.id == channel.id { catchup = state }
        }
    }

    func closeCatchup() { catchup = nil }

    func playCatchup(_ show: Programme) {
        guard let state = catchup, let creds = credentials,
              let url = XtreamClient(creds: creds).timeshiftURL(for: state.channel, show: show, zone: state.zone) else { return }
        catchup = nil
        // A moment for the list to close first, so the player isn't opened under it.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            VodStore.shared.playCatchup(state.channel, show: show, url: url)
        }
    }

    /// The lineup is what up/down flips through while watching.
    func play(_ channel: Channel, gameTitle: String? = nil, lineup: [Channel] = []) {
        if lock.asks(lock.locked(channel), then: { [weak self] in self?.play(channel, gameTitle: gameTitle, lineup: lineup) }) { return }
        // Mac: while the player has its own window, "watch" plays it there and leaves the app alone.
        if poppedOut {
            pin(channel, gameTitle: gameTitle, lineup: lineup)
            return
        }
        remember(channel.id)
        if let g = swapGame, g.title != gameTitle { swapGame = nil }
        nowPlaying = NowPlaying(channel: channel, gameTitle: gameTitle, lineup: lineup.isEmpty ? [channel] : lineup)
    }

    /// A channel or stream picked from a list (3.103): always goes straight to full screen. The corner player and
    /// transparent browse mode only appear when you back out of a full screen stream (`closePlayer`).
    func pick(_ channel: Channel, gameTitle: String? = nil, lineup: [Channel] = []) {
        if let p = pinned, p.channel.id == channel.id {
            play(channel, gameTitle: p.gameTitle ?? gameTitle, lineup: p.lineup.isEmpty ? lineup : p.lineup)
        } else {
            play(channel, gameTitle: gameTitle, lineup: lineup)
        }
    }

    /// Puts a stream in the pinned player at the top (only used when stepping or backing out of full screen, 3.103).
    func pin(_ channel: Channel, gameTitle: String? = nil, lineup: [Channel] = []) {
        remember(channel.id)
        pinned = NowPlaying(channel: channel, gameTitle: gameTitle, lineup: lineup.isEmpty ? [channel] : lineup)
    }

    /// Previous/next stream in the pinned player.
    func stepPinned(_ delta: Int) {
        guard let current = pinned, case let list = stepLineup(current), list.count > 1 else { return }
        let index = list.firstIndex(where: { $0.id == current.channel.id }) ?? 0
        let count = list.count
        let next = list[((index + delta) % count + count) % count]
        remember(next.id)
        pinned = NowPlaying(channel: next, gameTitle: current.gameTitle, lineup: current.lineup)
    }

    func switchStream(to channel: Channel) {
        guard let current = nowPlaying, channel.id != current.channel.id, !lockedTile(channel) else { return }
        remember(channel.id)
        nowPlaying = NowPlaying(channel: channel, gameTitle: current.gameTitle, lineup: current.lineup)
    }

    /// Up/down while watching: -1 is the previous stream, +1 the next, wrapping around.
    /// The stream kept freezing even after restarting it: say so and move to the next one (full screen or the
    /// player at the top), if there is one.
    func skipFrozenStream() {
        if let current = nowPlaying {
            guard current.lineup.count > 1 else {
                notice = "\(current.channel.name) keeps freezing. Try another channel."
                return
            }
            step(1)
            notice = "\(current.channel.name) kept freezing, so this is the next stream"
        } else if let current = pinned {
            guard current.lineup.count > 1 else {
                notice = "\(current.channel.name) keeps freezing. Try another channel."
                return
            }
            stepPinned(1)
            notice = "\(current.channel.name) kept freezing, so this is the next stream"
        }
    }

    func step(_ delta: Int) {
        guard let current = nowPlaying, case let list = stepLineup(current), list.count > 1 else { return }
        let index = list.firstIndex(where: { $0.id == current.channel.id }) ?? 0
        let count = list.count
        switchStream(to: list[((index + delta) % count + count) % count])
    }

    func playerTitle(_ item: NowPlaying) -> String {
        if let title = item.gameTitle { return title }
        if let p = currentProgramme(item.channel), !p.title.isEmpty { return p.title }
        return item.channel.name
    }

    var recentChannels: [Channel] {
        recentChannelIDs.compactMap { channelByID[$0] }
    }

    func closePlayer(transparent: Bool? = nil) {
        lastPlayedChannelID = nowPlaying?.channel.id
        let closing = nowPlaying
        nowPlaying = nil
        openSwapGameOnBack(closing: closing)
        // The stream you were last on carries on in the corner player or transparent browse mode (3.74).
        if let closing {
            backdropSession = transparent ?? UserDefaults.standard.bool(forKey: Prefs.backdropBrowse)
            pinned = closing
            return
        }
        // With a mini player underneath, the stream carries on there; otherwise stop it.
        if miniPlayers == 0 || !UserDefaults.standard.bool(forKey: Prefs.guidePreview) {
            PlaybackController.shared.stop()
        }
    }

    #if os(macOS)
    func openExternally(_ channel: Channel, apps: [String] = ["com.colliderli.iina", "org.videolan.vlc"]) {
        guard let url = streamURL(for: channel, hls: false) else { return }
        for bundleID in apps {
            if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                return
            }
        }
        notice = apps.count == 1
            ? "That player isn't installed on this Mac. Change the player in Settings."
            : "Neither IINA nor VLC is installed on this Mac."
    }
    #endif

    /// Apple TV: whether to play a channel with HDR playback (KSPlayer: FFmpeg reads the same TS stream VLC would,
    /// VideoToolbox decodes, HDR10 / HLG / Dolby Vision reach the TV as HDR). On by default (3.82: one simple toggle).
    func wantsHDRPlayer(_ channel: Channel) -> Bool {
        #if os(tvOS)
        return PlaybackController.hasHDRPlayer && (UserDefaults.standard.object(forKey: Prefs.hdrPlayerFor4K) as? Bool ?? true)
        #else
        return false
        #endif
    }

    /// Starts `channel` on the shared player: the HDR player for 4K on Apple TV (VLC if it shows nothing), VLC
    /// otherwise. Both read the same TS stream, so the provider only ever sees one connection.
    func startStream(_ channel: Channel, on controller: PlaybackController, bufferMs: Int) {
        guard let url = streamURL(for: channel, hls: !PlaybackController.usesVLC) else { return }
        controller.play(url, bufferMs: bufferMs, hdrPlayer: wantsHDRPlayer(channel))
    }

    func streamURL(for channel: Channel, hls: Bool) -> URL? {
        guard let creds = credentials else { return nil }
        return XtreamClient(creds: creds).streamURL(for: channel, hls: hls)
    }

    /// The address a Chromecast gets: the HLS stream, or for a Stalker portal (3.44) a fresh link straight from the
    /// portal, since the Chromecast can't reach this device's relay. Contains the login: never log it.
    func castURL(for channel: Channel) async -> URL? {
        guard let creds = credentials else { return nil }
        if creds.isStalker { return await Stalker.link(creds, channel: channel, hls: true) }
        return streamURL(for: channel, hls: true)
    }
}

extension Notification.Name {
    /// 3.121: full screen closed after a Clutch Alert swap; the object is that `Game`, whose feed screen should open.
    static let clutchBackToGame = Notification.Name("clutchBackToGame")
}

/// A game you asked to be told about when it starts (3.171). Kept on this device. While the app is open a banner comes
/// up; iPhone, iPad and Mac also get a notification when it's closed (Apple TV can't show one).
struct GameAlert: Codable, Equatable {
    let id: String
    var start: Date
    let title: String
    let league: String

    static func load() -> [GameAlert] {
        UserDefaults.standard.data(forKey: "gameAlerts")
            .flatMap { try? JSONDecoder().decode([GameAlert].self, from: $0) } ?? []
    }

    static func save(_ alerts: [GameAlert]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(alerts), forKey: "gameAlerts")
    }

    func schedule() {
        #if !os(tvOS)
        let delay = start.timeIntervalSinceNow
        guard delay > 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = "\(league) · Starting now"
        content.sound = .default
        let request = UNNotificationRequest(identifier: id, content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false))
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { allowed, _ in
            if allowed { UNUserNotificationCenter.current().add(request) }
        }
        #endif
    }

    func cancel() {
        #if !os(tvOS)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
        #endif
    }
}
