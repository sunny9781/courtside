import Foundation

struct XtreamCredentials: Codable, Equatable, Identifiable {
    var server: String
    var username: String
    var password: String
    /// 2.96: "m3u" for an M3U playlist account (nil = Xtream Codes). For those, `server` holds the playlist
    /// address, `username` is "m3u", `password` is empty and `guide` is the optional XMLTV guide address.
    var kind: String? = nil
    var guide: String? = nil

    /// An M3U playlist login (2.96). Its addresses often contain a login too, so never log or share them.
    static func m3u(playlist: String, guide: String?) -> XtreamCredentials {
        func clean(_ s: String) -> String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty || t.contains("://") ? t : "http://" + t
        }
        let g = clean(guide ?? "")
        return XtreamCredentials(server: clean(playlist), username: "m3u", password: "", kind: "m3u",
                                 guide: g.isEmpty ? nil : g)
    }

    var isM3U: Bool { kind == "m3u" }

    /// 3.44: a Stalker portal (MAC) login: `server` = portal address, `username` = the box's MAC (normalised), no
    /// password. The MAC is the login, so never log or share it. All the portal code is in Stalker.swift.
    static func stalker(portal: String, mac: String) -> XtreamCredentials {
        let p = portal.trimmingCharacters(in: .whitespacesAndNewlines)
        return XtreamCredentials(server: p.isEmpty || p.contains("://") ? p : "http://" + p,
                                 username: Stalker.normalMac(mac) ?? mac.trimmingCharacters(in: .whitespaces).uppercased(),
                                 password: "", kind: Stalker.kind)
    }

    var isStalker: Bool { kind == Stalker.kind }

    /// M3U playlists and Stalker portals don't report a connection count or plan limit.
    var noConnectionCount: Bool { isM3U || isStalker }

    /// One per provider account (server + username), for lists.
    var id: String { server + "|" + username }

    /// Same provider account (the password may differ).
    func sameAccount(as other: XtreamCredentials?) -> Bool {
        guard let other else { return false }
        return server == other.server && username == other.username
    }

    /// "example.com" from "http://example.com:8080", for the accounts list.
    var host: String {
        URL(string: server.contains("://") ? server : "http://" + server)?.host ?? server
    }

    /// For the accounts list: "example.com" (Xtream, with the username beside it) or "M3U · example.com".
    var label: String { isM3U ? "M3U · " + host : isStalker ? "Portal · " + host : host }

    /// 3.34 account panels: the panel's name (the username, or the playlist's host) and its type.
    var title: String { isM3U || isStalker ? host : username }
    var kindName: String { isM3U ? "M3U playlist" : isStalker ? "Stalker portal (MAC)" : "Xtream Codes" }
}

/// The login forms' choice (3.44 adds the Stalker portal to Xtream Codes and M3U).
enum LoginKind: String, CaseIterable, Identifiable {
    case xtream, m3u, portal
    var id: String { rawValue }
    /// Short, for the forms' pickers.
    var title: String {
        switch self {
        case .xtream: return "Xtream Codes"
        case .m3u: return "M3U playlist"
        case .portal: return "Stalker portal"
        }
    }
    static func of(_ c: XtreamCredentials) -> LoginKind { c.isStalker ? .portal : c.isM3U ? .m3u : .xtream }
}

struct AccountInfo: Equatable, Codable {
    var status: String
    var expires: Date?
    var maxConnections: Int?
    var activeConnections: Int?

    /// What an M3U playlist account shows (2.96): no expiry date or connection count to ask for.
    static let m3u = AccountInfo(status: "Active", expires: nil, maxConnections: nil, activeConnections: nil)
}

struct ChannelCategory: Identifiable, Hashable, Codable {
    let id: String
    let name: String
}

struct Channel: Identifiable, Hashable, Codable {
    let id: Int
    let number: Int?
    let name: String
    let categoryID: String
    let categoryName: String
    /// Lowercased XMLTV channel id, empty when the provider doesn't link one.
    let epgID: String
    let icon: URL?
    /// 2.96: an M3U channel's own stream address (nil for Xtream, where it's built from the login).
    /// Contains the provider's login, so never log or share it.
    var url: URL? = nil
    /// 3.172: how many days back the provider keeps this channel (start over and catch-up); nil or 0 = not at all.
    var archiveDays: Int? = nil
}

struct Programme: Hashable, Codable {
    let title: String
    let start: Date
    let end: Date
    /// The title split into words for the Matcher, worked out once (the guide is matched again on every refresh).
    let words: [String]

    init(title: String, start: Date, end: Date) {
        self.title = title
        self.start = start
        self.end = end
        words = Matcher.tokens(title)
    }

    private enum CodingKeys: String, CodingKey { case title, start, end }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(title: try c.decode(String.self, forKey: .title), start: try c.decode(Date.self, forKey: .start),
                  end: try c.decode(Date.self, forKey: .end))
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(title, forKey: .title)
        try c.encode(start, forKey: .start)
        try c.encode(end, forKey: .end)
    }
}

extension Array where Element == Programme {
    /// Index of the first programme starting at or after `t` (the list is sorted by start).
    func firstStarting(atOrAfter t: Date) -> Int {
        var lo = 0, hi = count
        while lo < hi {
            let mid = (lo + hi) / 2
            if self[mid].start < t { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    /// The programmes overlapping from..<to, found by binary search instead of a scan of the whole schedule. A
    /// channel's programmes follow one another, so walking back from the first one starting at `to` until one ends
    /// by `from` finds them all.
    func overlapping(_ from: Date, _ to: Date) -> ArraySlice<Programme> {
        let hi = firstStarting(atOrAfter: to)
        var lo = hi
        while lo > 0 && self[lo - 1].end > from { lo -= 1 }
        return self[lo..<hi]
    }

    /// What's on at `date`.
    func on(_ date: Date) -> Programme? { overlapping(date, date.addingTimeInterval(0.001)).first }
}

// MARK: Sports and leagues

enum Sport: String, CaseIterable, Identifiable {
    case basketball = "Basketball"
    case football = "Football"
    case hockey = "Hockey"
    case soccer = "Soccer"
    case baseball = "Baseball"
    case fighting = "Fighting"
    case tennis = "Tennis"
    case motorsport = "Motorsport"
    case golf = "Golf"
    case rugby = "Rugby"
    case aussieRules = "Aussie Rules"
    case lacrosse = "Lacrosse"
    case cricket = "Cricket"
    case pickleball = "Pickleball"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .basketball: return "basketball.fill"
        case .football: return "football.fill"
        case .hockey: return "hockey.puck.fill"
        case .soccer: return "soccerball"
        case .baseball: return "baseball.fill"
        case .fighting: return "figure.boxing"
        case .tennis: return "tennis.racket"
        case .motorsport: return "flag.checkered"
        case .golf: return "figure.golf"
        case .rugby: return "figure.rugby"
        case .aussieRules: return "figure.australian.football"
        case .lacrosse: return "figure.lacrosse"
        case .cricket: return "cricket.ball"
        case .pickleball: return "figure.pickleball"
        }
    }

    var leagues: [League] {
        League.all.filter { $0.sport == self }
    }

    /// The user's saved order, with any sport missing from it added at the end.
    static func ordered(_ saved: String) -> [Sport] {
        var out: [Sport] = []
        for raw in saved.split(separator: ",") {
            if let s = Sport(rawValue: String(raw)), !out.contains(s) { out.append(s) }
        }
        for s in Sport.allCases where !out.contains(s) { out.append(s) }
        return out
    }

    static func encode(_ list: [Sport]) -> String {
        list.map(\.rawValue).joined(separator: ",")
    }

    static func hidden(_ saved: String) -> Set<Sport> {
        Set(saved.split(separator: ",").compactMap { Sport(rawValue: String($0)) })
    }

    static var savedOrder: [Sport] {
        ordered(UserDefaults.standard.string(forKey: Prefs.sportOrder) ?? "")
    }
}

struct League: Identifiable, Hashable {
    let id: String
    let name: String
    let sport: Sport
    /// Path in ESPN's public scoreboard feed.
    let path: String
    /// Words that identify this league in a channel name or guide title.
    let keywords: Set<String>
    /// Tournaments, races and fight cards rather than one team against another.
    var isEvent = false

    static func hidden(_ saved: String) -> Set<String> {
        Set(saved.split(separator: ",").map(String.init))
    }

    static var hiddenSaved: Set<String> {
        hidden(UserDefaults.standard.string(forKey: Prefs.hiddenLeagues) ?? "")
    }

    /// The leagues that are switched on: not hidden, and their sport not hidden. Nothing is fetched or matched for
    /// the others.
    static var active: [League] {
        let sports = Sport.hidden(UserDefaults.standard.string(forKey: Prefs.hiddenSports) ?? "")
        let leagues = hiddenSaved
        return all.filter { !sports.contains($0.sport) && !leagues.contains($0.id) }
    }

    static let all: [League] = [
        League(id: "nba", name: "NBA", sport: .basketball, path: "basketball/nba", keywords: ["nba"]),
        League(id: "wnba", name: "WNBA", sport: .basketball, path: "basketball/wnba", keywords: ["wnba"]),
        League(id: "ncaam", name: "NCAA Men", sport: .basketball, path: "basketball/mens-college-basketball",
               keywords: ["ncaab", "ncaa", "college", "cbb"]),
        League(id: "ncaaw", name: "NCAA Women", sport: .basketball, path: "basketball/womens-college-basketball",
               keywords: ["ncaaw", "ncaa", "college", "wbb"]),
        League(id: "nfl", name: "NFL", sport: .football, path: "football/nfl", keywords: ["nfl"]),
        League(id: "ncaaf", name: "NCAA", sport: .football, path: "football/college-football",
               keywords: ["ncaaf", "ncaa", "college", "cfb"]),
        League(id: "cfl", name: "CFL", sport: .football, path: "football/cfl", keywords: ["cfl"]),
        League(id: "nhl", name: "NHL", sport: .hockey, path: "hockey/nhl", keywords: ["nhl"]),
        League(id: "mlb", name: "MLB", sport: .baseball, path: "baseball/mlb", keywords: ["mlb"]),
        League(id: "epl", name: "Premier League", sport: .soccer, path: "soccer/eng.1", keywords: ["epl", "premier"]),
        League(id: "ucl", name: "Champions League", sport: .soccer, path: "soccer/uefa.champions", keywords: ["ucl", "champions"]),
        League(id: "mls", name: "MLS", sport: .soccer, path: "soccer/usa.1", keywords: ["mls"]),
        League(id: "laliga", name: "La Liga", sport: .soccer, path: "soccer/esp.1", keywords: ["laliga", "liga"]),
        League(id: "seriea", name: "Serie A", sport: .soccer, path: "soccer/ita.1", keywords: ["serie"]),
        League(id: "bundesliga", name: "Bundesliga", sport: .soccer, path: "soccer/ger.1", keywords: ["bundesliga"]),
        League(id: "ligue1", name: "Ligue 1", sport: .soccer, path: "soccer/fra.1", keywords: ["ligue"]),
        League(id: "ufc", name: "UFC", sport: .fighting, path: "mma/ufc", keywords: ["ufc"], isEvent: true),
        // No free boxing schedule: its events and channels come from the TV guide, like pickleball.
        League(id: "boxing", name: "Boxing", sport: .fighting, path: "", keywords: ["boxing"], isEvent: true),
        League(id: "atp", name: "ATP", sport: .tennis, path: "tennis/atp", keywords: ["atp", "tennis"], isEvent: true),
        League(id: "wta", name: "WTA", sport: .tennis, path: "tennis/wta", keywords: ["wta", "tennis"], isEvent: true),
        League(id: "f1", name: "Formula 1", sport: .motorsport, path: "racing/f1", keywords: ["f1", "formula"], isEvent: true),
        League(id: "nascar", name: "NASCAR", sport: .motorsport, path: "racing/nascar-premier", keywords: ["nascar"], isEvent: true),
        League(id: "indycar", name: "IndyCar", sport: .motorsport, path: "racing/irl", keywords: ["indycar"], isEvent: true),
        League(id: "pga", name: "PGA Tour", sport: .golf, path: "golf/pga", keywords: ["pga", "golf"], isEvent: true),
        League(id: "lpga", name: "LPGA", sport: .golf, path: "golf/lpga", keywords: ["lpga", "golf"], isEvent: true),
        League(id: "sixnations", name: "Six Nations", sport: .rugby, path: "rugby/180659", keywords: ["rugby", "nations"]),
        League(id: "premrugby", name: "Premiership", sport: .rugby, path: "rugby/267979", keywords: ["rugby", "premiership"]),
        League(id: "urc", name: "URC", sport: .rugby, path: "rugby/270557", keywords: ["rugby", "urc"]),
        League(id: "top14", name: "Top 14", sport: .rugby, path: "rugby/270559", keywords: ["rugby", "top"]),
        League(id: "afl", name: "AFL", sport: .aussieRules, path: "australian-football/afl", keywords: ["afl"]),
        League(id: "nll", name: "NLL", sport: .lacrosse, path: "lacrosse/nll", keywords: ["nll", "lacrosse"]),
        League(id: "pll", name: "PLL", sport: .lacrosse, path: "lacrosse/pll", keywords: ["pll", "lacrosse"]),
        // Cricket comes from ESPN's list of current matches (series change constantly); see ScheduleClient.
        League(id: "cricket", name: "Cricket", sport: .cricket, path: "cricket", keywords: ["cricket", "ipl", "bbl", "t20", "psl"]),
        // No free schedule exists for pickleball, so its events are built from the TV guide (empty path).
        League(id: "pickleball", name: "Pickleball", sport: .pickleball, path: "", keywords: ["pickleball", "ppa"])
    ]
}

struct Team: Hashable {
    let name: String       // "Toronto Raptors"
    let nickname: String   // "Raptors"
    let shortName: String  // "Raptors", or "Man United" in soccer
    let location: String   // "Toronto"
    let abbr: String       // "TOR"
    var score: String
    let logo: URL?
    /// Season record like "8-2", when the feed has it.
    var record = ""
    /// Score by period (quarter, half, inning…).
    var linescores: [String] = []
}

struct Game: Identifiable, Hashable {
    enum State: String {
        case upcoming, live, finished
    }

    let id: String
    let league: League
    let start: Date?
    let state: State
    var statusText: String
    var away: Team
    var home: Team
    let broadcasters: [String]
    /// How far through a live game is (0 at the start, 1 at the end of regulation, over 1 in overtime), from ESPN's
    /// period and clock; -1 when unknown (events, tennis, golf...). Home puts the games nearest the end first (2.81).
    var progress: Double = -1
    /// Tournaments, races and fight cards: shown by name instead of "Team A at Team B".
    var isEvent = false
    var eventTitle = ""
    /// "Qualifying", "Leader: Scheffler -12", "Main event: Pantoja vs Asakura"…
    var eventDetail = ""
    /// "Hard Rock Stadium · Miami Gardens, FL"
    var venue = ""
    /// A channel for a sport with no schedule (pickleball), listed after its events.
    var isChannel = false
    /// 3.118 Hide scores (Sunny): set when the scores were thrown away on arrival but the game was close near the end
    /// at that moment, so Clutch Alert can still fire without the score being kept or shown. Never saved.
    var close = false

    var title: String { isEvent ? eventTitle : "\(away.nickname) at \(home.nickname)" }

    /// NFL RedZone's id: a game screen of its channels, not one of today's games.
    static let redZoneID = "redzone"

    /// Events with two named sides (a UFC main event) also show them.
    var hasSides: Bool { !away.name.isEmpty && !home.name.isEmpty }
    /// 3.118: false when there's no score to show (Hide scores, or the feed had none).
    var hasScore: Bool { !away.score.isEmpty || !home.score.isEmpty }
}

extension Team {
    static let none = Team(name: "", nickname: "", shortName: "", location: "", abbr: "", score: "", logo: nil)
}

struct StreamMatch: Identifiable, Hashable {
    let channel: Channel
    let reason: String
    let score: Int
    let quality: String
    let qualityRank: Int
    let recent: Bool
    /// A local affiliate (for example "AK | Fairbanks | ABC KATN"). Hidden by default.
    let local: Bool
    /// Only matched through the rights table ("usually on"), with nothing else pointing to this game.
    let likelyOnly: Bool
    /// The country the channel is for (from "UK |", "CA |" and so on), nil when unknown.
    let country: String?

    /// Kept behind "Show more" on the game screen.
    var hidden: Bool { local || likelyOnly }

    /// Pay-per-view channel or category ("PPV", "Pay Per View"), listed right after 4K for fight cards.
    var isPPV: Bool {
        let text = (channel.name + " " + channel.categoryName).lowercased()
        return text.range(of: #"\bppv\b"#, options: .regularExpression) != nil || text.contains("pay per view")
            || text.contains("pay-per-view")
    }

    var id: Int { channel.id }
}

/// What the player shows. The lineup is what up/down flips through:
/// a game's streams, or the channels of a guide category.
struct NowPlaying: Equatable {
    let channel: Channel
    let gameTitle: String?
    let lineup: [Channel]
}

/// Xtream providers are inconsistent about numbers vs strings in their JSON.
enum Flex {
    static func int(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let s = value as? String { return Int(s) }
        if let d = value as? Double { return Int(d) }
        return nil
    }

    static func double(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String { return Double(s) }
        return nil
    }

    static func string(_ value: Any?) -> String? {
        if let s = value as? String { return s }
        if let i = value as? Int { return String(i) }
        if let d = value as? Double { return String(Int(d)) }
        return nil
    }
}

/// Clutch Alert (3.64, Sunny): a live game that's close near the end, worth switching to. "Near the end" comes from
/// Game.progress (1 = end of regulation, over 1 = overtime); "close" is a margin one or two scores can cover.
/// The same numbers as Android's `Clutch`.
enum Clutch {
    /// 3.95: Sports with close-game rules supported by Clutch Alert.
    static let supportedSports: [Sport] = [.basketball, .football, .hockey, .baseball, .soccer]

    static func leagues(for sport: Sport) -> [League] {
        sport.leagues.filter { !$0.isEvent && !$0.path.isEmpty }
    }

    static func selectedLeagues(from raw: String?) -> Set<String> {
        guard let raw else { return ["nba", "nfl"] }
        return Set(raw.split(separator: ",").map(String.init).filter { !$0.isEmpty })
    }

    static func encode(_ ids: Set<String>) -> String {
        ids.sorted().joined(separator: ",")
    }

    static func isClose(_ g: Game) -> Bool {
        if g.close { return g.state == .live }
        guard g.state == .live, !g.isEvent, g.hasSides, g.progress >= 0,
              let away = Int(g.away.score), let home = Int(g.home.score) else { return false }
        let path = g.league.path
        let rule: (late: Double, margin: Int)
        if path.hasPrefix("basketball") { rule = (0.9, 5) }          // last ~5 minutes (NBA), within 5 points
        else if path.hasPrefix("football") { rule = (0.9, 8) }       // last 6 minutes, within one score
        else if path.hasPrefix("hockey") { rule = (0.85, 1) }        // last 9 minutes, within a goal
        else if path.hasPrefix("baseball") { rule = (0.77, 2) }      // from the 8th inning, within 2 runs
        else if path.hasPrefix("soccer") { rule = (0.83, 1) }        // from the 75th minute, within a goal
        else { return false }
        return g.progress >= rule.late && abs(away - home) <= rule.margin
    }
}

/// 3.118 Hide scores (Sunny, Settings › Sports): when on, scores are dropped the moment ESPN's (or a league's) game
/// list is read, before anything keeps them: nothing on screen, in memory or on disk holds a score. The list itself
/// is still needed for start times, live/finished and matching channels. Clutch Alert keeps only "close or not".
/// Same rules as Android's `ScoreGate`.
enum ScoreGate {
    static var hidden: Bool { UserDefaults.standard.bool(forKey: Prefs.hideScores) }

    static func clean(_ list: [Game]) -> [Game] { hidden ? list.map { $0.withoutScores() } : list }
}

extension Game {
    private static func isResultDetail(_ text: String) -> Bool {
        let t = text.lowercased()
        return t.hasPrefix("leader") || t.hasPrefix("winner") || t.hasPrefix("won")
    }

    func withoutScores() -> Game {
        let cricket = league.id == "cricket"
        if away.score.isEmpty && home.score.isEmpty && away.linescores.isEmpty && home.linescores.isEmpty
            && !Self.isResultDetail(eventDetail) && !cricket { return self }
        var g = self
        g.close = Clutch.isClose(self)
        g.away.score = ""; g.away.linescores = []
        g.home.score = ""; g.home.linescores = []
        // Cricket's status line is the score ("IND need 45 runs", "AUS won by 5 wickets"): plain words instead.
        if cricket && state != .upcoming { g.statusText = state == .live ? "Live" : "Finished" }
        if Self.isResultDetail(eventDetail) { g.eventDetail = "" }
        return g
    }
}
