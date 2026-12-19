import Foundation

enum ScheduleError: LocalizedError {
    case badResponse

    var errorDescription: String? {
        "Couldn't read today's schedule."
    }
}

struct ScheduleResult {
    let games: [Game]
    let logos: [String: URL]
    let failedLeagues: Set<String>
    let usedFallback: Bool
}

/// Today's games from ESPN's public scoreboard feed, with official league fallbacks and disk caching (3.94).
/// Everything is parsed defensively because the feed is unofficial and can change.
struct ScheduleClient {
    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    private static let maxConcurrent = 4

    /// All leagues at once. A league that fails is skipped; it throws only if every league fails.
    func games(for leagues: [League], now: Date = Date()) async throws -> [Game] {
        try await schedule(for: leagues, now: now).games
    }

    /// Games plus each league's logo (the version made for dark backgrounds when ESPN has one).
    func schedule(for leagues: [League], now: Date = Date()) async throws -> (games: [Game], logos: [String: URL]) {
        let res = await scheduleDetailed(for: leagues, now: now)
        let activeCount = leagues.filter { !$0.path.isEmpty }.count
        if activeCount > 0 && res.failedLeagues.count >= activeCount && res.games.isEmpty {
            throw ScheduleError.badResponse
        }
        return (res.games, res.logos)
    }

    /// 3.94: Fetches leagues in small batches (favourite/top sports first), retries on ESPN's backup host, and
    /// falls back to official NBA/NHL/MLB schedules if ESPN is blocked or unreachable.
    func scheduleDetailed(for leagues: [League], now: Date = Date()) async -> ScheduleResult {
        let ordered = orderedByUserPreference(leagues)
        let today = Self.dayAfter(0, now: now)
        var results: [Game] = []
        var logos: [String: URL] = [:]
        var failed: Set<String> = []
        var usedFallback = false

        await withTaskGroup(of: (String, [Game], URL?, Bool, Bool).self) { group in
            var next = 0
            func enqueueNext() {
                while next < ordered.count {
                    let league = ordered[next]
                    next += 1
                    if league.path.isEmpty { continue }
                    group.addTask {
                        if let r = try? await leagueSchedule(league, now: now) {
                            return (league.id, r.games, r.logo, false, false)
                        }
                        let fallback = await BroadcastSources.fallbackGames(for: league, day: today, now: now)
                        if !fallback.isEmpty {
                            return (league.id, fallback, nil, false, true)
                        }
                        return (league.id, [], nil, true, false)
                    }
                    break
                }
            }
            for _ in 0..<Self.maxConcurrent { enqueueNext() }
            for await (id, games, logo, isFailed, fb) in group {
                if isFailed {
                    failed.insert(id)
                } else {
                    results += games
                    if let logo { logos[id] = logo }
                    if fb { usedFallback = true }
                }
                enqueueNext()
            }
        }
        return ScheduleResult(
            games: results.sorted { ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture) },
            logos: logos,
            failedLeagues: failed,
            usedFallback: usedFallback
        )
    }

    func games(for league: League, now: Date = Date()) async throws -> [Game] {
        try await leagueSchedule(league, now: now).games
    }

    private func orderedByUserPreference(_ leagues: [League]) -> [League] {
        let rank = Dictionary(uniqueKeysWithValues: Sport.savedOrder.enumerated().map { ($1, $0) })
        return leagues.sorted { (rank[$0.sport] ?? 999) < (rank[$1.sport] ?? 999) }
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
    /// 3.118: Hide scores switched: the kept later days are downloaded again (they may hold scores, or lack them).
    @MainActor static func forgetLater() { later = [:] }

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
            let ordered = orderedByUserPreference(fetch)
            var next = 0
            func enqueueNext() {
                guard next < ordered.count else { return }
                let league = ordered[next]
                next += 1
                group.addTask {
                    if let r = try? await leagueSchedule(league, now: now, day: day) {
                        return (league.id, r.games)
                    }
                    let fb = await BroadcastSources.fallbackGames(for: league, day: day, now: now)
                    return (league.id, fb.isEmpty ? nil : fb)
                }
            }
            for _ in 0..<Self.maxConcurrent { enqueueNext() }
            var out: [(String, [Game]?)] = []
            for await r in group {
                out.append(r)
                enqueueNext()
            }
            return out
        }
        var diskFallback: [Game]? = nil
        var freshGames: [Game] = []
        for (id, games) in fetched {
            let key = "\(id)|\(day)"
            if let games {
                Self.later[key] = (now, games)
                results += games
                freshGames += games
            } else if let kept = Self.later[key] {
                results += kept.games
            } else {
                if diskFallback == nil { diskFallback = ScheduleCache.load(day: day, now: now).games }
                results += (diskFallback ?? []).filter { $0.league.id == id }
            }
        }
        if !freshGames.isEmpty {
            let toSave = freshGames
            Task.detached(priority: .utility) { ScheduleCache.save(day: day, games: toSave, logos: [:]) }
        }
        return results.sorted { ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture) }
    }

    private func fetchESPN(path: String) async throws -> Data {
        for host in ["https://site.api.espn.com/", "https://site.web.api.espn.com/"] {
            guard let url = URL(string: host + path) else { continue }
            var request = URLRequest(url: url)
            request.timeoutInterval = 12
            request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            if let (data, resp) = try? await URLSession.shared.data(for: request),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                return data
            }
        }
        throw ScheduleError.badResponse
    }

    /// ESPN's college scoreboards only list "featured" games unless asked for the whole division (men's and women's D1 = 50, FBS = 80).
    static func collegeGroups(_ leagueID: String) -> String {
        switch leagueID {
        case "ncaam", "ncaaw": return "&groups=50&limit=400"
        case "ncaaf": return "&groups=80&limit=400"
        default: return ""
        }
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

        let data = try await fetchESPN(path: "apis/site/v2/sports/\(league.path)/scoreboard?dates=\(dayString)\(Self.collegeGroups(league.id))")
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let events = root["events"] as? [[String: Any]] else {
            throw ScheduleError.badResponse
        }
        let logos = ((root["leagues"] as? [[String: Any]])?.first?["logos"] as? [[String: Any]]) ?? []
        let dark = logos.first { (($0["rel"] as? [String]) ?? []).contains("dark") }
        let logo = ((dark ?? logos.first)?["href"] as? String).flatMap(URL.init(string:))
        // 3.118: with Hide scores on, the scores are dropped here, before anything keeps them.
        return (ScoreGate.clean(events.compactMap { parse($0, league: league) }), logo)
    }

    /// Series names worth showing: internationals ("India tour of New Zealand") and the big T20 leagues.
    private static let majorCricket = try! NSRegularExpression(
        pattern: "tour of|world cup|champions trophy|premier league|big bash|super league|the hundred|sa20|caribbean|ilt20|major league cricket|test championship|asia cup|super smash",
        options: [.caseInsensitive])

    /// Cricket: ESPN's live list of current matches across every series, keeping the major ones.
    private func cricketSchedule(_ league: League, now: Date) async throws -> (games: [Game], logo: URL?) {
        let data = try await fetchESPN(path: "apis/personalized/v2/scoreboard/header?sport=cricket")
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
        return (ScoreGate.clean(games), logo)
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

    /// 3.67: thread-safe ISO-8601 parser (shared DateFormatter was unsafe under concurrent withTaskGroup calls).
    private static let isoFormatter = Date.ISO8601FormatStyle()

    private func parseDate(_ text: String?) -> Date? {
        guard let text else { return nil }
        // ESPN returns either "2026-12-10T23:30Z" (no seconds) or "2026-12-10T23:30:00Z".
        let normalized = (text.count == 17 && text.hasSuffix("Z")) ? String(text.dropLast()) + ":00Z" : text
        return try? Self.isoFormatter.parse(normalized)
    }
}

/// 3.94: Disk cache for daily schedules so game cards appear immediately on launch and survive ESPN/VPN blocks.
enum ScheduleCache {
    private struct CachedTeam: Codable, Equatable {
        let name: String
        let nickname: String
        let shortName: String
        let location: String
        let abbr: String
        let score: String
        let logo: String?
        let record: String
        let linescores: [String]
    }

    private struct CachedGame: Codable, Equatable {
        let id: String
        let leagueID: String
        let start: Date?
        let state: String
        let statusText: String
        let away: CachedTeam
        let home: CachedTeam
        let broadcasters: [String]
        let isEvent: Bool
        let eventTitle: String
        let eventDetail: String
        let venue: String
    }

    private struct Store: Codable, Equatable {
        var days: [String: [CachedGame]] = [:]
        var logos: [String: String] = [:]
    }

    private static let lock = NSLock()

    private static var fileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return appSupport.appendingPathComponent("Courtside", isDirectory: true).appendingPathComponent("schedule-cache.json")
    }

    static func load(day: String, now: Date = Date()) -> (games: [Game], logos: [String: URL]) {
        lock.lock()
        let url = fileURL
        let data = try? Data(contentsOf: url)
        lock.unlock()
        guard let data, let store = try? JSONDecoder().decode(Store.self, from: data) else {
            return ([], [:])
        }
        let byID = Dictionary(uniqueKeysWithValues: League.all.map { ($0.id, $0) })
        let raw = store.days[day] ?? []
        let games = raw.compactMap { c -> Game? in
            guard let league = byID[c.leagueID] else { return nil }
            let rawState = Game.State(rawValue: c.state) ?? .upcoming
            // Promote cached upcoming games whose start time has arrived so Live Now & matching still work offline.
            var state = rawState
            var status = c.statusText
            if rawState == .upcoming, let start = c.start,
               now.timeIntervalSince(start) >= 0, now.timeIntervalSince(start) < 3.5 * 3600 {
                state = .live
                status = "Live (scheduled)"
            }
            func team(_ t: CachedTeam) -> Team {
                Team(name: t.name, nickname: t.nickname, shortName: t.shortName, location: t.location,
                     abbr: t.abbr, score: t.score, logo: t.logo.flatMap(URL.init(string:)),
                     record: t.record, linescores: t.linescores)
            }
            return Game(id: c.id, league: league, start: c.start, state: state, statusText: status,
                        away: team(c.away), home: team(c.home), broadcasters: c.broadcasters,
                        isEvent: c.isEvent, eventTitle: c.eventTitle, eventDetail: c.eventDetail, venue: c.venue)
        }.sorted { ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture) }
        let cleaned = ScoreGate.clean(games)   // 3.118 Hide scores
        var logos: [String: URL] = [:]
        for (k, v) in store.logos {
            if let u = URL(string: v) { logos[k] = u }
        }
        return (cleaned, logos)
    }

    /// Merges `games` by leagueID for `day` so a partial failure never wipes other cached leagues for that day.
    static func save(day: String, games: [Game], logos: [String: URL], now: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        let url = fileURL
        let existing = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Store.self, from: $0) }
        var store = existing ?? Store()
        let keepFrom = ScheduleClient.dayAfter(-1, now: now)
        store.days = store.days.filter { $0.key >= keepFrom }

        func encodeTeam(_ t: Team) -> CachedTeam {
            CachedTeam(name: t.name, nickname: t.nickname, shortName: t.shortName, location: t.location,
                       abbr: t.abbr, score: t.score, logo: t.logo?.absoluteString,
                       record: t.record, linescores: t.linescores)
        }
        let encoded = games.filter { !$0.id.hasPrefix("guide-") }.map { g in
            CachedGame(id: g.id, leagueID: g.league.id, start: g.start, state: g.state.rawValue, statusText: g.statusText,
                       away: encodeTeam(g.away), home: encodeTeam(g.home), broadcasters: g.broadcasters,
                       isEvent: g.isEvent, eventTitle: g.eventTitle, eventDetail: g.eventDetail, venue: g.venue)
        }
        let updatedLeagues = Set(encoded.map(\.leagueID))
        let kept = (store.days[day] ?? []).filter { !updatedLeagues.contains($0.leagueID) }
        store.days[day] = kept + encoded
        // 3.118 Hide scores: nothing saved holds a score (older days included).
        if ScoreGate.hidden {
            func blank(_ t: CachedTeam) -> CachedTeam {
                CachedTeam(name: t.name, nickname: t.nickname, shortName: t.shortName, location: t.location,
                           abbr: t.abbr, score: "", logo: t.logo, record: t.record, linescores: [])
            }
            for (d, list) in store.days {
                store.days[d] = list.map { c in
                    let cricket = c.leagueID == "cricket" && c.state != Game.State.upcoming.rawValue
                    let detail = c.eventDetail.lowercased()
                    let result = detail.hasPrefix("leader") || detail.hasPrefix("winner") || detail.hasPrefix("won")
                    return CachedGame(id: c.id, leagueID: c.leagueID, start: c.start, state: c.state,
                                      statusText: cricket ? (c.state == Game.State.live.rawValue ? "Live" : "Finished") : c.statusText,
                                      away: blank(c.away), home: blank(c.home), broadcasters: c.broadcasters,
                                      isEvent: c.isEvent, eventTitle: c.eventTitle, eventDetail: result ? "" : c.eventDetail,
                                      venue: c.venue)
                }
            }
        }
        for (k, v) in logos { store.logos[k] = v.absoluteString }
        // Logos only for leagues the app still has, so the list can't grow forever.
        let knownIDs = Set(League.all.map(\.id))
        store.logos = store.logos.filter { knownIDs.contains($0.key) }
        // Write only when something changed (it used to be rewritten every minute during live games).
        if let existing, existing == store { return }

        if let data = try? JSONEncoder().encode(store) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }
}
