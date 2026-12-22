package ca.sunny9781.courtside

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Forward10
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Replay10
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** "0:35", "4:10". */
fun behindLabel(seconds: Int): String = "%d:%02d".format(seconds / 60, seconds % 60)

/** 3.159: where you are between the oldest moment kept and live, while paused or behind. */
@Composable
fun TimeShiftBar(paused: Boolean, modifier: Modifier = Modifier, hint: String? = null) {
    val whole = (TimeShift.back + TimeShift.behind).coerceAtLeast(1)
    Column(modifier.clip(RoundedCornerShape(14.dp)).background(Color.Black.copy(alpha = 0.7f)).padding(horizontal = 18.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Label(when {
                TimeShift.behind == 0 -> if (paused) "Paused" else "Live"
                paused -> "Paused · ${behindLabel(TimeShift.behind)} behind live"
                else -> "${behindLabel(TimeShift.behind)} behind live"
            }, size = 14.sp, weight = FontWeight.Bold, color = Color.White, modifier = Modifier.weight(1f))
            Label("LIVE", size = 11.sp, weight = FontWeight.Bold, color = if (TimeShift.behind == 0 && !paused) Theme.losing else Theme.muted)
        }
        Box(Modifier.fillMaxWidth().height(5.dp).clip(RoundedCornerShape(3.dp)).background(Color.White.copy(alpha = 0.2f))) {
            Box(Modifier.fillMaxHeight().fillMaxWidth((TimeShift.back.toFloat() / whole).coerceIn(0.01f, 1f))
                .background(Theme.accent))
        }
        if (hint != null) Label(hint, size = 12.sp, color = Theme.soft)
    }
}

/** Phones: 10 seconds back, pause or play, 10 seconds forward, and back to live, in the middle of full screen. */
@Composable
fun TimeShiftControls(paused: Boolean, modifier: Modifier = Modifier, onUse: () -> Unit) {
    val moves = TimeShift.canMove
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(26.dp)) {
            if (moves) RoundButton(Icons.Filled.Replay10, "10 seconds back", size = 46.dp) { onUse(); Playback.step(forward = false) }
            RoundButton(if (paused) Icons.Filled.PlayArrow else Icons.Filled.Pause, if (paused) "Play" else "Pause", size = 58.dp) { onUse(); Playback.togglePause() }
            if (moves) RoundButton(Icons.Filled.Forward10, "10 seconds forward", size = 46.dp) { onUse(); Playback.step(forward = true) }
        }
        if (TimeShift.behind > 0) Label("${behindLabel(TimeShift.behind)} behind · Go to live", size = 13.sp, weight = FontWeight.SemiBold, color = Color.White,
            modifier = Modifier.clip(RoundedCornerShape(16.dp)).background(Color.Black.copy(alpha = 0.6f)).clickable { onUse(); Playback.goLive() }
                .padding(horizontal = 14.dp, vertical = 8.dp))
    }
}

/** The Settings choice, in words (Settings › Playback). */
object TimeShiftWords {
    val choices = listOf(TimeShift.OFF to "Off", TimeShift.PAUSE to "Pause only", TimeShift.REWIND to "Pause and rewind")
    fun name(choice: Int) = choices.first { it.first == choice }.second
    fun next(choice: Int) = choices[(choices.indexOfFirst { it.first == choice } + 1) % choices.size].first
    fun explain(choice: Int): String = when (choice) {
        TimeShift.PAUSE -> "Pause a live channel and carry on from there, up to ${TimeShift.MINUTES} minutes. Video is saved on this device only while you're paused or behind."
        TimeShift.REWIND -> "Pause a live channel, or go back up to ${TimeShift.MINUTES} minutes at any time. The last ${TimeShift.MINUTES} minutes are always being saved on this device, which uses its storage more."
        else -> "Live channels can't be carried on from where you paused, and nothing is saved on this device."
    }
}
