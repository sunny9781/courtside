package ca.sunny9781.courtside

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * Stats for nerds on the game screen (3.113, reworked 3.116 after Sunny: "invisible columns on the right of each
 * channel for resolution, bitrate, fps, hdr, audio like in the mock up"). Each feed row ends in five plain, aligned
 * columns (no chips) with a header above them: RES · MBPS · FPS · HDR · AUDIO. Settings › Stats for nerds on game
 * screens (on by default, Premium STATS); off = the old 2 × 2 chips.
 *
 * Honest numbers only. Nothing is tested in the background (most plans allow one connection; a probe would cut the
 * stream you're watching):
 * - The feed playing in the corner player: MBPS is live (30-second average, refreshed every 30 s, orange), the rest as the player reports it.
 * - A feed played before: what it really played at. This session's readings first (AppModel.measured*), then its last
 *   real play on this device of 30 s or more (StreamStats.measured, kept across restarts).
 * - Never played: only the resolution its name or category says, greyed; the other columns show "–".
 * A played feed with no HDR shows "SDR" (known), a never-played one "–" (not known).
 */
object FeedColumns {
    class Spec(val res: Dp, val mbps: Dp, val fps: Dp, val hdr: Dp, val audio: Dp, val gap: Dp, val text: Float, val head: Float) {
        val width: Dp get() = res + mbps + fps + hdr + audio + gap * 4
    }
    val tv = Spec(42.dp, 36.dp, 40.dp, 40.dp, 60.dp, 4.dp, 11f, 9f)
    val phone = Spec(34.dp, 28.dp, 22.dp, 28.dp, 32.dp, 3.dp, 10f, 8.5f)
    /** 3.174: the TV game screen's bigger type (tablets keep [tv]). */
    val tvGrid = Spec(46.dp, 42.dp, 44.dp, 46.dp, 66.dp, 4.dp, 13f, 11.5f)

    fun spec(compact: Boolean) = if (compact) phone else tv

    fun hdrShort(hdr: String, compact: Boolean) = when (hdr) {
        "Dolby Vision" -> "DV"
        "HDR10" -> if (compact) "HDR" else "HDR10"
        else -> hdr
    }

    /** Phones: just the channels ("5.1", "2.0") or Atmos; TVs: the whole label ("5.1 Dolby+"). */
    fun audioShort(audio: String, compact: Boolean): String {
        if (!compact) return audio
        return when {
            "Atmos" in audio -> "Atmos"
            audio.startsWith("Stereo") -> "2.0"
            audio.startsWith("Mono") -> "1.0"
            else -> audio.substringBefore(' ')
        }
    }

    fun fps(fps: Float, compact: Boolean): String =
        if (compact || kotlin.math.abs(fps - Math.round(fps)) < 0.005f) "${Math.round(fps)}" else "%.2f".format(java.util.Locale.US, fps)
}

/** The column names, in the guide's time bar above the rows. */
@Composable
fun FeedColumnsHeader(compact: Boolean, c: FeedColumns.Spec = FeedColumns.spec(compact)) {
    Row(Modifier.width(c.width).fillMaxHeight(), horizontalArrangement = Arrangement.spacedBy(c.gap),
        verticalAlignment = Alignment.CenterVertically) {
        @Composable fun head(t: String, w: Dp) = Label(t, size = c.head.sp, weight = FontWeight.Bold, color = Theme.muted, modifier = Modifier.width(w), align = TextAlign.Center)
        head("RES", c.res); head("MBPS", c.mbps); head("FPS", c.fps); head("HDR", c.hdr); head("AUDIO", c.audio)
    }
}

/** One feed's columns. [nameQuality] = what its name says (shown greyed when it has never played). */
@Composable
fun FeedColumnsRow(model: AppModel, channelId: Int, nameQuality: String, playing: Boolean, compact: Boolean,
                   c: FeedColumns.Spec = FeedColumns.spec(compact)) {
    val past = StreamStats.measured[channelId]
    val res = model.measuredQuality[channelId] ?: past?.resolution?.takeIf { it.isNotEmpty() }
    val played = res != null
    val fps = model.measuredFrameRate[channelId]?.takeIf { it > 0f } ?: past?.fps?.takeIf { it > 0f }
    val hdr = model.measuredHdr[channelId]?.takeIf { it.isNotEmpty() } ?: past?.hdr?.takeIf { it.isNotEmpty() }
    val audio = model.measuredAudio[channelId]?.takeIf { it.isNotEmpty() && it != Playback.NO_SOUND }
        ?: past?.audio?.takeIf { it.isNotEmpty() }
    // Live only for the feed in the player right now (and not in multiview, whose tiles aren't counted).
    val live = playing && !model.multiview && Playback.resolution.isNotEmpty()
    val mbps = if (live) LiveStats.feedMbps.takeIf { it >= 0 } ?: LiveStats.nowMbps.takeIf { it >= 0 } else past?.mbps
    val dash = "–"
    val faint = Theme.muted.copy(alpha = 0.8f)
    Row(Modifier.width(c.width).fillMaxHeight(), horizontalArrangement = Arrangement.spacedBy(c.gap),
        verticalAlignment = Alignment.CenterVertically) {
        @Composable fun cell(t: String, w: Dp, color: Color, bold: Boolean = false) =
            Label(t, size = c.text.sp, color = color, weight = if (bold) FontWeight.SemiBold else FontWeight.Normal, modifier = Modifier.width(w), align = TextAlign.Center)
        val shownRes = res ?: nameQuality.ifEmpty { dash }
        cell(shownRes, c.res, when {
            !played -> if (nameQuality.isEmpty()) faint else Theme.muted
            res == "4K" -> Theme.accent
            else -> Theme.text
        }, bold = res == "4K")
        cell(mbps?.let { "%.1f".format(java.util.Locale.US, it) } ?: if (live) "…" else dash, c.mbps,
            if (live) Theme.accent else if (mbps == null) faint else Theme.text)
        cell(fps?.let { FeedColumns.fps(it, compact) } ?: dash, c.fps, if (fps == null) faint else Theme.text)
        cell(hdr?.let { FeedColumns.hdrShort(it, compact) } ?: if (played) "SDR" else dash, c.hdr,
            if (hdr != null) Theme.text else faint)
        cell(audio?.let { FeedColumns.audioShort(it, compact) } ?: dash, c.audio, if (audio == null) faint else Theme.text)
    }
}
