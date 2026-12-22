package ca.sunny9781.courtside

import android.app.Activity
import android.content.Context

/**
 * Courtside (sideload) has no Google Play and no paywall: Premium never locks here (`Premium.enforcing` needs the
 * Play build). Same shape as TipoffTV's Billing (src/play) so the shared screens build; nothing here ever buys.
 */
object Billing {
    const val available = false
    val plans: List<Premium.Plan> = emptyList()
    val message: String? = null
    var missing: String? = null
    val busy = false

    @Suppress("UNUSED_PARAMETER")
    fun start(context: Context) {}
    @Suppress("UNUSED_PARAMETER")
    fun buy(activity: Activity, plan: Premium.Plan) {}
    @Suppress("UNUSED_PARAMETER")
    fun restore(asked: Boolean = false) {}
    @Suppress("UNUSED_PARAMETER")
    fun manageUrl(packageName: String): String = "https://play.google.com/store/account/subscriptions"
}
