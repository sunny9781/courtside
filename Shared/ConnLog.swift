import Foundation

/// What used a connection to the provider, newest first (Settings › Connection log): streams opened and closed,
/// downloads started and finished, and what the provider said was in use. Never holds an address (they contain the
/// login): streams are named by their stream number only.
final class ConnLog: ObservableObject {
    static let shared = ConnLog()
    @Published private(set) var entries: [String] = []

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm:ss a"
        return f
    }()

    static func add(_ message: String) {
        // 3.152: whatever a message carries, an address (it can hold the login) never gets in.
        let text = message.replacingOccurrences(of: "(?i)https?://\\S+", with: "(address hidden)", options: .regularExpression)
        let now = Date()
        // 3.67: format on the main queue so DateFormatter is never touched concurrently from background threads.
        DispatchQueue.main.async {
            let line = "\(time.string(from: now))  \(text)"
            shared.entries.insert(line, at: 0)
            if shared.entries.count > 40 { shared.entries.removeLast(shared.entries.count - 40) }
        }
    }

    /// "stream 12345 (TS)" from a stream address, without the login in it.
    static func stream(_ url: URL?) -> String {
        guard let url else { return "stream" }
        // Only ever a channel number: an M3U address's last part can be a login token (2.96).
        let id = StreamStats.id(of: url).map(String.init) ?? "?"
        return "stream \(id) (\(url.pathExtension == "m3u8" ? "HLS" : "TS"))"
    }
}
