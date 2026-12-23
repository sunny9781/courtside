package ca.sunny9781.courtside

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Icon
import kotlinx.coroutines.launch
import java.text.DateFormat
import java.util.Date

private enum class Section(val title: String, val icon: ImageVector) {
    // 3.163 (Sunny): Premium, Sports, Account, Playback, Hidden, Tips, About; what only Courtside has comes last.
    /** 3.156 (Sunny): Premium and About on their own (they were panels at the bottom of Account). TipoffTV only. */
    PREMIUM("Premium", Icons.Filled.WorkspacePremium),
    /** 3.161 (Sunny): everything about sports: scores, sports and leagues to show, Clutch Alert (it had this tab to itself). */
    SPORTS("Sports", Icons.Filled.EmojiEvents),
    /** Saved accounts and Channels & Guide refresh. */
    ACCOUNT("Account", Icons.Filled.AccountCircle),
    /** How streams play: background player, multiview, frame rate, format, buffer. */
    PLAYBACK("Playback", Icons.Filled.PlayCircle),
    /** Hidden categories, groups and channels (hold the select button on one to hide it). */
    HIDDEN("Hide & Lock", Icons.Filled.VisibilityOff),
    /** Shortcuts that aren't obvious (hold Back, scrubbing the EPG…). */
    TIPS("Tips", Icons.Filled.Lightbulb),
    ABOUT("About", Icons.Filled.Info),
    /** 3.99: tests ESPN and the official score feeds with the VPN off and on. */
    SCORES("Score sources", Icons.Filled.NetworkCheck),
    CHANGELOG("Changelog", Icons.Filled.AutoAwesome);

    val shown: Boolean get() = when (this) {
        CHANGELOG, SCORES -> !BuildConfig.PLAY
        PREMIUM -> Premium.enforcing
        ABOUT -> BuildConfig.PLAY
        else -> true
    }
}

/** Settings, like the Apple TV app: sections down the left (moving onto one shows it), the section on the right. */
@Composable
fun SettingsScreen(model: AppModel) {
    // Kept in the model: coming back from another tab lands on the section you were in.
    val section = Section.entries.firstOrNull { it.name == model.settingsSection && it.shown } ?: Section.entries.first { it.shown }
    val side = remember { FocusTargets() }
    val settle = rememberSettle()
    // Back from a setting: its section on the left.
    LaunchedEffect(Unit) {
        model.focusMoves.collect { m -> if (m == "side") side.focus(Section.entries.firstOrNull { it.name == model.settingsSection && it.shown } ?: Section.entries.first { it.shown }) }
    }
    Row(Modifier.fillMaxSize().padding(end = 40.dp).enterAt { side[section] },   // 3.124: clear of the TV's right edge
        horizontalArrangement = Arrangement.spacedBy(24.dp)) {
        Column(Modifier.width(Theme.playerWidth).padding(bottom = topInset(model)).padding(vertical = 8.dp)
            .leftPanel(model).onFocusChanged { model.sideFocused = it.hasFocus }
            .flushOn(settle, androidx.compose.ui.focus.FocusDirection.Right).enterAt { side[section] },
            verticalArrangement = Arrangement.spacedBy(3.dp)) {
            for (item in Section.entries.filter { it.shown }) {
                TvButton(onClick = { settle.now { model.settingsSection = item.name } }, selected = section == item,
                    onFocus = { if (model.settingsSection != item.name) settle.later { model.settingsSection = item.name } else settle.cancel() },
                    modifier = Modifier.fillMaxWidth().tracked(side, item)) { focused ->
                    val color = if (focused) Theme.bg else Theme.text
                    Row(Modifier.padding(horizontal = 10.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Icon(item.icon, null, tint = color, modifier = Modifier.size(17.dp))
                        Label(item.title, size = 14.sp, weight = FontWeight.SemiBold, color = color)
                    }
                }
            }
        }
        // Runs to the bottom of the screen, stopping cleanly above the now-playing bar.
        val pane = Modifier.weight(1f).widthIn(max = 560.dp).fillMaxHeight()
        val scroll = rememberScrollState()
        val scope = rememberCoroutineScope()
        LaunchedEffect(section) { scroll.scrollTo(0) }
        BehindPlayerBar(model) {
        if (section == Section.CHANGELOG) {
            // 3.66: lazy list so 268+ releases don't freeze slow TV boxes on open.
            Changelog(model, pane)
        } else CompositionLocalProvider(LocalScrollToTop provides { scope.launch { scroll.animateScrollTo(0) } }) {
            Column(pane.verticalScroll(scroll)
                .padding(top = 8.dp, bottom = 8.dp + barInset(model)), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                when (section) {
                    Section.PLAYBACK -> PlaybackSection(model)
                    Section.SPORTS -> SportsSection(model)
                    Section.HIDDEN -> Hidden(model)
                    Section.TIPS -> TipsSection()
                    Section.SCORES -> ScoreSourcesSection()
                    Section.ACCOUNT -> Account(model)
                    Section.PREMIUM -> PremiumSection()
                    Section.ABOUT -> AboutSection()
                    Section.CHANGELOG -> Unit
                }
            }
        }
        }
    }
}

@Composable
private fun Account(model: AppModel) {
    // The connection count is fetched fresh each time you open Account.
    LaunchedEffect(Unit) { model.refreshAccount() }
    val a = model.account
    val creds = model.credentials
    // 3.6: each saved account in its own panel. The one that's on comes first with its details, Edit and Sign out;
    // the others (only one is on at a time, 2.91) with Switch and Remove.
    if (creds != null) AccountPanel(creds, on = true, isTop = true) {
        if (creds.isStalker) {
            // Stalker portal (3.21): the MAC is the password, so only its first and last parts show.
            Info("MAC address", Stalker.maskedMac(creds.username))
            Info("Status", a?.status ?: "–")
            Info("Expires", a?.expires?.let { DateFormat.getDateInstance(DateFormat.LONG).format(Date(it * 1000)) } ?: "Not given")
            model.guideStatus?.let { Label(it, size = 12.sp, color = Theme.losing, maxLines = 3, modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp)) }
            Label("Stalker portals don't report connections. Most allow one stream at a time.", size = 12.sp, color = Theme.muted, maxLines = 2,
                modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp))
        } else if (creds.isM3U) {
            // M3U playlists (2.96): the host only, never the whole address (it usually holds the login).
            Info("Guide address", if (creds.guide != null) "Set" else if (M3U.rememberedGuide(creds) != null) "From the playlist" else "None")
            Info("Status", a?.status ?: "–")
            model.guideStatus?.let { Label(it, size = 12.sp, color = Theme.losing, maxLines = 3, modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp)) }
            Label("M3U playlists don't report connections or an expiry date.", size = 12.sp, color = Theme.muted, maxLines = 2,
                modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp))
        } else {
            Info("Status", a?.status ?: "–")
            Info("Expires", a?.expires?.let { DateFormat.getDateInstance(DateFormat.LONG).format(Date(it * 1000)) } ?: "No expiry date")
            Info("Connections", a?.maxConnections?.let { "${a.activeConnections ?: 0} of $it in use" } ?: "–")
        }
        Action("Edit account", if (creds.isStalker) "Change the portal address or MAC address." else if (creds.isM3U) "Change the playlist or guide address." else "Change the server, username or password.") { model.editingAccount = true }
        var confirm by remember { mutableStateOf(false) }
        Action(if (confirm) "Click again to sign out" else "Sign out",
            if (confirm) "Press Back or move away to cancel."
            else if (model.accounts.size > 1) "Removes this account; your next saved account switches on." else null,
            destructive = true, modifier = Modifier.onFocusChanged { if (!it.isFocused) confirm = false }) {
            if (confirm) model.signOut() else confirm = true
        }
    }
    model.accounts.filter { !it.sameAccount(creds) }.forEach { acct ->
        AccountPanel(acct, on = false) {
            Action("Switch to this account", "Turns this account on and the one above off. Channels and the guide load again.", lock = Premium.Feature.ACCOUNTS) {
                model.switchAccount(acct)
            }
            var removing by remember(acct) { mutableStateOf(false) }
            Action(if (removing) "Click again to remove" else "Remove", if (removing) "Move away to cancel." else null,
                destructive = true, modifier = Modifier.onFocusChanged { if (!it.isFocused) removing = false }) {
                if (removing) model.removeAccount(acct) else removing = true
            }
        }
    }
    Action("Add account", "Save another Xtream Codes login, M3U playlist or Stalker portal. Only one account is on at a time.", lock = Premium.Feature.ACCOUNTS) { model.addingAccount = true }
    SettingsPanel("Channels & Guide") {
        Action("Refresh now", (model.updatedAt?.let { "Last downloaded ${DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).format(Date(it))}. " } ?: "") +
            "Channels update automatically every 6 hours, and the TV guide updates as needed. Scores update every minute.",
            value = if (model.refreshWaiting) "After this stream" else if (model.loading || model.guideLoading) "Refreshing…" else null) { model.refresh(force = true) }
    }
}

/** 3.110: Premium status, plans, restore and manage (TipoffTV, only while the locks are on). 3.156: its own tab. */
@Composable
private fun PremiumSection() {
    SettingsPanel("Premium", isTop = true) {
        Action("${BuildConfig.APP_NAME} Premium", if (Premium.owned) "On. Manage or cancel it in the Play Store on your phone or computer." else
            "Game feeds, multiview, several logins, folders, Clutch Alert and more.", value = if (Premium.active) "On" else "See plans") { Premium.open() }
    }
    // Every Premium feature with a picture of it (3.162, Sunny), without locks (3.164): plans are at the top, and pressing one opens them.
    SettingsPanel("What Premium adds") {
        Premium.Feature.values().forEachIndexed { i, f ->
            Action(f.title, if (Premium.active) f.about else f.why, picture = {
                PremiumPicture(f, Modifier.width(250.dp).clip(RoundedCornerShape(10.dp)).border(1.dp, Theme.border, RoundedCornerShape(10.dp)), after = i + 1)
            }) { if (Premium.locked(f)) Premium.open(f) }
        }
    }
}

@Composable
private fun AboutSection() {
    SettingsPanel("About", isTop = true) {
        Info("Version", "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})")
        Info("Privacy policy", PlayInfo.PRIVACY)
        Info("Support", PlayInfo.SUPPORT)
        Label("TipoffTV is a media player only. It doesn't provide, host or sell any channels or content: it plays the source you sign in with, from a provider you already have.", size = 11.sp, color = Theme.muted, maxLines = 4,
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp))
    }
}

/** 3.72: scrolls the Settings pane all the way to the top when the top panel's first item is focused. */
private val LocalScrollToTop = compositionLocalOf<(() -> Unit)?> { null }
private class PanelHeaderBringer(val bring: () -> Unit) {
    var firstKey: Any? = null
}
private val LocalPanelHeader = compositionLocalOf<PanelHeaderBringer?> { null }

/** One saved account's panel (3.6): its name, type and server, On/Off, then whatever goes with it. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun AccountPanel(acct: Credentials, on: Boolean, isTop: Boolean = false, content: @Composable ColumnScope.() -> Unit) {
    val shape = RoundedCornerShape(12.dp)
    val bringer = remember { BringIntoViewRequester() }
    val scrollToTop = LocalScrollToTop.current
    val scope = rememberCoroutineScope()
    val header = remember(isTop, scrollToTop) {
        PanelHeaderBringer { if (isTop) scrollToTop?.invoke() else scope.launch { bringer.bringIntoView() } }
    }
    val fill = if (Theme.backdropActive) androidx.compose.ui.graphics.Color.Transparent else Theme.card
    val stroke = if (on) Theme.accent.copy(alpha = 0.7f) else if (Theme.backdropActive) androidx.compose.ui.graphics.Color.White.copy(alpha = 0.24f) else Theme.border
    Column(Modifier.fillMaxWidth().padding(bottom = 6.dp).clip(shape).background(fill)
        .border(1.dp, stroke, shape).padding(6.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Row(Modifier.fillMaxWidth().bringIntoViewRequester(bringer).padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Label(acct.title, size = 16.sp, weight = FontWeight.Bold, color = Theme.text)
                Label("${acct.kindName} · ${acct.host}", size = 11.sp, color = Theme.muted)
            }
            TvSwitch(on, focused = false)   // 3.124
        }
        CompositionLocalProvider(LocalPanelHeader provides header) { content() }
    }
}

/** A list in Settings longer than this folds (3.164). */
internal const val FOLD_OVER = 5

/** "12 hidden" beside a folded list's heading, or null for a list short enough to stay open. Decided when the page opens. */
@Composable
internal fun foldLabel(count: Int, word: String): String? = "$count $word".takeIf { remember { count > FOLD_OVER } }

/**
 * 3.71/3.72: groups related settings into a clean card panel; keeps its header visible when scrolling back up.
 * [folded]: a short count shown beside the heading; the panel then starts folded.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun SettingsPanel(title: String, isTop: Boolean = false, folded: String? = null, content: @Composable ColumnScope.() -> Unit) {
    var open by remember(folded == null) { mutableStateOf(folded == null) }
    val shape = RoundedCornerShape(12.dp)
    val bringer = remember { BringIntoViewRequester() }
    val scrollToTop = LocalScrollToTop.current
    val scope = rememberCoroutineScope()
    val header = remember(title, isTop, scrollToTop) {
        PanelHeaderBringer { if (isTop) scrollToTop?.invoke() else scope.launch { bringer.bringIntoView() } }
    }
    // 3.73: outline-only in transparent browse mode (normal filled panel when mini player is on); bold centered header.
    val fill = if (Theme.backdropActive) androidx.compose.ui.graphics.Color.Transparent else Theme.card
    val stroke = if (Theme.backdropActive) androidx.compose.ui.graphics.Color.White.copy(alpha = 0.24f) else Theme.border
    Column(Modifier.fillMaxWidth().padding(bottom = 8.dp).clip(shape).background(fill)
        .border(1.dp, stroke, shape).padding(6.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp)) {
        // 3.164 (Sunny): a long list starts folded; its heading is a button with a short count that opens and closes it.
        if (folded != null) Box(Modifier.bringIntoViewRequester(bringer)) {
            CompositionLocalProvider(LocalPanelHeader provides header) { Action(title, null, value = folded, open = open) { open = !open } }
        }
        // 3.124 (Sunny): the heading lines up with its rows (it was centred), in the caption style.
        else Box(Modifier.fillMaxWidth().bringIntoViewRequester(bringer).padding(start = 10.dp, top = 6.dp, bottom = 2.dp),
            contentAlignment = Alignment.CenterStart) {
            Label(title, size = 12.sp, weight = FontWeight.Bold, color = Theme.muted)
        }
        if (open) CompositionLocalProvider(LocalPanelHeader provides header) { content() }
    }
}

@Composable
private fun PlaybackSection(model: AppModel) {
    val s = model.settings
    SettingsPanel("Viewing", isTop = true) {
        Toggle("Background player", "On: Transparent player. Off: Corner mini player. Hold Back in full screen to switch to the other mode.",
            s.backdropBrowse, lock = Premium.Feature.TRANSPARENT) { s.backdropBrowse = it; if (model.pinned != null) model.backdropSession = s.backdropBrowse }
    }
    // 3.159: pause and rewind, with what it does to this device's storage.
    SettingsPanel("Pause and rewind live TV") {
        Action("Pause live TV", TimeShiftWords.explain(TimeShift.choice) + (if (TimeShift.choice == TimeShift.OFF) "" else " " + TimeShift.roomLabel()) +
            " Changes start with the next channel you open.", value = TimeShiftWords.name(TimeShift.choice), lock = Premium.Feature.PAUSE) { TimeShift.choose(TimeShiftWords.next(TimeShift.choice)) }
    }
    SettingsPanel("Multiview") {
        Toggle("Multiview", "Hold select on a stream or a score card and choose Watch alongside to watch two at once, then Add stream for up to four. Each needs a free connection.",
            s.multiview, lock = Premium.Feature.MULTIVIEW) { s.multiview = it }
        if (s.multiview) Action("Select in multiview", "What pressing select on a tile does. Either way, only one tile plays sound.",
            value = if (s.multiviewMakeBig) "Make big" else "Move sound only") { s.multiviewMakeBig = !s.multiviewMakeBig }
    }
    SettingsPanel("Video & Diagnostics") {
        Toggle("Match frame rate", "Switches your TV to each stream's frame rate (50 or 60 fps) in full screen, for smoother motion.",
            s.matchFrameRate) { s.matchFrameRate = it }
        // 3.162 (Sunny): moved here from Hidden.
        Toggle("Hide SD streams", "Most providers have HD versions of the same channels.", s.hideSD, lock = Premium.Feature.SD) { s.hideSD = it }
        Action("Stream format", "Which version of each stream to open first. If it shows no picture within 8 seconds, the other one is tried.",
            value = if (s.preferHls) "HLS first" else "TS first") { s.preferHls = !s.preferHls }
        // 3.164 (Sunny): one switch for the full-screen panel and the game screen's columns.
        Toggle("Stats for nerds", "Shows how well a stream plays: speed, buffer, stalls and dropped frames in full screen (with the centre button), and columns beside each feed on a game screen (resolution, Mbps, fps, HDR and sound).",
            s.statsForNerds, lock = Premium.Feature.STATS) { s.statsForNerds = it }
        Action("Buffer", "More buffer means fewer stalls but a longer delay behind live. Takes effect the next time the app opens.",
            value = "${s.bufferMs / 1000} s") {
            val list = listOf(1000, 2000, 3000, 5000)
            s.bufferMs = list[(list.indexOf(s.bufferMs) + 1) % list.size]
        }
        if (!BuildConfig.PLAY) ConnectionLog()   // 3.157 (Sunny): only in Courtside
        LastCrash()
    }
}

/** 3.161 (Sunny): everything about sports in one place: scores, which sports and leagues show, and Clutch Alert. */
@Composable
private fun SportsSection(model: AppModel) {
    val s = model.settings
    // 3.165 (Sunny).
    SettingsPanel("Games", isTop = true) {
        Toggle("Future days", "On: Today and the next six days sit above the games. Off: only today, with one less row to move past.", s.futureDays) { model.setFutureDays(it) }
    }
    SettingsPanel("Scores") {
        // 3.118 (Sunny); 3.156: "Hide scores" turned round. Free for everyone (3.164).
        Toggle("Live scores", "On: every game shows its score, updated each minute. Off: no scores anywhere, for watching later without spoilers. They aren't kept or saved: the app drops them as soon as the game list arrives. Clutch Alert still tells you a game is close, without the score.",
            !s.hideScores) { model.setHideScores(!it) }
        // 3.124 (Sunny).
        Toggle("Red and green scores", "On: the leading team's score is green and the trailing team's red. Off: the leader is white and the other team grey, easier for colour-blind eyes.", s.redGreenScores) { s.redGreenScores = it; Theme.redGreenScores = it }
    }
    SportsToShow(model)   // 3.162 (Sunny): above Clutch Alert
    ClutchPanels(model)
}

@Composable
private fun SportsToShow(model: AppModel) {
    val s = model.settings
    var open by remember { mutableStateOf<Sport?>(null) }
    if (Premium.locked(Premium.Feature.SPORTS)) {
        // Without Premium: what it's for, then anything already hidden or favourited, to undo (always free).
        val sports = Sport.entries.filter { it in s.hiddenSportSet }
        val leagues = League.all.filter { it.id in s.hiddenLeagueSet && it.sport !in s.hiddenSportSet }
        SettingsPanel("Sports and Leagues") {
            Action(Premium.Feature.SPORTS.title, null, lock = Premium.Feature.SPORTS) {}
            for (sport in sports) Action(sport.title, "Hidden", value = "Show") { model.setSportHidden(sport, false) }
            for (league in leagues) Action(league.label, "Hidden, ${sport(league)}", value = "Show") { model.setLeagueHidden(league.id, false) }
        }
        return
    }
    SettingsPanel("Sports to Show", folded = "${Sport.entries.count { it !in s.hiddenSportSet }} of ${Sport.entries.size} on") {
        Sport.entries.forEachIndexed { i, sport ->
            Toggle(sport.title, if (i == 0) "Off: the sport is gone from the Sports tab, and nothing is fetched or matched for it. To favourite one, hold the select button on it on the Sports tab." else null,
                sport !in s.hiddenSportSet) { model.setSportHidden(sport, !it) }
        }
    }
    val several = Sport.entries.filter { it !in s.hiddenSportSet && it.leagues.size > 1 }
    val listed = several.flatMap { it.leagues }
    SettingsPanel("Leagues to Show", folded = "${listed.count { it.id !in s.hiddenLeagueSet }} of ${listed.size} on") {
        for (sport in several) {
            val off = sport.leagues.count { it.id in s.hiddenLeagueSet }
            Action("${sport.title} leagues", null, value = if (open == sport) "Close" else if (off == 0) "All ${sport.leagues.size}" else "${sport.leagues.size - off} of ${sport.leagues.size}") {
                open = if (open == sport) null else sport
            }
            if (open == sport) for (league in sport.leagues) Toggle(league.label, null, league.id !in s.hiddenLeagueSet) { model.setLeagueHidden(league.id, !it) }
        }
    }
}

@Composable
private fun ClutchPanels(model: AppModel) {
    val s = model.settings
    val selected = Clutch.selectedLeagues(s.clutchLeagues)
    var choosing by remember { mutableStateOf(false) }
    SettingsPanel("Clutch Alert") {
        Toggle("Clutch Alert", "While you watch, a small banner appears when another game is close near the end. Press OK in full screen to switch to it. It watches the leagues you choose below; NBA and NFL are on to start with, and favourite sports don't change it.",
            s.clutchAlert, lock = Premium.Feature.CLUTCH) { s.clutchAlert = it }
        if (s.clutchAlert && !Premium.locked(Premium.Feature.CLUTCH)) Action("Leagues Clutch Alert watches", null,
            value = if (choosing) "Close" else "${selected.size} chosen") { choosing = !choosing }
    }
    if (s.clutchAlert && choosing) {
        for (sport in Clutch.supportedSports) {
            val leagues = Clutch.leagues(sport)
            if (leagues.isEmpty()) continue
            SettingsPanel("Clutch Alert: ${sport.title}") {
                if (leagues.size > 1) {
                    val ids = leagues.map { it.id }.toSet()
                    Toggle("All ${sport.title}", "Watch every ${sport.title.lowercase()} league below for close finishes.",
                        ids.all { it in selected }) { on ->
                        val next = if (on) selected + ids else selected - ids
                        s.clutchLeagues = Clutch.encode(next)
                    }
                }
                for (league in leagues) {
                    Toggle(league.label, null, league.id in selected) { on ->
                        val next = if (on) selected + league.id else selected - league.id
                        s.clutchLeagues = Clutch.encode(next)
                    }
                }
            }
        }
    }
}

/** What used a connection to the provider, newest first: to see what caused 2/2 when only one thing plays. */

/** 3.99: tests each score source with the VPN off and on (see SourceCheck). 3.102: one small table. */
@Composable
private fun ScoreSourcesSection() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val running = SourceCheck.running
    SettingsPanel("Score sources", isTop = true) {
        Action("Test with VPN off", "Set your VPN, then run the matching test. No backup feed exists for NFL.",
            value = if (running == "off") "Testing…" else null) { scope.launch { SourceCheck.run(context, "off") } }
        Action("Test with VPN on", null,
            value = if (running == "on") "Testing…" else null) { scope.launch { SourceCheck.run(context, "on") } }
        Column(Modifier.padding(horizontal = 10.dp, vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(Modifier.fillMaxWidth()) {
                Label("", size = 11.sp, modifier = Modifier.weight(1f))
                Label("VPN off", size = 11.sp, weight = FontWeight.Bold, color = Theme.muted, modifier = Modifier.weight(1.2f))
                Label("VPN on", size = 11.sp, weight = FontWeight.Bold, color = Theme.muted, modifier = Modifier.weight(1.2f))
            }
            for ((id, name) in SourceCheck.rows) {
                Row(Modifier.fillMaxWidth()) {
                    Label(name, size = 13.sp, weight = FontWeight.SemiBold, color = Theme.text, modifier = Modifier.weight(1f))
                    for (vpn in listOf("off", "on")) {
                        val ok = SourceCheck.result(id, vpn)?.ok
                        Label(SourceCheck.cell(id, vpn), size = 13.sp, color = when (ok) { null -> Theme.muted; true -> Theme.text; else -> Theme.losing },
                            modifier = Modifier.weight(1.2f))
                    }
                }
            }
        }
    }
}

@Composable
private fun ConnectionLog() {
    var open by remember { mutableStateOf(false) }
    Action("Connection log", "Streams opened and closed, downloads, and what the provider said was in use.",
        value = if (open) "Hide" else "Show") { open = !open }
    if (open) {
        if (ConnLog.entries.isEmpty()) Label("Nothing yet.", size = 11.sp, color = Theme.muted, modifier = Modifier.padding(horizontal = 10.dp))
        ConnLog.entries.forEach { line ->
            Label(line, size = 11.sp, color = Theme.soft, maxLines = 2, modifier = Modifier.padding(horizontal = 10.dp, vertical = 2.dp))
        }
    }
}

@Composable
private fun VersionAndUpdates() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    SettingsPanel("Version") {
        Info("Current version", "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})")
        val ready = Updater.readyVersion
        if (BuildConfig.PLAY) Unit
        else if (ready != null) {
            Action(if (Updater.opening) "Opening installer…" else "Install version $ready", "Already downloaded. Android's own screen asks you to confirm the install.") { Updater.installNow(context) }
        } else if (Updater.downloading != null) {
            Action("Downloading version ${Updater.downloading}", null,
                value = Updater.downloadProgress?.let { "${(it * 100).toInt()}%" } ?: "…") { }
        } else if (Updater.availableVersion != null) {
            Action("Download version ${Updater.availableVersion}", "Then Install update installs it.") {
                scope.launch { Updater.check(context, userInitiated = true, download = true) }
            }
        } else {
            Action("Check for updates", Updater.status ?: Updater.message ?: "Courtside checks by itself every time it opens.",
                value = if (Updater.checking) "Checking…" else null) { scope.launch { Updater.check(context, userInitiated = true, download = false) } }
        }
    }
}

@Composable
private fun Changelog(model: AppModel, modifier: Modifier) {
    // The newest update starts open; click one to open or close it.
    var openIds by remember { mutableStateOf(model.whatsNew.take(1).map { it.version }.toSet()) }
    LazyColumn(modifier, contentPadding = PaddingValues(top = 8.dp, bottom = 8.dp + barInset(model)),
        verticalArrangement = Arrangement.spacedBy(6.dp)) {
        item(key = "version-header") { VersionAndUpdates() }
        itemsIndexed(model.whatsNew, key = { _, r -> r.version }) { i, r ->
            val open = r.version in openIds
            TvButton(onClick = { openIds = if (open) openIds - r.version else openIds + r.version }, modifier = Modifier.fillMaxWidth()) { focused ->
                val color = if (focused) Theme.bg else Theme.text
                Column(Modifier.padding(horizontal = 10.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Icon(if (open) Icons.Filled.ExpandMore else Icons.Filled.ChevronRight, null, tint = color, modifier = Modifier.size(14.dp))
                        Label(r.title.ifEmpty { if (r.changes.size == 1) "1 change" else "${r.changes.size} changes" }, size = 13.sp, weight = FontWeight.SemiBold, color = color, modifier = Modifier.weight(1f))
                        Label(if (i == 0) "Latest · ${r.label}" else r.label, size = 10.sp, color = color.copy(alpha = 0.8f))
                    }
                    if (open) for (c in r.changes) {
                        Row(Modifier.padding(start = 22.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Label("•", size = 11.sp, color = color.copy(alpha = 0.85f))
                            Label(c, size = 11.sp, color = color.copy(alpha = 0.85f), maxLines = 8)
                        }
                    }
                }
            }
        }
    }
}

/** Shortcuts that aren't obvious, one panel per screen (like the Mac): what to press on the left, what it does beside
 *  it. Each panel takes focus as a whole (it does nothing), so the remote scrolls a panel at a time, not line by line;
 *  the focused one lifts and gets an orange edge. Only tips for this device's remote ([Tips.tv]). */
@Composable
private fun TipsSection() {
    val context = androidx.compose.ui.platform.LocalContext.current
    val groups = remember { Tips.tv(RemoteKeys.of(context)) }
    val shape = androidx.compose.foundation.shape.RoundedCornerShape(12.dp)
    val fill = if (Theme.backdropActive) androidx.compose.ui.graphics.Color.Transparent else Theme.card
    val focusedFill = if (Theme.backdropActive) androidx.compose.ui.graphics.Color.White.copy(alpha = 0.08f) else Theme.raised
    val idleBorder = if (Theme.backdropActive) androidx.compose.ui.graphics.Color.White.copy(alpha = 0.24f) else androidx.compose.ui.graphics.Color.Transparent
    for (group in groups) {
        TvButton(onClick = {}, modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp), shape = shape,
            focusedFill = focusedFill, background = fill) { focused ->
            Column(Modifier.fillMaxWidth()
                .border(if (focused) 2.dp else 1.dp, if (focused) Theme.accent else idleBorder, shape)
                .padding(6.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Label(group.title, size = 15.sp, weight = FontWeight.Bold, color = Theme.text,
                    modifier = Modifier.padding(start = 10.dp, top = 4.dp, bottom = 4.dp))
                for (tip in group.tips) Row(Modifier.padding(horizontal = 10.dp, vertical = 7.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    Label(tip.how, size = 13.sp, weight = FontWeight.SemiBold, color = Theme.text,
                        maxLines = 3, modifier = Modifier.width(170.dp))
                    Label(tip.what, size = 11.sp, color = Theme.soft, maxLines = 5, modifier = Modifier.weight(1f))
                }
            }
        }
    }
}

/** What happened the last time the app closed unexpectedly, to read out when reporting it. */
@Composable
private fun LastCrash() {
    val context = androidx.compose.ui.platform.LocalContext.current
    val text = remember { runCatching { java.io.File(context.filesDir, "crash-last.txt").readText() }.getOrNull() } ?: return
    Label("LAST CRASH", size = 10.sp, weight = FontWeight.Bold, color = Theme.muted, modifier = Modifier.padding(start = 10.dp, top = 10.dp))
    Label(text.lines().take(6).joinToString("\n"), size = 10.sp, color = Theme.muted, maxLines = 6,
        modifier = Modifier.padding(horizontal = 10.dp))
}

/** Hidden categories and channels, SD streams and the parental PIN: click one to show it again. */
@Composable
private fun Hidden(model: AppModel) {
    val s = model.settings
    val cats = model.hiddenCategoryNames()
    val chans = model.hiddenChannelNames()
    val vodCats = model.vod.hidden.entries.sortedBy { it.value.lowercase() }
    // 3.157 (Sunny): the PIN locks channels; turning it off, or changing it, asks for it (0000 until changed).
    var pinStep by remember { mutableStateOf<PinStep?>(null) }
    ParentalPinFlow(model, pinStep) { pinStep = it }
    SettingsPanel("Filters & Parental Controls", isTop = true) {
        Toggle("Parental PIN", "Channels and categories you lock ask for a PIN to open. Hold one in Live TV, Movies or TV Shows and choose Lock with PIN. Any with 18+ in the name start out locked.",
            s.pinLock, lock = Premium.Feature.PIN) { if (it) model.setPinLock(true) else pinStep = PinStep.TURN_OFF }
        if (s.pinLock) Action("Change PIN", if (s.parentalPin == "0000") "It's 0000 until you change it." else "Asks for the current one first.", value = "Change") {
            pinStep = PinStep.CHECK_OLD
        }
    }
    // 3.157: what the PIN locks.
    val locked = model.lockedList()
    if (locked.isNotEmpty()) SettingsPanel("Locked With PIN", folded = foldLabel(locked.size, "locked")) {
        for ((key, name) in locked) Action(name, null, value = "Unlock") { model.unlockFromList(key, name) }
    }
    if (cats.isEmpty() && chans.isEmpty() && vodCats.isEmpty()) {
        Label("Nothing is hidden. Hold the select button on a category or channel in Live TV and choose Hide. Sports and leagues are in Settings › Sports.",
            size = 13.sp, color = Theme.muted, maxLines = 3, modifier = Modifier.padding(10.dp))
        return
    }
    Label("Click one to show it again.", size = 11.sp, maxLines = 3, color = Theme.muted, modifier = Modifier.padding(horizontal = 10.dp))
    if (cats.isNotEmpty()) {
        SettingsPanel("Hidden Categories", folded = foldLabel(cats.size, "hidden")) {
            for ((id, name) in cats) Action(name, null, value = "Show") { model.setCategoryHidden(id, false) }
        }
    }
    if (chans.isNotEmpty()) {
        SettingsPanel("Hidden Channels", folded = foldLabel(chans.size, "hidden")) {
            for ((id, name) in chans) Action(name, null, value = "Show") { model.setChannelHidden(id, false) }
        }
    }
    // 3.10/3.73: Movies and TV Shows categories hidden with the hold menu, in their own panel.
    if (vodCats.isNotEmpty()) {
        SettingsPanel("Hidden Movie & TV Show Categories", folded = foldLabel(vodCats.size, "hidden")) {
            for ((key, name) in vodCats) Action(name, if (key.startsWith("SERIES:")) "TV Shows" else "Movies", value = "Show") { model.vod.unhide(key) }
        }
    }
}

private fun sport(league: League) = league.sport.title

@Composable
private fun Info(label: String, value: String) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 10.dp).heightIn(min = 30.dp), verticalAlignment = Alignment.CenterVertically) {
        Label(label, size = 13.sp, color = Theme.muted, modifier = Modifier.weight(1f))
        Label(value, size = 13.sp, weight = FontWeight.SemiBold, color = Theme.text)
    }
}

@Composable
private fun Toggle(title: String, detail: String?, on: Boolean, lock: Premium.Feature? = null, set: (Boolean) -> Unit) {
    Action(title, detail, switchOn = on, lock = lock) { set(!on) }   // 3.124: a real switch, not the word On / Off
}

/** 3.124 (Sunny): an on/off switch: orange-to-pink with a white knob when on, a grey track when off. */
@Composable
internal fun TvSwitch(on: Boolean, focused: Boolean) {
    val track = if (on) Modifier.background(androidx.compose.ui.graphics.Brush.horizontalGradient(listOf(Theme.accent, Theme.accentPink)), CircleShape)
        else Modifier.background(if (focused) androidx.compose.ui.graphics.Color(0xFFC9CBD6) else Theme.raised, CircleShape)
    Box(Modifier.size(44.dp, 24.dp).then(track).padding(3.dp), contentAlignment = if (on) Alignment.CenterEnd else Alignment.CenterStart) {
        Box(Modifier.size(18.dp).background(if (on || focused) androidx.compose.ui.graphics.Color.White else Theme.muted, CircleShape))
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun Action(title: String, detail: String?, value: String? = null, destructive: Boolean = false,
                   modifier: Modifier = Modifier, onLongClick: (() -> Unit)? = null, lock: Premium.Feature? = null,
                   switchOn: Boolean? = null, open: Boolean? = null, picture: (@Composable () -> Unit)? = null, perform: () -> Unit) {
    // 3.110: a Premium feature that's locked shows its reason and a lock; pressing it opens the Premium panel.
    val locked = lock != null && Premium.locked(lock)
    val shownDetail = if (locked) "Available with Premium. ${lock!!.why}" else detail
    val shownValue = if (locked) "Premium" else value
    val panelHeader = LocalPanelHeader.current
    if (panelHeader != null && panelHeader.firstKey == null) panelHeader.firstKey = title
    val isFirstInPanel = panelHeader != null && panelHeader.firstKey == title
    // 3.141 (Sunny): the selector scrolls through the toggles. The row you land on is brought into view with some of the
    // rows above and below it (not just its own edge), so going down a list of toggles keeps the page moving with you.
    val rowBring = remember { BringIntoViewRequester() }
    val rowScope = rememberCoroutineScope()
    var rowHeight by remember { mutableStateOf(0) }
    val around = with(androidx.compose.ui.platform.LocalDensity.current) { 80.dp.toPx() }
    TvButton(onClick = { if (locked) Premium.open(lock) else perform() },
        onFocus = {
            if (isFirstInPanel) panelHeader?.bring?.invoke()
            else rowScope.launch { runCatching { rowBring.bringIntoView(androidx.compose.ui.geometry.Rect(0f, -around, 1f, rowHeight + around)) } }
        },
        modifier = modifier.fillMaxWidth().onSizeChanged { rowHeight = it.height }.bringIntoViewRequester(rowBring), onLongClick = onLongClick) { focused ->
        Row(Modifier.padding(horizontal = 10.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(if (picture == null) 10.dp else 14.dp)) {
            picture?.invoke()
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                // Bright title, dim grey detail, and the value in orange ("Off" grey), so each setting reads at a glance.
                Label(title, size = 14.sp, weight = FontWeight.SemiBold,
                    color = if (focused) Theme.bg else if (destructive) Theme.losing else Theme.text)
                if (shownDetail != null) Label(shownDetail, size = 10.sp, color = if (focused) Theme.bg.copy(alpha = 0.75f) else Theme.muted, maxLines = if (picture == null) 3 else 8)
            }
            if (locked) Icon(Icons.Filled.Lock, "Premium", tint = if (focused) Theme.bg else Theme.accent, modifier = Modifier.size(14.dp))
            if (shownValue != null) Label(shownValue, size = 13.sp, weight = FontWeight.Bold,
                color = if (focused) Theme.bg else if (shownValue == "Off") Theme.muted else Theme.accent)
            else if (switchOn != null) TvSwitch(switchOn, focused)
            if (open != null) Icon(Icons.Filled.ChevronRight, if (open) "Close" else "Open", tint = if (focused) Theme.bg else Theme.muted,
                modifier = Modifier.size(18.dp).rotate(if (open) 90f else 0f))
        }
    }
}
