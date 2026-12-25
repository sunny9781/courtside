package ca.sunny9781.courtside

/**
 * A built-in demo "provider" for Google Play's reviewers (and store screenshots): sign in with server "demo",
 * username "demo", password "demo". No network login; invented channels in a few categories, a guide made up on the
 * spot, and freely licensed test videos (Blender's open films and public HLS test streams) as the streams.
 * Nothing real: no real channels, broadcasters, teams or leagues.
 */
object Demo {
    val creds = Credentials("demo", "demo", "demo")

    /** Signed in with the demo login: league names on screen become generic (League.label). */
    @Volatile var active = false

    private val leagueNames = mapOf(
        "nba" to "Pro Basketball", "wnba" to "Women's Pro Basketball", "ncaam" to "College Basketball",
        "ncaaw" to "Women's College Basketball", "nfl" to "Pro Football", "ncaaf" to "College Football",
        "cfl" to "Canadian Football", "nhl" to "Pro Hockey", "mlb" to "Pro Baseball", "epl" to "Pro Soccer",
    )

    /** A generic name for a league ("Pro Basketball", "Soccer 2"), so nothing real shows in the demo. */
    fun leagueName(league: League): String = leagueNames[league.id] ?: run {
        val same = League.all.filter { it.sport == league.sport }
        if (same.size <= 1) league.sport.title else "${league.sport.title} ${same.indexOf(league) + 1}"
    }

    /**
     * Free test channels: sign in with server "free", username "free", password "free" and the app loads iptv-org's
     * public sports playlist as an ordinary M3U account. Nothing is hosted by us; the list is fetched from iptv-org
     * each time. Kept apart from the demo login on purpose: Google Play's reviewers must only see the invented demo.
     * Some links in a community list are dead or unlicensed, so this is for testing only.
     */
    const val FREE_PLAYLIST = "https://iptv-org.github.io/iptv/categories/sports.m3u"

    fun isFreeLogin(creds: Credentials): Boolean =
        creds.server.trim().lowercase().removePrefix("http://").removePrefix("https://").trimEnd('/') == "free" &&
            creds.username.trim().lowercase() == "free" && creds.password.trim() == "free"

    /** The login the app really uses: the free test login becomes the iptv-org M3U playlist, anything else is unchanged. */
    fun resolve(creds: Credentials): Credentials = if (isFreeLogin(creds)) Credentials.m3u(FREE_PLAYLIST, null) else creds

    /** "demo", "http://demo", "demo/" all count. */
    fun on(creds: Credentials): Boolean =
        creds.server.trim().lowercase().removePrefix("http://").removePrefix("https://").trimEnd('/') == "demo" &&
            creds.username.trim().lowercase() == "demo" && creds.password.trim() == "demo"

    private const val SPORTS = "1"
    private const val NEWS = "2"
    private const val MOVIES = "3"
    private const val KIDS = "4"

    val categories = listOf(
        ChannelCategory(SPORTS, "Demo Sports"),
        ChannelCategory(NEWS, "Demo News"),
        ChannelCategory(MOVIES, "Demo Movies"),
        ChannelCategory(KIDS, "Demo Kids"),
    )

    /** Freely licensed test streams: Big Buck Bunny and Tears of Steel are Blender films (CC BY). */
    private const val BUNNY = "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8"
    private const val STEEL = "https://demo.unified-streaming.com/k8s/features/stable/video/tears-of-steel/tears-of-steel.ism/.m3u8"
    private const val PATTERN = "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8"
    /** Which video each demo channel plays (the featured game's channels get Big Buck Bunny). */
    private val streams = mapOf(101 to BUNNY, 102 to STEEL, 103 to PATTERN, 104 to BUNNY,
        201 to STEEL, 202 to PATTERN, 301 to BUNNY, 401 to STEEL)

    private class Ch(val id: Int, val name: String, val category: String, val shows: List<String>)

    /** Debug builds only (the TV focus check): 26 more sports channels, so the list runs well past the screen. */
    @Volatile var many = false

    /** Debug builds only (the league chips check, 3.165): a busy basketball day with three leagues, far more than one screen. */
    @Volatile var busy = false

    private fun crowd(now: Long): List<DemoGame> {
        val hour = 3600_000L
        val base = now - now % (hour / 2)
        fun some(id: String, count: Int, live: Int, done: Int) = (1..count).map { n ->
            val state = if (n <= done) GameState.FINISHED else if (n <= done + live) GameState.LIVE else GameState.UPCOMING
            val start = when (state) { GameState.FINISHED -> base - 5 * hour; GameState.LIVE -> base - hour; else -> base + n * hour / 8 }
            fun score(k: Int) = if (state == GameState.UPCOMING) "" else "${50 + (n * k) % 37}"
            DemoGame(Game("busy-$id-$n", league(id), start, state, if (state == GameState.FINISHED) "Final" else if (state == GameState.LIVE) "2nd · ${n % 10}:15" else "",
                team("Easton $n", "Eagles", "E$n", score(7), ""), team("Weston $n", "Wolves", "W$n", score(11), ""), emptyList()), listOf(101))
        }
        return some("nba", 4, 1, 0) + some("ncaam", 40, 12, 4) + some("ncaaw", 12, 3, 0)
    }

    private val list: List<Ch> get() = if (!many) base else base.take(4) +
        (5..30).map { Ch(100 + it, "Tipoff Sports $it", SPORTS, listOf("Sports Desk", "Replay Hour", "Classic Game", "Late Show")) } + base.drop(4)

    private val base = listOf(
        Ch(101, "Tipoff Sports 1", SPORTS, listOf("Hoops Tonight: Bayport vs Pine Valley", "Tip-Off Live",
            "Fastbreak Highlights", "Hoops Tonight: Riverside vs Northgate")),
        Ch(102, "Tipoff Sports 2", SPORTS, listOf("Ice Night: Lakeview vs Summit", "Rink Report",
            "Ice Night: Bayport vs Timber Creek", "Extra Time Talk")),
        Ch(103, "Tipoff Sports 3", SPORTS, listOf("Gridiron Sunday: Coastal vs Prairie", "Endzone Review",
            "Gridiron Sunday: Highland vs Meadowbrook", "Kickoff Show")),
        Ch(104, "Tipoff Sports 4K", SPORTS, listOf("Match Day: Ashford vs Kingsbridge", "Pitchside",
            "Match Day: Elmwood vs Stonehill", "Full Time")),
        Ch(201, "Demo News", NEWS, listOf("Morning Desk", "Midday Update", "Evening Report", "World Tonight")),
        Ch(202, "Demo Weather", NEWS, listOf("Forecast Now", "Weekend Outlook", "Forecast Now", "Storm Watch")),
        Ch(301, "Demo Movies", MOVIES, listOf("Big Buck Bunny", "Tears of Steel", "Big Buck Bunny", "Open Movie Night")),
        Ch(401, "Demo Kids", KIDS, listOf("Cartoon Corner", "Story Time", "Cartoon Corner", "Science Kids")),
    )

    val account = AccountInfo("Active", null, 1, 0)

    val channels: List<Channel> get() {
        val names = categories.associate { it.id to it.name }
        return list.mapIndexed { i, c -> Channel(c.id, i + 1, c.name, c.category, names[c.category] ?: "", "demo.${c.id}", null, archiveDays = 3) }
    }

    /** 3.172: a pretend archive: the show on now and a few hours before it. */
    fun archive(now: Long): List<Programme> = (0..8).map { i ->
        val start = now - now % 3_600_000L - i * 3_600_000L
        Programme(if (i == 0) "Pregame Live" else "Replay: Classic Game $i", start, start + 3_600_000L)
    }

    fun streamUrl(channel: Channel): String = testUrls[channel.id] ?: streams[channel.id] ?: BUNNY

    /** Debug builds only: the live TV check (android/live-test.sh) plays its own test channels in the demo. */
    var testUrls: Map<Int, String> = emptyMap()

    /** 3.1: Movies & Shows in the demo plays the same open films (n picks one of the three). */
    fun vodUrl(n: Int): String = listOf(BUNNY, STEEL, PATTERN)[Math.floorMod(n, 3)]

    private fun team(location: String, nickname: String, abbr: String, score: String, record: String) =
        Team("$location $nickname", nickname, location, location, abbr, score, null, record)

    private fun league(id: String) = League.all.first { it.id == id }

    private class DemoGame(val game: Game, val channels: List<Int>)

    /** Invented games for today, each shown on a demo channel (the guide titles name both teams, so they match). */
    private fun games(now: Long): List<DemoGame> {
        val hour = 3600_000L
        val half = 30 * 60_000L
        val base = now - now % half
        return listOf(
            DemoGame(Game("demo-1", league("nba"), base - hour, GameState.LIVE, "3rd · 4:12",
                team("Bayport", "Hawks", "BAY", "88", "14-6"), team("Pine Valley", "Pumas", "PVP", "92", "12-8"),
                emptyList()), listOf(101, 104)),
            DemoGame(Game("demo-2", league("nhl"), base - hour, GameState.LIVE, "2nd · 08:41",
                team("Lakeview", "Lynx", "LKV", "2", "15-7-2"), team("Summit", "Storm", "SUM", "1", "11-9-4"),
                emptyList()), listOf(102)),
            DemoGame(Game("demo-3", league("nfl"), base - hour, GameState.LIVE, "3rd · 5:20",
                team("Coastal", "Cougars", "CST", "14", "8-4"), team("Prairie", "Pioneers", "PRA", "10", "7-5"),
                emptyList()), listOf(103)),
            DemoGame(Game("demo-4", league("nba"), base + 2 * hour, GameState.UPCOMING, "",
                team("Riverside", "Royals", "RIV", "", "10-10"), team("Northgate", "Knights", "NGK", "", "13-7"),
                emptyList()), listOf(101)),
            DemoGame(Game("demo-5", league("epl"), base - 3 * hour, GameState.FINISHED, "FT",
                team("Ashford", "Athletic", "ASH", "2", ""), team("Kingsbridge", "Rovers", "KBR", "1", ""),
                emptyList()), listOf(104)),
        ) + if (busy) crowd(now) else emptyList()
    }

    /** The demo's "scoreboard": invented teams, no logos. */
    fun schedule(now: Long = System.currentTimeMillis()): Pair<List<Game>, Map<String, String>> =
        games(now).map { it.game } to emptyMap()

    /** The game screenshots open on. */
    const val FEATURED = "demo-1"

    /** Programmes for the wanted channels between `from` and `to` (ms): 30 to 90 minutes each, lined up on the half hour. */
    fun guide(wanted: Set<String>, from: Long, to: Long): Map<String, List<Programme>> {
        val half = 30 * 60_000L
        val out = HashMap<String, List<Programme>>()
        val demoGames = games(System.currentTimeMillis())
        for (c in list) {
            val key = "demo.${c.id}"
            if (key !in wanted) continue
            // A sports channel shows its games (titled with both teams) and filler shows around them.
            val slots = demoGames.filter { c.id in it.channels }.map {
                val start = it.game.start ?: 0L
                Programme("${it.game.away.name} vs ${it.game.home.name}", start, start + 3 * half)
            }.sortedBy { it.start }
            val progs = ArrayList<Programme>()
            var t = from - from % half - half
            var n = ((t / half) + c.id).toInt()
            while (t < to) {
                val slot = slots.firstOrNull { it.start <= t && it.end > t } ?: slots.firstOrNull { it.start > t && it.start < t + 3 * half }
                if (slot != null && slot.start <= t) { progs.add(Programme(slot.title, t, slot.end)); t = slot.end; continue }
                var length = half * (1 + Math.floorMod(n * 7 + c.id, 3))   // 30, 60 or 90 minutes
                if (slot != null) length = minOf(length, slot.start - t)
                progs.add(Programme(c.shows[Math.floorMod(n, c.shows.size)], t, t + length))
                t += length
                n++
            }
            out[key] = progs
        }
        return out
    }
}
