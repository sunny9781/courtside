import Foundation
import Combine

// Movies & Shows (3.35, Apple; Android 3.1–3.27): the store behind the Movies and TV Shows tabs. A port of Android's
// Vod.kt: the same calls, the same day-long cache on disk, one request at a time, the same Continue watching rules.
// Film and episode addresses contain the login: never log them (the connection log names items by id).

/// A film or a show, as listed in a category. `url`: an M3U film's own address (contains the login).
struct VodItem: Identifiable, Hashable, Codable {
    let kind: VodKind
    let id: Int
    let name: String
    let poster: String?
    let rating: String?
    let year: String?
    let categoryID: String
    var ext: String? = nil
    var url: String? = nil
    /// Release date as the provider gives it ("2024-03-01" or "2024"), for newest first.
    var released: String? = nil
    /// When the provider added it (seconds since 1970; 0 unknown).
    var added: Int64 = 0

    var key: String { (kind == .movie ? "m:" : "s:") + String(id) }
    var posterURL: URL? { poster.flatMap(URL.init(string:)) }
}

struct VodEpisode: Identifiable, Hashable, Codable {
    let id: Int
    let season: Int
    let number: Int
    let title: String
    let ext: String?
    let durationSecs: Int
    let plot: String?
    let still: String?
    /// An M3U episode's own address (contains the login).
    var url: String? = nil

    var key: String { "e:\(id)" }
    var label: String { "S\(season) E\(number)" }
}

struct VodSeason: Hashable {
    let number: Int
    let name: String
    let episodes: [VodEpisode]
}

struct VodDetails: Hashable {
    var plot: String?
    var cast: String?
    var director: String?
    var genre: String?
    var year: String?
    var durationSecs: Int = 0
    var backdrop: String?
    var rating: String?
    var ext: String?
    var seasons: [VodSeason] = []
}

/// What the movie player opens: one film, or an episode followed by the rest of the show (the next ones play on).
struct VodPlay: Identifiable {
    let id = UUID()
    let item: VodItem
    let title: String
    let url: URL
    let key: String
    /// Milliseconds.
    let startAt: Int
    var episode: VodEpisode? = nil
    /// The episodes after this one, each with its address, in order.
    var next: [(VodEpisode, URL)] = []
    /// 3.172: false for a saved live programme, which keeps no place and stays out of Continue watching.
    var saves = true
}

/// Newest release first; the same date (or none) → most recently added first. Undated items after the dated ones.
func vodByRelease(_ list: [VodItem]) -> [VodItem] {
    list.enumerated().sorted { a, b in
        let ra = a.element.released ?? "", rb = b.element.released ?? ""
        if ra != rb { return ra > rb }
        if a.element.added != b.element.added { return a.element.added > b.element.added }
        return a.offset < b.offset
    }.map(\.element)
}

private let yearInNameRE = try! NSRegularExpression(pattern: #"[\s(\[|-]((?:19|20)\d\d)[)\]]?\s*$"#)

/// "(2019)", "- 2019", "2019" at the end of a name (providers that give no date field).
func yearFromName(_ name: String) -> String? { yearInNameRE.groups(name)?[1] }

/// "1h 52m", "42m".
func vodDuration(_ secs: Int) -> String {
    if secs <= 0 { return "" }
    if secs >= 3600 { return "\(secs / 3600)h \((secs % 3600) / 60)m" }
    return "\(max(1, secs / 60))m"
}

/// "1:02:05" or "12:05".
func vodClock(_ ms: Int) -> String {
    let s = max(0, ms / 1000)
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
                     : String(format: "%d:%02d", s / 60, s % 60)
}

/// One request at a time on a lane (some providers count each open request as a connection).
@MainActor
final class AsyncLane {
    private var busy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func run<T>(_ work: () async throws -> T) async rethrows -> T {
        if busy {
            await withCheckedContinuation { waiting.append($0) }
        } else {
            busy = true
        }
        defer {
            if waiting.isEmpty { busy = false } else { waiting.removeFirst().resume() }
        }
        return try await work()
    }
}

/// Where you stopped in each film and episode, and Continue watching, kept on this device per account. A film counts
/// as watched at 92% or with less than 3 minutes left.
struct VodSpot: Codable, Hashable {
    let position: Int   // ms
    let duration: Int   // ms
    let updated: Double // seconds since 1970

    var finished: Bool { duration > 0 && (Double(position) >= Double(duration) * 0.92 || duration - position < 180_000) }
    var fraction: Double { duration > 0 ? min(1, max(0, Double(position) / Double(duration))) : 0 }
}

/// One row of Continue watching: a film, or a show with the episode you're on.
struct VodRecent: Codable, Hashable, Identifiable {
    let item: VodItem
    let episodeID: Int?
    let episodeLabel: String?
    let position: Int
    let duration: Int
    let updated: Double

    var id: String { item.key }
    var fraction: Double { duration > 0 ? min(1, max(0, Double(position) / Double(duration))) : 0 }
}

@MainActor
final class VodStore: ObservableObject {
    static let shared = VodStore()

    static let continueKey = "continue"
    static let searchKey = "search"
    private nonisolated static let day: TimeInterval = 24 * 3600

    private var creds: XtreamCredentials?
    private var owner = ""
    private let defaults = UserDefaults.standard
    private let lane = AsyncLane()
    /// The full film or show list downloads in a lane of its own, so it never holds up the category on screen.
    private let bigLane = AsyncLane()
    private var generation = 0

    /// Called just before a film plays: the live stream stops first (one connection). Set by AppModel.
    var beforePlay: () -> Void = {}
    /// 3.157: (is it locked, what to do once the PIN is right) → true when the PIN is being asked for first.
    var asksPin: (Bool, @escaping () -> Void) -> Bool = { _, _ in false }
    /// 3.157: locked with the parental PIN (the film's own category, when its list has loaded). Set by AppModel.
    var isLocked: (VodItem, VodCategory?) -> Bool = { _, _ in false }
    private func locked(_ item: VodItem) -> Bool {
        isLocked(item, (item.kind == .movie ? movieCategories : seriesCategories).first { $0.id == item.categoryID })
    }

    /// The account has films or series (remembered per account, so the tabs show straight away next time).
    @Published private(set) var available = false
    @Published private(set) var hasMovies = true
    @Published private(set) var hasShows = true
    /// The tab on screen: Movies or TV Shows.
    @Published private(set) var kind: VodKind = .movie
    @Published private(set) var movieCategories: [VodCategory] = []
    @Published private(set) var seriesCategories: [VodCategory] = []
    @Published private(set) var categoriesLoaded = false
    @Published private(set) var categoriesLoading = false
    @Published var error: String?
    /// Category key → its films or shows.
    @Published private(set) var lists: [String: [VodItem]] = [:]
    @Published private(set) var listLoading: Set<String> = []
    /// What the tab shows: a category key, continueKey or searchKey (nil: nothing picked yet / the phone's list).
    @Published var selected: String?
    /// The film or show whose page is open.
    @Published var detail: VodItem?
    @Published private(set) var details: [String: VodDetails] = [:]
    @Published private(set) var detailLoading = false
    @Published private(set) var detailError: String?
    @Published var query = ""
    /// Every film (or show) in one download, kept for a day: once in, every category and search come from it.
    @Published private(set) var everything: [VodKind: [VodItem]] = [:]
    @Published private(set) var everythingLoading: Set<VodKind> = []
    /// The category on screen: requests still waiting their turn are dropped once you've moved on.
    private var wanted: String?
    /// What the movie player is playing (nil: closed).
    @Published var playing: VodPlay?
    /// Folders opened in the category list (by folder key).
    @Published var openFolders: Set<String> = []
    @Published private(set) var spots: [String: VodSpot] = [:]
    @Published private(set) var recent: [VodRecent] = []
    /// Categories hidden with the hold menu, per account (key → name, for Settings › Hide & Lock).
    @Published private(set) var hidden: [String: String] = [:]
    /// Categories moved with the hold menu (key → folder: "Genres", "Countries/India", or "" for no folder).
    @Published private(set) var moved: [String: String] = [:]
    /// Favourite categories (by key); nil until you change one: then the New releases categories are the favourites.
    @Published private var favouriteKeys: Set<String>?

    // M3U films and shows, sorted once per playlist download.
    private var m3uFromCount = -1
    private var m3uFromAddress = ""
    private var m3uMovies: [String: [VodItem]] = [:]
    private var m3uMovieOrder: [String] = []
    private var m3uShows: [String: [VodItem]] = [:]
    private var m3uShowOrder: [String] = []
    private var m3uEpisodes: [Int: [VodEpisode]] = [:]

    private init() {}

    private func pref(_ name: String) -> String { "vod.\(name).\(owner)" }

    // MARK: Account

    func setAccount(_ c: XtreamCredentials?) {
        // The same account saved again (a new password, a guide address): keep what's loaded.
        if let c, let creds, creds.sameAccount(as: c), creds.kind == c.kind { self.creds = c; return }
        generation += 1
        creds = c
        owner = c.map { String(M3U.stableID($0.server + "|" + $0.username)) } ?? ""
        available = !owner.isEmpty && defaults.bool(forKey: pref("has"))
        let kinds = defaults.string(forKey: pref("kinds"))
        hasMovies = kinds?.contains("m") ?? true
        hasShows = kinds?.contains("s") ?? true
        favouriteKeys = (defaults.array(forKey: pref("fav")) as? [String]).map(Set.init)
        moved = defaults.dictionary(forKey: pref("moved")) as? [String: String] ?? [:]
        hidden = defaults.dictionary(forKey: pref("hidden")) as? [String: String] ?? [:]
        movieCategories = []; seriesCategories = []; categoriesLoaded = false; categoriesLoading = false
        lists = [:]; listLoading = []; details = [:]; detail = nil; detailError = nil
        selected = nil; query = ""; everything = [:]; everythingLoading = []; error = nil; playing = nil; wanted = nil
        m3uFromCount = -1; m3uFromAddress = ""; m3uMovies = [:]; m3uShows = [:]; m3uEpisodes = [:]
        m3uMovieOrder = []; m3uShowOrder = []
        grouped = [:]
        loadProgress()
    }

    private var cacheDir: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("vod/\(owner)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Forgets the saved lists (Settings › Movies & Shows › Refresh the lists).
    func clearCache() {
        try? FileManager.default.removeItem(at: cacheDir)
        let c = creds
        creds = nil
        setAccount(c)
        loadCategories()
    }

    /// The Movies or TV Shows tab opened; switching between them starts the new one at its top.
    func show(_ k: VodKind) {
        if kind != k { kind = k; selected = nil; detail = nil; query = "" }
        loadCategories()
    }

    /// A tab's categories, without the ones you've hidden.
    func categoriesOf(_ k: VodKind) -> [VodCategory] {
        let all = k == .movie ? movieCategories : seriesCategories
        return hidden.isEmpty ? all : all.filter { hidden[$0.key] == nil }
    }

    func setHidden(_ cats: [VodCategory], hide: Bool) {
        var now = hidden
        for c in cats { now[c.key] = hide ? c.label : nil }
        hidden = now
        if hide, let selected, cats.contains(where: { $0.key == selected }) { self.selected = nil }
        defaults.set(now, forKey: pref("hidden"))
        grouped = [:]
    }

    func unhide(_ key: String) {
        hidden[key] = nil
        defaults.set(hidden, forKey: pref("hidden"))
        grouped = [:]
    }

    private var grouped: [VodKind: VodGrouping.Result] = [:]

    /// The category list for a tab: favourites first, then folders (Genres, Countries…) and categories A–Z.
    func groupedOf(_ k: VodKind) -> VodGrouping.Result {
        if let g = grouped[k] { return g }
        let cats = categoriesOf(k)
        let favs = favourites()
        let result: VodGrouping.Result
        if UserDefaults.standard.object(forKey: Prefs.vodGrouped) as? Bool ?? true {
            SortingDictionary.load()
            result = VodGrouping.build(k, cats, favourites: favs, moved: moved)
        } else {
            result = VodGrouping.flat(cats, favourites: favs)
        }
        grouped[k] = result
        return result
    }

    /// Group Categories switched.
    func groupingChanged() { grouped = [:]; objectWillChange.send() }

    /// `to` nil: back to automatic.
    func move(_ cat: VodCategory, to: String?) {
        moved[cat.key] = to
        defaults.set(moved, forKey: pref("moved"))
        grouped = [:]
    }

    func favourites() -> Set<String> {
        favouriteKeys ?? Set((movieCategories + seriesCategories).filter { VodGrouping.isNewReleases($0.name) }.map(\.key))
    }

    func isFavourite(_ cat: VodCategory) -> Bool { favourites().contains(cat.key) }

    func toggleFavourite(_ cat: VodCategory) {
        var now = favourites()
        if now.contains(cat.key) { now.remove(cat.key) } else { now.insert(cat.key) }
        favouriteKeys = now
        defaults.set(Array(now), forKey: pref("fav"))
        grouped = [:]
    }

    func toggleFolder(_ key: String) {
        if openFolders.contains(key) { openFolders.remove(key) } else { openFolders.insert(key) }
    }

    /// Continue watching for one tab.
    func recentOf(_ k: VodKind) -> [VodRecent] {
        recent.filter { $0.item.kind == k }
    }

    /// A category by key (either tab).
    func category(_ key: String?) -> VodCategory? {
        guard let key else { return nil }
        return (movieCategories + seriesCategories).first { $0.key == key }
    }

    // MARK: Loading

    /// After the live channels load: does this account have films or series?
    func check() {
        guard let c = creds, !c.isStalker else { return }   // 3.44: Stalker portals' films aren't read (yet)
        if c.isM3U && M3U.lastVod?.address != c.server { return }
        loadCategories(allowDownload: !c.isM3U)
    }

    /// The film and series categories.
    func loadCategories(allowDownload: Bool = true, force: Bool = false) {
        guard let c = creds, !c.isStalker, !categoriesLoading, !categoriesLoaded || force else { return }
        let gen = generation
        categoriesLoading = true
        Task { @MainActor in
            defer { if gen == self.generation { self.categoriesLoading = false } }
            do {
                let movies: [VodCategory], series: [VodCategory]
                if c.isM3U {
                    guard try await m3uReady(c, allowDownload: allowDownload) else { return }
                    movies = m3uMovieOrder.map { VodCategory(id: $0, name: $0, kind: .movie) }
                    series = m3uShowOrder.map { VodCategory(id: $0, name: $0, kind: .series) }
                } else {
                    let mf = try await fetchNow("movie_categories", "get_vod_categories", [], "movie categories")
                    movies = try await Self.parseCategories(mf, .movie)
                    let sf = try await fetchNow("series_categories", "get_series_categories", [], "series categories")
                    series = try await Self.parseCategories(sf, .series)
                }
                guard gen == generation else { return }
                movieCategories = movies
                seriesCategories = series
                grouped = [:]
                categoriesLoaded = true
                error = nil
                let has = !movies.isEmpty || !series.isEmpty
                available = has
                hasMovies = !movieCategories.isEmpty
                hasShows = !seriesCategories.isEmpty
                defaults.set(has, forKey: pref("has"))
                defaults.set((hasMovies ? "m" : "") + (hasShows ? "s" : ""), forKey: pref("kinds"))
            } catch {
                if gen == generation { self.error = error.localizedDescription }
            }
        }
    }

    /// The films or shows in a category: from the full list when it's in, else the category's own (small) request.
    /// Only the category on screen is asked for; ones you moved past while it waited are skipped.
    func load(_ cat: VodCategory) {
        guard let c = creds else { return }
        let key = cat.key
        wanted = key
        if lists[key] != nil || listLoading.contains(key) { return }
        if let all = everything[cat.kind] { lists[key] = all.filter { $0.categoryID == cat.id }; return }
        let gen = generation
        listLoading.insert(key)
        Task { @MainActor in
            defer { if gen == self.generation { self.listLoading.remove(key) } }
            do {
                let skip = { [weak self] in self?.wanted != key || self?.everything[cat.kind] != nil }
                var items: [VodItem]?
                if c.isM3U {
                    items = (cat.kind == .movie ? m3uMovies : m3uShows)[cat.id] ?? []
                } else {
                    let extra = [URLQueryItem(name: "category_id", value: cat.id)]
                    let name = (cat.kind == .movie ? "movies_" : "series_") + String(M3U.stableID(cat.id))
                    if let f = try await fetch(name, cat.kind == .movie ? "get_vod_streams" : "get_series", extra,
                                               cat.kind == .movie ? "movies in a category" : "series in a category", skip: skip) {
                        items = try await Self.parseItems(f, cat.kind)
                    }
                }
                if gen == generation, let items, lists[key] == nil { lists[key] = vodByRelease(items) }
            } catch {
                if gen == generation { self.error = error.localizedDescription }
            }
        }
    }

    /// Every film (or show) in one download, kept for a day: started in the background when a tab opens.
    func loadEverything(_ k: VodKind? = nil) {
        let k = k ?? kind
        guard let c = creds, categoriesLoaded, everything[k] == nil, !everythingLoading.contains(k) else { return }
        let gen = generation
        everythingLoading.insert(k)
        Task { @MainActor in
            defer { if gen == self.generation { self.everythingLoading.remove(k) } }
            do {
                let all: [VodItem]
                if c.isM3U {
                    all = (k == .movie ? m3uMovies : m3uShows).values.flatMap { $0 }
                } else {
                    let f = try await fetchBig(k == .movie ? "movies_all" : "series_all",
                                               k == .movie ? "get_vod_streams" : "get_series",
                                               k == .movie ? "all movies" : "all series")
                    all = try await Self.parseItems(f, k)
                }
                guard gen == generation else { return }
                let ids = Set(categoriesOf(k).map(\.id))
                let sorted = await Task.detached { vodByRelease(all.filter { ids.contains($0.categoryID) }) }.value
                guard gen == generation else { return }
                let byCategory = Dictionary(grouping: sorted, by: \.categoryID)
                // 3.68: batch dictionary update into a single @Published mutation instead of one per category.
                var merged = lists
                for cat in categoriesOf(k) where merged[cat.key] == nil { merged[cat.key] = byCategory[cat.id] ?? [] }
                lists = merged
                everything[k] = sorted
            } catch {
                if gen == generation { ConnLog.add("Full \(k == .movie ? "movie" : "series") list failed: \(error.localizedDescription)") }
            }
        }
    }

    func searchResults() -> [VodItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard q.count >= 2 else { return [] }
        let pool = everything[kind] ?? lists.filter { $0.key.hasPrefix(kind.rawValue + ":") }.values.flatMap { $0 }
        var seen = Set<String>()
        var out: [VodItem] = []
        for item in pool where item.name.lowercased().contains(q) && seen.insert(item.key).inserted {
            out.append(item)
            if out.count >= 300 { break }
        }
        return out
    }

    /// Opens a film's or show's page and loads its details.
    func open(_ item: VodItem) {
        detail = item
        loadDetails(item)
    }

    func closeDetail() { detail = nil }

    private func loadDetails(_ item: VodItem) {
        guard let c = creds, details[item.key] == nil else { return }
        let gen = generation
        detailLoading = true
        detailError = nil
        Task { @MainActor in
            defer { if gen == self.generation { self.detailLoading = false } }
            do {
                let d: VodDetails
                if c.isM3U {
                    d = VodDetails(year: item.year,
                                   seasons: item.kind == .series ? Self.seasonsOf(m3uEpisodes[item.id] ?? []) : [])
                } else if item.kind == .movie {
                    let f = try await fetchNow("movie_\(item.id)", "get_vod_info", [URLQueryItem(name: "vod_id", value: String(item.id))], "movie \(item.id)")
                    d = try await Self.parseMovieDetails(f)
                } else {
                    let f = try await fetchNow("show_\(item.id)", "get_series_info", [URLQueryItem(name: "series_id", value: String(item.id))], "series \(item.id)")
                    d = try await Self.parseSeriesDetails(f)
                }
                if gen == generation { details[item.key] = d }
            } catch {
                if gen == generation { detailError = error.localizedDescription }
            }
        }
    }

    // MARK: Playing

    private func movieAddress(_ item: VodItem) -> URL? {
        guard let c = creds else { return nil }
        if c.isM3U { return item.url.flatMap(URL.init(string:)) }
        return XtreamClient(creds: c).movieURL(id: item.id, ext: details[item.key]?.ext ?? item.ext)
    }

    private func episodeAddress(_ e: VodEpisode) -> URL? {
        guard let c = creds else { return nil }
        if c.isM3U { return e.url.flatMap(URL.init(string:)) }
        return XtreamClient(creds: c).episodeURL(id: e.id, ext: e.ext)
    }

    func playMovie(_ item: VodItem, fromStart: Bool = false) {
        if asksPin(locked(item), { [weak self] in self?.playMovie(item, fromStart: fromStart) }) { return }
        guard let url = movieAddress(item) else { return }
        let spot = spots[item.key]
        let start = fromStart || spot == nil || spot!.finished ? 0 : spot!.position
        beforePlay()
        ConnLog.add("Opening movie \(item.id)")
        playing = VodPlay(item: item, title: item.name, url: url, key: item.key, startAt: start)
    }

    /// 3.172: start over / catch-up, in the film player.
    func playCatchup(_ channel: Channel, show: Programme, url: URL) {
        let item = VodItem(kind: .movie, id: -channel.id, name: channel.name, poster: channel.icon?.absoluteString,
                           rating: nil, year: nil, categoryID: "")
        beforePlay()
        ConnLog.add("Opening a saved programme on channel \(channel.id)")
        playing = VodPlay(item: item, title: "\(show.title) · \(channel.name)", url: url, key: "catchup:\(channel.id)",
                          startAt: 0, saves: false)
    }

    func playEpisode(_ item: VodItem, _ episode: VodEpisode, fromStart: Bool = false) {
        if asksPin(locked(item), { [weak self] in self?.playEpisode(item, episode, fromStart: fromStart) }) { return }
        guard let url = episodeAddress(episode) else { return }
        let all = details[item.key]?.seasons.flatMap(\.episodes) ?? [episode]
        let after = all.drop(while: { $0.id != episode.id }).dropFirst().prefix(40)
            .compactMap { e in episodeAddress(e).map { (e, $0) } }
        let spot = spots[episode.key]
        let start = fromStart || spot == nil || spot!.finished ? 0 : spot!.position
        beforePlay()
        ConnLog.add("Opening episode \(episode.id)")
        playing = VodPlay(item: item, title: item.name, url: url, key: episode.key, startAt: start, episode: episode,
                          next: Array(after))
    }

    /// Continue watching: carries on from where you stopped (a show: its current episode).
    func resume(_ r: VodRecent) {
        if r.item.kind == .movie { playMovie(r.item); return }
        // A show: its page, then the episode once the details are in.
        open(r.item)
        Task { @MainActor in
            for _ in 0..<100 {
                if let d = details[r.item.key] {
                    let all = d.seasons.flatMap(\.episodes)
                    if let e = all.first(where: { $0.id == r.episodeID }) ?? all.first { playEpisode(r.item, e) }
                    return
                }
                if detailError != nil { return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// The episode to offer first on a show's page: the one you're on, else the first.
    func currentEpisode(_ item: VodItem) -> VodEpisode? {
        guard let all = details[item.key]?.seasons.flatMap(\.episodes) else { return nil }
        let recentID = recent.first { $0.item.key == item.key }?.episodeID
        return all.first { $0.id == recentID } ?? all.first
    }

    // MARK: Progress

    private func loadProgress() {
        let dec = JSONDecoder()
        spots = (defaults.data(forKey: pref("spots")).flatMap { try? dec.decode([String: VodSpot].self, from: $0) }) ?? [:]
        recent = (defaults.data(forKey: pref("recent")).flatMap { try? dec.decode([VodRecent].self, from: $0) }) ?? []
    }

    func spot(_ key: String) -> VodSpot? { spots[key] }

    /// Saves where a film or episode is (every 10 s while it plays, and when it stops).
    func saveProgress(_ play: VodPlay, episode: VodEpisode?, position: Int, duration: Int) {
        guard play.saves else { return }
        guard !owner.isEmpty, duration > 0 else { return }
        let key = episode?.key ?? play.item.key
        let now = Date().timeIntervalSince1970
        let spot = VodSpot(position: position, duration: duration, updated: now)
        var all = spots
        all[key] = spot
        if all.count > 800 {
            all = Dictionary(uniqueKeysWithValues: all.sorted { $0.value.updated > $1.value.updated }.prefix(600).map { ($0.key, $0.value) })
        }
        spots = all
        // Continue watching: a finished film leaves the row; a finished episode moves the show on to the next one.
        let others = recent.filter { $0.item.key != play.item.key }
        var entry: VodRecent?
        if !spot.finished {
            entry = VodRecent(item: play.item, episodeID: episode?.id, episodeLabel: episode?.label, position: position,
                              duration: duration, updated: now)
        } else if let episode, let following = nextAfter(play, episode) {
            entry = VodRecent(item: play.item, episodeID: following.id, episodeLabel: following.label, position: 0,
                              duration: following.durationSecs * 1000, updated: now)
        }
        recent = Array(((entry.map { [$0] } ?? []) + others).prefix(20))
        writeProgress()
    }

    private func nextAfter(_ play: VodPlay, _ episode: VodEpisode) -> VodEpisode? {
        if play.episode?.id == episode.id { return play.next.first?.0 }
        guard let i = play.next.firstIndex(where: { $0.0.id == episode.id }), i + 1 < play.next.count else { return nil }
        return play.next[i + 1].0
    }

    /// Clear Continue watching for everything, or for one tab (Movies or TV Shows, 3.84).
    func clearProgress(for kind: VodKind? = nil) {
        guard let kind else { spots = [:]; recent = []; writeProgress(); return }
        // 3.152: the same prefixes as VodItem.key and VodEpisode.key (the old ones matched nothing, so spots stayed).
        let prefix = kind == .movie ? "m:" : "s:"
        let epPrefix = kind == .series ? "e:" : ""
        recent = recent.filter { $0.item.kind != kind }
        spots = spots.filter { key, _ in
            if key.hasPrefix(prefix) { return false }
            if !epPrefix.isEmpty && key.hasPrefix(epPrefix) { return false }
            return true
        }
        writeProgress()
    }

    /// 3.84: remove a single movie or show from Continue watching and reset its saved spot.
    func removeProgress(for item: VodItem) {
        let epIDs = recent.filter { $0.item.key == item.key }.compactMap(\.episodeID)
        recent = recent.filter { $0.item.key != item.key }
        var all = spots
        all.removeValue(forKey: item.key)
        for epID in epIDs { all.removeValue(forKey: "e:\(epID)") }
        if let seasons = details[item.key]?.seasons {
            for ep in seasons.flatMap(\.episodes) { all.removeValue(forKey: ep.key) }
        }
        spots = all
        writeProgress()
    }

    private func writeProgress() {
        guard !owner.isEmpty else { return }
        let enc = JSONEncoder()
        defaults.set(try? enc.encode(spots), forKey: pref("spots"))
        defaults.set(try? enc.encode(recent), forKey: pref("recent"))
    }

    // MARK: Downloads

    private func fresh(_ f: URL) -> Bool {
        guard let a = try? FileManager.default.attributesOfItem(atPath: f.path),
              let size = a[.size] as? Int, size > 0, let date = a[.modificationDate] as? Date else { return false }
        return Date().timeIntervalSince(date) < Self.day
    }

    /// The saved copy of a call's answer when it's less than a day old, else a fresh download (one at a time).
    /// `skip`: asked when its turn comes; true drops the request (nil).
    private func fetch(_ name: String, _ action: String, _ extra: [URLQueryItem], _ label: String,
                       skip: @escaping () -> Bool = { false }) async throws -> URL? {
        guard let c = creds else { throw XtreamError.loginFailed("Not signed in.") }
        let f = cacheDir.appendingPathComponent(name + ".json")
        if fresh(f) { return f }
        return try await lane.run {
            if fresh(f) { return f }
            if skip() { return nil }
            try await XtreamClient(creds: c).vodDownload(action: action, extra: extra, to: f, label: label)
            return f
        }
    }

    private func fetchNow(_ name: String, _ action: String, _ extra: [URLQueryItem], _ label: String) async throws -> URL {
        guard let f = try await fetch(name, action, extra, label) else { throw XtreamError.badResponse }
        return f
    }

    private func fetchBig(_ name: String, _ action: String, _ label: String) async throws -> URL {
        guard let c = creds else { throw XtreamError.loginFailed("Not signed in.") }
        let f = cacheDir.appendingPathComponent(name + ".json")
        if fresh(f) { return f }
        try await bigLane.run {
            if !fresh(f) { try await XtreamClient(creds: c).vodDownload(action: action, extra: [], to: f, label: label) }
        }
        return f
    }

    // MARK: Reading (off the main thread)

    private nonisolated static func list(_ file: URL) throws -> [[String: Any]] {
        guard let data = try? Data(contentsOf: file), let json = try? JSONSerialization.jsonObject(with: data) else {
            try? FileManager.default.removeItem(at: file)
            throw XtreamError.loginFailed("The server's movie list couldn't be read.")
        }
        return json as? [[String: Any]] ?? []
    }

    private nonisolated static func object(_ file: URL, what: String) throws -> [String: Any] {
        guard let data = try? Data(contentsOf: file),
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            try? FileManager.default.removeItem(at: file)
            throw XtreamError.loginFailed("The server didn't send this \(what)'s details.")
        }
        return o
    }

    nonisolated static func parseCategories(_ file: URL, _ kind: VodKind) async throws -> [VodCategory] {
        try await Task.detached {
            try list(file).compactMap { o in
                guard let id = Flex.string(o["category_id"]) else { return nil }
                let name = text(o, "category_name") ?? ""
                return VodCategory(id: id, name: name.isEmpty ? "Other" : name, kind: kind)
            }
        }.value
    }

    nonisolated static func parseItems(_ file: URL, _ kind: VodKind) async throws -> [VodItem] {
        try await Task.detached {
            try list(file).compactMap { o -> VodItem? in
                guard let id = Flex.int(o["stream_id"] ?? o["series_id"]), let name = text(o, "name"), !name.isEmpty else { return nil }
                let poster = (text(o, "stream_icon") ?? text(o, "cover")).flatMap { $0.lowercased().hasPrefix("http") ? $0 : nil }
                let rating = text(o, "rating").flatMap { $0 == "0" || $0 == "0.0" ? nil : $0 }
                var year = text(o, "year").flatMap { $0.count == 4 ? $0 : nil }
                var released: String?
                if let d = text(o, "releaseDate", "release_date", "releasedate"), d.count >= 4,
                   d.prefix(4).allSatisfy(\.isNumber) {
                    released = String(d.prefix(10))
                    if year == nil { year = String(d.prefix(4)) }
                }
                let added = max(Int64(text(o, "added") ?? "") ?? 0, Int64(text(o, "last_modified") ?? "") ?? 0)
                let cat = Flex.string(o["category_id"]) ?? ""
                let y = year ?? yearFromName(name)
                let rel = released.flatMap { r in y == nil || r.hasPrefix(y!) ? r : nil } ?? y
                return VodItem(kind: kind, id: id, name: name, poster: poster, rating: rating, year: y, categoryID: cat,
                               ext: text(o, "container_extension"), released: rel, added: added)
            }
        }.value
    }

    /// The first non-empty text among `keys` (strings, numbers, or the first string of a list).
    nonisolated static func text(_ o: [String: Any], _ keys: String...) -> String? {
        for k in keys {
            var s: String?
            switch o[k] {
            case let v as String: s = v
            case let v as NSNumber: s = v.stringValue
            case let v as [Any]: s = v.compactMap { $0 as? String }.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            default: s = nil
            }
            if let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, t != "null" { return t }
        }
        return nil
    }

    private nonisolated static func seconds(_ o: [String: Any]) -> Int {
        if let s = Flex.int(o["duration_secs"]), s > 0 { return s }
        let parts = (text(o, "duration") ?? "").split(separator: ":").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        return parts.count == 3 ? parts[0] * 3600 + parts[1] * 60 + parts[2] : 0
    }

    private nonisolated static func yearOf(_ s: String?) -> String? {
        guard let s, s.count >= 4 else { return nil }
        let y = String(s.prefix(4))
        return y.allSatisfy(\.isNumber) ? y : nil
    }

    private nonisolated static func httpOnly(_ s: String?) -> String? {
        s.flatMap { $0.lowercased().hasPrefix("http") ? $0 : nil }
    }

    nonisolated static func parseMovieDetails(_ file: URL) async throws -> VodDetails {
        try await Task.detached {
            let root = try object(file, what: "movie")
            let info = root["info"] as? [String: Any] ?? [:]
            let data = root["movie_data"] as? [String: Any] ?? [:]
            return VodDetails(plot: text(info, "plot", "description"), cast: text(info, "cast", "actors"),
                              director: text(info, "director"), genre: text(info, "genre"),
                              year: yearOf(text(info, "releasedate", "release_date", "year")),
                              durationSecs: seconds(info),
                              backdrop: httpOnly(text(info, "backdrop_path", "cover_big", "movie_image")),
                              rating: text(info, "rating").flatMap { $0 == "0" ? nil : $0 },
                              ext: text(data, "container_extension"))
        }.value
    }

    nonisolated static func parseSeriesDetails(_ file: URL) async throws -> VodDetails {
        try await Task.detached {
            let root = try object(file, what: "show")
            let info = root["info"] as? [String: Any] ?? [:]
            var episodes: [VodEpisode] = []
            func add(_ list: [Any], seasonHint: Int) {
                for (i, raw) in list.enumerated() {
                    guard let e = raw as? [String: Any], let id = Flex.int(e["id"]) else { continue }
                    let ei = e["info"] as? [String: Any] ?? [:]
                    episodes.append(VodEpisode(id: id, season: Flex.int(e["season"]) ?? seasonHint,
                                               number: Flex.int(e["episode_num"]) ?? (i + 1),
                                               title: text(e, "title") ?? "Episode \(i + 1)",
                                               ext: text(e, "container_extension"), durationSecs: seconds(ei),
                                               plot: text(ei, "plot", "overview"),
                                               still: httpOnly(text(ei, "movie_image", "cover_big"))))
                }
            }
            // Episodes come as {"1": [...], "2": [...]} on most servers, as a list of lists on some.
            if let eps = root["episodes"] as? [String: Any] {
                for (k, v) in eps { if let l = v as? [Any] { add(l, seasonHint: Int(k) ?? 1) } }
            } else if let eps = root["episodes"] as? [Any] {
                for (i, v) in eps.enumerated() { if let l = v as? [Any] { add(l, seasonHint: i + 1) } }
            }
            var names: [Int: String] = [:]
            for raw in root["seasons"] as? [Any] ?? [] {
                if let o = raw as? [String: Any], let n = Flex.int(o["season_number"]), let name = text(o, "name") { names[n] = name }
            }
            return VodDetails(plot: text(info, "plot", "description"), cast: text(info, "cast"),
                              director: text(info, "director"), genre: text(info, "genre"),
                              year: yearOf(text(info, "releaseDate", "release_date")),
                              backdrop: httpOnly(text(info, "backdrop_path", "cover")),
                              rating: text(info, "rating").flatMap { $0 == "0" ? nil : $0 },
                              seasons: seasonsOf(episodes, names: names))
        }.value
    }

    nonisolated static func seasonsOf(_ episodes: [VodEpisode], names: [Int: String] = [:]) -> [VodSeason] {
        Dictionary(grouping: episodes, by: \.season).sorted { $0.key < $1.key }.map { n, list in
            let name = names[n].flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
                ?? (n == 0 ? "Specials" : "Season \(n)")
            return VodSeason(number: n, name: name, episodes: list.sorted { $0.number < $1.number })
        }
    }

    // MARK: M3U

    private nonisolated(unsafe) static let episodePattern = try! NSRegularExpression(
        pattern: #"^(.*?)[\s._\-|:]*\b[Ss](\d{1,2})[\s._\-]*[Ee](\d{1,3})\b[\s._\-|:]*(.*)$"#)

    /// Sorts the playlist's films and episodes, downloading the playlist again if this launch hasn't yet.
    private func m3uReady(_ c: XtreamCredentials, allowDownload: Bool) async throws -> Bool {
        var entries = M3U.lastVod?.address == c.server ? M3U.lastVod?.entries : nil
        if entries == nil {
            guard allowDownload else { return false }
            let list = try await lane.run { try await M3U.download(c.server) }
            M3U.lastVod = (c.server, list.vod)
            entries = list.vod
        }
        guard let entries else { return false }
        if m3uFromAddress == c.server && m3uFromCount == entries.count { return true }
        let sorted = await Task.detached { Self.sortM3U(entries) }.value
        m3uMovies = sorted.movies; m3uMovieOrder = sorted.movieOrder
        m3uShows = sorted.shows; m3uShowOrder = sorted.showOrder
        m3uEpisodes = sorted.episodes
        m3uFromAddress = c.server
        m3uFromCount = entries.count
        return true
    }

    private struct M3USorted: Sendable {
        var movies: [String: [VodItem]] = [:], movieOrder: [String] = []
        var shows: [String: [VodItem]] = [:], showOrder: [String] = []
        var episodes: [Int: [VodEpisode]] = [:]
    }

    private nonisolated static func sortM3U(_ entries: [M3U.VodEntry]) -> M3USorted {
        var out = M3USorted()
        for e in entries {
            let m = episodePattern.groups(e.name)
            let isEpisode = m != nil || e.url.lowercased().contains("/series/")
            if !isEpisode {
                let id = M3U.stableID("movie|" + e.group + "|" + e.name)
                if out.movies[e.group] == nil { out.movieOrder.append(e.group) }
                out.movies[e.group, default: []].append(VodItem(kind: .movie, id: id, name: e.name, poster: e.logo, rating: nil,
                                                                year: nil, categoryID: e.group, url: e.url))
                continue
            }
            var show = (m?[1] ?? "").trimmingCharacters(in: .whitespaces)
            while let last = show.last, "-:|.".contains(last) { show.removeLast() }
            show = show.trimmingCharacters(in: .whitespaces)
            if show.isEmpty { show = e.name }
            let showID = M3U.stableID("show|" + e.group + "|" + show)
            if out.episodes[showID] == nil {
                if out.shows[e.group] == nil { out.showOrder.append(e.group) }
                out.shows[e.group, default: []].append(VodItem(kind: .series, id: showID, name: show, poster: e.logo,
                                                               rating: nil, year: nil, categoryID: e.group))
                out.episodes[showID] = []
            }
            let count = out.episodes[showID]!.count
            let season = m.flatMap { Int($0[2]) } ?? 1
            let number = m.flatMap { Int($0[3]) } ?? (count + 1)
            let rest = (m?[4] ?? "").trimmingCharacters(in: .whitespaces)
            let file = e.url.split(separator: "/").last.map(String.init) ?? e.url
            out.episodes[showID]!.append(VodEpisode(id: M3U.stableID("ep|" + file + "|" + e.name), season: season,
                                                    number: number, title: rest.isEmpty ? "Episode \(number)" : rest,
                                                    ext: nil, durationSecs: 0, plot: nil, still: e.logo, url: e.url))
        }
        return out
    }
}
