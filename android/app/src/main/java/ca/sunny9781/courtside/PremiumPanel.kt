package ca.sunny9781.courtside

import android.app.Activity
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Lock
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import androidx.tv.material3.Icon
import kotlinx.coroutines.delay

/**
 * The one Premium panel (3.110), for TVs (remote) and phones (touch). Opens when a locked feature is used, or from
 * Settings. Shows what Premium includes, Play's prices with their renewal period and any free trial, that
 * subscriptions renew until cancelled and how to cancel, and buttons to subscribe, buy lifetime, restore and manage.
 * Never opens while the locks are off (`Premium.LOCKS_ON` false).
 */
@Composable
fun PremiumPanel() {
    if (!Premium.panelOpen) return
    val context = LocalContext.current
    val first = remember { FocusRequester() }
    val feature = Premium.panelFeature
    val owned = Premium.owned
    val plans = Billing.plans.ifEmpty { Premium.fallbackPlans }
    val buyable = Billing.available && Billing.plans.isNotEmpty() && !Billing.busy
    // Prices are asked for again too (3.161), in case one didn't come the first time.
    LaunchedEffect(Unit) { Billing.start(context) }
    // A purchase that goes through closes the panel by itself.
    LaunchedEffect(owned) { if (owned && feature != null) Premium.close() }

    androidx.compose.ui.window.Dialog(onDismissRequest = { Premium.close() },
        properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Column(Modifier.width(if (Device.tv) 560.dp else 360.dp).heightIn(max = if (Device.tv) 520.dp else 640.dp)
            .background(Theme.card, RoundedCornerShape(16.dp)).verticalScroll(rememberScrollState()).padding(if (Device.tv) 15.dp else 20.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Filled.Lock, null, tint = Theme.accent, modifier = Modifier.size(18.dp))
                Label("${BuildConfig.APP_NAME} Premium", size = 18.sp, weight = FontWeight.Bold)
            }
            if (feature != null) {
                Label("${feature.title} is part of Premium.", size = 14.sp, weight = FontWeight.SemiBold, color = Theme.accent, maxLines = 2)
                Label(feature.why, size = 12.sp, color = Theme.soft, maxLines = 3)
            }
            if (owned) {
                Label("Premium is on. Thank you!", size = 14.sp, weight = FontWeight.SemiBold, maxLines = 2)
                if (Device.tv) Label("To manage or cancel a subscription, use your phone or computer: $MANAGE_ELSEWHERE Lifetime never renews, so there's nothing to cancel.",
                    size = 12.sp, color = Theme.soft, maxLines = 5)
            } else {
                Label("Premium adds: " + Premium.Feature.values().joinToString(" · ") { it.title }, size = 12.sp, color = Theme.soft, maxLines = 6)
                plans.forEachIndexed { i, plan ->
                    PanelButton(planTitle(plan), planDetail(plan), strong = i == 0, enabled = buyable,
                        modifier = if (i == 0) Modifier.focusRequester(first) else Modifier) {
                        (context as? Activity)?.let { Billing.buy(it, plan) }
                    }
                }
                Label(terms(plans), size = 10.sp, color = Theme.muted, maxLines = 10)
            }
            if (!owned) Billing.missing?.let { Label(it, size = 11.sp, color = Theme.losing, maxLines = 3) }
            Billing.message?.let { Label(it, size = 12.sp, color = Theme.losing, maxLines = 3) }
            if (!owned && (!Billing.available || Billing.plans.isEmpty())) Label(
                if (!Billing.available) "Purchases are made in the Google Play version, TipoffTV."
                else if (Billing.message == null && Billing.missing == null) "Loading prices from Google Play…"
                else "Prices above are in US dollars. Google Play shows yours once it can be reached.", size = 11.sp, color = Theme.muted, maxLines = 2)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (!owned) PanelButton("Restore purchases", null, enabled = Billing.available, modifier = Modifier.weight(1f)) { Billing.restore(asked = true) }
                // 3.161 (Sunny): not on TVs. They have no browser or Play page for it, so a Fire TV opened the link in
                // Downloader; the words above say where to do it instead.
                if (!Device.tv) PanelButton("Manage or cancel", null, enabled = true,
                    modifier = Modifier.weight(1f).then(if (owned) Modifier.focusRequester(first) else Modifier)) {
                    runCatching {
                        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(Billing.manageUrl(context.packageName)))
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    }
                }
                PanelButton(if (owned) "Close" else "Not now", null, enabled = true, modifier = Modifier.weight(1f).then(if (owned && Device.tv) Modifier.focusRequester(first) else Modifier)) { Premium.close() }
            }
        }
    }
    LaunchedEffect(Unit) { delay(80); runCatching { first.requestFocus() } }
}

private fun planTitle(plan: Premium.Plan): String = when {
    plan.trial != null -> "${plan.name}: ${plan.trial}, then ${plan.price ?: "–"} a ${plan.per}"
    plan.key == Premium.LIFETIME -> "${plan.name}: ${plan.price ?: "–"}, ${plan.per}"
    else -> "${plan.name}: ${plan.price ?: "–"} a ${plan.per}"
}

private fun planDetail(plan: Premium.Plan): String = when (plan.key) {
    Premium.LIFETIME -> "Pay once, Premium for good. Never renews."
    else -> "Renews every ${plan.per} until you cancel." + if (plan.trial != null) " Cancel during the trial and you pay nothing." else ""
}

/** Where a TV sends you to manage a subscription: the Play Store app on a phone, or its web page on a computer. */
private const val MANAGE_ELSEWHERE = "open the Play Store app, tap your profile picture, then Payments & subscriptions › Subscriptions, " +
    "or go to play.google.com/store/account/subscriptions. Use the same Google account as this TV."

private fun terms(plans: List<Premium.Plan>): String = listOfNotNull(
    "Monthly and yearly are subscriptions charged to your Google Play account. They renew automatically at the price shown until you cancel.",
    if (Device.tv) "Cancel any time in the Play Store on your phone, or at play.google.com/store/account/subscriptions." else
        "Cancel any time in Google Play › Payments & subscriptions › Subscriptions (or with Manage or cancel below).",
    "Premium stays on until the end of the period you paid for.",
    if (plans.any { it.trial != null }) "After a free trial ends, the plan's price is charged unless you cancel before then." else null,
    "Lifetime is a single payment.",
).joinToString(" ") { Tr.tr(it) }

@Composable
private fun PanelButton(title: String, detail: String?, strong: Boolean = false, enabled: Boolean,
                        modifier: Modifier = Modifier, onClick: () -> Unit) {
    TvButton(onClick = { if (enabled) onClick() }, background = if (strong && enabled) Theme.accent else Theme.raised,
        shape = RoundedCornerShape(10.dp), modifier = modifier.fillMaxWidth()) { focused ->
        Column(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 9.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            val colour = when {
                focused -> Theme.bg
                !enabled -> Theme.muted
                strong -> Theme.onAccent
                else -> Theme.text
            }
            Box(Modifier.fillMaxWidth(), contentAlignment = if (detail == null) Alignment.Center else Alignment.CenterStart) {
                Label(title, size = 13.sp, weight = FontWeight.SemiBold, color = colour, maxLines = 2)
            }
            if (detail != null) Label(detail, size = 11.sp, color = colour.copy(alpha = 0.8f), maxLines = 2)
        }
    }
}
