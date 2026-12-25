package ca.sunny9781.courtside

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import kotlinx.coroutines.delay
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/*
 * Start over and catch-up (3.172, Sunny): for channels the provider keeps an archive of (`tv_archive` in its channel
 * list, so Xtream logins only). The show on now can be watched from its start, and earlier ones from the saved days.
 */

/** What a channel's archive holds, newest first, and the provider's own time zone (its addresses are written in it). */
class Archive(val programmes: List<Programme>, val zone: String)

/** The list that's open: `archive` is null while it loads. */
class CatchupState(val channel: Channel, val archive: Archive? = null, val error: String? = null)

/** The provider's address for a saved programme. Contains the login: never log it. */
internal fun timeshiftPath(start: Long, minutes: Long, zone: String): String {
    val format = SimpleDateFormat("yyyy-MM-dd:HH-mm", Locale.US)
    if (zone.isNotEmpty()) format.timeZone = TimeZone.getTimeZone(zone)
    return "$minutes/${format.format(Date(start))}"
}

@Composable
fun CatchupDialog(model: AppModel) {
    val state = model.catchup ?: return
    val first = remember { FocusRequester() }
    // Opened from a held Select button: its release mustn't pick the first show.
    var armed by remember(state.channel.id) { mutableStateOf(false) }
    LaunchedEffect(state.channel.id) { delay(900); armed = true }
    Dialog(onDismissRequest = { model.closeCatchup() }) {
        Column(Modifier.width(420.dp).heightIn(max = 520.dp).background(Theme.card, RoundedCornerShape(14.dp)).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Label(state.channel.name, size = 15.sp, weight = FontWeight.Bold, maxLines = 1, translate = false)
            val shows = state.archive?.programmes.orEmpty()
            if (shows.isEmpty()) {
                Label(state.error ?: if (state.archive == null) "Loading…" else "The provider has nothing saved for this channel right now.",
                    size = 13.sp, color = Theme.soft, maxLines = 3)
                TvButton(onClick = { model.closeCatchup() }, focusedScale = 1f,
                    modifier = Modifier.fillMaxWidth().focusRequester(first)) { focused ->
                    Label("Close", size = 14.sp, color = if (focused) Theme.bg else Theme.soft, modifier = Modifier.padding(10.dp))
                }
            } else LazyColumn(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                items(shows) { show ->
                    val now = System.currentTimeMillis()
                    val on = show.start <= now && show.end > now
                    TvButton(onClick = { if (armed) model.playCatchup(show) }, focusedScale = 1f,
                        modifier = Modifier.fillMaxWidth().then(if (show === shows.first()) Modifier.focusRequester(first) else Modifier)) { focused ->
                        Column(Modifier.padding(horizontal = 10.dp, vertical = 7.dp)) {
                            Label(show.title, size = 14.sp, weight = FontWeight.SemiBold,
                                color = if (focused) Theme.bg else Theme.text, maxLines = 1, translate = false)
                            val time = SimpleDateFormat("EEE h:mm a", Locale.getDefault()).format(Date(show.start))
                            Label(if (on) "On now · Start over from $time" else time, size = 11.sp,
                                color = if (focused) Theme.bg else if (on) Theme.accent else Theme.muted)
                        }
                    }
                }
            }
        }
    }
    LaunchedEffect(state.channel.id, state.archive, state.error) { delay(80); runCatching { first.requestFocus() } }
}
