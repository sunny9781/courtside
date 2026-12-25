import SwiftUI

/// Settings (3.167, Sunny picked it from mockups): sections down the left, a short list of settings in the middle, and one
/// large explanation on the right of whichever setting you're on. Tips, Score sources and Changelog use the whole width.
struct TVSettingsView: View {
    @Environment(AppModel.self) var model
    @Environment(\.backdropActive) private var backdrop   // 3.96: redraw panels when the transparent player turns on/off
    @EnvironmentObject var nav: TVNav
    @AppStorage(Prefs.clutchAlert) private var clutchAlert = true
    @AppStorage(Prefs.clutchLeagues) private var clutchLeaguesRaw = "nba,nfl"
    /// 3.64: the parental PIN question showing, if any.
    @State private var pinStep: PinStep?
    @AppStorage(Prefs.backdropBrowse) private var backdropBrowse = true
    @AppStorage(Prefs.matchFrameRate) private var matchFrameRate = false
    @AppStorage(Prefs.openLastChannel) private var openLastChannel = true
    @AppStorage(Prefs.statsForNerds) private var statsForNerds = true
    @AppStorage(Prefs.hdrPlayerFor4K) private var hdrPlayerFor4K = true
    @AppStorage(Prefs.guideGrouped) private var grouped = true
    @AppStorage(Prefs.hideSD) private var hideSD = true
    @AppStorage(Prefs.hideScores) private var hideScores = false
    @AppStorage(Prefs.redGreenScores) private var redGreenScores = true
    @AppStorage(Prefs.futureDays) private var futureDays = true
    @AppStorage(Prefs.bufferMs) private var bufferMs = 2000
    @AppStorage(Prefs.hiddenSports) private var hiddenSports = ""
    @AppStorage(Prefs.hiddenLeagues) private var hiddenLeagues = ""
    @AppStorage(Prefs.refreshHours) private var refreshHours = 6
    @AppStorage(Prefs.multiview) private var multiview = true
    @AppStorage(Prefs.multiviewSelect) private var multiviewSelect = "big"
    /// Remembered while you're on other tabs, so coming back lands on the section you were in.
    private var section: Section { Section(rawValue: nav.settingsSection) ?? .sports }
    @State private var confirmSignOut = false
    /// What the panel on the right says; rows fill it in when they get focus.
    @State private var help = TVHelpBoard()
    /// 3.161: Clutch Alert's own list of leagues, and one sport's leagues, folded away until asked for.
    @State private var choosingClutch = false
    @State private var openSport: Sport?
    /// Long lists you unfolded (3.164, Sunny), by heading.
    @State private var unfolded: Set<String> = []
    @State private var editingAccount = false
    @State private var addingAccount = false
    /// The saved account whose Remove was clicked once (3.34): a second click removes it.
    @State private var removingAccount: String?
    @ObservedObject private var vod = VodStore.shared
    /// Updates open in What's new (the newest starts open).
    @State private var openReleases: Set<String> = Set(Changelog.forThisApp.prefix(1).map(\.id))

    @ObservedObject private var sourceCheck = SourceCheck.shared

    enum Section: String, CaseIterable, Identifiable {
        // 3.163 (Sunny): the same order on every app.
        /// 3.161 (Sunny): scores, the sports and leagues to show, and Clutch Alert (it had this tab to itself).
        case sports = "Sports"
        /// Saved accounts and Channels & Guide refresh.
        case account = "Account"
        /// How streams play: background player, multiview, frame rate, SD streams, buffer.
        case playback = "Playback"
        /// The parental PIN, and hidden categories and channels, to show them again.
        case hidden = "Hide & Lock"
        /// Shortcuts that aren't obvious (hold Play/Pause, scrubbing the EPG…).
        case tips = "Tips"
        /// 3.99: tests ESPN and the official score feeds with the VPN off and on.
        case scores = "Score sources"
        case changelog = "Changelog"

        var id: String { rawValue }

        /// What the side panel says while you're still on the menu (nil: a page that uses the whole width).
        var about: String? {
            switch self {
            case .sports: return "Scores, the sports and leagues you see, and Clutch Alert."
            case .account: return "Your logins, and refreshing channels and the guide."
            case .playback: return "Multiview, and how the picture plays."
            case .hidden: return "Lock channels with a PIN, and bring back what you've hidden."
            case .tips, .scores, .changelog: return nil
            }
        }

        var symbol: String {
            switch self {
            case .playback: return "play.circle"
            case .sports: return "trophy.fill"
            case .hidden: return "eye.slash"
            case .tips: return "lightbulb"
            case .scores: return "network"
            case .account: return "person.crop.circle"
            case .changelog: return "sparkles"
            }
        }
    }

    /// 3.156 (Sunny): "Live scores" is the old Hide scores switch turned round (the pref still says "hide").
    private var liveScores: Binding<Bool> { Binding(get: { !hideScores }, set: { hideScores = !$0 }) }

    var body: some View {
        let _ = backdrop
        HStack(alignment: .top, spacing: 28) {
            // Built like the left column on Home and the EPG (same list, spacing and insets), so the three screens
            // line up when you switch tabs. 3.77: its own view with 250ms settle delay so fast scrolling never
            // redraws the right-hand settings pane on every row.
            TVSettingsSidebar(section: section)
                // As wide as the corner player only while it sits under the list.
                .frame(width: model.pinned != nil && !model.backdropSession ? TVLayout.sidebar : 400)
                .padding(.bottom, model.pinned != nil && !model.backdropSession ? TVLayout.playerWidth * 9 / 16 + TVLayout.margin : TVLayout.margin)
                .focusSection()

            VStack(alignment: .leading, spacing: 0) {
                Text(tr(section.rawValue))
                    .font(.system(size: 56, weight: .heavy))
                    .foregroundStyle(Theme.text)
                    .frame(height: 84)
                    .padding(.leading, 12)
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 8) {
                        content
                    }
                    .padding(.horizontal, 12)   // room for the focused row's edge
                    .padding(.top, 6)
                    .padding(.bottom, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                // Stops cleanly above the now-playing bar (3.72).
                .contentMargins(.bottom, TVLayout.margin, for: .scrollContent)
                // Use the full width: no Apple TV side insets on top of our own small margin.
                .ignoresSafeArea(.container, edges: .horizontal)
                .focusSection()
            }
            .environment(section.about == nil ? nil : help)

            if let about = section.about {
                TVHelpPanel(board: help, title: section.rawValue, about: about, liveScores: !hideScores, redGreen: redGreenScores)
                    .frame(width: 500)
                    .padding(.top, 90)
            }
        }
        // Back on the menu: the panel is about the section again.
        .onChange(of: nav.sideFocused) { if nav.sideFocused { help.shown = nil } }
        .padding(.trailing, 80)   // 3.124 (Sunny): the panels used to run to the screen's right edge
        .confirmationDialog("Sign out of TipoffTV?", isPresented: $confirmSignOut) {
            Button("Sign out", role: .destructive) { model.signOut() }
            Button("Cancel", role: .cancel) {}
        }
        .fullScreenCover(isPresented: $editingAccount) {
            TVLoginView(editing: model.credentials) { editingAccount = false }
                .environment(model)
                .background(TVPageBackground())
        }
        .fullScreenCover(isPresented: $addingAccount) {
            TVLoginView(adding: true) { addingAccount = false }
                .environment(model)
                .background(TVPageBackground())
        }
        .parentalPin($pinStep) { model.lock.turn(false) }
    }

    @ViewBuilder
    private var content: some View {
        switch section {
        case .account:
            // 3.34 (as Android 3.7): each saved account in its own panel. The one that's on comes first with its
            // details, Edit and Sign out; the others (only one is on at a time, 2.91) with Switch and Remove.
            if let creds = model.credentials {
                accountPanel(creds, on: true) {
                    if creds.isStalker {
                        // 3.44: only part of the MAC shows (it's the login).
                        info("MAC address", Stalker.maskedMac(creds.username))
                        info("Status", model.account?.status ?? "–")
                        info("Expires", model.account?.expires?.formatted(date: .long, time: .omitted) ?? "No expiry date")
                        Text("Stalker portals don't report connections. Most allow one stream at a time.")
                            .font(.system(size: 28))
                            .foregroundStyle(Theme.soft)
                            .padding(.horizontal, 24)
                    } else if creds.isM3U {
                        // Only the host: playlist and guide addresses often contain a login.
                        info("Guide", creds.guide != nil ? "Set" : M3U.rememberedGuide(for: creds) != nil ? "From the playlist" : "None")
                        info("Status", model.account?.status ?? "–")
                        Text("M3U playlists don't report connections or an expiry date.")
                            .font(.system(size: 28))
                            .foregroundStyle(Theme.soft)
                            .padding(.horizontal, 24)
                    } else {
                        info("Status", model.account?.status ?? "–")
                        info("Expires", model.account?.expires?.formatted(date: .long, time: .omitted) ?? "No expiry date")
                        info("Connections", connections)
                    }
                    action("Edit account", detail: creds.isStalker ? "Change the portal address or MAC address."
                                                : creds.isM3U ? "Change the playlist or guide address."
                                                                : "Change the server, username or password.") { editingAccount = true }
                    action("Sign out", detail: model.accounts.count > 1 ? "Removes this account; your next saved account switches on." : nil,
                           destructive: true) { confirmSignOut = true }
                }
                // The connection count is fetched fresh each time you open Account.
                .task { await model.refreshAccount() }
            }
            ForEach(model.accounts.filter { !$0.sameAccount(as: model.credentials) }) { acct in
                accountPanel(acct, on: false) {
                    action("Switch to this account", detail: "Turns this account on and the one above off. Channels and the guide load again.") {
                        Task { await model.switchAccount(to: acct) }
                    }
                    action(removingAccount == acct.id ? "Click again to remove" : "Remove",
                           detail: removingAccount == acct.id ? "Forgets this account on this TV." : nil, destructive: true) {
                        if removingAccount == acct.id { removingAccount = nil; model.removeAccount(acct) } else { removingAccount = acct.id }
                    }
                }
            }
            action("Add account", detail: "Save another Xtream Codes login, M3U playlist or Stalker portal. Only one account is on at a time.") { addingAccount = true }
                .padding(.bottom, 14)
            settingsPanel("Channels and guide") {
                action("Refresh now", detail: (model.savedAt.map { tr("Last downloaded \($0.formatted(date: .abbreviated, time: .shortened)).") + "\n" } ?? "")
                           + tr("Channels update automatically every 6 hours, and the TV guide updates as needed."),
                       value: model.refreshWaiting ? "After this stream" : (model.downloadingChannels || model.guideDownloading ? "Refreshing…" : nil)) {
                    Task { await model.refresh(force: true) }
                }
            }

        case .hidden:
            let cats = model.hiddenCategoryNames
            let chans = model.hiddenChannelNames
            let films = vod.hidden.sorted { NaturalOrder.less($0.value.lowercased(), $1.value.lowercased()) }
            settingsPanel("Parental controls") {
                // 3.157 (Sunny): the PIN locks channels.
                toggle("Parental PIN", detail: "Channels and categories you lock ask for a PIN to open.\nHold select on one in Live TV, Movies or TV Shows and choose Lock with PIN. Any with 18+ in the name start out locked.", pinLock)
                if model.lock.on {
                    action("Change PIN", detail: "It's 0000 until you change it.", value: "Change") { pinStep = .checkOld }
                }
            }
            if !model.lockedList.isEmpty {
                settingsPanel("Locked with PIN", about: "What asks for your PIN to open.", folded: SettingsFold.label(model.lockedList.count, "locked")) {
                    ForEach(model.lockedList, id: \.key) { item in
                        action(item.name, detail: "Asks for your PIN to open.", ok: "Unlock", value: "Unlock") { model.unlockFromList(item.key, item.name) }
                    }
                }
            }
            if cats.isEmpty && chans.isEmpty && films.isEmpty {
                Text("Nothing is hidden. Hold the select button on a category or channel in Live TV and choose Hide. Sports and leagues are in Settings › Sports.")
                    .font(.system(size: 30))
                    .foregroundStyle(Theme.soft)
                    .padding(.horizontal, 22)
            } else {
                if !cats.isEmpty {
                    settingsPanel("Hidden categories", about: "What you've hidden, to show again.", folded: SettingsFold.label(cats.count, "hidden")) {
                        ForEach(cats, id: \.id) { item in
                            action(item.name, detail: "Hidden, with every channel in it.", ok: "Show again", value: "Show") { model.setCategoryHidden(item.id, false) }
                        }
                    }
                }
                if !chans.isEmpty {
                    settingsPanel("Hidden channels", about: "What you've hidden, to show again.", folded: SettingsFold.label(chans.count, "hidden")) {
                        ForEach(chans, id: \.id) { item in
                            action(item.name, detail: "Hidden from Live TV and game screens.", ok: "Show again", value: "Show") { model.setChannelHidden(item.id, false) }
                        }
                    }
                }
                if !films.isEmpty {
                    settingsPanel("Hidden movie & show categories", about: "What you've hidden, to show again.", folded: SettingsFold.label(films.count, "hidden")) {
                        ForEach(films, id: \.key) { item in
                            action(item.value, detail: item.key.hasPrefix("SERIES:") ? "Hidden from TV Shows." : "Hidden from Movies.", ok: "Show again", value: "Show") { vod.unhide(item.key) }
                        }
                    }
                }
            }

        case .playback:
            settingsPanel("Language") { LanguagePicker() }
            settingsPanel("While you browse") {
                toggle("Background player",
                       detail: "On: the game keeps playing full size behind the menus.\nOff: it plays in the corner.\nHold Play/Pause in full screen to switch to the other one.",
                       Binding(get: { backdropBrowse }, set: { backdropBrowse = $0; if model.pinned != nil { model.backdropSession = $0 } }))
            }
            settingsPanel("Live TV") {
                toggle("Open on last channel",
                       detail: "Opening the app goes straight back to the channel you watched last, in full screen. Not the next day: the day turns over at 5 AM.",
                       $openLastChannel)
                toggle("Multiview",
                       detail: "Watch up to four streams at once.\nHold select on a stream or a game and choose Watch alongside, then Add stream for more. Each needs a free connection.",
                       $multiview)
                if multiview {
                    action("Select in multiview", detail: "What pressing select on a tile does. Either way, only one tile plays sound.",
                           value: multiviewSelect == "sound" ? "Move sound" : "Make big",
                           choices: [.init(name: "Make big", about: "The tile grows and plays the sound", picked: multiviewSelect != "sound"),
                                     .init(name: "Move sound", about: "The tiles stay the same size", picked: multiviewSelect == "sound")]) {
                        multiviewSelect = multiviewSelect == "sound" ? "big" : "sound"
                    }
                }
            }
            settingsPanel("Picture") {
                toggle("Match frame rate",
                       detail: !DisplayMatcher.available
                           ? "Not available on this Apple TV's version of tvOS."
                           : (DisplayMatcher.systemAllows
                              ? "Switches your TV between 50 and 60 fps for smoother sports motion. Turn off to avoid brief black screens when switching frame rates."
                              : "Also turn on Settings › Video and Audio › Match Content › Match Frame Rate on the Apple TV."),
                       $matchFrameRate)
                // 3.162 (Sunny): moved here from Hidden.
                toggle("Hide SD streams", detail: "Leaves out low-quality copies. Most providers have HD versions of the same channels.", $hideSD)
                if PlaybackController.hasHDRPlayer {
                    toggle("HDR playback",
                           detail: "Plays HDR channels in true HDR on supported TVs (with automatic fallback if a stream won't open). Turn off to keep everything in standard range with no HDR screen flicker.",
                           $hdrPlayerFor4K)
                }
            }
            settingsPanel("Advanced") {
                toggle("Stats for nerds",
                       detail: "Shows how well a stream plays.\nFull screen: speed, buffer, stalls and dropped frames, with the centre button.\nGame screens: resolution, Mbps, fps, HDR and sound beside each feed.",
                       $statsForNerds)
                action("Buffer", detail: "More buffer means fewer stalls but a longer delay behind live.",
                       value: "\(bufferMs / 1000) s",
                       choices: [1000, 2000, 3000, 5000].map { .init(name: "\($0 / 1000) s", about: nil, picked: $0 == bufferMs) }) {
                    bufferMs = next(after: bufferMs, in: [1000, 2000, 3000, 5000])
                }
            }

        case .scores:
            // 3.99: tests each score source with the VPN off and on (one row per group, off and on side by side).
            settingsPanel("Score sources") {
                action("Test with VPN off", detail: "Set your VPN, then run the matching test. No backup feed exists for NFL.",
                       value: sourceCheck.running == "off" ? "Testing…" : nil) { Task { await sourceCheck.run(vpn: "off") } }
                action("Test with VPN on", detail: nil,
                       value: sourceCheck.running == "on" ? "Testing…" : nil) { Task { await sourceCheck.run(vpn: "on") } }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 0) {
                        Text("").frame(width: 260, alignment: .leading)
                        Text("VPN off").frame(width: 300, alignment: .leading)
                        Text("VPN on").frame(width: 300, alignment: .leading)
                    }
                    .font(.system(size: 28, weight: .bold)).foregroundStyle(Theme.soft)
                    ForEach(SourceCheck.rows, id: \.id) { row in
                        HStack(spacing: 0) {
                            Text(tr(row.name)).font(.system(size: 29, weight: .semibold)).foregroundStyle(Theme.text)
                                .frame(width: 260, alignment: .leading)
                            ForEach(["off", "on"], id: \.self) { vpn in
                                let ok = sourceCheck.isOK(row.id, vpn: vpn)
                                Text(tr(sourceCheck.cell(row.id, vpn: vpn))).font(.system(size: 29).monospacedDigit())
                                    .foregroundStyle(ok == nil ? Theme.muted : (ok! ? Theme.text : Theme.danger))
                                    .frame(width: 300, alignment: .leading)
                            }
                        }
                    }
                }
                .padding(.horizontal, 22).padding(.vertical, 8)
            }

        case .sports:
            settingsPanel("Games") {
                // 3.165 (Sunny).
                toggle("Future days", detail: "Shows Today and the next six days above the games.\nTurn off for only today, with one less row to move past.", $futureDays)
                    .onChange(of: futureDays) { if !futureDays { model.showDay(0) } }
            }
            settingsPanel("Scores") {
                // 3.118 (Sunny).
                toggle("Live scores", detail: "Every game shows its score, updated each minute.\nTurn off to watch later without spoilers: scores aren't kept or saved. Clutch Alert still tells you a game is close, without the score.", scores: true, liveScores)
                    .onChange(of: hideScores) { model.hideScoresChanged() }
                // 3.124 (Sunny).
                toggle("Red and green scores", detail: "On: green for the leading team, red for the other.\nOff: white for the leader and grey for the other, easier for colour-blind eyes.", scores: true, $redGreenScores)
            }
            sportsToShow   // 3.162 (Sunny): above Clutch Alert
            clutchSection

        case .tips:
            // One panel per screen, like the Mac. Each panel takes focus as a whole (no action), so the remote
            // scrolls a panel at a time instead of line by line (Sunny 3.37).
            ForEach(Tips.forThisApp) { group in
                Button {} label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr(group.title))
                            .font(Theme.display(36))
                            .foregroundStyle(Theme.heading)
                            .padding(.horizontal, 22)
                            .padding(.top, 8)
                            .padding(.bottom, 6)
                        ForEach(group.tips, id: \.self) { tip in
                            TVTipRow(tip: tip).padding(.horizontal, 22)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(TVTipPanelStyle())
                .padding(.bottom, 18)
            }
        case .changelog:
            settingsPanel("Version") {
                info("Current version", "\(version) · TipoffTV (unlocked)")
                Text("To update, double-click \"Update Apple TV and iPhone\" in the shortcuts folder on your Mac (at least weekly).")
                    .font(.system(size: 28))
                    .foregroundStyle(Theme.soft)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 6)
            }
            ForEach(Array(Changelog.forThisApp.enumerated()), id: \.element.id) { index, release in
                Button {
                    if openReleases.contains(release.id) { openReleases.remove(release.id) } else { openReleases.insert(release.id) }
                } label: {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 16) {
                            Image(systemName: openReleases.contains(release.id) ? "chevron.down" : "chevron.right")
                                .font(.system(size: 23, weight: .semibold))
                                .frame(width: 24)
                            Text(tr(release.heading)).font(.system(size: 29, weight: .semibold))
                            Spacer()
                            Text(tr(index == 0 ? "Latest · \(release.dateLabel)" : release.dateLabel))
                                .font(.system(size: 26)).opacity(0.8)
                        }
                        if openReleases.contains(release.id) {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(release.changes, id: \.self) { change in
                                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                                        Text("•")
                                        Text(tr(change.text)).fixedSize(horizontal: false, vertical: true)
                                    }
                                    .font(.system(size: 28))
                                    .opacity(0.85)
                                }
                            }
                            .padding(.leading, 40)
                        }
                    }
                }
                .buttonStyle(TVRowButtonStyle())
            }
        }
    }

    // MARK: Rows

    /// One saved account's panel (3.34, as Android): its name, type and server, On/Off, then what goes with it.
    private func accountPanel<Content: View>(_ acct: XtreamCredentials, on: Bool, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr(acct.title)).font(.system(size: 36, weight: .bold)).foregroundStyle(Theme.text)
                    Text("\(acct.kindName) · \(acct.host)").font(.system(size: 28)).foregroundStyle(Theme.soft)
                }
                .lineLimit(1)
                Spacer()
                TVSwitch(on: on)   // 3.124
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .background(RoundedRectangle(cornerRadius: 20).fill(TVSettingLook.fill))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(on ? Theme.accent : TVSettingLook.edge, lineWidth: on ? 3 : 2))
            content()
        }
        .padding(.bottom, 14)
        .focusSection()
    }

    /// 3.161 (Sunny): a switch for every sport, then the leagues of the sports that have several.
    @ViewBuilder
    private var sportsToShow: some View {
        let hidden = Sport.hidden(hiddenSports)
        let hiddenIds = League.hidden(hiddenLeagues)
        settingsPanel("Sports to show", about: "Pick which sports are on the Sports tab. To favourite one, hold select on it there.", folded: "\(Sport.allCases.count - hidden.count) of \(Sport.allCases.count) on") {
            ForEach(Sport.allCases) { sport in
                toggle(sport.rawValue,
                       detail: "Turn off to take \(sport.rawValue) off the Sports tab. Nothing is fetched or matched for it.",
                       Binding(
                        get: { !Sport.hidden(hiddenSports).contains(sport) },
                        set: { show in
                            var set = Sport.hidden(hiddenSports)
                            if show { set.remove(sport) } else { set.insert(sport) }
                            hiddenSports = Sport.allCases.filter { set.contains($0) }.map(\.rawValue).joined(separator: ",")
                            model.sportsChanged()
                        }
                       ))
            }
        }
        let several = Sport.allCases.filter { !hidden.contains($0) && $0.leagues.count > 1 }
        let listed = several.flatMap(\.leagues)
        settingsPanel("Leagues to show", about: "Pick which leagues you see, sport by sport.", folded: "\(listed.filter { !hiddenIds.contains($0.id) }.count) of \(listed.count) on") {
            ForEach(several) { sport in
                let count = sport.leagues.count
                let off = sport.leagues.filter { hiddenIds.contains($0.id) }.count
                action("\(sport.rawValue) leagues", detail: "Pick which \(sport.rawValue) leagues you see.", value: off == 0 ? "All \(count)" : "\(count - off) of \(count)",
                       open: openSport == sport) {
                    openSport = openSport == sport ? nil : sport
                }
                if openSport == sport {
                    ForEach(sport.leagues) { league in
                        toggle(league.name, detail: "Turn off to hide this league's games.", Binding(
                            get: { !League.hidden(hiddenLeagues).contains(league.id) },
                            set: { show in
                                var set = League.hidden(hiddenLeagues)
                                if show { set.remove(league.id) } else { set.insert(league.id) }
                                hiddenLeagues = League.all.filter { set.contains($0.id) }.map(\.id).joined(separator: ",")
                                model.sportsChanged()
                            }
                        ))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var clutchSection: some View {
        let selected = Clutch.selectedLeagues(from: clutchLeaguesRaw)
        settingsPanel("Clutch Alert") {
            toggle("Clutch Alert",
                   detail: "A small banner while you watch, when another game is close near the end. Press select in full screen to switch to it.\nIt watches the leagues you choose here, not your favourite sports.",
                   $clutchAlert)
            if clutchAlert {
                action("Leagues to watch", detail: "The leagues Clutch Alert looks at. NBA and NFL are on to start with.", value: "\(selected.count) chosen", open: choosingClutch) { choosingClutch.toggle() }
            }
        }
        if clutchAlert && choosingClutch {
            ForEach(Clutch.supportedSports) { sport in
                let leagues = Clutch.leagues(for: sport)
                if !leagues.isEmpty {
                    settingsPanel("Clutch Alert: \(sport.rawValue)") {
                        if leagues.count > 1 {
                            let ids = Set(leagues.map(\.id))
                            toggle("All \(sport.rawValue)",
                                   detail: "Watch every \(sport.rawValue.lowercased()) league below for close finishes.",
                                   Binding(
                                    get: { ids.isSubset(of: selected) },
                                    set: { on in
                                        var next = selected
                                        if on { next.formUnion(ids) } else { next.subtract(ids) }
                                        clutchLeaguesRaw = Clutch.encode(next)
                                    }
                                   ))
                        }
                        ForEach(leagues) { league in
                            toggle(league.name,
                                   detail: "Clutch Alert tells you when one of its games gets close.",
                                   Binding(
                                    get: { selected.contains(league.id) },
                                    set: { on in
                                        var next = selected
                                        if on { next.insert(league.id) } else { next.remove(league.id) }
                                        clutchLeaguesRaw = Clutch.encode(next)
                                    }
                                   ))
                        }
                    }
                }
            }
        }
    }

    /// 3.167: a clear orange heading, then every setting on its own brighter row (outline only over live video, as before).
    /// `folded`: a short count beside the heading of a long list, which then starts folded (3.164).
    private func settingsPanel<Content: View>(_ title: String, about: String? = nil, folded: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let folded {
                let open = unfolded.contains(title)
                Button { unfolded.formSymmetricDifference([title]) } label: {
                    TVSettingRow(help: TVHelp(title: title, text: about, ok: open ? "Close" : "Open"), value: folded, open: open)
                }
                .buttonStyle(TVSettingRowStyle())
            } else {
                Text(tr(title))
                    .font(.system(size: 29, weight: .bold))
                    .foregroundStyle(Theme.heading)
                    .padding(.leading, 4)
            }
            if folded == nil || unfolded.contains(title) { content() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 12)
        .focusSection()
    }

    private func info(_ label: String, _ value: String) -> some View {
        HStack {
            Text(tr(label)).foregroundStyle(Theme.soft)
            Spacer()
            Text(tr(value)).fontWeight(.semibold).foregroundStyle(Theme.text)
        }
        .font(.system(size: 30))
        .padding(.horizontal, 24)
        .frame(minHeight: 56)
    }

    /// 3.157: Settings › Hide & Lock › Parental PIN; turning it off asks for the PIN.
    private var pinLock: Binding<Bool> {
        Binding(get: { model.lock.on }, set: { on in
            if on { model.lock.turn(true) } else { pinStep = .turnOff }
        })
    }

    private func toggle(_ title: String, detail: String?, scores: Bool = false, _ value: Binding<Bool>) -> some View {
        Button {
            value.wrappedValue.toggle()
        } label: {
            TVSettingRow(help: TVHelp(title: title, text: detail, scores: scores, ok: value.wrappedValue ? "Turn off" : "Turn on"),
                         switchOn: value.wrappedValue)   // 3.124: a real switch
        }
        .buttonStyle(TVSettingRowStyle())
    }

    private func action(_ title: String, detail: String?, ok: String? = nil, value: String? = nil, destructive: Bool = false,
                        choices: [TVHelp.Choice] = [], open: Bool? = nil,
                        perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            TVSettingRow(help: TVHelp(title: title, text: detail, choices: choices, ok: ok ?? open.map { $0 ? "Close" : "Open" } ?? (value != nil ? "Change" : title)),
                         value: value, destructive: destructive, open: open)
        }
        .buttonStyle(TVSettingRowStyle())
    }

    // MARK: Helpers

    private var connections: String {
        guard let max = model.account?.maxConnections else { return "–" }
        return "\(model.account?.activeConnections ?? 0) of \(max) in use"
    }

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return "\(v) (\(b))"
    }

    private func next(after value: Int, in list: [Int]) -> Int {
        guard let i = list.firstIndex(of: value) else { return list[0] }
        return list[(i + 1) % list.count]
    }
}

/// A tip in Settings › Tips: what to press on the left, what it does beside it (the Mac's two columns).
struct TVTipRow: View {
    let tip: Tips.Tip

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 28) {
            Text(tr(tip.how))
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Theme.text)
                .frame(width: 400, alignment: .leading)
            Text(tr(tip.what))
                .font(.system(size: 28))
                .foregroundStyle(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 12)
    }
}

/// A Tips panel: the card lifts and gets an orange edge when focused (the text stays as it is, easy to read).
struct TVTipPanelStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Panel(configuration: configuration) }

    private struct Panel: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var focused
        @Environment(\.backdropActive) private var backdrop   // 3.96: redraw when the transparent player turns on/off

        var body: some View {
            let _ = backdrop
            let fill = Theme.backdropActive ? (focused ? Color.white.opacity(0.08) : Color.clear) : (focused ? Theme.cardFocused : Theme.settingRow)
            let stroke = focused ? Theme.accent : (Theme.backdropActive ? Color.white.opacity(0.24) : Color.clear)
            configuration.label
                .background(RoundedRectangle(cornerRadius: 20).fill(fill))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(stroke, lineWidth: focused ? 3 : 2))
        }
    }
}

/// What the panel beside the list says about the setting you're on (3.167). `ok`: what the select button does.
struct TVHelp: Equatable {
    struct Choice: Hashable { let name: String; let about: String?; let picked: Bool }
    let title: String
    let text: String?
    var choices: [Choice] = []
    /// Shows the sample score card, drawn with the score settings as they are now.
    var scores = false
    var ok: String?
}

/// Filled in by the row that has focus; only the side panel reads it, so moving never redraws the list.
@Observable
final class TVHelpBoard { var shown: TVHelp? }

/// The Settings rows' colours: outline only over live video, a brighter solid row otherwise.
private enum TVSettingLook {
    static var fill: Color { Theme.backdropActive ? .clear : Theme.settingRow }
    static var edge: Color { Theme.backdropActive ? Color.white.opacity(0.24) : Theme.settingEdge }
}

struct TVHelpPanel: View {
    let board: TVHelpBoard
    let title: String
    let about: String
    let liveScores: Bool
    let redGreen: Bool
    @Environment(\.backdropActive) private var backdrop

    var body: some View {
        let _ = backdrop
        let h = board.shown ?? TVHelp(title: title, text: about)
        VStack(alignment: .leading, spacing: 22) {
            if h.scores { sample }
            Text(tr(h.title)).font(.system(size: 46, weight: .heavy)).foregroundStyle(Theme.text)
            if let text = h.text {
                ForEach(Array(text.split(separator: "\n").enumerated()), id: \.offset) { _, line in
                    Text(tr(String(line))).font(.system(size: 30)).foregroundStyle(Theme.soft)
                }
            }
            if !h.choices.isEmpty {
                VStack(spacing: 12) { ForEach(h.choices, id: \.self) { choice($0) } }
            }
            if let ok = h.ok {
                HStack(spacing: 16) {
                    Image(systemName: "button.programmable").font(.system(size: 30, weight: .bold))
                    Text(tr(ok)).font(.system(size: 30, weight: .semibold))
                }
                .foregroundStyle(Theme.text)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(32)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 28).fill(TVSettingLook.fill))
        .overlay(RoundedRectangle(cornerRadius: 28).strokeBorder(TVSettingLook.edge, lineWidth: 2))
    }

    private func choice(_ c: TVHelp.Choice) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr(c.name)).font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.text)
                if let about = c.about { Text(tr(about)).font(.system(size: 28)).foregroundStyle(Theme.soft) }
            }
            Spacer()
            if c.picked { Image(systemName: "checkmark.circle.fill").font(.system(size: 34)).foregroundStyle(Theme.heading) }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.onAccent.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(c.picked ? Theme.accent : TVSettingLook.edge, lineWidth: c.picked ? 3 : 2))
    }

    /// An invented game, as the two score settings would show it.
    private var sample: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("LIVE · 3rd").font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.heading)
            team("Coastal", "14", redGreen ? Theme.winning : Theme.text)
            team("Prairie", "10", redGreen ? Theme.losing : Theme.trailing)
        }
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.onAccent.opacity(0.6)))
    }

    private func team(_ name: String, _ score: String, _ color: Color) -> some View {
        HStack {
            Text(tr(name)).foregroundStyle(Theme.text)
            Spacer()
            if liveScores { Text(tr(score)).foregroundStyle(color) }
        }
        .font(.system(size: 32, weight: .bold))
    }
}

/// A setting's row: solid and brighter than the page, white with an orange edge when focused.
struct TVSettingRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration) }

    private struct Row: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var focused
        @Environment(\.backdropActive) private var backdrop

        var body: some View {
            let _ = backdrop
            configuration.label
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, minHeight: 70, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 18).fill(focused ? Theme.text : TVSettingLook.fill))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(focused ? Theme.accent : TVSettingLook.edge, lineWidth: focused ? 3 : 2))
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
        }
    }
}

/// A setting: its name and what it's set to. What it does shows in the side panel, or under the name on pages without one.
struct TVSettingRow: View {
    @Environment(\.isFocused) private var focused
    @Environment(TVHelpBoard.self) private var board: TVHelpBoard?
    let help: TVHelp
    var value: String?
    var destructive = false
    /// 3.124: an on/off setting draws a switch instead of the word On or Off.
    var switchOn: Bool? = nil
    /// 3.164: a foldable list's heading: whether it's open.
    var open: Bool? = nil

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr(help.title))
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(focused ? Theme.bg : (destructive ? Theme.danger : Theme.text))
                    .lineLimit(2)
                if board == nil, let detail = help.text {
                    Text(tr(detail)).font(.system(size: 28))
                        .foregroundStyle(focused ? Theme.bg.opacity(0.8) : Theme.soft)
                }
            }
            Spacer(minLength: 0)
            if let value {
                Text(tr(value))
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(focused ? Theme.bg : Theme.heading)
                    .lineLimit(1)
                    .fixedSize()
            }
            if let switchOn { TVSwitch(on: switchOn, focused: focused) }
            if let open {
                Image(systemName: open ? "chevron.down" : "chevron.right")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(focused ? Theme.bg : Theme.soft)
            }
        }
        .padding(.vertical, 8)
        .onChange(of: focused, initial: true) { if focused { board?.shown = help } }
        // After a press, the panel follows the new value.
        .onChange(of: help) { if focused { board?.shown = help } }
    }
}

/// 3.124 (Sunny): an on/off switch for Settings rows: orange-to-pink with a white knob when on, a grey track when off.
struct TVSwitch: View {
    let on: Bool
    var focused = false

    var body: some View {
        ZStack(alignment: on ? .trailing : .leading) {
            Capsule()
                .fill(on ? AnyShapeStyle(LinearGradient(colors: [Theme.accent, Theme.accentPink], startPoint: .leading, endPoint: .trailing))
                         : AnyShapeStyle(focused ? Color(hex: 0x8B87A0) : Theme.onAccent))
                // 3.167: off has a clear outline (the grey track all but vanished on the dark rows).
                .overlay(Capsule().strokeBorder(on || focused ? Color.clear : Color(hex: 0x8E87B5), lineWidth: 3))
            Circle()
                .fill(on ? Color.white : (focused ? Color.white : Color(hex: 0xC9C5E0)))
                .padding(8)
        }
        .frame(width: 88, height: 48)
        .animation(.easeOut(duration: 0.15), value: on)
        .accessibilityLabel(on ? "On" : "Off")
    }
}

/// 3.77: Settings left sidebar isolated in its own view with a 250ms settle delay (like Android's rememberSettle),
/// so swiping quickly through Settings sections never redraws the right-hand settings pane until you stop or press Right.
private struct TVSettingsSidebar: View {
    @EnvironmentObject var nav: TVNav
    let section: TVSettingsView.Section
    @FocusState private var focusedSection: TVSettingsView.Section?
    @State private var pendingSection: Task<Void, Never>?
    @State private var waitingSection: TVSettingsView.Section?

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Settings")
                    .font(.system(size: 38, weight: .bold)).foregroundStyle(Theme.text)
                    .padding(.leading, 22).frame(height: 56)
                ForEach(TVSettingsView.Section.allCases) { item in
                    Button {
                        pendingSection?.cancel()
                        waitingSection = nil
                        if nav.settingsSection != item.rawValue { nav.settingsSection = item.rawValue }
                    } label: {
                        HStack(spacing: 18) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 29))
                                .frame(width: 40)
                            Text(tr(item.rawValue))
                                .font(.system(size: 32, weight: section == item ? .bold : .medium))
                            Spacer()
                        }
                    }
                    .buttonStyle(TVRowButtonStyle(selected: section == item))
                    .focused($focusedSection, equals: item)
                }
            }
            .padding(.vertical, 12)
        }
        .ignoresSafeArea(.container, edges: .horizontal)
        .defaultFocus($focusedSection, section, priority: .userInitiated)
        .onChange(of: focusedSection) {
            nav.sideFocused = focusedSection != nil
            pendingSection?.cancel()
            guard let focusedSection else {
                if let waitingSection, nav.settingsSection != waitingSection.rawValue {
                    nav.settingsSection = waitingSection.rawValue
                }
                waitingSection = nil
                return
            }
            guard focusedSection.rawValue != nav.settingsSection else { waitingSection = nil; return }
            waitingSection = focusedSection
            pendingSection = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                waitingSection = nil
                if nav.settingsSection != focusedSection.rawValue { nav.settingsSection = focusedSection.rawValue }
            }
        }
        .onChange(of: nav.sideRequest) { focusedSection = section }
        .onDisappear { pendingSection?.cancel(); nav.sideFocused = false }
    }
}
