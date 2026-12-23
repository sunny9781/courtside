package ca.sunny9781.courtside

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay

/**
 * 3.64 (Sunny): the parental PIN (0000 until it's changed). Locked channels ask for it (3.157); Change PIN asks
 * for the current one, then the new one. A number pad that works with the remote (or its number keys) and by touch.
 */
@Composable
fun PinDialog(title: String, detail: String? = null, dismiss: () -> Unit, entered: (String) -> String?) {
    var digits by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    val first = remember { FocusRequester() }
    fun add(d: Char) {
        if (digits.length >= 4) return
        digits += d
        error = null
        if (digits.length == 4) {
            // `entered` returns an error to show (and the dots clear), or null when it's done.
            val e = entered(digits)
            digits = ""
            if (e != null) error = e
        }
    }
    androidx.compose.ui.window.Dialog(onDismissRequest = dismiss) {
        Column(Modifier.width(300.dp).background(Theme.card, RoundedCornerShape(14.dp)).padding(18.dp)
            .onPreviewKeyEvent { e ->
                val code = e.nativeKeyEvent.keyCode
                if (code in android.view.KeyEvent.KEYCODE_0..android.view.KeyEvent.KEYCODE_9) {
                    if (e.type == KeyEventType.KeyDown) add('0' + (code - android.view.KeyEvent.KEYCODE_0))
                    true
                } else false
            },
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Label(title, size = 16.sp, weight = FontWeight.Bold)
            if (detail != null) Label(detail, size = 11.sp, color = Theme.muted, maxLines = 3)
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), modifier = Modifier.padding(vertical = 4.dp)) {
                repeat(4) { i ->
                    Box(Modifier.size(14.dp).background(if (i < digits.length) Theme.accent else Theme.raised, RoundedCornerShape(7.dp)))
                }
            }
            Label(error ?: " ", size = 12.sp, color = Theme.losing)
            val rows = listOf("123", "456", "789", "<0x")
            for (row in rows) Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                for (key in row) {
                    val text = when (key) { '<' -> "Delete"; 'x' -> "Cancel"; else -> key.toString() }
                    TvButton(onClick = {
                        when (key) {
                            '<' -> digits = digits.dropLast(1)
                            'x' -> dismiss()
                            else -> add(key)
                        }
                    }, background = Theme.raised, shape = RoundedCornerShape(10.dp),
                        modifier = Modifier.width(76.dp).height(44.dp).then(if (key == '1') Modifier.focusRequester(first) else Modifier)) { focused ->
                        Box(Modifier.fillMaxWidth().height(44.dp), contentAlignment = Alignment.Center) {
                            Label(text, size = if (key.isDigit()) 18.sp else 12.sp, weight = FontWeight.SemiBold,
                                color = if (focused) Theme.bg else Theme.text)
                        }
                    }
                }
            }
            Spacer(Modifier.height(2.dp))
        }
    }
    LaunchedEffect(Unit) { delay(50); runCatching { first.requestFocus() } }
}

/** 3.157: asked when something locked is opened or unlocked, once until the app is left. */
@Composable
fun PinQuestion(model: AppModel) {
    if (model.lock.asking == null) return
    PinDialog("Parental PIN", if (model.settings.parentalPin == "0000") "This is locked. The PIN is 0000 until you change it in Settings › Hide & Lock." else "This is locked.",
        dismiss = { model.lock.cancel() }) { pin ->
        if (pin == model.settings.parentalPin) { model.lock.right(); null } else "Wrong PIN"
    }
}

/** What the Parental PIN switch and Change PIN need: which dialog is open. */
enum class PinStep { TURN_OFF, CHECK_OLD, NEW }

/**
 * The PIN dialogs for Settings › Hide & Lock: TURN_OFF switches the lock off once the PIN is right; CHECK_OLD then NEW
 * changes the PIN. `set` moves to the next step (null closes).
 */
@Composable
fun ParentalPinFlow(model: AppModel, step: PinStep?, set: (PinStep?) -> Unit) {
    val hint = if (model.settings.parentalPin == "0000") "It's 0000 until you change it." else null
    when (step) {
        null -> {}
        PinStep.TURN_OFF -> PinDialog("Parental PIN", "Enter the PIN to turn it off." + (hint?.let { " $it" } ?: ""), dismiss = { set(null) }) { pin ->
            if (pin == model.settings.parentalPin) { model.setPinLock(false); set(null); null } else "Wrong PIN"
        }
        PinStep.CHECK_OLD -> PinDialog("Current PIN", hint, dismiss = { set(null) }) { pin ->
            if (pin == model.settings.parentalPin) { set(PinStep.NEW); null } else "Wrong PIN"
        }
        PinStep.NEW -> PinDialog("New PIN", "Four digits.", dismiss = { set(null) }) { pin ->
            model.settings.parentalPin = pin
            model.notice = "Parental PIN changed"
            set(null)
            null
        }
    }
}
