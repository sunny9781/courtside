import SwiftUI
import TVServices

@main
struct CourtsideTVApp: App {
    @State private var model = AppModel()
    @StateObject private var nav = TVNav()

    init() {
        Prefs.register()
    }

    var body: some Scene {
        WindowGroup {
            TVRootView()
                .pinQuestion()
                .catchupSheet()
                .environment(model)
                .environmentObject(nav)
                .preferredColorScheme(.dark)
        }
    }
}

enum TVTab: String, CaseIterable, Identifiable {
    case home = "Sports"
    case epg = "Live TV"
    /// 3.35: films and series, when the account has them (Settings › Movies & Shows can turn them off).
    case movies = "Movies"
    case shows = "TV Shows"
    case settings = "Settings"

    var id: String { rawValue }

    var symbol: String? {
        switch self {
        case .home: return nil
        case .epg: return "list.bullet.rectangle"
        case .movies: return "film"
        case .shows: return "tv"
        case .settings: return "slider.horizontal.3"
        }
    }

    /// The tabs to show: Movies and TV Shows whenever the account has them (3.84).
    @MainActor static var shown: [TVTab] {
        let vod = VodStore.shared
        return allCases.filter {
            switch $0 {
            case .movies: return vod.available && vod.hasMovies
            case .shows: return vod.available && vod.hasShows
            default: return true
            }
        }
    }
}

/// Where you are in each tab, kept while you move between tabs (like the Mac app).
@MainActor
final class TVNav: ObservableObject {
    enum HomeSelection: Hashable {
        case liveNow
        case sport(Sport)
        case league(String)
        /// 3.165 (Sunny): the All chip: every league of a sport with more games than fit on one screen.
        case allLeagues(Sport)
        /// A sport's finished games (2.45): their own entry at the end of the league list, out of the other lists.
        case finished(Sport)

        var sport: Sport? {
            switch self {
            case .sport(let s), .allLeagues(let s), .finished(let s): return s
            case .league(let id): return League.all.first { $0.id == id }?.sport
            case .liveNow: return nil
            }
        }
    }

    @Published var tab: TVTab = .home
    @Published var homeSelection: HomeSelection = .liveNow
    @Published var homePath: [String] = []
    /// 3.69: true once the user explicitly picks Live Now, 4K, or a sport (prevents startup auto-switch from overriding).
    var pickedSport = false
    /// Focus is on Home / EPG / Settings at the top. The player's video can't take focus then, so pressing down
    /// from the tabs still lands on the page's left column.
    @Published var tabsFocused = false
    /// Focus is on a screen's left column (sports, EPG categories, Settings sections).
    /// 3.77: not @Published so moving focus between rows never fires objectWillChange across the whole app.
    var sideFocused = false
    /// Focus is on Home's league list (beside the folded sports): Back goes to the sport, not the rail.
    var leaguesFocused = false
    @Published var sportRequest = 0
    /// Each tab remembers where you were: the Settings section and the EPG groups you'd opened.
    @Published var settingsSection = "Sports"   // the first tab (3.163)
    @Published var guidePath: [String] = []
    /// The EPG timeline is scrubbed later than now (2.91): left steps back in time instead of leaving the guide, so
    /// the rail, the corner player and the category list can't take focus meanwhile. Set only when it turns on or
    /// off, not on every step.
    @Published var guideScrubbed = false
    /// Back steps out one level: from a page to its left column's selected row, from the left column up to the
    /// tabs. These ask the screen (or the tabs) to take focus.
    @Published var sideRequest = 0
    @Published var tabsRequest = 0
    /// 3.115: the side menu (rail) was opened by moving left from the page, not by Back stepping out. Back then just
    /// closes it and returns to what was selected before, instead of leaving the app. Published so the Back handler
    /// is rebuilt when it changes.
    @Published var railUserOpened = false
    @Published var closeRailRequest = 0
    /// 3.47/3.50: a Top Shelf card opened this game. Its screen plays its first stream full screen as soon as it has one
    /// (at launch tvOS otherwise starts on the rail), for 20 seconds so a late channel list can't yank focus later.
    @Published var shelfGame: (id: String, until: Date)?
    /// 3.48: the app just opened. Home puts focus on its top sport once (tvOS otherwise starts on the rail, opened).
    var launchFocus = true
    /// 3.65: briefly disables the rail while Sports pushes/pops a game screen so tvOS doesn't flash the rail open.
    @Published var railLocked = false
    private var railUnlock: Task<Void, Never>?
    /// 3.155: in the rail, on a tab other than the one shown. Locking the rail then would switch to that tab.
    var railOnOtherTab = false

    func lockRail() {
        railLocked = true
        railUnlock?.cancel()
        railUnlock = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.railLocked = false
        }
    }

    enum Zone { case tabs, side, page }
    var zone: Zone { tabsFocused ? .tabs : (sideFocused ? .side : .page) }

    init() {
        switch DemoData.screen {
        case "sport", "busy": homeSelection = .sport(.basketball)
        case "game": homeSelection = .sport(.basketball); homePath = ["g1"]
        case "epg": tab = .epg
        case "settings": tab = .settings
        default: break
        }
    }
}

struct TVRootView: View {
    @Environment(AppModel.self) var model
    @EnvironmentObject var nav: TVNav
    @State private var shelfTold = Date.distantPast
    // 3.19: what the Top Shelf needs to pick games like Home (ShelfShare).
    @AppStorage(Prefs.favoriteSports) private var favoriteSports = ""
    @AppStorage(Prefs.sportOrder) private var sportOrder = ""
    @AppStorage(Prefs.hiddenSports) private var hiddenSports = ""
    @AppStorage(Prefs.hiddenLeagues) private var hiddenLeagues = ""
    @AppStorage(Prefs.hideScores) private var hideScores = false

    var body: some View {
        ZStack {
            TVPageBackground()
            if model.credentials == nil {
                TVLoginView()
            } else {
                TVShell()
            }
        }
        // A Top Shelf card (2.53): courtside://game/nba-401585123 opens that game's streams.
        .onOpenURL { url in
            guard url.scheme == "courtside" else { return }
            // 3.19: a sport card on the Top Shelf: courtside://sport/Basketball opens that sport on Home.
            if url.host == "sport" {
                guard let sport = Sport(rawValue: url.lastPathComponent) else { return }
                nav.tab = .home
                nav.homeSelection = .sport(sport)
                nav.homePath = []
                return
            }
            guard url.host == "game" else { return }
            let gameID = url.lastPathComponent
            guard !gameID.isEmpty, gameID != "/" else { return }
            let leagueID = String(gameID.prefix { $0 != "-" })
            nav.tab = .home
            if League.all.contains(where: { $0.id == leagueID }) { nav.homeSelection = .league(leagueID) }
            nav.homePath = [gameID]
            nav.shelfGame = (gameID, Date().addingTimeInterval(20))
        }
        // New scores: ask the Home screen to redraw the Top Shelf cards (at most once a minute).
        .onAppear { ShelfShare.update() }
        .onChange(of: [favoriteSports, sportOrder, hiddenSports, hiddenLeagues]) { ShelfShare.update() }
        .onChange(of: hideScores) { ShelfShare.update() }   // 3.118: Top Shelf cards without scores too
        .onChange(of: model.games) {
            ShelfShare.update()   // favourite sports, order, hidden ones for the Top Shelf (3.19)
            guard Date().timeIntervalSince(shelfTold) > 60 else { return }
            shelfTold = Date()
            TVTopShelfContentProvider.topShelfContentDidChange()
        }
    }
}

/// The same layout as the Mac: tabs centred along the top, connections on the left, last update on the right,
/// and the selected screen below. The player covers everything.
struct TVShell: View {
    @Environment(AppModel.self) var model
    @EnvironmentObject var nav: TVNav
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var multiview = TVMultiview.shared
    @ObservedObject private var vod = VodStore.shared
    @ObservedObject private var vodPlayer = VodPlayerController.shared
    @AppStorage(Prefs.vodTab) private var vodTab = true
    @AppStorage(Prefs.backdropBrowse) private var backdropBrowse = true

    /// 3.170: a stream was on when you left, so coming back opens it again.
    @State private var leftWhilePlaying = false
    @State private var askedLastChannel = false

    private func openLastChannel() {
        let tab = nav.tab
        Task {
            await model.openLastChannel { nav.tab == tab && nav.homePath.isEmpty && vod.playing == nil && !multiview.active }
        }
    }

    private var backdrop: Bool {
        model.backdropSession && model.pinned != nil && model.nowPlaying == nil && !multiview.active && vod.playing == nil
    }

    var body: some View {
        let _ = (Theme.backdropActive = backdrop)
        // Full screen is drawn on top of everything in this same screen (like the Mac), not as a separate
        // presentation: moving the video between two windows is what left the player at the top black.
        ZStack {
            // 3.71/3.72: transparent full-screen browse mode keeps the live video behind the app with a light dark wash.
            if backdrop {
                TVVideoSurface(view: PlaybackController.shared.view)
                    .ignoresSafeArea()
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
            }
            shell
                .environment(\.backdropActive, backdrop)
                .opacity(model.nowPlaying == nil && !multiview.active && vod.playing == nil ? 1 : 0)
                .disabled(model.nowPlaying != nil || multiview.active || vod.playing != nil)
            if vod.playing != nil {
                // 3.35: a film or episode, over everything (the live stream stopped before it started).
                TVVodPlayerView()
                    .transition(.opacity)
                    .zIndex(1)
            } else if let item = model.nowPlaying {
                // 3.83: no opacity transition on TVPlayerView so the shared video view never gets orphaned while fading out.
                TVPlayerView(item: item)
                    .zIndex(1)
            } else if multiview.active {
                // Multiview (2.30): two streams side by side, over everything.
                TVMultiviewView()
                    .transition(.opacity)
                    .zIndex(1)
            }
            // 3.83: syncs HDR/SDR display mode cleanly across transparent/corner channel switches without early SDR resets.
            TVDisplaySync()
                .frame(width: 0, height: 0)
            // 3.84: starts & tracks the pinned stream in both transparent and corner modes.
            if let item = model.pinned {
                TVPinnedStreamSync(item: item)
            }
            // Clutch Alert (3.64/3.92) on a page with the mini/transparent player (temporary 10s in Settings).
            if model.nowPlaying == nil && !multiview.active && vod.playing == nil {
                ClutchBanner(inSettings: nav.tab == .settings)
                    .focusSection()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 50)
                    .padding(.trailing, 60)
                    .zIndex(2)
            }
            if let message = model.notice {
                Text(tr(message))
                    .font(.system(size: 29, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 30)
                    .padding(.vertical, 16)
                    .background(Capsule().fill(.black.opacity(0.8)))
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 50)
                    .zIndex(2)
                    .task(id: message) {
                        try? await Task.sleep(for: .seconds(message.count > 80 ? 12 : 5))
                        if model.notice == message { model.notice = nil }
                    }
            }
        }
        .animation(.easeOut(duration: 0.2), value: multiview.active)
    }

    /// Just left full screen: the rail can't take focus for a moment (see shell).
    @State private var leavingFullScreen = false

    private var shell: some View {
        ZStack(alignment: .bottomLeading) {
            // 3.72: VStack keeps all pages cleanly ABOVE TVNowPlayingBar so scrolling content never bleeds behind it.
            VStack(spacing: 0) {
                ZStack(alignment: .bottomLeading) {
                    // No top bar (2.24, like Android TV 2.7): the tabs and the status are in the rail down the left edge, and
                    // every page starts at the top, just right of the rail.
                    Group {
                        switch nav.tab {
                        case .home: TVHomeView()
                        case .epg: TVLiveView()
                        case .movies: TVMoviesView(kind: .movie)
                        case .shows: TVMoviesView(kind: .series)
                        case .settings: TVSettingsView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea(.container, edges: .horizontal)
                    .padding(.leading, TVLayout.rail)
                    .focusSection()
                    // The player: bottom-left corner right above the now-playing bar (hidden in 3.71/3.74 transparent browse mode).
                    if let item = model.pinned, !model.backdropSession {
                        TVPinnedStrip(item: item, game: nil)
                            .padding(.leading, TVLayout.rail)
                            .padding(.bottom, TVLayout.margin)
                            .focusSection()
                            // While the EPG is scrubbed, left steps back in time rather than landing on the player.
                            .disabled(nav.guideScrubbed)
                    }
                    // Channels or the guide refreshing (2.94): a bar along the very bottom of the screen. Its words sit above it
                    // only with nothing playing; otherwise the now-playing bar says it at its right end.
                    RefreshStrip(showLabel: model.pinned == nil, labelSize: 22, barHeight: 5)
                        .padding(.leading, TVLayout.rail)
                        .animation(.easeOut(duration: 0.2), value: model.refreshState == nil)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                if let item = model.pinned {
                    TVNowPlayingBar(item: item)
                        .padding(.leading, TVLayout.rail)
                        .allowsHitTesting(false)
                }
            }
            .padding(.top, TVLayout.margin)
            // The rail stays slim, icons only (2.38), so the player stays in view; it opens edge-to-edge over
            // the page only while it has focus (3.37/3.79, matching Android TV's NavRail).
            TVRail()
                .frame(maxHeight: .infinity, alignment: .top)
                .zIndex(2)
                // Leaving full screen or switching between Sports and a game (3.65): focus stays inside the page,
                // not on the rail, which tvOS otherwise picks for a moment and flashes open.
                .disabled(model.nowPlaying != nil || leavingFullScreen || nav.railLocked || nav.guideScrubbed)
        }
        .onChange(of: nav.homePath) { nav.lockRail() }
        .onChange(of: model.nowPlaying == nil) {
            guard model.nowPlaying == nil else { return }
            leavingFullScreen = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(700))
                leavingFullScreen = false
            }
        }
        // Use almost the whole screen: no Apple TV insets at the sides, top or bottom, just our own small margin
        // (the bottom inset left a big empty strip under the now-playing bar).
        .ignoresSafeArea(.container, edges: .all)
        // Back on EPG or Settings goes to Home; on a game screen it goes back to the Home list (also when focus
        // isn't inside the game screen, e.g. right after full screen); on the Home list it leaves the app, as
        // usual on Apple TV.
        .onExitCommand(perform: exitAction)
        // Play/Pause on the remote:
        // - Short press outside full screen stops the player (and frees the connection).
        // - Hold Play/Pause (3.83: ONE single window recognizer so full screen and browse mode never compete!):
        //   • In full screen: exits into the alternate browse mode (corner if transparent is default, or transparent if corner is default).
        //   • In transparent/corner mode: opens the pinned stream full screen.
        .background(TVPlayPauseHold(action: {
            guard !multiview.active, vod.playing == nil else { return }
            if model.nowPlaying != nil {
                model.closePlayer(transparent: !UserDefaults.standard.bool(forKey: Prefs.backdropBrowse))
            } else if let item = model.pinned {
                model.play(item.channel, gameTitle: item.gameTitle, lineup: item.lineup)
            }
        }, tap: {
            guard model.nowPlaying == nil, !multiview.active, vod.playing == nil, model.pinned != nil else { return }
            PlaybackController.shared.stop()
            model.pinned = nil
            model.checkConnectionsSoon()
        }))
        .animation(.easeOut(duration: 0.25), value: model.pinned == nil)
        // 3.80/3.83: reset HDR/display mode once playback actually stops (not preemptively when switching channels).
        .onChange(of: model.pinned == nil) {
            if model.pinned == nil && model.nowPlaying == nil { DisplayMatcher.reset() }
        }
        .task { await model.refresh() }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                if scenePhase == .active { model.checkAlerts() }
            }
        }
        .task {
            guard !askedLastChannel else { return }
            askedLastChannel = true
            openLastChannel()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if scenePhase == .active { model.keepLastChannelFresh() }
            }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .inactive { vodPlayer.pause() }
            if scenePhase == .background { vodPlayer.pauseAndSave() }
            if scenePhase == .active {
                Task { await model.cameBack() }
                if leftWhilePlaying { leftWhilePlaying = false; openLastChannel() }
            }
            // Leaving the app or Apple TV going to sleep (3.90): stop any active/pinned live stream and reset HDR so
            // waking up later never leaves a dead black backdrop covering the purple gradient or holds a stale connection.
            if scenePhase == .background {
                leftWhilePlaying = model.nowPlaying != nil || model.pinned != nil
                UserDefaults.standard.set(false, forKey: "openingLast")   // left on purpose, not a crash
                multiview.end(model: model)
                if model.nowPlaying != nil || model.pinned != nil {
                    PlaybackController.shared.stop()
                    model.nowPlaying = nil
                    model.pinned = nil
                    DisplayMatcher.reset()
                }
            }
        }
        // 3.121: Back from a stream you swapped to through a Clutch Alert opens that game's feed screen.
        .onReceive(NotificationCenter.default.publisher(for: .clutchBackToGame)) { note in
            guard let g = note.object as? Game else { return }
            nav.tab = .home
            nav.homeSelection = .league(g.league.id)
            nav.homePath = [g.id]
        }
        .onReceive(NotificationCenter.default.publisher(for: .tvSwitchTab)) { note in
            guard let tab = note.object as? TVTab else { return }
            // 3.155: Sports never reopens on a game that has left the schedule.
            if tab == .home, let id = nav.homePath.last, model.gameIsGone(id) { nav.homePath = [] }
            switchTab(tab)
        }
        // 3.35: the film player opens what Movies & Shows asks for; leaving the app pauses it and saves your place.
        .onChange(of: vod.playing?.id) {
            if let p = vod.playing, vodPlayer.play?.id != p.id, vodPlayer.play?.key != p.key { vodPlayer.open(p) }
        }
        // A Movies or TV Shows tab that goes away (turned off, or another account) leaves for Home.
        .onChange(of: TVTab.shown) { if !TVTab.shown.contains(nav.tab) { nav.tab = .home } }
    }

    /// Back steps out one level at a time: a page (games, channels, a setting) → the selected row on the left →
    /// the tabs → Home's tab → leaves the app. A game screen goes back to its card first.
    private var exitAction: (() -> Void)? {
        // 3.77: only nil when on the rail at Home's root (lets tvOS exit the app). Reading nav.zone inside the
        // closure means sideFocused/leaguesFocused never need to be @Published or redraw the whole shell on scroll.
        if nav.tabsFocused && !nav.railUserOpened && nav.tab == .home && nav.homePath.isEmpty { return nil }
        return {
            if nav.railUserOpened { nav.closeRailRequest += 1; return }
            if nav.tab == .home && !nav.homePath.isEmpty && nav.zone != .tabs {
                nav.lockRail()
                nav.homePath.removeLast()
                return
            }
            // EPG scrubbed later (2.91): Back first goes back to now, staying on the channel.
            if nav.tab == .epg && nav.guideScrubbed && nav.zone == .page {
                NotificationCenter.default.post(name: .tvGuideNow, object: nil)
                return
            }
            switch nav.zone {
            case .page: nav.sideRequest += 1
            case .side where nav.tab == .home && nav.leaguesFocused: nav.sportRequest += 1
            case .side: nav.tabsRequest += 1
            case .tabs:
                if nav.tab == .home { nav.homePath.removeAll() } else { switchTab(.home) }
                nav.tabsRequest += 1
            }
        }
    }

    /// The player at the top keeps playing while you look at another tab.
    private func switchTab(_ tab: TVTab) {
        guard tab != nav.tab else { return }
        nav.tab = tab
    }

    /// The game the player's stream was started from, so its score shows beside the video on every tab.
    private var pinnedGame: Game? {
        guard let item = model.pinned, let title = item.gameTitle else { return nil }
        return model.games.first { $0.title == title && model.pinnedIsFrom(gameID: $0.id) }
    }
}

extension Notification.Name {
    static let tvSwitchTab = Notification.Name("tvSwitchTab")
    /// Back on a scrubbed EPG: the timeline goes back to now.
    static let tvGuideNow = Notification.Name("tvGuideNow")
}

/// "1.22"
private var appVersion: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
}

/// What the EPG refresh is doing ("Refreshing EPG…", "EPG refreshes after this stream"), or nil when idle
/// (3.28: the "EPG 9:10 PM" time is gone; Settings › Updates still says when it last downloaded).
@MainActor
func tvEPGStatus(_ model: AppModel) -> (text: String, busy: Bool)? {
    if model.refreshWaiting { return ("EPG refreshes after this stream", true) }
    if let refresh = model.refreshState { return (refresh.label, true) }
    return nil
}

/// Home, EPG and Settings down the left edge, where every move starts (2.24, like Android TV): left from a page's
/// left column opens it, right (or clicking a tab) goes back into the page on its selected item, never straight to
/// the games. Icons only (2.38), so it never covers the player. Moving through the tabs doesn't switch the page; clicking a tab, or going right off it, does.
/// At the bottom: connections and the version button (its text pops out when focused).
struct TVRail: View {
    @Environment(AppModel.self) var model
    @EnvironmentObject var nav: TVNav
    @ObservedObject private var versions = VersionCheck.shared
    // The Movies and TV Shows tabs come and go with the account (TVTab.shown reads these).
    @ObservedObject private var vod = VodStore.shared
    @AppStorage(Prefs.vodTab) private var vodTab = true
    enum Item: Hashable { case tab(TVTab) }
    @FocusState private var focused: Item?
    /// The tab under focus, shown once focus leaves the rail (going right).
    @State private var waitingTab: TVTab?
    /// 3.115: focus came here from Back stepping out of the page (then Back leaves the app as before).
    @State private var enteredByBack = false
    /// Inside the rail's side padding.
    private let inner = TVLayout.rail - 24
    /// 3.37 (Sunny): while it has focus the rail opens over the page with each tab's name, every row the same width
    /// so Down stays in the rail. The page doesn't move; no animation (it stuttered in 2.36).
    private var open: Bool { focused != nil }
    private let openWidth: CGFloat = 340

    private func symbol(_ tab: TVTab) -> String {
        switch tab {
        case .home: return "sportscourt.fill"
        case .epg: return "list.bullet.rectangle"
        case .movies: return "film"
        case .shows: return "tv"
        case .settings: return "slider.horizontal.3"
        }
    }

    var body: some View {
        // The tabs in the middle of the screen's height (back from the top, 3.114); the status and version at the bottom.
        ZStack(alignment: .leading) {
          VStack(alignment: .leading, spacing: 10) {
            ForEach(TVTab.shown) { tab in
                Button {
                    waitingTab = nil
                    NotificationCenter.default.post(name: .tvSwitchTab, object: tab)
                    // Into the page, on its selected item (the rail closes as focus leaves it).
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(60))
                        nav.sideRequest += 1
                    }
                } label: {
                    HStack(spacing: 20) {
                        Image(systemName: symbol(tab))
                            .font(.system(size: 29))
                            .frame(width: 40)
                        if open {
                            Text(tr(tab.rawValue))
                                .font(.system(size: 29, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }
                    .foregroundStyle(focused == .tab(tab) ? Theme.bg : (nav.tab == tab ? Theme.accent : Theme.muted))
                }
                .buttonStyle(TVRowButtonStyle(selected: nav.tab == tab))
                .focused($focused, equals: .tab(tab))
                .frame(width: open ? openWidth - 24 : inner, alignment: .leading)
            }
          }
          .frame(maxHeight: .infinity, alignment: .center)
          VStack(alignment: .leading, spacing: 10) {
            Spacer(minLength: 0)
            status
            // Newer Courtside out? Apple TV is updated from the Mac, so this is only a sign, not a button: it can't be
            // selected, and turns yellow when an update is available (checked on opening and every hour).
            // 2.66: up to date, the version number instead.
            // 3.55 (Sunny): the open rail names it beside its icon.
            if open {
                HStack(spacing: 20) {
                    Image(systemName: versions.newer != nil ? "arrow.down.circle.fill" : "info.circle")
                        .font(.system(size: 29))
                        .frame(width: 40)
                    Text(tr(versions.newer.map { "Update to \($0)" } ?? "Version \(appVersion)"))
                        .font(.system(size: 25, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                }
                .foregroundStyle(versions.newer != nil ? Theme.champion : Theme.muted)
                .padding(.horizontal, 22)  // the tab rows' padding (TVRowButtonStyle), so icons and names line up (3.58)
                .frame(width: openWidth - 24, alignment: .leading)
            } else {
            Group {
                if versions.newer != nil {
                    // 3.124: named, so the yellow icon means something before the rail is opened.
                    VStack(spacing: 4) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 29))
                        Text("Update").font(.system(size: 23, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(Theme.champion)
                } else {
                    Text(tr(appVersion))
                        .font(.system(size: 23, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .frame(width: 40)
            .padding(.horizontal, 16)
            .frame(width: inner, alignment: .leading)
            }
          }
          .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, TVLayout.margin)
        .frame(width: open ? openWidth : TVLayout.rail, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        // Closed, the rail shows the page background; open, full-height dark panel matching Android TV's NavRail (3.76/3.79).
        // 3.124 (Sunny): fully solid (the page used to show through as ghost text), with a dark veil over the page
        // to its right so the eye goes to the menu.
        .background(open ? Color(hex: 0x0E0D18) : Color.clear)
        .background(alignment: .leading) {
            Color.black.opacity(open ? 0.6 : 0)
                .frame(width: 3840)
                .allowsHitTesting(false)
                .animation(.easeOut(duration: 0.15), value: open)
        }
        .overlay(alignment: .trailing) {
            if open { Rectangle().fill(Theme.border).frame(width: 2) }
        }
        .focusSection()
        // Coming onto the rail lands on the tab you're on (so it doesn't switch by accident).
        .defaultFocus($focused, .tab(nav.tab), priority: .userInitiated)
        .onChange(of: waitingTab) { nav.railOnOtherTab = waitingTab != nil }
        // Back from a left column: to the tab you're on.
        .onChange(of: nav.tabsRequest) { enteredByBack = true; focused = .tab(nav.tab) }
        // 3.115: Back on a rail you opened yourself closes it and goes back to the page's selected item, without
        // switching to a tab you had only moved onto.
        .onChange(of: nav.closeRailRequest) { waitingTab = nil; focused = nil }
        // Moving through the tabs doesn't switch the page (2.36); leaving the rail (right) shows the tab you were
        // on, and lands on the page's selected item.
        .onChange(of: focused) {
            let on = focused != nil
            if nav.tabsFocused != on { nav.tabsFocused = on }
            let userOpened = on && !enteredByBack
            if !on { enteredByBack = false }
            if nav.railUserOpened != userOpened { nav.railUserOpened = userOpened }
            guard let focused else {
                if let waitingTab { NotificationCenter.default.post(name: .tvSwitchTab, object: waitingTab) }
                waitingTab = nil
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(60))
                    if !nav.tabsFocused && !nav.sideFocused && model.nowPlaying == nil { nav.sideRequest += 1 }
                }
                return
            }
            guard case .tab(let tab) = focused, tab != nav.tab else { waitingTab = nil; return }
            waitingTab = tab
        }
        .task {
            while !Task.isCancelled {
                await versions.check()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    /// Connections ("1/2", orange at the limit) under the icons. No EPG status (3.32, Sunny).
    @ViewBuilder
    private var status: some View {
        VStack(spacing: 16) {
            if let max = model.account?.maxConnections, max > 0, open {
                // 3.55 (Sunny): the open rail names it beside its icon.
                let active = model.account?.activeConnections ?? 0
                HStack(spacing: 20) {
                    Image(systemName: "person.2.fill").font(.system(size: 23)).frame(width: 40)
                    Text("Connections").font(.system(size: 25, weight: .semibold))
                    Text("\(active)/\(max)").font(.system(size: 25, weight: .semibold).monospacedDigit())
                }
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(active >= max ? Theme.accent : Theme.muted)
                .padding(.horizontal, 22)  // the tab rows' padding (TVRowButtonStyle), so icons and names line up (3.58)
                .frame(width: openWidth - 24, alignment: .leading)
            } else if let max = model.account?.maxConnections, max > 0 {
                let active = model.account?.activeConnections ?? 0
                VStack(spacing: 4) {
                    Image(systemName: "person.2.fill").font(.system(size: 23))
                    // 3.124 (Sunny): "1 of 2" reads as connections in use; "1/2" didn't say much on the closed rail.
                    Text("\(active) of \(max)").font(.system(size: 23, weight: .semibold).monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .foregroundStyle(active >= max ? Theme.accent : Theme.muted)
            }
        }
        .frame(width: open ? openWidth - 24 : inner, alignment: open ? .leading : .center)
        .padding(.bottom, 6)
    }
}

/// 3.83: keeps HDR/SDR display mode in sync when switching channels in transparent/corner mode without prematurely
/// resetting to SDR (eliminates HDR10 → SDR → HLG double-flicker and HDR10 → HDR10 flicker).
private struct TVDisplaySync: View {
    @Environment(AppModel.self) var model
    @ObservedObject private var controller = PlaybackController.shared
    @AppStorage(Prefs.matchFrameRate) private var matchFrameRate = false

    var body: some View {
        Color.clear
            .onChange(of: controller.displayCriteria) {
                guard model.pinned != nil || model.nowPlaying != nil,
                      let criteria = controller.displayCriteria else { return }
                DisplayMatcher.apply(criteria)
            }
            .onChange(of: controller.frameRate) {
                guard model.pinned != nil, model.nowPlaying == nil,
                      controller.displayCriteria == nil, controller.frameRate > 0 else { return }
                if matchFrameRate {
                    DisplayMatcher.match(frameRate: controller.frameRate, height: controller.resolution)
                } else if DisplayMatcher.hdrApplied {
                    DisplayMatcher.reset()
                }
            }
    }
}
