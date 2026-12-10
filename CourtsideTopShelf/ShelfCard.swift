import UIKit
import ImageIO

/// 3.18: a tall score card for the Top Shelf (poster shape, 2:3), drawn with UIKit like the app's score cards:
/// status at the top, the two teams stacked (logo, name, record, score), the network at the bottom.
///
/// The picture goes to the Home screen as a data: address (a JPEG inside the address itself). The Home screen can't
/// open files the add-on writes, and a free Apple account can't share a folder with it (App Groups).
enum ShelfCard {
    static let size = CGSize(width: 400, height: 600)

    /// "data:image/jpeg;base64,…", or nil if drawing failed.
    static func dataURL(_ game: ShelfGame, logos: [URL: UIImage]) -> URL? {
        guard let jpeg = draw(game, logos: logos) else { return nil }
        return URL(string: "data:image/jpeg;base64," + jpeg.base64EncodedString())
    }

    /// 3.19: a sport card for when nothing is live: the sport's symbol big in the middle and its name underneath
    /// (a star on favourites).
    static func sportURL(_ name: String, symbol: String, favorite: Bool) -> URL? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let w = size.width, h = size.height
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let space = CGColorSpaceCreateDeviceRGB()
            let top = UIColor(red: 0.16, green: 0.19, blue: 0.26, alpha: 1), bottom = UIColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1)
            if let g = CGGradient(colorsSpace: space, colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1]) {
                cg.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: h), options: [])
            }
            let config = UIImage.SymbolConfiguration(pointSize: 150, weight: .semibold)
            if let icon = UIImage(systemName: symbol, withConfiguration: config)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                let s = icon.size
                icon.draw(in: CGRect(x: (w - s.width) / 2, y: h * 0.42 - s.height / 2, width: s.width, height: s.height))
            }
            text(name, size: 40, weight: .heavy, color: .white, centered: true)
                .draw(with: CGRect(x: 20, y: h * 0.72, width: w - 40, height: 50),
                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            if favorite {
                let star = UIImage(systemName: "star.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 30, weight: .bold))?
                    .withTintColor(UIColor(red: 1, green: 0.8, blue: 0.2, alpha: 1), renderingMode: .alwaysOriginal)
                star?.draw(at: CGPoint(x: w - 64, y: 28))
            }
        }
        guard let jpeg = image.jpegData(compressionQuality: 0.8) else { return nil }
        return URL(string: "data:image/jpeg;base64," + jpeg.base64EncodedString())
    }

    static func draw(_ game: ShelfGame, logos: [URL: UIImage]) -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let w = size.width, h = size.height
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            UIColor(red: 0.07, green: 0.08, blue: 0.10, alpha: 1).setFill()
            cg.fill(CGRect(origin: .zero, size: size))
            // Each team's colour fades in behind its half.
            let space = CGColorSpaceCreateDeviceRGB()
            for (team, top) in [(game.first, true), (game.second, false)] {
                let c = (color(team.color) ?? UIColor(white: 0.3, alpha: 1)).withAlphaComponent(0.45)
                let colors = (top ? [c, .clear] : [UIColor.clear, c]).map(\.cgColor) as CFArray
                if let g = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) {
                    let y0: CGFloat = top ? 0 : h / 2, y1: CGFloat = top ? h / 2 : h
                    cg.drawLinearGradient(g, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1), options: [])
                }
            }

            let pad: CGFloat = 28
            // Top: status (red dot when live) on the left, league on the right.
            var x = pad
            if game.state == .live {
                UIColor(red: 1, green: 0.27, blue: 0.23, alpha: 1).setFill()
                cg.fillEllipse(in: CGRect(x: x, y: pad + 8, width: 14, height: 14))
                x += 24
            }
            let league = text(game.leagueName.uppercased(), size: 18, weight: .bold, color: UIColor(white: 1, alpha: 0.6))
            let leagueWidth = min(league.size().width, 140)
            league.draw(with: CGRect(x: w - pad - leagueWidth, y: pad + 4, width: leagueWidth, height: 24),
                        options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            text(status(game), size: 26, weight: .heavy, color: .white)
                .draw(with: CGRect(x: x, y: pad, width: w - pad - leagueWidth - 12 - x, height: 32),
                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)

            team(game.first, game: game, top: 92, logos: logos, cg: cg)
            // Between the teams: "at" (away at home) or "v" (soccer, home first).
            let mid = text(game.homeFirst ? "v" : "at", size: 20, weight: .semibold, color: UIColor(white: 1, alpha: 0.45))
            let midSize = mid.size()
            UIColor(white: 1, alpha: 0.15).setFill()
            cg.fill(CGRect(x: pad, y: h / 2 + 18, width: (w - midSize.width) / 2 - pad - 10, height: 1.5))
            cg.fill(CGRect(x: (w + midSize.width) / 2 + 10, y: h / 2 + 18, width: (w - midSize.width) / 2 - pad - 10, height: 1.5))
            mid.draw(at: CGPoint(x: (w - midSize.width) / 2, y: h / 2 + 18 - midSize.height / 2))
            team(game.second, game: game, top: h / 2 + 48, logos: logos, cg: cg)

            if !game.network.isEmpty {
                text(game.network, size: 24, weight: .black, color: .white, centered: true)
                    .draw(with: CGRect(x: pad, y: h - pad - 30, width: w - pad * 2, height: 32),
                          options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            }
        }
        return image.jpegData(compressionQuality: 0.8)
    }

    /// One team: logo on the left, score big on the right, name and record underneath.
    private static func team(_ team: ShelfTeam, game: ShelfGame, top: CGFloat, logos: [URL: UIImage], cg: CGContext) {
        let pad: CGFloat = 28
        let dim: CGFloat = game.state == .finished && !team.winner ? 0.5 : 1
        let logoRect = CGRect(x: pad, y: top, width: 120, height: 120)
        UIColor(white: 1, alpha: 0.1).setFill()
        cg.fillEllipse(in: logoRect)
        if let url = team.logo, let logo = logos[url] {
            logo.draw(in: logoRect.insetBy(dx: 12, dy: 12), blendMode: .normal, alpha: dim)
        }
        if game.state != .upcoming, !team.score.isEmpty {
            let score = text(team.score, size: 84, weight: .heavy, color: UIColor(white: 1, alpha: dim))
            let s = score.size()
            score.draw(at: CGPoint(x: size.width - pad - s.width, y: logoRect.midY - s.height / 2))
        }
        text(team.name, size: 30, weight: .bold, color: UIColor(white: 1, alpha: dim))
            .draw(with: CGRect(x: pad, y: logoRect.maxY + 10, width: size.width - pad * 2, height: 38),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        if !team.record.isEmpty {
            text(team.record, size: 20, weight: .semibold, color: UIColor(white: 1, alpha: 0.6 * dim))
                .draw(at: CGPoint(x: pad, y: logoRect.maxY + 48))
        }
    }

    private static func status(_ game: ShelfGame) -> String {
        switch game.state {
        case .live: return game.detail.isEmpty ? "LIVE" : game.detail.uppercased()
        case .finished: return "FINAL"
        case .upcoming:
            guard let start = game.start else { return game.detail.uppercased() }
            let f = DateFormatter()
            f.timeStyle = .short
            f.dateStyle = .none
            return f.string(from: start).uppercased()
        }
    }

    private static func text(_ s: String, size: CGFloat, weight: UIFont.Weight, color: UIColor,
                             centered: Bool = false) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        if centered { style.alignment = .center }
        return NSAttributedString(string: s, attributes: [
            .font: UIFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
            .paragraphStyle: style,
        ])
    }

    static func color(_ hex: String) -> UIColor? {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard clean.count == 6, let v = Int(clean, radix: 16) else { return nil }
        return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    /// A team logo, downloaded and decoded directly as a 160 px thumbnail (3.67) so busy sports weekends stay well
    /// inside tvOS's tight Top Shelf memory limit.
    static func logo(_ url: URL) async -> UIImage? {
        guard let (data, _) = try? await Scores.session.data(from: url) else { return nil }
        return autoreleasepool {
            guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: 160
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
            return UIImage(cgImage: cg)
        }
    }
}
