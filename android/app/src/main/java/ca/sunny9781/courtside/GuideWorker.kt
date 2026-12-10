package ca.sunny9781.courtside

import android.content.Context
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import java.util.concurrent.TimeUnit

/**
 * 3.63: the guide kept fresh while the app is closed (overnight, or while the TV is on another app), so opening it
 * finds today's listings. Every 2 hours or so (Android picks the moment, only with a network), it follows the same
 * rules as the app (GuideRefresh): usually nothing, or a one-request "has it changed?" check; a full download only
 * when the saved guide is running low. Nothing plays then (leaving the app stops the stream), and while the app is on
 * screen it skips, since the app checks for itself. The app reads the new guide when it comes back.
 */
class GuideWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        if (GuideRefresh.appInFront) return Result.success()
        val context = applicationContext
        val creds = Prefs.loadCredentials(context) ?: return Result.success()
        if (Demo.on(creds)) return Result.success()
        val live = Cache.loadLive(context)?.takeIf { it.server == creds.server + "|" + creds.username } ?: return Result.success()
        val wanted = live.channels.mapNotNull { it.epgId.ifEmpty { null } }.toSet()
        if (wanted.isEmpty()) return Result.success()
        val saved = Cache.loadGuide(context)
        val action = GuideRefresh.action(context, creds, GuideRefresh.end(saved), saved.isEmpty(), idle = true)
        if (action == GuideRefresh.Action.NONE) return Result.success()
        return runCatching {
            ConnLog.add(if (action == GuideRefresh.Action.CHECK) "Background: checking the guide" else "Background: downloading the guide")
            GuideRefresh.fetch(context, creds, wanted, action) { _, _ ->
                // The app came to the front mid-download: it takes over (its own check sees what's due).
                if (isStopped) throw java.io.InterruptedIOException("stopped")
            }
            Result.success()
        }.getOrElse { Result.success() }   // tried again next time; no retries piling up
    }

    companion object {
        fun schedule(context: Context) {
            val request = PeriodicWorkRequestBuilder<GuideWorker>(2, TimeUnit.HOURS, 30, TimeUnit.MINUTES)
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).setRequiresBatteryNotLow(true).build())
                .build()
            runCatching {
                WorkManager.getInstance(context).enqueueUniquePeriodicWork("guide", ExistingPeriodicWorkPolicy.KEEP, request)
            }
        }
    }
}
