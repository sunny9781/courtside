import Foundation

/// Groups the provider's categories into a tree, worked out from the names every time they load,
/// so it keeps up when the provider renames or adds categories.
///
/// Everything A to Z (names starting with a number first):
/// 24/7 · Country (Canada, UK, USA…, and Foreign › Brazil, Mexico…) · Movies · Sports (4K, PPV, International ›
/// other countries, leagues, your countries, streaming services) · other shared prefixes (like a provider's own brand) · Other (categories that fit nowhere else).
/// A category can sit in more than one group: "UK | Sports" is under both Country › UK and Sports, and
/// "FR | Films" under both Country › Foreign › France and Movies.
enum CategoryGrouping {
    struct Node: Identifiable, Hashable {
        let id: String
        let name: String
        let children: [Node]
        /// Every provider category under this node (just one for a single category).
        let categories: [ChannelCategory]

        var isGroup: Bool { !children.isEmpty }
    }

    static let sportsGroup = "Sports"
    static let countryGroup = "Country"
    static let foreignGroup = "Foreign"
    static let otherGroup = "Other"
    static let moviesGroup = "Movies"
    static let allDayGroup = "24/7"
    static let nodePrefix = "__node:"
    static let servicesGroup = "Streaming services"

    // MARK: Building

    static let ppvGroup = "PPV"
    /// Sports from other countries (Sports › International › Argentina), so Sports itself stays leagues and your countries.
    static let internationalGroup = "International"

    static func build(_ categories: [ChannelCategory]) -> [Node] {
        // 1. Every group each category belongs in. Own-country and prefix groups are "candidates": they only count
        //    when at least two categories land in them.
        // 3.34: one reading of the country for every provider (codes, names, flags; see Categories.country), the same
        // as Android 3.7. PPV is never a country: it sits in Sports › PPV only.
        var final: [String: [[String]]] = [:]
        var candidate: [String: [String]] = [:]
        var counts: [String: Int] = [:]
        for cat in categories {
            let name = cat.name
            let prefix = split(name).prefix
            let ppv = Categories.isPPV(name)
            let allDay = isAllDay(name)
            let country = (ppv || allDay) ? nil : Categories.country(name)
            var paths: [[String]] = []
            if allDay { paths.append([allDayGroup]) }
            if let country, !country.own { paths.append([countryGroup, foreignGroup, country.name]) }
            if isUHD(name) {
                paths.append([sportsGroup, "4K"])
            } else if ppv {
                paths.append([sportsGroup, ppvGroup])
            } else if isSports(name) {
                paths.append(sportsPath(name, country))
            }
            if isMovies(name) { paths.append([moviesGroup]) }
            final[cat.id] = paths
            if let country, country.own {
                candidate[cat.id] = [countryGroup, country.name]
            } else if country == nil, let prefix, !ppv, !allDay, paths.isEmpty {
                candidate[cat.id] = [prefix]
            }
            if let c = candidate[cat.id] { counts[c.joined(separator: "/"), default: 0] += 1 }
        }

        // 2. A country or prefix with a single category doesn't make a group; anything with no group goes to Other.
        var items: [(ChannelCategory, [String])] = []
        for cat in categories {
            var paths = final[cat.id] ?? []
            if let c = candidate[cat.id], (counts[c.joined(separator: "/")] ?? 0) > 1 { paths.append(c) }
            if paths.isEmpty { paths = [[otherGroup]] }
            for path in paths { items.append((cat, path)) }
        }

        return sorted(makeNodes(items, parentPath: [], depth: 0))
    }

    private static let movieWords: Set<String> = ["movie", "movies", "film", "films", "cinema", "cine", "kino",
                                                  "peliculas", "filmes", "vod", "boxoffice"]

    static func isMovies(_ name: String) -> Bool {
        let lower = name.lowercased()
        return !Set(words(name)).isDisjoint(with: movieWords) || lower.contains("box office")
    }

    /// A to Z at every level, with names starting with a number first.
    private static func sorted(_ nodes: [Node]) -> [Node] {
        nodes.map { n in
            Node(id: n.id, name: n.name, children: Self.sorted(n.children), categories: n.categories)
        }
        .sorted { sortsBefore($0.name, $1.name) }
    }

    /// Finder-style order: numbers before letters, and "2" before "10".
    static func sortsBefore(_ a: String, _ b: String) -> Bool {
        a.localizedStandardCompare(b) == .orderedAscending
    }

    private enum Entry {
        case single(ChannelCategory)
        case bucket(String)
    }

    private static func makeNodes(_ items: [(ChannelCategory, [String])], parentPath: [String], depth: Int) -> [Node] {
        var entries: [Entry] = []
        var buckets: [String: [(ChannelCategory, [String])]] = [:]
        for (cat, path) in items {
            if let key = path.first {
                if buckets[key] == nil { entries.append(.bucket(key)) }
                buckets[key, default: []].append((cat, Array(path.dropFirst())))
            } else {
                entries.append(.single(cat))
            }
        }
        return entries.map { entry -> Node in
            switch entry {
            case .single(let cat):
                return leaf(cat, group: parentPath.last)
            case .bucket(let key):
                let members = buckets[key] ?? []
                if members.count == 1 { return leaf(members[0].0, group: parentPath.last) }
                var seen = Set<String>()
                let unique = members.map(\.0).filter { seen.insert($0.id).inserted }
                let path = parentPath + [key]
                return Node(id: nodePrefix + path.joined(separator: "/"), name: key,
                            children: makeNodes(members, parentPath: path, depth: depth + 1),
                            categories: unique)
            }
        }
    }

    /// Full category name, except the prefix is dropped when the group already says it
    /// ("CA | Entertainment" shows as "Entertainment" under Canada, but "IE | Sports" stays whole under Sports).
    private static func leaf(_ cat: ChannelCategory, group: String?) -> Node {
        let parts = split(cat.name)
        if let group, let c = Categories.country(cat.name), c.name == group {
            return Node(id: cat.id, name: c.rest, children: [], categories: [cat])
        }
        let prefix = parts.prefix?.lowercased()
        let short = group != nil && (prefix == group?.lowercased() || (prefix?.contains("sport") ?? false))
        return Node(id: cat.id, name: short ? parts.rest : cat.name, children: [], categories: [cat])
    }

    static func find(_ id: String, in nodes: [Node]) -> Node? {
        for node in nodes {
            if node.id == id { return node }
            if let hit = find(id, in: node.children) { return hit }
        }
        return nil
    }

    // MARK: Reading names

    /// "UK | Sky Sports" → ("UK", "Sky Sports"). Also splits on ":", "┃", "»" and the other separators providers use.
    static func split(_ raw: String) -> (prefix: String?, rest: String) { Categories.split(raw) }

    private static func words(_ text: String) -> [String] { Categories.words(text) }

    /// Sports from other countries under International › that country; then by league; then your own countries
    /// (USA, UK, Canada…); then a provider prefix; else under Streaming services.
    private static func sportsPath(_ name: String, _ country: Categories.Country?) -> [String] {
        if let country, !country.own { return [sportsGroup, internationalGroup, country.name] }
        if let league = league(name) { return [sportsGroup, league] }
        if let country { return [sportsGroup, country.name] }
        if let prefix = split(name).prefix, !prefix.lowercased().contains("sport") { return [sportsGroup, prefix.uppercased()] }
        return [sportsGroup, servicesGroup, serviceKey(name)]
    }

    static func isAllDay(_ name: String) -> Bool { Categories.isAllDay(name) }
    static func isUHD(_ name: String) -> Bool { Categories.isUHD(name) }
    static func foreignCountry(_ name: String) -> String? { Categories.foreignCountry(name) }

    // MARK: Sports

    private static let sportWords: Set<String> = [
        "sport", "sports", "nba", "wnba", "nfl", "nhl", "mlb", "ncaa", "ncaaf", "ncaab", "mls", "epl", "soccer",
        "ppv", "ufc", "boxing", "wwe", "wrestling", "mma", "f1", "nascar", "indycar", "motogp", "golf", "tennis",
        "cricket", "rugby", "dazn", "espn", "tsn", "sportsnet", "bein", "redzone", "fanduel", "flosports", "uefa",
        "laliga", "bundesliga", "ligue", "olympics", "efl", "fifa", "ahl", "chl", "hockey", "basketball", "baseball",
        // Other languages (3.34, as Android 3.7): deportes, esportes, spor, calcio, fudbal…
        "deportes", "deporte", "deportivo", "esporte", "esportes", "spor", "sporty", "calcio", "futbol", "futebol",
        "fudbal", "nogomet", "football"
    ]

    private static let sportPhrases = ["league pass", "sunday ticket", "center ice", "premier league", "sky sports",
                                       "tnt sports", "champions league", "serie a", "red zone", "mlb tv"]

    static func isSports(_ name: String) -> Bool {
        let lower = name.lowercased()
        return !Set(words(name)).isDisjoint(with: sportWords) || sportPhrases.contains { lower.contains($0) }
    }

    private static let leagues: [(name: String, words: [String], phrases: [String])] = [
        ("WNBA", ["wnba"], []),
        ("NBA", ["nba"], []),
        ("NFL", ["nfl", "redzone"], ["sunday ticket", "red zone"]),
        ("Hockey", ["nhl", "ahl", "chl", "ohl", "whl", "qmjhl", "khl", "hockey"], ["center ice"]),
        ("MLB", ["mlb"], ["mlb tv"]),
        ("NCAA", ["ncaa", "ncaaf", "ncaab", "college"], ["big ten", "sec network", "acc network", "pac-12", "pac 12"]),
        ("Soccer", ["soccer", "epl", "efl", "mls", "laliga", "bundesliga", "ligue", "uefa", "futbol", "fifa", "concacaf",
                     "futebol", "calcio", "fudbal", "nogomet"],
         ["premier league", "champions league", "serie a"]),
        ("Fighting", ["ufc", "boxing", "wwe", "wrestling", "mma"], []),
        ("Motorsport", ["f1", "nascar", "indycar", "motogp", "formula"], []),
        ("Golf", ["golf"], []),
        ("Tennis", ["tennis"], []),
        ("Cricket", ["cricket"], []),
        ("Rugby", ["rugby"], [])
    ]

    /// The league or sport a category name mentions, if any.
    static func league(_ name: String) -> String? {
        let w = Set(words(name))
        let lower = name.lowercased()
        return leagues.first(where: { l in !w.isDisjoint(with: l.words) || l.phrases.contains { lower.contains($0) } })?.name
    }

    private static let regionSuffixes: Set<String> = ["uk", "us", "usa", "ca", "de", "fr", "es", "it", "au", "nz", "ie",
                                                       "mx", "br", "latam", "intl", "international"]

    /// The service a category belongs to, so its variants sit together:
    /// "DAZN UK (2)", "DAZN CA" and "DAZN" all give "DAZN"; "HBO Max US" gives "HBO Max".
    static func serviceKey(_ name: String) -> String {
        let parts = split(name)
        var rest = (parts.prefix?.lowercased().contains("sport") ?? false) ? parts.rest : name
        if let range = rest.range(of: #"\s*\(\d+\)\s*$"#, options: .regularExpression) {
            rest.removeSubrange(range)
        }
        var pieces = rest.split(separator: " ").map(String.init)
        if pieces.count > 1, let last = pieces.last, regionSuffixes.contains(last.lowercased()) {
            pieces.removeLast()
        }
        let key = pieces.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return key.isEmpty ? name : key
    }
}
