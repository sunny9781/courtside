import OSLog
import TVServices
import UIKit

/// Every step goes to the log as "CourtsideShelf: …" (search for that in the Mac's Console app with the Apple TV
/// selected), so we can see where the Top Shelf stops.
let shelfLog = Logger(subsystem: "ca.sunny9781.courtside.tv.topshelf", category: "shelf")

/// Courtside's Top Shelf: when its icon is in the top row of the Apple TV Home screen, today's games show above
/// the icons as score cards: a row of your favourite sports' games, then a row for each other sport with live games
/// (3.51). Selecting a card opens that game in Courtside, full screen.
///
/// Every download has a short time limit, and something always comes back: a card per game, or one
/// "No scores right now" card (no games, or ESPN can't be reached).
final class ContentProvider: TVTopShelfContentProvider {
    override init() {
        super.init()
        shelfLog.error("CourtsideShelf: add-on started")
    }

    override func loadTopShelfContent(completionHandler: @escaping (TVTopShelfContent?) -> Void) {
        shelfLog.error("CourtsideShelf: the Home screen asked for content")
        let started = Date()
        Task {
            let content = await Self.content()
            let seconds = String(format: "%.1f", Date().timeIntervalSince(started))
            shelfLog.error("CourtsideShelf: handing back content after \(seconds, privacy: .public) s")
            completionHandler(content)
        }
    }

    private static func content() async -> TVTopShelfContent {
        let rows: [(title: String, games: [ShelfGame])]
        switch await Scores.todaysPick() {
        case .sports(let sports):
            shelfLog.error("CourtsideShelf: nothing live, \(sports.count, privacy: .public) sport cards")
            return sportCards(sports)
        case .games(let r):
            rows = r
        }
        for row in rows { shelfLog.error("CourtsideShelf: \(row.title, privacy: .public) has \(row.games.count, privacy: .public) games") }
        let games = rows.flatMap(\.games)
        guard !games.isEmpty else { return message("No scores right now") }

        // 3.18: tall score cards (ShelfCard) as data: addresses; the home team's logo (web address) if drawing fails.
        // (The 2.53/2.54 drawn cards never showed because the add-on itself never started until 3.5.)
        // 3.67: fetch at most 6 logos concurrently so peak memory stays low on busy weekends (up to 56 logos).
        let logoURLs = Array(Set(games.flatMap { [$0.first.logo, $0.second.logo] }.compactMap { $0 }))
        let logos = await withTaskGroup(of: (URL, UIImage?).self) { group in
            var out: [URL: UIImage] = [:]
            var next = 0
            let deadline = Date().addingTimeInterval(12)   // 3.152: the rest of the cards go without logos
            for _ in 0..<min(6, logoURLs.count) {
                let url = logoURLs[next]; next += 1
                group.addTask { (url, await ShelfCard.logo(url)) }
            }
            for await (url, image) in group {
                if let image { out[url] = image }
                if next < logoURLs.count, Date() < deadline {
                    let u = logoURLs[next]; next += 1
                    group.addTask { (u, await ShelfCard.logo(u)) }
                }
            }
            return out
        }
        shelfLog.error("CourtsideShelf: \(logos.count, privacy: .public) of \(logoURLs.count, privacy: .public) logos downloaded")
        // 3.51: a row per section (your sports, then each other sport with live games).
        var sections: [TVTopShelfItemCollection<TVTopShelfSectionedItem>] = []
        for row in rows {
            let section = TVTopShelfItemCollection(items: row.games.map { item($0, logos: logos) })
            section.title = row.title
            sections.append(section)
        }
        return TVTopShelfSectionedContent(sections: sections)
    }

    private static func item(_ game: ShelfGame, logos: [URL: UIImage]) -> TVTopShelfSectionedItem {
        // 3.2: the identifier carries what the card shows (and the app's build). The Home screen keeps the
        // cards it last drew and skips new content it thinks is the same ("Skipping content update…
        // because it is unchanged"); with the bare game id, new scores, start times and fixed cards never
        // replaced the old ones.
        let item = TVTopShelfSectionedItem(identifier: identifier(game.id, caption(game)))
        item.imageShape = .poster
        item.title = caption(game)
        if let url = URL(string: "courtside://game/\(game.id)") {
            item.displayAction = TVTopShelfAction(url: url)
            item.playAction = TVTopShelfAction(url: url)
        }
        if let card = autoreleasepool(invoking: { ShelfCard.dataURL(game, logos: logos) }) {
            shelfLog.error("CourtsideShelf: card \(caption(game), privacy: .public) drawn (\(card.absoluteString.count / 1024, privacy: .public) KB)")
            item.setImageURL(card, for: .screenScale1x)
            item.setImageURL(card, for: .screenScale2x)
        } else if let logo = logoURL(game) {
            shelfLog.error("CourtsideShelf: card \(caption(game), privacy: .public) not drawn, using the logo")
            item.setImageURL(logo, for: .screenScale1x)
            item.setImageURL(logo, for: .screenScale2x)
        }
        return item
    }

    /// Nothing live (3.19): a card per sport, in your order (favourites starred); each opens that sport on Home.
    private static func sportCards(_ sports: [(name: String, symbol: String, favorite: Bool)]) -> TVTopShelfContent {
        var items: [TVTopShelfSectionedItem] = []
        for sport in sports {
            let item = TVTopShelfSectionedItem(identifier: identifier("sport-\(sport.name)", sport.favorite ? "fav" : ""))
            item.imageShape = .poster
            item.title = sport.name
            if let url = URL(string: "courtside://sport/\(sport.name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? sport.name)") {
                item.displayAction = TVTopShelfAction(url: url)
                item.playAction = TVTopShelfAction(url: url)
            }
            if let card = autoreleasepool(invoking: { ShelfCard.sportURL(sport.name, symbol: sport.symbol, favorite: sport.favorite) }) {
                item.setImageURL(card, for: .screenScale1x)
                item.setImageURL(card, for: .screenScale2x)
            }
            items.append(item)
        }
        let section = TVTopShelfItemCollection(items: items)
        section.title = "Jump in"
        return TVTopShelfSectionedContent(sections: [section])
    }

    /// "nba-401585123|Celtics at Raptors · 7:30 PM|b12345": changes whenever the card's text or the app changes.
    /// Plain text, not a hash (Swift's hashes differ in every launch).
    private static func identifier(_ id: String, _ text: String) -> String {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        return "\(id)|\(text)|b\(build)"
    }

    /// The home team's logo, at a size that suits the card (ESPN's image service, https).
    private static func logoURL(_ game: ShelfGame) -> URL? {
        let home = game.homeFirst ? game.first : game.second
        guard let logo = home.logo ?? game.first.logo else { return nil }
        if logo.host == "a.espncdn.com", let path = logo.path.removingPercentEncoding,
           let url = URL(string: "https://a.espncdn.com/combiner/i?img=\(path)&w=400&h=400") {
            return url
        }
        return logo
    }

    /// Under the card: "Celtics 98 · Raptors 102 · Q4 5:12", or "Celtics at Raptors · 7:30 PM".
    private static func caption(_ game: ShelfGame) -> String {
        let a = game.first, b = game.second
        switch game.state {
        case .upcoming:
            let f = DateFormatter()
            f.timeStyle = .short
            f.dateStyle = .none
            let time = game.start.map { f.string(from: $0) } ?? game.detail
            return "\(a.name) \(game.homeFirst ? "v" : "at") \(b.name) · \(time)"
        case .live where a.score.isEmpty && b.score.isEmpty:   // 3.118 Hide scores
            return "\(a.name) \(game.homeFirst ? "v" : "at") \(b.name) · \(game.detail.isEmpty ? "Live" : game.detail)"
        case .finished where a.score.isEmpty && b.score.isEmpty:
            return "\(a.name) \(game.homeFirst ? "v" : "at") \(b.name) · Final"
        case .live:
            return "\(a.name) \(a.score) · \(b.name) \(b.score) · \(game.detail.isEmpty ? "Live" : game.detail)"
        case .finished:
            return "\(a.name) \(a.score) · \(b.name) \(b.score) · Final"
        }
    }

    /// One card that says what went wrong (and shows the add-on itself runs).
    private static func message(_ text: String) -> TVTopShelfContent {
        let item = TVTopShelfSectionedItem(identifier: identifier("message", text))
        item.imageShape = .square
        item.title = text
        if let logo = URL(string: "https://a.espncdn.com/i/teamlogos/leagues/500/nba.png") {
            item.setImageURL(logo, for: .screenScale1x)
            item.setImageURL(logo, for: .screenScale2x)
        }
        let section = TVTopShelfItemCollection(items: [item])
        section.title = text
        return TVTopShelfSectionedContent(sections: [section])
    }
}
