package ca.sunny9781.courtside

import android.os.Build
import android.os.Bundle
import android.view.Display
import androidx.activity.ComponentActivity
import androidx.activity.enableEdgeToEdge
import androidx.activity.compose.setContent
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch
import androidx.activity.viewModels
import androidx.compose.runtime.LaunchedEffect
import kotlin.math.abs
import kotlinx.coroutines.flow.first
import kotlin.math.roundToInt

class MainActivity : ComponentActivity() {
    private val model: AppModel by viewModels()

    /**
     * Debug builds only, for the store screenshots (.github/workflows/screenshots.yml):
     * `am start ... --es shot home|epg|epg-sports|game|settings` signs in with the demo login and opens that screen.
     */
    private fun shot(intent: android.content.Intent?) {
        if (!BuildConfig.DEBUG) return
        val screen = intent?.getStringExtra("shot") ?: return
        // The TV focus check (android/tv-focus-test.sh) wants a long channel list: 30 sports channels in the demo.
        if (intent.getBooleanExtra("many", false)) {
            getSharedPreferences("courtside", MODE_PRIVATE).edit().putBoolean("demoMany", true).commit()
            Demo.many = true
        }
        // `--ez busy true` (or false): a day with too many basketball games for one screen (3.165).
        if (intent.hasExtra("busy")) {
            Demo.busy = intent.getBooleanExtra("busy", false)
            getSharedPreferences("courtside", MODE_PRIVATE).edit().putBoolean("demoBusy", Demo.busy).commit()
        }
        // `--ez free true`: the demo login shows the Premium locks. `--es section HIDDEN`: that Settings tab.
        // `--es missing "…"`: what the Premium panel says when Play didn't send a plan.
        intent.getStringExtra("missing")?.let { Billing.missing = it }
        // (`--ez locked true` is the same, for the live TV check, where `free` is the storage.)
        Premium.debugFree = intent.getBooleanExtra("free", false) || intent.getBooleanExtra("locked", false)
        // `--es lang fr`: the app in French (es: Spanish, en: back to English).
        intent.getStringExtra("lang")?.let { Tr.choose(it) }
        // `--ez owned true`: as if Premium was bought (the Premium panel then says how to manage it).
        if (intent.hasExtra("owned")) Premium.owned = intent.getBooleanExtra("owned", false)
        intent.getStringExtra("section")?.let { model.settingsSection = it }
        // `--ez pin true`: the parental PIN switched on (false: off).
        if (intent.hasExtra("pin")) model.settings.pinLock = intent.getBooleanExtra("pin", false)
        lifecycleScope.launch {
            if (!model.isDemo) model.signIn(Demo.creds)
            when (screen) {
                "epg" -> { model.openGameId = null; model.tab = Tab.EPG }
                // The guide opened on the demo's sports channels (category 1 in Demo.kt).
                "epg-sports" -> {
                    model.openGameId = null
                    model.settings.guideCategory = "1"
                    PhoneUi.epgPath = listOf("cat:1")
                    model.tab = Tab.EPG
                }
                "settings" -> { model.openGameId = null; model.tab = Tab.SETTINGS }
                // The live TV check (android/live-test.sh): its own streams (--es urls a,b,c) as channels, full screen.
                "play" -> {
                    val urls = intent.getStringExtra("urls")?.split(",") ?: return@launch
                    val list = urls.mapIndexed { i, u ->
                        Channel(101 + i, i + 1, "Test ${u.substringAfterLast('/')}", "1", "Test", "", null)
                    }
                    // How much storage to pretend is free (MB), and which way to keep live TV.
                    if (intent.hasExtra("free")) TimeShift.testFree = intent.getIntExtra("free", 0) * 1048576L
                    if (intent.hasExtra("keep")) TimeShift.choose(intent.getIntExtra("keep", TimeShift.PAUSE))
                    Demo.testUrls = list.indices.associate { list[it].id to urls[it] }
                    model.play(list.first(), null, list)
                }
                "game" -> { model.tab = Tab.HOME; model.openGameId = Demo.FEATURED }
                else -> { model.openGameId = null; model.tab = Tab.HOME }
            }
        }
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        shot(intent)
        if (intent.data != null) { leftWhilePlaying = false; model.remotePressed() }
        openLink(intent)
    }

    /** 3.139: a card on the TV home screen row (HomeChannel). Handled once: the link is cleared from the intent. */
    private fun openLink(intent: android.content.Intent?) {
        val uri = intent?.data ?: return
        if (uri.scheme != "courtside") return
        intent.data = null
        model.openLink(uri)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // 3.152: before the model is made (below), so someone who owns Premium never starts locked.
        Premium.loadSaved(this)
        Tr.init(this)
        if (BuildConfig.DEBUG) Demo.many = getSharedPreferences("courtside", MODE_PRIVATE).getBoolean("demoMany", false)
        if (BuildConfig.DEBUG) Demo.busy = getSharedPreferences("courtside", MODE_PRIVATE).getBoolean("demoBusy", false)
        shot(intent)
        Device.detect(this)
        // 3.125 (Sunny): closed on a Settings screen, reopened on that Settings screen (not Sports with the menu open).
        // 3.135: the same for Sports (with its sport) and Live TV. A fresh start (a new sports day, or the app was
        // updated) always opens Sports with the selector on Live.
        if (savedInstanceState == null && intent?.getStringExtra("shot") == null) {
            val st = model.settings
            // 3.137: only Sports starts fresh on a new sports day; Live TV, Movies, Shows and Settings reopen where they
            // were whatever the day, and an update never resets anything.
            val sameDay = st.lastDayAndVersion.substringBefore('|') == stamp().substringBefore('|')
            run {
                val saved = st.lastSettingsSection
                if (saved.isNotEmpty()) { model.settingsSection = saved; model.tab = Tab.SETTINGS }
                else when (st.lastTab) {
                    "EPG" -> {
                        model.tab = Tab.EPG
                        model.guidePath = st.lastGuidePath.split("|").filter { it.isNotEmpty() }
                        model.restoreChannelId = st.lastGuideChannel.toIntOrNull()
                        model.restoreEpg = true
                        model.coverUntilReady()
                    }
                    "HOME" -> if (sameDay) {
                        decodeSelection(st.lastSelection)?.let { model.homeSelection = it; model.pickedSport = true }
                        val game = st.lastGameId.takeIf { it.isNotEmpty() }
                        if (game != null) model.restoreLater(null, game)
                        else {
                            // 3.140: back on the games (or the sports list) you were on, side menu shut.
                            model.restoreHome = st.lastHomeFocus.ifEmpty { "side" }
                            model.coverUntilReady()
                        }
                    }
                    "MOVIES", "SHOWS" -> {
                        val t = Tab.valueOf(st.lastTab)
                        model.tab = t
                        model.restoreLater(t, null)
                    }
                }
            }
        }
        // 3.140: a fresh start on Sports (a new sports day, or nothing saved) also lands in the page, on the sports list
        // with Live selected, instead of the side menu popping open while the games load.
        if (savedInstanceState == null && intent?.getStringExtra("shot") == null && model.tab == Tab.HOME &&
            model.openGameId == null && model.pendingGameId == null && model.restoreHome == null && model.credentials != null) {
            model.restoreHome = "side"
            model.coverUntilReady()
        }
        // 3.63: keeps the guide fresh while the app is closed.
        GuideWorker.schedule(applicationContext)
        HomeChannel.schedule(applicationContext)   // 3.139: the Android TV home screen row, kept fresh while closed
        // 3.170: the first start since the app was closed opens the last channel (not from a home screen card).
        val linked = intent?.data != null
        if (savedInstanceState == null) openLink(intent)
        if (!model.askedLastChannel) {
            model.askedLastChannel = true
            if (!linked && intent?.getStringExtra("shot") == null) model.openLastChannel()
        }
        // 3.146: edge to edge on every device (Play's Android 15 warning); newer androidx.activity no longer calls the
        // deprecated status/navigation bar colour and cutout APIs on Android 15+.
        if (Device.tv) {
            requestedOrientation = android.content.pm.ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
            // 3.151: no enableEdgeToEdge() on TV (3.148-3.149 had it; the Chromecast flickered black going Home and back).
        } else {
            // Phones: drawn edge to edge (the app pads for the bars itself), light icons on the dark app, and free to
            // turn sideways (sideways on a game goes full screen, like the iPhone app).
            enableEdgeToEdge(
                statusBarStyle = androidx.activity.SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
                navigationBarStyle = androidx.activity.SystemBarStyle.dark(android.graphics.Color.TRANSPARENT))
        }
        // If the app closed because of an error, keep what happened (it's shown once on the next start and kept in
        // crash.txt), so slow-TV crashes can be tracked down. Nothing is sent anywhere.
        val crashFile = java.io.File(filesDir, "crash.txt")
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            runCatching {
                val free = Runtime.getRuntime().let { (it.maxMemory() - (it.totalMemory() - it.freeMemory())) / 1_000_000 }
                crashFile.writeText("${java.util.Date()} · v${BuildConfig.VERSION_NAME} · ${android.os.Build.MODEL} · " +
                    "${free} MB free\n${error.stackTraceToString().take(4000)}")
            }
            previous?.uncaughtException(thread, error)
        }
        // 2.47: closes the handler above can't see (Android ending the app for memory, "not responding", a crash in
        // the video decoder): Android 11+ keeps the reason, so record the newest one we haven't seen yet.
        if (!crashFile.exists() && Build.VERSION.SDK_INT >= 30) runCatching {
            val am = getSystemService(android.app.ActivityManager::class.java)
            val last = am.getHistoricalProcessExitReasons(packageName, 0, 1).firstOrNull()
            val prefs = getSharedPreferences("courtside", MODE_PRIVATE)
            val seen = prefs.getLong("lastExitSeen", 0L)
            if (last != null && last.timestamp > seen) {
                prefs.edit().putLong("lastExitSeen", last.timestamp).apply()
                // 2.51: Android routinely closes apps sitting in the background to free memory (Home, another app,
                // the TV asleep). That's not a crash, so it's only reported if the app was on screen at the time.
                val onScreen = last.importance <= android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_VISIBLE
                val why = when (last.reason) {
                    android.app.ApplicationExitInfo.REASON_LOW_MEMORY ->
                        if (onScreen) "Android closed it while on screen: the TV ran out of memory" else null
                    android.app.ApplicationExitInfo.REASON_ANR -> "Android closed it: not responding"
                    android.app.ApplicationExitInfo.REASON_CRASH_NATIVE -> "Crash in the video decoder or system code"
                    // 2.99: the Shield's memory killer reports its background closes as "signal 9" (SIGKILL), not as
                    // LOW_MEMORY. Same thing, same rule: only worth reporting if it happened on screen.
                    android.app.ApplicationExitInfo.REASON_SIGNALED ->
                        if (onScreen || last.status != 9) "Android stopped it (signal ${last.status})" else null
                    // 3.0: some TVs and phones close idle background apps this way instead (same thing, not a crash).
                    android.app.ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE ->
                        if (onScreen) "Android closed it: too much CPU or memory" else null
                    android.app.ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "It failed to start"
                    else -> null // Closed normally (Back, Home, swiped away, updated): nothing to report.
                }
                if (why != null && seen != 0L) {
                    val trace = if (last.reason == android.app.ApplicationExitInfo.REASON_ANR)
                        runCatching { last.traceInputStream?.bufferedReader()?.readText()?.take(3000) }.getOrNull() ?: "" else ""
                    crashFile.writeText("${java.util.Date(last.timestamp)} · v${BuildConfig.VERSION_NAME} · ${Build.MODEL} · " +
                        "used ${last.pss / 1000} MB (rss ${last.rss / 1000} MB) · ${if (onScreen) "on screen" else "in the background"}\n$why. ${last.description ?: ""}\n$trace")
                }
            }
        }
        // 2.99: a background "signal 9" kept from 2.98 or earlier wasn't a crash either: take it out of Settings.
        java.io.File(filesDir, "crash-last.txt").let { last ->
            runCatching { if (last.exists() && last.readLines().let { it.getOrNull(0)?.endsWith("in the background") == true &&
                    it.getOrNull(1)?.startsWith("Android stopped it (signal 9)") == true }) last.delete() }
        }
        if (crashFile.exists()) runCatching {
            val text = crashFile.readText()
            val first = text.lines().getOrNull(1)?.take(110) ?: ""
            model.notice = "${BuildConfig.APP_NAME} closed unexpectedly last time: $first"
            crashFile.renameTo(java.io.File(filesDir, "crash-last.txt"))
        }
        // Logos: a small memory cache and no fade-in animation (cheap on low-power TVs).
        coil.Coil.setImageLoader(coil.ImageLoader.Builder(this)
            .memoryCache { coil.memory.MemoryCache.Builder(this).maxSizePercent(0.08).build() }
            .crossfade(false)
            // Logos in 16-bit colour: half the memory, so less clearing up (pauses) on 2 GB TVs.
            .allowRgb565(true)
            .respectCacheHeaders(false)
            // 3.150: logos on disk are capped at 30 MB (Coil's own limit is up to 250 MB), oldest used go first.
            .diskCache { coil.disk.DiskCache.Builder().directory(cacheDir.resolve("image_cache")).maximumMaxSizeBytes(30L * 1024 * 1024).build() }
            .build())
        if (!Device.tv) {
            // Chromecast (phone app only).
            Cast.setUp(this)
            Cast.onChange = { model.castChanged() }
            Cast.onMessage = { model.notice = it }
        }
        setContent {
            CourtsideApp(model)
            val ask2 = model.askNotifications
            LaunchedEffect(ask2) {
                if (ask2 > 0 && Build.VERSION.SDK_INT >= 33) requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), 1)
            }
            // 3.139: a brand new home screen row: the TV asks, once, whether to show it.
            val ask = HomeChannel.pendingAsk
            LaunchedEffect(ask) {
                if (ask != null) {
                    HomeChannel.pendingAsk = null
                    runCatching { androidx.tvprovider.media.tv.TvContractCompat.requestChannelBrowsable(this@MainActivity, ask) }
                }
            }
            // 3.110: the Premium panel (never opens while Premium.LOCKS_ON is false).
            PremiumPanel()
            PinQuestion(model)
            CatchupDialog(model)
            // In full screen, switch the TV to a refresh rate that matches the stream (Settings › Player).
            val full = model.nowPlaying != null
            // While a stream is opening or playing (full screen or the player in the corner), keep the TV awake: without
            // this the screensaver comes on mid-game (Chromecast's is quick) and leaving the app stops the stream.
            val awake = (full || model.pinned != null) && Playback.status in
                setOf(Playback.Status.OPENING, Playback.Status.BUFFERING, Playback.Status.PLAYING)
            LaunchedEffect(awake) {
                if (awake) window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                else window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
            // Phones: leaving the app while something plays carries on in a small floating window (picture in picture).
            // Not from multiview (3.40): leaving the app ends it, like the iPhone.
            // Films and episodes too (3.40).
            val film = model.vod.playing != null
            // 3.159: multiview goes to live and saves nothing.
            LaunchedEffect(model.multiview) { Playback.quiet(model.multiview) }
            LaunchedEffect(awake, film, Cast.connected, model.multiview) {
                if (!Device.tv) updatePip((awake || film) && !Cast.connected && !model.multiview)
            }
            // Refresh-rate matching is for TVs only.
            val match = model.settings.matchFrameRate && Device.tv
            // The TV's refresh rate changes only as a channel starts (switching it goes black for a moment), never a
            // few seconds into playback: a channel's frame rate from last time, or the stream's own if it says so
            // straight away. A rate counted while it plays (that takes about 4 seconds) is kept for next time.
            val channelId = model.nowPlaying?.channel?.id
            val target = androidx.compose.runtime.remember { androidx.compose.runtime.mutableFloatStateOf(0f) }
            LaunchedEffect(full, channelId, match) {
                if (!match) { target.floatValue = 0f; return@LaunchedEffect }
                // 2.61: leaving full screen keeps the TV where it is (switching back made it flicker every time).
                if (!full || channelId == null) return@LaunchedEffect
                val known = model.measuredFrameRate[channelId]?.takeIf { it > 0f }
                if (known != null) target.floatValue = known
                else kotlinx.coroutines.withTimeoutOrNull(1500) {
                    androidx.compose.runtime.snapshotFlow { Playback.frameRate }.first { it > 0f }
                }?.let { target.floatValue = it }
                // 2.88: the TV left at a refresh rate that doesn't fit what's playing (the last channel's or movie's,
                // when this one didn't say its rate at the start) drops frames and plays choppy. Once frames are being
                // dropped and the rate has been counted, switch to one that fits (matchRefreshRate does nothing when
                // the screen already fits). One blink, once: the target then stays put for this channel.
                androidx.compose.runtime.snapshotFlow { Playback.frameRate to (Playback.droppedRecent >= 10) }
                    .first { (fps, dropping) -> fps > 0f && dropping && fps != target.floatValue }
                    .let { (fps, _) -> target.floatValue = fps }
            }
            LaunchedEffect(target.floatValue) { matchRefreshRate(target.floatValue) }
        }
    }

    /**
     * Holding Back while watching full screen switches to the alternate browse mode (transparent player by default,
     * or corner player if transparent is the default, 3.74). While browsing, holding Back returns to full screen.
     */
    override fun onKeyLongPress(keyCode: Int, event: android.view.KeyEvent): Boolean {
        if (keyCode == android.view.KeyEvent.KEYCODE_BACK && !model.multiview) {
            if (model.nowPlaying != null) {
                model.closePlayer(transparent = !model.settings.backdropBrowse)
                return true
            }
            val item = model.pinned
            if (item != null) {
                model.play(item.channel, item.gameTitle, item.lineup, from = "strip")
                return true
            }
        }
        return super.onKeyLongPress(keyCode, event)
    }

    private var pipReady = false

    private fun pipParams(auto: Boolean): android.app.PictureInPictureParams? {
        if (Build.VERSION.SDK_INT < 26) return null
        val b = android.app.PictureInPictureParams.Builder().setAspectRatio(android.util.Rational(16, 9))
        if (Build.VERSION.SDK_INT >= 31) b.setAutoEnterEnabled(auto).setSeamlessResizeEnabled(false)
        return b.build()
    }

    /** Android 12 and up: swiping home while something plays goes into picture in picture by itself. */
    private fun updatePip(playing: Boolean) {
        pipReady = playing
        if (Build.VERSION.SDK_INT >= 31) runCatching { pipParams(playing)?.let { setPictureInPictureParams(it) } }
    }

    /** The full-screen player's picture-in-picture button, and leaving the app on Android 8 to 11. */
    fun enterPip(): Boolean {
        if (Device.tv || Build.VERSION.SDK_INT < 26) return false
        if (!packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_PICTURE_IN_PICTURE)) return false
        return runCatching { enterPictureInPictureMode(pipParams(pipReady)!!) }.getOrDefault(false)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (!Device.tv && pipReady && Build.VERSION.SDK_INT in 26..30) enterPip()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: android.content.res.Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        PhoneUi.inPip = isInPictureInPictureMode
    }

    override fun onResume() {
        super.onResume()
        Updater.inFront = true
        Updater.afterInstall(this)
        Cast.discover(true)
        // 3.110: Premium prices and what's owned, from Google Play (TipoffTV, only while the locks are on).
        Billing.start(this)
    }

    override fun onPause() {
        super.onPause()
        Updater.inFront = false
        Cast.discover(false)
    }

    /** While casting, the phone's volume buttons change the TV's volume. */
    override fun dispatchKeyEvent(event: android.view.KeyEvent): Boolean {
        if (!Device.tv && Cast.connected &&
            (event.keyCode == android.view.KeyEvent.KEYCODE_VOLUME_UP || event.keyCode == android.view.KeyEvent.KEYCODE_VOLUME_DOWN)) {
            if (event.action == android.view.KeyEvent.ACTION_DOWN) Cast.volumeStep(event.keyCode == android.view.KeyEvent.KEYCODE_VOLUME_UP)
            return true
        }
        if (Device.tv && event.action == android.view.KeyEvent.ACTION_DOWN) {
            RemoteKeys.saw(this, event.keyCode)
            model.remotePressed()
        }
        if (BuildConfig.DEBUG && event.action == android.view.KeyEvent.ACTION_DOWN) Dbg.log("key ${event.keyCode}")
        // 2.87: a remote press that moves focus to a spot that has just left the screen made Compose throw
        // "FocusRequester is not initialized" and close the app (Chromecast). That press is now ignored instead.
        return try {
            super.dispatchKeyEvent(event)
        } catch (e: IllegalStateException) {
            if (e.message?.contains("FocusRequester is not initialized") != true) throw e
            true
        }
    }

    /** The sports day (it turns over at 5 AM Eastern) and app version: a different one next time = a fresh start. */
    private fun stamp(): String =
        // 3.149: java.util only: java.time doesn't exist on Fire OS 6 (Android 7.1), and using it crashed the app at launch.
        "${java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).apply { timeZone = java.util.TimeZone.getTimeZone("America/Toronto") }
            .format(java.util.Date(System.currentTimeMillis() - 5 * 3_600_000L))}|${BuildConfig.VERSION_NAME}"

    private fun encodeSelection(s: HomeSelection): String = when (s) {
        is HomeSelection.LiveNow -> "live"
        is HomeSelection.OfSport -> "sport:${s.sport.name}"
        is HomeSelection.OfLeague -> "league:${s.leagueId}"
        is HomeSelection.AllLeagues -> "all:${s.sport.name}"
        is HomeSelection.Finished -> "fin:${s.sport.name}"
    }

    private fun decodeSelection(v: String): HomeSelection? = runCatching {
        when {
            v.startsWith("sport:") -> HomeSelection.OfSport(Sport.valueOf(v.removePrefix("sport:")))
            v.startsWith("league:") -> v.removePrefix("league:").takeIf { id -> League.all.any { it.id == id } }?.let { HomeSelection.OfLeague(it) }
            v.startsWith("all:") -> HomeSelection.AllLeagues(Sport.valueOf(v.removePrefix("all:")))
            v.startsWith("fin:") -> HomeSelection.Finished(Sport.valueOf(v.removePrefix("fin:")))
            else -> null
        }
    }.getOrNull()

    override fun onStart() {
        super.onStart()
        GuideRefresh.appInFront = true
        model.cameBack()
        // Home while watching, then back: the same channel again.
        if (leftWhilePlaying) {
            leftWhilePlaying = false
            if (intent?.data == null) model.openLastChannel()
        }
    }

    private var leftWhilePlaying = false

    override fun onStop() {
        super.onStop()
        if (!isChangingConfigurations) {
            leftWhilePlaying = model.nowPlaying != null || model.pinned != null
            // Left on purpose while it was still opening: that isn't the app closing on it.
            LastChannel.setOpening(this, false)
        }
        if (!isChangingConfigurations) model.lock.close()   // 3.157: the parental PIN is asked for again next time
        model.settings.lastSettingsSection = if (model.tab == Tab.SETTINGS) model.settingsSection else ""
        model.settings.lastTab = model.tab.name
        model.settings.lastSelection = encodeSelection(model.homeSelection)
        model.settings.lastDayAndVersion = stamp()
        model.settings.lastGameId = if (model.tab == Tab.HOME) model.openGameId ?: "" else ""
        model.settings.lastHomeFocus = model.homeFocus ?: ""
        model.settings.lastGuidePath = model.guidePath.joinToString("|")
        model.settings.lastGuideChannel = model.epgFocusedChannel?.toString() ?: ""
        model.onScreen = false
        GuideRefresh.appInFront = false
        // A film pauses where it is (3.1), and carries on from there when you come back.
        VodNow.pauseAndSave?.invoke()
        // Multiview's second tile stops too (2.30).
        model.stopMultiview()
        // Casting: the TV carries on playing (the phone isn't using a connection).
        if (Cast.connected) { Playback.stop(); return }
        // Leaving the app (Home button) stops the stream, so it doesn't keep using a connection.
        Playback.stop()
        model.pinned = null
        if (model.nowPlaying != null) model.closePlayer()
        model.pinned = null
    }

    /**
     * 2.99: Android asks apps to give memory back once they're out of sight, and closes the biggest ones first when it
     * runs short. Leaving the app already stops the streams (onStop); this lets go of what can be rebuilt quickly:
     * the logos held in memory (they come back from the disk cache) and guide programmes that ended hours ago.
     */
    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        @Suppress("DEPRECATION")
        if (level < android.content.ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN || model.onScreen) return
        runCatching { coil.Coil.imageLoader(this).memoryCache?.clear() }
        model.trimGuide()
    }

    /** Picks the display mode at the current resolution whose refresh rate fits the frame rate (0 = back to default). */
    private fun matchRefreshRate(fps: Float) {
        val display: Display = (if (Build.VERSION.SDK_INT >= 30) display else null)
            ?: @Suppress("DEPRECATION") windowManager.defaultDisplay
        val params = window.attributes
        if (fps <= 0f) {
            if (params.preferredDisplayModeId != 0) {
                params.preferredDisplayModeId = 0
                window.attributes = params
            }
            return
        }
        val current = display.mode
        // 2.61: 59.94 and 60 (29.97 and 30, 23.976 and 24) count as the same: the TV stays put rather than going black
        // for a difference of one frame every 17 seconds (flipping between a US channel and an IPTV re-encode).
        run {
            val ratio = current.refreshRate / fps
            if (ratio.roundToInt() >= 1 && abs(ratio - ratio.roundToInt()) < 0.002f * ratio.roundToInt()) return
        }
        val candidates = display.supportedModes.filter {
            it.physicalWidth == current.physicalWidth && it.physicalHeight == current.physicalHeight
        }
        // A refresh rate that's a whole multiple of the frame rate shows every frame evenly (60 for 30, 50 for 25).
        val best = candidates.minByOrNull { mode ->
            val ratio = mode.refreshRate / fps
            val off = abs(ratio - ratio.roundToInt())
            off * 100 + (if (ratio.roundToInt() < 1) 1000f else 0f) + abs(mode.refreshRate - 60f) / 1000f
        } ?: return
        val ratio = best.refreshRate / fps
        if (abs(ratio - ratio.roundToInt()) > 0.02f) return
        if (params.preferredDisplayModeId != best.modeId) {
            params.preferredDisplayModeId = best.modeId
            window.attributes = params
        }
    }
}
