import SwiftUI

/// The EPG's colours (all Apple apps): a shade per sport, worked out from a programme's title, a team playing
/// today, the channel's name or its category; anything else gets its channel's own colour (the same each time).
enum GuideColour {
    /// A shade per sport as RGB hex (white text reads on all of them).
    static func fillHex(_ sport: Sport) -> UInt32 {
        switch sport {
        case .basketball: return 0x8A4214
        case .hockey: return 0x22508F
        case .football: return 0x267040
        case .soccer: return 0x177375
        case .motorsport: return 0x8A2532
        case .cricket: return 0x75600F
        case .baseball: return 0x76305A
        case .fighting: return 0x6A4A2E
        case .tennis: return 0x557018
        case .golf: return 0x3A6430
        case .rugby: return 0x52408A
        case .aussieRules: return 0x7A5016
        case .lacrosse: return 0x2E5F7A
        case .pickleball: return 0x687A16
        }
    }

    static func fill(_ sport: Sport) -> Color { Color(hex: fillHex(sport)) }

    /// Pure-Swift luminance greyscale (3.75: avoids a CoreImage `.grayscale(1)` GPU filter pass on every ended EPG cell).
    static func greyHex(_ hex: UInt32) -> UInt32 {
        let r = (hex >> 16) & 0xFF
        let g = (hex >> 8) & 0xFF
        let b = hex & 0xFF
        let l = (r * 77 + g * 150 + b * 29) >> 8
        return (l << 16) | (l << 8) | l
    }

    /// Where a programme is against now (3.41, Sunny): what's on now pops out (full colour, a light edge, white
    /// title); what is still to come is dulled toward the card colour; what has ended stays a full block in
    /// greyscale (3.42), so it doesn't read as empty space. Same as Android.
    enum Timing {
        case ended, live, upcoming
        init(_ p: Programme, now: Date) {
            self = p.end <= now ? .ended : p.start <= now ? .live : .upcoming
        }
        /// How much of the sport colour shows over `Theme.card`.
        var strength: Double { self == .upcoming ? 0.32 : self == .ended ? 0.45 : 1 }   // 3.124: ended = grey mixed 45% into the card, so its text reads
        var title: Color { self == .live ? .white : self == .ended ? Theme.soft : Theme.soft.opacity(0.75) }
        var detail: Color { self == .live ? .white : self == .ended ? Theme.muted : Theme.muted.opacity(0.8) }
        var edge: Color { self == .live ? Color.white.opacity(0.45) : .clear }
    }

    /// A programme's block colour: single pre-blended fill (3.87: avoids a 2-layer alpha-composited ZStack on every EPG cell).
    static func shadedHex(_ hex: UInt32, _ t: Timing) -> Color {
        let base = t == .ended ? greyHex(hex) : hex
        let alpha = Theme.backdropActive ? t.strength * 0.62 : t.strength
        if Theme.backdropActive {
            return Color(hex: base).opacity(alpha)
        }
        // Blend over Theme.card (#161527) in RGB so each EPG cell draws ONE opaque layer instead of two.
        let r = Double((base >> 16) & 0xFF) * alpha + 0x16 * (1 - alpha)
        let g = Double((base >> 8) & 0xFF) * alpha + 0x15 * (1 - alpha)
        let b = Double(base & 0xFF) * alpha + 0x27 * (1 - alpha)
        return Color(red: r / 255, green: g / 255, blue: b / 255)
    }

    /// A programme's block colour: the sport colour, dulled unless it's on now.
    static func shaded(_ colour: Color, _ t: Timing) -> some View {
        ZStack { Theme.card; colour.opacity(Theme.backdropActive ? t.strength * 0.62 : t.strength).grayscale(t == .ended ? 1 : 0) }
    }

    /// Channels whose sport can't be told still get a colour of their own (the same one every time), like UHF.
    private static let channelFills: [UInt32] = [0x5B3A8C, 0x2C5D8A, 0x7A3B5E, 0x2F6F6A, 0x6E5320, 0x3E5C2E, 0x803A2A, 0x46508A]
    @MainActor private static var fillCache: [String: UInt32] = [:]
    @MainActor private static var fillCacheGamesCount = -1

    @MainActor static func fillHex(title: String, channel: Channel, games: [Game]) -> UInt32 {
        if fillCacheGamesCount != games.count {
            fillCache.removeAll(keepingCapacity: true)
            fillCacheGamesCount = games.count
        }
        let key = "\(channel.id)|\(title)"
        if let hit = fillCache[key] { return hit }
        let hex: UInt32
        if let s = sport(title: title, channel: channel, games: games) {
            hex = fillHex(s)
        } else {
            var h: UInt32 = 5381
            for b in channel.name.utf8 { h = (h &* 33) &+ UInt32(b) }
            hex = channelFills[Int(h % UInt32(channelFills.count))]
        }
        if fillCache.count < 4000 { fillCache[key] = hex }
        return hex
    }

    @MainActor static func fill(title: String, channel: Channel, games: [Game]) -> Color {
        Color(hex: fillHex(title: title, channel: channel, games: games))
    }

    private static let words: [(Sport, [String])] = [
        (.basketball, ["nba", "wnba", "basketball", "ncaab", "euroleague", "march madness"]),
        (.hockey, ["nhl", "hockey", "hockey night", "ahl", "ohl", "whl", "khl", "stanley cup"]),
        (.football, ["nfl", "cfl", "ncaaf", "college football", "super bowl", "redzone", "red zone", "grey cup"]),
        (.baseball, ["mlb", "baseball", "world series"]),
        (.soccer, ["soccer", "epl", "premier league", "champions league", "europa league", "conference league", "la liga",
                   "laliga", "serie a", "bundesliga", "ligue 1", "mls", "uefa", "fifa", "fa cup", "world cup", "eredivisie"]),
        (.fighting, ["ufc", "boxing", "mma", "wwe", "aew", "pfl", "fight night"]),
        (.tennis, ["tennis", "atp", "wta", "wimbledon"]),
        (.motorsport, ["f1", "formula 1", "formula one", "nascar", "indycar", "motogp", "grand prix", "motorsport"]),
        (.golf, ["golf", "pga", "lpga"]),
        (.rugby, ["rugby", "six nations", "urc"]),
        (.aussieRules, ["afl"]),
        (.lacrosse, ["lacrosse", "nll", "pll"]),
        (.cricket, ["cricket", "ipl", "bbl", "t20", "odi", "test match", "psl"]),
        (.pickleball, ["pickleball", "ppa"])
    ]

    @MainActor private static var cache: [String: Sport?] = [:]

    /// The sport a programme is about: from its title (league or sport words, or a team playing today), else the
    /// channel's name ("NBA TV"), else the channel's category ("USA | NHL").
    @MainActor static func sport(title: String, channel: Channel, games: [Game]) -> Sport? {
        if let hit = guess(title) { return hit }
        if let hit = team(title, games: games) { return hit }
        if let hit = guess(channel.name) { return hit }
        return guess(channel.categoryName)
    }

    @MainActor private static var teams: [String: Sport] = [:]
    @MainActor private static var teamsFrom = -1
    @MainActor private static var teamCache: [String: Sport?] = [:]

    /// Team names from the scoreboard ("raptors", "toronto raptors") and their sport; a nickname two sports share
    /// ("kings", "panthers") is left out.
    @MainActor private static func team(_ title: String, games: [Game]) -> Sport? {
        if teamsFrom != games.count {
            var map: [String: Sport] = [:]
            var clash: Set<String> = []
            for g in games where !g.isEvent {
                for t in [g.away, g.home] {
                    for n in [t.name, t.nickname, t.shortName] {
                        let key = normalized(n).trimmingCharacters(in: .whitespaces)
                        guard key.count >= 4 else { continue }
                        if let had = map[key], had != g.league.sport { clash.insert(key) }
                        map[key] = g.league.sport
                    }
                }
            }
            for k in clash { map[k] = nil }
            teams = map
            teamsFrom = games.count
            teamCache = [:]
        }
        if let hit = teamCache[title] { return hit }
        let clean = normalized(title)
        let found = teams.first { clean.contains(" \($0.key) ") }?.value
        if teamCache.count > 4000 { teamCache.removeAll() }
        teamCache[title] = found
        return found
    }

    /// Lower case, letters and digits only, single spaces, with a space at each end (so whole words match).
    private static func normalized(_ text: String) -> String {
        let letters = String(text.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " })
        return " " + letters.split(separator: " ").joined(separator: " ") + " "
    }

    @MainActor private static func guess(_ text: String) -> Sport? {
        if let hit = cache[text] { return hit }
        let clean = normalized(text)
        let found = words.first { entry in entry.1.contains { clean.contains(" \($0) ") } }?.0
        if cache.count > 4000 { cache.removeAll() }
        cache[text] = found
        return found
    }

}

/// 3.97 (Sunny): the game screen as a mini Live TV guide of the game's streams. Same rules as Android
/// (`Guide.gameWindowStart`, `rememberGameMarks` in Epg.kt).
enum GameGuide {
    static let span: TimeInterval = 150 * 60
    static let step: TimeInterval = 1800

    static func halfHour(_ d: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (d.timeIntervalSinceReferenceDate / step).rounded(.down) * step)
    }

    /// Where the mini guide starts: the half hour before tip-off, so the pre-game and the game are in view; once the
    /// game has run past most of that window, an hour before now instead.
    static func windowStart(_ game: Game, now: Date) -> Date {
        guard let tip = game.start else { return halfHour(now) }
        // 3.103: once the game is on, the window starts at its half hour, so what ended before it is gone.
        let s = now >= tip ? halfHour(tip) : halfHour(tip.addingTimeInterval(-step))
        return now < s.addingTimeInterval(span - step) ? s : halfHour(now).addingTimeInterval(-2 * step)
    }

    /// What tells this game's programmes apart from the rest on its streams, or nil (nothing dulled) when no stream's
    /// guide names the game in this window: a channel-type "game" like RedZone, or a guide that only says
    /// "NBA Basketball".
    static func key(_ game: Game, streams: [StreamMatch], guide: [String: [Programme]], start: Date) -> Matcher.GameKey? {
        let key = Matcher.key(for: game, now: start)
        let end = start.addingTimeInterval(span * 2)
        let named = streams.contains { m in
            (guide[m.channel.epgID] ?? []).contains { $0.end > start && $0.start < end && Matcher.isGame($0.title, key) }
        }
        return named ? key : nil
    }

    /// How far right it scrubs: until the window's end reaches the last programme of these channels (half hours, up to 12).
    static func maxShift(_ channels: [Channel], guide: [String: [Programme]], base: Date) -> Int {
        let last = channels.compactMap { guide[$0.epgID]?.last?.end }.max() ?? base
        return min(12, max(0, Int(last.timeIntervalSince(base.addingTimeInterval(span)) / step) + 1))
    }
}
