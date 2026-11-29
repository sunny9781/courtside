import OSLog
import TVServices
import UIKit

/// Every step goes to the log as "CourtsideShelf: …" (search for that in the Mac's Console app with the Apple TV
/// selected), so we can see where the Top Shelf stops.
let shelfLog = Logger(subsystem: "ca.sunny9781.courtside.tv.topshelf", category: "shelf")

/// Courtside's Top Shelf: when its icon is in the top row of the Apple TV Home screen, today's games show above
/// the icons as score cards (NBA first; NFL, soccer or any live game when there's no NBA). Selecting a card opens
/// that game in Courtside.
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
        let pick = await Scores.todaysPick()
        let games = Array(pick.games.prefix(12))
        shelfLog.error("CourtsideShelf: \(pick.title, privacy: .public) has \(pick.games.count, privacy: .public) games")
        guard !games.isEmpty else { return message("No scores right now") }

        // 2.55: the pictures are ESPN's team logos (web addresses). Cards drawn by the add-on and saved as files were
        // never shown: the Home screen can't read files the add-on makes ("Skipping content update… unchanged").
        var items: [TVTopShelfSectionedItem] = []
        for game in games {
            let item = TVTopShelfSectionedItem(identifier: game.id)
            item.imageShape = .square
            item.title = caption(game)
            if let url = URL(string: "courtside://game/\(game.id)") {
                item.displayAction = TVTopShelfAction(url: url)
                item.playAction = TVTopShelfAction(url: url)
            }
            shelfLog.error("CourtsideShelf: card \(caption(game), privacy: .public) image \(logoURL(game)?.absoluteString ?? "none", privacy: .public)")
            if let logo = logoURL(game) {
                item.setImageURL(logo, for: .screenScale1x)
                item.setImageURL(logo, for: .screenScale2x)
            }
            items.append(item)
        }
        let section = TVTopShelfItemCollection(items: items)
        switch pick.title {
        case "Live now": section.title = "Live now"
        case "Soccer": section.title = "Today in soccer"
        default: section.title = "Today in the \(pick.title)"
        }
        return TVTopShelfSectionedContent(sections: [section])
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
        case .live:
            return "\(a.name) \(a.score) · \(b.name) \(b.score) · \(game.detail.isEmpty ? "Live" : game.detail)"
        case .finished:
            return "\(a.name) \(a.score) · \(b.name) \(b.score) · Final"
        }
    }

    /// One card that says what went wrong (and shows the add-on itself runs).
    private static func message(_ text: String) -> TVTopShelfContent {
        let item = TVTopShelfSectionedItem(identifier: "message")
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
