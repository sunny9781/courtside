package ca.sunny9781.courtside

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat

/** A game you asked to be told about when it starts. */
data class GameAlert(val id: String, val start: Long, val title: String, val league: String)

/**
 * 3.171 (Sunny): game-start alerts, free. Kept on this device. While the app is open a banner comes up (every
 * device). Phones and tablets also get a notification when it's closed; TVs don't show Android notifications.
 */
object GameAlerts {
    private fun prefs(context: Context) = context.getSharedPreferences("courtside", Context.MODE_PRIVATE)

    fun load(context: Context): List<GameAlert> = (prefs(context).getStringSet("gameAlerts", null) ?: emptySet()).mapNotNull {
        val p = it.split('\t')
        if (p.size < 4) null else p[1].toLongOrNull()?.let { start -> GameAlert(p[0], start, p[2], p[3]) }
    }

    fun save(context: Context, alerts: List<GameAlert>) {
        prefs(context).edit().putStringSet("gameAlerts",
            alerts.map { "${it.id}\t${it.start}\t${it.title.replace('\t', ' ')}\t${it.league}" }.toSet()).apply()
    }

    private fun alarm(context: Context, alert: GameAlert): PendingIntent {
        val intent = Intent(context, GameAlertReceiver::class.java).setData(Uri.parse("courtside://game/${alert.id}"))
            .putExtra("title", alert.title).putExtra("league", alert.league)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        return PendingIntent.getBroadcast(context, 0, intent, flags)
    }

    /** Phones only: wakes the app at the start time (within a few minutes if the phone is dozing). */
    fun schedule(context: Context, alert: GameAlert) {
        if (Device.tv || alert.start <= System.currentTimeMillis()) return
        val manager = context.getSystemService(AlarmManager::class.java) ?: return
        manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, alert.start, alarm(context, alert))
    }

    fun cancel(context: Context, alert: GameAlert) {
        context.getSystemService(AlarmManager::class.java)?.cancel(alarm(context, alert))
    }
}

/** Posts the phone notification, and sets the alarms again after a restart (Android forgets them). */
class GameAlertReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Tr.init(context)
        if (intent.action == Intent.ACTION_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            val tv = context.packageManager.hasSystemFeature("android.software.leanback")
            if (!tv) GameAlerts.load(context).forEach { GameAlerts.schedule(context, it) }
            return
        }
        val link = intent.data ?: return
        // App on screen: its own banner says it.
        if (GuideRefresh.appInFront) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (Build.VERSION.SDK_INT >= 26) manager.createNotificationChannel(
            NotificationChannel("games", Tr.tr("Game start alerts"), NotificationManager.IMPORTANCE_HIGH))
        val open = PendingIntent.getActivity(context, 0,
            Intent(Intent.ACTION_VIEW, link, context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val id = link.lastPathSegment.orEmpty()
        val notification = NotificationCompat.Builder(context, "games")
            .setSmallIcon(R.drawable.ic_alert)
            .setContentTitle(intent.getStringExtra("title").orEmpty())
            .setContentText(Tr.tr("${intent.getStringExtra("league").orEmpty()} · Starting now"))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(open)
            .build()
        // Notifications switched off: the system throws the post away (or refuses it); nothing else to do.
        runCatching { manager.notify(id.hashCode(), notification) }
        GameAlerts.save(context, GameAlerts.load(context).filterNot { it.id == id })
    }
}
