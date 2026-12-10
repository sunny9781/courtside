package ca.sunny9781.courtside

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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Icon

/**
 * Clutch Alert (3.64, Sunny): a small banner in a corner while you watch, when another game in a favourite sport is
 * close near the end. Not in the way: it goes by itself after 20 seconds. TV full screen: OK switches to that game
 * (the remote's OK otherwise opens the recent-streams strip). Phones: Watch, or ✕.
 * On a TV page with the mini player, it only tells you (the game is on Sports).
 */
@Composable
fun ClutchBanner(model: AppModel, tv: Boolean, fullScreen: Boolean, modifier: Modifier = Modifier) {
    val g = model.clutch ?: return
    val score = "${g.away.abbr.ifEmpty { g.away.shortName }} ${g.away.score} – ${g.home.score} ${g.home.abbr.ifEmpty { g.home.shortName }}"
    val shape = RoundedCornerShape(14.dp)
    Row(modifier.widthIn(max = 420.dp).clip(shape).background(Color.Black.copy(alpha = 0.82f))
        .border(1.dp, Theme.accent.copy(alpha = 0.7f), shape)
        .then(if (tv) Modifier else Modifier.clickable { model.watchClutch() })
        .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(Icons.Filled.Whatshot, null, tint = Theme.accent, modifier = Modifier.size(20.dp))
        Column(Modifier.weight(1f, fill = false), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Label("CLUTCH ALERT · ${g.league.label}", size = 10.sp, weight = FontWeight.Bold, color = Theme.accent)
            Label(score, size = 15.sp, weight = FontWeight.Bold, maxLines = 1)
            Label(g.statusText, size = 11.sp, color = Theme.soft, maxLines = 1)
        }
        if (tv) Label(if (fullScreen) "OK to watch" else "On Sports", size = 11.sp, weight = FontWeight.SemiBold,
            color = Theme.text, modifier = Modifier.clip(RoundedCornerShape(10.dp)).background(Theme.raised)
                .padding(horizontal = 10.dp, vertical = 5.dp))
        else {
            Label("Watch", size = 13.sp, weight = FontWeight.Bold, color = Theme.onAccent,
                modifier = Modifier.clip(RoundedCornerShape(12.dp)).background(Theme.accent)
                    .clickable { model.watchClutch() }.padding(horizontal = 12.dp, vertical = 6.dp))
            Icon(Icons.Filled.Close, "Dismiss", tint = Theme.muted,
                modifier = Modifier.size(28.dp).clip(RoundedCornerShape(14.dp)).clickable { model.dismissClutch() }.padding(5.dp))
        }
    }
}
