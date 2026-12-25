package ca.sunny9781.courtside

import android.util.Xml
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import org.xmlpull.v1.XmlPullParser
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone
import java.util.zip.GZIPInputStream

class XtreamException(message: String) : Exception(message)

/**
 * Talks to the provider (Xtream Codes): live TV, and since 3.1 its movies and series (Vod.kt). Stream addresses
 * contain the login, so never log them.
 */
class XtreamClient(private val creds: Credentials) {

    private val base: String
        get() {
            var s = creds.server.trim()
            val lower = s.lowercase()
            if (!lower.startsWith("http://") && !lower.startsWith("https://")) s = "http://$s"
            return s.trimEnd('/')
        }

    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")

    private fun apiUrl(action: String?): String {
        val sb = StringBuilder("$base/player_api.php?username=${enc(creds.username)}&password=${enc(creds.password)}")
        if (action != null) sb.append("&action=").append(action)
        return sb.toString()
    }

    private suspend fun get(url: String, timeoutMs: Int = 45_000, label: String? = null): String = withContext(Dispatchers.IO) {
        label?.let { ConnLog.add("Downloading $it") }
        val conn = (URL(url).openConnection() as HttpURLConnection).apply {
            connectTimeout = 20_000
            readTimeout = timeoutMs
            setRequestProperty("User-Agent", BuildConfig.APP_NAME)
        }
        try {
            if (conn.responseCode != 200) {
                throw XtreamException("The server refused the request. Check the address, username and password.")
            }
            conn.inputStream.bufferedReader().use { it.readText() }.also { label?.let { l -> ConnLog.add("Finished $l") } }
        } finally {
            conn.disconnect()
        }
    }

    /** Checks the login and returns the account details. */
    suspend fun login(): AccountInfo {
        if (Demo.on(creds)) return Demo.account
        if (creds.isStalker) {
            if (Stalker.normalMac(creds.username) == null) throw XtreamException("That MAC address doesn't look right. It's 12 letters and numbers, like 00:1A:79:AB:CD:EF.")
            return Stalker.login(creds)
        }
        if (creds.isM3U) {
            // An M3U playlist has no account details: it works if it downloads and has live channels in it.
            val list = M3U.download(creds.server)
            if (list.channels.isEmpty()) throw XtreamException("That playlist has no live channels in it.")
            // 3.66: keep the fresh result briefly so live() right after sign-in doesn't download the whole file twice.
            recentM3u = Triple(creds.server, System.currentTimeMillis(), list)
            return AccountInfo.m3u
        }
        val text = get(apiUrl(null))
        val root = try { JSONObject(text) } catch (e: Exception) {
            throw XtreamException("The server replied with something that isn't an Xtream Codes response.")
        }
        val user = root.optJSONObject("user_info")
            ?: throw XtreamException("The server replied with something that isn't an Xtream Codes response.")
        if (user.flexInt("auth") != 1) throw XtreamException("Wrong username or password.")
        val status = user.optString("status", "Unknown")
        if (!status.equals("active", ignoreCase = true)) throw XtreamException("The account is not active (status: $status).")
        val exp = user.flexInt("exp_date")
        return AccountInfo(status, exp?.takeIf { it > 0 }?.toLong(), user.flexInt("max_connections"), user.flexInt("active_cons"))
    }

    /** Live categories and channels (the movie and series lists are never fetched). */
    suspend fun live(): Pair<List<ChannelCategory>, List<Channel>> = coroutineScope {
        if (Demo.on(creds)) return@coroutineScope Demo.categories to Demo.channels
        if (creds.isStalker) return@coroutineScope Stalker.live(creds)
        if (creds.isM3U) {
            val cached = recentM3u?.takeIf { it.first == creds.server && System.currentTimeMillis() - it.second < 30_000L }?.third
            recentM3u = null
            val list = cached ?: M3U.download(creds.server)
            M3U.rememberGuide(list.guide, creds)
            M3U.rememberVod(creds.server, list.vod)
            return@coroutineScope list.categories to list.channels
        }
        // One after the other, never both at once: some providers count each open request as a connection.
        val catsText = get(apiUrl("get_live_categories"), label = "categories")
        val cats = JSONArray(catsText)
        val categories = (0 until cats.length()).mapNotNull { i ->
            val o = cats.optJSONObject(i) ?: return@mapNotNull null
            val id = o.flexString("category_id") ?: return@mapNotNull null
            ChannelCategory(id, o.optString("category_name"))
        }
        val names = categories.associate { it.id to it.name }
        // 2.51: the channel list (tens of thousands of channels on some providers) is read straight from the
        // download, one channel at a time. Reading it all as text and then as a JSON tree briefly took a lot of memory,
        // and since 2.49 that can happen while a stream plays: choppy video and Android closing the app on a Chromecast.
        val channels = channelList(apiUrl("get_live_streams"), names)
        categories to channels
    }

    private suspend fun channelList(url: String, names: Map<String, String>): List<Channel> = withContext(Dispatchers.IO) {
        ConnLog.add("Downloading channels")
        val conn = (URL(url).openConnection() as HttpURLConnection).apply {
            connectTimeout = 20_000
            readTimeout = 120_000
            setRequestProperty("User-Agent", BuildConfig.APP_NAME)
        }
        try {
            if (conn.responseCode != 200) {
                throw XtreamException("The server refused the request. Check the address, username and password.")
            }
            val out = ArrayList<Channel>()
            try {
                android.util.JsonReader(conn.inputStream.bufferedReader()).use { r ->
                    if (r.peek() != android.util.JsonToken.BEGIN_ARRAY) throw IllegalStateException("not a list")
                    r.beginArray()
                    while (r.hasNext()) {
                        if (r.peek() != android.util.JsonToken.BEGIN_OBJECT) { r.skipValue(); continue }
                        var id: Int? = null; var num: Int? = null; var name = ""; var catId = ""
                        var icon: String? = null; var epg = ""; var saved = false; var days = 0
                        r.beginObject()
                        while (r.hasNext()) {
                            when (r.nextName()) {
                                "stream_id" -> id = r.flex()?.toFlexInt()
                                "num" -> num = r.flex()?.toFlexInt()
                                "name" -> name = r.flex() ?: ""
                                "category_id" -> catId = r.flex()?.let { v -> v.toFlexInt()?.toString() ?: v } ?: ""
                                "stream_icon" -> icon = r.flex()?.takeIf { it.lowercase().startsWith("http") }
                                "epg_channel_id" -> epg = r.flex()?.trim()?.lowercase() ?: ""
                                "tv_archive" -> saved = r.flex()?.toFlexInt() == 1
                                "tv_archive_duration" -> days = r.flex()?.toFlexInt() ?: 0
                                else -> r.skipValue()
                            }
                        }
                        r.endObject()
                        if (id != null && name.isNotEmpty()) out.add(Channel(id, num, name, catId, names[catId] ?: "", epg, icon,
                            archiveDays = if (saved) days.coerceIn(0, 30) else 0))
                    }
                    r.endArray()
                }
            } catch (e: java.io.IOException) {
                if (e is java.net.SocketTimeoutException) throw e
                throw XtreamException("The server replied with something that isn't an Xtream Codes response.")
            } catch (e: IllegalStateException) {
                throw XtreamException("The server replied with something that isn't an Xtream Codes response.")
            }
            ConnLog.add("Finished channels")
            out
        } finally {
            conn.disconnect()
        }
    }

    /**
     * Reads the provider's guide straight from the download, keeping only the wanted channels and the hours around
     * now, so even a huge guide file stays light on memory (the Chromecast with Google TV has little to spare).
     */
    class Fetched(val guide: Map<String, List<Programme>>, val etag: String?, val lastModified: String?)

    /**
     * `etag` / `lastModified` (3.63): from the last download, so the provider can answer "not changed" (304) and
     * nothing is downloaded; then this returns null.
     */
    suspend fun guide(wanted: Set<String>, from: Long, to: Long, etag: String? = null, lastModified: String? = null,
                      progress: (read: Long, total: Long) -> Unit = { _, _ -> }): Fetched? = withContext(Dispatchers.IO) {
        if (Demo.on(creds)) return@withContext Fetched(Demo.guide(wanted, from, to), null, null)
        if (creds.isStalker) return@withContext Fetched(Stalker.guide(creds, wanted, from, to).also { progress(1, 1) }, null, null)
        val address = if (creds.isM3U) {
            // The guide address typed in the account, else the one the playlist names in its header.
            val raw = creds.guide ?: M3U.rememberedGuide(creds)
                ?: throw XtreamException("This M3U playlist has no guide address. Add an XMLTV guide address to the account for the EPG.")
            runCatching { URL(raw) }.getOrNull()?.takeIf { it.protocol == "http" || it.protocol == "https" }
                ?: throw XtreamException("The guide address doesn't look right. It should start with http:// or https://")
        } else URL("$base/xmltv.php?username=${enc(creds.username)}&password=${enc(creds.password)}")
        ConnLog.add("Downloading the guide")
        val conn = (address.openConnection() as HttpURLConnection).apply {
            connectTimeout = 20_000
            readTimeout = 300_000
            setRequestProperty("Accept-Encoding", "gzip")
            // The same name as every other request: some providers refuse Android's default agent.
            setRequestProperty("User-Agent", BuildConfig.APP_NAME)
            etag?.let { setRequestProperty("If-None-Match", it) }
            lastModified?.let { setRequestProperty("If-Modified-Since", it) }
            useCaches = false
        }
        try {
            if (conn.responseCode == 304) { ConnLog.add("Guide not changed since the last download"); return@withContext null }
            if (conn.responseCode != 200) throw XtreamException("The provider's guide file couldn't be read.")
            val newEtag = conn.getHeaderField("ETag")?.ifBlank { null }
            val newModified = conn.getHeaderField("Last-Modified")?.ifBlank { null }
            // Counts what has come in so far, against the size the provider gives (when it gives one).
            val total = conn.contentLengthLong
            val raw: InputStream = object : java.io.FilterInputStream(conn.inputStream) {
                var read = 0L
                var told = 0L
                private fun count(n: Int) {
                    if (n <= 0) return
                    read += n
                    if (read - told > 256 * 1024) { told = read; progress(read, total) }
                }
                override fun read(): Int = super.read().also { if (it >= 0) count(1) }
                override fun read(b: ByteArray, off: Int, len: Int): Int = super.read(b, off, len).also { count(it) }
            }
            // M3U guides are often .xml.gz files (gzipped whatever the server says): unpacked by their first bytes.
            val input = M3U.unpacked(if (conn.contentEncoding == "gzip") GZIPInputStream(raw) else raw)
            Fetched(input.use { parseGuide(it, wanted, from, to) }.also { ConnLog.add("Finished the guide") }, newEtag, newModified)
        } finally {
            conn.disconnect()
        }
    }

    /**
     * 3.63: a channel's next few programmes straight from the provider (get_short_epg), for a channel the guide file
     * had nothing on now. Titles come base64-encoded; times as Unix seconds.
     */
    suspend fun shortGuide(streamId: Int, limit: Int = 8): List<Programme> {
        if (creds.isM3U || creds.isStalker || Demo.on(creds)) return emptyList()
        val text = get(apiUrl("get_short_epg") + "&stream_id=$streamId&limit=$limit", timeoutMs = 15_000)
        val listings = runCatching { JSONObject(text).optJSONArray("epg_listings") }.getOrNull() ?: return emptyList()
        val out = ArrayList<Programme>(listings.length())
        for (i in 0 until listings.length()) {
            val o = listings.optJSONObject(i) ?: continue
            val start = o.flexString("start_timestamp")?.toLongOrNull() ?: continue
            val stop = o.flexString("stop_timestamp")?.toLongOrNull() ?: continue
            if (stop <= start) continue
            val raw = o.optString("title", "")
            val title = runCatching {
                String(android.util.Base64.decode(raw, android.util.Base64.DEFAULT), Charsets.UTF_8)
            }.getOrNull()?.takeIf { it.isNotBlank() && it.none { c -> c == '\uFFFD' } } ?: raw
            out.add(Programme(title.trim(), start * 1000, stop * 1000))
        }
        return out.sortedBy { it.start }
    }

    /**
     * 3.1: one of the movie and series calls (get_vod_categories, get_vod_streams, get_vod_info, get_series_categories,
     * get_series, get_series_info), saved straight to [to] as it arrives (lists can be tens of megabytes).
     * `extra` is "&category_id=12" and the like. The address holds the login: never logged.
     */
    suspend fun vodDownload(action: String, extra: String, to: java.io.File, label: String) = withContext(Dispatchers.IO) {
        ConnLog.add("Downloading $label")
        val conn = (URL(apiUrl(action) + extra).openConnection() as HttpURLConnection).apply {
            connectTimeout = 20_000
            readTimeout = 120_000
            setRequestProperty("User-Agent", BuildConfig.APP_NAME)
        }
        try {
            if (conn.responseCode != 200) throw XtreamException("The server refused the request.")
            val tmp = java.io.File(to.parentFile, to.name + ".tmp")
            conn.inputStream.use { input -> tmp.outputStream().use { input.copyTo(it, 64 * 1024) } }
            if (!tmp.renameTo(to)) { tmp.copyTo(to, overwrite = true); tmp.delete() }
            ConnLog.add("Finished $label")
        } finally {
            conn.disconnect()
        }
    }

    /** 3.172: the saved programmes of a channel with an archive: the one on now, then earlier ones, newest first. */
    suspend fun archive(channel: Channel): Archive {
        val now = System.currentTimeMillis()
        if (Demo.on(creds)) return Archive(Demo.archive(now), "")
        // The provider's time zone (timeshift addresses use its clock).
        val server = runCatching { JSONObject(get(apiUrl(null), timeoutMs = 15_000)).optJSONObject("server_info") }.getOrNull()
        val zone = server?.optString("timezone").orEmpty()
        val text = get(apiUrl("get_simple_data_table") + "&stream_id=${channel.id}", timeoutMs = 30_000)
        val listings = runCatching { JSONObject(text).optJSONArray("epg_listings") }.getOrNull() ?: return Archive(emptyList(), zone)
        val from = now - channel.archiveDays * 86_400_000L
        val out = ArrayList<Programme>()
        for (i in 0 until listings.length()) {
            val o = listings.optJSONObject(i) ?: continue
            val start = (o.flexString("start_timestamp")?.toLongOrNull() ?: continue) * 1000
            val stop = (o.flexString("stop_timestamp")?.toLongOrNull() ?: continue) * 1000
            if (stop <= start || start > now || start < from) continue
            // The show on now is often marked "not saved" until it ends; starting it over still works.
            if (stop <= now && o.flexString("has_archive") == "0") continue
            val raw = o.optString("title", "")
            val title = runCatching {
                String(android.util.Base64.decode(raw, android.util.Base64.DEFAULT), Charsets.UTF_8)
            }.getOrNull()?.takeIf { it.isNotBlank() && it.none { c -> c == '\uFFFD' } } ?: raw
            out.add(Programme(title.trim(), start, stop))
        }
        return Archive(out.sortedByDescending { it.start }.distinctBy { it.start }.take(400), zone)
    }

    /** 3.172: a saved programme (five minutes extra, as shows run over). Contains the login: never log it. */
    fun timeshiftUrl(channel: Channel, show: Programme, zone: String): String =
        if (Demo.on(creds)) Demo.streamUrl(channel)
        else "$base/timeshift/${enc(creds.username)}/${enc(creds.password)}/" +
            "${timeshiftPath(show.start, (show.end - show.start) / 60_000 + 5, zone)}/${channel.id}.ts"

    /** 3.1: a movie's address (`ext` is the file's own type, mp4 or mkv usually). Contains the login: never log it. */
    fun movieUrl(id: Int, ext: String?): String =
        "$base/movie/${enc(creds.username)}/${enc(creds.password)}/$id.${ext?.ifEmpty { null } ?: "mp4"}"

    /** 3.1: a series episode's address. Contains the login: never log it. */
    fun episodeUrl(id: Int, ext: String?): String =
        "$base/series/${enc(creds.username)}/${enc(creds.password)}/$id.${ext?.ifEmpty { null } ?: "mp4"}"

    fun streamUrl(channel: Channel, hls: Boolean): String =
        // M3U (2.96): the playlist's own address, whatever `hls` says (a TS → HLS fallback just opens it again).
        if (creds.isStalker) Stalker.streamUrl(creds, channel)
        else if (creds.isM3U) (channel.url ?: "").also { if (it.isNotEmpty()) StreamStats.idFor[it] = channel.id }
        else if (Demo.on(creds)) Demo.streamUrl(channel) else "$base/live/${enc(creds.username)}/${enc(creds.password)}/${channel.id}.${if (hls) "m3u8" else "ts"}"

    companion object {
        @Volatile private var recentM3u: Triple<String, Long, M3U.Playlist>? = null
        // 3.66: thread-safe formatters, and check for a timezone offset before parsing so plain timestamps don't throw.
        private val withZone = ThreadLocal.withInitial { SimpleDateFormat("yyyyMMddHHmmss Z", Locale.US) }
        private val plain = ThreadLocal.withInitial {
            SimpleDateFormat("yyyyMMddHHmmss", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }
        }

        private fun date(text: String?): Long? {
            if (text == null || text.length < 14) return null
            if (text.length > 14 && (text[14] == ' ' || text[14] == '+' || text[14] == '-')) {
                // 3.152: some guides leave out the space ("20261221190000-0500"); read as UTC those were hours off.
                val spaced = if (text[14] == ' ') text else text.take(14) + " " + text.drop(14)
                try { withZone.get()?.parse(spaced)?.time?.let { return it } } catch (_: Exception) {}
            }
            return try { plain.get()?.parse(text.take(14))?.time } catch (_: Exception) { null }
        }

        fun parseGuide(input: InputStream, wanted: Set<String>, from: Long, to: Long): Map<String, List<Programme>> {
            val result = HashMap<String, MutableList<Programme>>()
            val parser = Xml.newPullParser()
            parser.setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, false)
            parser.setInput(input, null)
            var channel: String? = null
            var start = 0L
            var end = 0L
            var title: String? = null
            try {
                var event = parser.eventType
                while (event != XmlPullParser.END_DOCUMENT) {
                    when (event) {
                        XmlPullParser.START_TAG -> when (parser.name) {
                            "programme" -> {
                                channel = null
                                title = null
                                val ch = parser.getAttributeValue(null, "channel")?.lowercase()
                                if (ch != null && ch in wanted) {
                                    val s = date(parser.getAttributeValue(null, "start"))
                                    val e = date(parser.getAttributeValue(null, "stop"))
                                    if (s != null && e != null && s < to && e > from) {
                                        channel = ch; start = s; end = e
                                    }
                                }
                            }
                            "title" -> if (channel != null && title == null) title = parser.nextText().trim()
                        }
                        XmlPullParser.END_TAG -> if (parser.name == "programme") {
                            val ch = channel
                            if (ch != null) result.getOrPut(ch) { mutableListOf() }.add(Programme(title ?: "", start, end))
                            channel = null
                        }
                    }
                    event = parser.next()
                }
            } catch (e: java.io.IOException) {
                // 3.129: the download broke off (network blip, provider cut it short, or it was stopped). What came in so
                // far used to be kept as the whole guide, ETag and all, so the channels after the break had no guide
                // for hours. Now it's a failed download: the old guide stays and it's tried again later.
                throw e
            } catch (e: Exception) {
                // A file that's broken part way through (bad XML from the provider) is the same every time: keep what reads.
                if (result.isEmpty()) throw XtreamException("The provider's guide file couldn't be read.")
            }
            return result.mapValues { (_, v) -> v.sortedBy { it.start } }
        }
    }
}

/** Providers are inconsistent about numbers vs strings in their JSON. */
/** One value as text whatever its JSON type (numbers and strings both; null and objects as null). */
private fun android.util.JsonReader.flex(): String? = when (peek()) {
    android.util.JsonToken.STRING, android.util.JsonToken.NUMBER -> nextString()
    android.util.JsonToken.BOOLEAN -> nextBoolean().toString()
    android.util.JsonToken.NULL -> { nextNull(); null }
    else -> { skipValue(); null }
}

/** "12", "12.0" or 12.0 as 12. */
private fun String.toFlexInt(): Int? = toIntOrNull() ?: toDoubleOrNull()?.toInt()

fun JSONObject.flexInt(key: String): Int? = when (val v = opt(key)) {
    is Int -> v
    is Long -> v.toInt()
    is Double -> v.toInt()
    is String -> v.toIntOrNull()
    else -> null
}

fun JSONObject.flexString(key: String): String? = when (val v = opt(key)) {
    is String -> v
    is Int, is Long -> v.toString()
    is Double -> v.toInt().toString()
    else -> null
}
