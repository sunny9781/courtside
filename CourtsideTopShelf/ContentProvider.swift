import TVServices
import UIKit

/// Courtside's Top Shelf: when its icon is in the top row of the Apple TV Home screen, today's games show above
/// the icons as score cards (NBA first; NFL, soccer or any live game when there's no NBA). Selecting a card opens
/// that game in Courtside.
///
/// 2.54: drawn with UIKit (SwiftUI's ImageRenderer was too heavy for the Top Shelf's small memory and time budget,
/// and tvOS showed only the plain picture), every download has a short time limit, and something always comes back:
/// cards → plain team logos (if drawing fails) → one "No scores right now" card (no games, or ESPN can't be reached).
final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent(completionHandler: @escaping (TVTopShelfContent?) -> Void) {
        Task {
            let content = await Self.content()
            completionHandler(content)
        }
    }

    private static func content() async -> TVTopShelfContent {
        let pick = await Scores.todaysPick()
        let games = Array(pick.games.prefix(10))
        guard !games.isEmpty else { return message("No scores right now") }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("topshelf", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = Int(Date().timeIntervalSince1970)

        // Every logo once, all at the same time, shrunk straight away.
        let logoURLs = Set(games.flatMap { [$0.first.logo, $0.second.logo] }.compactMap { $0 })
        let logos = await withTaskGroup(of: (URL, UIImage?).self) { group in
            for url in logoURLs { group.addTask { (url, await image(url)) } }
            var out: [URL: UIImage] = [:]
            for await (url, image) in group { if let image { out[url] = image } }
            return out
        }

        var items: [TVTopShelfSectionedItem] = []
        for game in games {
            let item = TVTopShelfSectionedItem(identifier: game.id)
            item.imageShape = .square
            item.title = "\(game.first.name) – \(game.second.name)"
            if let url = URL(string: "courtside://game/\(game.id)") {
                item.displayAction = TVTopShelfAction(url: url)
                item.playAction = TVTopShelfAction(url: url)
            }
            // A new file name each time, so the Home screen never shows an old score from its cache.
            let file = folder.appendingPathComponent("\(game.id)-\(stamp).png")
            if let png = ShelfCard.draw(game, logos: logos), (try? png.write(to: file)) != nil {
                item.setImageURL(file, for: .screenScale1x)
                item.setImageURL(file, for: .screenScale2x)
            } else if let logo = game.second.logo ?? game.first.logo {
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

    private static func image(_ url: URL) async -> UIImage? {
        guard let (data, _) = try? await Scores.session.data(from: url), let image = UIImage(data: data) else { return nil }
        let side: CGFloat = 100
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            let scale = min(side / image.size.width, side / image.size.height)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        }
    }
}

/// One card, 308 × 308 points (the Top Shelf's square size) drawn at twice that, with UIKit.
enum ShelfCard {
    static let side: CGFloat = 308

    static func draw(_ game: ShelfGame, logos: [URL: UIImage]) -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        let image = renderer.image { ctx in
            let cg = ctx.cgContext
            let rect = CGRect(x: 0, y: 0, width: side, height: side)

            // Background: dark, with the two teams' colours fading in from opposite corners.
            UIColor(red: 0.07, green: 0.08, blue: 0.10, alpha: 1).setFill()
            cg.fill(rect)
            let a = color(game.first.color)?.withAlphaComponent(0.55) ?? .clear
            let b = color(game.second.color)?.withAlphaComponent(0.5) ?? .clear
            let space = CGColorSpaceCreateDeviceRGB()
            if let gradient = CGGradient(colorsSpace: space, colors: [a.cgColor, UIColor.clear.cgColor, b.cgColor] as CFArray,
                                         locations: [0, 0.5, 1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: side, y: side), options: [])
            }

            let pad: CGFloat = 22
            // Top: status on the left, league on the right.
            var x = pad
            if game.state == .live {
                UIColor(red: 1, green: 0.27, blue: 0.23, alpha: 1).setFill()
                cg.fillEllipse(in: CGRect(x: x, y: pad + 5, width: 9, height: 9))
                x += 16
            }
            let league = text(game.leagueName.uppercased(), size: 12, weight: .bold, color: UIColor(white: 1, alpha: 0.55))
            let leagueSize = league.size()
            league.draw(at: CGPoint(x: side - pad - leagueSize.width, y: pad + 2))
            text(status(game), size: 16, weight: .heavy, color: .white)
                .draw(with: CGRect(x: x, y: pad, width: side - pad - leagueSize.width - 8 - x, height: 22),
                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)

            // Two team rows in the middle.
            row(game.first, game: game, y: 88, logos: logos, cg: cg)
            row(game.second, game: game, y: 156, logos: logos, cg: cg)

            // Bottom: the network.
            if !game.network.isEmpty {
                text(game.network, size: 20, weight: .black, color: .white)
                    .draw(with: CGRect(x: pad, y: side - pad - 26, width: side - pad * 2, height: 28),
                          options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            }
        }
        return image.pngData()
    }

    private static func row(_ team: ShelfTeam, game: ShelfGame, y: CGFloat, logos: [URL: UIImage], cg: CGContext) {
        let alpha: CGFloat = game.state == .finished && !team.winner ? 0.55 : 1
        let pad: CGFloat = 22
        (color(team.color) ?? UIColor(white: 1, alpha: 0.3)).withAlphaComponent(alpha).setFill()
        UIBezierPath(roundedRect: CGRect(x: pad, y: y, width: 4, height: 50), cornerRadius: 2).fill()

        let logoRect = CGRect(x: pad + 16, y: y, width: 50, height: 50)
        UIColor(white: 1, alpha: 0.08).setFill()
        cg.fillEllipse(in: logoRect)
        if let url = team.logo, let logo = logos[url] {
            logo.draw(in: logoRect.insetBy(dx: 5, dy: 5), blendMode: .normal, alpha: alpha)
        }

        var right = ShelfCard.side - pad
        if game.state != .upcoming, !team.score.isEmpty {
            let score = text(team.score, size: 30, weight: .heavy, color: UIColor(white: 1, alpha: alpha))
            let size = score.size()
            score.draw(at: CGPoint(x: right - size.width, y: y + 25 - size.height / 2))
            right -= size.width + 8
        }
        let nameX = logoRect.maxX + 12
        let hasRecord = !team.record.isEmpty
        text(team.name, size: 23, weight: .bold, color: UIColor(white: 1, alpha: alpha))
            .draw(with: CGRect(x: nameX, y: hasRecord ? y + 2 : y + 11, width: right - nameX, height: 30),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        if hasRecord {
            text(team.record, size: 14, weight: .semibold, color: UIColor(white: 1, alpha: 0.6 * alpha))
                .draw(at: CGPoint(x: nameX, y: y + 31))
        }
    }

    private static func status(_ game: ShelfGame) -> String {
        switch game.state {
        case .live: return game.detail.isEmpty ? "ON NOW" : game.detail.uppercased()
        case .finished: return "FINAL"
        case .upcoming:
            guard let start = game.start else { return game.detail.uppercased() }
            let f = DateFormatter()
            f.timeStyle = .short
            f.dateStyle = .none
            return f.string(from: start).uppercased()
        }
    }

    private static func text(_ s: String, size: CGFloat, weight: UIFont.Weight, color: UIColor) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: s, attributes: [
            .font: UIFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
            .paragraphStyle: style,
        ])
    }

    /// ESPN's colours are hex without the "#".
    static func color(_ hex: String) -> UIColor? {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard clean.count == 6, let v = Int(clean, radix: 16) else { return nil }
        return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}
