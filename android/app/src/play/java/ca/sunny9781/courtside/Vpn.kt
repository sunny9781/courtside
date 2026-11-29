package ca.sunny9781.courtside

import android.app.Activity
import android.content.Intent

/**
 * TipoffTV (Google Play) has no built-in VPN: Play only allows VPN code in apps whose main purpose is a VPN. Same
 * shape as Courtside's Vpn (src/sideload) so the shared code builds; it's always off and never blocks the provider.
 */
object Vpn {
    enum class State { OFF, CONNECTING, ON, FAILED }

    val state = State.OFF
    val detail = ""
    var askPermission: ((Intent) -> Unit)? = null

    @Suppress("UNUSED_PARAMETER")
    fun attach(context: android.content.Context) {}
    @Suppress("UNUSED_PARAMETER")
    fun start(activity: Activity) {}
    fun stop() {}
    val wanted = false
    val blocked = false
    @Suppress("UNUSED_PARAMETER")
    fun check(text: String): String? = "This app doesn't have a VPN."
    @Suppress("UNUSED_PARAMETER")
    fun server(text: String) = ""
    @Suppress("UNUSED_PARAMETER")
    fun permissionAnswered(ok: Boolean) {}
    suspend fun ready() = true
    suspend fun require() {}
}
