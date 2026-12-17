package ca.sunny9781.courtside

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * 3.99: Settings › Score sources. Tests each place the app can get scores from (ESPN, ESPN's backup address, the
 * official NBA / NHL / MLB feeds) and the saved schedule on the device, so you can see what works with the VPN off
 * and with it on. Each test is one small download; nothing here holds a login or a stream address.
 */
object SourceCheck {
    class Source(val id: String, val title: String, val note: String)
    class Result(val ok: Boolean, val detail: String, val at: Long)

    val sources = listOf(
        Source("espn", "ESPN", "First choice for every sport"),
        Source("espn2", "ESPN backup address", "Tried if ESPN's main address fails"),
        Source("nba", "NBA official", "Used if ESPN fails (NBA)"),
        Source("nhl", "NHL official", "Used if ESPN fails (NHL)"),
        Source("mlb", "MLB official", "Used if ESPN fails (MLB)"),
        Source("saved", "Saved schedule", "Last good games kept on this device"),
    )

    /** The table's rows (3.102): id and the short name shown in the table. */
    val rows = listOf("espn" to "ESPN", "espn2" to "ESPN backup", "nba" to "NBA", "nhl" to "NHL", "mlb" to "MLB", "saved" to "Saved")

    /** A table cell: "✓ 0.4 s", "✗ blocked" or "–" (not tested yet). */
    fun cell(id: String, vpn: String): String = result(id, vpn)?.let { "${if (it.ok) "✓" else "✗"} ${it.detail}" } ?: "–"

    /** Keyed "source|off" or "source|on". */
    val results = mutableStateMapOf<String, Result>()
    var running by mutableStateOf<String?>(null)
        private set

    fun result(id: String, vpn: String): Result? = results["$id|$vpn"]

    suspend fun run(context: Context, vpn: String) {
        if (running != null) return
        running = vpn
        try {
            val day = Espn.sportsDay(System.currentTimeMillis())
            val iso = "${day.substring(0, 4)}-${day.substring(4, 6)}-${day.substring(6, 8)}"
            val urls = listOf(
                "espn" to "https://site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard",
                "espn2" to "https://site.web.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard",
                "nba" to "https://cdn.nba.com/static/json/liveData/scoreboard/todaysScoreboard_00.json",
                "nhl" to "https://api-web.nhle.com/v1/schedule/$iso",
                "mlb" to "https://statsapi.mlb.com/api/v1/schedule?sportId=1&date=$iso",
            )
            coroutineScope {
                urls.map { (id, url) -> async(Dispatchers.IO) { id to probe(url) } }.awaitAll()
            }.forEach { (id, r) -> results["$id|$vpn"] = r }
            val n = withContext(Dispatchers.IO) {
                runCatching { Cache.loadSchedule(context, day, System.currentTimeMillis()).games.size }.getOrDefault(0)
            }
            results["saved|$vpn"] = Result(n > 0, if (n > 0) "$n games" else "none", System.currentTimeMillis())
        } finally {
            running = null
        }
    }

    private fun probe(address: String): Result {
        val start = System.currentTimeMillis()
        return try {
            val conn = (URL(address).openConnection() as HttpURLConnection).apply {
                connectTimeout = 10_000
                readTimeout = 10_000
                setRequestProperty("User-Agent", "Mozilla/5.0")
            }
            try {
                val code = conn.responseCode
                if (code !in 200..299) return Result(false, "blocked", System.currentTimeMillis())
                val body = conn.inputStream.bufferedReader().use { it.readText() }
                if (runCatching { JSONObject(body) }.isFailure) return Result(false, "bad data", System.currentTimeMillis())
                Result(true, String.format(Locale.US, "%.1f s", (System.currentTimeMillis() - start) / 1000.0), System.currentTimeMillis())
            } finally {
                conn.disconnect()
            }
        } catch (e: SocketTimeoutException) {
            Result(false, "timed out", System.currentTimeMillis())
        } catch (e: Exception) {
            Result(false, "no connection", System.currentTimeMillis())
        }
    }
}
