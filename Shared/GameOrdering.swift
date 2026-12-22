import Foundation

/// Shared by the Apple TV and iPhone/iPad apps.
extension Game {
    /// "LIVE · Q3 4:12", "STARTS 7:30 PM" or "FINAL", like the Mac cards.
    var headerText: String {
        if isChannel { return "CHANNEL" }
        switch state {
        case .live: return "LIVE · \(statusText)"
        case .upcoming: return "STARTS \(startText)"
        case .finished: return statusText.uppercased()
        }
    }

    var startText: String {
        guard let start else { return statusText }
        // 3.124: a plain space before AM/PM (the system's narrow one looked like "11:28PM" on Apple TV cards).
        return (Calendar.current.isDateInToday(start)
            ? start.formatted(date: .omitted, time: .shortened)
            : start.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }
}

/// Favourites first, then sports with games today, then the rest, each in your saved order, without hidden ones.
@MainActor
func orderedSports(model: AppModel) -> [Sport] {
    let defaults = UserDefaults.standard
    let hidden = Sport.hidden(defaults.string(forKey: Prefs.hiddenSports) ?? "")
    let favs = Set((defaults.string(forKey: Prefs.favoriteSports) ?? "")
        .split(separator: ",").compactMap { Sport(rawValue: String($0)) })
    let order = Sport.ordered(defaults.string(forKey: Prefs.sportOrder) ?? "").filter { !hidden.contains($0) }
    // Favourites first, then sports with live games, then ones with games still to come, then finished-only,
    // then no games. Within each, your own order.
    func rank(_ s: Sport) -> Int {
        if favs.contains(s) { return 0 }
        let games = model.games(for: s)
        if games.contains(where: { $0.state == .live }) { return 1 }
        if games.contains(where: { $0.state == .upcoming }) { return 2 }
        return games.isEmpty ? 4 : 3
    }
    return order.enumerated()
        .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
        .map(\.element)
}

/// How wide score cards need to be so every team name and score in these games fits on one line. Pass all of a
/// sport's games so the sport's cards all share one width. `charWidth` is the average width of a letter in the
/// card's team-name font; `fixed` covers the logo, padding and gaps.
func cardWidth(for games: [Game], charWidth: Double, fixed: Double, minimum: Double, maximum: Double) -> Double {
    var longest = 0
    for g in games {
        if g.isEvent && !g.hasSides {
            longest = max(longest, min(g.eventTitle.count, 36))
            continue
        }
        for t in [g.away, g.home] {
            let name = (t.shortName.isEmpty ? t.name : t.shortName).count
            // A long score sits under the name; a short one sits beside it.
            longest = max(longest, t.hasLongScore ? max(name, t.score.count) : name + t.score.count + 2)
        }
        longest = max(longest, Int(Double(g.headerText.count + g.league.name.count) * 0.75))
    }
    return min(max(fixed + Double(longest) * charWidth, minimum), maximum)
}

extension Team {
    /// Scores that don't fit beside a name (cricket: "322/7 (83 ov)") go on their own line under it.
    var hasLongScore: Bool { score.count > 4 }
}

/// 3.124 (Sunny): score cards in order of start time; finished games stay where they were instead of moving to the
/// end. Games that started together: the live one nearer its end first.
func sortedGames(_ games: [Game]) -> [Game] {
    games.sorted { a, b in
        let sa = a.start ?? .distantFuture, sb = b.start ?? .distantFuture
        if sa != sb { return sa < sb }
        if a.state == .live, b.state == .live, let order = liveOrder(a, b) { return order }
        return false
    }
}

/// Two live games: the one nearer its end first. Games without a known progress go after those with one. nil: a tie.
func liveOrder(_ a: Game, _ b: Game) -> Bool? {
    switch (a.progress >= 0, b.progress >= 0) {
    case (true, false): return true
    case (false, true): return false
    case (true, true) where abs(a.progress - b.progress) > 0.001: return a.progress > b.progress
    default: return nil
    }
}

/// How far through a game is, from ESPN's period and clock (see Game.progress). -1 when the sport isn't known.
enum GameProgress {
    static func of(path: String, period: Int, clock: Double, detail: String) -> Double {
        guard period > 0 else { return -1 }
        let lower = detail.lowercased()
        if path.hasPrefix("baseball") {
            // Innings: top, middle, bottom, end.
            let half = lower.hasPrefix("bot") || lower.hasPrefix("mid") ? 0.5 : lower.hasPrefix("end") ? 1.0 : 0.0
            return (Double(period - 1) + half) / 9
        }
        if path.hasPrefix("soccer") {
            // The clock counts up (seconds played); halftime shows 45 minutes.
            let played = max(clock, Double(period - 1) * 2700)
            return played / 5400
        }
        let shape: (periods: Int, seconds: Double)?
        switch true {
        case path.hasSuffix("/nba"): shape = (4, 720)
        case path.hasSuffix("/wnba"), path.hasSuffix("womens-college-basketball"): shape = (4, 600)
        case path.hasSuffix("mens-college-basketball"): shape = (2, 1200)
        case path.hasPrefix("football"): shape = (4, 900)
        case path.hasPrefix("hockey"): shape = (3, 1200)
        default: shape = nil
        }
        guard let shape else { return -1 }
        if period > shape.periods { return 1 + Double(period - shape.periods) * 0.01 + (1 - min(max(clock, 0), shape.seconds) / shape.seconds) * 0.01 }
        let left = min(max(clock, 0), shape.seconds)
        return (Double(period - 1) * shape.seconds + shape.seconds - left) / (Double(shape.periods) * shape.seconds)
    }
}

extension Array where Element == StreamMatch {
    /// The stream a game screen starts with: the first one that isn't 4K (those are often a different picture or
    /// hard on the connection), or the first if they're all 4K. 4K here means any sign of it: the channel's name,
    /// its category, its quality label, or the resolution seen when it last played.
    func firstToPlay(_ measured: [Int: String]) -> StreamMatch? {
        first { !$0.looksUHD(measured) } ?? first
    }
}

/// The sport Home opens on (no Live Now page): a favourite sport with something live, else any sport with something
/// live, else the first sport with games today, else the first sport.
@MainActor func startingSport(model: AppModel) -> Sport? {
    let sports = orderedSports(model: model)
    let favs = Set((UserDefaults.standard.string(forKey: Prefs.favoriteSports) ?? "")
        .split(separator: ",").compactMap { Sport(rawValue: String($0)) })
    func live(_ s: Sport) -> Bool { model.games(for: s).contains { $0.state == .live } }
    return sports.first { favs.contains($0) && live($0) }
        ?? sports.first(where: live)
        ?? sports.first { !model.games(for: $0).isEmpty }
        ?? sports.first
}

/// Home's folds. (No "Later today" on the Apple apps since 2.2: it's an Android Lite mode option.)
enum HomeFolds {
    /// While an NFL game is live, a RedZone card at the top of Football / NFL (2.41: opens a game screen).
    @MainActor static func redZone(model: AppModel, sport: Sport?) -> Game? {
        guard model.homeDay == 0, sport == .football, model.games.contains(where: { $0.league.id == "nfl" && $0.state == .live }) else { return nil }
        return model.redZoneGame
    }
}

/// A sport with no live scores today but channels or shows in the guide (pickleball): shown as channels.
@MainActor
func isChannelSport(_ sport: Sport, model: AppModel) -> Bool {
    let games = model.games(for: sport)
    return !games.isEmpty && games.allSatisfy { $0.id.hasPrefix("guide-") }
}

/// A channel sport's games for its channel list: the sport's own channels, and shows on now. A show later today is
/// left out, because the list shows what each channel has on now (2.74: a boxing show at 9 put a channel showing
/// MotoGP under Fighting at 1).
@MainActor
func channelSportGames(_ sport: Sport, model: AppModel) -> [Game] {
    let now = Date()
    return model.games(for: sport).filter { $0.isChannel || ($0.start ?? .distantFuture) <= now }
}

/// A channel sport's channels (its own channels and today's shows), under the category each comes from, the sport's
/// own channels first.
@MainActor
func channelSportGroups(_ sport: Sport, model: AppModel) -> [(category: String, channels: [Channel])] {
    var seen = Set<Int>()
    let name = sport.rawValue.lowercased()
    let all = channelSportGames(sport, model: model).flatMap { model.matches[$0.id] ?? [] }.map(\.channel)
        .filter { seen.insert($0.id).inserted }
        .sorted { a, b in
            let ao = a.name.lowercased().contains(name), bo = b.name.lowercased().contains(name)
            return ao != bo ? ao : a.name < b.name
        }
    var order: [String] = []
    var groups: [String: [Channel]] = [:]
    for c in all {
        let key = c.categoryName.isEmpty ? "Other" : c.categoryName
        if groups[key] == nil { order.append(key) }
        groups[key, default: []].append(c)
    }
    return order.map { ($0, groups[$0] ?? []) }
}

/// Groups consecutive sections into rows (2.43): sections with fewer items than a row holds share one while they
/// fit; a section that fills a row (or more) stays on its own.
func packRows<T>(_ sections: [T], columns: Int, size: (T) -> Int) -> [[T]] {
    var out: [[T]] = []
    var used = 0
    for s in sections {
        let n = size(s)
        if n < columns, !out.isEmpty, used > 0, used + n <= columns {
            out[out.count - 1].append(s); used += n
        } else {
            out.append([s]); used = n < columns ? n : 0
        }
    }
    return out
}

/// Hide a league from Home (2.43): switched off like one turned off in Settings; Settings › Sports brings it back.
@MainActor func hideLeague(_ league: League, model: AppModel) {
    var set = League.hidden(UserDefaults.standard.string(forKey: Prefs.hiddenLeagues) ?? "")
    set.insert(league.id)
    UserDefaults.standard.set(League.all.filter { set.contains($0.id) }.map(\.id).joined(separator: ","), forKey: Prefs.hiddenLeagues)
    model.sportsChanged()
    model.notice = "\(league.name) is hidden. Settings › Sports brings it back."
}

/// The Mac's "league" id for a sport's Finished chip (2.45): its finished games, out of the other lists.
let finishedLeagueID = "finished"
