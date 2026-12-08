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
        c.timeoutIntervalForRequest = 4
        c.timeoutIntervalForResource = 5
        c.urlCache = nil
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
        let all = await fetch(leagues.filter { shown.contains($0.sport) && !hiddenLeagues.contains($0.id) })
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

    /// All the leagues' scoreboards for today, at the same time.
    static func fetch(_ leagues: [League]) async -> [ShelfGame] {
        await withTaskGroup(of: [ShelfGame].self) { group in
            for league in leagues { group.addTask { await fetch(league) } }
            var all: [ShelfGame] = []
            for await games in group { all += games }
            return all
        }
    }

    static func fetch(_ league: League) async -> [ShelfGame] {
        let games = await fetchGames(league)
        shelfLog.error("CourtsideShelf: ESPN \(league.name, privacy: .public): \(games.count, privacy: .public) games")
        return games
    }

    private static func fetchGames(_ league: League) async -> [ShelfGame] {
        let day = DateFormatter()
        day.dateFormat = "yyyyMMdd"
        guard let url = URL(string: "https://site.api.espn.com/apis/site/v2/sports/\(league.path)/scoreboard?dates=\(day.string(from: Date()))"),
              let (data, _) = try? await session.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let events = root["events"] as? [[String: Any]] else { return [] }
        return events.compactMap { parse($0, league: league) }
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
