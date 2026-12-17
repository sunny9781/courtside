import Foundation

/// 3.99: Settings › Score sources. Tests each place the app can get scores from (ESPN, ESPN's backup address,
/// the official NBA / NHL / MLB feeds) and the saved schedule on the device, so you can see what works with the
/// VPN off and with it on. Each test is one small download; nothing here holds a login or a stream address.
@MainActor
final class SourceCheck: ObservableObject {
    static let shared = SourceCheck()

    struct Source: Identifiable {
        let id: String
        let title: String
        let note: String
    }
    struct Result: Equatable {
        let ok: Bool
        let detail: String      // "0.4 s" or why it failed
        let at: Date
    }

    static let sources: [Source] = [
        Source(id: "espn", title: "ESPN", note: "First choice for every sport"),
        Source(id: "espn2", title: "ESPN backup address", note: "Tried if ESPN's main address fails"),
        Source(id: "nba", title: "NBA official", note: "Used if ESPN fails (NBA)"),
        Source(id: "nhl", title: "NHL official", note: "Used if ESPN fails (NHL)"),
        Source(id: "mlb", title: "MLB official", note: "Used if ESPN fails (MLB)"),
        Source(id: "disk", title: "Saved schedule", note: "Last good games kept on this device"),
    ]

    /// The table's rows (3.102): one per source, with the short name shown in the table.
    static let rows: [(id: String, name: String)] = [
        ("espn", "ESPN"), ("espn2", "ESPN backup"), ("nba", "NBA"), ("nhl", "NHL"), ("mlb", "MLB"), ("disk", "Saved"),
    ]

    /// A table cell: "✓ 0.4 s", "✗ blocked" or "–" (not tested yet).
    func cell(_ id: String, vpn: String) -> String {
        guard let r = result(id, vpn: vpn) else { return "–" }
        return "\(r.ok ? "✓" : "✗") \(r.detail)"
    }

    func isOK(_ id: String, vpn: String) -> Bool? { result(id, vpn: vpn)?.ok }

    /// Results by source id, for a run made with the VPN off ("off") and on ("on").
    @Published private(set) var results: [String: [String: Result]] = [:]
    @Published private(set) var running: String? = nil     // "off" / "on" while a test runs

    func result(_ id: String, vpn: String) -> Result? { results[id]?[vpn] }

    func run(vpn: String) async {
        guard running == nil else { return }
        running = vpn
        let day = ScheduleClient.dayAfter(0)
        let iso = Self.iso(day)
        let urls: [(String, String)] = [
            ("espn", "https://site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard"),
            ("espn2", "https://site.web.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard"),
            ("nba", "https://cdn.nba.com/static/json/liveData/scoreboard/todaysScoreboard_00.json"),
            ("nhl", "https://api-web.nhle.com/v1/schedule/\(iso)"),
            ("mlb", "https://statsapi.mlb.com/api/v1/schedule?sportId=1&date=\(iso)"),
        ]
        await withTaskGroup(of: (String, Result).self) { group in
            for (id, url) in urls {
                group.addTask { (id, await Self.probe(url)) }
            }
            for await (id, r) in group { results[id, default: [:]][vpn] = r }
        }
        let n = ScheduleCache.load(day: day, now: Date()).games.count
        results["disk", default: [:]][vpn] = Result(ok: n > 0, detail: n > 0 ? "\(n) games" : "none", at: Date())
        running = nil
    }

    private nonisolated static func probe(_ address: String) async -> Result {
        guard let url = URL(string: address) else { return Result(ok: false, detail: "bad address", at: Date()) }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        let start = Date()
        do {
            let (data, resp) = try await URLSession.shared.data(for: request)
            let secs = String(format: "%.1f s", Date().timeIntervalSince(start))
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if !(200...299).contains(code) { return Result(ok: false, detail: "blocked", at: Date()) }
            if (try? JSONSerialization.jsonObject(with: data)) == nil { return Result(ok: false, detail: "bad data", at: Date()) }
            return Result(ok: true, detail: secs, at: Date())
        } catch let e as URLError {
            return Result(ok: false, detail: e.code == .timedOut ? "timed out" : "no connection", at: Date())
        } catch {
            return Result(ok: false, detail: "failed", at: Date())
        }
    }

    private static func iso(_ yyyymmdd: String) -> String {
        guard yyyymmdd.count == 8 else { return yyyymmdd }
        let a = Array(yyyymmdd)
        return "\(String(a[0..<4]))-\(String(a[4..<6]))-\(String(a[6..<8]))"
    }
}
