package ca.sunny9781.courtside

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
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
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import kotlinx.coroutines.delay

/*
 * Movies & Shows (3.1): the provider's films and series, in two tabs since 3.6 (Movies, TV Shows); each screen below
 * takes the `kind` it lists. TVs: categories down the left (Continue watching, Search, then the categories), posters
 * on the right (newest release first), a film's or show's page in their place. Phones and tablets: a list of
 * categories, then posters, then the page. The movie player itself is VodPlayer.kt.
 */

/** Left panel entries: Continue watching, Search, then every category. */
private sealed class SideEntry(val key: String) {
    object Continue : SideEntry(VodStore.CONTINUE)
    object Search : SideEntry(VodStore.SEARCH)
    /** 3.8: a thin line between Search and the categories. */
    object Divider : SideEntry("divider")
    /** `depth`: how many folders it's in (each indents it a little more). */
    /** `parent`: the key of the folder it sits in (null at the top). */
    class Category(val cat: VodCategory, val depth: Int = 0, val parent: String? = null) : SideEntry(cat.key) { val inFolder get() = depth > 0 }
    class Folder(val folder: VodGrouping.Row.Folder, val open: Boolean, val depth: Int = 0, val parent: String? = null) : SideEntry(folder.key)
}

/** The categories as the left panel lists them: New releases, folders (their categories under them when open), the rest. */
private fun categoryEntries(g: VodGrouping.Result, open: Set<String>): List<SideEntry> = buildList {
    g.top.forEach { add(SideEntry.Category(it)) }
    fun addRows(rows: List<VodGrouping.Row>, depth: Int, parent: String?) {
        for (row in rows) when (row) {
            is VodGrouping.Row.Folder -> {
                val isOpen = row.key in open
                add(SideEntry.Folder(row, isOpen, depth, parent))
                if (isOpen) addRows(row.rows, depth + 1, row.key)
            }
            is VodGrouping.Row.Cat -> add(SideEntry.Category(row.cat, depth, parent))
        }
    }
    addRows(g.rows, 0, null)
}

/**
 * 3.54 (Sunny): Back closes folders, like the Live TV categories. On a TV, [focused] is the row you're on: an open
 * folder closes itself, a row inside a folder closes that folder (and you land on it). On a phone ([focused] null)
 * the folder you opened last that's still showing closes. Returns the folder closed, or null when none was open.
 */
private fun VodStore.closeFolderOnBack(kind: VodKind, focused: String?): String? {
    val rows = categoryEntries(groupedOf(kind), openFolders)
    val showing = rows.filterIsInstance<SideEntry.Folder>().filter { it.open }
    if (showing.isEmpty()) return null
    val target = if (focused != null) {
        when (val row = rows.firstOrNull { it.key == focused }) {
            is SideEntry.Folder -> if (row.open) row.key else row.parent
            is SideEntry.Category -> row.parent
            else -> null
        }
    } else {
        val keys = showing.map { it.key }.toSet()
        openFolders.lastOrNull { it in keys }
    } ?: return null
    toggleFolder(target)
    return target
}

/** Phones: Back on the categories list closes the folder opened last (true), before it leaves the tab. */
fun VodStore.closeFolderOnBack(kind: VodKind): Boolean = closeFolderOnBack(kind, null) != null

/**
 * 3.10: holding a category (or a folder) opens the same kind of menu as the EPG's: Favourites, Move to folder (3.22),
 * Hide. `open` shows a follow-up menu (the folder list) in place of this one.
 */
private fun holdPrompt(model: AppModel, cat: VodCategory, open: (HoldPrompt) -> Unit = {}): HoldPrompt {
    val vod = model.vod
    val fav = vod.isFavourite(cat)
    return HoldPrompt(cat.label, listOfNotNull(
        HoldOption(if (fav) "Remove from Favourites" else "Add to Favourites", if (fav) Icons.Filled.HeartBroken else Icons.Filled.Favorite) {
            vod.toggleFavourite(cat)
        },
        HoldOption("Move to folder…", Icons.Filled.DriveFileMove) { open(movePrompt(model, cat)) },
        lockOption(model, model.lock.locked(cat)) { model.setVodLocked(cat.label, listOf(cat), it) },
        HoldOption("Hide", if (Premium.locked(Premium.Feature.HIDE)) Icons.Filled.Lock else Icons.Filled.VisibilityOff) {
            if (Premium.gate(Premium.Feature.HIDE)) return@HoldOption
            vod.setHidden(listOf(cat), true)
            model.notice = "${cat.label} is hidden. Settings › Hide & Lock brings it back."
        }))
}

/** Where a category can go: the usual folders, each country already in this tab, no folder, or back to automatic. */
private fun movePrompt(model: AppModel, cat: VodCategory): HoldPrompt {
    val vod = model.vod
    val g = vod.groupedOf(vod.kind)
    val countries = g.rows.filterIsInstance<VodGrouping.Row.Folder>().firstOrNull { it.name == VodGrouping.COUNTRIES }?.let { c ->
        (c.rows.filterIsInstance<VodGrouping.Row.Folder>().map { it.name } +
            c.rows.filterIsInstance<VodGrouping.Row.Cat>().mapNotNull { VodGrouping.place(it.cat.name)?.first }).distinct()
            .sortedWith { a, b -> NaturalOrder.compare(a.lowercase(), b.lowercase()) }
    } ?: emptyList()
    fun go(to: String?, label: String) = HoldOption(label, Icons.Filled.Folder) {
        vod.move(cat, to)
        model.notice = if (to == null) "${cat.label} is sorted automatically again." else "${cat.label} moved to ${label}."
    }
    val options = buildList {
        VodGrouping.moveTargets.forEach { add(go(it, it)) }
        countries.forEach { add(go("${VodGrouping.COUNTRIES}/$it", "${VodGrouping.COUNTRIES} › $it")) }
        add(go("", "No folder"))
        if (cat.key in vod.moved) add(HoldOption("Sort automatically", Icons.Filled.AutoAwesome) {
            vod.move(cat, null); model.notice = "${cat.label} is sorted automatically again."
        })
    }
    return HoldPrompt("Move ${cat.label} to", options)
}

private fun holdPrompt(model: AppModel, folder: VodGrouping.Row.Folder): HoldPrompt {
    val vod = model.vod
    val n = folder.cats.size
    return HoldPrompt(folder.name, listOfNotNull(
        lockOption(model, folder.cats.all { model.lock.locked(it) }) { model.setVodLocked(folder.name, folder.cats, it) },
        HoldOption("Hide all $n categories", if (Premium.locked(Premium.Feature.HIDE)) Icons.Filled.Lock else Icons.Filled.VisibilityOff) {
            if (Premium.gate(Premium.Feature.HIDE)) return@HoldOption
            vod.setHidden(folder.cats, true)
            model.notice = "${folder.name} is hidden. Settings › Hide & Lock brings its categories back."
        }))
}

private fun VodStore.category(key: String?): VodCategory? =
    categoriesOf(kind).firstOrNull { it.key == key }

private fun VodKind.searchHint() = if (this == VodKind.MOVIE) "Search movies" else "Search TV shows"

// MARK: TVs

@Composable
fun MoviesScreen(model: AppModel, kind: VodKind) {
    val vod = model.vod
    LaunchedEffect(kind) { vod.show(kind) }
    if (vod.kind != kind) return
    var prompt by remember { mutableStateOf<HoldPrompt?>(null) }
    // A menu can open a follow-up one (Move to folder…): closing only clears the menu that's showing.
    prompt?.let { p -> key(p) { HoldMenu(p) { if (prompt === p) prompt = null } } }
    // 3.6: the whole list in the background, once the categories are in (every category is then instant, and search).
    LaunchedEffect(kind, vod.categoriesLoaded) { if (vod.categoriesLoaded) vod.loadEverything(kind) }
    val side = remember(kind) { FocusTargets() }
    val recent = vod.recentOf(kind)
    val hasRecent = recent.isNotEmpty()
    val cats = vod.categoriesOf(kind)
    val favs = vod.favourites()
    val auto = model.settings.vodGrouped
    val movedMap = vod.moved
    val grouped = remember(cats, favs, auto, movedMap) { vod.groupedOf(kind) }
    val entries = remember(grouped, hasRecent, vod.openFolders) {
        buildList {
            if (hasRecent) add(SideEntry.Continue)
            add(SideEntry.Search)
            if (cats.isNotEmpty()) add(SideEntry.Divider)
            addAll(categoryEntries(grouped, vod.openFolders))
        }
    }
    // Starts on Continue watching, else the first category (New releases when there is one); a category inside a
    // folder opens its folder.
    LaunchedEffect(grouped, hasRecent) {
        val sel = vod.selected
        grouped.foldersOf(sel).forEach { f -> if (f.key !in vod.openFolders) vod.toggleFolder(f.key) }
        val known = sel == VodStore.SEARCH || (sel == VodStore.CONTINUE && hasRecent) || cats.any { it.key == sel }
        if (!known) {
            vod.selected = if (hasRecent) VodStore.CONTINUE else (grouped.top.firstOrNull() ?: cats.firstOrNull())?.let { c ->
                grouped.foldersOf(c.key).forEach { f -> if (f.key !in vod.openFolders) vod.toggleFolder(f.key) }
                c.key
            } ?: VodStore.SEARCH
        }
    }
    // Back from the posters: the selected category on the left.
    LaunchedEffect(Unit) { model.focusMoves.collect { m -> if (m == "side") side.focus(vod.selected) } }
    // 3.54: Back in the categories closes the folder you're in (or on) first, landing on it, like the Live TV
    // categories; with no folder to close it goes on to the rail as before. (Composed after the shell's handler, so it wins.)
    var focusedRow by remember(kind) { mutableStateOf<String?>(null) }
    var refocus by remember { mutableStateOf<String?>(null) }
    val folderHere = model.sideFocused && model.nowPlaying == null && focusedRow?.let { f ->
        when (val row = entries.firstOrNull { it.key == f }) {
            is SideEntry.Folder -> row.open || row.parent != null
            is SideEntry.Category -> row.parent != null
            else -> false
        }
    } == true
    BackHandler(enabled = folderHere) {
        vod.closeFolderOnBack(kind, focusedRow)?.let { refocus = it }
    }
    LaunchedEffect(refocus) {
        val key = refocus ?: return@LaunchedEffect
        // Wait (briefly) for the folder's rows to go, then land on the folder.
        for (i in 0 until 30) { if (side.focus(key)) break; delay(20) }
        refocus = null
    }
    // Moving through the categories shows each one after a moment (no download for every category you pass).
    var pending by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(pending) {
        val key = pending ?: return@LaunchedEffect
        delay(350)
        if (vod.selected != key) { vod.selected = key; vod.detail = null }
    }

    Row(Modifier.fillMaxSize().padding(end = Theme.margin).enterAt { side[vod.selected] },
        horizontalArrangement = Arrangement.spacedBy(20.dp)) {
        LazyColumn(Modifier.width(Theme.playerWidth).fillMaxHeight().padding(bottom = topInset(model)).padding(vertical = 8.dp)
            .leftPanel(model).onFocusChanged { model.sideFocused = it.hasFocus }.enterAt { side[vod.selected] },
            verticalArrangement = Arrangement.spacedBy(3.dp)) {
            item(key = "title") {
                Label(if (kind == VodKind.MOVIE) "MOVIES" else "TV SHOWS", size = 11.sp, weight = FontWeight.SemiBold, color = Theme.muted,
                    modifier = Modifier.padding(start = 10.dp, top = 4.dp, bottom = 2.dp))
            }
            // 3.14: Group Categories, like the EPG's: off lists every category A–Z (favourites still first).
            item(key = "toggle") {
                CategoryRow(side, "toggle", if (Premium.locked(Premium.Feature.FOLDERS)) Icons.Filled.Lock else Icons.Filled.Layers, "Group Categories", if (Premium.locked(Premium.Feature.FOLDERS)) "Premium" else null, false,
                    switchOn = if (Premium.locked(Premium.Feature.FOLDERS)) null else auto) {
                    model.settings.vodGrouped = !auto
                }
            }
            // 3.84: Refresh list lives right inside Movies and TV Shows instead of Settings.
            item(key = "refresh") {
                CategoryRow(side, "refresh", Icons.Filled.Refresh, "Refresh list", null, false) {
                    vod.clearCache()
                    model.notice = if (kind == VodKind.MOVIE) "Refreshing movies…" else "Refreshing TV shows…"
                }
            }
            items(entries, key = { it.key }) { entry ->
                if (entry is SideEntry.Divider) {
                    Box(Modifier.fillMaxWidth().padding(horizontal = 10.dp, vertical = 6.dp).height(1.dp).background(Theme.border))
                    return@items
                }
                if (entry is SideEntry.Folder) {
                    // A folder: select opens or closes it; it never shows posters itself.
                    TvButton(onClick = { vod.toggleFolder(entry.key) }, onFocus = { pending = null; focusedRow = entry.key },
                        onLongClick = { prompt = holdPrompt(model, entry.folder) },
                        modifier = Modifier.padding(start = 18.dp * entry.depth).fillMaxWidth().tracked(side, entry.key)) { focused ->
                        val color = if (focused) Theme.bg else Theme.text
                        Row(Modifier.padding(horizontal = 10.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Icon(if (entry.open) Icons.Filled.FolderOpen else Icons.Filled.Folder, null, tint = color, modifier = Modifier.size(17.dp))
                            Label(entry.folder.name, size = 14.sp, weight = FontWeight.SemiBold, color = color, scroll = focused, modifier = Modifier.weight(1f))
                            Label("${entry.folder.cats.size}", size = 12.sp, color = if (focused) Theme.bg else Theme.muted)
                            Icon(if (entry.open) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, null, tint = color, modifier = Modifier.size(18.dp))
                        }
                    }
                    return@items
                }
                val title = when (entry) {
                    is SideEntry.Continue -> "Continue watching"
                    is SideEntry.Search -> "Search"
                    is SideEntry.Category -> entry.cat.label
                    else -> ""
                }
                val icon = when (entry) {
                    is SideEntry.Continue -> Icons.Filled.History
                    is SideEntry.Search -> Icons.Filled.Search
                    else -> null
                }
                val indent = if (entry is SideEntry.Category) 18.dp * entry.depth else 0.dp
                val cat = (entry as? SideEntry.Category)?.cat
                val fav = cat != null && vod.isFavourite(cat)
                TvButton(onClick = { vod.selected = entry.key; vod.detail = null; pending = null },
                    selected = vod.selected == entry.key, onFocus = { pending = entry.key; focusedRow = entry.key },
                    // Hold select on a category: Add to / Remove from Favourites, Hide (3.10, like the EPG).
                    onLongClick = cat?.let { c -> { prompt = holdPrompt(model, c) { next -> prompt = next } } },
                    modifier = Modifier.padding(start = indent).fillMaxWidth().tracked(side, entry.key)) { focused ->
                    val color = if (focused) Theme.bg else Theme.text
                    Row(Modifier.padding(horizontal = 10.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        if (icon != null) Icon(icon, null, tint = color, modifier = Modifier.size(17.dp))
                        Label(title, size = if (indent > 0.dp) 13.sp else 14.sp, weight = FontWeight.SemiBold, color = color, scroll = focused,
                            modifier = Modifier.weight(1f, fill = false))
                        if (fav) Icon(Icons.Filled.Favorite, "Favourite", tint = if (focused) Theme.bg else Theme.accent, modifier = Modifier.size(14.dp))
                    }
                }
            }
            if (vod.categoriesLoading) item { Box(Modifier.padding(16.dp)) { Spinner(24.dp) } }
        }
        val pane = Modifier.weight(1f).fillMaxHeight()
        BehindPlayerBar(model) {
            Box(pane) {
                val open = vod.detail
                when {
                    open != null -> VodDetail(model, open, tv = true)
                    vod.selected == VodStore.SEARCH -> TvSearch(model)
                    vod.selected == VodStore.CONTINUE -> PosterGrid(model, recent.map { it.item }, tv = true,
                        captions = recent.associate { it.item.key to (it.episodeLabel ?: vodClock(it.duration - it.position) + " left") },
                        progress = recent.associate { it.item.key to it.fraction },
                        header = {
                            if (recent.isNotEmpty()) Row(Modifier.fillMaxWidth().padding(bottom = 6.dp),
                                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
                                Label("Hold select on a title to reset its watch history.", size = 12.sp, color = Theme.muted)
                                TvButton(onClick = {
                                    vod.progress.clear(kind)
                                    model.notice = if (kind == VodKind.MOVIE) "Cleared movie watch history." else "Cleared TV show watch history."
                                }) { focused ->
                                    Row(Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
                                        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                        Icon(Icons.Filled.DeleteOutline, null, tint = if (focused) Theme.bg else Theme.text, modifier = Modifier.size(16.dp))
                                        Label("Clear Continue watching", size = 13.sp, weight = FontWeight.SemiBold, color = if (focused) Theme.bg else Theme.text)
                                    }
                                }
                            }
                        },
                        onLongClick = { item ->
                            prompt = HoldPrompt(item.name, listOf(
                                HoldOption("Reset watch history", Icons.Filled.History) {
                                    val epKeys = (vod.details[item.key]?.seasons?.flatMap { s -> s.episodes.map { it.key } } ?: emptyList()) +
                                        recent.filter { it.item.key == item.key }.mapNotNull { it.episodeId?.let { id -> "e:$id" } }
                                    vod.progress.remove(item, epKeys)
                                    model.notice = "Reset watch history for ${item.name}."
                                }
                            ))
                        }) { item ->
                        val r = recent.firstOrNull { it.item.key == item.key }
                        if (item.kind == VodKind.MOVIE && r != null) vod.playMovie(item) else vod.open(item)
                    }
                    else -> CategoryPosters(model, vod.category(vod.selected), tv = true, onLongClick = { item ->
                        if (vod.progress.spot(item.key) != null || recent.any { it.item.key == item.key }) {
                            prompt = HoldPrompt(item.name, listOf(
                                HoldOption("Reset watch history", Icons.Filled.History) {
                                    val epKeys = (vod.details[item.key]?.seasons?.flatMap { s -> s.episodes.map { it.key } } ?: emptyList()) +
                                        recent.filter { it.item.key == item.key }.mapNotNull { it.episodeId?.let { id -> "e:$id" } }
                                    vod.progress.remove(item, epKeys)
                                    model.notice = "Reset watch history for ${item.name}."
                                }
                            ))
                        }
                    })
                }
            }
        }
    }
}

@Composable
private fun CategoryPosters(model: AppModel, cat: VodCategory?, tv: Boolean, onLongClick: ((VodItem) -> Unit)? = null) {
    val vod = model.vod
    if (cat == null) {
        Status(vod.error ?: if (vod.categoriesLoading || !vod.categoriesLoaded) null else if (vod.kind == VodKind.MOVIE) "Your provider has no movies." else "Your provider has no TV shows.", loading = vod.categoriesLoading)
        return
    }
    LaunchedEffect(cat.key) { vod.load(cat) }
    val items = vod.lists[cat.key]
    when {
        items == null -> Status(if (cat.key in vod.listLoading) null else vod.error, loading = cat.key in vod.listLoading)
        items.isEmpty() -> Status("Nothing in this category.")
        else -> PosterGrid(model, items, tv, onLongClick = onLongClick) { vod.open(it) }
    }
}

@Composable
private fun Status(message: String?, loading: Boolean = false) {
    Box(Modifier.fillMaxWidth().padding(top = 40.dp), contentAlignment = Alignment.TopCenter) {
        if (loading || message == null) Spinner(32.dp)
        else Label(message, size = 15.sp, color = Theme.muted, maxLines = 3)
    }
}

@Composable
private fun PosterGrid(model: AppModel, items: List<VodItem>, tv: Boolean, captions: Map<String, String> = emptyMap(),
                       progress: Map<String, Float> = emptyMap(), header: (@Composable () -> Unit)? = null,
                       onLongClick: ((VodItem) -> Unit)? = null, onClick: (VodItem) -> Unit) {
    val vod = model.vod
    val targets = remember { FocusTargets() }
    // Back from a page: focus goes back to the poster it was opened from.
    LaunchedEffect(vod.refocus) {
        if (!vod.refocus) return@LaunchedEffect
        delay(60)
        if (tv) vod.lastItemKey?.let { targets.focus(it) }
        vod.refocus = false
    }
    LazyVerticalGrid(
        columns = GridCells.Adaptive(if (tv) 128.dp else 104.dp),
        modifier = Modifier.fillMaxSize().then(if (tv) Modifier.enterAt { targets[vod.lastItemKey] } else Modifier),
        contentPadding = PaddingValues(top = 8.dp, bottom = 8.dp + (if (tv) barInset(model) else 0.dp), start = if (tv) 0.dp else 12.dp, end = if (tv) 0.dp else 12.dp),
        horizontalArrangement = Arrangement.spacedBy(if (tv) 10.dp else 8.dp),
        verticalArrangement = Arrangement.spacedBy(if (tv) 10.dp else 12.dp),
    ) {
        if (header != null) item(span = { androidx.compose.foundation.lazy.grid.GridItemSpan(maxLineSpan) }) { header() }
        items(items, key = { it.key }) { item ->
            PosterCard(model, item, caption = captions[item.key] ?: item.year, progress = progress[item.key] ?: (model.vod.progress.spot(item.key)
                ?.takeIf { !it.finished }?.fraction), modifier = Modifier.tracked(targets, item.key),
                onLongClick = onLongClick?.let { cb -> { cb(item) } }) { onClick(item) }
        }
    }
}

@Composable
private fun PosterCard(model: AppModel, item: VodItem, caption: String?, progress: Float?, modifier: Modifier = Modifier,
                       onLongClick: (() -> Unit)? = null, onClick: () -> Unit) {
    TvButton(onClick = onClick, onLongClick = onLongClick, modifier = modifier.fillMaxWidth(), shape = RoundedCornerShape(10.dp)) { focused ->
        Column(Modifier.padding(4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Poster(model, item, Modifier.fillMaxWidth(), progress)
            Label(item.name, size = 12.sp, weight = FontWeight.SemiBold, maxLines = 2, color = if (focused) Theme.bg else Theme.text)
            if (!caption.isNullOrEmpty()) Label(caption, size = 11.sp, color = if (focused) Theme.bg.copy(alpha = 0.7f) else Theme.muted)
        }
    }
}

@Composable
private fun Poster(model: AppModel, item: VodItem, modifier: Modifier, progress: Float? = null) {
    Box(modifier.aspectRatio(2f / 3f).clip(RoundedCornerShape(8.dp)).background(Theme.raised), contentAlignment = Alignment.Center) {
        if (item.poster != null) {
            AsyncImage(model = item.poster, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
        } else {
            Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.padding(8.dp)) {
                Icon(if (item.kind == VodKind.MOVIE) Icons.Filled.Movie else Icons.Filled.LiveTv, null, tint = Theme.muted, modifier = Modifier.size(26.dp))
                Spacer(Modifier.height(6.dp))
                Label(item.name, size = 12.sp, color = Theme.soft, maxLines = 4, align = androidx.compose.ui.text.style.TextAlign.Center)
            }
        }
        if (progress != null && progress > 0f) Box(Modifier.align(Alignment.BottomStart).fillMaxWidth().padding(6.dp)) {
            ThinProgress(progress)
        }
    }
}

@Composable
private fun TvSearch(model: AppModel) {
    val vod = model.vod
    LaunchedEffect(Unit) { vod.loadEverything() }
    Column(Modifier.fillMaxSize().padding(top = 8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Field(vod.kind.searchHint(), vod.query, { vod.query = it }, width = 420.dp)
            if (vod.kind in vod.everythingLoading) Spinner(20.dp)
        }
        SearchResults(model, tv = true)
    }
}

@Composable
private fun SearchResults(model: AppModel, tv: Boolean) {
    val vod = model.vod
    // Searched off the main thread a moment after typing stops (a full film list can be 50,000+ names), like the EPG.
    var results by remember { mutableStateOf<List<VodItem>>(emptyList()) }
    LaunchedEffect(vod.query, vod.everything, vod.lists, vod.kind) {
        if (vod.query.trim().length < 2) { results = emptyList(); return@LaunchedEffect }
        kotlinx.coroutines.delay(250)
        results = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) { vod.searchResults() }
    }
    val loading = vod.kind in vod.everythingLoading
    when {
        vod.query.trim().length < 2 -> Label(if (loading) "Type at least two letters (the full list is still downloading, so early results may be partial)." else "Type at least two letters.",
            size = 13.sp, color = Theme.muted, maxLines = 2, modifier = Modifier.padding(12.dp))
        results.isEmpty() -> Label(if (loading) "Searching…" else "Nothing found.", size = 13.sp, color = Theme.muted,
            modifier = Modifier.padding(12.dp))
        else -> PosterGrid(model, results, tv) { vod.open(it) }
    }
}

// MARK: A film's or show's page (TVs and phones)

@Composable
private fun VodDetail(model: AppModel, item: VodItem, tv: Boolean) {
    val vod = model.vod
    val d = vod.details[item.key]
    val first = remember(item.key) { FocusRequester() }
    // Focus on Play when the page opens, and again when the film closes.
    LaunchedEffect(item.key, d != null, vod.playing == null) { if (tv && vod.playing == null) { delay(80); runCatching { first.requestFocus() } } }
    val big = if (tv) 1f else 0.9f
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())
        .padding(top = 8.dp, bottom = 16.dp + (if (tv) barInset(model) else 0.dp), start = if (tv) 0.dp else 16.dp, end = if (tv) 0.dp else 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (!tv && d?.backdrop != null) {
            AsyncImage(model = d.backdrop, contentDescription = null, contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxWidth().aspectRatio(16f / 9f).clip(RoundedCornerShape(12.dp)))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(if (tv) 24.dp else 14.dp)) {
            Poster(model, item, Modifier.width(if (tv) 190.dp else 110.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Label(item.name, size = (24 * big).sp, weight = FontWeight.Bold, maxLines = 3)
                val meta = listOfNotNull(d?.year ?: item.year, d?.durationSecs?.takeIf { it > 0 }?.let(::vodDuration),
                    (d?.rating ?: item.rating)?.let { "★ $it" }, d?.seasons?.takeIf { it.isNotEmpty() }?.let { "${it.size} season${if (it.size == 1) "" else "s"}" })
                if (meta.isNotEmpty()) Label(meta.joinToString("  ·  "), size = 14.sp, color = Theme.soft)
                d?.genre?.let { Label(it, size = 13.sp, color = Theme.muted, maxLines = 2) }
                if (d != null && d.badges.isNotEmpty()) {
                    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        d.badges.forEach { Badge(it) }
                    }
                }
                PlayButtons(model, item, d, first, tv)
                if (tv) Description(d)
            }
        }
        if (!tv) Description(d)
        when {
            d == null && vod.detailError != null -> Label(vod.detailError ?: "", size = 13.sp, color = Theme.losing, maxLines = 3)
            d == null -> Box(Modifier.padding(12.dp)) { Spinner(26.dp) }
            item.kind == VodKind.SERIES -> Episodes(model, item, d, tv)
        }
    }
}

@Composable
private fun Description(d: VodDetails?) {
    if (d == null) return
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        d.plot?.let { Label(it, size = 14.sp, color = Theme.soft, maxLines = 8) }
        d.cast?.let { Label("Cast: $it", size = 12.sp, color = Theme.muted, maxLines = 2) }
        d.director?.let { Label("Director: $it", size = 12.sp, color = Theme.muted, maxLines = 1) }
    }
}

@Composable
private fun PlayButtons(model: AppModel, item: VodItem, d: VodDetails?, first: FocusRequester, tv: Boolean) {
    val vod = model.vod
    Row(Modifier.padding(vertical = 4.dp).horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        if (item.kind == VodKind.MOVIE) {
            val spot = vod.progress.spot(item.key)?.takeIf { !it.finished && it.position > 0 }
            if (spot != null) {
                ActionButton("Resume from ${vodClock(spot.position)}", Icons.Filled.PlayArrow, primary = true, modifier = Modifier.focusRequester(first)) { vod.playMovie(item) }
                ActionButton("Play from the start", Icons.Filled.Replay) { vod.playMovie(item, fromStart = true) }
            } else {
                ActionButton("Play", Icons.Filled.PlayArrow, primary = true, modifier = Modifier.focusRequester(first)) { vod.playMovie(item) }
            }
        } else {
            val ep = if (d != null) vod.currentEpisode(item) else null
            if (ep != null) {
                val spot = vod.progress.spot(ep.key)?.takeIf { !it.finished && it.position > 0 }
                ActionButton(if (spot != null) "Resume ${ep.label} · ${vodClock(spot.position)}" else "Play ${ep.label}", Icons.Filled.PlayArrow,
                    primary = true, modifier = Modifier.focusRequester(first)) { vod.playEpisode(item, ep) }
            }
        }
    }
}

@Composable
private fun ActionButton(title: String, icon: androidx.compose.ui.graphics.vector.ImageVector, primary: Boolean = false,
                         modifier: Modifier = Modifier, onClick: () -> Unit) {
    TvButton(onClick = onClick, modifier = modifier, shape = RoundedCornerShape(22.dp), background = if (primary) Theme.accent else Theme.raised) { focused ->
        val color = when { focused -> Theme.bg; primary -> Theme.onAccent; else -> Theme.text }
        Row(Modifier.padding(horizontal = 18.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(icon, null, tint = color, modifier = Modifier.size(18.dp))
            Label(title, size = 14.sp, weight = FontWeight.Bold, color = color)
        }
    }
}

@Composable
private fun Episodes(model: AppModel, item: VodItem, d: VodDetails, tv: Boolean) {
    val vod = model.vod
    if (d.seasons.isEmpty()) { Label("No episodes listed.", size = 13.sp, color = Theme.muted); return }
    val startSeason = vod.currentEpisode(item)?.season ?: d.seasons.first().number
    var season by remember(item.key) { mutableStateOf(startSeason) }
    val current = d.seasons.firstOrNull { it.number == season } ?: d.seasons.first()
    if (d.seasons.size > 1) Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        d.seasons.forEach { s ->
            if (tv) TvButton(onClick = { season = s.number }, selected = s.number == current.number, onFocus = { season = s.number },
                shape = RoundedCornerShape(18.dp), background = Theme.card) { focused ->
                Label(s.name, size = 13.sp, weight = FontWeight.SemiBold, color = if (focused) Theme.bg else Theme.text,
                    modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp))
            } else TouchChip(s.number == current.number, onClick = { season = s.number }) { color ->
                Label(s.name, size = 14.sp, weight = FontWeight.SemiBold, color = color)
            }
        }
    }
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        current.episodes.forEach { ep ->
            val spot = vod.progress.spot(ep.key)
            TvButton(onClick = { vod.playEpisode(item, ep) }, modifier = Modifier.fillMaxWidth(), background = Theme.card) { focused ->
                Row(Modifier.padding(horizontal = 12.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Label("${ep.number}", size = 15.sp, weight = FontWeight.Bold, color = if (focused) Theme.bg else Theme.muted,
                        modifier = Modifier.width(28.dp))
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Label(ep.title, size = 14.sp, weight = FontWeight.SemiBold, color = if (focused) Theme.bg else Theme.text, maxLines = 2)
                        ep.plot?.let { Label(it, size = 12.sp, color = if (focused) Theme.bg.copy(alpha = 0.7f) else Theme.muted, maxLines = 2) }
                        if (spot != null && !spot.finished && spot.position > 0) ThinProgress(spot.fraction, Modifier.widthIn(max = 220.dp))
                    }
                    if (ep.durationSecs > 0) Label(vodDuration(ep.durationSecs), size = 12.sp, color = if (focused) Theme.bg else Theme.muted)
                    if (spot?.finished == true) Icon(Icons.Filled.CheckCircle, "Watched", tint = if (focused) Theme.bg else Theme.winning, modifier = Modifier.size(18.dp))
                }
            }
        }
    }
}

// MARK: Phones and tablets

@Composable
fun PhoneMovies(model: AppModel, kind: VodKind) {
    val vod = model.vod
    LaunchedEffect(kind) { vod.show(kind) }
    if (vod.kind != kind) return
    LaunchedEffect(kind, vod.categoriesLoaded) { if (vod.categoriesLoaded) vod.loadEverything(kind) }
    val recent = vod.recentOf(kind)
    val open = vod.detail
    val selected = vod.selected
    Column(Modifier.fillMaxSize()) {
        when {
            open != null -> {
                PhoneHeader(open.name) { vod.closeDetail() }
                Box(Modifier.weight(1f)) { VodDetail(model, open, tv = false) }
            }
            selected == VodStore.SEARCH -> {
                PhoneHeader("Search") { vod.selected = null }
                LaunchedEffect(Unit) { vod.loadEverything() }
                Box(Modifier.padding(horizontal = 12.dp, vertical = 4.dp)) {
                    TouchField(kind.searchHint(), vod.query, { vod.query = it }, leading = Icons.Filled.Search)
                }
                Box(Modifier.weight(1f)) { SearchResults(model, tv = false) }
            }
            selected == VodStore.CONTINUE -> {
                PhoneHeader("Continue watching") { vod.selected = null }
                Box(Modifier.weight(1f)) {
                    PosterGrid(model, recent.map { it.item }, tv = false,
                        captions = recent.associate { it.item.key to (it.episodeLabel ?: vodClock(it.duration - it.position) + " left") },
                        progress = recent.associate { it.item.key to it.fraction }) { vod.open(it) }
                }
            }
            selected != null -> {
                val cat = vod.category(selected)
                PhoneHeader(cat?.label ?: "") { vod.selected = null }
                Box(Modifier.weight(1f)) { CategoryPosters(model, cat, tv = false) }
            }
            else -> PhoneMoviesHome(model, kind)
        }
    }
}

@Composable
private fun PhoneHeader(title: String, back: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        RoundButton(Icons.Filled.ArrowBack, "Back", fill = Theme.card) { back() }
        Label(title, size = 18.sp, weight = FontWeight.Bold, modifier = Modifier.weight(1f))
    }
}

@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun PhoneMoviesHome(model: AppModel, kind: VodKind) {
    val vod = model.vod
    var prompt by remember { mutableStateOf<HoldPrompt?>(null) }
    // A menu can open a follow-up one (Move to folder…): closing only clears the menu that's showing.
    prompt?.let { p -> key(p) { HoldMenu(p) { if (prompt === p) prompt = null } } }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp)) {
        item {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Label(if (kind == VodKind.MOVIE) "Movies" else "TV Shows", size = 24.sp, weight = FontWeight.Bold, modifier = Modifier.weight(1f))
                RoundButton(Icons.Filled.Search, "Search", fill = Theme.card) { vod.selected = VodStore.SEARCH }
            }
        }
        // 3.14: Group Categories, like the EPG's.
        item {
            TouchChip(model.settings.vodGrouped, onClick = { model.settings.vodGrouped = !model.settings.vodGrouped }) { color ->
                Icon(if (Premium.locked(Premium.Feature.FOLDERS)) Icons.Filled.Lock else Icons.Filled.Layers, null, tint = color, modifier = Modifier.size(16.dp))
                Label("Group Categories", size = 14.sp, weight = FontWeight.SemiBold, color = color)
            }
        }
        val recent = vod.recentOf(kind)
        if (recent.isNotEmpty()) {
            item {
                Row(Modifier.fillMaxWidth().padding(top = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Label("CONTINUE WATCHING", size = 12.sp, weight = FontWeight.SemiBold, color = Theme.muted, modifier = Modifier.weight(1f))
                    if (recent.size > 3) Label("See all", size = 13.sp, color = Theme.accent, modifier = Modifier.clickable { vod.selected = VodStore.CONTINUE })
                }
            }
            item {
                LazyRow(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    items(recent, key = { it.item.key }) { r ->
                        Box(Modifier.width(112.dp)) {
                            PosterCard(model, r.item, caption = r.episodeLabel ?: (vodClock(r.duration - r.position) + " left"), progress = r.fraction) {
                                if (r.item.kind == VodKind.MOVIE) vod.playMovie(r.item) else vod.open(r.item)
                            }
                        }
                    }
                }
            }
        }
        // 3.8: New releases first, then folders (tap to open), then A–Z.
        val grouped = vod.groupedOf(kind)
        val rows = categoryEntries(grouped, vod.openFolders)
        if (rows.isNotEmpty()) {
            item { Label("CATEGORIES", size = 12.sp, weight = FontWeight.SemiBold, color = Theme.muted, modifier = Modifier.padding(top = 14.dp, bottom = 2.dp)) }
            items(rows, key = { it.key }) { row ->
                when (row) {
                    is SideEntry.Folder -> Row(Modifier.padding(start = 20.dp * row.depth).fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(Theme.card)
                        .combinedClickable(onLongClick = { prompt = holdPrompt(model, row.folder) }) { vod.toggleFolder(row.key) }
                        .padding(horizontal = 14.dp, vertical = 13.dp), verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Icon(if (row.open) Icons.Filled.FolderOpen else Icons.Filled.Folder, null, tint = Theme.soft, modifier = Modifier.size(20.dp))
                        Label(row.folder.name, size = 15.sp, weight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                        Label("${row.folder.cats.size}", size = 13.sp, color = Theme.muted)
                        Icon(if (row.open) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, null, tint = Theme.muted, modifier = Modifier.size(20.dp))
                    }
                    is SideEntry.Category -> Row(Modifier.padding(start = 20.dp * row.depth).fillMaxWidth().clip(RoundedCornerShape(10.dp))
                        .background(Theme.card)
                        // Press and hold: Add to / Remove from Favourites, Hide (3.10, like the EPG).
                        .combinedClickable(onLongClick = { prompt = holdPrompt(model, row.cat) { next -> prompt = next } }) { vod.selected = row.cat.key }
                        .padding(horizontal = 14.dp, vertical = 13.dp), verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Label(row.cat.label, size = 15.sp, modifier = Modifier.weight(1f))
                        if (vod.isFavourite(row.cat)) Icon(Icons.Filled.Favorite, "Favourite", tint = Theme.accent, modifier = Modifier.size(16.dp))
                        Icon(Icons.Filled.ChevronRight, null, tint = Theme.muted, modifier = Modifier.size(20.dp))
                    }
                    else -> Unit
                }
            }
        }
        if (vod.categoriesLoading) item { Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { Spinner(28.dp) } }
        vod.error?.let { e -> item { Label(e, size = 13.sp, color = Theme.losing, maxLines = 3, modifier = Modifier.padding(top = 12.dp)) } }
        if (vod.categoriesLoaded && vod.categoriesOf(kind).isEmpty())
            item { Label(if (kind == VodKind.MOVIE) "Your provider has no movies." else "Your provider has no TV shows.", size = 14.sp, color = Theme.muted, modifier = Modifier.padding(top = 12.dp)) }
    }
}
