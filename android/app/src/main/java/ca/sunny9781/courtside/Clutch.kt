package ca.sunny9781.courtside

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Whatshot
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Icon
import kotlinx.coroutines.delay

/**
 * Clutch Alert (3.64, Sunny; 3.92 persistent with X dismiss + temporary 10s in Settings): a small banner in a corner
 * while you watch, when another game in a favourite sport is close near the end. Stays until watched, dismissed, or
 * the game stops being close — except in Settings, where it alerts temporarily for 10 seconds so it never blocks controls.
 */
@Composable
fun ClutchBanner(model: AppModel, tv: Boolean, fullScreen: Boolean, inSettings: Boolean = false, modifier: Modifier = Modifier) {
    val g = model.clutch ?: return
    var hiddenInSettings by remember(inSettings, g.id) { mutableStateOf(false) }
    LaunchedEffect(inSettings, g.id) {
        hiddenInSettings = false
        if (inSettings) {
            delay(10_000)
            hiddenInSettings = true
        }
    }
    if (inSettings && hiddenInSettings) return
    // 3.118 Hide scores: the teams and "Close game" instead of the score (which the app no longer has).
    val score = if (ScoreGate.hidden || g.away.score.isEmpty() || g.home.score.isEmpty())
        "${g.away.abbr.ifEmpty { g.away.shortName }} at ${g.home.abbr.ifEmpty { g.home.shortName }} · Close game"
    else "${g.away.abbr.ifEmpty { g.away.shortName }} ${g.away.score} – ${g.home.score} ${g.home.abbr.ifEmpty { g.home.shortName }}"
    val shape = RoundedCornerShape(14.dp)
    // 3.124 (Sunny): the app's raised panel colour with an orange-to-pink edge (it was plain black with a thin orange line).
    Row(modifier.widthIn(max = 460.dp).clip(shape).background(Color(0xF7241F3A))
        .border(1.5.dp, androidx.compose.ui.graphics.Brush.horizontalGradient(listOf(Theme.accent, Theme.accentPink)), shape)
        .then(if (tv) Modifier else Modifier.clickable { model.watchClutch() })
        .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(Icons.Filled.Whatshot, null, tint = Theme.accent, modifier = Modifier.size(20.dp))
        Column(Modifier.weight(1f, fill = false), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Label("CLUTCH ALERT · ${g.league.label}", size = 10.sp, weight = FontWeight.Bold, color = Theme.accent)
            Label(score, size = 15.sp, weight = FontWeight.Bold, maxLines = 1)
            Label(g.statusText, size = 11.sp, color = Theme.soft, maxLines = 1)
        }
        if (tv && fullScreen) {
            val dismiss = model.clutchDismissSelected
            Label("Watch", size = 11.sp, weight = FontWeight.Bold,
                color = if (!dismiss) Theme.onAccent else Theme.text,
                modifier = Modifier.clip(RoundedCornerShape(10.dp))
                    .background(if (!dismiss) Theme.accent else Theme.raised)
                    .padding(horizontal = 10.dp, vertical = 5.dp))
            Icon(Icons.Filled.Close, "Dismiss",
                tint = if (dismiss) Theme.onAccent else Theme.muted,
                modifier = Modifier.size(26.dp).clip(RoundedCornerShape(13.dp))
                    .background(if (dismiss) Theme.accent else Theme.raised).padding(5.dp))
        } else if (tv) {
            TvButton(onClick = { model.watchClutch() }, shape = RoundedCornerShape(10.dp), background = Theme.raised) { focused ->
                Label("Watch", size = 11.sp, weight = FontWeight.Bold,
                    color = if (focused) Theme.bg else Theme.text,
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp))
            }
            TvButton(onClick = { model.dismissClutch() }, shape = RoundedCornerShape(13.dp), background = Theme.raised) { focused ->
                Icon(Icons.Filled.Close, "Dismiss",
                    tint = if (focused) Theme.bg else Theme.muted,
                    modifier = Modifier.size(26.dp).padding(5.dp))
            }
        } else {
            Label("Watch", size = 13.sp, weight = FontWeight.Bold, color = Theme.onAccent,
                modifier = Modifier.clip(RoundedCornerShape(12.dp)).background(Theme.accent)
                    .clickable { model.watchClutch() }.padding(horizontal = 12.dp, vertical = 6.dp))
            Icon(Icons.Filled.Close, "Dismiss", tint = Theme.muted,
                modifier = Modifier.size(28.dp).clip(RoundedCornerShape(14.dp)).clickable { model.dismissClutch() }.padding(5.dp))
        }
    }
}

/**
 * 3.156 (Sunny): what a Clutch Alert looks like, in Settings › Clutch Alert: a small screen with a game on and the
 * banner in its corner. Made-up teams and a drawn court, no real logos. Only a picture: it takes no focus or taps.
 */
@Composable
fun ClutchPreview(scores: Boolean, modifier: Modifier = Modifier) {
    val screen = RoundedCornerShape(12.dp)
    val shape = RoundedCornerShape(10.dp)
    Column(modifier, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Box(Modifier.fillMaxWidth().aspectRatio(16f / 9f).clip(screen)
            .background(Brush.verticalGradient(listOf(Color(0xFF1B2A4A), Color(0xFF0E1526))))
            .border(1.dp, Theme.border, screen)) {
            Canvas(Modifier.fillMaxSize()) { court() }
            Row(Modifier.align(Alignment.TopEnd).padding(10.dp).clip(shape).background(Color(0xF7241F3A))
                .border(1.5.dp, Brush.horizontalGradient(listOf(Theme.accent, Theme.accentPink)), shape)
                .padding(horizontal = 10.dp, vertical = 7.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Filled.Whatshot, null, tint = Theme.accent, modifier = Modifier.size(16.dp))
                Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
                    Label("CLUTCH ALERT", size = 9.sp, weight = FontWeight.Bold, color = Theme.accent)
                    Label(if (scores) "OWLS 101 – 100 BEARS" else "OWLS at BEARS · Close game", size = 12.sp, weight = FontWeight.Bold)
                    Label("4th · 0:42", size = 10.sp, color = Theme.soft)
                }
                Label("Watch", size = 10.sp, weight = FontWeight.Bold, color = Theme.onAccent,
                    modifier = Modifier.clip(RoundedCornerShape(9.dp)).background(Theme.accent).padding(horizontal = 9.dp, vertical = 4.dp))
            }
        }
        Label("What it looks like while you watch (example teams).", size = 11.sp, color = Theme.muted, maxLines = 2)
    }
}

/** A basketball court seen from the stands, in faint lines. */
private fun DrawScope.court() {
    val w = size.width
    val h = size.height
    val line = Stroke(width = 1.5.dp.toPx())
    val white = Color.White.copy(alpha = 0.22f)
    val floor = Path().apply {
        moveTo(w * 0.20f, h * 0.48f); lineTo(w * 0.80f, h * 0.48f); lineTo(w * 1.02f, h * 1.02f); lineTo(-w * 0.02f, h * 1.02f); close()
    }
    drawPath(floor, Color(0xFFB9763F).copy(alpha = 0.38f))
    drawPath(floor, white, style = line)
    drawLine(white, Offset(w * 0.5f, h * 0.48f), Offset(w * 0.5f, h), line.width)
    drawOval(white, Offset(w * 0.40f, h * 0.65f), Size(w * 0.20f, h * 0.18f), style = line)
    drawArc(white, -90f, 180f, false, Offset(w * 0.02f, h * 0.60f), Size(w * 0.24f, h * 0.30f), style = line)
    drawArc(white, 90f, 180f, false, Offset(w * 0.74f, h * 0.60f), Size(w * 0.24f, h * 0.30f), style = line)
    // The ball.
    drawCircle(Color(0xFFE8853A), h * 0.028f, Offset(w * 0.56f, h * 0.58f))
}
