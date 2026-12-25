import Foundation
import Compression

enum XtreamError: LocalizedError {
    case badServer
    case loginFailed(String)
    case badResponse
    case guideUnreadable
    case noGuide
    case playlistUnreadable(String)

    var errorDescription: String? {
        switch self {
        case .badServer:
            return "That server address doesn't look right. It should look like http://example.com:8080"
        case .loginFailed(let why):
            return why
        case .badResponse:
            return "The server replied with something that isn't an Xtream Codes response."
        case .guideUnreadable:
            return "The provider's guide file couldn't be read."
        case .noGuide:
            return "This M3U playlist has no guide address. Add an XMLTV guide address to the account for the EPG."
        case .playlistUnreadable(let why):
            return why
        }
    }
}

struct XtreamClient {
    let creds: XtreamCredentials

    private var base: String {
        var s = creds.server.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = s.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            s = "http://" + s
        }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    private func url(_ path: String, action: String? = nil, extra: [URLQueryItem] = []) throws -> URL {
        guard var comps = URLComponents(string: base + path) else { throw XtreamError.badServer }
        var items = [
            URLQueryItem(name: "username", value: creds.username),
            URLQueryItem(name: "password", value: creds.password)
        ]
        if let action {
            items.append(URLQueryItem(name: "action", value: action))
        }
        comps.queryItems = items + extra
        guard let url = comps.url else { throw XtreamError.badServer }
        return url
    }

    /// The sign-in address.
    func apiURL() -> URL? { try? url("/player_api.php") }

    private func getJSON(action: String?, extra: [URLQueryItem] = []) async throws -> Any {
        var request = URLRequest(url: try url("/player_api.php", action: action, extra: extra))
        request.timeoutInterval = 45
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw XtreamError.loginFailed("The server refused the request. Check the address, username and password.")
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) else {
            throw XtreamError.badResponse
        }
        return json
    }

    /// Checks the login and returns the account details. Throws with a readable message when it fails.
    @discardableResult
    func login() async throws -> AccountInfo {
        if creds.isStalker { return try await Stalker.login(creds) }
        if creds.isM3U {
            // An M3U playlist has no account details: it works if it downloads and has live channels in it.
            let list = try await M3U.download(creds.server)
            guard !list.channels.isEmpty else {
                throw XtreamError.playlistUnreadable("That playlist has no live channels in it.")
            }
            return .m3u
        }
        let json = try await getJSON(action: nil)
        guard let dict = json as? [String: Any],
              let user = dict["user_info"] as? [String: Any] else {
            throw XtreamError.badResponse
        }
        if (Flex.int(user["auth"]) ?? 0) != 1 {
            throw XtreamError.loginFailed("Wrong username or password.")
        }
        let status = (user["status"] as? String) ?? "Unknown"
        if status.lowercased() != "active" {
            throw XtreamError.loginFailed("The account is not active (status: \(status)).")
        }
        var expires: Date?
        if let exp = Flex.int(user["exp_date"]), exp > 0 {
            expires = Date(timeIntervalSince1970: TimeInterval(exp))
        }
        return AccountInfo(status: status,
                           expires: expires,
                           maxConnections: Flex.int(user["max_connections"]),
                           activeConnections: Flex.int(user["active_cons"]))
    }

    /// Live categories and channels (films and series load separately, in Movies & Shows, 3.35).
    func live() async throws -> (categories: [ChannelCategory], channels: [Channel]) {
        if creds.isStalker { return try await Stalker.live(creds) }
        if creds.isM3U {
            let list = try await M3U.download(creds.server)
            M3U.rememberGuide(list.guide, for: creds)
            let server = creds.server
            await MainActor.run { M3U.lastVod = (server, list.vod) }
            return (list.categories, list.channels)
        }
        // One after the other, never both at once: some providers count each open request as a connection.
        let cats = try await getJSON(action: "get_live_categories")
        let streams = try await getJSON(action: "get_live_streams")

        var categories: [ChannelCategory] = []
        for item in (cats as? [[String: Any]]) ?? [] {
            if let id = Flex.string(item["category_id"]), let name = item["category_name"] as? String {
                categories.append(ChannelCategory(id: id, name: name))
            }
        }
        let names = Dictionary(categories.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })

        guard let list = streams as? [[String: Any]] else { throw XtreamError.badResponse }
        let channels: [Channel] = list.compactMap { item in
            guard let id = Flex.int(item["stream_id"]), let name = item["name"] as? String else { return nil }
            let categoryID = Flex.string(item["category_id"]) ?? ""
            let epg = (Flex.string(item["epg_channel_id"]) ?? "").trimmingCharacters(in: .whitespaces).lowercased()
            var icon: URL?
            if let raw = item["stream_icon"] as? String, raw.lowercased().hasPrefix("http") {
                icon = URL(string: raw)
            }
            return Channel(id: id, number: Flex.int(item["num"]), name: name, categoryID: categoryID,
                           categoryName: names[categoryID] ?? "", epgID: epg, icon: icon,
                           archiveDays: Flex.int(item["tv_archive"]) == 1 ? min(max(Flex.int(item["tv_archive_duration"]) ?? 0, 0), 30) : nil)
        }
        return (categories, channels)
    }

    /// Downloads the provider's full XMLTV guide to a file.
    /// `progress` gets the bytes received and the total (or -1 when the provider doesn't say).
    /// What the provider said about the guide file, to ask "changed since?" next time (3.63).
    struct GuideValidators { let etag: String?; let lastModified: String? }

    /// Downloads the guide file. With `etag` / `lastModified` from the last download (3.63), the provider can answer
    /// "not changed" (304): then nothing is downloaded and this returns nil.
    @discardableResult
    func downloadGuide(to destination: URL, etag: String? = nil, lastModified: String? = nil,
                       progress: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in }) async throws -> GuideValidators? {
        let address: URL
        if creds.isM3U {
            // The guide address typed in the account, else the one the playlist names in its header.
            guard let raw = creds.guide ?? M3U.rememberedGuide(for: creds), let u = URL(string: raw) else {
                throw XtreamError.noGuide
            }
            address = u
        } else {
            address = try url("/xmltv.php")
        }
        var request = URLRequest(url: address)
        request.timeoutInterval = 300
        // The app asks "changed?" itself, so the system's cache mustn't answer for the provider.
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        if let lastModified { request.setValue(lastModified, forHTTPHeaderField: "If-Modified-Since") }
        let watcher = DownloadWatcher(onProgress: progress)
        let (tmp, response) = try await URLSession.shared.download(for: request, delegate: watcher)
        if let http = response as? HTTPURLResponse, http.statusCode == 304 {
            try? FileManager.default.removeItem(at: tmp)
            return nil
        }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw XtreamError.guideUnreadable
        }
        func header(_ name: String) -> String? {
            (http.value(forHTTPHeaderField: name)?.trimmingCharacters(in: .whitespaces)).flatMap { $0.isEmpty ? nil : $0 }
        }
        let validators = GuideValidators(etag: header("ETag"), lastModified: header("Last-Modified"))
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: destination)
        // M3U guides are often .xml.gz files.
        if M3U.isGzip(tmp) {
            defer { try? FileManager.default.removeItem(at: tmp) }
            guard M3U.gunzip(tmp, to: destination) else { throw XtreamError.guideUnreadable }
        } else {
            try FileManager.default.moveItem(at: tmp, to: destination)
        }
        return validators
    }

    /// 3.63: a channel's next few programmes straight from the provider (get_short_epg), for a channel the guide file
    /// had nothing on now. Titles come base64-encoded; times as Unix seconds. Xtream only.
    func shortGuide(streamID: Int, limit: Int = 8) async throws -> [Programme] {
        guard !creds.isM3U, !creds.isStalker else { return [] }
        var u = try url("/player_api.php", action: "get_short_epg")
        if var comps = URLComponents(url: u, resolvingAgainstBaseURL: false) {
            comps.queryItems = (comps.queryItems ?? []) + [URLQueryItem(name: "stream_id", value: String(streamID)),
                                                           URLQueryItem(name: "limit", value: String(limit))]
            u = comps.url ?? u
        }
        var request = URLRequest(url: u)
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let listings = json["epg_listings"] as? [[String: Any]] else { return [] }
        func seconds(_ v: Any?) -> TimeInterval? {
            if let s = v as? String { return TimeInterval(s) }
            if let n = v as? NSNumber { return n.doubleValue }
            return nil
        }
        var out: [Programme] = []
        for o in listings {
            guard let start = seconds(o["start_timestamp"]), let stop = seconds(o["stop_timestamp"]), stop > start else { continue }
            let raw = (o["title"] as? String) ?? ""
            let decoded = Data(base64Encoded: raw, options: .ignoreUnknownCharacters).flatMap { String(data: $0, encoding: .utf8) }
            let title = (decoded?.isEmpty == false ? decoded! : raw).trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(Programme(title: title, start: Date(timeIntervalSince1970: start), end: Date(timeIntervalSince1970: stop)))
        }
        return out.sorted { $0.start < $1.start }
    }

    /// Reads only the wanted channels and time window out of a guide file.
    static func parseGuide(file: URL, wanted: Set<String>, from: Date, to: Date) throws -> [String: [Programme]] {
        guard let stream = InputStream(url: file) else { throw XtreamError.guideUnreadable }
        let delegate = XMLTVParser(wanted: wanted, from: from, to: to)
        let parser = XMLParser(stream: stream)
        parser.delegate = delegate
        let ok = parser.parse()
        if !ok && delegate.result.isEmpty { throw XtreamError.guideUnreadable }
        return delegate.result.mapValues { $0.sorted { $0.start < $1.start } }
    }

    /// The stream address contains the username and password, so never log or share it.
    // MARK: Movies & Shows (3.35)

    /// Downloads one player_api call's answer to a file (films and series lists can be tens of megabytes, so they go
    /// to disk, not memory). `label` names it in the connection log; the address holds the login and is never logged.
    func vodDownload(action: String, extra: [URLQueryItem], to file: URL, label: String) async throws {
        var u = try url("/player_api.php", action: action)
        if !extra.isEmpty, var comps = URLComponents(url: u, resolvingAgainstBaseURL: false) {
            comps.queryItems = (comps.queryItems ?? []) + extra
            u = comps.url ?? u
        }
        ConnLog.add("Downloading \(label)")
        var request = URLRequest(url: u)
        request.timeoutInterval = 120
        let (tmp, response) = try await URLSession.shared.download(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            try? FileManager.default.removeItem(at: tmp)
            throw XtreamError.loginFailed("The server refused the request.")
        }
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: tmp, to: file)
        ConnLog.add("Finished \(label)")
    }

    private func vodPath(_ kind: String, _ id: Int, _ ext: String?) -> URL? {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard let user = creds.username.addingPercentEncoding(withAllowedCharacters: allowed),
              let pass = creds.password.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        let e = (ext ?? "").isEmpty ? "mp4" : ext!
        return URL(string: "\(base)/\(kind)/\(user)/\(pass)/\(id).\(e)")
    }

    /// A film's address (`ext`: the file's own type, mp4 or mkv usually). Contains the login: never log it.
    func movieURL(id: Int, ext: String?) -> URL? { vodPath("movie", id, ext) }

    /// A series episode's address. Contains the login: never log it.
    func episodeURL(id: Int, ext: String?) -> URL? { vodPath("series", id, ext) }

    /// 3.172: the saved programmes of a channel with an archive (the one on now, then earlier ones, newest first) and
    /// the provider's time zone, which its timeshift addresses are written in.
    func archive(of channel: Channel) async throws -> (shows: [Programme], zone: String) {
        let account = try? await getJSON(action: nil) as? [String: Any]
        let zone = (account?["server_info"] as? [String: Any])?["timezone"] as? String ?? ""
        let answer = try await getJSON(action: "get_simple_data_table",
                                       extra: [URLQueryItem(name: "stream_id", value: String(channel.id))])
        let listings = (answer as? [String: Any])?["epg_listings"] as? [[String: Any]] ?? []
        let now = Date(), from = now.addingTimeInterval(-Double(channel.archiveDays ?? 0) * 86_400)
        var seen = Set<Date>()
        let shows: [Programme] = listings.compactMap { item in
            guard let s = Flex.int(item["start_timestamp"]), let e = Flex.int(item["stop_timestamp"]), e > s else { return nil }
            let start = Date(timeIntervalSince1970: Double(s)), end = Date(timeIntervalSince1970: Double(e))
            // The show on now is often marked "not saved" until it ends; starting it over still works.
            guard start <= now, start >= from, end > now || Flex.int(item["has_archive"]) != 0,
                  seen.insert(start).inserted else { return nil }
            let raw = item["title"] as? String ?? ""
            let title = Data(base64Encoded: raw).flatMap { String(data: $0, encoding: .utf8) } ?? raw
            return Programme(title: title.trimmingCharacters(in: .whitespacesAndNewlines), start: start, end: end)
        }
        return (Array(shows.sorted { $0.start > $1.start }.prefix(400)), zone)
    }

    /// 3.172: a saved programme (five minutes extra, as shows run over). Contains the login: never log it.
    func timeshiftURL(for channel: Channel, show: Programme, zone: String) -> URL? {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd:HH-mm"
        if let z = TimeZone(identifier: zone) { format.timeZone = z }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard let user = creds.username.addingPercentEncoding(withAllowedCharacters: allowed),
              let pass = creds.password.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        let minutes = Int(show.end.timeIntervalSince(show.start) / 60) + 5
        return URL(string: "\(base)/timeshift/\(user)/\(pass)/\(minutes)/\(format.string(from: show.start))/\(channel.id).ts")
    }

    func streamURL(for channel: Channel, hls: Bool) -> URL? {
        if creds.isStalker { return Stalker.streamURL(creds, channel: channel, hls: hls) }
        if creds.isM3U {
            // The playlist's own address. Where an HLS copy is wanted (iPhone's player can't play TS), a ".ts"
            // address is tried as ".m3u8", which is how Xtream-style providers serve both.
            guard var u = channel.url else { return nil }
            if hls, u.pathExtension.lowercased() == "ts",
               var comps = URLComponents(url: u, resolvingAgainstBaseURL: false) {
                comps.path = String(comps.path.dropLast(3)) + ".m3u8"
                u = comps.url ?? u
            }
            M3U.note(u, channel: channel.id)
            return u
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard let user = creds.username.addingPercentEncoding(withAllowedCharacters: allowed),
              let pass = creds.password.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "\(base)/live/\(user)/\(pass)/\(channel.id).\(hls ? "m3u8" : "ts")")
    }
}

/// Reports how much of a download has come in (for "Refreshing EPG 45%").
final class DownloadWatcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Int64, Int64) -> Void
    private var observation: NSKeyValueObservation?
    private var lastTold: Int64 = -1

    init(onProgress: @escaping @Sendable (Int64, Int64) -> Void) { self.onProgress = onProgress }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        // Told at most once per 256 KB (the progress changes on every network chunk).
        observation = task.progress.observe(\.completedUnitCount) { [weak self] p, _ in
            guard let self else { return }
            let done = p.completedUnitCount
            guard self.lastTold < 0 || done - self.lastTold >= 262_144 || (p.totalUnitCount > 0 && done >= p.totalUnitCount) else { return }
            self.lastTold = done
            self.onProgress(done, p.totalUnitCount)
        }
    }
}

/// Streaming XMLTV reader that keeps only what the app shows, so huge guide files stay cheap.
final class XMLTVParser: NSObject, XMLParserDelegate {
    private let wanted: Set<String>
    private let from: Date
    private let to: Date
    private(set) var result: [String: [Programme]] = [:]

    private var channel: String?
    private var start: Date?
    private var end: Date?
    private var inTitle = false
    private var hasTitle = false
    private var title = ""

    private let withZone: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMddHHmmss Z"
        return f
    }()

    private let plain: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMddHHmmss"
        return f
    }()

    init(wanted: Set<String>, from: Date, to: Date) {
        self.wanted = wanted
        self.from = from
        self.to = to
    }

    private func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        if let d = withZone.date(from: text) { return d }
        // 3.152: some guides leave out the space ("20261221190000-0500"); read as UTC those were hours off.
        let zone = text.dropFirst(14)
        if zone.first == "+" || zone.first == "-", let d = withZone.date(from: "\(text.prefix(14)) \(zone)") { return d }
        return plain.date(from: String(text.prefix(14)))
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "programme" {
            channel = nil
            guard let ch = attributeDict["channel"]?.lowercased(), wanted.contains(ch),
                  let s = date(attributeDict["start"]), let e = date(attributeDict["stop"]),
                  s < to, e > from else { return }
            channel = ch
            start = s
            end = e
            hasTitle = false
            title = ""
        } else if elementName == "title", channel != nil, !hasTitle {
            inTitle = true
            title = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inTitle { title += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "title", inTitle {
            inTitle = false
            hasTitle = true
        } else if elementName == "programme", let ch = channel, let s = start, let e = end {
            let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
            result[ch, default: []].append(Programme(title: clean, start: s, end: e))
            channel = nil
        }
    }
}

/// M3U playlists (2.96): the other common way IPTV providers hand out their channels.
/// Reads #EXTM3U / #EXTINF lines (tvg-id, tvg-name, tvg-logo, tvg-chno, group-title, #EXTGRP) and keeps live
/// channels only: films and series entries (/movie/, /series/, .mp4, .mkv…) are skipped, like the Xtream login.
enum M3U {
    struct Playlist {
        var categories: [ChannelCategory]
        var channels: [Channel]
        /// The guide address in the header (url-tvg / x-tvg-url), if any.
        var guide: String?
        /// 3.35: the playlist's films and episodes, for Movies & Shows (at most `maxVod`).
        var vod: [VodEntry] = []
    }

    struct VodEntry {
        let name: String
        let group: String
        let logo: String?
        let url: String
    }

    static let maxVod = 120_000
    /// The films and episodes of the last playlist downloaded this launch (address, entries); never saved.
    @MainActor static var lastVod: (address: String, entries: [VodEntry])?

    static func download(_ address: String) async throws -> Playlist {
        guard let url = URL(string: address), url.scheme?.hasPrefix("http") == true else {
            throw XtreamError.playlistUnreadable("That playlist address doesn't look right. It should start with http:// or https://")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 90
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw XtreamError.playlistUnreadable("The playlist address didn't work. Check it and try again.")
        }
        let text = String(decoding: data, as: UTF8.self)
        guard text.contains("#EXTINF") else {
            throw XtreamError.playlistUnreadable("That address doesn't give an M3U playlist.")
        }
        return parse(text)
    }

    static func parse(_ whole: String) -> Playlist {
        // 3.152: an invisible mark some files start with (BOM) hid the first line, and with it the guide's address.
        let text = whole.hasPrefix("\u{FEFF}") ? String(whole.dropFirst()) : whole
        var categories: [ChannelCategory] = []
        var categorySeen = Set<String>()
        var channels: [Channel] = []
        var usedIDs = Set<Int>()
        var guide: String?
        var vod: [VodEntry] = []
        var info: [String: String] = [:]
        var name = ""
        var group = ""
        var pending = false
        var position = 0

        for raw in text.split(omittingEmptySubsequences: true, whereSeparator: { $0.isNewline }) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#EXTM3U") {
                let a = attributes(line)
                if let g = a["url-tvg"] ?? a["x-tvg-url"] {
                    guide = g.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) }
                }
            } else if line.hasPrefix("#EXTINF") {
                info = attributes(line)
                name = commaTitle(line)
                group = info["group-title"] ?? ""
                pending = true
            } else if line.hasPrefix("#EXTGRP:") {
                if group.isEmpty { group = String(line.dropFirst(8)).trimmingCharacters(in: .whitespaces) }
            } else if line.hasPrefix("#") {
                continue
            } else if pending {
                pending = false
                guard let url = URL(string: line) else { continue }
                guard isLive(line) else {
                    if vod.count < maxVod {
                        let title = name.isEmpty ? (info["tvg-name"] ?? "") : name
                        let logo = info["tvg-logo"].flatMap { $0.lowercased().hasPrefix("http") ? $0 : nil }
                        if !title.isEmpty { vod.append(VodEntry(name: title, group: group.isEmpty ? "Other" : group, logo: logo, url: line)) }
                    }
                    continue
                }
                position += 1
                let title = name.isEmpty ? (info["tvg-name"] ?? "Channel \(position)") : name
                let cat = group.isEmpty ? "Other" : group
                if categorySeen.insert(cat).inserted {
                    categories.append(ChannelCategory(id: cat, name: cat))
                }
                // Ids must stay the same between downloads (favourites, hidden channels, measured quality).
                let idKey = cat + "|" + title + "|" + (info["tvg-id"] ?? "")
                var id = stableID(idKey)
                // Only a repeat gets the stream path (no login) added, so first entries keep their old ids.
                if !usedIDs.insert(id).inserted {
                    let tail = line.split(separator: "?").first.map { String($0.split(separator: "/").last ?? "") } ?? ""
                    id = stableID(idKey + "|" + tail)
                    while !usedIDs.insert(id).inserted { id = id % 2_000_000_000 + 1 }
                }
                var icon: URL?
                if let logo = info["tvg-logo"], logo.lowercased().hasPrefix("http") { icon = URL(string: logo) }
                channels.append(Channel(id: id, number: info["tvg-chno"].flatMap { Int($0) } ?? position, name: title,
                                        categoryID: cat, categoryName: cat,
                                        epgID: (info["tvg-id"] ?? "").trimmingCharacters(in: .whitespaces).lowercased(),
                                        icon: icon, url: url))
            }
        }
        return Playlist(categories: categories, channels: channels, guide: guide, vod: vod)
    }

    /// key="value" pairs of an #EXTINF or #EXTM3U line (keys lowercased).
    static func attributes(_ line: String) -> [String: String] {
        var out: [String: String] = [:]
        let chars = Array(line)
        var i = 0
        var inQuote = false
        while i < chars.count {
            let c = chars[i]
            if c == "\"" { inQuote.toggle() }
            if !inQuote && c == "=" && i + 1 < chars.count && chars[i + 1] == "\"" {
                var k = i - 1
                while k >= 0 && chars[k] != " " && chars[k] != ":" && chars[k] != "," { k -= 1 }
                let key = String(chars[(k + 1)..<i]).lowercased()
                var j = i + 2
                while j < chars.count && chars[j] != "\"" { j += 1 }
                out[key] = String(chars[(i + 2)..<min(j, chars.count)])
                i = j + 1
                continue
            }
            i += 1
        }
        return out
    }

    /// The channel name: everything after the last comma that isn't inside quotes.
    static func commaTitle(_ line: String) -> String {
        var inQuote = false
        var cut: String.Index?
        for i in line.indices {
            if line[i] == "\"" { inQuote.toggle() } else if line[i] == "," && !inQuote { cut = i }
        }
        guard let cut else { return "" }
        return line[line.index(after: cut)...].trimmingCharacters(in: .whitespaces)
    }

    /// Live channels (films and episodes are kept apart for Movies & Shows, 3.35).
    static func isLive(_ address: String) -> Bool {
        let lower = address.lowercased()
        if lower.contains("/movie/") || lower.contains("/series/") { return false }
        let path = lower.split(separator: "?").first.map(String.init) ?? lower
        for ext in [".mp4", ".mkv", ".avi", ".mov", ".m4v", ".wmv"] where path.hasSuffix(ext) { return false }
        return true
    }

    /// FNV-1a, so the same channel gets the same id on every device and every download.
    static func stableID(_ s: String) -> Int {
        var h: UInt32 = 2_166_136_261
        for b in s.utf8 { h = (h ^ UInt32(b)) &* 16_777_619 }
        return Int(h % 2_000_000_000) + 1
    }

    // The guide address from the playlist's header, kept per account for the guide download.
    private static func guideKey(_ creds: XtreamCredentials) -> String { "m3uGuide." + String(stableID(creds.server)) }

    static func rememberGuide(_ guide: String?, for creds: XtreamCredentials) {
        UserDefaults.standard.set(guide, forKey: guideKey(creds))
    }

    static func rememberedGuide(for creds: XtreamCredentials) -> String? {
        UserDefaults.standard.string(forKey: guideKey(creds))
    }

    // Which channel each M3U address belongs to, so logs and stream stats can name it by number (never the address).
    private static let idsLock = NSLock()
    private static var ids: [URL: Int] = [:]

    static func note(_ url: URL, channel: Int) {
        idsLock.lock(); defer { idsLock.unlock() }
        ids[url] = channel
    }

    static func channelID(for url: URL) -> Int? {
        idsLock.lock(); defer { idsLock.unlock() }
        return ids[url]
    }

    static func isGzip(_ file: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? h.close() }
        let head = (try? h.read(upToCount: 2)) ?? Data()
        return head.count == 2 && head[head.startIndex] == 0x1f && head[head.startIndex + 1] == 0x8b
    }

    /// Unpacks a .gz file a piece at a time (guides can be hundreds of MB unpacked).
    static func gunzip(_ source: URL, to destination: URL) -> Bool {
        guard let input = try? FileHandle(forReadingFrom: source) else { return false }
        defer { try? input.close() }
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        guard let output = try? FileHandle(forWritingTo: destination) else { return false }
        defer { try? output.close() }

        // Skip the gzip header (RFC 1952): 10 bytes plus the optional extra, name, comment and header CRC.
        guard let head = try? input.read(upToCount: 64 * 1024), head.count > 10 else { return false }
        let bytes = [UInt8](head)
        let flags = bytes[3]
        var start = 10
        if flags & 4 != 0, start + 2 <= bytes.count { start += 2 + Int(bytes[start]) + Int(bytes[start + 1]) << 8 }
        if flags & 8 != 0 { while start < bytes.count && bytes[start] != 0 { start += 1 }; start += 1 }
        if flags & 16 != 0 { while start < bytes.count && bytes[start] != 0 { start += 1 }; start += 1 }
        if flags & 2 != 0 { start += 2 }
        guard start < bytes.count else { return false }

        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            return false
        }
        defer { compression_stream_destroy(stream) }
        let outSize = 256 * 1024
        let outBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: outSize)
        defer { outBuf.deallocate() }

        var chunk = Data(bytes[start...])
        var finished = false
        while !finished {
            let more = (try? input.read(upToCount: 256 * 1024)) ?? Data()
            let last = more.isEmpty
            let ok: Bool = chunk.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
                guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return true }
                stream.pointee.src_ptr = base
                stream.pointee.src_size = chunk.count
                repeat {
                    stream.pointee.dst_ptr = outBuf
                    stream.pointee.dst_size = outSize
                    let status = compression_stream_process(stream, last ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0)
                    let produced = outSize - stream.pointee.dst_size
                    if produced > 0 {
                        do { try output.write(contentsOf: Data(bytes: outBuf, count: produced)) } catch { return false }
                    }
                    if status == COMPRESSION_STATUS_END { finished = true; return true }
                    if status == COMPRESSION_STATUS_ERROR { return false }
                } while stream.pointee.src_size > 0 || stream.pointee.dst_size == 0
                return true
            }
            if !ok { return false }
            if last { break }
            chunk = more
        }
        return true
    }
}
