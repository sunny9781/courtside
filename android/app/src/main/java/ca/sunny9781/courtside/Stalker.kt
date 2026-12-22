package ca.sunny9781.courtside

import android.util.JsonReader
import android.util.JsonToken
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedInputStream
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URL
import java.net.URLEncoder
import java.security.MessageDigest
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.ConcurrentHashMap

/**
 * 3.21: MAC portal login (Stalker / Ministra middleware, the portals MAG-style IPTV boxes sign in to). Instead of a
 * username and password the login is the portal address plus the box's MAC address, which the provider has on its
 * list. Courtside introduces itself as a MAG250 with that MAC, gets a session token, and reads the channels, the
 * guide and (each time a channel opens) a fresh stream link from the portal.
 *
 * Kept in this one file so it's easy to take out again: the account is a [Credentials] with kind "stalker",
 * server = portal address, username = the MAC, password empty. A channel's `url` holds the portal's "cmd" for it.
 *
 * Stream links: the portal hands them out one at a time (create_link) and they often only work once or for a short
 * while, but the players reopen the same address after a drop. So the players get a local address
 * (http://127.0.0.1:<port>/stalker/<channel id>.ts) and [Relay] asks the portal for a fresh link on every open and
 * redirects there.
 *
 * The MAC is the account's password, and links hold a play token: never log or share either.
 */
object Stalker {
    const val KIND = "stalker"

    /** "00:1A:79:AB:CD:EF" from any spelling (dashes, no separators, lower case), or null when it isn't a MAC. */
    fun normalMac(text: String): String? {
        val hex = text.trim().filter { it.isLetterOrDigit() }.uppercase()
        if (hex.length != 12 || !hex.all { it in '0'..'9' || it in 'A'..'F' }) return null
        return hex.chunked(2).joinToString(":")
    }

    /** For Settings: the first and last parts of the MAC only ("00:1A:79:••:••:EF"). */
    fun maskedMac(mac: String): String {
        val parts = mac.split(":")
        return if (parts.size != 6) "••" else (parts.take(3) + listOf("••", "••") + parts.last()).joinToString(":")
    }

    // MARK: The portal's address

    /** scheme://host[:port] and the path before /c (or /stalker_portal) from what was typed. */
    private class Portal(val origin: String, val prefix: String, val endpoints: List<String>) {
        val referer: String get() = "$origin$prefix/c/"
    }

    private fun portal(address: String): Portal {
        val raw = address.trim().let { if (it.contains("://")) it else "http://$it" }
        val url = runCatching { URL(raw) }.getOrNull()?.takeIf { (it.protocol == "http" || it.protocol == "https") && it.host.isNotEmpty() }
            ?: throw XtreamException("That portal address doesn't look right. It's usually like http://example.com:8080/c/")
        val origin = "${url.protocol}://${url.host}${if (url.port > 0) ":${url.port}" else ""}"
        val path = url.path.trimEnd('/')
        // Typed straight to the API file (…/portal.php, …/server/load.php): only that.
        if (path.endsWith(".php")) {
            val prefix = path.substringBeforeLast("/server/load.php").substringBeforeLast("/portal.php").let { if (it == path) "" else it }
            return Portal(origin, prefix, listOf(origin + path))
        }
        val prefix = when {
            path.contains("/stalker_portal") -> path.substringBefore("/stalker_portal") + "/stalker_portal"
            path.endsWith("/c") -> path.removeSuffix("/c")
            else -> path
        }
        val list = mutableListOf<String>()
        if (prefix.endsWith("/stalker_portal")) list.add("$origin$prefix/server/load.php")
        else {
            list.add("$origin$prefix/portal.php")
            list.add("$origin$prefix/server/load.php")
            list.add("$origin$prefix/stalker_portal/server/load.php")
        }
        return Portal(origin, prefix, list.distinct())
    }

    // MARK: Talking to the portal

    private const val UA = "Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3"

    private class Session(val endpoint: String, val portal: Portal, val token: String, val at: Long, val profile: JSONObject?)

    private val sessions = ConcurrentHashMap<String, Session>()
    private val lock = Mutex()

    private fun key(c: Credentials) = c.server + "|" + c.username
    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")

    private class AuthFailed : Exception()

    private fun hash(alg: String, s: String) = MessageDigest.getInstance(alg).digest(s.toByteArray())
        .joinToString("") { "%02X".format(it) }

    private fun open(endpoint: String, portal: Portal, mac: String, token: String?, query: String, readMs: Int): HttpURLConnection {
        val conn = (URL("$endpoint?$query").openConnection() as HttpURLConnection).apply {
            connectTimeout = 15_000
            readTimeout = readMs
            instanceFollowRedirects = true
            setRequestProperty("User-Agent", UA)
            setRequestProperty("X-User-Agent", "Model: MAG250; Link: WiFi")
            setRequestProperty("Referer", portal.referer)
            setRequestProperty("Accept", "*/*")
            setRequestProperty("Cookie", "mac=${enc(mac)}; stb_lang=en; timezone=${enc(TimeZone.getDefault().id)}")
            if (token != null) setRequestProperty("Authorization", "Bearer $token")
        }
        return conn
    }

    /** One call; the reply's "js" part. Throws [AuthFailed] when the portal no longer accepts the token. */
    private suspend fun call(endpoint: String, portal: Portal, mac: String, token: String?, query: String, readMs: Int = 30_000): Any? =
        withContext(Dispatchers.IO) {
            val conn = open(endpoint, portal, mac, token, "$query&JsHttpRequest=1-xml", readMs)
            try {
                val code = conn.responseCode
                if (code == 401 || code == 403) throw AuthFailed()
                if (code != 200) throw XtreamException("The portal refused the request (error $code).")
                val text = conn.inputStream.bufferedReader().use { it.readText() }
                if (text.contains("Authorization failed", ignoreCase = true)) throw AuthFailed()
                val root = runCatching { JSONObject(text) }.getOrNull()
                    ?: throw XtreamException("The portal replied with something that isn't a Stalker portal response.")
                root.opt("js")
            } finally { conn.disconnect() }
        }

    /** A signed-in session for this account: handshake, then the box's profile (which switches the token on). */
    private suspend fun session(c: Credentials, fresh: Boolean = false): Session = lock.withLock {
        val k = key(c)
        sessions[k]?.takeIf { !fresh && System.currentTimeMillis() - it.at < 50 * 60_000 }?.let { return@withLock it }
        val mac = c.username
        val portal = portal(c.server)
        var lastError: Exception? = null
        for (endpoint in portal.endpoints) {
            val token = try {
                val js = call(endpoint, portal, mac, null, "type=stb&action=handshake&token=&prehash=0", 15_000)
                (js as? JSONObject)?.optString("token")?.takeIf { it.isNotEmpty() }
            } catch (e: AuthFailed) { null } catch (e: Exception) { lastError = e; null } ?: continue
            val sn = hash("MD5", mac).take(13)
            val device = hash("SHA-256", mac)
            val metrics = JSONObject().put("mac", mac).put("sn", sn).put("type", "STB").put("model", "MAG250")
                .put("uid", "").put("random", "").toString()
            val profile = try {
                call(endpoint, portal, mac, token, "type=stb&action=get_profile&hd=1&ver=${enc("ImageDescription: 0.2.18-r23-250; ImageDate: Wed Aug 29 10:49:53 EEST 2018; PORTAL version: 5.6.2; API Version: JS API version: 343; STB API version: 146; Player Engine version: 0x58c")}" +
                    "&num_banks=2&sn=$sn&stb_type=MAG250&client_type=STB&image_version=218&video_out=hdmi&device_id=$device" +
                    "&device_id2=$device&signature=${hash("SHA-256", sn + mac)}&auth_second_step=1&hw_version=1.7-BD-00" +
                    "&not_valid_token=0&metrics=${enc(metrics)}&hw_version_2=${hash("SHA-1", mac).lowercase()}" +
                    "&timestamp=${System.currentTimeMillis() / 1000}&api_signature=262&prehash=", 20_000) as? JSONObject
            } catch (e: AuthFailed) {
                throw XtreamException("The portal didn't accept this MAC address. Check it with the provider.")
            }
            if (profile?.optString("blocked") == "1") throw XtreamException("The portal says this MAC address is blocked.")
            // Some portals want a login and password on top of the MAC (status 2): not supported.
            if (profile?.optInt("status", 0) == 2) throw XtreamException("This portal also asks for a username and password, which ${BuildConfig.APP_NAME} can't send yet.")
            return@withLock Session(endpoint, portal, token, System.currentTimeMillis(), profile).also { sessions[k] = it }
        }
        throw (lastError as? XtreamException) ?: XtreamException(
            if (lastError != null) "Couldn't reach the portal. Check the address and try again."
            else "That address doesn't answer like a Stalker portal. It's usually the one in the box's settings, like http://example.com:8080/c/")
    }

    /** A call with the account's session, signing in again once if the portal dropped the token. */
    private suspend fun <T> withSession(c: Credentials, block: suspend (Session) -> T): T = try {
        block(session(c))
    } catch (e: AuthFailed) {
        try { block(session(c, fresh = true)) } catch (e: AuthFailed) {
            throw XtreamException("The portal stopped accepting this MAC address. Check it with the provider.")
        }
    }

    private suspend fun get(c: Credentials, query: String, readMs: Int = 30_000): Any? =
        withSession(c) { s -> call(s.endpoint, s.portal, c.username, s.token, query, readMs) }

    // MARK: Account

    suspend fun login(c: Credentials): AccountInfo {
        val s = session(c, fresh = true)
        ConnLog.add("Stalker portal: signed in")
        val info = runCatching { get(c, "type=account_info&action=get_main_info") as? JSONObject }.getOrNull()
        val expires = listOfNotNull(s.profile?.optString("expire_billing_date"), info?.optString("end_date"), info?.optString("phone"))
            .firstNotNullOfOrNull { date(it) }
        return AccountInfo("Active", expires, null, null)
    }

    private fun date(text: String): Long? {
        val t = text.trim().ifEmpty { return null }
        if (t.startsWith("0000")) return null
        for (f in listOf("yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd", "MMMM d, yyyy, h:mm a", "MMMM d, yyyy")) {
            val d = runCatching { SimpleDateFormat(f, Locale.US).apply { isLenient = false }.parse(t) }.getOrNull()
            if (d != null) return d.time / 1000
        }
        return null
    }

    // MARK: Channels

    suspend fun live(c: Credentials): Pair<List<ChannelCategory>, List<Channel>> {
        val genres = (get(c, "type=itv&action=get_genres") as? JSONArray) ?: JSONArray()
        val categories = (0 until genres.length()).mapNotNull { i ->
            val o = genres.optJSONObject(i) ?: return@mapNotNull null
            val id = o.flexString("id")?.takeIf { it != "*" } ?: return@mapNotNull null
            ChannelCategory(id, o.optString("title").ifEmpty { "Other" })
        }
        val names = categories.associate { it.id to it.name }
        ConnLog.add("Downloading channels")
        val s = session(c)
        var channels = withSession(c) { allChannels(it, c.username, names) }
        // Some portals turn get_all_channels off: then page through the list (14 or so a page).
        if (channels.isEmpty()) channels = pages(c, names)
        ConnLog.add("Finished channels (${channels.size})")
        if (channels.isEmpty()) throw XtreamException("The portal signed in but didn't list any channels.")
        val origin = s.portal.origin
        return categories to channels.map { ch -> ch.icon?.let { if (it.startsWith("/")) ch.copy(icon = origin + it) else ch } ?: ch }
    }

    /** Peeks the start of a portal stream so an HTTP 200 "Authorization failed" body triggers re-auth (3.66). */
    private fun checkAuthStream(raw: java.io.InputStream): BufferedInputStream {
        val stream = BufferedInputStream(raw, 8192)
        stream.mark(128)
        val buf = ByteArray(128)
        val n = stream.read(buf)
        stream.reset()
        if (n > 0 && String(buf, 0, n).contains("Authorization failed", ignoreCase = true)) throw AuthFailed()
        return stream
    }

    private suspend fun allChannels(s: Session, mac: String, names: Map<String, String>): List<Channel> = withContext(Dispatchers.IO) {
        val conn = open(s.endpoint, s.portal, mac, s.token, "type=itv&action=get_all_channels&JsHttpRequest=1-xml", 120_000)
        try {
            if (conn.responseCode == 401 || conn.responseCode == 403) throw AuthFailed()
            if (conn.responseCode != 200) return@withContext emptyList()
            val stream = checkAuthStream(conn.inputStream)
            val out = ArrayList<Channel>()
            runCatching {
                JsonReader(stream.bufferedReader()).use { r -> into(r, "js") { into(r, "data") { channelArray(r, names, out) } } }
            }
            out
        } finally { conn.disconnect() }
    }

    private suspend fun pages(c: Credentials, names: Map<String, String>): List<Channel> {
        val out = ArrayList<Channel>()
        var page = 1
        while (page <= 500) {
            val js = get(c, "type=itv&action=get_ordered_list&genre=*&force_ch_link_check=&fav=0&sortby=number&hd=0&p=$page") as? JSONObject ?: break
            val data = js.optJSONArray("data") ?: break
            if (data.length() == 0) break
            JsonReader(data.toString().reader()).use { channelArray(it, names, out) }
            val total = js.optInt("total_items", 0)
            if (total in 1..out.size) break
            page++
        }
        return out.distinctBy { it.id }
    }

    /** Walks into `name` of the object the reader is at, runs [inside] there, and skips the rest. */
    private inline fun into(r: JsonReader, name: String, inside: () -> Unit) {
        if (r.peek() != JsonToken.BEGIN_OBJECT) { r.skipValue(); return }
        r.beginObject()
        while (r.hasNext()) if (r.nextName() == name) inside() else r.skipValue()
        r.endObject()
    }

    private fun JsonReader.text(): String? = when (peek()) {
        JsonToken.STRING, JsonToken.NUMBER -> nextString()
        JsonToken.BOOLEAN -> nextBoolean().toString()
        JsonToken.NULL -> { nextNull(); null }
        else -> { skipValue(); null }
    }

    private fun channelArray(r: JsonReader, names: Map<String, String>, out: MutableList<Channel>) {
        if (r.peek() != JsonToken.BEGIN_ARRAY) { r.skipValue(); return }
        r.beginArray()
        while (r.hasNext()) {
            if (r.peek() != JsonToken.BEGIN_OBJECT) { r.skipValue(); continue }
            var id: Int? = null; var num: Int? = null; var name = ""; var genre = ""; var logo: String? = null; var cmd = ""
            r.beginObject()
            while (r.hasNext()) when (r.nextName()) {
                "id" -> id = r.text()?.let { it.toIntOrNull() ?: it.toDoubleOrNull()?.toInt() }
                "number" -> num = r.text()?.toIntOrNull()
                "name" -> name = r.text()?.trim() ?: ""
                "tv_genre_id" -> genre = r.text() ?: ""
                "logo" -> logo = r.text()?.takeIf { it.startsWith("http") || it.startsWith("/") }
                "cmd" -> cmd = r.text() ?: ""
                else -> r.skipValue()
            }
            r.endObject()
            // The guide is the portal's own, by channel id ("s" + id keeps it apart from XMLTV ids).
            if (id != null && name.isNotEmpty() && cmd.isNotEmpty())
                out.add(Channel(id, num, name, genre, names[genre] ?: "", "s$id", logo, cmd))
        }
        r.endArray()
    }

    // MARK: Guide

    /** The portal's own guide for the next hours (get_epg_info), read as it downloads. */
    suspend fun guide(c: Credentials, wanted: Set<String>, from: Long, to: Long): Map<String, List<Programme>> {
        val hours = ((to - System.currentTimeMillis()) / 3_600_000L + 1).coerceIn(2, 72)
        ConnLog.add("Downloading the guide")
        val result = withSession(c) { s ->
            withContext(Dispatchers.IO) {
                val conn = open(s.endpoint, s.portal, c.username, s.token, "type=itv&action=get_epg_info&period=$hours&JsHttpRequest=1-xml", 300_000)
                try {
                    if (conn.responseCode == 401 || conn.responseCode == 403) throw AuthFailed()
                    if (conn.responseCode != 200) throw XtreamException("The portal's guide couldn't be read.")
                    val stream = checkAuthStream(conn.inputStream)
                    val out = HashMap<String, MutableList<Programme>>()
                    try {
                        JsonReader(stream.bufferedReader()).use { r -> into(r, "js") { epg(r, wanted, from, to, out) } }
                    } catch (e: Exception) {
                        if (e is AuthFailed) throw e
                        throw XtreamException("The portal's guide couldn't be read.")
                    }
                    out
                } finally { conn.disconnect() }
            }
        }
        ConnLog.add("Finished the guide")
        return result.mapValues { (_, v) -> v.sortedBy { it.start } }
    }

    /** js is either { "data": { id: [programmes] } } or the map itself. */
    private fun epg(r: JsonReader, wanted: Set<String>, from: Long, to: Long, out: MutableMap<String, MutableList<Programme>>) {
        if (r.peek() != JsonToken.BEGIN_OBJECT) { r.skipValue(); return }
        r.beginObject()
        while (r.hasNext()) {
            val name = r.nextName()
            if (name == "data") { epg(r, wanted, from, to, out); continue }
            val key = "s$name"
            if (key !in wanted || r.peek() != JsonToken.BEGIN_ARRAY) { r.skipValue(); continue }
            r.beginArray()
            while (r.hasNext()) {
                if (r.peek() != JsonToken.BEGIN_OBJECT) { r.skipValue(); continue }
                var title = ""; var start = 0L; var stop = 0L
                r.beginObject()
                while (r.hasNext()) when (r.nextName()) {
                    "name" -> title = r.text()?.trim() ?: ""
                    "start_timestamp" -> start = (r.text()?.toLongOrNull() ?: 0L) * 1000
                    "stop_timestamp" -> stop = (r.text()?.toLongOrNull() ?: 0L) * 1000
                    else -> r.skipValue()
                }
                r.endObject()
                if (start > 0 && stop > start && start < to && stop > from) out.getOrPut(key) { mutableListOf() }.add(Programme(title, start, stop))
            }
            r.endArray()
        }
        r.endObject()
    }

    // MARK: Stream links

    /** The portal's "cmd" for each channel opened, by channel id, and the account it belongs to. */
    private val commands = ConcurrentHashMap<Int, String>()
    @Volatile private var account: Credentials? = null

    /** A channel's address for the players: the local relay, which fetches a fresh link from the portal each time. */
    fun streamUrl(c: Credentials, channel: Channel): String {
        val cmd = channel.url ?: return ""
        account = c
        commands[channel.id] = cmd
        val port = Relay.port() ?: return ""
        return "http://127.0.0.1:$port/stalker/${channel.id}.ts"
    }

    /** A fresh stream link (contains a play token: never log it). For Chromecast, which can't reach the relay. */
    suspend fun link(c: Credentials, channel: Channel): String? = channel.url?.let { link(c, it) }

    private suspend fun link(c: Credentials, cmd: String): String? {
        val made = runCatching {
            (get(c, "type=itv&action=create_link&cmd=${enc(cmd)}&series=&forced_storage=undefined&disable_ad=0&download=0", 15_000)
                as? JSONObject)?.optString("cmd")
        }.getOrNull()
        return (made?.takeIf { it.isNotBlank() } ?: cmd.takeUnless { it.contains("localhost") })?.let(::plain)
    }

    /** "ffmpeg http://…" → "http://…". */
    private fun plain(cmd: String): String? = cmd.trim().split(Regex("\\s+")).lastOrNull { it.startsWith("http://") || it.startsWith("https://") }

    /** The local relay the players open: each request gets a fresh link from the portal and a redirect to it. */
    private object Relay {
        @Volatile private var socket: ServerSocket? = null

        @Synchronized fun port(): Int? {
            socket?.takeIf { !it.isClosed }?.let { return it.localPort }
            val s = runCatching { ServerSocket(0, 16, InetAddress.getByName("127.0.0.1")) }.getOrNull() ?: return null
            socket = s
            Thread({ accept(s) }, "stalker-relay").apply { isDaemon = true }.start()
            return s.localPort
        }

        private fun accept(s: ServerSocket) {
            var failures = 0
            while (!s.isClosed) {
                val client = runCatching { s.accept() }.getOrNull()
                if (client == null) {
                    if (++failures > 10) break
                    runCatching { Thread.sleep(200) }
                    continue
                }
                failures = 0
                Thread({ runCatching { answer(client) }; runCatching { client.close() } }, "stalker-link").apply { isDaemon = true }.start()
            }
            // 3.152: gave up: closed, so the next channel opens a new relay (it stayed "open" with nobody answering).
            runCatching { s.close() }
        }

        private fun answer(client: Socket) {
            client.soTimeout = 20_000
            val input = BufferedInputStream(client.getInputStream())
            val first = line(input) ?: return
            while (true) { val l = line(input) ?: break; if (l.isEmpty()) break }
            val id = first.split(' ').getOrNull(1)?.substringAfter("/stalker/")?.substringBefore('.')?.toIntOrNull()
            val cmd = id?.let { commands[it] }
            val c = account
            val url = if (cmd != null && c != null) runBlocking { withTimeoutOrNull(18_000) { link(c, cmd) } } else null
            val out = client.getOutputStream()
            if (url == null) {
                ConnLog.add("Stalker portal: no stream link for ${id ?: "?"}")
                out.write("HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray())
            } else {
                out.write("HTTP/1.1 302 Found\r\nLocation: $url\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray())
            }
            out.flush()
        }

        private fun line(input: BufferedInputStream): String? {
            val sb = StringBuilder()
            while (true) {
                val b = input.read()
                if (b < 0) return if (sb.isEmpty()) null else sb.toString()
                if (b == '\n'.code) return sb.toString().trimEnd('\r')
                if (sb.length > 8192) return null
                sb.append(b.toChar())
            }
        }
    }
}
