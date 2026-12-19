package ca.sunny9781.courtside

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.BufferedInputStream
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.zip.GZIPInputStream

/**
 * M3U playlists (2.96): the other common way IPTV providers hand out their channels, an alternative to the Xtream
 * Codes login. Reads #EXTM3U / #EXTINF lines (tvg-id, tvg-name, tvg-logo, tvg-chno, group-title, #EXTGRP) and keeps
 * live channels as channels. 3.1: films and series entries (/movie/, /series/, .mp4, .mkv…) are kept apart in `vod`
 * for Movies & Shows (Vod.kt).
 * Same rules as the Apple apps (Shared/XtreamClient.swift `M3U`), so channel ids match on every device.
 * Playlist and guide addresses usually contain the provider's login: never log or share them.
 */
object M3U {
    const val KIND = "m3u"

    class Playlist(val categories: List<ChannelCategory>, val channels: List<Channel>, val guide: String?,
                   val vod: List<VodEntry> = emptyList())

    /** 3.1: a film or series episode in the playlist. `url` contains the provider's login: never log it. */
    class VodEntry(val name: String, val group: String, val logo: String?, val url: String)

    /** At most this many films and episodes are kept from one playlist (memory on 2 GB TVs). */
    private const val MAX_VOD = 120_000

    /** 3.1: the films and episodes from the last download of each playlist (keyed by its address), in memory only. */
    @Volatile var lastVod: Pair<String, List<VodEntry>>? = null
        private set

    fun rememberVod(address: String, list: List<VodEntry>) { lastVod = address to list }

    private var app: Context? = null

    /** Called once from AppModel: the playlist's own guide address is remembered in the app's settings. */
    fun init(context: Context) { app = context.applicationContext }

    suspend fun download(address: String): Playlist = withContext(Dispatchers.IO) {
        val url = runCatching { URL(address) }.getOrNull()?.takeIf { it.protocol == "http" || it.protocol == "https" }
            ?: throw XtreamException("That playlist address doesn't look right. It should start with http:// or https://")
        ConnLog.add("Downloading the playlist")
        val conn = try {
            (url.openConnection() as HttpURLConnection).apply {
                connectTimeout = 20_000
                readTimeout = 90_000
                setRequestProperty("User-Agent", BuildConfig.APP_NAME)
            }
        } catch (e: java.io.IOException) {
            throw XtreamException("The playlist address didn't work. Check it and try again.")
        }
        try {
            val code = try { conn.responseCode } catch (e: java.net.SocketTimeoutException) {
                throw XtreamException("The playlist took too long to download. Try again.")
            } catch (e: java.io.IOException) {
                throw XtreamException("The playlist address didn't work. Check it and try again.")
            }
            if (code != 200) throw XtreamException("The playlist address didn't work. Check it and try again.")
            // Read a line at a time: big playlists (tens of thousands of entries) never sit in memory as one text.
            val parsed: Playlist? = try {
                conn.inputStream.bufferedReader(Charsets.UTF_8).useLines { parse(it) }
            } catch (e: java.net.SocketTimeoutException) {
                throw XtreamException("The playlist took too long to download. Try again.")
            } catch (e: java.io.IOException) {
                throw XtreamException("The playlist address didn't work. Check it and try again.")
            }
            val list = parsed ?: throw XtreamException("That address doesn't give an M3U playlist.")
            ConnLog.add("Finished the playlist")
            list
        } finally {
            conn.disconnect()
        }
    }

    /** The playlist, or null when the text has no #EXTINF line at all (not an M3U playlist). */
    fun parse(lines: Sequence<String>): Playlist? {
        val categories = mutableListOf<ChannelCategory>()
        val categorySeen = HashSet<String>()
        val channels = ArrayList<Channel>()
        val vod = ArrayList<VodEntry>()
        val usedIds = HashSet<Int>()
        var guide: String? = null
        var info: Map<String, String> = emptyMap()
        var name = ""
        var group = ""
        var pending = false
        var position = 0
        var sawEntry = false

        for (raw in lines) {
            val line = raw.trim().removePrefix("﻿").trim()
            if (line.isEmpty()) continue
            if (line.startsWith("#EXTM3U")) {
                val a = attributes(line)
                val g = a["url-tvg"] ?: a["x-tvg-url"]
                if (g != null) guide = g.split(',').firstOrNull()?.trim()
            } else if (line.startsWith("#EXTINF")) {
                sawEntry = true
                info = attributes(line)
                name = commaTitle(line)
                group = info["group-title"] ?: ""
                pending = true
            } else if (line.startsWith("#EXTGRP:")) {
                if (group.isEmpty()) group = line.substring(8).trim()
            } else if (line.startsWith("#")) {
                continue
            } else if (pending) {
                pending = false
                if (!isLive(line)) {
                    if (vod.size < MAX_VOD) vod.add(VodEntry(name.ifEmpty { info["tvg-name"] ?: "" }, group.ifEmpty { "Other" },
                        info["tvg-logo"]?.takeIf { it.lowercase().startsWith("http") }, line))
                    continue
                }
                position++
                val title = if (name.isEmpty()) (info["tvg-name"] ?: "Channel $position") else name
                val cat = group.ifEmpty { "Other" }
                if (categorySeen.add(cat)) categories.add(ChannelCategory(cat, cat))
                // Ids must stay the same between downloads (favourites, hidden channels, measured quality).
                val idKey = cat + "|" + title + "|" + (info["tvg-id"] ?: "")
                var id = stableId(idKey)
                // Only a repeat gets the stream path (no login) added, so first entries keep their old ids.
                if (!usedIds.add(id)) {
                    id = stableId(idKey + "|" + line.substringBefore('?').substringAfterLast('/'))
                    while (!usedIds.add(id)) id = id % 2_000_000_000 + 1
                }
                val icon = info["tvg-logo"]?.takeIf { it.lowercase().startsWith("http") }
                channels.add(Channel(id, info["tvg-chno"]?.toIntOrNull() ?: position, title, cat, cat,
                    (info["tvg-id"] ?: "").trim().lowercase(), icon, url = line))
            }
        }
        if (!sawEntry) return null
        return Playlist(categories, channels, guide, vod)
    }

    /** key="value" pairs of an #EXTINF or #EXTM3U line (keys lowercased). */
    fun attributes(line: String): Map<String, String> {
        val out = HashMap<String, String>()
        var i = 0
        var inQuote = false
        while (i < line.length) {
            val c = line[i]
            if (c == '"') inQuote = !inQuote
            if (!inQuote && c == '=' && i + 1 < line.length && line[i + 1] == '"') {
                var k = i - 1
                while (k >= 0 && line[k] != ' ' && line[k] != ':' && line[k] != ',') k--
                val key = line.substring(k + 1, i).lowercase()
                var j = i + 2
                while (j < line.length && line[j] != '"') j++
                out[key] = line.substring(i + 2, minOf(j, line.length))
                i = j + 1
                continue
            }
            i++
        }
        return out
    }

    /** The channel name: everything after the last comma that isn't inside quotes. */
    fun commaTitle(line: String): String {
        var inQuote = false
        var cut = -1
        for (i in line.indices) {
            if (line[i] == '"') inQuote = !inQuote else if (line[i] == ',' && !inQuote) cut = i
        }
        if (cut < 0) return ""
        return line.substring(cut + 1).trim()
    }

    /** Live channels (films and series go to Movies & Shows, 3.1). */
    fun isLive(address: String): Boolean {
        val lower = address.lowercase()
        if (lower.contains("/movie/") || lower.contains("/series/")) return false
        val path = lower.substringBefore('?')
        return listOf(".mp4", ".mkv", ".avi", ".mov", ".m4v", ".wmv").none { path.endsWith(it) }
    }

    /** FNV-1a (32-bit, over the UTF-8 bytes), so the same channel gets the same id on every device and every download. */
    fun stableId(s: String): Int {
        var h = 2_166_136_261L
        for (b in s.toByteArray(Charsets.UTF_8)) h = ((h xor (b.toLong() and 0xFF)) * 16_777_619L) and 0xFFFF_FFFFL
        return (h % 2_000_000_000L).toInt() + 1
    }

    // The guide address from the playlist's header, kept per account for the guide download.
    private fun guideKey(creds: Credentials) = "m3uGuide." + stableId(creds.server)

    private fun prefs() = app?.getSharedPreferences("courtside", Context.MODE_PRIVATE)

    fun rememberGuide(guide: String?, creds: Credentials) {
        prefs()?.edit()?.apply { if (guide.isNullOrEmpty()) remove(guideKey(creds)) else putString(guideKey(creds), guide) }?.apply()
    }

    fun rememberedGuide(creds: Credentials): String? = prefs()?.getString(guideKey(creds), null)?.ifEmpty { null }

    /** Unpacks a gzipped guide (.xml.gz files, magic bytes 1f 8b); anything else comes back as it is. */
    fun unpacked(input: InputStream): InputStream {
        val buffered = if (input is BufferedInputStream) input else BufferedInputStream(input, 64 * 1024)
        buffered.mark(2)
        val a = buffered.read()
        val b = buffered.read()
        buffered.reset()
        return if (a == 0x1f && b == 0x8b) GZIPInputStream(buffered, 64 * 1024) else buffered
    }
}
