package ca.sunny9781.courtside

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * 3.113 (Sunny, from the website's mockup): Stats for nerds on a game screen, the game's feeds side by side with
 * their speed, dropped frames and picture, a green/amber/red dot and "Best quality" on the best one.
 *
 * Honest numbers only (nothing is invented, and nothing is tested in the background: most providers allow one
 * connection, and a probe would cut the stream you're watching or get the account flagged):
 * - The feed playing in the main player: LIVE, from the player itself (1-minute average speed, frames dropped in the
 *   last 60 s, resolution, measured fps, codec, sound, buffer).
 * - A feed you've watched before for 30 s or more: its LAST real play on this device (StreamStats.measured), labelled
 *   with how long ago.
 * - A feed never played here: only what its name or category says (4K, HD...), labelled "from name", no speed or
 *   dropped frames.
 * The dot is the existing reliability rating (StreamStats.ratings). "Best quality" goes to the best measured feed,
 * and only when at least two feeds have real numbers to compare.
 */
object FeedStats {
    enum class Source { LIVE, PAST, NAME }

    data class Row(val match: StreamMatch, val source: Source, val past: StreamStats.Measured?, val resolution: String,
                   val fps: Float)

    /** "4K" → 2160p and so on, for the Video column. */
    fun lines(label: String): String = when (label) {
        "4K" -> "2160p"; "HD" -> "720p"; else -> label
    }

    fun rank(resolution: String): Int = when (resolution) {
        "4K" -> 4; "1080p" -> 3; "720p", "HD" -> 2; "" -> 0; else -> 1
    }

    /**
     * The rows to show, best measured first, then the never-played ones in the screen's own order, at most [limit];
     * plus how many were left out. [playingId] = the feed in the main player (live numbers), if it's this game's.
     */
    fun rows(feeds: List<StreamMatch>, measured: Map<Int, StreamStats.Measured>, playingId: Int?,
             liveResolution: String, liveFps: Float, limit: Int): Pair<List<Row>, Int> {
        val seen = HashSet<Int>()
        val all = feeds.filter { seen.add(it.channel.id) }.map { m ->
            val past = measured[m.channel.id]
            when {
                m.channel.id == playingId && liveResolution.isNotEmpty() -> Row(m, Source.LIVE, past, liveResolution, liveFps)
                past != null && past.resolution.isNotEmpty() -> Row(m, Source.PAST, past, past.resolution, past.fps)
                else -> Row(m, Source.NAME, past, m.quality, 0f)
            }
        }
        val known = all.filter { it.source != Source.NAME }.sortedWith(
            compareByDescending<Row> { StreamStats.ratings[it.match.channel.id] != StreamStats.Rating.POOR }
                .thenByDescending { rank(it.resolution) }
                .thenByDescending { if (it.fps >= 49f) 1 else 0 }
                .thenBy { it.past?.dropsPerMin ?: 0f }
                .thenByDescending { it.past?.mbps ?: 0f })
        val list = known + all.filter { it.source == Source.NAME }
        return list.take(limit) to (list.size - limit).coerceAtLeast(0)
    }

    /** The best one gets the badge: the top measured row, when two or more have numbers and it isn't rated red. */
    fun best(rows: List<Row>): Int? {
        val known = rows.filter { it.source != Source.NAME }
        if (known.size < 2) return null
        val top = known.first()
        return if (StreamStats.ratings[top.match.channel.id] == StreamStats.Rating.POOR) null else top.match.channel.id
    }

    fun ago(at: Long, now: Long = System.currentTimeMillis()): String {
        val min = ((now - at) / 60_000).coerceAtLeast(0)
        return when {
            min < 1 -> "just now"
            min < 60 -> "$min min ago"
            min < 48 * 60 -> "${min / 60} h ago"
            else -> "${min / (24 * 60)} days ago"
        }
    }
}

/**
 * The panel. [scale] 1 = phone; the TV passes more. Only the playing feed's row reads the live numbers, so the rest
 * isn't redrawn every half second (light on slow boxes).
 */
@Composable
fun FeedStatsPanel(model: AppModel, title: String, feeds: List<StreamMatch>, modifier: Modifier = Modifier,
                   scale: Float = 1f, limit: Int = 5, compact: Boolean = false) {
    val cols = if (compact) Cols(70f, 46f, 66f, 11f) else Cols(92f, 62f, 78f, 12f)
    val playingId = if (model.multiview) null else (model.nowPlaying ?: model.pinned)?.channel?.id
    val liveRes = Playback.resolution
    val liveFps = Playback.frameRate
    val measured = StreamStats.measured
    val (rows, more) = remember(feeds, measured, playingId, liveRes, liveFps, limit) {
        FeedStats.rows(feeds, measured, playingId, liveRes, liveFps, limit)
    }
    val best = remember(rows) { FeedStats.best(rows) }
    val anyLive = rows.any { it.source == FeedStats.Source.LIVE }
    // The bars' full length: the fastest past play shown, at least 10 Mbps (a live speed above it just fills the bar).
    val top = maxOf(10f, rows.maxOfOrNull { it.past?.mbps ?: 0f } ?: 0f)
    fun s(v: Float) = (v * scale)
    val shape = RoundedCornerShape(s(14f).dp)
    Column(modifier.clip(shape).background(Theme.card).border(1.dp, Theme.border, shape)
        .padding(horizontal = s(14f).dp, vertical = s(12f).dp), verticalArrangement = Arrangement.spacedBy(s(6f).dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Label(title, size = s(14f).sp, weight = FontWeight.Bold, modifier = Modifier.weight(1f))
            Label("STATS FOR NERDS", size = s(10.5f).sp, weight = FontWeight.SemiBold, color = Theme.accent)
        }
        if (rows.isEmpty()) {
            Label("No feeds for this game yet.", size = s(12f).sp, color = Theme.muted)
            return@Column
        }
        Row(Modifier.padding(horizontal = s(10f).dp)) {
            @Composable fun head(t: String, m: Modifier) = Label(t, size = s(9.5f).sp, color = Theme.muted, weight = FontWeight.SemiBold, modifier = m)
            head("FEED", Modifier.weight(1f))
            head("BITRATE", Modifier.width(s(cols.bitrate).dp))
            head("DROPPED", Modifier.width(s(cols.dropped).dp))
            head("VIDEO", Modifier.width(s(cols.video).dp))
        }
        for (r in rows) androidx.compose.runtime.key(r.match.channel.id) {
            FeedStatsRow(r, best == r.match.channel.id, top, scale, cols)
        }
        if (more > 0) Label("+ $more more feeds (best measured are listed first)", size = s(10.5f).sp, color = Theme.muted)
        if (anyLive) LiveFooter(s(10.5f))
        else Label("Not playing: numbers are each feed's last real play on this device (30 s or more). Never-played feeds show what their name says.",
            size = s(10.5f).sp, color = Theme.muted, maxLines = 3)
    }
}

/** Column widths (dp) and number size (sp); phones use narrower ones so the feed name keeps room. */
private data class Cols(val bitrate: Float, val dropped: Float, val video: Float, val text: Float)

/** Its own composable so only this line redraws as the buffer changes. */
@Composable
private fun LiveFooter(size: Float) {
    val codec = Playback.codecLabel(Playback.player.videoFormat).ifEmpty { "?" }
    val audio = Playback.audio.ifEmpty { "?" }
    Label("codec $codec · audio $audio · buffer ${"%.1f".format(Playback.bufferedMs / 1000f)} s · " +
        "playing feed live over the last 60 s; others from their last play here", size = size.sp, color = Theme.muted, maxLines = 3)
}

@Composable
private fun FeedStatsRow(r: FeedStats.Row, best: Boolean, top: Float, scale: Float, cols: Cols) {
    fun s(v: Float) = (v * scale)
    val shape = RoundedCornerShape(s(10f).dp)
    val bg = if (best) Modifier.background(Brush.linearGradient(listOf(Color(0x40FF8A3D), Color(0x33FF3D77))))
        .border(1.dp, Theme.accent.copy(alpha = 0.7f), shape)
    else Modifier.background(Theme.raised.copy(alpha = 0.5f)).border(1.dp, Theme.border, shape)
    val live = r.source == FeedStats.Source.LIVE
    // Live numbers are read only here, in the playing feed's row.
    val mbps: Float? = when (r.source) {
        FeedStats.Source.LIVE -> LiveStats.avgMbps.takeIf { it >= 0 } ?: LiveStats.nowMbps.takeIf { it >= 0 }
        FeedStats.Source.PAST -> r.past?.mbps
        FeedStats.Source.NAME -> null
    }
    val drops: Float? = when (r.source) {
        FeedStats.Source.LIVE -> Playback.droppedMinute.toFloat()
        FeedStats.Source.PAST -> r.past?.dropsPerMin
        FeedStats.Source.NAME -> null
    }
    Row(Modifier.fillMaxWidth().clip(shape).then(bg).padding(horizontal = s(10f).dp, vertical = s(7f).dp),
        verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(s(2f).dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(s(6f).dp)) {
                Box(Modifier.size(s(8f).dp), contentAlignment = Alignment.Center) { ReliabilityDot(r.match.channel.id, bare = true) }
                Label(r.match.channel.name, size = s(12.5f).sp, weight = FontWeight.Medium)
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(s(6f).dp)) {
                if (best) Row(Modifier.clip(RoundedCornerShape(50)).background(Theme.champion)
                    .padding(horizontal = s(6f).dp, vertical = s(1f).dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Filled.Star, null, tint = Theme.onAccent, modifier = Modifier.size(s(10f).dp))
                    Spacer(Modifier.width(s(3f).dp))
                    Label("Best quality", size = s(9.5f).sp, weight = FontWeight.Bold, color = Theme.onAccent)
                }
                Label(when (r.source) {
                    FeedStats.Source.LIVE -> "Playing now · live"
                    FeedStats.Source.PAST -> "Last played ${FeedStats.ago(r.past?.at ?: 0L)}"
                    FeedStats.Source.NAME -> "Not played yet"
                }, size = s(9.5f).sp, color = if (live) Theme.accent else Theme.muted)
            }
        }
        Column(Modifier.width(s(cols.bitrate).dp).padding(end = s(8f).dp), verticalArrangement = Arrangement.spacedBy(s(3f).dp)) {
            Label(mbps?.let { "%.1f Mbps".format(it) } ?: if (live) "…" else "—", size = s(cols.text).sp,
                color = if (mbps == null) Theme.muted else Theme.text)
            Box(Modifier.fillMaxWidth().height(s(3f).dp).clip(RoundedCornerShape(50)).background(Theme.raised)) {
                val f = ((mbps ?: 0f) / top).coerceIn(0f, 1f)
                if (f > 0f) Box(Modifier.fillMaxWidth(f).fillMaxHeight().clip(RoundedCornerShape(50))
                    .background(Brush.horizontalGradient(listOf(Theme.accent, Theme.accentPink))))
            }
        }
        val dropColour = when {
            drops == null -> Theme.muted
            drops < 5f -> Theme.winning
            drops < 30f -> Color(0xFFF59E0B)
            else -> Theme.losing
        }
        Label(drops?.let { "${Math.round(it)}/min" } ?: "—", size = s(cols.text).sp, color = dropColour, modifier = Modifier.width(s(cols.dropped).dp))
        Column(Modifier.width(s(cols.video).dp)) {
            val res = FeedStats.lines(r.resolution).ifEmpty { "?" }
            val fps = if (r.fps > 0f) " · ${Math.round(r.fps)}" else ""
            Label(res + fps, size = s(cols.text).sp, color = if (r.source == FeedStats.Source.NAME) Theme.muted else Theme.text)
            if (r.source == FeedStats.Source.NAME && r.resolution.isNotEmpty())
                Label("from name", size = s(9f).sp, color = Theme.muted)
        }
    }
}
