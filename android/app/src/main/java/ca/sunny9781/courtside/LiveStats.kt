package ca.sunny9781.courtside

import androidx.annotation.OptIn
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.material3.Text
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.TransferListener
import java.util.concurrent.atomic.AtomicLong

/**
 * 2.83: live playback stats for the on-screen readout (Settings › Playback › Playback stats on screen): how fast the
 * stream is arriving, how much is buffered, stalls and dropped frames. To tell a slow or throttled connection (the
 * speed falls and the buffer runs out) from the stream or the box (speed steady, but stalls or dropped frames).
 * Same maths as the Apple apps' Shared/LiveStats.swift.
 */
object LiveStats {
    /** Bytes the main player has downloaded (never reset; only differences are used). */
    private val bytes = AtomicLong(0)

    @OptIn(UnstableApi::class)
    val listener = object : TransferListener {
        override fun onTransferInitializing(source: DataSource, dataSpec: DataSpec, isNetwork: Boolean) {}
        override fun onTransferStart(source: DataSource, dataSpec: DataSpec, isNetwork: Boolean) {}
        override fun onBytesTransferred(source: DataSource, dataSpec: DataSpec, isNetwork: Boolean, bytesTransferred: Int) {
            if (isNetwork) bytes.addAndGet(bytesTransferred.toLong())
        }
        override fun onTransferEnd(source: DataSource, dataSpec: DataSpec, isNetwork: Boolean) {}
    }

    /** 3.113: bytes the main player has downloaded so far (for a whole viewing's average speed). */
    fun totalBytes(): Long = bytes.get()

    /** (time ms, total bytes), the last minute. */
    private val samples = ArrayDeque<Pair<Long, Long>>()
    /** Stalls after the first picture: (start, end), end 0 while still stalled. The last 5 minutes. */
    private val stalls = ArrayDeque<LongArray>()

    /** Megabits per second over the last 2 seconds (-1 until known). */
    var nowMbps by mutableStateOf(-1f)
        private set
    /** Average and lowest 2-second speed over the last minute (-1 until known). */
    var avgMbps by mutableStateOf(-1f)
        private set
    var lowMbps by mutableStateOf(-1f)
        private set
    /** 3.133 (Sunny): the game screen's MBPS column: the last 30 seconds averaged, refreshed every 30 s so it holds still. */
    var feedMbps by mutableStateOf(-1f)
        private set
    private var feedAt = 0L
    var stallCount by mutableStateOf(0)
        private set
    var stallSeconds by mutableStateOf(0)
        private set

    /** A new stream: start counting again. */
    fun reset() {
        samples.clear(); stalls.clear()
        nowMbps = -1f; avgMbps = -1f; lowMbps = -1f; feedMbps = -1f; feedAt = 0L; stallCount = 0; stallSeconds = 0
    }

    /** Every half second while a stream is open. `stalled`: it had shown a picture and is buffering now. */
    fun tick(now: Long, stalled: Boolean) {
        samples.addLast(now to bytes.get())
        while (samples.size > 2 && now - samples.first().first > 60_500) samples.removeFirst()
        val last = samples.last()
        // 3.71: 6-second rolling window smooths out normal HLS/TS buffer bursts instead of flashing 0.0 Mb/s.
        nowMbps = (samples.lastOrNull { now - it.first >= 6000 } ?: samples.lastOrNull { now - it.first >= 2000 })
            ?.let { mbps(it, last) } ?: -1f
        val first = samples.first()
        avgMbps = if (last.first - first.first >= 5000) mbps(first, last) else -1f
        // Lowest 6-second speed in the minute.
        var low = Float.MAX_VALUE
        var j = 0
        val list = samples.toList()
        for (i in list.indices) {
            while (j < list.size && list[j].first - list[i].first < 6000) j++
            if (j >= list.size) break
            low = minOf(low, mbps(list[i], list[j]))
        }
        lowMbps = if (low == Float.MAX_VALUE) -1f else low
        // First reading once 5 s are in, then a fresh 30-second average every 30 s.
        if (feedMbps < 0f || now - feedAt >= 30_000) {
            val from = samples.firstOrNull { now - it.first <= 30_500 } ?: first
            if (last.first - from.first >= 5000) { feedMbps = mbps(from, last); feedAt = now }
        }

        val open = stalls.lastOrNull()?.takeIf { it[1] == 0L }
        if (stalled && open == null) stalls.addLast(longArrayOf(now, 0L))
        if (!stalled && open != null) open[1] = now
        while (stalls.isNotEmpty() && stalls.first()[1] != 0L && now - stalls.first()[1] > 300_000) stalls.removeFirst()
        stallCount = stalls.size
        stallSeconds = (stalls.sumOf { s -> (if (s[1] == 0L) now else s[1]) - maxOf(s[0], now - 300_000) }.coerceAtLeast(0) / 1000).toInt()
    }

    private fun mbps(a: Pair<Long, Long>, b: Pair<Long, Long>): Float {
        val ms = b.first - a.first
        return if (ms <= 0) 0f else (b.second - a.second) * 8f / ms / 1000f
    }

    fun label(mbps: Float) = if (mbps < 0) "…" else "%.1f".format(mbps)
}

/**
 * The readout in a corner of full screen (2.83). 3.25 (Sunny: "hard to see" next to Apple TV's): its own panel like
 * the Apple apps' LiveStatsBox, with bigger, bolder text, steady-width digits, a darker background and a thin edge.
 * `scale` 1 = phone; the TV passes more.
 */
@Composable
fun LiveStatsBox(modifier: Modifier = Modifier, scale: Float = 1f) {
    val amber = Theme.accent
    val shape = RoundedCornerShape((10 * scale).dp)
    // 3.71: more compact and semi-transparent so it doesn't overpower the stream.
    Column(modifier.clip(shape).background(Color.Black.copy(alpha = 0.52f))
        .border(1.dp, Color.White.copy(alpha = 0.12f), shape)
        .padding(horizontal = (10 * scale).dp, vertical = (7 * scale).dp),
        verticalArrangement = Arrangement.spacedBy((2 * scale).dp)) {
        val s = LiveStats
        @Composable fun line(text: String, size: Float, color: Color = Color.White, bold: Boolean = false) =
            Text(Tr.tr(text), color = color, fontSize = (size * scale).sp, maxLines = 1,
                fontWeight = if (bold) FontWeight.SemiBold else FontWeight.Medium,
                style = TextStyle(fontFeatureSettings = "tnum"))
        val buffer = Playback.bufferedMs / 1000f
        val slow = s.nowMbps >= 0 && s.avgMbps > 0 && s.nowMbps < s.avgMbps * 0.6f && buffer < 3f
        line("Incoming ${LiveStats.label(s.nowMbps)} Mb/s", 12f, if (slow) amber else Color.White, bold = true)
        line("1 min: avg ${LiveStats.label(s.avgMbps)} · low ${LiveStats.label(s.lowMbps)} Mb/s", 10.5f,
            Color.White.copy(alpha = 0.72f))
        line("Buffer ${"%.1f".format(buffer)} s", 11.5f,
            if (Playback.status == Playback.Status.PLAYING && buffer < 1f) amber else Color.White)
        line("Stalls ${s.stallCount} in 5 min" + if (s.stallSeconds > 0) " (${s.stallSeconds} s)" else "", 11.5f,
            if (s.stallCount > 0) amber else Color.White)
        line("Dropped ${Playback.droppedRecent} frames in 10 s", 11.5f,
            if (Playback.droppedRecent > 0) amber else Color.White)
        val hz = (LocalContext.current as? android.app.Activity)?.window?.decorView?.display?.refreshRate ?: 0f
        line("Video ${Playback.videoInfo.ifEmpty { "?" }}", 10.5f, Color.White.copy(alpha = 0.72f))
        val decoded = if (Playback.decodedFps > 0f) "%.2f".format(Playback.decodedFps) else "…"
        line("Decoding $decoded fps" + (if (hz > 0) " · screen ${"%.2f".format(hz)} Hz" else ""), 10.5f,
            Color.White.copy(alpha = 0.72f))
        line("Decoder ${Playback.decoder.ifEmpty { "?" }}", 10.5f, Color.White.copy(alpha = 0.72f))
        line("Sound ${Playback.audio.ifEmpty { "?" }}: ${Playback.audioDecoder.ifEmpty { "?" }}", 10.5f, Color.White.copy(alpha = 0.72f))
        line("Sound gaps ${Playback.underrunsRecent} in 10 s", 11.5f,
            if (Playback.underrunsRecent > 0) amber else Color.White)
    }
}
