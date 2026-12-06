import Foundation

/// Groups the provider's categories into a tree, worked out from the names every time they load,
/// so it keeps up when the provider renames or adds categories.
///
/// Everything A to Z (names starting with a number first):
/// 24/7 · Country (Canada, UK, USA…, and Foreign › Brazil, Mexico…) · Movies · Sports (4K, leagues, countries,
/// streaming services) · other shared prefixes (like a provider's own brand) · Other (categories that fit nowhere else).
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
    static let ppvGroup = "PPV"
    /// Sports from other countries (Sports › International › Argentina), so Sports itself stays leagues and your countries.
    static let internationalGroup = "International"

    // MARK: Building

    static func build(_ categories: [ChannelCategory]) -> [Node] {
        // 1. Every group each category belongs in. Country and prefix groups are "candidates": they only count
        //    when at least two categories land in them.
        var final: [String: [[String]]] = [:]
        var candidate: [String: [String]] = [:]
        var counts: [String: Int] = [:]
        for cat in categories {
            let name = cat.name
            let prefix = split(name).prefix
            // 3.6: one reading of the country for every provider (codes, names, flags; see `country`).
            // PPV is never a country: it sits in Sports › PPV only.
            let ppv = isPPV(name)
            let place = (ppv || isAllDay(name)) ? nil : country(name)
            var paths: [[String]] = []
            if isAllDay(name) { paths.append([allDayGroup]) }
            if let place, !place.own {
                // Always kept, even a country with one category (it then sits directly under Foreign).
                paths.append([countryGroup, foreignGroup, place.name])
            }
            if isUHD(name) {
                paths.append([sportsGroup, "4K"])
            } else if ppv {
                paths.append([sportsGroup, ppvGroup])
            } else if isSports(name) {
                paths.append(sportsPath(name, place))
            }
            if isMovies(name) { paths.append([moviesGroup]) }
            final[cat.id] = paths
            // Your own country ("UK | Sports" is also under Country › UK) or a shared prefix (a provider's brand).
            if let place, place.own {
                candidate[cat.id] = [countryGroup, place.name]
            } else if place == nil, let prefix, !ppv, !isAllDay(name), paths.isEmpty {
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

    /// Full category name, except the prefix is dropped when the group is already that prefix
    /// ("CA | Entertainment" shows as "Entertainment" under CA, but "IE | Sports" stays whole under Sports).
    private static func leaf(_ cat: ChannelCategory, group: String?) -> Node {
        if let group, let place = country(cat.name), place.name == group {
            return Node(id: cat.id, name: place.rest, children: [], categories: [cat])
        }
        let parts = split(cat.name)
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

    /// Characters that end a category's prefix: "UK | Sports", "ARG: Deportes", "US ┃ NBA", "BIH » Sport". "|" wins over ":".
    private static let separators = ["|", "｜", "┃", "│", "▎", "▏", ":", "»", "➾", "➔", "→", "•", "★", "✪", "◉"]
    private static let separatorSet = CharacterSet(charactersIn: separators.joined())
    private static let restTrim = separatorSet.union(.whitespacesAndNewlines).union(CharacterSet(charactersIn: "-–"))

    /// "UK | Sky Sports" → ("UK", "Sky Sports"). Also splits on ":" and the other separators above.
    static func split(_ raw: String) -> (prefix: String?, rest: String) {
        let name = raw.trimmingCharacters(in: separatorSet.union(.whitespacesAndNewlines))
        for separator in separators {
            if let range = name.range(of: separator) {
                let head = name[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
                let tail = name[range.upperBound...].trimmingCharacters(in: restTrim)
                if !head.isEmpty && head.count <= 24 {
                    return (head, tail.isEmpty ? name : tail)
                }
            }
        }
        return (nil, name)
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    /// Sports from other countries under International › that country; then by league; then your own countries
    /// (USA, UK, Canada…); then a provider prefix; else under Streaming services.
    private static func sportsPath(_ name: String, _ place: Place?) -> [String] {
        if let place, !place.own { return [sportsGroup, internationalGroup, place.name] }
        if let league = league(name) { return [sportsGroup, league] }
        if let place { return [sportsGroup, place.name] }
        if let prefix = split(name).prefix, !prefix.lowercased().contains("sport") { return [sportsGroup, prefix.uppercased()] }
        return [sportsGroup, servicesGroup, serviceKey(name)]
    }

    static func isAllDay(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("24/7") || lower.contains("24-7") || lower.contains("24x7") || words(name).contains("247")
    }

    static func isUHD(_ name: String) -> Bool {
        let w = Set(words(name))
        return !w.isDisjoint(with: ["4k", "uhd", "2160p", "2160"]) || name.contains("ᵁᴴᴰ") || name.contains("⁴ᴷ")
    }

    /// Pay-per-view and event categories: Sports › PPV, never a country.
    static func isPPV(_ name: String) -> Bool {
        let lower = name.lowercased()
        return words(name).contains("ppv") || lower.contains("pay per view") || lower.contains("pay-per-view")
    }

    // MARK: Countries

    /// The country (or language) a category is for, worked out the same way for every provider: a prefix before a
    /// separator ("BIH | Sport", "ARG: Deportes", "USA SPORTS | ESPN"), a code in brackets ("[US] ESPN"), a leading
    /// code with no separator ("USA NBA", "ARG - TyC"), a flag (🇦🇷), or a name that starts with a country ("Brazil Globo").
    /// Two- and three-letter ISO codes and the usual sports codes (GER, NED, SUI…) all work. `rest` is the name without it.
    struct Place: Equatable {
        let name: String
        /// English-speaking (USA, UK, Canada…): under Country, not Country › Foreign.
        let own: Bool
        let rest: String
    }

    private struct Entry { let name: String; let own: Bool }

    /// Display name (* = English-speaking) = codes and names. The same table as Android's Categories.
    private static let table = """
USA*=us,usa,united states
UK*=uk,gb,gbr,england,united kingdom,britain,great britain,scotland,wales
Canada*=ca,can,canada
Australia*=au,aus,australia
New Zealand*=nz,nzl,new zealand
Ireland*=ie,irl,ireland
Caribbean*=car,carib,caribbean
Arabic=ar,arb,arab,arabic,arabia
Latino=lat,latam,latino,latin,latina
Ex-Yu=exyu,ex-yu
Balkan=balkan
Africa=afr,africa,african
Brazil=br,bra,brazil,brasil,brazilian
Mexico=mx,mex,mexico,mexican
Argentina=arg,argentina
Spain=es,esp,spain,espana
Portugal=pt,prt,por,portugal
France=fr,fra,france
Germany=de,deu,ger,germany,deutschland
Italy=it,ita,italy,italia
Netherlands=nl,nld,ned,netherlands,holland
Belgium=be,bel,belgium
Luxembourg=lu,lux,luxembourg
Switzerland=ch,che,sui,switzerland,swiss
Austria=at,aut,austria
Poland=pl,pol,poland,polska
Czechia=cz,cze,czech,czechia
Slovakia=sk,svk,slovakia
Hungary=hu,hun,hungary
Romania=ro,rou,rom,romania
Bulgaria=bg,bgr,bul,bulgaria
Serbia=rs,srb,serbia
Croatia=hr,hrv,cro,croatia
Bosnia=ba,bih,bosnia
Montenegro=mne,montenegro
Macedonia=mk,mkd,macedonia
Slovenia=si,svn,slo,slovenia
Albania=al,alb,albania
Kosovo=xk,kos,kosovo
Greece=gr,grc,gre,greece,greek
Cyprus=cy,cyp,cyprus
Malta=mt,mlt,malta
Turkey=tr,tur,turkey,turkiye
Russia=ru,rus,russia
Ukraine=ua,ukr,ukraine
Belarus=by,blr,belarus
Lithuania=lt,ltu,lithuania
Latvia=lv,lva,latvia
Estonia=ee,est,estonia
Finland=fi,fin,finland
Sweden=se,swe,sweden
Norway=no,nor,norway
Denmark=dk,dnk,den,denmark
Iceland=is,isl,iceland
Nordic=nordic,scandinavia
Georgia=ge
Armenia=arm,armenia
Azerbaijan=az,aze,azerbaijan
Kazakhstan=kz,kaz,kazakhstan
Uzbekistan=uz,uzb,uzbekistan
Israel=il,isr,israel
Iran=ir,irn,iran,persian,farsi
Iraq=iq,irq,iraq
Syria=sy,syr,syria
Lebanon=lb,lbn,lebanon
Jordan=jo,jor
Saudi Arabia=sa,sau,ksa,saudi
UAE=ae,uae,emirates
Qatar=qa,qat,qatar
Kuwait=kw,kwt,kuwait
Bahrain=bh,bhr,bahrain
Oman=om,omn,oman
Yemen=ye,yem,yemen
Egypt=eg,egy,egypt
Morocco=ma,mar,morocco,maroc
Algeria=dz,dza,alg,algeria
Tunisia=tn,tun,tunisia
Libya=ly,lby,libya
Nigeria=ng,nga,nigeria
Ghana=gh,gha,ghana
Kenya=ke,ken,kenya
Ethiopia=et,eth,ethiopia
Somalia=so,som,somalia,somali
South Africa=za,zaf,rsa,south africa
India=in,ind,india,indian,hindi,punjabi,tamil,telugu
Pakistan=pk,pak,pakistan,urdu
Bangladesh=bd,bgd,bangladesh,bangla
Sri Lanka=lk,lka,sri lanka
Nepal=np,npl,nepal
Afghanistan=af,afg,afghanistan,afghan
Kurdish=ku,kurdish
Philippines=ph,phl,phi,philippines,filipino
Indonesia=id,idn,indonesia
Malaysia=my,mys,malaysia
Singapore=sg,sgp,singapore
Thailand=th,tha,thailand,thai
Vietnam=vn,vnm,vietnam
Cambodia=kh,khm,cambodia
China=cn,chn,china,chinese
Hong Kong=hk,hkg,hong kong
Taiwan=tw,twn,taiwan
Japan=jp,jpn,japan
Korea=kr,kor,korea
Puerto Rico=pr,pri,puerto rico
Dominican Republic=do,dom,dominican
Haiti=ht,hti,haiti
Cuba=cu,cub,cuba
Jamaica=jm,jam,jamaica
Trinidad=tt,tto,trinidad
Costa Rica=cr,cri,costa rica
Panama=pa,pan,panama
Nicaragua=ni,nic,nicaragua
Honduras=hn,hnd,honduras
El Salvador=sv,slv,el salvador
Guatemala=gt,gtm,guatemala
Colombia=co,col,colombia
Venezuela=ve,ven,venezuela
Ecuador=ec,ecu,ecuador
Peru=pe,per,peru
Bolivia=bo,bol,bolivia
Chile=cl,chile
Uruguay=uy,ury,uru,uruguay
Paraguay=py,pry,par,paraguay
Quebec=quebec
Russian=russian
Spanish=spanish
Portuguese=portuguese
French=french,francais
German=german
Italian=italian
"""

    private static let lookup: [String: Entry] = {
        var map: [String: Entry] = [:]
        for line in table.split(separator: "\n") {
            guard let eq = line.firstIndex(of: "=") else { continue }
            var display = String(line[..<eq])
            let own = display.hasSuffix("*")
            if own { display.removeLast() }
            for token in line[line.index(after: eq)...].split(separator: ",") {
                map[token.trimmingCharacters(in: .whitespaces)] = Entry(name: display, own: own)
            }
        }
        return map
    }()

    /// Country names (not codes), longest first, for "Brazil Globo" and "Costa Rica | …".
    private static let names: [String] = lookup.keys.filter { $0.count >= 4 && $0 != "arab" }.sorted { $0.count > $1.count }

    /// Three-letter codes that are also common words or team/time abbreviations: only taken before a separator.
    private static let bareExceptions: Set<String> = ["and", "are", "per", "col", "dom", "mar", "pan", "jam", "cub", "den",
                                                      "par", "rom", "est", "arm", "ind", "ken", "can"]

    private static let tokenTrim = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-")).inverted

    private static func entry(_ token: String) -> Entry? {
        lookup[token.lowercased().trimmingCharacters(in: tokenTrim)]
    }

    /// A whole phrase: "BIH", "Costa Rica", "USA SPORTS" (first word), "SPORTS ARG" (last word).
    private static func phrase(_ text: String) -> Entry? {
        let t = text.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        if let e = entry(t) { return e }
        let lower = t.lowercased()
        if let n = names.first(where: { lower.hasPrefix($0 + " ") }) { return lookup[n] }
        let parts = t.split(separator: " ").map(String.init)
        if parts.count > 1 {
            for w in [parts[0], parts[parts.count - 1]] {
                // A short code inside a longer prefix only counts in capitals ("US NBA", not "In Play").
                if w.count <= 3 && w != w.uppercased() { continue }
                if let e = entry(w) { return e }
            }
        }
        return nil
    }

    /// The first flag in the name, as a two-letter code, and the name without it.
    private static func flag(_ name: String) -> (code: String, without: String)? {
        let scalars = Array(name.unicodeScalars)
        guard scalars.count > 1 else { return nil }
        for i in 0..<(scalars.count - 1) {
            let a = Int(scalars[i].value) - 0x1F1E6, b = Int(scalars[i + 1].value) - 0x1F1E6
            if (0...25).contains(a) && (0...25).contains(b) {
                let code = String([Character(UnicodeScalar(UInt8(97 + a))), Character(UnicodeScalar(UInt8(97 + b)))])
                var rest = String.UnicodeScalarView()
                rest.append(contentsOf: scalars[..<i])
                rest.append(contentsOf: scalars[(i + 2)...])
                return (code, String(rest).trimmingCharacters(in: restTrim))
            }
        }
        return nil
    }

    static func country(_ raw: String) -> Place? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        // A flag anywhere: 🇦🇷 ARG | TyC → Argentina.
        if let f = flag(name), let e = lookup[f.code == "gb" ? "uk" : f.code] {
            let inner = country(f.without)
            let rest = inner?.name == e.name ? inner!.rest : f.without
            return Place(name: e.name, own: e.own, rest: rest.isEmpty ? name : rest)
        }
        let (prefix, rest) = split(name)
        if let prefix {
            if let e = phrase(prefix) { return Place(name: e.name, own: e.own, rest: rest) }
            // "SPORTS | ARG": a plain prefix and just a country after it.
            if let e = entry(rest) { return Place(name: e.name, own: e.own, rest: prefix) }
            return nil
        }
        // "[US] ESPN", "(ARG) TyC"
        if name.hasPrefix("[") || name.hasPrefix("("), let close = name.firstIndex(where: { $0 == "]" || $0 == ")" }),
           name.distance(from: name.startIndex, to: close) > 1,
           let e = entry(String(name[name.index(after: name.startIndex)..<close])) {
            let after = name[name.index(after: close)...].trimmingCharacters(in: restTrim)
            return Place(name: e.name, own: e.own, rest: after.isEmpty ? name : after)
        }
        // "USA NBA", "ARG - TyC": a leading code in capitals.
        let first = String(name.prefix(while: { $0.isLetter }))
        if (2...3).contains(first.count), first == first.uppercased(), first.count < name.count {
            let lower = first.lowercased()
            let next = name[name.index(name.startIndex, offsetBy: first.count)]
            if let e = lookup[lower], !next.isLetter, !next.isNumber,
               (first.count == 3 && !bareExceptions.contains(lower)) || (e.own && lower != "can") {
                let after = name.dropFirst(first.count).trimmingCharacters(in: restTrim)
                return Place(name: e.name, own: e.own, rest: after.isEmpty ? name : after)
            }
        }
        // "Brazil Globo", "Costa Rica"
        let lower = name.lowercased()
        if let n = names.first(where: { lower == $0 || lower.hasPrefix($0 + " ") }), let e = lookup[n] {
            let after = name.dropFirst(n.count).trimmingCharacters(in: restTrim)
            return Place(name: e.name, own: e.own, rest: after.isEmpty ? name : after)
        }
        return nil
    }

    /// The country or language of a foreign category ("BR |", "BIH |", "Brazil |", "Latino …"), not US/UK/Canada….
    static func foreignCountry(_ name: String) -> String? {
        guard let place = country(name), !place.own else { return nil }
        return place.name
    }

    // MARK: Sports

    private static let sportWords: Set<String> = [
        "sport", "sports", "nba", "wnba", "nfl", "nhl", "mlb", "ncaa", "ncaaf", "ncaab", "mls", "epl", "soccer",
        "ppv", "ufc", "boxing", "wwe", "wrestling", "mma", "f1", "nascar", "indycar", "motogp", "golf", "tennis",
        "cricket", "rugby", "dazn", "espn", "tsn", "sportsnet", "bein", "redzone", "fanduel", "flosports", "uefa",
        "laliga", "bundesliga", "ligue", "olympics", "efl", "fifa", "ahl", "chl", "hockey", "basketball", "baseball",
        // Other languages (3.6): deportes, esportes, spor, calcio, fudbal…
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
