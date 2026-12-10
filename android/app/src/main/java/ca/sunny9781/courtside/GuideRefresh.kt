package ca.sunny9781.courtside

import android.content.Context
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * 3.63 (Sunny 2026-12-10): when the guide downloads, instead of fixed times every 6 hours.
 *
 * 1. By how much guide is left: a full download when most channels have under 3 hours of listings left (5 hours while
 *    nothing plays, so it's usually done quietly before it's needed), when there's none, or when it's a day old.
 * 2. Cheap checks: every hour the provider is asked "has the guide file changed since?" (If-None-Match /
 *    If-Modified-Since). Unchanged = nothing downloaded. Providers whose guide has no ETag or Last-Modified can't be
 *    asked, so for them only rule 1 applies (gaps are filled per channel, AppModel.fillGuideGaps).
 * 3. In the background (GuideWorker): the same rules while the app is closed, so opening it finds a fresh guide.
 *
 * The app and the background job share [lock], so the guide is never downloaded twice at once.
 */
object GuideRefresh {
    /** How far ahead the guide is kept (was 9 hours with the fixed times). */
    const val AHEAD = 12 * 3600_000L
    private const val LOW = 3 * 3600_000L
    private const val LOW_IDLE = 5 * 3600_000L
    private const val CHECK_EVERY = 3600_000L
    private const val MAX_AGE = 24 * 3600_000L

    val lock = Mutex()

    /** The app is on screen: it does its own checks, so the background job leaves it alone. */
    @Volatile var appInFront = false

    enum class Action { NONE, CHECK, DOWNLOAD }

    /** What's known about the saved guide's download: whose it is, when, and the provider's ETag / Last-Modified. */
    data class Meta(val owner: String, val savedAt: Long, val checkedAt: Long, val etag: String?, val lastModified: String?,
                    val guideEnd: Long = 0L) {
        val canCheck get() = etag != null || lastModified != null
    }

    private fun prefs(context: Context) = context.getSharedPreferences("guide-refresh", Context.MODE_PRIVATE)

    fun meta(context: Context): Meta? {
        val p = prefs(context)
        val owner = p.getString("owner", null) ?: return null
        return Meta(owner, p.getLong("savedAt", 0L), p.getLong("checkedAt", 0L), p.getString("etag", null),
            p.getString("lastModified", null), p.getLong("guideEnd", 0L))
    }

    private fun save(context: Context, m: Meta) {
        prefs(context).edit().putString("owner", m.owner).putLong("savedAt", m.savedAt).putLong("checkedAt", m.checkedAt)
            .putString("etag", m.etag).putString("lastModified", m.lastModified).putLong("guideEnd", m.guideEnd).apply()
    }

    fun clear(context: Context) = prefs(context).edit().clear().apply()

    fun owner(creds: Credentials) = M3U.stableId(creds.server + "|" + creds.username + "|" + (creds.guide ?: "")).toString()

    /** When most channels' guide runs out: the median of their last programme's end. */
    fun end(g: Map<String, List<Programme>>): Long {
        val ends = g.values.mapNotNull { it.lastOrNull()?.end }.sorted()
        return if (ends.isEmpty()) 0L else ends[ends.size / 2]
    }

    /**
     * What to do now. `idle`: nothing plays (or the app is closed), so a download that's coming up anyway can happen
     * now, quietly.
     */
    fun action(context: Context, creds: Credentials, guideEnd: Long, empty: Boolean, idle: Boolean,
               now: Long = System.currentTimeMillis()): Action {
        // Before 3.63 there was no record: the saved guide's file time stands in, with no ETag to check against.
        val m = meta(context)?.takeIf { it.owner == owner(creds) }
            ?: Meta(owner(creds), Cache.guideSavedAt(context), 0L, null, null)
        // 3.66: providers with a short guide window (< 3–5h) or no matching IDs shouldn't re-download every 15 min.
        if (m.savedAt > 0L && now - m.savedAt < CHECK_EVERY) return Action.NONE
        if (empty) return Action.DOWNLOAD
        if (guideEnd - now < (if (idle) LOW_IDLE else LOW)) return Action.DOWNLOAD
        if (now - m.savedAt > MAX_AGE) return Action.DOWNLOAD
        if (m.canCheck && now - maxOf(m.checkedAt, m.savedAt) >= CHECK_EVERY) return Action.CHECK
        return Action.NONE
    }

    sealed class Result {
        object Unchanged : Result()
        class Fresh(val guide: Map<String, List<Programme>>) : Result()
    }

    /**
     * Downloads the guide (CHECK: only if it changed since the last one) and saves it with its ETag / Last-Modified.
     * Throws what the download throws.
     */
    suspend fun fetch(context: Context, creds: Credentials, wanted: Set<String>, action: Action,
                      progress: (read: Long, total: Long) -> Unit = { _, _ -> }): Result = lock.withLock {
        val now = System.currentTimeMillis()
        val owner = owner(creds)
        val m = meta(context)?.takeIf { it.owner == owner }
        // Another download (the app or the background job) may have finished while this one waited for the lock.
        if (action == Action.CHECK && m != null && now - maxOf(m.checkedAt, m.savedAt) < CHECK_EVERY) return Result.Unchanged
        if (action == Action.DOWNLOAD && m != null && now - m.savedAt < 120_000L) return Result.Fresh(Cache.loadGuide(context))
        val conditional = action == Action.CHECK && m != null && m.canCheck
        val got = XtreamClient(creds).guide(wanted, now - 3600_000L, now + AHEAD,
            etag = if (conditional) m?.etag else null, lastModified = if (conditional) m?.lastModified else null, progress = progress)
        if (got == null) {
            ConnLog.add("Guide unchanged on the provider: nothing downloaded")
            save(context, (m ?: Meta(owner, Cache.guideSavedAt(context), 0L, null, null)).copy(checkedAt = now))
            return Result.Unchanged
        }
        Cache.saveGuide(context, got.guide)
        save(context, Meta(owner, now, now, got.etag, got.lastModified, end(got.guide)))
        Result.Fresh(got.guide)
    }

    /**
     * The new guide with the old one's lists kept where a channel's programmes didn't change, so those rows (and their
     * worked-out title words) stay as they are. Null when nothing changed at all.
     */
    fun merged(old: Map<String, List<Programme>>, fresh: Map<String, List<Programme>>): Map<String, List<Programme>>? {
        var same = old.size == fresh.size
        val out = HashMap<String, List<Programme>>(fresh.size)
        for ((id, list) in fresh) {
            val before = old[id]
            if (before != null && before == list) out[id] = before else { out[id] = list; same = false }
        }
        return if (same) null else out
    }
}
