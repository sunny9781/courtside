package ca.sunny9781.courtside

import android.content.Context
import android.content.Intent
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.FileProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/**
 * Keeps the app up to date from a hidden address on tipofftv.ca (3.146; the GitHub repo is private now): every build publishes
 * Courtside.apk and android.json there. When a newer build exists it downloads in the background, then Android asks you to
 * confirm the install (one click).
 */
object Updater {
    /** The feed sits at a secret, unlisted address (nothing links to it). To rotate it: change this, the SITE_PATH in
     *  .github/workflows/android.yml and the folder name in the tipofftv repo's public/ together. */
    private const val FEED = "https://tipofftv.ca/33c4744bd3deba94/android.json"

    /** The version that's downloaded and ready to install, if any. */
    var readyVersion by mutableStateOf<String?>(null)
        private set
    var checking by mutableStateOf(false)
        private set
    var message by mutableStateOf<String?>(null)
    /**
     * The result of a check you asked for ("You're up to date."): shown on the button you pressed (2.32), not as a
     * notice in the middle of the screen. Clears itself after a few seconds.
     */
    var status by mutableStateOf<String?>(null)
        private set
    private var statusJob: kotlinx.coroutines.Job? = null
    private fun showStatus(text: String) {
        statusJob?.cancel()
        status = text
        statusJob = appScope.launch { delay(4000); status = null }
    }
    /** The new version being downloaded right now, and how far it's got (0..1, null if the size isn't known). */
    var downloading by mutableStateOf<String?>(null)
        private set
    var downloadProgress by mutableStateOf<Float?>(null)
        private set
    /**
     * A newer version that's out but not downloaded yet (2.20, TVs: the check only looks; "Download update" fetches
     * it, then the button says "Install update vX"). Phones still download it by itself.
     */
    var availableVersion by mutableStateOf<String?>(null)
        private set
    private var readyFile: File? = null
    private var readyBuild = 0
    /** When the ready download finished (elapsedRealtime), so Install right after Download doesn't check again. */
    private var readyAt = 0L

    /** Runs Install update outside any screen, so the rail closing (or a recomposition) can't cancel it half way. */
    private val appScope = kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.SupervisorJob() + Dispatchers.Main)

    /** Whether the app is in front (MainActivity onResume/onPause): tells if the installer screen really opened. */
    @Volatile var inFront = false

    /** One check at a time; a press while the app is already checking (or downloading) waits for it, then carries on. */
    private val lock = kotlinx.coroutines.sync.Mutex()

    suspend fun check(context: Context, userInitiated: Boolean = false, download: Boolean = true) = withContext(Dispatchers.IO) {
        lock.lock()
        checking = true
        try {
            val text = get("$FEED?t=${System.currentTimeMillis() / 1000}")
            val json = JSONObject(text)
            val build = json.optInt("build")
            val version = json.optString("version")
            val url = json.optString("url")
            if (build <= maxOf(BuildConfig.VERSION_CODE, readyBuild) || url.isEmpty()) {
                if (userInitiated && readyVersion == null) showStatus("You're up to date")
                return@withContext
            }
            if (!download) {
                availableVersion = version
                if (userInitiated) status = null
                return@withContext
            }
            val dir = File(context.cacheDir, "updates").apply { mkdirs() }
            val file = File(dir, "Courtside.apk")
            downloading = version
            downloadProgress = null
            try { download(url, file) } finally { downloading = null; downloadProgress = null }
            readyFile = file
            readyBuild = build
            readyAt = android.os.SystemClock.elapsedRealtime()
            readyVersion = version
            availableVersion = null
            message = null
        } catch (e: Exception) {
            if (userInitiated) showStatus("Couldn't check")
        } finally {
            checking = false
            lock.unlock()
        }
    }

    /** Waiting for "Install unknown apps" to be switched on: the install carries on by itself once you're back. */
    private var waitingForPermission = false

    /** Opens Android's installer for the downloaded update. */
    /**
     * "Install update": checks once more first, so if an even newer version came out since the last download, that
     * one is fetched and installed instead (no installing 1.42 only to be offered 1.43 straight after).
     */
    suspend fun installLatest(context: Context) {
        // 2.32: straight after Download update (within 10 min) there's nothing newer to look for, so the installer
        // opens at once instead of after another trip to GitHub.
        val fresh = readyFile != null && android.os.SystemClock.elapsedRealtime() - readyAt < 10 * 60_000L
        if (!fresh) {
            installing = true
            try {
                check(context)
            } finally {
                installing = false
            }
        }
        withContext(Dispatchers.Main) { install(context) }
    }

    /** The Install update button: one press, always carried through (see appScope). */
    fun installNow(context: Context) {
        if (installing || opening) return
        val app = context
        opening = true
        appScope.launch {
            try {
                installLatest(app)
                // 3.141: until Android's installer comes up (this app leaves the front), it fails, or 20 s pass.
                val said = message
                withTimeoutOrNull(20_000) { while (inFront && message === said) delay(200) }
            } finally { opening = false }
        }
    }

    /** 3.141: "Install update" was pressed and Android's installer hasn't come up yet: the buttons show a spinner. */
    var opening by mutableStateOf(false)
        private set

    /** "Install update" was pressed and the latest version is being fetched. */
    var installing by mutableStateOf(false)
        private set

    /**
     * Installs the downloaded update with Android's installer screen. Courtside itself needs "Install unknown apps"
     * for this; if it's off (common on Google TV, and why updates failed on a Sony), the switch for it opens first.
     */
    fun install(context: Context) {
        val file = readyFile ?: return
        val pm = context.packageManager
        // Installing needs room for the new version beside the old one (about three times the download).
        val free = minOf(context.filesDir.usableSpace, context.cacheDir.usableSpace)
        val needed = file.length() * 3
        if (free < needed) {
            message = "Not enough space on this TV to update (needs about ${needed / 1_000_000 + 1} MB free, " +
                "has ${free / 1_000_000} MB). Free some up in Settings › System › Storage, then try again."
            return
        }
        // Remembered (with the download), so if Android's installer says "App not installed", or this app was closed
        // to make room while it installed, the app can try again or explain when you're back.
        context.getSharedPreferences("courtside", Context.MODE_PRIVATE).edit()
            .putInt("installAttempt", readyBuild).putLong("installAttemptAt", System.currentTimeMillis())
            .putString("installAttemptVersion", readyVersion).apply()
        if (android.os.Build.VERSION.SDK_INT >= 26 && !pm.canRequestPackageInstalls()) {
            waitingForPermission = true
            message = "Turn on Courtside here so it can install its own updates; the update carries on when you come back."
            runCatching {
                context.startActivity(Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    android.net.Uri.parse("package:${context.packageName}")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }.onFailure { message = "Allow Courtside to install apps: Settings › Apps › Security & restrictions › Unknown sources." }
            return
        }
        // Less powerful TVs (Chromecast) can close this app to make room for the installer while it's still reading the
        // update from it, and the install then fails. Free what we can first: the stream and the image cache.
        runCatching { Playback.stop() }
        runCatching { coil.Coil.imageLoader(context).memoryCache?.clear() }
        System.gc()
        // Android's installer screen: asks to confirm, then says "App installed" with Done / Open.
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.updates", file)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        runCatching { context.startActivity(intent) }.onFailure { message = "Couldn't open Android's installer. Try Install update again." }
        // 2.32: on some TVs the first press didn't bring the installer up (it took a second press). If the app is
        // still in front shortly after, open it once more by itself.
        appScope.launch {
            delay(3000)
            if (inFront && readyFile == file) runCatching { context.startActivity(intent) }
        }
    }

    /**
     * Back in the app after the installer screen: if the update we tried didn't take (Android only says "App not
     * installed"), say what usually causes it. Also tidies away a downloaded update that's already installed.
     */
    fun afterInstall(context: Context) {
        // Back from switching on "Install unknown apps": install straight away, no second press.
        if (waitingForPermission && readyFile != null && (android.os.Build.VERSION.SDK_INT < 26 ||
                context.packageManager.canRequestPackageInstalls())) {
            waitingForPermission = false
            message = null
            install(context)
            return
        }
        // 3.150: a downloaded update that is already installed (or older) is just wasted space: delete it.
        if (readyFile == null && downloading == null) runCatching {
            val old = File(File(context.cacheDir, "updates"), "Courtside.apk")
            if (old.exists()) {
                val code = context.packageManager.getPackageArchiveInfo(old.path, 0)?.let {
                    if (android.os.Build.VERSION.SDK_INT >= 28) it.longVersionCode else it.versionCode.toLong()
                }
                if (code == null || code <= BuildConfig.VERSION_CODE) old.delete()
            }
        }
        val prefs = context.getSharedPreferences("courtside", Context.MODE_PRIVATE)
        val attempt = prefs.getInt("installAttempt", 0)
        val at = prefs.getLong("installAttemptAt", 0)
        if (attempt == 0) return
        val since = System.currentTimeMillis() - at
        // Some installers pass back through the app on their way to the confirm screen: not a result yet.
        if (since < 3_000) return
        if (attempt > BuildConfig.VERSION_CODE) {
            // The app may have been closed while installing: pick the download back up.
            val file = File(File(context.cacheDir, "updates"), "Courtside.apk")
            if (readyFile == null && file.exists()) {
                readyFile = file
                readyBuild = attempt
                readyVersion = prefs.getString("installAttemptVersion", null)
            }
            val retried = prefs.getInt("installRetried", 0) == attempt
            prefs.edit().remove("installAttempt").remove("installAttemptAt").apply()
            if (since < 30 * 60_000L) {
                if (!retried && readyFile != null) {
                    // The first try often fails on less powerful TVs while the second works: try again by itself.
                    prefs.edit().putInt("installRetried", attempt).apply()
                    message = null
                    install(context)
                } else {
                    message = "The update didn't finish installing. Try Install update again. If it keeps failing, " +
                        "it's usually storage: free up some space in Settings › System › Storage, or reinstall with " +
                        "Downloader (the install link Sunny sent you); your login and settings stay."
                }
            }
        } else {
            File(context.cacheDir, "updates").deleteRecursively()
            prefs.edit().remove("installAttempt").remove("installAttemptAt").remove("installRetried").apply()
        }
    }

    private fun get(url: String): String {
        val conn = (URL(url).openConnection() as HttpURLConnection).apply { connectTimeout = 15_000; readTimeout = 20_000 }
        try { return conn.inputStream.bufferedReader().use { it.readText() } } finally { conn.disconnect() }
    }

    private fun download(url: String, to: File) {
        val conn = (URL(url).openConnection() as HttpURLConnection).apply { connectTimeout = 15_000; readTimeout = 120_000 }
        try {
            val tmp = File(to.parentFile, "download.tmp")
            val total = conn.contentLengthLong
            conn.inputStream.use { input ->
                tmp.outputStream().use { out ->
                    val buf = ByteArray(64 * 1024)
                    var read = 0L
                    var shown = -1
                    while (true) {
                        val n = input.read(buf)
                        if (n < 0) break
                        out.write(buf, 0, n)
                        read += n
                        if (total > 0) {
                            val pct = (read * 100 / total).toInt()
                            if (pct != shown) { shown = pct; downloadProgress = read.toFloat() / total }
                        }
                    }
                }
            }
            // A cut-off download would fail to install ("App not installed"), so it's checked first.
            val expected = conn.contentLengthLong
            if (expected > 0 && tmp.length() != expected) { tmp.delete(); error("The download was incomplete.") }
            to.delete()
            tmp.renameTo(to)
        } finally {
            conn.disconnect()
        }
    }
}
