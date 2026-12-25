package ca.sunny9781.courtside

import android.content.Context
import android.util.JsonReader
import android.util.JsonToken
import android.util.JsonWriter
import java.io.File

/**
 * The channels and guide saved on the device, so opening the app (or installing an update) reuses them until
 * they're older than Settings › Updates says, like the Apple apps. Scores are always fetched fresh.
 */
object Cache {
    data class Live(val savedAt: Long, val server: String, val categories: List<ChannelCategory>, val channels: List<Channel>)

    private fun liveFile(context: Context) = File(context.filesDir, "live.json")
    private fun guideFile(context: Context) = File(context.filesDir, "guide.json")

    fun saveLive(context: Context, server: String, categories: List<ChannelCategory>, channels: List<Channel>) = runCatching {
        val tmp = File(context.filesDir, "live.tmp")
        JsonWriter(tmp.bufferedWriter()).use { w ->
            w.beginObject()
            w.name("savedAt").value(System.currentTimeMillis())
            w.name("server").value(server)
            w.name("categories").beginArray()
            for (c in categories) w.beginArray().value(c.id).value(c.name).endArray()
            w.endArray()
            w.name("channels").beginArray()
            for (c in channels) {
                w.beginArray().value(c.id.toLong()).value(c.number?.toLong() ?: -1L).value(c.name).value(c.categoryId)
                    .value(c.categoryName).value(c.epgId).value(c.icon ?: "").value(c.url ?: "").value(c.archiveDays.toLong()).endArray()
            }
            w.endArray()
            w.endObject()
        }
        tmp.renameTo(liveFile(context))
    }

    fun loadLive(context: Context): Live? = runCatching {
        val file = liveFile(context)
        if (!file.exists()) return null
        JsonReader(file.bufferedReader()).use { r ->
            var savedAt = 0L
            var server = ""
            val cats = mutableListOf<ChannelCategory>()
            val chans = mutableListOf<Channel>()
            r.beginObject()
            while (r.hasNext()) {
                when (r.nextName()) {
                    "savedAt" -> savedAt = r.nextLong()
                    "server" -> server = r.nextString()
                    "categories" -> {
                        r.beginArray()
                        while (r.hasNext()) { r.beginArray(); cats.add(ChannelCategory(r.nextString(), r.nextString())); r.endArray() }
                        r.endArray()
                    }
                    "channels" -> {
                        r.beginArray()
                        while (r.hasNext()) {
                            r.beginArray()
                            val id = r.nextLong().toInt()
                            val number = r.nextLong().toInt().takeIf { it >= 0 }
                            val name = r.nextString(); val catId = r.nextString(); val catName = r.nextString()
                            val epg = r.nextString(); val icon = r.nextString().ifEmpty { null }
                            // 2.96: an M3U channel's own address (missing in files saved before).
                            val url = if (r.hasNext()) r.nextString().ifEmpty { null } else null
                            val archive = if (r.hasNext()) r.nextLong().toInt() else 0
                            chans.add(Channel(id, number, name, catId, catName, epg, icon, url, archive))
                            r.endArray()
                        }
                        r.endArray()
                    }
                    else -> r.skipValue()
                }
            }
            r.endObject()
            Live(savedAt, server, cats, chans)
        }
    }.getOrNull()

    fun saveGuide(context: Context, guide: Map<String, List<Programme>>) = runCatching {
        val tmp = File(context.filesDir, "guide.tmp")
        JsonWriter(tmp.bufferedWriter()).use { w ->
            w.beginObject()
            val now = System.currentTimeMillis()
            for ((id, list) in guide) {
                // 3.150: programmes that are already over aren't saved (loadGuide dropped them anyway).
                val keep = list.filter { it.end > now }
                if (keep.isEmpty()) continue
                w.name(id).beginArray()
                for (p in keep) w.beginArray().value(p.title).value(p.start).value(p.end).endArray()
                w.endArray()
            }
            w.endObject()
        }
        tmp.renameTo(guideFile(context))
    }

    /** When the guide was last downloaded (0 when there's no saved guide). */
    fun guideSavedAt(context: Context): Long = guideFile(context).let { if (it.exists()) it.lastModified() else 0L }

    fun loadGuide(context: Context): Map<String, List<Programme>> = runCatching {
        val file = guideFile(context)
        if (!file.exists()) return emptyMap()
        val now = System.currentTimeMillis()
        val out = HashMap<String, List<Programme>>()
        JsonReader(file.bufferedReader()).use { r ->
            r.beginObject()
            while (r.hasNext()) {
                val id = r.nextName()
                val list = ArrayList<Programme>()
                r.beginArray()
                while (r.hasNext()) {
                    r.beginArray()
                    val p = Programme(if (r.peek() == JsonToken.NULL) { r.nextNull(); "" } else r.nextString(), r.nextLong(), r.nextLong())
                    r.endArray()
                    if (p.end > now) list.add(p)    // what's already over isn't needed
                }
                r.endArray()
                if (list.isNotEmpty()) out[id] = list
            }
            r.endObject()
        }
        out
    }.getOrDefault(emptyMap())

    private fun matchesFile(context: Context) = File(context.filesDir, "matches.json")

    /** Each game's streams, so reopening the app shows them straight away (they're worked out again after). */
    fun saveMatches(context: Context, matches: Map<String, List<StreamMatch>>) = runCatching {
        val tmp = File(context.filesDir, "matches.tmp")
        JsonWriter(tmp.bufferedWriter()).use { w ->
            w.beginObject()
            for ((id, list) in matches) {
                w.name(id).beginArray()
                for (m in list) {
                    w.beginArray().value(m.channel.id.toLong()).value(m.reason).value(m.score.toLong()).value(m.quality)
                        .value(m.qualityRank.toLong()).value(m.recent).value(m.local).value(m.likelyOnly).value(m.country ?: "").endArray()
                }
                w.endArray()
            }
            w.endObject()
        }
        tmp.renameTo(matchesFile(context))
    }

    fun loadMatches(context: Context, channels: Map<Int, Channel>): Map<String, List<StreamMatch>> = runCatching {
        val file = matchesFile(context)
        if (!file.exists()) return emptyMap()
        val out = HashMap<String, List<StreamMatch>>()
        JsonReader(file.bufferedReader()).use { r ->
            r.beginObject()
            while (r.hasNext()) {
                val id = r.nextName()
                val list = ArrayList<StreamMatch>()
                r.beginArray()
                while (r.hasNext()) {
                    r.beginArray()
                    val ch = channels[r.nextLong().toInt()]
                    val reason = r.nextString(); val score = r.nextLong().toInt(); val quality = r.nextString()
                    val rank = r.nextLong().toInt(); val recent = r.nextBoolean(); val local = r.nextBoolean()
                    val likely = r.nextBoolean(); val country = r.nextString().ifEmpty { null }
                    r.endArray()
                    if (ch != null) list.add(StreamMatch(ch, reason, score, quality, rank, recent, local, likely, country))
                }
                r.endArray()
                out[id] = list
            }
            r.endObject()
        }
        out
    }.getOrDefault(emptyMap())

    fun clear(context: Context) {
        liveFile(context).delete()
        guideFile(context).delete()
        matchesFile(context).delete()
        scheduleFile(context).delete()
    }

    // 3.94: Disk cache for daily schedules so game cards appear immediately on launch and survive ESPN/VPN blocks.
    data class SavedSchedule(val games: List<Game>, val logos: Map<String, String>)

    private val scheduleLock = Any()
    private fun scheduleFile(context: Context) = File(context.filesDir, "schedule.json")

    fun saveSchedule(
        context: Context,
        day: String,
        games: List<Game>,
        logos: Map<String, String>,
        now: Long = System.currentTimeMillis()
    ) = synchronized(scheduleLock) {
        runCatching {
            val file = scheduleFile(context)
            val existingDays = HashMap<String, List<Game>>()
            val existingLogos = HashMap<String, String>()
            if (file.exists()) {
                readScheduleRaw(file, existingDays, existingLogos)
            }
            val keepFrom = Espn.dayAfter(-1, now)
            val pruned = existingDays.filterKeys { it >= keepFrom }.toMutableMap()
            val cleanGames = games.filter { !it.id.startsWith("guide-") }
            val updatedLeagues = cleanGames.map { it.league.id }.toSet()
            val keptForDay = (pruned[day] ?: emptyList()).filter { it.league.id !in updatedLeagues }
            pruned[day] = keptForDay + cleanGames
            // 3.118 Hide scores: nothing saved holds a score (older days included).
            if (ScoreGate.hidden) for (d in pruned.keys.toList()) pruned[d] = ScoreGate.clean(pruned[d] ?: emptyList())
            existingLogos.putAll(logos)
            // Logos only for leagues the app still has, so the list can't grow forever.
            val knownIds = League.all.map { it.id }.toSet()
            existingLogos.keys.retainAll(knownIds)

            val out = java.io.ByteArrayOutputStream()
            JsonWriter(out.bufferedWriter()).use { w ->
                w.beginObject()
                w.name("logos").beginObject()
                for ((k, v) in existingLogos.toSortedMap()) w.name(k).value(v)
                w.endObject()
                w.name("days").beginObject()
                for ((d, list) in pruned.toSortedMap()) {
                    w.name(d).beginArray()
                    for (g in list) writeGame(w, g)
                    w.endArray()
                }
                w.endObject()
                w.endObject()
            }
            val bytes = out.toByteArray()
            // Write only when something changed (it used to be rewritten every minute during live games).
            if (file.exists() && file.length() == bytes.size.toLong() && file.readBytes().contentEquals(bytes)) return@runCatching
            val tmp = File(context.filesDir, "schedule.tmp")
            tmp.writeBytes(bytes)
            tmp.renameTo(file)
        }
    }

    fun loadSchedule(
        context: Context,
        day: String,
        now: Long = System.currentTimeMillis()
    ): SavedSchedule = synchronized(scheduleLock) {
        runCatching {
            val file = scheduleFile(context)
            if (!file.exists()) return@runCatching SavedSchedule(emptyList(), emptyMap())
            val days = HashMap<String, List<Game>>()
            val logos = HashMap<String, String>()
            readScheduleRaw(file, days, logos)
            val raw = ScoreGate.clean(days[day] ?: emptyList())
            val adjusted = raw.map { g ->
                val start = g.start
                if (g.state == GameState.UPCOMING && start != null &&
                    now - start >= 0 && now - start < (3.5 * 3600_000L).toLong()
                ) {
                    g.copy(state = GameState.LIVE, statusText = "Live (scheduled)")
                } else g
            }.sortedBy { it.start ?: Long.MAX_VALUE }
            SavedSchedule(adjusted, logos)
        }.getOrDefault(SavedSchedule(emptyList(), emptyMap()))
    }

    private fun readScheduleRaw(
        file: File,
        daysOut: MutableMap<String, List<Game>>,
        logosOut: MutableMap<String, String>
    ) {
        val byId = League.all.associateBy { it.id }
        JsonReader(file.bufferedReader()).use { r ->
            r.beginObject()
            while (r.hasNext()) {
                when (r.nextName()) {
                    "logos" -> {
                        r.beginObject()
                        while (r.hasNext()) logosOut[r.nextName()] = r.nextString()
                        r.endObject()
                    }
                    "days" -> {
                        r.beginObject()
                        while (r.hasNext()) {
                            val d = r.nextName()
                            val list = ArrayList<Game>()
                            r.beginArray()
                            while (r.hasNext()) readGame(r, byId)?.let { list.add(it) }
                            r.endArray()
                            daysOut[d] = list
                        }
                        r.endObject()
                    }
                    else -> r.skipValue()
                }
            }
            r.endObject()
        }
    }

    private fun writeTeam(w: JsonWriter, t: Team) {
        w.beginArray()
            .value(t.name).value(t.nickname).value(t.shortName).value(t.location)
            .value(t.abbr).value(t.score).value(t.logo ?: "").value(t.record)
        w.beginArray()
        for (l in t.linescores) w.value(l)
        w.endArray()
        w.endArray()
    }

    private fun readTeam(r: JsonReader): Team {
        r.beginArray()
        val name = r.nextString()
        val nick = r.nextString()
        val short = r.nextString()
        val loc = r.nextString()
        val abbr = r.nextString()
        val score = r.nextString()
        val logo = r.nextString().ifEmpty { null }
        val record = r.nextString()
        val lines = ArrayList<String>()
        r.beginArray()
        while (r.hasNext()) lines.add(r.nextString())
        r.endArray()
        r.endArray()
        return Team(name, nick, short, loc, abbr, score, logo, record, lines)
    }

    private fun writeGame(w: JsonWriter, g: Game) {
        w.beginArray()
            .value(g.id).value(g.league.id).value(g.start ?: -1L).value(g.state.name)
            .value(g.statusText)
        writeTeam(w, g.away)
        writeTeam(w, g.home)
        w.beginArray()
        for (b in g.broadcasters) w.value(b)
        w.endArray()
        w.value(g.isEvent).value(g.eventTitle).value(g.eventDetail).value(g.venue)
        w.endArray()
    }

    private fun readGame(r: JsonReader, byId: Map<String, League>): Game? {
        r.beginArray()
        val id = r.nextString()
        val leagueId = r.nextString()
        val startRaw = r.nextLong()
        val start = startRaw.takeIf { it >= 0L }
        val state = runCatching { GameState.valueOf(r.nextString()) }.getOrDefault(GameState.UPCOMING)
        val status = r.nextString()
        val away = readTeam(r)
        val home = readTeam(r)
        val bcast = ArrayList<String>()
        r.beginArray()
        while (r.hasNext()) bcast.add(r.nextString())
        r.endArray()
        val isEvent = r.nextBoolean()
        val eventTitle = r.nextString()
        val eventDetail = r.nextString()
        val venue = r.nextString()
        r.endArray()
        val league = byId[leagueId] ?: return null
        return Game(id, league, start, state, status, away, home, bcast, isEvent, eventTitle, eventDetail, venue)
    }
}
