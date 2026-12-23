import Foundation

/// How a game screen lists its streams, the same on every app:
///   4K · PPV (fight cards) · the league's own channels ("NFL Sunday Ticket", "NBA League Pass") · the official
///   broadcasters from the league's home country (USA for the NFL and NBA, Canada then USA for the NHL, UK for
///   the Premier League…) · other English-language countries · unknown country. Foreign-language countries and
///   local stations come back separately, for groups at the bottom that fold open.
/// Within each section the order is steady (3.164, Sunny): the surest matches first, then the provider's own channel
/// order. What's measured while a stream plays (quality, frame rate, stalls) never moves a row.
enum StreamSections {
    /// The sound label for a stream that shows a picture but has no sound (a dead audio feed, 2.17).
    static let noSound = "No sound"

    struct Section: Identifiable, Hashable {
        let name: String
        let streams: [StreamMatch]
        var id: String { name }
    }

    struct Result {
        let sections: [Section]
        /// Foreign-language countries (Spain, Latino, Mexico…), shown together in one group that folds open.
        let foreign: [Section]
        /// Local stations and "usually on" guesses (shown at the bottom when asked for).
        let extras: [StreamMatch]
        var foreignCount: Int { foreign.reduce(0) { $0 + $1.streams.count } }
        static let empty = Result(sections: [], foreign: [], extras: [])
    }

    /// The league's home country (or countries, in order) for broadcasters.
    static func homeCountries(_ league: League) -> [String] {
        switch league.id {
        case "nhl", "nll": return ["Canada", "USA"]
        case "cfl": return ["Canada"]
        case "epl", "ucl", "sixnations", "premrugby", "f1": return ["UK"]
        case "urc": return ["UK", "Ireland"]
        case "laliga": return ["Spain"]
        case "seriea": return ["Italy"]
        case "bundesliga": return ["Germany"]
        case "ligue1", "top14": return ["France"]
        case "afl": return ["Australia"]
        case "atp", "wta", "cricket", "pickleball", "boxing": return []
        default: return ["USA"]
        }
    }

    static let englishCountries: [String] = ["USA", "Canada", "UK", "Ireland", "Australia", "New Zealand", "Caribbean"]

    /// The country to file a stream under: the matcher's, else a foreign language/country from the name
    /// ("LATINO | ESPN" → Latino).
    static func country(of match: StreamMatch) -> String? {
        if let c = match.country { return c }
        return CategoryGrouping.foreignCountry(match.channel.categoryName)
            ?? CategoryGrouping.foreignCountry(match.channel.name)
    }

    /// Words that mark a foreign-language channel even in an English-speaking country's category:
    /// "CA | French", "US | Latino", "RDS", "TVA Sports".
    private static let languageWords: [String: String] = [
        "french": "French", "francais": "French", "français": "French", "quebec": "French", "québec": "French",
        "rds": "French", "tva": "French",
        "latino": "Latino", "latin": "Latino", "spanish": "Spanish", "espanol": "Spanish", "español": "Spanish",
        "deportes": "Spanish", "portuguese": "Portuguese", "arabic": "Arabic", "hindi": "Hindi", "punjabi": "Punjabi",
        "italian": "Italian", "german": "German"
    ]

    /// The language of a foreign-language channel, from its category or name.
    static func language(of match: StreamMatch) -> String? {
        for text in [match.channel.categoryName, match.channel.name] {
            let words = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            if let hit = words.lazy.compactMap({ languageWords[$0] }).first { return hit }
        }
        return nil
    }

    static func isForeign(_ match: StreamMatch, home: [String]) -> Bool {
        if language(of: match) != nil { return true }
        guard let c = country(of: match) else { return false }
        return !englishCountries.contains(c) && !home.contains(c)
    }

    /// The section a foreign stream goes in: its language ("French" for "CA | French") or its country.
    private static func foreignGroup(_ match: StreamMatch) -> String {
        if let lang = language(of: match), match.country == nil || englishCountries.contains(match.country ?? "") {
            return lang
        }
        return country(of: match) ?? language(of: match) ?? "Other"
    }

    /// The league's own category: "NFL Sunday Ticket", "US | NBA League Pass", "NHL Center Ice".
    static func isLeagueChannel(_ match: StreamMatch, league: League) -> Bool {
        let cat = match.channel.categoryName.lowercased()
        let words = Set(cat.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        if words.contains(league.name.lowercased()) || cat.contains(league.name.lowercased()) { return true }
        // Short, specific keywords only ("nfl", "nba"); words like "college" or "premier" are too loose.
        return league.keywords.contains { $0.count <= 4 && $0.count >= 3 && words.contains($0) }
    }

    /// 4 = 4K, 3 = 1080p, 2 = 720p / HD (and unknown), 1 = SD.
    static func qualityRank(_ m: StreamMatch, measured: [Int: String]) -> Int {
        switch measured[m.channel.id] {
        case "4K"?: return 4
        case "1080p"?: return 3
        case "720p"?, "HD"?: return 2
        case "SD"?, "576p"?, "480p"?: return 1
        default: return m.qualityRank
        }
    }

    /// The surest match first, then the provider's channel number, then the name. Nothing in it changes by playing a stream.
    static func steady(_ list: [StreamMatch]) -> [StreamMatch] {
        list.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            let na = a.channel.number ?? .max, nb = b.channel.number ?? .max
            if na != nb { return na < nb }
            if a.channel.name != b.channel.name { return a.channel.name < b.channel.name }
            return a.channel.id < b.channel.id
        }
    }

    /// 3.37: the game screens read their sections many times per redraw (categories, the list, focus); this keeps
    /// the last build and only builds again when what it's made from changes.
    final class Memo {
        private struct Key: Equatable {
            let all: [StreamMatch]; let league: String; let search: String
        }
        private var key: Key?
        private var value: Result = .empty

        func build(_ all: [StreamMatch], league: League, search: String = "") -> Result {
            let k = Key(all: all, league: league.id, search: search)
            if k == key { return value }
            key = k
            value = StreamSections.build(all, league: league, search: search)
            return value
        }
    }

    static func build(_ all: [StreamMatch], league: League, search: String = "") -> Result {
        // Event sports (motorsport, golf, tennis, fights): a 4K channel the guide doesn't confirm is still listed up top
        // under 4K (4K channels carry these events, and the guide often names the race only as "F2 Feature Race").
        func shown(_ m: StreamMatch) -> Bool { !m.hidden || (league.isEvent && m.is4K) }
        let main = all.filter(shown)
        let base = main.isEmpty ? all : main
        let extras = main.isEmpty ? [] : all.filter { !shown($0) }
        let home = homeCountries(league)

        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        func matchesSearch(_ m: StreamMatch) -> Bool {
            query.isEmpty || m.channel.name.lowercased().contains(query) || m.channel.categoryName.lowercased().contains(query)
        }

        let found = base.filter(matchesSearch)
        let list = found.filter { !isForeign($0, home: home) }
        let foreignList = found.filter { isForeign($0, home: home) }

        var used = Set<Int>()
        var sections: [Section] = []
        func take(_ name: String, _ pick: (StreamMatch) -> Bool) {
            let picked = list.filter { !used.contains($0.id) && pick($0) }
            guard !picked.isEmpty else { return }
            picked.forEach { used.insert($0.id) }
            sections.append(Section(name: name, streams: steady(picked)))
        }

        take("4K") { $0.is4K }
        if league.sport == .fighting { take("PPV") { $0.isPPV } }
        take("\(league.name) channels") { isLeagueChannel($0, league: league) }
        for c in home { take(c) { country(of: $0) == c } }
        for c in englishCountries where !home.contains(c) { take(c) { country(of: $0) == c } }
        take("Other") { _ in true }

        // Foreign-language countries, biggest first.
        let byCountry = Dictionary(grouping: foreignList, by: { foreignGroup($0) })
        let foreign = byCountry.keys
            .sorted { ((byCountry[$0]?.count ?? 0), $1) > ((byCountry[$1]?.count ?? 0), $0) }
            .map { Section(name: $0, streams: steady(byCountry[$0] ?? [])) }

        return Result(sections: sections, foreign: foreign,
                      extras: steady(extras.filter(matchesSearch)))
    }
}

extension StreamMatch {
    /// Any sign this stream is 4K, for picking the one to start with.
    func looksUHD(_ measured: [Int: String]) -> Bool {
        is4K || quality == "4K" || measured[channel.id] == "4K"
            || CategoryGrouping.isUHD(channel.name) || CategoryGrouping.isUHD(channel.categoryName)
    }

    /// 4K only when the channel's own name says so ("4K", "UHD", "2160p", "ᵁᴴᴰ"): the category or a guessed quality isn't enough.
    var is4K: Bool {
        let upper = channel.name.uppercased()
        if upper.contains("4K") || upper.contains("2160P") { return true }
        if ["ᵁᴴᴰ", "ᵘʰᵈ", "⁴ᴷ", "⁴ᵏ"].contains(where: { channel.name.contains($0) }) { return true }
        return upper.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains("UHD")
    }
}
