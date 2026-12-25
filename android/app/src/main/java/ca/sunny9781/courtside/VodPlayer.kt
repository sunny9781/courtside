package ca.sunny9781.courtside

import android.view.KeyEvent
import androidx.activity.compose.BackHandler
import androidx.annotation.OptIn
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.focusable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.Icon
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import kotlinx.coroutines.delay

/**
 * The movie player (3.1): films and episodes from Movies & Shows. Its own ExoPlayer, made when a film opens and
 * released when it closes; the live player is stopped first (one connection). Unlike live TV it seeks, pauses,
 * resumes where you stopped, picks the audio language and subtitles, and plays a show's next episode by itself.
 * None of the live safety nets (reopening a frozen picture, switching streams) apply here.
 */
object VodNow {
    /** Pauses the film and saves where it is (the app going to the background). */
    var pauseAndSave: (() -> Unit)? = null
}

@OptIn(UnstableApi::class)
private fun buildPlayer(context: android.content.Context): ExoPlayer {
    val http = DefaultHttpDataSource.Factory()
        .setUserAgent("VLC/3.0.21 LibVLC/3.0.21")
        .setAllowCrossProtocolRedirects(true)
        .setConnectTimeoutMs(15_000)
        .setReadTimeoutMs(30_000)
    val renderers = DefaultRenderersFactory(context)
        // Sound the box can't decode itself (DTS, Dolby on some boxes) goes through the app's own decoder.
        .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_ON)
        .setEnableDecoderFallback(true)
    return ExoPlayer.Builder(context, renderers)
        .setMediaSourceFactory(DefaultMediaSourceFactory(DefaultDataSource.Factory(context, http)))
        .setLoadControl(DefaultLoadControl.Builder().setBufferDurationsMs(15_000, 50_000, 2_500, 5_000).build())
        .setSeekBackIncrementMs(10_000)
        .setSeekForwardIncrementMs(10_000)
        .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(), true)
        .build().apply {
            trackSelectionParameters = trackSelectionParameters.buildUpon()
                .setPreferredAudioLanguage(java.util.Locale.getDefault().language)
                .setPreferredTextLanguage(java.util.Locale.getDefault().language)
                .build()
        }
}

private fun mediaItem(url: String, key: String): MediaItem = MediaItem.Builder().setUri(url).setMediaId(key).apply {
    if (url.substringBefore('?').lowercase().endsWith(".m3u8")) setMimeType(MimeTypes.APPLICATION_M3U8)
}.build()

/**
 * 3.6: what's playing, for the chips under the title: "1080p", "HDR10", "24 fps", "HEVC", "5.1 Dolby+", "AAC".
 * Resolution goes by width as well as height, so a 1920×800 widescreen film still reads 1080p.
 */
@OptIn(UnstableApi::class)
private fun mediaInfo(player: ExoPlayer): List<String> {
    val v = player.videoFormat
    val a = player.audioFormat
    val out = ArrayList<String>()
    val w = player.videoSize.width.takeIf { it > 0 } ?: v?.width?.takeIf { it > 0 } ?: 0
    val h = player.videoSize.height.takeIf { it > 0 } ?: v?.height?.takeIf { it > 0 } ?: 0
    when {
        w >= 3200 || h >= 2000 -> out.add("4K")
        w >= 1800 || h >= 1000 -> out.add("1080p")
        w >= 1200 || h >= 700 -> out.add("720p")
        h > 0 -> out.add("${h}p")
    }
    Playback.hdrLabel(v).takeIf { it.isNotEmpty() }?.let(out::add)
    v?.frameRate?.takeIf { it > 0f }?.let { out.add(Playback.fpsLabel(it)) }
    when (v?.sampleMimeType) {
        MimeTypes.VIDEO_H265 -> "HEVC"
        MimeTypes.VIDEO_H264 -> "H.264"
        MimeTypes.VIDEO_AV1 -> "AV1"
        MimeTypes.VIDEO_VP9 -> "VP9"
        MimeTypes.VIDEO_MPEG2 -> "MPEG-2"
        MimeTypes.VIDEO_DOLBY_VISION -> null   // already "Dolby Vision"
        else -> null
    }?.let(out::add)
    if (a != null) {
        // "5.1 Dolby+" from the live player's own labels; plain codecs named on their own.
        Playback.soundLabel(a).takeIf { it.isNotEmpty() }?.let(out::add)
        when (a.sampleMimeType) {
            MimeTypes.AUDIO_AAC -> "AAC"
            MimeTypes.AUDIO_MPEG, MimeTypes.AUDIO_MPEG_L2 -> "MP3"
            MimeTypes.AUDIO_OPUS -> "Opus"
            MimeTypes.AUDIO_FLAC -> "FLAC"
            MimeTypes.AUDIO_VORBIS -> "Vorbis"
            MimeTypes.AUDIO_RAW -> "PCM"
            else -> null
        }?.let(out::add)
    }
    return out
}

/** One choice in the audio or subtitles menu. */
private class TrackChoice(val label: String, val selected: Boolean, val pick: () -> Unit)

@OptIn(UnstableApi::class)
private fun choices(player: ExoPlayer, type: Int): List<TrackChoice> {
    val out = ArrayList<TrackChoice>()
    val textOff = type == C.TRACK_TYPE_TEXT && player.trackSelectionParameters.disabledTrackTypes.contains(C.TRACK_TYPE_TEXT)
    var anySelected = false
    player.currentTracks.groups.filter { it.type == type }.forEach { group ->
        for (i in 0 until group.length) {
            if (!group.isTrackSupported(i)) continue
            val f = group.getTrackFormat(i)
            val language = f.language?.takeIf { it.isNotEmpty() && it != "und" }?.let {
                java.util.Locale.forLanguageTag(it).displayLanguage.ifEmpty { it }
            }
            val extra = when {
                type == C.TRACK_TYPE_AUDIO && f.channelCount >= 6 -> "5.1"
                type == C.TRACK_TYPE_AUDIO && f.channelCount == 2 -> "Stereo"
                else -> null
            }
            val label = listOfNotNull(language ?: f.label ?: "Track ${out.size + 1}", f.label?.takeIf { language != null && it != language }, extra)
                .distinct().joinToString(" · ")
            val selected = group.isTrackSelected(i) && !textOff
            anySelected = anySelected || selected
            out.add(TrackChoice(label, selected) {
                player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
                    .setTrackTypeDisabled(type, false)
                    .setOverrideForType(TrackSelectionOverride(group.mediaTrackGroup, i))
                    .build()
            })
        }
    }
    if (type == C.TRACK_TYPE_TEXT && out.isNotEmpty()) out.add(0, TrackChoice("Off", !anySelected) {
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .clearOverridesOfType(C.TRACK_TYPE_TEXT).setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true).build()
    })
    return out
}

@OptIn(UnstableApi::class)
@kotlin.OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
@Composable
fun VodPlayerScreen(model: AppModel, play: VodPlay) {
    val context = LocalContext.current
    val vod = model.vod
    val tv = Device.tv
    val player = remember(play) { buildPlayer(context) }
    // The episode on screen (it moves on by itself at the end of each one).
    var episode by remember(play) { mutableStateOf(play.episode) }
    var position by remember(play) { mutableLongStateOf(play.startAt) }
    var duration by remember(play) { mutableLongStateOf(0L) }
    var buffered by remember(play) { mutableLongStateOf(0L) }
    var playing by remember(play) { mutableStateOf(false) }
    var loading by remember(play) { mutableStateOf(true) }
    var failed by remember(play) { mutableStateOf<String?>(null) }
    var controls by remember(play) { mutableStateOf(true) }
    var touched by remember(play) { mutableLongStateOf(0L) }
    var menu by remember(play) { mutableStateOf<Int?>(null) }   // C.TRACK_TYPE_AUDIO or C.TRACK_TYPE_TEXT
    var tracksVersion by remember(play) { mutableIntStateOf(0) }
    var hasNext by remember(play) { mutableStateOf(play.next.isNotEmpty()) }
    var info by remember(play) { mutableStateOf<List<String>>(emptyList()) }
    val root = remember { FocusRequester() }
    val bar = remember { FocusRequester() }
    val firstChoice = remember { FocusRequester() }

    fun episodeFor(key: String?): VodEpisode? =
        if (key == play.episode?.key) play.episode else play.next.firstOrNull { it.first.key == key }?.first

    // 3.40: casting (phones). While a Chromecast is connected the film plays there and this player waits, stopped.
    val casting = !tv && Cast.connected
    val urls = remember(play) { listOf(play.url) + play.next.map { it.second } }
    /** The item (film, or episode index) on the Chromecast, while casting. */
    var castIndex by remember(play) { mutableStateOf<Int?>(null) }

    fun save(ep: VodEpisode? = episode, at: Long = if (castIndex != null) Cast.position else player.currentPosition) {
        val d = if (castIndex != null) Cast.duration else player.duration
        if (d > 0 && d != C.TIME_UNSET) vod.progress.save(play, ep, at, d)
    }

    fun close() {
        save()
        if (castIndex != null) Cast.stopMedia()
        vod.playing = null
    }

    fun castItem(index: Int, at: Long) {
        castIndex = index
        val ep = if (index == 0) play.episode else play.next.getOrNull(index - 1)?.first
        episode = ep
        Cast.loadFilm(urls[index], play.title, ep?.let { "${it.label} · ${it.title}" }, play.item.poster, at)
        hasNext = index < urls.size - 1
    }

    // Connected: the film moves to the TV where it is. Disconnected: it carries on here from where the TV was.
    LaunchedEffect(casting) {
        if (casting) {
            if (castIndex != null) return@LaunchedEffect
            val index = player.currentMediaItemIndex.coerceIn(0, urls.size - 1)
            val at = player.currentPosition.takeIf { it > 0 } ?: play.startAt
            player.pause()
            player.stop()
            castItem(index, at)
        } else castIndex?.let { index ->
            val at = position
            castIndex = null
            player.seekTo(index, at)
            player.prepare()
            player.playWhenReady = true
        }
    }
    // The TV reached the end: saved as watched, then the next episode there, or back to the page.
    DisposableEffect(play) {
        Cast.onFilmFinished = {
            castIndex?.let { index ->
                val d = maxOf(Cast.duration, duration, 1L)
                vod.progress.save(play, episode, d, d)
                if (index < urls.size - 1) castItem(index + 1, 0L) else { castIndex = null; Cast.stopMedia(); vod.playing = null }
            }
        }
        onDispose { Cast.onFilmFinished = null }
    }

    DisposableEffect(player) {
        var retried = false
        player.setMediaItems(listOf(mediaItem(play.url, play.key)) + play.next.map { (e, u) -> mediaItem(u, e.key) }, 0, play.startAt)
        // 3.66: if Chromecast is already connected, let LaunchedEffect(casting) send it to the TV without opening a
        // duplicate connection on the phone first (1-connection plans).
        if (!casting) {
            player.prepare()
            player.playWhenReady = true
        }
        val listener = object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                loading = state == Player.STATE_BUFFERING || state == Player.STATE_IDLE
                if (state == Player.STATE_READY) failed = null
                if (state == Player.STATE_ENDED) {
                    // The film (or the show's last episode) is over: saved as watched, back to its page.
                    val d = player.duration
                    if (d > 0) vod.progress.save(play, episode, d, d)
                    vod.playing = null
                }
            }
            override fun onIsPlayingChanged(isPlaying: Boolean) { playing = isPlaying }
            override fun onTracksChanged(tracks: Tracks) { tracksVersion++ }
            override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
                // The last episode ended and the next one started: the last is saved as watched.
                if (reason == Player.MEDIA_ITEM_TRANSITION_REASON_AUTO) episode?.let { prev ->
                    val d = maxOf(duration, 1L)
                    vod.progress.save(play, prev, d, d)
                }
                episode = episodeFor(mediaItem?.mediaId)
                episode?.let { ConnLog.add("Next episode ${it.id}") }
                hasNext = player.hasNextMediaItem()
                retried = false
            }
            override fun onPlayerError(error: PlaybackException) {
                ConnLog.add("Movie error: ${error.errorCodeName}")
                // A dropped connection part way through: open it again once, where it was.
                if (!retried && player.currentPosition > 0) {
                    retried = true
                    val at = player.currentPosition
                    player.prepare()
                    player.seekTo(at)
                    player.playWhenReady = true
                    return
                }
                failed = when (error.errorCode) {
                    PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED, PlaybackException.ERROR_CODE_DECODER_INIT_FAILED,
                    PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED ->
                        "This device can't play this file's format."
                    PlaybackException.ERROR_CODE_IO_BAD_HTTP_STATUS, PlaybackException.ERROR_CODE_IO_FILE_NOT_FOUND ->
                        "The provider didn't send this video. It may be gone, or all your connections may be in use."
                    else -> "This video couldn't play (${error.errorCodeName.removePrefix("ERROR_CODE_").lowercase().replace('_', ' ')})."
                }
            }
        }
        player.addListener(listener)
        VodNow.pauseAndSave = { player.pause(); save() }
        onDispose {
            VodNow.pauseAndSave = null
            vod.refocus = true
            player.removeListener(listener)
            ConnLog.add("Closed movie player")
            player.release()
        }
    }

    // Where it is, twice a second; saved every 10 seconds.
    LaunchedEffect(player) {
        var ticks = 0
        while (true) {
            if (castIndex != null) {
                position = Cast.position
                duration = Cast.duration
                buffered = position
                playing = Cast.playing
                loading = Cast.buffering
                if (info.isNotEmpty()) info = emptyList()
                if (++ticks % 20 == 0 && playing) save()
            } else {
                position = player.currentPosition
                duration = player.duration.takeIf { it > 0 && it != C.TIME_UNSET } ?: 0L
                buffered = player.bufferedPosition
                mediaInfo(player).let { if (it != info) info = it }
                if (++ticks % 20 == 0 && player.isPlaying) save()
            }
            delay(500)
        }
    }
    // The controls fade after 5 seconds while it plays (not while a menu is open).
    LaunchedEffect(controls, touched, playing, menu) {
        if (controls && playing && menu == null) { delay(5000); controls = false }
    }
    LaunchedEffect(controls, menu) {
        delay(50)
        if (!tv) return@LaunchedEffect
        runCatching {
            when {
                menu != null -> firstChoice.requestFocus()
                controls -> bar.requestFocus()
                else -> root.requestFocus()
            }
        }
    }
    // Phones play sideways (tablets turn as they like), without the status and navigation bars.
    val activity = context as? android.app.Activity
    val tablet = !tv && isTablet()
    val view = androidx.compose.ui.platform.LocalView.current
    DisposableEffect(Unit) {
        if (!tv && !tablet) activity?.requestedOrientation = android.content.pm.ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        val bars = if (tv) null else activity?.window?.let { androidx.core.view.WindowCompat.getInsetsController(it, view) }
        bars?.systemBarsBehavior = androidx.core.view.WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        bars?.hide(androidx.core.view.WindowInsetsCompat.Type.systemBars())
        onDispose {
            bars?.show(androidx.core.view.WindowInsetsCompat.Type.systemBars())
            if (!tv && !tablet) activity?.requestedOrientation = android.content.pm.ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        }
    }

    BackHandler {
        when {
            menu != null -> menu = null
            tv && controls && failed == null -> controls = false
            else -> close()
        }
    }

    fun show() { controls = true; touched = System.currentTimeMillis() }
    fun seekBy(ms: Long) {
        if (castIndex != null) {
            val d = duration.takeIf { it > 0 } ?: Long.MAX_VALUE
            position = (position + ms).coerceIn(0L, maxOf(0L, d - 1000))
            Cast.seekTo(position)
            show()
            return
        }
        val d = player.duration.takeIf { it > 0 && it != C.TIME_UNSET } ?: Long.MAX_VALUE
        player.seekTo((player.currentPosition + ms).coerceIn(0L, maxOf(0L, d - 1000)))
        position = player.currentPosition
        show()
    }
    fun togglePause() {
        if (castIndex != null) { Cast.togglePause(); show(); return }
        if (player.isPlaying) player.pause() else { if (player.playbackState == Player.STATE_ENDED) player.seekTo(0); player.play() }; show()
    }

    Box(Modifier.fillMaxSize().background(Color.Black)
        // Focus stays inside the player (the pages under it can't be reached with the remote).
        .focusProperties { exit = { FocusRequester.Cancel } }
        .focusGroup()
        .focusRequester(root)
        .onPreviewKeyEvent { e ->
            if (e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
            val k = e.nativeKeyEvent
            touched = System.currentTimeMillis()
            when (k.keyCode) {
                KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, KeyEvent.KEYCODE_MEDIA_PLAY, KeyEvent.KEYCODE_MEDIA_PAUSE -> { togglePause(); true }
                KeyEvent.KEYCODE_MEDIA_FAST_FORWARD -> { seekBy(30_000); true }
                KeyEvent.KEYCODE_MEDIA_REWIND -> { seekBy(-30_000); true }
                KeyEvent.KEYCODE_MEDIA_NEXT -> { if (player.hasNextMediaItem()) player.seekToNextMediaItem(); true }
                else -> {
                    // Controls hidden: Left/Right seek straight away, select pauses, Up/Down show the controls.
                    if (controls || menu != null || failed != null) return@onPreviewKeyEvent false
                    when (k.keyCode) {
                        KeyEvent.KEYCODE_DPAD_LEFT -> { seekBy(-10_000); true }
                        KeyEvent.KEYCODE_DPAD_RIGHT -> { seekBy(10_000); true }
                        KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER -> { togglePause(); true }
                        KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN -> { show(); true }
                        else -> false
                    }
                }
            }
        }
        .focusable()
        // A tap (phones) shows or hides the controls; not a clickable, which would be one more stop for the remote.
        .pointerInput(Unit) { detectTapGestures { if (controls) controls = false else show() } }) {
        AndroidView(factory = { c ->
            PlayerView(c).apply {
                useController = false
                keepScreenOn = true
                resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
                setShutterBackgroundColor(android.graphics.Color.BLACK)
                isFocusable = false
                this.player = player
            }
        }, update = { it.player = player }, onRelease = { if (it.player === player) it.player = null }, modifier = Modifier.fillMaxSize())
        // Casting: the poster and where it's playing, instead of the (stopped) picture.
        if (castIndex != null) Column(Modifier.align(Alignment.Center).padding(24.dp),
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
            play.item.poster?.let { poster ->
                coil.compose.AsyncImage(poster, null, modifier = Modifier.height(180.dp).clip(RoundedCornerShape(10.dp)))
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Filled.Cast, null, tint = Theme.accent, modifier = Modifier.size(20.dp))
                Label("Playing on ${Cast.deviceName ?: "the TV"}", size = 15.sp, weight = FontWeight.SemiBold)
            }
            if (Cast.status.isNotEmpty() && Cast.status != "Playing") Label(Cast.status, size = 13.sp, color = Theme.muted)
        }
        // 3.40: picture in picture shows only the film.
        val pip = !tv && PhoneUi.inPip

        if (loading && failed == null && !pip) Box(Modifier.align(Alignment.Center)) { Spinner(44.dp) }

        val ep = episode
        val subtitle = ep?.let { "${it.label} · ${it.title}" }
        if (!pip && (controls || failed != null)) {
            // Title at the top, controls at the bottom, over a shade.
            Box(Modifier.fillMaxWidth().align(Alignment.TopStart).background(Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.75f), Color.Transparent)))
                .padding(horizontal = if (tv) 48.dp else 20.dp, vertical = if (tv) 28.dp else 14.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    if (!tv) RoundButton(Icons.Filled.ArrowBack, "Close", fill = Color.White.copy(alpha = 0.2f)) { close() }
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Label(play.title, size = if (tv) 24.sp else 17.sp, weight = FontWeight.Bold, translate = false)
                        if (subtitle != null) Label(subtitle, size = if (tv) 16.sp else 13.sp, color = Theme.soft, translate = false)
                        // 3.6: picture and sound, as the player reports them.
                        if (info.isNotEmpty()) Row(Modifier.padding(top = 2.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            info.forEach { InfoChip(it, tv) }
                        }
                    }
                    // 3.40 (phones): play on a Chromecast, and picture in picture (not while casting).
                    if (!tv && (Cast.connected || (Cast.ready && Cast.routes.isNotEmpty())))
                        RoundButton(Icons.Filled.Cast, "Cast", fill = if (Cast.connected) Theme.accent else Color.White.copy(alpha = 0.2f)) {
                            PhoneUi.castPicker = true
                        }
                    val activity = LocalContext.current as? MainActivity
                    if (!tv && castIndex == null && activity != null && android.os.Build.VERSION.SDK_INT >= 26)
                        RoundButton(Icons.Filled.PictureInPictureAlt, "Picture in picture") { controls = false; activity.enterPip() }
                }
            }
        }
        failed?.let { message ->
            Column(Modifier.align(Alignment.Center).padding(32.dp).clip(RoundedCornerShape(14.dp)).background(Theme.card).padding(24.dp).widthIn(max = 480.dp),
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Label(message, size = 16.sp, maxLines = 4, align = androidx.compose.ui.text.style.TextAlign.Center)
                val closeButton = remember { FocusRequester() }
                LaunchedEffect(Unit) { delay(50); runCatching { closeButton.requestFocus() } }
                TvButton(onClick = { close() }, background = Theme.raised, modifier = Modifier.focusRequester(closeButton)) { focused ->
                    Label("Close", size = 15.sp, weight = FontWeight.SemiBold, color = if (focused) Theme.bg else Theme.text,
                        modifier = Modifier.padding(horizontal = 22.dp, vertical = 10.dp))
                }
            }
        }
        if (controls && failed == null && !pip) {
            Column(Modifier.fillMaxWidth().align(Alignment.BottomStart)
                .background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.85f))))
                .padding(horizontal = if (tv) 48.dp else 20.dp).padding(top = 40.dp, bottom = if (tv) 32.dp else 16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)) {
                SeekBar(position, buffered, duration, tv, bar, onSeekBy = { seekBy(it) }, onSeekTo = { if (castIndex != null) Cast.seekTo(it) else player.seekTo(it); position = it; show() },
                    onSelect = { togglePause() })
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Label(vodClock(position), size = 14.sp, color = Theme.soft)
                    Label(if (duration > 0) "/ ${vodClock(duration)}" else "", size = 14.sp, color = Theme.muted)
                    if (duration > 0) Label("Ends at ${clockTime(System.currentTimeMillis() + duration - position)}", size = 13.sp, color = Theme.muted)
                    Spacer(Modifier.weight(1f))
                    ControlButton(Icons.Filled.Replay10, "Back 10 seconds") { seekBy(-10_000) }
                    ControlButton(if (playing) Icons.Filled.Pause else Icons.Filled.PlayArrow, if (playing) "Pause" else "Play") { togglePause() }
                    ControlButton(Icons.Filled.Forward10, "Forward 10 seconds") { seekBy(10_000) }
                    val audio = remember(tracksVersion) { choices(player, C.TRACK_TYPE_AUDIO) }
                    val text = remember(tracksVersion) { choices(player, C.TRACK_TYPE_TEXT) }
                    if (audio.size > 1 && castIndex == null) ControlButton(Icons.Filled.Audiotrack, "Audio") { menu = C.TRACK_TYPE_AUDIO; show() }
                    if (text.isNotEmpty() && castIndex == null) ControlButton(Icons.Filled.Subtitles, "Subtitles") { menu = C.TRACK_TYPE_TEXT; show() }
                    if (hasNext) ControlButton(Icons.Filled.SkipNext, "Next episode") {
                        episode?.let { prev -> val d = maxOf(duration, 1L); vod.progress.save(play, prev, d, d) }
                        val ci = castIndex
                        if (ci != null) castItem(ci + 1, 0L) else player.seekToNextMediaItem()
                        show()
                    }
                }
            }
        }
        if (!tv && PhoneUi.castPicker) CastPicker { PhoneUi.castPicker = false }
        if (castIndex == null && !pip) menu?.let { type ->
            val list = remember(tracksVersion, type) { choices(player, type) }
            Column(Modifier.align(Alignment.CenterEnd).padding(if (tv) 48.dp else 16.dp).width(if (tv) 320.dp else 260.dp)
                .clip(RoundedCornerShape(14.dp)).background(Theme.card.copy(alpha = 0.96f)).padding(10.dp)
                .heightIn(max = 420.dp).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Label(if (type == C.TRACK_TYPE_AUDIO) "AUDIO" else "SUBTITLES", size = 12.sp, weight = FontWeight.SemiBold, color = Theme.muted,
                    modifier = Modifier.padding(start = 10.dp, top = 4.dp, bottom = 4.dp))
                list.forEachIndexed { i, choice ->
                    TvButton(onClick = { choice.pick(); menu = null; show() }, selected = choice.selected,
                        modifier = Modifier.fillMaxWidth().then(if (i == 0) Modifier.focusRequester(firstChoice) else Modifier)) { focused ->
                        Row(Modifier.padding(horizontal = 10.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Label(choice.label, size = 15.sp, color = if (focused) Theme.bg else Theme.text, modifier = Modifier.weight(1f))
                            if (choice.selected) Icon(Icons.Filled.Check, null, tint = if (focused) Theme.bg else Theme.accent, modifier = Modifier.size(18.dp))
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun InfoChip(text: String, tv: Boolean) {
    Box(Modifier.clip(RoundedCornerShape(6.dp)).background(Color.White.copy(alpha = 0.16f)).padding(horizontal = 8.dp, vertical = 3.dp)) {
        Label(text, size = if (tv) 13.sp else 11.sp, weight = FontWeight.Bold, color = Color.White)
    }
}

@Composable
private fun ControlButton(icon: ImageVector, description: String, onClick: () -> Unit) {
    TvButton(onClick = onClick, shape = RoundedCornerShape(24.dp), background = Color.White.copy(alpha = 0.14f)) { focused ->
        Box(Modifier.size(44.dp), contentAlignment = Alignment.Center) {
            Icon(icon, description, tint = if (focused) Theme.bg else Color.White, modifier = Modifier.size(24.dp))
        }
    }
}

/**
 * Where the film is. TVs: focus it and press Left/Right to go back or forward 10 seconds (30 while held), select to
 * pause. Phones: drag it.
 */
@Composable
private fun SeekBar(position: Long, buffered: Long, duration: Long, tv: Boolean, focus: FocusRequester,
                    onSeekBy: (Long) -> Unit, onSeekTo: (Long) -> Unit, onSelect: () -> Unit) {
    val fraction = if (duration > 0) (position.toFloat() / duration).coerceIn(0f, 1f) else 0f
    val loaded = if (duration > 0) (buffered.toFloat() / duration).coerceIn(0f, 1f) else 0f
    if (!tv) {
        var dragging by remember { mutableStateOf<Float?>(null) }
        androidx.compose.material3.Slider(
            value = dragging ?: fraction,
            onValueChange = { dragging = it },
            onValueChangeFinished = { dragging?.let { onSeekTo((it * duration).toLong()) }; dragging = null },
            enabled = duration > 0,
            colors = androidx.compose.material3.SliderDefaults.colors(thumbColor = Theme.accent, activeTrackColor = Theme.accent,
                inactiveTrackColor = Color.White.copy(alpha = 0.25f)),
            modifier = Modifier.fillMaxWidth().height(28.dp))
        return
    }
    var focused by remember { mutableStateOf(false) }
    Box(Modifier.fillMaxWidth().height(22.dp).focusRequester(focus).onFocusChanged { focused = it.isFocused }
        .onKeyEvent { e ->
            if (e.type != KeyEventType.KeyDown) return@onKeyEvent false
            val k = e.nativeKeyEvent
            when (k.keyCode) {
                KeyEvent.KEYCODE_DPAD_LEFT -> { onSeekBy(if (k.repeatCount > 2) -30_000 else -10_000); true }
                KeyEvent.KEYCODE_DPAD_RIGHT -> { onSeekBy(if (k.repeatCount > 2) 30_000 else 10_000); true }
                KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER -> { onSelect(); true }
                else -> false
            }
        }.focusable(), contentAlignment = Alignment.CenterStart) {
        val h = if (focused) 8.dp else 5.dp
        Box(Modifier.fillMaxWidth().height(h).clip(RoundedCornerShape(4.dp)).background(Color.White.copy(alpha = 0.2f)))
        Box(Modifier.fillMaxWidth(loaded).height(h).clip(RoundedCornerShape(4.dp)).background(Color.White.copy(alpha = 0.35f)))
        Box(Modifier.fillMaxWidth(fraction).height(h).clip(RoundedCornerShape(4.dp)).background(Theme.accent))
        if (focused) BoxWithConstraints(Modifier.fillMaxWidth()) {
            Box(Modifier.offset(x = (maxWidth - 18.dp) * fraction).size(18.dp).clip(RoundedCornerShape(9.dp)).background(Color.White))
        }
    }
}
