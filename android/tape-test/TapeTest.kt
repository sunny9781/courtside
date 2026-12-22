package ca.sunny9781.courtside

import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/*
 * Checks TimeShiftTape.kt (live TV pause and rewind) on any computer, with a made-up channel sent at live speed by
 * android/live-test/server.py. Run by android/tape-test/run.sh.
 */
var fails = 0
fun check(name: String, ok: Boolean, detail: Any? = "") {
    println((if (ok) "PASS " else "FAIL ") + name + (if (detail != "") "  ($detail)" else ""))
    if (!ok) fails++
}

class HttpWire(private val url: String) : Wire {
    private var c: HttpURLConnection? = null
    override fun open() { c = (URL(url).openConnection() as HttpURLConnection).apply { readTimeout = 5000; inputStream } }
    override fun read(b: ByteArray, off: Int, len: Int) = c!!.inputStream.read(b, off, minOf(len, 8192))
    override fun close() { runCatching { c?.inputStream?.close() }; c?.disconnect() }
}

/** Reads like the player: a buffer of some seconds ahead, and nothing while it's full. */
class Reader(val line: LiveLine) {
    val index = TapeIndex()
    var packets = 0L; var broken = 0; var total = 0L; var ended = false; var error: Throwable? = null
    @Volatile var aheadUs = 6_000_000L
    @Volatile var playUs = 0L       // where the picture is (stream clock)
    @Volatile var paused = false
    @Volatile var stop = false
    val counters = HashMap<Int, Int>()
    val keep = java.io.ByteArrayOutputStream()
    private var carry = ByteArray(0)
    var t: Thread? = null
    fun start(at: Long) {
        stop = false
        t = thread {
            try {
                line.open(at)
                val b = ByteArray(65536)
                while (!stop) {
                    if (playUs != 0L && index.endUs - playUs > aheadUs) { Thread.sleep(10); continue }
                    val n = line.read(b, 0, 9400)
                    if (n < 0) { ended = true; break }
                    take(b, n)
                    if (playUs == 0L && index.endUs > 0) playUs = index.endUs
                }
            } catch (e: Throwable) { error = e }
        }
        thread { var last = System.nanoTime(); while (!stop && !ended) { Thread.sleep(20); val now = System.nanoTime()
            if (!paused && playUs != 0L && index.endUs > playUs) playUs += (now - last) / 1000; last = now } }
    }
    /** Every packet starts right and each stream's counter goes up by one: nothing lost, doubled or mixed up. */
    private fun take(b: ByteArray, n: Int) {
        index.feed(b, 0, n, total); total += n
        carry += b.copyOf(n)
        var i = 0
        while (i + 188 <= carry.size) {
            if (carry[i] != 0x47.toByte()) { broken++; i++; continue }
            val pid = (carry[i + 1].toInt() and 0x1F shl 8) or (carry[i + 2].toInt() and 0xFF)
            if (carry[i + 3].toInt() and 0x10 != 0 && pid != 0x1FFF) {
                val cc = carry[i + 3].toInt() and 15
                counters[pid]?.let { if ((it + 1) and 15 != cc) broken++ }
                counters[pid] = cc
            }
            packets++; i += 188
        }
        carry = carry.copyOfRange(i, carry.size)
    }
    fun jump(at: Long, us: Long) { stop = true; t!!.interrupt(); t!!.join(); carry = ByteArray(0); counters.clear(); playUs = us; start(at) }
}

fun count(base: String, what: String, name: String): Int =
    Regex("\"$what\": \\{[^}]*\"$name\": (\\d+)").find(URL("$base/count").readText())?.groupValues?.get(1)?.toInt() ?: 0
fun size(dir: File) = dir.walk().filter { it.isFile }.sumOf { it.length() }
const val S = 1_000_000L

fun main(args: Array<String>) {
    val base = args[0]
    val root = File(args[1]).apply { deleteRecursively(); mkdirs() }
    val log = java.util.Collections.synchronizedList(ArrayList<String>())
    val big = 1L shl 40
    fun line(name: String, dir: String, always: Boolean = false, keep: Long = 300 * S, piece: Long = 200_000, budget: (Long) -> Long = { big }) =
        LiveLine(File(root, dir), always, keep, piece, budget, { HttpWire("$base/$name") }, { log.add(it) })
    val jobs = ArrayList<Thread>()
    fun job(f: () -> Unit) { jobs.add(thread { f() }) }

    job {   // Pause only: nothing on storage until paused, then no gap, and back to live without a second connection.
        val l = line("two.ts", "a"); val r = Reader(l); r.start(0); l.started = true
        Thread.sleep(3000)
        check("pause only: nothing saved while watching live", size(File(root, "a")) == 0L)
        r.paused = true; check("pause: accepted", l.hold())
        Thread.sleep(8000)
        check("pause: saving", size(File(root, "a")) > 300_000, size(File(root, "a")))
        val behind = (l.index.endUs - r.playUs) / 1e6
        r.paused = false; Thread.sleep(3000)
        check("resume: carries on, nothing lost or doubled", r.broken == 0 && r.error == null && !r.ended, "broken ${r.broken} ${r.error}")
        check("resume: still behind", (l.index.endUs - r.playUs) / 1e6 > behind - 1.5, behind)
        val m = l.index.find(l.index.endUs - 3 * S)!!
        l.release(); r.jump(m.at, m.timeUs)
        Thread.sleep(5000)
        check("back to live: caught up, saving stopped", !l.isPumping && r.broken == 0 && l.index.endUs - r.playUs < 8 * S, "${(l.index.endUs - r.playUs) / 1e6} s, broken ${r.broken}")
        Thread.sleep(1500)
        check("back to live: storage empty again", size(File(root, "a")) == 0L, size(File(root, "a")))
        check("one connection all along", count(base, "opened", "two.ts") == 1 && count(base, "peak", "two.ts") == 1)
        l.close(); Thread.sleep(1500)
        check("closed: connection and files gone", count(base, "open", "two.ts") == 0 && !File(root, "a").exists())
    }
    job {   // Always keeping: rewind without having paused.
        val l = line("captions.ts", "b", always = true); val r = Reader(l); r.start(0); l.started = true
        Thread.sleep(9000)
        val m = l.index.find(r.playUs - 6 * S)!!
        check("rewind: a whole picture at or before the moment", m.timeUs <= r.playUs - 6 * S && r.playUs - m.timeUs < 8 * S, (r.playUs - m.timeUs) / 1e6)
        check("rewind: accepted", l.hold()); r.jump(m.at, m.timeUs)
        Thread.sleep(4000)
        check("rewind: plays on from there", r.broken == 0 && r.error == null && !l.lostPlace, "broken ${r.broken}")
        check("rewind: one connection", count(base, "opened", "captions.ts") == 1)
        l.close()
    }
    job {   // Limits: time, size, and storage filling up.
        val l = line("plain.ts?limit", "c", always = true, keep = 5 * S, piece = 50_000); val r = Reader(l); r.start(0); l.started = true
        Thread.sleep(12_000)
        val kept = (l.index.endUs - l.index.oldest()!!.timeUs) / 1e6
        check("time limit: only the asked-for time is kept", kept in 4.0..7.5, kept)
        r.paused = true; l.hold(); Thread.sleep(14_000)
        check("paused past the limit: the oldest is let go, and it's noticed", l.lostPlace)
        l.close()
        var room = big
        val m = line("plain.ts?full", "d", always = true, piece = 50_000) { used -> room.coerceAtMost(400_000).let { if (room == 0L) 0 else it } }
        val q = Reader(m); q.start(0); m.started = true
        Thread.sleep(6000)
        check("size limit", size(File(root, "d")) in 200_000..460_000, size(File(root, "d")))
        room = 0; Thread.sleep(3000)
        check("storage full while live: let go, still watching", size(File(root, "d")) == 0L && !m.canKeep && !m.isOver && q.error == null && !q.ended && q.broken == 0)
        check("storage full: pause isn't offered", !m.hold())
        m.close()
    }
    job {   // Storage fills up while paused: what was saved plays, then it ends (the app goes back to live).
        var room = big
        val l = line("plain.ts?paused", "e", piece = 50_000) { if (room == 0L) 0 else big }
        val r = Reader(l); r.start(0); l.started = true
        Thread.sleep(2500); r.paused = true; l.hold(); Thread.sleep(6000); room = 0; Thread.sleep(2000)
        check("storage full while paused: stops", l.isOver && size(File(root, "e")) > 0)
        r.paused = false; r.aheadUs = 60 * S; Thread.sleep(1500)
        check("storage full while paused: the saved part plays, then ends", r.ended && r.broken == 0 && r.error == null, "ended ${r.ended}, broken ${r.broken}, ${r.error}, at ${l.playerAt} of ${l.start}-${l.end}")
        l.close()
        // Files cleared by the system behind the app's back.
        val m = line("plain.ts?cleared", "f", piece = 50_000); val q = Reader(m); q.start(0); m.started = true
        Thread.sleep(2500); q.paused = true; m.hold(); Thread.sleep(5000)
        File(root, "f").deleteRecursively(); q.paused = false; q.aheadUs = 60 * S; Thread.sleep(2500)
        check("files cleared by the system: ends without an error", q.ended && q.error == null, q.error)
        m.close()
        // A folder that can't be written to.
        File(root, "g").writeText("x")
        val n = line("plain.ts?nofolder", "g", always = true); val p = Reader(n); p.start(0); n.started = true; Thread.sleep(3000)
        check("can't write: still watching", !n.canKeep && !p.ended && p.error == null && p.broken == 0)
        n.close()
    }
    jobs.forEach { it.join() }
    // The provider hangs up (on every open channel, so on its own).
    val a = line("two.ts?drop", "h"); val ra = Reader(a); ra.start(0); a.started = true
    val b = line("captions.ts?live", "i", always = true); val rb = Reader(b); rb.start(0); b.started = true
    val c = line("plain.ts?early", "j"); val rc = Reader(c); rc.start(0)
    Thread.sleep(3000); ra.paused = true; a.hold(); Thread.sleep(3000)
    URL("$base/drop").readText(); Thread.sleep(8000)
    check("dropped while live: ends, for the app to reopen", rb.ended && rb.error == null)
    check("dropped before the first picture: told as before", rc.ended || rc.error is IOException, rc.error)
    ra.paused = false; ra.aheadUs = 60 * S; Thread.sleep(2500)
    check("dropped while paused: opened again and joined on", !ra.ended && ra.error == null && a.isPumping, "${ra.ended} ${ra.error}")
    // The join itself may cut one piece of sound short, never more.
    check("dropped while paused: joined without a mess", ra.broken in 0..6, ra.broken)
    check("never two connections", listOf("two.ts", "captions.ts").all { count(base, "peak", it) == 1 })
    a.close(); b.close(); c.close(); Thread.sleep(1500)
    check("everything cleaned up", size(root) <= 1, size(root))
    println("log: ${log.toSet()}")
    println("FAILS=$fails")
    System.exit(if (fails == 0) 0 else 1)
}
