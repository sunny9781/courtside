package ca.sunny9781.courtside

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InterruptedIOException
import java.io.RandomAccessFile
import java.util.concurrent.locks.ReentrantLock

/*
 * 3.159 (Sunny): pausing and rewinding live TV, the part that keeps the last few minutes on the device's storage. Plain
 * Java only (no Android or player classes), so android/tape-test/run.sh can check it on any computer.
 * TimeShift.kt connects it to the player.
 */

/** How much of the device's storage live TV may use. Being careful comes first: too little room means none at all. */
object TapeRoom {
    /** Always left free, whatever the setting. */
    const val KEEP_FREE = 750L * 1024 * 1024
    /** Less than this isn't worth having (about a minute of HD). */
    const val LEAST = 60L * 1024 * 1024
    private const val MOST = 700L * 1024 * 1024
    private const val MOST_SMALL = 300L * 1024 * 1024

    /** The most bytes to keep now. [free] is what the storage has left, [used] what the tape already holds. 0 = off. */
    fun budget(free: Long, used: Long, small: Boolean): Long {
        val room = minOf(free + used - KEEP_FREE, if (small) MOST_SMALL else MOST)
        return if (room < LEAST) 0L else room
    }
}

/**
 * Reads the clock marks and the start of whole pictures ("keyframes") as a channel's bytes go by, so a moment can be
 * found again. [start] is where in the stream a mark's packet begins.
 */
class TapeIndex {
    class Mark(val at: Long, val timeUs: Long)

    /** Whole pictures, where playing can start cleanly. */
    private val keys = ArrayDeque<Mark>()
    /** About two a second, for channels whose pictures can't be told apart. */
    private val marks = ArrayDeque<Mark>()
    private val packet = ByteArray(PACKET)
    private var have = 0
    private var packetAt = 0L
    private var clockPid = -1
    private var clockIsVideo = false
    private var lastTicks = NONE
    private var lastMarkUs = Long.MIN_VALUE

    /** The newest moment seen, on the stream's own clock (microseconds). */
    var endUs = Long.MIN_VALUE
        private set
    /** Where the stream's clock last jumped (another programme spliced in): nothing before it can be gone back to. */
    var jumpAt = 0L
        private set

    @Synchronized
    fun feed(b: ByteArray, off: Int, len: Int, at: Long) {
        var i = off
        val end = off + len
        while (i < end) {
            if (have == 0) {
                if (b[i] != SYNC) { i++; continue }
                packetAt = at + (i - off)
            }
            val n = minOf(PACKET - have, end - i)
            System.arraycopy(b, i, packet, have, n)
            have += n
            i += n
            if (have == PACKET) { have = 0; packet() }
        }
    }

    private fun packet() {
        if (packet[1].toInt() and 0x40 == 0) return   // not the start of a picture or a piece of sound
        val pid = (packet[1].toInt() and 0x1F shl 8) or (packet[2].toInt() and 0xFF)
        if (clockIsVideo && pid != clockPid) return
        val control = packet[3].toInt()
        if (control and 0x10 == 0) return
        var p = 4
        var random = false
        if (control and 0x20 != 0) {
            val size = packet[4].toInt() and 0xFF
            if (size > 0) random = packet[5].toInt() and 0x40 != 0
            p += 1 + size
        }
        if (p + 14 > PACKET || packet[p].toInt() != 0 || packet[p + 1].toInt() != 0 || packet[p + 2].toInt() != 1) return
        val kind = packet[p + 3].toInt() and 0xFF
        val video = kind in 0xE0..0xEF
        val sound = kind in 0xC0..0xDF || kind == 0xBD
        if (!video && !sound) return
        if (packet[p + 7].toInt() and 0x80 == 0) return
        if (video && !clockIsVideo) { clockPid = pid; clockIsVideo = true; keys.clear(); marks.clear(); lastMarkUs = Long.MIN_VALUE }
        if (clockPid < 0) clockPid = pid
        if (pid != clockPid) return
        val raw = stamp(packet, p)
        // The clock starts again from 0 every 26.5 hours: carry on counting, like the player does.
        val ticks = if (lastTicks == NONE) raw else lastTicks + signed(raw - lastTicks)
        val timeUs = ticks * 100 / 9
        if (lastTicks != NONE && (ticks - lastTicks > JUMP || lastTicks - ticks > JUMP / 5)) {
            keys.clear(); marks.clear(); lastMarkUs = Long.MIN_VALUE; endUs = Long.MIN_VALUE; jumpAt = packetAt
        }
        lastTicks = ticks
        if (timeUs > endUs) endUs = timeUs
        if (random || video && wholePicture(p + 9 + (packet[p + 8].toInt() and 0xFF))) keys.addLast(Mark(packetAt, timeUs))
        if (lastMarkUs == Long.MIN_VALUE || timeUs - lastMarkUs >= 500_000) { marks.addLast(Mark(packetAt, timeUs)); lastMarkUs = timeUs }
    }

    /** The first bytes of a picture say whether it stands alone: H.264, HEVC and MPEG-2. */
    private fun wholePicture(from: Int): Boolean {
        var i = from
        while (i + 4 < PACKET) {
            if (packet[i].toInt() == 0 && packet[i + 1].toInt() == 0 && packet[i + 2].toInt() == 1) {
                val nal = packet[i + 3].toInt() and 0xFF
                if (nal == 0xB3) return true                                     // MPEG-2 sequence header
                if (nal and 0x80 == 0 && (nal and 0x1F == 7 || nal and 0x1F == 5) && nal and 0x60 != 0) return true   // H.264 SPS, IDR
                if (packet[i + 4].toInt() == 1 && (nal shr 1) in HEVC_START) return true
                i += 3
            } else i++
        }
        return false
    }

    /** The time on a packet of the picture (or sound) the clock is read from, null for any other packet. */
    fun ticksOf(p: ByteArray): Long? {
        if (p[1].toInt() and 0x40 == 0 || (p[1].toInt() and 0x1F shl 8) or (p[2].toInt() and 0xFF) != clockPid) return null
        val at = 4 + if (p[3].toInt() and 0x20 != 0) 1 + (p[4].toInt() and 0xFF) else 0
        if (at + 14 > PACKET || p[at].toInt() != 0 || p[at + 1].toInt() != 0 || p[at + 2].toInt() != 1) return null
        return if (p[at + 7].toInt() and 0x80 == 0) null else stamp(p, at)
    }

    @Synchronized
    fun firstAtOrAfter(at: Long): Mark? = marks.firstOrNull { it.at >= at }

    /** Forget what's no longer kept. */
    @Synchronized
    fun dropBefore(at: Long) {
        while (keys.isNotEmpty() && keys.first().at < at) keys.removeFirst()
        while (marks.isNotEmpty() && marks.first().at < at) marks.removeFirst()
    }

    /** The oldest moment that can be played, or null. */
    @Synchronized
    fun oldest(): Mark? = keys.firstOrNull() ?: marks.firstOrNull()

    /** Where to start to play [timeUs]: the whole picture at or just before it (the oldest one when it's gone). */
    @Synchronized
    fun find(timeUs: Long): Mark? {
        val key = before(keys, timeUs)
        val mark = before(marks, timeUs) ?: return key
        // A channel with whole pictures very far apart (or none that can be told): start near it instead.
        return if (key == null || timeUs - key.timeUs > 15_000_000 && mark.timeUs > key.timeUs) mark else key
    }

    private fun before(list: ArrayDeque<Mark>, timeUs: Long): Mark? {
        if (list.isEmpty()) return null
        var low = 0
        var high = list.size - 1
        while (low < high) {
            val middle = (low + high + 1) / 2
            if (list[middle].timeUs <= timeUs) low = middle else high = middle - 1
        }
        return list[low]
    }

    companion object {
        const val PACKET = 188
        private const val SYNC: Byte = 0x47
        private const val NONE = Long.MIN_VALUE
        private const val WRAP = 1L shl 33
        private const val JUMP = 10L * 90_000
        private val HEVC_START = setOf(16, 17, 18, 19, 20, 21, 32, 33)

        private fun stamp(b: ByteArray, p: Int): Long =
            (b[p + 9].toLong() and 0x0E shl 29) or (b[p + 10].toLong() and 0xFF shl 22) or (b[p + 11].toLong() and 0xFE shl 14) or
                (b[p + 12].toLong() and 0xFF shl 7) or (b[p + 13].toLong() and 0xFF shr 1)

        /** The shortest way round the clock, back or forward. */
        fun signed(d: Long): Long {
            val m = ((d % WRAP) + WRAP) % WRAP
            return if (m >= WRAP / 2) m - WRAP else m
        }
    }
}

/**
 * The bytes kept, as a row of small files: new ones go on the end, and the oldest file is deleted when there's more than
 * wanted. Places are counted from the start of the stream, and never go back. Not safe to share: [LiveLine] guards it.
 */
class TapeFiles(private val dir: File, private val pieceSize: Long) {
    private class Piece(val file: File, val at: Long) { var size = 0L }

    private val pieces = ArrayDeque<Piece>()
    private var out: FileOutputStream? = null
    private var reading: RandomAccessFile? = null
    private var readingPiece: Piece? = null
    private var number = 0

    /** The first byte kept, and the place after the last one. Equal when nothing is. */
    var start = 0L
        private set
    var end = 0L
        private set
    val size: Long get() = end - start

    /** Adds bytes; true when a new file was started (time to look at the free space). */
    @Throws(IOException::class)
    fun add(b: ByteArray, off: Int, len: Int): Boolean {
        var last = pieces.lastOrNull()
        val fresh = last == null || out == null || last.size >= pieceSize
        if (fresh) {
            out?.close()
            out = null
            if (!dir.isDirectory && !dir.mkdirs()) throw IOException("No folder")
            last = Piece(File(dir, "${number++}.ts"), end)
            out = FileOutputStream(last.file)
            pieces.addLast(last)
        }
        out!!.write(b, off, len)
        last!!.size += len
        end += len
        return fresh
    }

    /** Bytes that went by without being kept: whatever was kept is let go, since there's a hole after it. */
    fun skip(len: Int) {
        if (pieces.isNotEmpty()) clear()
        end += len
        start = end
    }

    @Throws(IOException::class)
    fun read(at: Long, b: ByteArray, off: Int, len: Int): Int {
        var piece = readingPiece
        if (piece == null || at < piece.at || at >= piece.at + piece.size) {
            piece = pieces.lastOrNull { it.at <= at && at < it.at + it.size } ?: throw IOException("Not kept")
            reading?.close()
            reading = null
            readingPiece = null
            reading = RandomAccessFile(piece.file, "r")
            readingPiece = piece
        }
        val file = reading!!
        file.seek(at - piece.at)
        val n = file.read(b, off, minOf(len.toLong(), piece.at + piece.size - at).toInt())
        if (n <= 0) throw IOException("Gone")   // the system cleared the app's cache
        return n
    }

    /** Deletes the oldest file (never the one being written). */
    fun dropOldest(): Boolean {
        if (pieces.size < 2) return false
        val p = pieces.removeFirst()
        if (readingPiece === p) closeReading()
        p.file.delete()
        start = pieces.first().at
        return true
    }

    /** Where the second file starts: what [dropOldest] would leave as the beginning. */
    val next: Long? get() = pieces.getOrNull(1)?.at

    private fun closeReading() {
        runCatching { reading?.close() }
        reading = null
        readingPiece = null
    }

    fun clear() {
        closeReading()
        runCatching { out?.close() }
        out = null
        pieces.forEach { it.file.delete() }
        pieces.clear()
        start = end
    }

    fun delete() {
        clear()
        dir.deleteRecursively()
    }
}

/** The connection to the provider. Only ever one at a time per channel. */
interface Wire {
    @Throws(IOException::class) fun open()
    @Throws(IOException::class) fun read(b: ByteArray, off: Int, len: Int): Int
    fun close()
}

/**
 * One channel being watched: its one connection, and the last minutes of it when they're being kept.
 *
 * Watching live, the player reads straight from the connection, as if none of this was here (with [keepAlways], a copy
 * goes to storage on the way past). Once paused or behind, a thread of its own keeps the connection flowing into
 * storage and the player reads from there. Back at the live moment, the player takes the connection back.
 *
 * Anything that goes wrong with storage (full, slow, cleared by the system) stops the keeping, never the watching.
 */
class LiveLine(
    dir: File,
    private val keepAlways: Boolean,
    private val keepUs: Long,
    pieceSize: Long,
    /** Bytes that may be kept, given what is kept now (0 = none): asked again with every new file. */
    private val budget: (used: Long) -> Long,
    private val newWire: () -> Wire,
    /** For the connection log. */
    private val say: (String) -> Unit = {},
) {
    private val lock = Object()
    /** Held while the connection is being read or replaced. */
    private val wireLock = ReentrantLock()
    @Volatile private var wire: Wire? = null
    private val files = TapeFiles(dir, pieceSize)
    val index = TapeIndex()

    private var pump: Thread? = null
    @Volatile private var pumping = false
    /** Hand the connection back to the player once it has caught up. */
    private var handBack = false
    @Volatile private var closed = false
    /** The connection is gone for good: what's kept can still be played, then it ends. */
    @Volatile private var over = false
    @Volatile private var keeping = true
    /** Set once the first picture showed: from then on a dropped connection ends the stream instead of being an error. */
    @Volatile var started = false
    /** Not now (multiview): watching live is left alone, and nothing new is saved. */
    @Volatile var resting = false
    private var allowed = -1L
    private var writeNs = 0L
    private var pieceSince = 0L

    /** Where the player's next byte comes from. */
    @Volatile var playerAt = 0L
        private set
    @Volatile var end = 0L
        private set
    @Volatile var start = 0L
        private set

    val canKeep: Boolean get() = keeping && !resting && !closed && !over
    val isOver: Boolean get() = over || closed
    val isPumping: Boolean get() = pumping
    /** The player was overtaken: what it would read next has already been let go. */
    val lostPlace: Boolean get() = playerAt < start

    // MARK: The player's side

    /** Opens the connection the first time; later (a jump back or forward), only moves the player's place. */
    @Throws(IOException::class)
    fun open(at: Long) {
        if (closed) throw IOException("Closed")
        if (wire == null && !over && !pumping) {
            lockWire()
            try {
                if (closed) throw IOException("Closed")
                val w = newWire()
                try { w.open() } catch (e: IOException) { w.close(); throw e }
                wire = w
            } finally { wireLock.unlock() }
        }
        synchronized(lock) { playerAt = at.coerceIn(files.start, files.end) }
    }

    @Throws(InterruptedIOException::class)
    private fun lockWire() {
        try { wireLock.lockInterruptibly() } catch (e: InterruptedException) { throw InterruptedIOException() }
    }

    /** The next bytes, waiting for them if need be. -1 at the end. */
    @Throws(IOException::class)
    fun read(b: ByteArray, off: Int, len: Int): Int {
        while (true) {
            synchronized(lock) {
                if (closed) return -1
                if (playerAt < files.start) playerAt = index.oldest()?.at?.coerceAtLeast(files.start) ?: files.start
                if (playerAt < files.end) {
                    try {
                        val n = files.read(playerAt, b, off, len)
                        playerAt += n
                        return n
                    } catch (e: IOException) { lost("Saved live TV was cleared", live = false); return -1 }
                }
                if (over) return -1
                if (pumping && handBack) { pumping = false; handBack = false }
                if (pumping) {
                    try { lock.wait(250) } catch (e: InterruptedException) { throw InterruptedIOException() }
                    return@synchronized
                }
            }
            if (Thread.interrupted()) throw InterruptedIOException()
            val direct = !pumping && playerAt >= files.end
            if (direct) direct(b, off, len)?.let { return it }
        }
    }

    /** Straight from the connection. Null: things changed meanwhile, look again. */
    private fun direct(b: ByteArray, off: Int, len: Int): Int? {
        lockWire()
        try {
            synchronized(lock) { if (closed || over || pumping || playerAt < files.end) return null }
            val w = wire ?: throw IOException("Not open")
            val n = try { w.read(b, off, len) } catch (e: InterruptedIOException) {
                if (Thread.currentThread().isInterrupted || closed || e !is java.net.SocketTimeoutException) throw e
                dropped(e); return -1
            } catch (e: IOException) { dropped(e); return -1 }
            if (n < 0) { dropped(null); return -1 }
            synchronized(lock) {
                if (closed) return -1
                // Paused while waiting for these bytes: they're kept too.
                take(b, off, n, keep = keepAlways && !resting || pumping, live = true)
                playerAt = files.end
            }
            return n
        } finally { wireLock.unlock() }
    }

    /** The connection ended while watching live. Before the first picture it's an error the player knows how to handle. */
    private fun dropped(e: IOException?) {
        if (!started) {
            wire?.close(); wire = null
            synchronized(lock) { files.clear() }
            if (e != null) throw e
        }
        finish()
    }

    private fun finish() {
        over = true
        wire?.close(); wire = null
        synchronized(lock) { pumping = false; lock.notifyAll() }
    }

    // MARK: Keeping

    /** Bytes from the connection. [live]: the player gets them right now, so storage failing doesn't cost it anything. */
    private fun take(b: ByteArray, off: Int, n: Int, keep: Boolean, live: Boolean) {
        index.feed(b, off, n, files.end)
        if (!keep || !keeping) files.skip(n)
        else try {
            val from = System.nanoTime()
            val fresh = files.add(b, off, n)
            writeNs += System.nanoTime() - from
            if (fresh) checkRoom(live)
            if (keeping) trim()   // what was saved stays playable when the room runs out
        } catch (e: IOException) {
            lost("No room to save live TV", live)
            if (live) files.skip(n)
        }
        index.dropBefore(files.start)
        start = files.start
        end = files.end
    }

    /** With every new file: is there still room, and is the storage quick enough? */
    private fun checkRoom(live: Boolean) {
        allowed = budget(files.size)
        if (allowed <= 0) { lost("Storage is low: live TV isn't being saved", live); return }
        val now = System.nanoTime()
        val slow = pieceSince != 0L && now - pieceSince > 1_000_000_000 && writeNs > (now - pieceSince) / 2
        pieceSince = now
        writeNs = 0
        if (slow) lost("Storage is too slow to save live TV", live)
    }

    private fun trim() {
        while (files.size > allowed && files.dropOldest()) Unit
        // The oldest file goes once there's enough without it.
        while (true) {
            val after = files.next?.let { index.firstAtOrAfter(it) } ?: break
            if (index.endUs - after.timeUs < keepUs || !files.dropOldest()) break
            index.dropBefore(files.start)
        }
    }

    /** Storage let us down: stop keeping. The live connection carries on if the player is at the live moment. */
    private fun lost(why: String, live: Boolean) {
        if (!keeping) return
        keeping = false
        pumping = false
        say(why)
        // Behind: the bytes to come have nowhere to go, so what's kept is played to its end.
        if (live) files.clear() else over = true
        lock.notifyAll()
    }

    /** Paused, or about to go back: keep the connection flowing into storage. False when it can't. */
    fun hold(): Boolean {
        synchronized(lock) {
            if (!canKeep) return false
            if (allowed <= 0) allowed = budget(files.size)
            if (allowed <= 0) { keeping = false; say("Storage is low: live TV isn't being saved"); return false }
            handBack = false
            if (pumping) return true
            pumping = true
            pieceSince = 0L
            val old = pump
            pump = Thread({
                old?.join()
                runPump()
            }, "live-tv-tape").apply { isDaemon = true; start() }
            return true
        }
    }

    /** This channel's bytes can't be found again (radio with song titles mixed in): never saved. */
    fun never() { keeping = false }

    /** Going back to the live moment: once the player gets there it takes the connection back. */
    fun release() { synchronized(lock) { handBack = true } }

    private fun runPump() {
        val b = ByteArray(64 * 1024)
        while (true) {
            wireLock.lock()
            try {
                if (closed || over || !pumping) break
                val n = try { wire?.read(b, 0, b.size) ?: -1 } catch (e: IOException) { -1 }
                if (closed) break
                if (n == 0) continue
                if (n > 0) synchronized(lock) { take(b, 0, n, keep = true, live = false); lock.notifyAll() }
                else if (!reconnect(b)) { finish(); break }
            } finally { wireLock.unlock() }
        }
        if (over) closeWire()
    }

    /**
     * The provider hung up while paused: open the channel again (the old connection is closed first, so it never counts
     * as two) and carry on where it stopped. Bytes already kept are skipped. A channel whose clock starts over can't be
     * joined on: what was kept is played, then it goes back to live.
     */
    private fun reconnect(b: ByteArray): Boolean {
        wire?.close(); wire = null
        val until = System.nanoTime() + 120_000_000_000
        while (System.nanoTime() < until && !closed && pumping) {
            try { Thread.sleep(3000) } catch (e: InterruptedException) { return false }
            if (closed || !pumping) return false
            say("Paused stream dropped: opening it again")
            val w = newWire()
            try {
                w.open()
                wire = w
                val join = Join(index)
                while (!closed) {
                    val n = w.read(b, 0, b.size)
                    if (n <= 0) throw IOException("Ended")
                    val from = join.feed(b, n)
                    if (from == Join.WRONG) { say("The channel started over: back to live after what was saved"); return false }
                    if (from >= 0) {
                        synchronized(lock) {
                            join.head()?.let { take(it, 0, it.size, keep = true, live = false) }
                            if (from < n) take(b, from, n - from, keep = true, live = false)
                            lock.notifyAll()
                        }
                        return true
                    }
                }
            } catch (e: IOException) { w.close(); wire = null }
        }
        return false
    }

    private fun closeWire() {
        wireLock.lock()
        try { wire?.close(); wire = null } finally { wireLock.unlock() }
    }

    /** Stops everything and deletes what was kept. Quick for the caller: the closing happens on another thread. */
    fun close() {
        synchronized(lock) {
            if (closed) return
            closed = true
            pumping = false
            lock.notifyAll()
        }
        pump?.interrupt()
        Thread({
            closeWire()
            synchronized(lock) { files.delete() }
        }, "live-tv-close").start()
    }

    /** Finds where a reopened connection carries on from the last one: the first picture later than the last one kept. */
    private class Join(private val index: TapeIndex) {
        private val last = index.endUs * 9 / 100
        private val packet = ByteArray(TapeIndex.PACKET)
        private var have = 0
        private var found = false

        /** Where in [b] to carry on (after [head]), -1 for not yet, or [WRONG]. */
        fun feed(b: ByteArray, n: Int): Int {
            var i = 0
            while (i < n) {
                if (have == 0 && b[i] != 0x47.toByte()) { i++; continue }
                val part = minOf(packet.size - have, n - i)
                System.arraycopy(b, i, packet, have, part)
                have += part
                i += part
                if (have < packet.size) break
                have = 0
                val ahead = TapeIndex.signed((index.ticksOf(packet) ?: continue) - last) / 90_000
                if (ahead < -90 || ahead > 180) return WRONG
                if (TapeIndex.signed(index.ticksOf(packet)!! - last) > 0) { found = true; return i }
            }
            return -1
        }

        /** The packet it was found in, which goes first. */
        fun head(): ByteArray? = if (found) packet else null

        companion object { const val WRONG = -2 }
    }
}
