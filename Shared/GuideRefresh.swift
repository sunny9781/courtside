import Foundation

/// 3.63 (Sunny 2026-12-10): when the guide downloads, instead of fixed times every 6 hours. Same rules as Android's
/// GuideRefresh.kt; keep them in step.
///
/// 1. By how much guide is left: a full download when most channels have under 3 hours of listings left (5 hours while
///    nothing plays, so it's usually done quietly before it's needed), when there's none, or when it's a day old.
/// 2. Cheap checks: every hour the provider is asked "has the guide file changed since?" (If-None-Match /
///    If-Modified-Since). Unchanged = nothing downloaded. Providers whose guide has no ETag or Last-Modified can't be
///    asked, so for them only rule 1 applies (gaps are filled per channel, AppModel.fillGuideGaps).
/// 3. Apple TV and iPhone/iPad can't run this while the app is closed, so it happens when the app opens or comes back
///    to the front (and every minute while it's open). The Mac keeps checking while it runs in the background.
enum GuideRefresh {
    /// How far ahead the guide is kept, at least (was 9 hours with the fixed times).
    static let ahead: TimeInterval = 12 * 3600
    private static let low: TimeInterval = 3 * 3600
    private static let lowIdle: TimeInterval = 5 * 3600
    private static let checkEvery: TimeInterval = 3600
    private static let maxAge: TimeInterval = 24 * 3600

    enum Action { case none, check, download }

    /// What's known about the saved guide's download: whose it is, when, and the provider's ETag / Last-Modified.
    struct Meta: Codable {
        var owner: String
        var savedAt: Date
        var checkedAt: Date
        var etag: String?
        var lastModified: String?
        var canCheck: Bool { etag != nil || lastModified != nil }
    }

    private static let key = "guideRefreshMeta"

    /// 3.67: hashed so M3U login URLs and Stalker MACs are never written plaintext to UserDefaults.
    static func owner(_ creds: XtreamCredentials) -> String {
        String(M3U.stableID(creds.server + "|" + creds.username + "|" + (creds.guide ?? "")))
    }

    static func meta(for creds: XtreamCredentials) -> Meta? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let m = try? JSONDecoder().decode(Meta.self, from: data), m.owner == owner(creds) else { return nil }
        return m
    }

    static func save(_ m: Meta) {
        if let data = try? JSONEncoder().encode(m) { UserDefaults.standard.set(data, forKey: key) }
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }

    /// When most channels' guide runs out: the median of their last programme's end.
    static func end(of guide: [String: [Programme]]) -> Date? {
        let ends = guide.values.compactMap { $0.last?.end }.sorted()
        return ends.isEmpty ? nil : ends[ends.count / 2]
    }

    /// What to do now. `idle`: nothing plays, so a download that's coming up anyway can happen now, quietly.
    /// `savedAt`: when the guide on screen was downloaded (stands in before 3.63, when there was no record).
    static func action(creds: XtreamCredentials, guideEnd: Date?, empty: Bool, savedAt: Date?, idle: Bool,
                       now: Date = Date()) -> Action {
        let m = meta(for: creds) ?? Meta(owner: owner(creds), savedAt: savedAt ?? .distantPast, checkedAt: .distantPast)
        // 3.67: providers with a short guide window (< 3–5h) or no matching IDs shouldn't re-download every 15 min.
        if now.timeIntervalSince(m.savedAt) < checkEvery { return .none }
        if empty { return .download }
        if (guideEnd ?? .distantPast).timeIntervalSince(now) < (idle ? lowIdle : low) { return .download }
        if now.timeIntervalSince(m.savedAt) > maxAge { return .download }
        if m.canCheck && now.timeIntervalSince(max(m.checkedAt, m.savedAt)) >= checkEvery { return .check }
        return .none
    }

    /// A check found nothing new.
    static func checked(_ creds: XtreamCredentials, savedAt: Date?) {
        var m = meta(for: creds) ?? Meta(owner: owner(creds), savedAt: savedAt ?? Date(), checkedAt: Date())
        m.checkedAt = Date()
        save(m)
    }

    /// A new guide was downloaded (validators nil = the provider can't be asked "changed?").
    static func downloaded(_ creds: XtreamCredentials, etag: String?, lastModified: String?) {
        save(Meta(owner: owner(creds), savedAt: Date(), checkedAt: Date(), etag: etag, lastModified: lastModified))
    }
}
