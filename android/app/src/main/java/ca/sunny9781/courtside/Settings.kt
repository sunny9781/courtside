package ca.sunny9781.courtside

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONArray
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone
import kotlin.properties.ReadWriteProperty
import kotlin.reflect.KProperty

/** The same settings as the Apple TV app, saved on the device. Screens redraw when one changes. */
class Settings(context: Context) {
    private val p = context.getSharedPreferences("courtside", Context.MODE_PRIVATE)

    private inner class Flag(val key: String, def: Boolean) : ReadWriteProperty<Any?, Boolean> {
        private var state by mutableStateOf(p.getBoolean(key, def))
        override fun getValue(thisRef: Any?, property: KProperty<*>) = state
        override fun setValue(thisRef: Any?, property: KProperty<*>, value: Boolean) {
            state = value; p.edit().putBoolean(key, value).apply()
        }
    }

    private inner class Number(val key: String, def: Int) : ReadWriteProperty<Any?, Int> {
        private var state by mutableStateOf(p.getInt(key, def))
        override fun getValue(thisRef: Any?, property: KProperty<*>) = state
        override fun setValue(thisRef: Any?, property: KProperty<*>, value: Int) {
            state = value; p.edit().putInt(key, value).apply()
        }
    }

    private inner class Words(val key: String, def: String = "") : ReadWriteProperty<Any?, String> {
        private var state by mutableStateOf(p.getString(key, def) ?: def)
        override fun getValue(thisRef: Any?, property: KProperty<*>) = state
        override fun setValue(thisRef: Any?, property: KProperty<*>, value: String) {
            state = value; p.edit().putString(key, value).apply()
        }
    }

    /** Off by default (1.96): turned off once for everyone, then it's your choice. */
    var autoSwitch by Flag("autoSwitch", false)
    /**
     * 3.71/3.74 (Sunny): TiviMate-style transparent browse mode. On (default): short Back goes to transparent player,
     * hold Back goes to corner player. Off: short Back goes to corner player, hold Back goes to transparent player.
     */
    private var backdropBrowseSaved by Flag("backdropBrowse", true)
    /** 3.110: Premium (TRANSPARENT). Locked = reads Off and turning it on opens the Premium panel; the saved choice stays. */
    var backdropBrowse: Boolean
        get() = backdropBrowseSaved && !Premium.locked(Premium.Feature.TRANSPARENT)
        set(value) { if (value && Premium.gate(Premium.Feature.TRANSPARENT)) return; backdropBrowseSaved = value }
    var matchFrameRate by Flag("matchFrameRate", true)
    /**
     * 3.64 Clutch Alert (Sunny): while you watch, a small banner when another game in a watched league is close near
     * the end, with a way to switch to it. 3.95: configurable per sport/league in Settings › Clutch Alert.
     */
    private var clutchAlertSaved by Flag("clutchAlert", true)
    /** 3.110: Premium (CLUTCH). Locked = reads Off and turning it on opens the Premium panel; the saved choice stays. */
    var clutchAlert: Boolean
        get() = clutchAlertSaved && !Premium.locked(Premium.Feature.CLUTCH)
        set(value) { if (value && Premium.gate(Premium.Feature.CLUTCH)) return; clutchAlertSaved = value }
    private var hideScoresSaved by Flag("hideScores", false)
    /**
     * Settings › Hidden › Live scores (3.155, Sunny; it was "Hide scores", 3.118), kept as its opposite so a choice
     * made before carries over. True = no scores anywhere; they're dropped as soon as a game list is downloaded and
     * never kept or saved (AppModel.applyScores, ScoreGate). Premium (SCORES): locked = no scores, the saved choice stays.
     */
    var hideScores: Boolean
        get() = hideScoresSaved || Premium.locked(Premium.Feature.SCORES)
        set(value) { if (!value && Premium.gate(Premium.Feature.SCORES)) return; hideScoresSaved = value }
    /** Scores switched off by the person, whatever the lock says (the Clutch Alert picture). */
    val scoresTurnedOff: Boolean get() = hideScoresSaved
    /** 3.124 (Sunny): live scores green (leader) and red (trailing); off = white and grey. Default on. */
    var redGreenScores by Flag("redGreenScores", true)
    var clutchLeagues by Words("clutchLeagues", "nba,nfl")
    /** 3.64 (Sunny): the parental PIN that turning Adult content on asks for. Empty = the default, 0000. */
    private var parentalPinSaved by Words("parentalPin")
    var parentalPin: String
        get() = parentalPinSaved.ifEmpty { "0000" }
        set(value) { parentalPinSaved = value }
    /** 2.83: incoming speed, buffer, stalls and dropped frames in a corner of full screen. */
    private var statsOverlaySaved by Flag("statsOverlay", false)
    /** 3.110: Premium (STATS). Locked = reads Off and turning it on opens the Premium panel; the saved choice stays. */
    var statsOverlay: Boolean
        get() = statsOverlaySaved && !Premium.locked(Premium.Feature.STATS)
        set(value) { if (value && Premium.gate(Premium.Feature.STATS)) return; statsOverlaySaved = value }
    /**
     * 3.113/3.116 (Sunny): Stats for nerds on game screens, columns at the end of each feed row (on by default).
     * Premium (STATS), like the full-screen panel.
     */
    private var feedStatsSaved by Flag("feedStats", true)
    var feedStats: Boolean
        get() = feedStatsSaved && !Premium.locked(Premium.Feature.STATS)
        set(value) { if (value && Premium.gate(Premium.Feature.STATS)) return; feedStatsSaved = value }
    /** A less powerful TV (anything but an Nvidia Shield): two multiview tiles at most, lighter picks for them. */
    val slowDevice = Device.isTv(context) && !android.os.Build.MANUFACTURER.equals("NVIDIA", ignoreCase = true)
    /**
     * Multiview (2.30): "Watch alongside" puts a second stream next to the one playing (needs a free connection).
     * Off by default on the less powerful TVs (Chromecast and the like), which struggle to decode two streams.
     */
    private var multiviewSaved by Flag("multiview", !slowDevice)
    /** 3.110: Premium (MULTIVIEW). Locked = reads Off and turning it on opens the Premium panel; the saved choice stays. */
    var multiview: Boolean
        get() = multiviewSaved && !Premium.locked(Premium.Feature.MULTIVIEW)
        set(value) { if (value && Premium.gate(Premium.Feature.MULTIVIEW)) return; multiviewSaved = value }
    /** The Multiview switch as saved, ignoring the lock: "Watch alongside" stays offered and opens the Premium panel. */
    val multiviewChosen: Boolean get() = multiviewSaved
    /** Select on a multiview tile moves the sound there and makes that tile big (off: it only moves the sound). */
    var multiviewMakeBig by Flag("multiviewMakeBig", true)
    var bufferMs by Number("bufferMs", 2000)
    /** Opening the app reuses the saved channels and guide until they're this old. */
    var refreshHours by Number("refreshHours", 6)

    init {
        // 3.98: the 30s live score delay setting is gone; drop the saved choice.
        if (p.contains("scoreDelay")) p.edit().remove("scoreDelay").apply()
        // The refresh default went back to 6 hours: move anyone on the 12-hour default over, once.
        if (!p.getBoolean("refreshHours6", false)) {
            if (p.getInt("refreshHours", 6) == 12) refreshHours = 6
            p.edit().putBoolean("refreshHours6", true).apply()
        }
        // 1.96: switching to the next stream when one stalls is off by default; turned off once for everyone.
        if (!p.getBoolean("autoSwitchOff196", false)) {
            autoSwitch = false
            p.edit().putBoolean("autoSwitchOff196", true).apply()
        }
    }
    /**
     * Open streams as HLS first, with TS as the fallback; off (the default) is TS first. TS is one connection that
     * closes the moment you switch away. HLS has no connection to close, so the provider keeps counting each HLS
     * stream you flipped past for a while, and flipping channels showed (and used) 2 connections.
     */
    var preferHls by Flag("preferHls", false)

    init {
        // TS first is the new default (one connection while flipping): move everyone over, once.
        if (!p.getBoolean("tsFirst", false)) {
            preferHls = false
            p.edit().putBoolean("tsFirst", true).apply()
        }
    }
    /** 3.1: the Movies & Shows tab (only shown when the account has movies or series at all). */
    var vodTab by Flag("vodTab", true)
    /**
     * 3.26: Settings › Adult content, for live channels and Movies & Shows alike (`Adult`). Starts from the old
     * switches (3.1's Movies & Shows one, the first "Adult categories" one), so a choice made there carries over.
     */
    private var hideAdultSaved by Flag("hideAdultContent",
        if (p.contains("vodHideAdult") || p.contains("hideAdult")) p.getBoolean("vodHideAdult", true) && p.getBoolean("hideAdult", true)
        else !Adult.SHOWN_BY_DEFAULT)
    /**
     * 3.110: Premium (ADULT). Locked = adult content is ALWAYS hidden (the safe side) and turning it on opens the Premium
     * panel. With the locks off (as shipped) it works exactly as before.
     */
    var hideAdultContent: Boolean
        get() = hideAdultSaved || adultLocked
        set(value) { if (!value && adultLocked) { Premium.open(Premium.Feature.ADULT); return }; hideAdultSaved = value }
    /** 3.156: showing adult content is only Premium where it's hidden by default (changing the PIN always is). */
    val adultLocked: Boolean get() = !Adult.SHOWN_BY_DEFAULT && Premium.locked(Premium.Feature.ADULT)
    private var hideSDSaved by Flag("hideSD", true)
    /** 3.155: Premium (SD). Locked = reads Off (SD streams listed) and turning it on opens the panel; the saved choice stays. */
    var hideSD: Boolean
        get() = hideSDSaved && !Premium.locked(Premium.Feature.SD)
        set(value) { if (value && Premium.gate(Premium.Feature.SD)) return; hideSDSaved = value }
    var showForeign by Flag("showForeign", false)
    /** Before 3.26: adult categories put in Settings › Hidden automatically; 3.26 takes them out of there once. */
    var adultHandled by Words("adultHandled")
    private var groupedSaved by Flag("guideGrouped", true)
    /** 3.110: Premium (FOLDERS). Locked = reads Off and turning it on opens the Premium panel; the saved choice stays. */
    var grouped: Boolean
        get() = groupedSaved && !Premium.locked(Premium.Feature.FOLDERS)
        set(value) { if (value && Premium.gate(Premium.Feature.FOLDERS)) return; groupedSaved = value }
    /** 3.14: Movies and TV Shows folders (Genres, Countries…); off = every category A–Z, favourites still first. */
    private var vodGroupedSaved by Flag("vodGrouped", true)
    /** 3.110: Premium (FOLDERS). Locked = reads Off and turning it on opens the Premium panel; the saved choice stays. */
    var vodGrouped: Boolean
        get() = vodGroupedSaved && !Premium.locked(Premium.Feature.FOLDERS)
        set(value) { if (value && Premium.gate(Premium.Feature.FOLDERS)) return; vodGroupedSaved = value }
    var guideCategory by Words("guideCategory")
    /** 3.125: the Settings screen you were on when the app closed ("" = anything else), so reopening returns to it. */
    var lastSettingsSection by Words("lastSettingsSection")
    /** 3.135: where the app was when it closed (tab, Home's selection), the sports day and app version it was on. */
    var lastTab by Words("lastTab")
    var lastSelection by Words("lastSelection")
    var lastDayAndVersion by Words("lastDayAndVersion")
    /** 3.136: Live TV as it was left: the folder path ("a|b") and the channel the selector was on. */
    var lastGuidePath by Words("lastGuidePath")
    var lastGuideChannel by Words("lastGuideChannel")
    var lastGameId by Words("lastGameId")
    /** 3.140: where focus was on Sports: "game:<id>" or "side". */
    var lastHomeFocus by Words("lastHomeFocus")
    var hiddenSports by Words("hiddenSports")
    var hiddenLeagues by Words("hiddenLeagues")
    /** 3.143: leagues whose score cards are folded away on Sports (the heading stays), per league id. */
    var collapsedLeagues by Words("collapsedLeagues")
    var favoriteSports by Words("favoriteSports")
    /** EPG favourites, in the order added: channel ids (comma-separated) and category or group ids (one per line). */
    private var favoriteChannelsSaved by Words("favoriteChannels")
    /** 3.110: Premium (FAVOURITES). Locked = none show (the saved list is kept); AppModel's toggles open the panel. */
    var favoriteChannels: String
        get() = if (Premium.locked(Premium.Feature.FAVOURITES)) "" else favoriteChannelsSaved
        set(value) { if (!Premium.locked(Premium.Feature.FAVOURITES)) favoriteChannelsSaved = value }
    private var favoriteCategoriesSaved by Words("favoriteCategories")
    /** 3.110: Premium (FAVOURITES). Locked = none show (the saved list is kept); AppModel's toggles open the panel. */
    var favoriteCategories: String
        get() = if (Premium.locked(Premium.Feature.FAVOURITES)) "" else favoriteCategoriesSaved
        set(value) { if (!Premium.locked(Premium.Feature.FAVOURITES)) favoriteCategoriesSaved = value }
    /** Hidden from the EPG (and game screens): channel ids (comma-separated) and category or group ids (one per line). */
    var hiddenChannels by Words("hiddenChannels")
    var hiddenCategories by Words("hiddenCategories")

    val hiddenSportSet: Set<Sport> get() = sports(hiddenSports)
    val favoriteSet: Set<Sport> get() = sports(favoriteSports)
    val hiddenLeagueSet: Set<String> get() = hiddenLeagues.split(",").filter { it.isNotEmpty() }.toSet()

    private fun sports(saved: String) = saved.split(",").mapNotNull { s -> Sport.entries.firstOrNull { it.name == s } }.toSet()

    fun setHidden(sport: Sport, hide: Boolean) {
        val set = hiddenSportSet.toMutableSet().apply { if (hide) add(sport) else remove(sport) }
        hiddenSports = Sport.entries.filter { it in set }.joinToString(",") { it.name }
    }

    fun toggleFavorite(sport: Sport) {
        val set = favoriteSet.toMutableSet().apply { if (sport in this) remove(sport) else add(sport) }
        favoriteSports = Sport.entries.filter { it in set }.joinToString(",") { it.name }
    }

    val collapsedLeagueSet: Set<String> get() = collapsedLeagues.split(",").filter { it.isNotEmpty() }.toSet()

    fun toggleLeagueCollapsed(id: String) {
        val set = collapsedLeagueSet.toMutableSet().apply { if (id in this) remove(id) else add(id) }
        collapsedLeagues = set.sorted().joinToString(",")
    }

    fun setLeagueHidden(id: String, hide: Boolean) {
        val set = hiddenLeagueSet.toMutableSet().apply { if (hide) add(id) else remove(id) }
        hiddenLeagues = League.all.filter { it.id in set }.joinToString(",") { it.id }
    }
}

/** What's new: the Android changes from Shared/Changelog.swift, put into the app when it's built. */
object WhatsNew {
    data class Release(val version: String, val date: String, val time: String, val title: String, val changes: List<String>) {
        /** "v1.33 · Sun, Nov 15 · 9:30 PM" (written in Eastern time, shown in the TV's own time zone). */
        val label: String
            get() = runCatching {
                val parse = SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.US).apply { timeZone = TimeZone.getTimeZone("America/New_York") }
                val d = parse.parse("$date $time")!!
                "v$version · " + SimpleDateFormat("EEE, MMM d · h:mm a", Locale.getDefault()).format(d)
            }.getOrDefault("v$version · $date")
    }

    fun load(context: Context): List<Release> = runCatching {
        val text = context.assets.open("changelog.json").bufferedReader().use { it.readText() }
        val arr = JSONArray(text)
        (0 until arr.length()).map { i ->
            val o = arr.getJSONObject(i)
            val ch = o.getJSONArray("changes")
            Release(o.getString("version"), o.getString("date"), o.getString("time"), o.getString("title"),
                (0 until ch.length()).map { ch.getString(it) })
        }
    }.getOrDefault(emptyList())
}

/** Finder-style order: numbers before letters, and "2" before "10". */
object NaturalOrder : Comparator<String> {
    override fun compare(a: String, b: String): Int {
        var i = 0
        var j = 0
        while (i < a.length && j < b.length) {
            val ca = a[i]
            val cb = b[j]
            if (ca.isDigit() && cb.isDigit()) {
                var ei = i
                while (ei < a.length && a[ei].isDigit()) ei++
                var ej = j
                while (ej < b.length && b[ej].isDigit()) ej++
                val na = a.substring(i, ei).trimStart('0')
                val nb = b.substring(j, ej).trimStart('0')
                if (na.length != nb.length) return na.length - nb.length
                val c = na.compareTo(nb)
                if (c != 0) return c
                i = ei
                j = ej
            } else {
                val c = ca.lowercaseChar().compareTo(cb.lowercaseChar())
                if (c != 0) return c
                i++
                j++
            }
        }
        return (a.length - i) - (b.length - j)
    }
}
