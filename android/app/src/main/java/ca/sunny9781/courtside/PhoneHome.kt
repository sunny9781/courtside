package ca.sunny9781.courtside

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Icon
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

private fun phoneSport(s: HomeSelection): Sport? = when (s) {
    is HomeSelection.OfSport -> s.sport
    is HomeSelection.OfLeague -> League.all.firstOrNull { it.id == s.leagueId }?.sport
    is HomeSelection.AllLeagues -> s.sport
    is HomeSelection.Finished -> s.sport
    else -> null
}

/** A sport's leagues get chips when there are several, or finished games (for the Finished chip, 2.45). */
private fun hasChips(model: AppModel, sport: Sport) =
    model.leagues(sport).size > 1 || model.games(sport).any { it.state == GameState.FINISHED }

/** Finished (2.45): the sport's finished games on their own, out of the other lists. */
@Composable
private fun FinishedChip(model: AppModel, sport: Sport, selection: HomeSelection) {
    val done = model.games(sport).count { it.state == GameState.FINISHED }
    if (done == 0) return
    TouchChip(selection == HomeSelection.Finished(sport), onClick = {
        model.pickedSport = true; model.homeSelection = HomeSelection.Finished(sport)
    }) { color ->
        Label("Finished", size = 14.sp, weight = FontWeight.SemiBold, color = color)
        Label("$done", size = 13.sp, color = color.copy(alpha = 0.8f))
    }
}

private fun phoneSorted(games: List<Game>) = games.sortedWith(
    GameProgress.order)

private data class Sec(val id: String, val league: League, val games: List<Game>)

/** Pull down to download fresh channels and guide (with a spinner until it's done). */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PullToRefresh(model: AppModel, modifier: Modifier = Modifier, content: @Composable BoxScope.() -> Unit) {
    var pulled by remember { mutableStateOf(false) }
    LaunchedEffect(pulled) {
        if (!pulled) return@LaunchedEffect
        delay(800)
        snapshotFlow { model.loading }.first { !it }
        pulled = false
    }
    val state = androidx.compose.material3.pulltorefresh.rememberPullToRefreshState()
    androidx.compose.material3.pulltorefresh.PullToRefreshBox(
        isRefreshing = pulled, onRefresh = { pulled = true; model.refresh(force = true) }, modifier = modifier, state = state,
        indicator = {
            androidx.compose.material3.pulltorefresh.PullToRefreshDefaults.Indicator(state = state, isRefreshing = pulled,
                modifier = Modifier.align(Alignment.TopCenter), containerColor = Theme.raised, color = Theme.accent)
        }, content = content)
}

/**
 * Home: today's games for the sport you pick, as score cards two to a row, under a heading per league. The sports
 * and leagues are chips along the bottom, starting from the right edge. Tap a game for its streams.
 */
@Composable
fun PhoneHome(model: AppModel) {
    FollowTopSport(model)
    val selection = model.homeSelection
    val sport = phoneSport(selection)
    Column(Modifier.fillMaxSize()) {
        if (selection != HomeSelection.LiveNow && model.settings.futureDays) PhoneDayTabs(model)
        PullToRefresh(model, Modifier.weight(1f).fillMaxWidth()) {
            if (sport != null && sport in model.home.channelSports) SportChannelList(model, sport)
            else GameList(model, selection, sport)
        }
        HomeBottomBar(model, sport)
    }
}

@Composable
private fun FollowTopSport(model: AppModel) {
    val sports = model.orderedSports()
    val liveCount = model.liveGameCount
    // Opens on the top sport and follows it while everything loads, until you pick one; falls back if Live Now empties.
    LaunchedEffect(model.homeSelection, sports.firstOrNull(), liveCount) {
        val top = sports.firstOrNull() ?: return@LaunchedEffect
        val following = !model.pickedSport && System.currentTimeMillis() - model.openedAt < 90_000
        val emptySpecial = model.homeSelection == HomeSelection.LiveNow && liveCount == 0
        // 3.135: Live Now while something is live, the top sport otherwise, until you pick one.
        val want: HomeSelection = if (liveCount > 0) HomeSelection.LiveNow else HomeSelection.OfSport(top)
        val onDefault = model.homeSelection is HomeSelection.LiveNow || model.homeSelection is HomeSelection.OfSport
        if (emptySpecial) model.homeSelection = HomeSelection.OfSport(top)
        else if (following && onDefault && model.homeSelection != want) model.homeSelection = want
    }
}

/**
 * Tablets (like the iPad app): the sports down the left, and on the right the player (while something plays), the
 * league chips along the top, and as many score cards per row as fit. A game opens on the right; the sports stay.
 */
@Composable
fun TabletHome(model: AppModel) {
    FollowTopSport(model)
    val selection = model.homeSelection
    val sport = phoneSport(selection)
    Row(Modifier.fillMaxSize()) {
        TabletSportSidebar(model, sport)
        Box(Modifier.width(1.dp).fillMaxHeight().background(Theme.border))
        Column(Modifier.weight(1f).fillMaxHeight()) {
            PinnedSlot(model)
            val open = model.openGameId
            if (open != null) PhoneGame(model, open)
            else {
                if (selection != HomeSelection.LiveNow && model.settings.futureDays) PhoneDayTabs(model)
                if (sport != null && hasChips(model, sport)) LeagueChips(model, sport)
                PullToRefresh(model, Modifier.weight(1f).fillMaxWidth()) {
                    if (sport != null && sport in model.home.channelSports) SportChannelList(model, sport)
                    else BoxWithConstraints(Modifier.fillMaxSize()) {
                        GameList(model, selection, sport, columns = (maxWidth / 210.dp).toInt().coerceAtLeast(2))
                    }
                }
            }
        }
    }
}

@Composable
private fun TabletSportSidebar(model: AppModel, sport: Sport?) {
    LazyColumn(Modifier.width(250.dp).fillMaxHeight().background(Theme.sidebar), contentPadding = PaddingValues(vertical = 12.dp)) {
        item(key = "title") {
            Label("Sports", size = 12.sp, weight = FontWeight.Bold, color = Theme.muted,
                modifier = Modifier.padding(start = 18.dp, top = 4.dp, bottom = 8.dp))
        }
        val liveCount = model.liveGameCount
        if (liveCount > 0) {
            item(key = "live") {
                val on = model.homeSelection == HomeSelection.LiveNow
                Row(Modifier.padding(horizontal = 8.dp, vertical = 2.dp).fillMaxWidth().clip(RoundedCornerShape(10.dp))
                    .then(if (on) Modifier.background(Theme.selectedBrush) else Modifier)
                    .clickable {
                        model.pickedSport = true
                        if (model.openGameId != null) model.closeGame()
                        model.homeSelection = HomeSelection.LiveNow
                    }.padding(horizontal = 10.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Icon(Icons.Filled.Sensors, null, tint = if (on) Theme.accent else Theme.soft, modifier = Modifier.size(22.dp))
                    Column(Modifier.weight(1f)) {
                        Label("Live Now", size = 15.sp, weight = FontWeight.SemiBold)
                        Label("$liveCount live", size = 12.sp, color = Theme.muted)
                    }
                    Badge("$liveCount", fill = Theme.accent, color = Theme.onAccent)
                }
            }
            item(key = "sep") {
                Box(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 6.dp).height(1.dp).background(Theme.border))
            }
        }
        items(model.orderedSports(), key = { it.name }) { s ->
            val games = model.games(s)
            val channelOnly = s in model.home.channelSports
            val live = if (channelOnly) 0 else games.count { it.state == GameState.LIVE }
            val on = s == sport
            Row(Modifier.padding(horizontal = 8.dp, vertical = 2.dp).fillMaxWidth().clip(RoundedCornerShape(10.dp))
                .then(if (on) Modifier.background(Theme.selectedBrush) else Modifier)
                .clickable {
                    model.pickedSport = true
                    if (model.openGameId != null) model.closeGame()
                    if (phoneSport(model.homeSelection) != s) model.homeSelection = HomeSelection.OfSport(s)
                }
                .alpha(if (games.isEmpty()) 0.5f else 1f).padding(horizontal = 10.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Icon(s.icon, null, tint = if (on) Theme.accent else Theme.soft, modifier = Modifier.size(22.dp))
                Column(Modifier.weight(1f)) {
                    Label(s.title, size = 15.sp, weight = FontWeight.SemiBold)
                    Label(if (games.isEmpty()) "No games" else if (channelOnly) "${games.size} channels"
                        else if (model.homeDay > 0) "${games.size} games" else "${games.size} today",
                        size = 12.sp, color = Theme.muted)
                }
                if (live > 0) Badge("$live", fill = Theme.accent, color = Theme.onAccent)
            }
        }
    }
}

/** Tablets: the sport's leagues along the top, All first (left to right, unlike the phone's thumb-side row). */
/** A league chip: tap to show its games; hold for Hide (2.43, Settings › Sports brings it back). */
@Composable
private fun LeagueChip(model: AppModel, league: League, sport: Sport, selection: HomeSelection) {
    val g = model.gamesIn(league.id).filter { it.state != GameState.FINISHED }
    val live = g.count { it.state == GameState.LIVE }
    var menu by remember { mutableStateOf(false) }
    Box {
        TouchChip((selection as? HomeSelection.OfLeague)?.leagueId == league.id, Modifier.alpha(if (g.isEmpty()) 0.5f else 1f),
            onLongClick = { menu = true },
            onClick = { model.pickedSport = true; model.homeSelection = HomeSelection.OfLeague(league.id) }) { color ->
            LeagueLogo(model, league, 18.dp)
            Label(league.label, size = 14.sp, weight = FontWeight.SemiBold, color = color)
            if (live > 0) Badge("$live", fill = Theme.accent, color = Theme.onAccent)
            else if (g.isNotEmpty()) Label("${g.size}", size = 13.sp, color = color.copy(alpha = 0.8f))
        }
        androidx.compose.material3.DropdownMenu(menu, { menu = false }) {
            androidx.compose.material3.DropdownMenuItem(text = { androidx.compose.material3.Text(Tr.tr("Hide ${league.label}")) },
                onClick = {
                    menu = false
                    if (selection == HomeSelection.OfLeague(league.id)) model.homeSelection = HomeSelection.OfSport(sport)
                    model.setLeagueHidden(league.id, true)
                    model.notice = "${league.label} is hidden. Settings › Sports brings it back."
                })
        }
    }
}

@Composable
private fun LeagueChips(model: AppModel, sport: Sport) {
    val selection = model.homeSelection
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        TouchChip(selection == HomeSelection.OfSport(sport), onClick = {
            model.pickedSport = true; model.homeSelection = HomeSelection.OfSport(sport)
        }) { color -> Label("All", size = 14.sp, weight = FontWeight.SemiBold, color = color) }
        for (league in model.leagues(sport)) {
            LeagueChip(model, league, sport, selection)
        }
        FinishedChip(model, sport, selection)
    }
}

@Composable
private fun GameList(model: AppModel, selection: HomeSelection, sport: Sport?, columns: Int = 2) {
    val sections by remember(selection) { derivedStateOf { when (selection) {
        is HomeSelection.LiveNow -> model.orderedSports().flatMap { s -> model.leagues(s) }.mapNotNull { l ->
            val g = model.gamesIn(l.id).filter { it.state == GameState.LIVE && !it.id.startsWith("guide-") }
            if (g.isEmpty()) null else Sec(l.id, l, phoneSorted(g))
        }
        // Finished games are under Finished (2.45), not here.
        is HomeSelection.OfSport -> model.leagues(selection.sport).mapNotNull { l ->
            val g = model.gamesIn(l.id).filter { it.state != GameState.FINISHED }
            if (g.isEmpty()) null else Sec(l.id, l, phoneSorted(g))
        }
        is HomeSelection.AllLeagues -> emptyList()   // TVs only (3.165)
        is HomeSelection.OfLeague -> League.all.firstOrNull { it.id == selection.leagueId }?.let {
            listOf(Sec(it.id, it, phoneSorted(model.gamesIn(it.id).filter { g -> g.state != GameState.FINISHED })))
        } ?: emptyList()
        is HomeSelection.Finished -> model.leagues(selection.sport).mapNotNull { l ->
            val g = model.gamesIn(l.id).filter { it.state == GameState.FINISHED }
            if (g.isEmpty()) null else Sec(l.id, l, phoneSorted(g))
        }
    } } }
    // NFL RedZone (2.41): a card that opens a game screen of its channels, while an NFL game is live.
    val nflLive = (sport == Sport.FOOTBALL || selection == HomeSelection.LiveNow) && model.gamesIn("nfl").any { it.state == GameState.LIVE }
    val redZone = if (nflLive) model.redZoneGame() else null

    fun LazyListScope.cards(games: List<Game>, prefix: String) {
        items(games.chunked(columns), key = { "$prefix:${it.first().id}" }, contentType = { "cards" }) { row ->
            Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 5.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                for (game in row) PhoneGameCard(model, game, Modifier.weight(1f)) { openCard(model, game) }
                repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }

    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(vertical = 12.dp)) {
        item(key = "status") { HomeStatus(model) }
        val rzInNfl = redZone != null && sections.any { it.id == "nfl" }
        if (redZone != null && !rzInNfl) item(key = "rz") { RedZoneRow(model, redZone) }
        if (sections.isEmpty()) item(key = "empty") {
            Label(when {
                model.homeDay > 0 && model.dayLoading -> "Loading…"
                model.homeDay > 0 -> "No games on ${model.dayTabs()[model.homeDay]}."
                model.loading || model.games.isEmpty() -> "Loading today's games…"
                else -> "No games today."
            },
                size = 15.sp, color = Theme.muted, modifier = Modifier.padding(16.dp))
        }
        // 3.165 (Sunny): leagues fold on Live Now only; on a sport's own page the chips pick one instead.
        val folds = selection == HomeSelection.LiveNow
        val folded = if (folds) model.settings.collapsedLeagueSet else emptySet()
        // Leagues with only one game (with two to a row) share a row (2.43), each with its name above its card.
        val packs = packRows(sections, columns) { sec -> if (rzInNfl && sec.id == "nfl") columns else sec.games.size }
        for (pack in packs) if (pack.size > 1) {
            item(key = "pk:${pack.first().id}") {
                Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    for (sec in pack) Column(Modifier.weight(sec.games.size.toFloat())) {
                        LeagueHeading(model, sec.league, folds, Modifier.padding(top = 14.dp, bottom = 9.dp))
                        if (sec.id !in folded) Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            for (game in sec.games) PhoneGameCard(model, game, Modifier.weight(1f)) { openCard(model, game) }
                        }
                    }
                    val used = pack.sumOf { it.games.size }
                    if (used < columns) Spacer(Modifier.weight((columns - used).toFloat()))
                }
            }
        } else for (s in pack) {
            item(key = "h:${s.id}") {
                LeagueHeading(model, s.league, folds, Modifier.padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 4.dp))
            }
            if (rzInNfl && s.id == "nfl") item(key = "rz") { RedZoneRow(model, redZone!!) }
            if (s.id !in folded) cards(s.games, s.id)
        }
    }
}

/** 3.147 (Sunny): on Live Now, tap a league's heading to fold its score cards away (and again to show them); remembered per league. */
@Composable
private fun LeagueHeading(model: AppModel, league: League, folds: Boolean, modifier: Modifier) {
    val folded = league.id in model.settings.collapsedLeagueSet
    Row(if (folds) modifier.clickable { model.settings.toggleLeagueCollapsed(league.id) } else modifier, verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        LeagueLogo(model, league, 24.dp)
        Label(league.label, size = 20.sp, weight = FontWeight.Bold)
        if (folds) Icon(if (folded) Icons.Filled.ExpandMore else Icons.Filled.ExpandLess, if (folded) "Show scores" else "Minimise scores",
            tint = Theme.muted, modifier = Modifier.size(20.dp))
    }
}

/** The update that's ready to install, the EPG download, and anything that went wrong. */
@Composable
private fun HomeStatus(model: AppModel) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        val ready = Updater.readyVersion
        val downloading = Updater.downloading
        if (ready != null || downloading != null) {
            Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(Theme.card)
                .clickable(enabled = ready != null && downloading == null && !Updater.opening) { Updater.installNow(context) }
                .padding(horizontal = 14.dp, vertical = 11.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Icon(Icons.Filled.SystemUpdate, null, tint = Theme.accent, modifier = Modifier.size(20.dp))
                Label(if (downloading != null) "Downloading $downloading${Updater.downloadProgress?.let { " · ${(it * 100).toInt()}%" } ?: ""}"
                      else "Courtside $ready is ready", size = 14.sp, weight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                if (Updater.opening) {
                    androidx.compose.material3.CircularProgressIndicator(color = Theme.accent, trackColor = Color.Transparent,
                        strokeWidth = 2.dp, modifier = Modifier.size(16.dp))
                    Label("Opening installer…", size = 14.sp, weight = FontWeight.Bold, color = Theme.accent)
                } else if (downloading == null) Label("Install", size = 14.sp, weight = FontWeight.Bold, color = Theme.accent)
            }
        }
        // Left: the EPG refresh. Right: refresh (3.28: no time; Settings › Updates has it).
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) {
                when {
                    model.refreshWaiting -> Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Icon(Icons.Filled.Schedule, null, tint = Theme.muted, modifier = Modifier.size(14.dp))
                        Label("EPG refreshes after this stream", size = 12.sp, weight = FontWeight.SemiBold, color = Theme.muted)
                    }
                    model.guideLoading && !model.loading ->
                        Label("Refreshing EPG…", size = 12.sp, weight = FontWeight.SemiBold, color = Theme.muted)
                }
            }
            val saved = model.updatedAt
            if (model.loading) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Spinner(12.dp)
                Label("Downloading channels…", size = 12.sp, color = Theme.muted)
            } else if (saved != null) Row(Modifier.clip(RoundedCornerShape(8.dp)).clickable { model.refresh(force = true) }
                .padding(horizontal = 6.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                Icon(Icons.Filled.Refresh, "Refresh", tint = Theme.muted, modifier = Modifier.size(14.dp))
                Label("Refresh", size = 12.sp, color = Theme.muted)
            }
        }
        model.error?.let { e ->
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Icon(Icons.Filled.Warning, null, tint = Theme.muted, modifier = Modifier.size(14.dp))
                Label(e, size = 12.sp, color = Theme.muted, maxLines = 3)
            }
        }
    }
}

/** "Later today · 6" / "Finished · 6": tap to show or hide them. */
@Composable
private fun Fold(title: String, open: Boolean, color: Color = Theme.muted, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Icon(if (open) Icons.Filled.ExpandMore else Icons.Filled.ChevronRight, null, tint = color, modifier = Modifier.size(16.dp))
        Label(title, size = 14.sp, weight = FontWeight.SemiBold, color = color)
    }
}

/** Tap the one that's playing for full screen; another replaces it at the top; with nothing playing, see `AppModel.pick`. */
fun tapChannel(model: AppModel, channel: Channel, lineup: List<Channel>, gameTitle: String? = null) =
    model.pick(channel, gameTitle, lineup.ifEmpty { listOf(channel) }, from = "home")

/** A sport with channels instead of scores (pickleball): its channels under a heading per category. */
@Composable
private fun SportChannelList(model: AppModel, sport: Sport) {
    val channels by remember(sport) { derivedStateOf {
        val title = sport.title.lowercase()
        model.channelSportGames(sport).flatMap { model.streams(it.id) }.map { it.channel }.distinctBy { it.id }
            .sortedWith(compareBy({ !it.name.lowercase().contains(title) }, { it.name }))
    } }
    val byCategory = remember(channels) { channels.groupBy { it.categoryName.ifEmpty { "Other" } } }
    val lineup = remember(byCategory) { byCategory.values.flatten() }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(vertical = 12.dp)) {
        item(key = "status") { HomeStatus(model) }
        if (channels.isEmpty()) item(key = "none") {
            Label("Nothing on today.", size = 15.sp, color = Theme.muted, modifier = Modifier.padding(16.dp))
        }
        for ((category, list) in byCategory) {
            item(key = "h:$category") {
                Label(category.uppercase(), size = 11.sp, weight = FontWeight.Bold, color = Theme.muted,
                    modifier = Modifier.padding(start = 16.dp, top = 14.dp, bottom = 4.dp))
            }
            items(list, key = { "c:${it.id}" }) { ch ->
                PhoneChannelRow(model, ch, model.pinned?.channel?.id == ch.id, showTags = true) { tapChannel(model, ch, lineup) }
            }
        }
    }
}

/** Leagues (when the sport has more than one) above the sports, both starting from the right edge. */
@Composable
private fun HomeBottomBar(model: AppModel, sport: Sport?) {
    val selection = model.homeSelection
    val favs = model.settings.favoriteSet
    Column(Modifier.fillMaxWidth().background(Theme.sidebar.copy(alpha = 0.96f)).padding(vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (sport != null && hasChips(model, sport)) TrailingRow {
            // Right to left: All nearest the thumb, then the most popular league (NBA, WNBA, NCAA...), Finished last.
            FinishedChip(model, sport, selection)
            for (league in model.leagues(sport).reversed()) {
                LeagueChip(model, league, sport, selection)
            }
            TouchChip(selection == HomeSelection.OfSport(sport), onClick = {
                model.pickedSport = true; model.homeSelection = HomeSelection.OfSport(sport)
            }) { color -> Label("All", size = 14.sp, weight = FontWeight.SemiBold, color = color) }
        }
        TrailingRow {
            // Right to left: the top sports nearest the thumb. Sports with nothing today are left out (unless picked
            // or a favourite).
            val shown = model.orderedSports().filter { model.games(it).isNotEmpty() || it == sport || it in favs }
            for (s in shown.reversed()) {
                val games = model.games(s)
                val channelOnly = s in model.home.channelSports
                val live = if (channelOnly) 0 else games.count { it.state == GameState.LIVE }
                TouchChip(s == sport, onClick = {
                    model.pickedSport = true
                    if (phoneSport(model.homeSelection) != s) model.homeSelection = HomeSelection.OfSport(s)
                }) { color ->
                    Icon(s.icon, s.title, tint = color, modifier = Modifier.size(20.dp))
                    if (live > 0) Badge("$live", fill = Theme.accent, color = Theme.onAccent)
                    else if (games.isNotEmpty()) Label("${games.size}", size = 13.sp, weight = FontWeight.SemiBold, color = color.copy(alpha = 0.8f))
                }
            }
            val liveCount = model.liveGameCount
            if (liveCount > 0) TouchChip(selection == HomeSelection.LiveNow, onClick = {
                model.pickedSport = true; model.homeSelection = HomeSelection.LiveNow
            }) { color ->
                Icon(Icons.Filled.Sensors, "Live Now", tint = color, modifier = Modifier.size(20.dp))
                Badge("$liveCount", fill = Theme.accent, color = Theme.onAccent)
            }
        }
    }
}

/** A card on a later day (3.64) only says when it starts; today's open their game. */
private fun openCard(model: AppModel, game: Game) {
    if (model.homeDay > 0) model.notice = laterNotice(model, game) else model.openGame(game.id)
}

/** 3.64/3.65 (Sunny): Today, then the next six days ("Thu 10th"…), above the scores. */
@Composable
private fun PhoneDayTabs(model: AppModel) {
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        model.dayTabs().forEachIndexed { i, name ->
            TouchChip(model.homeDay == i, onClick = { model.showDay(i) }) { color ->
                Label(name, size = 14.sp, weight = FontWeight.SemiBold, color = color)
            }
        }
        if (model.homeDay > 0 && model.dayLoading) Label("Loading…", size = 12.sp, color = Theme.muted)
    }
}

/** A game card: status, 4K and stream count on top, then both teams with logos and scores. Two to a row. */
@kotlin.OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun PhoneGameCard(model: AppModel, game: Game, modifier: Modifier, onClick: () -> Unit) {
    val main = model.mainStreams(game.id)
    // Hold (3.40): Watch alongside, while another stream plays (multiview with this game's best stream).
    var menu by remember { mutableStateOf(false) }
    val alongside = model.canWatchAlongside && main.isNotEmpty() && game.state != GameState.FINISHED && model.homeDay == 0
    val later = model.homeDay > 0
    val canAlert = model.canAlert(game)
    Box(modifier) {
    androidx.compose.material3.DropdownMenu(menu, { menu = false }) {
        if (canAlert) androidx.compose.material3.DropdownMenuItem(
            text = { androidx.compose.material3.Text(Tr.tr(if (model.hasAlert(game.id)) "Turn off start alert" else "Alert me when it starts")) },
            onClick = { menu = false; model.toggleAlert(game) })
        if (alongside) androidx.compose.material3.DropdownMenuItem(text = { androidx.compose.material3.Text(Tr.tr(if (Premium.locked(Premium.Feature.MULTIVIEW)) "Watch alongside (Premium)" else "Watch alongside")) },
            onClick = { menu = false; model.watchAlongside(game.id) })
    }
    // 3.165 (Sunny): a live game has an orange outline (3.166: not on Live Now, where they all are).
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Theme.card)
        .outline(game.state == GameState.LIVE && model.homeSelection != HomeSelection.LiveNow, shape = RoundedCornerShape(14.dp))
        .combinedClickable(onClick = onClick, onLongClick = if (alongside || canAlert) ({ menu = true }) else null)
        .alpha(if (game.state == GameState.UPCOMING) 0.6f else 1f)
        .padding(10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
            Label(cardHeader(game), size = 11.sp, weight = FontWeight.Bold,
                color = if (game.state == GameState.LIVE) Theme.accent else Theme.soft, modifier = Modifier.weight(1f))
            if (main.any { it.is4K }) Badge("4K", fill = if (game.state == GameState.FINISHED) Theme.raised else Theme.accent,
                color = if (game.state == GameState.FINISHED) Theme.muted else Theme.onAccent)
            if (canAlert && model.hasAlert(game.id)) Icon(Icons.Filled.NotificationsActive, "Alert on", tint = Theme.accent, modifier = Modifier.size(12.dp))
            // 3.110: game feeds are Premium; locked = a small lock (tapping opens the Premium panel).
            if (!later && Premium.locked(Premium.Feature.GAME_FEEDS)) Icon(Icons.Filled.Lock, "Premium", tint = Theme.muted, modifier = Modifier.size(12.dp))
            // A later day (3.64): no streams yet, so no count.
            if (later) Unit
            else if (main.isEmpty()) Label("No feeds", size = 11.sp, color = Theme.losing)   // 3.133 (Sunny): red
            else {
                Label("${main.size}", size = 11.sp, color = Theme.muted)
                Icon(Icons.Filled.LiveTv, null, tint = Theme.muted, modifier = Modifier.size(11.dp))
            }
        }
        if (game.isEvent && !game.hasSides) {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Label(game.eventTitle, size = 14.sp, weight = FontWeight.SemiBold, maxLines = 2, color = finishedText(game))
                if (game.eventDetail.isNotEmpty()) Label(game.eventDetail, size = 13.sp, color = Theme.soft, maxLines = 2)
            }
        } else for (team in listOf(game.away, game.home)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Logo(team.logo, 22.dp, team.abbr, grey = greyed(game, team))   // 3.124: finished greyscale except the winner
                val name = team.shortName.ifEmpty { team.name }
                Column(Modifier.weight(1f)) {
                    Label(if (team.abbr.isNotEmpty() && name.length > 11) team.abbr else name, size = 14.sp, weight = FontWeight.SemiBold, maxLines = 2,
                        color = nameColor(game, team), translate = false)
                    if (game.state != GameState.UPCOMING && team.hasLongScore)
                        Label(team.score, size = 13.sp, weight = FontWeight.Bold, color = scoreColor(game, team))
                }
                if (game.state != GameState.UPCOMING && !team.hasLongScore)
                    Label(team.score, size = 17.sp, weight = FontWeight.Bold, color = scoreColor(game, team))
            }
        }
    }
    }
}

// MARK: Game screen

/**
 * A game: the score (until one of its streams plays at the top), then every stream in foldable sections (4K, PPV,
 * the league's channels, by country), foreign streams and local stations folded at the bottom. Opening it plays its
 * first stream that isn't 4K; tap a stream to play it at the top, tap it again (or turn the phone sideways) for full
 * screen.
 */
@Composable
fun PhoneGame(model: AppModel, gameId: String) {
    val game = model.game(gameId)
    if (game == null) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Label("This game is no longer on today's schedule.", size = 15.sp, color = Theme.muted, maxLines = 2)
            PillButton("Back to the games") { model.closeGame() }
        }
        return
    }
    val s = model.settings
    var search by remember(gameId) { mutableStateOf("") }
    var showLocal by remember(gameId) { mutableStateOf(false) }
    var folded by remember(gameId) { mutableStateOf(setOf<String>()) }
    val all = model.streams(gameId).let { list -> if (s.hideSD) list.filter { it.quality != "SD" } else list }
    val listing = remember(all, game.league, search) { StreamSections.build(all, game.league, search) }
    val sections = listing.sections
    val lineup = (sections.flatMap { it.streams } + (if (s.showForeign) listing.foreign.flatMap { it.streams } else emptyList()) +
        (if (showLocal) listing.extras else emptyList())).map { it.channel }
    val pinnedHere = model.pinnedIsFrom(gameId)
    val previewId = if (pinnedHere) model.pinned?.channel?.id else null

    // 3.103: opening a game plays nothing; a tap goes full screen.
    // Turning the phone sideways while one of this game's streams plays goes full screen.
    val landscape = isLandscape()
    val tablet = isTablet()
    // 3.116: Stats for nerds (Settings, on by default): each row ends in RES / MBPS / FPS / HDR / AUDIO columns
    // (narrower on phones).
    val nerds = s.statsForNerds
    // 3.124 (Sunny): on phones each feed is a card (channel, what's on with a progress bar, its stats as chips);
    // the sideways timeline was squeezed into slivers there. Tablets keep the timeline.
    val cards = !tablet
    val endWidth = if (nerds) FeedColumns.spec(!tablet).width else PHONE_FEED_CHIPS
    LaunchedEffect(landscape) {
        val p = model.pinned
        // (Not on tablets: sideways is how they're usually held.)
        if (landscape && !tablet && p != null && !Cast.connected && model.pinnedIsFrom(gameId) && model.nowPlaying == null) {
            PhoneUi.fullByRotation = true
            model.play(p.channel, p.gameTitle, p.lineup, from = "game")
        }
    }
    fun tap(m: StreamMatch) {
        model.pick(m.channel, game.title, lineup, from = "game")
    }
    // 3.97 (Sunny): the streams as a mini Live TV guide, from the half hour before tip-off; drag sideways to move it.
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(model.pageCovered) {
        if (model.pageCovered) return@LaunchedEffect
        now = System.currentTimeMillis()
        while (true) { delay(60_000 - System.currentTimeMillis() % 60_000 + 50); now = System.currentTimeMillis() }
    }
    var shift by remember(gameId) { mutableIntStateOf(0) }
    val baseStart = Guide.gameWindowStart(game, now)
    val guideStart = baseStart + shift * Guide.STEP
    val isGame = rememberGameMarks(model, game, all, baseStart)
    var timelineWidth by remember { mutableStateOf(200.dp) }

    fun LazyListScope.section(sec: StreamSections.Section, header: Boolean = true) {
        val open = !header || sec.name !in folded
        if (header) item(key = "h:${sec.name}") {
            Row(Modifier.fillMaxWidth().clickable { folded = if (sec.name in folded) folded - sec.name else folded + sec.name }
                .padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Icon(Icons.Filled.ChevronRight, null, tint = Theme.muted, modifier = Modifier.size(14.dp).rotate(if (open) 90f else 0f))
                Label(sec.name.uppercase(), size = 12.sp, weight = FontWeight.Bold, color = Theme.muted)
                Label("${sec.streams.size}", size = 12.sp, color = Theme.muted)
            }
        }
        if (open && cards) items(sec.streams, key = { "${sec.name}:${it.channel.id}" }, contentType = { "card" }) { m ->
            PhoneFeedCard(model, m, m.channel.id == previewId, now, isGame) { tap(m) }
        }
        else if (open) items(sec.streams, key = { "${sec.name}:${it.channel.id}" }, contentType = { "stream" }) { m ->
            GuideRow(model, m.channel, m.channel.id == previewId, guideStart, now, timelineWidth,
                Modifier.padding(horizontal = 16.dp, vertical = 2.dp), tags = model.measuredQuality[m.channel.id] ?: m.quality,
                isGame = isGame, channelWidth = PHONE_FEED_CHANNEL, chipsWidth = endWidth,
                columns = nerds, compactColumns = !tablet, onFocus = {},
                onLongClick = if (model.canCatchUp(m.channel)) ({ model.openCatchup(m.channel) }) else null) { tap(m) }
        }
    }

    val density = androidx.compose.ui.platform.LocalDensity.current
    androidx.compose.foundation.layout.BoxWithConstraints(Modifier.fillMaxSize()) {
    val fits = (maxWidth - 32.dp - PHONE_FEED_CHANNEL - endWidth - 16.dp).coerceAtLeast(1.dp)
    if (timelineWidth != fits) timelineWidth = fits
    val stepPx = with(density) { (timelineWidth * (Guide.STEP.toFloat() / Guide.SPAN)).toPx() }
    LazyColumn(Modifier.fillMaxSize().pointerInput(gameId, stepPx) {
        var dragged = 0f
        detectHorizontalDragGestures(onDragStart = { dragged = 0f }) { change, dx ->
            change.consume()
            dragged += dx
            // Dragging left moves the guide on, half an hour per step; right moves it back (not before its start).
            while (dragged <= -stepPx) { dragged += stepPx; if (shift < 12) shift++ }
            while (dragged >= stepPx) { dragged -= stepPx; if (shift > 0) shift-- }
        }
    }, contentPadding = PaddingValues(top = 8.dp, bottom = 30.dp)) {
        if (!pinnedHere) item(key = "score") { ScoreCard(model, game) }
        if (all.count { !it.hidden } > 10 || search.isNotEmpty()) item(key = "filter") {
            TouchField("Filter", search, { search = it }, height = 40.dp, leading = Icons.Filled.Search,
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp))
        }
        if (sections.isNotEmpty() && !cards) item(key = "times") {
            Box(Modifier.padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 2.dp)) {
                GuideHeader(game.start?.let { "Tip-off ${clockTime(it)}" } ?: "", guideStart, now, scrubbed = shift > 0, tipOff = game.start,
                    trailing = endWidth, leading = 4.dp, channelWidth = PHONE_FEED_CHANNEL, columns = nerds,
                    compactColumns = !tablet)
            }
        }
        if (sections.isEmpty()) item(key = "none") {
            Label(when {
                model.channels.isEmpty() -> "Channels are still loading…"
                search.isEmpty() -> "No streams found for this game yet."
                else -> "No streams match \"$search\"."
            }, size = 15.sp, color = Theme.muted, maxLines = 2, modifier = Modifier.padding(16.dp))
        }
        for (sec in sections) section(sec)
        if (listing.foreign.isNotEmpty()) {
            item(key = "foreign") { GroupHeader("Foreign streams", listing.foreignCount, s.showForeign) { s.showForeign = !s.showForeign } }
            if (s.showForeign) for (sec in listing.foreign) section(sec)
        }
        if (listing.extras.isNotEmpty()) {
            item(key = "local") { GroupHeader("Local stations and likely channels", listing.extras.size, showLocal) { showLocal = !showLocal } }
            if (showLocal) section(StreamSections.Section("Local and likely", listing.extras), header = false)
        }
    }
    }
}

@Composable
private fun GroupHeader(title: String, count: Int, open: Boolean, onClick: () -> Unit) {
    Row(Modifier.padding(horizontal = 16.dp, vertical = 6.dp).fillMaxWidth().height(44.dp).clip(RoundedCornerShape(10.dp))
        .background(Theme.card).clickable(onClick = onClick).padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(Icons.Filled.ChevronRight, null, tint = Theme.muted, modifier = Modifier.size(16.dp).rotate(if (open) 90f else 0f))
        Label(title, size = 14.sp, weight = FontWeight.SemiBold, modifier = Modifier.weight(1f, fill = false))
        Label("$count", size = 12.sp, color = Theme.muted)
    }
}

@Composable
private fun ScoreCard(model: AppModel, game: Game) {
    Column(Modifier.padding(horizontal = 16.dp, vertical = 6.dp).fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Theme.card)
        .padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            LeagueLogo(model, game.league, 20.dp)
            Label(cardHeader(game), size = 12.sp, weight = FontWeight.Bold, color = if (game.state == GameState.LIVE) Theme.accent else Theme.soft)
        }
        if (game.isEvent && !game.hasSides) {
            Label(game.eventTitle, size = 22.sp, weight = FontWeight.Bold, maxLines = 3)
            if (game.eventDetail.isNotEmpty()) Label(game.eventDetail, size = 14.sp, color = Theme.soft, maxLines = 3)
        } else for (team in listOf(game.away, game.home)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Logo(team.logo, 40.dp, team.abbr)
                Column(Modifier.weight(1f)) {
                    Label(team.name, size = 17.sp, weight = FontWeight.SemiBold, maxLines = 2, translate = false)
                    if (game.state != GameState.UPCOMING && team.hasLongScore)
                        Label(team.score, size = 18.sp, weight = FontWeight.Bold, color = scoreColor(game, team))
                    if (team.record.isNotEmpty()) Label(team.record, size = 12.sp, color = Theme.muted)
                }
                if (game.state != GameState.UPCOMING && !team.hasLongScore)
                    Label(team.score, size = 30.sp, weight = FontWeight.Bold, color = scoreColor(game, team))
            }
        }
        val info = listOfNotNull(
            if (game.state == GameState.UPCOMING && !game.isChannel) "Starts ${startText(game)}" else null,
            game.venue.ifEmpty { null },
            if (game.broadcasters.isEmpty()) null else "On " + game.broadcasters.joinToString(", "))
        if (info.isNotEmpty()) Label(info.joinToString(" · "), size = 12.sp, color = Theme.muted, maxLines = 3)
        if (model.canAlert(game)) Label(if (model.hasAlert(game.id)) "Turn off start alert" else "Alert me when it starts",
            size = 14.sp, weight = FontWeight.Bold, color = Theme.onAccent,
            modifier = Modifier.clip(RoundedCornerShape(14.dp)).background(Theme.accent)
                .clickable { model.toggleAlert(game) }.padding(horizontal = 16.dp, vertical = 9.dp))
    }
}

/** One stream: its logo, name and category, and the quality, frame rate and sound it plays with. */
@Composable
private fun StreamRow(model: AppModel, m: StreamMatch, previewing: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val quality = model.measuredQuality[m.channel.id] ?: m.quality
    val fps = model.measuredFrameRate[m.channel.id]
    val sound = model.measuredAudio[m.channel.id]
    val hdr = model.measuredHdr[m.channel.id]
    val shape = RoundedCornerShape(12.dp)
    Row(modifier.fillMaxWidth().clip(shape).background(Theme.card)
        .border(2.dp, if (previewing) Theme.accent else Color.Transparent, shape).clickable(onClick = onClick).padding(12.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        ChannelIcon(m.channel.icon, 34.dp)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Label(m.channel.name, size = 14.sp, weight = FontWeight.SemiBold, color = if (previewing) Theme.accent else Theme.text, maxLines = 2, translate = false)
            val now = model.currentProgramme(m.channel)
            if (now != null && now.title.isNotEmpty()) Label(now.title, size = 12.sp, color = Theme.soft, maxLines = 2, translate = false)
            if (m.channel.categoryName.isNotEmpty()) Row(verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Icon(Icons.Filled.Folder, null, tint = Theme.muted, modifier = Modifier.size(11.dp))
                Label(m.channel.categoryName, size = 11.sp, color = Theme.muted)
            }
        }
        Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            if (quality.isNotEmpty()) Badge(quality, fill = if (quality == "4K") Theme.accent else Theme.raised,
                color = if (quality == "4K") Theme.onAccent else Theme.soft)
            if (fps != null && fps > 0) Badge(Playback.fpsLabel(fps))
            if (!sound.isNullOrEmpty()) Badge(sound)
            if (!hdr.isNullOrEmpty()) Badge(hdr)
            ReliabilityDot(m.channel.id)   // last, after the tags (2.35)
        }
    }
}


/** Finished games in grey, except the winner's gold score (2.82, Sunny). */
private fun finishedText(game: Game) = if (game.state == GameState.FINISHED) Theme.muted else Theme.text

/** 3.107: on a phone's game screen the channel is narrower and the tags (2 x 2) sit at the row's end. */
private val PHONE_FEED_CHANNEL = 118.dp

/**
 * 3.124 (Sunny): one of a game's feeds on a phone: the channel and its tags, what's on now with a progress bar (or
 * "not this game"), and what's known about the stream as small chips. Tap plays it, like the guide rows.
 */
@Composable
private fun PhoneFeedCard(model: AppModel, m: StreamMatch, playing: Boolean, now: Long, isGame: ((Programme) -> Boolean)?,
                          onTap: () -> Unit) {
    val id = m.channel.id
    val (name, nameTags) = ChannelName.split(m.channel.name)
    val p = model.guide[m.channel.epgId]?.firstOrNull { it.start <= now && it.end > now }
    val other = p != null && isGame?.invoke(p) == false
    val past = StreamStats.measured[id]
    val res = model.measuredQuality[id] ?: past?.resolution?.takeIf { it.isNotEmpty() }
    val fps = model.measuredFrameRate[id]?.takeIf { it > 0f } ?: past?.fps?.takeIf { it > 0f }
    val hdr = model.measuredHdr[id]?.takeIf { it.isNotEmpty() } ?: past?.hdr?.takeIf { it.isNotEmpty() }
    val audio = model.measuredAudio[id]?.takeIf { it.isNotEmpty() && it != Playback.NO_SOUND } ?: past?.audio?.takeIf { it.isNotEmpty() }
    val live = playing && !model.multiview && Playback.resolution.isNotEmpty()
    val mbps = if (live) LiveStats.feedMbps.takeIf { it >= 0 } ?: LiveStats.nowMbps.takeIf { it >= 0 } else past?.mbps
    val shape = RoundedCornerShape(14.dp)
    Column(Modifier.padding(horizontal = 16.dp, vertical = 4.dp).fillMaxWidth().clip(shape).background(Theme.card)
        .then(if (playing) Modifier.border(2.dp, Theme.accent, shape) else Modifier.border(1.dp, Theme.border, shape))
        .clickable(onClick = onTap).padding(horizontal = 14.dp, vertical = 11.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
            Label(name, size = 15.sp, weight = FontWeight.SemiBold, color = if (playing) Theme.accent else Theme.text,
                modifier = Modifier.weight(1f))
            nameTags.forEach { Badge(it) }
        }
        if (p != null) {
            Label(if (other) "${p.title} · not this game" else "${p.title} · ${clockTime(p.start)}–${clockTime(p.end)}",
                size = 13.sp, color = if (other) Theme.muted else Theme.soft, maxLines = 1)
            if (!other) {
                val frac = ((now - p.start).toFloat() / (p.end - p.start).coerceAtLeast(1L)).coerceIn(0f, 1f)
                Box(Modifier.fillMaxWidth().height(4.dp).clip(androidx.compose.foundation.shape.CircleShape).background(Theme.raised)) {
                    Box(Modifier.fillMaxWidth(frac).fillMaxHeight()
                        .background(androidx.compose.ui.graphics.Brush.horizontalGradient(listOf(Theme.accent, Theme.accentPink))))
                }
            }
        } else Label("No guide information", size = 13.sp, color = Theme.muted)
        val chips = buildList {
            (res ?: m.quality.takeIf { it.isNotEmpty() })?.let { add(it) }
            mbps?.let { add("%.1f Mbps".format(java.util.Locale.US, it)) }
            fps?.let { add(Playback.fpsLabel(it)) }
            hdr?.let { add(it) }
            audio?.let { add(it) }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
            chips.forEach { c -> Badge(c, fill = if (c == "4K") Theme.accent.copy(alpha = 0.22f) else Theme.raised,
                color = if (c == "4K") androidx.compose.ui.graphics.Color(0xFFFFC59E) else Theme.soft) }
            if (res == null) Label("Not played yet", size = 11.sp, color = Theme.muted)
        }
    }
}
private val PHONE_FEED_CHIPS = 80.dp

/** NFL RedZone (2.42): a slim bar across the row, at the top of the NFL league's cards (3.150). */
@Composable
private fun RedZoneRow(model: AppModel, redZone: Game) {
    // A slim bar across the row (2.42), above the cards.
        val n = model.mainStreams(redZone.id).size
        Row(Modifier.padding(horizontal = 16.dp, vertical = 5.dp).fillMaxWidth().clip(RoundedCornerShape(12.dp))
            .background(Theme.card).outline(model.homeSelection != HomeSelection.LiveNow, shape = RoundedCornerShape(12.dp))   // live (3.165)
            .clickable { model.openGame(redZone.id) }.padding(horizontal = 12.dp, vertical = 11.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Label("LIVE", size = 11.sp, weight = FontWeight.Bold, color = Theme.accent)
            Label(redZone.title, size = 15.sp, weight = FontWeight.Bold, modifier = Modifier.weight(1f))
            Label(if (n == 1) "1 channel" else "$n channels", size = 12.sp, color = Theme.muted)
            Icon(Icons.Filled.ChevronRight, null, tint = Theme.muted, modifier = Modifier.size(16.dp))
        }
}
