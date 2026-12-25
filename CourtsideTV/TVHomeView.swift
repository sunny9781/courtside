import SwiftUI

/// Home, laid out like the Mac: Live Now and the sports down the left (leagues open under the sport you're on),
/// games on the right. Moving onto a sport shows its games; clicking a game opens its streams.
struct TVHomeView: View {
    @Environment(AppModel.self) var model
    @EnvironmentObject var nav: TVNav

    var body: some View {
        NavigationStack(path: $nav.homePath) {
            // The games line up with the text beside the player's video (the games pane pads itself by 24).
            // The left column stays lined up with the player above it (it no longer shrinks), so moving across is smooth.
            // 3.77: sidebar FocusState lives inside TVSportList so swiping down sports never redraws TVHomeView or TVGamesPane.
            HStack(alignment: .top, spacing: TVLayout.playerGap - 24) {
                TVSportList()
                    .frame(width: TVLayout.sidebar, alignment: .leading)
                    .focusSection()
                    // On top of the player in the bottom-left corner (or just the bar in 3.71 backdrop mode).
                    .padding(.bottom, model.pinned != nil && !model.backdropSession ? TVLayout.playerWidth * 9 / 16 + TVLayout.margin : TVLayout.margin)
                    .zIndex(0)
                TVGamesPane()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .focusSection()
                    .zIndex(1)
            }
            // Starts right beside the rail, in line with the now-playing bar and the player under it.
            .padding(.trailing, TVLayout.margin)
            // 3.121: level with Live TV and Settings (their columns pad their tops by 20 under the shell's margin).
            .padding(.top, TVLayout.margin)
            // The navigation container adds wide side margins of its own; use the full width instead.
            // 3.120: the stack's hidden bar still left a gap at the top; Live TV and Settings have none.
            .ignoresSafeArea(.container, edges: [.horizontal, .top])
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { gameID in
                TVGameView(gameID: gameID)
                    // 3.121: without this the time bar sat above the page's top edge and its times were cut off.
                    .padding(.top, TVLayout.margin)
                    .toolbar(.hidden, for: .navigationBar)
                    .ignoresSafeArea(.container, edges: [.horizontal, .top])
            }
        }
    }
}

// MARK: Left column

struct TVSportList: View {
    @Environment(AppModel.self) var model
    @EnvironmentObject var nav: TVNav
    @AppStorage(Prefs.sportOrder) private var sportOrder = ""
    @AppStorage(Prefs.hiddenSports) private var hiddenSports = ""
    @AppStorage(Prefs.favoriteSports) private var favoriteSports = ""
    @FocusState private var focused: TVNav.HomeSelection?
    /// A selection waiting for you to stop on that row.
    @State private var pendingSelection: Task<Void, Never>?
    /// The sport Home picked by itself (not you), and when Home opened.
    @State private var autoSport: Sport?
    @State private var openedAt = Date()
    @State private var waitingSelection: TVNav.HomeSelection?
    /// Just icons and counts (while you're on the games), to leave more room for them.
    var compact = false
    /// Clicking a sport with several leagues: open its leagues beside it (2.39: no longer on moving, since an
    /// invisible strip that opened them was picked up by pressing up on the top sport).
    var openLeagues: (() -> Void)? = nil

    /// The row to land on when coming down from the tabs or back from the games: the selected sport (or Live Now).
    private var sidebarTarget: TVNav.HomeSelection {
        let first: TVNav.HomeSelection = sports.first.map { .sport($0) } ?? .liveNow
        switch nav.homeSelection {
        case .liveNow: return model.liveGameCount > 0 ? .liveNow : first
        case .sport(let s): return .sport(s)
        case .league(let id): return League.all.first { $0.id == id }.map { .sport($0.sport) } ?? first
        case .allLeagues(let s), .finished(let s): return .sport(s)
        }
    }

    private var sports: [Sport] {
        _ = (sportOrder, hiddenSports, favoriteSports)
        return orderedSports(model: model)
    }

    /// The sport highlighted on the left: the one selected, or the one a selected league belongs to.
    private var openSport: Sport? {
        nav.homeSelection.sport
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 6) {
                // 3.69/3.79: Live Now at the top (Today only, shown when non-empty), then the sports.
                let liveCount = model.liveGameCount
                if liveCount > 0 {
                    row(.liveNow, symbol: "dot.radiowaves.left.and.right", name: "Live Now",
                        live: liveCount, total: liveCount, detail: "")
                    Rectangle().fill(Theme.raised).frame(height: 2).padding(.horizontal, 16).padding(.vertical, 8)
                }
                ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                    if index > 0 {
                        Rectangle().fill(Theme.raised).frame(height: 2).padding(.horizontal, 16).padding(.vertical, 8)
                    }
                    ForEach(group) { sport in
                        let games = model.games(for: sport)
                        let channelOnly = isChannelSport(sport, model: model)
                        row(.sport(sport), symbol: sport.symbol, name: sport.rawValue,
                            live: channelOnly ? 0 : games.filter { $0.state == .live }.count, total: games.count,
                            detail: games.isEmpty ? "No games" : (channelOnly ? "Channels"
                                : model.homeDay > 0 ? "\(games.count) games" : "\(games.count) today"),
                            favorite: favorites.contains(sport))
                            .opacity(games.isEmpty ? 0.5 : 1)
                            // Hold the select button: favourite or hide (switch off) the sport.
                            .contextMenu {
                                let fav = favorites.contains(sport)
                                Button(tr(fav ? "Remove from Favourites" : "Add to Favourites"),
                                       systemImage: fav ? "heart.slash" : "heart") {
                                    var set = favorites
                                    if fav { set.remove(sport) } else { set.insert(sport) }
                                    favoriteSports = Sport.allCases.filter { set.contains($0) }.map(\.rawValue).joined(separator: ",")
                                }
                                Button("Hide", systemImage: "eye.slash") {
                                    var set = Sport.hidden(hiddenSports)
                                    set.insert(sport)
                                    hiddenSports = Sport.allCases.filter { set.contains($0) }.map(\.rawValue).joined(separator: ",")
                                    if openSport == sport { nav.homeSelection = .liveNow }
                                    model.sportsChanged()
                                    model.notice = "\(sport.rawValue) is hidden. Settings › Sports brings it back."
                                }
                            }
                    }
                }
            }
            .padding(.vertical, 20)
        }
        // Use the full width: no Apple TV side insets on top of our own small margin.
        .ignoresSafeArea(.container, edges: .horizontal)
        .defaultFocus($focused, sidebarTarget, priority: .userInitiated)
        .onAppear { ensureValidSelection() }
        .onDisappear { pendingSelection?.cancel(); nav.sideFocused = false }
        .onChange(of: nav.homeSelection) { ensureValidSelection() }
        .onChange(of: model.homeDay) { ensureValidSelection() }
        .onChange(of: model.games.count) { ensureValidSelection(); followTopSport() }
        .onChange(of: sports.first) { ensureValidSelection(); followTopSport() }
        .onChange(of: nav.sideRequest) {
            guard nav.homePath.isEmpty else { return }
            focused = sidebarTarget
        }
        .onChange(of: nav.sportRequest) {
            if nav.homePath.isEmpty { focused = sidebarTarget }
        }
        // 3.48 (Sunny): opening the app lands on the top sport (its games beside it), not the rail. Tried for two
        // seconds while tvOS settles; a Top Shelf game or the player opening first wins.
        .task {
            guard nav.launchFocus else { return }
            nav.launchFocus = false
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, nav.tab == .home, nav.homePath.isEmpty, model.nowPlaying == nil else { return }
                if focused != nil { return }
                focused = sidebarTarget
            }
        }
        .onChange(of: focused) { old, new in
            nav.sideFocused = new != nil
            // Moving onto a row shows its games once you stop on it (a quarter second), so passing several sports
            // doesn't draw each one's games. Moving right into the games shows it straight away. Coming back to the
            // sport whose league you picked on the right keeps that league.
            pendingSelection?.cancel()
            guard let focused = new else {
                if let waitingSelection { nav.pickedSport = true; nav.homeSelection = waitingSelection }
                waitingSelection = nil
                return
            }
            // 3.70: On initial launch (old == nil), tvOS may place focus on whichever row loaded first before
            // scores arrived. Snap it back to the top sport instead of locking onto an empty sport.
            if old == nil && !nav.pickedSport && Date().timeIntervalSince(openedAt) < 10 && focused != nav.homeSelection {
                waitingSelection = nil
                self.focused = nav.homeSelection
                return
            }
            guard focused != nav.homeSelection else { waitingSelection = nil; return }
            if case .sport(let s) = focused, openSport == s { waitingSelection = nil; return }
            waitingSelection = focused
            pendingSelection = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                waitingSelection = nil
                nav.pickedSport = true
                nav.homeSelection = focused
            }
        }
    }

    private var favorites: Set<Sport> {
        Set(favoriteSports.split(separator: ",").compactMap { Sport(rawValue: String($0)) })
    }

    private var groups: [[Sport]] {
        let scored = sports.filter { s in model.games(for: s).contains { !$0.id.hasPrefix("guide-") } }
        let channels = sports.filter { !scored.contains($0) && isChannelSport($0, model: model) }
        let empty = sports.filter { !scored.contains($0) && !channels.contains($0) }
        return [scored, channels, empty].filter { !$0.isEmpty }
    }

    /// Opens on the top sport on launch, and falls back to it if Live Now / 4K empties or you switch to a future day.
    private func ensureValidSelection() {
        guard let first = sports.first else { return }
        let emptySpecial = nav.homeSelection == .liveNow && model.liveGameCount == 0
        if emptySpecial || (!nav.pickedSport && nav.homeSelection == .liveNow) {
            nav.homeSelection = .sport(first)
            autoSport = first
        }
    }

    /// While today's games are still coming in (the first 90 seconds), Home keeps moving to the top sport until you
    /// pick one yourself (2.21, 3.70, like Android), instead of staying on whichever sport loaded first.
    private func followTopSport() {
        guard !nav.pickedSport, Date().timeIntervalSince(openedAt) < 90,
              let first = sports.first, nav.homeSelection != .sport(first) else { return }
        // Focus on the sport list moves with it (3.48/3.70: the app opens with focus at the top sport).
        if focused != nil { focused = .sport(first) }
        nav.homeSelection = .sport(first)
        autoSport = first
    }

    private func row(_ selection: TVNav.HomeSelection, symbol: String, name: String, live: Int, total: Int, detail: String,
                     favorite: Bool = false) -> some View {
        Button {
            pendingSelection?.cancel()
            waitingSelection = nil
            nav.pickedSport = true
            nav.homeSelection = selection
            if case .sport(let sport) = selection, hasLeagueList(sport, model: model) {
                openLeagues?()
            }
        } label: {
            HStack(spacing: 18) {
                Image(systemName: symbol)
                    .font(.system(size: 29))
                    .frame(width: 40)
                if compact {
                    // Folded (the leagues are out): just the icon, with a dot when it has live games.
                    if live > 0 {
                        Circle().fill(Theme.accent).frame(width: 10, height: 10).padding(.leading, -18).offset(y: -14)
                    }
                } else {
                Text(tr(name))
                    .font(.system(size: 29, weight: .semibold))
                    .lineLimit(1)
                if favorite {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 23))
                        .foregroundStyle(Theme.accent)
                }
                Spacer(minLength: 8)
                if live > 0 {
                    TVBadge(text: "\(live)", fill: Theme.accent, color: Theme.onAccent)
                } else if total > 0 && detail != "Channels" {
                    // 3.124 (Sunny): one badge shape for counts: orange when live, grey otherwise (was "1 today" text).
                    TVBadge(text: "\(total)", fill: Color.white.opacity(0.1), color: Theme.soft)
                } else {
                    Text(tr(detail))
                        .font(.system(size: 23))
                        .opacity(0.8)
                        .fixedSize()
                }
                }
            }
        }
        .buttonStyle(TVRowButtonStyle(selected: isSelected(selection)))
        .focused($focused, equals: selection)
    }

    private func isSelected(_ selection: TVNav.HomeSelection) -> Bool {
        if case .sport(let s) = selection { return openSport == s }
        return nav.homeSelection == selection
    }
}

// MARK: Right side

struct TVGamesPane: View {
    @Environment(AppModel.self) var model
    @EnvironmentObject var nav: TVNav
    @AppStorage(Prefs.hiddenSports) private var hiddenSports = ""
    @AppStorage(Prefs.hiddenLeagues) private var hiddenLeagues = ""
    @AppStorage(Prefs.collapsedLeagues) private var collapsedLeagues = ""
    @AppStorage(Prefs.sportOrder) private var sportOrder = ""
    @AppStorage(Prefs.multiview) private var multiviewOn = true
    /// Width available for the cards, so they stretch to fill the row (like the Mac) instead of leaving a gap.
    @State private var paneWidth: CGFloat = 1300
    @AppStorage(Prefs.futureDays) private var futureDays = true
    /// The score card in focus. Only set from here, never read in `body`, so moving between cards redraws nothing.
    @FocusState private var focusedGame: String?
    /// The card whose game screen is open: coming back lands on it again, not on the first card.
    @State private var openedGame: String?

    struct PaneSection: Identifiable {
        let id: String
        let title: String
        let symbol: String?
        let league: League?
        let games: [Game]
    }

    /// Every league with games on this page: live ones on Live Now, all of the sport's otherwise.
    private var listed: [PaneSection] {
        _ = (hiddenSports, hiddenLeagues, sportOrder)
        guard let sport = nav.homeSelection.sport else {
            // Only games that are live right now, under a heading per league (NBA, NCAA, NFL...), in your sport order.
            return orderedSports(model: model).flatMap { model.leagues(for: $0) }.compactMap { league in
                let live = model.games(inLeague: league.id).filter { $0.state == .live }
                return live.isEmpty ? nil
                    : PaneSection(id: league.id, title: league.name, symbol: nil, league: league, games: sortedGames(live))
            }
        }
        // 2.62: every game under its own league, finished ones included (sortedGames).
        return model.leagues(for: sport).compactMap { league in
            let games = model.games(inLeague: league.id)
            return games.isEmpty ? nil
                : PaneSection(id: league.id, title: league.name, symbol: nil, league: league, games: sortedGames(games))
        }
    }

    /// 3.165 (Sunny): a sport whose games don't all fit on one screen gets league chips above them and shows one league
    /// at a time. Worked out from a card row (188), a heading (50) and the day tabs (72), not measured, so the page
    /// never draws twice and the chips don't come and go when a score changes.
    private func needsLeagueChips(_ listed: [PaneSection]) -> Bool {
        guard nav.homeSelection != .liveNow, listed.count > 1 else { return false }
        let height = listed.reduce(0) { sum, section in
            let count = perRow(section.games)
            return sum + 50 + (section.games.count + count - 1) / count * 188
        }
        return CGFloat(height) > 1080 - TVLayout.margin - 20 - (futureDays ? 72 : 0)
    }

    /// The league whose chip is on: the one picked, else the most popular one with games. nil = All.
    private func chosenLeague(_ listed: [PaneSection]) -> String? {
        switch nav.homeSelection {
        case .allLeagues: return nil
        case .league(let id) where listed.contains(where: { $0.id == id }): return id
        default: return listed.first?.id
        }
    }

    /// NFL RedZone (2.41): while any NFL game is live, a card at the top of Football / NFL that opens a game screen of
    /// its channels, grouped like any game's streams.
    private var redZone: Game? {
        let here: Bool
        switch nav.homeSelection {
        case .liveNow: here = true
        case .league(let id): here = League.all.first { $0.id == id }?.sport == .football
        case .sport(let s), .allLeagues(let s), .finished(let s): here = s == .football
        }
        guard model.homeDay == 0, here, model.games.contains(where: { $0.league.id == "nfl" && $0.state == .live }) else { return nil }
        return model.redZoneGame
    }

    var body: some View {
        // A sport with channels but no live scores (pickleball): its channels as an EPG list, not score cards.
        if let sport = nav.homeSelection.sport, isChannelSport(sport, model: model) {
            TVSportChannels(sport: sport)
        } else {
            cards
        }
    }

    /// Score cards, as many to a row as fit (each at least `TVScoreCard.minWidth`).
    private var columns: Int { max(1, Int((paneWidth - 24 + 20) / (TVScoreCard.minWidth + 20))) }

    /// A grid of score cards (3.84: wider 2-card rows only for cricket/fighting or long cricket-style scores; 3 per row for everything else).
    private func perRow(_ games: [Game]) -> Int {
        let wide = games.contains { g in
            g.league.sport == .cricket || g.league.sport == .fighting ||
                [g.away, g.home].contains { $0.hasLongScore }
        }
        return wide ? min(columns, 2) : columns
    }

    private func gameGrid(_ games: [Game]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 20, alignment: .top), count: perRow(games)),
                         alignment: .leading, spacing: 20) {
            ForEach(Array(games.enumerated()), id: \.element.id) { index, game in
                cardButton(game)
            }
        }
        // Room for the selected card, which is slightly bigger.
        .padding(.horizontal, 12)
    }

    /// 3.64/3.65 (Sunny): Today, then the next six days ("Thu 10th"…). Click to switch.
    private var dayTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(Array(model.dayTabs.enumerated()), id: \.offset) { i, name in
                    Button { model.showDay(i) } label: {
                        Text(tr(name)).font(.system(size: 25, weight: .semibold))
                    }
                    .buttonStyle(TVChipButtonStyle(selected: model.homeDay == i))
                }
                if model.homeDay > 0 && model.dayLoading {
                    Text("Loading…").font(.system(size: 23)).foregroundStyle(Theme.muted)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
            // 3.114: the chips' top lines up with the top of the first row on the left (the rail icons are centred again).
        }
        .scrollClipDisabled()
        .focusSection()
    }

    private func cardButton(_ game: Game) -> some View {
        let main = model.homeDay == 0 ? model.mainStreams(game.id) : []
        return Button {
            // A later day's game only says when it starts (its streams come on the day).
            if model.homeDay > 0 { model.notice = model.laterNotice(game) } else { open(game) }
        } label: {
            TVScoreCard(game: game, streamCount: main.count, has4K: main.contains(where: \.is4K), isLaterDay: model.homeDay > 0)
                .equatable()
        }
        .buttonStyle(TVCardButtonStyle(live: game.state == .live && nav.homeSelection != .liveNow))
        .focused($focusedGame, equals: game.id)
        // Hold select (2.30): this game's best stream beside the one playing.
        .contextMenu {
            if model.canAlert(game) {
                Button(tr(model.hasAlert(game.id) ? "Turn off start alert" : "Alert me when it starts"),
                       systemImage: model.hasAlert(game.id) ? "bell.slash" : "bell") { model.toggleAlert(game) }
            }
            if multiviewOn && model.pinned != nil && model.homeDay == 0 && !main.isEmpty {
                Button("Watch alongside", systemImage: "rectangle.split.2x1") {
                    TVMultiview.shared.watchAlongside(nil, game: game, model: model)
                }
            }
            // 3.34 (as Android 3.11): the league menu is gone, so a league is hidden from its score cards.
            if League.all.contains(where: { $0.id == game.league.id }) && game.id != Game.redZoneID {
                Button("Hide \(game.league.name)", systemImage: "eye.slash") { hide(game.league) }
            }
        }
    }

    private func open(_ game: Game) {
        openedGame = game.id
        nav.lockRail()
        nav.homePath.append(game.id)
    }

    /// The first game on the page, as it is after a chip or a hidden league changed it.
    private func focusFirstGame() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            let listed = self.listed
            let chosen = needsLeagueChips(listed) ? chosenLeague(listed) : nil
            focusedGame = firstGame(chosen == nil ? listed : listed.filter { $0.id == chosen }, heading: chosen == nil)
        }
    }

    /// Hides a league (Settings › Sports brings it back).
    private func hide(_ league: League) {
        if nav.homeSelection == .league(league.id) { nav.homeSelection = .sport(league.sport) }
        var set = League.hidden(hiddenLeagues)
        set.insert(league.id)
        hiddenLeagues = League.all.filter { set.contains($0.id) }.map(\.id).joined(separator: ",")
        model.sportsChanged()
        model.notice = "\(league.name) is hidden. Settings › Sports brings it back."
        // Its chip or card is gone: carry on from the first game left.
        focusFirstGame()
    }

    /// 3.165 (Sunny): leagues fold on Live Now only; a sport's own page always shows them.
    private func isFolded(_ section: PaneSection) -> Bool {
        nav.homeSelection == .liveNow && section.league != nil && League.hidden(collapsedLeagues).contains(section.id)
    }

    /// 3.143 (Sunny): OK on a league heading folds or unfolds its score cards (remembered per league).
    private func toggleFold(_ id: String) {
        var set = League.hidden(collapsedLeagues)
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        collapsedLeagues = set.sorted().joined(separator: ",")
    }

    /// 3.143: on Live Now the heading takes focus; OK folds the league, hold offers Hide. On a sport it's just a heading (3.165).
    @ViewBuilder
    private func focusableHeading(_ section: PaneSection) -> some View {
        if nav.homeSelection == .liveNow, let league = section.league {
            let folded = isFolded(section)
            Button { toggleFold(section.id) } label: { sectionHeading(section, folded: folded) }
                .buttonStyle(TVRowButtonStyle())
                .contextMenu {
                    Button(tr(folded ? "Show scores" : "Minimise scores"), systemImage: folded ? "chevron.down" : "chevron.up") { toggleFold(section.id) }
                    Button("Hide \(league.name)", systemImage: "eye.slash") { hide(league) }
                }
        } else {
            sectionHeading(section)
        }
    }

    /// 3.34 (as Android 3.11): a league's logo and name in the middle, with a faint line each side.
    private func sectionHeading(_ section: PaneSection, folded: Bool? = nil) -> some View {
        HStack(spacing: 16) {
            Rectangle().fill(Theme.border.opacity(0.7)).frame(height: 1)
            HStack(spacing: 12) {
                if let league = section.league { TVLeagueLogo(league: league, size: 30) }
                Text(tr(section.title.uppercased()))
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .fixedSize()
                if let folded {
                    if folded { Text("\(section.games.count)").font(.system(size: 21)).foregroundStyle(Theme.muted) }
                    Image(systemName: folded ? "chevron.down" : "chevron.up")
                        .font(.system(size: 21, weight: .semibold)).foregroundStyle(Theme.muted)
                }
            }
            Rectangle().fill(Theme.border.opacity(0.7)).frame(height: 1)
        }
        .frame(maxWidth: .infinity)
    }

    /// NFL RedZone (2.42): a slim bar across the whole row.
    private func redZoneBar(_ redZone: Game) -> some View {
        Button { open(redZone) } label: {
            TVRedZoneBar(game: redZone, streams: model.mainStreams(redZone.id).count)
        }
        .buttonStyle(TVCardButtonStyle(vertical: 12, live: nav.homeSelection != .liveNow, zoom: 1))
        .focused($focusedGame, equals: redZone.id)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    /// Where Right from the sports list and Down from the chips land: the first card on the page.
    private func firstGame(_ sections: [PaneSection], heading: Bool) -> String? {
        if let redZone, sections.first?.id == "nfl" || (heading && !sections.contains(where: { $0.id == "nfl" })) { return redZone.id }
        return sections.first { !isFolded($0) }?.games.first?.id
    }

    /// Score cards under a heading per league (like the Mac and iPhone), running to the bottom of the screen under
    /// the now-playing bar.
    private var cards: some View {
        // Worked out once per redraw.
        let listed = self.listed
        let chips = needsLeagueChips(listed)
        let chosen = chips ? chosenLeague(listed) : nil
        let sections = chosen == nil ? listed : listed.filter { $0.id == chosen }
        let landing = openedGame ?? firstGame(sections, heading: chosen == nil)
        return ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 6) {
                // 3.64 (Sunny): Today and the next six days, above the scores (3.78/3.79: hidden on Live Now).
                // 3.165 (Sunny): a switch in Settings › Sports.
                if nav.homeSelection != .liveNow && futureDays { dayTabs }
                if chips, let sport = nav.homeSelection.sport {
                    TVLeagueChips(sport: sport, leagues: listed, chosen: chosen, hide: hide,
                                  onGame: { focusedGame != nil }, focusFirst: focusFirstGame)
                }
                games(sections, heading: chosen == nil)
                    .focusSection()
                    .defaultFocus($focusedGame, landing, priority: .userInitiated)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { paneWidth = $0 }
            .padding(.vertical, 20)
        }
        // 3.165: Right from the sports list lands on the games, not on the day tabs or chips above them.
        .defaultFocus($focusedGame, landing, priority: .userInitiated)
        .onChange(of: nav.homePath) {
            guard nav.homePath.isEmpty, openedGame != nil else { return }
            // Back from a game: its card has focus again by now, so the next visit starts at the first card.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                if nav.homePath.isEmpty { openedGame = nil }
            }
        }
        // Runs to the bottom of the screen, under the now-playing bar (the last row can scroll clear of it).
        .contentMargins(.bottom, model.pinned != nil ? TVLayout.barHeight + TVLayout.margin : TVLayout.margin, for: .scrollContent)
        .ignoresSafeArea(.container, edges: [.horizontal, .bottom])
    }

    /// The score cards, each league under its heading. No heading when the league's chip already names it.
    private func games(_ sections: [PaneSection], heading: Bool) -> some View {
        LazyVStack(alignment: .leading, spacing: 6) {
            // 3.150 (Sunny): RedZone sits at the top of the NFL league's cards; only when NFL isn't listed does it go on top.
            let nflListed = sections.contains { $0.id == "nfl" }
            // With chips, RedZone belongs to NFL's (or All's), not to another league's page.
            let redZone = heading || nflListed ? self.redZone : nil
            if let redZone, !nflListed { redZoneBar(redZone) }

            if sections.isEmpty {
                Text(tr(emptyMessage))
                    .font(.system(size: 29))
                    .foregroundStyle(Theme.muted)
                    .padding(22)
            }

            // 3.114: with no day tabs or bar above, the first heading starts level with the first row on the left.
            let firstStartsPage = redZone == nil && (nav.homeSelection == .liveNow || !futureDays)
            ForEach(sections) { section in
                // Shown even when the sport has only one league on screen (Sunny 2026-12-07).
                if heading {
                    focusableHeading(section)
                        .padding(.horizontal, 22)
                        .padding(.top, firstStartsPage && section.id == sections.first?.id ? 0 : 16)
                        .padding(.bottom, 4)
                }
                if let redZone, section.id == "nfl" { redZoneBar(redZone) }
                if !isFolded(section) { gameGrid(section.games) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyMessage: String {
        if model.homeDay > 0 { return model.dayLoading ? "Loading…" : "No games on \(model.dayTabs[model.homeDay])." }
        if let error = model.errorMessage { return error }
        if model.isLoading && model.games.isEmpty { return "Loading today's games…" }
        return "No games today."
    }
}

/// 3.165 (Sunny): the sport's leagues with games that day, most popular first, then All. Stopping on one shows its games.
/// Its own view, so moving across the chips doesn't redraw the score cards.
struct TVLeagueChips: View {
    @EnvironmentObject var nav: TVNav
    let sport: Sport
    let leagues: [TVGamesPane.PaneSection]
    /// The league whose chip is on; nil = All.
    let chosen: String?
    let hide: (League) -> Void
    /// Focus is on a score card.
    let onGame: () -> Bool
    let focusFirst: () -> Void
    @FocusState private var focused: String?
    @State private var pending: Task<Void, Never>?
    /// The chip you're on, not shown yet.
    @State private var waiting: String?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(leagues) { section in
                    chip(section.id, name: section.title, league: section.league, games: section.games)
                        // Hold select: hide the league (Settings › Sports brings it back).
                        .contextMenu {
                            if let league = section.league {
                                Button("Hide \(league.name)", systemImage: "eye.slash") { stop(); hide(league) }
                            }
                        }
                }
                chip("all", name: "All", league: nil, games: leagues.flatMap(\.games))
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 8)
        }
        .scrollClipDisabled()
        .focusSection()
        // Coming from the games or the day tabs lands on the chip that's on, not the nearest one.
        .defaultFocus($focused, chosen ?? "all", priority: .userInitiated)
        .onDisappear { stop() }
        .onChange(of: focused) { _, new in
            pending?.cancel()
            guard let new else {
                // Left before the chip's games showed: show them now, and if you went down, start at the first one.
                guard let id = waiting else { return }
                let down = onGame()
                waiting = nil
                show(id)
                if down { focusFirst() }
                return
            }
            guard new != (chosen ?? "all") else { waiting = nil; return }
            // A quarter second on a chip shows its games, so passing several doesn't draw each one's (as in the sports list).
            waiting = new
            pending = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                waiting = nil
                show(new)
            }
        }
    }

    private func stop() {
        pending?.cancel()
        waiting = nil
    }

    private func show(_ id: String) {
        nav.pickedSport = true
        let selection: TVNav.HomeSelection = id == "all" ? .allLeagues(sport) : .league(id)
        if nav.homeSelection != selection { nav.homeSelection = selection }
    }

    private func chip(_ id: String, name: String, league: League?, games: [Game]) -> some View {
        let live = games.filter { $0.state == .live }.count
        return Button { stop(); show(id) } label: {
            HStack(spacing: 12) {
                if let league { TVLeagueLogo(league: league, size: 30) }
                Text(tr(name)).font(.system(size: 25, weight: .semibold)).lineLimit(1).fixedSize()
                // Orange: live now. Grey: games that day.
                TVBadge(text: "\(live > 0 ? live : games.count)", fill: live > 0 ? Theme.accent : Color.gray.opacity(0.35),
                        color: live > 0 ? Theme.onAccent : (focused == id ? Theme.bg : Theme.soft))
            }
        }
        .buttonStyle(TVChipButtonStyle(selected: id == (chosen ?? "all")))
        .focused($focused, equals: id)
    }
}

/// A game as an EPG row, all on one line: when (or LIVE and the clock), the teams with their scores, and how many
/// streams it has. Upcoming games are grey and finished ones a little dimmer, so live games stand out in white.
struct TVGameRow: View {
    @Environment(AppModel.self) var model
    @Environment(\.isFocused) private var focused
    let game: Game
    var showLeague = false
    static let statusWidth: CGFloat = 250   // 3.124: a little wider for the TV type scale

    static let teamWidth: CGFloat = 350
    /// Room for three digits (basketball scores over 99) at the score's size.
    static let scoreWidth: CGFloat = 78   // 3.124: three digits at 29 pt

    var body: some View {
        let main = model.mainStreams(game.id)
        let text: Color = focused ? Theme.bg
            : (game.state == .upcoming ? Theme.muted : game.nameColor)
        HStack(spacing: 0) {
            // Upcoming: just the start time (the row is already grey).
            let status = game.state == .upcoming ? game.startText : game.headerText
            Text(tr(showLeague ? "\(status) · \(game.league.name)" : status))
                .font(.system(size: 23, weight: .bold))
                .foregroundStyle(focused ? Theme.bg : (game.state == .live ? Theme.accent : Theme.muted))
                .lineLimit(1)
                .frame(width: Self.statusWidth, alignment: .leading)
            HStack(spacing: 14) {
                if game.isEvent && !game.hasSides {
                    Text(tr(game.eventTitle)).font(.system(size: 29, weight: .semibold)).foregroundStyle(text).lineLimit(1)
                    if !game.eventDetail.isEmpty {
                        Text(tr(game.eventDetail)).font(.system(size: 23)).foregroundStyle(text.opacity(0.75)).lineLimit(1)
                    }
                } else {
                    // Lined up around the "@" on every row: name, score, logo | @ | logo, score, name, so each score
                    // sits between its team's name and logo.
                    HStack(spacing: 12) {
                        Text(tr(name(game.away))).font(.system(size: 29, weight: .semibold)).foregroundStyle(sideText(game.away, text)).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        score(game.away, alignment: .trailing)
                        TVTeamLogo(team: game.away, size: 30).grayscale(game.greyed(game.away) ? 1 : 0).opacity(game.greyed(game.away) ? 0.6 : 1)
                    }
                    .frame(width: Self.teamWidth)
                    Text("@").font(.system(size: 23)).foregroundStyle(text.opacity(0.8))
                    HStack(spacing: 12) {
                        TVTeamLogo(team: game.home, size: 30).grayscale(game.greyed(game.home) ? 1 : 0).opacity(game.greyed(game.home) ? 0.6 : 1)
                        score(game.home, alignment: .leading)
                        Text(tr(name(game.home))).font(.system(size: 29, weight: .semibold)).foregroundStyle(sideText(game.home, text)).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(width: Self.teamWidth)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // 4K tag and the number of streams (back in 1.87).
            HStack(spacing: 8) {
                if main.contains(where: \.is4K) { TVBadge(text: "4K", fill: game.state == .finished ? Theme.raised : Theme.accent,
                                                           color: game.state == .finished ? Theme.muted : Theme.onAccent) }
                Text(tr(main.isEmpty ? "No feeds" : "\(main.count)"))
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(main.isEmpty && !focused ? Theme.losing : text)
                if !main.isEmpty { Image(systemName: "play.tv").font(.system(size: 23)).foregroundStyle(text) }
            }
        }
    }

    private func name(_ team: Team) -> String { team.shortName.isEmpty ? team.name : team.shortName }

    /// 3.124: a finished game's winner keeps a white name; everything else on it is grey.
    private func sideText(_ team: Team, _ text: Color) -> Color {
        focused || game.state != .finished ? text : game.nameColor(team)
    }

    private func score(_ team: Team, alignment: Alignment) -> some View {
        Text(tr(game.state != .upcoming ? team.score : ""))
            .font(.system(size: 29, weight: .bold).monospacedDigit())
            .foregroundStyle(focused ? Theme.bg : game.scoreColor(team))
            .lineLimit(1)
            .frame(width: Self.scoreWidth, alignment: alignment)
    }
}

/// Every channel showing a channel sport (its own channels and today's shows), like the EPG. Click to play in the
/// player, again for full screen.
struct TVSportChannels: View {
    @Environment(AppModel.self) var model
    let sport: Sport
    @FocusState private var focused: Int?

    private var channels: [Channel] {
        var seen = Set<Int>()
        let all = channelSportGames(sport, model: model).flatMap { model.matches[$0.id] ?? [] }.map(\.channel)
            .filter { seen.insert($0.id).inserted }
        let name = sport.rawValue.lowercased()
        return all.sorted { a, b in
            let ao = a.name.lowercased().contains(name), bo = b.name.lowercased().contains(name)
            return ao != bo ? ao : a.name < b.name
        }
    }

    var body: some View {
        // Under a heading per category they come from (like the game screen), names on one line.
        let all = channels
        var order: [String] = []
        let groups = Dictionary(grouping: all) { (c: Channel) -> String in
            let name = c.categoryName.isEmpty ? "Other" : c.categoryName
            if !order.contains(name) { order.append(name) }
            return name
        }
        let list = order.flatMap { groups[$0] ?? [] }
        let playing = model.pinned?.channel.id
        let nameWidth = TVLayout.nameWidth(all)
        return ScrollView(.vertical) {
            LazyVStack(spacing: 6) {
                ForEach(order, id: \.self) { category in
                    Text(tr(category.uppercased()))
                        .font(.system(size: 23, weight: .bold))
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 22)
                        .padding(.top, 14)
                    ForEach(groups[category] ?? []) { channel in
                        Button {
                            model.pick(channel, lineup: list)
                        } label: {
                            TVChannelRow(channel: channel, playing: channel.id == playing, nameWidth: nameWidth, showNext: false)
                        }
                        .buttonStyle(TVRowButtonStyle())
                        .focused($focused, equals: channel.id)
                    }
                }
            }
            .padding(.vertical, 20)
        }
        .defaultFocus($focused, playing ?? list.first?.id)
        // Runs to the bottom of the screen, under the now-playing bar (the last row can scroll clear of it).
        .contentMargins(.bottom, model.pinned != nil ? TVLayout.barHeight + TVLayout.margin : TVLayout.margin, for: .scrollContent)
    }
}

/// The first game on Home's right-hand side, where pressing down from the tabs lands.
struct TVFirstGameKey: PreferenceKey {
    static let defaultValue: String? = nil
    static func reduce(value: inout String?, nextValue: () -> String?) { value = value ?? nextValue() }
}

/// A game as a score card: when (or the live clock), its 4K tag and number of streams, then each team with its logo
/// and score. Upcoming games are dimmer, so live games stand out.
/// 3.87: Equatable & no @EnvironmentObject so score cards skip redraws on unrelated AppModel updates and don't
/// recompute mainStreams() on every focus move.
struct TVScoreCard: View, Equatable {
    @Environment(\.isFocused) private var focused
    let game: Game
    let streamCount: Int
    let has4K: Bool
    let isLaterDay: Bool
    static let minWidth: CGFloat = 400

    static func == (a: Self, b: Self) -> Bool {
        a.game == b.game && a.streamCount == b.streamCount && a.has4K == b.has4K && a.isLaterDay == b.isLaterDay
    }

    var body: some View {
        let text: Color = game.nameColor   // finished: grey (2.82)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(tr(game.state == .upcoming ? game.startText : game.headerText))
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(game.state == .live ? Theme.accent : Theme.muted)
                    .lineLimit(1)
                Spacer(minLength: 6)
                // 3.124: a finished game's card is greyscale (Sunny), so its 4K tag is grey too.
                if has4K { TVBadge(text: "4K", fill: game.state == .finished ? Theme.raised : Theme.accent,
                                   color: game.state == .finished ? Theme.muted : Theme.onAccent) }
                // A later day (3.64): no streams yet, so no count. 3.124: "No feeds" in grey, not a red "None".
                if !isLaterDay {
                    Text(tr(streamCount == 0 ? "No feeds" : "\(streamCount)"))
                        .font(.system(size: 23, weight: .semibold))
                        .foregroundStyle(streamCount == 0 ? Theme.losing : Theme.muted)
                }
                if !isLaterDay && streamCount > 0 {
                    Image(systemName: "play.tv").font(.system(size: 23)).foregroundStyle(Theme.muted)
                }
            }
            if game.isEvent && !game.hasSides {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr(game.eventTitle)).font(.system(size: 29, weight: .semibold)).foregroundStyle(text).lineLimit(2)
                    if !game.eventDetail.isEmpty {
                        Text(tr(game.eventDetail)).font(.system(size: 23)).foregroundStyle(text.opacity(0.75)).lineLimit(1)
                    }
                }
                .frame(minHeight: 96, alignment: .topLeading)
            } else {
                teamLine(game.away, text: text)
                teamLine(game.home, text: text)
            }
        }
        .opacity(game.state == .upcoming && !focused ? 0.7 : 1)
    }

    private func teamLine(_ team: Team, text: Color) -> some View {
        let longScore = game.state != .upcoming && team.hasLongScore
        let grey = game.greyed(team)
        return HStack(spacing: 14) {
            TVTeamLogo(team: team, size: 40)
                .grayscale(grey ? 1 : 0).opacity(grey ? 0.6 : 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr(team.shortName.isEmpty ? team.name : team.shortName))
                    .font(.system(size: 29, weight: .semibold))
                    .foregroundStyle(game.state == .finished ? game.nameColor(team) : text)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if longScore {
                    Text(tr(team.score))
                        .font(.system(size: 23, weight: .bold).monospacedDigit())
                        .foregroundStyle(game.scoreColor(team))
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            if game.state != .upcoming && !longScore {
                Text(tr(team.score))
                    .font(.system(size: 34, weight: .bold).monospacedDigit())
                    .foregroundStyle(game.scoreColor(team))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .frame(minHeight: 42)
    }
}

/// NFL RedZone on Home (2.42): one line across the row: LIVE, the name, how many channels.
struct TVRedZoneBar: View {
    let game: Game
    let streams: Int

    var body: some View {
        HStack(spacing: 18) {
            Text("LIVE").font(.system(size: 23, weight: .bold)).foregroundStyle(Theme.accent)
            Text(tr(game.title)).font(.system(size: 29, weight: .bold)).foregroundStyle(Theme.text)
                .lineLimit(1)
            Spacer(minLength: 12)
            Text(tr(streams == 1 ? "1 channel" : "\(streams) channels")).font(.system(size: 25))
                .foregroundStyle(Theme.muted)
            Image(systemName: "chevron.right").font(.system(size: 25, weight: .semibold))
                .foregroundStyle(Theme.muted)
        }
    }
}

/// A score card. 3.165 (Sunny): selected, it's a lighter purple (not white), slightly bigger, with a thicker outline and a
/// glow, so every colour on it still shows. A live game's outline is orange, selected or not
/// (3.166, Sunny: not on Live Now, where every game is live); otherwise it's white
/// and only there when selected.
struct TVCardButtonStyle: ButtonStyle {
    var vertical: CGFloat = 16
    var live = false
    var zoom: CGFloat = 1.03

    func makeBody(configuration: Configuration) -> some View {
        Card(configuration: configuration, vertical: vertical, live: live, zoom: zoom)
    }

    private struct Card: View {
        let configuration: ButtonStyleConfiguration
        let vertical: CGFloat
        let live: Bool
        let zoom: CGFloat
        @Environment(\.isFocused) private var focused
        @Environment(\.backdropActive) private var backdrop   // 3.96: redraw when the transparent player turns on/off

        var body: some View {
            let _ = backdrop
            configuration.label
                .padding(.horizontal, 20)
                .padding(.vertical, vertical)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 20).fill(focused ? Theme.cardFocused : Theme.card)
                    .shadow(color: focused ? (live ? Theme.accent : Theme.text).opacity(0.5) : .clear, radius: 14))
                .overlay {
                    if live || focused {
                        RoundedRectangle(cornerRadius: 20).strokeBorder(live ? Theme.accent : Theme.text, lineWidth: focused ? 5 : 3)
                    }
                }
                .scaleEffect(configuration.isPressed ? 0.98 : (focused ? zoom : 1))
        }
    }
}

/// A sport gets the league list beside it when it has several leagues; not channel sports.
@MainActor func hasLeagueList(_ sport: Sport, model: AppModel) -> Bool {
    !isChannelSport(sport, model: model) && model.leagues(for: sport).count > 1
}
