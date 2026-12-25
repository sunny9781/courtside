package ca.sunny9781.courtside

import android.content.Context
import android.util.JsonReader
import android.util.JsonToken
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/*
 * Movies & Shows (3.1, Android): the provider's films and series ("video on demand"), in a tab of their own.
 * Xtream: get_vod_* / get_series_* on player_api.php, fetched one category at a time when you open it and kept on
 * disk for a day (big providers list 100,000 films, so nothing is downloaded with the live channels). M3U: the
 * playlist's film and episode entries (M3U.VodEntry), sorted into films and shows ("Show S02 E05").
 * Film and episode addresses contain the login: never log them (items are named by id in the connection log).
 */

enum class VodKind { MOVIE, SERIES }

data class VodCategory(val id: String, val name: String, val kind: VodKind) {
    val key: String get() = kind.name + ":" + id
    /** 3.23 (Sunny): the name as shown, without "Movies" / "Series" (the tab already says it): "Kurdish Movies" → Kurdish. */
    val label: String by lazy(LazyThreadSafetyMode.PUBLICATION) { vodLabel(name, kind) }
}

private val movieWords = Regex("""(?i)(?<![\p{L}\p{N}])(movies?|films?|filmes?|pel[ií]culas?|vod)(?![\p{L}\p{N}])""")
private val seriesWords = Regex("""(?i)(?<![\p{L}\p{N}])(tv[\s-]*series|tv[\s-]*shows|s[eé]ries?|shows)(?![\p{L}\p{N}])""")
private val leftovers = Regex("""^[\s\-–—|:•·,/]+|[\s\-–—|:•·,/]+$""")

/** A category's name without the tab's own word, and without the dashes or bars left around it; never empty. */
fun vodLabel(name: String, kind: VodKind): String {
    val cut = name.replace(if (kind == VodKind.MOVIE) movieWords else seriesWords, " ")
        .replace(Regex("""\(\s*\)|\[\s*]"""), " ")
        .replace(Regex("""\s*([\-–—|:])\s*([\-–—|:]\s*)+"""), " $1 ")
        .replace(leftovers, "").replace(Regex("""\s+"""), " ").trim()
    return if (cut.length < 2 || cut.none(Char::isLetterOrDigit)) name else cut
}

/** A film or a show, as listed in a category. `url`: an M3U film's own address (contains the login). */
data class VodItem(
    val kind: VodKind,
    val id: Int,
    val name: String,
    val poster: String?,
    val rating: String?,
    val year: String?,
    val categoryId: String,
    val ext: String? = null,
    val url: String? = null,
    /** 3.6: release date as the provider gives it, "2024-03-01" or just "2024" (for sorting newest first). */
    val released: String? = null,
    /** 3.6: when the provider added it (seconds since 1970; 0 unknown). */
    val added: Long = 0,
) {
    val key: String get() = (if (kind == VodKind.MOVIE) "m:" else "s:") + id
    val lowerName: String by lazy(LazyThreadSafetyMode.PUBLICATION) { name.lowercase() }
}

data class VodEpisode(
    val id: Int,
    val season: Int,
    val number: Int,
    val title: String,
    val ext: String?,
    val durationSecs: Int,
    val plot: String?,
    val still: String?,
    /** An M3U episode's own address (contains the login). */
    val url: String? = null,
) {
    val key: String get() = "e:$id"
    val label: String get() = "S$season E$number"
}

data class VodSeason(val number: Int, val name: String, val episodes: List<VodEpisode>)

data class VodDetails(
    val plot: String?,
    val cast: String?,
    val director: String?,
    val genre: String?,
    val year: String?,
    val durationSecs: Int,
    val backdrop: String?,
    val rating: String?,
    val ext: String?,
    val seasons: List<VodSeason> = emptyList(),
    /** 3.138: what the server says the file is: "1080p", "HEVC", "24 fps", "5.1", "8.2 Mbps". Empty when it doesn't say. */
    val badges: List<String> = emptyList(),
)

/** What the movie player opens: one film, or an episode followed by the rest of the show (the next ones play on). */
class VodPlay(
    val item: VodItem,
    val title: String,
    val url: String,
    val key: String,
    val startAt: Long,
    val episode: VodEpisode? = null,
    /** The episodes after this one, each with its address, in order. */
    val next: List<Pair<VodEpisode, String>> = emptyList(),
    /** 3.172: false for a saved live programme, which keeps no place and stays out of Continue watching. */
    val saves: Boolean = true,
)

/**
 * 3.6: newest release first; same date (or none) → most recently added first. Items with no date at all go after the
 * dated ones, keeping the provider's order among themselves when nothing else tells them apart (M3U).
 */
fun vodByRelease(list: List<VodItem>): List<VodItem> =
    list.sortedWith(compareByDescending<VodItem> { it.released ?: "" }.thenByDescending { it.added })

/** "(2019)", "- 2019", "2019" at the end of a name (providers that give no date field). */
private val yearInName = Regex("[\\s(\\[|-]((?:19|20)\\d\\d)[)\\]]?\\s*$")
fun yearFromName(name: String): String? = yearInName.find(name)?.groupValues?.get(1)

/** "1h 52m", "42m". */
fun vodDuration(secs: Int): String = when {
    secs <= 0 -> ""
    secs >= 3600 -> "${secs / 3600}h ${(secs % 3600) / 60}m"
    else -> "${maxOf(1, secs / 60)}m"
}

/** "1:02:05" or "12:05". */
fun vodClock(ms: Long): String {
    val s = maxOf(0L, ms / 1000)
    return if (s >= 3600) "%d:%02d:%02d".format(s / 3600, (s % 3600) / 60, s % 60) else "%d:%02d".format(s / 60, s % 60)
}

/**
 * Where you stopped in each film and episode, and the Continue watching row, kept on this device per account (no
 * sync). A film counts as watched at 92% or with less than 3 minutes left.
 */
class VodProgress(context: Context) {
    private val p = context.getSharedPreferences("vod", Context.MODE_PRIVATE)
    private var owner = ""

    data class Spot(val position: Long, val duration: Long, val updated: Long) {
        val finished: Boolean get() = duration > 0 && (position >= duration * 0.92 || duration - position < 180_000)
        val fraction: Float get() = if (duration > 0) (position.toFloat() / duration).coerceIn(0f, 1f) else 0f
    }

    /** One row of Continue watching: a film, or a show with the episode you're on. */
    data class Recent(val item: VodItem, val episodeId: Int?, val episodeLabel: String?, val position: Long, val duration: Long, val updated: Long) {
        val fraction: Float get() = if (duration > 0) (position.toFloat() / duration).coerceIn(0f, 1f) else 0f
    }

    var spots by mutableStateOf<Map<String, Spot>>(emptyMap())
        private set
    var recent by mutableStateOf<List<Recent>>(emptyList())
        private set

    fun setOwner(key: String) {
        owner = key
        spots = runCatching {
            val o = JSONObject(p.getString("spots.$owner", "{}") ?: "{}")
            o.keys().asSequence().associateWith { k -> o.getJSONArray(k).let { Spot(it.getLong(0), it.getLong(1), it.optLong(2)) } }
        }.getOrDefault(emptyMap())
        recent = runCatching {
            val a = JSONArray(p.getString("recent.$owner", "[]") ?: "[]")
            (0 until a.length()).mapNotNull { i -> a.optJSONObject(i)?.let(::readRecent) }
        }.getOrDefault(emptyList())
    }

    fun spot(key: String): Spot? = spots[key]

    /** Saves where a film or episode is (called every 10 s while it plays, and when it stops). */
    fun save(play: VodPlay, episode: VodEpisode?, position: Long, duration: Long) {
        if (!play.saves || owner.isEmpty() || duration <= 0) return
        val key = episode?.key ?: play.item.key
        val now = System.currentTimeMillis()
        val spot = Spot(position, duration, now)
        var all = spots + (key to spot)
        if (all.size > 800) all = all.entries.sortedByDescending { it.value.updated }.take(600).associate { it.key to it.value }
        spots = all
        // Continue watching: a finished film leaves the row; a finished episode moves the show on to the next one.
        val others = recent.filterNot { it.item.key == play.item.key }
        val entry: Recent? = when {
            !spot.finished -> Recent(play.item, episode?.id, episode?.label, position, duration, now)
            episode != null -> {
                val following = nextAfter(play, episode)
                following?.let { Recent(play.item, it.id, it.label, 0, it.durationSecs * 1000L, now) }
            }
            else -> null
        }
        recent = (listOfNotNull(entry) + others).take(20)
        write()
    }

    private fun nextAfter(play: VodPlay, episode: VodEpisode): VodEpisode? {
        if (play.episode?.id == episode.id) return play.next.firstOrNull()?.first
        val i = play.next.indexOfFirst { it.first.id == episode.id }
        return if (i >= 0) play.next.getOrNull(i + 1)?.first else null
    }

    fun clear(kind: VodKind? = null) {
        if (kind == null) {
            spots = emptyMap(); recent = emptyList(); write(); return
        }
        // 3.152: the same prefixes as VodItem.key and VodEpisode.key (the old ones matched nothing, so spots stayed).
        val prefix = if (kind == VodKind.MOVIE) "m:" else "s:"
        recent = recent.filterNot { it.item.kind == kind }
        spots = spots.filterKeys { key ->
            !key.startsWith(prefix) && !(kind == VodKind.SERIES && key.startsWith("e:"))
        }
        write()
    }

    /** 3.84: remove a single movie or show from Continue watching and reset its saved spot. */
    fun remove(item: VodItem, episodeKeys: List<String> = emptyList()) {
        recent = recent.filterNot { it.item.key == item.key }
        spots = spots - item.key - episodeKeys.toSet()
        write()
    }

    private fun write() {
        if (owner.isEmpty()) return
        val o = JSONObject()
        for ((k, v) in spots) o.put(k, JSONArray().put(v.position).put(v.duration).put(v.updated))
        val a = JSONArray()
        recent.forEach { a.put(writeRecent(it)) }
        p.edit().putString("spots.$owner", o.toString()).putString("recent.$owner", a.toString()).apply()
    }

    private fun writeRecent(r: Recent) = JSONObject().apply {
        val i = r.item
        put("kind", i.kind.name); put("id", i.id); put("name", i.name); put("poster", i.poster ?: "")
        put("rating", i.rating ?: ""); put("year", i.year ?: ""); put("cat", i.categoryId); put("ext", i.ext ?: "")
        put("url", i.url ?: "")
        put("ep", r.episodeId ?: -1); put("epLabel", r.episodeLabel ?: ""); put("pos", r.position); put("dur", r.duration)
        put("at", r.updated)
    }

    private fun readRecent(o: JSONObject): Recent? = runCatching {
        fun str(k: String) = o.optString(k).ifEmpty { null }
        val item = VodItem(VodKind.valueOf(o.getString("kind")), o.getInt("id"), o.getString("name"), str("poster"),
            str("rating"), str("year"), o.optString("cat"), str("ext"), str("url"))
        Recent(item, o.optInt("ep", -1).takeIf { it >= 0 }, str("epLabel"), o.optLong("pos"), o.optLong("dur"), o.optLong("at"))
    }.getOrNull()
}

/** The state behind Movies & Shows: categories, lists, the open film or show, and what the movie player plays. */
class VodStore(private val context: Context, private val scope: CoroutineScope, private val settings: Settings) {
    companion object {
        const val CONTINUE = "continue"
        const val SEARCH = "search"
        private const val DAY = 24 * 3600_000L
    }

    private var creds: Credentials? = null
    private var ownerKey = ""
    private val prefs = context.getSharedPreferences("vod", Context.MODE_PRIVATE)
    /** One request at a time: some providers count each open request as a connection. */
    private val oneAtATime = Mutex()
    /** 3.6: the full film or show list downloads in a lane of its own, so it never holds up the category on screen. */
    private val bigLane = Mutex()
    private var generation = 0

    val progress = VodProgress(context)
    /** Called just before a film plays: the live stream stops first (one connection). Set by AppModel. */
    var beforePlay: () -> Unit = {}
    /** 3.157: (is it locked, what to do once the PIN is right) → true when the PIN is being asked for first. */
    var asksPin: (Boolean, () -> Unit) -> Boolean = { _, _ -> false }
    /** 3.157: locked with the parental PIN (the film's own category, when its list has loaded). Set by AppModel. */
    var isLocked: (VodItem, VodCategory?) -> Boolean = { _, _ -> false }
    private fun locked(item: VodItem) =
        isLocked(item, (if (item.kind == VodKind.MOVIE) movieCategories else seriesCategories).firstOrNull { it.id == item.categoryId })

    /** The account has films or series (remembered per account, so the tab shows straight away next time). */
    var available by mutableStateOf(false)
        private set
    /** 3.6: which of the two tabs (Movies, TV Shows) this account has (remembered per account too). */
    var hasMovies by mutableStateOf(true)
        private set
    var hasShows by mutableStateOf(true)
        private set
    /** 3.6: the tab on screen, Movies or TV Shows (each shows only its own categories, search and Continue watching). */
    var kind by mutableStateOf(VodKind.MOVIE)
        private set
    var movieCategories by mutableStateOf<List<VodCategory>>(emptyList())
        private set
    var seriesCategories by mutableStateOf<List<VodCategory>>(emptyList())
        private set
    var categoriesLoaded by mutableStateOf(false)
        private set
    var categoriesLoading by mutableStateOf(false)
        private set
    var error by mutableStateOf<String?>(null)
    /** Category key → its films or shows. */
    var lists by mutableStateOf<Map<String, List<VodItem>>>(emptyMap())
        private set
    var listLoading by mutableStateOf<Set<String>>(emptySet())
        private set
    /** What the tab shows: a category key, [CONTINUE] or [SEARCH] (null: the phone's list of categories). */
    var selected by mutableStateOf<String?>(null)
    /** The film or show whose page is open. */
    var detail by mutableStateOf<VodItem?>(null)
    var details by mutableStateOf<Map<String, VodDetails>>(emptyMap())
        private set
    var detailLoading by mutableStateOf(false)
        private set
    var detailError by mutableStateOf<String?>(null)
        private set
    var query by mutableStateOf("")
    /**
     * 3.6: every film (or every show) in one download, kept for a day. Fetched in the background when its tab opens;
     * once it's in, every category and search come from it with no more requests.
     */
    var everything by mutableStateOf<Map<VodKind, List<VodItem>>>(emptyMap())
        private set
    var everythingLoading by mutableStateOf<Set<VodKind>>(emptySet())
        private set
    /** The category on screen: category requests still waiting for their turn are dropped once you've moved on. */
    @Volatile private var wanted: String? = null
    /** What the movie player is playing (null: closed). */
    var playing by mutableStateOf<VodPlay?>(null)
    /** The film or show to put focus back on when its page or the player closes (TVs). */
    var lastItemKey: String? = null
    /** Put focus back on [lastItemKey] (set when a page or the player closes). */
    var refocus by mutableStateOf(false)

    // M3U films and shows, sorted once per playlist download.
    private var m3uFrom: List<M3U.VodEntry>? = null
    private var m3uMovies: Map<String, List<VodItem>> = emptyMap()
    private var m3uShows: Map<String, List<VodItem>> = emptyMap()
    private var m3uEpisodes: Map<Int, List<VodEpisode>> = emptyMap()

    fun setAccount(c: Credentials?) {
        // The same account saved again (a new password, a guide address): keep what's loaded.
        if (c != null && creds?.sameAccount(c) == true && creds?.kind == c.kind) { creds = c; return }
        generation++
        creds = c
        ownerKey = c?.let { M3U.stableId(it.server + "|" + it.username).toString() } ?: ""
        available = ownerKey.isNotEmpty() && (prefs.getBoolean("has.$ownerKey", false) || (c != null && Demo.on(c)))
        val kinds = prefs.getString("kinds.$ownerKey", null)
        hasMovies = kinds?.contains('m') ?: true
        hasShows = kinds?.contains('s') ?: true
        favouriteKeys = prefs.getStringSet("fav.$ownerKey", null)?.toSet()
        moved = runCatching {
            val o = JSONObject(prefs.getString("moved.$ownerKey", "{}") ?: "{}")
            o.keys().asSequence().associateWith { o.optString(it) }
        }.getOrDefault(emptyMap())
        applyHidden(runCatching {
            val o = JSONObject(prefs.getString("hidden.$ownerKey", "{}") ?: "{}")
            o.keys().asSequence().associateWith { o.optString(it) }
        }.getOrDefault(emptyMap()))
        movieCategories = emptyList(); seriesCategories = emptyList(); categoriesLoaded = false; categoriesLoading = false
        lists = emptyMap(); listLoading = emptySet(); details = emptyMap(); detail = null; detailError = null
        selected = null; query = ""; everything = emptyMap(); everythingLoading = emptySet(); error = null; playing = null; wanted = null
        m3uFrom = null; m3uMovies = emptyMap(); m3uShows = emptyMap(); m3uEpisodes = emptyMap()
        progress.setOwner(ownerKey)
    }

    private fun cacheDir(): File = File(context.cacheDir, "vod/$ownerKey").apply { mkdirs() }

    /** Forgets the saved lists (Settings › Movies & Shows › Refresh lists). */
    fun clearCache() {
        runCatching { cacheDir().deleteRecursively() }
        // 3.66: reset in-memory state too (setAccount early-returns when the same account is passed).
        generation++
        movieCategories = emptyList(); seriesCategories = emptyList(); categoriesLoaded = false; categoriesLoading = false
        lists = emptyMap(); listLoading = emptySet(); details = emptyMap(); detail = null; detailError = null
        selected = null; query = ""; everything = emptyMap(); everythingLoading = emptySet(); error = null; wanted = null
        m3uFrom = null; m3uMovies = emptyMap(); m3uShows = emptyMap(); m3uEpisodes = emptyMap()
        loadCategories(force = true)
    }

    /** Category ids that are shown (for search, which looks through everything). */
    private fun shownIds(kind: VodKind): Set<String> =
        (if (kind == VodKind.MOVIE) movieCategories else seriesCategories).map { it.id }.toSet()

    /** 3.6: the Movies or TV Shows tab opened; switching between them starts the new one at its top. */
    fun show(k: VodKind) {
        if (kind != k) { kind = k; selected = null; detail = null; query = "" }
        loadCategories()
    }

    /** A tab's categories, without the ones you've hidden (3.10). */
    fun categoriesOf(k: VodKind): List<VodCategory> {
        val all = if (k == VodKind.MOVIE) movieCategories else seriesCategories
        if (hidden.isEmpty()) return all   // (reads the state, so screens follow hiding)
        val h = hiddenKeys
        shownCache[k]?.takeIf { it.first === all && it.second === h }?.let { return it.third }
        return all.filter { it.key !in h }.also { shownCache[k] = Triple(all, h, it) }
    }
    private val shownCache = HashMap<VodKind, Triple<List<VodCategory>, Set<String>, List<VodCategory>>>()

    /** 3.10: categories hidden with the hold menu, per account (key → name, for Settings › Hide & Lock). */
    var hidden by mutableStateOf<Map<String, String>>(emptyMap())
        private set
    private var hiddenKeys: Set<String> = emptySet()

    fun setHidden(cats: List<VodCategory>, hide: Boolean) {
        val now = if (hide) hidden + cats.associate { it.key to it.label } else hidden - cats.map { it.key }.toSet()
        applyHidden(now)
        if (hide && selected in cats.map { it.key }) selected = null
        prefs.edit().putString("hidden.$ownerKey", JSONObject(now as Map<*, *>).toString()).apply()
    }

    fun unhide(key: String) {
        val now = hidden - key
        applyHidden(now)
        prefs.edit().putString("hidden.$ownerKey", JSONObject(now as Map<*, *>).toString()).apply()
    }

    private fun applyHidden(now: Map<String, String>) { hidden = now; hiddenKeys = now.keys.toSet() }

    /** 3.8: the left panel's layout for a tab: New releases first, then folders (Genres, Countries…), then A–Z. */
    fun groupedOf(k: VodKind): VodGrouping.Result {
        val cats = categoriesOf(k)
        val favs = favourites()
        if (!settings.vodGrouped) return VodGrouping.flat(cats, favs)
        SortingDictionary.load(context)
        val mv = moved
        grouped[k]?.takeIf { it.first === cats && it.second == favs && movedAt[k] === mv }?.let { return it.third }
        movedAt[k] = mv
        return VodGrouping.build(k, cats, favs, mv).also { grouped[k] = Triple(cats, favs, it) }
    }
    private val movedAt = HashMap<VodKind, Map<String, String>>()

    /** 3.22: categories you moved with the hold menu (key → folder, "Countries/India", or "" for none), per account. */
    var moved by mutableStateOf<Map<String, String>>(emptyMap())
        private set

    /** `to` null: back to automatic. */
    fun move(cat: VodCategory, to: String?) {
        moved = if (to == null) moved - cat.key else moved + (cat.key to to)
        prefs.edit().putString("moved.$ownerKey", JSONObject(moved as Map<*, *>).toString()).apply()
    }
    private val grouped = HashMap<VodKind, Triple<List<VodCategory>, Set<String>, VodGrouping.Result>>()

    /**
     * 3.8: favourite categories (by key), first in the left panel, per account. Until you change one, New releases
     * categories are the favourites.
     */
    private var favouriteKeys by mutableStateOf<Set<String>?>(null)
    private var defaultFavKey: Pair<List<VodCategory>, List<VodCategory>>? = null
    private var defaultFavCache: Set<String> = emptySet()

    fun favourites(): Set<String> = favouriteKeys ?: run {
        val k = movieCategories to seriesCategories
        if (defaultFavKey !== k && (defaultFavKey?.first != k.first || defaultFavKey?.second != k.second)) {
            defaultFavKey = k
            defaultFavCache = (k.first + k.second).filter { VodGrouping.isNewReleases(it.name) }.map { it.key }.toSet()
        }
        defaultFavCache
    }

    fun isFavourite(cat: VodCategory) = cat.key in favourites()

    fun toggleFavourite(cat: VodCategory): Boolean {
        val now = favourites().let { if (cat.key in it) it - cat.key else it + cat.key }
        favouriteKeys = now
        prefs.edit().putStringSet("fav.$ownerKey", now).apply()
        return cat.key in now
    }

    /** 3.8: folders opened in the left panel (by folder key). */
    var openFolders by mutableStateOf<Set<String>>(emptySet())
    fun toggleFolder(key: String) { openFolders = if (key in openFolders) openFolders - key else openFolders + key }

    /** Continue watching for one tab. */
    fun recentOf(k: VodKind) = progress.recent.filter {
        it.item.kind == k
    }

    /** After the live channels load: does this account have films or series? (Cached for a day; M3U never downloads here.) */
    fun check() {
        val c = creds ?: return
        if (c.isStalker) return     // 3.21: MAC portals' films aren't read (yet)
        if (c.isM3U && M3U.lastVod?.first != c.server) return
        loadCategories(allowDownload = !c.isM3U)
    }

    /** The film and series categories. */
    fun loadCategories(allowDownload: Boolean = true, force: Boolean = false) {
        val c = creds?.takeUnless { it.isStalker } ?: return
        if (categoriesLoading || (categoriesLoaded && !force)) return
        val gen = generation
        categoriesLoading = true
        scope.launch {
            try {
                val (movies, series) = when {
                    Demo.on(c) -> DemoVod.categories
                    c.isM3U -> {
                        if (!m3uReady(c, allowDownload)) return@launch
                        val movieCats = m3uMovies.keys.map { VodCategory(it, it, VodKind.MOVIE) }
                        val showCats = m3uShows.keys.map { VodCategory(it, it, VodKind.SERIES) }
                        movieCats to showCats
                    }
                    else -> {
                        val m = categories(fetchNow("movie_categories", "get_vod_categories", "", "movie categories"), VodKind.MOVIE)
                        val s = categories(fetchNow("series_categories", "get_series_categories", "", "series categories"), VodKind.SERIES)
                        m to s
                    }
                }
                if (gen != generation) return@launch
                movieCategories = movies
                seriesCategories = series
                categoriesLoaded = true
                error = null
                val has = movies.isNotEmpty() || series.isNotEmpty()
                available = has
                hasMovies = movieCategories.isNotEmpty()
                hasShows = seriesCategories.isNotEmpty()
                prefs.edit().putBoolean("has.$ownerKey", has)
                    .putString("kinds.$ownerKey", (if (hasMovies) "m" else "") + (if (hasShows) "s" else "")).apply()
            } catch (e: Exception) {
                if (gen == generation) error = e.message ?: "Couldn't load the movie and series lists."
            } finally {
                if (gen == generation) categoriesLoading = false
            }
        }
    }

    /**
     * The films or shows in a category: from the full list when it's in, else the category's own (small) request.
     * 3.6: only the category on screen is asked for; ones you scrolled past while it waited are skipped.
     */
    fun load(cat: VodCategory) {
        val c = creds ?: return
        val key = cat.key
        wanted = key
        if (key in lists || key in listLoading) return
        everything[cat.kind]?.let { all -> lists = lists + (key to all.filter { it.categoryId == cat.id }); return }
        val gen = generation
        listLoading = listLoading + key
        scope.launch {
            try {
                val skip = { wanted != key || everything[cat.kind] != null }
                val items = when {
                    Demo.on(c) -> DemoVod.items(cat)
                    c.isM3U -> (if (cat.kind == VodKind.MOVIE) m3uMovies else m3uShows)[cat.id] ?: emptyList()
                    cat.kind == VodKind.MOVIE -> fetch("movies_${M3U.stableId(cat.id)}", "get_vod_streams",
                        "&category_id=${java.net.URLEncoder.encode(cat.id, "UTF-8")}", "movies in a category", skip)?.let { items(it, VodKind.MOVIE) }
                    else -> fetch("series_${M3U.stableId(cat.id)}", "get_series",
                        "&category_id=${java.net.URLEncoder.encode(cat.id, "UTF-8")}", "series in a category", skip)?.let { items(it, VodKind.SERIES) }
                }
                if (gen == generation && items != null && key !in lists) lists = lists + (key to vodByRelease(items))
            } catch (e: Exception) {
                if (gen == generation) error = e.message ?: "Couldn't load that category."
            } finally {
                if (gen == generation) listLoading = listLoading - key
            }
        }
    }

    /**
     * Every film (or show) in one download, kept for a day (3.6: started in the background when the tab opens, in a
     * lane of its own, so the category on screen doesn't wait for it). Fills in every category's list as it lands.
     */
    fun loadEverything(k: VodKind = kind) {
        val c = creds ?: return
        if (!categoriesLoaded || k in everything || k in everythingLoading) return
        val gen = generation
        everythingLoading = everythingLoading + k
        scope.launch {
            try {
                val all = when {
                    Demo.on(c) -> DemoVod.all().filter { it.kind == k }
                    c.isM3U -> (if (k == VodKind.MOVIE) m3uMovies else m3uShows).values.flatten()
                    k == VodKind.MOVIE -> items(fetchBig("movies_all", "get_vod_streams", "all movies"), VodKind.MOVIE)
                    else -> items(fetchBig("series_all", "get_series", "all series"), VodKind.SERIES)
                }
                if (gen != generation) return@launch
                val ids = shownIds(k)
                val (shown, byCategory) = withContext(Dispatchers.Default) {
                    val sorted = vodByRelease(all.filter { it.categoryId in ids })
                    sorted to sorted.groupBy { it.categoryId }
                }
                if (gen != generation) return@launch
                // Categories already on screen keep their list (the same films); the rest fill in from this one.
                val add = categoriesOf(k).filter { it.key !in lists }.associate { it.key to (byCategory[it.id] ?: emptyList()) }
                lists = lists + add
                everything = everything + (k to shown)
            } catch (e: Exception) {
                // Categories still load one at a time and search uses those; only the connection log says so.
                // 3.66: never log raw Java exception messages, which can contain the URL with login credentials.
                val msg = if (e is XtreamException) e.message else e.javaClass.simpleName
                if (gen == generation) ConnLog.add("Full ${if (k == VodKind.MOVIE) "movie" else "series"} list failed: ${msg ?: "error"}")
            } finally {
                if (gen == generation) everythingLoading = everythingLoading - k
            }
        }
    }

    fun searchResults(): List<VodItem> {
        val q = query.trim().lowercase()
        if (q.length < 2) return emptyList()
        val pool = everything[kind] ?: lists.filterKeys { it.startsWith(kind.name + ":") }.values.flatten()
        return pool.asSequence().filter { it.lowerName.contains(q) }.distinctBy { it.key }.take(300).toList()
    }

    /** Opens a film's or show's page and loads its details. */
    fun open(item: VodItem) {
        detail = item
        lastItemKey = item.key
        loadDetails(item)
    }

    fun closeDetail() { detail = null; refocus = true }

    private fun loadDetails(item: VodItem) {
        val c = creds ?: return
        if (item.key in details) return
        val gen = generation
        detailLoading = true
        detailError = null
        scope.launch {
            try {
                val d = when {
                    Demo.on(c) -> DemoVod.details(item)
                    c.isM3U -> VodDetails(null, null, null, null, item.year, 0, null, null, null,
                        if (item.kind == VodKind.SERIES) seasonsOf(m3uEpisodes[item.id] ?: emptyList()) else emptyList())
                    item.kind == VodKind.MOVIE -> movieDetails(fetchNow("movie_${item.id}", "get_vod_info", "&vod_id=${item.id}", "movie ${item.id}"))
                    else -> seriesDetails(fetchNow("show_${item.id}", "get_series_info", "&series_id=${item.id}", "series ${item.id}"))
                }
                if (gen == generation) details = details + (item.key to d)
            } catch (e: Exception) {
                if (gen == generation) detailError = e.message ?: "Couldn't load the details."
            } finally {
                if (gen == generation) detailLoading = false
            }
        }
    }

    // MARK: Playing

    private fun movieAddress(item: VodItem): String? {
        val c = creds ?: return null
        return when {
            Demo.on(c) -> Demo.vodUrl(item.id)
            c.isM3U -> item.url
            else -> XtreamClient(c).movieUrl(item.id, details[item.key]?.ext ?: item.ext)
        }
    }

    private fun episodeAddress(e: VodEpisode): String? {
        val c = creds ?: return null
        return when {
            Demo.on(c) -> Demo.vodUrl(e.id)
            c.isM3U -> e.url
            else -> XtreamClient(c).episodeUrl(e.id, e.ext)
        }
    }

    fun playMovie(item: VodItem, fromStart: Boolean = false) {
        if (asksPin(locked(item)) { playMovie(item, fromStart) }) return
        val url = movieAddress(item) ?: return
        val spot = progress.spot(item.key)
        val start = if (fromStart || spot == null || spot.finished) 0L else spot.position
        beforePlay()
        lastItemKey = item.key
        ConnLog.add("Opening movie ${item.id}")
        playing = VodPlay(item, item.name, url, item.key, start)
    }

    /** 3.172: start over / catch-up, in the film player (so it pauses and seeks). */
    fun playCatchup(channel: Channel, show: Programme, url: String) {
        val item = VodItem(VodKind.MOVIE, -channel.id, channel.name, channel.icon, null, null, "")
        beforePlay()
        lastItemKey = null
        ConnLog.add("Opening a saved programme on channel ${channel.id}")
        playing = VodPlay(item, "${show.title} · ${channel.name}", url, "catchup:${channel.id}", 0L, saves = false)
    }

    fun playEpisode(item: VodItem, episode: VodEpisode, fromStart: Boolean = false) {
        if (asksPin(locked(item)) { playEpisode(item, episode, fromStart) }) return
        val url = episodeAddress(episode) ?: return
        val all = details[item.key]?.seasons?.flatMap { it.episodes } ?: listOf(episode)
        val after = all.dropWhile { it.id != episode.id }.drop(1).take(40).mapNotNull { e -> episodeAddress(e)?.let { e to it } }
        val spot = progress.spot(episode.key)
        val start = if (fromStart || spot == null || spot.finished) 0L else spot.position
        beforePlay()
        ConnLog.add("Opening episode ${episode.id}")
        playing = VodPlay(item, item.name, url, episode.key, start, episode, after)
    }

    /** The episode to offer first on a show's page: the one you're on, else the first. */
    fun currentEpisode(item: VodItem): VodEpisode? {
        val all = details[item.key]?.seasons?.flatMap { it.episodes } ?: return null
        val recentId = progress.recent.firstOrNull { it.item.key == item.key }?.episodeId
        return all.firstOrNull { it.id == recentId } ?: all.firstOrNull()
    }

    // MARK: Downloads and parsing

    private fun fresh(f: File) = f.exists() && f.length() > 0 && System.currentTimeMillis() - f.lastModified() < DAY

    /**
     * The saved copy of a call's answer when it's less than a day old, else a fresh download (one request at a time).
     * `skip`: asked when its turn comes; true drops the request (null), e.g. a category you've already scrolled past.
     */
    private suspend fun fetch(name: String, action: String, extra: String, label: String, skip: () -> Boolean = { false }): File? {
        val c = creds ?: throw XtreamException("Not signed in.")
        val f = File(cacheDir(), "$name.json")
        if (fresh(f)) return f
        return oneAtATime.withLock {
            when {
                fresh(f) -> f
                skip() -> null
                else -> { XtreamClient(c).vodDownload(action, extra, f, label); f }
            }
        }
    }

    private suspend fun fetchNow(name: String, action: String, extra: String, label: String): File =
        fetch(name, action, extra, label) ?: throw XtreamException("Not loaded.")

    /** The full film or show list: its own lane, so it never holds up the category on screen. */
    private suspend fun fetchBig(name: String, action: String, label: String): File {
        val c = creds ?: throw XtreamException("Not signed in.")
        val f = File(cacheDir(), "$name.json")
        if (fresh(f)) return f
        bigLane.withLock { if (!fresh(f)) XtreamClient(c).vodDownload(action, "", f, label) }
        return f
    }

    private suspend fun categories(file: File, kind: VodKind): List<VodCategory> = withContext(Dispatchers.IO) {
        val out = ArrayList<VodCategory>()
        read(file) { r ->
            var id: String? = null; var name = ""
            r.beginObject()
            while (r.hasNext()) when (r.nextName()) {
                "category_id" -> id = r.flexText()
                "category_name" -> name = r.flexText() ?: ""
                else -> r.skipValue()
            }
            r.endObject()
            if (id != null) out.add(VodCategory(id, name.ifEmpty { "Other" }, kind))
        }
        out
    }

    private suspend fun items(file: File, kind: VodKind): List<VodItem> = withContext(Dispatchers.IO) {
        val out = ArrayList<VodItem>()
        read(file) { r ->
            var id: Int? = null; var name = ""; var poster: String? = null; var rating: String? = null
            var year: String? = null; var cat = ""; var ext: String? = null; var released: String? = null; var added = 0L
            r.beginObject()
            while (r.hasNext()) when (r.nextName()) {
                "stream_id", "series_id" -> id = r.flexText()?.let { it.toIntOrNull() ?: it.toDoubleOrNull()?.toInt() }
                "name" -> name = r.flexText() ?: ""
                "stream_icon", "cover" -> poster = r.flexText()?.takeIf { it.lowercase().startsWith("http") }
                "rating" -> rating = r.flexText()?.takeIf { it.isNotBlank() && it != "0" && it != "0.0" }
                "year" -> year = r.flexText()?.takeIf { it.length == 4 } ?: year
                "releaseDate", "release_date", "releasedate" -> r.flexText()?.trim()?.let { d ->
                    // "2024-03-01", sometimes "2024-03-01 00:00:00" (anything else isn't a date that sorts).
                    if (d.length >= 4 && d.take(4).all(Char::isDigit)) { released = d.take(10); year = year ?: d.take(4) }
                }
                "added", "last_modified" -> added = maxOf(added, r.flexText()?.toLongOrNull() ?: 0L)
                "category_id" -> cat = r.flexText()?.let { it.toIntOrNull()?.toString() ?: it } ?: ""
                "container_extension" -> ext = r.flexText()
                else -> r.skipValue()
            }
            r.endObject()
            if (id != null && name.isNotEmpty()) {
                val y = year ?: yearFromName(name)
                out.add(VodItem(kind, id, name, poster, rating, y, cat, ext, released = released?.takeIf { y == null || it.startsWith(y) } ?: y, added = added))
            }
        }
        out
    }

    /** Reads a JSON list of objects one at a time (anything else, like an error object, reads as an empty list). */
    private fun read(file: File, each: (JsonReader) -> Unit) {
        try {
            JsonReader(file.bufferedReader()).use { r ->
                if (r.peek() != JsonToken.BEGIN_ARRAY) return
                r.beginArray()
                while (r.hasNext()) {
                    if (r.peek() != JsonToken.BEGIN_OBJECT) { r.skipValue(); continue }
                    each(r)
                }
                r.endArray()
            }
        } catch (e: Exception) {
            file.delete()
            throw XtreamException("The server's movie list couldn't be read.")
        }
    }

    private fun JsonReader.flexText(): String? = when (peek()) {
        JsonToken.STRING, JsonToken.NUMBER -> nextString()
        JsonToken.BOOLEAN -> nextBoolean().toString()
        JsonToken.NULL -> { nextNull(); null }
        else -> { skipValue(); null }
    }

    private fun JSONObject.text(vararg keys: String): String? {
        for (k in keys) {
            val v = opt(k) ?: continue
            val s = when (v) {
                is String -> v
                is Number -> v.toString()
                is JSONArray -> (0 until v.length()).mapNotNull { v.opt(it) as? String }.firstOrNull { it.isNotBlank() }
                else -> null
            }?.trim()
            if (!s.isNullOrEmpty() && s != "null") return s
        }
        return null
    }

    private fun JSONObject.seconds(): Int {
        flexInt("duration_secs")?.takeIf { it > 0 }?.let { return it }
        // "01:52:10"
        val parts = optString("duration").split(":").mapNotNull { it.trim().toIntOrNull() }
        return if (parts.size == 3) parts[0] * 3600 + parts[1] * 60 + parts[2] else 0
    }

    private fun yearOf(s: String?): String? = s?.take(4)?.takeIf { it.length == 4 && it.all(Char::isDigit) }

    private fun httpOnly(s: String?): String? = s?.takeIf { it.lowercase().startsWith("http") }

    private suspend fun movieDetails(file: File): VodDetails = withContext(Dispatchers.IO) {
        val root = try { JSONObject(file.readText()) } catch (e: Exception) { file.delete(); throw XtreamException("The server didn't send this movie's details.") }
        val info = root.optJSONObject("info") ?: JSONObject()
        val data = root.optJSONObject("movie_data") ?: JSONObject()
        VodDetails(
            plot = info.text("plot", "description"),
            cast = info.text("cast", "actors"),
            director = info.text("director"),
            genre = info.text("genre"),
            year = yearOf(info.text("releasedate", "release_date", "year")),
            durationSecs = info.seconds(),
            backdrop = httpOnly(info.text("backdrop_path", "cover_big", "movie_image")),
            rating = info.text("rating")?.takeIf { it != "0" },
            ext = data.text("container_extension"),
            badges = streamBadges(info),
        )
    }

    /**
     * 3.138: quality badges from the details the provider already sends (`video`, `audio`, `bitrate` in `info`), so a
     * film page can show them before anything plays. Only what the server actually says; nothing is guessed.
     */
    private fun streamBadges(info: JSONObject): List<String> {
        val out = ArrayList<String>()
        val v = info.optJSONObject("video")
        val a = info.optJSONObject("audio")
        if (v != null) {
            val w = v.flexInt("width") ?: 0
            val h = v.flexInt("height") ?: 0
            when {
                w >= 3200 || h >= 2000 -> out.add("4K")
                w >= 1800 || h >= 1000 -> out.add("1080p")
                w >= 1200 || h >= 700 -> out.add("720p")
                h > 0 -> out.add("${h}p")
            }
            val tf = (v.optString("color_transfer") + " " + v.optString("profile")).lowercase()
            if ("smpte2084" in tf) out.add("HDR10") else if ("hlg" in tf || "arib-std-b67" in tf) out.add("HLG")
            val rate = (v.optString("avg_frame_rate").ifBlank { v.optString("r_frame_rate") }).split("/")
            val fps = (rate.getOrNull(0)?.toDoubleOrNull() ?: 0.0) / (rate.getOrNull(1)?.toDoubleOrNull()?.takeIf { it > 0 } ?: 1.0)
            if (fps in 10.0..120.0) out.add(Playback.fpsLabel(fps.toFloat()))
            when (v.optString("codec_name").lowercase()) {
                "hevc", "h265" -> "HEVC"
                "h264", "avc" -> "H.264"
                "av1" -> "AV1"
                "vp9" -> "VP9"
                "mpeg2video" -> "MPEG-2"
                else -> null
            }?.let(out::add)
        }
        if (a != null) {
            val ch = a.flexInt("channels") ?: 0
            val layout = when { ch == 6 -> "5.1"; ch == 8 -> "7.1"; ch > 2 -> "$ch ch"; else -> "" }
            val name = when (a.optString("codec_name").lowercase()) {
                "eac3" -> "Dolby+"
                "ac3" -> "Dolby"
                "aac" -> "AAC"
                "dts" -> "DTS"
                "truehd" -> "TrueHD"
                else -> ""
            }
            val sound = listOf(layout, name).filter { it.isNotEmpty() }.joinToString(" ")
            if (sound.isNotEmpty()) out.add(sound)
        }
        val kbps = info.optString("bitrate").toDoubleOrNull() ?: 0.0
        if (kbps >= 500) out.add("%.1f Mbps".format(java.util.Locale.US, kbps / 1000))
        return out
    }

    private suspend fun seriesDetails(file: File): VodDetails = withContext(Dispatchers.IO) {
        val root = try { JSONObject(file.readText()) } catch (e: Exception) { file.delete(); throw XtreamException("The server didn't send this show's details.") }
        val info = root.optJSONObject("info") ?: JSONObject()
        // Episodes come as {"1": [...], "2": [...]} on most servers, as a list of lists on some.
        val episodes = ArrayList<VodEpisode>()
        var badges: List<String> = emptyList()
        fun addFrom(list: JSONArray, seasonHint: Int) {
            for (i in 0 until list.length()) {
                val e = list.optJSONObject(i) ?: continue
                val id = e.flexInt("id") ?: continue
                val ei = e.optJSONObject("info") ?: JSONObject()
                if (badges.isEmpty()) badges = streamBadges(ei)
                episodes.add(VodEpisode(id, e.flexInt("season") ?: seasonHint, e.flexInt("episode_num") ?: (i + 1),
                    e.text("title") ?: "Episode ${i + 1}", e.text("container_extension"), ei.seconds(),
                    ei.text("plot", "overview"), httpOnly(ei.text("movie_image", "cover_big"))))
            }
        }
        when (val eps = root.opt("episodes")) {
            is JSONObject -> eps.keys().forEach { k -> eps.optJSONArray(k)?.let { addFrom(it, k.toIntOrNull() ?: 1) } }
            is JSONArray -> for (i in 0 until eps.length()) eps.optJSONArray(i)?.let { addFrom(it, i + 1) }
        }
        val names = HashMap<Int, String>()
        root.optJSONArray("seasons")?.let { s ->
            for (i in 0 until s.length()) s.optJSONObject(i)?.let { o -> o.flexInt("season_number")?.let { n -> o.text("name")?.let { names[n] = it } } }
        }
        VodDetails(
            plot = info.text("plot", "description"),
            cast = info.text("cast"),
            director = info.text("director"),
            genre = info.text("genre"),
            year = yearOf(info.text("releaseDate", "release_date")),
            durationSecs = 0,
            backdrop = httpOnly(info.text("backdrop_path", "cover")),
            rating = info.text("rating")?.takeIf { it != "0" },
            ext = null,
            seasons = seasonsOf(episodes, names),
            badges = badges,
        )
    }

    private fun seasonsOf(episodes: List<VodEpisode>, names: Map<Int, String> = emptyMap()): List<VodSeason> =
        episodes.groupBy { it.season }.toSortedMap().map { (n, list) ->
            VodSeason(n, names[n]?.takeIf { it.isNotBlank() } ?: if (n == 0) "Specials" else "Season $n", list.sortedBy { it.number })
        }

    // MARK: M3U

    private val episodePattern = Regex("""^(.*?)[\s._\-|:]*\b[Ss](\d{1,2})[\s._\-]*[Ee](\d{1,3})\b[\s._\-|:]*(.*)$""")

    /** Sorts the playlist's films and episodes, downloading the playlist again if this launch hasn't yet. */
    private suspend fun m3uReady(c: Credentials, allowDownload: Boolean): Boolean {
        var last = M3U.lastVod?.takeIf { it.first == c.server }?.second
        if (last == null) {
            if (!allowDownload) return false
            val list = oneAtATime.withLock { M3U.download(c.server) }
            M3U.rememberVod(c.server, list.vod)
            last = list.vod
        }
        if (m3uFrom === last) return true
        withContext(Dispatchers.Default) {
            val movies = LinkedHashMap<String, MutableList<VodItem>>()
            val shows = LinkedHashMap<String, MutableList<VodItem>>()
            val episodes = HashMap<Int, MutableList<VodEpisode>>()
            for (e in last) {
                val m = episodePattern.find(e.name)
                val isEpisode = m != null || e.url.lowercase().contains("/series/")
                if (!isEpisode) {
                    val id = M3U.stableId("movie|" + e.group + "|" + e.name)
                    movies.getOrPut(e.group) { mutableListOf() }.add(VodItem(VodKind.MOVIE, id, e.name, e.logo, null, null, e.group, url = e.url))
                    continue
                }
                val show = (m?.groupValues?.get(1)?.trim()?.trimEnd('-', ':', '|', '.')?.trim()).orEmpty().ifEmpty { e.name }
                val showId = M3U.stableId("show|" + e.group + "|" + show)
                val list = episodes.getOrPut(showId) {
                    shows.getOrPut(e.group) { mutableListOf() }.add(VodItem(VodKind.SERIES, showId, show, e.logo, null, null, e.group))
                    mutableListOf()
                }
                val season = m?.groupValues?.get(2)?.toIntOrNull() ?: 1
                val number = m?.groupValues?.get(3)?.toIntOrNull() ?: (list.size + 1)
                val title = m?.groupValues?.get(4)?.trim().orEmpty().ifEmpty { "Episode $number" }
                list.add(VodEpisode(M3U.stableId("ep|" + e.url.substringAfterLast('/') + "|" + e.name), season, number, title,
                    null, 0, null, e.logo, url = e.url))
            }
            m3uMovies = movies; m3uShows = shows; m3uEpisodes = episodes
        }
        m3uFrom = last
        return true
    }
}

/** Movies & Shows for the demo login (Play's reviewers and screenshots): Blender's open films, nothing real. */
private object DemoVod {
    private val films = VodCategory("d1", "Open Movies", VodKind.MOVIE)
    private val shows = VodCategory("d2", "Open Series", VodKind.SERIES)
    val categories = listOf(films) to listOf(shows)

    private val movieList = listOf(
        VodItem(VodKind.MOVIE, 1, "Big Buck Bunny", null, "7.5", "2008", "d1", "m3u8"),
        VodItem(VodKind.MOVIE, 2, "Tears of Steel", null, "6.9", "2012", "d1", "m3u8"),
        VodItem(VodKind.MOVIE, 3, "Test Pattern", null, null, "2024", "d1", "m3u8"),
    )
    private val show = VodItem(VodKind.SERIES, 10, "Open Shorts", null, "7.0", "2024", "d2")

    fun items(cat: VodCategory) = if (cat.kind == VodKind.MOVIE) movieList else listOf(show)
    fun all() = movieList + show

    fun details(item: VodItem): VodDetails = if (item.kind == VodKind.MOVIE) VodDetails(
        "A freely licensed open film, used here to show how movies play.", null, null, "Animation", item.year,
        if (item.id == 2) 734 else 596, null, item.rating, "m3u8")
    else VodDetails("Three short open films, one per episode.", null, null, "Animation", "2024", 0, null, "7.0", null,
        listOf(VodSeason(1, "Season 1", listOf(
            VodEpisode(101, 1, 1, "The Bunny", "m3u8", 596, "Episode one.", null),
            VodEpisode(102, 1, 2, "The Robots", "m3u8", 734, "Episode two.", null),
            VodEpisode(103, 1, 3, "The Pattern", "m3u8", 600, "Episode three.", null),
        ))))
}
