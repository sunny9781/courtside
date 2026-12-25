package ca.sunny9781.courtside

import androidx.compose.foundation.basicMarquee
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Tv
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.type
import androidx.compose.ui.composed
import kotlinx.coroutines.launch
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Text
import coil.compose.AsyncImage

/**
 * The "Arena Night" colours (3.58 on the TV, 3.60 on phones and tablets too, Sunny): a deep night background with a
 * purple glow, purple-tinted panels, and an orange-to-pink fill on what's picked (and a glow on what's focused, TV).
 * Panels stay solid (no blur, nothing see-through), so slow boxes draw exactly what they did before. Same colours as
 * the Apple TV, iPhone and iPad apps.
 */
object Theme {
    /** 3.72: true while transparent full-screen browse mode is showing live video behind the app. */
    var backdropActive by mutableStateOf(false)
    /** 3.124 (Sunny): live scores green/red (true, the default) or white/grey. Mirrors Settings.redGreenScores. */
    var redGreenScores by mutableStateOf(true)
    val bg = Color(0xFF07080D)
    val sidebar: Color get() = if (backdropActive) Color(0xFF0E0D18).copy(alpha = 0.68f) else Color(0xFF0E0D18)
    val card: Color get() = if (backdropActive) Color(0xFF161527).copy(alpha = 0.56f) else Color(0xFF161527)
    val raised: Color get() = if (backdropActive) Color(0xFF241F3A).copy(alpha = 0.60f) else Color(0xFF241F3A)
    val border = Color(0xFF4A4270)
    /** 3.167 (Sunny): Settings rows on the TV: brighter than [card], with a lighter edge, and orange group headings. */
    val settingRow = Color(0xFF2B2749)
    val settingEdge = Color(0xFF4F4878)
    val heading = Color(0xFFFFA262)
    val text = Color(0xFFF5F6FA)
    val soft = Color(0xFFD9DBE6)
    val muted = Color(0xFFA9AEC2)
    val accent = Color(0xFFFF8A3D)
    /** The other end of the TV's orange-to-pink gradient. */
    val accentPink = Color(0xFFFF3D77)
    val onAccent = Color(0xFF14100C)
    val winning = Color(0xFF4ADE80)
    val losing = Color(0xFFF87171)
    /** 3.165 (Sunny): a finished game's winning score: a darker green than a live lead (it was gold). */
    val finalWin = Color(0xFF2BB268)
    /** 3.165 (Sunny): the game card you're on: a lighter purple, so its scores keep their colours (it was white). */
    val cardFocused = Color(0xFF40376B)
    /** 3.124: the trailing team's name and score when scores are shown in white/grey (Settings › Score colours). */
    val trailing = Color(0xFF9CA2BA)
    /** Page background: a purple glow from the top right fading into the night colour (bottom stays plain bg). */
    fun pageBrush(size: androidx.compose.ui.geometry.Size): androidx.compose.ui.graphics.Brush =
        androidx.compose.ui.graphics.Brush.radialGradient(
            0f to Color(0xFF3B1F6B), 0.5f to Color(0x593B1F6B), 1f to Color(0x003B1F6B),
            center = androidx.compose.ui.geometry.Offset(size.width * 0.88f, -size.height * 0.2f),
            radius = size.width * 0.75f)
    /** Something picked (a tab, sport, category, chip): orange to pink, faint enough for white text. */
    val selectedBrush: androidx.compose.ui.graphics.Brush by lazy {
        androidx.compose.ui.graphics.Brush.linearGradient(listOf(Color(0x80FF8A3D), Color(0x66FF3D77)))
    }
    /** The soft glow around the focused item on the TV. */
    val focusGlow = Color(0xFFFF4F70)
    /** Left, right and top margin on every screen: small, to use the whole TV. */
    val margin = 12.dp
    /** Width of the player's video at the top (the left column on Home matches it). */
    val playerWidth = 240.dp
    /** Height the player in the top-right corner takes; pages leave this much room above their right-hand part. */
    /** The one-line now-playing bar along the very bottom of the screen. */
    val barHeight = 36.dp   // about a game-screen row (like the Apple TV app)
    /** The player and its gaps, plus the bar under it: how far the left panels stop from the bottom. */
    val stripHeight = playerWidth * 9 / 16 + margin * 2 + barHeight
}

/**
 * Anything you can move to with the remote and click: it grows a little and turns white when it has focus,
 * like the Apple TV app. `content` gets whether it's focused, to switch its text to dark.
 */
private val PlainBringIntoView = androidx.compose.runtime.staticCompositionLocalOf<Any?> { null }

/**
 * A page that scrolls under the now-playing bar along the bottom: moving to a row keeps it above the bar (instead of
 * leaving it hidden behind), while the page itself still runs to the bottom of the screen. Give the list bottom
 * padding of barInset(model) so its last row can scroll clear of the bar.
 */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@androidx.compose.runtime.Composable
fun BehindPlayerBar(model: AppModel, content: @androidx.compose.runtime.Composable () -> Unit) {
    val inset = with(androidx.compose.ui.platform.LocalDensity.current) { barInset(model).toPx() }
    val original = androidx.compose.foundation.gestures.LocalBringIntoViewSpec.current
    if (inset <= 0f) { content(); return }
    val spec = remember(inset) {
        object : androidx.compose.foundation.gestures.BringIntoViewSpec {
            override fun calculateScrollDistance(offset: Float, size: Float, containerSize: Float): Float {
                val visible = containerSize - inset
                val end = offset + size
                return when {
                    offset < 0f -> offset
                    end > visible -> if (size > visible) offset else end - visible
                    else -> 0f
                }
            }
        }
    }
    androidx.compose.runtime.CompositionLocalProvider(
        androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides spec,
        PlainBringIntoView provides original
    ) { content() }
}

/** Inside a BehindPlayerBar page, a sideways row (league chips) scrolls the usual way. */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@androidx.compose.runtime.Composable
fun SidewaysScroll(content: @androidx.compose.runtime.Composable () -> Unit) {
    val original = PlainBringIntoView.current as? androidx.compose.foundation.gestures.BringIntoViewSpec
    if (original == null) { content(); return }
    androidx.compose.runtime.CompositionLocalProvider(androidx.compose.foundation.gestures.LocalBringIntoViewSpec provides original) { content() }
}

private val SELECT_KEYS = setOf(android.view.KeyEvent.KEYCODE_DPAD_CENTER, android.view.KeyEvent.KEYCODE_ENTER,
    android.view.KeyEvent.KEYCODE_NUMPAD_ENTER, android.view.KeyEvent.KEYCODE_BUTTON_A)

@Composable
fun TvButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    selected: Boolean = false,
    shape: Shape = RoundedCornerShape(10.dp),
    // Rows don't zoom when focused (it pushed a logo or the start of a name off the left edge); tabs still do.
    focusedScale: Float = 1f,
    /** The fill when focused (the Apple TV look); Transparent for rows that draw their own focus (the EPG guide). */
    focusedFill: Color = Theme.text,
    onFocus: (() -> Unit)? = null,
    background: Color = Color.Transparent,
    /** Holding the select button down (instead of clicking). */
    onLongClick: (() -> Unit)? = null,
    /** The glow round it when focused. */
    glow: Color = Theme.focusGlow,
    content: @Composable BoxScope.(focused: Boolean) -> Unit
) {
    var focused by remember { mutableStateOf(false) }
    var held by remember { mutableStateOf(false) }
    Box(
        modifier
            .onFocusChanged {
                focused = it.isFocused
                if (it.isFocused) onFocus?.invoke()
            }
            .onPreviewKeyEvent { e ->
                val k = e.nativeKeyEvent
                if (onLongClick == null || k.keyCode !in SELECT_KEYS) return@onPreviewKeyEvent false
                when (k.action) {
                    // The remote repeats the key while it's held: that's a long press (once), and no click after.
                    android.view.KeyEvent.ACTION_DOWN -> if (k.repeatCount > 0) {
                        if (!held) { held = true; onLongClick() }
                        true
                    } else false
                    android.view.KeyEvent.ACTION_UP -> if (held) { held = false; true } else false
                    else -> false
                }
            }
            // Most rows never grow when focused: no scale layer for them (hundreds of rows on a Fire TV Stick).
            .then(if (focusedScale != 1f) Modifier.scale(if (focused) focusedScale else 1f) else Modifier)
            // Arena Night (3.58): a soft orange-pink glow around the one focused item (TV only; rows that draw
            // their own focus pass a transparent fill and get none).
            .then(if (focused && Device.tv && focusedFill != Color.Transparent) Modifier.shadow(14.dp, shape,
                clip = false, ambientColor = glow, spotColor = glow) else Modifier)
            .clip(shape)
            .then(
                when {
                    focused -> Modifier.background(focusedFill)
                    selected -> Modifier.background(Theme.selectedBrush)
                    else -> Modifier.background(background)
                }
            )
            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null, onClick = onClick)
    ) { content(focused) }
}

@Composable
fun Label(
    text: String,
    size: TextUnit = 13.sp,
    color: Color = Theme.text,
    weight: FontWeight = FontWeight.Normal,
    maxLines: Int = 1,
    modifier: Modifier = Modifier,
    align: androidx.compose.ui.text.style.TextAlign? = null,
    scroll: Boolean = false,
    /** False for the provider's own words (channels, programmes, films): shown exactly as sent. */
    translate: Boolean = true
) {
    // scroll: text too long for its space slides along inside it (used on the row you're on, in fixed columns).
    val sized = tvType(size)
    val text = if (translate) Tr.tr(text) else text   // 3.173: French and Spanish
    if (scroll) ScrollingLabel(text, sized, color, weight, modifier)
    else Text(text, modifier = modifier, color = color, fontSize = sized, fontWeight = weight, maxLines = maxLines,
        overflow = TextOverflow.Ellipsis, textAlign = align)
}

/**
 * 3.124 (Sunny): the TV type scale, readable from the couch (the Apple TV app's 23 / 25 / 29 pt, halved): nothing under
 * 11.5 sp, secondary lines 12.5, names and rows 14.5. Phones and tablets keep the sizes they're given.
 */
fun tvType(size: TextUnit): TextUnit {
    if (!Device.tv || !size.isSp) return size
    val v = size.value
    return when {
        v < 11.5f -> 11.5.sp
        v < 12.5f -> 12.5.sp
        v < 14.5f -> 14.5.sp
        else -> size
    }
}

@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun ScrollingLabel(text: String, size: TextUnit, color: Color, weight: FontWeight, modifier: Modifier) {
    // Scrolls once, after a second on the row (not over and over): an endless scroll redraws the screen every frame,
    // which slows low-power TVs and makes the video in the corner stutter.
    Text(text, modifier = modifier.basicMarquee(iterations = 1, initialDelayMillis = 1200), color = color, fontSize = size,
        fontWeight = weight, maxLines = 1, overflow = TextOverflow.Clip)
}

@Composable
fun Badge(text: String, fill: Color = Theme.raised, color: Color = Theme.soft) {
    Box(Modifier.clip(RoundedCornerShape(6.dp)).background(fill).padding(horizontal = 6.dp, vertical = 2.dp)) {
        Label(text, size = 10.sp, color = color, weight = FontWeight.Bold)
    }
}

/**
 * How reliable a stream has been on this device (2.17): a green, amber or red dot in a chip. Nothing until the
 * stream has enough history (StreamStats).
 */
@Composable
fun ReliabilityDot(channelId: Int, bare: Boolean = false) {
    // 3.110: Premium (feed indicators): nothing shows while locked.
    if (Premium.locked(Premium.Feature.INDICATORS)) return
    val rating = StreamStats.ratings[channelId] ?: return
    val dot = ReliabilityColours.colourFor(rating)
    // Bare: just the dot, for tight spots (the EPG's channel names).
    if (bare) { Box(Modifier.size(7.dp).clip(CircleShape).background(dot)); return }
    Box(Modifier.clip(RoundedCornerShape(6.dp)).background(Theme.raised).padding(horizontal = 6.dp, vertical = 5.dp)) {
        Box(Modifier.size(8.dp).clip(CircleShape).background(dot))
    }
}

@Composable
fun Logo(url: String?, size: Dp, fallback: String = "", grey: Boolean = false) {
    // 3.124: grey = a finished game's loser, drawn in greyscale (a saturation blend over the logo) and a little faded.
    val look = if (grey) Modifier.graphicsLayer(compositingStrategy = androidx.compose.ui.graphics.CompositingStrategy.Offscreen, alpha = 0.6f)
        .drawWithContent { drawContent(); drawRect(Color.Gray, blendMode = androidx.compose.ui.graphics.BlendMode.Saturation) }
        else Modifier
    Box(Modifier.size(size).then(look).clip(CircleShape).background(Theme.raised), contentAlignment = Alignment.Center) {
        if (url != null) {
            SmallLogo(url, size, Modifier.size(size * 0.8f))
        } else if (fallback.isNotEmpty()) {
            Label(fallback.take(3), size = (size.value / 3).sp, color = Theme.soft, weight = FontWeight.Bold)
        }
    }
}

/**
 * Live leader green, trailing red; final winner gold, loser grey; tied stays white; not started is grey.
 * 3.124 (Sunny): Settings › Red and green scores off = live leader (and a tie) white, trailing grey.
 */
/** 3.124: a finished game that this side won (a higher score). False for ties and games without numbers. */
fun won(game: Game, side: Team): Boolean {
    val other = if (side == game.away) game.home else game.away
    val mine = side.score.toDoubleOrNull() ?: return false
    val theirs = other.score.toDoubleOrNull() ?: return false
    return game.state == GameState.FINISHED && mine > theirs
}

/** 3.124 (Sunny): finished score cards are greyscale except the winner's logo, name and score. */
fun greyed(game: Game, side: Team): Boolean = game.state == GameState.FINISHED && !won(game, side)

/** A team name's colour: white, but grey on a finished game except for the winner (3.124). */
fun nameColor(game: Game, side: Team): Color = if (game.state == GameState.FINISHED && !won(game, side)) Theme.muted else Theme.text

fun scoreColor(game: Game, side: Team): Color {
    val other = if (side == game.away) game.home else game.away
    val mine = side.score.toDoubleOrNull() ?: return Theme.text
    val theirs = other.score.toDoubleOrNull() ?: return Theme.text
    return when (game.state) {
        GameState.UPCOMING -> Theme.muted
        GameState.LIVE -> if (Theme.redGreenScores) { if (mine >= theirs) Theme.winning else Theme.losing } else if (mine >= theirs) Theme.text else Theme.trailing
        GameState.FINISHED -> if (mine < theirs) Theme.muted else if (mine > theirs && Theme.redGreenScores) Theme.finalWin else Theme.text
    }
}

fun Modifier.outline(on: Boolean, color: Color = Theme.accent, shape: Shape = RoundedCornerShape(10.dp)) =
    if (on) this.border(1.5.dp, color, shape) else this

/**
 * Remembers a FocusRequester per item, and which items are on screen right now, so a list can send focus back to
 * the item you came from (the selected sport, the stream you watched) the way the Apple TV app does.
 */
class FocusTargets {
    /** Requesters handed to items as they're built (so an item keeps the same one while it stays built). */
    private val requesters = HashMap<Any, FocusRequester>()
    /** The items on screen now, each with the requester its focus modifier really uses. */
    private val onScreen = HashMap<Any, FocusRequester>()
    internal val live: Set<Any> get() = onScreen.keys

    fun requester(key: Any): FocusRequester = requesters.getOrPut(key) { FocusRequester() }

    /**
     * 3.133: an item joined or left the screen. Only items on screen are kept, so the list no longer grows with every
     * channel, game or film ever shown.
     * 3.140: root cause of the Live TV wrap failing (Down on the last channel left focus on that row, off screen). A row
     * that left the screen and came back was built again with a NEW requester, but this list still handed out the old
     * one, which no longer belonged to anything: asking it for focus threw, so nothing moved. Now each item registers
     * the exact requester its modifier uses (WhileAttached is re-run when that requester changes), and an item leaving
     * only removes its own registration, never a newer one for the same key.
     */
    internal fun attached(key: Any, requester: FocusRequester) { onScreen[key] = requester; requesters[key] = requester }
    internal fun detached(key: Any, requester: FocusRequester) {
        if (onScreen[key] === requester) onScreen.remove(key)
        if (requesters[key] === requester) requesters.remove(key)
    }

    /** The item's requester if it's on screen, otherwise the normal "nearest item" behaviour. */
    operator fun get(key: Any?): FocusRequester = key?.let { onScreen[it] } ?: FocusRequester.Default

    fun focus(key: Any?): Boolean {
        val r = key?.let { onScreen[it] } ?: return false
        return runCatching { r.requestFocus() }
            .onFailure { Dbg.log("requestFocus failed for $key: ${it.message}") }.isSuccess
    }
}

/**
 * Marks the page's left panel (2.64), so Up from the player knows whether there is one to go to. 2.87: counted while
 * the panel is attached to the screen (not merely composed), the same moment its focus requester works; counting it
 * from composition crashed a Chromecast ("FocusRequester is not initialized").
 */
fun Modifier.leftPanel(model: AppModel): Modifier =
    this.focusRequester(model.leftPanel)
        .then(WhileAttached(model, { model.leftPanelsShown++ }, { model.leftPanelsShown-- }))

/** Tags an item so FocusTargets can find it (2.87: only while it's attached to the screen, see leftPanel). */
fun Modifier.tracked(targets: FocusTargets, key: Any): Modifier {
    val requester = targets.requester(key)
    // Keyed on the requester too, so a rebuilt item with a new requester registers that one (3.140).
    return this.focusRequester(requester)
        .then(WhileAttached(Triple(targets, key, requester), { targets.attached(key, requester) }, { targets.detached(key, requester) }))
        .then(if (BuildConfig.DEBUG) Modifier.onFocusChanged { if (it.isFocused) Dbg.log("focus ${key::class.simpleName}:$key") } else Modifier)
}

/** Runs [attached] when the modifier's node joins the screen and [detached] when it leaves (2.87). */
private class WhileAttached(val key: Any, val attached: () -> Unit, val detached: () -> Unit) :
    androidx.compose.ui.node.ModifierNodeElement<WhileAttached.Node>() {
    class Node(var attached: () -> Unit, var detached: () -> Unit) : Modifier.Node() {
        override fun onAttach() = attached()
        override fun onDetach() = detached()
    }
    override fun create() = Node(attached, detached)
    override fun update(node: Node) {
        if (node.isAttached) { node.detached(); attached() }
        node.attached = attached; node.detached = detached
    }
    override fun equals(other: Any?) = other is WhileAttached && other.key == key
    override fun hashCode() = key.hashCode()
}

/** A group that focus enters at `target()` (moving in from another part of the screen), or never while `blocked`. */
@OptIn(ExperimentalComposeUiApi::class)
fun Modifier.enterAt(blocked: () -> Boolean = { false }, target: () -> FocusRequester): Modifier =
    this.focusProperties { enter = { if (blocked()) FocusRequester.Cancel else target() } }.focusGroup()

@Composable
fun ChannelIcon(url: String?, size: Dp) {
    Box(Modifier.size(size).clip(RoundedCornerShape(6.dp)).background(Theme.raised), contentAlignment = Alignment.Center) {
        if (!url.isNullOrEmpty()) {
            AsyncImage(model = url, contentDescription = null, contentScale = ContentScale.Fit, modifier = Modifier.size(size * 0.85f))
        } else {
            androidx.tv.material3.Icon(Icons.Filled.Tv, contentDescription = null, tint = Theme.muted, modifier = Modifier.size(size * 0.5f))
        }
    }
}

/** The league's logo from the schedule feed, or its sport's icon. */
@Composable
fun LeagueLogo(model: AppModel, league: League, size: Dp) {
    val url = model.leagueLogos[league.id]
    if (url != null) {
        SmallLogo(url, size, Modifier.size(size))
    } else {
        androidx.tv.material3.Icon(league.sport.icon, contentDescription = null, tint = Theme.accent, modifier = Modifier.size(size * 0.8f))
    }
}

/** "LIVE · Q3 4:12" (just "LIVE" with no clock), "STARTS 7:30 PM" or "FINAL", like the Apple TV cards. */
fun cardHeader(game: Game): String = if (game.isChannel) "CHANNEL" else when (game.state) {
    GameState.LIVE -> game.liveText
    GameState.UPCOMING -> "STARTS ${startText(game)}"
    GameState.FINISHED -> game.statusText.ifEmpty { "Final" }.uppercase()
}

fun startText(game: Game): String {
    val start = game.start ?: return game.statusText
    val today = android.text.format.DateUtils.isToday(start)
    val fmt = if (today) java.text.DateFormat.getTimeInstance(java.text.DateFormat.SHORT)
              else java.text.SimpleDateFormat("EEE h:mm a", java.util.Locale.getDefault())
    return fmt.format(java.util.Date(start))
}

// One formatter per thread (made once, not for every programme in the guide), remade if the language or time zone
// changes.
private val clockFormat = ThreadLocal<Pair<String, java.text.DateFormat>>()
/**
 * 3.124 (Sunny): a channel name for showing, without the provider's clutter: a short country or quality prefix
 * ("CA | TSN 1 HD", "4K | TSN 1 UHD") and a trailing quality word become small tags, leaving "TSN 1". Display only:
 * matching, search and sorting still use the full name. Same rules as the Apple apps' `ChannelName`.
 */
object ChannelName {
    private val quality = setOf("UHD", "FHD", "HD", "SD", "4K", "HEVC", "HDR", "1080P", "720P", "RAW")
    private val cache = java.util.concurrent.ConcurrentHashMap<String, Pair<String, List<String>>>()

    fun split(name: String): Pair<String, List<String>> = cache.getOrPut(name) {
        var rest = name.trim()
        val tags = mutableListOf<String>()
        val bar = rest.indexOfFirst { it == '|' || it == '┃' }
        if (bar in 1..5) {
            val head = rest.substring(0, bar).trim()
            if (head.isNotEmpty() && head.length <= 4 && head.all { it.isLetterOrDigit() }) {
                tags += head.uppercase(); rest = rest.substring(bar + 1).trim()
            }
        }
        val words = rest.split(' ').toMutableList()
        while (words.size > 1 && words.last().uppercase().trim('(', ')', '[', ']') in quality) {
            val q = words.removeAt(words.size - 1).uppercase().trim('(', ')', '[', ']')
            if (q !in tags) tags += q
        }
        val shown = words.joinToString(" ").trim()
        if (shown.isEmpty()) name to emptyList() else shown to tags
    }
}

fun clockTime(ms: Long): String {
    val locale = java.util.Locale.getDefault()
    val key = locale.toString() + "|" + java.util.TimeZone.getDefault().id
    val f = clockFormat.get()?.takeIf { it.first == key }?.second
        ?: java.text.DateFormat.getTimeInstance(java.text.DateFormat.SHORT, locale).also { clockFormat.set(key to it) }
    return f.format(java.util.Date(ms))
}

@Composable
fun ProgressLine(fraction: Float, focused: Boolean, width: Dp = 160.dp) {
    Box(Modifier.width(width).height(3.dp).clip(RoundedCornerShape(2.dp)).background(if (focused) Theme.muted else Theme.raised)) {
        Box(Modifier.fillMaxWidth(fraction.coerceIn(0f, 1f)).fillMaxHeight().background(if (focused) Theme.bg else Theme.accent))
    }
}

/**
 * Moving through a list (sports on Home, the tabs, EPG and game-screen categories) only draws what's beside it once
 * you stop on an item, so passing several doesn't draw a whole page for each one (slow on a Chromecast, Sony or Fire
 * TV). Clicking is instant, and so is moving on (right from a list, down from the tabs): what's waiting is shown
 * first, then the move happens.
 */
class Settle(private val scope: kotlinx.coroutines.CoroutineScope) {
    private var job: kotlinx.coroutines.Job? = null
    private var waiting: (() -> Unit)? = null

    /** Do it once you've stayed on the item for a moment. */
    fun later(action: () -> Unit) {
        job?.cancel()
        waiting = action
        job = scope.launch {
            kotlinx.coroutines.delay(250L)
            waiting = null
            action()
        }
    }

    /** Do it straight away (a click), dropping anything waiting. */
    fun now(action: () -> Unit) { cancel(); action() }

    fun cancel() { job?.cancel(); job = null; waiting = null }

    /** Does what's waiting straight away; false when nothing was. */
    fun flush(): Boolean {
        val action = waiting ?: return false
        cancel()
        action()
        return true
    }
}

@Composable
fun rememberSettle(): Settle {
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    return remember { Settle(scope) }
}

/**
 * Pressing [direction] while something is waiting in [settle]: show it first, then move once it's drawn (otherwise
 * focus would land on the old page, which then disappears).
 */
fun Modifier.flushOn(settle: Settle, direction: androidx.compose.ui.focus.FocusDirection): Modifier = composed {
    val focus = androidx.compose.ui.platform.LocalFocusManager.current
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val key = when (direction) {
        androidx.compose.ui.focus.FocusDirection.Right -> androidx.compose.ui.input.key.Key.DirectionRight
        androidx.compose.ui.focus.FocusDirection.Down -> androidx.compose.ui.input.key.Key.DirectionDown
        androidx.compose.ui.focus.FocusDirection.Left -> androidx.compose.ui.input.key.Key.DirectionLeft
        else -> androidx.compose.ui.input.key.Key.DirectionUp
    }
    onPreviewKeyEvent { e ->
        if (e.type == androidx.compose.ui.input.key.KeyEventType.KeyDown && e.key == key && settle.flush()) {
            scope.launch {
                androidx.compose.runtime.withFrameNanos { }
                androidx.compose.runtime.withFrameNanos { }
                focus.moveFocus(direction)
            }
            true
        } else false
    }
}

/**
 * ESPN's logos are 500-pixel images; a row shows them at about 30. ESPN's image server sends them at the size
 * they're shown (sharp on a 4K TV too), so there's much less to download and shrink on the TV. Other addresses
 * are left as they are.
 */
fun smallLogo(url: String, size: Dp): String {
    val prefix = "https://a.espncdn.com/i/"
    if (!url.startsWith(prefix) || url.contains('?')) return url
    val px = (size.value * 4).toInt().coerceIn(48, 160)
    return "https://a.espncdn.com/combiner/i?img=/i/${url.removePrefix(prefix)}&w=$px&h=$px"
}

/** A logo at the size it's shown; if the small version won't load, the full-size one. */
@Composable
private fun SmallLogo(url: String, size: Dp, modifier: Modifier) {
    var failed by remember(url) { mutableStateOf(false) }
    AsyncImage(model = if (failed) url else smallLogo(url, size), contentDescription = null, contentScale = ContentScale.Fit,
        modifier = modifier, onError = { if (!failed) failed = true })
}

/**
 * A shortcut at the edge of a screen: this remote key (a direction with nothing more to move to) runs `action`
 * instead (right on a Home game opens the EPG; left on the EPG or game-screen categories goes back to Home).
 */
fun Modifier.onEdgeKey(keyCode: Int, enabled: () -> Boolean = { true }, action: () -> Unit): Modifier =
    this.onPreviewKeyEvent { e ->
        val k = e.nativeKeyEvent
        if (k.keyCode != keyCode || !enabled()) false
        else {
            if (k.action == android.view.KeyEvent.ACTION_DOWN && k.repeatCount == 0) action()
            true
        }
    }

/** The reliability colours (green / amber / red), shared by the dot and the game screen's outline (3.103). */
object ReliabilityColours {
    fun colourFor(rating: StreamStats.Rating): Color = when (rating) {
        StreamStats.Rating.GOOD -> Theme.winning
        StreamStats.Rating.OK -> Color(0xFFF59E0B)
        StreamStats.Rating.POOR -> Theme.losing
    }
}
