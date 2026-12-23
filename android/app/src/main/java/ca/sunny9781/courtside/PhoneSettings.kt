package ca.sunny9781.courtside

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Icon
import kotlinx.coroutines.launch
import java.text.DateFormat
import java.util.Date

private enum class PhoneSection(val title: String, val icon: ImageVector) {
    // 3.163 (Sunny): the TVs' order; General and Movies & Shows, which only phones have, follow Playback.
    /** 3.156 (Sunny): Premium and About on their own (Premium was under Account, About under General). TipoffTV only. */
    PREMIUM("Premium", Icons.Filled.WorkspacePremium),
    /** 3.161 (Sunny): scores, sports and leagues to show, Clutch Alert. */
    SPORTS("Sports", Icons.Filled.EmojiEvents),
    ACCOUNT("Account", Icons.Filled.AccountCircle), PLAYBACK("Playback", Icons.Filled.Slideshow),
    GENERAL("General", Icons.Filled.Tune), MOVIES("Movies & Shows", Icons.Filled.Movie), HIDDEN("Hide & Lock", Icons.Filled.VisibilityOff),
    TIPS("Tips", Icons.Filled.Lightbulb), ABOUT("About", Icons.Filled.Info),
    SCORES("Score sources", Icons.Filled.NetworkCheck), CHANGELOG("Changelog", Icons.Filled.AutoAwesome);

    val shown: Boolean get() = when (this) {
        CHANGELOG, SCORES -> !BuildConfig.PLAY
        PREMIUM -> Premium.enforcing
        ABOUT -> BuildConfig.PLAY
        else -> true
    }
}

/** Settings: the same sections as the TVs, switched with chips along the bottom so nothing needs long scrolling. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun PhoneSettings(model: AppModel) {
    var section by remember { mutableStateOf(PhoneSection.entries.firstOrNull { it.name == model.settingsSection && it.shown } ?: PhoneSection.entries.first { it.shown }) }
    Column(Modifier.fillMaxSize()) {
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)) {
            when (section) {
                PhoneSection.ACCOUNT -> AccountSection(model)
                PhoneSection.PREMIUM -> PremiumSection()
                PhoneSection.ABOUT -> AboutSection()
                PhoneSection.PLAYBACK -> PlaybackSettings(model)
                PhoneSection.SPORTS -> SportsSection(model)
                PhoneSection.GENERAL -> GeneralSection(model)
                PhoneSection.MOVIES -> MoviesSection(model)
                PhoneSection.HIDDEN -> HiddenSection(model)
                PhoneSection.TIPS -> TipsSection()
                PhoneSection.SCORES -> ScoreSourcesSection()
                PhoneSection.CHANGELOG -> ChangelogSection(model)
            }
        }
        Column(Modifier.fillMaxWidth().background(Theme.sidebar.copy(alpha = 0.96f)).padding(vertical = 8.dp)) {
            // 3.163: left to right in Sunny's order, starting at the left; the chosen one is always scrolled into view.
            LeadingRow {
                for (item in PhoneSection.entries.filter { it.shown && (it != PhoneSection.MOVIES || model.vod.available) }) {
                    val bring = remember { BringIntoViewRequester() }
                    if (section == item) LaunchedEffect(Unit) { bring.bringIntoView() }
                    TouchChip(section == item, Modifier.bringIntoViewRequester(bring), onClick = { section = item; model.settingsSection = item.name }) { color ->
                        Icon(item.icon, item.title, tint = color, modifier = Modifier.size(20.dp))
                        if (section == item) Label(item.title, size = 14.sp, weight = FontWeight.SemiBold, color = color)
                    }
                }
            }
        }
    }
}

@Composable
private fun Group(title: String?, footer: String? = null, folded: String? = null, content: @Composable ColumnScope.() -> Unit) {
    // 3.164 (Sunny): a long list starts folded; its heading (with a short count) opens and closes it.
    var open by remember(folded == null) { mutableStateOf(folded == null) }
    Column(Modifier.fillMaxWidth().padding(bottom = 10.dp)) {
        if (title != null && folded == null) Label(title.uppercase(), size = 12.sp, weight = FontWeight.SemiBold, color = Theme.muted,
            modifier = Modifier.padding(start = 14.dp, bottom = 6.dp))
        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(Theme.card)) {
            if (folded != null) Line(title.orEmpty(), folded, valueColor = Theme.accent, onClick = { open = !open }) {
                Icon(Icons.Filled.ChevronRight, if (open) "Close" else "Open", tint = Theme.muted, modifier = Modifier.size(18.dp).rotate(if (open) 90f else 0f))
            }
            if (open) {
                if (folded != null) Divider()
                content()
            }
        }
        if (footer != null && open) Label(footer, size = 12.sp, color = Theme.muted, maxLines = 5,
            modifier = Modifier.padding(start = 14.dp, end = 14.dp, top = 6.dp))
    }
}

@Composable
private fun Line(title: String, value: String? = null, detail: String? = null, color: Color = Theme.text,
                 valueColor: Color = Theme.muted, onClick: (() -> Unit)? = null, trailing: @Composable (() -> Unit)? = null) {
    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
        .padding(horizontal = 14.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Column(Modifier.weight(1f)) {
            Label(title, size = 15.sp, color = color, maxLines = 2)
            if (detail != null) Label(detail, size = 12.sp, color = Theme.muted, maxLines = 4)
        }
        if (value != null) Label(value, size = 15.sp, color = valueColor)
        trailing?.invoke()
    }
}

@Composable
private fun Divider() = Box(Modifier.padding(start = 14.dp).fillMaxWidth().height(1.dp).background(Theme.raised))

@Composable
private fun Toggle(title: String, on: Boolean, detail: String? = null, lock: Premium.Feature? = null, set: (Boolean) -> Unit) {
    // 3.110: a locked Premium feature shows its reason and a lock instead of the switch; tapping opens the Premium panel.
    if (lock != null && Premium.locked(lock)) { PremiumLine(title, lock); return }
    Line(title, detail = detail, onClick = { set(!on) }) { TouchSwitch(on, set) }
}

/** A Premium feature that's locked (3.110): its name, the short reason, a lock; tap to open the Premium panel. */
@Composable
private fun PremiumLine(title: String, lock: Premium.Feature, color: Color = Theme.text) {
    Line(title, detail = "Available with Premium. ${lock.why}", color = color, onClick = { Premium.open(lock) }) {
        Icon(Icons.Filled.Lock, "Premium", tint = Theme.accent, modifier = Modifier.size(18.dp))
    }
}

@Composable
fun TouchSwitch(on: Boolean, set: (Boolean) -> Unit) {
    androidx.compose.material3.Switch(checked = on, onCheckedChange = set,
        colors = androidx.compose.material3.SwitchDefaults.colors(
            checkedThumbColor = Color.White, checkedTrackColor = Theme.accent, checkedBorderColor = Theme.accent,
            uncheckedThumbColor = Theme.muted, uncheckedTrackColor = Theme.raised, uncheckedBorderColor = Theme.border))
}

/** A few choices side by side ("1 s  2 s  3 s  5 s"), the chosen one in orange. */
@Composable
private fun <T> Choice(title: String, options: List<Pair<T, String>>, value: T, set: (T) -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = 14.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Label(title, size = 15.sp, maxLines = 2, modifier = Modifier.weight(1f))
        for ((v, label) in options) {
            val on = v == value
            Box(Modifier.clip(RoundedCornerShape(8.dp)).background(if (on) Theme.accent else Theme.raised).clickable { set(v) }
                .padding(horizontal = 10.dp, vertical = 6.dp)) {
                Label(label, size = 13.sp, weight = FontWeight.SemiBold, color = if (on) Theme.onAccent else Theme.soft)
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun AccountSection(model: AppModel) {
    LaunchedEffect(Unit) { model.refreshAccount() }
    val a = model.account
    var confirm by remember { mutableStateOf(false) }
    val creds = model.credentials
    val m3u = creds?.isM3U == true
    // M3U playlists (2.96): the host only, never the whole address (it usually holds the login).
    // 3.6: each saved account in its own panel, the one that's on first (named, with its server).
    Group(creds?.let { "${it.title} · on" } ?: "Account", footer = if (creds?.isStalker == true) listOfNotNull(model.guideStatus, "Stalker portals don't report connections. Most allow one stream at a time.").joinToString("\n\n") else if (m3u) listOfNotNull(model.guideStatus, "M3U playlists don't report connections or an expiry date.").joinToString("\n\n") else null) {
        if (creds != null && creds.isStalker) {
            Line("Type", "Stalker portal")
            Divider()
            Line("Portal", creds.host)
            Divider()
            Line("MAC address", Stalker.maskedMac(creds.username))
            Divider()
            Line("Status", a?.status ?: "–")
            Divider()
            Line("Expires", a?.expires?.let { DateFormat.getDateInstance(DateFormat.LONG).format(Date(it * 1000)) } ?: "Not given")
            Divider()
        } else if (creds != null && m3u) {
            Line("Type", "M3U playlist")
            Divider()
            Line("Playlist", creds.host)
            Divider()
            Line("Guide address", if (creds.guide != null) "Set" else if (M3U.rememberedGuide(creds) != null) "From the playlist" else "None")
            Divider()
            Line("Status", a?.status ?: "–")
            Divider()
        } else {
            Line("Username", creds?.username ?: "")
            Divider()
            Line("Status", a?.status ?: "–")
            Divider()
            Line("Expires", a?.expires?.let { DateFormat.getDateInstance(DateFormat.LONG).format(Date(it * 1000)) } ?: "No expiry date")
            Divider()
            Line("Connections", a?.maxConnections?.let { "${a.activeConnections ?: 0} of $it in use" } ?: "–")
            Divider()
        }
        Line("Edit account", color = Theme.accent, onClick = { model.editingAccount = true })
        Divider()
        Line("Sign out", color = Theme.losing, onClick = { confirm = true })
    }
    // Saved accounts (2.91): only one is on at a time; switching one on turns the other off. Hold to remove.
    var removing by remember { mutableStateOf<Credentials?>(null) }
    model.accounts.filter { !it.sameAccount(model.credentials) }.forEach { acct ->
        Group(acct.title, footer = null) {
            Line(acct.kindName, acct.host)
            Divider()
            if (Premium.locked(Premium.Feature.ACCOUNTS)) PremiumLine("Switch to this account", Premium.Feature.ACCOUNTS, Theme.accent)
            else Line("Switch to this account", color = Theme.accent, onClick = { model.switchAccount(acct) })
            Divider()
            Line("Remove", color = Theme.losing, onClick = { removing = acct })
        }
    }
    Group(null, footer = "Only one account is on at a time.") {
        if (Premium.locked(Premium.Feature.ACCOUNTS)) PremiumLine("Add account", Premium.Feature.ACCOUNTS, Theme.accent)
        else Line("Add account", color = Theme.accent, onClick = { model.addingAccount = true })
    }
    removing?.let { acct -> androidx.compose.material3.AlertDialog(
        onDismissRequest = { removing = null },
        containerColor = Theme.card,
        title = { Label("Remove ${acct.title}?", size = 18.sp, weight = FontWeight.SemiBold) },
        text = { Label(if (acct.isStalker) "This Stalker portal login is removed from this phone." else if (acct.isM3U) "This playlist is removed from this phone." else "This login (${acct.host}) is removed from this phone.", size = 14.sp, color = Theme.muted, maxLines = 3) },
        confirmButton = {
            Box(Modifier.clip(RoundedCornerShape(8.dp)).clickable { removing = null; model.removeAccount(acct) }.padding(12.dp)) {
                Label("Remove", size = 15.sp, weight = FontWeight.Bold, color = Theme.losing)
            }
        },
        dismissButton = {
            Box(Modifier.clip(RoundedCornerShape(8.dp)).clickable { removing = null }.padding(12.dp)) {
                Label("Cancel", size = 15.sp, color = Theme.soft)
            }
        }) }
    if (confirm) androidx.compose.material3.AlertDialog(
        onDismissRequest = { confirm = false },
        containerColor = Theme.card,
        title = { Label("Sign out of ${BuildConfig.APP_NAME}?", size = 18.sp, weight = FontWeight.SemiBold) },
        text = { Label(if (model.accounts.size > 1) "This login is removed from this phone and your next saved account switches on." else "Your login is removed from this phone.", size = 14.sp, color = Theme.muted, maxLines = 3) },
        confirmButton = {
            Box(Modifier.clip(RoundedCornerShape(8.dp)).clickable { confirm = false; model.signOut() }.padding(12.dp)) {
                Label("Sign out", size = 15.sp, weight = FontWeight.Bold, color = Theme.losing)
            }
        },
        dismissButton = {
            Box(Modifier.clip(RoundedCornerShape(8.dp)).clickable { confirm = false }.padding(12.dp)) {
                Label("Cancel", size = 15.sp, color = Theme.soft)
            }
        })
}

/** 3.110: Premium status, plans, restore and manage (TipoffTV, only while the locks are on). 3.156: its own tab. */
@Composable
private fun PremiumSection() {
    Group("Premium", footer = if (Premium.owned) "Manage or cancel it in Google Play." else
        "Game feeds, multiview, several logins, folders, Clutch Alert and more.") {
        Line("${BuildConfig.APP_NAME} Premium", if (Premium.active) "On" else "See plans", color = Theme.accent, onClick = { Premium.open() })
    }
    // Every Premium feature with a picture of it (3.162, Sunny), without locks (3.164): plans are at the top, and tapping one opens them.
    Group("What Premium adds") {
        Premium.Feature.values().forEachIndexed { i, f ->
            if (i > 0) Divider()
            PremiumPicture(f, Modifier.padding(start = 14.dp, end = 14.dp, top = 14.dp).widthIn(max = 460.dp).fillMaxWidth()
                .clip(RoundedCornerShape(12.dp)).border(1.dp, Theme.border, RoundedCornerShape(12.dp)), after = i + 1)
            Line(f.title, detail = if (Premium.active) f.about else f.why, onClick = if (Premium.locked(f)) ({ Premium.open(f) }) else null)
        }
    }
}

@Composable
private fun AboutSection() {
    val context = LocalContext.current
    Group("About", footer = "TipoffTV is a media player only. It doesn't provide, host or sell any channels or content: it plays the source you sign in with, from a provider you already have.") {
        Line("Version", "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})")
        Divider()
        Line("Privacy policy", color = Theme.accent, onClick = { PlayInfo.open(context, "https://${PlayInfo.PRIVACY}") })
        Divider()
        Line("Support", PlayInfo.SUPPORT, color = Theme.accent, onClick = { PlayInfo.open(context, "mailto:${PlayInfo.SUPPORT}") })
    }
}

@Composable
private fun PlaybackSettings(model: AppModel) {
    val s = model.settings
    val context = LocalContext.current
    var castNote by remember { mutableStateOf<String?>(null) }
    Group("Chromecast", footer = castNote ?: when {
        Cast.disabled -> "Chromecast was turned off because it made ${BuildConfig.APP_NAME} close while starting."
        !Cast.ready -> "Chromecast needs Google Play services on this phone."
        else -> "Tap the Cast button on the player to play on a TV. The TV plays the provider's HLS version of the channel, and the phone's own player stops, so only one connection is used."
    }) {
        when {
            Cast.disabled -> Line("Turn Chromecast back on", color = Theme.accent, onClick = {
                Cast.enableAgain(context); castNote = "Chromecast comes back the next time ${BuildConfig.APP_NAME} opens."
            })
            Cast.connected -> Line("Casting to ${Cast.deviceName}", "Stop", valueColor = Theme.accent, onClick = { Cast.disconnect() })
            else -> Line(if (Cast.routes.isEmpty()) "No Chromecasts found on this Wi-Fi" else "${Cast.routes.size} found on this Wi-Fi",
                if (Cast.ready && Cast.routes.isNotEmpty()) "Connect" else null, valueColor = Theme.accent,
                onClick = if (Cast.ready && Cast.routes.isNotEmpty()) ({ PhoneUi.castPicker = true }) else null)
        }
    }
    if (Premium.locked(Premium.Feature.PAUSE)) Group("Pause and rewind live TV") { PremiumLine("Pause live TV", Premium.Feature.PAUSE) }
    else Group("Pause and rewind live TV", footer = TimeShiftWords.explain(TimeShift.choice) + (if (TimeShift.choice == TimeShift.OFF) "" else " " + TimeShift.roomLabel()) +
        " Changes start with the next channel you open.") {
        Choice("Pause live TV", listOf(TimeShift.OFF to "Off", TimeShift.PAUSE to "Pause", TimeShift.REWIND to "Rewind too"), TimeShift.choice) { TimeShift.choose(it) }
    }
    Group("Playback", footer = "Picking a channel opens it in the mini player first; tapping it again goes full screen. USA and Canada streams are tried first when switching. More buffer means fewer stalls but a longer delay behind live (takes effect the next time the app opens).") {
        Toggle("Switch to the next stream when one stalls", s.autoSwitch) { s.autoSwitch = it }
        Divider()
        // 3.40: multiview on phones and tablets.
        Toggle("Multiview (hold a game or channel: Watch alongside)", s.multiview, lock = Premium.Feature.MULTIVIEW) { s.multiview = it }
        Divider()
        Choice("Buffer", listOf(1000 to "1 s", 2000 to "2 s", 3000 to "3 s", 5000 to "5 s"), s.bufferMs) { s.bufferMs = it }
        Divider()
        Choice("Stream format", listOf(false to "TS", true to "HLS"), s.preferHls) { s.preferHls = it }
        Divider()
        // 3.162 (Sunny): moved here from Hidden.
        Toggle("Hide SD streams", s.hideSD, detail = "Most providers have HD versions of the same channels.", lock = Premium.Feature.SD) { s.hideSD = it }
        Divider()
        // 3.164 (Sunny): one switch for the player's panel and the game screen's columns.
        Toggle("Stats for nerds", s.statsForNerds, detail = "Shows how well a stream plays: speed, buffer, stalls and dropped frames on the player, and resolution, Mbps, fps, HDR and sound beside each feed on a game screen.",
            lock = Premium.Feature.STATS) { s.statsForNerds = it }
    }
}

/** 3.161 (Sunny): everything about sports in one place: scores, which sports and leagues show, and Clutch Alert. */
@Composable
private fun SportsSection(model: AppModel) {
    val s = model.settings
    // 3.165 (Sunny).
    Group("Games", footer = "On: Today and the next six days sit above the games. Off: only today.") {
        Toggle("Future days", s.futureDays) { model.setFutureDays(it) }
    }
    // 3.118 (Sunny); 3.156: "Hide scores" turned round. Free for everyone (3.164).
    Group("Scores", footer = "On: every game shows its score, updated each minute. Off: no scores anywhere, for watching later without spoilers. They aren't kept or saved: the app drops them as soon as the game list arrives. Clutch Alert still tells you a game is close, without the score.") {
        Toggle("Live scores", !s.hideScores) { model.setHideScores(!it) }
    }
    // 3.124 (Sunny).
    Group("Score colours", footer = "On: the leading team's score is green and the trailing team's red. Off: the leader is white and the other team grey, easier for colour-blind eyes.") {
        Toggle("Red and green scores", s.redGreenScores) { s.redGreenScores = it; Theme.redGreenScores = it }
    }
    SportsToShow(model)   // 3.162 (Sunny): above Clutch Alert
    ClutchSettings(model)
}

/** Every sport (heart = first on the Sports tab, switch = shown) and its leagues. */
@Composable
private fun SportsToShow(model: AppModel) {
    val s = model.settings
    if (Premium.locked(Premium.Feature.SPORTS)) {
        // Without Premium: what it's for, then anything already hidden or favourited, to undo (always free).
        Group("Sports and leagues") {
            PremiumLine(Premium.Feature.SPORTS.title, Premium.Feature.SPORTS)
            for (sport in Sport.entries.filter { it in s.favoriteSet }) {
                Divider()
                Line(sport.title, "Unfavourite", detail = "Favourite", valueColor = Theme.accent, onClick = { model.toggleFavoriteSport(sport) })
            }
            for (sport in Sport.entries.filter { it in s.hiddenSportSet }) {
                Divider()
                Line(sport.title, "Show", detail = "Hidden", valueColor = Theme.accent, onClick = { model.setSportHidden(sport, false) })
            }
            for (league in League.all.filter { it.id in s.hiddenLeagueSet && it.sport !in s.hiddenSportSet }) {
                Divider()
                Line(league.label, "Show", detail = "Hidden", valueColor = Theme.accent, onClick = { model.setLeagueHidden(league.id, false) })
            }
        }
        return
    }
    var openSport by remember { mutableStateOf<Sport?>(null) }
    Group("Sports to show", footer = "Tap a sport for its leagues. Switch one off to hide it; the heart keeps it first on the Sports tab.",
        folded = "${Sport.entries.count { it !in s.hiddenSportSet }} of ${Sport.entries.size} on") {
        Sport.entries.forEachIndexed { i, sport ->
            if (i > 0) Divider()
            val hidden = sport in s.hiddenSportSet
            val fav = sport in s.favoriteSet
            val leagues = sport.leagues
            Row(Modifier.fillMaxWidth().heightIn(min = 50.dp).padding(end = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(48.dp).clickable { model.toggleFavoriteSport(sport) }, contentAlignment = Alignment.Center) {
                    Icon(if (fav) Icons.Filled.Favorite else Icons.Filled.FavoriteBorder, if (fav) "Unfavourite" else "Favourite",
                        tint = if (fav) Theme.accent else Theme.muted, modifier = Modifier.size(20.dp))
                }
                Row(Modifier.weight(1f).heightIn(min = 50.dp).then(if (leagues.size > 1) Modifier.clickable {
                    openSport = if (openSport == sport) null else sport } else Modifier),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Icon(sport.icon, null, tint = Theme.accent, modifier = Modifier.size(20.dp))
                    Label(sport.title, size = 15.sp, modifier = Modifier.weight(1f, fill = false))
                    if (leagues.size > 1) Icon(Icons.Filled.ChevronRight, null, tint = Theme.muted,
                        modifier = Modifier.size(16.dp).rotate(if (openSport == sport) 90f else 0f))
                }
                TouchSwitch(!hidden) { model.setSportHidden(sport, !it) }
            }
            if (openSport == sport) for (league in leagues) {
                Row(Modifier.fillMaxWidth().heightIn(min = 46.dp).padding(start = 58.dp, end = 14.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    LeagueLogo(model, league, 22.dp)
                    Label(league.label, size = 14.sp, color = Theme.soft, modifier = Modifier.weight(1f))
                    TouchSwitch(league.id !in s.hiddenLeagueSet) { model.setLeagueHidden(league.id, !it) }
                }
            }
        }
    }
}

@Composable
private fun ClutchSettings(model: AppModel) {
    val s = model.settings
    val selected = Clutch.selectedLeagues(s.clutchLeagues)
    var choosing by remember { mutableStateOf(false) }
    Group("Clutch Alert", footer = "A banner while you watch when another game is close near the end. Tap Watch to switch. It watches the leagues you choose here; NBA and NFL are on to start with, and favourite sports don't change it.") {
        Toggle("Clutch Alert", s.clutchAlert, lock = Premium.Feature.CLUTCH) { s.clutchAlert = it }
        if (s.clutchAlert && !Premium.locked(Premium.Feature.CLUTCH)) {
            Divider()
            Line("Leagues Clutch Alert watches", if (choosing) "Close" else "${selected.size} chosen", valueColor = Theme.accent, onClick = { choosing = !choosing })
        }
    }
    if (s.clutchAlert && choosing) {
        for (sport in Clutch.supportedSports) {
            val leagues = Clutch.leagues(sport)
            if (leagues.isEmpty()) continue
            Group("Clutch Alert: ${sport.title}") {
                if (leagues.size > 1) {
                    val ids = leagues.map { it.id }.toSet()
                    Toggle("All ${sport.title}", ids.all { it in selected }) { on ->
                        val next = if (on) selected + ids else selected - ids
                        s.clutchLeagues = Clutch.encode(next)
                    }
                    Divider()
                }
                leagues.forEachIndexed { idx, league ->
                    if (idx > 0) Divider()
                    Toggle(league.label, league.id in selected) { on ->
                        val next = if (on) selected + league.id else selected - league.id
                        s.clutchLeagues = Clutch.encode(next)
                    }
                }
            }
        }
    }
}

@Composable
private fun GeneralSection(model: AppModel) {
    val s = model.settings
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    Group("Updates", footer = (model.updatedAt?.let {
        "Last downloaded ${DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).format(Date(it))}. "
    } ?: "") + "Channels and guide download at 3 PM, 9 PM, 3 AM and 9 AM. Scores update every minute.") {
        Line(when {
            model.refreshWaiting -> "Refreshes after this stream"
            model.loading || model.guideLoading -> "Refreshing…"
            else -> "Refresh now"
        }, color = Theme.accent, onClick = { model.refresh(force = true) })
        val ready = Updater.readyVersion
        val downloading = Updater.downloading
        // TipoffTV: Google Play installs the updates, so no update buttons.
        if (!BuildConfig.PLAY) Divider()
        when {
            BuildConfig.PLAY -> Unit
            downloading != null -> Line("Downloading $downloading", Updater.downloadProgress?.let { "${(it * 100).toInt()}%" })
            ready != null -> Line(if (Updater.opening) "Opening installer…" else "Install version $ready", detail = "Android's own screen asks you to confirm the install.",
                color = Theme.accent, onClick = { Updater.installNow(context) })
            else -> Line(if (Updater.checking) "Checking…" else "Check for updates", detail = Updater.status ?: Updater.message ?: "Courtside checks by itself every time it opens.",
                color = Theme.accent, onClick = { scope.launch { Updater.check(context, userInitiated = true) } })
        }
        // TipoffTV: the version is on the About tab.
        if (!BuildConfig.PLAY) {
            Divider()
            Line("Version", "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})")
        }
    }
    var logOpen by remember { mutableStateOf(false) }
    if (!BuildConfig.PLAY) Group(null, footer = "Streams opened and closed, downloads, and what the provider said was in use.") {
        Line("Connection log", onClick = { logOpen = !logOpen }) {
            Icon(Icons.Filled.ChevronRight, null, tint = Theme.muted, modifier = Modifier.size(16.dp).rotate(if (logOpen) 90f else 0f))
        }
        if (logOpen) Column(Modifier.padding(horizontal = 14.dp, vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            if (ConnLog.entries.isEmpty()) Label("Nothing yet.", size = 12.sp, color = Theme.muted)
            for (line in ConnLog.entries) Label(line, size = 12.sp, color = Theme.soft, maxLines = 3)
        }
    }
    val crash = remember { runCatching { java.io.File(context.filesDir, "crash-last.txt").readText() }.getOrNull() }
    if (crash != null) Group("Last crash") {
        Label(crash.lines().take(6).joinToString("\n"), size = 11.sp, color = Theme.muted, maxLines = 6, modifier = Modifier.padding(14.dp))
    }
}

/** 3.99: tests each score source with the VPN off and on. 3.102: one small table. */
@Composable
private fun ScoreSourcesSection() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val running = SourceCheck.running
    Group("Score sources", footer = "Set your VPN, then run the matching test. No backup feed exists for NFL.") {
        Line("Test with VPN off", value = if (running == "off") "Testing…" else null, color = Theme.accent,
            onClick = { scope.launch { SourceCheck.run(context, "off") } })
        Divider()
        Line("Test with VPN on", value = if (running == "on") "Testing…" else null, color = Theme.accent,
            onClick = { scope.launch { SourceCheck.run(context, "on") } })
    }
    Group(null) {
        Column(Modifier.padding(horizontal = 14.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(Modifier.fillMaxWidth()) {
                Label("", size = 12.sp, modifier = Modifier.weight(1f))
                Label("VPN off", size = 12.sp, weight = FontWeight.SemiBold, color = Theme.muted, modifier = Modifier.weight(1.1f))
                Label("VPN on", size = 12.sp, weight = FontWeight.SemiBold, color = Theme.muted, modifier = Modifier.weight(1.1f))
            }
            for ((id, name) in SourceCheck.rows) {
                Row(Modifier.fillMaxWidth()) {
                    Label(name, size = 14.sp, weight = FontWeight.SemiBold, color = Theme.text, maxLines = 2, modifier = Modifier.weight(1f))
                    for (vpn in listOf("off", "on")) {
                        val ok = SourceCheck.result(id, vpn)?.ok
                        Label(SourceCheck.cell(id, vpn), size = 13.sp, color = when (ok) { null -> Theme.muted; true -> Theme.text; else -> Theme.losing },
                            maxLines = 2, modifier = Modifier.weight(1.1f))
                    }
                }
            }
        }
    }
}

/** Movies & Shows (3.1): the tab itself, Continue watching and the saved lists. */
@Composable
private fun MoviesSection(model: AppModel) {
    val s = model.settings
    Group("Movies & Shows", footer = "Where you stopped in each film and episode stays on this device. The lists are kept for a day.") {
        Toggle("Show the Movies and TV Shows tabs", s.vodTab) { s.vodTab = it }
        Divider()
        var cleared by remember { mutableStateOf(false) }
        Line(if (cleared) "Cleared" else "Clear Continue watching", color = Theme.accent, onClick = { model.vod.progress.clear(); cleared = true })
        Divider()
        Line("Refresh the lists now", color = Theme.accent, onClick = { model.vod.clearCache() })
    }
}

/** The parental PIN, SD streams, and the hidden Live TV, movie and TV show categories and channels. */
@Composable
private fun HiddenSection(model: AppModel) {
    val s = model.settings
    // 3.157 (Sunny): the PIN locks channels; turning it off, or changing it, asks for it (0000 until changed).
    var pinStep by remember { mutableStateOf<PinStep?>(null) }
    ParentalPinFlow(model, pinStep) { pinStep = it }
    Group("Parental PIN", footer = "Channels and categories you lock ask for a PIN to open. Press and hold one in Live TV, Movies or TV Shows and choose Lock with PIN. Any with 18+ in the name start out locked.") {
        Toggle("Parental PIN", s.pinLock, lock = Premium.Feature.PIN) { if (it) model.setPinLock(true) else pinStep = PinStep.TURN_OFF }
        if (s.pinLock) {
            Divider()
            Line("Change PIN", "Change", detail = if (s.parentalPin == "0000") "It's 0000 until you change it." else null, valueColor = Theme.accent, onClick = { pinStep = PinStep.CHECK_OLD })
        }
    }
    val locked = model.lockedList()
    if (locked.isNotEmpty()) Group("Locked with PIN", footer = "Tap one to unlock it.", folded = foldLabel(locked.size, "locked")) {
        locked.forEachIndexed { i, (key, name) ->
            if (i > 0) Divider()
            Line(name, "Unlock", valueColor = Theme.accent, onClick = { model.unlockFromList(key, name) })
        }
    }
    val cats = model.hiddenCategoryNames()
    val chans = model.hiddenChannelNames()
    Group("Categories and channels", footer = "Tap one to show it again.", folded = foldLabel(cats.size + chans.size, "hidden")) {
        if (cats.isEmpty() && chans.isEmpty()) Line("Nothing hidden.", color = Theme.muted)
        var first = true
        for ((id, name) in cats) {
            if (!first) Divider(); first = false
            Line(name, "Show", valueColor = Theme.accent, onClick = { model.setCategoryHidden(id, false) })
        }
        for ((id, name) in chans) {
            if (!first) Divider(); first = false
            Line(name, "Show", valueColor = Theme.accent, onClick = { model.setChannelHidden(id, false) })
        }
    }
    // 3.10: Movies and TV Shows categories hidden with press and hold.
    val vodCats = model.vod.hidden.entries.sortedBy { it.value.lowercase() }
    if (vodCats.isNotEmpty()) Group("Movie and TV show categories", footer = "Tap one to show it again.", folded = foldLabel(vodCats.size, "hidden")) {
        vodCats.forEachIndexed { i, (key, name) ->
            if (i > 0) Divider()
            Line(name, "Show", valueColor = Theme.accent, onClick = { model.vod.unhide(key) })
        }
    }
}

/** Shortcuts and gestures that aren't obvious, by screen. */
@Composable
private fun TipsSection() {
    for (group in Tips.phone(isTablet())) {
        Group(group.title) {
            group.tips.forEachIndexed { i, tip ->
                if (i > 0) Divider()
                Line(tip.how, detail = tip.what)
            }
        }
    }
}

@Composable
private fun ChangelogSection(model: AppModel) {
    var openIds by remember { mutableStateOf(model.whatsNew.take(1).map { it.version + it.time }.toSet()) }
    Group("Changelog") {
        model.whatsNew.forEachIndexed { i, r ->
            if (i > 0) Divider()
            val key = r.version + r.time
            val open = key in openIds
            Column(Modifier.fillMaxWidth().clickable { openIds = if (open) openIds - key else openIds + key }
                .padding(horizontal = 14.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Column(Modifier.weight(1f)) {
                        Label(r.title.ifEmpty { if (r.changes.size == 1) "1 change" else "${r.changes.size} changes" }, size = 15.sp,
                            weight = FontWeight.SemiBold, maxLines = 2)
                        Label(if (i == 0) "Latest · ${r.label}" else r.label, size = 12.sp, color = Theme.muted)
                    }
                    Icon(Icons.Filled.ChevronRight, null, tint = Theme.muted, modifier = Modifier.size(16.dp).rotate(if (open) 90f else 0f))
                }
                if (open) for (c in r.changes) Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Box(Modifier.padding(top = 6.dp).size(6.dp).clip(RoundedCornerShape(3.dp)).background(Theme.accent))
                    Label(c, size = 13.sp, color = Theme.soft, maxLines = 10)
                }
            }
        }
    }
}
