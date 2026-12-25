package ca.sunny9781.courtside

import androidx.compose.ui.graphics.Brush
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
    // 3.171: a game you asked about is starting; it takes the banner's place until watched or dismissed.
    val alert = model.startAlert
    if (alert != null) {
        BannerShell(model, tv, fullScreen, modifier, "STARTING NOW · ${alert.league}", alert.title,
            if (tv && fullScreen) "OK to watch" else "The game you asked about")
        return
    }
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
    BannerShell(model, tv, fullScreen, modifier, "CLUTCH ALERT · ${g.league.label}", score, g.statusText)
}

/** The banner itself, for Clutch Alert and game-start alerts. */
@Composable
private fun BannerShell(model: AppModel, tv: Boolean, fullScreen: Boolean, modifier: Modifier, heading: String, main: String, detail: String) {
    val shape = RoundedCornerShape(14.dp)
    // 3.124 (Sunny): the app's raised panel colour with an orange-to-pink edge (it was plain black with a thin orange line).
    Row(modifier.widthIn(max = 460.dp).clip(shape).background(Color(0xF7241F3A))
        .border(1.5.dp, androidx.compose.ui.graphics.Brush.horizontalGradient(listOf(Theme.accent, Theme.accentPink)), shape)
        .then(if (tv) Modifier else Modifier.clickable { model.watchBanner() })
        .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(Icons.Filled.Whatshot, null, tint = Theme.accent, modifier = Modifier.size(20.dp))
        Column(Modifier.weight(1f, fill = false), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Label(heading, size = 10.sp, weight = FontWeight.Bold, color = Theme.accent)
            Label(main, size = 15.sp, weight = FontWeight.Bold, maxLines = 1)
            Label(detail, size = 11.sp, color = Theme.soft, maxLines = 1)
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
            TvButton(onClick = { model.watchBanner() }, shape = RoundedCornerShape(10.dp), background = Theme.raised) { focused ->
                Label("Watch", size = 11.sp, weight = FontWeight.Bold,
                    color = if (focused) Theme.bg else Theme.text,
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp))
            }
            TvButton(onClick = { model.dismissBanner() }, shape = RoundedCornerShape(13.dp), background = Theme.raised) { focused ->
                Icon(Icons.Filled.Close, "Dismiss",
                    tint = if (focused) Theme.bg else Theme.muted,
                    modifier = Modifier.size(26.dp).padding(5.dp))
            }
        } else {
            Label("Watch", size = 13.sp, weight = FontWeight.Bold, color = Theme.onAccent,
                modifier = Modifier.clip(RoundedCornerShape(12.dp)).background(Theme.accent)
                    .clickable { model.watchBanner() }.padding(horizontal = 12.dp, vertical = 6.dp))
            Icon(Icons.Filled.Close, "Dismiss", tint = Theme.muted,
                modifier = Modifier.size(28.dp).clip(RoundedCornerShape(14.dp)).clickable { model.dismissBanner() }.padding(5.dp))
        }
    }
}
