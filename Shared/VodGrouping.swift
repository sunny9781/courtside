import Foundation

/// The sorting dictionary (Android 3.22; Apple 3.35): Shared/sorting.json, made by android/sorting_dictionary.py (the
/// same file as Android's assets/sorting.json). Place words → country folder, and genre, sports, streaming-service and
/// quality words, in many languages. VodGrouping asks it first and keeps its own rules as the backup.
enum SortingDictionary {
    private(set) static var places: [String: String] = [:]
    private(set) static var genres: Set<String> = []
    private(set) static var sports: Set<String> = []
    private(set) static var services: Set<String> = []
    private(set) static var quality: Set<String> = []
    private(set) static var generic: Set<String> = []
    /// Android's `VodGrouping.world`: every country and language name in English (from Java's locale data), lowercase →
    /// folder. Kept as a file (Shared/vod-world.json, made by scripts/grouping/make_expected.py) so both apps agree.
    private(set) static var world: [String: String] = [:]
    private static var loaded = false

    static func load(bundle: Bundle = .main) {
        guard !loaded else { return }
        loaded = true
        if let url = bundle.url(forResource: "sorting", withExtension: "json") { load(sorting: url) }
        if let url = bundle.url(forResource: "vod-world", withExtension: "json") { load(world: url) }
    }

    static func load(sorting url: URL) {
        guard let data = try? Data(contentsOf: url),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        places = o["places"] as? [String: String] ?? [:]
        func set(_ k: String) -> Set<String> { Set(o[k] as? [String] ?? []) }
        genres = set("genres"); sports = set("sports"); services = set("services"); quality = set("quality")
        generic = set("generic")
        loaded = true
    }

    static func load(world url: URL) {
        guard let data = try? Data(contentsOf: url),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return }
        world = o
    }

    /// Lowercase words without accents ("Películas Acción" → [peliculas, accion]).
    static func words(_ text: String) -> [String] {
        let plain = String(String.UnicodeScalarView(text.lowercased().decomposedStringWithCompatibilityMapping.unicodeScalars
            .filter { $0.properties.generalCategory != .nonspacingMark }))
        return plain.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    /// Every 1–3 word phrase of a name, longest first: what the dictionary is looked up by.
    static func phrases(_ text: String) -> [String] {
        let w = words(text)
        var out: [String] = []
        for n in stride(from: 3, through: 1, by: -1) where w.count >= n {
            for i in 0...(w.count - n) { out.append(w[i..<(i + n)].joined(separator: " ")) }
        }
        return out
    }

    static func place(_ text: String) -> String? { phrases(text).lazy.compactMap { places[$0] }.first }
    static func isGenre(_ text: String) -> Bool { phrases(text).contains { genres.contains($0) } }
    static func isSports(_ text: String) -> Bool { phrases(text).contains { sports.contains($0) } }
    static func isService(_ text: String) -> Bool { phrases(text).contains { services.contains($0) } }
    static func isQuality(_ text: String) -> Bool { phrases(text).contains { quality.contains($0) } }
}

/// Tidies a provider's film or show categories for the Movies / TV Shows lists, from their names alone (a port of
/// Android's VodGrouping.kt; keep the two in step, check.yml compares them):
/// - Favourites first. Until you change them, the New releases categories are the favourites.
/// - Folders of like categories: Genres, Countries (› each country › its categories), Sports, Streaming services,
///   4K & 3D (a folder only with at least two categories), then name-based folders (Server 1/2/3 → Server).
/// - Folders and categories together A–Z by the name you see.
/// A country that labels most of the categories (an English-speaking one) is the provider's main one: those stay out
/// of Countries.
enum VodGrouping {
    indirect enum Row: Identifiable {
        case folder(key: String, name: String, rows: [Row])
        case cat(VodCategory)

        var id: String {
            switch self {
            case .folder(let key, _, _): return key
            case .cat(let c): return c.key
            }
        }

        var label: String {
            switch self {
            case .folder(_, let name, _): return name
            case .cat(let c): return c.label
            }
        }

        /// Every category under a folder (just itself for a category).
        var cats: [VodCategory] {
            switch self {
            case .folder(_, _, let rows): return rows.flatMap(\.cats)
            case .cat(let c): return [c]
            }
        }
    }

    struct Result {
        let top: [VodCategory]
        let rows: [Row]

        /// The folders a category sits in, outermost first (to open them when that category is selected).
        func foldersOf(_ catKey: String?) -> [String] {
            func walk(_ rows: [Row]) -> [String]? {
                for r in rows {
                    if case .folder(let key, _, let inner) = r, r.cats.contains(where: { $0.key == catKey }) {
                        return [key] + (walk(inner) ?? [])
                    }
                }
                return nil
            }
            return walk(rows) ?? []
        }
    }

    static let genresFolder = "Genres"
    static let sportsFolder = "Sports"
    static let countriesFolder = "Countries"
    static let servicesFolder = "Streaming services"
    static let qualityFolder = "4K & 3D"
    private static let folderOrder = [genresFolder, countriesFolder, sportsFolder, servicesFolder, qualityFolder]

    static func words(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "+" })
            .map { w -> String in var t = Substring(w); while t.last == "+" { t = t.dropLast() }; return String(t) }
            .filter { !$0.isEmpty }
    }

    private static let newPhrases = ["new release", "new releases", "latest", "recently added", "just added", "new arrivals",
        "new movies", "new films", "new series", "new shows", "new episodes", "nouveautés", "nouveautes", "estrenos",
        "lançamentos", "lancamentos", "neuerscheinungen", "novità", "yeni"]

    static func isNewReleases(_ name: String) -> Bool {
        let lower = name.lowercased()
        if newPhrases.contains(where: { lower.contains($0) }) { return true }
        let w = words(Categories.split(name).rest)
        return w.first == "new"
    }

    private static let genreWords: Set<String> = [
        "action", "adventure", "animation", "animated", "anime", "cartoon", "cartoons", "comedy", "comedies", "crime",
        "documentary", "documentaries", "docs", "drama", "dramas", "family", "fantasy", "history", "historical",
        "horror", "kids", "children", "musical", "music", "mystery", "romance", "romantic", "sci", "scifi", "science",
        "thriller", "thrillers", "war", "western", "westerns", "biography", "biopic", "sport", "sports", "christmas",
        "holiday", "superhero", "superheroes", "teen", "reality", "talk", "stand", "standup", "suspense", "classic",
        "classics", "martial", "bollywood", "nollywood", "telenovela", "telenovelas", "novelas", "soap", "soaps",
        "dubbed", "accion", "acción", "comedia", "terror", "infantil", "familia", "aventura", "suspenso", "animacion",
        "animación", "documental", "documentales", "romantica", "romántica", "guerra", "comédie", "drame", "horreur",
        "familial", "jeunesse", "dessin", "dessins", "komödie", "krimi", "kinder", "aksiyon", "komedi", "korku", "dram",
    ]
    private static let genrePhrases = ["sci-fi", "sci fi", "science fiction", "stand-up", "stand up", "true crime",
        "film noir", "martial arts", "kung fu", "kung-fu", "kungfu"]

    private static let serviceWords: Set<String> = ["netflix", "disney", "hbo", "max", "hulu", "apple", "prime", "amazon",
        "paramount", "peacock", "starz", "showtime", "crave", "britbox", "acorn", "shudder", "crunchyroll", "mubi",
        "discovery", "mgm", "amc", "fx", "nat", "youtube", "tubi", "pluto", "osn", "shahid", "zee5", "hotstar", "viaplay",
        "canal", "movistar", "globoplay", "skyshowtime", "now", "stan", "binge", "videoland", "ziggo", "rtl", "sky"]
    private static let shortServices: Set<String> = ["max", "now", "sky", "nat", "apple", "prime", "canal", "fx", "rtl", "amc"]
    private static let leadServices: Set<String> = ["max", "now", "sky", "apple", "prime", "canal", "fx", "rtl", "amc"]

    private static func isGenre(_ text: String) -> Bool {
        let lower = text.lowercased()
        return SortingDictionary.isGenre(text) || words(text).contains { genreWords.contains($0) }
            || genrePhrases.contains { lower.contains($0) }
    }

    private static func isService(_ text: String) -> Bool {
        if SortingDictionary.isService(text) { return true }
        let w = words(text)
        let lower = text.lowercased()
        // "Max" or "Now" alone are too common as words: only as the whole name or with "+"/"tv".
        return w.contains { serviceWords.contains($0) && !shortServices.contains($0) }
            || (w.first.map { leadServices.contains($0) } ?? false) && w.count <= 3
            || lower.contains("nat geo") || lower.contains("apple tv") || lower.contains("prime video")
    }

    /// Language words as film and show categories use them, anywhere in the name ("Movies - Kannada"), and the
    /// country folder each goes in (India › Punjabi, Hindi…).
    private static let languages: [String: String] = {
        let table = """
        India=kannada,malayalam,marathi,gujarati,odia,oriya,punjabi,tamil,telugu,hindi,bhojpuri,bollywood,tollywood,kollywood,desi;\
        Bangladesh=bengali,bangla;Pakistan=urdu,pakistani;Nepal=nepali;Sri Lanka=sinhala,sinhalese;Afghanistan=pashto,dari,afghan;\
        Iran=persian,farsi,iranian;Kurdish=kurdish;Arabic=arabic,arab,khaleeji;Turkey=turkish,turkce,türkçe,dizi,diziler;\
        Armenia=armenian;Israel=hebrew,israeli;Greece=greek;Albania=albanian,shqip;Russia=russian;Ukraine=ukrainian;\
        Poland=polish,polski;Czechia=czech;Hungary=hungarian;Romania=romanian;Bulgaria=bulgarian;Serbia=serbian;\
        Croatia=croatian;Bosnia=bosnian;Slovenia=slovenian;Macedonia=macedonian;Balkan=balkan,yugoslav,exyu;\
        Germany=german,deutsch,deutsche;France=french,francais,français;Italy=italian,italiano,italiani;\
        Spain=spanish,espanol,español,castellano;Latino=latino,latina,latam;Mexico=mexican;\
        Portugal=portuguese,portugues,português;Brazil=brazilian,brasileiro,brasil;Netherlands=dutch,nederlands;\
        Sweden=swedish,svenska;Norway=norwegian,norsk;Denmark=danish,dansk;Finland=finnish,suomi;Iceland=icelandic;\
        Nordic=nordic,scandinavian;Korea=korean;Japan=japanese;China=chinese,mandarin;\
        Hong Kong=cantonese;Taiwan=taiwanese;Thailand=thai;Vietnam=vietnamese;Philippines=filipino,tagalog,pinoy;\
        Indonesia=indonesian;Malaysia=malay;Somalia=somali;Ethiopia=amharic;Kenya=swahili;South Africa=afrikaans;\
        Africa=african,nollywood,nigerian,ghanaian;Caribbean=caribbean;English=english
        """
        var map: [String: String] = [:]
        for entry in table.split(separator: ";") {
            let parts = entry.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let name = parts[0].trimmingCharacters(in: .whitespaces)
            for t in parts[1].split(separator: ",") { map[t.trimmingCharacters(in: .whitespaces)] = name }
        }
        return map
    }()

    /// Short capitals that look like country codes but aren't, in "XX - …".
    private static let notCodes: Set<String> = ["TV", "HD", "SD", "FHD", "UHD", "VOD", "NEW", "TOP", "ALL", "KID", "DOC",
        "PPV", "BOX", "MIX", "OLD", "HOT", "BEST", "VIP", "AZ", "XXX", "MP4", "MKV"]
    private static let codeDash = try! NSRegularExpression(pattern: #"^\[?([A-Z]{2,3})\]?\s*[-–—]\s*(.+)$"#)
    private static let dashCode = try! NSRegularExpression(pattern: #"^(.+?)\s*[-–—(\[]\s*([A-Z]{2,3})[)\]]?\s*$"#)

    /// A two- or three-letter code as a country ("TR" → Turkey), checked the way EPG categories are.
    private static func code(_ c: String) -> Categories.Country? {
        guard !notCodes.contains(c), let country = Categories.country(c + " | x"), country.rest == "x" else { return nil }
        return country
    }

    /// The country (or language) a category is for, wherever it is in the name, and the name without it.
    static func place(_ name: String) -> (country: String, rest: String)? {
        let country = Categories.country(name)
        if let p = SortingDictionary.place(name) { return (canonical(p), country?.rest ?? name) }
        let w = words(name)
        if let c = w.lazy.compactMap({ languages[$0] }).first { return (canonical(c), country?.rest ?? name) }
        if let country { return (country.name, country.rest) }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let g = codeDash.groups(trimmed), let c = code(g[1]) {
            return (c.name, g[2].trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if let g = dashCode.groups(trimmed), let c = code(g[2]) {
            return (c.name, g[1].trimmingCharacters(in: .whitespacesAndNewlines))
        }
        // Any country or language name anywhere in the name ("Movies India", "South Korea Drama"): longest first.
        for n in stride(from: 3, through: 1, by: -1) where w.count >= n {
            for i in 0...(w.count - n) {
                if let hit = SortingDictionary.world[w[i..<(i + n)].joined(separator: " ")] { return (hit, name) }
            }
        }
        return nil
    }

    /// One spelling per country, the EPG's where it has one ("United States" → USA).
    static func canonical(_ n: String) -> String {
        if let c = Categories.country(n) { return c.name }
        if let space = n.lastIndex(of: " ") {
            let last = String(n[n.index(after: space)...])
            if last != n, let c = Categories.country(last) { return c.name }
        }
        return n
    }

    private static func isQuality(_ text: String) -> Bool {
        let w = words(text)
        return SortingDictionary.isQuality(text) || Categories.isUHD(text) || w.contains("3d") || w.contains("hdr")
            || w.contains("dolby")
    }

    private static func byName(_ a: VodCategory, _ b: VodCategory) -> Bool {
        NaturalOrder.less(a.label.lowercased(), b.label.lowercased())
    }

    private static func topOrder(_ top: [VodCategory]) -> [VodCategory] {
        top.sorted { a, b in
            let na = isNewReleases(a.name), nb = isNewReleases(b.name)
            if na != nb { return na }
            return byName(a, b)
        }
    }

    /// Group Categories off: favourites, then every category A–Z.
    static func flat(_ cats: [VodCategory], favourites: Set<String>) -> Result {
        let top = cats.filter { favourites.contains($0.key) }
        let rest = cats.filter { !favourites.contains($0.key) }
        return Result(top: topOrder(top), rows: rest.sorted(by: byName).map { .cat($0) })
    }

    /// Where "Move to folder" can put a category: a folder name, "Countries/<country>", or "" (no folder).
    static let moveTargets = [genresFolder, sportsFolder, servicesFolder, qualityFolder]

    static func isSportsName(_ name: String) -> Bool { CategoryGrouping.isSports(name) || SortingDictionary.isSports(name) }

    private static let mainPlaces: Set<String> = ["USA", "UK", "Canada", "Australia", "Ireland", "New Zealand", "English"]

    static func build(_ kind: VodKind, _ cats: [VodCategory], favourites: Set<String>, moved: [String: String] = [:]) -> Result {
        var places: [String: (country: String, rest: String)] = [:]
        for c in cats { if let p = place(c.name) { places[c.key] = p } }
        // The provider's main language or country: on more than half the categories (an English-speaking one).
        var counts: [String: Int] = [:]
        var firstSeen: [String] = []
        for c in cats { if let p = places[c.key] { if counts[p.country] == nil { firstSeen.append(p.country) }; counts[p.country, default: 0] += 1 } }
        var main: String?
        if let best = firstSeen.max(by: { (counts[$0] ?? 0) < (counts[$1] ?? 0) }), (counts[best] ?? 0) * 2 > cats.count,
           mainPlaces.contains(best) {
            main = best
        }

        var top: [VodCategory] = []
        var bucketOrder: [String] = []
        var buckets: [String: [VodCategory]] = [:]
        func put(_ folder: String, _ cat: VodCategory) {
            if buckets[folder] == nil { bucketOrder.append(folder) }
            buckets[folder, default: []].append(cat)
        }
        var loose: [VodCategory] = []
        var unfoldered: [VodCategory] = []
        var forced: Set<String> = []
        for cat in cats {
            if favourites.contains(cat.key) { top.append(cat); continue }
            if let to = moved[cat.key] {
                if to.isEmpty {
                    unfoldered.append(cat)
                } else if to.hasPrefix(countriesFolder + "/") {
                    places[cat.key] = (String(to.dropFirst(countriesFolder.count + 1)), cat.name)
                    put(countriesFolder, cat); forced.insert(countriesFolder)
                } else {
                    put(to, cat); forced.insert(to)
                }
                continue
            }
            let place = places[cat.key]
            let rest = place?.rest ?? Categories.split(cat.name).rest
            let folder: String?
            if isSportsName(cat.name) { folder = sportsFolder }
            else if let place, place.country != main { folder = countriesFolder }
            else if isQuality(cat.name) { folder = qualityFolder }
            else if isService(rest) { folder = servicesFolder }
            else if isGenre(rest) { folder = genresFolder }
            else { folder = nil }
            if let folder { put(folder, cat) } else { loose.append(cat) }
        }
        let prefix = "folder:\(kind.rawValue):"
        var folders: [Row] = []
        for name in folderOrder {
            guard let members = buckets[name] else { continue }
            if members.count < 2 && !forced.contains(name) { loose.append(contentsOf: members); continue }
            let rows: [Row]
            if name == countriesFolder {
                var order: [String] = []
                var byCountry: [String: [VodCategory]] = [:]
                for m in members {
                    let c = places[m.key]!.country
                    if byCountry[c] == nil { order.append(c) }
                    byCountry[c, default: []].append(m)
                }
                rows = order.sorted { NaturalOrder.less($0.lowercased(), $1.lowercased()) }.map { country in
                    let list = byCountry[country]!
                    return list.count == 1 ? .cat(list[0])
                        : .folder(key: "\(prefix)\(name)/\(country)", name: country, rows: list.sorted(by: byName).map { .cat($0) })
                }
            } else {
                rows = members.sorted(by: byName).map { .cat($0) }
            }
            folders.append(.folder(key: prefix + name, name: name, rows: alphabetical(rows)))
        }
        // Name-based folders: categories that differ only by a number ("Server 1", "Server 2" → Server), then ones
        // that start with the same word (3+).
        var auto: [Row] = []
        var rest = loose
        for pass in 0...1 {
            var order: [String?] = []
            var groups: [String?: [VodCategory]] = [:]
            for c in rest {
                let k = pass == 0 ? numberStem(c.label) : firstWord(c.label)
                if groups[k] == nil { order.append(k) }
                groups[k, default: []].append(c)
            }
            var keep: [VodCategory] = []
            for stem in order {
                let list = groups[stem]!
                let min = pass == 0 ? 2 : 3
                guard let stem, list.count >= min else { keep.append(contentsOf: list); continue }
                let title = displayStem(list[0].label, numbers: pass == 0)
                auto.append(.folder(key: "\(prefix)auto/\(stem)", name: title, rows: list.sorted(by: byName).map { .cat($0) }))
            }
            rest = keep
        }
        let autoSorted = auto.sorted { NaturalOrder.less($0.label.lowercased(), $1.label.lowercased()) }
        return Result(top: topOrder(top), rows: alphabetical(folders + autoSorted + (rest + unfoldered).map { .cat($0) }))
    }

    private static func alphabetical(_ rows: [Row]) -> [Row] {
        rows.sorted { NaturalOrder.less($0.label.lowercased(), $1.label.lowercased()) }
    }

    private static let digitsRE = try! NSRegularExpression(pattern: #"\d+"#)
    private static let edgesRE = try! NSRegularExpression(pattern: #"^[\s\p{P}\p{S}]+|[\s\p{P}\p{S}]+$"#)

    /// The text before the first run of digits (nil when there are none).
    private static func beforeDigits(_ name: String) -> String? {
        guard let m = digitsRE.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
              let r = Range(m.range, in: name) else { return nil }
        return String(name[..<r.lowerBound])
    }

    /// "Server 1", "SERVER-02", "Server #3" → "server"; nil when the name has no number or nothing but numbers.
    private static func numberStem(_ name: String) -> String? {
        guard let before = beforeDigits(name) else { return nil }
        let b = words(before).joined(separator: " ")
        if !b.isEmpty { return b }
        let stem = words(digitsRE.replace(name, with: " ")).joined(separator: " ")
        return stem.isEmpty ? nil : stem
    }

    /// Words too general to make a folder of their own.
    private static let generic: Set<String> = ["the", "a", "an", "new", "best", "top", "all", "movies", "movie", "films",
        "film", "series", "tv", "shows", "show", "vod", "hd", "fhd", "uhd", "sd", "my", "our", "most", "latest", "classic", "old"]

    private static func firstWord(_ name: String) -> String? {
        guard let w = words(name).first, w.count >= 3, !generic.contains(w), !SortingDictionary.generic.contains(w),
              !w.contains(where: \.isNumber) else { return nil }
        return w
    }

    /// The folder's name as the provider writes it: "Server", "Marvel".
    private static func displayStem(_ name: String, numbers: Bool) -> String {
        if numbers {
            var s = edgesRE.replace(beforeDigits(name) ?? name, with: "")
            if s.isEmpty { s = digitsRE.replace(name, with: " ") }
            s = spacesTrim(edgesRE.replace(s, with: ""))
            return s.isEmpty ? name : s
        }
        return name.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "+" }).first.map(String.init) ?? name
    }

    private static func spacesTrim(_ s: String) -> String {
        s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
