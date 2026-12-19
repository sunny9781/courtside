package ca.sunny9781.courtside

import android.content.Context

/**
 * TipoffTV (Google Play): Play installs updates, so the app never checks for or installs one itself. Same shape as
 * Courtside's Updater (src/sideload) so the shared screens build; nothing here ever shows an update.
 */
object Updater {
    val readyVersion: String? = null
    val checking = false
    val message: String? = null
    val status: String? = null
    val downloading: String? = null
    val downloadProgress: Float? = null
    val availableVersion: String? = null
    val opening = false
    @Volatile var inFront = false

    @Suppress("UNUSED_PARAMETER")
    suspend fun check(context: Context, userInitiated: Boolean = false, download: Boolean = true) {}
    @Suppress("UNUSED_PARAMETER")
    fun installNow(context: Context) {}
    @Suppress("UNUSED_PARAMETER")
    fun afterInstall(context: Context) {}
}
