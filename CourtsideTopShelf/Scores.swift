import Foundation
import Security

/// Today's games for the Top Shelf, straight from ESPN's public scoreboard (the same feed the app uses).
/// It doesn't touch the IPTV provider, so it never uses a connection.
struct ShelfTeam {
    let name: String
    let record: String
    let score: String
    let color: String
    let logo: URL?
    let winner: Bool
}

struct ShelfGame {
    enum State { case upcoming, live, finished }

    /// The app's game id ("nba-401585123"), so a card opens that game.
    let id: String
    let leagueName: String
    let start: Date?
    let state: State
    /// "Q3 5:12", "Halftime", "45'+2'"
    let detail: String
    /// Shown first: away team (or home team in soccer, where home is listed first).
    let first: ShelfTeam
    let second: ShelfTeam
    let network: String
    /// Soccer lists the home team first ("Arsenal v Chelsea"); other sports the away team ("Celtics at Raptors").
    var homeFirst = false
}

enum Scores {
    /// Short time limits: tvOS gives the Top Shelf only a few seconds before it shows the plain picture instead.
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 6
        c.timeoutIntervalForResource = 8
        c.urlCache = nil
        c.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
            "Accept": "application/json"
        ]
        return URLSession(configuration: c)
    }()

    struct League {
        let id: String
        let name: String
        let path: String
        /// The app's Sport raw value ("Basketball").
        let sport: String
        var soccer: Bool { path.hasPrefix("soccer/") }
    }

    /// Every league with two teams and a score (the same ids and ESPN paths as the app's League.all).
    static let leagues = [
        League(id: "nba", name: "NBA", path: "basketball/nba", sport: "Basketball"),
        League(id: "wnba", name: "WNBA", path: "basketball/wnba", sport: "Basketball"),
        League(id: "ncaam", name: "NCAA Men", path: "basketball/mens-college-basketball", sport: "Basketball"),
        League(id: "ncaaw", name: "NCAA Women", path: "basketball/womens-college-basketball", sport: "Basketball"),
        League(id: "nfl", name: "NFL", path: "football/nfl", sport: "Football"),
        League(id: "ncaaf", name: "NCAA", path: "football/college-football", sport: "Football"),
        League(id: "cfl", name: "CFL", path: "football/cfl", sport: "Football"),
        League(id: "nhl", name: "NHL", path: "hockey/nhl", sport: "Hockey"),
        League(id: "epl", name: "Premier League", path: "soccer/eng.1", sport: "Soccer"),
        League(id: "ucl", name: "Champions League", path: "soccer/uefa.champions", sport: "Soccer"),
        League(id: "mls", name: "MLS", path: "soccer/usa.1", sport: "Soccer"),
        League(id: "laliga", name: "La Liga", path: "soccer/esp.1", sport: "Soccer"),
        League(id: "seriea", name: "Serie A", path: "soccer/ita.1", sport: "Soccer"),
        League(id: "bundesliga", name: "Bundesliga", path: "soccer/ger.1", sport: "Soccer"),
        League(id: "ligue1", name: "Ligue 1", path: "soccer/fra.1", sport: "Soccer"),
        League(id: "mlb", name: "MLB", path: "baseball/mlb", sport: "Baseball"),
        League(id: "sixnations", name: "Six Nations", path: "rugby/180659", sport: "Rugby"),
        League(id: "premrugby", name: "Premiership", path: "rugby/267979", sport: "Rugby"),
        League(id: "urc", name: "URC", path: "rugby/270557", sport: "Rugby"),
        League(id: "top14", name: "Top 14", path: "rugby/270559", sport: "Rugby"),
        League(id: "afl", name: "AFL", path: "australian-football/afl", sport: "Aussie Rules"),
        League(id: "nll", name: "NLL", path: "lacrosse/nll", sport: "Lacrosse"),
        League(id: "pll", name: "PLL", path: "lacrosse/pll", sport: "Lacrosse"),
    ]

    /// The app's sports in its default order (Sport.allCases), with their SF Symbols, for the sport cards.
    static let sports: [(name: String, symbol: String)] = [
        ("Basketball", "basketball.fill"), ("Football", "football.fill"), ("Hockey", "hockey.puck.fill"),
        ("Soccer", "soccerball"), ("Baseball", "baseball.fill"), ("Fighting", "figure.boxing"),
        ("Tennis", "tennis.racket"), ("Motorsport", "flag.checkered"), ("Golf", "figure.golf"),
        ("Rugby", "figure.rugby"), ("Aussie Rules", "figure.australian.football"), ("Lacrosse", "figure.lacrosse"),
        ("Cricket", "cricket.ball"), ("Pickleball", "figure.pickleball"),
    ]

    enum Pick {
        /// One row per section: (title, games).
        case games([(title: String, games: [ShelfGame])])
        case sports([(name: String, symbol: String, favorite: Bool)])
    }

    /// 3.51 (Sunny): several rows. Your favourite sports' games first (live, then still to come), then a row for
    /// each other sport (in your order) with games live right now, like NFL on a Sunday. Nothing live or coming up
    /// in your favourites and nothing live elsewhere: a card per sport to jump straight in.
    /// Every league is fetched at once, so the Home screen isn't kept waiting sport by sport.
    static func todaysPick() async -> Pick {
        let prefs = ShelfPrefs.load()
        let hidden = Set(prefs.list("hiddenSports"))
        let hiddenLeagues = Set(prefs.list("hiddenLeagues"))
        var order = prefs.list("sportOrder").filter { name in sports.contains { $0.name == name } }
        for s in sports where !order.contains(s.name) { order.append(s.name) }
        order.removeAll { hidden.contains($0) }
        let favs = Set(prefs.list("favoriteSports"))
        shelfLog.error("CourtsideShelf: favourites \(favs.sorted().joined(separator: ","), privacy: .public) (settings \(prefs.found ? "found" : "not shared yet", privacy: .public))")
        let shown = Set(order)
        let sportRank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        let wanted = leagues
            .filter { shown.contains($0.sport) && !hiddenLeagues.contains($0.id) }
            .sorted {
                let aFav = favs.contains($0.sport), bFav = favs.contains($1.sport)
                if aFav != bFav { return aFav }
                return (sportRank[$0.sport] ?? 999) < (sportRank[$1.sport] ?? 999)
            }
        let fetched = await fetch(wanted)
        // 3.118 Hide scores (set in the app, shared through ShelfShare): scores dropped as soon as they're read.
        let all = prefs.values["hideScores"] == "1" ? fetched.map(withoutScores) : fetched
        func games(_ sport: String) -> [ShelfGame] {
            let ids = Set(leagues.filter { $0.sport == sport }.map(\.id))
            return all.filter { ids.contains(String($0.id.prefix { $0 != "-" })) }
        }

        var rows: [(title: String, games: [ShelfGame])] = []
        let favSports = order.filter { favs.contains($0) }
        let favGames = ordered(favSports.flatMap(games).filter { $0.state != .finished })
        if !favGames.isEmpty {
            rows.append((favSports.count == 1 ? "Your \(favSports[0].lowercased())" : "Your sports", Array(favGames.prefix(10))))
        }
        for sport in order where !favs.contains(sport) {
            let live = ordered(games(sport).filter { $0.state == .live })
            guard !live.isEmpty else { continue }
            rows.append(("Live now: \(sport)", Array(live.prefix(6))))
            if rows.count == 4 { break }
        }
        if !rows.isEmpty { return .games(rows) }
        return .sports(order.compactMap { name in
            sports.first { $0.name == name }.map { (name, $0.symbol, favs.contains(name)) }
        })
    }

    static func ordered(_ games: [ShelfGame]) -> [ShelfGame] {
        func rank(_ g: ShelfGame) -> Int { g.state == .live ? 0 : (g.state == .upcoming ? 1 : 2) }
        return games.sorted {
            if rank($0) != rank($1) { return rank($0) < rank($1) }
            return ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture)
        }
    }

    /// Bounded batches (max 6 concurrent) so VPNs don't rate-limit a 23-request burst.
    /// 3.152: no new requests after 15 s (favourites are asked first), so a slow network shows the games it has instead
    /// of tvOS giving up on the whole row.
    static func fetch(_ leagues: [League]) async -> [ShelfGame] {
        let deadline = Date().addingTimeInterval(15)
        return await withTaskGroup(of: [ShelfGame].self) { group in
            var next = 0
            func enqueue() {
                guard next < leagues.count, Date() < deadline else { return }
                let league = leagues[next]; next += 1
                group.addTask { await fetch(league) }
            }
            for _ in 0..<min(6, leagues.count) { enqueue() }
            var all: [ShelfGame] = []
            for await games in group {
                all += games
                enqueue()
            }
            return all
        }
    }

    static func fetch(_ league: League) async -> [ShelfGame] {
        let games = await fetchGames(league)
        shelfLog.error("CourtsideShelf: \(league.name, privacy: .public): \(games.count, privacy: .public) games")
        return games
    }

    private static func sportsDay(format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = format
        return f.string(from: Date().addingTimeInterval(-5 * 3600))
    }

    private static func fetchGames(_ league: League) async -> [ShelfGame] {
        let day = sportsDay(format: "yyyyMMdd")
        for host in ["https://site.api.espn.com/", "https://site.web.api.espn.com/"] {
            if let url = URL(string: "\(host)apis/site/v2/sports/\(league.path)/scoreboard?dates=\(day)"),
               let (data, resp) = try? await session.data(from: url),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let events = root["events"] as? [[String: Any]] {
                return events.compactMap { parse($0, league: league) }
            }
        }
        // 3.95: When ESPN is blocked by a VPN, fall back to official NBA / NHL / MLB schedules.
        switch league.id {
        case "nba": return await nbaFallback()
        case "nhl": return await nhlFallback()
        case "mlb": return await mlbFallback()
        default: return []
        }
    }

    private static func getJSON(_ urlString: String) async -> [String: Any]? {
        guard let url = URL(string: urlString),
              let (data, resp) = try? await session.data(from: url),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func nbaFallback() async -> [ShelfGame] {
        guard let root = await getJSON("https://cdn.nba.com/static/json/liveData/scoreboard/todaysScoreboard_00.json"),
              let board = root["scoreboard"] as? [String: Any],
              let games = board["games"] as? [[String: Any]] else { return [] }
        return games.compactMap { g -> ShelfGame? in
            guard let id = string(g["gameId"]),
                  let away = g["awayTeam"] as? [String: Any],
                  let home = g["homeTeam"] as? [String: Any] else { return nil }
            let code = (g["gameStatus"] as? Int) ?? 1
            let state: ShelfGame.State = code == 2 ? .live : (code == 3 ? .finished : .upcoming)
            func side(_ t: [String: Any], other: [String: Any]) -> ShelfTeam {
                let s1 = (t["score"] as? Int) ?? 0
                let s2 = (other["score"] as? Int) ?? 0
                let score = (state == .upcoming && s1 == 0) ? "" : String(s1)
                return ShelfTeam(name: (t["teamName"] as? String) ?? (t["teamTricode"] as? String) ?? "",
                                 record: "", score: score, color: "", logo: nil,
                                 winner: state == .finished && s1 > s2)
            }
            return ShelfGame(id: "nba-\(id)", leagueName: "NBA", start: date(g["gameTimeUTC"] as? String),
                             state: state, detail: (g["gameStatusText"] as? String) ?? "",
                             first: side(away, other: home), second: side(home, other: away), network: "")
        }
    }

    private static func nhlFallback() async -> [ShelfGame] {
        let iso = sportsDay(format: "yyyy-MM-dd")
        guard let root = await getJSON("https://api-web.nhle.com/v1/schedule/\(iso)"),
              let week = root["gameWeek"] as? [[String: Any]],
              let dayNode = week.first(where: { ($0["date"] as? String) == iso }),
              let games = dayNode["games"] as? [[String: Any]] else { return [] }
        return games.compactMap { g -> ShelfGame? in
            guard let id = string(g["id"]),
                  let away = g["awayTeam"] as? [String: Any],
                  let home = g["homeTeam"] as? [String: Any] else { return nil }
            let raw = ((g["gameState"] as? String) ?? "").uppercased()
            let state: ShelfGame.State = (raw == "LIVE" || raw == "CRIT") ? .live
                : ((raw == "OFF" || raw == "FINAL") ? .finished : .upcoming)
            func side(_ t: [String: Any], other: [String: Any]) -> ShelfTeam {
                let name = ((t["commonName"] as? [String: Any])?["default"] as? String) ?? (t["abbrev"] as? String) ?? ""
                let s1 = t["score"] as? Int
                let s2 = other["score"] as? Int
                let score = (state == .upcoming && s1 == nil) ? "" : (s1.map(String.init) ?? "")
                return ShelfTeam(name: name, record: "", score: score, color: "", logo: nil,
                                 winner: state == .finished && (s1 ?? 0) > (s2 ?? 0))
            }
            return ShelfGame(id: "nhl-\(id)", leagueName: "NHL", start: date(g["startTimeUTC"] as? String),
                             state: state, detail: state == .live ? "Live" : (state == .finished ? "Final" : ""),
                             first: side(away, other: home), second: side(home, other: away), network: "")
        }
    }

    private static func mlbFallback() async -> [ShelfGame] {
        let iso = sportsDay(format: "yyyy-MM-dd")
        guard let root = await getJSON("https://statsapi.mlb.com/api/v1/schedule?sportId=1&date=\(iso)&hydrate=linescore"),
              let dates = root["dates"] as? [[String: Any]] else { return [] }
        var out: [ShelfGame] = []
        for dateNode in dates {
            for g in (dateNode["games"] as? [[String: Any]]) ?? [] {
                guard let id = string(g["gamePk"]),
                      let teams = g["teams"] as? [String: Any],
                      let away = teams["away"] as? [String: Any],
                      let home = teams["home"] as? [String: Any] else { continue }
                let status = g["status"] as? [String: Any]
                let abstract = (status?["abstractGameState"] as? String) ?? ""
                let state: ShelfGame.State = abstract == "Live" ? .live : (abstract == "Final" ? .finished : .upcoming)
                func side(_ node: [String: Any], other: [String: Any]) -> ShelfTeam {
                    let full = ((node["team"] as? [String: Any])?["name"] as? String) ?? ""
                    let nick = full.split(separator: " ").last.map(String.init) ?? full
                    let s1 = node["score"] as? Int
                    let s2 = other["score"] as? Int
                    let score = (state == .upcoming && s1 == nil) ? "" : (s1.map(String.init) ?? "")
                    return ShelfTeam(name: nick, record: "", score: score, color: "", logo: nil,
                                     winner: state == .finished && (s1 ?? 0) > (s2 ?? 0))
                }
                out.append(ShelfGame(id: "mlb-\(id)", leagueName: "MLB", start: date(g["gameDate"] as? String),
                                     state: state, detail: (status?["detailedState"] as? String) ?? "",
                                     first: side(away, other: home), second: side(home, other: away), network: ""))
            }
        }
        return out
    }

    private static func parse(_ event: [String: Any], league: League) -> ShelfGame? {
        guard let id = string(event["id"]),
              let comp = (event["competitions"] as? [[String: Any]])?.first,
              let competitors = comp["competitors"] as? [[String: Any]], competitors.count == 2 else { return nil }
        let status = (comp["status"] as? [String: Any]) ?? (event["status"] as? [String: Any]) ?? [:]
        let type = status["type"] as? [String: Any] ?? [:]
        let state: ShelfGame.State
        switch type["state"] as? String {
        case "in": state = .live
        case "post": state = .finished
        default: state = .upcoming
        }
        // Postponed or cancelled games are "post" with nothing played: leave them out.
        if state == .finished, (type["completed"] as? Bool) == false { return nil }

        func team(_ c: [String: Any]) -> ShelfTeam {
            let t = c["team"] as? [String: Any] ?? [:]
            let record = ((c["records"] as? [[String: Any]])?.first?["summary"] as? String) ?? ""
            let logo = (t["logo"] as? String).flatMap(URL.init(string:))
            return ShelfTeam(name: (t["shortDisplayName"] as? String) ?? (t["name"] as? String) ?? "",
                             record: record, score: string(c["score"]) ?? "",
                             color: (t["color"] as? String) ?? "", logo: logo,
                             winner: (c["winner"] as? Bool) ?? false)
        }
        let home = competitors.first { ($0["homeAway"] as? String) == "home" } ?? competitors[0]
        let away = competitors.first { ($0["homeAway"] as? String) == "away" } ?? competitors[1]
        let first = league.soccer ? team(home) : team(away)
        let second = league.soccer ? team(away) : team(home)

        var network = ""
        if let b = (comp["broadcasts"] as? [[String: Any]])?.first, let names = b["names"] as? [String] {
            network = names.first ?? ""
        }
        if network.isEmpty, let geo = (comp["geoBroadcasts"] as? [[String: Any]])?.first,
           let media = geo["media"] as? [String: Any] {
            network = (media["shortName"] as? String) ?? ""
        }

        return ShelfGame(id: "\(league.id)-\(id)", leagueName: league.name, start: date(event["date"] as? String),
                         state: state, detail: (type["shortDetail"] as? String) ?? "",
                         first: first, second: second, network: network, homeFirst: league.soccer)
    }

    private static func string(_ v: Any?) -> String? {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return nil
    }

    /// ESPN writes "2026-11-28T00:30Z" (no seconds).
    private static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd'T'HH:mmXXXXX", "yyyy-MM-dd'T'HH:mm:ssXXXXX"] {
            f.dateFormat = format
            if let d = f.date(from: text) { return d }
        }
        return ISO8601DateFormatter().date(from: text)
    }
}

extension Scores {
    /// 3.118: a game with its scores (and who won) thrown away; golf-style "Leader" lines too.
    static func withoutScores(_ g: ShelfGame) -> ShelfGame {
        func blank(_ t: ShelfTeam) -> ShelfTeam {
            ShelfTeam(name: t.name, record: t.record, score: "", color: t.color, logo: t.logo, winner: false)
        }
        let detail = g.detail.lowercased().hasPrefix("leader") ? "" : g.detail
        var out = ShelfGame(id: g.id, leagueName: g.leagueName, start: g.start, state: g.state, detail: detail,
                            first: blank(g.first), second: blank(g.second), network: g.network)
        out.homeFirst = g.homeFirst
        return out
    }
}

/// 3.19: the app's favourite sports, sport order and hidden sports/leagues, which the app (ShelfShare) keeps in a
/// Keychain item both can read. Empty until the app has run once with 3.19.
struct ShelfPrefs {
    let values: [String: String]
    var found: Bool { !values.isEmpty }

    func list(_ key: String) -> [String] {
        (values[key] ?? "").split(separator: ",").map { String($0) }.filter { !$0.isEmpty }
    }

    static func load() -> ShelfPrefs {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: "ca.sunny9781.courtside.shelf",
                                    kSecAttrAccount as String: "prefs",
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        guard status == errSecSuccess, let data = out as? Data,
              let values = try? JSONSerialization.jsonObject(with: data) as? [String: String] else {
            shelfLog.error("CourtsideShelf: shared settings not readable (status \(status, privacy: .public))")
            return ShelfPrefs(values: [:])
        }
        return ShelfPrefs(values: values)
    }
}
