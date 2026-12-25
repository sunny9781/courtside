import SwiftUI

/// A game as a mini EPG (like the Android TV app): its stream categories on the left ("All" first, then each
/// section, Foreign, and Local), sitting on top of the player, and that category's channels on the right as a Live TV
/// timeline from the half hour before tip-off (3.97: the game in its sport colour, other shows dulled, each stream's
/// quality under its name; right/left move it along). Click a channel to play it in the player, again for full screen.
struct TVGameView: View {
    @Environment(AppModel.self) var model
    @EnvironmentObject var nav: TVNav
    @AppStorage(Prefs.hideSD) private var hideSD = true
    @AppStorage(Prefs.multiview) private var multiviewOn = true
    @State private var selected = "All"
    @FocusState private var focusedCategory: String?
    @State private var pendingCategory: Task<Void, Never>?
    @State private var waitingCategory: String?
    @FocusState private var focusedStream: Int?
    /// The rows' full width (measured once); the timeline gets what the channel and the end columns leave.
    @State private var rowsWidth: CGFloat = 1600
    @AppStorage(Prefs.statsForNerds) private var statsForNerds = true
    private var timelineWidth: CGFloat { max(0, rowsWidth - TVGuide.channelWidth - endWidth - 3 * TVGuide.gap - TVGuideRow.barWidth) }
    let gameID: String

    private var game: Game? { model.game(gameID) }
    @State private var memo = StreamSections.Memo()

    private var allStreams: [StreamMatch] {
        let all = model.matches[gameID] ?? []
        return hideSD ? all.filter { $0.quality != "SD" } : all
    }

    private var listing: StreamSections.Result {
        guard let game else { return .empty }
        return memo.build(allStreams, league: game.league)
    }

    private var main: [StreamMatch] { listing.sections.flatMap(\.streams) }

    /// Every group of streams, in order; "All" lists them all under these names.
    private var groups: [(name: String, streams: [StreamMatch])] {
        var out: [(name: String, streams: [StreamMatch])] = []
        for section in listing.sections { out.append((section.name, section.streams)) }
        if !listing.foreign.isEmpty { out.append(("Foreign", listing.foreign.flatMap(\.streams))) }
        if !listing.extras.isEmpty { out.append(("Local and likely", listing.extras)) }
        return out
    }

    private var categories: [(name: String, streams: [StreamMatch])] {
        let g = groups
        return [("All", g.flatMap(\.streams))] + g
    }

    private var current: [StreamMatch] { categories.first { $0.name == selected }?.streams ?? main }

    private var previewChannel: Channel? {
        guard let pinned = model.pinned?.channel, model.pinnedIsFrom(gameID: gameID) else { return nil }
        return pinned
    }

    private func select(_ match: StreamMatch, game: Game) {
        model.pick(match.channel, gameTitle: game.title, lineup: current.map(\.channel))
    }

    /// The stream focus lands on: the one playing in the corner, else the first that isn't 4K.
    private var landingStream: Int? { previewChannel?.id ?? main.firstToPlay(model.measuredQuality)?.channel.id }

    private var fromShelf: Bool {
        guard let shelf = nav.shelfGame else { return false }
        return shelf.id == gameID && shelf.until > Date()
    }

    /// 3.155: the game isn't (or isn't yet) on today's schedule. There must be something here that takes focus: with
    /// only text, the remote couldn't leave the side menu and the Sports tab was stuck.
    private var missingGame: some View {
        VStack(spacing: 30) {
            Text(tr(model.gameIsGone(gameID) ? "This game is no longer on today's schedule." : "Finding this game…"))
                .font(.system(size: 29))
                .foregroundStyle(Theme.muted)
            Button("Back to Sports") { nav.lockRail(); nav.homePath = [] }
                .buttonStyle(TVPillButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .focusSection()
    }

    /// 3.155: back to the Sports list by itself once the game is gone from the schedule (the app stayed open into a
    /// new day, or an old Top Shelf card), or after 20 seconds without finding it.
    private func leaveIfGone() async {
        guard game == nil else { return }
        let giveUp = Date().addingTimeInterval(20)
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, game == nil, nav.homePath.last == gameID else { return }
            if (model.gameIsGone(gameID) || Date() > giveUp) && !nav.railOnOtherTab {
                nav.homePath = []
                return
            }
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: TVLayout.playerGap) {
            if let game {
                VStack(spacing: 14) {
                    // 3.174 (Sunny): "All" starts one grid row down, level with the first feed.
                    categoryList
                        .padding(.top, Self.topGap + TVGuide.gridHeight + TVGuide.gap - Self.listInset)
                    // 3.171 (Sunny): the score, where the corner player sits, while nothing plays there.
                    if model.pinned == nil || model.backdropSession { scoreCard(game) }
                }
                    // Left on the categories (the screen's left edge) goes back, like Back.
                    .onMoveCommand { if $0 == .left, !nav.homePath.isEmpty { nav.lockRail(); nav.homePath.removeLast() } }
                    .frame(width: TVLayout.sidebar)
                    .padding(.bottom, model.pinned != nil && !model.backdropSession ? TVLayout.playerWidth * 9 / 16 + TVLayout.margin : TVLayout.margin)
                    .focusSection()
                channelList(game)
                    .focusSection()
            } else {
                missingGame
            }
        }
        .padding(.trailing, TVLayout.margin)
        .task(id: game == nil) { await leaveIfGone() }
        // 3.114: focus starts on the top feed in the list (4K or not), not the one in the corner or the first non-4K.
        .defaultFocus($focusedStream, main.first?.channel.id)
        // Opened from a Top Shelf card (3.47, full screen 3.50): once the streams are here (they may still be loading at
        // launch), play the first one full screen. Back from it lands on that stream in this screen, not the rail.
        .task(id: fromShelf ? landingStream : nil) {
            guard fromShelf, let id = landingStream, let game else { return }
            nav.shelfGame = nil
            guard let channel = previewChannel ?? main.first(where: { $0.channel.id == id })?.channel else { return }
            focusedStream = id
            model.play(channel, gameTitle: game.title, lineup: main.map(\.channel))
        }
        .onDisappear { if nav.shelfGame?.id == gameID { nav.shelfGame = nil } }
        // Moving through the categories shows one's streams once you stop on it (a quarter second, 2.28), like the
        // EPG; moving right into the streams shows it at once.
        .onChange(of: focusedCategory) { old, new in
            pendingCategory?.cancel()
            // Entering the list (from the streams) somewhere other than the selected category: go to it instead.
            if old == nil, let new, new != selected, categories.contains(where: { $0.name == selected }) {
                waitingCategory = nil
                focusedCategory = selected
                return
            }
            guard let focusedCategory else {
                if let waitingCategory { selected = waitingCategory }
                waitingCategory = nil
                return
            }
            guard focusedCategory != selected else { waitingCategory = nil; return }
            waitingCategory = focusedCategory
            pendingCategory = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                waitingCategory = nil
                selected = focusedCategory
            }
        }
        .onExitCommand {
            if !nav.homePath.isEmpty { nav.lockRail(); nav.homePath.removeLast() }
        }
        // Back from full screen: focus goes back to the stream you were watching.
        .onChange(of: model.nowPlaying == nil) {
            guard model.nowPlaying == nil, let id = model.lastPlayedChannelID else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                focusedStream = id
            }
        }
    }

    /// Select: a start alert before the game, else its top stream full screen.
    private func scoreCard(_ game: Game) -> some View {
        VStack(spacing: 8) {
            Button {
                if model.canAlert(game) {
                    model.toggleAlert(game)
                } else if let first = main.first {
                    model.play(first.channel, gameTitle: game.title, lineup: main.map(\.channel))
                }
            } label: {
                TVScoreCard(game: game, streamCount: main.count, has4K: main.contains(where: \.is4K), isLaterDay: false)
            }
            .buttonStyle(TVCardButtonStyle(live: game.state == .live))
            if model.canAlert(game) {
                Label(tr(model.hasAlert(game.id) ? "Start alert on" : "Press OK for a start alert"),
                      systemImage: model.hasAlert(game.id) ? "bell.fill" : "bell")
                    .font(.system(size: 23))
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private var categoryList: some View {
        ScrollView(.vertical) {
            VStack(spacing: TVGuide.gap) {
                ForEach(categories, id: \.name) { item in
                    Button { selected = item.name } label: {
                        HStack {
                            Text(item.name)
                                .font(.system(size: 29, weight: .semibold))
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text("\(item.streams.count)")
                                .font(.system(size: 23))
                                .opacity(0.8)
                        }
                    }
                    .buttonStyle(TVRowButtonStyle(selected: selected == item.name))
                    .focused($focusedCategory, equals: item.name)
                }
            }
            .padding(.top, Self.listInset)
            .padding(.bottom, 20)
        }
        // Coming back from the streams lands on the category you're in, not the one nearest the row you left.
        .defaultFocus($focusedCategory, selected, priority: .userInitiated)
    }

    /// 3.174: the header's distance from the top, and room inside the category list for its focus glow.
    private static let topGap: CGFloat = 10
    private static let listInset: CGFloat = 12

    /// 3.119: the end of each row: Stats for nerds columns (Settings, on by default) or the old chips.
    private var endWidth: CGFloat { statsForNerds ? FeedColumns.tv.width : TVGuide.chipsWidth }

    private func channelList(_ game: Game) -> some View {
        let list = current
        // "All": each group's name above its streams (just a heading).
        let shown = selected == "All" ? groups : [(name: selected, streams: list)]
        return TimelineView(QuietSchedule(paused: model.behindFullScreen)) { context in
            let now = context.date
            let base = GameGuide.windowStart(game, now: now)
            let start = base
            let key = GameGuide.key(game, streams: allStreams, guide: model.guide, start: base)
            VStack(alignment: .leading, spacing: TVGuide.gap) {
                TVGuideHeader(title: game.start.map { "Tip-off \(TVGuide.time($0))" } ?? "", start: start, now: now,
                              scrubbed: false, tipOff: game.start,
                              trailing: endWidth + TVGuide.gap, leading: TVGuideRow.barWidth,
                              columns: statsForNerds ? FeedColumns.tv : nil, large: true)
                    .padding(.top, Self.topGap)
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: TVGuide.gap) {
                        if list.isEmpty {
                            VStack(alignment: .leading, spacing: 20) {
                                Text(tr(model.channels.isEmpty ? "Channels are still loading…" : "No streams found for this game yet."))
                                    .font(.system(size: 29))
                                    .foregroundStyle(Theme.muted)
                                Button("Back to the games") { if !nav.homePath.isEmpty { nav.homePath.removeLast() } }
                                    .font(.system(size: 25, weight: .semibold))
                                    .buttonStyle(TVPillButtonStyle())
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 22)
                        }
                        ForEach(shown, id: \.name) { group in
                            // 3.174: the first group has no heading (the first feed sits level with "All"); each later
                            // heading takes a whole grid row, so the feeds under it stay level with the categories.
                            if selected == "All" && !group.streams.isEmpty && group.name != shown.first(where: { !$0.streams.isEmpty })?.name {
                                Text(tr(group.name).uppercased())
                                    .font(.system(size: 23, weight: .bold))
                                    .foregroundStyle(Theme.muted)
                                    .padding(.leading, 12)
                                    .padding(.bottom, 8)
                                    .frame(maxWidth: .infinity, minHeight: TVGuide.gridHeight, maxHeight: TVGuide.gridHeight,
                                           alignment: .bottomLeading)
                            }
                            ForEach(group.streams) { match in
                                Button { select(match, game: game) } label: {
                                    TVGuideRow(channel: match.channel, playing: match.channel.id == previewChannel?.id,
                                               start: start, now: now, timelineWidth: timelineWidth,
                                               guideCount: model.guide[match.channel.epgID]?.count ?? 0,
                                               favorite: model.isFavorite(channel: match.channel.id),
                                               tags: model.measuredQuality[match.channel.id] ?? match.quality, gameKey: key,
                                               columns: statsForNerds, nameQuality: match.quality, height: TVGuide.gridHeight)
                                        .equatable()
                                }
                                .buttonStyle(TVGuideButtonStyle())
                                .focused($focusedStream, equals: match.channel.id)
                                // Hold select (2.30): this stream beside the one playing.
                                .contextMenu {
                                    CatchupButton(channel: match.channel)
                                    if multiviewOn && model.pinned != nil && match.channel.id != model.pinned?.channel.id {
                                        Button("Watch alongside", systemImage: "rectangle.split.2x1") {
                                            TVMultiview.shared.watchAlongside(match.channel, game: game, model: model)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.bottom, 10)
                }
                // Runs to the bottom of the screen, under the now-playing bar (the last row can scroll clear of it).
                .contentMargins(.bottom, model.pinned != nil ? TVLayout.barHeight + TVLayout.margin : TVLayout.margin, for: .scrollContent)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowsWidth = $0 }
            }
        }
    }
}
