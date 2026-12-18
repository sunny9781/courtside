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
        let nbaList = await nba
        let confirmed = (await nhl).merging(nbaList, uniquingKeysWith: +).merging(await mlb, uniquingKeysWith: +)
            .merging(tsn4K.games, uniquingKeysWith: +)
            .merging(sportsnet4K(games, tsn: tsn4K, known: nbaList), uniquingKeysWith: +)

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
    /// 3.105: when the NBA's or ESPN's own list names TSN but not Sportsnet for a game, it isn't Sportsnet's, so no
    /// Sportsnet 4K is assumed for it.
    private static func sportsnet4K(_ games: [Game], tsn: (games: [String: [Broadcast]], loaded: Bool),
                                    known: [String: [Broadcast]]) -> [String: [Broadcast]] {
        var out: [String: [Broadcast]] = [:]
        for g in games {
            let home = g.home.name.lowercased()
            if g.league.id == "nba", home.contains("raptors") {
                let names = (g.broadcasters + (known[g.id] ?? []).map { $0.name }).map { $0.lowercased() }
                let onTSN = names.contains { $0.hasPrefix("tsn") }
                let onSN = names.contains { $0.hasPrefix("sportsnet") || $0 == "sn" || $0.hasPrefix("sn1") || $0.hasPrefix("sn360") }
                if tsn.games[g.id] == nil, !(onTSN && !onSN) { out[g.id] = [Broadcast(name: "Sportsnet 4K", country: "Canada", confirmed: true)] }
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
        request.timeoutInterval = 15
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
                         forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let result = try? await URLSession.shared.data(for: request),
              let http = result.1 as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
        return try? JSONSerialization.jsonObject(with: result.0)
    }

    // MARK: 3.94 Official league fallbacks when ESPN is blocked or unreachable

    /// Builds `Game` cards directly from official NBA, NHL, or MLB schedules for `day` ("yyyyMMdd", Eastern).
    static func fallbackGames(for league: League, day: String, now: Date = Date()) async -> [Game] {
        let games: [Game]
        switch league.id {
        case "nba": games = await nbaFallback(league: league, day: day, now: now)
        case "nhl": games = await nhlFallback(league: league, day: day)
        case "mlb": games = await mlbFallback(league: league, day: day)
        default: games = []
        }
        return ScoreGate.clean(games)   // 3.118 Hide scores
    }

    private static func isoDay(from yyyymmdd: String) -> String? {
        guard yyyymmdd.count == 8 else { return nil }
        let y = yyyymmdd.prefix(4), m = yyyymmdd.dropFirst(4).prefix(2), d = yyyymmdd.suffix(2)
        return "\(y)-\(m)-\(d)"
    }

    private static func slashDay(from yyyymmdd: String) -> String? {
        guard yyyymmdd.count == 8 else { return nil }
        let y = yyyymmdd.prefix(4), m = yyyymmdd.dropFirst(4).prefix(2), d = yyyymmdd.suffix(2)
        return "\(m)/\(d)/\(y)"
    }

    private static func nbaFallback(league: League, day: String, now: Date) async -> [Game] {
        if day == sportsDay(now, format: "yyyyMMdd"),
           let url = URL(string: "https://cdn.nba.com/static/json/liveData/scoreboard/todaysScoreboard_00.json"),
           let root = await getJSON(url) as? [String: Any],
           let board = root["scoreboard"] as? [String: Any],
           let rawGames = board["games"] as? [[String: Any]], !rawGames.isEmpty {
            let parsed = rawGames.compactMap { g -> Game? in
                guard let id = Flex.string(g["gameId"]),
                      let awayRaw = g["awayTeam"] as? [String: Any],
                      let homeRaw = g["homeTeam"] as? [String: Any] else { return nil }
                let statusCode = Flex.int(g["gameStatus"]) ?? 1
                let state: Game.State = statusCode == 2 ? .live : (statusCode == 3 ? .finished : .upcoming)
                let start = date(g["gameTimeUTC"])
                let statusText = fallbackStatus(state: state, raw: (g["gameStatusText"] as? String) ?? "", start: start)
                func side(_ t: [String: Any]) -> Team? {
                    let nick = (t["teamName"] as? String) ?? ""
                    let city = (t["teamCity"] as? String) ?? ""
                    let abbr = (t["teamTricode"] as? String) ?? ""
                    let full = [city, nick].filter { !$0.isEmpty }.joined(separator: " ")
                    guard !full.isEmpty else { return nil }
                    let scoreInt = Flex.int(t["score"])
                    let score = (state == .upcoming && (scoreInt ?? 0) == 0) ? "" : (scoreInt.map(String.init) ?? "")
                    return Team(name: full, nickname: nick.isEmpty ? full : nick, shortName: nick.isEmpty ? full : nick,
                                location: city, abbr: abbr, score: score, logo: nil)
                }
                guard let away = side(awayRaw), let home = side(homeRaw) else { return nil }
                return Game(id: "nba-\(id)", league: league, start: start, state: state, statusText: statusText,
                            away: away, home: home, broadcasters: [])
            }
            if !parsed.isEmpty { return parsed }
        }

        // Fall back to the cached season schedule (already downloaded for NBA broadcaster matching).
        guard let target = slashDay(from: day),
              let root = await nbaSchedule() as? [String: Any],
              let sched = root["leagueSchedule"] as? [String: Any],
              let dates = sched["gameDates"] as? [[String: Any]] else { return [] }
        let matched = dates.first { (($0["gameDate"] as? String) ?? "").hasPrefix(target) }
        guard let rawGames = matched?["games"] as? [[String: Any]] else { return [] }
        let bKeys = ["nationalTvBroadcasters", "nationalBroadcasters", "homeTvBroadcasters", "awayTvBroadcasters",
                     "intlTvBroadcasters", "nationalOttBroadcasters", "homeOttBroadcasters", "awayOttBroadcasters"]
        return rawGames.compactMap { g -> Game? in
            guard let id = Flex.string(g["gameId"]),
                  let awayRaw = g["awayTeam"] as? [String: Any],
                  let homeRaw = g["homeTeam"] as? [String: Any] else { return nil }
            let statusCode = Flex.int(g["gameStatus"]) ?? 1
            let state: Game.State = statusCode == 2 ? .live : (statusCode == 3 ? .finished : .upcoming)
            let start = date(g["gameDateTimeUTC"])
            let statusText = fallbackStatus(state: state, raw: (g["gameStatusText"] as? String) ?? "", start: start)
            func side(_ t: [String: Any]) -> Team? {
                let nick = (t["teamName"] as? String) ?? ""
                let city = (t["teamCity"] as? String) ?? ""
                let abbr = (t["teamTricode"] as? String) ?? ""
                let full = [city, nick].filter { !$0.isEmpty }.joined(separator: " ")
                guard !full.isEmpty else { return nil }
                let scoreInt = Flex.int(t["score"])
                let score = (state == .upcoming && (scoreInt ?? 0) == 0) ? "" : (scoreInt.map(String.init) ?? "")
                return Team(name: full, nickname: nick.isEmpty ? full : nick, shortName: nick.isEmpty ? full : nick,
                            location: city, abbr: abbr, score: score, logo: nil)
            }
            guard let away = side(awayRaw), let home = side(homeRaw) else { return nil }
            var names: [String] = []
            var seen = Set<String>()
            if let b = g["broadcasters"] as? [String: Any] {
                for k in bKeys {
                    for e in (b[k] as? [[String: Any]]) ?? [] {
                        let name = (e["broadcasterDisplay"] as? String) ?? (e["broadcasterAbbreviation"] as? String) ?? ""
                        if !name.isEmpty, seen.insert(name.lowercased()).inserted { names.append(name) }
                    }
                }
            }
            return Game(id: "nba-\(id)", league: league, start: start, state: state, statusText: statusText,
                        away: away, home: home, broadcasters: names)
        }
    }

    private static func nhlFallback(league: League, day: String) async -> [Game] {
        guard let isoDay = isoDay(from: day),
              let url = URL(string: "https://api-web.nhle.com/v1/schedule/\(isoDay)"),
              let root = await getJSON(url) as? [String: Any],
              let week = root["gameWeek"] as? [[String: Any]],
              let dayNode = week.first(where: { ($0["date"] as? String) == isoDay }),
              let rawGames = dayNode["games"] as? [[String: Any]] else { return [] }
        return rawGames.compactMap { g -> Game? in
            guard let id = Flex.string(g["id"]),
                  let awayRaw = g["awayTeam"] as? [String: Any],
                  let homeRaw = g["homeTeam"] as? [String: Any] else { return nil }
            let rawState = ((g["gameState"] as? String) ?? "").uppercased()
            let state: Game.State = (rawState == "LIVE" || rawState == "CRIT") ? .live
                : ((rawState == "OFF" || rawState == "FINAL") ? .finished : .upcoming)
            let start = date(g["startTimeUTC"])
            let statusText = fallbackStatus(state: state, raw: "", start: start)
            func side(_ t: [String: Any]) -> Team? {
                let place = ((t["placeName"] as? [String: Any])?["default"] as? String) ?? ""
                let common = ((t["commonName"] as? [String: Any])?["default"] as? String) ?? ""
                let abbr = (t["abbrev"] as? String) ?? ""
                let full = [place, common].filter { !$0.isEmpty }.joined(separator: " ")
                guard !full.isEmpty else { return nil }
                let scoreInt = Flex.int(t["score"])
                let score = (state == .upcoming && scoreInt == nil) ? "" : (scoreInt.map(String.init) ?? "")
                return Team(name: full, nickname: common.isEmpty ? full : common,
                            shortName: common.isEmpty ? full : common, location: place, abbr: abbr, score: score, logo: nil)
            }
            guard let away = side(awayRaw), let home = side(homeRaw) else { return nil }
            var names: [String] = []
            var seen = Set<String>()
            for tv in (g["tvBroadcasts"] as? [[String: Any]]) ?? [] {
                guard let code = (tv["network"] as? String)?.trimmingCharacters(in: .whitespaces), !code.isEmpty else { continue }
                let mapped = nhlNames[code] ?? code
                if seen.insert(mapped.lowercased()).inserted { names.append(mapped) }
            }
            return Game(id: "nhl-\(id)", league: league, start: start, state: state, statusText: statusText,
                        away: away, home: home, broadcasters: names)
        }
    }

    private static func mlbFallback(league: League, day: String) async -> [Game] {
        guard let isoDay = isoDay(from: day),
              let url = URL(string: "https://statsapi.mlb.com/api/v1/schedule?sportId=1&date=\(isoDay)&hydrate=linescore,broadcasts(all)"),
              let root = await getJSON(url) as? [String: Any],
              let dates = root["dates"] as? [[String: Any]] else { return [] }
        var out: [Game] = []
        for dateNode in dates {
            for g in (dateNode["games"] as? [[String: Any]]) ?? [] {
                guard let id = Flex.string(g["gamePk"]),
                      let teams = g["teams"] as? [String: Any],
                      let awayNode = teams["away"] as? [String: Any],
                      let homeNode = teams["home"] as? [String: Any] else { continue }
                let statusNode = g["status"] as? [String: Any]
                let abstract = (statusNode?["abstractGameState"] as? String) ?? ""
                let state: Game.State = abstract == "Live" ? .live : (abstract == "Final" ? .finished : .upcoming)
                let start = date(g["gameDate"])
                let statusText = fallbackStatus(state: state, raw: (statusNode?["detailedState"] as? String) ?? "", start: start)
                func side(_ node: [String: Any]) -> Team? {
                    let t = node["team"] as? [String: Any]
                    let full = (t?["name"] as? String) ?? ""
                    guard !full.isEmpty else { return nil }
                    let nick = full.split(separator: " ").last.map(String.init) ?? full
                    let scoreInt = Flex.int(node["score"])
                    let score = (state == .upcoming && scoreInt == nil) ? "" : (scoreInt.map(String.init) ?? "")
                    return Team(name: full, nickname: nick, shortName: nick, location: "", abbr: "", score: score, logo: nil)
                }
                guard let away = side(awayNode), let home = side(homeNode) else { continue }
                var names: [String] = []
                var seen = Set<String>()
                for b in (g["broadcasts"] as? [[String: Any]]) ?? [] where (b["type"] as? String)?.uppercased() == "TV" {
                    if let name = b["name"] as? String, !name.isEmpty, seen.insert(name.lowercased()).inserted { names.append(name) }
                }
                out.append(Game(id: "mlb-\(id)", league: league, start: start, state: state, statusText: statusText,
                                away: away, home: home, broadcasters: names))
            }
        }
        return out
    }

    private static func fallbackStatus(state: Game.State, raw: String, start: Date?) -> String {
        switch state {
        case .live: return raw.isEmpty ? "Live" : raw
        case .finished: return raw.isEmpty ? "Final" : raw
        case .upcoming: return start?.formatted(date: .omitted, time: .shortened) ?? raw
        }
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
