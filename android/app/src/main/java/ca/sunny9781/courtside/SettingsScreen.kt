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

/** [about]: what the side panel says while you're still on the menu (null: a page that uses the whole width, 3.167). */
private enum class Section(val title: String, val icon: ImageVector, val about: String? = null) {
    // 3.163 (Sunny): Premium, Sports, Account, Playback, Hidden, Tips, About; what only Courtside has comes last.
    /** 3.156 (Sunny): Premium and About on their own (they were panels at the bottom of Account). TipoffTV only. */
    PREMIUM("Premium", Icons.Filled.WorkspacePremium, "Your plan, and what Premium adds, with a picture of each."),
    /** 3.161 (Sunny): everything about sports: scores, sports and leagues to show, Clutch Alert (it had this tab to itself). */
    SPORTS("Sports", Icons.Filled.EmojiEvents, "Scores, the sports and leagues you see, and Clutch Alert."),
    /** Saved accounts and Channels & Guide refresh. */
    ACCOUNT("Account", Icons.Filled.AccountCircle, "Your logins, and refreshing channels and the guide."),
    /** How streams play: background player, multiview, frame rate, format, buffer. */
    PLAYBACK("Playback", Icons.Filled.PlayCircle, "Pausing live TV, multiview, and how the picture plays."),
    /** Hidden categories, groups and channels (hold the select button on one to hide it). */
    HIDDEN("Hide & Lock", Icons.Filled.VisibilityOff, "Lock channels with a PIN, and bring back what you've hidden."),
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

/**
 * Settings (3.167, Sunny picked it from mockups): sections down the left (moving onto one shows it), a short list of
 * settings in the middle, and one large explanation on the right of whichever setting you're on. Tips, About, Score
 * sources and Changelog use the whole width instead.
 */
@Composable
fun SettingsScreen(model: AppModel) {
    // Kept in the model: coming back from another tab lands on the section you were in.
    val section = Section.entries.firstOrNull { it.name == model.settingsSection && it.shown } ?: Section.entries.first { it.shown }
    val side = remember { FocusTargets() }
    val settle = rememberSettle()
    val help = remember(section) { HelpBoard() }
    // Back from a setting: its section on the left.
    LaunchedEffect(Unit) {
        model.focusMoves.collect { m -> if (m == "side") side.focus(Section.entries.firstOrNull { it.name == model.settingsSection && it.shown } ?: Section.entries.first { it.shown }) }
    }
    // The corner player sits under the section list: the list is as wide as it only while it's there.
    val corner = model.pinned != null && !model.backdropSession
    Row(Modifier.fillMaxSize().padding(end = 40.dp).enterAt { side[section] },   // 3.124: clear of the TV's right edge
        horizontalArrangement = Arrangement.spacedBy(20.dp)) {
        Column(Modifier.width(if (corner) Theme.playerWidth else 200.dp).padding(bottom = topInset(model)).padding(vertical = 4.dp)
            .leftPanel(model).onFocusChanged { model.sideFocused = it.hasFocus; if (it.hasFocus) help.shown = null }
            .flushOn(settle, androidx.compose.ui.focus.FocusDirection.Right).enterAt { side[section] },
            verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Box(Modifier.height(36.dp).padding(start = 12.dp), contentAlignment = Alignment.CenterStart) {
                Label("Settings", size = 20.sp, weight = FontWeight.Bold, color = Theme.text)
            }
            for (item in Section.entries.filter { it.shown }) {
                TvButton(onClick = { settle.now { model.settingsSection = item.name } }, selected = section == item,
                    onFocus = { if (model.settingsSection != item.name) settle.later { model.settingsSection = item.name } else settle.cancel() },
                    modifier = Modifier.fillMaxWidth().tracked(side, item)) { focused ->
                    val color = if (focused) Theme.bg else if (section == item) Theme.text else Theme.soft
                    Row(Modifier.height(36.dp).padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(11.dp)) {
                        Icon(item.icon, null, tint = color, modifier = Modifier.size(19.dp))
                        Label(item.title, size = 16.sp, weight = if (focused || section == item) FontWeight.Bold else FontWeight.Medium, color = color)
                    }
                }
            }
        }
        val scroll = rememberScrollState()
        val scope = rememberCoroutineScope()
        LaunchedEffect(section) { scroll.scrollTo(0) }
        Column(Modifier.weight(1f).fillMaxHeight()) {
            Box(Modifier.height(44.dp).padding(start = EDGE), contentAlignment = Alignment.CenterStart) {
                Label(section.title, size = 28.sp, weight = FontWeight.ExtraBold)
            }
            // Runs to the bottom of the screen, stopping cleanly above the now-playing bar.
            BehindPlayerBar(model) {
            if (section == Section.CHANGELOG) {
                // 3.66: lazy list so 268+ releases don't freeze slow TV boxes on open.
                Changelog(model, Modifier.fillMaxWidth().weight(1f))
            } else CompositionLocalProvider(LocalScrollToTop provides { scope.launch { scroll.animateScrollTo(0) } },
                LocalHelp provides if (section.about != null) help else null) {
                Column(Modifier.fillMaxWidth().weight(1f).verticalScroll(scroll)
                    .padding(start = EDGE, end = EDGE, top = 2.dp, bottom = 12.dp + barInset(model)), verticalArrangement = Arrangement.spacedBy(4.dp)) {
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
        if (section.about != null) Column(Modifier.weight(0.72f).padding(top = 46.dp, bottom = 12.dp)) {
            CompositionLocalProvider(LocalScoresOn provides !model.settings.hideScores) { HelpPanel(help, section) }
        }
    }
}

/** Room at the sides of the list for the focused row's glow (the scrolling list cuts off what's outside it). */
private val EDGE = 6.dp

/** One of the choices a setting steps through, shown in the side panel with the picked one ticked. */
private data class HelpChoice(val name: String, val about: String?, val picked: Boolean)

/** What the side panel says about the setting you're on (3.167). [ok]: what the centre button does; null = nothing. */
private data class Help(val title: String, val text: String?, val note: String? = null, val choices: List<HelpChoice> = emptyList(),
                        val picture: Premium.Feature? = null, val scores: Boolean = false, val ok: String? = null)

/** Filled in by the row that has focus ([Action]); only the side panel reads it, so moving never redraws the list. */
private class HelpBoard { var shown by mutableStateOf<Help?>(null) }
private val LocalHelp = compositionLocalOf<HelpBoard?> { null }

private fun rowFill() = if (Theme.backdropActive) androidx.compose.ui.graphics.Color.Transparent else Theme.settingRow
private fun rowEdge() = if (Theme.backdropActive) androidx.compose.ui.graphics.Color.White.copy(alpha = 0.24f) else Theme.settingEdge

@Composable
private fun HelpPanel(board: HelpBoard, section: Section) {
    val h = board.shown ?: Help(section.title, section.about)
    val shape = RoundedCornerShape(14.dp)
    Column(Modifier.fillMaxWidth().clip(shape).background(rowFill()).border(1.dp, rowEdge(), shape).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)) {
        h.picture?.let { f ->
            PremiumPicture(f, Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).border(1.dp, Theme.border, RoundedCornerShape(10.dp)))
        }
        if (h.scores) ScoresSample()
        Label(h.title, size = 22.sp, weight = FontWeight.ExtraBold, maxLines = 2)
        h.text?.split("\n")?.forEach { Label(it, size = 15.sp, color = Theme.soft, maxLines = 8) }
        if (h.choices.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            for (c in h.choices) {
                val box = RoundedCornerShape(9.dp)
                Row(Modifier.fillMaxWidth().clip(box).background(Theme.onAccent.copy(alpha = 0.6f))
                    .border(if (c.picked) 1.5.dp else 1.dp, if (c.picked) Theme.accent else rowEdge(), box)
                    .padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Label(c.name, size = 15.sp, weight = FontWeight.Bold)
                        if (c.about != null) Label(c.about, size = 14.sp, color = Theme.soft, maxLines = 2)
                    }
                    if (c.picked) Icon(Icons.Filled.CheckCircle, "Picked", tint = Theme.heading, modifier = Modifier.size(20.dp))
                }
            }
        }
        h.note?.let { Label(it, size = 14.sp, color = Theme.soft, maxLines = 6) }
        h.ok?.let {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(Modifier.clip(RoundedCornerShape(6.dp)).background(Theme.text).padding(horizontal = 8.dp, vertical = 2.dp)) {
                    Label("OK", size = 13.sp, weight = FontWeight.ExtraBold, color = Theme.bg)
                }
                Label(it, size = 15.sp, weight = FontWeight.SemiBold)
            }
        }
    }
}

/** An invented game's score, drawn with the two score settings as they are now, beside those settings. */
@Composable
private fun ScoresSample() {
    val live = LocalScoresOn.current
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(Theme.onAccent.copy(alpha = 0.6f)).padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Label("LIVE · 3rd", size = 13.sp, weight = FontWeight.Bold, color = Theme.heading)
        for ((team, score, ahead) in listOf(Triple("Coastal", "14", true), Triple("Prairie", "10", false))) Row {
            Label(team, size = 16.sp, weight = FontWeight.Bold, modifier = Modifier.weight(1f))
            if (live) Label(score, size = 16.sp, weight = FontWeight.Bold,
                color = if (Theme.redGreenScores) (if (ahead) Theme.winning else Theme.losing) else (if (ahead) Theme.text else Theme.trailing))
        }
    }
}
private val LocalScoresOn = compositionLocalOf { true }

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
            model.guideStatus?.let { Label(it, size = 14.sp, color = Theme.losing, maxLines = 3, modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp)) }
            Label("Stalker portals don't report connections. Most allow one stream at a time.", size = 14.sp, color = Theme.soft, maxLines = 3,
                modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp))
        } else if (creds.isM3U) {
            // M3U playlists (2.96): the host only, never the whole address (it usually holds the login).
            Info("Guide address", if (creds.guide != null) "Set" else if (M3U.rememberedGuide(creds) != null) "From the playlist" else "None")
            Info("Status", a?.status ?: "–")
            model.guideStatus?.let { Label(it, size = 14.sp, color = Theme.losing, maxLines = 3, modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp)) }
            Label("M3U playlists don't report connections or an expiry date.", size = 14.sp, color = Theme.soft, maxLines = 3,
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
            Action("Switch to this account", ok = "Switch", detail = "Turns this account on and the one above off. Channels and the guide load again.", lock = Premium.Feature.ACCOUNTS) {
                model.switchAccount(acct)
            }
            var removing by remember(acct) { mutableStateOf(false) }
            Action(if (removing) "Click again to remove" else "Remove", if (removing) "Move away to cancel." else null,
                destructive = true, modifier = Modifier.onFocusChanged { if (!it.isFocused) removing = false }) {
                if (removing) model.removeAccount(acct) else removing = true
            }
        }
    }
    Action("Add account", ok = "Add", detail = "Save another Xtream Codes login, M3U playlist or Stalker portal. Only one account is on at a time.", lock = Premium.Feature.ACCOUNTS) { model.addingAccount = true }
    SettingsPanel("Channels and guide") {
        Action("Refresh now", ok = "Refresh", detail = (model.updatedAt?.let { "Last downloaded ${DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).format(Date(it))}.\n" } ?: "") +
            "Channels update automatically every 6 hours, and the TV guide updates as needed. Scores update every minute.",
            value = if (model.refreshWaiting) "After this stream" else if (model.loading || model.guideLoading) "Refreshing…" else null) { model.refresh(force = true) }
    }
}

/** 3.110: Premium status, plans, restore and manage (TipoffTV, only while the locks are on). 3.156: its own tab. */
@Composable
private fun PremiumSection() {
    SettingsPanel("", isTop = true) {
        Action("${BuildConfig.APP_NAME} Premium", if (Premium.owned) "On. Manage or cancel it in the Play Store on your phone or computer." else
            "Game feeds, multiview, several logins, folders, Clutch Alert and more.", value = if (Premium.active) "On" else "See plans", ok = if (Premium.active) "Open" else "See plans") { Premium.open() }
    }
    // Every Premium feature, with its picture beside the list (3.162, 3.167), without locks (3.164): plans are at the top, and pressing one opens them.
    SettingsPanel("What Premium adds") {
        for (f in Premium.Feature.entries) Action(f.title, if (Premium.active) f.about else f.why, picture = f,
            ok = if (Premium.locked(f)) "See plans" else "") { if (Premium.locked(f)) Premium.open(f) }
    }
}

@Composable
private fun AboutSection() {
    SettingsPanel("", isTop = true) {
        Info("Version", "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})")
        Info("Privacy policy", PlayInfo.PRIVACY)
        Info("Support", PlayInfo.SUPPORT)
        Label("TipoffTV is a media player only. It doesn't provide, host or sell any channels or content: it plays the source you sign in with, from a provider you already have.", size = 15.sp, color = Theme.soft, maxLines = 4,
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
    Column(Modifier.fillMaxWidth().padding(bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(Modifier.fillMaxWidth().bringIntoViewRequester(bringer).clip(shape).background(rowFill())
            .border(if (on) 1.5.dp else 1.dp, if (on) Theme.accent else rowEdge(), shape).padding(horizontal = 12.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Column(Modifier.weight(1f)) {
                Label(acct.title, size = 18.sp, weight = FontWeight.Bold, color = Theme.text)
                Label("${acct.kindName} · ${acct.host}", size = 14.sp, color = Theme.soft)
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
private fun SettingsPanel(title: String, isTop: Boolean = false, folded: String? = null, foldAbout: String? = null, content: @Composable ColumnScope.() -> Unit) {
    var open by remember(folded == null) { mutableStateOf(folded == null) }
    val bringer = remember { BringIntoViewRequester() }
    val scrollToTop = LocalScrollToTop.current
    val scope = rememberCoroutineScope()
    val header = remember(title, isTop, scrollToTop) {
        PanelHeaderBringer { if (isTop) scrollToTop?.invoke() else scope.launch { bringer.bringIntoView() } }
    }
    // 3.167: no box round the group any more: a clear orange heading, then every setting on its own brighter row
    // (outline only over live video, as before).
    Column(Modifier.fillMaxWidth().padding(bottom = 6.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        // 3.164 (Sunny): a long list starts folded; its heading is a button with a short count that opens and closes it.
        if (folded != null) Box(Modifier.bringIntoViewRequester(bringer)) {
            CompositionLocalProvider(LocalPanelHeader provides header) { Action(title, foldAbout, value = folded, open = open) { open = !open } }
        }
        else Box(Modifier.fillMaxWidth().bringIntoViewRequester(bringer).padding(start = 2.dp)) {
            // Empty when it would only repeat the page title (Premium, About).
            if (title.isNotEmpty()) Label(title, size = 14.5.sp, weight = FontWeight.Bold, color = Theme.heading)
        }
        if (open) CompositionLocalProvider(LocalPanelHeader provides header) { content() }
    }
}

/** Playback. 3.167: grouped by what you're doing, with what's rarely changed under Advanced at the bottom. */
@Composable
private fun PlaybackSection(model: AppModel) {
    val s = model.settings
    SettingsPanel("While you browse", isTop = true) {
        Toggle("Background player", "On: the game keeps playing full size behind the menus.\nOff: it plays in the corner.\nHold Back in full screen to switch to the other one.",
            s.backdropBrowse, lock = Premium.Feature.TRANSPARENT) { s.backdropBrowse = it; if (model.pinned != null) model.backdropSession = s.backdropBrowse }
    }
    SettingsPanel("Live TV") {
        if (Device.tv) Toggle("Open on last channel", "Opening the app goes straight back to the channel you watched last, in full screen. Not the next day: the day turns over at 5 AM.",
            s.openLastChannel) { s.openLastChannel = it }
        // 3.159: pause and rewind, with what it does to this device's storage.
        val keep = TimeShift.choice
        Action("Pause live TV", "Pause a live channel and carry on from there, or go back up to ${TimeShift.MINUTES} minutes.",
            value = TimeShiftWords.name(keep), lock = Premium.Feature.PAUSE,
            choices = TimeShiftWords.choices.map { (id, name) -> HelpChoice(name, when (id) {
                TimeShift.PAUSE -> "Saves video while you're paused or behind"
                TimeShift.REWIND -> "Always saves the last ${TimeShift.MINUTES} minutes, so it uses storage more"
                else -> "Saves nothing on this device"
            }, id == keep) },
            note = (if (keep == TimeShift.OFF) "" else TimeShift.roomLabel() + " ") + "Changes start with the next channel you open.") { TimeShift.choose(TimeShiftWords.next(TimeShift.choice)) }
        Toggle("Multiview", "Watch up to four streams at once.\nHold select on a stream or a score card and choose Watch alongside, then Add stream for more. Each needs a free connection.",
            s.multiview, lock = Premium.Feature.MULTIVIEW) { s.multiview = it }
        if (s.multiview && !Premium.locked(Premium.Feature.MULTIVIEW)) Action("Select in multiview", "What pressing select on a tile does. Either way, only one tile plays sound.",
            value = if (s.multiviewMakeBig) "Make big" else "Move sound",
            choices = listOf(HelpChoice("Make big", "The tile grows and plays the sound", s.multiviewMakeBig), HelpChoice("Move sound", "The tiles stay the same size", !s.multiviewMakeBig))) { s.multiviewMakeBig = !s.multiviewMakeBig }
    }
    SettingsPanel("Picture") {
        Toggle("Match frame rate", "Switches your TV to each stream's frame rate (50 or 60 fps) in full screen, for smoother motion.",
            s.matchFrameRate) { s.matchFrameRate = it }
        // 3.162 (Sunny): moved here from Hidden.
        Toggle("Hide SD streams", "Leaves out low-quality copies. Most providers have HD versions of the same channels.", s.hideSD, lock = Premium.Feature.SD) { s.hideSD = it }
    }
    SettingsPanel("Advanced") {
        // 3.164 (Sunny): one switch for the full-screen panel and the game screen's columns.
        Toggle("Stats for nerds", "Shows how well a stream plays.\nFull screen: speed, buffer, stalls and dropped frames, with the centre button.\nGame screens: resolution, Mbps, fps, HDR and sound beside each feed.",
            s.statsForNerds, lock = Premium.Feature.STATS) { s.statsForNerds = it }
        Action("Stream format", "Which version of each stream to open first. If it shows no picture within 8 seconds, the other one is tried.",
            value = if (s.preferHls) "HLS first" else "TS first",
            choices = listOf(HelpChoice("TS first", null, !s.preferHls), HelpChoice("HLS first", null, s.preferHls))) { s.preferHls = !s.preferHls }
        val buffers = listOf(1000, 2000, 3000, 5000)
        Action("Buffer", "More buffer means fewer stalls but a longer delay behind live.",
            value = "${s.bufferMs / 1000} s", choices = buffers.map { HelpChoice("${it / 1000} s", null, it == s.bufferMs) },
            note = "Takes effect the next time the app opens.") {
            s.bufferMs = buffers[(buffers.indexOf(s.bufferMs) + 1) % buffers.size]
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
        Toggle("Future days", "Shows Today and the next six days above the games.\nTurn off for only today, with one less row to move past.", s.futureDays) { model.setFutureDays(it) }
    }
    SettingsPanel("Scores") {
        // 3.118 (Sunny); 3.156: "Hide scores" turned round. Free for everyone (3.164).
        Toggle("Live scores", "Every game shows its score, updated each minute.\nTurn off to watch later without spoilers: scores aren't kept or saved. Clutch Alert still tells you a game is close, without the score.",
            !s.hideScores, scores = true) { model.setHideScores(!it) }
        // 3.124 (Sunny).
        Toggle("Red and green scores", "On: green for the leading team, red for the other.\nOff: white for the leader and grey for the other, easier for colour-blind eyes.", s.redGreenScores, scores = true) { s.redGreenScores = it; Theme.redGreenScores = it }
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
            for (sport in sports) Action(sport.title, "Hidden from the Sports tab.", value = "Show", ok = "Show again") { model.setSportHidden(sport, false) }
            for (league in leagues) Action(league.label, "Hidden. A ${sport(league)} league.", value = "Show", ok = "Show again") { model.setLeagueHidden(league.id, false) }
        }
        return
    }
    SettingsPanel("Sports to show", foldAbout = "Pick which sports are on the Sports tab. To favourite one, hold select on it there.", folded = "${Sport.entries.count { it !in s.hiddenSportSet }} of ${Sport.entries.size} on") {
        Sport.entries.forEach { sport ->
            Toggle(sport.title, "Turn off to take ${sport.title} off the Sports tab. Nothing is fetched or matched for it.",
                sport !in s.hiddenSportSet) { model.setSportHidden(sport, !it) }
        }
    }
    val several = Sport.entries.filter { it !in s.hiddenSportSet && it.leagues.size > 1 }
    val listed = several.flatMap { it.leagues }
    SettingsPanel("Leagues to show", foldAbout = "Pick which leagues you see, sport by sport.", folded = "${listed.count { it.id !in s.hiddenLeagueSet }} of ${listed.size} on") {
        for (sport in several) {
            val off = sport.leagues.count { it.id in s.hiddenLeagueSet }
            Action("${sport.title} leagues", "Pick which ${sport.title} leagues you see.", open = open == sport, value = if (off == 0) "All ${sport.leagues.size}" else "${sport.leagues.size - off} of ${sport.leagues.size}") {
                open = if (open == sport) null else sport
            }
            if (open == sport) for (league in sport.leagues) Toggle(league.label, "Turn off to hide this league's games.", league.id !in s.hiddenLeagueSet) { model.setLeagueHidden(league.id, !it) }
        }
    }
}

@Composable
private fun ClutchPanels(model: AppModel) {
    val s = model.settings
    val selected = Clutch.selectedLeagues(s.clutchLeagues)
    var choosing by remember { mutableStateOf(false) }
    SettingsPanel("Clutch Alert") {
        Toggle("Clutch Alert", "A small banner while you watch, when another game is close near the end. Press OK in full screen to switch to it.\nIt watches the leagues you choose here, not your favourite sports.",
            s.clutchAlert, lock = Premium.Feature.CLUTCH) { s.clutchAlert = it }
        if (s.clutchAlert && !Premium.locked(Premium.Feature.CLUTCH)) Action("Leagues to watch", "The leagues Clutch Alert looks at. NBA and NFL are on to start with.", open = choosing,
            value = "${selected.size} chosen") { choosing = !choosing }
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
                    Toggle(league.label, "Clutch Alert tells you when one of its games gets close.", league.id in selected) { on ->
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
                Label("", size = 13.sp, modifier = Modifier.weight(1f))
                Label("VPN off", size = 14.sp, weight = FontWeight.Bold, color = Theme.muted, modifier = Modifier.weight(1.2f))
                Label("VPN on", size = 14.sp, weight = FontWeight.Bold, color = Theme.muted, modifier = Modifier.weight(1.2f))
            }
            for ((id, name) in SourceCheck.rows) {
                Row(Modifier.fillMaxWidth()) {
                    Label(name, size = 15.sp, weight = FontWeight.SemiBold, color = Theme.text, modifier = Modifier.weight(1f))
                    for (vpn in listOf("off", "on")) {
                        val ok = SourceCheck.result(id, vpn)?.ok
                        Label(SourceCheck.cell(id, vpn), size = 15.sp, color = when (ok) { null -> Theme.muted; true -> Theme.text; else -> Theme.losing },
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
    LazyColumn(modifier, contentPadding = PaddingValues(start = EDGE, end = EDGE, top = 2.dp, bottom = 12.dp + barInset(model)),
        verticalArrangement = Arrangement.spacedBy(6.dp)) {
        item(key = "version-header") { VersionAndUpdates() }
        itemsIndexed(model.whatsNew, key = { _, r -> r.version }) { i, r ->
            val open = r.version in openIds
            TvButton(onClick = { openIds = if (open) openIds - r.version else openIds + r.version }, modifier = Modifier.fillMaxWidth(), background = rowFill()) { focused ->
                val color = if (focused) Theme.bg else Theme.text
                Column(Modifier.padding(horizontal = 10.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Icon(if (open) Icons.Filled.ExpandMore else Icons.Filled.ChevronRight, null, tint = color, modifier = Modifier.size(14.dp))
                        Label(r.title.ifEmpty { if (r.changes.size == 1) "1 change" else "${r.changes.size} changes" }, size = 15.sp, weight = FontWeight.SemiBold, color = color, modifier = Modifier.weight(1f))
                        Label(if (i == 0) "Latest · ${r.label}" else r.label, size = 13.sp, color = color.copy(alpha = 0.8f))
                    }
                    if (open) for (c in r.changes) {
                        Row(Modifier.padding(start = 22.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Label("•", size = 14.sp, color = color.copy(alpha = 0.85f))
                            Label(c, size = 14.sp, color = color.copy(alpha = 0.85f), maxLines = 8)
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
    val fill = if (Theme.backdropActive) androidx.compose.ui.graphics.Color.Transparent else Theme.settingRow
    val focusedFill = if (Theme.backdropActive) androidx.compose.ui.graphics.Color.White.copy(alpha = 0.08f) else Theme.cardFocused
    val idleBorder = if (Theme.backdropActive) androidx.compose.ui.graphics.Color.White.copy(alpha = 0.24f) else androidx.compose.ui.graphics.Color.Transparent
    for (group in groups) {
        TvButton(onClick = {}, modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp), shape = shape,
            focusedFill = focusedFill, background = fill) { focused ->
            Column(Modifier.fillMaxWidth()
                .border(if (focused) 2.dp else 1.dp, if (focused) Theme.accent else idleBorder, shape)
                .padding(6.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Label(group.title, size = 18.sp, weight = FontWeight.Bold, color = Theme.heading,
                    modifier = Modifier.padding(start = 10.dp, top = 4.dp, bottom = 4.dp))
                for (tip in group.tips) Row(Modifier.padding(horizontal = 10.dp, vertical = 7.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    Label(tip.how, size = 15.sp, weight = FontWeight.SemiBold, color = Theme.text,
                        maxLines = 3, modifier = Modifier.width(200.dp))
                    Label(tip.what, size = 14.sp, color = Theme.soft, maxLines = 5, modifier = Modifier.weight(1f))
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
    SettingsPanel("Parental controls", isTop = true) {
        Toggle("Parental PIN", "Channels and categories you lock ask for a PIN to open.\nHold one in Live TV, Movies or TV Shows and choose Lock with PIN. Any with 18+ in the name start out locked.",
            s.pinLock, lock = Premium.Feature.PIN) { if (it) model.setPinLock(true) else pinStep = PinStep.TURN_OFF }
        if (s.pinLock) Action("Change PIN", if (s.parentalPin == "0000") "It's 0000 until you change it." else "Asks for the current one first.", value = "Change") {
            pinStep = PinStep.CHECK_OLD
        }
    }
    // 3.157: what the PIN locks.
    val locked = model.lockedList()
    if (locked.isNotEmpty()) SettingsPanel("Locked with PIN", foldAbout = "What asks for your PIN to open.", folded = foldLabel(locked.size, "locked")) {
        for ((key, name) in locked) Action(name, "Asks for your PIN to open.", value = "Unlock", ok = "Unlock") { model.unlockFromList(key, name) }
    }
    if (cats.isEmpty() && chans.isEmpty() && vodCats.isEmpty()) {
        Label("Nothing is hidden. Hold the select button on a category or channel in Live TV and choose Hide. Sports and leagues are in Settings › Sports.",
            size = 15.sp, color = Theme.soft, maxLines = 6, modifier = Modifier.padding(horizontal = 2.dp, vertical = 6.dp))
        return
    }
    if (cats.isNotEmpty()) {
        SettingsPanel("Hidden categories", foldAbout = "What you've hidden, to show again.", folded = foldLabel(cats.size, "hidden")) {
            for ((id, name) in cats) Action(name, "Hidden, with every channel in it.", value = "Show", ok = "Show again") { model.setCategoryHidden(id, false) }
        }
    }
    if (chans.isNotEmpty()) {
        SettingsPanel("Hidden channels", foldAbout = "What you've hidden, to show again.", folded = foldLabel(chans.size, "hidden")) {
            for ((id, name) in chans) Action(name, "Hidden from Live TV and game screens.", value = "Show", ok = "Show again") { model.setChannelHidden(id, false) }
        }
    }
    // 3.10/3.73: Movies and TV Shows categories hidden with the hold menu, in their own panel.
    if (vodCats.isNotEmpty()) {
        SettingsPanel("Hidden movie & show categories", foldAbout = "What you've hidden, to show again.", folded = foldLabel(vodCats.size, "hidden")) {
            for ((key, name) in vodCats) Action(name, if (key.startsWith("SERIES:")) "Hidden from TV Shows." else "Hidden from Movies.", value = "Show", ok = "Show again") { model.vod.unhide(key) }
        }
    }
}

private fun sport(league: League) = league.sport.title

@Composable
private fun Info(label: String, value: String) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp).heightIn(min = 28.dp), verticalAlignment = Alignment.CenterVertically) {
        Label(label, size = 15.sp, color = Theme.soft, modifier = Modifier.weight(1f))
        Label(value, size = 15.sp, weight = FontWeight.SemiBold, color = Theme.text)
    }
}

@Composable
private fun Toggle(title: String, detail: String?, on: Boolean, lock: Premium.Feature? = null, scores: Boolean = false, set: (Boolean) -> Unit) {
    Action(title, detail, switchOn = on, lock = lock, scores = scores) { set(!on) }   // 3.124: a real switch, not the word On / Off
}

/** 3.124 (Sunny): an on/off switch: orange-to-pink with a white knob when on, a grey track when off. */
@Composable
internal fun TvSwitch(on: Boolean, focused: Boolean) {
    val track = if (on) Modifier.background(androidx.compose.ui.graphics.Brush.horizontalGradient(listOf(Theme.accent, Theme.accentPink)), CircleShape)
        else if (focused) Modifier.background(androidx.compose.ui.graphics.Color(0xFF8B87A0), CircleShape)
        // 3.167: off has a clear outline (the grey track all but vanished on the dark rows).
        else Modifier.background(Theme.onAccent, CircleShape).border(1.5.dp, androidx.compose.ui.graphics.Color(0xFF8E87B5), CircleShape)
    Box(Modifier.size(44.dp, 24.dp).then(track).padding(3.dp), contentAlignment = if (on) Alignment.CenterEnd else Alignment.CenterStart) {
        Box(Modifier.size(18.dp).background(if (on || focused) androidx.compose.ui.graphics.Color.White else androidx.compose.ui.graphics.Color(0xFFC9C5E0), CircleShape))
    }
}

/**
 * One setting: its name and what it's set to. [detail] (and [choices], [note], [picture]) show in the side panel while
 * you're on it, or under the name on pages without one. [ok]: what the centre button does, when it isn't plain ("" = nothing).
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun Action(title: String, detail: String?, value: String? = null, destructive: Boolean = false,
                   modifier: Modifier = Modifier, lock: Premium.Feature? = null, switchOn: Boolean? = null, open: Boolean? = null,
                   picture: Premium.Feature? = null, scores: Boolean = false, choices: List<HelpChoice> = emptyList(),
                   note: String? = null, ok: String? = null, perform: () -> Unit) {
    // 3.110: a Premium feature that's locked shows its reason and a lock; pressing it opens the Premium panel.
    val locked = lock != null && Premium.locked(lock)
    val shownDetail = if (locked) "Available with Premium.\n${lock!!.why}" else detail
    val shownValue = if (locked) "Premium" else value
    val board = LocalHelp.current
    val help = Help(title, shownDetail, if (locked) null else note, if (locked) emptyList() else choices,
        if (locked) lock else picture, scores && !locked,
        when {
            locked -> "See plans"
            ok != null -> ok.ifEmpty { null }
            switchOn != null -> if (switchOn) "Turn off" else "Turn on"
            open != null -> if (open) "Close" else "Open"
            else -> if (value != null) "Change" else title
        })
    val panelHeader = LocalPanelHeader.current
    if (panelHeader != null && panelHeader.firstKey == null) panelHeader.firstKey = title
    val isFirstInPanel = panelHeader != null && panelHeader.firstKey == title
    // 3.141 (Sunny): the selector scrolls through the toggles. The row you land on is brought into view with some of the
    // rows above and below it (not just its own edge), so going down a list of toggles keeps the page moving with you.
    val rowBring = remember { BringIntoViewRequester() }
    val rowScope = rememberCoroutineScope()
    var rowHeight by remember { mutableStateOf(0) }
    val around = with(androidx.compose.ui.platform.LocalDensity.current) { 80.dp.toPx() }
    val shape = RoundedCornerShape(10.dp)
    TvButton(onClick = { if (locked) Premium.open(lock) else perform() },
        onFocus = {
            if (isFirstInPanel) panelHeader?.bring?.invoke()
            else rowScope.launch { runCatching { rowBring.bringIntoView(androidx.compose.ui.geometry.Rect(0f, -around, 1f, rowHeight + around)) } }
        },
        shape = shape, background = rowFill(),
        modifier = modifier.fillMaxWidth().onSizeChanged { rowHeight = it.height }.bringIntoViewRequester(rowBring)) { focused ->
        // Also after a press, so the panel follows the new value.
        if (focused && board != null) SideEffect { board.shown = help }
        Row(Modifier.fillMaxWidth().border(if (focused) 1.5.dp else 1.dp, if (focused) Theme.accent else rowEdge(), shape)
            .heightIn(min = 35.dp).padding(horizontal = 12.dp, vertical = 5.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Column(Modifier.weight(1f)) {
                Label(title, size = 16.sp, weight = FontWeight.Bold, maxLines = 2,
                    color = if (focused) Theme.bg else if (destructive) Theme.losing else Theme.text)
                if (board == null && shownDetail != null) Label(shownDetail, size = 14.sp, color = if (focused) Theme.bg.copy(alpha = 0.8f) else Theme.soft, maxLines = 3)
            }
            if (locked) Icon(Icons.Filled.Lock, null, tint = if (focused) Theme.bg else Theme.heading, modifier = Modifier.size(15.dp))
            if (shownValue != null) Label(shownValue, size = 15.sp, weight = FontWeight.Bold, color = if (focused) Theme.bg else Theme.heading)
            else if (switchOn != null) TvSwitch(switchOn, focused)
            if (open != null) Icon(Icons.Filled.ChevronRight, null, tint = if (focused) Theme.bg else Theme.soft,
                modifier = Modifier.size(20.dp).rotate(if (open) 90f else 0f))
        }
    }
}
