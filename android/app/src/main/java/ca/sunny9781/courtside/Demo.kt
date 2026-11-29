package ca.sunny9781.courtside

/**
 * A built-in demo "provider" for Google Play's reviewers (and store screenshots): sign in with server "demo",
 * username "demo", password "demo". No network login; invented channels in a few categories, a guide made up on the
 * spot, and freely licensed test videos (Blender's open films and public HLS test streams) as the streams.
 * Nothing real: no real channels, broadcasters, teams or leagues.
 */
object Demo {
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

    /** Freely licensed test streams. Big Buck Bunny, Sintel and Tears of Steel are Blender films (CC BY). */
    private val streams = listOf(
        "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8",                                                   // Big Buck Bunny
        "https://bitdash-a.akamaihd.net/content/sintel/hls/playlist.m3u8",                                    // Sintel
        "https://demo.unified-streaming.com/k8s/features/stable/video/tears-of-steel/tears-of-steel.ism/.m3u8", // Tears of Steel
        "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8", // Apple test pattern
    )

    private class Ch(val id: Int, val name: String, val category: String, val shows: List<String>)

    private val list = listOf(
        Ch(101, "Tipoff Sports 1", SPORTS, listOf("Hoops Tonight: Harbour City vs Pine Valley", "Tip-Off Live",
            "Fastbreak Highlights", "Hoops Tonight: Riverside vs Northgate")),
        Ch(102, "Tipoff Sports 2", SPORTS, listOf("Ice Night: Lakeview vs Summit", "Rink Report",
            "Ice Night: Bayport vs Timber Creek", "Extra Time Talk")),
        Ch(103, "Tipoff Sports 3", SPORTS, listOf("Gridiron Sunday: Coastal vs Prairie", "Endzone Review",
            "Gridiron Sunday: Highland vs Meadowbrook", "Kickoff Show")),
        Ch(104, "Tipoff Sports 4K", SPORTS, listOf("Match Day: Ashford vs Kingsbridge", "Pitchside",
            "Match Day: Elmwood vs Stonehill", "Full Time")),
        Ch(201, "Demo News", NEWS, listOf("Morning Desk", "Midday Update", "Evening Report", "World Tonight")),
        Ch(202, "Demo Weather", NEWS, listOf("Forecast Now", "Weekend Outlook", "Forecast Now", "Storm Watch")),
        Ch(301, "Demo Movies", MOVIES, listOf("Big Buck Bunny", "Sintel", "Tears of Steel", "Open Movie Night")),
        Ch(401, "Demo Kids", KIDS, listOf("Cartoon Corner", "Story Time", "Cartoon Corner", "Science Kids")),
    )

    val account = AccountInfo("Active", null, 1, 0)

    val channels: List<Channel> by lazy {
        val names = categories.associate { it.id to it.name }
        list.mapIndexed { i, c -> Channel(c.id, i + 1, c.name, c.category, names[c.category] ?: "", "demo.${c.id}", null) }
    }

    fun streamUrl(channel: Channel): String = streams[Math.floorMod(channel.id, streams.size)]

    /** Programmes for the wanted channels between `from` and `to` (ms): 30 to 90 minutes each, lined up on the half hour. */
    fun guide(wanted: Set<String>, from: Long, to: Long): Map<String, List<Programme>> {
        val half = 30 * 60_000L
        val out = HashMap<String, List<Programme>>()
        for (c in list) {
            val key = "demo.${c.id}"
            if (key !in wanted) continue
            val progs = ArrayList<Programme>()
            var t = from - from % half - half
            var n = ((t / half) + c.id).toInt()
            while (t < to) {
                val length = half * (1 + Math.floorMod(n * 7 + c.id, 3))   // 30, 60 or 90 minutes
                progs.add(Programme(c.shows[Math.floorMod(n, c.shows.size)], t, t + length))
                t += length
                n++
            }
            out[key] = progs
        }
        return out
    }
}
