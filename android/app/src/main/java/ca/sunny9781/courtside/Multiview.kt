@file:kotlin.OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)

package ca.sunny9781.courtside

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.activity.compose.BackHandler
import androidx.annotation.OptIn
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.runtime.*
import androidx.compose.runtime.snapshots.SnapshotStateMap
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.C
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import androidx.tv.material3.Icon
import kotlinx.coroutines.delay

/**
 * A multiview tile's own player (2.30): a second ExoPlayer, separate from Playback, made when the tile opens and
 * released when it closes. TS only (no HLS fallback). Same rules as normal playback: a picture frozen for 10 s is
 * reopened (FreezeWatch), and a stream that had shown a picture and drops is opened again (every 3 s, up to 2 min).
 * Its trouble never touches the other tile. Stream addresses are never logged (they hold the login).
 */
@OptIn(UnstableApi::class)
class TilePlayer(private val context: Context, private val name: String) {
    var player by mutableStateOf<ExoPlayer?>(null)
        private set
    var status by mutableStateOf(Playback.Status.IDLE)
        private set
    var resolution by mutableStateOf("")
        private set
    /** The stream has shown its first picture since it was last opened. */
    var hasPicture by mutableStateOf(false)
        private set
    private var url: String? = null
    private var label = ""
    /** The stream has shown a picture at some point (a drop after that reopens it instead of failing). */
    private var everPicture = false
    private var volume = 0f
    private val freeze = FreezeWatch()
    private val handler = Handler(Looper.getMainLooper())
    private var pending: Runnable? = null
    private var droppedSince = 0L
    private var lastReconnect = 0L
    private val poller = object : Runnable {
        override fun run() {
            poll()
            if (player != null) handler.postDelayed(this, 500)
        }
    }

    val isOpen: Boolean get() = url != null

    fun setVolume(v: Float) {
        volume = v
        player?.volume = v
    }

    /** Plays a stream in this tile. One already open is fully closed first, then the new one opens a moment later. */
    fun open(url: String, label: String) {
        val had = this.url != null || (player?.mediaItemCount ?: 0) > 0
        cancelPending()
        if (had) closeStream()
        this.url = url
        this.label = label
        everPicture = false
        hasPicture = false
        resolution = ""
        droppedSince = 0L
        freeze.reset()
        status = Playback.Status.OPENING
        ConnLog.add("Multiview: opened $name ($label)")
        later(if (had) 600L else 0L) { load(url) }
    }

    /** Stops the stream and releases the player completely. */
    fun close() {
        cancelPending()
        if (url != null) ConnLog.add("Multiview: closed $name")
        closeStream()
        url = null
        status = Playback.Status.IDLE
        hasPicture = false
        resolution = ""
        handler.removeCallbacks(poller)
        player?.release()
        player = null
    }

    private fun cancelPending() {
        pending?.let { handler.removeCallbacks(it) }
        pending = null
    }

    private fun later(delayMs: Long, action: () -> Unit) {
        cancelPending()
        val run = Runnable { pending = null; action() }
        pending = run
        if (delayMs <= 0) run.run() else handler.postDelayed(run, delayMs)
    }

    private fun closeStream() {
        player?.let { it.stop(); it.clearMediaItems() }
    }

    private fun load(url: String) {
        if (this.url != url) return
        val p = player ?: build().also {
            player = it
            handler.removeCallbacks(poller)
            handler.postDelayed(poller, 500)
        }
        p.volume = volume
        hasPicture = false
        p.setMediaSource(Playback.source(url))
        p.prepare()
        p.playWhenReady = true
    }

    /** Closes the stream, waits a moment so the provider sees it gone, and opens the same one again. */
    private fun reopen(delayMs: Long, why: String) {
        val u = url ?: return
        ConnLog.add("Multiview: $name $why, opening it again")
        closeStream()
        later(delayMs) { load(u) }
    }

    private fun build(): ExoPlayer {
        val bufferMs = Prefs.bufferMs(context)
        val load = DefaultLoadControl.Builder()
            .setBufferDurationsMs(maxOf(bufferMs, 2500), maxOf(bufferMs * 4, 15_000), bufferMs, bufferMs)
            .build()
        return ExoPlayer.Builder(context, FreshDecoderRenderers(context)).setLoadControl(load).build().apply {
            videoChangeFrameRateStrategy = C.VIDEO_CHANGE_FRAME_RATE_STRATEGY_OFF
            addListener(object : Player.Listener {
                override fun onPlaybackStateChanged(state: Int) = refreshStatus()
                override fun onIsPlayingChanged(isPlaying: Boolean) = refreshStatus()
                override fun onRenderedFirstFrame() {
                    hasPicture = true
                    everPicture = true
                }
                override fun onVideoSizeChanged(size: VideoSize) {
                    if (size.height > 0) resolution = Playback.label(size.height)
                }
                override fun onPlayerError(error: PlaybackException) {
                    ConnLog.add("Multiview: $name stream error: ${error.errorCodeName}")
                    status = if (reconnectAfterDrop()) Playback.Status.BUFFERING else Playback.Status.FAILED
                }
            })
        }
    }

    /** Like Playback: a stream that had shown a picture and dropped is opened again (every 3 s, up to 2 minutes). */
    private fun reconnectAfterDrop(): Boolean {
        if (!everPicture || url == null) return false
        val now = System.currentTimeMillis()
        if (droppedSince == 0L) droppedSince = now
        if (now - droppedSince >= 120_000) return false
        if (pending != null) return true
        val wait = maxOf(0L, 3000 - (now - lastReconnect))
        lastReconnect = now + wait
        reopen(wait, "dropped")
        return true
    }

    private fun refreshStatus() {
        val p = player ?: return
        status = when (p.playbackState) {
            Player.STATE_BUFFERING -> if (status == Playback.Status.OPENING) Playback.Status.OPENING else Playback.Status.BUFFERING
            Player.STATE_READY -> if (p.playWhenReady) { droppedSince = 0L; Playback.Status.PLAYING } else Playback.Status.PAUSED
            Player.STATE_ENDED -> if (reconnectAfterDrop()) Playback.Status.BUFFERING else Playback.Status.ENDED
            else -> if (url == null) Playback.Status.IDLE else status
        }
    }

    private fun poll() {
        val p = player ?: return
        if (url == null || pending != null) return
        val watching = hasPicture && p.playWhenReady &&
            (status == Playback.Status.PLAYING || status == Playback.Status.BUFFERING || status == Playback.Status.OPENING)
        if (freeze.check(p.currentPosition.toDouble(), watching) == FreezeWatch.Action.RESTART) reopen(400, "froze")
    }
}

// MARK: Screen

/** Multiview's left panel: a tile's options, or the browser for a new tile (`target` null) or a replacement. */
private sealed class MvPanel {
    data class TileOptions(val index: Int) : MvPanel()
    data class Browse(val target: Int?) : MvPanel()
}

private const val ADD_FOCUS = 100

/**
 * Multiview (2.30; up to four tiles since 3.9): two side by side, three or four in a 2×2 grid, over everything.
 * Arrows move focus (orange outline); Select moves the sound there (and, with "Make big", makes it the big tile);
 * hold Select opens the tile's panel (streams, replace, add, remove); Add stream under the tiles browses live games
 * and channels for a new tile; Back leaves, keeping the tile with sound as the normal full-screen stream. Slot 0's
 * video is the shell's main video view, placed at `model.tileBounds`; the other players have their own views here.
 */
@Composable
fun MultiviewScreen(model: AppModel) {
    val tiles = model.tiles
    if (tiles.size < 2) return
    var focused by remember { mutableIntStateOf(0) }
    var panel by remember { mutableStateOf<MvPanel?>(null) }
    // Holding select asks for the panel; it opens once select is let go, so the tile sees the release (and the
    // panel's first row doesn't get the rest of the press).
    var panelWanted by remember { mutableStateOf<Int?>(null) }
    val tileFocus = remember { List(AppModel.MAX_TILES) { FocusRequester() } }
    val addFocus = remember { FocusRequester() }
    /** Where each of multiview's own players' video goes (by slot), measured like slot 0's `model.tileBounds`. */
    val slotBounds = remember { mutableStateMapOf<Int, Rect>() }
    BackHandler(enabled = panel == null) { model.leaveMultiview() }
    LaunchedEffect(panel) {
        if (panel == null) {
            delay(50)
            runCatching {
                if (focused == ADD_FOCUS) addFocus.requestFocus()
                else tileFocus[focused.coerceIn(0, model.tiles.size - 1)].requestFocus()
            }
        }
    }
    // Remember the quality each tile really plays at (slot 0 is recorded by the shell, like normal playback).
    for (t in tiles) if (t.slot != 0) key(t.slot) {
        val res = model.slotResolution(t.slot)
        LaunchedEffect(res, t.item.channel.id) { model.recordQuality(t.item.channel.id, res) }
    }
    val hasSlot0 = tiles.any { it.slot == 0 }
    LaunchedEffect(hasSlot0) { if (!hasSlot0) model.tileBounds = null }

    Box(Modifier.fillMaxSize().onPreviewKeyEvent { e ->
        val k = e.nativeKeyEvent
        if (k.action == android.view.KeyEvent.ACTION_UP && k.keyCode in SELECT_KEYCODES) {
            panelWanted?.let { panel = MvPanel.TileOptions(it); panelWanted = null }
        }
        false
    }.focusProperties { exit = { FocusRequester.Cancel } }.focusGroup()) {
        // Each own player's video: one view that stays put (a new one would mean a new surface and a fresh decoder, a
        // moment of black), placed over its tile, or full screen while leaving with it (2.98) over the main player
        // opening the same stream, until that takes over.
        val density = LocalDensity.current
        val keptSlot = tiles.getOrNull(model.soundTile)?.slot
        model.tilePlayers.forEachIndexed { n, player ->
            val slot = n + 1
            val b = slotBounds[slot]
            val used = tiles.any { it.slot == slot }
            TileVideo(player, when {
                model.handingOver -> if (slot == keptSlot) Modifier.fillMaxSize() else Modifier.size(0.dp)
                used && b != null -> with(density) {
                    Modifier.offset { IntOffset(b.left.toInt(), b.top.toInt()) }.size(b.width.toDp(), b.height.toDp())
                }
                else -> Modifier.size(0.dp)
            })
        }
        // 3.14 (Sunny): as much screen as possible for the streams: no title bar or key hints, a few dp around and
        // between the tiles, each tile's channel and quality on the video itself.
        if (!model.handingOver) BoxWithConstraints(Modifier.fillMaxSize().padding(4.dp)) {
            val rects = tileFrames(tiles.size, model.bigTile, maxWidth, maxHeight, gap = 4.dp, caption = 0.dp)
            tiles.forEachIndexed { i, tile ->
                val r = rects.getOrNull(i) ?: return@forEachIndexed
                key(tile.slot) {
                    TileView(model, i, tile, r.w, tileFocus[i], canFocus = panel == null,
                        modifier = Modifier.offset(r.x, r.y),
                        onVideoBounds = { if (tile.slot == 0) { if (model.tileBounds != it) model.tileBounds = it } else if (slotBounds[tile.slot] != it) slotBounds[tile.slot] = it },
                        onFocus = { focused = i }, onClick = { model.tileSelected(i) },
                        onHold = { panelWanted = i })
                }
            }
            val blocked = model.addTileBlocked
            val onAdd: () -> Unit = {
                if (blocked != null) model.notice = blocked
                else if (!model.addingTile) panel = MvPanel.Browse(null)
            }
            if (tiles.size == 3 && rects.size == 4) {
                // Three tiles: the empty fourth cell is the Add stream button.
                val r = rects[3]
                TvButton(onClick = onAdd, onFocus = { focused = ADD_FOCUS }, shape = RoundedCornerShape(4.dp),
                    focusedFill = Theme.raised,
                    modifier = Modifier.offset(r.x, r.y).size(r.w, r.w * 9f / 16f).focusRequester(addFocus)
                        .focusProperties { canFocus = panel == null }) { f ->
                    Box(Modifier.fillMaxSize().border(if (f) 3.dp else 1.dp, if (f) Theme.accent else Theme.border,
                        RoundedCornerShape(4.dp)), contentAlignment = Alignment.Center) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            val color = if (blocked == null) Theme.text else Theme.muted
                            Icon(Icons.Filled.Add, null, tint = color, modifier = Modifier.size(20.dp))
                            Label(if (model.addingTile) "Adding…" else blocked ?: "Add stream", size = 14.sp,
                                weight = FontWeight.SemiBold, color = color)
                        }
                    }
                }
            } else if (tiles.size < AppModel.MAX_TILES) {
                // A small pill floating at the bottom (below side-by-side tiles, or over the seam of a big layout).
                TvButton(onClick = onAdd, onFocus = { focused = ADD_FOCUS }, shape = RoundedCornerShape(16.dp),
                    background = Color.Black.copy(alpha = 0.7f),
                    modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 8.dp).focusRequester(addFocus)
                        .focusProperties { canFocus = panel == null }) { f ->
                    Row(Modifier.padding(horizontal = 14.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        val color = if (f) Theme.bg else if (blocked == null) Theme.text else Theme.muted
                        Icon(Icons.Filled.Add, null, tint = color, modifier = Modifier.size(14.dp))
                        Label(if (model.addingTile) "Adding…" else "Add stream", size = 12.sp, weight = FontWeight.SemiBold, color = color)
                    }
                }
            }
        }
        if (!model.handingOver) panel?.let { p ->
            key(p) { TilePanel(model, p, open = { panel = it }, close = { panel = null }) }
        }
    }
}

private class TileRect(val x: Dp, val y: Dp, val w: Dp)

/**
 * Where each tile goes (its video, 16:9, with a caption under it), like Shared/Multiview.swift `frames`: same size, two
 * side by side or three/four in a 2×2 grid (with three, a fourth rectangle for the empty cell); big: the big tile on
 * its own and the others in a column beside it.
 */
private fun tileFrames(n: Int, big: Int?, W: Dp, H: Dp, gap: Dp, caption: Dp): List<TileRect> {
    if (n <= 0) return emptyList()
    fun fit(w: Dp, h: Dp): Dp = maxOf(40.dp, minOf(w, (h - caption) * 16f / 9f))
    fun tall(w: Dp): Dp = w * 9f / 16f + caption
    if (big != null && n > 1 && big < n) {
        if (n == 2) {
            val room = W - gap
            var b = room * 0.69f
            var sm = room * 0.31f
            val f = minOf(1f, ((H - caption) * 16f / 9f) / b)
            b *= f; sm *= f
            val x0 = (W - b - gap - sm) / 2
            val bigRect = TileRect(if (big == 0) x0 else x0 + sm + gap, (H - tall(b)) / 2, b)
            val smallRect = TileRect(if (big == 0) x0 + b + gap else x0, (H - tall(sm)) / 2, sm)
            return if (big == 0) listOf(bigRect, smallRect) else listOf(smallRect, bigRect)
        }
        val k = n - 1
        val sm = maxOf(40.dp, minOf(W * 0.3f, ((H - gap * (k - 1)) / k - caption) * 16f / 9f))
        val b = fit(W - gap - sm, H)
        val x0 = (W - b - gap - sm) / 2
        val column = tall(sm) * k + gap * (k - 1)
        var y = (H - column) / 2
        return (0 until n).map { i ->
            if (i == big) TileRect(x0, (H - tall(b)) / 2, b)
            else TileRect(x0 + b + gap, y, sm).also { y += tall(sm) + gap }
        }
    }
    if (n <= 2) {
        val w = fit((W - gap * (n - 1)) / n, H)
        val x0 = (W - w * n - gap * (n - 1)) / 2
        return (0 until n).map { TileRect(x0 + (w + gap) * it, (H - tall(w)) / 2, w) }
    }
    val w = fit((W - gap) / 2, (H - gap) / 2)
    val x0 = (W - w * 2 - gap) / 2
    val y0 = (H - tall(w) * 2 - gap) / 2
    return (0 until 4).map { i -> TileRect(x0 + (w + gap) * (i % 2), y0 + (tall(w) + gap) * (i / 2), w) }
}

private val SELECT_KEYCODES = setOf(android.view.KeyEvent.KEYCODE_DPAD_CENTER, android.view.KeyEvent.KEYCODE_ENTER,
    android.view.KeyEvent.KEYCODE_NUMPAD_ENTER, android.view.KeyEvent.KEYCODE_BUTTON_A)

@Composable
private fun TileView(model: AppModel, i: Int, tile: AppModel.Tile, width: Dp, focus: FocusRequester, canFocus: Boolean,
                     modifier: Modifier, onVideoBounds: (Rect) -> Unit,
                     onFocus: () -> Unit, onClick: () -> Unit, onHold: () -> Unit) {
    val shape = RoundedCornerShape(4.dp)
    val channel = tile.item.channel
    val status = model.slotStatus(tile.slot)
    val resolution = model.slotResolution(tile.slot)
    val sound = model.soundTile == i
    // See-through (focusedFill transparent): the tile's video is drawn underneath, edge to edge; the focus outline and
    // the chips are drawn over it.
    TvButton(onClick = onClick, onFocus = onFocus, onLongClick = onHold, focusedFill = Color.Transparent, shape = shape,
        modifier = modifier.width(width).aspectRatio(16f / 9f).focusRequester(focus)
            .focusProperties { this.canFocus = canFocus }) { focused ->
        Box(Modifier.fillMaxSize()) {
            // Every tile's video is drawn underneath, at these bounds: slot 0's by the shell, the others' by MultiviewScreen.
            Box(Modifier.fillMaxSize().onGloballyPositioned { onVideoBounds(it.boundsInRoot()) })
            val message = when (status) {
                Playback.Status.OPENING -> "Opening…"
                Playback.Status.BUFFERING -> "Buffering…"
                Playback.Status.FAILED -> "This stream couldn't be opened"
                Playback.Status.ENDED -> "The stream stopped"
                else -> null
            }
            if (message != null) Box(Modifier.align(Alignment.Center).clip(RoundedCornerShape(8.dp))
                .background(Color.Black.copy(alpha = 0.6f)).padding(horizontal = 10.dp, vertical = 5.dp)) {
                Label(message, size = 12.sp, color = Theme.soft)
            }
            ScoreChip(model, tile, Modifier.align(Alignment.TopStart).padding(6.dp))
            Box(Modifier.align(Alignment.TopEnd).padding(6.dp).clip(RoundedCornerShape(8.dp))
                .background(Color.Black.copy(alpha = 0.7f)).padding(4.dp)) {
                Icon(if (sound) Icons.Filled.VolumeUp else Icons.Filled.VolumeOff, if (sound) "Sound" else "Muted",
                    tint = if (sound) Theme.accent else Theme.muted, modifier = Modifier.size(14.dp))
            }
            // The channel and its quality (was a line under the tile).
            Row(Modifier.align(Alignment.BottomStart).padding(6.dp).clip(RoundedCornerShape(8.dp))
                .background(Color.Black.copy(alpha = 0.7f)).padding(horizontal = 8.dp, vertical = 3.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                ReliabilityDot(channel.id, bare = true)
                Label(channel.name, size = 11.sp, weight = FontWeight.SemiBold, color = Theme.soft,
                    modifier = Modifier.weight(1f, fill = false), translate = false)
                val quality = resolution.ifEmpty { model.measuredQuality[channel.id] ?: "" }
                if (quality.isNotEmpty()) Badge(quality)
            }
            if (focused) Box(Modifier.fillMaxSize().border(3.dp, Theme.accent, shape))
        }
    }
}

/** A tile's video on one of multiview's own players: its own view (a real video surface, like the main player). */
@Composable
private fun TileVideo(tile: TilePlayer, modifier: Modifier) {
    AndroidView(
        factory = { ctx ->
            (android.view.LayoutInflater.from(ctx).inflate(R.layout.player_surface, null) as PlayerView).apply {
                useController = false
                resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
                setShutterBackgroundColor(android.graphics.Color.BLACK)
                isFocusable = false
                // Above the main video's surface where they overlap (leaving with this tile, 2.98).
                (videoSurfaceView as? android.view.SurfaceView)?.setZOrderMediaOverlay(true)
                player = tile.player
            }
        },
        update = { view -> val p = tile.player; if (view.player !== p) view.player = p },
        onRelease = { view -> view.player = null },
        modifier = modifier.background(Color.Black)
    )
}

/** "BOS 54 – 61 NYK · Q3 4:12" (status in orange), the event's name, or the channel's name for a channel with no game. */
@Composable
private fun ScoreChip(model: AppModel, tile: AppModel.Tile, modifier: Modifier) {
    val game = tile.gameId?.let { id -> model.game(id) }
    Row(modifier.clip(RoundedCornerShape(8.dp)).background(Color.Black.copy(alpha = 0.7f))
        .padding(horizontal = 8.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        if (game == null || game.isChannel) {
            Label(tile.item.channel.name, size = 12.sp, weight = FontWeight.SemiBold, translate = false)
        } else {
            Label(scoreLine(game), size = 12.sp, weight = FontWeight.Bold)
            Label(gameStatus(game), size = 11.sp, weight = FontWeight.SemiBold, color = Theme.accent)
        }
    }
}

private fun scoreLine(game: Game): String = when {
    game.isEvent && !game.hasSides -> game.eventTitle
    game.state == GameState.UPCOMING || game.away.score.isEmpty() -> "${game.away.abbr} at ${game.home.abbr}"
    else -> "${game.away.abbr} ${game.away.score} – ${game.home.score} ${game.home.abbr}"
}

private fun gameStatus(game: Game): String = when (game.state) {
    GameState.LIVE -> game.statusText.ifEmpty { "LIVE" }
    GameState.UPCOMING -> startText(game)
    GameState.FINISHED -> cardHeader(game)
}

/**
 * Multiview's left panel. A tile's options: the game and its score, its streams (4K left out; the one playing
 * marked), Replace with… (the browser), Add another stream… and Remove tile. The browser (Add stream, Replace with…,
 * 3.9): live games by sport, favourite channels, and the guide's categories (select one for its channels). Back goes
 * up a level: a category → the browser → the tile's options (when replacing) → closed.
 */
@Composable
private fun TilePanel(model: AppModel, panel: MvPanel, open: (MvPanel) -> Unit, close: () -> Unit, phone: Boolean = false) {
    var category by remember { mutableStateOf<ChannelCategory?>(null) }
    val target = when (panel) { is MvPanel.TileOptions -> panel.index; is MvPanel.Browse -> panel.target }
    val tile = target?.let { model.tiles.getOrNull(it) }
    if (target != null && tile == null) { LaunchedEffect(Unit) { close() }; return }
    BackHandler {
        when {
            category != null -> category = null
            panel is MvPanel.Browse && target != null -> open(MvPanel.TileOptions(target))
            else -> close()
        }
    }
    val first = remember { FocusRequester() }
    LaunchedEffect(category) { delay(50); runCatching { first.requestFocus() } }
    val game = tile?.gameId?.let { id -> model.game(id) }
    val playingIds = model.tiles.map { it.item.channel.id }.toSet()
    fun place(gameId: String?, channel: Channel?) { close(); model.placeTile(target, gameId, channel) }
    // Phones and tablets (3.40): the whole screen, inside the notch and the gesture bar.
    Box((if (phone) Modifier.fillMaxSize().background(Theme.sidebar).windowInsetsPadding(WindowInsets.safeDrawing)
        else Modifier.fillMaxHeight().width(320.dp)).background(Theme.sidebar)) {
        LazyColumn(Modifier.fillMaxSize().focusGroup(), contentPadding = PaddingValues(12.dp),
            verticalArrangement = Arrangement.spacedBy(3.dp)) {
            var firstRow = true
            fun firstMod(): Modifier = if (firstRow) { firstRow = false; Modifier.focusRequester(first) } else Modifier
            fun heading(key: String, text: String) = item(key = key) {
                Label(text.uppercase(), size = 10.sp, weight = FontWeight.Bold, color = Theme.muted,
                    modifier = Modifier.padding(start = 10.dp, top = 8.dp, bottom = 2.dp))
            }
            item(key = "title") {
                Column(Modifier.padding(start = 10.dp, bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    when {
                        panel is MvPanel.Browse && target == null ->
                            Label("Add a stream", size = 15.sp, weight = FontWeight.Bold)
                        panel is MvPanel.Browse -> {
                            Label("TILE ${target!! + 1}", size = 10.sp, weight = FontWeight.Bold, color = Theme.muted)
                            Label("Replace with…", size = 15.sp, weight = FontWeight.Bold)
                        }
                        else -> {
                            Label("TILE ${target!! + 1}", size = 10.sp, weight = FontWeight.Bold, color = Theme.muted)
                            Label(game?.takeIf { !it.isChannel }?.title ?: tile!!.item.channel.name, size = 15.sp, weight = FontWeight.Bold, maxLines = 2, translate = false)
                            if (game != null && !game.isChannel) Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                Label(scoreLine(game), size = 12.sp, color = Theme.soft)
                                Label(gameStatus(game), size = 12.sp, weight = FontWeight.SemiBold, color = Theme.accent)
                            }
                        }
                    }
                }
            }
            if (panel is MvPanel.TileOptions && tile != null) {
                val playing = tile.item.channel.id
                val streams = tile.gameId?.let { model.tileStreams(it) } ?: emptyList()
                if (streams.isNotEmpty()) heading("sh", "Streams")
                for (m in streams) {
                    val mod = firstMod()
                    item(key = "s:${m.channel.id}") {
                        val quality = model.measuredQuality[m.channel.id] ?: m.quality
                        PanelRow(mod, m.channel.name, if (m.channel.id == playing) "playing" else null,
                            selected = m.channel.id == playing, dot = m.channel.id, badge = quality) {
                            if (m.channel.id != playing) tile.gameId?.let { model.swapTile(target!!, m, it) }
                            close()
                        }
                    }
                }
                val replaceMod = firstMod()
                item(key = "replace") {
                    PanelRow(replaceMod, "Replace with another game or channel…", null, icon = Icons.Filled.SwapHoriz) {
                        open(MvPanel.Browse(target))
                    }
                }
                if (model.addTileBlocked == null) item(key = "add") {
                    PanelRow(Modifier, "Add another stream…", null, icon = Icons.Filled.Add) { open(MvPanel.Browse(null)) }
                }
                item(key = "remove") {
                    PanelRow(Modifier, "Remove tile", null, icon = Icons.Filled.Close) { close(); model.removeTile(target!!) }
                }
            } else if (category != null) {
                val cat = category!!
                val upMod = firstMod()
                item(key = "up") {
                    PanelRow(upMod, cat.name, null, icon = Icons.Filled.ArrowBack) { category = null }
                }
                val hidden = model.hiddenChannelIds.toSet()
                for (ch in model.channelsByCategory[cat.id].orEmpty()) {
                    if (ch.id in hidden) continue
                    item(key = "c:${ch.id}") {
                        PanelRow(Modifier, ch.name, if (ch.id in playingIds) "playing" else null,
                            selected = ch.id in playingIds, dot = ch.id) { place(null, ch) }
                    }
                }
            } else {
                // 3.16: streams watched before (multiview's included), most recent first.
                val history = model.historyForMultiview()
                if (history.isNotEmpty()) heading("rh", "Recently watched")
                for (r in history) {
                    val mod = firstMod()
                    item(key = "r:${r.channel.id}") {
                        PanelRow(mod, r.gameTitle ?: r.channel.name, if (r.gameTitle != null) r.channel.name else null,
                            dot = r.channel.id) {
                            close()
                            model.alongsideFromHistory(r, target)
                        }
                    }
                }
                for (sport in model.home.scoreSports) {
                    val live = model.games(sport).filter { it.state == GameState.LIVE && !it.isChannel }
                    if (live.isEmpty()) continue
                    heading("h:${sport.name}", sport.title)
                    for (g in live) {
                        val mod = firstMod()
                        item(key = "g:${g.id}") {
                            PanelRow(mod, g.title, gameStatus(g), selected = g.id == tile?.gameId) { place(g.id, null) }
                        }
                    }
                }
                val favourites = model.multiviewFavouriteChannels()
                if (favourites.isNotEmpty()) heading("fh", "Favourite channels")
                for (ch in favourites) {
                    val mod = firstMod()
                    item(key = "f:${ch.id}") {
                        PanelRow(mod, ch.name, if (ch.id in playingIds) "playing" else null,
                            selected = ch.id in playingIds, dot = ch.id) { place(null, ch) }
                    }
                }
                val cats = model.multiviewCategories()
                if (cats.isNotEmpty()) heading("ch", "Channels")
                for ((cat, chs) in cats) {
                    val mod = firstMod()
                    item(key = "k:${cat.id}") {
                        PanelRow(mod, cat.name, "${chs.size}", icon = null) { category = cat }
                    }
                }
                if (firstRow) {
                    val mod = firstMod()
                    item(key = "none") { PanelRow(mod, "Nothing to add right now", null) { close() } }
                }
            }
        }
    }
}

@Composable
private fun PanelRow(modifier: Modifier, title: String, detail: String?, selected: Boolean = false, dot: Int? = null,
                     badge: String? = null, icon: androidx.compose.ui.graphics.vector.ImageVector? = null, onClick: () -> Unit) {
    TvButton(onClick = onClick, selected = selected, modifier = modifier.fillMaxWidth()) { focused ->
        val color = if (focused) Theme.bg else Theme.text
        Row(Modifier.padding(horizontal = 10.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (icon != null) Icon(icon, null, tint = if (focused) Theme.bg else Theme.accent, modifier = Modifier.size(15.dp))
            if (dot != null) ReliabilityDot(dot, bare = true)
            Label(title, size = 13.sp, weight = FontWeight.SemiBold, color = color, maxLines = 2, modifier = Modifier.weight(1f))
            if (detail != null) Label(detail, size = 11.sp, color = if (focused) Theme.bg else Theme.accent)
            if (!badge.isNullOrEmpty()) Badge(badge)
        }
    }
}


/**
 * Multiview on phones and tablets (3.40, Sunny), like the iPhone's: upright, the tiles one under the other; sideways,
 * side by side or 2×2. Tap a tile to hear it, hold it for its streams, Replace, Add another stream or Remove. Add
 * stream at the top takes as many tiles as the plan has connections (at most four). Done (or Back) keeps the tile you
 * hear in the player at the top. Slot 0's video is the shell's main video view, placed at `model.tileBounds`.
 */
@androidx.compose.runtime.Composable
fun PhoneMultiview(model: AppModel) {
    val tiles = model.tiles
    if (tiles.size < 2) return
    var panel by remember { mutableStateOf<MvPanel?>(null) }
    val slotBounds = remember { mutableStateMapOf<Int, Rect>() }
    BackHandler(enabled = panel == null) { model.leaveMultiview() }
    for (t in tiles) if (t.slot != 0) key(t.slot) {
        val res = model.slotResolution(t.slot)
        LaunchedEffect(res, t.item.channel.id) { model.recordQuality(t.item.channel.id, res) }
    }
    val hasSlot0 = tiles.any { it.slot == 0 }
    LaunchedEffect(hasSlot0) { if (!hasSlot0) model.tileBounds = null }
    val landscape = isLandscape()
    Box(Modifier.fillMaxSize()) {
        val density = LocalDensity.current
        val keptSlot = tiles.getOrNull(model.soundTile)?.slot
        model.tilePlayers.forEachIndexed { n, player ->
            val slot = n + 1
            val b = slotBounds[slot]
            val used = tiles.any { it.slot == slot }
            TileVideo(player, when {
                model.handingOver -> if (slot == keptSlot) Modifier.fillMaxSize() else Modifier.size(0.dp)
                used && b != null -> with(density) {
                    Modifier.offset { IntOffset(b.left.toInt(), b.top.toInt()) }.size(b.width.toDp(), b.height.toDp())
                }
                else -> Modifier.size(0.dp)
            })
        }
        if (!model.handingOver) Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)) {
            Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                MvPill("Done", strong = true) { model.leaveMultiview() }
                Label("Multiview · ${tiles.size} of ${model.tileCapacity}", size = 13.sp, color = Theme.muted,
                    modifier = Modifier.weight(1f))
                val blocked = model.addTileBlocked
                MvPill(if (model.addingTile) "Adding…" else "Add stream", dim = blocked != null) {
                    if (blocked != null) model.notice = blocked
                    else if (!model.addingTile) panel = MvPanel.Browse(null)
                }
            }
            BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().padding(4.dp)) {
                val gap = 6.dp
                val rects = if (landscape) tileFrames(tiles.size, null, maxWidth, maxHeight, gap, 0.dp) else {
                    // One under the other, as wide as fits.
                    val n = tiles.size
                    val w = minOf(maxWidth, ((maxHeight - gap * (n - 1)) / n) * 16f / 9f)
                    val total = w * 9f / 16f * n + gap * (n - 1)
                    val x = (maxWidth - w) / 2
                    val y0 = maxOf(0.dp, (maxHeight - total) / 2)
                    (0 until n).map { TileRect(x, y0 + (w * 9f / 16f + gap) * it, w) }
                }
                tiles.forEachIndexed { i, tile ->
                    val r = rects.getOrNull(i) ?: return@forEachIndexed
                    key(tile.slot) {
                        PhoneTileView(model, i, tile, Modifier.offset(r.x, r.y).width(r.w),
                            onVideoBounds = { if (tile.slot == 0) { if (model.tileBounds != it) model.tileBounds = it } else if (slotBounds[tile.slot] != it) slotBounds[tile.slot] = it },
                            onTap = { model.tileSound(i) }, onHold = { panel = MvPanel.TileOptions(i) })
                    }
                }
            }
            Label("Tap a stream to hear it. Hold it for more.", size = 12.sp, color = Theme.muted,
                modifier = Modifier.align(Alignment.CenterHorizontally).padding(bottom = 6.dp))
        }
        if (!model.handingOver) panel?.let { p ->
            key(p) { TilePanel(model, p, open = { panel = it }, close = { panel = null }, phone = true) }
        }
        // Notices (no free connection, the plan's limit…) over multiview; the shell clears them as usual.
        model.notice?.let { message ->
            Box(Modifier.align(Alignment.BottomCenter).padding(bottom = 48.dp, start = 16.dp, end = 16.dp)
                .clip(RoundedCornerShape(22.dp)).background(Theme.raised).padding(horizontal = 18.dp, vertical = 11.dp)) {
                Label(message, size = 14.sp, weight = FontWeight.Medium, maxLines = 3)
            }
        }
    }
}

@kotlin.OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@androidx.compose.runtime.Composable
private fun PhoneTileView(model: AppModel, i: Int, tile: AppModel.Tile, modifier: Modifier, onVideoBounds: (Rect) -> Unit,
                          onTap: () -> Unit, onHold: () -> Unit) {
    val shape = RoundedCornerShape(6.dp)
    val channel = tile.item.channel
    val status = model.slotStatus(tile.slot)
    val resolution = model.slotResolution(tile.slot)
    val sound = model.soundTile == i
    Box(modifier.aspectRatio(16f / 9f).clip(shape)
        .combinedClickable(onClick = onTap, onLongClick = onHold)) {
        Box(Modifier.fillMaxSize().onGloballyPositioned { onVideoBounds(it.boundsInRoot()) })
        val message = when (status) {
            Playback.Status.OPENING -> "Opening…"
            Playback.Status.BUFFERING -> "Buffering…"
            Playback.Status.FAILED -> "This stream couldn't be opened"
            Playback.Status.ENDED -> "The stream stopped"
            else -> null
        }
        if (message != null) Box(Modifier.align(Alignment.Center).clip(RoundedCornerShape(8.dp))
            .background(Color.Black.copy(alpha = 0.6f)).padding(horizontal = 10.dp, vertical = 5.dp)) {
            Label(message, size = 12.sp, color = Theme.soft)
        }
        ScoreChip(model, tile, Modifier.align(Alignment.TopStart).padding(6.dp))
        Box(Modifier.align(Alignment.TopEnd).padding(6.dp).clip(RoundedCornerShape(8.dp))
            .background(Color.Black.copy(alpha = 0.7f)).padding(4.dp)) {
            Icon(if (sound) Icons.Filled.VolumeUp else Icons.Filled.VolumeOff, if (sound) "Sound" else "Muted",
                tint = if (sound) Theme.accent else Theme.muted, modifier = Modifier.size(16.dp))
        }
        Row(Modifier.align(Alignment.BottomStart).padding(6.dp).clip(RoundedCornerShape(8.dp))
            .background(Color.Black.copy(alpha = 0.7f)).padding(horizontal = 8.dp, vertical = 3.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            ReliabilityDot(channel.id, bare = true)
            Label(channel.name, size = 11.sp, weight = FontWeight.SemiBold, color = Theme.soft,
                modifier = Modifier.weight(1f, fill = false), translate = false)
            val quality = resolution.ifEmpty { model.measuredQuality[channel.id] ?: "" }
            if (quality.isNotEmpty()) Badge(quality)
        }
        if (sound) Box(Modifier.fillMaxSize().border(2.dp, Theme.accent, shape))
    }
}

@androidx.compose.runtime.Composable
private fun MvPill(title: String, strong: Boolean = false, dim: Boolean = false, onClick: () -> Unit) {
    Box(Modifier.clip(RoundedCornerShape(18.dp)).background(if (strong) Theme.accent else Theme.raised).clickable(onClick = onClick)
        .padding(horizontal = 16.dp, vertical = 8.dp)) {
        Label(title, size = 14.sp, weight = FontWeight.Bold,
            color = if (strong) Theme.onAccent else if (dim) Theme.muted else Theme.text)
    }
}
