import SwiftUI

/// A game: the mini player pinned at the top, the score, then every stream (4K, PPV for fights, then by country),
/// as a mini Live TV guide from the half hour before tip-off (3.97; drag sideways to move it along).
/// Tap a stream to play it in the mini player; tap it again, double-tap the player, or turn the phone sideways
/// for full screen.
struct IOSGameView: View {
    @Environment(AppModel.self) var model
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @AppStorage(Prefs.hideSD) private var hideSD = true
    @State private var showLocal = false
    @AppStorage(Prefs.showForeignStreams) private var showForeign = false
    @State private var search = ""
    @State private var folded: Set<String> = []
    /// 3.97: the mini guide: how far it's moved on (half hours), the width its timeline has, and a sideways drag.
    @State private var shift = 0
    /// The list's full width (measured); the timeline gets what the channel and the end columns leave.
    @State private var listWidth: CGFloat = 390
    private var area: CGFloat {
        max(listWidth - 32 - IOSGameGuideRow.channelWidth - (endSpec?.width ?? IOSGameGuideRow.chipsWidth)
            - IOSGameGuideRow.barWidth - 24, 56)
    }
    /// 3.119: Stats for nerds columns at the end of each row (Settings, on by default); off = the old chips.
    @AppStorage(Prefs.statsForNerds) private var statsForNerds = true
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private var endSpec: FeedColumns.Spec? {
        statsForNerds ? (horizontalSizeClass == .regular ? FeedColumns.tablet : FeedColumns.phone) : nil
    }
    @State private var dragFrom: Int?
    @State private var sideways: Bool?
    let gameID: String

    private var game: Game? { model.game(gameID) }
    @State private var memo = StreamSections.Memo()

    private var allStreams: [StreamMatch] {
        let all = model.matches[gameID] ?? []
        return hideSD ? all.filter { $0.quality != "SD" } : all
    }

    /// 4K, PPV for fights, the league's own channels, home-country broadcasters, other countries (StreamSections).
    private var listing: StreamSections.Result {
        guard let game else { return .empty }
        return memo.build(allStreams, league: game.league, search: search)
    }

    private var sections: [StreamSections.Section] { listing.sections }

    /// Everything showing, in on-screen order: what swiping up and down flips through while watching.
    private var streams: [StreamMatch] {
        sections.flatMap(\.streams) + (showForeign ? listing.foreign.flatMap(\.streams) : []) + (showLocal ? listing.extras : [])
    }
    private var lineup: [Channel] { streams.map(\.channel) }
    /// The stream in the pinned player, if it's one of this game's.
    private var previewID: Int? {
        guard let id = model.pinned?.channel.id, allStreams.contains(where: { $0.channel.id == id }) else { return nil }
        return id
    }

    var body: some View {
        TimelineView(QuietSchedule(every: 30, paused: model.behindFullScreen)) { context in
            page(now: context.date)
        }
        .background(PageBackground())
        .navigationTitle(tr(game?.league.name ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        // No back button or title bar, to save space: swipe from the left edge to go back.
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            // Opening a game plays its first stream in the pinned player (unless one of its streams is already
            // playing, or another stream is: 2.44, like the TVs' 2.37); after that, only tapping plays something else.
            // 3.103: opening a game plays nothing any more; a tap goes full screen.
        }
        .onChange(of: verticalSizeClass) {
            // Turning the phone sideways while one of this game's streams plays goes full screen.
            // 3.37: no slide up on top of the turn; full screen is simply there once the phone is sideways.
            if verticalSizeClass == .compact, previewID != nil, model.nowPlaying == nil {
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { fullScreen() }
            }
        }
    }

    private func page(now: Date) -> some View {
        let base = game.map { GameGuide.windowStart($0, now: now) } ?? GameGuide.halfHour(now)
        let start = base.addingTimeInterval(Double(shift) * GameGuide.step)
        let key = game.flatMap { GameGuide.key($0, streams: allStreams, guide: model.guide, start: base) }
        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 3.171 (Sunny): the score, while nothing plays in the player at the top.
                    if model.pinned == nil, let game {
                        IOSGameCard(game: game).frame(maxWidth: 420)
                    }
                    if let game, model.canAlert(game) {
                        Button { model.toggleAlert(game) } label: {
                            Label(tr(model.hasAlert(game.id) ? "Turn off start alert" : "Alert me when it starts"),
                                  systemImage: model.hasAlert(game.id) ? "bell.slash" : "bell")
                        }
                        .buttonStyle(.bordered)
                    }
                    // Only worth a filter when there are more than 10 streams (or one is already typed).
                    if allStreams.filter({ !$0.hidden }).count > 10 || !search.isEmpty {
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                            TextField("Filter", text: $search)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            if !search.isEmpty {
                                Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted) }
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 38)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
                    }
                    }

                    if !sections.isEmpty && horizontalSizeClass == .regular {
                        IOSGameGuideHeader(title: game?.start.map { "Tip-off \($0.formatted(date: .omitted, time: .shortened))" } ?? "",
                                           start: start, now: now, tipOff: game?.start, area: area, scrubbed: shift > 0,
                                           columns: endSpec) { shift = 0 }
                    }

                    if sections.isEmpty {
                        Text(tr(model.channels.isEmpty ? "Channels are still loading…"
                             : (search.isEmpty ? "No streams found for this game yet." : "No streams match \"\(search)\".")))
                            .foregroundStyle(Theme.muted)
                    }

                    ForEach(sections) { sectionView($0, start: start, now: now, key: key) }

                    // Foreign-language countries, folded into one group.
                    if !listing.foreign.isEmpty {
                        groupHeader("Foreign streams", count: listing.foreignCount, open: showForeign) { showForeign.toggle() }
                        if showForeign {
                            ForEach(listing.foreign) { sectionView($0, start: start, now: now, key: key) }
                        }
                    }

                    // Local stations and "usually on" guesses, at the very bottom.
                    if !listing.extras.isEmpty {
                        groupHeader("Local stations and likely channels", count: listing.extras.count, open: showLocal) { showLocal.toggle() }
                        if showLocal {
                            sectionView(StreamSections.Section(name: "Local and likely", streams: listing.extras), header: false,
                                        start: start, now: now, key: key)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 30)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { listWidth = $0 }
            }
            // Sideways drags move the guide along half an hour at a time; up and down drags are left to the list.
            .simultaneousGesture(DragGesture(minimumDistance: 12)
                .onChanged { v in
                    if sideways == nil {
                        sideways = abs(v.translation.width) > abs(v.translation.height)
                        dragFrom = shift
                    }
                    guard sideways == true, let from = dragFrom else { return }
                    let steps = Int((-v.translation.width / (area * GameGuide.step / GameGuide.span)).rounded())
                    let limit = GameGuide.maxShift(lineup, guide: model.guide, base: base)
                    let to = min(max(from + steps, 0), max(limit, from))
                    if to != shift { shift = to }
                }
                .onEnded { _ in sideways = nil; dragFrom = nil })
        }
    }

    /// header: false for a list already under its own heading (Local stations and likely channels).
    private func sectionView(_ section: StreamSections.Section, header: Bool = true, start: Date, now: Date,
                             key: Matcher.GameKey?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if header {
            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    if folded.contains(section.name) { folded.remove(section.name) } else { folded.insert(section.name) }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.caption2.bold())
                        .rotationEffect(.degrees(folded.contains(section.name) ? 0 : 90))
                    Text(tr(section.name.uppercased())).font(.caption.bold())
                    Text("\(section.streams.count)").font(.caption).opacity(0.7)
                    Spacer()
                }
                .foregroundStyle(Theme.muted)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            }
            if !header || !folded.contains(section.name) {
                LazyVStack(spacing: 4) {
                    ForEach(section.streams) { match in
                        // 3.124 (Sunny): on an iPhone each feed is a card; the sideways timeline was squeezed into
                        // slivers there. iPad keeps the timeline.
                        if horizontalSizeClass != .regular {
                            IOSFeedCard(match: match, playing: match.channel.id == previewID, now: now, gameKey: key)
                                .onTapGesture { tap(match) }
                                .contextMenu { CatchupButton(channel: match.channel); IOSWatchAlongsideButton(channel: match.channel, game: game) }
                        } else {
                        IOSGameGuideRow(match: match, quality: model.measuredQuality[match.channel.id] ?? match.quality,
                                        playing: match.channel.id == previewID, start: start, now: now, area: area, gameKey: key,
                                        columns: endSpec, nameQuality: match.quality)
                            .onTapGesture { tap(match) }
                            .contextMenu { CatchupButton(channel: match.channel); IOSWatchAlongsideButton(channel: match.channel, game: game) }
                        }
                    }
                }
            }
        }
    }

    private func groupHeader(_ title: String, count: Int, open: Bool, toggle: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { toggle() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .rotationEffect(.degrees(open ? 90 : 0))
                Text(tr(title)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Text("\(count)").font(.caption)
                Spacer()
            }
            .foregroundStyle(Theme.muted)
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Tap once to play it in the pinned player at the top, tap again for full screen.
    private func tap(_ match: StreamMatch) {
        guard let game else { return }
        model.pick(match.channel, gameTitle: game.title, lineup: lineup)
    }

    private func fullScreen() {
        guard let pinned = model.pinned, previewID != nil else { return }
        model.play(pinned.channel, gameTitle: pinned.gameTitle, lineup: pinned.lineup)
    }
}

/// One stream: name, category, why it matched, quality and frame rate.
struct IOSStreamRow: View {
    let match: StreamMatch
    let quality: String
    var frameRate: Double?
    var audio: String?
    var hdr: String?
    var previewing = false
    @ObservedObject private var stats = StreamStats.shared

    var body: some View {
        HStack(spacing: 12) {
            IOSChannelIcon(url: match.channel.icon, size: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(tr(match.channel.name))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(previewing ? Theme.accent : Theme.text)
                    .lineLimit(2)
                if !match.channel.categoryName.isEmpty {
                    Label(tr(match.channel.categoryName), systemImage: "folder")
                        .font(.caption)
                        .foregroundStyle(Theme.soft)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 4) {
                if !quality.isEmpty {
                    IOSBadge(text: quality, fill: quality == "4K" ? Theme.accent : Theme.raised,
                             color: quality == "4K" ? Theme.onAccent : Theme.soft)
                }
                if let hdr, !hdr.isEmpty { IOSBadge(text: hdr) }
                if let frameRate { IOSBadge(text: PlaybackController.fpsLabel(frameRate)) }
                if let audio, !audio.isEmpty { IOSBadge(text: audio) }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        // 3.103: the quality is the outline round the stream (green / amber / red), not a dot.
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(previewing ? Theme.accent : (stats.ratings[match.channel.id].map(ReliabilityDot.colour) ?? Color.clear), lineWidth: 2))
        .contentShape(Rectangle())
    }
}


/// 3.124 (Sunny): one of a game's feeds on an iPhone: the channel and its tags, what's on now with a progress bar (or
/// "not this game"), and what's known about the stream as small chips. Same as Android's PhoneFeedCard.
struct IOSFeedCard: View {
    @Environment(AppModel.self) var model
    @ObservedObject private var stats = StreamStats.shared
    let match: StreamMatch
    let playing: Bool
    let now: Date
    let gameKey: Matcher.GameKey?

    var body: some View {
        let id = match.channel.id
        let shown = ChannelName.split(match.channel.name)
        let p = model.guide[match.channel.epgID]?.first { $0.start <= now && $0.end > now }
        let other = p.map { p in gameKey.map { !Matcher.isGame(p.title, $0) } ?? false } ?? false
        let past = stats.measured[id]
        let res = model.measuredQuality[id] ?? past.flatMap { $0.resolution.isEmpty ? nil : $0.resolution }
        let fps = model.measuredFrameRate[id].flatMap { $0 >= 10 ? $0 : nil } ?? past.flatMap { $0.fps >= 10 ? $0.fps : nil }
        let hdr = model.measuredHDR[id].flatMap { $0.isEmpty ? nil : $0 } ?? past.flatMap { $0.hdr.isEmpty ? nil : $0.hdr }
        let audio = model.measuredAudio[id].flatMap { $0.isEmpty || $0 == StreamSections.noSound ? nil : $0 }
            ?? past.flatMap { $0.audio.isEmpty ? nil : $0.audio }
        var chips: [String] = []
        if let q = res ?? (match.quality.isEmpty ? nil : match.quality) { chips.append(q) }
        if let past, past.mbps > 0 { chips.append(String(format: "%.1f Mbps", past.mbps)) }
        if let fps { chips.append(FeedColumns.fps(fps, compact: false)) }
        if let hdr { chips.append(hdr) }
        if let audio { chips.append(audio) }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Text(tr(shown.name))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(playing ? Theme.accent : Theme.text)
                    .lineLimit(1)
                Spacer(minLength: 4)
                ForEach(shown.tags, id: \.self) { IOSBadge(text: $0) }
            }
            if let p {
                Text(tr(other ? "\(p.title) · not this game"
                     : "\(p.title) · \(p.start.formatted(date: .omitted, time: .shortened))–\(p.end.formatted(date: .omitted, time: .shortened))"))
                    .font(.footnote)
                    .foregroundStyle(other ? Theme.muted : Theme.soft)
                    .lineLimit(1)
                if !other {
                    let frac = min(max(now.timeIntervalSince(p.start) / max(p.end.timeIntervalSince(p.start), 1), 0), 1)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.raised)
                            Capsule().fill(LinearGradient(colors: [Theme.accent, Theme.accentPink], startPoint: .leading, endPoint: .trailing))
                                .frame(width: geo.size.width * frac)
                        }
                    }
                    .frame(height: 4)
                }
            } else {
                Text("No guide information").font(.footnote).foregroundStyle(Theme.muted)
            }
            HStack(spacing: 5) {
                ForEach(chips, id: \.self) { c in
                    IOSBadge(text: c, fill: c == "4K" ? Theme.accent.opacity(0.22) : Theme.raised,
                             color: c == "4K" ? Color(hex: 0xFFC59E) : Theme.soft)
                }
                if res == nil { Text("Not played yet").font(.caption2).foregroundStyle(Theme.muted) }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(playing ? Theme.accent : Theme.border, lineWidth: playing ? 2 : 1))
        .contentShape(Rectangle())
    }
}
