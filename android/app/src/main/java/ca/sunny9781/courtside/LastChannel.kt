package ca.sunny9781.courtside

import android.content.Context
import java.util.Calendar

/**
 * 3.170 (Sunny): TVs open straight on the channel you watched last, like a cable box, but not "the next day". The
 * day turns over at 5 AM (this TV's clock), and anything watched in the last 4 hours counts too, so watching across
 * midnight or across 5 AM still carries on. java.util only: Fire OS 6 has no java.time.
 */
object LastChannel {
    private const val RECENT = 4 * 3_600_000L

    private fun prefs(context: Context) = context.getSharedPreferences("courtside", Context.MODE_PRIVATE)

    // A fingerprint, not the address itself: an M3U address holds the login.
    private fun account(c: Credentials) = java.security.MessageDigest.getInstance("SHA-256")
        .digest((c.server + "|" + c.username).toByteArray()).joinToString("") { "%02x".format(it) }

    fun save(context: Context, creds: Credentials, channelId: Int) {
        prefs(context).edit().putString("lastLiveAccount", account(creds)).putInt("lastLiveChannel", channelId)
            .putLong("lastLiveAt", System.currentTimeMillis()).apply()
    }

    /** A film or episode was started after it: the last thing watched isn't a channel any more. */
    fun forget(context: Context) = prefs(context).edit().remove("lastLiveChannel").apply()

    /** The channel to open, or null (none, another account, or watched on an earlier day). */
    fun due(context: Context, creds: Credentials): Int? {
        val p = prefs(context)
        if (!p.contains("lastLiveChannel") || p.getString("lastLiveAccount", "") != account(creds)) return null
        val then = p.getLong("lastLiveAt", 0L)
        val now = System.currentTimeMillis()
        if (now - then >= RECENT && day(then) != day(now)) return null
        return p.getInt("lastLiveChannel", 0)
    }

    private fun day(time: Long): Int {
        val c = Calendar.getInstance()
        c.timeInMillis = time
        c.add(Calendar.HOUR_OF_DAY, -5)
        return c.get(Calendar.YEAR) * 1000 + c.get(Calendar.DAY_OF_YEAR)
    }

    /** Set while a channel is opening by itself. Still set at the next start = the app closed on it, so don't retry. */
    fun opening(context: Context): Boolean = prefs(context).getBoolean("openingLast", false)
    fun setOpening(context: Context, on: Boolean) {
        // commit, not apply: it has to be on disk before a channel that could close the app starts.
        prefs(context).edit().putBoolean("openingLast", on).commit()
    }
}
