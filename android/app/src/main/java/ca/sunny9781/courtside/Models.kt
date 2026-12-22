package ca.sunny9781.courtside

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.ui.graphics.vector.ImageVector

data class Credentials(
    val server: String,
    val username: String,
    val password: String,
    /**
     * 2.96: "m3u" for an M3U playlist account (null = Xtream Codes). For those, `server` holds the playlist address,
     * `username` is "m3u", `password` is empty and `guide` is the optional XMLTV guide address. Both addresses
     * usually contain the provider's login, so never log or share them.
     */
    val kind: String? = null,
    val guide: String? = null
) {
    val isM3U: Boolean get() = kind == M3U.KIND
    /** 3.21: a Stalker portal account (Stalker.kt): server = portal address, username = the box's MAC, no password. */
    val isStalker: Boolean get() = kind == Stalker.KIND
    /** No connection count or Xtream account calls: M3U playlists and Stalker portals. */
    val noConnectionCount: Boolean get() = isM3U || isStalker
    /** Same provider account (the password may differ). */
    fun sameAccount(other: Credentials?) = other != null && server == other.server && username == other.username
    /** "example.com" from "http://example.com:8080", for the accounts list. */
    val host: String get() = server.substringAfter("://").substringBefore("/").substringBefore("?").substringBefore("#")
        .substringAfterLast("@").substringBefore(":").ifEmpty { if (isM3U) "playlist" else server }
    /** For the accounts list: "example.com" (Xtream, with the username beside it) or "M3U · example.com". */
    val label: String get() = if (isM3U) "M3U · $host" else if (isStalker) "Portal · $host" else host
    /** The account's name in lists: the username, or "M3U · example.com" for a playlist (no username to show). */
    val title: String get() = if (isM3U || isStalker) label else username
    /** "Xtream Codes", "M3U playlist" or "Stalker portal", for account lists. */
    val kindName: String get() = if (isM3U) "M3U playlist" else if (isStalker) "Stalker portal (MAC)" else "Xtream Codes"

    companion object {
        /** An M3U playlist login (2.96): http:// is added when an address has no scheme. */
        fun m3u(playlist: String, guide: String?): Credentials {
            fun clean(s: String): String {
                val t = s.trim()
                return if (t.isEmpty() || t.contains("://")) t else "http://$t"
            }
            val g = clean(guide ?: "")
            return Credentials(clean(playlist), "m3u", "", kind = M3U.KIND, guide = g.ifEmpty { null })
        }

        /** 3.21: a Stalker portal login; the MAC is written 00:1A:79:AB:CD:EF whatever way it was typed. */
        fun stalker(portal: String, mac: String): Credentials {
            val p = portal.trim().let { if (it.isEmpty() || it.contains("://")) it else "http://$it" }
            return Credentials(p, Stalker.normalMac(mac) ?: mac.trim().uppercase(), "", kind = Stalker.KIND)
        }
    }
}

data class AccountInfo(
    val status: String,
    val expires: Long?,          // seconds since 1970
    val maxConnections: Int?,
    val activeConnections: Int?
) {
    companion object {
        /** What an M3U playlist account shows (2.96): no expiry date or connection count to ask for. */
        val m3u = AccountInfo("Active", null, null, null)
    }
}

data class ChannelCategory(val id: String, val name: String)

data class Channel(
    val id: Int,
    val number: Int?,
    val name: String,
    val categoryId: String,
    val categoryName: String,
    /** Lowercased XMLTV channel id, empty when the provider doesn't link one. */
    val epgId: String,
    val icon: String?,
    /**
     * 2.96: an M3U channel's own stream address (null for Xtream, where it's built from the login).
     * Contains the provider's login, so never log or share it.
     */
    val url: String? = null
) {
    /** For the EPG filter, which checks every channel on each key press. */
    val lowerName: String by lazy(LazyThreadSafetyMode.PUBLICATION) { name.lowercase() }
}

data class Programme(val title: String, val start: Long, val end: Long) {   // milliseconds
    /** The title split into words for the Matcher, worked out once (the guide is matched again on every refresh). */
    val words: List<String> by lazy(LazyThreadSafetyMode.PUBLICATION) { Matcher.tokens(title) }
}

/** Letters and numbers only: the word splitter the name helpers share, compiled once. */
internal val NonWord = Regex("[^\\p{L}\\p{N}]+")
private val PpvWord = Regex("\\bppv\\b")

/** Index of the first programme starting at or after `t` (the list is sorted by start). */
fun List<Programme>.firstStartingAtOrAfter(t: Long): Int {
    var lo = 0
    var hi = size
    while (lo < hi) {
        val mid = (lo + hi) ushr 1
        if (this[mid].start < t) lo = mid + 1 else hi = mid
    }
    return lo
}

/**
 * The programmes overlapping [from, to), found by binary search instead of a scan of the whole schedule. A channel's
 * programmes follow one another, so walking back from the first one starting at `to` until one ends by `from` finds
 * them all.
 */
fun List<Programme>.overlapping(from: Long, to: Long): List<Programme> {
    val hi = firstStartingAtOrAfter(to)
    var lo = hi
    while (lo > 0 && this[lo - 1].end > from) lo--
    return subList(lo, hi)
}

/** What's on at `at`. */
fun List<Programme>.on(at: Long): Programme? = overlapping(at, at + 1).firstOrNull()

enum class Sport(val title: String, val icon: ImageVector) {
    BASKETBALL("Basketball", Icons.Filled.SportsBasketball),
    FOOTBALL("Football", Icons.Filled.SportsFootball),
    HOCKEY("Hockey", Icons.Filled.SportsHockey),
    SOCCER("Soccer", Icons.Filled.SportsSoccer),
    BASEBALL("Baseball", Icons.Filled.SportsBaseball),
    FIGHTING("Fighting", Icons.Filled.SportsMma),
    TENNIS("Tennis", Icons.Filled.SportsTennis),
    MOTORSPORT("Motorsport", Icons.Filled.SportsMotorsports),
    GOLF("Golf", Icons.Filled.GolfCourse),
    RUGBY("Rugby", Icons.Filled.SportsRugby),
    AUSSIE_RULES("Aussie Rules", Icons.Filled.Sports),
    LACROSSE("Lacrosse", Icons.Filled.Sports),
    CRICKET("Cricket", Icons.Filled.SportsCricket),
    PICKLEBALL("Pickleball", Icons.Filled.SportsTennis);

    val leagues: List<League> get() = League.all.filter { it.sport == this }
}

data class League(
    val id: String,
    val name: String,
    val sport: Sport,
    /** Path in ESPN's public scoreboard feed. */
    val path: String,
    /** Words that identify this league in a channel name or guide title. */
    val keywords: Set<String>,
    /** Tournaments, races and fight cards rather than one team against another. */
    val isEvent: Boolean = false
) {
    /** The name screens show: the real one, or a generic one while signed in with the demo login (Demo.kt). */
    val label: String get() = if (Demo.active) Demo.leagueName(this) else name

    companion object {
        val all = listOf(
            League("nba", "NBA", Sport.BASKETBALL, "basketball/nba", setOf("nba")),
            League("wnba", "WNBA", Sport.BASKETBALL, "basketball/wnba", setOf("wnba")),
            League("ncaam", "NCAA Men", Sport.BASKETBALL, "basketball/mens-college-basketball", setOf("ncaab", "ncaa", "college", "cbb")),
            League("ncaaw", "NCAA Women", Sport.BASKETBALL, "basketball/womens-college-basketball", setOf("ncaaw", "ncaa", "college", "wbb")),
            League("nfl", "NFL", Sport.FOOTBALL, "football/nfl", setOf("nfl")),
            League("ncaaf", "NCAA", Sport.FOOTBALL, "football/college-football", setOf("ncaaf", "ncaa", "college", "cfb")),
            League("cfl", "CFL", Sport.FOOTBALL, "football/cfl", setOf("cfl")),
            League("nhl", "NHL", Sport.HOCKEY, "hockey/nhl", setOf("nhl")),
            League("mlb", "MLB", Sport.BASEBALL, "baseball/mlb", setOf("mlb")),
            League("epl", "Premier League", Sport.SOCCER, "soccer/eng.1", setOf("epl", "premier")),
            League("ucl", "Champions League", Sport.SOCCER, "soccer/uefa.champions", setOf("ucl", "champions")),
            League("mls", "MLS", Sport.SOCCER, "soccer/usa.1", setOf("mls")),
            League("laliga", "La Liga", Sport.SOCCER, "soccer/esp.1", setOf("laliga", "liga")),
            League("seriea", "Serie A", Sport.SOCCER, "soccer/ita.1", setOf("serie")),
            League("bundesliga", "Bundesliga", Sport.SOCCER, "soccer/ger.1", setOf("bundesliga")),
            League("ligue1", "Ligue 1", Sport.SOCCER, "soccer/fra.1", setOf("ligue")),
            League("ufc", "UFC", Sport.FIGHTING, "mma/ufc", setOf("ufc"), isEvent = true),
            // No free boxing schedule: its events and channels come from the TV guide, like pickleball.
            League("boxing", "Boxing", Sport.FIGHTING, "", setOf("boxing"), isEvent = true),
            League("atp", "ATP", Sport.TENNIS, "tennis/atp", setOf("atp", "tennis"), isEvent = true),
            League("wta", "WTA", Sport.TENNIS, "tennis/wta", setOf("wta", "tennis"), isEvent = true),
            League("f1", "Formula 1", Sport.MOTORSPORT, "racing/f1", setOf("f1", "formula"), isEvent = true),
            League("nascar", "NASCAR", Sport.MOTORSPORT, "racing/nascar-premier", setOf("nascar"), isEvent = true),
            League("indycar", "IndyCar", Sport.MOTORSPORT, "racing/irl", setOf("indycar"), isEvent = true),
            League("pga", "PGA Tour", Sport.GOLF, "golf/pga", setOf("pga", "golf"), isEvent = true),
            League("lpga", "LPGA", Sport.GOLF, "golf/lpga", setOf("lpga", "golf"), isEvent = true),
            League("sixnations", "Six Nations", Sport.RUGBY, "rugby/180659", setOf("rugby", "nations")),
            League("premrugby", "Premiership", Sport.RUGBY, "rugby/267979", setOf("rugby", "premiership")),
            League("urc", "URC", Sport.RUGBY, "rugby/270557", setOf("rugby", "urc")),
            League("top14", "Top 14", Sport.RUGBY, "rugby/270559", setOf("rugby", "top")),
            League("afl", "AFL", Sport.AUSSIE_RULES, "australian-football/afl", setOf("afl")),
            League("nll", "NLL", Sport.LACROSSE, "lacrosse/nll", setOf("nll", "lacrosse")),
            League("pll", "PLL", Sport.LACROSSE, "lacrosse/pll", setOf("pll", "lacrosse")),
            League("cricket", "Cricket", Sport.CRICKET, "cricket", setOf("cricket", "ipl", "bbl", "t20", "psl")),
            League("pickleball", "Pickleball", Sport.PICKLEBALL, "", setOf("pickleball", "ppa"))
        )
    }
}

data class Team(
    val name: String,
    val nickname: String,
    val shortName: String,
    val location: String,
    val abbr: String,
    val score: String,
    val logo: String?,
    val record: String = "",
    val linescores: List<String> = emptyList()
) {
    /** Scores that don't fit beside a name (cricket) go on their own line. */
    val hasLongScore: Boolean get() = score.length > 4

    companion object {
        val none = Team("", "", "", "", "", "", null)
    }
}

enum class GameState { UPCOMING, LIVE, FINISHED }

/** NFL RedZone's game id (a game screen of its channels, not one of today's games). */
const val REDZONE_ID = "redzone"

data class Game(
    val id: String,
    val league: League,
    val start: Long?,            // milliseconds
    val state: GameState,
    val statusText: String,
    val away: Team,
    val home: Team,
    val broadcasters: List<String>,
    val isEvent: Boolean = false,
    val eventTitle: String = "",
    val eventDetail: String = "",
    val venue: String = "",
    /** A channel for a sport with no schedule (pickleball), listed after its events. */
    val isChannel: Boolean = false,
    /**
     * How far through a live game is (0 at the start, 1 at the end of regulation, over 1 in overtime), from ESPN's
     * period and clock; -1 when unknown. Home puts the games nearest the end first (2.81).
     */
    val progress: Double = -1.0,
    /**
     * 3.118 Hide scores (Sunny): set when the scores were thrown away on arrival but the game was close near the end
     * at that moment, so Clutch Alert can still fire without the score being kept or shown. Never saved.
     */
    val close: Boolean = false
) {
    val title: String get() = if (isEvent) eventTitle else "${away.nickname} at ${home.nickname}"
    val hasSides: Boolean get() = away.name.isNotEmpty() && home.name.isNotEmpty()
    /** "LIVE · Q3 4:12", or just "LIVE" when there's no clock (3.163). */
    val liveText: String get() = if (statusText.isEmpty() || statusText.equals("Live", ignoreCase = true)) "LIVE" else "LIVE · $statusText"
    val headerText: String get() = buildString {
        append(league.label)
        when (state) {
            GameState.LIVE -> append(" · ").append(liveText)
            GameState.FINISHED -> append(" · ").append(statusText.ifEmpty { "Final" })
            GameState.UPCOMING -> append(" · ").append(statusText)
        }
    }
}

data class StreamMatch(
    val channel: Channel,
    val reason: String,
    val score: Int,
    val quality: String,
    val qualityRank: Int,
    val recent: Boolean,
    val local: Boolean,
    val likelyOnly: Boolean,
    val country: String?
) {
    val hidden: Boolean get() = local || likelyOnly

    val isPPV: Boolean
        get() {
            val text = (channel.name + " " + channel.categoryName).lowercase()
            return PpvWord.containsMatchIn(text) || text.contains("pay per view") || text.contains("pay-per-view")
        }

    /** 4K only when the channel's own name says so ("4K", "UHD", "2160p", "ᵁᴴᴰ"). */
    val is4K: Boolean
        get() {
            val upper = channel.name.uppercase()
            val words = upper.split(NonWord).toSet()
            return "4K" in words || "UHD" in words || upper.contains("4K") || upper.contains("2160P") ||
                channel.name.contains("ᵁᴴᴰ") || channel.name.contains("ᵘʰᵈ") || channel.name.contains("⁴ᴷ") || channel.name.contains("⁴ᵏ")
        }
}

/** What the player shows. The lineup is what up/down flips through. */
data class NowPlaying(val channel: Channel, val gameTitle: String?, val lineup: List<Channel>)


/** How far through a game is, from ESPN's period and clock (see Game.progress). -1 when the sport isn't known. */
object GameProgress {
    fun of(path: String, period: Int, clock: Double, detail: String): Double {
        if (period <= 0) return -1.0
        val lower = detail.lowercase()
        if (path.startsWith("baseball")) {
            val half = if (lower.startsWith("bot") || lower.startsWith("mid")) 0.5 else if (lower.startsWith("end")) 1.0 else 0.0
            return ((period - 1) + half) / 9
        }
        if (path.startsWith("soccer")) return maxOf(clock, (period - 1) * 2700.0) / 5400
        val (periods, seconds) = when {
            path.endsWith("/nba") -> 4 to 720.0
            path.endsWith("/wnba") || path.endsWith("womens-college-basketball") -> 4 to 600.0
            path.endsWith("mens-college-basketball") -> 2 to 1200.0
            path.startsWith("football") -> 4 to 900.0
            path.startsWith("hockey") -> 3 to 1200.0
            else -> return -1.0
        }
        val left = clock.coerceIn(0.0, seconds)
        if (period > periods) return 1 + (period - periods) * 0.01 + (1 - left / seconds) * 0.01
        return ((period - 1) * seconds + seconds - left) / (periods * seconds)
    }

    /**
     * 3.124 (Sunny): score cards in order of start time, finished games staying where they were instead of moving
     * to the end. Games that started together: the live one nearer its end first.
     */
    val order: Comparator<Game> = compareBy<Game> { it.start ?: Long.MAX_VALUE }
        .thenBy { if (it.state == GameState.LIVE) (if (it.progress >= 0) -it.progress else 1e9) else 0.0 }
}

/**
 * Clutch Alert (3.64, Sunny): a live game that's close near the end, worth switching to. "Near the end" comes from
 * Game.progress (1 = end of regulation, over 1 = overtime); "close" is a margin one or two scores can cover.
 * The same numbers as the Apple apps' `Clutch`.
 */
object Clutch {
    /** 3.95: Sports with close-game rules supported by Clutch Alert. */
    val supportedSports = listOf(Sport.BASKETBALL, Sport.FOOTBALL, Sport.HOCKEY, Sport.BASEBALL, Sport.SOCCER)

    fun leagues(sport: Sport) = League.all.filter { it.sport == sport && !it.isEvent && it.path.isNotEmpty() }

    fun selectedLeagues(raw: String): Set<String> = raw.split(",").filter { it.isNotEmpty() }.toSet()

    fun encode(ids: Set<String>): String = ids.sorted().joinToString(",")

    fun isClose(g: Game): Boolean {
        if (g.close) return g.state == GameState.LIVE
        if (g.state != GameState.LIVE || g.isEvent || !g.hasSides || g.progress < 0) return false
        val away = g.away.score.toIntOrNull() ?: return false
        val home = g.home.score.toIntOrNull() ?: return false
        val path = g.league.path
        val (late, margin) = when {
            // Last ~5 minutes (NBA), within 5 points.
            path.startsWith("basketball") -> 0.9 to 5
            // Last 6 minutes, within one score (8).
            path.startsWith("football") -> 0.9 to 8
            // Last 9 minutes of the third period, within a goal.
            path.startsWith("hockey") -> 0.85 to 1
            // From the 8th inning, within 2 runs.
            path.startsWith("baseball") -> 0.77 to 2
            // From the 75th minute, within a goal.
            path.startsWith("soccer") -> 0.83 to 1
            else -> return false
        }
        return g.progress >= late && kotlin.math.abs(away - home) <= margin
    }
}

/**
 * 3.118 Hide scores (Sunny, Settings › Sports): when on, scores are dropped the moment ESPN's (or a league's) game list
 * is read, before anything keeps them: nothing on screen, in memory or on disk holds a score. The list itself is
 * still needed for start times, live/finished and matching channels. Clutch Alert keeps only "close or not".
 */
object ScoreGate {
    @Volatile var hidden: Boolean = false
    /** 3.163 (Sunny): no Premium, so no game clock either (period, inning, time left): a plain LIVE or Final. */
    @Volatile var noClock: Boolean = false

    fun set(settings: Settings) { hidden = settings.hideScores; noClock = Premium.locked(Premium.Feature.SCORES) }

    fun clean(list: List<Game>): List<Game> = if (!hidden && !noClock) list else list.map {
        val game = if (hidden) it.withoutScores() else it
        if (noClock) game.withoutClock() else game
    }
}

private val calledOff = Regex("postpone|cancel|abandon|suspend|forfeit|walkover|delay", RegexOption.IGNORE_CASE)

/** Without the clock: nothing beside LIVE, and "Final" for a finished game (unless it was postponed or called off). */
fun Game.withoutClock(): Game = when (state) {
    GameState.LIVE -> if (statusText.isEmpty()) this else copy(statusText = "")
    GameState.FINISHED -> if (statusText == "Final" || calledOff.containsMatchIn(statusText)) this else copy(statusText = "Final")
    GameState.UPCOMING -> this
}

private val resultDetail = Regex("^(Leader|Winner|Won)\\b", RegexOption.IGNORE_CASE)

fun Game.withoutScores(): Game {
    if (away.score.isEmpty() && home.score.isEmpty() && away.linescores.isEmpty() && home.linescores.isEmpty() &&
        !resultDetail.containsMatchIn(eventDetail) && league.id != "cricket") return this
    val close = Clutch.isClose(this)
    // Cricket's status line is the score ("IND need 45 runs", "AUS won by 5 wickets"): plain words instead.
    val status = if (league.id == "cricket" && state != GameState.UPCOMING)
        (if (state == GameState.LIVE) "Live" else "Finished") else statusText
    return copy(
        away = away.copy(score = "", linescores = emptyList()),
        home = home.copy(score = "", linescores = emptyList()),
        statusText = status,
        eventDetail = if (resultDetail.containsMatchIn(eventDetail)) "" else eventDetail,
        close = close
    )
}
