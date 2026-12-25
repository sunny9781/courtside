import SwiftUI
import AppKit

enum Route: Hashable {
    case home
    case sport(Sport)
    case guide
    /// 3.35: films and series, when the account has them.
    case movies
    case shows
    case settings
}

/// Top bar plus the selected screen, with the player covering everything when a stream is open.
struct ShellView: View {
    @Environment(AppModel.self) var model
    /// The window's size, so the player can be capped at half of it.
    @State private var windowSize = CGSize(width: 1400, height: 900)
    /// What's typed in the top bar's filter box (EPG and game screens); cleared when you move on.
    @State private var filter = ""
    @State private var route: Route = .home
    @State private var openGameID: String?
    /// The sport picked in Home's left column; nil means "All sports".
    @State private var selectedSport: Sport?
    @State private var selectedLeague: String?
    @ObservedObject private var multiview = Multiview.shared
    @ObservedObject private var vod = VodStore.shared
    @ObservedObject private var vodPlayer = VodPlayerController.shared
    @AppStorage(Prefs.vodTab) private var vodTab = true

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                TopBar(route: route, onBack: onHome && openGameID != nil ? { openGameID = nil } : nil,
                       filter: showsFilter ? $filter : nil) { navigate(to: $0) }
                // The pinned player: only while something is playing, in the same spot on every screen.
                if let item = model.pinned {
                    // No score beside the video: the broadcast already shows it.
                    PinnedPlayerBar(item: item, hidden: model.nowPlaying != nil, game: nil,
                                    maxVideoHeight: min(windowSize.height * 0.5, windowSize.width * 0.45 * 9 / 16))
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // Channels or the guide refreshing (2.94): a bar along the bottom of the window.
                    .overlay(alignment: .bottom) { RefreshStrip() }
                    .animation(.easeOut(duration: 0.2), value: model.refreshState == nil)
            }
            .background(PageBackground())
            .ignoresSafeArea()
            // A mute lasts while something is playing; the next thing you start has sound.
            .onChange(of: model.pinned == nil && model.nowPlaying == nil) { _, idle in
                if idle { PlaybackController.shared.setMuted(false) }
            }

            if let item = model.nowPlaying {
                PlayerView(item: item)
                    .transition(.opacity)
                    .zIndex(1)
            }

            // Multiview (2.44): two streams side by side over the whole window.
            if multiview.active {
                MacMultiviewView()
                    .transition(.opacity)
                    .zIndex(2)
            }

            // 3.35: a film or episode, over the whole window.
            if vod.playing != nil {
                MacVodPlayerView()
                    .transition(.opacity)
                    .zIndex(3)
            }
        }
        .onChange(of: vod.playing?.id) {
            if let p = vod.playing, vodPlayer.play?.id != p.id, vodPlayer.play?.key != p.key { vodPlayer.open(p) }
        }
        // A Movies or TV Shows tab that goes away (turned off, or another account) leaves for Home.
        .onChange(of: vod.available && vodTab) {
            if !(vod.available && vodTab) && (route == .movies || route == .shows) { route = .home }
        }
        .animation(.easeInOut(duration: 0.2), value: model.nowPlaying)
        .animation(.easeInOut(duration: 0.2), value: multiview.active)
        .animation(.easeOut(duration: 0.25), value: model.pinned == nil)
        // Clutch Alert (3.64): top right, over the page or full screen (not over multiview or a film).
        .overlay(alignment: .topTrailing) {
            if !multiview.active && vod.playing == nil {
                ClutchBanner().padding(.top, 54).padding(.trailing, 18)
            }
        }
        .overlay(alignment: .bottom) {
            if let notice = model.notice {
                Text(tr(notice))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Theme.raised))
                    .padding(.bottom, 24)
                    .task(id: notice) {
                        try? await Task.sleep(for: .seconds(4))
                        if model.notice == notice { model.notice = nil }
                    }
            }
        }
        .task {
            await model.refresh()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                model.checkAlerts()
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { windowSize = $0 }
        // 3.152: the Mac going to sleep (lid closed) stops the stream, so it doesn't hold a connection meanwhile.
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in
            multiview.end(model: model)
            model.nowPlaying = nil
            model.pinned = nil
            PlaybackController.shared.stop()
            vodPlayer.pauseAndSave()
        }
        .onChange(of: route) { filter = "" }
        .onChange(of: openGameID) { filter = "" }
        // 3.121: Back from a stream you swapped to through a Clutch Alert opens that game's feed screen.
        .onReceive(NotificationCenter.default.publisher(for: .clutchBackToGame)) { note in
            guard let game = note.object as? Game else { return }
            selectedSport = game.league.sport
            selectedLeague = nil
            route = .home
            openGameID = game.id
        }
        .onReceive(NotificationCenter.default.publisher(for: .openGame)) { note in
            guard let id = note.object as? String, let game = model.game(id) else { return }
            selectedSport = game.league.sport
            selectedLeague = nil
            route = .home
            openGameID = id
        }
    }

    /// The filter box in the top bar shows on the EPG and on game screens.
    private var showsFilter: Bool { route == .guide || (onHome && openGameID != nil) }

    /// The game the player's stream was started from, so its score stays in the player strip on every screen
    /// (EPG and Settings too) for as long as that stream plays.
    private var pinnedGame: Game? {
        guard let item = model.pinned, let title = item.gameTitle else { return nil }
        if onHome, let id = openGameID, model.pinnedIsFrom(gameID: id) {
            return model.game(id)
        }
        return model.games.first { $0.title == title && model.pinnedIsFrom(gameID: $0.id) }
    }

    private var onHome: Bool {
        if case .sport = route { return true }
        return route == .home
    }

    /// Tabs keep their place: an open game stays open, and whatever the mini player is playing keeps going
    /// in the background. Clicking Home while already on Home goes back to the overview.
    private func navigate(to target: Route) {
        let goingHome = target == .home
        if goingHome && onHome {
            openGameID = nil
            return
        }
        if target == route { return }
        route = target
    }

    @ViewBuilder
    private var content: some View {
        switch route {
        case .home, .sport:
            if let id = openGameID, let game = model.game(id) {
                GameDetailView(search: $filter, game: game) {
                    openGameID = nil
                }
            } else {
                DashboardView(selectedSport: $selectedSport, selectedLeague: $selectedLeague) { game in
                    openGameID = game.id
                }
            }
        case .guide:
            GuideView(categorySearch: $filter) { gameID in
                if let game = model.game(gameID) {
                    selectedSport = game.league.sport
                    selectedLeague = nil
                    route = .home
                    openGameID = gameID
                }
            }
        case .movies:
            MacMoviesView(kind: .movie)
        case .shows:
            MacMoviesView(kind: .series)
        case .settings:
            SettingsView()
        }
    }
}

/// Along the top: Courtside (home and sports), Live TV (the guide) and Settings.
/// It sits in the window's title bar area, so it leaves room for the window buttons on the left.
struct TopBar: View {
    @Environment(AppModel.self) var model
    @ObservedObject private var updater = AppUpdater.shared
    @ObservedObject private var vod = VodStore.shared
    @AppStorage(Prefs.vodTab) private var vodTab = true
    let route: Route
    /// Set on a game screen: a back arrow on the left.
    var onBack: (() -> Void)? = nil
    /// Set on the EPG and game screens: the filter box, on the right.
    var filter: Binding<String>? = nil
    let onNavigate: (Route) -> Void

    private var onHome: Bool {
        if case .sport = route { return true }
        return route == .home
    }

    var body: some View {
        ZStack {
            // Tabs in the middle of the bar.
            HStack(spacing: 10) {
                TopTab(title: "Sports", symbol: nil, selected: onHome) { go(.home) }
                TopTab(title: "Live TV", symbol: "list.bullet.rectangle", selected: route == .guide) { go(.guide) }
                if vod.available && vodTab && vod.hasMovies {
                    TopTab(title: "Movies", symbol: "film", selected: route == .movies) { go(.movies) }
                }
                if vod.available && vodTab && vod.hasShows {
                    TopTab(title: "TV Shows", symbol: "tv", selected: route == .shows) { go(.shows) }
                }
                TopTab(title: "Settings", symbol: "slider.horizontal.3", selected: route == .settings) { go(.settings) }
            }

            // Left (after the window buttons): back, connections in use, and "EPG ⟳" (refresh).
            HStack(spacing: 10) {
                Spacer().frame(width: 78)
                if let onBack {
                    RoundIconButton(symbol: "chevron.left", help: "Back (⌘[)", action: onBack)
                        .keyboardShortcut("[", modifiers: .command)
                }
                ConnectionsPill(account: model.account)
                // Like the TVs: "Refreshing EPG 45%" with a bar while it downloads, or waiting for the stream to stop.
                if model.downloadingChannels || model.guideDownloading {
                    EPGProgress()
                } else if model.refreshWaiting {
                    Text("EPG refreshes after this stream")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.muted)
                        .padding(.horizontal, 12)
                } else if let saved = model.savedAt {
                    EPGRefreshButton(date: saved) { Task { await model.refresh(force: true) } }
                }
                Spacer()
                if let filter {
                    Field(placeholder: "Filter", text: filter, clearable: true)
                        .frame(width: 220)
                }
                status
                // The version is the update button: click it to check for a new version; once one has
                // downloaded it turns into "Restart to update".
                if case .ready(let version) = updater.state {
                    UpdateReadyButton(version: version) { updater.restartToUpdate() }
                        .padding(.trailing, 20)
                } else {
                    VersionButton(updater: updater)
                        .padding(.trailing, 20)
                }
            }
        }
        .frame(height: 64)
        .background(Theme.sidebar)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.raised).frame(height: 1)
        }
        .onAppear {
            // Lets you drag the window by the bar's empty space, like a normal title bar.
            NSApp.windows.forEach { $0.isMovableByWindowBackground = true }
        }
    }

    private func go(_ target: Route) {
        onNavigate(target)
    }

    /// "Updated 1:15 PM" is itself the refresh button. It shows when the channels and guide were last
    /// downloaded (scores update on their own every minute), and a spinner only while that download runs.
    @ViewBuilder
    private var status: some View {
        if model.downloadingChannels {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Downloading channels…")
            }
            .font(.system(size: 12))
            .foregroundStyle(Theme.muted)
        } else if let note = model.guideStatus, !model.guideDownloading {
            Label(tr(note), systemImage: "tablecells")
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
        }
    }
}

/// "v1.39 ⟳": checks for a newer Courtside.
struct VersionButton: View {
    @ObservedObject var updater: AppUpdater
    @State private var hovering = false

    private var symbol: String {
        switch updater.state {
        case .checking, .downloading: return "hourglass"
        default: return "arrow.clockwise"
        }
    }

    var body: some View {
        Button {
            Task { await updater.check(userInitiated: true) }
        } label: {
            HStack(spacing: 6) {
                Text("v\(updater.currentVersion)")
                    .font(.system(size: 12, weight: .semibold))
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(hovering ? Theme.text : Theme.muted)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Capsule().fill(hovering ? Theme.raised : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help({
            if case .downloading(let v) = updater.state { return "Downloading version \(v)…" }
            if case .failed(let m) = updater.state { return m }
            return "Check for a new version"
        }())
    }
}

/// "1/2": streams in use on the IPTV account right now, out of how many it allows. Orange at the limit.
struct ConnectionsPill: View {
    let account: AccountInfo?

    var body: some View {
        if let max = account?.maxConnections, max > 0 {
            let active = account?.activeConnections ?? 0
            let full = active >= max
            HStack(spacing: 6) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 11, weight: .semibold))
                Text("\(active)/\(max)")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
            }
            .foregroundStyle(full ? Theme.onAccent : Theme.muted)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(Capsule().fill(full ? Theme.accent : Theme.raised))
            .help(tr(full ? "All \(max) connections on your account are in use"
                       : "\(active) of \(max) connections on your account in use"))
        }
    }
}

/// Shows when a new version has downloaded; clicking it restarts into the new version.
struct UpdateReadyButton: View {
    let version: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                Text("Restart to update")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(Capsule().fill(Theme.accent))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Version \(version) is ready")
    }
}

struct UpdatedButton: View {
    let date: Date
    let action: () -> Void
    @State private var hovering = false

    private var text: String {
        Calendar.current.isDateInToday(date)
            ? "Updated \(date.formatted(date: .omitted, time: .shortened))"
            : "Updated \(date.formatted(.dateTime.month(.abbreviated).day().hour().minute()))"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .semibold))
                Text(tr(text))
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(hovering ? Theme.text : Theme.muted)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Capsule().fill(hovering ? Theme.raised : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Download channels, guide and scores now")
    }
}

struct TopTab: View {
    let title: String
    let symbol: String?
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(selected ? Theme.accent : Theme.soft)
                }
                Text(tr(title))
                    .font(.system(size: 17, weight: selected ? .bold : .medium))
                    .foregroundStyle(selected ? Theme.text : Theme.soft)
            }
            .padding(.horizontal, 22)
            .frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 12)
                .fill(selected ? Theme.selectedFill : AnyShapeStyle(hovering ? Theme.card : Color.clear)))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

extension Notification.Name {
    /// Open a game's screen (object: the game's id), e.g. from the player strip.
    static let openGame = Notification.Name("openGame")
}

/// "Refreshing EPG…" while the channels or guide download (2.4: no percentage or bar; the download comes in a burst
/// and most of the wait is reading the file afterwards, so the bar sat at 100%).
struct EPGProgress: View {
    @Environment(AppModel.self) var model

    var body: some View {
        GuideLoadWatcher(load: model.guideLoad) {
            Text(tr(model.refreshState?.label ?? "Refreshing EPG…"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, 12)
        }
    }
}

/// "EPG ⟳": click to download the channels and guide again now. 3.28: no time (Settings › Updates has it).
struct EPGRefreshButton: View {
    let date: Date
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text("EPG")
                    .font(.system(size: 12, weight: .medium))
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(hovering ? Theme.text : Theme.muted)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Capsule().fill(hovering ? Theme.raised : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Download channels and the guide again now")
    }
}
