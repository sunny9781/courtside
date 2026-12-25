import SwiftUI
import UIKit

@main
struct CourtsideiOSApp: App {
    @UIApplicationDelegateAdaptor(IOSAppDelegate.self) private var appDelegate
    @State private var model = AppModel()
    @StateObject private var nav = IOSNav()

    init() {
        Prefs.register()
    }

    var body: some Scene {
        WindowGroup {
            IOSRootView()
                .pinQuestion()
                .catchupSheet()
                .environment(model)
                .environmentObject(nav)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}

enum IOSTab: Hashable {
    case home, epg, movies, shows, settings
}

/// Where you are in each tab, kept while you switch tabs.
@MainActor
final class IOSNav: ObservableObject {
    enum HomeSelection: Hashable {
        case liveNow
        case sport(Sport)
        case league(String)
        /// A sport's finished games (2.45): their own chip after the leagues, out of the other lists.
        case finished(Sport)
    }

    @Published var tab: IOSTab = .home
    @Published var homeSelection: HomeSelection = .liveNow
    @Published var homePath: [String] = []
    /// 3.69: true once the user explicitly picks Live Now, 4K, or a sport.
    var pickedSport = false

    init() {
        switch DemoData.screen {
        case "sport", "busy": homeSelection = .sport(.basketball)
        case "game": homeSelection = .sport(.basketball); homePath = ["g1"]
        case "epg": tab = .epg
        case "settings": tab = .settings
        default: break
        }
    }

    /// The sport a selection belongs to (a league's sport, for league filters).
    var selectedSport: Sport? {
        switch homeSelection {
        case .liveNow: return nil
        case .sport(let s): return s
        case .league(let id): return League.all.first { $0.id == id }?.sport
        case .finished(let s): return s
        }
    }
}

struct IOSRootView: View {
    @Environment(AppModel.self) var model

    var body: some View {
        ZStack {
            PageBackground()
            if model.credentials == nil {
                IOSLoginView()
            } else {
                IOSShell()
            }
        }
    }
}

struct IOSShell: View {
    @Environment(AppModel.self) var model
    @EnvironmentObject var nav: IOSNav
    @ObservedObject private var playback = IOSPlayback.shared
    @ObservedObject private var multiview = Multiview.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ObservedObject private var vod = VodStore.shared
    @ObservedObject private var vodPlayer = VodPlayerController.shared
    @AppStorage(Prefs.vodTab) private var vodTab = true

    var body: some View {
        VStack(spacing: 0) {
            // The pinned player: only while something is playing, in the same spot on every tab. On iPhone it's
            // above the tabs; on iPad it sits inside each tab's content (see pinnedPlayerSlot), so it doesn't push
            // the sidebar down.
            if sizeClass != .regular, let item = model.pinned, model.nowPlaying == nil, !multiview.active {
                IOSPinnedPlayer(item: item)   // no score: the broadcast already shows it
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            tabs
                // Multiview (2.97): two streams one under the other, over the whole app. The player at the top is
                // hidden meanwhile (the video can only be in one place).
                .fullScreenCover(isPresented: Binding(
                    get: { multiview.active },
                    set: { if !$0 { multiview.leave(model: model) } }
                )) {
                    IOSMultiviewView()
                        .environment(model)
                }
        }
        .background(PageBackground())
        // Clutch Alert (3.64): a small banner at the top while the mini player plays (full screen has its own).
        .overlay(alignment: .top) {
            if model.nowPlaying == nil && !multiview.active && vod.playing == nil {
                ClutchBanner().padding(.top, 6).padding(.horizontal, 12)
            }
        }
        .animation(.easeOut(duration: 0.25), value: model.pinned == nil)
        .task { await model.refresh() }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                if scenePhase == .active { model.checkAlerts() }
            }
        }
        .onChange(of: scenePhase) {
            switch scenePhase {
            case .active:
                Task { await model.cameBack() }
                // Back in the app after closing Picture in Picture: carry on in the player at the top
                // (3.67: never open a duplicate local stream while Chromecast is already playing it).
                if let item = model.pinned, model.nowPlaying == nil, !playback.isActive, !CastManager.shared.isCasting {
                    let buffer = UserDefaults.standard.object(forKey: Prefs.bufferMs) as? Int ?? 2000
                    playback.play(item.channel, model: model, bufferMs: buffer)
                }
            case .background:
                // 3.35: a film pauses and keeps your place.
                vodPlayer.pauseAndSave()
                // Multiview closes its second stream; the first carries on as the normal one (Picture in Picture).
                multiview.end(model: model)
                // Leaving the app stops the sound unless it went into Picture in Picture (which starts on its own
                // as you swipe up). Checked a moment later so Picture in Picture has time to start.
                let app = UIApplication.shared
                let time = app.beginBackgroundTask()   // so iOS doesn't freeze the app before the stream is closed
                Task {
                    defer { app.endBackgroundTask(time) }
                    try? await Task.sleep(for: .seconds(1.5))
                    if scenePhase == .background, !playback.av.pipActive, !playback.av.pipStarting, !CastManager.shared.isCasting { stopEverything() }
                }
            default:
                break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            // The phone locked: no sound while locked, not even from Picture in Picture (Chromecast keeps playing).
            if !CastManager.shared.isCasting { stopEverything() }
        }
        .fullScreenCover(isPresented: Binding(
            get: { model.nowPlaying != nil },
            set: { if !$0 { model.closePlayer() } }
        )) {
            if let item = model.nowPlaying {
                IOSPlayerView(item: item)
                    // Clutch Alert (3.64): Watch switches this full screen to that game.
                    .overlay(alignment: .top) { ClutchBanner().padding(.top, 10).padding(.horizontal, 12) }
                    .environment(model)
            }
        }
        // 3.35: films and episodes play in their own player, over everything.
        .fullScreenCover(isPresented: Binding(
            get: { vod.playing != nil },
            set: { if !$0 { vodPlayer.close() } }
        )) {
            IOSVodPlayerView()
        }
        .onChange(of: vod.playing?.id) {
            if let p = vod.playing, vodPlayer.play?.id != p.id, vodPlayer.play?.key != p.key { vodPlayer.open(p) }
        }
        // 3.121: Back from a stream you swapped to through a Clutch Alert opens that game's feed screen.
        .onReceive(NotificationCenter.default.publisher(for: .clutchBackToGame)) { note in
            guard let g = note.object as? Game else { return }
            nav.tab = .home
            nav.homeSelection = .league(g.league.id)
            nav.homePath = [g.id]
        }
        .onChange(of: showsVod) { if !showsVod && (nav.tab == .movies || nav.tab == .shows) { nav.tab = .home } }
        .onAppear {
            // Picture in Picture: "back to app" returns to the app with the stream still playing. Closing the floating
            // window stops the stream (so nothing plays in the background) but keeps your place: opening the app
            // again carries on in the player at the top.
            Multiview.shared.mainPlayer = IOSPlayback.shared
            // A film stops the live stream first (one connection), including this app's own player.
            model.onStopForFilm = { IOSPlayback.shared.stop() }
            playback.av.onRepeatedFreezing = { [weak model] in model?.skipFrozenStream() }
            playback.av.onPiPRestore = {}
            playback.av.onPiPClosed = {
                guard UIApplication.shared.applicationState != .active else { return }
                IOSPlayback.shared.stop()
            }
        }
        .overlay(alignment: .bottom) { IOSNotice().padding(.bottom, 70) }
    }

    /// Movies and TV Shows tabs: when the account has films or series and Settings › Movies & Shows says so.
    private var showsVod: Bool { vod.available && vodTab }

    private func stopEverything() {
        // 3.152: closing full screen hands its stream to the player at the top, so that goes last; before, locking the
        // phone in full screen opened the stream again there.
        model.nowPlaying = nil
        model.pinned = nil
        playback.stop()
    }

    private var tabs: some View {
        TabView(selection: $nav.tab) {
            IOSHomeView()
                .refreshStrip()
                .tabItem { Label("Sports", systemImage: "sportscourt.fill") }
                .tag(IOSTab.home)
            IOSEPGView()
                .refreshStrip()
                .pinnedPlayerSlot(.epg)
                .tabItem { Label("Live TV", systemImage: "list.bullet.rectangle") }
                .tag(IOSTab.epg)
            if showsVod && vod.hasMovies {
                IOSMoviesView(kind: .movie)
                    .pinnedPlayerSlot(.movies)
                    .tabItem { Label("Movies", systemImage: "film") }
                    .tag(IOSTab.movies)
            }
            if showsVod && vod.hasShows {
                IOSMoviesView(kind: .series)
                    .pinnedPlayerSlot(.shows)
                    .tabItem { Label("TV Shows", systemImage: "tv") }
                    .tag(IOSTab.shows)
            }
            IOSSettingsView()
                .refreshStrip()
                .pinnedPlayerSlot(.settings)
                .tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
                .tag(IOSTab.settings)
        }
    }
}

/// Channels or the guide refreshing (2.94): a bar along the bottom of the tab, just above the tab bar. Just the bar,
/// no "Refreshing EPG" text (3.19, Sunny: it sat over the chips).
private extension View {
    func refreshStrip() -> some View {
        overlay(alignment: .bottom) { RefreshStrip(showLabel: false) }
    }
}

/// iPad: the pinned player at the top of this tab's content, shown only on the tab you're on (one player at a time).
private struct PinnedPlayerSlot: ViewModifier {
    @Environment(AppModel.self) var model
    @EnvironmentObject var nav: IOSNav
    @ObservedObject private var multiview = Multiview.shared
    @Environment(\.horizontalSizeClass) private var sizeClass
    let tab: IOSTab

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            if sizeClass == .regular, nav.tab == tab, let item = model.pinned, model.nowPlaying == nil,
               !multiview.active {
                IOSPinnedPlayer(item: item)   // no score: the broadcast already shows it
                    .transition(.opacity)
            }
        }
    }
}

extension View {
    func pinnedPlayerSlot(_ tab: IOSTab) -> some View { modifier(PinnedPlayerSlot(tab: tab)) }
}

/// Starts Chromecast support once the app has finished launching, as Google's Cast toolkit expects.
final class IOSAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        MainActor.assumeIsolated { CastManager.setUp() }
        return true
    }
}

/// A short message along the bottom (3.3, Sunny: easier to see): dark text on the orange accent, with a shadow so it
/// stands out over cards and video. Goes after 4 seconds (a new message starts the 4 seconds again).
struct IOSNotice: View {
    @Environment(AppModel.self) var model

    var body: some View {
        if let message = model.notice {
            Label(tr(message), systemImage: "exclamationmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.onAccent)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(Capsule().fill(Theme.accent))
                .shadow(color: .black.opacity(0.6), radius: 12, y: 4)
                .padding(.horizontal, 16)
                .task(id: message) {
                    try? await Task.sleep(for: .seconds(4))
                    guard !Task.isCancelled, model.notice == message else { return }
                    model.notice = nil
                }
        }
    }
}
