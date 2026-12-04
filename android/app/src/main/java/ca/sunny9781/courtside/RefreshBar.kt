package ca.sunny9781.courtside

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.roundToInt

/** What a channel or guide refresh is doing, for the bar along the bottom of the screen (2.94, all apps, Sunny). */
data class RefreshState(val label: String, val fraction: Float?)

fun AppModel.refreshState(): RefreshState? = when {
    downloadingChannels -> RefreshState("Refreshing channels…", null)
    guideLoading -> guideProgress?.let { RefreshState("Refreshing EPG · ${(it * 100).toInt()}%", it) }
        ?: RefreshState(if (guideMegabytes > 0) "Refreshing EPG · $guideMegabytes MB" else "Refreshing EPG…", null)
    else -> null
}

/**
 * A thin line across the full width: orange fills it as the guide comes in. When the provider doesn't say how big the
 * guide is (or while channels download), an orange piece slides along it instead. The slide moves only the drawn
 * piece (no recomposition per frame), so it's light on a Chromecast.
 */
@Composable
fun RefreshBar(fraction: Float?, modifier: Modifier = Modifier, height: Dp = 3.dp) {
    BoxWithConstraints(modifier.fillMaxWidth().height(height).background(Theme.raised)) {
        if (fraction != null) {
            val shown by animateFloatAsState(fraction.coerceIn(0f, 1f), label = "refresh")
            Box(Modifier.fillMaxWidth(shown).fillMaxHeight().background(Theme.accent))
        } else {
            val width = constraints.maxWidth
            val slide = rememberInfiniteTransition(label = "refresh")
            val x by slide.animateFloat(-0.3f, 1f, infiniteRepeatable(tween(1500, easing = LinearEasing)), label = "x")
            Box(Modifier.offset { IntOffset((x * width).roundToInt(), 0) }.fillMaxWidth(0.3f).fillMaxHeight()
                .background(Theme.accent))
        }
    }
}

/**
 * While channels or the guide refresh: the bar along the very bottom, and (when `showLabel`) what it's doing at its
 * right end, just above it. Nothing otherwise.
 */
@Composable
fun RefreshStrip(model: AppModel, modifier: Modifier = Modifier, showLabel: Boolean = true,
                 labelSize: TextUnit = 12.sp, barHeight: Dp = 3.dp) {
    val state = model.refreshState() ?: return
    Column(modifier.fillMaxWidth(), horizontalAlignment = Alignment.End) {
        if (showLabel) {
            Box(Modifier.padding(end = 12.dp, bottom = 4.dp).clip(RoundedCornerShape(50))
                .background(Theme.bg.copy(alpha = 0.88f)).padding(horizontal = 9.dp, vertical = 3.dp)) {
                Label(state.label, size = labelSize, color = Theme.soft)
            }
        }
        RefreshBar(state.fraction, height = barHeight)
    }
}
