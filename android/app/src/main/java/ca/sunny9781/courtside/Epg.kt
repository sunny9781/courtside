package ca.sunny9781.courtside

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.nativeKeyCode
import androidx.compose.ui.input.key.type
import androidx.compose.runtime.rememberCoroutineScope
import kotlinx.coroutines.launch
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.foundation.focusable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.background
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.foundation.border
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Icon
import kotlinx.coroutines.delay

/**
 * EPG, like the Apple TV app: categories down the left (grouped), what's on at the top, and the channels with what's
 * on now and next below. Moving onto a category shows its channels; clicking a group opens it (Back goes up a
 * level). Click a channel to play it in the player at the top, click it again for full screen, where up/down flips
 * through the category.
 */
@OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
@Composable
fun EpgScreen(model: AppModel, shown: Boolean = true) {
    // 3.9: the page stays composed after you first open it (and a moment after the channels load), hidden while
    // another tab is on screen, so switching to the EPG is instant like the Apple TV app. Hidden, it takes no keys,
    // no Back and no focus.
    val shownNow by rememberUpdatedState(shown)
    val s = model.settings
    if (model.channels.isEmpty()) {
        androidx.compose.runtime.SideEffect { if (shown && !model.startCover) Dbg.log("epg loading-channels shown") }
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Label(if (model.loading || model.guideLoading) "Loading channels…" else (model.error ?: "No channels yet."), size = 15.sp, color = Theme.muted)
        }
        return
    }
    val cats = remember { FocusTargets() }
    val rows = remember { FocusTargets() }
    var search by remember { mutableStateOf("") }
    // Searched in the background a moment after you stop typing, so the keyboard never stutters.
    var hits by remember { mutableStateOf<List<EpgSearch.Hit>>(emptyList()) }
    var hitsFor by remember { mutableStateOf("") }
    var focusFirstHit by remember { mutableStateOf(false) }
    val searching = hitsFor.length >= 2
    LaunchedEffect(search, s.grouped, model.channels, model.guide) {
        val q = search.trim()
        if (q.length < 2) { hits = emptyList(); hitsFor = ""; focusFirstHit = false; return@LaunchedEffect }
        delay(300)
        val grouped = s.grouped
        val found = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) { EpgSearch.run(q, model, grouped) }
        hits = found
        hitsFor = q
        if (focusFirstHit) {
            focusFirstHit = false
            androidx.compose.runtime.withFrameNanos { }
            found.firstOrNull()?.let { h -> h.channels.firstOrNull()?.let { rows.focus("h:${h.id}:${it.id}") } }
        }
    }
    var flipped by remember(hits) { mutableStateOf(setOf<String>()) }
    var focusedChannel by remember { mutableStateOf<Int?>(null) }
    // 3.136: the programme the selector is on (its start time) once you've stepped along a row with Right; null = what's on now.
    var selAt by remember { mutableStateOf<Long?>(null) }
    var wrapping by remember { mutableStateOf(false) }
    LaunchedEffect(focusedChannel) { model.epgFocusedChannel = focusedChannel }
    // The guide's clock: moves the time line (and the guide's start) along every minute.
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    // Stopped behind the full-screen player (2.67), and brought up to date the moment it closes.
    // Also stopped while the EPG is hidden under another tab (3.9 keeps it composed), so Home and Settings don't
    // re-measure every guide row each minute.
    LaunchedEffect(model.pageCovered, shown) {
        if (model.pageCovered || !shown) return@LaunchedEffect
        now = System.currentTimeMillis()
        while (true) { delay(60_000 - System.currentTimeMillis() % 60_000 + 50); now = System.currentTimeMillis() }
    }
    // Scrubbed later (2.91), in half hours: Right on a channel moves the guide on, Left (or Back) moves it back.
    var shift by remember { mutableIntStateOf(0) }
    val start = Guide.windowStart(now) + shift * Guide.STEP
    var filterFocused by remember { mutableStateOf(false) }
    var lastRow by remember { mutableStateOf<String?>(null) }
    var pathMoves by remember { mutableIntStateOf(0) }

    val tree = model.categoryTree
    val openNodes = remember(tree, model.guidePath) {
        val out = mutableListOf<CategoryGrouping.Node>()
        var level = tree
        for (id in model.guidePath) {
            val node = level.firstOrNull { it.id == id } ?: break
            out.add(node)
            level = node.children
        }
        out
    }
    val level = openNodes.lastOrNull()?.children ?: tree
    val entries = remember(tree, model.categories, s.grouped) {
        if (!s.grouped) model.categories.sortedWith { a, b -> NaturalOrder.compare(a.name, b.name) }.map { Entry(it.id, it.name, listOf(it)) }
        else {
            fun leaves(nodes: List<CategoryGrouping.Node>): List<Entry> =
                nodes.flatMap { if (it.isGroup) leaves(it.children) else listOf(Entry(it.id, it.name, it.categories)) }
            leaves(tree)
        }
    }
    val favChannels = model.favoriteChannelIds
    val favNodes = remember(tree, model.categories, s.favoriteCategories) { model.favoriteCategoryNodes() }
    val favEntries = remember(favNodes) { favNodes.map { Entry(if (it.isGroup) "g:${it.id}" else it.id, it.name, it.categories) } }
    // The category you're on, kept in memory while you're on the EPG (2.28) and saved when you leave it or the app,
    // instead of writing the setting each time it changes.
    var chosen by remember { mutableStateOf(s.guideCategory) }
    val chosenNow by rememberUpdatedState(chosen)
    val lifecycle = androidx.compose.ui.platform.LocalLifecycleOwner.current.lifecycle
    DisposableEffect(lifecycle) {
        val observer = androidx.lifecycle.LifecycleEventObserver { _, e ->
            if (e == androidx.lifecycle.Lifecycle.Event.ON_STOP && s.guideCategory != chosenNow) s.guideCategory = chosenNow
        }
        lifecycle.addObserver(observer)
        onDispose {
            lifecycle.removeObserver(observer)
            if (s.guideCategory != chosenNow) s.guideCategory = chosenNow
        }
    }
    // Counts and the favourite channels, worked out once per channel list / favourites change, not on every move.
    val counts = remember(model.channelsByCategory) { model.channelsByCategory.mapValues { it.value.size } }
    val favList = remember(model.channelById, s.favoriteChannels) { model.favoriteChannelList() }
    fun count(cats: List<ChannelCategory>) = cats.sumOf { counts[it.id] ?: 0 }
    val selected: Entry? = run {
        val id = chosen
        if (id == FAVORITES && favChannels.isNotEmpty()) return@run Entry(FAVORITES, "Favourite channels", emptyList())
        if (id.startsWith("g:")) CategoryGrouping.find(id.drop(2), tree)?.let { return@run Entry(id, it.name, it.categories) }
        entries.firstOrNull { it.id == id } ?: entries.firstOrNull()
    }
    val channels = remember(selected?.id, model.channelsByCategory, favList) {
        if (selected?.id == FAVORITES) favList
        else (selected?.categories ?: emptyList()).flatMap { model.channelsByCategory[it.id] ?: emptyList() }.distinctBy { it.id }
    }
    LaunchedEffect(selected?.id, searching) { shift = 0; selAt = null }
    // 3.63: channels in this category with nothing on now get their next programmes from the provider.
    LaunchedEffect(channels, model.guide, shown) {
        if (!shown) return@LaunchedEffect
        delay(600)
        model.fillGuideGaps(channels)
    }
    // Hold the select button on a category or channel: add it to favourites, or take it off.
    var prompt by remember { mutableStateOf<HoldPrompt?>(null) }
    // 2.88: favouriting (or hiding) a channel moves it to the top of the list (or out of it). The selector stays where
    // it was: on that channel if it's still there, otherwise on the next one (the previous one at the end).
    val listState = androidx.compose.foundation.lazy.rememberLazyListState()
    // 3.135 (Sunny): a new category starts at its first channel, not wherever the last list was scrolled to.
    // 3.140: only on a real change, not when the page is first built (that would undo putting a reopened guide back on
    // its channel).
    val shownCategory = remember { arrayOfNulls<String>(1) }
    LaunchedEffect(selected?.id) {
        val was = shownCategory[0]; shownCategory[0] = selected?.id
        if (was != null && was != selected?.id) listState.scrollToItem(0)
    }
    val held = remember { arrayOfNulls<KeepPlace>(1) }
    fun keepPlace(ch: Channel) {
        if (searching || channels.none { it.id == ch.id }) return
        val offset = listState.layoutInfo.visibleItemsInfo.firstOrNull { it.key == "c:${ch.id}" }?.offset ?: return
        held[0] = KeepPlace(ch.id, channels.map { it.id }, offset, System.currentTimeMillis())
    }
    // Runs when the list changes (hiding changes it a moment later; a favourite that doesn't move the channel, never).
    LaunchedEffect(channels) {
        val k = held[0] ?: return@LaunchedEffect
        val ids = channels.map { it.id }
        if (ids == k.before) return@LaunchedEffect
        held[0] = null
        if (System.currentTimeMillis() - k.at > 3000) return@LaunchedEffect
        val target = stayOn(k.id, k.before, ids) ?: return@LaunchedEffect
        val key = "c:$target"
        // Put the row where the one you held was (the list keeps its place by the first row on screen, so it would
        // otherwise end up a row off, or wherever the moved channel pulled it).
        suspend fun place() {
            listState.scrollToItem(ids.indexOf(target))   // 3.135: the time bar is outside the list now, so no header row
            listState.scrollBy(-k.offset.toFloat())
        }
        fun inPlace() = listState.layoutInfo.visibleItemsInfo.firstOrNull { it.key == key }?.offset
            .let { it != null && (it == k.offset || !listState.canScrollBackward || !listState.canScrollForward) }
        place()
        // The menu closing hands focus back to the row you held, now somewhere else: keep it on this one until it settles.
        var steady = 0
        var placed = 1
        for (i in 0 until 40) {
            androidx.compose.runtime.withFrameNanos { }
            if (focusedChannel == target && lastRow == key && inPlace()) { if (++steady >= 8) break; continue }
            steady = 0
            if (!inPlace() && placed < 4) { placed++; place(); continue }
            rows.focus(key)
        }
    }
    fun holdCategory(id: String, name: String) {
        val key = id.removePrefix("g:")
        val fav = model.isFavoriteCategory(key)
        val cats = model.categoriesAt(key)
        prompt = HoldPrompt(name, listOfNotNull(
            HoldOption(if (fav) "Remove from Favourites" else "Add to Favourites",
                if (fav) Icons.Filled.HeartBroken else Icons.Filled.Favorite) { model.toggleFavoriteCategory(key) },
            lockOption(model, cats.isNotEmpty() && cats.all { model.lock.locked(it) }) { model.setLocked(name, cats, it) },
            HoldOption("Hide", Icons.Filled.VisibilityOff) {
                if (fav) model.toggleFavoriteCategory(key)
                model.setCategoryHidden(key, true)
                model.notice = "$name is hidden. Settings › Hide & Lock brings it back."
            }))
    }
    fun holdChannel(ch: Channel) {
        val fav = model.isFavoriteChannel(ch.id)
        // 2.39: Watch alongside, while another stream plays.
        val alongside = if (model.canWatchAlongside && ch.id != model.pinned?.channel?.id)
            listOf(HoldOption("Watch alongside", if (Premium.locked(Premium.Feature.MULTIVIEW)) Icons.Filled.Lock else Icons.Filled.ViewColumn) { model.watchChannelAlongside(ch) }) else emptyList()
        // 3.172: channels the provider keeps an archive of.
        val replay = if (model.canCatchUp(ch))
            listOf(HoldOption("Start over / Catch-up", if (Premium.locked(Premium.Feature.PAUSE)) Icons.Filled.Lock else Icons.Filled.History) { model.openCatchup(ch) }) else emptyList()
        prompt = HoldPrompt(ch.name, alongside + replay + listOfNotNull(
            HoldOption(if (fav) "Remove from Favourites" else "Add to Favourites",
                if (fav) Icons.Filled.HeartBroken else Icons.Filled.Favorite) { keepPlace(ch); model.toggleFavoriteChannel(ch.id) },
            lockOption(model, model.lock.locked(ch)) { model.setLocked(ch, it) },
            HoldOption("Hide", Icons.Filled.VisibilityOff) {
                keepPlace(ch)
                if (fav) model.toggleFavoriteChannel(ch.id)
                model.setChannelHidden(ch.id, true)
                model.notice = "${ch.name} is hidden. Settings › Hide & Lock brings it back."
            }))
    }
    fun key(n: CategoryGrouping.Node) = if (n.isGroup) "g:${n.id}" else n.id
    // Coming in from the tabs or the channels: the selected category if it's showing, otherwise the first row.
    val categoryTarget: String? = when {
        model.guidePath.isEmpty() && selected != null && (selected.id == FAVORITES || favEntries.any { it.id == selected.id }) -> selected.id
        !s.grouped -> selected?.id
        selected != null && level.any { key(it) == selected.id } -> selected.id
        else -> level.firstOrNull()?.let { key(it) }
    }
    // Opening or leaving a group swaps the rows, and the focused one disappears: Android would then hand focus to the
    // first thing on screen (the EPG time at the top) for a moment. An invisible spot in the category column holds it
    // instead until the new rows are there.
    val holder = remember { androidx.compose.ui.focus.FocusRequester() }
    val sideHad = remember { BooleanArray(1) }
    // Shown again (kept from before): nothing on this page has focus yet, as when it was first composed.
    LaunchedEffect(shown) { if (shown && !sideHad[0]) model.sideFocused = false }
    // Hidden while something on it still had focus (another tab opened without going through the rail): the rail.
    val pageHad = remember { BooleanArray(1) }
    LaunchedEffect(shown) { if (!shown && pageHad[0]) model.focusMoves.tryEmit("tabs") }
    val holding = remember { BooleanArray(1) }
    var focusAfterMove by remember { mutableStateOf<String?>(null) }
    // Moving through the categories shows a category's channels once you stop on it, so passing several doesn't
    // draw (and save) each one. Clicking, or pressing right into the channels, is instant.
    val settle = rememberSettle()
    fun pick(id: String) {
        // 3.79: browsing categories while search results are showing clears the search so the category opens.
        if (chosen != id || search.isNotEmpty()) settle.later { search = ""; chosen = id } else settle.cancel()
    }
    fun go(path: List<String>, then: String? = null) {
        settle.cancel()
        if (search.isNotEmpty()) search = ""
        holding[0] = true
        runCatching { holder.requestFocus() }
        focusAfterMove = then
        model.guidePath = path
        pathMoves++
    }
    // Empties the filter and stays in the categories, on the row under the box (the Clear row goes away).
    fun clearFilter() {
        search = ""
        cats.focus("cat:toggle")
    }
    fun up() {
        // Back out of a group lands on that group.
        val left = model.guidePath.lastOrNull()
        go(model.guidePath.dropLast(1), left?.let { "cat:g:$it" })
    }

    LaunchedEffect(pathMoves) {
        if (pathMoves == 0) return@LaunchedEffect
        // Wait (briefly) for the new rows to be on screen, then focus the right one.
        for (i in 0 until 30) {
            delay(20)
            val wanted = focusAfterMove?.takeIf { it in cats.live } ?: "cat:${level.firstOrNull()?.let { key(it) }}"
            if (cats.focus(wanted)) break
        }
        holding[0] = false
    }
    // Back in the categories: out of the group you're in. From the channels, Back goes to the categories first.
    BackHandler(enabled = shown && model.guidePath.isNotEmpty() && model.nowPlaying == null && model.sideFocused) { up() }
    // Back on a scrubbed guide: back to now first, staying on the channel.
    BackHandler(enabled = shown && (shift > 0 || selAt != null) && model.nowPlaying == null && !model.sideFocused) { shift = 0; selAt = null }
    // A typed filter goes first (composed after the one above, so it wins): Back clears it, then works as before.
    BackHandler(enabled = shown && search.isNotEmpty() && model.nowPlaying == null && model.sideFocused) { clearFilter() }
    val sideTarget by rememberUpdatedState(listOf("cat:$categoryTarget", "cat:${level.firstOrNull()?.let { key(it) }}"))
    LaunchedEffect(Unit) {
        model.focusMoves.collect { m -> if (m == "side" && shownNow) sideTarget.firstOrNull { cats.focus(it) } }
    }

    // Back from full screen: focus goes back to the channel you were watching (the one you flipped to, if it's in
    // this list, otherwise the one you opened). For a moment after, anything that brings focus back onto this page
    // (Android does when the full-screen player goes away) lands there too, not on the category.
    fun returnRow(): String? {
        val id = model.lastPlayedChannelId
        return listOf("c:$id").firstOrNull { it in rows.live }
            ?: rows.live.firstOrNull { it is String && it.startsWith("h:") && it.endsWith(":$id") } as String?
            ?: lastRow?.takeIf { it in rows.live }
    }
    var backAt by remember { mutableLongStateOf(0L) }
    var wasFull by remember { mutableStateOf(model.nowPlaying != null) }
    LaunchedEffect(model.nowPlaying != null) {
        val full = model.nowPlaying != null
        if (wasFull && !full && model.fullScreenFrom == "epg") backAt = System.currentTimeMillis()
        wasFull = full
    }
    fun justBack() = System.currentTimeMillis() - backAt < 1500 && returnRow() != null
    // 3.33: the channel you flipped to with Up/Down may be far down the list, so not built yet (only rows on screen
    // are): scroll it into view first, then focus it, retrying until the row is there and has focus.
    val returnScope = rememberCoroutineScope()
    fun listIndexOf(id: Int?): Int? {
        if (id == null) return null
        if (!searching) return channels.indexOfFirst { it.id == id }.takeIf { it >= 0 }?.plus(1)   // index 0 is the header
        var i = 1
        for (hit in hits) {
            i++   // the hit's own header
            if (hit.startsOpen(hits.size) == (hit.id in flipped)) continue
            val j = hit.channels.indexOfFirst { it.id == id }
            if (j >= 0) return i + j
            i += hit.channels.size
        }
        return null
    }
    AfterFullScreen(model, "epg") {
        val id = model.lastPlayedChannelId
        fun target(): String? = (if (searching) hits.firstNotNullOfOrNull { h -> "h:${h.id}:$id".takeIf { it in rows.live } }
            else "c:$id")?.takeIf { it in rows.live }
        target()?.let { if (rows.focus(it)) return@AfterFullScreen }
        val index = listIndexOf(id) ?: run { rows.focus(returnRow()); return@AfterFullScreen }
        backAt = System.currentTimeMillis()
        returnScope.launch {
            listState.scrollToItem((index - 2).coerceAtLeast(0))   // a couple of rows above it stay in view
            for (i in 0 until 30) {
                androidx.compose.runtime.withFrameNanos { }
                val k = target() ?: continue
                if (focusedChannel == id && lastRow == k) break
                rows.focus(k)
            }
        }
    }

    // 3.136 (Sunny): reopened on Live TV: the selector goes back on the channel it was on, not the category list.
    // 3.140: the reopen cover (AppModel.startCover) comes off once it's there and drawn.
    LaunchedEffect(shown, model.restoreEpg, channels) {
        Dbg.log("restore effect shown=$shown restore=${model.restoreEpg} channels=${channels.size}")
        if (!shown || !model.restoreEpg) return@LaunchedEffect
        if (channels.isEmpty()) { if (model.channels.isNotEmpty()) { model.restoreEpg = false; model.ready() }; return@LaunchedEffect }
        val id = model.restoreChannelId?.takeIf { want -> channels.any { it.id == want } } ?: channels.first().id
        val index = channels.indexOfFirst { it.id == id }.coerceAtLeast(0)
        Dbg.log("restore start c:$id of ${channels.size}")
        listState.scrollToItem((index - 2).coerceAtLeast(0))
        for (i in 0 until 60) {
            androidx.compose.runtime.withFrameNanos { }
            if (focusedChannel == id) break
            val ok = rows.focus("c:$id")
            Dbg.log("restore try $i live=${"c:$id" in rows.live} ok=$ok focused=$focusedChannel")
        }
        Dbg.log("restore end focused=$focusedChannel")
        // Drawn with the selector on it, then the cover comes off. restoreEpg last: it's one of this effect's keys, so
        // changing it ends the effect.
        androidx.compose.runtime.withFrameNanos { }
        model.ready()
        model.restoreEpg = false
    }
    val playing = model.pinned?.channel
    fun click(ch: Channel, lineup: List<Channel>) = model.pick(ch, null, lineup, from = "epg")

    Row(Modifier.fillMaxSize().padding(end = Theme.margin).onFocusChanged { pageHad[0] = it.hasFocus }
        .enterAt { if (justBack()) rows[returnRow()] else cats["cat:$categoryTarget"] },
        horizontalArrangement = Arrangement.spacedBy(18.dp)) {
        Box(Modifier.width(CATEGORY_WIDTH).fillMaxHeight()) {
        // Holds focus while the rows change (see go()); it can't be reached with the remote.
        Box(Modifier.size(1.dp).focusRequester(holder).focusProperties { canFocus = holding[0] }
            .focusable())
        LazyColumn(Modifier.width(CATEGORY_WIDTH).fillMaxHeight().padding(bottom = topInset(model)).then(if (shown) Modifier.leftPanel(model) else Modifier)
            .onFocusChanged {
                // Joining the screen hidden (kept for later) mustn't clear the flag for the page that's showing.
                if (shownNow || it.hasFocus || sideHad[0]) { model.sideFocused = it.hasFocus; sideHad[0] = it.hasFocus }
            }
            .flushOn(settle, androidx.compose.ui.focus.FocusDirection.Right).enterAt { if (justBack()) rows[returnRow()] else cats["cat:$categoryTarget"] },
            verticalArrangement = Arrangement.spacedBy(3.dp), contentPadding = PaddingValues(top = 0.dp, bottom = 8.dp)) {
            // One search for categories and channels; results show on the right.
            // Enter (or Search) on the keyboard closes it and goes to the first result.
            item(key = "filter") {
                // While something is typed, an X to the right of the box empties it (Back on this list does too).
                Row(Modifier.width(CATEGORY_WIDTH), verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Box(Modifier.weight(1f).onFocusChanged { filterFocused = it.hasFocus }) {
                        Field("Filter", search, { search = it }, width = if (search.isEmpty()) CATEGORY_WIDTH else CATEGORY_WIDTH - CLEAR_WIDTH - 6.dp,
                            autoSubmitOnVoice = true, outerPad = 1.5.dp) {
                            if (hitsFor == search.trim()) {
                                hits.firstOrNull()?.let { h -> h.channels.firstOrNull()?.let { rows.focus("h:${h.id}:${it.id}") } }
                            } else {
                                focusFirstHit = true
                            }
                        }
                    }
                    if (search.isNotEmpty()) TvButton(onClick = { clearFilter() },
                        modifier = Modifier.width(CLEAR_WIDTH).height(42.dp).tracked(cats, "cat:clear")) { focused ->
                        Icon(Icons.Filled.Close, "Clear filter", tint = if (focused) Theme.bg else Theme.text,
                            modifier = Modifier.size(20.dp).align(Alignment.Center))
                    }
                }
            }
            item(key = "group") {
                CategoryRow(cats, "cat:toggle", if (Premium.locked(Premium.Feature.FOLDERS)) Icons.Filled.Lock else Icons.Filled.Layers, "Group Categories", if (Premium.locked(Premium.Feature.FOLDERS)) "Premium" else null, false,
                    switchOn = if (Premium.locked(Premium.Feature.FOLDERS)) null else s.grouped) {
                    s.grouped = !s.grouped
                    model.guidePath = emptyList()
                }
            }
            // Favourites first: your favourite channels, then favourite categories and groups, then a line.
            if (model.guidePath.isEmpty()) {
                if (favChannels.isNotEmpty()) item(key = "fav") {
                    CategoryRow(cats, "cat:$FAVORITES", Icons.Filled.Favorite, "Favourite channels", "${favList.size}",
                        selected?.id == FAVORITES, onFocus = { pick(FAVORITES) }) {
                        settle.now { search = ""; chosen = FAVORITES }
                    }
                }
                items(favEntries, key = { "fav:${it.id}" }) { e ->
                    CategoryRow(cats, "cat:${e.id}", null, e.name, "${count(e.categories)}", selected?.id == e.id,
                        favorite = true, onLongClick = { holdCategory(e.id, e.name) },
                        onFocus = { pick(e.id) }) { settle.now { search = ""; chosen = e.id } }
                }
                if (favChannels.isNotEmpty() || favEntries.isNotEmpty()) item(key = "favline") {
                    Box(Modifier.fillMaxWidth().padding(horizontal = 10.dp, vertical = 5.dp).height(1.dp)
                        .background(Theme.raised))
                }
            }
            if (s.grouped) {
                if (openNodes.isNotEmpty()) item(key = "up") {
                    CategoryRow(cats, "cat:up", Icons.Filled.ChevronLeft, openNodes.joinToString(" › ") { it.name }, null, false, bold = true) {
                        up()
                    }
                }
                // At the top, favourites are already listed above; inside a group they come first.
                val shown = if (model.guidePath.isEmpty()) level.filter { !model.isFavoriteCategory(it.id) }
                    else level.filter { model.isFavoriteCategory(it.id) } + level.filter { !model.isFavoriteCategory(it.id) }
                items(shown, key = { key(it) }) { node ->
                    val k = key(node)
                    val fav = model.isFavoriteCategory(node.id)
                    if (node.isGroup) {
                        CategoryRow(cats, "cat:$k", Icons.Filled.Folder, node.name, "${node.categories.size}", selected?.id == k,
                            trailing = Icons.Filled.ChevronRight, favorite = fav, onLongClick = { holdCategory(k, node.name) },
                            onFocus = { pick(k) }) {
                            go(model.guidePath + node.id)
                        }
                    } else {
                        CategoryRow(cats, "cat:$k", null, node.name, "${count(node.categories)}", selected?.id == k,
                            favorite = fav, onLongClick = { holdCategory(k, node.name) },
                            onFocus = { pick(k) }) { settle.now { search = ""; chosen = k } }
                    }
                }
            } else {
                items(entries.filter { !model.isFavoriteCategory(it.id) }, key = { it.id }) { e ->
                    CategoryRow(cats, "cat:${e.id}", null, e.name, "${count(e.categories)}", selected?.id == e.id,
                        onLongClick = { holdCategory(e.id, e.name) },
                        onFocus = { pick(e.id) }) { settle.now { search = ""; chosen = e.id } }
                }
            }
        }
        }

        // The schedule ends level with the bottom of the player in the corner (it doesn't run on under the
        // now-playing bar), so the screen lines up cleanly.
        // Measured from the video itself (its bottom edge on screen), so the two line up exactly.
        val view = androidx.compose.ui.platform.LocalView.current
        val density = androidx.compose.ui.platform.LocalDensity.current
        val bottomGap = model.cornerBounds?.takeIf { model.pinned != null && !model.backdropSession }
            ?.let { with(density) { (view.height - it.bottom).coerceAtLeast(0f).toDp() } } ?: barInset(model)
        // 2.66: up on the first channel goes to the last, down on the last to the first.
        val wrapScope = rememberCoroutineScope()
        fun wrapTo(index: Int, key: String, id: Int) {
            wrapping = true
            wrapScope.launch {
              try {
                listState.scrollToItem(index)
                // 3.140: the target row is built by the next frame or two; then one request moves focus (the retries of
                // 3.134-3.136 were working around FocusTargets handing out a dead requester, fixed at its root).
                Dbg.log("wrap start to $key")
                for (i in 0 until 10) {
                    androidx.compose.runtime.withFrameNanos { }
                    if (key in rows.live) { rows.focus(key); break }
                }
                Dbg.log("wrap end focused=$focusedChannel")
              } finally { wrapping = false }
            }
        }
        // 3.140 (Sunny): Right from a category always lands on that category's top channel. Before, the rows remembered the
        // last row you were on; once that row had left the screen (another category, or scrolled away) Compose fell back
        // to its own pick, the row level with the category, so you landed mid-list.
        fun topKey(): String? =
            if (searching) hits.firstOrNull { it.startsOpen(hits.size) != (it.id in flipped) }
                ?.let { h -> h.channels.firstOrNull()?.let { "h:${h.id}:${it.id}" } }
            else channels.firstOrNull()?.let { "c:${it.id}" }
        @OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
        fun enterTop(): androidx.compose.ui.focus.FocusRequester {
            val k = topKey() ?: return androidx.compose.ui.focus.FocusRequester.Default
            if (k in rows.live) return rows[k]
            // The top row isn't built (the list is scrolled down): scroll up, then focus it. Focus stays on the category
            // for the frame or two that takes.
            wrapScope.launch {
                listState.scrollToItem(0)
                for (i in 0 until 30) {
                    androidx.compose.runtime.withFrameNanos { }
                    if (k in rows.live) { rows.focus(k); break }
                }
            }
            return androidx.compose.ui.focus.FocusRequester.Cancel
        }
        androidx.compose.foundation.layout.BoxWithConstraints(Modifier.weight(1f).fillMaxHeight().padding(bottom = bottomGap).clipToBounds()) {
            val timelineWidth = (maxWidth - Guide.channelWidth - 4.dp).coerceAtLeast(1.dp)
            Column(Modifier.fillMaxSize().padding(top = 11.dp)) {
                // 3.93: Keep the time bar fixed at the top while channels scroll underneath.
                GuideHeader("", start, now, scrubbed = shift > 0)
                LazyColumn(Modifier.weight(1f).fillMaxWidth()
                    // Only a move with the remote (Right from a category) goes to the top: a channel asked for by
                    // name (reopening, back from full screen, the filter) is let through as it is.
                    .focusProperties { enter = { d -> if (d == androidx.compose.ui.focus.FocusDirection.Enter) androidx.compose.ui.focus.FocusRequester.Default else enterTop() } }
                    .focusGroup().onPreviewKeyEvent { e ->
                    if (e.type != androidx.compose.ui.input.key.KeyEventType.KeyDown) return@onPreviewKeyEvent false
                    // Scrubbing (2.91): half an hour a press, held keys repeat. Only the shift changes, so the rows on
                    // screen just move their programmes along (no new list, no focus change).
                    // 3.136 (Sunny): while the jump from the last channel to the first (or back) settles, extra Up/Down
                    // presses are swallowed so they can't pull the selector somewhere else.
                    if (wrapping && (e.key.nativeKeyCode == android.view.KeyEvent.KEYCODE_DPAD_UP || e.key.nativeKeyCode == android.view.KeyEvent.KEYCODE_DPAD_DOWN))
                        return@onPreviewKeyEvent true
                    // 3.136 (Sunny): Right steps to the next programme (the first press selects it, no time scrolling) and
                    // the guide moves along only as far as it needs to; Left steps back, up to what's on now.
                    val ch = focusedChannel?.let { model.channelById[it] }
                    val list = ch?.let { model.guide[it.epgId] }.orEmpty()
                    when (e.key.nativeKeyCode) {
                        android.view.KeyEvent.KEYCODE_DPAD_RIGHT -> {
                            val cur = selAt ?: now
                            val here = list.firstOrNull { it.start <= cur && it.end > cur }
                            val next = list.filter { it.start >= (here?.end ?: cur) && it.start > cur }.minByOrNull { it.start }
                            if (next != null) {
                                selAt = next.start
                                if (next.start < start || next.start >= start + Guide.SPAN - Guide.STEP)
                                    shift = ((next.start - Guide.windowStart(now)) / Guide.STEP).toInt().coerceAtLeast(0)
                            }
                            return@onPreviewKeyEvent true
                        }
                        android.view.KeyEvent.KEYCODE_DPAD_LEFT -> {
                            val cur = selAt ?: return@onPreviewKeyEvent false
                            val before = list.filter { it.start < cur }.maxByOrNull { it.start }
                            if (before == null || before.start <= now) { selAt = null; shift = 0 }
                            else {
                                selAt = before.start
                                if (before.start < start) shift = ((before.start - Guide.windowStart(now)) / Guide.STEP).toInt().coerceAtLeast(0)
                            }
                            return@onPreviewKeyEvent true
                        }
                    }
                    if (searching || channels.size < 2) return@onPreviewKeyEvent false
                    when {
                        e.key.nativeKeyCode == android.view.KeyEvent.KEYCODE_DPAD_UP && focusedChannel == channels.first().id -> {
                            wrapTo(channels.size - 1, "c:${channels.last().id}", channels.last().id); true
                        }
                        e.key.nativeKeyCode == android.view.KeyEvent.KEYCODE_DPAD_DOWN && focusedChannel == channels.last().id -> {
                            wrapTo(0, "c:${channels.first().id}", channels.first().id); true
                        }
                        else -> false
                    }
                }, state = listState, verticalArrangement = Arrangement.spacedBy(3.dp),
                    contentPadding = PaddingValues(top = 3.dp, bottom = 0.dp)) {
                    if (searching) {
                        if (hits.isEmpty()) item(key = "none") {
                            Label("Nothing matches \"$hitsFor\".", size = 14.sp, color = Theme.muted, modifier = Modifier.padding(10.dp))
                        }
                        for (hit in hits) {
                            val open = hit.startsOpen(hits.size) != (hit.id in flipped)
                            item(key = "hit:${hit.id}") {
                                HitHeader(hit, open) { flipped = if (hit.id in flipped) flipped - hit.id else flipped + hit.id }
                            }
                            if (open) items(hit.channels, key = { "h:${hit.id}:${it.id}" }, contentType = { "channel" }) { ch ->
                                val k = "h:${hit.id}:${ch.id}"
                                GuideRow(model, ch, ch.id == playing?.id, start, now, timelineWidth, Modifier.tracked(rows, k), onLongClick = { holdChannel(ch) }, selectAt = selAt,
                                    onFocus = { focusedChannel = ch.id; lastRow = k }) { click(ch, hit.channels) }
                            }
                        }
                    } else {
                        items(channels, key = { "c:${it.id}" }, contentType = { "channel" }) { ch ->
                            val k = "c:${ch.id}"
                            GuideRow(model, ch, ch.id == playing?.id, start, now, timelineWidth, Modifier.tracked(rows, k), onLongClick = { holdChannel(ch) }, selectAt = selAt,
                                onFocus = { focusedChannel = ch.id; lastRow = k }) { click(ch, channels) }
                        }
                    }
                }
            }
        }
    }
    prompt?.let { p -> HoldMenu(p) { prompt = null } }
}

private const val FAVORITES = "fav"

/** Where the selector was when a channel was favourited or hidden: its channel, the list then, and the row's place. */
private class KeepPlace(val id: Int, val before: List<Int>, val offset: Int, val at: Long)

/**
 * After a channel's place in the list changed (favourited, unfavourited, hidden): the channel to stay on. The same
 * one if it's still in the same place, otherwise the one after it in the old list, or before it at the end.
 */
internal fun stayOn(id: Int, before: List<Int>, after: List<Int>): Int? {
    val i = before.indexOf(id)
    if (i < 0) return null
    if (after.getOrNull(i) == id) return id
    val now = after.toSet()
    return before.drop(i + 1).firstOrNull { it in now } ?: before.take(i).lastOrNull { it in now }
}

/** One choice in the menu that holding the select button on a row opens. */
internal class HoldOption(val label: String, val icon: androidx.compose.ui.graphics.vector.ImageVector, val action: () -> Unit)

/** 3.157: "Lock with PIN" / "Unlock" for a hold menu, while the parental PIN is switched on. `set` gets true to lock. */
internal fun lockOption(model: AppModel, locked: Boolean, set: (Boolean) -> Unit): HoldOption? =
    if (!model.lock.on) null
    else HoldOption(if (locked) "Unlock" else "Lock with PIN", if (locked) Icons.Filled.LockOpen else Icons.Filled.Lock) { set(!locked) }

/** What holding the select button on a row asks about: its name and the choices. */
internal class HoldPrompt(val name: String, val options: List<HoldOption>)

/** The menu for the row you held the select button on (Add to Favourites, Hide…), then Cancel. */
@Composable
internal fun HoldMenu(p: HoldPrompt, dismiss: () -> Unit) {
    val first = remember { androidx.compose.ui.focus.FocusRequester() }
    // The menu opens while the select button is still held: letting go of it mustn't pick the first choice. Clicks
    // count only after that release (or after a moment, in case the release came before the menu opened).
    var armed by remember { mutableStateOf(false) }
    var lastHeld by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(Unit) {
        while (!armed) { delay(200); if (System.currentTimeMillis() - lastHeld > 800) armed = true }
    }
    androidx.compose.ui.window.Dialog(onDismissRequest = dismiss) {
        Column(Modifier.onPreviewKeyEvent { e ->
            val k = e.nativeKeyEvent
            val select = k.keyCode == android.view.KeyEvent.KEYCODE_DPAD_CENTER || k.keyCode == android.view.KeyEvent.KEYCODE_ENTER ||
                k.keyCode == android.view.KeyEvent.KEYCODE_NUMPAD_ENTER || k.keyCode == android.view.KeyEvent.KEYCODE_BUTTON_A
            if (armed || !select) false
            else {
                lastHeld = System.currentTimeMillis()
                if (k.action == android.view.KeyEvent.ACTION_UP) armed = true
                true
            }
        }.width(320.dp).background(Theme.card, androidx.compose.foundation.shape.RoundedCornerShape(14.dp))
            // Long lists (3.22: Move to folder's countries) scroll.
            .heightIn(max = 560.dp).verticalScroll(androidx.compose.foundation.rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Label(p.name, size = 15.sp, weight = FontWeight.Bold, maxLines = 2)
            p.options.forEachIndexed { i, option ->
                TvButton(onClick = { option.action(); dismiss() }, focusedScale = 1f,
                    modifier = Modifier.fillMaxWidth().then(if (i == 0) Modifier.focusRequester(first) else Modifier)) { focused ->
                    val color = if (focused) Theme.bg else Theme.text
                    Row(Modifier.padding(horizontal = 10.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Icon(option.icon, null, tint = if (focused) Theme.bg else Theme.accent, modifier = Modifier.size(15.dp))
                        Label(option.label, size = 14.sp, weight = FontWeight.SemiBold, color = color)
                    }
                }
            }
            TvButton(onClick = dismiss, focusedScale = 1f, modifier = Modifier.fillMaxWidth()) { focused ->
                Label("Cancel", size = 14.sp, color = if (focused) Theme.bg else Theme.soft,
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp))
            }
        }
    }
    LaunchedEffect(Unit) { delay(50); runCatching { first.requestFocus() } }
}

/** Rows the app names itself (the rest are the provider's, shown as sent). */
private val APP_ROW_NAMES = setOf("Favourite channels", "All", "Foreign", "Other", "Local and likely")

private data class Entry(val id: String, val name: String, val categories: List<ChannelCategory>)


/** A name column wide enough for the longest channel name on one line (within reason), the same for every row. */
internal fun nameWidthFor(channels: List<Channel>): androidx.compose.ui.unit.Dp =
    CHANNEL_WIDTH
/** The category column: narrow, so the names sit close to their counts. */
private val CATEGORY_WIDTH = Theme.playerWidth
private val CLEAR_WIDTH = 46.dp
private val NEXT_WIDTH = 210.dp
/** The same column widths on every screen: channel (with its logo), what's on now, what's next. */
internal val CHANNEL_WIDTH = 210.dp
private val NOW_WIDTH = 290.dp
private val COLUMN_GAP = 12.dp


@Composable
internal fun CategoryRow(
    targets: FocusTargets, key: String, icon: androidx.compose.ui.graphics.vector.ImageVector?, name: String, value: String?,
    selected: Boolean, bold: Boolean = false, trailing: androidx.compose.ui.graphics.vector.ImageVector? = null,
    favorite: Boolean = false, switchOn: Boolean? = null, onLongClick: (() -> Unit)? = null,
    onFocus: (() -> Unit)? = null, height: androidx.compose.ui.unit.Dp? = null, onClick: () -> Unit
) {
    TvButton(onClick = onClick, selected = selected, onFocus = onFocus, onLongClick = onLongClick,
        modifier = Modifier.fillMaxWidth().then(if (height != null) Modifier.height(height) else Modifier).tracked(targets, key)) { focused ->
        val color = if (focused) Theme.bg else Theme.text
        Row(if (height != null) Modifier.fillMaxSize().padding(horizontal = 10.dp) else Modifier.padding(horizontal = 10.dp, vertical = 7.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            // 3.141: a favourite's heart comes first, like the Favourite channels row.
            if (favorite) Icon(Icons.Filled.Favorite, null, tint = if (focused) Theme.bg else Theme.accent, modifier = Modifier.size(12.dp))
            if (icon != null) Icon(icon, null, tint = color.copy(alpha = 0.75f), modifier = Modifier.size(14.dp))
            Label(name, size = 14.sp, weight = if (bold) FontWeight.Bold else FontWeight.SemiBold, color = color, modifier = Modifier.weight(1f), translate = name in APP_ROW_NAMES)
            if (value != null) Label(value, size = 11.sp, color = color.copy(alpha = 0.8f))
            else if (switchOn != null) TvSwitch(switchOn, focused)   // 3.141: on/off rows are switches, like Settings
            if (trailing != null) Icon(trailing, null, tint = color.copy(alpha = 0.8f), modifier = Modifier.size(13.dp))
        }
    }
}

/** The game screen's tag slot (quality, fps, sound, HDR, reliability dot): fixed, so rows line up (2.47). */
private val TAGS_WIDTH = 176.dp

/** A channel: logo and name, what's on now (with progress), and what's next. */
@Composable
internal fun ChannelRow(model: AppModel, channel: Channel, playing: Boolean, modifier: Modifier, badge: String? = null,
                        nameWidth: androidx.compose.ui.unit.Dp? = null, showNext: Boolean = true,
                        onLongClick: (() -> Unit)? = null, onFocus: () -> Unit, onClick: () -> Unit) {
    val nowNext = model.nowNext(channel)
    val now = nowNext.now
    val next = nowNext.next
    TvButton(onClick = onClick, onFocus = onFocus, focusedScale = 1.02f, onLongClick = onLongClick,
        modifier = modifier.fillMaxWidth()) { focused ->
        val color = if (focused) Theme.bg else Theme.text
        // Game screen and channel sports (no "next" column): the channel and what's on share the row and wrap onto a
        // second line, so nothing is cut off; with nothing on, the name gets the room.
        if (!showNext) {
            Row(Modifier.padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(COLUMN_GAP)) {
                // 3.69: when a channel has no guide info, let its name use the full width instead of sitting cut off beside empty space.
                Row(Modifier.weight(if (now != null) 0.42f else 1f), verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ChannelIcon(channel.icon, 24.dp)
                    Label(channel.name, size = 12.sp, weight = FontWeight.SemiBold, color = if (playing && !focused) Theme.accent else color,
                        maxLines = 2, modifier = Modifier.weight(1f, fill = false), translate = false)
                    if (playing) Icon(Icons.Filled.GraphicEq, null, tint = if (focused) Theme.bg else Theme.accent, modifier = Modifier.size(11.dp))
                    if (model.isFavoriteChannel(channel.id))
                        Icon(Icons.Filled.Favorite, null, tint = if (focused) Theme.bg else Theme.accent, modifier = Modifier.size(10.dp))
                }
                if (now != null) Column(Modifier.weight(0.58f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Label(now.title, size = 12.sp, color = color, maxLines = 2, translate = false)
                    val total = (now.end - now.start).toFloat()
                    ProgressLine(if (total > 0) (System.currentTimeMillis() - now.start) / total else 0f, focused)
                }
                val quality = badge?.takeIf { it.isNotEmpty() } ?: model.measuredQuality[channel.id]
                val fps = model.measuredFrameRate[channel.id]
                val sound = model.measuredAudio[channel.id]
                val hdr = model.measuredHdr[channel.id]
                Row(Modifier.width(TAGS_WIDTH), horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.End),
                    verticalAlignment = Alignment.CenterVertically) {
                    if (!quality.isNullOrEmpty()) Badge(quality, fill = if (quality == "4K") Theme.accent else Theme.raised,
                        color = if (quality == "4K") Theme.onAccent else Theme.soft)
                    if (fps != null && fps > 0) Badge(Playback.fpsLabel(fps), fill = Theme.raised, color = Theme.soft)
                    if (!sound.isNullOrEmpty()) Badge(sound, fill = Theme.raised, color = Theme.soft)
                    if (!hdr.isNullOrEmpty()) Badge(hdr, fill = Theme.raised, color = Theme.soft)
                    ReliabilityDot(channel.id)   // last, after the tags (2.35)
                }
            }
            return@TvButton
        }
        Row(Modifier.padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            // Fixed columns on every screen (channel, now, next): one line each; on the row you're on, text that
            // doesn't fit scrolls inside its column.
            Row(Modifier.width(CHANNEL_WIDTH), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                ChannelIcon(channel.icon, 24.dp)
                Label(channel.name, size = 12.sp, weight = FontWeight.SemiBold, color = if (playing && !focused) Theme.accent else color,
                    scroll = focused, modifier = Modifier.weight(1f, fill = false), translate = false)
                ReliabilityDot(channel.id, bare = true)
                if (playing) Icon(Icons.Filled.GraphicEq, null, tint = if (focused) Theme.bg else Theme.accent, modifier = Modifier.size(11.dp))
                if (model.isFavoriteChannel(channel.id))
                    Icon(Icons.Filled.Favorite, null, tint = if (focused) Theme.bg else Theme.accent, modifier = Modifier.size(10.dp))
            }
            Column(Modifier.width(NOW_WIDTH).padding(start = COLUMN_GAP, end = COLUMN_GAP), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Label(now?.title ?: "–", size = 12.sp, color = color, scroll = focused, translate = false)
                if (now != null) {
                    val total = (now.end - now.start).toFloat()
                    ProgressLine(if (total > 0) (System.currentTimeMillis() - now.start) / total else 0f, focused)
                }
            }
            // The game screen shows the stream's tags where the EPG shows what's next.
            if (showNext) Label(next?.let { "${clockTime(it.start)}  ${it.title}" } ?: "", size = 11.sp,
                color = color.copy(alpha = 0.65f), scroll = focused, modifier = Modifier.width(NEXT_WIDTH).padding(end = COLUMN_GAP))
            // What it really played at, once it has (resolution, frame rate, sound): on the game screen and channel
            // sports only (the EPG leaves it to the now-playing bar).
            if (!showNext) {
            val quality = badge?.takeIf { it.isNotEmpty() } ?: model.measuredQuality[channel.id]
            val fps = model.measuredFrameRate[channel.id]
            val sound = model.measuredAudio[channel.id]
            val hdr = model.measuredHdr[channel.id]
            Row(Modifier.then(if (showNext) Modifier else Modifier.width(NEXT_WIDTH)),
                horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                if (!quality.isNullOrEmpty()) Badge(quality, fill = if (quality == "4K") Theme.accent else Theme.raised,
                    color = if (quality == "4K") Theme.onAccent else Theme.soft)
                if (fps != null && fps > 0) Badge(Playback.fpsLabel(fps), fill = Theme.raised, color = Theme.soft)
                if (!sound.isNullOrEmpty()) Badge(sound, fill = Theme.raised, color = Theme.soft)
                if (!hdr.isNullOrEmpty()) Badge(hdr, fill = Theme.raised, color = Theme.soft)
            }
            }
        }
    }
}

@Composable
private fun HitHeader(hit: EpgSearch.Hit, open: Boolean, onClick: () -> Unit) {
    TvButton(onClick = onClick, modifier = Modifier.fillMaxWidth()) { focused ->
        val color = if (focused) Theme.bg else Theme.text
        Row(Modifier.padding(horizontal = 10.dp, vertical = 7.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(if (open) Icons.Filled.ExpandMore else Icons.Filled.ChevronRight, null, tint = color, modifier = Modifier.size(15.dp))
            Column(Modifier.weight(1f)) {
                Label(hit.category.name, size = 13.sp, weight = FontWeight.Bold, color = color, translate = false)
                if (hit.path.isNotEmpty()) Label(hit.path, size = 10.sp, color = color.copy(alpha = 0.8f))
            }
            Label("${hit.channels.size}", size = 11.sp, color = color.copy(alpha = 0.8f))
        }
    }
}

// MARK: Timeline guide (like the Apple TV app since 1.81)

/**
 * The EPG's timeline: a channel column, then two and a half hours of programmes laid out by time, coloured by sport
 * (or the channel's own colour), with a line at the current time and what's already been on a shade darker.
 */
internal object Guide {
    const val SPAN = 150 * 60_000L
    val channelWidth = 165.dp
    /** 3.103: room at the end of a game-screen row for the quality / fps / sound tags. */
    val chipsWidth = 88.dp
    /** 3.124: taller on TVs, for the bigger TV type (two title lines plus the time). */
    val rowHeight get() = if (Device.tv) 58.dp else 46.dp
    /** 3.174: the TV game screen's grid: its header, categories and feed rows are all this tall. */
    val gridHeight = 40.dp
    val gridGap = 4.dp

    /** The guide starts at the last half hour, so up to 30 minutes of what's on is behind the line. */
    fun windowStart(now: Long): Long = now - now % STEP

    /** One step of scrubbing (2.91): half an hour. */
    const val STEP = 30 * 60_000L

    /**
     * 3.97: where a game screen's mini guide starts: the half hour before tip-off until the game is on (3.103: then the
     * half hour it started in, so earlier shows drop away); once the game has run past most of that window, an hour before now instead (like Live TV).
     */
    fun gameWindowStart(game: Game, now: Long): Long {
        val tip = game.start ?: return windowStart(now)
        // 3.103: once the game is on, the window starts at its half hour, so what ended before it is gone.
        val s = windowStart(if (now >= tip) tip else tip - STEP)
        return if (now < s + SPAN - STEP) s else windowStart(now) - 2 * STEP
    }

    /**
     * How far the guide can be scrubbed, as a start time: until its right edge reaches the last programme of these
     * channels. Worked out when a scrub starts or steps, never per frame.
     */
    fun latestStart(model: AppModel, channels: List<Channel>, now: Long): Long {
        var last = 0L
        for (c in channels) model.guide[c.epgId]?.lastOrNull()?.let { if (it.end > last) last = it.end }
        return maxOf(windowStart(now), last - SPAN)
    }

    /** "Sat" when the time isn't today, else "". */
    fun dayIfNotToday(at: Long, now: Long): String {
        val a = java.util.Calendar.getInstance().apply { timeInMillis = at }
        val b = java.util.Calendar.getInstance().apply { timeInMillis = now }
        if (a.get(java.util.Calendar.YEAR) == b.get(java.util.Calendar.YEAR) &&
            a.get(java.util.Calendar.DAY_OF_YEAR) == b.get(java.util.Calendar.DAY_OF_YEAR)) return ""
        return java.text.SimpleDateFormat("EEE", java.util.Locale.getDefault()).format(java.util.Date(at))
    }

    fun until(ms: Long): String {
        val m = (ms / 60_000).coerceAtLeast(0)
        return if (m >= 60) "in ${m / 60}h ${m % 60}m" else "in ${m}m"
    }

    fun fill(sport: Sport): androidx.compose.ui.graphics.Color = androidx.compose.ui.graphics.Color(when (sport) {
        Sport.BASKETBALL -> 0xFF8A4214; Sport.HOCKEY -> 0xFF22508F; Sport.FOOTBALL -> 0xFF267040
        Sport.SOCCER -> 0xFF177375; Sport.MOTORSPORT -> 0xFF8A2532; Sport.CRICKET -> 0xFF75600F
        Sport.BASEBALL -> 0xFF76305A; Sport.FIGHTING -> 0xFF6A4A2E; Sport.TENNIS -> 0xFF557018
        Sport.GOLF -> 0xFF3A6430; Sport.RUGBY -> 0xFF52408A; Sport.AUSSIE_RULES -> 0xFF7A5016
        Sport.LACROSSE -> 0xFF2E5F7A; Sport.PICKLEBALL -> 0xFF687A16
    })

    /** A programme colour in grey, as bright as the colour itself (3.42: ended shows in the guide). */
    fun greyscale(c: androidx.compose.ui.graphics.Color): androidx.compose.ui.graphics.Color {
        val l = 0.299f * c.red + 0.587f * c.green + 0.114f * c.blue
        return androidx.compose.ui.graphics.Color(l, l, l, c.alpha)
    }

    /** Channels whose sport can't be told still get a colour of their own (the same one every time), like UHF. */
    private val channelFills = longArrayOf(0xFF5B3A8C, 0xFF2C5D8A, 0xFF7A3B5E, 0xFF2F6F6A, 0xFF6E5320, 0xFF3E5C2E, 0xFF803A2A, 0xFF46508A)

    fun fill(title: String, channel: Channel, games: List<Game>): androidx.compose.ui.graphics.Color {
        sport(title, channel, games)?.let { return fill(it) }
        var h = 5381L
        for (b in channel.name.toByteArray()) h = (h * 33 + (b.toLong() and 0xFF)) and 0xFFFFFFFFL
        return androidx.compose.ui.graphics.Color(channelFills[(h % channelFills.size).toInt()])
    }

    private val words: List<Pair<Sport, List<String>>> = listOf(
        Sport.BASKETBALL to listOf("nba", "wnba", "basketball", "ncaab", "euroleague", "march madness"),
        Sport.HOCKEY to listOf("nhl", "hockey", "hockey night", "ahl", "ohl", "whl", "khl", "stanley cup"),
        Sport.FOOTBALL to listOf("nfl", "cfl", "ncaaf", "college football", "super bowl", "redzone", "red zone", "grey cup"),
        Sport.BASEBALL to listOf("mlb", "baseball", "world series"),
        Sport.SOCCER to listOf("soccer", "epl", "premier league", "champions league", "europa league", "conference league", "la liga",
            "laliga", "serie a", "bundesliga", "ligue 1", "mls", "uefa", "fifa", "fa cup", "world cup", "eredivisie"),
        Sport.FIGHTING to listOf("ufc", "boxing", "mma", "wwe", "aew", "pfl", "fight night"),
        Sport.TENNIS to listOf("tennis", "atp", "wta", "wimbledon"),
        Sport.MOTORSPORT to listOf("f1", "formula 1", "formula one", "nascar", "indycar", "motogp", "grand prix", "motorsport"),
        Sport.GOLF to listOf("golf", "pga", "lpga"),
        Sport.RUGBY to listOf("rugby", "six nations", "urc"),
        Sport.AUSSIE_RULES to listOf("afl"),
        Sport.LACROSSE to listOf("lacrosse", "nll", "pll"),
        Sport.CRICKET to listOf("cricket", "ipl", "bbl", "t20", "odi", "test match", "psl"),
        Sport.PICKLEBALL to listOf("pickleball", "ppa"),
    )
    private val cache = HashMap<String, Sport?>()
    private val teamCache = HashMap<String, Sport?>()
    private var teams: Map<String, Sport> = emptyMap()
    private var teamsFrom: List<Game>? = null

    /** Lower case, letters and digits only, single spaces, a space at each end (so whole words match). */
    private fun normalized(text: String): String =
        " " + text.lowercase().map { if (it.isLetterOrDigit()) it else ' ' }.joinToString("").split(' ').filter { it.isNotEmpty() }.joinToString(" ") + " "

    private fun guess(text: String): Sport? {
        if (cache.containsKey(text)) return cache[text]
        val clean = normalized(text)
        val found = words.firstOrNull { (_, list) -> list.any { clean.contains(" $it ") } }?.first
        if (cache.size > 4000) cache.clear()
        cache[text] = found
        return found
    }

    /** Team names from today's scoreboard ("raptors", "toronto raptors"); a nickname two sports share is left out. */
    private fun team(title: String, games: List<Game>): Sport? {
        if (teamsFrom !== games) {
            val map = HashMap<String, Sport>()
            val clash = HashSet<String>()
            for (g in games) {
                if (g.league.isEvent) continue
                for (t in listOf(g.away, g.home)) for (n in listOf(t.name, t.nickname, t.shortName)) {
                    val key = normalized(n).trim()
                    if (key.length < 4) continue
                    val had = map[key]
                    if (had != null && had != g.league.sport) clash.add(key)
                    map[key] = g.league.sport
                }
            }
            clash.forEach { map.remove(it) }
            teams = map
            teamsFrom = games
            teamCache.clear()
        }
        if (teamCache.containsKey(title)) return teamCache[title]
        val clean = normalized(title)
        val found = teams.entries.firstOrNull { clean.contains(" ${it.key} ") }?.value
        if (teamCache.size > 4000) teamCache.clear()
        teamCache[title] = found
        return found
    }

    /** From the title, else a team playing today, else the channel's name ("NBA TV"), else its category. */
    fun sport(title: String, channel: Channel, games: List<Game>): Sport? =
        guess(title) ?: team(title, games) ?: guess(channel.name) ?: guess(channel.categoryName)

    fun left(ms: Long): String {
        val m = (ms / 60_000).coerceAtLeast(0)
        return if (m >= 60) "${m / 60}h ${m % 60}m left" else "${m}m left"
    }
}

/** Times along the top of the guide, with the current time in a pill over the line (when it's in view). */
@Composable
internal fun GuideHeader(title: String, start: Long, now: Long, scrubbed: Boolean = false, tipOff: Long? = null,
                        trailing: androidx.compose.ui.unit.Dp = 0.dp, leading: androidx.compose.ui.unit.Dp = 0.dp,
                        channelWidth: androidx.compose.ui.unit.Dp = Guide.channelWidth, columns: Boolean = false,
                        compactColumns: Boolean = false, large: Boolean = false) {
    // 3.174: large = the TV game screen's header: category-sized type in a row as tall as a category.
    val textSize = if (large) 14.sp else 10.sp
    Row(Modifier.fillMaxWidth().height(if (large) Guide.gridHeight else 18.dp), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        // 3.109: room for the game rows' quality bar, which sits outside the channel, just left of it.
        if (leading > 0.dp) Spacer(Modifier.width(leading))
        Row(Modifier.width(channelWidth).fillMaxHeight(), verticalAlignment = Alignment.CenterVertically) {
            Label(title, size = textSize, weight = FontWeight.Bold, color = Theme.muted, maxLines = 1, modifier = Modifier.weight(1f))
            // Scrubbed later (2.91): Back or Left back to the start brings it to now.
            if (scrubbed) Label("◀ Now", size = textSize, weight = FontWeight.Bold, color = Theme.accent)
        }
        // 3.135: centred up and down, level with the column names (Stats for nerds) beside it.
        androidx.compose.foundation.layout.BoxWithConstraints(Modifier.weight(1f).fillMaxHeight(), contentAlignment = Alignment.CenterStart) {
            val perMs = maxWidth.value / Guide.SPAN
            val day = Guide.dayIfNotToday(start, now)
            // 3.124 (Sunny): labels never run into each other or the "now" pill: on a narrow guide only every other
            // half hour is labelled, and a label the pill would touch is left out.
            val labelW = if (large) 62f else 46f
            val pillHalf = if (large) 19f else 14f
            val every = if (Guide.STEP * perMs < labelW + 6f) 2 else 1
            val nowX = (now - start) * perMs
            val showNow = now >= start && now <= start + Guide.SPAN
            for (i in 0 until 5) {
                val t = start + i * Guide.STEP
                val x = i * Guide.STEP * perMs
                if (i % every != 0) continue
                if (showNow && x < nowX + (pillHalf + 8f) + 6f && x + labelW > nowX - pillHalf - 6f) continue
                Label(if (i == 0 && day.isNotEmpty()) "$day ${clockTime(t)}" else clockTime(t), size = if (large) 13.sp else 10.sp, color = Theme.muted,
                    weight = if (i == 0 && day.isNotEmpty()) FontWeight.Bold else FontWeight.Normal,
                    modifier = Modifier.offset(x = x.dp))
            }
            if (now >= start && now <= start + Guide.SPAN) {
                Box(Modifier.offset(x = ((now - start) * perMs).dp - pillHalf.dp)
                    .background(Theme.accent, androidx.compose.foundation.shape.RoundedCornerShape(8.dp)).padding(horizontal = 5.dp, vertical = 1.dp)) {
                    Label(clockTime(now).replace(" AM", "").replace(" PM", "").replace(" am", "").replace(" pm", ""),
                        size = if (large) 12.sp else 9.sp, weight = FontWeight.Bold, color = Theme.onAccent)
                }
            }
        }
        // 3.116: Stats for nerds on the game screen: the column names (RES, MBPS, FPS, HDR, AUDIO) over the rows' columns.
        if (columns) Box(Modifier.width(trailing).fillMaxHeight()) {
            if (large) FeedColumnsHeader(compactColumns, FeedColumns.tvGrid) else FeedColumnsHeader(compactColumns)
        }
        else if (trailing > 0.dp) Spacer(Modifier.width(trailing))
    }
}

/**
 * One channel in the timeline guide: the channel (logo, name over up to three lines, its tags), then its programmes
 * by time. Every row is the same height; the one you're on turns its channel and what's on now white.
 */
@Composable
internal fun GuideRow(model: AppModel, channel: Channel, playing: Boolean, start: Long, now: Long,
                      timelineWidth: androidx.compose.ui.unit.Dp, modifier: Modifier,
                      onLongClick: (() -> Unit)? = null, span: Long = Guide.SPAN, slideMs: (() -> Long)? = null,
                      tags: String? = null, isGame: ((Programme) -> Boolean)? = null,
                      channelWidth: androidx.compose.ui.unit.Dp = Guide.channelWidth, chipsWidth: androidx.compose.ui.unit.Dp = Guide.chipsWidth,
                      columns: Boolean = false, compactColumns: Boolean = false, selectAt: Long? = null,
                      grid: Boolean = false, onFocus: () -> Unit, onClick: () -> Unit) {
    // 3.97 (game screen mini guide): tags = the stream's quality, shown with its other measured tags under the name;
    // isGame = which programmes are this game: the rest are dulled and marked "not this game".
    // span: how much is laid out (more than shows when the phone's timeline slides it by slideMs, 2.91).
    val end = start + span
    // Cut once per channel and guide window (it moves every half hour), not on every redraw of the row.
    // 3.63: keyed on this channel's own list, so a guide refresh only re-cuts the rows whose programmes changed.
    val list = model.guide[channel.epgId]
    val programmes = remember(list, start) { list.orEmpty().overlapping(start, end) }
    // 3.89: channels packed with tiny short clips (e.g. 24/7 music videos, 3–15 min each) collapse into one clean
    // full-width Now/Next card instead of dozens of unreadable slivers.
    val dense = remember(programmes) {
        programmes.size >= 8 && (programmes.sumOf { (it.end - it.start).coerceAtLeast(0L) } / programmes.size) < 20 * 60_000L
    }
    // 3.66: cache sport colours outside the focus lambda so D-pad Up/Down never re-runs Guide.fill per block.
    val sportColors = remember(programmes, channel.id, model.games, dense) {
        if (dense) emptyList() else programmes.map { Guide.fill(it.title, channel, model.games) }
    }
    val others = remember(programmes, isGame) { if (isGame == null) null else programmes.map { !isGame(it) } }
    val shape = androidx.compose.foundation.shape.RoundedCornerShape(6.dp)
    val perMs = timelineWidth.value / Guide.SPAN
    val qualityColour = if (tags == null || Premium.locked(Premium.Feature.INDICATORS)) null else StreamStats.ratings[channel.id]?.let { ReliabilityColours.colourFor(it) }
    TvButton(onClick = onClick, onFocus = onFocus, onLongClick = onLongClick, focusedFill = androidx.compose.ui.graphics.Color.Transparent,
        modifier = modifier.fillMaxWidth().height(if (grid) Guide.gridHeight else Guide.rowHeight)) { focused ->
        Row(Modifier.fillMaxSize(), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            // 3.109: on the game screen the feed's quality (green / amber / red) is a thin bar outside the channel, in the
            // gutter just left of it (kept even with no rating, so the rows line up).
            if (tags != null) Box(Modifier.width(4.dp).fillMaxHeight().background(qualityColour ?: androidx.compose.ui.graphics.Color.Transparent,
                androidx.compose.foundation.shape.RoundedCornerShape(2.dp)))
            // The channel.
            val color = if (focused) Theme.bg else if (playing) Theme.accent else Theme.text
            Row(Modifier.width(channelWidth).fillMaxHeight().background(if (focused) Theme.text else Theme.card, shape)
                .then(if (playing) Modifier.border(2.dp, Theme.accent, shape) else Modifier)
                .padding(horizontal = 5.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                ChannelIcon(channel.icon, 30.dp)
                // 3.124 (Sunny): the name without the provider's "CA |" prefix or trailing "HD"; those become small tags.
                val (shownName, nameTags) = ChannelName.split(channel.name)
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                        if (tags != null) Label(shownName, size = 12.sp, weight = FontWeight.SemiBold, color = color,
                            scroll = focused, modifier = Modifier.weight(1f, fill = false))
                        else Label(shownName, size = 13.sp, weight = FontWeight.SemiBold, color = color, maxLines = if (nameTags.isEmpty()) 3 else 2,
                            modifier = Modifier.weight(1f, fill = false))
                        // 3.103: on the game screen the quality is the outline round the channel, not a dot.
                        if (tags == null) ReliabilityDot(channel.id, bare = true)
                        if (model.isFavoriteChannel(channel.id))
                            Icon(Icons.Filled.Favorite, null, tint = if (focused) Theme.bg else Theme.accent, modifier = Modifier.size(8.dp))
                    }
                    if (nameTags.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                        nameTags.forEach { Badge(it, fill = if (focused) Theme.bg else Theme.raised, color = if (focused) Theme.text else Theme.soft) }
                    }
                }
            }
            // The programmes, by time (3.66: plain Box using parent-measured timelineWidth instead of per-row BoxWithConstraints).
            Box(Modifier.weight(1f).fillMaxHeight().clipToBounds()) {
                // The programme on at the left edge when scrubbed later, else what's on now: the one lit on focus.
                val at = selectAt ?: maxOf(now, start)
                if (programmes.isEmpty()) {
                    Box(Modifier.fillMaxSize().background(Theme.card, shape).padding(horizontal = 8.dp), contentAlignment = Alignment.CenterStart) {
                        Label("No guide information", size = 10.sp, color = Theme.muted)
                    }
                } else if (dense) {
                    val idx = programmes.indexOfFirst { it.start <= at && it.end > at }.coerceAtLeast(0)
                    val p = programmes[idx]
                    val upNext = programmes.getOrNull(idx + 1)
                    val isNow = p.start <= now && p.end > now
                    val ended = p.end <= now
                    // 3.125 (Sunny): only the channel turns white; this card gets the orange ring.
                    val lit = false
                    val sport = remember(p.title, channel.id, model.games) { Guide.fill(p.title, channel, model.games) }
                    val baseFill = when {
                        lit -> Theme.text
                        isNow -> sport
                        ended -> androidx.compose.ui.graphics.lerp(Theme.card, Guide.greyscale(sport), 0.45f)
                        else -> androidx.compose.ui.graphics.lerp(Theme.card, sport, 0.32f)
                    }
                    val fill = if (Theme.backdropActive && !lit) baseFill.copy(alpha = 0.56f) else baseFill
                    val sub = when {
                        lit -> androidx.compose.ui.graphics.Color(0xFF4A4F5C)
                        isNow -> androidx.compose.ui.graphics.Color.White
                        ended -> Theme.muted
                        else -> Theme.muted.copy(alpha = 0.8f)
                    }
                    val titleColor = when {
                        lit -> Theme.bg
                        isNow -> androidx.compose.ui.graphics.Color.White
                        ended -> Theme.soft
                        else -> Theme.soft.copy(alpha = 0.75f)
                    }
                    val edge = when {
                        focused || (playing && isNow) -> Modifier.border(2.dp, Theme.accent, shape)
                        isNow -> Modifier.border(1.dp, androidx.compose.ui.graphics.Color.White.copy(alpha = 0.45f), shape)
                        else -> Modifier
                    }
                    val frac = if (isNow) ((now - p.start).toFloat() / (p.end - p.start).coerceAtLeast(1L)).coerceIn(0f, 1f) else 0f
                    Box(Modifier.fillMaxSize().clip(shape).background(fill).then(edge)) {
                        if (isNow)
                            Box(Modifier.fillMaxWidth(frac).fillMaxHeight()
                                .background(androidx.compose.ui.graphics.Color.Black.copy(alpha = if (lit) 0.07f else 0.22f)))
                        // 3.124: how far the live show has got, as a bar along its bottom.
                        if (isNow)
                            Box(Modifier.align(Alignment.BottomStart).fillMaxWidth(frac).height(3.dp).background(Theme.accent))
                        Column(Modifier.fillMaxHeight().padding(horizontal = 8.dp), verticalArrangement = Arrangement.Center) {
                            Label("${clockTime(p.start)} – ${clockTime(p.end)}" + if (isNow) "   ${Guide.left(p.end - now)}" else "",
                                size = 8.sp, color = sub)
                            Label(p.title, size = 11.sp, weight = FontWeight.Bold, color = titleColor, maxLines = 1, translate = false)
                            if (upNext != null && !grid) Label("Next: ${upNext.title}", size = 8.sp, color = sub, maxLines = 1)
                        }
                    }
                } else {
                // Everything laid out, moved along by the scrub (only a translation per frame: no new layout).
                Box(Modifier.wrapContentWidth(Alignment.Start, unbounded = true).requiredWidth(timelineWidth * (span.toFloat() / Guide.SPAN))
                    .fillMaxHeight().then(if (slideMs != null) Modifier.graphicsLayer { translationX = -(slideMs() * perMs).dp.toPx() } else Modifier)) {
                if (now in start..end)
                    Box(Modifier.offset(x = ((now - start) * perMs).dp - 1.dp).width(2.dp).fillMaxHeight().background(Theme.accent))
                programmes.forEachIndexed { idx, p ->
                    val s = maxOf(p.start, start)
                    val e = minOf(p.end, end)
                    val width = ((e - s) * perMs - 2f).coerceAtLeast(0f)
                    val other = others?.get(idx) == true
                    val isNow = p.start <= now && p.end > now && !other
                    val ended = p.end <= now
                    // 3.124 (Sunny): on the game screen only the channel turns white on the row you're on; its show
                    // keeps its colour with an orange ring, so two things don't look focused at once.
                    val ringed = focused && p.start <= at && p.end > at
                    // 3.125 (Sunny): same on Live TV: only the channel turns white, the show gets the ring.
                    val lit = false
                    val elapsed = ((now - s) * perMs).coerceIn(0f, width)
                    // 3.41 (Sunny): what's on now pops out (full colour, a light edge, bright title); what is still to
                    // come is dulled toward the card colour. 3.42: what has ended stays a full block, in greyscale
                    // (its sport colour's own brightness), so it doesn't read as empty space.
                    val sport = sportColors[idx]
                    val baseFill = when {
                        lit -> Theme.text
                        isNow -> sport
                        ended -> androidx.compose.ui.graphics.lerp(Theme.card, Guide.greyscale(sport), 0.45f)
                        else -> androidx.compose.ui.graphics.lerp(Theme.card, sport, 0.32f)
                    }
                    // 3.72: keep EPG cells semi-transparent over live video in backdrop browse mode.
                    val fill = if (Theme.backdropActive && !lit) baseFill.copy(alpha = 0.56f) else baseFill
                    val sub = when {
                        lit -> androidx.compose.ui.graphics.Color(0xFF4A4F5C)
                        isNow -> androidx.compose.ui.graphics.Color.White
                        ended -> Theme.muted
                        else -> Theme.muted.copy(alpha = 0.8f)
                    }
                    val titleColor = when {
                        lit -> Theme.bg
                        isNow -> androidx.compose.ui.graphics.Color.White
                        ended -> Theme.soft
                        else -> Theme.soft.copy(alpha = 0.75f)
                    }
                    // What's playing: an orange outline (the colour of the time line) around its channel and show.
                    val edge = when {
                        ringed || (playing && isNow) -> Modifier.border(2.dp, Theme.accent, shape)
                        isNow -> Modifier.border(1.dp, androidx.compose.ui.graphics.Color.White.copy(alpha = 0.45f), shape)
                        else -> Modifier
                    }
                    Box(Modifier.offset(x = ((s - start) * perMs).dp).width(width.dp).fillMaxHeight().clip(shape)
                        .background(fill).then(edge)) {
                        // 3.151 (Sunny): just a thin line where "now" is, no shading or bar.
                        if (isNow)
                            Box(Modifier.offset(x = (elapsed - 1f).coerceAtLeast(0f).dp).width(2.dp).fillMaxHeight().background(Theme.accent))
                        Column(Modifier.fillMaxHeight().padding(horizontal = 6.dp), verticalArrangement = Arrangement.Center) {
                            // 3.174: a grid row gives both lines to the title; its times show on the row you're on.
                            if (!grid || ringed) Label(if (ringed) "${clockTime(p.start)} – ${clockTime(p.end)}   ${if (p.start <= now && p.end > now) Guide.left(p.end - now) else if (ended) "ended" else Guide.until(p.start - now)}"
                                  else if (other) "${clockTime(p.start)} · not this game" else clockTime(p.start),
                                size = if (grid) 9.sp else 8.sp, color = sub, maxLines = 1)
                            Label(p.title, size = if (grid) 12.sp else 10.sp, weight = if (lit || isNow) FontWeight.Bold else FontWeight.Medium,
                                color = titleColor, maxLines = if (grid && ringed) 1 else 2, translate = false)
                        }
                    }
                }
                }
                }
            }
            // 3.103: on the game screen the tags sit at the end of the row, not on the channel name (3.107: 2 x 2, phones too).
            if (tags != null) Box(Modifier.width(chipsWidth).fillMaxHeight(), contentAlignment = Alignment.CenterStart) {
                // 3.116: Stats for nerds on: plain aligned columns instead of the chips (FeedStats.kt).
                if (columns && grid) FeedColumnsRow(model, channel.id, tags, playing, compactColumns, FeedColumns.tvGrid)
                else if (columns) FeedColumnsRow(model, channel.id, tags, playing, compactColumns)
                else StreamTags(model, channel.id, tags, focused)
            }
        }
    }
}

/** 3.97: a stream's quality, frame rate, sound and HDR tags in one small row (the game screen's mini guide). */
@Composable
internal fun StreamTags(model: AppModel, channelId: Int, badge: String, focused: Boolean) {
    val quality = badge.takeIf { it.isNotEmpty() } ?: model.measuredQuality[channelId]
    val fps = model.measuredFrameRate[channelId]
    val sound = model.measuredAudio[channelId]
    val hdr = model.measuredHdr[channelId]
    if (quality.isNullOrEmpty() && (fps == null || fps <= 0) && sound.isNullOrEmpty() && hdr.isNullOrEmpty()) return
    val plain = if (focused) Theme.soft else Theme.raised
    val plainText = if (focused) Theme.bg else Theme.soft
    // 3.107: stacked 2 x 2 (up to four chips: quality, fps, sound, HDR) so none is cut off, phones included.
    val chips = buildList<Pair<String, Boolean>> {
        if (!quality.isNullOrEmpty()) add(quality to (quality == "4K"))
        if (fps != null && fps > 0) add(Playback.fpsLabel(fps) to false)
        if (!sound.isNullOrEmpty()) add(sound to false)
        if (!hdr.isNullOrEmpty()) add(hdr to false)
    }
    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
        chips.chunked(2).forEach { pair ->
            Row(horizontalArrangement = Arrangement.spacedBy(3.dp), verticalAlignment = Alignment.CenterVertically) {
                pair.forEach { (text, hot) -> Badge(text, fill = if (hot) Theme.accent else plain, color = if (hot) Theme.onAccent else plainText) }
            }
        }
    }
}

/**
 * 3.97: which programmes on a game's streams are the game itself (Matcher.isGame), for the mini guide on its screen.
 * Null (nothing dulled) when no stream's guide names the game in this window, e.g. a channel-type "game" like
 * RedZone, or a provider whose guide just says "NBA Basketball".
 */
@Composable
internal fun rememberGameMarks(model: AppModel, game: Game, streams: List<StreamMatch>, start: Long): ((Programme) -> Boolean)? {
    val guide = model.guide
    return remember(game.id, game.start, streams, guide, start) {
        val key = Matcher.key(game, start)
        val end = start + Guide.SPAN * 2
        val named = streams.any { m -> guide[m.channel.epgId].orEmpty().any { it.end > start && it.start < end && Matcher.isGame(it.title, key) } }
        if (!named) null else ({ p: Programme -> Matcher.isGame(p.title, key) })
    }
}
