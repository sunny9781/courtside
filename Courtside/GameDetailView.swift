import SwiftUI

struct GameDetailView: View {
    @Environment(AppModel.self) var model
    @AppStorage(Prefs.hideSD) private var hideSD = true
    /// The filter box in the top bar.
    @Binding var search: String
    /// The category picked on the left ("All", 4K, USA…, Foreign, Local and likely), like the TVs' game screen.
    @State private var selected = "All"
    /// 3.97: the mini guide: how far it's moved on past its start (half hours) and the width its timeline has.
    @State private var shift = 0
    /// The list's full width (measured); the timeline gets what the channel and the end columns leave.
    @State private var listWidth: CGFloat = 1100
    private var area: CGFloat {
        max(listWidth - 56 - GameStreamLine.channelWidth - (statsForNerds ? FeedColumns.mac.width : GameStreamLine.chipsWidth)
            - GameStreamLine.gutter - 16, 240)
    }
    /// 3.119: Stats for nerds columns at the end of each row (Settings, on by default); off = the old chips.
    @AppStorage(Prefs.statsForNerds) private var statsForNerds = true
    let game: Game
    let onBack: () -> Void

    private var allStreams: [StreamMatch] {
        let all = model.matches[game.id] ?? []
        return hideSD ? all.filter { $0.quality != "SD" } : all
    }

    /// 4K, PPV for fights, the league's own channels, home-country broadcasters, other countries (see
    /// StreamSections), filtered by the search field.
    @State private var memo = StreamSections.Memo()
    private var listing: StreamSections.Result {
        memo.build(allStreams, league: game.league, search: search)
    }

    /// The main sections (what autoplay picks from).
    private var main: [StreamMatch] { listing.sections.flatMap(\.streams) }

    /// Every group of streams, in order, as on the TVs: each section, then Foreign, then Local and likely.
    private var groups: [(name: String, streams: [StreamMatch])] {
        var out: [(name: String, streams: [StreamMatch])] = listing.sections.map { ($0.name, $0.streams) }
        if !listing.foreign.isEmpty { out.append(("Foreign", listing.foreign.flatMap(\.streams))) }
        if !listing.extras.isEmpty { out.append(("Local and likely", listing.extras)) }
        return out
    }

    /// "All" first, then each group.
    private var categories: [(name: String, streams: [StreamMatch])] {
        let g = groups
        return [("All", g.flatMap(\.streams))] + g
    }

    /// The picked category's streams: what up/down flips through while watching.
    private var current: [StreamMatch] { categories.first { $0.name == selected }?.streams ?? categories[0].streams }

    private var title: String { game.title }

    /// The stream in the pinned player, if it's one of this game's.
    private var previewChannel: Channel? {
        guard let pinned = model.pinned?.channel, allStreams.contains(where: { $0.channel.id == pinned.id }) else { return nil }
        return pinned
    }

    /// Click: full screen (3.103).
    private func preview(_ channel: Channel) {
        watch(channel)
    }

    /// Double-click (or click the one already playing): full screen.
    private func watch(_ channel: Channel) {
        model.play(channel, gameTitle: title, lineup: current.map(\.channel))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Fixed at the top: the score (Back is in the top bar). Below: categories left, streams right.
            if !model.pinnedIsFrom(gameID: game.id) {
                hero
                    .padding(.horizontal, 32)
                    .padding(.top, 20)
                    .padding(.bottom, 16)
            }

            HStack(alignment: .top, spacing: 0) {
                categoryList
                Rectangle().fill(Theme.raised).frame(width: 1)
                streamList
            }
        }
        .onChange(of: search) {
            if !categories.contains(where: { $0.name == selected }) { selected = "All" }
        }
    }

    private var categoryList: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(categories, id: \.name) { category in
                    CategoryRow(name: category.name, count: category.streams.count,
                                selected: selected == category.name) { selected = category.name }
                        .opacity(category.streams.isEmpty && category.name != "All" ? 0.5 : 1)
                }
            }
            .padding(12)
        }
        .frame(width: 230)
        .background(Theme.sidebar)
    }

    private var streamList: some View {
        // "All": each group's name above its streams (just a heading).
        let shown = selected == "All" ? groups : [(name: selected, streams: current)]
        // 3.97 (Sunny): the streams as a mini Live TV guide, from the half hour before tip-off: the game in its sport
        // colour, other shows dulled, each stream's tags under its name. The arrows move it along half an hour.
        return TimelineView(QuietSchedule(paused: model.behindFullScreen)) { context in
            let now = context.date
            let base = GameGuide.windowStart(game, now: now)
            let start = base.addingTimeInterval(Double(shift) * GameGuide.step)
            let key = GameGuide.key(game, streams: allStreams, guide: model.guide, start: base)
            let limit = GameGuide.maxShift(current.map(\.channel), guide: model.guide, base: base)
            VStack(alignment: .leading, spacing: 0) {
            if !current.isEmpty {
                GameGuideHeader(title: game.start.map { "Tip-off \($0.formatted(date: .omitted, time: .shortened))" } ?? "",
                                start: start, now: now, tipOff: game.start, area: area,
                                columns: statsForNerds ? FeedColumns.mac : nil,
                                back: shift > 0 ? { shift -= 1 } : nil, on: shift < limit ? { shift += 1 } : nil)
                    .padding(.horizontal, 28)
                    .padding(.top, 12)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if current.isEmpty {
                        Banner(text: search.isEmpty
                               ? (model.channels.isEmpty ? "Channels are still loading…"
                                  : "No channels on your provider matched this game yet. If you know which channel has it, find it in Live TV.")
                               : "No streams match \"\(search)\".",
                               icon: "magnifyingglass")
                    }
                    ForEach(shown, id: \.name) { group in
                        if selected == "All" && !group.streams.isEmpty {
                            Text(tr(group.name.uppercased()))
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Theme.muted)
                                .padding(.leading, 4)
                                .padding(.top, 24)
                        }
                        ForEach(group.streams) { match in
                            GameStreamLine(match: match, playing: match.channel.id == previewChannel?.id,
                                           onSelect: {
                                               if match.channel.id == previewChannel?.id { watch(match.channel) }
                                               else { preview(match.channel) }
                                           },
                                           onWatch: { watch(match.channel) }, game: game,
                                           start: start, now: now, area: area, gameKey: key,
                                           columns: statsForNerds)
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 6)
                .padding(.bottom, 40)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { listWidth = $0 }
            }
            }
        }
        .onChange(of: selected) { shift = 0 }
    }

    /// The score and game info. The player is in the strip under the top bar, like on every other screen.
    /// The score and game info. While one of this game's streams plays, they're in the player strip instead
    /// (beside the video), so the page is just the streams.
    @ViewBuilder
    private var hero: some View {
        if !model.pinnedIsFrom(gameID: game.id) {
            GameScorePanel(game: game)
                .frame(height: 200)
                .padding(20)
                .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
        }
    }
}

/// A stream on the game screen (3.97: as a mini Live TV guide row, like the TVs): logo, name and the stream's quality,
/// frame rate and sound, then its programmes by time, the game in its sport colour and other shows dulled. Click plays
/// it full screen.
struct GameStreamLine: View {
    @Environment(AppModel.self) var model
    static let channelWidth: CGFloat = 300
    /// 3.103: the tags sit at the end of the row.
    static let chipsWidth: CGFloat = 130
    /// 3.109: room left of the row for the quality bar.
    static let gutter: CGFloat = 10
    let match: StreamMatch
    let playing: Bool
    let onSelect: () -> Void
    let onWatch: () -> Void
    /// The game it's for (Watch alongside keeps the tile with its game).
    var game: Game? = nil
    let start: Date
    let now: Date
    let area: CGFloat
    let gameKey: Matcher.GameKey?
    /// 3.119: Stats for nerds on: plain RES / MBPS / FPS / HDR / AUDIO columns instead of the chips.
    var columns = false
    @ObservedObject private var stats = StreamStats.shared
    private let rowHeight: CGFloat = 56

    var body: some View {
        let channel = match.channel
        let quality = model.measuredQuality[channel.id] ?? (match.quality.isEmpty ? nil : match.quality)
        let tags = [quality, model.measuredHDR[channel.id], model.measuredFrameRate[channel.id].map(PlaybackController.fpsLabel),
                    model.measuredAudio[channel.id]].compactMap { $0 }.filter { !$0.isEmpty }
        CardButton(radius: 10, action: onSelect) {
            HStack(spacing: 8) {
                HStack(spacing: 10) {
                    SmallLogoImage(url: channel.icon, size: 64) {
                        Text(tr(String(channel.name.prefix(3)).uppercased()))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.muted)
                    }
                    .padding(4)
                    .frame(width: 46, height: 32)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Theme.raised))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(tr(channel.name))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(playing ? Theme.accent : Theme.text)
                                .lineLimit(1)
                            if playing {
                                Image(systemName: "speaker.wave.2.fill").font(.system(size: 10)).foregroundStyle(Theme.accent)
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .frame(width: Self.channelWidth, height: rowHeight, alignment: .leading)
                .clipped()
                timeline(channel)
                if columns {
                    FeedColumnsRow(channelID: channel.id, nameQuality: match.quality,
                                   live: playing ? PlaybackController.shared.live : nil, spec: FeedColumns.mac)
                } else {
                // 3.107: stacked 2 x 2 so up to four fit.
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(stride(from: 0, to: tags.count, by: 2)), id: \.self) { i in
                        HStack(spacing: 4) {
                            ForEach(Array(tags[i..<min(i + 2, tags.count)].enumerated()), id: \.offset) { _, t in Badge(text: t) }
                        }
                    }
                }
                .frame(width: Self.chipsWidth, alignment: .leading)
                .clipped()
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(playing ? Theme.accent : Color.clear, lineWidth: 1.5))
        }
        .simultaneousGesture(TapGesture(count: 2).onEnded { onWatch() })
        // Right-click › Watch alongside (2.44, like the TVs): this stream beside the one playing.
        .contextMenu { CatchupButton(channel: channel); MacWatchAlongsideButton(channel: channel, game: game) }
        .help("\(channel.name)\(channel.categoryName.isEmpty ? "" : " · \(channel.categoryName)") — click to watch full screen")
        // 3.109: the quality (green / amber / red) is a thin bar outside the row, in the gutter just left of it.
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(stats.ratings[channel.id].map(ReliabilityDot.colour) ?? Color.clear)
                .frame(width: 4).offset(x: -Self.gutter)
        }
        .padding(.leading, Self.gutter)
    }

    private func timeline(_ channel: Channel) -> some View {
        let end = start.addingTimeInterval(GameGuide.span)
        let perSecond = area / GameGuide.span
        let programmes = Array((model.guide[channel.epgID] ?? []).overlapping(start, end))
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 6).fill(Theme.card)
            if programmes.isEmpty {
                Text("No guide information").font(.system(size: 12)).foregroundStyle(Theme.muted).padding(.horizontal, 10)
            }
            // 3.124 (Sunny): the now line sits behind the programmes, so it never cuts through a title.
            if now >= start && now <= end {
                Rectangle().fill(Theme.accent).frame(width: 2).offset(x: now.timeIntervalSince(start) * perSecond - 1)
            }
            ForEach(programmes, id: \.self) { p in
                let s = max(p.start, start)
                let e = min(p.end, end)
                let width = max(e.timeIntervalSince(s) * perSecond - 3, 2)
                let onNow = p.start <= now && p.end > now
                let other = gameKey.map { !Matcher.isGame(p.title, $0) } ?? false
                let raw = GuideColour.Timing(p, now: now)
                let timing: GuideColour.Timing = other && raw == .live ? .upcoming : raw
                let hex = GuideColour.fillHex(title: p.title, channel: channel, games: model.games)
                ZStack(alignment: .leading) {
                    GuideColour.shadedHex(hex, timing)
                    if timing == .live {
                        Rectangle().fill(Color.black.opacity(0.22))
                            .frame(width: min(max(now.timeIntervalSince(s) * perSecond, 0), width))
                    }
                    // 3.124: how far the live show has got, as a bar along its bottom.
                    if timing == .live {
                        Rectangle().fill(Theme.accent)
                            .frame(width: min(max(now.timeIntervalSince(s) * perSecond, 0), width), height: 3)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr(other ? "\(p.start.formatted(date: .omitted, time: .shortened)) · not this game"
                             : "\(p.start.formatted(date: .omitted, time: .shortened)) – \(p.end.formatted(date: .omitted, time: .shortened))"))
                            .font(.system(size: 10))
                            .foregroundStyle(timing.detail)
                            .lineLimit(1)
                        Text(tr(p.title.isEmpty ? "Untitled" : p.title))
                            .font(.system(size: 12, weight: timing == .live ? .bold : .medium))
                            .foregroundStyle(timing.title)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 8)
                }
                .frame(width: width, height: rowHeight)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(playing && onNow ? Theme.accent : timing.edge,
                                                                       lineWidth: playing && onNow ? 2 : 1))
                .offset(x: s.timeIntervalSince(start) * perSecond)
            }
        }
        .frame(width: area, height: rowHeight, alignment: .leading)
        .clipped()
    }
}

/// 3.97: the time bar over the game screen's mini guide, shaded from tip-off on, with arrows to move it along.
struct GameGuideHeader: View {
    let title: String
    let start: Date
    let now: Date
    let tipOff: Date?
    let area: CGFloat
    /// 3.119: Stats for nerds: the column names over the rows' columns.
    var columns: FeedColumns.Spec? = nil
    let back: (() -> Void)?
    let on: (() -> Void)?

    var body: some View {
        let perSecond = area / GameGuide.span
        HStack(spacing: 8) {
            Color.clear.frame(width: GameStreamLine.gutter - 8)
            HStack(spacing: 6) {
                Text(tr(title)).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.muted).lineLimit(1)
                Spacer(minLength: 4)
                Button { back?() } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.borderless).disabled(back == nil).help("Earlier")
                Button { on?() } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.borderless).disabled(on == nil).help("Later")
            }
            .padding(.horizontal, 8)
            .frame(width: GameStreamLine.channelWidth, height: 26)
            ZStack(alignment: .leading) {
                if let tipOff, tipOff < start.addingTimeInterval(GameGuide.span) {
                    let from = max(tipOff, start)
                    RoundedRectangle(cornerRadius: 5).fill(Theme.matchBG)
                        .frame(width: start.addingTimeInterval(GameGuide.span).timeIntervalSince(from) * perSecond, height: 24)
                        .offset(x: from.timeIntervalSince(start) * perSecond)
                }
                ForEach(0..<5, id: \.self) { i in
                    let t = start.addingTimeInterval(Double(i) * GameGuide.step)
                    Text(tr(t.formatted(date: .omitted, time: .shortened)))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                        .fixedSize()
                        .offset(x: CGFloat(i) * GameGuide.step * perSecond + 5)
                }
                if now >= start && now <= start.addingTimeInterval(GameGuide.span) {
                    Rectangle().fill(Theme.accent).frame(width: 2, height: 24).offset(x: now.timeIntervalSince(start) * perSecond - 1)
                }
            }
            .frame(width: area, height: 26, alignment: .leading)
            .clipped()
            if let columns { FeedColumnsHeader(spec: columns).frame(height: 26) }
        }
    }
}

/// A stream card for the grid: full name and why it matched (wrapping, never cut off) and badges.
/// Click goes full screen.
struct StreamRow: View {
    @Environment(AppModel.self) var model
    let match: StreamMatch
    let previewing: Bool
    let onSelect: () -> Void
    let onWatch: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            CardButton(radius: 10, action: onSelect) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr(match.channel.name))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(previewing ? Theme.accent : Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                        if !match.channel.categoryName.isEmpty {
                            Label(tr(match.channel.categoryName), systemImage: "folder")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.soft)
                                .labelStyle(.titleAndIcon)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 4) {
                        if !match.quality.isEmpty {
                            Badge(text: match.quality)
                        }
                        if let fps = model.measuredFrameRate[match.channel.id] {
                            Badge(text: PlaybackController.fpsLabel(fps))
                        }
                        if let sound = model.measuredAudio[match.channel.id], !sound.isEmpty {
                            Badge(text: sound)
                        }
                    }
                    .fixedSize()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 54, maxHeight: .infinity)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(previewing ? Theme.accent : Color.clear, lineWidth: 1.5))
            }
            .simultaneousGesture(TapGesture(count: 2).onEnded { onWatch() })
            .help("Click to play in the mini player, double-click for full screen")
        }
    }
}


/// A game's score, box score, venue, start time and broadcasters: on the game screen, or beside the video in the
/// player strip while one of the game's streams plays.
struct GameScorePanel: View {
    @Environment(AppModel.self) var model
    let game: Game
    /// Below 1 in the player strip, where everything has to fit the video's height (it grows as you drag the
    /// player bigger).
    var scale: CGFloat = 1
    /// Venue, start time and broadcasters to the right (left out when there isn't room).
    var showsInfo = true

    private func z(_ size: CGFloat, min floor: CGFloat = 9) -> CGFloat { max(floor, size * scale) }

    /// The slim player bar's one line: "TOR 78 – 81 BOS · Q3 4:12".
    var slimScore: String {
        if game.isEvent && !game.hasSides { return game.eventTitle }
        if game.state == .upcoming || !game.hasScore { return "\(game.away.abbr) at \(game.home.abbr) · \(game.statusText)" }
        return "\(game.away.abbr) \(game.away.score) – \(game.home.score) \(game.home.abbr) · \(game.statusText)"
    }

    var body: some View {
        HStack(alignment: .top, spacing: z(28)) {
            VStack(alignment: .leading, spacing: z(14, min: 4)) {
                Text(tr(statusLine))
                    .font(.system(size: z(12, min: 10), weight: .semibold))
                    .foregroundStyle(game.state == .live ? Theme.accent : Theme.muted)
                if model.canAlert(game) {
                    Button(tr(model.hasAlert(game.id) ? "Turn off start alert" : "Alert me when it starts"),
                           systemImage: model.hasAlert(game.id) ? "bell.slash" : "bell") { model.toggleAlert(game) }
                        .controlSize(.small)
                }
                if game.isEvent {
                    EventLines(game: game, big: true)
                } else {
                    scoreLine(game.away)
                    scoreLine(game.home)
                }
            }
            .frame(minWidth: z(240, min: 110), maxWidth: 420, alignment: .topLeading)

            if showsInfo {
                Rectangle().fill(Theme.raised).frame(width: 1)
                gameInfo
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private func scoreLine(_ team: Team) -> some View {
        HStack(spacing: z(12, min: 6)) {
            TeamBadge(abbr: team.abbr, logo: team.logo, size: z(50, min: 26))
            VStack(alignment: .leading, spacing: 2) {
                Text(tr(team.shortName))
                    .font(Theme.display(z(28, min: 15)))
                    .foregroundStyle(Theme.text)
                    .lineLimit(scale < 1 ? 1 : 2)
                    .minimumScaleFactor(0.7)
                if team.hasLongScore {
                    Text(tr(team.score))
                        .font(.system(size: z(20, min: 12), weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(game.scoreColor(team))
                }
                if !team.record.isEmpty {
                    Text(tr(team.record))
                        .font(.system(size: z(12, min: 10)))
                        .foregroundStyle(Theme.muted)
                }
            }
            Spacer(minLength: 12)
            if !team.hasLongScore {
                Text(tr(team.score))
                    .font(Theme.display(z(30, min: 16)))
                    .monospacedDigit()
                    .foregroundStyle(game.scoreColor(team))
            }
        }
    }

    /// Box score by period, venue and broadcasters: what fills the space beside the score.
    private var gameInfo: some View {
        VStack(alignment: .leading, spacing: z(14, min: 5)) {
            let periods = max(game.away.linescores.count, game.home.linescores.count)
            if !game.isEvent && periods > 0 {
                Grid(alignment: .trailing, horizontalSpacing: z(14, min: 8), verticalSpacing: z(8, min: 3)) {
                    GridRow {
                        Text("").gridColumnAlignment(.leading)
                        ForEach(0..<periods, id: \.self) { i in
                            Text(tr(periodLabel(i)))
                        }
                        Text("T")
                    }
                    .font(.system(size: z(11, min: 9), weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    ForEach([game.away, game.home], id: \.self) { team in
                        GridRow {
                            Text(tr(team.abbr))
                                .font(.system(size: z(13, min: 10), weight: .semibold))
                                .foregroundStyle(Theme.soft)
                                .gridColumnAlignment(.leading)
                            ForEach(0..<periods, id: \.self) { i in
                                Text(tr(i < team.linescores.count ? team.linescores[i] : "–"))
                            }
                            Text(tr(team.score))
                                .fontWeight(.bold)
                                .foregroundStyle(Theme.text)
                        }
                        .font(.system(size: z(14, min: 11)))
                        .monospacedDigit()
                        .foregroundStyle(Theme.soft)
                    }
                }
                .padding(z(14, min: 7))
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised.opacity(0.5)))
            }

            if !game.venue.isEmpty {
                Label(tr(game.venue), systemImage: "mappin.and.ellipse")
                    .font(.system(size: z(12, min: 10)))
                    .foregroundStyle(Theme.soft)
                    .lineLimit(scale < 1 ? 1 : 2)
            }
            if let start = game.start {
                Label(tr(start.formatted(date: .abbreviated, time: .shortened)), systemImage: "clock")
                    .font(.system(size: z(12, min: 10)))
                    .foregroundStyle(Theme.soft)
            }
            if !broadcasterLine.isEmpty {
                Label(tr(broadcasterLine.replacingOccurrences(of: "Broadcasters: ", with: "")), systemImage: "tv")
                    .font(.system(size: z(12, min: 10)))
                    .foregroundStyle(Theme.soft)
                    .lineLimit(scale < 1 ? 1 : 3)
            }
        }
    }

    /// Q1–Q4 for basketball and football, P1–P3 for hockey, H1–H2 for soccer, innings for baseball; OT after.
    private func periodLabel(_ i: Int) -> String {
        let n = i + 1
        switch game.league.sport {
        case .basketball where game.league.id.hasPrefix("ncaam"):
            return n <= 2 ? "\(n)H" : (n == 3 ? "OT" : "\(n - 2)OT")
        case .basketball, .football, .aussieRules, .lacrosse:
            return n <= 4 ? "Q\(n)" : (n == 5 ? "OT" : "\(n - 4)OT")
        case .hockey:
            return n <= 3 ? "P\(n)" : (n == 4 ? "OT" : "SO")
        case .soccer, .rugby:
            return n <= 2 ? "\(n)H" : "ET"
        default:
            return "\(n)"
        }
    }

    /// "Broadcasters: ABC · Canada: Sportsnet, TVA Sports", from ESPN and the official league schedules.
    private var broadcasterLine: String {
        var parts: [String] = []
        let confirmed = (model.extraBroadcasts[game.id] ?? []).filter(\.confirmed)
        let general = game.broadcasters + confirmed.filter { $0.country == nil }.map(\.name)
        var seen = Set<String>()
        let generalUnique = general.filter { seen.insert($0.lowercased()).inserted }
        if !generalUnique.isEmpty { parts.append(generalUnique.joined(separator: ", ")) }
        let byCountry = Dictionary(grouping: confirmed.filter { $0.country != nil }, by: { $0.country ?? "" })
        for country in byCountry.keys.sorted() {
            let names = byCountry[country]!.map(\.name).filter { seen.insert($0.lowercased()).inserted }
            if !names.isEmpty { parts.append("\(country): \(names.joined(separator: ", "))") }
        }
        return parts.isEmpty ? "" : "Broadcasters: " + parts.joined(separator: " · ")
    }

    private var statusLine: String {
        if game.isChannel { return "\(game.league.name.uppercased()) · CHANNEL" }
        switch game.state {
        case .live: return "\(game.league.name.uppercased()) · LIVE · \(game.statusText)"
        case .upcoming: return "\(game.league.name.uppercased()) · STARTS \(game.statusText)"
        case .finished: return "\(game.league.name.uppercased()) · \(game.statusText.uppercased())"
        }
    }
}

/// Lays items out left to right at their own width (between a minimum and maximum), wrapping onto new rows.
struct FlowLayout: Layout {
    var spacing: CGFloat = 10
    var minItemWidth: CGFloat = 0
    var maxItemWidth: CGFloat = .infinity
    /// Every item as tall as the tallest one (stream cards line up in neat rows).
    var uniformHeight = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 1000
        let frames = arrange(width: width, subviews: subviews)
        let height = frames.map(\.maxY).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrange(width: bounds.width, subviews: subviews)
        for (view, frame) in zip(subviews, frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [CGRect] {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        let sizes: [CGSize] = subviews.map { view in
            let ideal = view.sizeThatFits(.unspecified).width
            let w = min(width, min(maxItemWidth, max(minItemWidth, ideal)))
            return CGSize(width: w, height: view.sizeThatFits(ProposedViewSize(width: w, height: nil)).height)
        }
        let tallest = sizes.map(\.height).max() ?? 0
        for size in sizes {
            let w = size.width
            let h = uniformHeight ? tallest : size.height
            if x > 0 && x + w > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(x: x, y: y, width: w, height: h))
            x += w + spacing
            rowHeight = max(rowHeight, h)
        }
        return frames
    }
}
