import SwiftUI

/// The EPG as a timeline, shown when the phone is turned sideways on a category: a channel column, then two and a
/// half hours of programmes laid out by time, coloured by sport (or the channel's own colour), with an orange line
/// at the current time and what's already been on a shade darker. Tap a row to play it (again for full screen).
/// Drag sideways to scrub through the schedule; "Now" brings it back.
struct IOSGuideTimeline: View {
    @EnvironmentObject var model: AppModel
    let channels: [Channel]
    let playingID: Int?
    let onTap: (Channel) -> Void

    private let channelWidth: CGFloat = 150
    private let rowHeight: CGFloat = 52
    private let span: TimeInterval = 150 * 60
    /// Each row draws this much more than the screen shows, so a drag only slides the strips along.
    private static let pad: TimeInterval = 3600

    /// Where the guide has been scrubbed to (nil = now). Kept as a time so it stays put as the clock moves on.
    @State private var scrubbed: Date?
    /// While dragging: where the drag started, the furthest it may go, and whether it's sideways (nil = not decided).
    @State private var dragFrom: Date?
    @State private var dragLimit: Date?
    @State private var sideways: Bool?

    var body: some View {
        TimelineView(QuietSchedule(every: 30, paused: model.behindFullScreen)) { context in
            let now = context.date
            let home = Self.windowStart(now)
            let at = max(scrubbed ?? home, home)
            // The strips are laid out from the half hour before `at` (they change only when that does) and slid
            // along by the rest, so a drag moves them without working anything out again.
            let base = Self.windowStart(at)
            GeometryReader { geo in
                let area = max(geo.size.width - channelWidth - 8, 200)
                let perSecond = area / span
                let slide = -CGFloat(at.timeIntervalSince(base)) * perSecond
                VStack(spacing: 0) {
                    header(at: at, base: base, now: now, home: home, area: area, slide: slide)
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(channels) { channel in
                                row(channel, base: base, now: now, area: area, slide: slide)
                                    .contentShape(Rectangle())
                                    .onTapGesture { onTap(channel) }
                            }
                        }
                        .padding(.bottom, 20)
                    }
                }
                .simultaneousGesture(scrub(home: home, at: at, perSecond: perSecond))
            }
        }
        .background(PageBackground())
    }

    /// The guide starts at the last half hour.
    static func windowStart(_ now: Date) -> Date {
        let t = now.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (t / 1800).rounded(.down) * 1800)
    }

    /// Sideways drags move the schedule with the finger; up and down drags are left to the list.
    private func scrub(home: Date, at: Date, perSecond: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { v in
                if sideways == nil {
                    sideways = abs(v.translation.width) > abs(v.translation.height)
                    if sideways == true {
                        dragFrom = at
                        dragLimit = latestStart(home: home)
                    }
                }
                guard sideways == true, let from = dragFrom else { return }
                let moved = -TimeInterval(v.translation.width / perSecond)
                let to = min(max(from.addingTimeInterval(moved), home), max(dragLimit ?? home, home))
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { scrubbed = to <= home ? nil : to }
            }
            .onEnded { _ in
                sideways = nil
                dragFrom = nil
                dragLimit = nil
            }
    }

    /// The furthest the guide can go: until its end reaches the last programme of these channels.
    private func latestStart(home: Date) -> Date {
        var last = home
        for c in channels {
            if let end = model.guide[c.epgID]?.last?.end, end > last { last = end }
        }
        return last.addingTimeInterval(-span)
    }

    private func header(at: Date, base: Date, now: Date, home: Date, area: CGFloat, slide: CGFloat) -> some View {
        let perSecond = area / span
        return HStack(spacing: 0) {
            HStack(spacing: 6) {
                if !Calendar.current.isDateInToday(at) {
                    Text(at.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.text)
                }
                if at > home {
                    Button {
                        scrubbed = nil
                    } label: {
                        Text("Now")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Theme.onAccent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Theme.accent))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.leading, 8)
            .frame(width: channelWidth + 8, height: 24, alignment: .leading)
            ZStack(alignment: .leading) {
                ForEach(0..<8, id: \.self) { i in
                    let t = base.addingTimeInterval(Double(i) * 1800)
                    Text(t.formatted(date: .omitted, time: .shortened))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.muted)
                        .offset(x: CGFloat(t.timeIntervalSince(base)) * perSecond + 4)
                }
            }
            .offset(x: slide)
            .frame(width: area, height: 24, alignment: .leading)
            .clipped()
        }
    }

    private func row(_ channel: Channel, base: Date, now: Date, area: CGFloat, slide: CGFloat) -> some View {
        let playing = channel.id == playingID
        return HStack(spacing: 8) {
            HStack(spacing: 8) {
                IOSChannelIcon(url: channel.icon, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(channel.name)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(playing ? Theme.accent : Theme.text)
                        .lineLimit(2)
                }
                ReliabilityDot(channelID: channel.id, size: 7, bare: true)
            }
            .frame(width: channelWidth, alignment: .leading)
            .padding(.leading, 8)
            .padding(.vertical, 2)
            // What's playing: an orange outline on its channel and the show on now (2.21, like the TVs).
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(playing ? Theme.accent : .clear, lineWidth: 2))

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6).fill(Theme.card)
                // Equatable: while dragging only `slide` changes, so the strip isn't laid out again.
                IOSGuideStrip(channel: channel, playing: playing, base: base, now: now,
                              width: area * CGFloat((span + Self.pad) / span), perSecond: area / span,
                              rowHeight: rowHeight)
                    .equatable()
                    .offset(x: slide)
            }
            .frame(width: area, height: rowHeight, alignment: .leading)
            .clipped()
        }
    }
}

/// One channel's programmes from `base`, a little wider than the screen, with the now line and past shading.
private struct IOSGuideStrip: View, Equatable {
    @EnvironmentObject var model: AppModel
    let channel: Channel
    let playing: Bool
    let base: Date
    let now: Date
    let width: CGFloat
    let perSecond: CGFloat
    let rowHeight: CGFloat
    /// 3.97 (game screen mini guide): which programmes are this game; the rest are dulled and marked "not this game".
    var gameKey: Matcher.GameKey? = nil

    static func == (a: Self, b: Self) -> Bool {
        a.channel.id == b.channel.id && a.channel.epgID == b.channel.epgID && a.playing == b.playing
            && a.base == b.base && a.now == b.now && a.width == b.width && a.rowHeight == b.rowHeight
            && a.gameKey?.game.id == b.gameKey?.game.id
    }

    private func x(_ date: Date) -> CGFloat { CGFloat(date.timeIntervalSince(base)) * perSecond }

    var body: some View {
        let end = base.addingTimeInterval(TimeInterval(width / perSecond))
        let programmes = Array((model.guide[channel.epgID] ?? []).overlapping(base, end))
        ZStack(alignment: .leading) {
            // The current time, when it's in view. 3.124 (Sunny): behind the programmes, so it never cuts a title.
            if now >= base && now <= end {
                Rectangle().fill(Theme.accent).frame(width: 2).offset(x: x(now))
            }
            ForEach(programmes, id: \.self) { p in
                let from = max(x(p.start), 0)
                let to = min(x(p.end), width)
                cell(p, width: max(to - from - 2, 2), from: from)
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(playing && p.start <= now && p.end > now ? Theme.accent : .clear, lineWidth: 2))
                    .offset(x: from)
            }
        }
        .frame(width: width, height: rowHeight, alignment: .leading)
    }

    private func cell(_ p: Programme, width: CGFloat, from: CGFloat) -> some View {
        let colour = GuideColour.fill(title: p.title, channel: channel, games: model.games)
        // 3.97: on the game screen, shows that aren't this game never pop out as live.
        let other = gameKey.map { !Matcher.isGame(p.title, $0) } ?? false
        let raw = GuideColour.Timing(p, now: now)
        let timing: GuideColour.Timing = other && raw == .live ? .upcoming : raw
        // The part of the live show that's already been on is darker.
        let past = timing == .live ? min(max(x(now) - from, 0), width) : 0
        return ZStack(alignment: .leading) {
            GuideColour.shaded(colour, timing)
            Rectangle().fill(Color.black.opacity(0.22)).frame(width: past)
            Rectangle().fill(Theme.accent).frame(width: past, height: 3)   // 3.124: how far the live show has got
                .frame(maxHeight: .infinity, alignment: .bottom)
            VStack(alignment: .leading, spacing: 1) {
                Text(p.title.isEmpty ? "Untitled" : p.title)
                    .font(.caption.weight(timing == .live ? .bold : .medium))
                    .foregroundStyle(timing.title)
                    .lineLimit(2)
                Text(other ? "\(p.start.formatted(date: .omitted, time: .shortened)) · not this game"
                     : "\(p.start.formatted(date: .omitted, time: .shortened)) – \(p.end.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(timing.detail)
                    .lineLimit(1)
            }
            .padding(.horizontal, 6)
        }
        .frame(width: width, height: rowHeight)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(timing.edge, lineWidth: 1))
    }
}

/// 3.97 (Sunny): the game screen as a mini Live TV guide. The time bar over its streams, shaded from tip-off on.
struct IOSGameGuideHeader: View {
    let title: String
    let start: Date
    let now: Date
    let tipOff: Date?
    let area: CGFloat
    let scrubbed: Bool
    /// 3.119: Stats for nerds: the column names over the rows' columns.
    var columns: FeedColumns.Spec? = nil
    let onNow: () -> Void

    var body: some View {
        let perSecond = area / GameGuide.span
        HStack(spacing: 8) {
            Color.clear.frame(width: IOSGameGuideRow.barWidth)
            HStack(spacing: 6) {
                Text(title).font(.caption2.weight(.semibold)).foregroundStyle(Theme.muted).lineLimit(1)
                if scrubbed {
                    Button(action: onNow) {
                        Text("Back")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Theme.onAccent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Theme.accent))
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(width: IOSGameGuideRow.channelWidth, height: 24, alignment: .leading)
            ZStack(alignment: .leading) {
                if let tipOff, tipOff < start.addingTimeInterval(GameGuide.span) {
                    let from = max(tipOff, start)
                    RoundedRectangle(cornerRadius: 5).fill(Theme.matchBG)
                        .frame(width: start.addingTimeInterval(GameGuide.span).timeIntervalSince(from) * perSecond, height: 22)
                        .offset(x: from.timeIntervalSince(start) * perSecond)
                }
                // 3.124 (Sunny): on a narrow guide only every other half hour is labelled, so times never run together.
                let every = GameGuide.step * perSecond < 64 ? 2 : 1
                ForEach(Array(stride(from: 0, to: 5, by: every)), id: \.self) { i in
                    let t = start.addingTimeInterval(Double(i) * GameGuide.step)
                    Text(t.formatted(date: .omitted, time: .shortened))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.muted)
                        .fixedSize()
                        .offset(x: CGFloat(i) * GameGuide.step * perSecond + 4)
                }
            }
            .frame(width: area, height: 24, alignment: .leading)
            .clipped()
            if let columns { FeedColumnsHeader(spec: columns).frame(height: 24) }
        }
    }
}

/// 3.97: one of a game's streams in its mini guide: logo, name and the stream's tags, then its programmes by time.
struct IOSGameGuideRow: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var stats = StreamStats.shared
    static let channelWidth: CGFloat = 112
    /// 3.107: the tags sit at the end of the row, stacked 2 x 2.
    static let chipsWidth: CGFloat = 84
    static let barWidth: CGFloat = 4
    let match: StreamMatch
    let quality: String
    let playing: Bool
    let start: Date
    let now: Date
    let area: CGFloat
    let gameKey: Matcher.GameKey?
    /// 3.119: Stats for nerds on: plain RES / MBPS / FPS / HDR / AUDIO columns instead of the chips.
    var columns: FeedColumns.Spec? = nil
    /// 3.119: the resolution the stream's name says (greyed in the columns until it has played).
    var nameQuality = ""
    private let rowHeight: CGFloat = 52

    var body: some View {
        let id = match.channel.id
        HStack(spacing: 8) {
            // 3.109: the quality (green / amber / red) is a thin bar outside the channel, just left of it.
            RoundedRectangle(cornerRadius: 2).fill(stats.ratings[id].map(ReliabilityDot.colour) ?? Color.clear).frame(width: Self.barWidth)
            HStack(spacing: 6) {
                IOSChannelIcon(url: match.channel.icon, size: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(match.channel.name)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(playing ? Theme.accent : Theme.text)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 6)
            .frame(width: Self.channelWidth, height: rowHeight, alignment: .leading)
            .clipped()
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(playing ? Theme.accent : Color.clear, lineWidth: 2))

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6).fill(Theme.card)
                if model.guide[match.channel.epgID]?.isEmpty ?? true {
                    Text("No guide information").font(.caption2).foregroundStyle(Theme.muted).padding(.horizontal, 8)
                } else {
                    IOSGuideStrip(channel: match.channel, playing: playing, base: start, now: now, width: area,
                                  perSecond: area / GameGuide.span, rowHeight: rowHeight, gameKey: gameKey)
                        .equatable()
                }
            }
            .frame(width: area, height: rowHeight, alignment: .leading)
            .clipped()

            if let columns {
                FeedColumnsRow(channelID: id, nameQuality: nameQuality,
                               live: playing ? IOSPlayback.shared.live : nil, spec: columns)
                    .frame(height: rowHeight)
            } else {
                chips
                    .frame(width: Self.chipsWidth, height: rowHeight, alignment: .leading)
            }
        }
        .contentShape(Rectangle())
    }

    /// 3.107: quality, frame rate and sound stacked 2 x 2 at the end of the row.
    private var chips: some View {
        let id = match.channel.id
        var list: [(String, Bool)] = []
        if !quality.isEmpty { list.append((quality, quality == "4K")) }
        if let fps = model.measuredFrameRate[id] { list.append((PlaybackController.fpsLabel(fps), false)) }
        if let audio = model.measuredAudio[id], !audio.isEmpty { list.append((audio, false)) }
        if let hdr = model.measuredHDR[id], !hdr.isEmpty { list.append((hdr, false)) }
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(stride(from: 0, to: list.count, by: 2)), id: \.self) { i in
                HStack(spacing: 3) {
                    ForEach(Array(list[i..<min(i + 2, list.count)].enumerated()), id: \.offset) { _, c in
                        IOSBadge(text: c.0, fill: c.1 ? Theme.accent : Theme.raised, color: c.1 ? Theme.onAccent : Theme.soft)
                    }
                }
            }
        }
        .fixedSize()
    }
}
