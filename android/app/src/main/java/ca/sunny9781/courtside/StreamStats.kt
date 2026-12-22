package ca.sunny9781.courtside

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * How reliable each stream has been on this device (2.17): startup time, buffering, freezes, drops and failed
 * starts, kept per stream ID (never the URL, which holds the login) in stream-stats.json in the app's files folder.
 * Each stream keeps running averages, so recent sessions count more and the file never grows, plus its last few
 * sessions. Streams not watched for 60 days are dropped. Only what's actually watched is measured: nothing is
 * tested in the background (one connection at a time).
 */
object StreamStats {
    enum class Rating { GOOD, OK, POOR }

    /** One viewing, from pressing the stream until it's stopped or another one starts. */
    data class Session(
        val at: Long, val watchMs: Long, val bufferMs: Long, val buffers: Int,
        val freezes: Int, val drops: Int, val startupMs: Long, val failed: Boolean
    )

    private class Summary(
        var rebuffer: Double = 0.0,      // share of time spent buffering, 0..1
        var eventsPerHour: Double = 0.0, // buffers + freezes + drops per hour watched
        var startupMs: Double = 0.0,
        var failRate: Double = 0.0,      // share of opens that never showed a picture
        var watchMs: Long = 0,
        var opens: Int = 0,
        var lastAt: Long = 0,
        val sessions: ArrayDeque<Session> = ArrayDeque(),
        var last: Measured? = null
    )

    /**
     * 3.113 (game screen Stats for nerds): what the stream really did the last time it was watched for 30 s or more
     * on this device. Never a test in the background: only a real viewing fills it. [mbps] = average download speed
     * while it played, [dropsPerMin] = video frames the device dropped per minute.
     */
    data class Measured(
        val at: Long, val mbps: Float, val dropsPerMin: Float, val resolution: String, val fps: Float,
        val codec: String, val audio: String, val hdr: String = ""
    )

    /** The last real measurement of each stream (Compose reads this). */
    var measured by mutableStateOf<Map<Int, Measured>>(emptyMap())
        private set

    /** The stream playing in the main player right now (null when none). */
    val playingId: Int? get() = id

    /** Recent sessions count this much in the running averages. */
    private const val WEIGHT = 0.3
    /** No dot until a stream has been watched this long in total (one bad first open shouldn't mark it). */
    private const val MIN_WATCH_MS = 5 * 60_000L
    private const val KEEP_SESSIONS = 15
    private const val FORGET_AFTER_MS = 60L * 24 * 3600_000

    private val streams = HashMap<Int, Summary>()
    private var file: File? = null

    /** The dot for each stream with enough history (Compose reads this). */
    var ratings by mutableStateOf<Map<Int, Rating>>(emptyMap())
        private set

    // The session being watched.
    private var id: Int? = null
    private var startedAt = 0L
    private var startupMs = -1L
    private var watchMs = 0L
    private var bufferMs = 0L
    private var buffers = 0
    private var freezes = 0
    private var drops = 0
    private var wasBuffering = false
    private var lastTick = 0L
    // 3.113: for the game screen's Stats for nerds.
    private var bytesAtPicture = -1L
    private var framesDropped = 0
    private var resolution = ""
    private var fps = 0f
    private var codec = ""
    private var audio = ""
    private var hdr = ""
    /** 3.84: live recovery checkpoint so a previously red/yellow stream turns green once it plays cleanly for 2+ min. */
    private var liveRecovered = false

    fun load(context: Context) {
        val f = File(context.filesDir, "stream-stats.json")
        file = f
        runCatching {
            if (!f.exists()) return@runCatching
            val root = JSONObject(f.readText())
            val now = System.currentTimeMillis()
            for (key in root.keys()) {
                val o = root.getJSONObject(key)
                val s = Summary(
                    o.optDouble("rebuffer"), o.optDouble("eventsPerHour"), o.optDouble("startupMs"),
                    o.optDouble("failRate"), o.optLong("watchMs"), o.optInt("opens"), o.optLong("lastAt")
                )
                if (now - s.lastAt > FORGET_AFTER_MS) continue
                o.optJSONArray("sessions")?.let { a ->
                    for (i in 0 until a.length()) a.getJSONObject(i).let { j ->
                        s.sessions.add(Session(j.optLong("at"), j.optLong("watchMs"), j.optLong("bufferMs"), j.optInt("buffers"),
                            j.optInt("freezes"), j.optInt("drops"), j.optLong("startupMs"), j.optBoolean("failed")))
                    }
                }
                o.optJSONObject("last")?.let { j ->
                    s.last = Measured(j.optLong("at"), j.optDouble("mbps").toFloat(), j.optDouble("dropsPerMin").toFloat(),
                        j.optString("res"), j.optDouble("fps").toFloat(), j.optString("codec"), j.optString("audio"),
                        j.optString("hdr"))
                }
                key.toIntOrNull()?.let { streams[it] = s }
            }
        }
        publish()
    }

    /** The stream ID from an Xtream address (".../live/user/pass/1234.ts" → 1234). */
    fun idOf(url: String): Int? = idFor[url] ?: url.substringAfterLast('/').substringBefore('.').toIntOrNull()

    /** M3U channels (2.96): their addresses don't end in the channel id, so the id is noted when one is opened. */
    val idFor = java.util.concurrent.ConcurrentHashMap<String, Int>()

    /** A stream was pressed: ends the last session and starts one for this stream. */
    fun begin(url: String) {
        end()
        id = idOf(url) ?: return
        startedAt = System.currentTimeMillis()
        lastTick = startedAt
        startupMs = -1L; watchMs = 0L; bufferMs = 0L; buffers = 0; freezes = 0; drops = 0; wasBuffering = false; liveRecovered = false
        bytesAtPicture = -1L; framesDropped = 0; resolution = ""; fps = 0f; codec = ""; audio = ""; hdr = ""
    }

    fun firstPicture() {
        if (id != null && startupMs < 0) startupMs = System.currentTimeMillis() - startedAt
        if (id != null && bytesAtPicture < 0) bytesAtPicture = LiveStats.totalBytes()
    }

    /** Video frames the device dropped (the player's own count). */
    fun framesDropped(n: Int) { if (id != null && n > 0) framesDropped += n }

    /** What the stream is showing now (from the player, every half second; cheap). */
    fun noteFormat(resolution: String, fps: Float, codec: String, audio: String, hdr: String) {
        if (id == null) return
        if (hdr.isNotEmpty()) this.hdr = hdr
        if (resolution.isNotEmpty()) this.resolution = resolution
        if (fps > 0f) this.fps = fps
        if (codec.isNotEmpty()) this.codec = codec
        if (audio.isNotEmpty() && audio != Playback.NO_SOUND) this.audio = audio
    }

    fun froze() { if (id != null) freezes++ }
    fun dropped() { if (id != null) drops++ }

    /**
     * Every half second from the player: [playing] = picture moving, [buffering] = stalled after it had shown a
     * picture. Paused or still opening counts as neither.
     */
    fun tick(playing: Boolean, buffering: Boolean) {
        val now = System.currentTimeMillis()
        val dt = (now - lastTick).coerceIn(0, 2000)
        lastTick = now
        if (id == null) return
        if (playing) watchMs += dt
        if (buffering) {
            bufferMs += dt
            if (!wasBuffering) buffers++
        }
        wasBuffering = buffering
        // 3.84: if a previously red/yellow stream has been playing cleanly for 2+ min, recover its dot right away.
        val sid = id
        if (!liveRecovered && sid != null && watchMs >= 120_000L && freezes == 0 && drops == 0 &&
            bufferMs.toDouble() / (watchMs + bufferMs).coerceAtLeast(1L) < 0.01 &&
            ratings[sid].let { it != null && it != Rating.GOOD }) {
            liveRecovered = true
            recoverLive(sid)
        }
    }

    private fun recoverLive(sid: Int) {
        val s = streams.getOrPut(sid) { Summary() }
        s.failRate = 0.0
        s.rebuffer = minOf(s.rebuffer * 0.2, 0.005)
        s.eventsPerHour = minOf(s.eventsPerHour * 0.2, 2.0)
        s.startupMs = if (startupMs > 0) startupMs.toDouble() else minOf(s.startupMs, 3000.0)
        s.watchMs = maxOf(s.watchMs, MIN_WATCH_MS)
        s.lastAt = System.currentTimeMillis()
        publish()
        save()
    }

    /** The stream was stopped (or another one started): folds this session into the stream's history and saves. */
    fun end() {
        val sid = id ?: return
        id = null
        val failed = startupMs < 0
        // Opened and closed again straight away (flipping through streams): not a real try, nothing learned.
        if (!failed && watchMs + bufferMs < 10_000) return
        if (failed && System.currentTimeMillis() - startedAt < 8_000) return
        val session = Session(startedAt, watchMs, bufferMs, buffers, freezes, drops, startupMs.coerceAtLeast(0), failed)
        val s = streams.getOrPut(sid) { Summary() }
        val first = s.opens == 0
        val total = (watchMs + bufferMs).toDouble()
        val events = (buffers + freezes + drops).toDouble()
        val cleanWatch = !failed && watchMs >= 120_000L && freezes == 0 && drops == 0 && (bufferMs / total.coerceAtLeast(1.0)) < 0.01
        // 3.84: a clean 2+ minute watch recovers an old red/yellow stream quickly instead of needing 5+ sessions.
        val w = if (cleanWatch) 0.75 else WEIGHT
        fun mix(old: Double, new: Double) = if (first) new else old * (1 - w) + new * w
        s.failRate = if (cleanWatch) 0.0 else mix(s.failRate, if (failed) 1.0 else 0.0)
        if (!failed) {
            val hasWatch = s.watchMs > 0
            fun mixWatch(old: Double, new: Double) = if (!hasWatch) new else old * (1 - w) + new * w
            s.rebuffer = mixWatch(s.rebuffer, bufferMs / total)
            s.eventsPerHour = mixWatch(s.eventsPerHour, events / (total / 3_600_000.0))
            s.startupMs = mixWatch(s.startupMs, startupMs.toDouble())
        }
        s.watchMs += watchMs
        if (cleanWatch) s.watchMs = maxOf(s.watchMs, MIN_WATCH_MS)
        s.opens++
        s.lastAt = session.at
        // 3.113: a real measurement for the game screen, only from 30 s or more of picture (a shorter one is mostly
        // the player filling its buffer, which overstates the speed).
        val bytes = if (bytesAtPicture >= 0) LiveStats.totalBytes() - bytesAtPicture else -1L
        if (!failed && watchMs >= 30_000 && bytes > 0) {
            val ms = (watchMs + bufferMs).coerceAtLeast(1)
            s.last = Measured(System.currentTimeMillis(), bytes * 8f / ms / 1000f, framesDropped * 60_000f / watchMs,
                resolution, fps, codec, audio, hdr)
        }
        s.sessions.addFirst(session)
        while (s.sessions.size > KEEP_SESSIONS) s.sessions.removeLast()
        publish()
        save()
    }

    fun reset() {
        id = null
        streams.clear()
        publish()
        save()
    }

    private fun rate(s: Summary): Rating? {
        // Never shows a picture: red even without watch time.
        if (s.opens >= 2 && s.failRate > 0.5) return Rating.POOR
        if (s.watchMs < MIN_WATCH_MS) return null
        return when {
            s.rebuffer > 0.05 || s.eventsPerHour > 20 || s.failRate > 0.4 -> Rating.POOR
            s.rebuffer > 0.01 || s.eventsPerHour > 6 || s.failRate > 0.15 || s.startupMs > 8_000 -> Rating.OK
            else -> Rating.GOOD
        }
    }

    private fun publish() {
        ratings = streams.mapNotNull { (k, s) -> rate(s)?.let { k to it } }.toMap()
        measured = streams.mapNotNull { (k, s) -> s.last?.let { k to it } }.toMap()
    }

    private fun save() {
        val f = file ?: return
        val root = JSONObject()
        for ((k, s) in streams) {
            root.put(k.toString(), JSONObject().apply {
                put("rebuffer", s.rebuffer); put("eventsPerHour", s.eventsPerHour); put("startupMs", s.startupMs)
                put("failRate", s.failRate); put("watchMs", s.watchMs); put("opens", s.opens); put("lastAt", s.lastAt)
                s.last?.let { m ->
                    put("last", JSONObject().apply {
                        put("at", m.at); put("mbps", m.mbps.toDouble()); put("dropsPerMin", m.dropsPerMin.toDouble())
                        put("res", m.resolution); put("fps", m.fps.toDouble()); put("codec", m.codec); put("audio", m.audio); put("hdr", m.hdr)
                    })
                }
                put("sessions", JSONArray().apply {
                    s.sessions.forEach { x ->
                        put(JSONObject().apply {
                            put("at", x.at); put("watchMs", x.watchMs); put("bufferMs", x.bufferMs); put("buffers", x.buffers)
                            put("freezes", x.freezes); put("drops", x.drops); put("startupMs", x.startupMs); put("failed", x.failed)
                        })
                    }
                })
            })
        }
        val text = root.toString()
        writer.execute {
            runCatching {
                val tmp = File(f.parentFile, "stream-stats.tmp")
                tmp.writeText(text)
                tmp.renameTo(f)
            }
        }
    }
    /** 3.152: one write at a time, in order (two at once shared the same temporary file). */
    private val writer = java.util.concurrent.Executors.newSingleThreadExecutor { r -> Thread(r, "stream-stats").apply { isDaemon = true } }
}
