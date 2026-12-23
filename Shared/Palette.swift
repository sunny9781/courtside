import SwiftUI
import ImageIO

enum Theme {
    // The "Arena Night" colours (Sunny; same as the Android apps): Apple TV 3.58, iPhone and iPad 3.60, Mac 3.62.
    // A deep night background with a purple glow, purple-tinted solid panels (no blur), and an orange-to-pink fill on
    // what's picked (plus a glow on what's focused on the TV).
    /// 3.72: true while transparent full-screen browse mode is showing live video behind the TV app.
    /// 3.96: a plain static that SwiftUI can't watch, so views that paint panels also read
    /// `@Environment(\.backdropActive)` (set by TVShell) to redraw the moment it flips.
    static var backdropActive = false
    static let bg = Color(hex: 0x07080D)
    static var sidebar: Color { backdropActive ? Color(hex: 0x0E0D18).opacity(0.68) : Color(hex: 0x0E0D18) }
    static var card: Color { backdropActive ? Color(hex: 0x161527).opacity(0.56) : Color(hex: 0x161527) }
    static let cardHover = Color(hex: 0x1D1A31)
    static var raised: Color { backdropActive ? Color(hex: 0x241F3A).opacity(0.60) : Color(hex: 0x241F3A) }
    static let border = Color(hex: 0x4A4270)   // 3.124: was 0x332D4D (1.4:1, invisible on bright TVs)
    /// 3.167 (Sunny): Settings rows on Apple TV: brighter than `card`, with a lighter edge, and orange group headings.
    static let settingRow = Color(hex: 0x2B2749)
    static let settingEdge = Color(hex: 0x4F4878)
    static let heading = Color(hex: 0xFFA262)
    static let text = Color(hex: 0xF5F6FA)
    static let soft = Color(hex: 0xD9DBE6)
    static let muted = Color(hex: 0xA9AEC2)
    static let accent = Color(hex: 0xFF8A3D)
    static let onAccent = Color(hex: 0x14100C)
    static let matchBG = Color(hex: 0x3A2614)
    static let matchText = Color(hex: 0xFFD9BD)
    static let danger = Color(hex: 0xFF6B6B)
    static let winning = Color(hex: 0x4ADE80)
    static let losing = Color(hex: 0xF87171)
    /// Yellow for "a newer version is out" (it was also a finished winner's score until 3.165).
    static let champion = Color(hex: 0xFACC15)
    /// 3.165 (Sunny): a finished game's winning score: a darker green than a live leader's.
    static let finalWin = Color(hex: 0x2BB268)
    /// 3.165 (Sunny): the selected score card on Apple TV: a lighter purple instead of white, so its colours still show.
    static let cardFocused = Color(hex: 0x40376B)
    /// 3.124: the trailing team's name and score when scores are white/grey (Settings › Score colours).
    static let trailing = Color(hex: 0x9CA2BA)
    /// The other end of the TV's orange-to-pink gradient.
    static let accentPink = Color(hex: 0xFF3D77)
    /// The soft glow around the focused item on Apple TV.
    static let focusGlow = Color(hex: 0xFF4F70).opacity(0.55)
    /// Something picked (a tab, sport, category, chip) on every Apple app: orange to pink, faint enough for white text.
    static let selectedFill = AnyShapeStyle(LinearGradient(
        colors: [Color(hex: 0xFF8A3D).opacity(0.5), Color(hex: 0xFF3D77).opacity(0.4)],
        startPoint: .topLeading, endPoint: .bottomTrailing))

    static func display(_ size: CGFloat) -> Font {
        .system(size: size, weight: .bold)
    }
}

/// Arena Night (3.58 Apple TV, 3.60 iPhone/iPad, 3.62 Mac): the page background, the night colour with a purple glow from the
/// top right. Solid underneath, so a page drawn over another looks the same.
struct PageBackground: View {
    var body: some View {
        ZStack {
            Theme.bg
            GeometryReader { geo in
                RadialGradient(stops: [
                    .init(color: Color(hex: 0x3B1F6B), location: 0),
                    .init(color: Color(hex: 0x3B1F6B).opacity(0.35), location: 0.5),
                    .init(color: Color(hex: 0x3B1F6B).opacity(0), location: 1)
                ], center: UnitPoint(x: 0.88, y: -0.2), startRadius: 0, endRadius: geo.size.width * 0.75)
            }
        }
        .ignoresSafeArea()
    }
}

/// 3.124 (Sunny): a channel name for showing, without the provider's clutter: a short country or quality prefix
/// ("CA | TSN 1 HD", "4K | TSN 1 UHD") and a trailing quality word become small tags, leaving "TSN 1". Display only:
/// matching, search and sorting still use the full name. Same rules as Android's `ChannelName`.
enum ChannelName {
    private static let quality: Set<String> = ["UHD", "FHD", "HD", "SD", "4K", "HEVC", "HDR", "1080P", "720P", "RAW"]
    nonisolated(unsafe) private static var cache: [String: (String, [String])] = [:]
    private static let lock = NSLock()

    static func split(_ name: String) -> (name: String, tags: [String]) {
        lock.lock(); defer { lock.unlock() }
        if let hit = cache[name] { return hit }
        var rest = name.trimmingCharacters(in: .whitespaces)
        var tags: [String] = []
        if let bar = rest.firstIndex(where: { $0 == "|" || $0 == "┃" }) {
            let offset = rest.distance(from: rest.startIndex, to: bar)
            let head = rest[..<bar].trimmingCharacters(in: .whitespaces)
            if (1...5).contains(offset), !head.isEmpty, head.count <= 4, head.allSatisfy({ $0.isLetter || $0.isNumber }) {
                tags.append(head.uppercased())
                rest = rest[rest.index(after: bar)...].trimmingCharacters(in: .whitespaces)
            }
        }
        var words = rest.split(separator: " ").map(String.init)
        while words.count > 1 {
            let q = words.last!.uppercased().trimmingCharacters(in: CharacterSet(charactersIn: "()[]"))
            guard quality.contains(q) else { break }
            words.removeLast()
            if !tags.contains(q) { tags.append(q) }
        }
        let shown = words.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        let out = shown.isEmpty ? (name, [String]()) : (shown, tags)
        if cache.count > 5000 { cache.removeAll() }
        cache[name] = out
        return out
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

extension Game {
    /// Score colour for one side: live leader green, trailing red; final winner darker green (3.165), loser grey;
    /// tied stays white; not started is grey.
    /// Team names and titles: grey once the game is over (2.82, Sunny).
    var nameColor: Color { state == .finished ? Theme.muted : Theme.text }

    /// 3.124: a finished game that this side won (a higher score). False for ties and games without numbers.
    func won(_ side: Team) -> Bool {
        let other = side == away ? home : away
        guard state == .finished, let mine = Double(side.score), let theirs = Double(other.score) else { return false }
        return mine > theirs
    }

    /// 3.124 (Sunny): finished score cards are greyscale except the winner's logo, name and score.
    func greyed(_ side: Team) -> Bool { state == .finished && !won(side) }

    /// One side's name colour: finished games grey, except the winner (3.124).
    func nameColor(_ side: Team) -> Color { state == .finished ? (won(side) ? Theme.text : Theme.muted) : nameColor }

    func scoreColor(_ side: Team) -> Color {
        let other = side == away ? home : away
        guard let mine = Double(side.score), let theirs = Double(other.score) else { return Theme.text }
        switch state {
        case .upcoming:
            return Theme.muted
        case .live:
            // 3.124 (Sunny): Settings › Red and green scores off = leader (and a tie) white, trailing grey.
            if !(UserDefaults.standard.object(forKey: Prefs.redGreenScores) as? Bool ?? true) {
                return mine >= theirs ? Theme.text : Theme.trailing
            }
            if mine == theirs { return Theme.winning }
            return mine > theirs ? Theme.winning : Theme.losing
        case .finished:
            if mine == theirs { return Theme.text }
            // 3.165 (Sunny): darker green (was gold); white with Red and green scores off.
            let green = UserDefaults.standard.object(forKey: Prefs.redGreenScores) as? Bool ?? true
            return mine > theirs ? (green ? Theme.finalWin : Theme.text) : Theme.muted
        }
    }
}

extension URL {
    /// ESPN's logos are 500-pixel images; rows show them at about 30 points. ESPN's image server sends them at the
    /// size they're shown (sharp on a 4K TV and Retina screens too), so there's much less to download and shrink.
    /// Other addresses are left as they are.
    func smallLogo(_ size: CGFloat) -> URL {
        let s = absoluteString
        let prefix = "https://a.espncdn.com/i/"
        guard s.hasPrefix(prefix), query == nil else { return self }
        let px = Int(min(max(size * 3, 48), 160))
        return URL(string: "https://a.espncdn.com/combiner/i?img=/i/\(s.dropFirst(prefix.count))&w=\(px)&h=\(px)") ?? self
    }
}

#if canImport(UIKit)
import UIKit
typealias LogoPlatformImage = UIImage
#else
import AppKit
typealias LogoPlatformImage = NSImage
#endif

/// Logos, kept once they've loaded: in memory for the session (so redrawing Home, switching sports or scrolling
/// shows them at once, without downloading or decoding them again) and on disk for 30 MB (so the next launch doesn't
/// download them either). One download per address, however many cards show it.
@MainActor
final class LogoCache {
    static let shared = LogoCache()
    private let memory = NSCache<NSURL, LogoPlatformImage>()
    private var loading: [URL: Task<LogoPlatformImage?, Never>] = [:]
    /// Addresses that failed, and when: tried again after 5 minutes (3.37; a network blip as the Apple TV wakes
    /// used to leave logos blank until the next launch).
    private var failed: [URL: Date] = [:]
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 60 << 20,
                                   directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
                                       .appendingPathComponent("Courtside/logos", isDirectory: true))
        // A logo doesn't change: use the saved copy without asking the server again.
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: config)
    }()

    init() {
        memory.countLimit = 600
        memory.totalCostLimit = 60 << 20
    }

    func cached(_ url: URL) -> LogoPlatformImage? { memory.object(forKey: url as NSURL) }
    func hasFailed(_ url: URL) -> Bool {
        guard let at = failed[url] else { return false }
        return Date().timeIntervalSince(at) < 300
    }

    /// 3.87: downloads, downsamples, and pre-decodes images OFF the main thread (ImageIO thumbnail) so fast
    /// scrolling on Apple TV never stalls the main UI thread decoding oversized PNG/JPEG logos or posters.
    nonisolated private static func decodeDownsampled(_ data: Data, maxPixelSize: Int) -> LogoPlatformImage? {
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        if let src = CGImageSourceCreateWithData(data as CFData, nil),
           let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) {
            #if canImport(UIKit)
            return UIImage(cgImage: cg)
            #else
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            #endif
        }
        return LogoPlatformImage(data: data)
    }

    func load(_ url: URL, maxPixelSize: Int = 160) async -> LogoPlatformImage? {
        if let image = cached(url) { return image }
        if hasFailed(url) { return nil }
        if let task = loading[url] { return await task.value }
        let session = self.session
        let task = Task.detached(priority: .utility) { () -> LogoPlatformImage? in
            guard let (data, response) = try? await session.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode ?? 200 < 400 else { return nil }
            return Self.decodeDownsampled(data, maxPixelSize: maxPixelSize)
        }
        loading[url] = task
        let image = await task.value
        loading[url] = nil
        if let image {
            #if canImport(UIKit)
            let cost = Int(image.size.width * image.size.height * 4)
            #else
            let cost = Int(image.size.width * image.size.height * 4)
            #endif
            memory.setObject(image, forKey: url as NSURL, cost: cost)
            failed[url] = nil
        } else {
            failed[url] = Date()
        }
        return image
    }
}

/// A logo at the size it's shown; if the small version won't load, the full-size one. Loaded once (LogoCache), so a
/// card drawn again shows it straight away.
struct SmallLogoImage<Placeholder: View>: View {
    let url: URL?
    let size: CGFloat
    var inset: CGFloat = 0
    @ViewBuilder let placeholder: () -> Placeholder
    @State private var image: LogoPlatformImage?

    private var small: URL? { url?.smallLogo(size) }

    var body: some View {
        Group {
            if let image = image ?? small.flatMap({ LogoCache.shared.cached($0) }) ?? url.flatMap({ LogoCache.shared.cached($0) }) {
                #if canImport(UIKit)
                Image(uiImage: image).resizable().scaledToFit().padding(inset)
                #else
                Image(nsImage: image).resizable().scaledToFit().padding(inset)
                #endif
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            guard image == nil, let small, let url else { return }
            if let found = await LogoCache.shared.load(small) { image = found; return }
            if small != url, let full = await LogoCache.shared.load(url) { image = full }
        }
    }
}

extension View {
    /// Runs `action` once a second while the view is on screen (3.37). Replaces `onReceive(Timer.publish…)` in
    /// `body`, which started a new timer on every redraw (so the player's stall check could keep being put off).
    func everySecond(_ action: @escaping @MainActor () -> Void) -> some View {
        task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { break }
                await MainActor.run { action() }
            }
        }
    }
}

/// 3.96: the transparent player is showing behind the pages. Views that use `Theme.card`/`raised`/`backdropActive`
/// read this so they redraw when it changes (otherwise score panels stayed dark until focus moved over them).
private struct BackdropActiveKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var backdropActive: Bool {
        get { self[BackdropActiveKey.self] }
        set { self[BackdropActiveKey.self] = newValue }
    }
}
