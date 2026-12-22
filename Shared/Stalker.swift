import Foundation
import CryptoKit

/// 3.44: Stalker portal (MAC) login on the Apple apps, the same as Android's Stalker.kt (3.21). The login is a
/// Stalker / Ministra portal address plus the box's MAC address, which the provider has on its list. Courtside
/// introduces itself as a MAG250 with that MAC, gets a session token, and reads the channels, the guide and (each
/// time a channel opens) a fresh stream link from the portal.
///
/// Kept in this one file so it's easy to take out again: the account is an `XtreamCredentials` with kind "stalker",
/// server = portal address, username = the MAC, password empty. A channel's `url` holds the portal's "cmd" for it.
///
/// Stream links: the portal hands them out one at a time (create_link) and they often only work once or for a short
/// while, but the players reopen the same address after a drop. So the players get a local address
/// (http://127.0.0.1:<port>/stalker/<channel id>.ts) and `Relay` asks the portal for a fresh link on every open and
/// redirects there.
///
/// The MAC is the account's password, and links hold a play token: never log or share either.
enum Stalker {
    static let kind = "stalker"

    /// "00:1A:79:AB:CD:EF" from any spelling (dashes, no separators, lower case), or nil when it isn't a MAC.
    static func normalMac(_ text: String) -> String? {
        let hex = text.uppercased().filter { $0.isLetter || $0.isNumber }
        guard hex.count == 12, hex.allSatisfy({ $0.isHexDigit && $0.isASCII }) else { return nil }
        var parts: [String] = []
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 2)
            parts.append(String(hex[i..<j]))
            i = j
        }
        return parts.joined(separator: ":")
    }

    /// For Settings: the first and last parts of the MAC only ("00:1A:79:••:••:EF").
    static func maskedMac(_ mac: String) -> String {
        let parts = mac.split(separator: ":").map(String.init)
        guard parts.count == 6 else { return "••" }
        return (parts.prefix(3) + ["••", "••", parts[5]]).joined(separator: ":")
    }

    private static func fail(_ text: String) -> XtreamError { .loginFailed(text) }

    // MARK: The portal's address

    /// scheme://host[:port], the path before /c (or /stalker_portal), and the API addresses to try.
    struct Portal: Sendable {
        let origin: String
        let prefix: String
        let endpoints: [String]
        var referer: String { origin + prefix + "/c/" }
    }

    static func portal(_ address: String) throws -> Portal {
        let typed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let raw = typed.contains("://") ? typed : "http://" + typed
        guard let url = URLComponents(string: raw), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty else {
            throw fail("That portal address doesn't look right. It's usually like http://example.com:8080/c/")
        }
        let origin = "\(scheme)://\(host)\(url.port.map { ":\($0)" } ?? "")"
        var path = url.path
        while path.hasSuffix("/") { path.removeLast() }
        // Typed straight to the API file (…/portal.php, …/server/load.php): only that.
        if path.hasSuffix(".php") {
            var prefix = path
            if let r = prefix.range(of: "/server/load.php", options: .backwards) { prefix = String(prefix[..<r.lowerBound]) }
            else if let r = prefix.range(of: "/portal.php", options: .backwards) { prefix = String(prefix[..<r.lowerBound]) }
            else { prefix = "" }
            return Portal(origin: origin, prefix: prefix, endpoints: [origin + path])
        }
        let prefix: String
        if let r = path.range(of: "/stalker_portal") { prefix = String(path[..<r.lowerBound]) + "/stalker_portal" }
        else if path.hasSuffix("/c") { prefix = String(path.dropLast(2)) }
        else { prefix = path }
        var list: [String] = []
        if prefix.hasSuffix("/stalker_portal") {
            list.append(origin + prefix + "/server/load.php")
        } else {
            list.append(origin + prefix + "/portal.php")
            list.append(origin + prefix + "/server/load.php")
            list.append(origin + prefix + "/stalker_portal/server/load.php")
        }
        var seen = Set<String>()
        return Portal(origin: origin, prefix: prefix, endpoints: list.filter { seen.insert($0).inserted })
    }

    // MARK: Talking to the portal

    private static let userAgent = "Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3"

    struct Session: Sendable {
        let endpoint: String
        let portal: Portal
        let token: String
        let at: Date
        let expires: String?
    }

    private struct AuthFailed: Error {}

    private static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? s
    }

    private static func hex<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 {
        digest.map { String(format: "%02X", $0) }.joined()
    }
    private static func md5(_ s: String) -> String { hex(Insecure.MD5.hash(data: Data(s.utf8))) }
    private static func sha1(_ s: String) -> String { hex(Insecure.SHA1.hash(data: Data(s.utf8))) }
    private static func sha256(_ s: String) -> String { hex(SHA256.hash(data: Data(s.utf8))) }

    private static func request(_ endpoint: String, _ portal: Portal, mac: String, token: String?, query: String,
                                timeout: TimeInterval) -> URLRequest? {
        guard let url = URL(string: "\(endpoint)?\(query)&JsHttpRequest=1-xml") else { return nil }
        var r = URLRequest(url: url)
        r.timeoutInterval = timeout
        r.httpShouldHandleCookies = false
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        r.setValue("Model: MAG250; Link: WiFi", forHTTPHeaderField: "X-User-Agent")
        r.setValue(portal.referer, forHTTPHeaderField: "Referer")
        r.setValue("*/*", forHTTPHeaderField: "Accept")
        r.setValue("mac=\(enc(mac)); stb_lang=en; timezone=\(enc(TimeZone.current.identifier))", forHTTPHeaderField: "Cookie")
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return r
    }

    /// One call; the reply's "js" part. Throws `AuthFailed` when the portal no longer accepts the token.
    private static func call(_ endpoint: String, _ portal: Portal, mac: String, token: String?, query: String,
                             timeout: TimeInterval = 30) async throws -> Any? {
        guard let r = request(endpoint, portal, mac: mac, token: token, query: query, timeout: timeout) else {
            throw fail("That portal address doesn't look right.")
        }
        let (data, response) = try await URLSession.shared.data(for: r)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 { throw AuthFailed() }
        guard code == 200 else { throw fail("The portal refused the request (error \(code)).") }
        if data.count < 4096, String(decoding: data, as: UTF8.self).range(of: "Authorization failed", options: .caseInsensitive) != nil {
            throw AuthFailed()
        }
        guard let root = (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) as? [String: Any] else {
            if String(decoding: data.prefix(4096), as: UTF8.self).range(of: "Authorization failed", options: .caseInsensitive) != nil {
                throw AuthFailed()
            }
            throw fail("The portal replied with something that isn't a Stalker portal response.")
        }
        return root["js"]
    }

    /// Signed-in sessions by account, reused for 50 minutes.
    private actor Sessions {
        var byAccount: [String: Session] = [:]
        var signingIn: [String: Task<Session, Error>] = [:]

        func session(_ c: XtreamCredentials, fresh: Bool) async throws -> Session {
            let key = c.server + "|" + c.username
            if !fresh, let s = byAccount[key], Date().timeIntervalSince(s.at) < 50 * 60 { return s }
            if let running = signingIn[key] { return try await running.value }
            let task = Task { try await Stalker.signIn(c) }
            signingIn[key] = task
            defer { signingIn[key] = nil }
            let s = try await task.value
            byAccount[key] = s
            return s
        }
    }
    private static let sessions = Sessions()

    /// Handshake, then the box's profile (which switches the token on).
    private static func signIn(_ c: XtreamCredentials) async throws -> Session {
        let mac = c.username
        let portal = try portal(c.server)
        var lastError: Error?
        for endpoint in portal.endpoints {
            let token: String?
            do {
                let js = try await call(endpoint, portal, mac: mac, token: nil, query: "type=stb&action=handshake&token=&prehash=0", timeout: 15)
                token = Flex.string((js as? [String: Any])?["token"]).flatMap { $0.isEmpty ? nil : $0 }
            } catch is AuthFailed { token = nil } catch { lastError = error; token = nil }
            guard let token else { continue }
            let sn = String(md5(mac).prefix(13))
            let device = sha256(mac)
            let metricsObject: [String: String] = ["mac": mac, "sn": sn, "type": "STB", "model": "MAG250", "uid": "", "random": ""]
            let metrics = (try? JSONSerialization.data(withJSONObject: metricsObject)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
            let ver = "ImageDescription: 0.2.18-r23-250; ImageDate: Wed Aug 29 10:49:53 EEST 2018; PORTAL version: 5.6.2; API Version: JS API version: 343; STB API version: 146; Player Engine version: 0x58c"
            let query = "type=stb&action=get_profile&hd=1&ver=\(enc(ver))"
                + "&num_banks=2&sn=\(sn)&stb_type=MAG250&client_type=STB&image_version=218&video_out=hdmi&device_id=\(device)"
                + "&device_id2=\(device)&signature=\(sha256(sn + mac))&auth_second_step=1&hw_version=1.7-BD-00"
                + "&not_valid_token=0&metrics=\(enc(metrics))&hw_version_2=\(sha1(mac).lowercased())"
                + "&timestamp=\(Int(Date().timeIntervalSince1970))&api_signature=262&prehash="
            let profile: [String: Any]?
            do {
                profile = try await call(endpoint, portal, mac: mac, token: token, query: query, timeout: 20) as? [String: Any]
            } catch is AuthFailed {
                throw fail("The portal didn't accept this MAC address. Check it with the provider.")
            }
            if Flex.string(profile?["blocked"]) == "1" { throw fail("The portal says this MAC address is blocked.") }
            // Some portals want a login and password on top of the MAC (status 2): not supported.
            if Flex.int(profile?["status"]) == 2 {
                throw fail("This portal also asks for a username and password, which Courtside can't send yet.")
            }
            return Session(endpoint: endpoint, portal: portal, token: token, at: Date(),
                           expires: Flex.string(profile?["expire_billing_date"]))
        }
        if let e = lastError as? XtreamError { throw e }
        throw fail(lastError != nil ? "Couldn't reach the portal. Check the address and try again."
                   : "That address doesn't answer like a Stalker portal. It's usually the one in the box's settings, like http://example.com:8080/c/")
    }

    /// A call with the account's session, signing in again once if the portal dropped the token.
    private static func withSession<T>(_ c: XtreamCredentials, _ body: (Session) async throws -> T) async throws -> T {
        do {
            return try await body(try await sessions.session(c, fresh: false))
        } catch is AuthFailed {
            do { return try await body(try await sessions.session(c, fresh: true)) } catch is AuthFailed {
                throw fail("The portal stopped accepting this MAC address. Check it with the provider.")
            }
        }
    }

    private static func get(_ c: XtreamCredentials, _ query: String, timeout: TimeInterval = 30) async throws -> Any? {
        try await withSession(c) { s in try await call(s.endpoint, s.portal, mac: c.username, token: s.token, query: query, timeout: timeout) }
    }

    // MARK: Account

    static func login(_ c: XtreamCredentials) async throws -> AccountInfo {
        guard normalMac(c.username) != nil else {
            throw fail("That MAC address doesn't look right. It's 12 letters and numbers, like 00:1A:79:AB:CD:EF.")
        }
        let s = try await sessions.session(c, fresh: true)
        ConnLog.add("Stalker portal: signed in")
        let info = (try? await get(c, "type=account_info&action=get_main_info")) as? [String: Any]
        let expires = [s.expires, Flex.string(info?["end_date"]), Flex.string(info?["phone"])]
            .compactMap { $0 }.lazy.compactMap(date).first
        return AccountInfo(status: "Active", expires: expires, maxConnections: nil, activeConnections: nil)
    }

    private static func date(_ text: String) -> Date? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !t.hasPrefix("0000") else { return nil }
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd", "MMMM d, yyyy, h:mm a", "MMMM d, yyyy"] {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = format
            f.isLenient = false
            if let d = f.date(from: t) { return d }
        }
        return nil
    }

    // MARK: Channels

    static func live(_ c: XtreamCredentials) async throws -> (categories: [ChannelCategory], channels: [Channel]) {
        let genres = (try await get(c, "type=itv&action=get_genres") as? [[String: Any]]) ?? []
        let categories: [ChannelCategory] = genres.compactMap { o in
            guard let id = Flex.string(o["id"]), id != "*" else { return nil }
            let title = (o["title"] as? String) ?? ""
            return ChannelCategory(id: id, name: title.isEmpty ? "Other" : title)
        }
        let names = Dictionary(categories.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        ConnLog.add("Downloading channels")
        // All at once; some portals turn get_all_channels off: then page through the list (14 or so a page).
        var channels = (try? await allChannels(c, names: names)) ?? []
        if channels.isEmpty { channels = try await pages(c, names: names) }
        ConnLog.add("Finished channels (\(channels.count))")
        if channels.isEmpty { throw fail("The portal signed in but didn't list any channels.") }
        return (categories, channels)
    }

    private static func allChannels(_ c: XtreamCredentials, names: [String: String]) async throws -> [Channel] {
        let js = try await withSession(c) { s in
            try await call(s.endpoint, s.portal, mac: c.username, token: s.token, query: "type=itv&action=get_all_channels", timeout: 120)
        }
        let origin = (try? portal(c.server))?.origin ?? ""
        return channelList((js as? [String: Any])?["data"], names: names, origin: origin)
    }

    private static func pages(_ c: XtreamCredentials, names: [String: String]) async throws -> [Channel] {
        let origin = (try? portal(c.server))?.origin ?? ""
        var out: [Channel] = []
        var seen = Set<Int>()
        var page = 1
        while page <= 500 {
            guard let js = try await get(c, "type=itv&action=get_ordered_list&genre=*&force_ch_link_check=&fav=0&sortby=number&hd=0&p=\(page)") as? [String: Any],
                  let data = js["data"] as? [Any], !data.isEmpty else { break }
            for ch in channelList(data, names: names, origin: origin) where seen.insert(ch.id).inserted { out.append(ch) }
            let total = Flex.int(js["total_items"]) ?? 0
            if total > 0 && total <= out.count { break }
            page += 1
        }
        return out
    }

    private static func channelList(_ data: Any?, names: [String: String], origin: String) -> [Channel] {
        guard let list = data as? [Any] else { return [] }
        return list.compactMap { item -> Channel? in
            guard let o = item as? [String: Any], let id = Flex.int(o["id"]) else { return nil }
            let name = (Flex.string(o["name"]) ?? "").trimmingCharacters(in: .whitespaces)
            let cmd = Flex.string(o["cmd"]) ?? ""
            guard !name.isEmpty, !cmd.isEmpty else { return nil }
            let genre = Flex.string(o["tv_genre_id"]) ?? ""
            var icon: URL?
            if let logo = o["logo"] as? String {
                if logo.lowercased().hasPrefix("http") { icon = URL(string: logo) }
                else if logo.hasPrefix("/") { icon = URL(string: origin + logo) }
            }
            // The guide is the portal's own, by channel id ("s" + id keeps it apart from XMLTV ids).
            return Channel(id: id, number: Flex.int(o["number"]), name: name, categoryID: genre,
                           categoryName: names[genre] ?? "", epgID: "s\(id)", icon: icon, url: URL(string: "stalker:" + enc(cmd)))
        }
    }

    /// The portal's "cmd" kept in a channel's `url` (as stalker:<escaped cmd>).
    private static func command(_ channel: Channel) -> String? {
        guard let u = channel.url?.absoluteString, u.hasPrefix("stalker:") else { return nil }
        return String(u.dropFirst(8)).removingPercentEncoding
    }

    // MARK: Guide

    /// The portal's own guide for the next hours (get_epg_info).
    static func guide(_ c: XtreamCredentials, wanted: Set<String>, from: Date, to: Date) async throws -> [String: [Programme]] {
        let hours = min(72, max(2, Int(to.timeIntervalSinceNow / 3600) + 1))
        let js = try await withSession(c) { s in
            try await call(s.endpoint, s.portal, mac: c.username, token: s.token, query: "type=itv&action=get_epg_info&period=\(hours)", timeout: 300)
        }
        var map = js as? [String: Any] ?? [:]
        if let inner = map["data"] as? [String: Any] { map = inner }
        var out: [String: [Programme]] = [:]
        for (id, value) in map {
            let key = "s" + id
            guard wanted.contains(key), let list = value as? [[String: Any]] else { continue }
            var programmes: [Programme] = []
            for p in list {
                guard let start = Flex.double(p["start_timestamp"]), let stop = Flex.double(p["stop_timestamp"]),
                      start > 0, stop > start else { continue }
                let s = Date(timeIntervalSince1970: start), e = Date(timeIntervalSince1970: stop)
                guard s < to, e > from else { continue }
                programmes.append(Programme(title: ((p["name"] as? String) ?? "").trimmingCharacters(in: .whitespaces), start: s, end: e))
            }
            if !programmes.isEmpty { out[key] = programmes.sorted { $0.start < $1.start } }
        }
        return out
    }

    // MARK: Stream links

    /// A channel's address for the players: the local relay, which fetches a fresh link from the portal each time.
    /// `hls`: the iPhone's own player wants HLS, so the relay hands it the portal's link as .m3u8 where it can.
    static func streamURL(_ c: XtreamCredentials, channel: Channel, hls: Bool) -> URL? {
        guard let cmd = command(channel), let port = Relay.shared.port() else { return nil }
        Relay.shared.remember(c, id: channel.id, cmd: cmd)
        return URL(string: "http://127.0.0.1:\(port)/stalker/\(channel.id).\(hls ? "m3u8" : "ts")")
    }

    /// A fresh stream link (contains a play token: never log it). For Chromecast, which can't reach the relay.
    static func link(_ c: XtreamCredentials, channel: Channel, hls: Bool) async -> URL? {
        guard let cmd = command(channel) else { return nil }
        return await link(c, cmd: cmd, hls: hls).flatMap(URL.init(string:))
    }

    fileprivate static func link(_ c: XtreamCredentials, cmd: String, hls: Bool = false) async -> String? {
        let made = (try? await get(c, "type=itv&action=create_link&cmd=\(enc(cmd))&series=&forced_storage=undefined&disable_ad=0&download=0", timeout: 15)
                    as? [String: Any]).flatMap { Flex.string($0["cmd"]) }
        let chosen = (made?.isEmpty == false ? made : nil) ?? (cmd.contains("localhost") ? nil : cmd)
        guard let address = chosen.flatMap(plain) else { return nil }
        return hls ? asHLS(address) : address
    }

    /// "ffmpeg http://…" → "http://…".
    private static func plain(_ cmd: String) -> String? {
        cmd.trimmingCharacters(in: .whitespaces).split(whereSeparator: \.isWhitespace).map(String.init)
            .last { $0.hasPrefix("http://") || $0.hasPrefix("https://") }
    }

    /// The HLS copy of a TS link where the portal names the type (…/123.ts or extension=ts), else the link as it is.
    private static func asHLS(_ address: String) -> String {
        guard var comps = URLComponents(string: address) else { return address }
        if comps.path.lowercased().hasSuffix(".ts") {
            comps.path = String(comps.path.dropLast(3)) + ".m3u8"
        } else if let items = comps.queryItems, items.contains(where: { $0.name == "extension" && $0.value == "ts" }) {
            comps.queryItems = items.map { $0.name == "extension" ? URLQueryItem(name: "extension", value: "m3u8") : $0 }
        } else {
            return address
        }
        return comps.url?.absoluteString ?? address
    }

    /// The local relay the players open: each request gets a fresh link from the portal and a redirect to it.
    final class Relay: @unchecked Sendable {
        static let shared = Relay()
        private let lock = NSLock()
        private var listening: Int32 = -1
        private var boundPort: UInt16 = 0
        private var commands: [Int: String] = [:]
        private var account: XtreamCredentials?

        func remember(_ c: XtreamCredentials, id: Int, cmd: String) {
            lock.lock(); defer { lock.unlock() }
            account = c
            commands[id] = cmd
        }

        private func lookup(_ id: Int) -> (XtreamCredentials, String)? {
            lock.lock(); defer { lock.unlock() }
            guard let a = account, let cmd = commands[id] else { return nil }
            return (a, cmd)
        }

        /// The relay's port, opening it the first time (and again if the system closed it, as iOS can in the background).
        func port() -> UInt16? {
            lock.lock(); defer { lock.unlock() }
            if listening >= 0 { return boundPort }
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            guard fd >= 0 else { return nil }
            var yes: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
            var addr = sockaddr_in()
            addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = 0
            addr.sin_addr.s_addr = inet_addr("127.0.0.1")
            let bound = withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
            }
            guard bound == 0, listen(fd, 16) == 0 else { close(fd); return nil }
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            _ = withUnsafeMutablePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
            }
            listening = fd
            boundPort = UInt16(bigEndian: addr.sin_port)
            let thread = Thread { [weak self] in self?.accept(fd) }
            thread.name = "stalker-relay"
            thread.start()
            return boundPort
        }

        private func accept(_ fd: Int32) {
            while true {
                let client = Darwin.accept(fd, nil, nil)
                if client < 0 {
                    if errno == EINTR || errno == ECONNABORTED { continue }
                    // 3.67: transient FD exhaustion shouldn't permanently kill the relay port.
                    if errno == EMFILE || errno == ENFILE { usleep(100_000); continue }
                    lock.lock()
                    if listening == fd { listening = -1; boundPort = 0 }
                    lock.unlock()
                    close(fd)
                    return
                }
                var yes: Int32 = 1
                setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
                var tv = timeval(tv_sec: 20, tv_usec: 0)
                setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
                setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
                // 3.67: handle blocking BSD socket recv/send on a GCD thread so Swift's cooperative pool never starves.
                DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                    self?.answerBlocking(client)
                    close(client)
                }
            }
        }

        /// Reads the request line ("GET /stalker/123.ts HTTP/1.1") and redirects to a fresh link.
        private func answerBlocking(_ client: Int32) {
            var head = [UInt8]()
            var buffer = [UInt8](repeating: 0, count: 2048)
            while head.count < 16_384 {
                let n = recv(client, &buffer, buffer.count, 0)
                if n <= 0 { break }
                head.append(contentsOf: buffer[0..<n])
                if String(decoding: head, as: UTF8.self).contains("\r\n\r\n") { break }
            }
            let first = String(decoding: head, as: UTF8.self).components(separatedBy: "\r\n").first ?? ""
            let target = first.split(separator: " ").dropFirst().first.map(String.init) ?? ""
            var name = target.components(separatedBy: "/stalker/").last ?? ""
            let hls = name.hasSuffix(".m3u8")
            if let dot = name.firstIndex(of: ".") { name = String(name[..<dot]) }
            let id = Int(name)
            var link: String?
            if let id, let found = lookup(id) {
                let (c, cmd) = found
                let sem = DispatchSemaphore(value: 0)
                let box = LinkBox()
                Task.detached {
                    box.value = await Stalker.link(c, cmd: cmd, hls: hls)
                    sem.signal()
                }
                _ = sem.wait(timeout: .now() + 18)
                link = box.value
            }
            let reply: String
            if let link {
                reply = "HTTP/1.1 302 Found\r\nLocation: \(link)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            } else {
                ConnLog.add("Stalker portal: no stream link for \(id.map(String.init) ?? "?")")
                reply = "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            }
            let bytes = Array(reply.utf8)
            var sent = 0
            while sent < bytes.count {
                let n = bytes.withUnsafeBytes { send(client, $0.baseAddress!.advanced(by: sent), bytes.count - sent, 0) }
                if n <= 0 { break }
                sent += n
            }
        }

        /// 3.152: locked, because a portal answering just as the 18 s run out writes while the relay reads.
        private final class LinkBox: @unchecked Sendable {
            private let lock = NSLock()
            private var stored: String?
            var value: String? {
                get { lock.lock(); defer { lock.unlock() }; return stored }
                set { lock.lock(); defer { lock.unlock() }; stored = newValue }
            }
        }
    }
}
