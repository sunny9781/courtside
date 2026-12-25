@file:OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)

package ca.sunny9781.courtside

import android.view.KeyEvent
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.focusable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.layout
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.automirrored.filled.ListAlt
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.nativeKeyCode
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import androidx.tv.material3.Icon
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@Composable
fun CourtsideApp(model: AppModel) {
    // Phones and tablets: the touch app (like the iPhone app).
    if (!Device.tv) { PhoneApp(model); return }
    // Arena Night (3.58): the night background with its purple glow behind every TV page (not behind full screen,
    // multiview, or 3.71/3.74 transparent full-screen browse mode, where the live video fills the background).
    val backdrop = model.backdropSession && model.pinned != null && model.nowPlaying == null && !model.multiview
    Box(Modifier.fillMaxSize().background(if (backdrop) Color.Transparent else Theme.bg).drawWithCache {
        val brush = Theme.pageBrush(size)
        onDrawBehind { if (model.nowPlaying == null && !model.multiview && !backdrop) drawRect(brush) }
    }) {
        when {
            model.credentials == null -> LoginScreen(model)
            model.editingAccount -> LoginScreen(model, model.credentials) { model.editingAccount = false }
            model.addingAccount -> LoginScreen(model, adding = true) { model.addingAccount = false }
            else -> Shell(model)
        }
        // 3.140: reopening on Live TV or Sports, the app's plain background covers the screen until the selector is
        // back on your channel or game (AppModel.startCover), so nothing half-built flashes up first.
        if (model.startCover && model.credentials != null) Box(Modifier.fillMaxSize().zIndex(10f).background(Theme.bg).drawWithCache {
            val brush = Theme.pageBrush(size)
            onDrawBehind { drawRect(brush) }
        })
    }
}

/** Runs `action` once full screen closes, when it was opened from `from` ("strip", "game", "epg"). */
@Composable
fun AfterFullScreen(model: AppModel, from: String, action: () -> Unit) {
    val full = model.nowPlaying != null
    var was by remember { mutableStateOf(full) }
    LaunchedEffect(full) {
        if (was && !full && model.fullScreenFrom == from) {
            delay(250)
            action()
        }
        was = full
    }
}

/** Right at the end of a row goes on to the start of the next one, and left at the start back to the row above. */
@Composable
fun Modifier.wrapRows(): Modifier {
    val focus = androidx.compose.ui.platform.LocalFocusManager.current
    return this.onPreviewKeyEvent { e ->
        if (e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
        when (e.key.nativeKeyCode) {
            KeyEvent.KEYCODE_DPAD_RIGHT -> focus.moveFocus(FocusDirection.Right) || focus.moveFocus(FocusDirection.Next)
            KeyEvent.KEYCODE_DPAD_LEFT -> focus.moveFocus(FocusDirection.Left) || focus.moveFocus(FocusDirection.Previous)
            else -> false
        }
    }
}

// MARK: Login

@Composable
fun LoginScreen(model: AppModel, editing: Credentials? = null, adding: Boolean = false, onDone: (() -> Unit)? = null) {
    // 2.96: Xtream Codes or an M3U playlist (Edit account keeps the account's type).
    // 3.21: or a Stalker portal (portal address + the box's MAC).
    var kind by remember { mutableStateOf(editing?.kind) }
    val m3u = kind == M3U.KIND
    val portal = kind == Stalker.KIND
    val xtream = editing?.takeUnless { it.noConnectionCount }
    var server by remember { mutableStateOf(xtream?.server ?: "") }
    var username by remember { mutableStateOf(xtream?.username ?: "") }
    var password by remember { mutableStateOf(xtream?.password ?: "") }
    var portalUrl by remember { mutableStateOf(editing?.takeIf { it.isStalker }?.server ?: "") }
    var mac by remember { mutableStateOf(editing?.takeIf { it.isStalker }?.username ?: "00:1A:79:") }
    var playlist by remember { mutableStateOf(editing?.takeIf { it.isM3U }?.server ?: "") }
    var guide by remember { mutableStateOf(editing?.takeIf { it.isM3U }?.guide ?: "") }
    var working by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    Row(Modifier.fillMaxSize().padding(40.dp), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
    ) {
        androidx.compose.foundation.Image(androidx.compose.ui.res.painterResource(R.drawable.ic_ball), null, modifier = Modifier.size(88.dp))
        Label(BuildConfig.APP_NAME, size = 30.sp, weight = FontWeight.Bold)
        Spacer(Modifier.height(6.dp))
        val kindName = if (portal) "Stalker portal login" else if (m3u) "M3U playlist" else "Xtream Codes login"
        Label(if (adding) "Add another $kindName (saved switched off)" else if (editing == null) "Sign in with an Xtream Codes login, an M3U playlist or a Stalker portal" else "Change your $kindName",
            size = 14.sp, color = Theme.muted)
        Spacer(Modifier.height(if (editing == null) 16.dp else 24.dp))
        if (editing == null) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                for ((value, title) in listOf(null to "Xtream Codes", M3U.KIND to "M3U playlist", Stalker.KIND to "Stalker portal")) {
                    TvButton(onClick = { kind = value; error = null }, selected = kind == value, background = Theme.card) { focused ->
                        Label(title, size = 14.sp, weight = FontWeight.SemiBold,
                            color = if (focused) Theme.bg else if (kind == value) Theme.accent else Theme.muted,
                            modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp))
                    }
                }
            }
            Spacer(Modifier.height(10.dp))
        }
        if (portal) {
            Field("Portal address (http://example.com:8080/c/)", portalUrl, { portalUrl = it }, KeyboardType.Uri)
            Field("MAC address (00:1A:79:…)", mac, { mac = it.uppercase() })
            Label("Both are in the box's settings (Servers › Portals) or the provider's setup email.", size = 12.sp, color = Theme.muted,
                maxLines = 2, modifier = Modifier.width(420.dp).padding(top = 2.dp))
        } else if (m3u) {
            Field("Playlist address (M3U)", playlist, { playlist = it }, KeyboardType.Uri)
            Field("Guide address (XMLTV, optional)", guide, { guide = it }, KeyboardType.Uri)
            Label("Leave the guide empty to use the one the playlist names, if any.", size = 12.sp, color = Theme.muted,
                maxLines = 2, modifier = Modifier.width(420.dp).padding(top = 2.dp))
        } else {
            Field("Server (http://example.com:8080)", server, { server = it }, KeyboardType.Uri)
            Field("Username", username, { username = it })
            Field("Password", password, { password = it }, KeyboardType.Password, secret = true)
        }
        Spacer(Modifier.height(12.dp))
        TvButton(onClick = {
            if (working) return@TvButton
            working = true
            error = null
            scope.launch {
                val creds = if (portal) Credentials.stalker(portalUrl, mac) else if (m3u) Credentials.m3u(playlist, guide) else Credentials(server.trim(), username.trim(), password)
                error = when { adding -> model.addAccount(creds); editing == null -> model.signIn(creds); else -> model.updateAccount(creds) }
                working = false
                if (error == null) onDone?.invoke()
            }
        }, background = Theme.accent) { focused ->
            Label(if (working) (if (editing == null && !adding) "Signing in…" else "Checking…") else (if (adding) "Add account" else if (editing == null) "Sign in" else "Save"),
                size = 15.sp, weight = FontWeight.SemiBold,
                color = if (focused) Theme.bg else Theme.onAccent, modifier = Modifier.padding(horizontal = 28.dp, vertical = 10.dp))
        }
        if (onDone != null) {
            Spacer(Modifier.height(8.dp))
            TvButton(onClick = onDone) { focused ->
                Label("Cancel", size = 14.sp, color = if (focused) Theme.bg else Theme.muted,
                    modifier = Modifier.padding(horizontal = 24.dp, vertical = 8.dp))
            }
            BackHandler { onDone() }
        }
        error?.let {
            Spacer(Modifier.height(12.dp))
            Label(it, size = 13.sp, color = Theme.losing, maxLines = 3)
        }
    }
    // Set up from your phone (2.6): the TV serves a sign-in page on the home network.
    Spacer(Modifier.width(48.dp))
    Box(Modifier.width(1.dp).height(320.dp).background(Theme.border))
    Spacer(Modifier.width(48.dp))
    PhoneSetupPanel { creds ->
        val result = when { adding -> model.addAccount(creds); editing == null -> model.signIn(creds); else -> model.updateAccount(creds) }
        if (result == null) onDone?.invoke()
        result
    }
    }
}

/**
 * A text box. Moving onto it only highlights it; clicking it opens the keyboard (like the Apple TV app), and moving
 * away closes it again.
 */
@Composable
fun Field(hint: String, value: String, onChange: (String) -> Unit, type: KeyboardType = KeyboardType.Text,
          secret: Boolean = false, width: androidx.compose.ui.unit.Dp = 420.dp, autoSubmitOnVoice: Boolean = false,
          outerPad: androidx.compose.ui.unit.Dp = 5.dp, onDone: () -> Unit = {}) {
    var focused by remember { mutableStateOf(false) }
    var editing by remember { mutableStateOf(false) }
    val input = remember { FocusRequester() }
    var typing by remember { mutableStateOf(false) }
    val keyboard = androidx.compose.ui.platform.LocalSoftwareKeyboardController.current
    var voiceTick by remember { mutableIntStateOf(0) }
    LaunchedEffect(editing) { if (editing) runCatching { input.requestFocus() } }
    // 3.79: voice dictation inserts a full word/phrase at once (2+ chars in a single update); auto-submit after a brief settle.
    LaunchedEffect(voiceTick) {
        if (voiceTick == 0 || !autoSubmitOnVoice || !editing) return@LaunchedEffect
        delay(350)
        if (editing && value.trim().length >= 2) {
            keyboard?.hide()
            editing = false
            onDone()
        }
    }
    TvButton(onClick = { editing = true }, focusedScale = 1f, background = Theme.card,
        modifier = Modifier.width(width).padding(vertical = outerPad).onFocusChanged { if (it.hasFocus) focused = true else if (!editing) focused = false }) { _ ->
        Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(Theme.card)
            .border(1.5.dp, if (focused || editing) Theme.accent else Theme.border, RoundedCornerShape(10.dp))
            .padding(horizontal = 14.dp, vertical = 10.dp)) {
            if (value.isEmpty()) Label(hint, size = 14.sp, color = Theme.muted)
            BasicTextField(
                value = value, onValueChange = { next ->
                    if (autoSubmitOnVoice && editing && next.trim().length >= 2 && next.length - value.length >= 2) voiceTick++
                    onChange(next)
                }, singleLine = true,
                textStyle = TextStyle(color = Theme.text, fontSize = 14.sp),
                cursorBrush = SolidColor(Theme.accent),
                visualTransformation = if (secret) PasswordVisualTransformation() else VisualTransformation.None,
                keyboardOptions = KeyboardOptions(keyboardType = type, imeAction = androidx.compose.ui.text.input.ImeAction.Done),
                keyboardActions = androidx.compose.foundation.text.KeyboardActions(
                    onDone = { keyboard?.hide(); onDone() }, onSearch = { keyboard?.hide(); onDone() }),
                modifier = Modifier.fillMaxWidth().focusProperties { canFocus = editing }.focusRequester(input)
                    .onFocusChanged {
                        if (it.isFocused) typing = true
                        else if (typing) { typing = false; editing = false; focused = false }
                    }
            )
        }
    }
}

// MARK: Shell

@Composable
fun Shell(model: AppModel) {
    val full = model.nowPlaying != null
    // Multiview (2.30) covers everything, like full screen; its own Back handler (composed later) wins.
    val multi = model.multiview
    // 3.71/3.74: transparent browse mode keeps the stream full screen behind the pages instead of the corner mini player.
    val backdrop = model.backdropSession && model.pinned != null && !full && !multi
    SideEffect { Theme.backdropActive = backdrop }
    DisposableEffect(Unit) { onDispose { Theme.backdropActive = false } }
    val strip = remember { FocusTargets() }
    // Back goes up one level at a time: full screen → the player; a game → its card on Home; a page (games, channels,
    // a setting) → its left panel, on the selected item; the left panel → the tab you're on in the rail down the left
    // edge; the EPG or Settings tab → Home; the Home tab → back to full screen in backdrop mode, else leaves the app.
    BackHandler(enabled = full || model.openGameId != null || model.tab != Tab.HOME || !model.tabsFocused || backdrop) {
        when {
            // 3.98 (Sunny): Back with the Clutch Alert showing opens that game's feed screen (OK switches to it).
            model.nowPlaying != null && model.bannerUp -> model.showBannerGame()
            model.nowPlaying != null -> model.closePlayer()
            model.tabsFocused && model.tab != Tab.HOME -> { model.tab = Tab.HOME; model.focusMoves.tryEmit("tabs") }
            model.tabsFocused && backdrop -> model.pinned?.let { model.play(it.channel, it.gameTitle, it.lineup) }
            model.openGameId != null -> model.closeGame()
            // Movies & Shows (3.1): a film's or show's page → back to its poster.
            model.tab.vodKind != null && model.vod.detail != null && !model.sideFocused -> model.vod.closeDetail()
            model.sideFocused -> model.focusMoves.tryEmit("tabs")
            else -> model.focusMoves.tryEmit("side")
        }
    }
    // Remember the quality and frame rate each channel really plays at (they beat what its name says).
    val current = model.nowPlaying ?: model.pinned
    LaunchedEffect(Playback.resolution, current?.channel?.id) {
        current?.let { model.recordQuality(it.channel.id, Playback.resolution) }
    }
    LaunchedEffect(Playback.frameRate, current?.channel?.id) {
        current?.let { model.recordFrameRate(it.channel.id, Playback.frameRate) }
    }
    LaunchedEffect(Playback.audio, current?.channel?.id) {
        current?.let { model.recordAudio(it.channel.id, Playback.audio) }
    }
    LaunchedEffect(Playback.hdr, current?.channel?.id) {
        current?.let { model.recordHdr(it.channel.id, Playback.hdr) }
    }
    AfterFullScreen(model, "strip") { strip.focus("video") }
    // The EPG, kept once built (3.9). Built ahead a few seconds after the channels arrive, so even the first switch is
    // instant; a new channel list (another account) starts over.
    var epgKept by remember { mutableStateOf(false) }
    LaunchedEffect(model.tab) { if (model.tab == Tab.EPG) epgKept = true }
    LaunchedEffect(model.channels.isEmpty()) {
        if (model.channels.isEmpty()) { if (model.tab != Tab.EPG) epgKept = false; return@LaunchedEffect }
        delay(3000)
        epgKept = true
    }
    // Movies & Shows switched off (or this account has none): off its tab.
    LaunchedEffect(model.vodTab, model.vod.hasMovies, model.vod.hasShows) { if (!model.tabAllowed(model.tab)) model.tab = Tab.HOME }
    // Update messages ("Turn on Courtside here…", "The update didn't install…") show as a notice.
    LaunchedEffect(Updater.message) { Updater.message?.let { model.notice = it } }

    Box(
        Modifier.fillMaxSize().onPreviewKeyEvent { e ->
            // Holding select stopped the corner player: the rest of that press (it's still held) mustn't reach
            // whatever has focus now (it opened that channel's Favourites menu).
            // 3.140: remote presses wait while the reopen cover is up (a few hundred ms, 4 s at most).
            if (model.startCover) return@onPreviewKeyEvent true
            if (model.swallowSelect && e.nativeKeyEvent.keyCode in listOf(KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER,
                    KeyEvent.KEYCODE_NUMPAD_ENTER, KeyEvent.KEYCODE_BUTTON_A)) {
                if (e.type == KeyEventType.KeyUp) model.swallowSelect = false
                true
            } else false
        }.onKeyEvent { e ->
            // Play/Pause on the remote stops the player at the top (and frees the connection).
            if (e.type == KeyEventType.KeyDown && !full && !multi && model.pinned != null &&
                e.key.nativeKeyCode in listOf(KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, KeyEvent.KEYCODE_MEDIA_PAUSE, KeyEvent.KEYCODE_MEDIA_STOP)
            ) { model.stopPinned(); true } else false
        }
    ) {
        // No top bar (2.4): the tabs and the status (connections, EPG, version) are in the rail down the left edge, so
        // every page starts at the top of the screen.
        if (backdrop) Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.45f)).zIndex(0.5f))
        Column(Modifier.fillMaxSize().zIndex(if (backdrop) 1f else 0f).padding(start = RAIL_WIDTH, top = Theme.margin).alpha(if (full || multi) 0f else 1f).enterAt({ full || multi }) { FocusRequester.Default }) {
            Box(Modifier.weight(1f).fillMaxWidth()) {
            // Left off the left edge of a page goes to the rail; right off the right edge goes nowhere.
            Box(Modifier.fillMaxSize().focusProperties {
                exit = { d ->
                    if (d == FocusDirection.Right || d == FocusDirection.Next || d == FocusDirection.Previous || d == FocusDirection.Up || d == FocusDirection.Down)
                        FocusRequester.Cancel else FocusRequester.Default
                }
            }.focusGroup()) {
                when (model.tab) {
                    Tab.HOME -> {
                        val open = model.openGameId
                        if (open != null) GameScreen(model, open) else HomeScreen(model)
                    }
                    Tab.EPG -> Unit   // below: kept composed
                    Tab.MOVIES, Tab.SHOWS -> MoviesScreen(model, model.tab.vodKind ?: VodKind.MOVIE)
                    Tab.SETTINGS -> SettingsScreen(model)
                }
                // 3.9: the EPG stays composed once opened (or a moment after the channels load), hidden under the other
                // tabs: building its rows each time you switched to it took up to a second. Hidden, it's measured
                // (so it stays ready) but not placed: not drawn and out of reach of the remote.
                if (epgKept || model.tab == Tab.EPG) {
                    val shown = model.tab == Tab.EPG
                    Box(Modifier.fillMaxSize().then(if (shown) Modifier else Modifier.notPlaced())) { EpgScreen(model, shown) }
                }
            }
            // The player: bottom-left corner, right above the now-playing bar (hidden in 3.71/3.74 transparent browse mode).
            if (!model.backdropSession) {
                model.pinned?.let { item -> PlayerStrip(model, item, strip, Modifier.align(Alignment.BottomStart).padding(bottom = Theme.margin)) }
            }
            // Channels or the guide refreshing: a bar along the very bottom of the screen (2.94). Its words sit above it
            // only with nothing playing; otherwise the now-playing bar says it at its right end.
            RefreshStrip(model, Modifier.align(Alignment.BottomStart), showLabel = model.pinned == null, labelSize = 12.sp)
            }
            // 3.72: sits below the weighted page area so scrolling pages stop cleanly above it and never bleed behind it.
            model.pinned?.let { item -> NowPlayingBar(model, item) }
        }
        // The video: one view for the corner, backdrop and full screen, which only changes size/zIndex. Moving the
        // stream between two views made some channels flash black, wait, or stop when leaving full screen.
        if (model.nowPlaying != null || model.pinned != null) {
            val b = model.cornerBounds
            val density = androidx.compose.ui.platform.LocalDensity.current
            val t = model.tileBounds
            val place = when {
                full || backdrop -> Modifier.fillMaxSize()
                // Multiview: tile 1 is this same view, in its tile. Handing over to tile 2's stream (2.98): full
                // screen, under tile 2's video, until it takes over.
                multi && model.handingOver -> Modifier.fillMaxSize()
                multi -> if (t == null) Modifier.size(0.dp) else with(density) {
                    Modifier.offset { androidx.compose.ui.unit.IntOffset(t.left.toInt(), t.top.toInt()) }
                        .size(t.width.toDp(), t.height.toDp())
                }
                b != null -> with(density) {
                    Modifier.offset { androidx.compose.ui.unit.IntOffset(b.left.toInt(), b.top.toInt()) }
                        .size(b.width.toDp(), b.height.toDp())
                }
                else -> Modifier.size(0.dp)
            }
            PlayerVideo(place.zIndex(if (backdrop) 0f else 1f))
        }
        // After the video, so a tab popping out of the rail draws on top of the page.
        if (!full && !multi) Box(Modifier.fillMaxSize().zIndex(2f)) {
            // 3.124 (Sunny): a dark veil over the page while the rail is open, so the eye goes to the menu.
            val veil by androidx.compose.animation.core.animateFloatAsState(
                if (model.tabsFocused && !model.railLocked) 0.6f else 0f, androidx.compose.animation.core.tween(150), label = "veil")
            if (veil > 0f) Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = veil)))
            NavRail(model)
        }
        if (multi && !full) Box(Modifier.fillMaxSize().zIndex(3f)) { MultiviewScreen(model) }
        model.nowPlaying?.let { Box(Modifier.fillMaxSize().zIndex(3f)) { FullScreenPlayer(model, it) } }
        // Clutch Alert (3.64/3.92): top right, persistent with X dismiss (temporary 10s when in Settings).
        val starting = model.startAlert
        if (starting != null && !full && !multi && model.vod.playing == null) HoldMenu(HoldPrompt("Starting now: ${starting.title}", listOf(
            HoldOption("Watch", Icons.Filled.PlayArrow) { model.watchBanner() },
            HoldOption("Not now", Icons.Filled.Close) { model.dismissBanner() }))) { if (model.startAlert == starting) model.dismissBanner() }
        if (!multi && model.vod.playing == null && (full || model.startAlert == null)) ClutchBanner(model, tv = true, fullScreen = full,
            inSettings = !full && model.tab == Tab.SETTINGS,
            modifier = Modifier.align(Alignment.TopEnd).zIndex(4f).padding(top = 24.dp, end = 30.dp))
        // The movie player (3.1) covers everything while a film or episode plays.
        model.vod.playing?.let { Box(Modifier.fillMaxSize().zIndex(4f)) { VodPlayerScreen(model, it) } }
        model.notice?.let { message ->
            Box(Modifier.fillMaxWidth().zIndex(5f).padding(top = 24.dp), contentAlignment = Alignment.TopCenter) {
                Box(Modifier.clip(RoundedCornerShape(20.dp)).background(Color.Black.copy(alpha = 0.8f))
                    .padding(horizontal = 18.dp, vertical = 8.dp)) {
                    Label(message, size = 14.sp, weight = FontWeight.SemiBold)
                }
            }
            LaunchedEffect(message) {
                delay(if (message.length > 80) 12_000 else 5000)
                if (model.notice == message) model.notice = null
            }
        }
    }
}

/** How wide the rail down the left edge is (icons only), and how wide it opens over the page while it has focus. */
val RAIL_WIDTH = 56.dp
private val RAIL_OPEN = 190.dp

/**
 * The tabs (Sports, EPG, Settings) down the left edge, where every move starts: left from a left panel lands on it,
 * right goes back into the page's left panel. Icons only (2.38) until it has focus; then it opens over the page with
 * each tab's name (3.37, Sunny), every row the same width so Down stays in the rail. The page doesn't move (no
 * animation: cheap on slow boxes). Moving through the tabs doesn't switch the page;
 * clicking a tab, or pressing right on it, shows it. Connections and the EPG time sit at the bottom, then the update
 * button (an icon: download when an update is out, a check after checking).
 */
@Composable
fun NavRail(model: AppModel) {
    val context = LocalContext.current
    val tabs = remember { FocusTargets() }
    val scope = rememberCoroutineScope()
    val focusManager = androidx.compose.ui.platform.LocalFocusManager.current
    // The tab under focus (Right opens it); "update" for the update button.
    var focusedItem by remember { mutableStateOf<Any?>(null) }
    // Back from a left panel: to the tab you're on.
    LaunchedEffect(Unit) {
        model.focusMoves.collect { if (it == "tabs") { delay(30); tabs.focus(model.tab) } }
    }
    // Into the page's left menu, on its selected item (the sport, category or section), never straight into the
    // games: the same as Back from a page in reverse.
    fun intoPage(waitForPage: Boolean) {
        scope.launch {
            if (waitForPage) { androidx.compose.runtime.withFrameNanos { }; androidx.compose.runtime.withFrameNanos { } }
            model.focusMoves.tryEmit("side")
            delay(120)
            if (model.tabsFocused && runCatching { model.leftPanel.requestFocus() }.isFailure) focusManager.moveFocus(FocusDirection.Right)
        }
    }
    // Show [tab] (if it isn't already) and go into its page.
    fun open(tab: Tab) {
        val changed = model.tab != tab
        if (changed) model.tab = tab
        intoPage(changed)
    }
    // The tabs at the top of the rail (was the middle, 3.104); the status and the update button at the bottom.
    val open = model.tabsFocused && !model.railLocked
    // Closed, the rail shows the page background; open, it covers the page cleanly even in transparent mode (3.76).
    Box(Modifier.width(if (open) RAIL_OPEN else RAIL_WIDTH).fillMaxHeight().background(if (open) Color(0xFF0E0D18) else Color.Transparent)   // 3.124: solid, no ghost text
        .then(if (open) Modifier.drawBehind {
            drawRect(Theme.border, topLeft = androidx.compose.ui.geometry.Offset(size.width - 1.dp.toPx(), 0f),
                size = androidx.compose.ui.geometry.Size(1.dp.toPx(), size.height))
        } else Modifier)
        .onFocusChanged {
            Dbg.log("rail hasFocus=${it.hasFocus} locked=${model.railLocked}")
            model.tabsFocused = it.hasFocus && !model.railLocked
            if (!it.hasFocus) focusedItem = null
        }
        .onPreviewKeyEvent { e ->
            // Right on a tab: show that tab's page and go into its left panel.
            if (e.type != KeyEventType.KeyDown || e.key.nativeKeyCode != KeyEvent.KEYCODE_DPAD_RIGHT) return@onPreviewKeyEvent false
            val tab = focusedItem as? Tab ?: model.tab
            open(tab)
            true
        }
        // 3.140: nor while the reopen cover is up: Android gives the first focusable thing focus as the app opens, and
        // with the page still loading that was the side menu, which popped open (Sports stayed that way).
        .enterAt(blocked = { model.railLocked || model.startCover }) { tabs[model.tab] }
        .padding(horizontal = 8.dp, vertical = Theme.margin)) {
      Column(Modifier.fillMaxWidth().align(Alignment.CenterStart), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        for (tab in Tab.entries.filter { model.showsTab(it) }) {
            TvButton(onClick = { open(tab) }, selected = model.tab == tab,
                onFocus = { focusedItem = tab },
                modifier = Modifier.fillMaxWidth().focusProperties { canFocus = !model.railLocked && !model.startCover }.tracked(tabs, tab)) { focused ->
                val color = if (focused) Theme.bg else if (model.tab == tab) Theme.accent else Theme.muted
                val icon = when (tab) { Tab.HOME -> CourtIcon; Tab.EPG -> Icons.AutoMirrored.Filled.ListAlt; Tab.MOVIES -> Icons.Filled.Movie; Tab.SHOWS -> Icons.Filled.VideoLibrary; Tab.SETTINGS -> Icons.Filled.Tune }
                if (open) Row(Modifier.fillMaxWidth().height(40.dp).padding(start = 10.dp), verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Icon(icon, null, tint = color, modifier = Modifier.size(20.dp))
                    Label(tab.title, size = 14.sp, weight = FontWeight.SemiBold, color = color)
                }
                else Box(Modifier.fillMaxWidth().height(40.dp), contentAlignment = Alignment.Center) {
                    Icon(icon, tab.title, tint = color, modifier = Modifier.size(20.dp))
                }
            }
        }
      }
      // The status and the update button: the closed rail's width, or with their names when it opens (3.55, Sunny).
      Column(Modifier.width(if (open) RAIL_OPEN - 16.dp else RAIL_WIDTH - 16.dp).align(Alignment.BottomStart),
          verticalArrangement = Arrangement.spacedBy(6.dp)) {
        RailStatus(model, open)
        // The version is the update button: one click checks for a new version and installs it. When one has
        // already downloaded by itself it shows "Install update".
        // 2.20: "Download update vX" (found, not fetched yet) → "Downloading vX · 40%" → "Install update vX" →
        // Android's installer. With nothing new, the version number: pressing it checks.
        val ready = Updater.readyVersion
        val available = Updater.availableVersion
        var busy by remember { mutableStateOf(false) }
        // TipoffTV: Google Play installs the updates, so no update button.
        if (!BuildConfig.PLAY) TvButton(onClick = {
            if (busy || Updater.downloading != null || Updater.opening) Unit
            else if (ready != null) Updater.installNow(context)
            else if (available != null) scope.launch { Updater.check(context, userInitiated = true, download = true) }
            else scope.launch {
                busy = true
                Updater.check(context, userInitiated = true, download = false)
                busy = false
            }
        }, onFocus = { focusedItem = "update" },
            background = if (ready != null || available != null) Theme.accent else Color.Transparent,
            modifier = Modifier.fillMaxWidth().focusProperties { canFocus = !model.railLocked && !model.startCover }) { focused ->
            val color = if (focused) Theme.bg else if (ready != null || available != null) Theme.onAccent else Theme.muted
            val idle = Updater.downloading == null && !busy && ready == null && available == null && !Updater.checking
            // Open rail (3.55): the icon with what it does, or "Version" and the number when there's nothing new.
            if (open) Row(Modifier.fillMaxWidth().height(32.dp).padding(start = 10.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Box(Modifier.size(20.dp), contentAlignment = Alignment.Center) {
                    if (Updater.opening) androidx.compose.material3.CircularProgressIndicator(color = color, trackColor = Color.Transparent,
                        strokeWidth = 2.dp, modifier = Modifier.size(16.dp))
                    else Icon(if (Updater.downloading != null || busy || Updater.checking) Icons.Filled.HourglassTop
                        else if (ready != null) Icons.Filled.SystemUpdateAlt
                        else if (available != null) Icons.Filled.Download
                        else Icons.Filled.Info, null, tint = color, modifier = Modifier.size(16.dp))
                }
                val progress = Updater.downloadProgress
                val text = when {
                    Updater.opening -> "Opening installer…"
                    Updater.downloading != null -> "Downloading" + (progress?.let { " ${(it * 100).toInt()}%" } ?: "…")
                    busy || Updater.checking -> "Checking…"
                    ready != null -> "Install update"
                    available != null -> "Update to $available"
                    else -> "Version ${BuildConfig.VERSION_NAME}"
                }
                Label(text, size = 13.sp, weight = FontWeight.SemiBold, color = color, maxLines = 1)
            }
            else Box(Modifier.fillMaxWidth().height(32.dp), contentAlignment = Alignment.Center) {
                // 2.66: up to date, the version number (pressing it still checks); an update out, the download icon.
                if (idle) Label(BuildConfig.VERSION_NAME, size = 10.sp, weight = FontWeight.SemiBold, color = color, maxLines = 1)
                // 3.13: downloaded by itself → orange with the install icon: one press opens Android's installer.
                else if (Updater.opening) androidx.compose.material3.CircularProgressIndicator(color = color, trackColor = Color.Transparent,
                    strokeWidth = 2.dp, modifier = Modifier.size(16.dp))
                else Icon(if (Updater.downloading != null || busy || Updater.checking) Icons.Filled.HourglassTop
                    else if (ready != null) Icons.Filled.SystemUpdateAlt
                    else Icons.Filled.Download, null, tint = color, modifier = Modifier.size(16.dp))
            }
        }
      }
    }
}

/**
 * Connections in use ("1/2", orange at the limit) under the icons. No EPG status here (3.28 dropped the time, 3.32
 * the "EPG…" while refreshing, Sunny): the refresh shows in the now-playing bar and Settings › Updates.
 */
@Composable
private fun RailStatus(model: AppModel, open: Boolean = false) {
    val a = model.account
    val max = a?.maxConnections ?: 0
    val active = a?.activeConnections ?: 0
    val atLimit = max > 0 && active >= max
    run {
        Column(Modifier.fillMaxWidth().padding(bottom = 4.dp), horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp)) {
            // Open rail (3.55): "Connections" beside the icon, then the count.
            // Lined up with the tabs above (3.58): same start, icon in the tabs' 20 dp box, text at the same spot.
            if (max > 0 && open) Row(Modifier.fillMaxWidth().padding(start = 10.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                val tint = if (atLimit) Theme.accent else Theme.muted
                Box(Modifier.size(20.dp), contentAlignment = Alignment.Center) {
                    Icon(Icons.Filled.People, null, tint = tint, modifier = Modifier.size(16.dp))
                }
                Label("Connections", size = 13.sp, weight = FontWeight.SemiBold, color = tint, maxLines = 1)
                Label("$active/$max", size = 13.sp, weight = FontWeight.SemiBold, color = tint, maxLines = 1)
            }
            else if (max > 0) Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Icon(Icons.Filled.People, null, tint = if (atLimit) Theme.accent else Theme.muted, modifier = Modifier.size(15.dp))
                Label("$active of $max", size = 10.sp, weight = FontWeight.SemiBold, color = if (atLimit) Theme.accent else Theme.muted)   // 3.124
            }
        }
    }
}

// MARK: Player

/** The video. Only one view shows the player at a time: the newest one takes it. */
@Composable
fun PlayerVideo(modifier: Modifier = Modifier) {
    AndroidView(
        factory = { ctx ->
            // The real video surface (like other IPTV apps): smooth for 4K, and HDR at the right brightness. Whether
            // the TV switches into HDR is up to its own Match content setting; the refresh rate only switches in full
            // screen (MainActivity.matchRefreshRate).
            (android.view.LayoutInflater.from(ctx).inflate(R.layout.player_surface, null) as PlayerView).apply {
                useController = false
                resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
                setShutterBackgroundColor(android.graphics.Color.BLACK)
                isFocusable = false
                player = Playback.player
            }
        },
        onRelease = { view -> if (view.player === Playback.player) view.player = null },
        modifier = modifier.background(Color.Black)
    )
}

/**
 * The player under the tabs, in the same spot on every screen while something plays. Move up onto the video and
 * click it for full screen (it can't take focus straight from the tabs, so pressing down from them lands on the
 * page). Play/Pause on the remote stops it, and so does holding select on the video (remotes without Play/Pause,
 * like the Chromecast's).
 */
@Composable
fun PlayerStrip(model: AppModel, item: NowPlaying, targets: FocusTargets, modifier: Modifier = Modifier) {
    TvButton(onClick = { model.play(item.channel, item.gameTitle, item.lineup, from = "strip") }, focusedScale = 1f,
        onLongClick = { model.swallowSelect = true; model.stopPinned(); model.notice = "Stopped" },
        modifier = modifier.focusProperties { canFocus = !model.tabsFocused }
            .focusProperties { up = if (model.leftPanelsShown > 0) model.leftPanel else FocusRequester.Default }
            .tracked(targets, "video").size(Theme.playerWidth, Theme.playerWidth * 9 / 16)) { _ ->
        // The video itself is drawn by the shell in this spot (one view for the corner and full screen); this only
        // says where, inside the focus outline.
        Box(Modifier.fillMaxSize().padding(3.dp).onGloballyPositioned { model.cornerBounds = it.boundsInRoot() })
    }
}

/**
 * What's playing, on one line along the very bottom of the screen (under the player, across to the right edge): the
 * channel, what's on with its times and progress, and what's next. It never takes focus; pages scroll under it.
 */
@Composable
fun NowPlayingBar(model: AppModel, item: NowPlaying, modifier: Modifier = Modifier) {
    val channel = item.channel
    // Moves on each minute (programme, times and progress), but not while full screen covers it.
    var minute by remember { mutableLongStateOf(System.currentTimeMillis() / 60_000) }
    LaunchedEffect(model.pageCovered) {
        if (model.pageCovered) return@LaunchedEffect
        while (true) {
            minute = System.currentTimeMillis() / 60_000
            kotlinx.coroutines.delay(60_000 - System.currentTimeMillis() % 60_000 + 50)
        }
    }
    val now = remember(channel.id, minute, model.guide) { model.currentProgramme(channel) }
    val title = model.playerTitle(item)
    // 3.72/3.84: completely transparent in backdrop mode so only text, badges and progress show over the video.
    val barBg = if (Theme.backdropActive) Color.Transparent else Theme.bg
    Column(modifier.fillMaxWidth().height(Theme.barHeight).background(barBg)) {
        if (!Theme.backdropActive) Box(Modifier.fillMaxWidth().height(1.dp).background(Theme.border))
        Row(Modifier.fillMaxSize().padding(horizontal = Theme.margin), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(9.dp)) {
            Icon(Icons.Filled.GraphicEq, null, tint = Theme.accent, modifier = Modifier.size(13.dp))
            ChannelIcon(channel.icon, 22.dp)
            Label(channel.name, size = 13.sp, weight = FontWeight.SemiBold, color = Theme.soft, translate = false)
            if (Playback.resolution.isNotEmpty()) Badge(Playback.resolution)
            if (Playback.hdr.isNotEmpty()) Badge(Playback.hdr)
            if (Playback.frameRate > 0) Badge(Playback.fpsLabel(Playback.frameRate))
            if (Playback.audio.isNotEmpty()) Badge(Playback.audio)
            Label(title, size = 14.sp, weight = FontWeight.Bold, modifier = Modifier.weight(1f, fill = false), translate = false)
            if (now != null) {
                if (now.title.isNotEmpty() && now.title != title) Label(now.title, size = 13.sp, color = Theme.soft,
                    modifier = Modifier.weight(1f, fill = false), translate = false)
                Label("${clockTime(now.start)} – ${clockTime(now.end)}", size = 13.sp, color = Theme.muted)
                val total = (now.end - now.start).toFloat()
                ProgressLine(if (total > 0) (System.currentTimeMillis() - now.start) / total else 0f, false, width = 100.dp)
            }
            // The EPG refresh, at the right end (the closed rail only has room for "EPG…").
            val epg = when {
                model.refreshWaiting -> "EPG refreshes after this stream"
                else -> model.refreshState()?.label
            }
            if (epg != null) {
                Spacer(Modifier.weight(1f))
                Label(epg, size = 12.sp, color = Theme.muted)
            }
        }
    }
}

/** Room the left panels leave under them for the corner player (0 in 3.71/3.74 backdrop mode; bar sits below the page). */
fun topInset(model: AppModel) = when {
    model.pinned == null || model.backdropSession -> 0.dp
    else -> Theme.playerWidth * 9 / 16 + Theme.margin
}

/** Room the pages on the right leave at the bottom (3.72: NowPlayingBar sits below the page container, so 0). */
fun barInset(model: AppModel) = 0.dp

/**
 * Full screen. Up/down: previous/next stream for this game (or channel in this category). Any other button shows
 * the info bar. The centre button shows the stream information and the streams watched before (most recent on the
 * left, with their resolution, frame rate and sound): left/right picks one, the centre button plays it, Back hides
 * them. With nothing showing, left or right flips back to the stream watched just before. Play/Pause pauses. Back returns to the player at the top. A stream that fails, stops or buffers for
 * 10 seconds switches to the next one (USA and Canada first).
 */
@Composable
fun FullScreenPlayer(model: AppModel, item: NowPlaying) {
    val focus = remember { FocusRequester() }
    var showInfo by remember { mutableStateOf(true) }
    var poke by remember { mutableIntStateOf(0) }
    // The stream information panel: the remote's centre button shows it (and hides it again).
    var showDetails by remember { mutableStateOf(false) }
    var detailsTick by remember { mutableIntStateOf(0) }
    LaunchedEffect(detailsTick) { if (showDetails) { delay(8000); showDetails = false } }
    val recents = model.recentStreams(item, limit = 10)
    // 3.158: the audio and subtitles picker, opened from the strip. Up/Down move, the centre button picks.
    var showTracks by remember { mutableStateOf(false) }
    var trackLine by remember { mutableIntStateOf(0) }
    var tracksTick by remember { mutableIntStateOf(0) }
    LaunchedEffect(tracksTick) { if (showTracks) { delay(15_000); showTracks = false } }
    LaunchedEffect(item.channel.id, LiveTracks.available) { if (!LiveTracks.available) showTracks = false }
    // 3.159: paused, or behind live: Left/Right move 10 seconds, and the bar at the bottom shows where.
    val paused = Playback.status == Playback.Status.PAUSED
    val shifted = TimeShift.available && (paused || TimeShift.behind > 0)
    // What's picked in the strip: -5 = back to live (when behind), -4 = pause or play (when it can be), -3 = audio and subtitles (when the channel has a choice), -2 = Reconnect, -1 = the bin,
    // 0… = a recent stream.
    var recentIndex by remember { mutableIntStateOf(0) }
    // 3.16: OK on a recent stream acts when it's let go (a press switches to it); held, it watches it alongside.
    var centrePending by remember { mutableStateOf(false) }
    var centreHeld by remember { mutableStateOf(false) }
    val stripItems = (if (LiveTracks.available) listOf(-3) else emptyList()) +
        (if (TimeShift.available || TimeShift.needsPremium) listOf(-4) else emptyList()) + (if (TimeShift.behind > 0) listOf(-5) else emptyList()) + listOf(-2) +
        (if (recents.isEmpty()) emptyList() else listOf(-1) + recents.indices)
    val picked = recentIndex.takeIf { it in stripItems } ?: if (recents.isEmpty()) -2 else 0
    // Back hides the information first, then closes full screen.
    BackHandler(enabled = showDetails) { showDetails = false }
    BackHandler(enabled = showTracks) { showTracks = false }
    var flip by remember { mutableStateOf<String?>(null) }
    var flipTick by remember { mutableIntStateOf(0) }
    var tried by remember { mutableStateOf(setOf(item.channel.id)) }
    var automatic by remember { mutableStateOf(false) }
    val pos = item.lineup.indexOfFirst { it.id == item.channel.id } + 1

    fun message(text: String) { flip = text; flipTick++ }

    LaunchedEffect(poke, item.channel.id, Playback.status, TimeShift.jumps) {
        showInfo = true
        delay(4000)
        if (Playback.status == Playback.Status.PLAYING) showInfo = false
    }
    LaunchedEffect(flipTick) {
        if (flip == null) return@LaunchedEffect
        delay(if (flip!!.contains("Switched") || flip!!.contains("left")) 4000 else 2000)
        flip = null
    }
    LaunchedEffect(item.channel.id) {
        if (automatic) automatic = false
        else {
            // Flipping by hand: the channel shows in the bar along the bottom, not at the top as well.
            tried = setOf(item.channel.id)
        }
    }
    // Stalled or stopped: try the next stream nobody has tried yet, USA and Canada first.
    LaunchedEffect(item.channel.id) {
        var stalledFor = 0
        var attempt = Playback.attempt
        while (true) {
            delay(1000)
            // Trying the stream's other format starts the clock again.
            if (Playback.attempt != attempt) { attempt = Playback.attempt; stalledFor = 0 }
            if (!model.settings.autoSwitch || item.lineup.size < 2) continue
            val why = when (Playback.status) {
                Playback.Status.FAILED, Playback.Status.ENDED -> "The stream stopped"
                Playback.Status.BUFFERING, Playback.Status.OPENING -> { stalledFor++; if (stalledFor >= 10) "The stream stalled" else null }
                else -> { stalledFor = 0; null }
            } ?: continue
            stalledFor = 0
            val untried = item.lineup.filter { it.id !in tried }
            val next = untried.firstOrNull { Matcher.country(it) in listOf<String?>("USA", "Canada") } ?: untried.firstOrNull()
            if (next == null) { message("$why. No other streams left to try."); break }
            tried = tried + next.id
            automatic = true
            model.play(next, item.gameTitle, item.lineup)
            message("$why. Switched to ${next.name}")
            break
        }
    }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }

    // See-through: the video is drawn underneath by the shell (the same view as the corner player).
    Box(
        Modifier.fillMaxSize().focusRequester(focus).focusable()
            .onKeyEvent { e ->
                val centreKey = e.key.nativeKeyCode in listOf(KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER)
                if (e.type == KeyEventType.KeyUp && centreKey && centrePending) {
                    centrePending = false
                    if (!centreHeld && showDetails) {
                        showDetails = false
                        recents.getOrNull(picked)?.let { model.play(it.channel, it.gameTitle, it.lineup) }
                    }
                    centreHeld = false
                    return@onKeyEvent true
                }
                if (e.type != KeyEventType.KeyDown) return@onKeyEvent false
                if (showTracks) {
                    // The picker has the remote (Back closes it).
                    val lines = trackLines()
                    val choices = lines.indices.filter { lines[it].choice != null }
                    val at = choices.indexOf(trackLine).coerceAtLeast(0)
                    tracksTick++
                    return@onKeyEvent when (e.key.nativeKeyCode) {
                        KeyEvent.KEYCODE_DPAD_UP -> { trackLine = choices.getOrElse(at - 1) { choices.firstOrNull() ?: 0 }; true }
                        KeyEvent.KEYCODE_DPAD_DOWN -> { trackLine = choices.getOrElse(at + 1) { choices.lastOrNull() ?: 0 }; true }
                        KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER -> {
                            if (e.nativeKeyEvent.repeatCount == 0) {
                                choices.getOrNull(at)?.let { lines[it].choice }?.let { it.pick(); message(it.label) }
                                showTracks = false
                            }
                            true
                        }
                        KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_DPAD_RIGHT -> true
                        else -> false
                    }
                }
                if (centreKey && (centrePending || showDetails && picked >= 0)) {
                    if (e.nativeKeyEvent.repeatCount == 0) {
                        centrePending = true
                        centreHeld = false
                    } else if (centrePending && !centreHeld) {
                        centreHeld = true
                        showDetails = false
                        recents.getOrNull(picked)?.let { model.alongsideFromHistory(it) }
                    }
                    detailsTick++; poke++
                    return@onKeyEvent true
                }
                when (e.key.nativeKeyCode) {
                    KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_CHANNEL_UP -> { model.step(-1); poke++; true }
                    KeyEvent.KEYCODE_DPAD_DOWN, KeyEvent.KEYCODE_CHANNEL_DOWN -> { model.step(1); poke++; true }
                    KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, KeyEvent.KEYCODE_MEDIA_PLAY, KeyEvent.KEYCODE_MEDIA_PAUSE -> {
                        Playback.togglePause(); poke++; true
                    }
                    KeyEvent.KEYCODE_MEDIA_REWIND, KeyEvent.KEYCODE_MEDIA_FAST_FORWARD, KeyEvent.KEYCODE_MEDIA_SKIP_BACKWARD, KeyEvent.KEYCODE_MEDIA_SKIP_FORWARD -> {
                        val forward = e.key.nativeKeyCode == KeyEvent.KEYCODE_MEDIA_FAST_FORWARD || e.key.nativeKeyCode == KeyEvent.KEYCODE_MEDIA_SKIP_FORWARD
                        // Held: a step for every few repeats.
                        if (e.nativeKeyEvent.repeatCount % 4 == 0 && !Playback.step(forward) && e.nativeKeyEvent.repeatCount == 0)
                            message(if (TimeShift.needsPremium) "Rewinding live TV is available with Premium" else if (forward) "This is live" else if (TimeShift.available) "Nothing saved to go back to yet" else "This channel can't be rewound")
                        poke++; true
                    }
                    KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER -> {
                        // 3.64/3.92: while Clutch Alert shows, OK watches (or dismisses if X is selected via Right).
                        if (!showDetails && model.bannerUp) {
                            if (model.clutchDismissSelected) model.dismissBanner() else model.watchBanner()
                            poke++; return@onKeyEvent true
                        }
                        // 3.159: paused, OK plays (remotes without a Play/Pause button).
                        if (!showDetails && paused) { Playback.togglePause(); poke++; return@onKeyEvent true }
                        if (showDetails) {
                            // The strip is showing: reconnect, clear the list (the bin), or play the picked stream.
                            showDetails = false
                            when (picked) {
                                -3 -> {
                                    val lines = trackLines()
                                    trackLine = lines.indexOfFirst { it.choice?.selected == true }
                                        .takeIf { it >= 0 } ?: lines.indexOfFirst { it.choice != null }.coerceAtLeast(0)
                                    showTracks = true
                                    tracksTick++
                                }
                                -5 -> Playback.goLive()
                                -4 -> if (TimeShift.needsPremium) Premium.open(Premium.Feature.PAUSE) else Playback.togglePause()
                                -2 -> { Playback.reconnect(); message("Reconnecting…") }
                                -1 -> model.clearWatched()
                                else -> recents[picked].let { model.play(it.channel, it.gameTitle, it.lineup) }
                            }
                        } else {
                            recentIndex = if (recents.isEmpty()) -2 else 0
                            showDetails = true
                        }
                        detailsTick++; poke++; true
                    }
                    KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_DPAD_RIGHT -> {
                        if (showDetails) {
                            val d = if (e.key.nativeKeyCode == KeyEvent.KEYCODE_DPAD_LEFT) -1 else 1
                            recentIndex = stripItems[(stripItems.indexOf(picked) + d).coerceIn(0, stripItems.size - 1)]
                            detailsTick++
                        } else if (shifted && TimeShift.canMove && !model.bannerUp) {
                            if (e.nativeKeyEvent.repeatCount % 4 == 0) Playback.step(forward = e.key.nativeKeyCode == KeyEvent.KEYCODE_DPAD_RIGHT)
                        } else if (model.bannerUp) {
                            // 3.92: Left highlights Watch, Right highlights X dismiss on the Clutch Alert banner.
                            model.clutchDismissSelected = e.key.nativeKeyCode == KeyEvent.KEYCODE_DPAD_RIGHT
                        } else if (e.nativeKeyEvent.repeatCount == 0) {
                            // 2.65: left or right flips straight back to the stream watched just before (press again
                            // to flip back). Held keys don't repeat it, so the one connection opens one stream at a time.
                            recents.firstOrNull()?.let {
                                model.play(it.channel, it.gameTitle, it.lineup)
                                message("Back to ${it.channel.name}")
                            }
                        }
                        poke++; true
                    }
                    else -> false
                }
            }
    ) {
        Box(Modifier.align(Alignment.Center)) {
            when (Playback.status) {
                Playback.Status.FAILED -> Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Icon(Icons.Filled.Warning, null, tint = Theme.accent, modifier = Modifier.size(32.dp))
                    Label("This stream couldn't be opened.", size = 15.sp, color = Theme.soft)
                    Label(if (item.lineup.size > 1) "Press up or down for another stream." else "Press Back to choose another channel.",
                        size = 13.sp, color = Theme.muted)
                }
                Playback.Status.ENDED -> Label("The stream stopped. Press up or down for another stream.", size = 15.sp, color = Theme.soft)
                Playback.Status.PAUSED -> Icon(Icons.Filled.Pause, null, tint = Theme.text.copy(alpha = 0.85f), modifier = Modifier.size(44.dp))
                else -> {}
            }
        }
        flip?.let {
            Box(Modifier.align(Alignment.BottomCenter).padding(bottom = 30.dp).clip(RoundedCornerShape(20.dp))
                .background(Color.Black.copy(alpha = 0.75f)).padding(horizontal = 16.dp, vertical = 9.dp)) {
                Label(it, size = 14.sp, weight = FontWeight.SemiBold)
            }
        }
        // 3.71/3.81 (Sunny): channel info bar at the top with playback stats directly under the resolution/fps chips
        // on the top-right; previously watched history strip along the bottom.
        Column(Modifier.align(Alignment.TopCenter).fillMaxWidth()) {
        if (showInfo || showDetails) {
            Row(
                Modifier.fillMaxWidth()
                    .background(Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.85f), Color.Transparent)))
                    .padding(horizontal = 40.dp, vertical = 22.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                ChannelIcon(item.channel.icon, 36.dp)
                Column(Modifier.weight(1f)) {
                    Label(model.playerTitle(item), size = 17.sp, weight = FontWeight.Bold)
                    Label(if (item.lineup.size > 1) "${item.channel.name} · $pos of ${item.lineup.size} · Press up or down to switch"
                          else item.channel.name, size = 12.sp, color = Theme.soft)
                }
                if (Playback.resolution.isNotEmpty()) Badge(Playback.resolution)
                if (Playback.hdr.isNotEmpty()) Badge(Playback.hdr)
                if (Playback.frameRate > 0) Badge(Playback.fpsLabel(Playback.frameRate))
                if (Playback.audio.isNotEmpty()) Badge(Playback.audio)
            }
        }
        if (model.settings.statsForNerds && showDetails) {
            Box(Modifier.fillMaxWidth().padding(top = 6.dp, end = 40.dp), contentAlignment = Alignment.TopEnd) {
                LiveStatsBox(scale = 1.25f)
            }
        }
        }
        if (shifted && !showDetails && !showTracks && (paused || showInfo)) TimeShiftBar(paused,
            Modifier.align(Alignment.BottomCenter).padding(bottom = if (flip == null) 30.dp else 78.dp).width(520.dp),
            hint = when {
                paused && TimeShift.canMove -> "OK to play · Left and right move 10 seconds"
                paused -> "OK to play"
                else -> "Left and right move 10 seconds · OK for back to live"
            })
        if (showTracks) TrackPicker(trackLines(), trackLine, Modifier.align(Alignment.CenterEnd).padding(end = 40.dp))
        if (showDetails) {
            Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth()
                .background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.8f))))
                .padding(horizontal = 40.dp, vertical = 20.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Label(when (picked) {
                    -3 -> "${trackTitle().uppercase()} · OK"
                    -5 -> "BACK TO LIVE · OK"
                    -4 -> if (TimeShift.needsPremium) "PAUSE AND REWIND · PREMIUM · OK" else if (paused) "PLAY · OK" else "PAUSE · OK"
                    -2 -> "RECONNECT TO THIS STREAM · OK"
                    -1 -> "CLEAR RECENT STREAMS · OK"
                    else -> if (model.settings.multiview) "RECENTLY WATCHED · OK TO SWITCH · HOLD OK TO WATCH ALONGSIDE"
                            else "RECENTLY WATCHED · OK TO SWITCH"
                }, size = 9.sp, weight = FontWeight.Bold, color = Theme.muted)
                // 2.66: 4 cards fit across; up to 10 scroll into view as left/right moves along.
                val stripState = rememberLazyListState()
                LaunchedEffect(picked) {
                    val at = stripItems.indexOf(picked).coerceAtLeast(0)
                    val info = stripState.layoutInfo
                    val seen = info.visibleItemsInfo.firstOrNull { it.index == at }
                    when {
                        seen == null -> stripState.animateScrollToItem(at)
                        seen.offset < info.viewportStartOffset -> stripState.animateScrollBy((seen.offset - info.viewportStartOffset).toFloat())
                        seen.offset + seen.size > info.viewportEndOffset ->
                            stripState.animateScrollBy((seen.offset + seen.size - info.viewportEndOffset).toFloat())
                    }
                }
                LazyRow(state = stripState, userScrollEnabled = false, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (LiveTracks.available) this.item { TracksButton(picked = picked == -3) }
                    if (TimeShift.available || TimeShift.needsPremium) this.item { PauseButton(paused, picked = picked == -4) }
                    if (TimeShift.behind > 0) this.item { LiveButton(picked = picked == -5) }
                    this.item { ReconnectButton(picked = picked == -2) }
                    if (recents.isNotEmpty()) this.item { ClearRecentButton(picked = picked == -1) }
                    itemsIndexed(recents, key = { _, r -> r.channel.id }) { i, r ->
                        RecentCard(model, r, picked = i == picked, width = 190.dp)
                    }
                }
            }
        }
    }
}

/** Clears the recent streams: a bin at the left of the strip, as see-through as the cards. */
@Composable
fun ClearRecentButton(picked: Boolean, modifier: Modifier = Modifier) =
    StripIcon(Icons.Filled.Delete, "Clear recent streams", picked, modifier)

/** The audio and subtitles picker (3.158), only when the channel has a choice: first in the strip. */
@Composable
fun TracksButton(picked: Boolean, modifier: Modifier = Modifier) =
    StripIcon(if (LiveTracks.text.isEmpty()) Icons.Filled.Audiotrack else Icons.Filled.Subtitles, trackTitle(), picked, modifier)

/** "Audio language", "Subtitles" or both, by what the channel has. */
fun trackTitle(): String = when {
    LiveTracks.text.isEmpty() -> "Audio language"
    LiveTracks.audio.isEmpty() -> "Subtitles"
    else -> "Audio and subtitles"
}

/** 3.159: pause or play a live channel, for remotes without a Play/Pause button. */
@Composable
fun PauseButton(paused: Boolean, picked: Boolean, modifier: Modifier = Modifier) =
    StripIcon(if (paused) Icons.Filled.PlayArrow else Icons.Filled.Pause, if (paused) "Play" else "Pause", picked, modifier, locked = TimeShift.needsPremium)

/** Back to the live moment, when behind it. */
@Composable
fun LiveButton(picked: Boolean, modifier: Modifier = Modifier) =
    StripIcon(Icons.Filled.SkipNext, "Back to live", picked, modifier)

/** Closes and reopens the stream (for a feed that's stuck or looping). */
@Composable
fun ReconnectButton(picked: Boolean, modifier: Modifier = Modifier) =
    StripIcon(Icons.Filled.Refresh, "Reconnect", picked, modifier)

@Composable
private fun StripIcon(icon: androidx.compose.ui.graphics.vector.ImageVector, description: String, picked: Boolean,
                      modifier: Modifier, locked: Boolean = false) {
    Box(modifier.size(38.dp).clip(RoundedCornerShape(10.dp))
        .background(Color.Black.copy(alpha = if (picked) 0.35f else 0.18f))
        .border(if (picked) 2.dp else 1.dp, if (picked) Theme.accent else Color.White.copy(alpha = 0.08f), RoundedCornerShape(10.dp)),
        contentAlignment = Alignment.Center) {
        Icon(icon, description, tint = Color.White.copy(alpha = if (picked) 0.9f else 0.6f), modifier = Modifier.size(18.dp))
        if (locked) Icon(Icons.Filled.Lock, "Premium", tint = Theme.accent, modifier = Modifier.align(Alignment.BottomEnd).padding(3.dp).size(11.dp))
    }
}

/**
 * A recently watched stream in full screen: channel logo, what was on (or the game), the channel, and the
 * resolution, HDR, frame rate and sound last seen on it. Mostly see-through.
 */
@Composable
fun RecentCard(model: AppModel, recent: NowPlaying, picked: Boolean, width: androidx.compose.ui.unit.Dp,
               modifier: Modifier = Modifier) {
    val id = recent.channel.id
    val tags = listOfNotNull(model.measuredQuality[id], model.measuredHdr[id],
        model.measuredFrameRate[id]?.let { Playback.fpsLabel(it) }, model.measuredAudio[id]).filter { it.isNotEmpty() }
    Row(modifier.width(width).clip(RoundedCornerShape(12.dp))
        .background(Color.Black.copy(alpha = if (picked) 0.4f else 0.22f))
        .border(if (picked) 2.dp else 1.dp, if (picked) Theme.accent else Color.White.copy(alpha = 0.08f), RoundedCornerShape(12.dp))
        .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        ChannelIcon(recent.channel.icon, 28.dp)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Label(model.playerTitle(recent), size = 12.sp, weight = FontWeight.SemiBold, color = Color.White, maxLines = 1)
            Label(recent.channel.name, size = 10.sp, color = Color.White.copy(alpha = 0.7f), maxLines = 1, translate = false)
            if (tags.isNotEmpty()) Row(Modifier.padding(top = 2.dp).horizontalScroll(rememberScrollState(), enabled = false),
                horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                tags.forEach { Badge(it, fill = Color.White.copy(alpha = 0.12f), color = Color.White.copy(alpha = 0.85f)) }
            }
        }
    }
}

// MARK: Home

/**
 * Home, like the Apple TV app: Live Now and the sports down the left, games on the right. Moving onto a sport shows
 * its games; clicking a game opens its streams. Coming back from the games lands on the sport you left.
 */
@Composable
fun HomeScreen(model: AppModel) {
    val back = model.returnToGame
    val side = remember { FocusTargets() }
    val pane = remember { FocusTargets() }
    var lastGame by remember { mutableStateOf(back) }
    // 3.144 (Sunny): the card you were last on, per sport page. Right from the side list returns to that card (the
    // top card the first time), never a card left over from another sport (which landed mid-page).
    val lastBySelection = remember { mutableMapOf<HomeSelection, String>() }
    // Pressing down from the tabs lands on the first game (left goes to the sports); with no games, on the sports.
    var firstGame by remember { mutableStateOf<String?>(null) }
    // Live Now isn't listed any more (each sport shows its live games): it stands for the first sport.
    val sports = model.orderedSports()
    val liveCount = model.liveGameCount
    LaunchedEffect(model.homeSelection, sports.firstOrNull(), liveCount) {
        val top = sports.firstOrNull() ?: return@LaunchedEffect
        val following = !model.pickedSport && System.currentTimeMillis() - model.openedAt < 90_000
        val emptySpecial = model.homeSelection == HomeSelection.LiveNow && liveCount == 0
        // 3.135 (Sunny): until you pick a sport yourself the selector sits on Live Now when something is live (the top
        // sport otherwise), however the sports reorder or the games arrive while it loads.
        val want: HomeSelection = if (liveCount > 0) HomeSelection.LiveNow else HomeSelection.OfSport(top)
        val onDefault = model.homeSelection is HomeSelection.LiveNow || model.homeSelection is HomeSelection.OfSport
        if (emptySpecial || (following && onDefault && model.homeSelection != want)) {
            model.homeSelection = if (emptySpecial) HomeSelection.OfSport(top) else want
            // 3.70: Move the highlight whenever it changes while loading, even if
            // Compose hadn't reported sideFocused yet when the first games arrived.
            if (model.openGameId == null && !model.tabsFocused) {
                androidx.compose.runtime.withFrameNanos { }
                val key = if (model.homeSelection == HomeSelection.LiveNow) "live" else top.name
                if (!side.focus(key)) { delay(50); side.focus(key) }
            }
        }
    }

    // 3.11 (Sunny): while Home was still loading, focus could land on the bottom sport (Live Now has no row, so
    // the list fell back to the nearest one) and then jump to the top once the games came in. Live Now now stands
    // for the top sport here too, so the highlight starts at the top and stays there.
    fun sideKey(): String = sidebarKey(model.homeSelection).ifEmpty { sports.firstOrNull()?.name ?: "" }
    // 3.11 (Sunny): no league menu beside the sports any more; a sport shows all its leagues, one under the other.
    // Back from the games: the selected sport.
    LaunchedEffect(Unit) {
        model.focusMoves.collect { if (it == "side") side.focus(sideKey()) }
    }
    // 3.140 (Sunny): reopened on Sports: focus goes straight back to the game you were on (the first game if it's gone),
    // or to the sports list, as soon as they're on screen; then the reopen cover comes off.
    LaunchedEffect(model.restoreHome) {
        val want = model.restoreHome ?: return@LaunchedEffect
        val started = System.currentTimeMillis()
        val until = started + AppModel.COVER_MS
        var gamesSeenAt = 0L
        while (System.currentTimeMillis() < until) {
            androidx.compose.runtime.withFrameNanos { }
            val key = when {
                !want.startsWith("game:") -> null
                want in pane.live -> want
                firstGame == "" -> null   // every league folded (3.152): the sports list, without waiting
                // Not there (finished and dropped, or further down): the first game, once the list has settled.
                firstGame != null -> {
                    if (gamesSeenAt == 0L) gamesSeenAt = System.currentTimeMillis()
                    if (System.currentTimeMillis() - gamesSeenAt > 600) "game:$firstGame" else continue
                }
                // Today's games arrive a moment after the channels (scores are fetched after the saved lists load).
                System.currentTimeMillis() - started < 3000 -> continue
                else -> null   // no games here: the sports list
            }
            Dbg.log("home restore $want try $key live=${key != null && key in pane.live} homeFocus=${model.homeFocus}")
            if (key != null) { if (pane.focus(key)) { androidx.compose.runtime.withFrameNanos { }; if (model.homeFocus == key) break } }
            else if (model.orderedSports().isNotEmpty() && side.focus(sideKey())) { androidx.compose.runtime.withFrameNanos { }; if (model.sideFocused) break }
        }
        Dbg.log("home restore end homeFocus=${model.homeFocus}")
        // Cover off first: restoreHome is this effect's key, so clearing it ends the effect.
        androidx.compose.runtime.withFrameNanos { }
        model.ready()
        model.restoreHome = null
    }
    // Back from a game: focus goes to its card.
    LaunchedEffect(Unit) {
        val id = model.returnToGame ?: return@LaunchedEffect
        model.returnToGame = null
        repeat(10) {
            if (it == 0) androidx.compose.runtime.withFrameNanos { } else delay(50)
            if (pane.focus("game:$id")) { model.unlockRail(); return@LaunchedEffect }
        }
    }

    // The sports (and leagues) on top of the player (the same width, both starting at the left end of the now-playing
    // bar), the games to the right, down to the bottom of the screen beside the player.
    Row(Modifier.fillMaxSize().padding(end = Theme.margin)
        .enterAt { firstGame?.let { "game:$it" }?.takeIf { it in pane.live }?.let { pane[it] } ?: side[sideKey()] }) {
        Row(Modifier.width(Theme.playerWidth).padding(bottom = topInset(model)).leftPanel(model)
            .onFocusChanged { model.sideFocused = it.hasFocus; if (it.hasFocus) model.homeFocus = "side" }
            .enterAt { side[sideKey()] }) {
            SportList(model, side, compact = false,
                modifier = Modifier.weight(1f).enterAt { side[sideKey()] })
        }
        Spacer(Modifier.width(16.dp))
        GamesPane(model, pane, onOpen = { lastGame = it; model.openGame(it) }, onFocusGame = { lastGame = it; lastBySelection[model.homeSelection] = it; model.homeFocus = "game:$it" },
            onFirst = { firstGame = it },
            modifier = Modifier.weight(1f).enterAt {
                lastBySelection[model.homeSelection]?.let { "game:$it" }?.takeIf { it in pane.live }?.let { pane[it] }
                    ?: firstGame?.let { "game:$it" }?.takeIf { it in pane.live }?.let { pane[it] } ?: pane["game:$lastGame"] })
    }
}

private fun sidebarKey(s: HomeSelection): String = when (s) {
    is HomeSelection.LiveNow -> "live"
    is HomeSelection.OfSport -> s.sport.name
    is HomeSelection.OfLeague -> League.all.firstOrNull { it.id == s.leagueId }?.sport?.name ?: ""
    is HomeSelection.AllLeagues -> s.sport.name
    is HomeSelection.Finished -> s.sport.name
}

private fun selectedSport(s: HomeSelection): Sport? = when (s) {
    is HomeSelection.OfSport -> s.sport
    is HomeSelection.OfLeague -> League.all.firstOrNull { it.id == s.leagueId }?.sport
    is HomeSelection.AllLeagues -> s.sport
    is HomeSelection.Finished -> s.sport
    else -> null
}

@Composable
private fun SportList(model: AppModel, targets: FocusTargets, compact: Boolean, onRight: () -> Boolean = { false }, modifier: Modifier) {
    val sports = model.orderedSports()
    val favs = model.settings.favoriteSet
    val open = selectedSport(model.homeSelection)
    // Moving through the list shows a sport's games once you stop on it, so passing several sports doesn't draw
    // the games for each one. Clicking, or pressing right into the games, is instant.
    val settle = rememberSettle()
    // Holding the select button on a sport: favourite or hide it.
    var prompt by remember { mutableStateOf<HoldPrompt?>(null) }
    prompt?.let { p -> HoldMenu(p) { prompt = null } }
    // 3.70: Only mark pickedSport on explicit user action (click or D-pad key), not passive initial focus while loading.
    fun choose(s: HomeSelection, now: Boolean) {
        if (!now && !model.pickedSport) return
        if (now && model.homeSelection != s) model.pickedSport = true
        val apply = { if (model.homeSelection != s) model.homeSelection = s }
        if (now) settle.now(apply) else settle.later(apply)
    }
    val focusManager = androidx.compose.ui.platform.LocalFocusManager.current
    val scope = rememberCoroutineScope()
    Column(modifier.fillMaxHeight().onPreviewKeyEvent { e ->
            if (e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
            when (e.key.nativeKeyCode) {
                KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN -> {
                    model.pickedSport = true
                    return@onPreviewKeyEvent false
                }
                KeyEvent.KEYCODE_DPAD_RIGHT -> {
                    model.pickedSport = true
                }
                else -> return@onPreviewKeyEvent false
            }
            // Right: show the sport you stopped on first, then into its leagues (when it has several) or its games.
            val flushed = settle.flush()
            when {
                onRight() -> true
                flushed -> {
                    scope.launch {
                        androidx.compose.runtime.withFrameNanos { }
                        androidx.compose.runtime.withFrameNanos { }
                        focusManager.moveFocus(FocusDirection.Right)
                    }
                    true
                }
                else -> false
            }
        }
        .verticalScroll(rememberScrollState()).padding(top = 3.dp, bottom = 8.dp), // 3.105: first row lines up with the rail's first icon
        verticalArrangement = Arrangement.spacedBy(3.dp)) {
        // 3.69/3.79: Live Now at the top (Today only, shown when there are live games), then the sports.
        val liveCount = model.liveGameCount
        var firstGroup = true
        if (liveCount > 0) {
            key("live") {
                SportRow(targets, "live", Icons.Filled.Sensors, "Live Now", liveCount, liveCount, "",
                    compact, selected = model.homeSelection == HomeSelection.LiveNow,
                    onFocus = { if (model.homeSelection != HomeSelection.LiveNow) choose(HomeSelection.LiveNow, false) else settle.cancel() }) {
                    if (model.homeSelection != HomeSelection.LiveNow) choose(HomeSelection.LiveNow, true)
                }
            }
            firstGroup = false
        }
        val home = model.home
        for (group in listOf(home.scoreSports, home.channelSports, home.emptySports)) {
            if (group.isEmpty()) continue
            if (!firstGroup) Box(Modifier.fillMaxWidth().padding(horizontal = if (compact) 6.dp else 10.dp, vertical = 5.dp).height(1.dp).background(Theme.border))
            firstGroup = false
            for (sport in group) key(sport.name) {
                val games = model.games(sport)
                val channelOnly = sport in home.channelSports
                SportRow(targets, sport.name, sport.icon, sport.title, if (channelOnly) 0 else games.count { it.state == GameState.LIVE },
                    games.size, when { games.isEmpty() -> "No games"; channelOnly -> "Channels"
                        model.homeDay > 0 -> "${games.size} games"; else -> "${games.size} today" },
                    compact, selected = open == sport, favorite = sport in favs, dimmed = games.isEmpty(),
                    onHold = {
                        val fav = sport in favs
                        prompt = HoldPrompt(sport.title, listOf(
                            HoldOption(if (fav) "Remove from Favourites" else "Add to Favourites",
                                if (fav) Icons.Filled.HeartBroken else Icons.Filled.Favorite) { model.toggleFavoriteSport(sport) },
                            HoldOption("Hide", Icons.Filled.VisibilityOff) {
                                model.setSportHidden(sport, true)
                                if (open == sport) model.homeSelection = HomeSelection.LiveNow
                                model.notice = "${sport.title} is hidden. Settings › Sports brings it back."
                            }))
                    },
                    // Coming back to the sport whose league you picked on the right keeps that league.
                    onFocus = { if (selectedSport(model.homeSelection) != sport) choose(HomeSelection.OfSport(sport), false) else settle.cancel() }) {
                    if (selectedSport(model.homeSelection) != sport) choose(HomeSelection.OfSport(sport), true)
                }
            }
        }
    }
}

/** Live games as an orange number; otherwise today's count. Moving onto a row shows its games. */
@Composable
private fun SportRow(
    targets: FocusTargets, key: String, icon: androidx.compose.ui.graphics.vector.ImageVector, name: String, live: Int,
    total: Int, detail: String, compact: Boolean, selected: Boolean, favorite: Boolean = false, dimmed: Boolean = false,
    onFocus: () -> Unit = {}, onHold: (() -> Unit)? = null, select: () -> Unit
) {
    TvButton(onClick = select, selected = selected, onFocus = onFocus, onLongClick = onHold,
        modifier = Modifier.fillMaxWidth().tracked(targets, key).alpha(if (dimmed) 0.5f else 1f)) { focused ->
        val color = if (focused) Theme.bg else Theme.text
        if (compact) {
            // Folded (the leagues are out): just the icon, orange for the sport you're in, a dot when it has live games.
            Box(Modifier.fillMaxWidth().height(34.dp), contentAlignment = Alignment.Center) {
                Icon(icon, contentDescription = name, tint = if (focused) Theme.bg else if (selected) Theme.accent else Theme.muted,
                    modifier = Modifier.size(18.dp))
                if (live > 0) Box(Modifier.align(Alignment.TopEnd).padding(top = 5.dp, end = 7.dp).size(6.dp)
                    .clip(RoundedCornerShape(3.dp)).background(Theme.accent))
            }
        } else Row(Modifier.padding(horizontal = 10.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(icon, contentDescription = name, tint = color, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(10.dp))
            Label(name, size = 14.sp, weight = FontWeight.SemiBold, color = color)
            if (favorite) {
                Spacer(Modifier.width(5.dp))
                Icon(Icons.Filled.Favorite, null, tint = Theme.accent, modifier = Modifier.size(10.dp))
            }
            Spacer(Modifier.weight(1f).widthIn(min = 6.dp))
            if (live > 0) Badge("$live", fill = Theme.accent, color = Theme.onAccent)
            // 3.124 (Sunny): one badge shape for counts: orange when live, grey otherwise (was "1 today" text).
            else if (detail.endsWith(" today") || detail.endsWith(" games"))
                Badge(detail.substringBefore(' '), fill = if (focused) Theme.bg.copy(alpha = 0.12f) else Color.White.copy(alpha = 0.1f), color = color)
            else Label(detail, size = 11.sp, color = color.copy(alpha = 0.8f))
        }
    }
}

private data class PaneSection(val id: String, val title: String, val icon: androidx.compose.ui.graphics.vector.ImageVector?,
                               val league: League?, val games: List<Game>)

private fun sortedGames(games: List<Game>) = games.sortedWith(
    GameProgress.order)

@Composable
private fun GamesPane(model: AppModel, targets: FocusTargets, onOpen: (String) -> Unit, onFocusGame: (String) -> Unit,
                      onFirst: (String?) -> Unit = {}, modifier: Modifier) {
    val selection = model.homeSelection
    val sport = selectedSport(selection)
    // Worked out again only when the games, the selection or a setting it reads changes, not on every focus move.
    val sections: List<PaneSection> by remember(selection) { derivedStateOf { when (selection) {
        // Only games that are live right now, under a heading per league (NBA, NCAA, NFL...), like a sport's page.
        is HomeSelection.LiveNow -> model.orderedSports().flatMap { s -> model.leagues(s) }.mapNotNull { l ->
            val live = model.gamesIn(l.id).filter { it.state == GameState.LIVE && !it.id.startsWith("guide-") }
            if (live.isEmpty()) null else PaneSection(l.id, l.name, null, l, sortedGames(live))
        }
        // Every league with games that day, most popular first; which of them show is up to the chips (3.165, below).
        else -> selectedSport(selection)?.let { model.leagues(it) }.orEmpty().mapNotNull { l ->
            val g = model.gamesIn(l.id)
            if (g.isEmpty()) null else PaneSection(l.id, l.name, null, l, sortedGames(g))
        }
    } } }
    // A sport with no live scores but channels (pickleball): its channels as an EPG list, not score cards.
    if (sport != null && sport in model.home.channelSports) {
        SportChannels(model, sport, targets, modifier)
        return
    }
    // 2.62: finished games are back under their own league, always after its live and upcoming games (sortedGames).
    val listed = sections.filter { it.games.isNotEmpty() }
    // 3.165 (Sunny): a sport whose games don't all fit on one screen gets league chips above them and shows one league at
    // a time (the most popular one first). When they fit there are no chips, just every league under its heading.
    val screen = androidx.compose.ui.platform.LocalConfiguration.current
    val chips = selection != HomeSelection.LiveNow && needsLeagueChips(listed.map { it.games }, screen.screenWidthDp, screen.screenHeightDp,
        model.settings.futureDays)
    val chosen: String? = when {
        !chips || selection is HomeSelection.AllLeagues -> null
        else -> (selection as? HomeSelection.OfLeague)?.leagueId?.takeIf { id -> listed.any { it.id == id } } ?: listed.first().id
    }
    // The chosen league's name is on its chip, so it needs no heading.
    val open = if (chosen == null) listed else listed.filter { it.id == chosen }.map { it.copy(title = "") }
    // NFL RedZone (2.41): while any NFL game is live, a card at the top of Football / NFL that opens a game screen of
    // its channels, grouped like any game's streams.
    val nflLive = selection.let { it is HomeSelection.LiveNow || selectedSport(it) == Sport.FOOTBALL ||
        (it is HomeSelection.OfLeague && it.leagueId == "nfl") } && (chosen == null || chosen == "nfl") && model.gamesIn("nfl").any { it.state == GameState.LIVE }
    val redZone = if (nflLive) model.redZoneGame() else null
    // 3.150 (Sunny): RedZone sits at the top of the NFL league's own cards, not above the whole list.
    val rzInNfl = redZone != null && open.any { it.id == "nfl" }
    // 3.165 (Sunny): leagues fold on Live Now only; a sport's own page always shows them.
    val collapsed = if (selection == HomeSelection.LiveNow) model.settings.collapsedLeagueSet else emptySet()
    val first = (if (rzInNfl && open.first().id != "nfl") null else redZone?.id) ?:
        // 3.152: a folded league has no cards on screen. "" = there are games, but every league is folded.
        open.firstOrNull { it.league == null || it.id !in collapsed }?.games?.firstOrNull()?.id ?: if (open.isEmpty()) null else ""
    SideEffect { onFirst(first) }
    val firstKey = rememberUpdatedState(first)
    val paneScope = rememberCoroutineScope()
    // Right on the last card of a row goes nowhere (no jumping to another tab).
    // 3.165: said outright, since the selected card is slightly bigger and the search then found the heading above it.
    val rowEnd = Modifier.focusProperties { right = FocusRequester.Cancel }
    // Hold select on a score card (2.30): Watch alongside (multiview), while a stream plays.
    var prompt by remember { mutableStateOf<HoldPrompt?>(null) }
    prompt?.let { p -> HoldMenu(p) { prompt = null } }
    val alongside = model.canWatchAlongside
    // Hold select on a card: Watch alongside (while a stream plays), and Hide this league (3.11: it was on the league
    // menu, which is gone; Settings › Sports brings it back).
    fun leagueHold(l: League, folded: Boolean?) = HoldPrompt(l.label, listOfNotNull(
        if (folded == null) null else HoldOption(if (folded) "Show scores" else "Minimise scores", if (folded) Icons.Filled.ExpandMore else Icons.Filled.ExpandLess) {
            model.settings.toggleLeagueCollapsed(l.id) },
        HoldOption("Hide ${l.label}", Icons.Filled.VisibilityOff) {
            if (model.homeSelection == HomeSelection.OfLeague(l.id)) model.homeSelection = HomeSelection.OfSport(l.sport)
            model.setLeagueHidden(l.id, true)
            // Its chip is gone: carry on from the first game left, not from wherever focus falls.
            if (folded == null) paneScope.launch { delay(150); targets.focus("game:${firstKey.value}") }
            model.notice = "${l.label} is hidden. Settings › Sports brings it back."
        }))
    fun cardHold(game: Game, canAlongside: Boolean) = HoldPrompt(game.title, listOfNotNull(
        if (model.canAlert(game)) HoldOption(if (model.hasAlert(game.id)) "Turn off start alert" else "Alert me when it starts",
            if (model.hasAlert(game.id)) Icons.Filled.NotificationsOff else Icons.Filled.NotificationsActive) { model.toggleAlert(game) } else null,
        if (canAlongside) HoldOption("Watch alongside", if (Premium.locked(Premium.Feature.MULTIVIEW)) Icons.Filled.Lock else Icons.Filled.ViewColumn) { model.watchAlongside(game.id) } else null,
        HoldOption("Hide ${game.league.label}", Icons.Filled.VisibilityOff) {
            if (model.homeSelection == HomeSelection.OfLeague(game.league.id)) model.homeSelection = HomeSelection.OfSport(game.league.sport)
            model.setLeagueHidden(game.league.id, true)
            model.notice = "${game.league.label} is hidden. Settings › Sports brings it back."
        }))
    // An EPG-like list, like the channel sports: a row per game (status, the teams and scores), under a heading per
    // league. It runs to the bottom of the screen, under the now-playing bar.
    BehindPlayerBar(model) {
    BoxWithConstraints(modifier.fillMaxHeight()) {
    // Score cards, as many to a row as fit (each at least CARD_MIN_WIDTH wide).
    val cols = maxOf(1, ((maxWidth - 8.dp) / (CARD_MIN_WIDTH + 8.dp)).toInt())
    // One list item per row of cards.
    val listScope = rememberCoroutineScope()
    // Focusing the first row of a section (or of the list) scrolls up far enough to show its heading, so the league
    // names above the cards are never cut off at the top.
    fun showHeading(rowKey: String, headed: Boolean, first: Boolean) {
        listScope.launch {
            androidx.compose.runtime.withFrameNanos { }
            val state = model.homeList
            val rowInfo = state.layoutInfo.visibleItemsInfo.firstOrNull { it.key == rowKey } ?: return@launch
            val target = if (first) 0 else if (headed) rowInfo.index - 1 else return@launch
            val shown = state.layoutInfo.visibleItemsInfo.firstOrNull { it.index == target }
            if (shown == null || shown.offset < state.layoutInfo.viewportStartOffset) state.animateScrollToItem(maxOf(0, target))
        }
    }
    // Another league or sport starts at its top: the list otherwise stays at the league you came from (All opened
    // halfway down). Not when the page opens, so coming back from a game keeps your place.
    val shownFor = remember { arrayOf(selection) }
    LaunchedEffect(selection) {
        if (shownFor[0] != selection) { shownFor[0] = selection; model.homeList.scrollToItem(0) }
    }
    // Up from the first game reaches the chip that's on, whichever card of the row you're on.
    val upToChips = if (chips) Modifier.onPreviewKeyEvent { e ->
        e.type == KeyEventType.KeyDown && e.key.nativeKeyCode == KeyEvent.KEYCODE_DPAD_UP && targets.focus("chip:${chosen ?: "all"}")
    } else Modifier
    fun LazyListScope.cardRows(games: List<Game>, prefix: String, headed: Boolean = false, first: Boolean = false) {
        // 3.84: Wider 2-card rows only for cricket/fighting or long cricket-style scores; 3 per row for everything else (e.g. NCAA).
        val rowCols = if (wideCards(games)) minOf(cols, 2) else cols
        items(games.chunked(rowCols), key = { "$prefix:${it.first().id}" }, contentType = { "cards" }) { row ->
            val firstRow = row.first().id == games.firstOrNull()?.id
            Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp, vertical = 4.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                row.forEachIndexed { i, game ->
                    val main = model.mainStreams(game.id)
                    GameCard(game, main.size, main.any { it.is4K }, later = model.homeDay > 0, alert = model.hasAlert(game.id), outlined = selection != HomeSelection.LiveNow,
                        modifier = Modifier.weight(1f).tracked(targets, "game:${game.id}")
                            .then(if (i == row.size - 1) rowEnd else Modifier)
                            // 3.144 (Sunny): Up from any card of a league's first row reaches its heading (the heading is
                            // centred, so the nearest-item search only found it from the middle card).
                            .then(if (firstRow && first && chips) upToChips else if (firstRow && headed && selection == HomeSelection.LiveNow) Modifier.onPreviewKeyEvent { e ->
                                e.type == KeyEventType.KeyDown && e.key.nativeKeyCode == KeyEvent.KEYCODE_DPAD_UP &&
                                    targets.focus("head:$prefix")
                            } else Modifier),
                        onHold = { prompt = cardHold(game, alongside && main.isNotEmpty() && game.state != GameState.FINISHED) },
                        onFocus = {
                            onFocusGame(game.id)
                            if (firstRow && (headed || first)) showHeading("$prefix:${row.first().id}", headed, first)
                        }) { if (model.homeDay > 0) model.notice = laterNotice(model, game) else onOpen(game.id) }
                }
                repeat(rowCols - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
    Column(Modifier.fillMaxHeight()) {
    // 3.64 (Sunny): Today and the next six days, above the scores (3.78/3.79: hidden on Live Now).
    // 3.165 (Sunny): Settings › Sports › Future days switches them off.
    if (selection != HomeSelection.LiveNow && model.settings.futureDays) DayTabs(model,
        // Down lands on the chip that's on, not the nearest one (which would switch league).
        onDown = if (chips) ({ targets.focus("chip:${chosen ?: "all"}") }) else null)
    if (chips && sport != null) LeagueChips(model, sport, listed, chosen, targets, onHold = { prompt = leagueHold(it, null) },
        onDown = { targets.focus("game:${firstKey.value}") })
    LazyColumn(Modifier.weight(1f), state = model.homeList, verticalArrangement = Arrangement.spacedBy(2.dp),
        contentPadding = PaddingValues(top = 6.dp, bottom = 6.dp + barInset(model))) {
        if (redZone != null && !rzInNfl) item(key = "rz", contentType = "redzone") {
            RedZoneBar(redZone, model.mainStreams(redZone.id).size, selection != HomeSelection.LiveNow,
                Modifier.padding(horizontal = 4.dp, vertical = 4.dp).tracked(targets, "game:${redZone.id}").then(upToChips),
                onFocus = { onFocusGame(redZone.id); showHeading("rz", false, true) }) { onOpen(redZone.id) }
        }
        // Only when there's nothing at all.
        if (open.isEmpty()) {
            item(key = "empty") {
                Label(when {
                    model.homeDay > 0 && model.dayLoading -> "Loading…"
                    model.homeDay > 0 -> "No games on ${model.dayTabs()[model.homeDay]}."
                    model.error != null -> model.error!!
                    model.loading && model.games.isEmpty() -> "Loading today's games…"
                    else -> "No games today."
                }, size = 14.sp, color = Theme.muted, maxLines = 3, modifier = Modifier.padding(10.dp))
            }
        }
        // 2.48 (Sunny): every league on its own row on the TVs (sharing rows, 2.43, stays on phones only).
        for (section in open) {
            // 3.11 (Sunny): the league's logo and name in the middle, with a faint line out to each side.
            // Shown even when the sport has only one league on screen (Sunny 2026-12-07).
            val folded = section.league != null && section.id in collapsed
            val gap = if (section == open.first()) 2.dp else 10.dp
            if (section.title.isNotEmpty() && selection != HomeSelection.LiveNow) item(key = "h:${section.id}", contentType = "title") {
                // 3.165: on a sport's own page nothing folds, so its headings are only names (one press less between leagues).
                LeagueHeading(model, section, Modifier.padding(start = 4.dp, end = 4.dp, top = gap, bottom = 3.dp), Theme.muted)
            } else if (section.title.isNotEmpty()) item(key = "h:${section.id}", contentType = "heading") {
                // 3.143 (Sunny): the heading takes focus. OK folds/unfolds this league's cards (remembered); hold offers Hide.
                TvButton(onClick = { if (section.league != null) model.settings.toggleLeagueCollapsed(section.id) },
                    onLongClick = section.league?.let { l -> { prompt = leagueHold(l, folded) } },
                    focusedFill = Theme.raised,
                    modifier = Modifier.fillMaxWidth().padding(start = 4.dp, end = 4.dp, top = gap, bottom = 3.dp)
                        .tracked(targets, "head:${section.id}")
                        // 3.144: Down from the heading goes to the league's first card (not whichever is nearest).
                        .onPreviewKeyEvent { e ->
                            !folded && e.type == KeyEventType.KeyDown && e.key.nativeKeyCode == KeyEvent.KEYCODE_DPAD_DOWN &&
                                targets.focus("game:${if (rzInNfl && section.id == "nfl") redZone!!.id else section.games.first().id}")
                        }) { focused ->
                    LeagueHeading(model, section, Modifier, if (focused) Theme.text else Theme.muted, folded)
                }
            }
            if (rzInNfl && section.id == "nfl") item(key = "rz", contentType = "redzone") {
                RedZoneBar(redZone!!, model.mainStreams(redZone.id).size, selection != HomeSelection.LiveNow,
                    Modifier.padding(horizontal = 4.dp, vertical = 4.dp).tracked(targets, "game:${redZone.id}").then(upToChips),
                    onFocus = { onFocusGame(redZone.id); showHeading("rz", false, true) }) { onOpen(redZone.id) }
            }
            // Same content type: switching sports reuses the rows already built (new text, same row) instead of
            // building new ones.
            if (!folded) cardRows(section.games, section.id, headed = section.title.isNotEmpty(),
                first = section == open.first() && redZone == null)
        }
    }
    }
    }
    }
}

private val CARD_MIN_WIDTH = 200.dp

/** The league's logo and name in the middle with a faint line out to each side; [folded] (Live Now) adds the arrow and count. */
@Composable
private fun LeagueHeading(model: AppModel, section: PaneSection, modifier: Modifier, color: Color, folded: Boolean? = null) {
    Row(modifier.fillMaxWidth().padding(horizontal = 4.dp, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
        Box(Modifier.weight(1f).height(1.dp).background(Theme.border))
        if (section.league != null) LeagueLogo(model, section.league, 15.dp)
        Label(section.title.uppercase(), size = 10.sp, weight = FontWeight.Bold, color = color)
        if (section.league != null && folded != null) {
            if (folded) Label("${section.games.size}", size = 10.sp, color = Theme.muted)
            Icon(if (folded) Icons.Filled.ExpandMore else Icons.Filled.ExpandLess, null, tint = color, modifier = Modifier.size(14.dp))
        }
        Box(Modifier.weight(1f).height(1.dp).background(Theme.border))
    }
}

/** 3.84: wider cards, two to a row, only for cricket, fighting and long cricket-style scores. */
private fun wideCards(games: List<Game>): Boolean = games.any { g ->
    g.league.sport == Sport.CRICKET || g.league.sport == Sport.FIGHTING || listOf(g.away, g.home).any { it.hasLongScore }
}

/**
 * 3.165 (Sunny): league chips only when a sport's leagues don't all fit on one TV screen. Worked out from the sizes of a
 * card row (102 dp), a league heading (35) and the day tabs (36), not measured, so the page never draws twice and the
 * chips don't come and go when a stream starts or a score changes.
 */
private fun needsLeagueChips(leagues: List<List<Game>>, screenWidth: Int, screenHeight: Int, dayTabs: Boolean): Boolean {
    if (leagues.size < 2) return false
    // The games' part of the screen: less the side menu, the sports list and the gaps.
    val cols = maxOf(1, (screenWidth - 56 - Theme.playerWidth.value.toInt() - 36) / (CARD_MIN_WIDTH.value.toInt() + 8))
    val height = leagues.sumOf { g ->
        val c = if (wideCards(g)) minOf(cols, 2) else cols
        35 + (g.size + c - 1) / c * 102
    }
    return height > screenHeight - 20 - (if (dayTabs) 36 else 0)
}

/** 3.165 (Sunny): the sport's leagues with games that day, most popular first, then All. Stopping on one shows its games. */
@Composable
private fun LeagueChips(model: AppModel, sport: Sport, leagues: List<PaneSection>, chosen: String?, targets: FocusTargets,
                        onHold: (League) -> Unit, onDown: () -> Unit) {
    val settle = rememberSettle()
    val scope = rememberCoroutineScope()
    fun show(s: HomeSelection) { model.pickedSport = true; if (model.homeSelection != s) model.homeSelection = s }
    Row(Modifier.fillMaxWidth().onPreviewKeyEvent { e ->
            if (e.type != KeyEventType.KeyDown || e.key.nativeKeyCode != KeyEvent.KEYCODE_DPAD_DOWN) return@onPreviewKeyEvent false
            // Straight on to the first game; a chip you only just reached shows its games first.
            if (settle.flush()) scope.launch {
                repeat(2) { androidx.compose.runtime.withFrameNanos { } }
                onDown()
            } else onDown()
            true
        }.horizontalScroll(rememberScrollState()).padding(start = 4.dp, end = 4.dp, top = 6.dp, bottom = 2.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        for (id in leagues.map { it.id } + "all") key(id) {
            val section = leagues.firstOrNull { it.id == id }
            val games = section?.games ?: leagues.flatMap { it.games }
            val pick = if (section == null) HomeSelection.AllLeagues(sport) else HomeSelection.OfLeague(id)
            val on = id == (chosen ?: "all")
            TvButton(onClick = { settle.now { show(pick) } }, selected = on, shape = RoundedCornerShape(16.dp), background = Theme.card,
                onFocus = { if (on) settle.cancel() else settle.later { show(pick) } },
                onLongClick = section?.league?.let { l -> { settle.cancel(); onHold(l) } },
                modifier = Modifier.tracked(targets, "chip:$id")) { focused ->
                Row(Modifier.padding(start = 12.dp, end = 7.dp, top = 5.dp, bottom = 5.dp), verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    if (section?.league != null) LeagueLogo(model, section.league, 14.dp)
                    Label(section?.league?.label ?: "All", size = 12.sp, weight = FontWeight.SemiBold,
                        color = if (focused) Theme.bg else if (on) Theme.text else Theme.soft)
                    // Like the sports list: live games in orange, otherwise how many there are.
                    val live = games.count { it.state == GameState.LIVE }
                    if (live > 0) Badge("$live", fill = Theme.accent, color = Theme.onAccent)
                    else Badge("${games.size}", fill = if (focused) Theme.bg.copy(alpha = 0.12f) else Color.White.copy(alpha = 0.1f),
                        color = if (focused) Theme.bg else Theme.soft)
                }
            }
        }
    }
}

/** A game on a later day (3.64): when it starts; its streams are found on the day. */
fun laterNotice(model: AppModel, game: Game): String =
    "${game.title} starts ${model.dayTabs()[model.homeDay]} at ${game.start?.let { clockTime(it) } ?: game.statusText}. Its streams show up on the day."

/** 3.64/3.65 (Sunny): Today, then the next six days ("Thu 10th"…), above the scores on Sports. */
@Composable
private fun DayTabs(model: AppModel, onDown: (() -> Boolean)? = null) {
    val tabs = model.dayTabs()
    Row(Modifier.fillMaxWidth().onPreviewKeyEvent { e ->
            onDown != null && e.type == KeyEventType.KeyDown && e.key.nativeKeyCode == KeyEvent.KEYCODE_DPAD_DOWN && onDown()
        }.horizontalScroll(rememberScrollState()).padding(start = 4.dp, end = 4.dp, top = 6.dp, bottom = 2.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        tabs.forEachIndexed { i, name ->
            val on = model.homeDay == i
            TvButton(onClick = { model.showDay(i) }, selected = on, shape = RoundedCornerShape(16.dp),
                background = if (on) Theme.raised else Theme.card) { focused ->
                Label(name, size = 12.sp, weight = FontWeight.SemiBold,
                    color = if (focused) Theme.bg else if (on) Theme.text else Theme.soft,
                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp))
            }
        }
        if (model.homeDay > 0 && model.dayLoading) Label("Loading…", size = 11.sp, color = Theme.muted)
    }
}

/**
 * 3.165 (Sunny): a game card's frame. A live game has an orange outline, also while you're on it. The card you're on stays
 * dark, so its live, leading and trailing colours still show: a lighter purple, a bit bigger, with a thicker outline (white
 * unless it's live) and the glow. 3.166 (Sunny): no orange on Live Now, where every game is live. Nothing blinks or moves (older Fire Sticks).
 */
@Composable
private fun GameButton(live: Boolean, onClick: () -> Unit, modifier: Modifier, onFocus: () -> Unit, onHold: (() -> Unit)? = null,
                       content: @Composable BoxScope.(focused: Boolean) -> Unit) {
    val shape = RoundedCornerShape(12.dp)
    TvButton(onClick = onClick, onFocus = onFocus, modifier = modifier, background = Theme.card, onLongClick = onHold, shape = shape,
        focusedScale = 1.04f, focusedFill = Theme.cardFocused, glow = if (live) Theme.accent else Theme.focusGlow) { focused ->
        content(focused)
        if (live || focused) Box(Modifier.matchParentSize()
            .border(if (focused) 3.dp else 1.5.dp, if (live) Theme.accent else Theme.text, shape))
    }
}

/**
 * A game as a score card: when (or LIVE and the clock), its 4K tag and number of streams, then each team with its
 * logo and score. Upcoming games are dimmer, so live games stand out. 
 */
@Composable
private fun GameCard(game: Game, streams: Int, has4K: Boolean, later: Boolean = false, alert: Boolean = false, outlined: Boolean, modifier: Modifier, onFocus: () -> Unit,
                     onHold: (() -> Unit)? = null, onClick: () -> Unit) {
    // Only plain values come in (not the whole app model), so when the scores update, a card whose game didn't
    // change isn't drawn again.
    val isLive = game.state == GameState.LIVE
    GameButton(isLive && outlined, onClick, modifier, onFocus, onHold) { focused ->
        // Finished games greyscale, except the winner's logo, name and score (3.124, Sunny).
        val text = if (game.state == GameState.FINISHED) Theme.muted else Theme.text
        val dim = if (game.state == GameState.UPCOMING && !focused) 0.7f else 1f
        // 3.165: on the lighter fill of the card you're on, the grey text is a little lighter too.
        val quiet = if (focused) Theme.soft else Theme.muted
        val done = game.state == GameState.FINISHED
        Column(Modifier.fillMaxWidth().padding(horizontal = 11.dp, vertical = 9.dp).alpha(dim),
            verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                val status = when {
                    game.state == GameState.UPCOMING -> startText(game)
                    else -> cardHeader(game)
                }
                Label(status, size = 11.sp, weight = FontWeight.Bold,
                    color = if (isLive) Theme.accent else quiet,
                    modifier = Modifier.weight(1f))
                if (alert && game.state == GameState.UPCOMING) Icon(Icons.Filled.NotificationsActive, "Alert on", tint = Theme.accent,
                    modifier = Modifier.size(12.dp))
                if (has4K) Badge("4K", fill = if (done) Theme.raised else Theme.accent, color = if (done) Theme.muted else Theme.onAccent)
                // A later day (3.64): no streams yet, so no count. 3.124: "No feeds" in grey, not a red "None".
                if (!later) Label(if (streams == 0) "No feeds" else "$streams", size = 11.sp, weight = FontWeight.SemiBold,
                    color = if (streams == 0) Theme.losing else quiet)
                // 3.110: game feeds are Premium; locked = a lock where the streams icon goes (OK opens the Premium panel).
                if (!later && streams > 0) Icon(if (Premium.locked(Premium.Feature.GAME_FEEDS)) Icons.Filled.Lock else Icons.Filled.LiveTv, null, tint = quiet,
                    modifier = Modifier.size(11.dp))
            }
            if (game.isEvent && !game.hasSides) {
                Column(Modifier.heightIn(min = 50.dp)) {
                    Label(game.eventTitle, size = 13.sp, weight = FontWeight.SemiBold, color = text, maxLines = 2)
                    if (game.eventDetail.isNotEmpty()) Label(game.eventDetail, size = 11.sp, color = text.copy(alpha = 0.75f))
                }
            } else {
                val showScore = game.state != GameState.UPCOMING
                for (team in listOf(game.away, game.home)) {
                    // 3.69/3.73: long scores (like cricket "148/2 (58 ov)") go on a second line under the team name,
                    // and team names wrap cleanly up to 2 lines so long names like "South Africa Women" aren't cut off.
                    val longScore = showScore && team.hasLongScore
                    Row(Modifier.heightIn(min = 22.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Logo(team.logo, 20.dp, team.abbr, grey = greyed(game, team))
                        Column(Modifier.weight(1f)) {
                            Label(team.shortName.ifEmpty { team.name }, size = 13.sp, weight = FontWeight.SemiBold,
                                color = nameColor(game, team), maxLines = 2, translate = false)
                            if (longScore) Label(team.score, size = 11.sp, weight = FontWeight.Bold,
                                color = scoreColor(game, team), maxLines = 2)
                        }
                        if (showScore && !longScore && team.score.isNotEmpty()) Label(team.score, size = 15.sp, weight = FontWeight.Bold,
                            color = scoreColor(game, team))
                    }
                }
            }
        }
    }
}

/**
 * Groups consecutive sections into rows (2.43): sections with fewer items than a row holds share one while they
 * fit; a section that fills a row (or more) stays on its own.
 */
fun <T> packRows(sections: List<T>, cols: Int, size: (T) -> Int): List<List<T>> {
    val out = mutableListOf<MutableList<T>>()
    var used = 0
    for (s in sections) {
        val n = size(s)
        val last = out.lastOrNull()
        if (n < cols && last != null && used > 0 && used + n <= cols) { last.add(s); used += n }
        else { out.add(mutableListOf(s)); used = if (n < cols) n else 0 }
    }
    return out
}

/** NFL RedZone (2.42): one slim bar across the whole row, above the cards; opens its game screen. */
@Composable
private fun RedZoneBar(game: Game, streams: Int, outlined: Boolean, modifier: Modifier, onFocus: () -> Unit, onClick: () -> Unit) {
    GameButton(live = outlined, onClick, modifier.fillMaxWidth(), onFocus) { focused ->
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 9.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Label("LIVE", size = 11.sp, weight = FontWeight.Bold, color = Theme.accent)
            Label(game.title, size = 14.sp, weight = FontWeight.Bold, color = Theme.text,
                modifier = Modifier.weight(1f), translate = false)
            Label(if (streams == 1) "1 channel" else "$streams channels", size = 12.sp,
                color = if (focused) Theme.soft else Theme.muted)
            Icon(Icons.Filled.ChevronRight, null, tint = if (focused) Theme.soft else Theme.muted, modifier = Modifier.size(16.dp))
        }
    }
}

/** Every channel showing the sport (its own channels and today's shows), like the EPG. Click to play, again for full screen. */
@Composable
private fun SportChannels(model: AppModel, sport: Sport, targets: FocusTargets, modifier: Modifier) {
    // Only rebuilt when the games or matches change (not on every play or stop).
    val channels by remember(sport) { derivedStateOf {
        val title = sport.title.lowercase()
        model.channelSportGames(sport).flatMap { model.streams(it.id) }.map { it.channel }.distinctBy { it.id }
            .sortedWith(compareBy({ !it.name.lowercase().contains(title) }, { it.name }))
    } }
    val playing = model.pinned?.channel?.id
    var last by remember { mutableStateOf<String?>(null) }
    AfterFullScreen(model, "home") { targets.focus("ch:${model.lastPlayedChannelId}") }
    // Under a heading per category they come from (like the game screen), names on one line.
    val byCategory = remember(channels) { channels.groupBy { it.categoryName.ifEmpty { "Other" } } }
    val lineup = remember(byCategory) { byCategory.values.flatten() }
    val nameWidth = nameWidthFor(channels)
    BehindPlayerBar(model) {
    LazyColumn(modifier.fillMaxHeight().enterAt { targets[last ?: "ch:$playing"] },
        verticalArrangement = Arrangement.spacedBy(2.dp), contentPadding = PaddingValues(top = 8.dp, bottom = 8.dp + barInset(model))) {
        for ((category, list) in byCategory) {
            item(key = "h:$category") {
                Label(category.uppercase(), size = 10.sp, weight = FontWeight.Bold, color = Theme.muted,
                    modifier = Modifier.padding(start = 10.dp, top = 8.dp, bottom = 2.dp))
            }
            items(list, key = { "ch:${it.id}" }, contentType = { "channel" }) { ch ->
                val k = "ch:${ch.id}"
                ChannelRow(model, ch, ch.id == playing, Modifier.tracked(targets, k), nameWidth = nameWidth, showNext = false,
                    onFocus = { last = k }) {
                    model.pick(ch, null, lineup, from = "home")
                }
            }
        }
    }
    }
}

// MARK: Game screen

/**
 * A game: the score (until one of its streams plays in the player at the top), then every stream in sections.
 * Opening it plays the first stream at the top; click a stream to play it there, click it again for full screen.
 */
@Composable
fun GameScreen(model: AppModel, gameId: String) {
    val game = model.game(gameId)
    if (game == null) {
        Label("This game is no longer on today's schedule.", size = 14.sp, color = Theme.muted, modifier = Modifier.padding(Theme.margin))
        return
    }
    val cats = remember { FocusTargets() }
    val rows = remember { FocusTargets() }
    val s = model.settings
    val all = model.streams(gameId).let { list -> if (s.hideSD) list.filter { it.quality != "SD" } else list }
    val listing = remember(all, game.league) { StreamSections.build(all, game.league) }
    // A mini EPG for this game: its stream categories on the left ("All" first), the channels on the right.
    val main = listing.sections.flatMap { it.streams }
    // Every group of streams, in order; "All" lists them all under these names.
    val groups = buildList {
        for (sec in listing.sections) add(sec.name to sec.streams)
        if (listing.foreign.isNotEmpty()) add("Foreign" to listing.foreign.flatMap { it.streams })
        if (listing.extras.isNotEmpty()) add("Local and likely" to listing.extras)
    }
    val everything = groups.flatMap { it.second }
    val categories = listOf("All" to everything) + groups
    // 3.116: each row ends in RES / MBPS / FPS / HDR / AUDIO columns. Always on since 3.175 (Sunny: the Stats for
    // nerds switch is only the full-screen panel); still Premium (STATS).
    val nerds = !Premium.locked(Premium.Feature.STATS)
    val endWidth = if (nerds) FeedColumns.tvGrid.width else 0.dp
    var selected by remember(gameId) { mutableStateOf("All") }
    val catSettle = rememberSettle()
    val current = categories.firstOrNull { it.first == selected }?.second ?: everything
    val lineup = current.map { it.channel }
    val pinnedHere = model.pinnedIsFrom(gameId)
    val previewId = if (pinnedHere) model.pinned?.channel?.id else null
    var lastRow by remember { mutableStateOf<String?>(null) }

    // 3.103: opening a game plays nothing; a pick goes full screen. 3.114: focus starts on the top feed in the list
    // (4K or not), not on the stream that happens to be in the corner.
    LaunchedEffect(gameId, all.isNotEmpty()) {
        repeat(8) {
            if (it == 0) androidx.compose.runtime.withFrameNanos { } else delay(40)
            if (rows.focus("s:${everything.firstOrNull()?.channel?.id}") || cats.focus("cat:All")) {
                model.unlockRail()
                return@LaunchedEffect
            }
        }
    }
    // Back from full screen: focus goes back to the stream you were watching.
    AfterFullScreen(model, "game") { rows.focus("s:${model.lastPlayedChannelId}") }

    // 3.97: the mini guide's clock (a minute at a time, stopped behind full screen, like Live TV) and its window.
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(model.pageCovered) {
        if (model.pageCovered) return@LaunchedEffect
        now = System.currentTimeMillis()
        while (true) { delay(60_000 - System.currentTimeMillis() % 60_000 + 50); now = System.currentTimeMillis() }
    }
    val baseStart = Guide.gameWindowStart(game, now)
    val guideStart = baseStart
    val isGame = rememberGameMarks(model, game, all, baseStart)

    fun select(m: StreamMatch) {
        model.pick(m.channel, game.title, lineup, from = "game")
    }
    // Hold select on a stream (2.30): Watch alongside, while another stream plays (multiview with exactly this one).
    var prompt by remember { mutableStateOf<HoldPrompt?>(null) }
    prompt?.let { p -> HoldMenu(p) { prompt = null } }
    val alongside = model.canWatchAlongside
    fun hold(m: StreamMatch): (() -> Unit)? {
        val beside = alongside && m.channel.id != model.pinned?.channel?.id
        val replay = model.canCatchUp(m.channel)   // 3.172: start over / catch-up
        if (!beside && !replay) return null
        return { prompt = HoldPrompt(m.channel.name, listOfNotNull(
            if (beside) HoldOption("Watch alongside", if (Premium.locked(Premium.Feature.MULTIVIEW)) Icons.Filled.Lock else Icons.Filled.ViewColumn) { model.watchAlongside(gameId, m) } else null,
            if (replay) HoldOption("Start over / Catch-up", if (Premium.locked(Premium.Feature.PAUSE)) Icons.Filled.Lock else Icons.Filled.History) { model.openCatchup(m.channel) } else null)) }
    }

    Row(Modifier.fillMaxSize().padding(end = Theme.margin).enterAt { rows["s:$previewId"] },
        horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        // Categories, on top of the player.
        Column(Modifier.width(Theme.playerWidth).fillMaxHeight().padding(bottom = topInset(model)),
            verticalArrangement = Arrangement.spacedBy(8.dp)) {
        // 3.174 (Sunny): "All" starts one grid row down, level with the first feed.
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(top = 4.dp + Guide.gridHeight).leftPanel(model)
            .onFocusChanged { model.sideFocused = it.hasFocus }
            .flushOn(catSettle, androidx.compose.ui.focus.FocusDirection.Right).enterAt { cats["cat:$selected"] },
            verticalArrangement = Arrangement.spacedBy(Guide.gridGap), contentPadding = PaddingValues(top = Guide.gridGap, bottom = 8.dp)) {
            items(categories, key = { it.first }) { (name, streams) ->
                CategoryRow(cats, "cat:$name", null, name, "${streams.size}", selected == name, height = Guide.gridHeight,
                    onFocus = { if (selected != name) catSettle.later { selected = name } else catSettle.cancel() }) {
                    catSettle.now { selected = name }
                }
            }
        }
        // 3.171 (Sunny): the game's score card where the corner player sits, while nothing is in the corner. OK on a
        // game that hasn't started turns its start alert on or off; on a live one it plays the top feed.
        if (model.pinned == null || model.backdropSession) {
            val toggle = if (model.canAlert(game)) ({ model.toggleAlert(game) }) else null
            GameCard(game, main.size, main.any { it.is4K }, alert = model.hasAlert(game.id), outlined = true,
                modifier = Modifier.fillMaxWidth().padding(bottom = Theme.margin), onFocus = { catSettle.cancel() },
                onHold = toggle?.let { t -> { prompt = HoldPrompt(game.title, listOf(HoldOption(
                    if (model.hasAlert(game.id)) "Turn off start alert" else "Alert me when it starts", Icons.Filled.NotificationsActive, t))) } }) {
                if (toggle != null) toggle() else everything.firstOrNull()?.let { select(it) }
            }
            if (model.canAlert(game)) Label(if (model.hasAlert(game.id)) "Alert is on. OK on the card turns it off." else "OK on the card to be told when it starts.",
                size = 11.sp, color = Theme.muted, maxLines = 2, modifier = Modifier.padding(bottom = 8.dp))
        }
        }
        // 3.97 (Sunny): the channels in that category as a mini Live TV guide: each stream's programmes by time from the
        // half hour before tip-off (the game in its sport colour, other shows dulled), its quality tags under its name.
        // 3.120: no time scrubbing on the TV game screen; only up/down through categories and channels.
        Box(Modifier.weight(1f).fillMaxHeight()) { BehindPlayerBar(model) {
        androidx.compose.foundation.layout.BoxWithConstraints(Modifier.fillMaxSize().clipToBounds()) {
        val timelineWidth = (maxWidth - Guide.channelWidth - endWidth - 16.dp).coerceAtLeast(1.dp)
        Column(Modifier.fillMaxSize().padding(top = 4.dp)) {
        GuideHeader(game.start?.let { "Tip-off ${clockTime(it)}" } ?: "", guideStart, now, scrubbed = false, tipOff = game.start,
            trailing = endWidth, leading = 4.dp, columns = nerds, large = true)
        LazyColumn(Modifier.weight(1f).fillMaxWidth().enterAt { rows[lastRow ?: "s:$previewId"] }, verticalArrangement = Arrangement.spacedBy(Guide.gridGap), contentPadding = PaddingValues(top = Guide.gridGap, bottom = 6.dp + barInset(model))) {
            if (current.isEmpty()) item(key = "none") {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.padding(10.dp)) {
                    Label(if (model.channels.isEmpty()) "Channels are still loading…" else "No streams found for this game yet.",
                        size = 14.sp, color = Theme.muted)
                    Pill("Back to the games", Modifier.tracked(rows, "back")) { model.closeGame() }
                }
            }
            // "All": each group's name above its streams (just a heading).
            val shownGroups = if (selected == "All") groups else listOf(selected to current)
            for ((name, streams) in shownGroups) {
                // 3.174: the first group has no heading (the first feed sits level with "All"); each later heading takes
                // a whole grid row, so the feeds under it stay level with the categories.
                if (selected == "All" && streams.isNotEmpty() && name != shownGroups.firstOrNull { it.second.isNotEmpty() }?.first) item(key = "h:$name") {
                    Box(Modifier.height(Guide.gridHeight), contentAlignment = Alignment.BottomStart) {
                        Label(name.uppercase(), size = 10.sp, weight = FontWeight.Bold, color = Theme.muted,
                            modifier = Modifier.padding(start = 6.dp, bottom = 4.dp))
                    }
                }
                items(streams, key = { "$name:${it.channel.id}" }, contentType = { "stream" }) { m ->
                    val k = "s:${m.channel.id}"
                    GuideRow(model, m.channel, m.channel.id == previewId, guideStart, now, timelineWidth, Modifier.tracked(rows, k),
                        onLongClick = hold(m), tags = model.measuredQuality[m.channel.id] ?: m.quality, isGame = isGame,
                        endWidth = endWidth, columns = nerds, grid = true, onFocus = { lastRow = k }) { select(m) }
                }
            }
        }
        }
        } } }
    }
}

@Composable
fun Pill(title: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    TvButton(onClick = onClick, background = Theme.raised, shape = RoundedCornerShape(16.dp), modifier = modifier) { focused ->
        Label(title, size = 12.sp, weight = FontWeight.SemiBold, color = if (focused) Theme.bg else Theme.text,
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 7.dp))
    }
}


/** Measured (so its contents stay composed and laid out) but not placed: not drawn, and focus can't reach it. */
private fun Modifier.notPlaced(): Modifier = this.layout { measurable, constraints ->
    val placeable = measurable.measure(constraints)
    layout(placeable.width, placeable.height) { }
}
