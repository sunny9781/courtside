import SwiftUI

struct IOSSettingsView: View {
    @Environment(AppModel.self) var model
    @AppStorage(Prefs.autoSwitch) private var autoSwitch = false
    @AppStorage(Prefs.clutchAlert) private var clutchAlert = true
    @AppStorage(Prefs.clutchLeagues) private var clutchLeaguesRaw = "nba,nfl"
    /// 3.64: the parental PIN question showing, if any.
    @State private var pinStep: PinStep?
    @AppStorage(Prefs.statsForNerds) private var statsForNerds = true
    @AppStorage(Prefs.hideSD) private var hideSD = true
    @AppStorage(Prefs.hideScores) private var hideScores = false
    @AppStorage(Prefs.redGreenScores) private var redGreenScores = true
    @AppStorage(Prefs.futureDays) private var futureDays = true
    @AppStorage(Prefs.guidePreview) private var guidePreview = true
    @AppStorage(Prefs.bufferMs) private var bufferMs = 2000
    @AppStorage(Prefs.multiview) private var multiview = true
    @AppStorage(Prefs.hiddenSports) private var hiddenSports = ""
    @AppStorage(Prefs.hiddenLeagues) private var hiddenLeagues = ""
    @AppStorage(Prefs.favoriteSports) private var favoriteSports = ""
    @AppStorage(Prefs.sportOrder) private var sportOrderPref = ""
    @AppStorage(Prefs.refreshHours) private var refreshHours = 6
    @AppStorage(Prefs.guideGrouped) private var grouped = true
    /// Updates open in What's new: only the newest to start with.
    @State private var openReleases: Set<String> = Set(Changelog.forThisApp.prefix(1).map(\.id))
    @State private var confirmSignOut = false
    @State private var castNote: String?
    @State private var editingAccount = false
    @State private var addingAccount = false
    @State private var removing: XtreamCredentials?
    @ObservedObject private var vod = VodStore.shared
    @AppStorage(Prefs.vodTab) private var vodTab = true
    @State private var clearedProgress = false
    /// 3.161: Clutch Alert's own list of leagues, folded away until asked for.
    @State private var choosingClutch = false
    /// Long lists you unfolded (3.164, Sunny), by heading.
    @State private var unfolded: Set<String> = []
    /// The section showing; the bar at the bottom switches it (like Home's sports), so nothing needs long scrolling.
    /// (`-settingsTab "Sports"` at launch opens that one, for screenshots.)
    @State private var section = SettingsSection(rawValue: UserDefaults.standard.string(forKey: "settingsTab") ?? "") ?? .sports
    @State private var barWidth: CGFloat = 390

    enum SettingsSection: String, CaseIterable, Identifiable {
        // The same sections as on the TVs, in the same order (3.163, Sunny); General follows Playback.
        case sports = "Sports", account = "Account", playback = "Playback", general = "General", hidden = "Hide & Lock", tips = "Tips", scores = "Score sources", changelog = "Changelog"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .account: return "person.crop.circle"
            case .playback: return "play.rectangle"
            case .sports: return "trophy.fill"
            case .general: return "slider.horizontal.3"
            case .hidden: return "eye.slash"
            case .tips: return "lightbulb"
            case .scores: return "network"
            case .changelog: return "sparkles"
            }
        }
    }

    /// 3.157: Settings › Hide & Lock › Parental PIN; turning it off asks for the PIN.
    private var pinLock: Binding<Bool> {
        Binding(get: { model.lock.on }, set: { on in
            if on { model.lock.turn(true) } else { pinStep = .turnOff }
        })
    }

    /// 3.156 (Sunny): "Live scores" is the old Hide scores switch turned round (the pref still says "hide").
    private var liveScores: Binding<Bool> { Binding(get: { !hideScores }, set: { hideScores = !$0 }) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                if section == .account {
                // 3.34 (as Android 3.7): each saved account in its own group. The one that's on comes first with its
                // details, Edit and Sign out; the others (only one is on at a time, 2.91) with Switch and Remove.
                if let creds = model.credentials {
                Section {
                    if creds.isStalker {
                        // 3.44: a Stalker portal. Only part of the MAC shows (it's the login).
                        LabeledContent("MAC address", value: Stalker.maskedMac(creds.username))
                        LabeledContent("Status", value: model.account?.status ?? "–")
                        LabeledContent("Expires", value: model.account?.expires?.formatted(date: .long, time: .omitted) ?? "No expiry date")
                    } else if creds.isM3U {
                        // 2.96: an M3U playlist. Only the host shows: its addresses often contain a login.
                        LabeledContent("Guide", value: guideState(creds))
                        LabeledContent("Status", value: model.account?.status ?? "–")
                    } else {
                        LabeledContent("Status", value: model.account?.status ?? "–")
                        LabeledContent("Expires", value: model.account?.expires?.formatted(date: .long, time: .omitted) ?? "No expiry date")
                        LabeledContent("Connections", value: connections)
                    }
                    Button("Edit account") { editingAccount = true }
                    Button("Sign out", role: .destructive) { confirmSignOut = true }
                } header: {
                    accountHeader(creds, on: true)
                } footer: {
                    if creds.isStalker {
                        Text("Stalker portals don't report connections. Most allow one stream at a time.")
                    } else if creds.isM3U {
                        Text("M3U playlists don't report connections or an expiry date.")
                    }
                }
                }
                ForEach(model.accounts.filter { !$0.sameAccount(as: model.credentials) }) { acct in
                    Section {
                        Button("Switch to this account") { Task { await model.switchAccount(to: acct) } }
                            .disabled(model.switchingAccount)
                        Button("Remove", role: .destructive) { removing = acct }
                    } header: {
                        accountHeader(acct, on: false)
                    }
                }
                Section {
                    Button("Add account") { addingAccount = true }
                } footer: {
                    Text("Save another Xtream Codes login, M3U playlist or Stalker portal. Only one account is on at a time.")
                }
                }

                if section == .playback {
                Section(tr("Language")) { LanguagePicker() }
                Section {
                    Toggle("Switch to the next stream when one stalls", isOn: $autoSwitch)
                    Toggle("Hide SD streams", isOn: $hideSD)   // 3.162 (Sunny): moved here from Hidden
                    Toggle("Stats for nerds", isOn: $statsForNerds)
                    Toggle("Watch alongside (multiview)", isOn: $multiview)
                    if UserDefaults.standard.bool(forKey: CastManager.disabledKey) {
                        Button("Turn Chromecast back on") {
                            CastManager.enableAgain()
                            castNote = "Chromecast comes back the next time TipoffTV opens."
                        }
                        Text(tr(castNote ?? "Chromecast was turned off because it made TipoffTV close while starting."))
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                    }
                    Picker("Buffer", selection: $bufferMs) {
                        Text("1 s").tag(1000)
                        Text("2 s").tag(2000)
                        Text("3 s").tag(3000)
                        Text("5 s").tag(5000)
                    }
                } header: {
                    Text("Playback")
                } footer: {
                    Text("USA and Canada streams are tried first when switching. More buffer means fewer stalls but a longer delay behind live. Watch alongside: press and hold a stream, a live game or a Live TV channel while something plays, for two streams one under the other; Add in multiview adds up to four.")
                }

                }

                if section == .sports {
                // 3.165 (Sunny).
                Section {
                    Toggle("Future days", isOn: $futureDays)
                        .onChange(of: futureDays) { if !futureDays { model.showDay(0) } }
                } header: {
                    Text("Games")
                } footer: {
                    Text("Tabs for the next six days above the scores on Sports, with their start times. Off: only today's games.")
                }
                // 3.118 (Sunny).
                Section {
                    Toggle("Live scores", isOn: liveScores)
                        .onChange(of: hideScores) { model.hideScoresChanged() }
                    // 3.124 (Sunny).
                    Toggle("Red and green scores", isOn: $redGreenScores)
                } header: {
                    Text("Scores")
                } footer: {
                    Text("On: every game shows its score, updated each minute. Off: no scores anywhere, for watching later without spoilers. They aren't kept or saved: the app drops them as soon as the game list arrives. Clutch Alert still tells you a game is close, without the score. Red and green scores: green for the team ahead, red for the team behind; off, they're white and grey (easier for colour-blind eyes).")
                }

                // 3.162 (Sunny): above Clutch Alert.
                Section {
                    foldHeading("Sports to show", "\(Sport.allCases.count - Sport.hidden(hiddenSports).count) of \(Sport.allCases.count) on")
                    if unfolded.contains("Sports to show") {
                        ForEach(Sport.ordered(sportOrderPref)) { sport in
                            sportRow(sport)
                        }
                    }
                } footer: {
                    if unfolded.contains("Sports to show") { Text("Tap a sport for its leagues. Switch one off to hide it; the heart keeps it first on the Sports tab.") }
                }

                let selected = Clutch.selectedLeagues(from: clutchLeaguesRaw)
                Section {
                    Toggle("Clutch Alert", isOn: $clutchAlert)
                    if clutchAlert {
                        Button { choosingClutch.toggle() } label: {
                            LabeledContent("Leagues Clutch Alert watches") { Text(tr(choosingClutch ? "Close" : "\(selected.count) chosen")).foregroundStyle(.tint) }
                        }
                        .foregroundStyle(Theme.text)
                    }
                } header: {
                    Text("Clutch Alert")
                } footer: {
                    Text("A banner while you watch when another game is close near the end. Tap Watch to switch. It watches the leagues you choose here; NBA and NFL are on to start with, and favourite sports don't change it.")
                }
                if clutchAlert && choosingClutch {
                    ForEach(Clutch.supportedSports) { sport in
                        let leagues = Clutch.leagues(for: sport)
                        if !leagues.isEmpty {
                            Section("Clutch Alert: \(sport.rawValue)") {
                                if leagues.count > 1 {
                                    let ids = Set(leagues.map(\.id))
                                    Toggle("All \(sport.rawValue)", isOn: Binding(
                                        get: { ids.isSubset(of: selected) },
                                        set: { on in
                                            var next = selected
                                            if on { next.formUnion(ids) } else { next.subtract(ids) }
                                            clutchLeaguesRaw = Clutch.encode(next)
                                        }
                                    ))
                                }
                                ForEach(leagues) { league in
                                    Toggle(tr(league.name), isOn: Binding(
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

                if section == .hidden {
                // 3.157 (Sunny): the PIN locks channels.
                Section {
                    Toggle("Parental PIN", isOn: pinLock)
                    if model.lock.on { Button("Change PIN") { pinStep = .checkOld } }
                } footer: {
                    Text("Channels and categories you lock ask for a PIN to open. Press and hold one in Live TV, Movies or TV Shows and choose Lock with PIN. Any with 18+ in the name start out locked. The PIN is 0000 until you change it.")
                }
                if !model.lockedList.isEmpty {
                    foldSection("Locked with PIN", SettingsFold.label(model.lockedList.count, "locked")) {
                        ForEach(model.lockedList, id: \.key) { item in
                            Button { model.unlockFromList(item.key, item.name) } label: {
                                LabeledContent(item.name) { Text("Unlock").foregroundStyle(.tint) }
                            }
                        }
                    }
                }

                // Categories and channels hidden in the EPG.
                let cats = model.hiddenCategoryNames
                let chans = model.hiddenChannelNames
                foldSection("Categories and channels", SettingsFold.label(cats.count + chans.count, "hidden"), footer: "Tap one to show it again.") {
                    if cats.isEmpty && chans.isEmpty {
                        Text("Nothing hidden.").foregroundStyle(.secondary)
                    }
                    ForEach(cats, id: \.id) { item in
                        Button { model.setCategoryHidden(item.id, false) } label: {
                            LabeledContent(item.name) { Text("Show").foregroundStyle(.tint) }
                        }
                    }
                    ForEach(chans, id: \.id) { item in
                        Button { model.setChannelHidden(item.id, false) } label: {
                            LabeledContent(item.name) { Text("Show").foregroundStyle(.tint) }
                        }
                    }
                }
                if !vod.hidden.isEmpty {
                    foldSection("Movie and TV show categories", SettingsFold.label(vod.hidden.count, "hidden")) {
                        ForEach(vod.hidden.sorted { NaturalOrder.less($0.value.lowercased(), $1.value.lowercased()) }, id: \.key) { item in
                            Button { vod.unhide(item.key) } label: {
                                LabeledContent(item.value) { Text("Show").foregroundStyle(.tint) }
                            }
                        }
                    }
                }

                }

                if section == .general {
                Section {
                    Text("Channels and guide download at 3 PM, 9 PM, 3 AM and 9 AM (after the stream, if one is playing).")
                        .font(.footnote)
                        .foregroundStyle(Theme.soft)
                    Button(tr(model.downloadingChannels ? "Downloading…" : "Refresh now")) {
                        Task { await model.refresh(force: true) }
                    }
                    .disabled(model.downloadingChannels)
                    LabeledContent("TipoffTV (unlocked)", value: version)
                } header: {
                    Text("Updates")
                } footer: {
                    if let saved = model.savedAt {
                        Text("Channels and guide last downloaded \(saved.formatted(date: .abbreviated, time: .shortened)). Scores update every minute.")
                    }
                }
                // 3.35: Movies & Shows.
                Section {
                    Toggle("Show Movies and TV Shows", isOn: $vodTab)
                    Button(tr(clearedProgress ? "Cleared" : "Clear Continue watching")) {
                        vod.clearProgress(); clearedProgress = true
                    }
                    Button("Refresh the movie and series lists") { vod.clearCache() }
                } header: {
                    Text("Movies & Shows")
                } footer: {
                    Text("Your provider's films and series, in two tabs of their own (only when your account has them). The lists are kept for a day.")
                }
                IOSConnectionLogSection()

                }

                if section == .scores {
                    IOSScoreSourcesSection()
                }

                if section == .tips {
                    ForEach(Tips.forThisApp) { group in
                        Section(tr(group.title)) {
                            ForEach(group.tips, id: \.self) { tip in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(tr(tip.how)).font(.subheadline.weight(.semibold))
                                    Text(tr(tip.what)).font(.subheadline).foregroundStyle(Theme.soft)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }

                if section == .changelog {
                Section("Changelog") {
                    ForEach(Array(Changelog.forThisApp.enumerated()), id: \.element.id) { index, release in
                        DisclosureGroup(isExpanded: Binding(
                            get: { openReleases.contains(release.id) },
                            set: { isOpen in
                                if isOpen { openReleases.insert(release.id) } else { openReleases.remove(release.id) }
                            })) {
                            ForEach(release.changes, id: \.self) { change in
                                Label {
                                    Text(tr(change.text)).font(.subheadline).foregroundStyle(Theme.soft)
                                } icon: {
                                    Circle().fill(Theme.accent).frame(width: 6, height: 6)
                                }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tr(release.heading)).font(.subheadline.weight(.semibold))
                                Text(tr(index == 0 ? "Latest · \(release.dateLabel)" : release.dateLabel))
                                    .font(.caption).foregroundStyle(Theme.muted)
                            }
                        }
                    }
                }
                }
                }
                .listRowBackground(Theme.card)
            }
            .arenaForm()
            .safeAreaInset(edge: .bottom, spacing: 0) { sectionBar }
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog("Sign out of TipoffTV?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) { model.signOut() }
            } message: {
                if model.accounts.count > 1 { Text("This login is removed and your next saved account switches on.") }
            }
            .confirmationDialog("Remove this account?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible, presenting: removing) { acct in
                Button("Remove", role: .destructive) { model.removeAccount(acct) }
            } message: { acct in
                Text("\(acct.title) (\(acct.kindName)) is forgotten on this device.")
            }
            .sheet(isPresented: $editingAccount) {
                IOSLoginView(editing: model.credentials) { editingAccount = false }
                    .environment(model)
            }
            .sheet(isPresented: $addingAccount) {
                IOSLoginView(adding: true) { addingAccount = false }
                    .environment(model)
            }
            .parentalPin($pinStep) { model.lock.turn(false) }
        }
    }

    /// The sections as chips along the bottom, centred (they scroll from the left if they ever overflow; 3.163: left to right).
    private var sectionBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SettingsSection.allCases) { item in
                    IOSChip(selected: section == item, action: { section = item }) {
                        HStack(spacing: 6) {
                            // A fixed-size box keeps every icon centred, whatever its shape.
                            Image(systemName: item.symbol).frame(width: 22, height: 22)
                            if section == item { Text(tr(item.rawValue)) }
                        }
                        .frame(minHeight: 30)
                    }
                    .accessibilityLabel(item.rawValue)
                }
            }
            .padding(.horizontal)
            .frame(minWidth: barWidth, alignment: .center)
        }
        .defaultScrollAnchor(.leading)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { barWidth = $0 }
    }

    /// A long list's heading (3.164, Sunny): its name and a short count; tapping folds or unfolds the rows under it.
    private func foldHeading(_ title: String, _ count: String) -> some View {
        let open = unfolded.contains(title)
        return Button { withAnimation { unfolded.formSymmetricDifference([title]) } } label: {
            HStack(spacing: 10) {
                Text(tr(title)).foregroundStyle(Theme.text)
                Spacer()
                Text(tr(count)).foregroundStyle(Theme.accent)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Theme.muted)
                    .rotationEffect(.degrees(open ? 90 : 0))
            }
        }
        .accessibilityHint(open ? "Closes the list" : "Opens the list")
    }

    /// A list that folds when `folded` gives its count, else a plain section with the title above it.
    @ViewBuilder
    private func foldSection<Content: View>(_ title: String, _ folded: String?, footer: String? = nil,
                                            @ViewBuilder content: () -> Content) -> some View {
        let open = folded == nil || unfolded.contains(title)
        Section {
            if let folded { foldHeading(title, folded) }
            if open { content() }
        } header: {
            if folded == nil { Text(tr(title)) }
        } footer: {
            if open, let footer { Text(tr(footer)) }
        }
    }

    private func sportRow(_ sport: Sport) -> some View {
        let hidden = Sport.hidden(hiddenSports).contains(sport)
        let favorite = favorites.contains(sport)
        return HStack {
            Button {
                toggleFavorite(sport)
            } label: {
                Image(systemName: favorite ? "heart.fill" : "heart")
                    .foregroundStyle(favorite ? Theme.accent : Theme.muted)
            }
            .buttonStyle(.borderless)

            if sport.leagues.count > 1 {
                NavigationLink {
                    leagueList(sport)
                } label: {
                    Label(tr(sport.rawValue), systemImage: sport.symbol)
                }
            } else {
                Label(tr(sport.rawValue), systemImage: sport.symbol)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { !hidden }, set: { setHidden(sport, !$0) }))
                .labelsHidden()
        }
    }

    private func leagueList(_ sport: Sport) -> some View {
        Form {
            Group {
            ForEach(sport.leagues) { league in
                Toggle(isOn: Binding(
                    get: { !League.hidden(hiddenLeagues).contains(league.id) },
                    set: { setLeagueHidden(league, !$0) }
                )) {
                    HStack {
                        IOSLeagueLogo(league: league, size: 24)
                        Text(tr(league.name))
                    }
                }
            }
            }
            .listRowBackground(Theme.card)
        }
        .arenaForm()
        .navigationTitle(tr(sport.rawValue))
    }

    /// One saved account's heading (3.34): its name, type and server, and On or Off.
    private func accountHeader(_ acct: XtreamCredentials, on: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr(acct.title)).font(.headline).foregroundStyle(Theme.text).textCase(nil)
                Text("\(acct.kindName) · \(acct.host)").font(.caption).foregroundStyle(Theme.muted).textCase(nil)
            }
            Spacer()
            Text(tr(on ? "On" : "Off")).font(.caption.bold()).foregroundStyle(on ? Theme.accent : Theme.muted)
        }
    }

    /// An M3U account's guide: typed in, named by the playlist, or none.
    private func guideState(_ creds: XtreamCredentials) -> String {
        if creds.guide != nil { return "Set" }
        return M3U.rememberedGuide(for: creds) != nil ? "From the playlist" : "None"
    }

    private var connections: String {
        guard let max = model.account?.maxConnections else { return "–" }
        return "\(model.account?.activeConnections ?? 0) of \(max) in use"
    }

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return "\(v) (\(b))"
    }

    private var favorites: Set<Sport> {
        Set(favoriteSports.split(separator: ",").compactMap { Sport(rawValue: String($0)) })
    }

    private func setHidden(_ sport: Sport, _ hide: Bool) {
        var set = Sport.hidden(hiddenSports)
        if hide { set.insert(sport) } else { set.remove(sport) }
        hiddenSports = Sport.allCases.filter { set.contains($0) }.map(\.rawValue).joined(separator: ",")
        model.sportsChanged()
    }

    private func setLeagueHidden(_ league: League, _ hide: Bool) {
        var set = League.hidden(hiddenLeagues)
        if hide { set.insert(league.id) } else { set.remove(league.id) }
        hiddenLeagues = League.all.filter { set.contains($0.id) }.map(\.id).joined(separator: ",")
        model.applyLeagueFilter()
    }

    private func toggleFavorite(_ sport: Sport) {
        var set = favorites
        if set.contains(sport) { set.remove(sport) } else { set.insert(sport) }
        favoriteSports = Sport.allCases.filter { set.contains($0) }.map(\.rawValue).joined(separator: ",")
    }
}

struct IOSLoginView: View {
    @Environment(AppModel.self) var model
    /// Settings › Account › Edit account: starts filled in, and saves instead of signing in.
    var editing: XtreamCredentials? = nil
    /// Settings › Account › Add account (2.91): saves another login, switched off.
    var adding = false
    var onDone: (() -> Void)? = nil
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    /// 2.96: an M3U playlist (playlist address + optional XMLTV guide) instead of an Xtream Codes login; 3.44: or a
    /// Stalker portal (portal address + MAC).
    @State private var kind = LoginKind.xtream
    private var m3u: Bool { kind == .m3u }
    private var portal: Bool { kind == .portal }
    @State private var playlist = ""
    @State private var guide = ""
    @State private var portalURL = ""
    @State private var mac = "00:1A:79:"
    @State private var error: String?
    @State private var working = false

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Image("BrandMark")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 60)
                    .padding(.top, 60)
                Text("Tipoff\(Text("TV").foregroundStyle(Theme.accent))").font(.largeTitle.bold()).foregroundStyle(Theme.text)
                Text(tr(intro))
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)

                // Editing keeps the account's type.
                if editing == nil {
                    Picker("Login type", selection: $kind) {
                        ForEach(LoginKind.allCases) { Text(tr($0.title)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .disabled(working)
                }

                VStack(spacing: 12) {
                    if portal {
                        field("Portal address, like http://example.com:8080/c/", text: $portalURL)
                            .keyboardType(.URL)
                        field("MAC address, like 00:1A:79:AB:CD:EF", text: $mac)
                        Text("The portal and MAC address your provider gave you for a MAG box. Most portals allow one stream at a time.")
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                            .multilineTextAlignment(.center)
                    } else if m3u {
                        field("Playlist address (M3U)", text: $playlist)
                            .keyboardType(.URL)
                        field("Guide address (XMLTV, optional)", text: $guide)
                            .keyboardType(.URL)
                        Text("Leave the guide empty to use the one the playlist names, if any.")
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                            .multilineTextAlignment(.center)
                    } else {
                        field("Server, for example http://example.com:8080", text: $server)
                            .keyboardType(.URL)
                        field("Username", text: $username)
                        SecureField("Password", text: $password)
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                if let error {
                    Text(tr(error)).font(.footnote).foregroundStyle(Theme.danger).multilineTextAlignment(.center)
                }

                Button {
                    Task {
                        working = true
                        let creds: XtreamCredentials
                        if portal {
                            creds = .stalker(portal: portalURL, mac: mac)
                        } else if m3u {
                            creds = .m3u(playlist: playlist, guide: guide)
                        } else {
                            creds = XtreamCredentials(server: server.trimmingCharacters(in: .whitespaces),
                                                      username: username.trimmingCharacters(in: .whitespaces),
                                                      password: password)
                        }
                        error = adding ? await model.addAccount(creds)
                              : editing == nil ? await model.signIn(creds)
                                               : await model.updateAccount(creds)
                        working = false
                        if error == nil { onDone?() }
                    }
                } label: {
                    HStack {
                        if working { ProgressView().tint(Theme.onAccent) }
                        Text(tr(working ? (editing == nil && !adding ? "Signing in…" : "Checking…") : (adding ? "Add account" : editing == nil ? "Sign in" : "Save"))).bold()
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .foregroundStyle(Theme.onAccent)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.accent))
                }
                .disabled(working || !filledIn)

                if let onDone {
                    Button("Cancel", action: onDone).foregroundStyle(Theme.muted)
                }
            }
            .padding(24)
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity)
        }
        .background(PageBackground())
        .onAppear {
            guard let editing else { return }
            kind = LoginKind.of(editing)
            if editing.isStalker {
                portalURL = editing.server
                mac = editing.username
            } else if editing.isM3U {
                playlist = editing.server
                guide = editing.guide ?? ""
            } else {
                server = editing.server; username = editing.username; password = editing.password
            }
        }
    }

    private var intro: String {
        if portal {
            return adding ? "Add a Stalker portal login. It's saved switched off; turn it on in Settings › Account."
                 : editing != nil ? "Change your Stalker portal login." : "Sign in with your provider's Stalker portal and MAC address."
        }
        if adding {
            return m3u ? "Add an M3U playlist. It's saved switched off; turn it on in Settings › Account."
                       : "Add another Xtream Codes login. It's saved switched off; turn it on in Settings › Account."
        }
        if editing != nil { return m3u ? "Change your M3U playlist." : "Change your Xtream Codes login." }
        return m3u ? "Sign in with your IPTV provider's M3U playlist address."
                   : "Sign in with your IPTV provider's Xtream Codes login."
    }

    private var filledIn: Bool {
        portal ? !portalURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && Stalker.normalMac(mac) != nil
        : m3u ? !playlist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            : !server.isEmpty && !username.isEmpty && !password.isEmpty
    }

    private func field(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
    }
}

/// What used a connection to the provider, newest first: to see what caused 2/2 when only one thing plays.
struct IOSConnectionLogSection: View {
    @ObservedObject private var log = ConnLog.shared
    @State private var open = false

    var body: some View {
        Section {
            DisclosureGroup(isExpanded: $open) {
                if log.entries.isEmpty {
                    Text("Nothing yet.").font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(Array(log.entries.enumerated()), id: \.offset) { _, line in
                    Text(tr(line)).font(.caption.monospacedDigit()).foregroundStyle(Theme.soft)
                }
            } label: {
                Text("Connection log")
            }
        } footer: {
            Text("Streams opened and closed, downloads, and what the provider said was in use.")
        }
    }
}

/// 3.99: tests each score source with the VPN off and on (see SourceCheck).
struct IOSScoreSourcesSection: View {
    @ObservedObject private var check = SourceCheck.shared

    private func cell(_ id: String, _ vpn: String) -> some View {
        let ok = check.isOK(id, vpn: vpn)
        return Text(tr(check.cell(id, vpn: vpn)))
            .font(.footnote.monospacedDigit())
            .foregroundStyle(ok == nil ? Color.secondary : (ok! ? Color.primary : Color.red))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        Section {
            Button(tr(check.running == "off" ? "Testing…" : "Test with VPN off")) { Task { await check.run(vpn: "off") } }
                .disabled(check.running != nil)
            Button(tr(check.running == "on" ? "Testing…" : "Test with VPN on")) { Task { await check.run(vpn: "on") } }
                .disabled(check.running != nil)
        } header: {
            Text("Score sources")
        } footer: {
            Text("Set your VPN, then run the matching test. No backup feed exists for NFL.")
        }
        Section {
            HStack {
                Text("").frame(width: 90, alignment: .leading)
                Text("VPN off").frame(maxWidth: .infinity, alignment: .leading)
                Text("VPN on").frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(SourceCheck.rows, id: \.id) { row in
                HStack {
                    Text(tr(row.name)).font(.footnote.weight(.semibold)).frame(width: 90, alignment: .leading)
                    cell(row.id, "off")
                    cell(row.id, "on")
                }
            }
        }
    }
}
