import SwiftUI
import TVServices
import UIKit

/// Courtside's Top Shelf: when its icon is in the top row of the Apple TV Home screen, today's games show above
/// the icons as score cards (NBA first; NFL, soccer or any live game when there's no NBA). Selecting a card opens
/// that game in Courtside.
final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent() async -> TVTopShelfContent? {
        let pick = await Scores.todaysPick()
        let games = Array(pick.games.prefix(12))
        guard !games.isEmpty else { return nil }

        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("topshelf", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = Int(Date().timeIntervalSince1970)

        // Every logo once, all at the same time.
        let logoURLs = Set(games.flatMap { [$0.first.logo, $0.second.logo] }.compactMap { $0 })
        let logos = await withTaskGroup(of: (URL, UIImage?).self) { group in
            for url in logoURLs { group.addTask { (url, await Self.image(url)) } }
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
            if let png = await Self.render(game, logos: logos), (try? png.write(to: file)) != nil {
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

    private static func image(_ url: URL) async -> UIImage? {
        guard let (data, _) = try? await URLSession.shared.data(from: url), let image = UIImage(data: data) else { return nil }
        // Small copies: the Top Shelf has little memory to spare.
        let side: CGFloat = 120
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            let scale = min(side / image.size.width, side / image.size.height)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        }
    }

    @MainActor
    private static func render(_ game: ShelfGame, logos: [URL: UIImage]) -> Data? {
        let renderer = ImageRenderer(content: ShelfCard(game: game, logos: logos))
        renderer.scale = 2
        return renderer.uiImage?.pngData()
    }
}

/// One card, drawn at 308 × 308 points (the Top Shelf's square size) and saved at twice that.
struct ShelfCard: View {
    let game: ShelfGame
    let logos: [URL: UIImage]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if game.state == .live {
                    Circle().fill(Color(red: 1, green: 0.27, blue: 0.23)).frame(width: 9, height: 9)
                }
                Text(status)
                    .font(.system(size: 16, weight: .heavy))
                    .tracking(0.5)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(game.leagueName.uppercased())
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            Spacer(minLength: 10)
            row(game.first)
            Spacer().frame(height: 14)
            row(game.second)
            Spacer(minLength: 10)
            Text(game.network.isEmpty ? " " : game.network)
                .font(.system(size: 20, weight: .black))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(22)
        .frame(width: 308, height: 308)
        .background(background)
        .environment(\.colorScheme, .dark)
    }

    private var status: String {
        switch game.state {
        case .live: return game.detail.isEmpty ? "ON NOW" : game.detail.uppercased()
        case .finished: return "FINAL"
        case .upcoming:
            guard let start = game.start else { return game.detail.uppercased() }
            return start.formatted(date: .omitted, time: .shortened).uppercased()
        }
    }

    private func row(_ team: ShelfTeam) -> some View {
        let dim = game.state == .finished && !team.winner
        return HStack(spacing: 12) {
            Capsule().fill(Self.color(team.color) ?? .white.opacity(0.3)).frame(width: 4, height: 50)
            ZStack {
                Circle().fill(.white.opacity(0.08))
                if let url = team.logo, let logo = logos[url] {
                    Image(uiImage: logo).resizable().scaledToFit().padding(5)
                }
            }
            .frame(width: 50, height: 50)
            VStack(alignment: .leading, spacing: 2) {
                Text(team.name)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if !team.record.isEmpty {
                    Text(team.record)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            Spacer(minLength: 4)
            if game.state != .upcoming {
                Text(team.score)
                    .font(.system(size: 30, weight: .heavy))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
        }
        .opacity(dim ? 0.55 : 1)
    }

    /// The two teams' colours fading into the dark card (like a scores app's cards).
    private var background: some View {
        let base = Color(red: 0.07, green: 0.08, blue: 0.10)
        let a = Self.color(game.first.color) ?? base
        let b = Self.color(game.second.color) ?? base
        return ZStack {
            base
            LinearGradient(colors: [a.opacity(0.55), base.opacity(0), b.opacity(0.5)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
        }
    }

    /// ESPN's colours are hex without the "#".
    static func color(_ hex: String) -> Color? {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard clean.count == 6, let v = Int(clean, radix: 16) else { return nil }
        return Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
