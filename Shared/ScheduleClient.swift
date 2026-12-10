import Foundation

enum ScheduleError: LocalizedError {
    case badResponse

    var errorDescription: String? {
        "Couldn't read today's schedule."
    }
}

/// Today's games from ESPN's public scoreboard feed.
/// Everything is parsed defensively because the feed is unofficial and can change.
struct ScheduleClient {
    /// All leagues at once. A league that fails is skipped; it throws only if every league fails.
    func games(for leagues: [League], now: Date = Date()) async throws -> [Game] {
        try await schedule(for: leagues, now: now).games
    }

    /// Games plus each league's logo (the version made for dark backgrounds when ESPN has one).
    func schedule(for leagues: [League], now: Date = Date()) async throws -> (games: [Game], logos: [String: URL]) {
        var results: [Game] = []
        var logos: [String: URL] = [:]
        var failures = 0
        await withTaskGroup(of: (String, [Game], URL?)?.self) { group in
            for league in leagues {
                group.addTask {
                    guard let r = try? await leagueSchedule(league, now: now) else { return nil }
                    return (league.id, r.games, r.logo)
                }
            }
            for await item in group {
                if let item {
                    results += item.1
                    if let logo = item.2 { logos[item.0] = logo }
                } else {
                    failures += 1
                }
            }
        }
        if failures == leagues.count && !leagues.isEmpty { throw ScheduleError.badResponse }
        return (results.sorted { ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture) }, logos)
    }

    func games(for league: League, now: Date = Date()) async throws -> [Game] {
        try await leagueSchedule(league, now: now).games
    }

    // MARK: Later days (3.64, Sunny: day tabs on Sports)

    private static var eastern: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        return cal
    }
    private static func dayFormatter() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "yyyyMMdd"
        return f
    }

    /// The sports day `offset` days after today's ("yyyyMMdd", Eastern; the day ends at 5 AM), counted on the calendar.
    static func dayAfter(_ offset: Int, now: Date = Date()) -> String {
        let f = dayFormatter()
        let today = f.date(from: f.string(from: now.addingTimeInterval(-5 * 3600))) ?? now
        return f.string(from: eastern.date(byAdding: .day, value: offset, to: today) ?? today)
    }

    /// "Thu 10th" for a sports day ("yyyyMMdd").
    static func dayLabel(_ day: String) -> String {
        guard let date = dayFormatter().date(from: day) else { return day }
        let n = eastern.component(.day, from: date)
        let suffix = (11...13).contains(n) ? "th" : [1: "st", 2: "nd", 3: "rd"][n % 10] ?? "th"
        let name = DateFormatter()
        name.timeZone = TimeZone(identifier: "America/New_York")
        name.setLocalizedDateFormatFromTemplate("EEE")
        return "\(name.string(from: date)) \(n)\(suffix)"
    }

    /// Each later day's games by "league|day", kept 30 minutes (only start times until the day comes).
    @MainActor private static var later: [String: (at: Date, games: [Game])] = [:]

    /// 3.64: every league's games on a later sports day. Cricket only has today's feed, so it's left out.
    @MainActor
    func games(on day: String, for leagues: [League], now: Date = Date()) async -> [Game] {
        var results: [Game] = []
        var fetch: [League] = []
        for league in leagues where !league.path.isEmpty && league.id != "cricket" {
            if let kept = Self.later["\(league.id)|\(day)"], now.timeIntervalSince(kept.at) < 30 * 60 {
                results += kept.games
            } else {
                fetch.append(league)
            }
        }
        let fetched = await withTaskGroup(of: (String, [Game]?).self) { group -> [(String, [Game]?)] in
            for league in fetch {
                group.addTask { (league.id, try? await leagueSchedule(league, now: now, day: day).games) }
            }
            var out: [(String, [Game]?)] = []
            for await r in group { out.append(r) }
            return out
        }
        for (id, games) in fetched {
            let key = "\(id)|\(day)"
            if let games {
                Self.later[key] = (now, games)
                results += games
            } else if let kept = Self.later[key] {
                results += kept.games
            }
        }
        return results.sorted { ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture) }
    }

    private func leagueSchedule(_ league: League, now: Date, day on: String? = nil) async throws -> (games: [Game], logo: URL?) {
        if league.path.isEmpty { return ([], nil) }          // guide-only sports (pickleball)
        if league.id == "cricket" { return try await cricketSchedule(league, now: now) }
        // Treat the "sports day" as ending at 5 AM Eastern, so late West Coast games still show after midnight.
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = TimeZone(identifier: "America/New_York")
        day.dateFormat = "yyyyMMdd"
        let dayString = on ?? day.string(from: now.addingTimeInterval(-5 * 3600))

        guard let url = URL(string: "https://site.api.espn.com/apis/site/v2/sports/\(league.path)/scoreboard?dates=\(dayString)") else {
            throw ScheduleError.badResponse
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let events = root["events"] as? [[String: Any]] else {
            throw ScheduleError.badResponse
        }
        let logos = ((root["leagues"] as? [[String: Any]])?.first?["logos"] as? [[String: Any]]) ?? []
        let dark = logos.first { (($0["rel"] as? [String]) ?? []).contains("dark") }
        let logo = ((dark ?? logos.first)?["href"] as? String).flatMap(URL.init(string:))
        return (events.compactMap { parse($0, league: league) }, logo)
    }

    /// Series names worth showing: internationals ("India tour of New Zealand") and the big T20 leagues.
    private static let majorCricket = try! NSRegularExpression(
        pattern: "tour of|world cup|champions trophy|premier league|big bash|super league|the hundred|sa20|caribbean|ilt20|major league cricket|test championship|asia cup|super smash",
        options: [.caseInsensitive])

    /// Cricket: ESPN's live list of current matches across every series, keeping the major ones.
    private func cricketSchedule(_ league: League, now: Date) async throws -> (games: [Game], logo: URL?) {
        guard let url = URL(string: "https://site.api.espn.com/apis/personalized/v2/scoreboard/header?sport=cricket") else {
            throw ScheduleError.badResponse
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let sports = root["sports"] as? [[String: Any]], let sport = sports.first else {
            throw ScheduleError.badResponse
        }
        let logo = ((sport["logos"] as? [[String: Any]])?.first?["href"] as? String).flatMap(URL.init(string:))
        var games: [Game] = []
        for series in (sport["leagues"] as? [[String: Any]]) ?? [] {
            let seriesName = (series["name"] as? String) ?? ""
            let range = NSRange(seriesName.startIndex..., in: seriesName)
            guard Self.majorCricket.firstMatch(in: seriesName, range: range) != nil else { continue }
            for event in (series["events"] as? [[String: Any]]) ?? [] {
                let competitors = (event["competitors"] as? [[String: Any]]) ?? []
                func side(_ which: String) -> Team? {
                    guard let c = competitors.first(where: { ($0["homeAway"] as? String) == which }) else { return nil }
                    let name = (c["displayName"] as? String) ?? (c["name"] as? String) ?? ""
                    guard !name.isEmpty else { return nil }
                    return Team(name: name, nickname: name, shortName: name, location: (c["location"] as? String) ?? "",
                                abbr: (c["abbreviation"] as? String) ?? "", score: Flex.string(c["score"]) ?? "",
                                logo: (c["logo"] as? String).flatMap(URL.init(string:)))
                }
                guard let home = side("home"), let away = side("away") else { continue }
                let type = ((event["fullStatus"] as? [String: Any])?["type"] as? [String: Any]) ?? [:]
                let raw = (type["state"] as? String) ?? "pre"
                let detail = (type["shortDetail"] as? String) ?? (type["description"] as? String) ?? ""
                let start = parseDate(event["date"] as? String)
                let state: Game.State = raw == "in" ? .live : (raw == "post" ? .finished : .upcoming)
                // Today only: live matches, ones starting within a day, and ones that finished in the last 12 hours.
                if state == .upcoming, let start, start.timeIntervalSince(now) > 24 * 3600 { continue }
                if state == .finished, let end = parseDate(event["endDate"] as? String) ?? start,
                   now.timeIntervalSince(end) > 12 * 3600 { continue }
                var game = Game(id: "cricket-\(Flex.string(event["id"]) ?? UUID().uuidString)", league: league, start: start,
                                state: state, statusText: detail.isEmpty ? (state == .live ? "Live" : "") : detail,
                                away: away, home: home, broadcasters: [])
                game.venue = seriesName
                games.append(game)
            }
        }
        return (games, logo)
    }

    private func parse(_ event: [String: Any], league: League) -> Game? {
        if league.isEvent { return parseEvent(event, league: league) }
        guard let id = Flex.string(event["id"]),
              let comp = (event["competitions"] as? [[String: Any]])?.first,
              let competitors = comp["competitors"] as? [[String: Any]], competitors.count >= 2 else { return nil }
        let homeRaw = competitors.first(where: { ($0["homeAway"] as? String) == "home" }) ?? competitors[0]
        let awayRaw = competitors.first(where: { ($0["homeAway"] as? String) == "away" }) ?? competitors[1]
        guard let home = team(homeRaw), let away = team(awayRaw) else { return nil }

        let start = parseDate(event["date"] as? String)
        let type = (event["status"] as? [String: Any])?["type"] as? [String: Any]
        let stateRaw = (type?["state"] as? String) ?? "pre"
        let detail = (type?["shortDetail"] as? String) ?? ""

        let state: Game.State
        let statusText: String
        switch stateRaw {
        case "in":
            state = .live
            statusText = detail.isEmpty ? "Live" : detail
        case "post":
            state = .finished
            statusText = detail.isEmpty ? "Final" : detail
        default:
            state = .upcoming
            if let start {
                statusText = start.formatted(date: .omitted, time: .shortened)
            } else {
                statusText = detail
            }
        }

        var names: [String] = []
        for b in (comp["broadcasts"] as? [[String: Any]]) ?? [] {
            names += (b["names"] as? [String]) ?? []
        }
        for g in (comp["geoBroadcasts"] as? [[String: Any]]) ?? [] {
            if let media = g["media"] as? [String: Any], let name = media["shortName"] as? String {
                names.append(name)
            }
        }
        var seen = Set<String>()
        let broadcasters = names.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }

        var venue = ""
        if let v = comp["venue"] as? [String: Any] {
            let name = (v["fullName"] as? String) ?? ""
            let address = v["address"] as? [String: Any]
            let place = [address?["city"] as? String, address?["state"] as? String].compactMap { $0 }.joined(separator: ", ")
            venue = [name, place].filter { !$0.isEmpty }.joined(separator: " · ")
        }

        var game = Game(id: "\(league.id)-\(id)", league: league, start: start, state: state, statusText: statusText,
                        away: away, home: home, broadcasters: broadcasters, venue: venue)
        if state == .live, let s = event["status"] as? [String: Any] {
            game.progress = GameProgress.of(path: league.path, period: Flex.int(s["period"]) ?? 0,
                                            clock: Flex.double(s["clock"]) ?? 0, detail: detail)
        }
        return game
    }

    // MARK: Events (UFC cards, tennis and golf tournaments, races)

    private func status(_ node: [String: Any]?) -> (state: Game.State, text: String) {
        let type = (node?["status"] as? [String: Any])?["type"] as? [String: Any]
        let raw = (type?["state"] as? String) ?? "pre"
        let detail = (type?["shortDetail"] as? String) ?? ""
        switch raw {
        case "in": return (.live, detail.isEmpty ? "Live" : detail)
        case "post": return (.finished, detail.isEmpty ? "Final" : detail)
        default: return (.upcoming, detail)
        }
    }

    private func athleteName(_ competitor: [String: Any]) -> String {
        let athlete = competitor["athlete"] as? [String: Any]
        return (athlete?["displayName"] as? String) ?? (athlete?["shortName"] as? String)
            ?? ((competitor["team"] as? [String: Any])?["displayName"] as? String) ?? ""
    }

    private func athlete(_ competitor: [String: Any]) -> Team? {
        let name = athleteName(competitor)
        guard !name.isEmpty else { return nil }
        let athlete = competitor["athlete"] as? [String: Any]
        let last = name.split(separator: " ").last.map(String.init) ?? name
        let initials = name.split(separator: " ").compactMap(\.first).map(String.init).joined()
        let flag = ((athlete?["flag"] as? [String: Any])?["href"] as? String).flatMap(URL.init(string:))
        return Team(name: name, nickname: last, shortName: name, location: "", abbr: String(initials.prefix(3)),
                    score: Flex.string(competitor["score"]) ?? "", logo: flag)
    }

    /// Every competition in the event, including ones nested in groupings (tennis draws).
    private func competitions(_ event: [String: Any]) -> [[String: Any]] {
        var out = (event["competitions"] as? [[String: Any]]) ?? []
        for g in (event["groupings"] as? [[String: Any]]) ?? [] {
            out += (g["competitions"] as? [[String: Any]]) ?? []
        }
        return out
    }

    private func parseEvent(_ event: [String: Any], league: League) -> Game? {
        guard let id = Flex.string(event["id"]) else { return nil }
        let name = (event["name"] as? String) ?? (event["shortName"] as? String) ?? league.name
        let comps = competitions(event)
        var start = parseDate(event["date"] as? String)
        var (state, statusText) = status(event)
        var detail = ""
        var away = Team.none, home = Team.none

        switch league.sport {
        case .motorsport:
            // The session that's on now, else the next one, else the last one.
            let live = comps.first { status($0).state == .live }
            let next = comps.filter { status($0).state == .upcoming }
                .min { (parseDate($0["date"] as? String) ?? .distantFuture) < (parseDate($1["date"] as? String) ?? .distantFuture) }
            if let session = live ?? next ?? comps.last {
                let type = session["type"] as? [String: Any]
                detail = (type?["text"] as? String) ?? (type?["abbreviation"] as? String) ?? ""
                start = parseDate(session["date"] as? String) ?? start
                (state, statusText) = status(session)
            }
        case .fighting:
            // The main event is the last fight on the card.
            if let main = comps.last, let sides = main["competitors"] as? [[String: Any]], sides.count >= 2,
               let a = athlete(sides[0]), let b = athlete(sides[1]) {
                away = a
                home = b
                detail = "Main event: \(a.name) vs \(b.name)"
            }
        case .tennis:
            let live = comps.filter { status($0).state == .live }
            if let match = live.first, let sides = match["competitors"] as? [[String: Any]], sides.count >= 2 {
                detail = "\(athleteName(sides[0])) vs \(athleteName(sides[1]))"
                if live.count > 1 { detail += " + \(live.count - 1) more live" }
            }
        case .golf:
            if let field = comps.first?["competitors"] as? [[String: Any]] {
                let ordered = field.sorted { (Flex.int($0["order"]) ?? 999) < (Flex.int($1["order"]) ?? 999) }
                if let leader = ordered.first {
                    let score = Flex.string(leader["score"]) ?? ""
                    detail = "Leader: \(athleteName(leader))" + (score.isEmpty ? "" : " \(score)")
                }
            }
        default:
            break
        }

        if state == .upcoming, let start {
            statusText = start.formatted(date: .omitted, time: .shortened)
        }

        var names: [String] = []
        for comp in comps.prefix(3) {
            for b in (comp["broadcasts"] as? [[String: Any]]) ?? [] { names += (b["names"] as? [String]) ?? [] }
            for g in (comp["geoBroadcasts"] as? [[String: Any]]) ?? [] {
                if let n = (g["media"] as? [String: Any])?["shortName"] as? String { names.append(n) }
            }
        }
        var seen = Set<String>()
        let broadcasters = names.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }

        return Game(id: "\(league.id)-\(id)", league: league, start: start, state: state, statusText: statusText,
                    away: away, home: home, broadcasters: broadcasters,
                    isEvent: true, eventTitle: name, eventDetail: detail)
    }

    private func team(_ competitor: [String: Any]) -> Team? {
        guard let t = competitor["team"] as? [String: Any] else { return nil }
        let display = (t["displayName"] as? String) ?? (t["name"] as? String) ?? ""
        guard !display.isEmpty else { return nil }
        let nickname = (t["name"] as? String) ?? (t["shortDisplayName"] as? String) ?? display
        return Team(name: display,
                    nickname: nickname,
                    shortName: (t["shortDisplayName"] as? String) ?? nickname,
                    location: (t["location"] as? String) ?? "",
                    abbr: (t["abbreviation"] as? String) ?? "",
                    score: Flex.string(competitor["score"]) ?? "",
                    logo: (t["logo"] as? String).flatMap(URL.init(string:)),
                    record: ((competitor["records"] as? [[String: Any]])?.first?["summary"] as? String) ?? "",
                    linescores: ((competitor["linescores"] as? [[String: Any]]) ?? []).compactMap { line in
                        (line["displayValue"] as? String) ?? Flex.string(line["value"])
                    })
    }

    /// Made once (a formatter per event was slow with hundreds of games).
    private static let espnDateFormats: [DateFormatter] = ["yyyy-MM-dd'T'HH:mm'Z'", "yyyy-MM-dd'T'HH:mm:ss'Z'"].map { format in
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = format
        return f
    }

    private func parseDate(_ text: String?) -> Date? {
        guard let text else { return nil }
        for f in Self.espnDateFormats {
            if let d = f.date(from: text) { return d }
        }
        return nil
    }
}
