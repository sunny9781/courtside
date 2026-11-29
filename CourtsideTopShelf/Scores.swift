import Foundation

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
        var soccer: Bool { path.hasPrefix("soccer/") }
    }

    static let nba = [League(id: "nba", name: "NBA", path: "basketball/nba")]
    static let nfl = [League(id: "nfl", name: "NFL", path: "football/nfl")]
    static let soccer = [
        League(id: "epl", name: "Premier League", path: "soccer/eng.1"),
        League(id: "ucl", name: "Champions League", path: "soccer/uefa.champions"),
        League(id: "mls", name: "MLS", path: "soccer/usa.1"),
        League(id: "laliga", name: "La Liga", path: "soccer/esp.1"),
        League(id: "seriea", name: "Serie A", path: "soccer/ita.1"),
        League(id: "bundesliga", name: "Bundesliga", path: "soccer/ger.1"),
        League(id: "ligue1", name: "Ligue 1", path: "soccer/fra.1"),
    ]
    /// Everything else with team scores, used only for games that are live.
    static let others = [
        League(id: "nhl", name: "NHL", path: "hockey/nhl"),
        League(id: "ncaam", name: "NCAA Men", path: "basketball/mens-college-basketball"),
        League(id: "ncaaw", name: "NCAA Women", path: "basketball/womens-college-basketball"),
        League(id: "ncaaf", name: "NCAA", path: "football/college-football"),
        League(id: "cfl", name: "CFL", path: "football/cfl"),
        League(id: "mlb", name: "MLB", path: "baseball/mlb"),
        League(id: "wnba", name: "WNBA", path: "basketball/wnba"),
        League(id: "afl", name: "AFL", path: "australian-football/afl"),
        League(id: "nll", name: "NLL", path: "lacrosse/nll"),
        League(id: "sixnations", name: "Six Nations", path: "rugby/180659"),
        League(id: "premrugby", name: "Premiership", path: "rugby/267979"),
        League(id: "urc", name: "URC", path: "rugby/270557"),
        League(id: "top14", name: "Top 14", path: "rugby/270559"),
    ]

    /// NBA if it has games today; otherwise NFL; otherwise soccer; otherwise any other games that are live now.
    /// Live first, then coming up by start time, then finished.
    static func todaysPick() async -> (title: String, games: [ShelfGame]) {
        let nbaGames = await fetch(nba)
        if !nbaGames.isEmpty { return ("NBA", ordered(nbaGames)) }
        let nflGames = await fetch(nfl)
        if !nflGames.isEmpty { return ("NFL", ordered(nflGames)) }
        let soccerGames = await fetch(soccer)
        if !soccerGames.isEmpty { return ("Soccer", ordered(soccerGames)) }
        let live = await fetch(others).filter { $0.state == .live }
        return ("Live now", ordered(live))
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
