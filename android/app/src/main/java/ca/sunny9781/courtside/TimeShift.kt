package ca.sunny9781.courtside

import android.content.Context
import android.net.Uri
import android.os.StatFs
import androidx.annotation.OptIn
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.C
import androidx.media3.common.util.TimestampAdjuster
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.TransferListener
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.extractor.Extractor
import androidx.media3.extractor.ExtractorInput
import androidx.media3.extractor.ExtractorOutput
import androidx.media3.extractor.ExtractorsFactory
import androidx.media3.extractor.PositionHolder
import androidx.media3.extractor.SeekMap
import androidx.media3.extractor.SeekPoint
import androidx.media3.extractor.text.DefaultSubtitleParserFactory
import androidx.media3.extractor.ts.DefaultTsPayloadReaderFactory
import androidx.media3.extractor.ts.TsExtractor
import java.io.File

/**
 * 3.159 (Sunny): pause and rewind live TV, up to 5 minutes, "being very cautious of storage on that device".
 *
 * How it's careful (the keeping itself is in TimeShiftTape.kt):
 * - Always leaves [TapeRoom.KEEP_FREE] free, checked before saving and again every few seconds; too little = off.
 * - "Pause only" (the usual choice on small TV sticks and phones) saves nothing until you pause, which also spares the storage
 *   from wearing. "Pause and rewind" saves the last 5 minutes all the time.
 * - What's saved is deleted when the channel changes, the app closes or you're back at live, and anything a crash left
 *   behind is deleted when the app opens.
 * - One connection to the provider throughout, the same one the channel already had.
 * - Premium in TipoffTV (3.161, Sunny): locked, no session is made, so nothing is ever saved and Play/Pause is the plain pause.
 * Off = channels play exactly as before 3.159. TS channels only; HLS ones just pause.
 */
@OptIn(UnstableApi::class)
object TimeShift {
    const val OFF = 0
    const val PAUSE = 1
    const val REWIND = 2
    const val MINUTES = 5
    private const val KEY = "livePause"
    /** Paused this long: the connection and the storage are given back, and Play goes to the live moment. */
    private const val LONGEST_PAUSE = 15 * 60_000L
    private const val STEP = 10_000L

    private lateinit var prefs: android.content.SharedPreferences
    private lateinit var cache: File
    private lateinit var root: File
    /** A TV stick or an old phone: little storage or memory, so less is saved, and only while paused by default. */
    var small = false
        private set
    /** The Settings choice. */
    var choice by mutableIntStateOf(OFF)
        private set

    /** This channel can be paused and carried on from there. */
    var available by mutableStateOf(false)
        private set
    /** This channel could be paused and carried on, but that needs Premium: the pause icon has a lock. */
    var needsPremium by mutableStateOf(false)
        private set
    /** Seconds behind live (0 = live), and how many more seconds back can be played. */
    var behind by mutableIntStateOf(0)
        private set
    var back by mutableIntStateOf(0)
        private set
    /** Goes up with every jump, so the bar shows. */
    var jumps by mutableIntStateOf(0)
        private set

    private var session: Session? = null
    private var quiet = false
    private var atLive = true
    private var liveLagUs = 0L
    private var pausedAt = 0L
    /** Where quick presses have got to so far, before the player is moved there. */
    private var target: Long? = null
    private val main = android.os.Handler(android.os.Looper.getMainLooper())
    /** The live TV check pretends the storage is nearly full. */
    var testFree: Long? = null

    fun init(context: Context, lowPower: Boolean) {
        prefs = context.getSharedPreferences("courtside", Context.MODE_PRIVATE)
        cache = context.cacheDir
        root = File(cache, "live-pause")
        small = lowPower || runCatching { StatFs(cache.path).totalBytes < 12L * 1024 * 1024 * 1024 }.getOrDefault(true)
        choice = prefs.getInt(KEY, if (small || !Device.tv) PAUSE else REWIND)
        // Left behind if the app was closed by the system or crashed.
        val old = root.listFiles()
        if (!old.isNullOrEmpty()) Thread({ old.forEach { it.deleteRecursively() } }, "live-pause-tidy").start()
    }

    /** From the next channel on. */
    fun choose(value: Int) {
        choice = value
        prefs.edit().putInt(KEY, value).apply()
    }

    private fun free(): Long = testFree ?: runCatching { StatFs(cache.path).availableBytes }.getOrDefault(0L)

    /** The most that would be saved now, in bytes (0: not enough room). */
    fun room(): Long = TapeRoom.budget(free(), 0L, small)

    /** For Settings: what it does on this device right now. */
    fun roomLabel(): String {
        fun mb(b: Long) = if (b >= 1024L * 1024 * 1024) "%.1f GB".format(b / 1073741824.0) else "${b / 1048576} MB"
        val room = room()
        return if (room == 0L) "Off for now: this device has ${mb(free())} free, and ${mb(TapeRoom.KEEP_FREE)} is always left alone."
        else "This device has ${mb(free())} free. It uses up to ${mb(room)} while you watch, always leaves ${mb(TapeRoom.KEEP_FREE)} free, and empties it when you change channel or close the app."
    }

    // MARK: The player's side

    /** A session for a channel about to open, or null to play it the plain way. */
    internal fun begin(upstream: DataSource.Factory, flags: Int): Session? {
        end()
        if (choice == OFF || quiet || !::root.isInitialized) return null
        if (Premium.locked(Premium.Feature.PAUSE)) {
            needsPremium = true
            if (BuildConfig.DEBUG) Dbg.log("shift locked")
            return null
        }
        return Session(upstream, flags).also { session = it }
    }

    /** The channel closed: its connection too, and what was saved is deleted. */
    fun end() {
        main.removeCallbacks(jump)
        target = null
        session?.line?.close()
        session = null
        atLive = true
        liveLagUs = 0L
        pausedAt = 0L
        if (available) available = false
        if (needsPremium) needsPremium = false
        if (behind != 0) behind = 0
        if (back != 0) back = 0
    }

    fun firstPicture() { session?.line?.started = true }

    /** Multiview: every connection and the storage are busy enough, so it goes to live and saves nothing. */
    fun quiet(player: ExoPlayer, on: Boolean) {
        quiet = on
        if (on && session != null && !atLive) live(player)
        session?.line?.resting = on
    }

    fun paused() {
        val s = session ?: return
        if (pausedAt != 0L || !s.line.started) return
        pausedAt = System.currentTimeMillis()
        if (s.line.hold()) atLive = false
    }

    /** Playing again. True: too long ago (or nothing left), so the channel has to be opened again. */
    fun resumed(player: ExoPlayer): Boolean {
        val s = session ?: return false
        if (pausedAt == 0L) return false
        pausedAt = 0L
        if (s.expired) return true
        if (s.line.lostPlace) {
            // Paused longer than the minutes kept: carry on from the oldest one.
            s.oldestMs()?.let { player.seekTo(it + 500); note("Only the last $MINUTES minutes are kept") }
        }
        return false
    }

    private fun note(text: String) { Playback.onNotice?.invoke(text) }

    /** Every half second while a channel is open. */
    fun tick(player: ExoPlayer, playing: Boolean) {
        val s = session ?: return
        val now = System.currentTimeMillis()
        if (pausedAt != 0L && !s.expired && now - pausedAt > LONGEST_PAUSE) {
            s.expired = true
            s.line.close()
            ConnLog.add("Paused for ${LONGEST_PAUSE / 60_000} minutes: connection closed")
        }
        val can = s.line.started && (s.line.canKeep || !atLive && !s.expired)
        if (can != available) available = can
        val endMs = s.endMs() ?: return
        val at = target ?: player.currentPosition
        val lag = (endMs - at) * 1000
        if (atLive && playing) liveLagUs = lag
        val seconds = if (atLive) 0 else ((lag - liveLagUs) / 1_000_000).toInt().coerceAtLeast(0)
        if (seconds != behind) behind = seconds
        // Close enough to live to count as live (paused for a moment).
        if (!atLive && playing && target == null && lag - liveLagUs < 1_500_000 && !s.line.isOver) { atLive = true; s.line.release() }
        val more = s.oldestMs()?.let { ((at - it) / 1000).toInt().coerceIn(0, MINUTES * 60) } ?: 0
        if (more != back) back = more
        if (BuildConfig.DEBUG) Dbg.log("shift available=$available live=$atLive behind=$behind back=$back saving=${s.line.isPumping} kept=${(s.line.end - s.line.start) / 1000}")
    }

    /** Whether Left/Right (or the rewind keys) can move now. */
    val canMove: Boolean get() = available && (back > 0 || behind > 0)

    /** 10 seconds back or forward from where it is; quick presses add up. False when there's nothing to move to. */
    fun step(player: ExoPlayer, forward: Boolean): Boolean {
        val s = session ?: return false
        if (s.expired || !available) return false
        val endMs = s.endMs() ?: return false
        val oldest = s.oldestMs() ?: return false
        if (forward && atLive) return false
        val at = target ?: player.currentPosition
        if (!forward) {
            if (at - oldest < 1500) return true   // already at the oldest
            if (!s.line.hold() && atLive) return false
            atLive = false
        }
        val to = if (forward) at + STEP else maxOf(at - STEP, oldest + 200)
        jumps++
        main.removeCallbacks(jump)
        if (forward && to >= endMs - liveLagUs / 1000 - 1500) { target = null; live(player); return true }
        target = to
        jumping = player
        main.postDelayed(jump, 350)
        tick(player, false)
        return true
    }

    private var jumping: ExoPlayer? = null
    private val jump = Runnable {
        val to = target ?: return@Runnable
        val s = session
        val player = jumping
        target = null
        if (s == null || player == null) return@Runnable
        // From the whole picture just before, so it shows at once (slow boxes take seconds to work up to the exact one).
        val key = s.keyMs(to)
        val now = player.currentPosition
        player.seekTo(if (key == null || to > now && key <= now) to else key)
    }

    /** Back to the live moment (and playing). */
    fun live(player: ExoPlayer) {
        val s = session ?: return
        main.removeCallbacks(jump)
        target = null
        jumps++
        val endMs = s.endMs()
        if (s.expired || s.line.isOver || endMs == null) { pausedAt = 0L; Playback.reconnect(); return }
        pausedAt = 0L
        s.line.release()
        // A few seconds short of the very end, enough to start at once.
        val to = endMs - maxOf(3500, Playback.bufferMs + 1500)
        player.seekTo(s.keyMs(to) ?: to)
        atLive = true
        behind = 0
        player.play()
    }

    /** One channel being watched, between the provider and the player. */
    internal class Session(private val upstream: DataSource.Factory, private val flags: Int) {
        private val dir = File(root, "${System.currentTimeMillis()}-${System.nanoTime() % 1000}")
        /** The player's first request, for opening the connection (again). */
        @Volatile private var request: DataSpec? = null
        @Volatile private var source: DataSource? = null
        @Volatile private var headers: Map<String, List<String>> = emptyMap()
        @Volatile private var address: Uri? = null
        /** The player's clock against the channel's own. */
        private val clock = TimestampAdjuster(0)
        var expired = false

        val line = LiveLine(dir, keepAlways = choice == REWIND, keepUs = (MINUTES * 60 + 20) * 1_000_000L,
            pieceSize = if (small) 4L * 1024 * 1024 else 8L * 1024 * 1024,
            budget = { used -> TapeRoom.budget(free(), used, small) }, newWire = { HttpWire() }, say = { ConnLog.add(it) })

        private fun offsetMs(): Long? = clock.timestampOffsetUs.takeIf { it != C.TIME_UNSET }?.let { it / 1000 }
        fun endMs(): Long? = line.index.endUs.takeIf { it != Long.MIN_VALUE }?.let { end -> offsetMs()?.let { end / 1000 + it } }
        fun oldestMs(): Long? = line.index.oldest()?.let { m -> offsetMs()?.let { m.timeUs / 1000 + it } }
        fun keyMs(at: Long): Long? = offsetMs()?.let { o -> line.index.find((at - o) * 1000 + 1000)?.let { it.timeUs / 1000 + o } }

        private inner class HttpWire : Wire {
            private val http = upstream.createDataSource()
            override fun open() {
                source = http
                http.open(request ?: throw java.io.IOException("No request"))
                headers = http.responseHeaders
                address = http.uri
                if (headers.keys.any { it != null && it.equals("icy-metaint", ignoreCase = true) }) line.never()
            }
            override fun read(b: ByteArray, off: Int, len: Int) = http.read(b, off, len)
            override fun close() { runCatching { http.close() } }
        }

        val data = DataSource.Factory {
            object : DataSource {
                override fun addTransferListener(transferListener: TransferListener) {}
                override fun open(dataSpec: DataSpec): Long {
                    if (request == null) request = dataSpec
                    line.open(dataSpec.position)
                    return C.LENGTH_UNSET.toLong()
                }
                override fun read(buffer: ByteArray, offset: Int, length: Int): Int =
                    if (length == 0) 0 else line.read(buffer, offset, length).let { if (it < 0) C.RESULT_END_OF_INPUT else it }
                override fun getUri(): Uri? = address ?: request?.uri
                override fun getResponseHeaders(): Map<String, List<String>> = headers
                /** Only the player's reading place: the connection stays open until [TimeShift.end]. */
                override fun close() {}
            }
        }

        /** The usual readers, with the TS one able to jump to any moment that's kept. */
        fun extractors(inner: ExtractorsFactory) = object : ExtractorsFactory {
            override fun createExtractors() = swap(inner.createExtractors())
            override fun createExtractors(uri: Uri, responseHeaders: Map<String, List<String>>) = swap(inner.createExtractors(uri, responseHeaders))
            private fun swap(all: Array<Extractor>): Array<Extractor> = Array(all.size) { i ->
                if (all[i].underlyingImplementation is TsExtractor) JumpingExtractor(TsExtractor(TsExtractor.MODE_SINGLE_PMT, 0,
                    DefaultSubtitleParserFactory(), clock, DefaultTsPayloadReaderFactory(flags, LiveTracks.UNDECLARED),
                    TsExtractor.DEFAULT_TIMESTAMP_SEARCH_BYTES)) else all[i]
            }
        }

        private inner class JumpingExtractor(private val inner: TsExtractor) : Extractor {
            override fun sniff(input: ExtractorInput) = inner.sniff(input)
            override fun getSniffFailureDetails() = inner.sniffFailureDetails
            override fun read(input: ExtractorInput, seekPosition: PositionHolder) = inner.read(input, seekPosition)
            override fun seek(position: Long, timeUs: Long) = inner.seek(position, timeUs)
            override fun release() = inner.release()
            override fun getUnderlyingImplementation(): Extractor = inner
            override fun init(output: ExtractorOutput) = inner.init(object : ExtractorOutput {
                override fun track(id: Int, type: Int) = output.track(id, type)
                override fun endTracks() = output.endTracks()
                override fun seekMap(seekMap: SeekMap) = output.seekMap(places)
            })
        }

        private val places = object : SeekMap {
            override fun isSeekable() = true
            /** Still a live channel to the player: no length. */
            override fun getDurationUs() = C.TIME_UNSET
            override fun getSeekPoints(timeUs: Long): SeekMap.SeekPoints {
                val offset = clock.timestampOffsetUs
                val mark = if (offset == C.TIME_UNSET) null else line.index.find(timeUs - offset + 1000)
                return SeekMap.SeekPoints(if (mark == null) SeekPoint(timeUs, line.end) else SeekPoint(mark.timeUs + offset, mark.at))
            }
        }
    }
}
