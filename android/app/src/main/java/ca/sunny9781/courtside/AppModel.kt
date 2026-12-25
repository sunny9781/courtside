package ca.sunny9781.courtside

import kotlinx.coroutines.asCoroutineDispatcher

import androidx.compose.runtime.derivedStateOf

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * `short`: the phone tab bar's label. MOVIES (3.1) and SHOWS (3.6, series used to sit under Movies) only show when the
 * account has films / series.
 */
enum class Tab(val title: String, val short: String = title) {
    HOME("Sports"), EPG("Live TV"), MOVIES("Movies"), SHOWS("TV Shows", "Shows"), SETTINGS("Settings");

    /** Movies or TV Shows: what that tab lists (null for the others). */
    val vodKind: VodKind? get() = when (this) { MOVIES -> VodKind.MOVIE; SHOWS -> VodKind.SERIES; else -> null }
}

/** Home's left column: Live Now or one sport (optionally narrowed to one league). */
sealed class HomeSelection {
    data object LiveNow : HomeSelection()
    data class OfSport(val sport: Sport) : HomeSelection()
    data class OfLeague(val leagueId: String) : HomeSelection()
    /** 3.165: the All chip on TVs. (There, OfSport opens on the sport's top league when it has too many games for one screen.) */
    data class AllLeagues(val sport: Sport) : HomeSelection()
    /** A sport's finished games (2.45): their own entry at the end of the league list, out of the other lists. */
    data class Finished(val sport: Sport) : HomeSelection()
}

class AppModel(app: Application) : AndroidViewModel(app) {
    private val context get() = getApplication<Application>()
    val settings = Settings(app).also { ScoreGate.hidden = it.hideScores; Theme.redGreenScores = it.redGreenScores }
    /** 3.157: channels and categories locked with the parental PIN. */
    val lock = ChannelLock(settings)
    val whatsNew by lazy { WhatsNew.load(app) }   // 3.152: read when Settings asks, not at launch
    /**
     * Multiview's own players (2.30; three since 3.9, slots 1–3): each its own ExoPlayer and video view, created only
     * while it plays. Slot 0 is the stream that was already playing, in Playback (same player, same connection).
     */
    val tilePlayers = List(3) { TilePlayer(app, "player ${it + 2}") }

    var credentials by mutableStateOf(Prefs.loadCredentials(app))
        private set
    /** Signed in with the built-in demo login (Demo.kt). */
    val isDemo: Boolean get() = credentials?.let(Demo::on) == true
    init { demoChanged(); M3U.init(app) }
    private fun demoChanged() { Demo.active = isDemo }
    /** Movies & Shows (3.1): the provider's films and series, and the movie player's state. */
    val vod = VodStore(app, viewModelScope, settings).also { v ->
        v.asksPin = lock::asks
        v.isLocked = lock::locked
        // A film uses the connection: the live stream (and multiview) stop first.
        v.beforePlay = {
            stopMultiview()
            if (nowPlaying != null) { nowPlaying = null }
            stopPinned()
            LastChannel.forget(app)
        }
    }
    /** The Movies & Shows tab is in the rail / tab bar. */
    /** 3.84: Movies and TV Shows tabs show automatically whenever the account provides them. */
    val vodTab: Boolean get() = vod.available
    /** Whether a tab is in the rail / tab bar (Movies and TV Shows each only when the account has them). */
    /** 3.137: reopened on Movies or Shows / a game screen: kept until the lists have loaded (then opened), or given up on. */
    var pendingTab: Tab? = null
    var pendingGameId: String? = null
    /** The tab is there, or it's the one being restored while Movies & Shows load. */
    fun tabAllowed(t: Tab): Boolean = showsTab(t) || pendingTab == t
    fun restoreLater(tab: Tab?, gameId: String?) {
        pendingTab = tab; pendingGameId = gameId
        viewModelScope.launch {
            // The game screen opens as soon as that game is in today's list.
            if (gameId != null) {
                val ok = withTimeoutOrNull(30_000) { androidx.compose.runtime.snapshotFlow { games.any { it.id == gameId } }.first { it } }
                if (ok == true && openGameId == null && this@AppModel.tab == Tab.HOME && !Premium.locked(Premium.Feature.GAME_FEEDS)) openGameId = gameId
                pendingGameId = null
            }
        }
        if (tab != null) viewModelScope.launch {
            val ok = withTimeoutOrNull(20_000) { androidx.compose.runtime.snapshotFlow { showsTab(tab) }.first { it } }
            if (ok == null && this@AppModel.tab == tab) this@AppModel.tab = Tab.HOME
            pendingTab = null
        }
    }
    fun showsTab(t: Tab): Boolean = when (t) {
        Tab.MOVIES -> vodTab && vod.hasMovies
        Tab.SHOWS -> vodTab && vod.hasShows
        else -> true
    }
    init {
        // Movies & Shows follows the account that's on (switching, signing in or out).
        viewModelScope.launch { androidx.compose.runtime.snapshotFlow { credentials }.collect { vod.setAccount(it) } }
    }
    var account by mutableStateOf<AccountInfo?>(null)
        private set
    var categories by mutableStateOf<List<ChannelCategory>>(emptyList())
        private set
    var channels by mutableStateOf<List<Channel>>(emptyList())
        private set
    /** The EPG's category groups (CategoryGrouping). */
    var categoryTree by mutableStateOf<List<CategoryGrouping.Node>>(emptyList())
        private set
    var channelsByCategory by mutableStateOf<Map<String, List<Channel>>>(emptyMap())
        private set
    var channelById by mutableStateOf<Map<Int, Channel>>(emptyMap())
        private set
    /** Games in the leagues switched on in Settings. */
    var games by mutableStateOf<List<Game>>(emptyList())
        private set

    /**
     * New games keep the old ones where nothing about them changed, so when one score ticks over only that game's
     * row is drawn again (not every row on Home).
     */
    private fun updateGames(list: List<Game>) {
        val old = games.associateBy { it.id }
        val next = list.map { n -> old[n.id]?.takeIf { it == n } ?: n }
        // Nothing changed (most score polls between plays): keep the same list, so Home, the guide's team lookups
        // and everything else reading `games` aren't rebuilt for nothing.
        if (next.size == games.size && next.indices.all { next[it] === games[it] }) return
        games = next
        moveAlerts(next)
    }
    private var allGames: List<Game> = emptyList()
    /** 3.94: Leagues that failed both ESPN and official fallbacks on the latest fetch, so rematch can build TV guide cards. */
    private var failedScheduleLeagues: Set<String> = emptySet()
    private var prefetchedFutureDay: String = ""
    private val scoresNotice = "Live scores unavailable — showing scheduled games"
    private val guideNotice = "Live scores unavailable — no games to show right now"
    /** Canadian, UK and European broadcasters from the official schedules and the rights table (BroadcastSources). */
    private var extraBroadcasts: Map<String, List<Broadcast>> = emptyMap()
    private var broadcastsJob: Job? = null
    private var rawCategories: List<ChannelCategory> = emptyList()
    private var rawChannels: List<Channel> = emptyList()
    /** Resolution and frame rate each channel really played at, which beat what its name says. */
    var measuredQuality by mutableStateOf<Map<Int, String>>(emptyMap())
        private set
    var measuredFrameRate by mutableStateOf<Map<Int, Float>>(emptyMap())
        private set
    /** The sound each channel played with ("Stereo", "5.1 Dolby"). */
    var measuredAudio by mutableStateOf<Map<Int, String>>(emptyMap())
        private set
    var leagueLogos by mutableStateOf<Map<String, String>>(emptyMap())
        private set
    var guide by mutableStateOf<Map<String, List<Programme>>>(emptyMap())
        private set
    var matches by mutableStateOf<Map<String, List<StreamMatch>>>(emptyMap())
        private set
    var loading by mutableStateOf(false)
        private set
    var error by mutableStateOf<String?>(null)
        private set
    var updatedAt by mutableStateOf<Long?>(null)
        private set
    /** The guide is downloading (the top bar shows "Refreshing EPG" and how far along it is). */
    var guideLoading by mutableStateOf(false)
        private set
    /** The channel list is downloading from the provider (not scores): the bar along the bottom slides (2.94). */
    var downloadingChannels by mutableStateOf(false)
        private set
    /** How much of the guide has come in, 0 to 1 (null when the provider doesn't say how big it is). */
    var guideProgress by mutableStateOf<Float?>(null)
        private set
    /** Megabytes of the guide downloaded so far, for when the size isn't known. */
    var guideMegabytes by mutableStateOf(0)
        private set
    /** A refresh is waiting for the stream to stop (so the app never uses two connections). */
    var refreshWaiting by mutableStateOf(false)
        private set
    /** Why the last guide download didn't work (an M3U playlist with no guide address…), null when it did (2.96). */
    var guideStatus by mutableStateOf<String?>(null)
        private set

    private var guideJob: kotlinx.coroutines.Job? = null
    private var refreshJob: kotlinx.coroutines.Job? = null


    /**
     * When the channel list is due (2.49, Sunny): at fixed times, every 6 hours from 3 PM (3 PM, 9 PM, 3 AM, 9 AM
     * local), also while a stream plays. Since 3.63 the guide has its own rules (GuideRefresh).
     */
    private val channelsEvery = 6 * 3600_000L

    /** The most recent update time at or before [now]. */
    private fun lastUpdateSlot(now: Long = System.currentTimeMillis()): Long {
        val cal = java.util.Calendar.getInstance().apply { timeInMillis = now }
        for (back in 0..1) {
            for (hour in listOf(21, 15, 9, 3)) {
                val c = (cal.clone() as java.util.Calendar).apply {
                    add(java.util.Calendar.DAY_OF_YEAR, -back)
                    set(java.util.Calendar.HOUR_OF_DAY, hour); set(java.util.Calendar.MINUTE, 0)
                    set(java.util.Calendar.SECOND, 0); set(java.util.Calendar.MILLISECOND, 0)
                }
                if (c.timeInMillis <= now) return c.timeInMillis
            }
        }
        return now - channelsEvery
    }

    /**
     * 2.99, out of sight and asked for memory back: drops guide programmes that ended over three hours ago (the EPG
     * starts half an hour back). Each channel keeps its last programme, so the guide's end and refresh time don't move.
     */
    fun trimGuide() {
        val cutoff = System.currentTimeMillis() - 3 * 3600_000L
        val g = guide
        if (g.values.none { (it.firstOrNull()?.end ?: Long.MAX_VALUE) < cutoff }) return
        guide = g.mapValues { (_, list) ->
            if ((list.firstOrNull()?.end ?: Long.MAX_VALUE) >= cutoff) list
            else list.filterIndexed { i, p -> p.end >= cutoff || i == list.lastIndex }
        }
    }

    /** The guide's end (GuideRefresh.end), worked out once per guide rather than every minute. */
    private var endOf: Pair<Map<String, List<Programme>>, Long>? = null
    private fun guideEnd(g: Map<String, List<Programme>>): Long =
        endOf?.takeIf { it.first === g }?.second ?: GuideRefresh.end(g).also { endOf = g to it }

    /** Nothing plays: a guide download that's coming up soon can happen now, quietly (3.63). */
    private val idle get() = nowPlaying == null && pinned == null && !multiview && VodNow.pauseAndSave == null

    /** 3.63: what the guide needs now (GuideRefresh.action): nothing, an "has it changed?" check, or a download. */
    private fun guideAction(now: Long = System.currentTimeMillis()): GuideRefresh.Action {
        val creds = credentials ?: return GuideRefresh.Action.NONE
        val g = guide
        return GuideRefresh.action(context, creds, guideEnd(g), g.isEmpty(), idle, now)
    }

    /** The saved guide's file time when this model last read or wrote it: newer means the background job refreshed it. */
    private var guideFileSeen = 0L

    /** The last download this check started, so one that fails is tried again in 15 minutes, not every minute. */
    private var lastAutoRefresh = 0L

    /** Checked every minute while the app is on screen (and when it comes back): downloads or checks what's due. */
    private fun refreshIfDue() {
        if (loading || guideLoading || guideJob?.isActive == true || credentials == null) return
        val now = System.currentTimeMillis()
        if (now - lastAutoRefresh < 15 * 60_000L) return
        if ((updatedAt ?: 0L) < lastUpdateSlot(now)) { lastAutoRefresh = now; refresh(); return }
        val action = guideAction(now)
        if (action == GuideRefresh.Action.NONE) return
        // One that fails is tried again in 15 minutes.
        lastAutoRefresh = now
        credentials?.let { startGuide(XtreamClient(it), action) }
    }

    private fun startGuide(client: XtreamClient, action: GuideRefresh.Action = GuideRefresh.Action.DOWNLOAD) {
        guideJob?.cancel()
        guideJob = viewModelScope.launch {
            loadGuide(client, action)
        }
    }

    var tab by mutableStateOf(Tab.HOME)
    /** Focus is on Home / EPG / Settings: the player's video can't take focus then, so down lands on the page. */
    var tabsFocused by mutableStateOf(false)
    /**
     * You moved to a sport yourself. Until then Home keeps the top sport selected while things finish loading (the
     * order settles once the scores, channels and guide are in), so it doesn't stay on whichever sport loaded first.
     */
    var pickedSport = false
    /** The select button is still held after it stopped the corner player: ignore it until it's let go. */
    var swallowSelect = false
    val openedAt = System.currentTimeMillis()
    /** Focus is in a screen's left panel (sports, EPG categories, settings sections, game categories). */
    var sideFocused by mutableStateOf(false)
    /** Settings' section, kept while you visit other tabs (coming back lands where you were). */
    var settingsSection by mutableStateOf(if (Premium.enforcing) "PREMIUM" else "SPORTS")   // 3.163: the first tab
    /**
     * Back moves focus up one level: "side" (from a page to its left panel, onto the selected item) or "tabs" (from a
     * left panel to the tab you're on). Each screen listens and moves focus itself.
     */
    val focusMoves = kotlinx.coroutines.flow.MutableSharedFlow<String>(extraBufferCapacity = 1)
    /** The app is on screen (not behind the TV's home screen): nothing is fetched while it isn't. */
    var onScreen = true
    private var lastScores = 0L

    /** Back on screen: scores right away if they're more than a minute old. */
    fun cameBack() {
        onScreen = true
        alerts = GameAlerts.load(context)
        reloadGuideIfNewer()
        refreshIfDue()
        if (System.currentTimeMillis() - lastScores > 60_000 && allGames.isNotEmpty()) {
            lastScores = System.currentTimeMillis()
            viewModelScope.launch { runCatching { loadScores() } }
        }
    }
    /** Settings › Account › Edit account is open. */
    var editingAccount by mutableStateOf(false)
    /** Settings › Account › Add account (2.91): the login screen adds a saved account without switching to it. */
    var addingAccount by mutableStateOf(false)
    /** Saved logins (2.91), the one switched on (`credentials`) included. Only one is on at a time. */
    var accounts by mutableStateOf(Prefs.loadAccounts(app).filter { it.server != "demo" })
        private set
    /** The EPG groups you've opened, outermost first. */
    var guidePath by mutableStateOf<List<String>>(emptyList())
    /** Where full screen was opened from ("strip", "game", "epg"), so focus goes back there afterwards. */
    var fullScreenFrom by mutableStateOf("")
    var homeSelection by mutableStateOf<HomeSelection>(HomeSelection.LiveNow)
    /** The game screen that's open on Home, if any. */
    var openGameId by mutableStateOf<String?>(null)
    /** The game just closed, so Home puts focus back on its card. */
    var returnToGame: String? = null
    /** Home's games, kept here so the list is where you left it after a game screen. */
    val homeGrid = androidx.compose.foundation.lazy.grid.LazyGridState()
    val homeList = androidx.compose.foundation.lazy.LazyListState()
    /** The left panel of whichever page is showing: pressing up from the player goes there (not to the top bar). */
    val leftPanel = androidx.compose.ui.focus.FocusRequester()
    /** How many left panels are on screen (2.64): Up from the player only goes to one that exists. Moving focus to the
     *  requester while no panel had it crashed the app ("FocusRequester is not initialized"). */
    var leftPanelsShown = 0

    /**
     * 3.65: keeps the left rail from taking focus for a moment while Sports switches between the score cards and a
     * game's stream list — otherwise disposing the focused card/stream drops focus onto the rail for a frame, flashing
     * it open and shut.
     */
    var railLocked by mutableStateOf(false)
        private set
    private var railUnlockJob: Job? = null

    fun lockRail(ms: Long = 350L) {
        railLocked = true
        railUnlockJob?.cancel()
        railUnlockJob = viewModelScope.launch {
            delay(ms)
            railLocked = false
        }
    }

    fun unlockRail() {
        railUnlockJob?.cancel()
        railLocked = false
    }

    fun openGame(id: String) {
        // 3.110: Premium (game feeds). Locked = the Premium panel opens instead.
        if (Premium.gate(Premium.Feature.GAME_FEEDS)) return
        lockRail()
        openGameId = id
    }

    fun closeGame() {
        lockRail()
        returnToGame = openGameId
        openGameId = null
    }

    /** In the player at the top. */
    /** Where the corner player sits on screen (the shell draws the one video view there). */
    var cornerBounds by mutableStateOf<androidx.compose.ui.geometry.Rect?>(null)
    /** 3.74: true when the current pinned stream is in transparent full-screen browse mode (rather than the corner player). */
    var backdropSession by mutableStateOf(false)
    var pinned by mutableStateOf<NowPlaying?>(null)
    /** Full screen. */
    var nowPlaying by mutableStateOf<NowPlaying?>(null)
        private set
    var lastPlayedChannelId by mutableStateOf<Int?>(null)
        private set
    /**
     * 3.140 (Sunny): opening the app again on Live TV or Sports. Until the saved screen is ready with the selector on it
     * (the channels come from the saved copy a moment after start), a plain cover in the app's own background hides
     * the screen, the side menu can't take focus and remote presses wait. So the first thing you see is the channel
     * or game you were on: no side menu popping open, no "Loading channels", no jump. At most [COVER_MS].
     */
    var startCover by mutableStateOf(false)
    fun coverUntilReady() {
        if (!Device.tv) return   // TVs only: phones are touch, with no focus to put back
        startCover = true
        viewModelScope.launch { delay(COVER_MS); if (startCover) { Dbg.log("cover timed out"); startCover = false } }
    }
    fun ready() { if (startCover) { Dbg.log("cover off"); startCover = false } }
    /** Sports reopened: where focus goes once the games are in ("game:<id>", or "side" for the sports list). */
    var restoreHome by mutableStateOf<String?>(null)
    /** Where focus is on Sports (saved when the app closes): "game:<id>" or "side". */
    var homeFocus: String? = null

    /** 3.136: reopened on Live TV: put the selector back on [restoreChannelId] (or the first channel) once the rows are up. */
    var restoreEpg by mutableStateOf(false)
    var restoreChannelId: Int? = null
    /** The channel the Live TV selector is on (saved when the app closes). */
    var epgFocusedChannel: Int? = null
    var notice by mutableStateOf<String?>(null)

    // EPG favourites (listed first). Categories by id: a provider category, or a "__node:" group.
    val favoriteChannelIds: List<Int> get() = settings.favoriteChannels.split(",").mapNotNull { it.toIntOrNull() }
    val favoriteCategoryIds: List<String> get() = settings.favoriteCategories.split("\n").filter { it.isNotEmpty() }
    // Every EPG row asks whether it's a favourite: sets kept against the saved text, not split again for each row.
    private var favChannelsFor: String? = null
    private var favChannelSet: Set<Int> = emptySet()
    private var favCategoriesFor: String? = null
    private var favCategorySet: Set<String> = emptySet()
    fun isFavoriteChannel(id: Int): Boolean {
        val raw = settings.favoriteChannels
        if (raw !== favChannelsFor) { favChannelSet = favoriteChannelIds.toSet(); favChannelsFor = raw }
        return id in favChannelSet
    }
    fun isFavoriteCategory(id: String): Boolean {
        val raw = settings.favoriteCategories
        if (raw !== favCategoriesFor) { favCategorySet = favoriteCategoryIds.toSet(); favCategoriesFor = raw }
        return id in favCategorySet
    }
    fun toggleFavoriteChannel(id: Int) {
        val list = favoriteChannelIds
        settings.favoriteChannels = (if (id in list) list - id else list + id).joinToString(",")
    }
    fun toggleFavoriteCategory(id: String) {
        val list = favoriteCategoryIds
        settings.favoriteCategories = (if (id in list) list - id else list + id).joinToString("\n")
    }
    /** Favourite channels that still exist, in the order added. */
    fun favoriteChannelList(): List<Channel> = favoriteChannelIds.mapNotNull { channelById[it] }
    /** Favourite categories and groups that still exist, in the order added. */
    fun favoriteCategoryNodes(): List<CategoryGrouping.Node> = favoriteCategoryIds.mapNotNull { id ->
        CategoryGrouping.find(id, categoryTree)
            ?: categories.firstOrNull { it.id == id }?.let { CategoryGrouping.Node(it.id, it.name, emptyList(), listOf(it)) }
    }
    // Hidden categories, groups and channels (Settings › Hide & Lock turns them back on).
    val hiddenChannelIds: List<Int> get() = settings.hiddenChannels.split(",").mapNotNull { it.toIntOrNull() }
    val hiddenCategoryIds: List<String> get() = settings.hiddenCategories.split("\n").filter { it.isNotEmpty() }
    fun setChannelHidden(id: Int, hidden: Boolean) {
        val list = hiddenChannelIds - id
        settings.hiddenChannels = (if (hidden) list + id else list).joinToString(",")
        filtersChanged()
    }
    fun setCategoryHidden(id: String, hidden: Boolean) {
        val list = hiddenCategoryIds - id
        settings.hiddenCategories = (if (hidden) list + id else list).joinToString("\n")
        filtersChanged()
    }
    private var rawChannelByIdFor: List<Channel>? = null
    private var rawChannelByIdCache: Map<Int, Channel> = emptyMap()
    /** Hidden channels with their names, in the order hidden. */
    fun hiddenChannelNames(): List<Pair<Int, String>> {
        if (rawChannelByIdFor !== rawChannels) {
            rawChannelByIdFor = rawChannels
            rawChannelByIdCache = rawChannels.associateBy { it.id }
        }
        return hiddenChannelIds.map { it to (rawChannelByIdCache[it]?.name ?: "Channel $it") }
    }
    /** Hidden categories and groups with their names ("Sports › 4K" for a group). */
    fun hiddenCategoryNames(): List<Pair<String, String>> {
        val byId = rawCategories.associateBy { it.id }
        return hiddenCategoryIds.map { id ->
            id to (byId[id]?.name ?: id.removePrefix(CategoryGrouping.NODE).replace("/", " › "))
        }
    }

    /** The same channels with favourites first. */
    fun favoritesFirst(channels: List<Channel>): List<Channel> {
        val fav = favoriteChannelIds.toSet()
        return if (fav.isEmpty()) channels else channels.filter { it.id in fav } + channels.filter { it.id !in fav }
    }

    private var indexed: List<Matcher.Indexed> = emptyList()
    /** 3.131: the matcher's channel lookups, built with `indexed` (once per channel list, not on every match). */
    private var matchTables: Matcher.Tables? = null
    private val recent = LinkedHashSet<Int>()
    private var scoresJob: Job? = null

    /**
     * Heavy work (matching streams to games, guide events) runs on one low-priority thread, so it never competes
     * with drawing the screen or moving focus.
     */
    private val background = java.util.concurrent.Executors.newSingleThreadExecutor { r ->
        Thread(r, "courtside-matching").apply { priority = Thread.MIN_PRIORITY; isDaemon = true }
    }.asCoroutineDispatcher()

    /** Home's lists, worked out once when the games, streams or sport settings change (not on every redraw). */
    class HomeIndex(
        val sports: List<Sport>,
        /** Sports with games from a live-score feed today. */
        val scoreSports: List<Sport>,
        /** Sports with no scores today but channels or shows in the guide (pickleball). */
        val channelSports: List<Sport>,
        /** Sports with nothing today. */
        val emptySports: List<Sport>,
        val bySport: Map<Sport, List<Game>>,
        val byLeague: Map<String, List<Game>>,
        val main: Map<String, List<StreamMatch>>
    )

    /**
     * 3.64 (Sunny), expanded to 6 future days in 3.65: the day tabs on Sports. 0 = today (the live list),
     * 1..6 = the next six sports days, whose games (start times only, no streams yet) come from `dayGames`.
     */
    var homeDay by mutableIntStateOf(0)
        private set
    /** 3.66: keyed by sports day ("yyyyMMdd") so crossing 5 AM Eastern never shows yesterday's games under shifted labels. */
    var dayGames by mutableStateOf<Map<String, List<Game>>>(emptyMap())
        private set
    var dayLoading by mutableStateOf(false)
        private set
    private var dayJob: Job? = null

    /** The day tabs' names: Today, then the next six days ("Thu 10th"…). */
    fun dayTabs(): List<String> = listOf("Today") + (1..6).map { Espn.dayLabel(Espn.dayAfter(it)) }

    private fun invalidateDayGames() {
        dayGames = emptyMap()
        if (homeDay > 0) {
            val d = homeDay
            homeDay = 0
            showDay(d)
        }
    }

    /** 3.165: Settings › Sports › Future days. Off goes back to today, since its tabs are gone. */
    fun setFutureDays(on: Boolean) { settings.futureDays = on; if (!on) showDay(0) }

    fun showDay(day: Int) {
        if (day == homeDay) return
        homeDay = day
        if (day > 0 && homeSelection == HomeSelection.LiveNow) {
            orderedSports().firstOrNull()?.let { homeSelection = HomeSelection.OfSport(it) }
        }
        if (day == 0) { dayJob?.cancel(); dayLoading = false; return }
        val key = Espn.dayAfter(day)
        // The demo login has only today's invented games.
        if (isDemo) { dayGames = dayGames + (key to emptyList()); return }
        dayJob?.cancel()
        dayLoading = true
        var self: Job? = null
        self = viewModelScope.launch {
            try {
                val list = Espn.scheduleOn(key, activeLeagues(), context = context)
                dayGames = dayGames + (key to visible(list))
            } finally {
                // 3.66: a cancelled job must not clear dayLoading while a newer day's fetch is in flight.
                if (dayJob === self) dayLoading = false
            }
        }
        dayJob = self
    }

    // MARK: Game-start alerts (3.171, Sunny)

    var alerts by mutableStateOf(GameAlerts.load(app))
        private set
    /** The alerted game that is starting now: shown until watched or dismissed. */
    var startAlert by mutableStateOf<GameAlert?>(null)
        private set
    /** Phones: MainActivity asks for the notification permission when this goes up. */
    var askNotifications by mutableIntStateOf(0)

    fun hasAlert(gameId: String): Boolean = alerts.any { it.id == gameId }

    fun canAlert(game: Game): Boolean = game.state == GameState.UPCOMING && !game.isChannel &&
        (game.start ?: 0L) > System.currentTimeMillis()

    fun toggleAlert(game: Game) {
        val old = alerts.firstOrNull { it.id == game.id }
        if (old != null) {
            GameAlerts.cancel(context, old)
            alerts = alerts - old
            notice = "Alert off for ${game.title}"
        } else {
            val start = game.start ?: return
            val alert = GameAlert(game.id, start, game.title, game.league.label)
            alerts = alerts + alert
            GameAlerts.schedule(context, alert)
            if (!Device.tv) askNotifications++
            notice = if (Device.tv) "You'll get an alert when ${game.title} starts, if TipoffTV is open"
                .replace("TipoffTV", BuildConfig.APP_NAME)
            else "You'll get an alert when ${game.title} starts"
        }
        GameAlerts.save(context, alerts)
    }

    /** A game moved: its alert moves with it. */
    private fun moveAlerts(list: List<Game>) {
        if (alerts.isEmpty()) return
        var changed = false
        alerts = alerts.map { a ->
            val start = list.firstOrNull { it.id == a.id }?.start
            if (start == null || start == a.start) a
            else a.copy(start = start).also { changed = true; GameAlerts.cancel(context, a); GameAlerts.schedule(context, it) }
        }
        if (changed) GameAlerts.save(context, alerts)
    }

    /** Called every few seconds while the app is on screen. */
    private fun checkAlerts() {
        if (startAlert?.let { System.currentTimeMillis() - it.start >= 30 * 60_000L } == true) startAlert = null
        if (alerts.isEmpty()) {
            // The phone's notification may have taken one off the saved list.
            return
        }
        val now = System.currentTimeMillis()
        val due = alerts.filter { it.start <= now }
        if (due.isEmpty()) return
        // Over half an hour late (the app was closed): not "starting" any more.
        startAlert = due.lastOrNull { now - it.start < 30 * 60_000L } ?: startAlert
        due.forEach { GameAlerts.cancel(context, it) }
        alerts = alerts - due.toSet()
        GameAlerts.save(context, alerts)
    }

    /** A banner is up (game start or Clutch Alert), so full screen's OK, Left, Right and Back go to it. */
    val bannerUp: Boolean get() = startAlert != null || clutch != null

    fun dismissBanner() {
        if (startAlert != null) { startAlert = null; clutchDismissSelected = false } else dismissClutch()
    }

    fun watchBanner() {
        val alert = startAlert ?: return watchClutch()
        startAlert = null
        val main = mainStreams(alert.id)
        val first = main.firstOrNull()
        if (first == null || Premium.locked(Premium.Feature.GAME_FEEDS)) { openAlertGame(alert); return }
        play(first.channel, game(alert.id)?.title ?: alert.title, main.map { it.channel })
    }

    fun showBannerGame() {
        val alert = startAlert ?: return showClutchGame()
        startAlert = null
        openAlertGame(alert)
    }

    private fun openAlertGame(alert: GameAlert) {
        closePlayer()
        tab = Tab.HOME
        homeDay = 0
        openGame(alert.id)
    }

    // MARK: Clutch Alert (3.64, Sunny)

    /** A close game near its end, shown as a small banner while you watch another stream; null = no banner. */
    var clutch by mutableStateOf<Game?>(null)
        private set
    /** 3.92: in TV full screen with Clutch Alert visible, Left/Right toggles between Watch (false) and X dismiss (true). */
    var clutchDismissSelected by mutableStateOf(false)
    /** Games already announced, so each one only comes up once. */
    private val clutchShown = HashSet<String>()
    private var clutchClear: Job? = null

    /** 3.95: The leagues Clutch Alert watches, configured in Settings › Sports (no longer tied to favourite sports). */
    private fun clutchLeagues(): List<League> {
        val ids = Clutch.selectedLeagues(settings.clutchLeagues)
        return activeLeagues().filter { it.id in ids }
    }

    /** Watching one stream (full screen or the mini player), not multiview, with Clutch Alert on. */
    private val clutchWanted: Boolean
        get() = settings.clutchAlert && !multiview && (nowPlaying != null || pinned != null) && !isDemo

    /**
     * Looks for a close game among `list` and shows the banner for the first one found.
     * 3.92: stays on screen (updating its live score/clock) until dismissed, watched, or no longer close/live.
     */
    private fun checkClutch(list: List<Game>) {
        val watching = nowPlaying ?: pinned
        if (!clutchWanted || watching == null) {
            if (clutch != null) dismissClutch()
            return
        }
        val current = clutch
        if (current != null) {
            if (isWatchingGame(current, watching)) { dismissClutch(); return }
            val updated = list.firstOrNull { it.id == current.id }
            if (updated != null) {
                if (Clutch.isClose(updated)) clutch = updated else dismissClutch()
            }
            return
        }
        val ids = clutchLeagues().map { it.id }.toSet()
        val playingGame = gameIdFor(watching)
        val found = list.filter { g ->
            g.league.id in ids && g.id !in clutchShown && g.id != playingGame && g.title != watching.gameTitle &&
                Clutch.isClose(g) && mainStreams(g.id).isNotEmpty()
        }.maxByOrNull { it.progress } ?: return
        clutchShown += found.id
        ConnLog.add("Clutch Alert: ${found.title} (${found.statusText})")
        clutchDismissSelected = false
        clutch = found
    }

    /** 3.98: true when `watching` is already a stream of game `g` (so its Clutch Alert has nothing left to offer). */
    private fun isWatchingGame(g: Game, watching: NowPlaying): Boolean =
        watching.gameTitle == g.title || matches[g.id].orEmpty().any { it.channel.id == watching.channel.id }

    /** 3.98: the banner clears as soon as you're on that game, however you got there. */
    private fun clearClutchIfWatching() {
        val g = clutch ?: return
        val watching = nowPlaying ?: pinned ?: return
        if (isWatchingGame(g, watching)) dismissClutch()
    }

    /**
     * 3.98 (Sunny): Back in TV full screen with the banner showing leaves full screen and opens that game's feed
     * screen (game screen / mini guide); the stream you were on carries on in the mini player. OK switches instead.
     */
    fun showClutchGame() {
        val g = clutch ?: return
        dismissClutch()
        closePlayer()
        tab = Tab.HOME
        homeSelection = HomeSelection.OfLeague(g.league.id)
        homeDay = 0
        openGame(g.id)
    }

    /** Behind full screen the scores aren't fetched (2.67): only the watched leagues are, for Clutch Alert. */
    private suspend fun clutchScores() {
        if (!clutchWanted) return
        val leagues = clutchLeagues()
        if (leagues.isEmpty()) return
        val (list, _) = runCatching { Espn.schedule(leagues) }.getOrNull() ?: return
        // Fresh scores for the banner; the full list catches up when full screen closes.
        checkClutch(list)
    }

    fun dismissClutch() { clutch = null; clutchDismissSelected = false; clutchClear?.cancel() }

    /** The banner's Watch: that game's best stream, in full screen if you're in full screen, else in the mini player. */
    fun watchClutch() {
        val g = clutch ?: return
        dismissClutch()
        val main = mainStreams(g.id)
        val first = main.firstOrNull() ?: run { notice = "No streams found for ${g.title}"; return }
        val lineup = main.map { it.channel }
        play(first.channel, g.title, lineup)
        swapGame = g   // 3.121: Back from this feed goes to that game's feed screen
    }

    /** 3.121 (Sunny): the game you swapped to through a Clutch Alert; Back on its feed opens that game's feed screen. */
    private var swapGame: Game? = null

    private fun openSwapGameOnBack(closing: NowPlaying) {
        val g = swapGame ?: return
        swapGame = null
        if (!isWatchingGame(g, closing)) return
        tab = Tab.HOME
        homeSelection = HomeSelection.OfLeague(g.league.id)
        homeDay = 0
        openGame(g.id)
    }

    val home: HomeIndex by derivedStateOf {
        val list = if (homeDay == 0) games else dayGames[Espn.dayAfter(homeDay)] ?: emptyList()
        val m = matches
        val hidden = settings.hiddenSportSet
        val favs = settings.favoriteSet
        val bySport = list.groupBy { it.league.sport }
        val byLeague = list.groupBy { it.league.id }
        fun rank(s: Sport): Int {
            if (s in favs) return 0
            val g = bySport[s] ?: emptyList()
            return when {
                g.any { it.state == GameState.LIVE } -> 1
                g.any { it.state == GameState.UPCOMING } -> 2
                g.isEmpty() -> 4
                else -> 3
            }
        }
        val main = list.associate { g ->
            val all = m[g.id] ?: emptyList()
            g.id to all.filter { !it.hidden }.ifEmpty { all }
        }
        val ordered = Sport.entries.filter { it !in hidden }.sortedBy { rank(it) }
        val scored = ordered.filter { s -> bySport[s].orEmpty().any { !it.id.startsWith("guide-") } }
        val channelOnly = ordered.filter { s -> s !in scored && bySport[s].orEmpty().isNotEmpty() }
        HomeIndex(ordered, scored, channelOnly, ordered.filter { it !in scored && it !in channelOnly }, bySport, byLeague, main)
    }

    /** Signature of the schedule (games and their states), so an unchanged minute doesn't rematch everything. */
    private var scheduleSignature = ""

    /** 3.69: live score games right now (Today only), for the Live Now category. */
    val liveGameCount: Int get() = if (homeDay == 0) games.count { it.state == GameState.LIVE && !it.id.startsWith("guide-") } else 0

    init {
        Playback.init(app)
        Playback.onRepeatedFreezing = { skipFrozenStream() }
        Playback.onNotice = { notice = it }
        if (credentials != null) refresh()
        viewModelScope.launch(kotlinx.coroutines.Dispatchers.Main) {
            while (true) {
                delay(10_000)
                if (onScreen) checkAlerts()
            }
        }
        viewModelScope.launch(kotlinx.coroutines.Dispatchers.Main) {
            while (true) {
                delay(60_000)
                if (onScreen) (nowPlaying ?: pinned)?.let(::saveLastChannel)
            }
        }
        // Checks for a new version now and every 30 minutes and downloads it, so "Install update" appears on its own.
        // 3.13: TVs download by themselves again (2.20 had them only look), but never while a stream or film plays,
        // so a slower TV's stream isn't held up: the download waits until you stop watching.
        // 3.17: Dispatchers.Main (not viewModelScope's Main.immediate), so the loop starts after this constructor:
        // run at once, it read `multiview` (declared further down, not set yet) and every TV closed at launch.
        viewModelScope.launch(kotlinx.coroutines.Dispatchers.Main) {
            while (true) {
                Updater.check(app, download = !Device.tv || quietForUpdate)
                if (Updater.availableVersion != null) {
                    // Found while watching (or the download failed): fetch it as soon as nothing plays.
                    kotlinx.coroutines.delay(60_000L)
                    while (!quietForUpdate) kotlinx.coroutines.delay(30_000L)
                    continue
                }
                kotlinx.coroutines.delay(30 * 60_000L)
            }
        }
    }

    /** Nothing playing (no stream, multiview or film), so an update can download without slowing a stream. */
    private val quietForUpdate: Boolean get() = nowPlaying == null && !multiview && VodNow.pauseAndSave == null

    private var accountJob: kotlinx.coroutines.Job? = null
    /** When the connection count was last asked for (3.129: every 5 minutes while playing, not every minute). */
    private var lastAccountCheck = 0L

    /** The provider's own connection count, fetched again (it's only right once the provider has noticed a change). */
    /** Full screen on one stream (not multiview): the app stays quiet behind the player (2.67). */
    val behindFullScreen: Boolean get() = nowPlaying != null && !multiview
    /** 3.66: full screen OR multiview is covering the pages (stops NowPlayingBar / EPG minute timers behind video). */
    val pageCovered: Boolean get() = nowPlaying != null || multiview
    private var missedWhileFull = false

    /** Leaving full screen: scores and the connection count catch up straight away. */
    private fun watchFullScreen() {
        viewModelScope.launch {
            androidx.compose.runtime.snapshotFlow { behindFullScreen }.collect { quiet ->
                if (quiet || !missedWhileFull) return@collect
                missedWhileFull = false
                lastScores = System.currentTimeMillis(); runCatching { loadScores() }
                if (pinned != null || nowPlaying != null) refreshAccount()
            }
        }
    }

    fun refreshAccount() {
        // M3U playlists (2.96) have no account details or connection count to ask for.
        // 3.129: nor do Stalker portals, and signing in to one again hands out a new token, which on many portals ends
        // the one the playing stream uses (as on Apple, which never asked).
        val creds = credentials?.takeUnless { it.isM3U || it.isStalker } ?: return
        lastAccountCheck = System.currentTimeMillis()
        viewModelScope.launch {
            runCatching { account = XtreamClient(creds).login() }
            account?.let { ConnLog.add("Provider says ${it.activeConnections ?: "?"}/${it.maxConnections ?: "?"} in use") }
        }
    }

    /**
     * A stream started, switched or stopped: check the connection count once things settle. Providers take a while
     * to notice a closed stream, so checking right after flipping channels counts the old one too (2/2 while only
     * one plays). Each switch restarts the 20-second wait, so flipping through channels only checks at the end.
     */
    private fun checkAccountSoon() {
        accountJob?.cancel()
        accountJob = viewModelScope.launch {
            kotlinx.coroutines.delay(20_000)
            refreshAccount()
        }
    }

    /**
     * Settings › Account › Edit account. The new details are checked first (nothing changes if they don't work);
     * a different server or username starts fresh with that account's channels.
     */
    suspend fun updateAccount(creds: Credentials): String? {
        val info = try {
            XtreamClient(creds).login()
        } catch (e: Exception) {
            return e.message ?: "Couldn't sign in with those details."
        }
        val old = credentials
        val same = creds.sameAccount(old)
        // An M3U account whose guide address changed keeps its channels but downloads the new guide.
        val guideChanged = same && creds.isM3U && creds.guide != old?.guide
        if (!same) clearAccountData()
        credentials = creds
        demoChanged()
        account = info
        Prefs.saveCredentials(context, creds)
        keepAccount(creds, replacing = old)
        if (!same) refresh(force = true) else if (guideChanged) startGuide(XtreamClient(creds))
        return null
    }

    // MARK: Login

    suspend fun signIn(login: Credentials): String? = try {
        val creds = Demo.resolve(login)
        val info = XtreamClient(creds).login()
        account = info
        credentials = creds
        demoChanged()
        Prefs.saveCredentials(context, creds)
        keepAccount(creds)
        refresh()
        null
    } catch (e: Exception) {
        e.message ?: "Couldn't sign in."
    }

    /** Settings › Account › Add account: checks the login and saves it switched off (the current one stays on). */
    suspend fun addAccount(login: Credentials): String? {
        val creds = Demo.resolve(login)
        try {
            XtreamClient(creds).login()
        } catch (e: Exception) {
            return e.message ?: "Couldn't sign in with those details."
        }
        if (creds.sameAccount(credentials)) {
            credentials = creds
            Prefs.saveCredentials(context, creds)
        }
        keepAccount(creds)
        return null
    }

    /**
     * Switches a saved account on (2.91). Only one is on at a time, so the current one goes off: its stream stops and
     * the other account's channels and guide download fresh.
     */
    fun switchAccount(creds: Credentials) {
        if (creds.sameAccount(credentials)) return
        clearAccountData()
        credentials = creds
        demoChanged()
        Prefs.saveCredentials(context, creds)
        val downloads = listOfNotNull(refreshJob, guideJob)
        viewModelScope.launch {
            // The old account's downloads finish cancelling first, so none of its channels land in the new one.
            downloads.forEach { it.cancelAndJoin() }
            if (!creds.sameAccount(credentials)) return@launch
            // M3U (2.96): the refresh downloads the playlist, which is the check, so it isn't fetched twice.
            if (creds.isM3U) account = AccountInfo.m3u else runCatching { account = XtreamClient(creds).login() }
            refresh(force = true)
        }
    }

    /** Removes a saved account that isn't on. */
    fun removeAccount(creds: Credentials) {
        if (creds.sameAccount(credentials)) return
        accounts = accounts.filterNot { it.sameAccount(creds) }
        Prefs.saveAccounts(context, accounts)
    }

    /** Adds or updates a saved login, keeping its place in the list. */
    private fun keepAccount(creds: Credentials, replacing: Credentials? = null) {
        if (creds.server == "demo") return
        val list = accounts.toMutableList()
        val at = list.indexOfFirst { it.sameAccount(replacing) || it.sameAccount(creds) }
        if (at >= 0) list[at] = creds else list.add(creds)
        accounts = list.distinctBy { it.server + "|" + it.username }
        Prefs.saveAccounts(context, accounts)
    }

    /** Signs out of the account that's on and forgets it; the next saved account (if any) switches on. */
    fun signOut() {
        val old = credentials
        clearAccountData()
        credentials = null
        Demo.active = false
        Prefs.saveCredentials(context, null)
        accounts = accounts.filterNot { it.sameAccount(old) }
        Prefs.saveAccounts(context, accounts)
        accounts.firstOrNull()?.let { switchAccount(it) } ?: HomeChannel.remove(context)
    }

    private fun clearAccountData() {
        refreshJob?.cancel()
        guideJob?.cancel()
        dayJob?.cancel()
        gapJob?.cancel()
        clutchClear?.cancel()
        stopMultiview()
        Playback.stop()
        Cast.stopMedia()
        Cache.clear(context)
        GuideRefresh.clear(context)
        rawCategories = emptyList(); rawChannels = emptyList(); categoryTree = emptyList()
        channelsByCategory = emptyMap(); channelById = emptyMap()
        pinned = null
        nowPlaying = null
        channels = emptyList(); categories = emptyList(); matches = emptyMap(); guide = emptyMap(); account = null
        guideStatus = null
        extraBroadcasts = emptyMap()
        updatedAt = null
        homeDay = 0; dayGames = emptyMap(); dayLoading = false
        gapTried.clear()
        clutch = null; clutchShown.clear()
    }

    // MARK: Loading

    /**
     * Channels and guide come from the saved copy while it's newer than Settings › Updates says (12 hours by default);
     * scores are always fetched. `force` downloads everything now.
     */
    fun refresh(force: Boolean = false) {
        if (loading) return
        val creds = credentials ?: return
        val owner = creds.server + "|" + creds.username
        refreshJob = viewModelScope.launch {
            loading = true
            error = null
            try {
                val client = XtreamClient(creds)
                val stored = withContext(Dispatchers.IO) { Cache.loadLive(context) }
                    ?.takeIf { it.server == owner && it.channels.isNotEmpty() }
                val saved = if (force) null else stored?.takeIf { it.savedAt >= lastUpdateSlot() }
                if (saved != null) {
                    // The saved guide is read alongside the channels and shown before today's scores come in (which
                    // can take a while on a slower TV), so the EPG is there straight away after an update or reopen.
                    val savedGuide = async(Dispatchers.IO) { Cache.loadGuide(context) }
                    val savedSched = async(Dispatchers.IO) { Cache.loadSchedule(context, Espn.sportsDay()) }
                    rawCategories = saved.categories
                    rawChannels = saved.channels
                    applyFilters()
                    // Last time's streams, shown straight away while today's scores load and matching runs again.
                    val lastMatches = withContext(Dispatchers.IO) { Cache.loadMatches(context, channelById) }
                    if (matches.isEmpty() && lastMatches.isNotEmpty()) matches = lastMatches
                    val cachedSched = savedSched.await()
                    if (allGames.isEmpty() && cachedSched.games.isNotEmpty()) {
                        allGames = cachedSched.games
                        leagueLogos = cachedSched.logos
                        updateGames(visible(allGames) + games.filter { it.id.startsWith("guide-") })
                    }
                    updatedAt = saved.savedAt
                    loading = false
                    if (creds.isM3U) account = AccountInfo.m3u else launch { runCatching { account = client.login() } }
                    vod.check()
                    val g = savedGuide.await()
                    if (g.isNotEmpty()) { guide = g; matchGuideSports() }
                    loadScores()    // matches today's games with the guide already in place
                    loadBroadcasts()
                    guideFileSeen = Cache.guideSavedAt(context)
                    // 3.63: checked on every open: a download when the guide runs low, else an hourly "changed?" check.
                    val action = if (force) GuideRefresh.Action.DOWNLOAD else guideAction()
                    if (action != GuideRefresh.Action.NONE) startGuide(client, action)
                    return@launch
                }
                // Channels are due again (or you asked): until the new list is in, show the saved channels and guide
                // (when there are any), so the EPG isn't empty while the provider's list downloads.
                if (stored != null && rawChannels.isEmpty()) {
                    val savedGuide = async(Dispatchers.IO) { Cache.loadGuide(context) }
                    val savedSched = async(Dispatchers.IO) { Cache.loadSchedule(context, Espn.sportsDay()) }
                    rawCategories = stored.categories
                    rawChannels = stored.channels
                    applyFilters()
                    val cachedSched = savedSched.await()
                    if (allGames.isEmpty() && cachedSched.games.isNotEmpty()) {
                        allGames = cachedSched.games
                        leagueLogos = cachedSched.logos
                        updateGames(visible(allGames) + games.filter { it.id.startsWith("guide-") })
                    }
                    val g = savedGuide.await()
                    if (g.isNotEmpty() && guide.isEmpty()) { guide = g; matchGuideSports() }
                }
                // M3U (2.96): downloading the playlist below is the check, so it isn't fetched twice.
                if (creds.isM3U) account = AccountInfo.m3u else runCatching { account = client.login() }
                downloadingChannels = true
                val (cats, chans) = try { client.live() } finally { downloadingChannels = false }
                // The hourly check usually finds the same list: then nothing on screen is rebuilt.
                val changed = cats != rawCategories || chans != rawChannels
                if (changed) {
                    rawCategories = cats
                    rawChannels = chans
                    applyFilters()
                }
                if (guide.isEmpty()) {
                    val g = withContext(Dispatchers.IO) { Cache.loadGuide(context) }
                    if (g.isNotEmpty() && guide.isEmpty()) guide = g
                }
                loadScores()
                loadBroadcasts()
                updatedAt = System.currentTimeMillis()
                withContext(Dispatchers.IO) { Cache.saveLive(context, owner, cats, chans) }
                loading = false
                ConnLog.add(if (changed) "Channel list changed: ${chans.size} channels" else "Channel list unchanged")
                vod.check()
                val action = if (force) GuideRefresh.Action.DOWNLOAD else guideAction()
                if (action != GuideRefresh.Action.NONE) startGuide(client, action)
                // New channels (an event channel added today) are matched straight away, without waiting for the guide.
                else if (changed) rematch(timed = true)
            } catch (e: Exception) {
                error = e.message ?: "Couldn't load your channels."
            } finally {
                loading = false
            }
        }
        // Scores every minute while a game is live or starts within 15 minutes, otherwise every 5 minutes; nothing
        // while the app isn't on screen (it catches up as soon as it's back).
        // Started once: the loop also starts the hourly refreshes, so a refresh mustn't cancel it.
        if (scoresJob?.isActive == true) return
        watchFullScreen()
        scoresJob = viewModelScope.launch {
            while (true) {
                delay(60_000)
                if (!onScreen) continue
                refreshIfDue()
                // 2.67 (Sunny): nothing in full screen (multiview excepted): no scores, no connection count, so the
                // pages behind the player don't redraw. Caught up the moment full screen closes (below).
                if (behindFullScreen) { missedWhileFull = true; clutchScores(); continue }
                val soon = System.currentTimeMillis() + 15 * 60_000L
                val busy = allGames.any { it.state == GameState.LIVE || (it.state == GameState.UPCOMING && (it.start ?: Long.MAX_VALUE) < soon) }
                // 3.118 Hide scores: no minute-by-minute live checks, the list only every 5 minutes. Clutch Alert (if
                // on, while you watch) still checks its own leagues each minute, keeping only "close or not".
                if (settings.hideScores && System.currentTimeMillis() - lastScores < 290_000) { clutchScores(); continue }
                if (!busy && System.currentTimeMillis() - lastScores < 290_000) continue
                lastScores = System.currentTimeMillis(); runCatching { loadScores() }
                // While something plays, the connection count is checked every 5 minutes too (3.129: was every
                // minute, a full login each time); 20 seconds after each switch it's checked anyway (checkAccountSoon).
                if ((pinned != null || nowPlaying != null) && System.currentTimeMillis() - lastAccountCheck > 290_000) refreshAccount()
            }
        }
    }

    /**
     * The second source of broadcasters (official NHL, NBA and MLB schedules and the rights table), so a game also
     * lists its Sportsnet, TSN, Sky… channels and their 4K feeds, like the Apple apps. Fetched once per refresh,
     * in the background; the games are matched again when it's in.
     */
    private fun loadBroadcasts() {
        val todays = games.filter { !it.id.startsWith("guide-") }
        if (todays.isEmpty() || isDemo) return
        broadcastsJob?.cancel()
        broadcastsJob = viewModelScope.launch {
            val found = runCatching { BroadcastSources.fetch(context, todays) }.getOrNull() ?: return@launch
            extraBroadcasts = found
            rematch()
        }
    }

    private suspend fun loadScores() {
        // Hidden sports and leagues are switched off: no scores fetched, nothing matched.
        // The demo login (Play's reviewers, store screenshots) gets invented games instead of today's real ones.
        if (isDemo) {
            val (demoList, logos) = Demo.schedule()
            val list = ScoreGate.clean(demoList)
            allGames = list
            leagueLogos = logos
            val signature = list.joinToString("|") { it.id + it.state.name }
            val unchanged = signature == scheduleSignature && matches.isNotEmpty()
            scheduleSignature = signature
            updateGames(visible(list) + games.filter { it.id.startsWith("guide-") })
            if (!unchanged) rematch()
            checkClutch(list)
            return
        }
        val active = activeLeagues()
        val res = Espn.scheduleDetailed(context, active)
        failedScheduleLeagues = res.failedLeagues
        val keptCached = allGames.filter { it.league.id in res.failedLeagues && !it.id.startsWith("guide-") }
        val merged = (res.games + keptCached).sortedBy { it.start ?: Long.MAX_VALUE }
        allGames = merged
        if (res.logos.isNotEmpty()) leagueLogos = leagueLogos + res.logos

        val today = Espn.sportsDay()
        viewModelScope.launch(Dispatchers.IO) {
            Cache.saveSchedule(context, today, merged, res.logos)
        }
        if (res.failedLeagues.isEmpty()) {
            if (error == scoresNotice || error == guideNotice) error = null
            if (prefetchedFutureDay != today) {
                prefetchedFutureDay = today
                viewModelScope.launch(Dispatchers.IO) {
                    for (offset in 1..3) {
                        runCatching { Espn.scheduleOn(Espn.dayAfter(offset), active, context = context) }
                    }
                }
            }
        } else {
            error = if (merged.isEmpty()) guideNotice else scoresNotice
        }

        // Nothing changed since last minute (same games, same states, only scores ticking): just update the cards.
        val signature = merged.joinToString("|") { it.id + it.state.name } + "|" + res.failedLeagues.sorted().joinToString(",")
        val unchanged = signature == scheduleSignature && matches.isNotEmpty()
        scheduleSignature = signature
        // Guide-built events (pickleball or guide-fallback sports) stay put until rematch rebuilds them.
        updateGames(visible(merged) + games.filter { it.id.startsWith("guide-") })
        if (!unchanged) rematch()
        if (res.games.isNotEmpty()) checkClutch(merged)
        // 3.139: the Android TV home screen row of games (the leagues that failed outright show nothing, not old scores).
        val fresh = res.games.filter { it.league.id !in res.failedLeagues }
        viewModelScope.launch(Dispatchers.IO) { HomeChannel.publish(context, fresh, leagueLogos, settings, fromApp = true) }
    }

    /**
     * 3.139: a card on the Android TV home screen row: courtside://game/nba-401585123 opens that game's feed screen,
     * courtside://sport/BASKETBALL opens that sport on Home. Waits for today's games if the app was just started.
     */
    fun openLink(uri: android.net.Uri) {
        remotePressed()   // 3.170: what you picked wins over opening the last channel
        if (credentials == null) return
        when (uri.host) {
            "sport" -> {
                val sport = Sport.entries.firstOrNull { it.name == uri.lastPathSegment } ?: return
                closePlayer()
                openGameId = null; restoreEpg = false
                tab = Tab.HOME
                homeSelection = HomeSelection.OfSport(sport); pickedSport = true
                // 3.140: the reopen cover then waits for that sport's list, not the screen saved at close.
                if (startCover) restoreHome = "side"
            }
            "game" -> {
                val id = uri.lastPathSegment?.takeIf { it.isNotEmpty() } ?: return
                closePlayer()
                restoreEpg = false
                restoreHome = null; ready()   // 3.140: no reopen cover while the game screen opens
                tab = Tab.HOME
                viewModelScope.launch {
                    val ok = withTimeoutOrNull(30_000) { androidx.compose.runtime.snapshotFlow { games.any { it.id == id } }.first { it } }
                    if (ok == null) return@launch
                    val g = games.firstOrNull { it.id == id } ?: return@launch
                    tab = Tab.HOME
                    homeSelection = HomeSelection.OfLeague(g.league.id); pickedSport = true
                    homeDay = 0
                    openGame(id)
                }
            }
        }
    }

    /**
     * Channel sports (Fighting, pickleball…) come from the guide only, so they don't need today's scores: on reopen
     * they're matched from the saved guide straight away instead of waiting for the scores to download.
     */
    private suspend fun matchGuideSports() {
        val ch = indexed
        val gd = guide
        val measured = measuredQuality
        val now = System.currentTimeMillis()
        val active = activeLeagues().map { it.id }.toSet()
        val (gs, ms) = withContext(background) {
            val extra = mutableListOf<Game>()
            val m = HashMap<String, List<StreamMatch>>()
            for (league in League.all) {
                if (league.path.isNotEmpty() || league.id !in active) continue
                val (g, found) = Matcher.guideEvents(league, ch, gd, measured, now)
                extra += g
                m.putAll(found)
            }
            extra to m
        }
        if (gs.isEmpty()) return
        updateGames(games.filter { !it.id.startsWith("guide-") } + gs)
        matches = matches + ms
    }

    private suspend fun loadGuide(client: XtreamClient, action: GuideRefresh.Action = GuideRefresh.Action.DOWNLOAD) {
        val creds = credentials ?: return
        val wanted = channels.mapNotNull { it.epgId.ifEmpty { null } }.toSet()
        if (wanted.isEmpty()) {
            if (channels.isNotEmpty()) guideStatus = if (creds.isM3U)
                "This playlist doesn't link its channels to a guide (no tvg-id)." else "Your provider doesn't link its channels to a guide."
            return
        }
        val job = kotlin.coroutines.coroutineContext[kotlinx.coroutines.Job]
        // A check that finds nothing new shows no progress bar (it's one small request).
        val download = action == GuideRefresh.Action.DOWNLOAD
        if (download) { guideLoading = true; guideProgress = null; guideMegabytes = 0 }
        var changed = false
        try {
            runCatching {
                // 3.63: 12 hours ahead (GuideRefresh.AHEAD), only the wanted channels: light on a 2 GB TV.
                val result = GuideRefresh.fetch(context, creds, wanted, action) { read, total ->
                    // A stream started: stop reading (the download starts again once it's closed).
                    if (job?.isActive == false) throw java.io.InterruptedIOException("paused")
                    viewModelScope.launch {
                        guideLoading = true
                        guideMegabytes = (read / 1_048_576).toInt()
                        guideProgress = if (total > 0) (read.toFloat() / total).coerceIn(0f, 1f) else null
                    }
                }
                guideFileSeen = Cache.guideSavedAt(context)
                guideStatus = null
                if (result is GuideRefresh.Result.Fresh) {
                    // 3.66: don't bump updatedAt here — updatedAt drives the 6-hour channel-list refresh slots.
                    // Only the channels whose programmes changed get new lists; nothing changed = nothing redrawn.
                    val merged = GuideRefresh.merged(guide, result.guide)
                    if (merged != null) { guide = merged; changed = true; gapTried.clear() }
                    else ConnLog.add("Guide downloaded: no changes")
                }
            }.onFailure { e ->
                // Our own messages only (never an address): no guide address, a guide file that couldn't be read…
                if (e is XtreamException) { guideStatus = e.message; ConnLog.add("Guide: ${e.message}") }
            }
        } finally {
            guideLoading = false
        }
        if (job?.isActive == false || !changed) return
        rematch(timed = true)
    }

    /** Back in front: the background job (GuideWorker) may have saved a newer guide while the app was away. */
    private fun reloadGuideIfNewer() {
        val saved = Cache.guideSavedAt(context)
        if (saved <= guideFileSeen || guideLoading || guideJob?.isActive == true || loading) return
        guideFileSeen = saved
        viewModelScope.launch {
            val g = withContext(Dispatchers.IO) { Cache.loadGuide(context) }
            if (g.isEmpty()) return@launch
            val merged = GuideRefresh.merged(guide, g) ?: return@launch
            guide = merged
            gapTried.clear()
            ConnLog.add("Guide refreshed in the background")
            rematch()
        }
    }

    /** 3.63: channels already asked about (epg id → when), so a channel the provider has nothing for isn't asked again for half an hour. */
    private val gapTried = HashMap<String, Long>()
    private var gapJob: kotlinx.coroutines.Job? = null

    /**
     * 3.63: channels on screen with nothing on now in the guide file get their next few programmes straight from the
     * provider (Xtream's short EPG), a few at a time. Not for M3U playlists or portals (no such call).
     */
    fun fillGuideGaps(list: List<Channel>) {
        val creds = credentials ?: return
        if (creds.isM3U || creds.isStalker || isDemo || gapJob?.isActive == true || guideLoading) return
        val now = System.currentTimeMillis()
        val g = guide
        val todo = list.asSequence()
            .filter { it.epgId.isNotEmpty() && g[it.epgId]?.on(now) == null && now - (gapTried[it.epgId] ?: 0L) > 30 * 60_000L }
            .distinctBy { it.epgId }.take(24).toList()
        if (todo.isEmpty()) return
        for (c in todo) gapTried[c.epgId] = now
        gapJob = viewModelScope.launch {
            val client = XtreamClient(creds)
            val found = HashMap<String, List<Programme>>()
            for (pair in todo.chunked(2)) {
                val got = pair.map { c -> async { c to runCatching { client.shortGuide(c.id) }.getOrDefault(emptyList()) } }.awaitAll()
                for ((c, progs) in got) {
                    val upcoming = progs.filter { it.end > now }
                    if (upcoming.isNotEmpty()) found[c.epgId] = upcoming
                }
            }
            if (found.isEmpty() || credentials != creds) return@launch
            val current = guide
            guide = current + found.mapValues { (id, fresh) ->
                ((current[id] ?: emptyList()) + fresh).distinctBy { it.start }.sortedBy { it.start }
            }
            ConnLog.add("Filled in the guide for ${found.size} of ${todo.size} channels from the provider")
            rematch()
        }
    }

    /** `timed`: after a channel or guide download, the time it took goes in the connection log. */
    private suspend fun rematch(timed: Boolean = false) {
        val started = System.nanoTime()
        val g = games
        val ch = indexed
        val tables = matchTables
        val gd = guide
        val rec = recent.toSet()
        val extras = extraBroadcasts
        val measured = measuredQuality
        val now = System.currentTimeMillis()
        val active = activeLeagues().map { it.id }.toSet()
        val (found, guideGames) = withContext(background) {
            val scheduled = g.filter { !it.id.startsWith("guide-") }
            val m = Matcher.matchAll(scheduled, ch, gd, measured, rec, now, extras, tables).toMutableMap()
            // Only sports with no schedule feed at all (pickleball…) get cards from the TV guide. Sports with a feed (NFL, NBA…)
            // never do, even when ESPN fails (3.106): replays and old games in the guide showed up as live games with no score.
            val extra = mutableListOf<Game>()
            for (league in League.all) {
                if (league.id !in active) continue
                if (league.path.isNotEmpty()) continue
                val (gs, ms) = Matcher.guideEvents(league, ch, gd, measured, now)
                extra += gs
                m.putAll(ms)
            }
            m to extra
        }
        if (guideGames.isNotEmpty() || games.any { it.id.startsWith("guide-") }) {
            updateGames(visible(allGames) + guideGames)
        }
        matches = found
        if (timed) ConnLog.add("Matched streams to ${g.size} games in ${(System.nanoTime() - started) / 1_000_000} ms")
        withContext(Dispatchers.IO) { Cache.saveMatches(context, found) }
    }

    /**
     * Before 3.26, adult categories were put in Settings › Hide & Lock the first time they were seen. That
     * stopped, so those go back out of Hidden once (ones you hid yourself stay).
     */
    private fun releaseAutoHiddenAdult() {
        val auto = settings.adultHandled.split("\n").filter { it.isNotEmpty() }.toSet()
        if (auto.isEmpty()) return
        settings.hiddenCategories = hiddenCategoryIds.filter { it !in auto }.joinToString("\n")
        settings.adultHandled = ""
    }

    /** Hides what's in Settings › Hide & Lock, everywhere (called again when it changes). */
    suspend fun applyFilters() {
        releaseAutoHiddenAdult()
        val hiddenCats = hiddenCategoryIds.toSet()
        val hiddenChans = hiddenChannelIds.toSet()
        val rawCats = rawCategories
        val rawChans = rawChannels
        // All of it off the main thread: tens of thousands of channels on a big provider (slow on a Fire TV Stick).
        class Filtered(val cats: List<ChannelCategory>, val tree: List<CategoryGrouping.Node>, val list: List<Channel>,
            val byCat: Map<String, List<Channel>>, val byId: Map<Int, Channel>, val indexed: List<Matcher.Indexed>,
            val tables: Matcher.Tables)
        val f = withContext(Dispatchers.Default) {
            val cats = rawCats.filter { it.id !in hiddenCats }
            val kept = cats.map { it.id }.toSet()
            val list = rawChans.filter { it.categoryId in kept && it.id !in hiddenChans }
            // Hidden groups ("__node:" ids) leave the tree; their categories stay wherever else they're listed.
            fun prune(nodes: List<CategoryGrouping.Node>): List<CategoryGrouping.Node> =
                nodes.filter { it.id !in hiddenCats }.map { if (it.isGroup) it.copy(children = prune(it.children)) else it }
            val idx = list.map { Matcher.Indexed(it) }
            Filtered(cats, prune(CategoryGrouping.build(cats)), list, list.groupBy { it.categoryId }, list.associateBy { it.id },
                idx, Matcher.tables(idx))
        }
        categories = f.cats
        categoryTree = f.tree
        channels = f.list
        channelsByCategory = f.byCat
        channelById = f.byId
        indexed = f.indexed
        matchTables = f.tables
    }

    /**
     * 3.118 Hide scores (Sunny; since 3.156 the Live scores switch, turned round): on = scores are dropped as soon as a game list arrives (ScoreGate), the ones already
     * in memory and on disk are wiped now, and the minute-by-minute live score checks stop (the list is refreshed
     * every 5 minutes, only for live/finished). Off = scores come back with the next download, straight away.
     */
    fun setHideScores(on: Boolean) {
        settings.hideScores = on
        applyScores()
    }

    private fun applyScores() {
        val off = settings.hideScores
        if (off == ScoreGate.hidden) return
        ScoreGate.hidden = off
        if (off) {
            Espn.recent.clear(); Espn.later.clear()
            allGames = ScoreGate.clean(allGames)
            updateGames(ScoreGate.clean(games))
            dayGames = dayGames.mapValues { ScoreGate.clean(it.value) }
            clutch = clutch?.withoutScores()
            viewModelScope.launch(Dispatchers.IO) { Cache.saveSchedule(context, Espn.sportsDay(), emptyList(), emptyMap()) }
        } else {
            Espn.recent.clear(); Espn.later.clear()
            dayGames = emptyMap()
            if (credentials != null) viewModelScope.launch { lastScores = System.currentTimeMillis(); runCatching { loadScores() } }
        }
    }

    // Parental PIN (3.157): see ChannelLock.
    /** Multiview tiles don't ask for the PIN: true (and a notice) when this channel has to be opened on its own first. */
    private fun lockedTile(channel: Channel?): Boolean {
        if (channel == null || !lock.blocks(channel)) return false
        notice = "Open ${channel.name} on its own first: it asks for the parental PIN"
        return true
    }
    /** Up/down and "next stream" pass over locked channels until the PIN has been entered. */
    private fun stepLineup(item: NowPlaying): List<Channel> =
        item.lineup.filter { it.id == item.channel.id || !lock.blocks(it) }

    /** Settings › Hide & Lock › Parental PIN. */
    fun setPinLock(on: Boolean) {
        settings.pinLock = on
        lock.close()
    }
    /** The hold menu on a channel; unlocking asks for the PIN. */
    fun setLocked(ch: Channel, on: Boolean) = setLocked(ch.name, mapOf(lock.key(ch) to ch.name), on)
    /** The live categories behind a row of the category list: one, or every one in a folder. */
    fun categoriesAt(id: String): List<ChannelCategory> =
        CategoryGrouping.find(id, categoryTree)?.categories ?: categories.filter { it.id == id }
    fun setLocked(name: String, cats: List<ChannelCategory>, on: Boolean) {
        val ids = cats.map { it.id }.toSet()
        setLocked(name, cats.associate { lock.key(it) to it.name }, on,
            if (on) rawChannels.filter { it.categoryId in ids }.map { lock.key(it) }.toSet() else emptySet())
    }
    fun setVodLocked(name: String, cats: List<VodCategory>, on: Boolean) =
        setLocked(name, cats.associate { it.key to it.label }, on)
    private fun setLocked(name: String, items: Map<String, String>, on: Boolean, also: Set<String> = emptySet()) {
        if (on) {
            lock.lock(items, also)
            notice = "$name is locked. Opening it asks for the PIN."
        } else lock.withPin {
            lock.unlock(items.keys)
            notice = "$name is unlocked"
        }
    }
    /** Everything locked, for Settings › Hide & Lock: what you locked, and the categories that start out locked (key → name). */
    fun lockedList(): List<Pair<String, String>> {
        if (!lock.on) return emptyList()
        val all = LinkedHashMap<String, String>()
        for (c in rawCategories) if (lock.locked(c)) all[lock.key(c)] = c.name
        for (c in vod.movieCategories + vod.seriesCategories) if (lock.locked(c)) all[c.key] = c.label
        all.putAll(lock.chosen)
        return all.toList().sortedBy { it.second.lowercase() }
    }
    fun unlockFromList(key: String, name: String) = setLocked(name, mapOf(key to name), false)

    fun filtersChanged() {
        viewModelScope.launch { applyFilters(); rematch() }
    }

    private fun visible(list: List<Game>): List<Game> {
        val hidden = settings.hiddenLeagueSet
        return list.filter { it.league.id !in hidden }
    }

    fun leagueFilterChanged() {
        // A later day's list follows a hidden or shown league too.
        dayGames = emptyMap()
        homeDay.takeIf { it > 0 }?.let { homeDay = 0; showDay(it) }
        updateGames(visible(allGames))
        viewModelScope.launch { rematch() }
    }

    fun recordQuality(channelId: Int, label: String) {
        if (label.isEmpty() || measuredQuality[channelId] == label) return
        measuredQuality = measuredQuality + (channelId to label)
        // Shown on the stream straight away; the order catches up at the next rematch.
    }

    /** Each channel's HDR kind ("HDR10", "HLG", "Dolby Vision"), once it has played; shown with its other tags. */
    var measuredHdr by mutableStateOf<Map<Int, String>>(emptyMap())

    fun recordHdr(channelId: Int, label: String) {
        if (label.isEmpty() || measuredHdr[channelId] == label) return
        measuredHdr = measuredHdr + (channelId to label)
    }

    fun recordAudio(channelId: Int, label: String) {
        if (label.isEmpty() || measuredAudio[channelId] == label) return
        measuredAudio = measuredAudio + (channelId to label)
    }

    fun recordFrameRate(channelId: Int, fps: Float) {
        if (fps <= 0f || measuredFrameRate[channelId] == fps) return
        measuredFrameRate = measuredFrameRate + (channelId to fps)
    }

    // MARK: Lists

    fun games(sport: Sport): List<Game> = home.bySport[sport] ?: emptyList()

    /**
     * A channel sport's games for its channel list: the sport's own channels, and shows on now. A show later today is
     * left out, because the list shows what each channel has on now (2.74: a boxing show at 9 put a channel showing
     * MotoGP under Fighting at 1).
     */
    fun channelSportGames(sport: Sport): List<Game> {
        val now = System.currentTimeMillis()
        return games(sport).filter { it.isChannel || (it.start ?: Long.MAX_VALUE) <= now }
    }

    fun gamesIn(leagueId: String): List<Game> = home.byLeague[leagueId] ?: emptyList()

    /** A sport's leagues that are switched on. */
    fun leagues(sport: Sport): List<League> {
        val hidden = settings.hiddenLeagueSet
        return sport.leagues.filter { it.id !in hidden }
    }

    /** Favourites first, then sports with live games, then upcoming, then finished-only, then none; no hidden ones. */
    fun orderedSports(): List<Sport> = home.sports

    /** The leagues that are switched on (not hidden, and their sport not hidden). */
    fun activeLeagues(): List<League> {
        val sports = settings.hiddenSportSet
        val leagues = settings.hiddenLeagueSet
        return League.all.filter { it.sport !in sports && it.id !in leagues }
    }

    /** Favourite a sport (it moves to the top of the Sports tab). Free (3.170). */
    fun toggleFavoriteSport(sport: Sport) {
        settings.toggleFavorite(sport)
    }

    /** Hide (switch off) or show a sport: nothing is fetched or matched for it while hidden. */
    fun setSportHidden(sport: Sport, hidden: Boolean) {
        settings.setHidden(sport, hidden)
        scheduleSignature = ""
        invalidateDayGames()
        viewModelScope.launch { runCatching { loadScores() } }
    }

    fun setLeagueHidden(id: String, hidden: Boolean) {
        settings.setLeagueHidden(id, hidden)
        scheduleSignature = ""
        invalidateDayGames()
        viewModelScope.launch { runCatching { loadScores() } }
    }

    fun pinnedIsFrom(gameId: String): Boolean {
        val id = pinned?.channel?.id ?: return false
        return streams(gameId).any { it.channel.id == id }
    }

    /** The streams shown on a game's card: local stations and guesses left out, unless that's all there is. */
    private var redZoneFor: List<Channel>? = null
    private var redZoneList: List<Channel> = emptyList()

    /** NFL RedZone channels (their name says RedZone or Red Zone), worked out once per channel list. */
    fun redZoneChannels(): List<Channel> {
        val all = channels
        if (redZoneFor !== all) {
            redZoneFor = all
            redZoneList = all.filter { val n = it.name.lowercase(); "redzone" in n || "red zone" in n }
        }
        return redZoneList
    }

    /**
     * NFL RedZone as a game (2.41): while an NFL game is live, Home shows it as a card that opens a game screen with
     * its channels grouped like any game's streams (4K, USA, Canada…). It isn't in `games`; [game] finds it.
     */
    fun redZoneGame(): Game? {
        val n = redZoneChannels().size
        if (n == 0) return null
        val nfl = League.all.firstOrNull { it.id == "nfl" } ?: return null
        return Game(REDZONE_ID, nfl, null, GameState.LIVE, "Live", Team.none, Team.none, emptyList(), isEvent = true,
            eventTitle = "NFL RedZone", eventDetail = if (n == 1) "1 channel" else "$n channels")
    }

    /** A game by id: today's games, or RedZone. */
    fun game(id: String): Game? = games.firstOrNull { it.id == id } ?: if (id == REDZONE_ID) redZoneGame() else null

    private var redZoneMatchesFor: List<Channel>? = null
    private var redZoneQualityFor: Map<Int, String>? = null
    private var redZoneMatchList: List<StreamMatch> = emptyList()

    /** The RedZone channels as streams (quality from the name, or as measured). */
    private fun redZoneMatches(): List<StreamMatch> {
        val rz = redZoneChannels()
        if (redZoneMatchesFor !== rz || redZoneQualityFor !== measuredQuality) {
            redZoneMatchesFor = rz
            redZoneQualityFor = measuredQuality
            redZoneMatchList = rz.map { ch ->
                val q = measuredQuality[ch.id]?.let { it to when (it) { "4K" -> 4; "1080p" -> 3; "720p", "HD" -> 2; else -> 1 } }
                    ?: Matcher.quality(Matcher.Indexed(ch).tokenSet)
                StreamMatch(ch, "RedZone channel", 3, q.first, q.second, false, false, false, Matcher.country(ch))
            }.sortedByDescending { it.qualityRank }
        }
        return redZoneMatchList
    }

    fun mainStreams(gameId: String): List<StreamMatch> = if (gameId == REDZONE_ID) redZoneMatches() else home.main[gameId] ?: run {
        val all = matches[gameId] ?: emptyList()
        all.filter { !it.hidden }.ifEmpty { all }
    }

    /** What's on a channel now and next. */
    class NowNext(val now: Programme?, val next: Programme?, internal val list: List<Programme>?, internal val from: Long, internal val until: Long)

    private val nowNextCache = HashMap<String, NowNext>()

    /**
     * What's on now and next, for the EPG rows: worked out once per programme and kept until it ends (or the guide
     * is downloaded again), instead of searching the channel's whole guide for every row each time it's drawn.
     */
    fun nowNext(channel: Channel): NowNext {
        val list = guide[channel.epgId]
        val t = System.currentTimeMillis()
        nowNextCache[channel.epgId]?.let { if (it.list === list && t >= it.from && t < it.until) return it }
        val now = list?.on(t)
        val next = now?.let { n -> list.getOrNull(list.firstStartingAtOrAfter(n.end)) }
        val until = now?.end ?: list?.let { it.getOrNull(it.firstStartingAtOrAfter(t + 1))?.start } ?: Long.MAX_VALUE
        return NowNext(now, next, list, now?.start ?: t, until).also { nowNextCache[channel.epgId] = it }
    }

    fun currentProgramme(channel: Channel, at: Long = System.currentTimeMillis()): Programme? =
        guide[channel.epgId]?.on(at)

    fun playerTitle(item: NowPlaying): String =
        item.gameTitle ?: currentProgramme(item.channel)?.title?.ifEmpty { null } ?: item.channel.name

    /** The streams for a game screen, with SD left out when better ones exist. */
    fun streams(gameId: String): List<StreamMatch> = if (gameId == REDZONE_ID) redZoneMatches() else matches[gameId] ?: emptyList()

    // MARK: Playing

    private fun urls(channel: Channel): Pair<String, String>? {
        val c = XtreamClient(credentials ?: return null)
        val ts = c.streamUrl(channel, hls = false)
        val hls = c.streamUrl(channel, hls = true)
        return if (settings.preferHls) hls to ts else ts to hls
    }

    /**
     * Streams watched before the current one, most recent first (2.4): full screen shows them along the bottom so you
     * can flip back. A stream only counts once it has played for 5 seconds (flipping past one doesn't).
     */
    val watched = androidx.compose.runtime.mutableStateListOf<NowPlaying>()
    private var watching: NowPlaying? = null
    private var watchingSince = 0L

    private fun noteWatching(item: NowPlaying) {
        val now = System.currentTimeMillis()
        val previous = watching
        watching = item
        saveLastChannel(item)
        if (previous?.channel?.id == item.channel.id) return
        if (previous != null && now - watchingSince >= 5000) {
            watched.removeAll { it.channel.id == previous.channel.id }
            watched.add(0, previous)
            while (watched.size > HISTORY_SIZE) watched.removeAt(watched.size - 1)
        }
        watchingSince = now
    }

    /**
     * Multiview (3.16, Sunny): every stream that plays in a tile goes into the history straight away, so after
     * leaving multiview each one can be flipped back to or added to multiview again.
     */
    private fun noteInHistory(item: NowPlaying) {
        watched.removeAll { it.channel.id == item.channel.id }
        watched.add(0, item)
        while (watched.size > HISTORY_SIZE) watched.removeAt(watched.size - 1)
    }

    fun clearWatched() { watched.clear() }

    /** The streams to offer while watching [item]: the ones watched before it, most recent first. */
    fun recentStreams(item: NowPlaying, limit: Int = 6): List<NowPlaying> =
        if (Premium.locked(Premium.Feature.RECENT)) emptyList() else watched.filter { it.channel.id != item.channel.id }.take(limit)

    /** Opens a stream here, or on the Chromecast while one is connected (phone app; the phone's player then stops). */
    private fun saveLastChannel(item: NowPlaying) {
        credentials?.let { LastChannel.save(context, it, item.channel.id) }
    }

    /** MainActivity has asked once since the app process started. */
    var askedLastChannel = false
    private var openLastJob: kotlinx.coroutines.Job? = null

    /** A remote press while the channels are still loading: you're doing something else, so nothing opens by itself. */
    fun remotePressed() { openLastJob?.cancel(); openLastJob = null }

    /** 3.170: full screen on the channel watched last (TVs, Settings › Playback). */
    fun openLastChannel() {
        if (!Device.tv || !settings.openLastChannel) return
        // The last try never got as far as playing for a while: skip this once.
        if (LastChannel.opening(context)) { LastChannel.setOpening(context, false); return }
        val creds = credentials ?: return
        val id = LastChannel.due(context, creds) ?: return
        openLastJob?.cancel()
        openLastJob = viewModelScope.launch(kotlinx.coroutines.Dispatchers.Main) {
            val channel = kotlinx.coroutines.withTimeoutOrNull(15_000) {
                androidx.compose.runtime.snapshotFlow { channelById[id] }.first { it != null }
            } ?: return@launch
            if (nowPlaying != null || pinned != null || multiview || vod.playing != null) return@launch
            // Never a PIN question at start-up, and never a channel that has been hidden since.
            if (lock.locked(channel) || channel.id in hiddenChannelIds) return@launch
            openLastJob = null
            Dbg.log("open last channel ${channel.id}")
            LastChannel.setOpening(context, true)
            play(channel, lineup = channelsByCategory[channel.categoryId].orEmpty(), from = "strip")
            viewModelScope.launch {
                delay(15_000)
                LastChannel.setOpening(context, false)
            }
        }
    }

    private fun startStream(item: NowPlaying) {
        val (ts, hls) = urls(item.channel) ?: return
        if (Cast.connected) {
            Playback.stop()
            val creds = credentials ?: return
            // MAC portal (3.21): the Chromecast can't reach the phone's local relay, so it gets a fresh link itself.
            if (creds.isStalker) viewModelScope.launch {
                Stalker.link(creds, item.channel)?.let { Cast.load(it, playerTitle(item), item.channel.name, item.channel.icon) }
            } else Cast.load(XtreamClient(creds).streamUrl(item.channel, hls = true), playerTitle(item),
                item.channel.name, item.channel.icon)
        } else Playback.play(ts, hls)
        checkAccountSoon()
    }

    /** A Chromecast connected or disconnected: move what's playing there, or back to the phone. */
    fun castChanged() {
        val current = nowPlaying ?: pinned ?: return
        when {
            // 3.152: multiview's other tiles stop too, or they kept their connections open behind the Chromecast.
            Cast.connected -> { if (multiview) stopMultiview(); startStream(current) }
            onScreen -> startStream(current)
            else -> { Playback.stop(); nowPlaying = null; pinned = null }
        }
    }

    /** Plays in the player at the top (or transparent browse mode if enabled by default, 3.74). */
    fun pin(channel: Channel, gameTitle: String? = null, lineup: List<Channel> = emptyList()) {
        recent.add(channel.id)
        pinned = NowPlaying(channel, gameTitle, lineup.ifEmpty { listOf(channel) })
        noteWatching(pinned!!)
        clearClutchIfWatching()
        startStream(pinned!!)
    }

    /**
     * A channel or stream picked from a list (3.103): always goes straight to full screen. The corner player and
     * transparent browse mode only appear when you back out of full screen (`closePlayer`).
     */
    fun pick(channel: Channel, gameTitle: String? = null, lineup: List<Channel> = emptyList(), from: String) {
        val p = pinned
        if (p != null && p.channel.id == channel.id) play(channel, p.gameTitle ?: gameTitle, p.lineup.ifEmpty { lineup }, from = from)
        else play(channel, gameTitle, lineup, from = from)
    }

    /** Full screen. */
    fun play(channel: Channel, gameTitle: String? = null, lineup: List<Channel> = emptyList(), from: String = fullScreenFrom) {
        if (lock.asks(lock.locked(channel)) { play(channel, gameTitle, lineup, from) }) return
        recent.add(channel.id)
        fullScreenFrom = from
        swapGame?.let { if (it.title != gameTitle) swapGame = null }
        val item = NowPlaying(channel, gameTitle, lineup.ifEmpty { listOf(channel) })
        nowPlaying = item
        clearClutchIfWatching()
        noteWatching(item)
        startStream(item)
    }

    /** 3.172: the start over / catch-up list that's open. */
    var catchup by mutableStateOf<CatchupState?>(null)
        private set
    private var catchupLoad: Job? = null

    fun canCatchUp(channel: Channel): Boolean = channel.archiveDays > 0 && credentials?.let { !it.isM3U && !it.isStalker } == true

    fun openCatchup(channel: Channel) {
        if (Premium.gate(Premium.Feature.PAUSE)) return
        if (lock.asks(lock.locked(channel)) { openCatchup(channel) }) return
        val creds = credentials ?: return
        catchup = CatchupState(channel)
        catchupLoad?.cancel()
        catchupLoad = viewModelScope.launch {
            val result = runCatching { XtreamClient(creds).archive(channel) }
            if (catchup?.channel?.id != channel.id) return@launch
            catchup = result.fold({ CatchupState(channel, it) },
                { CatchupState(channel, error = "Couldn't get the list from the provider. Try again.") })
        }
    }

    fun closeCatchup() {
        catchupLoad?.cancel()
        catchup = null
    }

    fun playCatchup(show: Programme) {
        val state = catchup ?: return
        val archive = state.archive ?: return
        val creds = credentials ?: return
        closeCatchup()
        vod.playCatchup(state.channel, show, XtreamClient(creds).timeshiftUrl(state.channel, show, archive.zone))
    }

    /** Leaving full screen: carries on in the corner player or transparent full-screen browse mode (3.74). */
    fun closePlayer(transparent: Boolean? = null) {
        val closing = nowPlaying ?: return
        lastPlayedChannelId = closing.channel.id
        // 3.110: the transparent player is Premium; locked = always the corner player.
        backdropSession = (transparent ?: settings.backdropBrowse) && !Premium.locked(Premium.Feature.TRANSPARENT)
        nowPlaying = null
        pinned = closing
        openSwapGameOnBack(closing)
    }

    fun stopPinned() {
        Playback.stop()
        Cast.stopMedia()
        pinned = null
        backdropSession = false
        checkAccountSoon()
    }

    fun step(delta: Int) {
        val current = nowPlaying ?: return
        val list = stepLineup(current)
        if (list.size < 2) return
        val i = list.indexOfFirst { it.id == current.channel.id }.coerceAtLeast(0)
        val n = list.size
        val next = list[((i + delta) % n + n) % n]
        play(next, current.gameTitle, current.lineup)
    }

    fun stepPinned(delta: Int) {
        val current = pinned ?: return
        val list = stepLineup(current)
        if (list.size < 2) return
        val i = list.indexOfFirst { it.id == current.channel.id }.coerceAtLeast(0)
        val n = list.size
        pin(list[((i + delta) % n + n) % n], current.gameTitle, current.lineup)
    }

    /** The stream kept freezing even after restarting it: say so and move on to the next one. */
    fun skipFrozenStream() {
        val current = nowPlaying ?: pinned ?: return
        if (current.lineup.size < 2) {
            notice = "${current.channel.name} keeps freezing. Try another channel."
            return
        }
        if (nowPlaying != null) step(1) else stepPinned(1)
        notice = "${current.channel.name} kept freezing, so this is the next stream"
    }

    // MARK: Multiview (2.30, Android TV; up to four tiles since 3.9)

    /**
     * A multiview tile: what it plays, the game it's for (null for a channel with no game), and its player: slot 0 =
     * Playback (the app's own), 1–3 = `tilePlayers`. A tile keeps its slot while others come and go.
     */
    class Tile(val item: NowPlaying, val gameId: String?, val slot: Int = 0)

    var multiview by mutableStateOf(false)
        private set
    var tiles by mutableStateOf<List<Tile>>(emptyList())
        private set
    /** The tile you hear; the others are muted. */
    var soundTile by mutableStateOf(0)
        private set
    /** The big tile (layout `big`), or null for all the same size (`equal`). */
    var bigTile by mutableStateOf<Int?>(null)
        private set
    /** Where slot 0's video sits on screen (the shell draws the one main video view there); null when no tile uses it. */
    var tileBounds by mutableStateOf<androidx.compose.ui.geometry.Rect?>(null)
    /** Checking with the provider before a tile is added (3.9). */
    var addingTile by mutableStateOf(false)
        private set
    private var multiviewChecking = false
    /** Streams you picked by hand for a game: they come first for that game for the rest of the session. */
    private val pickedForGame = HashMap<String, Int>()
    private val tileFallback = arrayOfNulls<Job>(MAX_TILES)
    /**
     * Leaving with a tile on multiview's own player (2.98): its video fills the screen while the main player opens
     * the same stream underneath, muted, and takes over once it shows a picture (no gap in the sound or the picture).
     */
    var handingOver by mutableStateOf(false)
        private set
    private var handover: Job? = null

    private fun slotPlaying(slot: Int) = if (slot == 0) Playback.currentUrl != null else tilePlayers[slot - 1].isOpen
    private fun slotPicture(slot: Int) = if (slot == 0) Playback.hasPicture else tilePlayers[slot - 1].hasPicture
    fun slotStatus(slot: Int) = if (slot == 0) Playback.status else tilePlayers[slot - 1].status
    fun slotResolution(slot: Int) = if (slot == 0) Playback.resolution else tilePlayers[slot - 1].resolution
    private fun slotVolume(slot: Int, v: Float) { if (slot == 0) Playback.player.volume = v else tilePlayers[slot - 1].setVolume(v) }
    private fun slotStop(slot: Int) { if (slot == 0) Playback.stop() else tilePlayers[slot - 1].close() }
    private fun muteAllBut(index: Int) = tiles.forEachIndexed { j, t -> slotVolume(t.slot, if (j == index) 1f else 0f) }
    private fun clearTiles() {
        multiview = false
        tiles = emptyList()
        bigTile = null
        soundTile = 0
        tileBounds = null
        Playback.player.volume = 1f
        tilePlayers.forEach { it.setVolume(1f) }
    }

    /** "Watch alongside" is offered: a stream plays and multiview is on in Settings (TVs, and phones/tablets since 3.40). */
    val canWatchAlongside: Boolean
        get() = settings.multiviewChosen && !multiview && !Cast.connected && (pinned != null || nowPlaying != null)

    /** How many tiles this account and device can show: four, fewer on a plan with fewer connections, two on less powerful TVs. */
    val tileCapacity: Int get() {
        val max = account?.maxConnections?.takeIf { it > 0 && credentials?.noConnectionCount != true } ?: MAX_TILES
        return minOf(if (settings.slowDevice) 2 else MAX_TILES, max)
    }

    /** Why Add stream is greyed out, or null when it isn't. */
    val addTileBlocked: String? get() = when {
        !multiview -> null
        tiles.size >= MAX_TILES -> "Multiview shows up to $MAX_TILES streams"
        settings.slowDevice && tiles.size >= 2 -> "This device plays two streams at most"
        tiles.size >= tileCapacity -> "Your plan allows $tileCapacity connections"
        else -> null
    }

    /**
     * A game's streams for multiview, best first: no 4K, no local stations or guesses, nothing another tile plays;
     * then reliability (green, amber, no rating, red), quality (1080p, 720p, SD), favourites, English before Foreign,
     * and the game screen's order. A stream you picked by hand for this game comes first.
     */
    fun multiviewCandidates(gameId: String, avoid: Set<Int>): List<StreamMatch> {
        val game = game(gameId) ?: return emptyList()
        val all = streams(gameId).let { l -> if (settings.hideSD) l.filter { it.quality != "SD" } else l }
        val listing = StreamSections.build(all, game.league)
        val english = listing.sections.flatMap { it.streams }
        val foreignIds = listing.foreign.flatMap { it.streams }.map { it.channel.id }.toSet()
        val ordered = (english + listing.foreign.flatMap { it.streams }).distinctBy { it.channel.id }
        val favs = favoriteChannelIds.toSet()
        val picked = pickedForGame[gameId]
        fun rel(m: StreamMatch) = when (StreamStats.ratings[m.channel.id]) {
            StreamStats.Rating.GOOD -> 0; StreamStats.Rating.OK -> 1; null -> 2; StreamStats.Rating.POOR -> 3
        }
        // Less powerful TVs (Chromecast, Google TV sets) struggle to decode two 1080p streams: 720p first, then SD, then 1080p.
        fun light(rank: Int) = if (!settings.slowDevice) rank else when (rank) { 2 -> 3; 1 -> 2; 3 -> 1; else -> rank }
        return ordered.withIndex()
            .filter { (_, m) -> !isUhd(m) && !m.hidden && m.channel.id !in avoid && !lock.blocks(m.channel) }
            .sortedWith(compareBy<IndexedValue<StreamMatch>> { if (it.value.channel.id == picked) 0 else 1 }
                .thenBy { measuredAudio[it.value.channel.id] == Playback.NO_SOUND }
                .thenBy { rel(it.value) }
                .thenByDescending { light(StreamSections.qualityRank(it.value, measuredQuality)) }
                .thenBy { if (it.value.channel.id in favs) 0 else 1 }
                .thenBy { if (it.value.channel.id in foreignIds) 1 else 0 }
                .thenBy { it.index })
            .map { it.value }
    }

    /** The streams a tile's panel lists for its game (the game screen's order, 4K left out). */
    fun tileStreams(gameId: String): List<StreamMatch> {
        val game = game(gameId) ?: return emptyList()
        val all = streams(gameId).let { l -> if (settings.hideSD) l.filter { it.quality != "SD" } else l }
        val listing = StreamSections.build(all, game.league)
        return (listing.sections.flatMap { it.streams } + listing.foreign.flatMap { it.streams } + listing.extras)
            .distinctBy { it.channel.id }.filter { !isUhd(it) }
    }

    /** Channels to browse in multiview (3.9): the guide's categories, favourites first, hidden ones left out. */
    fun multiviewCategories(): List<Pair<ChannelCategory, List<Channel>>> {
        val hiddenCh = hiddenChannelIds.toSet()
        val hiddenCat = hiddenCategoryIds.toSet()
        val list = categories.filter { it.id !in hiddenCat }.mapNotNull { c ->
            val chs = channelsByCategory[c.id].orEmpty().filter { it.id !in hiddenCh }
            if (chs.isEmpty()) null else c to chs
        }
        val favs = favoriteCategoryIds.toSet()
        return list.filter { it.first.id in favs } + list.filter { it.first.id !in favs }
    }

    /** Your favourite channels, for the top of multiview's channel browser. */
    fun multiviewFavouriteChannels(): List<Channel> = favoriteChannelIds.mapNotNull { channelById[it] }

    private fun isUhd(m: StreamMatch) = m.is4K || m.quality == "4K" || measuredQuality[m.channel.id] == "4K" ||
        Categories.isUHD(m.channel.name) || Categories.isUHD(m.channel.categoryName)

    /** The game a playing stream belongs to: the open game screen's, else a game listing that channel. */
    private fun gameIdFor(item: NowPlaying): String? {
        val id = item.channel.id
        openGameId?.takeIf { g -> streams(g).any { it.channel.id == id } }?.let { return it }
        return games.filter { g -> matches[g.id].orEmpty().any { it.channel.id == id } }
            .sortedBy { if (it.title == item.gameTitle) 0 else if (it.state == GameState.LIVE) 1 else 2 }
            .firstOrNull()?.id
    }

    private fun channelMatch(ch: Channel) = StreamMatch(ch, "EPG", 0, "", 0, false, false, false, null)

    /** Hold select on an EPG channel (2.41): this channel beside the stream playing (no game). */
    fun watchChannelAlongside(ch: Channel) {
        if (!canWatchAlongside) { notice = "Start a stream first, then hold a channel to watch it alongside"; return }
        if (ch.id == pinned?.channel?.id) { notice = "${ch.name} is already playing"; return }
        // Its game, when one lists this channel (score on the tile, its other streams).
        watchAlongside(gameIdFor(NowPlaying(ch, null, emptyList())), channelMatch(ch))
    }

    /**
     * Asks the provider whether `ours` + 1 connections fit (ours are already counted as in use). M3U playlists (2.96)
     * don't report connections: true, and the provider decides.
     */
    private suspend fun connectionFree(ours: Int): Boolean {
        val creds = credentials ?: return false
        if (creds.noConnectionCount) return true
        val info = runCatching { XtreamClient(creds).login() }.getOrNull()
        if (info != null) account = info
        val max = info?.maxConnections ?: 0
        val active = info?.activeConnections ?: max
        ConnLog.add("Multiview: provider says $active/$max in use")
        if (max <= ours) {
            notice = if (ours <= 1) "No free connection for multiview" else "Your plan allows $max connections, and multiview is using them all"
            return false
        }
        // Phones and tablets (3.40, Sunny): as many tiles as the plan allows in total; the in-use count isn't asked
        // (providers often still count a stream just left, as on the iPhone), the provider decides.
        if (!Device.tv) return true
        if (max - active < 1) { notice = "No free connection for multiview ($active of $max in use)"; return false }
        return true
    }

    /**
     * Hold select › Watch alongside: multiview with the stream playing now as tile 1 and this game's stream as tile 2
     * (`pick`, or the best one for it). The provider's count is checked first: there must be a free connection.
     */
    fun watchAlongside(gameId: String?, pick: StreamMatch? = null) {
        if (Premium.gate(Premium.Feature.MULTIVIEW) || lockedTile(pick?.channel)) return
        if (multiview || multiviewChecking || nowPlaying == null && pinned == null) return
        multiviewChecking = true
        viewModelScope.launch {
            try {
                if (!connectionFree(1)) return@launch
                val first = nowPlaying ?: pinned ?: return@launch
                val candidates = if (pick != null) listOf(pick) else multiviewCandidates(gameId ?: return@launch, avoid = setOf(first.channel.id))
                val second = candidates.firstOrNull() ?: run { notice = "No other stream for this game"; return@launch }
                if (nowPlaying != null) { lastPlayedChannelId = first.channel.id; nowPlaying = null }
                pinned = first
                noteInHistory(first)
                tiles = listOf(Tile(first, gameIdFor(first), 0), Tile(NowPlaying(second.channel, null, emptyList()), gameId, 1))
                soundTile = 0
                bigTile = null
                multiview = true
                Playback.player.volume = 1f
                tilePlayers[0].setVolume(0f)
                setTile(1, second, gameId, auto = pick == null, rest = candidates.drop(1))
                // Less powerful TVs: a 1080p tile 1 moves to a 720p stream of the same game, if there is one (closed first).
                if (settings.slowDevice) gameIdFor(first)?.let { g ->
                    val current = streams(g).firstOrNull { it.channel.id == first.channel.id } ?: return@let
                    if (StreamSections.qualityRank(current, measuredQuality) < 3) return@let
                    val lighter = multiviewCandidates(g, avoid = setOf(second.channel.id))
                        .firstOrNull { StreamSections.qualityRank(it, measuredQuality) == 2 } ?: return@let
                    ConnLog.add("Multiview: tile 1 to a 720p stream (${lighter.channel.name}) on this device")
                    Playback.stop()
                    delay(1000)
                    if (multiview) setTile(0, lighter, g, auto = false, rest = emptyList())
                }
            } finally {
                multiviewChecking = false
            }
        }
    }

    /**
     * Add stream (3.9, Sunny): `pick` (a channel picked by hand) or the best stream for `gameId` joins as a new tile,
     * on a free player, once the provider says one more connection is free. Nothing else closes.
     */
    fun addTile(gameId: String?, pick: StreamMatch? = null) {
        if (!multiview || handingOver || addingTile || lockedTile(pick?.channel)) return
        addTileBlocked?.let { notice = it; return }
        val playing = tiles.map { it.item.channel.id }.toSet()
        if (pick != null && pick.channel.id in playing) { notice = "${pick.channel.name} is already playing"; return }
        val count = tiles.size
        addingTile = true
        viewModelScope.launch {
            try {
                if (!connectionFree(count)) return@launch
                if (!multiview || handingOver || tiles.size != count || count >= tileCapacity) return@launch
                val avoid = tiles.map { it.item.channel.id }.toSet()
                val candidates = if (pick != null) listOf(pick) else multiviewCandidates(gameId ?: return@launch, avoid)
                val m = candidates.firstOrNull() ?: run { notice = "No other stream for this game"; return@launch }
                val used = tiles.map { it.slot }.toSet()
                val slot = (0 until MAX_TILES).firstOrNull { it !in used } ?: return@launch
                tiles = tiles + Tile(NowPlaying(m.channel, null, emptyList()), gameId, slot)
                ConnLog.add("Multiview: added tile ${tiles.size}")
                // A player closed a moment ago (a removed tile): a second for the provider to see it gone.
                if (slotPlaying(slot)) { slotStop(slot); delay(1000) }
                slotVolume(slot, if (tiles.size - 1 == soundTile) 1f else 0f)
                if (multiview && tiles.any { it.slot == slot }) setTile(tiles.indexOfFirst { it.slot == slot }, m, gameId,
                    auto = pick == null, rest = candidates.drop(1))
            } finally {
                addingTile = false
            }
        }
    }

    /**
     * A stream from the history (3.16): beside the one playing (Watch alongside), or as a new tile while multiview is
     * open. Its game, when it still lists that channel, comes along (score on the tile, its other streams).
     */
    fun alongsideFromHistory(item: NowPlaying, target: Int? = null) {
        if (Premium.gate(Premium.Feature.MULTIVIEW)) return
        val gameId = gameIdFor(item)
        if (multiview) { placeTile(target, gameId, item.channel); return }
        val pick = channelMatch(item.channel)
        if (!canWatchAlongside) { notice = "Multiview is off in Settings › Playback"; return }
        if (item.channel.id == (nowPlaying ?: pinned)?.channel?.id) { notice = "${item.channel.name} is already playing"; return }
        watchAlongside(gameId, pick)
    }

    /** The history, minus what multiview is playing (for its browser panel). */
    fun historyForMultiview(): List<NowPlaying> {
        val playing = tiles.map { it.item.channel.id }.toSet()
        return watched.filter { it.channel.id !in playing }
    }

    /** From a browse panel: a new tile (`target` null) or tile `target` replaced, with a game's best stream or a channel. */
    fun placeTile(target: Int?, gameId: String?, channel: Channel?) {
        val pick = channel?.let { channelMatch(it) }
        when {
            target == null -> addTile(gameId, pick)
            pick != null -> replaceTile(target, pick, gameId)
            gameId != null -> swapTileToGame(target, gameId)
        }
    }

    private fun lineupFor(gameId: String?, channel: Channel): List<Channel> =
        gameId?.let { g -> tileStreams(g).map { it.channel } }?.takeIf { l -> l.any { it.id == channel.id } } ?: listOf(channel)

    /**
     * Puts a stream in a tile, on its player: the old one is closed first, then the new one opened (never more streams
     * than tiles). `auto`: picked by the app, so if it shows no picture within 7 s (or fails first) the next of
     * `rest` is tried, once.
     */
    private fun setTile(i: Int, m: StreamMatch, gameId: String?, auto: Boolean, rest: List<StreamMatch>) {
        val creds = credentials ?: return
        val slot = tiles.getOrNull(i)?.slot ?: return
        val game = gameId?.let { g -> game(g) }
        val item = NowPlaying(m.channel, game?.title, lineupFor(gameId, m.channel))
        tiles = tiles.mapIndexed { j, t -> if (j == i) Tile(item, gameId, slot) else t }
        recent.add(m.channel.id)
        noteInHistory(item)
        tileFallback[slot]?.cancel()
        if (slot == 0) {
            pinned = item
            noteWatching(item)
            // TS only in multiview: the HLS fallback could overlap with another tile's connection.
            Playback.play(XtreamClient(creds).streamUrl(m.channel, hls = false), null)
        } else {
            tilePlayers[slot - 1].open(XtreamClient(creds).streamUrl(m.channel, hls = false), m.channel.name)
        }
        checkAccountSoon()
        val next = rest.firstOrNull() ?: return
        if (!auto) return
        tileFallback[slot] = viewModelScope.launch {
            val started = System.currentTimeMillis()
            while (true) {
                delay(500)
                if (slotPicture(slot)) return@launch
                val failed = slotStatus(slot) == Playback.Status.FAILED
                if (failed || System.currentTimeMillis() - started >= 7000) break
            }
            if (!multiview) return@launch
            val index = tiles.indexOfFirst { it.slot == slot }
            if (index < 0) return@launch
            ConnLog.add("Multiview: no picture on tile ${index + 1}, trying the next stream")
            slotStop(slot)
            delay(1000)
            val now = tiles.indexOfFirst { it.slot == slot }
            if (multiview && now >= 0) setTile(now, next, gameId, auto = false, rest = emptyList())
        }
    }

    /** A channel or stream picked by hand for tile `i` (it then comes first for that game this session). */
    private fun replaceTile(i: Int, m: StreamMatch, gameId: String?) {
        if (!multiview || handingOver || tiles.getOrNull(i)?.item?.channel?.id == m.channel.id || lockedTile(m.channel)) return
        if (tiles.withIndex().any { (j, t) -> j != i && t.item.channel.id == m.channel.id }) {
            notice = "Another tile is playing ${m.channel.name}"; return
        }
        if (gameId != null) pickedForGame[gameId] = m.channel.id
        setTile(i, m, gameId, auto = false, rest = emptyList())
    }

    /** Streams list in a tile's panel: the stream you picked, which then comes first for this game this session. */
    fun swapTile(i: Int, m: StreamMatch, gameId: String) = replaceTile(i, m, gameId)

    /** Pick another game… in a tile's panel: its best stream (with the same one-time fallback). */
    fun swapTileToGame(i: Int, gameId: String) {
        if (!multiview || handingOver) return
        val avoid = tiles.withIndex().filter { it.index != i }.map { it.value.item.channel.id }.toSet()
        val candidates = multiviewCandidates(gameId, avoid)
        val first = candidates.firstOrNull() ?: run { notice = "No stream found for that game"; return }
        setTile(i, first, gameId, auto = true, rest = candidates.drop(1))
    }

    /** Select on a tile: the sound moves there; with "Make big", it also becomes the big tile (again: back to equal). */
    /** Phones and tablets (3.40): a tap moves only the sound there (like the iPhone; no big tile). */
    fun tileSound(i: Int) {
        if (i !in tiles.indices) return
        bigTile = null
        soundTile = i
        muteAllBut(i)
    }

    fun tileSelected(i: Int) {
        if (i !in tiles.indices) return
        if (settings.multiviewMakeBig) bigTile = if (soundTile == i && bigTile == i) null else i
        soundTile = i
        muteAllBut(i)
    }

    /**
     * Remove tile (3.9): with three or four, only that tile's stream stops and the rest play on; with two, the other
     * carries on as the normal single stream (like Back on it).
     */
    fun removeTile(i: Int) {
        if (!multiview || handingOver || i !in tiles.indices) return
        if (tiles.size <= 2) { leaveMultiview(keep = if (i == 0) 1 else 0); return }
        val removed = tiles[i]
        tileFallback[removed.slot]?.cancel()
        slotStop(removed.slot)
        tiles = tiles.filterIndexed { j, _ -> j != i }
        ConnLog.add("Multiview: removed tile ${i + 1}")
        bigTile = bigTile?.let { b -> if (b == i) null else if (b > i) b - 1 else b }
        soundTile = if (soundTile == i) 0 else if (soundTile > i) soundTile - 1 else soundTile
        muteAllBut(soundTile)
        if (removed.slot == 0) tileBounds = null
        checkAccountSoon()
    }

    /**
     * Back (or Remove tile with two): the tile `keep` carries on as the normal single stream in full screen, and the
     * others' streams stop. A tile on multiview's own player is handed over to the main player (2.98).
     */
    fun leaveMultiview(keep: Int = soundTile) {
        if (!multiview || handingOver) return
        val kept = tiles.getOrNull(keep)
        tileFallback.forEach { it?.cancel() }
        if (kept != null && kept.slot != 0 && tilePlayers[kept.slot - 1].isOpen && !Cast.connected) { handOver(kept); return }
        val keptSlot = kept?.slot ?: 0
        clearTiles()
        tilePlayers.forEach { it.close() }
        val item = kept?.item ?: pinned ?: return
        if (keptSlot != 0) Playback.stop()
        pinned = item
        // Phones and tablets: the kept stream carries on in the player at the top (like the iPhone's Done).
        if (Device.tv) play(item.channel, item.gameTitle, item.lineup, from = "strip")
        else if (keptSlot != 0) { noteWatching(item); startStream(item) }
        checkAccountSoon()
    }

    /**
     * A tile on multiview's own player kept (2.98, Sunny): it carries on, with its sound, full screen, while the other
     * streams close (so the provider never counts more than multiview already had) and the main player opens its
     * stream a second later, muted, underneath. Once that shows a picture (half a second more so it's moving; at most
     * 12 s), the tile closes and the main player carries on full screen.
     */
    private fun handOver(tile: Tile) {
        val creds = credentials ?: return
        val item = tile.item
        val player = tilePlayers[tile.slot - 1]
        handingOver = true
        bigTile = null
        soundTile = tiles.indexOf(tile).coerceAtLeast(0)
        player.setVolume(1f)
        Playback.player.volume = 0f
        Playback.stop()
        tilePlayers.forEach { if (it !== player) it.close() }
        handover = viewModelScope.launch {
            delay(1000)
            if (!multiview) return@launch
            pinned = item
            noteWatching(item)
            ConnLog.add("Multiview: opening ${item.channel.name} on the main player before closing its tile")
            Playback.play(XtreamClient(creds).streamUrl(item.channel, hls = false), null)
            val started = System.currentTimeMillis()
            var pictureAt = 0L
            while (multiview && System.currentTimeMillis() - started < 12_000) {
                if (Playback.status == Playback.Status.FAILED) break
                if (Playback.hasPicture) {
                    if (pictureAt == 0L) pictureAt = System.currentTimeMillis()
                    if (System.currentTimeMillis() - pictureAt >= 500) break
                }
                delay(200)
            }
            if (!multiview) return@launch
            if (pictureAt == 0L) ConnLog.add("Multiview: no picture on the main player yet; handing over anyway")
            handingOver = false
            clearTiles()
            player.close()
            // Full screen on the stream the main player already has (no restart, even with "prefer HLS" on).
            recent.add(item.channel.id)
            fullScreenFrom = "strip"
            if (Device.tv) nowPlaying = item
            checkAccountSoon()
        }
    }

    /** Leaving the app or signing out: multiview's own players stop (the main player is stopped by the caller). */
    fun stopMultiview() {
        handover?.cancel()
        handover = null
        handingOver = false
        tileFallback.forEach { it?.cancel() }
        tilePlayers.forEach { it.close() }
        clearTiles()
    }

    companion object {
        /** Most multiview tiles at once (3.9, Sunny). */
        const val MAX_TILES = 4
        /** Streams kept in the history (full screen's recently watched strip). */
        const val HISTORY_SIZE = 12
        /** 3.140: the longest the reopen cover waits for the saved screen. */
        const val COVER_MS = 4000L
    }
}
