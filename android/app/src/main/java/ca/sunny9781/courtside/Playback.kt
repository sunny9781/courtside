package ca.sunny9781.courtside

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.Renderer
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.exoplayer.video.MediaCodecVideoRenderer
import androidx.media3.exoplayer.video.VideoRendererEventListener
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.hls.DefaultHlsExtractorFactory
import androidx.media3.exoplayer.hls.HlsMediaSource
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.ts.DefaultTsPayloadReaderFactory

/**
 * The one player in the app (Media3). The player at the top and full screen both show it; only one view is
 * attached at a time. Plays the provider's MPEG-TS stream, and falls back to HLS if that fails.
 */
@OptIn(UnstableApi::class)
object Playback {
    enum class Status { IDLE, OPENING, BUFFERING, PLAYING, PAUSED, FAILED, ENDED }

    lateinit var player: ExoPlayer
        private set

    var status by mutableStateOf(Status.IDLE)
        private set
    /** "1080p", "4K"… (empty until the first picture). */
    var resolution by mutableStateOf("")
    /** The sound, like TiviMate shows it: "Stereo", "5.1 Dolby", "5.1 Atmos". */
    var audio by mutableStateOf("")
        private set
    var frameRate by mutableStateOf(0f)
        private set
    /** Diagnostics for the information panel (2.75): the video decoder in use and frames dropped lately. */
    var decoder by mutableStateOf("")
        private set
    /** The sound decoder in use, or "sent to the TV" when Dolby goes out over HDMI as is (2.76). */
    var audioDecoder by mutableStateOf("")
        private set
    var droppedRecent by mutableStateOf(0)
        private set
    /** 3.113: frames dropped in the last 60 seconds (the game screen's Stats for nerds). */
    var droppedMinute by mutableStateOf(0)
        private set
    var bufferedMs by mutableStateOf(0L)
        private set
    private val drops = ArrayDeque<Pair<Long, Int>>()
    private val underruns = ArrayDeque<Long>()
    /**
     * 3.52 (Sunny: clues for why one 1080p 60 fps channel flickers and another doesn't): the video as the stream
     * describes it, for the stats panel: "HEVC Main 10 · 1920×1080 · stream says 59.94 fps".
     */
    var videoInfo by mutableStateOf("")
        private set
    /** 3.52: pictures decoded per second over the last 4 seconds, to two decimals (59.94 vs 60.00). 0 until known. */
    var decodedFps by mutableStateOf(0f)
        private set
    private val decodedSamples = ArrayDeque<Pair<Long, Int>>()
    var underrunsRecent by mutableStateOf(0)
        private set
    /** "HDR10", "HLG" or "Dolby Vision" when the stream is HDR (empty otherwise). */
    var hdr by mutableStateOf("")
        private set

    /** Called when a stream keeps freezing even after restarting it, so the app can move to the next stream. */
    var onRepeatedFreezing: (() -> Unit)? = null
    /** 3.69: one-time plain-English notice from the player (e.g. when the box's decoder can't keep up with 4K H.264). */
    var onNotice: ((String) -> Unit)? = null

    var currentUrl: String? = null
        private set
    /** Goes up every time a stream (or its other format) is opened. */
    var attempt by mutableStateOf(0)
        private set
    private var firstFrame = false
    /** The stream has shown its first picture (since it was last opened). */
    val hasPicture: Boolean get() = firstFrame
    /**
     * Low-power players (the Chromecast with Google TV has 2 GB): full screen always uses the fast video surface,
     * since drawing 4K the other way is too much for them.
     */
    var lowPower = false
        private set
    var bufferMs = 2000
        private set
    private var openedAt = 0L
    private lateinit var http: DefaultHttpDataSource.Factory
    private lateinit var countedHttp: DefaultHttpDataSource.Factory

    private fun httpFactory() = DefaultHttpDataSource.Factory()
        .setUserAgent("VLC/3.0.21 LibVLC/3.0.21")
        .setAllowCrossProtocolRedirects(true)
        .setConnectTimeoutMs(10_000)
        .setReadTimeoutMs(15_000)

    /**
     * IPTV streams often start between keyframes and don't mark them: without these flags the picture can stay black
     * while the player waits for one that never comes.
     */
    private fun tsFlags(detect: Boolean) = DefaultTsPayloadReaderFactory.FLAG_ALLOW_NON_IDR_KEYFRAMES or
        (if (detect) DefaultTsPayloadReaderFactory.FLAG_DETECT_ACCESS_UNITS else 0)
    /**
     * 2.78: the player finding where each picture starts by itself (FLAG_DETECT_ACCESS_UNITS) is off at first. With it
     * on, a 59.94 NBA feed dropped ~3000 frames in 10 s on a Chromecast with Google TV (more than it has) and played
     * choppy; off, it's smooth. A stream that shows no picture within 5 s without it is opened again with it.
     */
    private var detectFrames = false
    /**
     * 2.86: this channel has shown a picture without finding frames (smooth mode works for it), so a slow reopen
     * (a dropped connection, going full screen) never switches it to finding frames. Reset for every new channel.
     */
    private var smoothWorked = false
    /**
     * 2.86: automatic reopens for choppy playback (many dropped frames) on this channel, and when the last one was.
     * At most [MAX_CHOPPY_FIXES] per channel, so it can never loop.
     */
    private var choppyFixes = 0
    private var choppyFixAt = 0L
    private var choppySince = 0L
    private var decodeWarnSince = 0L
    private var decodeWarned = false
    private var firstFrameAt = 0L
    private var fallbackUrl: String? = null
    private val freeze = FreezeWatch()
    private var eventLog = false
    var bare = false
    private var loggedAt = 0L   // debug builds: android/live-test.sh reads these lines
    private var liveProgress = -1L
    private var liveProgressAt = 0L
    private val handler = Handler(Looper.getMainLooper())

    fun init(context: Context) {
        if (::player.isInitialized) return
        StreamStats.load(context)
        LiveTracks.init(context)
        bufferMs = Prefs.bufferMs(context)
        val load = DefaultLoadControl.Builder()
            .setBufferDurationsMs(maxOf(bufferMs, 2500), maxOf(bufferMs * 4, 15_000), bufferMs, bufferMs)
            .build()
        lowPower = (context.getSystemService(android.content.Context.ACTIVITY_SERVICE) as android.app.ActivityManager).let { am ->
            val info = android.app.ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }
            am.isLowRamDevice || info.totalMem < 3L * 1024 * 1024 * 1024
        }
        TimeShift.init(context, lowPower)
        // Some providers only answer players they know and send streams on through redirects (even to https).
        http = httpFactory()
        // 2.83: the main player's downloads are counted for the on-screen stats (LiveStats); multiview's tile isn't.
        countedHttp = httpFactory().setTransferListener(LiveStats.listener)
        player = ExoPlayer.Builder(context, FreshDecoderRenderers(context)).setLoadControl(load).build().apply {
            // 3.152: phones: the stream pauses for a call and when another app starts playing, like films do. TVs don't
            // (nothing there should be able to pause a game).
            if (!Device.tv) setAudioAttributes(androidx.media3.common.AudioAttributes.Builder().setUsage(C.USAGE_MEDIA)
                .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(), true)
            // 3.52: the player never asks the TV for a refresh rate itself; MainActivity.matchRefreshRate does it (in
            // full screen, as a channel starts, 59.94 and 60 counting as the same). The player's own request (on in
            // full screen until 3.52) went from e.g. 59.94 back to nothing on leaving full screen, and the TV went
            // black switching 59.94 -> 60, on some "60 fps" channels and not others.
            videoChangeFrameRateStrategy = C.VIDEO_CHANGE_FRAME_RATE_STRATEGY_OFF
            addListener(object : Player.Listener {
                override fun onPlaybackStateChanged(state: Int) = refreshStatus()
                override fun onIsPlayingChanged(isPlaying: Boolean) = refreshStatus()
                // 3.156: however it was paused (the remote, a phone call, picture in picture), the channel is kept from there.
                override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
                    if (!playWhenReady) TimeShift.paused()
                    else if (TimeShift.resumed(player)) reconnect()
                }
                override fun onTracksChanged(tracks: androidx.media3.common.Tracks) = LiveTracks.refresh(player)
                override fun onRenderedFirstFrame() {
                    firstFrame = true
                    firstFrameAt = System.currentTimeMillis()
                    if (!detectFrames) smoothWorked = true
                    StreamStats.firstPicture()
                    TimeShift.firstPicture()
                    fallbackUrl = null   // this format works: a later drop reopens it, never the other format
                }
                override fun onVideoSizeChanged(size: VideoSize) {
                    if (size.height > 0) resolution = label(size.height)
                    videoFormat?.frameRate?.takeIf { it > 0 }?.let { frameRate = if (it > 61) it / 2 else it }
                }
                override fun onPlayerError(error: PlaybackException) {
                    ConnLog.add("Stream error: ${error.errorCodeName}")
                    // It had been playing: the connection dropped, so open it again instead of stopping.
                    if (reconnectAfterDrop()) { status = Status.BUFFERING; return }
                    // TS didn't work: try the HLS version once before giving up.
                    val hls = fallbackUrl
                    if (hls != null) {
                        fallbackUrl = null
                        open(hls)
                    } else {
                        status = Status.FAILED
                    }
                }
            })
        }
        // The player reconnecting by itself (a dropped or stalled download) shows in the connection log: that can
        // briefly count as two connections while the provider still sees the old one.
        player.addAnalyticsListener(object : androidx.media3.exoplayer.analytics.AnalyticsListener {
            override fun onLoadError(
                eventTime: androidx.media3.exoplayer.analytics.AnalyticsListener.EventTime,
                loadEventInfo: androidx.media3.exoplayer.source.LoadEventInfo,
                mediaLoadData: androidx.media3.exoplayer.source.MediaLoadData,
                error: java.io.IOException,
                wasCanceled: Boolean
            ) {
                if (!wasCanceled) ConnLog.add("Stream dropped, player reconnecting (${error.javaClass.simpleName})")
            }
            override fun onVideoDecoderInitialized(
                eventTime: androidx.media3.exoplayer.analytics.AnalyticsListener.EventTime,
                decoderName: String, initializedTimestampMs: Long, initializationDurationMs: Long
            ) {
                val soft = decoderName.startsWith("c2.android.") || decoderName.startsWith("OMX.google.") || decoderName.contains("ffmpeg", true)
                decoder = decoderName + if (soft) " (software)" else ""
            }
            override fun onAudioDecoderInitialized(
                eventTime: androidx.media3.exoplayer.analytics.AnalyticsListener.EventTime,
                decoderName: String, initializedTimestampMs: Long, initializationDurationMs: Long
            ) {
                audioDecoder = decoderName
            }
            override fun onAudioTrackInitialized(
                eventTime: androidx.media3.exoplayer.analytics.AnalyticsListener.EventTime,
                config: androidx.media3.exoplayer.audio.AudioSink.AudioTrackConfig
            ) {
                // Encoded output (AC-3, E-AC-3...) means passthrough: the TV or soundbar decodes it.
                val pcm = config.encoding == androidx.media3.common.C.ENCODING_PCM_16BIT ||
                    config.encoding == androidx.media3.common.C.ENCODING_PCM_FLOAT
                if (!pcm) audioDecoder = "sent to the TV"
            }
            override fun onAudioUnderrun(
                eventTime: androidx.media3.exoplayer.analytics.AnalyticsListener.EventTime,
                bufferSize: Int, bufferSizeMs: Long, elapsedSinceLastFeedMs: Long
            ) {
                underruns.addLast(System.currentTimeMillis())
            }
            override fun onDroppedVideoFrames(
                eventTime: androidx.media3.exoplayer.analytics.AnalyticsListener.EventTime, droppedFrames: Int, elapsedMs: Long
            ) {
                drops.addLast(System.currentTimeMillis() to droppedFrames)
                StreamStats.framesDropped(droppedFrames)
            }
        })
        // Headphones or a speaker connected or disconnected (Bluetooth, HDMI): a Dolby stream was set up for the old
        // output (sent to the TV as is, or decoded here), so it's reopened for the new one, otherwise it goes silent.
        val audio = context.getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
        audio.registerAudioDeviceCallback(object : android.media.AudioDeviceCallback() {
            private var ready = false
            override fun onAudioDevicesAdded(added: Array<out android.media.AudioDeviceInfo>) {
                // The first call lists what's already connected.
                if (ready) outputChanged() else ready = true
            }
            override fun onAudioDevicesRemoved(removed: Array<out android.media.AudioDeviceInfo>) = outputChanged()
        }, handler)
        handler.post(object : Runnable {
            override fun run() {
                poll()
                handler.postDelayed(this, 500)
            }
        })
    }

    /** Plays a stream (the TS address, with the HLS address as a fallback). Already playing it: carries on. */
    fun play(url: String, hlsFallback: String?) {
        if (url == currentUrl && status != Status.IDLE && status != Status.ENDED && status != Status.FAILED) {
            if (!player.playWhenReady) player.play()
            return
        }
        freeze.reset()
        droppedSince = 0L
        hdr = ""
        resolution = ""
        frameRate = 0f
        drops.clear(); droppedRecent = 0; droppedMinute = 0
        LiveStats.reset()
        detectFrames = false
        smoothWorked = false
        choppyFixes = 0; choppyFixAt = 0L; choppySince = 0L
        decodeWarnSince = 0L; decodeWarned = false
        underruns.clear(); underrunsRecent = 0
        audioDecoder = ""
        audio = ""
        fallbackUrl = hlsFallback
        currentUrl = url
        StreamStats.begin(url)
        LiveTracks.newChannel(player)
        // The live TV check's invented channels only (android/live-test.sh), never a real address.
        if (BuildConfig.DEBUG && Demo.testUrls.isNotEmpty() && !eventLog) {
            eventLog = true
            player.addAnalyticsListener(androidx.media3.exoplayer.util.EventLogger())
        }
        open(url)
    }

    /** The player for a stream address (also used by multiview's second tile, TilePlayer). */
    internal fun source(url: String, counted: Boolean = false, detect: Boolean = false): MediaSource {
        val item = MediaItem.fromUri(url)
        val flags = tsFlags(detect)
        val factory = if (counted) countedHttp else http
        // M3U addresses (2.96) can carry a query after the .m3u8.
        return if (url.substringBefore('?').endsWith(".m3u8")) {
            HlsMediaSource.Factory(factory)
                .setExtractorFactory(DefaultHlsExtractorFactory(flags, true))
                .setAllowChunklessPreparation(true)
                .createMediaSource(item)
        } else {
            val reader = DefaultExtractorsFactory().setTsExtractorFlags(flags)
            // 3.155: the main player also listens for closed captions, for the subtitles picker.
            if (counted && !bare) reader.setTsSubtitleFormats(LiveTracks.UNDECLARED)
            // 3.156: the main player can pause and rewind, unless that's off (Settings › Playback).
            if (counted && !bare) TimeShift.begin(factory, flags)?.let { shift ->
                return ProgressiveMediaSource.Factory(shift.data, LiveTracks.watching(shift.extractors(reader)) { player }).createMediaSource(item)
            }
            ProgressiveMediaSource.Factory(factory, if (counted && !bare) LiveTracks.watching(reader) { player } else reader).createMediaSource(item)
        }
    }

    /** The channel is closed: the player empty, and the connection behind pause and rewind (3.156) gone too. */
    private fun clearPlayer() {
        player.clearMediaItems()
        TimeShift.end()
    }

    private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())
    private var pendingOpen: Runnable? = null

    private fun open(url: String) {
        status = Status.OPENING
        firstFrame = false
        drops.clear(); droppedRecent = 0; droppedMinute = 0; choppySince = 0L
        openedAt = System.currentTimeMillis()
        attempt++
        // One connection at a time: close the old stream first and give the provider a moment to see it gone
        // before opening the next, so switching (or flipping quickly through channels) never counts as two.
        // Flipping fast only opens the channel you stop on (3.66: also when a previous switch was still waiting).
        val hadPending = pendingOpen != null
        pendingOpen?.let { mainHandler.removeCallbacks(it) }
        val hadStream = player.mediaItemCount > 0
        if (hadStream) ConnLog.add("Closed ${player.currentMediaItem?.localConfiguration?.uri?.toString()?.let(ConnLog::stream) ?: "stream"}")
        player.stop()
        clearPlayer()
        val run = Runnable {
            pendingOpen = null
            openedAt = System.currentTimeMillis()
            ConnLog.add("Opened ${ConnLog.stream(url)}")
            player.setMediaSource(source(url, counted = true, detect = detectFrames))
            player.prepare()
            player.playWhenReady = true
        }
        pendingOpen = run
        if (hadStream || hadPending) mainHandler.postDelayed(run, 400) else run.run()
    }

    private var countFrom = 0L
    private var countFrames = 0

    /**
     * Many streams (most 4K ones) don't say their frame rate, so it's counted from the frames decoded over
     * a few seconds and rounded to the usual rates (25, 29.97, 50, 59.94...).
     */
    private fun measureFrameRate() {
        if (frameRate > 0f || !firstFrame || !player.isPlaying) { countFrom = 0L; return }
        val counters = player.videoDecoderCounters ?: return
        counters.ensureUpdated()
        // 2.88: every decoded frame, shown or dropped. Counting only the shown ones measured the screen, not the
        // stream: a 30 fps movie on a TV left at 23.98 Hz counted as about 24 and was never fixed.
        val frames = counters.renderedOutputBufferCount + counters.droppedBufferCount + counters.skippedOutputBufferCount
        val now = System.currentTimeMillis()
        if (countFrom == 0L || frames < countFrames) { countFrom = now; countFrames = frames; return }
        val elapsed = now - countFrom
        if (elapsed < 4000) return
        val fps = (frames - countFrames) * 1000f / elapsed
        val rates = floatArrayOf(23.976f, 24f, 25f, 29.97f, 30f, 50f, 59.94f, 60f)
        val nearest = rates.minByOrNull { kotlin.math.abs(it - fps) } ?: return
        // Only when it's clearly one of them: a stuttering stream gives an in-between number, so it counts again.
        if (kotlin.math.abs(nearest - fps) <= nearest * 0.06f) frameRate = nearest else { countFrom = now; countFrames = frames }
    }

    fun stop() {
        pendingOpen?.let { mainHandler.removeCallbacks(it) }
        pendingOpen = null
        currentUrl?.let { ConnLog.add("Stopped ${ConnLog.stream(it)}") }
        StreamStats.end()
        player.stop()
        clearPlayer()
        LiveTracks.clear()
        firstFrame = false
        currentUrl = null
        fallbackUrl = null
        status = Status.IDLE
        resolution = ""
        frameRate = 0f
        decodedFps = 0f
        videoInfo = ""
        audio = ""
        hdr = ""
        decoder = ""
        audioDecoder = ""
        drops.clear(); droppedRecent = 0; droppedMinute = 0
        underruns.clear(); underrunsRecent = 0
        decodedSamples.clear()
        bufferedMs = 0L
    }


    /**
     * The picture moved between full screen and the player at the top (two different kinds of video view). Some
     * TVs' decoders flicker green when a running stream is handed to a new view, so the stream is reopened there.
     */
    fun viewChanged() {
        if (!::player.isInitialized || currentUrl == null || !firstFrame) return
        android.os.Handler(android.os.Looper.getMainLooper()).post {
            if (currentUrl == null || pendingOpen != null) return@post   // stopped or switched meanwhile (3.152)
            firstFrame = false
            openedAt = System.currentTimeMillis()
            player.stop()
            player.prepare()
            player.playWhenReady = true
        }
    }

    private val passthroughSound = setOf(
        androidx.media3.common.MimeTypes.AUDIO_AC3, androidx.media3.common.MimeTypes.AUDIO_E_AC3,
        androidx.media3.common.MimeTypes.AUDIO_E_AC3_JOC, androidx.media3.common.MimeTypes.AUDIO_AC4,
        androidx.media3.common.MimeTypes.AUDIO_DTS, androidx.media3.common.MimeTypes.AUDIO_DTS_HD,
        androidx.media3.common.MimeTypes.AUDIO_TRUEHD
    )

    private fun outputChanged() {
        if (!::player.isInitialized || currentUrl == null) return
        if (player.audioFormat?.sampleMimeType !in passthroughSound) return
        ConnLog.add("Sound output changed: reopening the stream")
        val url = player.currentMediaItem?.localConfiguration?.uri?.toString() ?: return
        // A moment for the new output to settle, then reopen (closing first, so it never counts as two connections).
        pendingOpen?.let { mainHandler.removeCallbacks(it) }
        val reopen = Runnable {
            pendingOpen = null
            openedAt = System.currentTimeMillis()
            player.setMediaSource(source(url, counted = true, detect = detectFrames)); player.prepare(); player.play()
        }
        val close = Runnable {
            firstFrame = false
            player.stop()
            clearPlayer()
            pendingOpen = reopen
            mainHandler.postDelayed(reopen, 400)
        }
        pendingOpen = close
        mainHandler.postDelayed(close, 800)
    }

    /**
     * Reconnect (the button in full screen, 2.16): closes the stream, waits a moment so the provider sees it gone
     * (never two connections), and opens the same one again. For a feed that's stuck or repeating itself.
     */
    fun reconnect() {
        if (!::player.isInitialized) return
        val url = player.currentMediaItem?.localConfiguration?.uri?.toString() ?: currentUrl ?: return
        ConnLog.add("Reconnect pressed: reopening ${ConnLog.stream(url)}")
        pendingOpen?.let { mainHandler.removeCallbacks(it) }
        player.stop()
        clearPlayer()
        droppedSince = 0L
        val run = Runnable {
            pendingOpen = null
            open(url)
        }
        pendingOpen = run
        mainHandler.postDelayed(run, 600)
    }

    const val NO_SOUND = "No sound"

    fun togglePause() {
        if (player.playWhenReady) player.pause() else player.play()
    }

    /** 3.156: 10 seconds back or forward in what's kept of this channel. False when it can't. */
    fun step(forward: Boolean): Boolean = TimeShift.step(player, forward)

    fun goLive() = TimeShift.live(player)

    fun quiet(on: Boolean) { if (::player.isInitialized) TimeShift.quiet(player, on) }

    private var droppedSince = 0L
    private var lastReconnect = 0L

    /**
     * The stream dropped after it had shown a picture (the provider closed it, or the network went): open the same
     * stream again instead of stopping, every 3 seconds for up to 2 minutes. The old connection is already gone, so
     * this never makes two. False for a stream that never showed a picture (it fails as before) or after 2 minutes.
     */
    private fun reconnectAfterDrop(): Boolean {
        if (resolution.isEmpty() || currentUrl == null) return false
        val url = player.currentMediaItem?.localConfiguration?.uri?.toString() ?: currentUrl ?: return false
        val now = System.currentTimeMillis()
        if (droppedSince == 0L) { droppedSince = now; StreamStats.dropped() }
        if (now - droppedSince >= 120_000) return false
        if (pendingOpen != null) return true   // already reopening
        val run = Runnable {
            pendingOpen = null
            lastReconnect = System.currentTimeMillis()
            ConnLog.add("Stream dropped: opening ${ConnLog.stream(url)} again")
            open(url)
        }
        pendingOpen = run
        mainHandler.postDelayed(run, maxOf(0L, 3000 - (now - lastReconnect)))
        return true
    }

    private fun refreshStatus() {
        status = when (player.playbackState) {
            Player.STATE_BUFFERING -> if (status == Status.OPENING) Status.OPENING else Status.BUFFERING
            Player.STATE_READY -> if (player.playWhenReady) { droppedSince = 0L; Status.PLAYING } else Status.PAUSED
            // A live stream never ends by itself: the provider closed the connection, so open it again.
            Player.STATE_ENDED -> if (reconnectAfterDrop()) Status.BUFFERING else Status.ENDED
            else -> if (currentUrl == null) Status.IDLE else status
        }
    }

    /**
     * No picture 8 seconds after opening: try the stream's other format (HLS or TS) once. After that, hiccups are
     * waited out with the connection open (like other IPTV apps); only 10 seconds without progress reopens it.
     */
    private fun poll() {
        if (!::player.isInitialized || currentUrl == null || pendingOpen != null) return
        measureFrameRate()
        val now = System.currentTimeMillis()
        countDecoded(now)
        videoLabel(player.videoFormat).let { if (it != videoInfo) videoInfo = it }
        while (drops.isNotEmpty() && now - drops.first().first > 60_000) drops.removeFirst()
        droppedMinute = drops.sumOf { it.second }
        droppedRecent = drops.sumOf { if (now - it.first <= 10_000) it.second else 0 }
        while (underruns.isNotEmpty() && now - underruns.first() > 10_000) underruns.removeFirst()
        underrunsRecent = underruns.size
        bufferedMs = player.totalBufferedDuration
        if (BuildConfig.DEBUG && now - loggedAt >= 1000) {
            loggedAt = now
            Dbg.log("live $status at=${player.currentPosition} buffer=$bufferedMs picture=$firstFrame sound=$audio got=${LiveStats.totalBytes() / 1000}")
        }
        TimeShift.tick(player, playing = status == Status.PLAYING)
        // 2.85: a picture that stopped moving for over a second counts as a stall too, not only buffering.
        val position = player.currentPosition
        if (position != liveProgress || status != Status.PLAYING) { liveProgress = position; liveProgressAt = now }
        val frozen = status == Status.PLAYING && now - liveProgressAt > 1200
        LiveStats.tick(now, stalled = firstFrame && player.playWhenReady && (status == Status.BUFFERING || frozen))
        StreamStats.tick(playing = firstFrame && status == Status.PLAYING,
            buffering = firstFrame && player.playWhenReady && status == Status.BUFFERING)
        soundLabel(player.audioFormat).let { if (it.isNotEmpty() && it != audio) audio = it }
        StreamStats.noteFormat(resolution, frameRate, codecLabel(player.videoFormat), audio, hdr)
        // A picture for 8 seconds but no sound: "No sound" (2.17, a dead audio feed), replaced if it turns up later.
        if (firstFrame && audio.isEmpty() && status == Status.PLAYING && System.currentTimeMillis() - openedAt > 8000) audio = NO_SOUND
        hdrLabel(player.videoFormat).let { if (it.isNotEmpty() && it != hdr) hdr = it }
        if (!firstFrame && !detectFrames && !smoothWorked && player.playWhenReady && System.currentTimeMillis() - openedAt > 5000) {
            player.currentMediaItem?.localConfiguration?.uri?.toString()?.let { url ->
                ConnLog.add("No picture after 5 s: opening it again, finding frames in the stream")
                detectFrames = true
                open(url)
                return
            }
        }
        if (fixChoppy(now)) return
        checkDecodeLimit(now)
        val fallback = fallbackUrl
        if (!firstFrame && fallback != null && player.playWhenReady && System.currentTimeMillis() - openedAt > 8000) {
            ConnLog.add("No picture after 8 s: trying the other format")
            fallbackUrl = null
            open(fallback)
            return
        }
        val watching = firstFrame && player.playWhenReady &&
            (status == Status.PLAYING || status == Status.BUFFERING || status == Status.OPENING)
        when (freeze.check(player.currentPosition.toDouble(), watching)) {
            FreezeWatch.Action.RESTART -> player.currentMediaItem?.localConfiguration?.uri?.toString()?.let { url ->
                // Close the frozen stream first and give the provider a moment, like switching channels: opening
                // the new one straight away counted as two connections (2/2) for a while.
                StreamStats.froze()
                ConnLog.add("Picture froze: reopening ${ConnLog.stream(url)}")
                pendingOpen?.let { mainHandler.removeCallbacks(it) }
                firstFrame = false
                player.stop()
                clearPlayer()
                val run = Runnable {
                    pendingOpen = null
                    openedAt = System.currentTimeMillis()
                    player.setMediaSource(source(url, counted = true, detect = detectFrames)); player.prepare(); player.play()
                }
                pendingOpen = run
                mainHandler.postDelayed(run, 400)
            }
            FreezeWatch.Action.SKIP -> onRepeatedFreezing?.invoke()
            FreezeWatch.Action.NONE -> {}
        }
    }

    /**
     * 2.86: choppy playback fixes itself. Playing for 10 s or more and dropping over a fifth of the frames (counted
     * over 10 s, against the stream's own rate, so 50 and 60 fps alike) for 5 s straight: the stream is quietly
     * reopened without finding frames (smooth mode, with a fresh decoder). The 2.78 rule could switch a channel to
     * finding frames, which made a Chromecast with Google TV drop thousands of frames on 50/60 fps feeds until the
     * app was closed. At most twice per channel, a minute apart, so it can't loop; a channel that then shows no
     * picture within 5 s goes back to finding frames as before.
     */
    private fun fixChoppy(now: Long): Boolean {
        val rate = if (frameRate > 0f) frameRate else 30f
        val choppy = firstFrame && status == Status.PLAYING && player.playWhenReady &&
            now - firstFrameAt >= 10_000 && droppedRecent >= maxOf(60, (rate * 10 * 0.2f).toInt())
        if (!choppy) { choppySince = 0L; return false }
        // 3.69: 4K H.264 at 50/60 fps hits the hardware decoder ceiling on Amlogic boxes (Chromecast); reopening won't
        // help, so let checkDecodeLimit() inform the user instead of interrupting playback.
        val fmt = player.videoFormat
        if (resolution == "4K" && fmt?.sampleMimeType == androidx.media3.common.MimeTypes.VIDEO_H264 &&
            (rate >= 45f || decodedFps >= 45f) && bufferedMs >= 2000L && underrunsRecent == 0) return false
        if (choppySince == 0L) choppySince = now
        if (now - choppySince < 5000) return false
        if (choppyFixes >= MAX_CHOPPY_FIXES || (choppyFixAt != 0L && now - choppyFixAt < 60_000)) return false
        val url = player.currentMediaItem?.localConfiguration?.uri?.toString() ?: return false
        choppyFixes++
        choppyFixAt = now
        ConnLog.add("Choppy ($droppedRecent frames dropped in 10 s${if (detectFrames) ", finding frames" else ""}): reopening ${ConnLog.stream(url)} in smooth mode")
        detectFrames = false
        smoothWorked = false   // if smooth mode shows no picture now, the 5 s rule may switch back (once more)
        open(url)
        return true
    }

    /**
     * 3.69: detects when the device's hardware decoder can't keep up with a stream (healthy buffer, zero audio gaps,
     * sustained heavy frame drops) and lets the user know once per channel open.
     */
    private fun checkDecodeLimit(now: Long) {
        if (decodeWarned || !firstFrame || status != Status.PLAYING || !player.playWhenReady) return
        if (now - firstFrameAt < 10_000 || bufferedMs < 2000L || underrunsRecent > 0) { decodeWarnSince = 0L; return }
        val fmt = player.videoFormat
        val is4KH264HighFps = resolution == "4K" &&
            fmt?.sampleMimeType == androidx.media3.common.MimeTypes.VIDEO_H264 &&
            (frameRate >= 45f || decodedFps >= 45f)
        val struggling = (is4KH264HighFps && droppedRecent >= 100) ||
            (choppyFixes >= MAX_CHOPPY_FIXES && droppedRecent >= 150)
        if (!struggling) { decodeWarnSince = 0L; return }
        if (decodeWarnSince == 0L) { decodeWarnSince = now; return }
        if (now - decodeWarnSince < 5000) return
        decodeWarned = true
        val msg = if (is4KH264HighFps) "This device can't keep up with 4K H.264 — try another stream (HEVC 4K or 1080p)."
                  else "This device is struggling to decode this stream — try another feed."
        ConnLog.add("Hardware decode limit ($droppedRecent frames dropped in 10 s, ${fmt?.sampleMimeType ?: "?"} $resolution)")
        onNotice?.invoke(msg)
    }

    private const val MAX_CHOPPY_FIXES = 2

    fun label(height: Int): String = when {
        height >= 2000 -> "4K"
        height >= 1000 -> "1080p"
        height >= 700 -> "720p"
        else -> "${height}p"
    }

    fun soundLabel(f: androidx.media3.common.Format?): String {
        if (f == null) return ""
        val layout = when (val ch = f.channelCount) {
            Format_NO_VALUE, 0 -> ""
            1 -> "Mono"
            2 -> "Stereo"
            6 -> "5.1"
            8 -> "7.1"
            else -> "$ch ch"
        }
        val codec = when (f.sampleMimeType) {
            androidx.media3.common.MimeTypes.AUDIO_AC3 -> "Dolby"
            androidx.media3.common.MimeTypes.AUDIO_E_AC3 -> "Dolby+"
            androidx.media3.common.MimeTypes.AUDIO_E_AC3_JOC -> "Atmos"
            androidx.media3.common.MimeTypes.AUDIO_AC4 -> "AC-4"
            androidx.media3.common.MimeTypes.AUDIO_DTS, androidx.media3.common.MimeTypes.AUDIO_DTS_HD -> "DTS"
            androidx.media3.common.MimeTypes.AUDIO_TRUEHD -> "TrueHD"
            else -> ""
        }
        return listOf(layout, codec).filter { it.isNotEmpty() }.joinToString(" ")
    }

    /** The stream's dynamic range from its video format: "Dolby Vision", "HDR10", "HLG", or "" for standard range. */
    fun hdrLabel(f: androidx.media3.common.Format?): String {
        if (f == null) return ""
        if (f.sampleMimeType == androidx.media3.common.MimeTypes.VIDEO_DOLBY_VISION) return "Dolby Vision"
        return when (f.colorInfo?.colorTransfer) {
            C.COLOR_TRANSFER_ST2084 -> "HDR10"
            C.COLOR_TRANSFER_HLG -> "HLG"
            else -> ""
        }
    }

    /** 3.52: decoded pictures per second over the last 4 seconds (shown and dropped alike). */
    private fun countDecoded(now: Long) {
        val counters = player.videoDecoderCounters
        if (counters == null || !firstFrame) { decodedSamples.clear(); decodedFps = 0f; return }
        counters.ensureUpdated()
        val frames = counters.renderedOutputBufferCount + counters.droppedBufferCount + counters.skippedOutputBufferCount
        if (decodedSamples.isNotEmpty() && frames < decodedSamples.last().second) decodedSamples.clear()
        decodedSamples.addLast(now to frames)
        while (decodedSamples.size > 2 && now - decodedSamples.first().first > 4000) decodedSamples.removeFirst()
        val first = decodedSamples.first()
        val ms = now - first.first
        decodedFps = if (ms >= 3000) (frames - first.second) * 1000f / ms else 0f
    }

    /** 3.52: "HEVC Main 10 · 1920×1080 · stream says 59.94 fps" from the video format, for the stats panel. */
    /** 3.113: just the codec ("HEVC", "H.264"), empty until known. */
    fun codecLabel(f: androidx.media3.common.Format?): String =
        if (f?.sampleMimeType == null) "" else codecName(f)

    private fun codecName(f: androidx.media3.common.Format): String = when (f.sampleMimeType) {
        androidx.media3.common.MimeTypes.VIDEO_H264 -> "H.264"
        androidx.media3.common.MimeTypes.VIDEO_H265 -> "HEVC"
        androidx.media3.common.MimeTypes.VIDEO_DOLBY_VISION -> "Dolby Vision"
        androidx.media3.common.MimeTypes.VIDEO_AV1 -> "AV1"
        androidx.media3.common.MimeTypes.VIDEO_VP9 -> "VP9"
        androidx.media3.common.MimeTypes.VIDEO_MPEG2 -> "MPEG-2"
        else -> f.sampleMimeType?.substringAfter('/')?.uppercase() ?: "?"
    }

    fun videoLabel(f: androidx.media3.common.Format?): String {
        if (f == null) return ""

        val codec = codecName(f)
        val profile = profileLabel(f)
        val size = if (f.width > 0 && f.height > 0) "${f.width}×${f.height}" else ""
        // Not square pixels: a 1440×1080 picture stretched to 16:9, for example.
        val aspect = if (f.pixelWidthHeightRatio > 0f && kotlin.math.abs(f.pixelWidthHeightRatio - 1f) > 0.01f)
            "pixels ${"%.2f".format(f.pixelWidthHeightRatio)}:1" else ""
        val fps = if (f.frameRate > 0f) "stream says ${"%.2f".format(f.frameRate)} fps" else "stream doesn't say fps"
        return listOf(listOf(codec, profile).filter { it.isNotEmpty() }.joinToString(" "), size, aspect, fps)
            .filter { it.isNotEmpty() }.joinToString(" · ")
    }

    /** The profile from the codecs string ("avc1.640028" = High, "hvc1.2..." = Main 10), when it says. */
    private fun profileLabel(f: androidx.media3.common.Format): String {
        val codecs = f.codecs ?: return ""
        return when {
            codecs.startsWith("avc1.") || codecs.startsWith("avc3.") -> when (codecs.drop(5).take(2).uppercase()) {
                "42" -> "Baseline"; "4D" -> "Main"; "58" -> "Extended"; "64" -> "High"; "6E" -> "High 10"
                "7A" -> "High 4:2:2"; else -> ""
            }
            codecs.startsWith("hvc1.") || codecs.startsWith("hev1.") ->
                when (codecs.drop(5).substringBefore('.').trimStart('A', 'B', 'C', 'a', 'b', 'c')) {
                    "1" -> "Main"; "2" -> "Main 10"; else -> ""
                }
            else -> ""
        }
    }

    private const val Format_NO_VALUE = androidx.media3.common.Format.NO_VALUE

    /**
     * "60 fps", "59.94 fps", "23.98 fps": the true rate (3.57, Sunny), whole numbers only when it is one. 2.79 to
     * 3.56 rounded (59.94 showed as 60), which hid the difference between channels.
     */
    fun fpsLabel(fps: Float): String =
        if (kotlin.math.abs(fps - Math.round(fps)) < 0.005f) "${Math.round(fps)} fps" else "%.2f fps".format(java.util.Locale.US, fps)
}

/**
 * Notices a stream that has stopped moving. Hiccups are waited out with the connection open; only after 10 seconds
 * without progress (a connection that died without saying so) does it ask for a quiet restart. Never SKIP any more.
 */
class FreezeWatch {
    enum class Action { NONE, RESTART, SKIP }

    private var lastProgress = -1.0
    private var lastChange = System.currentTimeMillis()

    fun reset() {
        lastProgress = -1.0
        lastChange = System.currentTimeMillis()
    }

    fun check(progress: Double, watching: Boolean): Action {
        val now = System.currentTimeMillis()
        if (!watching) { lastChange = now; return Action.NONE }
        if (progress != lastProgress) {
            lastProgress = progress
            if (lastChange < now) lastChange = now
            return Action.NONE
        }
        if (now - lastChange < 10_000) return Action.NONE
        lastProgress = -1.0
        lastChange = now + 6000      // a restart takes a few seconds to show a picture
        return Action.RESTART
    }
}

/**
 * When the picture moves between the player at the top and full screen (two kinds of video view), the video
 * decoder is started fresh on the new view instead of being handed over while it runs. Handing a running 4K
 * stream over left the picture fuzzy and unwatchable on the Chromecast with Google TV.
 */
@OptIn(UnstableApi::class)
internal class FreshDecoderRenderers(context: Context) : DefaultRenderersFactory(context) {
    init {
        // Sound the TV box can't play itself (Dolby over Bluetooth headphones) is decoded by the app's own decoder,
        // used only when the box's own can't; over HDMI, Dolby still goes straight to the TV.
        setExtensionRendererMode(EXTENSION_RENDERER_MODE_ON)
    }

    override fun buildVideoRenderers(
        context: Context,
        extensionRendererMode: Int,
        mediaCodecSelector: MediaCodecSelector,
        enableDecoderFallback: Boolean,
        eventHandler: Handler,
        eventListener: VideoRendererEventListener,
        allowedVideoJoiningTimeMs: Long,
        out: ArrayList<Renderer>
    ) {
        out.add(object : MediaCodecVideoRenderer(
            context, mediaCodecSelector, allowedVideoJoiningTimeMs, enableDecoderFallback,
            eventHandler, eventListener, 50
        ) {
            override fun codecNeedsSetOutputSurfaceWorkaround(name: String) = true
        })
    }
}
