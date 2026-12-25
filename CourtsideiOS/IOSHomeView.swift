import SwiftUI

/// Home. iPhone: sport chips across the top, games below. iPad: sports down the left like the Mac, games on the
/// right. Tap a game for its streams.
struct IOSHomeView: View {
    @Environment(AppModel.self) var model
    @EnvironmentObject var nav: IOSNav
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        if sizeClass == .regular {
            NavigationSplitView {
                IOSSportSidebar()
            } detail: {
                NavigationStack(path: $nav.homePath) {
                    IOSGamesList(showsSportChips: false)
                        .navigationDestination(for: String.self) { IOSGameView(gameID: $0) }
                }
                .pinnedPlayerSlot(.home)
            }
            .navigationSplitViewStyle(.balanced)
        } else {
            NavigationStack(path: $nav.homePath) {
                IOSGamesList(showsSportChips: true)
                    .navigationDestination(for: String.self) { IOSGameView(gameID: $0) }
            }
        }
    }
}

// MARK: iPad sidebar

struct IOSSportSidebar: View {
    @Environment(AppModel.self) var model
    @EnvironmentObject var nav: IOSNav
    @AppStorage(Prefs.sportOrder) private var sportOrderPref = ""
    @AppStorage(Prefs.hiddenSports) private var hiddenSports = ""
    @AppStorage(Prefs.favoriteSports) private var favoriteSports = ""

    private var sports: [Sport] {
        _ = (sportOrderPref, hiddenSports, favoriteSports)
        return orderedSports(model: model)
    }

    var body: some View {
        List {
            let liveCount = model.liveGameCount
            if liveCount > 0 {
                Section {
                    row(.liveNow, symbol: "dot.radiowaves.left.and.right", name: "Live Now",
                        live: liveCount, total: liveCount, detail: "")
                }
            }
            Section("Sports") {
                ForEach(sports) { sport in
                    let games = model.games(for: sport)
                    row(.sport(sport), symbol: sport.symbol, name: sport.rawValue,
                        live: games.filter { $0.state == .live }.count, total: games.count,
                        detail: games.isEmpty ? "No games" : model.homeDay > 0 ? "\(games.count) games" : "\(games.count) today")
                        .opacity(games.isEmpty ? 0.5 : 1)
                }
            }
        }
        // Arena Night (3.60): the sidebar panel colour instead of the system's grey.
        .scrollContentBackground(.hidden)
        .background(Theme.sidebar)
        .navigationTitle("TipoffTV")
        .refreshable { await model.refresh(force: true) }
    }

    /// "2/5 LIVE": live games out of today's games for that sport.
    private func row(_ selection: IOSNav.HomeSelection, symbol: String, name: String, live: Int, total: Int, detail: String) -> some View {
        let selected: Bool = {
            if case .sport(let s) = selection { return nav.selectedSport == s }
            return nav.homeSelection == selection
        }()
        return Button {
            nav.pickedSport = true
            nav.homeSelection = selection
            nav.homePath = []
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 26)
                Text(tr(name))
                    .foregroundStyle(Theme.text)
                Spacer()
                if live > 0 {
                    IOSBadge(text: "\(live)/\(total) LIVE", fill: Theme.accent, color: Theme.onAccent)
                } else {
                    Text(tr(detail)).font(.caption).foregroundStyle(Theme.muted)
                }
            }
        }
        .listRowBackground(Rectangle().fill(selected ? Theme.selectedFill : AnyShapeStyle(Color.clear)))
    }
}

// MARK: Games

struct IOSGamesList: View {
    /// The sport Home picked by itself (not you), and when Home opened.
    @State private var autoSport: Sport?
    @State private var openedAt = Date()
    @Environment(AppModel.self) var model
    @EnvironmentObject var nav: IOSNav
    @AppStorage(Prefs.hiddenSports) private var hiddenSports = ""
    @AppStorage(Prefs.collapsedLeagues) private var collapsedLeagues = ""
    @AppStorage(Prefs.futureDays) private var futureDays = true
    @AppStorage(Prefs.sportOrder) private var sportOrderPref = ""
    @AppStorage(Prefs.favoriteSports) private var favoriteSports = ""
    let showsSportChips: Bool
    /// Sections whose finished games are open (they fold into one "Finished · 6" line under the cards).
    @State private var openFinished: Set<String> = []

    struct GameSection: Identifiable {
        let id: String
        let title: String
        let symbol: String?
        let league: League?
        let games: [Game]
    }

    private var sports: [Sport] {
        _ = (sportOrderPref, hiddenSports, favoriteSports)
        return orderedSports(model: model)
    }

    private var sections: [GameSection] {
        switch nav.homeSelection {
        case .liveNow:
            return sports.flatMap { model.leagues(for: $0) }.compactMap { league in
                let games = model.liveGames(inLeague: league.id)
                return games.isEmpty ? nil
                    : GameSection(id: league.id, title: league.name, symbol: nil, league: league, games: sortedGames(games))
            }
        // Finished games stay in their league, after the live and upcoming ones (3.3, Sunny: no Finished chip on
        // iPhone/iPad any more).
        case .sport(let sport):
            return model.leagues(for: sport).compactMap { league in
                let games = model.games(inLeague: league.id)
                return games.isEmpty ? nil
                    : GameSection(id: league.id, title: league.name, symbol: nil, league: league, games: sortedGames(games))
            }
        case .league(let id):
            guard let league = League.all.first(where: { $0.id == id }) else { return [] }
            return [GameSection(id: id, title: league.name, symbol: nil, league: league,
                                games: sortedGames(model.games(inLeague: id)))]
        case .finished(let sport):
            return model.leagues(for: sport).compactMap { league in
                let games = model.games(inLeague: league.id).filter { $0.state == .finished }
                return games.isEmpty ? nil
                    : GameSection(id: league.id, title: league.name, symbol: nil, league: league, games: sortedGames(games))
            }
        }
    }

    private var title: String {
        switch nav.homeSelection {
        case .liveNow: return "Live Now"
        case .sport(let s): return s.rawValue
        case .league(let id): return League.all.first { $0.id == id }?.sport.rawValue ?? ""
        case .finished(let s): return s.rawValue
        }
    }

    /// NFL RedZone (2.42): a slim bar across the row; opens a game screen of its channels.
    @ViewBuilder
    private func redZoneBar(_ redZone: Game) -> some View {
        NavigationLink(value: redZone.id) {
            HStack(spacing: 10) {
                Text("LIVE").font(.caption.bold()).foregroundStyle(Theme.accent)
                Text(tr(redZone.title)).font(.subheadline.bold()).foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                let n = model.streamCount(redZone.id)
                Text(tr(n == 1 ? "1 channel" : "\(n) channels")).font(.caption).foregroundStyle(Theme.muted)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            .overlay {   // live (3.165; not on Live Now, 3.166)
                if nav.homeSelection != .liveNow { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.accent, lineWidth: 1.5) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal)
    }

    var body: some View {
        ScrollView {
            // "Updated" lives in Settings; pull down to refresh.
            VStack(alignment: .leading, spacing: 22) {
                // 3.64 (Sunny): Today and the next six days, above the scores (3.78/3.79: hidden on Live Now).
                if nav.homeSelection != .liveNow && futureDays { IOSDayTabs() }
                // iPhone: sports and leagues are at the bottom, in easy reach of the thumb. iPad: leagues stay here.
                if !showsSportChips, let sport = nav.selectedSport, hasChips(sport) { leagueChips(sport) }

                if let error = model.errorMessage {
                    Label(tr(error), systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                        .padding(.horizontal)
                }
                let redZone = HomeFolds.redZone(model: model, sport: nav.homeSelection == .league("nfl") ? .football
                                                : (nav.homeSelection == .sport(.football) ? .football : nil))
                // 3.150 (Sunny): RedZone sits at the top of the NFL league's cards; only when NFL isn't listed does it go on top.
                if let redZone, !sections.contains(where: { $0.id == "nfl" }) { redZoneBar(redZone) }

                if sections.isEmpty {
                    Text(tr(model.homeDay > 0 ? (model.dayLoading ? "Loading…" : "No games on \(model.dayTabs[model.homeDay]).")
                         : model.isLoading || model.games.isEmpty ? "Loading today's games…" : "No games today."))
                        .foregroundStyle(Theme.muted)
                        .padding(.horizontal)
                }

                // iPhone (two cards to a row): leagues with one game share a row (2.43), each with its name above.
                let packs = showsSportChips && sections.count > 1
                    ? packRows(sections, columns: 2) { redZone != nil && $0.id == "nfl" ? 99 : $0.games.count }
                    : sections.map { [$0] }
                ForEach(packs, id: \.first!.id) { pack in
                  if pack.count > 1 {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(pack) { section in
                            VStack(alignment: .leading, spacing: 10) {
                                foldHeading(section)
                                if !isFolded(section) { ForEach(section.games) { game in
                                    IOSCardLink(game: game) { IOSGameCard(game: game, compact: true, outlined: nav.homeSelection != .liveNow).equatable() }
                                        .contextMenu { IOSCardMenu(game: game) }
                                } }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal)
                  } else if let section = pack.first {
                    VStack(alignment: .leading, spacing: 10) {
                        foldHeading(section).padding(.horizontal)
                        if let redZone, section.id == "nfl" { redZoneBar(redZone) }

                        let width = cardWidth(for: section.league.map { model.games(for: $0.sport) }
                                                ?? (section.id == "finals" ? section.games
                                                    : model.games(for: Sport(rawValue: section.title) ?? .basketball)),
                                              charWidth: 9.5, fixed: 90, minimum: 280, maximum: 560)
                        let shown = isFolded(section) ? [] : section.games
                        // iPhone: two cards side by side; iPad: as many as fit.
                        LazyVGrid(columns: showsSportChips
                                      ? [GridItem(.flexible(), spacing: 10, alignment: .top), GridItem(.flexible(), spacing: 10, alignment: .top)]
                                      : [GridItem(.adaptive(minimum: width, maximum: width), spacing: 12, alignment: .top)],
                                  alignment: .leading, spacing: showsSportChips ? 10 : 12) {
                            ForEach(shown) { game in
                                IOSCardLink(game: game) {
                                    IOSGameCard(game: game, compact: showsSportChips, outlined: nav.homeSelection != .liveNow).equatable()
                                }
                                .contextMenu { IOSCardMenu(game: game) }
                            }
                        }
                        .padding(.horizontal)
                    }
                  }
                }
            }
            .padding(.vertical, 12)
            // Always the full width, also when there's only a short message (it used to shrink to the text).
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(PageBackground())
        // The sport is already picked in the chips (iPhone) or the sidebar (iPad), so no big title repeats it.
        .navigationTitle(tr(title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(showsSportChips ? .hidden : .automatic, for: .navigationBar)
        .refreshable { await model.refresh(force: true) }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if showsSportChips { bottomBar }
        }
        .onAppear { pickStartingSport() }
        .onChange(of: model.games.count) { pickStartingSport() }
        .onChange(of: model.homeDay) { pickStartingSport() }
    }

    /// "Finished · 6": tap to show or hide them.
    private func foldButton(_ text: String, id: String, in set: Binding<Set<String>>) -> some View {
        Button {
            if set.wrappedValue.contains(id) { set.wrappedValue.remove(id) } else { set.wrappedValue.insert(id) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: set.wrappedValue.contains(id) ? "chevron.down" : "chevron.right")
                    .font(.caption.bold())
                Text(tr(text)).font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(Theme.muted)
        }
        .buttonStyle(.plain)
        .padding(.horizontal)
    }

    /// Home opens on a sport (no Live Now page): a favourite with something live, else any sport with something
    /// live. Picked once today's games are in.
    /// While today's games are still coming in (the first 30 seconds), it keeps moving to the top sport until you
    /// pick one yourself (2.21, like Android), instead of staying on whichever sport loaded first.
    private func pickStartingSport() {
        guard !model.games.isEmpty else { return }
        let emptySpecial = nav.homeSelection == .liveNow && model.liveGameCount == 0
        let following = emptySpecial
            || (!nav.pickedSport && nav.homeSelection == .liveNow)
            || (autoSport.map { nav.homeSelection == .sport($0) } == true && Date().timeIntervalSince(openedAt) < 30)
        guard following, let sport = startingSport(model: model), nav.homeSelection != .sport(sport) else { return }
        nav.homeSelection = .sport(sport)
        autoSport = sport
    }

    // MARK: iPhone: controls at the bottom, laid out for the right thumb

    @State private var barWidth: CGFloat = 390

    /// Leagues (when the sport has more than one) above the sports, both starting from the right edge: the most
    /// used (Live Now, "All") sit nearest the thumb, the rest further left.
    private var bottomBar: some View {
        VStack(spacing: 8) {
            if let sport = nav.selectedSport, hasChips(sport) {
                trailingRow { leagueItems(sport) }
            }
            trailingRow { sportItems }
        }
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { barWidth = $0 }
    }

    /// A row that starts at the right edge and scrolls left if it doesn't fit.
    private func trailingRow<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) { content() }
                .padding(.horizontal)
                .frame(minWidth: barWidth, alignment: .center)
        }
        .defaultScrollAnchor(.trailing)
    }

    /// Right to left: favourites and sports with live games, then the rest with games today.
    /// Sports with no games today are left out (unless they're a favourite or picked).
    @ViewBuilder
    private var sportItems: some View {
        let favs = Set(favoriteSports.split(separator: ",").map(String.init))
        let shown = sports.filter { !model.games(for: $0).isEmpty || nav.selectedSport == $0 || favs.contains($0.rawValue) }
        ForEach(shown.reversed()) { sport in
            let games = model.games(for: sport)
            let liveCount = games.filter { $0.state == .live }.count
            IOSChip(selected: nav.selectedSport == sport, action: { nav.pickedSport = true; nav.homeSelection = .sport(sport) }) {
                HStack(spacing: 6) {
                    Image(systemName: sport.symbol)
                    if liveCount > 0 {
                        IOSBadge(text: "\(liveCount)", fill: Theme.accent, color: Theme.onAccent)
                    } else if !games.isEmpty {
                        Text("\(games.count)").font(.caption.weight(.semibold)).opacity(0.8)
                    }
                }
                .frame(minHeight: 30)
            }
            .accessibilityLabel(sport.rawValue)
        }
        if model.liveGameCount > 0 {
            IOSChip(selected: nav.homeSelection == .liveNow, action: { nav.pickedSport = true; nav.homeSelection = .liveNow }) {
                HStack(spacing: 6) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                    IOSBadge(text: "\(model.liveGameCount)", fill: Theme.accent, color: Theme.onAccent)
                }
                .frame(minHeight: 30)
            }
            .accessibilityLabel("Live Now")
        }
    }

    /// Right to left: All, then leagues with live games, then leagues with games, then the rest.
    @ViewBuilder
    private func leagueItems(_ sport: Sport) -> some View {
        let leagues = model.leagues(for: sport)
        // Always the same order: All, then the most popular league first (NBA, WNBA, NCAA...).
        let ordered = leagues
        ForEach(ordered.reversed()) { league in
            let count = model.games(inLeague: league.id).filter { $0.state != .finished }.count
            IOSChip(selected: nav.homeSelection == .league(league.id), action: { nav.homeSelection = .league(league.id) }) {
                HStack(spacing: 6) {
                    IOSLeagueLogo(league: league, size: 18)
                    Text(tr(league.name))
                    if count > 0 { Text("\(count)").opacity(0.8) }
                }
            }
            .opacity(count == 0 ? 0.5 : 1)
            .contextMenu {
                Button("Hide \(league.name)", systemImage: "eye.slash") {
                    if nav.homeSelection == .league(league.id) { nav.homeSelection = .sport(sport) }
                    hideLeague(league, model: model)
                }
            }
        }
        IOSChip(selected: nav.homeSelection == .sport(sport), action: { nav.homeSelection = .sport(sport) }) {
            Text("All")
        }
    }

    private var sportChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Icons and counts only (live games in orange, otherwise today's games), to fit more sports.
                ForEach(sports) { sport in
                    let games = model.games(for: sport)
                    let liveCount = games.filter { $0.state == .live }.count
                    IOSChip(selected: nav.selectedSport == sport, action: { nav.homeSelection = .sport(sport) }) {
                        HStack(spacing: 6) {
                            Image(systemName: sport.symbol)
                            if liveCount > 0 {
                                IOSBadge(text: "\(liveCount)", fill: Theme.accent, color: Theme.onAccent)
                            } else if !games.isEmpty {
                                Text("\(games.count)").font(.caption.weight(.semibold)).opacity(0.8)
                            }
                        }
                    }
                    .accessibilityLabel(sport.rawValue)
                    .opacity(games.isEmpty ? 0.5 : 1)
                }
            }
            .padding(.horizontal)
        }
    }

    /// 3.165 (Sunny): leagues fold on Live Now only; a sport's own page always shows them.
    private func canFold(_ section: GameSection) -> Bool { nav.homeSelection == .liveNow && section.league != nil }

    private func isFolded(_ section: GameSection) -> Bool {
        canFold(section) && section.league != nil && League.hidden(collapsedLeagues).contains(section.id)
    }

    /// 3.147 (Sunny): on Live Now, tap a league's heading to fold its score cards away (and again to show them); remembered per league.
    private func foldHeading(_ section: GameSection) -> some View {
        let folded = isFolded(section)
        return Button {
            guard canFold(section) else { return }
            var set = League.hidden(collapsedLeagues)
            if folded { set.remove(section.id) } else { set.insert(section.id) }
            collapsedLeagues = set.sorted().joined(separator: ",")
        } label: {
            HStack(spacing: 8) {
                if let league = section.league {
                    IOSLeagueLogo(league: league, size: 24)
                } else if let symbol = section.symbol {
                    Image(systemName: symbol).foregroundStyle(Theme.accent)
                }
                Text(tr(section.title)).font(.title3.bold()).foregroundStyle(Theme.text).lineLimit(1)
                if canFold(section) {
                    Image(systemName: folded ? "chevron.down" : "chevron.up").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                }
            }
        }
        .buttonStyle(.plain)
        .allowsHitTesting(canFold(section))
    }

    /// Chips when the sport has several leagues.
    private func hasChips(_ sport: Sport) -> Bool {
        model.leagues(for: sport).count > 1
    }

    private func leagueChips(_ sport: Sport) -> some View {
        let leagues = model.leagues(for: sport)
        // Always the same order: All, then the most popular league first (NBA, WNBA, NCAA...).
        let ordered = leagues
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                IOSChip(selected: nav.homeSelection == .sport(sport), action: { nav.homeSelection = .sport(sport) }) {
                    Text("All")
                }
                ForEach(ordered) { league in
                    let count = model.games(inLeague: league.id).filter { $0.state != .finished }.count
                    IOSChip(selected: nav.homeSelection == .league(league.id), action: { nav.homeSelection = .league(league.id) }) {
                        HStack(spacing: 6) {
                            IOSLeagueLogo(league: league, size: 18)
                            Text(tr(league.name))
                            if count > 0 { Text("\(count)").opacity(0.8) }
                        }
                    }
                    .opacity(count == 0 ? 0.5 : 1)
                    // Press and hold › Hide (2.43).
                    .contextMenu {
                        Button("Hide \(league.name)", systemImage: "eye.slash") {
                            if nav.homeSelection == .league(league.id) { nav.homeSelection = .sport(sport) }
                            hideLeague(league, model: model)
                        }
                    }
                }
                    }
            .padding(.horizontal)
        }
    }
}

/// A game card: status and stream count on top, then both teams with logos and scores.
/// A score card that opens its game; on a later day (3.64) it only says when the game starts.
struct IOSCardLink<Label: View>: View {
    @Environment(AppModel.self) var model
    let game: Game
    @ViewBuilder let label: () -> Label

    var body: some View {
        if model.homeDay > 0 {
            Button { model.notice = model.laterNotice(game) } label: { label() }.buttonStyle(.plain)
        } else {
            NavigationLink(value: game.id) { label() }.buttonStyle(.plain)
        }
    }
}

/// 3.64/3.65 (Sunny): Today, then the next six days ("Thu 10th"…), above the scores.
struct IOSDayTabs: View {
    @Environment(AppModel.self) var model

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(model.dayTabs.enumerated()), id: \.offset) { i, name in
                    let on = model.homeDay == i
                    Button { model.showDay(i) } label: {
                        Text(tr(name))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(on ? Theme.text : Theme.soft)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(Capsule().fill(on ? Theme.selectedFill : AnyShapeStyle(Theme.card)))
                            .overlay(Capsule().stroke(on ? .clear : Theme.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                if model.homeDay > 0 && model.dayLoading { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal)
        }
    }
}

struct IOSGameCard: View, Equatable {
    @Environment(AppModel.self) var model
    let game: Game
    var showLeague = false
    /// iPhone: two cards to a row, so smaller logos, text and padding.
    var compact = false
    /// 3.166 (Sunny): off on Live Now, where every game is live.
    var outlined = true

    /// 3.148: redrawn only when what it shows changes, not every time another game's score does.
    static func == (a: Self, b: Self) -> Bool { a.game == b.game && a.showLeague == b.showLeague && a.compact == b.compact && a.outlined == b.outlined }
    /// Watched here so the Red and green scores switch still redraws the card.
    @AppStorage(Prefs.redGreenScores) private var redGreen = true

    private var has4K: Bool { model.mainStreams(game.id).contains { $0.is4K } }

    var body: some View {
        let _ = redGreen
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            HStack(spacing: 6) {
                Text(tr(showLeague ? "\(game.league.name) · \(game.headerText)" : game.headerText))
                    .font(.caption.bold())
                    .foregroundStyle(game.state == .live ? Theme.accent : Theme.soft)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if has4K { IOSBadge(text: "4K", fill: game.state == .finished ? Theme.raised : Theme.accent,
                                    color: game.state == .finished ? Theme.muted : Theme.onAccent) }
            }
            if game.isEvent && !game.hasSides {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr(game.eventTitle)).font(compact ? .subheadline.weight(.semibold) : .headline).foregroundStyle(Theme.text).lineLimit(2)
                    if !game.eventDetail.isEmpty {
                        Text(tr(game.eventDetail)).font(.subheadline).foregroundStyle(Theme.soft).lineLimit(2)
                    }
                }
            } else {
                VStack(spacing: compact ? 7 : 10) {
                    teamLine(game.away)
                    teamLine(game.home)
                }
            }
        }
        .padding(compact ? 10 : 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
        // 3.165 (Sunny): live games have an orange outline.
        .overlay { if outlined && game.state == .live { RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.accent, lineWidth: 1.5) } }
        .opacity(game.state == .upcoming ? 0.6 : 1)
        .contentShape(Rectangle())
    }

    private func teamLine(_ team: Team) -> some View {
        HStack(spacing: compact ? 6 : 10) {
            IOSTeamLogo(team: team, size: compact ? 22 : 28)
                .grayscale(game.greyed(team) ? 1 : 0).opacity(game.greyed(team) ? 0.6 : 1)   // 3.124 (Sunny)
            VStack(alignment: .leading, spacing: 1) {
                Text(tr(compact && !team.abbr.isEmpty && (team.shortName.isEmpty ? team.name : team.shortName).count > 11
                     ? team.abbr : (team.shortName.isEmpty ? team.name : team.shortName)))
                    .font(compact ? .subheadline.weight(.semibold) : .body.weight(.semibold))
                    .foregroundStyle(game.nameColor(team))   // finished: grey except the winner (3.124)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if game.state != .upcoming && team.hasLongScore {
                    Text(tr(team.score))
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundStyle(game.scoreColor(team))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 6)
            if game.state != .upcoming && !team.hasLongScore {
                Text(tr(team.score))
                    .font((compact ? Font.headline : Font.title3).bold().monospacedDigit())
                    .foregroundStyle(game.scoreColor(team))
            }
        }
    }
}

/// Press and hold on a score card: a start alert before the game (3.171), Watch alongside while it's live.
struct IOSCardMenu: View {
    @Environment(AppModel.self) var model
    let game: Game

    var body: some View {
        if model.canAlert(game) {
            Button { model.toggleAlert(game) } label: {
                Label(tr(model.hasAlert(game.id) ? "Turn off start alert" : "Alert me when it starts"),
                      systemImage: model.hasAlert(game.id) ? "bell.slash" : "bell")
            }
        }
        if game.state == .live { IOSWatchAlongsideButton(game: game) }
    }
}
