import Foundation

/// A network carrying a game, with the country it airs in when known.
/// Confirmed = from an official league schedule; otherwise it's a "usually on" guess from the rights table.
struct Broadcast: Hashable {
    let name: String
    let country: String?
    let confirmed: Bool
}

/// Second source of broadcasters beyond ESPN's (mostly US) list:
/// official NHL, NBA and MLB schedules, plus a table of who holds the rights in Canada, the UK and Europe.
enum BroadcastSources {
    static func fetch(for games: [Game], now: Date = Date()) async -> [String: [Broadcast]] {
        var out: [String: [Broadcast]] = [:]
        for game in games {
            let likely = RightsTable.likely(for: game)
            if !likely.isEmpty { out[game.id] = likely }
        }

        async let nhl = nhlBroadcasts(games.filter { $0.league.id == "nhl" }, now: now)
        async let nba = nbaBroadcasts(games.filter { $0.league.id == "nba" })
        async let mlb = mlbBroadcasts(games.filter { $0.league.id == "mlb" }, now: now)
        async let tsn = tsn4KBroadcasts(games)
        let tsn4K = await tsn
        let confirmed = (await nhl).merging(await nba, uniquingKeysWith: +).merging(await mlb, uniquingKeysWith: +)
            .merging(tsn4K.games, uniquingKeysWith: +)
            .merging(sportsnet4K(games, tsn: tsn4K), uniquingKeysWith: +)

        // Confirmed entries replace a "usually on" guess for the same network.
        for (id, list) in confirmed {
            let names = Set(list.map { $0.name.lowercased() })
            out[id] = list + (out[id] ?? []).filter { !names.contains($0.name.lowercased()) }
        }
        return out
    }

    // MARK: NHL (api-web.nhle.com)

    private static let nhlNames: [String: String] = [
        "SN": "Sportsnet", "SN1": "Sportsnet One", "SNE": "Sportsnet East", "SNO": "Sportsnet Ontario",
        "SNP": "Sportsnet Pacific", "SNW": "Sportsnet West", "SN+": "Sportsnet+", "SN360": "Sportsnet 360",
        "TVAS": "TVA Sports", "TVAS2": "TVA Sports 2", "Prime": "Prime Video", "NHLN": "NHL Network"
    ]

    private static func nhlBroadcasts(_ games: [Game], now: Date) async -> [String: [Broadcast]] {
        guard !games.isEmpty,
              let url = URL(string: "https://api-web.nhle.com/v1/schedule/\(sportsDay(now, format: "yyyy-MM-dd"))"),
              let json = await getJSON(url) else { return [:] }

        var out: [String: [Broadcast]] = [:]
        for item in collect(json, where: { $0["tvBroadcasts"] != nil }) {
            let home = ((item["homeTeam"] as? [String: Any])?["commonName"] as? [String: Any])?["default"] as? String ?? ""
            let away = ((item["awayTeam"] as? [String: Any])?["commonName"] as? [String: Any])?["default"] as? String ?? ""
            guard let game = find(games, home: home, away: away, start: date(item["startTimeUTC"])) else { continue }
            for tv in (item["tvBroadcasts"] as? [[String: Any]]) ?? [] {
                guard let code = (tv["network"] as? String)?.trimmingCharacters(in: .whitespaces), !code.isEmpty else { continue }
                let country = (tv["countryCode"] as? String).map { $0 == "CA" ? "Canada" : ($0 == "US" ? "USA" : $0) }
                out[game.id, default: []].append(Broadcast(name: nhlNames[code] ?? code, country: country, confirmed: true))
            }
        }
        return out
    }

    // MARK: NBA (cdn.nba.com season schedule, cached for 12 hours because it's large)

    private static func nbaBroadcasts(_ games: [Game]) async -> [String: [Broadcast]] {
        guard !games.isEmpty, let json = await nbaSchedule() else { return [:] }
        let keys = ["nationalTvBroadcasters", "nationalBroadcasters", "homeTvBroadcasters", "awayTvBroadcasters",
                    "intlTvBroadcasters", "nationalOttBroadcasters", "homeOttBroadcasters", "awayOttBroadcasters",
                    "intlOttBroadcasters"]
        var out: [String: [Broadcast]] = [:]
        for item in collect(json, where: { $0["gameId"] != nil && $0["broadcasters"] != nil }) {
            let home = (item["homeTeam"] as? [String: Any])?["teamName"] as? String ?? ""
            let away = (item["awayTeam"] as? [String: Any])?["teamName"] as? String ?? ""
            guard let game = find(games, home: home, away: away, start: date(item["gameDateTimeUTC"])),
                  let b = item["broadcasters"] as? [String: Any] else { continue }
            var seen = Set<String>()
            for key in keys {
                for entry in (b[key] as? [[String: Any]]) ?? [] {
                    let name = (entry["broadcasterDisplay"] as? String) ?? (entry["broadcasterAbbreviation"] as? String) ?? ""
                    if !name.isEmpty, seen.insert(name.lowercased()).inserted {
                        out[game.id, default: []].append(Broadcast(name: name, country: nil, confirmed: true))
                    }
                }
            }
        }
        return out
    }

    private static func nbaSchedule() async -> Any? {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let file = caches.appendingPathComponent("Courtside", isDirectory: true).appendingPathComponent("nba-schedule.json")
        let fresh = ((try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate)
            .map { Date().timeIntervalSince($0) < 12 * 3600 } ?? false
        if !fresh, let url = URL(string: "https://cdn.nba.com/static/json/staticData/scheduleLeagueV2.json"),
           let result = try? await URLSession.shared.data(from: url),
           (result.1 as? HTTPURLResponse)?.statusCode == 200 {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? result.0.write(to: file, options: .atomic)
        }
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    // MARK: 4K in Canada (2.66)

    /// TSN's 4K schedule (tsn.ca, "TSN 4K Broadcast Schedule"): a table of League | Date | Time (ET) | Visitor | Home
    /// | Notes, teams by city ("Denver", "Toronto"). Every row is a game TSN airs in 4K. Cached for 12 hours.
    /// `loaded` is false when the page couldn't be read (then Sportsnet's rule below covers both networks).
    private static func tsn4KBroadcasts(_ games: [Game]) async -> (games: [String: [Broadcast]], loaded: Bool) {
        let wanted = games.filter { ["nhl", "nba", "cfl"].contains($0.league.id) || $0.league.sport == .hockey }
        guard !wanted.isEmpty, let html = await tsn4KPage() else { return ([:], false) }
        var out: [String: [Broadcast]] = [:]
        for row in tableRows(html) where row.count >= 5 {
            guard let day = parseLongDate(row[1]) else { continue }
            let away = row[3].lowercased(), home = row[4].lowercased()
            guard !home.isEmpty, !away.isEmpty else { continue }
            for g in wanted where sportsDayString(g.start) == day && sameCity(g.home, home) && sameCity(g.away, away) {
                out[g.id] = [Broadcast(name: "TSN 4K", country: "Canada", confirmed: true)]
            }
        }
        return (out, true)
    }

    private static func tsn4KPage() async -> String? {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let file = caches.appendingPathComponent("Courtside", isDirectory: true).appendingPathComponent("tsn-4k.html")
        let fresh = ((try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate)
            .map { Date().timeIntervalSince($0) < 12 * 3600 } ?? false
        if !fresh, let url = URL(string: "https://www.tsn.ca/other-sports/article/tsn-4k-broadcast-schedule/") {
            var request = URLRequest(url: url)
            request.timeoutInterval = 20
            request.setValue("Mozilla/5.0 (Macintosh) Courtside", forHTTPHeaderField: "User-Agent")
            if let result = try? await URLSession.shared.data(for: request),
               (result.1 as? HTTPURLResponse)?.statusCode == 200, result.0.count > 1000 {
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? result.0.write(to: file, options: .atomic)
            }
        }
        guard let data = try? Data(contentsOf: file) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Sportsnet publishes no 4K schedule, but every Raptors home game is in 4K (split with TSN: a home game not
    /// on TSN's 4K list is Sportsnet's) and so is every Blue Jays home game.
    private static func sportsnet4K(_ games: [Game], tsn: (games: [String: [Broadcast]], loaded: Bool)) -> [String: [Broadcast]] {
        var out: [String: [Broadcast]] = [:]
        for g in games {
            let home = g.home.name.lowercased()
            if g.league.id == "nba", home.contains("raptors") {
                if tsn.games[g.id] == nil { out[g.id] = [Broadcast(name: "Sportsnet 4K", country: "Canada", confirmed: true)] }
                // TSN's page couldn't be read: either network may have it.
                if !tsn.loaded { out[g.id, default: []].append(Broadcast(name: "TSN 4K", country: "Canada", confirmed: true)) }
            } else if g.league.id == "mlb", home.contains("blue jays") {
                out[g.id] = [Broadcast(name: "Sportsnet 4K", country: "Canada", confirmed: true)]
            }
        }
        return out
    }

    /// The cells of each table row, tags stripped ("<tr><td>NBA</td><td>Sunday, November 29, 2026</td>…").
    static func tableRows(_ html: String) -> [[String]] {
        var rows: [[String]] = []
        for chunk in html.components(separatedBy: "<tr").dropFirst() {
            let row = chunk.components(separatedBy: "</tr>")[0]
            let cells = row.components(separatedBy: "<td").dropFirst().map { cell -> String in
                let inner = cell.components(separatedBy: "</td>")[0]
                let text = (inner.firstIndex(of: ">").map { String(inner[inner.index(after: $0)...]) } ?? inner)
                    .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                    .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&amp;", with: "&")
                return text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if !cells.isEmpty { rows.append(cells) }
        }
        return rows
    }

    /// "Sunday, November 29, 2026" or "Thursday, December 03, 2026" → "2026-11-29".
    static func parseLongDate(_ text: String) -> String? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        let cleaned = text.replacingOccurrences(of: ".", with: "").trimmingCharacters(in: .whitespaces)
        for format in ["EEEE, MMMM d, yyyy", "EEEE, MMM d, yyyy", "MMMM d, yyyy"] {
            f.dateFormat = format
            if let d = f.date(from: cleaned) {
                f.dateFormat = "yyyy-MM-dd"
                return f.string(from: d)
            }
        }
        return nil
    }

    private static func sportsDayString(_ start: Date?) -> String? {
        guard let start else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: start)
    }

    /// "Toronto" matches the Toronto Raptors / Maple Leafs; "Utah" the Utah Mammoth.
    private static func sameCity(_ team: Team, _ city: String) -> Bool {
        let location = team.location.lowercased(), name = team.name.lowercased()
        return location == city || name.hasPrefix(city) || (!location.isEmpty && city.hasPrefix(location))
    }

    // MARK: MLB (statsapi.mlb.com)

    private static func mlbBroadcasts(_ games: [Game], now: Date) async -> [String: [Broadcast]] {
        let day = sportsDay(now, format: "yyyy-MM-dd")
        guard !games.isEmpty,
              let url = URL(string: "https://statsapi.mlb.com/api/v1/schedule?sportId=1&date=\(day)&hydrate=broadcasts(all)"),
              let json = await getJSON(url) else { return [:] }

        var out: [String: [Broadcast]] = [:]
        for item in collect(json, where: { $0["gamePk"] != nil && $0["teams"] != nil }) {
            let teams = item["teams"] as? [String: Any]
            let home = ((teams?["home"] as? [String: Any])?["team"] as? [String: Any])?["name"] as? String ?? ""
            let away = ((teams?["away"] as? [String: Any])?["team"] as? [String: Any])?["name"] as? String ?? ""
            guard let game = find(games, home: home, away: away, start: date(item["gameDate"])) else { continue }
            var seen = Set<String>()
            for b in (item["broadcasts"] as? [[String: Any]]) ?? [] where (b["type"] as? String)?.uppercased() == "TV" {
                if let name = b["name"] as? String, seen.insert(name.lowercased()).inserted {
                    out[game.id, default: []].append(Broadcast(name: name, country: nil, confirmed: true))
                }
            }
        }
        return out
    }

    // MARK: Helpers

    private static func getJSON(_ url: URL) async -> Any? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        guard let result = try? await URLSession.shared.data(for: request),
              (result.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: result.0)
    }

    /// Every dictionary in the JSON that passes the test, wherever it sits, so small format changes don't break it.
    private static func collect(_ json: Any, where test: ([String: Any]) -> Bool) -> [[String: Any]] {
        var out: [[String: Any]] = []
        func walk(_ node: Any) {
            if let d = node as? [String: Any] {
                if test(d) { out.append(d); return }
                d.values.forEach(walk)
            } else if let a = node as? [Any] {
                a.forEach(walk)
            }
        }
        walk(json)
        return out
    }

    /// The ESPN game with these two teams, starting within six hours of the other source's time.
    private static func find(_ games: [Game], home: String, away: String, start: Date?) -> Game? {
        let h = home.lowercased(), a = away.lowercased()
        guard !h.isEmpty, !a.isEmpty else { return nil }
        func same(_ team: Team, _ other: String) -> Bool {
            [team.nickname, team.name, team.shortName].map { $0.lowercased() }.filter { !$0.isEmpty }
                .contains { $0.contains(other) || other.contains($0) }
        }
        return games.first { g in
            guard same(g.home, h), same(g.away, a) else { return false }
            if let start, let gs = g.start { return abs(start.timeIntervalSince(gs)) < 6 * 3600 }
            return true
        }
    }

    private static let iso = Date.ISO8601FormatStyle()
    private static let isoFrac = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    private static func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        return (try? iso.parse(text)) ?? (try? isoFrac.parse(text))
    }

    /// The sports day in Eastern time, ending at 5 AM, same as the ESPN schedule.
    private static func sportsDay(_ now: Date, format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = format
        return f.string(from: now.addingTimeInterval(-5 * 3600))
    }
}

/// Who usually carries each league outside the US, for the 2026–27 season.
/// These are guesses ("usually on"), ranked below confirmed broadcasters, and rights change between seasons.
enum RightsTable {
    static let byLeague: [String: [(country: String, names: [String])]] = [
        "nfl": [("Canada", ["TSN", "CTV", "RDS", "DAZN"])],
        "epl": [("Canada", ["Fubo"]), ("UK", ["Sky Sports", "TNT Sports"])],
        "ucl": [("Canada", ["DAZN"]), ("UK", ["TNT Sports", "Amazon Prime"])],
        "laliga": [("UK", ["Premier Sports", "LaLiga TV", "Disney+"]), ("Spain", ["Movistar", "DAZN"])],
        "seriea": [("UK", ["TNT Sports", "DAZN"]), ("Italy", ["DAZN", "Sky Sport"])],
        "bundesliga": [("Canada", ["DAZN"]), ("UK", ["Sky Sports"]), ("Germany", ["Sky Sport", "DAZN"])],
        "ligue1": [("France", ["Ligue 1+", "beIN Sports"])],
        "mls": [("Canada", ["TSN"]), ("All", ["Apple TV", "MLS Season Pass"])],
        "f1": [("Canada", ["TSN", "RDS"]), ("UK", ["Sky Sports F1"]), ("All", ["F1 TV"])],
        "ufc": [("UK", ["TNT Sports"]), ("All", ["UFC Fight Pass"])],
        "atp": [("Canada", ["TSN"]), ("UK", ["Sky Sports Tennis"])],
        "wta": [("Canada", ["TSN"]), ("UK", ["Sky Sports Tennis"])],
        "pga": [("Canada", ["TSN"]), ("UK", ["Sky Sports Golf"])],
        "sixnations": [("UK", ["BBC", "ITV"])],
        "premrugby": [("UK", ["TNT Sports"])]
    ]

    /// Canadian teams whose games are on Canadian networks.
    private static let teamRights: [(league: String, team: String, country: String, names: [String])] = [
        ("nba", "raptors", "Canada", ["TSN", "Sportsnet"]),
        ("mlb", "blue jays", "Canada", ["Sportsnet"])
    ]

    static func likely(for game: Game) -> [Broadcast] {
        var out: [Broadcast] = []
        for entry in byLeague[game.league.id] ?? [] {
            out += entry.names.map { Broadcast(name: $0, country: entry.country == "All" ? nil : entry.country, confirmed: false) }
        }
        for rule in teamRights where rule.league == game.league.id {
            if [game.home, game.away].contains(where: { $0.name.lowercased().contains(rule.team) }) {
                out += rule.names.map { Broadcast(name: $0, country: rule.country, confirmed: false) }
            }
        }
        return out
    }
}
