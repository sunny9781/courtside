package ca.sunny9781.courtside

import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import android.os.Build
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.tvprovider.media.tv.PreviewChannel
import androidx.tvprovider.media.tv.PreviewChannelHelper
import androidx.tvprovider.media.tv.PreviewProgram
import androidx.tvprovider.media.tv.TvContractCompat
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import java.text.DateFormat
import java.util.Date
import java.util.concurrent.TimeUnit

/**
 * 3.139 (Sunny): Android TV / Google TV home screen row of games, the same idea as the Apple TV Top Shelf. Not on phones.
 *
 * Which games (like the Top Shelf, 3.51): your favourite sports' games first (live, then still to come, up to 10),
 * then each other sport that has games live right now (up to 6 each, up to 4 sports in all), in the Sports order.
 * Only two-team leagues (no tournaments or races), and sports and leagues you hid in Settings stay out. Nothing live
 * or coming up: one card per sport to jump straight in. Hide scores is respected (scores are dropped as ESPN's list
 * is read, ScoreGate, so the cards never see one). When ESPN is blocked the official NBA/NHL/MLB lists are used
 * (Espn.scheduleDetailed); a league that failed outright shows nothing rather than old scores.
 *
 * A card opens that game's feed screen (courtside://game/nba-401585123, handled by MainActivity / AppModel.openLink).
 * The row is refreshed when the app loads scores, and every 30 minutes or so by HomeChannelWorker while it's closed.
 * No WatchNext entry: that row is for things you're partway through watching, not for scoreboards.
 */
object HomeChannel {
    data class Card(
        val id: String,
        val title: String,
        val description: String,
        val poster: String?,
        val link: String,
        val live: Boolean
    )

    /** Set when the row was just created: MainActivity asks the TV (a one-time prompt) to show it on the home screen. */
    var pendingAsk by mutableStateOf<Long?>(null)

    private const val PREFS = "homechannel"
    private var lastSignature = ""
    private var lastAt = 0L

    // ---- Which games (the same rules as the Apple TV Top Shelf) ----

    fun pick(games: List<Game>, settings: Settings, logos: Map<String, String>): List<Card> {
        val hiddenSports = settings.hiddenSportSet
        val hiddenLeagues = settings.hiddenLeagueSet
        val favs = settings.favoriteSet
        val order = Sport.entries.filter { it !in hiddenSports }
        val usable = games.filter {
            !it.league.isEvent && it.league.path.isNotEmpty() && it.league.id != "cricket" && it.hasSides &&
                it.league.id !in hiddenLeagues && it.league.sport !in hiddenSports && !it.id.startsWith("guide-")
        }
        fun rank(g: Game) = if (g.state == GameState.LIVE) 0 else if (g.state == GameState.UPCOMING) 1 else 2
        fun ordered(list: List<Game>) = list.sortedWith(compareBy({ rank(it) }, { it.start ?: Long.MAX_VALUE }))
        fun ofSport(s: Sport) = usable.filter { it.league.sport == s }

        val picked = mutableListOf<Game>()
        var rows = 0
        val favSports = order.filter { it in favs }
        val favGames = ordered(favSports.flatMap(::ofSport).filter { it.state != GameState.FINISHED })
        if (favGames.isNotEmpty()) { picked += favGames.take(10); rows++ }
        for (sport in order) {
            if (sport in favs) continue
            val live = ordered(ofSport(sport).filter { it.state == GameState.LIVE })
            if (live.isEmpty()) continue
            picked += live.take(6)
            if (++rows == 4) break
        }
        if (picked.isNotEmpty()) return picked.map { card(it, logos) }
        // Nothing live or coming up: a card per sport.
        return order.map { s ->
            Card("sport-${s.name}", s.title, if (s in favs) "Favourite · open in ${BuildConfig.APP_NAME}" else "Open in ${BuildConfig.APP_NAME}",
                null, "courtside://sport/${Uri.encode(s.name)}", false)
        }
    }

    private fun card(g: Game, logos: Map<String, String>): Card {
        val soccer = g.league.sport == Sport.SOCCER
        fun name(t: Team) = t.nickname.ifEmpty { t.shortName.ifEmpty { t.name } }
        val a = g.away; val h = g.home
        val first = if (soccer) h else a
        val second = if (soccer) a else h
        val title = "${name(first)} ${if (soccer) "v" else "at"} ${name(second)}"
        val scores = first.score.isNotEmpty() && second.score.isNotEmpty()
        val time = g.start?.let { DateFormat.getTimeInstance(DateFormat.SHORT).format(Date(it)) } ?: g.statusText
        val state = when (g.state) {
            GameState.UPCOMING -> time
            GameState.LIVE -> "LIVE" + g.statusText.takeIf { it.isNotEmpty() }?.let { " · $it" }.orEmpty()
            GameState.FINISHED -> "Final"
        }
        val score = if (scores && g.state != GameState.UPCOMING) "${name(first)} ${first.score} · ${name(second)} ${second.score} · " else ""
        val logo = (h.logo ?: a.logo)?.let(::sized) ?: logos[g.league.id]
        return Card(g.id, title, "${g.league.name} · $score$state", logo, "courtside://game/${g.id}", g.state == GameState.LIVE)
    }

    /** ESPN's image service at a size that suits a card (the logos are 500 px or more). */
    private fun sized(url: String): String {
        val u = Uri.parse(url)
        return if (u.host == "a.espncdn.com" && u.path != null) "https://a.espncdn.com/combiner/i?img=${u.path}&w=400&h=400" else url
    }

    // ---- Writing the row ----

    /** Games from a fresh scores download (the app, or the background worker). `fromApp`: the TV may be asked to show a new row. */
    fun publish(context: Context, games: List<Game>, logos: Map<String, String>, settings: Settings, fromApp: Boolean) {
        if (Build.VERSION.SDK_INT < 26 || !Device.isTv(context)) return
        runCatching {
            val cards = pick(games, settings, logos)
            val signature = cards.joinToString("|") { it.id + it.title + it.description + it.poster }
            val now = System.currentTimeMillis()
            // Unchanged: nothing to do. Changed (a score ticked): at most every 2 minutes, so the TV isn't kept busy.
            if (signature == lastSignature || (lastAt != 0L && now - lastAt < 120_000L)) return
            write(context, cards, fromApp)
            lastSignature = signature
            lastAt = now
        }
    }

    private fun write(context: Context, cards: List<Card>, fromApp: Boolean) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val helper = PreviewChannelHelper(context)
        var id = prefs.getLong("channelId", -1L)
        if (id > 0 && runCatching { helper.getPreviewChannel(id) }.getOrNull() == null) id = -1L   // removed by the user
        val created = id <= 0
        if (created) {
            val open = Intent(Intent.ACTION_MAIN).setPackage(context.packageName).addCategory(Intent.CATEGORY_LEANBACK_LAUNCHER)
            val channel = PreviewChannel.Builder()
                .setDisplayName("Live games")
                .setAppLinkIntent(open)
                .setLogo(icon(context))
                .build()
            id = helper.publishDefaultChannel(channel)
            prefs.edit().putLong("channelId", id).apply()
        }
        if (id <= 0) return
        context.contentResolver.delete(TvContractCompat.buildPreviewProgramsUriForChannel(id), null, null)
        val pkg = context.packageName
        cards.forEachIndexed { i, c ->
            val link = Intent(Intent.ACTION_VIEW, Uri.parse(c.link)).setPackage(pkg)
            val poster = c.poster ?: "android.resource://$pkg/drawable/banner"
            val program = PreviewProgram.Builder()
                .setChannelId(id)
                .setType(TvContractCompat.PreviewProgramColumns.TYPE_EVENT)
                .setTitle(c.title)
                .setDescription(c.description)
                .setPosterArtUri(Uri.parse(poster))
                .setPosterArtAspectRatio(
                    if (c.poster != null) TvContractCompat.PreviewProgramColumns.ASPECT_RATIO_1_1
                    else TvContractCompat.PreviewProgramColumns.ASPECT_RATIO_16_9)
                .setInternalProviderId(c.id)
                .setLive(c.live)
                .setWeight(cards.size - i)
                .setIntent(link)
                .build()
            helper.publishPreviewProgram(program)
        }
        // Brand new row: the TV asks (once) to show it on the home screen. Only from the app, never from the background.
        if (created && fromApp) pendingAsk = id
    }

    private fun icon(context: Context): Bitmap {
        val d = context.packageManager.getApplicationIcon(context.packageName)
        val bmp = Bitmap.createBitmap(160, 160, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        d.setBounds(0, 0, 160, 160)
        d.draw(canvas)
        return bmp
    }

    /** Signed out or switched to the demo login: take the row off the home screen. */
    fun remove(context: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        runCatching {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val id = prefs.getLong("channelId", -1L)
            if (id > 0) {
                context.contentResolver.delete(ContentUris.withAppendedId(TvContractCompat.Channels.CONTENT_URI, id), null, null)
                prefs.edit().remove("channelId").apply()
            }
            lastSignature = ""; lastAt = 0L
        }
    }

    fun schedule(context: Context) {
        if (Build.VERSION.SDK_INT < 26 || !Device.isTv(context)) return
        val request = PeriodicWorkRequestBuilder<HomeChannelWorker>(30, TimeUnit.MINUTES)
            .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
            .build()
        runCatching {
            WorkManager.getInstance(context).enqueueUniquePeriodicWork("homeChannel", ExistingPeriodicWorkPolicy.KEEP, request)
        }
    }
}

/** Keeps the home screen row fresh while the app is closed. While the app is on screen it does nothing (the app does it). */
class HomeChannelWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        if (GuideRefresh.appInFront) return Result.success()
        val context = applicationContext
        val creds = Prefs.loadCredentials(context) ?: return Result.success()
        if (Demo.on(creds)) return Result.success()
        Premium.loadSaved(context)   // before Settings answers: live scores are Premium (3.155)
        val settings = Settings(context)
        ScoreGate.hidden = settings.hideScores   // a cold background process: Hide scores applies as the games are read
        val leagues = League.all.filter {
            it.path.isNotEmpty() && !it.isEvent && it.id != "cricket" &&
                it.sport !in settings.hiddenSportSet && it.id !in settings.hiddenLeagueSet
        }
        val res = runCatching { Espn.scheduleDetailed(context, leagues) }.getOrNull() ?: return Result.success()
        val fresh = res.games.filter { it.league.id !in res.failedLeagues }
        HomeChannel.publish(context, fresh, res.logos, settings, fromApp = false)
        return Result.success()
    }
}
